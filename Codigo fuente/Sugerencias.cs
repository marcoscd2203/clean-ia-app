using System;
using System.Collections;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text.RegularExpressions;

// Qué conviene quitar, sin PowerShell: las mismas reglas y puntajes que Get-Suggestions, Move-ToQuarantine y Register-Decision del motor. Nada se borra: va a la cuarentena.
// Las fotos parecidas y los videos repetidos se buscan a pedido y nunca vienen marcados.

public sealed class Suggestion
{
    public string Id, Category, Name, Reason, Confidence, Original, Similar; public string[] Paths, Detail; public long Bytes; public DateTime LastUse; public int Days, Score; public bool Unify;
}

public sealed class Suggester
{
    // Categoría, nombre y nivel de fábrica, en el orden de la lista.
    public static readonly string[][] Categories = {
        new[] { "modelos", "Modelos de IA sin usar" }, new[] { "duplicados", "Archivos duplicados" }, new[] { "parecidas", "Fotos parecidas" }, new[] { "videos", "Videos repetidos" }, new[] { "modelos-dup", "Modelos repetidos" }, new[] { "modelos-comfy", "Modelos de ComfyUI sin usar" }, new[] { "entornos", "Entornos de Python sin usar" },
        new[] { "proyectos", "Proyectos de programación viejos" }, new[] { "capturas", "Capturas de pantalla viejas" }, new[] { "comprimidos", "Comprimidos ya descomprimidos" }, new[] { "emuladores", "Android y Gradle sin usar" },
        new[] { "instaladores", "Instaladores viejos" }, new[] { "grandes", "Archivos grandes sin usar" }, new[] { "restos", "Restos de programas" } };
    private const long KB = 1024, MB = 1024 * KB, GB = 1024 * MB; private const int MinExamples = 8;
    private static readonly string[] media = { ".jpg", ".jpeg", ".png", ".heic", ".heif", ".webp", ".bmp", ".gif", ".tif", ".tiff", ".raw", ".cr2", ".nef", ".arw", ".dng", ".mp4", ".mov", ".mkv", ".avi", ".webm", ".m4v", ".wmv", ".mpg", ".mpeg", ".3gp", ".mts", ".m2ts" };
    private static readonly string[] models = { ".safetensors", ".ckpt", ".gguf", ".pt", ".pth", ".bin", ".onnx", ".sft" };
    private static readonly string[] projectFolders = { "node_modules", ".git", ".venv", "venv", "env", "site-packages", "AppData", "$RECYCLE.BIN", "System Volume Information", "LimpiadorIA.Cuarentena" };
    // Al medir cuándo se tocó el código, nada de esto cuenta como trabajo tuyo.
    private static readonly string[] noise = { "node_modules", ".next", ".nuxt", ".parcel-cache", ".turbo", ".svelte-kit", ".angular", "target", "build", ".gradle", "bin", "obj", ".tox", ".mypy_cache", ".pytest_cache", ".ruff_cache", "__pycache__", ".venv", "venv", "env", ".vs", ".idea", "dist", "out", "coverage" };
    // Lo que cada tipo de proyecto genera solo: tipo, nombre, comando y carpetas.
    private static readonly string[][] kinds = {
        new[] { "node", "Node.js", "npm install (o pnpm/yarn install)", "node_modules", ".next", ".nuxt", ".parcel-cache", ".turbo", ".svelte-kit", ".angular" }, new[] { "rust", "Rust", "cargo build", "target" }, new[] { "maven", "Java (Maven)", "mvn package", "target" },
        new[] { "gradle", "Java o Android (Gradle)", "gradle build", "build", ".gradle" }, new[] { "dotnet", ".NET", "dotnet build", "bin", "obj" }, new[] { "python", "Python", "se vuelve a crear al usarlo", ".tox", ".mypy_cache", ".pytest_cache", ".ruff_cache", "build" } };

    private readonly Cleaner on; private readonly string folder; private readonly int unused; private Hashtable learned, model; private readonly List<Suggestion> list = new List<Suggestion>();
    public Suggester(string folder) { this.folder = folder; on = new Cleaner(folder); unused = on.settings["DiasSinUso"] == null ? 90 : (int)Data.Long(on.settings["DiasSinUso"]); Learned(); }

    // ---- Piezas

