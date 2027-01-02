using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Net;
using System.Reflection;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using Microsoft.Win32;

// Las aplicaciones instaladas, cuánto se usan y lo que arranca con Windows, sin PowerShell: las mismas reglas que Aplicaciones.ps1.
// Desinstalar, forzar y buscar restos están en Desinstalar.cs.

public sealed class AppInfo
{
    public string Id, Kind, Name, Short, Publisher = "", Company = "", Version = "", Folder, Command, Key, SteamId, Package, Icon, Level = "", Reason = "";
    public string[] Programs = new string[0]; public DateTime? Installed, LastUse; public long Bytes; public int Uses; public bool Component, Open, Service, Advised, Ignored, HasWindow;
}

public sealed class AppShelf
{
    private const string Uninstall = @"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall", OwnKey = "{5C0B7E2A-6B1D-4F0E-9A3C-8E2D4B7F1A60}_is1"; private const int MinDays = 14, Unused = 30;
    // Controladores, bibliotecas y herramientas sin ventana: otras cosas dependen de ellos y no tiene sentido medir su uso.
    private const string components = @"redistributable|\bruntime\b|\.net\b|\bsdk\b|driver|controlador|visual c\+\+|physx|build tools|framework|maintenance service|openal|gameinput|" +
        @"\bjdk\b|openjdk|\bjre\b|java \d|python|add-?on|fonts|compatibility fix|update for|actualizaci[oó]n de seguridad|webview|edge update|visual studio installer|" +
        @"xbox service|\bllvm\b|\bcmake\b|\bninja\b|programming language|github cli|^git$|nvidia (app|frameview)|virtualhid|chipset|realtek|intel\(r\)|amd software|microsoft edge|node\.js";
    internal static bool IsComponent(string title) { return Like(title, components); }
    // Las de Microsoft son parte de Windows para casi todo el mundo: se listan, pero no se recomienda quitarlas.
    private const string storeParts = @"^(Microsoft\.(?!MinecraftUWP|Office)|MicrosoftWindows|MicrosoftCorporationII|NVIDIACorp|AppUp\.Intel|RealtekSemi|PythonSoftware|AD2F1837|DolbyLab)";

