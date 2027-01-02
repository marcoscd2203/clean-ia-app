using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Security;
using System.Text;
using System.Text.RegularExpressions;
using Microsoft.Win32;

// Lo que hacen las herramientas sin la ventana: partidas guardadas, juegos por disco, prueba de velocidad, modo trabajo, permisos, controladores viejos, borrado seguro, orden, tareas e informe mensual. Las mismas reglas que Utiles.ps1.

// ---------------------------------------------------------------- Copia de partidas guardadas

public sealed class SaveGame { public string Name = "", SteamId = ""; }
public sealed class SavePlace { public string Name = "", Path = ""; public long Bytes; public int Files; }
public sealed class SaveVersion { public string Name = "", Path = ""; public DateTime Date; public long Bytes; }
public sealed class SaveResult { public string Name = "", Path = "", Reason = ""; public bool Ok = true, New; public long Bytes; public bool Bad { get { return !Ok && Reason != SaveBook.Missing; } } }
public sealed class SaveRoots
{
    public string Documents = "", Saved = "", Local = "", Low = "", Roaming = "", Steam = "", Ubisoft = "";
    public static SaveRoots Own()
    {
        string steam = ""; try { steam = Convert.ToString(Registry.GetValue(@"HKEY_CURRENT_USER\Software\Valve\Steam", "SteamPath", "")).Replace('/', '\\'); } catch (Exception) { }
        string local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
        return new SaveRoots { Documents = Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments), Saved = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile) + @"\Saved Games", Local = local, Low = local + "Low", Roaming = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), Steam = steam, Ubisoft = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86) + @"\Ubisoft\Ubisoft Game Launcher\savegames" };
    }
}

public sealed class SavePlan
{
    public string Unit = "", Serial = "", Error = ""; public bool Auto = true; public DateTime? Last; public List<SavePlace> Places = new List<SavePlace>(); public List<string> No = new List<string>();
    private static string File_(string folder) { return Path.Combine(folder, "guardados.json"); }
    public static SavePlan Read(string folder)
    {
        Hashtable saved = Data.Read(File_(folder)); DateTime last = Read_.When(saved["Ultima"]); object auto = saved["Solo"];
        var made = new SavePlan { Unit = Read_.Text(saved["Unidad"]), Serial = Read_.Text(saved["Serie"]), Error = Read_.Text(saved["Error"]), Auto = !(auto is bool && !(bool)auto), No = Memory_.Texts(saved, "No") }; if (last > DateTime.MinValue) made.Last = last;
        foreach (Hashtable one in Read_.Tables(saved["Lugares"])) if (Read_.Text(one["Ruta"]).Length > 0) made.Places.Add(new SavePlace { Name = Read_.Text(one["Nombre"]), Path = Read_.Text(one["Ruta"]) }); return made;
    }
    public void Save(string folder)
    {
        Data.Update(File_(folder), old => new Hashtable { { "Unidad", Unit }, { "Serie", Serial }, { "Solo", Auto }, { "Lugares", Places.ConvertAll(one => (object)new Hashtable { { "Nombre", one.Name }, { "Ruta", one.Path } }).ToArray() }, { "No", No.ToArray<object>() }, { "Ultima", Last.HasValue ? Last.Value.ToString("o") : null }, { "Error", Error } });
    }
    public bool Ready { get { return Places.Count > 0 && (Serial.Length > 0 || Unit.Length > 0); } }
}

public static class SaveBook
{
    public const string Missing = "no la encuentro", NoDisk = "No encuentro el disco de la copia. Conectalo y probá de nuevo."; private const string place = "NitroSweep - Partidas", stamp = "yyyy-MM-dd HH.mm.ss"; private const long MB = 1L << 20, GB = 1L << 30;

    // «The Witcher® 3» y «the witcher 3» son el mismo juego.
    public static string Key(string name) { return Regex.Replace(Finder.Plain(name), @"[^\p{L}\p{N}]", ""); }

    // Los juegos instalados, con su número de Steam si lo tienen. También los quitados de la lista: sus partidas se siguen copiando.
    public static List<SaveGame> GamesOf(string folder, IEnumerable<AppInfo> apps)
    {
        var made = new List<SaveGame>(); foreach (AppInfo one in apps) if (!string.IsNullOrEmpty(one.SteamId)) made.Add(new SaveGame { Name = one.Name, SteamId = one.SteamId });
        int known = made.Count; foreach (GameRow one in Games.List(folder, apps, true)) if (!made.Take(known).Any(x => Programs.Same(x.Name, one.Name))) made.Add(new SaveGame { Name = one.Name }); return made;
    }

