using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using Microsoft.Win32;

// Arranque escalonado: lo que elegís no se abre junto con Windows sino un rato después, de a uno, cuando la PC queda tranquila.
// Para Windows están apagados (en el mismo lugar que usa el Administrador de tareas) y los abre NitroSweep: el guardián o la app completa, la que esté.

public sealed class PacedEntry
{
    public string Kind = "", Path = "", Value = "", Name = "", Target = "";
    public string Mark { get { return Kind + "|" + Path + "|" + Value; } }
}

public static class Paced
{
    private const string Cv = @"SOFTWARE\Microsoft\Windows\CurrentVersion\";
    // Desde que entraste: antes de esto no abre nada, y pasado el máximo no espera más a que se calme.
    public const int First = 60, Latest = 240;

    public static string File_(string folder) { return Path.Combine(folder, "demorados.txt"); }
    // Cuándo abrir el primero, según lo que tarda esta PC en quedar libre al prender. Va en un archivo de texto: el guardián no carga nada más para leerlo.
    private static string Pace_(string folder) { return Path.Combine(folder, "demorados-ritmo.txt"); }
    public static void SetFirst(string folder, int seconds) { if (FirstOf(folder) != seconds) GuardFile.Write(Pace_(folder), new List<string> { "primero\t" + seconds }); }
    public static int FirstOf(string folder) { List<string> lines; int made; return GuardFile.Read(Pace_(folder)).TryGetValue("primero", out lines) && lines.Count > 0 && int.TryParse(lines[0], out made) ? Math.Max(30, Math.Min(First, made)) : First; }
    // Los que abriste vos antes de que les tocara el turno, en la última sesión: [sesión, marca, marca…].
    public static List<string> Hurried(string folder) { var made = new List<string>(); List<string> lines; Dictionary<string, List<string>> read = GuardFile.Read(Today(folder)); if (!read.TryGetValue("sesion", out lines) || lines.Count == 0) return made; made.Add(lines[0]); if (read.TryGetValue("antes", out lines)) made.AddRange(lines); return made; }
    public static List<string> Opened(string folder) { List<string> lines; return GuardFile.Read(Today(folder)).TryGetValue("hecho", out lines) ? lines : new List<string>(); }
    private static string Today(string folder) { return Path.Combine(folder, "demorados-hoy.txt"); }

    // ---- La lista. Va en su propio archivo, no en los ajustes: así el guardián siempre lee lo último que elegiste.

    public static List<PacedEntry> Read(string folder)
    {
        var found = new List<PacedEntry>(); List<string> lines; if (!GuardFile.Read(File_(folder)).TryGetValue("programa", out lines)) return found;
        foreach (string line in lines) { string[] p = line.Split('\t'); if (p.Length == 5 && p[1].Length > 0) found.Add(new PacedEntry { Kind = p[0], Path = p[1], Value = p[2], Name = p[3], Target = p[4] }); } return found;
    }
    private static string Clean(string text) { return (text ?? "").Replace('\t', ' ').Replace('\r', ' ').Replace('\n', ' '); }
    private static void Save(string folder, List<PacedEntry> list)
    {
        if (list.Count == 0) { if (File.Exists(File_(folder))) File.Delete(File_(folder)); return; }
        GuardFile.Write(File_(folder), list.ConvertAll(one => "programa\t" + string.Join("\t", new[] { one.Kind, one.Path, one.Value, Clean(one.Name), Clean(one.Target) }))); if (Read(folder).Count != list.Count) throw new IOException("No pude guardar la lista.");
    }
    public static bool Has(List<PacedEntry> list, string mark) { return list.Exists(one => string.Equals(one.Mark, mark, StringComparison.OrdinalIgnoreCase)); }
    public static void Drop(string folder, StartupEntry item)
    {
        List<PacedEntry> list = Read(folder); if (list.RemoveAll(one => string.Equals(one.Mark, item.Mark, StringComparison.OrdinalIgnoreCase)) > 0) Save(folder, list);
    }

    public static void Sort(string folder, Func<PacedEntry, double> turn) { List<PacedEntry> list = Read(folder); if (list.Count > 1) Save(folder, new List<PacedEntry>(System.Linq.Enumerable.OrderBy(list, turn))); }

    // Lo de Windows, la seguridad y el sonido tiene que estar desde el principio.
    public static bool Can(StartupEntry one) { return one.On && !one.Careful && !(one.Spare && one.Reason.StartsWith("Su programa ya no existe", StringComparison.Ordinal)); }

