using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Reflection;
using System.Security.Principal;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using Microsoft.Win32;

// Desinstalar, forzar, buscar lo que quedó y quitarlo, sin PowerShell: lo mismo que la segunda mitad de Aplicaciones.ps1.
// Los archivos van a la cuarentena y de lo demás se guarda una copia antes: todo se puede volver atrás.

public sealed class Leftover { public string Kind, Path, Value = "", Why; public bool Sure, Admin; public long Bytes; }

// ---------------------------------------------------------------- Qué se puede tocar. También corre con permiso de administrador: no depende de nada más.
public static class AppRules
{
    // Nombres que no identifican a ningún programa: nunca alcanzan para decir que una carpeta es suya.
    public static readonly string[] Generic = ("app apps application aplicacion bin lib data datos common commonfiles client cliente core desktop escritorio games game juegos google microsoft windows nvidia nvidiacorporation intel amd apple adobe " +
        "launcher install installer instalador setup uninstall update updater program programs programfiles programas software tools temp tmp cache logs config packages packagecache system sistema user users usuario public release current latest x64 x86 win64 win32 dist build " +
        "python java node steam steamapps steamlibrary epicgames classes clients policies wow6432node registeredapplications odbc khronos default test prueba").Split(' ');
    public static bool IsGeneric(string token) { return Array.IndexOf(Generic, token) >= 0; }
    private static string Place(Environment.SpecialFolder one) { return Environment.GetFolderPath(one); }
    internal static bool Starts(string text, string with) { return text != null && text.StartsWith(with, StringComparison.OrdinalIgnoreCase); }
    internal static bool There(string path) { return !string.IsNullOrEmpty(path) && (File.Exists(path) || Directory.Exists(path)); }

    // Una carpeta o archivo que puede ser de una sola app: nunca una carpeta del sistema, del usuario ni una que las contenga.
    public static bool FreePath(string path)
    {
        string full; try { if (string.IsNullOrEmpty(path) || !Regex.IsMatch(path, @"^[A-Za-z]:\\")) return false; full = Path.GetFullPath(path).TrimEnd('\\'); } catch (Exception) { return false; }
        string root = Path.GetPathRoot(full); if (full.Length <= root.Length) return false; string system = Directory.GetParent(Environment.SystemDirectory).FullName, drive = Path.GetPathRoot(system);
        string local = Place(Environment.SpecialFolder.LocalApplicationData), roaming = Place(Environment.SpecialFolder.ApplicationData), data = Place(Environment.SpecialFolder.CommonApplicationData), profile = Place(Environment.SpecialFolder.UserProfile), programs = Place(Environment.SpecialFolder.ProgramFiles), programs86 = Place(Environment.SpecialFolder.ProgramFilesX86);
        // Adentro de estas no se toca nada.
        foreach (string closed in new[] { system, drive + "Recovery", data + @"\Package Cache", local + @"\Packages", programs + @"\WindowsApps", programs + @"\Windows Defender" }) if (Starts(full + "\\", closed.TrimEnd('\\') + "\\")) return false;
        // Estas, y cualquiera que las contenga, tampoco.
        foreach (string one in new[] { programs, programs86, Place(Environment.SpecialFolder.CommonProgramFiles), Place(Environment.SpecialFolder.CommonProgramFilesX86), data, data + @"\Microsoft", data + @"\Microsoft\Windows\Start Menu\Programs\Startup", local, local + @"\Programs", local + @"\Microsoft", local + @"\Temp", local + "Low", local + @"\LimpiadorIA",
            roaming, roaming + @"\Microsoft", roaming + @"\Microsoft\Windows\Start Menu\Programs\Startup", profile, drive + @"Users\Public\Desktop", root + "Program Files", root + "Program Files (x86)", root + "Users", root + "Games", root + "Juegos", root + @"SteamLibrary\steamapps\common", root + "XboxGames",
            Place(Environment.SpecialFolder.DesktopDirectory), Place(Environment.SpecialFolder.MyDocuments), Place(Environment.SpecialFolder.MyPictures), Place(Environment.SpecialFolder.MyVideos), Place(Environment.SpecialFolder.MyMusic), Place(Environment.SpecialFolder.CommonDocuments) }) if (!string.IsNullOrEmpty(one) && Starts(one.TrimEnd('\\') + "\\", full + "\\")) return false;
        // Una carpeta con un proyecto adentro es trabajo del usuario aunque comparta lugar con la app.
        foreach (string mark in new[] { ".git", ".svn", ".hg", ".claude" }) if (There(full + "\\" + mark)) return false;
        // Ni enlaces: lo que cuelga de ellos está en otro lado.
        for (string part = full; !string.IsNullOrEmpty(part); part = Path.GetDirectoryName(part)) if (There(part) && (File.GetAttributes(part) & FileAttributes.ReparsePoint) != 0) return false;
        return true;
    }

    // Una clave del registro que puede ser de una sola app.
    public static bool FreeKey(string key)
    {
        Match m = Regex.Match(key ?? "", @"^(HKCU|HKLM)\\(.+)$", RegexOptions.IgnoreCase); if (!m.Success) return false; string sub = m.Groups[2].Value.TrimEnd('\\'); if (Regex.IsMatch(sub, @"\\\\|[\*\?]")) return false;
        foreach (string rule in new[] {
            @"^SOFTWARE\\(WOW6432Node\\)?Microsoft\\Windows\\CurrentVersion\\(Uninstall|App Paths)\\[^\\]+$", @"^SOFTWARE\\(WOW6432Node\\)?Classes\\(WOW6432Node\\)?(CLSID|Applications)\\[^\\]+$",
            // La ficha de un solo producto en Windows Installer.
            @"^SOFTWARE\\(Classes|Microsoft)\\Installer\\(Products|Features)\\[0-9A-F]{32}$", @"^SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Installer\\UserData\\S-1-5-[\d-]+\\Products\\[0-9A-F]{32}$",
            @"^SOFTWARE\\(WOW6432Node\\)?Classes\\(?!(CLSID|Applications|WOW6432Node|Interface|TypeLib|AppID|Directory|Folder|Drive|AllFilesystemObjects|Local Settings|exefile|lnkfile|txtfile|batfile|cmdfile|regfile|Unknown)$)[A-Za-z0-9][^\\]*$",
            @"^SOFTWARE\\(WOW6432Node\\)?(?!(Microsoft|Classes|Policies|Clients|WOW6432Node|RegisteredApplications|ODBC|Khronos|Intel|OpenSSH|Windows|DefaultUserEnvironment|AppDataLow)(\\|$))[^\\]+(\\[^\\]+)?$" }) if (Regex.IsMatch(sub, rule, RegexOptions.IgnoreCase)) return true;
        return false;
    }

    internal static RegistryKey Hive(string path) { return Starts(path, "HKLM") ? Registry.LocalMachine : Registry.CurrentUser; }
    internal static string Sub(string path) { return Regex.Replace(path ?? "", @"^HK(LM|CU)\\", "", RegexOptions.IgnoreCase); }

    internal static int Launch(string file, string arguments)
    {
        using (Process one = Process.Start(new ProcessStartInfo(Path.Combine(Environment.SystemDirectory, file), arguments) { UseShellExecute = false, CreateNoWindow = true })) { one.WaitForExit(); return one.ExitCode; }
    }

