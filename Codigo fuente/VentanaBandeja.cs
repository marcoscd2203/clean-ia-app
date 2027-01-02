// La vida de la app fuera de la ventana: el ícono junto al reloj, los avisos, lo que hace sola y el relevo con el guardián (Guardia.cs).
using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Threading;
using System.Windows.Forms;

public sealed partial class MainWindow
{
    private sealed class Relay_ { public EventWaitHandle Ready; public DateTime Since; public Process By; }
    private sealed class Note_ { public string Title = "", Text = "", Tag = "version"; }

    // Live: es la app de verdad, con ícono y avisos. En una prueba queda apagado y cerrar la ventana la cierra.
    public bool Live, Tray, Relayed, HadSettings = true; private bool begun, exiting, exitLater, opening, wasOpen, trayHint, guardWork, handing, barSeen, newsShown; private string pendingScan = "", balloonPage = "", wakeFor = "", wakeWhat = "", guardLast = "", afterText = "";
    private NotifyIcon tray; private ToolStripItem trayUpdate; private ApplicationContext context; private GlobalHotKey hotKey; private Relay_ relay; private Note_ note; private Hashtable openProgress; private LoadDiary diary;
    private readonly DateTime born = DateTime.Now; private DateTime hiddenAt, relayFailed, trimNext, guardNext, guardIdle, savesTried, updateNotice, useSaved, diarySaved, modelAsked, loadDay; private int loadTimes; private long loadFreed;
    private List<string> guardSeen = new List<string>(); private Dictionary<string, List<string>> guardBack; private Dictionary<string, VideoRoom.Seen> modelSeen = new Dictionary<string, VideoRoom.Seen>(); private List<ClosedProgram> closedNow;
    private readonly System.Windows.Forms.Timer autoTimer = new System.Windows.Forms.Timer { Interval = 120000 }, noteTimer = new System.Windows.Forms.Timer { Interval = 4000 }, sleepTimer = new System.Windows.Forms.Timer { Interval = 120000 }, loadTimer = new System.Windows.Forms.Timer { Interval = 2500 }, openTimer = new System.Windows.Forms.Timer { Interval = 15000 }, relayTimer = new System.Windows.Forms.Timer { Interval = 500 }, trimTimer = new System.Windows.Forms.Timer { Interval = 10000 };

    private void Fault(string where, Exception why) { try { ErrorBook.Write(folder, where, why, version); } catch (Exception) { } }
    private void Try_(string where, Action work) { try { work(); } catch (Exception why) { Fault(where, why); } }

    // ---- Encendido: una vez, se muestre o no la ventana

    private void Begin()
    {
        if (begun) return; begun = true; IntPtr made = Handle; Data_();
        if (Live && Relayed) Try_("volver del guardián", RestoreRelay); if (Live) Try_("uso", () => Watchman.StartUse(folder)); Fresh();
        // Ya estoy en una versión más nueva que la que dejaste atrás: vuelven las actualizaciones normales.
        string left = settings["VersionOmitida"] as string; if (Live && !string.IsNullOrEmpty(left) && !Updates.Skipped(version, left)) Put("VersionOmitida", null);
        // Si el programa se movió o se instaló en otra carpeta, el arranque con Windows pasa a apuntar al actual.
        if (Live && On("Bandeja")) Preferences.WithWindows(true, Launcher); BuildTray();
        CleanWatch.Playing = () => game != null; autoTimer.Tick += delegate { Try_("lo que hago sola", Autonomy_); }; noteTimer.Tick += delegate { Try_("aviso", NoteTick); }; openTimer.Tick += delegate { Opened(); }; relayTimer.Tick += delegate { EndRelay(); }; trimTimer.Tick += delegate { TrimTick(); };
        // Primero mide, aparte, y un momento después decide con lo que acaba de leer. En una partida manda el modo juego.
        sleepTimer.Tick += delegate { if (game == null && !quiet.Contains("juego")) { ProcessBoard.RefreshAsync(); loadTimer.Start(); } }; loadTimer.Tick += delegate { loadTimer.Stop(); if (game == null && !exiting) Try_("revisar la carga", LoadGuard); };
        if (Live && (On("Bandeja") || Tray)) autoTimer.Start(); StartWatching(); StartGames(); if (Live) Try_("dormir", StartSleeper); StartPerf(); StartTools(); if (Live && On("AtajoGlobal")) HotKey_(true);
        if (Live) Quiet("arranque", () => { if (Tray && !Relayed) try { Guard.MeasureStart(folder); } catch (Exception why) { Fault("arranque", why); } Paced.Run(folder, () => exiting || ended); return true; }, done => { }); Try_("escalonado", () => PacedCheck(false));
        StartOllama(); if (Live) Try_("ia anterior", () => SleepHabit.DropOldModel(folder));
        if (Live) Try_("cuarentena", () => { int found_ = new Quarantine(folder).Repair(null); if (found_ > 0) afterText = "Encontré " + found_ + One(found_, " elemento", " elementos") + " en la cuarentena que no figuraban en la lista. Ya los podés restaurar."; });
        if (!Live) return; Try_("actualización", StartUpdates);
        if (Relayed) Try_("seguir al guardián", ResumeGuard);
        // Se apagó la PC con el guardián en la bandeja: lo que había anotado se suma ahora.
        else Try_("guardián", () => { Dictionary<string, List<string>> old = Watchman.Back(folder); if (old != null) Quiet("guardian", () => { Watchman.Import(folder, old, version); return true; }, done => { }); });
    }
    private void Data_() { try { Directory.CreateDirectory(folder); } catch (Exception) { } }

