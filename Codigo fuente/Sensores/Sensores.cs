// El lector de ventiladores de NitroSweep: un servicio de Windows que habla con el chip de la placa madre por LibreHardwareMonitor y el controlador PawnIO.
// Lee las vueltas y, solo si el usuario eligió una velocidad, la aplica. Sin velocidades elegidas arranca a pedido y se cierra solo a los 20 segundos.
// Con alguna elegida queda trabajando y arranca con Windows. Nada se escribe en la BIOS: al detenerse, cada ventilador vuelve a su modo automático.
// Va en Archivos de programa, donde solo un administrador puede cambiarlo: corre con permisos altos. Lo instala la app (Launcher.cs, --sensores).
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.IO.MemoryMappedFiles;
using System.Security.AccessControl;
using System.Security.Principal;
using System.ServiceProcess;
using System.Text;
using System.Threading;
using LibreHardwareMonitor.Hardware;
using Microsoft.Win32;

// Un ventilador que se puede manejar. Los mínimos y las protecciones están acá y no en la app: nadie los puede saltear.
public sealed class Knob
{
    public IControl Control; public ISensor Fan; public string Id, Kind; public int Place, Floor, Wanted = -1; public bool Hot;
    private int still, given = -1; private bool spun, odd;

    public void Release() { Wanted = -1; still = 0; if (given < 0) return; given = -1; Control.SetDefault(); }
    // hot: hay que ir a pleno. blind: no se sabe la temperatura.
    public void Apply(bool hot, bool blind, bool renew)
    {
        if (Wanted < 0) return; Hot = hot; float rpm = Fan == null ? -1 : Fan.Value ?? -1;
        // Si con esta velocidad se frena del todo, el mínimo sube hasta que gire.
        if (rpm > 0) { spun = true; still = 0; } else if (rpm == 0 && spun && ++still >= 6) { still = 0; Floor = Math.Min(100, Floor + 15); }
        int now = hot ? 100 : Math.Min(100, Math.Max(Wanted, blind && Kind != "video" ? Math.Max(Floor, 70) : Floor)); if (now == given && !renew) return;
        // La biblioteca no repite un valor igual, y al volver de una suspensión el chip lo pierde: se alterna una centésima.
        given = now; odd = !odd; Control.SetSoftware(now + (!odd ? 0 : Kind == "video" ? 0.01f : -0.01f));
    }
}

// Lo primero que escribe la biblioteca al pasar a manual es el valor que tenía guardado, y sin esto sería cero: un instante con la bomba parada.
public sealed class FullSpeedFirst : ISettings
{
    private readonly Dictionary<string, string> kept = new Dictionary<string, string>();
    public bool Contains(string name) { return kept.ContainsKey(name); }
    public string GetValue(string name, string value) { string found; if (name.EndsWith("/control/value")) return "100"; return kept.TryGetValue(name, out found) ? found : value; }
    public void SetValue(string name, string value) { kept[name] = value; }
    public void Remove(string name) { kept.Remove(name); }
}

public sealed class FanReaderService : ServiceBase
{
    public const string Name = "NitroSweepSensores", Map = @"Global\NitroSweepVentiladores";
    private const int Size = 8192, Asked = 128, Choose = 129, Speed = 150, Free = 251, FreeAll = 252, Patience = 20000;
    private static readonly string Folder = Path.GetDirectoryName(typeof(FanReaderService).Assembly.Location), Plan = Path.Combine(Folder, "velocidades.txt"), Mark = Path.Combine(Folder, "manual.txt");
    private readonly ManualResetEvent stop = new ManualResetEvent(false); private readonly AutoResetEvent soon = new AutoResetEvent(false); private readonly Queue<int> orders = new Queue<int>();
    private Thread worker; private int last, chosen = -1; private readonly List<Knob> knobs = new List<Knob>(); private readonly List<string> lost = new List<string>(); private bool stuck, hotBoard, hotCard, automatic;
    [System.Runtime.InteropServices.DllImport("kernel32.dll")] private static extern ulong GetTickCount64();

