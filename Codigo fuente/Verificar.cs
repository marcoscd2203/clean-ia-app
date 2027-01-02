using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Text;

// ¿Las copias sirven? Lee cada archivo entero, compara su suma y repone una muestra en una carpeta aparte. No cambia la copia ni los originales.
public sealed class CopyCase { public string Kind = "", Name = "", Path = "", Source = "", Home = ""; public DateTime? Date; public long Bytes; public int Expect; }
public sealed class CopyVerdict
{
    public CopyCase Of; public int Files, Proved, Fresh, Bad, Missing, Unread, Sampled; public string First = ""; public bool SampleOk = true;
    public bool Ok { get { return Files > 0 && Bad + Missing + Unread == 0 && SampleOk; } }
}
public static class CopyCheck
{
    public const string Suffix = ".nitrosweep-sumas"; private sealed class Sum { public string Hash; public long Size, Ticks; }

    // ---- Qué copias hay, en los discos conectados

    public static List<CopyCase> Find(string folder)
    {
        List<CopyDrive> discs = CopyDrive.All(); var made = new List<CopyCase>(); SavePlan plan = SavePlan.Read(folder); CopyDrive at = CopyDrive.Find(plan.Serial, plan.Unit, discs);
        if (at != null) foreach (SavePlace one in plan.Places) foreach (SaveVersion x in SaveBook.Versions(SaveBook.FolderOf(one.Name, at.Unit))) made.Add(new CopyCase { Kind = "Partidas", Name = one.Name, Path = x.Path, Source = one.Path, Home = Path.GetDirectoryName(x.Path), Date = x.Date });
        var mine = new FolderCopy(folder); at = CopyDrive.Find(mine.Serial, mine.Unit, discs); if (at != null) foreach (string one in mine.Folders) { string path = FolderCopy.Target(one, at.Unit); if (Directory.Exists(path)) made.Add(new CopyCase { Kind = "Carpeta", Name = Path.GetFileName(one.TrimEnd('\\')), Path = path, Source = one, Date = mine.Last }); }
        foreach (CopyDrive one in discs) try { foreach (DriverCopy x in DriverVault.All(one.Unit)) made.Add(new CopyCase { Kind = "Controladores", Name = x.Count.ToString(), Path = x.Path, Home = Path.GetDirectoryName(x.Path), Date = x.Date, Expect = x.Count }); } catch (Exception) { }
        foreach (CopyCase one in made) one.Bytes = FileTools.Measure(one.Path, 0).Bytes; return made;
    }

    // ---- La revisión

