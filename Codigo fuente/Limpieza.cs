using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Text.RegularExpressions;
using System.Threading;

// Qué cachés se pueden limpiar y su limpieza, sin PowerShell: las mismas reglas que Get-CacheCatalog, Measure-Catalog e Invoke-CacheClean del motor.

// ---------------------------------------------------------------- Lo que queda anotado

public static class Records
{
    public static void Log(string folder, string action, string source, long bytes, string detail) { Data.Append(Path.Combine(folder, "registro-limpieza.log"), DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss zzz") + " | " + action + " | " + source + " | " + bytes + " bytes | " + detail); }
    public static void Freed(string folder, long bytes, string origin)
    {
        try
        {
            Data.Update(Path.Combine(folder, "historial.json"), old =>
            {
                var all = old == null ? new Hashtable(StringComparer.CurrentCultureIgnoreCase) : (Hashtable)old; var kept = new List<object>(); DateTime when;
                foreach (object one in Data.Many(all["Liberado"])) { var table = one as Hashtable; if (table != null && DateTime.TryParse(table["Fecha"] as string, out when) && when > DateTime.Now.AddDays(-400)) kept.Add(table); }
                kept.Add(new Hashtable { { "Fecha", DateTime.Now.ToString("o") }, { "Bytes", bytes }, { "Origen", origin } }); all["Liberado"] = kept.ToArray(); if (all["Muestras"] == null) all["Muestras"] = new object[0]; return all;
            });
        }
        catch (Exception) { }
    }

    // El espacio libre de cada unidad, como mucho una vez por hora. seen: lo que midió el guardián de la bandeja; sin eso, mide ahora.
    public static void Free(string folder, List<KeyValuePair<DateTime, Hashtable>> seen)
    {
        string file = Path.Combine(folder, "historial.json"); DateTime now = DateTime.Now; Func<object, DateTime> when = one => { DateTime date; var table = one as Hashtable; return table != null && DateTime.TryParse(table["Fecha"] as string, out date) ? date : DateTime.MinValue; };
        object[] before = Data.Many(Data.Read(file)["Muestras"]); DateTime from = before.Length == 0 ? DateTime.MinValue : when(before[before.Length - 1]); var fresh = new List<object>();
        if (seen != null && seen.Count > 0) { foreach (var one in seen) if ((one.Key - from).TotalMinutes >= 55) { from = one.Key; fresh.Add(new Hashtable { { "Fecha", from.ToString("o") }, { "Libre", one.Value } }); } }
        else if ((now - from).TotalMinutes >= 55) { var free = new Hashtable(); foreach (DriveInfo one in DriveInfo.GetDrives()) if (one.IsReady && one.DriveType == DriveType.Fixed) free[one.Name] = one.AvailableFreeSpace; fresh.Add(new Hashtable { { "Fecha", now.ToString("o") }, { "Libre", free } }); }
        if (fresh.Count == 0) return;
        Data.Update(file, old =>
        {
            // Los últimos 90 días quedan completos; de ahí hasta un año, una medición por día para el gráfico.
            Hashtable all = old as Hashtable ?? new Hashtable(StringComparer.CurrentCultureIgnoreCase); var kept = new List<object>(); var days = new HashSet<DateTime>();
            foreach (object one in Data.Many(all["Muestras"])) { DateTime date = when(one); if (date > now.AddDays(-90)) kept.Add(one); else if (date >= now.AddDays(-365) && days.Add(date.Date)) kept.Add(one); }
            kept.AddRange(fresh); all["Muestras"] = kept.ToArray(); if (all["Liberado"] == null) all["Liberado"] = new object[0]; return all;
        });
    }
}

public sealed class CacheEntry
{
    public string Id, Name, Category, Process, Key, Admin; public List<string> Paths = new List<string>(); public int Age, Idle; public string[] Skip = new string[0], Groups = new string[0]; public CacheEntry Copy() { return (CacheEntry)MemberwiseClone(); }
}
public sealed class CacheRow { public CacheEntry Entry; public long Bytes; public int Files; public bool Open, Unmeasured; }
public sealed class CacheResult { public bool Cut; public string Name, Reason, Error; public long Bytes; public int Files, Failed; public bool Skipped, Closed, Stuck; }

public sealed class Cleaner
{
    // Categoría, nombre y nivel de fábrica. Las de «solo preguntar» nunca pasan a Automático.
    public static readonly string[][] Categories = {
        new[] { "apps-ia", "Apps de IA", "Automatico" }, new[] { "navegadores", "Navegadores", "Automatico" }, new[] { "apps", "Otros programas", "Automatico" }, new[] { "sistema", "Sombreadores y Windows", "Automatico" },
        new[] { "desarrollo", "Herramientas de desarrollo", "Automatico" }, new[] { "compilado", "Compilaciones guardadas", "Sugerido" }, new[] { "paquetes", "Paquetes para actualizar", "Sugerido" }, new[] { "temporales", "Archivos temporales", "Automatico" }, new[] { "windows", "Windows (pide permiso)", "Sugerido" } };
    public static bool OnlyAsk(string category) { return category == "compilado" || category == "paquetes" || category == "windows"; }

    private static readonly string[] cacheNames = { "Cache", "Code Cache", "GPUCache", "GPUPersistentCache", "GrShaderCache", "ShaderCache", "DawnGraphiteCache", "DawnWebGPUCache" };
    internal static readonly string[] searchSkip = { "Windows", "Program Files", "Program Files (x86)", "ProgramData", "$RECYCLE.BIN", "System Volume Information", "Recovery", "PerfLogs", "AppData", "node_modules", ".git", "site-packages", "LimpiadorIA.Cuarentena", "steamapps", "WindowsApps", ".cache", "__pycache__", "Lib", "include", "Scripts" };
    private static readonly string[] profileSkip = { "Packages", "Temp", "Google", "BraveSoftware", "Mozilla", "Vivaldi", "Opera Software", "Programs", "torch_extensions", "D3DSCache", "NVIDIA", "AMD", "pip", "uv", "npm-cache", "Yarn", "NuGet", "LimpiadorIA", "node_modules", ".git", "Extensions", "IndexedDB", "Local Storage", "Session Storage", "databases", "blob_storage", "User Data" };
    // ComfyUI puede estar a mitad de una imagen, y los servicios de juegos son de Windows: esos no se cierran nunca.
    private static readonly string[] neverClose = { "^python", "^(gamingservices|xboxpcapp)" };

    // Nombre de carpeta normalizado: nombre visible, categoría y procesos.
    private static readonly Dictionary<string, string[]> known = Known();
    private static Dictionary<string, string[]> Known()
    {
        string epic = "^(epicgameslauncher|epicwebhelper)", teams = "^(ms-teams|teams)(?:$|-)"; var all = new Dictionary<string, string[]>(StringComparer.OrdinalIgnoreCase);
        Action<string, string, string, string> add = (key, name, category, process) => all[key] = new[] { name, category, process };
        add("claude", "Claude", "apps-ia", "^claude"); add("claudedata", "Claude", "apps-ia", "^claude"); add("codex", "Codex", "apps-ia", "^(codex(?:$|-(?!windows-sandbox-service$))|chatgpt)"); add("chatgpt", "ChatGPT", "apps-ia", "^chatgpt");
        add("cursor", "Cursor", "apps-ia", "^cursor"); add("windsurf", "Windsurf", "apps-ia", "^windsurf"); add("perplexity", "Perplexity", "apps-ia", "^perplexity"); add("lmstudio", "LM Studio", "apps-ia", "^(lm studio|lmstudio|lms|llmster)(?:$|[- ])");
        add("jan", "Jan", "apps-ia", "^jan"); add("msty", "Msty", "apps-ia", "^msty"); add("anythingllm", "AnythingLLM", "apps-ia", "^anythingllm"); add("gpt4all", "GPT4All", "apps-ia", "^(gpt4all|chat)$"); add("pinokio", "Pinokio", "apps-ia", "^pinokio");
        add("ollama", "Ollama", "apps-ia", "^ollama"); add("copilot", "Copilot", "apps-ia", "^copilot"); add("code", "VS Code", "apps", "^code(?:$|[ -])"); add("discord", "Discord", "apps", "^discord"); add("slack", "Slack", "apps", "^slack");
        add("teams", "Teams", "apps", teams); add("msteams", "Teams", "apps", teams); add("githubdesktop", "GitHub Desktop", "apps", "^githubdesktop"); add("epicgameslauncher", "Epic Games Launcher", "apps", epic); add("eglv2", "Epic Games Launcher", "apps", epic);
        add("spotify", "Spotify", "apps", "^spotify"); add("notion", "Notion", "apps", "^notion"); add("obsidian", "Obsidian", "apps", "^obsidian"); add("whatsapp", "WhatsApp", "apps", "^whatsapp"); add("whatsappdesktop", "WhatsApp", "apps", "^whatsapp");
        add("figma", "Figma", "apps", "^figma"); add("postman", "Postman", "apps", "^postman"); add("nvidiacorporation", "NVIDIA App", "apps", "^nvidia"); add("gamingservices", "Gaming Services", "apps", "^(gamingservices|xboxpcapp)");
        add("photos", "Fotos de Windows", "apps", "^photos"); add("steam", "Steam", "apps", "^steam"); add("signal", "Signal", "apps", "^signal"); add("telegramdesktop", "Telegram", "apps", "^telegram"); return all;
    }

    internal readonly string folder, local, roaming, profile, windows, root, downloads; internal readonly string[] drives; internal Hashtable settings; internal string[] excluded;
    public Cleaner(string folder)
    {
        this.folder = folder; local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData); roaming = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData); profile = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        windows = Directory.GetParent(Environment.SystemDirectory).FullName.TrimEnd('\\') + "\\"; root = Path.GetPathRoot(Environment.SystemDirectory); downloads = Downloads();
        var ready = new List<string>(); foreach (DriveInfo one in DriveInfo.GetDrives()) if (one.IsReady && (one.DriveType == DriveType.Fixed || one.DriveType == DriveType.Removable)) ready.Add(one.Name); drives = ready.ToArray(); Load();
    }
    // Con los ajustes dañados u ocupados falla: seguir sin la lista de «Nunca tocar» limpiaría lo que pediste cuidar.
    internal void Load()
    {
        string text = Data.Shared(Path.Combine(folder, "ajustes.json")); settings = text.Trim().Length == 0 ? new Hashtable(StringComparer.CurrentCultureIgnoreCase) : (Hashtable)Data.Parse(text);
        var never = new List<string>(); foreach (object one in Data.Many(settings["Exclusiones"])) if (!string.IsNullOrEmpty(one as string)) never.Add((string)one); excluded = never.ToArray();
    }
    private string Downloads()
    {
        var value = Microsoft.Win32.Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders", "{374DE290-123F-4565-9164-39C4925E467B}", null) as string;
        return string.IsNullOrEmpty(value) ? Path.Combine(profile, "Downloads") : Environment.ExpandEnvironmentVariables(value);
    }
    public string Level(string category)
    {
        var levels = settings["Niveles"] as Hashtable; string level = levels == null ? null : levels[category] as string; if (level == "Automatico" && OnlyAsk(category)) return "Sugerido";
        return level == "Automatico" || level == "Sugerido" || level == "Nunca" ? level : Array.Find(Categories, one => one[0] == category)[2];
    }

