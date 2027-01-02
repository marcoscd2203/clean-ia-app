using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Text.RegularExpressions;
using Microsoft.Win32;

// Los programas abiertos, sin PowerShell: a cuáles se puede frenar, cuáles cargan la PC día tras día y qué los levanta. Las mismas reglas que Optimizar.ps1.

// ---------------------------------------------------------------- Qué programas se frenan y cuáles no
public static class Programs
{
    // Pantalla completa, pero no son juegos.
    public const string NotGames = @"^(chrome|msedge|firefox|opera|opera_gx|brave|vivaldi|iexplore|vlc|mpc-hc.*|mpc-be.*|potplayer.*|kodi|plex.*|stremio.*|netflix|spotify|powerpnt|winword|excel|outlook|ms-teams|teams|zoom|slack|mstsc|anydesk|teamviewer|parsecd|rustdesk|explorer|applicationframehost|searchhost|lockapp|obs64|code|devenv|photoshop|illustrator|premiere.*|afterfx|resolve|blender|wallpaper(32|64)|steam|steamwebhelper|epicgameslauncher|battle\.net|cleaniaapp|nitrosweep|powershell|pwsh|windowsterminal|vmware.*|virtualbox.*|vmconnect|lightshot|sharex|greenshot|snagit.*|picpick|flameshot|screenpresso|gyazo.*|snippingtool|screenclippinghost|screensketch)$";
    // Con un juego abierto se siguen necesitando: tiendas, voz, grabación, sonido, música, placa de video, periféricos, antitrampas y antivirus.
    public const string GameFriends = @"^(.*launcher.*|playnite.*|heroic.*|itch|rockstar.*|socialclub.*|amazon games.*|steam.*|gameoverlayui.*|epic.*|eos.*|battle\.net.*|agent|riot.*|valorant.*|ea(desktop|background.*|launcher|app)?|origin.*|ubisoft.*|upc|uplay.*|gog.*|galaxy.*|xbox.*|gaming.*|gamebar.*|gameinput.*|discord.*|teamspeak.*|ts3client.*|mumble|obs.*|streamlabs.*|medal.*|spotify|nv.*|nvidia.*|amd.*|radeon.*|atie.*|igfx.*|intel.*|rtss.*|msiafterburner|lghub.*|lcore|razer.*|rz.*|steelseries.*|corsair.*|icue.*|hyperx.*|ngenuity.*|logi.*|joytokey|ds4windows|rewasd.*|rtk.*|realtek.*|nahimic.*|voicemeeter.*|audio.*|easyanticheat.*|beservice.*|battleye.*|vgc|vgtray|vgk|faceit.*|esea.*|msmpeng|parsec.*|sunshine|virtualdesktop.*|vr.*|oculus.*|ovr.*|cleaniaapp)$";
    // Las ventanas de las tiendas son navegadores enteros: durante la partida nadie las mira.
    public const string GameShells = @"^(steamwebhelper|epicwebhelper|battle\.net helper|galaxyclient helper|uplaywebcore|upcwebcore|eacefsubprocess|qtwebengineprocess|socialclubhelper|riotclientuxrender)$";
    // Ayudantes de Windows que se pueden frenar sin que se note. El escritorio, el sonido, el teclado y todo lo demás de Windows no se toca.
    public const string Helpers = @"^(searchhost|searchapp|searchui|startmenuexperiencehost|widgets|widgetservice|widgetboard|phoneexperiencehost|yourphone.*|crossdevice(service|resume)|backgroundtaskhost|onedrive.*|onedrivesetup|compattelrunner|mobsync|useroobebroker|copilot.*|aihost|msteams.*)$";
    // Trabajan a propósito sin que los mires: frenarlos sería romper lo que les pediste. También los que avisan cosas en el momento.
    public const string Workers = @"^(fdm|.*download.*|.*forge.*|.*diffusion.*|.*render.*|.*encod.*|tabtip.*|osk|defender.*|python.*|node|deno|bun|ruby|perl|php|java|javaw|ffmpeg.*|comfyui.*|ollama.*|lm studio|lmstudio|koboldcpp.*|llama.*|stable.*|blender.*|handbrake.*|resolve|fusion.*|adobe.*|premiere.*|afterfx|photoshop|lightroom.*|media encoder|audacity|reaper|fl64|ableton.*|davinci.*|unity.*|unrealeditor.*|godot.*|devenv|msbuild|vbcscompiler|cl|link|cargo|rustc|gcc|g\+\+|clang.*|gradle.*|dotnet|docker.*|com\.docker.*|wsl.*|vmware.*|vmmem.*|vmwp|virtualbox.*|vbox.*|qemu.*|7z.*|winrar|rar|robocopy|rsync|qbittorrent|utorrent|bittorrent|transmission.*|deluge.*|jdownloader.*|idman|aria2c|megasync|googledrivefs|dropbox.*|onedrive.*|nextcloud|syncthing.*|.*backup.*|veeam.*|macrium.*|reflect.*|acronis.*|setup.*|.*installer.*|msiexec|winget|claude.*|code|cursor|windsurf|git.*|bash|sh|cmd|powershell|pwsh|conhost|openconsole|windowsterminal|.*vpn.*|wireguard|tailscale.*|warp.*|whatsapp.*|telegram.*|signal|slack|ms-teams|teams|zoom.*|skype.*|anydesk|teamviewer.*|rustdesk|vlc|foobar2000|itunes|applemusic.*|deezer|tidal.*|aimp|musicbee|wallpaper.*|rainmeter|autohotkey.*|powertoys.*|sharex|keepass.*|bitwarden|1password.*|nvda|jaws|.*antivirus.*|avast.*|avg.*|avp.*|bdagent|mbam.*|ekrn|egui)$";
    // La impresora, el escáner y la nube trabajan cuando les toca, no cuando los mirás.
    public const string Printers = @"^(.*print.*|.*spool.*|splwow64|hp(scan|ews|network|wuschd|smart|dj|lj|officejet|laserjet).*|hpqt.*|.*epson.*|e_[a-z0-9]+|escndl|eeventmanager|.*canon.*|cnm.*|cnq.*|ijplm.*|brother.*|br(ctrlcntr|statmon|stmon|mfimon|yns|ccm).*|.*lexmark.*|lxk.*|.*kyocera.*|.*ricoh.*|.*pantum.*|.*xerox.*|.*scan(ner|snap).*)$";
    public const string Clouds = @"^(icloud.*|appledav.*|applephoto.*|boxdrive|box|boxsync|pcloud|mega.*|google ?drive.*|tresorit|seafile.*|resilio.*|btsync|owncloud|cryptomator|koofr.*|protondrive.*|proton ?drive.*|filen.*|amazonphotos|amazondrive|yandexdisk.*|s3drive|rclone|raidrive|insync)$";
    // Avisan cosas en el momento, o manejan un aparato o un atajo: de entrada se los deja despiertos.
    public const string Tellers = @"mail|outlook|olk|thunderbird|calend|alarm|clock|remind|todo|notif|chat|messenger|sync|cloud|phone";
    public const string Holders = @"shot|captur|snip|clip|ditto|hotkey|keyboard|mouse|macro|flow|everything|monitor|display|fan|light";
    // Programas para generar imágenes o texto en la propia PC. Que ocupen la placa mientras trabajan es lo normal: no se avisa.
    public const string ModelPrograms = @"^(python|pythonw|ollama|llama-server|koboldcpp|lm studio)";
    public const string ModelStop = @"^(explorer|cmd|powershell|pwsh|conhost|windowsterminal|openconsole|svchost|services|wininit|winlogon|sihost|system|steam|cleaniaapp|bash|sh|claude|code|cursor|devenv|node)$";
    public const string SleepKeep = GameFriends + "|" + Workers + "|" + Printers + "|" + Clouds;
    // Los que trabajan fuerte sin ventana (un emulador, un compilador, una conversión) no se frenan: ceden el turno a lo que estás usando. Estos, ni eso.
    public const string YieldNever = GameFriends + "|" + Printers + "|^(python|ollama|llama|koboldcpp|lm ?studio|comfyui|stable|.*diffusion|.*forge)";
    public static readonly string Windows = Directory.GetParent(Environment.SystemDirectory).FullName.TrimEnd('\\') + "\\";