    private void BuildTray()
    {
        VisibleChanged += delegate { if (Visible) { GuardSign(); wasOpen = true; hiddenAt = DateTime.MinValue; } else hiddenAt = DateTime.Now; }; if (!Live) return;
        tray = new NotifyIcon { Text = "NitroSweep", Icon = picture == null ? SystemIcons.Application : new Icon(picture, SystemInformation.SmallIconSize) }; var menu = new ContextMenuStrip { Font = Font_("Body") }; Action<string, Action> add = (text, act) => menu.Items.Add(Idioma.T(text)).Click += delegate { act(); };
        add("Abrir NitroSweep", ShowMain); menu.Items[0].Font = Font_("Strong"); add("Limpiar ahora", CleanNow); add("Instalar la versión nueva", () => InstallUpdate(true)); trayUpdate = menu.Items[2]; trayUpdate.Visible = false; menu.Items.Add("-"); add("Salir", RequestExit);
        menu.Opening += delegate { MenuColors(menu); }; Flourish.Unfold(menu); tray.ContextMenuStrip = menu; tray.MouseClick += (s, e) => { if (e.Button == MouseButtons.Left) ShowMain(); };
        tray.BalloonTipClicked += delegate { string page_ = balloonPage; ShowMain(); if (page_ == "semana") OpenTool("semana"); else if (page_.Length > 0) Open(page_); }; tray.Visible = On("Bandeja") || Tray;
    }
    private void MenuColors(ContextMenuStrip menu) { menu.BackColor = (Color)colors["Surface"]; menu.ForeColor = (Color)colors["Ink"]; menu.ShowImageMargin = false; foreach (ToolStripItem one in menu.Items) { one.BackColor = menu.BackColor; one.ForeColor = menu.ForeColor; } }

    // ---- Avisos

    // Juegos, presentaciones o algo en pantalla completa: no interrumpo.
    private bool Hushed() { if (game != null || work != null) return true; if (!On("NoMolestar")) return false; try { return Presence.IsBusy(); } catch (Exception) { return false; } }
    private static bool Away() { try { return Presence.IdleSeconds() >= 30; } catch (Exception) { return false; } }
    private void Balloon(string title, string text, string target)
    {
        if (Hushed()) return; if (tray == null) { statusText.Text = title + ". " + text; return; } balloonPage = target ?? ""; tray.BalloonTipTitle = Idioma.T(title); tray.BalloonTipText = Idioma.T(text); tray.ShowBalloonTip(8000);
    }
    // Cómo salió la actualización se avisa siempre, con la ventana abierta o no. Si estás jugando, hay algo en pantalla completa o no estás, espera.
    // Si Windows no acepta el aviso, va un globo de la bandeja. Sin ícono no hay globo: si no lo usás, aparece solo por un momento.
    private void SendNote(string title, string text, string tag = "version") { note = new Note_ { Title = Idioma.T(title), Text = Idioma.T(text), Tag = tag }; noteTimer.Interval = 4000; noteTimer.Start(); }
    private void NoteTick()
    {
        if (note != null)
        {
            if (Hushed()) { noteTimer.Interval = 30000; return; } if (Away()) { noteTimer.Interval = 2000; return; } Note_ now = note; note = null;
            if (Toast.Show(folder, now.Title, now.Text, now.Tag, Launcher, picture)) { noteTimer.Stop(); return; } noteTimer.Interval = 20000; if (tray != null) tray.Visible = true; Balloon(now.Title, now.Text, ""); return;
        }
        noteTimer.Stop(); if (tray != null) tray.Visible = On("Bandeja") || Tray;
    }

    // ---- Lo que hago sola, cada media hora

