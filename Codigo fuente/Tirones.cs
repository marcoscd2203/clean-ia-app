using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;
using System.Linq;

// Un tirón: una imagen que tardó mucho más que las de alrededor. Se busca en la hora de cada imagen, no en el promedio.
public sealed class StutterFinder
{
    private const long ms = 10000; private long seen; public int Count, Worst;
    public void Clear() { seen = 0; Count = 0; Worst = 0; }
    // times: la hora de cada imagen. Windows las entrega de a tandas: lo del último segundo y medio queda para la próxima.
    public void Feed(long[] times, long now)
    {
        Array.Sort(times); var near = new Queue<long>(); long limit = now - 1500 * ms;
        for (int i = 1; i < times.Length; i++)
        {
            if (times[i] > limit) break; long gap = times[i] - times[i - 1];
            if (times[i] > seen)
            {
                // Más de tres segundos es una pausa o una pantalla de carga.
                if (near.Count >= 30 && gap < 3000 * ms) { long[] some = near.ToArray(); Array.Sort(some); long usual = some[some.Length / 2]; if (gap > 2.5 * usual && gap > usual + 20 * ms) { Count++; Worst = Math.Max(Worst, (int)(gap / ms)); } } seen = times[i];
            }
            near.Enqueue(gap); if (near.Count > 60) near.Dequeue();
        }
    }
}

// Cinco segundos de partida: cuántos tirones hubo y cómo estaba la PC.
public sealed class StutterMoment { public int Count, Worst; public double Video, Degrees, Memory, Cpu, Others = -1, Disk = -1; public string Program = ""; }
public sealed class StutterCause { public string Id = "", Name = ""; public int Share; }
public sealed class StutterNote
{
    public string Game = "", Path = ""; public DateTime Date; public int Minutes, Count, Worst; public List<StutterCause> Causes = new List<StutterCause>(); public double PerHour { get { return Minutes > 0 ? 60.0 * Count / Minutes : 0; } }
    private static readonly string[] ids = { "video", "memoria", "disco", "fondo", "procesador", "calor" };
    private static bool Has(string id, StutterMoment one)
    {
        switch (id) { case "video": return one.Video >= 93; case "memoria": return one.Memory >= 90; case "disco": return one.Disk >= 5 << 20; case "fondo": return one.Others >= 6; case "procesador": return one.Cpu >= 92; default: return one.Degrees >= 84; }
    }
    // Una causa vale si acompaña a los tirones y no está igual cuando el juego va parejo: si la placa estuvo llena toda la partida, eso solo no los explica.
    public static StutterNote Of(string game, string path, int minutes, DateTime date, List<StutterMoment> all)
    {
        var made = new StutterNote { Game = game, Path = path, Minutes = minutes, Date = date, Count = all.Sum(one => one.Count), Worst = all.Count == 0 ? 0 : all.Max(one => one.Worst) }; List<StutterMoment> bad = all.FindAll(one => one.Count > 0), calm = all.FindAll(one => one.Count == 0); if (bad.Count < 3) return made;
        foreach (string id in ids)
        {
            List<StutterMoment> with = bad.FindAll(one => Has(id, one)); double share = with.Count / (double)bad.Count, rest = calm.Count == 0 ? 0 : calm.Count(one => Has(id, one)) / (double)calm.Count; if (with.Count < 3 || share < 0.3 || share < 1.5 * rest) continue;
            string who = id != "fondo" && id != "disco" ? "" : with.Where(one => one.Program.Length > 0).GroupBy(one => one.Program).OrderByDescending(one => one.Count()).Select(one => one.Key).FirstOrDefault() ?? ""; made.Causes.Add(new StutterCause { Id = id, Name = who, Share = (int)Math.Round(100 * share) });
        }
        made.Causes = made.Causes.OrderByDescending(one => one.Share).Take(2).ToList(); return made;
    }
    public string Level { get { return Count == 0 ? "Sin tirones" : PerHour < 20 ? "Pocos" : PerHour < 90 ? "Se notan" : "Muchos"; } }
    public string Why()
    {
        if (Count == 0) return "Las imágenes salieron parejas."; if (Causes.Count == 0) return "Ninguna causa de la PC los acompaña. Suele ser el propio juego: carga zonas o prepara efectos mientras jugás."; StutterCause one = Causes[0];
        switch (one.Id)
        {
            case "video": return "La memoria de la placa estaba llena. Bajá la calidad de las texturas."; case "memoria": return "Quedaba poca memoria. Cerrá el navegador y lo que no uses antes de jugar."; case "disco": return one.Name.Length > 0 ? one.Name + " estaba usando el disco. Cerralo antes de jugar." : "Otro programa estaba usando el disco."; case "fondo": return one.Name.Length > 0 ? one.Name + " estaba usando el procesador. Cerralo antes de jugar." : "Otros programas estaban usando el procesador."; case "procesador": return "El procesador estaba al tope. Bajá la distancia de dibujado, las sombras o poné un tope de FPS."; default: return "La placa de video estaba caliente y se frena sola. Limpiá los ventiladores y dejale aire.";
        }
    }
}

public static class StutterBook
{
    private static string File_(string folder) { return Path.Combine(folder, "tirones.json"); }
    public static void Add(string folder, StutterNote one)
    {
        Data.Update(File_(folder), old => { List<Hashtable> kept = Read_.Tables(((old as Hashtable) ?? new Hashtable())["Partidas"]); kept.Add(new Hashtable { { "Juego", one.Game }, { "Ruta", one.Path }, { "Fecha", one.Date.ToString("o") }, { "Minutos", one.Minutes }, { "Cantidad", one.Count }, { "Peor", one.Worst }, { "Causas", one.Causes.ConvertAll(x => (object)new Hashtable { { "Id", x.Id }, { "Nombre", x.Name }, { "Parte", x.Share } }).ToArray() } }); return new Hashtable { { "Partidas", Read_.Last(kept, 60).ToArray<object>() } }; });
    }
    public static List<StutterNote> Read(string folder) { return Read_.Tables(Data.Read(File_(folder))["Partidas"]).ConvertAll(one => new StutterNote { Game = Read_.Text(one["Juego"]), Path = Read_.Text(one["Ruta"]), Date = Read_.When(one["Fecha"]), Minutes = Read_.Int(one["Minutos"]), Count = Read_.Int(one["Cantidad"]), Worst = Read_.Int(one["Peor"]), Causes = Read_.Tables(one["Causas"]).ConvertAll(x => new StutterCause { Id = Read_.Text(x["Id"]), Name = Read_.Text(x["Nombre"]), Share = Read_.Int(x["Parte"]) }) }).OrderByDescending(one => one.Date).ToList(); }
}
