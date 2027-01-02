using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.IO.MemoryMappedFiles;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

// ¿El disco tiene partes que giran? Hay rígidos que no le dicen a Windows de qué tipo son; esto se lo pregunta al disco, sin pedir permiso.
public static class DiskKind
{
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] private static extern Microsoft.Win32.SafeHandles.SafeFileHandle CreateFileW(string name, uint access, uint share, IntPtr security, uint mode, uint flags, IntPtr template);
    [DllImport("kernel32.dll", SetLastError = true)] private static extern bool DeviceIoControl(Microsoft.Win32.SafeHandles.SafeFileHandle file, uint code, int[] input, int inputSize, [Out] byte[] output, int outputSize, out int got, IntPtr overlapped);

    // 1: gira. 0: no gira. -1: no contesta.
    public static int Spins(int number)
    {
        try
        {
            using (var disk = CreateFileW(@"\\.\PhysicalDrive" + number, 0, 3, IntPtr.Zero, 3, 0, IntPtr.Zero))
            {
                if (disk.IsInvalid) return -1;
                int seeks = Ask(disk, 7); if (seeks >= 0) return seeks;
                // Los rígidos viejos no contestan eso, pero sí que no aceptan TRIM. Todo SSD de los últimos quince años lo acepta.
                return Ask(disk, 8) == 0 ? 1 : -1;
            }
        }
        catch { return -1; }
    }

    private static int Ask(Microsoft.Win32.SafeHandles.SafeFileHandle disk, int property)
    {
        var output = new byte[12]; int got;
        if (!DeviceIoControl(disk, 0x2D1400, new int[] { property, 0, 0 }, 12, output, output.Length, out got, IntPtr.Zero) || got < 9) return -1;
        return output[8] != 0 ? 1 : 0;
    }
}

// Memoria que no para de crecer. Cada 5 minutos anota cuánta usa cada programa; un programa sano sube y baja,
// uno con pérdida nunca devuelve lo que tomó: su mínimo de cada hora es siempre más alto que el anterior.
public static class LeakWatch
{
    public sealed class Leak { public int Id; public string Name, Path; public long From, Now; public int Hours; public DateTime Seen; }
    private sealed class Track { public DateTime Born; public string Name; public List<long> Lows = new List<long>(); public long Low = long.MaxValue; public int Count; }

    public const int PerHour = 12;
    private static readonly Dictionary<int, Track> tracks = new Dictionary<int, Track>();
    private static readonly ConcurrentDictionary<int, Leak> found = new ConcurrentDictionary<int, Leak>();
    private static readonly object gate = new object();
    private static System.Threading.Timer timer;

    public static bool Running { get { return timer != null; } }
    public static void Start() { if (timer == null) timer = new System.Threading.Timer(delegate { try { Add(ProgramUse.All()); } catch { } }, null, 60000, 300000); }
    public static void Stop() { var old = timer; timer = null; if (old != null) old.Dispose(); Reset(); }
    public static void Reset() { lock (gate) { tracks.Clear(); found.Clear(); } }

    // Lo que lleva visto, una línea por programa: tarda horas en juntarse y se lo pasa a la copia que la releva.
    public static string[] Save()
    {
        lock (gate)
        {
            var list = new List<string>();
            foreach (var one in tracks)
                list.Add(string.Join("\t", new[] { one.Key.ToString(), one.Value.Born.Ticks.ToString(), one.Value.Low.ToString(), one.Value.Count.ToString(), string.Join(";", one.Value.Lows), one.Value.Name }));
            return list.ToArray();
        }
    }
    public static void Load(string[] lines)
    {
        lock (gate)
        {
            foreach (string line in lines ?? new string[0])
            {
                string[] part = (line ?? "").Split('\t'); int id, count; long born, low;
                if (part.Length != 6 || !int.TryParse(part[0], out id) || !long.TryParse(part[1], out born) || born < 0 || born > DateTime.MaxValue.Ticks || !long.TryParse(part[2], out low) || !int.TryParse(part[3], out count)) continue;
                var track = new Track { Born = new DateTime(born), Name = part[5], Low = low, Count = count }; long value;
                foreach (string text in part[4].Split(';')) if (long.TryParse(text, out value)) track.Lows.Add(value);
                tracks[id] = track;
            }
        }
    }

    public static Leak[] Current() { var list = new List<Leak>(found.Values); list.Sort((a, b) => b.Now.CompareTo(a.Now)); return list.ToArray(); }

    public static void Add(Dictionary<int, ProgramUse> now)
    {
        if (!Monitor.TryEnter(gate)) return;
        try
        {
            foreach (int id in new List<int>(tracks.Keys)) { ProgramUse use; if (!now.TryGetValue(id, out use) || use.Started != tracks[id].Born) { tracks.Remove(id); Leak gone; found.TryRemove(id, out gone); } }
            foreach (var use in now.Values)
            {
                Track track;
                if (!tracks.TryGetValue(use.Id, out track)) tracks[use.Id] = track = new Track { Born = use.Started, Name = use.Name };
                track.Low = Math.Min(track.Low, use.Memory);
                if (++track.Count < PerHour) continue;
                track.Lows.Add(track.Low); track.Low = long.MaxValue; track.Count = 0;
                if (track.Lows.Count > 24) track.Lows.RemoveAt(0);
                int hours = Grows(track.Lows);
                Leak old;
                if (hours == 0) { found.TryRemove(use.Id, out old); continue; }
                found[use.Id] = new Leak { Id = use.Id, Name = use.Name, Path = GameBooster.PathOf(use.Id), From = track.Lows[track.Lows.Count - 1 - hours], Now = use.Memory, Hours = hours, Seen = DateTime.Now };
            }
        }
        finally { Monitor.Exit(gate); }
    }

    // Horas seguidas en las que solo creció, o 0 si no alcanza para sospechar: al menos 4 horas, 500 MB y la mitad de lo que tenía.
    public static int Grows(List<long> lows)
    {
        int last = lows.Count - 1, first = last;
        while (first > 0 && lows[first] > lows[first - 1] + 20L * 1024 * 1024) first--;
        long gain = last < 0 ? 0 : lows[last] - lows[first];
        return last - first >= 4 && lows[last] >= 1L << 30 && gain >= 500L * 1024 * 1024 && gain >= lows[first] / 2 ? last - first : 0;
    }
}

// Cuánto tarda en contestar un servidor, contando solo el saludo: es lo mismo que un ping, y anda aunque el servidor no conteste pings.
public static class RegionProbe
{
    public static double Connect(string host, int port, int times)
    {
        double best = -1;
        try
        {
            IPAddress address = null;
            foreach (var one in Dns.GetHostAddresses(host)) if (one.AddressFamily == AddressFamily.InterNetwork) { address = one; break; }
            if (address == null) return -1;
            for (int i = 0; i < times; i++)
            {
                using (var socket = new Socket(AddressFamily.InterNetwork, SocketType.Stream, ProtocolType.Tcp))
                {
                    socket.NoDelay = true;
                    var clock = Stopwatch.StartNew();
                    var wait = socket.BeginConnect(address, port, null, null);
                    if (!wait.AsyncWaitHandle.WaitOne(1500)) continue;
                    socket.EndConnect(wait);
                    double spent = clock.Elapsed.TotalMilliseconds;
                    if (best < 0 || spent < best) best = spent;
                }
            }
        }
        catch (SocketException) { }
        catch (ObjectDisposedException) { }
        return best;
    }

    public static long Traffic()
    {
        long sum = 0;
        foreach (var card in NetworkInterface.GetAllNetworkInterfaces())
        {
            if (card.OperationalStatus != OperationalStatus.Up || card.NetworkInterfaceType == NetworkInterfaceType.Loopback || card.GetIPProperties().GatewayAddresses.Count == 0) continue;
            var count = card.GetIPv4Statistics(); sum += count.BytesReceived + count.BytesSent;
        }
        return sum;
    }

    [DllImport("iphlpapi.dll")] private static extern int GetExtendedTcpTable(IntPtr table, ref int size, bool order, int family, int kind, int reserved);

    // Programas con una conexión abierta hacia afuera de la casa.
    public static int[] Connected()
    {
        var ids = new HashSet<int>(); int size = 0;
        GetExtendedTcpTable(IntPtr.Zero, ref size, false, 2, 4, 0);
        size += 4096; IntPtr table = Marshal.AllocHGlobal(size);
        try
        {
            if (GetExtendedTcpTable(table, ref size, false, 2, 4, 0) != 0) return new int[0];
            int count = Marshal.ReadInt32(table);
            for (int i = 0; i < count; i++)
            {
                int row = 4 + i * 24;
                byte a = Marshal.ReadByte(table, row + 12), b = Marshal.ReadByte(table, row + 13);
                bool near = a == 127 || a == 10 || a == 0 || (a == 192 && b == 168) || (a == 172 && b >= 16 && b < 32);
                if (Marshal.ReadInt32(table, row) == 5 && !near) ids.Add(Marshal.ReadInt32(table, row + 20));
            }
        }
        finally { Marshal.FreeHGlobal(table); }
        var list = new int[ids.Count]; ids.CopyTo(list); return list;
    }
}

// Los FPS en vivo se pasan por una memoria compartida: la app dice qué juego mirar y la parte con permiso escribe cuántos hace.
public sealed class FrameLink : IDisposable
{
    private readonly MemoryMappedFile map; private readonly MemoryMappedViewAccessor view;
    public readonly string Name;
    public static FrameLink Create() { return new FrameLink("Local\\NitroSweepFps-" + Guid.NewGuid().ToString("N"), true); }
    public static FrameLink Open(string name) { return new FrameLink(name, false); }
    private FrameLink(string name, bool create) { Name = name; map = create ? MemoryMappedFile.CreateNew(name, 64) : MemoryMappedFile.OpenExisting(name); view = map.CreateViewAccessor(0, 64); }
    public int Target { get { return view.ReadInt32(0); } set { view.Write(0, value); } }
    public double Fps { get { return view.ReadInt32(4) / 10.0; } set { view.Write(4, (int)Math.Round(value * 10)); } }
    public bool Stop { get { return view.ReadInt32(8) != 0; } set { view.Write(8, value ? 1 : 0); } }
    public int Beat { get { return view.ReadInt32(12); } set { view.Write(12, value); } }
    public double Low { get { return view.ReadInt32(16) / 10.0; } set { view.Write(16, (int)Math.Round(value * 10)); } }
    // Tirones contados desde que se eligió el juego, y el peor en milésimas. Solo crecen: cada parte hace su cuenta.
    public int Stutters { get { return view.ReadInt32(20); } set { view.Write(20, value); } }
    public int Longest { get { return view.ReadInt32(24); } set { view.Write(24, value); } }
    // Si hace más de 5 segundos que no escribe, la otra parte se fue.
    public bool Alive { get { int beat = Beat; return beat != 0 && unchecked(Environment.TickCount - beat) < 5000; } }
    public void Dispose() { view.Dispose(); map.Dispose(); }
}

// Cuenta las imágenes que dibuja un programa mientras pasan. Usa el registro de sucesos de Windows: no se mete en el juego.
// Windows lo permite solo a un administrador, así que corre en una copia aparte de la app (--fps).
public sealed class LiveFrames : IDisposable
{
    private const string Session = "NitroSweepPanel";
    private static readonly Guid Dxgi = new Guid("ca11c036-0102-4a2d-a6ad-f03cfed5d3c9"), D3D9 = new Guid("783aca0a-790e-4d7f-8451-aa850511c6b9"), Kernel = new Guid("802ec45a-1e99-4b83-9920-87c98277ba9d");

