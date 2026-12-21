using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Threading;

// Mediciones de la página Diagnóstico. Todo con funciones públicas de Windows y sin permisos de administrador.

// Uso del procesador entre una llamada y la siguiente. Cada medidor lleva su propia cuenta.
public sealed class LoadMeter
{
    [DllImport("kernel32.dll")] private static extern bool GetSystemTimes(out long idle, out long kernel, out long user);
    private long lastIdle, lastTotal;

    public LoadMeter() { Cpu(); }

    public int Cpu()
    {
        long idle, kernel, user;
        if (!GetSystemTimes(out idle, out kernel, out user)) return 0;
        long total = kernel + user, spent = total - lastTotal, rest = idle - lastIdle;
        lastIdle = idle; lastTotal = total;
        return spent <= 0 ? 0 : (int)Math.Max(0, Math.Min(100, 100 - 100 * rest / spent));
    }
}

// Cuánto trabajó y leyó cada programa.
public sealed class ProgramUse
{
    public int Id; public string Name = "", Path = ""; public double Seconds; public long Read, Written, Other, Memory; public DateTime Started;

    [StructLayout(LayoutKind.Sequential)] private struct Io { public ulong ReadOps, WriteOps, OtherOps, ReadBytes, WriteBytes, OtherBytes; }
    [DllImport("kernel32.dll")] private static extern IntPtr OpenProcess(uint access, bool inherit, int id);
    [DllImport("kernel32.dll")] private static extern bool CloseHandle(IntPtr handle);
    [DllImport("kernel32.dll")] private static extern bool GetProcessTimes(IntPtr process, out long created, out long exited, out long kernel, out long user);
    [DllImport("kernel32.dll")] private static extern bool GetProcessIoCounters(IntPtr process, out Io counters);

    public static Dictionary<int, ProgramUse> All()
    {
        var found = new Dictionary<int, ProgramUse>();
        foreach (var process in Process.GetProcesses())
        {
            using (process)
            {
                try
                {
                    if (process.Id <= 4) continue;
                    var use = new ProgramUse { Id = process.Id, Name = process.ProcessName, Memory = process.PrivateMemorySize64 };
                    IntPtr handle = OpenProcess(0x1000, false, process.Id);
                    if (handle != IntPtr.Zero)
                    {
                        try
                        {
                            long born, gone, kernel, user; Io io;
                            if (GetProcessTimes(handle, out born, out gone, out kernel, out user)) { use.Seconds = (kernel + user) / 1e7; use.Started = DateTime.FromFileTime(born); }
                            if (GetProcessIoCounters(handle, out io)) { use.Read = (long)io.ReadBytes; use.Written = (long)io.WriteBytes; use.Other = (long)io.OtherBytes; }
                        }
                        finally { CloseHandle(handle); }
                    }
                    found[process.Id] = use;
                }
                catch { }
            }
        }
        return found;
    }
}

// Anota quién tenía la culpa cuando la PC se pone lenta. En reposo solo lee tres contadores cada diez segundos;
// recién si algo está al límite mira los programas, y lo anota si sigue igual diez segundos después.
public static class SlowWatch
{
    public sealed class Spike { public DateTime When; public string Kind, Name, Path; public int Value; public bool Front; }

