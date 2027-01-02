using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Threading;

// Ollama con un modelo liviano, bajado a pedido. Es la versión suelta: sin instalador, sin ícono junto al reloj y sin arrancar con Windows.
// La app lo abre oculto al preguntar y lo cierra después. Si la persona ya tiene Ollama, se usa ese.
public static class OwnOllama
{
    public const string Version = "0.40.26", Model = "qwen3.5:4b"; public const long ZipBytes = 1812000000, ModelBytes = 3330000000;
    // La versión y su suma van fijas: otra cosa no se abre.
    public static string Url = "https://github.com/ollama/ollama/releases/download/v" + Version + "/ollama-windows-amd64.zip", Hash = "29af00634c3e9122d0c48bc4973b96b5a1fd62ce359b0a25043c36c522bfc891";
    public static string Home(string folder) { return Path.Combine(folder, "ollama"); }
    private static string Own(string folder) { return Path.Combine(Home(folder), @"programa\ollama.exe"); }
    public static string Theirs = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), @"Programs\Ollama\ollama.exe");
    public static bool Mine(string folder) { return File.Exists(Own(folder)); }
    public static string Exe(string folder) { return Mine(folder) ? Own(folder) : File.Exists(Theirs) ? Theirs : null; }

    // ---- Abrir y cerrar

    private static readonly object gate = new object(); private static IntPtr job = IntPtr.Zero; private static DateTime used = DateTime.MinValue;
    public static bool Running { get { lock (gate) return job != IntPtr.Zero; } }
    public static void Touch() { lock (gate) used = DateTime.UtcNow; }
    // Devuelve si quedó alguien atendiendo. Todo lo que abre va en un grupo que Windows cierra junto con la app, aunque se corte.
    public static bool Start(string folder)
    {
        lock (gate)
        {
            used = DateTime.UtcNow; if (LocalChat.Open(LocalChat.OllamaPort)) return true; Close(); string exe = Exe(folder); if (exe == null) return false;
            var how = new ProcessStartInfo(exe, "serve") { UseShellExecute = false, CreateNoWindow = true, WorkingDirectory = Path.GetDirectoryName(exe) }; how.EnvironmentVariables["OLLAMA_HOST"] = "127.0.0.1:" + LocalChat.OllamaPort; how.EnvironmentVariables["OLLAMA_KEEP_ALIVE"] = "2m"; if (Mine(folder)) how.EnvironmentVariables["OLLAMA_MODELS"] = Path.Combine(Home(folder), "modelos");
            IntPtr group = CreateJobObject(IntPtr.Zero, null); var limits = new Limits(); limits.Basic.Flags = 0x2000; if (group == IntPtr.Zero || !SetInformationJobObject(group, 9, ref limits, Marshal.SizeOf(typeof(Limits)))) { if (group != IntPtr.Zero) CloseHandle(group); return false; }
            using (Process made = Process.Start(how))
            {
                if (!AssignProcessToJobObject(group, made.Handle)) { try { made.Kill(); } catch (Exception) { } CloseHandle(group); return false; } job = group;
                for (int i = 0; i < 100; i++) { if (LocalChat.Open(LocalChat.OllamaPort)) return true; if (made.WaitForExit(200)) break; }
            }
            Close(); return false;
        }
    }
    private static void Close() { if (job != IntPtr.Zero) { CloseHandle(job); job = IntPtr.Zero; } }
    public static void Stop() { lock (gate) Close(); }
    // Tres minutos después de la última pregunta no queda nada abierto.
    public static bool StopIdle(DateTime now) { lock (gate) { if (job == IntPtr.Zero || (now - used).TotalMinutes < 3) return false; Close(); return true; } }

    // ---- Bajar

    public static long Needed(string folder) { return ModelBytes + (Exe(folder) == null ? 3 * ZipBytes : 0) + (2L << 30); }
    public static void Install(string folder, AskJob stop, Action<string, int> says)
    {
        string home = Home(folder); if (Exe(folder) == null) { if (!Environment.Is64BitOperatingSystem) throw new InvalidOperationException("Ollama necesita Windows de 64 bits."); }
        bool running = LocalChat.Open(LocalChat.OllamaPort); long free = new DriveInfo(Path.GetPathRoot(Path.GetFullPath(folder))).AvailableFreeSpace; if (!running && free < Needed(folder)) throw new InvalidOperationException("Hacen falta " + Data.Size(Needed(folder)) + " libres en el disco y quedan " + Data.Size(free) + ".");
        if (!running && Exe(folder) == null)
        {
            Directory.CreateDirectory(home); string zip = Path.Combine(home, "ollama-" + Version + ".zip"), raw = Path.Combine(home, "programa.tmp"); Download(zip, stop, at => says("Bajando Ollama", at)); if (stop.Cancel) return;
            says("Comprobando Ollama", -1); string sum; using (var by = SHA256.Create()) using (FileStream from = File.OpenRead(zip)) sum = BitConverter.ToString(by.ComputeHash(from)).Replace("-", "").ToLowerInvariant(); if (sum != Hash) { File.Delete(zip); throw new InvalidOperationException("Lo que bajó no es el Ollama oficial: lo borré. Probá de nuevo."); }
            if (stop.Cancel) return; says("Preparando Ollama", -1); if (Directory.Exists(raw)) Directory.Delete(raw, true); Directory.CreateDirectory(raw); Unpack(zip, raw); if (!File.Exists(Path.Combine(raw, "ollama.exe"))) throw new InvalidOperationException("No pude descomprimir Ollama."); Directory.Move(raw, Path.Combine(home, "programa")); File.Delete(zip);
        }
        if (stop.Cancel) return; if (!Start(folder)) throw new InvalidOperationException("Ollama no abrió. Probá de nuevo."); Pull(stop, at => { Touch(); says("Bajando el modelo", at); }); Touch(); if (!stop.Cancel) Records.Log(folder, "Asistente", "Modelo instalado", 0, Model);
    }
    // Si se corta, sigue desde donde quedó.
    private static void Download(string file, AskJob stop, Action<int> says)
    {
        ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12; string part = file + ".parte"; if (File.Exists(file)) return;
        for (int turn = 0; ; turn++)
            try
            {
                long had = File.Exists(part) ? new FileInfo(part).Length : 0; var ask = (HttpWebRequest)WebRequest.Create(Url); ask.UserAgent = "NitroSweep"; ask.Timeout = ask.ReadWriteTimeout = 60000; if (had > 0) ask.AddRange(had); stop.Request = ask;
                using (var answer = (HttpWebResponse)ask.GetResponse())
                {
                    bool more = answer.StatusCode == HttpStatusCode.PartialContent; if (!more) had = 0; long all = had + answer.ContentLength; int last = -1; var block = new byte[1 << 18];
                    using (Stream from = answer.GetResponseStream()) using (var to = new FileStream(part, more ? FileMode.Append : FileMode.Create, FileAccess.Write))
                    { int got; while ((got = from.Read(block, 0, block.Length)) > 0) { if (stop.Cancel) return; to.Write(block, 0, got); had += got; int now = all > had ? (int)(100 * had / all) : 100; if (now != last) says(last = now); } }
                    if (answer.ContentLength >= 0 && had < all) throw new IOException("incompleto");
                }
                File.Move(part, file); return;
            }
            catch (Exception fault)
            {
                if (stop.Cancel) return; var web = fault as WebException; var code = web == null ? null : web.Response as HttpWebResponse; if (code != null && code.StatusCode == HttpStatusCode.RequestedRangeNotSatisfiable) { File.Delete(part); if (turn < 4) continue; }
                if (turn >= 4 || !(fault is WebException || fault is IOException)) throw new InvalidOperationException("Se cortó la descarga. Probá de nuevo: sigo desde donde quedó."); Thread.Sleep(1500 * (turn + 1));
            }
            finally { stop.Request = null; }
    }
    private static void Unpack(string zip, string to)
    {
        string tar = Path.Combine(Environment.SystemDirectory, "tar.exe"); if (!File.Exists(tar)) throw new InvalidOperationException("Para instalar Ollama hace falta Windows 10 versión 1803 o una más nueva.");
        using (Process one = Process.Start(new ProcessStartInfo(tar, "-xf \"" + zip + "\" -C \"" + to + "\"") { UseShellExecute = false, CreateNoWindow = true })) { one.WaitForExit(); if (one.ExitCode != 0) throw new InvalidOperationException("No pude descomprimir Ollama."); }
    }
    // Ollama baja el modelo por partes, comprueba cada una y retoma solo lo que falte.
    public static void Pull(AskJob stop, Action<int> says)
    {
        for (int turn = 0; ; turn++)
            try
            {
                HttpWebRequest ask = LocalChat.Make(LocalChat.OllamaPort, "/api/pull", Data.Write(new Hashtable { { "model", Model }, { "stream", true } }), 120000); stop.Request = ask; var done = new Dictionary<string, long>(); int last = -1;
                using (WebResponse answer = ask.GetResponse()) using (var reader = new StreamReader(answer.GetResponseStream(), Encoding.UTF8))
                {
                    string line; while ((line = reader.ReadLine()) != null)
                    {
                        if (stop.Cancel) return; if (!line.StartsWith("{", StringComparison.Ordinal)) continue; var part = Data.Parse(line) as Hashtable; if (part == null) continue; if (part["error"] != null) throw new IOException(Read_.Text(part["error"])); if (part["status"] as string == "success") return;
                        string what = part["digest"] as string; if (what == null) continue; done[what] = Data.Long(part["completed"]); int now = (int)Math.Min(99, 100 * done.Values.Sum() / ModelBytes); if (now > last) says(last = now);
                    }
                }
                throw new IOException("incompleto");
            }
            catch (Exception fault) { if (stop.Cancel) return; if (turn >= 4 || !(fault is WebException || fault is IOException)) throw new InvalidOperationException("No pude bajar el modelo. Probá de nuevo: sigo desde donde quedó."); Thread.Sleep(1500 * (turn + 1)); }
            finally { stop.Request = null; }
    }

    // ---- Sacarlo: solo lo que bajó la app

    public static long Bytes(string folder) { return Directory.Exists(Home(folder)) ? FileTools.Measure(Home(folder), 0).Bytes : 0; }
    public static void Remove(string folder)
    {
        Stop(); string home = Home(folder); if (!Directory.Exists(home)) return; if (Mover.IsLink(home)) { Directory.Delete(home); return; }
        for (int i = 0; ; i++) try { Directory.Delete(home, true); break; } catch (Exception fault) { if (i >= 10 || !(fault is IOException || fault is UnauthorizedAccessException)) throw; Thread.Sleep(300); } Records.Log(folder, "Asistente", "Modelo borrado", 0, Model);
    }

    [StructLayout(LayoutKind.Sequential)] private struct BasicLimits { public long A, B; public uint Flags; public UIntPtr Min, Max; public uint Count; public UIntPtr Affinity; public uint Priority, Scheduling; }
    [StructLayout(LayoutKind.Sequential)] private struct Limits { public BasicLimits Basic; public ulong I1, I2, I3, I4, I5, I6; public UIntPtr M1, M2, M3, M4; }
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] private static extern IntPtr CreateJobObject(IntPtr security, string name);
    [DllImport("kernel32.dll")] private static extern bool SetInformationJobObject(IntPtr job, int kind, ref Limits limits, int size);
    [DllImport("kernel32.dll")] private static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);
    [DllImport("kernel32.dll")] private static extern bool CloseHandle(IntPtr handle);
}
