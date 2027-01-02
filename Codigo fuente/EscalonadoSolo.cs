using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;

// Arranque escalonado automático: mide qué programas frenan el encendido y los pasa solo a «Abrir después».
// El criterio, en orden:
//   1. Carga de cada uno en cada encendido: segundos de procesador más lo que tarda el disco en darle lo que lee, contando a sus ayudantes.
//   2. La mediana de los últimos cinco encendidos, desde que el programa aparece: un día de actualización no lo condena. Con uno solo no decide.
//   3. Pesa de verdad desde 3 segundos; en una PC que queda libre enseguida, desde 5, y en una lenta o con disco rígido, desde 2. Si lo usás mucho, el doble: querés tenerlo pronto.
//   4. Nunca lo que hace falta desde el principio: Windows, seguridad, sonido, teclados y mouse, ventiladores, redes privadas, control remoto, contraseñas, accesibilidad e IA.
//   5. Hasta seis en total, del más pesado al más liviano. Se abren al revés: primero los que más usás y los livianos, así el pesado no demora a nadie.
//   6. Aprende: si abrís uno vos antes de que le toque, pasa adelante; si te pasa seguido, vuelve a abrirse con Windows.
//   7. Se controla: después de cuatro encendidos compara con los de antes. Si la PC no queda libre más rápido, los devuelve.
//   8. El primero se abre apenas la PC suele quedar libre, entre 30 y 60 segundos.
//   9. Lo que sacás vos de la lista no vuelve a entrar.

public sealed class HeavyStart { public StartupEntry Entry; public double Load; public int Boots; public bool Often; }

public static class AutoPace
{
    public const int Most = 6, Least = 2; 
    private const string Needed = @"afterburner|rtss|rivatuner|fan ?control|speedfan|argus monitor|icue|corsair|nzxt|armou?ry|openrgb|signalrgb|liquidctl|nvidia|radeon|\bamd\b|advanced micro devices|\bintel\b|logi(tech|options|_|\b)|lghub|razer|synapse|steelseries|hyperx|ngenuity|wacom|huion|xp-?pen|autohotkey|powertoys|joytokey|ds4windows|rewasd|\bosk\b|tabtip|nvda|jaws|magnif|\bvpn|vpn\b|wireguard|tailscale|zerotier|hamachi|cloudflare warp|anydesk|teamviewer|rustdesk|parsec|sunshine|keepass|bitwarden|1password|audio|voicemeeter|equalizer|comfyui|ollama|lm ?studio|koboldcpp|diffusion|forge";
    private static readonly string[] helpers = { "update", "cmd", "rundll32", "powershell", "explorer", "wscript" };

    private static string File_(string folder) { return Path.Combine(folder, "escalonado.json"); }
    public static List<Hashtable> Placed(string folder) { return Read_.Tables(Data.Read(File_(folder))["Puestos"]); }
    private static List<string> Refused(Hashtable state) { return Memory_.Texts(state, "Rechazados"); }
    private static void Change(string folder, Action<Hashtable> with) { Data.Update(File_(folder), old => { var all = old as Hashtable ?? new Hashtable(StringComparer.CurrentCultureIgnoreCase); with(all); return all; }); }
    private static bool Same(string a, string b) { return string.Equals(a, b, StringComparison.OrdinalIgnoreCase); }

    // ---- El criterio

    // Cuánto tarda en quedar libre al prender: la mediana de los últimos cinco.
    public static int Settles(List<Hashtable> boots) { return boots.Count == 0 ? 0 : (int)Math.Round(Read_.Middle(Read_.Last(boots, 5).Select(one => (double)Read_.Int(one["Segundos"])))); }
    public static double Limit(List<Hashtable> boots, bool slowDisk, bool often) { int takes = Settles(boots); double least = slowDisk || takes >= 75 ? 2 : takes > 0 && takes <= 20 ? 5 : 3; return often ? 2 * least : least; }

