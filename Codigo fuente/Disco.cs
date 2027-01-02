using System;
using System.Collections;
using System.Collections.Generic;
using System.Linq;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using Microsoft.Win32;

// Lo que hace la página Disco: salud, espacio de Windows, discos virtuales, llevar carpetas a otra unidad y «¿Qué es esto?». Las mismas reglas que el motor.

// ---------------------------------------------------------------- Preguntas a Windows (WMI), sin cargar bibliotecas de más
public static class WinQuery
{
    // Cada fila es una tabla con lo pedido. Un arreglo queda como object[].
    public static List<Hashtable> Ask(string space, string query, params string[] names)
    {
        var rows = new List<Hashtable>(); Each(space, query, one => rows.Add(Row(one, names))); return rows;
    }
    // Cada dato se pide derecho al objeto. Pasando por su lista de propiedades son tres llamadas por dato: los 293 servicios de una PC gastaban 1,5 segundos de procesador en lugar de 0,2.
    public static Hashtable Row(object one, params string[] names)
    {
        object all = null; var row = new Hashtable(StringComparer.OrdinalIgnoreCase);
        foreach (string name in names)
        {
            object value; try { value = Com.Get(one, name); } catch (Exception) { try { if (all == null) all = Com.Get(one, "Properties_"); value = Com.Get(Com.Call(all, "Item", name, 0), "Value"); } catch (Exception) { value = null; } } row[name] = value is DBNull ? null : value;
        }
        return row;
    }
    public static void Each(string space, string query, Action<object> with)
    {
        // 0: la respuesta entera. Con lectura de a una (48), .NET recibe solo la primera fila.
        object service = Com.Call(Com.New("WbemScripting.SWbemLocator"), "ConnectServer", ".", space); foreach (object one in (IEnumerable)Com.Call(service, "ExecQuery", query, "WQL", 0)) with(one);
    }
    public static long Long(object value) { return value == null ? 0 : Convert.ToInt64(value, System.Globalization.CultureInfo.InvariantCulture); }
}

// ---------------------------------------------------------------- Los discos
public sealed class DiskState { public string Id = "", Name = "", Kind = "", State = ""; public long Bytes; public List<string> Letters = new List<string>(), Notes = new List<string>(); public int? Wear, Heat; public DiskLife Life; public List<LifePoint> Past = new List<LifePoint>(); }
public sealed class DriveState { public string Letter = "", Name = "", Kind = "", Volume = "", Advice = "", Text = ""; public long Bytes, Free; public int Health, Broken = -1; public DateTime? Last; }

public static class Disks
{
    private const string space = @"root\Microsoft\Windows\Storage";
    private static List<Hashtable> Physical() { return WinQuery.Ask(space, "SELECT * FROM MSFT_PhysicalDisk", "DeviceId", "FriendlyName", "MediaType", "BusType", "Size", "HealthStatus", "OperationalStatus"); }
    internal static List<Hashtable> Partitions() { try { return WinQuery.Ask(space, "SELECT DiskNumber, DriveLetter FROM MSFT_Partition", "DiskNumber", "DriveLetter").FindAll(one => WinQuery.Long(one["DriveLetter"]) != 0); } catch (Exception) { return new List<Hashtable>(); } }
    private static string Letter(Hashtable one) { return ((char)WinQuery.Long(one["DriveLetter"])).ToString(); }

    // SSD, disco rígido o USB. Lo que Windows no sabe se lo pregunta al disco.
    private static string Kind(Hashtable disk) { switch (WinQuery.Long(disk["MediaType"])) { case 4: return "SSD"; case 3: return "Disco rígido"; } if (WinQuery.Long(disk["BusType"]) == 7) return "Disco USB"; switch (DiskKind.Spins(int.Parse((string)disk["DeviceId"]))) { case 1: return "Disco rígido"; case 0: return "SSD"; } return "Disco"; }

    public static List<DiskState> Health()
    {
        List<Hashtable> disks = Physical(), parts = Partitions(); disks.Sort((a, b) => int.Parse((string)a["DeviceId"]).CompareTo(int.Parse((string)b["DeviceId"]))); var found = new List<DiskState>(); var names = new Dictionary<long, string> { { 3, "anda con problemas" }, { 5, "va a fallar pronto" }, { 6, "error" }, { 7, "error que no se puede reparar" }, { 10, "detenido" }, { 12, "no responde" }, { 13, "se cortó la comunicación" } };
        foreach (Hashtable disk in disks)
        {
            string id = (string)disk["DeviceId"]; var one = new DiskState { Id = id, Name = (disk["FriendlyName"] as string ?? "").Trim(), Kind = Kind(disk), Bytes = WinQuery.Long(disk["Size"]), State = disk["HealthStatus"] == null ? "Sin datos" : new[] { "Bien", "Atención", "Mal", "Sin datos" }[Math.Min(3, (int)WinQuery.Long(disk["HealthStatus"]))] };
            foreach (Hashtable part in parts) if (WinQuery.Long(part["DiskNumber"]).ToString() == id) one.Letters.Add(Letter(part) + ":"); var says = new List<string>(); foreach (object raw in Data.Many(disk["OperationalStatus"])) { long code = WinQuery.Long(raw); if (code > 2 || code < 0) { string name; says.Add(names.TryGetValue(code, out name) ? Idioma.T(name) : Idioma.T("código") + " " + code); } }
            if (says.Count > 0) one.Notes.Add("Windows informa: " + string.Join(", ", says.ToArray()));
            // El desgaste y la temperatura, solo como administrador.
            try
            {
                WinQuery.Each(space, "SELECT * FROM MSFT_PhysicalDisk WHERE DeviceId='" + id + "'", disk_ =>
                {
                    foreach (object raw in (IEnumerable)Com.Call(disk_, "Associators_", "", "MSFT_StorageReliabilityCounter"))
                    {
                        Hashtable count = WinQuery.Row(raw, "Wear", "Temperature", "ReadErrorsUncorrected"); if (WinQuery.Long(count["Wear"]) != 0) one.Wear = (int)WinQuery.Long(count["Wear"]); if (WinQuery.Long(count["Temperature"]) != 0) one.Heat = (int)WinQuery.Long(count["Temperature"]);
                        long errors = WinQuery.Long(count["ReadErrorsUncorrected"]); if (errors != 0) { one.Notes.Add(errors + " errores de lectura sin corregir"); if (one.State == "Bien") one.State = "Atención"; } break;
                    }
                });
            }
            catch (Exception) { }
            // Sin permisos, el propio disco lo dice si es NVMe.
            try { one.Life = DiskLives.Ask(id); } catch (Exception) { } if (one.Life != null) { if (one.Wear == null) one.Wear = one.Life.Wear; if (one.Heat == null) one.Heat = one.Life.Heat; if (one.Life.Warns && one.State == "Bien") { one.State = "Atención"; one.Notes.Add("el disco avisa que algo anda mal"); } if (one.Life.Errors > 0) one.Notes.Add(one.Life.Errors + " errores que no pudo corregir"); }
            if (one.Wear >= 90 && one.State == "Bien") { one.State = "Atención"; one.Notes.Add("desgaste del " + one.Wear + " %"); } found.Add(one);
        }
        return found;
    }

