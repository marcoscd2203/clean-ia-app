using System;
using System.Collections;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Security;
using System.Text;
using System.Text.RegularExpressions;

// ---------------------------------------------------------------- Informe técnico: HTML y JSON, sin datos personales

public static class TechReport
{
    // Qué de lo revisado habla de cosas tuyas y no de la PC.
    private static readonly string[] personal = { "extensiones", "instalaciones", "copias", "juegos", "partidas" };
    public static Hashtable Gather(string folder, string version, List<Finding> rows)
    {
        var made = new Hashtable(StringComparer.Ordinal); made["Programa"] = "NitroSweep " + version; made["Fecha"] = DateTime.Now.ToString("yyyy-MM-dd HH:mm", CultureInfo.InvariantCulture);
        Action<string, Func<object>> part = (name, read) => { try { object value = read(); if (value != null) made[name] = value; } catch (Exception) { } }; Func<IEnumerable<Hashtable>, object> list = some => { object[] all = some.ToArray<object>(); return all.Length == 0 ? null : all; };
        part("Equipo", () => { Hardware pc = Hardware.Read(); return new Hashtable { { "Windows", WindowsDrift.Build() }, { "Procesador", pc.Processor }, { "Placa de video", pc.Card }, { "Memoria", pc.Ram + " GB" } }; });
        part("Memorias", () => list(LimitFacts.Read(new List<DriveState>()).Modules.Where(one => one.Bytes > 0).Select(one => new Hashtable { { "Tamaño", Data.Size(one.Bytes) }, { "Velocidad", one.Now + " MT/s" }, { "Modelo", one.Part.Trim() }, { "Lugar", one.Place.Trim() } })));
        part("Discos", () => list(Disks.Health().Select(one => new Hashtable { { "Nombre", one.Name }, { "Tipo", one.Kind }, { "Estado", Idioma.T(one.State) }, { "Desgaste", one.Wear.HasValue ? one.Wear + " %" : "" }, { "Grados", one.Heat.HasValue && one.Heat > 0 ? one.Heat + " °C" : "" }, { "Horas", one.Life != null ? one.Life.Hours.ToString() : "" } })));
        part("Espacio", () => list(DriveInfo.GetDrives().Where(one => one.IsReady && one.DriveType == DriveType.Fixed).Select(one => new Hashtable { { "Nombre", one.Name.TrimEnd('\\') }, { "Libre", Data.Size(one.AvailableFreeSpace) }, { "Total", Data.Size(one.TotalSize) } })));
        part("Revisión", () => list(rows.Where(one => Array.IndexOf(personal, one.Id) < 0).OrderBy(one => Array.IndexOf(new[] { "Mal", "Mirar", "Info", "Bien" }, one.State)).Select(one => new Hashtable { { "Nombre", Idioma.T(one.Name) }, { "Estado", Idioma.T(one.State) }, { "Resultado", Idioma.T(one.Result) }, { "Detalle", Idioma.T(one.Detail) } })));
        part("Fallas", () => list(CrashBook.Report().Take(40).Select(one => new Hashtable { { "Fecha", one.When.ToString("yyyy-MM-dd HH:mm", CultureInfo.InvariantCulture) }, { "Qué", Idioma.T(one.Kind) }, { "Nombre", one.Name }, { "Veces", one.Times.ToString() }, { "Detalle", Idioma.T(one.Text) } })));
        part("Cambios", () => list(ChangeLog.All(folder).Where(one => one.Kind != "programa" && (DateTime.Now - one.When).TotalDays <= 30).Take(60).Select(one => new Hashtable { { "Fecha", one.When.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture) }, { "Qué", Idioma.T(ChangeLog.Title(one.Kind)) + " · " + Idioma.T(one.What) }, { "Nombre", one.Name }, { "Antes", Idioma.T(one.Before) }, { "Ahora", Idioma.T(one.Now) } })));
        part("Ajustes", () => list(new Tweaker(folder).States(null).Where(one => one.Changed).Select(one => new Hashtable { { "Nombre", Idioma.T(one.Name) }, { "Ahora", Idioma.T(one.Now) } })));
        part("Errores", () => { object[] all = ErrorBook.Read(folder, 20).ToArray<object>(); return all.Length == 0 ? null : all; }); return (Hashtable)Clean(made);
    }
    // Tu usuario y el nombre de la PC se sacan de cada texto.
    private static object Clean(object value)
    {
        if (value is string) return ErrorBook.Hide((string)value); if (value is Hashtable) { var made = new Hashtable(StringComparer.Ordinal); foreach (DictionaryEntry one in (Hashtable)value) made[one.Key] = Clean(one.Value); return made; } if (value is object[]) return ((object[])value).Select(Clean).ToArray(); return value;
    }
    private static string Safe(string text) { return SecurityElement.Escape(text ?? ""); }
    public static string Page(Hashtable data)
    {
        string[][] shape = { new[] { "Memorias", "Tamaño", "Velocidad", "Modelo", "Lugar" }, new[] { "Discos", "Nombre", "Tipo", "Estado", "Desgaste", "Grados", "Horas" }, new[] { "Espacio", "Nombre", "Libre", "Total" }, new[] { "Revisión", "Estado", "Nombre", "Resultado", "Detalle" }, new[] { "Fallas", "Fecha", "Qué", "Nombre", "Veces", "Detalle" }, new[] { "Cambios", "Fecha", "Qué", "Nombre", "Antes", "Ahora" }, new[] { "Ajustes", "Nombre", "Ahora" } };
        var made = new List<string>(); var pc = data["Equipo"] as Hashtable; if (pc != null) made.Add(Section("Equipo", new[] { "Windows", "Procesador", "Placa de video", "Memoria" }.Select(name => "<tr><th>" + Safe(Idioma.T(name)) + "</th><td>" + Safe(Read_.Text(pc[name])) + "</td></tr>")));
        foreach (string[] one in shape) { List<Hashtable> rows = Read_.Tables(data[one[0]]); if (rows.Count == 0) continue; string[] names = one.Skip(1).ToArray(); made.Add(Section(one[0], new[] { "<tr>" + string.Concat(names.Select(name => "<th>" + Safe(Idioma.T(name)) + "</th>").ToArray()) + "</tr>" }.Concat(rows.Select(row => "<tr>" + string.Concat(names.Select(name => "<td>" + Safe(Read_.Text(row[name])) + "</td>").ToArray()) + "</tr>")))); }
        object[] errors = Data.Many(data["Errores"]); if (errors.Length > 0) made.Add("<section><h2>" + Safe(Idioma.T("Errores de la app")) + "</h2><pre>" + Safe(string.Join("\n", errors.Select(one => one as string).ToArray())) + "</pre></section>"); return Frame(Idioma.T("Informe técnico"), Read_.Text(data["Programa"]) + " · " + Read_.Text(data["Fecha"]), made);
    }
    private static string Section(string name, IEnumerable<string> rows) { return "<section><h2>" + Safe(Idioma.T(name)) + "</h2><table>" + string.Concat(rows.ToArray()) + "</table></section>"; }
    // Una página sola, sin nada de afuera, lista para imprimir.
    public static string Frame(string title, string when, IEnumerable<string> parts)
    {
        const string look = "body{font:14px/1.5 \"Segoe UI\",sans-serif;max-width:980px;margin:32px auto;padding:0 20px;color:#1c2430}h1{font-size:26px;margin:0}h2{font-size:17px;margin:0 0 10px}.when{color:#667;margin:2px 0 22px}section{border:1px solid #dde2ea;border-radius:12px;padding:16px 20px;margin:14px 0}table{width:100%;border-collapse:collapse}tr{break-inside:avoid}th{text-align:left;font-weight:600;color:#667}th,td{padding:5px 10px 5px 0;border-bottom:1px solid #eef1f5;vertical-align:top}li{margin:8px 0}pre{white-space:pre-wrap;font-size:12px}";
        string name = Safe(title); return string.Join("", new[] { string.Join(" ", "<!DOCTYPE", "html><html><head><meta", "charset=\"utf-8\"><title>"), name, "</title><style>", look, "</style></head><body><h1>", name, "</h1><p class=\"when\">", Safe(when), "</p>", string.Join("\r\n", parts.ToArray()), "</body></html>" });
    }
}

