using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;

// Lo que hice sola: qué limpié, cerré, copié o cambié sin que lo pidieras, y cuándo toca la próxima limpieza. Sale del registro, no de suposiciones.

public sealed class Deed { public string What = "", Detail = ""; public int Times; public long Bytes; public DateTime Last; }

public static class Deeds
{
    private sealed class Kind { public string What; public Predicate<HistoryData.Entry> Is; }
    private static bool Has(string text, string part) { return (text ?? "").IndexOf(part, StringComparison.OrdinalIgnoreCase) >= 0; }
    private static readonly Kind[] kinds = {
        new Kind { What = "Limpié lo que sobraba", Is = one => Has(one.Action, "(Automática)") || Has(one.Action, "(Programada)") },
        new Kind { What = "Cerré programas que no usabas", Is = one => one.Action == "Programa cerrado" },
        new Kind { What = "Volví a apagar lo que se reactivó solo", Is = one => one.Action == "Proceso quitado" && Has(one.Detail, "se había vuelto a activar") },
        new Kind { What = "Abrí de a uno los programas del arranque", Is = one => one.Action == "Arranque escalonado" },
        new Kind { What = "Pasé a abrir después los que más frenaban el arranque", Is = one => one.Action == "Arranque escalonado solo" },
        new Kind { What = "Copié tus partidas", Is = one => one.Action == "Copia de partidas" },
        new Kind { What = "Me actualicé", Is = one => one.Action == "Actualización" && one.Detail == "instalada" } };

    public static List<Deed> Read(string folder, int days, DateTime now)
    {
        DateTime from = now.AddDays(-days); var found = new List<Deed>(); List<HistoryData.Entry> log = HistoryData.Log(Data.Shared(Path.Combine(folder, "registro-limpieza.log")), 20000).FindAll(one => one.When >= from && one.When <= now);
        foreach (Kind kind in kinds)
        {
            var made = new Deed { What = kind.What }; var names = new List<string>(); foreach (HistoryData.Entry one in log) if (kind.Is(one)) { made.Times++; made.Bytes += one.Bytes; if (one.When > made.Last) made.Last = one.When; if (!names.Contains(one.Source)) names.Add(one.Source); }
            if (made.Times == 0) continue; made.Detail = Short(names); found.Add(made);
        }
        // Los ajustes que hizo «Optimizar solo» en su última pasada.
        Hashtable memory = new Memory_(folder).Read(); DateTime when = Read_.When(memory["Fecha"]); List<string> tuned = Memory_.Texts(memory, "Ultimos"); if (when >= from && when <= now && tuned.Count > 0) found.Add(new Deed { What = "Ajusté Windows con «Optimizar solo»", Detail = Short(tuned), Times = tuned.Count, Last = when });
        found.Sort((a, b) => b.Last.CompareTo(a.Last)); return found;
    }
    private static string Short(List<string> names) { return string.Join(", ", names.GetRange(0, Math.Min(4, names.Count)).ToArray()) + (names.Count > 4 ? " y " + (names.Count - 4) + " más" : ""); }

    // Cuándo toca limpiar. next: lo que dice AutoClean.Next, con las mismas reglas que usa para decidir.
    public static string Next(bool pilot, bool cleans, DateTime next, DateTime now)
    {
        if (!pilot || !cleans) return "La limpieza automática está apagada."; if (next <= now) return "Próxima limpieza: cuando dejes la PC libre un rato.";
        return next.Date == now.Date ? "Próxima limpieza: hoy, desde las " + next.ToString("HH:mm") + "." : "Próxima limpieza: desde el " + next.ToString(Idioma.T("d/M")) + ", cuando dejes la PC libre un rato. Antes, si falta lugar o se junta mucha basura.";
    }
}
