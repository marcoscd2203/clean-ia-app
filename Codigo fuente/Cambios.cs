using System;
using System.Collections;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;
using Microsoft.Win32;

// Qué cambió en la PC: una foto por día de lo instalado y de lo que arranca, y se anota solo la diferencia.
// What: Nuevo, Cambió o Quitado. Since: la foto anterior; el cambio fue entre esas dos fechas.
public sealed class PcChange { public DateTime When, Since; public string Kind = "", What = "", Name = "", Before = "", Now = ""; }

public static class ChangeLog
{
    public const int Most = 400, Days = 180;
    private static string File_(string folder) { return Path.Combine(folder, "cambios.json"); }

    // La foto: «tipo|id» con «nombre, tabulación, versión o detalle». Sale casi todo del registro, sin abrir ningún programa.
    public static Dictionary<string, string> Look()
    {
        var made = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase); foreach (Action<Dictionary<string, string>> part in new Action<Dictionary<string, string>>[] { Apps, Drivers, Services, Starts, Jobs, System_ }) try { part(made); } catch (Exception) { } return made;
    }
    private static string Text(RegistryKey key, string name) { object value = key.GetValue(name); return value == null ? "" : Convert.ToString(value, CultureInfo.InvariantCulture).Replace('\t', ' ').Trim(); }
    private static void Each(RegistryKey root, string path, Action<string, RegistryKey> act) { using (RegistryKey all = root.OpenSubKey(path)) if (all != null) foreach (string name in all.GetSubKeyNames()) try { using (RegistryKey one = all.OpenSubKey(name)) if (one != null) act(name, one); } catch (Exception) { } }
    private static void Apps(Dictionary<string, string> made)
    {
        const string at = @"Software\Microsoft\Windows\CurrentVersion\Uninstall"; Action<string, RegistryKey> add = (id, one) => { string name = Text(one, "DisplayName"); if (name.Length == 0 || Text(one, "SystemComponent") == "1" || Text(one, "ParentKeyName").Length > 0) return; made[string.Join("|", "programa", id)] = name + "\t" + Text(one, "DisplayVersion"); };
        foreach (RegistryView view in new[] { RegistryView.Registry64, RegistryView.Registry32 }) using (RegistryKey root = RegistryKey.OpenBaseKey(RegistryHive.LocalMachine, view)) Each(root, at, add); Each(Registry.CurrentUser, at, add);
    }
    private static void Drivers(Dictionary<string, string> made)
    {
        const string at = @"SYSTEM\CurrentControlSet\Control\Class"; using (RegistryKey all = Registry.LocalMachine.OpenSubKey(at)) foreach (string kind in all.GetSubKeyNames()) Each(Registry.LocalMachine, at + "\\" + kind, (id, one) =>
        {
            string name = Text(one, "DriverDesc"), version = Text(one, "DriverVersion"), maker = Text(one, "ProviderName"); if (!Regex.IsMatch(id, @"^\d{4}$") || name.Length == 0 || version.Length == 0 || maker.Equals("Microsoft", StringComparison.OrdinalIgnoreCase)) return; made["controlador|" + kind + "|" + name] = name + "\t" + version;
        });
    }
    // Los de cada sesión llevan un código al final, y algunos actualizadores la versión en el nombre: no son servicios distintos.
    public static string Plain_(string name) { return Regex.Replace(Regex.Replace(name, "_[0-9a-f]{4,8}$", "", RegexOptions.IgnoreCase), @"\d+(\.\d+)+", "#"); }
    private static void Services(Dictionary<string, string> made)
    {
        Each(Registry.LocalMachine, @"SYSTEM\CurrentControlSet\Services", (id, one) =>
        {
            object type = one.GetValue("Type"), start = one.GetValue("Start"); if (!(type is int) || !(start is int) || ((int)type & 0x30) == 0 || ((int)type & 0xC0) != 0) return; string name = Text(one, "DisplayName"); if (name.Length == 0 || name.StartsWith("@")) name = Plain_(id); int how = (int)start;
            made["servicio|" + Plain_(id)] = Plain_(name) + "\t" + (how == 2 ? "automático" : how == 4 ? "deshabilitado" : "manual");
        });
    }
    private static void Starts(Dictionary<string, string> made)
    {
        foreach (string at in new[] { @"Software\Microsoft\Windows\CurrentVersion\Run", @"Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run" }) foreach (RegistryKey root in new[] { Registry.LocalMachine, Registry.CurrentUser }) using (RegistryKey key = root.OpenSubKey(at)) if (key != null) foreach (string name in key.GetValueNames()) if (name.Length > 0) made["arranque|" + name] = name + "\t";
        foreach (Environment.SpecialFolder one in new[] { Environment.SpecialFolder.Startup, Environment.SpecialFolder.CommonStartup }) { string place = Environment.GetFolderPath(one); if (place.Length > 0 && Directory.Exists(place)) foreach (string file in Directory.GetFiles(place)) if (!file.EndsWith("desktop.ini", StringComparison.OrdinalIgnoreCase)) made["arranque|" + Path.GetFileName(file)] = Path.GetFileNameWithoutExtension(file) + "\t"; }
    }
    private static void Jobs(Dictionary<string, string> made) { foreach (Tasks.Own one in Tasks.Mine()) { string name = Regex.Replace(one.Name, @"[-_ ]?(S-1-[\d-]+|\{[0-9A-F-]{36}\})", "", RegexOptions.IgnoreCase); if (name.Length > 0) made["tarea|" + one.Path + Plain_(name)] = Plain_(name) + "\t" + (one.State == 1 ? "deshabilitada" : "activa"); } }
    private static void System_(Dictionary<string, string> made) { using (RegistryKey key = Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\Windows NT\CurrentVersion")) made["windows|version"] = string.Join("\t", "Windows", string.Join(" ", Text(key, "DisplayVersion"), string.Join(".", Text(key, "CurrentBuildNumber"), Text(key, "UBR"))).Trim()); }

    // Lo que hay de distinto. Un programa que al actualizarse cambia de identificador se anota como actualizado, no como quitado y nuevo.
    public static List<PcChange> Compare(Dictionary<string, string> was, Dictionary<string, string> now, DateTime since, DateTime when)
    {
        var made = new List<PcChange>(); Func<string, string, string, string, string, PcChange> note = (id, what, name, before, after) => new PcChange { When = when, Since = since, Kind = id.Substring(0, id.IndexOf('|')), What = what, Name = name, Before = before, Now = after }; Func<string, string[]> cut = text => { int at = text.IndexOf('\t'); return at < 0 ? new[] { text, "" } : new[] { text.Substring(0, at), text.Substring(at + 1) }; };
        // Si una parte no se pudo leer esta vez, no es que se haya quitado todo.
        var read = new HashSet<string>(now.Keys.Select(one => one.Substring(0, one.IndexOf('|')))); var had = new HashSet<string>(was.Keys.Select(one => one.Substring(0, one.IndexOf('|'))));
        foreach (var one in now) { string old; string[] b = cut(one.Value); if (!had.Contains(one.Key.Substring(0, one.Key.IndexOf('|')))) continue; if (!was.TryGetValue(one.Key, out old)) made.Add(note(one.Key, "Nuevo", b[0], "", b[1])); else { string[] a = cut(old); if (a[1] != b[1]) made.Add(note(one.Key, "Cambió", b[0], a[1], b[1])); } }
        foreach (var one in was) if (!now.ContainsKey(one.Key) && read.Contains(one.Key.Substring(0, one.Key.IndexOf('|')))) { string[] a = cut(one.Value); PcChange twin = made.Find(x => x.What == "Nuevo" && x.Kind == "programa" && one.Key.StartsWith("programa|", StringComparison.Ordinal) && Bare(x.Name) == Bare(a[0])); if (twin != null) { twin.What = "Cambió"; twin.Before = a[1]; } else made.Add(note(one.Key, "Quitado", a[0], a[1], "")); }
        made.RemoveAll(one => one.What == "Cambió" && one.Before == one.Now); return made;
    }
    private static string Bare(string name) { return Regex.Replace(name, @"[\d.]+|\s+", "").ToLowerInvariant(); }

    public static bool Due(string folder, DateTime now) { try { return !File.Exists(File_(folder)) || (now - File.GetLastWriteTime(File_(folder))).TotalHours >= 20; } catch (Exception) { return false; } }
    // Saca la foto, anota lo nuevo y devuelve cuántos cambios hubo. La primera vez solo guarda la foto.
    public static int Update(string folder, Dictionary<string, string> shot, DateTime now)
    {
        int count = 0; if (shot.Count == 0) return 0;
        Data.Update(File_(folder), raw =>
        {
            var saved = raw as Hashtable ?? new Hashtable(StringComparer.CurrentCultureIgnoreCase); List<Hashtable> rows = Read_.Tables(saved["Cambios"]); var photo = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase); foreach (object one in Data.Many(saved["Foto"])) { string line = one as string ?? ""; int at = line.IndexOf('\t'); if (at > 0) photo[line.Substring(0, at)] = line.Substring(at + 1); }
            if (photo.Count > 0) foreach (PcChange one in Compare(photo, shot, Read_.When(saved["Fecha"]), now)) { rows.Add(new Hashtable { { "Fecha", now.ToString("o") }, { "Desde", one.Since.ToString("o") }, { "Tipo", one.Kind }, { "Que", one.What }, { "Nombre", one.Name }, { "Antes", one.Before }, { "Ahora", one.Now } }); count++; }
            // Lo que no se pudo leer conserva la foto anterior.
            var read = new HashSet<string>(shot.Keys.Select(one => one.Substring(0, one.IndexOf('|')))); foreach (var one in photo) if (!read.Contains(one.Key.Substring(0, one.Key.IndexOf('|')))) shot[one.Key] = one.Value;
            rows.RemoveAll(one => (now - Read_.When(one["Fecha"])).TotalDays > Days); return new Hashtable { { "Fecha", now.ToString("o") }, { "Foto", shot.Select(one => (object)(one.Key + "\t" + one.Value)).ToArray() }, { "Cambios", Read_.Last(rows, Most).ToArray<object>() } };
        });
        return count;
    }
    // Lo anotado, de lo último a lo primero, junto con lo que cambió la propia app.
    public static List<PcChange> All(string folder)
    {
        var made = new List<PcChange>(); foreach (Hashtable one in Read_.Tables(Data.Read(File_(folder))["Cambios"])) made.Add(new PcChange { When = Read_.When(one["Fecha"]), Since = Read_.When(one["Desde"]), Kind = Read_.Text(one["Tipo"]), What = Read_.Text(one["Que"]), Name = Read_.Text(one["Nombre"]), Before = Read_.Text(one["Antes"]), Now = Read_.Text(one["Ahora"]) });
        try { foreach (DatedChange one in BootBook.Changes(folder)) made.Add(new PcChange { When = one.Date, Since = one.Date, Kind = "ajuste", What = "Cambió", Name = one.Name }); } catch (Exception) { } return made.OrderByDescending(one => one.When).ToList();
    }
    // Lo que cambió en los días antes de una falla. Es una pista, no una prueba. Los servicios y las tareas no: cambian solos.
    public static List<PcChange> Near(List<PcChange> all, DateTime failed, int days = 3) { return all.FindAll(one => one.Since <= failed && one.When >= failed.AddDays(-days) && one.What != "Quitado" && Array.IndexOf(new[] { "programa", "controlador", "windows", "ajuste" }, one.Kind) >= 0).OrderBy(one => one.Kind == "controlador" || one.Kind == "windows" ? 0 : 1).ThenByDescending(one => one.When).ToList(); }
    public static string Title(string kind) { switch (kind) { case "programa": return "Programa"; case "controlador": return "Controlador"; case "servicio": return "Servicio"; case "arranque": return "Arranque"; case "tarea": return "Tarea"; case "windows": return "Windows"; default: return "Ajuste mío"; } }
}