    private void Autonomy_()
    {
        autoTimer.Interval = 1800000; guardNext = DateTime.Now.AddMinutes(30); guardWork = false; if (working) return; Fresh(); Try_("espacio", () => Records.Free(folder, null));
        // Qué programas están abiertos: así sé cuáles usás. Queda solo en esta PC.
        Try_("uso", () => Watchman.Used(folder, null));
        // Recién abierta no sé qué está haciendo la PC: lo miro antes de ponerme a trabajar.
        if (Live && !Activity.Looked) { bool playing = game != null; Quiet("actividad", () => Activity.Look(playing), now_ => { autoTimer.Interval = 1000; }); if (!Activity.Looked) { autoTimer.Interval = 15000; return; } }
        if (!Hushed() && Activity.Hold(DateTime.Now)) { autoTimer.Interval = 300000; guardIdle = guardNext = DateTime.Now.AddMinutes(30); return; }
        // Mientras jugás o presentás no limpio: el disco y la CPU son tuyos. Vuelvo a mirar en 30 minutos.
        if (Hushed()) { if (On("AutoLimpieza") && AutoClean.WasCut(new AutoClean(folder).Memory())) autoTimer.Interval = 300000; return; } DateTime now = DateTime.Now;
        // Hecha la vuelta, el guardián no necesita llamarme hasta dentro de un rato, o hasta que la PC quede libre y haya algo pendiente.
        guardNext = now.AddHours(4); guardIdle = Watchman.IdleFrom(folder, settings, now); Try_("avisos", () => Reminders(now)); Try_("escalonar", PaceAlone); var clean = new AutoClean(folder);
        if (On("AutoLimpieza") && AutoClean.JunkDue(clean.Memory(), now)) Quiet("basura", () => { new AutoClean(folder).SaveJunk(); return true; }, done => { }); BarCheck(); if ((now - savesTried).TotalHours >= 20) AutoSaves();
        if (Watchman.GrowthDue(folder, now)) Quiet("crecimiento", () => { Watchman.Growth(folder, null); return true; }, done => { }); if (ChangeLog.Due(folder, now)) Quiet("cambios", () => ChangeLog.Update(folder, ChangeLog.Look(), DateTime.Now), count => { }); if ((now - healthTime).TotalHours >= 24) HealthCard(true);
        int idle = -1; try { idle = Presence.IdleSeconds(); } catch (Exception) { }
        if (clean.Due(idle)) { Work("Limpieza automática…", "No pude limpiar", () => new AutoClean(folder).Run("Automática", Say), done => { Resume_(done); Cleaned(done, done.Caches + done.Bin + done.Expired >= 52428800); }); return; }
        // Lo que la última vez estaba abierto, ahora que quizá lo cerraste.
        if (On("AutoLimpieza") && AutoClean.PendingDue(clean.Memory(), idle, now)) { Work("Limpiando lo que había quedado…", "No pude limpiar", () => new AutoClean(folder).RunPending(Say), done => { Resume_(done); if (done != null && done.Caches > 0) Cleaned(done, done.Caches >= 209715200); }); return; }
        // La cortó un juego o un programa pesado: vuelvo a mirar pronto, hasta que la PC quede libre.
        if (On("AutoLimpieza") && AutoClean.WasCut(clean.Memory())) autoTimer.Interval = 300000;
        bool battery = false; try { battery = SystemInformation.PowerStatus.PowerLineStatus == PowerLineStatus.Offline; } catch (Exception) { } if (new AutoTune(folder).Due(On("OptimizarSolo"), idle, battery)) AutoOptimize();
        Try_("consejos", () => AdviceTick(idle, battery));
        if (!Visible) { if (AutoClean.IdeasDue(settings, now)) Analyze(null, null); Trim(); } else if (heroValue != null) ShowHome();
    }
    // Cortada por un juego o un programa pesado: vuelvo a mirar en cinco minutos, y si sigue el guardián, me despierta cuando la PC quede libre.
    private void Resume_(AutoSummary done) { if (done == null || (done.Cut != "juego" && done.Cut != "pesado")) return; autoTimer.Interval = 300000; guardIdle = AutoClean.Again(new AutoClean(folder).Memory()); }
    private void Cleaned(AutoSummary done, bool tell) { Fresh(); auto.Text = PilotText(); string text = AutoClean.Say(done); if (tell) Balloon("Limpieza automática", text, "Inicio"); if (Visible) Analyze(null, text); else { Badges(); Trim(); } }
    private static string Root { get { return Path.GetPathRoot(Environment.SystemDirectory); } }
    private static long FreeOf(string drive) { try { return new DriveInfo(drive).AvailableFreeSpace; } catch (Exception) { return 0; } }
    private void Tell_(string[] one, string stamp, DateTime now) { if (one == null) return; Put(stamp, now.ToString("o")); Balloon(one[0], one[1], one[2]); }
    private void Reminders(DateTime now)
    {
        int hours = new Tweaker(folder).DefenderReminder(settings, now); if (hours > 0) Tell_(new[] { "Defender sigue apagado", "Lo apagaste hace " + hours + One(hours, " hora", " horas") + " y la PC está sin antivirus. Tocá para encenderlo.", "Optimizar" }, "UltimoAvisoDefender", now);
        var history = new HistoryData(Data.Read(Path.Combine(folder, "historial.json"))); string month = now.ToString("yyyy-MM"); if (settings["UltimoResumenMensual"] as string != month) { string[] one = Watchman.Month(history, settings, now); Put("UltimoResumenMensual", month); if (one != null) Balloon(one[0], one[1], one[2]); }
        Tell_(Watchman.FullDisk(history, settings, Root, FreeOf(Root), now), "UltimoAvisoDisco", now);
        if (On("ResumenSemanal") && (now - Read_.When(settings["UltimoResumenSemanal"])).TotalDays >= 7) { WeekReport week = null; try { week = (diary ?? LoadDiary.Read(folder)).Report(settings, now, new string[0], new Memory_(folder).Read()["Cerrados"] as Hashtable); } catch (Exception) { } Put("UltimoResumenSemanal", now.ToString("o")); Balloon("Tu semana", Watchman.WeekText(folder, week, Root, FreeOf(Root), now), "semana"); }
        if (new Launchers(folder).Off().Count > 0) Quiet("quitados", () => new Launchers(folder).Watch(null), watch => { if (watch == null) return; if (watch.Waiting.Count > 0) Balloon("Algo que quitaste se volvió a activar", string.Join(", ", watch.Waiting.ToArray()) + ". Para quitarlo otra vez, entrá a Optimizar, «Quitar procesos».", "Optimizar"); else if (watch.Again.Count > 0) Balloon("Lo mantuve apagado", string.Join(", ", watch.Again.ToArray()) + " quiso volver a abrirse solo.", "Optimizar"); });
        Quiet("actualizado", () => WindowsDrift.Watch(folder), count => { if (count > 0) Balloon("Windows cambió ajustes tuyos al actualizarse", count == 1 ? "Fue 1. Tocá para verlo y dejarlo como estaba." : "Fueron " + count + ". Tocá para verlos y dejarlos como estaban.", "Diagnóstico"); });
        int? late = new FolderCopy(folder).Remind(); if (late.HasValue) Balloon("Conviene copiar tus carpetas", late.Value < 0 ? "Las elegiste, pero todavía no hiciste ninguna copia. Tocá para hacerla." : "La última copia es de hace " + late.Value + " días. Tocá para hacer una nueva.", "Diagnóstico");
    }
    // Una vez cada vez que se abre la app: solo cambia al reiniciar la PC.
    private void BarCheck()
    {
        if (barSeen) return; barSeen = true; string last = settings["UltimoAvisoBar"] as string;
        Quiet("resizable-bar", () => LimitFacts.BarNotice(LimitFacts.Read(null).Check(), last, DateTime.Now), one => { if (one == null) return; Put("UltimoAvisoBar", one[2] == "listo" ? null : DateTime.Now.ToString("o")); SendNote(one[0], one[1], "resizable-bar"); });
    }
    private void AutoOptimize()
    {
        Quiet("optimizar", () => new AutoTune(folder).Run(), made =>
        {
            if (made == null) return; tune = null; Fresh(); if (made.Limits.Count > 0) AddLimits(made.Limits, true); if (Visible && page != null && page.Name == "Optimizar") RefreshTune(); int count = made.Done.Count;
            if (count > 0) { Balloon("Optimicé tu PC", (count == 1 ? "Hice 1 mejora" : "Hice " + count + " mejoras") + ": " + string.Join(", ", made.Done.Take(3).ToArray()) + ". Tocá para verlas o deshacerlas.", "Optimizar"); return; }
            if (made.Waiting > 0 && (DateTime.Now - Read_.When(settings["UltimoAvisoOptimizar"])).TotalDays >= 14) { Put("UltimoAvisoOptimizar", DateTime.Now.ToString("o")); Balloon("Hay mejoras que esperan tu visto bueno", "Son " + made.Waiting + ". Tocá para revisarlas.", "Optimizar"); }
        });
    }
    private void IdeasNotice()
    {
        if (!Live || Visible || opening || thoughts == null || (DateTime.Now - Read_.When(settings["UltimoAvisoSugerencias"])).TotalDays < 7) return; long bytes = thoughts.Sum(one => one.Bytes); if (bytes < 1073741824) return;
        Balloon("Hay espacio para recuperar", "Encontré " + Data.Size(bytes) + " en cosas que probablemente no uses. Tocá para revisarlo.", "Sugerencias"); Put("UltimoAvisoSugerencias", DateTime.Now.ToString("o"));
    }

    // ---- Dormir lo que no se usa y cuidar la carga

