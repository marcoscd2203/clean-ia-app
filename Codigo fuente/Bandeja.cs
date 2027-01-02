using System;
using System.Collections;
using System.Collections.Generic;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Security.AccessControl;
using System.Security.Principal;
using System.Text;
using System.Threading;

// Lo que la app hace sola desde la bandeja: cuándo toca cada cosa, qué anota y qué le pasa al guardián (Guardia.cs). La ventana solo lo muestra.
public static class Watchman
{
    private static readonly CultureInfo us = CultureInfo.InvariantCulture;
    private static double Days(object date, DateTime now) { DateTime when = Read_.When(date); return when == DateTime.MinValue ? double.MaxValue : (now - when).TotalDays; }
    private static bool On(Hashtable settings, string name) { object value = settings[name]; return value is bool && (bool)value; }

    // ---- Lo que se anota cada media hora. Queda solo en esta PC.

    // Qué programas tienen una ventana abierta. seen: lo que vio el guardián; sin eso, mira ahora.
    public static void Used(string folder, List<KeyValuePair<DateTime, List<string>>> seen)
    {
        if (seen == null || seen.Count == 0)
        {
            var open = new List<string>(); foreach (int id in ProcessBoard.WithWindow()) { string path = GameBooster.PathOf(id); if (path.Length > 0) open.Add(path); }
            seen = new List<KeyValuePair<DateTime, List<string>>> { new KeyValuePair<DateTime, List<string>>(DateTime.Now, open) };
        }
        Data.Update(Path.Combine(folder, "uso.json"), old =>
        {
            var data = old as Hashtable ?? new Hashtable(StringComparer.CurrentCultureIgnoreCase); var apps = data["Apps"] as Hashtable; if (apps == null) data["Apps"] = apps = new Hashtable(StringComparer.CurrentCultureIgnoreCase); if (string.IsNullOrEmpty(data["Desde"] as string)) data["Desde"] = DateTime.Now.ToString("o");
            foreach (var sample in seen)
            {
                string today = sample.Key.ToString("yyyy-MM-dd", us);
                foreach (string path in sample.Value)
                {
                    if (string.IsNullOrEmpty(path) || Programs.OfWindows(path)) continue; var entry = apps[path] as Hashtable; if (entry == null) apps[path] = entry = new Hashtable(StringComparer.CurrentCultureIgnoreCase) { { "Dias", 0L }, { "Muestras", 0L }, { "Ultimo", "" } };
                    if (!(entry["Ultimo"] as string ?? "").StartsWith(today, StringComparison.Ordinal)) entry["Dias"] = 1 + Data.Long(entry["Dias"]); entry["Muestras"] = 1 + Data.Long(entry["Muestras"]); entry["Ultimo"] = sample.Key.ToString("yyyy-MM-ddTHH:mm:ss", us);
                }
            }
            // Lo que no se ve hace más de un año ya no dice nada.
            foreach (string path in apps.Keys.Cast<string>().ToArray()) { var entry = apps[path] as Hashtable; if (entry == null || Read_.When(entry["Ultimo"]) < DateTime.Now.AddDays(-400)) apps.Remove(path); } return data;
        });
    }

    // ---- Qué creció, una vez por semana

