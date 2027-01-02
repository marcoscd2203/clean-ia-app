using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.Diagnostics.Eventing.Reader;
using System.Globalization;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;

// ¿Por qué no se suspende la PC? Se mira a pedido: no queda nada trabajando.
public sealed class SleepRow { public string Kind = "", Name = "", Text = ""; }
public sealed class SleepFacts
{
    // Minutos sin usar para suspenderse; cero, nunca; -1, no se sabe. Blocked: algo lo impide ahora. Asked: ya se preguntó quién, con permiso.
    public int Minutes = -1; public bool Can = true, Blocked, Asked; public List<SleepRow> Blocks = new List<SleepRow>(), Timers = new List<SleepRow>(); public List<string> Devices = new List<string>(); public DateTime? Woke; public string WokeBy = "";
    // Estado, resultado y explicación para Diagnóstico. Solo informa: hay quien la deja despierta a propósito, así que no avisa ni resta puntos.
    public string[] Say()
    {
        if (!Can) return new[] { "Info", "Esta PC no ofrece la suspensión", "El BIOS o el controlador de video no la permiten. Con el controlador al día suele volver." };
        if (Minutes == 0) return new[] { "Info", "Windows no la suspende solo", "En el plan de energía la suspensión está en «Nunca». Si la dejás trabajando, está bien así." };
        if (Blocks.Count > 0) return new[] { "Info", Blocks[0].Name + " no la deja suspenderse", "Mientras siga así, la PC no se duerme sola. Cerralo o terminá lo que está haciendo: si es una descarga, un video o una copia, es normal." };
        if (Blocked) return new[] { "Info", "Algo no la deja suspenderse ahora", "Un programa o un aparato le pide a Windows seguir despierta. Para saber cuál, Windows pide permiso de administrador." };
        return new[] { "Bien", "Nada lo impide ahora", (Minutes > 0 ? "Se suspende sola a los " + Minutes + " min sin usarla. " : "") + "Si igual se despierta sola, mirá qué aparatos y tareas pueden prenderla." };
    }
}

public static class SleepBook
{
    [DllImport("powrprof.dll")] private static extern uint PowerGetActiveScheme(IntPtr root, out IntPtr scheme);
    [DllImport("powrprof.dll")] private static extern uint PowerReadACValueIndex(IntPtr root, ref Guid scheme, ref Guid group, ref Guid setting, out uint value);
    [DllImport("powrprof.dll")] private static extern uint PowerReadDCValueIndex(IntPtr root, ref Guid scheme, ref Guid group, ref Guid setting, out uint value);
    [DllImport("powrprof.dll")] [return: MarshalAs(UnmanagedType.U1)] private static extern bool IsPwrSuspendAllowed();
    [DllImport("powrprof.dll")] private static extern uint CallNtPowerInformation(int level, IntPtr input, int inputSize, out uint output, int outputSize);
    [DllImport("kernel32.dll")] private static extern IntPtr LocalFree(IntPtr block);
    [DllImport("kernel32.dll")] private static extern uint GetOEMCP();

    private static readonly string Source = "Microsoft-Windows-Power-Troubleshooter";
    public static int Idle(bool battery)
    {
        IntPtr at; if (PowerGetActiveScheme(IntPtr.Zero, out at) != 0) return -1;
        try { var plan = (Guid)Marshal.PtrToStructure(at, typeof(Guid)); var group = new Guid("238c9fa8-0aad-41ed-83f4-97be242c8f20"); var setting = new Guid("29f6c1db-86da-48c5-9fdb-f2b67b1f44da"); uint seconds; if ((battery ? PowerReadDCValueIndex(IntPtr.Zero, ref plan, ref group, ref setting, out seconds) : PowerReadACValueIndex(IntPtr.Zero, ref plan, ref group, ref setting, out seconds)) != 0) return -1; return seconds == 0 ? 0 : Math.Max(1, (int)(seconds / 60)); } finally { LocalFree(at); }
    }

    private static string Output(string arguments)
    {
        var start = new ProcessStartInfo("powercfg.exe", arguments) { UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true, StandardOutputEncoding = Encoding.GetEncoding((int)GetOEMCP()) };
        using (Process one = Process.Start(start)) { string text = one.StandardOutput.ReadToEnd(); one.WaitForExit(10000); return text; }
    }

