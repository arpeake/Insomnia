using System.Text.Json;
using Microsoft.Win32;

namespace Insomnia;

internal sealed class Settings
{
    private const string RunKeyPath = @"Software\Microsoft\Windows\CurrentVersion\Run";
    private const string RunValueName = "Insomnia";

    public bool KeepDisplayOn { get; set; } = true;
    public bool MouseNudge { get; set; } = true;
    public int IdleThresholdSeconds { get; set; } = 30;
    public int CheckIntervalSeconds { get; set; } = 5;
    public bool StartWithWindows { get; set; } = false;
    public bool StartActive { get; set; } = true;

    public static string FilePath { get; } = Path.Combine(Log.Dir, "settings.json");

    private static readonly JsonSerializerOptions Json = new() { WriteIndented = true };

    public void Clamp()
    {
        IdleThresholdSeconds = Math.Clamp(IdleThresholdSeconds, 10, 3600);
        CheckIntervalSeconds = Math.Clamp(CheckIntervalSeconds, 5, 60);
    }

    /// <summary>Re-reads settings.json so edits made while the app runs are kept when a menu toggle saves.</summary>
    public void Reload()
    {
        var s = Load();
        KeepDisplayOn = s.KeepDisplayOn;
        MouseNudge = s.MouseNudge;
        IdleThresholdSeconds = s.IdleThresholdSeconds;
        CheckIntervalSeconds = s.CheckIntervalSeconds;
        StartWithWindows = s.StartWithWindows;
        StartActive = s.StartActive;
    }

    public static Settings Load()
    {
        try
        {
            Directory.CreateDirectory(Log.Dir);
            if (!File.Exists(FilePath))
            {
                var fresh = new Settings();
                fresh.Save();
                return fresh;
            }

            try
            {
                string text = File.ReadAllText(FilePath);
                var s = JsonSerializer.Deserialize<Settings>(text) ?? throw new JsonException("File parsed to null.");
                s.Clamp();
                return s;
            }
            catch (Exception ex) when (ex is JsonException or NotSupportedException)
            {
                Log.Error("settings.json is corrupt; using defaults", ex);
                try
                {
                    File.Copy(FilePath, FilePath + ".bad", true);
                }
                catch (Exception ex2)
                {
                    Log.Error("Could not back up corrupt settings.json", ex2);
                }
                var d = new Settings();
                d.Save();
                return d;
            }
        }
        catch (Exception ex)
        {
            Log.Error("Could not load settings; using defaults", ex);
            return new Settings();
        }
    }

    public void Save()
    {
        try
        {
            Clamp();
            Directory.CreateDirectory(Log.Dir);
            File.WriteAllText(FilePath, JsonSerializer.Serialize(this, Json));
        }
        catch (Exception ex)
        {
            Log.Error("Could not save settings", ex);
        }
    }

    /// <summary>
    /// Makes the HKCU Run value match StartWithWindows and the current exe path.
    /// At startup (adoptExisting) an existing Run value turns the setting on instead of being deleted,
    /// so an entry the user added by hand is kept.
    /// </summary>
    public void SyncAutostart(bool adoptExisting = false)
    {
        try
        {
            string? exe = Environment.ProcessPath;
            using RegistryKey key = Registry.CurrentUser.CreateSubKey(RunKeyPath, true);
            string? current = key.GetValue(RunValueName) as string;

            if (adoptExisting && current != null && !StartWithWindows)
            {
                StartWithWindows = true;
                Save();
                Log.Info($"Autostart entry found ({current}); Start with Windows turned on");
            }

            if (StartWithWindows && !string.IsNullOrEmpty(exe))
            {
                string wanted = $"\"{exe}\"";
                if (!string.Equals(current, wanted, StringComparison.OrdinalIgnoreCase))
                {
                    key.SetValue(RunValueName, wanted, RegistryValueKind.String);
                    Log.Info($"Autostart set: {wanted}");
                }
            }
            else if (current != null)
            {
                key.DeleteValue(RunValueName, false);
                Log.Info("Autostart removed");
            }
        }
        catch (Exception ex)
        {
            Log.Error("Could not update autostart registry value", ex);
        }
    }
}
