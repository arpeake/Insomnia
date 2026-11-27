using System.Drawing.Drawing2D;
using System.Reflection;
using Timer = System.Windows.Forms.Timer;

namespace Insomnia;

internal sealed class TrayApp : ApplicationContext
{
    private readonly Settings _settings;
    private readonly AwakeEngine _engine;
    private readonly NotifyIcon _tray;
    private readonly Icon _iconLit;
    private readonly Icon _iconDim;
    private readonly ContextMenuStrip _menu = new();

    private readonly ToolStripMenuItem _miActive = new("Active");
    private readonly ToolStripMenuItem _miPause15 = new("Pause for 15 min");
    private readonly ToolStripMenuItem _miPause1h = new("Pause for 1 hr");
    private readonly ToolStripMenuItem _miPause4h = new("Pause for 4 hr");
    private readonly ToolStripMenuItem _miPauseInf = new("Pause until stopped");
    private readonly ToolStripMenuItem _miDisplay = new("Keep display on");
    private readonly ToolStripMenuItem _miNudge = new("Mouse nudge fallback");
    private readonly ToolStripMenuItem _miAutostart = new("Start with Windows");
    private readonly ToolStripMenuItem _miStatus = new("Status...");
    private readonly ToolStripMenuItem _miExit = new("Exit");

    private StatusForm? _status;
    private bool _disposed;

    public TrayApp()
    {
        _settings = Settings.Load();
        _settings.SyncAutostart();

        _iconLit = IconFactory.Create(true);
        _iconDim = IconFactory.Create(false);

        string ver = Assembly.GetExecutingAssembly().GetName().Version?.ToString(3) ?? "?";
        Log.Info($"Insomnia {ver} starting; OS {Environment.OSVersion.VersionString}; exe {Environment.ProcessPath}");

        _engine = new AwakeEngine(_settings);
        _engine.StateChanged += RefreshUi;

        BuildMenu();
        _tray = new NotifyIcon
        {
            Icon = _iconLit,
            ContextMenuStrip = _menu,
            Visible = true,
            Text = "Insomnia"
        };
        _tray.MouseClick += (_, e) =>
        {
            if (e.Button == MouseButtons.Left) Toggle();
        };

        _engine.Start();
        RefreshUi();
    }

    private void BuildMenu()
    {
        _miActive.Click += (_, _) => _engine.Resume();
        _miPause15.Click += (_, _) => _engine.Pause(TimeSpan.FromMinutes(15));
        _miPause1h.Click += (_, _) => _engine.Pause(TimeSpan.FromHours(1));
        _miPause4h.Click += (_, _) => _engine.Pause(TimeSpan.FromHours(4));
        _miPauseInf.Click += (_, _) => _engine.Pause(null);

        _miDisplay.Click += (_, _) =>
        {
            _settings.Reload();
            _settings.KeepDisplayOn = !_settings.KeepDisplayOn;
            _settings.Save();
            Log.Info($"Setting: KeepDisplayOn={_settings.KeepDisplayOn}");
            _engine.ApplySettings();
            RefreshUi();
        };
        _miNudge.Click += (_, _) =>
        {
            _settings.Reload();
            _settings.MouseNudge = !_settings.MouseNudge;
            _settings.Save();
            Log.Info($"Setting: MouseNudge={_settings.MouseNudge}");
            _engine.ApplySettings();
            RefreshUi();
        };
        _miAutostart.Click += (_, _) =>
        {
            _settings.Reload();
            _settings.StartWithWindows = !_settings.StartWithWindows;
            _settings.Save();
            _settings.SyncAutostart();
            Log.Info($"Setting: StartWithWindows={_settings.StartWithWindows}");
            _engine.ApplySettings();
            RefreshUi();
        };
        _miStatus.Click += (_, _) => ShowStatus();
        _miExit.Click += (_, _) => ExitApp();

        _menu.Items.AddRange(new ToolStripItem[]
        {
            _miActive, _miPause15, _miPause1h, _miPause4h, _miPauseInf,
            new ToolStripSeparator(),
            _miDisplay, _miNudge, _miAutostart,
            new ToolStripSeparator(),
            _miStatus, _miExit
        });
    }

    private void Toggle()
    {
        if (_engine.Active) _engine.Pause(null); else _engine.Resume();
    }