    public static bool GrowthDue(string folder, DateTime now) { var last = Data.Read(Path.Combine(folder, "crecimiento.json"))["Actual"] as Hashtable; return last == null || Days(last["Fecha"], now) >= 7; }
    public static List<string> GrowthFolders(string folder)
    {
        string local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), roaming = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), packages = Path.Combine(local, "Packages"); var found = new List<string>();
        var skip = new HashSet<string>(new[] { local, roaming, Path.GetDirectoryName(roaming), packages, folder }.Select(one => (one ?? "").TrimEnd('\\')), StringComparer.OrdinalIgnoreCase);
        foreach (string root in new[] { Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), local, roaming, Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData), packages })
            try { if (root.Length > 0 && Directory.Exists(root)) foreach (DirectoryInfo one in new DirectoryInfo(root).GetDirectories()) if ((one.Attributes & FileAttributes.ReparsePoint) == 0 && !skip.Contains(one.FullName.TrimEnd('\\'))) found.Add(one.FullName); } catch (Exception) { }
        return found;
    }
    public static void Growth(string folder, List<string> places)
    {
        var sizes = new Hashtable(); foreach (string one in places ?? GrowthFolders(folder)) try { if (Directory.Exists(one)) sizes[one] = FileTools.Measure(one, 0).Bytes; } catch (Exception) { }
        Data.Update(Path.Combine(folder, "crecimiento.json"), old =>
        {
            var data = old as Hashtable ?? new Hashtable(StringComparer.CurrentCultureIgnoreCase); var last = data["Actual"] as Hashtable;
            // La foto vieja se queda hasta que la nueva tenga una semana: así siempre se compara contra unos 7 días.
            if (!(data["Anterior"] is Hashtable) || (last != null && Days(last["Fecha"], DateTime.Now) >= 6.5)) data["Anterior"] = last; data["Actual"] = new Hashtable { { "Fecha", DateTime.Now.ToString("o") }, { "Tamaños", sizes } }; return data;
        });
    }

    // ---- Qué avisar: null si no corresponde. Cada aviso es título, texto y página.

    public static string[] Month(HistoryData history, Hashtable settings, DateTime now)
    {
        // La primera vez solo se marca el mes: no hay uno anterior completo para contar.
        if (string.IsNullOrEmpty(settings["UltimoResumenMensual"] as string)) return null; List<HistoryData.Month> months = history.Months(2, now); if (months.Count == 0 || months[0].Bytes < 104857600) return null; HistoryData.Month last = months[0];
        return new[] { "Resumen de " + last.Name, "Liberé " + Data.Size(last.Bytes) + " en " + last.Name + ". Tocá para ver los últimos meses.", "Historial" };
    }
    public static string[] FullDisk(HistoryData history, Hashtable settings, string drive, long free, DateTime now)
    {
        long day; int? full; if (!history.Forecast(drive, free, now, out day, out full) || !full.HasValue || full.Value > 30 || Days(settings["UltimoAvisoDisco"], now) < 7) return null;
        return new[] { "El disco " + drive.TrimEnd('\\') + " se llena en " + full.Value + (full.Value == 1 ? " día" : " días"), "Viene perdiendo " + Data.Size(-day) + " por día. Tocá para ver qué creció y qué se puede liberar.", "Inicio" };
    }
    // Primero lo que más cargó: el globo corta los textos largos.
    public static string WeekText(string folder, WeekReport week, string drive, long free, DateTime now)
    {
        Hashtable read = Data.Read(Path.Combine(folder, "historial.json")); var history = new HistoryData(read); var parts = new List<string>(); long freed = 0; foreach (object item in Data.Many(read["Liberado"])) { var one = item as Hashtable; if (one != null && Read_.When(one["Fecha"]) >= now.AddDays(-7)) freed += Data.Long(one["Bytes"]); }
        if (week != null && week.Programs.Count > 0) parts.Add("Lo que más cargó de fondo: " + week.Programs[0].Title + "."); parts.Add(freed > 0 ? "Liberé " + Data.Size(freed) + "." : "Esta semana no hizo falta liberar espacio.");
        long day; int? full; if (history.Forecast(drive, free, now, out day, out full) && full.HasValue && full.Value > 0) parts.Add("A este ritmo " + drive.TrimEnd('\\') + " se llena en " + full.Value + (full.Value == 1 ? " día." : " días."));
        List<HistoryData.Grown> grown = HistoryData.Growth(Data.Read(Path.Combine(folder, "crecimiento.json")), 200L * 1048576, 8); if (grown != null && grown.Count > 0) parts.Add("Lo que más creció: " + Path.GetFileName(grown[0].Path) + " (+" + Data.Size(grown[0].More) + ").");
        return string.Join(" ", parts.ConvertAll(one => Idioma.T(one)).ToArray());
    }

    // ---- El guardián: cuándo se queda, qué se le pasa y qué devuelve. Un renglón por dato: clave, tabulación, valor.

    // Recién cerrada puede que la vuelvas a abrir. Con una charla del asistente espera más: vive solo en la memoria.
    public static bool RelayDue(bool visible, bool busy, bool pending, double hidden, bool opened, bool first, bool chat, bool tight)
    {
        return !visible && !busy && !pending && hidden >= (chat ? 120 : opened && !tight ? 5 : first ? 4 : 1.5);
    }
    public static string File_(string folder, string name) { return Path.Combine(folder, name); }

    // La primera vez se aprovecha lo que ya se sabía de cada programa, pero antes de cerrar algo se mide de verdad unos días.
    public static void StartUse(string folder)
    {
        if (UseWatch.Since != DateTime.MinValue) return; string file = File_(folder, "uso-real.txt"); if (File.Exists(file)) { UseWatch.Load(file); return; }
        Hashtable data = Data.Read(File_(folder, "uso.json")); var apps = data["Apps"] as Hashtable; DateTime from = Read_.When(data["Desde"]), most = DateTime.Now.AddDays(-4);
        if (apps != null) foreach (DictionaryEntry one in apps) { var entry = one.Value as Hashtable; DateTime last = entry == null ? DateTime.MinValue : Read_.When(entry["Ultimo"]); if (last != DateTime.MinValue) UseWatch.Seen(Path.GetFileNameWithoutExtension((string)one.Key), (string)one.Key, last); }
        if (from == DateTime.MinValue) from = DateTime.Now; UseWatch.Begin(from < most ? most : from); UseWatch.Save(file);
    }

    // Desde cuándo vale la pena despertar a la completa con la PC sin usar: hay una limpieza o una revisión del día por hacer.
    public static DateTime IdleFrom(string folder, Hashtable settings, DateTime now)
    {
        var times = new List<DateTime>(); Func<object, double, DateTime> after = (date, hours) => { DateTime when = Read_.When(date); return when == DateTime.MinValue ? now : when.AddHours(hours); };
        if (On(settings, "OptimizarSolo")) times.Add(after(new Memory_(folder).Read()["Fecha"], 24));
        if (On(settings, "AutoLimpieza")) { var clean = new AutoClean(folder); times.Add(clean.Next(now)); Hashtable memory = clean.Memory(); if (Data.Many(memory["Pendientes"]).Any(one => one != null) && Read_.When(memory["PendientesFecha"]) != DateTime.MinValue) times.Add(after(memory["PendientesFecha"], 3)); if (AutoClean.WasCut(memory)) { DateTime soon = AutoClean.Again(memory); return soon < now.AddMinutes(5) ? now.AddMinutes(5) : soon; } }
        // Si ya miró y todavía no hacía falta, no insiste a cada rato.
        if (times.Count == 0) return now.AddDays(30); DateTime first = times.Min(); return first < now.AddHours(3) ? now.AddHours(3) : first;
    }

    // extra: lo que solo sabe la ventana. Las claves con varios valores van en varios renglones.
    public static void Hand(string folder, string version, Hashtable settings, string busy, Dictionary<string, IEnumerable<string>> extra, DateTime now)
    {
        var lines = new List<string>(); Action<string, IEnumerable<string>> many = (key, values) => { if (values != null) foreach (string one in values) if (!string.IsNullOrEmpty(one)) lines.Add(key + "\t" + System.Text.RegularExpressions.Regex.Replace(one, "[\r\n]+", " ")); }; Action<string, string> add = (key, value) => many(key, new[] { value }); Action<string, bool> flag = (key, on) => add(key, on ? "1" : "0");
        add("version", version); add("sitio", Updates.Site + "/releases/latest"); add("ocupada", busy); bool sleep = On(settings, "DormirFondo");
        flag("solo", On(settings, "OptimizarSolo")); flag("dormir", sleep); flag("cerrar", sleep && On(settings, "CerrarSinUso")); flag("juegos", On(settings, "ModoJuego")); flag("nomolestar", On(settings, "NoMolestar")); flag("picos", On(settings, "MirarPicos")); flag("instalaciones", On(settings, "VigilarInstalaciones")); flag("atajo", On(settings, "AtajoGlobal"));
        add("ceder", Programs.YieldNever); add("cuidar", Programs.SleepKeep); add("ayudantes", Programs.Helpers); add("windows", Programs.Windows); many("perfil", Memory_.Texts(settings, "Perfiles")); add("avisan", Programs.Tellers + "|" + Programs.Holders); many("nocerrar", new Memory_(folder).NeverClose(now));
        add("carpetasjuego", Games.Folders); add("nojuego", Programs.NotGames); many("juegosi", Memory_.Texts(settings, "JuegosSi")); many("juegono", Memory_.Texts(settings, "JuegosNo")); many("raiz", InstallBook.Roots()); many("saltar", InstallBook.Skip);
        if (On(settings, "PanelTeclas")) foreach (string one in new[] { "TeclaActivar", "TeclaMostrar", "TeclaEsquina" }) add("tecla", one + "\t" + Data.Long(settings[one])); foreach (Hashtable one in Read_.Tables(settings["Limitados"])) if (!string.IsNullOrEmpty(one["Ruta"] as string)) add("limite", one["Proceso"] + "\t" + one["Ruta"]);
        List<DateTime> tasks = Chores.All(settings).ConvertAll(one => Chores.Next(one, now)).FindAll(one => one.HasValue).ConvertAll(one => one.Value); if (tasks.Count > 0) add("tarea", tasks.Min().Ticks.ToString(us));
        foreach (var one in extra) many(one.Key, one.Value); GuardFile.Write(File_(folder, "guardia.txt"), lines);
    }

    // Lo que vio el guardián, una sola vez. null si no hay.
    public static Dictionary<string, List<string>> Back(string folder)
    {
        string file = File_(folder, "guardia-vuelta.txt"); if (!File.Exists(file)) return null; Dictionary<string, List<string>> made = GuardFile.Read(file); try { File.Delete(file); } catch (Exception) { } return made;
    }
    public static List<string> Many(Dictionary<string, List<string>> back, string key) { List<string> list; return back != null && back.TryGetValue(key, out list) ? list : new List<string>(); }
    public static string Last(Dictionary<string, List<string>> back, string key) { List<string> list = Many(back, key); return list.Count == 0 ? "" : list[list.Count - 1]; }
    private static DateTime Tick(string text) { return new DateTime(long.Parse(text, us)); }

    // Pasa a los archivos de siempre lo que juntó. Cada parte por separado: si una falla, las demás igual se guardan.
    public static void Import(string folder, Dictionary<string, List<string>> back, string version)
    {
        Action<string, string, Action<List<string>>> part = (key, name, work) => { List<string> some = Many(back, key); if (some.Count > 0) try { work(some); } catch (Exception fault) { ErrorBook.Write(folder, "guardián: " + name, fault, version); } };
        part("pico", "momentos lentos", some => SlowBook.Add(folder, some.ConvertAll(line => { string[] p = line.Split('\t'); return new SlowWatch.Spike { Kind = p[1], Name = p[2], Path = p[3], Value = int.Parse(p[4], us), Front = p[5] == "1", When = Tick(p[6]) }; }).OrderBy(one => one.When)));
        part("abierto", "uso", some => Used(folder, some.GroupBy(line => line.Split('\t')[0]).OrderBy(one => long.Parse(one.Key, us)).Select(one => new KeyValuePair<DateTime, List<string>>(Tick(one.Key), one.Select(line => line.Split('\t')[1]).ToList())).ToList()));
        part("libre", "espacio", some => Records.Free(folder, some.ConvertAll(line => { string[] p = line.Split('\t'); var free = new Hashtable(); foreach (string one in p[1].Split(';')) { string[] pair = one.Split('='); if (pair.Length == 2 && pair[1].Length > 0) free[pair[0]] = long.Parse(pair[1], us); } return new KeyValuePair<DateTime, Hashtable>(Tick(p[0]), free); }).OrderBy(one => one.Key).ToList()));
        part("arranque", "arranque", some => BootBook.Add(folder, some[some.Count - 1], Many(back, "arranquep")));
        part("nota", "dormidos", some => SleepHabit.Learn(folder, some.ToArray(), SleepHabit.Band(DateTime.Now)));
        foreach (string file in Directory.GetFiles(folder, "guardia-mirada-*.txt").OrderBy(one => one, StringComparer.OrdinalIgnoreCase))
            try { Dictionary<string, List<string>> scan = GuardFile.Read(file); File.Delete(file); InstallBook.Update(folder, new InstallWatch.Scan { Places = Many(scan, "lugar").ToArray(), Programs = Many(scan, "programa").ToArray(), Gap = Last(scan, "hueco") == "1" }, Tick(Last(scan, "cuando"))); } catch (Exception fault) { ErrorBook.Write(folder, "guardián: instalaciones", fault, version); }
    }

    // La carga va aparte: el cuaderno de estos días lo tiene abierto la ventana. Devuelve cuántas veces la revisó hoy.
    public static int ImportLoad(LoadDiary diary, Dictionary<string, List<string>> back)
    {
        int today = 0; string[] head = null; var some = new List<LiveProgram>(); Action flush = () => { if (head == null) return; DateTime when = Tick(head[1]); if (when.Date == DateTime.Today) today++; diary.Add(some, head[2] == "1", head[3], when, head.Length > 5 ? int.Parse(head[4], us) : -1, head.Length > 5 ? int.Parse(head[5], us) : 0); some = new List<LiveProgram>(); };
        foreach (string line in Many(back, "renglones")) { string[] p = line.Split('\t'); if (p[0] == "carga") { flush(); head = p; } else if (head != null) some.Add(new LiveProgram { Name = p[1], Title = p[2], File = p[3], Mine = p[4] == "1", Cpu = double.Parse(p[5], us), Disk = double.Parse(p[6], us) }); }
        flush(); return today;
    }

    // ---- Una sola copia abierta. La que corre como administrador y la que no se tienen que ver entre ellas.

    public static Mutex Only(string name) { var rules = new MutexSecurity(); rules.AddAccessRule(new MutexAccessRule(WindowsIdentity.GetCurrent().User, MutexRights.FullControl, AccessControlType.Allow)); bool made; return new Mutex(false, name, out made, rules); }
    public static EventWaitHandle Signal(string name) { var rules = new EventWaitHandleSecurity(); rules.AddAccessRule(new EventWaitHandleAccessRule(WindowsIdentity.GetCurrent().User, EventWaitHandleRights.FullControl, AccessControlType.Allow)); bool made; return new EventWaitHandle(false, EventResetMode.AutoReset, name, out made, rules); }
}

