using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Security.Principal;
using System.Text.RegularExpressions;
using System.Threading;
using Microsoft.Win32;

// Lo que sigue después de las cachés: lo de Windows que pide permiso, cerrar un programa para limpiarlo, la limpieza a fondo y la automática. Las mismas reglas que el motor.

// ---------------------------------------------------------------- Windows, con permiso de administrador

public static class WindowsParts
{
    private static readonly string[][] known = {
        new[] { "descargas", "Actualizaciones ya descargadas", "Lo que Windows Update bajó. Si falta algo, lo vuelve a bajar." },
        new[] { "registros", "Registros y volcados de Windows", "Registros cerrados de actualizaciones y copias de memoria de errores pasados." },
        new[] { "controladores", "Controladores viejos", "Versiones anteriores de la placa de video y otras piezas. Queda la más nueva, y la que esté en uso no se toca. Después no se puede volver a una anterior." },
        new[] { "componentes", "Componentes viejos de Windows", "Versiones reemplazadas por actualizaciones. Las quita Windows y puede tardar varios minutos." } };
    public static List<CacheEntry> Catalog() { var all = new List<CacheEntry>(); foreach (string[] one in known) all.Add(new CacheEntry { Id = "win:" + one[0], Name = one[1], Category = "windows", Admin = one[0], Paths = new List<string> { one[2] } }); return all; }
    internal static string Windows { get { return Directory.GetParent(Environment.SystemDirectory).FullName.TrimEnd('\\'); } }

    // Registros y volcados que Windows ya cerró. No incluye Windows\Temp: ahí escribe cualquiera.
    public static List<FileInfo> Files(string windows, string part)
    {
        var found = new List<FileInfo>(); DateTime old = DateTime.Now.AddDays(-1);
        string[][] places = part == "descargas" ? new[] { new[] { @"SoftwareDistribution\Download", "*", "si" } } : new[] { new[] { @"Logs\CBS", "CbsPersist_*", "" }, new[] { "Minidump", "*.dmp", "" }, new[] { "LiveKernelReports", "*.dmp", "si" }, new[] { "", "MEMORY.DMP", "" } };
        foreach (string[] place in places)
        {
            var pending = new Stack<string>(); pending.Push(place[0].Length > 0 ? Path.Combine(windows, place[0]) : windows);
            while (pending.Count > 0)
                try
                {
                    var folder = new DirectoryInfo(pending.Pop()); if (!folder.Exists || (folder.Attributes & FileAttributes.ReparsePoint) != 0) continue;
                    foreach (FileInfo file in folder.GetFiles(place[1])) if ((file.Attributes & FileAttributes.ReparsePoint) == 0 && (part == "descargas" || file.LastWriteTime < old)) found.Add(file);
                    if (place[2].Length > 0) foreach (DirectoryInfo child in folder.GetDirectories()) pending.Push(child.FullName);
                }
                catch (Exception) { }
        }
        return found;
    }

    public sealed class Driver { public string Folder, Inf, Maker, Kind; public long Date, Bytes; public ulong Version; }
    public static List<Driver> Drivers()
    {
        var all = new List<Driver>();
        using (RegistryKey root = RegistryKey.OpenBaseKey(RegistryHive.LocalMachine, RegistryView.Registry64)) using (RegistryKey from = root.OpenSubKey(@"SYSTEM\DriverDatabase\DriverPackages"))
        {
            if (from == null) return all;
            foreach (string name in from.GetSubKeyNames()) using (RegistryKey key = from.OpenSubKey(name))
            {
                if (key == null) continue; var data = key.GetValue("Version") as byte[]; if (data == null || data.Length < 40) continue;
                all.Add(new Driver { Folder = name, Inf = key.GetValue("") as string ?? "", Maker = key.GetValue("Provider") as string ?? "", Kind = BitConverter.ToString(data, 8, 16), Date = BitConverter.ToInt64(data, 24), Version = BitConverter.ToUInt64(data, 32) });
            }
        }
        return all;
    }
    // Los que quedaron de versiones anteriores: del mismo fabricante y para lo mismo, todos menos el más nuevo.
    public static List<Driver> Old(string windows, List<Driver> all)
    {
        var groups = new Dictionary<string, List<Driver>>(); var old = new List<Driver>();
        foreach (Driver one in all ?? Drivers())
        {
            // Los que trae Windows no se tocan: solo los que se instalaron aparte.
            Match name = Regex.Match(one.Folder, @"^(.+\.inf)_", RegexOptions.IgnoreCase); if (!name.Success || !Regex.IsMatch(one.Inf, @"^oem\d+\.inf$", RegexOptions.IgnoreCase)) continue;
            string id = (name.Groups[1].Value + "|" + one.Maker + "|" + one.Kind).ToLowerInvariant(); List<Driver> group; if (!groups.TryGetValue(id, out group)) groups[id] = group = new List<Driver>(); group.Add(one);
        }
        foreach (List<Driver> group in groups.Values) foreach (Driver one in group.OrderByDescending(x => x.Date).ThenByDescending(x => x.Version).Skip(1))
        {
            try { foreach (FileInfo file in new DirectoryInfo(Path.Combine(windows, @"System32\DriverStore\FileRepository", one.Folder)).GetFiles("*", SearchOption.AllDirectories)) one.Bytes += file.Length; } catch (Exception) { }
            old.Add(one);
        }
        return old;
    }

    private static bool There(string path) { using (RegistryKey root = RegistryKey.OpenBaseKey(RegistryHive.LocalMachine, RegistryView.Registry64)) using (RegistryKey key = root.OpenSubKey(path)) return key != null; }
    public sealed class Done { public long Bytes; public int Files, Failed; public string Why = ""; }

