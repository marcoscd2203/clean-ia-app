// Revisión de la PC: mide y explica. Las mediciones de bajo nivel están en Diagnostico.cs.
// Nada de esto cambia Windows, salvo Restorer, que deshace lo que hizo la app. Lo que se mide queda en esta PC.
// Si algo no se puede saber sin instalar un controlador o sin permisos, se dice: no se inventa un número.
using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.Diagnostics.Eventing.Reader;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Text;
using System.Text.RegularExpressions;
using Microsoft.Win32;

// Un renglón de Diagnóstico. State: Mal, Mirar, Info o Bien.
public sealed class Finding { public string Id = "", Name = "", State = "", Result = "", Detail = "", Button = ""; public object Data; }

internal static class Read_
{
    internal static DateTime When(object text) { DateTime when; return DateTime.TryParse(text as string, CultureInfo.InvariantCulture, DateTimeStyles.None, out when) ? when : DateTime.MinValue; }
    internal static double Number(object value) { return value == null ? 0 : Convert.ToDouble(value, CultureInfo.InvariantCulture); }
    internal static int Int(object value) { return value == null ? 0 : Convert.ToInt32(value, CultureInfo.InvariantCulture); }
    internal static string Text(object value) { return value as string ?? ""; }
    internal static bool Yes(object value) { return value is bool && (bool)value; }
    internal static List<Hashtable> Tables(object value) { var found = new List<Hashtable>(); foreach (object one in Data.Many(value)) if (one is Hashtable) found.Add((Hashtable)one); return found; }
    internal static double Middle(IEnumerable<double> values) { List<double> some = values.ToList(); some.Sort(); int half = some.Count / 2; return some.Count % 2 == 1 ? some[half] : (some[half - 1] + some[half]) / 2; }
    internal static string Seconds(double seconds) { return seconds < 60 ? Convert.ToInt32(seconds) + " s" : seconds < 3600 ? Convert.ToInt32(seconds / 60) + " min" : (seconds / 3600).ToString("0.#") + " h"; }
    internal static List<T> Last<T>(List<T> some, int count) { return some.Count <= count ? some : some.GetRange(some.Count - count, count); }
    internal static List<Hashtable> Ask(string query, params string[] names) { try { return WinQuery.Ask(@"root\cimv2", query, names); } catch (Exception) { return new List<Hashtable>(); } }
}

// ---------------------------------------------------------------- ¿Por qué anda lenta?

public sealed class SlowMoment { public DateTime From; public int Seconds, Value; public string Kind = "", Process = "", Name = ""; }
public sealed class SlowTop { public string Kind, Name, Process; public int Times, Seconds; }
public static class SlowBook
{
    private static string File_(string folder) { return Path.Combine(folder, "picos.json"); }
    // Junta los picos seguidos del mismo programa en uno solo.
    public static void Add(string folder, IEnumerable<SlowWatch.Spike> some)
    {
        Data.Update(File_(folder), old =>
        {
            var all = old as Hashtable ?? new Hashtable(StringComparer.CurrentCultureIgnoreCase); DateTime limit = DateTime.Now.AddDays(-14); List<Hashtable> list = Read_.Tables(all["Picos"]).FindAll(one => Read_.When(one["Hasta"]) >= limit);
            foreach (SlowWatch.Spike spike in some)
            {
                // Un juego o un programa que estás usando a propósito puede llenar el procesador: no es un problema.
                if (spike.Front && spike.Kind == "Procesador") continue; string name = spike.Name ?? ""; Hashtable last = null;
                for (int i = list.Count - 1; i >= Math.Max(0, list.Count - 6); i--) if (Programs.Same(Read_.Text(list[i]["Que"]), spike.Kind) && Programs.Same(Read_.Text(list[i]["Proceso"]), name)) { last = list[i]; break; }
                if (last != null && (spike.When - Read_.When(last["Hasta"])).TotalMinutes <= 3) { last["Hasta"] = spike.When.ToString("o"); last["Valor"] = Math.Max(Read_.Int(last["Valor"]), spike.Value); }
                else list.Add(new Hashtable(StringComparer.CurrentCultureIgnoreCase) { { "Desde", spike.When.AddSeconds(-10).ToString("o") }, { "Hasta", spike.When.ToString("o") }, { "Que", spike.Kind }, { "Proceso", name }, { "Nombre", (spike.Path ?? "").StartsWith("servicio:", StringComparison.Ordinal) ? "Windows · " + spike.Path.Substring(9) : name.Length > 0 ? Programs.Title(spike.Path, name) : "Tareas de Windows" }, { "Valor", spike.Value } });
            }
            all["Picos"] = Read_.Last(list, 400).ToArray<object>(); return all;
        });
    }
    public static List<SlowMoment> Read(string folder, int days = 7)
    {
        DateTime limit = DateTime.Now.AddDays(-days); var found = new List<SlowMoment>();
        foreach (Hashtable one in Read_.Tables(Data.Read(File_(folder))["Picos"]))
        {
            DateTime from = Read_.When(one["Desde"]), to = Read_.When(one["Hasta"]); if (to < limit) continue;
            found.Add(new SlowMoment { From = from, Seconds = Convert.ToInt32(Math.Max(10, (to - from).TotalSeconds)), Kind = Read_.Text(one["Que"]), Process = Read_.Text(one["Proceso"]), Name = Programs.Clear(Read_.Text(one["Nombre"]), Read_.Text(one["Proceso"])), Value = Read_.Int(one["Valor"]) });
        }
        return found.OrderByDescending(one => one.From).ToList();
    }
    // El que más tiempo la tuvo al límite, y por qué.
    public static SlowTop Top(List<SlowMoment> some) { return some.GroupBy(one => (one.Kind + "|" + one.Name).ToLowerInvariant()).Select(g => new SlowTop { Kind = g.First().Kind, Name = g.First().Name, Process = g.First().Process, Times = g.Count(), Seconds = g.Sum(one => one.Seconds) }).OrderByDescending(one => one.Seconds).FirstOrDefault(); }
}

// ---------------------------------------------------------------- Arranque

public sealed class BootProgram { public string Name = "", Process = ""; public double Cpu; public long Read; public int At; }
public sealed class BootReport { public DateTime Date; public int Seconds, Count; public int? Before, Now; public List<BootProgram> Programs = new List<BootProgram>(); }
public sealed class DatedChange { public string Name = ""; public DateTime Date; }
public sealed class Compared { public double Before, Now; public string Verdict; }
public sealed class ChangeEffect { public string Verdict; public int? Before, Now; public int Missing; public List<DatedChange> Changes; public Compared Memory, Rest; }

public static class BootBook
{
    private static string File_(string folder) { return Path.Combine(folder, "arranques.json"); }
    public static List<Hashtable> All(string folder) { List<Hashtable> all = Read_.Tables(Data.Read(File_(folder))["Arranques"]); foreach (Hashtable one in all) one["Programas"] = Once(Read_.Tables(one["Programas"])).ToArray<object>(); return all; }
    // Un arranque anotado dos veces traía a cada programa repetido, y contaba doble: queda el que más trabajó de los dos.
    private static List<Hashtable> Once(List<Hashtable> programs)
    {
        var seen = new Dictionary<string, Hashtable>(StringComparer.OrdinalIgnoreCase); foreach (Hashtable one in programs) { string name = Read_.Text(one["Proceso"]); Hashtable was; if (!seen.TryGetValue(name, out was) || Read_.Number(one["Cpu"]) > Read_.Number(was["Cpu"])) seen[name] = one; }
        return programs.FindAll(one => seen[Read_.Text(one["Proceso"])] == one);
    }
    // Lo que midió el guardián de la bandeja, que al prender la PC es lo único que se carga.
    // first: inicio, segundos, reposo, memoria. rows: proceso, ruta, procesador, leído, a los cuántos segundos empezó.
    public static void Add(string folder, string first, IEnumerable<string> rows)
    {
        string[] head = first.Split('\t'); var start = new DateTime(long.Parse(head[0], CultureInfo.InvariantCulture)); if (All(folder).Exists(one => Math.Abs((Read_.When(one["Fecha"]) - start).TotalSeconds) < 5)) return; var programs = new List<Hashtable>();
        foreach (string row in rows) { if (string.IsNullOrEmpty(row)) continue; string[] part = row.Split('\t'); programs.Add(new Hashtable { { "Proceso", part[0] }, { "Nombre", Programs.Title(part[1], part[0]) }, { "Cpu", double.Parse(part[2], CultureInfo.InvariantCulture) }, { "Leido", long.Parse(part[3], CultureInfo.InvariantCulture) }, { "A", int.Parse(part[4], CultureInfo.InvariantCulture) } }); }
        var record = new Hashtable { { "Fecha", start.ToString("o") }, { "Segundos", int.Parse(head[1], CultureInfo.InvariantCulture) }, { "Programas", programs.OrderByDescending(one => (double)one["Cpu"]).Take(15).ToArray<object>() } };
        if (head.Length > 3 && head[2].Length > 0) { record["Reposo"] = double.Parse(head[2], CultureInfo.InvariantCulture); record["Usada"] = long.Parse(head[3], CultureInfo.InvariantCulture); }
        Data.Update(File_(folder), old => { var all = old as Hashtable ?? new Hashtable(StringComparer.CurrentCultureIgnoreCase); List<Hashtable> list = Read_.Tables(all["Arranques"]); list.Add(record); all["Arranques"] = Read_.Last(list, 60).ToArray<object>(); return all; });
    }
    // Cuánto trabajó cada programa del arranque, por la mediana de los últimos cinco: Id -> segundos de procesador.
    public static Dictionary<string, double> Costs(string folder, IEnumerable<StartupEntry> items)
    {
        var costs = new Dictionary<string, double>(); List<Hashtable> boots = Read_.Last(All(folder), 5); if (boots.Count == 0) return costs;
        foreach (StartupEntry item in items)
        {
            if (!item.On) continue;
            // Algunos se abren con un ayudante («Update.exe --processStart Discord.exe»): vale cualquiera de los dos.
            var names = new List<string>(); if (!string.IsNullOrEmpty(item.Program)) try { names.Add(Path.GetFileNameWithoutExtension(item.Program)); } catch (ArgumentException) { }
            foreach (Match m in Regex.Matches(item.Command ?? "", "([^\\\\/\"\\s]+)\\.exe")) names.Add(m.Groups[1].Value); names.RemoveAll(one => one.Length == 0 || Array.Exists(new[] { "update", "cmd", "rundll32", "powershell", "explorer", "wscript" }, x => Programs.Same(x, one)));
            var seen = new List<double>();
            foreach (Hashtable boot in boots) { List<Hashtable> own = Read_.Tables(boot["Programas"]).FindAll(one => names.Exists(x => Programs.Same(x, Read_.Text(one["Proceso"]))) || Programs.Same(Read_.Text(one["Nombre"]), item.Name)); if (own.Count > 0) seen.Add(own.Sum(one => Read_.Number(one["Cpu"]))); }
            if (seen.Count > 0) costs[item.Id] = Math.Round(Read_.Middle(seen), 1);
        }
        return costs;
    }
    // Último arranque medido y, con seis o más, cómo cambió: los tres primeros contra los tres últimos, por la mediana.
    public static BootReport Report(string folder)
    {
        List<Hashtable> all = All(folder); if (all.Count == 0) return null; Func<List<Hashtable>, int> middle = some => Convert.ToInt32(Read_.Middle(some.Select(one => (double)Read_.Int(one["Segundos"])))); Hashtable last = all[all.Count - 1];
        var made = new BootReport { Date = Read_.When(last["Fecha"]), Seconds = Read_.Int(last["Segundos"]), Count = all.Count }; if (all.Count >= 6) { made.Before = middle(all.GetRange(0, 3)); made.Now = middle(all.GetRange(all.Count - 3, 3)); }
        foreach (Hashtable one in Read_.Tables(last["Programas"])) made.Programs.Add(new BootProgram { Name = Read_.Text(one["Nombre"]), Process = Read_.Text(one["Proceso"]), Cpu = Read_.Number(one["Cpu"]), Read = Data.Long(one["Leido"]), At = Read_.Int(one["A"]) }); return made;
    }
    // Lo que cambiaste con la app y sigue puesto, con su fecha.
    public static List<DatedChange> Changes(string folder)
    {
        var found = new List<DatedChange>(); Action<string, object> add = (name, date) => { DateTime when = Read_.When(date); if (when > DateTime.MinValue) found.Add(new DatedChange { Name = name, Date = when }); };
        foreach (TweakChange one in new Tweaker(folder).Changes()) add(one.Name, one.Date); foreach (OffProgram one in new Launchers(folder).Off()) add(one.Name, one.Date);
        foreach (Hashtable one in Read_.Tables(Data.Read(Path.Combine(folder, "ajustes.json"))["ArranqueApagado"])) add(Read_.Text(one["Nombre"]), one["Fecha"]); return found;
    }
    private sealed class Boot { public DateTime Date; public int Seconds; public object Used, Rest; }
    // ¿Sirvieron los cambios? Compara los arranques de antes con los de después, por la mediana. Los cambios hechos entre los mismos dos
    // arranques van juntos: no hay forma de separarlos. Hacen falta tres arranques de cada lado; con menos, dice cuántos faltan.
    public static ChangeEffect Effect(string folder, List<DatedChange> changes = null)
    {
        changes = (changes ?? Changes(folder)).OrderBy(one => one.Date).ToList(); if (changes.Count == 0) return null;
        List<Boot> boots = All(folder).Select(one => new Boot { Date = Read_.When(one["Fecha"]), Seconds = Read_.Int(one["Segundos"]), Used = one["Usada"], Rest = one["Reposo"] }).OrderBy(one => one.Date).ToList();
        var groups = changes.GroupBy(one => boots.Count(x => x.Date <= one.Date)).OrderBy(g => g.Key).ToList(); var spans = new List<KeyValuePair<int[], List<DatedChange>>>();
        for (int i = groups.Count - 1; i >= 0; i--) spans.Add(new KeyValuePair<int[], List<DatedChange>>(new[] { i > 0 ? groups[i - 1].Key : 0, groups[i].Key, groups[i].Key, i < groups.Count - 1 ? groups[i + 1].Key : boots.Count }, groups[i].ToList()));
        // Si ninguno se puede medir por separado, todos juntos: antes del primero contra después del último.
        spans.Add(new KeyValuePair<int[], List<DatedChange>>(new[] { 0, groups[0].Key, groups[groups.Count - 1].Key, boots.Count }, changes));
        foreach (var span in spans)
        {
            int[] at = span.Key; List<Boot> before = Read_.Last(boots.GetRange(at[0], at[1] - at[0]), 5), after = boots.GetRange(at[2], at[3] - at[2]).Take(5).ToList(); if (before.Count < 3 || after.Count < 3) continue;
            Func<List<Boot>, int> middle = some => Convert.ToInt32(Read_.Middle(some.Select(one => (double)one.Seconds))); int old = middle(before), now = middle(after), gap = old - now;
            // Menos de 3 segundos o del 10 % cambia solo de un día a otro.
            return new ChangeEffect { Verdict = Math.Abs(gap) < Math.Max(3, old * 0.1) ? "Igual" : gap > 0 ? "Mejor" : "Peor", Before = old, Now = now, Changes = span.Value, Memory = Compare(before, after, one => one.Used, 200 * 1048576.0, 0.05), Rest = Compare(before, after, one => one.Rest, 2, 0) };
        }
        // Sin arranques medidos antes del cambio ya no hay con qué comparar.
        int[] last = spans[spans.Count - 1].Key; return new ChangeEffect { Verdict = last[1] < 3 ? "SinAntes" : "Falta", Changes = changes, Missing = Math.Max(0, 3 - (last[3] - last[2])) };
    }
    // Un dato del arranque, antes y después. Los arranques de versiones viejas no lo tienen: sin tres de cada lado, nada. Más es peor.
    private static Compared Compare(List<Boot> before, List<Boot> after, Func<Boot, object> what, double least, double share)
    {
        List<double> old = before.Select(what).Where(one => one != null).Select(Read_.Number).ToList(), now = after.Select(what).Where(one => one != null).Select(Read_.Number).ToList(); if (old.Count < 3 || now.Count < 3) return null;
        double was = Read_.Middle(old), is_ = Read_.Middle(now); return new Compared { Before = was, Now = is_, Verdict = Math.Abs(was - is_) < Math.Max(least, was * share) ? "Igual" : is_ < was ? "Mejor" : "Peor" };
    }
    // Lo que pasó con la memoria y el procesador en reposo, en palabras.
    public static List<string> Extras(ChangeEffect effect)
    {
        var says = new List<string>();
        if (effect.Memory != null) { string gap = Data.Size((long)Math.Abs(effect.Memory.Before - effect.Memory.Now)); says.Add(effect.Memory.Verdict == "Mejor" ? "Recién prendida, usa " + gap + " menos de memoria." : effect.Memory.Verdict == "Peor" ? "Recién prendida, usa " + gap + " más de memoria." : "La memoria que usa recién prendida no cambió."); }
        if (effect.Rest != null && effect.Rest.Verdict != "Igual") says.Add("El procesador en reposo pasó de " + effect.Rest.Before.ToString("0.#") + " % a " + effect.Rest.Now.ToString("0.#") + " %."); return says;
    }
}