    private bool Safe(string path) { return FileTools.SafePath(path, on.drives, on.windows); }
    private bool Excluded(string path)
    {
        foreach (string one in on.excluded) { string prefix = one.TrimEnd('\\'); if (path.Equals(prefix, StringComparison.OrdinalIgnoreCase) || path.StartsWith(prefix + "\\", StringComparison.OrdinalIgnoreCase)) return true; } return false;
    }
    private bool Fine(string path) { return Safe(path) && !Excluded(path); }
    private bool Skips(string category) { var levels = on.settings["Niveles"] as Hashtable; return levels != null && levels[category] as string == "Nunca"; }
    private static bool In(string[] some, string one) { return Array.Exists(some, x => string.Equals(x, one, StringComparison.OrdinalIgnoreCase)); }
    private static int Whole(double days) { return (int)Math.Round(days); }
    public static bool IsMedia(string path) { return In(media, Path.GetExtension(path)); }
    private static double Since(DateTime when) { return (DateTime.Now - when).TotalDays; }
    private static string Day(DateTime when) { return when.ToString("d/M/yyyy"); }
    private static string[] Try(Func<string[]> work) { try { return work(); } catch (Exception) { return new string[0]; } }
    private string[] Watched() { if (!on.settings.ContainsKey("CarpetasVigiladas")) return Array.FindAll(new[] { Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), on.downloads }, Directory.Exists); var some = new List<string>(); foreach (object one in Data.Many(on.settings["CarpetasVigiladas"])) if (!string.IsNullOrEmpty(one as string)) some.Add((string)one); return some.ToArray(); }
    private List<string[]> installs; private List<string[]> Installs() { return installs ?? (installs = on.Installs()); }
    // Ordena sin mezclar los empates.
    private static List<T> Sorted<T>(List<T> some, Comparison<T> by) { var order = new List<KeyValuePair<int, T>>(); foreach (T one in some) order.Add(new KeyValuePair<int, T>(order.Count, one)); order.Sort((a, b) => { int r = by(a.Value, b.Value); return r != 0 ? r : a.Key.CompareTo(b.Key); }); return order.ConvertAll(one => one.Value); }

    private struct Use { public long Bytes; public DateTime Last; }
    private static Use LastUse(string path)
    {
        FileTools.SizeInfo size = FileTools.Measure(path, 0); DateTime last = size.LastUse, write = File.Exists(path) ? new FileInfo(path).LastWriteTimeUtc : new DirectoryInfo(path).LastWriteTimeUtc; return new Use { Bytes = size.Bytes, Last = (write > last ? write : last).ToLocalTime() };
    }

    private Suggestion Add(string category, string name, string[] paths, long bytes, DateTime last, string reason, int points)
    {
        int days = Whole(Since(last)), from = category == "comprimidos" ? 14 : category == "instaladores" ? 30 : category == "emuladores" ? 7 : category == "duplicados" || category == "modelos-dup" || category == "restos" || category == "parecidas" || category == "videos" ? 0 : unused; string id = paths[0].ToLowerInvariant();
        // Cuanto más tiempo pasó desde el umbral de la categoría, más seguro es sugerirlo. Se redondea antes de sumar, como el motor.
        double score = points + Math.Min(20, Math.Max(0, Whole((days - from) / 6.0))); if (bytes >= GB) score += 5; score += Math.Min(10, 3 * Count("Aceptaciones", category)); score -= 20 * Count("Rechazos", id);
        // La IA local: con suficientes decisiones tuyas, mezcla su predicción con las reglas.
        if (model != null && Data.Long(model["Ejemplos"]) >= MinExamples) { double chance = Chance(model, Features(category, id, paths[0], bytes, days)); score = 0.6 * score + 40 * chance; reason += " · la IA estima " + Whole(100 * chance) + " % de que lo aceptes"; }
        int final = Math.Max(0, Math.Min(100, Whole(score))); var made = new Suggestion { Id = id, Category = category, Name = name, Paths = paths, Bytes = bytes, LastUse = last, Days = days, Reason = reason, Score = final, Confidence = final >= 75 ? "Alta" : final >= 50 ? "Media" : "Baja" }; list.Add(made); return made;
    }

    // ---- Lo que aprendió de tus decisiones

    private string LearnFile { get { return Path.Combine(folder, "aprendizaje.json"); } }
    private string ModelFile { get { return Path.Combine(folder, "ia", "modelo.json"); } }
    private void Learned() { learned = Data.Read(LearnFile); model = File.Exists(ModelFile) ? Data.Read(ModelFile) : null; if (model != null && !(model["Pesos"] is Hashtable)) model = null; }
    private int Count(string group, string key) { var table = learned[group] as Hashtable; return table == null ? 0 : (int)Data.Long(table[key]); }
    private static double Number(object value) { return value == null ? 0 : Convert.ToDouble(value, CultureInfo.InvariantCulture); }
    private static string[] Features(string category, string id, string path, long bytes, int days)
    {
        string ext = Path.GetExtension(path).ToLowerInvariant(), parent = Path.GetDirectoryName(path.TrimEnd('\\')), age = days < 30 ? "mes" : days < 90 ? "trimestre" : days < 365 ? "año" : "viejo"; var all = new List<string> { "sesgo", "cat:" + category, "ext:" + (ext.Length > 0 ? ext : "carpeta") };
        if (!string.IsNullOrEmpty(parent)) { string[] part = parent.ToLowerInvariant().Split(new[] { '\\' }, StringSplitOptions.RemoveEmptyEntries); all.Add("dir:" + (part.Length > 0 ? part[part.Length - 1] : "")); if (part.Length >= 4) all.Add("raiz:" + string.Join("\\", part, 0, 4)); }
        all.Add("tam:" + (bytes <= 0 ? 0 : (int)Math.Floor(Math.Log(bytes / (double)MB + 1, 4)))); all.Add("edad:" + age); all.Add("cat-edad:" + category + "/" + age); return all.ToArray();
    }
    private static double Chance(Hashtable model, string[] features) { double sum = 0; var weights = (Hashtable)model["Pesos"]; foreach (string one in features) sum += Number(weights[one]); return 1 / (1 + Math.Exp(-sum)); }

    // Un paso de aprendizaje por decisión: grande en lo nuevo y chico en lo que ya vio muchas veces. Olvida de a poco lo viejo.
    private static void Teach(Hashtable model, string[] features, bool accepted)
    {
        double gap = (accepted ? 1 : 0) - Chance(model, features); Hashtable weights = (Hashtable)model["Pesos"], steps = model["Pasos"] as Hashtable; if (steps == null) model["Pasos"] = steps = new Hashtable(StringComparer.CurrentCultureIgnoreCase);
        foreach (string one in features) { double seen = Math.Round(Number(steps[one]) + gap * gap, 3); steps[one] = seen; weights[one] = Math.Round(Number(weights[one]) * 0.995 + 0.6 / Math.Sqrt(0.5 + seen) * gap, 4); }
        model["Ejemplos"] = Data.Long(model["Ejemplos"]) + 1; if (weights.Count <= 500) return;
        // Que el archivo no crezca sin límite: quedan los 400 rasgos de más peso.
        var keys = new List<string>(); foreach (object one in weights.Keys) keys.Add((string)one); keys.Sort((a, b) => Math.Abs(Number(weights[b])).CompareTo(Math.Abs(Number(weights[a])))); foreach (string one in keys.GetRange(400, keys.Count - 400)) { weights.Remove(one); steps.Remove(one); }
    }
    private static Hashtable Table(Hashtable of, string name) { var table = of[name] as Hashtable; if (table == null) of[name] = table = new Hashtable(StringComparer.CurrentCultureIgnoreCase); return table; }

    public static void Decide(string folder, List<Suggestion> some, bool accepted)
    {
        Data.Update(Path.Combine(folder, "aprendizaje.json"), old =>
        {
            Hashtable all = old as Hashtable ?? new Hashtable(StringComparer.CurrentCultureIgnoreCase), table = Table(all, accepted ? "Aceptaciones" : "Rechazos"); Table(all, "Aceptaciones"); Table(all, "Rechazos"); Table(all, "Promociones");
            foreach (Suggestion one in some) { string key = accepted ? one.Category : one.Id; table[key] = Data.Long(table[key]) + 1; } return all;
        });
        string file = Path.Combine(folder, "ia", "modelo.json"); if (!File.Exists(file)) return;
        Data.Update(file, old => { Hashtable all = old as Hashtable ?? new Hashtable(StringComparer.CurrentCultureIgnoreCase); Table(all, "Pesos"); foreach (Suggestion one in some) Teach(all, Features(one.Category, one.Id, one.Paths[0], one.Bytes, one.Days), accepted); return all; });
    }

    // ---- Buscar

    // Cada parte va por su lado: si una carpeta rara hace fallar a una, las demás salen igual.
    private void Part(string category, string text, Action<string> says, Action work) { if (Skips(category)) return; if (says != null) says(text); try { work(); } catch (Exception) { } }

    public List<Suggestion> Find(Action<string> says)
    {
        list.Clear();
        Part("modelos", "Revisando modelos de IA…", says, Downloaded); Part("modelos", "Revisando modelos de IA…", says, Ollama);
        Part("modelos-comfy", "Revisando qué modelos usan tus workflows…", says, Comfy); Part("instaladores", "Buscando instaladores viejos…", says, Installers); Part("restos", "Buscando restos…", says, Leftovers); Part("restos", "Buscando restos de programas que ya no están…", says, Orphans); Part("capturas", "Revisando capturas de pantalla…", says, Screenshots);
        if (!Skips("grandes") || !Skips("duplicados") || !Skips("comprimidos"))
        {
            if (says != null) says("Revisando carpetas vigiladas…"); List<FileInfo> files = WatchedFiles(MB);
            Part("grandes", "Revisando archivos grandes…", says, () => { foreach (FileInfo one in files) { DateTime use = one.LastAccessTime > one.LastWriteTime ? one.LastAccessTime : one.LastWriteTime; if (one.Length >= 256 * MB && Since(use) >= unused) Add("grandes", one.Name, new[] { one.FullName }, one.Length, use, "Archivo grande sin abrir hace " + Whole(Since(use)) + " días", 45); } });
            Part("comprimidos", "Revisando comprimidos…", says, () => Archives(files));
            Part("duplicados", "Buscando duplicados…", says, () => Same(files.FindAll(one => one.Length >= 50 * MB || In(media, one.Extension)), (keep, copy) => Add("duplicados", copy.Name, new[] { copy.FullName }, copy.Length, copy.LastWriteTime, "Copia idéntica de " + keep.FullName, 82).Original = keep.FullName));
        }
        Part("entornos", "Buscando entornos de Python…", says, Environments); Part("proyectos", "Buscando proyectos de programación abandonados…", says, Projects); Part("emuladores", "Revisando Android y Gradle…", says, Android);
        Part("modelos-dup", "Buscando modelos repetidos…", says, () =>
        {
            int from = list.Count; Repeated(); List<Suggestion> unify = list.GetRange(from, list.Count - from);
            // Un modelo repetido se unifica en lugar de ir a la cuarentena como duplicado común.
            list.RemoveAll(one => one.Category == "duplicados" && unify.Exists(other => other.Id == one.Id));
        });
        // Lo que rechazaste dos veces no se vuelve a sugerir.
        return Sorted(list.FindAll(one => Count("Rechazos", one.Id) < 2), (a, b) => a.Score != b.Score ? b.Score.CompareTo(a.Score) : b.Bytes.CompareTo(a.Bytes));
    }

    private static string Sum(Use use) { return Whole(Since(use.Last)).ToString(); }
    private void Downloaded()
    {
        string cache = Cleaner.Setting("HF_HOME", null), hub = Cleaner.Setting("HF_HUB_CACHE", null) ?? Cleaner.Setting("HUGGINGFACE_HUB_CACHE", null) ?? (cache != null ? cache + @"\hub" : on.profile + @"\.cache\huggingface\hub");
        foreach (string one in Cleaner.Folders(hub))
        {
            if (!Cleaner.Like(Cleaner.Leaf(one), "^(models|datasets)--") || !Fine(one)) continue; Use use = LastUse(one); if (use.Bytes < 50 * MB || Since(use.Last) < unused) continue;
            Add("modelos", "Hugging Face · " + Regex.Replace(Cleaner.Leaf(one), "^(models|datasets)--", "", RegexOptions.IgnoreCase).Replace("--", "/"), new[] { one }, use.Bytes, use.Last, "Descargado y sin usar hace " + Sum(use) + " días; se vuelve a bajar solo si hace falta", 65);
        }
        string torch = on.profile + @"\.cache\torch\hub\checkpoints";
        if (Directory.Exists(torch)) foreach (string one in Try(() => Directory.GetFiles(torch))) { Use use = LastUse(one); if (use.Bytes >= 50 * MB && Since(use.Last) >= unused && !Excluded(one)) Add("modelos", "PyTorch · " + Path.GetFileName(one), new[] { one }, use.Bytes, use.Last, "Pesos descargados por PyTorch; se vuelven a bajar si hacen falta", 65); }
        foreach (string root in new[] { on.profile + @"\.lmstudio\models", on.profile + @"\.cache\lm-studio\models" }) foreach (string by in Cleaner.Folders(root)) foreach (string one in Cleaner.Folders(by))
        {
            if (!Fine(one)) continue; Use use = LastUse(one); if (use.Bytes >= 100 * MB && Since(use.Last) >= unused) Add("modelos", "LM Studio · " + Cleaner.Leaf(one), new[] { one }, use.Bytes, use.Last, "Modelo sin usar hace " + Sum(use) + " días", 55);
        }
    }

    private void Ollama()
    {
        string root = Cleaner.Setting("OLLAMA_MODELS", on.profile + @"\.ollama\models"), manifests = root + @"\manifests"; if (!Directory.Exists(manifests)) return;
        // Con Ollama abierto no se toca nada: puede estar cargando el modelo.
        if (Cleaner.IsOpen("^ollama", Cleaner.Running())) return; var found = new List<KeyValuePair<string, List<string>>>(); var uses = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
        foreach (string file in Try(() => Directory.GetFiles(manifests, "*", SearchOption.AllDirectories)))
        {
            try
            {
                var manifest = (Hashtable)Data.Parse(File.ReadAllText(file)); var parts = new List<string>(); foreach (object one in Data.Many(manifest["layers"])) { var layer = one as Hashtable; if (layer != null && layer["digest"] is string) parts.Add((string)layer["digest"]); }
                var config = manifest["config"] as Hashtable; if (config != null && config["digest"] is string) parts.Add((string)config["digest"]); found.Add(new KeyValuePair<string, List<string>>(file, parts));
            }
            // Un modelo que no se entiende puede compartir partes con otro: sin saber cuáles, no se sugiere ninguno.
            catch (Exception) { return; }
        }
        foreach (var one in found) foreach (string part in one.Value) { int n; uses.TryGetValue(part, out n); uses[part] = n + 1; }
        foreach (var one in found)
        {
            var paths = new List<string> { one.Key }; long bytes = 0; DateTime last = new FileInfo(one.Key).LastWriteTime;
            foreach (string part in one.Value)
            {
                string blob = root + @"\blobs\" + part.Replace(':', '-'); if (uses[part] != 1 || !File.Exists(blob)) continue; var info = new FileInfo(blob); bytes += info.Length; paths.Add(blob); DateTime use = info.LastAccessTime > info.LastWriteTime ? info.LastAccessTime : info.LastWriteTime; if (use > last) last = use;
            }
            if (bytes < 100 * MB || Since(last) < unused || !paths.TrueForAll(Fine)) continue; string[] name = one.Key.Substring(manifests.Length + 1).Split('\\');
            Add("modelos", "Ollama · " + (name.Length >= 2 ? name[name.Length - 2] + ":" + name[name.Length - 1] : name[0]), paths.ToArray(), bytes, last, "Modelo de Ollama sin usar hace " + Whole(Since(last)) + " días", 60);
        }
    }

    // Modelos que no aparecen en ningún workflow guardado ni en las imágenes generadas, que guardan el workflow adentro.
    private void Comfy()
    {
        foreach (string[] install in Installs())
        {
            string home = install[1], place = home + @"\models"; if (install[0] != "comfyui" || !Directory.Exists(place)) continue; List<FileInfo> files = Models(new[] { place }); if (files.Count == 0) continue;
            Engine.ModelUse use = Engine.ModelsUsed(files.ConvertAll(one => one.Name).ToArray(), new[] { home + @"\user", home + @"\workflows" }, home + @"\output", 3000, 8 * (int)MB);
            // Sin workflows ni imágenes no hay con qué comparar: mejor no sugerir nada.
            if (use.Workflows + use.Images == 0) continue; string name = Cleaner.InstallName(home), where = use.Workflows + " workflows y " + use.Images + " imágenes";
            for (int i = 0; i < files.Count; i++)
            {
                // La fecha en que llegó a esta PC: la más nueva entre creación y modificación.
                FileInfo file = files[i]; DateTime arrived = file.CreationTime > file.LastWriteTime ? file.CreationTime : file.LastWriteTime; if (use.Used[i] || Since(arrived) < unused || Excluded(file.FullName)) continue;
                Add("modelos-comfy", name + " · " + file.FullName.Substring(place.Length).TrimStart('\\').Split('\\')[0] + "\\" + file.Name, new[] { file.FullName }, file.Length, arrived, "Ninguno de tus " + where + " lo usa; lo bajaste el " + Day(arrived), 45).Detail = new[] {
                    "Está en " + file.FullName + ".", "Revisé " + where + " de " + name + " y ninguno lo nombra.", "Si lo usás desde otra carpeta de workflows o lo pensás usar, no lo quites: un modelo se tarda en volver a bajar.", "Va a la cuarentena: si algo lo extraña, lo devolvés desde ahí." };
            }
        }
    }
    private List<FileInfo> Models(string[] roots) { return Engine.ModelFiles(Array.FindAll(roots, one => Directory.Exists(one) && Safe(one)), on.excluded, models); }

    private void Installers()
    {
        if (!Directory.Exists(on.downloads) || Excluded(on.downloads)) return;
        foreach (FileInfo one in new DirectoryInfo(on.downloads).GetFiles()) if (In(new[] { ".exe", ".msi", ".msix", ".msixbundle", ".appx", ".iso" }, one.Extension) && one.Length >= 5 * MB && Since(one.LastWriteTime) >= 30) Add("instaladores", one.Name, new[] { one.FullName }, one.Length, one.LastWriteTime, "Instalador descargado hace más de un mes", 72);
    }

    private void Leftovers()
    {
        string wim = Path.Combine(Path.GetTempPath(), "WinhanceWIM");
        if (Directory.Exists(wim) && Safe(wim))
        {
            Use use = LastUse(wim); if (use.Bytes > 0 && Since(use.Last) >= 1) Add("restos", "Imagen de Winhance", new[] { wim }, use.Bytes, use.Last, "Imagen de Windows que Winhance dejó en Temp", 80).Detail = new[] {
                "Winhance copia ahí la imagen de Windows mientras la modifica y no la borra al terminar.", "Está en la carpeta de temporales: la imagen que guardaste vos está en otro lado.", "Nadie la usa desde el " + Day(use.Last) + "." };
        }
        foreach (string one in Cleaner.Folders(on.roaming)) if (Cleaner.Leaf(one).StartsWith("suyu.backup-", StringComparison.OrdinalIgnoreCase))
        {
            Use use = LastUse(one); Add("restos", "Copia de Suyu (" + Cleaner.Leaf(one) + ")", new[] { one }, use.Bytes, use.Last, "Copia de seguridad vieja de un emulador", 70).Detail = new[] { "El nombre («suyu.backup-…») es el que usa el emulador Suyu cuando guarda una copia antes de actualizarse.",
                "Es una copia: la carpeta que usa el emulador es otra y no la toco.", "Nadie la usa desde el " + Day(use.Last) + ".", "Puede tener partidas guardadas. Si no estás seguro, abrí la ubicación y mirá." };
        }
    }

    // Carpetas de datos de programas que se abrieron alguna vez y ya no están. Cada una lleva en Detail las pruebas.
    private void Orphans()
    {
        var shelf = new AppShelf(folder); Dictionary<string, AppShelf.Trace> gone = shelf.Gone(); if (gone.Count == 0) return; var taken = new HashSet<string>(StringComparer.OrdinalIgnoreCase); var homes = new List<string>();
        foreach (AppInfo app in shelf.Installed())
        {
            Engine.AppNames names = AppShelf.Names(app); taken.UnionWith(names.Strong); taken.UnionWith(names.Weak); taken.UnionWith(names.Company); if (app.Folder != null) homes.Add(app.Folder);
            if (!string.IsNullOrEmpty(app.Package)) { string[] part = app.Package.Split('_')[0].Split('.'); taken.Add(Engine.Token(part[part.Length - 1])); }
        }
        // Lo que está abierto sin estar instalado también cuenta como que sigue ahí.
        foreach (string one in Cleaner.Running()) taken.Add(Engine.Token(one));
        foreach (string root in new[] { on.local, on.local + "Low", on.roaming, Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData), on.local + @"\Programs" }) foreach (string one in Cleaner.Folders(root))
        {
            string name = Path.GetFileName(one), token = Engine.Token(name); AppShelf.Trace proof; if (!gone.TryGetValue(token, out proof) || taken.Contains(token) || AppRules.IsGeneric(token) || !AppRules.FreePath(one) || !Fine(one) || homes.Exists(home => home.StartsWith(one + "\\", StringComparison.OrdinalIgnoreCase))) continue;
            Use use = LastUse(one); if (use.Bytes < MB || Since(use.Last) < 7) continue;
            Add("restos", "Restos de " + name, new[] { one }, use.Bytes, use.Last, "Lo dejó " + name + ", que ya no está instalado", 55).Detail = new[] {
                proof.When != null ? "Abriste " + proof.Path + " por última vez el " + Day(proof.When.Value) + ", y ese programa ya no existe." : "Windows recuerda a " + proof.Path + ", y ese programa ya no existe.",
                "La carpeta «" + name + "» se llama igual que ese programa.", "No encontré ninguna aplicación instalada con ese nombre ni de esa empresa.", "Nada cambió adentro desde el " + Day(use.Last) + "." };
        }
    }

    private void Screenshots()
    {
        string pictures = Environment.GetFolderPath(Environment.SpecialFolder.MyPictures), videos = Environment.GetFolderPath(Environment.SpecialFolder.MyVideos); var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (string[] place in new[] { new[] { pictures + @"\Screenshots", "Capturas de pantalla", "*.png;*.jpg;*.jpeg" }, new[] { pictures + @"\Capturas de pantalla", "Capturas de pantalla", "*.png;*.jpg;*.jpeg" }, new[] { videos + @"\Captures", "Grabaciones de la Xbox Game Bar", "*.mp4;*.png" }, new[] { videos + @"\Capturas", "Grabaciones de la Xbox Game Bar", "*.mp4;*.png" } })
        {
            if (!Directory.Exists(place[0]) || !Fine(place[0]) || !seen.Add(place[0])) continue; var files = new List<FileInfo>(); long bytes = 0; DateTime limit = DateTime.Now.AddDays(-unused);
            foreach (string mask in place[2].Split(';')) foreach (FileInfo one in new DirectoryInfo(place[0]).GetFiles(mask)) if (one.LastWriteTime < limit && !Excluded(one.FullName)) { files.Add(one); bytes += one.Length; } if (files.Count == 0 || bytes < 20 * MB) continue;
            DateTime first = files[0].LastWriteTime, last = first; foreach (FileInfo one in files) { if (one.LastWriteTime < first) first = one.LastWriteTime; if (one.LastWriteTime > last) last = one.LastWriteTime; } string count = Cleaner.Count(files.Count);
            Add("capturas", place[1] + " de más de " + unused + " días", files.ConvertAll(one => one.FullName).ToArray(), bytes, last, count + ", del " + Day(first) + " al " + Day(last), 40).Detail = new[] { "Están en " + place[0] + ".", "Son " + count + ", la más vieja del " + Day(first) + " y la más nueva del " + Day(last) + ".",
                "Las de los últimos días no se tocan. Si alguna te importa, abrí la carpeta y sacala antes." };
        }
    }

    // Archivos de las carpetas vigiladas, sin entrar en proyectos ni carpetas protegidas.
    private List<FileInfo> WatchedFiles(long least) { return FilesIn(Watched(), least); }
    private List<FileInfo> FilesIn(string[] roots, long least)
    {
        var files = new List<FileInfo>();
        foreach (string root in roots)
        {
            if (!Directory.Exists(root) || !Safe(root)) continue; var pending = new Stack<string>(); pending.Push(root);
            while (pending.Count > 0)
            {
                string place = pending.Pop(); if (Excluded(place)) continue; FileSystemInfo[] inside; try { inside = new DirectoryInfo(place).GetFileSystemInfos(); } catch (Exception) { continue; }
                foreach (FileSystemInfo one in inside)
                {
                    if ((one.Attributes & FileAttributes.ReparsePoint) != 0) continue; var file = one as FileInfo;
                    // La copia de tus carpetas no son duplicados para borrar.
                    if (file == null) { if (!string.Equals(one.Name, "NitroSweep - Copias", StringComparison.OrdinalIgnoreCase) && !In(projectFolders, one.Name) && !Directory.Exists(one.FullName + @"\.git")) pending.Push(one.FullName); }
                    else if (file.Length >= least && (file.Attributes & FileAttributes.System) == 0) files.Add(file);
                }
            }
        }
        return files;
    }

    // Un comprimido con una carpeta al lado con el mismo nombre: ya lo descomprimiste.
    private void Archives(List<FileInfo> files)
    {
        foreach (FileInfo one in files)
        {
            if (!In(new[] { ".zip", ".rar", ".7z" }, one.Extension) || one.Length < 10 * MB || Since(one.LastWriteTime) < 14 || Excluded(one.FullName)) continue; string beside = Path.Combine(one.DirectoryName, Path.GetFileNameWithoutExtension(one.Name)); if (!Directory.Exists(beside)) continue;
            // Una carpeta casi vacía no es lo descomprimido: quizás solo comparte el nombre.
            FileTools.SizeInfo inside = FileTools.Measure(beside, 0); if (inside.Files < 1 || inside.Bytes < one.Length / 4.0) continue;
            Add("comprimidos", one.Name, new[] { one.FullName }, one.Length, one.LastWriteTime, "Ya está descomprimido en la carpeta «" + Path.GetFileName(beside) + "», al lado", 70).Detail = new[] { "Al lado del archivo está la carpeta " + beside + ", con " + inside.Files + " archivos (" + Data.Size(inside.Bytes) + ").",
                "Si lo que necesitás está en esa carpeta, el comprimido sobra. Si lo querés guardar como respaldo, no lo quites." };
        }
    }

    // Archivos iguales. Se conserva el más antiguo, que suele ser el original. Dos enlaces al mismo archivo no ocupan el doble.
    private static void Same(List<FileInfo> files, Action<FileInfo, FileInfo> found)
    {
        var sizes = new Dictionary<long, List<FileInfo>>(); var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase); foreach (FileInfo one in files) { if (!seen.Add(one.FullName)) continue; List<FileInfo> group; if (!sizes.TryGetValue(one.Length, out group)) sizes[one.Length] = group = new List<FileInfo>(); group.Add(one); }
        foreach (List<FileInfo> size in sizes.Values)
        {
            if (size.Count < 2) continue; var equal = new Dictionary<string, List<FileInfo>>();
            foreach (FileInfo one in size) { string hash; try { hash = FileTools.SampleHash(one.FullName); } catch (Exception) { continue; } List<FileInfo> group; if (!equal.TryGetValue(hash, out group)) equal[hash] = group = new List<FileInfo>(); group.Add(one); }
            foreach (List<FileInfo> group in equal.Values)
            {
                List<FileInfo> order = Sorted(group, (a, b) => a.CreationTime.CompareTo(b.CreationTime)); for (int i = 1; i < order.Count; i++) { try { if (FileTools.SameFile(order[0].FullName, order[i].FullName)) continue; } catch (Exception) { continue; } found(order[0], order[i]); }
            }
        }
    }
    private void Repeated()
    {
        var roots = new List<string>(); foreach (string[] one in Installs()) roots.Add(one[1] + @"\models"); roots.Add(on.profile + @"\.lmstudio\models"); roots.Add(on.profile + @"\.cache\lm-studio\models"); roots.Add(on.downloads); roots.AddRange(Watched());
        Same(Models(roots.ToArray()), (keep, copy) =>
        {
            if (!string.Equals(Path.GetPathRoot(keep.FullName), Path.GetPathRoot(copy.FullName), StringComparison.OrdinalIgnoreCase) || !Fine(copy.FullName)) return;
            Suggestion made = Add("modelos-dup", copy.Name, new[] { copy.FullName }, copy.Length, copy.LastWriteTime, "Igual a " + keep.FullName + ". Lo convierto en un enlace a ese archivo: las dos rutas siguen funcionando", 82); made.Original = keep.FullName; made.Unify = true;
        });
    }

    private bool Installed(string path) { return Installs().Exists(one => path.Equals(one[1], StringComparison.OrdinalIgnoreCase) || path.StartsWith(one[1].TrimEnd('\\') + "\\", StringComparison.OrdinalIgnoreCase)); }
    // Los de ComfyUI o WebUI no se tocan.
    private void Environments()
    {
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase); var places = new List<KeyValuePair<string, int>>(); foreach (string one in Watched()) places.Add(new KeyValuePair<string, int>(one, 5)); places.Add(new KeyValuePair<string, int>(on.profile, 4));
        foreach (var place in places) if (Directory.Exists(place.Key)) foreach (string hit in FileTools.FindVirtualEnvs(place.Key, place.Value, Cleaner.searchSkip))
        {
            string path = hit.Split(new[] { '|' }, 2)[1]; if (!seen.Add(path) || Installed(path) || !Fine(path)) continue; Use use = LastUse(path); int days = Whole(Since(use.Last)); if (use.Bytes < 50 * MB || days < unused) continue; string project = Path.GetDirectoryName(path);
            Add("entornos", "Python · " + Cleaner.Leaf(project) + "\\" + Cleaner.Leaf(path), new[] { path }, use.Bytes, use.Last, File.Exists(project + @"\requirements.txt") || File.Exists(project + @"\pyproject.toml") ? "Sin usar hace " + days + " días; se vuelve a crear con las dependencias del proyecto" : "Entorno de Python sin usar hace " + days + " días", 55);
        }
    }

    private static string Abandoned(DateTime date) { int days = Whole(Since(date)); return days < 60 ? days + " días" : days < 730 ? (int)Math.Floor(days / 30.4) + " meses" : Math.Round(days / 365.25, 1).ToString("0.#", CultureInfo.GetCultureInfo("es-AR")) + " años"; }
    // Un proyecto sin cambios en su código: se sugiere quitar lo que se genera solo. El código no se toca.
    private void Projects()
    {
        var places = new List<KeyValuePair<string, int>>(); Action<string, int> look = (path, deep) => places.Add(new KeyValuePair<string, int>(path, deep)); foreach (string one in Watched()) look(one, 5); look(on.profile, 4);
        foreach (string one in new[] { @"source\repos", "Projects", "Proyectos", "dev", "code", "git", "repos", @"Documents\GitHub", "Desktop" }) look(Path.Combine(on.profile, one), 5);
        foreach (string root in on.drives) foreach (string one in Cleaner.Folders(root)) if (Cleaner.Like(Path.GetFileName(one), "^(dev|code|src|git|repos|projects?|proyectos?|programaci[oó]n|desarrollo|workspace)$")) look(one, 5);
        var skip = new List<string>(Cleaner.searchSkip) { "Downloads", "Descargas" }; var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var place in places) if (Directory.Exists(place.Key)) foreach (string hit in FileTools.FindProjects(place.Key, place.Value, skip.ToArray())) { string[] part = hit.Split(new[] { '|' }, 2); if (seen.Add(part[1])) Project(Array.Find(kinds, one => one[0] == part[0]), part[1]); }
    }
    private void Project(string[] kind, string path)
    {
        // Lo que está dentro de carpetas con punto (.vscode, .dsh…) es de los programas, no un proyecto tuyo.
        if (kind == null || Installed(path) || Regex.IsMatch(path, @"\\\.[^\\]+\\") || !Fine(path)) return; var owners = new List<string> { path };
        if (kind[0] == "dotnet") foreach (string one in Cleaner.Folders(path)) if (!In(noise, Cleaner.Leaf(one)) && Try(() => Directory.GetFiles(one, "*.*proj")).Length > 0) owners.Add(one);
        var parts = new List<string>(); foreach (string owner in owners) for (int i = 3; i < kind.Length; i++) { string one = Path.Combine(owner, kind[i]); if (Directory.Exists(one) && Fine(one)) parts.Add(one); } if (parts.Count == 0) return;
        FileTools.ProjectActivity activity = FileTools.LastSourceChange(path, noise, 200000); if (activity.LastChange == DateTime.MinValue) return; DateTime last = activity.LastChange.ToLocalTime(); if (Math.Floor(Since(last)) < unused) return;
        long bytes = 0; var kept = new List<string>(); var says = new List<string>(); foreach (string one in parts) { long size = FileTools.Measure(one, 0).Bytes; if (size <= 0) continue; bytes += size; kept.Add(one); says.Add(one.Substring(path.Length).TrimStart('\\') + " (" + Data.Size(size) + ")"); } if (bytes < 20 * MB) return;
        string name = Cleaner.Leaf(path), ago = Abandoned(last);
        Add("proyectos", name + " · proyecto " + kind[1], kept.ToArray(), bytes, last, "Sin cambios desde el " + Day(last) + " (hace " + ago + "); se recupera con «" + kind[2] + "»", 60).Detail = new[] { "Proyecto: " + name + " (" + kind[1] + ").", "Carpeta: " + path,
            "Último cambio en su código: " + Day(last) + ", hace " + ago + (string.IsNullOrEmpty(activity.File) ? "" : " (" + Path.GetFileName(activity.File) + ")") + ".", "Lo que se quita: " + string.Join(", ", says.ToArray()) + ". Son dependencias y compilados que se generan solos; tu código no se toca.",
            "Si lo retomás: abrí la carpeta y corré «" + kind[2] + "». Mientras tanto queda en la cuarentena, por si lo querés restaurar." };
    }

    // Teléfonos virtuales de Android y cachés de Gradle sin usar hace una semana. Con Android Studio, un emulador o algo de Java abierto no se toca nada.
    private void Android()
    {
        if (Cleaner.IsOpen("^(studio64|idea64|emulator|qemu-system|java|gradle)", Cleaner.Running())) return; string home = Cleaner.Setting("ANDROID_AVD_HOME", on.profile + @"\.android\avd"), gradle = Cleaner.Setting("GRADLE_USER_HOME", on.profile + @"\.gradle");
        if (Directory.Exists(home)) foreach (string file in Try(() => Directory.GetFiles(home, "*.ini")))
        {
            string text; try { text = File.ReadAllText(file); } catch (Exception) { continue; } string name = Path.GetFileNameWithoutExtension(file); Match at = Regex.Match(text, @"^path=(.+?)\s*$", RegexOptions.Multiline | RegexOptions.IgnoreCase); string phone = at.Success ? at.Groups[1].Value : home + "\\" + name + ".avd";
            if (!Directory.Exists(phone) || !Cleaner.Like(phone, @"\.avd$") || !Fine(phone)) continue; Use use = LastUse(phone); int days = (int)Math.Floor(Since(use.Last)); if (use.Bytes < 100 * MB || days < 7) continue;
            Add("emuladores", "Emulador de Android · " + name, new[] { phone, file }, use.Bytes, use.Last, "Teléfono virtual sin abrir hace " + days + " días", 30).Detail = new[] { "Es un teléfono virtual que creaste en Android Studio, con las apps y los datos que le instalaste.", "Nadie lo abre desde el " + Day(use.Last) + ".", "Lo podés crear de nuevo, pero vacío. Si tenés algo adentro que te importe, no lo quites." };
        }
        var versions = new List<string>(Array.FindAll(Cleaner.Folders(gradle + @"\caches"), one => Regex.IsMatch(Path.GetFileName(one), @"^\d+(\.\d+)+"))); versions.AddRange(Cleaner.Folders(gradle + @"\wrapper\dists"));
        foreach (string one in versions)
        {
            if (!Fine(one)) continue; Use use = LastUse(one); int days = (int)Math.Floor(Since(use.Last)); if (use.Bytes < 50 * MB || days < 7) continue; string leaf = Path.GetFileName(one);
            Add("emuladores", char.IsDigit(leaf[0]) ? "Gradle " + leaf + " · caché" : leaf + " · programa", new[] { one }, use.Bytes, use.Last, "Sin usar hace " + days + " días; se vuelve a bajar al compilar", 45).Detail = new[] { "Gradle compila proyectos de Android y Java, y guarda esto para ir más rápido.", "Tus proyectos están en otro lado: no se tocan.", "Nadie lo usa desde el " + Day(use.Last) + ". La próxima compilación va a tardar más y necesita internet." };
        }
    }

    // ---- A pedido: la misma foto o el mismo video con otro tamaño o calidad

    public sealed class Search { public int Files, Unread; public List<Suggestion> Found = new List<Suggestion>(); }
    private static readonly string[] photos = { ".jpg", ".jpeg", ".png", ".bmp", ".tif", ".tiff", ".heic", ".heif", ".webp" }, films = { ".mp4", ".mov", ".mkv", ".avi", ".webm", ".m4v", ".wmv", ".mpg", ".mpeg", ".3gp", ".mts", ".m2ts" };

    // Las carpetas vigiladas y las de Windows para eso, sin repetir las que están una adentro de otra.
    private string[] Places(params Environment.SpecialFolder[] more)
    {
        var roots = new List<string>(Watched()); Func<string, string, bool> inside = (path, root) => path.StartsWith(root.TrimEnd('\\') + "\\", StringComparison.OrdinalIgnoreCase);
        foreach (Environment.SpecialFolder one in more) { string place = Environment.GetFolderPath(one); if (place.Length == 0 || roots.Exists(root => string.Equals(root, place, StringComparison.OrdinalIgnoreCase) || inside(place, root))) continue; roots.RemoveAll(root => inside(root, place)); roots.Add(place); } return roots.ToArray();
    }
    // Sin repetidos y sin lo que está solo en la nube: abrirlo lo bajaría.
    private List<FileInfo> Media(string[] roots, long least, string[] kinds)
    {
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase); return FilesIn(roots, least).FindAll(one => In(kinds, one.Extension) && !CopyState.InCloud(one.Attributes) && seen.Add(one.FullName));
    }
    // Nunca de confianza alta: dos tomas casi iguales pueden ser dos recuerdos.
    private void Twin(Search made, string category, FileInfo copy, int wide, int high, string keep, int keepWide, int keepHigh)
    {
        string name = Path.GetFileName(keep); Suggestion one = Add(category, copy.Name, new[] { copy.FullName }, copy.Length, copy.LastWriteTime, wide == keepWide && high == keepHigh ? "Igual de grande que «" + name + "», pero con menos calidad" : "Es de " + wide + " × " + high + "; «" + name + "» es de " + keepWide + " × " + keepHigh, 55);
        if (Count("Rechazos", one.Id) >= 2) return; one.Score = Math.Min(70, one.Score); if (one.Confidence == "Alta") one.Confidence = "Media"; one.Similar = keep; made.Found.Add(one);
    }

    // PhotoIndex anota por dónde va en una tabla: acá esa anotación se convierte en un aviso cada tantas fotos.
    private sealed class Steps : Hashtable
    {
        private readonly Action<string> says; private readonly int total; public Steps(Action<string> says, int total) { this.says = says; this.total = total; }
        public override object this[object key] { get { return base[key]; } set { base[key] = value; if (key as string == "Hecho" && (int)value % 25 == 0) says("Comparando " + total + " fotos… " + value); } }
    }
    public Search Photos(Action<string> says) { return Photos(says, null); }
    public Search Photos(Action<string> says, string[] roots)
    {
        if (says != null) says("Buscando fotos…"); var made = new Search(); List<string> files = Media(roots ?? Places(Environment.SpecialFolder.MyPictures), 30 * KB, photos).ConvertAll(one => one.FullName); made.Files = files.Count; if (says != null) says("Comparando " + files.Count + " fotos…");
        foreach (PhotoPair pair in PhotoIndex.FindSimilar(files.ToArray(), Path.Combine(folder, "fotos.txt"), says == null ? null : new Steps(says, files.Count))) Twin(made, "parecidas", new FileInfo(pair.Copy.Path), pair.Copy.Width, pair.Copy.Height, pair.Keep.Path, pair.Keep.Width, pair.Keep.Height); return made;
    }

    private sealed class Film { public FileInfo File; public double Seconds; public int Wide, High; public PhotoInfo[] Frames; }
    public Search Videos(Action<string> says) { return Videos(says, null); }
    public Search Videos(Action<string> says, string[] roots)
    {
        if (says != null) says("Buscando videos…"); var made = new Search(); List<FileInfo> files = Media(roots ?? Places(Environment.SpecialFolder.MyVideos, Environment.SpecialFolder.MyPictures), 500 * KB, films); files.Sort((a, b) => string.Compare(a.FullName, b.FullName, StringComparison.CurrentCultureIgnoreCase)); made.Files = files.Count;
        string file = Path.Combine(folder, "videos.json"), today = DateTime.Now.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture); Hashtable old = Data.Read(file), saved = new Hashtable(StringComparer.CurrentCultureIgnoreCase); var some = new List<Film>(); int at = 0;
        foreach (FileInfo one in files)
        {
            if (says != null) says("Leyendo " + files.Count + " videos… " + ++at); string mark = one.Length + "|" + one.LastWriteTimeUtc.Ticks; var info = old[one.FullName] as Hashtable;
            // El que no se pudo leer se vuelve a probar otro día: quizás instalaste el códec que faltaba.
            if (info == null || info["Marca"] as string != mark || (Number(info["Segundos"]) == 0 && info["Leido"] as string != today))
            {
                info = new Hashtable(StringComparer.CurrentCultureIgnoreCase); try { VideoReader.Info read = VideoReader.Read(one.FullName); info["Segundos"] = read.Seconds; info["Ancho"] = read.Wide; info["Alto"] = read.High; } catch (Exception) { info["Segundos"] = 0; info["Leido"] = today; } info["Marca"] = mark;
            }
            // Sin códec, dañado o de menos de 3 segundos: no se compara.
            saved[one.FullName] = info; double seconds = Number(info["Segundos"]); if (seconds >= 3) some.Add(new Film { File = one, Seconds = seconds, Wide = (int)Data.Long(info["Ancho"]), High = (int)Data.Long(info["Alto"]) }); else if (seconds == 0) made.Unread++;
        }
        // Es solo para no leerlos de nuevo: si estaba dañado, se empieza otro.
        try { Data.Update(file, was => saved); } catch (FormatException) { File.Delete(file); Data.Update(file, was => saved); } if (says != null) says("Comparando los que duran lo mismo…");
        // Primero el de más resolución; con la misma, el que más pesa.
        some = Sorted(some, (a, b) => { int by = ((long)b.Wide * b.High).CompareTo((long)a.Wide * a.High); return by != 0 ? by : b.File.Length.CompareTo(a.File.Length); }); var used = new bool[some.Count];
        Func<Film, PhotoInfo[]> look = one => { if (one.Frames == null) try { one.Frames = VideoReader.Frames(one.File.FullName); } catch (Exception) { one.Frames = new PhotoInfo[0]; } return one.Frames; };
        for (int i = 0; i < some.Count; i++) for (int j = i + 1; j < some.Count && !used[i]; j++)
        {
            Film keep = some[i], copy = some[j]; if (used[j] || Math.Abs(keep.Seconds - copy.Seconds) > 0.5 || !VideoReader.Same(look(keep), look(copy))) continue;
            // Los idénticos ya aparecen como duplicados.
            try { if (keep.File.Length == copy.File.Length && FileTools.SameContent(keep.File.FullName, copy.File.FullName)) continue; } catch (Exception) { continue; }
            used[j] = true; Twin(made, "videos", copy.File, copy.Wide, copy.High, keep.File.FullName, keep.Wide, keep.High);
        }
        return made;
    }

    // ---- Volver automática una categoría que ya aceptaste varias veces

    // Se pregunta una sola vez por categoría, y nunca por las que siempre se consultan.
    public static string Offer(string folder)
    {
        Hashtable all = Data.Read(Path.Combine(folder, "aprendizaje.json")), taken = all["Aceptaciones"] as Hashtable, asked = all["Promociones"] as Hashtable, levels = Data.Read(Path.Combine(folder, "ajustes.json"))["Niveles"] as Hashtable; if (taken == null) return null;
        foreach (string[] one in Categories)
        {
            string level = levels == null ? null : levels[one[0]] as string; if (Data.Long(taken[one[0]]) < 3 || (asked != null && asked[one[0]] != null) || one[0] == "parecidas" || one[0] == "videos" || AlwaysAsk(one[0]) || level == "Automatico" || level == "Nunca") continue; return one[0];
        }
        return null;
    }
    public static bool AlwaysAsk(string category) { return In(new[] { "modelos-comfy", "proyectos", "capturas", "emuladores" }, category); }
    public static void Answer(string folder, string category, bool alone)
    {
        // Primero el ajuste: si no se puede guardar, la pregunta sigue en pie.
        if (alone) Data.Update(Path.Combine(folder, "ajustes.json"), old => { Hashtable all = old as Hashtable ?? new Hashtable(StringComparer.CurrentCultureIgnoreCase); Table(all, "Niveles")[category] = "Automatico"; return all; });
        Data.Update(Path.Combine(folder, "aprendizaje.json"), old => { Hashtable all = old as Hashtable ?? new Hashtable(StringComparer.CurrentCultureIgnoreCase); Table(all, "Promociones")[category] = DateTime.Now.ToString("o"); return all; });
    }

    // ---- Aplicar

    // Los modelos repetidos se unifican y el resto va a la cuarentena. Todo se comprueba de nuevo, con los ajustes de este momento.
    public long Apply(Suggestion one, string origin)
    {
        on.Load(); if (one.Paths.Length == 0) throw new InvalidOperationException("No hay nada para mover.");
        foreach (string path in one.Paths) { if (!Safe(path)) throw new InvalidOperationException("Ruta no permitida: " + path); if (Excluded(path)) throw new InvalidOperationException("Ruta excluida: " + path); }
        if (one.Similar != null && !File.Exists(one.Similar)) throw new InvalidOperationException("El otro archivo ya no existe, así que este no lo toco.");
        if (one.Original != null && !File.Exists(one.Original)) throw new InvalidOperationException("El original ya no existe.");
        if (one.Unify)
        {
            string copy = one.Paths[0]; if (!Safe(one.Original)) throw new InvalidOperationException("Ruta no permitida: " + one.Original); if (!File.Exists(copy)) throw new InvalidOperationException("La copia ya no existe."); long saved = FileTools.ReplaceWithHardLink(one.Original, copy);
            Records.Log(folder, "Unificado (" + origin + ")", one.Name, saved, copy + " -> " + one.Original); if (saved > 0) Records.Freed(folder, saved, "Modelos unificados (" + origin + ")"); return saved;
        }
        if (one.Original != null && !FileTools.SameContent(one.Original, one.Paths[0])) throw new InvalidOperationException("El archivo ya no es idéntico al original.");
        return Keep(one, origin);
    }

    private string Place(string path)
    {
        string root = Path.GetPathRoot(path); if (root.Equals(on.root, StringComparison.OrdinalIgnoreCase)) return Path.Combine(folder, "Cuarentena");
        string place = Path.Combine(root, "LimpiadorIA.Cuarentena"); if (!Directory.Exists(place)) { DirectoryInfo made = Directory.CreateDirectory(place); made.Attributes |= FileAttributes.Hidden; } return place;
    }
    private long Keep(Suggestion one, string origin)
    {
        string id = DateTime.Now.ToString("yyyyMMdd-HHmmss") + "-" + Guid.NewGuid().ToString("N").Substring(0, 6); var parts = new List<Hashtable>(); long moved = 0; bool recycled = false; int index = 0;
        try
        {
            foreach (string path in one.Paths)
            {
                index++; bool file = File.Exists(path); if (!file && !Directory.Exists(path)) continue; long size = FileTools.Measure(path, 0).Bytes;
                try { string slot = Path.Combine(Place(path), id, index.ToString()), target = Path.Combine(slot, Path.GetFileName(path)); Directory.CreateDirectory(slot); if (file) File.Move(path, target); else Directory.Move(path, target); parts.Add(new Hashtable { { "Original", path }, { "Guardado", target } }); }
                // Sin permiso para crear la cuarentena en esa unidad: se usa la Papelera.
                catch (UnauthorizedAccessException) { DriveRecycleBin.Recycle(IntPtr.Zero, path); parts.Add(new Hashtable { { "Original", path }, { "Guardado", null } }); recycled = true; }
                moved += size;
            }
            if (parts.Count == 0) throw new FileNotFoundException("Ya no está en su lugar.");
            var item = new Hashtable { { "Id", id }, { "Nombre", one.Name }, { "Motivo", one.Reason }, { "Categoria", one.Category }, { "Bytes", moved }, { "Fecha", DateTime.Now.ToString("o") }, { "Elementos", parts.ToArray() }, { "Papelera", recycled },
                { "Vence", DateTime.Now.AddDays(on.settings["DiasCuarentena"] == null ? 14 : Data.Long(on.settings["DiasCuarentena"])).ToString("o") } };
            // Va adentro del intento: algo movido que no quedó en la lista no se puede restaurar.
            if (parts.Exists(part => part["Guardado"] != null)) Quarantine.Add(folder, item);
        }
        catch (Exception)
        {
            // Si algo falla a mitad, se devuelve lo que ya se movió.
            foreach (Hashtable part in parts) { string at = part["Guardado"] as string, home = (string)part["Original"]; if (at != null) try { if (File.Exists(at)) File.Move(at, home); else Directory.Move(at, home); } catch (Exception) { } } throw;
        }
        Records.Log(folder, "Cuarentena (" + origin + ")", one.Name, moved, string.Join("; ", one.Paths)); Records.Freed(folder, moved, "Cuarentena (" + origin + ")"); return moved;
    }
}