    [StructLayout(LayoutKind.Sequential)] private struct Descriptor { public ushort Id; public byte Version, Channel, Level, Opcode; public ushort Task; public ulong Keyword; }
    [StructLayout(LayoutKind.Sequential)]
    private struct Header { public ushort Size, Type, Flags, Property; public int ThreadId, ProcessId; public long Time; public Guid Provider; public Descriptor Event; public ulong ProcessorTime; public Guid Activity; }
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] private delegate void RecordCallback(IntPtr record);
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, EntryPoint = "StartTraceW")] private static extern int StartTrace(out ulong handle, string name, IntPtr properties);
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, EntryPoint = "ControlTraceW")] private static extern int ControlTrace(ulong handle, string name, IntPtr properties, int code);
    [DllImport("advapi32.dll")] private static extern int EnableTraceEx2(ulong handle, ref Guid provider, int code, byte level, ulong any, ulong all, int timeout, IntPtr parameters);
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true, EntryPoint = "OpenTraceW")] private static extern ulong OpenTrace(IntPtr logfile);
    [DllImport("advapi32.dll")] private static extern int ProcessTrace([In] ulong[] handles, int count, IntPtr start, IntPtr end);
    [DllImport("advapi32.dll")] private static extern int CloseTrace(ulong handle);

    private readonly RecordCallback callback; private readonly IntPtr block, name; private ulong session, reader; private Thread thread;
    private readonly Queue<long>[] times = { new Queue<long>(), new Queue<long>(), new Queue<long>() };
    private readonly Queue<long> recent = new Queue<long>(); private int recentKind = -1;
    public volatile int Target; public long Events;

    private static IntPtr Properties()
    {
        // EVENT_TRACE_PROPERTIES en 64 bits: 120 bytes, y atrás el nombre de la sesión.
        const int size = 120 + 512; IntPtr p = Marshal.AllocHGlobal(size);
        for (int i = 0; i < size; i += 4) Marshal.WriteInt32(p, i, 0);
        Marshal.WriteInt32(p, 0, size); Marshal.WriteInt32(p, 40, 1); Marshal.WriteInt32(p, 44, 0x20000);
        Marshal.WriteInt32(p, 48, 64); Marshal.WriteInt32(p, 52, 8); Marshal.WriteInt32(p, 56, 32);
        Marshal.WriteInt32(p, 64, 0x100); Marshal.WriteInt32(p, 68, 1); Marshal.WriteInt32(p, 116, 120);
        return p;
    }

    private static void End() { IntPtr p = Properties(); try { ControlTrace(0, Session, p, 1); } finally { Marshal.FreeHGlobal(p); } }

    public LiveFrames()
    {
        End(); // Una que haya quedado de antes.
        IntPtr p = Properties();
        try { int code = StartTrace(out session, Session, p); if (code != 0) throw new System.ComponentModel.Win32Exception(code); }
        finally { Marshal.FreeHGlobal(p); }
        Guid a = Dxgi, b = D3D9, c = Kernel;
        EnableTraceEx2(session, ref a, 1, 5, 2, 0, 0, IntPtr.Zero); EnableTraceEx2(session, ref b, 1, 5, 2, 0, 0, IntPtr.Zero); EnableTraceEx2(session, ref c, 1, 5, 0x8000000, 0, 0, IntPtr.Zero);
        callback = OnRecord;
        block = Marshal.AllocHGlobal(512); name = Marshal.StringToHGlobalUni(Session);
        for (int i = 0; i < 512; i += 8) Marshal.WriteInt64(block, i, 0);
        Marshal.WriteIntPtr(block, 8, name); Marshal.WriteInt32(block, 28, 0x10000100); Marshal.WriteIntPtr(block, 424, Marshal.GetFunctionPointerForDelegate(callback));
        reader = OpenTrace(block);
        if (reader == ulong.MaxValue) { int code = Marshal.GetLastWin32Error(); End(); throw new System.ComponentModel.Win32Exception(code); }
        thread = new Thread(delegate() { ProcessTrace(new[] { reader }, 1, IntPtr.Zero, IntPtr.Zero); }); thread.IsBackground = true; thread.Start();
    }

    private void OnRecord(IntPtr record)
    {
        var header = (Header)Marshal.PtrToStructure(record, typeof(Header)); Events++;
        if (header.ProcessId != Target || Target == 0) return;
        int kind = header.Provider == Dxgi && (header.Event.Id == 42 || header.Event.Id == 55) ? 0 : header.Provider == D3D9 && header.Event.Id == 1 ? 1 : header.Provider == Kernel && header.Event.Id == 184 ? 2 : -1;
        if (kind >= 0) lock (times) { times[kind].Enqueue(header.Time); while (times[kind].Count > 4000) times[kind].Dequeue(); if (kind == recentKind) recent.Enqueue(header.Time); }
    }

    public double Fps() { lock (times) { long now = DateTime.UtcNow.ToFileTimeUtc(); for (int i = 0; i < times.Length; i++) { double fps = Rate(times[i], now); if (fps > 0) { if (recentKind != i) { recentKind = i; recent.Clear(); } return fps; } } return 0; } }
    public double Low() { lock (times) return Worst(recent, DateTime.UtcNow.ToFileTimeUtc()); }
    public readonly StutterFinder Finder = new StutterFinder();
    public void Look() { long[] all; lock (times) all = recent.ToArray(); long now = DateTime.UtcNow.ToFileTimeUtc(); Finder.Feed(Array.FindAll(all, one => now - one < 60000000), now); }
    public void Clear() { lock (times) { foreach (var queue in times) queue.Clear(); recent.Clear(); } Finder.Clear(); }

    // Imágenes por segundo del último segundo, hasta la última imagen que llegó: Windows entrega los sucesos de a tandas, así que se cuenta por su hora.
    // Con menos de diez imágenes se mira hasta tres segundos, para que un juego muy lento no salte de un número a otro.
    public static double Rate(Queue<long> queue, long now)
    {
        const long second = 10000000;
        while (queue.Count > 0 && now - queue.Peek() > 5 * second) queue.Dequeue();
        if (queue.Count < 3) return 0; long[] all = queue.ToArray(); Array.Sort(all); long last = all[all.Length - 1];
        // Dejó de dibujar: no se sigue mostrando el número de antes.
        if (now - last > 2 * second) return 0;
        foreach (long span in new[] { second, 3 * second })
        {
            int from = all.Length - 1; while (from > 0 && last - all[from - 1] <= span) from--; int gaps = all.Length - 1 - from; long wide = last - all[from];
            if (gaps >= 10 || span > second) return gaps < 2 || wide < second / 4 ? 0 : gaps * (double)second / wide;
        }
        return 0;
    }

    // Los FPS del 1 % de imágenes más lentas del último medio minuto: los tirones que el promedio esconde.
    public static double Worst(Queue<long> queue, long now)
    {
        while (queue.Count > 0 && now - queue.Peek() > 300000000) queue.Dequeue();
        if (queue.Count < 200) return 0;
        var sorted = queue.ToArray(); Array.Sort(sorted); var gaps = new long[sorted.Length - 1];
        for (int i = 0; i < gaps.Length; i++) gaps[i] = sorted[i + 1] - sorted[i];
        Array.Sort(gaps); int many = Math.Max(1, gaps.Length / 100); long sum = 0; for (int i = 1; i <= many; i++) sum += gaps[gaps.Length - i];
        return sum == 0 ? 0 : 10000000.0 * many / sum;
    }

    public void Dispose()
    {
        End(); if (reader != 0) { CloseTrace(reader); reader = 0; }
        if (thread != null) thread.Join(3000);
        Marshal.FreeHGlobal(block); Marshal.FreeHGlobal(name); GC.KeepAlive(callback);
    }

    // La copia con permiso: vive mientras viva la app que la pidió.
    public static int Serve(string link, int parent)
    {
        if (!System.Text.RegularExpressions.Regex.IsMatch(link ?? "", "^Local\\\\NitroSweepFps-[0-9a-f]{32}$")) return 2;
        using (var owner = Process.GetProcessById(parent))
        using (var shared = FrameLink.Open(link))
        using (var frames = new LiveFrames())
        {
            while (!shared.Stop && !owner.WaitForExit(500))
            {
                int target = shared.Target; if (target != frames.Target) { frames.Target = target; frames.Clear(); }
                shared.Fps = target == 0 ? 0 : frames.Fps(); shared.Low = target == 0 ? 0 : frames.Low(); if (target != 0) frames.Look(); shared.Longest = frames.Finder.Worst; shared.Stutters = frames.Finder.Count; shared.Beat = Environment.TickCount == 0 ? 1 : Environment.TickCount;
            }
        }
        return 0;
    }
}

// Cómo vienen la placa, la memoria y el procesador durante una partida. Se lee aparte: la primera lectura puede tardar.
public static class GameEyes
{
    private static Sensors sensors; private static int busy;
    public static volatile Dictionary<string, double> Last = new Dictionary<string, double>();
    public static void LookAsync()
    {
        if (Interlocked.Exchange(ref busy, 1) == 1) return;
        ThreadPool.QueueUserWorkItem(delegate { try { if (sensors == null) sensors = new Sensors(); Last = sensors.Read(null); } catch { } finally { busy = 0; } });
    }
    public static double Get(string name) { double value; return Last.TryGetValue(name, out value) ? value : 0; }
    // Al terminar la partida se suelta: no queda nada abierto.
    public static void Close() { if (Interlocked.Exchange(ref busy, 1) == 1) return; try { if (sensors != null) sensors.Dispose(); } catch { } finally { sensors = null; Last = new Dictionary<string, double>(); busy = 0; } }
}

// Lo que muestran las métricas. Todo se lee sin permisos y sin tocar el juego; lo que la PC no informa, no figura.
public sealed class Sensors : IDisposable
{
    [StructLayout(LayoutKind.Sequential)] private struct Load { public uint Gpu, Memory; }
    [StructLayout(LayoutKind.Sequential)] private struct Video { public ulong Total, Free, Used; }
    [StructLayout(LayoutKind.Sequential)] private struct Memory { public uint Length, Load; public ulong Total, Free, TotalPage, FreePage, TotalVirtual, FreeVirtual, Extended; }
    [DllImport("kernel32.dll")] private static extern bool GlobalMemoryStatusEx(ref Memory status);
    // La biblioteca que instala el controlador de NVIDIA. Se busca solo en la carpeta de Windows.
    [DllImport("nvml.dll"), DefaultDllImportSearchPaths(DllImportSearchPath.System32)] private static extern int nvmlInit_v2();
    [DllImport("nvml.dll"), DefaultDllImportSearchPaths(DllImportSearchPath.System32)] private static extern int nvmlShutdown();
    [DllImport("nvml.dll"), DefaultDllImportSearchPaths(DllImportSearchPath.System32)] private static extern int nvmlDeviceGetCount_v2(out uint count);
    [DllImport("nvml.dll"), DefaultDllImportSearchPaths(DllImportSearchPath.System32)] private static extern int nvmlDeviceGetHandleByIndex_v2(uint index, out IntPtr card);
    [DllImport("nvml.dll"), DefaultDllImportSearchPaths(DllImportSearchPath.System32)] private static extern int nvmlDeviceGetUtilizationRates(IntPtr card, out Load load);
    [DllImport("nvml.dll"), DefaultDllImportSearchPaths(DllImportSearchPath.System32)] private static extern int nvmlDeviceGetTemperature(IntPtr card, int sensor, out uint celsius);
    [DllImport("nvml.dll"), DefaultDllImportSearchPaths(DllImportSearchPath.System32)] private static extern int nvmlDeviceGetFanSpeed(IntPtr card, out uint percent);
    [DllImport("nvml.dll"), DefaultDllImportSearchPaths(DllImportSearchPath.System32)] private static extern int nvmlDeviceGetClockInfo(IntPtr card, int kind, out uint mhz);
    [DllImport("nvml.dll"), DefaultDllImportSearchPaths(DllImportSearchPath.System32)] private static extern int nvmlDeviceGetMemoryInfo(IntPtr card, out Video memory);
    [DllImport("nvml.dll"), DefaultDllImportSearchPaths(DllImportSearchPath.System32)] private static extern int nvmlDeviceGetPowerUsage(IntPtr card, out uint milliwatts);

    private readonly LoadMeter meter = new LoadMeter(); private readonly bool nvidia; private volatile PerformanceCounter speed; private double baseMhz; private volatile bool noSpeed; private bool started, noEngines, opening, closed; private readonly object closing = new object();
    private Dictionary<string, CounterSample> engines = new Dictionary<string, CounterSample>();

    [StructLayout(LayoutKind.Sequential)] private struct Window { public ulong Total, Free, Used; }
    [DllImport("nvml.dll"), DefaultDllImportSearchPaths(DllImportSearchPath.System32)] private static extern int nvmlDeviceGetBAR1MemoryInfo(IntPtr card, out Window window);

    // De a cuánta memoria de la placa ve el procesador, según NVIDIA. 0: no hay una placa suya o no lo dice.
    public static long CardWindow()
    {
        try
        {
            if (nvmlInit_v2() != 0) return 0;
            try
            {
                uint count; if (nvmlDeviceGetCount_v2(out count) != 0) return 0; long most = 0;
                for (uint i = 0; i < count; i++) { IntPtr card; Window window; if (nvmlDeviceGetHandleByIndex_v2(i, out card) == 0 && nvmlDeviceGetBAR1MemoryInfo(card, out window) == 0) most = Math.Max(most, (long)window.Total); }
                return most;
            }
            finally { nvmlShutdown(); }
        }
        catch (DllNotFoundException) { return 0; } catch (EntryPointNotFoundException) { return 0; } catch (BadImageFormatException) { return 0; }
    }

    public Sensors() { try { nvidia = nvmlInit_v2() == 0; } catch (DllNotFoundException) { } catch (EntryPointNotFoundException) { } catch (BadImageFormatException) { } }

    public Dictionary<string, double> Read(FrameLink link)
    {
        var data = new Dictionary<string, double>();
        if (link != null && link.Alive)
        {
            double fps = link.Fps; data["fps"] = fps;
            if (fps > 0) { data["cuadro"] = 1000 / fps; if (link.Low > 0) data["fps-bajo"] = Math.Min(fps, link.Low); }
        }
        data["cpu-uso"] = meter.Cpu();
        // Abrir los contadores de Windows puede tardar segundos la primera vez: la velocidad se suma después de mostrar lo demás.
        double mhz = started ? Speed() : 0; started = true; if (mhz > 0) data["cpu-mhz"] = mhz;
        double heat = Own ? OwnHeat() : 0; if (heat <= 0) heat = CpuHeat(); if (heat > 0) data["cpu-temp"] = heat;
        var memory = new Memory { Length = (uint)Marshal.SizeOf(typeof(Memory)) };
        if (GlobalMemoryStatusEx(ref memory)) { data["ram-uso"] = memory.Load; data["ram-gb"] = (memory.Total - memory.Free) / 1073741824.0; data["ram-total"] = memory.Total / 1073741824.0; }
        if (!nvidia || !Nvidia(data)) Other(data);
        return data;
    }

    // ---- Ventiladores de la placa de video
    [StructLayout(LayoutKind.Sequential)] private struct FanSpeed { public uint Version, Fan, Speed; }
    [DllImport("nvml.dll"), DefaultDllImportSearchPaths(DllImportSearchPath.System32)] private static extern int nvmlDeviceGetNumFans(IntPtr card, out uint count);
    [DllImport("nvml.dll"), DefaultDllImportSearchPaths(DllImportSearchPath.System32)] private static extern int nvmlDeviceGetFanSpeed_v2(IntPtr card, uint fan, out uint percent);
    [DllImport("nvml.dll"), DefaultDllImportSearchPaths(DllImportSearchPath.System32)] private static extern int nvmlDeviceGetFanSpeedRPM(IntPtr card, ref FanSpeed speed);
    private bool noFans, noTurns;

    // Todos los que informan las placas. Un controlador viejo de NVIDIA da el porcentaje y no las vueltas.
    public List<PcFan> CardFans()
    {
        var found = new List<PcFan>(); uint cards;
        if (nvidia && !noFans)
        {
            try
            {
                if (nvmlDeviceGetCount_v2(out cards) != 0) cards = 0;
                for (uint i = 0; i < cards; i++)
                {
                    IntPtr card; uint many, percent; if (nvmlDeviceGetHandleByIndex_v2(i, out card) != 0 || nvmlDeviceGetNumFans(card, out many) != 0) continue;
                    for (uint f = 0; f < Math.Min(many, 8); f++)
                    {
                        var fan = new PcFan(); if (nvmlDeviceGetFanSpeed_v2(card, f, out percent) == 0) fan.Percent = percent;
                        if (!noTurns) try { var speed = new FanSpeed { Version = 0x1000000 | (uint)Marshal.SizeOf(typeof(FanSpeed)), Fan = f }; if (nvmlDeviceGetFanSpeedRPM(card, ref speed) == 0) fan.Rpm = speed.Speed; } catch (EntryPointNotFoundException) { noTurns = true; }
                        if (fan.Rpm >= 0 || fan.Percent >= 0) found.Add(fan);
                    }
                }
            }
            catch (EntryPointNotFoundException) { noFans = true; }
        }
        // AMD e Intel: Windows informa uno por placa. En cero puede estar parado o no informarlo, así que no se muestra.
        if (found.Count == 0) foreach (var card in HeatProbe.Cards()) if (card.Fan > 0 && card.Fan < 20000) found.Add(new PcFan { Rpm = card.Fan });
        string name = Idioma.T("Placa de video"); for (int i = 0; i < found.Count; i++) found[i].Name = found.Count == 1 ? name : name + " " + (i + 1);
        return found;
    }

    private static bool Nvidia(Dictionary<string, double> data)
    {
        uint count, value; if (nvmlDeviceGetCount_v2(out count) != 0) return false;
        IntPtr best = IntPtr.Zero; Load most = new Load();
        for (uint i = 0; i < count; i++)
        {
            IntPtr card; Load load; if (nvmlDeviceGetHandleByIndex_v2(i, out card) != 0) continue;
            if (nvmlDeviceGetUtilizationRates(card, out load) != 0) load = new Load();
            if (best == IntPtr.Zero || load.Gpu > most.Gpu) { best = card; most = load; }
        }
        if (best == IntPtr.Zero) return false;
        data["gpu-uso"] = most.Gpu;
        if (nvmlDeviceGetTemperature(best, 0, out value) == 0) data["gpu-temp"] = value;
        if (nvmlDeviceGetFanSpeed(best, out value) == 0) data["gpu-vent"] = value;
        if (nvmlDeviceGetClockInfo(best, 0, out value) == 0) data["gpu-mhz"] = value;
        if (nvmlDeviceGetPowerUsage(best, out value) == 0) data["gpu-watts"] = value / 1000.0;
        Video video; if (nvmlDeviceGetMemoryInfo(best, out video) == 0) data["gpu-mem"] = video.Used / 1073741824.0;
        return true;
    }

