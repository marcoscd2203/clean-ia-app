using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

// Microcortes de audio: cuánto tiempo seguido le saca cada controlador al procesador. Se mide unos segundos, a pedido y con permiso, con el registro del propio Windows.
public sealed class DriverTime { public string File = "", Name = ""; public double Most, Total; public int Count, Long; }
public sealed class LatencyReport
{
    public double Seconds; public long Lost; public List<DriverTime> Drivers = new List<DriverTime>();
    public double Most { get { return Drivers.Count == 0 ? 0 : Drivers.Max(one => one.Most); } }
    // Por encima de un milisegundo empiezan a aparecer chasquidos con los tiempos cortos de audio; Microsoft pide no pasar de 0,1 ms.
    public string State { get { return Drivers.Count == 0 ? "Sin datos" : Most >= 2000 ? "Mal" : Most >= 1000 ? "Mirar" : "Bien"; } }
    public string Write() { var made = new StringBuilder("ok\n" + Seconds.ToString("0.0", CultureInfo.InvariantCulture) + "|" + Lost); foreach (DriverTime one in Drivers) made.Append("\n" + one.File + "|" + one.Most.ToString("0.0", CultureInfo.InvariantCulture) + "|" + one.Total.ToString("0.0", CultureInfo.InvariantCulture) + "|" + one.Count + "|" + one.Long); return made.ToString(); }
    public static LatencyReport Parse(string text)
    {
        if (text == null || !text.StartsWith("ok\n", StringComparison.Ordinal)) return null; string[] lines = text.Substring(3).Split('\n'), head = lines[0].Split('|'); Func<string, double> number = one => double.Parse(one, CultureInfo.InvariantCulture); var made = new LatencyReport { Seconds = number(head[0]), Lost = (long)number(head[1]) };
        foreach (string line in lines.Skip(1)) { string[] part = line.Split('|'); if (part.Length == 5) made.Drivers.Add(new DriverTime { File = part[0], Most = number(part[1]), Total = number(part[2]), Count = (int)number(part[3]), Long = (int)number(part[4]) }); } return made;
    }
    // El nombre que le puso el fabricante: «nvlddmkm.sys» no dice nada.
    public void Names() { foreach (DriverTime one in Drivers) try { string file = Path.Combine(Environment.SystemDirectory, "drivers\\" + one.File); if (!File.Exists(file)) file = Path.Combine(Environment.SystemDirectory, one.File); if (File.Exists(file)) one.Name = (FileVersionInfo.GetVersionInfo(file).FileDescription ?? "").Trim(); } catch (Exception) { } }
}