// ---------------------------------------------------------------- Preparar para formatear

public sealed class LuggageStep { public string Id = "", Name = "", Detail = "", State = ""; }
public sealed class LuggageSave { public string Name = "", To = "", Copy = ""; }
public sealed class Luggage
{
    private const string home = "NitroSweep - Formatear", sign = "equipaje.json", stamp = "yyyy-MM-dd HH.mm.ss", list = "programas.json"; public string Path_ = ""; public DateTime Date; public List<LuggageStep> Steps = new List<LuggageStep>(); public List<LuggageSave> Saves = new List<LuggageSave>(); public string Drivers = "";

    public static List<Luggage> All(List<CopyDrive> discs)
    {
        var made = new List<Luggage>(); foreach (CopyDrive disc in discs) foreach (string one in Cleaner.Folders(disc.Unit + home)) try
        {
            DateTime when; if (!DateTime.TryParseExact(Path.GetFileName(one), stamp, CultureInfo.InvariantCulture, DateTimeStyles.None, out when) || !File.Exists(one + "\\" + sign)) continue; Hashtable saved = Data.Read(one + "\\" + sign); var bag = new Luggage { Path_ = one, Date = when, Drivers = Read_.Text(saved["Controladores"]) };
            // El disco puede volver con otra letra: las rutas se guardan sin ella.
            if (bag.Drivers.Length > 0) bag.Drivers = Path.Combine(disc.Unit, bag.Drivers); foreach (Hashtable x in Read_.Tables(saved["Partidas"])) bag.Saves.Add(new LuggageSave { Name = Read_.Text(x["Nombre"]), To = Read_.Text(x["Ruta"]), Copy = Path.Combine(disc.Unit, Read_.Text(x["Copia"])) }); made.Add(bag);
        }
        catch (Exception) { } return made.OrderByDescending(one => one.Date).ToList();
    }

