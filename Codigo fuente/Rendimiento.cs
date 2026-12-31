using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Text.RegularExpressions;

// Lo que decide la página Rendimiento sin la ventana: la velocidad que le toca a cada ventilador, cómo anda la refrigeración y los programas con límite. Las mismas reglas que Motor.ps1 y Utiles.ps1.

public static class FanPlan
{
    // Las velocidades se guardan como texto: 'auto', 'juego' o 'p60'. VentUno, las de uno por uno: 'cpu-0=p60;video-1=auto'. Vacías: nunca se eligió nada.
    public static Dictionary<string, string> Choices(string text)
    {
        var all = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase); foreach (string pair in (text ?? "").Split(';')) { Match m = Regex.Match(pair, @"^([a-z]+-\d+)=(auto|juego|p\d{1,3})$", RegexOptions.IgnoreCase); if (m.Success) all[m.Groups[1].Value] = m.Groups[2].Value; } return all;
    }
    private static string Text(Hashtable settings, string name) { return settings[name] as string ?? ""; }
    private static bool Yes(Hashtable settings, string name) { object value = settings[name]; return value is bool && (bool)value; }

    // Qué velocidad le toca a un ventilador: -1, automática; null, no tocarlo.
    public static int? Wish(FanKnob knob, Hashtable settings, bool playing)
    {
        // La velocidad del perfil del juego manda mientras se juega. Al salir, el que nunca tuvo una elegida vuelve a la automática.
        string pick = ""; if (playing && Text(settings, "VentJuego").Length > 0 && knob.Connected) pick = Text(settings, "VentJuego"); else if (Text(settings, "VentUno").Length > 0) { if (!Choices(Text(settings, "VentUno")).TryGetValue(knob.Key, out pick)) pick = ""; } else if (knob.Connected) pick = Text(settings, "VentTodos");
        if (pick.Length == 0) return Yes(settings, "VentPrestado") && knob.Connected ? -1 : (int?)null; if (pick == "juego") pick = playing ? "p80" : "auto"; Match m = Regex.Match(pick, @"^p(\d{1,3})$", RegexOptions.IgnoreCase); if (!m.Success) return -1;
        // Con refrigeración líquida, en el conector del procesador está la bomba: nunca va lenta.
        int floor = Yes(settings, "RefriLiquida") && knob.Kind == "cpu" ? 70 : knob.Floor; return Math.Min(100, Math.Max(int.Parse(m.Groups[1].Value), floor));
    }
    // Las órdenes para que el servicio quede como se eligió. Ninguna si ya está así.
    public static int[] Orders(FanKnob[] knobs, Hashtable settings, bool playing)
    {
        var made = new List<int>(); foreach (FanKnob knob in knobs) { int? wish = Wish(knob, settings, playing); if (!wish.HasValue || wish.Value == knob.Wanted) continue; made.Add(129 + knob.Index); made.Add(wish.Value < 0 ? 251 : 150 + wish.Value); } return made.ToArray();
    }
    // «Solo al jugar» o el perfil de algún juego: hay que mirar cuándo empieza y termina una partida.
    public static bool NeedsGame(Hashtable settings)
    {
        if (Yes(settings, "VentPrestado")) return true; var all = settings["PerfilesJuego"] as Hashtable; if (all != null) foreach (object one in all.Values) if (one is Hashtable && Text((Hashtable)one, "Vent").Length > 0) return true;
        return (Text(settings, "VentUno").Length > 0 ? Text(settings, "VentUno") : Text(settings, "VentTodos")).IndexOf("juego", StringComparison.OrdinalIgnoreCase) >= 0;
    }

    // Cómo anda la refrigeración del procesador, en palabras: el título y la explicación. others: los de la placa madre que giran.
    public static string[] Say(string state, double heat, double load, double rpm, bool liquid, bool reader, PcFan[] others)
    {
        others = others ?? new PcFan[0]; string now = "El procesador está a " + heat.ToString("0") + " °C con " + load.ToString("0") + " % de uso. ", title = state == "Bien" ? "Funciona bien" : state == "Revisar" ? "Conviene revisarla" : state == "Problema" ? "Parece que hay un problema" : state == "Midiendo" ? "Midiendo…" : "No hay datos para saberlo", text;
        if (state == "Problema" && rpm == 0) text = liquid ? "La bomba giraba y se detuvo. Guardá lo que estés haciendo, apagá la PC y revisá que siga enchufada: sin la bomba, el procesador se calienta en segundos." : "El ventilador del procesador giraba y se detuvo. Guardá lo que estés haciendo, apagá la PC y revisá que esté enchufado y que nada lo trabe.";
        else if (state == "Problema") text = now + (liquid ? "Es demasiado. Puede fallar la bomba, aunque marque que gira, o los ventiladores del radiador. Conviene apagar la PC y revisarlos." : "Es demasiado. El disipador puede estar flojo, tapado de polvo o con la pasta térmica seca. Conviene apagar la PC y revisarlo.");
        else if (state == "Revisar") text = now + (liquid ? "Es bastante calor. Fijate que giren los ventiladores del radiador y que no tenga polvo." : "Es bastante calor. Fijate que el ventilador gire y que el disipador no tenga polvo.");
        else if (state == "Bien")
        {
            if (rpm > 0) text = (liquid ? "La bomba gira a " : "Su ventilador gira a ") + rpm.ToString("0") + " rpm."; else if (liquid) text = "No veo la bomba: puede estar enchufada en un conector que no informa la velocidad.";
            // La placa no dice cuál es el del procesador: se cuentan los que ve, con su nombre, sin afirmar cuál es.
            else if (others.Length == 1) text = others[0].Name + " gira a " + others[0].Rpm.ToString("0") + " rpm: es el único que informa tu placa madre.";
            else if (others.Length > 1) text = "Veo " + others.Length + " ventiladores girando, a " + string.Join(", ", others.Select(one => one.Rpm.ToString("0"))) + " rpm. Tu placa madre no dice cuál es el del procesador.";
            else text = !reader ? "Todavía no puedo ver las vueltas de sus ventiladores: tocá «Ver los de la placa madre». La temperatura es buena." : "No puedo ver las vueltas del ventilador: tu placa madre no las informa. La temperatura es buena.";
            text = now + text;
        }
        else if (state == "Midiendo") text = "En unos segundos te digo cómo está."; else text = !reader ? "Falta leer la placa madre. Tocá «Ver los de la placa madre»: se instala una sola vez." : "Esta PC no informa la temperatura del procesador."; return new[] { title, text };
    }
}

