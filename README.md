# Insomnia

Windows tray app that keeps the session awake and unlocked without sending any keystroke. Replaces Caffeine.exe, whose F15 keystroke leaked into PuTTY. Design and rationale: DESIGN.md.

## How it works

1. Power request: `SetThreadExecutionState` blocks sleep (and display off if enabled).
2. Mouse nudge: when input idle time passes the threshold, one zero-movement mouse event (`SendInput`, dx=0, dy=0) resets the idle timer. No key events. Skipped while the session is locked.

## Run

Run `dist\Insomnia.exe`. It lives in the system tray. Left-click toggles active/paused.

## Tray menu

Active, Pause for 15 min / 1 hr / 4 hr / until stopped, Keep display on, Mouse nudge fallback, Start with Windows, Status..., Exit.

## Files

| Path | Purpose |
|---|---|
| `%APPDATA%\Insomnia\settings.json` | KeepDisplayOn, MouseNudge, IdleThresholdSeconds (default 30, 10-3600), CheckIntervalSeconds (default 5, 5-60). Worst-case idle before a nudge = threshold + interval (35 s at defaults); keep it under your lock timeout. Hand edits are picked up at next start or next menu toggle, StartWithWindows, StartActive |
| `%APPDATA%\Insomnia\insomnia.log` | Log; rolls at 1 MB, keeps `.1` to `.3` |
| `HKCU\Software\Microsoft\Windows\CurrentVersion\Run\Insomnia` | Autostart value |

## Verify

`tests\Verify-Insomnia.ps1` (read-only, no arguments). Run from an elevated shell to include `powercfg /requests`.

## Build

```
dotnet build src/Insomnia -c Release
dotnet publish src/Insomnia -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true -p:EnableCompressionInSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -o dist
```

Requires the .NET 8 SDK.

Icons: edit and run `tools/Build-Icons.ps1` to regenerate `assets/insomnia.ico` (open eye, active and exe icon) and `assets/insomnia-paused.ico` (closed eye), then rebuild. Both are embedded in the exe.

## Release

`tools/release.sh <version>` builds the single-file win-x64 exe, tags v<version>, and publishes a Release with Insomnia.exe and SHA256SUMS on Forgejo and GitHub. Run it from a clean clone of main. See the script header for what it needs.
