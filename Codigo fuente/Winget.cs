using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;

// El instalador de aplicaciones de Windows: qué hay para actualizar, volver a instalar y buscar. Lo mismo que el motor.
public sealed class WingetApp { public string Program, Name, Id, Version, New; public bool Exact, Ok; public string Why = ""; }

public static class Winget
{
    public static string Place()
    {
        string own = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), @"Microsoft\WindowsApps\winget.exe"); if (File.Exists(own)) return own;
        foreach (string dir in (Environment.GetEnvironmentVariable("Path") ?? "").Split(';')) try { string file = Path.Combine(dir.Trim().Trim('"'), "winget.exe"); if (File.Exists(file)) return file; } catch (Exception) { } return null;
    }
    // Escribe en UTF-8: leído de otra forma, un nombre con acentos corre las columnas de su renglón.
    private static string[] Run(string arguments, out int code)
    {
        string file = Place(); if (file == null) throw new InvalidOperationException("Esta PC no tiene winget, el instalador de aplicaciones de Windows. Se consigue gratis en la Microsoft Store como «Instalador de aplicación».");
        using (Process one = Process.Start(new ProcessStartInfo(file, arguments) { UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true, StandardOutputEncoding = Encoding.UTF8 })) { string text = one.StandardOutput.ReadToEnd(); one.WaitForExit(); code = one.ExitCode; return Array.ConvertAll(text.Split('\n'), line => line.TrimEnd('\r')); }
    }
    private static string Reason(int code)
    {
        switch (code) { case 0: return ""; case -1978335189: return "ya estaba al día"; case -1978335135: return "ya estaba instalada"; case -1978335212: return "winget ya no la encuentra"; case -1978334967: return "hay que cerrarla primero"; case -1978334966: return "hay que reiniciar la compu para terminar"; case -1978335215: return "no diste permiso"; default: return "su instalador terminó con el código " + code; }
    }

    // Lee las tablas de winget (upgrade: 4 columnas o más; search: 3). Los títulos cambian con el idioma; la posición, no.
    public static List<WingetApp> Table(string[] lines, int least)
    {
        var found = new List<WingetApp>(); lines = Array.ConvertAll(lines, one => one.Substring(one.LastIndexOf('\r') + 1)); int rule = Array.FindIndex(lines, one => Regex.IsMatch(one, @"^-{10,}\s*$")); if (rule < 1) return found;
        var starts = new List<int>(); foreach (Match m in Regex.Matches(lines[rule - 1], @"\S+")) starts.Add(m.Index); if (starts.Count < least) return found;
        for (int i = rule + 1; i < lines.Length; i++)
        {
            // La tabla termina en el primer renglón vacío; después vienen el total y otras listas.
            string line = lines[i]; if (line.Trim().Length == 0) break; if (line.Length <= starts[least - 1]) continue;
            Func<int, string> cell = at => at >= starts.Count || starts[at] >= line.Length ? "" : line.Substring(starts[at], (at + 1 < starts.Count ? Math.Min(starts[at + 1], line.Length) : line.Length) - starts[at]).Trim();
            string id = cell(1); if (id.Length == 0 || Regex.IsMatch(id, @"[\s…]")) continue; found.Add(new WingetApp { Name = Regex.Replace(cell(0), "…$", ""), Id = id, Version = cell(2), New = cell(3) });
        }
        return found;
    }

    // La lista de lo instalado, para reponerla en otra instalación de Windows.
    public static void Export(string file) { int code; Run(string.Join(" ", "export", "-o", "\"" + file + "\"", "--source", "winget", "--accept-source-agreements", "--disable-interactivity"), out code); if (code != 0 && !File.Exists(file)) throw new InvalidOperationException("winget no pudo armar la lista (código " + code + ")."); }

    public static List<WingetApp> Upgrades() { int code; return Table(Run("upgrade --include-unknown --accept-source-agreements --disable-interactivity", out code), 4).FindAll(one => one.Id.IndexOf("CleanIA", StringComparison.OrdinalIgnoreCase) < 0); }

    // Busca los programas que se quitaron. Exact: el nombre es el mismo.
    public static List<WingetApp> Search(List<string> names, Action<string> says)
    {
        var all = new List<WingetApp>();
        foreach (string name in names)
        {
            string clean = Regex.Replace(Engine.CleanName(name), "[\"\\\\]", ""), token = Engine.Token(clean); if (clean.Trim().Length < 2) continue; says("Buscando " + clean + " en winget…"); int code; string[] lines = Run("search --name \"" + clean + "\" --source winget --accept-source-agreements --disable-interactivity", out code);
            if (code == -1978335212) continue; if (code != 0) throw new InvalidOperationException("winget no pudo buscar (código " + code + "). Fijate si hay internet y probá de nuevo.");
            List<WingetApp> some = Table(lines, 3); foreach (WingetApp one in some) { one.Program = name; one.Exact = Engine.Token(one.Name) == token; } some.Sort((a, b) => a.Exact != b.Exact ? (a.Exact ? -1 : 1) : a.Name.Length.CompareTo(b.Name.Length)); all.AddRange(some.GetRange(0, Math.Min(6, some.Count)));
        }
        return all;
    }

    // Instala o actualiza de a una. Algunas piden permiso de administrador: Windows pregunta por cada una.
    public static void Put(string folder, List<WingetApp> apps, bool update, Action<string> says)
    {
        foreach (WingetApp one in apps)
        {
            if (!Regex.IsMatch(one.Id, @"^[\w.+\-]+$")) throw new InvalidOperationException("Identificador no válido: " + one.Id); says((update ? "Actualizando " : "Instalando ") + one.Name + "…"); int code;
            Run((update ? "upgrade --id " + one.Id + " --exact" : "install --id " + one.Id + " --exact --source winget") + " --silent --accept-package-agreements --accept-source-agreements --disable-interactivity", out code); one.Ok = code == 0; one.Why = Reason(code);
            if (one.Ok) Records.Log(folder, update ? "Actualizada con winget" : "Reinstalada con winget", one.Name, 0, update ? one.Version + " -> " + one.New : one.Id + " " + one.Version);
        }
    }
    public static string Summary(string verb, List<WingetApp> apps) { List<WingetApp> bad = apps.FindAll(one => !one.Ok); return verb + " " + (apps.Count - bad.Count) + " de " + apps.Count + "." + (bad.Count > 0 ? " " + string.Join("; ", bad.ConvertAll(one => one.Name + ": " + one.Why).ToArray()) + "." : ""); }
}
