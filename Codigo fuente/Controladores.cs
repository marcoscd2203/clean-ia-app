using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Text.RegularExpressions;

// Copia de los controladores que no vienen con Windows, para reponerlos después de reinstalar. La hace y la repone la herramienta del propio Windows (pnputil).

public sealed class DriverCopy { public string Path = ""; public DateTime Date; public int Count; public long Bytes; }

public static class DriverVault
{
    private const string stamp = "yyyy-MM-dd HH-mm-ss", sign = "nitrosweep-controladores.txt", working = ".copiando"; private const int keep = 2;

    public static string Home(string root) { return Path.Combine(root, "NitroSweep", "Controladores", Environment.MachineName); }
    // Cuánto ocupan hoy, para avisar antes si no entran.
    public static long Needed() { return Needed(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), @"System32\DriverStore\FileRepository"), Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "INF")); }
    public static long Needed(string store, string infs)
    {
        // Los de otros fabricantes son los oemNN.inf. En el depósito, su carpeta empieza con el nombre original, que solo se sabe abriéndolos: alcanza con contar las carpetas grandes.
        long bytes = 0; int count = 0; try { count = Directory.GetFiles(infs, "oem*.inf").Length; } catch (Exception) { } if (count == 0) return 0;
        var sizes = new List<long>(); try { foreach (string one in Directory.GetDirectories(store)) sizes.Add(FileTools.Measure(one, 0).Bytes); } catch (Exception) { } sizes.Sort(); sizes.Reverse(); for (int i = 0; i < count && i < sizes.Count; i++) bytes += sizes[i]; return bytes;
    }

    // Las copias hechas por la app en ese disco, de la más nueva a la más vieja. Las de otra PC no: son otras piezas.
    public static List<DriverCopy> All(string root)
    {
        var found = new List<DriverCopy>(); string home = Home(root); if (!Directory.Exists(home)) return found;
        foreach (string one in Directory.GetDirectories(home)) { DateTime when; if (!DateTime.TryParseExact(Path.GetFileName(one), stamp, CultureInfo.InvariantCulture, DateTimeStyles.None, out when) || !File.Exists(Path.Combine(one, sign))) continue; found.Add(new DriverCopy { Path = one, Date = when, Count = Infs(one), Bytes = FileTools.Measure(one, 0).Bytes }); }
        found.Sort((a, b) => b.Date.CompareTo(a.Date)); return found;
    }
    private static int Infs(string place) { int count = 0; foreach (string one in Directory.GetDirectories(place)) if (Directory.GetFiles(one, "*.inf").Length > 0) count++; return count; }

    // Pide permiso una vez. Se escribe en una carpeta aparte y recién al final toma su nombre: una copia a medias nunca parece buena.
    public static DriverCopy Save(string folder, string root, DateTime now, Func<string, string> export = null)
    {
        string home = Home(root), target = Path.Combine(home, now.ToString(stamp, CultureInfo.InvariantCulture)), part = target + working; Directory.CreateDirectory(home);
        foreach (string old in Directory.GetDirectories(home, "*" + working)) FileTools.DeleteTree(old); Directory.CreateDirectory(part);
        try
        {
            string why = export != null ? export(part) : Raised.Ask(folder, "controladores-copiar", new object[] { new System.Collections.Hashtable { { "Carpeta", part } } })[0]; if (!string.IsNullOrEmpty(why)) throw new InvalidOperationException(why);
            int count = Infs(part); if (count == 0) throw new InvalidOperationException("Windows no copió ningún controlador."); File.WriteAllText(Path.Combine(part, sign), "NitroSweep · " + count); Directory.Move(part, target);
            var made = new DriverCopy { Path = target, Date = now, Count = count, Bytes = FileTools.Measure(target, 0).Bytes };
            // Quedan las dos últimas. Solo se borra lo que lleva la marca de la app.
            List<DriverCopy> all = All(root); for (int i = keep; i < all.Count; i++) FileTools.DeleteTree(all[i].Path);
            Records.Log(folder, "Copia de controladores", count + (count == 1 ? " controlador" : " controladores"), 0, "-> " + target); return made;
        }
        catch { try { FileTools.DeleteTree(part); } catch (Exception) { } throw; }
    }
    // Windows compara cada uno con lo que hay: si ya tiene una versión mejor, deja esa.
    public static string Back(string folder, DriverCopy copy)
    {
        string why = Raised.Ask(folder, "controladores-reponer", new object[] { new System.Collections.Hashtable { { "Carpeta", copy.Path } } })[0]; if (string.IsNullOrEmpty(why)) Records.Log(folder, "Controladores repuestos", copy.Count + (copy.Count == 1 ? " controlador" : " controladores"), 0, "<- " + copy.Path); return why ?? "";
    }

    // ---- Con permiso de administrador. Revisa la carpeta acá mismo: solo una de las que arma esta app.

    public static bool Allowed(string path, bool back)
    {
        string name; try { if (!string.Equals(Path.GetFullPath(path), path, StringComparison.OrdinalIgnoreCase) || path.IndexOf('"') >= 0) return false; name = Path.GetFileName(path); } catch (Exception) { return false; }
        return Regex.IsMatch(path, @"^[A-Za-z]:\\NitroSweep\\Controladores\\[^\\]+\\[^\\]+$", RegexOptions.IgnoreCase) && Regex.IsMatch(name, @"^\d{4}-\d\d-\d\d \d\d-\d\d-\d\d" + (back ? "$" : Regex.Escape(working) + "$")) && Directory.Exists(path);
    }
    public static string Export(string path) { if (!Allowed(path, false)) throw new InvalidOperationException("Carpeta no permitida."); return Tool("/export-driver * \"" + path + "\"", code => code == 0, "Windows no pudo copiar los controladores"); }
    // 259: no había nada mejor que lo instalado. 3010: falta reiniciar.
    public static string Install(string path) { if (!Allowed(path, true)) throw new InvalidOperationException("Carpeta no permitida."); return Tool("/add-driver \"" + Path.Combine(path, "*.inf") + "\" /subdirs /install", code => code == 0 || code == 259 || code == 3010, "Windows no pudo reponer los controladores"); }
    private static string Tool(string arguments, Predicate<int> good, string bad)
    {
        // Con el nombre completo: así nadie puede poner otro pnputil adelante.
        using (Process one = Process.Start(new ProcessStartInfo(Path.Combine(Environment.SystemDirectory, "pnputil.exe"), arguments) { UseShellExecute = false, CreateNoWindow = true })) { one.WaitForExit(); return good(one.ExitCode) ? "" : bad + " (código " + one.ExitCode + ")."; }
    }
}