    private void StartSleeper()
    {
        ReadySleep(); SyncSleep(); if (!On("DormirFondo")) return; Sleeper.Watch(true); SleepPlan(true); Sleeper.SweepAsync(5, 25);
    }
    // Con cualquiera de las dos opciones hay algo que mirar.
    private void SyncSleep() { if (Live && !exiting && (On("DormirFondo") || On("OptimizarSolo"))) sleepTimer.Start(); else sleepTimer.Stop(); }
    private void LoadDay() { if (loadDay == DateTime.Today) return; loadDay = DateTime.Today; loadTimes = 0; loadFreed = 0; }
    private void LoadGuard()
    {
        Fresh(); LiveProgram[] all_ = ProcessBoard.Last; LoadDay(); long freed = Sleeper.TakeReleased(); loadTimes++; loadFreed += freed; DateTime now = DateTime.Now; bool auto_ = On("OptimizarSolo");
        string[] closed = Sleeper.TakeClosed(); if (closed.Length > 0) Quiet("cerrados", () => { List<string> again; return new Memory_(folder).Closed(closed, now, out again); }, done => { if (!Visible) ClosedNotice(done); });
        if ((now - useSaved).TotalMinutes >= 30) { useSaved = now; UseWatch.Save(Path.Combine(folder, "uso-real.txt")); }
        if (auto_)
        {
            if (diary == null) { diary = LoadDiary.Read(folder); diarySaved = now; } bool idle = false; try { idle = Presence.IdleSeconds() >= 300; } catch (Exception) { }
            diary.Add(all_, idle, Path.GetFileNameWithoutExtension(GameBooster.Foreground().Path), now, GameBooster.Memory(), Sleeper.Count); diary.Released(freed, DateTime.Now); if ((now - diarySaved).TotalMinutes >= 30) SaveDiary(); ReleaseModels(all_);
        }
        if (!On("DormirFondo")) return; try { SleepPlan(false); } catch (Exception) { }
        var asleep = new HashSet<string>(Sleeper.Names, StringComparer.OrdinalIgnoreCase); double background = all_.Where(one => one.Kind == "Fondo" && !asleep.Contains(one.Name)).Sum(one => one.Cpu); Sleeper.Pace pace = Sleeper.Plan(auto_, ProcessBoard.HeavyFront(all_), GameBooster.Memory(), background);
        Sleeper.NoClose(new Memory_(folder).NeverClose(now).ToArray()); Sleeper.Courtesy(auto_ ? Programs.YieldNever : ""); Sleeper.SweepAsync(pace.Minutes, pace.Tight, On("CerrarSinUso"));
    }
    private void SaveDiary() { if (diary == null) return; diary.Save(folder); diarySaved = DateTime.Now; }
    // Un modelo de IA cargado y sin usar puede ocupar más memoria que todo lo demás junto. Si hace falta lugar, se le pide al programa que lo suelte.
    private void ReleaseModels(LiveProgram[] all_)
    {
        List<IdleModel> idle = VideoRoom.Idle(modelSeen, DateTime.Now, VideoRoom.Models()); if (idle.Count == 0 || (GameBooster.Memory() < 70 && string.IsNullOrEmpty(ProcessBoard.HeavyFront(all_))) || (DateTime.Now - modelAsked).TotalMinutes < 30) return; modelAsked = DateTime.Now;
        Quiet("soltar-modelos", () => { long before = GameBooster.FreeMemory(); int asked = 0; foreach (IdleModel one in idle) try { if (VideoRoom.Release(one.Id, one.Name)) asked++; } catch (Exception) { } if (asked == 0) return 0L; Thread.Sleep(4000); return Math.Max(0L, GameBooster.FreeMemory() - before); }, bytes =>
        {
            if (bytes < 209715200) return; LoadDay(); loadFreed += bytes; if (diary != null) diary.Released(bytes, DateTime.Now); if (!working) statusText.Text = "Un programa de IA tenía un modelo cargado sin usar. Le pedí que lo soltara y quedaron " + Data.Size(bytes) + " más de memoria.";
        });
    }
    // Un aviso por día como mucho: qué cerró y dónde pedirle que no lo haga más.
    private void ClosedNotice(List<ClosedProgram> some)
    {
        if (some == null || some.Count == 0 || Hushed()) return; Fresh(); string today = DateTime.Now.ToString("yyyy-MM-dd"); if (settings["UltimoAvisoCierre"] as string == today) return; Put("UltimoAvisoCierre", today);
        Balloon("Cerré lo que no usabas", string.Join(", ", some.Take(3).Select(one => one.Name).ToArray()) + ". Ocupaban " + Data.Size(some.Sum(one => one.Bytes)) + ". Si querés que alguno quede abierto, desmarcalo en «Qué trabaja de fondo».", "Optimizar");
    }

    // ---- Encender o apagar

    // El piloto automático, desde Ajustes, Optimizar o el cartel del guardián.
    private void Autonomy(bool on)
    {
        if (!Live) return; tray.Visible = on || Tray; if (on) { autoTimer.Start(); Try_("espacio", () => Records.Free(folder, null)); } else if (!Tray) autoTimer.Stop(); if (heroValue != null) ShowHome();
    }
    private void Pilot(bool on) { SetAutonomy(on); }
    // Ctrl+Alt+L. Si otro programa ya lo usa, Windows no me lo da y sigo sin atajo.
    private void HotKey_(bool on)
    {
        if (on && hotKey == null) { hotKey = new GlobalHotKey(); hotKey.Pressed += delegate { ShowMain(); }; if (hotKey.Register(3, Keys.L)) return; hotKey.Dispose(); hotKey = null; if (Visible) statusText.Text = "Otro programa ya usa Ctrl+Alt+L, así que no pude tomarlo."; }
        else if (!on && hotKey != null) { hotKey.Dispose(); hotKey = null; }
    }

    // ---- Abrir y cerrar