// ---------------------------------------------------------------- Historia del calor

public sealed class HeatMonth { public DateTime Month; public int Days, Degrees, Max; }
public sealed class HeatReport { public int? Rise; public DateTime Since; public List<HeatMonth> Months = new List<HeatMonth>(); }
public static class HeatBook
{
    private static string File_(string folder) { return Path.Combine(folder, "calor.json"); }
    // La placa de video mientras jugás, un renglón por día: cuántas veces la miré, la suma y lo más alto. Queda solo en esta PC.
    public static void Add(string folder, double celsius, DateTime now)
    {
        if (celsius < 10 || celsius > 130) return; string day = now.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
        Data.Update(File_(folder), old =>
        {
            var all = old as Hashtable ?? new Hashtable(StringComparer.CurrentCultureIgnoreCase); List<Hashtable> days = Read_.Tables(all["Dias"]); Hashtable today = days.Find(one => Read_.Text(one["Dia"]) == day);
            if (today != null) { today["Suma"] = Read_.Number(today["Suma"]) + celsius; today["Veces"] = Read_.Int(today["Veces"]) + 1; today["Max"] = Math.Max(Read_.Number(today["Max"]), celsius); } else days.Add(new Hashtable { { "Dia", day }, { "Suma", celsius }, { "Veces", 1 }, { "Max", celsius } });
            all["Dias"] = Read_.Last(days, 400).ToArray<object>(); return all;
        });
    }
    private sealed class Day { public DateTime Date; public double Degrees, Max; }
    // ¿Calienta más que hace unos meses? Las dos últimas semanas contra lo de hace dos meses o más, por la mediana de los días jugados.
    // Los días con menos de diez minutos de juego no cuentan: la placa ni llega a calentarse.
    public static HeatReport Report(string folder, DateTime now)
    {
        List<Day> days = Read_.Tables(Data.Read(File_(folder))["Dias"]).FindAll(one => Read_.Int(one["Veces"]) >= 10).Select(one => new Day { Date = DateTime.ParseExact(Read_.Text(one["Dia"]), "yyyy-MM-dd", CultureInfo.InvariantCulture), Degrees = Read_.Number(one["Suma"]) / Read_.Int(one["Veces"]), Max = Read_.Number(one["Max"]) }).OrderBy(one => one.Date).ToList();
        if (days.Count == 0) return null; List<Day> recent = days.FindAll(one => (now - one.Date).TotalDays <= 15), old = days.FindAll(one => (now - one.Date).TotalDays >= 60); Func<IEnumerable<Day>, double> middle = some => Read_.Middle(some.Select(one => one.Degrees)); var made = new HeatReport { Since = days[0].Date };
        if (recent.Count >= 3 && old.Count >= 5) made.Rise = Convert.ToInt32(middle(recent) - middle(old));
        foreach (var month in days.GroupBy(one => new DateTime(one.Date.Year, one.Date.Month, 1)).OrderByDescending(g => g.Key)) made.Months.Add(new HeatMonth { Month = month.First().Date, Days = month.Count(), Degrees = Convert.ToInt32(middle(month)), Max = Convert.ToInt32(month.Max(one => one.Max)) }); return made;
    }
}

// ---------------------------------------------------------------- Estado de la PC

public sealed class ScoreReason { public string Id, Name, Result, Page; public int Takes; }
// De 0 a 100, restando por cada cosa que encontró Diagnóstico y por el disco. Cada resta se muestra: el número no es un misterio.
public sealed class PcScore
{
    public int Points; public string Text; public List<ScoreReason> Reasons = new List<ScoreReason>();
    public static PcScore Of(IEnumerable<Finding> rows, long free, long total, long low)
    {
        var made = new PcScore();
        // Lo que solo conviene (una copia vieja, una pieza para cambiar) resta poco: la PC anda igual.
        foreach (Finding row in rows) if (row.State == "Mal" || row.State == "Mirar") made.Reasons.Add(new ScoreReason { Id = row.Id, Name = row.Name, Result = row.Result, Page = "Diagnóstico", Takes = row.Id == "antivirus" ? 25 : row.State == "Mal" ? 18 : row.Id == "copias" || row.Id == "mejorar" || row.Id == "efecto" ? 3 : 7 });
        if (total > 0 && (free < low || free < 0.1 * total)) made.Reasons.Add(new ScoreReason { Id = "disco", Name = "Disco del sistema", Result = "Quedan " + Data.Size(free) + " libres", Takes = free < low ? 15 : 8, Page = "Limpieza" });
        int score = made.Points = Math.Max(5, 100 - made.Reasons.Sum(one => one.Takes)); made.Reasons = made.Reasons.OrderByDescending(one => one.Takes).ThenBy(one => one.Name, StringComparer.CurrentCultureIgnoreCase).ToList();
        made.Text = score >= 90 ? "Tu PC está muy bien" : score >= 75 ? "Tu PC está bien" : score >= 55 ? "Hay cosas para mejorar" : "Necesita atención"; return made;
    }
}

// ---------------------------------------------------------------- Internet

public sealed class DnsServer { public string Name, Address; public bool Own; public double Ms = -1; }
public sealed class NetCut { public DateTime When; public int Seconds; public string Net = ""; }
public sealed class NetEvent { public DateTime When; public bool Back; public string Net = ""; }
public sealed class NetUse { public string Name = ""; public long Down, Up; public long Total { get { return Down + Up; } } }
public sealed class NetReport
{
    public bool Connected, Wifi; public NetProbe.Trip Near, Far; public List<DnsServer> Dns = new List<DnsServer>(); public string Advice = ""; public List<NetCut> Cuts = new List<NetCut>(); public List<NetUse> Use = new List<NetUse>();

    public static string AdviceOf(List<DnsServer> all)
    {
        DnsServer own = all.FindAll(one => one.Own && one.Ms >= 0).OrderBy(one => one.Ms).FirstOrDefault(), best = all.FindAll(one => !one.Own && one.Ms >= 0).OrderBy(one => one.Ms).FirstOrDefault();
        if (own == null && best != null) return "Tu DNS no contestó y " + best.Name + " sí: cambialo en la configuración de red de Windows o del módem.";
        // Menos de 20 ms no se nota al navegar.
        return own != null && best != null && own.Ms - best.Ms >= 20 ? best.Name + " (" + best.Address + ") responde " + Convert.ToInt32(own.Ms - best.Ms) + " ms antes que el tuyo: las páginas empezarían a abrir un poco antes." : "";
    }
    // Cortes de los últimos días. No cuenta cuando la PC se apagó, se durmió o recién prendía.
    public static List<NetCut> ReadCuts(int days)
    {
        var events = Journal.Read("Microsoft-Windows-NetworkProfile/Operational", "", new[] { 10000, 10001 }, days, 5000).ConvertAll(one => new NetEvent { When = one.When, Back = one.Id == 10000, Net = one.Data.Count > 0 ? one.Data[0] : "" });
        List<DateTime> power = Journal.Read("System", "Microsoft-Windows-Kernel-Power", new[] { 42, 107, 109, 506, 507 }, days, 5000).ConvertAll(one => one.When); power.AddRange(Journal.Read("System", "Microsoft-Windows-Kernel-General", new[] { 12, 13 }, days, 5000).ConvertAll(one => one.When)); return Select(events, power);
    }
    public static List<NetCut> Select(List<NetEvent> events, List<DateTime> power)
    {
        events = events.OrderBy(one => one.When).ToList(); var found = new List<NetCut>();
        foreach (NetEvent cut in events)
        {
            if (cut.Back) continue; NetEvent back = events.Find(one => one.Back && Programs.Same(one.Net, cut.Net) && one.When > cut.When);
            if (back == null || (back.When - cut.When).TotalMinutes > 30 || power.Exists(one => one >= cut.When.AddMinutes(-2) && one <= back.When.AddMinutes(1))) continue; found.Add(new NetCut { When = cut.When, Seconds = Convert.ToInt32((back.When - cut.When).TotalSeconds), Net = cut.Net });
        }
        return found;
    }
    // Lo que Windows contó por programa en las últimas 24 horas: lo mismo que muestra en Configuración › Uso de datos.
    public static List<NetUse> ReadUse(int hours)
    {
        const string home = "Windows.Networking"; const System.Reflection.BindingFlags open = System.Reflection.BindingFlags.Public | System.Reflection.BindingFlags.Static; Type info = VideoReader.Modern("Windows.Networking.Connectivity.NetworkInformation", home), one_ = VideoReader.Modern("Windows.Networking.Connectivity.AttributedNetworkUsage", home), states = VideoReader.Modern("Windows.Networking.Connectivity.NetworkUsageStates", home);
        object profile = info.GetMethod("GetInternetConnectionProfile", open).Invoke(null, null); if (profile == null) return new List<NetUse>();
        object list = VideoReader.Wait(profile.GetType().GetMethod("GetAttributedNetworkUsageAsync").Invoke(profile, new[] { (object)DateTimeOffset.Now.AddHours(-hours), DateTimeOffset.Now, Activator.CreateInstance(states) }), typeof(IReadOnlyList<>).MakeGenericType(one_)); var rows = new List<string[]>();
        foreach (object one in (IEnumerable)list) rows.Add(new[] { Convert.ToString(VideoReader.Get(one, "AttributionId")), Convert.ToString(VideoReader.Get(one, "AttributionName")), Convert.ToString(VideoReader.Get(one, "BytesReceived"), CultureInfo.InvariantCulture), Convert.ToString(VideoReader.Get(one, "BytesSent"), CultureInfo.InvariantCulture) }); return Join(rows);
    }
    // Cada renglón: identidad, nombre, bajó y subió.
    public static List<NetUse> Join(List<string[]> rows)
    {
        var groups = new Dictionary<string, NetUse>(StringComparer.CurrentCultureIgnoreCase);
        foreach (string[] row in rows)
        {
            Match file = Regex.Match(row[0] ?? "", @"\\([^\\]+)\.exe$", RegexOptions.IgnoreCase); string name = !string.IsNullOrEmpty(row[1]) ? row[1] : file.Success ? file.Groups[1].Value : string.IsNullOrEmpty(row[0]) || Programs.Like(row[0], "^system") ? "Windows" : row[0].Split('_', '!')[0]; NetUse one;
            if (!groups.TryGetValue(name, out one)) groups[name] = one = new NetUse { Name = name }; one.Down += long.Parse(row[2], CultureInfo.InvariantCulture); one.Up += long.Parse(row[3], CultureInfo.InvariantCulture);
        }
        return groups.Values.Where(one => one.Total >= 1048576).OrderByDescending(one => one.Total).Take(12).ToList();
    }
    private static bool Four(System.Net.IPAddress one) { return one.AddressFamily == AddressFamily.InterNetwork; }
    public static NetReport Read(Action<string> says)
    {
        Action<string> say = says ?? (text => { }); NetworkInterface link = null; string gate = null;
        foreach (NetworkInterface one in NetworkInterface.GetAllNetworkInterfaces()) { if (one.OperationalStatus != OperationalStatus.Up || one.NetworkInterfaceType == NetworkInterfaceType.Loopback) continue; GatewayIPAddressInformation way = one.GetIPProperties().GatewayAddresses.FirstOrDefault(x => Four(x.Address) && x.Address.ToString() != "0.0.0.0"); if (way != null) { link = one; gate = way.Address.ToString(); break; } }
        if (link == null) return new NetReport(); var made = new NetReport { Connected = true, Wifi = link.NetworkInterfaceType.ToString().StartsWith("Wireless") };
        say("Midiendo la conexión con el módem…"); made.Near = NetProbe.Ping(gate, 15, 60); say("Midiendo la conexión con internet…"); made.Far = NetProbe.Ping("1.1.1.1", 30, 100); say("Comparando servidores DNS…");
        List<string> own = link.GetIPProperties().DnsAddresses.Where(Four).Select(one => one.ToString()).Take(2).ToList(); foreach (string one in own) made.Dns.Add(new DnsServer { Name = "El tuyo", Address = one, Own = true });
        foreach (string[] one in new[] { new[] { "Cloudflare", "1.1.1.1" }, new[] { "Google", "8.8.8.8" }, new[] { "Quad9", "9.9.9.9" } }) if (!own.Contains(one[1])) made.Dns.Add(new DnsServer { Name = one[0], Address = one[1] });
        foreach (DnsServer server in made.Dns) { List<double> times = new[] { "www.wikipedia.org", "www.microsoft.com", "www.google.com", "github.com", "store.steampowered.com" }.Select(name => NetProbe.Dns(server.Address, name)).Where(ms => ms >= 0).OrderBy(ms => ms).ToList(); if (times.Count >= 3) server.Ms = times[times.Count / 2]; }
        say("Mirando qué programas usan la conexión…"); made.Advice = AdviceOf(made.Dns); made.Cuts = ReadCuts(7); try { made.Use = ReadUse(24); } catch (Exception) { } return made;
    }
    // Dónde está el problema, en una frase: estado y texto.
    public string[] Verdict()
    {
        if (!Connected) return new[] { "Mal", "No hay conexión a internet" }; if (Far.Lost == Far.Sent) return new[] { "Mal", "Internet no contesta" }; double loss = 100.0 * Far.Lost / Far.Sent;
        // Algunos módems no contestan nunca: ahí no se los puede culpar.
        if (Near.Lost < Near.Sent && (Near.Average > 20 || 100.0 * Near.Lost / Near.Sent >= 5)) return new[] { "Mirar", "El problema está en " + (Wifi ? "el wifi" : "el cable o el módem") + ": tarda " + Convert.ToInt32(Near.Average) + " ms en llegar al módem" };
        if (loss >= 3) return new[] { "Mirar", "Se pierde el " + Convert.ToInt32(loss) + " % de los datos: avisale a tu proveedor" };
        if (Far.Average > 100 || Far.Jitter > 30) return new[] { "Mirar", "Responde lento: " + Convert.ToInt32(Far.Average) + " ms, con saltos de " + Convert.ToInt32(Far.Jitter) + " ms" };
        return new[] { "Bien", "Responde en " + Convert.ToInt32(Far.Average) + " ms, sin perder datos" + (Cuts.Count > 0 ? ", con " + Cuts.Count + (Cuts.Count == 1 ? " corte" : " cortes") + " en 7 días" : "") };
    }
}

// Lo que Windows anotó en sus registros.
public static class Journal
{
    public sealed class Note { public string Source = ""; public int Id; public DateTime When; public List<string> Data = new List<string>(); }
    public static List<Note> Read(string log, string source, int[] ids, int days, int most)
    {
        var found = new List<Note>(); string ask = "*[System[" + (source.Length > 0 ? "Provider[@Name='" + source + "'] and " : "") + "(" + string.Join(" or ", ids.Select(one => "EventID=" + one)) + ") and TimeCreated[timediff(@SystemTime) <= " + (long)days * 86400000 + "]]]";
        try
        {
            using (var reader = new EventLogReader(new EventLogQuery(log, PathType.LogName, ask) { ReverseDirection = true })) for (EventRecord one = reader.ReadEvent(); one != null && found.Count < most; one = reader.ReadEvent()) using (one) if (one.TimeCreated.HasValue) found.Add(new Note { Source = one.ProviderName ?? source, Id = one.Id, When = one.TimeCreated.Value, Data = one.Properties.Select(x => Convert.ToString(x.Value, CultureInfo.InvariantCulture)).ToList() });
        }
        catch (Exception) { }
        return found;
    }
}

// ---------------------------------------------------------------- Placa de video

public sealed class VideoCard
{
    public string Name = "", Maker = "", Version = "", Page = ""; public int Days; public bool Basic, Old;
    public static List<VideoCard> Read()
    {
        return From(Read_.Ask("SELECT Name, PNPDeviceID, DriverVersion, DriverDate FROM Win32_VideoController", "Name", "PNPDeviceID", "DriverVersion", "DriverDate").ConvertAll(one => { DateTime date; string text = Read_.Text(one["DriverDate"]); return new KeyValuePair<string[], DateTime?>(new[] { Read_.Text(one["Name"]), Read_.Text(one["PNPDeviceID"]), Read_.Text(one["DriverVersion"]) }, text.Length >= 8 && DateTime.TryParseExact(text.Substring(0, 8), "yyyyMMdd", CultureInfo.InvariantCulture, DateTimeStyles.None, out date) ? date : (DateTime?)null); }));
    }
    // Cada una: nombre, identificador y versión del controlador, con su fecha.
    public static List<VideoCard> From(List<KeyValuePair<string[], DateTime?>> all)
    {
        var found = new List<VideoCard>();
        foreach (var one in all)
        {
            string id = one.Key[1], maker = Programs.Like(id, "VEN_10DE") ? "NVIDIA" : Programs.Like(id, "VEN_1002") ? "AMD" : Programs.Like(id, "VEN_8086") ? "Intel" : "";
            // Pantallas virtuales y escritorios remotos no cuentan.
            if (maker.Length == 0) continue; bool basic = Programs.Like(one.Key[0], "basic|básic|VGA"); int days = one.Value.HasValue ? Convert.ToInt32((DateTime.Now - one.Value.Value).TotalDays) : 0;
            found.Add(new VideoCard { Name = one.Key[0], Maker = maker, Version = one.Key[2], Days = days, Basic = basic, Old = basic || days > 365, Page = maker == "NVIDIA" ? "https://www.nvidia.com/es-la/drivers/" : maker == "AMD" ? "https://www.amd.com/es/support" : "https://www.intel.la/content/www/xl/es/download-center/home.html" });
        }
        return found;
    }
}