    // Mide la salud y dice qué discos empeoraron desde la última vez.
    public static List<DiskState> Update(string folder, out List<DiskState> worse)
    {
        string file = Path.Combine(folder, "salud.json"); Hashtable saved = Data.Read(file); var before = saved["Estados"] as Hashtable ?? new Hashtable(); List<DiskState> disks = Health(); worse = disks.FindAll(one => (one.State == "Atención" || one.State == "Mal") && before[one.Name] as string != one.State);
        var states = new Hashtable(); foreach (DiskState one in disks) states[one.Name] = one.State; var lives = saved["Vida"] as Hashtable ?? new Hashtable(); foreach (DiskState one in disks) if (one.Life != null) { string key = one.Name + " " + one.Id; List<Hashtable> past = DiskLives.Add(lives[key], one.Life, DateTime.Now); lives[key] = past.ToArray<object>(); one.Past = DiskLives.Points(lives[key]); }
        Data.Update(file, all => new Hashtable { { "Fecha", DateTime.Now.ToString("o") }, { "Estados", states }, { "Vida", lives } }); return disks;
    }

    // Unidades internas que Windows sabe optimizar, y cuándo lo hizo por última vez. Las USB quedan afuera.
    public static List<DriveState> Fixed()
    {
        var disks = new Dictionary<string, Hashtable>(); try { foreach (Hashtable one in Physical()) disks[(string)one["DeviceId"]] = one; } catch (Exception) { } var volumes = new Dictionary<string, Hashtable>(); var found = new List<DriveState>();
        try { foreach (Hashtable one in WinQuery.Ask(space, "SELECT * FROM MSFT_Volume", "DriveLetter", "DriveType", "FileSystem", "FileSystemLabel", "Size", "SizeRemaining", "UniqueId")) if (WinQuery.Long(one["DriveLetter"]) != 0 && WinQuery.Long(one["DriveType"]) == 3 && (one["FileSystem"] as string == "NTFS" || one["FileSystem"] as string == "ReFS")) volumes[Letter(one)] = one; } catch (Exception) { }
        List<Hashtable> parts = Partitions(); parts.Sort((a, b) => WinQuery.Long(a["DriveLetter"]).CompareTo(WinQuery.Long(b["DriveLetter"])));
        foreach (Hashtable part in parts)
        {
            Hashtable disk, volume; string letter = Letter(part); if (!volumes.TryGetValue(letter, out volume)) continue; disks.TryGetValue(WinQuery.Long(part["DiskNumber"]).ToString(), out disk); if (disk != null && WinQuery.Long(disk["BusType"]) == 7) continue;
            var one = new DriveState { Letter = letter, Name = volume["FileSystemLabel"] as string ?? "", Kind = disk == null ? "Disco" : Kind(disk), Bytes = WinQuery.Long(volume["Size"]), Free = WinQuery.Long(volume["SizeRemaining"]), Health = disk == null ? 0 : (int)WinQuery.Long(disk["HealthStatus"]), Volume = volume["UniqueId"] as string ?? "" }; Statistics(one); string[] says = Advice(one, DateTime.Now); one.Advice = says[0]; one.Text = says[1]; found.Add(one);
        }
        return found;
    }
    // Lo que anotó Windows la última vez que optimizó una unidad: la fecha y cuánto quedó fragmentada. Se lee sin permiso.
    private static void Statistics(DriveState one)
    {
        Match m = Regex.Match(one.Volume, @"Volume\{[0-9a-fA-F-]+\}"); if (!m.Success) return; using (RegistryKey key = Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\Dfrg\Statistics\" + m.Value))
        {
            var raw = key == null ? null : key.GetValue("LastRunTime") as byte[]; if (raw == null || raw.Length < 16) return; var n = new int[8]; for (int i = 0; i < 8; i++) n[i] = BitConverter.ToUInt16(raw, 2 * i); if (n[0] < 2000) return;
            try { one.Last = new DateTime(n[0], n[1], n[3], n[4], n[5], n[6]); if (WinQuery.Long(key.GetValue("MovableFiles")) != 0) one.Broken = (int)WinQuery.Long(key.GetValue("LastRunPercentFragmentation")); } catch (Exception) { }
        }
    }
    // Qué conviene hacer con una unidad. Windows las revisa cada semana; si pasó un mes, no lo está haciendo.
    public static string[] Advice(DriveState one, DateTime now)
    {
        bool ssd = one.Kind == "SSD"; double share = one.Free / Math.Max(1.0, one.Bytes), days = one.Last == null ? -1 : (now - one.Last.Value).TotalDays;
        if (one.Health == 1 || one.Health == 2) return new[] { "Dejalo", "El disco avisa que está fallando. Copiá tus archivos antes que nada." };
        if (!ssd && share < 0.1) return new[] { "Liberar", "Liberá lugar primero: sin espacio no se puede desfragmentar bien." };
        if (!ssd && one.Broken >= 10) return new[] { "Conviene", "Conviene: los archivos están en pedazos y tardan más en abrir." };
        if (days < 0) return new[] { "Conviene", ssd ? "Conviene: Windows nunca le pasó TRIM." : "Conviene: Windows nunca lo optimizó." };
        if (days > 30) return new[] { "Conviene", ssd ? "Conviene: hace más de un mes que no recibe TRIM." : "Conviene: hace más de un mes que no se optimiza." };
        if (share < 0.1) return new[] { "Liberar", "Al día, pero casi lleno: un SSD sin lugar escribe más lento." }; return new[] { "Bien", "Al día: no hace falta." };
    }
    // Con permiso. /O hace lo que corresponde a cada disco.
    internal static void Optimize(string letter) { if (!Regex.IsMatch(letter ?? "", "^[A-Za-z]$")) throw new InvalidOperationException("Unidad no permitida."); int code = AppRules.Launch("defrag.exe", letter + ": /O"); if (code != 0) throw new InvalidOperationException("Windows no pudo (código " + code + ")"); }
    // Uno por letra: vacío si salió bien, o el motivo.
    public static string[] Optimize(string folder, string[] letters, Action<string> says)
    {
        says("Windows está optimizando los discos. Un disco rígido puede tardar horas…"); string[] made = null; try { made = Raised.Ask(folder, "optimizar", Array.ConvertAll(letters, one => (object)new Hashtable { { "Letra", one } })); } catch (Exception) { } var answers = new string[letters.Length];
        for (int i = 0; i < letters.Length; i++) { answers[i] = made == null || i >= made.Length ? "hacía falta el permiso de Windows" : made[i]; if (answers[i].Length == 0) Records.Log(folder, "Disco optimizado", letters[i] + ":", 0, ""); } return answers;
    }
}

// ---------------------------------------------------------------- Espacio que guarda Windows
public sealed class SpacePart { public string Id = "", Name = "", Text = "", Why = ""; public long Bytes = -1; public DateTime? Since; }

public static class WindowsSpace
{
    private static readonly string[][] known = {
        new[] { "anterior", "Versión anterior de Windows", "Windows.old: la copia que quedó de la actualización. Borrarla impide volver a esa versión desde Configuración." },
        new[] { "sobras", "Restos de una actualización de Windows", "Los archivos con los que Windows preparó una versión nueva y no borró. Ya no hacen falta." },
        new[] { "hibernacion", "Hibernación", "Apaga la hibernación y borra su archivo. También se apaga el inicio rápido: la compu tarda unos segundos más en prender." },
        new[] { "restauracion", "Puntos de restauración viejos", "Deja solo el último punto de restauración del disco del sistema." },
        new[] { "compactar", "Comprimir Windows", "Comprime los archivos de Windows con su propia herramienta (CompactOS). Libera de 2 a 5 GB y se puede deshacer. Tarda varios minutos." } };
    private static string Root() { return Path.GetPathRoot(Environment.SystemDirectory).TrimEnd('\\'); }