    private static string Hash(string file) { using (SHA256 by = SHA256.Create()) using (var read = new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete, 1 << 20, FileOptions.SequentialScan)) return BitConverter.ToString(by.ComputeHash(read)).Replace("-", ""); }
    private static void Walk(string place, string inside, List<string> files, List<string> blocked)
    {
        try { foreach (string one in Directory.GetFiles(place)) if (!one.EndsWith(Suffix, StringComparison.OrdinalIgnoreCase)) files.Add(inside + Path.GetFileName(one)); foreach (string one in Directory.GetDirectories(place)) if (!CopyState.IsLink(one)) Walk(one, inside + Path.GetFileName(one) + "\\", files, blocked); } catch (Exception) { blocked.Add(inside.Length > 0 ? inside : place); }
    }
    private static Dictionary<string, Sum> Load(string file)
    {
        var made = new Dictionary<string, Sum>(StringComparer.OrdinalIgnoreCase); try { if (File.Exists(file)) foreach (string line in File.ReadAllLines(file, Encoding.UTF8)) { string[] part = line.Split(new[] { '|' }, 4); long size, ticks; if (part.Length == 4 && part[0].Length == 64 && long.TryParse(part[1], NumberStyles.None, CultureInfo.InvariantCulture, out size) && long.TryParse(part[2], NumberStyles.None, CultureInfo.InvariantCulture, out ticks)) made[part[3]] = new Sum { Hash = part[0], Size = size, Ticks = ticks }; } } catch (Exception) { } return made;
    }
    // Un archivo que cambió de contenido sin cambiar de tamaño ni de fecha está dañado. Si sigue igual que el original, también se compara con él.
    public static CopyVerdict Check(CopyCase one, Action<string> says)
    {
        var made = new CopyVerdict { Of = one }; string root = one.Path.TrimEnd('\\') + "\\", book = one.Path.TrimEnd('\\') + Suffix; Dictionary<string, Sum> before = Load(book), after = new Dictionary<string, Sum>(StringComparer.OrdinalIgnoreCase); var files = new List<string>(); var blocked = new List<string>(); Walk(one.Path, "", files, blocked); made.Files = files.Count; made.Unread = blocked.Count; if (blocked.Count > 0) made.First = blocked[0];
        var good = new List<string>(); DateTime told = DateTime.MinValue; Action<string> note = name => { if (made.First.Length == 0) made.First = name; };
        for (int i = 0; i < files.Count; i++)
        {
            string name = files[i]; if (says != null && (DateTime.Now - told).TotalMilliseconds > 500) { told = DateTime.Now; says("Verificando la copia: " + (i + 1) + " de " + files.Count); }
            try
            {
                var info = new FileInfo(root + name); var sum = new Sum { Size = info.Length, Ticks = info.LastWriteTimeUtc.Ticks }; sum.Hash = Hash(info.FullName); Sum old; bool known = before.TryGetValue(name, out old) && old.Size == sum.Size && old.Ticks == sum.Ticks;
                if (known && old.Hash != sum.Hash) { made.Bad++; note(name); after[name] = old; continue; } bool proved = known;
                if (!known && one.Source.Length > 0)
                {
                    // El original puede estar solo en la nube: leerlo lo bajaría.
                    string same = null; try { var from = new FileInfo(Path.Combine(one.Source, name)); if (from.Exists && !CopyState.InCloud(from.Attributes) && from.Length == sum.Size && Math.Abs((from.LastWriteTimeUtc - info.LastWriteTimeUtc).TotalSeconds) <= 2) same = Hash(from.FullName); } catch (Exception) { }
                    if (same != null) { if (same != sum.Hash) { made.Bad++; note(name); continue; } proved = true; }
                }
                if (proved) made.Proved++; else made.Fresh++; after[name] = sum; good.Add(name);
            }
            catch (Exception) { made.Unread++; note(name); Sum old; if (before.TryGetValue(name, out old)) after[name] = old; }
        }
        foreach (KeyValuePair<string, Sum> old in before) if (!after.ContainsKey(old.Key) && !File.Exists(root + old.Key)) { made.Missing++; note(old.Key); after[old.Key] = old.Value; }
        if (one.Expect > 0) { int count = files.Where(x => x.EndsWith(".inf", StringComparison.OrdinalIgnoreCase) && x.IndexOf('\\') > 0).Select(x => x.Substring(0, x.IndexOf('\\'))).Distinct(StringComparer.OrdinalIgnoreCase).Count(), want = Signed(root, one.Expect); if (count < want) { made.Missing += want - count; note("nitrosweep-controladores.txt"); } }
        Sample(made, root, good, after); try { File.WriteAllLines(book, after.Select(x => x.Value.Hash + "|" + x.Value.Size.ToString(CultureInfo.InvariantCulture) + "|" + x.Value.Ticks.ToString(CultureInfo.InvariantCulture) + "|" + x.Key).ToArray(), new UTF8Encoding(false)); } catch (Exception) { }
        // Las sumas de copias que ya no están.
        if (one.Home.Length > 0) try { foreach (string file in Directory.GetFiles(one.Home, "*" + Suffix)) if (!Directory.Exists(file.Substring(0, file.Length - Suffix.Length))) File.Delete(file); } catch (Exception) { } return made;
    }
    // Cuántos controladores se guardaron, según la marca que dejó la copia.
    private static int Signed(string root, int other) { try { int count; string text = File.ReadAllText(root + "nitrosweep-controladores.txt"); if (int.TryParse(text.Substring(text.LastIndexOf(' ') + 1).Trim(), out count)) return count; } catch (Exception) { } return other; }
    // Hasta 20 archivos repartidos y 200 MB: se reponen en una carpeta temporal, se comparan y se sacan.
    private static void Sample(CopyVerdict made, string root, List<string> good, Dictionary<string, Sum> sums)
    {
        if (good.Count == 0) return; string place = Path.Combine(Path.GetTempPath(), "nitrosweep-muestra-" + Guid.NewGuid().ToString("N")); long room = 200L << 20; int step = Math.Max(1, good.Count / 20);
        try { Directory.CreateDirectory(place); for (int i = 0; i < good.Count && made.Sampled < 20; i += step) { Sum sum = sums[good[i]]; if (sum.Size > room) continue; room -= sum.Size; string to = Path.Combine(place, made.Sampled.ToString()); File.Copy(root + good[i], to); if (Hash(to) != sum.Hash) { made.SampleOk = false; if (made.First.Length == 0) made.First = good[i]; } made.Sampled++; } } catch (Exception) { made.SampleOk = false; } finally { try { FileTools.DeleteTree(place); } catch (Exception) { } }
    }
    public static string Say(CopyVerdict one)
    {
        if (one.Files == 0 && one.Unread == 0) return "La copia está vacía."; var said = new List<string>(); if (one.Bad > 0) said.Add(one.Bad == 1 ? "1 archivo dañado" : one.Bad + " archivos dañados"); if (one.Missing > 0) said.Add(one.Missing == 1 ? "falta 1 archivo" : "faltan " + one.Missing + " archivos"); if (one.Unread > 0) said.Add(one.Unread == 1 ? "1 archivo no se pudo leer" : one.Unread + " archivos no se pudieron leer"); if (!one.SampleOk) said.Add("la muestra no se pudo reponer bien");
        if (said.Count > 0) return string.Join(", ", said.Select(Idioma.T).ToArray()) + (one.First.Length > 0 ? ": " + one.First : ""); return one.Fresh == 0 ? "Comparé " + one.Proved + " archivos y están iguales." : "Pude leer todo. " + one.Fresh + " archivos no tenían con qué compararse: guardé su suma para la próxima.";
    }
}
