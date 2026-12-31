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
            return string.Equals(a, "--auto", StringComparison.OrdinalIgnoreCase) || string.Equals(a, "--fps", StringComparison.OrdinalIgnoreCase) ||
                   string.Equals(a, "--bandeja", StringComparison.OrdinalIgnoreCase) || string.Equals(a, "--guardia", StringComparison.OrdinalIgnoreCase) ||
                   string.Equals(a, "--informe", StringComparison.OrdinalIgnoreCase);
        });
        try
        {
            // La parte del panel del juego que cuenta los FPS: necesita permiso y no abre ventanas.
            int parent;
            if (args.Length == 3 && args[0] == "--fps" && int.TryParse(args[2], out parent)) return LiveFrames.Serve(args[1], parent);
            // Instala el lector de ventiladores: lo piden el instalador y la página Rendimiento, con permiso de administrador.
            if (args.Length == 1 && args[0] == "--sensores") { quiet = true; return FanReader.Install(); }
            // Lo que la ventana en C# pide con permiso de administrador: hace solo lo de esa lista y se cierra.
            if (args.Length == 4 && args[0] == "--permiso") { quiet = true; return Raised.Run(args); }
            // Prueba de la ventana sin PowerShell: --nativa [carpeta de datos] [imagen]. Solo lee.
            if (args.Length > 0 && args[0] == "--nativa")
            {
                Version mine = Assembly.GetExecutingAssembly().GetName().Version; string data = args.Length > 1 ? args[1] : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "LimpiadorIA");
                using (Icon icon = ReadIcon()) return MainWindow.Run(data, mine.Major + "." + mine.Minor + "." + mine.Build, IsDark(), icon, args.Length > 2 ? args[2] : "");
            }
            if (args.Length == 0 && ShowRunning()) return 0;
            bool english = InEnglish(args);
            if (english)
            {
                Idioma.Load(ReadResource("en-palabras.txt"));
                Thread.CurrentThread.CurrentCulture = System.Globalization.CultureInfo.DefaultThreadCurrentCulture = System.Globalization.CultureInfo.GetCultureInfo("en-US");
            }
            // En la bandeja alcanza con el guardián: PowerShell se carga recién cuando hace falta la app completa.
            bool relay = HasArg(args, "--guardia"); Version own = Assembly.GetExecutingAssembly().GetName().Version;
            if (relay || (HasArg(args, "--bandeja") && !HasArg(args, "--relevo") && !IsRunning() && Guard.CanServe(own.Major + "." + own.Minor + "." + own.Build)))
                using (Icon small = ReadIcon()) return Guard.Run(small, !relay);
            if (!quiet && !HasArg(args, "--captura") && (HasArg(args, "--administrador") || HasArg(args, "--abrir") || !IsRunning())) OpenSplash();
            return OpenFull(args, english);
        }
        catch (Exception error)
        {
            Splash.Close();
            if (quiet)
                WriteErrorLog(error);
            else
                MessageBox.Show(error.Message, "NitroSweep", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }

    // Aparte a propósito: .NET carga PowerShell apenas entra a la función que lo nombra.
    [System.Runtime.CompilerServices.MethodImpl(System.Runtime.CompilerServices.MethodImplOptions.NoInlining)]
    private static int OpenFull(string[] args, bool english)
    {
            UseWindowsPowerShellModules();
            string prefix = english ? "en-" : "";
            string ui = ReadResource(prefix + "Limpiador-IA.ps1");
            string motor = "";
            foreach (string part in new[] { "Motor", "Aplicaciones", "Optimizar", "Asistente", "Diagnostico", "Herramientas", "Cuidado", "Utiles" })
                motor += ReadResource(prefix + part + ".ps1") + "\r\n";
            using (var runspace = RunspaceFactory.CreateRunspace())
            using (var shell = PowerShell.Create())
            using (Icon icon = ReadIcon())
            {
                runspace.ApartmentState = ApartmentState.STA;
                runspace.ThreadOptions = PSThreadOptions.UseCurrentThread;
                runspace.Open();
                runspace.SessionStateProxy.SetVariable("launcherIcon", icon);
                runspace.SessionStateProxy.SetVariable("launcherArgs", args);
                runspace.SessionStateProxy.SetVariable("launcherPath", Application.ExecutablePath);
                runspace.SessionStateProxy.SetVariable("motorScript", motor);
                runspace.SessionStateProxy.SetVariable("launcherErrors", shell.Streams.Error);
                runspace.SessionStateProxy.SetVariable("newsText", ReadResource(prefix + "Novedades.txt"));
                shell.Runspace = runspace;
                shell.AddScript(ui);
                shell.Invoke();
                Splash.Close();

                // Los de los botones ya los anotó la app: acá quedan solo los que no la dejaron abrir.
                if (shell.HadErrors && shell.Streams.Error.Count > 0)
                    throw new InvalidOperationException(shell.Streams.Error[0].ToString());
            }

            return 0;
    }

    // El lector de ventiladores va adentro de la app y se copia a Archivos de programa, donde nadie sin permiso puede cambiarlo.
    private static class FanReader
    {
        private const string Service = "NitroSweepSensores", Entry = @"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\NitroSweepSensores", Driver = @"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\PawnIO";
        private static readonly string[] Files = { "NitroSweepSensores.exe", "LibreHardwareMonitorLib.dll", "System.Memory.dll", "System.Runtime.CompilerServices.Unsafe.dll", "System.Numerics.Vectors.dll", "System.Buffers.dll", "PawnIO_setup.exe", "LICENCIAS.txt" };

        private static int Run(string file, string arguments)
        {
            using (var process = System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(file, arguments) { UseShellExecute = false, CreateNoWindow = true }))
            { if (!process.WaitForExit(120000)) return -1; return process.ExitCode; }
        }

        private static bool HasDriver()
        {
            using (var root = Microsoft.Win32.RegistryKey.OpenBaseKey(Microsoft.Win32.RegistryHive.LocalMachine, Microsoft.Win32.RegistryView.Registry64)) using (var key = root.OpenSubKey(Driver))
            { Version version; return key != null && Version.TryParse(key.GetValue("DisplayVersion") as string, out version) && version >= new Version(2, 0); }
        }

        // 0: quedó instalado. 5: faltó el permiso.
        public static int Install()
        {
            if (!new System.Security.Principal.WindowsPrincipal(System.Security.Principal.WindowsIdentity.GetCurrent()).IsInRole(System.Security.Principal.WindowsBuiltInRole.Administrator)) return 5;
            string folder = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "NitroSweep Sensores"), control = Path.Combine(Environment.SystemDirectory, "sc.exe"), exe = Path.Combine(folder, Files[0]);
            // Si ya estaba, se detiene para poder reemplazarlo.
            Run(control, "stop " + Service); Directory.CreateDirectory(folder);
            foreach (string name in Files)
                for (int i = 0; ; i++)
                {
                    try { using (Stream from = Assembly.GetExecutingAssembly().GetManifestResourceStream("Sensores." + name)) using (var to = File.Create(Path.Combine(folder, name))) from.CopyTo(to); break; }
                    catch (IOException) { if (i == 20) throw; Thread.Sleep(500); }
                }
            if (!HasDriver())
            {
                // Se anota que lo puso NitroSweep: así se quita junto con el lector.
                int code = Run(Path.Combine(folder, "PawnIO_setup.exe"), "-install -silent"); if (!HasDriver()) throw new InvalidOperationException("PawnIO: " + code);
                File.WriteAllText(Path.Combine(folder, "pawnio-propio.txt"), "NitroSweep");
            }
            // Con velocidades guardadas arranca con Windows, para aplicarlas; si no, solo a pedido.
            bool saved = File.Exists(Path.Combine(folder, "velocidades.txt"));
            string made = "binPath= \"\\\"" + exe + "\\\"\" start= " + (saved ? "auto" : "demand") + " DisplayName= \"NitroSweep - ventiladores\"";
            if (Run(control, "create " + Service + " " + made) != 0 && Run(control, "config " + Service + " " + made) != 0) throw new InvalidOperationException("sc create");
            Run(control, "description " + Service + " \"Lee los ventiladores mientras NitroSweep los muestra, y les pone la velocidad que elijas. Sin una elegida, no la cambia.\"");
            // Si se corta, Windows lo vuelve a abrir: con velocidades elegidas alguien tiene que vigilar la temperatura.
            Run(control, "failure " + Service + " reset= 86400 actions= restart/2000/restart/5000/restart/30000");
            // Quien usa la PC puede arrancarlo y avisarle que sigue mirando, nada más. Cambiarlo o quitarlo, solo un administrador.
            if (Run(control, "sdset " + Service + " D:(A;;CCLCSWRPWPDTLOCRRC;;;SY)(A;;CCDCLCSWRPWPDTLOCRSDRCWDWO;;;BA)(A;;LCRPLOCR;;;IU)") != 0) throw new InvalidOperationException("sc sdset");
            using (var key = Microsoft.Win32.Registry.LocalMachine.CreateSubKey(Entry))
            {
                key.SetValue("DisplayName", "NitroSweep - lector de ventiladores"); key.SetValue("Publisher", "NitroSweep"); key.SetValue("DisplayVersion", "2.0"); key.SetValue("DisplayIcon", exe);
                key.SetValue("InstallLocation", folder); key.SetValue("UninstallString", "\"" + exe + "\" --quitar"); key.SetValue("QuietUninstallString", "\"" + exe + "\" --quitar"); key.SetValue("NoModify", 1); key.SetValue("NoRepair", 1); key.SetValue("EstimatedSize", 5000);
            }
            if (saved) Run(control, "start " + Service);
            return 0;
        }
    }

    private static bool HasArg(string[] args, string name)
    {
        return Array.Exists(args, delegate(string a) { return string.Equals(a, name, StringComparison.OrdinalIgnoreCase); });
    }

    // Si ya está abierta, esta copia solo le avisa a la otra: no hay nada que cargar.
    private static bool IsRunning()
    {
        try
        {
            Mutex other;
            if (!Mutex.TryOpenExisting("Local\\LimpiadorIA.Instancia", out other)) return false;
            other.Dispose();
            return true;
        }
        catch (UnauthorizedAccessException) { return true; }
        catch (IOException) { return false; }
    }

    [System.Runtime.InteropServices.DllImport("user32.dll")]
    private static extern bool AllowSetForegroundWindow(int process);

    // Abrirla estando en la bandeja: alcanza con avisarle a la otra copia, sin cargar PowerShell.
    private static bool ShowRunning()
    {
        if (!IsRunning()) return false;
        try
        {
            EventWaitHandle show;
            if (!EventWaitHandle.TryOpenExisting("Local\\LimpiadorIA.Mostrar", out show)) return false;
            AllowSetForegroundWindow(-1); // La otra copia puede ponerse adelante.
            using (show) show.Set();
            return true;
        }
        catch (UnauthorizedAccessException) { return false; }
        catch (IOException) { return false; }
    }

    private static Icon ReadIcon()
    {
        using (Stream resource = Assembly.GetExecutingAssembly().GetManifestResourceStream("Limpiador.ico"))
            return new Icon(resource);
    }

    private static void OpenSplash()
    {
        try
        {
            Application.EnableVisualStyles();
            Version v = Assembly.GetExecutingAssembly().GetName().Version;
            Splash.Calm = Chosen("Animaciones") == false;
            Splash.Open(v.Major + "." + v.Minor + "." + v.Build, IsDark(), ReadIcon());
        }
        catch (Exception) { } // Es un adorno: si falla, la app abre igual.
    }

    // El idioma elegido en la app; si no eligió, español solo cuando Windows está en español.
    private static bool InEnglish(string[] args)
    {
        int at = Array.IndexOf(args, "--idioma");
        string wanted = at >= 0 && at + 1 < args.Length ? args[at + 1] : Read("Idioma", "\"(es|en|auto)\"").Trim('"');
        if (wanted == "es" || wanted == "en") return wanted == "en";
        return !string.Equals(System.Globalization.CultureInfo.CurrentUICulture.TwoLetterISOLanguageName, "es", StringComparison.OrdinalIgnoreCase);
    }

    // Un ajuste de sí o no de la app; null si no lo eligió o no se puede leer.
    private static bool? Chosen(string setting)
    {
        string value = Read(setting, "(true|false)");
        return value.Length == 0 ? (bool?)null : value == "true";
    }

    private static string Read(string setting, string pattern)
    {
        try
        {
            string file = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "LimpiadorIA\\ajustes.json");
            if (File.Exists(file)) return System.Text.RegularExpressions.Regex.Match(File.ReadAllText(file), "\"" + setting + "\"\\s*:\\s*(" + pattern + ")").Groups[1].Value;
        }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
        return "";
    }

    // El tema elegido en la app o, si no eligió, el de Windows.
    private static bool IsDark()
    {
        bool? chosen = Chosen("TemaOscuro");
        if (chosen.HasValue) return chosen.Value;
        object light = Microsoft.Win32.Registry.GetValue("HKEY_CURRENT_USER\\Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize", "AppsUseLightTheme", 1);
        return light is int && (int)light == 0;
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