    internal static bool Like(string text, string pattern) { return Regex.IsMatch(text ?? "", pattern, RegexOptions.IgnoreCase); }
    internal static bool Same(string a, string b) { return string.Equals(a, b, StringComparison.OrdinalIgnoreCase); }
    internal static bool Ours(string name) { return Same(name, "CleanIAApp") || Same(name, "powershell"); }
    internal static bool OfWindows(string path) { return path.StartsWith(Windows, StringComparison.OrdinalIgnoreCase); }
    public static bool CanQuiet(string name, string path, string game)
    {
        path = path ?? ""; return Like(path, @"^[A-Za-z]:\\") && !Like(name, GameFriends) && (Like(name, Helpers) || !OfWindows(path)) && !path.StartsWith(game, StringComparison.OrdinalIgnoreCase) && !Like(path, @"\\(Windows Defender|WindowsApps\\Microsoft\.(Gaming|Xbox))");
    }
    // Los que salen seguido como culpables y solo tienen un nombre técnico: cómo se llaman y qué se puede hacer.
    private static readonly string[][] known =
    {
        new[] { "^(msmpeng|mpdefendercoreservice|nissrv|mpcmdrun)$", "Antivirus de Windows", "Está revisando archivos: termina solo y conviene dejarlo." },
        new[] { "^(qemu-system-.*-headless|emulator.*)$", "Emulador de Android", "Sigue trabajando aunque no veas su ventana: si no lo estás usando, cerralo." },
        new[] { "^qemu-system-", "Emulador (QEMU)", "Sigue trabajando aunque no veas su ventana: si no lo estás usando, cerralo." },
        new[] { "^(tiworker|trustedinstaller|wuauclt|musnotif.*|mousocoreworker)$", "Actualización de Windows", "Está instalando o preparando actualizaciones: termina sola." },
        new[] { "^compattelrunner$", "Telemetría de Windows", "Junta datos de uso para Microsoft: se puede reducir desde Optimizar." },
        new[] { "^search(indexer|protocolhost|filterhost)$", "Buscador de Windows", "Está anotando tus archivos para encontrarlos rápido: termina solo." },
        new[] { "^(vmmem.*|vmwp)$", "Máquina virtual (WSL o Docker)", "Si no la estás usando, cerrá Docker o WSL." },
        new[] { "^(link|cl|mspdbsrv)$", "Compilador de C++", "Es normal mientras se arma un programa." },
        new[] { "^(go|compile)$", "Compilador de Go", "Es normal mientras se arma un programa." },
        new[] { "^(java|javac|javaw)$", "Java", "" }, new[] { "^wmiprvse$", "Consultas de Windows", "" }, new[] { "^memory compression$", "Memoria comprimida de Windows", "" }, new[] { "^svchost$", "Servicio de Windows", "" }
    };
    private static string[] Known(string name) { return Array.Find(known, one => Like(name, one[0])); }
    // El título, salvo que sea el nombre técnico repetido y se conozca uno mejor.
    public static string Clear(string title, string name) { if (!string.IsNullOrEmpty(title) && !Same(title, name)) return title; string[] one = string.IsNullOrEmpty(name) ? null : Known(name); return one == null ? (string.IsNullOrEmpty(title) ? name : title) : one[1]; }
    public static string Tip(string name) { string[] one = string.IsNullOrEmpty(name) ? null : Known(name); return one == null ? "" : one[2]; }
    public static string Title(string path, string name) { string title = ""; if (!string.IsNullOrEmpty(path)) try { title = (FileVersionInfo.GetVersionInfo(path).FileDescription ?? "").Trim(); } catch (Exception) { } return title.Length > 0 ? title : Clear("", name); }
    public static string Company(string path) { try { return (FileVersionInfo.GetVersionInfo(path).CompanyName ?? "").Trim(); } catch (Exception) { return ""; } }

    // ---- El programa de IA. Suele ser varios: el que trabaja con la placa y los que lo abrieron, como su ventana. A ninguno se lo duerme ni se lo limita.
    public sealed class Running { public int Id, Parent; public string Name = ""; public long Bytes; }
    public static List<Running> Tree()
    {
        // La misma lectura que el Administrador de tareas: 2 milisegundos contra casi un segundo de la consulta, que queda por si falla.
        var made = new List<Running>(); bool known = false; try { foreach (ProgramUse one in ProgramUse.All().Values) { known |= one.Parent != 0; made.Add(new Running { Id = one.Id, Parent = one.Parent, Name = one.Name, Bytes = one.Memory }); } } catch (Exception) { } if (known) return made;
        try { return WinQuery.Ask(@"root\cimv2", "SELECT ProcessId, ParentProcessId, Name, PrivatePageCount FROM Win32_Process", "ProcessId", "ParentProcessId", "Name", "PrivatePageCount").ConvertAll(one => new Running { Id = (int)WinQuery.Long(one["ProcessId"]), Parent = (int)WinQuery.Long(one["ParentProcessId"]), Name = Path.GetFileNameWithoutExtension(one["Name"] as string ?? ""), Bytes = WinQuery.Long(one["PrivatePageCount"]) }); }
        catch (Exception) { return new List<Running>(); }
    }
    private static Dictionary<int, Running> ById(List<Running> all) { var by = new Dictionary<int, Running>(); foreach (Running one in all) by[one.Id] = one; return by; }
    public static string[] ModelFamily(List<Running> all = null)
    {
        all = all ?? Tree(); Dictionary<int, Running> by = ById(all); var family = new HashSet<string>(StringComparer.OrdinalIgnoreCase); var ids = new HashSet<int>();
        foreach (Running worker in all) { if (!Like(worker.Name, ModelPrograms) || worker.Bytes < 1L << 30) continue; Running one = worker; for (int turn = 0; one != null && turn < 6 && !Like(one.Name, ModelStop); turn++) { family.Add(one.Name); ids.Add(one.Id); by.TryGetValue(one.Parent, out one); } }
        // Los otros procesos que abrió la misma ventana son parte del mismo programa.
        foreach (Running one in all) if (ids.Contains(one.Parent) && !Same(one.Name, "conhost")) family.Add(one.Name); var names = new string[family.Count]; family.CopyTo(names); return names;
    }
    public sealed class Model { public string Name = ""; public long Bytes; }
    // El que está abierto y usando la placa, con el nombre de su ventana y no el del motor. Nada si no hay ninguno.
    public static Model ModelApp(List<Running> all, Dictionary<int, long> use)
    {
        Dictionary<int, Running> by = ById(all); var found = new Dictionary<int, Model>(); Model most = null;
        foreach (Running worker in all)
        {
            long bytes; if (!Like(worker.Name, ModelPrograms) || !use.TryGetValue(worker.Id, out bytes) || bytes < 100L << 20) continue; Running top = worker, parent; for (int turn = 0; turn < 6 && by.TryGetValue(top.Parent, out parent) && !Like(parent.Name, ModelStop); turn++) top = parent;
            Model model; if (!found.TryGetValue(top.Id, out model)) { string path = GameBooster.FileOf(top.Id); found[top.Id] = model = new Model { Name = string.IsNullOrEmpty(path) ? top.Name : HogName(top.Name, path) }; } model.Bytes += bytes;
        }
        foreach (Model one in found.Values) if (most == null || one.Bytes > most.Bytes) most = one; return most;
    }
    public static string ModelWarning(Model one) { return one.Name + " está abierto y usa " + Data.Size(one.Bytes) + " de la memoria de la placa de video. No lo cierro, pero así los juegos no van a andar de manera óptima."; }
    // «python» solo no dice nada: se suma la carpeta del programa que lo trae.
    public static string HogName(string name, string path)
    {
        if (!Like(name, @"^(python|pythonw|node|java|javaw)[\d.]*$")) return Title(path, name);
        for (string folder = Path.GetDirectoryName(path); !string.IsNullOrEmpty(folder) && folder.Length > 3; folder = Path.GetDirectoryName(folder)) { string leaf = Path.GetFileName(folder); if (!Like(leaf, @"^(\.?v?env|scripts|bin|python.*|embed.*|runtime|motor|engine|programs|local|appdata|program files.*)$")) return name + " (" + leaf + ")"; } return name;
    }
}

// ---------------------------------------------------------------- La IA local, en sus partes: qué ajustes aceptás y a quién conviene dormir
public static class LocalAI
{
    internal const int Least = 8;
    private static string File_(string folder) { return Path.Combine(folder, "ia", "modelo.json"); }
    public static bool Installed(string folder) { return File.Exists(File_(folder)); }
    private static Hashtable Part(Hashtable all, string name) { var one = all[name] as Hashtable; if (one == null || !(one["Pesos"] is Hashtable)) { one = new Hashtable(StringComparer.CurrentCultureIgnoreCase); one["Pesos"] = new Hashtable(StringComparer.CurrentCultureIgnoreCase); one["Ejemplos"] = 0L; } return one; }
    // Crea el modelo vacío, o con lo que una versión vieja ya había aprendido.
    public static void Install(string folder)
    {
        if (Installed(folder)) return; string file = Path.Combine(folder, "aprendizaje.json"); var old = Data.Read(file)["Modelo"] as Hashtable; var made = new Hashtable { { "Pesos", old != null && old["Pesos"] is Hashtable ? old["Pesos"] : new Hashtable() }, { "Ejemplos", old == null ? 0L : Data.Long(old["Ejemplos"]) }, { "Instalada", DateTime.Now.ToString("o") } };
        Data.Update(File_(folder), was => made); if (Data.Read(file).ContainsKey("Modelo")) Data.Update(file, was => { ((Hashtable)was).Remove("Modelo"); return was; }); Records.Log(folder, "IA", "Instalada", 0, "Modelo local creado");
    }
    // Nada si la IA no está instalada.
    public static Hashtable Read(string folder, string name) { return Installed(folder) ? Part(Data.Read(File_(folder)), name) : null; }
    public static void Learn(string folder, string name, Action<Hashtable> with)
    {
        if (!Installed(folder)) return; Data.Update(File_(folder), old => { Hashtable all = old as Hashtable ?? new Hashtable(StringComparer.CurrentCultureIgnoreCase); if (!(all["Pesos"] is Hashtable)) { all["Pesos"] = new Hashtable(StringComparer.CurrentCultureIgnoreCase); all["Ejemplos"] = 0L; } Hashtable part = Part(all, name); with(part); all[name] = part; return all; });
    }
    internal static double Number(object value) { return value == null ? 0 : Convert.ToDouble(value, CultureInfo.InvariantCulture); }
}

