// El lector de ventiladores de NitroSweep: un servicio de Windows que lee el chip de la placa madre con LibreHardwareMonitor y el controlador PawnIO.
// Solo lee: nunca cambia la velocidad de un ventilador. Arranca cuando la app muestra los ventiladores y se cierra solo si nadie le pide datos por 20 segundos.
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

public sealed class FanReaderService : ServiceBase
{
    public const string Name = "NitroSweepSensores", Map = @"Global\NitroSweepVentiladores";
    private const int Size = 8192, Asked = 128, Patience = 20000;
    private readonly ManualResetEvent stop = new ManualResetEvent(false); private Thread worker; private int last;

    public FanReaderService() { ServiceName = Name; CanStop = true; CanShutdown = true; AutoLog = false; }
    protected override void OnStart(string[] args) { last = Environment.TickCount; worker = new Thread(Work) { IsBackground = true }; worker.Start(); }
    protected override void OnStop() { stop.Set(); if (worker != null && worker != Thread.CurrentThread) worker.Join(5000); }
    protected override void OnShutdown() { OnStop(); }
    protected override void OnCustomCommand(int command) { if (command == Asked) last = Environment.TickCount; }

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
                var pc = new Computer { IsMotherboardEnabled = true, IsCpuEnabled = true }; pc.Open();
                try
                {
                    int turn = 0;
                    do
                    {
                        byte[] text = Encoding.UTF8.GetBytes(Read(pc)); int length = Math.Min(text.Length, Size - 8);
                        // Un número impar avisa que se está escribiendo: quien lee espera al par.
                        view.Write(0, ++turn); Thread.MemoryBarrier(); view.Write(4, length); view.WriteArray(8, text, 0, length); Thread.MemoryBarrier(); view.Write(0, ++turn);
                    }
                    while (!stop.WaitOne(1000) && unchecked(Environment.TickCount - last) < Patience);
                }
                finally { pc.Close(); }
            }
        }
        catch (Exception) { }
        if (!stop.WaitOne(0)) ThreadPool.QueueUserWorkItem(delegate { Stop(); });
    }

    // Un dato por renglón. v: ventilador y sus vueltas por minuto. t: la temperatura del procesador.
    private static string Read(Computer pc)
    {
        var text = new StringBuilder("ventiladores 1\n"); double heat = 0, near = 0;
        foreach (var board in pc.Hardware)
        {
            board.Update(); Add(board, text);
            // La que informa el procesador; si no la informa, la que mide la placa madre al lado.
            if (board.HardwareType == HardwareType.Cpu) foreach (var sensor in board.Sensors) if (sensor.SensorType == SensorType.Temperature && !sensor.Name.Contains("Distance")) heat = Math.Max(heat, sensor.Value ?? 0);
            foreach (var chip in board.SubHardware) { chip.Update(); Add(chip, text); foreach (var sensor in chip.Sensors) if (sensor.SensorType == SensorType.Temperature && sensor.Name.StartsWith("CPU")) near = Math.Max(near, sensor.Value ?? 0); }
        }
        if (heat <= 0 || heat >= 130) heat = near; if (heat > 0 && heat < 130) text.Append("t\tCPU\t").Append(heat.ToString("0", CultureInfo.InvariantCulture)).Append('\n');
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
