using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Forms;

// Qué programas usás de verdad: cuándo pasó cada uno adelante por última vez, qué días y cuánto rato. Queda solo en esta PC.
// Con esto se decide a quién dormir enseguida, a quién pedirle la memoria y qué se puede cerrar.
public static class UseWatch
{
    private sealed class Use { public string Name, Path = ""; public DateTime Last; public long Days; public int Base; public double Seconds; }
    private static readonly object gate = new object();
    private static readonly Dictionary<string, Use> all = new Dictionary<string, Use>(StringComparer.OrdinalIgnoreCase);
    private static DateTime since = DateTime.MinValue, frontAt; private static string front = "";

    // Desde cuándo se mide. Sin una semana de datos no se puede decir que algo no se usa.
    public static DateTime Since { get { lock (gate) return since; } }
    public static void Begin(DateTime when) { lock (gate) since = when; }
    public static void Reset() { lock (gate) { all.Clear(); since = DateTime.MinValue; front = ""; } }

    private static int Day(DateTime when) { return (int)(when.Date - new DateTime(2020, 1, 1)).TotalDays; }

    public static void Seen(string name, string path, DateTime now)
    {
        if (string.IsNullOrEmpty(name)) return;
        lock (gate)
        {
            if (since == DateTime.MinValue || since > now) since = now;
            Use use; if (!all.TryGetValue(name, out use)) all[name] = use = new Use { Name = name, Base = Day(now) };
            if (!string.IsNullOrEmpty(path)) use.Path = path;
            // Cada bit es un día: el más bajo, el último en que se usó.
            int today = Day(now), gone = today - use.Base;
            if (gone > 0) { use.Days = gone >= 63 ? 0 : use.Days << gone; use.Base = today; }
            if (gone >= 0) use.Days |= 1;
            if (now > use.Last) use.Last = now;
        }
    }

    // Pasó adelante. El rato anterior se le cuenta al que estaba, con un tope: la ventana puede quedar abierta sin nadie enfrente.
    public static void Front(string name, string path, DateTime now)
    {
        lock (gate)
        {
            Use old; double spent = (now - frontAt).TotalSeconds;
            if (front.Length > 0 && spent > 0 && all.TryGetValue(front, out old)) old.Seconds += Math.Min(spent, 1800);
            front = name ?? ""; frontAt = now;
        }
        Seen(name, path, now);
    }

    // Días sin usarlo, o -1 si todavía no se midió una semana.
    public static int Unused(string name, DateTime now)
    {
        lock (gate)
        {
            if (since == DateTime.MinValue || (now - since).TotalDays < 7) return -1;
            Use use; DateTime last = all.TryGetValue(name, out use) ? use.Last : since;
            return (int)Math.Max(0, (now - last).TotalDays);
        }
    }

    // En cuántos de los últimos siete días se usó.
    public static int Week(string name, DateTime now)
    {
        lock (gate)
        {
            Use use; if (!all.TryGetValue(name, out use)) return 0;
            int gone = Day(now) - use.Base; if (gone < 0 || gone > 6) return 0;
            long days = (use.Days << gone) & 0x7F; int count = 0; while (days != 0) { count += (int)(days & 1); days >>= 1; } return count;
        }
    }

    public static double Hours(string name) { lock (gate) { Use use; return all.TryGetValue(name, out use) ? use.Seconds / 3600 : 0; } }

    public static void Load(string file)
    {
        try
        {
            if (!File.Exists(file)) return;
            lock (gate)
            {
                foreach (string line in File.ReadAllLines(file))
                {
                    string[] part = line.Split('\t'); long ticks, days; int from; double seconds;
                    if (part.Length == 2 && part[0] == "desde" && long.TryParse(part[1], out ticks) && ticks > 0 && ticks <= DateTime.Now.Ticks) { var read = new DateTime(ticks); if (since == DateTime.MinValue || read < since) since = read; continue; }
                    if (part.Length != 6 || !long.TryParse(part[2], out ticks) || ticks < 0 || ticks > DateTime.MaxValue.Ticks || !long.TryParse(part[3], out days) || !int.TryParse(part[4], out from) || !double.TryParse(part[5], NumberStyles.Float, CultureInfo.InvariantCulture, out seconds)) continue;
                    Use now; if (all.TryGetValue(part[0], out now) && now.Last.Ticks >= ticks) continue;
                    all[part[0]] = new Use { Name = part[0], Path = part[1], Last = new DateTime(ticks), Days = days, Base = from, Seconds = seconds };
                }
            }
        }
        catch (IOException) { } catch (UnauthorizedAccessException) { }
    }

