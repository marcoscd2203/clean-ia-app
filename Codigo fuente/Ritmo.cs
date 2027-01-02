using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Text.RegularExpressions;
using Microsoft.Win32;

// Qué está haciendo la PC, para no molestarla. Sale de la lista de programas que la app ya mide: no agrega mediciones ni procesos.
// Kind: juego, llamada, grabar, render, ia, o vacío.
public sealed class Doing
{
    public string Kind = "", Program = "", Title = "";
    public bool Any { get { return Kind.Length > 0; } }
    public string Say()
    {
        switch (Kind) { case "juego": return "Estás jugando"; case "llamada": return "Estás en una llamada"; case "grabar": return "Estás grabando o transmitiendo"; case "render": return "Hay un render en marcha"; case "ia": return "La IA está generando"; default: return ""; }
    }
}

public static class Activity
{
    private const string AI = @"^(python|pythonw|ollama|ollama_llama_server|llama-server|lm ?studio|lms|koboldcpp|ComfyUI|StabilityMatrix.*|InvokeAI.*)$", Record = "^(obs64|obs32|obs|Streamlabs.*|XSplit.*|bdcam|bandicam|Action|CamtasiaStudio|CamRecorder)$",
        Render = "^(blender|AfterFX|aerender|Adobe Premiere Pro|Adobe Media Encoder|Resolve|HandBrake.*|ffmpeg|vegas.*|3dsmax|maya|c4d|Cinema 4D|KeyShot.*|UnrealEditor.*|ShaderCompileWorker|x26[45].*)$",
        Talk = "^(zoom|ms-teams|teams|discord|skype|slack|whatsapp.*|telegram|webex.*|ciscocollabhost|googlemeet)$";
    private static bool Like(string text, string what) { return Regex.IsMatch(text ?? "", what, RegexOptions.IgnoreCase | RegexOptions.CultureInvariant); }

    // Con un programa abierto no alcanza: tiene que estar trabajando. cores: hilos del procesador. mic: los programas que usan el micrófono ahora.
    public static Doing Judge(IEnumerable<LiveProgram> all, int cores, bool playing, ICollection<string> mic)
    {
        if (playing) return new Doing { Kind = "juego" }; double core = 100.0 / Math.Max(1, cores); List<LiveProgram> list = all.OrderByDescending(one => one.Cpu).ToList(); Func<string, string, double, Doing> find = (kind, what, least) => { LiveProgram one = list.Find(x => x.Cpu >= least && Like(x.Name, what)); return one == null ? null : new Doing { Kind = kind, Program = one.Name, Title = one.Title }; };
        foreach (string one in mic) if (Like(one, Talk)) return new Doing { Kind = "llamada", Program = one, Title = one };
        // Grabar carga menos que un núcleo; un render, varios. Al generar con la placa, el programa de IA ocupa casi un núcleo entero.
        return find("grabar", Record, Math.Max(1.5, core * 0.25)) ?? find("render", Render, Math.Max(20, core * 2)) ?? find("ia", AI, core * 0.5) ?? new Doing();
    }

    // Quién usa el micrófono en este momento, según Windows. Solo nombres, y no se guardan.
    public static List<string> Mic(string place = null)
    {
        var made = new List<string>();
        try
        {
            using (RegistryKey root = Registry.CurrentUser.OpenSubKey((place ?? Consent.Place) + "\\microphone"))
            {
                if (root == null) return made;
                foreach (string id in root.GetSubKeyNames()) using (RegistryKey key = root.OpenSubKey(id))
                {
                    if (key == null) continue; if (id != "NonPackaged") { if (Using(key)) made.Add(Like(id, "teams") ? "ms-teams" : Like(id, "whatsapp") ? "whatsapp" : Like(id, "skype") ? "skype" : id); continue; }
                    foreach (string child in key.GetSubKeyNames()) using (RegistryKey one = key.OpenSubKey(child)) if (one != null && Using(one)) { string file = child.Substring(child.LastIndexOf('#') + 1); made.Add(Regex.Replace(file, @"\.exe$", "", RegexOptions.IgnoreCase)); }
                }
            }
        }
        catch (Exception) { } return made;
    }
    private static bool Using(RegistryKey key) { return Convert.ToInt64(key.GetValue("LastUsedTimeStart", 0L)) > 0 && Convert.ToInt64(key.GetValue("LastUsedTimeStop", 1L)) == 0; }