    // ---- Qué hay para limpiar

    private readonly List<CacheEntry> table = new List<CacheEntry>();
    private CacheEntry Entry(string id) { return table.Find(one => string.Equals(one.Id, id, StringComparison.OrdinalIgnoreCase)); }
    private CacheEntry Add(string id, string name, string category, string process, string path, int age)
    {
        CacheEntry entry = Entry(id); if (entry == null) table.Add(entry = new CacheEntry { Id = id, Name = name, Category = category, Process = process, Age = age });
        if ((Directory.Exists(path) || File.Exists(path)) && !entry.Paths.Contains(path)) entry.Paths.Add(path); return entry;
    }
    internal static string[] Folders(string path) { try { return Directory.Exists(path) ? Directory.GetDirectories(path) : new string[0]; } catch (Exception) { return new string[0]; } }
    internal static string Leaf(string path) { return Path.GetFileName(path.TrimEnd('\\')); }
    internal static bool Like(string text, string pattern) { return Regex.IsMatch(text, pattern, RegexOptions.IgnoreCase); }
    internal static string Setting(string name, string usual) { string value = Environment.GetEnvironmentVariable(name); return string.IsNullOrEmpty(value) ? usual : value; }

    // «OpenAI.Codex_2p2nqsd0c76g0» → «codex»; «Claude-Data» → «claudedata».
    public static string AppKey(string name)
    {
        string clean = Regex.Replace(name, "_[a-z0-9]{13}$", "", RegexOptions.IgnoreCase); if (clean.Contains(".")) clean = clean.Substring(clean.LastIndexOf('.') + 1); return Regex.Replace(clean.ToLowerInvariant(), "[^a-z0-9]", "");
    }