    public static void Save(string file)
    {
        var lines = new List<string>();
        lock (gate)
        {
            if (since == DateTime.MinValue) return;
            lines.Add("desde\t" + since.Ticks);
            foreach (var use in all.Values)
                if ((DateTime.Now - use.Last).TotalDays < 400) lines.Add(string.Join("\t", new[] { use.Name, use.Path, use.Last.Ticks.ToString(), use.Days.ToString(), use.Base.ToString(), use.Seconds.ToString("0", CultureInfo.InvariantCulture) }));
        }
        GuardFile.Write(file, lines);
    }
}

// Archivos de a renglones: «clave, tabulación, valor». Se escriben aparte y se cambian de una vez.
public static class GuardFile
{
    public static void Write(string file, List<string> lines)
    {
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(file)); string fresh = file + ".nuevo";
            File.WriteAllLines(fresh, lines.ToArray());
            if (File.Exists(file)) File.Replace(fresh, file, null); else File.Move(fresh, file);
        }
        catch (IOException) { } catch (UnauthorizedAccessException) { }
    }
    public static Dictionary<string, List<string>> Read(string file)
    {
        var all = new Dictionary<string, List<string>>(StringComparer.Ordinal);
        try
        {
            if (File.Exists(file)) foreach (string line in File.ReadAllLines(file))
            {
                int cut = line.IndexOf('\t'); if (cut < 1) continue;
                List<string> list; string key = line.Substring(0, cut); if (!all.TryGetValue(key, out list)) all[key] = list = new List<string>();
                list.Add(line.Substring(cut + 1));
            }
        }
        catch (IOException) { } catch (UnauthorizedAccessException) { }
        return all;
    }
}