    // Cambia los permisos de una carpeta con todo lo de adentro. icacls /T entra en los enlaces, también con /L, y cambiaría los permisos del otro lado: «Windows anterior» trae varios que apuntan a las carpetas en uso.
    // Así que las ramas sin enlaces van enteras, y las que tienen alguno, de a una carpeta y salteándolo.
    internal static void Own(string path, params string[] passes)
    {
        Action<string, bool> set = (at, whole) => { foreach (string one in passes) Launch("icacls.exe", "\"" + at + "\" " + one + (whole ? " /T" : "") + " /C /L /Q"); };
        if (!Directory.Exists(path) || Mover.IsLink(path)) { if (File.Exists(path)) set(path, false); return; }
        var forks = new HashSet<string>(StringComparer.OrdinalIgnoreCase); var closed = new HashSet<string>(StringComparer.OrdinalIgnoreCase); var pending = new Stack<string>(); pending.Push(path);
        Action<string> mark = at => { while (at != null && at.Length >= path.Length && forks.Add(at)) at = Path.GetDirectoryName(at); };
        while (pending.Count > 0)
        {
            string at = pending.Pop(); try { foreach (FileSystemInfo one in new DirectoryInfo(at).GetFileSystemInfos()) { if ((one.Attributes & FileAttributes.ReparsePoint) != 0) mark(at); else if (one is DirectoryInfo) pending.Push(one.FullName); } } catch (Exception) { closed.Add(at); mark(at); }
        }
        if (!forks.Contains(path)) { set(path, true); return; } pending.Push(path);
        while (pending.Count > 0)
        {
            string at = pending.Pop(); if (!forks.Contains(at)) { set(at, true); continue; } set(at, false); FileSystemInfo[] inside; try { inside = new DirectoryInfo(at).GetFileSystemInfos(); } catch (Exception) { continue; }
            foreach (FileSystemInfo one in inside)
            {
                if ((one.Attributes & FileAttributes.ReparsePoint) != 0) continue; if (!(one is DirectoryInfo)) set(one.FullName, false);
                // Lo que antes no se dejaba mirar se recorre de nuevo.
                else if (closed.Contains(at)) Own(one.FullName, passes); else pending.Push(one.FullName);
            }
        }
    }

    // Cierra lo que corre desde una carpeta y la mueve. Si alguien tiene abierto un archivo, la mueve archivo por archivo, que Windows sí permite. O se va entera o queda como estaba.
    private static void MoveInUse(string from, string to)
    {
        if (!FreePath(from)) throw new InvalidOperationException("Ruta no permitida."); int me = Process.GetCurrentProcess().Id;
        for (int i = 0; i < 3; i++)
        {
            int closed = 0; foreach (Process one in Process.GetProcesses()) using (one) try { string file = one.Id == me ? "" : GameBooster.PathOf(one.Id); if (file.Length > 0 && (string.Equals(file, from, StringComparison.OrdinalIgnoreCase) || Starts(file, from + "\\"))) { one.Kill(); one.WaitForExit(5000); closed++; } } catch (Exception) { } if (closed == 0) break;
        }
        if (File.Exists(from)) { File.Move(from, to); return; }
        // Sin permisos no se prueba archivo por archivo: se vuelve a intentar como administrador.
        try { Directory.Move(from, to); return; } catch (UnauthorizedAccessException) { throw; } catch (DirectoryNotFoundException) { throw; } catch (IOException) { }
        var moved = new List<string[]>(); var folders = new List<string>(); var pending = new Queue<string>(); pending.Enqueue(from);
        try
        {
            while (pending.Count > 0)
            {
                string folder = pending.Dequeue(), target = to + folder.Substring(from.Length); folders.Add(folder); Directory.CreateDirectory(target);
                foreach (string entry in Directory.GetFileSystemEntries(folder))
                {
                    FileAttributes kind = File.GetAttributes(entry); bool deep = (kind & FileAttributes.Directory) != 0;
                    // A un enlace no se entra: se mueve el enlace.
                    if (deep && (kind & FileAttributes.ReparsePoint) == 0) { pending.Enqueue(entry); continue; } string place = Path.Combine(target, Path.GetFileName(entry));
                    try { if (deep) Directory.Move(entry, place); else File.Move(entry, place); } catch (Exception) { throw new IOException("Otro programa está usando " + Path.GetFileName(entry) + "."); } moved.Add(new[] { entry, place });
                }
            }
        }
        catch (Exception fault)
        {
            string problem = fault.Message; foreach (string[] one in moved) try { if (File.Exists(one[1])) File.Move(one[1], one[0]); else Directory.Move(one[1], one[0]); } catch (Exception) { problem += " No pude devolver " + one[0] + ": quedó en " + one[1] + "."; }
            for (int i = folders.Count - 1; i >= 0; i--) try { Directory.Delete(to + folders[i].Substring(from.Length)); } catch (Exception) { } throw new IOException(problem);
        }
        // Ya está vacía. Si el Explorador la está mostrando puede quedar la carpeta sola, sin nada adentro.
        for (int i = folders.Count - 1; i >= 0; i--) try { Directory.Delete(folders[i]); } catch (Exception) { }
    }

    // Quita un resto. Los archivos se mueven a la cuarentena; lo del registro se borra (antes se guardó una copia).
    public static void Remove(Hashtable item, string owner)
    {
        string kind = item["Tipo"] as string, path = item["Ruta"] as string, value = item["Valor"] as string, sub = Sub(path);
        if (kind == "Carpeta" || kind == "Archivo")
        {
            string to = (string)item["Destino"]; if (!FreePath(path)) throw new InvalidOperationException("Ruta no permitida."); Directory.CreateDirectory(Path.GetDirectoryName(to));
            if (item["Forzar"] is bool && (bool)item["Forzar"]) MoveInUse(path.TrimEnd('\\'), to); else if (File.Exists(path)) File.Move(path, to); else if (Directory.Exists(path)) Directory.Move(path, to);
            // Lo que era de administrador pasa al usuario, para que la cuarentena lo pueda borrar o restaurar.
            if (owner.Length > 0) Own(to, "/setowner \"*" + owner + "\"", "/reset");
            // La carpeta de la empresa, si quedó vacía, también sobra.
            string parent = Path.GetDirectoryName(path), grand = Path.GetDirectoryName(parent); if (!string.IsNullOrEmpty(grand) && grand.Length > 3 && FreePath(parent) && !FreePath(grand) && Directory.Exists(parent) && Directory.GetFileSystemEntries(parent).Length == 0) Directory.Delete(parent);
        }
        else if (kind == "Clave")
        {
            if (!FreeKey(path)) throw new InvalidOperationException("Clave no permitida."); Hive(path).DeleteSubKeyTree(sub, false); string parent = sub.Substring(0, sub.LastIndexOf('\\'));
            if (Regex.IsMatch(parent, @"^SOFTWARE\\(WOW6432Node\\)?[^\\]+$", RegexOptions.IgnoreCase) && FreeKey(path.Substring(0, 5) + parent)) { bool empty; using (RegistryKey left = Hive(path).OpenSubKey(parent)) empty = left != null && left.SubKeyCount == 0 && left.ValueCount == 0; if (empty) Hive(path).DeleteSubKey(parent, false); }
        }
        else if (kind == "Valor") { using (RegistryKey key = Hive(path).OpenSubKey(sub, true)) if (key != null) key.DeleteValue(value, false); }
        else if (kind == "Path")
        {
            using (RegistryKey key = Hive(path).OpenSubKey(sub, true)) if (key != null) { string text = Said(key, "Path"), kept = string.Join(";", Array.FindAll(text.Split(';'), one => one.Length > 0 && !string.Equals(one, value, StringComparison.OrdinalIgnoreCase))); if (kept != text) key.SetValue("Path", kept, key.GetValueKind("Path")); }
        }
        else if (kind == "Tarea") Tasks.Delete(path);
        else if (kind == "Servicio")
        {
            if (!Regex.IsMatch(path ?? "", "^[^\\\\/:*?\"<>|]+$")) throw new InvalidOperationException("Servicio no permitido."); Launch("net.exe", "stop \"" + path + "\" /y"); int code = Launch("sc.exe", "delete \"" + path + "\""); if (code != 0 && code != 1060 && code != 1072) throw new InvalidOperationException("No se pudo quitar el servicio (código " + code + ").");
        }
        else throw new InvalidOperationException("Tipo desconocido.");
    }
    internal static string Said(RegistryKey key, string name) { return Convert.ToString(key.GetValue(name, "", RegistryValueOptions.DoNotExpandEnvironmentNames), CultureInfo.InvariantCulture); }