// ---------------------------------------------------------------- Dormir lo que no se usa: a quién conviene. Nunca elige sobre lo de SleepKeep ni lo de Windows: eso es fijo.
public sealed class SleepChoice { public bool Sleep; public int Score; public string Why = ""; }
public sealed class ProgramRow { public string Name = "", Title = "", State = "", Kind = "", Icon = ""; public SleepChoice Choice; public double Cpu, Disk, Gpu; public long Bytes; public int Count; }
public static class SleepAI
{
    // Punto de partida, por lo que el programa es. Desde ahí la IA corrige con lo que pasa de verdad en esta PC.
    private static SleepChoice Start(string name)
    {
        if (Programs.Like(name, "updat|crash|telemetry|report")) return new SleepChoice { Score = 95, Why = "Busca versiones o informa fallas" }; if (Programs.Like(name, Programs.Helpers)) return new SleepChoice { Score = 90, Why = "Ayudante de Windows" };
        if (Programs.Like(name, "^(chrome|msedge.*|brave|firefox|opera.*|vivaldi)$")) return new SleepChoice { Score = 85, Why = "Navegador sin ventana a la vista" }; if (Programs.Like(name, Programs.Tellers)) return new SleepChoice { Score = 35, Why = "Avisa cosas en el momento" };
        if (Programs.Like(name, Programs.Holders)) return new SleepChoice { Score = 45, Why = "Responde a un atajo o maneja un aparato" }; return new SleepChoice { Score = 70, Why = "Sin ventana a la vista" };
    }
    private static string[] Features(string name, string path)
    {
        string place = Programs.Like(path, @"\\WindowsApps\\") ? "tienda" : Programs.Like(path, @"\\AppData\\") ? "usuario" : Programs.Like(path, @"\\Program Files") ? "programas" : "otra";
        return new[] { "do", "do:" + name.ToLowerInvariant(), "do-empresa:" + Programs.Company(path).ToLowerInvariant(), "do-lugar:" + place };
    }
    public static int Band(DateTime now) { return now.Hour / 6; }
    private static bool Listed(Hashtable settings, string key, string name) { return Array.Exists(Data.Many(settings[key]), one => Programs.Same(one as string, name)); }

    // band es la franja del día: hay programas que se usan seguido a la mañana y nunca a la noche.
    public static SleepChoice Decide(string name, string path, Hashtable model, Hashtable settings, int band)
    {
        if (Listed(settings, "DormirNo", name)) return new SleepChoice { Why = "Lo elegiste vos" }; if (Listed(settings, "DormirSi", name)) return new SleepChoice { Sleep = true, Score = 100, Why = "Lo elegiste vos" };
        SleepChoice made = Start(name); double chance = made.Score / 100.0;
        if (model != null)
        {
            // De uno nuevo opina también por otros parecidos. Después manda lo que pasó con ese programa, primero en general y más fino en esta franja.
            if (LocalAI.Number(model["Ejemplos"]) >= LocalAI.Least) chance = 0.75 * chance + 0.25 * Suggester.Chance(model, Features(name, path)); string key = name.ToLowerInvariant(); var times = model["Veces"] as Hashtable; double yes = times == null ? 0 : LocalAI.Number(times[key + "|si"]), no = times == null ? 0 : LocalAI.Number(times[key + "|no"]);
            if (yes != 0 || no != 0)
            {
                double bandYes = LocalAI.Number(times[key + "|" + band + "|si"]), bandNo = LocalAI.Number(times[key + "|" + band + "|no"]); chance = (3 * chance + yes) / (3 + yes + no); chance = (4 * chance + bandYes) / (4 + bandYes + bandNo);
                int total = Math.Max(1, (int)Math.Round(yes + no)); made.Why = "No lo necesitaste " + Math.Min(total, (int)Math.Round(yes)) + " de " + total + (total == 1 ? " vez" : " veces");
            }
        }
        made.Sleep = chance >= 0.5; made.Score = (int)Math.Round(100 * chance); return made;
    }

    // Aprende de lo que pasó: despertarlo enseguida o encontrarlo trabajando va en contra; horas sin usarse, a favor. Lo viejo pesa cada vez menos.
    public static void Learn(string folder, string[] notes, int band)
    {
        if (notes.Length == 0) return; LocalAI.Learn(folder, "Dormir", model =>
        {
            foreach (string note in notes)
            {
                string[] part = note.Split(new[] { '|' }, 3); bool good = part[0] == "descanso"; Suggester.Teach(model, Features(part[1], part[2]), good); var times = model["Veces"] as Hashtable; if (times == null || times.Count > 1200) model["Veces"] = times = new Hashtable(StringComparer.CurrentCultureIgnoreCase);
                foreach (string key in new[] { part[1].ToLowerInvariant(), part[1].ToLowerInvariant() + "|" + band }) { times[key + "|si"] = Math.Round(0.97 * LocalAI.Number(times[key + "|si"]) + (good ? 1 : 0), 2); times[key + "|no"] = Math.Round(0.97 * LocalAI.Number(times[key + "|no"]) + (good ? 0 : 1), 2); }
            }
        });
    }

    // Qué es cada programa abierto y qué se hace con él. Solo mira.
    public static List<ProgramRow> Report(string folder, LiveProgram[] programs)
    {
        HashSet<string> visible = Sleeper.Visible(), sleeping = new HashSet<string>(Sleeper.Names, StringComparer.OrdinalIgnoreCase); Hashtable model = LocalAI.Read(folder, "Dormir"), settings = Data.Read(Path.Combine(folder, "ajustes.json")); int band = Band(DateTime.Now); var rows = new List<ProgramRow>();
        foreach (LiveProgram one in programs)
        {
            string name = one.Name, path = one.File ?? "", state = sleeping.Contains(name) ? "Dormido" : path.Length == 0 || (Programs.OfWindows(path) && !Programs.Like(name, Programs.Helpers)) ? "Lo necesita Windows" : !one.Mine ? "Es un servicio" : visible.Contains(name) ? "En uso" : Programs.Like(name, Programs.SleepKeep) ? "Lo dejo trabajar" : "Sin usar";
            SleepChoice choice = (state == "Dormido" || state == "En uso" || state == "Sin usar") && !Programs.Like(name, Programs.SleepKeep) ? Decide(name, path, model, settings, band) : null; if (state == "Sin usar" && !choice.Sleep) state = "Lo dejo despierto";
            rows.Add(new ProgramRow { Name = name, Title = one.Title, State = state, Choice = choice, Cpu = one.Cpu, Bytes = one.Memory, Disk = one.Disk, Gpu = one.Gpu, Count = one.Count, Kind = one.Kind, Icon = one.Icon });
        }
        return Order.Stable(rows, (a, b) => { int by = Math.Round(b.Cpu, 1).CompareTo(Math.Round(a.Cpu, 1)); return by != 0 ? by : b.Bytes.CompareTo(a.Bytes); });
    }
    public sealed class Weight { public double Cpu, Disk, WindowsCpu, YourCpu; public long Free, WindowsBytes, YourBytes; }
    // Cuánto pesa todo junto. Lo de la propia app no cuenta: mientras mide, trabaja.
    public static Weight Total(List<ProgramRow> rows)
    {
        var sum = new Weight { Free = GameBooster.FreeMemory() }; foreach (ProgramRow one in rows) { if (Programs.Ours(one.Name)) continue; sum.Cpu += one.Cpu; sum.Disk += one.Disk; if (one.Kind == "Windows") { sum.WindowsCpu += one.Cpu; sum.WindowsBytes += one.Bytes; } else { sum.YourCpu += one.Cpu; sum.YourBytes += one.Bytes; } } return sum;
    }
}
internal static class Order
{
    // Ordena sin mezclar los empates.
    public static List<T> Stable<T>(List<T> some, Comparison<T> by) { var order = new List<KeyValuePair<int, T>>(); foreach (T one in some) order.Add(new KeyValuePair<int, T>(order.Count, one)); order.Sort((a, b) => { int r = by(a.Value, b.Value); return r != 0 ? r : a.Key.CompareTo(b.Key); }); return order.ConvertAll(one => one.Value); }
}

// ---------------------------------------------------------------- Lo que carga la PC día tras día

// Cada dos minutos se anota qué programas de fondo estaban trabajando, con la PC en reposo o en uso. Una vez es una tarea suelta; casi siempre, varios días seguidos, es una carga: ahí conviene un límite que quede, no frenarlo un rato.
public sealed class ChronicLoad { public string Name = "", Title = "", Path = "", When = ""; public bool Mine; public int Days; public double Cpu; public long Disk; }
public sealed class WeekProgram { public string Name = "", Title = "", Path = "", Action = ""; public bool Mine; public int Days, Present; public double Weight; }
public sealed class WeekReport { public int Days, Times, Busy, BusyBefore, Asleep, Closed; public double Back, BackBefore; public long Released; public bool Compares; public List<WeekProgram> Programs = new List<WeekProgram>(); }
public sealed class LoadDiary
{
    public readonly Hashtable Table; private const string Iso = "yyyy-MM-dd";
    public LoadDiary(Hashtable table) { Table = table; if (!(Table["Dias"] is Hashtable)) Table["Dias"] = New(); Week(); }
    public static LoadDiary Read(string folder) { return new LoadDiary(Data.Read(Path.Combine(folder, "carga.json"))); }
    public void Save(string folder) { Data.Update(Path.Combine(folder, "carga.json"), old => Table); }
    private static Hashtable New() { return new Hashtable(StringComparer.CurrentCultureIgnoreCase); }
    private static Hashtable Of(Hashtable table, string key) { return table[key] as Hashtable; }
    private static double Num(Hashtable table, string key) { return LocalAI.Number(table[key]); }
    private static long Int(Hashtable table, string key) { return (long)Math.Round(Num(table, key)); }
    private static bool Yes(Hashtable table, string key) { return table[key] is bool && (bool)table[key]; }
    private static List<string> Keys(Hashtable table) { var keys = new List<string>(); foreach (object one in table.Keys) keys.Add((string)one); return keys; }
    private static string Key(DateTime when) { return when.ToString(Iso, CultureInfo.InvariantCulture); }
    private static bool Before(string a, string b) { return string.CompareOrdinal(a, b) <= 0; }
    private static Hashtable NewWeekDay() { Hashtable day = New(); foreach (string one in new[] { "Veces", "Memoria", "ConMemoria", "Duermen", "Liberada" }) day[one] = 0L; day["Cpu"] = 0.0; day["Programas"] = New(); return day; }