// El aviso de Windows. A diferencia del globo de la bandeja, queda en el centro de notificaciones.
public static class Toast
{
    public const string Id = "NitroSweep.PCOptimizer", Link = "nitrosweep"; private const string Space = "Windows.UI.Notifications";
    private static Type Of(string name, string space) { return Type.GetType(name + ", " + space + ", ContentType=WindowsRuntime", true); }

    // Windows pide un nombre y un ícono registrados para la cuenta. Tocar el aviso abre la app por su propio enlace, que no recibe nada de afuera.
    public static void Register(string folder, string exe, Icon icon)
    {
        using (var key = Microsoft.Win32.Registry.CurrentUser.CreateSubKey(@"Software\Classes\AppUserModelId\" + Id))
        {
            key.SetValue("DisplayName", "NitroSweep PC Optimizer"); if (icon != null) { string picture = Path.Combine(folder, "aviso.png"); if (!File.Exists(picture)) { Directory.CreateDirectory(folder); using (var large = new Icon(icon, 64, 64)) using (Bitmap made = large.ToBitmap()) made.Save(picture, System.Drawing.Imaging.ImageFormat.Png); } key.SetValue("IconUri", picture); }
        }
        if (exe.Length == 0) return; using (var key = Microsoft.Win32.Registry.CurrentUser.CreateSubKey(@"Software\Classes\" + Link)) { key.SetValue("", "URL:NitroSweep"); key.SetValue("URL Protocol", ""); using (var command = key.CreateSubKey(@"shell\open\command")) command.SetValue("", "\"" + exe + "\""); }
    }
    public static string Xml(string title, string text, bool opens)
    {
        var made = new StringBuilder("<toast"); if (opens) made.Append(" activationType=\"protocol\" launch=\"" + Link + ":abrir\""); made.Append("><visual><binding template=\"ToastGeneric\">");
        foreach (string line in new[] { title, text }) if (!string.IsNullOrEmpty(line)) made.Append("<text>" + System.Security.SecurityElement.Escape(line) + "</text>"); return made.Append("</binding></visual></toast>").ToString();
    }
    // Un aviso con la misma etiqueta reemplaza al anterior. Con minutes, se borra solo. Devuelve si Windows lo aceptó.
    public static bool Show(string folder, string title, string text, string tag, string exe, Icon icon, int minutes = 0, bool hidden = false)
    {
        try
        {
            Register(folder, exe, icon); Type kind = Of("Windows.Data.Xml.Dom.XmlDocument", "Windows.Data.Xml.Dom"), note = Of(Space + ".ToastNotification", Space); object xml = Activator.CreateInstance(kind); kind.GetMethod("LoadXml", new[] { typeof(string) }).Invoke(xml, new object[] { Xml(title, text, exe.Length > 0) });
            object toast = Activator.CreateInstance(note, xml); note.GetProperty("Tag").SetValue(toast, tag, null); note.GetProperty("Group").SetValue(toast, Link, null); note.GetProperty("SuppressPopup").SetValue(toast, hidden, null); if (minutes > 0) note.GetProperty("ExpirationTime").SetValue(toast, (DateTimeOffset?)DateTimeOffset.Now.AddMinutes(minutes), null);
            object by = Of(Space + ".ToastNotificationManager", Space).GetMethod("CreateToastNotifier", new[] { typeof(string) }).Invoke(null, new object[] { Id }); Of(Space + ".ToastNotifier", Space).GetMethod("Show").Invoke(by, new[] { toast }); return true;
        }
        catch (Exception) { return false; }
    }
    public static void Hide(string tag)
    {
        try { object history = Of(Space + ".ToastNotificationManager", Space).GetProperty("History").GetValue(null, null); Of(Space + ".ToastNotificationHistory", Space).GetMethod("Remove", new[] { typeof(string), typeof(string), typeof(string) }).Invoke(history, new object[] { tag, Link, Id }); } catch (Exception) { }
    }
}