    // Corre como administrador. Con real en falso solo borra archivos sueltos de una carpeta de prueba: no llama a ningún programa de Windows.
    public static Done Clear(string windows, string part, bool real)
    {
        if (!Array.Exists(known, one => one[0] == part)) throw new InvalidOperationException("Pedido desconocido."); var done = new Done(); string system = Path.Combine(windows, "System32");
        if (real && part != "registros")
        {
            const string version = @"SOFTWARE\Microsoft\Windows\CurrentVersion\"; if (There(version + @"Component Based Servicing\RebootPending") || There(version + @"WindowsUpdate\Auto Update\RebootRequired")) { done.Why = "hay una actualización esperando que reinicies"; return done; }
            bool busy = false; try { busy = (bool)Com.Get(Com.New("Microsoft.Update.Installer"), "IsBusy"); } catch (Exception) { } if (busy) { done.Why = "Windows está instalando una actualización"; return done; }
        }
        if (part == "componentes")
        {
            // Sin /ResetBase: las actualizaciones instaladas se pueden seguir desinstalando.
            if (!real) return done; var drive = new DriveInfo(windows.Substring(0, 1)); long before = drive.AvailableFreeSpace; int code = AppRules.Launch("Dism.exe", "/Online /Cleanup-Image /StartComponentCleanup /NoRestart /Quiet"); if (code != 0 && code != 3010) done.Why = "Windows no pudo (código " + code + ")"; done.Bytes = Math.Max(0, drive.AvailableFreeSpace - before); return done;
        }
        if (part == "controladores")
        {
            // Sin /force: si alguna pieza lo está usando, Windows se niega y queda donde estaba.
            if (!real) return done; foreach (Driver one in Old(windows, null)) { int code = AppRules.Launch("pnputil.exe", "/delete-driver " + one.Inf); if (code == 0 || code == 3010) { done.Bytes += one.Bytes; done.Files++; } else done.Failed++; } return done;
        }
        bool stopped = false;
        if (real && part == "descargas")
        {
            // Lo que se guarda para compartirlo con otras PC. Lo borra Windows con su propia orden, que es de PowerShell: se abre solo para esto y se cierra.
            try
            {
                long size = 0; foreach (FileInfo file in new DirectoryInfo(Path.Combine(windows, @"ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache")).GetFiles("*", SearchOption.AllDirectories)) size += file.Length;
                if (size > 0 && AppRules.Launch(@"WindowsPowerShell\v1.0\powershell.exe", "-NoProfile -NonInteractive -Command \"try { Delete-DeliveryOptimizationCache -Force -ErrorAction Stop } catch { exit 1 }\"") == 0) done.Bytes += size;
            }
            catch (Exception) { }
            if (Update() == "Running") { AppRules.Launch("net.exe", "stop wuauserv /y"); stopped = true; if (Update() == "Running") { done.Why = "Windows Update no se dejó detener"; return done; } }
        }
        try { foreach (FileInfo file in Files(windows, part)) { long size = file.Length; try { file.Attributes = FileAttributes.Normal; file.Delete(); done.Bytes += size; done.Files++; } catch (Exception) { done.Failed++; } } }
        finally { if (stopped) AppRules.Launch("net.exe", "start wuauserv"); }
        return done;
    }
    private static string Update() { try { return WinQuery.Ask(@"root\cimv2", "SELECT State FROM Win32_Service WHERE Name='wuauserv'", "State")[0]["State"] as string; } catch (Exception) { return ""; } }

    // Pide permiso una sola vez para todo lo elegido. Nada: no diste permiso.
    public static Dictionary<string, Done> Ask(string folder, List<string> parts, Action<string> says)
    {
        if (says != null) says(parts.Contains("componentes") ? "Windows está quitando lo viejo. Puede tardar varios minutos…" : "Limpiando lo que dejó Windows…"); var all = new Dictionary<string, Done>(); foreach (string part in parts) all[part] = new Done { Why = "no terminó" };
        try
        {
            Hashtable said = Raised.Send(folder, "limpiar", parts.ConvertAll(one => (object)new Hashtable { { "Parte", one } }).ToArray()); object[] why = Data.Many(said["Errores"]), bytes = Data.Many(said["Bytes"]), files = Data.Many(said["Archivos"]), failed = Data.Many(said["Fallidos"]);
            for (int i = 0; i < parts.Count && i < why.Length; i++) all[parts[i]] = new Done { Why = why[i] as string ?? "", Bytes = Data.Long(bytes[i]), Files = (int)Data.Long(files[i]), Failed = (int)Data.Long(failed[i]) };
        }
        catch (System.ComponentModel.Win32Exception) { return null; } catch (InvalidOperationException) { }
        return all;
    }
}

// ---------------------------------------------------------------- Cerrar un programa y volver a abrirlo

public static class Plain
{
    public static bool Elevated() { using (WindowsIdentity me = WindowsIdentity.GetCurrent()) return new WindowsPrincipal(me).IsInRole(WindowsBuiltInRole.Administrator); }
    // Abre algo sin heredar los permisos de administrador: se lo pide al escritorio de Windows, que corre sin ellos.
    public static void Open(string file, string arguments, string folder)
    {
        if (!Elevated()) { var start = new ProcessStartInfo(file, arguments ?? "") { UseShellExecute = true }; if (!string.IsNullOrEmpty(folder)) start.WorkingDirectory = folder; using (Process.Start(start)) { } return; }
        // Si el escritorio no responde no se abre: peor sería abrirlo con permisos de más.
        object shell = Desktop(); if (shell == null) throw new InvalidOperationException("No pude abrirlo sin permisos de administrador."); Com.Call(shell, "ShellExecute", file, arguments ?? "", folder ?? "", "open", 1);
    }
    public static object Desktop()
    {
        object windows = Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("9BA05972-F6A8-11CF-A442-00A0C90A8F39"))); var with = new object[] { 0, null, 8, 0, 1 }; var back = new System.Reflection.ParameterModifier(5); back[0] = back[1] = back[3] = true;
        object found = windows.GetType().InvokeMember("FindWindowSW", System.Reflection.BindingFlags.InvokeMethod, null, windows, with, new[] { back }, null, null); return found == null ? null : Com.Get(Com.Get(found, "Document"), "Application");
    }
}

public sealed class AppDoor
{
    public sealed class Running { public int Id, Parent; public string Name, Path, Line; }
    public sealed class Reopen { public string Path, Store, Arguments; }
    public string Name, Why; public bool Closed; public readonly List<Reopen> Back = new List<Reopen>(); private AppCloser closer; private bool direct, firefox; private DateTime since;

    // Procesos de la app que se pueden cerrar. Nada si hay alguno que no es del usuario, es de administrador o no es seguro que sea de ella.
    public static List<Running> Processes(CacheEntry entry)
    {
        if (!Cleaner.Closable(entry)) return null; int me, session; using (Process own = Process.GetCurrentProcess()) { me = own.Id; session = own.SessionId; } string windows = WindowsParts.Windows + "\\"; var found = new List<Running>();
        foreach (Hashtable one in WinQuery.Ask(@"root\cimv2", "SELECT ProcessId, ParentProcessId, Name, ExecutablePath, CommandLine, SessionId FROM Win32_Process", "ProcessId", "ParentProcessId", "Name", "ExecutablePath", "CommandLine", "SessionId"))
        {
            string name = Regex.Replace(one["Name"] as string ?? "", @"\.exe$", "", RegexOptions.IgnoreCase), path = one["ExecutablePath"] as string; if (!Regex.IsMatch(name.ToLowerInvariant(), entry.Process, RegexOptions.IgnoreCase)) continue; int id = (int)WinQuery.Long(one["ProcessId"]);
            if (id == me || WinQuery.Long(one["SessionId"]) != session || string.IsNullOrEmpty(path) || path.StartsWith(windows, StringComparison.OrdinalIgnoreCase)) return null;
            if (!string.IsNullOrEmpty(entry.Key) && !Regex.Replace(path.ToLowerInvariant(), "[^a-z0-9]", "").Contains(entry.Key)) return null; found.Add(new Running { Id = id, Parent = (int)WinQuery.Long(one["ParentProcessId"]), Name = name, Path = path, Line = one["CommandLine"] as string ?? "" });
        }
        return found;
    }
    // Windows reutiliza los números: tiene que ser el mismo programa.
    private static List<int> Alive(List<Running> some) { var left = new List<int>(); foreach (Running one in some) try { using (Process live = Process.GetProcessById(one.Id)) if (!live.HasExited && string.Equals(live.ProcessName, one.Name, StringComparison.OrdinalIgnoreCase)) left.Add(one.Id); } catch (Exception) { } return left; }
    private static bool Gone(List<Running> some) { for (int i = 0; i < 20; i++) { if (Alive(some).Count == 0) return true; Thread.Sleep(250); } return Alive(some).Count == 0; }