    [StructLayout(LayoutKind.Sequential)]
    private struct MemoryStatus { public uint Length, Load; public ulong TotalPhys, AvailPhys, TotalPage, AvailPage, TotalVirtual, AvailVirtual, AvailExtended; }
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct DiskPerformance
    {
        public long BytesRead, BytesWritten, ReadTime, WriteTime, IdleTime;
        public uint ReadCount, WriteCount, QueueDepth, SplitCount; public long QueryTime; public uint StorageDeviceNumber;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 8)] public string Manager;
    }
    [DllImport("kernel32.dll")] private static extern bool GlobalMemoryStatusEx(ref MemoryStatus status);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] private static extern IntPtr CreateFile(string name, uint access, uint share, IntPtr security, uint mode, uint flags, IntPtr template);
    [DllImport("kernel32.dll")] private static extern bool DeviceIoControl(IntPtr device, uint code, IntPtr input, int inputSize, out DiskPerformance output, int outputSize, out int returned, IntPtr overlapped);
    [DllImport("kernel32.dll")] private static extern bool CloseHandle(IntPtr handle);

    private static readonly ConcurrentQueue<Spike> found = new ConcurrentQueue<Spike>();
    private static readonly Dictionary<string, long[]> disks = new Dictionary<string, long[]>();
    private static Timer timer; private static LoadMeter meter; private static int working;
    private static Dictionary<int, ProgramUse> before; private static DateTime beforeTime;

    public static bool Running { get { return timer != null; } }

    public static void Start()
    {
        if (timer != null) return;
        meter = new LoadMeter(); before = null; disks.Clear(); DiskBusy();
        timer = new Timer(delegate { if (Interlocked.Exchange(ref working, 1) == 1) return; try { Tick(); } catch { } finally { working = 0; } }, null, 10000, 10000);
    }

    public static void Stop() { var old = timer; timer = null; if (old != null) old.Dispose(); }

    public static Spike[] Take() { var list = new List<Spike>(); Spike one; while (found.TryDequeue(out one)) list.Add(one); return list.ToArray(); }

    public static int MemoryLoad() { var status = new MemoryStatus { Length = (uint)Marshal.SizeOf(typeof(MemoryStatus)) }; return GlobalMemoryStatusEx(ref status) ? (int)status.Load : 0; }

    // Cuánto del tiempo estuvo ocupado el disco más cargado desde la vez anterior.
    public static int DiskBusy()
    {
        int worst = 0;
        for (int number = 0; number < 8; number++)
        {
            string name = "\\\\.\\PhysicalDrive" + number;
            IntPtr handle = CreateFile(name, 0, 3, IntPtr.Zero, 3, 0, IntPtr.Zero);
            if (handle == new IntPtr(-1)) continue;
            try
            {
                DiskPerformance data; int size;
                if (!DeviceIoControl(handle, 0x70020, IntPtr.Zero, 0, out data, Marshal.SizeOf(typeof(DiskPerformance)), out size, IntPtr.Zero)) continue;
                long[] last;
                if (disks.TryGetValue(name, out last) && data.QueryTime > last[1])
                    worst = Math.Max(worst, (int)Math.Max(0, Math.Min(100, 100 - 100 * (data.IdleTime - last[0]) / (data.QueryTime - last[1]))));
                disks[name] = new[] { data.IdleTime, data.QueryTime };
            }
            finally { CloseHandle(handle); }
        }
        return worst;
    }

    private static void Tick()
    {
        int cpu = meter.Cpu(), disk = DiskBusy(), memory = MemoryLoad();
        bool slow = cpu >= 85 || disk >= 90 || memory >= 92;
        if (!slow) { before = null; return; }
        var now = ProgramUse.All(); DateTime time = DateTime.Now;
        if (before != null)
        {
            int front = GameBooster.Foreground().Id;
            foreach (var spike in Blame(before, now, (time - beforeTime).TotalSeconds, cpu, disk, memory, Environment.ProcessorCount, front)) { spike.When = time; found.Enqueue(spike); }
        }
        before = now; beforeTime = time;
    }

    private sealed class Group { public string Path = ""; public double Cpu; public long Bytes, Memory; public int Id; public double Top = -1; public bool Front; }

    // Compara dos fotos de los programas. Si ninguno explica buena parte de la carga, es trabajo del propio Windows.
    public static List<Spike> Blame(Dictionary<int, ProgramUse> old, Dictionary<int, ProgramUse> now, double seconds, int cpu, int disk, int memory, int cores, int front)
    {
        var groups = new Dictionary<string, Group>(StringComparer.OrdinalIgnoreCase);
        foreach (var use in now.Values)
        {
            Group group;
            if (!groups.TryGetValue(use.Name, out group)) groups[use.Name] = group = new Group();
            ProgramUse past; old.TryGetValue(use.Id, out past);
            if (past != null && past.Name != use.Name) past = null;
            double spent = Math.Max(0, use.Seconds - (past == null ? 0 : past.Seconds));
            group.Cpu += spent; group.Memory += use.Memory;
            group.Bytes += Math.Max(0, use.Read + use.Written - (past == null ? 0 : past.Read + past.Written));
            if (spent > group.Top) { group.Top = spent; group.Id = use.Id; }
            if (use.Id == front) group.Front = true;
        }
        var result = new List<Spike>();
        Action<string, int, Func<Group, double>, double> add = delegate(string kind, int value, Func<Group, double> weight, double least)
        {
            string best = null; double most = 0;
            foreach (var pair in groups) { double w = weight(pair.Value); if (w > most) { most = w; best = pair.Key; } }
            if (best == null || most < least) { result.Add(new Spike { Kind = kind, Name = "", Path = "", Value = value }); return; }
            var group = groups[best];
            result.Add(new Spike { Kind = kind, Name = best, Path = GameBooster.PathOf(group.Id), Value = value, Front = group.Front });
        };
        // Al menos un cuarto del procesador, 5 MB por segundo o 500 MB para señalar a alguien.
        if (cpu >= 85) add("Procesador", cpu, g => g.Cpu, 0.25 * seconds * cores);
        if (disk >= 90) add("Disco", disk, g => g.Bytes, 5e6 * seconds);
        if (memory >= 92) add("Memoria", memory, g => g.Memory, 5e8);
        return result;
    }
}