    // Dónde guardan los juegos. Primero los lugares que solo usan para eso; después, carpetas que se llaman igual que un juego que tenés.
    // Una carpeta que contiene a otra ya encontrada no se suma: sería copiar todo lo demás del programa.
    public static List<SavePlace> Find(IEnumerable<SaveGame> games, SaveRoots roots)
    {
        var found = new List<SavePlace>(); var titles = new Dictionary<string, string>(); var steam = new Dictionary<string, string>();
        foreach (SaveGame one in games) { if (string.IsNullOrEmpty(one.Name)) continue; string key = Key(one.Name); if (key.Length >= 4) titles[key] = one.Name; if (!string.IsNullOrEmpty(one.SteamId)) steam[one.SteamId] = one.Name; }
        Action<string, string> add = (name, path) =>
        {
            path = path.TrimEnd('\\'); if (!Directory.Exists(path) || Mover.IsLink(path)) return;
            if (found.Exists(one => Programs.Same(one.Path, path) || one.Path.StartsWith(path + "\\", StringComparison.OrdinalIgnoreCase) || path.StartsWith(one.Path + "\\", StringComparison.OrdinalIgnoreCase))) return;
            FileTools.SizeInfo size = FileTools.Measure(path, 0); if (size.Files == 0) return; string title; if (titles.TryGetValue(Key(name), out title)) name = title; found.Add(new SavePlace { Name = name, Path = path, Bytes = size.Bytes, Files = size.Files });
        };
        foreach (string one in Kids(roots.Local)) if (Directory.Exists(one + @"\Saved\SaveGames")) add(Path.GetFileName(one), one + @"\Saved\SaveGames");
        foreach (string one in Kids(roots.Documents + @"\My Games").Concat(Kids(roots.Saved))) add(Path.GetFileName(one), one);
        add("Minecraft", roots.Roaming + @"\.minecraft\saves"); add("Rockstar Games", roots.Documents + @"\Rockstar Games"); add("Larian Studios", roots.Local + @"\Larian Studios"); add("Ubisoft Connect", roots.Ubisoft);
        if (roots.Steam.Length > 0) foreach (string user in Kids(roots.Steam + @"\userdata")) foreach (var one in steam) add(one.Value, user + "\\" + one.Key + @"\remote");
        foreach (string root in new[] { roots.Documents, roots.Local, roots.Low, roots.Roaming })
            foreach (string one in Kids(root))
            {
                string leaf = Path.GetFileName(one); if (titles.ContainsKey(Key(leaf))) { add(leaf, one); continue; }
                // «Empresa\Juego», como lo arma Unity.
                if (root != roots.Documents && !Array.Exists(new[] { "Microsoft", "Packages", "Temp" }, x => Programs.Same(x, leaf))) foreach (string child in Kids(one)) if (titles.ContainsKey(Key(Path.GetFileName(child)))) add(Path.GetFileName(child), child);
            }
        // Dos lugares del mismo juego van a carpetas distintas.
        var seen = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase); foreach (SavePlace one in found) { int times; seen.TryGetValue(one.Name, out times); seen[one.Name] = ++times; if (times > 1) one.Name += " (" + times + ")"; } return found;
    }
    private static string[] Kids(string path) { return string.IsNullOrEmpty(path) ? new string[0] : Cleaner.Folders(path); }

    // Los nombres ya elegidos no cambian: de ellos depende la carpeta de la copia. Los juegos nuevos se suman solos, salvo los que desmarcaste
    // y los muy pesados: esos se eligen a mano.
    public static List<SavePlace> Join(SavePlan plan, IEnumerable<SavePlace> places)
    {
        var list = new List<SavePlace>(plan.Places); List<string> names = list.ConvertAll(one => Clean(one.Name));
        foreach (SavePlace one in places)
        {
            if (plan.Places.Exists(x => Programs.Same(x.Path, one.Path)) || plan.No.Exists(x => Programs.Same(x, one.Path)) || one.Bytes > 2 * GB) continue;
            string name = one.Name; for (int n = 2; names.Exists(x => Programs.Same(x, Clean(name))); n++) name = one.Name + " (" + n + ")"; names.Add(Clean(name)); list.Add(new SavePlace { Name = name, Path = one.Path });
        }
        return list;
    }
    private static string Clean(string name) { string made = Regex.Replace(Regex.Replace(name, "[\\\\/:*?\"<>|\\x00-\\x1f]", " "), @"\s+", " ").Trim().TrimEnd('.'); return made.Length > 0 ? made : "Juego"; }
    public static string FolderOf(string name, string root) { return Path.Combine(root, place, Environment.MachineName, Clean(name)); }

    // Las copias de un juego, de la más nueva a la más vieja.
    public static List<SaveVersion> Versions(string path)
    {
        var made = new List<SaveVersion>(); foreach (string one in Kids(path)) { DateTime when; if (DateTime.TryParseExact(Path.GetFileName(one), stamp, CultureInfo.InvariantCulture, DateTimeStyles.None, out when)) made.Add(new SaveVersion { Path = one, Date = when }); }
        return made.OrderByDescending(one => one.Date).ToList();
    }
    // Todas las copias que hay en el disco, con su tamaño. Nada: el disco no está.
    public static List<SaveVersion> All(string folder)
    {
        SavePlan plan = SavePlan.Read(folder); CopyDrive drive = CopyDrive.Find(plan.Serial, plan.Unit, CopyDrive.All()); if (drive == null) return null; var made = new List<SaveVersion>();
        foreach (SavePlace one in plan.Places) foreach (SaveVersion x in Versions(FolderOf(one.Name, drive.Unit))) { x.Name = one.Name; x.Bytes = FileTools.Measure(x.Path, 0).Bytes; made.Add(x); } return made.OrderBy(one => one.Name, StringComparer.CurrentCultureIgnoreCase).ThenByDescending(one => one.Date).ToList();
    }

    // Una versión nueva solo si algo cambió. Quedan las últimas cinco: si una partida se arruina, la anterior sigue ahí. protect no se saca nunca.
    public static SaveResult Copy(SavePlace from, CopyDrive drive, DateTime now, string protect)
    {
        var made = new SaveResult { Name = from.Name, Path = from.Path }; Func<string, SaveResult> no = why => { made.Ok = false; made.Reason = why; return made; }; if (!Directory.Exists(from.Path)) return no(Missing);
        string home = FolderOf(from.Name, drive.Unit); List<SaveVersion> all = Versions(home); CopyState state = CopyState.Compare(from.Path, all.Count > 0 ? all[0].Path : home + @"\-"); if (state.Pending == 0 && state.Unread == 0) return made;
        if (state.Bytes + 500 * MB > drive.Free) return no("no hay lugar en " + drive.Unit);
        // Lo que quedó a medias si se cortó la luz.
        foreach (string one in Kids(home)) if (one.EndsWith(".copiando", StringComparison.OrdinalIgnoreCase)) FileTools.DeleteTree(one);
        string target; do { target = Path.Combine(home, now.ToString(stamp, CultureInfo.InvariantCulture)); now = now.AddSeconds(1); } while (Directory.Exists(target));
        string part = target + ".copiando"; Directory.CreateDirectory(part); FolderCopy.Tree(from.Path, part); CopyState after = CopyState.Compare(from.Path, part); if (after.Pending > 0 || after.Unread > 0) { FileTools.DeleteTree(part); return no("algún archivo está en uso"); }
        Directory.Move(part, target); drive.Free -= state.Bytes; made.New = true; made.Bytes = state.Bytes;
        foreach (SaveVersion old in Versions(home).Skip(state.Bytes > 500 * MB ? 2 : 5)) if (!Programs.Same(old.Path, protect)) FileTools.DeleteTree(old.Path); return made;
    }

    // games: si vienen, busca de nuevo y suma los juegos que aparecieron. drive: para las pruebas.
    public static List<SaveResult> Run(string folder, IEnumerable<SaveGame> games, Action<string> says, CopyDrive drive = null)
    {
        SavePlan plan = SavePlan.Read(folder); if (drive == null) drive = CopyDrive.Find(plan.Serial, plan.Unit, CopyDrive.All()); if (drive == null) throw new InvalidOperationException(NoDisk); if (games != null) plan.Places = Join(plan, Find(games, SaveRoots.Own()));
        var made = new List<SaveResult>(); foreach (SavePlace one in plan.Places) { if (says != null) says("Copiando las partidas de " + one.Name + "…"); made.Add(Copy(one, drive, DateTime.Now, "")); }
        // Un juego desinstalado con sus guardados no es un error: su copia sigue.
        SaveResult bad = made.Find(one => one.Bad); plan.Unit = drive.Unit; plan.Serial = drive.Serial; plan.Error = bad == null ? "" : bad.Name + ": " + bad.Reason; if (bad == null) plan.Last = DateTime.Now; plan.Save(folder);
        int fresh = made.Count(one => one.New); if (fresh > 0) Records.Log(folder, "Copia de partidas", fresh + (fresh == 1 ? " juego" : " juegos"), 0, "-> " + drive.Unit); return made;
    }

    // Antes de volver atrás copia lo que hay ahora: así también se puede volver de la vuelta. Devuelve cuántos archivos volvieron.
    public static int Restore(string folder, string name, string version, Action<string> says, CopyDrive drive = null)
    {
        SavePlan plan = SavePlan.Read(folder); if (drive == null) drive = CopyDrive.Find(plan.Serial, plan.Unit, CopyDrive.All()); SavePlace to = plan.Places.Find(one => Programs.Same(one.Name, name)); if (drive == null || to == null) throw new InvalidOperationException(NoDisk);
        if (!Versions(FolderOf(name, drive.Unit)).Exists(one => Programs.Same(one.Path, version))) throw new InvalidOperationException("Esa copia ya no está.");
        if (Directory.Exists(to.Path)) { SaveResult now = Copy(to, drive, DateTime.Now, version); if (!now.Ok) throw new InvalidOperationException("No pude guardar antes las partidas de ahora (" + now.Reason + "). Cerrá el juego y probá de nuevo; no cambié nada."); }
        if (says != null) says("Volviendo a las partidas de " + name + "…"); Directory.CreateDirectory(to.Path); FolderCopy.Tree(version, to.Path); CopyState state = CopyState.Compare(version, to.Path);
        if (state.Pending > 0 || state.Unread > 0) throw new InvalidOperationException((state.Pending == 1 ? "Quedó 1 archivo" : "Quedaron " + state.Pending + " archivos") + " sin restaurar: el juego puede estar abierto. Cerralo y probá de nuevo."); Records.Log(folder, "Partidas restauradas", to.Path, 0, "<- " + version); return state.Files;
    }
}