    // El resumen de cada día, para el informe semanal: tres semanas, así se puede comparar una con la anterior. La primera vez sale de lo que ya había.
    public Hashtable Week()
    {
        Hashtable week = Of(Table, "Semana"); if (week != null) return week; Table["Semana"] = week = New(); Hashtable days = Of(Table, "Dias");
        foreach (string key in Keys(days))
        {
            Hashtable day = Of(days, key), made = NewWeekDay(), programs = day == null ? null : Of(day, "Programas"); if (programs == null) continue; week[key] = made; made["Veces"] = Int(day, "Reposo") + Int(day, "Uso");
            foreach (string name in Keys(programs)) { Hashtable one = Of(programs, name), row = New(); if (one == null) continue; made["Cpu"] = Num(made, "Cpu") + Num(one, "Cpu"); row["Titulo"] = one["Titulo"]; row["Ruta"] = one["Ruta"]; row["Mio"] = Yes(one, "Mio"); row["Veces"] = Int(one, "Reposo") + Int(one, "Uso"); row["Cpu"] = Num(one, "Cpu"); Of(made, "Programas")[name] = row; }
        }
        return week;
    }
    private static void Trim(Hashtable days, DateTime now, int keep) { string oldest = Key(now.AddDays(-keep)); foreach (string one in Keys(days)) if (Before(one, oldest)) days.Remove(one); }
    private Hashtable WeekDay(DateTime now) { Hashtable week = Week(), day = Of(week, Key(now)); if (day == null) { week[Key(now)] = day = NewWeekDay(); Trim(week, now, 21); } return day; }
    public void Released(long bytes, DateTime now) { if (bytes > 0) { Hashtable day = WeekDay(now); day["Liberada"] = Int(day, "Liberada") + bytes; } }

    // front: el proceso que está adelante, que trabaja porque lo estás usando.
    public void Add(IEnumerable<LiveProgram> programs, bool idle, string front, DateTime now, int memory, int asleep)
    {
        Hashtable week = WeekDay(now), days = Of(Table, "Dias"), today = Of(days, Key(now)); string when = idle ? "Reposo" : "Uso"; week["Veces"] = Int(week, "Veces") + 1; week["Duermen"] = Int(week, "Duermen") + asleep; if (memory >= 0) { week["Memoria"] = Int(week, "Memoria") + memory; week["ConMemoria"] = Int(week, "ConMemoria") + 1; }
        if (today == null) { days[Key(now)] = today = New(); today["Reposo"] = 0L; today["Uso"] = 0L; today["Programas"] = New(); Trim(days, now, 7); } today[when] = Int(today, when) + 1; Hashtable all = Of(today, "Programas"), all7 = Of(week, "Programas");
        foreach (LiveProgram one in programs)
        {
            if ((one.Cpu < 2 && one.Disk < 2 << 20) || Programs.Same(one.Name, front) || Programs.Ours(one.Name)) continue; Hashtable entry = Of(all, one.Name), row = Of(all7, one.Name);
            if (entry == null) { all[one.Name] = entry = New(); entry["Titulo"] = one.Title; entry["Ruta"] = one.File; entry["Mio"] = one.Mine; entry["Reposo"] = 0L; entry["Uso"] = 0L; entry["Cpu"] = 0.0; entry["Disco"] = 0.0; } entry[when] = Int(entry, when) + 1; entry["Cpu"] = Math.Round(Num(entry, "Cpu") + one.Cpu, 1); entry["Disco"] = Math.Round(Num(entry, "Disco") + one.Disk);
            if (row == null) { all7[one.Name] = row = New(); row["Titulo"] = one.Title; row["Ruta"] = one.File; row["Mio"] = one.Mine; row["Veces"] = 0L; row["Cpu"] = 0.0; } row["Veces"] = Int(row, "Veces") + 1; row["Cpu"] = Math.Round(Num(row, "Cpu") + one.Cpu, 1); week["Cpu"] = Math.Round(Num(week, "Cpu") + one.Cpu, 1);
        }
    }

    private static List<string> Limited(Hashtable settings) { var paths = new List<string>(); foreach (object one in Data.Many(settings["Limitados"])) if (one is Hashtable) paths.Add(((Hashtable)one)["Ruta"] as string ?? ""); return paths; }
    private static bool In(IEnumerable<string> all, string one) { foreach (string x in all) if (Programs.Same(x, one)) return true; return false; }
    // Lo que hace la app con ese programa, para decirlo en el informe.
    public static string Action_(string name, string path, bool mine, Hashtable settings, string[] family)
    {
        bool sleeps = Yes(settings, "DormirFondo"); if (!string.IsNullOrEmpty(path) && In(Limited(settings), path)) return "Tiene un límite"; if (!mine || string.IsNullOrEmpty(path) || Programs.OfWindows(path)) return "Es del sistema: no lo toco"; if (In(family, name) || Programs.Like(name, Programs.YieldNever)) return "Lo dejo trabajar";
        return sleeps && !Programs.Like(name, Programs.SleepKeep) ? "Lo duermo si no lo usás" : sleeps && Yes(settings, "OptimizarSolo") ? "Te cede el paso" : "Lo dejo trabajar";
    }

    private sealed class Sum { public int Days; public long Times, Memory, WithMemory, Asleep, Released; public double Cpu; public double Back { get { return Math.Round(Cpu / Math.Max(1, Times), 1); } } public int Busy { get { return WithMemory == 0 ? -1 : (int)Math.Round(Memory / (double)WithMemory); } } }
    // La semana y la anterior, todo medido. Solo se comparan si las dos tienen al menos tres días y cien miradas: con menos, la diferencia es casualidad.
    public WeekReport Report(Hashtable settings, DateTime now, string[] family, Hashtable closed)
    {
        Hashtable week = Week(); string start = Key(now.AddDays(-7)), before = Key(now.AddDays(-14)), today = Key(now); Sum mine = new Sum(), last = new Sum(); var all = new Dictionary<string, WeekProgram>(StringComparer.OrdinalIgnoreCase); var times = new Dictionary<string, long>(StringComparer.OrdinalIgnoreCase); List<string> keys = Keys(week); keys.Sort(string.CompareOrdinal);
        foreach (string key in keys)
        {
            bool now_ = !Before(key, start) && Before(key, today), then = !Before(key, before) && Before(key, start); if (!now_ && !then) continue; Hashtable day = Of(week, key); Sum sum = now_ ? mine : last; sum.Days++; sum.Times += Int(day, "Veces"); sum.Cpu += Num(day, "Cpu"); sum.Memory += Int(day, "Memoria"); sum.WithMemory += Int(day, "ConMemoria"); sum.Asleep += Int(day, "Duermen"); sum.Released += Int(day, "Liberada"); Hashtable programs = Of(day, "Programas"); if (!now_ || programs == null) continue;
            foreach (string name in Keys(programs)) { Hashtable one = Of(programs, name); WeekProgram row; if (!all.TryGetValue(name, out row)) { all[name] = row = new WeekProgram { Name = name }; times[name] = 0; } row.Days++; times[name] += Int(one, "Veces"); row.Weight += Num(one, "Cpu"); string title = one["Titulo"] as string, path = one["Ruta"] as string; if (!string.IsNullOrEmpty(title)) row.Title = title; if (!string.IsNullOrEmpty(path)) row.Path = path; row.Mine = Yes(one, "Mio"); }
        }
        var made = new WeekReport { Days = mine.Days, Times = (int)mine.Times, Back = mine.Back, Busy = mine.Busy, Released = mine.Released, Asleep = (int)Math.Round(mine.Asleep / (double)Math.Max(1, mine.WithMemory)), Compares = mine.Days >= 3 && last.Days >= 3 && mine.Times >= 100 && last.Times >= 100, BackBefore = last.Back, BusyBefore = last.Busy };
        if (closed != null) foreach (object one in closed.Values) if (one is Hashtable && Array.Exists(Data.Many(((Hashtable)one)["Dias"]), x => x is string && !Before((string)x, start))) made.Closed++;
        foreach (WeekProgram row in all.Values) { row.Title = Programs.Clear(row.Title, row.Name); row.Weight = Math.Round(row.Weight / Math.Max(1, mine.Times), 1); row.Present = (int)Math.Round(100.0 * times[row.Name] / Math.Max(1, mine.Times)); if (row.Weight < 0.1) continue; row.Action = Action_(row.Name, row.Path, row.Mine, settings, family); made.Programs.Add(row); }
        made.Programs = Order.Stable(made.Programs, (a, b) => b.Weight.CompareTo(a.Weight)); if (made.Programs.Count > 10) made.Programs.RemoveRange(10, made.Programs.Count - 10); return made;
    }
    // Los números de la semana en palabras. Lo que cambió puede deberse a lo que hizo la persona, y se dice.
    public static string Say(WeekReport week)
    {
        if (week.Times < 15) return "Todavía no medí lo suficiente. Con «Optimizar solo» activado miro la carga cada dos minutos: en un rato ya hay algo para ver.";
        string text = "Miré la carga " + week.Times + " veces en " + week.Days + (week.Days == 1 ? " día" : " días") + ". Los programas de fondo usaron en promedio el " + week.Back.ToString("0.#") + " % del procesador" + (week.Busy >= 0 ? ", con la memoria al " + week.Busy + " %" : "") + ".";
        if (week.Compares) text += " La semana anterior fue " + week.BackBefore.ToString("0.#") + " %" + (week.Busy >= 0 && week.BusyBefore >= 0 ? " y la memoria estuvo al " + week.BusyBefore + " %" : "") + ". También influye para qué usaste la PC.";
        if (week.Asleep > 0) text += " En promedio " + (week.Asleep == 1 ? "dormía 1 proceso" : "dormían " + week.Asleep + " procesos") + "."; if (week.Released >= 50L << 20) text += " Recuperé " + Data.Size(week.Released) + " de memoria de lo que no estabas usando, sumando todas las veces.";
        if (week.Closed > 0) text += " Cerré " + (week.Closed == 1 ? "1 programa que no usabas" : week.Closed + " programas que no usabas") + "."; return text;
    }

