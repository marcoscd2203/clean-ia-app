using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Windows.Forms;

// La página Juegos de la ventana en C#: el modo juego, lo que mira en cada partida, la medición de FPS, el perfil de cada juego y las métricas en pantalla. Mismos textos que la versión completa.
public sealed partial class MainWindow
{
    private GameHero gameHero; private ModernButton gameSwitch, gameTweaks, panelFps, panelShow, fixShow; private GameMeter meterCpu, meterMemory, meterQuiet; private ModernList gameList; private FixBoard fixBoard; private TextLabel fixTitle, panelText; private ModernCheck panelOn; private CardPanel panelCard, fixCard; private Panel fixGap; private FlowLayoutPanel panelFlow, gameActions;
    private GameState game; private GameStats gameStats; private readonly System.Windows.Forms.Timer gameTimer = new System.Windows.Forms.Timer { Interval = 5000 }, meterTimer = new System.Windows.Forms.Timer { Interval = 1500 };
    private List<string> knownGames; private DateTime knownTime, notGameTime, gameSwept, fixTime; private string notGame = "", fpsFolder = "", fpsName = ""; private int gameSeen, fpsTried, modelTold, linkTried; private bool linkMine, fpsAuto; private List<FixRow> fixes = new List<FixRow>(); private long videoTotal = -1;
    private FrameLink frameLink; private DateTime frameLinkAt; private GamePanel gamePanel; private int gamePanelId = -1; private bool panelFree; private int panelForceId; private bool panelForceOn; private readonly List<GlobalHotKey> panelKeys = new List<GlobalHotKey>();

    // Lo que se va anotando de la partida: con eso, al terminar, se sabe cómo anduvo.
    private sealed class HeavySum { public double Sum; public HeavyOne One; }
    private sealed class GameStats
    {
        public int Id, Memory, Quieted, Turns, Reviews, Hz = 60; public double Usual; public bool Hard; public readonly List<double> Fps = new List<double>(), Lows = new List<double>(), Heat = new List<double>(); public readonly List<int> Cpu = new List<int>();
        public readonly List<StutterMoment> Moments = new List<StutterMoment>(); public int Stutters = -1; public double VideoNow, DegreesNow;
        public readonly List<GameLook> Looks = new List<GameLook>(); public readonly Dictionary<string, HeavySum> Loads = new Dictionary<string, HeavySum>(StringComparer.OrdinalIgnoreCase);
    }

    // ---- Armado