    // ComfyUI y Stable Diffusion WebUI pueden estar en cualquier unidad: se buscan una vez por semana.
    internal List<string[]> Installs()
    {
        var saved = settings["InstalacionesIA"] as Hashtable; var found = new List<string[]>(); DateTime when;
        if (saved != null && DateTime.TryParse(saved["Fecha"] as string, out when) && (DateTime.Now - when).TotalDays < 7)
        {
            foreach (object one in Data.Many(saved["Lista"])) { var item = one as Hashtable; if (item != null && Directory.Exists(item["Ruta"] as string)) found.Add(new[] { item["Tipo"] as string, item["Ruta"] as string }); } return found;
        }
        var places = new List<string>(drives); places.Add(profile);
        foreach (string place in places) foreach (string hit in FileTools.FindAIInstalls(place, 4, searchSkip)) { string[] part = hit.Split(new[] { '|' }, 2); if (!found.Exists(one => string.Equals(one[1], part[1], StringComparison.OrdinalIgnoreCase))) found.Add(part); }
        Data.Change(Path.Combine(folder, "ajustes.json"), "InstalacionesIA", new Hashtable { { "Fecha", DateTime.Now.ToString("o") }, { "Lista", found.ConvertAll(one => (object)new Hashtable { { "Tipo", one[0] }, { "Ruta", one[1] } }).ToArray() } }); return found;
    }
    internal static string InstallName(string path)
    {
        string leaf = Leaf(path), parent = Leaf(Path.GetDirectoryName(path.TrimEnd('\\')) ?? ""); return "ComfyUI (" + (Like(leaf, "^(ComfyUI|stable-diffusion-webui.*|webui)$") && parent.Length > 0 ? parent : leaf) + ")";
    }

