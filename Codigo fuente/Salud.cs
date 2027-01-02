using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;
using System.Linq;

// El panel de salud de Inicio: junta por tema lo que ya encontraron Diagnóstico y Disco. No mide nada.
public sealed class HealthArea { public string Name = "", State = "", Text = "", Detail = "", Id = "", Page = ""; }
public static class HealthBoard
{
    public static readonly string[] Names = { "Velocidad", "Temperatura", "Discos", "Estabilidad", "Seguridad", "Copias" };
    private static readonly string[][] from = {
        new[] { "lenta", "arranque", "fuga", "conflictos", "frenos", "efecto" }, new[] { "calor" }, new string[0], new[] { "cuelgues", "dispositivos", "video", "windows", "internet" }, new[] { "antivirus", "extensiones" }, new[] { "copias" } };
    private static readonly string[] order = { "Mal", "Mirar", "Bien", "Info" };
    // disks: el último estado guardado de cada disco, por nombre.
    public static List<HealthArea> Of(List<Finding> rows, Hashtable disks, long free, long total, long low)
    {
        var made = new List<HealthArea>();
        for (int i = 0; i < Names.Length; i++)
        {
            var area = new HealthArea { Name = Names[i], Page = "Diagnóstico" }; made.Add(area);
            if (Names[i] == "Discos")
            {
                area.Page = "Disco"; string bad = "", name = ""; bool seen = false; if (disks != null) foreach (DictionaryEntry one in disks) { string state = one.Value as string ?? ""; if (state.Length == 0) continue; seen = true; if (state == "Mal" || state == "Atención" && bad.Length == 0) { bad = state; name = (string)one.Key; } }
                if (bad.Length > 0) { area.State = bad == "Mal" ? "Mal" : "Mirar"; area.Id = "salud"; area.Detail = name + ": Windows dice que puede fallar. Copiá lo importante a otro disco."; }
                else if (total > 0 && (free < low || free < 0.1 * total)) { area.State = "Mirar"; area.Page = "Limpieza"; area.Detail = "Quedan " + Data.Size(free) + " libres en el disco del sistema."; }
                else { area.State = "Bien"; area.Detail = seen ? "Los discos están sanos y queda lugar." : "Queda lugar. La salud de los discos se mira en Disco."; }
            }
            else
            {
                List<Finding> mine = rows.FindAll(one => Array.IndexOf(from[i], one.Id) >= 0 && Array.IndexOf(order, one.State) >= 0).OrderBy(one => Array.IndexOf(order, one.State)).ThenBy(one => Array.IndexOf(from[i], one.Id)).ToList();
                if (mine.Count > 0) { Finding first = mine[0]; area.State = first.State; area.Id = first.Id; area.Detail = first.Result; }
            }
            area.Text = area.State == "Mal" ? "Atención" : area.State == "Mirar" ? "Para mirar" : area.State == "Bien" ? "Bien" : "Sin datos"; if (area.Detail.Length == 0) area.Detail = "Todavía no hay datos de esto.";
        }
        return made;
    }
    public static Hashtable Disks_(string folder) { return Data.Read(Path.Combine(folder, "salud.json"))["Estados"] as Hashtable; }
}