    private void BuildGames()
    {
        PageInfo info = Array.Find(all, p => p.Name == "Juegos");
        gameHero = new GameHero { Dock = DockStyle.Top, Height = S(152), Scaling = (float)scale, Font = Font_("Body"), HeadingFont = Font_("Title"), SmallFont = Font_("Strong") }; gameSwitch = Main_("Activar modo juego", 0xE945, () => GameAuto(!On("ModoJuego"))); gameSwitch.Tag = "game"; gameTweaks = Button_("Preparar Windows", 0xE713, PrepareGames, 0); gameTweaks.Tag = "game"; gameHero.Controls.AddRange(new Control[] { gameSwitch, gameTweaks }); gameHero.Resize += delegate { HeroShape(); };
        var meters = new TableLayoutPanel { Dock = DockStyle.Top, Height = S(72), ColumnCount = 3, RowCount = 1, Tag = "page" }; Func<string, Color, int, GameMeter> meter = (caption, tone, at) =>
        {
            meters.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 33.33f)); var one = new GameMeter { Caption = Idioma.T(caption), Tone = tone, Number = "—", Font = Font_("Small"), NumberFont = Font_("Section"), Scaling = (float)scale, Dock = DockStyle.Fill, Margin = Pad(at > 0 ? 6 : 0, 0, at < 2 ? 6 : 0, 0) }; meters.Controls.Add(one, at, 0); return one;
        };
        meterCpu = meter("Procesador", GameHero.Cyan, 0); meterMemory = meter("Memoria", GameHero.Violet, 1); meterQuiet = meter("Programas frenados", GameHero.Pink, 2);

        panelCard = Maker.Card(10, ""); panelCard.Dock = DockStyle.Top; panelCard.Height = S(70); panelCard.Padding = Pad(18, 12, 16, 10); panelText = Maker.Label("", Font_("Small"), "muted", false); panelText.Dock = DockStyle.Fill; panelText.AutoEllipsis = true; panelFlow = Maker.Flow(DockStyle.Right); panelFlow.Padding = Pad(12, 4, 0, 0);
        panelOn = Check_("Al jugar", "Body", false, on => { if (On("PanelVisto")) SwitchPanel(); else { ShowPanelDialog(); PanelCard_(); } }); panelOn.Margin = Pad(0, 7, 14, 0);
        panelFps = Button_("Activar FPS", 0xE945, () => { bool ok = StartLink(); ClosePanel(); SyncPanel(); PanelCard_(); statusText.Text = ok ? "Listo: ya puedo contar los FPS." : "Sin el permiso de Windows no puedo contar los FPS."; }, 0); panelShow = Button_("Ver ahora", 0xE91B, TogglePanel, 8); panelFlow.Controls.AddRange(new Control[] { panelOn, panelFps, panelShow, Button_("Configurar…", 0xE713, ShowPanelDialog, 8) });
        TextLabel icon = Maker.Label(((char)0xE9D9).ToString(), Font_("IconBig"), "accent", false); icon.Dock = DockStyle.Left; icon.Width = S(44); icon.TextAlign = ContentAlignment.MiddleLeft; TextLabel title = Maker.Label("Métricas en pantalla", Font_("Strong"), "", false); title.Dock = DockStyle.Top; title.Height = S(22);
        Maker.Stack(panelCard, new Control[] { icon, panelFlow, title, panelText }); panelCard.Resize += delegate { Maker.Compact(panelFlow, panelCard.Width - S(300), false); };

        fixCard = Maker.Card(10, ""); fixCard.Dock = DockStyle.Top; fixCard.Height = S(96); fixCard.Padding = Pad(18, 12, 16, 12); Panel head = Maker.Box(DockStyle.Top, 40, ""); FlowLayoutPanel fixFlow = Maker.Flow(DockStyle.Right); fixShow = Button_("Ver detalle", 0xE8A5, ShowFixes, 0); fixFlow.Controls.AddRange(new Control[] { fixShow, Button_("Entendido", 0xE73E, HideFixes, 8) });
        fixTitle = Maker.Label("Qué arreglé y qué falta", Font_("Section"), "", false); fixTitle.Dock = DockStyle.Fill; fixTitle.TextAlign = ContentAlignment.MiddleLeft; fixTitle.AutoEllipsis = true; Maker.Stack(head, new Control[] { fixFlow, fixTitle });
        fixBoard = new FixBoard { Dock = DockStyle.Fill, Font = Font_("Body"), SmallFont = Font_("Small"), StrongFont = Font_("Strong"), DoneTitle = Idioma.T("Lo que arreglé"), LeftTitle = Idioma.T("Lo que falta"), DoneEmpty = Idioma.T("Todavía nada: se completa solo con el modo juego."), LeftEmpty = Idioma.T("Nada: está todo listo para jugar."), Notice = Idioma.T("Mirando cómo está la PC para jugar…") };
        fixBoard.HeightWanted += delegate { fixCard.Height = fixCard.Padding.Vertical + head.Height + fixBoard.Wanted; }; fixBoard.Click += delegate { if (fixShow.Enabled) ShowFixes(); }; Maker.Stack(fixCard, new Control[] { head, fixBoard }); fixCard.Resize += delegate { Maker.Compact(fixFlow, fixCard.Width - S(260), false); }; fixGap = Maker.Box(DockStyle.Top, 8, ""); fixCard.Visible = fixGap.Visible = settings["ArreglosVistos"] == null;

        Panel bar = Maker.Box(DockStyle.Top, 44, ""); gameActions = Maker.Flow(DockStyle.Right); TextLabel note = Maker.Label("Los marcados activan el modo juego.", Font_("Body"), "muted", false); note.Dock = DockStyle.Fill; note.TextAlign = ContentAlignment.MiddleLeft; note.AutoEllipsis = true;
        ModernButton more = MenuButton("Más", 0xE713, 0, "Qué arreglé y qué falta…", new Action(ShowFixes), "Cerrar al jugar…", new Action(ShowGameClose), "¿Mi PC corre este juego?…", new Action(CheckGame), "Historial por juego…", new Action(() => OpenTool("historial")), "Copia de partidas…", new Action(() => OpenTool("partidas")), "Mover juegos entre discos…", new Action(() => OpenTool("mover")), "Ping por región…", new Action(TestRegions),
            "Métricas en pantalla…", new Action(ShowPanelDialog), "Medir los FPS…", new Action(() => { Open("Diagnóstico"); StartFps(FpsBook.Tests(FpsBook.Read(folder))); }), "Medir y mejorar los juegos solo…", new Action(SwitchFpsAuto), "Juegos quitados…", new Action(ShowHiddenGames));
        gameActions.Controls.AddRange(new Control[] { more, Button_("Perfil del juego…", 0xE8A5, ShowGameProfile, 8), Button_("Agregar un juego", 0xE710, AddGame, 8), Button_("Quitar juego", 0xE738, RemoveGame, 8) }); Maker.Stack(bar, new Control[] { gameActions, note }); bar.Resize += delegate { Maker.Compact(gameActions, bar.Width - S(100), false); };
        CardPanel card = Maker.Card(6, ""); card.Dock = DockStyle.Fill; gameList = List_(new[] { "Juego", "De dónde es", "Última vez", "Con modo juego" }, new[] { 330, 170, 130, 130 }, 3, 0, 10, 800); gameList.Columns[2].TextAlign = HorizontalAlignment.Right; gameList.Dock = DockStyle.Fill; gameList.CheckBoxes = true; gameList.MultiSelect = false; gameList.HideSelection = false; gameList.EmptyText = "Todavía no encontré juegos. Los voy sumando cuando los abras.";
        gameList.KeyDown += delegate(object sender, KeyEventArgs e) { if (e.KeyCode == Keys.Delete) { e.Handled = true; RemoveGame(); } };
        gameList.ItemChecked += delegate(object sender, ItemCheckedEventArgs e) { var row = e.Item.Tag as GameRow; if (filling_ || row == null || row.On == e.Item.Checked) return; row.On = e.Item.Checked; Games.Mark(folder, row.Path, row.On); Fresh(); }; card.Controls.Add(gameList);
        Maker.Stack(info.Body, new Control[] { gameHero, Maker.Box(DockStyle.Top, 12, ""), GeminiCard("Juegos"), gemini["Juegos"].Gap, meters, Maker.Box(DockStyle.Top, 10, ""), fixCard, fixGap, panelCard, Maker.Box(DockStyle.Top, 8, ""), bar, Maker.Box(DockStyle.Top, 6, ""), Maker.Box(DockStyle.Bottom, 12, ""), card }); PageScroll(info.Body, 110); info.Body.Resize += delegate { GameShape(); };
    }
    private void GameShape()
    {
        if (gameHero == null) return; int room = host.ClientSize.Width - host.Padding.Horizontal; int card = S(room < S(740) ? 86 : 70), hero = S(room < S(700) ? 234 : 152); if (panelCard.Height != card) panelCard.Height = card; if (gameHero.Height != hero) gameHero.Height = hero; HeroShape();
    }
    // Angosto: los botones van abajo, uno al lado del otro, y el texto usa todo el ancho.
    private void HeroShape()
    {
        int wide = Math.Max(gameSwitch.Width, gameTweaks.Width), left = gameHero.Width - wide - S(22); if (gameHero.Height > S(180)) { gameSwitch.SetBounds(S(22), S(186), wide, gameSwitch.Height); gameTweaks.SetBounds(S(34) + wide, S(186), wide, gameTweaks.Height); gameHero.TextWidth = gameHero.Width - S(44); gameHero.Foot = S(52); return; }
        gameHero.Foot = 0; gameSwitch.SetBounds(left, S(34), wide, gameSwitch.Height); gameTweaks.SetBounds(left, S(84), wide, gameTweaks.Height); gameHero.TextWidth = left - S(40);
    }
    private void StartGames()
    {
        gameTimer.Tick += delegate { Try_("juegos", GameTick); }; meterTimer.Tick += delegate { if (Visible && page != null && page.Name == "Juegos") GameMeters(); else meterTimer.Stop(); };
        // Si la app se cortó en medio de una partida: sigue si el juego sigue abierto; si no, deja todo como estaba.
        Quiet("juego", () => new GameMode(folder).Repair(), made => { game = made; if (game != null && !On("ModoJuego")) StopMode(); GamesShown(); }); if (On("ModoJuego")) gameTimer.Start(); PanelKeys(true);
    }
    // Al cerrar la ventana de verdad: la partida se deshace y las métricas se van.
    private void EndGames() { gameTimer.Stop(); meterTimer.Stop(); PanelKeys(false); StopLink(); ClosePanel(); GameEyes.Close(); if (game != null) { game = null; new GameMode(folder).Stop(); } }
    private void StopGames()
    {
        gameTimer.Stop(); game = null; ClosePanel(); GamesShown(); Fresh(); Put("Limitados", Array.FindAll(Data.Many(settings["Limitados"]), one => !(one is Hashtable && Yes_(((Hashtable)one)["Solo"])))); LimitTick();
    }
    private void StopMode() { game = null; Quiet("juego", () => new GameMode(folder).Stop(), done => { }); }

    // ---- La página

    private void ShowGames() { FixesAgain(false); FillGames(); GamesShown(); GameBooster.Cpu(); meterTimer.Start(); }
    private void FillGames()
    {
        filling_ = true; gameList.BeginUpdate(); gameList.Items.Clear();
        foreach (GameRow one in Games.List(folder, apps ?? new List<AppInfo>(), false).OrderByDescending(x => x.Last ?? DateTime.MinValue).ThenBy(x => x.Name))
        {
            var item = new ListViewItem(one.Name) { Tag = one, Checked = one.On, ToolTipText = one.Path }; item.SubItems.Add(one.From); Cell(item, one.Last.HasValue ? Data.Age(one.Last.Value.ToString("o")) : "—", one.Last ?? DateTime.MinValue, null); Cell(item, one.Minutes >= 60 ? (one.Minutes / 60.0).ToString("0.#") + " h" : one.Minutes > 0 ? one.Minutes + " min" : "—", one.Minutes, null); gameList.Items.Add(item);
        }
        gameList.EndUpdate(); gameList.FitColumns(); filling_ = false;
    }
    private void GamesShown()
    {
        if (gameHero == null) return; bool on = On("ModoJuego") || game != null; gameHero.Active = game != null; gameHero.State = Idioma.T(game != null ? "EN PARTIDA" : on ? "LISTO PARA JUGAR" : "APAGADO"); gameHero.Heading = game != null ? game.Name : Idioma.T("MODO JUEGO");
        gameHero.Detail = Idioma.T(game != null ? game.Say() : on ? "Abrí cualquier juego: lo detecto y le dejo el procesador, la memoria y la placa de video." : "Toda la PC para el juego: los demás programas esperan su turno, sin cerrarse."); Resize_(gameSwitch, on ? "Apagar modo juego" : "Activar modo juego"); gameSwitch.Accent = !on; gameSwitch.Invalidate(); GameShape(); GameMeters(); SyncPanel(); PanelCard_();
    }
    private void GameMeters() { int cpu = GameBooster.Cpu(), memory = GameBooster.Memory(), slow = game == null ? 0 : game.Quieted; meterCpu.Level = cpu; meterCpu.Number = cpu + " %"; meterMemory.Level = memory; meterMemory.Number = memory + " %"; meterQuiet.Level = Math.Min(100, 2 * slow); meterQuiet.Number = slow.ToString(); }

    private void FixesAgain(bool now)
    {
        // Si había un programa de IA abierto, se mira más seguido: capaz ya lo cerraste.
        int wait = fixes.Exists(one => one.Name == "Programa de IA abierto") ? 1 : 10; if (game != null || (!now && fixes.Count > 0 && (DateTime.Now - fixTime).TotalMinutes < wait)) { FixesShown(); return; }
        fixTime = DateTime.Now; bool apply = On("ModoJuego") && On("MedirFps"); List<string> fresh = new List<string>(); Quiet("arreglos-juego", () => new GameTuning(folder).Fixes(apply, out fresh), rows => { fixes = rows; FixesShown(); if (fresh.Count > 0) statusText.Text = "Preparé Windows para jugar: " + string.Join(", ", fresh.ConvertAll(Idioma.T)) + ". Se deshace desde Optimizar."; });
    }
    // «Entendido» guarda el cartel. Vuelve solo si falta algo que todavía no viste; mientras tanto, está en «Más».
    private void HideFixes() { Put("ArreglosVistos", FixRow.Seen(settings["ArreglosVistos"], fixes)); FixesShown(); statusText.Text = "Guardado: queda en «Más», y vuelve solo si falta algo nuevo."; }
    // Primero lo que hice yo; lo que ya venía bien va después.
    private void FixesShown()
    {
        if (fixBoard == null) return; bool news = FixRow.News(settings["ArreglosVistos"], fixes); Maker.Show(fixCard, news); Maker.Show(fixGap, news); fixShow.Enabled = fixes.Count > 0; if (fixes.Count == 0) return; List<FixRow> done = fixes.FindAll(one => one.State == "Arreglado"), left = fixes.FindAll(one => one.State == "Falta"); done.AddRange(fixes.FindAll(one => one.State == "Bien")); fixTitle.Text = left.Count > 0 ? "Qué arreglé y qué falta" : "Todo listo para jugar";
        Func<List<FixRow>, bool, string[]> of = (rows, name) => rows.ConvertAll(one => Idioma.T(name ? one.Name : one.Text)).ToArray(); fixBoard.SetRows(of(done, true), of(done, false), of(left, true), of(left, false));
    }
    private void ShowFixes()
    {
        if (fixes.Count == 0) return; ModernList list = Told_(new[] { "Qué", "Estado", "Detalle" }, new[] { 260, 150, 470 }, -1, Math.Min(11, fixes.Count + 3), 910); bool pending = fixes.Exists(one => one.Who == "permiso" && one.State == "Falta");
        foreach (string[] part in new[] { new[] { "Falta", "Lo que falta" }, new[] { "Arreglado", "Lo que arreglé" }, new[] { "Bien", "Ya estaba bien" } })
        {
            List<FixRow> mine = fixes.FindAll(one => one.State == part[0]); if (mine.Count == 0) continue; var group = new ListViewGroup(part[0], Idioma.T(part[1])); list.Groups.Add(group);
            foreach (FixRow one in mine) { ListViewItem row = Row_(one.Name, one, Tip(": ", one.Name, one.Text)); row.Group = group; Cell(row, one.State != "Falta" ? "Listo" : one.Who == "app" ? "En la próxima partida" : one.Who == "permiso" ? "Preparar Windows" : "Lo hacés vos", null, one.State == "Falta" ? "Warn" : "Accent"); Cell(row, one.Text, null, "Ink"); list.Items.Add(row); }
        }
        if (Ask("Qué arreglé y qué falta", "Con el modo juego activado, lo que se arregla en Windows lo pongo solo y lo que cambia en cada partida vuelve a como estaba al salir. Lo que queda para vos está en el juego, en el BIOS o en el equipo.", pending ? "Preparar Windows" : "Entendido", pending ? "Cerrar" : "", list, 960) && pending) PrepareGames();
    }

    // ---- El modo juego

    private void EnableGames() { Put("ModoJuego", true); if (!On("Bandeja")) Pilot(true); gameTimer.Start(); FixesAgain(true); GamesShown(); }
    private void GameAuto(bool on)
    {
        if (!on) { Put("ModoJuego", false); gameTimer.Stop(); if (game != null) StopMode(); statusText.Text = "Modo juego apagado."; GamesShown(); return; }
        string text = "Cuando abras un juego, sea de Steam, Epic, Xbox o cualquier otro:\n\n•  Los demás programas, incluidos los ayudantes de Windows, trabajan al mínimo y ceden el procesador y la memoria: el juego pasa siempre primero. También esperan su turno en el disco y la placa de video, y usan unos pocos núcleos aparte.\n•  Si la memoria se está por llenar, les pido la que no usan.\n•  Si ComfyUI u Ollama dejaron un modelo cargado en la placa de video y no están trabajando, les pido que lo suelten. Lo cargan de nuevo cuando los uses.\n•  Cierro los programas que elijas en «Cerrar al jugar», si elegís alguno.\n•  Windows pasa a Alto rendimiento, si estaba en un plan más lento y la compu está enchufada.\n•  Yo no limpio ni analizo nada. Solo te aviso si hay un programa de IA abierto, porque ocupa la placa de video. No lo cierro.\n\nNo toco el juego, así que no molesta a los antitrampas. Discord, OBS, Spotify y los programas de tu placa, sonido y periféricos siguen igual. Al salir vuelve todo a como estaba.";
        if (!On("Bandeja")) text += "\n\nPara enterarme, me quedo en la bandeja: también se activa el piloto automático."; if (!Ask("Modo juego", text, "Activar", "Cancelar", null, 580)) return; EnableGames(); statusText.Text = "Modo juego activado: abrí un juego y me encargo.";
    }
    private void GameTick()
    {
        if (quiet.Contains("fps") && !IsDisposed) SyncPanel(); if (quiet.Contains("juego") || quiet.Contains("fps") || IsDisposed) return;
        if (game != null)
        {
            if (GameBooster.PathOf(game.Id) != game.Path) { Quiet("juego", () => new GameMode(folder).Stop(), done => { game = null; SyncLink(); GamesShown(); if (done != null) statusText.Text = "Terminó " + done.Name + ": dejé todo como estaba."; GameOver(done); }); return; }
            AddSample(); if ((DateTime.Now - gameSwept).TotalSeconds >= 30) Boost(game.Id, game.Path, false); return;
        }
        GameBooster.Front front = GameBooster.Foreground(); if (string.IsNullOrEmpty(front.Path) || front.Id == Process.GetCurrentProcess().Id) { gameSeen = 0; return; }
        // Si adelante sigue lo mismo que recién no era un juego, no hace falta mirarlo de nuevo cada cinco segundos.
        string same = front.Id + "|" + front.Path + "|" + front.FullScreen; if (notGame == same && (DateTime.Now - notGameTime).TotalSeconds < 60) return; if (knownGames == null || (DateTime.Now - knownTime).TotalMinutes >= 10) { knownGames = Games.Known(); knownTime = DateTime.Now; }
        if (!Games.Is(front.Path, front.FullScreen, settings, knownGames)) { gameSeen = 0; notGame = same; notGameTime = DateTime.Now; return; }
        // Dos veces seguidas: una pantalla de presentación no cuenta.
        if (gameSeen != front.Id) { gameSeen = front.Id; return; } if (fpsTried != front.Id) { fpsTried = front.Id; string name = Games.NameOf(front.Path); if (!working && work == null && FpsBook.Due(folder, name, settings)) { FpsBook.Try(folder, name); fpsName = name; RunFps(true); return; } } Boost(front.Id, front.Path, false);
    }
    private void Boost(int id, string path, bool hard) { gameSwept = DateTime.Now; EndWork(); Quiet("juego", () => new GameMode(folder).Start(id, path, false, hard), made =>
    {
        // Lo apagaste mientras lo ponía: se deshace.
        game = made; if (!On("ModoJuego")) { StopMode(); GamesShown(); return; } SyncLink(); GamesShown(); ModelNotice(); }); }
    // Una vez por partida: el programa de IA queda abierto, así que la persona tiene que saberlo.
    private void ModelNotice()
    {
        if (game == null || game.Model == null || modelTold == game.Id) return; modelTold = game.Id; string title = Idioma.T(game.Name + " no va a andar de manera óptima"), text = Idioma.T(Programs.ModelWarning(game.Model));
        // Los avisos de Windows no se ven mientras jugás: va un cartel propio arriba del juego, y el de Windows queda para después.
        try { IntPtr window; using (Process one = Process.GetProcessById(game.Id)) window = one.MainWindowHandle; Screen screen = window != IntPtr.Zero ? Screen.FromHandle(window) : Screen.PrimaryScreen; new GameNotice(title, text, screen.Bounds, (float)screenScale, 12).Show(); } catch (Exception) { } Balloon(title, text, "Juegos");
    }

    // ---- Lo que se mide en cada partida

    // Mientras dura la partida se anota cada 5 segundos cómo anda.
    private void AddSample()
    {
        GameStats s = gameStats; if (s == null || s.Id != game.Id) { s = gameStats = new GameStats { Id = game.Id }; try { foreach (ScreenRates.Rate one in ScreenRates.All()) s.Hz = Math.Max(s.Hz == 60 ? 0 : s.Hz, one.Now); if (s.Hz == 0) s.Hz = 60; s.Usual = GameTuning.Usual(folder, game.Path); } catch (Exception) { } }
        // La temperatura cambia despacio: con mirarla una vez por minuto alcanza.
        if (s.Turns++ % 12 == 0) try { double heat = 0; foreach (HeatProbe.Card one in HeatProbe.Cards()) heat = Math.Max(heat, one.Celsius); if (heat > 0) s.Heat.Add(heat); } catch (Exception) { }
        // Sin las métricas a la vista, nadie más le dice a la otra copia qué juego contar.
        if (frameLink != null && gamePanel == null) frameLink.Target = game.Id;
        // Fuera del juego muchos bajan los FPS a propósito: solo cuenta cuando está adelante.
        if (Counting() && frameLink.Fps > 0 && GameBooster.Foreground().Id == game.Id) { double fps = frameLink.Fps, low = Math.Min(fps, frameLink.Low); s.Fps.Add(fps); if (low > 0) s.Lows.Add(low); if (On("MedirFps")) AddLook(s, fps, low); }
        int busy = GameBooster.Cpu(); AddMoment(s, busy); s.Cpu.Add(busy); s.Memory = Math.Max(s.Memory, GameBooster.Memory()); s.Quieted = Math.Max(s.Quieted, game.Quieted);
    }
    // Cada 5 segundos: los tirones nuevos y cómo está la PC. Lo que pasa con el juego atrás no cuenta.
    private void AddMoment(GameStats s, int busy)
    {
        if (!Counting()) { s.Stutters = -1; return; } int total = frameLink.Stutters, fresh = total - s.Stutters; bool first = s.Stutters < 0 || fresh < 0; s.Stutters = total; if (first || frameLink.Fps <= 0 || GameBooster.Foreground().Id != game.Id) return; if (s.Moments.Count >= 5000) s.Moments.RemoveAt(0);
        s.Moments.Add(new StutterMoment { Count = fresh, Worst = fresh > 0 ? frameLink.Longest : 0, Video = s.VideoNow, Degrees = s.DegreesNow, Memory = GameBooster.Memory(), Cpu = busy });
    }
    // Además de los FPS, qué estaba pasando en la PC: con eso se encuentra la causa si el juego va mal.
    private void AddLook(GameStats s, double fps, double low)
    {
        if (s.Turns % 3 == 1) GameEyes.LookAsync(); string place = Games.FolderOf(game.Path); double others = 0, disk = 0;
        if (s.Turns % 6 == 1)
        {
            foreach (LiveProgram one in ProcessBoard.Last)
            {
                if (one.Kind == "Windows" || Programs.Ours(one.Name) || one.File.StartsWith(place, StringComparison.OrdinalIgnoreCase)) continue; others += one.Cpu; disk += one.Disk; if (one.Cpu < 1) continue;
                HeavySum seen; if (!s.Loads.TryGetValue(one.Name, out seen)) s.Loads[one.Name] = seen = new HeavySum { One = new HeavyOne { Process = one.Name, Name = one.Title, Path = one.File, Mine = one.Mine } }; seen.Sum += one.Cpu;
            }
            // Lo que usaron los demás vale para el medio minuto que pasó.
            LiveProgram top = ProcessBoard.Last.Where(one => one.Kind != "Windows" && !Programs.Ours(one.Name) && !one.File.StartsWith(place, StringComparison.OrdinalIgnoreCase)).OrderByDescending(one => one.Cpu + one.Disk / 1048576).FirstOrDefault(); for (int i = s.Moments.Count - 1; i >= 0 && s.Moments[i].Others < 0; i--) { s.Moments[i].Others = others; s.Moments[i].Disk = disk; if (top != null) s.Moments[i].Program = top.Title.Length > 0 ? top.Title : top.Name; }
            s.Reviews++; ProcessBoard.RefreshAsync();
        }
        if (s.Looks.Count >= 2400) s.Looks.RemoveAt(0); if (videoTotal < 0) try { videoTotal = CardFacts.MemoryOf(""); } catch (Exception) { videoTotal = 0; }
        s.Looks.Add(new GameLook { Fps = fps, Low = low, Video = videoTotal > 0 ? Math.Min(100, 100 * 1073741824.0 * GameEyes.Get("gpu-mem") / videoTotal) : 0, Card = GameEyes.Get("gpu-uso"), Degrees = GameEyes.Get("gpu-temp"), Memory = GameBooster.Memory(), Others = others, Disk = disk });
        s.VideoNow = s.Looks[s.Looks.Count - 1].Video; s.DegreesNow = s.Looks[s.Looks.Count - 1].Degrees;
        // Cada dos minutos de juego se mira cómo viene. Si va mal se aprieta ahí mismo: todo se deshace al salir.
        if (s.Looks.Count % 24 == 0 && GameHealth.Of(GameHealth.Middle(s.Looks.GetRange(s.Looks.Count - 24, 24), s.Hz, s.Usual)).Bad) { s.Hard = true; Boost(game.Id, game.Path, true); }
    }
    // Una partida corta no dice mucho: desde 5 minutos se anota y se revisa.
    private void GameOver(GameEnd done)
    {
        GameStats s = gameStats; gameStats = null; if (done == null || done.Minutes < 5) return; int fps = 0, low = 0, heat = 0, most = 0, cpu = 0;
        if (s != null)
        {
            if (s.Fps.Count > 0) fps = Convert.ToInt32(s.Fps.Average()); if (s.Lows.Count > 0) { List<double> sorted = s.Lows.OrderBy(one => one).ToList(); low = Convert.ToInt32(sorted[sorted.Count / 10]); } if (s.Heat.Count > 0) { heat = Convert.ToInt32(s.Heat.Average()); most = Convert.ToInt32(s.Heat.Max()); } if (s.Cpu.Count > 0) cpu = Convert.ToInt32(s.Cpu.Average());
        }
        if (s != null && s.Moments.Count >= 60) Try_("tirones", () => StutterBook.Add(folder, StutterNote.Of(done.Name, done.Path, done.Minutes, DateTime.Now, s.Moments)));
        bool tune = s != null && On("MedirFps") && s.Looks.Count >= 24; GameLook look = tune ? GameHealth.Middle(s.Looks, s.Hz, s.Usual) : null; var heavy = new List<HeavyOne>(); if (tune) foreach (HeavySum one in s.Loads.Values) { one.One.Cpu = Math.Round(one.Sum / Math.Max(1, s.Reviews), 1); heavy.Add(one.One); }
        string[] worse = null; Quiet("mejorar-juego", () => { var by = new GameTuning(folder); by.AddSession(done.Path, done.Minutes, fps, low, heat, most, DateTime.Now); if (tune) return by.Complete(done.Path, look, heavy); worse = by.Warning(done.Path, DateTime.Now); return null; }, made =>
        {
            if (worse != null) Balloon(worse[0] + " anda peor que antes", worse[1] + ". Tocá para ver el historial.", "Herramientas"); if (made == null) return; if (made.Limit.Count > 0) AddLimits(made.Limit.ConvertAll(one => new ChronicLoad { Name = one.Process, Title = one.Name, Path = one.Path, Mine = true }), true);
            FixesAgain(true); string[] say = made.Say(); if (say != null) { statusText.Text = say[0] + ". " + say[1]; Balloon(say[0], say[1], "Juegos"); }
        });
        AfterGame(done, fps, low, cpu, s == null ? 0 : s.Memory, s == null ? 0 : s.Quieted); if (page != null && page.Name == "Juegos") FillGames();
    }

    // ---- Medir los FPS

    private bool FpsRunning { get { return quiet.Contains("fps"); } }
    private void StartFps(List<FpsTest> tests)
    {
        if (game != null) { Tell("Cerrá el juego primero", "Necesito el permiso de Windows antes de que abras el juego, para no interrumpirte la partida."); return; } if (FpsRunning) { statusText.Text = "Ya estoy midiendo: abrí el juego y jugá normal."; return; } ModernList list = null;
        if (tests != null && tests.Count > 0)
        {
            list = List_(new[] { "Juego", "Cuándo", "Sin modo juego", "Con modo juego" }, new[] { 250, 110, 130, 130 }, 2, 0, Math.Min(5, tests.Count), 640); list.Columns[3].TextAlign = HorizontalAlignment.Right;
            foreach (FpsTest one in tests) { var row = new ListViewItem(one.Name) { ToolTipText = Idioma.T(FpsBook.Say(one)) }; Cell(row, Data.Age(one.Date.ToString("o")), one.Date, null); Cell(row, Convert.ToInt32(one.Without) + " FPS", one.Without, null); Cell(row, Convert.ToInt32(one.With) + " FPS", one.With, null); list.Items.Add(row); }
        }
        string text = "1.  Tocá «Empezar» y aceptá el permiso de Windows: hace falta para contar las imágenes.\n2.  Abrí el juego y entrá a una partida.\n3.  Jugá normal unos cuatro minutos, sin cambiar de ventana.\n\nMientras tanto prendo y apago el modo juego, y comparo. Cuando salgas del juego te aviso cómo dio. No cierro ningún programa."; if (list != null) text = Idioma.T(text) + "\n\n" + Idioma.T("Tus mediciones:");
        if (Ask("Medir los FPS de un juego", text, "Empezar", "Cancelar", list, 690)) RunFps(false);
    }
    // auto: la que se hace sola la primera vez que jugás a algo. Espera más a que pases el menú, y si no sale no molesta: prueba en otra partida.
    private void RunFps(bool auto_)
    {
        fpsAuto = auto_; string root = Path.Combine(folder, "fps"); try { foreach (string old in Directory.GetDirectories(root)) try { Directory.Delete(old, true); } catch (Exception) { } } catch (Exception) { } string place = fpsFolder = Path.Combine(root, Guid.NewGuid().ToString("N")); Directory.CreateDirectory(place);
        Quiet("fps-permiso", () => { string why; try { why = Raised.Ask(folder, "fps-permiso", new object[] { new Hashtable { { "Indice", 0 }, { "Ruta", place } } }).FirstOrDefault() ?? ""; } catch (Exception) { why = "No diste el permiso de Windows, así que no medí nada."; } if (why.Length > 0 && Directory.Exists(place)) File.WriteAllText(Path.Combine(place, "cancelar"), why); return true; }, made => { });
        Quiet("fps", () => { try { return auto_ ? FpsMeter.Measure(folder, place, true, 25, 150, 60) : FpsMeter.Measure(folder, place, false); } catch (Exception fault) { return new FpsAnswer { Why = fault.Message }; } finally { try { File.WriteAllText(Path.Combine(place, "terminar"), ""); } catch (Exception) { } } }, made =>
        {
            fpsFolder = ""; game = null; FpsMeter.Playing = 0; GamesShown(); bool ok = made.Test != null; string text = ok ? FpsBook.Say(made.Test) : made.Why;
            // Queda anotado por qué, en Diagnóstico y en el historial. Avisa una sola vez, cuando ya no va a insistir.
            if (fpsAuto && !ok) { if (FpsBook.Miss(folder, fpsName, text) < 3) return; text = fpsName + ": " + Idioma.T(text) + " " + Idioma.T("Probé tres veces: podés medirlo desde Diagnóstico."); }
            statusText.Text = text; Balloon(ok ? "Listo: medí los FPS" : "No pude medir los FPS", text, "Diagnóstico"); DiagnoseAgain();
        });
        if (auto_) return; statusText.Text = "Abrí el juego cuando quieras: empiezo a medir solo."; if (diagList != null) DiagDetail();
    }
    private void StopFps() { if (fpsFolder.Length > 0) try { File.WriteAllText(Path.Combine(fpsFolder, "cancelar"), "Cancelaste la medición."); } catch (Exception) { } statusText.Text = "Cancelé la medición."; }
    private void SwitchFpsAuto()
    {
        bool on = On("MedirFps"); string text = "Está " + (on ? "activado" : "apagado") + ". Con el modo juego puesto, en cada partida:\n\n•  Cuento los FPS y miro la placa, la memoria y lo que trabaja de fondo.\n•  Si el juego va lento o da tirones, aprieto más ahí mismo. Al salir todo vuelve a como estaba.\n•  Al cerrarlo corrijo lo que falte en Windows, y en la partida siguiente compruebo si sirvió. Si anduvo peor, lo deshago.\n•  La primera vez en cada juego comparo los FPS con y sin modo juego. Son unos seis minutos y se repite una vez por mes. Si en un juego anda peor, ahí no lo uso.\n\nSolo lo hago si Windows no necesita mostrarte su cartel de permiso en medio de la partida.";
        if (Ask("Medir y mejorar los juegos solo", text, on ? "Apagar" : "Activar", "Cancelar", null, 620)) { Put("MedirFps", !on); statusText.Text = on ? "Ya no mido ni corrijo los juegos solo." : "Listo: en cada partida mido los FPS y corrijo lo que pueda."; }
    }

    // ---- Preparar Windows, cerrar al jugar y la lista

    // Lo que queda cambiado para siempre, aparte de lo que se hace en cada partida. Se puede deshacer desde Optimizar.
    private void PrepareGames()
    {
        Do("Mirando qué le saca recursos a los juegos…", () => Games.Missing(folder), some =>
        {
            if (some.Count == 0) { Tell("Windows listo para jugar", "Los ajustes de Windows que ayudan a los juegos ya están hechos. Lo demás lo hago en cada partida."); return; }
            ModernList list = List_(new[] { "Ajuste", "Qué mejora", "Qué se pierde" }, new[] { 250, 340, 270 }, -1, 0, some.Count + 2, 880); list.CheckBoxes = true; list.SmallImageList.ImageSize = new Size(1, S(42)); list.DetailColumn = 1; foreach (TweakState one in some) { var row = new ListViewItem(one.Name) { Tag = one, Checked = true, ToolTipText = Tip("\n", one.Name, one.What, one.Cost) }; row.SubItems.Add(one.What); row.SubItems.Add(one.Cost); list.Items.Add(row); }
            var chosen = new List<TweakState>(); string text = "Windows gasta recursos en esto también mientras jugás. Se cambia una vez y queda; lo podés deshacer desde Optimizar." + (some.Exists(one => one.Admin) ? " Windows te pide permiso una sola vez." : ""); if (!Ask("Preparar Windows para jugar", text, "Preparar", "Cancelar", Picks(list, chosen), 930)) return; if (chosen.Count == 0) { statusText.Text = "No marcaste nada, así que no cambié nada."; return; } List<string> ids = chosen.ConvertAll(one => one.Id);
            Do("Preparando Windows…", () => { var by = new Tweaker(folder); return new object[] { by.Apply(ids, Say), by.States() }; }, made => { TweaksDone((List<TweakResult>)made[0], (List<TweakState>)made[1], "cambié", "cambié"); FixesAgain(true); });
        });
    }
    private void ShowGameClose()
    {
        Fresh(); List<CloseChoice> some = Games.ToClose(settings); if (some.Count == 0) { Tell("Cerrar al jugar", "Ahora no hay programas abiertos para elegir. Abrí los que sueles dejar de fondo y volvé acá."); return; } ModernList list = List_(new[] { "Programa", "Memoria que usa" }, new[] { 420, 160 }, 1, 0, Math.Min(8, some.Count), 620); list.CheckBoxes = true; foreach (CloseChoice one in some) { var row = new ListViewItem(one.Name) { Tag = one, Checked = one.Chosen }; Cell(row, one.Bytes > 0 ? Data.Size(one.Bytes) : "cerrado", one.Bytes, null); list.Items.Add(row); } var chosen = new List<CloseChoice>();
        if (!Ask("Cerrar al jugar", "Marcá los que querés que cierre cuando empieza un juego. Es lo que más memoria libera. Los cierro como si tocaras la X: si hay algo sin guardar, el programa pregunta y queda abierto. Al terminar no los vuelvo a abrir.", "Guardar", "Cancelar", Picks(list, chosen), 670)) return;
        Put("CerrarAlJugar", chosen.ConvertAll(one => one.Process).ToArray()); statusText.Text = chosen.Count == 1 ? "Listo: cierro 1 programa cuando juegues." : chosen.Count > 0 ? "Listo: cierro " + chosen.Count + " programas cuando juegues." : "Listo: no cierro ningún programa.";
    }
    private GameRow GamePicked() { if (gameList.SelectedItems.Count > 0) return (GameRow)gameList.SelectedItems[0].Tag; statusText.Text = "Tocá primero un juego de la lista."; return null; }
    private void AddGame() { using (var pick = new OpenFileDialog { Title = Idioma.T("Elegí el programa del juego"), Filter = Idioma.T("Programas (*.exe)|*.exe") }) { if (pick.ShowDialog(this) != DialogResult.OK) return; Games.Add(folder, pick.FileName); Fresh(); FillGames(); } }
    private void RemoveGame() { GameRow one = GamePicked(); if (one == null) return; Games.Hide(folder, one.Folder, true); Fresh(); FillGames(); statusText.Text = "Quité " + one.Name + " de la lista. Sigue instalado, y lo recuperás en «Más», «Juegos quitados»."; }
    private void ShowHiddenGames()
    {
        List<GameRow> some = Games.List(folder, apps ?? new List<AppInfo>(), true).FindAll(one => one.Hidden).OrderBy(one => one.Name).ToList(); if (some.Count == 0) { statusText.Text = "No quitaste ningún juego de la lista."; return; }
        ModernList list = List_(new[] { "Juego", "De dónde es" }, new[] { 330, 190 }, -1, 0, Math.Min(9, some.Count), 560); list.CheckBoxes = true; foreach (GameRow one in some) { var row = new ListViewItem(one.Name) { Tag = one, ToolTipText = one.Path, Checked = some.Count == 1 }; row.SubItems.Add(one.From); list.Items.Add(row); } var chosen = new List<GameRow>();
        if (!Ask("Juegos quitados", "Marcá los que querés ver otra vez en la lista. Vuelven con sus horas y su perfil.", "Volver a mostrar", "Cancelar", Picks(list, chosen), 610)) return; if (chosen.Count == 0) { statusText.Text = "No marcaste nada, así que no cambié nada."; return; }
        foreach (GameRow one in chosen) Games.Hide(folder, one.Folder, false); Fresh(); if (gameList != null) FillGames(); statusText.Text = chosen.Count == 1 ? chosen[0].Name + " volvió a la lista." : "Volvieron " + chosen.Count + " juegos a la lista.";
    }

    // ---- El perfil de cada juego

    private static readonly string[] fanKeys = { "", "p45", "p60", "p80", "p100" }, fanNames = { "Como siempre", "Lentos · 45 %", "Intermedios · 60 %", "Rápidos · 80 %", "Al máximo · 100 %" }, showKeys = { "", "fps", "todas", "no" }, showNames = { "Como siempre", "Solo los FPS", "Todas", "No mostrarlas" };
    private ModernCombo Choice_(Panel on, string text, int x, int y, int wide, string[] options, int chosen)
    {
        TextLabel name = Maker.Label(text, Font_("Body"), "", false); name.AutoEllipsis = true; name.SetBounds(S(x), S(y + 6), S(wide), S(24)); ModernCombo made = Maker.Combo(184, Font_("Body")); made.Location = new Point(S(x + wide + 8), S(y)); made.AccessibleName = Idioma.T(text); foreach (string one in options) made.Items.Add(Idioma.T(one)); made.SelectedIndex = Math.Max(0, chosen); on.Controls.AddRange(new Control[] { name, made }); return made;
    }
    // A la izquierda, cómo se juega; a la derecha, qué pasa con cada programa.
    private void ShowGameProfile()
    {
        GameRow one = GamePicked(); if (one == null) return; Fresh(); GameProfile own = GameProfile.Read(settings, one.Path); var names = new List<string>(own.Close); names.AddRange(own.Leave); Predicate<string> named = name => names.Exists(x => Programs.Same(x, name)); List<CloseChoice> some = Games.ToClose(settings); foreach (string name in names) if (!some.Exists(x => Programs.Same(x.Process, name))) some.Add(new CloseChoice { Process = name, Name = name }); some = some.OrderByDescending(x => named(x.Process)).ThenByDescending(x => x.Bytes).Take(8).ToList();
        // Lo que esta PC no puede hacer no se ofrece, salvo que ya esté elegido.
        bool fans = own.Fans.Length > 0 || BoardFans.Version >= 2, screens = own.Screen; try { screens = screens || Array.Exists(ScreenRates.All(), x => x.Max > x.Now + 1); } catch (Exception) { } int gpu = Games.TwoCards() ? Games.Gpu(one.Path) : -1;
        Panel panel = Maker.Box(DockStyle.None, 0, ""); int y = 0; ModernCombo show = Choice_(panel, "Métricas en pantalla", 0, y, 176, showNames, Array.IndexOf(showKeys, own.Panel)), fan = null, card = null; y += 40; if (fans) { fan = Choice_(panel, "Ventiladores", 0, y, 176, fanNames, Array.IndexOf(fanKeys, own.Fans)); y += 40; } if (gpu >= 0) { card = Choice_(panel, "Placa de video", 0, y, 176, new[] { "La que elija Windows", "La que gasta menos", "La más potente" }, gpu); y += 40; } y += 6;
        ModernCheck plan = Check_("Windows en Alto rendimiento", "Body", own.Plan, on => { }), hard = Check_("Frenar todo lo demás al máximo", "Body", own.Hard, on => { }), screen = Check_("Monitor a su frecuencia más alta", "Body", own.Screen, on => { }); foreach (ModernCheck check in new[] { plan, hard, screen }) { if (check == screen && !screens) continue; check.Location = new Point(0, S(y)); panel.Controls.Add(check); y += 34; }
        int high = y; y = 0; var each = new List<ModernCombo>(); foreach (CloseChoice x in some) { each.Add(Choice_(panel, x.Name, 408, y, 212, new[] { "Frenarlo", "Cerrarlo", "No tocarlo" }, own.Close.Exists(n => Programs.Same(n, x.Process)) ? 1 : own.Leave.Exists(n => Programs.Same(n, x.Process)) ? 2 : 0)); y += 40; } panel.Size = new Size(S(some.Count > 0 ? 812 : 372), S(Math.Max(high, y)));
        string text = "Se aplica solo cuando abrís este juego, y al salir vuelve todo a como estaba." + (some.Count > 0 ? " «No tocarlo» sirve, por ejemplo, para el que usás para grabar o hablar." : " Para elegir qué hacer con cada programa, abrilos y volvé a entrar."); if (!On("ModoJuego")) text += " Necesita el modo juego activado.";
        // Los valores se leen antes de que el aviso se cierre.
        int s = show.SelectedIndex, f = fan == null ? 0 : fan.SelectedIndex, g = gpu; bool p = own.Plan, h = own.Hard, m = own.Screen; int[] picked = each.ConvertAll(x => x.SelectedIndex).ToArray(); show.SelectedIndexChanged += delegate { s = show.SelectedIndex; }; if (fan != null) fan.SelectedIndexChanged += delegate { f = fan.SelectedIndex; }; if (card != null) card.SelectedIndexChanged += delegate { g = card.SelectedIndex; };
        plan.CheckedChanged += delegate { p = plan.Checked; }; hard.CheckedChanged += delegate { h = hard.Checked; }; screen.CheckedChanged += delegate { m = screen.Checked; }; for (int i = 0; i < each.Count; i++) { int at = i; each[i].SelectedIndexChanged += delegate { picked[at] = each[at].SelectedIndex; }; }
        if (!Ask(one.Name, text, "Guardar", "Cancelar", panel, some.Count > 0 ? 862 : 520)) return; var made = new GameProfile { Plan = p, Hard = h, Screen = m, Fans = fan == null ? own.Fans : fanKeys[f], Panel = showKeys[s] }; for (int i = 0; i < picked.Length; i++) if (picked[i] == 1) made.Close.Add(some[i].Process); else if (picked[i] == 2) made.Leave.Add(some[i].Process); made.Close.Sort(); made.Leave.Sort();
        made.Save(folder, one.Path); if (g >= 0) Games.SetGpu(one.Path, g); Fresh(); FansChanged(); bool denied = (made.Panel == "fps" || made.Panel == "todas") && Raised.Prompts() && !StartLink(); if (game != null) { ClosePanel(); SyncPanel(); }
        statusText.Text = denied ? "Guardé el perfil, pero sin el permiso de Windows las métricas van sin los FPS." : GameProfile.Read(settings, one.Path).Own ? "Listo: guardé el perfil de " + one.Name + "." : "Listo: " + one.Name + " usa lo mismo que los demás juegos.";
    }

    // ---- ¿Mi PC corre este juego? y el ping

    private CardPanel Field_(TextBox box, double h, double v) { var made = new CardPanel { Radius = S(6), Tag = "field", Padding = Pad(h, v, h, v) }; box.BorderStyle = BorderStyle.None; box.Dock = DockStyle.Fill; made.Controls.Add(box); return made; }
    private void CheckGame()
    {
        var box = new TextBox { Font = Font_("Body"), MaxLength = 80, AccessibleName = Idioma.T("Nombre del juego") }; CardPanel field = Field_(box, 10, 8); field.Size = new Size(S(420), S(40)); string name = ""; box.TextChanged += delegate { name = box.Text.Trim(); };
        if (!Ask("¿Mi PC corre este juego?", "Escribí el nombre. Busco en la tienda de Steam qué pide y lo comparo con tu PC. A Steam le llega solo el nombre del juego.", "Buscar", "Cancelar", field, 468)) return; if (name.Length == 0) { statusText.Text = "Escribí el nombre de un juego para buscarlo."; return; }
        Do("Buscando el juego…", () => GameCheck.Find(name), some =>
        {
            if (some.Count == 0) { Tell("No lo encontré", "Ese juego no está en Steam con ese nombre. Probá escribirlo en inglés o más corto."); return; } SteamGame chosen = some[0]; if (some.Count > 1)
            {
                ModernList list = List_(new[] { "Juego" }, new[] { 480 }, -1, 0, some.Count, 520); list.MultiSelect = false; list.HideSelection = false; foreach (SteamGame one in some) list.Items.Add(new ListViewItem(one.Name) { Tag = one }); list.Items[0].Selected = true; list.SelectedIndexChanged += delegate { if (list.SelectedItems.Count > 0) chosen = (SteamGame)list.SelectedItems[0].Tag; }; list.DoubleClick += delegate { list.FindForm().DialogResult = DialogResult.OK; };
                if (!Ask("¿Cuál es?", "Encontré varios. Elegí uno.", "Comparar", "Cancelar", list, 570)) return;
            }
            Do("Comparando con tu PC…", () => GameCheck.Of(chosen), ShowCheck);
        });
    }
    private void ShowCheck(GameCheck made)
    {
        ModernList list = List_(new[] { "Pieza", "Tu PC", "Pide como mínimo", "Recomienda", "Estado" }, new[] { 120, 230, 250, 250, 100 }, -1, 3, Math.Max(2, made.Rows.Count) + 2, 980); list.SmallImageList.ImageSize = new Size(1, S(46)); list.DetailColumn = 3;
        foreach (NeedRow one in made.Rows) { ListViewItem row = Row_(one.Part, one, one.Low + "\n" + one.High); foreach (string text in new[] { one.Mine, one.Low, one.High }) Cell(row, text.Length > 0 ? text : "—", null, "Muted"); Cell(row, one.State, null, one.State == "No llega" ? "Danger" : one.State == "No lo sé" ? "Muted" : "Accent"); list.Items.Add(row); } Ask(made.Name, Idioma.T(made.Text) + "\n\n" + Idioma.T("Es una comparación aproximada con lo que publica el juego en Steam."), "Entendido", "", list, 1030);
    }
    private void TestRegions()
    {
        Do("Midiendo la conexión con cada región…", () => RegionReport.Read(Say), made =>
        {
            ModernList list = List_(new[] { "Región", "Ping", "Para jugar" }, new[] { 280, 110, 150 }, 1, 0, made.Regions.Count, 580); foreach (RegionPing one in made.Regions) { ListViewItem row = Row_(one.Region, one, ""); Cell(row, one.Ms >= 0 ? Convert.ToInt32(one.Ms) + " ms" : "—", one.Ms, "Ink"); Cell(row, one.State, null, one.State == "Excelente" || one.State == "Bien" ? "Accent" : one.State == "Se nota" ? "Warn" : "Muted"); list.Items.Add(row); }
            Ask("Ping por región", Idioma.T("Elegí en el juego la región con menos ping. Medí contra centros de datos de Amazon en cada zona: el servidor de tu juego puede dar un poco distinto.") + "\n\n" + Idioma.T(made.Say()), "Entendido", "", list, 630);
        });
    }

    // ---- Métricas sobre el juego

    private static readonly string[] panelCorners = { "arriba-izquierda", "arriba-derecha", "abajo-izquierda", "abajo-derecha" }, panelFpsData = { "fps", "fps-bajo", "cuadro" }, panelAll = { "fps", "fps-bajo", "cuadro", "gpu-uso", "gpu-temp", "gpu-vent", "gpu-mhz", "gpu-mem", "gpu-watts", "cpu-uso", "cpu-temp", "cpu-mhz", "ram-uso", "ram-gb", "hora" };
    private static readonly float[] panelSizes = { 0.85f, 1f, 1.3f, 1.6f }; private static readonly double[] panelBacks = { 0.82, 0.5, 0 }; private static readonly Color[] panelColors = { Color.FromArgb(177, 156, 255), Color.FromArgb(64, 224, 200), Color.FromArgb(120, 230, 90), Color.FromArgb(255, 160, 60), Color.FromArgb(255, 105, 160), Color.White };
    // Un ejemplo para la vista previa.
    private static Dictionary<string, double> PanelSample() { return new Dictionary<string, double> { { "fps", 144 }, { "fps-bajo", 98 }, { "cuadro", 6.9 }, { "gpu-uso", 97 }, { "gpu-temp", 64 }, { "gpu-vent", 48 }, { "gpu-mhz", 1905 }, { "gpu-mem", 6.2 }, { "gpu-watts", 212 }, { "cpu-uso", 38 }, { "cpu-temp", 61 }, { "cpu-mhz", 4550 }, { "ram-uso", 62 }, { "ram-gb", 9.9 }, { "hora", 1294.7 } }; }
    private static T Pick_<T>(T[] list, object at) { return list[Math.Max(0, Math.Min(list.Length - 1, (int)Data.Long(at)))]; }
    private static PanelLook Look_(Hashtable from) { return new PanelLook { Items = Memory_.Texts(from, "PanelDatos").ToArray(), Corner = from["PanelEsquina"] as string ?? "", Bar = Yes_(from["PanelBarra"]), Size = Pick_(panelSizes, from["PanelTamano"]), Accent = Pick_(panelColors, from["PanelColor"]), Back = Pick_(panelBacks, from["PanelFondo"]) }; }
    private static string KeysText(int keys)
    {
        if ((keys & 0xFFFF) == 0) return Idioma.T("Sin tecla"); var parts = new List<string>(); if ((keys & 0x20000) != 0) parts.Add("Ctrl"); if ((keys & 0x40000) != 0) parts.Add("Alt"); if ((keys & 0x10000) != 0) parts.Add("Shift"); parts.Add(System.Text.RegularExpressions.Regex.Replace(((Keys)(keys & 0xFFFF)).ToString(), @"^D(\d)$", "$1")); return string.Join("+", parts);
    }
    private static bool Yes_(object value) { return value is bool && (bool)value; }
    private static bool WantsFps(Hashtable from) { return Memory_.Texts(from, "PanelDatos").Exists(one => Array.IndexOf(panelFpsData, one) >= 0); }

    private void ShowPanelDialog()
    {
        Fresh(); var choice = new Hashtable(settings, StringComparer.CurrentCultureIgnoreCase); bool seen = On("PanelVisto"); choice["PanelTeclas"] = On("PanelTeclas") || !seen; if (!seen) choice["PanelJuego"] = true; Panel panel = Maker.Box(DockStyle.None, 0, ""); panel.Size = new Size(S(790), S(498)); var values = new Dictionary<string, TextLabel>();
        var picture = new PictureBox { SizeMode = PictureBoxSizeMode.CenterImage, BackColor = Color.FromArgb(15, 12, 28), AccessibleName = Idioma.T("Vista previa") }; picture.SetBounds(0, S(344), S(790), S(152)); Action preview = () => { Image old = picture.Image; picture.Image = GamePanel.Mock(PanelSample(), Look_(choice), (float)scale, picture.Width, picture.Height); if (old != null) old.Dispose(); };
        string[][] columns = { new[] { "=Placa de video", "gpu-uso", "Uso", "gpu-temp", "Temperatura", "gpu-vent", "Ventilador", "gpu-mhz", "Velocidad", "gpu-mem", "Memoria de video", "gpu-watts", "Consumo" }, new[] { "=Juego", "fps", "FPS", "fps-bajo", "FPS mínimos", "cuadro", "Tiempo por imagen", "=Memoria RAM", "ram-uso", "Uso", "ram-gb", "Ocupada" }, new[] { "=Procesador", "cpu-uso", "Uso", "cpu-temp", "Temperatura", "cpu-mhz", "Velocidad", "hora", "Hora" } };
        for (int i = 0; i < 3; i++)
        {
            int y = 0; for (int k = 0; k < columns[i].Length; k++)
            {
                string id = columns[i][k]; if (id[0] == '=') { TextLabel title = Maker.Label(id.Substring(1), Font_("Strong"), "", true); title.Location = new Point(S(266 * i), S(y + 2)); panel.Controls.Add(title); y += 28; continue; }
                if (id == "hora") y += 10; // No es un dato del procesador: va aparte.
                ModernCheck check = Check_(columns[i][++k], "Body", Memory_.Texts(choice, "PanelDatos").Contains(id), on => { List<string> some = Memory_.Texts(choice, "PanelDatos").FindAll(one => one != id); if (on) some.Add(id); choice["PanelDatos"] = some.ToArray(); preview(); }); check.Location = new Point(S(266 * i), S(y));
                TextLabel value = Maker.Label("", Font_("Small"), "muted", false); value.SetBounds(S(266 * i + 168), S(y + 4), S(90), S(20)); value.AutoEllipsis = true; panel.Controls.AddRange(new Control[] { check, value }); values[id] = value; y += 28;
            }
        }
        ModernCheck shown = Check_("Mostrarlas cuando juego", "Body", Yes_(choice["PanelJuego"]), on => choice["PanelJuego"] = on), useKeys = Check_("Usar las teclas", "Body", Yes_(choice["PanelTeclas"]), on => choice["PanelTeclas"] = on); shown.Location = new Point(S(532), S(150)); useKeys.Location = new Point(S(532), S(178)); panel.Controls.AddRange(new Control[] { shown, useKeys }); int x = 0;
        foreach (string[] option in new[] { new[] { "Dónde", "PanelEsquina", "Arriba a la izquierda", "Arriba a la derecha", "Abajo a la izquierda", "Abajo a la derecha" }, new[] { "Forma", "PanelBarra", "Lista", "Barra" }, new[] { "Tamaño", "PanelTamano", "Chico", "Normal", "Grande", "Muy grande" }, new[] { "Color", "PanelColor", "Violeta", "Turquesa", "Verde", "Naranja", "Rosa", "Blanco" }, new[] { "Fondo", "PanelFondo", "Oscuro", "Suave", "Sin fondo" } })
        {
            int width = x > 0 ? 136 : 198; string id = option[1]; TextLabel label = Maker.Label(option[0], Font_("Small"), "muted", true); label.Location = new Point(S(x), S(214)); ModernCombo combo = Maker.Combo(width, Font_("Body")); combo.Location = new Point(S(x), S(234)); combo.AccessibleName = Idioma.T(option[0]); for (int i = 2; i < option.Length; i++) combo.Items.Add(Idioma.T(option[i]));
            combo.SelectedIndex = id == "PanelEsquina" ? Math.Max(0, Array.IndexOf(panelCorners, choice[id] as string)) : id == "PanelBarra" ? (Yes_(choice[id]) ? 1 : 0) : Math.Max(0, Math.Min(combo.Items.Count - 1, (int)Data.Long(choice[id]))); combo.SelectedIndexChanged += delegate { if (id == "PanelEsquina") choice[id] = panelCorners[combo.SelectedIndex]; else if (id == "PanelBarra") choice[id] = combo.SelectedIndex == 1; else choice[id] = combo.SelectedIndex; preview(); }; panel.Controls.AddRange(new Control[] { label, combo }); x += width + 12;
        }
        x = 0; foreach (string[] entry in new[] { new[] { "Activar o apagar", "TeclaActivar" }, new[] { "Mostrar u ocultar", "TeclaMostrar" }, new[] { "Cambiar de esquina", "TeclaEsquina" } })
        {
            string id = entry[1]; TextLabel label = Maker.Label(entry[0], Font_("Small"), "muted", true); label.Location = new Point(S(x), S(278)); var box = new TextBox { ReadOnly = true, Font = Font_("Body"), AccessibleName = Idioma.T(entry[0]), ShortcutsEnabled = false, Text = KeysText((int)Data.Long(choice[id])) };
            box.KeyDown += delegate(object sender, KeyEventArgs e)
            {
                e.SuppressKeyPress = e.Handled = true; int code = (int)e.KeyCode, all_ = (int)e.KeyData; if (Array.IndexOf(new[] { 16, 17, 18, 91, 92, 9 }, code) >= 0) return;
                // Una letra sola no sirve: dejaría de escribirse en los demás programas.
                if (code == 8 || code == 46) all_ = 0; else if ((all_ & 0x60000) == 0 && (code < 112 || code > 135)) { box.Text = Idioma.T("Sumale Ctrl o Alt"); return; } choice[id] = all_; box.Text = KeysText(all_);
            };
            CardPanel field = Field_(box, 10, 7); field.SetBounds(S(x), S(298), S(198), S(34)); panel.Controls.AddRange(new Control[] { label, field }); x += 210;
        }
        TextLabel hint = Maker.Label("Tocá un cuadro\ny apretá las teclas.", Font_("Small"), "muted", true); hint.Location = new Point(S(640), S(298)); panel.Controls.AddRange(new Control[] { hint, picture }); preview(); tips.SetToolTip(values["cpu-temp"], "Windows no da la temperatura del procesador ni los ventiladores del gabinete. La del procesador la da mi lector, que se instala desde Rendimiento; sin él, la tomo de MSI Afterburner o Core Temp, si están abiertos.");
        // Una copia escondida mide mientras tanto, para mostrar al lado de cada dato lo que da en esta PC.
        PanelKeys(false); var probe = new GamePanel(0, new PanelLook(), frameLink, (float)screenScale) { Hushed = true, Probe = true }; var watch = new System.Windows.Forms.Timer { Interval = 1000 };
        watch.Tick += delegate { Dictionary<string, double> data = probe.Last; if (data.Count > 0) foreach (var one in values) { string text = GamePanel.Format(data, one.Key); one.Value.Text = text.Length > 0 ? text : Array.IndexOf(panelFpsData, one.Key) >= 0 ? "al jugar" : one.Key == "cpu-temp" ? "con mi lector" : "no la informa"; } }; watch.Start(); bool ok;
        try { ok = Ask("Métricas en pantalla", "Se ven sobre el juego, en una ventana aparte que deja pasar los clics. Si no aparecen, poné el juego en «ventana sin bordes». Para los FPS, Windows te pide permiso una vez por sesión." + (On("ModoJuego") ? "" : " Para saber cuándo jugás, también activo el modo juego."), "Guardar", "Cancelar", panel, 850); } finally { watch.Dispose(); probe.Close(); probe.Dispose(); if (picture.Image != null) picture.Image.Dispose(); }
        if (!ok) { PanelKeys(true); return; } foreach (string name in new[] { "PanelJuego", "PanelEsquina", "PanelDatos", "PanelBarra", "PanelTamano", "PanelColor", "PanelFondo", "PanelTeclas", "TeclaActivar", "TeclaMostrar", "TeclaEsquina" }) Put(name, choice[name]); Put("PanelVisto", true); bool on_ = On("PanelJuego"); if (on_ && !On("ModoJuego")) EnableGames();
        string note = on_ ? "Listo: abrí un juego y vas a ver las métricas." : "Listo: no muestro las métricas."; if (on_ && WantsFps(settings)) { if (!StartLink()) note = "Muestro las métricas sin los FPS: no diste el permiso de Windows."; } else StopLink(); note = Idioma.T(note); List<string> taken = PanelKeys(true); if (taken.Count > 0) note += " " + Idioma.T("Otro programa ya usa " + string.Join(" y ", taken) + ": elegí otra tecla."); ClosePanel(); SyncPanel(); PanelCard_(); statusText.Text = note;
    }

    // Contar imágenes pide ser administrador: lo hace otra copia de la app, que termina con esta.
    private bool StartLink()
    {
        if (frameLink != null) { if (frameLink.Alive) return true; StopLink(); } Assembly app = Assembly.GetEntryAssembly(); if (app == null) return false; FrameLink link = FrameLink.Create();
        try { using (Process.Start(new ProcessStartInfo(app.Location, "--fps " + link.Name + " " + Process.GetCurrentProcess().Id) { Verb = "runas", UseShellExecute = true, WindowStyle = ProcessWindowStyle.Hidden })) { } } catch (Exception) { link.Dispose(); return false; } frameLink = link; frameLinkAt = DateTime.Now;
        // Si la copia con permiso no arranca (Windows le niega el registro de sucesos), se avisa y vuelve el botón.
        var check = new System.Windows.Forms.Timer { Interval = 11000 }; check.Tick += delegate { check.Dispose(); PanelCard_(); if (frameLink != null && !frameLink.Alive) statusText.Text = "No pude empezar a contar los FPS. Probá de nuevo con «Activar FPS»."; }; check.Start(); return true;
    }
    // La copia con permiso está contando, o acaba de arrancar y todavía no escribió.
    private bool Counting() { return frameLink != null && (frameLink.Alive || (frameLink.Beat == 0 && (DateTime.Now - frameLinkAt).TotalSeconds < 10)); }
    private void StopLink() { if (frameLink == null) return; ClosePanel(); frameLink.Stop = true; frameLink.Dispose(); frameLink = null; }
    // Para contar los FPS sin que haya que pedirlo. Solo si Windows no va a mostrar su cartel en medio de la partida.
    private void SyncLink()
    {
        if (game == null) { if (linkMine) { linkMine = false; if (!panelFree) StopLink(); } GameEyes.Close(); return; } if (frameLink != null || linkTried == game.Id || !On("MedirFps") || Raised.Prompts()) return; linkTried = game.Id; linkMine = StartLink(); if (linkMine) ClosePanel();
    }
    private void ClosePanel() { if (gamePanel != null) { if (gamePanel.Alone && GameBooster.PathOf(gamePanelId) != panelPath) PanelHint(); gamePanel.Close(); gamePanel.Dispose(); gamePanel = null; } gamePanelId = -1; }
    // Lo elegido para todos, o lo del perfil del juego que está abierto. La tecla manda sobre el perfil hasta que termina la partida.
    // En pantalla completa exclusiva las métricas pueden quedar tapadas: se dice cómo arreglarlo, una vez por juego.
    private string panelPath = "";
    private void PanelHint()
    {
        if (panelPath.Length == 0) return; var told = new List<object>(Data.Many(settings["PanelAvisado"])); if (told.Contains(panelPath)) return; told.Add(panelPath); Put("PanelAvisado", told.ToArray());
        Balloon("Métricas en " + Games.NameOf(panelPath), "Si no las viste, poné el juego en «ventana sin bordes» desde sus opciones: usa la pantalla completa exclusiva y las puede tapar.", "Juegos");
    }
    private int PanelId { get { return game != null ? game.Id : FpsMeter.Playing; } }
    private string PanelPath { get { return game != null ? game.Path : FpsMeter.Playing != 0 ? FpsMeter.PlayingPath : ""; } }
    private Hashtable PanelSettings()
    {
        string path = PanelPath; if (path.Length == 0) return settings; var made = new Hashtable(settings, StringComparer.CurrentCultureIgnoreCase); string own = GameProfile.Read(settings, path).Panel; if (own.Length > 0) made["PanelJuego"] = own != "no"; if (own == "fps") made["PanelDatos"] = new[] { "fps", "fps-bajo" }; else if (own == "todas") made["PanelDatos"] = panelAll; if (panelForceId == PanelId) made["PanelJuego"] = panelForceOn; return made;
    }
    // En una partida siguen al juego. Con la tecla también se pueden ver sobre cualquier programa.
    private void SyncPanel()
    {
        Hashtable now = PanelSettings(); int id = PanelId != 0 && Yes_(now["PanelJuego"]) ? PanelId : panelFree ? 0 : -1; if (id == gamePanelId) return; ClosePanel(); if (id < 0) return;
        if (frameLink == null && WantsFps(now) && !Raised.Prompts()) StartLink(); gamePanel = new GamePanel(id, Look_(now), frameLink, (float)screenScale); gamePanelId = id; panelPath = PanelPath;
    }
    private void SwitchPanel()
    {
        if (PanelId != 0 && GameProfile.Read(settings, PanelPath).Panel.Length > 0) { panelForceOn = !Yes_(PanelSettings()["PanelJuego"]); panelForceId = PanelId; SyncPanel(); PanelCard_(); return; } bool on = !On("PanelJuego"); Put("PanelJuego", on); if (on && !On("ModoJuego")) EnableGames();
        // Sin una partida, se ven igual: así se nota que quedaron activadas.
        panelFree = on && PanelId == 0; SyncPanel(); PanelCard_(); statusText.Text = on ? "Métricas activadas: se ven solas al abrir un juego." : "Métricas apagadas.";
    }
    private void TogglePanel() { if (gamePanel != null && PanelId != 0) gamePanel.Toggle(); else { panelFree = !panelFree; SyncPanel(); } PanelCard_(); }
    private void MovePanel() { int at = Array.IndexOf(new[] { "arriba-izquierda", "arriba-derecha", "abajo-derecha", "abajo-izquierda" }, settings["PanelEsquina"] as string); Put("PanelEsquina", at < 0 ? "arriba-derecha" : new[] { "arriba-derecha", "abajo-derecha", "abajo-izquierda", "arriba-izquierda" }[at]); if (gamePanel != null) gamePanel.Apply(Look_(PanelSettings())); }
    // Las teclas andan también adentro del juego. Devuelve las que ya usa otro programa.
    private List<string> PanelKeys(bool on)
    {
        foreach (GlobalHotKey one in panelKeys) one.Dispose(); panelKeys.Clear(); var taken = new List<string>(); if (!on || !On("PanelTeclas")) return taken;
        foreach (var entry in new Dictionary<string, Action> { { "TeclaActivar", SwitchPanel }, { "TeclaMostrar", TogglePanel }, { "TeclaEsquina", MovePanel } })
        {
            int keys = (int)Data.Long(settings[entry.Key]), code = keys & 0xFFFF; if (code == 0) continue; Action act = entry.Value; var hot = new GlobalHotKey(); uint mods = ((keys & 0x40000) != 0 ? 1u : 0) + ((keys & 0x20000) != 0 ? 2u : 0) + ((keys & 0x10000) != 0 ? 4u : 0); if (hot.Register(mods, (Keys)code)) { hot.Pressed += delegate { act(); }; panelKeys.Add(hot); } else { hot.Dispose(); taken.Add(KeysText(keys)); }
        }
        return taken;
    }
    private void PanelCard_()
    {
        if (panelCard == null) return; Hashtable now = PanelSettings(); bool on = Yes_(now["PanelJuego"]), was = filling_; filling_ = true; panelOn.Checked = on; filling_ = was; bool waiting = on && WantsFps(now) && !Counting(); panelFps.Visible = waiting; Maker.Compact(panelFlow, panelCard.Width - S(300), false); Resize_(panelShow, gamePanel != null && !gamePanel.Hushed ? "Ocultar" : "Ver ahora");
        int key = (int)Data.Long(now["TeclaMostrar"]); panelText.Text = waiting ? "Para los FPS falta el permiso de Windows." : Yes_(now["PanelTeclas"]) && key != 0 ? KeysText(key) + " las muestra u oculta." : "FPS, temperaturas y uso de la placa, la CPU y la RAM.";
    }
}