// Windows abre los videos con sus propios códecs, desde su biblioteca moderna. No hay referencia a ella al compilar: se la busca al usarla.
public static class VideoReader
{
    public sealed class Info { public double Seconds; public int Wide, High; }
    private const System.Reflection.BindingFlags open = System.Reflection.BindingFlags.Public | System.Reflection.BindingFlags.Static; private const string helper = ", System.Runtime.WindowsRuntime, Version=4.0.0.0, Culture=neutral, PublicKeyToken=b77a5c561934e089";
    private static Type Modern(string name, string home) { return Type.GetType(name + ", " + home + ", ContentType=WindowsRuntime", true); }
    private static Type Clip { get { return Modern("Windows.Media.Editing.MediaClip", "Windows.Media"); } }
    private static object Get(object of, string name) { return of.GetType().GetProperty(name).GetValue(of, null); }

    private static object Wait(object work, Type kind)
    {
        foreach (System.Reflection.MethodInfo one in Type.GetType("System.WindowsRuntimeSystemExtensions" + helper, true).GetMethods(open))
        {
            System.Reflection.ParameterInfo[] with = one.GetParameters(); if (one.Name != "AsTask" || with.Length != 1 || with[0].ParameterType.Name != "IAsyncOperation`1") continue;
            var task = (System.Threading.Tasks.Task)one.MakeGenericMethod(kind).Invoke(null, new[] { work }); if (!task.Wait(20000)) throw new TimeoutException("Windows tardó demasiado en leer ese video."); return Get(task, "Result");
        }
        throw new NotSupportedException("Este Windows no puede leer videos.");
    }
    private static object Open(string path)
    {
        Type file = Modern("Windows.Storage.StorageFile", "Windows.Storage"); object found = Wait(file.GetMethod("GetFileFromPathAsync").Invoke(null, new object[] { path }), file); return Wait(Clip.GetMethod("CreateFromFileAsync").Invoke(null, new[] { found }), Clip);
    }
    private static double Length(object clip) { return ((TimeSpan)Get(clip, "OriginalDuration")).TotalSeconds; }
    public static Info Read(string path) { object clip = Open(path), format = Clip.GetMethod("GetVideoEncodingProperties").Invoke(clip, null); return new Info { Seconds = Length(clip), Wide = Convert.ToInt32(Get(format, "Width")), High = Convert.ToInt32(Get(format, "Height")) }; }