    // Las carpetas que arma Windows para pasar a otra versión, si nadie las tocó en diez días.
    public static List<string> Leftovers(string root) { var found = new List<string>(); foreach (string name in new[] { "$Windows.~BT", "$Windows.~WS", "$GetCurrent" }) { var one = new DirectoryInfo(root + "\\" + name); if (one.Exists && (one.Attributes & FileAttributes.ReparsePoint) == 0 && one.LastWriteTime < DateTime.Now.AddDays(-10)) found.Add(one.FullName); } return found; }

    public static List<SpacePart> Info(string root)
    {
        root = root ?? Root(); var found = new List<SpacePart>(); Func<string, SpacePart> add = id => { string[] by = Array.Find(known, one => one[0] == id); var made = new SpacePart { Id = id, Name = by[1], Text = by[2] }; found.Add(made); return made; };
        if (Directory.Exists(root + "\\Windows.old")) { SpacePart one = add("anterior"); try { one.Since = Directory.GetCreationTime(root + "\\Windows.old"); } catch (Exception) { } }
        List<string> left = Leftovers(root); if (left.Count > 0) { SpacePart one = add("sobras"); one.Bytes = 0; foreach (string path in left) try { one.Bytes += FileTools.Measure(path, 0).Bytes; } catch (Exception) { } }
        if (File.Exists(root + "\\hiberfil.sys")) { SpacePart one = add("hibernacion"); try { one.Bytes = new FileInfo(root + "\\hiberfil.sys").Length; } catch (Exception) { } }
        add("restauracion"); if (!Compact()) add("compactar"); return found;
    }
    private static bool Compact()
    {
        try
        {
            using (Process one = Process.Start(new ProcessStartInfo(Path.Combine(Environment.SystemDirectory, "compact.exe"), "/CompactOS:query") { UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true, StandardOutputEncoding = Encoding.GetEncoding(System.Globalization.CultureInfo.CurrentCulture.TextInfo.OEMCodePage) }))
            { string said = Regex.Replace(one.StandardOutput.ReadToEnd(), @"\s+", " "); one.WaitForExit(); return Regex.IsMatch(said, "(está en un estado compacto|is in the compact state)", RegexOptions.IgnoreCase) && !Regex.IsMatch(said, "(no está en un estado compacto|is not in the compact state)", RegexOptions.IgnoreCase); }
        }
        catch (Exception) { return false; }
    }

    // Corre como administrador. Devuelve cuánto espacio quedó libre.
    internal static long Clear(string part, out string why)
    {
        string root = Root(); why = ""; var drive = new DriveInfo(root.Substring(0, 1)); long before = drive.AvailableFreeSpace; string cmd = Path.Combine(Environment.SystemDirectory, "cmd.exe"); Func<string, int> run = line => AppRules.Launch("cmd.exe", "/d /c \"" + line + "\"");
        if (part == "anterior" || part == "sobras")
        {
            List<string> folders = part == "sobras" ? Leftovers(root) : Directory.Exists(root + "\\Windows.old") ? new List<string> { root + "\\Windows.old" } : new List<string>(); if (folders.Count == 0) { why = "ya no estaba"; return 0; }
            foreach (string old in folders)
            {
                // Los archivos son de TrustedInstaller: primero pasan a ser de Administradores, sin preguntas ni idioma.
                run("icacls \"" + old + "\" /setowner *S-1-5-32-544 /T /C /Q >nul 2>&1"); run("icacls \"" + old + "\" /grant *S-1-5-32-544:F /T /C /Q >nul 2>&1"); run("attrib -r -s -h \"" + old + "\\*\" /s /d >nul 2>&1 & rd /s /q \"" + old + "\" >nul 2>&1"); if (Directory.Exists(old)) why = "quedaron archivos que Windows no dejó borrar";
            }
        }
        else if (part == "hibernacion") { int code = AppRules.Launch("powercfg.exe", "/hibernate off"); if (code != 0) why = "Windows no la apagó (código " + code + ")"; }
        else if (part == "restauracion")
        {
            string volume = WinQuery.Ask(@"root\cimv2", "SELECT DeviceID FROM Win32_Volume WHERE DriveLetter='" + root + "'", "DeviceID")[0]["DeviceID"] as string; var copies = new List<KeyValuePair<string, object>>(); WinQuery.Each(@"root\cimv2", "SELECT * FROM Win32_ShadowCopy", one => { Hashtable row = WinQuery.Row(one, "VolumeName", "InstallDate"); if (row["VolumeName"] as string == volume) copies.Add(new KeyValuePair<string, object>(row["InstallDate"] as string ?? "", one)); });
            copies.Sort((a, b) => string.CompareOrdinal(a.Key, b.Key)); if (copies.Count <= 1) { why = "no había puntos viejos"; return 0; } for (int i = 0; i < copies.Count - 1; i++) try { Com.Call(copies[i].Value, "Delete_"); } catch (Exception) { }
        }
        else if (part == "compactar") { int code = AppRules.Launch("compact.exe", "/CompactOS:always"); if (code != 0) why = "Windows no pudo (código " + code + ")"; }
        else throw new InvalidOperationException("Pedido desconocido."); return Math.Max(0, drive.AvailableFreeSpace - before);
    }