    private static readonly object gate = new object(); private static Doing now = new Doing(); private static string next = ""; private static int times; private static bool looked; private static DateTime since = DateTime.MinValue;
    public static Doing Now { get { lock (gate) return now; } }
    public static bool Looked { get { lock (gate) return looked; } }

    // Un pico suelto no cuenta: para empezar hacen falta dos miradas iguales, y para terminar, tres. La primera de todas vale sola.
    public static Doing Feed(Doing seen, DateTime at)
    {
        lock (gate)
        {
            if (!looked) { looked = true; if (seen.Any) since = at; return now = seen; }
            if (seen.Kind == now.Kind) { times = 0; next = ""; if (seen.Any) now = seen; return now; }
            if (seen.Kind != next) { next = seen.Kind; times = 0; } if (++times < (seen.Any ? 2 : 3)) return now;
            if (!now.Any) since = at; now = seen; times = 0; next = ""; return now;
        }
    }
    // Conviene esperar. Con doce horas seguidas ya no: la PC también necesita cuidarse.
    // Con la IA generando no se espera (decisión del usuario): la limpieza sola no cierra nada y saltea lo que está abierto.
    public static bool Hold(DateTime at) { lock (gate) return now.Any && now.Kind != "ia" && (at - since).TotalHours < 12; }
    public static void Forget() { lock (gate) { now = new Doing(); next = ""; times = 0; looked = false; since = DateTime.MinValue; } }

    // Mide si la última lectura es vieja. Tarda un segundo: va aparte de la ventana.
    public static Doing Look(bool playing) { LiveProgram[] all = ProcessBoard.Age > 90 ? ProcessBoard.Refresh() : ProcessBoard.Last; return Feed(Judge(all, Environment.ProcessorCount, playing, Mic()), DateTime.Now); }
}

// Lo pesado que la app hace sola va de a uno: dos recorridas del disco a la vez tardan más que una después de la otra.
public static class Turns
{
    private static readonly object gate = new object(); private static readonly HashSet<string> heavy = new HashSet<string> { "basura", "crecimiento", "actualizado", "quitados", "guardados", "cambios" };
    public static bool IsHeavy(string name) { return heavy.Contains(name); }
    public static T Run<T>(string name, Func<T> work) { if (!IsHeavy(name)) return work(); lock (gate) return work(); }
}

// La app se mide a sí misma. Si escondida gasta de más, mira la PC con menos frecuencia; cuando se calma, vuelve a la de siempre.
public sealed class SelfWatch
{
    public const double Most = 1, Calm = 0.3; private readonly Queue<double> last = new Queue<double>(); private double spent = -1, at;
    public int Factor = 1; public double Average { get { return last.Count == 0 ? 0 : last.Average(); } }
    // spent y at, en segundos. resting: escondida y sin ningún trabajo en marcha; lo que gasta trabajando no cuenta.
    public int Add(double used, double time, int cores, bool resting)
    {
        double share = spent < 0 || time <= at ? -1 : 100 * (used - spent) / (time - at) / Math.Max(1, cores); spent = used; at = time; if (!resting) { last.Clear(); return Factor; } if (share < 0) return Factor;
        last.Enqueue(share); if (last.Count < 5) return Factor; double average = last.Average(); last.Clear(); if (average > Most) Factor = Math.Min(4, Factor * 2); else if (average < Calm) Factor = Math.Max(1, Factor / 2); return Factor;
    }
    private static readonly Stopwatch clock = Stopwatch.StartNew();
    public int Add(bool resting) { using (Process me = Process.GetCurrentProcess()) return Add(me.TotalProcessorTime.TotalSeconds, clock.Elapsed.TotalSeconds, Environment.ProcessorCount, resting); }
}