    // AMD e Intel: lo mismo que mira el Administrador de tareas.
    private void Other(Dictionary<string, double> data)
    {
        double heat = 0; int fan = 0;
        foreach (var card in HeatProbe.Cards()) if (card.Celsius > heat) { heat = card.Celsius; fan = card.Fan; }
        if (heat > 0) { data["gpu-temp"] = heat; if (fan > 0 && fan < 20000) data["gpu-rpm"] = fan; }
        if (noEngines) return;
        try
        {
            var next = new Dictionary<string, CounterSample>(); var used = new Dictionary<string, double>();
            var all = new PerformanceCounterCategory("GPU Engine").ReadCategory()["Utilization Percentage"];
            foreach (System.Collections.DictionaryEntry entry in all)
            {
                string name = (string)entry.Key; int at = name.IndexOf("luid_"); if (at < 0 || name.IndexOf("engtype_3D", StringComparison.OrdinalIgnoreCase) < 0) continue;
                var sample = ((InstanceData)entry.Value).Sample; next[name] = sample; CounterSample old;
                if (!engines.TryGetValue(name, out old)) continue;
                string engine = name.Substring(at); double total; used.TryGetValue(engine, out total); used[engine] = total + CounterSample.Calculate(old, sample);
            }
            if (engines.Count > 0) { double most = 0; foreach (double value in used.Values) most = Math.Max(most, value); data["gpu-uso"] = Math.Min(100, most); }
            engines = next;
            double bytes = 0;
            foreach (System.Collections.DictionaryEntry entry in new PerformanceCounterCategory("GPU Adapter Memory").ReadCategory()["Dedicated Usage"]) bytes = Math.Max(bytes, ((InstanceData)entry.Value).RawValue);
            if (bytes > 0) data["gpu-mem"] = bytes / 1073741824.0;
        }
        catch (Exception) { noEngines = true; }
    }

    private double Speed()
    {
        if (noSpeed) return 0;
        try
        {
            var ready = speed; if (ready != null) return baseMhz * ready.NextValue() / 100;
            if (opening) return 0; opening = true;
            // Aparte: la primera vez puede tardar varios segundos y lo demás no tiene por qué esperar.
            ThreadPool.QueueUserWorkItem(delegate
            {
                try
                {
                    baseMhz = Convert.ToDouble(Microsoft.Win32.Registry.GetValue(@"HKEY_LOCAL_MACHINE\HARDWARE\DESCRIPTION\System\CentralProcessor\0", "~MHz", 0));
                    var made = new PerformanceCounter("Processor Information", "% Processor Performance", "_Total"); made.NextValue();
                    lock (closing) { if (closed) made.Dispose(); else speed = made; }
                }
                catch (Exception) { noSpeed = true; }
            });
            return 0;
        }
        catch (Exception) { noSpeed = true; return 0; }
    }

    // La del lector propio, el mismo de los ventiladores. Mientras se mira se lo mantiene despierto; si se lo deja de llamar, se cierra solo.
    public volatile bool Own; private DateTime woke = DateTime.MinValue; private bool noOwn;
    private double OwnHeat()
    {
        if (noOwn) return 0; if ((DateTime.Now - woke).TotalSeconds >= 5) { woke = DateTime.Now; if (!BoardFans.Wake()) { noOwn = true; return 0; } } double heat; BoardFans.Read(BoardFans.Map, out heat); return heat;
    }

    // Windows no informa la temperatura del procesador y leerla pide instalar un controlador. Si está abierto un programa que ya la mide, se usa la suya.
    public static double CpuHeat() { double heat = CoreTemp("CoreTempMappingObjectEx"); return heat > 0 ? heat : Afterburner("MAHMSharedMemory"); }

    public static double CoreTemp(string map)
    {
        try
        {
            using (var shared = MemoryMappedFile.OpenExisting(map, MemoryMappedFileRights.Read)) using (var view = shared.CreateViewAccessor(0, 2686, MemoryMappedFileAccess.Read))
            {
                // 256 cargas, 128 límites, cuántos núcleos y procesadores, y 256 temperaturas.
                int cores = Math.Min(256, view.ReadInt32(1536) * Math.Max(1, view.ReadInt32(1540))); double most = 0;
                bool fahrenheit = view.ReadByte(2684) != 0, fromLimit = view.ReadByte(2685) != 0;
                for (int i = 0; i < cores; i++)
                {
                    double value = view.ReadSingle(1544 + 4 * i); if (fromLimit) value = view.ReadInt32(1024) - value;
                    most = Math.Max(most, fahrenheit ? (value - 32) / 1.8 : value);
                }
                return most > 0 && most < 130 ? most : 0;
            }
        }
        catch (Exception) { return 0; }
    }

    public static double Afterburner(string map)
    {
        try
        {
            using (var shared = MemoryMappedFile.OpenExisting(map, MemoryMappedFileRights.Read)) using (var view = shared.CreateViewAccessor(0, 0, MemoryMappedFileAccess.Read))
            {
                if (view.ReadInt32(0) != 0x4D41484D) return 0;
                int start = view.ReadInt32(8), count = Math.Min(512, view.ReadInt32(12)), size = view.ReadInt32(16); var text = new byte[32];
                for (int i = 0; i < count; i++)
                {
                    long at = start + (long)i * size; view.ReadArray(at, text, 0, text.Length); int end = Array.IndexOf(text, (byte)0);
                    if (System.Text.Encoding.ASCII.GetString(text, 0, end < 0 ? text.Length : end) != "CPU temperature") continue;
                    double value = view.ReadSingle(at + 1300); return value > 0 && value < 130 ? value : 0;
                }
            }
        }
        catch (Exception) { }
        return 0;
    }

    public void Dispose() { if (nvidia) nvmlShutdown(); lock (closing) { closed = true; if (speed != null) speed.Dispose(); } }
}

// Cómo quieren verse las métricas.
public sealed class PanelLook
{
    public string[] Items = new string[0]; public string Corner = "arriba-derecha"; public bool Bar; public float Size = 1f; public Color Accent = Color.FromArgb(177, 156, 255); public double Back = 0.82;
}

// Las métricas sobre el juego. Es una ventana común, siempre arriba, que deja pasar los clics: no toca el juego.
// Un cartel que se ve unos segundos sobre el juego y se va solo. No toma el foco y los clics lo atraviesan.
public sealed class GameNotice : Form
{
    private readonly string title, text; private readonly Font strong, body; private readonly int edge; private readonly System.Windows.Forms.Timer life = new System.Windows.Forms.Timer();

    public GameNotice(string title, string text, Rectangle screen, float zoom, int seconds)
    {
        this.title = Idioma.T(title); this.text = Idioma.T(text); edge = (int)(18 * zoom);
        FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.Manual; TopMost = true; AutoScaleMode = AutoScaleMode.None; Text = "NitroSweep";
        BackColor = Color.FromArgb(24, 28, 38); Opacity = 0.95; DoubleBuffered = true;
        strong = new Font("Segoe UI Semibold", 18 * zoom, FontStyle.Regular, GraphicsUnit.Pixel); body = new Font("Segoe UI", 15 * zoom, FontStyle.Regular, GraphicsUnit.Pixel);
        int width = Math.Min((int)(520 * zoom), screen.Width - 2 * edge), inner = width - 2 * edge - (int)(6 * zoom);
        int high = TextRenderer.MeasureText(this.title, strong, new Size(inner, 0), Flags).Height + edge / 3 + TextRenderer.MeasureText(this.text, body, new Size(inner, 0), Flags).Height;
        Bounds = new Rectangle(screen.Left + (screen.Width - width) / 2, screen.Top + 2 * edge, width, high + 2 * edge);
        using (var shape = new System.Drawing.Drawing2D.GraphicsPath())
        {
            int round = edge; shape.AddArc(0, 0, round, round, 180, 90); shape.AddArc(Width - round, 0, round, round, 270, 90); shape.AddArc(Width - round, Height - round, round, round, 0, 90); shape.AddArc(0, Height - round, round, round, 90, 90); shape.CloseFigure();
            Region = new Region(shape);
        }
        life.Interval = Math.Max(1, seconds) * 1000; life.Tick += delegate { life.Stop(); Close(); }; life.Start();
    }

    private const TextFormatFlags Flags = TextFormatFlags.WordBreak | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding;
    protected override bool ShowWithoutActivation { get { return true; } }
    protected override CreateParams CreateParams { get { var p = base.CreateParams; p.ExStyle |= 0x8 | 0x20 | 0x80 | 0x08000000 | 0x80000; return p; } }

    protected override void OnPaint(PaintEventArgs e)
    {
        using (var mark = new SolidBrush(Color.FromArgb(255, 176, 32))) e.Graphics.FillRectangle(mark, 0, 0, edge / 3, Height);
        int left = edge + edge / 3, inner = Width - left - edge, first = TextRenderer.MeasureText(title, strong, new Size(inner, 0), Flags).Height;
        TextRenderer.DrawText(e.Graphics, title, strong, new Rectangle(left, edge, inner, first), Color.White, Flags);
        TextRenderer.DrawText(e.Graphics, text, body, new Rectangle(left, edge + first + edge / 3, inner, Height), Color.FromArgb(205, 212, 226), Flags);
    }

    protected override void Dispose(bool all) { if (all) { life.Dispose(); strong.Dispose(); body.Dispose(); } base.Dispose(all); }
}

public sealed class GamePanel : Form
{
    [DllImport("user32.dll")] private static extern bool SetWindowPos(IntPtr window, IntPtr after, int x, int y, int width, int height, uint flags);
    [DllImport("user32.dll")] private static extern IntPtr GetForegroundWindow();
    [StructLayout(LayoutKind.Sequential)] private struct Spot { public int X, Y; }
    [StructLayout(LayoutKind.Sequential, Pack = 1)] private struct Blend { public byte Op, Flags, Alpha, Format; }
    [DllImport("user32.dll", SetLastError = true)] private static extern bool UpdateLayeredWindow(IntPtr window, IntPtr screen, IntPtr place, ref Spot size, IntPtr source, ref Spot from, int key, ref Blend blend, int flags);
    [DllImport("user32.dll")] private static extern IntPtr GetDC(IntPtr window);
    [DllImport("user32.dll")] private static extern int ReleaseDC(IntPtr window, IntPtr dc);
    [DllImport("gdi32.dll")] private static extern IntPtr CreateCompatibleDC(IntPtr dc);
    [DllImport("gdi32.dll")] private static extern bool DeleteDC(IntPtr dc);
    [DllImport("gdi32.dll")] private static extern IntPtr SelectObject(IntPtr dc, IntPtr thing);
    [DllImport("gdi32.dll")] private static extern bool DeleteObject(IntPtr thing);
    private readonly System.Threading.Timer timer; private readonly Sensors sensors = new Sensors(); private Font huge, big, small;
    private readonly float zoom; private int working; private PanelLook look; private volatile bool ended;
    private List<Row> rows = new List<Row>(); private bool wanted; private string drawn;
    public FrameLink Link; public volatile bool Hushed; public volatile int Game;
    // La copia escondida de la configuración: mide, pero no le cambia a la otra qué juego mirar.
    public volatile bool Probe;
    public bool Painted { get; private set; }
    // El juego maneja la pantalla él solo (pantalla completa exclusiva): una ventana encima no siempre se ve.
    public volatile bool Alone;
    public Dictionary<string, double> Last = new Dictionary<string, double>();

    // game en 0: se ve sobre cualquier programa, y los FPS son los del que esté adelante.
    public GamePanel(int game, PanelLook look, FrameLink link, float zoom)
    {
        Game = game; this.zoom = zoom; Link = link;
        FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.Manual; TopMost = true; AutoScaleMode = AutoScaleMode.None; Text = "NitroSweep";
        sensors.Own = Array.IndexOf(look.Items, "cpu-temp") >= 0; Apply(look);
        IntPtr made = Handle; // El reloj trabaja en otro hilo: necesita la ventana creada.
        timer = new System.Threading.Timer(delegate { if (Interlocked.Exchange(ref working, 1) == 1) return; try { Tick(); } catch { } finally { working = 0; Align(); } }, null, 100, 1000);
    }

    // Mide apenas cambia el segundo: así el reloj no se saltea ninguno.
    private void Align() { try { if (!ended && timer != null) timer.Change(1040 - DateTime.Now.Millisecond, 1000); } catch (ObjectDisposedException) { } }

    protected override bool ShowWithoutActivation { get { return true; } }
    protected override CreateParams CreateParams { get { var p = base.CreateParams; p.ExStyle |= 0x20 | 0x80 | 0x08000000 | 0x80000; return p; } }

    public void Apply(PanelLook next)
    {
        look = next; var old = new[] { huge, big, small }; float k = zoom * next.Size;
        huge = Letter(27 * k); big = Letter(19 * k); small = Letter(13 * k);
        foreach (var font in old) if (font != null) font.Dispose();
        drawn = null; SetRows(Cells(Last, look.Items)); if (wanted) Place();
    }

    // Bahnschrift es la letra de las señales de tránsito: números anchos y parejos, que se leen de un vistazo. Windows la trae desde 2017.
    private static Font Letter(float pixels)
    {
        var font = new Font("Bahnschrift SemiBold", pixels, FontStyle.Regular, GraphicsUnit.Pixel); if (font.Name.StartsWith("Bahnschrift")) return font;
        font.Dispose(); return new Font("Segoe UI Semibold", pixels, FontStyle.Regular, GraphicsUnit.Pixel);
    }

    private static string Show(Dictionary<string, double> data, string id)
    {
        double value; var culture = System.Globalization.CultureInfo.CurrentCulture;
        if (id == "gpu-vent" && !data.ContainsKey(id) && data.TryGetValue("gpu-rpm", out value)) return value.ToString("0", culture) + " rpm";
        if (!data.TryGetValue(id, out value)) return null;
        switch (id)
        {
            case "fps": return value > 0 ? value.ToString("0", culture) : "…";
            case "fps-bajo": return Idioma.T("mín.") + " " + value.ToString("0", culture);
            case "cuadro": return value.ToString("0.0", culture) + " ms";
            case "gpu-vent": return Idioma.T("vent.") + " " + (value > 0 ? value.ToString("0", culture) + " %" : Idioma.T("parado"));
            case "gpu-temp": case "cpu-temp": return value.ToString("0", culture) + " °C";
            case "gpu-mhz": case "cpu-mhz": return value.ToString("0", culture) + " MHz";
            case "gpu-watts": return value.ToString("0", culture) + " W";
            case "gpu-mem": return "VRAM " + value.ToString("0.0", culture) + " GB";
            case "ram-gb": return value.ToString("0.0", culture) + " GB";
            // La hora viaja en minutos desde la medianoche y se escribe con segundos, como la tenga Windows: 21:34:05 o 9:34:05 p. m.
            case "hora": return DateTime.Today.AddMinutes(value).ToString("T", culture).Replace('\u00A0', ' ').Replace('\u202F', ' ');
            default: return value.ToString("0", culture) + " %";
        }
    }
    public static string Format(Dictionary<string, double> data, string id) { return Show(data, id) ?? ""; }

    // Un renglón por pieza: nombre y valores. Lo que no se sabe no se muestra.
    private sealed class Cell { public string Id, Text, Widest; public bool Hot; }
    private sealed class Row { public string Name; public List<Cell> Cells = new List<Cell>(); public bool Alone { get { return Cells[0].Id == "hora" || Name == "FPS"; } } }