    // Un solo pedido de permiso para todo lo elegido.
    public static void Shrink(string folder, List<SpacePart> parts, Action<string> says)
    {
        says(parts.Exists(one => one.Id == "compactar" || one.Id == "anterior") ? "Windows está trabajando. Puede tardar varios minutos…" : "Achicando lo que guarda Windows…"); string[] made; long[] bytes = null; foreach (SpacePart one in parts) { one.Bytes = 0; one.Why = "no terminó"; }
        try { made = Raised.Ask(folder, "windows", parts.ConvertAll(one => (object)new Hashtable { { "Parte", one.Id } }).ToArray(), out bytes); } catch (System.ComponentModel.Win32Exception) { foreach (SpacePart one in parts) one.Why = "no diste permiso"; return; }
        long total = 0; for (int i = 0; i < parts.Count && i < made.Length; i++) { parts[i].Why = made[i]; parts[i].Bytes = bytes[i]; total += bytes[i]; if (bytes[i] > 0) Records.Log(folder, "Espacio de Windows", parts[i].Name, bytes[i], made[i]); } if (total > 0) Records.Freed(folder, total, "Espacio de Windows");
    }
}

// ---------------------------------------------------------------- Discos virtuales de WSL y Docker: crecen, pero no se achican solos
public static class VirtualDisks
{
    public sealed class Item { public string Name, Path; public long Bytes; }
    public static List<Item> All()
    {
        string local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData); var found = new List<Item>(); Action<string, string> add = (name, path) => { if (File.Exists(path) && !found.Exists(one => string.Equals(one.Path, path, StringComparison.OrdinalIgnoreCase))) found.Add(new Item { Name = name, Path = path, Bytes = new FileInfo(path).Length }); };
        using (RegistryKey key = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Lxss")) if (key != null) foreach (string id in key.GetSubKeyNames()) try { using (RegistryKey one = key.OpenSubKey(id)) { string place = one.GetValue("BasePath") as string; if (!string.IsNullOrEmpty(place)) add("WSL · " + one.GetValue("DistributionName"), Path.Combine(Regex.Replace(place, @"^\\\\\?\\", ""), "ext4.vhdx")); } } catch (Exception) { }
        add("Docker · datos", local + @"\Docker\wsl\disk\docker_data.vhdx"); add("Docker · datos", local + @"\Docker\wsl\data\ext4.vhdx"); add("Docker · sistema", local + @"\Docker\wsl\main\ext4.vhdx"); return found;
    }
    // Con permiso: apaga WSL y los compacta con diskpart.
    internal static void Shrink(string[] paths)
    {
        var lines = new List<string>(); foreach (string path in paths) { if (!File.Exists(path) || !path.EndsWith(".vhdx", StringComparison.OrdinalIgnoreCase) || path.IndexOf('"') >= 0) throw new InvalidOperationException("Disco no permitido."); lines.AddRange(new[] { "select vdisk file=\"" + path + "\"", "attach vdisk readonly", "compact vdisk", "detach vdisk" }); }
        try { AppRules.Launch("wsl.exe", "--shutdown"); } catch (Exception) { } Thread.Sleep(3000); string script = Path.Combine(Path.Combine(Directory.GetParent(Environment.SystemDirectory).FullName, "Temp"), "cia-" + Guid.NewGuid().ToString("N") + ".txt"); File.WriteAllLines(script, lines.ToArray(), new UTF8Encoding(false)); try { AppRules.Launch("diskpart.exe", "/s \"" + script + "\""); } finally { File.Delete(script); }
    }
    public static long Compact(string folder, List<Item> disks)
    {
        disks = disks.FindAll(one => File.Exists(one.Path)); if (disks.Count == 0) return 0; if (Cleaner.IsOpen(@"^(docker desktop|com\.docker\.backend)$", Cleaner.Running())) throw new InvalidOperationException("Cerrá Docker Desktop antes de compactar: tiene el disco abierto."); long total = 0; foreach (Item one in disks) one.Bytes = new FileInfo(one.Path).Length;
        string[] failed; try { failed = Raised.Ask(folder, "compactar", new object[] { new Hashtable { { "Rutas", disks.ConvertAll(one => (object)one.Path).ToArray() } } }); } catch (System.ComponentModel.Win32Exception) { throw new InvalidOperationException("Hacía falta permiso de administrador, así que no cambié nada."); } if (failed[0].Length > 0) throw new InvalidOperationException(failed[0]);
        foreach (Item one in disks) total += Math.Max(0, one.Bytes - new FileInfo(one.Path).Length); Records.Log(folder, "Discos virtuales compactados", string.Join(", ", disks.ConvertAll(one => one.Name).ToArray()), total, ""); if (total > 0) Records.Freed(folder, total, "Discos virtuales"); return total;
    }
}

// ---------------------------------------------------------------- Llevar a otro disco
// La carpeta pasa a otra unidad y en su lugar queda un enlace: los programas la siguen encontrando donde estaba. Se copia, se comprueba, y recién ahí se quita el original.
public sealed class Mover
{
    // El nombre de la carpeta en la otra unidad; las pruebas usan otro.
    public static string Place = "NitroSweep - Movido";
    private readonly string folder, list; private readonly Cleaner on; private const long GB = 1073741824;
    public Mover(string folder) { this.folder = folder; list = Path.Combine(folder, "mudanzas.json"); on = new Cleaner(folder); }
    public List<Hashtable> Moved() { object raw = null; try { string text = File.Exists(list) ? Data.Shared(list) : ""; if (text.Trim().Length > 0) raw = Data.Parse(text); } catch (Exception) { } var found = new List<Hashtable>(); foreach (object one in Data.Many(raw)) if (one is Hashtable) found.Add((Hashtable)one); return found; }
    private void Save(Func<List<object>, List<object>> change) { Data.Update(list, all => change(new List<object>(Data.Many(all))).ToArray()); }
    public static bool IsLink(string path) { try { return (File.GetAttributes(path) & FileAttributes.ReparsePoint) != 0; } catch (Exception) { return false; } }