    // Abre la ventana ya completa. Si todavía no hay análisis, mientras tanto se ve la pantalla de carga.
    private void OpenWindow()
    {
        if (Visible) return; if (Relayed) try { using (Process me = Process.GetCurrentProcess()) me.PriorityClass = ProcessPriorityClass.Normal; } catch (Exception) { } if (opening) return; if (Loaded || pendingScan.Length > 0) { ShowReady_(); return; }
        opening = true; openProgress = Hashtable.Synchronized(new Hashtable { { "Texto", "" }, { "Avance", 0.0 }, { "Rapido", true } }); Splash.Open(version, dark, picture); Splash.Report(1, ""); Splash.Watch(openProgress); if (!working) Analyze(null, null);
        // Si el análisis tarda demasiado, la ventana se abre igual y termina adentro.
        openTimer.Stop(); openTimer.Start();
    }
    private void Progress_(double part) { if (openProgress != null) openProgress["Avance"] = part; }
    private void Opened() { if (!opening) return; openTimer.Stop(); opening = false; openProgress = null; ShowReady_(); }
    // Terminó el análisis, bien o mal.
    private void Scanned() { if (afterText.Length > 0) { statusText.Text = afterText; afterText = ""; } IdeasNotice(); Opened(); }
    // La ventana se dibuja oculta y aparece recién cuando está entera.
    private void ShowReady_()
    {
        // Si se desconectó el monitor donde estaba, vuelve a uno que se vea.
        if (WindowState == FormWindowState.Normal && !Array.Exists(Screen.AllScreens, one => { Rectangle seen = Rectangle.Intersect(new Rectangle(Left, Top, Width, 30), one.WorkingArea); return seen.Width >= 160 && seen.Height >= 20; })) { Rectangle area = Screen.PrimaryScreen.WorkingArea; Bounds = new Rectangle(area.X + (area.Width - Math.Min(area.Width, Width)) / 2, area.Y + (area.Height - Math.Min(area.Height, Height)) / 2, Math.Min(area.Width, Width), Math.Min(area.Height, Height)); }
        WindowAppearance.SetDarkTitleBar(Handle, dark); WindowAppearance.SetCloaked(Handle, true); try { Show(); WindowAppearance.PaintNow(Handle); } finally { WindowAppearance.SetCloaked(Handle, false); Splash.Close(); } Activate();
    }
    private void ShowMain()
    {
        if (exiting) return; string ask = Path.Combine(folder, "abrir.txt"); // Una carpeta pedida desde el Explorador: va primero a Disco.
        if (File.Exists(ask)) { try { pendingScan = File.ReadAllText(ask).Trim(); } catch (Exception) { } try { File.Delete(ask); } catch (Exception) { } } OpenWindow(); if (opening) return; if (WindowState == FormWindowState.Minimized) WindowState = FormWindowState.Normal; Activate(); UpdateBanner();
        if (pendingScan.Length > 0) { Open("Disco"); if (!working) { string place = pendingScan; pendingScan = ""; ScanDisk(place); } return; } if (!Loaded && !working) Analyze(null, null); DiagnoseIfOld(); NewsIfUpdated();
    }
    protected override void OnShown(EventArgs e)
    {
        base.OnShown(e); Begin(); Badges(); if (pendingScan.Length > 0 && !working) { string place = pendingScan; pendingScan = ""; Open("Disco"); ScanDisk(place); }
        // Los datos suelen llegar detrás del cartel de carga, con la ventana todavía escondida.
        if (!Loaded && !working) Analyze(null, null); if (Live) { DiagnoseIfOld(); NewsIfUpdated(); }
    }
    // La primera vez que se ve la ventana después de actualizar, sin importar cómo se instaló.
    private void NewsIfUpdated()
    {
        System.Version mine; if (newsShown || !Live) return; newsShown = true; if (!System.Version.TryParse(version, out mine)) return; string seen = settings["UltimaVersionVista"] as string ?? ""; if (seen == version) return; Put("UltimaVersionVista", version);
        // Recién instalada no hay novedades que contar: es el momento de preguntar por Gemini, una sola vez. Si dice que no, queda en Asistente. Las versiones hasta la 2.1.2 no anotaban la suya.
        if (!HadSettings) { if (!On("AsistenteAcepto")) Back(ShowTerms); return; } Back(() => ShowNews(seen.Length > 0 ? seen : "2.1.2"));
    }
    private void SavePlace() { try { Rectangle at = WindowState == FormWindowState.Normal ? Bounds : RestoreBounds; Put("Ventana", new Hashtable { { "X", at.X }, { "Y", at.Y }, { "Ancho", at.Width }, { "Alto", at.Height }, { "Maximizada", WindowState == FormWindowState.Maximized } }); } catch (Exception why) { Fault("guardar el lugar", why); } }
    protected override void OnFormClosing(FormClosingEventArgs e)
    {
        base.OnFormClosing(e); if (exiting || e.Cancel) return;
        if (Live && (On("Bandeja") || Tray) && e.CloseReason == CloseReason.UserClosing) { e.Cancel = true; SavePlace(); Hide(); Trim(); if (!trayHint) { trayHint = true; Balloon("Sigo en la bandeja", "Cuido el disco desde acá. Para cerrarme del todo, clic derecho en el ícono › Salir.", ""); } return; }
        // Cerrar en medio de una mudanza de archivos los dejaría a medias.
        if (working && e.CloseReason == CloseReason.UserClosing) { e.Cancel = true; RequestExit(); return; } if (Live) SavePlace();
    }
    protected override void OnFormClosed(FormClosedEventArgs e) { Exit_(); base.OnFormClosed(e); }
    private void RequestExit() { if (!working) { Exit(); return; } exitLater = true; if (tray != null && tray.Visible) Balloon("NitroSweep", "Termino lo que estoy haciendo y me cierro.", ""); statusText.Text = "Termino lo que estoy haciendo y me cierro."; }
    private void Exit() { if (Live && Visible) SavePlace(); exiting = true; Splash.Close(); Close(); Exit_(); if (context != null) context.ExitThread(); }
    private bool ended;
    private void Exit_()
    {
        if (ended) return; ended = exiting = true; foreach (System.Windows.Forms.Timer one in new[] { autoTimer, noteTimer, sleepTimer, loadTimer, openTimer, relayTimer, trimTimer, updateTimer, spikeTimer, installTimer }) one.Stop(); if (asking != null) asking.Stop(); EndOllama(); if (fpsFolder.Length > 0) StopFps(); Try_("cerrar", EndTools); Try_("cerrar", EndPerf);
        // Los que duermen siguen así si queda el guardián. Si me cierro del todo, se despiertan y se deja listo el próximo arranque.
        if (!handing) Try_("cerrar", () => new Profiles(folder).Stop()); if (!handing) Try_("cerrar", () => { WakeAll(); if (!Live) return; List<string> again; new Memory_(folder).Closed(Sleeper.TakeClosed(), DateTime.Now, out again); UseWatch.Save(Path.Combine(folder, "uso-real.txt")); if (Launcher.Length > 0 && On("Bandeja")) SendGuard(); });
        if (Live) Try_("cerrar", SaveDiary); Try_("cerrar", EndGames); ShowSignal.Stop(); HotKey_(false); if (tray != null) { tray.Visible = false; tray.Dispose(); } SlowWatch.Stop(); LeakWatch.Stop(); if (Live && context != null) context.ExitThread();
    }