    // Con qué argumentos se vuelve a abrir. seen: tenía una ventana a la vista.
    public static string Arguments(string line, bool seen, bool browser)
    {
        string rest = Regex.Replace(line ?? "", "^\\s*(\"[^\"]*\"|\\S+)\\s*", "").Trim();
        if (browser)
        {
            // Se conservan las opciones (por ejemplo, el perfil) y no la página con la que se abrió.
            var kept = new List<string>(); foreach (Match one in Regex.Matches(rest, "(?:^|\\s)(--(?!single-argument|restore-last-session|no-startup-window)[^\\s\"=]+(?:=(?:\"[^\"]*\"|\\S+))?|\"--[^\"]+\")")) kept.Add(one.Groups[1].Value); kept.Add(seen ? "--restore-last-session" : "--no-startup-window"); return string.Join(" ", kept.ToArray());
        }
        // Arrancó escondida con Windows pero la estabas usando: vuelve con su ventana.
        return seen && Regex.IsMatch(rest, "minimi|hidden|tray|background|startup|autostart|autorun|silent", RegexOptions.IgnoreCase) ? "" : rest;
    }

    // La carpeta de datos del navegador que se limpia, y la que usa un proceso si se le indicó otra.
    private static string Home(CacheEntry entry) { foreach (string path in entry.Paths) { int at = path.IndexOf(@"\User Data\", StringComparison.OrdinalIgnoreCase); if (at > 0) return path.Substring(0, at + 10); } return ""; }
    public static string Apart(string line) { Match one = Regex.Match(line ?? "", "\"--user-data-dir=([^\"]+)\"|--user-data-dir=(?:\"([^\"]+)\"|(\\S+))"); return (one.Groups[1].Value + one.Groups[2].Value + one.Groups[3].Value).TrimEnd('\\'); }
    // Un navegador abierto con otra carpeta (el que maneja un asistente o una prueba) no tiene nada que ver con lo que se limpia: queda abierto.
    public static List<Running> Mine(List<Running> all, string home)
    {
        if (home.Length == 0) return all; var ids = new HashSet<int>(all.ConvertAll(one => one.Id)); var other = new HashSet<int>(); foreach (Running one in all) if (!ids.Contains(one.Parent)) { string apart = Apart(one.Line); if (apart.Length > 0 && !apart.Equals(home, StringComparison.OrdinalIgnoreCase)) other.Add(one.Id); }
        if (other.Count == 0) return all; for (bool more = true; more; ) { more = false; foreach (Running one in all) if (other.Contains(one.Parent) && other.Add(one.Id)) more = true; } return all.FindAll(one => !other.Contains(one.Id));
    }
    // Cuántos perfiles estaban abiertos a la vez.
    public static int Profiles(string home)
    {
        try { using (var stream = new FileStream(home.TrimEnd((char)92) + @"\Local State", FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete)) using (var reader = new StreamReader(stream, System.Text.Encoding.UTF8)) return Regex.Matches(Regex.Match(reader.ReadToEnd(), "\"last_active_profiles\"\\s*:\\s*\\[([^\\]]*)\\]").Groups[1].Value, "\"[^\"]*\"").Count; } catch (Exception) { return 0; }
    }
    // Con varios perfiles abiertos, nombrar uno haría volver solo ese.
    public static string Everyone(string arguments) { return Regex.Replace(Regex.Replace(arguments, "\"--profile-directory=[^\"]*\"|--profile-directory=(?:\"[^\"]*\"|\\S+)", ""), "\\s+", " ").Trim(); }
    // Firefox recupera las pestañas una vez si se lo piden en sus preferencias, con el programa cerrado; él mismo lo apaga al abrir. Solo en los perfiles que se acaban de cerrar.
    public static int Resume(string profiles, DateTime since)
    {
        int made = 0; if (!Directory.Exists(profiles)) return 0;
        foreach (string one in Directory.GetDirectories(profiles)) try { string saved = Path.Combine(one, "sessionstore.jsonlz4"), file = Path.Combine(one, "prefs.js"); if (!File.Exists(file) || !File.Exists(saved) || File.GetLastWriteTime(saved) < since) continue; File.AppendAllText(file, "\r\nuser_pref(\"browser.sessionstore.resume_session_once\", true);\r\n", new System.Text.UTF8Encoding(false)); made++; } catch (Exception) { }
        return made;
    }

    // Cierra la app y guarda lo necesario para volver a abrirla. Si no se deja, no fuerza y avisa en Why.
    public static AppDoor Close(CacheEntry entry, Action<string> says)
    {
        var door = new AppDoor { Name = entry.Name }; List<Running> all = Processes(entry); if (all == null) { door.Why = "no la puedo cerrar yo"; return door; } if (all.Count == 0) { door.Closed = true; return door; }
        string home = Home(entry); int total = all.Count; all = Mine(all, home); if (all.Count == 0) { door.Closed = true; return door; } bool several = home.Length > 0 && Profiles(home) > 1; door.direct = several || all.Count < total; door.since = DateTime.Now.AddSeconds(-2); if (says != null) says("Cerrando " + entry.Name + "…");
        int[] ids = all.ConvertAll(one => one.Id).ToArray(); bool seen = AppCloser.WithWindows(ids, true).Length > 0; List<Running> mains = all.FindAll(one => Array.IndexOf(ids, one.Parent) < 0);
        foreach (Running one in mains)
        {
            if (door.Back.Exists(x => string.Equals(x.Path, one.Path, StringComparison.OrdinalIgnoreCase))) continue; string file = Path.GetFileName(one.Path).ToLowerInvariant(); bool browser = Array.IndexOf(new[] { "chrome.exe", "msedge.exe", "brave.exe", "vivaldi.exe", "opera.exe" }, file) >= 0;
            string with = Arguments(one.Line, seen, browser); if (browser && several) with = Everyone(with); if (file == "firefox.exe") { door.firefox = seen; with = Regex.Replace(with, "(?:^|\\s)(?:-osint|-url\\s+\\S+|\"?https?://\\S+)", "").Trim(); }
            door.Back.Add(new Reopen { Path = one.Path, Store = AppCloser.StoreId(one.Id), Arguments = with });
        }
        var targets = new List<int>(mains.ConvertAll(one => one.Id)); foreach (int id in AppCloser.WithWindows(ids, false)) if (!targets.Contains(id)) targets.Add(id); door.closer = new AppCloser(); door.closer.Close(targets.ToArray());
        if (!Gone(all))
        {
            List<int> alive = Alive(all); if (AppCloser.WithWindows(alive.ToArray(), true).Length > 0) { door.Why = "no se quiso cerrar (puede tener algo sin guardar)"; return door; }
            // Quedó solo en la bandeja, sin ninguna ventana: no hay nada sin guardar a la vista.
            foreach (int id in alive) try { using (Process one = Process.GetProcessById(id)) one.Kill(); } catch (Exception) { } if (!Gone(all)) { door.Why = "no se quiso cerrar"; return door; }
        }
        door.Closed = true; return door;
    }
    private static bool Up(string path) { foreach (Process one in Process.GetProcessesByName(Path.GetFileNameWithoutExtension(path))) using (one) try { if (string.Equals(one.MainModule.FileName, path, StringComparison.OrdinalIgnoreCase)) return true; } catch (Exception) { } return false; }

    // Falso si algo no se pudo volver a abrir.
    public bool Open(Action<string> says)
    {
        bool all = true;
        try
        {
            if (Back.Count == 0) return true; if (says != null) says("Volviendo a abrir " + Name + "…");
            if (firefox && Closed) Resume(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), @"Mozilla\Firefox\Profiles"), since);
            // Primero Windows: los navegadores le dejan dicho cómo recuperar sus ventanas. Con permisos de administrador no: las apps los heredarían.
            if (closer != null && !direct && !Plain.Elevated()) { closer.Restart(); Thread.Sleep(500); }
            foreach (Reopen one in Back) { if (!direct && Up(one.Path)) continue; try { if (one.Store.Length > 0) Plain.Open(Path.Combine(WindowsParts.Windows, "explorer.exe"), "shell:AppsFolder\\" + one.Store, null); else Plain.Open(one.Path, one.Arguments, Path.GetDirectoryName(one.Path)); } catch (Exception) { all = false; } }
        }
        finally { if (closer != null) { closer.Dispose(); closer = null; } }
        return all;
    }
}

// ---------------------------------------------------------------- Limpieza a fondo de un disco

public sealed class DeepItem { public string Id, Name, Text; public long Bytes; public bool On, Unmeasured; public List<CacheRow> Rows = new List<CacheRow>(); }
public sealed class DeepResult { public List<CacheResult> Clean = new List<CacheResult>(); public List<SpacePart> Space = new List<SpacePart>(); public string Drive; public long Before, Now, Bytes; }

public static class DeepClean
{
    // Los discos donde se puede: los internos, con el de Windows primero.
    public static List<string> Drives() { string system = Path.GetPathRoot(Environment.SystemDirectory); var all = new List<string> { system }; foreach (DriveInfo one in DriveInfo.GetDrives()) if (one.IsReady && one.DriveType == DriveType.Fixed && !one.Name.Equals(system, StringComparison.OrdinalIgnoreCase)) all.Add(one.Name); return all; }