// Calor: temperatura de la placa de video (la misma que muestra el Administrador de tareas) y límite de velocidad del procesador.
public static class HeatProbe
{
    public sealed class Card { public string Name = ""; public double Celsius; public int Fan; }

    [StructLayout(LayoutKind.Sequential)] private struct Adapter { public uint Handle; public long Luid; public uint Sources; public int Present; }
    [StructLayout(LayoutKind.Sequential)] private struct Adapters { public uint Count; public IntPtr List; }
    [StructLayout(LayoutKind.Sequential)] private struct Query { public uint Handle; public int Kind; public IntPtr Data; public uint Size; }
    [StructLayout(LayoutKind.Sequential)]
    private struct Performance { public uint Index; public ulong MemoryFrequency, MaxMemory, MaxMemoryOC, MemoryBandwidth, PcieBandwidth; public uint Fan, Power, Temperature; public byte Override; }
    [StructLayout(LayoutKind.Sequential)] private struct Close { public uint Handle; }
    [StructLayout(LayoutKind.Sequential)] private struct Processor { public uint Number, MaxMhz, CurrentMhz, LimitMhz, MaxIdle, CurrentIdle; }
    [DllImport("gdi32.dll")] private static extern int D3DKMTEnumAdapters2(ref Adapters data);
    [DllImport("gdi32.dll")] private static extern int D3DKMTQueryAdapterInfo(ref Query data);
    [DllImport("gdi32.dll")] private static extern int D3DKMTCloseAdapter(ref Close data);
    [DllImport("powrprof.dll")] private static extern int CallNtPowerInformation(int level, IntPtr input, int inputSize, [Out] Processor[] output, int outputSize);

    public static Card[] Cards()
    {
        var cards = new List<Card>();
        var all = new Adapters();
        if (D3DKMTEnumAdapters2(ref all) != 0 || all.Count == 0) return cards.ToArray();
        int size = Marshal.SizeOf(typeof(Adapter));
        all.List = Marshal.AllocHGlobal(size * (int)all.Count);
        IntPtr buffer = Marshal.AllocHGlobal(4096);
        try
        {
            if (D3DKMTEnumAdapters2(ref all) != 0) return cards.ToArray();
            for (int i = 0; i < all.Count; i++)
            {
                var adapter = (Adapter)Marshal.PtrToStructure(new IntPtr(all.List.ToInt64() + i * size), typeof(Adapter));
                try
                {
                    int length = Marshal.SizeOf(typeof(Performance));
                    for (int k = 0; k < length; k++) Marshal.WriteByte(buffer, k, 0);
                    var query = new Query { Handle = adapter.Handle, Kind = 62, Data = buffer, Size = (uint)length };
                    if (D3DKMTQueryAdapterInfo(ref query) != 0) continue;
                    var data = (Performance)Marshal.PtrToStructure(buffer, typeof(Performance));
                    // Viene en décimas de grado. Las placas virtuales y algunas integradas no la informan.
                    if (data.Temperature < 100 || data.Temperature > 1300) continue;
                    cards.Add(new Card { Celsius = data.Temperature / 10.0, Fan = (int)data.Fan });
                }
                finally { var close = new Close { Handle = adapter.Handle }; D3DKMTCloseAdapter(ref close); }
            }
        }
        finally { Marshal.FreeHGlobal(all.List); Marshal.FreeHGlobal(buffer); }
        return cards.ToArray();
    }