public sealed class LatencyTrace
{
    private const string Session = "NitroSweepLatencia"; private static readonly Guid Perf = new Guid("ce1dbfb4-137e-4da6-87b0-3f59aa102cbc");
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] private delegate void RecordCallback(IntPtr record);
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, EntryPoint = "StartTraceW")] private static extern int StartTrace(out ulong handle, string name, IntPtr properties);
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, EntryPoint = "ControlTraceW")] private static extern int ControlTrace(ulong handle, string name, IntPtr properties, int code);
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true, EntryPoint = "OpenTraceW")] private static extern ulong OpenTrace(IntPtr logfile);
    [DllImport("advapi32.dll")] private static extern int ProcessTrace([In] ulong[] handles, int count, IntPtr start, IntPtr end);
    [DllImport("advapi32.dll")] private static extern int CloseTrace(ulong handle);
    [DllImport("psapi.dll", SetLastError = true)] private static extern bool EnumDeviceDrivers([Out] IntPtr[] bases, int size, out int needed);
    [DllImport("psapi.dll", CharSet = CharSet.Unicode)] private static extern int GetDeviceDriverBaseNameW(IntPtr at, StringBuilder name, int size);

    // De quién es una dirección: el controlador que empieza justo antes.
    private ulong[] starts = new ulong[0]; private string[] names = new string[0]; private readonly Dictionary<string, DriverTime> sums = new Dictionary<string, DriverTime>(StringComparer.OrdinalIgnoreCase); private readonly double tick = 1000000.0 / Stopwatch.Frequency;
    public void Map(ulong[] bases, string[] files) { starts = bases; names = files; Array.Sort(starts, names); }
    private void Load()
    {
        int needed; var all = new IntPtr[4096]; if (!EnumDeviceDrivers(all, all.Length * IntPtr.Size, out needed)) return; int count = Math.Min(all.Length, needed / IntPtr.Size); var at = new List<ulong>(); var who = new List<string>();
        for (int i = 0; i < count; i++) { if (all[i] == IntPtr.Zero) continue; var name = new StringBuilder(260); if (GetDeviceDriverBaseNameW(all[i], name, 260) > 0) { at.Add((ulong)all[i].ToInt64()); who.Add(name.ToString()); } } Map(at.ToArray(), who.ToArray());
    }
    public string Owner(ulong address) { int at = Array.BinarySearch(starts, address); if (at < 0) at = ~at - 1; return at < 0 ? "" : names[at]; }
    public void Add(ulong routine, long from, long to)
    {
        double spent = (to - from) * tick; if (spent < 0 || spent > 10000000) return; string file = Owner(routine); if (file.Length == 0) return; DriverTime one; if (!sums.TryGetValue(file, out one)) sums[file] = one = new DriverTime { File = file }; one.Count++; one.Total += spent; if (spent > one.Most) one.Most = spent; if (spent >= 1000) one.Long++;
    }
    public LatencyReport Report(double seconds, long lost) { return new LatencyReport { Seconds = seconds, Lost = lost, Drivers = sums.Values.OrderByDescending(one => one.Most).Take(12).ToList() }; }

    private static IntPtr Properties()
    {
        // EVENT_TRACE_PROPERTIES en 64 bits. 0x2000000: una sesión del sistema propia, sin tocar la que pueda usar otro programa. 0x60: interrupciones y su trabajo pendiente.
        const int size = 120 + 512; IntPtr p = Marshal.AllocHGlobal(size); for (int i = 0; i < size; i += 4) Marshal.WriteInt32(p, i, 0);
        Marshal.WriteInt32(p, 0, size); Marshal.WriteInt32(p, 40, 1); Marshal.WriteInt32(p, 44, 0x20000); Marshal.WriteInt32(p, 48, 256); Marshal.WriteInt32(p, 52, 32); Marshal.WriteInt32(p, 56, 128); Marshal.WriteInt32(p, 64, 0x100 | 0x2000000); Marshal.WriteInt32(p, 68, 1); Marshal.WriteInt32(p, 72, 0x60); Marshal.WriteInt32(p, 116, 120); return p;
    }
    private static long End() { IntPtr p = Properties(); try { ControlTrace(0, Session, p, 1); return Marshal.ReadInt32(p, 88); } finally { Marshal.FreeHGlobal(p); } }
    private void OnRecord(IntPtr record)
    {
        // EVENT_RECORD: la hora en 16, quién avisa en 24, la clase en 45, el largo en 86 y los datos en 96. Acá la hora es la del reloj fino, igual que la de adentro.
        int kind = Marshal.ReadByte(record, 45); if (kind < 66 || kind > 69 || Marshal.ReadInt16(record, 86) < 16) return; if ((Guid)Marshal.PtrToStructure(new IntPtr(record.ToInt64() + 24), typeof(Guid)) != Perf) return;
        IntPtr data = Marshal.ReadIntPtr(record, 96); Add((ulong)Marshal.ReadInt64(data, 8), Marshal.ReadInt64(data, 0), Marshal.ReadInt64(record, 16));
    }
    // Con permiso de administrador.
    public static string Run(int seconds)
    {
        if (IntPtr.Size != 8) throw new InvalidOperationException("Hace falta Windows de 64 bits."); var by = new LatencyTrace(); by.Load(); End(); ulong session; IntPtr p = Properties(); try { int code = StartTrace(out session, Session, p); if (code != 0) throw new System.ComponentModel.Win32Exception(code); } finally { Marshal.FreeHGlobal(p); }
        IntPtr block = Marshal.AllocHGlobal(512), name = Marshal.StringToHGlobalUni(Session); RecordCallback callback = by.OnRecord; ulong reader = ulong.MaxValue; long lost = 0; var clock = Stopwatch.StartNew();
        try
        {
            for (int i = 0; i < 512; i += 8) Marshal.WriteInt64(block, i, 0); Marshal.WriteIntPtr(block, 8, name); Marshal.WriteInt32(block, 28, 0x10001100); Marshal.WriteIntPtr(block, 424, Marshal.GetFunctionPointerForDelegate(callback)); reader = OpenTrace(block); if (reader == ulong.MaxValue) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
            var thread = new Thread(delegate() { ProcessTrace(new[] { reader }, 1, IntPtr.Zero, IntPtr.Zero); }) { IsBackground = true }; thread.Start(); Thread.Sleep(Math.Max(3, Math.Min(60, seconds)) * 1000); double took = clock.Elapsed.TotalSeconds; lost = End(); thread.Join(5000); return by.Report(took, lost).Write();
        }
        finally { End(); if (reader != ulong.MaxValue) CloseTrace(reader); GC.KeepAlive(callback); Marshal.FreeHGlobal(block); Marshal.FreeHGlobal(name); }
    }
}
