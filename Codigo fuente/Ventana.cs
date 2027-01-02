using System;
using System.Collections;
using System.Collections.Generic;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Text;
using System.Threading;
using System.Windows.Forms;

// Prueba de la ventana entera en C#, sin cargar PowerShell: el marco de siempre y la página Historial. Se abre con --nativa. Guarda el tema elegido y lo que hagas en Limpieza, Sugerencias y Cuarentena.

// ---------------------------------------------------------------- Los archivos de datos

public static class Data
{
    // Lo mismo que deja Read-Json: tablas que no distinguen mayúsculas, listas, textos, números, sí o no.
    public static object Parse(string text)
    {
        int at = 0; object value = Value(text, ref at); Blank(text, ref at);
        if (at != text.Length) throw new FormatException("Sobra texto en " + at);
        return value;
    }
    private static void Blank(string t, ref int at) { while (at < t.Length && (t[at] <= ' ' || t[at] == '\uFEFF')) at++; }
    private static object Value(string t, ref int at)
    {
        Blank(t, ref at); if (at >= t.Length) throw new FormatException("Se cortó");
        char c = t[at];
        if (c == '{')
        {
            var table = new Hashtable(StringComparer.CurrentCultureIgnoreCase); at++; Blank(t, ref at);
            if (at < t.Length && t[at] == '}') { at++; return table; }
            while (true)
            {
                Blank(t, ref at); string key = Text(t, ref at); Blank(t, ref at); Need(t, ref at, ':'); table[key] = Value(t, ref at); Blank(t, ref at);
                if (at < t.Length && t[at] == ',') { at++; continue; }
                Need(t, ref at, '}'); return table;
            }
        }
        if (c == '[')
        {
            var list = new List<object>(); at++; Blank(t, ref at);
            if (at < t.Length && t[at] == ']') { at++; return new object[0]; }
            while (true)
            {
                list.Add(Value(t, ref at)); Blank(t, ref at);
                if (at < t.Length && t[at] == ',') { at++; continue; }
                Need(t, ref at, ']'); return list.ToArray();
            }
        }
        if (c == '"') return Text(t, ref at);
        int from = at; while (at < t.Length && ",]} \t\r\n".IndexOf(t[at]) < 0) at++;
        string word = t.Substring(from, at - from); long whole; double real;
        if (word == "true") return true; if (word == "false") return false; if (word == "null") return null;
        if (long.TryParse(word, NumberStyles.AllowLeadingSign, CultureInfo.InvariantCulture, out whole)) return whole;
        if (double.TryParse(word, NumberStyles.Float, CultureInfo.InvariantCulture, out real)) return real;
        throw new FormatException("No entiendo «" + word + "»");
    }
    private static void Need(string t, ref int at, char c) { if (at >= t.Length || t[at] != c) throw new FormatException("Falta " + c + " en " + at); at++; }
    private static string Text(string t, ref int at)
    {
        Need(t, ref at, '"'); var made = new StringBuilder();
        while (at < t.Length)
        {
            char c = t[at++]; if (c == '"') return made.ToString();
            if (c != '\\') { made.Append(c); continue; }
            if (at >= t.Length) break;
            c = t[at++];
            if (c == 'u') { if (at + 4 > t.Length) break; made.Append((char)int.Parse(t.Substring(at, 4), NumberStyles.HexNumber, CultureInfo.InvariantCulture)); at += 4; }
            else made.Append(c == 'n' ? '\n' : c == 'r' ? '\r' : c == 't' ? '\t' : c == 'b' ? '\b' : c == 'f' ? '\f' : c);
        }
        throw new FormatException("Texto sin cerrar");
    }

    // Ocupado o dañado: vacío. Para guardar se usa Change, que ante la duda no escribe.
    public static Hashtable Read(string path)
    {
        try { string text = Shared(path); return (text.Trim().Length > 0 ? Parse(text) as Hashtable : null) ?? new Hashtable(StringComparer.CurrentCultureIgnoreCase); }
        catch (Exception) { return new Hashtable(StringComparer.CurrentCultureIgnoreCase); }
    }
    // El mismo turno que toma el motor con cada archivo: de a uno, y pasados tres segundos se sigue sin turno. El mismo hilo puede pedirlo dos veces.
    private static T Turn<T>(string path, Func<T> work)
    {
        using (var turn = new Mutex(false, "Local\\LimpiadorIA-datos-" + path.ToLowerInvariant().Replace('\\', '_').Replace('/', '_').Replace(':', '_')))
        {
            bool mine; try { mine = turn.WaitOne(3000); } catch (AbandonedMutexException) { mine = true; }
            try { return work(); } finally { if (mine) turn.ReleaseMutex(); }
        }
    }
    private static T Again<T>(Func<T> work) { for (int i = 0; ; i++) try { return work(); } catch (IOException) { if (i >= 25) throw; Thread.Sleep(40); } }
    public static string Shared(string path)
    {
        if (!File.Exists(path)) return "";
        return Turn(path, () => Again(() => { using (var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete)) using (var reader = new StreamReader(stream, Encoding.UTF8)) return reader.ReadToEnd(); }));
    }

    public static string Write(object value) { var made = new StringBuilder(); Put(made, value, 0); return made.ToString(); }
    private static void Put(StringBuilder made, object value, int deep)
    {
        var table = value as IDictionary; var list = value as Array; string line = "\r\n" + new string(' ', 2 * deep + 2), last = "\r\n" + new string(' ', 2 * deep); bool first = true;
        if (value == null) made.Append("null");
        else if (value is bool) made.Append((bool)value ? "true" : "false");
        else if (table != null) { made.Append('{'); foreach (DictionaryEntry one in table) { made.Append(first ? line : "," + line); first = false; Quote(made, (string)one.Key); made.Append(": "); Put(made, one.Value, deep + 1); } made.Append(first ? "}" : last + "}"); }
        else if (list != null) { made.Append('['); foreach (object one in list) { made.Append(first ? line : "," + line); first = false; Put(made, one, deep + 1); } made.Append(first ? "]" : last + "]"); }
        else if (value is double) made.Append(((double)value).ToString("R", CultureInfo.InvariantCulture));
        else if (value is int || value is long) made.Append(Convert.ToString(value, CultureInfo.InvariantCulture));
        else if (value is string) Quote(made, (string)value);
        else throw new ArgumentException("No sé guardar " + value.GetType().Name);
    }
    private static void Quote(StringBuilder made, string text)
    {
        made.Append('"');
        foreach (char c in text) if (c == '"' || c == '\\') made.Append('\\').Append(c); else if (c < ' ') made.Append("\\u").Append(((int)c).ToString("x4")); else made.Append(c);
        made.Append('"');
    }
    // Cambia un solo ajuste sobre lo que haya en el archivo en ese momento. Si no se puede leer, no escribe: perdería todos los demás.
    public static bool Change(string path, string key, object value)
    {
        try { Update(path, old => { var all = old == null ? new Hashtable(StringComparer.CurrentCultureIgnoreCase) : (Hashtable)old; all[key] = value; return all; }); return true; } catch (Exception) { return false; }
    }
    // Leer, cambiar y guardar en un solo turno: nadie escribe en el medio. Un archivo dañado frena todo antes de tocarlo.
    public static void Update(string path, Func<object, object> change)
    {
        Turn(path, () =>
        {
            string text = Shared(path); object now = change(text.Trim().Length == 0 ? null : Parse(text)); Directory.CreateDirectory(Path.GetDirectoryName(path));
            string temp = path + "." + System.Diagnostics.Process.GetCurrentProcess().Id + "-" + Thread.CurrentThread.ManagedThreadId + "v.tmp"; File.WriteAllText(temp, Write(now), new UTF8Encoding(false));
            try { return Again(() => { if (File.Exists(path)) File.Replace(temp, path, null); else File.Move(temp, path); return true; }); } finally { if (File.Exists(temp)) File.Delete(temp); }
        });
    }
    public static void Append(string path, string line)
    {
        Turn(path, () => Again(() => { Directory.CreateDirectory(Path.GetDirectoryName(path)); using (var stream = new FileStream(path, FileMode.Append, FileAccess.Write, FileShare.ReadWrite)) using (var writer = new StreamWriter(stream, new UTF8Encoding(false))) writer.WriteLine(line); return true; }));
    }

    public static object[] Many(object value) { var list = value as object[]; return list ?? (value == null ? new object[0] : new[] { value }); }
    public static long Long(object value) { return value == null ? 0 : Convert.ToInt64(value, CultureInfo.InvariantCulture); }

    // «1,5 GB», con la coma o el punto de Windows.
    public static string Size(long bytes)
    {
        string[] units = { "B", "KB", "MB", "GB", "TB" }; double value = Math.Abs((double)bytes); int unit = 0;
        while (value >= 1024 && unit < units.Length - 1) { value /= 1024; unit++; }
        return (bytes < 0 ? "-" : "") + value.ToString(unit == 0 || value >= 100 ? "N0" : "N1") + " " + units[unit];
    }
    public static string Age(object date)
    {
        if (date == null) return "nunca";
        int days = (int)Math.Round((DateTime.Now - DateTime.Parse((string)date)).TotalDays);
        return days <= 0 ? "hoy" : days == 1 ? "ayer" : days < 60 ? "hace " + days + " días" : days < 730 ? "hace " + (int)Math.Round(days / 30.0) + " meses" : "hace " + (int)Math.Round(days / 365.0) + " años";
    }
}

// ---------------------------------------------------------------- Lo que muestra Historial

public sealed class HistoryData
{
    public sealed class Free { public DateTime When; public double Bytes; }
    public sealed class Month { public DateTime When; public string Name; public long Bytes; }
    public sealed class Entry { public DateTime When; public string Action, Source, Detail; public long Bytes; }
    public sealed class Grown { public string Path; public long More, Now; public bool New; }

    private readonly object[] samples, freed;
    public HistoryData(Hashtable history) { samples = Data.Many(history["Muestras"]); freed = Data.Many(history["Liberado"]); }

    public string[] Drives(string system)
    {
        var last = samples.Length == 0 ? null : ((Hashtable)samples[samples.Length - 1])["Libre"] as Hashtable;
        if (last == null || last.Count == 0) return new[] { system };
        var names = new List<string>(); foreach (object key in last.Keys) names.Add((string)key); names.Sort(StringComparer.CurrentCultureIgnoreCase); return names.ToArray();
    }
    public List<Free> Series(string drive, int days, int max, DateTime now)
    {
        var points = new List<Free>(); DateTime limit = now.AddDays(-days);
        foreach (Hashtable sample in samples)
        {
            var all = sample["Libre"] as Hashtable; object free = all == null ? null : all[drive]; if (free == null) continue;
            DateTime when = DateTime.Parse((string)sample["Fecha"]); if (when >= limit) points.Add(new Free { When = when, Bytes = Convert.ToDouble(free, CultureInfo.InvariantCulture) });
        }
        if (points.Count <= max) return points;
        double step = (points.Count - 1) / (double)(max - 1); var some = new List<Free>(); for (int i = 0; i < max; i++) some.Add(points[(int)Math.Round(i * step)]);
        return some;
    }
    public List<Month> Months(int count, DateTime now)
    {
        var culture = Idioma.Culture; var months = new List<Month>(); DateTime first = new DateTime(now.Year, now.Month, 1).AddMonths(1 - count);
        for (int i = 0; i < count; i++) { DateTime when = first.AddMonths(i); months.Add(new Month { When = when, Name = culture.DateTimeFormat.GetMonthName(when.Month) }); }
        foreach (Hashtable record in freed)
        {
            DateTime when; if (!DateTime.TryParse(record["Fecha"] as string, out when)) continue;
            int at = (when.Year - first.Year) * 12 + when.Month - first.Month; if (at >= 0 && at < count) months[at].Bytes += Data.Long(record["Bytes"]);
        }
        foreach (Month month in months) month.Bytes = Math.Max(0, month.Bytes);
        return months;
    }
    public long ThisMonth(DateTime now)
    {
        var start = new DateTime(now.Year, now.Month, 1); long sum = 0; DateTime when;
        foreach (object one in freed) { var record = one as Hashtable; if (record != null && DateTime.TryParse(record["Fecha"] as string, out when) && when >= start) sum += Data.Long(record["Bytes"]); }
        return Math.Max(0, sum);
    }
    // Cuánto cambia por día, por mínimos cuadrados, y en cuántos días se llena. Hacen falta seis mediciones y dos días.
    public bool Forecast(string drive, long freeNow, DateTime now, out long perDay, out int? full)
    {
        perDay = 0; full = null; double sx = 0, sy = 0, sxx = 0, sxy = 0, first = 0, last = 0; int n = 0; DateTime limit = now.AddDays(-30);
        foreach (Hashtable sample in samples)
        {
            var all = sample["Libre"] as Hashtable; object free = all == null ? null : all[drive]; if (free == null) continue; DateTime when = DateTime.Parse((string)sample["Fecha"]); if (when < limit) continue;
            double x = (when - now.Date).TotalDays, y = Convert.ToDouble(free, CultureInfo.InvariantCulture); if (n == 0) first = x; last = x; n++; sx += x; sy += y; sxx += x * x; sxy += x * y;
        }
        double den = n * sxx - sx * sx; if (n < 6 || last - first < 2 || den == 0) return false;
        double slope = (n * sxy - sx * sy) / den; perDay = Convert.ToInt64(slope); if (slope < -1048576) full = Convert.ToInt32(Math.Min(int.MaxValue, freeNow / -slope)); return true;
    }
    public static string ForecastText(bool known, long perDay, int? full, bool pilot, bool low, long threshold, out bool warn)
    {
        warn = low || (known && full.HasValue && full.Value < 30);
        string text = !known ? (pilot ? "Midiendo: en unos días te digo a qué ritmo se llena." : "Con el modo autónomo te aviso antes de que se llene.") : full.HasValue && full.Value > 0 ? "A este ritmo (" + Data.Size(-perDay) + " por día) el disco se llena en " + full + " días." :
            perDay > 1048576 ? "Tu espacio libre crece " + Data.Size(perDay) + " por día. Vas bien." : "Tu espacio libre se mantiene estable.";
        return low ? "Quedan menos de " + threshold + " GB libres. " + text : text;
    }

    // Una fecha cada tanto en el eje: seis alcanzan para ubicarse.
    public static string[] Labels(List<Free> series)
    {
        var culture = Idioma.Culture; var labels = new string[series.Count]; double span = Math.Max(1, (series[series.Count - 1].When - series[0].When).TotalSeconds); string shown = "";
        for (int n = 0; n < 6; n++)
        {
            DateTime at = series[0].When.AddSeconds(span * n / 5); int near = 0; double gap = double.MaxValue;
            for (int i = 0; i < series.Count; i++) { double far = Math.Abs((series[i].When - at).TotalSeconds); if (far < gap) { gap = far; near = i; } }
            string text = series[near].When.ToString(Idioma.T("d MMM"), culture); if (text != shown) { labels[near] = text; shown = text; }
        }
        return labels;
    }
    public static string Summary(string drive, List<Free> series, List<Month> months)
    {
        var parts = new List<string>(); long total = 0; foreach (Month month in months) total += month.Bytes;
        if (series.Count >= 2)
        {
            long change = (long)(series[series.Count - 1].Bytes - series[0].Bytes); string since = series[0].When.ToString(Idioma.T("d/M"));
            parts.Add(Math.Abs(change) < 100L * 1024 * 1024 ? drive + " se mantiene igual desde el " + since + "." : drive + " tiene " + Data.Size(Math.Abs(change)) + " libres " + (change > 0 ? "más" : "menos") + " que el " + since + ".");
        }
        parts.Add(total > 0 ? "Liberé " + Data.Size(total) + " en " + months.Count + " meses." : "Todavía no liberé espacio en estos meses.");
        return string.Join(" ", parts.ToArray());
    }
    // Del más nuevo al más viejo.
    public static List<Entry> Log(string text, int max)
    {
        var entries = new List<Entry>(); var lines = new List<string>();
        foreach (string line in text.Split('\n')) { string clean = line.TrimEnd('\r'); if (clean.Length > 0) lines.Add(clean); }
        for (int i = lines.Count - 1; i >= Math.Max(0, lines.Count - max); i--)
        {
            string[] part = lines[i].Split(new[] { " | " }, 5, StringSplitOptions.None); DateTime when; long bytes; if (part.Length < 4 || !DateTime.TryParse(part[0], out when)) continue;
            long.TryParse(System.Text.RegularExpressions.Regex.Replace(part[3], @"[^\d-]", ""), out bytes);
            entries.Add(new Entry { When = when, Action = part[1], Source = part[2], Bytes = bytes, Detail = part.Length > 4 ? part[4] : "" });
        }
        return entries;
    }
    public static List<Grown> Growth(Hashtable data, long least, int top)
    {
        var found = new List<Grown>(); var before = data["Anterior"] as Hashtable; var after = data["Actual"] as Hashtable; if (before == null || after == null) return null;
        var old = before["Tamaños"] as Hashtable; var now = after["Tamaños"] as Hashtable; if (old == null || now == null) return null;
        foreach (DictionaryEntry one in now) { bool known = old.ContainsKey(one.Key); long size = Data.Long(one.Value), more = size - (known ? Data.Long(old[one.Key]) : 0); if (more >= least) found.Add(new Grown { Path = (string)one.Key, More = more, Now = size, New = !known }); }
        found.Sort((a, b) => b.More.CompareTo(a.More)); if (found.Count > top) found.RemoveRange(top, found.Count - top); return found;
    }
}

