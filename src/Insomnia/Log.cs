using System.Text;

namespace Insomnia;

internal static class Log
{
    private const long MaxBytes = 1024 * 1024;
    private const int Keep = 3;
    private static readonly object Gate = new();

    public static string Dir { get; } =
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Insomnia");

    public static string FilePath { get; } = Path.Combine(Dir, "insomnia.log");

    public static void Info(string message) => Write("INFO ", message);
    public static void Warn(string message) => Write("WARN ", message);
    public static void Error(string message, Exception? ex = null) =>
        Write("ERROR", ex == null ? message : $"{message}: {ex}");

    private static void Write(string level, string message)
    {
        try
        {
            lock (Gate)
            {
                Directory.CreateDirectory(Dir);
                Roll();
                string flat = message.Replace("\r\n", " | ").Replace('\n', ' ');
                string line = $"{DateTime.Now:yyyy-MM-dd HH:mm:ss.fff} {level} {flat}{Environment.NewLine}";
                File.AppendAllText(FilePath, line, Encoding.UTF8);
            }
        }
        catch
        {
            // Logging must never throw.
        }
    }

    private static void Roll()
    {
        var fi = new FileInfo(FilePath);
        if (!fi.Exists || fi.Length < MaxBytes) return;

        string oldest = $"{FilePath}.{Keep}";
        if (File.Exists(oldest)) File.Delete(oldest);
        for (int i = Keep - 1; i >= 1; i--)
        {
            string src = $"{FilePath}.{i}";
            if (File.Exists(src)) File.Move(src, $"{FilePath}.{i + 1}");
        }
        File.Move(FilePath, $"{FilePath}.1");
    }
}