    // Las de Windows y las que el sistema espera en su lugar no se mueven, aunque lo de adentro sí se pueda.
    public bool Can(string path)
    {
        if (!FileTools.SafePath(path, on.drives, on.windows) || !Directory.Exists(path)) return false; string full = Path.GetFullPath(path).TrimEnd('\\'), data = folder.TrimEnd('\\');
        var fixed_ = new List<string> { on.profile, on.local, on.roaming, Path.GetDirectoryName(on.local), on.downloads, data, on.local + @"\Temp", Path.GetTempPath() }; foreach (var one in new[] { Environment.SpecialFolder.ProgramFiles, Environment.SpecialFolder.ProgramFilesX86, Environment.SpecialFolder.CommonApplicationData, Environment.SpecialFolder.DesktopDirectory, Environment.SpecialFolder.MyDocuments, Environment.SpecialFolder.MyPictures, Environment.SpecialFolder.MyMusic, Environment.SpecialFolder.MyVideos }) fixed_.Add(Environment.GetFolderPath(one)); fixed_.Add(Environment.GetEnvironmentVariable("ProgramW6432"));
        if (fixed_.Exists(one => !string.IsNullOrEmpty(one) && string.Equals(one.TrimEnd('\\'), full, StringComparison.OrdinalIgnoreCase)) || full.StartsWith(data + "\\", StringComparison.OrdinalIgnoreCase)) return false;
        // La propia app, la cuarentena y lo ya movido, tampoco.
        return !Regex.IsMatch(full, @"\\(LimpiadorIA\.Cuarentena|(NitroSweep|Clean IA App) - Movido)(\\|$)", RegexOptions.IgnoreCase);
    }
    private static string Target(string source, string drive)
    {
        string place = Path.Combine(drive, Place), leaf = Path.GetFileName(source), parent = Path.GetFileName(Path.GetDirectoryName(source)), target = Path.Combine(place, leaf);
        // Dos carpetas «cache» de programas distintos no se pisan.
        if (Directory.Exists(target) && !string.IsNullOrEmpty(parent)) target = Path.Combine(place, parent + " - " + leaf); string free = target; for (int n = 2; Directory.Exists(free); n++) free = target + " (" + n + ")"; return free;
    }
    private static void Link(string link, string target) { AppRules.Launch("cmd.exe", "/d /c \"mklink /J \"" + link + "\" \"" + target + "\" >nul 2>&1\""); if (!IsLink(link)) throw new InvalidOperationException("Windows no creó el enlace: " + link); }

    // robocopy saltea los enlaces (/XJ): sin rehacerlos, la carpeta de pnpm o la de Hugging Face llegaría incompleta.
    private static void Copy(string from, string to)
    {
        List<FileTools.FolderLink> links = FileTools.FindLinks(from), odd = links.FindAll(one => one.Kind == "otro"); if (odd.Count > 0) throw new InvalidOperationException("Esa carpeta tiene adentro un enlace que no sé copiar (" + odd[0].Path + "). No cambié nada."); Directory.CreateDirectory(to);
        int code = AppRules.Launch("robocopy.exe", "\"" + from + "\" \"" + to + "\" /E /COPY:DAT /DCOPY:DAT /XJ /R:1 /W:1 /NFL /NDL /NP /NJH /NJS"); if (code >= 8) throw new InvalidOperationException("No pude copiar todo: algún programa está usando esa carpeta o hay archivos que no se pueden leer (código " + code + "). No cambié nada.");
        FileTools.SizeInfo was = FileTools.Measure(from, 0), now = FileTools.Measure(to, 0); if (was.Files != now.Files || was.Bytes != now.Bytes) throw new InvalidOperationException("La copia no quedó igual: " + now.Files + " de " + was.Files + " archivos, " + Data.Size(now.Bytes) + " de " + Data.Size(was.Bytes) + ".");
        foreach (FileTools.FolderLink one in links) { string path = Path.Combine(to, one.Path); if (one.Kind == "union") Link(path, one.Target); else if (!FileTools.CreateSymbolicLink(path, one.Target, one.Directory)) throw new InvalidOperationException("Esa carpeta tiene adentro enlaces simbólicos y Windows no me deja copiarlos (" + one.Path + "). Probá abriéndome como administrador. No cambié nada."); }
        if (FileTools.FindLinks(to).Count != links.Count) throw new InvalidOperationException("La copia no quedó igual: faltan enlaces. No cambié nada.");
    }