    public FanReaderService() { ServiceName = Name; CanStop = true; CanShutdown = true; AutoLog = false; }
    protected override void OnStart(string[] args) { last = Environment.TickCount; worker = new Thread(Work) { IsBackground = true }; worker.Start(); }
    protected override void OnStop() { stop.Set(); if (worker != null && worker != Thread.CurrentThread) worker.Join(8000); }
    protected override void OnShutdown() { OnStop(); }
    // Windows solo deja mandar un número: 128, alguien mira; 129 a 144, elige el ventilador; 150 a 250, su velocidad de 0 a 100; 251, automático; 252, todos en automático.
    protected override void OnCustomCommand(int command) { last = Environment.TickCount; if (command == Asked) return; lock (orders) if (orders.Count < 200) orders.Enqueue(command); soon.Set(); }

    private void Work()
    {
        try
        {
            // Cualquiera de esta PC lo puede leer; escribirlo, solo este servicio.
            var rules = new MemoryMappedFileSecurity();
            rules.AddAccessRule(new AccessRule<MemoryMappedFileRights>(new SecurityIdentifier(WellKnownSidType.LocalSystemSid, null), MemoryMappedFileRights.FullControl, AccessControlType.Allow));
            rules.AddAccessRule(new AccessRule<MemoryMappedFileRights>(new SecurityIdentifier(WellKnownSidType.AuthenticatedUserSid, null), MemoryMappedFileRights.Read, AccessControlType.Allow));
            using (var shared = MemoryMappedFile.CreateNew(Map, Size, MemoryMappedFileAccess.ReadWrite, MemoryMappedFileOptions.None, rules, HandleInheritability.None))
            using (var view = shared.CreateViewAccessor())
            {
                var pc = Open(); Recover(pc); FindKnobs(pc); LoadPlan();
                // Al prender la PC, los controladores de la placa madre o de la de video pueden tardar más que este servicio.
                for (int i = 0; i < 12 && lost.Count > 0 && !stop.WaitOne(5000); i++) { pc.Close(); knobs.Clear(); pc = Open(); FindKnobs(pc); LoadPlan(); }
                try
                {
                    int turn = 0, round = 0; var wait = new WaitHandle[] { stop, soon };
                    while (true)
                    {
                        bool changed = Obey(); double heat; string read = Read(pc, out heat); Drive(pc, heat, round++ % 10 == 0); if (changed) SavePlan();
                        byte[] text = Encoding.UTF8.GetBytes(read + Describe()); int length = Math.Min(text.Length, Size - 8);
                        // Un número impar avisa que se está escribiendo: quien lee espera al par.
                        view.Write(0, ++turn); Thread.MemoryBarrier(); view.Write(4, length); view.WriteArray(8, text, 0, length); Thread.MemoryBarrier(); view.Write(0, ++turn);
                        // Sin nadie mirando alcanza con vigilar la temperatura cada tres segundos.
                        bool watched = unchecked(Environment.TickCount - last) < Patience; if (!watched && !Driving()) break;
                        if (WaitHandle.WaitAny(wait, watched ? 1000 : 3000) == 0) break;
                    }
                }
                finally { foreach (var knob in knobs) try { knob.Release(); } catch (Exception) { } pc.Close(); try { if (!stuck) File.Delete(Mark); } catch (Exception) { } }
            }
        }
        // Con velocidades elegidas no se puede quedar cerrado: saliendo así, Windows lo vuelve a abrir.
        catch (Exception) { if (automatic && !stop.WaitOne(0)) Environment.Exit(1); }
        if (!stop.WaitOne(0)) ThreadPool.QueueUserWorkItem(delegate { Stop(); });
    }