    // Cinco momentos repartidos por el video, cada uno resumido como una foto.
    public static PhotoInfo[] Frames(string path)
    {
        object clip = Open(path); Type kind = Modern("Windows.Media.Editing.MediaComposition", "Windows.Media"), picture = Modern("Windows.Graphics.Imaging.ImageStream", "Windows.Graphics"), exact = Modern("Windows.Media.Editing.VideoFramePrecision", "Windows.Media"); object film = Activator.CreateInstance(kind); var made = new List<PhotoInfo>();
        typeof(ICollection<>).MakeGenericType(Clip).GetMethod("Add").Invoke(Get(film, "Clips"), new[] { clip }); System.Reflection.MethodInfo take = kind.GetMethod("GetThumbnailAsync"), stream = null;
        foreach (System.Reflection.MethodInfo one in Type.GetType("System.IO.WindowsRuntimeStreamExtensions" + helper, true).GetMethods(open)) if (one.Name == "AsStreamForRead" && one.GetParameters().Length == 1) stream = one;
        foreach (double part in new[] { 0.12, 0.31, 0.5, 0.69, 0.88 })
        {
            object shot = Wait(take.Invoke(film, new object[] { TimeSpan.FromSeconds(Length(clip) * part), 320, 0, Enum.Parse(exact, "NearestFrame") }), picture);
            using (var bytes = (Stream)stream.Invoke(null, new[] { shot })) using (System.Drawing.Image image = System.Drawing.Image.FromStream(bytes)) made.Add(PhotoIndex.Describe(image));
        }
        return made.ToArray();
    }

    // Iguales si coinciden al menos tres momentos con detalle y ninguno contradice. Los negros o lisos no cuentan.
    public static bool Same(PhotoInfo[] a, PhotoInfo[] b)
    {
        int equal = 0; if (a.Length != 5 || b.Length != 5) return false; for (int i = 0; i < 5; i++) { if (a[i].Flat && b[i].Flat) continue; if (!PhotoIndex.Similar(a[i], b[i])) return false; equal++; } return equal >= 3;
    }
}