    public sealed class Result { public long Bytes; public string Target; public bool Left; }
    public Result Move(string source, string drive, Action<string> says)
    {
        source = Path.GetFullPath(source).TrimEnd('\\'); if (!Can(source)) throw new InvalidOperationException("Esa carpeta no se puede mover: Windows o algún programa la necesitan en su lugar."); if (string.Equals(Path.GetPathRoot(source), drive, StringComparison.OrdinalIgnoreCase)) throw new InvalidOperationException("Elegí otra unidad: ya está en esa.");
        long bytes = FileTools.Measure(source, 0).Bytes, free = new DriveInfo(drive).AvailableFreeSpace; if (free < bytes + GB) throw new InvalidOperationException("En " + drive + " no hay lugar: hacen falta " + Data.Size(bytes + GB) + " y quedan " + Data.Size(free) + "."); string target = Target(source, drive), aside = source + ".cia-mudando"; says("Copiando " + Data.Size(bytes) + " a " + drive + "…");
        // DeleteTree no entra en los enlaces, que apuntan a archivos de verdad.
        try { Copy(source, target); } catch (Exception) { FileTools.DeleteTree(target); throw; }
        // Si un programa tiene algo abierto, el cambio de nombre falla y no se toca nada.
        try { Directory.Move(source, aside); } catch (Exception fault) { FileTools.DeleteTree(target); throw new InvalidOperationException(fault is UnauthorizedAccessException ? "Para mover esa carpeta hace falta abrirme como administrador. No cambié nada." : "Algún programa está usando esa carpeta. Cerralo y probá de nuevo; no cambié nada."); }
        try { Link(source, target); } catch (Exception) { Directory.Move(aside, source); FileTools.DeleteTree(target); throw; }
        Save(all => { all.Add(new Hashtable { { "Id", Guid.NewGuid().ToString("N") }, { "Origen", source }, { "Destino", target }, { "Bytes", bytes }, { "Fecha", DateTime.Now.ToString("o") } }); return all; });
        says("Quitando la copia original…"); FileTools.DeleteFiles(aside, 0, new string[0]); FileTools.DeleteTree(aside); Records.Log(folder, "Movido a otro disco", source, bytes, "-> " + target); return new Result { Bytes = bytes, Target = target, Left = Directory.Exists(aside) };
    }
    public void Back(string id, Action<string> says)
    {
        Hashtable one = Moved().Find(x => x["Id"] as string == id); if (one == null) throw new InvalidOperationException("No encuentro esa carpeta en la lista."); string origin = (string)one["Origen"], target = (string)one["Destino"];
        if (!Directory.Exists(target)) throw new InvalidOperationException("La carpeta movida ya no está en " + target + "."); if (Directory.Exists(origin) && !IsLink(origin)) throw new InvalidOperationException("Ya hay una carpeta de verdad en " + origin + "; no la piso.");
        long bytes = FileTools.Measure(target, 0).Bytes; string drive = Path.GetPathRoot(origin); if (new DriveInfo(drive).AvailableFreeSpace < bytes + GB) throw new InvalidOperationException("En " + drive + " no hay lugar para traerla: hacen falta " + Data.Size(bytes + GB) + "."); says("Trayendo " + Data.Size(bytes) + " de vuelta…");
        // Primero el enlace: borrarlo no toca lo que hay del otro lado.
        if (IsLink(origin)) Directory.Delete(origin, false); try { Copy(target, origin); } catch (Exception) { FileTools.DeleteTree(origin); Link(origin, target); throw; }
        FileTools.DeleteTree(target); Save(all => { all.RemoveAll(x => ((Hashtable)x)["Id"] as string == id); return all; }); Records.Log(folder, "Traído de vuelta", origin, bytes, "<- " + target);
    }

    public sealed class AIFolder { public string Name, Path; public long Bytes; }
    // Modelos y descargas de IA que conviene llevar a otra unidad: lo que se baje después también queda allá.
    public List<AIFolder> AI(long least)
    {
        string profile = on.profile, cache = Cleaner.Setting("HF_HOME", null); var places = new List<string[]> {
            new[] { "Hugging Face", Cleaner.Setting("HF_HUB_CACHE", null) ?? Cleaner.Setting("HUGGINGFACE_HUB_CACHE", null) ?? (cache != null ? Path.Combine(cache, "hub") : profile + @"\.cache\huggingface\hub") }, new[] { "Ollama", Cleaner.Setting("OLLAMA_MODELS", profile + @"\.ollama\models") }, new[] { "LM Studio", profile + @"\.lmstudio\models" },
            new[] { "PyTorch", Cleaner.Setting("TORCH_HOME", profile + @"\.cache\torch") }, new[] { "pip", Cleaner.Setting("PIP_CACHE_DIR", on.local + @"\pip\cache") } };
        foreach (string[] one in on.Installs()) { string name = Cleaner.InstallName(one[1]); places.Add(new[] { "Modelos de " + (one[0] == "comfyui" ? name : "SD WebUI" + name.Substring(7)), Path.Combine(one[1], "models") }); } var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase); var found = new List<AIFolder>();
        foreach (string[] one in places) { string path = one[1].TrimEnd('\\'); if (path.Length == 0 || seen.Contains(path) || !Can(path) || Behind(path)) continue; seen.Add(path); long bytes = FileTools.Measure(path, 0).Bytes; if (bytes >= least) found.Add(new AIFolder { Name = one[0], Path = path, Bytes = bytes }); } found.Sort((a, b) => b.Bytes.CompareTo(a.Bytes)); return found;
    }
    private static bool Behind(string path) { for (; !string.IsNullOrEmpty(path); path = Path.GetDirectoryName(path)) if (IsLink(path)) return true; return false; }
}