// ---------------------------------------------------------------- Programas con límite: trabajan siempre con prioridad baja

public sealed class LimitChoice { public string Process = "", Name = "", Path = ""; public long Bytes; public double Seconds; public bool Limited; }

public static class ProgramLimits
{
    // Lo que está abierto y se puede frenar, primero lo que ya tiene límite y después lo que más procesador usó.
    public static List<LimitChoice> Choices(Hashtable settings)
    {
        List<Hashtable> saved = Read_.Tables(settings["Limitados"]); var found = new Dictionary<string, LimitChoice>(StringComparer.OrdinalIgnoreCase); var order = new List<LimitChoice>(); int me = Process.GetCurrentProcess().Id;
        foreach (Process one in Process.GetProcesses())
            using (one) try
            {
                string path = GameBooster.PathOf(one.Id) ?? ""; if (one.Id == me || Programs.OfWindows(path) || !Programs.CanQuiet(one.ProcessName, path, @"?:\")) continue; LimitChoice made;
                if (!found.TryGetValue(path, out made)) { found[path] = made = new LimitChoice { Process = one.ProcessName, Name = Programs.Title(path, one.ProcessName), Path = path, Limited = saved.Exists(x => Programs.Same(Read_.Text(x["Ruta"]), path)) }; order.Add(made); } made.Bytes += one.PrivateMemorySize64; made.Seconds += GameBooster.Spent(one.Id);
            } catch (Exception) { }
        foreach (Hashtable one in saved) { string path = Read_.Text(one["Ruta"]); if (path.Length == 0 || found.ContainsKey(path)) continue; var made = new LimitChoice { Process = Read_.Text(one["Proceso"]), Name = Read_.Text(one["Nombre"]), Path = path, Limited = true }; found[path] = made; order.Add(made); }
        return order.OrderByDescending(one => one.Limited).ThenByDescending(one => one.Seconds).Take(40).ToList();
    }

    // held recuerda lo que ya se frenó: sirve para no hacerlo dos veces y para devolverlo si se saca el límite. skip: el juego abierto.
    public static void Sync(List<Hashtable> programs, Dictionary<string, uint> held, int skip)
    {
        var alive = new HashSet<string>(); int me = Process.GetCurrentProcess().Id;
        foreach (Hashtable program in programs)
        {
            string path = Read_.Text(program["Ruta"]), name = Read_.Text(program["Proceso"]); if (path.Length == 0 || name.Length == 0) continue;
            foreach (Process one in Process.GetProcessesByName(name))
                using (one) try
                {
                    if (one.Id == skip || one.Id == me || !Programs.Same(GameBooster.PathOf(one.Id), path)) continue; string key = one.Id + "|" + GameBooster.BornAt(one.Id); alive.Add(key);
                    // Si otro modo lo soltó (terminó el juego o el modo trabajo) o el programa se subió solo, se vuelve a bajar.
                    if (held.ContainsKey(key) && (one.PriorityClass == ProcessPriorityClass.Normal || one.PriorityClass == ProcessPriorityClass.AboveNormal)) { GameBooster.Restore(one.Id, 0); held.Remove(key); }
                    if (!held.ContainsKey(key)) { uint before = GameBooster.Quiet(one.Id); if (before != 0) held[key] = before; }
                } catch (Exception) { }
        }
        foreach (string key in held.Keys.ToArray()) { if (alive.Contains(key)) continue; string[] part = key.Split('|'); int id = int.Parse(part[0]); if (GameBooster.BornAt(id).ToString() == part[1]) GameBooster.Restore(id, held[key]); held.Remove(key); }
    }
}