    // El valor más ancho de cada dato: se le guarda ese lugar para que el panel no cambie de tamaño a cada segundo.
    private static readonly Dictionary<string, double> widest = new Dictionary<string, double> { { "fps", 888 }, { "fps-bajo", 888 }, { "cuadro", 88.8 }, { "gpu-uso", 100 }, { "gpu-temp", 88 }, { "gpu-vent", 100 }, { "gpu-mhz", 8888 }, { "gpu-mem", 88.8 }, { "gpu-watts", 888 }, { "cpu-uso", 100 }, { "cpu-temp", 88 }, { "cpu-mhz", 8888 }, { "ram-uso", 100 }, { "ram-gb", 88.8 }, { "hora", 22 * 60 + 48.8 } };

    private static List<Row> Cells(Dictionary<string, double> data, string[] items)
    {
        var list = new List<Row>();
        foreach (var group in new[] { new[] { "FPS", "fps", "fps-bajo", "cuadro" }, new[] { "GPU", "gpu-uso", "gpu-temp", "gpu-vent", "gpu-mhz", "gpu-mem", "gpu-watts" }, new[] { "CPU", "cpu-uso", "cpu-temp", "cpu-mhz" }, new[] { "RAM", "ram-uso", "ram-gb" }, new[] { Idioma.T("HORA"), "hora" } })
        {
            var row = new Row { Name = group[0] };
            for (int i = 1; i < group.Length; i++)
            {
                string id = group[i], text = Array.IndexOf(items, id) >= 0 ? Show(data, id) : null; if (text == null) continue; double value; data.TryGetValue(id, out value);
                row.Cells.Add(new Cell { Id = id, Text = text, Widest = Show(widest, id), Hot = id == "gpu-temp" && value >= 85 || id == "cpu-temp" && value >= 90 });
            }
            if (row.Cells.Count > 0) list.Add(row);
        }
        return list;
    }

    public static List<string[]> Read(Dictionary<string, double> data, string[] items)
    {
        var list = new List<string[]>();
        foreach (var row in Cells(data, items)) { var line = new List<string> { row.Name }; foreach (var cell in row.Cells) line.Add(cell.Text); list.Add(line.ToArray()); }
        return list;
    }

    private void Tick()
    {
        if (ended) return;
        int front = GameBooster.Foreground().Id, game = Game; bool show = !Hushed && (game == 0 || front == game);
        if (Link != null && !Probe) Link.Target = game != 0 ? game : front;
        if (show && game != 0 && !Alone && Presence.OwnsScreen()) Alone = true;
        var data = sensors.Read(Link); data["hora"] = Math.Floor(DateTime.Now.TimeOfDay.TotalSeconds) / 60; var next = Cells(data, look.Items);
        if (!ended && !IsDisposed) BeginInvoke((Action)delegate { if (ended) return; Last = data; wanted = show; SetRows(next); Place(); });
    }

    public void Toggle() { Hushed = !Hushed; wanted = !Hushed; Place(); }

    private int S(double value) { return (int)Math.Round(value * zoom * look.Size); }

    // ---- Dibujo. Cada letra es opaca y lleva borde oscuro: lo único que se transparenta es el fondo.
    private static readonly StringFormat Tight = new StringFormat(StringFormat.GenericTypographic) { FormatFlags = StringFormatFlags.NoWrap | StringFormatFlags.NoClip | StringFormatFlags.MeasureTrailingSpaces };
    private static readonly Color Soft = Color.FromArgb(214, 219, 232), Heat = Color.FromArgb(255, 178, 66);

    private static int Wide(Graphics g, string text, Font font) { return (int)Math.Ceiling(g.MeasureString(text, font, PointF.Empty, Tight).Width); }
    private static bool IsNumber(string word) { return word.Length > 0 && char.IsDigit(word[0]); }

    // El número va grande y su unidad, chica al lado.
    private int WideCell(Graphics g, string text, Font number)
    {
        int x = 0; string[] words = text.Split(' ');
        for (int i = 0; i < words.Length; i++) x += Wide(g, words[i], IsNumber(words[i]) ? number : small) + (i > 0 ? S(3) : 0);
        return x;
    }

    private static float Rise(Font font) { return font.Size * font.FontFamily.GetCellAscent(font.Style) / font.FontFamily.GetEmHeight(font.Style); }

    // foot: la línea sobre la que se apoyan las letras, para que números y unidades queden parejos.
    private void Word(Graphics g, string text, Font font, int x, int foot, Color color)
    {
        float y = (float)Math.Round(foot - Rise(font)); bool thick = look.Back < 0.7; int far = Math.Max(1, S(thick ? 1.6 : 1));
        using (var dark = new SolidBrush(Color.FromArgb(thick ? 150 : 90, 0, 0, 0)))
        {
            for (int dx = -far; dx <= far; dx += far) for (int dy = -far; dy <= far; dy += far) if (dx != 0 || dy != 0) g.DrawString(text, font, dark, x + dx, y + dy, Tight);
        }
        using (var brush = new SolidBrush(color)) g.DrawString(text, font, brush, x, y, Tight);
    }

    private void DrawCell(Graphics g, Cell cell, Font number, int x, int foot)
    {
        string[] words = cell.Text.Split(' ');
        for (int i = 0; i < words.Length; i++)
        {
            bool value = IsNumber(words[i]) || words.Length == 1; Font font = IsNumber(words[i]) ? number : small; if (i > 0) x += S(3);
            Word(g, words[i], font, x, foot, cell.Hot ? Heat : value ? Color.White : Soft); x += Wide(g, words[i], font);
        }
    }

    // Lista: los FPS arriba, bien grandes, y abajo una pieza por renglón con los valores en columnas. Barra: todo en una línea.
    // Con g en nulo solo mide.
    private Size Lay(Graphics g, Graphics measure)
    {
        int pad = S(12), x = pad + S(3), gap = S(14), y = S(8), right = 0, line = S(25), tall = S(33), name = 0; var columns = new List<int>();
        Func<Cell, Font, int> room = (cell, font) => Math.Max(WideCell(measure, cell.Text, font), WideCell(measure, cell.Widest, font));
        if (look.Bar)
        {
            foreach (var row in rows)
            {
                if (g != null) Word(g, row.Name, small, x, y + S(19), look.Accent); x += Wide(measure, row.Name, small) + S(7);
                foreach (var cell in row.Cells) { int wide = room(cell, big); if (g != null) DrawCell(g, cell, big, x + wide - WideCell(measure, cell.Text, big), y + S(19)); x += wide + S(11); }
                x += S(9);
            }
            return new Size(Math.Max(S(20), x - S(20) + pad), S(40));
        }
        foreach (var row in rows)
        {
            name = Math.Max(name, Wide(measure, row.Name, small)); if (row.Alone) continue;
            for (int i = 0; i < row.Cells.Count; i++) { int wide = room(row.Cells[i], big); if (i == columns.Count) columns.Add(wide); else columns[i] = Math.Max(columns[i], wide); }
        }
        foreach (var row in rows)
        {
            bool first = row.Name == "FPS"; int at = x + name + S(11), foot = y + (first ? S(26) : S(19));
            if (g != null) Word(g, row.Name, small, x, foot, look.Accent);
            for (int i = 0; i < row.Cells.Count; i++)
            {
                var cell = row.Cells[i]; Font font = cell.Id == "fps" ? huge : big; int wide = row.Alone ? room(cell, font) : columns[i], used = WideCell(measure, cell.Text, font);
                if (g != null) DrawCell(g, cell, font, row.Alone ? at : at + wide - used, foot); at += wide + gap;
            }
            right = Math.Max(right, at - gap); y += first ? tall : line;
        }
        return new Size(Math.Max(S(20), right + pad), y + S(7));
    }

    private Bitmap Render()
    {
        Size size; using (var probe = new Bitmap(1, 1)) using (var g = Graphics.FromImage(probe)) { g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAliasGridFit; size = Lay(null, g); }
        var image = new Bitmap(size.Width, size.Height, System.Drawing.Imaging.PixelFormat.Format32bppPArgb);
        using (var g = Graphics.FromImage(image))
        {
            g.SmoothingMode = SmoothingMode.AntiAlias; g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAliasGridFit;
            if (look.Back > 0)
            {
                using (var path = Shapes.Rounded(new RectangleF(0.5f, 0.5f, size.Width - 1.5f, size.Height - 1.5f), S(9)))
                using (var back = new SolidBrush(Color.FromArgb((int)(255 * look.Back), 11, 10, 20))) using (var edge = new Pen(Color.FromArgb(38, 255, 255, 255), 1)) { g.FillPath(back, path); g.DrawPath(edge, path); }
                using (var mark = Shapes.Rounded(new RectangleF(S(5), S(9), S(3), size.Height - 2 * S(9)), S(1.5))) using (var brush = new SolidBrush(look.Accent)) g.FillPath(brush, mark);
            }
            Lay(g, g);
        }
        return image;
    }

    private void SetRows(List<Row> next)
    {
        // Si no cambió nada, no se vuelve a dibujar: el juego tiene mejores cosas que hacer.
        var said = new System.Text.StringBuilder(); foreach (var row in next) { said.Append(row.Name); foreach (var cell in row.Cells) said.Append('|').Append(cell.Text).Append(cell.Hot ? "!" : ""); said.Append('\n'); }
        rows = next; if (said.ToString() == drawn) return; drawn = said.ToString();
        if (timer == null && !IsHandleCreated) return;
        using (var image = Render()) { Size = image.Size; Put(image); }
    }

    // Le da a Windows la imagen con la transparencia de cada punto. Con Opacity se transparentaban también las letras.
    private void Put(Bitmap image)
    {
        IntPtr screen = GetDC(IntPtr.Zero), memory = CreateCompatibleDC(screen), bits = image.GetHbitmap(Color.FromArgb(0)), old = SelectObject(memory, bits);
        try
        {
            var size = new Spot { X = image.Width, Y = image.Height }; var from = new Spot(); var blend = new Blend { Alpha = 255, Format = 1 };
            Painted = UpdateLayeredWindow(Handle, screen, IntPtr.Zero, ref size, memory, ref from, 0, ref blend, 2);
        }
        finally { SelectObject(memory, old); DeleteObject(bits); DeleteDC(memory); ReleaseDC(IntPtr.Zero, screen); }
    }

    private void Place()
    {
        if (!wanted || rows.Count == 0) { if (Visible) Hide(); return; }
        IntPtr window = GetForegroundWindow();
        if (Game != 0) try { using (var process = Process.GetProcessById(Game)) if (process.MainWindowHandle != IntPtr.Zero) window = process.MainWindowHandle; } catch (ArgumentException) { return; }
        var screen = Screen.FromHandle(window).Bounds; int gap = (int)(14 * zoom); string corner = look.Corner;
        int x = corner.Contains("derecha") ? screen.Right - Width - gap : screen.Left + gap, y = corner.Contains("abajo") ? screen.Bottom - Height - gap : screen.Top + gap;
        if (!Visible) Show();
        SetWindowPos(Handle, new IntPtr(-1), x, y, 0, 0, 0x0001 | 0x0010);
    }

    // La misma imagen que se ve en el juego, para la vista previa de la configuración.
    public static Bitmap Preview(Dictionary<string, double> data, PanelLook look, float zoom) { using (var panel = new GamePanel(look, data, zoom)) return panel.Render(); }

    // Cómo queda en la pantalla: en su esquina y sobre un juego. Si no entra, se achica.
    public static Bitmap Mock(Dictionary<string, double> data, PanelLook look, float zoom, int width, int height)
    {
        var image = Scene(width, height); int gap = (int)(8 * zoom);
        using (var panel = Preview(data, look, zoom)) using (var g = Graphics.FromImage(image))
        {
            float fit = Math.Min(1f, Math.Min((width - 2f * gap) / panel.Width, (height - 2f * gap) / panel.Height)); int w = (int)(panel.Width * fit), h = (int)(panel.Height * fit);
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.DrawImage(panel, new Rectangle(look.Corner.Contains("derecha") ? width - w - gap : gap, look.Corner.Contains("abajo") ? height - h - gap : gap, w, h));
        }
        return image;
    }

    // Un paisaje inventado, con cielo claro y suelo oscuro: muestra cómo se lee sobre cualquier juego.
    public static Bitmap Scene(int width, int height)
    {
        var image = new Bitmap(width, height); var box = new Rectangle(0, 0, width, height);
        using (var g = Graphics.FromImage(image)) using (var sky = new LinearGradientBrush(box, Color.FromArgb(120, 178, 214), Color.FromArgb(250, 226, 178), LinearGradientMode.Vertical))
        {
            g.SmoothingMode = SmoothingMode.AntiAlias; g.FillRectangle(sky, box); int layer = 0;
            foreach (var tone in new[] { Color.FromArgb(142, 156, 150), Color.FromArgb(84, 112, 88), Color.FromArgb(38, 56, 48) })
            {
                var hill = new List<PointF> { new PointF(0, height) }; for (int x = 0; x <= width + 8; x += 8) hill.Add(new PointF(x, (float)(height * (0.46 + 0.2 * layer) + height * 0.13 * Math.Sin(x * (0.011 + 0.004 * layer) + 2 * layer) + height * 0.05 * Math.Sin(x * 0.037 + layer)))); hill.Add(new PointF(width, height));
                using (var brush = new SolidBrush(tone)) g.FillPolygon(brush, hill.ToArray()); layer++;
            }
        }
        return image;
    }
    private GamePanel(PanelLook look, Dictionary<string, double> data, float zoom) { this.zoom = zoom; Last = data; Apply(look); }

    protected override void Dispose(bool disposing)
    {
        if (disposing && !ended)
        {
            ended = true;
            if (Link != null && !Probe) try { Link.Target = 0; } catch (ObjectDisposedException) { }
            // Los sensores se sueltan cuando termina la medición en curso, sin hacer esperar a la ventana.
            if (timer == null) sensors.Dispose();
            else ThreadPool.QueueUserWorkItem(delegate { using (var done = new ManualResetEvent(false)) if (timer.Dispose(done)) done.WaitOne(); sensors.Dispose(); });
            huge.Dispose(); big.Dispose(); small.Dispose();
        }
        base.Dispose(disposing);
    }
}