    private sealed class Seen { public Hashtable Entry; public int Days; public bool Idle, Use; public long Times; public double Cpu, Disk; }
    // Los que estaban trabajando en un tercio de las veces que se miró, en tres días distintos o más.
    public List<ChronicLoad> Chronic()
    {
        var seen = new Dictionary<string, Seen>(StringComparer.OrdinalIgnoreCase); var order = new List<string>(); Hashtable days = Of(Table, "Dias"); List<string> keys = Keys(days); keys.Sort(string.CompareOrdinal);
        foreach (string key in keys)
        {
            Hashtable day = Of(days, key), programs = day == null ? null : Of(day, "Programas"); if (programs == null) continue;
            foreach (string name in Keys(programs))
            {
                Hashtable entry = Of(programs, name); bool idle = Int(day, "Reposo") >= 15 && Int(entry, "Reposo") >= Int(day, "Reposo") / 3.0, use = Int(day, "Uso") >= 15 && Int(entry, "Uso") >= Int(day, "Uso") / 3.0; if (!idle && !use) continue;
                Seen one; if (!seen.TryGetValue(name, out one)) { seen[name] = one = new Seen { Entry = entry }; order.Add(name); } one.Days++; one.Idle |= idle; one.Use |= use; one.Times += Int(entry, "Reposo") + Int(entry, "Uso"); one.Cpu += Num(entry, "Cpu"); one.Disk += Num(entry, "Disco");
            }
        }
        var found = new List<ChronicLoad>(); foreach (string name in order) { Seen one = seen[name]; if (one.Days < 3) continue; found.Add(new ChronicLoad { Name = name, Title = Programs.Clear(one.Entry["Titulo"] as string, name), Path = one.Entry["Ruta"] as string ?? "", Mine = Yes(one.Entry, "Mio"), Days = one.Days, Cpu = Math.Round(one.Cpu / Math.Max(1, one.Times), 1), Disk = (long)Math.Round(one.Disk / Math.Max(1, one.Times)), When = one.Idle && one.Use ? "siempre" : one.Idle ? "en reposo" : "mientras la usás" }); } return found;
    }
    // Se puede limitar lo tuyo que no trabaja a propósito. Windows, el antivirus, los servicios y lo que hace falta para jugar quedan como están.
    public static bool CanLimit(ChronicLoad one) { return one.Mine && one.Path.Length > 0 && !Programs.Like(one.Name, Programs.SleepKeep) && !Programs.OfWindows(one.Path) && Programs.CanQuiet(one.Name, one.Path, @"?:\"); }
    public List<ChronicLoad> ToLimit(Hashtable settings, string[] family) { List<string> limited = Limited(settings); return Order.Stable(Chronic().FindAll(one => !In(limited, one.Path) && !In(family, one.Name) && CanLimit(one)), (a, b) => b.Cpu.CompareTo(a.Cpu)); }
}

// ---------------------------------------------------------------- Lo que recuerda el optimizador: lo que rechazaste, lo que ya aplicó, lo que midió y lo que cerró
public sealed class Hog { public string Name = "", What = ""; public int Times, Cpu; public long Bytes; }
public sealed class ClosedProgram { public string Name = ""; public long Bytes; public int Days; }
public sealed class Memory_
{
    private readonly string folder, file; public Memory_(string folder) { this.folder = folder; file = Path.Combine(folder, "optimizador.json"); }
    public Hashtable Read() { return Data.Read(file); }
    public static List<string> Texts(Hashtable all, string name) { var found = new List<string>(); foreach (object one in Data.Many(all[name])) if (!string.IsNullOrEmpty(one as string)) found.Add((string)one); return found; }
    public void Change(Action<Hashtable> with) { Data.Update(file, old => { var all = old as Hashtable ?? new Hashtable(StringComparer.CurrentCultureIgnoreCase); with(all); return all; }); }
    public static void AddTo(Hashtable all, string name, IEnumerable<string> ids) { List<string> list = Texts(all, name); foreach (string id in ids) if (!list.Exists(one => Programs.Same(one, id))) list.Add(id); all[name] = list.ToArray(); }
    // Lo que deshiciste no se vuelve a poner solo nunca más.
    public void Reject(ICollection<string> ids) { if (ids.Count > 0) Change(all => AddTo(all, "Rechazados", ids)); }

    // Los que aparecen en al menos tres de los últimos análisis. Uno solo puede ser una tarea suelta.
    public List<Hog> Hogs()
    {
        var seen = new Dictionary<string, List<Hashtable>>(StringComparer.OrdinalIgnoreCase); var order = new List<string>(); foreach (object raw in Data.Many(Read()["Muestras"])) { var sample = raw as Hashtable; if (sample == null) continue; foreach (object program in Data.Many(sample["Programas"])) { var one = program as Hashtable; string name = one == null ? null : one["Nombre"] as string; if (string.IsNullOrEmpty(name)) continue; if (!seen.ContainsKey(name)) { seen[name] = new List<Hashtable>(); order.Add(name); } seen[name].Add(one); } }
        var found = new List<Hog>(); foreach (string name in order)
        {
            // Uno por programa: lo que más se nota primero.
            foreach (string[] kind in new[] { new[] { "procesador", "Cpu" }, new[] { "memoria", "Bytes" }, new[] { "disco", "Disco" } })
            {
                double sum = 0; int count = 0; string title = ""; foreach (Hashtable one in seen[name]) { double value = LocalAI.Number(one[kind[1]]); if (value > 0) { sum += value; count++; } string said = one["Titulo"] as string; if (!string.IsNullOrEmpty(said)) title = said; } if (count < 3) continue;
                found.Add(new Hog { Name = Programs.Clear(title, name), What = kind[0], Times = count, Cpu = kind[0] == "procesador" ? (int)Math.Round(sum / count) : 0, Bytes = kind[0] == "procesador" ? 0 : (long)Math.Round(sum / count) }); break;
            }
        }
        return Order.Stable(found, (a, b) => a.Cpu != b.Cpu ? b.Cpu.CompareTo(a.Cpu) : b.Bytes.CompareTo(a.Bytes));
    }

    // ---- Cerrar lo que no se usa: lo decide y lo hace Sleeper.CloseUnused. Acá queda anotado y se aprende de lo que pasó.

    // Cada renglón es nombre|ruta|memoria|días. El que se cerró en tres días distintos vuelve siempre solo: se lo saca del arranque, una única vez. again: sus rutas.
    public List<ClosedProgram> Closed(string[] lines, DateTime now, out List<string> again)
    {
        var done = new List<ClosedProgram>(); var paths = new List<string>(); again = paths; string today = now.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture); if (!Array.Exists(lines, one => !string.IsNullOrEmpty(one))) return done;
        Change(all =>
        {
            done.Clear(); paths.Clear(); var closed = all["Cerrados"] as Hashtable; if (closed == null) all["Cerrados"] = closed = new Hashtable(StringComparer.CurrentCultureIgnoreCase);
            foreach (string line in lines)
            {
                if (string.IsNullOrEmpty(line)) continue; string[] part = line.Split('|'); string name = part[0], path = part[1]; long bytes = long.Parse(part[2], CultureInfo.InvariantCulture); int days = int.Parse(part[3], CultureInfo.InvariantCulture); var entry = closed[name] as Hashtable; if (entry == null) { closed[name] = entry = new Hashtable(StringComparer.CurrentCultureIgnoreCase); entry["Dias"] = new object[0]; entry["Hoy"] = 0L; entry["Ruta"] = path; entry["Arranque"] = false; }
                List<string> dates = Texts(entry, "Dias"); if (dates.Contains(today)) entry["Hoy"] = Data.Long(entry["Hoy"]) + 1; else { dates.Add(today); if (dates.Count > 10) dates.RemoveRange(0, dates.Count - 10); entry["Dias"] = dates.ToArray(); entry["Hoy"] = 1L; }
                if (dates.Count >= 3 && !(entry["Arranque"] is bool && (bool)entry["Arranque"])) { entry["Arranque"] = true; paths.Add(path); } done.Add(new ClosedProgram { Name = Programs.Title(path, name), Bytes = bytes, Days = days });
            }
        });
        foreach (ClosedProgram one in done) Records.Log(folder, "Programa cerrado", one.Name, 0, "hace " + one.Days + " días que no lo usabas; ocupaba " + Data.Size(one.Bytes));
        if (paths.Count > 0) { List<StartupEntry> items = Startup.Find(folder, new List<AppInfo>()).FindAll(one => !one.Admin && one.On && paths.Exists(x => Programs.Same(x, one.Program))); if (items.Count > 0) Startup.Switch(folder, items, false); } return done;
    }
    // A quién no cerrar: lo que elegiste dejar despierto y lo que hoy ya se cerró dos veces y volvió, que lo abre algo que lo necesita.
    public string[] NeverClose(DateTime now)
    {
        string today = now.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture); List<string> names = Texts(Data.Read(Path.Combine(folder, "ajustes.json")), "DormirNo"); var closed = Read()["Cerrados"] as Hashtable;
        if (closed != null) foreach (DictionaryEntry one in closed) { var entry = one.Value as Hashtable; if (entry == null) continue; List<string> dates = Texts(entry, "Dias"); if (Data.Long(entry["Hoy"]) >= 2 && dates.Count > 0 && dates[dates.Count - 1] == today) names.Add((string)one.Key); } return names.ToArray();
    }
}

// ---------------------------------------------------------------- Quitar procesos que no se usan