// ---------------------------------------------------------------- Pantallas azules y cuelgues

public sealed class Crash { public string Kind = "", Name = "", Text = ""; public DateTime When; public int Times = 1; }
public static class CrashBook
{
    // Código de la pantalla azul, en palabras simples. Los que no están en la lista se muestran con su número.
    private static readonly Dictionary<long, string> stops = new Dictionary<long, string> {
        { 0x0A, "Un controlador usó mal la memoria." },
        { 0x1A, "Hubo un error con la memoria RAM: conviene probarla." },
        { 0x1E, "Falló un controlador." },
        { 0x3B, "Falló un controlador o el propio Windows." },
        { 0x50, "Algo leyó memoria que no existe: puede ser la RAM o un controlador." },
        { 0x7B, "Windows no pudo leer el disco de arranque." },
        { 0x7E, "Falló un controlador al trabajar." },
        { 0x7F, "Error grave del procesador o la memoria: revisá el overclock y la temperatura." },
        { 0x9F, "Un aparato no supo dormirse o despertarse." },
        { 0xC2, "Un controlador manejó mal la memoria." },
        { 0xD1, "Un controlador usó mal la memoria, muchas veces el de red o el de video." },
        { 0xEF, "Se cerró una parte vital de Windows." },
        { 0xF4, "Se cerró una parte vital de Windows, a veces por el disco." },
        { 0x101, "Un núcleo del procesador dejó de responder: revisá el overclock." },
        { 0x116, "La placa de video dejó de responder." },
        { 0x117, "La placa de video tardó demasiado en responder." },
        { 0x119, "Falló el controlador de la placa de video." },
        { 0x124, "El equipo avisó una falla física: procesador, voltaje, temperatura u overclock." },
        { 0x133, "Un controlador tardó demasiado, seguido el del disco." },
        { 0x139, "Windows encontró datos dañados en la memoria." },
        { 0x154, "Falló la memoria guardada en el disco: revisá la salud del disco." },
        { 0xC000021AL, "Falló una parte vital de Windows." }
    };
    public static string Reason(long code) { string text; return stops.TryGetValue(code, out text) ? text : "Es un código poco común: buscalo en internet con ese número."; }
    private const string blue = "Microsoft-Windows-WER-SystemErrorReporting", power = "Microsoft-Windows-Kernel-Power", failed = "Application Error", hung = "Application Hang";
    public static List<Journal.Note> Events(int days)
    {
        List<Journal.Note> all = Journal.Read("System", blue, new[] { 1001 }, days, 300); all.AddRange(Journal.Read("System", power, new[] { 41 }, days, 300)); all.AddRange(Journal.Read("System", "Display", new[] { 4101 }, days, 300));
        all.AddRange(Journal.Read("Application", failed, new[] { 1000 }, days, 300)); all.AddRange(Journal.Read("Application", hung, new[] { 1002 }, days, 300)); return all;
    }
    private static string Part(Journal.Note one, int at) { return at < one.Data.Count ? one.Data[at] ?? "" : ""; }
    // Cada apagón deja varios anuncios: se junta lo que pasó en los mismos 5 minutos.
    public static List<Crash> Report(List<Journal.Note> events = null)
    {
        events = events ?? Events(30); var found = new List<Crash>(); Action<DateTime, long> stop = (when, code) => found.Add(new Crash { Kind = "Pantalla azul", When = when, Name = "Código 0x" + code.ToString("X"), Text = Reason(code) });
        foreach (Journal.Note one in events) if (one.Source == blue) { Match m = Regex.Match(string.Join(" ", one.Data), "0x([0-9a-fA-F]{8})"); stop(one.When, m.Success ? Convert.ToInt64(m.Groups[1].Value, 16) : 0); }
        foreach (Journal.Note one in events)
        {
            if (one.Source != power || found.Exists(x => x.Kind == "Pantalla azul" && Math.Abs((x.When - one.When).TotalMinutes) <= 5)) continue; long code; long.TryParse(Part(one, 0), out code);
            if (code != 0) stop(one.When, code); else found.Add(new Crash { Kind = "Se apagó de golpe", When = one.When, Name = "La PC", Text = "Se cortó sin apagarse bien: un corte de luz, el botón de apagado, la fuente o un cuelgue total." });
        }
        List<Journal.Note> video = events.FindAll(one => one.Source == "Display"); if (video.Count > 0) found.Add(new Crash { Kind = "Video", When = video.Max(one => one.When), Name = "Placa de video", Times = video.Count, Text = "El controlador de video se colgó y Windows lo reinició." });
        foreach (var group in events.Where(one => one.Source == failed || one.Source == hung).GroupBy(one => (one.Source + "|" + Part(one, 0)).ToLowerInvariant()))
        {
            Journal.Note first = group.First(); bool hang = first.Source == hung; string name = Part(first, 0); try { name = Path.GetFileNameWithoutExtension(name); } catch (ArgumentException) { }
            found.Add(new Crash { Kind = hang ? "No respondió" : "Se cerró", When = group.Max(one => one.When), Name = name, Times = group.Count(), Text = hang ? "Dejó de responder y Windows lo cerró." : Programs.Like(Part(first, 3), "^(nvwgf|nvoglv|nvd3d|atidx|amdxx|atio|igd)") ? "Se cerró por un error en el controlador de video." : "Se cerró solo por un error suyo." });
        }
        string[] order = { "Pantalla azul", "Se apagó de golpe", "Video", "Se cerró", "No respondió" }; return found.OrderBy(one => Array.IndexOf(order, one.Kind)).ThenByDescending(one => one.Times).ThenByDescending(one => one.When).ToList();
    }
}

// ---------------------------------------------------------------- Batería

public sealed class BatteryReport
{
    public int Health, Cycles; public long Design, Full;
    public static BatteryReport Read(string folder)
    {
        if (Read_.Ask("SELECT Name FROM Win32_Battery", "Name").Count == 0) return null; string file = Path.Combine(folder, "bateria.xml");
        try { AppRules.Launch("powercfg.exe", "/batteryreport /XML /OUTPUT \"" + file + "\""); return Of(File.ReadAllText(file)); } catch (Exception) { return null; } finally { try { File.Delete(file); } catch (Exception) { } }
    }
    public static BatteryReport Of(string xml)
    {
        Match one = Regex.Match(xml, @"<Batteries>.*?<Battery>(.*?)</Battery>", RegexOptions.Singleline); if (!one.Success) return null;
        Func<string, long> value = name => { Match part = Regex.Match(one.Groups[1].Value, "<" + name + @">\s*(\d+)\s*<"); return part.Success ? long.Parse(part.Groups[1].Value, CultureInfo.InvariantCulture) : 0; }; long design = value("DesignCapacity"), full = value("FullChargeCapacity"); if (design <= 0 || full <= 0) return null;
        // Una batería nueva puede guardar un poco más de lo que dice la etiqueta.
        return new BatteryReport { Health = Convert.ToInt32(Math.Min(100, Math.Round(100.0 * full / design))), Design = design, Full = full, Cycles = (int)value("CycleCount") };
    }
}

// ---------------------------------------------------------------- FPS: con y sin modo juego

public sealed class FpsTest { public string Name = ""; public DateTime Date; public double Without, With, LowWithout, LowWith; }
public sealed class FpsNote { public bool Measured; public int Without, With, Gain; public string Text; }
public static class FpsBook
{
    private static string File_(string folder) { return Path.Combine(folder, "fps.json"); }
    public static Hashtable Read(string folder) { return Data.Read(File_(folder)); }
    private static FpsTest Test(Hashtable one) { return new FpsTest { Name = Read_.Text(one["Nombre"]), Date = Read_.When(one["Fecha"]), Without = Read_.Number(one["Sin"]), With = Read_.Number(one["Con"]), LowWithout = Read_.Number(one["SinBajo"]), LowWith = Read_.Number(one["ConBajo"]) }; }
    public static List<FpsTest> Tests(Hashtable saved) { return Read_.Tables(saved["Pruebas"]).Select(Test).OrderByDescending(one => one.Date).ToList(); }
    // 1 si el modo juego ayudó, -1 si anduvo peor, 0 si no se nota.
    public static int Verdict(FpsTest one) { double gain = 100 * (one.With - one.Without) / Math.Max(1, one.Without), low = 100 * (one.LowWith - one.LowWithout) / Math.Max(1, one.LowWithout); return gain >= 3 || low >= 5 ? 1 : gain <= -3 || low <= -5 ? -1 : 0; }
    // Según la última medición de ese juego: si anduvo peor con el modo juego, ahí no se usa. Una medición nueva lo cambia.
    public static bool Worse(string folder, string name) { FpsTest last = Tests(Read(folder)).Find(one => Programs.Same(one.Name, name)); return last != null && Verdict(last) < 0; }
    // Menos de 3 % de diferencia entra en lo que varía una partida de un momento a otro: no se vende como mejora.
    public static string Say(FpsTest one)
    {
        int verdict = Verdict(one); return one.Name + ": " + Convert.ToInt32(one.Without) + " FPS sin modo juego y " + Convert.ToInt32(one.With) + " con él. En los peores momentos, " + Convert.ToInt32(one.LowWithout) + " y " + Convert.ToInt32(one.LowWith) + "." + (verdict > 0 ? " El modo juego ayuda." : verdict < 0 ? " Con el modo juego anduvo peor, así que en este juego no lo uso. Para probar otra vez, medilo desde Diagnóstico." : " No cambia nada que se note: en este juego, los demás programas no molestaban.");
    }
    private static int Tries(Hashtable saved, string name) { var all = saved["Intentos"] as Hashtable; return all == null ? 0 : Read_.Int(all[name]); }
    // Con y sin modo juego en ese juego: la última medición o por qué todavía no hay.
    public static FpsNote Note(string name, Hashtable saved, Hashtable settings, bool asks)
    {
        FpsTest test = Tests(saved).Find(one => Programs.Same(one.Name, name)); var misses = saved["Motivos"] as Hashtable; var miss = misses == null ? null : misses[name] as Hashtable; string why = miss == null ? "" : Read_.Text(miss["Motivo"]);
        string text = test != null ? Say(test) : miss != null && Tries(saved, name) >= 3 ? why + " Probé tres veces y no insisto: medilo desde Diagnóstico, «FPS antes y después»." : miss != null ? why + " La próxima vez que lo juegues lo mido otra vez."
            : !Read_.Yes(settings["ModoJuego"]) ? "Se compara solo con el modo juego activado." : !Read_.Yes(settings["MedirFps"]) ? "Apagaste «Medir y mejorar los juegos solo»." : asks ? "Windows pide permiso para contar las imágenes: medilo desde Diagnóstico, «FPS antes y después»." : "Lo comparo solo la próxima vez que lo juegues. Hacen falta unos seis minutos sin cambiar de ventana.";
        return new FpsNote { Measured = test != null, Without = test == null ? 0 : Convert.ToInt32(test.Without), With = test == null ? 0 : Convert.ToInt32(test.With), Gain = test == null ? 0 : Convert.ToInt32(100 * (test.With - test.Without) / Math.Max(1, test.Without)), Text = text };
    }
    // ¿Toca medir solo este juego? Una vez por mes cada uno, y si no sale en tres partidas no se insiste.
    // Nunca si Windows va a mostrar el cartel de permiso: sacaría a la persona de la partida.
    public static bool Due(string folder, string name, Hashtable settings) { if (!Read_.Yes(settings["MedirFps"])) return false; Hashtable saved = Read(folder); return Tries(saved, name) < 3 && !Tests(saved).Exists(one => Programs.Same(one.Name, name) && (DateTime.Now - one.Date).TotalDays < 30) && !Raised.Prompts(); }
    private static Hashtable Part(Hashtable all, string name) { var part = all[name] as Hashtable; if (part == null) all[name] = part = new Hashtable(StringComparer.CurrentCultureIgnoreCase); return part; }
    private static void Change(string folder, Action<Hashtable> with) { Data.Update(File_(folder), old => { var all = old as Hashtable ?? new Hashtable(StringComparer.CurrentCultureIgnoreCase); with(all); return all; }); }
    public static void Try(string folder, string name) { Change(folder, all => { Hashtable part = Part(all, "Intentos"); part[name] = 1 + Read_.Int(part[name]); }); }
    // Por qué no salió la comparación. Devuelve cuántas veces se probó: a la tercera no se insiste, y ahí se avisa.
    public static int Miss(string folder, string name, string why) { int tries = 0; Change(folder, all => { Part(all, "Motivos")[name] = new Hashtable { { "Fecha", DateTime.Now.ToString("o") }, { "Motivo", why } }; tries = Tries(all, name); }); return tries; }
    // Los tramos sin y con modo juego de una misma partida. Nada si salieron muy pocas imágenes para comparar.
    public static FpsTest Save(string folder, string name, DateTime[] frames, List<KeyValuePair<bool, DateTime[]>> parts)
    {
        Func<bool, FrameTrace.Result> measure = on => { var mine = parts.FindAll(one => one.Key == on); return FrameTrace.Measure(frames, mine.ConvertAll(one => one.Value[0]).ToArray(), mine.ConvertAll(one => one.Value[1]).ToArray()); };
        FrameTrace.Result off = measure(false), with = measure(true); if (off.Frames < 60 || with.Frames < 60) return null;
        var entry = new Hashtable(StringComparer.CurrentCultureIgnoreCase) { { "Fecha", DateTime.Now.ToString("o") }, { "Nombre", name }, { "Sin", Math.Round(off.Average, 1) }, { "Con", Math.Round(with.Average, 1) }, { "SinBajo", Math.Round(off.Low, 1) }, { "ConBajo", Math.Round(with.Low, 1) } };
        Change(folder, all => { List<Hashtable> list = Read_.Tables(all["Pruebas"]); list.Add(entry); all["Pruebas"] = Read_.Last(list, 30).ToArray<object>(); foreach (string part in new[] { "Intentos", "Motivos" }) if (all[part] is Hashtable) ((Hashtable)all[part]).Remove(name); }); return Test(entry);
    }
}

// ---------------------------------------------------------------- Historial por juego

