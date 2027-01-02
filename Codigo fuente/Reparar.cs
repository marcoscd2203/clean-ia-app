using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;

// Reparaciones de Windows con sus propias herramientas: de a una, a pedido, y comprobando cómo quedó.
public sealed class RepairJob { public string Id = "", Name = "", When = "", Time = ""; public bool Restart; }
public static class Repair
{
    public static readonly RepairJob[] All = {
        new RepairJob { Id = "archivos", Name = "Archivos de Windows", When = "Errores raros, ventanas que no abren o Windows que se cierra solo. Compara cada archivo de Windows con el original y cambia los dañados.", Time = "10 a 30 min" },
        new RepairJob { Id = "disco", Name = "Errores del disco de Windows", When = "Archivos que no se pueden abrir o copiar. Lo revisa sin reiniciar; si encuentra algo, Windows lo arregla en el próximo encendido.", Time = "1 a 10 min" },
        new RepairJob { Id = "red", Name = "Conexión a internet", When = "Hay señal pero no abre páginas. Borra las direcciones guardadas y deja la conexión de Windows como de fábrica. Una VPN puede necesitar que la reinstales.", Time = "1 min", Restart = true },
        new RepairJob { Id = "iconos", Name = "Íconos en blanco o cambiados", When = "Los íconos se ven mal. Le pide a Windows que los arme de nuevo.", Time = "unos segundos" }
    };
    private static int Go(string exe, string arguments)
    {
        string file = Path.Combine(Environment.SystemDirectory, exe); using (Process one = Process.Start(new ProcessStartInfo(file, arguments) { UseShellExecute = false, CreateNoWindow = true })) { one.WaitForExit(); return one.ExitCode; }
    }
    private static string Log { get { return Path.Combine(Path.GetDirectoryName(Environment.SystemDirectory), @"Logs\CBS\CBS.log"); } }
    private static long Size(string file) { try { return new FileInfo(file).Length; } catch (Exception) { return 0; } }
    private static string Since(string file, long start) { try { using (var stream = new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete)) { if (start > 0 && start <= stream.Length) stream.Position = start; using (var reader = new StreamReader(stream, Encoding.UTF8)) return reader.ReadToEnd(); } } catch (Exception) { return ""; } }
    // El código de salida de la revisión no alcanza: el registro de Windows dice qué arregló y qué no. Está siempre en inglés.
    public static string Judge(string log)
    {
        string[] lines = Regex.Split(log ?? "", "\r?\n").Where(one => one.Contains("[SR]")).ToArray(); Func<string, bool> any = what => lines.Any(one => Regex.IsMatch(one, what)); if (!any(@"\bVerify")) return "nada"; if (any(@"\b(Cannot repair member|Could not reproject corrupted)\b")) return "falta"; return any(@"\b(Repairing corrupted|Repaired file)\b") ? "arreglado" : "sano";
    }
    // Con permiso de administrador. Devuelve «ok|resultado» o el código que dio Windows.
    public static string Run(string what)
    {
        if (what == "archivos") { int image = Go("Dism.exe", "/Online /Cleanup-Image /RestoreHealth /NoRestart /Quiet"); long start = Size(Log); int code = Go("sfc.exe", "/scannow"); string log = Since(Log, start); string found = Judge(log); if (found == "nada") return "ok|" + (code == 0 && (image == 0 || image == 3010) ? "sano" : "codigo " + code); return "ok|" + found; }
        if (what == "disco") { int code = Go("chkdsk.exe", Path.GetPathRoot(Environment.SystemDirectory).TrimEnd('\\') + " /scan"); return "ok|" + (code == 0 ? "sano" : code <= 2 ? "arreglado" : "falta"); }
        if (what == "red") { Go("ipconfig.exe", "/flushdns"); int code = Go("netsh.exe", string.Join(" ", "winsock", "reset")); return "ok|" + (code == 0 ? "listo" : "codigo " + code); }
        throw new InvalidOperationException("Pedido desconocido.");
    }
    public static string Icons() { int code = Go("ie4uinit.exe", "-show"); return "ok|" + (code == 0 ? "listo" : "codigo " + code); }
    public static string Say(RepairJob job, string answer)
    {
        if (answer == null || !answer.StartsWith("ok|", StringComparison.Ordinal)) return "No se pudo: " + (string.IsNullOrEmpty(answer) ? "Windows no contestó" : answer) + "."; string end = answer.Substring(3);
        if (end == "sano") return "Está sano: no hizo falta arreglar nada."; if (end == "arreglado") return job.Id == "disco" ? "Encontró errores y los arregló." : "Había archivos dañados y los arregló. Reiniciá la compu para terminar."; if (end == "falta") return job.Id == "disco" ? "Encontró errores. Reiniciá la compu para que Windows los arregle, y copiá antes lo importante." : "Quedaron archivos dañados que Windows no pudo arreglar solo. Suele hacer falta reinstalar Windows encima, sin perder tus cosas.";
        return end == "listo" ? job.Restart ? "Listo. Reiniciá la compu para terminar." : "Listo." : "Windows terminó con un aviso (" + end + "). Probá de nuevo después de reiniciar.";
    }
}