// Imagen para compartir lo logrado. Solo números medidos: nada que diga de quién es la PC.
public static class ResultCard
{
    public static Bitmap Render(string heading, string[] numbers, string[] captions, string footer)
    {
        const int width = 1200, height = 630;
        var image = new Bitmap(width, height);
        using (var g = Graphics.FromImage(image))
        using (var back = new LinearGradientBrush(new Rectangle(0, 0, width, height), Color.FromArgb(18, 12, 40), Color.FromArgb(9, 40, 56), 28f))
        using (var logo = AppMark.Render(150, 0.9f))
        using (var brand = new Font("Segoe UI Semibold", 40f, GraphicsUnit.Pixel)) using (var text = new Font("Segoe UI", 28f, GraphicsUnit.Pixel)) using (var note = new Font("Segoe UI", 24f, GraphicsUnit.Pixel))
        using (var white = new SolidBrush(Color.White)) using (var soft = new SolidBrush(Color.FromArgb(196, 206, 224))) using (var cyan = new SolidBrush(Color.FromArgb(64, 226, 255)))
        using (var tile = new SolidBrush(Color.FromArgb(30, 255, 255, 255))) using (var edge = new Pen(Color.FromArgb(60, 255, 255, 255), 1.5f))
        {
            g.SmoothingMode = SmoothingMode.AntiAlias; g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAliasGridFit; g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.FillRectangle(back, 0, 0, width, height);
            g.DrawImage(logo, 60, 42, 130, 130);
            g.DrawString("NitroSweep PC Optimizer", brand, white, 208, 56); g.DrawString(heading, text, soft, 210, 112);
            int count = Math.Min(numbers.Length, 3), gap = 28, each = (width - 120 - gap * (count - 1)) / Math.Max(1, count);
            using (var center = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center })
                for (int i = 0; i < count; i++)
                {
                    var box = new RectangleF(60 + i * (each + gap), 214, each, 270);
                    using (var path = Round(box, 26)) { g.FillPath(tile, path); g.DrawPath(edge, path); }
                    float size = 84f; Font number = new Font("Segoe UI Semibold", size, GraphicsUnit.Pixel);
                    while (size > 30 && g.MeasureString(numbers[i], number).Width > each - 24) { number.Dispose(); size -= 4; number = new Font("Segoe UI Semibold", size, GraphicsUnit.Pixel); }
                    g.DrawString(numbers[i], number, cyan, new RectangleF(box.X, box.Y + 30, box.Width, 116), center); number.Dispose();
                    g.DrawString(captions[i], text, white, new RectangleF(box.X + 18, box.Y + 150, box.Width - 36, 96), center);
                }
            g.DrawString(footer, note, soft, 60, 544);
        }
        return image;
    }

    private static GraphicsPath Round(RectangleF box, float radius)
    {
        var path = new GraphicsPath(); float d = radius * 2;
        path.AddArc(box.X, box.Y, d, d, 180, 90); path.AddArc(box.Right - d, box.Y, d, d, 270, 90); path.AddArc(box.Right - d, box.Bottom - d, d, d, 0, 90); path.AddArc(box.X, box.Bottom - d, d, d, 90, 90); path.CloseFigure();
        return path;
    }
}

// Vigila qué aparece en la PC mientras se instala un programa. Cada 4 minutos lista las carpetas de programas y datos,
// las claves de configuración y los programas instalados; quién creó qué lo decide Update-InstallWatch.
public static class InstallWatch
{
    public sealed class Scan { public string[] Places, Programs; public bool Gap; }
    private static readonly object gate = new object();
    private static System.Threading.Timer timer;
    private static string[] roots = new string[0], skip = new string[0];
    private static Scan last, waiting; private static DateTime when; private static bool gap, follows;

    public static void Start(string[] folders, string[] names)
    {
        lock (gate)
        {
            if (timer != null) return;
            roots = folders; skip = names; last = null; waiting = null; gap = false; follows = false;
            timer = new System.Threading.Timer(delegate { try { Look(); } catch (Exception) { } }, null, 20000, 240000);
        }
    }
    public static void Stop() { lock (gate) { if (timer != null) timer.Dispose(); timer = null; last = null; waiting = null; } }
    // Viene a relevar a otra copia que miraba hasta recién: lo que haya aparecido en el medio sí cuenta.
    public static void Continue() { lock (gate) { if (last == null) { follows = true; when = DateTime.UtcNow; } } }
    // Lo último que vio, si cambió algo desde la vez anterior.
    public static Scan Take() { lock (gate) { Scan scan = waiting; waiting = null; return scan; } }

    private static void Look()
    {
        var scan = new Scan { Places = Places(roots, skip, true), Programs = Programs() };
        lock (gate)
        {
            if (timer == null) return;
            // Si la PC estuvo suspendida no se sabe cuándo apareció cada cosa: eso no se le anota a nadie.
            if ((last == null && !follows) || (DateTime.UtcNow - when).TotalMinutes > 12) gap = true;
            follows = false;
            when = DateTime.UtcNow;
            if (last != null && Same(last.Places, scan.Places) && Same(last.Programs, scan.Programs)) return;
            last = scan; scan.Gap = gap || (waiting != null && waiting.Gap); gap = false; waiting = scan;
        }
    }
    private static bool Same(string[] a, string[] b) { if (a.Length != b.Length) return false; for (int i = 0; i < a.Length; i++) if (a[i] != b[i]) return false; return true; }

    // Dos niveles: la carpeta de la empresa y la del programa. Lo de Windows y lo compartido no se mira.
    public static string[] Places(string[] folders, string[] names, bool registry)
    {
        var found = new SortedSet<string>(StringComparer.OrdinalIgnoreCase); var skipped = new HashSet<string>(names, StringComparer.OrdinalIgnoreCase); var tops = new HashSet<string>(folders, StringComparer.OrdinalIgnoreCase);
        foreach (string root in folders)
            foreach (string first in Children(root))
            {
                if (skipped.Contains(System.IO.Path.GetFileName(first)) || tops.Contains(first)) continue;
                found.Add(first);
                foreach (string second in Children(first)) if (!tops.Contains(second)) found.Add(second);
            }
        if (registry)
            foreach (var place in new[] { new { Hive = Microsoft.Win32.Registry.CurrentUser, Name = @"HKCU\SOFTWARE" , Key = "Software" }, new { Hive = Microsoft.Win32.Registry.LocalMachine, Name = @"HKLM\SOFTWARE", Key = "SOFTWARE" }, new { Hive = Microsoft.Win32.Registry.LocalMachine, Name = @"HKLM\SOFTWARE\WOW6432Node", Key = @"SOFTWARE\WOW6432Node" } })
                foreach (string first in Keys(place.Hive, place.Key))
                {
                    if (skipped.Contains(first)) continue;
                    found.Add(place.Name + "\\" + first);
                    foreach (string second in Keys(place.Hive, place.Key + "\\" + first)) found.Add(place.Name + "\\" + first + "\\" + second);
                }
        var list = new string[found.Count]; found.CopyTo(list); return list;
    }
    private static string[] Children(string folder)
    {
        var list = new List<string>();
        try { foreach (var child in new System.IO.DirectoryInfo(folder).EnumerateDirectories()) if ((child.Attributes & System.IO.FileAttributes.ReparsePoint) == 0) list.Add(child.FullName); }
        catch (Exception) { }
        return list.ToArray();
    }
    private static string[] Keys(Microsoft.Win32.RegistryKey hive, string path)
    {
        try { using (var key = hive.OpenSubKey(path)) return key == null ? new string[0] : key.GetSubKeyNames(); } catch (Exception) { return new string[0]; }
    }

    // «Id» y nombre, separados por una tabulación. El id es el mismo que usa la lista de aplicaciones.
    public static string[] Programs()
    {
        var list = new List<string>();
        foreach (var place in new[] { new { Hive = Microsoft.Win32.Registry.CurrentUser, Name = "HKCU", Key = @"Software\Microsoft\Windows\CurrentVersion\Uninstall" }, new { Hive = Microsoft.Win32.Registry.LocalMachine, Name = "HKLM", Key = @"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall" }, new { Hive = Microsoft.Win32.Registry.LocalMachine, Name = "HKLM", Key = @"SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall" } })
            foreach (string name in Keys(place.Hive, place.Key))
                try
                {
                    using (var key = place.Hive.OpenSubKey(place.Key + "\\" + name))
                    {
                        string title = key == null ? "" : Convert.ToString(key.GetValue("DisplayName")).Trim();
                        if (title == "" || Convert.ToString(key.GetValue("SystemComponent")) == "1" || key.GetValue("ParentKeyName") != null) continue;
                        list.Add(place.Name + "\\" + place.Key + "\\" + name + "\t" + title.Replace('\t', ' '));
                    }
                }
                catch (Exception) { }
        list.Sort(StringComparer.OrdinalIgnoreCase); return list.ToArray();
    }
}

// Qué le falta a la copia de una carpeta. Los archivos que están solo en la nube no se cuentan: leerlos los bajaría.
public sealed class CopyState
{
    public int Files, Pending, Cloud, Unread; public long Bytes, PendingBytes; public string First = "";

    public static bool InCloud(System.IO.FileAttributes attributes) { return ((int)attributes & (0x1000 | 0x40000 | 0x400000)) != 0; }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct FindData
    {
        public uint Attributes, CreatedLow, CreatedHigh, AccessedLow, AccessedHigh, WrittenLow, WrittenHigh, SizeHigh, SizeLow, Tag, Other;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string Name; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 14)] public string Short;
    }
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] private static extern IntPtr FindFirstFileW(string path, out FindData data);
    [DllImport("kernel32.dll")] private static extern bool FindClose(IntPtr handle);
    // OneDrive marca sus carpetas igual que los enlaces, pero están ahí de verdad: solo es un enlace si reemplaza a otra ruta.
    public static bool IsLink(string path)
    {
        FindData data; IntPtr handle = FindFirstFileW(path, out data);
        if (handle == (IntPtr)(-1)) return true;
        FindClose(handle); return (data.Attributes & 0x400) != 0 && (data.Tag & 0x20000000) != 0;
    }

    public static CopyState Compare(string source, string target)
    {
        var state = new CopyState(); var folders = new Stack<string>(); folders.Push("");
        while (folders.Count > 0)
        {
            string part = folders.Pop();
            try
            {
                foreach (var child in new System.IO.DirectoryInfo(part == "" ? source : System.IO.Path.Combine(source, part)).EnumerateFileSystemInfos())
                {
                    string name = part == "" ? child.Name : part + "\\" + child.Name;
                    var file = child as System.IO.FileInfo;
                    if (InCloud(child.Attributes)) { if (file != null) { state.Cloud++; continue; } }
                    else if ((child.Attributes & System.IO.FileAttributes.ReparsePoint) != 0 && IsLink(child.FullName)) continue;
                    if (file == null) { folders.Push(name); continue; }
                    state.Files++; state.Bytes += file.Length;
                    var copy = new System.IO.FileInfo(System.IO.Path.Combine(target, name));
                    // Las unidades FAT redondean la hora a 2 segundos.
                    if (copy.Exists && copy.Length == file.Length && Math.Abs((copy.LastWriteTimeUtc - file.LastWriteTimeUtc).TotalSeconds) <= 2) continue;
                    state.Pending++; state.PendingBytes += file.Length; if (state.First == "") state.First = name;
                }
            }
            catch (System.IO.IOException) { state.Unread++; }
            catch (UnauthorizedAccessException) { state.Unread++; }
        }
        return state;
    }
}

// Los archivos más grandes de todas las unidades a la vez, una por hilo. No entra en Windows ni en la cuarentena.
public static class BigFiles
{
    public sealed class Item { public string Path; public long Length; public DateTime Used; }

    // Las unidades que no alcanzó a recorrer enteras la última vez: un disco lento no puede dejar esperando a los demás.
    public static string[] Unfinished = new string[0];

    public static Item[] Find(string[] roots, long least, int most, string[] closed, int seconds)
    {
        var until = DateTime.UtcNow.AddSeconds(seconds);
        var bag = new ConcurrentBag<Item>(); var skip = new HashSet<string>(closed, StringComparer.OrdinalIgnoreCase);
        var tasks = new List<System.Threading.Tasks.Task>();
        foreach (string root in roots) { string start = root; tasks.Add(System.Threading.Tasks.Task.Factory.StartNew<bool>(delegate { return Walk(start, least, bag, skip, until); }, System.Threading.Tasks.TaskCreationOptions.LongRunning)); }
        // Un segundo de más, para que cada uno vea la hora y corte solo.
        System.Threading.Tasks.Task.WaitAll(tasks.ToArray(), (seconds + 1) * 1000);
        var late = new List<string>(); for (int i = 0; i < roots.Length; i++) if (!tasks[i].IsCompleted || tasks[i].IsFaulted || !((System.Threading.Tasks.Task<bool>)tasks[i]).Result) late.Add(roots[i]);
        Unfinished = late.ToArray();
        var list = new List<Item>(bag); list.Sort(delegate(Item a, Item b) { return b.Length.CompareTo(a.Length); });
        if (list.Count > most) list.RemoveRange(most, list.Count - most);
        return list.ToArray();
    }

    private static bool Walk(string root, long least, ConcurrentBag<Item> bag, HashSet<string> skip, DateTime until)
    {
        var folders = new Stack<string>(); folders.Push(root);
        while (folders.Count > 0)
        {
            if (DateTime.UtcNow > until) return false;
            try
            {
                foreach (var child in new System.IO.DirectoryInfo(folders.Pop()).EnumerateFileSystemInfos())
                {
                    if ((child.Attributes & System.IO.FileAttributes.ReparsePoint) != 0) continue;
                    var file = child as System.IO.FileInfo;
                    if (file == null) { if (!skip.Contains(child.FullName) && !skip.Contains(child.Name)) folders.Push(child.FullName); continue; }
                    if (file.Length < least || (file.Attributes & System.IO.FileAttributes.System) != 0 || CopyState.InCloud(file.Attributes)) continue;
                    bag.Add(new Item { Path = file.FullName, Length = file.Length, Used = file.LastAccessTime > file.LastWriteTime ? file.LastAccessTime : file.LastWriteTime });
                }
            }
            catch (System.IO.IOException) { }
            catch (UnauthorizedAccessException) { }
        }
        return true;
    }
}

// Avisa cuando otra copia pide mostrar la ventana, sin tener que preguntar varias veces por segundo.
public static class ShowSignal
{
    private static System.Threading.RegisteredWaitHandle waiting;

    // Se llama desde el hilo de la ventana, y ahí mismo avisa.
    public static void Start(System.Threading.WaitHandle signal, Action show)
    {
        if (waiting != null) return;
        var window = System.Threading.SynchronizationContext.Current as System.Windows.Forms.WindowsFormsSynchronizationContext ?? new System.Windows.Forms.WindowsFormsSynchronizationContext();
        waiting = System.Threading.ThreadPool.RegisterWaitForSingleObject(signal, delegate { window.Post(delegate { show(); }, null); }, null, -1, false);
    }
    public static void Stop() { if (waiting != null) waiting.Unregister(null); waiting = null; }
}