    // ---- Devolver la memoria

    private void Trim() { trimTimer.Stop(); trimTimer.Start(); }
    private void TrimTick()
    {
        // Con algo en marcha no: al terminar se vuelve a pedir. Con la ventana a la vista espera una pausa: juntar la memoria la frena un instante.
        if (working || quiet.Count > 0) { trimTimer.Stop(); return; } try { if (Visible && Presence.IdleSeconds() < 2) return; } catch (Exception) { } trimTimer.Stop(); try { if (Visible) Frugal.Collect(); else Frugal.Trim(); } catch (Exception) { }
    }
    // En la bandeja cualquier reloj puede volver a traer la memoria: se mira cada minuto y se devuelve cada 5, como mucho.
    // Cada minuto: qué está haciendo la PC y cuánto gasto yo. Las dos cosas salen de lo que ya se mide.
    private readonly SelfWatch selfWatch = new SelfWatch();
    private void OwnPace()
    {
        int factor = selfWatch.Add(!Visible && !working && quiet.Count == 0 && game == null), every = 120000 * factor; if (sleepTimer.Interval != every) sleepTimer.Interval = every; if (!Live || exiting) return;
        bool playing = game != null || fpsFolder.Length > 0 && FpsMeter.Playing != 0; ICollection<string> wanted = Memory_.Texts(settings, "Perfiles"); Quiet("actividad", () => { Activity.Look(playing); return Profiles.Step(folder, wanted, playing); }, now => { if (now == profileNow) return; profileNow = now; ToolsAgain(); });
    }
    private string profileNow = "";
    private void OwnMemory()
    {
        if (Visible || trimTimer.Enabled || DateTime.Now < trimNext) return; bool large; using (Process me = Process.GetCurrentProcess()) large = me.WorkingSet64 >= 83886080 || me.PrivateMemorySize64 >= 157286400; if (!large) return; trimNext = DateTime.Now.AddMinutes(5); Trim();
    }

    // ---- Relevo: en la bandeja se queda el guardián (Guardia.cs), que ocupa una fracción de la memoria. Esta copia se va entera.

    // Un aviso que espera a que vuelvas no frena: lo da el guardián.
    private bool RelayBusy() { return working || aiWait != null || quiet.Count > 0 || opening || exiting || relay != null || toolBusy || game != null || fpsFolder.Length > 0 || gamePanel != null || frameLink != null || finding != null || (update != null && On("ActualizarSolo")) || probe != null || pendingScan.Length > 0 || (note != null && !Away()) || asking != null || Application.OpenForms.Count > 1; }
    private void StartRelay()
    {
        // Contar los FPS es para la partida. Si Windows no pide permiso para volver a hacerlo, no hay por qué quedarse por eso.
        if (frameLink != null && game == null && !panelFree && !Visible && !Raised.Prompts()) StopLink(); if (Visible || Launcher.Length == 0 || !(Tray || On("Bandeja")) || RelayBusy()) return;
        bool due = Watchman.RelayDue(Visible, work != null, guardWork, (DateTime.Now - (hiddenAt == DateTime.MinValue ? born : hiddenAt)).TotalMinutes, wasOpen, !Relayed, chat.Exists(one => one.Mine), Sleeper.Weak || GameBooster.Memory() >= 80); if (!due || Hushed() || (DateTime.Now - relayFailed).TotalHours < 6) return; EventWaitHandle ready_ = null;
        try { SendGuard(); ready_ = Watchman.Signal(@"Local\LimpiadorIA.Relevo"); ready_.Reset(); relay = new Relay_ { Ready = ready_, Since = DateTime.Now, By = Process.Start(new ProcessStartInfo(Launcher, "--guardia") { UseShellExecute = false }) }; relayTimer.Start(); } catch (Exception why) { if (ready_ != null) ready_.Dispose(); relay = null; relayFailed = DateTime.Now; Fault("llamar al guardián", why); }
    }
    // El nuevo ya cargó y espera: recién ahora se va esta. Si te adelantaste a abrirla, o el nuevo no arranca, sigue la de siempre.
    private void EndRelay()
    {
        Relay_ now = relay; if (now == null) { relayTimer.Stop(); return; } bool ready_ = now.Ready.WaitOne(0), late = now.By.HasExited || (DateTime.Now - now.Since).TotalSeconds > 45; if (!ready_ && !late && !Visible && !opening) return; relayTimer.Stop(); relay = null; now.Ready.Dispose();
        if (!ready_ || Visible || RelayBusy()) { try { if (!now.By.HasExited) now.By.Kill(); } catch (Exception) { } if (!ready_ && late) { relayFailed = DateTime.Now; GuardSign(); } return; }
        try { TakeSpikes(); SaveDiary(); UseWatch.Save(Path.Combine(folder, "uso-real.txt")); handing = true; Sleeper.Watch(false); string[] notes = Sleeper.TakeNotes(); if (notes.Length > 0) SleepHabit.Learn(folder, notes, SleepHabit.Band(DateTime.Now)); List<string> again; new Memory_(folder).Closed(Sleeper.TakeClosed(), DateTime.Now, out again); SendGuard(); } catch (Exception why) { handing = false; Fault("dejar al guardián", why); } Exit();
    }