    // Si la placa de video no se deja leer, la placa madre anda igual.
    private static Computer Open()
    {
        var pc = new Computer(new FullSpeedFirst()) { IsMotherboardEnabled = true, IsCpuEnabled = true }; pc.Open(); try { pc.IsGpuEnabled = true; } catch (Exception) { }
        // La biblioteca muestra cada dato recién después de leerlo.
        for (int i = 0; i < 2; i++) { if (i > 0) Thread.Sleep(300); foreach (var board in pc.Hardware) { board.Update(); foreach (var chip in board.SubHardware) chip.Update(); } }
        return pc;
    }
    private bool Driving() { return knobs.Exists(k => k.Wanted >= 0); }

    // ---- Manejarlos.
    private static string KindOf(string name) { string low = name.ToLowerInvariant(); return low.Contains("pump") || low.Contains("aio") || low.Contains("water") ? "bomba" : low.Contains("cpu") ? "cpu" : "placa"; }

    // Place: qué renglón «v» le corresponde, o qué ventilador de la placa de video, contando desde cero.
    private void FindKnobs(Computer pc)
    {
        int place = 0, card = 0;
        foreach (var board in pc.Hardware)
        {
            if (board.HardwareType.ToString().StartsWith("Gpu"))
            {
                foreach (var sensor in board.Sensors) if (sensor.SensorType == SensorType.Control && sensor.Control != null && knobs.Count < 16)
                { ISensor fan = Array.Find(board.Sensors, f => f.SensorType == SensorType.Fan && f.Index == sensor.Index); knobs.Add(new Knob { Control = sensor.Control, Fan = fan, Id = sensor.Identifier.ToString(), Kind = "video", Place = card++, Floor = Math.Max(30, (int)Math.Ceiling(sensor.Control.MinSoftwareValue)) }); }
                continue;
            }
            foreach (var chip in Parts(board)) foreach (var fan in chip.Sensors) if (fan.SensorType == SensorType.Fan)
            {
                int mine = place++; ISensor control = Array.Find(chip.Sensors, c => c.SensorType == SensorType.Control && c.Control != null && c.Name == fan.Name) ?? Array.Find(chip.Sensors, c => c.SensorType == SensorType.Control && c.Control != null && c.Index == fan.Index);
                if (control == null || knobs.Count >= 16 || knobs.Exists(k => k.Control == control.Control)) continue; string kind = KindOf(fan.Name);
                // En el conector del procesador puede estar la bomba: nunca baja de la mitad.
                knobs.Add(new Knob { Control = control.Control, Fan = fan, Id = control.Identifier.ToString(), Kind = kind, Place = mine, Floor = kind == "bomba" ? 70 : kind == "cpu" ? 50 : 30 });
            }
        }
    }

    private static IEnumerable<IHardware> Parts(IHardware board) { yield return board; foreach (var chip in board.SubHardware) yield return chip; }

    private bool Obey()
    {
        bool changed = false;
        while (true)
        {
            int order; lock (orders) { if (orders.Count == 0) return changed; order = orders.Dequeue(); }
            if (order >= Choose && order < Choose + 16) { chosen = order - Choose; continue; }
            if (order == FreeAll) { foreach (var knob in knobs) knob.Release(); lost.Clear(); changed = true; continue; }
            if (chosen < 0 || chosen >= knobs.Count) continue;
            if (order == Free) { knobs[chosen].Release(); changed = true; } else if (order >= Speed && order <= Speed + 100) { knobs[chosen].Wanted = order - Speed; changed = true; }
        }
    }

    private void Drive(Computer pc, double heat, bool renew)
    {
        if (!Driving()) { hotBoard = hotCard = false; return; }
        // La placa de video se puede soltar siempre; la madre, solo si el servicio se despide.
        if (knobs.Exists(k => k.Wanted >= 0 && k.Kind != "video") && !File.Exists(Mark)) File.WriteAllText(Mark, Booted().ToString("o", CultureInfo.InvariantCulture));
        double card = 0; foreach (var one in pc.Hardware) if (one.HardwareType.ToString().StartsWith("Gpu")) foreach (var sensor in one.Sensors) if (sensor.SensorType == SensorType.Temperature && sensor.Name == "GPU Core") card = Math.Max(card, sensor.Value ?? 0);
        // Si algo se calienta, manda la temperatura y no lo elegido, hasta que baje bastante.
        hotBoard = heat >= (hotBoard ? 76 : 86); hotCard = card >= (hotCard ? 74 : 83);
        // La placa de video caliente también necesita el aire del gabinete.
        foreach (var knob in knobs) knob.Apply(knob.Kind == "video" ? hotCard : hotBoard || hotCard && knob.Kind == "placa", heat <= 0, renew);
    }

