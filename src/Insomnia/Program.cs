namespace Insomnia;

internal static class Program
{
    [STAThread]
    private static void Main()
    {
        using var mutex = new Mutex(true, @"Local\Insomnia", out bool createdNew);
        if (!createdNew)
        {
            Log.Info("Second instance launched; exiting");
            MessageBox.Show("Insomnia is already running (see the system tray).", "Insomnia",
                MessageBoxButtons.OK, MessageBoxIcon.Information);
            return;
        }

        ApplicationConfiguration.Initialize();

        Application.SetUnhandledExceptionMode(UnhandledExceptionMode.CatchException);
        Application.ThreadException += (_, e) => HandleFatal("UI thread exception", e.Exception);
        AppDomain.CurrentDomain.UnhandledException += (_, e) =>
            HandleFatal("Unhandled exception", e.ExceptionObject as Exception);

        TrayApp? app = null;
        Application.ApplicationExit += (_, _) => app?.Cleanup();

        try
        {
            app = new TrayApp();
            Application.Run(app);
        }
        catch (Exception ex)
        {
            HandleFatal("Startup failure", ex);
        }
        finally
        {
            app?.Cleanup();
        }
    }

    private static void HandleFatal(string what, Exception? ex)
    {
        Log.Error(what, ex);
        try
        {
            MessageBox.Show(
                "Insomnia hit an unexpected problem. Details were saved to the log:\r\n" + Log.FilePath,
                "Insomnia", MessageBoxButtons.OK, MessageBoxIcon.Warning);
        }
        catch
        {
            // Nothing more to do.
        }
    }
}
