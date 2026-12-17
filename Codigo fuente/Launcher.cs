using System;
using System.Drawing;
using System.IO;
using System.Management.Automation;
using System.Management.Automation.Runspaces;
using System.Reflection;
using System.Threading;
using System.Windows.Forms;

internal static class Launcher
{
    [STAThread]
    private static int Main(string[] args)
    {
        bool quiet = Array.Exists(args, delegate(string a)
        {
            return string.Equals(a, "--auto", StringComparison.OrdinalIgnoreCase) ||
                   string.Equals(a, "--bandeja", StringComparison.OrdinalIgnoreCase) ||
                   string.Equals(a, "--informe", StringComparison.OrdinalIgnoreCase);
        });
        try
        {
            UseWindowsPowerShellModules();
            string ui = ReadResource("Limpiador.ps1");
            string motor = ReadResource("Motor.ps1") + "\r\n" + ReadResource("Aplicaciones.ps1");
            using (var runspace = RunspaceFactory.CreateRunspace())
            using (var shell = PowerShell.Create())
            using (var icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath))
            {
                runspace.ApartmentState = ApartmentState.STA;
                runspace.ThreadOptions = PSThreadOptions.UseCurrentThread;
                runspace.Open();
                runspace.SessionStateProxy.SetVariable("launcherIcon", icon);
                runspace.SessionStateProxy.SetVariable("launcherArgs", args);
                runspace.SessionStateProxy.SetVariable("launcherPath", Application.ExecutablePath);
                runspace.SessionStateProxy.SetVariable("motorScript", motor);
                runspace.SessionStateProxy.SetVariable("newsText", ReadResource("Novedades.txt"));
                shell.Runspace = runspace;
                shell.AddScript(ui);
                shell.Invoke();

                if (shell.HadErrors && shell.Streams.Error.Count > 0)
                    throw new InvalidOperationException(shell.Streams.Error[0].ToString());
            }

            return 0;
        }
        catch (Exception error)
        {
            if (quiet)
                WriteErrorLog(error);
            else
                MessageBox.Show(error.Message, "Clean IA App", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }

    // Si la app se abre desde PowerShell 7, hereda sus carpetas de módulos y Windows PowerShell carga
    // versiones que no le sirven (Get-FileHash, por ejemplo, falla). Me quedo solo con las de Windows PowerShell.
    private static void UseWindowsPowerShellModules()
    {
        string current = Environment.GetEnvironmentVariable("PSModulePath") ?? "";
        var keep = new System.Collections.Generic.List<string>();
        foreach (string entry in current.Split(new[] { ';' }, StringSplitOptions.RemoveEmptyEntries))
        {
            string lower = entry.ToLowerInvariant();
            if (lower.Contains("\\powershell\\modules") || lower.Contains("\\microsoft.powershell_")) continue;
            if (!keep.Contains(entry)) keep.Add(entry);
        }
        string system = Path.Combine(Environment.SystemDirectory, "WindowsPowerShell\\v1.0\\Modules");
        if (!keep.Exists(delegate(string e) { return string.Equals(e.TrimEnd('\\'), system, StringComparison.OrdinalIgnoreCase); }))
            keep.Add(system);
        Environment.SetEnvironmentVariable("PSModulePath", string.Join(";", keep.ToArray()));
    }

    private static string ReadResource(string name)
    {
        using (Stream resource = Assembly.GetExecutingAssembly().GetManifestResourceStream(name))
        using (var reader = new StreamReader(resource))
            return reader.ReadToEnd();
    }

    private static void WriteErrorLog(Exception error)
    {
        try
        {
            string folder = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "LimpiadorIA");
            Directory.CreateDirectory(folder);
            File.AppendAllText(Path.Combine(folder, "errores.log"),
                DateTimeOffset.Now.ToString("yyyy-MM-dd HH:mm:ss zzz") + " | " + error + Environment.NewLine);
        }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
    }
}