// ---------------------------------------------------------------- Mover juegos entre discos

public sealed class GameDrive
{
    public string Name = "", Path = "", Unit = "", Kind = ""; public long Bytes; public bool Advised;
    // Los juegos con su tamaño y el disco donde están. Los de Xbox los maneja Windows y no se mueven así.
    public static List<GameDrive> Read(IEnumerable<GameRow> games, List<DriveState> drives, Func<string, bool> can, Action<string> says)
    {
        bool fast = drives.Exists(one => one.Kind == "SSD"); var made = new List<GameDrive>();
        foreach (GameRow game in games)
        {
            string path = game.Path; if (string.IsNullOrEmpty(path)) continue; if (File.Exists(path)) path = Games.FolderOf(path); path = path.TrimEnd('\\');
            if (made.Exists(one => Programs.Same(one.Path, path)) || Programs.Like(path, @"\\(XboxGames|WindowsApps)(\\|$)") || !can(path)) continue; if (says != null) says("Midiendo " + game.Name + "…");
            string root = System.IO.Path.GetPathRoot(path); DriveState here = drives.Find(one => Programs.Same(one.Letter + @":\", root)); made.Add(new GameDrive { Name = game.Name, Path = path, Bytes = FileTools.Measure(path, 0).Bytes, Unit = root.TrimEnd('\\'), Kind = here == null ? "Disco" : here.Kind, Advised = here != null && here.Kind == "Disco rígido" && fast });
        }
        return made.OrderByDescending(one => one.Advised).ThenByDescending(one => one.Bytes).ToList();
    }
}

// ---------------------------------------------------------------- Prueba de velocidad

public sealed class SpeedRow { public string Id = "", Name = "", Verdict = ""; public double Now, Before; public int? Change; }
public sealed class SpeedReport { public DateTime Date; public DateTime? Before; public bool Changed, Battery; public int Count; public List<SpeedRow> Rows = new List<SpeedRow>(); }
public static class SpeedBook
{
    private static readonly string[] ids = { "Nucleo", "Todos", "Memoria", "Lectura", "Escritura", "Sueltas" }, names = { "Procesador, un núcleo", "Procesador, todos los núcleos", "Memoria", "Disco, lectura", "Disco, escritura", "Disco, archivos chicos" }; private static readonly int[] margins = { 5, 5, 8, 15, 15, 15 };
    private static string File_(string folder) { return Path.Combine(folder, "velocidad.json"); }
    public static List<Hashtable> Tests(string folder) { return Read_.Tables(Data.Read(File_(folder))["Pruebas"]).OrderBy(one => Read_.When(one["Fecha"])).ToList(); }

    public static Hashtable Measure(string folder, Action<string> says, int milliseconds = 6000, int megabytes = 1024)
    {
        Action<string> say = says ?? (text => { }); say("Midiendo el procesador, un núcleo…"); double one = SpeedTest.Cpu(1, milliseconds); say("Midiendo el procesador, todos los núcleos…"); double all = SpeedTest.Cpu(Environment.ProcessorCount, milliseconds);
        say("Midiendo la memoria…"); double memory = SpeedTest.Memory(milliseconds / 2); say("Midiendo el disco…"); SpeedTest.DiskResult disk = null; Directory.CreateDirectory(folder);
        if (new DriveInfo(Path.GetPathRoot(folder)).AvailableFreeSpace > megabytes * 1048576L + 1073741824) disk = SpeedTest.Disk(Path.Combine(folder, "velocidad-" + Guid.NewGuid().ToString("N") + ".tmp"), megabytes, milliseconds);
        var test = new Hashtable { { "Fecha", DateTime.Now.ToString("o") }, { "Nucleo", Math.Round(one, 1) }, { "Todos", Math.Round(all, 1) }, { "Memoria", Math.Round(memory, 1) }, { "Bateria", GameMode.OnBattery() }, { "Lectura", disk == null ? 0 : Convert.ToInt32(disk.Read) }, { "Escritura", disk == null ? 0 : Convert.ToInt32(disk.Write) }, { "Sueltas", disk == null ? 0 : Convert.ToInt32(disk.Random) } };
        List<Hashtable> kept = Tests(folder); kept.Add(test); Data.Update(File_(folder), old => new Hashtable { { "Pruebas", Read_.Last(kept, 30).ToArray<object>() } }); return test;
    }

    public static string Say(string part, double value)
    {
        if (value == 0) return "—"; if (part == "Memoria") return value.ToString("0.0") + " GB/s"; if (part == "Lectura" || part == "Escritura") return value.ToString("N0") + " MB/s"; return value.ToString("N0") + " " + Idioma.T(part == "Sueltas" ? "por segundo" : "puntos");
    }

    // La última contra una de antes: la más nueva de las que hiciste antes de cambiar algo con la app; si no hay, la primera.
    // Las diferencias chicas son normales de una vez a otra y no se cuentan como mejora.
    public static SpeedReport Report(string folder) { return Report(Tests(folder), BootBook.Changes(folder)); }
    public static SpeedReport Report(List<Hashtable> tests, List<DatedChange> changes)
    {
        if (tests.Count == 0) return null; Hashtable last = tests[tests.Count - 1], before = null; DateTime when = Read_.When(last["Fecha"]); List<DateTime> dates = changes.ConvertAll(one => one.Date).FindAll(one => one < when); bool changed = false;
        if (dates.Count > 0) { DateTime newest = dates.Max(); before = tests.FindLast(one => Read_.When(one["Fecha"]) < newest); changed = before != null; } if (before == null && tests.Count > 1) before = tests[0];
        var made = new SpeedReport { Date = when, Changed = changed, Battery = Read_.Yes(last["Bateria"]) || (before != null && Read_.Yes(before["Bateria"])), Count = tests.Count }; if (before != null) made.Before = Read_.When(before["Fecha"]);
        for (int i = 0; i < ids.Length; i++)
        {
            var row = new SpeedRow { Id = ids[i], Name = names[i], Now = Read_.Number(last[ids[i]]), Before = before == null ? 0 : Read_.Number(before[ids[i]]) }; if (row.Now != 0 && row.Before != 0) { int change = Convert.ToInt32(100 * (row.Now - row.Before) / row.Before); row.Change = change; row.Verdict = change >= margins[i] ? "Mejor" : change <= -margins[i] ? "Peor" : "Igual"; } made.Rows.Add(row);
        }
        return made;
    }
}

// ---------------------------------------------------------------- Modo trabajo

public sealed class WorkChoice { public string Process = "", Name = "", Path = ""; public long Bytes; }
public sealed class WorkState { public List<string> Names = new List<string>(); public DateTime Since; public DateTime? Until; public int Quieted; public bool Silent, Plan; }
public sealed class WorkMode
{
    private const string Balanced = "381b4222-f694-41f0-9685-ff5bb260df2e", Saver = "a1841308-3541-4fab-bc81-f71556f20b4a", High = "8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c", none = "sin valor";
    // Empezar, dar una vuelta y terminar van de a uno: si no, una vuelta volvería a frenar lo que se está soltando.
    private static readonly object gate = new object(); private readonly string folder, file; public string ToastKey = @"Software\Microsoft\Windows\CurrentVersion\PushNotifications";
    public Func<string> Get = () => WindowsValue.Get(new TweakValue { Kind = "Plan" }, "").Data; public Action<string> Set = plan => WindowsValue.Set(new TweakValue { Kind = "Plan", Data = plan }, ""); public Func<string, string, string, bool> CanQuiet = Programs.CanQuiet; public Func<bool> Battery = GameMode.OnBattery, HasHigh = () => PcProfile.Read().Plans.ContainsKey(High);
    public WorkMode(string folder) { this.folder = folder; file = Path.Combine(folder, "trabajo.json"); }
    private Hashtable Saved() { Hashtable all = Data.Read(file); return all.Count == 0 ? null : all; }
    private void Save(Hashtable state) { Data.Update(file, old => state); }

    // Los programas con ventana, para elegir con cuáles vas a trabajar.
    public static List<WorkChoice> Choices()
    {
        var found = new Dictionary<string, WorkChoice>(StringComparer.OrdinalIgnoreCase); int me = Process.GetCurrentProcess().Id;
        foreach (Process one in Process.GetProcesses())
            using (one) try
            {
                if (one.Id == me || one.MainWindowHandle == IntPtr.Zero) continue; string path = GameBooster.PathOf(one.Id) ?? ""; if (!Programs.Like(path, @"^[A-Za-z]:\\") || Programs.OfWindows(path) || Programs.Like(one.ProcessName, Programs.Helpers)) continue; WorkChoice made;
                if (!found.TryGetValue(path, out made)) found[path] = made = new WorkChoice { Process = one.ProcessName, Name = Programs.Title(path, one.ProcessName), Path = path }; made.Bytes += one.PrivateMemorySize64;
            } catch (Exception) { }
        return found.Values.OrderByDescending(one => one.Bytes).ToList();
    }

    private object Toast() { using (RegistryKey key = Registry.CurrentUser.OpenSubKey(ToastKey)) return key == null ? null : key.GetValue("ToastEnabled"); }
    private void Toast(object value) { using (RegistryKey key = Registry.CurrentUser.CreateSubKey(ToastKey)) if (value == null) key.DeleteValue("ToastEnabled", false); else key.SetValue("ToastEnabled", value, RegistryValueKind.DWord); }

    // Frena todo menos lo elegido y lo que está en su misma carpeta (sus ayudantes). Como en el modo juego, no cierra nada.
    public WorkState Start(List<string> paths, double hours, bool silence)
    {
        lock (gate)
        {
            if (Saved() != null) Stop(); new Profiles(folder).Stop(); string active = Get(); DateTime now = DateTime.Now; var ci = StringComparer.OrdinalIgnoreCase;
            var state = new Hashtable(StringComparer.CurrentCultureIgnoreCase) { { "Desde", now.ToString("o") }, { "Hasta", hours > 0 ? now.AddHours(hours).ToString("o") : "" }, { "Dejar", paths.Select(one => Path.GetDirectoryName(one).TrimEnd('\\') + "\\").Distinct(ci).ToArray<object>() }, { "Nombres", paths.Select(one => Programs.Title(one, Path.GetFileNameWithoutExtension(one))).Distinct(ci).ToArray<object>() }, { "Plan", active }, { "PlanPuesto", "" }, { "Avisos", "" }, { "Procesos", new object[0] } };
            if ((Programs.Same(active, Balanced) || Programs.Same(active, Saver)) && HasHigh() && !Battery()) state["PlanPuesto"] = High; if (silence) { object old = Toast(); if (!(old is int && (int)old == 0)) state["Avisos"] = old == null ? none : Convert.ToString(old, CultureInfo.InvariantCulture); }
            // Se anota antes de cambiar: si la app se corta, al abrirla de nuevo lo deja como estaba.
            Save(state); if (Read_.Text(state["PlanPuesto"]).Length > 0) try { Set(High); } catch (Exception) { state["PlanPuesto"] = ""; } if (Read_.Text(state["Avisos"]).Length > 0) Toast(0); Save(state); return Sweep();
        }
    }

    // Cada tanto, por los programas que se abren después.
    public WorkState Sweep()
    {
        lock (gate)
        {
            Hashtable state = Saved(); if (state == null) return null; List<Hashtable> list = Read_.Tables(state["Procesos"]); var done = new HashSet<string>(list.ConvertAll(one => Read_.Int(one["Id"]) + "|" + Convert.ToString(one["Inicio"], CultureInfo.InvariantCulture))); List<string> keep = Memory_.Texts(state, "Dejar"); int me, session; using (Process own = Process.GetCurrentProcess()) { me = own.Id; session = own.SessionId; }
            foreach (Process one in Process.GetProcesses())
                using (one) try
                {
                    if (one.SessionId != session || one.Id == me) continue; string path = GameBooster.PathOf(one.Id) ?? ""; if (!CanQuiet(one.ProcessName, path, @"?:\") || keep.Exists(x => path.StartsWith(x, StringComparison.OrdinalIgnoreCase))) continue;
                    string born = GameBooster.BornAt(one.Id).ToString(CultureInfo.InvariantCulture); if (done.Contains(one.Id + "|" + born)) continue; uint before = GameBooster.Quiet(one.Id); if (before != 0) list.Add(new Hashtable { { "Id", one.Id }, { "Inicio", born }, { "Prioridad", before.ToString(CultureInfo.InvariantCulture) } });
                } catch (Exception) { }
            state["Procesos"] = list.ToArray<object>(); Save(state); return Of(state);
        }
    }
    private static WorkState Of(Hashtable state)
    {
        DateTime until = Read_.When(state["Hasta"]); var made = new WorkState { Names = Memory_.Texts(state, "Nombres"), Since = Read_.When(state["Desde"]), Quieted = Read_.Tables(state["Procesos"]).Count, Silent = Read_.Text(state["Avisos"]).Length > 0, Plan = Read_.Text(state["PlanPuesto"]).Length > 0 }; if (until > DateTime.MinValue) made.Until = until; return made;
    }

    // Falso: no había nada que deshacer.
    public bool Stop()
    {
        lock (gate)
        {
            Hashtable state = Saved(); if (state == null) return false;
            foreach (Hashtable one in Read_.Tables(state["Procesos"])) try { int id = Read_.Int(one["Id"]); if (GameBooster.BornAt(id).ToString(CultureInfo.InvariantCulture) == Convert.ToString(one["Inicio"], CultureInfo.InvariantCulture)) GameBooster.Restore(id, Convert.ToUInt32(one["Prioridad"], CultureInfo.InvariantCulture)); } catch (Exception) { }
            GameBooster.HealAll(); string put = Read_.Text(state["PlanPuesto"]), told = Read_.Text(state["Avisos"]); if (put.Length > 0) try { if (Programs.Same(Get(), put)) Set(Read_.Text(state["Plan"])); } catch (Exception) { }
            // Si los volviste a prender vos, no se tocan.
            if (told.Length > 0) { object now = Toast(); if (now is int && (int)now == 0) Toast(told == none ? null : (object)int.Parse(told, CultureInfo.InvariantCulture)); } File.Delete(file); return true;
        }
    }
}

// ---------------------------------------------------------------- Permisos de cámara, micrófono y ubicación

public sealed class ConsentUse { public string Kind = "", Id = "", Name = "", Path = ""; public bool Desktop, Allowed, Now; public DateTime? Last; }
public static class Consent
{
    public static string Place = @"Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore"; public static readonly string[] Kinds = { "webcam", "microphone", "location" }, Names = { "Cámara", "Micrófono", "Ubicación" }; private const string Loose = "NonPackaged";
    public static string NameOf(string kind) { return Names[Array.IndexOf(Kinds, kind)]; }

    // Windows anota cuándo empezó y terminó cada uso. A los programas de escritorio no les puede quitar el permiso de a uno: van todos juntos.
    // apps: las de la Tienda, para mostrar su nombre.
    public static List<ConsentUse> Read(IEnumerable<AppInfo> apps)
    {
        var names = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase); foreach (AppInfo one in apps) if (!string.IsNullOrEmpty(one.Package)) names[one.Package] = one.Name; var made = new List<ConsentUse>();
        foreach (string kind in Kinds)
            using (RegistryKey root = Registry.CurrentUser.OpenSubKey(Place + "\\" + kind))
            {
                if (root == null) continue;
                foreach (string id in root.GetSubKeyNames())
                    using (RegistryKey key = root.OpenSubKey(id))
                    {
                        if (key == null) continue; bool allowed = !Programs.Same(Convert.ToString(key.GetValue("Value")), "Deny"); if (!Programs.Same(id, Loose)) { string name; if (!names.TryGetValue(id, out name)) name = Regex.Replace(Regex.Replace(id, "_[^_]+$", "").Split('.').Last(), "(?<=[a-z])(?=[A-Z])", " "); made.Add(Use(key, new ConsentUse { Kind = kind, Id = id, Name = name, Allowed = allowed })); continue; }
                        foreach (string child in key.GetSubKeyNames()) using (RegistryKey program = key.OpenSubKey(child)) if (program != null) { string path = child.Replace('#', '\\'); made.Add(Use(program, new ConsentUse { Kind = kind, Id = Loose, Name = Programs.Title(path, Leaf(path)), Path = path, Desktop = true, Allowed = allowed })); }
                    }
            }
        return made;
    }
    private static string Leaf(string path) { try { return Path.GetFileNameWithoutExtension(path); } catch (ArgumentException) { return path; } }
    private static ConsentUse Use(RegistryKey key, ConsentUse one)
    {
        long start = Convert.ToInt64(key.GetValue("LastUsedTimeStart", 0L)), stop = Convert.ToInt64(key.GetValue("LastUsedTimeStop", 0L)); if (start > 0) one.Last = DateTime.FromFileTimeUtc(Math.Max(start, stop)).ToLocalTime(); one.Now = start > 0 && stop == 0; return one;
    }
    // Solo cambia permisos que Windows ya tiene anotados, y es lo mismo que hace su propia pantalla de Privacidad.
    public static void Set(string kind, string id, bool allow)
    {
        if (Array.IndexOf(Kinds, kind) < 0 || string.IsNullOrEmpty(id) || id.IndexOfAny(new[] { '\\', '/' }) >= 0) throw new InvalidOperationException("No conozco ese permiso.");
        using (RegistryKey key = Registry.CurrentUser.OpenSubKey(Place + "\\" + kind + "\\" + id, true)) { if (key == null) throw new InvalidOperationException("Ese programa ya no está en la lista de Windows."); key.SetValue("Value", allow ? "Allow" : "Deny"); }
    }
}

// ---------------------------------------------------------------- Controladores viejos

public static class OldDrivers
{
    // De más de cuatro años, solo de las piezas donde uno nuevo suele cambiar algo. Los de Microsoft llevan fechas viejas a propósito.
    public static List<BadDevice> Read()
    {
        string maker = ""; foreach (Hashtable one in Read_.Ask("SELECT Manufacturer FROM Win32_ComputerSystem", "Manufacturer")) maker = Read_.Text(one["Manufacturer"]);
        return From(WinQuery.Ask(@"root\cimv2", "SELECT DeviceName, DeviceID, DeviceClass, DriverDate, DriverVersion, DriverProviderName FROM Win32_PnPSignedDriver", "DeviceName", "DeviceID", "DeviceClass", "DriverDate", "DriverVersion", "DriverProviderName"), maker, DateTime.Now);
    }
    // La fecha llega como la escribe Windows: 20190110000000.******+***.
    public static List<BadDevice> From(List<Hashtable> drivers, string maker, DateTime now)
    {
        var parts = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase) { { "NET", "Red" }, { "MEDIA", "Sonido" }, { "BLUETOOTH", "Bluetooth" }, { "DISPLAY", "Video" }, { "CAMERA", "Cámara" } }; var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase); var made = new List<KeyValuePair<int, BadDevice>>();
        foreach (Hashtable one in drivers)
        {
            string part, name = Read_.Text(one["DeviceName"]), id = Read_.Text(one["DeviceID"]), date = Read_.Text(one["DriverDate"]); DateTime when; if (!parts.TryGetValue(Read_.Text(one["DeviceClass"]), out part) || date.Length < 8 || !DateTime.TryParseExact(date.Substring(0, 8), "yyyyMMdd", CultureInfo.InvariantCulture, DateTimeStyles.None, out when)) continue;
            double years = (now - when).TotalDays / 365.25; if (Programs.Like(Read_.Text(one["DriverProviderName"]), "Microsoft") || Programs.Like(id, @"^(ROOT|SWD)\\") || years < 4 || years > 25 || !seen.Add(name)) continue; string[] page = BadDevice.PageOf(id, maker);
            made.Add(new KeyValuePair<int, BadDevice>((int)years, new BadDevice { Name = name, Id = id, Maker = page[0], Page = page[1], Reason = Idioma.T(part) + ": su controlador es del " + when.Year + ", versión " + Read_.Text(one["DriverVersion"]) + ". Si anda bien, no hace falta cambiarlo." }));
        }
        return made.OrderByDescending(one => one.Key).Select(one => one.Value).ToList();
    }
}

// ---------------------------------------------------------------- Borrado seguro

public sealed class EraseFile { public string Path = "", Reason = ""; public long Bytes; }
public sealed class EraseResult { public int Done; public long Bytes; public List<EraseFile> Failed = new List<EraseFile>(); }
public sealed class Eraser
{
    private readonly string folder; private readonly Mover mover; private readonly Cleaner on;
    public Eraser(string folder) { this.folder = folder; mover = new Mover(folder); on = new Cleaner(folder); }

