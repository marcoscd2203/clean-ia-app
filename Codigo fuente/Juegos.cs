// Los juegos: cuáles son, el modo juego, la memoria de la placa de video, cómo anduvo cada partida y qué corregir, la medición de FPS, los requisitos de Steam y el ping por región.
using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Net;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using Microsoft.Win32;

// ---------------------------------------------------------------- Cuáles son

// Cómo se juega a uno en particular. Se suma a «Cerrar al jugar», que vale para todos.
public sealed class GameProfile
{
    public List<string> Close = new List<string>(), Leave = new List<string>(); public bool Plan = true, Own, Hard, Screen; public string Fans = "", Panel = "";
    // Sin ruta (una partida guardada a medias), lo mismo que los demás juegos.
    public static GameProfile Read(Hashtable settings, string path)
    {
        var made = new GameProfile(); var all = settings["PerfilesJuego"] as Hashtable; var saved = all == null || string.IsNullOrEmpty(path) ? null : all[Games.FolderOf(path).ToLowerInvariant()] as Hashtable; if (saved == null) return made;
        made.Own = true; made.Close = Memory_.Texts(saved, "Cerrar"); made.Leave = Memory_.Texts(saved, "Dejar"); made.Plan = !(saved["Plan"] is bool) || (bool)saved["Plan"]; made.Hard = Read_.Yes(saved["Fuerte"]); made.Screen = Read_.Yes(saved["Pantalla"]);
        string fans = Read_.Text(saved["Vent"]), panel = Read_.Text(saved["Metricas"]); if (Regex.IsMatch(fans, @"^p\d{2,3}$")) made.Fans = fans; if (panel == "fps" || panel == "todas" || panel == "no") made.Panel = panel; return made;
    }
    // Igual que los demás juegos: no hace falta guardar nada.
    public void Save(string folder, string path)
    {
        string key = Games.FolderOf(path).ToLowerInvariant(); bool usual = Close.Count == 0 && Leave.Count == 0 && Plan && !Hard && !Screen && Fans.Length == 0 && Panel.Length == 0;
        Data.Update(Options.Place(folder), old =>
        {
            Hashtable all = old as Hashtable ?? new Hashtable(StringComparer.CurrentCultureIgnoreCase); var some = all["PerfilesJuego"] as Hashtable ?? new Hashtable(StringComparer.CurrentCultureIgnoreCase); all["PerfilesJuego"] = some;
            if (usual) some.Remove(key); else some[key] = new Hashtable { { "Cerrar", Close.ToArray() }, { "Dejar", Leave.ToArray() }, { "Plan", Plan }, { "Fuerte", Hard }, { "Pantalla", Screen }, { "Vent", Fans }, { "Metricas", Panel } }; return all;
        });
    }
}

public sealed class GameRow { public string Name = "", Path = "", From = "", Folder = ""; public DateTime? Last; public int Minutes; public bool On, Hidden; }
public sealed class CloseChoice { public string Process = "", Name = ""; public long Bytes; public bool Chosen; }

public static class Games
{
    public const string Folders = @"\\steamapps\\common\\[^\\]+\\|\\XboxGames\\[^\\]+\\|\\Epic Games\\(?!Launcher\\)[^\\]+\\|\\GOG Games\\[^\\]+\\|\\GOG Galaxy\\Games\\[^\\]+\\|\\Riot Games\\(?!Riot Client\\)[^\\]+\\|\\(EA|Origin) Games\\[^\\]+\\|\\Ubisoft Game Launcher\\games\\[^\\]+\\";
    private static readonly string windows = Environment.GetFolderPath(Environment.SpecialFolder.Windows).TrimEnd('\\') + "\\";
    public static string Log(string folder) { return Path.Combine(folder, "partidas.json"); }

    // Los que Windows ya reconoció.
    public static List<string> Known()
    {
        var found = new List<string>(); using (RegistryKey root = Registry.CurrentUser.OpenSubKey(@"System\GameConfigStore\Children")) if (root != null) foreach (string id in root.GetSubKeyNames()) using (RegistryKey key = root.OpenSubKey(id)) { string path = key == null ? "" : Convert.ToString(key.GetValue("MatchedExeFullPath")); if (Regex.IsMatch(path, @"^[A-Za-z]:\\")) found.Add(path); } return found;
    }
    // Lo que pertenece al juego: su carpeta en la tienda, o la del programa.
    public static string FolderOf(string path) { Match m = Regex.Match(path, "^(.*?(" + Folders + "))", RegexOptions.IgnoreCase); return m.Success ? m.Groups[1].Value : (Path.GetDirectoryName(path) ?? "").TrimEnd('\\') + "\\"; }
    private static bool In(List<string> some, string one) { return some.Exists(x => Programs.Same(x, one)); }
    private static bool NotGame(string path) { return Programs.Like(Path.GetFileNameWithoutExtension(path), Programs.NotGames); }
    // Lo que dijo la persona manda sobre todo lo demás.
    public static bool Is(string path, bool full, Hashtable settings, List<string> known)
    {
        if (!Regex.IsMatch(path ?? "", @"^[A-Za-z]:\\")) return false;
        foreach (string no in Memory_.Texts(settings, "JuegosNo")) if (Programs.Same(path, no) || path.StartsWith(no.TrimEnd('\\') + "\\", StringComparison.OrdinalIgnoreCase)) return false;
        if (In(Memory_.Texts(settings, "JuegosOcultos"), FolderOf(path))) return false; if (In(Memory_.Texts(settings, "JuegosSi"), path)) return true;
        if (NotGame(path) || path.StartsWith(windows, StringComparison.OrdinalIgnoreCase)) return false; return Programs.Like(path, Folders) || In(known, path) || full;
    }
    public static string NameOf(string path)
    {
        Match m = Regex.Match(path, @"\\(?:steamapps\\common|XboxGames|Epic Games|GOG Games)\\([^\\]+)\\", RegexOptions.IgnoreCase); if (m.Success) return m.Groups[1].Value; string title = Programs.Title(path, "");
        return title.Length > 0 && !Programs.Like(title, "bootstrap|unreal|unity|launcher") ? title : Path.GetFileNameWithoutExtension(path);
    }
    public static Hashtable Entry(string folder, string path) { return Data.Read(Log(folder))[FolderOf(path).ToLowerInvariant()] as Hashtable; }

    // Los de Steam salen de las aplicaciones; el resto, de lo que Windows reconoció, lo que se jugó con la app y lo agregado a mano. Los que quitaste no salen, salvo con all.
    public static List<GameRow> List(string folder, IEnumerable<AppInfo> apps, bool all)
    {
        Hashtable settings = Options.Read(folder), log = Data.Read(Log(folder)); List<string> mine = Memory_.Texts(settings, "JuegosSi"), no = Memory_.Texts(settings, "JuegosNo"), hidden = Memory_.Texts(settings, "JuegosOcultos"); var found = new List<GameRow>();
        foreach (AppInfo one in apps)
        {
            if (string.IsNullOrEmpty(one.SteamId) || string.IsNullOrEmpty(one.Folder) || Programs.Like(one.Name, "^(Steamworks|Steam Linux|Proton|Wallpaper Engine)")) continue; string place = one.Folder.TrimEnd('\\') + "\\", key = place.ToLowerInvariant();
            GameRow row = found.Find(x => x.Folder == key); if (row == null) found.Add(row = new GameRow { Folder = key }); row.Name = one.Name; row.Path = place; row.From = "Steam"; row.Last = one.LastUse;
        }
        var paths = new List<string>(Known()); paths.AddRange(mine); foreach (object one in log.Values) if (one is Hashtable) paths.Add(Read_.Text(((Hashtable)one)["Ruta"]));
        foreach (string path in paths)
        {
            if (path.Length == 0 || !File.Exists(path)) continue; string place = FolderOf(path), key = place.ToLowerInvariant(); bool own = In(mine, path); if (found.Exists(x => x.Folder == key) || (!own && NotGame(path))) continue;
            found.Add(new GameRow { Folder = key, Name = NameOf(path), Path = Programs.Like(path, Folders) ? place : path, From = own ? "Lo agregaste vos" : Programs.Like(path, @"\\steamapps\\") ? "Steam" : Programs.Like(path, @"\\XboxGames\\") ? "Xbox" : Programs.Like(path, @"\\Epic Games\\") ? "Epic Games" : "Lo reconoció Windows" });
        }
        foreach (GameRow one in found)
        {
            one.Hidden = In(hidden, one.Folder); one.On = !no.Exists(x => Programs.Same(x.TrimEnd('\\'), one.Path.TrimEnd('\\'))); var played = log[one.Folder] as Hashtable; if (played == null) continue;
            one.Minutes = Read_.Int(played["Minutos"]); DateTime when = Read_.When(played["Ultima"]); if (!one.Last.HasValue || when > one.Last.Value) one.Last = when;
        }
        return all ? found : found.FindAll(one => !one.Hidden);
    }
    private static void Change(string folder, Action<Hashtable> with) { Data.Update(Options.Place(folder), old => { Hashtable all = old as Hashtable ?? new Hashtable(StringComparer.CurrentCultureIgnoreCase); with(all); return all; }); }
    // Se guarda la carpeta, no el programa: así no vuelve con otro nombre. No toca el juego, sus horas ni lo que estaba marcado.
    public static void Hide(string folder, string game, bool hide) { Change(folder, all => { List<string> list = Memory_.Texts(all, "JuegosOcultos").FindAll(one => !Programs.Same(one, game)); if (hide) list.Add(game.ToLowerInvariant()); all["JuegosOcultos"] = list.ToArray(); }); }
    public static void Mark(string folder, string path, bool on) { path = path.TrimEnd('\\'); Change(folder, all => { List<string> list = Memory_.Texts(all, "JuegosNo").FindAll(one => !Programs.Same(one.TrimEnd('\\'), path)); if (!on) list.Add(path); all["JuegosNo"] = list.ToArray(); }); }
    public static void Add(string folder, string exe)
    {
        Change(folder, all => { List<string> mine = Memory_.Texts(all, "JuegosSi"); if (!In(mine, exe)) mine.Add(exe); all["JuegosSi"] = mine.ToArray(); all["JuegosNo"] = Memory_.Texts(all, "JuegosNo").FindAll(one => !Programs.Same(one.TrimEnd('\\'), exe)).ToArray(); all["JuegosOcultos"] = Memory_.Texts(all, "JuegosOcultos").FindAll(one => !Programs.Same(one, FolderOf(exe))).ToArray(); });
    }