// ---------------------------------------------------------------- Cuarentena

// Lo mismo que Restore-Quarantine y Remove-Quarantine del motor.
public sealed class Quarantine
{
    private readonly string folder, list;
    public Quarantine(string folder) { this.folder = folder; list = Path.Combine(folder, "cuarentena.json"); }

    // Las versiones viejas guardaban listas adentro de listas.
    private static void Expand(object value, List<Hashtable> found)
    {
        var many = value as object[]; if (many != null) { foreach (object one in many) Expand(one, found); return; }
        var table = value as Hashtable; if (table == null) return; if (table.ContainsKey("Id")) found.Add(table); else if (table.ContainsKey("value")) Expand(table["value"], found);
    }
    private static List<Hashtable> From(object value) { var found = new List<Hashtable>(); Expand(value, found); return found; }
    // Si no se puede leer, falla: mostrarla vacía haría creer que no hay nada guardado.
    public List<Hashtable> Items() { string text = Data.Shared(list); return text.Trim().Length == 0 ? new List<Hashtable>() : From(Data.Parse(text)); }
    public static void Add(string folder, Hashtable item) { Data.Update(Path.Combine(folder, "cuarentena.json"), old => { var all = From(old); all.Add(item); return all.ToArray(); }); }
    private Hashtable Find(string id) { return Items().Find(one => (string)one["Id"] == id); }
    private void Save(string id, Hashtable changed) { Data.Update(list, old => { var all = From(old); int at = all.FindIndex(one => (string)one["Id"] == id); if (at >= 0) { if (changed == null) all.RemoveAt(at); else all[at] = changed; } return all.ToArray(); }); }

    private static bool Exists(string path) { return !string.IsNullOrEmpty(path) && (File.Exists(path) || Directory.Exists(path)); }
    private static List<Hashtable> Tables(object value) { var found = new List<Hashtable>(); foreach (object one in Data.Many(value)) { var table = one as Hashtable; if (table != null) found.Add(table); } return found; }
    private static bool On(object value) { return value is bool && (bool)value; }

    public void Restore(string id)
    {
        Hashtable item = Find(id); if (item == null) throw new InvalidOperationException("Ese elemento ya no está en la cuarentena.");
        List<Hashtable> stored = Tables(item["Elementos"]).FindAll(one => !string.IsNullOrEmpty(one["Guardado"] as string)), registry = Tables(item["Registro"]), pending = new List<Hashtable>();
        if (!stored.Exists(one => Exists((string)one["Guardado"])) && (stored.Count > 0 || registry.Count == 0)) throw new InvalidOperationException("No encuentro sus archivos en la cuarentena. Si están en una unidad externa, conectala y probá de nuevo.");
        foreach (Hashtable one in stored) if (!On(one["Mezclar"]) && Exists(one["Original"] as string)) throw new InvalidOperationException("Ya existe algo en " + one["Original"] + ". Movelo o renombralo antes de restaurar.");
        var errors = new List<string>(); List<object> left = new List<object>(), keys = new List<object>(); var from_ = new Dictionary<Hashtable, Hashtable>();
        foreach (Hashtable one in stored)
        {
            string from = (string)one["Guardado"], to = (string)one["Original"]; if (!Exists(from)) continue; if (On(one["Mezclar"])) { try { Merge(from, to, item["Nombre"] as string); } catch (Exception fault) { errors.Add(fault.Message); left.Add(one); } continue; }
            try { Directory.CreateDirectory(Path.GetDirectoryName(to)); if (File.Exists(from)) File.Move(from, to); else Directory.Move(from, to); }
            catch (Exception fault)
            {
                // Lo que estaba en Archivos de programa vuelve con permiso de administrador.
                if (fault is UnauthorizedAccessException && item["Categoria"] as string == "restos") { var ask = new Hashtable { { "Tipo", "Elemento" }, { "Ruta", to }, { "Guardado", from } }; from_[ask] = one; pending.Add(ask); } else { errors.Add(to + ": " + fault.Message); left.Add(one); }
            }
        }
        foreach (Hashtable step in registry) { if (On(step["Admin"])) { pending.Add(step); continue; } try { AppRules.Restore(step, ""); } catch (Exception fault) { errors.Add(step["Ruta"] + ": " + fault.Message); keys.Add(step); } }
        if (pending.Count > 0)
        {
            string[] answers = null; try { answers = Raised.Ask(folder, "restaurar", pending.ToArray()); } catch (Exception) { errors.Add("Hacía falta permiso de administrador para devolver una parte."); }
            for (int i = 0; i < pending.Count; i++) { string said = answers == null ? "" : i < answers.Length ? answers[i] : "no se pudo"; if (answers != null && said.Length == 0) continue; if (said.Length > 0) errors.Add(pending[i]["Ruta"] + ": " + said); Hashtable own; if (from_.TryGetValue(pending[i], out own)) left.Add(own); else keys.Add(pending[i]); }
        }
        if (left.Count > 0 || keys.Count > 0) { item["Elementos"] = left.ToArray(); item["Registro"] = keys.ToArray(); Save(id, item); if (errors.Count > 4) errors.RemoveRange(4, errors.Count - 4); throw new InvalidOperationException(string.Join("\n", errors.ToArray()) + "\nLo que falta sigue en la cuarentena."); }
        // Una copia de datos nunca contó como espacio liberado.
        RemoveFolder(item); Save(id, null); Log("Restaurado", item); long bytes = Data.Long(item["Bytes"]); if (bytes != 0 && !stored.Exists(one => On(one["Mezclar"]))) Records.Freed(folder, -bytes, "Restaurado");
    }