// Un programa vuelve solo porque algo lo levanta: un servicio, una tarea programada o el arranque de Windows. Se apagan los tres, se guarda cómo estaban y se vigila que sigan así.
// No se desinstala nada ni se bloquea el programa: si lo abrís vos, anda.
public sealed class Launcher_
{
    public string Kind = "", Path = "", Value = "", Name = "", Program = "", Before = ""; public bool Admin, Windows, Spare, On, Running; public int Process;
    public string Id { get { return Kind + "|" + Path + "|" + Value; } }
    // Los actualizadores cambian el número de versión de su servicio: sin números sigue siendo el mismo.
    public string Mark { get { return Regex.Replace(Regex.Replace(Id, @"\{[0-9A-Fa-f\-]{36}\}", ""), @"\d+(\.\d+)*", "#").ToLowerInvariant(); } }
    internal Hashtable Save() { return new Hashtable { { "Tipo", Kind }, { "Ruta", Path }, { "Valor", Value }, { "Nombre", Name }, { "Programa", Program }, { "Admin", Admin }, { "Antes", Before }, { "Andando", Running } }; }
    internal static Launcher_ Saved(Hashtable one) { Func<string, string> text = name => one[name] as string ?? ""; return new Launcher_ { Kind = text("Tipo"), Path = text("Ruta"), Value = text("Valor"), Name = text("Nombre"), Program = text("Programa"), Before = text("Antes"), Admin = one["Admin"] is bool && (bool)one["Admin"], Running = one["Andando"] is bool && (bool)one["Andando"] }; }
}
public sealed class Removable { public string Id = "", Name = "", How = "", Icon = "", Group = "", Cost = ""; public long Bytes; public bool Running, Admin; public List<Launcher_> Pieces = new List<Launcher_>(); }
public sealed class OffProgram { public string Id = "", Name = "", Cost = "", Date = "", Notice = ""; public bool Back; public List<Launcher_> Pieces = new List<Launcher_>(); }
public sealed class OffResult { public string Name = "", Why = "", Point = ""; public bool Open; public long Bytes; public bool Ok { get { return Why.Length == 0; } } }
public sealed class OffWatch { public List<string> Again = new List<string>(), Waiting = new List<string>(); }

public sealed class Launchers
{
    // Seguridad, controladores, sonido, antitrampas y lo que mantiene a Office: ni se ofrecen.
    public const string Protected = @"security|defender|antivirus|anti-?malware|firewall|kaspersky|bitdefender|avast|\bavg\b|\beset\b|malwarebytes|mcafee|norton|sophos|realtek|\brtk|synaptics|\belan\b|nahimic|dolby|audio|nvidia|\bintel|\bamd\b|radeon|bluetooth|wi-?fi|clicktorun|easyanticheat|battleye|\bvgc\b|vanguard|faceit|bitlocker|clean ?ia|limpiador";
    private const string never = @"security|defender|antivirus|anti-?malware|firewall|kaspersky|bitdefender|avast|\beset\b|malwarebytes|mcafee|norton|sophos|bitlocker";
    // De los servicios de Windows, solo estos: se sabe qué se pierde con cada uno.
    public static readonly string[][] OfWindows = {
        new[] { "DiagTrack", "Telemetría de Windows", "Windows manda menos datos de uso a Microsoft. No perdés ninguna función." },
        new[] { "MapsBroker", "Mapas sin conexión", "Los mapas descargados dejan de actualizarse." },
        new[] { "Fax", "Fax", "No vas a poder mandar faxes." },
        new[] { "RetailDemo", "Modo de demostración de tienda", "Solo lo usan las PC en exhibición." },
        new[] { "WMPNetworkSvc", "Compartir música en la red", "Otros aparatos no ven tu biblioteca del Reproductor multimedia." },
        new[] { "PhoneSvc", "Telefonía", "Dejan de andar las llamadas desde la PC." },
        new[] { "lfsvc", "Ubicación", "Las apps no saben dónde estás: el clima y los mapas te lo van a preguntar." },
        new[] { "StiSvc", "Escáner y cámaras", "No vas a poder escanear." },
        new[] { "Spooler", "Impresión", "No vas a poder imprimir ni usar «Guardar como PDF» de Windows." },
        new[] { "WSearch", "Índice de búsqueda", "Buscar archivos pasa a ser más lento, y la búsqueda de Outlook anda mal." },
        new[] { "XblAuthManager", "Cuenta de Xbox", "Dejan de andar Game Pass y los juegos que usan tu cuenta de Xbox." },
        new[] { "XblGameSave", "Partidas guardadas de Xbox", "Los juegos de Xbox no guardan en la nube." },
        new[] { "XboxNetApiSvc", "Red de Xbox", "Deja de andar el multijugador de los juegos de Xbox." },
    };
    private static string[] Known(string name) { return Array.Find(OfWindows, one => Programs.Same(one[0], name)); }

    private readonly string folder; public string Point = "";
    // Para probar sin tocar Windows.
    public Func<List<Launcher_>, bool, string, Dictionary<string, string>> Writer; public Func<List<string>, List<string>> Stopper; public Func<Launcher_, bool> Chosen;
    public Launchers(string folder) { this.folder = folder; Writer = Write; Stopper = Stop; Chosen = one => Startup.Chosen(new StartupEntry { Kind = one.Kind, Path = one.Path, Value = one.Value }); }
    private string File_ { get { return Path.Combine(folder, "apagados.json"); } }