public sealed class GameTrend
{
    public string Verdict; public int? Change, Rise, Before, Now;
    // ¿Anda peor que antes? Las tres últimas partidas contra las de antes, por la mediana. Una sola partida mala no alcanza para decirlo.
    public static GameTrend Of(List<Hashtable> sessions)
    {
        List<Hashtable> longs = sessions.FindAll(one => Read_.Int(one["Minutos"]) >= 10).OrderBy(one => Read_.When(one["Fecha"])).ToList(); var made = new GameTrend();
        Func<string, double[]> compare = name => { List<double> values = longs.Select(one => Read_.Number(one[name])).Where(one => one > 0).ToList(); return values.Count < 6 ? null : new[] { Read_.Middle(Read_.Last(values, 3)), Read_.Middle(Read_.Last(values.GetRange(0, Math.Min(10, values.Count - 3)), 10)) }; };
        double[] fps = compare("Fps"), heat = compare("Grados"); if (fps != null) { made.Change = Convert.ToInt32(100 * (fps[0] - fps[1]) / fps[1]); made.Now = Convert.ToInt32(fps[0]); made.Before = Convert.ToInt32(fps[1]); } if (heat != null) made.Rise = Convert.ToInt32(heat[0] - heat[1]);
        made.Verdict = fps == null && heat == null ? "Falta" : made.Change <= -12 || made.Rise >= 6 ? "Peor" : made.Change >= 12 ? "Mejor" : "Igual"; return made;
    }
    public string Say()
    {
        if (Verdict == "Mejor") return "subió de " + Before + " a " + Now + " FPS"; if (Verdict == "Igual") return "anda como siempre"; if (Verdict != "Peor") return "faltan partidas para comparar";
        var parts = new List<string>(); if (Change <= -12) parts.Add("bajó de " + Before + " a " + Now + " FPS"); if (Rise >= 6) parts.Add("calienta " + Rise + " °C más que antes"); return string.Join("; ", parts);
    }
}
public sealed class GameHistory
{
    public string Name = "", Folder = "", Text = ""; public int Minutes, Sessions; public DateTime Last; public int? Fps, Low, Degrees; public GameTrend Trend; public FpsNote Mode;
    public static Hashtable Log(string folder, Hashtable settings)
    {
        Hashtable log = Data.Read(Path.Combine(folder, "partidas.json")); List<string> mine = Memory_.Texts(settings, "JuegosSi"); var keys = new List<object>(); foreach (object key in log.Keys) keys.Add(key);
        foreach (object key in keys) { var one = log[key] as Hashtable; string path = one == null ? "" : Read_.Text(one["Ruta"]); if (path.Length > 0 && !mine.Exists(x => Programs.Same(x, path)) && Programs.Like(Path.GetFileNameWithoutExtension(path), Programs.NotGames)) log.Remove(key); } return log;
    }
    public static List<GameHistory> Read(string folder)
    {
        Hashtable settings = Options.Read(folder), log = Log(folder, settings), compared = FpsBook.Read(folder); bool asks = Raised.Prompts(); var found = new List<GameHistory>();
        foreach (DictionaryEntry pair in log)
        {
            var entry = pair.Value as Hashtable; if (entry == null || Read_.Text(entry["Nombre"]).Length == 0) continue; List<Hashtable> all = Read_.Tables(entry["Partidas"]), last = Read_.Last(all, 10), fps = last.FindAll(one => Read_.Int(one["Fps"]) > 0), heat = last.FindAll(one => Read_.Int(one["Grados"]) > 0);
            var one_ = new GameHistory { Name = Read_.Text(entry["Nombre"]), Folder = (string)pair.Key, Minutes = Read_.Int(entry["Minutos"]), Sessions = all.Count, Last = Read_.When(entry["Ultima"]), Trend = GameTrend.Of(all) }; one_.Text = one_.Trend.Say(); one_.Mode = FpsBook.Note(one_.Name, compared, settings, asks);
            if (fps.Count > 0) { one_.Fps = Convert.ToInt32(fps.Average(one => Read_.Int(one["Fps"]))); one_.Low = fps.Min(one => Read_.Int(one["Bajo"])); } if (heat.Count > 0) one_.Degrees = Convert.ToInt32(heat.Average(one => Read_.Int(one["Grados"]))); found.Add(one_);
        }
        return found.OrderByDescending(one => one.Last).ToList();
    }
}

// ---------------------------------------------------------------- Volver todo como estaba

public sealed class RestoreItem { public string Kind, Id, Name, Date = ""; }
// Los cambios hechos en el mismo rato.
public sealed class RestoreSession { public DateTime Date; public List<RestoreItem> Items = new List<RestoreItem>(); }
public sealed class RestoreResult { public string Name = "", Why = ""; }
public static class Restorer
{
    private static readonly string[][] alone = { new[] { "OptimizarSolo", "Optimizar solo" }, new[] { "DormirFondo", "Dormir lo que no uso" }, new[] { "ModoJuego", "Modo juego" }, new[] { "EscalonarSolo", "Escalonar solo" } };
    private static List<StartupEntry> Startups(Hashtable settings) { return Read_.Tables(settings["ArranqueApagado"]).ConvertAll(one => new StartupEntry { Kind = Read_.Text(one["Tipo"]), Path = Read_.Text(one["Ruta"]), Value = Read_.Text(one["Valor"]), Name = Read_.Text(one["Nombre"]), Admin = Read_.Yes(one["Admin"]) }); }
    public static List<RestoreItem> Find(string folder)
    {
        Hashtable settings = Options.Read(folder); var found = new List<RestoreItem>(); var tweaker = new Tweaker(folder);
        foreach (TweakChange one in tweaker.Changes()) if (one.Values.Exists(tweaker.Kept)) found.Add(new RestoreItem { Kind = "Ajuste de Windows", Id = one.Id, Name = one.Name, Date = one.Date });
        foreach (OffProgram one in new Launchers(folder).Off()) found.Add(new RestoreItem { Kind = "Proceso quitado", Id = one.Id, Name = one.Name, Date = one.Date });
        foreach (Hashtable one in Read_.Tables(settings["ArranqueApagado"])) found.Add(new RestoreItem { Kind = "Arranque apagado", Id = one["Tipo"] + "|" + one["Ruta"] + "|" + one["Valor"], Name = Read_.Text(one["Nombre"]), Date = Read_.Text(one["Fecha"]) });
        foreach (Hashtable one in UploadLimits.Saved(settings)) found.Add(new RestoreItem { Kind = "Límite de subida", Id = "subida|" + one["Ruta"], Name = Read_.Text(one["Nombre"]) });
        foreach (string[] one in alone) if (Read_.Yes(settings[one[0]])) found.Add(new RestoreItem { Kind = "Trabajo automático", Id = one[0], Name = one[1] }); return found;
    }
    // Los cambios con fecha, agrupados: con más de diez minutos sin cambiar nada empieza otra sesión. De la última a la primera.
    public static List<RestoreSession> Sessions(List<RestoreItem> items)
    {
        var made = new List<RestoreSession>(); DateTime last = DateTime.MinValue; foreach (RestoreItem one in items.Where(x => Read_.When(x.Date) > DateTime.MinValue).OrderBy(x => Read_.When(x.Date))) { DateTime at = Read_.When(one.Date); if (made.Count == 0 || (at - last).TotalMinutes > 10) made.Add(new RestoreSession { Date = at }); made[made.Count - 1].Items.Add(one); last = at; }
        made.Reverse(); return made;
    }
    // Los que se pueden deshacer de una lista de cambios.
    public static List<RestoreItem> Of(List<RestoreItem> all, List<DatedChange> changes) { return all.FindAll(one => changes.Exists(x => x.Name == one.Name && Math.Abs((Read_.When(one.Date) - x.Date).TotalSeconds) < 2)); }
    // Ajustes míos que después cambió otro: vos, otro programa o Windows. No se tocan.
    public static List<string> Later(string folder) { var tweaker = new Tweaker(folder); return tweaker.Changes().FindAll(one => one.Values.Count > 0 && !one.Values.Exists(tweaker.Kept)).ConvertAll(one => one.Name); }
    // Solo lo elegido. Lo demás queda como está.
    public static List<RestoreResult> Some(string folder, List<RestoreItem> picks, Action stop, Action<string> says)
    {
        var done = new List<RestoreResult>(); Func<string, List<string>> ids = kind => picks.FindAll(one => one.Kind == kind).ConvertAll(one => one.Id);
        foreach (string one in ids("Trabajo automático")) { Options.Put(folder, one, false); if (one == "ModoJuego" && stop != null) stop(); done.Add(new RestoreResult { Name = one }); }
        List<string> tweaks = ids("Ajuste de Windows"), off = ids("Proceso quitado"), starts = ids("Arranque apagado"), limits = ids("Límite de subida");
        if (tweaks.Count > 0) { foreach (TweakResult one in new Tweaker(folder).Undo(tweaks, says)) done.Add(new RestoreResult { Name = one.Name, Why = one.Why }); new Memory_(folder).Reject(tweaks); }
        if (off.Count > 0) foreach (OffResult one in new Launchers(folder).TurnOn(off, says)) done.Add(new RestoreResult { Name = one.Name, Why = one.Why });
        if (limits.Count > 0) done.Add(new RestoreResult { Name = "Límite de subida", Why = UploadLimits.Drop(folder, limits.ConvertAll(one => one.Substring(one.IndexOf('|') + 1))) });
        List<StartupEntry> items = Startups(Options.Read(folder)).FindAll(one => starts.Contains(one.Kind + "|" + one.Path + "|" + one.Value)); if (items.Count == 0) return done; if (says != null) says("Volviendo a encender el arranque…");
        string[] errors = Startup.Switch(folder, items, true); for (int i = 0; i < items.Count; i++) done.Add(new RestoreResult { Name = items[i].Name, Why = errors[i] ?? "" }); return done;
    }
    // stop: termina el modo juego, si estaba puesto.
    public static List<RestoreResult> Run(string folder, Action stop, Action<string> says)
    {
        // Primero lo automático: si no, volvería a cambiar lo mismo.
        var done = new List<RestoreResult>(); Hashtable settings = Options.Read(folder); foreach (string[] one in alone) if (Read_.Yes(settings[one[0]])) { Options.Put(folder, one[0], false); done.Add(new RestoreResult { Name = one[0] }); } if (stop != null) stop();
        var tweaker = new Tweaker(folder); List<string> tweaks = tweaker.Changes().ConvertAll(one => one.Id); if (tweaks.Count > 0) { foreach (TweakResult one in tweaker.Undo(tweaks, says)) done.Add(new RestoreResult { Name = one.Name, Why = one.Why }); new Memory_(folder).Reject(tweaks); }
        var launchers = new Launchers(folder); List<string> off = launchers.Off().ConvertAll(one => one.Id); if (off.Count > 0) foreach (OffResult one in launchers.TurnOn(off, says)) done.Add(new RestoreResult { Name = one.Name, Why = one.Why });
        if (UploadLimits.Saved(Options.Read(folder)).Count > 0) done.Add(new RestoreResult { Name = "Límite de subida", Why = UploadLimits.Clear(folder) });
        List<StartupEntry> items = Startups(Options.Read(folder)); if (items.Count == 0) return done; if (says != null) says("Volviendo a encender el arranque…");
        string[] errors = Startup.Switch(folder, items, true); for (int i = 0; i < items.Count; i++) done.Add(new RestoreResult { Name = items[i].Name, Why = errors[i] ?? "" }); return done;
    }
}

// ---------------------------------------------------------------- Lo que Windows vuelve a cambiar al actualizarse

