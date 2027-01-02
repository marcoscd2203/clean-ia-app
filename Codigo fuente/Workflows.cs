using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;

// Qué le falta a un workflow de ComfyUI para andar en esta PC. Solo lee: no baja, no mueve ni ejecuta nada.
// State: Falta, Movido o Nodo.
public sealed class FlowGap { public string State = "", Name = "", Node = "", Where = "", From = ""; }
public sealed class FlowCheck { public string Name = "", Path = "", Error = ""; public int Nodes, Models; public List<FlowGap> Gaps = new List<FlowGap>(); }

public sealed class FlowHouse
{
    private static readonly string[] files = { ".safetensors", ".sft", ".ckpt", ".pth", ".pt", ".gguf", ".onnx" }; public readonly string Root; private List<string> roots; private ILookup<string, string> models; private string code;
    public FlowHouse(string root) { Root = root.TrimEnd('\\'); }

    // ---- Lo que hay en la instalación

    // La carpeta de modelos y las que agregue extra_model_paths.yaml.
    public static List<string> Extra(string yaml)
    {
        var made = new List<string>(); string start = ""; foreach (string raw in Regex.Split(yaml ?? "", "\r?\n"))
        {
            string line = Regex.Replace(raw, @"(^|\s)#.*$", ""); if (line.Trim().Length == 0) continue; if (!char.IsWhiteSpace(line[0])) { start = ""; continue; } Match pair = Regex.Match(line, @"^\s*([\w-]+)\s*:\s*(.*)$"); string key = pair.Groups[1].Value, value = (pair.Success ? pair.Groups[2].Value : line).Trim().Trim('|', '>').Trim().Trim('"', '\''); if (value.Length == 0) continue;
            if (key == "base_path") { start = value.Replace('/', '\\'); made.Add(start.TrimEnd('\\')); continue; } if (key == "is_default") continue; try { value = value.Replace('/', '\\'); made.Add((Path.IsPathRooted(value) ? value : Path.Combine(start, value)).TrimEnd('\\')); } catch (ArgumentException) { }
        }
        return made.Where(Path.IsPathRooted).Distinct(StringComparer.OrdinalIgnoreCase).ToList();
    }
    private void Load()
    {
        if (models != null) return; roots = new List<string> { Root + "\\models" }; try { string yaml = Root + "\\extra_model_paths.yaml"; if (File.Exists(yaml)) roots.AddRange(Extra(File.ReadAllText(yaml))); } catch (Exception) { }
        var all = new HashSet<string>(StringComparer.OrdinalIgnoreCase); foreach (string one in roots) Walk(one, 8, path => { if (files.Contains(Path.GetExtension(path).ToLowerInvariant())) all.Add(path); }); models = all.ToLookup(Path.GetFileName, StringComparer.OrdinalIgnoreCase);
        // Los nodos se buscan en el código, sin ejecutarlo: el nombre de cada uno está escrito entre comillas.
        var text = new StringBuilder(); Action<string> add = path => { string end = Path.GetExtension(path).ToLowerInvariant(); if (end != ".py" && end != ".js" && end != ".json") return; try { if (new FileInfo(path).Length < 4 << 20) text.Append(File.ReadAllText(path)).Append('\n'); } catch (Exception) { } };
        add(Root + "\\nodes.py"); foreach (string one in new[] { "comfy_extras", "comfy_api_nodes", "custom_nodes" }) Walk(Root + "\\" + one, 7, add); code = text.ToString();
    }
    private static void Walk(string place, int deep, Action<string> act)
    {
        if (deep < 0 || !Directory.Exists(place)) return; try { foreach (string file in Directory.GetFiles(place)) act(file); foreach (string one in Directory.GetDirectories(place)) { string name = Path.GetFileName(one); if (name == "node_modules" || name == ".git" || name == "__pycache__" || name.EndsWith(".disabled", StringComparison.OrdinalIgnoreCase) || (File.GetAttributes(one) & FileAttributes.ReparsePoint) != 0 && deep < 7) continue; Walk(one, deep - 1, act); } } catch (Exception) { }
    }
    private const string web = "|Note|MarkdownNote|Reroute|PrimitiveNode|";
    private bool HasNode(string type) { return web.Contains("|" + type + "|") || code.Contains("\"" + type + "\"") || code.Contains("'" + type + "'"); }

    // ---- El workflow

