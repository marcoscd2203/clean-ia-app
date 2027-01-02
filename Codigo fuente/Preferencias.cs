// Lo que hay detrás de la página Ajustes: niveles, la IA local, exportar e importar, el clic derecho, arrancar con Windows y las novedades. Lo mismo que el motor.
using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using Microsoft.Win32;

public sealed class ModelState { public bool Installed, Active; public int Examples, Missing; public long Bytes; }
public sealed class ReleaseNote { public Version Version; public List<string> Changes = new List<string>(); }

public static class Preferences
{
    public const string Site = "https://github.com/marcoscd2203/clean-ia-app"; private const int MinExamples = 8;
    // Internos, en el orden en que se muestran, con su nombre.
    public static readonly string[] Levels = { "Automatico", "Sugerido", "Nunca" }, LevelNames = { "Automático", "Sugerido", "Nunca" };
    // De esta PC: no viajan en una exportación ni se pisan al importar.
    private static readonly string[] machine = { "LimitesSubida", "AsistentePermiso", "UltimaAutoLimpieza", "UltimoAvisoSugerencias", "UltimoAnalisis", "UltimoAvisoDefender", "UltimoAvisoBar", "UltimaBusquedaActualizacion", "ActualizacionFallida", "InstalacionesIA", "UltimoResumenMensual", "Ventana", "Administrador", "VersionOmitida", "UltimoAvisoDisco", "UltimoResumenSemanal", "Limitados", "Tareas" };
    // Los que empiezan vacíos: también se importan.
    private static readonly string[] empty = { "CarpetasVigiladas", "TemaOscuro", "UltimaVersionVista", "AnalisisVisto", "UltimoAvisoCalor", "UltimoAvisoOptimizar", "UltimoAvisoCierre" };
    // Las pruebas usan claves propias.
    public static string[] Verbs = { @"Software\Classes\Directory\shell\LimpiadorIA", @"Software\Classes\Drive\shell\LimpiadorIA" }; public static string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";

    private static Hashtable Empty() { return new Hashtable(StringComparer.CurrentCultureIgnoreCase); }
    private static string LearnFile(string folder) { return Path.Combine(folder, "aprendizaje.json"); }
    private static string ModelFile(string folder) { return Path.Combine(folder, "ia", "modelo.json"); }

    // ---- Niveles

    public static bool IsCache(string id) { return Cleaner.Categories.Any(one => one[0] == id); }
    public static bool OnlyAsk(string id) { return IsCache(id) ? Cleaner.OnlyAsk(id) : Suggester.AlwaysAsk(id); }
    // Fotos parecidas y videos repetidos se buscan con un botón: no tienen nivel.
    public static List<string[]> Kinds() { return Cleaner.Categories.Concat(Suggester.Categories).Where(one => one[0] != "parecidas" && one[0] != "videos").ToList(); }
    public static string Level(Hashtable settings, string id)
    {
        var levels = settings["Niveles"] as Hashtable; string level = levels == null ? null : levels[id] as string; if (level == "Automatico" && OnlyAsk(id)) return "Sugerido"; if (Array.IndexOf(Levels, level) >= 0) return level;
        string[] own = Cleaner.Categories.FirstOrDefault(one => one[0] == id); return own == null ? "Sugerido" : own[2];
    }
    public static void SetLevel(string folder, string id, string level)
    {
        if (Array.IndexOf(Levels, level) < 0 || !Kinds().Exists(one => one[0] == id) || (level == "Automatico" && OnlyAsk(id))) throw new ArgumentException("Nivel desconocido.");
        Data.Update(Options.Place(folder), old => { Hashtable all = old as Hashtable ?? Empty(), levels = all["Niveles"] as Hashtable ?? Empty(); levels[id] = level; all["Niveles"] = levels; return all; });
    }

    // ---- Carpetas vigiladas y excluidas