    // 100 = Windows lo deja ir a toda su velocidad. Menos, lo está frenando por calor, batería o plan de energía.
    public static int CpuLimit()
    {
        var list = new Processor[Environment.ProcessorCount];
        if (CallNtPowerInformation(11, IntPtr.Zero, 0, list, list.Length * Marshal.SizeOf(typeof(Processor))) != 0) return 100;
        int least = 100;
        foreach (var core in list) if (core.MaxMhz > 0) least = Math.Min(least, (int)(100 * core.LimitMhz / core.MaxMhz));
        return least;
    }
}

// Pruebas de conexión. Solo corren cuando la persona las pide.
public static class NetProbe
{
    public sealed class Trip { public int Sent, Lost; public double Average, Worst, Jitter; }

    public static Trip Ping(string address, int times, int pause)
    {
        var trip = new Trip { Sent = times }; var values = new List<double>();
        using (var ping = new Ping())
        {
            for (int i = 0; i < times; i++)
            {
                try { var reply = ping.Send(address, 1000); if (reply.Status == IPStatus.Success) values.Add(reply.RoundtripTime); else trip.Lost++; }
                catch { trip.Lost++; }
                if (i + 1 < times) Thread.Sleep(pause);
            }
        }
        double sum = 0, swing = 0;
        for (int i = 0; i < values.Count; i++) { sum += values[i]; trip.Worst = Math.Max(trip.Worst, values[i]); if (i > 0) swing += Math.Abs(values[i] - values[i - 1]); }
        if (values.Count > 0) trip.Average = sum / values.Count;
        if (values.Count > 1) trip.Jitter = swing / (values.Count - 1);
        return trip;
    }

    public static byte[] Question(ushort id, string name)
    {
        var data = new List<byte> { (byte)(id >> 8), (byte)id, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0 };
        foreach (string part in name.Split('.')) { data.Add((byte)part.Length); data.AddRange(System.Text.Encoding.ASCII.GetBytes(part)); }
        data.AddRange(new byte[] { 0, 0, 1, 0, 1 });
        return data.ToArray();
    }

    // Milisegundos que tarda ese servidor en traducir un nombre, o -1 si no contesta.
    public static double Dns(string server, string name)
    {
        try
        {
            var address = IPAddress.Parse(server);
            ushort id = (ushort)new Random(unchecked(Environment.TickCount * 31 + name.GetHashCode())).Next(1, 65535);
            byte[] question = Question(id, name);
            using (var client = new UdpClient(address.AddressFamily))
            {
                client.Client.ReceiveTimeout = 1500;
                client.Connect(address, 53);
                var clock = Stopwatch.StartNew();
                client.Send(question, question.Length);
                var from = new IPEndPoint(address.AddressFamily == AddressFamily.InterNetworkV6 ? IPAddress.IPv6Any : IPAddress.Any, 0);
                byte[] answer = client.Receive(ref from);
                return answer.Length > 12 && answer[0] == question[0] && answer[1] == question[1] ? clock.Elapsed.TotalMilliseconds : -1;
            }
        }
        catch { return -1; }
    }
}

// Lee una traza de Windows (.etl) y saca cada imagen que presentó un programa. Leerla no necesita permisos; grabarla sí.
public static class FrameTrace
{
    public sealed class Result { public int Frames; public double Average, Low; }

    private static readonly Guid Dxgi = new Guid("ca11c036-0102-4a2d-a6ad-f03cfed5d3c9"), D3D9 = new Guid("783aca0a-790e-4d7f-8451-aa850511c6b9"), Kernel = new Guid("802ec45a-1e99-4b83-9920-87c98277ba9d");