    private readonly string folder, windows, programs, programs86, local, roaming, profile, common; public DateTime? Since;
    public AppShelf(string folder)
    {
        this.folder = folder; windows = Directory.GetParent(Environment.SystemDirectory).FullName.TrimEnd('\\'); programs = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles); programs86 = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86);
        local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData); roaming = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData); profile = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile); common = Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData);
    }

    // ---- Piezas

    internal static bool Like(string text, string pattern) { return Regex.IsMatch(text ?? "", pattern, RegexOptions.IgnoreCase); }
    private static bool Same(string a, string b) { return string.Equals(a, b, StringComparison.OrdinalIgnoreCase); }
    private static bool Starts(string text, string with) { return text != null && text.StartsWith(with, StringComparison.OrdinalIgnoreCase); }
    private static string Said(RegistryKey key, string name) { object value = key.GetValue(name); return value == null ? "" : Convert.ToString(value, CultureInfo.InvariantCulture); }
    private static long Whole(RegistryKey key, string name) { object value = key.GetValue(name); if (value is int) return (int)value; if (value is long) return (long)value; long made; return long.TryParse(value as string, out made) ? made : 0; }
    private static void Once(List<string> list, string one) { if (!string.IsNullOrEmpty(one) && !list.Contains(one)) list.Add(one); }

    public static string[] Split(string command)
    {
        command = Environment.ExpandEnvironmentVariables(command ?? "").Trim(); Match m = Regex.Match(command, "^\"([^\"]+)\"\\s*(.*)$"); if (m.Success) return new[] { m.Groups[1].Value, m.Groups[2].Value };
        m = Regex.Match(command, @"^(.+?\.(?:exe|cmd|bat))(?:\s+(.*))?$", RegexOptions.IgnoreCase); return m.Success ? new[] { m.Groups[1].Value, m.Groups[2].Value } : new[] { command, "" };
    }

    private string Home(RegistryKey key, Dictionary<string, string> links, string token)
    {
        var options = new List<string>(); string place = Said(key, "InstallLocation").Trim().Trim('"'), icon = Regex.Replace(Said(key, "DisplayIcon"), @",\s*-?\d+$", "").Trim().Trim('"'), own, file = Split(Said(key, "UninstallString"))[0];
        Action<string> parent = path => { try { options.Add(Path.GetDirectoryName(path)); } catch (Exception) { } };
        if (place.Length > 0) { if (Like(place, @"\.exe$")) parent(place); else options.Add(place); } if (Like(icon, @"\.(exe|ico)$")) parent(icon); if (links.TryGetValue(token, out own)) parent(own); if (Like(file, @"\.exe$") && !Like(file, @"(msiexec|rundll32|steam)\.exe$")) parent(file);
        foreach (string one in options)
        {
            string full; try { full = Path.GetFullPath(one).TrimEnd('\\'); } catch (Exception) { continue; }
            if (full.Length > 3 && Directory.Exists(full) && !Starts(full, windows) && !Like(full, @"\\(Package Cache|InstallShield Installation Information)(\\|$)") && !Like(full, @"\\Common Files(\\[^\\]+){0,2}$") &&
                !Array.Exists(new[] { programs, programs86, local, local + @"\Programs", roaming, profile, common }, shared => Same(shared, full))) return full;
        }
        return null;
    }

    private static Dictionary<string, string> Links(List<string> order)
    {
        var map = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        foreach (var place in new[] { Environment.SpecialFolder.CommonPrograms, Environment.SpecialFolder.Programs })
        {
            string root = Environment.GetFolderPath(place); if (!Directory.Exists(root)) continue;
            foreach (Engine.Shortcut link in Engine.Shortcuts(root)) if (Like(link.Target, @"\.exe$") && !Like(link.Target, "(unins|uninstall|desinstal)")) map[Engine.Token(Engine.CleanName(link.Name))] = link.Target;
        }
        order.AddRange(map.Values); return map;
    }

    // ---- De dónde sale el dibujo de cada una

    private static string Packed(string code)
    {
        string hex = Regex.Replace(code ?? "", "[{}-]", ""), made = ""; if (!Regex.IsMatch(hex, "^[0-9A-Fa-f]{32}$")) return null; int at = 0;
        foreach (int size in new[] { 8, 4, 4, 2, 2, 2, 2, 2, 2, 2, 2 }) { char[] part = hex.Substring(at, size).ToCharArray(); Array.Reverse(part); made += new string(part); at += size; } return made;
    }
    private static string MsiIcon(string code)
    {
        string packed = Packed(code); if (packed == null) return null;
        foreach (RegistryKey hive in new[] { Registry.CurrentUser, Registry.LocalMachine }) foreach (string root in new[] { @"SOFTWARE\Classes\Installer\Products", @"SOFTWARE\Microsoft\Installer\Products" })
            using (RegistryKey key = hive.OpenSubKey(root + "\\" + packed)) { string icon = key == null ? "" : Said(key, "ProductIcon"); if (icon.Length > 0) return icon; }
        return null;
    }
    private string[] Family(string title)
    {
        string system = windows + @"\System32\"; string[] console = { @"shell:AppsFolder\Microsoft.WindowsTerminal_8wekyb3d8bbwe!App", system + "cmd.exe|0" };
        if (Like(title, @"visual c\+\+")) return new[] { programs86 + @"\Microsoft Visual Studio\Installer\feedback.exe|0", "texto:C++|#00599C" };
        if (Like(title, @"\.net\b")) return new[] { "texto:.NET|#512BD4" };
        if (Like(title, @"\bsdk\b|software development kit|add-?on|compatibility fix")) return new[] { system + "msiexec.exe|0", "texto:SDK|#0F6CBD" };
        if (Like(title, @"gameinput|\bxbox\b")) return new[] { @"shell:AppsFolder\Microsoft.GamingApp_8wekyb3d8bbwe!Microsoft.Xbox.App", "texto:XB|#107C10" };
        if (Like(title, "fonts?$")) return new[] { system + "fontview.exe|0", "texto:Aa|#7A5C99" };
        return Like(title, @"\bcli\b|^ninja$|\bcmake\b|\bllvm\b") ? new[] { console[0], console[1], "texto:>_|#2B2B2B" } : new string[0];
    }
    private const string helper = @"(unins|setup|crash|update|helper|service)[^\\]*$";
    private static bool Named(string file, string token) { string name = Engine.Token(Path.GetFileNameWithoutExtension(file)); return name.Length > 0 && (token.StartsWith(name) || name.StartsWith(token)); }

    // Programas e íconos de las subcarpetas (hasta 3 niveles), para los que no tienen nada en la principal.
    private static List<string> Inner(string folder, string token)
    {
        var found = new List<string>(); var pending = new Queue<KeyValuePair<string, int>>(); pending.Enqueue(new KeyValuePair<string, int>(folder, 0)); int seen = 0;
        while (pending.Count > 0 && seen < 150 && found.Count < 40)
        {
            KeyValuePair<string, int> here = pending.Dequeue(); seen++;
            try
            {
                foreach (string pattern in new[] { "*.exe", "*.ico" }) foreach (string file in Directory.EnumerateFiles(here.Key, pattern)) if (found.Count < 40) found.Add(file);
                if (here.Value < 3) foreach (DirectoryInfo child in new DirectoryInfo(here.Key).GetDirectories()) if ((child.Attributes & FileAttributes.ReparsePoint) == 0) pending.Enqueue(new KeyValuePair<string, int>(child.FullName, here.Value + 1));
            }
            catch (Exception) { }
        }
        List<string> usable = found.FindAll(one => !Like(one, helper)), made = new List<string>(); foreach (string one in usable.FindAll(x => Named(x, token))) Once(made, one); foreach (string one in usable) Once(made, one); return made.Count > 12 ? made.GetRange(0, 12) : made;
    }

    // Solo para el dibujo: la carpeta de un programa que no la anota, buscada por su nombre. No sirve para buscar restos, porque es una suposición.
    private List<string[]> homes;
    private string Guess(string token)
    {
        if (token.Length < 4) return null;
        if (homes == null)
        {
            homes = new List<string[]>(); foreach (string root in new[] { programs, programs86, local + @"\Programs" }) try { foreach (string dir in Directory.EnumerateDirectories(root)) homes.Add(new[] { Engine.Token(Path.GetFileName(dir)), dir }); } catch (Exception) { }
            foreach (string raw in (Environment.GetEnvironmentVariable("Path") ?? "").Split(';'))
            {
                string dir = raw.Trim().Trim('"'); if (dir.Length == 0 || Starts(dir, windows)) continue;
                // «C:\Program Files\Go\bin» se llama como la carpeta de arriba.
                try { string named = Same(Path.GetFileName(dir.TrimEnd('\\')), "bin") ? Path.GetDirectoryName(dir.TrimEnd('\\')) : dir; homes.Add(new[] { Engine.Token(Path.GetFileName(named.TrimEnd('\\'))), dir }); } catch (Exception) { }
            }
            homes.RemoveAll(one => one[0].Length < 4);
        }
        // Casi el mismo nombre: «Microsoft» no es la carpeta de «Microsoft GameInput».
        foreach (string[] one in homes) if ((token.StartsWith(one[0]) || one[0].StartsWith(token)) && Math.Min(token.Length, one[0].Length) >= 0.7 * Math.Max(token.Length, one[0].Length) && Directory.Exists(one[1])) return one[1];
        return null;
    }

    // De lo mejor a lo peor. Es un renglón por lugar: «archivo|índice».
    private string IconOf(string display, List<string> own, string home, string token, string code, string title)
    {
        List<string> good = new List<string>(), poor = new List<string>(), texts = new List<string> { display }; if (home == null && token.Length > 0) home = Guess(token); texts.AddRange(own); if (code != null) texts.Add(MsiIcon(code));
        foreach (string text in texts)
        {
            if (string.IsNullOrEmpty(text)) continue; string file = Environment.ExpandEnvironmentVariables(text).Trim(), index = "0"; Match m = Regex.Match(file, @"^(.*),\s*(-?\d+)$"); if (m.Success) { file = m.Groups[1].Value; index = m.Groups[2].Value; }
            // El desinstalador suele traer un ícono genérico: queda para el final.
            (Like(file, @"(unins|uninst|setup|msiexec)[^\\]*$|\\Package Cache\\") ? poor : good).Add(file.Trim().Trim('"') + "|" + index);
        }
        if (home != null)
        {
            try
            {
                var files = new List<string>(); int seen = 0; foreach (string file in Directory.EnumerateFiles(home, "*.exe")) { if (seen++ >= 60) break; if (!Like(file, helper)) files.Add(file); }
                foreach (string one in files.FindAll(x => Named(x, token))) good.Add(one + "|0"); for (int i = 0; i < Math.Min(2, files.Count); i++) good.Add(files[i] + "|0");
            }
            catch (Exception) { }
            if (good.Count == 0) foreach (string one in Inner(home, token)) good.Add(one + "|0");
        }
        // Si nada de lo anterior tiene dibujo, el de Windows Installer.
        good.AddRange(Family(title)); good.AddRange(poor); good.Add(windows + @"\System32\msiexec.exe|0"); var made = new List<string>(); foreach (string one in good) Once(made, one); return string.Join("\n", made.ToArray());
    }

    // ---- Instaladas

    private sealed class Played { public DateTime? When; public long Bytes; }
    private static Dictionary<string, Played> Steam()
    {
        var played = new Dictionary<string, Played>(); var steam = Registry.GetValue(@"HKEY_CURRENT_USER\Software\Valve\Steam", "SteamPath", null) as string; if (string.IsNullOrEmpty(steam)) return played; steam = steam.Replace('/', '\\');
        var places = new List<string> { steam }; try { foreach (Match m in Regex.Matches(File.ReadAllText(steam + @"\steamapps\libraryfolders.vdf"), "\"path\"\\s+\"([^\"]+)\"", RegexOptions.IgnoreCase)) Once(places, m.Groups[1].Value.Replace(@"\\", @"\")); } catch (Exception) { }
        foreach (string place in places)
        {
            if (!Directory.Exists(place + @"\steamapps")) continue;
            foreach (string file in Directory.GetFiles(place + @"\steamapps", "appmanifest_*.acf")) try
                {
                    string text = File.ReadAllText(file); Func<string, long> number = name => { Match m = Regex.Match(text, "\"" + name + "\"\\s+\"(\\d+)\"", RegexOptions.IgnoreCase); return m.Success ? long.Parse(m.Groups[1].Value) : 0; };
                    long id = number("appid"), stamp = number("LastPlayed"); if (id > 0) played[id.ToString()] = new Played { When = stamp > 0 ? new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc).AddSeconds(stamp).ToLocalTime() : (DateTime?)null, Bytes = number("SizeOnDisk") };
                } catch (Exception) { }
        }
        return played;
    }

    private List<AppInfo> Installed(Dictionary<string, Played> played)
    {
        var order = new List<string>(); Dictionary<string, string> links = Links(order); var made = new List<AppInfo>(); var seen = new HashSet<string>(StringComparer.CurrentCultureIgnoreCase);
        foreach (string[] place in new[] { new[] { "HKCU", @"Software\Microsoft\Windows\CurrentVersion\Uninstall" }, new[] { "HKLM", Uninstall }, new[] { "HKLM", @"SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall" } })
            using (RegistryKey root = (place[0] == "HKLM" ? Registry.LocalMachine : Registry.CurrentUser).OpenSubKey(place[1]))
            {
                if (root == null) continue;
                foreach (string name in root.GetSubKeyNames()) using (RegistryKey key = root.OpenSubKey(name))
                    {
                        if (key == null) continue; string title = Said(key, "DisplayName").Trim(), command = Said(key, "UninstallString"); if (title.Length == 0 || Whole(key, "SystemComponent") == 1 || Said(key, "ParentKeyName").Length > 0 || Said(key, "ReleaseType").Length > 0) continue;
                        bool msi = Whole(key, "WindowsInstaller") == 1 && Regex.IsMatch(name, @"^\{[0-9A-Fa-f-]{36}\}$"); if (command.Length == 0 && !msi) continue;
                        // Esta app no se desinstala a sí misma.
                        if (Same(name, OwnKey) || Like(title, @"^(Clean IA App|NitroSweep)\b")) continue;
                        string clean = Engine.CleanName(title), token = Engine.Token(clean), home = Home(key, links, token), icon = Said(key, "DisplayIcon"), file = Regex.Replace(icon, @",\s*-?\d+$", "").Trim().Trim('"'), link; DateTime date; DateTime? installed = null;
                        if (DateTime.TryParseExact(Said(key, "InstallDate"), "yyyyMMdd", CultureInfo.InvariantCulture, DateTimeStyles.None, out date)) installed = date; else if (home != null) installed = Directory.GetCreationTime(home);
                        Match steam = Regex.Match(name, @"^Steam App (\d+)$", RegexOptions.IgnoreCase); string id = steam.Success ? steam.Groups[1].Value : null; long bytes = (Whole(key, "EstimatedSize") & 0xFFFFFFFFL) * 1024; Played game; if (id != null && played.TryGetValue(id, out game) && game.Bytes > 0) bytes = game.Bytes;
                        var own = new List<string>(); bool linked = links.TryGetValue(token, out link); if (linked) Once(own, link); if (home != null) foreach (string one in order) if (Starts(one, home + "\\")) Once(own, one); if (Like(file, @"\.exe$") && !Like(file, "(unins|setup|install)")) Once(own, file);
                        string line = msi ? "msiexec.exe /x " + name : command;
                        // El mismo programa anotado dos veces (32 y 64 bits) se muestra una sola.
                        if (!seen.Add(title + "|" + line)) continue;
                        made.Add(new AppInfo { Id = place[0] + "\\" + place[1] + "\\" + name, Kind = "Programa", Name = title, Short = clean, Publisher = Said(key, "Publisher").Trim(), Version = Said(key, "DisplayVersion"), Installed = installed, Folder = home, Programs = own.ToArray(), Bytes = bytes, Command = line, Key = name, SteamId = id,
                            Component = Like(title, components), HasWindow = linked || id != null || own.Exists(one => order.Exists(x => Same(x, one))), Icon = IconOf(icon, own, home, token, msi ? name : null, title) });
                    }
            }
        made.AddRange(Store()); return made;
    }

    // ---- Microsoft Store: se le pregunta a Windows directo, sin el módulo de PowerShell

    private static Engine.StartEntry[] menu; private static DateTime menuAt;
    // Windows tarda casi medio segundo en contestar la lista del menú Inicio, y un mismo análisis la pide tres veces.
    internal static Engine.StartEntry[] Menu() { if (menu == null || (DateTime.Now - menuAt).TotalSeconds >= 30) { menu = Engine.StartEntries(); menuAt = DateTime.Now; } return menu; }
    internal static void StoreNames(Dictionary<string, string> names, Dictionary<string, string> ids)
    {
        foreach (Engine.StartEntry one in Menu()) { Match m = Regex.Match(one.AppID, "^(.+_[a-z0-9]{13})!", RegexOptions.IgnoreCase); if (m.Success && !names.ContainsKey(m.Groups[1].Value)) { names[m.Groups[1].Value] = one.Name; ids[m.Groups[1].Value] = one.AppID; } }
    }
    private static object Get(object of, string name) { return of.GetType().GetProperty(name).GetValue(of, null); }
    internal static List<object> Packages()
    {
        var found = new List<object>(); Type kind = Type.GetType("Windows.Management.Deployment.PackageManager, Windows.Management.Deployment, ContentType=WindowsRuntime", true);
        foreach (object one in (IEnumerable)kind.GetMethod("FindPackagesForUser", new[] { typeof(string) }).Invoke(Activator.CreateInstance(kind), new object[] { "" })) found.Add(one); return found;
    }
    // Nombre, nombre completo y familia de cada paquete de esta cuenta. Los que son parte de Windows no se pueden quitar: no van.
    internal static List<string[]> PackageNames() { var made = new List<string[]>(); foreach (object one in Packages()) try { if (Convert.ToString(Get(one, "SignatureKind")) == "System") continue; object id = Get(one, "Id"); made.Add(new[] { (string)Get(id, "Name"), (string)Get(id, "FullName"), (string)Get(id, "FamilyName") }); } catch (Exception) { } return made; }
    private static List<AppInfo> Store()
    {
        var made = new List<AppInfo>(); var names = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase); var ids = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase); List<object> packages; try { StoreNames(names, ids); packages = Packages(); } catch (Exception) { return made; }
        foreach (object package in packages) try
            {
                object id = Get(package, "Id"); string family = (string)Get(id, "FamilyName"), title; if (!names.TryGetValue(family, out title) || (bool)Get(package, "IsFramework") || (bool)Get(package, "IsResourcePackage") || Get(package, "SignatureKind").ToString() == "System" || Starts(family, "Microsoft.SecHealthUI_") || Starts(family, "Microsoft.DesktopAppInstaller_")) continue;
                string place = null, company = ""; try { place = (string)Get(Get(package, "InstalledLocation"), "Path"); } catch (Exception) { } if (place != null && Starts(place, Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "SystemApps"))) continue;
                DateTime? installed = null; try { installed = Directory.GetCreationTime(place); } catch (Exception) { }
                // El certificado suele traer un código en vez del nombre de la empresa: para mostrar se usa el del manifiesto.
                try { Match m = Regex.Match(File.ReadAllText(place + @"\AppxManifest.xml"), @"<PublisherDisplayName>\s*([^<]+?)\s*<"); if (m.Success) company = WebUtility.HtmlDecode(m.Groups[1].Value); } catch (Exception) { } if (Starts(company, "ms-resource:")) company = "";
                object version = Get(id, "Version"); Func<string, string> part = name => version.GetType().GetField(name).GetValue(version).ToString();
                made.Add(new AppInfo { Id = "Store\\" + family, Kind = "Store", Name = title, Short = title, Publisher = Regex.Replace((string)Get(id, "Publisher"), "^CN=([^,]+).*$", "$1"), Company = company, Version = part("Major") + "." + part("Minor") + "." + part("Build") + "." + part("Revision"), Installed = installed, Folder = place,
                    Command = (string)Get(id, "FullName"), Key = family, Package = family, Component = Like((string)Get(id, "Name"), storeParts), HasWindow = true, Icon = @"shell:AppsFolder\" + ids[family] });
            } catch (Exception) { }
        return made;
    }

    // ---- Uso

    public sealed class Record { public string Key; public DateTime? When; public int Times; }
    private static string Rot13(string text) { char[] c = text.ToCharArray(); for (int i = 0; i < c.Length; i++) if (c[i] >= 'A' && c[i] <= 'Z') c[i] = (char)((c[i] - 52) % 26 + 65); else if (c[i] >= 'a' && c[i] <= 'z') c[i] = (char)((c[i] - 84) % 26 + 97); return new string(c); }
    private string Known(string path)
    {
        Match m = Regex.Match(path, @"^(\{[0-9A-Fa-f-]{36}\})(\\.*)$"); if (!m.Success) return path; string to = null;
        switch (m.Groups[1].Value.ToUpperInvariant()) { case "{6D809377-6AF0-444B-8957-A3773F02200E}": to = programs; break; case "{7C5A40EF-A0FB-4BFC-874A-C0F2E0B9FA8E}": to = programs86; break; case "{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}": to = Environment.SystemDirectory; break; case "{F38BF404-1D43-42F2-9305-67DE0B28FC23}": to = windows; break; case "{D65231B0-B2F1-4857-A4CE-A8E7C6EA7D27}": to = windows + @"\SysWOW64"; break; }
        return to == null ? path : to + m.Groups[2].Value;
    }

    // Todo lo que Windows y esta app saben sobre qué se abrió. Times solo se llena donde hay un contador; When, donde hay un momento.
    public List<Record> Usage()
    {
        var all = new List<Record>(); Since = null;
        // Último arranque de cada programa (Windows 11 22H2 o posterior). Las fechas están en UTC.
        try
        {
            string text; using (var stream = new FileStream(windows + @"\appcompat\pca\PcaAppLaunchDic.txt", FileMode.Open, FileAccess.Read, FileShare.ReadWrite)) using (var reader = new StreamReader(stream, true)) text = reader.ReadToEnd();
            foreach (string raw in text.Split('\n')) { string line = raw.TrimEnd('\r'); int cut = line.LastIndexOf('|'); DateTime date; if (cut < 1 || !DateTime.TryParse(line.Substring(cut + 1), CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out date)) continue; all.Add(new Record { Key = line.Substring(0, cut), When = date }); if (Since == null || date < Since) Since = date; }
        }
        catch (Exception) { }
        // Cuántas veces se pasó a cada ventana desde la barra de tareas.
        using (RegistryKey key = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Explorer\FeatureUsage\AppSwitched")) if (key != null) foreach (string name in key.GetValueNames()) all.Add(new Record { Key = Known(name), Times = (int)Whole(key, name) });
        // Contador del menú Inicio. Windows lo llena solo si está activado el seguimiento de inicio de aplicaciones.
        foreach (string guid in new[] { "{CEBFF5CD-ACE2-4F4F-9178-9926F41749EA}", "{F4E57C4B-2036-45F0-A9AB-443BCFE33D9F}" }) using (RegistryKey key = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Explorer\UserAssist\" + guid + @"\Count"))
                if (key != null) foreach (string name in key.GetValueNames())
                    {
                        var bytes = key.GetValue(name) as byte[]; if (bytes == null || bytes.Length < 68) continue; long ticks = BitConverter.ToInt64(bytes, 60); string plain = Rot13(name); if (Starts(plain, "UEME_")) continue;
                        all.Add(new Record { Key = Known(plain), When = ticks > 0 ? DateTime.FromFileTime(ticks) : (DateTime?)null, Times = BitConverter.ToInt32(bytes, 4) });
                    }
        // Lo que anotó esta app.
        Hashtable own = Data.Read(Path.Combine(folder, "uso.json")), apps = own["Apps"] as Hashtable; DateTime at;
        if (apps != null) { foreach (DictionaryEntry one in apps) { var entry = one.Value as Hashtable; if (entry != null && DateTime.TryParse(entry["Ultimo"] as string, out at)) all.Add(new Record { Key = (string)one.Key, When = at, Times = (int)Data.Long(entry["Dias"]) }); } if (Since == null && DateTime.TryParse(own["Desde"] as string, out at)) Since = at; }
        return all;
    }

    // Medir una carpeta es leerla entera: el resultado sirve una semana, o hasta que la carpeta cambie.
    private long Measured(string path, Hashtable known, ref bool changed)
    {
        string stamp = Directory.GetLastWriteTimeUtc(path).Ticks.ToString(); var old = known[path] as Hashtable; DateTime day;
        if (old != null && Convert.ToString(old["Cambio"], CultureInfo.InvariantCulture) == stamp && DateTime.TryParse(old["Dia"] as string, CultureInfo.InvariantCulture, DateTimeStyles.RoundtripKind, out day) && Math.Abs((DateTime.Now - day).TotalDays) < 7) return Data.Long(old["Bytes"]);
        long bytes = FileTools.Measure(path, 0).Bytes; known[path] = new Hashtable(StringComparer.CurrentCultureIgnoreCase) { { "Bytes", bytes }, { "Cambio", stamp }, { "Dia", DateTime.Now.ToString("o") } }; changed = true; return bytes;
    }

    // Solo cuáles hay, sin medirlas ni mirar cuánto se usan.
    public List<AppInfo> Installed() { return Installed(Steam()); }
    // Con qué nombres se reconoce lo que es de cada una.
    internal static Engine.AppNames Names(AppInfo app)
    {
        Func<Environment.SpecialFolder, string> place = Environment.GetFolderPath; string local = place(Environment.SpecialFolder.LocalApplicationData);
        return Engine.Identity(app.Short, app.Key, app.Kind == "Store", app.Publisher, app.Folder, Array.FindAll(app.Programs, one => !string.IsNullOrEmpty(one)), new[] { place(Environment.SpecialFolder.ProgramFiles), place(Environment.SpecialFolder.ProgramFilesX86), local + @"\Programs", local, place(Environment.SpecialFolder.ApplicationData), place(Environment.SpecialFolder.CommonApplicationData) }, AppRules.Generic);
    }

    public sealed class Trace { public string Path; public DateTime? When; }
    // Programas que se abrieron alguna vez y cuyo archivo ya no existe. Clave: nombre reducido; valor: la prueba.
    public Dictionary<string, Trace> Gone()
    {
        var paths = new List<string>(); var dates = new List<long>(); foreach (Record one in Usage()) if (one.Key != null && one.Key.Length > 3 && one.Key[1] == ':') { paths.Add(one.Key); dates.Add(one.When == null ? 0 : one.When.Value.Ticks); }
        foreach (string[] place in new[] { new[] { @"Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\MuiCache", @"\.(FriendlyAppName|ApplicationCompany)$" }, new[] { @"Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Compatibility Assistant\Store", null } })
            using (RegistryKey key = Registry.CurrentUser.OpenSubKey(place[0])) if (key != null) foreach (string name in key.GetValueNames()) if (Regex.IsMatch(name, @"^[A-Za-z]:\\")) { paths.Add(place[1] == null ? name : Regex.Replace(name, place[1], "", RegexOptions.IgnoreCase)); dates.Add(0); }
        var made = new Dictionary<string, Trace>(StringComparer.OrdinalIgnoreCase); foreach (var one in Engine.Gone(paths.ToArray(), dates.ToArray(), windows + "\\", AppRules.Generic)) made[one.Key] = new Trace { Path = paths[one.Value], When = dates[one.Value] == 0 ? (DateTime?)null : new DateTime(dates[one.Value]) }; return made;
    }

    // Cada app con su uso, y si conviene recomendar quitarla.
    public List<AppInfo> Find(Action<string> says)
    {
        Hashtable settings = Data.Read(Path.Combine(folder, "ajustes.json")); if (says != null) says("Buscando aplicaciones instaladas…"); Dictionary<string, Played> played = Steam(); List<AppInfo> apps = Installed(played);
        if (says != null) says("Mirando cuánto usás cada una…"); List<Record> usage = Usage(); string[] running = Engine.Running(), keys = usage.ConvertAll(one => one.Key ?? "").ToArray(); var services = new List<string>();
        using (RegistryKey root = Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Services")) if (root != null) foreach (string name in root.GetSubKeyNames()) try { using (RegistryKey key = root.OpenSubKey(name)) { Match m = Regex.Match(Said(key, "ImagePath"), "^\"?([A-Za-z]:\\\\[^\"]+)"); if (m.Success) services.Add(m.Groups[1].Value); } } catch (Exception) { }
        var starts = new Hashtable(StringComparer.CurrentCultureIgnoreCase); foreach (Engine.StartEntry one in Menu()) starts[one.AppID] = Engine.Token(Engine.CleanName(one.Name));
        string sizeFile = Path.Combine(folder, "tamanos.json"); Hashtable sizes = Data.Read(sizeFile); bool changed = false; var ignored = new List<string>(); foreach (object one in Data.Many(settings["AppsIgnoradas"])) ignored.Add(one as string); string[] serviceList = services.ToArray();
        foreach (AppInfo app in apps)
        {
            string prefix = app.Folder == null ? null : app.Folder + "\\"; Match m = Regex.Match(app.Package ?? "", "^(.+)_([a-z0-9]{13})$", RegexOptions.IgnoreCase); string[] family = m.Success ? new[] { @"\WindowsApps\" + m.Groups[1].Value + "_", "__" + m.Groups[2].Value + "\\" } : null;
            foreach (int i in Engine.UsesOf(keys, prefix, family, app.Programs, app.Package, Engine.Token(app.Short), starts)) { app.Uses += usage[i].Times; if (usage[i].When != null && (app.LastUse == null || usage[i].When > app.LastUse)) app.LastUse = usage[i].When; }
            Played game; if (app.SteamId != null && played.TryGetValue(app.SteamId, out game) && game.When != null) app.LastUse = game.When;
            if (prefix != null) { app.Open = Engine.AnyInside(running, prefix); if (app.Bytes == 0 && !app.Component) try { app.Bytes = Measured(app.Folder, sizes, ref changed); } catch (Exception) { } app.Service = Engine.AnyInside(serviceList, prefix); }
            app.Ignored = ignored.Exists(one => Same(one, app.Id)); Judge(app, Since);
        }
        if (changed) { var gone = new List<object>(); foreach (object one in sizes.Keys) if (!Directory.Exists((string)one)) gone.Add(one); foreach (object one in gone) sizes.Remove(one); try { Data.Update(sizeFile, old => sizes); } catch (Exception) { } }
        return apps;
    }

    private static string Ago(DateTime when) { return Data.Age(when.ToString("o")); }
    public static void Judge(AppInfo app, DateTime? since)
    {
        DateTime now = DateTime.Now; double? days = app.LastUse == null ? (double?)null : Math.Max(0, (now - app.LastUse.Value).TotalDays), age = app.Installed == null ? (double?)null : (now - app.Installed.Value).TotalDays;
        app.Level = app.Component ? "Componente" : app.Uses >= 50 && (app.Open || days == null || days <= 14) ? "Mucho" : app.Open || app.Uses >= 10 || (days != null && days <= 7) ? "Normal" : app.Uses > 0 || days != null ? "Poco" : "SinDatos"; app.Advised = false;
        if (app.Component) { app.Reason = "Componente o herramienta: otras cosas pueden necesitarla."; return; } string when = app.LastUse == null ? "" : Ago(app.LastUse.Value); if (app.Open) { app.Reason = "Está abierta ahora."; return; }
        if (app.Service) { app.Reason = when.Length > 0 ? "La abriste " + when + ". También trabaja en segundo plano." : app.Uses >= 10 ? "La usás seguido. También trabaja en segundo plano." : "Trabaja en segundo plano, no sé cuánto la usás."; return; }
        if (days != null) { if (days >= Unused) { app.Advised = true; app.Reason = "La última vez que la abriste fue " + when + "."; } else if (days >= MinDays && app.Uses <= 3) { app.Advised = true; app.Reason = "La usaste muy poco: la última vez fue " + when + "."; } else app.Reason = "La abriste " + when + "."; return; }
        if (app.Uses > 0) { app.Reason = "La usaste, pero Windows no guardó cuándo."; return; } if (age == null || age < MinDays) { app.Reason = "Instalada hace poco: todavía no opino."; return; }
        if (since == null || (now - since.Value).TotalDays < MinDays || !app.HasWindow) { app.Reason = "No tengo datos de uso."; return; }
        // Sin rastro de uso. La fecha de acceso del programa puede desmentirlo, así que si es reciente no opino.
        DateTime? touched = null; foreach (string one in app.Programs) try { DateTime access = File.GetLastAccessTime(one); if (access.Year > 1601 && (touched == null || access > touched)) touched = access; } catch (Exception) { }
        if (touched != null && (now - touched.Value).TotalDays < 3) { app.Reason = "No la vi abierta, pero algo leyó su programa hace poco."; return; }
        app.Advised = true; app.Reason = "No encontré que la hayas abierto en los últimos " + (int)Math.Round(Math.Min(age.Value, (now - since.Value).TotalDays)) + " días.";
    }

    public static void Ignore(string folder, string id, bool ignored)
    {
        Data.Update(Path.Combine(folder, "ajustes.json"), old => { var all = old as Hashtable ?? new Hashtable(StringComparer.CurrentCultureIgnoreCase); var list = new List<object>(); foreach (object one in Data.Many(all["AppsIgnoradas"])) if (one != null && !Same(one as string, id)) list.Add(one); if (ignored) list.Add(id); all["AppsIgnoradas"] = list.ToArray(); return all; });
    }
}

// ---------------------------------------------------------------- Lo que se abre solo con Windows

public sealed class StartupEntry
{
    public string Id, Kind, Name, Command, Program, Path, Value, Source, Icon, Publisher = "", Reason = "", Level = ""; public bool On, Admin, Open, Careful, Spare; public DateTime? LastUse; public double? Delay;
    public string Mark { get { return Kind + "|" + Path + "|" + Value; } }
}

public static class Startup
{
    private const string Cv = @"SOFTWARE\Microsoft\Windows\CurrentVersion\", Approved = Cv + @"Explorer\StartupApproved", StoreBase = @"Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\SystemAppData";
    private const string careful = @"security|defender|antivirus|realtek|rtk|synaptics|\belan\b|nahimic|dolby|kaspersky|bitdefender|avast|\bavg\b|\beset\b|malwarebytes|mcafee|norton";

    // Sin dato, o con el primer número par, está encendido.
    private static bool IsOn(RegistryKey hive, string place, string name) { using (RegistryKey key = hive.OpenSubKey(Approved + "\\" + place)) { var data = key == null ? null : key.GetValue(name) as byte[]; return data == null || data.Length == 0 || (data[0] & 1) == 0; } }
    private static RegistryKey Hive(string path) { return path.StartsWith("HKLM", StringComparison.OrdinalIgnoreCase) ? Registry.LocalMachine : Registry.CurrentUser; }
    private static string Sub(string path) { return Regex.Replace(path ?? "", @"^HK(LM|CU)\\", "", RegexOptions.IgnoreCase); }

    private static StartupEntry Make(string kind, string title, string command, string path, string value, bool on, bool admin, string source, string icon)
    {
        string file = ""; if (command.Length > 0) { file = AppShelf.Split(Environment.ExpandEnvironmentVariables(command))[0]; bool rooted = true; try { rooted = Path.IsPathRooted(file); } catch (Exception) { } if (file.Length > 0 && !rooted) { string full = Path.Combine(Environment.SystemDirectory, file); if (File.Exists(full)) file = full; } }
        return new StartupEntry { Id = path + "|" + value, Kind = kind, Name = title, Command = command, Program = file, Path = path, Value = value, On = on, Admin = admin, Source = source, Icon = icon.Length > 0 ? icon : file.Length > 0 ? file + "|0" : "" };
    }

    // Todo lo que se abre solo al iniciar sesión, con cuánto se usa cada una.
    public static List<StartupEntry> Find(string folder, List<AppInfo> apps)
    {
        var found = new List<StartupEntry>(); RegistryKey user = Registry.CurrentUser, machine = Registry.LocalMachine;
        foreach (object[] one in new[] { new object[] { user, "HKCU", Cv + "Run", "Run", "Solo vos" }, new object[] { machine, "HKLM", Cv + "Run", "Run", "Todos los usuarios" }, new object[] { machine, "HKLM", @"SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run", "Run32", "Todos los usuarios" } })
            using (RegistryKey key = ((RegistryKey)one[0]).OpenSubKey((string)one[2])) if (key != null) foreach (string name in key.GetValueNames())
                    {
                        // La propia app se maneja desde Ajustes.
                        string command = Convert.ToString(key.GetValue(name)); if (name.Length == 0 || command.Trim().Length == 0 || string.Equals(name, "LimpiadorIA", StringComparison.OrdinalIgnoreCase)) continue;
                        found.Add(Make("Registro", name, command, one[1] + "\\" + Approved + "\\" + one[3], name, IsOn((RegistryKey)one[0], (string)one[3], name), (string)one[1] == "HKLM", (string)one[4], ""));
                    }
        foreach (bool shared in new[] { false, true })
        {
            string place = Environment.GetFolderPath(shared ? Environment.SpecialFolder.CommonStartup : Environment.SpecialFolder.Startup); if (!Directory.Exists(place)) continue;
            foreach (string file in Directory.GetFiles(place))
            {
                string name = Path.GetFileName(file), target = file; if (string.Equals(name, "desktop.ini", StringComparison.OrdinalIgnoreCase)) continue; if (AppShelf.Like(file, @"\.lnk$")) { string link = Engine.TargetOf(file); if (!string.IsNullOrEmpty(link)) target = link; }
                found.Add(Make("Carpeta", Path.GetFileNameWithoutExtension(name), "\"" + target + "\"", (shared ? "HKLM\\" : "HKCU\\") + Approved + @"\StartupFolder", name, IsOn(shared ? machine : user, "StartupFolder", name), shared, shared ? "Todos los usuarios" : "Solo vos", ""));
            }
        }
        // Apps de la Store: cada una anota sus tareas de arranque con un estado (2 = encendida). 3 y 4 los fija una directiva de la empresa: no se pueden cambiar.
        var names = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase); var ids = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase); AppShelf.StoreNames(names, ids);
        using (RegistryKey root = user.OpenSubKey(StoreBase)) if (root != null) foreach (string family in root.GetSubKeyNames())
                {
                    if (!names.ContainsKey(family)) continue; using (RegistryKey package = root.OpenSubKey(family)) foreach (string task in package.GetSubKeyNames()) using (RegistryKey key = package.OpenSubKey(task))
                            { object state = key == null ? null : key.GetValue("State"); if (state is int && (int)state >= 0 && (int)state <= 2) found.Add(Make("Store", names[family], "", "HKCU\\" + StoreBase + "\\" + family + "\\" + task, family, (int)state == 2, false, "Microsoft Store", @"shell:AppsFolder\" + ids[family])); }
                }

        string windows = Directory.GetParent(Environment.SystemDirectory).FullName.TrimEnd('\\') + "\\";
        foreach (StartupEntry item in found)
        {
            AppInfo owner = null; if (item.Kind == "Store") owner = apps.Find(one => string.Equals(one.Package, item.Value, StringComparison.OrdinalIgnoreCase));
            else if (item.Program.Length > 0) { foreach (AppInfo one in apps) if (one.Folder != null && item.Program.StartsWith(one.Folder + "\\", StringComparison.OrdinalIgnoreCase) && (owner == null || one.Folder.Length > owner.Folder.Length)) owner = one; if (File.Exists(item.Program)) try { item.Publisher = (FileVersionInfo.GetVersionInfo(item.Program).CompanyName ?? "").Trim(); } catch (Exception) { } }
            if (owner != null) { item.LastUse = owner.LastUse; item.Open = owner.Open; item.Level = owner.Level; if (item.Publisher.Length == 0) item.Publisher = owner.Publisher; }
            if (item.Name == "SecurityHealth") item.Name = "Seguridad de Windows"; else if (owner != null && item.Kind == "Registro" && !item.Name.Contains(" ")) item.Name = owner.Short;
            item.Careful = item.Program.StartsWith(windows, StringComparison.OrdinalIgnoreCase) || AppShelf.Like(item.Name + " " + item.Publisher, careful); double? days = item.LastUse == null ? (double?)null : (DateTime.Now - item.LastUse.Value).TotalDays;
            // Con la unidad desenchufada no sé si el programa sigue ahí.
            bool gone = false; try { gone = Regex.IsMatch(item.Program, @"^[A-Za-z]:\\") && !File.Exists(item.Program) && Directory.Exists(Path.GetPathRoot(item.Program)); } catch (Exception) { }
            if (!item.On) item.Reason = "Apagada: no se abre sola."; else if (gone) { item.Reason = "Su programa ya no existe: podés apagarla sin problema."; item.Spare = true; } else if (item.Careful) item.Reason = "Es de Windows, de la seguridad o del sonido: mejor dejala encendida.";
            else if (item.Level == "Poco" && days >= 30) { item.Reason = "No la abrís desde " + Data.Age(item.LastUse.Value.ToString("o")) + ". Apagada, la abrís vos cuando la necesites."; item.Spare = true; } else item.Reason = item.Level == "Mucho" ? "La usás mucho: te conviene que ya esté abierta." : "Si la apagás, sigue instalada: solo deja de abrirse sola.";
        }
        // Lo que midió Diagnóstico en los últimos arranques, si ya hay alguno. Va con los nombres definitivos.
        Dictionary<string, double> costs = Costs(folder, found); foreach (StartupEntry item in found) { double cost; if (costs.TryGetValue(item.Id, out cost)) { item.Delay = cost; if (cost >= 2) item.Reason += " Al prender usa " + cost.ToString("0.#") + " s de procesador."; } }
        var order = new List<KeyValuePair<int, StartupEntry>>(); foreach (StartupEntry one in found) order.Add(new KeyValuePair<int, StartupEntry>(order.Count, one)); order.Sort((a, b) => { int by = string.Compare(a.Value.Name, b.Value.Name, StringComparison.CurrentCultureIgnoreCase); return by != 0 ? by : a.Key.CompareTo(b.Key); }); return order.ConvertAll(one => one.Value);
    }

    private static Dictionary<string, double> Costs(string folder, List<StartupEntry> items)
    {
        var costs = new Dictionary<string, double>(); var boots = new List<Hashtable>(); foreach (object one in Data.Many(Data.Read(Path.Combine(folder, "arranques.json"))["Arranques"])) if (one is Hashtable) boots.Add((Hashtable)one); if (boots.Count > 5) boots.RemoveRange(0, boots.Count - 5);
        foreach (StartupEntry item in items)
        {
            if (!item.On) continue; var names = new List<string>(); if (item.Program.Length > 0) try { names.Add(Path.GetFileNameWithoutExtension(item.Program)); } catch (Exception) { }
            // Algunos se abren con un ayudante («Update.exe --processStart Discord.exe»): vale cualquiera de los dos.
            foreach (Match m in Regex.Matches(item.Command, "([^\\\\/\"\\s]+)\\.exe")) names.Add(m.Groups[1].Value); names.RemoveAll(one => one.Length == 0 || Array.IndexOf(new[] { "update", "cmd", "rundll32", "powershell", "explorer", "wscript" }, one.ToLowerInvariant()) >= 0);
            var seen = new List<double>(); foreach (Hashtable boot in boots)
            {
                double sum = 0; bool any = false; foreach (object raw in Data.Many(boot["Programas"])) { var program = raw as Hashtable; if (program == null) continue; string process = program["Proceso"] as string; if (names.Exists(one => string.Equals(one, process, StringComparison.OrdinalIgnoreCase)) || string.Equals(program["Nombre"] as string, item.Name, StringComparison.OrdinalIgnoreCase)) { any = true; sum += Convert.ToDouble(program["Cpu"], CultureInfo.InvariantCulture); } }
                if (any) seen.Add(sum);
            }
            if (seen.Count == 0) continue; seen.Sort(); int half = seen.Count / 2; costs[item.Id] = Math.Round(seen.Count % 2 == 1 ? seen[half] : (seen[half - 1] + seen[half]) / 2, 1);
        }
        return costs;
    }

    // ---- Prender y apagar

    // Solo escribe donde escribe el Administrador de tareas. También corre con permiso de administrador, así que revisa la clave acá mismo.
    public static void Set(string kind, string path, string value, bool on)
    {
        string sub = Sub(path);
        if (kind == "Store")
        {
            if (!Regex.IsMatch(path, @"^HKCU\\Software\\Classes\\Local Settings\\Software\\Microsoft\\Windows\\CurrentVersion\\AppModel\\SystemAppData\\[^\\]+\\[^\\]+$", RegexOptions.IgnoreCase)) throw new InvalidOperationException("Clave no permitida.");
            using (RegistryKey key = Registry.CurrentUser.OpenSubKey(sub, true))
            {
                if (key == null) throw new InvalidOperationException("Esa aplicación ya no está."); key.SetValue("State", on ? 2 : 1, RegistryValueKind.DWord);
                if (on) key.SetValue("UserEnabledStartupOnce", 1, RegistryValueKind.DWord); else key.SetValue("LastDisabledTime", (int)(DateTime.UtcNow - new DateTime(1970, 1, 1)).TotalSeconds, RegistryValueKind.DWord);
            }
            return;
        }
        if (!Regex.IsMatch(sub, @"^SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Explorer\\StartupApproved\\(Run|Run32|StartupFolder)$", RegexOptions.IgnoreCase)) throw new InvalidOperationException("Clave no permitida.");
        var data = new byte[12]; if (on) data[0] = 2; else { data[0] = 3; BitConverter.GetBytes(DateTime.UtcNow.ToFileTimeUtc()).CopyTo(data, 4); }
        using (RegistryKey key = Hive(path).CreateSubKey(sub)) key.SetValue(value, data, RegistryValueKind.Binary);
    }

    // Prende o apaga varios: lo de todos los usuarios va en un solo pedido de permiso. Devuelve el motivo de cada uno que no se pudo, o nada.
    public static string[] Switch(string folder, List<StartupEntry> items, bool on)
    {
        var errors = new string[items.Count]; var shared = new List<int>();
        for (int i = 0; i < items.Count; i++) if (items[i].Admin) shared.Add(i); else try { Set(items[i].Kind, items[i].Path, items[i].Value, on); } catch (Exception fault) { errors[i] = fault.Message; }
        if (shared.Count > 0)
        {
            var list = new List<object>(); foreach (int i in shared) list.Add(new Hashtable { { "Tipo", items[i].Kind }, { "Ruta", items[i].Path }, { "Valor", items[i].Value }, { "Encender", on } }); string[] answers = null; try { answers = Raised.Ask(folder, "arranque", list.ToArray()); } catch (Exception) { }
            for (int i = 0; i < shared.Count; i++) errors[shared[i]] = answers == null || i >= answers.Length ? "no diste permiso" : answers[i].Length > 0 ? answers[i] : null;
        }
        for (int i = 0; i < items.Count; i++) if (errors[i] == null) { Records.Log(folder, on ? "Arranque encendido" : "Arranque apagado", items[i].Name, 0, items[i].Command); Remember(folder, items[i], on); Paced.Drop(folder, items[i]); if (on) Forget(folder, items[i]); } return errors;
    }

    private static string MarkOf(Hashtable one) { return one["Tipo"] + "|" + one["Ruta"] + "|" + one["Valor"]; }
    // Lo que la app apagó queda anotado, para vigilar que no vuelva solo.
    private static void Remember(string folder, StartupEntry item, bool on)
    {
        Data.Update(Path.Combine(folder, "ajustes.json"), old =>
        {
            var all = old as Hashtable ?? new Hashtable(StringComparer.CurrentCultureIgnoreCase); var list = new List<object>(); foreach (object one in Data.Many(all["ArranqueApagado"])) if (one is Hashtable && !string.Equals(MarkOf((Hashtable)one), item.Mark, StringComparison.OrdinalIgnoreCase)) list.Add(one);
            if (!on) list.Add(new Hashtable { { "Tipo", item.Kind }, { "Ruta", item.Path }, { "Valor", item.Value }, { "Nombre", item.Name }, { "Admin", item.Admin }, { "Fecha", DateTime.Now.ToString("o") } }); all["ArranqueApagado"] = list.ToArray(); return all;
        });
    }
    private static string Loose(string mark) { return Regex.Replace(Regex.Replace(mark, @"\{[0-9A-Fa-f\-]{36}\}", ""), @"\d+(\.\d+)*", "#").ToLowerInvariant(); }
    // Lo que prendés vos deja de vigilarse también en «Programas apagados».
    private static void Forget(string folder, StartupEntry item)
    {
        string file = Path.Combine(folder, "apagados.json"); if (!File.Exists(file)) return; string mark = Loose(item.Mark);
        Data.Update(file, old =>
        {
            var all = old as Hashtable; if (all == null) return old; var left = new List<object>(); foreach (object raw in Data.Many(all["Programas"])) { var program = raw as Hashtable; if (program == null) continue; var pieces = new List<object>(); foreach (object piece in Data.Many(program["Piezas"])) if (piece is Hashtable && Loose(MarkOf((Hashtable)piece)) != mark) pieces.Add(piece); program["Piezas"] = pieces.ToArray(); if (pieces.Count > 0) left.Add(program); }
            all["Programas"] = left.ToArray(); return all;
        });
    }

    // El Administrador de tareas y la app escriben en el mismo lugar: manda lo último que hizo la persona, sea donde sea.
    public static void Sync(string folder, List<StartupEntry> items)
    {
        string file = Path.Combine(folder, "ajustes.json"); var on = new Dictionary<string, StartupEntry>(StringComparer.OrdinalIgnoreCase); foreach (StartupEntry one in items) if (one.On) on[one.Mark] = one; var back = new List<StartupEntry>();
        foreach (object one in Data.Many(Data.Read(file)["ArranqueApagado"])) { StartupEntry item; if (one is Hashtable && on.TryGetValue(MarkOf((Hashtable)one), out item)) back.Add(item); }
        foreach (StartupEntry one in back) { Remember(folder, one, true); if (Chosen(one)) Forget(folder, one); }
    }
    // Si lo encendió la persona, queda anotado a mano; un programa que se vuelve a anotar solo no lo toca.
    internal static bool Chosen(StartupEntry item)
    {
        using (RegistryKey key = Hive(item.Path).OpenSubKey(Sub(item.Path))) { if (key == null) return false; if (item.Kind == "Store") { object state = key.GetValue("State"); return state is int && (int)state == 2; } var data = key.GetValue(item.Value) as byte[]; return data != null && data.Length > 0 && (data[0] & 1) == 0; }
    }
}

// ---------------------------------------------------------------- Lo que necesita permiso de administrador

// La misma app se abre un momento con permiso, hace solo lo de la lista y se cierra. La huella evita que alguien cambie la lista mientras Windows pregunta.
public static class Raised
{
    // ¿Windows va a preguntar antes de dar permisos? Con el control de cuentas en «No notificar nunca» un administrador los recibe sin ventana.
    public static bool Prompts()
    {
        System.Security.Principal.WindowsIdentity me = System.Security.Principal.WindowsIdentity.GetCurrent(); if (new System.Security.Principal.WindowsPrincipal(me).IsInRole(System.Security.Principal.WindowsBuiltInRole.Administrator)) return false; bool can = false; foreach (System.Security.Claims.Claim one in me.Claims) if (one.Value == "S-1-5-32-544") can = true; if (!can) return true;
        using (RegistryKey key = Registry.LocalMachine.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Policies\System")) { object ask = key == null ? null : key.GetValue("ConsentPromptBehaviorAdmin"); return !(ask is int && (int)ask == 0); }
    }
    private static string Hash(byte[] bytes) { using (SHA256 by = SHA256.Create()) return BitConverter.ToString(by.ComputeHash(bytes)).Replace("-", ""); }

    public static string[] Ask(string folder, string action, object[] items) { long[] bytes; return Ask(folder, action, items, out bytes); }
    // Por cada pedido, el motivo si no salió (vacío: bien) y los bytes que liberó.
    public static string[] Ask(string folder, string action, object[] items, out long[] bytes_) { Hashtable said = Send(folder, action, items); bytes_ = Array.ConvertAll(Data.Many(said["Bytes"]), one => Data.Long(one)); return Array.ConvertAll(Data.Many(said["Errores"]), one => one as string ?? ""); }
    internal static Hashtable Send(string folder, string action, object[] items, string point = "")
    {
        // Cada pedido en su carpeta: la medición de los FPS dura minutos y no se puede mezclar con otro.
        string place = Path.Combine(folder, "permiso", Guid.NewGuid().ToString("N")), list = Path.Combine(place, "lista.json"), result = Path.Combine(place, "resultado.json"); Directory.CreateDirectory(place); File.Delete(result); byte[] bytes = new UTF8Encoding(false).GetBytes(Data.Write(new Hashtable { { "Lista", items }, { "Punto", point }, { "Usuario", System.Security.Principal.WindowsIdentity.GetCurrent().User.Value } })); File.WriteAllBytes(list, bytes);
        try
        {
            var start = new ProcessStartInfo(Assembly.GetEntryAssembly().Location, "--permiso " + action + " \"" + place + "\" " + Hash(bytes)) { Verb = "runas", UseShellExecute = true, WindowStyle = ProcessWindowStyle.Hidden }; using (Process one = Process.Start(start)) one.WaitForExit();
            if (!File.Exists(result)) throw new InvalidOperationException("No terminó el trabajo con permisos de administrador."); return Data.Read(result);
        }
        finally { try { Directory.Delete(place, true); } catch (Exception) { } }
    }

    public static int Run(string[] args)
    {
        if (args.Length != 4) return 2; byte[] bytes = File.ReadAllBytes(Path.Combine(args[2], "lista.json")); if (Hash(bytes) != args[3]) return 5; var errors = new List<object>(); List<object> freed = new List<object>(), files = new List<object>(), stuck = new List<object>(); var broken = new HashSet<long>(); var order = (Hashtable)Data.Parse(Encoding.UTF8.GetString(bytes)); string owner = order["Usuario"] as string ?? "", point = order["Punto"] as string ?? ""; if (point.Length > 0) point = SystemPoint.Create(point);
        foreach (object raw in Data.Many(order["Lista"]))
        {
            string failed = ""; long bytes_ = 0; int files_ = 0, stuck_ = 0; var one = (Hashtable)raw;
            try
            {
                if (Array.Exists(Data.Many(one["Tras"]), x => broken.Contains(Data.Long(x)))) throw new InvalidOperationException("La dejo hasta que se pueda quitar su carpeta.");
                if (args[1] == "ajuste") WindowsValue.Set(TweakValue.Ordered(one), owner); else if (args[1] == "lanzador") Launchers.Set(Launcher_.Saved(one), one["Encender"] is bool && (bool)one["Encender"], false); else if (args[1] == "arranque") Startup.Set(one["Tipo"] as string, one["Ruta"] as string, one["Valor"] as string, one["Encender"] is bool && (bool)one["Encender"]); else if (args[1] == "quitar") AppRules.Remove(one, owner); else if (args[1] == "restaurar") AppRules.Restore(one, owner); else if (args[1] == "optimizar") Disks.Optimize(one["Letra"] as string); else if (args[1] == "windows") bytes_ = WindowsSpace.Clear(one["Parte"] as string, out failed);
                else if (args[1] == "limpiar") { WindowsParts.Done done = WindowsParts.Clear(WindowsParts.Windows, one["Parte"] as string, true); failed = done.Why; bytes_ = done.Bytes; files_ = done.Files; stuck_ = done.Failed; }
                else if (args[1] == "juego-servicios") GameMode.Service(one["Servicio"] as string, one["Parar"] is bool && (bool)one["Parar"]); else if (args[1] == "fps-permiso") FpsMeter.Trace(one["Ruta"] as string);
                else if (args[1] == "controladores-copiar") failed = DriverVault.Export(one["Carpeta"] as string); else if (args[1] == "controladores-reponer") failed = DriverVault.Install(one["Carpeta"] as string); else if (args[1] == "subida") UploadLimits.Set(one["Ruta"] as string, (int)Data.Long(one["Tope"]));
                else if (args[1] == "suspension") failed = SleepBook.Ask(); else if (args[1] == "latencia") failed = LatencyTrace.Run((int)Data.Long(one["Segundos"])); else if (args[1] == "reparar") failed = Repair.Run(one["Que"] as string);
                else if (args[1] == "compactar") VirtualDisks.Shrink(Array.ConvertAll(Data.Many(one["Rutas"]), x => (string)x)); else throw new InvalidOperationException("Pedido desconocido.");
            }
            catch (Exception fault) { failed = fault.Message; if (one["Indice"] != null) broken.Add(Data.Long(one["Indice"])); }
            errors.Add(failed); freed.Add(bytes_); files.Add(files_); stuck.Add(stuck_);
        }
        File.WriteAllText(Path.Combine(args[2], "resultado.json"), Data.Write(new Hashtable { { "Errores", errors.ToArray() }, { "Bytes", freed.ToArray() }, { "Archivos", files.ToArray() }, { "Fallidos", stuck.ToArray() }, { "Punto", point } }), new UTF8Encoding(false)); return 0;
    }
}