    // Programas abiertos con ventana que se podrían cerrar antes de jugar, del que más memoria usa al que menos.
    public static List<CloseChoice> ToClose(Hashtable settings)
    {
        List<string> chosen = Memory_.Texts(settings, "CerrarAlJugar"); var groups = new Dictionary<string, CloseChoice>(StringComparer.OrdinalIgnoreCase); Process[] all = Process.GetProcesses(); var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (Process one in all) try { if (one.MainWindowHandle != IntPtr.Zero) seen.Add(one.ProcessName); } catch (Exception) { }
        foreach (Process one in all) using (one) try
                {
                    string name = one.ProcessName; if (!seen.Contains(name)) continue; string path = GameBooster.PathOf(one.Id); if (Programs.Like(name, Programs.Helpers) || !Programs.CanQuiet(name, path, @"?:\")) continue;
                    CloseChoice group; if (!groups.TryGetValue(name, out group)) groups[name] = group = new CloseChoice { Process = name, Name = Programs.Title(path, name), Chosen = In(chosen, name) }; group.Bytes += one.PrivateMemorySize64;
                }
                catch (Exception) { }
        foreach (string name in chosen) if (!groups.ContainsKey(name)) groups[name] = new CloseChoice { Process = name, Name = name, Chosen = true }; return groups.Values.OrderByDescending(one => one.Bytes).ToList();
    }

    // Ajustes de Windows con efecto en los juegos. Solo los que le sacan trabajo a la PC mientras jugás, sin bajar la seguridad.
    public static readonly string[] Tweaks = { "modo-juego", "grabacion", "gpu", "juegos-ventana", "multimedia", "apps-fondo", "entrega", "edge", "compatibilidad" };
    public static List<TweakState> Missing(string folder) { return Missing(new Tweaker(folder).States(null, Tweaks), Options.Read(folder), SystemFacts.Edge()); }
    public static List<TweakState> Missing(List<TweakState> all, Hashtable settings, bool edgeMain)
    {
        bool edge = edgeMain && Memory_.Texts(settings, "Usos").Contains("internet"); var found = new List<TweakState>(); foreach (string id in Tweaks) if (!(id == "edge" && edge)) found.AddRange(all.FindAll(one => one.Id == id && one.State != "Bien")); return found;
    }

    // Con qué placa se abre un programa. Lo demás que Windows guarda en el mismo renglón se respeta.
    private const string gpuKey = @"Software\Microsoft\DirectX\UserGpuPreferences";
    public static int Gpu(string path) { using (RegistryKey key = Registry.CurrentUser.OpenSubKey(gpuKey)) { Match m = Regex.Match(key == null ? "" : Convert.ToString(key.GetValue(path)), "GpuPreference=([12]);"); return m.Success ? int.Parse(m.Groups[1].Value) : 0; } }
    public static void SetGpu(string path, int choice)
    {
        if (choice < 0 || choice > 2 || Gpu(path) == choice) return;
        using (RegistryKey key = Registry.CurrentUser.CreateSubKey(gpuKey)) { string rest = Regex.Replace(Convert.ToString(key.GetValue(path)), @"GpuPreference=\d+;", ""); if (choice > 0) rest = "GpuPreference=" + choice + ";" + rest; if (rest.Length > 0) key.SetValue(path, rest, RegistryValueKind.String); else key.DeleteValue(path, false); }
    }
    // Solo tiene sentido elegir si hay dos placas de verdad.
    public static bool TwoCards() { return Read_.Ask("SELECT PNPDeviceID FROM Win32_VideoController", "PNPDeviceID").Count(one => Programs.Like(Read_.Text(one["PNPDeviceID"]), "VEN_(10DE|1002|8086)")) >= 2; }
}

// ---------------------------------------------------------------- La memoria de la placa de video

public sealed class VideoHog { public int Id; public string Process = "", Name = ""; public long Bytes; }
public sealed class VideoAnswer { public Programs.Model Model; public long Total, Freed; public List<VideoHog> Left = new List<VideoHog>(); }
public sealed class IdleModel { public int Id; public string Name = ""; public double Seconds; public string Born = ""; }
// Cuando no alcanza, el juego manda texturas a la memoria común y da tirones. Un programa de IA puede dejar cargado un modelo de varios GB aunque no esté haciendo nada.
public static class VideoRoom
{
    private static long Least(long total) { return Math.Max(400L << 20, (long)(0.06 * total)); }
    public static List<VideoHog> Hogs(string game, Dictionary<int, long> use, long total)
    {
        var found = new List<VideoHog>(); int me = Process.GetCurrentProcess().Id;
        foreach (KeyValuePair<int, long> one in use.OrderByDescending(x => x.Value)) { if (one.Value < Least(total) || one.Key == me) continue; string path = GameBooster.FileOf(one.Key); if (string.IsNullOrEmpty(path)) continue; string name = Path.GetFileNameWithoutExtension(path); if (Programs.CanQuiet(name, path, game)) found.Add(new VideoHog { Id = one.Key, Process = name, Name = Programs.HogName(name, path), Bytes = one.Value }); }
        return found;
    }
    internal static string Ask(int port, string path, string body)
    {
        var request = (HttpWebRequest)WebRequest.Create("http://127.0.0.1:" + port + path); request.Proxy = null; request.Timeout = request.ReadWriteTimeout = 2500;
        if (body.Length > 0) { byte[] bytes = Encoding.UTF8.GetBytes(body); request.Method = "POST"; request.ContentType = "application/json"; request.ContentLength = bytes.Length; using (Stream stream = request.GetRequestStream()) stream.Write(bytes, 0, bytes.Length); }
        using (WebResponse answer = request.GetResponse()) using (var reader = new StreamReader(answer.GetResponseStream())) return reader.ReadToEnd();
    }
    // Le pide a ComfyUI o a Ollama que saquen el modelo de la placa, con su propio pedido para eso. El programa sigue abierto y lo carga de nuevo cuando haga falta. Si está trabajando no se toca.
    public static bool Release(int id, string name, int[] ports = null)
    {
        var all = new List<int>(ports ?? GameBooster.Ports(id));
        if (Programs.Like(name, "^ollama"))
        {
            // El que atiende es otro proceso del mismo programa.
            foreach (Process one in Process.GetProcessesByName("ollama")) using (one) foreach (int port in GameBooster.Ports(one.Id)) if (!all.Contains(port)) all.Add(port);
            foreach (int port in all)
            {
                List<string> models; try { models = Read_.Tables(((Hashtable)Data.Parse(Ask(port, "/api/ps", "")))["models"]).ConvertAll(x => Read_.Text(x["name"])).FindAll(x => x.Length > 0); } catch (Exception) { continue; }
                foreach (string model in models) Ask(port, "/api/generate", Data.Write(new Hashtable { { "model", model }, { "keep_alive", 0 } })); return models.Count > 0;
            }
            return false;
        }
        foreach (int port in all)
        {
            Hashtable queue; try { queue = Data.Parse(Ask(port, "/queue", "")) as Hashtable; } catch (Exception) { continue; } if (queue == null || !queue.ContainsKey("queue_running") || !queue.ContainsKey("queue_pending")) continue;
            if (Data.Many(queue["queue_running"]).Length + Data.Many(queue["queue_pending"]).Length > 0) return false; try { Ask(port, "/free", "{\"unload_models\":true,\"free_memory\":true}"); return true; } catch (Exception) { return false; }
        }
        return false;
    }
    public sealed class Seen { public double Seconds; public DateTime Since; }
    public static List<IdleModel> Models()
    {
        var found = new List<IdleModel>(); foreach (Process one in Process.GetProcesses()) using (one) try { if (Programs.Like(one.ProcessName, "^(python|ollama)") && one.PrivateMemorySize64 >= 1500L << 20) found.Add(new IdleModel { Id = one.Id, Name = one.ProcessName, Seconds = one.TotalProcessorTime.TotalSeconds, Born = GameBooster.BornAt(one.Id).ToString() }); } catch (Exception) { } return found;
    }
    // Programas de IA con mucha memoria que no trabajan hace al menos veinte minutos. seen guarda, entre una vuelta y otra, cuánto procesador llevaban usado.
    public static List<IdleModel> Idle(Dictionary<string, Seen> seen, DateTime now, List<IdleModel> all)
    {
        var alive = new HashSet<string>(); var found = new List<IdleModel>();
        foreach (IdleModel one in all)
        {
            string key = one.Id + "|" + one.Born; alive.Add(key); Seen was; // Más de dos segundos de procesador entre una vuelta y otra: está haciendo algo.
            if (!seen.TryGetValue(key, out was) || one.Seconds - was.Seconds > 2) { seen[key] = new Seen { Seconds = one.Seconds, Since = now }; continue; } was.Seconds = one.Seconds; if ((now - was.Since).TotalMinutes >= 20) found.Add(one);
        }
        foreach (string key in seen.Keys.ToArray()) if (!alive.Contains(key)) seen.Remove(key); return found;
    }
    // Al empezar la partida: cuánto se liberó y quiénes siguen ocupándola.
    public static VideoAnswer Clear(string game, List<string> leave)
    {
        List<Programs.Running> tree = Programs.Tree(); string[] family = Programs.ModelFamily(tree); long total = CardFacts.MemoryOf(""); Dictionary<int, long> use = GameBooster.VideoUse(); var made = new VideoAnswer { Total = total, Model = Programs.ModelApp(tree, use) };
        List<VideoHog> hogs = Hogs(game, use, total).FindAll(one => !leave.Exists(x => Programs.Same(x, one.Process))), asked = hogs.FindAll(one => { try { return Release(one.Id, one.Process); } catch (Exception) { return false; } });
        if (asked.Count > 0) { Thread.Sleep(2500); use = GameBooster.VideoUse(); foreach (VideoHog one in asked) { long now; use.TryGetValue(one.Id, out now); made.Freed += Math.Max(0, one.Bytes - now); one.Bytes = now; } }
        made.Left = hogs.FindAll(one => !Programs.Like(one.Process, Programs.ModelPrograms) && !Array.Exists(family, x => Programs.Same(x, one.Process)) && one.Bytes >= Least(total)); if (made.Left.Count > 3) made.Left.RemoveRange(3, made.Left.Count - 3); return made;
    }
}

// ---------------------------------------------------------------- El modo juego

public sealed class GameState
{
    public int Id, Quieted, Closed, Cores, Hz, Services; public string Path = "", Name = ""; public bool Plan, Demanding, Own, Hard, Mode, Resting; public double Before, After; public long Freed, VideoFreed; public Programs.Model Model; public List<Programs.Model> Video = new List<Programs.Model>();
    // Qué se hizo y cuánto sirvió, con lo medido en esta partida.
    public string Say()
    {
        if (Resting) return "Medí este juego y con el modo juego andaba peor, así que lo dejo como está: no freno nada."; string text = "Frené " + Quieted + (Quieted == 1 ? " programa" : " programas"); if (Before >= 1 && After < Before) text += ": usaban " + Before.ToString("0.#") + " % del procesador y ahora " + After.ToString("0.#") + " %"; text += ".";
        if (Closed > 0) text += " Cerré " + Closed + "."; if (Cores > 0) text += " Trabajan en núcleos aparte."; if (Freed >= 100L << 20) text += " Liberé " + Data.Size(Freed) + " de memoria."; if (VideoFreed >= 100L << 20) text += " Liberé " + Data.Size(VideoFreed) + " de la memoria de la placa de video.";
        if (Model != null) text += " " + Programs.ModelWarning(Model); if (Video.Count > 0) text += " " + Video[0].Name + " ocupa " + Data.Size(Video[0].Bytes) + " de la memoria de la placa: si lo cerrás, el juego anda mejor."; if (Plan || Mode) text += " Windows va a Alto rendimiento."; if (Hz > 0) text += " El monitor va a " + Hz + " Hz.";
        if (Hard) text += " Aprieto al máximo, como elegiste para este juego."; else if (Demanding) text += " Este juego venía lento, así que aprieto al máximo."; return text + " Al salir vuelve todo a como estaba.";
    }
}
public sealed class GameEnd { public string Name = "", Path = ""; public int Minutes; }

// Mientras hay un juego abierto, los demás programas pasan a segundo plano para Windows: menos procesador, menos energía y su memoria es la primera que se cede.
// No cierra nada ni toca el proceso del juego: un antitrampas podría tomarlo a mal, y con frenar al resto alcanza.
public sealed class GameMode
{
    private const string Balanced = "381b4222-f694-41f0-9685-ff5bb260df2e", Saver = "a1841308-3541-4fab-bc81-f71556f20b4a", High = "8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c", Best = "ded574b5-45a0-4f42-8737-46345c09c238";
    // Usan disco y procesador y un juego no los necesita: el índice del buscador, la carga anticipada y el envío de datos de uso. Se paran solo durante la partida y no se cambia cómo arrancan. Defender, el sonido, la red y las actualizaciones no se tocan.
    public static readonly string[] Services = { "WSearch", "SysMain", "DiagTrack" };
    private readonly string folder, file;
    public Func<string, string> Get = kind => WindowsValue.Get(new TweakValue { Kind = kind }, "").Data; public Action<string, string> Set = (kind, data) => WindowsValue.Set(new TweakValue { Kind = kind, Data = data }, "");
    public Func<string, string, string, bool> CanQuiet = Programs.CanQuiet; public Func<bool> Battery = OnBattery, Asks = Raised.Prompts, HasHigh = () => PcProfile.Read().Plans.ContainsKey(High); public bool Touch = true;
    public GameMode(string folder) { this.folder = folder; file = Path.Combine(folder, "juego.json"); }

    public static bool OnBattery() { return Read_.Ask("SELECT BatteryStatus FROM Win32_Battery", "BatteryStatus").Exists(one => WinQuery.Long(one["BatteryStatus"]) == 1); }
    // También corre con permiso de administrador (ver Raised).
    internal static void Service(string name, bool stop)
    {
        if (Array.IndexOf(Services, name) < 0) throw new InvalidOperationException("Servicio no permitido."); int code = AppRules.Launch("net.exe", (stop ? "stop " : "start ") + name + (stop ? " /y" : "")); if (code != 0) throw new InvalidOperationException("Windows no pudo (código " + code + ").");
    }
    private void Switch(List<string> names, bool stop)
    {
        if (!Touch || names.Count == 0 || Asks()) return; int index = 0; try { Raised.Ask(folder, "juego-servicios", names.ConvertAll<object>(one => new Hashtable { { "Indice", index++ }, { "Servicio", one }, { "Parar", stop } }).ToArray()); } catch (Exception) { }
    }
    private Hashtable Saved() { Hashtable all = Data.Read(file); return all.Count == 0 ? null : all; }
    private void Save(Hashtable state) { Data.Update(file, old => state); }
    // Cuánto procesador usan entre todos, en % de la PC, durante unos segundos.
    private static double Measure(List<int> ids)
    {
        List<double> start = ids.ConvertAll(GameBooster.Spent); Stopwatch clock = Stopwatch.StartNew(); Thread.Sleep(2000); double spent = 0; for (int i = 0; i < ids.Count; i++) spent += Math.Max(0, GameBooster.Spent(ids[i]) - start[i]); return Math.Round(100 * spent / clock.Elapsed.TotalSeconds / Environment.ProcessorCount, 1);
    }
    private static bool SameOne(Hashtable entry) { return GameBooster.BornAt(Read_.Int(entry["Id"])).ToString() == Read_.Text(entry["Inicio"]); }
    // Con la memoria casi llena, el juego espera al disco. Se saca lo que los frenados no están usando.
    public static long Trim(List<Hashtable> entries, int load, int from)
    {
        if (load < from) return 0; long before = GameBooster.FreeMemory(); bool any = false;
        foreach (Hashtable one in entries)
        {
            // Otra vez, recién a los veinte minutos: repetirlo seguido haría trabajar al disco.
            string when = Read_.Text(one["VaciadoEn"]); if ((Read_.Yes(one["Vaciado"]) && (when.Length == 0 || (DateTime.Now - Read_.When(when)).TotalMinutes < 20)) || !SameOne(one)) continue; if (GameBooster.Trim(Read_.Int(one["Id"]))) { one["Vaciado"] = true; one["VaciadoEn"] = DateTime.Now.ToString("o"); any = true; }
        }
        return any ? Math.Max(0, GameBooster.FreeMemory() - before) : 0;
    }
    // El monitor donde está el juego. Sin ventana todavía, ninguno: se prueba en la vuelta siguiente.
    private static string ScreenOf(int id) { try { using (Process one = Process.GetProcessById(id)) if (one.MainWindowHandle != IntPtr.Zero) return System.Windows.Forms.Screen.FromHandle(one.MainWindowHandle).DeviceName; } catch (Exception) { } return ""; }

    // También sirve para repasar durante la partida: suma lo que se abrió después y no repite lo ya hecho.
    // bare: lo básico, mientras se espera para medir. test: todo menos cerrar programas, que después no se podrían volver a abrir. hard: el juego va lento, así que lo demás trabaja solo con lo que sobra.
    public GameState Start(int id, string path, bool bare = false, bool hard = false, bool test = false)
    {
        // Un perfil de otra actividad se saca antes: si no, lo que puso quedaría anotado como lo tuyo.
        new Profiles(folder).Stop();
        Hashtable settings = Options.Read(folder); GameProfile own = GameProfile.Read(settings, path); Hashtable state = Saved(); if (state != null && Read_.Int(state["Id"]) != id) { Stop(); state = null; }
        // Donde la medición dio peor no se toca nada. La partida se sigue igual, para el historial y las métricas.
        bool rest = !bare && !test && FpsBook.Worse(folder, Games.NameOf(path)); if (state != null && Read_.Yes(state["Descansa"]) != rest) { Stop(); state = null; }
        if (rest)
        {
            if (state == null) { state = new Hashtable(StringComparer.CurrentCultureIgnoreCase) { { "Id", id }, { "Ruta", path }, { "Nombre", Games.NameOf(path) }, { "Desde", DateTime.Now.ToString("o") }, { "Plan", "" }, { "PlanPuesto", "" }, { "Procesos", new object[0] }, { "Descansa", true } }; Save(state); } return Sum(state, own);
        }
        if (state == null)
        {
            string active = Get("Plan"); state = new Hashtable(StringComparer.CurrentCultureIgnoreCase) { { "Id", id }, { "Ruta", path }, { "Nombre", Games.NameOf(path) }, { "Desde", DateTime.Now.ToString("o") }, { "Plan", active }, { "PlanPuesto", "" }, { "Procesos", new object[0] } };
            // El plan propio o el de máximo rendimiento se respeta. A batería no se toca.
            if (own.Plan && (active == Balanced || active == Saver) && HasHigh() && !Battery()) state["PlanPuesto"] = High;
            // Se anota antes de cambiar: si la app se corta, al abrirla de nuevo lo deja como estaba.
            Save(state); if (Read_.Text(state["PlanPuesto"]).Length > 0) { try { Set("Plan", High); } catch (Exception) { state["PlanPuesto"] = ""; } }
            // Muchas portátiles traen un solo plan: ahí lo que manda es el «Modo de energía» de Windows.
            else if (own.Plan && active == Balanced && !Battery()) { string mode = Get("Energia"); if (!string.IsNullOrEmpty(mode) && mode != Best) { state["Modo"] = mode; state["ModoPuesto"] = Best; Save(state); try { Set("Energia", Best); } catch (Exception) { state["ModoPuesto"] = ""; } } }
        }
        if (own.Screen && Read_.Text(state["Pantalla"]).Length == 0 && !Battery() && !Presence.OwnsScreen())
        {
            // También se anota antes: así se sabe a cuántos Hz estaba.
            string screen = ScreenOf(id); if (screen.Length > 0) { state["Pantalla"] = screen; state["Hz"] = ScreenRates.Now(screen); state["HzPuesto"] = 0; Save(state); state["HzPuesto"] = ScreenRates.Raise(screen); Save(state); }
        }
        // Si lo abrió un programa frenado, el juego nació frenado: se le devuelve lo normal. Es lo único que se le toca.
        GameBooster.Heal(id); string place = Games.FolderOf(path); int me, session; using (Process mine = Process.GetCurrentProcess()) { me = mine.Id; session = mine.SessionId; } bool first = state["Antes"] == null; if (first) { state["Antes"] = 0; state["Despues"] = 0; state["Cerrados"] = new object[0]; }
        // Una vez por partida, aunque antes se haya puesto a medias para medir.
        bool full = !bare && !Read_.Yes(state["Entero"]);
        if (full)
        {
            Hashtable known = Games.Entry(folder, path); state["Entero"] = true; hard = hard || own.Hard || (known != null && Read_.Yes(known["Exigente"])); var running = new List<string>();
            if (Touch && !Asks()) foreach (Hashtable one in Read_.Ask("SELECT Name, State FROM Win32_Service WHERE Name='WSearch' OR Name='SysMain' OR Name='DiagTrack'", "Name", "State")) if (Programs.Same(Read_.Text(one["State"]), "Running")) running.Add(Read_.Text(one["Name"])); state["Servicios"] = running.ToArray(); Save(state); Switch(running, true);
        }
        if (hard) state["Exigente"] = true; List<Hashtable> list = Read_.Tables(state["Procesos"]), found = new List<Hashtable>(); var done = new HashSet<string>(); foreach (Hashtable one in list) done.Add(Read_.Int(one["Id"]) + "|" + Read_.Text(one["Inicio"]));
        Func<List<string>, string, bool> has = (some, name) => some.Exists(x => Programs.Same(x, name)); var close = new List<string>(); if (full && !test) { close.AddRange(Memory_.Texts(settings, "CerrarAlJugar")); close.AddRange(own.Close); close.RemoveAll(one => has(own.Leave, one)); }
        // Los demás programas van a unos pocos núcleos aparte. El juego puede usar todos.
        uint[] cores = GameBooster.SpareCores(); List<string> closed = Memory_.Texts(state, "Cerrados");
        foreach (Process one in Process.GetProcesses()) using (one) try
                {
                    if (one.SessionId != session || one.Id == id || one.Id == me || has(own.Leave, one.ProcessName)) continue; string name = one.ProcessName; bool shell = Touch && Programs.Like(name, Programs.GameShells); if (!shell && !CanQuiet(name, GameBooster.PathOf(one.Id), place)) continue;
                    // Como tocar la X: si hay algo sin guardar, el programa pregunta y queda abierto.
                    if (has(close, name) && one.CloseMainWindow() && !has(closed, name)) closed.Add(name); string born = GameBooster.BornAt(one.Id).ToString(); if (!done.Contains(one.Id + "|" + born)) found.Add(new Hashtable(StringComparer.CurrentCultureIgnoreCase) { { "Id", one.Id }, { "Inicio", born }, { "Prioridad", "" }, { "Nombre", name }, { "Tienda", shell } });
                }
                catch (Exception) { }
        state["Cerrados"] = closed.ToArray(); List<int> ids = found.ConvertAll(one => (int)one["Id"]); if (first && found.Count > 0) state["Antes"] = Measure(ids);
        foreach (Hashtable one in found) { uint before = GameBooster.Quiet((int)one["Id"]); if (before != 0) { one["Prioridad"] = (before | GameBooster.Yield((int)one["Id"], (bool)one["Tienda"] ? null : cores)).ToString(); list.Add(one); } }
        bool demanding = Read_.Yes(state["Exigente"]); if (demanding) foreach (Hashtable one in list) if (SameOne(one)) GameBooster.Press(Read_.Int(one["Id"])); if (found.Count > 0) state["Nucleos"] = cores.Length;
        // Al empezar se hace lugar antes: lo que el juego carga al principio ya encuentra memoria libre. Después, solo si se está por llenar.
        if (!bare) state["Liberada"] = WinQuery.Long(state["Liberada"]) + Trim(list, GameBooster.Memory(), demanding ? 45 : full ? 55 : 80); state["Procesos"] = list.ToArray<object>(); Save(state);
        // La placa se mira al empezar y, si el juego viene mal, otra vez.
        if (Touch && (full || (hard && !Read_.Yes(state["VideoOtra"]))))
        {
            if (!full) state["VideoOtra"] = true;
            try { VideoAnswer video = VideoRoom.Clear(place, own.Leave); Func<string, long, Hashtable> row = (name, bytes) => new Hashtable(StringComparer.CurrentCultureIgnoreCase) { { "Nombre", name }, { "Bytes", bytes } }; state["Video"] = video.Left.ConvertAll<object>(one => row(one.Name, one.Bytes)).ToArray(); state["IA"] = video.Model == null ? null : row(video.Model.Name, video.Model.Bytes); state["VideoLibre"] = WinQuery.Long(state["VideoLibre"]) + video.Freed; Save(state); } catch (Exception) { }
        }
        if (first && found.Count > 0) { state["Despues"] = Measure(ids); Save(state); } return Sum(state, own);
    }
    private static Programs.Model Model_(object one) { var row = one as Hashtable; return row == null ? null : new Programs.Model { Name = Read_.Text(row["Nombre"]), Bytes = WinQuery.Long(row["Bytes"]) }; }
    private static GameState Sum(Hashtable s, GameProfile own)
    {
        return new GameState { Id = Read_.Int(s["Id"]), Path = Read_.Text(s["Ruta"]), Name = Read_.Text(s["Nombre"]), Quieted = Read_.Tables(s["Procesos"]).Count, Plan = Read_.Text(s["PlanPuesto"]).Length > 0, Before = Read_.Number(s["Antes"]), After = Read_.Number(s["Despues"]), Closed = Memory_.Texts(s, "Cerrados").Count, Cores = Read_.Int(s["Nucleos"]), Freed = WinQuery.Long(s["Liberada"]), Resting = Read_.Yes(s["Descansa"]), Demanding = Read_.Yes(s["Exigente"]),
            Hz = Read_.Int(s["HzPuesto"]), Own = own.Own, Hard = own.Hard, Services = Memory_.Texts(s, "Servicios").Count, Mode = Read_.Text(s["ModoPuesto"]).Length > 0, Video = Read_.Tables(s["Video"]).ConvertAll(one => Model_(one)), VideoFreed = WinQuery.Long(s["VideoLibre"]), Model = Model_(s["IA"]) };
    }

    // Todo vuelve a como estaba. El plan solo si nadie lo cambió durante la partida.
    public GameEnd Stop()
    {
        Hashtable s = Saved(); if (s == null) return null;
        // El mismo número puede ser ya de otro programa: se compara cuándo nació.
        foreach (Hashtable one in Read_.Tables(s["Procesos"])) try { uint before; if (SameOne(one) && uint.TryParse(Read_.Text(one["Prioridad"]), out before)) GameBooster.Restore(Read_.Int(one["Id"]), before); } catch (Exception) { }
        if (Touch) GameBooster.HealAll(); Switch(Memory_.Texts(s, "Servicios"), false); string plan = Read_.Text(s["PlanPuesto"]), mode = Read_.Text(s["ModoPuesto"]); if (plan.Length > 0 && Get("Plan") == plan) try { Set("Plan", Read_.Text(s["Plan"])); } catch (Exception) { }
        // Solo si sigue como lo dejó la app: si en el medio lo cambió la persona, vale lo suyo.
        int hertz = Read_.Int(s["HzPuesto"]); if (hertz > 0 && ScreenRates.Now(Read_.Text(s["Pantalla"])) == hertz) ScreenRates.Put(Read_.Text(s["Pantalla"]), Read_.Int(s["Hz"])); if (mode.Length > 0 && Get("Energia") == mode) try { Set("Energia", Read_.Text(s["Modo"])); } catch (Exception) { }
        string path = Read_.Text(s["Ruta"]), name = Read_.Text(s["Nombre"]); int minutes = Convert.ToInt32((DateTime.Now - Read_.When(s["Desde"])).TotalMinutes);
        if (path.Length > 0) Data.Update(Games.Log(folder), old =>
        {
            Hashtable log = old as Hashtable ?? new Hashtable(StringComparer.CurrentCultureIgnoreCase); string key = Games.FolderOf(path).ToLowerInvariant(); Hashtable entry = log[key] as Hashtable ?? new Hashtable(StringComparer.CurrentCultureIgnoreCase);
            entry["Nombre"] = name; entry["Ruta"] = path; entry["Ultima"] = DateTime.Now.ToString("o"); entry["Minutos"] = minutes + Read_.Int(entry["Minutos"]); log[key] = entry; return log;
        });
        File.Delete(file); return new GameEnd { Name = name, Path = path, Minutes = minutes };
    }
    // Si la app se cerró en medio de una partida: sigue si el juego sigue abierto; si no, deja todo como estaba.
    public GameState Repair() { Hashtable s = Saved(); if (s == null) return null; string path = Read_.Text(s["Ruta"]); if (path.Length > 0 && GameBooster.PathOf(Read_.Int(s["Id"])) == path) return Sum(s, GameProfile.Read(Options.Read(folder), path)); Stop(); return null; }
}

// ---------------------------------------------------------------- Cómo anduvo, y qué corregir

// Lo medido con el juego adelante: los FPS, el 1 % más lento, los Hz del monitor, la placa y la memoria en %, los grados, lo que usan los demás programas (procesador y disco) y los FPS de siempre en ese juego.
public sealed class GameLook { public double Fps, Low, Card, Degrees, Memory, Others, Disk, Video, Usual; public int Hz, Samples; }
public sealed class GameHealth
{
    public string State = ""; public List<string> Causes = new List<string>(); public bool Bad { get { return State == "Lento" || State == "Tirones" || State == "Peor"; } }
    public static GameHealth Of(GameLook m)
    {
        var made = new GameHealth { State = "Sin datos" }; if (m == null || m.Fps <= 0) return made; int hz = m.Hz > 0 ? m.Hz : 60;
        // Un juego parejo en 30, 40, 60 o lo que da el monitor, con la placa descansada, tiene puesto un tope: no hay nada que arreglar.
        if (m.Low >= 0.8 * m.Fps && m.Card < 90 && Array.Exists(new[] { 30, 40, 60, hz }, one => Math.Abs(m.Fps - one) <= 0.03 * one + 0.5)) { made.State = "Tope"; return made; }
        made.State = m.Fps < 0.8 * Math.Min(60, hz) ? "Lento" : m.Usual > 0 && m.Fps < 0.85 * m.Usual && m.Fps < 0.95 * hz ? "Peor" : m.Low > 0 && m.Low < 0.5 * m.Fps && m.Low < 42 ? "Tirones" : "Bien"; if (made.State == "Bien") return made;
        if (m.Memory >= 85) made.Causes.Add("memoria"); if (m.Others >= 6) made.Causes.Add("fondo"); if (m.Disk >= 5 << 20) made.Causes.Add("disco"); if (m.Video >= 95) made.Causes.Add("video"); if (m.Degrees >= 84) made.Causes.Add("calor"); if (m.Card >= 93) made.Causes.Add("placa"); else if (m.Card > 0 && m.Card < 85 && m.Memory < 85) made.Causes.Add("procesador"); return made;
    }
    // De todo lo anotado, el valor del medio: el menú y las pantallas de carga no cuentan.
    public static GameLook Middle(List<GameLook> samples, int hz, double usual)
    {
        Func<Func<GameLook, double>, double> of = part => { List<double> values = samples.Select(part).Where(one => one > 0).ToList(); return values.Count == 0 ? 0 : Math.Round(Read_.Middle(values), 1); };
        return new GameLook { Hz = hz, Usual = usual, Samples = samples.Count, Fps = of(one => one.Fps), Low = of(one => one.Low), Card = of(one => one.Card), Degrees = of(one => one.Degrees), Memory = of(one => one.Memory), Others = of(one => one.Others), Disk = of(one => one.Disk), Video = of(one => one.Video) };
    }
}
public sealed class HeavyOne { public string Process = "", Name = "", Path = ""; public bool Mine; public double Cpu; }
public sealed class FixRow
{
    public string State = "", Name = "", Text = "", Who = "";
    // Lo que faltaba cuando dijiste «Entendido», con lo de las veces anteriores. Sin nada guardado, el cartel se ve siempre.
    public static object[] Seen(object before, List<FixRow> rows) { var all = new List<object>(Data.Many(before)); foreach (FixRow one in rows) if (one.State == "Falta" && !all.Contains(one.Name)) all.Add(one.Name); return all.ToArray(); }
    public static bool News(object seen, List<FixRow> rows) { if (seen == null) return true; var all = new List<object>(Data.Many(seen)); return rows.Exists(one => one.State == "Falta" && !all.Contains(one.Name)); }
}
public sealed class TuneAnswer
{
    public string Name = "", State = ""; public int Fps, Before; public bool Bad; public List<string> Causes = new List<string>(), Done = new List<string>(), Undone = new List<string>(); public List<HeavyOne> Limit = new List<HeavyOne>();
    // Qué se le cuenta a la persona (título y texto), o nada si no hay novedad. Los números son de partidas distintas: se dice, no se promete.
    public string[] Say()
    {
        bool better = Before > 0 && Fps >= 1.08 * Before; if (!Bad) return better ? new[] { Name + " anda mejor", "Pasó de " + Before + " a " + Fps + " FPS desde lo que corregí en la partida anterior." } : null; var lines = new List<string>(); if (better) lines.Add("Mejoró de " + Before + " a " + Fps + " FPS, pero todavía le falta.");
        if (Causes.Count > 0) lines.Add("La causa: " + string.Join(" y ", Causes.ConvertAll(one => GameTuning.Causes[one][0])) + "."); if (Undone.Count > 0) lines.Add("Lo que cambié en Windows la vez pasada no ayudó, así que lo dejé como estaba."); if (Done.Count > 0) lines.Add("Para la próxima partida corregí: " + string.Join(", ", Done) + ".");
        string advice = Causes.ConvertAll(one => GameTuning.Causes[one][1]).Find(one => one.Length > 0); if (advice != null) lines.Add(advice); return lines.Count == 0 ? null : new[] { Name + " " + (State == "Tirones" ? "dio tirones" : State == "Peor" ? "anduvo peor que siempre" : "anduvo lento") + ": " + Fps + " FPS", string.Join(" ", lines) };
    }
}
public sealed class GameTuning
{
    // Por cada causa, qué pasaba y qué puede hacer la persona.
    public static readonly Dictionary<string, string[]> Causes = new Dictionary<string, string[]> {
        { "memoria", new[] { "la memoria estaba casi llena", "Cerrá el navegador antes de jugar, o sumalo en «Cerrar al jugar»." } }, { "fondo", new[] { "otros programas usaban el procesador", "" } }, { "disco", new[] { "otros programas usaban el disco", "" } },
        { "video", new[] { "la memoria de la placa de video estaba llena", "Bajá la calidad de las texturas un punto, y cerrá antes de jugar lo que use la placa." } }, { "calor", new[] { "la placa de video estaba muy caliente y baja la velocidad para cuidarse", "Limpiale el polvo o subí los ventiladores en Rendimiento." } },
        { "placa", new[] { "la placa de video estaba al máximo", "Lo que más se nota es bajar sombras y resolución, o activar DLSS, FSR o XeSS en el juego." } }, { "procesador", new[] { "el procesador no llegaba a darle trabajo a la placa", "En el juego, bajá la distancia de dibujado, las multitudes y la física." } } };
    private readonly string folder; private readonly Memory_ memory;
    public Func<bool> Asks = Raised.Prompts; public Func<List<TweakState>> States, Missing; public Func<List<string>, List<TweakResult>> Apply, Undo; public Func<List<HiddenLimit>> Limits = () => LimitFacts.Read(null).Check(); public Func<List<DriveState>> Drives = Disks.Fixed; public Func<Programs.Model> Model = () => Programs.ModelApp(Programs.Tree(), GameBooster.VideoUse());
    public GameTuning(string folder)
    {
        this.folder = folder; memory = new Memory_(folder); var windows = new Tweaker(folder); States = () => windows.States(null, Games.Tweaks); Missing = () => Games.Missing(folder); Apply = ids => windows.Apply(ids, null); Undo = ids => windows.Undo(ids, null);
    }
    private static string Key(string path) { return Games.FolderOf(path).ToLowerInvariant(); }
    private void Change(string path, Action<Hashtable> with) { Data.Update(Games.Log(folder), old => { Hashtable log = old as Hashtable ?? new Hashtable(StringComparer.CurrentCultureIgnoreCase); var one = log[Key(path)] as Hashtable; if (one != null) with(one); return log; }); }

    public void AddSession(string path, int minutes, int fps, int low, int degrees, int most, DateTime now)
    {
        if (Games.Entry(folder, path) == null) return; Change(path, one => { List<Hashtable> all = Read_.Tables(one["Partidas"]); all.Add(new Hashtable { { "Fecha", now.ToString("o") }, { "Minutos", minutes }, { "Fps", fps }, { "Bajo", low }, { "Grados", degrees }, { "Max", most } }); one["Partidas"] = Read_.Last(all, 60).ToArray<object>(); });
    }
    public static double Usual(string folder, string path)
    {
        Hashtable entry = Games.Entry(folder, path); if (entry == null) return 0; List<double> values = Read_.Last(Read_.Tables(entry["Partidas"]).FindAll(one => Read_.Int(one["Fps"]) > 0 && Read_.Int(one["Minutos"]) >= 10), 10).ConvertAll(one => Read_.Number(one["Fps"])); return values.Count >= 3 ? Read_.Middle(values) : 0;
    }
    // Anda peor que antes: un aviso por juego cada dos semanas como mucho.
    public string[] Warning(string path, DateTime now)
    {
        Hashtable entry = Games.Entry(folder, path); if (entry == null) return null; GameTrend trend = GameTrend.Of(Read_.Tables(entry["Partidas"])); string told = Read_.Text(entry["Avisado"]); if (trend.Verdict != "Peor" || (told.Length > 0 && (now - Read_.When(told)).TotalDays < 14)) return null; Change(path, one => one["Avisado"] = now.ToString("o")); return new[] { Read_.Text(entry["Nombre"]), trend.Say() };
    }
    private static bool In(List<string> some, string one) { return some.Exists(x => Programs.Same(x, one)); }
    // Una sola vez cada uno: si después aparece como estaba, lo cambió alguien y se respeta.
    private List<TweakResult> ApplyMissing()
    {
        bool quiet = !Asks(); Hashtable known = memory.Read(); List<string> no = Memory_.Texts(known, "Rechazados"), once = Memory_.Texts(known, "Aplicados"), ids = Missing().FindAll(one => !In(no, one.Id) && !In(once, one.Id) && (quiet || !one.Admin)).ConvertAll(one => one.Id); if (ids.Count == 0) return new List<TweakResult>();
        List<TweakResult> done = Apply(ids).FindAll(one => one.Ok); memory.Change(all => Memory_.AddTo(all, "Aplicados", ids)); return done;
    }
    // Al cerrar el juego: mira si lo que se corrigió la vez pasada sirvió y, si anduvo mal, corrige lo que falta. heavy: los programas que más procesador usaron de fondo. Los límites los pone la ventana.
    public TuneAnswer Complete(string path, GameLook m, List<HeavyOne> heavy)
    {
        Hashtable entry = Games.Entry(folder, path); if (entry == null || m == null || m.Fps <= 0) return null; GameHealth health = GameHealth.Of(m); int fps = Convert.ToInt32(m.Fps); var made = new TuneAnswer { Name = Read_.Text(entry["Nombre"]), Fps = fps, State = health.State, Bad = health.Bad, Causes = health.Causes }; var last = entry["Mejora"] as Hashtable; bool hard = Read_.Yes(entry["Exigente"]);
        if (last != null && Read_.Int(last["Despues"]) == 0)
        {
            last["Despues"] = fps; made.Before = Read_.Int(last["Fps"]); List<string> ids = Memory_.Texts(last, "Ajustes");
            // Si anduvo bastante peor que antes de tocar Windows, eso vuelve atrás y no se insiste.
            if (m.Fps < 0.85 * made.Before && ids.Count > 0) { made.Undone = Undo(ids).FindAll(one => one.Ok).ConvertAll(one => one.Name); memory.Reject(ids); }
        }
        if (health.Bad)
        {
            var done = new List<string>(); if (!hard) { hard = true; made.Done.Add("apretar a los demás programas desde que lo abrís"); } if (made.Undone.Count == 0) foreach (TweakResult one in ApplyMissing()) { done.Add(one.Id); made.Done.Add(one.Name); }
            List<string> no = Memory_.Texts(memory.Read(), "Rechazados"); List<string> limited = Read_.Tables(Options.Read(folder)["Limitados"]).ConvertAll(one => Read_.Text(one["Ruta"]));
            made.Limit = (heavy ?? new List<HeavyOne>()).Where(one => one.Cpu >= 3 && !In(limited, one.Path) && !In(no, "limite|" + one.Process) && LoadDiary.CanLimit(new ChronicLoad { Name = one.Process, Path = one.Path, Mine = one.Mine })).OrderByDescending(one => one.Cpu).Take(2).ToList(); foreach (HeavyOne one in made.Limit) made.Done.Add("limitar " + one.Name);
            if (made.Done.Count > 0) last = new Hashtable { { "Fecha", DateTime.Now.ToString("o") }, { "Fps", fps }, { "Hechos", made.Done.ToArray() }, { "Ajustes", done.ToArray() }, { "Causas", health.Causes.ToArray() } };
        }
        Change(path, one => { if (hard) one["Exigente"] = true; if (last != null) one["Mejora"] = last; one["Salud"] = new Hashtable { { "Fecha", DateTime.Now.ToString("o") }, { "Estado", health.State }, { "Causas", health.Causes.ToArray() }, { "Fps", fps } }; }); return made;
    }

    // Juegos jugados hace poco que están en un disco rígido, si hay un SSD adonde llevarlos.
    public static List<string> SlowDisk(Hashtable log, List<DriveState> drives)
    {
        List<string> slow = drives.FindAll(one => one.Kind == "Disco rígido").ConvertAll(one => one.Letter); if (slow.Count == 0 || !drives.Exists(one => one.Kind == "SSD")) return new List<string>();
        return Read_.Tables(log.Values.Cast<object>().ToArray()).Where(one => { string path = Read_.Text(one["Ruta"]); return Read_.Text(one["Nombre"]).Length > 0 && path.Length > 0 && In(slow, path.Substring(0, 1)) && File.Exists(path); }).OrderByDescending(one => Read_.Text(one["Ultima"]), StringComparer.Ordinal).Take(3).Select(one => Read_.Text(one["Nombre"])).ToList();
    }
    // Lo que ya está arreglado para jugar y lo que falta, con quién lo tiene que hacer. apply: antes, pone lo que falta en Windows y se puede sin preguntar.
    public List<FixRow> Fixes(bool apply, out List<string> fresh)
    {
        fresh = apply ? ApplyMissing().ConvertAll(one => one.Name) : new List<string>(); Hashtable known = memory.Read(), log = Data.Read(Games.Log(folder)); List<string> touched = Memory_.Texts(known, "Rechazados"), missing = Missing().ConvertAll(one => one.Id); touched.AddRange(Memory_.Texts(known, "Aplicados")); var rows = new List<FixRow>(); Action<string, string, string, string> add = (state, name, text, who) => rows.Add(new FixRow { State = state, Name = name, Text = text, Who = who });
        foreach (TweakState one in States()) if (one.State == "Bien") add(one.Changed ? "Arreglado" : "Bien", one.Name, one.NeedsRestart ? "Funciona desde que reinicies la PC." : one.What, "app"); else if (missing.Contains(one.Id)) add("Falta", one.Name, In(touched, one.Id) ? "Lo volviste a cambiar vos, así que no lo toco. Está en «Preparar Windows»." : "Lo hago con «Preparar Windows»: necesita tu permiso.", "permiso");
        foreach (Hashtable one in Read_.Tables(Options.Read(folder)["Limitados"])) if (Read_.Yes(one["Solo"])) add("Arreglado", Read_.Text(one["Nombre"]) + " limitado", "Trabajaba de fondo sin parar. Ahora cede el paso.", "app");
        List<HiddenLimit> limits; try { limits = Limits(); } catch (Exception) { limits = new List<HiddenLimit>(); } foreach (HiddenLimit one in limits) if (one.Bad) add("Falta", one.Name, (one.What + " " + one.Fix).Trim(), "vos");
        Programs.Model model = null; try { model = Model(); } catch (Exception) { } if (model != null) add("Falta", "Programa de IA abierto", Programs.ModelWarning(model) + " Cerralo vos antes de jugar.", "vos");
        List<DriveState> drives; try { drives = Drives(); } catch (Exception) { drives = new List<DriveState>(); } foreach (string name in SlowDisk(log, drives)) add("Falta", name, "Está en un disco rígido y tenés un SSD: ahí carga más rápido y da menos tirones. Se lleva en Herramientas, «Mover juegos entre discos».", "vos");
        foreach (Hashtable one in Read_.Tables(log.Values.Cast<object>().ToArray()).Where(x => Read_.Text(x["Nombre"]).Length > 0 && x["Salud"] is Hashtable).OrderByDescending(x => Read_.Text(((Hashtable)x["Salud"])["Fecha"]), StringComparer.Ordinal).Take(6))
        {
            var health = (Hashtable)one["Salud"]; var better = one["Mejora"] as Hashtable; string name = Read_.Text(one["Nombre"]), state = Read_.Text(health["Estado"]), gain = better != null && Read_.Int(better["Despues"]) > 0 ? " Pasó de " + Read_.Int(better["Fps"]) + " a " + Read_.Int(better["Despues"]) + " FPS desde lo que corregí." : "";
            if (state != "Lento" && state != "Tirones" && state != "Peor") { if (better != null) add("Arreglado", name, "Ahora anda bien: " + Read_.Int(health["Fps"]) + " FPS." + gain, "app"); continue; }
            string advice = string.Join(" ", Memory_.Texts(health, "Causas").FindAll(x => Causes.ContainsKey(x) && Causes[x][1].Length > 0).ConvertAll(x => Causes[x][1])); add("Falta", name, Read_.Int(health["Fps"]) + " FPS la última vez." + gain + " " + (advice.Length > 0 ? advice : "La próxima partida aprieto más desde el principio."), advice.Length > 0 ? "vos" : "app");
        }
        return rows;
    }
}

// ---------------------------------------------------------------- FPS: con y sin modo juego, en la misma partida

public sealed class FpsAnswer { public string Why = "", Name = ""; public FpsTest Test; }
public static class FpsMeter
{
    // Corre como administrador: graba solo la hora de cada imagen que dibujan los programas.
    internal static void Trace(string place)
    {
        if (!Regex.IsMatch(place ?? "", "^[A-Za-z]:\\\\[^\"<>|*?]+\\\\fps\\\\[0-9a-f]{32}$", RegexOptions.IgnoreCase) || !Directory.Exists(place) || (File.GetAttributes(place) & FileAttributes.ReparsePoint) != 0) throw new InvalidOperationException("Carpeta no permitida."); const string name = "NitroSweepFps";
        Func<string, int, bool> wait = (signal, seconds) => { Stopwatch clock = Stopwatch.StartNew(); while (clock.Elapsed.TotalSeconds < seconds) { if (File.Exists(Path.Combine(place, "cancelar"))) return false; if (File.Exists(Path.Combine(place, signal))) return true; Thread.Sleep(500); } return false; };
        // Listo para cuando empiece el juego, sin volver a pedir permiso. A los 30 minutos se cansa.
        if (!wait("empezar", 1800)) return; AppRules.Launch("logman.exe", "stop " + name + " -ets");
        int code = AppRules.Launch("logman.exe", "start " + name + " -p {ca11c036-0102-4a2d-a6ad-f03cfed5d3c9} 0x2 5 -o \"" + Path.Combine(place, "traza.etl") + "\" -bs 128 -nb 16 64 -max 400 -ets"); if (code != 0) throw new InvalidOperationException("Windows no dejó medir (" + code + ").");
        try { foreach (string provider in new[] { "{783aca0a-790e-4d7f-8451-aa850511c6b9} 0x2", "{802ec45a-1e99-4b83-9920-87c98277ba9d} 0x8000000" }) AppRules.Launch("logman.exe", "update " + name + " -p " + provider + " 5 -ets"); File.WriteAllText(Path.Combine(place, "grabando"), ""); wait("terminar", 420); } finally { AppRules.Launch("logman.exe", "stop " + name + " -ets"); }
    }
    // Sin, con, con, sin: lo que cambia de a poco durante la partida (la escena, la temperatura) pesa lo mismo en los dos.
    public static readonly bool[] Order = { false, true, true, false };
    // Corre callado mientras la persona abre el juego. Se mide el modo juego entero, menos cerrar programas.
    // auto: la primera vez que se juega a algo, sin que nadie la pida. El modo juego queda puesto mientras espera a que empiece la partida.
    // El juego que se está midiendo: mientras tanto la ventana no tiene una partida, pero las métricas se ven igual.
    public static volatile int Playing; public static volatile string PlayingPath = "";
    public static FpsAnswer Measure(string folder, string place, bool auto, int part = 25, int warm = 40, int patience = 1500, int settle = 8)
    {
        string cancel = Path.Combine(place, "cancelar"); Func<string, FpsAnswer> stop = text => { try { File.WriteAllText(cancel, ""); } catch (Exception) { } return new FpsAnswer { Why = text }; }; Func<FpsAnswer> reason = () => { string text = ""; try { text = File.ReadAllText(cancel); } catch (Exception) { } return new FpsAnswer { Why = text.Length > 0 ? text : "Cancelaste la medición." }; };
        Stopwatch clock = Stopwatch.StartNew(); List<string> known = Games.Known(); int seen = 0, me = Process.GetCurrentProcess().Id; GameBooster.Front game = null; var mode = new GameMode(folder);
        while (game == null) { if (File.Exists(cancel)) return reason(); if (clock.Elapsed.TotalSeconds > patience) return stop("No abriste ningún juego, así que no medí nada."); Thread.Sleep(3000); GameBooster.Front front = GameBooster.Foreground(); if (!string.IsNullOrEmpty(front.Path) && front.Id != me && Games.Is(front.Path, front.FullScreen, Options.Read(folder), known)) { if (seen == front.Id) game = front; else seen = front.Id; } else seen = 0; }
        // El menú y la carga no cuentan.
        PlayingPath = game.Path; Playing = game.Id; if (auto) mode.Start(game.Id, game.Path, true); Thread.Sleep(1000 * warm); string recording = Path.Combine(place, "grabando"); File.WriteAllText(Path.Combine(place, "empezar"), ""); for (int i = 0; i < 40 && !File.Exists(recording); i++) Thread.Sleep(500); if (File.Exists(cancel)) return reason(); if (!File.Exists(recording)) return stop("Windows no dejó medir: falta el permiso."); var parts = new List<KeyValuePair<bool, DateTime[]>>();
        try
        {
            foreach (bool on in Order)
            {
                if (on) mode.Start(game.Id, game.Path, false, false, true); else mode.Stop(); Thread.Sleep(1000 * settle); DateTime from = DateTime.UtcNow; int away = 0; for (int i = 0; i < part; i++) { Thread.Sleep(1000); if (GameBooster.Foreground().Id != game.Id) away++; }
                if (GameBooster.PathOf(game.Id) != game.Path) return stop("Cerraste el juego antes de terminar."); if (away > part / 4.0) return stop("Saliste del juego mientras medía. Probá de nuevo sin cambiar de ventana."); parts.Add(new KeyValuePair<bool, DateTime[]>(on, new[] { from, DateTime.UtcNow }));
            }
        }
        // Se saca siempre: si está activado, la ventana lo vuelve a poner entero, o no, según cómo dio.
        finally { File.WriteAllText(Path.Combine(place, "terminar"), ""); mode.Stop(); }
        // La traza se cierra del lado del administrador: se espera a poder abrirla.
        DateTime[] frames = null; string trace = Path.Combine(place, "traza.etl"); for (int i = 0; i < 30 && frames == null; i++) { Thread.Sleep(1000); try { using (File.Open(trace, FileMode.Open, FileAccess.Read, FileShare.None)) { } frames = FrameTrace.Read(trace, game.Id); } catch (Exception) { } }
        if (frames == null || frames.Length < 200) return stop("Ese juego no me dejó contar las imágenes."); string name = Games.NameOf(game.Path); FpsTest test = FpsBook.Save(folder, name, frames, parts); return test == null ? new FpsAnswer { Why = "Salieron muy pocas imágenes para comparar." } : new FpsAnswer { Name = name, Test = test };
    }
}

// ---------------------------------------------------------------- ¿Mi PC corre este juego?

public sealed class NeedRow { public string Part = "", Mine = "", Low = "", High = "", State = ""; }
public sealed class SteamGame { public int Id; public string Name = ""; }
public sealed class GameCheck
{
    public string Name = "", State = "", Text = ""; public List<NeedRow> Rows = new List<NeedRow>();
    private static Hashtable Json(string path) { ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12; using (var client = new WebClient { Encoding = Encoding.UTF8 }) { client.Headers["User-Agent"] = "CleanIAApp"; return (Hashtable)Data.Parse(client.DownloadString("https://store.steampowered.com/api/" + path)); } }
    public static List<SteamGame> Find(string name)
    {
        return Read_.Tables(Json("storesearch/?term=" + Uri.EscapeDataString(name) + "&cc=US&l=english")["items"]).Where(one => Read_.Text(one["type"]) == "app" && one["platforms"] is Hashtable && Read_.Yes(((Hashtable)one["platforms"])["windows"])).Take(8).Select(one => new SteamGame { Id = Read_.Int(one["id"]), Name = Read_.Text(one["name"]) }).ToList();
    }
    // De la ficha de Steam a los datos que se comparan.
    public static Dictionary<string, string> Needs(string html)
    {
        string text = WebUtility.HtmlDecode(Regex.Replace(Regex.Replace(html ?? "", @"<br\s*/?>|</li>|</p>", "\n", RegexOptions.IgnoreCase), "<[^>]+>", "")); var made = new Dictionary<string, string>();
        foreach (string line in text.Split('\n'))
        {
            Match m = Regex.Match(line, @"^\s*([A-Za-z ]+?)\s*:\s*(\S.*)$"); if (!m.Success) continue; string label = m.Groups[1].Value;
            string key = Programs.Like(label, "^(Processor|CPU)") ? "Procesador" : Programs.Like(label, "^((System )?Memory|RAM)") ? "Memoria" : Programs.Like(label, "^(Graphics|Video)") ? "Placa" : Programs.Like(label, "^(Storage|Hard (Drive|Disk))") ? "Disco" : Programs.Like(label, "^(OS|Operating System|Supported OS)") ? "Windows" : ""; if (key.Length > 0 && !made.ContainsKey(key)) made[key] = m.Groups[2].Value.Trim();
        }
        return made;
    }
    public static double Gigabytes(string text) { Match m = Regex.Match(text ?? "", @"(\d+(?:[.,]\d+)?)\s*(TB|GB|MB)", RegexOptions.IgnoreCase); if (!m.Success) return 0; double number = double.Parse(m.Groups[1].Value.Replace(',', '.'), CultureInfo.InvariantCulture); string unit = m.Groups[2].Value.ToUpper(); return unit == "TB" ? number * 1024 : unit == "MB" ? number / 1024 : number; }
    // Si llega, si no, o nada si no se puede saber. Entre placas parecidas la diferencia no se nota: se perdona un 8 %.
    private static bool? Reach(double mine, double need) { return need > 0 && mine > 0 ? (bool?)(mine >= 0.92 * need) : null; }
    // «Placa A o placa B»: alcanza con cualquiera, así que cuenta la más floja de las que nombra.
    private static double Least(List<Piece> some) { return some.Count == 0 ? 0 : some.Min(one => one.Points); }
    public static List<NeedRow> Compare(Hardware pc, Dictionary<string, string> low, Dictionary<string, string> high)
    {
        Func<string, string> clean = text => Regex.Replace(text ?? "", @"[®™©]|\(R\)|\(TM\)", "", RegexOptions.IgnoreCase); bool fresh = pc.Windows >= 22000; var rows = new List<NeedRow>();
        Action<string, string, string, double, Func<string, double>> add = (part, field, mine, have, asks) =>
        {
            string least, best; low.TryGetValue(field, out least); high.TryGetValue(field, out best); if (string.IsNullOrEmpty(least) && string.IsNullOrEmpty(best)) return; bool? a = string.IsNullOrEmpty(least) ? null : Reach(have, asks(least)), b = string.IsNullOrEmpty(best) ? null : Reach(have, asks(best));
            // 12 × 0,92 da 11,04: Windows 11 se compara derecho.
            if (part == "Windows" && fresh) { if (!string.IsNullOrEmpty(least)) a = true; if (!string.IsNullOrEmpty(best)) b = true; } string state = a == false ? "No llega" : b == true ? "Le sobra" : a == true ? "Alcanza" : "No lo sé"; if ((part == "Disco" || part == "Windows") && state == "Le sobra") state = "Alcanza"; rows.Add(new NeedRow { Part = part, Mine = clean(mine), Low = clean(least), High = clean(best), State = state });
        };
        add("Procesador", "Procesador", pc.Processor, pc.ProcessorPoints, text => Least(Power.Processors(text))); add("Placa de video", "Placa", pc.Card, pc.CardPoints, text => { double need = Least(Power.Cards(text)); return need == 0 && Programs.Like(text, "directx|shader model") ? 1000 : need; });
        add("Memoria", "Memoria", pc.Ram + " GB", pc.Ram, Gigabytes); add("Disco", "Disco", Data.Size(pc.Free) + " libres", pc.Free / 1073741824.0, Gigabytes); add("Windows", "Windows", fresh ? "Windows 11" : "Windows 10", fresh ? 11 : 10, text => Regex.IsMatch(text, @"\b(7|8|8\.1|10|XP|Vista)\b", RegexOptions.IgnoreCase) ? 9 : Regex.IsMatch(text, @"\b11\b") ? 12 : 0); return rows;
    }
    public static string[] Verdict(List<NeedRow> rows, bool recommended)
    {
        List<NeedRow> power = rows.FindAll(one => one.Part == "Procesador" || one.Part == "Placa de video" || one.Part == "Memoria"), bad = rows.FindAll(one => one.State == "No llega"), unknown = power.FindAll(one => one.State == "No lo sé"); Func<List<NeedRow>, string> names = some => string.Join(", ", some.ConvertAll(one => Idioma.T(one.Part).ToLower()));
        if (power.Count == 0) return new[] { "Info", "Este juego no publica requisitos que pueda comparar." }; if (bad.Count > 0) return new[] { "Mal", "No llega al mínimo. Lo que falta: " + names(bad) + "." }; if (unknown.Count > 0) return new[] { "Info", "Lo demás alcanza, pero esto no lo pude comparar: " + names(unknown) + "." };
        if (recommended && !power.Exists(one => one.State != "Le sobra")) return new[] { "Bien", "Sí, y llega a lo recomendado: debería andar bien." }; return new[] { "Bien", recommended ? "Sí, pero no llega a todo lo recomendado: quizás tengas que bajar la calidad." : "Sí, llega al mínimo que pide. El juego no dice qué recomienda." };
    }
    public static GameCheck Of(SteamGame game)
    {
        var answer = Json("appdetails?appids=" + game.Id + "&l=english&filters=basic")[game.Id.ToString()] as Hashtable; if (answer == null || !Read_.Yes(answer["success"])) throw new InvalidOperationException("Steam no me dio la ficha de ese juego. Probá de nuevo en un rato.");
        // Sin requisitos, Steam manda una lista vacía en vez de una tabla.
        var needs = ((Hashtable)answer["data"])["pc_requirements"] as Hashtable ?? new Hashtable(); Dictionary<string, string> low = Needs(Read_.Text(needs["minimum"])), high = Needs(Read_.Text(needs["recommended"])); var made = new GameCheck { Name = game.Name, Rows = Compare(Hardware.Read(), low, high) }; string[] said = Verdict(made.Rows, high.Count > 0); made.State = said[0]; made.Text = said[1]; return made;
    }
}

// ---------------------------------------------------------------- Ping por región

public sealed class RegionPing { public string Region = "", State = ""; public double Ms; }
public sealed class RegionReport
{
    public List<RegionPing> Regions = new List<RegionPing>(); public long Rate; public List<string> Busy = new List<string>();
    // Centros de datos de Amazon: muchos juegos en línea tienen ahí sus servidores, y los demás suelen estar en las mismas zonas.
    private static readonly string[] places = { "Brasil (São Paulo)", "sa-east-1", "Estados Unidos, este", "us-east-1", "Estados Unidos, oeste", "us-west-2", "México", "mx-central-1", "España", "eu-south-2", "Alemania", "eu-central-1", "Japón", "ap-northeast-1", "Australia", "ap-southeast-2" };
    public static string Word(double ms) { return ms < 0 ? "No contestó" : ms <= 40 ? "Excelente" : ms <= 80 ? "Bien" : ms <= 130 ? "Se nota" : "Muy lejos"; }
    // Windows no dice sin permisos cuánta red usa cada programa: se mira quién tiene conexiones abiertas y movió datos a la par.
    public static RegionReport Use(long bytes, double seconds, Dictionary<int, ProgramUse> before, Dictionary<int, ProgramUse> now, int[] connected)
    {
        double rate = bytes / Math.Max(0.1, seconds); var made = new RegionReport { Rate = (long)rate }; if (rate < 250 << 10) return made; var moved = new Dictionary<string, long>(StringComparer.OrdinalIgnoreCase); var sample = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase); int me = Process.GetCurrentProcess().Id;
        foreach (int id in connected) { ProgramUse use, old; if (id == me || !now.TryGetValue(id, out use) || !before.TryGetValue(id, out old)) continue; long sum; moved.TryGetValue(use.Name, out sum); moved[use.Name] = sum + Math.Max(0, use.Read + use.Written + use.Other - old.Read - old.Written - old.Other); sample[use.Name] = id; }
        made.Busy = moved.Where(one => one.Value >= 0.25 * bytes).OrderByDescending(one => one.Value).Take(3).Select(one => Programs.Title(GameBooster.PathOf(sample[one.Key]), one.Key)).ToList(); return made;
    }
    public static RegionReport Read(Action<string> says)
    {
        says("Mirando si algo está usando la conexión…"); Dictionary<int, ProgramUse> before = ProgramUse.All(); long start = RegionProbe.Traffic(); Stopwatch clock = Stopwatch.StartNew(); Thread.Sleep(2000); RegionReport made = Use(RegionProbe.Traffic() - start, clock.Elapsed.TotalSeconds, before, ProgramUse.All(), RegionProbe.Connected());
        for (int i = 0; i < places.Length; i += 2) { says("Midiendo hasta " + places[i] + "…"); double ms = RegionProbe.Connect("dynamodb." + places[i + 1] + ".amazonaws.com", 443, 4); made.Regions.Add(new RegionPing { Region = places[i], Ms = ms, State = Word(ms) }); } made.Regions = made.Regions.OrderBy(one => one.Ms < 0 ? 99999 : one.Ms).ToList(); return made;
    }
    public string Say()
    {
        return Busy.Count > 0 ? "Ahora mismo " + string.Join(", ", Busy) + " parece estar usando la conexión (" + Data.Size(Rate) + " por segundo): cerralo o pausalo antes de jugar." : Rate >= 250 << 10 ? "Algo está usando la conexión (" + Data.Size(Rate) + " por segundo). Puede ser una actualización de Windows." : "Ningún programa está usando la conexión en este momento.";
    }
}