    // Devuelve el motivo si no se pudo, o nada.
    public static string Delay(string folder, StartupEntry item)
    {
        string why = Startup.Switch(folder, new List<StartupEntry> { item }, false)[0]; if (why != null) return why;
        try { List<PacedEntry> list = Read(folder); list.Add(new PacedEntry { Kind = item.Kind, Path = item.Path, Value = item.Value, Name = item.Name, Target = item.Kind == "Store" ? item.Icon : "" }); Save(folder, list); return null; }
        // Sin la lista no lo abriría nadie: vuelve a abrirse con Windows.
        catch (Exception fault) { Startup.Switch(folder, new List<StartupEntry> { item }, true); return fault.Message; }
    }
    // Vuelven a abrirse con Windows. Es lo que se hace al apagar el piloto automático o al desinstalar: sin NitroSweep nadie los abriría.
    public static List<string> Release(string folder)
    {
        List<StartupEntry> items = Read(folder).ConvertAll(one => new StartupEntry { Kind = one.Kind, Path = one.Path, Value = one.Value, Name = one.Name, Command = "", Admin = one.Path.StartsWith("HKLM", StringComparison.OrdinalIgnoreCase) });
        var bad = new List<string>(); AutoPace.Forget(folder, null); if (items.Count == 0) return bad; string[] errors = Startup.Switch(folder, items, true); for (int i = 0; i < items.Count; i++) if (errors[i] != null) bad.Add(items[i].Name); return bad;
    }
    // ¿Va a estar NitroSweep la próxima vez que prendas la PC? También se lo puede apagar desde el Administrador de tareas.
    public static bool Served()
    {
        using (RegistryKey key = Registry.CurrentUser.OpenSubKey(Cv + "Run")) if (key == null || key.GetValue("LimpiadorIA") == null) return false;
        using (RegistryKey key = Registry.CurrentUser.OpenSubKey(Cv + @"Explorer\StartupApproved\Run")) { var data = key == null ? null : key.GetValue("LimpiadorIA") as byte[]; return data == null || data.Length == 0 || (data[0] & 1) == 0; }
    }