    private string Describe()
    {
        var text = new StringBuilder("m\t2\t").Append(stuck ? 1 : 0).Append("\t-\n");
        for (int i = 0; i < knobs.Count; i++) { var k = knobs[i]; text.Append("c\t").Append(i).Append('\t').Append(k.Kind).Append('\t').Append(k.Place).Append('\t').Append(k.Wanted).Append('\t').Append(k.Floor).Append('\t').Append(k.Wanted >= 0 && k.Hot ? 1 : 0).Append('\n'); }
        return text.ToString();
    }

    // ---- Guardar lo elegido, para aplicarlo al prender la PC.
    private void SavePlan()
    {
        try
        {
            var lines = new List<string>(lost); foreach (var knob in knobs) if (knob.Wanted >= 0) lines.Add(knob.Id + "\t" + knob.Wanted.ToString(CultureInfo.InvariantCulture));
            if (lines.Count == 0) { File.Delete(Plan); if (!stuck) File.Delete(Mark); } else File.WriteAllLines(Plan, lines.ToArray());
            bool with = lines.Count > 0; if (with != automatic) { Run(Path.Combine(Environment.SystemDirectory, "sc.exe"), "config " + Name + " start= " + (with ? "auto" : "demand")); automatic = with; }
        }
        catch (Exception) { }
    }

    private void LoadPlan()
    {
        // lost: los guardados que ahora no aparecen, por ejemplo una placa de video que se cambió. No se borran.
        lost.Clear(); if (!File.Exists(Plan)) return; automatic = true;
        foreach (string line in File.ReadAllLines(Plan)) { string[] part = line.Split('\t'); int percent; if (part.Length != 2 || !int.TryParse(part[1], out percent) || percent < 0 || percent > 100) continue; Knob knob = knobs.Find(k => k.Id == part[0]); if (knob != null) knob.Wanted = percent; else lost.Add(line); }
    }

    private static DateTime Booted() { return DateTime.UtcNow.AddMilliseconds(-(double)GetTickCount64()); }

    // Si el servicio se cortó sin despedirse, la placa madre quedó en manual y su modo automático vuelve recién al reiniciar la PC. La de video sí se puede soltar.
    private void Recover(Computer pc)
    {
        if (!File.Exists(Mark)) return; DateTime when;
        stuck = DateTime.TryParse(File.ReadAllText(Mark), CultureInfo.InvariantCulture, DateTimeStyles.RoundtripKind, out when) && Math.Abs((when - Booted()).TotalMinutes) < 2;
        if (!stuck) { File.Delete(Mark); return; }
        foreach (var board in pc.Hardware) if (board.HardwareType.ToString().StartsWith("Gpu")) foreach (var sensor in board.Sensors) if (sensor.Control != null) sensor.Control.SetDefault();
    }