    private void RefreshUi()
    {
        if (_disposed) return;

        _miActive.Checked = _engine.Active;
        _miDisplay.Checked = _settings.KeepDisplayOn;
        _miNudge.Checked = _settings.MouseNudge;
        _miAutostart.Checked = _settings.StartWithWindows;

        _tray.Icon = _engine.Active ? _iconLit : _iconDim;

        string text;
        if (_engine.Active) text = "Insomnia - active";
        else if (_engine.ResumeAt is DateTime t) text = $"Insomnia - paused, resumes {t:HH:mm}";
        else text = "Insomnia - paused";
        _tray.Text = text.Length > 63 ? text[..63] : text;
    }

    private void ShowStatus()
    {
        if (_status != null && !_status.IsDisposed)
        {
            _status.Activate();
            return;
        }
        _status = new StatusForm(_engine);
        _status.Show();
    }

    private void ExitApp()
    {
        Cleanup();
        ExitThread();
    }

    public void Cleanup()
    {
        if (_disposed) return;
        _disposed = true;
        try
        {
            Log.Info("Insomnia exiting");
            if (_status != null && !_status.IsDisposed) _status.Close();
            _engine.Dispose();
            _tray.Visible = false;
            _tray.Dispose();
            _menu.Dispose();
            _iconLit.Dispose();
            _iconDim.Dispose();
        }
        catch (Exception ex)
        {
            Log.Error("Cleanup failed", ex);
        }
    }
}

internal sealed class StatusForm : Form
{
    private readonly AwakeEngine _engine;
    private readonly Timer _timer = new() { Interval = 1000 };
    private readonly Label _values = new();

    public StatusForm(AwakeEngine engine)
    {
        _engine = engine;
        Text = "Insomnia status";
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        MinimizeBox = false;
        ShowInTaskbar = false;
        StartPosition = FormStartPosition.CenterScreen;
        AutoScaleMode = AutoScaleMode.Dpi;
        Font = SystemFonts.MessageBoxFont ?? Font;
        ClientSize = new Size(560, 230);

        _values.Location = new Point(14, 12);
        _values.Size = new Size(530, 170);
        _values.AutoSize = false;
        Controls.Add(_values);

        var close = new Button { Text = "Close", DialogResult = DialogResult.Cancel, Location = new Point(460, 190), Size = new Size(84, 28) };
        Controls.Add(close);
        CancelButton = close;

        _timer.Tick += (_, _) => Refresh_();
        _timer.Start();
        Refresh_();
    }

    private void Refresh_()
    {
        string state = _engine.Active
            ? "Active"
            : _engine.ResumeAt is DateTime t ? $"Paused (resumes {t:yyyy-MM-dd HH:mm:ss})" : "Paused until resumed";
        if (_engine.Active && _engine.Locked) state += " (session locked, no nudges)";

        string idle = AwakeEngine.TryGetIdleSeconds(out double s) ? $"{s:F0}" : "unknown";
        string last = _engine.LastNudge is DateTime n ? n.ToString("yyyy-MM-dd HH:mm:ss") : "never";

        _values.Text =
            $"State:\t\t{state}\r\n" +
            $"Power request active:\t{(_engine.PowerRequestActive ? "yes" : "no")}\r\n" +
            $"Idle seconds:\t\t{idle}\r\n" +
            $"Last nudge:\t\t{last}\r\n" +
            $"Nudge count:\t\t{_engine.NudgeCount}\r\n" +
            $"Settings file:\t\t{Settings.FilePath}\r\n" +
            $"Log file:\t\t{Log.FilePath}";
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing) _timer.Dispose();
        base.Dispose(disposing);
    }
}

internal static class IconFactory
{
    /// <summary>Crescent moon: gold when lit, gray when dim.</summary>
    public static Icon Create(bool lit)
    {
        using var bmp = new Bitmap(32, 32);
        using (var g = Graphics.FromImage(bmp))
        {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.Clear(Color.Transparent);

            using var path = new GraphicsPath();
            path.AddEllipse(4, 4, 24, 24);
            using var cut = new GraphicsPath();
            cut.AddEllipse(11, 1, 22, 22);
            using var moon = new Region(path);
            moon.Exclude(cut);

            Color fill = lit ? Color.FromArgb(255, 245, 190, 40) : Color.FromArgb(255, 110, 110, 110);
            using var brush = new SolidBrush(fill);
            g.FillRegion(brush, moon);

            if (lit)
            {
                using var star = new SolidBrush(Color.FromArgb(255, 255, 235, 140));
                g.FillEllipse(star, 21, 18, 4, 4);
                g.FillEllipse(star, 24, 8, 3, 3);
            }
        }

        IntPtr h = bmp.GetHicon();
        try
        {
            using Icon temp = Icon.FromHandle(h);
            return (Icon)temp.Clone();
        }
        finally
        {
            NativeMethods.DestroyIcon(h);
        }
    }
}
