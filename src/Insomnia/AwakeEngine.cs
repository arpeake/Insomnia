using System.Runtime.InteropServices;
using Timer = System.Windows.Forms.Timer;

namespace Insomnia;

/// <summary>
/// Layer 1: SetThreadExecutionState. Layer 2: idle-gated zero-move mouse nudge.
/// Must be created and used on the UI thread: execution state is per-thread.
/// </summary>
internal sealed class AwakeEngine : IDisposable
{
    private readonly Settings _settings;
    private readonly Timer _checkTimer = new();
    private readonly Timer _resumeTimer = new();
    private readonly SessionWatcher _session;
    private readonly int _uiThreadId = Environment.CurrentManagedThreadId;

    public event Action? StateChanged;

    public bool Active { get; private set; }
    public bool PowerRequestActive { get; private set; }
    public bool Locked { get; private set; }
    public DateTime? ResumeAt { get; private set; }
    public DateTime? LastNudge { get; private set; }
    public int NudgeCount { get; private set; }

    public AwakeEngine(Settings settings)
    {
        _settings = settings;
        _checkTimer.Tick += (_, _) => OnCheck();
        _resumeTimer.Tick += (_, _) => { Log.Info("Pause timer elapsed"); Resume(); };
        _session = new SessionWatcher(locked =>
        {
            Locked = locked;
            Log.Info(locked ? "Session locked; nudging suspended" : "Session unlocked; nudging resumed");
            StateChanged?.Invoke();
        });
    }

    public void Start()
    {
        if (_settings.StartActive) Resume(); else Pause(null);
    }

    public void Resume()
    {
        _resumeTimer.Stop();
        ResumeAt = null;
        Active = true;
        ApplyPowerRequest();
        ApplyCheckTimer();
        Log.Info("State: ACTIVE");
        StateChanged?.Invoke();
    }

    /// <summary>Pause for the given duration, or until resumed when null.</summary>
    public void Pause(TimeSpan? duration)
    {
        _resumeTimer.Stop();
        Active = false;
        ClearPowerRequest();
        _checkTimer.Stop();
        if (duration is TimeSpan d)
        {
            ResumeAt = DateTime.Now + d;
            _resumeTimer.Interval = (int)Math.Min(d.TotalMilliseconds, int.MaxValue);
            _resumeTimer.Start();
            Log.Info($"State: PAUSED until {ResumeAt:yyyy-MM-dd HH:mm:ss}");
        }
        else
        {
            ResumeAt = null;
            Log.Info("State: PAUSED until resumed");
        }
        StateChanged?.Invoke();
    }

    /// <summary>Re-apply after a settings change.</summary>
    public void ApplySettings()
    {
        if (!Active) return;
        ApplyPowerRequest();
        ApplyCheckTimer();
        StateChanged?.Invoke();
    }

    private void ApplyCheckTimer()
    {
        _checkTimer.Stop();
        _checkTimer.Interval = _settings.CheckIntervalSeconds * 1000;
        if (Active) _checkTimer.Start();
    }

    private void ApplyPowerRequest()
    {
        if (Environment.CurrentManagedThreadId != _uiThreadId)
            Log.Warn("SetThreadExecutionState called off the UI thread");

        uint flags = NativeMethods.ES_CONTINUOUS | NativeMethods.ES_SYSTEM_REQUIRED;
        if (_settings.KeepDisplayOn) flags |= NativeMethods.ES_DISPLAY_REQUIRED;

        uint prev = NativeMethods.SetThreadExecutionState(flags);
        if (prev == 0)
        {
            PowerRequestActive = false;
            Log.Error($"SetThreadExecutionState failed (Win32 error {Marshal.GetLastWin32Error()})");
        }
        else
        {
            PowerRequestActive = true;
            Log.Info($"Power request set (display={_settings.KeepDisplayOn})");
        }
    }

    private void ClearPowerRequest()
    {
        uint prev = NativeMethods.SetThreadExecutionState(NativeMethods.ES_CONTINUOUS);
        if (prev == 0)
            Log.Error($"Clearing execution state failed (Win32 error {Marshal.GetLastWin32Error()})");
        PowerRequestActive = false;
    }

    public static bool TryGetIdleSeconds(out double seconds)
    {
        var lii = new NativeMethods.LASTINPUTINFO { cbSize = (uint)Marshal.SizeOf<NativeMethods.LASTINPUTINFO>() };
        if (!NativeMethods.GetLastInputInfo(ref lii))
        {
            seconds = 0;
            return false;
        }
        uint idleMs = unchecked((uint)Environment.TickCount - lii.dwTime);
        seconds = idleMs / 1000.0;
        return true;
    }

    private void OnCheck()
    {
        try
        {
            if (!Active || !_settings.MouseNudge || Locked) return;

            if (!TryGetIdleSeconds(out double idle))
            {
                Log.Error($"GetLastInputInfo failed (Win32 error {Marshal.GetLastWin32Error()})");
                return;
            }
            if (idle < _settings.IdleThresholdSeconds) return;

            Nudge(idle);
        }
        catch (Exception ex)
        {
            Log.Error("Check tick failed", ex);
        }
    }

    private void Nudge(double idleSeconds)
    {
        var input = new NativeMethods.INPUT { type = NativeMethods.INPUT_MOUSE };
        input.u.mi = new NativeMethods.MOUSEINPUT
        {
            dx = 0,
            dy = 0,
            mouseData = 0,
            dwFlags = NativeMethods.MOUSEEVENTF_MOVE,
            time = 0,
            dwExtraInfo = IntPtr.Zero
        };

        uint sent = NativeMethods.SendInput(1, new[] { input }, Marshal.SizeOf<NativeMethods.INPUT>());
        if (sent != 1)
        {
            Log.Error($"SendInput returned {sent} (Win32 error {Marshal.GetLastWin32Error()})");
            return;
        }

        NudgeCount++;
        LastNudge = DateTime.Now;
        Log.Info($"Nudge #{NudgeCount} (idle {idleSeconds:F0}s)");
        StateChanged?.Invoke();
    }

    public void Dispose()
    {
        _checkTimer.Stop();
        _resumeTimer.Stop();
        if (PowerRequestActive || Active) ClearPowerRequest();
        _session.Dispose();
        _checkTimer.Dispose();
        _resumeTimer.Dispose();
    }

    /// <summary>Hidden window that receives WM_WTSSESSION_CHANGE.</summary>
    private sealed class SessionWatcher : NativeWindow, IDisposable
    {
        private readonly Action<bool> _onLockChanged;
        private bool _registered;

        public SessionWatcher(Action<bool> onLockChanged)
        {
            _onLockChanged = onLockChanged;
            CreateHandle(new CreateParams());
            if (NativeMethods.WTSRegisterSessionNotification(Handle, NativeMethods.NOTIFY_FOR_THIS_SESSION))
                _registered = true;
            else
                Log.Error($"WTSRegisterSessionNotification failed (Win32 error {Marshal.GetLastWin32Error()})");
        }

        protected override void WndProc(ref Message m)
        {
            if (m.Msg == NativeMethods.WM_WTSSESSION_CHANGE)
            {
                int code = m.WParam.ToInt32();
                if (code == NativeMethods.WTS_SESSION_LOCK) _onLockChanged(true);
                else if (code == NativeMethods.WTS_SESSION_UNLOCK) _onLockChanged(false);
            }
            base.WndProc(ref m);
        }

        public void Dispose()
        {
            if (_registered)
            {
                NativeMethods.WTSUnRegisterSessionNotification(Handle);
                _registered = false;
            }
            if (Handle != IntPtr.Zero) DestroyHandle();
        }
    }
}