    public static double LoadOf(double cpu, double bytes, bool slowDisk) { return cpu + bytes / 1048576 / (slowDisk ? 40 : 400); }
    public static bool IsNeeded(StartupEntry one)
    {
        string file = ""; try { file = Path.GetFileNameWithoutExtension(one.Program ?? ""); } catch (ArgumentException) { } return Regex.IsMatch(one.Name + " " + file + " " + one.Publisher, Needed, RegexOptions.IgnoreCase);
    }
    // Un programa y sus ayudantes: «steam» también es «steamwebhelper».
    private static bool Owns(List<string> names, string title, Hashtable seen)
    {
        string process = Read_.Text(seen["Proceso"]); return Same(Read_.Text(seen["Nombre"]), title) || names.Exists(one => Same(one, process) || (one.Length >= 4 && process.StartsWith(one, StringComparison.OrdinalIgnoreCase)));
    }
    // La carga de siempre de uno, y en cuántos encendidos se basa. Los que no figuran entre los que más trabajaron cuentan como cero.
    public static double Usual(StartupEntry item, List<Hashtable> boots, bool slowDisk, out int count)
    {
        var names = new List<string>(); if (!string.IsNullOrEmpty(item.Program)) try { names.Add(Path.GetFileNameWithoutExtension(item.Program)); } catch (ArgumentException) { }
        foreach (Match m in Regex.Matches(item.Command ?? "", "([^\\\\/\"\\s]+)\\.exe")) names.Add(m.Groups[1].Value); if (item.Kind == "Store") names.Add(item.Name); names.RemoveAll(one => one.Length == 0 || Array.Exists(helpers, x => Same(x, one)));
        var loads = new List<double>(); foreach (Hashtable boot in Read_.Last(boots, 5))
        {
            List<Hashtable> own = Read_.Tables(boot["Programas"]).FindAll(one => Owns(names, item.Name, one)); if (own.Count == 0 && loads.Count == 0) continue;
            loads.Add(own.Sum(one => LoadOf(Read_.Number(one["Cpu"]), Data.Long(one["Leido"]), slowDisk)));
        }
        count = loads.Count; return count == 0 ? 0 : Math.Round(Read_.Middle(loads), 1);
    }
    // Los que conviene pasar ahora, del más pesado al más liviano. room: cuántos lugares quedan.
    public static List<HeavyStart> Judge(List<StartupEntry> items, List<Hashtable> boots, bool slowDisk, ICollection<string> refused, int room)
    {
        var found = new List<HeavyStart>();
        foreach (StartupEntry one in items)
        {
            if (!Paced.Can(one) || IsNeeded(one) || refused.Any(x => Same(x, one.Mark))) continue; int count; double load = Usual(one, boots, slowDisk, out count); bool often = one.Level == "Mucho";
            if (count >= Least && load >= Limit(boots, slowDisk, often)) found.Add(new HeavyStart { Entry = one, Load = load, Boots = count, Often = often });
        }
        return found.OrderByDescending(one => one.Load).ThenBy(one => one.Entry.Name, StringComparer.CurrentCultureIgnoreCase).Take(Math.Max(0, room)).ToList();
    }

    // Por qué sí o por qué no, de cada uno que se abre solo o que abro después.
    public static List<string> Explain(string folder, List<StartupEntry> items, bool slowDisk)
    {
        List<Hashtable> boots = BootBook.All(folder), placed = Placed(folder); List<string> refused = Refused(Data.Read(File_(folder))); List<PacedEntry> list = Paced.Read(folder); var rows = new List<KeyValuePair<double, string>>();
        foreach (StartupEntry one in items)
        {
            bool later = !one.On && Paced.Has(list, one.Mark); if (!one.On && !later) continue; double? was = LoadOfPlaced(placed, one.Mark); int count = 0; double load = was ?? Usual(one, boots, slowDisk, out count); bool often = one.Level == "Mucho", known = was != null || count >= Least;
            string why = later ? was != null ? "ya lo abro después, lo elegí yo" : "ya lo abro después, lo elegiste vos" : one.Careful || IsNeeded(one) ? "hace falta desde el principio" : !Paced.Can(one) ? "su programa ya no existe" : refused.Exists(x => Same(x, one.Mark)) ? Motive(folder, one.Mark) : !known ? "todavía lo estoy midiendo" : load >= Limit(boots, slowDisk, often) ? "frena el encendido: conviene abrirlo después" : often && load >= Limit(boots, slowDisk, false) ? "pesa, pero lo usás mucho" : "es liviano";
            rows.Add(new KeyValuePair<double, string>(known ? load : 0, one.Name + ": " + (known && load > 0 ? load.ToString("0.#") + " s, " : "") + Idioma.T(why)));
        }
        return rows.OrderByDescending(one => one.Key).Select(one => one.Value).ToList();
    }