    public bool Low(DriveInfo disk) { return disk.AvailableFreeSpace < Math.Max((settings["UmbralGB"] == null ? 20 : Data.Long(settings["UmbralGB"])) * 1073741824L, (long)(0.1 * disk.TotalSize)); }
    // Las cachés y, al final, lo de Windows que pide permiso.
    public List<CacheEntry> All(bool? low) { List<CacheEntry> all = Catalog(low); all.AddRange(WindowsParts.Catalog()); return all; }
    // Lo que hay en un disco, más su carpeta Temp si la hay. Una entrada con carpetas en dos discos queda solo con las de este.
    public List<CacheEntry> Only(List<CacheEntry> all, string drive)
    {
        var some = new List<CacheEntry>(); bool system = drive.Equals(root, StringComparison.OrdinalIgnoreCase);
        foreach (CacheEntry one in all) { if (one.Admin != null) { if (system) some.Add(one); continue; } List<string> here = one.Paths.FindAll(path => path.StartsWith(drive, StringComparison.OrdinalIgnoreCase)); if (here.Count > 0) { CacheEntry copy = one.Copy(); copy.Paths = here; some.Add(copy); } }
        var temp = new CacheEntry { Id = "tmp:raiz", Name = "Carpeta Temp del disco", Category = "temporales", Idle = 7 }; foreach (string path in new[] { drive + "Temp", drive + "tmp" }) if (Directory.Exists(path)) temp.Paths.Add(path); Guarded(temp); if (temp.Paths.Count > 0) some.Add(temp); return some;
    }