    // Por qué no se puede borrar esto; vacío si se puede. Las carpetas propias de Windows y las tuyas enteras quedan afuera.
    public string Block(string path)
    {
        if (File.Exists(path)) return !FileTools.SafePath(path, on.drives, on.windows) || Path.GetFullPath(path).StartsWith(folder.TrimEnd('\\') + "\\", StringComparison.OrdinalIgnoreCase) ? "es de Windows o está detrás de un enlace" : ""; if (!Directory.Exists(path)) return "ya no está";
        if (!mover.Can(path)) return "es una carpeta de Windows o una de las tuyas entera: elegí una de adentro"; string full = Path.GetFullPath(path).TrimEnd('\\') + "\\";
        foreach (string root in new[] { Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86), Environment.GetEnvironmentVariable("ProgramW6432"), Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData) }) if (!string.IsNullOrEmpty(root) && full.StartsWith(root.TrimEnd('\\') + "\\", StringComparison.OrdinalIgnoreCase)) return "es de un programa: desinstalalo desde Aplicaciones"; return "";
    }
    // La carpeta y las de adentro, sin entrar en enlaces: del otro lado hay cosas que nadie pidió borrar.
    private static List<string> Folders(string path)
    {
        var made = new List<string>(); var left = new Stack<string>(); left.Push(path); while (left.Count > 0) { string one = left.Pop(); made.Add(one); foreach (string child in Cleaner.Folders(one)) if (!Mover.IsLink(child)) left.Push(child); } return made;
    }
    public static List<EraseFile> Files(IEnumerable<string> paths)
    {
        var made = new List<EraseFile>(); Action<string> add = path => { long size = 0; try { size = new FileInfo(path).Length; } catch (Exception) { } made.Add(new EraseFile { Path = path, Bytes = size }); };
        foreach (string path in paths) if (File.Exists(path)) add(path); else foreach (string one in Folders(path)) try { foreach (string file in Directory.GetFiles(one)) add(file); } catch (Exception) { } return made;
    }
    public EraseResult Run(IEnumerable<string> paths, Action<string> says)
    {
        var made = new EraseResult(); var allowed = new List<string>(); foreach (string one in paths) { string why = Block(one); if (why.Length > 0) made.Failed.Add(new EraseFile { Path = one, Reason = why }); else allowed.Add(one); }
        foreach (EraseFile one in Files(allowed)) { if (says != null) says("Borrando " + Path.GetFileName(one.Path) + "…"); one.Reason = SecureErase.Erase(one.Path); if (one.Reason.Length > 0) made.Failed.Add(one); else { made.Done++; made.Bytes += one.Bytes; } }
        // Las carpetas se quitan solo si quedaron vacías: lo que no se pudo borrar sigue en su lugar.
        foreach (string path in allowed) if (Directory.Exists(path)) foreach (string one in Folders(path).OrderByDescending(x => x.Length)) try { Directory.Delete(one, false); } catch (Exception) { }
        // En el registro no queda qué era: solo cuántos.
        if (made.Done > 0) Records.Log(folder, "Borrado seguro", Cleaner.Count(made.Done), made.Bytes, ""); return made;
    }
    // En un SSD (o si no se sabe qué disco es) escribir encima no asegura que se pise el mismo lugar.
    public static bool Sure(IEnumerable<string> paths, List<DriveState> drives) { return paths.All(one => drives.Exists(x => Programs.Same(x.Letter, one.Substring(0, 1)) && x.Kind == "Disco rígido")); }
}