    // Todo lo que el guardián necesita para seguir solo.
    private static string Stamp(DateTime when) { return when == DateTime.MinValue ? "" : when.ToString("o"); }
    private void SendGuard()
    {
        Fresh(); DateTime now = DateTime.Now; if (guardNext == DateTime.MinValue) guardNext = now.AddMinutes(10); LoadDay(); if (sleepPlan == null) sleepPlan = new Dictionary<string, bool>(StringComparer.OrdinalIgnoreCase); var awake = sleepPlan.Where(one => !one.Value).Select(one => one.Key).ToList(); try { awake.AddRange(Programs.ModelFamily()); } catch (Exception) { }
        var carry = new Hashtable { { "Avisados", leaksTold.ToArray() }, { "Salud", Stamp(healthTime) }, { "AvisoVersion", Stamp(updateNotice) }, { "Pista", trayHint }, { "Copias", Stamp(savesTried) }, { "Dia", Stamp(loadDay) }, { "Veces", loadTimes }, { "Liberada", loadFreed }, { "Reposo", Stamp(guardIdle) } };
        string busy = ""; var failed = settings["ActualizacionFallida"] as Hashtable; if (failed != null && Yes_(failed["Ocupado"])) busy = failed["Version"] + "|" + Read_.When(failed["Fecha"]).AddHours(1).Ticks; else if (updateMiss.Length > 0) busy = updateMiss + "|" + updateMissAt.AddHours(1).Ticks;
        Watchman.Hand(folder, version, settings, busy, new Dictionary<string, IEnumerable<string>> { { "control", new[] { guardNext.Ticks.ToString() } }, { "ociosa", new[] { (guardIdle == DateTime.MinValue ? Watchman.IdleFrom(folder, settings, now) : guardIdle).Ticks.ToString() } }, { "visto", guardSeen.Skip(Math.Max(0, guardSeen.Count - 200)) }, { "decidido", sleepPlan.Keys }, { "despierto", awake }, { "dormido", Sleeper.Pack() }, { "memoria", LeakWatch.Save() }, { "relevo", new[] { Data.Write(carry) } }, { "aviso", note == null ? null : new[] { note.Title + "\t" + note.Text } } }, now);
    }
    // Antes de que arranque cualquier reloj: quiénes duermen, qué se avisó ya y lo que el guardián vio mientras tanto.
    private void RestoreRelay()
    {
        Dictionary<string, List<string>> back = Watchman.Back(folder); if (back == null) return; LeakWatch.Load(Watchman.Many(back, "memoria").ToArray()); Sleeper.Configure(Programs.SleepKeep, Programs.Helpers, Programs.Windows, Path.Combine(folder, "dormidos.txt")); Sleeper.Unpack(Watchman.Many(back, "dormido").ToArray()); InstallWatch.Continue(); guardSeen = Watchman.Many(back, "visto");
        string[] why = Watchman.Last(back, "motivo").Split(new[] { '\t' }, 2); wakeFor = why[0]; wakeWhat = why.Length > 1 ? why[1] : ""; LoadDay();
        try
        {
            var carry = Data.Parse(Watchman.Last(GuardFile.Read(Path.Combine(folder, "guardia.txt")), "relevo")) as Hashtable; foreach (object one in Data.Many(carry["Avisados"])) if (one is string) leaksTold.Add((string)one); healthTime = Read_.When(carry["Salud"]); updateNotice = Read_.When(carry["AvisoVersion"]); trayHint = Yes_(carry["Pista"]); savesTried = Read_.When(carry["Copias"]); guardIdle = Read_.When(carry["Reposo"]);
            if (Read_.When(carry["Dia"]).Date == DateTime.Today) { loadTimes = (int)Data.Long(carry["Veces"]); loadFreed = Data.Long(carry["Liberada"]); }
        }
        catch (Exception) { }
        long freed; long.TryParse(Watchman.Last(back, "liberada"), out freed); loadFreed += freed; if (Watchman.Many(back, "renglones").Count > 0) { diary = LoadDiary.Read(folder); diarySaved = DateTime.Now; loadTimes += Watchman.ImportLoad(diary, back); diary.Released(freed, DateTime.Now); }
        if (Watchman.Many(back, "cerrado").Count > 0) { List<string> again; closedNow = new Memory_(folder).Closed(Watchman.Many(back, "cerrado").ToArray(), DateTime.Now, out again); }
        try { guardLast = new DateTime(long.Parse(Watchman.Last(back, "desde"))).ToString("HH:mm") + " – " + new DateTime(long.Parse(Watchman.Last(back, "fecha"))).ToString("HH:mm"); } catch (Exception) { } guardBack = back;
    }
    // Con todo en marcha, hace aquello para lo que lo despertaron. Cuando no quede nada, vuelve el guardián.
    private void ResumeGuard()
    {
        long next; guardNext = long.TryParse(Watchman.Last(GuardFile.Read(Path.Combine(folder, "guardia.txt")), "control"), out next) && next > 0 ? new DateTime(next) : DateTime.MinValue; Dictionary<string, List<string>> back = guardBack; guardBack = null;
        // Lo que juntó se guarda aparte: son varios archivos y nadie lo está esperando.
        if (back != null) { Quiet("guardian", () => { Watchman.Import(folder, back, version); return true; }, done => { }); string[] told = Watchman.Last(back, "aviso").Split(new[] { '\t' }, 2); if (told.Length > 1 && told[1].Length > 0 && note == null) SendNote(told[0], told[1]); }
        if (wakeFor == "control") { guardWork = true; autoTimer.Interval = 3000; autoTimer.Start(); } else if (wakeFor == "version") { updateNext = DateTime.MinValue; UpdateTick(); } else if (wakeFor == "fuga") LeakWarning();
        else if (wakeFor == "memoria") { string[] part = wakeWhat.Split('|'); double spent; if (part.Length > 2 && double.TryParse(part[2], System.Globalization.NumberStyles.Any, System.Globalization.CultureInfo.InvariantCulture, out spent)) { modelSeen[part[0] + "|" + part[1]] = new VideoRoom.Seen { Seconds = spent, Since = DateTime.Now.AddMinutes(-21) }; ReleaseModels(ProcessBoard.Refresh()); } }
        else if (wakeFor == "tecla") { if (wakeWhat == "TeclaActivar") SwitchPanel(); else if (wakeWhat == "TeclaMostrar") TogglePanel(); else if (wakeWhat == "TeclaEsquina") MovePanel(); }
        if (closedNow != null && !Visible) ClosedNotice(closedNow); closedNow = null;
    }

    // ---- El cartel del guardián: con la app abierta la guardia la hace ella; al cerrarla, sigue él.