    // low: con poco lugar, lo que se guarda por las dudas dura menos. Los sombreadores no: rehacerlos traba los juegos.
    public List<CacheEntry> Catalog(bool? low)
    {
        table.Clear(); if (!low.HasValue) try { low = Low(new DriveInfo(root)); } catch (Exception) { low = false; }

        // Apps de IA locales: temporales de ComfyUI y kernels que se vuelven a compilar.
        foreach (string[] one in Installs()) if (one[0] == "comfyui") Add("ia:comfyui:" + one[1].ToLowerInvariant(), InstallName(one[1]) + " · temporales", "apps-ia", "^python", Path.Combine(one[1], "temp"), 0);
        Add("ia:cuda", "CUDA · kernels compilados", "apps-ia", null, roaming + @"\NVIDIA\ComputeCache", 7); Add("ia:triton", "Triton · kernels", "apps-ia", "^python", profile + @"\.triton\cache", 14); Add("ia:torch", "PyTorch · kernels", "apps-ia", "^python", profile + @"\.cache\torch\kernels", 14);

        // Navegadores. ScriptCache no: ahí están las extensiones, y borrarlo las deja sin andar.
        foreach (string[] one in new[] { new[] { "Chrome", @"Google\Chrome\User Data", "^chrome$" }, new[] { "Edge", @"Microsoft\Edge\User Data", "^msedge$" }, new[] { "Brave", @"BraveSoftware\Brave-Browser\User Data", "^brave$" }, new[] { "Vivaldi", @"Vivaldi\User Data", "^vivaldi$" }, new[] { "Opera", @"..\Roaming\Opera Software\Opera Stable", "^opera$" } })
        {
            string place = Path.GetFullPath(Path.Combine(local, one[1])), id = "app:" + one[0].ToLowerInvariant(); string[] profiles = one[0] == "Opera" ? new[] { place } : Array.FindAll(Folders(place), path => Like(Leaf(path), @"^(Default|Profile \d+|Guest Profile)$"));
            foreach (string user in profiles) { foreach (string name in cacheNames) Add(id, one[0], "navegadores", one[2], Path.Combine(user, name), 0); foreach (string depot in Depots(Path.Combine(user, @"Service Worker\CacheStorage"))) Add(id, one[0], "navegadores", one[2], depot, 0); }
            foreach (string name in new[] { "GrShaderCache", "ShaderCache", "GraphiteDawnCache", "component_crx_cache", "extensions_crx_cache", "BrowserMetrics", @"Crashpad\reports" }) Add(id, one[0], "navegadores", one[2], Path.Combine(place, name), 0);
        }
        // El paquete con el que se instaló el navegador. El de la versión instalada de Brave y Vivaldi se ofrece aparte: sin él, la próxima actualización baja entera. El setup.exe de al lado no se toca.
        foreach (string[] one in new[] { new[] { "Chrome", @"Google\Chrome", "chrome.7z" }, new[] { "Brave", @"BraveSoftware\Brave-Browser", "chrome.7z" }, new[] { "Vivaldi", "Vivaldi", "vivaldi.7z" } })
        {
            string[] versions = Array.FindAll(Folders(local + "\\" + one[1] + @"\Application"), path => Regex.IsMatch(Leaf(path), @"^\d+(\.\d+){1,3}$")); Array.Sort(versions, (a, b) => new Version(Leaf(b)).CompareTo(new Version(Leaf(a))));
            for (int i = 0; i < versions.Length; i++)
            {
                string package = versions[i] + @"\Installer\" + one[2];
                if (i > 0 || one[0] == "Chrome") Add("apps:instaladores", "Navegadores · instalador ya usado", "navegadores", "^setup$", package, 3); else Add("paquete:" + one[0].ToLowerInvariant(), one[0] + " · paquete para actualizar", "paquetes", "^setup$", package, 3);
            }
        }
        foreach (string user in Folders(local + @"\Mozilla\Firefox\Profiles")) { Add("app:firefox", "Firefox", "navegadores", "^firefox$", Path.Combine(user, "cache2"), 0); Add("app:firefox", "Firefox", "navegadores", "^firefox$", Path.Combine(user, "startupCache"), 0); }

        Detected();
        Programs();

        // Temporales del usuario: lo que nadie toca hace 2 días se va entero; en lo que sigue en uso, solo los archivos de más de 7.
        string temp = Path.GetTempPath().TrimEnd('\\'); CacheEntry mine = Add("tmp:usuario", "Temporales del usuario", "temporales", null, temp, 7); mine.Skip = new[] { temp + @"\WinhanceWIM" }; mine.Idle = 2;
        // Claude guarda cada sesión en su carpeta: se mira una por una, porque la de arriba siempre está en uso.
        var sessions = new List<string> { temp + @"\claude" }; sessions.AddRange(Folders(temp + @"\claude")); mine.Groups = sessions.ToArray();

        if (low.Value) foreach (CacheEntry one in table) { if (one.Category == "sistema") continue; if (one.Age > 5) one.Age = Math.Max(3, one.Age / 3); if (one.Idle > 1) one.Idle = (one.Idle + 1) / 2; }
        foreach (CacheEntry one in table) Guarded(one);
        table.RemoveAll(one => one.Paths.Count == 0); return new List<CacheEntry>(table);
    }
    // Las tres barreras: ruta segura, que no sea tuya y fuera de «Nunca tocar», que también se respeta si cae adentro de una caché.
    private void Guarded(CacheEntry one)
    {
        one.Paths = FileTools.CleanPaths(one.Paths.ToArray(), one.Category == "apps-ia", drives, windows, profile, local, roaming, downloads, excluded); var skip = new List<string>(one.Skip);
        foreach (string path in excluded) if (!skip.Contains(path.TrimEnd('\\'))) skip.Add(path.TrimEnd('\\')); one.Skip = skip.ToArray();
    }

    // Apps Electron, CEF y WebView2: se detectan por cómo guardan sus datos, no por una lista fija.
    private void Detected()
    {
        var skip = new List<string>(cacheNames); skip.AddRange(profileSkip); var places = new List<string[]> { new[] { roaming, "4", null }, new[] { local, "4", null } };
        foreach (string package in Folders(local + @"\Packages")) { places.Add(new[] { package + @"\LocalCache", "5", Leaf(package) }); places.Add(new[] { package + @"\LocalState", "3", Leaf(package) }); }
        foreach (string[] place in places)
        {
            if (!Directory.Exists(place[0])) continue;
            foreach (string found in FileTools.FindChromiumProfiles(place[0], int.Parse(place[1]), skip.ToArray()))
            {
                string[] part = found.Length > place[0].TrimEnd('\\').Length ? found.Substring(place[0].TrimEnd('\\').Length + 1).Split('\\') : new[] { "" }; string owner = place[2] ?? part[0];
                // Microsoft\Teams y similares: la app es la segunda carpeta.
                if (place[2] == null && part.Length > 1 && Like(owner, "^(Microsoft|Programs)$")) owner = part[1];
                string key = AppKey(owner), name, category, process; if (key.Length == 0) continue; string[] app; bool sure = known.TryGetValue(key, out app);
                if (sure) { name = app[0]; category = app[1]; process = app[2]; }
                else { name = Regex.Replace(owner, "_[a-z0-9]{13}$", "", RegexOptions.IgnoreCase); if (name.Contains(".")) name = name.Substring(name.LastIndexOf('.') + 1); category = "apps"; process = "^" + Regex.Escape(key.Substring(0, Math.Min(6, key.Length))); }
                string id = "app:" + AppKey(name); foreach (string cache in cacheNames) Add(id, name, category, process, Path.Combine(found, cache), 0);
                // El proceso se adivinó por las primeras letras: para cerrarlo, su ruta tiene que tener el nombre entero.
                if (!sure) Entry(id).Key = key;
                foreach (string log in new[] { "logs", @"Crashpad\reports" }) Add("apps:registros", "Registros viejos de programas", "apps", null, Path.Combine(found, log), 14);
            }
        }
    }