// Prueba de velocidad: procesador, memoria y disco. El disco se mide sin la caché de Windows, con un archivo propio que se borra solo al cerrarlo.
public static class SpeedTest
{
    public sealed class DiskResult { public double Write, Read, Random; public long Bytes; }

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] private static extern Microsoft.Win32.SafeHandles.SafeFileHandle CreateFileW(string path, uint access, uint share, IntPtr security, uint mode, uint flags, IntPtr template);
    [DllImport("kernel32.dll", SetLastError = true)] private static extern bool WriteFile(Microsoft.Win32.SafeHandles.SafeFileHandle file, IntPtr buffer, int size, out int done, IntPtr overlapped);
    [DllImport("kernel32.dll", SetLastError = true)] private static extern bool ReadFile(Microsoft.Win32.SafeHandles.SafeFileHandle file, IntPtr buffer, int size, out int done, IntPtr overlapped);
    [DllImport("kernel32.dll", SetLastError = true)] private static extern bool SetFilePointerEx(Microsoft.Win32.SafeHandles.SafeFileHandle file, long distance, IntPtr place, uint from);

    private static double sink;

    private static long Spin(int milliseconds)
    {
        var watch = Stopwatch.StartNew(); long rounds = 0; ulong seed = 88172645463325252UL; double sum = 0; var table = new uint[4096];
        while (watch.ElapsedMilliseconds < milliseconds)
        {
            for (int i = 0; i < 10000; i++)
            {
                seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17;
                int at = (int)(seed & 4095); table[at] += (uint)seed; sum += Math.Sqrt(table[at] + 1.0);
            }
            rounds++;
        }
        lock (typeof(SpeedTest)) sink += sum;
        return rounds;
    }

    // Millones de cuentas por segundo, entre todos los hilos.
    public static double Cpu(int threads, int milliseconds)
    {
        var rounds = new long[threads]; var workers = new Thread[threads];
        for (int i = 0; i < threads; i++) { int mine = i; workers[i] = new Thread(delegate() { rounds[mine] = Spin(milliseconds); }); workers[i].IsBackground = true; }
        foreach (var worker in workers) worker.Start();
        foreach (var worker in workers) worker.Join();
        long total = 0; foreach (long value in rounds) total += value;
        return total * 10000.0 / 1e6 / (milliseconds / 1000.0);
    }

    // Gigabytes por segundo copiando bloques que no entran en la caché del procesador.
    public static double Memory(int milliseconds)
    {
        const int size = 96 * 1024 * 1024;
        byte[] from = new byte[size], to = new byte[size];
        for (int i = 0; i < size; i += 4096) from[i] = (byte)(i >> 12);
        Buffer.BlockCopy(from, 0, to, 0, size);
        var watch = Stopwatch.StartNew(); long moved = 0;
        while (watch.ElapsedMilliseconds < milliseconds) { Buffer.BlockCopy(from, 0, to, 0, size); moved += size; }
        return moved / 1073741824.0 / watch.Elapsed.TotalSeconds;
    }

    // Megabytes por segundo de corrido, y lecturas por segundo de pedacitos sueltos, que es lo que más se nota al usar la PC.
    public static DiskResult Disk(string path, int megabytes, int milliseconds)
    {
        const int block = 1048576, small = 4096;
        var result = new DiskResult();
        // Sin caché, sin demora al escribir, y se borra sola aunque la app se corte.
        using (var file = CreateFileW(path, 0xC0000000, 0, IntPtr.Zero, 1, 0x20000000 | 0x80000000 | 0x04000000, IntPtr.Zero))
        {
            if (file.IsInvalid) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
            IntPtr memory = Marshal.AllocHGlobal(block + small);
            try
            {
                var buffer = new IntPtr((memory.ToInt64() + small - 1) / small * small);
                var noise = new byte[block]; new Random(7).NextBytes(noise); Marshal.Copy(noise, 0, buffer, block);
                int done; var watch = Stopwatch.StartNew();
                while (result.Bytes < megabytes * (long)block && watch.ElapsedMilliseconds < milliseconds)
                {
                    if (!WriteFile(file, buffer, block, out done, IntPtr.Zero) || done != block) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
                    result.Bytes += block;
                }
                result.Write = result.Bytes / (double)block / watch.Elapsed.TotalSeconds;
                SetFilePointerEx(file, 0, IntPtr.Zero, 0); long read = 0; watch.Restart();
                while (read < result.Bytes && watch.ElapsedMilliseconds < milliseconds)
                {
                    if (!ReadFile(file, buffer, block, out done, IntPtr.Zero) || done == 0) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
                    read += done;
                }
                result.Read = read / (double)block / watch.Elapsed.TotalSeconds;
                var random = new Random(11); long pages = result.Bytes / small; int count = 0; watch.Restart();
                while (watch.ElapsedMilliseconds < milliseconds / 3)
                {
                    SetFilePointerEx(file, (long)(random.NextDouble() * pages) * small, IntPtr.Zero, 0);
                    if (!ReadFile(file, buffer, small, out done, IntPtr.Zero)) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
                    count++;
                }
                result.Random = count / watch.Elapsed.TotalSeconds;
            }
            finally { Marshal.FreeHGlobal(memory); }
        }
        return result;
    }
}

// Escribe encima de un archivo antes de borrarlo. Solo entra en archivos comunes: un enlace o un archivo con dos nombres dañaría otra cosa.
public static class SecureErase
{
    [StructLayout(LayoutKind.Sequential, Pack = 4)] private struct FileInformation { public uint Attributes; public long Created, Accessed, Written; public uint Volume, SizeHigh, SizeLow, Links, IndexHigh, IndexLow; }
    [DllImport("kernel32.dll", SetLastError = true)] private static extern bool GetFileInformationByHandle(Microsoft.Win32.SafeHandles.SafeFileHandle file, out FileInformation data);

    // Vacío si se borró; si no, por qué no.
    public static string Erase(string path)
    {
        try
        {
            var kind = System.IO.File.GetAttributes(path);
            if ((kind & System.IO.FileAttributes.Directory) != 0) return "es una carpeta";
            if ((kind & System.IO.FileAttributes.ReparsePoint) != 0 || CopyState.InCloud(kind)) return "es un enlace o está en la nube";
            if ((kind & System.IO.FileAttributes.ReadOnly) != 0) System.IO.File.SetAttributes(path, kind & ~System.IO.FileAttributes.ReadOnly);
            using (var file = new System.IO.FileStream(path, System.IO.FileMode.Open, System.IO.FileAccess.ReadWrite, System.IO.FileShare.None, 4096, System.IO.FileOptions.WriteThrough))
            {
                FileInformation data;
                if (!GetFileInformationByHandle(file.SafeFileHandle, out data)) return "Windows no me dejó mirarlo";
                if (data.Links > 1) return "tiene otro nombre en otra carpeta";
                var noise = new byte[1048576]; long left = file.Length;
                using (var random = System.Security.Cryptography.RandomNumberGenerator.Create())
                    while (left > 0) { random.GetBytes(noise); int part = (int)Math.Min(left, noise.Length); file.Write(noise, 0, part); left -= part; }
                file.Flush(true);
            }
            // El nombre también dice algo: se cambia antes de borrar.
            string hidden = System.IO.Path.Combine(System.IO.Path.GetDirectoryName(path), Guid.NewGuid().ToString("N"));
            System.IO.File.Move(path, hidden); System.IO.File.Delete(hidden);
            return "";
        }
        catch (UnauthorizedAccessException) { return "Windows no me dejó"; }
        catch (System.IO.FileNotFoundException) { return "ya no está"; }
        catch (System.IO.IOException) { return "algún programa lo está usando"; }
    }
}

// ---------------------------------------------------------------- Página Rendimiento

// Lo que un programa está usando ahora. Disco es lo que lee y escribe por segundo.
public sealed class PerfProgram { public string Name = "", Title = ""; public double Cpu, Memory, Disk, Gpu; public int Count; }

// Mide la PC una vez por segundo mientras la página está a la vista. Todo se lee sin permisos y sin cambiar nada.
// Un ventilador de la PC. En -1, ese dato no se informa.
public sealed class PcFan
{
    public string Name = ""; public double Rpm = -1, Percent = -1; public bool Board, Cooler; public FanKnob Knob;
    public bool Spinning { get { return Rpm > 0 || Rpm < 0 && Percent > 0; } }
    public string Speed { get { return Rpm >= 0 ? Rpm.ToString("0") + " rpm" : Percent >= 0 ? Percent.ToString("0") + " %" : "\u2014"; } }
}

// Uno que se puede manejar, como lo informa el servicio. Wanted: lo elegido, o -1 en automático. Floor: lo mínimo que acepta. Hot: va a pleno por el calor.
public sealed class FanKnob
{
    public int Index, Place, Wanted = -1, Floor; public string Kind = ""; public double Rpm = -1; public bool Hot;
    public string Key { get { return Kind + "-" + Place; } }
    public bool Video { get { return Kind == "video"; } }
    // Un conector vacío marca cero. Si ya se lo maneja, cuenta aunque ahora esté parado.
    public bool Connected { get { return Video || Rpm > 0 || Wanted >= 0; } }
    public int Real { get { return Hot ? 100 : Math.Max(Wanted, Floor); } }
}

// Los ventiladores de la placa madre. Leer ese chip pide un controlador y permisos altos: lo hace un servicio aparte (Sensores\Sensores.cs), que escribe
// lo que lee en una memoria compartida. Acá se lo despierta y se lo lee, sin permisos. Si dejan de pedirle datos, se cierra solo.
public static class BoardFans
{
    public const string Service = "NitroSweepSensores", Map = @"Global\NitroSweepVentiladores";
    [StructLayout(LayoutKind.Sequential)] private struct Status { public int Kind, State, Controls, Exit, Specific, Check, Wait; }
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)] private static extern IntPtr OpenSCManagerW(string machine, string database, int access);
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)] private static extern IntPtr OpenServiceW(IntPtr manager, string name, int access);
    [DllImport("advapi32.dll", SetLastError = true)] private static extern bool ControlService(IntPtr service, int code, out Status status);
    [DllImport("advapi32.dll", SetLastError = true)] private static extern bool StartServiceW(IntPtr service, int count, IntPtr arguments);
    [DllImport("advapi32.dll")] private static extern bool CloseServiceHandle(IntPtr handle);

    // Avisa que alguien está mirando, y si el servicio está cerrado lo abre. Falso: no está instalado.
    public static bool Wake()
    {
        IntPtr manager = OpenSCManagerW(null, null, 1); if (manager == IntPtr.Zero) return false;
        try
        {
            IntPtr service = OpenServiceW(manager, Service, 0x100 | 0x10 | 4); if (service == IntPtr.Zero) return false;
            try { Status status; if (!ControlService(service, 128, out status) && Marshal.GetLastWin32Error() == 1062) StartServiceW(service, 0, IntPtr.Zero); return true; }
            finally { CloseServiceHandle(service); }
        }
        finally { CloseServiceHandle(manager); }
    }

    // Los que se pueden manejar, según la última lectura. Version: 0, no se leyó; 1, el lector que solo leía; 2, el que también las cambia.
    public static volatile FanKnob[] Knobs = new FanKnob[0]; public static volatile int Version; public static volatile bool Stuck;

    // Le manda órdenes al servicio, en orden: 129 y siguientes eligen el ventilador; 150 a 250, su velocidad; 251, automático. Él tiene sus propios límites.
    public static bool Send(int[] orders)
    {
        IntPtr manager = OpenSCManagerW(null, null, 1); if (manager == IntPtr.Zero) return false;
        try
        {
            IntPtr service = OpenServiceW(manager, Service, 0x100); if (service == IntPtr.Zero) return false;
            try { Status status; foreach (int order in orders) if (!ControlService(service, order, out status)) return false; return true; }
            finally { CloseServiceHandle(service); }
        }
        finally { CloseServiceHandle(manager); }
    }

    // Null: todavía no hay nada para leer. heat: la temperatura del procesador, o cero.
    public static List<PcFan> Read(string map, out double heat)
    {
        heat = 0;
        try
        {
            using (var shared = MemoryMappedFile.OpenExisting(map, MemoryMappedFileRights.Read)) using (var view = shared.CreateViewAccessor(0, 8192, MemoryMappedFileAccess.Read))
                for (int i = 0; i < 20; i++)
                {
                    int turn = view.ReadInt32(0); if (turn == 0 || turn % 2 != 0) { Thread.Sleep(1); continue; }
                    int length = view.ReadInt32(4); if (length < 0 || length > 8184) return null;
                    var text = new byte[length]; view.ReadArray(8, text, 0, length); Thread.MemoryBarrier();
                    if (view.ReadInt32(0) == turn) return Parse(System.Text.Encoding.UTF8.GetString(text), out heat);
                }
        }
        catch (Exception) { }
        return null;
    }

    public static List<PcFan> Parse(string text, out double heat)
    {
        heat = 0;
        var found = new List<PcFan>(); string[] lines = text.Split('\n'); if (lines[0] != "ventiladores 1") return null;
        var knobs = new List<FanKnob>(); var places = new Dictionary<int, PcFan>(); int place = -1, version = 1; bool stuck = false;
        for (int i = 1; i < lines.Length; i++)
        {
            string[] part = lines[i].Split('\t'); double rpm; if (part[0] == "v") place++;
            if (part[0] == "m" && part.Length == 4) { int.TryParse(part[1], out version); stuck = part[2] == "1"; continue; }
            if (part[0] == "c" && part.Length == 7)
            {
                int index, where, wanted, floor; if (!int.TryParse(part[1], out index) || !int.TryParse(part[3], out where) || !int.TryParse(part[4], out wanted) || !int.TryParse(part[5], out floor) || index < 0 || index > 15 || wanted < -1 || wanted > 100 || floor < 0 || floor > 100) continue;
                knobs.Add(new FanKnob { Index = index, Kind = part[2], Place = where, Wanted = wanted, Floor = floor, Hot = part[6] == "1" }); continue;
            }
            if (part.Length != 3 || !double.TryParse(part[2], System.Globalization.NumberStyles.Integer, System.Globalization.CultureInfo.InvariantCulture, out rpm) || rpm < 0 || rpm > 30000) continue;
            if (part[0] == "t") { if (rpm < 130) heat = rpm; continue; }
            string name = Title(part[1]); int same = 1; while (found.Exists(f => f.Name == (same == 1 ? name : name + " (" + same + ")"))) same++;
            var fan = new PcFan { Name = same == 1 ? name : name + " (" + same + ")", Rpm = rpm, Board = true, Cooler = IsCooler(part[1]) }; found.Add(fan); places[place] = fan;
        }
        foreach (var knob in knobs) { PcFan fan; if (!knob.Video && places.TryGetValue(knob.Place, out fan)) { fan.Knob = knob; knob.Rpm = fan.Rpm; } }
        Knobs = knobs.ToArray(); Version = version; Stuck = stuck;
        return found;
    }

    // El que enfría el procesador: su ventilador o la bomba.
    private static bool IsCooler(string name) { string low = name.ToLowerInvariant(); return low.Contains("cpu") || low.Contains("pump") || low.Contains("aio") || low.Contains("water"); }

    // Los nombres vienen en inglés y según la placa: «CPU Fan», «System Fan #1», «Pump Fan».
    public static string Title(string name)
    {
        string low = name.ToLowerInvariant(), number = System.Text.RegularExpressions.Regex.Match(name, @"\d+(?!.*\d)").Value, title;
        if (low.Contains("pump") || low.Contains("aio") || low.Contains("water")) title = "Bomba de agua";
        else if (low.Contains("cpu")) { title = "Procesador"; if (number == "" && (low.Contains("opt") || low.Contains("aux"))) number = "2"; }
        else if (low.Contains("chipset") || low.Contains("pch")) title = "Chipset";
        else if (low.Contains("system") || low.Contains("chassis") || low.Contains("case") || low.Contains("sys")) title = "Gabinete";
        else if (low.Contains("power") || low.Contains("psu")) title = "Fuente";
        else if (System.Text.RegularExpressions.Regex.IsMatch(low, @"^(aux\w* )?fan( #?\d+)?$")) title = "Ventilador";
        else return name;
        return (Idioma.T(title) + " " + number).Trim();
    }
}

// Si lo que enfría el procesador hace su trabajo. Se mira el resultado, que es la temperatura para lo que está trabajando, y las vueltas del ventilador o de la bomba.
public static class Cooling
{
    // heat y load: promedio de los últimos segundos; en negativo, no se sabe. rpm: el que más gira de los que enfrían el procesador; -1, no se sabe.
    // stopped: giraba y ahora marca cero. Devuelve Bien, Revisar, Problema o Nada.
    public static string Judge(double heat, double load, double rpm, bool stopped)
    {
        if (stopped) return "Problema";
        if (heat <= 0) return "Nada";
        // Muchos procesadores llegan a 90 o 95 grados a pleno y es normal. Así de caliente sin trabajar, no.
        if (heat >= 97 || heat >= 85 && load < 40) return "Problema";
        if (heat >= 90 || heat >= 72 && load < 20) return "Revisar";
        return "Bien";
    }
}