    public static List<string> Saved(string root) { var made = new List<string>(); try { string users = root.TrimEnd('\\') + "\\user"; if (Directory.Exists(users)) foreach (string one in Directory.GetDirectories(users)) Walk(one + "\\workflows", 5, path => { if (path.EndsWith(".json", StringComparison.OrdinalIgnoreCase) && !Path.GetFileName(path).StartsWith(".")) made.Add(path); }); } catch (Exception) { } return made; }
    // ComfyUI guarda el workflow adentro de cada PNG que genera.
    public static string OfImage(byte[] png)
    {
        string prompt = ""; int at = 8; if (png.Length < 16 || png[1] != 'P' || png[2] != 'N' || png[3] != 'G') return ""; while (at + 12 <= png.Length)
        {
            int size = png[at] << 24 | png[at + 1] << 16 | png[at + 2] << 8 | png[at + 3]; string kind = Encoding.ASCII.GetString(png, at + 4, 4); if (size < 0 || size > png.Length - at - 12 || kind == "IEND") break;
            if (kind == "tEXt") { int cut = Array.IndexOf(png, (byte)0, at + 8, size); if (cut > 0) { string key = Encoding.ASCII.GetString(png, at + 8, cut - at - 8), text = Encoding.UTF8.GetString(png, cut + 1, at + 8 + size - cut - 1); if (key == "workflow") return text; if (key == "prompt") prompt = text; } } at += size + 12;
        }
        return prompt;
    }
    private sealed class Step { public string Type = ""; public List<string> Files = new List<string>(); public Dictionary<string, string> From = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase); }
    private static void Texts(object value, List<string> into) { if (value is string) { string text = (string)value; if (text.Length < 260 && files.Any(one => text.EndsWith(one, StringComparison.OrdinalIgnoreCase)) && text.IndexOfAny(new[] { '\n', '<', '>', '|', '?', '*', '"' }) < 0) into.Add(text); } else if (value is Hashtable) foreach (object one in ((Hashtable)value).Values) Texts(one, into); else if (value is IEnumerable) foreach (object one in (IEnumerable)value) Texts(one, into); }
    private static List<Step> Steps(Hashtable flow)
    {
        var made = new List<Step>(); if (flow["nodes"] == null)
        {
            // El formato para la API: cada número con su clase.
            foreach (object raw in flow.Values) { var one = raw as Hashtable; if (one == null || !(one["class_type"] is string)) continue; var step = new Step { Type = (string)one["class_type"] }; Texts(one["inputs"], step.Files); made.Add(step); } return made;
        }
        var groups = new HashSet<string>(); var lists = new List<object> { flow["nodes"] }; var more = flow["definitions"] as Hashtable; if (more != null) foreach (Hashtable one in Read_.Tables(more["subgraphs"])) { groups.Add(Read_.Text(one["id"])); lists.Add(one["nodes"]); }
        foreach (object list in lists) foreach (Hashtable one in Read_.Tables(list))
        {
            // Silenciado o salteado: no se usa. Un grupo no es un nodo: lo de adentro ya se mira.
            int mode = Read_.Int(one["mode"]); string type = Read_.Text(one["type"]); if (mode == 2 || mode == 4 || type.Length == 0 || groups.Contains(type) || type.StartsWith("workflow/") || type.StartsWith("workflow>")) continue; var step = new Step { Type = type }; Texts(one["widgets_values"], step.Files);
            var notes = one["properties"] as Hashtable; if (notes != null) foreach (Hashtable file in Read_.Tables(notes["models"])) { string url = Read_.Text(file["url"]); if (url.StartsWith("https://", StringComparison.OrdinalIgnoreCase)) step.From[Read_.Text(file["name"])] = url; } made.Add(step);
        }
        return made;
    }
    public FlowCheck Check(string path)
    {
        var made = new FlowCheck { Name = Path.GetFileNameWithoutExtension(path), Path = path };
        try
        {
            if (new FileInfo(path).Length > 200L << 20) throw new InvalidOperationException("es demasiado grande"); string text = path.EndsWith(".png", StringComparison.OrdinalIgnoreCase) ? OfImage(File.ReadAllBytes(path)) : File.ReadAllText(path); if (text.Length == 0) throw new InvalidOperationException("la imagen no tiene un workflow adentro");
            var flow = Data.Parse(text) as Hashtable; List<Step> steps = flow == null ? new List<Step>() : Steps(flow); if (steps.Count == 0) throw new InvalidOperationException("no es un workflow de ComfyUI"); Load(); made.Nodes = steps.Count; var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (Step step in steps)
            {
                if (!HasNode(step.Type) && seen.Add("nodo " + step.Type)) made.Gaps.Add(new FlowGap { State = "Nodo", Name = step.Type });
                foreach (string raw in step.Files)
                {
                    string want = raw.Replace('/', '\\').TrimStart('\\'), file = Path.GetFileName(want), from; if (!seen.Add(want)) continue; made.Models++; List<string> there = models[file].ToList(); if (there.Exists(one => one.EndsWith("\\" + want, StringComparison.OrdinalIgnoreCase) && Direct(one, want))) continue;
                    step.From.TryGetValue(file, out from); made.Gaps.Add(new FlowGap { State = there.Count > 0 ? "Movido" : "Falta", Name = want, Node = step.Type, Where = there.Count > 0 ? there[0] : "", From = from ?? "" });
                }
            }
        }
        catch (Exception fault) { made.Error = fault is InvalidOperationException ? fault.Message : "no se pudo leer"; } return made;
    }
    // ComfyUI nombra al modelo desde su carpeta de tipo: «models\loras\» + nombre. Si hay otra carpeta en el medio, no lo encuentra.
    private bool Direct(string path, string want)
    {
        string place = path.Substring(0, path.Length - want.Length - 1); if (roots.Exists(one => one.Equals(place, StringComparison.OrdinalIgnoreCase))) return true; string up = Path.GetDirectoryName(place); return roots.Exists(one => one.Equals(up, StringComparison.OrdinalIgnoreCase));
    }
    // Las instalaciones que la app ya conoce.
    public static List<string> Houses(string folder) { return new Cleaner(folder).Installs().FindAll(one => one[0] == "comfyui").ConvertAll(one => one[1]); }
}