    [StructLayout(LayoutKind.Sequential)] private struct Descriptor { public ushort Id; public byte Version, Channel, Level, Opcode; public ushort Task; public ulong Keyword; }
    [StructLayout(LayoutKind.Sequential)]
    private struct Header { public ushort Size, Type, Flags, Property; public int ThreadId, ProcessId; public long Time; public Guid Provider; public Descriptor Event; public ulong ProcessorTime; public Guid Activity; }
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] private delegate void RecordCallback(IntPtr record);
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true, EntryPoint = "OpenTraceW")] private static extern ulong OpenTrace(IntPtr logfile);
    [DllImport("advapi32.dll")] private static extern int ProcessTrace([In] ulong[] handles, int count, IntPtr start, IntPtr end);
    [DllImport("advapi32.dll")] private static extern int CloseTrace(ulong handle);

    public static int Events;

    // Las horas de cada imagen del programa pedido, según lo que use el juego: DirectX 10 a 12, DirectX 9 o el resto (Vulkan, OpenGL).
    public static DateTime[] Read(string file, int process)
    {
        var modern = new List<DateTime>(); var old = new List<DateTime>(); var other = new List<DateTime>();
        Events = 0;
        RecordCallback callback = delegate(IntPtr record)
        {
            var header = (Header)Marshal.PtrToStructure(record, typeof(Header));
            Events++;
            if (header.ProcessId != process) return;
            DateTime time = DateTime.FromFileTimeUtc(header.Time);
            if (header.Provider == Dxgi && (header.Event.Id == 42 || header.Event.Id == 55)) modern.Add(time);
            else if (header.Provider == D3D9 && header.Event.Id == 1) old.Add(time);
            else if (header.Provider == Kernel && header.Event.Id == 184) other.Add(time);
        };
        // EVENT_TRACE_LOGFILEW en 64 bits: 448 bytes. Solo se completan el archivo, el modo y la función.
        IntPtr block = Marshal.AllocHGlobal(512), name = Marshal.StringToHGlobalUni(file);
        try
        {
            for (int i = 0; i < 512; i += 8) Marshal.WriteInt64(block, i, 0);
            Marshal.WriteIntPtr(block, 0, name);
            Marshal.WriteInt32(block, 28, 0x10000000);
            Marshal.WriteIntPtr(block, 424, Marshal.GetFunctionPointerForDelegate(callback));
            ulong handle = OpenTrace(block);
            if (handle == ulong.MaxValue) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
            try { int code = ProcessTrace(new[] { handle }, 1, IntPtr.Zero, IntPtr.Zero); if (code != 0) throw new System.ComponentModel.Win32Exception(code); }
            finally { CloseTrace(handle); }
        }
        finally { Marshal.FreeHGlobal(block); Marshal.FreeHGlobal(name); GC.KeepAlive(callback); }
        var best = modern.Count > 0 ? modern : old.Count > 0 ? old : other;
        best.Sort();
        return best.ToArray();
    }

    // Promedio y 1 % más lento de los tramos pedidos, sin mezclar el final de uno con el principio del otro.
    public static Result Measure(DateTime[] frames, DateTime[] starts, DateTime[] ends)
    {
        var gaps = new List<double>();
        for (int part = 0; part < starts.Length; part++)
        {
            DateTime last = DateTime.MinValue;
            foreach (var time in frames)
            {
                if (time < starts[part] || time > ends[part]) continue;
                if (last != DateTime.MinValue && time > last) gaps.Add((time - last).TotalSeconds);
                last = time;
            }
        }
        var result = new Result { Frames = gaps.Count };
        if (gaps.Count == 0) return result;
        double sum = 0; foreach (double gap in gaps) sum += gap;
        result.Average = gaps.Count / sum;
        gaps.Sort(); gaps.Reverse();
        int worst = Math.Max(1, gaps.Count / 100); double slow = 0;
        for (int i = 0; i < worst; i++) slow += gaps[i];
        result.Low = worst / slow;
        return result;
    }
}