public sealed class WindowsDrift
{
    public DateTime? Date; public List<TweakState> Tweaks = new List<TweakState>();
    private static string File_(string folder) { return Path.Combine(folder, "windows.json"); }
    public static string Build() { using (RegistryKey key = Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\Windows NT\CurrentVersion")) return key.GetValue("CurrentBuild") + "." + key.GetValue("UBR"); }
    // Ajustes puestos por la app que ya no están como los dejó.
    private static List<string> Drifted(string folder) { var tweaker = new Tweaker(folder); return tweaker.Changes().FindAll(one => one.Values.Exists(x => !tweaker.Kept(x))).ConvertAll(one => one.Id); }
    private static bool In(List<string> some, string id) { return some.Exists(one => Programs.Same(one, id)); }
    // Mientras Windows sigue igual, lo distinto lo cambiaste vos y se respeta. Si justo después de una actualización aparece algo más distinto, fue Windows.
    // Devuelve cuántos nuevos hay, una sola vez, para avisar; queda anotado hasta que lo resuelvas.
    public static int Watch(string folder, string build = null)
    {
        build = build ?? Build(); Hashtable saved = Data.Read(File_(folder)); List<string> now = Drifted(folder), waiting = Memory_.Texts(saved, "Pendientes"), before = Memory_.Texts(saved, "Distintos"); string old = Read_.Text(saved["Compilacion"]);
        if (old.Length == 0) { Write(folder, new Hashtable { { "Compilacion", build }, { "Distintos", now.ToArray<object>() } }); return 0; }
        if (Programs.Same(old, build)) { List<string> pending = waiting.FindAll(one => In(now, one)); if (string.Join("|", before) != string.Join("|", now) || pending.Count != waiting.Count) { saved["Distintos"] = now.ToArray<object>(); saved["Pendientes"] = pending.ToArray<object>(); Write(folder, saved); } return 0; }
        // Defender, las actualizaciones y el núcleo no entran: bajar la seguridad se decide a mano cada vez.
        List<string> changed = now.Count == 0 ? now : now.FindAll(id => !In(before, id) || In(waiting, id)); if (changed.Count > 0) { List<string> known = new Tweaker(folder).States().ConvertAll(one => one.Id); changed = changed.FindAll(id => In(known, id)); }
        Write(folder, new Hashtable { { "Compilacion", build }, { "Distintos", now.ToArray<object>() }, { "Pendientes", changed.ToArray<object>() }, { "Fecha", DateTime.Now.ToString("o") } }); return changed.Count;
    }
    private static void Write(string folder, Hashtable value) { Data.Update(File_(folder), old => value); }
    public static WindowsDrift Read(string folder)
    {
        Hashtable saved = Data.Read(File_(folder)); List<string> ids = Memory_.Texts(saved, "Pendientes"), drifted = ids.Count > 0 ? Drifted(folder) : ids; DateTime when = Read_.When(saved["Fecha"]); var made = new WindowsDrift { Date = when > DateTime.MinValue ? when : (DateTime?)null };
        if (drifted.Count > 0) made.Tweaks = new Tweaker(folder).States(null, ids).FindAll(one => In(ids, one.Id) && In(drifted, one.Id) && one.Pending.Count > 0); return made;
    }
    public static void Clear(string folder) { Hashtable saved = Data.Read(File_(folder)); saved["Pendientes"] = new object[0]; Write(folder, saved); }
}

// ---------------------------------------------------------------- Memoria que crece sin parar

public sealed class Leaking
{
    public string Process = "", Name = "", Path = ""; public long Before, Now; public int Hours; public bool Closable;
    public static List<Leaking> Read() { return LeakWatch.Current().Select(one => new Leaking { Process = one.Name, Name = Programs.Title(one.Path, one.Name), Path = one.Path ?? "", Before = one.From, Now = one.Now, Hours = one.Hours, Closable = !string.IsNullOrEmpty(one.Path) && !Programs.OfWindows(one.Path) }).ToList(); }
    // Lo cierra como si tocaras la X y lo vuelve a abrir. Si tiene algo sin guardar, pregunta y queda abierto. Vacío si salió bien.
    public string Restart(string folder, Action<string> says)
    {
        if (!Closable) return "es de Windows: reiniciá la PC"; AppDoor door = AppDoor.Close(new CacheEntry { Name = Name, Process = "^" + Regex.Escape(Process) + "$" }, says); if (!door.Closed) { door.Back.Clear(); door.Open(null); return door.Why; }
        bool back = door.Open(says); Records.Log(folder, "Programa reiniciado", Name, 0, "su memoria no paraba de crecer"); return back ? "" : "lo cerré, pero no se volvió a abrir solo";
    }
}

// ---------------------------------------------------------------- Potencia aproximada de placas y procesadores

public sealed class Piece { public string Name; public int Points; }
// Puntos de rendimiento, redondeados: sirven para ordenar, no para comparar al detalle.
public static class Power
{
    private const string cardList = "gt710=650 gt730=800 gt1030=2500 gtx460=2600 gtx550ti=1600 gtx560=3000 gtx570=3600 gtx580=4300 gtx650=1800 gtx650ti=2600 gtx660=4000 gtx660ti=4500 gtx670=5300 gtx680=5600 gtx750=3300 gtx750ti=3900 gtx760=4800 gtx770=6000 gtx780=8000 gtx780ti=9200 gtx950=5400 gtx960=6000 gtx970=9600 gtx980=11200 gtx980ti=13800 gtx1050=5000 gtx1050ti=6300 gtx1060=9900 gtx1070=13500 gtx1070ti=14500 gtx1080=15400 gtx1080ti=18300 gtx1630=4700 gtx1650=7800 gtx1650super=10000 gtx1660=11700 gtx1660super=12700 gtx1660ti=12900 rtx2050=8000 rtx2060=14000 rtx2060super=16400 rtx2070=16000 rtx2070super=18100 rtx2080=18700 rtx2080super=19500 rtx2080ti=21800 rtx3050=12800 rtx3060=17000 rtx3060ti=20400 rtx3070=22300 rtx3070ti=23500 rtx3080=25100 rtx3080ti=27000 rtx3090=26800 rtx3090ti=29500 rtx4050=17500 rtx4060=19700 rtx4060ti=22700 rtx4070=26900 rtx4070super=30000 rtx4070ti=31700 rtx4070tisuper=32000 rtx4080=34600 rtx4080super=34500 rtx4090=38400 rtx5050=17000 rtx5060=20900 rtx5060ti=22700 rtx5070=28700 rtx5070ti=32700 rtx5080=36000 rtx5090=39500 hd7750=1600 hd7770=2100 hd7850=3900 hd7870=4500 hd7950=4600 hd7970=5400 r7260x=3100 r7360=3200 r7370=4300 r9270=4500 r9270x=4900 r9280=5300 r9280x=6000 r9290=8000 r9290x=8500 r9380=6100 r9380x=6400 r9390=8700 r9390x=9200 rx460=4100 rx470=7900 rx480=8700 rx550=2700 rx560=3700 rx570=7000 rx580=8900 rx590=9500 vega56=13300 vega64=14500 vega8=1900 vega11=2200 rx5500xt=9000 rx5600xt=13800 rx5700=14700 rx5700xt=16900 rx6400=7600 rx6500xt=9300 rx6600=14800 rx6600xt=16200 rx6650xt=17000 rx6700=17000 rx6700xt=19700 rx6750xt=20500 rx6800=22300 rx6800xt=25200 rx6900xt=27000 rx6950xt=28300 rx7600=16800 rx7600xt=17300 rx7700xt=21000 rx7800xt=23500 rx7900gre=26500 rx7900xt=28500 rx7900xtx=31000 rx9060xt=20500 rx9070=26500 rx9070xt=27000 radeon680m=5500 radeon780m=6600 arca380=6300 arca580=11500 arca750=13000 arca770=13900 arcb570=14000 arcb580=15600 hd4000=400 hd4600=650 hd520=850 hd530=950 hd620=950 hd630=1250 uhd620=1100 uhd630=1250 uhd770=1700 uhd=1200 iris=2700 radeongraphics=2400";
    // Por gama y generación.
    private const string intelList = "3-1=1800 3-2=1900 3-3=2300 3-4=3400 3-5=3400 3-6=4200 3-7=4300 3-8=6200 3-9=6700 3-10=8800 3-11=9000 3-12=14000 3-13=14700 3-14=15500 5-1=2500 5-2=4000 5-3=4700 5-4=5300 5-5=5400 5-6=6200 5-7=6500 5-8=9300 5-9=9600 5-10=12300 5-11=17000 5-12=19500 5-13=25000 5-14=26000 7-1=3000 7-2=5300 7-3=6400 7-4=7200 7-5=7600 7-6=8000 7-7=8600 7-8=13000 7-9=14500 7-10=17000 7-11=21000 7-12=31000 7-13=38000 7-14=43000 9-9=18500 9-10=22500 9-11=25000 9-12=41000 9-13=55000 9-14=57000", ryzenList = "3-1=6900 3-2=7300 3-3=11700 3-4=11000 3-5=13000 3-7=15000 3-8=17000 5-1=12500 5-2=13200 5-3=17800 5-4=16000 5-5=21900 5-7=27000 5-8=25000 5-9=30000 7-1=15300 7-2=17500 7-3=23000 7-4=20000 7-5=28000 7-7=35500 7-8=31000 7-9=37000 9-3=35000 9-5=42000 9-7=58000 9-9=60000";
    private static readonly Dictionary<string, int> cards = Table(cardList), intel = Table(intelList), ryzen = Table(ryzenList);
    private static Dictionary<string, int> Table(string text) { var made = new Dictionary<string, int>(); foreach (string one in text.Split(' ')) { string[] pair = one.Split('='); made[pair[0]] = int.Parse(pair[1], CultureInfo.InvariantCulture); } return made; }

    // Todas las placas que nombra un texto, con sus puntos.
    public static List<Piece> Cards(string text)
    {
        text = Regex.Replace(text ?? "", @"[®™©]|\(R\)|\(TM\)", "", RegexOptions.IgnoreCase).ToLowerInvariant(); var found = new List<Piece>(); Action<string, double> add = (key, factor) => { int points; if (cards.TryGetValue(key, out points)) found.Add(new Piece { Name = key, Points = Convert.ToInt32(points * factor) }); }; double laptop = Regex.IsMatch(text, "laptop|mobile|notebook|max-q") ? 0.8 : 1;
        foreach (Match m in Regex.Matches(text, @"\b(gtx|rtx|gt)\s*-?(\d{3,4})(?:\s*(ti super|ti|super)\b|(m)\b)?")) add(m.Groups[1].Value + m.Groups[2].Value + m.Groups[3].Value.Replace(" ", ""), m.Groups[4].Success ? 0.5 : laptop);
        foreach (Match m in Regex.Matches(text, @"\brx\s*-?(\d{3,4})\s*(xtx|xt|gre)?\b")) add("rx" + m.Groups[1].Value + m.Groups[2].Value, laptop); foreach (Match m in Regex.Matches(text, @"\bvega\s*(56|64|8|11)\b")) add("vega" + m.Groups[1].Value, 1);
        foreach (Match m in Regex.Matches(text, @"\br([79])\s*-?(\d{3})(x)?\b")) add("r" + m.Groups[1].Value + m.Groups[2].Value + m.Groups[3].Value, 1); foreach (Match m in Regex.Matches(text, @"\bhd\s*(7\d{3})\b")) add("hd" + m.Groups[1].Value, 1);
        foreach (Match m in Regex.Matches(text, @"\barc\s*([ab]\d{3})(m)?\b")) add("arc" + m.Groups[1].Value, m.Groups[2].Success ? 0.8 : 1); foreach (Match m in Regex.Matches(text, @"\b(u?hd)\s*(?:graphics)?\s*(4000|4600|520|530|620|630|770)\b")) add(m.Groups[1].Value + m.Groups[2].Value, 1);
        if (found.Count == 0) { Match m = Regex.Match(text, @"\b(680m|780m)\b"); if (m.Success) add("radeon" + m.Groups[1].Value, 1); else if (Regex.IsMatch(text, @"\biris\b")) add("iris", 1); else if (Regex.IsMatch(text, @"\buhd\b")) add("uhd", 1); else if (Regex.IsMatch(text, @"^\s*(amd\s+)?radeon\s+graphics")) add("radeongraphics", 1); }
        return found;
    }
    public static List<Piece> Processors(string text)
    {
        text = Regex.Replace(text ?? "", @"[®™©]|\(R\)|\(TM\)", " ", RegexOptions.IgnoreCase).ToLowerInvariant(); var found = new List<Piece>(); int points;
        foreach (Match m in Regex.Matches(text, @"\bi([3579])[\s-]*(\d{3,5})([a-z]\w*)?"))
        {
            // i5-1135G7 y i7-1260P son de la 11 y la 12, no de la 1.
            string number = m.Groups[2].Value, tail = m.Groups[3].Value, age = number.Length == 3 ? "1" : number.Length == 5 || Regex.IsMatch(number, "^1[0-4]") ? number.Substring(0, 2) : number.Substring(0, 1);
            if (intel.TryGetValue(m.Groups[1].Value + "-" + int.Parse(age), out points)) found.Add(new Piece { Name = "i" + m.Groups[1].Value + "-" + number + tail.ToUpper(), Points = Convert.ToInt32(points * (Regex.IsMatch(tail, "^[uyg]") ? 0.6 : Regex.IsMatch(tail, "^[hpm]") ? 0.85 : 1)) });
        }
        foreach (Match m in Regex.Matches(text, @"\bryzen\s*(?:threadripper|([3579]))[\s-]*(?:pro\s*)?(\d)(\d{3})([a-z]\w*)?")) { points = 30000; if (m.Groups[1].Success && !ryzen.TryGetValue(m.Groups[1].Value + "-" + m.Groups[2].Value, out points)) continue; found.Add(new Piece { Name = "Ryzen " + m.Groups[1].Value + " " + m.Groups[2].Value + m.Groups[3].Value + m.Groups[4].Value.ToUpper(), Points = Convert.ToInt32(points * (m.Groups[4].Value.StartsWith("u") ? 0.7 : 1)) }); }
        foreach (Match m in Regex.Matches(text, @"\bfx[\s-]*([4689])\d{3}")) { string kind = m.Groups[1].Value; found.Add(new Piece { Name = m.Value.ToUpper(), Points = kind == "4" ? 3000 : kind == "6" ? 4200 : kind == "8" ? 5900 : 6500 }); }
        foreach (Match m in Regex.Matches(text, @"\bultra\s*([579])\s*(?:processor\s*)?(\d{3})([a-z]*)")) { string kind = m.Groups[1].Value; found.Add(new Piece { Name = "Core Ultra " + kind + " " + m.Groups[2].Value, Points = Convert.ToInt32((kind == "5" ? 40000 : kind == "7" ? 52000 : 60000) * (m.Groups[3].Value.StartsWith("k") ? 1 : 0.55)) }); }
        if (Regex.IsMatch(text, @"\bcore\s*2\s*quad")) found.Add(new Piece { Name = "Core 2 Quad", Points = 2300 }); else if (Regex.IsMatch(text, @"\bcore\s*2\s*duo")) found.Add(new Piece { Name = "Core 2 Duo", Points = 1200 }); return found;
    }
}

public sealed class Hardware
{
    public string Processor = "", Card = ""; public int ProcessorPoints, CardPoints, Ram, Modules, Slots, Windows; public long Free;
    public static Hardware Read()
    {
        var made = new Hardware(); List<Hashtable> cpu = Read_.Ask("SELECT Name FROM Win32_Processor", "Name"), sticks = Read_.Ask("SELECT Capacity FROM Win32_PhysicalMemory", "Capacity"); if (cpu.Count > 0) made.Processor = Read_.Text(cpu[0]["Name"]).Trim(); Piece first = Power.Processors(made.Processor).FirstOrDefault(); if (first != null) made.ProcessorPoints = first.Points; int best = -1;
        foreach (Hashtable one in Read_.Ask("SELECT Name, PNPDeviceID FROM Win32_VideoController", "Name", "PNPDeviceID")) { if (!Programs.Like(Read_.Text(one["PNPDeviceID"]), "VEN_(10DE|1002|8086)")) continue; string name = Read_.Text(one["Name"]); int points = Power.Cards(name).Select(x => x.Points).DefaultIfEmpty(0).Max(); if (points > best) { best = points; made.Card = name; made.CardPoints = points; } }
        foreach (Hashtable one in Read_.Ask("SELECT MemoryDevices FROM Win32_PhysicalMemoryArray", "MemoryDevices")) made.Slots += (int)WinQuery.Long(one["MemoryDevices"]); long ram = sticks.Sum(one => WinQuery.Long(one["Capacity"])); if (ram == 0) ram = GameBooster.TotalMemory(); made.Ram = Convert.ToInt32(ram / 1073741824.0); made.Modules = sticks.Count;
        made.Windows = Environment.OSVersion.Version.Build; foreach (DriveInfo one in DriveInfo.GetDrives()) if (one.DriveType == DriveType.Fixed && one.IsReady) made.Free = Math.Max(made.Free, one.AvailableFreeSpace); return made;
    }
}

// ---------------------------------------------------------------- ¿Qué me conviene mejorar?

public sealed class UpgradeFacts
{
    public Hardware Pc = new Hardware(); public int Memory, MemorySeconds, ProcessorSeconds, DiskFree, Fps; public string Disk = "", Game = ""; public bool Portable, Plays;
    public static UpgradeFacts Read(string folder)
    {
        PcProfile profile = PcProfile.Read(); List<SlowMoment> slow = SlowBook.Read(folder); var drive = new DriveInfo(Path.GetPathRoot(Environment.SystemDirectory)); FpsTest test = FpsBook.Tests(FpsBook.Read(folder)).FirstOrDefault(); Func<string, int> time = kind => slow.Where(one => one.Kind == kind).Sum(one => one.Seconds);
        return new UpgradeFacts { Pc = Hardware.Read(), Memory = SlowWatch.MemoryLoad(), MemorySeconds = time("Memoria"), ProcessorSeconds = time("Procesador"), Disk = profile.SystemOn, DiskFree = Convert.ToInt32(100.0 * drive.AvailableFreeSpace / Math.Max(1, drive.TotalSize)), Portable = profile.Portable, Plays = SystemFacts.UsesOf(Options.Read(folder)).Contains("juegos"), Fps = test == null ? 0 : Convert.ToInt32(test.With), Game = test == null ? "" : test.Name };
    }
}
public sealed class Upgrade
{
    public string Part, State, What, Why; private const string yes = "Conviene", fine = "Está bien", unknown = "Falta medir", no = "No hace falta";
    private static Upgrade Row(string part, string state, string what, string why) { return new Upgrade { Part = part, State = state, What = what, Why = why }; }
    // Primero lo que conviene cambiar. Si no hace falta gastar, lo dice.
    public static List<Upgrade> Advice(UpgradeFacts f)
    {
        var rows = new List<Upgrade>(); string own = "En una portátil no se puede cambiar"; int spare = f.Pc.Slots - f.Pc.Modules; string slots = spare <= 0 || f.Pc.Modules == 0 ? "" : spare == 1 ? " Según Windows, queda 1 ranura libre." : " Según Windows, quedan " + spare + " ranuras libres.";
        rows.Add(f.Disk == "Disco rígido" ? Row("Disco", yes, "Pasar Windows a un SSD", "Windows está en un disco rígido. Es el cambio que más se nota: prende y abre programas varias veces más rápido.") : f.DiskFree < 10 ? Row("Disco", yes, "Un SSD más grande", "Al disco de Windows le queda " + f.DiskFree + " % libre. Antes de comprar, probá con Limpieza.")
            : Row("Disco", fine, no, (f.Disk == "SSD" ? "Windows ya está en un SSD" : "No veo problemas con el disco") + ". Le queda " + f.DiskFree + " % libre."));
        rows.Add(f.Pc.Ram <= 8 ? Row("Memoria", yes, "Llegar a 16 GB", "Tenés " + f.Pc.Ram + " GB y ahora se usa el " + f.Memory + " %. Con poca memoria, Windows usa el disco y todo se frena." + slots)
            : f.MemorySeconds >= 600 || f.Memory >= 90 ? Row("Memoria", yes, "Sumar memoria a los " + f.Pc.Ram + " GB que tenés", "Estuvo casi llena " + Read_.Seconds(f.MemorySeconds) + " en 7 días. Fijate antes en «¿Por qué anda lenta?» si es un solo programa." + slots) : Row("Memoria", fine, no, "Tenés " + f.Pc.Ram + " GB y ahora se usa el " + f.Memory + " %."));
        rows.Add(!f.Plays ? Row("Placa de video", fine, no, "Para internet y oficina alcanza cualquiera. En Optimizar no marcaste que la usás para jugar.") : f.Fps >= 60 ? Row("Placa de video", fine, no, f.Game + " te anda a " + f.Fps + " FPS.")
            : f.Fps > 0 ? Row("Placa de video", yes, "Una placa más potente", f.Game + " te anda a " + f.Fps + " FPS. Antes de comprar, probá bajar sombras y resolución.") : f.Pc.CardPoints > 0 && f.Pc.CardPoints < 6000 ? Row("Placa de video", yes, f.Portable ? own : "Una placa más potente, si jugás a juegos nuevos", f.Pc.Card + " alcanza para juegos livianos o de hace años.")
            : f.Pc.CardPoints >= 12000 ? Row("Placa de video", fine, no, f.Pc.Card + " corre casi todo en 1080p.") : Row("Placa de video", unknown, "Medí los FPS de un juego", "Con eso te digo si tu placa te queda corta." + (f.Pc.Card.Length > 0 ? " Tenés " + f.Pc.Card + "." : "")));
        rows.Add(f.Pc.ProcessorPoints > 0 && f.Pc.ProcessorPoints < 4500 ? Row("Procesador", yes, f.Portable ? own : "Uno más nuevo, después de lo demás", f.Pc.Processor + " ya tiene varios años. Casi siempre obliga a cambiar también la placa madre y la memoria: dejalo para el final.")
            : f.ProcessorSeconds >= 1800 ? Row("Procesador", unknown, "Mirá primero qué lo ocupa", "Estuvo al límite " + Read_.Seconds(f.ProcessorSeconds) + " en 7 días. En «¿Por qué anda lenta?» ves qué programa fue: suele alcanzar con quitarlo.") : Row("Procesador", fine, no, f.Pc.Processor + " no pasa mucho tiempo al límite."));
        string[] order = { yes, unknown, fine }; return rows.OrderBy(one => Array.IndexOf(order, one.State)).ToList();
    }
}

// ---------------------------------------------------------------- Dispositivos con problemas

public sealed class BadDevice
{
    public string Name = "", Id = "", Reason = "", Maker = "", Page = ""; public int Code; public bool Virtual;
    private static readonly Dictionary<int, string> reasons = new Dictionary<int, string> {
        { 1, "No está bien configurado. Suele arreglarse instalando de nuevo su controlador." },
        { 3, "Su controlador está dañado, o falta memoria." },
        { 10, "No arranca. Probá desconectarlo y volver a conectarlo, y después actualizá su controlador." },
        { 12, "Windows no encontró recursos libres para él: otro dispositivo los está usando." },
        { 14, "Necesita que reinicies la PC para terminar de instalarse." },
        { 18, "Hay que volver a instalar su controlador." },
        { 19, "Su configuración en el registro está dañada. Hay que volver a instalar su controlador." },
        { 28, "Le falta el controlador: Windows no sabe usarlo." },
        { 31, "Windows no pudo cargar su controlador. Suele arreglarse con uno más nuevo." },
        { 32, "El servicio de su controlador está apagado." },
        { 37, "Su controlador falló al arrancar. Suele arreglarse con uno más nuevo." },
        { 39, "Su controlador está dañado o falta." },
        { 43, "Avisó que falló y Windows lo detuvo. Desconectalo y volvé a conectarlo; si sigue igual, puede estar roto." },
        { 48, "Windows bloqueó su controlador porque da problemas. Buscá uno más nuevo." },
        { 52, "Su controlador no está bien firmado y Windows no lo acepta. Bajalo de la página del fabricante." }
    };
    private static readonly string[,] parts = {
        { "VEN_10DE", "NVIDIA", "https://www.nvidia.com/drivers" },
        { "VEN_(1002|1022)", "AMD", "https://www.amd.com/support" },
        { "VEN_8086|VID_8087", "Intel", "https://www.intel.com/content/www/us/en/download-center/home.html" },
        { "VEN_10EC|VID_0BDA", "Realtek", "https://www.realtek.com/Download" }
    }, makers = {
        { "gigabyte|aorus", "Gigabyte", "https://www.gigabyte.com/Support" },
        { "asus", "ASUS", "https://www.asus.com/support/" },
        { "micro-star|\\bmsi\\b", "MSI", "https://www.msi.com/support" },
        { "asrock", "ASRock", "https://www.asrock.com/support/index.asp" },
        { "dell|alienware", "Dell", "https://www.dell.com/support" },
        { "hewlett|^hp\\b", "HP", "https://support.hp.com/drivers" },
        { "lenovo", "Lenovo", "https://support.lenovo.com" },
        { "acer", "Acer", "https://www.acer.com/support" },
        { "microsoft", "Microsoft", "https://support.microsoft.com/surface" }
    };
    // La página del fabricante de la pieza; si no lo conozco, la del fabricante de la PC, que suele tener todos los controladores.
    public static string[] PageOf(string id, string maker) { for (int i = 0; i < parts.GetLength(0); i++) if (Programs.Like(id, parts[i, 0])) return new[] { parts[i, 1], parts[i, 2] }; for (int i = 0; i < makers.GetLength(0); i++) if (Programs.Like(maker, makers[i, 0])) return new[] { makers[i, 1], makers[i, 2] }; return new[] { "", "" }; }
    public static List<BadDevice> Read()
    {
        List<Hashtable> all = WinQuery.Ask(@"root\cimv2", "SELECT Name, DeviceID, ConfigManagerErrorCode FROM Win32_PnPEntity WHERE ConfigManagerErrorCode <> 0", "Name", "DeviceID", "ConfigManagerErrorCode"); string maker = ""; if (all.Count > 0) foreach (Hashtable one in Read_.Ask("SELECT Manufacturer FROM Win32_ComputerSystem", "Manufacturer")) maker = Read_.Text(one["Manufacturer"]);
        return From(all.ConvertAll(one => new BadDevice { Name = Read_.Text(one["Name"]), Id = Read_.Text(one["DeviceID"]), Code = (int)WinQuery.Long(one["ConfigManagerErrorCode"]) }), maker);
    }
    public static List<BadDevice> From(List<BadDevice> all, string maker)
    {
        var found = new List<BadDevice>();
        foreach (BadDevice one in all)
        {
            // 22: lo apagaste vos. 24 y 45: ya no está conectado. 47: lo expulsaste.
            if (Array.IndexOf(new[] { 0, 22, 24, 45, 47 }, one.Code) >= 0) continue; string reason;
            // Los «ROOT\» los inventa un programa (una pantalla o una red virtual): no hay una pieza rota.
            bool made = one.Id.StartsWith(@"ROOT\", StringComparison.OrdinalIgnoreCase); string[] page = made ? new[] { "", "" } : PageOf(one.Id, maker);
            if (made) reason = "Es virtual: lo creó un programa, no es una pieza de la PC. Si todo anda bien, no hace falta hacer nada."; else if (!reasons.TryGetValue(one.Code, out reason)) reason = "Windows avisa que no anda bien (código " + one.Code + ").";
            found.Add(new BadDevice { Name = one.Name.Length > 0 ? one.Name : "Dispositivo sin nombre", Id = one.Id, Code = one.Code, Reason = reason, Virtual = made, Maker = page[0], Page = page[1] });
        }
        return found;
    }
}

// ---------------------------------------------------------------- Copia de carpetas importantes

public sealed class CopyDrive
{
    public string Unit = "", Name = "", Serial = ""; public long Free; public bool SameDisk, Missing;
    // Adónde se puede copiar: cualquier unidad fija o externa lista. La serie identifica al disco aunque Windows le cambie la letra.
    public static List<CopyDrive> All()
    {
        // Dos unidades pueden ser partes del mismo disco: si se rompe, se pierden las dos.
        var disks = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase); foreach (Hashtable one in Disks.Partitions()) disks[(char)WinQuery.Long(one["DriveLetter"]) + ":"] = Convert.ToString(one["DiskNumber"], CultureInfo.InvariantCulture); string main; disks.TryGetValue(Programs.Windows.Substring(0, 2), out main); var found = new List<CopyDrive>();
        foreach (Hashtable one in WinQuery.Ask(@"root\cimv2", "SELECT DeviceID, VolumeName, VolumeSerialNumber, FreeSpace, Size, DriveType FROM Win32_LogicalDisk", "DeviceID", "VolumeName", "VolumeSerialNumber", "FreeSpace", "Size", "DriveType"))
        {
            long kind = WinQuery.Long(one["DriveType"]); if ((kind != 2 && kind != 3) || WinQuery.Long(one["Size"]) == 0) continue; string id = Read_.Text(one["DeviceID"]), disk; disks.TryGetValue(id, out disk);
            found.Add(new CopyDrive { Unit = id + "\\", Name = Read_.Text(one["VolumeName"]), Serial = Read_.Text(one["VolumeSerialNumber"]), Free = WinQuery.Long(one["FreeSpace"]), SameDisk = main != null && disk == main });
        }
        return found;
    }
    public static CopyDrive Find(string serial, string unit, List<CopyDrive> all) { return serial.Length > 0 ? all.Find(one => Programs.Same(one.Serial, serial)) : unit.Length > 0 ? all.Find(one => Programs.Same(one.Unit, unit)) : null; }
}
public sealed class CopyResult { public string Folder = "", Why = ""; public int Files, Cloud; public long Bytes; public bool Ok { get { return Why.Length == 0; } } }
public sealed class FolderCopy
{
    public const string Place = "NitroSweep - Copias"; private readonly string file, folder;
    public List<string> Folders; public string Unit, Serial; public int Each; public DateTime? Last, Told;
    public FolderCopy(string folder)
    {
        this.folder = folder; file = Path.Combine(folder, "copias.json"); Hashtable saved = Data.Read(file); Folders = Memory_.Texts(saved, "Carpetas"); Unit = Read_.Text(saved["Unidad"]); Serial = Read_.Text(saved["Serie"]); Each = Read_.Int(saved["Cada"]) > 0 ? Read_.Int(saved["Cada"]) : 7;
        DateTime last = Read_.When(saved["Ultima"]), told = Read_.When(saved["Aviso"]); if (last > DateTime.MinValue) Last = last; if (told > DateTime.MinValue) Told = told;
    }
    public void Save() { Data.Update(file, old => new Hashtable { { "Carpetas", Folders.ToArray<object>() }, { "Unidad", Unit }, { "Serie", Serial }, { "Cada", Each }, { "Ultima", Last.HasValue ? Last.Value.ToString("o") : null }, { "Aviso", Told.HasValue ? Told.Value.ToString("o") : null } }); }
    public bool Ready { get { return Folders.Count > 0 && (Serial.Length > 0 || Unit.Length > 0); } }
    public int Days { get { return Last.HasValue ? (int)Math.Floor((DateTime.Now - Last.Value).TotalDays) : -1; } }
    public bool Late { get { return Ready && (Days < 0 || Days >= Each); } }
    // Por qué una carpeta no se puede copiar ahí; vacío si se puede.
    public static string Block(string path, string root)
    {
        if (!Regex.IsMatch(path ?? "", @"^[A-Za-z]:\\") || !Directory.Exists(path)) return "no la encuentro"; string full = Path.GetFullPath(path).TrimEnd('\\') + "\\"; if (full.Length <= 3) return "es una unidad entera: elegí una carpeta"; if (Programs.OfWindows(full)) return "es de Windows";
        return full.IndexOf("\\" + Place + "\\", StringComparison.OrdinalIgnoreCase) >= 0 ? "ya es una copia" : !string.IsNullOrEmpty(root) && Programs.Same(Path.GetPathRoot(full), root) ? "está en el mismo disco que la copia" : "";
    }
    // La ruta entera, para que dos carpetas con el mismo nombre no se mezclen: C\Users\Ana\Documentos.
    public static string Target(string path, string root) { return Path.Combine(root, Place, Environment.MachineName, path.TrimEnd('\\').Replace(":", "")); }
    // Sin seguir enlaces (/XJ) ni bajar lo que está solo en la nube (/XA:O). No devuelve si salió bien: eso lo dice CopyState, archivo por archivo.
    internal static void Tree(string from, string to) { AppRules.Launch("robocopy.exe", "\"" + from.TrimEnd('\\') + "\" \"" + to.TrimEnd('\\') + "\" /E /COPY:DAT /DCOPY:T /XJ /XA:O /FFT /R:1 /W:1 /NFL /NDL /NP /NJH /NJS"); }
    // Copia lo nuevo y lo que cambió. Nunca borra nada de la copia, aunque lo hayas borrado del original.
    public List<CopyResult> Run(Action<string> says, CopyDrive drive = null)
    {
        Action<string> say = says ?? (text => { }); if (Folders.Count == 0) throw new InvalidOperationException("Elegí primero qué carpetas copiar."); drive = drive ?? CopyDrive.Find(Serial, Unit, CopyDrive.All()); if (drive == null) throw new InvalidOperationException("No encuentro el disco de la copia. Conectalo y probá de nuevo.");
        const long margin = 500L * 1048576; var done = new List<CopyResult>(); var jobs = new List<KeyValuePair<string, CopyState>>(); long need = 0;
        foreach (string one in Folders) { say("Mirando qué cambió en " + one + "…"); string why = Block(one, drive.Unit); if (why.Length > 0) { done.Add(new CopyResult { Folder = one, Why = why }); continue; } CopyState state = CopyState.Compare(one, Target(one, drive.Unit)); need += state.PendingBytes; jobs.Add(new KeyValuePair<string, CopyState>(one, state)); }
        if (jobs.Count > 0 && need + margin > drive.Free) throw new InvalidOperationException("En " + drive.Unit + " no hay lugar: hacen falta " + Data.Size(need + margin) + " y quedan " + Data.Size(drive.Free) + ". No copié nada.");
        foreach (var job in jobs)
        {
            say("Copiando " + job.Key + "…"); CopyState before = job.Value, after = before; string to = Target(job.Key, drive.Unit);
            // No le creo al código de salida: comparo otra vez archivo por archivo.
            if (before.Pending > 0) { Directory.CreateDirectory(to); Tree(job.Key, to); after = CopyState.Compare(job.Key, to); }
            done.Add(new CopyResult { Folder = job.Key, Files = Math.Max(0, before.Pending - after.Pending), Bytes = Math.Max(0, before.PendingBytes - after.PendingBytes), Cloud = after.Cloud, Why = after.Pending > 0 ? after.Pending + " sin copiar, por ejemplo " + after.First + ": puede estar en uso" : after.Unread > 0 ? "no pude leer " + after.Unread + " carpetas" : "" });
        }
        int good = done.Count(one => one.Ok); if (good > 0) Records.Log(folder, "Copia de carpetas", good + " de " + done.Count, 0, "-> " + drive.Unit);
        // Si algo no se copió, la fecha no avanza: el aviso sigue pendiente.
        if (good == done.Count) { Last = DateTime.Now; Unit = drive.Unit; Serial = drive.Serial; Save(); } return done;
    }
    public static string Say(List<CopyResult> done)
    {
        int files = done.Sum(one => one.Files), cloud = done.Sum(one => one.Cloud); List<CopyResult> bad = done.FindAll(one => !one.Ok); string text = files > 0 ? "Copié " + files + " archivos (" + Data.Size(done.Sum(one => one.Bytes)) + ")." : bad.Count < done.Count ? "La copia ya estaba al día." : "No copié nada.";
        if (cloud > 0) text += " " + cloud + " están solo en la nube y no los bajé."; if (bad.Count > 0) text += " Con problemas: " + string.Join("; ", bad.Select(one => one.Folder + " (" + one.Why + ")")) + "."; return text;
    }
    // Un aviso cada tres días como mucho, mientras la copia esté vencida. Devuelve los días que pasaron (-1, nunca) o nada.
    public int? Remind() { if (!Late || (Told.HasValue && (DateTime.Now - Told.Value).TotalDays < 3)) return null; Told = DateTime.Now; Save(); return Days; }
}

// ---------------------------------------------------------------- Qué dejó cada instalación

public sealed class InstallNote { public string Id = "", Name = ""; public DateTime Date; public List<string> Places = new List<string>(); public bool Several, Gone; }
public static class InstallBook
{
    private static string File_(string folder) { return Path.Combine(folder, "instalaciones.json"); }
    public static readonly string[] Skip = { "Microsoft", "Packages", "Package Cache", "Temp", "LimpiadorIA", "CrashDumps", "D3DSCache", "WindowsApps", "Windows", "Common Files", "Classes", "Policies", "WOW6432Node", "RegisteredApplications", "Clients", "ConnectedDevicesPlatform", "Comms", "VirtualStore", "SoftwareDistribution", "USOShared", "regid.1991-06.com.microsoft" };
    public static string[] Roots() { string local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData); return new[] { Environment.GetEnvironmentVariable("ProgramFiles"), Environment.GetEnvironmentVariable("ProgramFiles(x86)"), Environment.GetEnvironmentVariable("ProgramData"), local, local + "\\Programs", local + "Low", Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData) }.Where(one => !string.IsNullOrEmpty(one)).ToArray(); }
    private static Hashtable Table() { return new Hashtable(StringComparer.CurrentCultureIgnoreCase); }
    // Recibe lo que vio InstallWatch y anota qué apareció junto con cada programa nuevo.
    // Solo se le adjudica algo si fue el único programa que se instaló en ese rato: ante la duda, no se anota.
    public static void Update(string folder, InstallWatch.Scan scan, DateTime now)
    {
        Data.Update(File_(folder), raw =>
        {
            var saved = raw as Hashtable ?? Table(); var programs = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase); foreach (string line in scan.Programs) { string[] pair = line.Split(new[] { '\t' }, 2); programs[pair[0]] = pair.Length > 1 ? pair[1] : ""; }
            Hashtable notes = saved["Notas"] as Hashtable ?? Table(), recent = Table(); Func<Hashtable> all = () => new Hashtable { { "Lugares", scan.Places.ToArray<object>() }, { "Programas", programs.Keys.ToArray<object>() }, { "Recientes", recent }, { "Notas", notes } }; if (Data.Many(saved["Lugares"]).Length == 0) return all();
            var known = new HashSet<string>(Memory_.Texts(saved, "Lugares"), StringComparer.OrdinalIgnoreCase); List<string> fresh = scan.Places.Where(one => !known.Contains(one)).ToList(), before = Memory_.Texts(saved, "Programas"); Func<string, Hashtable> note = id => (Hashtable)notes[id];
            Action<string, IEnumerable<string>, bool> write = (id, places, several) => { Hashtable one = Table(); one["Nombre"] = programs[id]; one["Fecha"] = now.ToString("o"); one["Lugares"] = places.ToArray<object>(); one["Varios"] = several; notes[id] = one; };
            if (!scan.Gap)
            {
                var old = saved["Recientes"] as Hashtable; if (old != null) foreach (DictionaryEntry one in old) if ((now - Read_.When(one.Value)).TotalMinutes <= 60) recent[one.Key] = one.Value; foreach (string place in fresh) recent[place] = now.ToString("o");
                List<string> added = programs.Keys.Where(id => !before.Exists(one => Programs.Same(one, id)) && !AppShelf.IsComponent(programs[id])).ToList();
                // Recién instalado: lo que crea al abrirse por primera vez también es suyo.
                List<string> active = notes.Keys.Cast<string>().Where(id => programs.ContainsKey(id) && !Read_.Yes(note(id)["Varios"]) && (now - Read_.When(note(id)["Fecha"])).TotalMinutes <= 15).ToList();
                if (added.Count == 1 && active.Count == 0) { write(added[0], recent.Keys.Cast<string>().OrderBy(one => one, StringComparer.CurrentCultureIgnoreCase), false); recent = Table(); }
                else if (added.Count > 0) { foreach (string id in added) write(id, new string[0], true); foreach (string id in active) note(id)["Varios"] = true; recent = Table(); }
                else if (active.Count == 1 && fresh.Count > 0) { note(active[0])["Lugares"] = Memory_.Texts(note(active[0]), "Lugares").Concat(fresh).Distinct().ToArray<object>(); recent = Table(); }
            }
            // Lo de un programa que ya no está sirve un tiempo más, por si buscás sus restos después.
            foreach (string id in notes.Keys.Cast<string>().ToList()) { Hashtable one = note(id); if (programs.ContainsKey(id)) one.Remove("Fuera"); else if (one["Fuera"] == null) one["Fuera"] = now.ToString("o"); else if ((now - Read_.When(one["Fuera"])).TotalDays > 90) notes.Remove(id); } return all();
        });
    }
    public static List<InstallNote> Notes(string folder)
    {
        var notes = Data.Read(File_(folder))["Notas"] as Hashtable; var found = new List<InstallNote>(); if (notes == null) return found;
        foreach (DictionaryEntry pair in notes)
        {
            var one = pair.Value as Hashtable; if (one == null) continue; List<string> places = Memory_.Texts(one, "Lugares").OrderBy(x => x.Length).ToList();
            // Sin repetir lo que está adentro de otra carpeta de la lista.
            found.Add(new InstallNote { Id = (string)pair.Key, Name = Read_.Text(one["Nombre"]), Date = Read_.When(one["Fecha"]), Places = places.FindAll(x => !places.Exists(y => x != y && x.StartsWith(y + "\\", StringComparison.OrdinalIgnoreCase))), Several = Read_.Yes(one["Varios"]), Gone = one["Fuera"] != null });
        }
        return found.OrderByDescending(one => one.Date).ToList();
    }
}