public sealed class PerfMonitor : IDisposable
{
    public const int Length = 60;
    [StructLayout(LayoutKind.Sequential)] private struct Core { public long Idle, Kernel, User, Dpc, Interrupt; public uint Count; }
    [DllImport("ntdll.dll")] private static extern int NtQuerySystemInformation(int kind, [Out] Core[] data, int size, out int needed);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] private static extern Microsoft.Win32.SafeHandles.SafeFileHandle CreateFileW(string name, uint access, uint share, IntPtr security, uint mode, uint flags, IntPtr template);
    [DllImport("kernel32.dll", SetLastError = true)] private static extern bool DeviceIoControl(Microsoft.Win32.SafeHandles.SafeFileHandle file, uint code, IntPtr input, int inputSize, [Out] byte[] output, int outputSize, out int got, IntPtr overlapped);

    private readonly object work = new object(), gate = new object(); private readonly System.Threading.Timer timer; private volatile bool on; private Sensors sensors;
    private readonly Dictionary<string, List<double>> history = new Dictionary<string, List<double>>(); private Dictionary<string, double> last = new Dictionary<string, double>();
    private double[] cores = new double[0]; private PerfProgram[] programs = new PerfProgram[0]; private string network = ""; private int count; private long lastTime = -1;
    private readonly Stopwatch watch = Stopwatch.StartNew();

    // De quién se mira el detalle: la placa de video por programa cuesta más y se lee solo si hace falta.
    public volatile string Focus = "cpu";
    public int Count { get { lock (gate) return count; } }
    public bool Running { get { return on; } }
    public string Network { get { lock (gate) return network; } }

    // ---- Ventiladores
    private PcFan[] fans = new PcFan[0]; private bool reader, readerReady; private int wake; private readonly HashSet<string> seen = new HashSet<string>();
    public PcFan[] Fans { get { lock (gate) return fans; } }
    // El lector de la placa madre: si está instalado y si ya contestó.
    public bool Reader { get { return reader; } }
    public bool ReaderReady { get { return readerReady; } }

    // ---- Refrigeración del procesador
    private readonly Queue<double> heats = new Queue<double>(), loads = new Queue<double>(); private int still; private string cooling = "Midiendo"; private double coolHeat = -1, coolLoad = -1, coolRpm = -1;
    public string CoolingState { get { lock (gate) return cooling; } }
    public double CoolingHeat { get { lock (gate) return coolHeat; } }
    public double CoolingLoad { get { lock (gate) return coolLoad; } }
    public double CoolingRpm { get { lock (gate) return coolRpm; } }
    private static double Mean(Queue<double> all) { double sum = 0; foreach (double one in all) sum += one; return all.Count == 0 ? -1 : sum / all.Count; }

    private void JudgeCooling(Dictionary<string, double> data, List<PcFan> board)
    {
        double heat, rpm = -1; bool was = false;
        if (data.TryGetValue("cpu-temp", out heat)) { heats.Enqueue(heat); while (heats.Count > 5) heats.Dequeue(); } else heats.Clear();
        // El calor tarda en irse: el uso se promedia por más tiempo, para no culpar a la refrigeración de lo que se acaba de cerrar.
        loads.Enqueue(data["cpu-uso"]); while (loads.Count > 30) loads.Dequeue();
        if (board != null) foreach (var fan in board) if (fan.Cooler) { rpm = Math.Max(rpm, fan.Rpm); was |= seen.Contains(fan.Name); }
        // Una lectura suelta en cero puede ser un error del chip: hacen falta cuatro seguidas.
        still = rpm == 0 && was ? still + 1 : 0;
        lock (gate) { coolHeat = Mean(heats); coolLoad = Mean(loads); coolRpm = rpm; cooling = loads.Count < 5 ? "Midiendo" : Cooling.Judge(coolHeat, coolLoad, rpm, still >= 4); }
    }

    // Un conector de la placa madre que marca cero y nunca se vio girar no tiene un ventilador: no se muestra. Si se suma uno, aparece solo.
    public static PcFan[] Sort(List<PcFan> board, List<PcFan> card, HashSet<string> seen)
    {
        var shown = new List<PcFan>();
        if (board != null) foreach (var fan in board) { if (fan.Spinning) seen.Add(fan.Name); if (seen.Contains(fan.Name)) shown.Add(fan); }
        shown.AddRange(card); return shown.ToArray();
    }

    // Los de la placa de video los nombra la app y los maneja el servicio: van en el mismo orden. Si no son los mismos, no se unen.
    public static void Join(List<PcFan> card, FanKnob[] knobs)
    {
        var own = Array.FindAll(knobs, k => k.Video); if (own.Length != card.Count) return;
        for (int i = 0; i < own.Length; i++) { card[i].Knob = own[i]; own[i].Rpm = card[i].Rpm; }
    }

    private void ReadFans(Dictionary<string, double> data)
    {
        // Se le avisa cada cinco lecturas; él espera veinte segundos.
        if (wake++ % 5 == 0) reader = BoardFans.Wake();
        double heat = 0; var board = reader ? BoardFans.Read(BoardFans.Map, out heat) : null; if (heat > 0 && !data.ContainsKey("cpu-temp")) data["cpu-temp"] = heat; var card = sensors.CardFans(); if (board != null) Join(card, BoardFans.Knobs); PcFan[] all = Sort(board, card, seen); double most = -1, percent = -1;
        foreach (var fan in all) { most = Math.Max(most, fan.Rpm); percent = Math.Max(percent, fan.Percent); }
        if (most >= 0) data["vent-rpm"] = most; else if (percent >= 0) data["vent-por"] = percent;
        lock (gate) { fans = all; readerReady = board != null; }
        JudgeCooling(data, board);
    }
    public Dictionary<string, double> Last { get { lock (gate) return new Dictionary<string, double>(last); } }
    public double[] Cores { get { lock (gate) return (double[])cores.Clone(); } }
    public double[] Series(string id) { lock (gate) { List<double> list; return history.TryGetValue(id, out list) ? list.ToArray() : new double[0]; } }

    public PerfMonitor() { timer = new System.Threading.Timer(delegate { Tick(); }, null, Timeout.Infinite, Timeout.Infinite); }

    public void Start() { if (on) return; on = true; timer.Change(0, 1000); }
    public void Stop()
    {
        if (!on) return; on = false; timer.Change(Timeout.Infinite, Timeout.Infinite);
        // Si está midiendo, se suelta todo cuando termina: la ventana no espera.
        ThreadPool.QueueUserWorkItem(delegate { lock (work) if (!on) Release(); });
    }
    public void Dispose() { Stop(); timer.Dispose(); }

    private void Release()
    {
        if (sensors != null) { sensors.Dispose(); sensors = null; }
        if (disks != null) foreach (var disk in disks) disk.File.Dispose(); disks = null; cards = null; oldCores = null; oldUse = null; engines = null;
    }

    private void Tick()
    {
        if (!Monitor.TryEnter(work)) return;
        try { if (on) Measure(); } catch (Exception) { } finally { Monitor.Exit(work); }
    }

    private void Measure()
    {
        bool first = sensors == null; if (first) { sensors = new Sensors(); OpenDisks(); }
        var data = sensors.Read(null); double[] load = ReadCores(); ReadDisks(data); string net = ReadNetwork(data); ReadFans(data);
        // La primera lectura no tiene con qué compararse: el uso saldría inventado.
        if (first) { ReadPrograms(); return; }
        PerfProgram[] use = ReadPrograms();
        lock (gate)
        {
            long now = watch.ElapsedMilliseconds; if (lastTime >= 0 && now - lastTime > 5000) history.Clear(); lastTime = now;
            foreach (string id in new[] { "cpu-uso", "ram-uso", "gpu-uso", "disco-uso", "red-baja", "red-sube", "vent-rpm", "vent-por" }) { double value; if (data.TryGetValue(id, out value)) Push(id, value); }
            last = data; cores = load; network = net; if (use != null) programs = use; count++;
        }
    }

    private void Push(string id, double value)
    {
        List<double> list; if (!history.TryGetValue(id, out list)) history[id] = list = new List<double>();
        list.Add(value); if (list.Count > Length + 1) list.RemoveAt(0);
    }

    // ---- Núcleos
    private Core[] oldCores;
    private double[] ReadCores()
    {
        var now = new Core[Environment.ProcessorCount]; int needed; var load = new double[now.Length];
        if (NtQuerySystemInformation(8, now, now.Length * Marshal.SizeOf(typeof(Core)), out needed) != 0) return new double[0];
        if (oldCores != null) for (int i = 0; i < now.Length; i++) { long all = now[i].Kernel + now[i].User - oldCores[i].Kernel - oldCores[i].User; load[i] = all <= 0 ? 0 : Math.Max(0, Math.Min(100, 100 - 100.0 * (now[i].Idle - oldCores[i].Idle) / all)); }
        oldCores = now; return load;
    }

    // ---- Discos
    private sealed class Disk { public Microsoft.Win32.SafeHandles.SafeFileHandle File; public long Read, Written, Idle, Time; public bool Known; }
    private List<Disk> disks;
    private void OpenDisks()
    {
        disks = new List<Disk>();
        for (int i = 0; i < 16; i++) { var file = CreateFileW(@"\\.\PhysicalDrive" + i, 0, 3, IntPtr.Zero, 3, 0, IntPtr.Zero); if (file.IsInvalid) file.Dispose(); else disks.Add(new Disk { File = file }); }
    }

    // El que más trabaja, como en el Administrador de tareas, y lo que leen y escriben entre todos.
    private void ReadDisks(Dictionary<string, double> data)
    {
        double most = 0, read = 0, written = 0; bool any = false; var raw = new byte[88];
        foreach (var disk in disks)
        {
            int got; if (!DeviceIoControl(disk.File, 0x70020, IntPtr.Zero, 0, raw, raw.Length, out got, IntPtr.Zero) || got < 64) continue;
            long r = BitConverter.ToInt64(raw, 0), w = BitConverter.ToInt64(raw, 8), idle = BitConverter.ToInt64(raw, 32), time = BitConverter.ToInt64(raw, 56), spent = time - disk.Time;
            if (disk.Known && spent > 0) { any = true; most = Math.Max(most, 100 - 100.0 * (idle - disk.Idle) / spent); read += Math.Max(0, r - disk.Read) * 1e7 / spent; written += Math.Max(0, w - disk.Written) * 1e7 / spent; }
            disk.Read = r; disk.Written = w; disk.Idle = idle; disk.Time = time; disk.Known = true;
        }
        if (any) { data["disco-uso"] = Math.Max(0, Math.Min(100, most)); data["disco-lee"] = read; data["disco-escribe"] = written; }
    }

    // ---- Red
    private sealed class Card { public NetworkInterface Item; public long In, Out; }
    private List<Card> cards; private long cardsTime, netTime;
    // La conexión que más mueve: sumar todas contaría dos veces lo que pasa por una VPN o una máquina virtual.
    private string ReadNetwork(Dictionary<string, double> data)
    {
        long now = watch.ElapsedMilliseconds; string name = "";
        if (cards == null || now - cardsTime > 15000)
        {
            var old = cards; cards = new List<Card>(); cardsTime = now;
            foreach (var item in NetworkInterface.GetAllNetworkInterfaces())
            {
                if (item.OperationalStatus != OperationalStatus.Up || item.NetworkInterfaceType == NetworkInterfaceType.Loopback || item.NetworkInterfaceType == NetworkInterfaceType.Tunnel) continue;
                var kept = old == null ? null : old.Find(c => c.Item.Id == item.Id); cards.Add(new Card { Item = item, In = kept == null ? -1 : kept.In, Out = kept == null ? -1 : kept.Out });
            }
        }
        double seconds = (now - netTime) / 1000.0, most = -1, down = 0, up = 0; netTime = now;
        foreach (var card in cards)
        {
            IPv4InterfaceStatistics s; try { s = card.Item.GetIPv4Statistics(); } catch (NetworkInformationException) { continue; }
            long i = s.BytesReceived, o = s.BytesSent;
            if (card.In >= 0 && seconds > 0) { double a = Math.Max(0, i - card.In) / seconds, b = Math.Max(0, o - card.Out) / seconds; if (a + b > most) { most = a + b; down = a; up = b; name = card.Item.Name; } }
            card.In = i; card.Out = o;
        }
        if (most >= 0) { data["red-baja"] = down; data["red-sube"] = up; }
        return name;
    }

    // ---- Programas
    private Dictionary<int, ProgramUse> oldUse; private long useTime; private readonly Dictionary<string, string> titles = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
    private Dictionary<string, CounterSample> engines; private bool noEngines, cardShown;

    private PerfProgram[] ReadPrograms()
    {
        long now = watch.ElapsedMilliseconds; bool waiting = engines == null; var gpu = Focus == "gpu" ? ReadEngines() : null; if (gpu == null) engines = null;
        // Cada dos segundos, y apenas hay con qué comparar la placa.
        if (oldUse != null && now - useTime < 1900 && !(gpu != null && !waiting && !cardShown)) return null;
        cardShown = gpu != null && !waiting; var use = ProgramUse.All(); PerfProgram[] made = null;
        if (oldUse != null) made = Compare(oldUse, use, (now - useTime) / 1000.0, Environment.ProcessorCount, gpu);
        oldUse = use; useTime = now;
        if (made != null) foreach (var program in made) program.Title = TitleOf(program.Name, use);
        return made;
    }

    // Junta los procesos de cada programa. Un número repetido con otra hora de inicio es otro proceso.
    public static PerfProgram[] Compare(Dictionary<int, ProgramUse> before, Dictionary<int, ProgramUse> after, double seconds, int processors, Dictionary<int, double> gpu)
    {
        var found = new Dictionary<string, PerfProgram>(StringComparer.OrdinalIgnoreCase);
        foreach (var use in after.Values)
        {
            if (use.Name == "Memory Compression" || use.Name == "Registry") continue;
            PerfProgram program; if (!found.TryGetValue(use.Name, out program)) found[use.Name] = program = new PerfProgram { Name = use.Name, Title = use.Name };
            program.Count++; program.Memory += use.InUse > 0 ? use.InUse : use.Memory; double card; if (gpu != null && gpu.TryGetValue(use.Id, out card)) program.Gpu += card;
            ProgramUse old; if (seconds <= 0 || !before.TryGetValue(use.Id, out old) || old.Started != use.Started) continue;
            program.Cpu += 100 * Math.Max(0, use.Seconds - old.Seconds) / seconds / processors;
            program.Disk += Math.Max(0, use.Read + use.Written - old.Read - old.Written) / seconds;
        }
        foreach (var program in found.Values) { program.Cpu = Math.Min(100, program.Cpu); program.Gpu = Math.Min(100, program.Gpu); }
        var list = new PerfProgram[found.Count]; found.Values.CopyTo(list, 0); return list;
    }

    private string TitleOf(string name, Dictionary<int, ProgramUse> all)
    {
        string title; if (titles.TryGetValue(name, out title)) return title;
        title = name;
        if (name == "svchost") title = Idioma.T("Servicios de Windows"); else if (name == "dwm") title = Idioma.T("Ventanas de Windows"); else if (name == "csrss") title = "Windows";
        else foreach (var use in all.Values)
            if (use.Name == name)
            {
                string path = GameBooster.PathOf(use.Id); if (path == "") break;
                try { string text = (FileVersionInfo.GetVersionInfo(path).FileDescription ?? "").Trim(); if (text != "") title = text; } catch (Exception) { } break;
            }
        titles[name] = title; return title;
    }

    // Lo que cada proceso le pide a la placa de video: su motor más ocupado.
    private Dictionary<int, double> ReadEngines()
    {
        if (noEngines) return null;
        try { return ReadEngines(ref engines); } catch (Exception) { noEngines = true; return null; }
    }

    internal static Dictionary<int, double> ReadEngines(ref Dictionary<string, CounterSample> engines)
    {
            var next = new Dictionary<string, CounterSample>(); var used = new Dictionary<int, double>();
            foreach (System.Collections.DictionaryEntry entry in new PerformanceCounterCategory("GPU Engine").ReadCategory()["Utilization Percentage"])
            {
                string name = (string)entry.Key; int end, id; if (!name.StartsWith("pid_") || (end = name.IndexOf('_', 4)) < 0 || !int.TryParse(name.Substring(4, end - 4), out id)) continue;
                var sample = ((InstanceData)entry.Value).Sample; next[name] = sample; CounterSample old; if (engines == null || !engines.TryGetValue(name, out old)) continue;
                double most; used.TryGetValue(id, out most); used[id] = Math.Max(most, CounterSample.Calculate(old, sample));
            }
            engines = next; return used;
    }

    // Los que más usan esa pieza, de mayor a menor. Lo que no llega a verse no figura.
    public PerfProgram[] Top(string id, int most) { PerfProgram[] all; lock (gate) all = programs; return Pick(all, id, most); }
    public static double Value(PerfProgram program, string id) { return id == "ram" ? program.Memory : id == "gpu" ? program.Gpu : id == "disco" ? program.Disk : program.Cpu; }
    public static PerfProgram[] Pick(PerfProgram[] all, string id, int most)
    {
        double least = id == "ram" ? 1048576 : id == "disco" ? 10240 : 0.05; var list = new List<PerfProgram>();
        foreach (var program in all) if (Value(program, id) >= least) list.Add(program);
        list.Sort((a, b) => { int order = Value(b, id).CompareTo(Value(a, id)); return order != 0 ? order : string.CompareOrdinal(a.Name, b.Name); });
        if (list.Count > most) list.RemoveRange(most, list.Count - most); return list.ToArray();
    }

    // ---- Cómo se leen los números
    public static string Bits(double bytes) { double bits = bytes * 8; return bits >= 999500000 ? (bits / 1e9).ToString("0.0") + " Gb/s" : bits >= 99950000 ? (bits / 1e6).ToString("0") + " Mb/s" : bits >= 100000 ? (bits / 1e6).ToString("0.0") + " Mb/s" : (bits / 1000).ToString("0") + " kb/s"; }
    public static string Bytes(double bytes) { return bytes >= 1073741824 ? (bytes / 1073741824).ToString("0.0") + " GB/s" : bytes >= 104857600 ? (bytes / 1048576).ToString("0") + " MB/s" : bytes >= 104857.6 ? (bytes / 1048576).ToString("0.0") + " MB/s" : (bytes / 1024).ToString("0") + " KB/s"; }

    // Tope redondo para el gráfico de red, en bytes: 1, 2 o 5 por una potencia de diez, en Mb/s.
    public static double Ceiling(double[] first, double[] second)
    {
        double most = 0; foreach (double v in first) most = Math.Max(most, v); foreach (double v in second) most = Math.Max(most, v);
        double wanted = Math.Max(1, most * 8 / 1e6 * 1.1), power = Math.Pow(10, Math.Floor(Math.Log10(wanted)));
        foreach (double nice in new double[] { 1, 2, 5, 10 }) if (wanted <= nice * power * 1.0000001) return nice * power * 1e6 / 8;
        return 10 * power * 1e6 / 8;
    }
}