    public static List<DeepItem> Find(string folder, string root, Action<string> says)
    {
        var by = new Cleaner(folder); bool system = root.Equals(by.root, StringComparison.OrdinalIgnoreCase); List<CacheRow> rows = by.Measure(by.Only(by.All(by.Low(new DriveInfo(root))), root), says); List<SpacePart> space = new List<SpacePart>(); if (system) { if (says != null) says("Mirando lo que guarda Windows…"); space = WindowsSpace.Info(null); }
        long bin = 0; try { bin = DriveRecycleBin.Query(root).Bytes; } catch (Exception) { } return Plan(by, rows, space, bin, root);
    }
    // Todo lo que se puede liberar, junto. Viene marcado solo lo que se vuelve a crear solo; lo que no tiene vuelta lo elige la persona.
    public static List<DeepItem> Plan(Cleaner by, List<CacheRow> rows, List<SpacePart> space, long bin, string root)
    {
        var plan = new List<DeepItem>(); Action<string, string, string, bool, List<CacheRow>> add = (id, name, text, on, some) => plan.Add(new DeepItem { Id = id, Name = name, Text = text, On = on, Rows = some, Bytes = some.Sum(one => one.Bytes), Unmeasured = some.Exists(one => one.Unmeasured) });
        List<CacheRow> ours = rows.FindAll(one => (one.Bytes > 0 || one.Unmeasured) && by.Level(one.Entry.Category) != "Nunca" && (one.Entry.Admin != null || one.Entry.Paths.Exists(path => path.StartsWith(root, StringComparison.OrdinalIgnoreCase)))), open = ours.FindAll(one => one.Open), free = ours.FindAll(one => !one.Open);
        Func<List<CacheRow>, string> names = some => string.Join(", ", some.OrderByDescending(one => one.Bytes).Take(4).Select(one => one.Entry.Name).Distinct().ToArray()) + (some.Count > 4 ? " y más" : ""); Func<CacheRow, List<CacheRow>> alone = one => new List<CacheRow> { one };
        List<CacheRow> caches = free.FindAll(one => one.Entry.Admin == null && Array.IndexOf(new[] { "temporales", "compilado", "paquetes" }, one.Entry.Category) < 0), temporary = free.FindAll(one => one.Entry.Category == "temporales" && one.Entry.Id != "tmp:raiz");
        if (caches.Count > 0) add("programas", "Cachés de programas", names(caches) + ". Se vuelven a crear solas.", true, caches); if (temporary.Count > 0) add("temporales", "Archivos temporales", "Lo que los programas dejaron y nadie tocó en días.", true, temporary);
        foreach (CacheRow one in free.FindAll(x => x.Entry.Id == "tmp:raiz")) add("raiz|temp", one.Entry.Name, "Lo que hay en " + one.Entry.Paths[0] + " y nadie tocó en una semana. Fijate que no guardes nada tuyo ahí.", false, alone(one));
        foreach (CacheRow one in free.FindAll(x => x.Entry.Category == "compilado").OrderByDescending(x => x.Bytes)) add("todo|" + one.Entry.Id, one.Entry.Name, "No perdés nada: la próxima compilación tarda más, porque se arma de nuevo.", true, alone(one));
        foreach (CacheRow one in free.FindAll(x => x.Entry.Category == "paquetes")) add("todo|" + one.Entry.Id, one.Entry.Name, "El navegador sigue andando igual. La próxima actualización baja entera, en lugar de solo lo que cambió, y después lo vuelve a guardar.", false, alone(one));
        foreach (CacheRow one in free.FindAll(x => x.Entry.Admin != null)) add("windows|" + one.Entry.Admin, one.Entry.Name, one.Entry.Paths[0], one.Entry.Admin != "controladores", alone(one));
        // Solo lo que no cambia cómo funciona Windows. La hibernación, los puntos de restauración y la compresión se eligen aparte, en su tarjeta.
        foreach (SpacePart one in space.FindAll(x => x.Id == "anterior" || x.Id == "sobras")) plan.Add(new DeepItem { Id = "espacio|" + one.Id, Name = one.Name, Text = one.Text, Bytes = Math.Max(0, one.Bytes), On = one.Id == "sobras", Unmeasured = one.Bytes < 0 });
        if (bin > 0) plan.Add(new DeepItem { Id = "papelera", Name = "Papelera", Text = "Lo que borraste y todavía se puede recuperar. Después de esto, no.", Bytes = bin });
        if (open.Count > 0) plan.Add(new DeepItem { Id = "abiertas", Name = "Está abierto y lo salto", Text = names(open) + ". Cerralos antes si querés que los limpie también.", Bytes = open.Sum(one => one.Bytes) }); return plan;
    }
    // Para liberar una cantidad: la combinación que llega con lo que menos sobra, solo entre lo que se vuelve a crear solo. Si no alcanza, las marca todas y dice cuánto falta; lo que no tiene vuelta no lo elige nunca.
    public static long Choose(List<DeepItem> plan, ICollection<string> safe, long goal)
    {
        List<DeepItem> can = plan.FindAll(one => one.Id != "abiertas" && one.Bytes > 0 && safe.Contains(one.Id)).OrderByDescending(one => one.Bytes).ToList(); foreach (DeepItem one in plan) one.On = false; long all = can.Sum(one => one.Bytes);
        if (all <= goal) { foreach (DeepItem one in can) one.On = true; return Math.Max(0, goal - all); }
        // Con los más grandes se puede probar todo; de los chicos se suma de mayor a menor.
        List<DeepItem> big = can.Take(14).ToList(), small = can.Skip(14).ToList(), best = null; long most = long.MaxValue;
        for (int mask = 0; mask < 1 << big.Count; mask++)
        {
            long sum = 0; int count = 0; for (int i = 0; i < big.Count; i++) if ((mask >> i & 1) != 0) { sum += big[i].Bytes; count++; } int next = 0; while (sum < goal && next < small.Count) sum += small[next++].Bytes; if (sum < goal || sum > most || (sum == most && best != null && count + next >= best.Count)) continue;
            most = sum; best = new List<DeepItem>(); for (int i = 0; i < big.Count; i++) if ((mask >> i & 1) != 0) best.Add(big[i]); best.AddRange(small.Take(next));
        }
        foreach (DeepItem one in best) one.On = true; return 0;
    }
    public static string Advice(DeepItem one, bool on) { return one.Id == "abiertas" ? "Cerralo antes" : on ? "Conviene" : "Elegís vos"; }