// ---------------------------------------------------------------- Ordenar una carpeta

public sealed class TidyMove { public string Name = "", From = "", Place = "", To = ""; public long Bytes; public DateTime Date; }
public sealed class TidyRecord { public string Id = "", Folder = ""; public DateTime Date; public int Count; }
public sealed class TidyResult { public int Done, Gone, Failed; }
public sealed class Tidier
{
    private static readonly string[,] kinds = { { "Imágenes", "jpg|jpeg|png|gif|webp|bmp|heic|avif|tif|tiff|svg|psd|raw|cr2|nef|arw|dng" }, { "Videos", "mp4|mov|mkv|avi|webm|m4v|wmv|mpg|mpeg|3gp|mts" }, { "Música", "mp3|wav|flac|ogg|m4a|aac|wma|opus|mid" },
        { "Documentos", "pdf|doc|docx|odt|rtf|txt|md|xls|xlsx|ods|csv|ppt|pptx|odp|epub|mobi" }, { "Instaladores", "exe|msi|msix|msixbundle|appx|appxbundle|iso|img" }, { "Comprimidos", "zip|rar|7z|tar|gz|bz2|xz" } };
    private readonly string file; private readonly Cleaner on; public Tidier(string folder) { file = Path.Combine(folder, "orden.json"); on = new Cleaner(folder); }
    public static string KindOf(string name) { string end = Path.GetExtension(name).TrimStart('.').ToLowerInvariant(); if (end.Length > 0) for (int i = 0; i < kinds.GetLength(0); i++) if (Array.IndexOf(kinds[i, 1].Split('|'), end) >= 0) return kinds[i, 0]; return "Otros"; }