// ---------------------------------------------------------------- ¿Qué es esto? Reglas, no una IA que conversa
public static class PathGuide
{
    // Ruta, qué es, si se puede borrar y qué hacer. Las «amplio» son lugares donde lo de adentro se reconoce mejor por sí mismo.
    private static readonly string[][] places = {
        new[] { "\\\\LimpiadorIA\\.Cuarentena(\\\\|$)", "La cuarentena de NitroSweep: lo que quitaste y todavía se puede devolver.", "No", "Manejala desde la página Cuarentena: ahí devolvés o borrás cada cosa." },
        new[] { "\\\\(NitroSweep|Clean IA App) - Movido(\\\\|$)", "Carpetas que llevé a este disco. En su lugar original quedó un acceso que apunta acá.", "No", "Si borrás esto, los programas que la usaban pierden sus archivos. Traela de vuelta desde Disco › «Ver y traer de vuelta»." },
        new[] { "^[A-Z]:\\\\Windows\\.old(\\\\|$)", "La versión anterior de Windows, que quedó después de una actualización grande.", "Sí", "Borrala con «Espacio que guarda Windows», en esta misma página: a mano no se deja." },
        new[] { "^[A-Z]:\\\\Windows\\\\WinSxS(\\\\|$)", "Los componentes de Windows y sus versiones anteriores.", "No", "Nunca a mano. «Limpiar Windows» en Limpieza achica lo que sobra de forma segura." },
        new[] { "^[A-Z]:\\\\Windows\\\\Installer(\\\\|$)", "Los instaladores que Windows guarda para reparar o desinstalar programas.", "No", "Si los borrás, después hay programas que no se pueden desinstalar ni actualizar." },
        new[] { "^[A-Z]:\\\\Windows\\\\SoftwareDistribution\\\\Download(\\\\|$)", "Actualizaciones de Windows ya bajadas.", "Sí", "Se limpian con «Limpiar Windows» en Limpieza; lo que falte se vuelve a bajar." },
        new[] { "^[A-Z]:\\\\Windows\\\\Temp(\\\\|$)", "Archivos temporales de Windows y de los instaladores.", "Sí", "Los limpia la página Limpieza; lo que esté en uso se saltea solo." },
        new[] { "^[A-Z]:\\\\Windows(\\\\|$)", "Windows mismo.", "No", "No borres nada acá a mano: la compu puede dejar de arrancar." },
        new[] { "^[A-Z]:\\\\(pagefile|swapfile)\\.sys$", "La memoria virtual de Windows: lo que no entra en la RAM.", "No", "Windows lo maneja solo; si lo achicás, los programas grandes pueden cerrarse." },
        new[] { "^[A-Z]:\\\\hiberfil\\.sys$", "Lo que guarda la hibernación y el inicio rápido.", "Cuidado", "Se borra apagando la hibernación, desde «Espacio que guarda Windows»." },
        new[] { "^[A-Z]:\\\\\\$Recycle\\.Bin(\\\\|$)", "La Papelera de reciclaje.", "Sí", "Vaciala desde la tarjeta de la Papelera en esta página." },
        new[] { "^[A-Z]:\\\\System Volume Information(\\\\|$)", "Los puntos de restauración y datos internos de Windows.", "Cuidado", "No se borra a mano. Los puntos viejos se quitan desde «Espacio que guarda Windows»." },
        new[] { "\\\\ProgramData\\\\Package Cache(\\\\|$)", "Instaladores que guardan Visual Studio, .NET y otros para repararse o desinstalarse.", "No", "Si los borrás, esos programas no se pueden reparar ni quitar bien." },
        new[] { "^[A-Z]:\\\\Program Files( \\(x86\\))?(\\\\|$)", "Programas instalados.", "No", "Para quitar uno, desinstalalo desde la página Aplicaciones: así se va entero." },
        new[] { "\\\\AppData\\\\Local\\\\Temp(\\\\|$)", "Tus archivos temporales: los programas los crean y se olvidan de borrarlos.", "Sí", "Los limpia la página Limpieza; lo que esté en uso se saltea solo.", "amplio" },
        new[] { "\\\\AppData\\\\Local\\\\Packages(\\\\|$)", "Los datos de las aplicaciones de la Microsoft Store.", "Cuidado", "Cada carpeta es de una app: si la borrás, la app pierde tus ajustes. Mejor desinstalala desde Aplicaciones." },
        new[] { "\\\\AppData\\\\Local\\\\NVIDIA\\\\(DXCache|GLCache)(\\\\|$)|\\\\NVIDIA\\\\ComputeCache(\\\\|$)|\\\\D3DSCache(\\\\|$)", "Caché de shaders de la placa de video.", "Sí", "Se regenera sola; los juegos pueden tardar un poco más la primera vez." },
        new[] { "\\\\(Google\\\\Chrome|Microsoft\\\\Edge|BraveSoftware\\\\Brave-Browser)\\\\User Data(\\\\|$)", "Tu perfil del navegador: historial, contraseñas, extensiones y caché.", "Cuidado", "La caché se limpia desde Limpieza. El resto son tus datos: no lo borres a mano." },
        new[] { "\\\\Mozilla\\\\Firefox\\\\Profiles(\\\\|$)", "Tu perfil de Firefox: historial, contraseñas y extensiones.", "Cuidado", "La caché se limpia desde Limpieza. El resto son tus datos." },
        new[] { "\\\\steamapps\\\\shadercache(\\\\|$)", "Shaders de los juegos de Steam ya compilados.", "Sí", "Se vuelven a generar; los juegos tardan un poco más la primera vez." },
        new[] { "\\\\steamapps\\\\(common|downloading)(\\\\|$)", "Juegos instalados con Steam.", "Cuidado", "Desinstalalos desde Steam: a mano, Steam los sigue creyendo instalados." },
        new[] { "\\\\Epic Games(\\\\|$)", "Juegos instalados con Epic Games.", "Cuidado", "Desinstalalos desde Epic Games Launcher." },
        new[] { "\\\\node_modules(\\\\|$)", "Dependencias de un proyecto de JavaScript.", "Sí", "Se vuelven a bajar con «npm install» en la carpeta del proyecto." },
        new[] { "\\\\__pycache__(\\\\|$)", "Caché de Python.", "Sí", "Python la vuelve a crear sola." },
        new[] { "\\\\\\.git(\\\\|$)", "El historial de Git de un proyecto.", "No", "Ahí está todo el historial de cambios: sin esto el proyecto pierde su historia." },
        new[] { "\\\\(\\.venv|venv)(\\\\|$)", "Un entorno virtual de Python.", "Cuidado", "Se recrea con «python -m venv» y «pip install», si sabés qué paquetes llevaba." },
        new[] { "\\\\\\.cache\\\\huggingface(\\\\|$)", "Modelos y datos de Hugging Face que bajaron tus programas de IA.", "Cuidado", "Se vuelven a bajar solos cuando hacen falta, pero son pesados. Sugerencias te dice cuáles no usás." },
        new[] { "\\\\\\.ollama\\\\models(\\\\|$)", "Los modelos de Ollama.", "Cuidado", "Quitalos con «ollama rm»; Sugerencias te dice cuáles no usás." },
        new[] { "\\\\ComfyUI\\\\models(\\\\|$)", "Los modelos de ComfyUI: checkpoints, LoRAs, VAE y demás.", "Cuidado", "Sugerencias te dice cuáles no usa ningún workflow ni imagen tuya." },
        new[] { "\\\\ComfyUI\\\\output(\\\\|$)", "Las imágenes que generó ComfyUI, con su workflow adentro.", "Cuidado", "Son tus imágenes: revisalas antes de borrar." },
        new[] { "\\\\ComfyUI\\\\temp(\\\\|$)", "Vistas previas temporales de ComfyUI.", "Sí", "ComfyUI las vuelve a crear; las limpia la página Limpieza." },
        new[] { "\\\\\\.(gradle|m2)(\\\\|$)", "Caché de dependencias de Java (Gradle o Maven).", "Sí", "Se vuelve a bajar al compilar, si tenés internet." },
        new[] { "\\\\\\.nuget\\\\packages(\\\\|$)", "Paquetes de .NET bajados.", "Sí", "Se vuelven a bajar al compilar." },
        new[] { "\\\\\\.vscode\\\\extensions(\\\\|$)", "Las extensiones de Visual Studio Code.", "Cuidado", "Quitalas desde VS Code; si las borrás acá, VS Code las da por rotas." },
        new[] { "\\\\\\.(claude|codex)(\\\\|$)", "Tus conversaciones y ajustes de Claude Code o Codex.", "Cuidado", "Si los borrás, perdés el historial." },
        new[] { "\\\\\\.android(\\\\avd)?(\\\\|$)", "Teléfonos virtuales del emulador de Android.", "Cuidado", "Borralos desde Android Studio › Device Manager." },
        new[] { "\\\\Apple Computer\\\\MobileSync\\\\Backup(\\\\|$)|\\\\Apple\\\\MobileSync\\\\Backup(\\\\|$)", "Copias de seguridad de un iPhone o iPad.", "Cuidado", "Si el teléfono ya tiene copia en iCloud o es viejo, se pueden borrar desde iTunes o la app Dispositivos de Apple." },
        new[] { "\\\\Docker\\\\wsl(\\\\|$)|\\\\docker_data\\.vhdx$", "El disco virtual de Docker.", "Cuidado", "No lo borres a mano: compactalo desde la tarjeta de discos virtuales." },
        new[] { "\\\\ext4\\.vhdx$", "El disco virtual de una distribución de Linux (WSL).", "No", "Ahí está todo tu Linux. Compactalo desde la tarjeta de discos virtuales." },
        new[] { "\\\\OneDrive( - [^\\\\]+)?(\\\\|$)", "Archivos sincronizados con OneDrive.", "Cuidado", "Si lo borrás acá, se borra también en la nube. Para liberar espacio, elegí «Liberar espacio» con clic derecho en el Explorador.", "amplio" },
        new[] { "\\\\(Downloads|Descargas)(\\\\|$)", "Tus descargas.", "Cuidado", "Instaladores y comprimidos viejos suelen sobrar: Sugerencias te los muestra.", "amplio" } };
    private static readonly string[][] types = {
        new[] { ".iso", "Una imagen de disco (un DVD o un instalador entero).", "Sí", "Si ya instalaste lo que tenía, sobra." },
        new[] { ".img", "Una imagen de disco.", "Cuidado", "Si ya la usaste, sobra." },
        new[] { ".vhd", "Un disco virtual.", "Cuidado", "Puede ser de una máquina virtual que todavía usás." },
        new[] { ".vhdx", "Un disco virtual.", "Cuidado", "Puede ser de una máquina virtual que todavía usás." },
        new[] { ".msi", "Un instalador.", "Sí", "Si el programa ya está instalado, el instalador sobra." },
        new[] { ".zip", "Un archivo comprimido.", "Cuidado", "Si ya lo descomprimiste, Sugerencias te lo muestra como sobrante." },
        new[] { ".rar", "Un archivo comprimido.", "Cuidado", "Si ya lo descomprimiste, Sugerencias te lo muestra como sobrante." },
        new[] { ".7z", "Un archivo comprimido.", "Cuidado", "Si ya lo descomprimiste, Sugerencias te lo muestra como sobrante." },
        new[] { ".safetensors", "Un modelo de IA (pesos de una red neuronal).", "Cuidado", "Son pesados de volver a bajar: borralo solo si sabés que no lo usás." },
        new[] { ".ckpt", "Un modelo de IA en formato viejo.", "Cuidado", "Si tenés la versión .safetensors del mismo modelo, este sobra." },
        new[] { ".gguf", "Un modelo de lenguaje para correr en tu PC.", "Cuidado", "Borralo solo si no lo usás en LM Studio, Ollama u otro programa." },
        new[] { ".dmp", "Un volcado de memoria que dejó un programa o Windows al fallar.", "Sí", "Solo sirve para buscar la causa de un error." },
        new[] { ".log", "Un registro de lo que hizo un programa.", "Sí", "Si es viejo, sobra." },
        new[] { ".bak", "Una copia de respaldo.", "Cuidado", "Fijate de qué es antes de borrarla." },
        new[] { ".blend1", "Una copia automática de Blender.", "Sí", "Blender la crea al guardar; el archivo .blend es el que importa." } };
    private static readonly string[][] projects = { new[] { "node", "Node.js", "node_modules, .next, .nuxt, .parcel-cache, .turbo, .svelte-kit, .angular", "npm install (o pnpm/yarn install)" }, new[] { "rust", "Rust", "target", "cargo build" }, new[] { "maven", "Java (Maven)", "target", "mvn package" }, new[] { "gradle", "Java o Android (Gradle)", "build, .gradle", "gradle build" }, new[] { "dotnet", ".NET", "bin, obj", "dotnet build" }, new[] { "python", "Python", ".tox, .mypy_cache, .pytest_cache, .ruff_cache, build", "se vuelve a crear al usarlo" } };

    // Qué es, «Sí», «No» o «Cuidado», y el consejo. Nada: no la conoce.
    public static string[] Explain(string path)
    {
        path = path.TrimEnd('\\'); string[] place = Array.Find(places, one => Regex.IsMatch(path, one[0], RegexOptions.IgnoreCase)), known = place == null ? null : new[] { place[1], place[2], place[3] };
        // Lo que no se toca manda; después, en un archivo, su tipo dice más que la carpeta donde está.
        if (place != null && place[2] == "No") return known; bool file = File.Exists(path); if (file) { string end = Path.GetExtension(path).ToLowerInvariant(); string[] type = Array.Find(types, one => one[0] == end); if (type != null) return new[] { type[1], type[2], type[3] }; }
        if (place != null && place.Length < 5) return known;
        if (!file && Directory.Exists(path)) foreach (string hit in FileTools.FindProjects(path, 0, new string[0])) { string[] kind = Array.Find(projects, one => one[0] == hit.Split('|')[0]); if (kind != null) return new[] { "Un proyecto de programación (" + kind[1] + ").", "Cuidado", "Tu código no se borra. Lo que se regenera (" + kind[2] + ") se recupera con «" + kind[3] + "»." }; break; }
        return known;
    }
}