    // ---- Abrirlos

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct Session
    {
        public int State, Id, InBytes, OutBytes, InFrames, OutFrames, InPacked, OutPacked; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string Station; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 17)] public string Domain; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 21)] public string User;
        public long Connected, Disconnected, LastInput, Logon, Now;
    }
    [DllImport("wtsapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)] private static extern bool WTSQuerySessionInformation(IntPtr server, int session, int kind, out IntPtr data, out int size);
    [DllImport("wtsapi32.dll")] private static extern void WTSFreeMemory(IntPtr data);

    // Cuándo entraste a Windows. No sirve la hora del Explorador: si se reinicia, parecería que recién prendiste la PC.
    public static DateTime Logon()
    {
        IntPtr data; int size; if (!WTSQuerySessionInformation(IntPtr.Zero, -1, 24, out data, out size)) return DateTime.MinValue;
        try { if (size < Marshal.SizeOf(typeof(Session))) return DateTime.MinValue; long at = ((Session)Marshal.PtrToStructure(data, typeof(Session))).Logon; return at > 0 ? DateTime.FromFileTime(at) : DateTime.MinValue; } finally { WTSFreeMemory(data); }
    }

    // Qué hay que abrir ahora, leído de nuevo: el programa pudo cambiar de carpeta al actualizarse. Nada si se desinstaló o si Windows ya lo abre.
    public static string[] Find(PacedEntry one)
    {
        RegistryKey hive = one.Path.StartsWith("HKLM", StringComparison.OrdinalIgnoreCase) ? Registry.LocalMachine : Registry.CurrentUser; string sub = one.Path.Length > 5 ? one.Path.Substring(5) : "";
        if (one.Kind == "Store")
        {
            using (RegistryKey key = hive.OpenSubKey(sub)) { object state = key == null ? null : key.GetValue("State"); if (!(state is int) || (int)state != 1) return null; }
            return one.Target.StartsWith(@"shell:AppsFolder\", StringComparison.OrdinalIgnoreCase) ? new[] { "explorer.exe", one.Target } : null;
        }
        using (RegistryKey key = hive.OpenSubKey(sub)) { var data = key == null ? null : key.GetValue(one.Value) as byte[]; if (data == null || data.Length == 0 || (data[0] & 1) == 0) return null; }
        if (one.Kind == "Carpeta")
        {
            string file = Path.Combine(Environment.GetFolderPath(hive == Registry.LocalMachine ? Environment.SpecialFolder.CommonStartup : Environment.SpecialFolder.Startup), one.Value); return File.Exists(file) ? new[] { file, "" } : null;
        }
        using (RegistryKey key = hive.OpenSubKey(sub.EndsWith("Run32", StringComparison.OrdinalIgnoreCase) ? @"SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run" : Cv + "Run"))
        {
            string command = key == null ? "" : Convert.ToString(key.GetValue(one.Value)); if (command.Trim().Length == 0) return null; string[] part = AppShelf.Split(command); return part[0].Length == 0 || (Path.IsPathRooted(part[0]) && !File.Exists(part[0])) ? null : part;
        }
    }
    private static bool Running(string file)
    {
        if (!file.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) || !Path.IsPathRooted(file)) return false; bool found = false;
        foreach (Process one in Process.GetProcessesByName(Path.GetFileNameWithoutExtension(file))) using (one) if (Programs.Same(GameBooster.PathOf(one.Id), file)) found = true; return found;
    }
    private static void Launch(string file, string arguments) { string place = ""; try { if (Path.IsPathRooted(file) && !file.EndsWith(".lnk", StringComparison.OrdinalIgnoreCase)) place = Path.GetDirectoryName(file); } catch (ArgumentException) { } Plain.Open(file, arguments, place); }

    // Para probar sin abrir nada ni esperar de verdad.
    public sealed class Hands
    {
        public Func<PacedEntry, string[]> Find = Paced.Find; public Func<string, bool> Running = Paced.Running; public Action<string, string> Launch = Paced.Launch;
        public Func<DateTime> Now = () => DateTime.Now; public Action<int> Wait = seconds => Thread.Sleep(1000 * seconds); public Func<bool> Busy = () => { try { return Presence.IsBusy(); } catch (Exception) { return false; } }; public Func<int> Load;
    }

    // Lo llaman el guardián y la app completa. Si una releva a la otra a mitad de camino, la que llega sigue con los que faltan. Devuelve los que abrió.
    public static List<string> Run(string folder, Func<bool> stop) { return Run(folder, stop, Logon(), new Hands()); }
    public static List<string> Run(string folder, Func<bool> stop, DateTime logon, Hands with)
    {
        var opened = new List<string>(); if (logon == DateTime.MinValue || Read(folder).Count == 0) return opened;
        using (var only = new Mutex(false, @"Local\LimpiadorIA.Demorados"))
        {
            bool mine = false; try { for (int i = 0; i < 60 && !mine && !stop(); i++) mine = only.WaitOne(1000); } catch (AbandonedMutexException) { mine = true; } if (!mine) return opened;
            try
            {
                // Si abrís NitroSweep a mano horas después de prender, no es momento de abrir nada.
                string session = logon.Ticks.ToString(); Dictionary<string, List<string>> read = GuardFile.Read(Today(folder)); List<string> lines; bool same = read.TryGetValue("sesion", out lines) && lines.Contains(session);
                if (!same && (with.Now() - logon).TotalMinutes > 30) return opened; var done = new List<string>(); if (same && read.TryGetValue("hecho", out lines)) done.AddRange(lines); var early = new List<string>(); if (same && read.TryGetValue("antes", out lines)) early.AddRange(lines);
                Action note = () => { var all = new List<string> { "sesion\t" + session }; foreach (string one in done) all.Add("hecho\t" + one); foreach (string one in early) all.Add("antes\t" + one); GuardFile.Write(Today(folder), all); }; note();
                if (Read(folder).TrueForAll(one => done.Contains(one.Mark))) return opened;
                if (with.Load == null) { var meter = new LoadMeter(); SlowWatch.DiskBusy(); with.Load = () => Math.Max(meter.Cpu(), SlowWatch.DiskBusy() / 2); }
                // El primero espera a que termine de abrirse Windows; cada uno de los otros, a que el anterior deje de cargar.
                Func<double, double, bool> settle = (least, most) =>
                {
                    DateTime from = with.Now(); int calm = 0; while (!stop()) { double waited = (with.Now() - from).TotalSeconds; if (waited >= least && (calm >= 2 || waited >= most) && !with.Busy()) return true; with.Wait(2); calm = with.Load() < 30 ? calm + 1 : 0; } return false;
                };
                double age = (with.Now() - logon).TotalSeconds; if (!settle(Math.Max(0, FirstOf(folder) - age), Math.Max(0, Latest - age))) return opened; DateTime began = with.Now();
                foreach (PacedEntry one in Read(folder))
                {
                    if (done.Contains(one.Mark)) continue; if (opened.Count > 0 && !settle(6, 45)) break; done.Add(one.Mark); note();
                    try { string[] what = with.Find(one); if (what == null) continue; if (with.Running(what[0])) { early.Add(one.Mark); note(); continue; } with.Launch(what[0], what[1]); opened.Add(one.Name); } catch (Win32Exception) { } catch (Exception why) { try { ErrorBook.Write(folder, "arranque escalonado", why, ""); } catch (Exception) { } }
                }
                if (opened.Count > 0) Records.Log(folder, "Arranque escalonado", string.Join(", ", opened.ToArray()), 0, "desde los " + (int)(began - logon).TotalSeconds + " segundos de entrar"); return opened;
            }
            finally { try { only.ReleaseMutex(); } catch (ApplicationException) { } }
        }
    }
}