    // Qué iría adónde, sin mover nada. Quedan en su lugar los accesos directos, lo oculto, lo que se está bajando y lo de la última hora.
    public List<TidyMove> Plan(string path, bool byMonth, DateTime now)
    {
        if (!FileTools.SafePath(path, on.drives, on.windows)) throw new InvalidOperationException("Esa carpeta no se puede ordenar."); var made = new List<TidyMove>();
        foreach (FileInfo one in new DirectoryInfo(path).GetFiles())
        {
            if (Programs.Like(one.Extension, @"^\.(lnk|url|ini|crdownload|part|partial|tmp|download|opdownload)$") || (one.Attributes & (FileAttributes.Hidden | FileAttributes.System)) != 0) continue; DateTime written = one.CreationTime > one.LastWriteTime ? one.CreationTime : one.LastWriteTime; if ((now - written).TotalHours < 1) continue;
            // El nombre de la carpeta va en el idioma de la app.
            string place = Idioma.T(KindOf(one.Name)); if (byMonth) place += "\\" + one.LastWriteTime.ToString("yyyy-MM"); made.Add(new TidyMove { Name = one.Name, From = one.FullName, Place = place, To = path.TrimEnd('\\') + "\\" + place + "\\" + one.Name, Bytes = one.Length, Date = one.LastWriteTime });
        }
        return made;
    }
    public static string FreeName(string path) { string start = Path.Combine(Path.GetDirectoryName(path), Path.GetFileNameWithoutExtension(path)), end = Path.GetExtension(path), free = path; for (int n = 2; File.Exists(free) || Directory.Exists(free); n++) free = start + " (" + n + ")" + end; return free; }