// ---------------------------------------------------------------- Extensiones de los navegadores

// Solo lee: para quitar una hay que hacerlo desde el navegador.
public sealed class Extension
{
    public string Browser = "", Name = "", Version = "", Can = "", Who = ""; public bool On, Wide;
    private static readonly string[,] powers = {
        { "debugger", "controlar el navegador por completo" },
        { "nativeMessaging", "hablar con programas de la PC" },
        { "proxy", "cambiar por dónde sale tu conexión" },
        { "management", "manejar otras extensiones" },
        { "cookies", "leer tus sesiones iniciadas" },
        { "history", "ver tu historial" },
        { "webRequest", "ver lo que pide cada página" },
        { "clipboardRead", "leer lo que copiás" },
        { "downloads", "manejar tus descargas" },
        { "bookmarks", "ver tus favoritos" },
        { "geolocation", "saber dónde estás" }
    };
    public static Extension Of(string browser, string name, string version, bool on, List<string> permissions, string who)
    {
        bool all = permissions.Exists(one => one == "<all_urls>" || Regex.IsMatch(one, @"^(\*|https?)://\*/")); var can = new List<string>(); if (all) can.Add("leer y cambiar todas las páginas"); for (int i = 0; i < powers.GetLength(0); i++) if (permissions.Exists(one => Programs.Same(one, powers[i, 0]))) can.Add(powers[i, 1]);
        return new Extension { Browser = browser, Name = name, Version = version, On = on, Wide = all || permissions.Contains("debugger"), Can = can.Count > 0 ? string.Join(", ", can) : "nada delicado", Who = who };
    }
    // El navegador puede tenerlo abierto.
    private static Hashtable Open(string path) { if (!File.Exists(path)) return null; string text; using (var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete)) using (var reader = new StreamReader(stream, Encoding.UTF8)) text = reader.ReadToEnd(); return Data.Parse(text) as Hashtable; }
    private static Hashtable Sub(Hashtable one, params string[] names) { foreach (string name in names) { if (one == null) return null; one = one[name] as Hashtable; } return one; }
    // Los nombres suelen venir como «__MSG_appName__»: el texto está en la carpeta de idiomas de la extensión.
    private static string NameOf(string folder, Hashtable manifest)
    {
        string name = Read_.Text(manifest["name"]); Match m = Regex.Match(name, "^__MSG_(.+)__$"); if (!m.Success) return name;
        foreach (string language in new[] { CultureInfo.CurrentUICulture.TwoLetterISOLanguageName, "es", Read_.Text(manifest["default_locale"]), "en", "en_US" }) { if (language.Length == 0) continue; try { Hashtable word = Sub(Open(folder + "\\_locales\\" + language + "\\messages.json"), m.Groups[1].Value); if (word != null) return Read_.Text(word["message"]); } catch (Exception) { } }
        return Path.GetFileName(Path.GetDirectoryName(folder));
    }
    private static Version Age(string folder) { Version made; return System.Version.TryParse(Regex.Replace(Path.GetFileName(folder), @"_\d+$", ""), out made) ? made : new Version(0, 0); }
    private static void Texts(List<string> into, object value) { foreach (object one in Data.Many(value)) if (one is string) into.Add((string)one); }
    public static List<Extension> Chromium(string browser, string data)
    {
        var found = new List<Extension>(); List<string> places = Cleaner.Folders(data).Where(one => Regex.IsMatch(Path.GetFileName(one), @"^(Default|Profile \d+)$", RegexOptions.IgnoreCase)).ToList(); places.Add(data);
        foreach (string place in places)
        {
            if (!Directory.Exists(place + "\\Extensions")) continue; var states = new Dictionary<string, Hashtable>(StringComparer.OrdinalIgnoreCase);
            foreach (string file in new[] { "Secure Preferences", "Preferences" }) try { Hashtable all = Sub(Open(place + "\\" + file), "extensions", "settings"); if (all != null) foreach (DictionaryEntry one in all) if (one.Value is Hashtable && !states.ContainsKey((string)one.Key)) states[(string)one.Key] = (Hashtable)one.Value; } catch (Exception) { }
            foreach (string folder in Cleaner.Folders(place + "\\Extensions"))
            {
                // Sin ficha, es un resto de una que ya se quitó. 5 y 10: las trae el propio navegador.
                string id = Path.GetFileName(folder); Hashtable state, manifest; if (!Regex.IsMatch(id, "^[a-p]{32}$") || !states.TryGetValue(id, out state)) continue; int from = state["location"] == null ? 0 : Read_.Int(state["location"]); if (from == 5 || from == 10) continue;
                string current = Cleaner.Folders(folder).OrderBy(Age).LastOrDefault(); if (current == null) continue; try { manifest = Open(current + "\\manifest.json"); } catch (Exception) { continue; } if (manifest == null || manifest["theme"] != null) continue;
                var permissions = new List<string>(); Texts(permissions, manifest["permissions"]); Texts(permissions, manifest["host_permissions"]); foreach (Hashtable script in Read_.Tables(manifest["content_scripts"])) Texts(permissions, script["matches"]);
                bool off = Data.Many(state["disable_reasons"]).Any(one => one != null && !(one is bool && !(bool)one) && !(one is int && (int)one == 0) && !(one is long && (long)one == 0)) || (state["state"] != null && Read_.Int(state["state"]) == 0); found.Add(Of(browser, NameOf(current, manifest), Read_.Text(manifest["version"]), !off, permissions, Path.GetFileName(place)));
            }
        }
        return found;
    }
    public static List<Extension> Firefox(string profiles)
    {
        var found = new List<Extension>();
        foreach (string place in Cleaner.Folders(profiles))
        {
            Hashtable data; try { data = Open(place + "\\extensions.json"); } catch (Exception) { continue; } if (data == null) continue;
            foreach (Hashtable one in Read_.Tables(data["addons"])) { if (Read_.Text(one["type"]) != "extension" || Array.IndexOf(new[] { "app-profile", "winreg-app-global", "winreg-app-user" }, Read_.Text(one["location"])) < 0) continue; var permissions = new List<string>(); Hashtable granted = one["userPermissions"] as Hashtable, words = one["defaultLocale"] as Hashtable; if (granted != null) { Texts(permissions, granted["permissions"]); Texts(permissions, granted["origins"]); } found.Add(Of("Firefox", words == null ? "" : Read_.Text(words["name"]), Read_.Text(one["version"]), Read_.Yes(one["active"]), permissions, Path.GetFileName(place))); }
        }
        return found;
    }
    public static List<Extension> All(string local = null, string roaming = null)
    {
        local = local ?? Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData); roaming = roaming ?? Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData); var found = new List<Extension>();
        foreach (string[] one in new[] { new[] { "Chrome", local + @"\Google\Chrome\User Data" }, new[] { "Edge", local + @"\Microsoft\Edge\User Data" }, new[] { "Brave", local + @"\BraveSoftware\Brave-Browser\User Data" }, new[] { "Vivaldi", local + @"\Vivaldi\User Data" }, new[] { "Opera", roaming + @"\Opera Software\Opera Stable" } }) try { found.AddRange(Chromium(one[0], one[1])); } catch (Exception) { }
        try { found.AddRange(Firefox(roaming + @"\Mozilla\Firefox\Profiles")); } catch (Exception) { }
        return found.OrderByDescending(one => one.On).ThenByDescending(one => one.Wide).ThenBy(one => one.Browser, StringComparer.CurrentCultureIgnoreCase).ThenBy(one => one.Name, StringComparer.CurrentCultureIgnoreCase).ToList();
    }
}