    public static DeepResult Run(string folder, List<DeepItem> plan, string root, Action<string> says)
    {
        var drive = new DriveInfo(root); var done = new DeepResult { Drive = root.TrimEnd('\\'), Before = drive.AvailableFreeSpace }; var entries = new List<CacheEntry>(); foreach (DeepItem one in plan) foreach (CacheRow row in one.Rows) entries.Add(row.Entry);
        if (entries.Count > 0) done.Clean = new Cleaner(folder).Clean(entries, "A fondo", says); foreach (DeepItem one in plan) if (one.Id.StartsWith("espacio|", StringComparison.Ordinal)) done.Space.Add(new SpacePart { Id = one.Id.Substring(8), Name = one.Name }); if (done.Space.Count > 0) WindowsSpace.Shrink(folder, done.Space, says ?? delegate { }); long bin = 0;
        if (plan.Exists(one => one.Id == "papelera"))
        {
            if (says != null) says("Vaciando la Papelera…"); try { DriveRecycleBin.Usage use = DriveRecycleBin.Query(root); DriveRecycleBin.Empty(IntPtr.Zero, root); bin = use.Bytes; Records.Log(folder, "Papelera (A fondo)", root, bin, use.Items == 1 ? "1 elemento" : use.Items + " elementos"); Records.Freed(folder, bin, "Papelera (A fondo)"); } catch (Exception) { }
        }
        done.Now = drive.AvailableFreeSpace; done.Bytes = done.Clean.Sum(one => one.Bytes) + done.Space.Sum(one => one.Bytes) + bin; return done;
    }
    public static string Skipped(List<CacheResult> some) { string text = ""; foreach (var group in some.FindAll(one => one.Skipped).GroupBy(one => one.Reason)) text += " Omití " + string.Join(", ", group.Select(one => one.Name).ToArray()) + ": " + group.Key + "."; return text; }
    public static string Say(DeepResult done)
    {
        string text = "Liberé " + Data.Size(done.Bytes) + ". " + done.Drive + " tenía " + Data.Size(done.Before) + " libres y ahora tiene " + Data.Size(done.Now) + "."; foreach (SpacePart one in done.Space) if (!string.IsNullOrEmpty(one.Why)) text += " " + one.Name + ": " + one.Why + "."; return text + Skipped(done.Clean);
    }
}

// ---------------------------------------------------------------- Limpieza automática

// Por qué para la limpieza automática: un juego o algo a pantalla completa, un programa pesado, o que volviste. Se puede preguntar por cada archivo: mira de verdad una vez por segundo.
public sealed class CleanWatch
{
    public const int Heavy = 50, Times = 5; public static Func<bool> Playing = () => false;
    public string Why = ""; public Func<bool> Busy; public Func<int> Idle, Others; public Func<DateTime> Now = () => DateTime.Now; public Action<int> Wait = seconds => System.Threading.Thread.Sleep(1000 * seconds);
    private readonly bool low; private bool away, begun; private DateTime next = DateTime.MinValue; private int loaded;
    public CleanWatch(bool low)
    {
        this.low = low; Busy = () => Playing() || Presence.IsBusy(); Idle = Presence.IdleSeconds;
        // Lo que usan los demás: el total de la PC menos lo que gasta la propia limpieza.
        var meter = new LoadMeter(); var clock = System.Diagnostics.Stopwatch.StartNew(); var me = System.Diagnostics.Process.GetCurrentProcess(); double spent = me.TotalProcessorTime.TotalSeconds, at = 0;
        Others = () => { me.Refresh(); double now = clock.Elapsed.TotalSeconds, used = me.TotalProcessorTime.TotalSeconds; int own = (int)(100 * (used - spent) / Math.Max(0.1, now - at) / Environment.ProcessorCount); spent = used; at = now; return Math.Max(0, meter.Cpu() - own); };
    }
    public bool Go()
    {
        if (Why.Length > 0) return false; DateTime now = Now(); if (now < next) return true; next = now.AddSeconds(1);
        try
        {
            int idle = Idle(); if (!begun) { begun = true; away = idle >= 180; } if (Busy()) { Why = "juego"; return false; } if (!low && Activity.Hold(now)) { Why = "pesado"; return false; } if (!AutoClean.Keep(away, low, false, idle)) { Why = "volviste"; return false; }
            // Con el disco casi lleno solo la para un juego: hacer lugar apura más.
            // La IA generando no cuenta como programa pesado.
            loaded = !low && Activity.Now.Kind != "ia" && Others() >= Heavy ? loaded + 1 : 0; if (loaded >= Times) { Why = "pesado"; return false; }
        }
        catch (Exception) { } return true;
    }
    // Antes de retomar: tres segundos mirando. Si no está tranquila, queda para después.
    public bool Calm() { for (int i = 0; i < 3; i++) { if (!Go()) return false; Wait(1); } if (loaded < 2) return true; Why = "pesado"; return false; }
}

public sealed class AutoSummary { public string Cut = ""; public long Caches, Bin, Kept; public int Expired, Moved, Pending; public List<string> Skipped = new List<string>(), Left = new List<string>(); }
public sealed class AutoLine { public string Group, Name, Note; public long Bytes; }

public sealed class AutoClean
{
    private const long MB = 1048576, GB = 1024 * MB; private readonly string folder; private readonly Cleaner by;
    public AutoClean(string folder) { this.folder = folder; by = new Cleaner(folder); }
    private Hashtable settings { get { return by.settings; } }
    private static DateTime When(object text) { DateTime when; return DateTime.TryParse(text as string, out when) ? when : DateTime.MinValue; }
    private int BinDays { get { return settings["DiasPapelera"] == null ? 30 : (int)Data.Long(settings["DiasPapelera"]); } }
    private static string Items(long count, int days) { return (count == 1 ? "1 elemento" : count + " elementos") + " de más de " + days + " días"; }