    private List<Hashtable> Saved() { return Read_.Tables(Data.Read(file)["Ordenes"]); }
    private void Save(IEnumerable<Hashtable> all) { object[] list = all.ToArray<object>(); Data.Update(file, old => new Hashtable { { "Ordenes", list } }); }
    public TidyResult Run(string path, List<TidyMove> moves, Action<string> says)
    {
        var done = new List<object>(); var made = new TidyResult(); var record = new Hashtable { { "Id", Guid.NewGuid().ToString("N") }, { "Fecha", DateTime.Now.ToString("o") }, { "Carpeta", path } }; List<Hashtable> history = Read_.Last(Saved(), 9); history.Add(record); Action save = () => { record["Archivos"] = done.ToArray(); Save(history); };
        try
        {
            foreach (TidyMove one in moves)
            {
                if (says != null) says("Ordenando " + one.Name + "…"); try { Directory.CreateDirectory(Path.GetDirectoryName(one.To)); string target = FreeName(one.To); File.Move(one.From, target); done.Add(new Hashtable { { "Desde", one.From }, { "Hasta", target } }); } catch (Exception) { made.Failed++; continue; }
                // Si la app se corta en el medio, lo ya movido igual se puede deshacer.
                if (done.Count % 25 == 1) save();
            }
        }
        finally { if (done.Count > 0) save(); } made.Done = done.Count; return made;
    }
    public List<TidyRecord> History() { return Saved().Where(one => Data.Many(one["Archivos"]).Length > 0).Select(one => new TidyRecord { Id = Read_.Text(one["Id"]), Folder = Read_.Text(one["Carpeta"]), Date = Read_.When(one["Fecha"]), Count = Data.Many(one["Archivos"]).Length }).OrderByDescending(one => one.Date).ToList(); }

    // Cada archivo vuelve a su lugar. Lo que borraste o moviste después no se busca; si en su lugar hay otro con ese nombre, no se pisa.
    public TidyResult Undo(string id, Action<string> says)
    {
        List<Hashtable> all = Saved(); Hashtable record = all.Find(one => Read_.Text(one["Id"]) == id); if (record == null) throw new InvalidOperationException("No encuentro ese orden en la lista."); var made = new TidyResult(); var left = new List<object>(); var folders = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (Hashtable one in Read_.Tables(record["Archivos"])) { string from = Read_.Text(one["Desde"]), to = Read_.Text(one["Hasta"]); if (!File.Exists(to)) { made.Gone++; continue; } try { File.Move(to, FreeName(from)); made.Done++; folders.Add(Path.GetDirectoryName(to)); } catch (Exception) { left.Add(one); } }
        // Las carpetas que quedaron vacías se van; si tienen algo, Windows no deja.
        int root = Read_.Text(record["Carpeta"]).TrimEnd('\\').Length; foreach (string one in folders) for (string path = one; path != null && path.Length > root; path = Path.GetDirectoryName(path)) try { Directory.Delete(path, false); } catch (Exception) { break; }
        record["Archivos"] = left.ToArray(); Save(all.Where(one => Data.Many(one["Archivos"]).Length > 0)); made.Failed = left.Count; return made;
    }
}

// ---------------------------------------------------------------- Tareas programadas

public static class Chores
{
    public static readonly string[] Ids = { "Limpiar", "Analizar", "Partidas", "Suspender", "Apagar" }, Names = { "Limpiar", "Revisar la PC", "Copiar las partidas", "Suspender la PC", "Apagar la PC" }; private const string iso = "yyyy-MM-dd";
    public static string NameOf(string id) { int at = Array.IndexOf(Ids, id); return at < 0 ? id : Names[at]; }
    public static List<Hashtable> All(Hashtable settings) { return Read_.Tables(settings["Tareas"]); }

    // Las veces que toca, desde ese día. Dias: 0 es domingo, como en Windows. Con Dia es una sola vez.
    private static List<DateTime> Moments(Hashtable task, DateTime from, int days)
    {
        var made = new List<DateTime>(); Match m = Regex.Match(Read_.Text(task["Hora"]), @"^([01]?\d|2[0-3]):([0-5]\d)$"); if (!m.Success) return made; var time = new TimeSpan(int.Parse(m.Groups[1].Value), int.Parse(m.Groups[2].Value), 0); string only = Read_.Text(task["Dia"]); List<int> some = Data.Many(task["Dias"]).Select(Read_.Int).ToList();
        for (int i = 0; i <= days; i++) { DateTime day = from.Date.AddDays(i); if (only.Length > 0 ? day.ToString(iso, CultureInfo.InvariantCulture) == only : some.Contains((int)day.DayOfWeek)) made.Add(day + time); } return made;
    }
    // Limpiar o revisar se hacen aunque la PC se haya prendido más tarde; apagarla no: a las tres horas ya la estás usando de nuevo.
    public static bool Due(Hashtable task, DateTime now)
    {
        string what = Read_.Text(task["Que"]), last = Read_.Text(task["Ultima"]); int grace = what == "Apagar" || what == "Suspender" ? 5 : 360; DateTime since = Read_.When(last.Length > 0 ? last : task["Creada"]); return Moments(task, now.AddDays(-1), 1).Exists(one => one <= now && one > since && (now - one).TotalMinutes <= grace);
    }
    public static DateTime? Next(Hashtable task, DateTime now) { foreach (DateTime one in Moments(task, now, 400)) if (one > now) return one; return null; }
    public static string Days(Hashtable task)
    {
        string only = Read_.Text(task["Dia"]); if (only.Length > 0) return DateTime.ParseExact(only, iso, CultureInfo.InvariantCulture).ToString(Idioma.T("d/M/yyyy")); int[] some = Data.Many(task["Dias"]).Select(Read_.Int).ToArray(); if (some.Length == 7) return "Todos los días"; if (some.Length == 5 && Array.IndexOf(some, 0) < 0 && Array.IndexOf(some, 6) < 0) return "De lunes a viernes";
        return string.Join(", ", some.Select(one => Idioma.T(new[] { "Domingo", "Lunes", "Martes", "Miércoles", "Jueves", "Viernes", "Sábado" }[one])).ToArray());
    }
    private static void Change(string folder, Func<List<Hashtable>, IEnumerable<Hashtable>> change) { Data.Update(Options.Place(folder), old => { var all = old as Hashtable ?? new Hashtable(StringComparer.CurrentCultureIgnoreCase); all["Tareas"] = change(Read_.Tables(all["Tareas"])).ToArray<object>(); return all; }); }
    public static void Add(string folder, string what, string time, int[] days, string date) { Change(folder, all => all.Concat(new[] { new Hashtable { { "Id", Guid.NewGuid().ToString("N") }, { "Que", what }, { "Hora", time }, { "Dias", days.Cast<object>().ToArray() }, { "Dia", date }, { "Creada", DateTime.Now.ToString("o") }, { "Ultima", null } } })); }
    public static void Remove(string folder, string id) { Change(folder, all => all.Where(one => Read_.Text(one["Id"]) != id)); }