// Un programa abierto ahora, con todos sus procesos juntos, como en el Administrador de tareas.
public sealed class LiveProgram
{
    public string Name = "", Title = "", File = "", Icon = "";
    // Abierto: tiene una ventana. Fondo: trabaja sin ventana. Windows: es del sistema.
    public string Kind = "Fondo";
    public int Count; public long Memory; public double Cpu, Disk, Gpu;
    // De tu sesión. Si no, es un servicio: no se puede dormir.
    public bool Mine;
}

// Qué está trabajando en la PC. Todo se lee sin permisos: una lectura cuesta unos milisegundos y no abre los programas.
public static class ProcessBoard
{
    [StructLayout(LayoutKind.Sequential)] private struct Box { public int Left, Top, Right, Bottom; }
    private delegate bool Found(IntPtr window, IntPtr data);
    [DllImport("user32.dll")] private static extern bool EnumWindows(Found action, IntPtr data);
    [DllImport("user32.dll")] private static extern bool EnumChildWindows(IntPtr parent, Found action, IntPtr data);
    [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr window);
    [DllImport("user32.dll")] private static extern int GetWindowTextLengthW(IntPtr window);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern int GetClassNameW(IntPtr window, System.Text.StringBuilder text, int size);
    [DllImport("user32.dll")] private static extern IntPtr GetWindow(IntPtr window, int kind);
    [DllImport("user32.dll")] private static extern int GetWindowLongW(IntPtr window, int index);
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr window, out int id);
    [DllImport("dwmapi.dll")] private static extern int DwmGetWindowAttribute(IntPtr window, int kind, out int value, int size);

    // Los que tienen una ventana de las que salen en la barra de tareas, aunque esté minimizada.
    public static HashSet<int> WithWindow()
    {
        var ids = new HashSet<int>();
        EnumWindows(delegate(IntPtr window, IntPtr data)
        {
            if (!IsWindowVisible(window) || GetWindowTextLengthW(window) == 0) return true;
            int style = GetWindowLongW(window, -20), cloaked, id;
            // Ni ventanas de herramientas ni diálogos de otra, salvo las que piden estar en la barra.
            if ((style & 0x40000) == 0 && ((style & 0x80) != 0 || GetWindow(window, 4) != IntPtr.Zero)) return true;
            if (DwmGetWindowAttribute(window, 14, out cloaked, 4) == 0 && cloaked != 0) return true;
            var kind = new System.Text.StringBuilder(64); GetClassNameW(window, kind, 64); string name = kind.ToString();
            if (name == "Progman" || name == "WorkerW") return true;
            GetWindowThreadProcessId(window, out id);
            // Las apps de la Tienda muestran su ventana dentro de una de Windows.
            if (name == "ApplicationFrameWindow") { int inside = 0; EnumChildWindows(window, delegate(IntPtr child, IntPtr more) { int own; GetWindowThreadProcessId(child, out own); if (own == id) return true; inside = own; return false; }, IntPtr.Zero); if (inside == 0) return true; id = inside; }
            ids.Add(id); return true;
        }, IntPtr.Zero);
        return ids;
    }

    private sealed class About { public string File, Title, Icon; public DateTime When; }
    private static readonly Dictionary<string, About> known = new Dictionary<string, About>(StringComparer.OrdinalIgnoreCase);
    private static readonly string windows = Environment.GetFolderPath(Environment.SpecialFolder.Windows).TrimEnd('\\') + "\\";
    // Para lo que no trae dibujo propio: el de los servicios de Windows y el de un programa cualquiera.
    public static readonly string ServiceIcon = windows + @"System32\shell32.dll|71", PlainIcon = windows + @"System32\imageres.dll|11";

    // Dónde buscar el dibujo de un programa, del mejor al peor.
    public static string IconOf(string file)
    {
        if (string.IsNullOrEmpty(file)) return PlainIcon;
        string store = StoreIcon(file), rest = file.StartsWith(windows, StringComparison.OrdinalIgnoreCase) ? ServiceIcon : PlainIcon;
        return (store.Length > 0 ? store + "\n" : "") + file + "|0\n" + rest;
    }

    // Las apps de la Tienda guardan su dibujo aparte: C:\Program Files\WindowsApps\Nombre_versión_x64__editor\…
    private static string StoreIcon(string file)
    {
        var place = System.Text.RegularExpressions.Regex.Match(file, @"^(.*\\(?:WindowsApps|SystemApps)\\(([^\\_]+)_(?:[^\\]*_)?([0-9a-z]{13})))\\(.+)$", System.Text.RegularExpressions.RegexOptions.IgnoreCase);
        if (!place.Success) return "";
        try
        {
            string text = System.IO.File.ReadAllText(place.Groups[1].Value + @"\AppxManifest.xml"), first = "", own = System.IO.Path.GetFileName(file);
            foreach (System.Text.RegularExpressions.Match app in System.Text.RegularExpressions.Regex.Matches(text, @"<Application\s[^>]*>"))
            {
                var id = System.Text.RegularExpressions.Regex.Match(app.Value, "\\sId=\"([^\"]+)\""); if (!id.Success) continue;
                if (first.Length == 0) first = id.Groups[1].Value;
                if (app.Value.IndexOf("\\" + own + "\"", StringComparison.OrdinalIgnoreCase) >= 0 || app.Value.IndexOf("\"" + own + "\"", StringComparison.OrdinalIgnoreCase) >= 0) { first = id.Groups[1].Value; break; }
            }
            return first.Length == 0 ? "" : @"shell:AppsFolder\" + place.Groups[3].Value + "_" + place.Groups[4].Value + "!" + first;
        }
        catch (Exception) { return ""; }
    }

    private static About Describe(string name, int id)
    {
        About about;
        lock (known) if (known.TryGetValue(name, out about) && (DateTime.UtcNow - about.When).TotalMinutes < 30) return about;
        string file = GameBooster.FileOf(id), title = "";
        if (name.Equals("svchost", StringComparison.OrdinalIgnoreCase)) title = "Servicios de Windows";
        else if (name.Equals("dwm", StringComparison.OrdinalIgnoreCase)) title = "Ventanas de Windows";
        else if (file.Length > 0) try { title = (FileVersionInfo.GetVersionInfo(file).FileDescription ?? "").Trim(); } catch (Exception) { }
        // Hay quien publica su programa sin completar la descripción.
        if (title.Length == 0 || title.StartsWith("TODO", StringComparison.Ordinal) || title.IndexOf('<') >= 0) title = name;
        about = new About { File = file, Title = title, Icon = IconOf(file), When = DateTime.UtcNow };
        lock (known) { if (known.Count > 600) known.Clear(); known[name] = about; }
        return about;
    }

    private static readonly object gate = new object();
    private static Dictionary<int, ProgramUse> before; private static DateTime beforeAt = DateTime.MinValue;
    private static LiveProgram[] last = new LiveProgram[0]; private static int busy, turn;

    // La última lectura, y cuántas van: así la página sabe si hay algo nuevo.
    public static LiveProgram[] Last { get { lock (gate) return last; } }
    public static int Turn { get { return turn; } }
    // Segundos desde la última lectura.
    public static double Age { get { lock (gate) return beforeAt == DateTime.MinValue ? double.MaxValue : (DateTime.UtcNow - beforeAt).TotalSeconds; } }

    // Mide aparte, sin hacer esperar a la ventana.
    public static void RefreshAsync()
    {
        if (Interlocked.Exchange(ref busy, 1) == 1) return;
        ThreadPool.QueueUserWorkItem(delegate { try { Refresh(); } catch (Exception) { } finally { Interlocked.Exchange(ref busy, 0); } });
    }

    // Compara con la lectura anterior. Si es vieja, saca dos seguidas: el uso es de ahora, no del último rato.
    public static LiveProgram[] Refresh()
    {
        Dictionary<int, ProgramUse> old; DateTime at;
        lock (gate) { old = before; at = beforeAt; }
        if (old == null || (DateTime.UtcNow - at).TotalSeconds > 30) { old = ProgramUse.All(); at = DateTime.UtcNow; Thread.Sleep(1000); }
        var now = ProgramUse.All(); DateTime time = DateTime.UtcNow;
        var made = Group(old, now, (time - at).TotalSeconds, null, WithWindow());
        lock (gate) { before = now; beforeAt = time; last = made; }
        Interlocked.Increment(ref turn); return made;
    }

    // Durante esos segundos, con la placa de video si se pide. Hace esperar: va en una tarea aparte.
    public static LiveProgram[] Measure(int milliseconds, bool video)
    {
        Dictionary<string, CounterSample> engines = null;
        if (video) try { PerfMonitor.ReadEngines(ref engines); } catch (Exception) { video = false; }
        var clock = Stopwatch.StartNew(); var old = ProgramUse.All(); Thread.Sleep(milliseconds);
        var now = ProgramUse.All(); double seconds = clock.Elapsed.TotalSeconds; Dictionary<int, double> used = null;
        if (video) try { used = PerfMonitor.ReadEngines(ref engines); } catch (Exception) { }
        return Group(old, now, seconds, used, WithWindow());
    }

    public static LiveProgram[] Group(Dictionary<int, ProgramUse> old, Dictionary<int, ProgramUse> now, double seconds, Dictionary<int, double> video, HashSet<int> open)
    {
        var first = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase); var shown = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var mine = new HashSet<string>(StringComparer.OrdinalIgnoreCase); int session; using (var me = Process.GetCurrentProcess()) session = me.SessionId;
        foreach (var use in now.Values) { if (use.Session == session && mine.Add(use.Name) || !first.ContainsKey(use.Name)) first[use.Name] = use.Id; if (open.Contains(use.Id)) shown.Add(use.Name); }
        var list = new List<LiveProgram>();
        foreach (var use in PerfMonitor.Compare(old, now, seconds, Environment.ProcessorCount, video))
        {
            if (use.Name.Length == 0) continue;
            var about = Describe(use.Name, first[use.Name]);
            bool system = about.File.Length == 0 || about.File.StartsWith(windows, StringComparison.OrdinalIgnoreCase) || about.File.IndexOf(@"\Windows Defender\", StringComparison.OrdinalIgnoreCase) >= 0;
            list.Add(new LiveProgram { Name = use.Name, Title = about.Title, File = about.File, Icon = about.Icon, Mine = mine.Contains(use.Name), Kind = shown.Contains(use.Name) ? "Abierto" : system ? "Windows" : "Fondo",
                Count = use.Count, Memory = (long)use.Memory, Cpu = use.Cpu, Disk = use.Disk, Gpu = use.Gpu });
        }
        list.Sort(delegate(LiveProgram a, LiveProgram b) { int order = b.Memory.CompareTo(a.Memory); return order != 0 ? order : string.CompareOrdinal(a.Name, b.Name); });
        return list.ToArray();
    }

    // El programa que está adelante, si es pesado: usa un quinto del procesador, o 2 GB o más de memoria.
    public static string HeavyFront(LiveProgram[] all)
    {
        string path = GameBooster.Foreground().Path; if (path.Length == 0 || path.StartsWith(windows, StringComparison.OrdinalIgnoreCase)) return "";
        string name = System.IO.Path.GetFileNameWithoutExtension(path);
        foreach (var one in all) if (string.Equals(one.Name, name, StringComparison.OrdinalIgnoreCase)) return one.Cpu >= 20 || one.Memory >= 2147483648L ? one.Title : "";
        return "";
    }
}