    // Lo que la limpieza automática aprende: cuánta basura hay ahora y qué cachés se vuelven a llenar enseguida. Al lado de los ajustes.
    public Hashtable Memory() { Hashtable all = Data.Read(Path.Combine(folder, "limpiador.json")); if (!(all["Caches"] is Hashtable)) all["Caches"] = new Hashtable(StringComparer.CurrentCultureIgnoreCase); return all; }
    private void Save(Hashtable all) { Data.Update(Path.Combine(folder, "limpiador.json"), old => all); }

    // Una caché que después de tres limpiezas volvió a llenarse está en uso: vaciarla solo hace más lento al programa. La dejo un mes.
    // Con poco lugar, si pesa mucho o si son temporales, se limpia igual. Anota en memory lo que ve; devuelve los Id que conviene dejar.
    public static List<string> Busy(List<CacheRow> rows, Hashtable memory, bool low, DateTime now)
    {
        var left = new List<string>(); var all = (Hashtable)memory["Caches"];
        foreach (CacheRow row in rows)
        {
            if (row.Open || row.Entry.Category == "temporales") continue; string id = row.Entry.Id; var was = all[id] as Hashtable;
            if (was != null && Data.Long(was["Bytes"]) >= 100 * MB) { bool back = (now - When(was["Fecha"])).TotalDays <= 10 && row.Bytes >= 0.6 * Data.Long(was["Bytes"]); was["Vuelve"] = back ? Data.Long(was["Vuelve"]) + 1 : Math.Max(0, Data.Long(was["Vuelve"]) - 1); }
            if (was != null && !low && row.Bytes < 2 * GB && (was["Dejada"] != null || Data.Long(was["Vuelve"]) >= 3)) { if (was["Dejada"] == null) was["Dejada"] = now.ToString("o"); if ((now - When(was["Dejada"])).TotalDays < 30) { left.Add(id); continue; } was["Vuelve"] = 0L; }
            all[id] = new Hashtable(StringComparer.CurrentCultureIgnoreCase) { { "Fecha", now.ToString("o") }, { "Bytes", row.Bytes }, { "Vuelve", was == null ? 0L : Data.Long(was["Vuelve"]) }, { "Dejada", null } };
        }
        return left;
    }

    // Seguir limpiando sola, o dejar el resto para después: con un juego o algo a pantalla completa se corta siempre; si volviste a la compu, también, salvo que falte lugar. Si ya la estabas usando cuando empezó, sigue de fondo.
    public static bool Keep(bool away, bool low, bool busy, int idle) { return !busy && (low || !away || idle >= 20); }
    private List<CacheEntry> Own(bool low) { return by.Catalog(low).FindAll(one => by.Level(one.Category) == "Automatico"); }
    // Lo que quedó sin limpiar porque su programa estaba abierto, o porque volviste: se retoma apenas se puede, sin esperar a la semana que viene.
    private static List<object> Waiting(List<CacheRow> rows, List<CacheResult> made) { var left = new List<object>(); for (int i = 0; i < rows.Count && i < made.Count; i++) if (made[i].Cut || (made[i].Skipped && rows[i].Bytes >= 100 * MB)) left.Add(rows[i].Entry.Id); return left; }
    // La cortó un juego o un programa pesado: no espera tres horas. A los diez minutos, con la PC libre hace cinco, prueba de nuevo; si la vuelven a cortar, espera el doble, hasta una hora.
    public static bool WasCut(Hashtable memory) { string why = memory["Cortada"] as string; return why == "juego" || why == "pesado"; }
    public static DateTime Again(Hashtable memory) { return When(memory["PendientesFecha"]).AddMinutes(WasCut(memory) ? Math.Min(60, 10 * Math.Pow(2, Math.Min(5, Math.Max(0, Data.Long(memory["Cortes"]) - 1)))) : 180); }
    private static void Note(Hashtable memory, CleanWatch watch, bool rest) { memory["Cortada"] = watch == null || watch.Why.Length == 0 ? null : watch.Why; memory["Cortes"] = WasCut(memory) ? Data.Long(memory["Cortes"]) + 1 : 0L; memory["Resto"] = rest; }
    public static bool PendingDue(Hashtable memory, int idle, DateTime now) { if (WasCut(memory)) return idle >= 300 && now >= Again(memory); return Array.Exists(Data.Many(memory["Pendientes"]), one => one != null) && idle >= 180 && (now - When(memory["PendientesFecha"])).TotalHours >= 3; }
    private void Pending(Hashtable memory, List<object> left) { memory["Pendientes"] = left.ToArray(); memory["PendientesFecha"] = DateTime.Now.ToString("o"); Save(memory); }
    public AutoSummary RunPending(Action<string> says)
    {
        var done = new AutoSummary(); Hashtable was = Memory(); object[] waiting = Data.Many(was["Pendientes"]); bool rest = was["Resto"] is bool && (bool)was["Resto"]; if (waiting.Length == 0 && !rest && !WasCut(was)) return done; bool low = by.Low(new DriveInfo(by.root)); CleanWatch watch = Watch(low);
        // Si la PC sigue cargada ni empieza a medir.
        if (!watch.Calm()) { Note(was, watch, rest); Pending(was, new List<object>(waiting)); done.Cut = watch.Why; done.Pending = waiting.Length; return done; }
        List<string> running = Cleaner.Running();
        // Las que siguen abiertas ni se miden. Si mientras tanto cambiaste el nivel de su grupo, salen de la lista.
        List<CacheEntry> mine = Own(false).FindAll(one => Array.Exists(waiting, id => string.Equals(id as string, one.Id, StringComparison.OrdinalIgnoreCase))), open = mine.FindAll(one => Cleaner.IsOpen(one.Process, running)), free = mine.FindAll(one => !Cleaner.IsOpen(one.Process, running)); var left = new List<object>(); foreach (CacheEntry one in open) left.Add(one.Id);
        if (free.Count > 0) { List<CacheRow> rows = by.Measure(free, says).FindAll(one => one.Bytes > 0).OrderByDescending(one => one.Bytes).ToList(); List<CacheResult> made = rows.Count == 0 ? new List<CacheResult>() : by.Clean(rows.ConvertAll(one => one.Entry), "Automática", says, false, watch.Go); done.Caches = made.Sum(one => one.Bytes); left.AddRange(Waiting(rows, made)); }
        if (rest && watch.Go()) { Rest(done, "Automática", says, watch.Go); rest = watch.Why.Length > 0; }
        Hashtable memory = Memory(); Note(memory, watch, rest); Pending(memory, left); done.Cut = watch.Why; done.Pending = left.Count; return done;
    }