    private static string Motive(string folder, string mark) { var why = Data.Read(File_(folder))["Motivos"] as Hashtable; string one = why == null ? null : why[mark] as string; return one == "enseguida" ? "lo abrís enseguida: se queda con Windows" : one == "no-sirvio" ? "probé abrirlo después y no cambió nada" : "lo sacaste vos, no insisto"; }

    // ---- Aprender y controlarse

    // Lo de la última sesión, una sola vez: a cuáles te adelantaste. Quedan las últimas cinco de cada uno.
    private static void Watch(string folder)
    {
        List<string> early = Paced.Hurried(folder); if (early.Count == 0 || Placed(folder).Count == 0) return; List<string> done = Paced.Opened(folder);
        Change(folder, all =>
        {
            if (Read_.Text(all["Sesion"]) == early[0]) return; List<Hashtable> list = Read_.Tables(all["Puestos"]);
            foreach (Hashtable one in list) { string mark = Read_.Text(one["Marca"]); if (!done.Exists(x => Same(x, mark))) continue; var last = new List<object>(Data.Many(one["Adelantos"])); last.Add(early.Skip(1).Any(x => Same(x, mark))); if (last.Count > 5) last.RemoveAt(0); one["Adelantos"] = last.ToArray(); }
            all["Puestos"] = list.ToArray<object>(); if (done.Count > 0) all["Sesion"] = early[0];
        });
    }
    private static int Early(Hashtable one) { return Data.Many(one["Adelantos"]).Count(x => x is bool && (bool)x); }
    // ¿Sirvió? Nada, si todavía no se sabe: hacen falta tres encendidos de antes y cuatro de después.
    public static bool? Helped(List<Hashtable> boots, DateTime since)
    {
        List<Hashtable> before = Read_.Last(boots.FindAll(one => Read_.When(one["Fecha"]) < since), 5), after = Read_.Last(boots.FindAll(one => Read_.When(one["Fecha"]) >= since), 5); if (before.Count < 3 || after.Count < 4) return null; return Settles(after) < Settles(before);
    }
    // Los que tienen que volver a abrirse con Windows, y por qué.
    private static Dictionary<string, string> Return(string folder, List<Hashtable> boots)
    {
        var back = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase); foreach (Hashtable one in Placed(folder)) { if (Early(one) >= 3) back[Read_.Text(one["Marca"])] = "enseguida"; else if (Helped(boots, Read_.When(one["Fecha"])) == false) back[Read_.Text(one["Marca"])] = "no-sirvio"; } return back;
    }

    // ---- Aplicarlo

    public sealed class Result { public List<HeavyStart> Added = new List<HeavyStart>(); public List<string> Failed = new List<string>(), Returned = new List<string>(); public int Waiting; }
    // ¿Hay un encendido nuevo desde la última vez que miró?
    public static bool Due(string folder) { List<Hashtable> boots = BootBook.All(folder); return boots.Count >= Least && Read_.Text(Data.Read(File_(folder))["Mirado"]) != Read_.Text(boots[boots.Count - 1]["Fecha"]); }
    public static List<HeavyStart> Look(string folder, List<StartupEntry> items, bool slowDisk)
    {
        return Judge(items, BootBook.All(folder), slowDisk, Refused(Data.Read(File_(folder))), Most - Placed(folder).Count);
    }
    // Uno que puso solo y ya no está en la lista lo sacaste vos: no insiste. Devuelve los que volvieron a encenderse por su cuenta, al actualizarse por ejemplo.
    private static List<StartupEntry> Learn(string folder, List<StartupEntry> items)
    {
        List<Hashtable> placed = Placed(folder); var again = new List<StartupEntry>(); if (placed.Count == 0) return again; List<PacedEntry> list = Paced.Read(folder); var left = new List<Hashtable>(); var out_ = new List<string>();
        foreach (Hashtable one in placed)
        {
            string mark = Read_.Text(one["Marca"]); StartupEntry item = items.Find(x => Same(x.Mark, mark)); bool listed = Paced.Has(list, mark);
            if (item == null) continue; if (!item.On && listed) { left.Add(one); continue; }
            if (!listed || Startup.Chosen(item)) { out_.Add(mark); if (listed) Paced.Drop(folder, item); } else { left.Add(one); again.Add(item); }
        }
        if (left.Count != placed.Count) Change(folder, all => { all["Puestos"] = left.ToArray<object>(); Memory_.AddTo(all, "Rechazados", out_); }); return again;
    }
    // asks: Windows va a preguntar. Solo, nunca hace aparecer ese cartel; cuando lo pedís vos, sí.
    public static Result Run(string folder, List<StartupEntry> items, bool slowDisk, bool asks)
    {
        var made = new Result(); List<Hashtable> boots = BootBook.All(folder); Watch(folder); bool moved = Placed(folder).Count > 0; if (boots.Count >= 3) Paced.SetFirst(folder, Math.Max(30, Math.Min(Paced.First, Settles(boots) + 15)));
        foreach (var one in Return(folder, boots))
        {
            StartupEntry item = items.Find(x => Same(x.Mark, one.Key)); if (item == null || item.On || !Paced.Has(Paced.Read(folder), one.Key) || (item.Admin && asks) || Startup.Switch(folder, new List<StartupEntry> { item }, true)[0] != null) continue; item.On = true; made.Returned.Add(item.Name);
            Change(folder, all => { all["Puestos"] = Read_.Tables(all["Puestos"]).FindAll(x => !Same(Read_.Text(x["Marca"]), one.Key)).ToArray<object>(); Memory_.AddTo(all, "Rechazados", new[] { one.Key }); var why = all["Motivos"] as Hashtable ?? new Hashtable(StringComparer.OrdinalIgnoreCase); why[one.Key] = one.Value; all["Motivos"] = why; });
        }
        foreach (StartupEntry one in Learn(folder, items)) if (!one.Admin || !asks) Paced.Delay(folder, one);
        foreach (HeavyStart one in Look(folder, items.FindAll(x => LoadOfPlaced(Placed(folder), x.Mark) == null), slowDisk))
        {
            if (one.Entry.Admin && asks) { made.Waiting++; continue; } if (Paced.Delay(folder, one.Entry) != null) { made.Failed.Add(one.Entry.Name); continue; } made.Added.Add(one);
            Change(folder, all => { List<Hashtable> list = Read_.Tables(all["Puestos"]); list.RemoveAll(x => Same(Read_.Text(x["Marca"]), one.Entry.Mark)); list.Add(new Hashtable { { "Marca", one.Entry.Mark }, { "Nombre", one.Entry.Name }, { "Carga", one.Load }, { "Seguido", one.Often }, { "Fecha", DateTime.Now.ToString("o") } }); all["Puestos"] = list.ToArray<object>(); });
        }
        if (boots.Count > 0) Change(folder, all => all["Mirado"] = Read_.Text(boots[boots.Count - 1]["Fecha"]));
        if (moved || made.Added.Count > 0) Order(folder); if (made.Added.Count > 0) { Records.Log(folder, "Arranque escalonado solo", string.Join(", ", made.Added.ConvertAll(one => one.Entry.Name).ToArray()), 0, "los que más frenaban el encendido"); } return made;
    }
    // Primero los que elegiste vos, en tu orden; después los que solés abrir antes de su turno, los que más usás y los más livianos.
    private static void Order(string folder)
    {
        List<Hashtable> placed = Placed(folder); Func<PacedEntry, double> turn = one => { Hashtable own = placed.Find(x => Same(Read_.Text(x["Marca"]), one.Mark)); return own == null ? -1 : (Early(own) >= 2 ? 0 : 1000000) + (Read_.Yes(own["Seguido"]) ? 0 : 100000) + Read_.Number(own["Carga"]); }; Paced.Sort(folder, turn);
    }
    // Si los ponés vos a mano, o dejo de abrirlos yo, ya no cuentan como puestos solos. Lo que habías rechazado se olvida solo si lo elegís vos.
    public static void Forget(string folder, string mark)
    {
        if (!File.Exists(File_(folder))) return; Change(folder, all => { all["Puestos"] = Read_.Tables(all["Puestos"]).FindAll(one => mark != null && !Same(Read_.Text(one["Marca"]), mark)).ToArray<object>(); if (mark != null) all["Rechazados"] = Refused(all).FindAll(one => !Same(one, mark)).ToArray(); });
    }
    // La carga que tenía uno que puso solo, o nada.
    public static double? LoadOfPlaced(List<Hashtable> placed, string mark) { Hashtable one = placed.Find(x => Same(Read_.Text(x["Marca"]), mark)); return one == null ? (double?)null : Read_.Number(one["Carga"]); }
}