    private bool GuardOk { get { return On("Bandeja") && (DateTime.Now - relayFailed).TotalHours >= 6; } }
    private string GuardName() { return Idioma.T(!On("Bandeja") ? "Guardián apagado" : GuardOk ? "Guardián activo" : "Guardián con problemas"); }
    private string GuardWhy()
    {
        if (!On("Bandeja")) return "Al cerrar la app no queda nadie cuidando la PC. Para encenderlo, activá el piloto automático."; if (!GuardOk) return "No pudo arrancar la última vez, así que me quedo yo en la bandeja y vuelvo a probar en unas horas. La PC sigue cuidada, pero ocupo más memoria.";
        var does = new List<string> { "avisar si hay una versión nueva" }; if (On("DormirFondo")) does.Add("dormir lo que no usás"); if (On("DormirFondo") && On("CerrarSinUso")) does.Add("cerrar lo que no usás hace días"); if (On("OptimizarSolo")) does.Add("aligerar la carga"); if (On("ModoJuego")) does.Add("detectar cuando abrís un juego");
        return "Está trabajando. Al cerrar la ventana queda en la bandeja ocupando muy poca memoria, y se encarga de: " + string.Join(", ", does.ConvertAll(one => Idioma.T(one)).ToArray()) + "." + (guardLast.Length > 0 ? " Última guardia: " + guardLast + "." : "");
    }
    private void GuardSign() { guard.Name = GuardName(); guard.Width = TextRenderer.MeasureText(guard.Name, guard.Font).Width + S(26); tips.SetToolTip(guard, GuardWhy()); guard.Invalidate(); }
    private void ShowGuard() { GuardSign(); if (!On("Bandeja")) { if (Ask("Guardián apagado", GuardWhy(), "Encender", "Cerrar", null, 540)) { SetAutonomy(true); GuardSign(); } } else Tell(GuardName(), GuardWhy(), 540); }

    // ---- La app de verdad. args: los del programa. Vuelve cuando se cierra del todo.

    public static int Host(string[] args, string folder, string version, bool dark, Icon icon, string news, string exe)
    {
        Predicate<string> has = one => Array.Exists(args, x => string.Equals(x, one, StringComparison.OrdinalIgnoreCase)); Func<string, string> after = one => { int at = Array.FindIndex(args, x => string.Equals(x, one, StringComparison.OrdinalIgnoreCase)); return at >= 0 && at + 1 < args.Length ? args[at + 1] : ""; };
        if (has("--auto")) { try { Records.Free(folder, null); } catch (Exception) { } object clean = Options.Read(folder)["AutoLimpieza"]; if ((clean is bool && (bool)clean) || has("--forzar")) new AutoClean(folder).Run("Programada", null); return 0; }
        // Sin ventana: escribe el informe y termina.
        string report = after("--informe"); if (report.Length > 0) { string file = Path.GetFullPath(report); Directory.CreateDirectory(Path.GetDirectoryName(file)); File.WriteAllText(file, ErrorBook.Report(folder, version, Checkup.Run(folder, null), Hardware.Read()), new System.Text.UTF8Encoding(true)); return 0; }
        bool tray = has("--bandeja"), relayed = has("--relevo"), had = File.Exists(Options.Place(folder)); string place = after("--analizar"); if (!Directory.Exists(place)) place = "";
        using (Mutex only = Watchman.Only(@"Local\LimpiadorIA.Instancia")) using (EventWaitHandle show = Watchman.Signal(@"Local\LimpiadorIA.Mostrar"))
        {
            Func<int, bool> take = wait => { try { return only.WaitOne(wait); } catch (AbandonedMutexException) { return true; } }; Action ready = () => { using (EventWaitHandle by = Watchman.Signal(@"Local\LimpiadorIA.Relevo")) by.Set(); }; bool later = relayed && tray, owned = later;
            // Al reabrirse como administrador espera a que la anterior termine de cerrarse. Lo mismo la que viene a relevar a otra en la bandeja: antes le avisa que ya está lista.
            if (!later) { if (relayed) { ready(); owned = take(60000); } else owned = take(has("--administrador") ? 15000 : 0); }
            // Ya está abierto (quizás en la bandeja): se le pide que se muestre, y qué carpeta abrir si vino del Explorador.
            if (!owned) { if (place.Length > 0) try { File.WriteAllText(Path.Combine(folder, "abrir.txt"), place); } catch (Exception) { } if (!tray) show.Set(); Splash.Close(); return 0; }
            // «Abrirme siempre como administrador». En la bandeja no: Windows no deja pedir permiso al iniciar sesión.
            object admin = Options.Read(folder)["Administrador"]; if (!tray && !relayed && !has("--administrador") && admin is bool && (bool)admin && Preferences.CanElevate() && !Elevated()) { only.ReleaseMutex(); Splash.Close(); try { using (Process.Start(new ProcessStartInfo(exe, "--administrador") { Verb = "runas", UseShellExecute = true })) { } return 0; } catch (Exception) { take(0); } } // Dijiste que no: se abre igual, sin permisos.
            Application.EnableVisualStyles(); MainWindow window = null; Application.ThreadException += (s, e) => { try { ErrorBook.Write(folder, "ventana, " + (window == null || window.page == null ? "" : window.page.Name), e.Exception, version); if (window != null) window.statusText.Text = "Algo falló recién y quedó anotado. Si se repite, mandá el informe desde Diagnóstico."; } catch (Exception) { } };
            using (window = new MainWindow(folder, version, dark, icon) { Live = true, Tray = tray, Relayed = relayed, HadSettings = had, Launcher = exe, News = news, pendingScan = place })
            {
                // En segundo plano se arma primero y releva al final: así el ícono de la bandeja no desaparece mientras carga.
                if (later) { ready(); if (!take(60000)) return 0; } window.context = new ApplicationContext(); window.Begin(); MainWindow here = window; ShowSignal.Start(show, () => here.Try_("mostrar", here.ShowMain));
                // Lo abriste mientras cargaba de fondo.
                if (!tray || window.wakeFor == "abrir") window.OpenWindow(); else { Splash.Close(); window.Trim(); } if (window.wakeFor == "limpiar") window.CleanNow(); if (!window.ended) Application.Run(window.context);
            }
            try { only.ReleaseMutex(); } catch (ApplicationException) { }
        }
        return 0;
    }
}