    private void Programs()
    {
        // Registros de más de dos semanas: los programas los escriben y no los vuelven a leer.
        var logs = new List<string> { local + @"\Claude\logs", local + @"\Google\DriveFS\Logs" }; string steam = Microsoft.Win32.Registry.GetValue(@"HKEY_CURRENT_USER\Software\Valve\Steam", "SteamPath", null) as string;
        if (!string.IsNullOrEmpty(steam)) { steam = Path.GetFullPath(steam); logs.Add(steam + @"\logs"); logs.Add(steam + @"\dumps"); Add("app:steam", "Steam", "apps", "^steam", steam + @"\appcache\httpcache", 0); }
        // Versiones nuevas que un programa bajó y nunca instaló.
        foreach (string one in Folders(local)) if (one.EndsWith("-updater", StringComparison.OrdinalIgnoreCase)) Add("apps:actualizaciones", "Actualizaciones sin instalar", "apps", null, one + @"\pending", 14);
        foreach (string path in logs) Add("apps:registros", "Registros viejos de programas", "apps", null, path, 14);
        // Instaladores que NVIDIA App ya usó.
        string ota = Environment.GetEnvironmentVariable("ProgramData") + @"\NVIDIA Corporation\NVIDIA App\UpdateFramework\ota-artifacts"; CacheEntry entry = Add("apps:nvidia-descargas", "NVIDIA App · descargas viejas", "apps", null, ota, 0); entry.Idle = 3;
        var groups = new List<string>(); foreach (string channel in Folders(ota)) { groups.Add(channel); groups.Add(channel + @"\post-processing"); } entry.Groups = groups.ToArray();

        // Sombreadores y Windows: solo lo que no se usó en una semana.
        string low = Path.Combine(Path.GetDirectoryName(local), "LocalLow"); Add("sys:d3d", "Windows · DirectX", "sistema", null, local + @"\D3DSCache", 7);
        foreach (string path in new[] { local + @"\NVIDIA\DXCache", local + @"\NVIDIA\GLCache", low + @"\NVIDIA\PerDriverVersion\DXCache", low + @"\NVIDIA\DXCache" }) Add("sys:nvidia", "NVIDIA · sombreadores", "sistema", null, path, 7);
        foreach (string name in new[] { "DxCache", "DxcCache", "VkCache", "GLCache" }) Add("sys:amd", "AMD · sombreadores", "sistema", null, local + @"\AMD\" + name, 7);
        Add("sys:intel", "Intel · sombreadores", "sistema", null, low + @"\Intel\ShaderCache", 7); Add("sys:eden", "Eden · sombreadores", "sistema", "^(eden|eden-emu)(?:$|[- ])", roaming + @"\eden\cache\shader", 0);
        foreach (string path in new[] { @"\Microsoft\Windows\WER\ReportArchive", @"\Microsoft\Windows\WER\ReportQueue", @"\CrashDumps" }) Add("sys:wer", "Informes de errores", "sistema", null, local + path, 7);

        // Herramientas de desarrollo: lo que no se tocó en dos semanas, para no romper una instalación en curso.
        Add("dev:pip", "pip", "desarrollo", null, Setting("PIP_CACHE_DIR", local + @"\pip\cache"), 14); Add("dev:uv", "uv", "desarrollo", null, Setting("UV_CACHE_DIR", local + @"\uv\cache"), 14); Add("dev:npm", "npm", "desarrollo", null, local + @"\npm-cache\_cacache", 14);
        Add("dev:yarn", "Yarn", "desarrollo", null, local + @"\Yarn\Cache", 14); Add("dev:pnpm", "pnpm", "desarrollo", null, local + @"\pnpm-cache", 14); Add("dev:nuget", "NuGet (descargas)", "desarrollo", null, local + @"\NuGet\v3-cache", 14);
        Add("dev:gradle", "Gradle (descargas)", "desarrollo", null, profile + @"\.gradle\caches\modules-2\files-2.1", 30); Add("dev:cargo", "Rust (descargas)", "desarrollo", null, Setting("CARGO_HOME", profile + @"\.cargo") + @"\registry\cache", 30);
        Add("dev:composer", "Composer (descargas)", "desarrollo", null, local + @"\Composer\files", 14); Add("dev:electron", "Electron (descargas)", "desarrollo", null, local + @"\electron\Cache", 14);
        // La carpeta de Go se puede elegir: solo cuenta si adentro tiene la forma de una caché de Go.
        string go = Setting("GOCACHE", local + @"\go-build"); if (Directory.Exists(go + @"\00") && Directory.Exists(go + @"\ff")) Add("todo:go", "Go · compilaciones", "compilado", "^(go|compile|link|gopls)$", go, 0);
        Add("todo:sccache", "Rust y C++ · compilaciones (sccache)", "compilado", "^sccache$", local + @"\Mozilla\sccache\cache", 0); Add("todo:ccache", "C++ · compilaciones (ccache)", "compilado", "^(ccache|cl|clang|gcc)$", local + @"\ccache", 0); Add("todo:vcpkg", "vcpkg · paquetes compilados", "compilado", "^vcpkg$", local + @"\vcpkg\archives", 0);

        // Lo que los instaladores de NVIDIA y AMD descomprimen en la raíz del disco y dejan ahí.
        Add("apps:controladores", "Instaladores de la placa de video", "apps", null, root + @"NVIDIA\DisplayDriver", 0).Idle = 7; foreach (string path in Folders(root + "AMD")) if (Like(Leaf(path), "radeon|adrenalin|amd-software|chipset|whql")) Add("apps:controladores", "", "apps", null, path, 0);
        // Creación: vistas previas y paquetes que cada programa vuelve a armar o a bajar.
        foreach (string name in new[] { "Media Cache Files", "Media Cache" }) Add("app:adobe", "Adobe · vistas previas", "apps", "^(adobe premiere|afterfx|adobe media encoder|adobe audition)", roaming + @"\Adobe\Common\" + name, 30);
        Add("dev:unity", "Unity · paquetes", "desarrollo", "^unity", local + @"\Unity\cache\packages", 30); Add("dev:unreal", "Unreal Engine · datos compilados", "desarrollo", "^(ue4|unreal)editor", local + @"\UnrealEngine\Common\DerivedDataCache", 30);
    }

    // ---- Medir y limpiar

    public static List<string> Running() { var names = new List<string>(); foreach (Process one in Process.GetProcesses()) using (one) { string name = one.ProcessName.ToLowerInvariant(); if (!names.Contains(name)) names.Add(name); } return names; }
    // Lo que guardan los sitios para andar sin conexión. Si alguna extensión guarda algo ahí, lo suyo no se toca: pueden ser datos que no vuelven solos. Lo que no se puede leer, tampoco.
    public static List<string> Depots(string place)
    {
        var whole = new List<string> { place }; if (!Directory.Exists(place)) return whole; var free = new List<string>(); bool kept = false;
        try
        {
            foreach (string one in Directory.GetDirectories(place))
            {
                bool keep = false; string index = Path.Combine(one, "index.txt");
                try { if (File.Exists(index)) using (var stream = new FileStream(index, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete)) using (var reader = new StreamReader(stream, System.Text.Encoding.GetEncoding(28591))) keep = reader.ReadToEnd().Contains("-extension://"); } catch (Exception) { keep = true; }
                if (keep) kept = true; else free.Add(one);
            }
        }
        catch (Exception) { return new List<string>(); }
        return kept ? free : whole;
    }
    public static bool IsOpen(string pattern, List<string> running) { return !string.IsNullOrEmpty(pattern) && running.Exists(name => Like(name, pattern)); }
    public static bool Closable(CacheEntry entry) { return !string.IsNullOrEmpty(entry.Process) && Array.IndexOf(neverClose, entry.Process) < 0; }

    public List<CacheRow> Measure(List<CacheEntry> entries, Action<string> says)
    {
        var rows = new List<CacheRow>(); List<string> running = Running();
        foreach (CacheEntry one in entries)
        {
            if (says != null) says("Midiendo " + one.Name + "…"); var row = new CacheRow { Entry = one, Open = IsOpen(one.Process, running), Unmeasured = one.Admin == "componentes" };
            // Si una parte no se puede medir, queda con lo que se llegó a sumar y las demás siguen.
            if (one.Admin != null) { try { if (one.Admin == "controladores") foreach (WindowsParts.Driver old in WindowsParts.Old(WindowsParts.Windows, null)) { row.Bytes += old.Bytes; row.Files++; } else if (!row.Unmeasured) foreach (FileInfo file in WindowsParts.Files(WindowsParts.Windows, one.Admin)) { row.Bytes += file.Length; row.Files++; } } catch (Exception) { } rows.Add(row); continue; }
            try { foreach (string path in one.Paths) { FileTools.SizeInfo size = one.Idle > 0 ? FileTools.MeasureUnits(path, one.Idle, one.Age, one.Groups, one.Skip) : FileTools.Measure(path, one.Age); row.Bytes += size.Bytes; row.Files += size.Files; } } catch (Exception) { }
            rows.Add(row);
        }
        return rows;
    }

    public List<CacheResult> Clean(List<CacheEntry> entries, string origin, Action<string> says) { return Clean(entries, origin, says, false, null); }
    // go: se pregunta antes de cada una; si dice que no, las que faltan quedan para después.
    // close: lo abierto se cierra, se limpia y se vuelve a abrir. Sin eso (siempre en la limpieza automática), se omite.
    public List<CacheResult> Clean(List<CacheEntry> entries, string origin, Action<string> says, bool close, Func<bool> go)
    {
        var results = new List<CacheResult>(); var admin = new List<string>(); var asked = new List<CacheResult>(); bool stopped = false; Load();
        using (var turn = Lock())
        {
            bool mine; try { mine = turn.WaitOne(0); } catch (AbandonedMutexException) { mine = true; } if (!mine) throw new InvalidOperationException("Ya hay una limpieza en curso.");
            try
            {
                foreach (CacheEntry one in entries)
                {
                    if (says != null) says("Limpiando " + one.Name + "…"); var result = new CacheResult { Name = one.Name }; results.Add(result); AppDoor door = null;
                    if (go != null && !stopped) stopped = !go(); if (stopped) { result.Skipped = true; result.Reason = "después"; continue; }
                    // Lo de Windows va al final, con un solo pedido de permiso.
                    if (one.Admin != null) { admin.Add(one.Admin); asked.Add(result); continue; }
                    // Se mira de nuevo antes de cada una: puede haberse abierto desde el análisis.
                    try
                    {
                        if (IsOpen(one.Process, Running()))
                        {
                            if (close) door = AppDoor.Close(one, says); if (door == null || !door.Closed) { result.Skipped = true; result.Reason = door == null ? "abierta" : door.Why; continue; } result.Closed = door.Back.Count > 0; if (says != null) says("Limpiando " + one.Name + "…");
                        }
                    Guarded(one); FileTools.Go = go;
                    foreach (string path in one.Paths)
                    {
                        if (go != null && !go()) break;
                        FileTools.DeleteResult done = one.Idle > 0 ? FileTools.DeleteUnits(path, one.Idle, one.Age, one.Groups, one.Skip) : FileTools.DeleteFiles(path, one.Age, one.Skip);
                        result.Bytes += done.Bytes; result.Files += done.Files; result.Failed += done.Failed; if (result.Error == null) result.Error = done.FirstError;
                    }
                    if (result.Files > 0) Records.Log(folder, "Caché (" + origin + ")", one.Name, result.Bytes, Count(result.Files) + (result.Closed ? ", cerrada y vuelta a abrir" : ""));
                    }
                    // Pase lo que pase con la limpieza, lo que cerré se vuelve a abrir.
                    finally { FileTools.Go = null; if (go != null && !go()) result.Cut = true; if (door != null) result.Stuck = !door.Open(says); }
                }
                if (admin.Count > 0)
                {
                    Dictionary<string, WindowsParts.Done> answers = WindowsParts.Ask(folder, admin, says);
                    for (int i = 0; i < admin.Count; i++)
                    {
                        CacheResult result = asked[i]; if (answers == null) { result.Skipped = true; result.Reason = "no diste permiso"; continue; } WindowsParts.Done said = answers[admin[i]]; result.Bytes = said.Bytes; result.Files = said.Files; result.Failed = said.Failed;
                        if (said.Why.Length > 0) { result.Skipped = true; result.Reason = said.Why; } if (result.Bytes > 0) Records.Log(folder, "Windows (" + origin + ")", result.Name, result.Bytes, Count(result.Files));
                    }
                }
            }
            finally { turn.ReleaseMutex(); }
        }
        long total = 0; foreach (CacheResult one in results) total += one.Bytes; if (total > 0) Records.Freed(folder, total, "Cachés (" + origin + ")"); return results;
    }
    public static string Count(int files) { return files == 1 ? "1 archivo" : files + " archivos"; }
    // El mismo turno que la versión completa, abierto también a la que corre con permisos.
    private static Mutex Lock()
    {
        var rules = new System.Security.AccessControl.MutexSecurity(); bool made; using (var me = System.Security.Principal.WindowsIdentity.GetCurrent()) rules.AddAccessRule(new System.Security.AccessControl.MutexAccessRule(me.User, System.Security.AccessControl.MutexRights.FullControl, System.Security.AccessControl.AccessControlType.Allow));
        return new Mutex(false, "Local\\LimpiadorIA.Limpieza", out made, rules);
    }
}