// ---------------------------------------------------------------- Lo que falla adentro de la app, y el informe para pedir ayuda

public static class ErrorBook
{
    private static readonly HashSet<string> seen = new HashSet<string>();
    // Sin nombres de archivos ni de la cuenta: se puede pegar en un foro.
    public static string Hide(string text)
    {
        foreach (string[] one in new[] { new[] { Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "%USERPROFILE%" }, new[] { Environment.UserName, "(usuario)" }, new[] { Environment.MachineName, "(esta PC)" } }) if (one[0].Length >= 3) text = Regex.Replace(text, @"(?i)(?<![\w])" + Regex.Escape(one[0]) + @"(?![\w])", one[1].Replace("$", "$$")); return text;
    }
    // Un renglón por error, sin tu usuario ni el nombre de la PC. El mismo se anota una vez por sesión. Queda solo en esta PC.
    public static void Write(string folder, string where, Exception fault, string version)
    {
        try
        {
            while (fault.InnerException != null) fault = fault.InnerException; string line = (fault.StackTrace ?? "").Split('\n')[0].Trim(); if (line.Length > 160) line = line.Substring(0, 160); string text = Regex.Replace(Hide(where + " | " + fault.GetType().Name + ": " + fault.Message + " | " + line), @"\s+", " ");
            lock (seen) { if (seen.Count >= 100 || !seen.Add(text)) return; Directory.CreateDirectory(folder); string file = Path.Combine(folder, "errores.log"); var lines = new List<string>(File.Exists(file) ? File.ReadAllLines(file) : new string[0]); lines.Add(DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture) + " | " + version + " | " + text); File.WriteAllLines(file, Read_.Last(lines, 200)); }
        }
        catch (Exception) { }
    }
    public static List<string> Read(string folder, int last) { try { string file = Path.Combine(folder, "errores.log"); return File.Exists(file) ? Read_.Last(File.ReadAllLines(file).Where(one => one.Length > 0).ToList(), last) : new List<string>(); } catch (Exception) { return new List<string>(); } }

    public static string Report(string folder, string version, List<Finding> rows, Hardware pc)
    {
        var lines = new List<string> { "Informe de la PC, hecho con NitroSweep " + version, "Fecha: " + DateTime.Now.ToString("d/M/yyyy HH:mm"), "", "Windows: " + WindowsDrift.Build(), "Procesador: " + pc.Processor, "Placa de video: " + pc.Card, "Memoria: " + pc.Ram + " GB" };
        foreach (DriveInfo one in DriveInfo.GetDrives()) if (one.IsReady && one.DriveType == DriveType.Fixed) lines.Add("Disco " + one.Name.TrimEnd('\\') + " " + Data.Size(one.AvailableFreeSpace) + " libres de " + Data.Size(one.TotalSize)); lines.Add("");
        foreach (string[] level in new[] { new[] { "Mal", "Atención" }, new[] { "Mirar", "Para mirar" }, new[] { "Info", "Dato" }, new[] { "Bien", "Bien" } }) foreach (Finding row in rows) { if (row.State != level[0] || Array.IndexOf(new[] { "extensiones", "instalaciones", "copias", "juegos", "partidas" }, row.Id) >= 0) continue; lines.Add("[" + Idioma.T(level[1]) + "] " + row.Name + ": " + row.Result); if (level[0] == "Mal" || level[0] == "Mirar") lines.Add("    " + row.Detail); }
        List<string> errors = Read(folder, 15); if (errors.Count > 0) { lines.Add(""); lines.Add("Errores de la app:"); lines.AddRange(errors); } return Hide(string.Join("\r\n", lines));
    }
}

// ---------------------------------------------------------------- Todo junto