    // Las que se vigilan si nunca las tocaste: Escritorio y Descargas.
    public static List<string> Folders(string folder, Hashtable settings, string name)
    {
        if (settings.ContainsKey(name) || name != "CarpetasVigiladas") return Data.Many(settings[name]).OfType<string>().Where(one => one.Length > 0).ToList(); return new[] { Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), new Cleaner(folder).downloads }.Where(Directory.Exists).ToList();
    }
    public static void Folder(string folder, string name, string path, bool add)
    {
        Data.Update(Options.Place(folder), old => { Hashtable all = old as Hashtable ?? Empty(); List<string> some = Folders(folder, all, name); bool there = some.Exists(one => Programs.Same(one, path)); if (add && !there) some.Add(path); if (!add) some.RemoveAll(one => Programs.Same(one, path)); all[name] = some.Cast<object>().ToArray(); return all; });
    }

    // ---- La IA local

    public static ModelState Model(string folder)
    {
        string file = ModelFile(folder); var made = new ModelState { Installed = File.Exists(file) }; if (!made.Installed) { made.Missing = MinExamples; return made; }
        made.Examples = (int)Data.Long(Data.Read(file)["Ejemplos"]); made.Bytes = new FileInfo(file).Length; made.Active = made.Examples >= MinExamples; made.Missing = Math.Max(0, MinExamples - made.Examples); return made;
    }
    private static Hashtable Blank() { Hashtable made = Empty(); made["Pesos"] = Empty(); made["Ejemplos"] = 0; made["Instalada"] = DateTime.Now.ToString("o"); return made; }
    // Instalar es crear el modelo vacío. Lo que aprendió una versión vieja, guardado en otro lado, pasa al archivo nuevo.
    public static void Install(string folder)
    {
        if (!File.Exists(ModelFile(folder)))
        {
            Hashtable model = Blank(), learned = Data.Read(LearnFile(folder)); var legacy = learned["Modelo"] as Hashtable;
            if (legacy != null && legacy["Pesos"] is Hashtable) { model["Pesos"] = legacy["Pesos"]; model["Ejemplos"] = (int)Data.Long(legacy["Ejemplos"]); }
            Data.Update(ModelFile(folder), old => model); Unload(folder);
        }
        Records.Log(folder, "IA", "Instalada", 0, "Modelo local creado");
    }
    public static void Uninstall(string folder)
    {
        string file = ModelFile(folder), place = Path.GetDirectoryName(file); if (Directory.Exists(place)) { if (Mover.IsLink(place)) Directory.Delete(place); else Directory.Delete(place, true); }
        Unload(folder); Records.Log(folder, "IA", "Desinstalada", 0, "Modelo local borrado");
    }
    private static void Unload(string folder) { string file = LearnFile(folder); if (File.Exists(file) && Data.Read(file).ContainsKey("Modelo")) Data.Update(file, old => { var all = (Hashtable)old; all.Remove("Modelo"); return all; }); }
    public static void Forget(string folder) { if (File.Exists(LearnFile(folder))) File.Delete(LearnFile(folder)); if (File.Exists(ModelFile(folder))) { Hashtable model = Blank(); Data.Update(ModelFile(folder), old => model); } }

    // ---- Llevar los ajustes a otra PC

    private static Hashtable Learned(string folder) { Hashtable made = Data.Read(LearnFile(folder)); foreach (string name in new[] { "Rechazos", "Aceptaciones", "Promociones" }) if (!(made[name] is Hashtable)) made[name] = Empty(); if (File.Exists(ModelFile(folder))) made["Modelo"] = Data.Read(ModelFile(folder)); return made; }
    public static void Export(string folder, string path)
    {
        Hashtable settings = Options.Read(folder), made = Empty(); foreach (string name in machine) settings.Remove(name);
        // «Programa» conserva el nombre viejo: así los ajustes se importan igual en cualquier versión.
        made["Programa"] = "Clean IA App"; made["Formato"] = 1; made["Fecha"] = DateTime.Now.ToString("o"); made["Ajustes"] = settings; made["Aprendizaje"] = Learned(folder); made["Optimizar"] = new Tweaker(folder).Changes().Select(one => (object)one.Id).ToArray();
        File.WriteAllText(path, Data.Write(made), new UTF8Encoding(false));
    }
    private static Hashtable Package(string path)
    {
        Hashtable made = null; try { made = Data.Parse(File.ReadAllText(path)) as Hashtable; } catch (Exception) { }
        if (made == null || !string.Equals(made["Programa"] as string, "Clean IA App", StringComparison.OrdinalIgnoreCase) || !(made["Ajustes"] is Hashtable)) throw new InvalidDataException("Ese archivo no es una exportación de NitroSweep."); return made;
    }
    public static void Import(string folder, string path)
    {
        Hashtable package = Package(path), brought = (Hashtable)package["Ajustes"], usual = Options.Read(folder); foreach (string name in empty) if (!usual.ContainsKey(name)) usual[name] = null;
        Data.Update(Options.Place(folder), old => { Hashtable all = old as Hashtable ?? Empty(); foreach (DictionaryEntry one in brought) if (usual.ContainsKey(one.Key) && !machine.Contains((string)one.Key, StringComparer.OrdinalIgnoreCase)) all[one.Key] = one.Value; return all; });
        var learned = package["Aprendizaje"] as Hashtable; if (learned == null) return; var model = learned["Modelo"] as Hashtable; learned.Remove("Modelo"); Data.Update(LearnFile(folder), old => learned); if (model != null && File.Exists(ModelFile(folder))) Data.Update(ModelFile(folder), old => model);
    }
    // Los de Optimizar que trae el archivo y acá todavía no están.
    public static List<TweakState> Brought(string folder, string path)
    {
        List<string> ids = Data.Many(Package(path)["Optimizar"]).OfType<string>().ToList(); return ids.Count == 0 ? new List<TweakState>() : new Tweaker(folder).States(null, ids).FindAll(one => one.Pending.Count > 0);
    }

    // ---- Windows

    public static bool InMenu() { using (RegistryKey key = Registry.CurrentUser.OpenSubKey(Verbs[0] + @"\command")) return key != null; }
    public static void Menu(bool on, string exe)
    {
        foreach (string path in Verbs)
        {
            if (!on) { Registry.CurrentUser.DeleteSubKeyTree(path, false); continue; }
            using (RegistryKey key = Registry.CurrentUser.CreateSubKey(path)) { key.SetValue("", "Analizar con NitroSweep"); key.SetValue("Icon", "\"" + exe + "\",0"); using (RegistryKey command = key.CreateSubKey("command")) command.SetValue("", "\"" + exe + "\" --analizar \"%V\""); }
        }
    }
    public static void WithWindows(bool on, string exe)
    {
        try { using (RegistryKey key = Registry.CurrentUser.CreateSubKey(RunKey)) if (on && exe.Length > 0) key.SetValue("LimpiadorIA", "\"" + exe + "\" --bandeja"); else if (!on) key.DeleteValue("LimpiadorIA", false); } catch (Exception) { }
    }
    // Con la clave de otra cuenta miraría los archivos de esa cuenta.
    public static bool CanElevate() { using (var me = System.Security.Principal.WindowsIdentity.GetCurrent()) return me.Claims.Any(one => one.Value == "S-1-5-32-544"); }

    // ---- Novedades: las de esta versión, o todas desde la que tenías.

    public static List<ReleaseNote> Notes(string text, string current, string since)
    {
        Version now, from; var all = new List<ReleaseNote>(); if (!Version.TryParse(current, out now)) return all; Version.TryParse(since ?? "", out from); ReleaseNote note = null;
        foreach (string line in Regex.Split(text ?? "", "\r?\n"))
        {
            Match head = Regex.Match(line, @"^##\s+v?(\d+\.\d+\.\d+)"); if (head.Success) { all.Add(note = new ReleaseNote { Version = new Version(head.Groups[1].Value) }); continue; }
            Match item = Regex.Match(line, @"^\s*-\s+(.+)$"); if (note != null && item.Success) note.Changes.Add(item.Groups[1].Value.Trim());
        }
        return all.Where(one => one.Changes.Count > 0 && one.Version <= now && (from != null ? one.Version > from : one.Version == now)).OrderByDescending(one => one.Version).ToList();
    }
}