    // ---- Armarlo. Cada parte va por su lado: si una falla, las otras siguen y la guía lo dice.

    public static Luggage Pack(string folder, CopyDrive to, List<AppInfo> apps, bool drivers, Action<string> says, DateTime now, Action<string> export = null, SaveRoots roots_ = null)
    {
        var bag = new Luggage { Date = now, Path_ = Path.Combine(to.Unit, home, now.ToString(stamp, CultureInfo.InvariantCulture)) }; Directory.CreateDirectory(bag.Path_); Action<string> say = says ?? (text => { });
        Action<string, string, Func<string>> step = (id, name, work) => { say("Guardando: " + Idioma.T(name) + "…"); var one = new LuggageStep { Id = id, Name = name }; try { one.Detail = work(); one.State = one.Detail.StartsWith("!") ? "Falta" : "Listo"; one.Detail = one.Detail.TrimStart('!'); } catch (Exception fault) { one.State = "Falta"; one.Detail = fault.Message; } bag.Steps.Add(one); };
        step("programas", "Programas", () =>
        {
            File.WriteAllLines(Path.Combine(bag.Path_, "programas.txt"), apps.Where(one => one.Kind != "Juego" && !one.Component).OrderBy(one => one.Name, StringComparer.CurrentCultureIgnoreCase).Select(one => (one.Name + "  " + one.Version + "  " + one.Publisher).Trim()).ToArray(), new UTF8Encoding(true));
            string file = Path.Combine(bag.Path_, list); if (export != null) export(file); else Winget.Export(file); int count = Packages(bag).Count; return count == 0 ? Miss("Windows no pudo armar la lista para reinstalar. Quedó la lista de nombres.") : count + " se pueden volver a instalar solos. Los demás están en la lista de nombres.";
        });
        step("partidas", "Partidas guardadas", () =>
        {
            List<SavePlace> places = SaveBook.Join(SavePlan.Read(folder), SaveBook.Find(SaveBook.GamesOf(folder, apps), roots_ ?? SaveRoots.Own())); var bad = new List<string>();
            foreach (SavePlace one in places) { if (!Directory.Exists(one.Path)) continue; SaveResult made = SaveBook.Copy(one, to, now, ""); SaveVersion last = SaveBook.Versions(SaveBook.FolderOf(one.Name, to.Unit)).FirstOrDefault(); if (!made.Ok || last == null) { bad.Add(one.Name); continue; } CopyVerdict seen = CopyCheck.Check(new CopyCase { Path = last.Path, Source = one.Path }, null); if (!seen.Ok) { bad.Add(one.Name); continue; } bag.Saves.Add(new LuggageSave { Name = one.Name, To = Loose(one.Path), Copy = last.Path.Substring(to.Unit.Length) }); }
            return (bad.Count > 0 ? "!" : "") + (bag.Saves.Count == 0 && bad.Count == 0 ? "No encontré partidas en esta PC." : "Copiadas y verificadas: " + bag.Saves.Count + ".") + (bad.Count > 0 ? " " + Idioma.T("Sin copiar") + ": " + string.Join(", ", bad.ToArray()) + "." : "");
        });
        step("ia", "ComfyUI", () =>
        {
            int flows = 0, nodes = 0; foreach (string root in FlowHouse.Houses(folder))
            {
                string place = Path.Combine(bag.Path_, "ComfyUI", Regex.Replace(Path.GetFileName(Path.GetDirectoryName(root.TrimEnd('\\')) ?? "") + " " + Path.GetFileName(root.TrimEnd('\\')), "[\\\\/:*?\"<>|]", " ").Trim()); Directory.CreateDirectory(place);
                foreach (string file in FlowHouse.Saved(root)) { string inside = Path.Combine(place, file.Substring(root.TrimEnd('\\').Length + 1)); Directory.CreateDirectory(Path.GetDirectoryName(inside)); File.Copy(file, inside, true); flows++; }
                if (File.Exists(root + "\\extra_model_paths.yaml")) File.Copy(root + "\\extra_model_paths.yaml", place + "\\extra_model_paths.yaml", true); List<string> lines = Nodes(root); nodes += lines.Count; File.WriteAllLines(place + "\\nodos.txt", lines.ToArray(), new UTF8Encoding(true)); File.WriteAllLines(place + "\\modelos.txt", Models(root).ToArray(), new UTF8Encoding(true));
            }
            return !Directory.Exists(Path.Combine(bag.Path_, "ComfyUI")) ? "No encontré ComfyUI en esta PC." : "Workflows: " + flows + ". Nodos anotados: " + nodes + ". Los modelos no se copian: quedó la lista con su tamaño.";
        });
        step("ajustes", "Ajustes de NitroSweep", () => { string file = Path.Combine(bag.Path_, "NitroSweep - ajustes.json"); Preferences.Export(folder, file); return Data.Read(file).Count > 0 ? "Guardados, con lo aprendido." : Miss("No se pudieron guardar."); });
        if (drivers) step("controladores", "Controladores", () => { DriverCopy made = DriverVault.Save(folder, to.Unit, now); bag.Drivers = made.Path.Substring(to.Unit.Length); CopyVerdict seen = CopyCheck.Check(new CopyCase { Path = made.Path, Home = Path.GetDirectoryName(made.Path), Expect = made.Count }, null); return seen.Ok ? "Copiados: " + made.Count + "." : "!" + CopyCheck.Say(seen); });
        Data.Update(Path.Combine(bag.Path_, sign), old => new Hashtable { { "Fecha", now.ToString("o") }, { "Controladores", bag.Drivers }, { "Partidas", bag.Saves.ConvertAll(one => (object)new Hashtable { { "Nombre", one.Name }, { "Ruta", one.To }, { "Copia", one.Copy } }).ToArray() } });
        File.WriteAllText(bag.Guide, bag.Page(Left(folder, to.Unit)), new UTF8Encoding(true)); Records.Log(folder, "Preparar para formatear", bag.Steps.Count(one => one.State == "Listo") + "/" + bag.Steps.Count, 0, "-> " + bag.Path_); return bag;
    }
    private static string Miss(string text) { return "!" + text; }
    public string Guide { get { return Path.Combine(Path_, "Guía de regreso.html"); } }
    // Tu carpeta de usuario puede llamarse distinto en el Windows nuevo.
    private static readonly string[][] roots = { new[] { "%LOCALAPPDATA%", Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData) }, new[] { "%APPDATA%", Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData) }, new[] { "%NITRODOCS%", Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments) }, new[] { "%USERPROFILE%", Environment.GetFolderPath(Environment.SpecialFolder.UserProfile) } };
    public static string Loose(string path) { foreach (string[] one in roots) if (one[1].Length > 3 && path.StartsWith(one[1] + "\\", StringComparison.OrdinalIgnoreCase)) return one[0] + path.Substring(one[1].Length); return path; }
    public static string Fixed(string path) { foreach (string[] one in roots) if (path.StartsWith(one[0] + "\\", StringComparison.Ordinal)) return one[1] + path.Substring(one[0].Length); return path; }
    private static List<string> Nodes(string root)
    {
        var made = new List<string>(); foreach (string one in Cleaner.Folders(root + "\\custom_nodes")) { string name = Path.GetFileName(one), url = ""; if (name.StartsWith("_") || name.StartsWith(".")) continue; try { Match m = Regex.Match(File.ReadAllText(one + "\\.git\\config"), @"url\s*=\s*(\S+)"); if (m.Success) url = Regex.Replace(m.Groups[1].Value, "//[^/@]*@", "//"); } catch (Exception) { } made.Add(name + (url.Length > 0 ? "  " + url : "")); } return made;
    }
    private static List<string> Models(string root) { var made = new List<string>(); string at = root.TrimEnd('\\') + "\\models"; foreach (string one in Cleaner.Folders(at)) try { foreach (string file in Directory.GetFiles(one, "*", SearchOption.AllDirectories)) { long size = new FileInfo(file).Length; if (size > 1 << 20) made.Add(file.Substring(at.Length + 1) + "  " + Data.Size(size)); } } catch (Exception) { } return made; }
    // Lo que se perdería: carpetas tuyas en el disco de Windows, y si hay una copia.
    private static List<string[]> Left(string folder, string unit)
    {
        string system = Path.GetPathRoot(Environment.SystemDirectory), user = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile); var copied = new FolderCopy(folder); var made = new List<string[]>();
        foreach (string one in new[] { Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments), user + "\\Downloads", Environment.GetFolderPath(Environment.SpecialFolder.MyPictures), Environment.GetFolderPath(Environment.SpecialFolder.MyVideos), Environment.GetFolderPath(Environment.SpecialFolder.MyMusic) }.Distinct(StringComparer.OrdinalIgnoreCase)) { if (one.Length < 4 || !Directory.Exists(one) || !Programs.Same(Path.GetPathRoot(one), system)) continue; long size = FileTools.Measure(one, 0).Bytes; if (size > 0) made.Add(new[] { one, Data.Size(size), copied.Folders.Exists(x => Programs.Same(x.TrimEnd('\\'), one.TrimEnd('\\'))) && copied.Last.HasValue ? "Copiada el " + copied.Last.Value.ToString(Idioma.T("d/M/yyyy")) : "Sin copiar" }); } return made;
    }
    private string Page(List<string[]> left)
    {
        Func<string, string> safe = text => SecurityElement.Escape(Idioma.T(text)); Func<string, IEnumerable<string>, string> table = (name, rows) => "<section><h2>" + safe(name) + "</h2><table>" + string.Concat(rows.ToArray()) + "</table></section>"; Func<string, string[], string> steps = (name, all) => "<section><h2>" + safe(name) + "</h2><ol>" + string.Concat(all.Select(one => "<li>" + safe(one) + "</li>").ToArray()) + "</ol></section>"; var parts = new List<string>();
        parts.Add(table("Qué quedó guardado", Steps.Select(one => "<tr><th>" + safe(one.Name) + "</th><td>" + safe(one.State) + "</td><td>" + safe(one.Detail) + "</td></tr>"))); if (left.Count > 0) parts.Add(table("Carpetas tuyas en el disco de Windows", left.Select(one => "<tr><th>" + SecurityElement.Escape(one[0]) + "</th><td>" + one[1] + "</td><td>" + safe(one[2]) + "</td></tr>")));
        parts.Add(steps("Antes de formatear", new[] { "Copiá las carpetas de arriba que digan «Sin copiar». Esta herramienta no las copia.", "Fijate que tus navegadores tengan la sincronización activada, o exportá los favoritos y las contraseñas.", "Anotá las licencias de los programas pagos y cerrá la sesión en los que limitan la cantidad de PC.", "Si usás verificación en dos pasos, comprobá que podés entrar desde otro dispositivo.", "Si el disco está cifrado con BitLocker, guardá la clave de recuperación: está en tu cuenta de Microsoft.", "Desconectá este disco antes de instalar Windows, así no lo borrás por error." }));
        parts.Add(steps("Después de instalar Windows", new[] { "Conectate a internet y dejá que Windows Update termine.", "Conectá este disco e instalá NitroSweep desde su página.", "Entrá a Herramientas, «Preparar para formatear», y elegí «Ya formateé: reponer».", "Reponé primero los controladores, después los programas y al final las partidas.", "Instalá a mano lo que no esté en winget: los nombres están en programas.txt.", "ComfyUI: instalalo, copiá la carpeta «user» de acá y bajá los nodos de nodos.txt." })); return TechReport.Frame(Idioma.T("Guía de regreso"), "NitroSweep · " + Date.ToString(Idioma.T("d/M/yyyy") + " HH:mm"), parts);
    }

    // ---- Reponer

    public static List<WingetApp> Packages(Luggage bag)
    {
        var made = new List<WingetApp>(); foreach (Hashtable source in Read_.Tables(Data.Read(Path.Combine(bag.Path_, list))["Sources"])) { var about = source["SourceDetails"] as Hashtable; if (about == null || Read_.Text(about["Name"]) != "winget") continue; foreach (Hashtable one in Read_.Tables(source["Packages"])) { string id = Read_.Text(one["PackageIdentifier"]); if (Regex.IsMatch(id, @"^[\w.+\-]+$") && id.IndexOf("CleanIA", StringComparison.OrdinalIgnoreCase) < 0) made.Add(new WingetApp { Name = id.Substring(id.IndexOf('.') + 1).Replace('.', ' '), Id = id, Version = "" }); } } return made.OrderBy(one => one.Name, StringComparer.OrdinalIgnoreCase).ToList();
    }
    // Solo donde no hay nada: una partida nueva no se pisa. Devuelve repuestas, ya estaban y con problemas.
    public int[] PutSaves(string folder, Action<string> says)
    {
        int done = 0, there = 0, bad = 0; foreach (LuggageSave one in Saves)
        {
            string to = Fixed(one.To); if (!Directory.Exists(one.Copy) || !Path.IsPathRooted(to) || Programs.OfWindows(to + "\\") || to.IndexOf("\\Start Menu\\", StringComparison.OrdinalIgnoreCase) >= 0 || to.Contains("..")) { bad++; continue; } if (Directory.Exists(to) && Directory.GetFileSystemEntries(to).Length > 0) { there++; continue; } if (says != null) says("Reponiendo las partidas de " + one.Name + "…");
            try { Directory.CreateDirectory(to); FolderCopy.Tree(one.Copy, to); CopyState state = CopyState.Compare(one.Copy, to); if (state.Pending + state.Unread > 0) bad++; else done++; } catch (Exception) { bad++; }
        }
        if (done > 0) Records.Log(folder, "Partidas repuestas", done.ToString(), 0, "<- " + Path_); return new[] { done, there, bad };
    }
}