public static class Checkup
{
    private static string One(int count, string one, string many) { return count == 1 ? one : many; }
    // Solo lo que se mira sin salir a internet. net: el último resultado, si la persona lo pidió. Cada parte va por su lado: si una falla, las otras salen igual.
    public static List<Finding> Run(string folder, NetReport net, Action<Exception> failed = null)
    {
        var rows = new List<Finding>(); List<SlowMoment> slow = SlowBook.Read(folder); Hashtable settings = Options.Read(folder); Action<string, string, string, string, string, string, object> add = (id, name, state, result, detail, button, data) => rows.Add(new Finding { Id = id, Name = name, State = state, Result = result, Detail = detail, Button = button, Data = data });
        foreach (Action part in new Action[] { () => Slow(slow, add), () => Boot(folder, add), () => Effect(folder, add), () => Fps(folder, settings, add), () => Net(net, add), () => Heat(folder, slow, add), () => Video(add), () => Crashes(add), () => Battery(folder, add), () => Rest(add), () => Changed(folder, add), () => Drift(folder, add), () => Leaks(add), () => Limits(add), () => Clash_(add), () => Advice(folder, add), () => Guard(add), () => Devices(add), () => Copies(folder, add), () => Extensions(add), () => Installs(folder, settings, add), () => Games(folder, add), () => Saves(folder, add) }) try { part(); } catch (Exception fault) { if (failed != null) failed(fault); }
        return rows;
    }
    private static void Slow(List<SlowMoment> slow, Action<string, string, string, string, string, string, object> add)
    {
        SlowTop top = SlowBook.Top(slow); if (top == null) { add("lenta", "¿Por qué anda lenta?", "Bien", "Sin momentos lentos en 7 días", "Miro cada 10 segundos si el procesador, el disco o la memoria llegan al límite, y anoto qué programa fue. Solo cuento mientras estoy abierto.", "", slow); return; }
        string what = top.Kind == "Procesador" ? "el procesador" : top.Kind == "Disco" ? "el disco" : top.Kind == "Memoria" ? "la memoria" : "la temperatura";
        add("lenta", "¿Por qué anda lenta?", top.Seconds >= 120 ? "Mirar" : "Bien", top.Name + " llevó " + what + " al límite", "En los últimos 7 días, " + top.Name + " tuvo " + what + " al límite " + Read_.Seconds(top.Seconds) + " en total, en " + top.Times + One(top.Times, " momento", " momentos") + "." + (Programs.Tip(top.Process).Length > 0 ? " " + Programs.Tip(top.Process) : "") + " Solo cuento mientras estoy abierto.", "Ver cada momento", slow);
    }
    private static void Boot(string folder, Action<string, string, string, string, string, string, object> add)
    {
        BootReport boot = BootBook.Report(folder); if (boot == null) { add("arranque", "Arranque", "Info", "Todavía sin medir", "Lo mido cuando prendés la PC, si arranco con Windows (piloto automático). Después te digo cuánto tarda y qué programa la demora.", "", null); return; }
        BootProgram heavy = boot.Programs.Find(one => one.Cpu >= 1); string detail = "La última vez, Windows quedó tranquilo " + boot.Seconds + " segundos después de mostrar el escritorio." + (heavy != null ? " El que más trabajó fue " + heavy.Name + ", con " + heavy.Cpu.ToString("0.#") + " s de procesador." : "");
        detail += boot.Before.HasValue ? " Los primeros arranques que medí tardaban " + boot.Before + " s y los últimos, " + boot.Now + " s." : " Con seis arranques medidos te muestro si mejoró."; add("arranque", "Arranque", boot.Seconds > 60 ? "Mirar" : "Bien", "Tranquila en " + boot.Seconds + " s", detail, "Ver qué demora", boot);
    }
    private static void Effect(string folder, Action<string, string, string, string, string, string, object> add)
    {
        ChangeEffect effect = BootBook.Effect(folder); if (effect == null || effect.Verdict == "SinAntes") return; int count = effect.Changes.Count; string what = count == 1 ? "el cambio «" + effect.Changes[0].Name + "»" : "los " + count + " cambios", result, detail, state, start = "Comparé los arranques de antes y de después de " + what + ". ";
        if (effect.Verdict == "Mejor") { state = "Bien"; result = "El arranque bajó de " + effect.Before + " a " + effect.Now + " s"; detail = start + "En esos días pudieron cambiar otras cosas, como una actualización de Windows."; }
        else if (effect.Verdict == "Peor") { state = "Mirar"; result = "El arranque subió de " + effect.Before + " a " + effect.Now + " s"; detail = start + "Puede ser por eso o por algo que instalaste en esos días: mirá qué demora en «Arranque»."; }
        else if (effect.Verdict == "Igual") { state = "Info"; result = "El arranque tarda lo mismo: " + effect.Now + " s"; detail = start + "La diferencia es tan chica que no se nota. Un cambio también puede servir para otra cosa, como la memoria o los juegos."; }
        else { state = "Info"; result = "Te lo digo en " + effect.Missing + One(effect.Missing, " arranque", " arranques") + " más"; detail = "Comparo cuánto tarda en quedar tranquila la PC antes y después de lo que cambiaste con la app. Necesito tres arranques de cada lado."; }
        // El arranque no cambió pero la memoria sí: eso es lo que hay para contar.
        if (effect.Verdict == "Igual" && effect.Memory != null && effect.Memory.Verdict == "Mejor") { state = "Bien"; result = "Usa " + Data.Size((long)(effect.Memory.Before - effect.Memory.Now)) + " menos de memoria"; detail = start + "El arranque tarda lo mismo: " + effect.Now + " s."; }
        add("efecto", "¿Sirvieron los cambios?", state, result, string.Join(" ", new[] { detail }.Concat(BootBook.Extras(effect))), "Ver los cambios", effect);
    }
    private static void Fps(string folder, Hashtable settings, Action<string, string, string, string, string, string, object> add)
    {
        Hashtable saved = FpsBook.Read(folder); List<FpsTest> tests = FpsBook.Tests(saved); var misses = saved["Motivos"] as Hashtable; string missed = misses == null ? null : misses.Keys.Cast<string>().OrderByDescending(one => misses[one] is Hashtable ? Read_.Text(((Hashtable)misses[one])["Fecha"]) : "").FirstOrDefault(); const string name = "FPS antes y después", button = "Medir un juego";
        if (tests.Count > 0) add("fps", name, "Info", tests[0].Name + ": " + Convert.ToInt32(tests[0].Without) + " → " + Convert.ToInt32(tests[0].With) + " FPS", FpsBook.Say(tests[0]), button, tests); else if (missed != null) add("fps", name, "Info", "No pude medir " + missed, FpsBook.Note(missed, saved, settings, false).Text, button, tests);
        else add("fps", name, "Info", "Todavía sin medir", "Compara los FPS de un juego con y sin modo juego, en la misma partida, para que veas si sirve. Con el modo juego activado lo mido solo la primera vez que jugás a algo, si Windows no pide permiso.", button, tests);
    }
    private static void Net(NetReport net, Action<string, string, string, string, string, string, object> add)
    {
        if (net == null) { add("internet", "Internet", "Info", "Tocá para probar", "Mido la respuesta del módem y de internet, comparo servidores DNS y te muestro los cortes y qué programas usaron la conexión.", "Probar la conexión", null); return; }
        string[] verdict = net.Verdict(); add("internet", "Internet", verdict[0], verdict[1], net.Connected ? ("Al módem: " + Convert.ToInt32(net.Near.Average) + " ms. Afuera: " + Convert.ToInt32(net.Far.Average) + " ms. " + net.Advice).Trim() : "Revisá el cable o el wifi, y reiniciá el módem.", "Probar de nuevo", net);
    }
    private static void Heat(string folder, List<SlowMoment> slow, Action<string, string, string, string, string, string, object> add)
    {
        HeatProbe.Card hot = HeatProbe.Cards().OrderByDescending(one => one.Celsius).FirstOrDefault(); int limit = HeatProbe.CpuLimit(), past = slow.Count(one => one.Kind == "Calor"); HeatReport heat = HeatBook.Report(folder, DateTime.Now); int rise = heat == null ? 0 : heat.Rise ?? 0;
        string result = rise >= 6 ? "Al jugar calienta " + rise + " °C más que antes" : hot != null ? "Placa de video a " + Convert.ToInt32(hot.Celsius) + " °C" : limit < 90 ? "Procesador frenado al " + limit + " %" : "Sin frenos por calor";
        string detail = (limit < 90 ? "Ahora Windows deja el procesador al " + limit + " % de su velocidad: puede ser calor, batería o el plan de energía. " : "Windows no está frenando el procesador. ") + (past > 0 ? "La placa de video pasó los 88 °C " + past + One(past, " vez", " veces") + " en 7 días: limpiá los ventiladores y dejale aire. " : "") + (rise >= 6 ? "Suele ser polvo en los ventiladores o pasta térmica gastada. " : "") + "Los grados del procesador se ven en Rendimiento, «Ventiladores», instalando su lector.";
        add("calor", "Temperatura", (hot != null && hot.Celsius >= 88) || past > 0 || rise >= 6 ? "Mirar" : "Bien", result, detail, heat != null ? "Ver la historia" : "", heat);
    }
    private static void Video(Action<string, string, string, string, string, string, object> add)
    {
        List<VideoCard> all = VideoCard.Read(); VideoCard old = all.Find(one => one.Old); const string name = "Controlador de video";
        if (old != null) add("video", name, "Mirar", old.Basic ? "Falta el controlador de la placa" : "Tiene " + Convert.ToInt32(old.Days / 30.0) + " meses", old.Name + ", versión " + old.Version + ". Bajá el nuevo de la página oficial de " + old.Maker + ": suele mejorar juegos y arreglar cuelgues.", "Abrir la página oficial", old);
        else if (all.Count > 0) add("video", name, "Bien", "Al día: tiene " + Math.Max(0, all[0].Days) + (all[0].Days == 1 ? " día" : " días"), all[0].Name + ", versión " + all[0].Version + ".", "", all[0]);
    }
    private static void Crashes(Action<string, string, string, string, string, string, object> add)
    {
        List<Crash> all = CrashBook.Report(); int blue = all.Count(one => one.Kind == "Pantalla azul"), cut = all.Count(one => one.Kind == "Se apagó de golpe"); List<Crash> apps = all.FindAll(one => one.Kind == "Se cerró" || one.Kind == "No respondió"); Crash repeat = apps.Find(one => one.Times >= 3); bool screen = all.Exists(one => one.Kind == "Video");
        string result = blue > 0 ? blue + One(blue, " pantalla azul", " pantallas azules") : cut > 0 ? "Se apagó de golpe " + cut + One(cut, " vez", " veces") : screen ? "Se colgó la placa de video" : repeat != null ? repeat.Name + " se cerró " + repeat.Times + " veces" : apps.Count > 0 ? "Solo fallas sueltas" : "Sin fallas en 30 días";
        add("cuelgues", "Cuelgues y pantallas azules", blue > 0 ? "Mal" : cut > 0 || screen || repeat != null ? "Mirar" : "Bien", result, all.Count > 0 ? "Lo más importante de los últimos 30 días: " + all[0].Name + ". " + all[0].Text : "Windows no anotó pantallas azules, apagones ni programas que se cerraran solos.", all.Count > 0 ? "Ver el detalle" : "", all);
    }
    private static void Battery(string folder, Action<string, string, string, string, string, string, object> add)
    {
        BatteryReport one = BatteryReport.Read(folder); if (one == null) return; add("bateria", "Batería", one.Health < 70 ? "Mirar" : "Bien", "Guarda el " + one.Health + " % de cuando era nueva", (one.Cycles > 0 ? "Tuvo " + one.Cycles + " cargas completas. " : "") + (one.Health < 70 ? "Ya dura bastante menos: pensá en cambiarla. " : "") + "Lo que más la gasta es el brillo y los programas que trabajan de fondo.", "Ver qué la gasta", one);
    }
    private static void Changed(string folder, Action<string, string, string, string, string, string, object> add)
    {
        bool first = !File.Exists(Path.Combine(folder, "cambios.json")); if (first || ChangeLog.Due(folder, DateTime.Now.AddHours(19))) ChangeLog.Update(folder, ChangeLog.Look(), DateTime.Now); List<PcChange> all = ChangeLog.All(folder); int week = all.Count(one => (DateTime.Now - one.When).TotalDays <= 7);
        add("cambios", "¿Qué cambió en mi PC?", "Info", all.Count == 0 ? "Anoto desde hoy" : week == 0 ? "Nada en los últimos 7 días" : week == 1 ? "1 cambio en 7 días" : week + " cambios en 7 días", "Una vez por día anoto qué programas, controladores, servicios, tareas y partes de Windows aparecieron, cambiaron o se fueron. Sirve para saber qué pasó antes de que algo empezara a andar mal.", all.Count > 0 ? "Ver los cambios" : "", all);
    }
    private static void Rest(Action<string, string, string, string, string, string, object> add)
    {
        bool battery = false; try { battery = System.Windows.Forms.SystemInformation.PowerStatus.PowerLineStatus == System.Windows.Forms.PowerLineStatus.Offline; } catch (Exception) { }
        SleepFacts one = SleepBook.Read(battery); string[] said = one.Say(); add("suspension", "¿Por qué no se suspende?", said[0], said[1], said[2], "Ver qué la despierta", one);
    }
    private static void Drift(string folder, Action<string, string, string, string, string, string, object> add)
    {
        WindowsDrift.Watch(folder); WindowsDrift drift = WindowsDrift.Read(folder); int count = drift.Tweaks.Count; const string name = "Después de actualizar Windows";
        if (count > 0) add("windows", name, "Mirar", count == 1 ? "Windows cambió 1 ajuste tuyo" : "Windows cambió " + count + " ajustes tuyos", "Después de la última actualización, esto ya no está como lo dejé: " + string.Join(", ", drift.Tweaks.Select(one => Idioma.T(one.Name))) + ".", "Ver qué cambió", drift);
        else add("windows", name, "Bien", "Tus ajustes siguen como los dejaste", "Después de cada actualización de Windows reviso los ajustes que hice, porque a veces los vuelve atrás. Si pasa, te aviso.", "", null);
    }
    private static void Leaks(Action<string, string, string, string, string, string, object> add)
    {
        List<Leaking> all = Leaking.Read(); const string name = "Memoria que no para de crecer"; if (all.Count > 0) add("fuga", name, "Mirar", all[0].Name + " ya usa " + Data.Size(all[0].Now), "Hace " + all[0].Hours + " horas usaba " + Data.Size(all[0].Before) + " y no paró de crecer. Reiniciarlo la libera; actualizarlo suele arreglarlo.", "Ver y reiniciar", all);
        else add("fuga", name, "Bien", "Ningún programa sospechoso", "Miro si algún programa pide cada vez más memoria durante horas y no la devuelve. Solo cuento mientras estoy abierto.", "", null);
    }
    private static void Clash_(Action<string, string, string, string, string, string, object> add)
    {
        List<Clash> all = Clashes.Look(); Clash first = all.Find(one => one.Bad) ?? all.FirstOrDefault(); if (first == null) { add("conflictos", "Programas que se pisan", "Bien", "No encontré ninguno", "Miro si hay dos programas abiertos manejando lo mismo: ventiladores, placa de video, luces u optimización.", "", all); return; }
        add("conflictos", "Programas que se pisan", first.Bad ? "Mirar" : "Info", first.Job + ": " + string.Join(", ", first.Names.ToArray()), first.Why, "Ver cuáles", all);
    }
    private static void Limits(Action<string, string, string, string, string, string, object> add)
    {
        List<HiddenLimit> all = LimitFacts.Read(null).Check(); HiddenLimit bad = all.Find(one => one.Bad); if (bad != null) add("frenos", "Frenos ocultos", "Mirar", bad.What, bad.Fix, "Ver qué revisé", all); else if (all.Count > 0) add("frenos", "Frenos ocultos", "Bien", "Tu equipo trabaja a su velocidad", "Miro si la memoria, el procesador o el monitor están por debajo de lo que pueden dar.", "Ver qué revisé", all);
    }
    private static void Advice(string folder, Action<string, string, string, string, string, string, object> add) { List<Upgrade> all = Upgrade.Advice(UpgradeFacts.Read(folder)); Upgrade first = all.Find(one => one.State == "Conviene"); add("mejorar", "¿Qué me conviene mejorar?", "Info", first != null ? first.What : "No hace falta gastar", first != null ? first.Why : "Por lo que medí, ninguna pieza te está frenando.", "Ver pieza por pieza", all); }
    private static void Guard(Action<string, string, string, string, string, string, object> add)
    {
        DefenderState state = DefenderState.Read(); string other = null; if (state.On != true) try { foreach (Hashtable one in WinQuery.Ask(@"root\SecurityCenter2", "SELECT displayName, productState FROM AntivirusProduct", "displayName", "productState")) if (other == null && !Programs.Like(Read_.Text(one["displayName"]), "Defender") && (WinQuery.Long(one["productState"]) & 0x1000) != 0) other = Read_.Text(one["displayName"]); } catch (Exception) { }
        if (state.On == true) add("antivirus", "Antivirus", "Bien", "Defender te está cuidando", "La protección en tiempo real de Windows está encendida.", "", null);
        else if (state.Other || other != null) add("antivirus", "Antivirus", "Bien", other != null ? "Te cuida " + other : "Te cuida otro antivirus", "Con otro antivirus a cargo, Defender se apaga solo. Es lo normal.", "", null);
        else if (state.On == false) add("antivirus", "Antivirus", "Mal", "Defender está apagado", "La PC está sin antivirus. Encendelo apenas termines lo que estabas haciendo.", "Encender", null);
    }
    private static void Devices(Action<string, string, string, string, string, string, object> add)
    {
        List<BadDevice> all = BadDevice.Read(), real = all.FindAll(one => !one.Virtual); const string name = "Dispositivos y controladores"; if (real.Count > 0) add("dispositivos", name, "Mirar", real.Count == 1 ? real[0].Name + " no anda bien" : real.Count + " dispositivos no andan bien", real[0].Name + ": " + real[0].Reason, "Ver y arreglar", all);
        else add("dispositivos", name, "Bien", "Todos andan bien", "Windows no avisa de ningún controlador faltante ni de piezas que fallen.", all.Count > 0 ? "Ver el detalle" : "", all);
    }
    private static void Copies(string folder, Action<string, string, string, string, string, string, object> add)
    {
        var copy = new FolderCopy(folder); const string name = "Copia de tus carpetas"; if (!copy.Ready) { add("copias", name, "Info", "Sin configurar", "Copio las carpetas que elijas a otro disco y te aviso si hace mucho que no lo hacés. Si se rompe el disco principal, no perdés tus cosas.", "Elegir carpetas", null); return; } int days = copy.Days;
        add("copias", name, copy.Late ? "Mirar" : "Bien", days < 0 ? "Todavía no hiciste ninguna" : days == 0 ? "La última es de hoy" : days == 1 ? "La última es de ayer" : "La última es de hace " + days + " días", CopyDrive.Find(copy.Serial, copy.Unit, CopyDrive.All()) == null ? "No encuentro el disco de la copia: conectalo antes de copiar." : "Copio solo lo nuevo y lo que cambió. Lo que borres del original queda en la copia.", "Copiar o cambiar", null);
    }
    private static void Extensions(Action<string, string, string, string, string, string, object> add) { List<Extension> all = Extension.All(); if (all.Count > 0) add("extensiones", "Extensiones del navegador", "Info", all.Count(one => one.On) + " activas; " + all.Count(one => one.On && one.Wide) + " ven todas las páginas", "Una extensión que ve todas las páginas también ve lo que escribís en ellas. Quitá las que no uses o no reconozcas, desde el navegador.", "Ver la lista", all); }
    private static void Installs(string folder, Hashtable settings, Action<string, string, string, string, string, string, object> add) { List<InstallNote> notes = InstallBook.Notes(folder); if (Read_.Yes(settings["VigilarInstalaciones"])) add("instalaciones", "Qué deja cada instalación", "Info", notes.Count == 1 ? "1 programa anotado" : notes.Count > 0 ? notes.Count + " programas anotados" : "Vigilando desde ahora", "Cuando instalás un programa anoto qué carpetas y claves aparecen, para encontrar sus restos el día que lo quites. Solo cuento mientras estoy abierto.", notes.Count > 0 ? "Ver lo anotado" : "", notes); }
    private static void Games(string folder, Action<string, string, string, string, string, string, object> add)
    {
        List<GameHistory> all = GameHistory.Read(folder).FindAll(one => one.Sessions > 0); GameHistory worse = all.Find(one => one.Trend.Verdict == "Peor"); const string name = "Cómo andan tus juegos", button = "Ver el historial";
        if (worse != null) add("juegos", name, "Mirar", worse.Name + " anda peor que antes", worse.Name + ": " + worse.Text + ". Puede ser una actualización del juego, el controlador de video, calor o que subiste la calidad.", button, null); else if (all.Count > 0) add("juegos", name, "Bien", "Ninguno anda peor que antes", "Comparo las últimas partidas de cada juego con las anteriores.", button, null);
    }
    private static void Saves(string folder, Action<string, string, string, string, string, string, object> add)
    {
        Hashtable plan = Data.Read(Path.Combine(folder, "guardados.json")); if (!Read_.Tables(plan["Lugares"]).Exists(one => Read_.Text(one["Ruta"]).Length > 0) || (Read_.Text(plan["Serie"]).Length == 0 && Read_.Text(plan["Unidad"]).Length == 0)) return; string failed = Read_.Text(plan["Error"]); const string name = "Copia de partidas", button = "Ver y copiar";
        if (failed.Length > 0) add("partidas", name, "Mirar", "La última copia no salió completa", "No pude copiar " + failed, button, null); else add("partidas", name, "Bien", plan["Ultima"] != null ? "La última es de " + Data.Age(plan["Ultima"]) : "Todavía no hiciste ninguna", "Copio las partidas guardadas de tus juegos a otro disco cuando cambian.", button, null);
    }
}