    // Cuánta basura hay para limpiar sola. Se mide una vez por día, de fondo.
    public static bool JunkDue(Hashtable memory, DateTime now) { var junk = memory["Basura"] as Hashtable; return junk == null || (now - When(junk["Fecha"])).TotalHours >= 20; }
    public void SaveJunk()
    {
        List<CacheRow> rows = by.Measure(Own(false), null); Hashtable memory = Memory(), known = (Hashtable)memory["Caches"]; long bytes = 0; foreach (CacheRow one in rows) { var was = known[one.Entry.Id] as Hashtable; if (!one.Open && (was == null || was["Dejada"] == null)) bytes += one.Bytes; }
        memory["Basura"] = new Hashtable { { "Fecha", DateTime.Now.ToString("o") }, { "Bytes", bytes } }; Save(memory);
    }
    // ¿Toca buscar sugerencias con la ventana cerrada? Una vez por día como mucho, y solo si pasó la semana entre un aviso y otro.
    public static bool IdeasDue(Hashtable settings, DateTime now) { Func<object, double> since = date => { DateTime when; return DateTime.TryParse(date as string, out when) && when <= now ? (now - when).TotalDays : double.MaxValue; }; return since(settings["UltimoAvisoSugerencias"]) >= 7 && since(settings["UltimoAnalisis"]) >= 1; }
    // idle: segundos sin tocar la compu; negativo, sin mirarlo.
    public bool Due(int idle)
    {
        if (settings["AutoLimpieza"] is bool && !(bool)settings["AutoLimpieza"]) return false; if (string.IsNullOrEmpty(settings["UltimaAutoLimpieza"] as string)) return true; var drive = new DriveInfo(by.root); DateTime last = When(settings["UltimaAutoLimpieza"]); double since = (DateTime.Now - last).TotalDays; bool away = idle < 0 || idle >= 180;
        // Con poco lugar no espero la semana, pero tampoco insisto a cada rato: lo que se podía borrar ya se borró.
        if (drive.AvailableFreeSpace < (settings["UmbralGB"] == null ? 20 : Data.Long(settings["UmbralGB"])) * GB) return since >= 1 || (since >= 0.25 && away);
        // Se juntó basura de verdad: el 2 % del disco, entre 2 y 10 GB. Se limpia cuando no estás usando la compu.
        if (since >= 1 && away && Plenty(drive, last)) return true;
        // Sin la IA: una vez por semana, sin más vueltas.
        if (!File.Exists(Path.Combine(folder, "ia", "modelo.json"))) return since >= 7;
        // Con la IA: si al ritmo actual el disco se llena en menos de dos semanas, me adelanto.
        if (!(since >= 7 || (since >= 1 && Filling(drive)))) return false;
        // Y prefiero limpiar cuando no estás usando la compu. Si pasaron 9 días, limpio igual.
        return !(idle >= 0 && idle < 180 && since < 9);
    }

    private bool Plenty(DriveInfo drive, DateTime last) { var junk = Memory()["Basura"] as Hashtable; return junk != null && When(junk["Fecha"]) > last && Data.Long(junk["Bytes"]) >= Math.Min(10 * GB, Math.Max(2 * GB, 0.02 * drive.TotalSize)); }
    private bool Filling(DriveInfo drive) { int? full = null; try { long perDay; new HistoryData(Data.Read(Path.Combine(folder, "historial.json"))).Forecast(by.root, drive.AvailableFreeSpace, DateTime.Now, out perDay, out full); } catch (Exception) { } return full.HasValue && full.Value > 0 && full.Value <= 14; }
    // Desde cuándo puede tocar limpiar, con las mismas reglas que Due: al día siguiente si falta lugar o se juntó basura; si no, a la semana.
    public DateTime Next(DateTime now)
    {
        DateTime last = When(settings["UltimaAutoLimpieza"]); if (last == DateTime.MinValue) return now; var drive = new DriveInfo(by.root);
        bool soon = drive.AvailableFreeSpace < (settings["UmbralGB"] == null ? 20 : Data.Long(settings["UmbralGB"])) * GB || Plenty(drive, last) || (File.Exists(Path.Combine(folder, "ia", "modelo.json")) && Filling(drive)); return last.AddDays(soon ? 1 : 7);
    }

    private List<string> AutoIdeas() { var levels = settings["Niveles"] as Hashtable; var some = new List<string>(); foreach (string[] one in Suggester.Categories) if (levels != null && levels[one[0]] as string == "Automatico" && !Suggester.AlwaysAsk(one[0])) some.Add(one[0]); return some; }