    // Se anota antes de hacerla: si es apagar la PC, después no hay momento. Las de una sola vez se van de la lista cuando pasan.
    public static List<string> Take(string folder, DateTime now)
    {
        var due = new List<string>(); Predicate<Hashtable> gone = one => Read_.Text(one["Dia"]).Length > 0 && !Next(one, now).HasValue; if (!All(Data.Read(Options.Place(folder))).Exists(one => Due(one, now) || gone(one))) return due;
        Change(folder, all => { due.Clear(); foreach (Hashtable one in all) if (Due(one, now)) { due.Add(Read_.Text(one["Que"])); one["Ultima"] = now.ToString("o"); } return all.FindAll(one => !gone(one)); }); return due;
    }
}

// ---------------------------------------------------------------- Informe mensual

public sealed class MonthUnit { public string Name = ""; public long Free, Total; }
public sealed class MonthData
{
    public DateTime Date = DateTime.Now; public List<HistoryData.Month> Freed = new List<HistoryData.Month>(); public BootReport Boot; public HeatReport Heat; public List<DiskState> Discs = new List<DiskState>(); public List<GameHistory> Played = new List<GameHistory>(); public SpeedReport Speed; public List<MonthUnit> Units = new List<MonthUnit>();
    // Cada parte va por su lado: si una falla, las otras salen igual.
    public static MonthData Read(string folder)
    {
        var made = new MonthData(); DateTime now = made.Date;
        foreach (Action part in new Action[] { () => made.Freed = new HistoryData(Data.Read(Path.Combine(folder, "historial.json"))).Months(6, now), () => made.Boot = BootBook.Report(folder), () => made.Heat = HeatBook.Report(folder, now), () => made.Discs = Disks.Health(), () => made.Played = GameHistory.Read(folder), () => made.Speed = SpeedBook.Report(folder),
            () => { foreach (DriveInfo one in DriveInfo.GetDrives()) if (one.IsReady && one.DriveType == DriveType.Fixed) made.Units.Add(new MonthUnit { Name = one.Name.TrimEnd('\\'), Free = one.AvailableFreeSpace, Total = one.TotalSize }); } }) try { part(); } catch (Exception) { }
        return made;
    }

    private static string Safe(string text) { return SecurityElement.Escape(Idioma.T(text)); }
    private static string Table(string[] head, IEnumerable<string[]> rows)
    {
        var made = new StringBuilder("<table><tr>"); foreach (string one in head) made.Append("<th>" + Safe(one) + "</th>"); made.Append("</tr>"); foreach (string[] row in rows) { made.Append("<tr>"); foreach (string one in row) made.Append("<td>" + Safe(one) + "</td>"); made.Append("</tr>"); } return made.Append("</table>").ToString();
    }
    // Una página sola, sin nada de afuera: se abre en cualquier navegador y se puede imprimir o guardar como PDF.
    public string Page()
    {
        var parts = new List<string>(); CultureInfo culture = CultureInfo.CurrentCulture; Action<string, string> section = (name, body) => parts.Add("<section><h2>" + Safe(name) + "</h2>" + body + "</section>");
        if (Freed.Count > 0) { double top = Math.Max(1, Freed.Max(one => one.Bytes)); section("Espacio liberado", string.Concat(Freed.Select(one => "<div class=bar><span>" + Safe(one.When.ToString("MMMM yyyy", culture)) + "</span><i style=\"width:" + Convert.ToInt32(55 * one.Bytes / top) + "%\"></i><b>" + Safe(Data.Size(one.Bytes)) + "</b></div>").ToArray())); }
        if (Units.Count > 0) section("Espacio libre", Table(new[] { "Unidad", "Libre", "Total" }, Units.Select(one => new[] { one.Name, Data.Size(one.Free), Data.Size(one.Total) })));
        if (Boot != null) { string text = "El último arranque medido fue el " + Boot.Date.ToString(Idioma.T("d/M/yyyy")) + ": la PC quedó tranquila en " + Boot.Seconds + " segundos."; if (Boot.Before.HasValue) text += " Los primeros que medí tardaban " + Boot.Before + " s y los últimos, " + Boot.Now + " s."; section("Arranque", "<p>" + Safe(text) + "</p>"); }
        if (Heat != null) section("Temperatura al jugar", Table(new[] { "Mes", "Lo habitual", "Lo más alto" }, Heat.Months.Take(6).Select(one => new[] { one.Month.ToString("MMMM yyyy", culture), one.Degrees + " °C", one.Max + " °C" })));
        if (Discs.Count > 0) section("Salud de los discos", Table(new[] { "Disco", "Tipo", "Estado", "Desgaste" }, Discs.Select(one => new[] { one.Name, one.Kind, one.State, one.Wear.HasValue ? one.Wear + " %" : "—" })));
        List<GameHistory> games = Played.Where(one => one.Minutes >= 30).Take(10).ToList(); if (games.Count > 0) section("Juegos", Table(new[] { "Juego", "Jugado", "FPS", "Cómo anda" }, games.Select(one => new[] { one.Name, (one.Minutes / 60.0).ToString("0.#") + " h", one.Fps.HasValue && one.Fps > 0 ? one.Fps.ToString() : "—", one.Text })));
        if (Speed != null) section("Prueba de velocidad", Table(new[] { "Qué", "Antes", "Ahora" }, Speed.Rows.Select(one => new[] { one.Name, SpeedBook.Say(one.Id, one.Before), SpeedBook.Say(one.Id, one.Now) })));
        string title = Safe("Informe de la PC: " + Date.ToString("MMMM yyyy", culture));
        return string.Join("\r\n", new[] { "<!DOCTYPE html><html><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width\"><title>" + title + "</title><style>",
            "body{font:15px/1.5 \"Segoe UI\",sans-serif;max-width:760px;margin:32px auto;padding:0 20px;color:#1c2430}h1{font-size:26px;margin:0}h2{font-size:17px;margin:0 0 10px}",
            ".when{color:#667;margin:2px 0 22px}section{border:1px solid #dde2ea;border-radius:12px;padding:16px 20px;margin:14px 0;break-inside:avoid}table{width:100%;border-collapse:collapse}",
            "th{text-align:left;font-weight:600;color:#667}th,td{padding:5px 8px 5px 0;border-bottom:1px solid #eef1f5}.bar{display:flex;align-items:center;gap:10px;margin:5px 0}.bar span{width:150px}",
            ".bar i{height:12px;min-width:2px;border-radius:6px;background:#12a150;-webkit-print-color-adjust:exact;print-color-adjust:exact}.bar b{font-weight:600}</style></head><body>",
            "<h1>" + title + "</h1><p class=\"when\">NitroSweep · " + Date.ToString(Idioma.T("d/M/yyyy") + " HH:mm") + "</p>", string.Join("\r\n", parts.ToArray()), "</body></html>" });
    }
}
