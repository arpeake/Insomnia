# Insomnia - Design

Windows tray app that keeps the session awake and unlocked without sending keystrokes to any window. Replaces Caffeine.exe.

## Root cause of the Caffeine problem

Caffeine injects an F15 keystroke. Windows delivers every keystroke to the window that has keyboard focus. Most apps ignore F15. PuTTY does not: it translates F15 into a terminal escape sequence (for example `ESC[28~`) and sends it to the remote host, which shows up as stray characters. Any keystroke-based approach has this flaw. The fix is to stop using keystrokes.

## Approach: two layers, no keystrokes

### Layer 1 - Power request (primary)

Call `SetThreadExecutionState(ES_CONTINUOUS | ES_SYSTEM_REQUIRED | ES_DISPLAY_REQUIRED)` once at start, clear it with `ES_CONTINUOUS` at stop.

- Blocks system sleep and display power-off.
- Sends nothing to any window.
- Visible in `powercfg /requests` under DISPLAY and SYSTEM.
- Same API PowerToys Awake and video players use.

Limit: it does not reset the user-input idle timer (`GetLastInputInfo`). Locks driven by that timer can still fire:
- GPO "Interactive logon: Machine inactivity limit"
- Screen saver with "On resume, display logon screen" (some builds)

That limit is why Caffeine used a fake keypress. Layer 2 covers it.

### Layer 2 - Zero-movement mouse nudge (fallback, idle-gated)

Every 5 seconds, read `GetLastInputInfo`. Only if the user has been idle longer than the threshold (default 30 s), call `SendInput` with one `MOUSEEVENTF_MOVE` event, dx=0, dy=0.

- Resets the input idle timer, so inactivity locks do not fire. Confirmed 2026-11-27: idle dropped from 36,375 ms to 218 ms (3/3 trials, tests/results/2026-11-27-idle-reset.txt).
- Worst-case idle before a nudge = threshold + interval = 35 s at defaults. Supports lock timeouts of 1 min and up.
- No key event, so the focused window (PuTTY, RDP, Excel) receives no character.
- Cursor does not move.
- Never fires while the user is active, so it cannot interfere with typing or dragging.
- Mouse messages route to the window under the cursor, not the focused window. A zero move produces no button or wheel event.

Still to verify: PuTTY with mouse reporting on, idle past the threshold, confirm no characters arrive on the remote shell.

## Behavior

| Item | Detail |
|---|---|
| UI | Tray icon only. No main window. |
| Icon states | Open gold eye on navy = active; closed eye on gray = paused. Same eye is the exe icon. Source: assets/insomnia.ico, assets/insomnia-paused.ico, built by tools/Build-Icons.ps1 |
| Left click | Toggle active / paused |
| Right-click menu | Active (check) / Pause for 15 min / 1 hr / 4 hr / Until stopped / Keep display on (check) / Mouse nudge fallback (check) / Start with Windows (check) / Status... / Exit |
| Status dialog | Current state, last nudge time, nudge count, idle seconds, power request active yes/no |
| Settings | `%APPDATA%\Insomnia\settings.json` - idle threshold, check interval, layer toggles, autostart |
| Log | `%APPDATA%\Insomnia\insomnia.log` - start/stop, state changes, each nudge with timestamp. Rolls at 1 MB, keeps 3. |
| Autostart | `HKCU\Software\Microsoft\Windows\CurrentVersion\Run` value. No admin rights. An existing entry found at startup is kept and turns the setting on. |
| Single instance | Named mutex `Local\Insomnia`. Second launch shows a message box and exits. |
| Exit / crash | Clears execution state on exit. Windows also drops the request automatically when the process ends. |
| Session lock / RDP disconnect | Listens for `WTS_SESSION_LOCK`; stops nudging while locked (nudging a locked session does nothing useful). Resumes on unlock. |

## Explicitly not doing

- No keystrokes of any kind (F15, Shift, Scroll Lock, VK 0xFF). All route to the focused window.
- No real cursor movement (jiggle). Visible and can disturb drag operations.
- No admin rights, service, driver, or powercfg changes.
- No changes to GPO or registry lock settings.

## Tech stack

- C# / .NET 8, WinForms `NotifyIcon` (lightest tray-only option).
- P/Invoke: `SetThreadExecutionState`, `GetLastInputInfo`, `SendInput`, `WTSRegisterSessionNotification`.
- Publish: single-file, self-contained, win-x64 `Insomnia.exe` (~70 MB self-contained, or ~200 KB framework-dependent if .NET 8 Desktop Runtime is present). Recommend framework-dependent if your fleet has the runtime; self-contained otherwise.
- Build machine: .NET 8 SDK 8.0.428 (installed 2026-11-27 via winget).
- Published self-contained (65.9 MB) so it runs without any runtime installed.

## Project layout

```
Insomnia/
  DESIGN.md
  src/Insomnia/
    Insomnia.csproj
    Program.cs          entry, single-instance mutex
    TrayApp.cs          NotifyIcon, menu, status dialog, loads embedded icons
  assets/               insomnia.ico, insomnia-paused.ico, icon-preview.png, drafts/
  tools/                Build-Icons.ps1, Draw-IconDrafts.ps1
    AwakeEngine.cs      Layer 1 + Layer 2 timer logic
    NativeMethods.cs    P/Invoke declarations
    Settings.cs         JSON load/save
    Log.cs              rolling file log
  tests/
    Verify-Insomnia.ps1 checks powercfg /requests and idle timer reset
```

## Acceptance tests

1. `powercfg /requests` lists Insomnia.exe under DISPLAY and SYSTEM while active; gone when paused or exited.
2. Set screen lock to 1 min. Leave idle 10 min. Session stays unlocked.
3. PuTTY session focused, idle 10 min, nudges logged. Zero stray characters on remote shell.
4. Notepad focused, idle 10 min. File content unchanged.
5. Type continuously for 5 min. Log shows zero nudges (idle gate works).
6. Exit app. Lock fires at normal timeout.
7. Kill process via Task Manager. `powercfg /requests` clears.