    // Hace todo lo que está en nivel Automático. Nada es irreversible salvo las cachés, que las apps vuelven a generar.
    public AutoSummary Run(string origin, Action<string> says)
    {
        // Sola, la app no acorta los plazos aunque falte lugar: eso queda para cuando limpiás vos y lo ves.
        var done = new AutoSummary(); bool yours = origin == "Manual", low = by.Low(new DriveInfo(by.root)); CleanWatch watch = origin == "Automática" ? Watch(low) : null; Func<bool> go = watch == null ? (Func<bool>)null : watch.Go; List<object> left = new List<object>(); List<CacheEntry> own = Own(yours && low);
        if (own.Count > 0)
        {
            List<CacheRow> rows = by.Measure(own, says).FindAll(one => one.Bytes > 0);
            if (!yours)
            {
                try { Hashtable memory = Memory(); List<string> busy = Busy(rows, memory, low, DateTime.Now); memory["Basura"] = null; Save(memory); foreach (CacheRow one in rows) if (busy.Contains(one.Entry.Id)) done.Left.Add(one.Entry.Name); rows.RemoveAll(one => busy.Contains(one.Entry.Id)); } catch (Exception) { }
                // Primero lo que más pesa: si se corta, lo grande ya está hecho.
                rows = rows.OrderByDescending(one => one.Bytes).ToList();
            }
            List<CacheResult> made = by.Clean(rows.ConvertAll(one => one.Entry), origin, says, false, go); done.Caches = made.Sum(one => one.Bytes);
            if (!yours) { left = Waiting(rows, made); done.Pending = left.Count; }
            foreach (CacheResult one in made) if (one.Skipped && one.Reason != "después") done.Skipped.Add(one.Name);
        }
        // Cortada por un juego o un programa pesado: la Papelera y las sugerencias también esperan.
        bool rest = go != null && !go(); if (!rest) { Rest(done, origin, says, go); rest = watch != null && watch.Why.Length > 0; } if (!yours) try { Hashtable memory = Memory(); Note(memory, watch, rest); Pending(memory, left); } catch (Exception) { } if (watch != null) done.Cut = watch.Why;
        // Se leen de nuevo: esto tarda minutos, y con la copia del principio se perdía lo que hubieras cambiado mientras tanto.
        Data.Change(Path.Combine(folder, "ajustes.json"), "UltimaAutoLimpieza", DateTime.Now.ToString("o")); try { Records.Free(folder, null); } catch (Exception) { } return done;
    }
    private static CleanWatch Watch(bool low) { return new CleanWatch(low); }
    // La Papelera vieja, la cuarentena vencida y las sugerencias automáticas.
    private void Rest(AutoSummary done, string origin, Action<string> says, Func<bool> go)
    {
        if (BinDays > 0)
        {
            if (says != null) says("Vaciando lo viejo de la Papelera…"); foreach (string root in by.drives) try { DriveRecycleBin.PurgeResult made = DriveRecycleBin.PurgeOlderThan(root, BinDays); if (made.Items > 0) { done.Bin += made.Bytes; Records.Log(folder, "Papelera (" + origin + ")", root, made.Bytes, Items(made.Items, BinDays)); } } catch (Exception) { }
            if (done.Bin > 0) Records.Freed(folder, done.Bin, "Papelera (" + origin + ")");
        }
        var shelf = new Quarantine(folder); try { shelf.Repair(null); } catch (Exception) { } done.Expired = shelf.Expire(); List<string> ideas = AutoIdeas();
        if (ideas.Count > 0 && (go == null || go())) { var finder = new Suggester(folder); foreach (Suggestion one in finder.Find(says)) { if (go != null && !go()) break; if (ideas.Contains(one.Category) && one.Confidence == "Alta") try { done.Kept += finder.Apply(one, origin); done.Moved++; } catch (Exception) { } } }
    }

    // Lo mismo que haría Run, sin tocar nada: qué limpiaría, qué omitiría y por qué.
    public List<AutoLine> Preview(Action<string> says)
    {
        var lines = new List<AutoLine>(); Action<string, string, long, string> add = (group, name, bytes, note) => lines.Add(new AutoLine { Group = group, Name = name, Bytes = bytes, Note = note });
        List<CacheRow> rows = by.Measure(Own(false), says).FindAll(one => one.Bytes > 0); List<string> busy = Busy(rows, Memory(), by.Low(new DriveInfo(by.root)), DateTime.Now);
        foreach (CacheRow one in rows)
        {
            if (busy.Contains(one.Entry.Id)) add("Cachés", one.Entry.Name, 0, "la dejaría: se vuelve a llenar enseguida (" + Data.Size(one.Bytes) + ")"); else if (one.Open) add("Cachés", one.Entry.Name, 0, "está abierta: la limpiaría cuando la cierres (" + Data.Size(one.Bytes) + ")"); else add("Cachés", one.Entry.Name, one.Bytes, Cleaner.Count(one.Files));
        }
        if (BinDays > 0) { if (says != null) says("Mirando la Papelera…"); foreach (string root in by.drives) try { DriveRecycleBin.PurgeResult old = DriveRecycleBin.MeasureOlderThan(root, BinDays); if (old.Items > 0) add("Papelera", "Papelera de " + root.TrimEnd('\\'), old.Bytes, Items(old.Items, BinDays)); } catch (Exception) { } }
        foreach (Hashtable one in new Quarantine(folder).Items()) { DateTime until; if (DateTime.TryParse(one["Vence"] as string, out until) && until < DateTime.Now) add("Cuarentena vencida", one["Nombre"] as string, Data.Long(one["Bytes"]), "venció el " + until.ToString(Idioma.T("d/M/yyyy"))); }
        List<string> ideas = AutoIdeas(); if (ideas.Count > 0) foreach (Suggestion one in new Suggester(folder).Find(says)) if (ideas.Contains(one.Category) && one.Confidence == "Alta") add("A la cuarentena", one.Name, one.Bytes, one.Reason); return lines;
    }

    public static string Say(AutoSummary done)
    {
        long total = done.Caches + done.Bin + done.Kept; var parts = new List<string>(); if (done.Caches > 0) parts.Add(Data.Size(done.Caches) + " de cachés"); if (done.Bin > 0) parts.Add(Data.Size(done.Bin) + " de la Papelera"); if (done.Kept > 0) parts.Add(Data.Size(done.Kept) + " a la cuarentena");
        string text = total > 0 ? "Liberé " + Data.Size(total) + ": " + string.Join(", ", parts.ToArray()) + "." : "No había nada para limpiar."; if (done.Skipped.Count > 0) text += " Omití " + done.Skipped.Count + (done.Skipped.Count == 1 ? " app abierta." : " apps abiertas."); if (done.Cut == "juego") text += " Paré porque empezaste a jugar: sigo cuando la PC quede libre."; else if (done.Cut == "pesado") text += " Paré porque un programa necesitaba la PC: sigo cuando quede libre."; else if (done.Pending > 0) text += " Lo que quedó lo limpio solo cuando cierres esos programas o dejes la PC libre.";
        if (done.Left.Count == 1) text += " Dejé una caché que se llena enseguida: vaciarla solo hace más lento al programa."; else if (done.Left.Count > 1) text += " Dejé " + done.Left.Count + " cachés que se llenan enseguida: vaciarlas solo hace más lentos a los programas."; if (done.Expired > 0) text += " Borré " + (done.Expired == 1 ? "1 elemento vencido" : done.Expired + " elementos vencidos") + " de la cuarentena."; return text;
    }
}