    // Devuelve la copia de los datos de una app de la Store. La app tiene que estar instalada otra vez y cerrada.
    private static void Merge(string from, string to, string name)
    {
        if (!string.Equals(Path.GetDirectoryName(to), Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Packages"), StringComparison.OrdinalIgnoreCase)) throw new InvalidOperationException("Ruta no permitida.");
        if (!Directory.Exists(to)) throw new InvalidOperationException("Primero instalá la aplicación desde la Store y abrila una vez. Después restaurá «" + name + "»."); int busy = 0;
        foreach (string file in Directory.GetFiles(from, "*", SearchOption.AllDirectories)) { string place = to + file.Substring(from.Length); try { Directory.CreateDirectory(Path.GetDirectoryName(place)); File.Copy(file, place, true); } catch (Exception) { busy++; } }
        if (busy > 0) throw new InvalidOperationException(busy + " archivos estaban en uso. Cerrá la aplicación y volvé a restaurar: la copia sigue en la cuarentena.");
    }
    public static bool HasRegistry(Hashtable item) { return Tables(item["Registro"]).Count > 0; }
    // El programa que hay que volver a instalar después de restaurar esta entrada, o nada. Forzada, la entrada ya lo trae entero.
    public static string Reinstall(Hashtable item)
    {
        string name = item["Programa"] as string; if (!string.IsNullOrEmpty(name)) return name; if (item["Categoria"] as string != "restos" || !item.ContainsKey("Registro")) return null;
        System.Text.RegularExpressions.Match m = System.Text.RegularExpressions.Regex.Match(item["Nombre"] as string ?? "", "^(?:Restos de|Leftovers of) (.+)$"); return m.Success ? m.Groups[1].Value : null;
    }

    public void Remove(string id)
    {
        Hashtable item = Find(id); if (item == null) return;
        try { RemoveFolder(item); }
        catch (Exception)
        {
            // Lo que sí se borró deja de contarse.
            long left = 0; foreach (Hashtable one in Tables(item["Elementos"])) { string path = one["Guardado"] as string; if (string.IsNullOrEmpty(path)) continue; if (File.Exists(path)) left += new FileInfo(path).Length; else if (Directory.Exists(path)) left += FileTools.Measure(path, 0).Bytes; }
            item["Bytes"] = left; Save(id, item); throw;
        }
        Save(id, null); Log("Eliminado de la cuarentena", item);
    }

    // Solo borra una carpeta que se llame como el elemento y esté adentro de una cuarentena. Ante cualquier otra, no toca nada.
    private static void RemoveFolder(Hashtable item)
    {
        string id = item["Id"] as string; var folders = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (Hashtable one in Tables(item["Elementos"]))
        {
            string path = one["Guardado"] as string; if (string.IsNullOrEmpty(path)) continue; string slot = Path.GetDirectoryName(Path.GetFullPath(path)), root = slot == null ? null : Path.GetDirectoryName(slot), parent = root == null ? null : Path.GetFileName(Path.GetDirectoryName(root) ?? "");
            if (string.IsNullOrEmpty(id) || root == null || !string.Equals(Path.GetFileName(root), id, StringComparison.OrdinalIgnoreCase) || !(string.Equals(parent, "Cuarentena", StringComparison.OrdinalIgnoreCase) || string.Equals(parent, "LimpiadorIA.Cuarentena", StringComparison.OrdinalIgnoreCase)))
                throw new InvalidOperationException("La carpeta guardada no es de la cuarentena: no la borro.");
            folders.Add(root);
        }
        foreach (string root in folders) if (Directory.Exists(root)) { string failed = FileTools.DeleteTree(root); if (!string.IsNullOrEmpty(failed)) throw new IOException(failed); }
    }

    // Borra lo que ya venció. Lo que no se deja queda para la próxima.
    public int Expire() { int count = 0; DateTime until; foreach (Hashtable one in Items()) if (DateTime.TryParse(one["Vence"] as string, out until) && until < DateTime.Now) try { Remove((string)one["Id"]); count++; } catch (Exception) { } return count; }

    // Fuera de la unidad del sistema, la carpeta de cuarentena es la misma para todos los usuarios de la PC.
    private static bool Foreign(string path) { try { string owner = Directory.GetAccessControl(path, System.Security.AccessControl.AccessControlSections.Owner).GetOwner(typeof(System.Security.Principal.SecurityIdentifier)).Value; using (var me = System.Security.Principal.WindowsIdentity.GetCurrent()) return owner.StartsWith("S-1-5-21-", StringComparison.Ordinal) && owner != me.User.Value; } catch (Exception) { return false; } }
    // De dónde salió un archivo de la cuarentena, según el registro. Si no figura, una carpeta de recuperados.
    private string Origin(string stored, DateTime date)
    {
        string name = Path.GetFileName(stored), root = Path.GetPathRoot(stored);
        foreach (string line in Data.Shared(Path.Combine(folder, "registro-limpieza.log")).Split('\n'))
        {
            var m = System.Text.RegularExpressions.Regex.Match(line, @"^(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d) \S+ \| (Cuarentena|Quarantine) \("); if (!m.Success) continue; DateTime when = DateTime.ParseExact(m.Groups[1].Value, "yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture); if (when < date || when > date.AddMinutes(10)) continue;
            string[] parts = line.TrimEnd('\r').Split(new[] { " | " }, 5, StringSplitOptions.None); if (parts.Length == 5) foreach (string path in parts[4].Split(new[] { "; " }, StringSplitOptions.None)) try { if (string.Equals(Path.GetFileName(path), name, StringComparison.OrdinalIgnoreCase) && string.Equals(Path.GetPathRoot(path), root, StringComparison.OrdinalIgnoreCase)) return path; } catch (ArgumentException) { }
        }
        return Path.Combine(string.Equals(root, Path.GetPathRoot(Environment.SystemDirectory), StringComparison.OrdinalIgnoreCase) ? Environment.GetFolderPath(Environment.SpecialFolder.UserProfile) : root, "Recuperado de la cuarentena", name);
    }
    // Deja la lista de acuerdo con lo que hay en disco: vuelve a anotar lo que quedó afuera y quita lo que ya no existe. Lo recuperado vence a partir de hoy, para que haya tiempo de revisarlo.
    public int Repair(string[] places)
    {
        if (places == null) { var some = new List<string>(); foreach (DriveInfo one in DriveInfo.GetDrives()) if (one.IsReady && (one.DriveType == DriveType.Fixed || one.DriveType == DriveType.Removable)) some.Add(string.Equals(one.Name, Path.GetPathRoot(Environment.SystemDirectory), StringComparison.OrdinalIgnoreCase) ? Path.Combine(folder, "Cuarentena") : Path.Combine(one.Name, "LimpiadorIA.Cuarentena")); places = some.ToArray(); }
        List<Hashtable> items = Items(), made = new List<Hashtable>(); var gone = new List<string>(); object days = Data.Read(Path.Combine(folder, "ajustes.json"))["DiasCuarentena"];
        // Con la unidad desconectada no se sabe si están: se conservan. Y hay desinstalaciones que solo tocaron el registro.
        foreach (Hashtable one in items) { List<Hashtable> stored = Tables(one["Elementos"]).FindAll(x => !string.IsNullOrEmpty(x["Guardado"] as string)); if (stored.Count == 0 ? !HasRegistry(one) : !stored.Exists(x => Exists((string)x["Guardado"]) || !Directory.Exists(Path.GetPathRoot((string)x["Guardado"])))) gone.Add((string)one["Id"]); }
        foreach (string place in places) foreach (string entry in Cleaner.Folders(place))
        {
            string id = Path.GetFileName(entry); DateTime date; if (!System.Text.RegularExpressions.Regex.IsMatch(id, @"^\d{8}-\d{6}-[0-9a-f]{6}$", System.Text.RegularExpressions.RegexOptions.IgnoreCase) || items.Exists(one => string.Equals(one["Id"] as string, id, StringComparison.OrdinalIgnoreCase)) || !DateTime.TryParseExact(id.Substring(0, 15), "yyyyMMdd-HHmmss", CultureInfo.InvariantCulture, DateTimeStyles.None, out date)) continue;
            // Lo recién movido puede ser de una limpieza en curso que todavía no lo anotó.
            if (date > DateTime.Now.AddMinutes(-10) || Foreign(entry)) continue; var parts = new List<object>(); long bytes = 0; string first = null;
            foreach (string slot in Cleaner.Folders(entry)) foreach (string path in Directory.GetFileSystemEntries(slot)) { first = first ?? Path.GetFileName(path); parts.Add(new Hashtable { { "Original", Origin(path, date) }, { "Guardado", path } }); bytes += FileTools.Measure(path, 0).Bytes; }
            if (first != null) made.Add(new Hashtable { { "Id", id }, { "Nombre", first }, { "Motivo", "Recuperado: no figuraba en la lista" }, { "Categoria", "" }, { "Bytes", bytes }, { "Fecha", date.ToString("o") }, { "Vence", DateTime.Now.AddDays(days == null ? 14 : Data.Long(days)).ToString("o") }, { "Elementos", parts.ToArray() }, { "Papelera", false } });
        }
        if (made.Count == 0 && gone.Count == 0) return 0; Data.Update(list, old => { List<Hashtable> all = From(old); all.RemoveAll(one => gone.Contains(one["Id"] as string)); all.AddRange(made); return all.ToArray(); }); foreach (Hashtable one in made) Log("Recuperado en la cuarentena", one); return made.Count;
    }

    private void Log(string action, Hashtable item) { Records.Log(folder, action, item["Nombre"] as string, Data.Long(item["Bytes"]), ""); }
}

// ---------------------------------------------------------------- La ventana

public sealed partial class MainWindow : Form
{
    private sealed class PageInfo { public string Name, Group, Hue; public int Glyph; public NavButton Nav; public PageHeader Header; public Panel Body; }
    private sealed class PageHeader { public Panel Panel, Row; public FlowLayoutPanel Actions; public TextLabel Title, Subtitle; public HeaderTile Tile; public int Wide; }
    private static readonly PageInfo[] all = {
        P("Inicio", 0xE80F, "#14A896"), P("Asistente", 0xE8BD, "#8F6BEB"), P("Diagnóstico", 0xE9D9, "#D9519F"),
        P("Limpieza", 0xE74D, "#2BA86A", "Liberar espacio"), P("Sugerencias", 0xE82F, "#D99A1F"), P("Aplicaciones", 0xE71D, "#3987E5"), P("Disco", 0xEDA2, "#1FA3C4"), P("Cuarentena", 0xEA18, "#74A82E"),
        P("Arranque", 0xE7E8, "#E0703A", "Que ande más rápido"), P("Optimizar", 0xEC4A, "#14A896"), P("Juegos", 0xE7FC, "#A855F7"), P("Rendimiento", 0xE9D2, "#D9519F"), P("Herramientas", 0xE90F, "#3987E5"),
        P("Historial", 0xE81C, "#6E86A8", "La app"), P("Ajustes", 0xE713, "#7C8A92") };
    private static PageInfo P(string name, int glyph, string hue, string group = null) { return new PageInfo { Name = name, Glyph = glyph, Hue = hue, Group = group }; }

    private readonly string folder, version; private Hashtable settings; private double scale; private readonly double screenScale;
    private readonly Hints tips = new Hints(); private readonly List<Control> titles = new List<Control>(); private readonly System.Windows.Forms.Timer zoomTimer = new System.Windows.Forms.Timer { Interval = 80 }; private readonly Icon picture; private Dictionary<string, Font> fonts = new Dictionary<string, Font>();
    private Panel sidebar, brand, bottom, main, host, status, guard; private PictureBox mark; private TextLabel brandName, brandVersion, auto, statusText, freeTitle;
    private NavButton theme; private PageInfo page; private Action<bool> homeShape; private bool homeNarrow, homeShaped; private ModernList kept, activity; private TextLabel heroCaption, heroValue, heroForecast; private UsageBar heroBar; private Panel drives; private readonly Dictionary<string, TextLabel[]> stats = new Dictionary<string, TextLabel[]>(); private ModernButton keptBack, keptDelete, keptEmpty; private bool working; private ModernList caches; private ModernButton cleanRun, cleanAgain, cleanDetail, cleanNow, deepRun; private ModernCombo deepDrive; private List<CacheRow> found; private Cleaner cleaner; private List<CacheResult> lastClean; private bool filling_; private ModernList ideas; private ModernButton ideaMove, ideaDrop, ideaWhy, ideaAgain, ideaPhotos, ideaVideos; private List<Suggestion> thoughts; private ModernCombo drive, range; private HistoryChart freeChart, freedChart;
    private bool dark, filling, rail, dragging; private bool? titled; private int each; private Hashtable colors;

    private int S(double value) { return (int)Math.Round(value * scale); }
    private Padding Pad(double l, double t, double r, double b) { return Painter.Pad(scale, l, t, r, b); }
    private static Color C(string hex) { return ColorTranslator.FromHtml(hex); }

    private static Hashtable Palette(bool dark)
    {
        string[] names = { "Background", "Sidebar", "Surface", "Border", "Ink", "Muted", "Accent", "OnAccent", "Hover", "Selected", "Track", "Warn", "Danger" };
        string[] light = { "#F3F5F4", "#EAEFED", "#FFFFFF", "#DDE4E2", "#1B2623", "#5E6B67", "#0A776D", "#FFFFFF", "#E2E9E8", "#D8ECE9", "#E3E9E7", "#B25E09", "#C42B1C" };
        string[] night = { "#11171A", "#161E22", "#1B2428", "#2C383D", "#E8EEEF", "#A1B0B4", "#2FDCC4", "#04231F", "#253136", "#143A3B", "#2A363B", "#F0A04B", "#FF8A80" };
        var made = new Hashtable(StringComparer.OrdinalIgnoreCase); for (int i = 0; i < names.Length; i++) made[names[i]] = C(dark ? night[i] : light[i]); return made;
    }

    private Font Font_(string name)
    {
        Font found; if (fonts.TryGetValue(name, out found)) return found;
        double size = name == "Hero" ? 27 : name == "Value" ? 19 : name == "Title" ? 21 : name == "Brand" ? 13 : name == "Section" ? 11.5 : name == "Icon" ? 11 : name == "IconBig" ? 20 : name == "Small" ? 9 : 10;
        string[] families = name == "Title" || name == "Brand" || name == "Hero" || name == "Value" ? new[] { "Segoe UI Variable Display Semib", "Segoe UI Semibold" } : name == "Section" || name == "Strong" ? new[] { "Segoe UI Variable Text Semibold", "Segoe UI Semibold" } :
            name.StartsWith("Icon") ? new[] { "Segoe Fluent Icons", "Segoe MDL2 Assets" } : name == "Small" ? new[] { "Segoe UI Variable Small", "Segoe UI" } : new[] { "Segoe UI Variable Text", "Segoe UI" };
        foreach (string family in families) { found = new Font(family, (float)(size * scale / screenScale)); if (found.Name == family) break; found.Dispose(); found = null; }
        return fonts[name] = found ?? new Font("Segoe UI", (float)(size * scale / screenScale));
    }

    // La misma cuenta que Get-TextZoom.
    public static double TextZoom(string size, double width, double height, double screen)
    {
        double zoom = size == "Pequena" ? 1.0 : size == "Grande" ? 1.25 : 1.1, grow = Math.Min(width / 1180, height / 760);
        if (grow > 1) zoom *= Math.Min(1.8, 1 + (grow - 1) / 2);
        zoom = Math.Min(zoom, Math.Min(Math.Min(width / 640, height / 520), screen / 690));
        return Math.Max(1.0, Math.Floor(zoom * 20 + 0.001) / 20);
    }

    public MainWindow(string folder, string version, bool dark, Icon icon)
    {
        picture = icon; this.folder = folder; this.version = version; this.dark = dark; settings = Options.Read(folder);
        using (Graphics g = Graphics.FromHwnd(IntPtr.Zero)) screenScale = g.DpiX / 96.0;
        Rectangle area = Screen.PrimaryScreen.WorkingArea; Size size = UiZoom.Usual(area.Size, (float)screenScale); var last = settings["Ventana"] as Hashtable; Point? at = null; bool full = false;
        if (last != null && Data.Long(last["Ancho"]) > 0 && Data.Long(last["Alto"]) > 0)
        {
            size = new Size((int)Data.Long(last["Ancho"]), (int)Data.Long(last["Alto"])); full = last["Maximizada"] is bool && (bool)last["Maximizada"];
            if (last["X"] != null && last["Y"] != null)
                foreach (Screen one in Screen.AllScreens) { var seen = Rectangle.Intersect(new Rectangle((int)Data.Long(last["X"]), (int)Data.Long(last["Y"]), size.Width, 30), one.WorkingArea); if (seen.Width >= 160 && seen.Height >= 20) { area = one.WorkingArea; at = new Point((int)Data.Long(last["X"]), (int)Data.Long(last["Y"])); break; } }
        }
        Size room = full ? area.Size : size; scale = screenScale * TextZoom(settings["Letra"] as string, room.Width / screenScale, room.Height / screenScale, area.Height / screenScale);
        Maker.Scale = scale; Maker.Tips = tips; Motion.Off = settings["Animaciones"] is bool && !(bool)settings["Animaciones"];

        Text = "NitroSweep PC Optimizer"; AutoScaleMode = AutoScaleMode.None; Font = Font_("Body"); KeyPreview = true; Icon = icon; StartPosition = FormStartPosition.Manual;
        MinimumSize = new Size((int)(640 * screenScale), (int)(520 * screenScale));
        size = new Size(Math.Min(area.Width, Math.Max(MinimumSize.Width, size.Width)), Math.Min(area.Height, Math.Max(MinimumSize.Height, size.Height)));
        Bounds = new Rectangle(at ?? new Point(area.X + (area.Width - size.Width) / 2, area.Y + (area.Height - size.Height) / 2), size); if (full) WindowState = FormWindowState.Maximized;
        SuspendLayout(); BuildSide(icon); BuildMain(); Maker.Stack(this, new Control[] { sidebar, main }); ResumeLayout(true);
        Paint_(); Open("Inicio"); Update_();
        KeyDown += delegate(object sender, KeyEventArgs e) { if (e.KeyCode != Keys.F5) return; e.Handled = true; if (page != null && page.Name == "Disco") { if (diskScan.Enabled) ScanDisk(DiskRoot()); } else Analyze(null, null); };
        KeyDown += delegate(object sender, KeyEventArgs e)
        {
            string target = Finder.Page(Array.ConvertAll(all, one => one.Name), page == null ? "" : page.Name, e.KeyCode, e.Control, e.Shift, e.Alt);
            if (target != null) { e.Handled = true; e.SuppressKeyPress = true; Open(target); if (page != null && page.Name == target) page.Nav.Focus(); }
            else if (e.KeyCode == Keys.K && e.Control && !e.Alt) { e.Handled = true; e.SuppressKeyPress = true; ShowSearch(""); }
        };
        // Mientras la arrastrás del borde no: la letra se adapta recién al soltarla.
        zoomTimer.Tick += delegate { if (dragging) return; foreach (Form one in Application.OpenForms) if (one.Modal) return; zoomTimer.Stop(); Zoom_(); };
        ResizeBegin += delegate { dragging = true; }; ResizeEnd += delegate { dragging = false; zoomTimer.Stop(); zoomTimer.Start(); };
        ClientSizeChanged += delegate { if (WindowState == FormWindowState.Minimized) return; Update_(); if (!dragging) { zoomTimer.Stop(); zoomTimer.Start(); } };
    }

    // Lo mismo que Set-UiZoom: letra, botones y tarjetas crecen juntos con la ventana.
    private void Zoom_()
    {
        if (WindowState == FormWindowState.Minimized || Width < 100) return; double next = screenScale * TextZoom(settings["Letra"] as string, Width / screenScale, Height / screenScale, Screen.FromControl(this).WorkingArea.Height / screenScale), was = scale; if (Math.Abs(next - was) < 0.01) return;
        Dictionary<string, Font> old = fonts; fonts = new Dictionary<string, Font>(); scale = next; Maker.Scale = next; var swap = new Dictionary<Font, Font>(); foreach (var one in old) swap[one.Value] = Font_(one.Key);
        if (Visible) WindowAppearance.HoldPainting(Handle);
        try { UiZoom.Apply(new Control[] { sidebar, main }, (float)was, (float)next, swap); Font = Font_("Body"); mark.Image = Picture(picture, S(32)); each = 0; titled = null; if (homeShape != null) homeShape(true); guard.Width = TextRenderer.MeasureText(guard.Name, guard.Font).Width + S(26); Update_(); foreach (PageInfo one in all) if (one.Header != null) { one.Header.Wide = 0; RoomForSubtitle(one.Header); RoomForActions(one.Header); } }
        finally { if (Visible) { WindowAppearance.ReleasePainting(Handle); Refresh(); } } ShowChat();
        foreach (Font one in old.Values) if (!fonts.ContainsValue(one)) one.Dispose();
    }
    private void Badges()
    {
        object kept = null; try { string text = Data.Shared(Path.Combine(folder, "cuarentena.json")); if (text.Trim().Length > 0) kept = Data.Parse(text); } catch (Exception) { }
        int count = Data.Many(kept).Length; Array.Find(all, p => p.Name == "Cuarentena").Nav.Badge = count > 0 ? count.ToString() : "";
        Array.Find(all, p => p.Name == "Sugerencias").Nav.Badge = thoughts != null && thoughts.Count > 0 ? thoughts.Count.ToString() : ""; int unused = apps == null ? 0 : apps.FindAll(one => one.Advised && !one.Ignored).Count; Array.Find(all, p => p.Name == "Aplicaciones").Nav.Badge = unused > 0 ? unused.ToString() : ""; int watch = DiagCount(); Array.Find(all, p => p.Name == "Diagnóstico").Nav.Badge = watch > 0 ? watch.ToString() : ""; foreach (PageInfo one in all) one.Nav.Invalidate();
    }

    private void BuildSide(Icon icon)
    {
        sidebar = Maker.Box(DockStyle.Left, 0, "sidebar"); sidebar.Width = S(236); sidebar.Padding = Pad(10, 18, 10, 14);
        brand = Maker.Box(DockStyle.Top, 64, "");
        mark = new PictureBox { SizeMode = PictureBoxSizeMode.Zoom, Size = new Size(S(30), S(30)), Location = new Point(S(12), S(4)), Image = Picture(icon, S(32)) };
        brandName = Maker.Label("NitroSweep", Font_("Brand"), "", true); brandName.Location = new Point(S(50), S(2));
        brandVersion = Maker.Label("PC Optimizer · " + version, Font_("Small"), "muted", true); brandVersion.Location = new Point(S(51), S(30));
        finder = Button_("", 0xE721, () => ShowSearch(""), 0); finder.AutoSize = false; finder.Compact = true; finder.Size = new Size(S(32), S(32)); finder.Location = new Point(S(213) - finder.Width, S(6)); finder.AccessibleName = Idioma.T("Buscar"); tips.SetToolTip(finder, "Buscar (Ctrl+K)");
        brand.Controls.AddRange(new Control[] { mark, brandName, brandVersion, finder });
        var stack = new List<Control> { brand, Maker.Box(DockStyle.Top, 10, "") };
        foreach (PageInfo page in all)
        {
            if (page.Group != null)
            {
                TextLabel group = Maker.Label(page.Group, Font_("Small"), "muted", false); group.Dock = DockStyle.Top; group.Height = S(30); group.Padding = Pad(14, 0, 0, 4); group.TextAlign = ContentAlignment.BottomLeft;
                stack.Add(group); titles.Add(group);
            }
            PageInfo here = page; page.Nav = new NavButton { Text = page.Name, Glyph = ((char)page.Glyph).ToString(), Name = page.Name, Hue = C(page.Hue), Font = Font_("Body"), GlyphFont = Font_("Icon"), Dock = DockStyle.Top, Height = S(29) };
            page.Nav.Click += delegate { Open(here.Name); }; stack.Add(page.Nav);
        }
        bottom = Maker.Box(DockStyle.Bottom, 108, "");
        auto = Maker.Label(PilotText(), Font_("Small"), "muted", false);
        auto.Dock = DockStyle.Top; auto.Height = S(56); auto.Padding = Pad(12, 0, 8, 0);
        theme = new NavButton { Hue = C("#D99A1F"), Font = Font_("Body"), GlyphFont = Font_("Icon"), Dock = DockStyle.Bottom, Height = S(42) };
        Maker.PageLayout = PageAgain; SizeChanged += delegate { if (WindowState != FormWindowState.Minimized) PageAgain(); };
        theme.Click += delegate { this.dark = !this.dark; Data.Change(Path.Combine(this.folder, "ajustes.json"), "TemaOscuro", this.dark); var old = Dissolve.Take(this); try { Paint_(); } finally { if (old != null) old.Go(); } };
        Maker.Stack(bottom, new Control[] { auto, theme }); stack.Add(bottom); Maker.Stack(sidebar, stack.ToArray());
    }

    private bool Cleans() { return !(settings["AutoLimpieza"] is bool) || (bool)settings["AutoLimpieza"]; }
    private string PilotText() { return !On("Bandeja") ? "Piloto automático apagado" : (Cleans() ? "Piloto automático activo" : "Limpieza automática apagada") + "\nÚltima limpieza: " + Data.Age(settings["UltimaAutoLimpieza"]); }

    private void BuildMain()
    {
        main = Maker.Box(DockStyle.Fill, 0, "page"); status = Maker.Box(DockStyle.Bottom, 46, "page"); status.Padding = Pad(32, 8, 32, 10);
        statusText = Maker.Label("", Font_("Small"), "muted", false); statusText.Dock = DockStyle.Fill; statusText.TextAlign = ContentAlignment.MiddleLeft; statusText.AutoEllipsis = true;
        string says = GuardName();
        guard = Maker.Box(DockStyle.Right, 0, ""); guard.Font = Font_("Small"); guard.Width = TextRenderer.MeasureText(says, guard.Font).Width + S(26); guard.AccessibleName = Idioma.T("Guardián"); guard.Name = says; guard.Cursor = Cursors.Hand; guard.Click += delegate { ShowGuard(); }; tips.SetToolTip(guard, GuardWhy());
        guard.Paint += delegate(object sender, PaintEventArgs e)
        {
            e.Graphics.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias; int side = S(10); string now = guard.Name; Size size = TextRenderer.MeasureText(now, guard.Font); Color tone = C(GuardOk ? (dark ? "#3DDC84" : "#1E9E57") : (dark ? "#FF6B5E" : "#D13425")); int left = guard.Width - size.Width - side - S(4);
            using (var brush = new SolidBrush(tone)) e.Graphics.FillEllipse(brush, left, (guard.Height - side) / 2, side, side); TextRenderer.DrawText(e.Graphics, now, guard.Font, new Point(left + side + S(4), (guard.Height - size.Height) / 2), tone);
        };
        Maker.Stack(status, new Control[] { guard, statusText });
        host = Maker.Box(DockStyle.Fill, 0, "page"); host.Padding = Pad(32, 22, 32, 0); Maker.Stack(main, new Control[] { status, BuildUpdate(), host });
    }

    private ModernButton Button_(string text, int glyph, Action click, double left)
    {
        ModernButton button = Maker.Button(text, glyph == 0 ? "" : ((char)glyph).ToString(), false, Font_("Body"), Font_("Icon")); button.Margin = Pad(left, 0, 0, 0); button.Click += delegate { click(); }; return button;
    }

    private PageHeader Header_(PageInfo info)
    {
        var made = new PageHeader { Panel = Maker.Box(DockStyle.Top, 92, ""), Row = Maker.Box(DockStyle.Top, 52, ""), Actions = Maker.Flow(DockStyle.Right) }; made.Actions.Padding = Pad(0, 6, 0, 0); Panel text = Maker.Box(DockStyle.Fill, 0, "");
        made.Title = Maker.Label(info.Name, Font_("Title"), "", true); made.Title.Location = new Point(S(50), 0); made.Tile = new HeaderTile { Font = Font_("IconBig"), Glyph = info.Nav.Glyph, Hue = info.Nav.Hue }; made.Tile.SetBounds(0, S(1), S(42), S(42));
        text.Controls.AddRange(new Control[] { made.Tile, made.Title }); Maker.Stack(made.Row, new Control[] { made.Actions, text });
        made.Subtitle = Maker.Label("", Font_("Body"), "muted", false); made.Subtitle.Dock = DockStyle.Top; made.Subtitle.Height = S(24); made.Subtitle.TextAlign = ContentAlignment.TopLeft; made.Subtitle.AutoEllipsis = true;
        made.Subtitle.TextChanged += delegate { tips.SetToolTip(made.Subtitle, made.Subtitle.Text); RoomForSubtitle(made); }; made.Subtitle.SizeChanged += delegate { if (made.Wide == made.Subtitle.Width) return; made.Wide = made.Subtitle.Width; if (IsHandleCreated) BeginInvoke(new Action(() => RoomForSubtitle(made))); };
        Maker.Stack(made.Panel, new Control[] { made.Row, made.Subtitle }); made.Row.Resize += delegate { RoomForActions(made); }; info.Header = made; return made;
    }

    // ---- Inicio

    private void BuildHome()
    {
        PageInfo info = Array.Find(all, p => p.Name == "Inicio"); PageHeader top = Header_(info); bool pilot = On("Bandeja"); var parts = new List<Control> { top.Panel }; BuildScore(top);
        if (!pilot)
        {
            CardPanel invite = Maker.Card(18, "accent"); invite.Dock = DockStyle.Top; invite.Height = S(80); FlowLayoutPanel side = Maker.Flow(DockStyle.Right); ModernButton go = Maker.Button("Activar", ((char)0xE945).ToString(), true, Font_("Strong"), Font_("Icon")); go.Click += delegate { SetAutonomy(true); }; side.Controls.Add(go);
            Maker.Banner(invite, ((char)0xE99A).ToString(), Font_("IconBig"), Maker.Label("Dejalo en piloto automático", Font_("Section"), "", true), Maker.Label("Me quedo en la bandeja y limpio solo lo seguro. Lo demás te lo sugiero.", Font_("Body"), "muted", true), side); parts.Add(invite); parts.Add(Maker.Box(DockStyle.Top, 14, ""));
        }
        BuildTuneBanner(parts);

        CardPanel hero = Maker.Card(24, ""); hero.Dock = DockStyle.Top; hero.Height = S(166); FlowLayoutPanel act = Maker.Flow(DockStyle.Right); act.FlowDirection = FlowDirection.TopDown; act.Padding = Pad(16, 7, 0, 0);
        ModernButton clean = cleanNow = Maker.Button("Limpiar ahora", ((char)0xE74D).ToString(), true, Font_("Strong"), Font_("Icon")); clean.Padding = Pad(22, 10, 22, 10); clean.Size = clean.GetPreferredSize(Size.Empty); clean.Margin = Padding.Empty; clean.Click += delegate { CleanNow(); };
        TextLabel note = Maker.Label("Cachés, Papelera vieja y cuarentena vencida", Font_("Small"), "muted", true); note.Margin = Pad(0, 8, 0, 0); note.MaximumSize = new Size(S(190), 0); var peek = new LinkLabel { Text = Idioma.T("¿Qué limpiaría?"), AutoSize = true, Font = Font_("Small"), UseMnemonic = false, LinkBehavior = LinkBehavior.HoverUnderline, Margin = Pad(0, 6, 0, 0), AccessibleName = Idioma.T("Ver qué limpiaría, sin tocar nada") }; peek.LinkClicked += delegate { ShowAutoPreview(); }; act.Controls.AddRange(new Control[] { clean, note, peek });
        Panel text = Maker.Box(DockStyle.Fill, 0, ""); heroCaption = Maker.Label("Disco del sistema", Font_("Strong"), "muted", true); heroCaption.Location = Point.Empty; heroValue = Maker.Label("", Font_("Hero"), "", true); heroValue.Location = new Point(S(-3), S(22));
        heroBar = new UsageBar { Location = new Point(0, S(78)), Height = S(10) }; heroForecast = Maker.Label("", Font_("Body"), "muted", false); heroForecast.Location = new Point(0, S(92)); heroForecast.Height = S(24); heroForecast.AutoEllipsis = true;
        text.Controls.AddRange(new Control[] { heroCaption, heroValue, heroBar, heroForecast }); text.Resize += delegate { heroBar.Width = heroForecast.Width = text.Width; }; Maker.Stack(hero, new Control[] { act, text });

        TableLayoutPanel quick = Four(42), numbers = Four(106), areas = Four(40); string[,] go4 = { { "Acelerar la PC", "\uE945", "Optimizar" }, { "Preparar para jugar", "\uE7FC", "Juegos" }, { "Quitar programas", "\uE71D", "Aplicaciones" }, { "Preguntar a Gemini", "\uE8BD", "Asistente" } };
        string[,] four = { { "Limpieza", "Listo para limpiar", "\uE74D" }, { "Sugerencias", "Sugerencias", "\uE82F" }, { "Cuarentena", "En cuarentena", "\uEA18" }, { "Historial", "Liberado este mes", "\uE73E" } };
        for (int i = 0; i < 4; i++)
        {
            string to = go4[i, 2], page = four[i, 0]; Padding gap = i == 3 ? Padding.Empty : Pad(0, 0, 12, 0);
            ModernButton go = Maker.Button(go4[i, 0], go4[i, 1], false, Font_("Body"), Font_("Icon")); go.AutoSize = false; go.Dock = DockStyle.Fill; go.Margin = gap; go.Click += delegate { Open(to); }; go.TabIndex = i; if (i == 3) { askHome = go; AskHome(); } quick.Controls.Add(go, i, 0);
            CardPanel card = Maker.Card(16, "tocable"); card.Dock = DockStyle.Fill; card.Margin = gap; TextLabel caption = Maker.Label(four[i, 1], Font_("Small"), "muted", true), icon = Maker.Label(four[i, 2], Font_("Icon"), "accent", true), value = Maker.Label("—", Font_("Value"), "", true), detail = Maker.Label("", Font_("Small"), "muted", false);
            caption.Location = new Point(S(16), S(14)); value.Location = new Point(S(14), S(34)); detail.Location = new Point(S(16), S(74)); detail.AutoEllipsis = true; detail.Height = S(20); card.Controls.AddRange(new Control[] { caption, icon, value, detail });
            // En una ventana angosta el título ocupa el lugar del ícono: el ícono se va.
            card.Resize += delegate { icon.Location = new Point(card.Width - S(34), S(14)); detail.Width = card.Width - S(24); icon.Visible = caption.Right + S(6) <= icon.Left; };
            foreach (Control one in new Control[] { card, caption, icon, value, detail }) { one.Cursor = Cursors.Hand; one.Click += delegate { Open(page); }; } stats[four[i, 1]] = new[] { value, detail }; card.TabIndex = i; numbers.Controls.Add(card, i, 0);
        }

        // El estado por tema. Sale de lo que ya encontró Diagnóstico: tocar uno lleva ahí.
        for (int i = 0; i < HealthBoard.Names.Length; i++)
        {
            string name = HealthBoard.Names[i]; CardPanel card = Maker.Card(10, "tocable"); card.Dock = DockStyle.Fill; card.TabIndex = i; TextLabel word = Maker.Label(name, Font_("Small"), "", false), dot = Maker.Label("●", Font_("Small"), "muted", false); dot.SetBounds(S(10), 0, S(16), S(40)); word.SetBounds(S(26), 0, S(80), S(40)); dot.TextAlign = word.TextAlign = ContentAlignment.MiddleLeft; word.AutoEllipsis = true;
            card.Controls.AddRange(new Control[] { dot, word }); card.Resize += delegate { dot.Height = word.Height = card.Height; word.Width = card.Width - S(30); }; foreach (Control one in new Control[] { card, dot, word }) { one.Cursor = Cursors.Hand; one.Click += delegate { OpenArea(name); }; } areaCards[name] = new Control[] { dot, word, card }; areas.Controls.Add(card);
        }

        var low = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 2, RowCount = 1 }; low.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 42)); low.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 58)); low.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        CardPanel units = Maker.Card(18, ""), recent = Maker.Card(18, ""); units.Dock = recent.Dock = DockStyle.Fill; units.Margin = Pad(0, 0, 12, 0); recent.Margin = Padding.Empty; drives = Maker.Box(DockStyle.Fill, 0, ""); drives.AutoScroll = true; drives.ClientSizeChanged += delegate { DriveTexts(); };
        TextLabel unitsTitle = Maker.Label("Unidades", Font_("Section"), "", false), recentTitle = Maker.Label("Actividad reciente", Font_("Section"), "", false); unitsTitle.Dock = recentTitle.Dock = DockStyle.Top; unitsTitle.Height = S(32); recentTitle.Height = S(34);
        activity = List_(new[] { "Qué", "Cuánto", "Cuándo" }, new[] { 200, 90, 110 }, 1, 0, 8, 400); activity.Columns[2].TextAlign = HorizontalAlignment.Right; activity.Dock = DockStyle.Fill; activity.HeaderStyle = ColumnHeaderStyle.None; activity.EmptyText = "Todavía no limpié nada.";
        Maker.Stack(units, new Control[] { unitsTitle, drives }); Maker.Stack(recent, new Control[] { recentTitle, activity }); units.TabIndex = 0; recent.TabIndex = 1; low.Controls.Add(units, 0, 0); low.Controls.Add(recent, 1, 0);
        parts.AddRange(new Control[] { hero, Maker.Box(DockStyle.Top, 12, ""), quick, Maker.Box(DockStyle.Top, 12, ""), numbers, Maker.Box(DockStyle.Top, 12, ""), areas, Maker.Box(DockStyle.Top, 14, ""), Maker.Box(DockStyle.Bottom, 12, ""), low }); Maker.Stack(info.Body, parts.ToArray());
        // En una ventana angosta, de a dos por renglón, y el botón de limpiar pasa abajo.
        homeShape = again =>
        {
            int room = host.ClientSize.Width - host.Padding.Horizontal; bool thin = room < S(650); if (room < 50 || (!again && homeShaped && thin == homeNarrow)) return; homeShaped = true; homeNarrow = thin;
            Grid(quick, thin ? 2 : 4, 42, 25, 25, 25, 25); Grid(numbers, thin ? 2 : 4, 106, 25, 25, 25, 25); Grid(areas, thin ? 3 : 6, 40, 17, 17, 17, 17, 16, 16); Grid(low, thin ? 1 : 2, 0, 42, 58); note.Visible = !thin; peek.Margin = thin ? Pad(14, 12, 0, 0) : Pad(0, 6, 0, 0);
            act.FlowDirection = thin ? FlowDirection.LeftToRight : FlowDirection.TopDown; act.Padding = thin ? Pad(0, 10, 0, 0) : Pad(16, 7, 0, 0); act.Dock = thin ? DockStyle.Bottom : DockStyle.Right; hero.Height = S(thin ? 218 : 166); info.Body.PerformLayout();
        };
        // Unidades y Actividad tienen al menos 170 de alto: si no entran, aparece la barra de desplazamiento.
        Panel body = info.Body; body.AutoScroll = true; body.Layout += delegate { int used = 0; foreach (Control one in body.Controls) if (one.Visible && one.Dock == DockStyle.Top) used += one.Height; used += S(homeNarrow ? 372 : 170) + body.Padding.Vertical; if (body.AutoScrollMinSize.Height != used) body.AutoScrollMinSize = new Size(0, used); };
    }
    // Reparte las tarjetas en tantas columnas; tall en 0 deja el alto como está.
    private void Grid(TableLayoutPanel grid, int columns, int tall, params float[] shares)
    {
        int count = grid.Controls.Count, rows = (count + columns - 1) / columns; var there = new Control[count]; foreach (Control one in grid.Controls) there[one.TabIndex] = one; grid.SuspendLayout();
        grid.ColumnStyles.Clear(); grid.RowStyles.Clear(); grid.ColumnCount = columns; grid.RowCount = rows; for (int i = 0; i < columns; i++) grid.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, columns == shares.Length ? shares[i] : 100f / columns)); for (int i = 0; i < rows; i++) grid.RowStyles.Add(new RowStyle(SizeType.Percent, 100f / rows));
        for (int i = 0; i < count; i++) { there[i].Margin = new Padding(0, 0, i % columns == columns - 1 ? 0 : S(12), i / columns == rows - 1 ? 0 : S(12)); grid.SetCellPosition(there[i], new TableLayoutPanelCellPosition(i % columns, i / columns)); }
        if (tall > 0) grid.Height = S(tall) * rows + S(12) * (rows - 1); grid.ResumeLayout(true);
    }
    private TableLayoutPanel Four(int tall)
    {
        var made = new TableLayoutPanel { Dock = DockStyle.Top, Height = S(tall), ColumnCount = 4, RowCount = 1 }; for (int i = 0; i < 4; i++) made.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 25)); made.RowStyles.Add(new RowStyle(SizeType.Percent, 100)); return made;
    }
    private bool On(string name) { return settings[name] is bool && (bool)settings[name]; }

    private void ShowHome()
    {
        bool pilot = On("Bandeja"), cleans = Cleans(); string last = Data.Age(settings["UltimaAutoLimpieza"]); DateTime now = DateTime.Now; var history = new HistoryData(Data.Read(Path.Combine(folder, "historial.json")));
        Array.Find(all, p => p.Name == "Inicio").Header.Subtitle.Text = pilot && cleans ? "Modo autónomo activo · última limpieza automática: " + last + ". " + NextClean() : pilot ? "Modo autónomo activo, pero la limpieza automática está apagada en Ajustes." : "Modo autónomo apagado · última limpieza completa: " + last;
        string root = Path.GetPathRoot(Environment.SystemDirectory); var disk = new DriveInfo(root); long free = disk.AvailableFreeSpace, total = disk.TotalSize, least = settings["UmbralGB"] == null ? 20 : Data.Long(settings["UmbralGB"]), perDay; int? full; bool low = free < least * 1073741824, warn;
        heroCaption.Text = "Disco del sistema (" + root.TrimEnd('\\') + ")"; Flourish.Count(heroValue, free, Data.Size(free) + " libres de " + Data.Size(total), Data.Size(free)); heroBar.Tag = low ? "warn" : ""; heroBar.Value = 1 - free / (double)total;
        bool known = history.Forecast(root, free, now, out perDay, out full); heroForecast.Text = HistoryData.ForecastText(known, perDay, full, pilot, low, least, out warn); heroForecast.Tag = warn ? "warn" : "muted"; heroForecast.ForeColor = (Color)colors[warn ? "Warn" : "Muted"]; heroBar.ForeColor = (Color)colors[low ? "Warn" : "Accent"];
        ShowReady();
        try { List<Hashtable> items = new Quarantine(folder).Items(); long bytes = 0; foreach (Hashtable one in items) bytes += Data.Long(one["Bytes"]); Put_("En cuarentena", bytes, items.Count > 0 ? (items.Count == 1 ? "1 elemento · se borra solo" : items.Count + " elementos · se borran solos") : "vacía"); } catch (Exception) { Flourish.Put(stats["En cuarentena"][0], "—"); stats["En cuarentena"][1].Text = "no la pude leer"; }
        Put_("Liberado este mes", history.ThisMonth(now), CultureInfo.CurrentCulture.DateTimeFormat.GetMonthName(now.Month)); ShowDrives();
        activity.BeginUpdate(); activity.Items.Clear(); foreach (HistoryData.Entry one in HistoryData.Log(Data.Shared(Path.Combine(folder, "registro-limpieza.log")), 30)) { var item = new ListViewItem(one.Source + " · " + one.Action) { ToolTipText = one.Detail }; item.SubItems.Add(one.Bytes != 0 ? Data.Size(one.Bytes) : "").Tag = one.Bytes; item.SubItems.Add(Data.Age(one.When.ToString("o"))).Tag = one.When; activity.Items.Add(item); }
        activity.EndUpdate(); activity.FitColumns(); Score_(); DiagnoseIfOld();
    }
    private void Put_(string name, long bytes, string detail) { string shown = Data.Size(bytes); Flourish.Count(stats[name][0], bytes, shown, shown); stats[name][1].Text = detail; }

    private void ShowDrives()
    {
        drives.SuspendLayout(); while (drives.Controls.Count > 0) drives.Controls[0].Dispose(); int y = 0;
        foreach (DriveInfo one in DriveInfo.GetDrives())
        {
            if (one.DriveType != DriveType.Fixed && one.DriveType != DriveType.Removable) continue; long free, total; string label;
            try { if (!one.IsReady) continue; free = one.AvailableFreeSpace; total = one.TotalSize; label = one.VolumeLabel; } catch (IOException) { continue; } catch (UnauthorizedAccessException) { continue; }
            TextLabel name = Maker.Label(one.Name.TrimEnd('\\') + (string.IsNullOrEmpty(label) ? "" : "  " + label), Font_("Strong"), "", true), info = Maker.Label("", Font_("Small"), "muted", true); name.Location = new Point(0, y); info.Top = y + S(2); info.Name = Data.Size(free) + " libres| de " + Data.Size(total);
            var bar = new UsageBar { Location = new Point(0, y + S(24)), Height = S(6), Value = 1 - free / (double)total, Tag = free / (double)total < 0.1 ? "warn" : "" }; drives.Controls.AddRange(new Control[] { name, info, bar }); y += S(42);
        }
        Painter.Paint(drives, colors, dark, null, ""); drives.ResumeLayout(); DriveTexts();
    }
    // «Libres de tanto» se acorta cuando no entra al lado del nombre, y vuelve al agrandar.
    private void DriveTexts()
    {
        int room = drives.ClientSize.Width - S(4);
        for (int i = 0; i + 2 < drives.Controls.Count; i += 3) { var name = (TextLabel)drives.Controls[i]; var info = (TextLabel)drives.Controls[i + 1]; info.Text = info.Name.Replace("|", ""); if (name.PreferredWidth + info.PreferredWidth + S(8) > room) info.Text = info.Name.Split('|')[0]; info.Left = room - info.PreferredWidth; drives.Controls[i + 2].Width = room; }
    }

    // ---- Limpieza

    private void BuildClean()
    {
        PageInfo info = Array.Find(all, p => p.Name == "Limpieza"); PageHeader top = Header_(info); cleanDetail = Button_("Detalle", 0xE8A5, ShowCleaned, 0); cleanDetail.Visible = lastClean != null; cleanAgain = Button_("Analizar", 0xE72C, delegate { Analyze(null, null); }, 8);
        cleanRun = Maker.Button("Limpiar seleccionado", ((char)0xE74D).ToString(), true, Font_("Strong"), Font_("Icon")); cleanRun.Margin = Pad(8, 0, 0, 0); cleanRun.Click += delegate { CleanChosen(); }; top.Actions.Controls.AddRange(new Control[] { cleanDetail, cleanAgain, cleanRun });
        caches = List_(new[] { "Origen", "Tamaño", "Archivos", "Estado" }, new[] { 260, 110, 100, 230 }, 1, 0, 8, 800); caches.Dock = DockStyle.Fill; caches.CheckBoxes = true; caches.Columns[2].TextAlign = HorizontalAlignment.Right; caches.Spare = new[] { 2 }; caches.EmptyText = "Analizando…"; caches.EmptyGlyph = info.Nav.Glyph;
        caches.ItemChecked += delegate { if (!filling_) CleanSummary(); }; PathMenu(caches, one => ((CacheRow)one).Entry.Admin != null ? new string[0] : ((CacheRow)one).Entry.Paths.ToArray(), row => { found.Remove((CacheRow)row.Tag); FillClean(); }); CardPanel card = Maker.Card(6, ""); card.Dock = DockStyle.Fill; card.Controls.Add(caches);
        deepDrive = Maker.Combo(72, Font_("Body")); deepDrive.AccessibleName = Idioma.T("Disco para limpiar a fondo"); deepDrive.Margin = Pad(0, 4, 8, 0); foreach (string one in DeepClean.Drives()) deepDrive.Items.Add(one.TrimEnd('\\')); deepDrive.SelectedIndex = 0; deepRun = Button_("Ver cuánto libero", 0xEDA2, FindDeep, 0);
        Banner_ deep = Strip("fondo", "Limpieza a fondo", 0xE74D, "Junta todo lo que se puede liberar en un disco; en el de Windows, también lo que Windows guarda. Elegís antes de borrar.", deepRun, true, deepDrive.Items.Count > 1 ? deepDrive : null);
        deepRun.Enabled = cleanRun.Enabled = cleanAgain.Enabled = !working; Maker.Stack(info.Body, new Control[] { top.Panel, deep.Card, deep.Gap, Maker.Box(DockStyle.Bottom, 12, ""), card }); PageScroll(info.Body, 260);
    }

    // El análisis va en otro hilo. Con only, mide de nuevo solo esos orígenes; done es el texto que queda al terminar.
    private void Analyze(List<CacheEntry> only, string done)
    {
        if (working) { statusText.Text = "Esperá a que termine lo que estoy haciendo."; return; } Busy(true); statusText.Text = "Mirando qué se puede limpiar…";
        System.Threading.Tasks.Task.Factory.StartNew(() =>
        {
            Cleaner made = null; List<CacheRow> rows = null; string failed = null; try { made = new Cleaner(folder); rows = made.Measure(only ?? made.All(null), Say); } catch (Exception fault) { failed = fault.Message; Fault("analizar", fault); }
            Back(() =>
            {
                Busy(false); if (failed != null) { statusText.Text = "No pude analizar: " + failed; Opened(); return; } cleaner = made; Progress_(0.5);
                if (only != null && found != null) { foreach (CacheRow one in rows) { int at = found.FindIndex(old => old.Entry.Id == one.Entry.Id); if (at >= 0) found[at] = one; } } else found = rows;
                if (caches != null) FillClean(); if (heroValue != null) ShowHome(); statusText.Text = done ?? ""; if (only == null) Think();
            });
        });
    }
    private void Say(string text) { Hashtable opens = openProgress; if (opens != null) opens["Texto"] = Idioma.T(text); Back(() => statusText.Text = text); }
    // La ventana puede haberse cerrado mientras tanto.
    private void Back(Action work) { try { if (IsHandleCreated && !IsDisposed) BeginInvoke(work); } catch (InvalidOperationException) { } }
    private void Busy(bool on) { working = on; foreach (ModernButton one in new[] { cleanNow, deepRun, cleanRun, cleanAgain, ideaMove, ideaDrop, ideaAgain, ideaPhotos, ideaVideos, keptBack, keptDelete, keptEmpty, appAgain, appForce, appRemove, appUpgrade, startAgain, startSwitch, startSpare, tweakTune, tweakAdvised, tweakOff, tweakApply, tweakUndo, diagRun, diagBack, diagGo }) if (one != null) one.Enabled = !on; if (appList != null) AppButtons(); if (diskScan != null) foreach (ModernButton one in DiskButtons()) one.Enabled = !on;  if (!on) Idle_(); }
    // Al terminar un trabajo: lo que quedó esperando.
    private void Idle_() { Trim(); if (exitLater || updateAsked || pendingScan.Length > 0) Back(() => { if (working) return; if (exitLater) Exit(); else if (updateAsked) InstallUpdate(true); else if (pendingScan.Length > 0 && Visible) { string place = pendingScan; pendingScan = ""; Open("Disco"); ScanDisk(place); } }); }

    private void ShowReady()
    {
        if (thoughts == null) stats["Sugerencias"][1].Text = "analizando"; else { long sum = 0; foreach (Suggestion one in thoughts) sum += one.Bytes; Put_("Sugerencias", sum, thoughts.Count + " para revisar"); }
        if (found == null) { stats["Listo para limpiar"][1].Text = "analizando"; return; } long bytes = 0; int count = 0;
        foreach (CacheRow one in found) if (!one.Open && one.Bytes > 0 && !Cleaner.OnlyAsk(one.Entry.Category)) { bytes += one.Bytes; count++; } Put_("Listo para limpiar", bytes, "en " + count + (count == 1 ? " origen" : " orígenes"));
    }
    private void FillClean()
    {
        if (found == null) return; filling_ = true; caches.BeginUpdate(); caches.Items.Clear(); caches.Groups.Clear(); var groups = new Dictionary<string, ListViewGroup>(); foreach (string[] one in Cleaner.Categories) { groups[one[0]] = new ListViewGroup(one[0], one[1]); caches.Groups.Add(groups[one[0]]); }
        foreach (CacheRow row in found)
        {
            if (row.Bytes <= 0 && !row.Unmeasured) continue; string level = cleaner.Level(row.Entry.Category); var item = new ListViewItem(row.Entry.Name) { UseItemStyleForSubItems = false, Group = groups[row.Entry.Category], Tag = row, ToolTipText = string.Join("\n", row.Entry.Paths.ToArray()) };
            item.SubItems.Add(row.Unmeasured ? "a medir" : Data.Size(row.Bytes)).Tag = row.Bytes; item.SubItems.Add(row.Unmeasured ? "" : row.Files.ToString("N0")).Tag = (long)row.Files; item.SubItems.Add(row.Open ? Cleaner.Closable(row.Entry) ? "Abierta · marcala y la cierro" : "Abierta · se omite" : row.Entry.Admin != null && level != "Nunca" ? "Pide permiso" : level == "Automatico" ? "Automático" : level == "Sugerido" ? "Manual" : "Nunca").ForeColor = (Color)colors[row.Open ? "Warn" : level == "Automatico" ? "Accent" : "Muted"];
            item.Checked = !row.Open && level != "Nunca" && !Cleaner.OnlyAsk(row.Entry.Category); caches.Items.Add(item);
        }
        caches.EmptyText = "No hay cachés para limpiar. Todo en orden."; caches.SortBy(1, true); caches.EndUpdate(); caches.FitColumns(); filling_ = false; CleanSummary();
    }
    private List<CacheRow> Marked() { var some = new List<CacheRow>(); foreach (ListViewItem one in caches.CheckedItems) some.Add((CacheRow)one.Tag); return some; }
    private void CleanSummary()
    {
        List<CacheRow> some = Marked(); long bytes = 0; foreach (CacheRow one in some) bytes += one.Bytes;
        Array.Find(all, p => p.Name == "Limpieza").Header.Subtitle.Text = some.Count > 0 ? "Seleccionado: " + Data.Size(bytes) + " en " + some.Count + (some.Count == 1 ? " origen." : " orígenes.") + (some.Exists(one => one.Open && Cleaner.Closable(one.Entry)) ? " Lo que está abierto lo cierro, lo limpio y lo vuelvo a abrir." : "") : "Cachés que las apps vuelven a generar solas. Marcá lo que quieras limpiar.";
    }
    private void CleanChosen()
    {
        List<CacheRow> some = Marked(); if (some.Count == 0) { statusText.Text = "Marcá al menos un origen."; return; } if (working) { statusText.Text = "Esperá a que termine lo que estoy haciendo."; return; }
        // Se mira de nuevo qué está abierto: puede haber cambiado desde el análisis.
        List<CacheEntry> entries = some.ConvertAll(one => one.Entry), system = entries.FindAll(one => one.Admin != null); List<string> running = Cleaner.Running(), open = new List<string>(); foreach (CacheEntry one in entries) if (Cleaner.Closable(one) && Cleaner.IsOpen(one.Process, running) && !open.Contains(one.Name)) open.Add(one.Name);
        if (open.Count > 0 && !Ask(open.Count == 1 ? "Cerrar " + open[0] + " para limpiarla" : "Cerrar " + open.Count + " apps para limpiarlas", "•  " + string.Join("\n•  ", open.ToArray()) + "\n\nGuardá lo que tengas a medio hacer. " + (open.Count == 1 ? "La cierro, la limpio y la vuelvo a abrir" : "Las cierro de a una, las limpio y las vuelvo a abrir") + ". Las descargas en curso y las ventanas de incógnito no se recuperan. Si una app pregunta algo al cerrarse, la dejo como está.", "Cerrar y limpiar", "Cancelar", null, 500)) return;
        if (system.Count > 0 && !Ask("Limpiar Windows", string.Join("\n", system.ConvertAll(one => "•  " + one.Name + ". " + one.Paths[0]).ToArray()) + "\n\nEsto no pasa por la cuarentena: no se puede deshacer. Windows te va a pedir permiso." + (system.Exists(one => one.Admin == "componentes") ? " No apagues la compu hasta que termine." : ""), "Limpiar", "Cancelar", null, 520)) return;
        if (working) { statusText.Text = "Esperá a que termine lo que estoy haciendo."; return; } Busy(true); Cleaner by = cleaner;
        System.Threading.Tasks.Task.Factory.StartNew(() =>
        {
            List<CacheResult> results = null; string failed = null; try
            {
                // Solo se cierra lo que se acaba de aceptar: si otra se abrió mientras tanto, se omite.
                results = by.Clean(entries.FindAll(one => !open.Contains(one.Name)), "Manual", Say); if (open.Count > 0) results.AddRange(by.Clean(entries.FindAll(one => open.Contains(one.Name)), "Manual", Say, true, null));
            }
            catch (Exception fault) { failed = fault.Message; Fault("limpiar", fault); }
            Back(() =>
            {
                Busy(false); if (results != null) { lastClean = results; cleanDetail.Visible = true; }
                // Aunque falle a mitad de camino, algo pudo cambiar: se mide de nuevo.
                Analyze(entries, failed != null ? "No pude limpiar: " + failed : CleanedText(results));
            });
        });
    }
    private static string CleanedText(List<CacheResult> results)
    {
        long bytes = 0; int left = 0, back = 0; bool skipped = false; var stuck = new List<string>(); foreach (CacheResult one in results) { bytes += one.Bytes; left += one.Failed; skipped |= one.Skipped; if (one.Stuck) stuck.Add(one.Name); else if (one.Closed) back++; }
        return "Liberé " + Data.Size(bytes) + "." + (back > 0 ? " Cerré y volví a abrir " + back + (back == 1 ? " app." : " apps.") : "") + DeepClean.Skipped(results) + (stuck.Count > 0 ? " No pude volver a abrir " + string.Join(", ", stuck.ToArray()) + ": abrila vos." : "") + (left > 0 ? " " + left + " archivos estaban en uso y quedaron." : "") + (skipped || left > 0 ? " Tocá «Detalle» para ver cada uno." : "");
    }

    // ---- Limpiar ahora, «¿Qué limpiaría?» y la limpieza a fondo

    // Un trabajo largo en otro hilo; done recibe lo que devolvió, ya en la ventana.
    private void Work<T>(string says, string failed, Func<T> work, Action<T> done)
    {
        if (working) { statusText.Text = "Esperá a que termine lo que estoy haciendo."; return; } Busy(true); statusText.Text = says;
        System.Threading.Tasks.Task.Factory.StartNew(() => { T made = default(T); string why = null; try { made = work(); } catch (Exception fault) { why = fault.Message; Fault("trabajo «" + says + "»", fault); } Back(() => { Busy(false); if (why != null) { statusText.Text = failed + ": " + why; return; } statusText.Text = ""; done(made); }); });
    }
    private void CleanNow() { Work("Limpiando…", "No pude limpiar", () => new AutoClean(folder).Run("Manual", Say), done => { settings = Options.Read(folder); auto.Text = PilotText(); Analyze(null, AutoClean.Say(done)); }); }

    private void ShowAutoPreview() { Work("Mirando qué limpiaría, sin tocar nada…", "No pude mirar", () => new AutoClean(folder).Preview(Say), PreviewDialog); }
    private void PreviewDialog(List<AutoLine> lines)
    {
        if (lines.Count == 0) { Ask("Qué limpiaría", "Ahora mismo no hay nada para limpiar en automático.", "Entendido", "", null, 468); return; } long total = 0;
        ModernList list = List_(new[] { "Qué", "Origen", "Tamaño", "Detalle" }, new[] { 150, 260, 90, 260 }, 2, 3, lines.Count, 800);
        foreach (AutoLine one in lines) { total += one.Bytes; var item = new ListViewItem(one.Group) { ToolTipText = one.Name + ": " + one.Note }; item.SubItems.Add(one.Name); item.SubItems.Add(one.Bytes > 0 ? Data.Size(one.Bytes) : "—").Tag = one.Bytes; item.SubItems.Add(one.Note); list.Items.Add(item); }
        if (Ask("Qué limpiaría", "Liberaría " + Data.Size(total) + ". No toqué nada. " + (Cleans() ? "La limpieza automática está activa: esto es lo que haría la próxima vez." : "La limpieza automática está apagada: esto es lo que haría «Limpiar ahora»."), "Limpiar ahora", "Cerrar", list, 850)) CleanNow();
    }

    private void FindDeep() { string root = deepDrive.SelectedItem + "\\"; Work("Buscando todo lo que se puede liberar…", "No pude buscar", () => DeepClean.Find(folder, root, Say), plan => ShowDeepClean(plan, root)); }
    private static string DeepTotal(List<DeepItem> plan) { long bytes = 0; foreach (DeepItem one in plan) if (one.On) bytes += one.Bytes; return "Marcado: " + Data.Size(bytes) + (plan.Exists(one => one.On && one.Unmeasured) ? " y lo que Windows encuentre de más" : "") + "."; }
    private void ShowDeepClean(List<DeepItem> plan, string root)
    {
        // Archivos tuyos que quizás sobran: no son caché, así que van por Sugerencias, con cuarentena.
        string drive = root.TrimEnd('\\'); long loose = 0; if (thoughts != null) foreach (Suggestion one in thoughts) if (Array.Exists(one.Paths, path => path.StartsWith(root, StringComparison.OrdinalIgnoreCase))) loose += one.Bytes; string more = loose >= 100L * 1048576 ? " En Sugerencias hay " + Data.Size(loose) + " de este disco para revisar." : "";
        if (!plan.Exists(one => one.Id != "abiertas")) { Ask("Limpieza a fondo", "No encontré nada para liberar en " + drive + ": está limpio." + more, "Entendido", "", null, 468); return; }
        ModernList list = List_(new[] { "Qué", "Tamaño", "Mi consejo", "Qué pasa" }, new[] { 250, 85, 115, 450 }, 1, 0, Math.Min(8, plan.Count) + 2, 900); list.CheckBoxes = true; list.DetailColumn = 3; list.SmallImageList.ImageSize = new Size(1, S(42)); TextLabel note = Maker.Label(DeepTotal(plan), Font_("Strong"), "accent", true);
        foreach (DeepItem one in plan)
        {
            string advice = DeepClean.Advice(one, one.On); var item = new ListViewItem(one.Name) { UseItemStyleForSubItems = false, ToolTipText = one.Name + ": " + one.Text, Tag = one, Checked = one.On }; if (one.Id == "abiertas") item.ForeColor = (Color)colors["Muted"];
            item.SubItems.Add(one.Bytes > 0 ? Data.Size(one.Bytes) : one.Unmeasured ? "a medir" : "—").Tag = one.Bytes; item.SubItems.Add(advice).ForeColor = (Color)colors[advice == "Conviene" ? "Accent" : advice == "Elegís vos" ? "Warn" : "Muted"]; item.SubItems.Add(one.Text); list.Items.Add(item);
        }
        // Lo abierto se muestra para que se sepa, pero no se puede elegir.
        list.ItemChecked += delegate(object sender, ItemCheckedEventArgs e) { var one = (DeepItem)e.Item.Tag; if (one.Id == "abiertas") { if (e.Item.Checked) e.Item.Checked = false; return; } one.On = e.Item.Checked; note.Text = DeepTotal(plan); };
        // Cuánto querés liberar: marca la combinación que llega sin pasarse de más.
        var safe = new HashSet<string>(plan.FindAll(one => one.On).ConvertAll(one => one.Id)); int[] goals = { 0, 5, 10, 25, 50, 100 }; ModernCombo goal = Maker.Combo(230, Font_("Body")); goal.AccessibleName = Idioma.T("Cuánto liberar"); foreach (int one in goals) goal.Items.Add(one == 0 ? Idioma.T("Todo lo que conviene") : Idioma.T("Liberar " + one + " GB")); goal.SelectedIndex = 0;
        goal.SelectedIndexChanged += delegate
        {
            int many = goals[Math.Max(0, goal.SelectedIndex)]; long missing = 0; if (many == 0) foreach (DeepItem one in plan) one.On = safe.Contains(one.Id); else missing = DeepClean.Choose(plan, safe, (long)many << 30); foreach (ListViewItem item in list.Items) { var one = (DeepItem)item.Tag; bool on = one.On; if (item.Checked != on) item.Checked = on; }
            note.Text = DeepTotal(plan) + (missing > 0 ? " " + Idioma.T("Faltan " + Data.Size(missing) + ": mirá lo que dice «Elegís vos».") : "");
        };
        Panel panel = Maker.Box(DockStyle.None, 0, ""); panel.Size = new Size(list.Width, list.Height + S(42)); list.Location = Point.Empty; note.Location = new Point(0, list.Height + S(15)); goal.Location = new Point(list.Width - goal.Width, list.Height + S(8)); panel.Controls.AddRange(new Control[] { list, note, goal });
        string text = "Acá está solo lo que se puede borrar sin afectar a tus programas ni a Windows. Viene marcado lo que se vuelve a crear solo; lo demás lo elegís vos. Esto no pasa por la cuarentena." + (plan.Exists(one => one.Id.StartsWith("windows|") || one.Id.StartsWith("espacio|")) ? " Para lo de Windows hace falta permiso de administrador." : "");
        if (!Ask("Limpieza a fondo de " + drive, text + more, "Limpiar lo marcado", "Cancelar", panel, 950)) return; List<DeepItem> chosen = plan.FindAll(one => one.On && one.Id != "abiertas"); if (chosen.Count == 0) { statusText.Text = "No marcaste nada."; return; }
        if (chosen.Exists(one => one.Id == "espacio|anterior") && !Ask("Borrar la versión anterior de Windows", "Después de esto no vas a poder volver a la versión anterior de Windows desde Configuración. ¿Seguro?", "Borrar", "Cancelar", null, 468, true)) return;
        Work("Limpiando a fondo…", "No pude limpiar", () => DeepClean.Run(folder, chosen, root, Say), done => { lastClean = done.Clean; cleanDetail.Visible = lastClean.Count > 0; Analyze(null, DeepClean.Say(done)); });
    }

    private void ShowCleaned()
    {
        if (lastClean == null) return; ModernList list = List_(new[] { "Origen", "Liberado", "Resultado" }, new[] { 260, 100, 380 }, 1, 2, lastClean.Count, 780);
        foreach (CacheResult one in lastClean)
        {
            string state = one.Skipped ? "No lo toqué: " + one.Reason : one.Failed > 0 ? "Quedaron " + one.Failed + " archivos en uso" + (one.Error != null ? " (" + one.Error + ")" : "") : one.Files > 0 ? "Listo: " + Cleaner.Count(one.Files) + (one.Closed ? "; la cerré y la volví a abrir" : "") : "No había nada"; if (one.Stuck) state += ". No pude volver a abrirla";
            var item = new ListViewItem(one.Name) { ToolTipText = one.Name + ": " + state }; item.SubItems.Add(Data.Size(one.Bytes)).Tag = one.Bytes; item.SubItems.Add(state); list.Items.Add(item);
        }
        Ask("Detalle de la última limpieza", "Lo que quedó suele estar en uso: se limpia la próxima vez que el programa esté cerrado.", "Cerrar", "", list, 830);
    }

    // ---- Sugerencias

    private void BuildIdeas()
    {
        PageInfo info = Array.Find(all, p => p.Name == "Sugerencias"); PageHeader top = Header_(info); ideaAgain = Button_("Analizar", 0xE72C, Think, 0); ideaWhy = Button_("¿Por qué?", 0xE946, Why, 8); ideaDrop = Button_("Descartar", 0xE711, Drop, 8);
        ideaMove = Maker.Button("Mover a la cuarentena", ((char)0xEA18).ToString(), true, Font_("Strong"), Font_("Icon")); ideaMove.Margin = Pad(8, 0, 0, 0); ideaMove.Click += delegate { List<Suggestion> some = Picked(true); if (some.Count == 0) { statusText.Text = "Marcá al menos una sugerencia."; return; } MoveIdeas(some); }; top.Actions.Controls.AddRange(new Control[] { ideaAgain, ideaWhy, ideaDrop, ideaMove });
        ideas = List_(new[] { "Nombre", "Por qué", "Tamaño", "Último uso", "Confianza" }, new[] { 260, 300, 100, 120, 100 }, 2, 0, 8, 800); ideas.Dock = DockStyle.Fill; ideas.CheckBoxes = true; ideas.Columns[3].TextAlign = HorizontalAlignment.Right; ideas.Spare = new[] { 4, 3 }; ideas.DetailColumn = 1; ideas.SmallImageList.ImageSize = new Size(1, S(42));
        ideas.StrongFont = Font_("Strong"); ideas.EmptyText = "Analizando…"; ideas.EmptyGlyph = info.Nav.Glyph; ideas.ItemChecked += delegate { if (!filling_) IdeaSummary(); }; ideas.DoubleClick += delegate { Why(); }; PathMenu(ideas, one => ((Suggestion)one).Paths, row => { Forget((Suggestion)row.Tag); IdeasChanged(); }); ideas.SelectedIndexChanged += delegate { WhyButton(); };
        CardPanel card = Maker.Card(6, ""); card.Dock = DockStyle.Fill; Maker.Stack(card, new Control[] { TwinBar(), ideas }); Maker.Stack(info.Body, new Control[] { top.Panel, OfferCard(), offerGap, Maker.Box(DockStyle.Bottom, 12, ""), card }); PageScroll(info.Body, 210);
        foreach (ModernButton one in new[] { ideaMove, ideaDrop, ideaAgain, ideaPhotos, ideaVideos }) one.Enabled = !working;
    }
    private void Think()
    {
        if (working) { statusText.Text = "Esperá a que termine lo que estoy haciendo."; return; } Busy(true); string before = statusText.Text;
        System.Threading.Tasks.Task.Factory.StartNew(() =>
        {
            List<Suggestion> some = null; string failed = null; try { some = new Suggester(folder).Find(Say); } catch (Exception fault) { failed = fault.Message; Fault("buscar sugerencias", fault); }
            Back(() => { Busy(false); if (failed != null) { statusText.Text = "No pude buscar sugerencias: " + failed; Opened(); return; } Progress_(0.88); thoughts = some; thoughts.AddRange(Known(some)); Put("UltimoAnalisis", DateTime.Now.ToString("o")); statusText.Text = before; IdeasChanged(); if (apps == null) { afterScan = before; ScanApps(); } else if (startsAgain) ScanStarts(() => before, "Mirando qué arranca con Windows…"); startsAgain = false; if (Loaded && !working) Scanned(); });
        });
    }
    private void IdeasChanged() { if (ideas != null) FillIdeas(); if (heroValue != null) ShowHome(); if (kept != null) ShowQuarantine(); else Badges(); }
    private void FillIdeas()
    {
        if (thoughts == null) { IdeaSummary(); return; } filling_ = true; ideas.BeginUpdate(); ideas.Items.Clear(); ideas.Groups.Clear(); var groups = new Dictionary<string, ListViewGroup>(); foreach (string[] one in Suggester.Categories) { groups[one[0]] = new ListViewGroup(one[0], one[1]); ideas.Groups.Add(groups[one[0]]); }
        foreach (Suggestion one in thoughts)
        {
            string paths = string.Join("\n", one.Paths, 0, Math.Min(5, one.Paths.Length)) + (one.Paths.Length > 5 ? "\n…y " + (one.Paths.Length - 5) + " más" : ""); var item = new ListViewItem(one.Name) { UseItemStyleForSubItems = false, Group = groups[one.Category], Tag = one, ToolTipText = one.Reason + ".\n" + paths };
            item.SubItems.Add(one.Reason); item.SubItems.Add(Data.Size(one.Bytes)).Tag = one.Bytes; item.SubItems.Add(Data.Age(one.LastUse.ToString("o"))).Tag = (long)one.Days; ListViewItem.ListViewSubItem sure = item.SubItems.Add(one.Confidence); sure.Tag = (long)one.Score; sure.ForeColor = (Color)colors[one.Confidence == "Alta" ? "Accent" : one.Confidence == "Media" ? "Ink" : "Muted"];
            item.Checked = one.Confidence == "Alta"; ideas.Items.Add(item);
        }
        ideas.EmptyText = "No encontré nada para sugerirte. Volvé en unos días."; ideas.SortBy(2, true); ideas.EndUpdate(); ideas.FitColumns(); filling_ = false; IdeaSummary(); WhyButton(); ShowOffer();
    }
    private List<Suggestion> Picked(bool marked) { var some = new List<Suggestion>(); if (marked) foreach (ListViewItem one in ideas.CheckedItems) some.Add((Suggestion)one.Tag); else foreach (ListViewItem one in ideas.SelectedItems) some.Add((Suggestion)one.Tag); return some; }
    private long KeepDays() { object days = Data.Read(Path.Combine(folder, "ajustes.json"))["DiasCuarentena"]; return days == null ? 14 : Data.Long(days); }
    private void IdeaSummary()
    {
        List<Suggestion> some = Picked(true); long bytes = 0; foreach (Suggestion one in some) bytes += one.Bytes; long days = KeepDays();
        Array.Find(all, p => p.Name == "Sugerencias").Header.Subtitle.Text = some.Count > 0 ? "Seleccionado: " + Data.Size(bytes) + ". Va a la cuarentena por " + days + " días: lo podés restaurar." : "Cosas que probablemente ya no uses. Nada se borra enseguida: queda " + days + " días en la cuarentena.";
    }
    private void MoveIdeas(List<Suggestion> some)
    {
        if (working) { statusText.Text = "Esperá a que termine lo que estoy haciendo."; return; } Busy(true); long days = KeepDays();
        System.Threading.Tasks.Task.Factory.StartNew(() =>
        {
            var errors = new List<string>(); var done = new List<Suggestion>(); long moved = 0, joined = 0; int links = 0;
            try { var by = new Suggester(folder); foreach (Suggestion one in some) { Say("Moviendo " + one.Name + "…"); try { long bytes = by.Apply(one, "Manual"); if (one.Unify) { joined += bytes; links++; } else moved += bytes; done.Add(one); } catch (Exception fault) { errors.Add("• " + one.Name + ": " + fault.Message); } } if (done.Count > 0) Suggester.Decide(folder, done, true); }
            catch (Exception fault) { errors.Add("• " + fault.Message); Fault("sugerencias", fault); }
            Back(() =>
            {
                Busy(false); foreach (Suggestion one in done) Forget(one);
                // Si había más copias del archivo que se fue, sus sugerencias ya no sirven.
                thoughts.RemoveAll(one => (one.Original != null && !File.Exists(one.Original)) || (one.Similar != null && !File.Exists(one.Similar))); IdeasChanged(); int kept_ = done.Count - links;
                statusText.Text = (kept_ > 0 ? "Moví " + kept_ + " a la cuarentena (" + Data.Size(moved) + "). Lo podés restaurar durante " + days + " días. " : "") + (links > 0 ? "Unifiqué " + links + " modelos repetidos y liberé " + Data.Size(joined) + "." : ""); if (errors.Count > 0) Ask("No salió todo", "No pude mover:\n" + string.Join("\n", errors.ToArray()), "Entendido", "", null, 468);
            });
        });
    }
    private void Drop()
    {
        List<Suggestion> some = Picked(false); if (some.Count == 0) some = Picked(true); if (some.Count == 0) { statusText.Text = "Elegí una sugerencia para descartar."; return; }
        try { Suggester.Decide(folder, some, false); } catch (Exception fault) { statusText.Text = "No pude guardarlo: " + fault.Message; return; } foreach (Suggestion one in some) Forget(one); IdeasChanged(); statusText.Text = "Descartado. Si lo descartás otra vez, no te lo vuelvo a sugerir.";
    }
    private void Why()
    {
        List<Suggestion> some = Picked(false); if (some.Count == 0) { statusText.Text = "Elegí una sugerencia de la lista y te cuento por qué aparece."; return; } Suggestion one = some[0]; if (Paired(one)) { Compare(one); return; } var lines = new List<string>(one.Detail ?? new[] { one.Reason + "." });
        lines.Add("Confianza " + one.Confidence.ToLower() + ": " + one.Score + " de 100. " + (one.Confidence == "Alta" ? "Por eso viene marcada." : "Por eso no viene marcada: decidís vos.")); string where = string.Join("\n", one.Paths, 0, Math.Min(3, one.Paths.Length)) + (one.Paths.Length > 3 ? "\n…y " + (one.Paths.Length - 3) + " más" : "");
        if (Ask("Por qué te sugiero «" + one.Name + "»", "•  " + string.Join("\n\n•  ", lines.ToArray()) + "\n\nOcupa " + Data.Size(one.Bytes) + " en:\n" + where, "Abrir ubicación", "Cerrar", null, 560)) using (System.Diagnostics.Process.Start("explorer.exe", "/select,\"" + one.Paths[0] + "\"")) { }
    }

    private void BuildQuarantine()
    {
        PageInfo info = Array.Find(all, p => p.Name == "Cuarentena"); PageHeader top = Header_(info); keptBack = Button_("Restaurar", 0xE7A7, RestoreKept, 0); keptDelete = Button_("Eliminar ahora", 0xE711, delegate { DeleteKept(false); }, 8);
        keptEmpty = Maker.Button("Vaciar cuarentena", ((char)0xE74D).ToString(), true, Font_("Strong"), Font_("Icon")); keptEmpty.Margin = Pad(8, 0, 0, 0); keptEmpty.Click += delegate { DeleteKept(true); }; top.Actions.Controls.AddRange(new Control[] { keptBack, keptDelete, keptEmpty });
        kept = List_(new[] { "Nombre", "Por qué", "Tamaño", "Movido", "Se borra" }, new[] { 260, 280, 100, 120, 110 }, 2, 0, 8, 800); kept.Dock = DockStyle.Fill; kept.CheckBoxes = true; kept.Columns[3].TextAlign = kept.Columns[4].TextAlign = HorizontalAlignment.Right;
        kept.Spare = new[] { 3, 1 }; kept.EmptyText = "La cuarentena está vacía"; kept.EmptyGlyph = info.Nav.Glyph; kept.StrongFont = Font_("Strong"); kept.EmptyHint = "Lo que quites desde Sugerencias o Disco espera acá antes de borrarse, por si te arrepentís.";
        CardPanel card = Maker.Card(6, ""); card.Dock = DockStyle.Fill; card.Controls.Add(kept); Maker.Stack(info.Body, new Control[] { top.Panel, Maker.Box(DockStyle.Bottom, 12, ""), card });
    }

    private void ShowQuarantine()
    {
        List<Hashtable> items; TextLabel says = Array.Find(all, p => p.Name == "Cuarentena").Header.Subtitle; try { items = new Quarantine(folder).Items(); } catch (Exception fault) { Fault("leer la cuarentena", fault); kept.Items.Clear(); keptBack.Visible = keptDelete.Visible = keptEmpty.Visible = false; says.Text = "No pude leer la cuarentena: " + fault.Message; return; }
        long total = 0; kept.BeginUpdate(); kept.Items.Clear();
        foreach (Hashtable one in items)
        {
            var item = new ListViewItem(one["Nombre"] as string ?? "") { Tag = one }; var paths = new List<string>(); foreach (object part in Data.Many(one["Elementos"])) { var table = part as Hashtable; if (table != null) paths.Add(table["Original"] as string ?? ""); } item.ToolTipText = string.Join("\n", paths.ToArray());
            long bytes = Data.Long(one["Bytes"]); total += bytes; DateTime moved, end; DateTime.TryParse(one["Fecha"] as string, out moved); DateTime.TryParse(one["Vence"] as string, out end); double days = Math.Ceiling((end - DateTime.Now).TotalDays);
            item.SubItems.Add(one["Motivo"] as string ?? ""); item.SubItems.Add(Data.Size(bytes)).Tag = bytes; item.SubItems.Add(Data.Age(one["Fecha"])).Tag = moved; item.SubItems.Add(days <= 0 ? "hoy" : days == 1 ? "mañana" : "en " + days + " días").Tag = end; kept.Items.Add(item);
        }
        kept.SortBy(3, true); kept.EndUpdate(); kept.FitColumns(); keptBack.Visible = keptDelete.Visible = keptEmpty.Visible = items.Count > 0;
        says.Text = items.Count > 0 ? items.Count + " elementos, " + Data.Size(total) + ". Se borran solos cuando vencen; hasta entonces los podés restaurar." : "Lo que muevas acá se borra solo cuando vence. Hasta entonces lo podés restaurar."; Badges();
    }

    // Lo marcado; si no marcaste nada, lo seleccionado.
    private List<Hashtable> Chosen_()
    {
        var some = new List<Hashtable>(); foreach (ListViewItem one in kept.CheckedItems) some.Add((Hashtable)one.Tag); if (some.Count == 0) foreach (ListViewItem one in kept.SelectedItems) some.Add((Hashtable)one.Tag); return some;
    }
    private void RestoreKept()
    {
        List<Hashtable> some = Chosen_(); if (some.Count == 0) { statusText.Text = "Marcá lo que querés restaurar."; return; } var store = new Quarantine(folder);
        Work("Restaurando", some, store.Restore, "Restauré " + some.Count + (some.Count == 1 ? " elemento" : " elementos") + " a su lugar." + (some.Exists(Quarantine.HasRegistry) ? " También volvió lo que tenía en el registro." : ""), "No pude restaurar todo:", () => { var names = new List<string>(); foreach (Hashtable one in some) { string name = Quarantine.Reinstall(one); if (name != null && !names.Contains(name)) names.Add(name); } if (names.Count > 0) Reinstall(names); });
    }
    private void DeleteKept(bool everything)
    {
        List<Hashtable> some = Chosen_(); if (everything) { some.Clear(); foreach (ListViewItem one in kept.Items) some.Add((Hashtable)one.Tag); } if (some.Count == 0) { statusText.Text = everything ? "La cuarentena ya está vacía." : "Marcá lo que querés eliminar."; return; }
        long bytes = 0; foreach (Hashtable one in some) bytes += Data.Long(one["Bytes"]);
        if (!Ask("Eliminar definitivamente", "Se van a borrar para siempre " + (some.Count == 1 ? "1 elemento" : some.Count + " elementos") + " (" + Data.Size(bytes) + "). Esto no se puede deshacer.", "Eliminar", "Cancelar", null, 468, true)) return;
        var store = new Quarantine(folder); Work("Eliminando", some, store.Remove, "Listo, eliminado.", "No pude eliminar todo. Cerrá lo que lo esté usando y probá de nuevo:");
    }
    private void Work(string doing, List<Hashtable> some, Action<string> one, string done, string failed, Action after = null)
    {
        if (working) { statusText.Text = "Esperá a que termine lo que estoy haciendo."; return; } Busy(true);
        System.Threading.Tasks.Task.Factory.StartNew(() =>
        {
            var errors = new List<string>();
            foreach (Hashtable item in some) { string name = item["Nombre"] as string; Say(doing + " " + name + "…"); try { one(item["Id"] as string); } catch (Exception fault) { errors.Add("• " + name + ": " + fault.Message); } }
            Back(() => { Busy(false); ShowQuarantine(); statusText.Text = errors.Count > 0 ? "" : done; if (errors.Count > 0) Ask("No salió todo", failed + "\n" + string.Join("\n", errors.ToArray()), "Entendido", "", null, 468); else if (after != null) after(); });
        });
    }

    private void BuildHistory()
    {
        PageInfo info = Array.Find(all, p => p.Name == "Historial"); FlowLayoutPanel actions = Header_(info).Actions;
        drive = Maker.Combo(80, Font_("Body")); drive.Margin = Pad(0, 1, 8, 0); range = Maker.Combo(160, Font_("Body")); range.Margin = Pad(0, 1, 0, 0);
        foreach (string one in new[] { "Últimos 30 días", "Últimos 90 días", "Último año" }) range.Items.Add(Idioma.T(one)); range.SelectedIndex = 0;
        drive.SelectedIndexChanged += delegate { if (!filling) ShowHistory(); }; range.SelectedIndexChanged += delegate { if (!filling) ShowHistory(); };
        actions.Controls.AddRange(new Control[] { drive, range, Button_("Compartir", 0xE91B, ShowShare, 8), Button_("Qué creció", 0xE9D2, ShowGrowth, 8), Button_("Ver registro", 0xE8A5, ShowLog, 8) });

        freeChart = new HistoryChart(); freedChart = new HistoryChart(); CardPanel free = ChartCard("Espacio libre", freeChart, false, "Todavía no hay mediciones suficientes. Con el piloto automático mido el disco cada media hora.", out freeTitle); TextLabel none;
        CardPanel freed = ChartCard("Lo que liberé por mes", freedChart, true, "Todavía no liberé espacio en estos meses.", out none);
        var charts = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 1, RowCount = 2 }; charts.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100)); charts.RowStyles.Add(new RowStyle(SizeType.Percent, 50)); charts.RowStyles.Add(new RowStyle(SizeType.Percent, 50));
        free.Margin = Pad(0, 0, 0, 14); freed.Margin = Pad(0, 0, 0, 0); charts.Controls.Add(free, 0, 0); charts.Controls.Add(freed, 0, 1);
        Maker.Stack(info.Body, new Control[] { info.Header.Panel, Maker.Box(DockStyle.Bottom, 12, ""), charts });
    }

    private CardPanel ChartCard(string name, HistoryChart chart, bool bars, string empty, out TextLabel heading)
    {
        CardPanel card = Maker.Card(18, ""); card.Dock = DockStyle.Fill; heading = Maker.Label(name, Font_("Section"), "", false); heading.Dock = DockStyle.Top; heading.Height = S(34);
        chart.Dock = DockStyle.Fill; chart.Bars = bars; chart.Font = Font_("Body"); chart.SmallFont = Font_("Small"); chart.EmptyText = Idioma.T(empty); Maker.Stack(card, new Control[] { heading, chart }); return card;
    }

    // ---- Datos de la página

    public void ShowHistory()
    {
        var data = new HistoryData(Data.Read(Path.Combine(folder, "historial.json"))); string system = Path.GetPathRoot(Environment.SystemDirectory), chosen = drive.SelectedItem as string;
        filling = true; drive.Items.Clear(); foreach (string one in data.Drives(system)) drive.Items.Add(one.TrimEnd('\\')); drive.SelectedIndex = Math.Max(0, drive.Items.IndexOf(chosen ?? system.TrimEnd('\\'))); filling = false;
        string name = (string)drive.SelectedItem; int days = new[] { 30, 90, 365 }[Math.Max(0, range.SelectedIndex)]; DateTime now = DateTime.Now; var culture = Idioma.Culture;
        List<HistoryData.Free> series = data.Series(name + "\\", days, 400, now); freeTitle.Text = "Espacio libre en " + name;
        if (series.Count >= 2)
        {
            DateTime first = series[0].When; double span = Math.Max(1, (series[series.Count - 1].When - first).TotalSeconds);
            freeChart.SetData(series.ConvertAll(p => p.Bytes).ToArray(), HistoryData.Labels(series), series.ConvertAll(p => p.When.ToString(Idioma.T("d MMM, HH:mm"), culture) + ": " + Data.Size((long)p.Bytes) + " libres").ToArray(), series.ConvertAll(p => (p.When - first).TotalSeconds / span).ToArray());
        }
        else freeChart.SetData(null, null, null, null);
        List<HistoryData.Month> months = data.Months(days > 90 ? 12 : 6, now);
        freedChart.SetData(months.ConvertAll(m => (double)m.Bytes).ToArray(), months.ConvertAll(m => m.When.ToString("MMM", culture)).ToArray(), months.ConvertAll(m => m.Name + (Idioma.English ? " " : " de ") + m.When.Year + ": " + Data.Size(m.Bytes)).ToArray(), null);
        Array.Find(all, p => p.Name == "Historial").Header.Subtitle.Text = HistoryData.Summary(name, series, months);
    }

    private static readonly string[] ready = { "Inicio", "Limpieza", "Sugerencias", "Aplicaciones", "Disco", "Cuarentena", "Arranque", "Optimizar", "Diagnóstico", "Juegos", "Rendimiento", "Herramientas", "Historial", "Ajustes", "Asistente" };
    private void Open(string name)
    {
        if (Array.IndexOf(ready, name) < 0) { statusText.Text = "«" + name + "» todavía está en la versión completa: esta prueba trae " + string.Join(", ", ready) + "."; return; }
        PageInfo next = Array.Find(all, p => p.Name == name); if (!working) statusText.Text = "";
        // Cada página se arma la primera vez que se abre, ya con su tamaño: si no, las tarjetas empiezan angostas y quedan mal acomodadas.
        if (next.Body == null) { next.Body = Maker.Box(DockStyle.Fill, 0, "page"); next.Body.Visible = false; if (host.Width > 100) next.Body.Size = host.DisplayRectangle.Size; if (name == "Inicio") BuildHome(); else if (name == "Limpieza") BuildClean(); else if (name == "Sugerencias") BuildIdeas(); else if (name == "Historial") BuildHistory(); else if (name == "Aplicaciones") BuildApps(); else if (name == "Arranque") BuildStarts(); else if (name == "Disco") BuildDisk(); else if (name == "Optimizar") BuildTweaks(); else if (name == "Diagnóstico") BuildDiag(); else if (name == "Juegos") BuildGames(); else if (name == "Rendimiento") BuildPerf(); else if (name == "Herramientas") BuildTools(); else if (name == "Ajustes") BuildSettings(); else if (name == "Asistente") BuildAssistant(); else BuildQuarantine(); AskButton(next); host.Controls.Add(next.Body); Painter.Paint(next.Body, colors, dark, Hues(), perfPart); }
        if (name == "Inicio") homeShape(false); if (page != null && page != next) { page.Body.Visible = false; page.Nav.Selected = false; } page = next; next.Nav.Selected = true; next.Body.Visible = true; if (name == "Inicio") ShowHome(); else if (name == "Limpieza") FillClean(); else if (name == "Sugerencias") FillIdeas(); else if (name == "Historial") ShowHistory(); else if (name == "Aplicaciones") FillApps(); else if (name == "Arranque") { FillStarts(); if (starts != null && starts.Exists(one => one.On)) GeminiReview("arranque"); } else if (name == "Disco") ShowDisk(); else if (name == "Optimizar") { ShowTweaks(); GeminiReview("optimizar"); } else if (name == "Diagnóstico") ShowDiag(); else if (name == "Juegos") { ShowGames(); GeminiReview("juegos"); } else if (name == "Rendimiento") ShowPerf(); else if (name == "Herramientas") FillTools(); else if (name == "Ajustes") SyncSettings(); else if (name == "Asistente") ShowAssistant(); else ShowQuarantine(); if (next.Header != null) RoomForActions(next.Header); Action late; if (geminiLate.TryGetValue(name, out late)) { geminiLate.Remove(name); late(); } PageAgain();
    }

    private void ShowLog()
    {
        string file = Path.Combine(folder, "registro-limpieza.log"); List<HistoryData.Entry> entries = HistoryData.Log(Data.Shared(file), 500);
        if (entries.Count == 0) { statusText.Text = "Todavía no hay nada en el registro."; return; }
        ModernList list = List_(new[] { "Fecha", "Qué", "Origen", "Tamaño", "Detalle" }, new[] { 140, 190, 280, 90, 240 }, 3, 4, entries.Count, 960); list.BeginUpdate();
        foreach (HistoryData.Entry entry in entries)
        {
            var item = new ListViewItem(entry.When.ToString(Idioma.T("d/M/yyyy HH:mm"))); item.SubItems[0].Tag = entry.When; item.SubItems.Add(entry.Action); item.SubItems.Add(entry.Source);
            item.SubItems.Add(entry.Bytes != 0 ? Data.Size(entry.Bytes) : "").Tag = entry.Bytes; item.SubItems.Add(entry.Detail); item.ToolTipText = entry.Action + " · " + entry.Source + " · " + entry.Detail; list.Items.Add(item);
        }
        list.EndUpdate();
        if (Ask("Registro", "Las últimas " + entries.Count + " cosas que hice: limpiezas, la cuarentena, desinstalaciones y actualizaciones. El archivo completo está en " + file + ".", "Abrir el archivo", "Cerrar", list, 1010))
            System.Diagnostics.Process.Start(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "notepad.exe"), "\"" + file + "\"");
    }

    private void ShowGrowth()
    {
        Hashtable data = Data.Read(Path.Combine(folder, "crecimiento.json")); List<HistoryData.Grown> grown = HistoryData.Growth(data, 200L * 1024 * 1024, 8);
        if (grown == null)
        {
            if (Ask("Qué creció", "Todavía no tengo dos mediciones para comparar. Mido tu perfil, AppData y ProgramData una vez por semana; ¿hago la primera ahora? Tarda unos segundos.", "Medir ahora", "Cancelar", null, 468)) Do("Midiendo qué creció…", () => { Watchman.Growth(folder, null); return true; }, done => statusText.Text = "Listo. En una semana te puedo decir qué creció."); return;
        }
        string span = "del " + DateTime.Parse((string)((Hashtable)data["Anterior"])["Fecha"]).ToString(Idioma.T("d/M")) + " al " + DateTime.Parse((string)((Hashtable)data["Actual"])["Fecha"]).ToString(Idioma.T("d/M"));
        if (grown.Count == 0) { Ask("Qué creció", "Nada creció más de 200 MB " + span + ".", "Entendido", "", null, 468); return; }
        ModernList list = List_(new[] { "Carpeta", "Creció", "Ahora", "Dónde" }, new[] { 220, 90, 90, 360 }, 1, 3, grown.Count, 820); list.Columns[2].TextAlign = HorizontalAlignment.Right; long total = 0;
        foreach (HistoryData.Grown one in grown) { total += one.More; var item = new ListViewItem(Path.GetFileName(one.Path)); item.SubItems.Add("+" + Data.Size(one.More)).Tag = one.More; item.SubItems.Add(Data.Size(one.Now)).Tag = one.Now; item.SubItems.Add(one.Path + (one.New ? " (nueva)" : "")); item.ToolTipText = one.Path; item.Tag = one.Path; list.Items.Add(item); } string chosen = null; list.SelectedIndexChanged += delegate { chosen = list.SelectedItems.Count > 0 ? (string)list.SelectedItems[0].Tag : null; };
        if (Ask("Qué creció", "Lo que más creció " + span + ", en total " + Data.Size(total) + ". Elegí una y tocá «Ver en Disco» para mirar adentro.", "Ver en Disco", "Cerrar", list, 870) && chosen != null) { Open("Disco"); ScanDisk(chosen); }
    }

    private ModernList List_(string[] names, int[] wide, int right, int fill, int rows, double width)
    {
        var list = new ModernList { Font = Font_("Body"), SmallFont = Font_("Small"), GlyphFont = Font_("IconBig"), Zoom = (float)scale, ShowItemToolTips = true };
        for (int i = 0; i < names.Length; i++) { ColumnHeader column = list.Columns.Add(Idioma.T(names[i]), S(wide[i])); if (i == right) column.TextAlign = HorizontalAlignment.Right; }
        list.FillColumn = fill; list.SmallImageList = new ImageList { ImageSize = new Size(1, S(30)) }; list.Size = new Size(S(width), S(Math.Min(380, 40 + 31 * Math.Max(1, rows)))); return list;
    }

    private bool Ask(string heading, string text, string ok, string cancel, Control list, double width, bool danger = false)
    {
        using (var dialog = new Form { Text = "NitroSweep", AutoScaleMode = AutoScaleMode.None, FormBorderStyle = FormBorderStyle.FixedDialog, MaximizeBox = false, MinimizeBox = false, ShowInTaskbar = false, StartPosition = FormStartPosition.CenterParent, Font = Font_("Body"), Icon = Icon })
        {
            Panel body = Maker.Box(DockStyle.Fill, 0, ""); TextLabel head = Maker.Label(heading, Font_("Section"), "", true); head.Location = new Point(S(24), S(20));
            Size area = Screen.FromControl(this).WorkingArea.Size; int wide = Math.Min(S(width), area.Width - S(24)); TextLabel message = Maker.Label(text, Font_("Body"), "", true); message.MaximumSize = new Size(wide - S(48), 0); message.Location = new Point(S(24), S(54));
            body.Controls.Add(head); body.Controls.Add(message); int low = message.Bottom;
            if (list != null) { list.Location = new Point(S(24), low + S(16)); if (list is ModernList) { list.Width = Math.Min(list.Width, wide - S(48)); list.Height = Math.Min(list.Height, Math.Max(S(150), area.Height - list.Top - S(28) - S(64) - S(60))); } body.Controls.Add(list); low = list.Bottom; }
            var buttons = new FlowLayoutPanel { Dock = DockStyle.Bottom, FlowDirection = FlowDirection.RightToLeft, Height = S(64), Padding = Pad(16, 14, 16, 14), Tag = "page" };
            ModernButton yes = Maker.Button(ok, "", true, Font_("Strong"), Font_("Icon")); yes.DialogResult = DialogResult.OK; buttons.Controls.Add(yes); dialog.AcceptButton = yes;
            if (cancel.Length > 0) { ModernButton no = Maker.Button(cancel, "", false, Font_("Body"), Font_("Icon")); no.DialogResult = DialogResult.Cancel; buttons.Controls.Add(no); dialog.CancelButton = no; }
            Maker.Stack(dialog, new Control[] { buttons, body }); dialog.BackColor = (Color)colors["Surface"]; dialog.ClientSize = new Size(wide, low + S(28) + buttons.Height); Painter.Paint(dialog, colors, dark, null, ""); if (danger) { yes.AccentColor = (Color)colors["Danger"]; yes.OnAccentColor = Color.White; }
            dialog.Shown += delegate { WindowAppearance.SetDarkTitleBar(dialog.Handle, dark); }; Flourish.Rise(dialog); return dialog.ShowDialog(this) == DialogResult.OK;
        }
    }

    // ---- Tema y tamaño

    private void Paint_()
    {
        colors = Palette(dark); SuspendLayout(); BackColor = (Color)colors["Background"]; Painter.Paint(this, colors, dark, Hues(), perfPart);
        theme.Glyph = ((char)(dark ? 0xE706 : 0xE708)).ToString(); theme.Text = dark ? "Tema claro" : "Tema oscuro"; ResumeLayout(); if (IsHandleCreated) WindowAppearance.SetDarkTitleBar(Handle, dark); Invalidate(true); ShowChat();
    }
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); WindowAppearance.SetDarkTitleBar(Handle, dark); }

    private void RoomForSubtitle(PageHeader of)
    {
        if (of.Subtitle.Parent == null || of.Subtitle.Width < 50) return;
        int need = TextRenderer.MeasureText(of.Subtitle.Text, of.Subtitle.Font, new Size(of.Subtitle.Width, 0), TextFormatFlags.WordBreak | TextFormatFlags.NoPrefix).Height; if (of.Subtitle.PreferredWidth > of.Subtitle.Width) need = Math.Max(need, 2 * of.Subtitle.Font.Height);
        int tall = Math.Max(S(24), Math.Min(2 * of.Subtitle.Font.Height + 2, need + 2)); if (of.Subtitle.Height != tall) { of.Subtitle.Height = tall; of.Panel.Height = S(68) + tall; }
    }
    private void RoomForActions(PageHeader of)
    {
        int room = of.Row.Width - TextRenderer.MeasureText(of.Title.Text, of.Title.Font).Width - S(12); bool big = of.Row.Width >= S(600); Maker.Compact(of.Actions, big ? room - S(52) : room, true);
        if (big && of.Actions.GetPreferredSize(Size.Empty).Width > room - S(52)) { big = false; Maker.Compact(of.Actions, room, true); }
        of.Tile.Visible = big; of.Title.Left = big ? S(50) : S(-2);
    }

    // En una ventana angosta el menú queda en una tira de íconos, y los títulos se muestran si entran.
    private void Update_()
    {
        int room = ClientSize.Width; if (room < 50) return; int side = room < S(760) ? S(18) : S(32);
        if (host.Padding.Left != side) { host.Padding = new Padding(side, S(22), side, 0); status.Padding = new Padding(side, S(8), side, S(10)); updateBox.Padding = new Padding(side, S(18), side, 0); }
        if (homeShape != null) homeShape(false); TuneShape(); GameShape(); PerfShape();
        bool thin = room < S(930);
        if (thin != rail)
        {
            rail = thin; SuspendLayout(); sidebar.Padding = rail ? Pad(8, 18, 8, 14) : Pad(10, 18, 10, 14); brandName.Visible = brandVersion.Visible = auto.Visible = !rail; brand.Height = rail ? S(82) : S(64); mark.Left = rail ? S(9) : S(12); finder.Location = rail ? new Point(S(8), S(44)) : new Point(S(213) - finder.Width, S(6));
            foreach (PageInfo page in all) { page.Nav.Rail = rail; tips.SetToolTip(page.Nav, rail ? page.Nav.Text : ""); } theme.Rail = rail; sidebar.Width = rail ? S(64) : S(236); ResumeLayout();
        }
        int bare = sidebar.Height - sidebar.Padding.Vertical - brand.Height - S(10); bool tight = bare - S(108) < S(29) * all.Length; bottom.Height = rail ? S(46) : tight ? S(80) : S(108); auto.Height = tight ? S(36) : S(56);
        int tall = Math.Max(S(20), Math.Min(S(29), (bare - bottom.Height) / all.Length)); if (tall != each) { each = tall; foreach (PageInfo page in all) page.Nav.Height = tall; }
        bool show = !rail && sidebar.Height >= S(74) + sidebar.Padding.Vertical + S(108) + S(29) * all.Length + S(30) * titles.Count; if (titled != show) { titled = show; foreach (Control one in titles) one.Height = show ? S(30) : 0; }
    }

    // Icon.ToBitmap de .NET Framework no entiende las imágenes PNG dentro del .ico: se leen a mano.
    private static Image Picture(Icon icon, int size)
    {
        using (var stream = new MemoryStream())
        {
            icon.Save(stream); byte[] bytes = stream.ToArray(); int best = -1, least = int.MaxValue;
            for (int i = 0; i < BitConverter.ToUInt16(bytes, 4); i++) { int wide = bytes[6 + 16 * i] == 0 ? 256 : bytes[6 + 16 * i]; if (wide >= size && wide < least) { best = i; least = wide; } }
            if (best >= 0) { int length = BitConverter.ToInt32(bytes, 6 + 16 * best + 8), from = BitConverter.ToInt32(bytes, 6 + 16 * best + 12); if (bytes[from] == 0x89 && bytes[from + 1] == 0x50) return Image.FromStream(new MemoryStream(bytes, from, length)); }
        }
        using (var one = new Icon(icon, size, size)) return one.ToBitmap();
    }

    private static void Photo(Form window, string file) { using (var made = new Bitmap(window.Width, window.Height)) { window.DrawToBitmap(made, new Rectangle(Point.Empty, window.Size)); made.Save(file, System.Drawing.Imaging.ImageFormat.Png); } }

    // Abre la ventana. Con shot, guarda una imagen, anota lo que ocupa y se cierra: así se compara con la de siempre.
    public static int Run(string folder, string version, bool dark, Icon icon, string shot)
    {
        Application.EnableVisualStyles();
        using (var window = new MainWindow(folder, version, dark, icon))
        {
            if (shot.Length > 0)
            {
                int seconds = 0; var clock = new System.Windows.Forms.Timer { Interval = 1000 }; var text = new StringBuilder();
                clock.Tick += delegate
                {
                    seconds++; using (var me = System.Diagnostics.Process.GetCurrentProcess())
                        if (seconds == 3 || seconds == 12 || seconds == 16 || seconds == 23) text.AppendLine(seconds + " s: privada " + me.PrivateMemorySize64 / 1048576 + " MB, activa " + me.WorkingSet64 / 1048576 + " MB, administrada " + GC.GetTotalMemory(false) / 1048576 + " MB, procesador " + me.TotalProcessorTime.TotalSeconds.ToString("0.00") + " s");
                    if (seconds == 4) Photo(window, shot);
                    // Los otros tamaños: la letra y el menú tienen que acomodarse.
                    if (seconds == 5) window.Size = new Size(700, 600); if (seconds == 8) window.Open("Historial"); if (seconds == 7) { Photo(window, shot.Replace(".png", "-chica.png")); window.Size = new Size(1700, 1000); } if (seconds == 9) { Photo(window, shot.Replace(".png", "-grande.png")); window.Open("Cuarentena"); } if (seconds == 10) { Photo(window, shot.Replace(".png", "-cuarentena.png")); window.Open("Limpieza"); } if (seconds == 11) { Photo(window, shot.Replace(".png", "-limpieza.png")); window.Open("Sugerencias"); } if (seconds == 12) { Photo(window, shot.Replace(".png", "-sugerencias.png")); window.Open("Aplicaciones"); } if (seconds == 14) { Photo(window, shot.Replace(".png", "-aplicaciones.png")); window.Open("Arranque"); } if (seconds == 16) { Photo(window, shot.Replace(".png", "-arranque.png")); window.Open("Disco"); window.ScanDisk(Path.GetDirectoryName(Path.GetDirectoryName(shot))); } if (seconds == 22) { Photo(window, shot.Replace(".png", "-disco.png")); window.DiskView("Mapa"); } if (seconds == 23) { Photo(window, shot.Replace(".png", "-mapa.png")); window.Open("Optimizar"); } if (seconds == 32) { Photo(window, shot.Replace(".png", "-optimizar.png")); window.TweakView("Todo"); } if (seconds == 33) Photo(window, shot.Replace(".png", "-ajustes.png"));
                    if (seconds < 34 || window.working) return;
                    foreach (var part in AppDomain.CurrentDomain.GetAssemblies()) text.AppendLine("  " + part.GetName().Name); File.WriteAllText(shot + ".txt", text.ToString()); clock.Stop(); window.Close();
                };
                window.Shown += delegate { using (var me = System.Diagnostics.Process.GetCurrentProcess()) text.AppendLine("a la vista en " + (DateTime.Now - me.StartTime).TotalMilliseconds.ToString("0") + " ms"); clock.Start(); };
            }
            Application.Run(window);
        }
        return 0;
    }
}