    // Lo que se ve sin permisos.
    public static SleepFacts Read(bool battery)
    {
        var made = new SleepFacts(); try { made.Can = IsPwrSuspendAllowed(); } catch (Exception) { } try { made.Minutes = Idle(battery); } catch (Exception) { } try { uint state; if (CallNtPowerInformation(16, IntPtr.Zero, 0, out state, 4) == 0) made.Blocked = (state & 0x41) != 0; } catch (Exception) { }
        try { made.Devices = Lines(Output("/devicequery wake_armed")); } catch (Exception) { }
        try
        {
            using (var reader = new EventLogReader(new EventLogQuery("System", PathType.LogName, "*[System[Provider[@Name='" + Source + "']]]") { ReverseDirection = true })) using (EventRecord one = reader.ReadEvent())
                if (one != null) { made.Woke = one.TimeCreated; made.WokeBy = Waker(one.ToXml()); }
        }
        catch (Exception) { }
        return made;
    }
    public static List<string> Lines(string text) { return Regex.Split(text ?? "", "\r?\n").Select(one => one.Trim()).Where(one => one.Length > 0 && !Regex.IsMatch(one, "^(NONE|NINGUNO|NINGUNA)\\.?$", RegexOptions.IgnoreCase)).Distinct().ToList(); }
    public static string Waker(string xml)
    {
        Match text = Regex.Match(xml ?? "", "Name='WakeSourceText'>([^<]*)<|Name=\"WakeSourceText\">([^<]*)<"), owner = Regex.Match(xml ?? "", "Name=['\"]WakeTimerOwner['\"]>([^<]+)<"); string found = owner.Success ? owner.Groups[1].Value : text.Groups[1].Value + text.Groups[2].Value; return System.Net.WebUtility.HtmlDecode(found).Trim();
    }

    // Con permiso: quién la mantiene despierta y qué tareas la van a despertar. Solo lee.
    public static string Ask() { return "ok\n" + Output("/requests") + "\n----\n" + Output("/waketimers"); }
    public static void Add(SleepFacts to, string text)
    {
        if (text == null || !text.StartsWith("ok\n", StringComparison.Ordinal)) return; to.Asked = true; string[] part = text.Substring(3).Split(new[] { "\n----\n" }, 2, StringSplitOptions.None); to.Blocks = Requests(part[0]); to.Timers = part.Length > 1 ? Timers(part[1]) : new List<SleepRow>();
    }
    // Los títulos dependen del idioma de Windows, pero el orden no: pantalla, sistema y ausente son los tres primeros. Cada pedido empieza con su clase entre corchetes y el motivo va abajo.
    public static List<SleepRow> Requests(string text)
    {
        var made = new List<SleepRow>(); int part = 0; SleepRow last = null;
        foreach (string raw in Regex.Split(text ?? "", "\r?\n"))
        {
            string line = raw.Trim(); if (line.Length == 0) { last = null; continue; } if (Regex.IsMatch(line, @"^[^\[\]\\]{3,40}:$")) { part++; last = null; continue; }
            Match one = Regex.Match(line, @"^\[[^\]]+\]\s*(.+)$"); if (one.Success) { last = null; if (part == 1 || part > 4) continue; string name = Name(one.Groups[1].Value); last = made.Find(x => x.Name == name); if (last == null) made.Add(last = new SleepRow { Kind = part == 4 ? "Trabajo" : "Sistema", Name = name }); continue; }
            if (last != null && last.Text.Length == 0) last.Text = line;
        }
        return made;
    }
    private static string Name(string text)
    {
        text = text.Trim(); Match file = Regex.Match(text, @"\\([^\\]+)\.(exe|dll|sys)\b", RegexOptions.IgnoreCase); if (file.Success) return file.Groups[1].Value; Match device = Regex.Match(text, @"^(.*?)\s*\((?:[A-Z_]+\\).*\)$"); return device.Success && device.Groups[1].Value.Length > 0 ? device.Groups[1].Value : text;
    }
    // Un renglón con quién lo pidió, entre corchetes, y abajo el motivo, que nombra la tarea.
    public static List<SleepRow> Timers(string text)
    {
        var made = new List<SleepRow>(); SleepRow last = null;
        foreach (string line in Lines(text)) { Match who = Regex.Match(line, @"\[[^\]]+\]\s*(\\?\S.*?)(?:\s+\S+\s+\S+\s+\d.*)?$"); if (who.Success) { made.Add(last = new SleepRow { Kind = "Tarea", Name = Name(who.Groups[1].Value) }); continue; } if (last == null) continue; Match task = Regex.Match(line, "'([^']+)'"); if (task.Success) last.Name = task.Groups[1].Value; if (last.Text.Length == 0) last.Text = line; }
        return made;
    }
}