    // También corre con permiso: revisa acá mismo qué le piden. on: volver a prender, con before (auto, delayed-auto o demand).
    public static void Set(Launcher_ item, bool on, bool test)
    {
        string name = item.Value;
        if (item.Kind == "Servicio")
        {
            if (!Regex.IsMatch(name, @"\A[\w .\-$]{1,200}\z") || Programs.Like(name, never)) throw new InvalidOperationException("Servicio no permitido."); string image; long type, guard;
            using (RegistryKey key = Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Services\" + name)) { if (key == null) throw new InvalidOperationException("Ese servicio ya no está."); image = Environment.ExpandEnvironmentVariables(Convert.ToString(key.GetValue("ImagePath"))); type = Data.Long(key.GetValue("Type")); guard = Data.Long(key.GetValue("LaunchProtected", 0)); }
            // Los controladores, lo protegido por Windows y los servicios propios del sistema no se tocan.
            bool system = !Regex.IsMatch(image, "^\\s*\"?[A-Za-z]:\\\\") || Programs.OfWindows(image.Trim(' ', '"')); if (Known(name) == null && ((type & 0x30) == 0 || guard != 0 || system || Programs.Like(image, never))) throw new InvalidOperationException("Servicio no permitido.");
            string mode = !on ? "disabled" : item.Before; if (on && mode != "auto" && mode != "delayed-auto" && mode != "demand") throw new InvalidOperationException("Arranque no permitido."); if (test) return;
            int code = AppRules.Launch("sc.exe", "config \"" + name + "\" start= " + mode); if (code != 0) throw new InvalidOperationException("Windows no dejó cambiar el servicio (código " + code + ").");
            // Si no se puede parar o arrancar ahora, vale igual desde el próximo inicio.
            if (!on || item.Running) AppRules.Launch("sc.exe", (on ? "start" : "stop") + " \"" + name + "\""); return;
        }
        if (item.Kind == "Tarea")
        {
            string path = item.Path; if (!path.StartsWith("\\") || path.StartsWith(@"\Microsoft\", StringComparison.OrdinalIgnoreCase) || Regex.IsMatch(path + name, @"[*?\[\]]") || Programs.Like(name, never)) throw new InvalidOperationException("Tarea no permitida."); if (test) return;
            if (Tasks.State(path + name) == null) throw new InvalidOperationException("Esa tarea ya no está."); Tasks.Enable(path + name, on); if (!on) try { Tasks.Stop(path + name); } catch (Exception) { } return;
        }
        if (!test) Startup.Set(item.Kind, item.Path, name, on);
    }

    // Todo lo que levanta programas en esta PC, prendido o apagado. Solo mira.
    public List<Launcher_> Find(List<AppInfo> apps)
    {
        var found = new List<Launcher_>();
        try
        {
            foreach (Hashtable one in WinQuery.Ask(@"root\cimv2", "SELECT Name, DisplayName, PathName, StartMode, State, ProcessId, DelayedAutoStart FROM Win32_Service", "Name", "DisplayName", "PathName", "StartMode", "State", "ProcessId", "DelayedAutoStart"))
            {
                string name = one["Name"] as string ?? "", command = one["PathName"] as string, file = string.IsNullOrEmpty(command) ? "" : AppShelf.Split(command)[0], mode = one["StartMode"] as string; bool known = Known(name) != null; if (!known && (!Regex.IsMatch(file, @"^[A-Za-z]:\\") || Programs.OfWindows(file))) continue;
                if (!known) using (RegistryKey key = Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Services\" + name)) if (key != null && Data.Long(key.GetValue("LaunchProtected")) != 0) continue;
                found.Add(new Launcher_ { Kind = "Servicio", Value = name, Name = one["DisplayName"] as string ?? "", Program = file, Admin = true, Windows = known, On = mode != "Disabled", Running = one["State"] as string == "Running", Process = (int)WinQuery.Long(one["ProcessId"]), Before = mode == "Auto" ? one["DelayedAutoStart"] is bool && (bool)one["DelayedAutoStart"] ? "delayed-auto" : "auto" : "demand" });
            }
        }
        catch (Exception) { }
        // Las que corren algo de Windows (un script, por ejemplo) las armó alguien a propósito.
        try { foreach (Tasks.Own one in Tasks.Mine()) { string file = Environment.ExpandEnvironmentVariables(one.Runs).Trim(' ', '"'); if (Regex.IsMatch(file, @"^[A-Za-z]:\\") && !Programs.OfWindows(file)) found.Add(new Launcher_ { Kind = "Tarea", Path = one.Path, Value = one.Name, Name = one.Name, Program = file, Admin = true, On = one.State != 1, Running = one.State == 4 }); } } catch (Exception) { }
        foreach (StartupEntry one in Startup.Find(folder, apps)) if (!one.Careful) found.Add(new Launcher_ { Kind = one.Kind, Path = one.Path, Value = one.Value, Name = one.Name, Program = one.Program, Admin = one.Admin, Spare = one.Spare, On = one.On }); return found;
    }

    // Un actualizador suele venir sin dibujo: ahí sirve el del programa al que pertenece.
    public static string Icon(List<string> files, string app)
    {
        app = app ?? ""; if (files.Count == 0) return app.Length > 0 ? app + "\n" + ProcessBoard.ServiceIcon : ProcessBoard.ServiceIcon; var own = new List<string>(); foreach (string file in files) own.AddRange(ProcessBoard.IconOf(file).Split('\n')); List<string> made = own.FindAll(one => one != ProcessBoard.PlainIcon && one != ProcessBoard.ServiceIcon);
        foreach (string one in app.Split('\n')) if (one.Length > 0) made.Add(one); made.Add(own[own.Count - 1]); var once = new List<string>(); foreach (string one in made) if (!once.Contains(one)) once.Add(one); return string.Join("\n", once.ToArray());
    }
    // Qué se pierde, en una línea.
    public static string CostOf(string text, bool service, bool updater)
    {
        if (Programs.Like(text, "tailscale|vpn|anydesk|teamviewer|rustdesk|sunshine|parsec|remote|splashtop")) return "Sin él no anda la conexión o el acceso remoto que da."; if (updater) return "Deja de actualizarse solo: hacelo vos cada tanto."; if (Programs.Like(text, @"steam|epic|gaming|xbox|riot|ubisoft|battle\.net|gog|gameinput|rockstar")) return "Lo usan los juegos o su tienda: si jugás, mejor dejalo.";
        if (Programs.Like(text, "backup|respaldo|sync|drive|dropbox|onedrive|cloud")) return "Deja de guardar o sincronizar solo tus archivos."; return service ? "Su programa sigue instalado, pero puede necesitar este servicio para andar." : "Sigue instalado: lo abrís vos cuando lo necesites.";
    }

    private sealed class Group { public string Key, Title = "", Company = ""; public List<Launcher_> Pieces = new List<Launcher_>(); }
    // Una fila por programa, con todo lo que lo levanta. Solo lo que está prendido y trabaja o va a trabajar solo.
    public List<Removable> Removable_(List<AppInfo> apps, List<Launcher_> all)
    {
        var memory = new Dictionary<string, long>(StringComparer.OrdinalIgnoreCase); var byId = new Dictionary<int, long>(); foreach (Process one in Process.GetProcesses()) using (one) try { long bytes = one.PrivateMemorySize64, had; byId[one.Id] = bytes; string path = GameBooster.PathOf(one.Id); if (!string.IsNullOrEmpty(path)) { memory.TryGetValue(path, out had); memory[path] = had + bytes; } } catch (Exception) { }
        var groups = new List<Group>(); var same = new Dictionary<string, Group>();
        foreach (Launcher_ piece in all)
        {
            // Un servicio a pedido y parado no ocupa nada.
            if (!piece.On || (piece.Kind == "Servicio" && piece.Before == "demand" && !piece.Running)) continue; string company = "", title = "";
            // Del mismo fabricante y con el mismo nombre es el mismo programa, aunque tenga partes en otra carpeta. Hay quien lo publica sin completar la descripción.
            if (piece.Program.Length > 0 && !piece.Windows) try { FileVersionInfo info = FileVersionInfo.GetVersionInfo(piece.Program); company = (info.CompanyName ?? "").Trim(); title = (info.FileDescription ?? "").Trim(); } catch (Exception) { } if (Programs.Like(title, "[<>]|^TODO")) title = "";
            string place = (piece.Program.Length > 0 ? Path.GetDirectoryName(piece.Program) : piece.Path + "|" + piece.Value).ToLowerInvariant(), twin = (company + "|" + title).ToLowerInvariant(), key = piece.Windows ? "windows|" + piece.Value : place; Group group = groups.Find(one => Programs.Same(one.Key, key)); if (group == null && !piece.Windows && title.Length > 0) same.TryGetValue(twin, out group);
            if (group == null) groups.Add(group = new Group { Key = key }); if (title.Length > 0 && !same.ContainsKey(twin)) same[twin] = group; if (group.Title.Length == 0) { group.Title = title; group.Company = company; } group.Pieces.Add(piece);
        }
        var rows = new List<Removable>();
        foreach (Group group in groups)
        {
            List<Launcher_> pieces = group.Pieces; Launcher_ first = pieces[0]; AppInfo app = null; if (first.Program.Length > 0) foreach (AppInfo one in apps) if (!string.IsNullOrEmpty(one.Folder) && first.Program.StartsWith(one.Folder + "\\", StringComparison.OrdinalIgnoreCase) && (app == null || one.Folder.Length > app.Folder.Length)) app = one; string name;
            if (first.Windows) name = Known(first.Value)[1]; else if (group.Title.Length > 0) name = group.Title; else if (app != null) name = app.Short;
            else
            {
                // «update-S-1-5-21…» no dice nada: sin los códigos, y si solo queda «update», con el nombre de la carpeta de arriba.
                string plain = Regex.Replace(first.Name, @"S-1-5-[\d\-]+|\{[0-9A-Fa-f\-]+\}|\b[0-9A-F]{12,}\b", "", RegexOptions.IgnoreCase).Trim(' ', '-', '_'); name = Programs.Like(plain, @"^updat\w*$") && first.Program.Length > 0 ? "Actualizador de " + Path.GetFileName(Path.GetDirectoryName(Path.GetDirectoryName(first.Program))) : plain.Length > 0 ? plain : first.Name;
            }
            string text = name + " " + group.Company + " " + string.Join(" ", pieces.ConvertAll(one => one.Name + " " + one.Value).ToArray()) + " " + first.Program; if (!first.Windows && Programs.Like(text, Protected)) continue; var files = new List<string>(); foreach (Launcher_ one in pieces) if (one.Program.Length > 0 && !files.Exists(x => x == one.Program)) files.Add(one.Program);
            long bytes = 0, part; if (!first.Windows)
            {
                foreach (string file in files) if (memory.TryGetValue(file, out part)) bytes += part;
                // De los servicios del sistema, Windows no dice qué archivo son sin ser administrador: van por número.
                var ids = new HashSet<int>(); foreach (Launcher_ one in pieces) if (one.Process != 0 && !memory.ContainsKey(one.Program) && ids.Add(one.Process) && byId.TryGetValue(one.Process, out part)) bytes += part;
            }
            bool unused = pieces.Exists(one => one.Spare) || (app != null && app.Level == "Poco" && app.LastUse != null && (DateTime.Now - app.LastUse.Value).TotalDays >= 30), service = pieces.Exists(one => one.Kind == "Servicio"); var how = new List<string>(); foreach (Launcher_ one in pieces) { string kind = one.Kind == "Servicio" || one.Kind == "Tarea" ? one.Kind : "Arranque"; if (!how.Contains(kind)) how.Add(kind); }
            rows.Add(new Removable { Id = group.Key, Name = name, How = string.Join(", ", how.ToArray()), Icon = Icon(files, app == null ? "" : app.Icon), Bytes = bytes, Running = bytes > 0 || pieces.Exists(one => one.Running), Group = first.Windows ? "Windows" : unused ? "SinUso" : "Programa", Cost = first.Windows ? Known(first.Value)[2] : CostOf(text, service, pieces.TrueForAll(one => Programs.Like(group.Title + " " + one.Name + " " + one.Program, "updat|upgrade|actualiz"))), Admin = pieces.Exists(one => one.Admin), Pieces = pieces });
        }
        return Order.Stable(rows, (a, b) => a.Bytes != b.Bytes ? b.Bytes.CompareTo(a.Bytes) : string.Compare(a.Name, b.Name, StringComparison.CurrentCultureIgnoreCase));
    }

    // ---- Lo que está apagado

    public List<OffProgram> Off()
    {
        var found = new List<OffProgram>(); foreach (object raw in Data.Many(Data.Read(File_)["Programas"])) { var one = raw as Hashtable; if (one == null || string.IsNullOrEmpty(one["Id"] as string)) continue; var made = new OffProgram { Id = (string)one["Id"], Name = one["Nombre"] as string ?? "", Cost = one["Costo"] as string ?? "", Date = one["Fecha"] as string ?? "", Notice = one["Aviso"] as string ?? "", Back = one["Volvio"] is bool && (bool)one["Volvio"] }; foreach (object piece in Data.Many(one["Piezas"])) if (piece is Hashtable) made.Pieces.Add(Launcher_.Saved((Hashtable)piece)); found.Add(made); } return found;
    }
    private void Save(List<OffProgram> all)
    {
        object[] list = all.FindAll(one => one.Pieces.Count > 0).ConvertAll(one => (object)new Hashtable { { "Id", one.Id }, { "Nombre", one.Name }, { "Costo", one.Cost }, { "Fecha", one.Date }, { "Aviso", one.Notice }, { "Volvio", one.Back }, { "Piezas", one.Pieces.ConvertAll(x => (object)x.Save()).ToArray() } }).ToArray();
        Data.Update(File_, old => { var table = old as Hashtable ?? new Hashtable(StringComparer.CurrentCultureIgnoreCase); table["Programas"] = list; return table; });
    }

    // Prende o apaga las piezas, con un solo permiso para todas. Devuelve los errores por pieza.
    private Dictionary<string, string> Write(List<Launcher_> pieces, bool on, string point)
    {
        var errors = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase); List<Launcher_> admin = pieces.FindAll(one => one.Admin); foreach (Launcher_ one in pieces) if (!one.Admin) try { Set(one, on, false); } catch (Exception fault) { errors[one.Id] = fault.Message; }
        if (admin.Count > 0)
        {
            string[] answers = null; try { Hashtable said = Raised.Send(folder, "lanzador", admin.ConvertAll(one => { Hashtable order = one.Save(); order["Encender"] = on; return (object)order; }).ToArray(), point); answers = Array.ConvertAll(Data.Many(said["Errores"]), one => one as string ?? ""); Point = said["Punto"] as string ?? ""; } catch (Exception) { }
            for (int i = 0; i < admin.Count; i++) if (answers == null || i >= answers.Length) errors[admin[i].Id] = "hacía falta el permiso de Windows"; else if (answers[i].Length > 0) errors[admin[i].Id] = answers[i];
        }
        return errors;
    }
    // Cierra lo que quedó abierto, salvo que tenga una ventana a la vista: ahí puede haber algo sin guardar. Devuelve lo que sigue abierto.
    private static List<string> Stop(List<string> files)
    {
        HashSet<string> visible = Sleeper.Visible(); var open = new List<string>(); foreach (Process one in Process.GetProcesses()) using (one) { string path = null; try { path = GameBooster.PathOf(one.Id); if (string.IsNullOrEmpty(path) || !files.Exists(x => Programs.Same(x, path)) || Programs.OfWindows(path)) continue; if (visible.Contains(one.ProcessName)) { open.Add(path); continue; } one.Kill(); one.WaitForExit(3000); } catch (Exception) { if (path != null) open.Add(path); } } return open;
    }

    // Apaga los elegidos y anota cómo estaba cada pieza antes de tocarla.
    public List<OffResult> TurnOff(List<Removable> programs, Action<string> says)
    {
        var results = new List<OffResult>(); if (programs.Count == 0) return results; int admin = programs.FindAll(one => one.Admin).Count; if (says != null) says(admin > 0 ? "Esperando el permiso de Windows…" : "Apagando lo que elegiste…"); List<OffProgram> saved = Off(); Point = ""; var pieces = new List<Launcher_>(); foreach (Removable one in programs) pieces.AddRange(one.Pieces); Dictionary<string, string> errors = Writer(pieces, false, SystemPoint.NameFor(folder, admin));
        foreach (Removable program in programs)
        {
            List<Launcher_> done = program.Pieces.FindAll(one => !errors.ContainsKey(one.Id)); Launcher_ failed = program.Pieces.Find(one => errors.ContainsKey(one.Id)); var files = new List<string>(); foreach (Launcher_ one in program.Pieces) if (!one.Windows && one.Program.Length > 0) files.Add(one.Program); bool open = done.Count > 0 && failed == null && Stopper(files).Count > 0;
            if (done.Count > 0)
            {
                // Si volvió con otro número, la pieza nueva reemplaza a la anotada.
                OffProgram old = saved.Find(one => Programs.Same(one.Id, program.Id)); var made = new OffProgram { Id = program.Id, Name = program.Name, Cost = program.Cost, Date = DateTime.Now.ToString("o") }; if (old != null) { made.Pieces.AddRange(old.Pieces.FindAll(one => !done.Exists(x => x.Mark == one.Mark))); saved.Remove(old); } made.Pieces.AddRange(done); saved.Add(made); Records.Log(folder, "Proceso quitado", program.Name, program.Bytes, program.How);
            }
            results.Add(new OffResult { Name = program.Name, Why = failed == null ? "" : errors[failed.Id], Open = open, Bytes = open || failed != null ? 0 : program.Bytes, Point = Point });
        }
        Save(saved); return results;
    }
    // Deja cada pieza como estaba. Lo que ya no existe se olvida.
    public List<OffResult> TurnOn(ICollection<string> ids, Action<string> says)
    {
        List<OffProgram> saved = Off(), chosen = saved.FindAll(one => ids.Contains(one.Id)); var results = new List<OffResult>(); if (chosen.Count == 0) return results; if (says != null) says("Volviendo a activar lo que elegiste…"); var pieces = new List<Launcher_>(); foreach (OffProgram one in chosen) pieces.AddRange(one.Pieces); Dictionary<string, string> errors = Writer(pieces, true, "");
        foreach (OffProgram program in chosen) { string why; program.Pieces = program.Pieces.FindAll(one => errors.TryGetValue(one.Id, out why) && why.IndexOf("ya no está", StringComparison.OrdinalIgnoreCase) < 0); if (program.Pieces.Count == 0) Records.Log(folder, "Proceso reactivado", program.Name, 0, ""); results.Add(new OffResult { Name = program.Name, Why = program.Pieces.Count == 0 ? "" : errors[program.Pieces[0].Id] }); }
        Save(saved); return results;
    }

    // Algunos programas se vuelven a anotar al actualizarse. Lo que no pide permiso se apaga de nuevo; lo demás se avisa, una vez por día. Nunca abre solo un pedido de permiso.
    public OffWatch Watch(List<Launcher_> all)
    {
        List<OffProgram> saved = Off(); if (saved.Count == 0) return null; var on = new Dictionary<string, Launcher_>(); foreach (Launcher_ one in all ?? Find(new List<AppInfo>())) if (one.On) on[one.Mark] = one; var made = new OffWatch(); string today = DateTime.Now.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
        foreach (OffProgram program in saved)
        {
            var back = new List<Launcher_>(); Launcher_ found; foreach (Launcher_ one in program.Pieces) if (on.TryGetValue(one.Mark, out found)) back.Add(found); program.Back = false;
            // Si lo encendiste en el Administrador de tareas, se respeta: ese ya no se vigila.
            List<Launcher_> chosen = back.FindAll(one => one.Kind != "Servicio" && one.Kind != "Tarea" && Chosen(one)); if (chosen.Count > 0) { program.Pieces.RemoveAll(one => chosen.Exists(x => x.Mark == one.Mark)); back.RemoveAll(one => chosen.Contains(one)); }
            if (back.Count == 0) continue; List<Launcher_> free = back.FindAll(one => !one.Admin); bool failed = free.Count > 0 && Writer(free, false, "").Count > 0;
            if (free.Count < back.Count || failed) { program.Back = true; if (program.Notice != today) { program.Notice = today; made.Waiting.Add(program.Name); } } else { made.Again.Add(program.Name); Records.Log(folder, "Proceso quitado", program.Name, 0, "se había vuelto a activar solo"); }
        }
        Save(saved); return made;
    }
}

// ---------------------------------------------------------------- Aligerar la PC, midiendo
// Una pasada: mide, duerme lo que no se usa, les pide memoria a los que más tienen, y vuelve a medir. Repite mientras se note, tres veces como mucho.
public sealed class LightResult
{
    public SleepAI.Weight Before, After; public int Slept, Rounds; public List<ClosedProgram> Closed = new List<ClosedProgram>();
    public long Freed { get { return Math.Max(0, After.Free - Before.Free); } } public double Cpu { get { return Math.Max(0, Before.Cpu - After.Cpu); } }
    // Menos que esto no se nota: puede ser cualquier otra cosa que cambió en esos segundos.
    public bool Noticed { get { return Freed >= 52428800 || Cpu >= 1; } }
    public string Say() { if (!Noticed) return "Tu PC ya estaba liviana: no había mucho más para sacar."; string memory = Freed >= 52428800 ? "liberé " + Data.Size(Freed) + " de memoria" : "", cpu = Cpu >= 1 ? "bajé el procesador de " + Before.Cpu.ToString("0.0") + " a " + After.Cpu.ToString("0.0") + " %" : "", both = memory + (memory.Length > 0 && cpu.Length > 0 ? " y " : "") + cpu; return both.Substring(0, 1).ToUpper() + both.Substring(1) + "."; }
}
public sealed class Lighter
{
    private readonly string folder; public const int Most = 3;
    // Para probar sin tocar ningún programa.
    public Func<SleepAI.Weight> Weigh; public Func<int, int, int> Sweep = Sleeper.Sweep; public Func<int> Close = () => Sleeper.CloseUnused(Sleeper.CloseDays, 0); public Action<int> Pause = System.Threading.Thread.Sleep;
    public Lighter(string folder) { this.folder = folder; Weigh = () => SleepAI.Total(SleepAI.Report(folder, ProcessBoard.Measure(2000, false))); }
    // asked: lo pidió la persona, así que se hace todo ya. Si no, con la calma de siempre: espera cinco minutos sin uso y saca memoria solo hasta tener margen.
    public LightResult Run(bool asked, bool close, Action<string> says)
    {
        Action<string> tell = says ?? (text => { }); tell("Midiendo cómo está la PC…"); var made = new LightResult { Before = Weigh() }; SleepAI.Weight last = made.Before;
        while (made.Rounds < Most)
        {
            made.Rounds++; tell(made.Rounds == 1 ? "Durmiendo lo que no usás…" : "Todavía se puede un poco más…"); made.Slept += Sweep(asked ? 0 : 5, asked ? 100 : 40); if (close && made.Rounds == 1) Close();
            tell("Midiendo la diferencia…"); Pause(2000); made.After = Weigh(); bool better = made.After.Free - last.Free >= 52428800 || last.Cpu - made.After.Cpu >= 1; last = made.After; if (!better) break;
        }
        string[] gone = close ? Sleeper.TakeClosed() : new string[0]; List<string> again; if (gone.Length > 0) made.Closed = new Memory_(folder).Closed(gone, DateTime.Now, out again);
        // Queda anotado: así se ve con los días si alcanza o si hace falta otra cosa.
        new Memory_(folder).Change(all => { var list = new List<object>(); foreach (object one in Data.Many(all["Aligeradas"])) if (one != null) list.Add(one); list.Add(new Hashtable { { "Fecha", DateTime.Now.ToString("o") }, { "Sola", !asked }, { "Liberada", made.Freed }, { "Cpu", Math.Round(made.Cpu, 1) }, { "Durmieron", made.Slept } }); if (list.Count > 30) list.RemoveRange(0, list.Count - 30); all["Aligeradas"] = list.ToArray(); });
        return made;
    }
}