// El guardián: lo que queda en la bandeja cuando no estás usando la app. No carga PowerShell, que es lo que ocupa la memoria.
// Vigila, duerme lo que no usás y, cuando hay algo para hacer, abre la app completa, le pasa lo que vio y se va.
public static class Guard
{
    public static readonly string Folder = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "LimpiadorIA");
    public static readonly string StateFile = Path.Combine(Folder, "guardia.txt"), BackFile = Path.Combine(Folder, "guardia-vuelta.txt"), UseFile = Path.Combine(Folder, "uso-real.txt");

    private static Dictionary<string, List<string>> state; private static readonly List<string> back = new List<string>();
    private static NotifyIcon tray; private static Mutex instance; private static EventWaitHandle show; private static ApplicationContext context;
    private static readonly List<GlobalHotKey> keys = new List<GlobalHotKey>(); private static readonly HashSet<string> seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
    private static bool auto, sleep, close, games, polite, spikes, installs; private static DateTime next, idleFrom, born = DateTime.Now, started, failed; private static string version = "", site = "";
    private static Process full; private static EventWaitHandle ready; private static int beats, scans, looking; private static volatile bool leaving;
    private static Regex gameFolders, notGames, awake; private static HashSet<string> decided, asked;
    private static List<string> gameYes, gameNo; private static HashSet<string> known = new HashSet<string>(StringComparer.OrdinalIgnoreCase); private static DateTime knownAt;
    private static string note = ""; // Un aviso que la completa no llegó a dar porque no había nadie: título, tabulación y texto.
    private static string last = ""; private static int twice; private static System.Threading.Tasks.Task<string> probe;
    private static readonly Dictionary<string, uint> held = new Dictionary<string, uint>(); private static string[] programs;

    private static string One(string key) { List<string> list; return state.TryGetValue(key, out list) && list.Count > 0 ? list[list.Count - 1] : ""; }
    private static List<string> Many(string key) { List<string> list; return state.TryGetValue(key, out list) ? list : new List<string>(); }
    private static List<string> profiles = new List<string>();
    private static bool Flag(string key) { return One(key) == "1"; }
    private static DateTime When(string key) { long ticks; return long.TryParse(One(key), out ticks) && ticks > 0 && ticks < DateTime.MaxValue.Ticks ? new DateTime(ticks) : DateTime.MaxValue; }

    // ¿Puede empezar solo, al prender la PC? No si la app se actualizó o algo quedó a medias: eso lo resuelve la completa.
    public static bool CanServe(string mine)
    {
        try
        {
            if (!File.Exists(StateFile)) return false;
            foreach (string name in new[] { "juego.json", "trabajo.json", "actualizacion\\resultado.json", "abrir.txt" }) if (File.Exists(Path.Combine(Folder, name))) return false;
            var read = GuardFile.Read(StateFile); List<string> list; return read.TryGetValue("version", out list) && list[0] == mine;
        }
        catch (IOException) { return false; } catch (UnauthorizedAccessException) { return false; }
    }

    // $fresh: empieza al prender la PC. Si no, releva a la app completa, que espera el aviso para irse.
    public static int Run(Icon icon, bool fresh)
    {
        state = GuardFile.Read(StateFile);
        instance = new Mutex(false, "Local\\LimpiadorIA.Instancia");
        if (!fresh) using (var other = new EventWaitHandle(false, EventResetMode.AutoReset, "Local\\LimpiadorIA.Relevo")) other.Set();
        bool mine; try { mine = instance.WaitOne(fresh ? 0 : 60000); } catch (AbandonedMutexException) { mine = true; }
        if (!mine) return 0;
        // La que se fue escribió lo último recién al irse.
        if (!fresh) state = GuardFile.Read(StateFile);
        show = new EventWaitHandle(false, EventResetMode.AutoReset, "Local\\LimpiadorIA.Mostrar");
        ready = new EventWaitHandle(false, EventResetMode.AutoReset, "Local\\LimpiadorIA.Relevo"); ready.Reset();
        Application.EnableVisualStyles();
        version = One("version"); site = One("sitio"); auto = Flag("solo"); sleep = Flag("dormir"); close = Flag("cerrar"); games = Flag("juegos"); polite = Flag("nomolestar"); spikes = Flag("picos"); installs = Flag("instalaciones");
        profiles = Many("perfil"); next = When("control"); idleFrom = When("ociosa"); if (fresh && next < DateTime.Now.AddMinutes(10)) next = DateTime.Now.AddMinutes(10);
        foreach (string one in Many("visto")) seen.Add(one);
        if (!fresh) note = One("aviso");
        // Lo que había visto antes de apagarse la PC todavía no lo leyó nadie: se suma a lo de hoy.
        if (fresh) try
        {
            if (File.Exists(BackFile)) foreach (string line in File.ReadAllLines(BackFile)) { if (line.StartsWith("visto\t", StringComparison.Ordinal)) seen.Add(line.Substring(6)); else if (!Regex.IsMatch(line, "^(motivo|dormido|memoria|fecha|desde|liberada)\t")) back.Add(line); }
        }
        catch (IOException) { }
        decided = new HashSet<string>(Many("decidido"), StringComparer.OrdinalIgnoreCase); asked = new HashSet<string>(Many("despierto"), StringComparer.OrdinalIgnoreCase);
        awake = Pattern(One("avisan")); gameFolders = Pattern(One("carpetasjuego")); notGames = Pattern(One("nojuego")); gameYes = Many("juegosi"); gameNo = Many("juegono");
        // El hilo de la ventana recibe los avisos de Windows.
        SynchronizationContext.SetSynchronizationContext(new WindowsFormsSynchronizationContext());
        context = new ApplicationContext();
        Build(icon); UseWatch.Load(UseFile);
        Sleeper.Configure(One("cuidar"), One("ayudantes"), One("windows"), Path.Combine(Folder, "dormidos.txt")); Sleeper.Watch(true);
        if (fresh) Sleeper.Repair(); else Sleeper.Unpack(Many("dormido").ToArray());
        Sleeper.Courtesy(auto ? One("ceder") : ""); Sleeper.NoClose(Many("nocerrar").ToArray()); Sleeper.Avoid(new List<string>(asked).ToArray());
        LeakWatch.Load(Many("memoria").ToArray());
        if (spikes) LeakWatch.Start();
        if (installs) { InstallWatch.Start(Many("raiz").ToArray(), Many("saltar").ToArray()); if (!fresh) InstallWatch.Continue(); }
        if (fresh && One("arranque") != "0") ThreadPool.QueueUserWorkItem(delegate { try { Boot(); } catch (Exception) { } try { Paced.Run(Folder, () => leaving); } catch (Exception) { } finally { if (spikes && !leaving) SlowWatch.Start(); } });
        else { if (spikes) SlowWatch.Start(); ThreadPool.QueueUserWorkItem(delegate { try { Paced.Run(Folder, () => leaving); } catch (Exception) { } }); }
        ShowSignal.Start(show, delegate { Call("abrir", ""); });
        var clock = new System.Windows.Forms.Timer { Interval = 5000 }; clock.Tick += delegate { try { Beat(); } catch (Exception) { } }; clock.Start();
        Application.ApplicationExit += delegate { if (tray != null) tray.Visible = false; };
        // El instalador pide cerrar: Windows avisa a la ventana, y acá no hay ninguna a la vista.
        using (var ear = new Ear()) { Frugal.Trim(); Application.Run(context); }
        clock.Stop(); return 0;
    }

    private sealed class Ear : NativeWindow, IDisposable
    {
        public Ear() { CreateHandle(new CreateParams { Caption = "NitroSweep" }); }
        protected override void WndProc(ref Message message)
        {
            if (message.Msg == 0x10) { Leave(true); return; }
            if (message.Msg == 0x11) { message.Result = new IntPtr(1); return; }
            if (message.Msg == 0x16 && message.WParam != IntPtr.Zero) { Leave(true); return; }
            base.WndProc(ref message);
        }
        public void Dispose() { DestroyHandle(); }
    }

    private static Regex Pattern(string text) { return new Regex(text.Length == 0 ? "(?!)" : text, RegexOptions.IgnoreCase | RegexOptions.CultureInvariant); }

    private static void Build(Icon icon)
    {
        var menu = new ContextMenuStrip(); menu.Font = new Font("Segoe UI", 9.75f);
        var open = menu.Items.Add(Idioma.T("Abrir NitroSweep")); open.Font = new Font(menu.Font, FontStyle.Bold); open.Click += delegate { Call("abrir", ""); };
        menu.Items.Add(Idioma.T("Limpiar ahora")).Click += delegate { Call("limpiar", ""); };
        menu.Items.Add("-"); menu.Items.Add(Idioma.T("Salir")).Click += delegate { Leave(true); };
        tray = new NotifyIcon { Text = "NitroSweep", Icon = new Icon(icon, SystemInformation.SmallIconSize), ContextMenuStrip = menu, Visible = true };
        tray.MouseClick += delegate(object sender, MouseEventArgs e) { if (e.Button == MouseButtons.Left) Call("abrir", ""); };
        if (Flag("atajo")) Key(3, Keys.L, delegate { Call("abrir", ""); });
        foreach (string line in Many("tecla"))
        {
            string[] part = line.Split('\t'); int code; if (part.Length != 2 || !int.TryParse(part[1], out code) || (code & 0xFFFF) == 0) continue;
            string name = part[0]; Key((uint)(((code & 0x40000) != 0 ? 1 : 0) + ((code & 0x20000) != 0 ? 2 : 0) + ((code & 0x10000) != 0 ? 4 : 0)), (Keys)(code & 0xFFFF), delegate { Call("tecla", name); });
        }
    }
    private static void Key(uint mods, Keys key, EventHandler action) { var hot = new GlobalHotKey(); if (hot.Register(mods, key)) { hot.Pressed += action; keys.Add(hot); } else hot.Dispose(); }

    // ---- Cada cinco segundos. Casi siempre es mirar la hora y qué ventana está adelante.
    private static void Beat()
    {
        if (leaving) return;
        if (full != null) { Handover(); return; }
        beats++; DateTime now = DateTime.Now;
        if (note.Length > 0 && Presence.IdleSeconds() < 30 && !Busy()) Tell();
        if (games) Look(now);
        if (full != null) return;
        if (beats % 12 == 0) Minute(now);
        // Cada dos minutos se mide aparte, y a la vuelta siguiente se decide con eso.
        if ((sleep || auto) && beats % 24 == 6) ProcessBoard.RefreshAsync();
        if ((sleep || auto) && beats % 24 == 7) Load(now);
        // El perfil de la actividad: aparte, porque medir tarda un segundo.
        if (profiles.Count > 0 && beats % 12 == 8) ThreadPool.QueueUserWorkItem(delegate { try { Activity.Look(false); if (!leaving) Profiles.Step(Folder, profiles, false); } catch (Exception) { } });
        if (beats % 60 == 30) Update(now);
        if (beats % 360 == 20) Sample(now);
        if (beats % 120 == 90) ThreadPool.QueueUserWorkItem(delegate { UseWatch.Save(UseFile); Frugal.Trim(); });
    }

    private static void Tell()
    {
        string[] part = note.Split(new[] { '\t' }, 2); note = "";
        if (part.Length == 2) tray.ShowBalloonTip(8000, part[0], part[1], ToolTipIcon.Info);
    }

    private static bool Fresh(string mark) { lock (seen) return seen.Add(mark); }
    private static bool Busy() { return polite && Presence.IsBusy(); }

    private static void Minute(DateTime now)
    {
        foreach (var one in SlowWatch.Take()) { if (Count("pico") < 400) Add("pico", now, one.Kind, one.Name, one.Path, one.Value.ToString(), one.Front ? "1" : "0", one.When.Ticks.ToString()); }
        Limits();
        var scan = InstallWatch.Take();
        if (scan != null)
        {
            // Un archivo por mirada: así, después, cada cosa se anota con la hora en que apareció.
            var lines = new List<string> { "cuando\t" + now.Ticks, "hueco\t" + (scan.Gap ? "1" : "0") };
            foreach (string one in scan.Places) lines.Add("lugar\t" + one); foreach (string one in scan.Programs) lines.Add("programa\t" + one);
            GuardFile.Write(Path.Combine(Folder, "guardia-mirada-" + (++scans).ToString("00") + ".txt"), lines);
            bool other = programs != null && string.Join("\n", programs) != string.Join("\n", scan.Programs); programs = scan.Programs;
            if ((other || scans >= 12) && !Busy()) { Call("instalaciones", ""); return; }
        }
        foreach (var leak in LeakWatch.Current()) if (!Busy() && Fresh("fuga|" + leak.Name)) { Call("fuga", leak.Name); return; }
        if (Many("tarea").Count > 0 && now >= When("tarea")) { Call("tarea", ""); return; }
        if (Busy()) return;
        if (now >= next) { Call("control", ""); return; }
        if (now >= idleFrom && Presence.IdleSeconds() >= 600) { Call("control", "ociosa"); return; }
        // Con poca memoria, la completa sabe pedirle a los programas de IA que suelten el modelo que dejaron cargado.
        string model = auto ? IdleModel(now) : "";
        if (model.Length > 0 && Fresh("memoria|" + now.ToString("yyyy-MM-dd") + "|" + now.Hour / 4)) Call("memoria", model);
    }

    // Un programa de IA con un modelo grande cargado que hace veinte minutos no trabaja. Se mira solo si la memoria está bastante llena.
    private static readonly Dictionary<string, KeyValuePair<double, DateTime>> models = new Dictionary<string, KeyValuePair<double, DateTime>>();
    private static string IdleModel(DateTime now)
    {
        if (GameBooster.Memory() < 70) { models.Clear(); return ""; }
        string found = ""; var alive = new HashSet<string>();
        foreach (var process in Process.GetProcesses())
            try
            {
                string name = process.ProcessName;
                if (!name.StartsWith("python", StringComparison.OrdinalIgnoreCase) && !name.StartsWith("ollama", StringComparison.OrdinalIgnoreCase) || process.PrivateMemorySize64 < 1572864000L) continue;
                string key = process.Id + "|" + GameBooster.BornAt(process.Id); double spent = GameBooster.Spent(process.Id); alive.Add(key); KeyValuePair<double, DateTime> was;
                if (!models.TryGetValue(key, out was) || spent - was.Key > 2) { models[key] = new KeyValuePair<double, DateTime>(spent, now); continue; }
                models[key] = new KeyValuePair<double, DateTime>(spent, was.Value);
                if ((now - was.Value).TotalMinutes >= 20) found = key + "|" + spent.ToString("0", CultureInfo.InvariantCulture);
            }
            catch (Exception) { } finally { process.Dispose(); }
        foreach (string key in new List<string>(models.Keys)) if (!alive.Contains(key)) models.Remove(key);
        return found;
    }

    private static void Load(DateTime now)
    {
        var all = ProcessBoard.Last; string front = Path.GetFileNameWithoutExtension(GameBooster.Foreground().Path);
        if (auto && Count("carga") < 400)
        {
            Add("carga", now, Presence.IdleSeconds() >= 300 ? "1" : "0", front, GameBooster.Memory().ToString(), Sleeper.Count.ToString());
            lock (back) foreach (var one in all) if (one.Cpu >= 2 || one.Disk >= 2097152) back.Add(string.Join("\t", new[] { "cargap", one.Name, one.Title, one.File, one.Mine ? "1" : "0", one.Cpu.ToString("0.0", CultureInfo.InvariantCulture), one.Disk.ToString("0", CultureInfo.InvariantCulture) }));
        }
        if (!sleep) return;
        // Lo que apareció después de que la completa decidiera: se duerme salvo que avise cosas o maneje algún aparato.
        foreach (string line in Sleeper.Candidates()) { string name = line.Split('|')[0]; if (decided.Add(name) && awake.IsMatch(name)) asked.Add(name); }
        Sleeper.Avoid(new List<string>(asked).ToArray());
        var rest = new HashSet<string>(Sleeper.Names, StringComparer.OrdinalIgnoreCase); double background = 0;
        foreach (var one in all) if (one.Kind == "Fondo" && !rest.Contains(one.Name)) background += one.Cpu;
        var plan = Sleeper.Plan(auto, ProcessBoard.HeavyFront(all), GameBooster.Memory(), background);
        Sleeper.SweepAsync(plan.Minutes, plan.Tight, close);
    }

    // Los que tienen un límite puesto: los que se hayan abierto recién también lo reciben.
    private static void Limits()
    {
        var alive = new HashSet<string>();
        foreach (string line in Many("limite"))
        {
            string[] part = line.Split('\t'); if (part.Length != 2) continue;
            foreach (var process in Process.GetProcessesByName(part[0]))
                try
                {
                    if (!string.Equals(GameBooster.PathOf(process.Id), part[1], StringComparison.OrdinalIgnoreCase)) continue;
                    string key = process.Id + "|" + GameBooster.BornAt(process.Id); alive.Add(key);
                    if (!held.ContainsKey(key)) { uint done = GameBooster.Quiet(process.Id); if (done != 0) held[key] = done; }
                }
                catch (Exception) { } finally { process.Dispose(); }
        }
        foreach (string key in new List<string>(held.Keys)) if (!alive.Contains(key)) held.Remove(key);
    }
    private static void Free() { foreach (var one in held) { string[] part = one.Key.Split('|'); int id = int.Parse(part[0]); if (GameBooster.BornAt(id).ToString() == part[1]) GameBooster.Restore(id, one.Value); } held.Clear(); }

    // ---- ¿Se abrió un juego? Dos miradas seguidas: una pantalla de presentación no cuenta. Si lo es de verdad lo confirma la app completa.
    public static bool Maybe(string path, bool screen, Regex folders, Regex never, ICollection<string> played, List<string> yes, List<string> no, string windows)
    {
        if (path.Length < 4 || path[1] != ':') return false;
        foreach (string one in no) if (path.Equals(one, StringComparison.OrdinalIgnoreCase) || path.StartsWith(one.TrimEnd('\\') + "\\", StringComparison.OrdinalIgnoreCase)) return false;
        foreach (string one in yes) if (path.Equals(one, StringComparison.OrdinalIgnoreCase)) return true;
        if (never.IsMatch(Path.GetFileNameWithoutExtension(path)) || path.StartsWith(windows, StringComparison.OrdinalIgnoreCase)) return false;
        return folders.IsMatch(path) || played.Contains(path) || screen;
    }
    private static void Look(DateTime now)
    {
        var front = GameBooster.Foreground(); string mark = front.Id + "|" + front.Path + "|" + front.FullScreen;
        if (mark != last) { last = mark; twice = 0; }
        if (front.Path.Length == 0 || ++twice != 2) return;
        if ((now - knownAt).TotalMinutes >= 10) { knownAt = now; Known(); }
        if (Maybe(front.Path, front.FullScreen, gameFolders, notGames, known, gameYes, gameNo, One("windows")) && Fresh("juego|" + front.Id + "|" + GameBooster.BornAt(front.Id) + "|" + front.FullScreen)) Call("juego", front.Path);
    }
    // Los juegos que Windows ya reconoció.
    private static void Known()
    {
        known.Clear();
        using (var root = Microsoft.Win32.Registry.CurrentUser.OpenSubKey(@"System\GameConfigStore\Children"))
            if (root != null) foreach (string id in root.GetSubKeyNames()) using (var key = root.OpenSubKey(id)) { string path = key == null ? null : key.GetValue("MatchedExeFullPath") as string; if (!string.IsNullOrEmpty(path)) known.Add(path); }
    }

    // ---- ¿Hay una versión nueva? La pregunta es mínima; bajarla, comprobar la firma e instalarla es de la completa.
    public static string Newer(string location, string mine)
    {
        var tag = Regex.Match(location ?? "", @"/releases/tag/v(\d+\.\d+\.\d+)$"); Version now, found;
        return tag.Success && System.Version.TryParse(mine, out now) && System.Version.TryParse(tag.Groups[1].Value, out found) && found > now ? tag.Groups[1].Value : "";
    }
    // Cada cuánto puede abrir la app una misma versión: cada seis horas. Si solo encontró el programa ocupado («versión|desde cuándo»), una hora después y de ahí en más cada hora.
    public static string AskMark(string found, DateTime now, string busy)
    {
        string day = "version|" + found + "|" + now.ToString("yyyy-MM-dd") + "|"; string[] part = (busy ?? "").Split('|'); long from;
        if (part.Length != 2 || part[0] != found || !long.TryParse(part[1], out from)) return day + now.Hour / 6;
        return now.Ticks < from ? "" : day + "h" + now.Hour;
    }
    private static void Update(DateTime now)
    {
        if (site.Length == 0) return;
        if (probe != null && probe.IsCompleted)
        {
            string found = probe.Status == System.Threading.Tasks.TaskStatus.RanToCompletion ? Newer(probe.Result, version) : ""; probe = null;
            // Una que falló, que omitiste o que no querés instalar sola no puede abrir la app a cada rato.
            string mark = found.Length > 0 && !Busy() ? AskMark(found, now, One("ocupada")) : "";
            if (mark.Length > 0 && Fresh(mark)) { Call("version", found); return; }
        }
        if (probe == null) { var ask = ReleaseProbe.Latest(site); probe = ask; ask.ContinueWith(delegate { }); }
    }

    // Cada media hora: qué programas tienen una ventana abierta y cuánto lugar queda.
    private static void Sample(DateTime now)
    {
        if (Interlocked.Exchange(ref looking, 1) == 1) return;
        ThreadPool.QueueUserWorkItem(delegate
        {
            try
            {
                string windows = One("windows"); var paths = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                foreach (int id in ProcessBoard.WithWindow()) { string path = GameBooster.PathOf(id); if (path.Length > 0 && !path.StartsWith(windows, StringComparison.OrdinalIgnoreCase)) paths.Add(path); }
                var free = new List<string>(); foreach (var drive in DriveInfo.GetDrives()) try { if (drive.DriveType == DriveType.Fixed && drive.IsReady) free.Add(drive.Name + "=" + drive.AvailableFreeSpace); } catch (IOException) { }
                lock (back) { foreach (string path in paths) back.Add("abierto\t" + now.Ticks + "\t" + path); back.Add("libre\t" + now.Ticks + "\t" + string.Join(";", free.ToArray())); }
            }
            catch (Exception) { } finally { looking = 0; }
        });
    }

    // Cuánto tardó la PC en quedar tranquila después de prenderla, y quién la hizo trabajar.
    private static void Boot() { List<string> made = Boot(Fresh, () => leaving, One("windows")); lock (back) back.AddRange(made); }
    // Lo mismo, cuando la que arranca con Windows es la app completa.
    public static void MeasureStart(string folder) { List<string> made = Boot(null, () => false, Programs.Windows); if (made.Count > 0) BootBook.Add(folder, made[0].Substring(9), made.Skip(1).Select(one => one.Substring(10))); }
    private static List<string> Boot(Func<string, bool> fresh, Func<bool> stop, string windows)
    {
        var made = new List<string>();
        int session; DateTime start = DateTime.MaxValue; using (var me = Process.GetCurrentProcess()) session = me.SessionId;
        foreach (var shell in Process.GetProcessesByName("explorer")) using (shell) try { if (shell.SessionId == session && shell.StartTime < start) start = shell.StartTime; } catch (Exception) { }
        if (start == DateTime.MaxValue || (DateTime.Now - start).TotalSeconds > 240 || (fresh != null && !fresh("arranque|" + start.Ticks))) return made;
        var meter = new LoadMeter(); SlowWatch.DiskBusy(); int calm = 0; double at = 240, sum = 0;
        while ((DateTime.Now - start).TotalSeconds < 240 && !stop())
        {
            Thread.Sleep(2000); int load = meter.Cpu();
            if (load < 25 && SlowWatch.DiskBusy() < 50) { if (++calm == 1) { at = (DateTime.Now - start).TotalSeconds - 2; sum = 0; } sum += load; } else { calm = 0; at = 240; }
            if (calm >= 5) break;
        }
        if (stop()) return made;
        long used = calm >= 5 ? GameBooster.TotalMemory() - GameBooster.FreeMemory() : 0;
        var group = new Dictionary<string, ProgramUse>(StringComparer.OrdinalIgnoreCase); int own; using (var me = Process.GetCurrentProcess()) own = me.Id;
        foreach (var use in ProgramUse.All().Values)
        {
            if (use.Id == own || use.Started < start.AddSeconds(-5)) continue;
            ProgramUse sumOf; if (!group.TryGetValue(use.Name, out sumOf)) { group[use.Name] = use; continue; }
            sumOf.Seconds += use.Seconds; sumOf.Read += use.Read; if (use.Started < sumOf.Started) { sumOf.Started = use.Started; sumOf.Id = use.Id; }
        }
        made.Add("arranque\t" + start.Ticks + "\t" + string.Join("\t", new[] { ((int)at).ToString(), calm >= 5 ? (sum / calm).ToString("0.0", CultureInfo.InvariantCulture) : "", used.ToString() }));
        foreach (var use in group.Values) { string path = GameBooster.PathOf(use.Id); if (path.Length > 0 && !path.StartsWith(windows, StringComparison.OrdinalIgnoreCase)) made.Add(string.Join("\t", new[] { "arranquep", use.Name, path, use.Seconds.ToString("0.0", CultureInfo.InvariantCulture), use.Read.ToString(), ((int)(use.Started - start).TotalSeconds).ToString() })); }
        return made;
    }

    private static void Add(string key, DateTime when, params string[] parts) { lock (back) back.Add(key + "\t" + when.Ticks + "\t" + string.Join("\t", parts)); }
    private static int Count(string key) { int count = 0; key += "\t"; lock (back) foreach (string line in back) if (line.StartsWith(key, StringComparison.Ordinal)) count++; return count; }

    // ---- Abre la app completa y le deja el lugar.
    private static void Call(string why, string what)
    {
        bool open = why == "abrir" || why == "limpiar";
        if (leaving || (full != null && !open)) return;
        if (full == null && !open && (DateTime.Now - failed).TotalMinutes < 30) return;
        lock (back) { back.RemoveAll(delegate(string line) { return line.StartsWith("motivo\t", StringComparison.Ordinal); }); back.Add("motivo\t" + why + "\t" + what); }
        // Si ya venía una de fondo, al llegar ve el motivo nuevo y se muestra.
        if (full != null) return;
        ready.Reset(); started = DateTime.Now;
        try
        {
            full = Process.Start(new ProcessStartInfo(Application.ExecutablePath, open ? "--abrir --relevo" : "--bandeja --relevo") { UseShellExecute = false });
            if (!open) try { full.PriorityClass = ProcessPriorityClass.BelowNormal; } catch (Exception) { }
        }
        catch (Exception) { full = null; failed = DateTime.Now; return; }
        var window = SynchronizationContext.Current;
        ThreadPool.RegisterWaitForSingleObject(ready, delegate(object data, bool late) { if (!late) window.Post(delegate { if (full != null) Leave(false); }, null); }, null, 180000, true);
    }

    // Si la completa no arranca, sigue el guardián. En una PC lenta, y con un juego abriéndose, cargarla puede llevar más de un minuto.
    private static void Handover()
    {
        bool gone; try { gone = full.HasExited; } catch (Exception) { gone = true; }
        if (!gone && (DateTime.Now - started).TotalSeconds < 180) return;
        if (!gone) try { full.Kill(); } catch (Exception) { }
        full.Dispose(); full = null; failed = DateTime.Now;
    }

    // $quit: se va del todo, así que despierta a los que dormían. Si no, la completa sigue desde donde estaba.
    private static void Leave(bool quit)
    {
        if (leaving) return; leaving = true;
        try
        {
            Free(); SlowWatch.Stop(); InstallWatch.Stop(); ShowSignal.Stop(); foreach (var one in keys) one.Dispose(); Sleeper.Watch(false);
            foreach (var one in SlowWatch.Take()) Add("pico", one.When, one.Kind, one.Name, one.Path, one.Value.ToString(), one.Front ? "1" : "0", one.When.Ticks.ToString());
            lock (back)
            {
                if (note.Length > 0) back.Add("aviso\t" + note);
                foreach (string one in Sleeper.TakeNotes()) back.Add("nota\t" + one);
                foreach (string one in Sleeper.TakeClosed()) back.Add("cerrado\t" + one);
                foreach (string one in LeakWatch.Save()) back.Add("memoria\t" + one);
                lock (seen) foreach (string one in seen) back.Add("visto\t" + one);
                back.Add("liberada\t" + Sleeper.TakeReleased()); back.Add("fecha\t" + DateTime.Now.Ticks); back.Add("desde\t" + born.Ticks);
                if (!quit) foreach (string one in Sleeper.Pack()) back.Add("dormido\t" + one);
                // La carga va con una sola clave: cada medida y sus programas tienen que seguir en orden.
                for (int i = 0; i < back.Count; i++) if (back[i].StartsWith("carga", StringComparison.Ordinal)) back[i] = "renglones\t" + back[i];
                GuardFile.Write(BackFile, back);
            }
            UseWatch.Save(UseFile);
            if (quit) { Sleeper.WakeAll(); new Profiles(Folder).Stop(); }
        }
        finally
        {
            tray.Visible = false; tray.Dispose();
            try { instance.ReleaseMutex(); } catch (ApplicationException) { }
            instance.Dispose(); context.ExitThread();
        }
    }
}