    // Vuelve a poner lo que Remove quitó. Solo agrega lo que falta: nunca pisa algo más nuevo.
    public static void Restore(Hashtable item, string owner)
    {
        string kind = item["Tipo"] as string, path = item["Ruta"] as string, value = item["Valor"] as string, sub = Sub(path);
        if (kind == "Elemento")
        {
            string from = item["Guardado"] as string; if (!FreePath(path)) throw new InvalidOperationException("Ruta no permitida."); if (There(path)) throw new InvalidOperationException("Ya existe algo en ese lugar."); Directory.CreateDirectory(Path.GetDirectoryName(path));
            if (File.Exists(from)) File.Move(from, path); else Directory.Move(from, path); if (owner.Length > 0) Own(path, "/setowner *S-1-5-32-544", "/reset");
        }
        else if (kind == "Clave" || kind == "Servicio")
        {
            string expected = path; if (kind == "Clave") { if (!FreeKey(path)) throw new InvalidOperationException("Clave no permitida."); } else { if (!Regex.IsMatch(path ?? "", "^[^\\\\/:*?\"<>|]+$")) throw new InvalidOperationException("Servicio no permitido."); expected = @"HKLM\SYSTEM\CurrentControlSet\Services\" + path; }
            expected = Regex.Replace(Regex.Replace(expected, "^HKLM", "HKEY_LOCAL_MACHINE", RegexOptions.IgnoreCase), "^HKCU", "HKEY_CURRENT_USER", RegexOptions.IgnoreCase); byte[] bytes = File.ReadAllBytes((string)item["Archivo"]);
            // La copia solo puede tocar esa clave: cualquier otra cosa adentro es que alguien la cambió.
            using (var reader = new StreamReader(new MemoryStream(bytes), Encoding.Unicode, true)) foreach (string line in reader.ReadToEnd().Split('\n')) if (line.TrimStart().StartsWith("[") && !Starts(line.Trim().TrimEnd(']') + "\\", "[" + expected + "\\")) throw new InvalidOperationException("La copia del registro no es la que guardé.");
            string copy = Path.Combine(owner.Length > 0 ? Path.Combine(Directory.GetParent(Environment.SystemDirectory).FullName, "Temp") : Path.GetTempPath(), "cia-" + Guid.NewGuid().ToString("N") + ".reg"); File.WriteAllBytes(copy, bytes);
            try { if (Launch("reg.exe", "import \"" + copy + "\"") != 0) throw new InvalidOperationException("Windows no pudo leer la copia del registro."); } finally { File.Delete(copy); }
        }
        else if (kind == "Valor")
        {
            using (RegistryKey key = Hive(path).CreateSubKey(sub))
            {
                if (key.GetValue(value) != null) return; object raw = item["Dato"], data = raw; string type = item["Clase"] as string;
                if (type == "DWord") data = unchecked((int)Data.Long(raw)); else if (type == "QWord") data = Data.Long(raw); else if (type == "Binary") data = Convert.FromBase64String((string)raw); else if (type == "MultiString") data = Array.ConvertAll(Data.Many(raw), one => Convert.ToString(one)); else data = Convert.ToString(raw, CultureInfo.InvariantCulture);
                key.SetValue(value, data, (RegistryValueKind)Enum.Parse(typeof(RegistryValueKind), type));
            }
        }
        else if (kind == "Path")
        {
            using (RegistryKey key = Hive(path).OpenSubKey(sub, true)) if (key != null) { var parts = new List<string>(Array.FindAll(Said(key, "Path").Split(';'), one => one.Length > 0)); if (!parts.Exists(one => string.Equals(one, value, StringComparison.OrdinalIgnoreCase))) { parts.Add(value); key.SetValue("Path", string.Join(";", parts.ToArray()), RegistryValueKind.ExpandString); } }
        }
        else if (kind == "Tarea") Tasks.Add(path, File.ReadAllText((string)item["Archivo"]));
        else throw new InvalidOperationException("Tipo desconocido.");
    }
}

// ---------------------------------------------------------------- Objetos de Windows que se piden por nombre
internal static class Com
{
    public static object New(string name) { return Activator.CreateInstance(Type.GetTypeFromProgID(name, true)); }
    public static object Call(object on, string name, params object[] with) { try { return on.GetType().InvokeMember(name, BindingFlags.InvokeMethod, null, on, with); } catch (TargetInvocationException fault) { throw fault.InnerException ?? fault; } }
    public static void Set(object on, string name, object value) { try { on.GetType().InvokeMember(name, BindingFlags.SetProperty, null, on, new[] { value }); } catch (TargetInvocationException fault) { throw fault.InnerException ?? fault; } }
    public static object Get(object on, string name) { try { return on.GetType().InvokeMember(name, BindingFlags.GetProperty, null, on, null); } catch (TargetInvocationException fault) { throw fault.InnerException ?? fault; } }
}

public static class Tasks
{
    private static object Service() { object made = Com.New("Schedule.Service"); Com.Call(made, "Connect"); return made; }
    private static object Folder(string path, out string name) { int cut = path.LastIndexOf('\\'); name = path.Substring(cut + 1); return Com.Call(Service(), "GetFolder", cut <= 0 ? "\\" : path.Substring(0, cut)); }
    public static void Delete(string path) { string name; object folder = Folder(path, out name); Com.Call(folder, "DeleteTask", name, 0); }
    public static void Enable(string path, bool on) { string name; object folder = Folder(path, out name); Com.Set(Com.Call(folder, "GetTask", name), "Enabled", on); }
    // Estado de una tarea (1: deshabilitada), o nada si no existe.
    public static int? State(string path) { try { string name; object folder = Folder(path, out name); return Convert.ToInt32(Com.Get(Com.Call(folder, "GetTask", name), "State")); } catch (Exception) { return null; } }
    public static void Stop(string path) { string name; object folder = Folder(path, out name); Com.Call(Com.Call(folder, "GetTask", name), "Stop", 0); }
    public sealed class Own { public string Path, Name, Runs = ""; public int State; }
    // Las que no son de Windows, prendidas o apagadas, con el programa que abren.
    public static List<Own> Mine()
    {
        var found = new List<Own>(); var pending = new Stack<object>(); pending.Push(Com.Call(Service(), "GetFolder", "\\"));
        while (pending.Count > 0)
        {
            object folder = pending.Pop(); string path = ((string)Com.Get(folder, "Path")).TrimEnd('\\') + "\\"; if (path.StartsWith(@"\Microsoft\", StringComparison.OrdinalIgnoreCase)) continue; try { foreach (object child in (IEnumerable)Com.Call(folder, "GetFolders", 0)) pending.Push(child); } catch (Exception) { }
            try { foreach (object task in (IEnumerable)Com.Call(folder, "GetTasks", 1)) { var one = new Own { Path = path, Name = (string)Com.Get(task, "Name"), State = Convert.ToInt32(Com.Get(task, "State")) }; try { foreach (object action in (IEnumerable)Com.Get(Com.Get(task, "Definition"), "Actions")) { if (Convert.ToInt32(Com.Get(action, "Type")) == 0) one.Runs = Com.Get(action, "Path") as string ?? ""; break; } } catch (Exception) { } found.Add(one); } } catch (Exception) { }
        }
        return found;
    }
    public static string Xml(string path) { string name; object folder = Folder(path, out name); return (string)Com.Get(Com.Call(folder, "GetTask", name), "Xml"); }
    // 6: crear o reemplazar. La forma de iniciar sesión la dice el propio XML.
    public static void Add(string path, string xml)
    {
        string name; object folder; try { folder = Folder(path, out name); } catch (Exception) { int cut = path.LastIndexOf('\\'); name = path.Substring(cut + 1); folder = Com.Call(Com.Call(Service(), "GetFolder", "\\"), "CreateFolder", path.Substring(0, cut), Type.Missing); }
        Com.Call(folder, "RegisterTask", name, xml, 6, null, null, 0, null);
    }
    // Cada tarea con lo que ejecuta: ruta, programa y argumentos.
    public static List<string[]> All()
    {
        var found = new List<string[]>(); var pending = new Stack<object>(); pending.Push(Com.Call(Service(), "GetFolder", "\\"));
        while (pending.Count > 0)
        {
            object folder = pending.Pop(); foreach (object child in (IEnumerable)Com.Call(folder, "GetFolders", 0)) pending.Push(child);
            foreach (object task in (IEnumerable)Com.Call(folder, "GetTasks", 1)) try { string path = (string)Com.Get(task, "Path"); foreach (object action in (IEnumerable)Com.Get(Com.Get(task, "Definition"), "Actions")) if (Convert.ToInt32(Com.Get(action, "Type")) == 0) found.Add(new[] { path, Com.Get(action, "Path") as string ?? "", Com.Get(action, "Arguments") as string ?? "" }); } catch (Exception) { }
        }
        return found;
    }
}

// ---------------------------------------------------------------- El trabajo

public sealed class Remover
{
    public sealed class Outcome { public string State = "", Message = ""; public List<Leftover> Left = new List<Leftover>(); public Hashtable Copy; }
    public sealed class Removed { public int Count; public long Bytes; public List<string> Errors = new List<string>(); }

    private readonly string folder, windows, root, programs, programs86, local, roaming, common, profile; private readonly string[] drives; private readonly Action<string> says;
    public Remover(string folder, Action<string> says)
    {
        this.folder = folder; this.says = says ?? delegate { }; windows = Directory.GetParent(Environment.SystemDirectory).FullName.TrimEnd('\\') + "\\"; root = Path.GetPathRoot(windows); programs = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles); programs86 = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86);
        local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData); roaming = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData); common = Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData); profile = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        var ready = new List<string>(); foreach (DriveInfo one in DriveInfo.GetDrives()) if (one.IsReady && (one.DriveType == DriveType.Fixed || one.DriveType == DriveType.Removable)) ready.Add(one.Name); drives = ready.ToArray();
    }
    private bool Safe(string path) { return FileTools.SafePath(path, drives, windows); }
    private static bool Starts(string text, string with) { return AppRules.Starts(text, with); }
    private int KeepDays() { object days = Data.Read(Path.Combine(folder, "ajustes.json"))["DiasCuarentena"]; return days == null ? 14 : (int)Data.Long(days); }
    private static string NewId() { return DateTime.Now.ToString("yyyyMMdd-HHmmss") + "-" + Guid.NewGuid().ToString("N").Substring(0, 6); }
    private string Store(string path)
    {
        string drive = Path.GetPathRoot(path); if (drive.Equals(root, StringComparison.OrdinalIgnoreCase)) return Path.Combine(folder, "Cuarentena");
        string place = Path.Combine(drive, "LimpiadorIA.Cuarentena"); if (!Directory.Exists(place)) Directory.CreateDirectory(place).Attributes |= FileAttributes.Hidden; return place;
    }

    public static bool Installed(AppInfo app)
    {
        if (app.Kind == "Manual") return false; if (app.Kind == "Store") { foreach (object one in AppShelf.Packages()) { object id = one.GetType().GetProperty("Id").GetValue(one, null); if (string.Equals((string)id.GetType().GetProperty("FamilyName").GetValue(id, null), app.Package, StringComparison.OrdinalIgnoreCase)) return true; } return false; }
        using (RegistryKey key = AppRules.Hive(app.Id).OpenSubKey(app.Id.Substring(5))) return key != null && Convert.ToString(key.GetValue("DisplayName")).Length > 0;
    }

    // Todo de una vez: quitarla (o forzarla) y buscar lo que dejó. check: «Ya terminó», solo vuelve a mirar.
    public Outcome Run(AppInfo app, List<AppInfo> others, bool check, bool force, bool keep)
    {
        var made = new Outcome();
        try
        {
            if (app.Kind == "Manual") made.State = "Manual";
            else if (force && app.Kind != "Store") { CloseInside(app.Folder, app.Short); made.State = "Forzada"; }
            else if (check) made.State = Installed(app) ? "Cancelada" : "Desinstalada";
            else
            {
                if (force) { CloseInside(app.Folder, app.Short); made.State = "Forzada"; } if (keep && app.Kind == "Store") made.Copy = Keep(app);
                // Si al final no se desinstaló, la copia sobra.
                try { made.State = Uninstall(app); } finally { if (made.Copy != null && made.State != "Desinstalada") { new Quarantine(folder).Remove((string)made.Copy["Id"]); made.Copy = null; } }
            }
            if (made.State != "Cancelada") made.Left = Find(app, others);
        }
        catch (Exception fault) { if (made.State != "Desinstalada") made.State = "Error"; made.Message = fault.Message; }
        return made;
    }

    private string Uninstall(AppInfo app)
    {
        says("Desinstalando " + app.Short + "… Seguí los pasos en su ventana."); if (app.Kind == "Store") { RemovePackage(app.Command); return Installed(app) ? "Cancelada" : "Desinstalada"; }
        string[] command = AppShelf.Split(app.Command); bool msi = Regex.IsMatch(command[0], @"(^|\\)msiexec(\.exe)?$", RegexOptions.IgnoreCase), rooted = false; try { rooted = Path.IsPathRooted(command[0]); } catch (Exception) { }
        // Muchos MSI anotan /I, que abre «modificar»: se pide quitar.
        if (msi) { command[0] = Path.Combine(Environment.SystemDirectory, "msiexec.exe"); Match m = Regex.Match(command[1], @"(\{[0-9A-Fa-f-]{36}\})"); if (m.Success) command[1] = "/x " + m.Groups[1].Value; } else if (!rooted || !File.Exists(command[0])) return "Rota";
        try { using (Process one = Process.Start(new ProcessStartInfo(command[0], command[1]) { UseShellExecute = true, WorkingDirectory = msi ? "" : Path.GetDirectoryName(command[0]) })) if (one != null) one.WaitForExit(); }
        catch (System.ComponentModel.Win32Exception fault) { if (fault.NativeErrorCode == 1223) return "Cancelada"; throw; }
        // Varios desinstaladores se copian a Temp y siguen desde ahí: se espera mientras haya alguno trabajando.
        DateTime limit = DateTime.Now.AddMinutes(30); int quiet = 0, patience = app.SteamId != null ? 120 : 8;
        while (Installed(app) && DateTime.Now < limit && quiet < patience) { Thread.Sleep(1000); bool busy = Cleaner.Running().Exists(one => Regex.IsMatch(one, "^(au_|un_|_iu|_unins|unins|uninst|desinstal)", RegexOptions.IgnoreCase)); quiet = busy ? 0 : quiet + 1; }
        if (Installed(app)) return "Cancelada"; Thread.Sleep(2000); return "Desinstalada";
    }

    private static Type PackageKind() { return Type.GetType("Windows.Management.Deployment.PackageManager, Windows.Management.Deployment, ContentType=WindowsRuntime", true); }
    internal static void RemovePackage(string fullName) { Await(PackageKind().GetMethod("RemovePackageAsync", new[] { typeof(string) }), "Windows no la pudo quitar.", fullName); }
    // Vuelve a poner una app que Windows todavía tiene guardada. Si ya no la tiene, falla.
    internal static void RegisterPackage(string family) { MethodInfo method = PackageKind().GetMethod("RegisterPackageByFamilyNameAsync"); Await(method, "Windows no la pudo instalar.", family, null, Enum.ToObject(method.GetParameters()[2].ParameterType, 0), null, null); }
    private static void Await(MethodInfo method, string failed, params object[] with)
    {
        Type info = Type.GetType("Windows.Foundation.IAsyncInfo, Windows.Foundation, ContentType=WindowsRuntime", true); object work; try { work = method.Invoke(Activator.CreateInstance(PackageKind()), with); } catch (TargetInvocationException fault) { throw fault.InnerException ?? fault; }
        PropertyInfo status = info.GetProperty("Status"); while (Convert.ToInt32(status.GetValue(work, null)) == 0) Thread.Sleep(200); if (Convert.ToInt32(status.GetValue(work, null)) == 1) return;
        string text = ""; try { object result = method.ReturnType.GetMethod("GetResults").Invoke(work, null); text = result.GetType().GetProperty("ErrorText").GetValue(result, null) as string; } catch (Exception) { } if (string.IsNullOrEmpty(text)) { var fault = info.GetProperty("ErrorCode").GetValue(work, null) as Exception; text = fault == null ? failed : fault.Message; } throw new InvalidOperationException(text);
    }

    // Copia los datos de una app de la Store a la cuarentena, porque Windows los borra al quitarla. Nada, si no guardaba datos.
    private Hashtable Keep(AppInfo app)
    {
        string source = local + @"\Packages\" + app.Package; if (!Regex.IsMatch(app.Package ?? "", @"^[\w\.\-]+_[a-z0-9]{13}$") || !Directory.Exists(source)) return null; says("Guardando los datos de " + app.Short + "…"); var files = new List<FileInfo>(); long total = 0;
        foreach (string name in new[] { "LocalState", "RoamingState", "Settings", @"LocalCache\Local", @"LocalCache\Roaming" })
        {
            var pending = new Stack<string>(); pending.Push(Path.Combine(source, name)); while (pending.Count > 0) { FileSystemInfo[] children; try { children = new DirectoryInfo(pending.Pop()).GetFileSystemInfos(); } catch (Exception) { continue; } foreach (FileSystemInfo child in children) { if ((child.Attributes & FileAttributes.ReparsePoint) != 0) continue; var file = child as FileInfo; if (file == null) pending.Push(child.FullName); else { files.Add(file); total += file.Length; } } }
        }
        if (total == 0) return null; string id = NewId(), where = Path.Combine(Store(source), id), target = Path.Combine(where, @"1\" + app.Package);
        if (new DriveInfo(Path.GetPathRoot(target)).AvailableFreeSpace < total + (1L << 30)) throw new InvalidOperationException("No hay lugar para copiar los datos de " + app.Short + " (" + Data.Size(total) + "), así que no la desinstalé. Si no los necesitás, desmarcá la copia.");
        long copied = 0; int skipped = 0;
        try
        {
            foreach (FileInfo file in files) { string to = target + file.FullName.Substring(source.Length); try { Directory.CreateDirectory(Path.GetDirectoryName(to)); File.Copy(file.FullName, to, true); copied += file.Length; } catch (Exception) { if (File.Exists(file.FullName)) skipped++; } }
            var entry = new Hashtable { { "Id", id }, { "Nombre", "Datos de " + app.Short }, { "Categoria", "restos" }, { "Bytes", copied }, { "Saltados", skipped }, { "Papelera", false }, { "Motivo", "Copia de sus datos: para restaurarla, primero volvé a instalarla" }, { "Fecha", DateTime.Now.ToString("o") }, { "Vence", DateTime.Now.AddDays(KeepDays()).ToString("o") },
                { "Elementos", new object[] { new Hashtable { { "Original", source }, { "Guardado", target }, { "Mezclar", true } } } } }; Quarantine.Add(folder, entry); Records.Log(folder, "Datos guardados", app.Name, copied, skipped + " en uso"); return entry;
        }
        catch (Exception) { try { Directory.Delete(where, true); } catch (Exception) { } throw; }
    }

    // Un programa que no figura en la lista de Windows, a partir de su carpeta. Si no se puede, explica por qué.
    public AppInfo Manual(string place, List<AppInfo> apps)
    {
        place = Path.GetFullPath(place).TrimEnd('\\'); if (!AppRules.FreePath(place) || !Safe(place)) throw new InvalidOperationException("Esa carpeta es de Windows, es tuya o la comparten varios programas. Elegí la del programa que querés quitar.");
        foreach (AppInfo other in apps) if (other.Folder != null) { if (Starts(place + "\\", other.Folder + "\\")) throw new InvalidOperationException("Esa carpeta es de " + other.Short + ", que está en la lista. Desinstalala desde ahí."); if (Starts(other.Folder + "\\", place + "\\")) throw new InvalidOperationException("Adentro de esa carpeta está " + other.Short + ", que sigue instalada. Elegí una carpeta más chica."); }
        var found = new List<FileInfo>(); Action<string, int> look = null; look = (at, deep) => { try { foreach (string one in Directory.GetFiles(at, "*.exe")) if (found.Count < 200) found.Add(new FileInfo(one)); } catch (Exception) { } if (deep < 3) foreach (string child in Cleaner.Folders(at)) look(child, deep + 1); }; look(place, 0); found.Sort((a, b) => b.Length.CompareTo(a.Length));
        if (found.Count == 0) throw new InvalidOperationException("No veo ningún programa en esa carpeta. Si son archivos tuyos, borralos desde Disco."); foreach (string open in Engine.Running()) if (Starts(open, place + "\\")) throw new InvalidOperationException("Está abierto ahora: cerrá " + Path.GetFileName(open) + " y probá de nuevo.");
        FileInfo main = found.Find(one => !Regex.IsMatch(one.Name, "(unins|setup|install|update|crash|helper|redist)", RegexOptions.IgnoreCase)) ?? found[0]; FileVersionInfo info = FileVersionInfo.GetVersionInfo(main.FullName); string name = Path.GetFileName(place);
        // Con una carpeta llamada «bin» o «app», el nombre lo dice el programa.
        if (AppRules.IsGeneric(Engine.Token(name)) || Regex.IsMatch(name, @"^[\d\._-]+$")) name = string.IsNullOrEmpty(info.ProductName) ? Path.GetFileNameWithoutExtension(main.Name) : info.ProductName.Trim();
        return new AppInfo { Id = "Manual\\" + place, Kind = "Manual", Name = name, Short = Engine.CleanName(name), Publisher = (info.CompanyName ?? "").Trim(), Version = info.ProductVersion ?? "", Folder = place, Programs = found.FindAll(one => string.Equals(one.DirectoryName, place, StringComparison.OrdinalIgnoreCase)).ConvertAll(one => one.FullName).ToArray(), Command = "", Key = name, Icon = main.FullName + "|0" };
    }

    // ---- Forzar

    // Por qué no se puede forzar. Vacío: se puede.
    public static string Block(AppInfo app)
    {
        if (app.Component) return "Es un componente que usan Windows u otras aplicaciones: quitarlo a la fuerza puede dejarlas sin andar."; if (app.Kind == "Store" || app.Folder == null) return "";
        Func<object, bool> inside = text => text != null && Convert.ToString(text).IndexOf(app.Folder + "\\", StringComparison.OrdinalIgnoreCase) >= 0;
        try { object wmi = Com.Call(Com.New("WbemScripting.SWbemLocator"), "ConnectServer", ".", @"root\SecurityCenter2"); foreach (object one in (IEnumerable)Com.Call(wmi, "ExecQuery", "SELECT * FROM AntivirusProduct")) if (inside(Com.Get(one, "pathToSignedProductExe")) || inside(Com.Get(one, "pathToSignedReportingExe"))) return "Es un antivirus: se protege solo y quitarlo a la fuerza puede dejar a Windows sin red o sin arrancar. Usá la herramienta de desinstalación de su fabricante."; } catch (Exception) { }
        using (RegistryKey services = Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Services")) if (services != null) foreach (string name in services.GetSubKeyNames()) try
                    {
                        // Tipo 1 y 2: controladores. Inicio 0 y 1: se cargan con Windows.
                        using (RegistryKey key = services.OpenSubKey(name)) { object type = key.GetValue("Type"), start = key.GetValue("Start"); if (type is int && start is int && ((int)type == 1 || (int)type == 2) && (int)start <= 1 && (int)start >= 0 && inside(key.GetValue("ImagePath"))) return "Instaló un controlador que se carga al prender la compu: quitarlo a la fuerza puede hacer que Windows no arranque."; }
                    } catch (Exception) { }
        return "";
    }
    private static List<int> Inside(string place) { var ids = new List<int>(); int me = Process.GetCurrentProcess().Id; foreach (Process one in Process.GetProcesses()) using (one) if (one.Id != me && Starts(GameBooster.PathOf(one.Id), place + "\\")) ids.Add(one.Id); return ids; }
    // Pide a lo que corre desde su carpeta que se cierre y, si no hace caso, lo termina. Lo que es de administrador queda para después.
    private void CloseInside(string place, string name)
    {
        if (string.IsNullOrEmpty(place)) return; List<int> ids = Inside(place); if (ids.Count == 0) return; says("Cerrando " + name + "…"); using (var closer = new AppCloser()) try { closer.Close(ids.ToArray()); } catch (Exception) { }
        for (int i = 0; i < 12 && Inside(place).Count > 0; i++) Thread.Sleep(250); foreach (int id in Inside(place)) try { using (Process one = Process.GetProcessById(id)) one.Kill(); } catch (Exception) { }
    }

    // ---- Buscar lo que dejó

    private static bool Has(string[] list, string one) { return Array.IndexOf(list, one) >= 0; }
    private static string Packed(string code) { string hex = Regex.Replace(code, "[^0-9A-Fa-f]", "").ToUpperInvariant(), text = ""; int at = 0; foreach (int size in new[] { 8, 4, 4, 2, 2, 2, 2, 2, 2, 2, 2 }) { char[] part = hex.Substring(at, size).ToCharArray(); Array.Reverse(part); text += new string(part); at += size; } return text; }
    private static bool KeyThere(string path) { using (RegistryKey key = AppRules.Hive(path).OpenSubKey(AppRules.Sub(path))) return key != null; }

    // Cada resto dice por qué creo que es suyo. Seguro = el nombre coincide del todo o apunta a su carpeta; si no, queda sin marcar para que decida la persona.
    public List<Leftover> Find(AppInfo app, List<AppInfo> others)
    {
        var found = new List<Leftover>(); if (app.Kind == "Store") return found; says("Buscando lo que dejó " + app.Short + "…"); Engine.AppNames me = AppShelf.Names(app); var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase); var taken = new HashSet<string>(); var vendors = new HashSet<string>(); var closed = new List<string>();
        foreach (AppInfo other in others) { if (other.Id == app.Id) continue; Engine.AppNames names = AppShelf.Names(other); taken.UnionWith(names.Strong); taken.UnionWith(names.Weak); vendors.UnionWith(names.Company); if (other.Folder != null) closed.Add(other.Folder); }
        string[] strong = Array.FindAll(me.Strong, one => !taken.Contains(one)), weak = Array.FindAll(me.Weak, one => !taken.Contains(one));
        // 2: seguro; 1: probable; 0: no es suyo.
        Func<string, bool, int> ours = (name, inVendor) => { string token = Engine.Token(name); return Has(strong, token) ? 2 : Has(weak, token) ? (inVendor || token.Length >= 5 ? 2 : 1) : 0; };
        Func<string, bool> vendor = name => Has(me.Company, Engine.Token(name)) || Has(me.Company, Engine.CompanyToken(name));
        Action<string, string, string, bool, string, bool> add = (kind, path, value, sure, why, admin) =>
        {
            if (!seen.Add(kind + "|" + path + "|" + value)) return; long bytes = 0; if (kind == "Carpeta" || kind == "Archivo") try { bytes = FileTools.Measure(path, 0).Bytes; } catch (Exception) { } found.Add(new Leftover { Kind = kind, Path = path, Value = value, Sure = sure, Why = why, Admin = admin, Bytes = bytes });
        };
        Action<string, bool, string> addPath = (path, sure, why) =>
        {
            // Nada que contenga a otra app instalada ni que esté adentro de ella.
            if (!AppRules.FreePath(path) || !Safe(path) || closed.Exists(one => Starts(one + "\\", path + "\\") || Starts(path + "\\", one + "\\"))) return; bool file = File.Exists(path); if (!file && !Directory.Exists(path)) return;
            add(file ? "Archivo" : "Carpeta", path, "", sure, why, Array.Exists(new[] { programs, programs86, common, root + @"Users\Public" }, one => one.Length > 0 && Starts(path, one + "\\")));
        };

        // 1. Su carpeta de instalación.
        string home = app.Folder != null && AppRules.FreePath(app.Folder) ? app.Folder : null;
        if (home != null)
        {
            // Si la eligió la persona, no hay duda de que es esa.
            bool usual = Array.Exists(new[] { programs, programs86, local, roaming, common }, one => one.Length > 0 && Starts(home, one + "\\")); addPath(home, usual || app.Kind == "Manual", app.Kind == "Manual" ? "Es la carpeta que elegiste" : usual ? "Era su carpeta de instalación" : "Era su carpeta de instalación; está en un lugar elegido a mano, fijate que no tenga cosas tuyas");
            // Programs\Empresa\Application: la carpeta de arriba también es suya si lleva su nombre.
            string parent = Path.GetDirectoryName(home); if (usual && ours(Path.GetFileName(parent), true) == 2) addPath(parent, true, "Lleva su nombre y contenía su instalación");
        }
        // 2. Carpetas de datos con su nombre, sueltas o adentro de la de su empresa.
        foreach (string place in new[] { local, local + "Low", roaming, common, local + @"\Programs", programs, programs86, local + @"\VirtualStore\Program Files", local + @"\VirtualStore\Program Files (x86)", local + @"\VirtualStore\ProgramData", local + @"\CrashDumps" }) foreach (string child in Cleaner.Folders(place))
            {
                string name = Path.GetFileName(child), token = Engine.Token(name); int match = ours(name, false); if (match > 0) { addPath(child, match == 2, "Carpeta de datos con su nombre"); continue; } if (!vendor(name)) continue;
                foreach (string inner in Cleaner.Folders(child)) if (ours(Path.GetFileName(inner), true) > 0) addPath(inner, true, "Carpeta de datos con su nombre, en la de " + app.Publisher);
                if (!vendors.Contains(token) && !vendors.Contains(Engine.CompanyToken(name)) && !AppRules.IsGeneric(token)) addPath(child, false, "Carpeta de su empresa (" + name + "); no encontré otra app instalada de ella");
            }
        // Las carpetas de configuración que empiezan con punto, en la del usuario.
        foreach (string child in Cleaner.Folders(profile)) if (Path.GetFileName(child).StartsWith(".") && ours(Path.GetFileName(child), false) > 0) addPath(child, false, "Carpeta de configuración con su nombre");
        // 3. Accesos directos que apuntaban a su carpeta, y su grupo del menú Inicio.
        string menu = Environment.GetFolderPath(Environment.SpecialFolder.Programs), menuAll = Environment.GetFolderPath(Environment.SpecialFolder.CommonPrograms);
        foreach (string place in new[] { menu, menuAll, Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), Environment.GetFolderPath(Environment.SpecialFolder.CommonDesktopDirectory), roaming + @"\Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar" })
        {
            if (!Directory.Exists(place)) continue; bool deep = place == menu || place == menuAll; if (home != null) { if (deep) { foreach (Engine.Shortcut link in Engine.Shortcuts(place)) if (Starts(link.Target, home + "\\")) addPath(link.Path, true, "Acceso directo a un programa que ya no está"); } else foreach (string link in Directory.GetFiles(place, "*.lnk")) if (Starts(Engine.TargetOf(link), home + "\\")) addPath(link, true, "Acceso directo a un programa que ya no está"); }
            if (deep) foreach (string group in Cleaner.Folders(place)) if (ours(Path.GetFileName(group), false) == 2) addPath(group, true, "Su grupo en el menú Inicio");
        }
        // Lo que apareció mientras se instalaba. Nunca viene marcado: pudo coincidir con otra cosa.
        foreach (string place in Watched(app.Id)) { if (taken.Contains(Engine.Token(Path.GetFileName(place)))) continue; if (Regex.IsMatch(place, @"^HK(CU|LM)\\", RegexOptions.IgnoreCase)) { if (AppRules.FreeKey(place) && KeyThere(place)) add("Clave", place, "", false, "Apareció cuando la instalaste", Starts(place, "HKLM")); } else addPath(place, false, "Apareció cuando la instalaste"); }

        // 4. Registro: claves con su nombre.
        says("Buscando lo que dejó " + app.Short + " en el registro…");
        foreach (string[] place in new[] { new[] { "HKCU", "SOFTWARE" }, new[] { "HKLM", "SOFTWARE" }, new[] { "HKLM", @"SOFTWARE\WOW6432Node" } }) using (RegistryKey top = AppRules.Hive(place[0]).OpenSubKey(place[1])) if (top != null) foreach (string name in top.GetSubKeyNames())
                    {
                        string path = place[0] + "\\" + place[1] + "\\" + name; bool admin = place[0] == "HKLM"; int match = ours(name, false); if (match > 0) { if (AppRules.FreeKey(path)) add("Clave", path, "", match == 2, "Configuración con su nombre", admin); continue; } if (!vendor(name)) continue;
                        try { using (RegistryKey key = top.OpenSubKey(name)) foreach (string inner in key.GetSubKeyNames()) if (ours(inner, true) > 0 && AppRules.FreeKey(path + "\\" + inner)) add("Clave", path + "\\" + inner, "", true, "Configuración con su nombre, en la de " + app.Publisher, admin); } catch (Exception) { }
                    }
        // Su propia entrada en la lista de programas, si el desinstalador la dejó.
        if (Installed(app))
        {
            string entry = Regex.Replace(app.Id, @"^(HKCU|HKLM)\\software", @"$1\SOFTWARE", RegexOptions.IgnoreCase); if (AppRules.FreeKey(entry)) add("Clave", entry, "", true, "Su entrada en la lista de programas instalados", Starts(app.Id, "HKLM")); Match msi = Regex.Match(app.Command, @"msiexec.*(\{[0-9A-F-]{36}\})", RegexOptions.IgnoreCase);
            if (msi.Success)
            {
                // Si quedan, Windows la sigue creyendo instalada y no deja volver a instalarla.
                string why = "Su ficha en el instalador de Windows", code = Packed(msi.Groups[1].Value), sid = WindowsIdentity.GetCurrent().User.Value, data = @"HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Installer\UserData\";
                foreach (string place in new[] { @"HKLM\SOFTWARE\Classes\Installer\Products\" + code, @"HKLM\SOFTWARE\Classes\Installer\Features\" + code, data + @"S-1-5-18\Products\" + code, data + sid + @"\Products\" + code, @"HKCU\SOFTWARE\Microsoft\Installer\Products\" + code, @"HKCU\SOFTWARE\Microsoft\Installer\Features\" + code }) if (KeyThere(place)) add("Clave", place, "", true, why, Starts(place, "HKLM"));
                foreach (string place in new[] { @"SOFTWARE\Classes\Installer\UpgradeCodes", @"SOFTWARE\Microsoft\Windows\CurrentVersion\Installer\UpgradeCodes" }) using (RegistryKey top = Registry.LocalMachine.OpenSubKey(place)) if (top != null) foreach (string name in top.GetSubKeyNames()) using (RegistryKey key = top.OpenSubKey(name)) if (key != null && Array.Exists(key.GetValueNames(), one => string.Equals(one, code, StringComparison.OrdinalIgnoreCase))) add("Valor", @"HKLM\" + place + "\\" + name, code, true, why, true);
            }
            // La ficha del juego: sin esto Steam lo sigue mostrando como instalado.
            Match steam = Regex.Match(home ?? "", @"^(.+\\steamapps)\\common\\[^\\]+$", RegexOptions.IgnoreCase); if (app.SteamId != null && steam.Success) addPath(steam.Groups[1].Value + @"\appmanifest_" + app.SteamId + ".acf", true, "Le dice a Steam que el juego está instalado");
        }
        if (home != null) Points(app, home, add);
        // Si una carpeta ya está en la lista, lo que tiene adentro no se repite.
        return found.FindAll(item => (item.Kind != "Carpeta" && item.Kind != "Archivo") || !found.Exists(one => one != item && one.Kind == "Carpeta" && (one.Sure || !item.Sure) && Starts(item.Path, one.Path + "\\")));
    }

    // 5 y 6. Todo lo que apunta a su carpeta: arranque, rutas, asociaciones, firewall, tareas y servicios.
    private static void Points(AppInfo app, string home, Action<string, string, string, bool, string, bool> add)
    {
        Func<object, bool> points = text => text != null && Convert.ToString(text).IndexOf(home + "\\", StringComparison.OrdinalIgnoreCase) >= 0; const string cv = @"SOFTWARE\Microsoft\Windows\CurrentVersion", nt = @"Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\";
        foreach (string label in new[] { "HKCU", "HKLM" })
        {
            bool admin = label == "HKLM"; RegistryKey hive = AppRules.Hive(label); var lists = new List<string[]> { new[] { cv + @"\Run", "Arrancaba con Windows" }, new[] { cv + @"\RunOnce", "Arrancaba con Windows" } };
            if (admin) { lists.Add(new[] { @"SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run", "Arrancaba con Windows" }); lists.Add(new[] { @"SYSTEM\CurrentControlSet\Services\SharedAccess\Parameters\FirewallPolicy\FirewallRules", "Regla del firewall para un programa que ya no está" }); }
            else { lists.Add(new[] { nt + "Layers", "Opción de compatibilidad de un programa que ya no está" }); lists.Add(new[] { nt + @"Compatibility Assistant\Store", "Registro de compatibilidad de un programa que ya no está" }); lists.Add(new[] { @"Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\MuiCache", "Nombre guardado de un programa que ya no está" }); }
            foreach (string[] one in lists) using (RegistryKey key = hive.OpenSubKey(one[0])) if (key != null) foreach (string name in key.GetValueNames()) if (points(name) || points(key.GetValue(name))) add("Valor", label + "\\" + one[0], name, true, one[1], admin);
            using (RegistryKey key = hive.OpenSubKey(cv + @"\App Paths")) if (key != null) foreach (string name in key.GetSubKeyNames()) using (RegistryKey inner = key.OpenSubKey(name)) if (inner != null && points(inner.GetValue(""))) add("Clave", label + "\\" + cv + @"\App Paths\" + name, "", true, "Ruta de un programa que ya no está", admin);
            foreach (string classes in new[] { @"SOFTWARE\Classes", @"SOFTWARE\Classes\Applications", @"SOFTWARE\Classes\CLSID", @"SOFTWARE\WOW6432Node\Classes\CLSID" }) using (RegistryKey key = hive.OpenSubKey(classes)) if (key != null)
                    {
                        string[] subs = classes.EndsWith("CLSID") ? new[] { "InprocServer32", "LocalServer32" } : new[] { @"shell\open\command", "DefaultIcon" };
                        foreach (string name in key.GetSubKeyNames()) { if (name.StartsWith(".")) continue; foreach (string sub in subs) { bool hit = false; try { using (RegistryKey inner = key.OpenSubKey(name + "\\" + sub)) hit = inner != null && points(inner.GetValue("")); } catch (Exception) { } if (hit && AppRules.FreeKey(label + "\\" + classes + "\\" + name)) { add("Clave", label + "\\" + classes + "\\" + name, "", true, "Asociación con un programa que ya no está", admin); break; } } }
                    }
            string place = admin ? @"SYSTEM\CurrentControlSet\Control\Session Manager\Environment" : "Environment"; using (RegistryKey key = hive.OpenSubKey(place)) if (key != null) foreach (string one in AppRules.Said(key, "Path").Split(';')) if (one.Length > 0 && Starts(Environment.ExpandEnvironmentVariables(one).TrimEnd('\\') + "\\", home + "\\")) add("Path", label + "\\" + place, one, true, "Carpeta suya en la variable PATH", admin);
        }
        try { foreach (string[] task in Tasks.All()) if (points(Environment.ExpandEnvironmentVariables(task[1])) || points(task[2])) add("Tarea", task[0], "", true, "Tarea programada de un programa que ya no está", true); } catch (Exception) { }
        using (RegistryKey services = Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Services")) if (services != null) foreach (string name in services.GetSubKeyNames()) { bool hit = false; try { using (RegistryKey key = services.OpenSubKey(name)) hit = points(key.GetValue("ImagePath")); } catch (Exception) { } if (hit) add("Servicio", name, "", true, "Servicio de un programa que ya no está", true); }
    }

    // Lo anotado al instalarla, sin repetir lo que está adentro de otra carpeta de la lista.
    private List<string> Watched(string id)
    {
        var notes = Data.Read(Path.Combine(folder, "instalaciones.json"))["Notas"] as Hashtable; var note = notes == null ? null : notes[id] as Hashtable; var all = new List<string>(); if (note == null) return all; foreach (object one in Data.Many(note["Lugares"])) if (!string.IsNullOrEmpty(one as string)) all.Add((string)one); return all.FindAll(one => !all.Exists(other => other != one && Starts(one, other + "\\")));
    }

    // ---- Quitarlo

    // Guarda una copia de todo lo que se va a tocar fuera de los archivos: la clave entera, el valor suelto o la tarea programada.
    private List<Hashtable> Backup(AppInfo app, List<Leftover> items)
    {
        var steps = new List<Hashtable>(); items = items.FindAll(one => one.Kind != "Carpeta" && one.Kind != "Archivo"); if (items.Count == 0) return steps; string place = Path.Combine(folder, "respaldos", DateTime.Now.ToString("yyyy-MM-dd HHmmss") + " " + Regex.Replace(app.Short, @"[^\w\- ]", "").Trim()); Directory.CreateDirectory(place); int number = 0; var files = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        foreach (Leftover item in items)
        {
            var step = new Hashtable { { "Tipo", item.Kind }, { "Ruta", item.Path }, { "Valor", item.Value }, { "Admin", item.Admin } };
            if (item.Kind == "Tarea") { string file = Path.Combine(place, (++number).ToString("00") + ".xml"); try { File.WriteAllText(file, Tasks.Xml(item.Path), Encoding.Unicode); } catch (Exception) { throw new InvalidOperationException("No pude guardar una copia de la tarea " + item.Path + ", así que no toqué nada."); } step["Archivo"] = file; steps.Add(step); continue; }
            string key = item.Kind == "Servicio" ? @"HKLM\SYSTEM\CurrentControlSet\Services\" + item.Path : item.Path, saved;
            if (!files.TryGetValue(key, out saved)) { files[key] = saved = Path.Combine(place, (++number).ToString("00") + ".reg"); if (AppRules.Launch("reg.exe", "export \"" + key + "\" \"" + saved + "\" /y") != 0) throw new InvalidOperationException("No pude guardar una copia de " + key + ", así que no toqué nada."); }
            step["Archivo"] = saved;
            if (item.Kind == "Valor") using (RegistryKey open = AppRules.Hive(key).OpenSubKey(AppRules.Sub(key)))
                {
                    object data = open == null ? null : open.GetValue(item.Value, null, RegistryValueOptions.DoNotExpandEnvironmentNames); if (data == null) continue; step["Clase"] = open.GetValueKind(item.Value).ToString(); var bytes = data as byte[]; var many = data as string[]; step["Dato"] = bytes != null ? Convert.ToBase64String(bytes) : many != null ? Array.ConvertAll(many, one => (object)one) : data;
                }
            steps.Add(step);
        }
        return steps;
    }

    private static bool IsEntry(string kind, string path) { return kind == "Clave" && Regex.IsMatch(path, @"\\CurrentVersion\\Uninstall\\[^\\]+$", RegexOptions.IgnoreCase); }
    private static string Mark(object kind, object path, object value) { return kind + "|" + path + "|" + value; }
    private static bool Denied(Exception fault) { return fault is UnauthorizedAccessException || fault is System.Security.SecurityException; }

    // Quita los restos elegidos. force: cierra lo que la esté usando y deja su entrada en la lista para el final, por si la carpeta no sale.
    public Removed Clean(AppInfo app, List<Leftover> items, bool force)
    {
        // Primero lo que la vuelve a abrir, después sus archivos y al final su entrada.
        if (force) { Predicate<Leftover> opener = one => one.Kind == "Servicio" || one.Kind == "Tarea"; var order = items.FindAll(opener); order.AddRange(items.FindAll(one => !opener(one) && !IsEntry(one.Kind, one.Path))); order.AddRange(items.FindAll(one => IsEntry(one.Kind, one.Path))); items = order; }
        says("Guardando una copia del registro…"); List<Hashtable> steps = Backup(app, items); string id = NewId(); var work = new List<Hashtable>(); var errors = new SortedDictionary<int, string>(); var folders = new List<object>();
        for (int i = 0; i < items.Count; i++)
        {
            Leftover item = items[i]; string target = item.Kind == "Carpeta" || item.Kind == "Archivo" ? Path.Combine(Store(item.Path), id, (i + 1).ToString(), Path.GetFileName(item.Path)) : ""; if (force && item.Kind == "Carpeta" && app.Folder != null && Starts(app.Folder + "\\", item.Path + "\\")) folders.Add(i);
            work.Add(new Hashtable { { "Indice", i }, { "Tipo", item.Kind }, { "Ruta", item.Path }, { "Valor", item.Value }, { "Destino", target }, { "Admin", item.Admin }, { "Forzar", force }, { "Tras", new object[0] } });
        }
        if (force) { foreach (Hashtable one in work) if (IsEntry((string)one["Tipo"], (string)one["Ruta"])) one["Tras"] = folders.ToArray(); foreach (Leftover one in items) if (one.Kind == "Carpeta") CloseInside(one.Path, app.Short); }
        // Las carpetas de destino las creo yo, sin permisos elevados, para que sean del usuario.
        says("Quitando lo que dejó " + app.Short + "…"); foreach (Hashtable one in work) if (((string)one["Destino"]).Length > 0) Directory.CreateDirectory(Path.GetDirectoryName((string)one["Destino"]));
        var raised = new List<Hashtable>(); foreach (Hashtable one in work)
        {
            if ((bool)one["Admin"]) { raised.Add(one); continue; } if (((object[])one["Tras"]).Length > 0) continue; int at = (int)one["Indice"];
            // Al forzar, lo que sigue en uso se vuelve a intentar como administrador: puede ser un programa que yo no puedo cerrar.
            try { AppRules.Remove(one, ""); } catch (Exception fault) { if (Denied(fault) || (force && ((string)one["Destino"]).Length > 0)) raised.Add(one); else errors[at] = fault.Message; }
        }
        if (raised.Count > 0)
        {
            says("Windows te va a pedir permiso para quitar lo que falta…"); string[] answers = null; try { answers = Raised.Ask(folder, "quitar", raised.ToArray()); } catch (Exception) { }
            for (int i = 0; i < raised.Count; i++) { string said = answers == null || i >= answers.Length ? "Hacía falta permiso de administrador." : answers[i]; if (said.Length > 0) errors[(int)raised[i]["Indice"]] = said; }
        }
        foreach (Hashtable one in work)
        {
            var after = (object[])one["Tras"]; if ((bool)one["Admin"] || after.Length == 0) continue; int at = (int)one["Indice"]; if (Array.Exists(after, x => errors.ContainsKey((int)x))) { errors[at] = "La dejo hasta que se pueda quitar su carpeta."; continue; } try { AppRules.Remove(one, ""); } catch (Exception fault) { errors[at] = fault.Message; }
        }

        var elements = new List<object>(); long bytes = 0; foreach (Hashtable one in work) { string target = (string)one["Destino"]; if (target.Length == 0) continue; if (AppRules.There(target)) elements.Add(new Hashtable { { "Original", one["Ruta"] }, { "Guardado", target } }); if (!AppRules.There((string)one["Ruta"])) bytes += items[(int)one["Indice"]].Bytes; }
        // Solo se puede deshacer lo que de verdad se quitó.
        var failed = new HashSet<string>(StringComparer.OrdinalIgnoreCase); foreach (int at in errors.Keys) failed.Add(Mark(items[at].Kind, items[at].Path, items[at].Value)); steps.RemoveAll(one => failed.Contains(Mark(one["Tipo"], one["Ruta"], one["Valor"])));
        // No se movió nada: no dejo carpetas vacías en la cuarentena.
        if (elements.Count == 0) foreach (Hashtable one in work) if (((string)one["Destino"]).Length > 0) try { string slot = Path.GetDirectoryName((string)one["Destino"]); Directory.Delete(slot); Directory.Delete(Path.GetDirectoryName(slot)); } catch (Exception) { }
        if (elements.Count > 0 || steps.Count > 0)
        {
            var entry = new Hashtable { { "Id", id }, { "Nombre", force ? app.Short + " (forzada)" : "Restos de " + app.Short }, { "Motivo", steps.Count > 0 ? "Sus archivos y su registro: Restaurar devuelve todo" : "Lo que dejó al desinstalarla" }, { "Categoria", "restos" }, { "Bytes", bytes }, { "Fecha", DateTime.Now.ToString("o") }, { "Vence", DateTime.Now.AddDays(KeepDays()).ToString("o") }, { "Elementos", elements.ToArray() }, { "Papelera", false }, { "Registro", steps.ToArray() } };
            if (!force && app.Kind == "Programa") entry["Programa"] = app.Short; Quarantine.Add(folder, entry); if (bytes > 0) Records.Freed(folder, bytes, "Cuarentena (Desinstalación)");
        }
        var made = new Removed { Count = items.Count - errors.Count, Bytes = bytes }; Records.Log(folder, force ? "Desinstalación forzada" : "Restos quitados", app.Name, bytes, made.Count + " de " + items.Count); foreach (var one in errors) made.Errors.Add(items[one.Key].Path + ": " + one.Value); return made;
    }
}