    // Un dato por renglón. v: ventilador y sus vueltas por minuto. t: la temperatura del procesador. m: la versión del lector. c: uno que se puede manejar.
    private string Read(Computer pc, out double heat)
    {
        var text = new StringBuilder("ventiladores 1\n"); double near = 0; heat = 0; bool cards = knobs.Exists(k => k.Kind == "video" && k.Wanted >= 0);
        foreach (var board in pc.Hardware)
        {
            // Las vueltas de la placa de video las lee la app; acá se la mide solo si se la maneja.
            if (board.HardwareType.ToString().StartsWith("Gpu")) { if (cards) board.Update(); continue; }
            board.Update(); Add(board, text);
            // La que informa el procesador; si no la informa, la que mide la placa madre al lado.
            if (board.HardwareType == HardwareType.Cpu) foreach (var sensor in board.Sensors) if (sensor.SensorType == SensorType.Temperature && !sensor.Name.Contains("Distance")) heat = Math.Max(heat, sensor.Value ?? 0);
            foreach (var chip in board.SubHardware) { chip.Update(); Add(chip, text); foreach (var sensor in chip.Sensors) if (sensor.SensorType == SensorType.Temperature && sensor.Name.StartsWith("CPU")) near = Math.Max(near, sensor.Value ?? 0); }
        }
        if (heat <= 0 || heat >= 130) heat = near; if (heat > 0 && heat < 130) text.Append("t\tCPU\t").Append(heat.ToString("0", CultureInfo.InvariantCulture)).Append('\n'); else heat = 0;
        return text.ToString();
    }

    private static void Add(IHardware chip, StringBuilder text)
    {
        foreach (var sensor in chip.Sensors)
            if (sensor.SensorType == SensorType.Fan) text.Append("v\t").Append(sensor.Name.Replace('\t', ' ').Replace('\n', ' ')).Append('\t').Append(((double)(sensor.Value ?? 0)).ToString("0", CultureInfo.InvariantCulture)).Append('\n');
    }

    // ---- Quitarlo: desde Aplicaciones instaladas o al desinstalar la app.
    private const string Entry = @"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\NitroSweepSensores";

    private static int Run(string file, string arguments)
    {
        using (var process = Process.Start(new ProcessStartInfo(file, arguments) { UseShellExecute = false, CreateNoWindow = true })) { if (!process.WaitForExit(120000)) return -1; return process.ExitCode; }
    }

    private static int Remove()
    {
        if (!new WindowsPrincipal(WindowsIdentity.GetCurrent()).IsInRole(WindowsBuiltInRole.Administrator))
        {
            using (var again = Process.Start(new ProcessStartInfo(typeof(FanReaderService).Assembly.Location, "--quitar") { Verb = "runas", UseShellExecute = true })) { again.WaitForExit(); return again.ExitCode; }
        }
        string folder = Path.GetDirectoryName(typeof(FanReaderService).Assembly.Location), system = Environment.SystemDirectory;
        // Solo la copia instalada se quita a sí misma: nunca borra otra carpeta.
        if (!string.Equals(folder, Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "NitroSweep Sensores"), StringComparison.OrdinalIgnoreCase)) return 2;
        try { using (var service = new ServiceController(Name)) if (service.Status != ServiceControllerStatus.Stopped) { service.Stop(); service.WaitForStatus(ServiceControllerStatus.Stopped, TimeSpan.FromSeconds(15)); } } catch (Exception) { }
        Run(Path.Combine(system, "sc.exe"), "delete " + Name);
        // El controlador se quita solo si lo instaló NitroSweep: otro programa podría haberlo puesto antes.
        string setup = Path.Combine(folder, "PawnIO_setup.exe");
        if (File.Exists(Path.Combine(folder, "pawnio-propio.txt")) && File.Exists(setup)) Run(setup, "-uninstall -silent");
        Registry.LocalMachine.DeleteSubKeyTree(Entry, false);
        // Este mismo programa está abierto: la carpeta se borra un momento después.
        Process.Start(new ProcessStartInfo(Path.Combine(system, "cmd.exe"), "/d /c ping -n 4 127.0.0.1 >nul & rmdir /s /q \"" + folder + "\"") { UseShellExecute = false, CreateNoWindow = true, WorkingDirectory = system });
        return 0;
    }

    private static int Main(string[] args)
    {
        try { if (args.Length == 1 && args[0] == "--quitar") return Remove(); }
        catch (Exception) { return 1; }
        ServiceBase.Run(new FanReaderService()); return 0;
    }
}
