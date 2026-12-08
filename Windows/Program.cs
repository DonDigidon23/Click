namespace Click;

internal static class Program
{
    [STAThread]
    private static void Main(string[] args)
    {
        Application.SetHighDpiMode(HighDpiMode.PerMonitorV2);
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        if (args.Contains("--self-test"))
        {
            try { ModelChecks.Run(); }
            catch (Exception error)
            {
                Environment.ExitCode = 1;
                File.WriteAllText(Path.Combine(AppContext.BaseDirectory, "model-checks-failed.txt"), error.ToString());
            }
            return;
        }
        int smokeIndex = Array.IndexOf(args, "--ui-smoke-test");
        string? screenshots = smokeIndex >= 0 && args.Length > smokeIndex + 1 ? args[smokeIndex + 1] : null;
        using var mutex = new Mutex(true, "Local\\Click.Desktop", out bool firstInstance);
        if (!firstInstance && screenshots is null)
        {
            MessageBox.Show("Click уже открыт. Используйте его значок на панели задач.", "Click", MessageBoxButtons.OK, MessageBoxIcon.Information);
            return;
        }
        string dataFolder = screenshots is null
            ? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Click")
            : Path.Combine(Path.GetTempPath(), "click-ui-check-" + Guid.NewGuid().ToString("N"));
        using var form = new MainForm(dataFolder, screenshots);
        Application.Run(form);
    }
}
