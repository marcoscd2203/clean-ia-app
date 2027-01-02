using System;
using System.Collections;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Windows.Forms;

// La página Optimizar de la ventana en C#: mismos botones, listas, avisos y textos que la versión completa.
public sealed partial class MainWindow
{
    // Una fila: un ajuste de Windows, una mejora del plan, un programa que se abre solo, uno que trabaja ahora o algo que arreglás vos.
    private sealed class TweakRow
    {
        public string Id = "", Name = "", Kind = "", What = "", Cost = "", State = "", Now = "", Restart = "", Since = "", Icon = "", Group = "", Program = ""; public bool Admin, Changed; public Removable Off;
        public TweakRow() { }
        public TweakRow(TweakState one, string group) { Id = one.Id; Name = one.Name; Kind = one.Group; What = one.What; Cost = one.Cost; State = one.State; Now = one.Now; Restart = one.Restart; Since = one.Since; Admin = one.Admin; Changed = one.Changed; Group = group; }
    }
    private static readonly string[] tweakKinds = { "Todo", "Juegos", "Energía", "Fluidez", "Segundo plano", "Menos ruido", "Privacidad", "Seguridad", "Discos", "Reparar" }, uses = { "juegos", "internet", "oficina" };
    private bool advisedOn; private AppList tweakList; private ModernCombo tweakFilter; private ModernButton tweakView, tweakTools, tweakSecurity, tweakUndo, tweakAdvised, tweakTune, tweakOff, tweakApply; private CardPanel tuneCard, tweakCard; private Panel tuneSide, tweakApplyBox; private FlowLayoutPanel usesFlow; private ScoreRing tuneRing; private TextLabel tuneHead, tuneWhy, tweakTitle, tweakDetail;
    private ModernCheck tuneAuto, tuneSleep, tuneClose; private readonly Dictionary<string, ModernCheck> useChecks = new Dictionary<string, ModernCheck>(); private Dictionary<string, ListViewGroup> tweakGroups; private readonly System.Windows.Forms.Timer boardTimer = new System.Windows.Forms.Timer { Interval = 1500 };
    private bool tweakEasy; private int tuneWide, tuneWidth, boardTurn = -1, tuneTall, detailTall; private SystemAnalysis tune, firstTune; private List<TweakState> tweaks; private Security security; private Hashtable optimizer; private List<Removable> removables; private List<HiddenLimit> limits_ = new List<HiddenLimit>(); private LiveProgram[] board = new LiveProgram[0];

    // Guarda un ajuste en el archivo y en lo que la ventana ya leyó.
    private void Put(string name, object value) { Data.Change(Path.Combine(folder, "ajustes.json"), name, value); settings[name] = value; }
    private void Fresh() { try { settings = Options.Read(folder); } catch (Exception) { } }
    private static string One(int count, string one, string many) { return count == 1 ? one : many; }
    private static string Capital(string text) { return text.Length == 0 ? text : text.Substring(0, 1).ToUpper() + text.Substring(1); }
    private void Launch(string what) { try { using (System.Diagnostics.Process.Start(what)) { } } catch (Exception) { statusText.Text = "No pude abrirlo."; } }
    private bool Wait_() { if (working) statusText.Text = "Esperá a que termine lo que estoy haciendo."; return working; }
    private void Tell(string title, string text, double wide = 468) { Ask(title, text, "Entendido", "", null, wide); }
    private static string Tip(string between, params string[] parts) { return string.Join(between, Array.ConvertAll(Array.FindAll(parts, one => !string.IsNullOrEmpty(one)), one => Idioma.T(one))); }
    private static string Listed<T>(List<T> some, Converter<T, string> name) { return string.Join(", ", some.ConvertAll(name).ToArray()); }

    // ---- Armado

    // Una raya para cambiar el alto de una tarjeta: arrastrar agranda la lista; doble clic la deja como venía.
    private Panel Grip_(DockStyle dock, CardPanel card, string name, Func<int> tall, Action<int> set, Action fit)
    {
        Panel grip = Maker.Box(dock, 10, ""); grip.Cursor = Cursors.SizeNS; int from = -1, was = 0; bool moved = false; int sign = dock == DockStyle.Top ? 1 : -1;
        grip.Paint += delegate(object sender, PaintEventArgs e) { int wide = S(44); using (var brush = new SolidBrush((Color)colors["Border"])) e.Graphics.FillRectangle(brush, (grip.Width - wide) / 2, (grip.Height - S(3)) / 2, wide, S(3)); }; grip.Resize += delegate { grip.Invalidate(); };
        grip.MouseDown += delegate(object sender, MouseEventArgs e) { if (e.Button == MouseButtons.Left) { from = Cursor.Position.Y; was = card.Height; } };
        grip.MouseMove += delegate { if (from < 0) return; int far = sign * (Cursor.Position.Y - from); if (!moved && Math.Abs(far) < 4) return; moved = true; set((int)Math.Max(44, (was + far) / scale)); fit(); };
        grip.MouseUp += delegate { if (moved) Put(name, (long)tall()); from = -1; moved = false; }; grip.DoubleClick += delegate { set(0); Put(name, 0L); fit(); }; tips.SetToolTip(grip, Idioma.T("Arrastrá para agrandar la lista. Doble clic: como venía.")); return grip;
    }
    // La tarjeta de abajo crece con su texto, hasta un tope; o tiene el alto que elegiste.
    private void DetailRoom(TextLabel text, double least, int chosen)
    {
        if (text == null || text.Parent == null || text.Width < 50) return; Control card = text.Parent; int need = TextRenderer.MeasureText(text.Text, text.Font, new Size(text.Width, 0), TextFormatFlags.WordBreak | TextFormatFlags.NoPrefix).Height + S(28) + card.Padding.Vertical;
        int tall = chosen > 0 ? Math.Min(S(320), Math.Max(S(44), S(chosen))) : Math.Min(S(220), Math.Max(S(least), need)); if (card.Height != tall) card.Height = tall;
    }
    private ModernCheck Check_(string text, string font, bool on, Action<bool> changed) { var made = new ModernCheck { UseMnemonic = false, Font = Font_(font), Text = text, AutoSize = true, Checked = on }; made.CheckedChanged += delegate { if (!filling_) changed(made.Checked); }; return made; }

    private void BuildTweaks()
    {
        PageInfo info = Array.Find(all, p => p.Name == "Optimizar"); PageHeader top = Header_(info); top.Subtitle.Text = "Ajustes de Windows con un efecto conocido. Cambio solo lo que marques, y todo se puede deshacer."; tuneTall = (int)Data.Long(settings["AltoResumen"]); detailTall = (int)Data.Long(settings["AltoDetalle"]);
        tweakFilter = Maker.Combo(130, Font_("Body")); tweakFilter.Margin = Pad(0, 1, 0, 0); tweakFilter.AccessibleName = Idioma.T("Tipo de ajuste"); foreach (string one in tweakKinds) tweakFilter.Items.Add(Idioma.T(one)); tweakFilter.SelectedIndex = 0; tweakFilter.SelectedIndexChanged += delegate { if (tweaks != null) FillTweaks(); };
        tweakView = Button_("Ver todos", 0xF0E2, () => { string view = tweakEasy ? "Todo" : "Facil"; Put("VistaOptimizar", view); TweakView(view); }, 8);
        tweakTools = MenuButton("Herramientas", 0xE713, 8, "Aligerar la PC ahora", new Action(() => Lighten(false)), "Preparar para jugar", new Action(() => Lighten(true)), "Informe de la semana", new Action(ShowWeek), "Qué trabaja de fondo", new Action(ShowProcesses), "Qué usa la memoria", new Action(ShowMemory), "Optimizar discos", new Action(ShowDriveOptimize), "Prueba de velocidad…", new Action(() => OpenTool("velocidad")), "Límite por programa…", new Action(() => OpenTool("limites")), "Revisar los ajustes de nuevo", new Action(ScanTweaks), "Volver a activar lo que quité…", new Action(ShowOff), "Apps que vienen con Windows…", new Action(ShowBundled));
        tweakOff = Maker.Button("Quitar procesos", ((char)0xE7E8).ToString(), false, Font_("Body"), Font_("Icon")); tweakOff.Click += delegate { ShowRemovable(); };
        tweakSecurity = MenuButton("Seguridad", 0xEA18, 8, "Defender, actualizaciones y núcleo…", new Action(ShowSecurity), "Excluir una carpeta de Defender…", new Action(ExcludeFolder), "Excluir un archivo de Defender…", new Action(ExcludeFile), "Ver o quitar exclusiones…", new Action(() => Launch("windowsdefender://threatsettings")));
        tweakUndo = Button_("Deshacer", 0xE7A7, UndoTweaks, 8); tweakUndo.Visible = false; top.Actions.Controls.AddRange(new Control[] { tweakFilter, tweakView, tweakSecurity, tweakTools, tweakUndo });
        tweakApply = Maker.Button("Aplicar marcados", ((char)0xE73E).ToString(), true, Font_("Strong"), Font_("Icon")); tweakApply.AutoSize = false; tweakApply.Click += delegate { if (tweakEasy) UseRow(); else ApplyTweaks(); };

        CardPanel card = Maker.Card(6, ""); card.Dock = DockStyle.Fill; tweakList = Rows(new[] { "Ajuste", "Ahora", "Para qué", "Qué cambia" }, new[] { 270, 118, 128, 420 }, new int[0], new[] { 2 }); tweakList.CheckBoxes = true; tweakList.IconSide = 30; tweakList.KeepGroups = true; tweakList.DetailColumn = 3; tweakList.SmallImageList.ImageSize = new Size(1, S(42)); tweakList.EmptyText = "Revisando Windows…"; tweakList.EmptyGlyph = info.Nav.Glyph;
        tweakList.SelectedIndexChanged += delegate { TweakDetail(); }; tweakList.DoubleClick += delegate { if (tweakEasy && tweakApplyBox.Visible && tweakApply.Enabled) UseRow(); }; card.Controls.Add(tweakList);

        // Arriba, lo importante de un vistazo: cómo está la PC, un botón para mejorarla y si trabaja sola.
        tuneCard = Maker.Card(12, ""); tuneCard.Dock = DockStyle.Top; tuneCard.Height = S(112); tuneCard.Padding = Pad(16, 8, 16, 8); Panel ringBox = Maker.Box(DockStyle.Left, 0, ""); ringBox.Width = S(90); tuneRing = new ScoreRing { Font = Font_("Title"), Size = new Size(S(76), S(76)), Location = new Point(0, S(6)) }; ringBox.Controls.Add(tuneRing);
        tuneSide = Maker.Box(DockStyle.Right, 0, ""); tweakTune = Maker.Button("Optimizar ahora", ((char)0xE945).ToString(), true, Font_("Strong"), Font_("Icon")); tweakTune.Margin = Padding.Empty; tweakTune.Click += delegate { Analyze_(); }; 
        tweakAdvised = Maker.Button("Aplicar recomendados", ((char)0xE73E).ToString(), false, Font_("Body"), Font_("Icon")); tweakAdvised.Margin = Padding.Empty; tweakAdvised.Visible = advisedOn = false; tweakAdvised.Click += delegate { UseAdvised(); }; tips.SetToolTip(tweakAdvised, "Aplica de una todos los ajustes de Windows que te convienen, sin marcar uno por uno.");
        foreach (ModernButton one in new[] { tweakTune, tweakAdvised, tweakOff }) { one.AutoSize = false; tuneSide.Controls.Add(one); }
        Panel body = Maker.Box(DockStyle.Fill, 0, ""); tuneHead = Maker.Label("Analizando tu PC…", Font_("Section"), "", false); tuneHead.Dock = DockStyle.Top; tuneHead.Height = S(25); tuneHead.AutoEllipsis = true; tuneWhy = Maker.Label("Miro memoria, procesador, discos y programas de fondo. No cambio nada.", Font_("Small"), "muted", false); tuneWhy.Dock = DockStyle.Top; tuneWhy.Height = S(20); tuneWhy.AutoEllipsis = true;
        tuneWhy.TextChanged += delegate { TuneRoom(); }; tuneWhy.SizeChanged += delegate { if (tuneWhy.Width == tuneWide) return; tuneWide = tuneWhy.Width; if (IsHandleCreated) BeginInvoke(new Action(TuneRoom)); else TuneRoom(); };
        // Los tres pueden ir juntos: el análisis suma lo que le sirve a cada uno y no toca lo que alguno necesita.
        usesFlow = new FlowLayoutPanel { Dock = DockStyle.Top, Height = S(52), WrapContents = true, BackColor = Color.Transparent }; TextLabel asks = Maker.Label("La uso para:", Font_("Small"), "muted", true); asks.Margin = Pad(0, 6, 6, 0); usesFlow.Controls.Add(asks); useChecks.Clear();
        foreach (string one in uses) { useChecks[one] = Check_(one == "juegos" ? "Juegos" : one == "internet" ? "Internet" : "Oficina", "Small", true, on => { var some = new List<string>(); foreach (string use in uses) if (useChecks[use].Checked) some.Add(use); Put("Usos", some.ToArray()); tuneHead.Text = "Analizando de nuevo…"; RefreshTune(); }); useChecks[one].Name = one; }
        tuneAuto = Check_("Optimizar solo", "Small", false, on => AutoOptimize(on, false)); tuneSleep = Check_("Dormir lo que no uso", "Small", false, SetSleep); tuneClose = Check_("Cerrar lo que no uso", "Small", false, on => CloseUnused(on, false));
        foreach (ModernCheck one in new[] { useChecks["juegos"], useChecks["internet"], useChecks["oficina"], tuneAuto, tuneSleep, tuneClose }) { one.Margin = Pad(0, 3, 12, 0); usesFlow.Controls.Add(one); }
        tips.SetToolTip(tuneAuto, "Una vez por día, cuando no usás la compu, analizo y aplico lo que no quita funciones."); tips.SetToolTip(tuneSleep, "La IA elige qué programas sin ventana a la vista conviene dormir: trabajan al mínimo y se despiertan al abrirlos. Funciona mientras esté abierta o en la bandeja."); tips.SetToolTip(tuneClose, "Cierro los programas sin ninguna ventana que no usás hace una semana. Nunca impresoras, la nube, descargas, juegos ni nada que tengas abierto."); tips.SetToolTip(tuneRing, "Baja por lo que pesa en esta PC y por lo que falta ajustar. No es una medida de velocidad.");
        Maker.Stack(body, new Control[] { tuneHead, tuneWhy, usesFlow }); Maker.Stack(tuneCard, new Control[] { ringBox, tuneSide, body });

        // Lo que se pierde con cada ajuste se ve siempre, antes de marcarlo.
        tweakCard = Maker.Card(14, ""); tweakCard.Dock = DockStyle.Bottom; tweakCard.Height = S(58); tweakCard.Padding = Pad(18, 8, 18, 6); tweakTitle = Maker.Label("", Font_("Strong"), "", false); tweakTitle.Dock = DockStyle.Top; tweakTitle.Height = S(22); tweakTitle.AutoEllipsis = true; tweakDetail = Maker.Label("", Font_("Small"), "muted", false); tweakDetail.Dock = DockStyle.Fill; tweakDetail.TextChanged += delegate { DetailRoom(tweakDetail, 58, detailTall); };
        tweakApplyBox = Maker.Box(DockStyle.Right, 0, ""); tweakApplyBox.Controls.Add(tweakApply); Maker.Stack(tweakCard, new Control[] { tweakApplyBox, tweakTitle, tweakDetail });
        Panel gripTop = Grip_(DockStyle.Top, tuneCard, "AltoResumen", () => tuneTall, value => tuneTall = value, TuneRoom), gripLow = Grip_(DockStyle.Bottom, tweakCard, "AltoDetalle", () => detailTall, value => detailTall = value, () => DetailRoom(tweakDetail, 58, detailTall));
        Maker.Stack(info.Body, new Control[] { top.Panel, tuneCard, gripTop, GeminiCard("Optimizar"), gemini["Optimizar"].Gap, Maker.Box(DockStyle.Bottom, 4, ""), tweakCard, gripLow, card }); PageScroll(info.Body, 200); TweakView(settings["VistaOptimizar"] as string ?? "Facil"); foreach (ModernButton one in new[] { tweakTune, tweakOff, tweakApply, tweakUndo, tweakAdvised }) one.Enabled = !working;
        // Mientras la página está a la vista: cada lectura cuesta un milisegundo y se hace aparte.
        boardTimer.Tick += delegate
        {
            if (!Visible || !info.Body.Visible) { boardTimer.Stop(); return; } if (WindowState == FormWindowState.Minimized || !tweakEasy) return;
            if (ProcessBoard.Turn != boardTurn) { boardTurn = ProcessBoard.Turn; board = ProcessBoard.Last; boardTimer.Interval = 4000; UpdateLive(); } ProcessBoard.RefreshAsync();
        };
    }

    // En una ventana angosta los dos botones pasan abajo.
    private void TuneShape()
    {
        if (tuneCard == null) return; int room = host.ClientSize.Width - host.Padding.Horizontal; if (room < 50) return; bool low = room < S(760); tuneWidth = Math.Max(tweakTune.GetPreferredSize(Size.Empty).Width, tweakOff.GetPreferredSize(Size.Empty).Width); if (advisedOn) tuneWidth = Math.Max(tuneWidth, tweakAdvised.GetPreferredSize(Size.Empty).Width); int tall = tweakTune.GetPreferredSize(Size.Empty).Height;
        // «Aplicar recomendados» está solo cuando queda alguno por hacer: a lo ancho va en el medio, y abajo, al lado o en otro renglón.
        int step = tuneWidth + S(12); bool two = low && advisedOn && step * 3 - S(12) > tuneCard.ClientSize.Width - tuneCard.Padding.Horizontal - S(90);
        tuneSide.Dock = low ? DockStyle.Bottom : DockStyle.Right; if (low) tuneSide.Height = S(two ? 89 : 46); else tuneSide.Width = tuneWidth + S(16); tweakTune.SetBounds(low ? 0 : S(16), S(low ? 8 : 7), tuneWidth, tall);
        tweakAdvised.SetBounds(low ? (two ? 0 : step) : S(16), S(low ? (two ? 51 : 8) : 50), tuneWidth, tall); tweakOff.SetBounds(low ? (advisedOn && !two ? step * 2 : step) : S(16), S(low ? 8 : advisedOn ? 93 : 50), tuneWidth, tall); ApplyRoom(); TuneRoom(); DetailRoom(tweakDetail, 58, detailTall);
    }
    private void ApplyRoom() { Size need = tweakApply.GetPreferredSize(Size.Empty); tweakApply.SetBounds(S(16), S(3), need.Width, need.Height); tweakApplyBox.Width = need.Width + S(16); }
    private void TuneRoom()
    {
        if (tuneCard == null || usesFlow == null) return; int line = TextRenderer.MeasureText("Ag", tuneWhy.Font).Height; tuneWhy.Height = S(20) + (tuneWhy.Width > 50 && TextRenderer.MeasureText(tuneWhy.Text, tuneWhy.Font).Width > tuneWhy.Width - 2 ? line : 0);
        // Si no entra todo en un renglón, el segundo empieza en «Optimizar solo».
        if (usesFlow.Width > 50) { ModernCheck last = useChecks["oficina"]; usesFlow.SetFlowBreak(last, false); usesFlow.SetFlowBreak(last, usesFlow.GetPreferredSize(new Size(10000, 0)).Width > usesFlow.Width); usesFlow.Height = usesFlow.GetPreferredSize(new Size(usesFlow.Width, 0)).Height + S(2); }
        int full = Math.Max(S(advisedOn && tuneSide.Dock == DockStyle.Right ? 146 : 100), tuneHead.Height + tuneWhy.Height + usesFlow.Height + tuneCard.Padding.Vertical) + (tuneSide.Dock == DockStyle.Bottom ? tuneSide.Height : 0), tall = tuneTall > 0 ? Math.Min(full, Math.Max(S(44), S(tuneTall))) : full; if (tuneCard.Height != tall) tuneCard.Height = tall;
    }

    // Vista fácil: solo lo que hace «Optimizar ahora» y lo que ya se cambió. La otra muestra todos los ajustes, para elegir uno por uno.
    private void TweakView(string view)
    {
        tweakEasy = view != "Todo"; tweakList.HideChecks = tweakEasy; Resize_(tweakView, tweakEasy ? "Ver todos" : "Vista fácil"); tweakView.Glyph = ((char)(tweakEasy ? 0xF0E2 : 0xE945)).ToString(); tips.SetToolTip(tweakView, tweakEasy ? "Ver todos los ajustes y elegir uno por uno" : "Ver solo lo que te conviene");
        // El filtro sale de la barra, no se esconde: así los demás botones tienen lugar para su texto.
        PageHeader top = Array.Find(all, p => p.Name == "Optimizar").Header; if (tweakEasy) top.Actions.Controls.Remove(tweakFilter); else if (tweakFilter.Parent == null) { top.Actions.Controls.Add(tweakFilter); top.Actions.Controls.SetChildIndex(tweakFilter, 0); Painter.Paint(tweakFilter, colors, dark, null, ""); }
        RoomForActions(top); Maker.Show(tweakApplyBox, !tweakEasy); if (tweaks != null) FillTweaks();
    }

    private void ShowTweaks()
    {
        tweakList.FitColumns(); TuneShape(); TweakDetail(); TuneShown(); if (tune == null) RefreshTune(); RefreshRemovable(); ProcessBoard.RefreshAsync(); boardTimer.Interval = 1500; boardTimer.Start();
    }
    // Revisa en otro hilo, sin trabar los botones: la primera vez que se abre la página y después de cada cambio.
    private void RefreshTune()
    {
        List<StartupEntry> known = starts; Quiet("ajustes", () => { try { return new object[] { SystemAnalysis.Read(folder, known, null), new Tweaker(folder).ReadSecurity(), new Memory_(folder).Read() }; } catch (Exception) { return null; } }, made =>
        {
            if (made == null) { if (tweakList == null) return; tuneHead.Text = "No pude analizar la PC"; tuneWhy.Text = "Tocá «Optimizar ahora» para probar de nuevo."; tweakList.EmptyText = "No pude revisar Windows. Está en Herramientas, «Revisar los ajustes de nuevo»."; tweakList.Invalidate(); return; }
            tune = (SystemAnalysis)made[0]; tweaks = tune.Tweaks; security = (Security)made[1]; optimizer = (Hashtable)made[2]; FillTweaks(); TuneShown(); TuneBanner();
        });
    }
    private void ScanTweaks() { Do("Revisando los ajustes de Windows…", () => { var by = new Tweaker(folder); return new object[] { by.States(), by.ReadSecurity() }; }, made => { tweaks = (List<TweakState>)made[0]; security = (Security)made[1]; FillTweaks(); }); }
    // Los procesos que se abren solos se ven en la misma página. Si no cambió nada, la lista no se mueve.
    private void RefreshRemovable()
    {
        List<AppInfo> known = apps ?? new List<AppInfo>(); Quiet("procesos", () => { var by = new Launchers(folder); return new object[] { by.Removable_(known, by.Find(known)), LimitFacts.Read(null).Check().FindAll(one => one.Bad) }; }, made =>
        {
            Func<string> look = () => (removables == null ? "?" : string.Join("|", removables.ConvertAll(one => one.Id).ToArray())) + "||" + string.Join("|", limits_.ConvertAll(one => one.Id).ToArray()); string was = look(); removables = (List<Removable>)made[0]; limits_ = (List<HiddenLimit>)made[1]; if (tweaks != null && tweakEasy && was != look()) FillTweaks();
        });
    }

    private void TuneShown()
    {
        if (tuneCard == null) return; Fresh(); filling_ = true; tuneAuto.Checked = On("OptimizarSolo"); tuneSleep.Checked = On("DormirFondo"); tuneClose.Checked = On("DormirFondo") && On("CerrarSinUso"); List<string> mine = SystemFacts.UsesOf(settings); foreach (string one in uses) useChecks[one].Checked = mine.Contains(one); filling_ = false; if (tune == null) return;
        int missing = tune.Plan.FindAll(one => one.Marked).Count; bool low = tune.Score < 60; tuneRing.Tag = low ? "warn" : ""; tuneRing.ForeColor = (Color)colors[low ? "Warn" : "Accent"]; tuneRing.Score = tune.Score; string load = Idioma.T(tune.Load.Name); tuneHead.Text = missing > 0 ? "Tu PC está " + load + ": " + missing + One(missing, " mejora", " mejoras") + " para hacer" : "Tu PC está " + load + " y bien ajustada";
        string why = tune.Load.Reasons.Count > 0 ? Capital(string.Join(", ", tune.Load.Reasons.ConvertAll(one => Idioma.T(one)).ToArray())) + "." : Idioma.T("Memoria, procesador y disco con buen margen."), when = optimizer == null ? null : optimizer["Fecha"] as string;
        if (tuneAuto.Checked && !string.IsNullOrEmpty(when)) { int done = Memory_.Texts(optimizer, "Ultimos").Count; why = Idioma.T("Trabajé sola " + Data.Age(when) + ": " + (done > 0 ? "hice " + done + One(done, " mejora", " mejoras") : "no hizo falta cambiar nada") + ".") + " " + why; }
        if (On("DormirFondo") && Sleeper.Count > 0) { int count = Sleeper.Names.Length; why = Idioma.T(count == 1 ? "1 programa duerme." : count + " programas duermen.") + " " + why; } int busy = Sleeper.Yielding.Length; if (On("OptimizarSolo") && busy > 0) why = Idioma.T(busy == 1 ? "1 trabaja fuerte y te cede el paso." : busy + " trabajan fuerte y te ceden el paso.") + " " + why;
        tuneWhy.Text = why; tips.SetToolTip(tuneWhy, why);
    }

    // ---- La lista

    private static TweakRow ProgramRow_(string id, string name, string cost, string now, string how, bool admin, Removable program, string icon) { return new TweakRow { Id = "proceso|" + id, Program = id, Name = name, Kind = how, What = cost, State = "Proceso", Now = now, Admin = admin, Off = program, Icon = icon ?? "" }; }
    // Las filas de la vista fácil: el plan, en el mismo orden que en «Optimizar ahora», y lo que se puede deshacer.
    private List<TweakRow> EasyRows()
    {
        var made = new List<TweakRow>(); if (tune != null) foreach (PlanItem item in tune.Plan)
            {
                TweakState state = tweaks.Find(one => one.Id == item.Id); string group = item.Marked ? "Recomendado" : "Opcional"; if (item.Kind == "Ajuste") { if (state != null && state.State != "Bien") made.Add(new TweakRow(state, group)); continue; }
                made.Add(new TweakRow { Id = item.Id, Name = item.Name, Kind = item.Group, What = item.Cost, State = "Opcional", Now = item.Kind == "Arranque" ? "Se abre solo" : item.Kind == "Limite" ? "Sin límite" : "Apagado", Admin = item.Admin, Group = group });
            }
        foreach (HiddenLimit one in limits_) made.Add(new TweakRow { Id = "vos|" + one.Id, Name = one.Name, Kind = "Rendimiento", What = one.What, Cost = one.Fix, State = "Vos", Now = "Mirar", Group = "Vos" });
        if (removables != null)
        {
            var some = new List<Removable>(removables); some.Sort((a, b) => { int r = (a.Group != "SinUso").CompareTo(b.Group != "SinUso"); if (r == 0) r = (a.Group == "Windows").CompareTo(b.Group == "Windows"); if (r == 0) r = b.Bytes.CompareTo(a.Bytes); return r != 0 ? r : string.Compare(a.Name, b.Name, StringComparison.CurrentCultureIgnoreCase); });
            foreach (Removable one in some) { TweakRow row = ProgramRow_(one.Id, one.Name, one.Cost, one.Bytes > 0 ? Data.Size(one.Bytes) : one.Running ? "Andando" : "Se abre solo", one.How, one.Admin, one, one.Icon); row.Group = "Proceso"; made.Add(row); }
        }
        made.AddRange(LiveRows()); foreach (TweakState one in tweaks) if (one.Changed && one.State == "Bien") made.Add(new TweakRow(one, "Cambiado"));
        // Los que se volvieron a activar ya están arriba, con los que trabajan.
        if (removables != null) { List<OffProgram> off = new Launchers(folder).Off().FindAll(one => !removables.Exists(x => x.Id == one.Id)); off.Sort((a, b) => string.Compare(a.Name, b.Name, StringComparison.CurrentCultureIgnoreCase)); foreach (OffProgram one in off) { TweakRow row = ProgramRow_(one.Id, one.Name, one.Cost, "Quitado", "Proceso", one.Pieces.Exists(x => x.Admin), null, OffIcon(one)); row.Group = "Quitado"; made.Add(row); } }
        return made;
    }
    private static string OffIcon(OffProgram one) { var files = new List<string>(); foreach (Launcher_ x in one.Pieces) if (!files.Contains(x.Program)) files.Add(x.Program); return Launchers.Icon(files, ""); }
    // Lo que está abierto o trabajando ahora mismo. Lo de Windows se ve en «Qué trabaja de fondo». Los que más pesan, y siempre en el mismo orden.
    private List<TweakRow> LiveRows()
    {
        var made = new List<TweakRow>(); var asleep = new List<string>(Sleeper.Names); foreach (string kind in new[] { "Abierto", "Fondo" })
        {
            List<LiveProgram> some = Order.Stable(new List<LiveProgram>(board).FindAll(one => one != null && one.Kind == kind), (a, b) => (b.Memory + 209715200.0 * b.Cpu).CompareTo(a.Memory + 209715200.0 * a.Cpu)); if (some.Count > 12) some.RemoveRange(12, some.Count - 12);
            foreach (LiveProgram one in Order.Stable(some, (a, b) => string.Compare(a.Title, b.Title, StringComparison.CurrentCultureIgnoreCase)))
            {
                TweakRow row = ProgramRow_(one.Name, one.Title, "Procesador " + one.Cpu.ToString("0.0") + " % · Disco " + PerfMonitor.Bytes(one.Disk) + " · " + one.Count + One(one.Count, " proceso", " procesos"), Data.Size(one.Memory), asleep.Exists(x => Programs.Same(x, one.Name)) ? "Dormido" : kind == "Abierto" ? "Con ventana" : !one.Mine ? "Servicio" : "De fondo", false, null, one.Icon);
                row.Id = "vivo|" + one.Name; row.State = "Vivo"; row.Group = kind; made.Add(row);
            }
        }
        return made;
    }
    private ListViewItem TweakItem(TweakRow one)
    {
        // Con Name lleva ícono: solo los programas.
        var item = new ListViewItem(one.Name) { UseItemStyleForSubItems = false, ForeColor = (Color)colors["Ink"], Tag = one, Group = tweakGroups[one.Group], ToolTipText = Tip("\n", one.Name, one.What, one.Cost) }; if (one.Icon.Length > 0) item.Name = one.Id;
        Cell(item, one.Now, null, one.Group == "Recomendado" || one.Group == "Vos" ? "Warn" : one.State == "Bien" ? "Accent" : "Muted"); Cell(item, one.Kind, null, "Muted"); Cell(item, one.What, null, one.State == "Bien" || one.State == "Vivo" ? "Muted" : "Ink"); return item;
    }
    private void TweakIcons() { var keys = new List<string>(); var from = new List<string>(); foreach (ListViewItem one in tweakList.Items) if (one.Name.Length > 0) { keys.Add(one.Name); from.Add(((TweakRow)one.Tag).Icon); } if (keys.Count > 0) tweakList.LoadIcons(keys.ToArray(), from.ToArray(), false); }
    private TweakRow TweakPicked() { return tweakList.SelectedItems.Count == 0 ? null : (TweakRow)tweakList.SelectedItems[0].Tag; }
    private List<TweakRow> TweaksMarked() { var some = new List<TweakRow>(); foreach (ListViewItem one in tweakList.CheckedItems) some.Add((TweakRow)one.Tag); return some; }

    // Cambia los números de las filas que ya están; solo agrega o saca las que cambiaron. Así la lista no salta mientras la mirás.
    private void UpdateLive()
    {
        if (tweaks == null || !tweakEasy || tweakGroups == null) return; List<TweakRow> now = LiveRows(); var gone = new List<ListViewItem>(); var stay = new HashSet<string>();
        foreach (ListViewItem item in tweakList.Items)
        {
            var old = (TweakRow)item.Tag; if (old.State != "Vivo") continue; TweakRow row = now.Find(one => one.Id == old.Id); if (row == null || item.Group != tweakGroups[row.Group]) { gone.Add(item); continue; }
            stay.Add(row.Id); item.Tag = row; string[] texts = { row.Now, row.Kind, row.What }; for (int i = 0; i < 3; i++) if (item.SubItems[i + 1].Text != texts[i]) item.SubItems[i + 1].Text = texts[i];
        }
        List<TweakRow> fresh = now.FindAll(one => !stay.Contains(one.Id)); if (gone.Count > 0 || fresh.Count > 0) { tweakList.BeginUpdate(); try { foreach (ListViewItem one in gone) tweakList.Items.Remove(one); foreach (TweakRow one in fresh) tweakList.Items.Add(TweakItem(one)); } finally { tweakList.EndUpdate(); } tweakList.FitColumns(); TweakIcons(); }
        TweakRow chosen = TweakPicked(); if (chosen != null && chosen.State == "Vivo") TweakDetail();
    }

    private void FillTweaks()
    {
        if (tweakList == null || tweaks == null) return; var marked = new HashSet<string>(TweaksMarked().ConvertAll(one => one.Id)); TweakRow chosen = TweakPicked(); tweakList.BeginUpdate(); tweakList.Items.Clear(); tweakList.Groups.Clear(); tweakGroups = new Dictionary<string, ListViewGroup>(); var order = new List<string>();
        foreach (string[] one in new[] { new[] { "Recomendado", tweakEasy ? "Te conviene: lo hago con «Optimizar ahora»" : "Te conviene cambiarlos" }, new[] { "Vos", "Sugerencias para mejorar el rendimiento: esto lo hacés vos" }, new[] { "Proceso", "Se abren solos: tocá uno para quitarlo" }, new[] { "Abierto", "Programas abiertos ahora" }, new[] { "Fondo", "Trabajando en segundo plano ahora" }, new[] { "Opcional", tweakEasy ? "Para pensarlo: no vienen marcados" : "A gusto tuyo" }, new[] { "Cambiado", "Los cambié yo: se pueden deshacer" }, new[] { "Quitado", "Los quitaste vos: tocá uno para volver a activarlo" }, new[] { "Bien", "Ya están bien" } }) { order.Add(one[0]); tweakGroups[one[0]] = new ListViewGroup(one[0], Idioma.T(one[1])); tweakList.Groups.Add(tweakGroups[one[0]]); }
        string wanted = tweakKinds[Math.Max(0, tweakFilter.SelectedIndex)]; List<TweakRow> rows = tweakEasy ? EasyRows() : tweaks.FindAll(one => wanted == "Todo" || one.Group == wanted).ConvertAll(one => new TweakRow(one, one.State != "Bien" ? one.State : one.Changed ? "Cambiado" : "Bien"));
        foreach (TweakRow one in Order.Stable(rows, (a, b) => order.IndexOf(a.Group).CompareTo(order.IndexOf(b.Group)))) { ListViewItem item = TweakItem(one); if (marked.Contains(one.Id) && (one.State != "Bien" || one.Changed)) item.Checked = true; tweakList.Items.Add(item); if (chosen != null && chosen.Id == one.Id) item.Selected = true; }
        TweakIcons(); tweakList.EmptyText = tweakEasy ? "No hay nada que cambiar: tu PC ya está bien ajustada." : "No hay ajustes de este tipo."; tweakList.EndUpdate(); tweakList.FitColumns(); int advised = tweaks.FindAll(one => one.State == "Recomendado").Count, fine = tweaks.FindAll(one => one.State == "Bien").Count;
        string says = tweakEasy ? "Tocá «Optimizar ahora», o elegí abajo un proceso para quitarlo. Todo se puede deshacer." : (advised == 1 ? "Te conviene cambiar 1 ajuste" : advised > 0 ? "Te conviene cambiar " + advised + " ajustes" : "No hay nada que te convenga cambiar") + "; " + fine + " de " + tweaks.Count + " ya están bien. Cambio solo lo que marques.";
        var off = new List<string>(); if (security != null) { if (security.Modes["defender"] == "apagado" && !security.Other) off.Add("Defender está apagado"); if (security.Modes["actualizaciones"] == "apagadas") off.Add("las actualizaciones están apagadas"); } if (off.Count > 0) says = Idioma.T(Capital(string.Join(" y ", off.ToArray())) + ".") + " " + Idioma.T(says);
        PageHeader top = Array.Find(all, p => p.Name == "Optimizar").Header; top.Subtitle.Text = says; tweakUndo.Visible = tweaks.Exists(one => one.Changed); bool pending = AdvisedNow().Count > 0; if (pending != advisedOn) { tweakAdvised.Visible = advisedOn = pending; TuneShape(); } RoomForActions(top); TweakDetail();
    }

    // Lo que se arregla en otro lado: qué botón lleva hasta ahí. Lo del BIOS no tiene.
    private string LimitDoor(string id, out Action go)
    {
        go = null; if (id == "vos|superposicion") { string file = Path.Combine(Environment.GetEnvironmentVariable("ProgramFiles") ?? "", @"NVIDIA Corporation\NVIDIA App\CEF\NVIDIA App.exe"); if (!File.Exists(file)) return null; go = () => Launch(file); return "Abrir NVIDIA App"; }
        if (id == "vos|discos") { go = ShowDriveOptimize; return "Optimizar discos"; } if (id == "vos|monitor") { go = () => Launch("ms-settings:display-advanced"); return "Abrir Pantalla"; } return null;
    }
    private void TweakDetail()
    {
        if (tweakList == null) return; TweakRow one = TweakPicked(); Action go = null; bool program = tweakEasy && one != null && one.State == "Proceso", live = tweakEasy && one != null && one.State == "Vivo"; string door = tweakEasy && one != null && one.State == "Vos" ? LimitDoor(one.Id, out go) : null;
        tweakApply.Text = !tweakEasy ? "Aplicar marcados" : door ?? (live ? "Ver todos" : program && one.Off == null ? "Volver a activar" : "Quitar"); ApplyRoom(); Maker.Show(tweakApplyBox, door != null || program || live || !tweakEasy);
        if (one == null) { tweakTitle.Text = "Tocá un ajuste para ver qué se pierde"; tweakDetail.Text = (tweakEasy ? "" : "Nada viene marcado. ") + "Antes de cambiar algo anoto cómo estaba, así puedo dejarlo igual."; return; } tweakTitle.Text = one.Name;
        var parts = new List<string> { one.What, one.Cost }; if (one.State != "Bien" && one.Admin) parts.Add("Windows te pide permiso."); if (one.State != "Bien") parts.Add(one.Restart == "equipo" ? "Vale cuando reinicies la compu." : one.Restart == "sesion" ? "Vale cuando cierres la sesión y vuelvas a entrar." : ""); if (one.Changed) parts.Add("Lo cambié yo " + Data.Age(one.Since) + "."); tweakDetail.Text = Tip(" ", parts.ToArray());
    }

    // El botón de abajo, con un proceso elegido: lo quita o lo vuelve a activar.
    private void UseRow()
    {
        TweakRow one = TweakPicked(); if (one == null) return; if (one.State == "Vivo") { ShowProcesses(); return; } if (one.State == "Vos") { Action go; if (LimitDoor(one.Id, out go) != null) go(); return; } if (one.State != "Proceso" || Wait_()) return; if (one.Off == null) { TurnOnPrograms(new List<string> { one.Program }); return; }
        if (Ask("Quitar " + one.Name, one.What + "\n\nLo cierro y no se vuelve a abrir solo hasta que vos quieras. No lo desinstalo: queda en esta misma lista para volver a activarlo." + (one.Admin ? " Windows te pide permiso." : ""), "Quitar", "Cancelar", null, 468)) TurnOffPrograms(new List<Removable> { one.Off });
    }

    // ---- Aplicar y deshacer ajustes

    private static string Failed<T>(List<T> bad, Converter<T, string> name, Converter<T, string> why) { return bad.Count == 0 ? "" : " No pude con " + string.Join(", ", bad.ConvertAll(one => name(one) + " (" + why(one) + ")").ToArray()) + "."; }
    // El resultado de aplicar o deshacer, en una línea.
    private static string TweakText(List<TweakResult> results, string one, string many)
    {
        List<TweakResult> ok = results.FindAll(x => x.Ok), bad = results.FindAll(x => !x.Ok); string text = Idioma.T(ok.Count == 1 ? "Listo: " + one + " 1 ajuste." : ok.Count > 0 ? "Listo: " + many + " " + ok.Count + " ajustes." : "No cambió nada.");
        if (ok.Exists(x => x.Restart == "equipo")) text += " " + Idioma.T("Reiniciá la compu para terminar."); else if (ok.Exists(x => x.Restart == "sesion")) text += " " + Idioma.T("Cerrá la sesión y volvé a entrar para terminar."); text += Failed(bad, x => Idioma.T(x.Name), x => Idioma.T(x.Why)); TweakResult point = results.Find(x => x.Point.Length > 0); if (point != null) { string says = SystemPoint.Say(point.Point); if (says.Length > 0) text += " " + Idioma.T(says); } return text;
    }
    private void TweaksDone(List<TweakResult> results, List<TweakState> now, string one, string many) { tweaks = now; if (tweakList != null) { foreach (ListViewItem item in tweakList.Items) item.Checked = false; FillTweaks(); } RefreshTune(); statusText.Text = TweakText(results, one, many); }

    private void ApplyTweaks()
    {
        List<TweakRow> some = TweaksMarked().FindAll(one => one.State != "Bien"); if (some.Count == 0) { statusText.Text = "Marcá al menos un ajuste para cambiar."; return; } if (Wait_()) return;
        ChangeTweaks(some.ConvertAll(one => new TweakState { Id = one.Id, Name = one.Name, Cost = one.Cost, Admin = one.Admin }), some.Count == 1 ? "Cambiar 1 ajuste" : "Cambiar " + some.Count + " ajustes", "Cambiar");
    }
    // Todos los recomendados de una. Si la página recién se abre, primero analiza.
    private void UseAdvised()
    {
        if (Wait_()) return; if (tune != null && tweaks != null) { ApplyAdvised(); return; } if (apps == null || starts == null) { statusText.Text = "Esperá a que termine de analizar los programas."; return; }
        List<StartupEntry> known = starts; Do("Analizando tu PC…", () => SystemAnalysis.Read(folder, known, Say), made => { tune = made; tweaks = made.Tweaks; if (tweakList != null) { FillTweaks(); TuneShown(); } ApplyAdvised(); });
    }
    private List<TweakState> AdvisedNow() { return SystemAnalysis.Advised(tune, tweaks, Memory_.Texts(new Memory_(folder).Read(), "Rechazados")); }
    private void ApplyAdvised()
    {
        List<TweakState> some = AdvisedNow(); if (some.Count == 0) { statusText.Text = "Los ajustes recomendados ya están hechos."; return; }
        ChangeTweaks(some, some.Count == 1 ? "Aplicar 1 ajuste recomendado" : "Aplicar " + some.Count + " ajustes recomendados", "Aplicar");
    }
    private void ChangeTweaks(List<TweakState> some, string heading, string yes)
    {
        string note = "Anoto cómo está cada uno: lo podés deshacer desde esta página.", text; ModernList list = null;
        if (some.Count <= 6) text = string.Join("\n", some.ConvertAll(one => "•  " + Idioma.T(one.Name) + ": " + Idioma.T(one.Cost)).ToArray()) + "\n\n" + Idioma.T(note);
        // Muchos no entran como texto: van en una lista que se desplaza.
        else { text = Idioma.T("Mirá qué se pierde con cada uno.") + " " + Idioma.T(note); list = List_(new[] { "Ajuste", "Qué se pierde" }, new[] { 260, 530 }, -1, 0, some.Count + 3, 820); list.DetailColumn = 1; list.SmallImageList.ImageSize = new Size(1, S(42)); foreach (TweakState one in some) { var row = new ListViewItem(one.Name) { ToolTipText = Tip(": ", one.Name, one.Cost) }; row.SubItems.Add(one.Cost); list.Items.Add(row); } }
        if (some.Exists(one => one.Admin)) text += " " + Idioma.T("Windows te pide permiso una sola vez."); if (!Ask(heading, text, yes, "Cancelar", list, list != null ? 870 : 600)) return;
        List<string> ids = some.ConvertAll(one => one.Id); Do("Cambiando los ajustes…", () => { var by = new Tweaker(folder); List<TweakResult> done = by.Apply(ids, Say); return new object[] { done, by.States() }; }, made => TweaksDone((List<TweakResult>)made[0], (List<TweakState>)made[1], "cambié", "cambié"));
    }
    // Qué deshacer, de todo lo que cambió la app. Si había una fila elegida, viene marcada solo esa.
    private List<string> PickUndo(List<string> marked)
    {
        List<TweakState> some = tweaks.FindAll(one => one.Changed); var chosen = new List<string>(); if (some.Count == 0) return chosen; ModernList list = List_(new[] { "Ajuste", "Cuándo lo cambié", "Qué hace" }, new[] { 300, 170, 330 }, -1, 0, Math.Min(6, some.Count) + 2, 820); list.CheckBoxes = true; list.DetailColumn = 2; list.SmallImageList.ImageSize = new Size(1, S(42));
        foreach (TweakState one in some) { var row = new ListViewItem(one.Name) { Tag = one.Id, ToolTipText = Idioma.T(one.What), Checked = marked.Contains(one.Id) }; row.SubItems.Add(Data.Age(one.Since)); row.SubItems.Add(one.What); list.Items.Add(row); }
        if (!Ask("Deshacer cambios", "Marcá lo que querés dejar como estaba antes.", "Deshacer", "Cancelar", Picks(list, chosen), 870)) chosen.Clear(); return chosen;
    }
    // Mantiene en chosen lo que está marcado: al cerrarse el aviso la lista ya no existe.
    private static ModernList Picks<T>(ModernList list, List<T> chosen) { Action read = () => { chosen.Clear(); foreach (ListViewItem one in list.Items) if (one.Checked && one.Tag is T) chosen.Add((T)one.Tag); }; read(); list.ItemChecked += delegate { read(); }; return list; }

    private void UndoTweaks()
    {
        if (tweaks == null || Wait_()) return; List<string> ids = TweaksMarked().FindAll(one => one.Changed).ConvertAll(one => one.Id); if (tweakEasy || ids.Count == 0) { ids = PickUndo(ids); if (ids.Count == 0) { statusText.Text = "No deshice nada."; return; } } int level = tune == null ? 0 : tune.Load.Level;
        Do("Dejando los ajustes como estaban…", () =>
        {
            var by = new Tweaker(folder); List<TweakResult> done = by.Undo(ids, Say); List<TweakState> now = by.States(); List<string> back = done.FindAll(one => one.Ok).ConvertAll(one => one.Id);
            // Lo que deshacés no lo vuelve a poner solo, y la IA lo aprende.
            SystemAnalysis.Learn(folder, now.FindAll(one => back.Contains(one.Id)).ConvertAll(one => new PlanItem { Kind = "Ajuste", Id = one.Id, Group = one.Group }), new List<string>(), level); new Memory_(folder).Reject(back); return new object[] { done, now };
        }, made => TweaksDone((List<TweakResult>)made[0], (List<TweakState>)made[1], "dejé como estaba", "dejé como estaban"));
    }

    // ---- Analizar mi PC

    private void Analyze_()
    {
        if (apps == null || starts == null) { statusText.Text = "Esperá a que termine de analizar los programas."; return; } HideTuneBanner(false); List<StartupEntry> known = starts; Do("Analizando tu PC…", () => SystemAnalysis.Read(folder, known, Say), made => { tune = made; tweaks = made.Tweaks; FillTweaks(); TuneShown(); GeminiReview("optimizar", 0.5); ShowAnalysis(made); });
    }
    private void ShowAnalysis(SystemAnalysis made)
    {
        SystemFacts facts = made.Facts; string load = Idioma.T(made.Load.Name), reasons = string.Join(", ", made.Load.Reasons.ConvertAll(one => Idioma.T(one)).ToArray());
        string text = facts.Windows + " · " + Idioma.T(Data.Size(facts.Ram) + " de memoria") + " · " + Idioma.T(facts.Cores + " hilos") + " · " + Idioma.T("Windows en " + (facts.Disk.Length > 0 ? facts.Disk : "disco") + " con " + facts.DiskFree + " % libre.") + "\n" + Idioma.T("Tu PC está " + load + ".").TrimEnd('.') + (reasons.Length > 0 ? ": " + reasons : "") + "."; foreach (string one in made.Tips) text += "\n•  " + Idioma.T(one);
        List<PlanItem> plan = made.Plan; if (plan.Count == 0) { if (Ask("Análisis de tu PC", text + "\n\n" + Idioma.T("Los ajustes que convienen ya están hechos. Igual puedo aligerar lo que está andando ahora."), "Aligerar ahora", "Cerrar", null, 620)) Lighten(false); return; }
        text += "\n\n" + Idioma.T("Marqué lo que te conviene. No toco la Microsoft Store, tus programas, Defender ni las actualizaciones. Todo se puede deshacer.") + " " + Idioma.T(made.WithAI ? "La IA ya tuvo en cuenta lo que elegiste antes." : made.Installed ? "La IA aprende de lo que dejes marcado." : "Si instalás la IA local en Ajustes, aprende de lo que elijas.");
        ModernList list = List_(new[] { "Mejora", "Para qué", "Qué se pierde" }, new[] { 290, 120, 410 }, -1, 0, Math.Min(6, plan.Count) + 2, 850); list.CheckBoxes = true; list.DetailColumn = 2; list.SmallImageList.ImageSize = new Size(1, S(42)); var chosen = new List<PlanItem>();
        foreach (PlanItem one in plan) { var row = new ListViewItem(one.Name) { Tag = one, Checked = one.Marked, ToolTipText = Tip(": ", one.Name, one.Cost) }; row.SubItems.Add(one.Group); row.SubItems.Add(one.Cost); list.Items.Add(row); }
        if (!Ask("Análisis de tu PC", text, "Optimizar ahora", "Cancelar", Picks(list, chosen), 900)) return; if (chosen.Count == 0) { statusText.Text = "No marcaste nada, así que no cambié nada."; return; } List<string> ids = chosen.ConvertAll(one => one.Id);
        Do("Optimizando tu PC…", () => { List<TweakResult> done = SystemAnalysis.Apply(folder, plan, ids, made.Load.Level, Say); return new object[] { done, new Tweaker(folder).States() }; }, answer =>
        {
            var done = (List<TweakResult>)answer[0]; bool begins = done.Exists(one => one.Id.Length == 0); List<PlanItem> limits = chosen.FindAll(one => one.Kind == "Limite"); if (limits.Count > 0) { AddLimits(limits.ConvertAll(one => one.Limit)); foreach (PlanItem one in limits) done.Add(new TweakResult { Name = one.Name }); }
            if (ids.Contains("solo")) { AutoOptimize(true, true); done.Add(new TweakResult { Name = "Revisar la carga cada tanto" }); } if (ids.Contains("cerrar")) { CloseUnused(true, true); done.Add(new TweakResult { Name = "Cerrar lo que no uso" }); } if (ids.Contains("dormir")) { SetSleep(true); done.Add(new TweakResult { Name = "Dormir lo que no uso" }); }
            TweaksDone(done, (List<TweakState>)answer[1], "hice", "hice"); string text_ = statusText.Text; Action end = () => { if (begins) { afterScan = text_; ScanApps(); } else statusText.Text = text_; };
            // Los cambios de Windows rinden de a poco; lo que está andando se aligera ya, y se cuenta lo medido.
            if (!On("DormirFondo")) { end(); return; } SleepPlan(true); Sleeper.NoClose(new Memory_(folder).NeverClose(DateTime.Now)); bool close = On("CerrarSinUso"); Do("Aligerando la PC…", () => new Lighter(folder).Run(true, close, Say), light => { text_ += " " + Idioma.T(light.Say()); TuneShown(); end(); });
        });
    }
    // Un límite que queda: vale también después de reiniciar, hasta que lo saques en Herramientas.
    private void AddLimits(List<ChronicLoad> some, bool alone = false)
    {
        Fresh(); var have = new List<object>(Data.Many(settings["Limitados"])); foreach (ChronicLoad one in some) if (one != null && one.Path.Length > 0 && !have.Exists(x => x is Hashtable && Programs.Same(((Hashtable)x)["Ruta"] as string, one.Path))) { var row = new Hashtable { { "Proceso", one.Name }, { "Nombre", one.Title }, { "Ruta", one.Path } }; if (alone) row["Solo"] = true; have.Add(row); } Put("Limitados", have.ToArray()); LimitTick();
    }

    // ---- El aviso de Inicio: Defender apagado, o el primer análisis de esta PC

    private CardPanel tuneBanner; private Panel tuneGap; private TextLabel tuneTitle, tuneText; private ModernButton tuneButton; private string tuneNotice = ""; private bool defenderLater, firstLooked;
    private void BuildTuneBanner(List<Control> parts)
    {
        tuneBanner = Maker.Card(18, "accent"); tuneBanner.Dock = DockStyle.Top; tuneBanner.Height = S(80); tuneTitle = Maker.Label("", Font_("Section"), "", true); tuneText = Maker.Label("", Font_("Body"), "muted", true); FlowLayoutPanel side = Maker.Flow(DockStyle.Right); ModernButton later = Button_("Más tarde", 0, () => HideTuneBanner(true), 0); tuneButton = Main_("Ver mejoras", 0xEC4A, OpenTuneBanner); side.Controls.AddRange(new Control[] { later, tuneButton });
        Maker.Banner(tuneBanner, ((char)0xEC4A).ToString(), Font_("IconBig"), tuneTitle, tuneText, side); tuneGap = Maker.Box(DockStyle.Top, 14, ""); tuneBanner.Visible = tuneGap.Visible = false; parts.Add(tuneBanner); parts.Add(tuneGap);
    }
    // La primera vez que se usa en esta PC analiza sola, sin cambiar nada, y lo cuenta en Inicio.
    private void FirstLook()
    {
        if (firstLooked) return; firstLooked = true; bool seen = !string.IsNullOrEmpty(settings["AnalisisVisto"] as string); List<StartupEntry> known = starts;
        Quiet("analisis", () => new object[] { seen ? null : SystemAnalysis.Read(folder, known, null), new Tweaker(folder).ReadSecurity() }, made => { firstTune = (SystemAnalysis)made[0]; security = (Security)made[1]; TuneBanner(); });
    }
    private void TuneBanner()
    {
        if (tuneBanner == null) return; int count = firstTune == null ? 0 : firstTune.Plan.FindAll(one => one.Marked).Count; tuneNotice = security != null && security.Modes["defender"] == "apagado" && !security.Other && !defenderLater ? "defender" : count > 0 ? "analisis" : advice != null ? "consejo" : "";
        if (tuneNotice == "defender") { tuneTitle.Text = "Defender está apagado"; tuneText.Text = "Encendelo apenas termines de instalar."; Resize_(tuneButton, "Encender"); } else if (count > 0) { tuneTitle.Text = count == 1 ? "Encontré 1 mejora para tu PC" : "Encontré " + count + " mejoras para tu PC"; tuneText.Text = "Miralas antes: todavía no cambié nada."; Resize_(tuneButton, "Ver mejoras"); } else if (advice != null) { tuneTitle.Text = advice.Title; tuneText.Text = advice.Why; Resize_(tuneButton, advice.Off ? "Apagar" : "Activar"); }
        Maker.Show(tuneBanner, tuneNotice.Length > 0); Maker.Show(tuneGap, tuneNotice.Length > 0);
    }
    private void HideTuneBanner(bool asked) { if (tuneNotice == "defender") { if (asked) defenderLater = true; } else if (tuneNotice == "consejo") { if (advice != null) Advisor.Later(folder, advice.Id, DateTime.Now); advice = null; } else { firstTune = null; Put("AnalisisVisto", DateTime.Now.ToString("o")); } TuneBanner(); }
    private void OpenTuneBanner() { if (Wait_()) return; if (tuneNotice == "defender") { ChangeSecurity(new Dictionary<string, string> { { "defender", "encendido" } }, false); return; } if (tuneNotice == "consejo") { TakeAdvice(advice); return; } Open("Optimizar"); Analyze_(); }

    // ---- Dormir y cerrar lo que no se usa

    private Dictionary<string, bool> sleepPlan; private int sleepBand = -1;
    private void ReadySleep() { Sleeper.Configure(Programs.SleepKeep, Programs.Helpers, Programs.Windows, Path.Combine(folder, "dormidos.txt")); Sleeper.Repair(); }
    // Aprende de lo que pasó desde la última vez y le dice a Sleeper a quiénes dejar despiertos.
    private void SleepPlan(bool again)
    {
        Fresh(); string[] notes = Sleeper.TakeNotes(); int band = SleepAI.Band(DateTime.Now); if (notes.Length > 0) SleepAI.Learn(folder, notes, band); if (again || notes.Length > 0 || sleepPlan == null || sleepBand != band) { sleepPlan = new Dictionary<string, bool>(StringComparer.OrdinalIgnoreCase); sleepBand = band; } Hashtable model = null; bool read = false;
        foreach (string one in Sleeper.Candidates()) { string[] part = one.Split(new[] { '|' }, 2); if (sleepPlan.ContainsKey(part[0])) continue; if (!read) { model = LocalAI.Read(folder, "Dormir"); read = true; } sleepPlan[part[0]] = SleepAI.Decide(part[0], part.Length > 1 ? part[1] : "", model, settings, band).Sleep; }
        var awake = new List<string>(); foreach (var one in sleepPlan) if (!one.Value) awake.Add(one.Key); try { awake.AddRange(Programs.ModelFamily()); } catch (Exception) { } Sleeper.Avoid(awake.ToArray());
    }
    // Al cerrar la ventana no queda nadie frenado.
    private void WakeAll() { Sleeper.Watch(false); if (Sleeper.Count > 0) Sleeper.WakeAll(); }
    private void SetSleep(bool on)
    {
        Put("DormirFondo", on);
        if (on)
        {
            // En el momento: lo que no tiene ventana a la vista hace un minuto ya se puede dormir.
            ReadySleep(); Sleeper.Watch(true); SleepPlan(true); Sleeper.Sweep(1, 25); int count = Sleeper.Names.Length; statusText.Text = count > 0 ? "Listo: dormí " + count + One(count, " programa", " programas") + " que no estabas usando. Se despiertan al abrirlos." : "Listo: cuando un programa quede sin usar, lo duermo.";
        }
        else { WakeAll(); new Memory_(folder).Reject(new List<string> { "dormir" }); statusText.Text = "Desperté a todos los programas."; } SyncSleep(); TuneShown();
    }
    // Va un paso más allá de dormir: por eso se elige aparte y se explica antes.
    private void CloseUnused(bool on, bool asked)
    {
        if (on)
        {
            string text = "Mido qué programas usás de verdad. Si uno no tiene ninguna ventana, duerme hace media hora y no lo usás hace una semana, lo cierro y te aviso.\n\nNunca cierro impresoras, escáneres, la nube, descargas, copias, juegos, chats, el antivirus ni nada con una ventana abierta, aunque esté minimizada. Si alguno vuelve a abrirse solo dos veces en el día, lo dejo dormido; si pasa tres días, lo saco del arranque y lo podés volver a poner.\n\nTodo queda anotado en el registro, y en «Qué trabaja de fondo» elegís los que no se tocan.";
            if (!asked && !Ask("Cerrar lo que no uso", text, "Activar", "Cancelar", null, 580)) { TuneShown(); return; } Put("CerrarSinUso", true); if (!On("DormirFondo")) SetSleep(true); int left = 7 - (int)Math.Round((DateTime.Now - UseWatch.Since).TotalDays);
            statusText.Text = left > 0 ? "Listo: sigo midiendo qué usás. En " + Math.Min(7, left) + One(left, " día", " días") + " empiezo a cerrar lo que no." : "Listo: cierro lo que no usás hace una semana y te aviso.";
        }
        else { Put("CerrarSinUso", false); new Memory_(folder).Reject(new List<string> { "cerrar" }); statusText.Text = "Ya no cierro programas: los que no usás solo duermen."; } TuneShown();
    }
    // Encenderlo explica qué va a hacer. Necesita el piloto automático, que es quien mira si la compu está libre.
    private void AutoOptimize(bool on, bool asked)
    {
        if (on)
        {
            string text = "Una vez por día, con la compu enchufada y sin usar hace diez minutos, analizo memoria, procesos, arranque y ajustes, con prioridad baja.\n\nAplico sola nada más lo que no quita funciones: publicidad y sugerencias de Windows, grabación de juegos de fondo, trabajos y esperas de Windows que frenan la PC, y programas de arranque que ya no existen. Mientras tanto, duermo los programas que no estás usando: no se cierran, y se despiertan al abrirlos.\n\nCada dos minutos miro cómo está la carga. Si abrís algo pesado o queda poca memoria, aprieto más a lo que no usás; y si un programa de fondo carga la PC varios días seguidos, le pongo un límite que queda. Nunca toco Defender, las actualizaciones, la Microsoft Store ni cómo se ve Windows. Lo que necesita tu permiso te lo dejo anotado, salvo que tu Windows lo dé sin preguntar.\n\nTodo se puede deshacer, y lo que deshagas no lo vuelvo a poner.";
            if (!On("Bandeja")) text = Idioma.T(text) + "\n\n" + Idioma.T("También activo el piloto automático: me quedo en la bandeja y limpio lo seguro."); if (!asked && !Ask("Optimizar solo", text, "Activar", "Cancelar", null, 580)) { TuneShown(); return; }
            LocalAI.Install(folder); Put("OptimizarSolo", true); if (!On("DormirFondo")) SetSleep(true); if (!On("Bandeja")) Pilot(true); statusText.Text = "Listo: optimizo sola cuando no uses la compu.";
        }
        else { Put("OptimizarSolo", false); new Memory_(folder).Reject(new List<string> { "solo" }); statusText.Text = "Ya no optimizo sola. Lo que cambié sigue igual: lo podés deshacer."; } SyncSleep(); TuneShown();
    }

    // Aligerar en el momento: duerme ya todo lo que no está a la vista, recupera su memoria y muestra la diferencia medida.
    private void Lighten(bool game)
    {
        if (Wait_()) return; ReadySleep(); Sleeper.Watch(true); SleepPlan(true); Sleeper.NoClose(new Memory_(folder).NeverClose(DateTime.Now)); bool close = On("CerrarSinUso");
        Do("Aligerando la PC…", () => new Lighter(folder).Run(true, close, Say), made =>
        {
            int names = Sleeper.Names.Length; TuneShown(); long free = made.Freed;
            var parts = new List<string> { Idioma.T("Memoria disponible: de " + Data.Size(made.Before.Free) + " a " + Data.Size(made.After.Free) + (free >= 52428800 ? ", " + Data.Size(free) + " más" : "") + ".") + "\n" + Idioma.T("Procesador: de " + made.Before.Cpu.ToString("0.0") + " a " + made.After.Cpu.ToString("0.0") + " %."), Idioma.T("Duermen " + names + One(names, " programa", " programas") + " y se despiertan al abrirlos.") + (made.Closed.Count > 0 ? " " + Idioma.T("Cerré " + Listed(made.Closed, one => one.Name) + ", que no usabas hace días.") : "") };
            if (!made.Noticed) parts.Add(Idioma.T("Tu PC ya estaba liviana: no había mucho más para sacar.")); if (!game) { Tell("PC más liviana", string.Join("\n\n", parts.ToArray()), 560); return; }
            parts.Add(Idioma.T("Al abrir el juego, el modo juego frena el resto y le da prioridad.")); if (Ask("Lista para jugar", string.Join("\n\n", parts.ToArray()), "Preparar Windows", "Cerrar", null, 560)) PrepareGames();
        });
    }

    // ---- Qué trabaja de fondo

    private void ShowProcesses() { Do("Mirando qué trabaja de fondo…", () => { List<ProgramRow> found = SleepAI.Report(folder, ProcessBoard.Measure(3000, true)); return new object[] { found, SleepAI.Total(found) }; }, made => ProcessDialog((List<ProgramRow>)made[0], (SleepAI.Weight)made[1])); }
    private AppList IconRows(string[] names, int[] wide, int[] right, int fill, int rows, double width, int tall = 28)
    {
        var list = new AppList { Font = Font_("Body"), SmallFont = Font_("Small"), GlyphFont = Font_("IconBig"), Zoom = (float)scale, ShowItemToolTips = true, IconSide = tall > 30 ? 28 : 22, KeepGroups = true, DetailColumn = -1, FillColumn = fill }; for (int i = 0; i < names.Length; i++) { ColumnHeader column = list.Columns.Add(Idioma.T(names[i]), S(wide[i])); if (Array.IndexOf(right, i) >= 0) column.TextAlign = HorizontalAlignment.Right; }
        list.SmallImageList = new ImageList { ImageSize = new Size(1, S(tall > 30 ? tall : 30)) }; list.Size = new Size(S(width), S(Math.Min(380, 40 + 31 * Math.Max(1, rows)))); return list;
    }
    private static void SetIcons(AppList list, Dictionary<string, string> icons) { if (icons.Count == 0) return; var keys = new string[icons.Count]; var from = new string[icons.Count]; icons.Keys.CopyTo(keys, 0); for (int i = 0; i < keys.Length; i++) from[i] = icons[keys[i]] ?? ""; list.LoadIcons(keys, from, false); }
    private void ProcessDialog(List<ProgramRow> programs, SleepAI.Weight load)
    {
        AppList list = IconRows(new[] { "Programa", "Estado", "Por qué", "Procesador", "Memoria", "Disco", "Placa" }, new[] { 250, 160, 190, 92, 86, 92, 74 }, new[] { 3, 4, 5, 6 }, 0, 11, 960); list.CheckBoxes = true; var icons = new Dictionary<string, string>(); var groups = new Dictionary<string, ListViewGroup>();
        foreach (string[] one in new[] { new[] { "Abierto", "Programas abiertos" }, new[] { "Fondo", "En segundo plano" }, new[] { "Windows", "De Windows" } }) { groups[one[0]] = new ListViewGroup(one[0], Idioma.T(one[1])); list.Groups.Add(groups[one[0]]); }
        List<ProgramRow> choices = programs.FindAll(one => one.Choice != null), rows = new List<ProgramRow>(choices); rows.AddRange(programs.FindAll(one => one.Choice == null)); foreach (ProgramRow one in rows)
        {
            var row = new ListViewItem(one.Title) { Tag = one, Name = one.Name, Checked = one.Choice != null && one.Choice.Sleep, Group = groups[one.Kind], ToolTipText = one.Choice == null ? one.Name : one.Name + " · " + Idioma.T("conviene dormirlo: " + one.Choice.Score + " de 100") }; icons[row.Name] = one.Icon;
            Cell(row, one.State, null, null); Cell(row, one.Choice != null ? one.Choice.Why : one.State == "Lo dejo trabajar" ? "Trabaja aunque no lo mires" : "", null, null); Cell(row, one.Cpu.ToString("0.0") + " %", one.Cpu, null); Cell(row, Data.Size(one.Bytes), one.Bytes, null); Cell(row, PerfMonitor.Bytes(one.Disk), one.Disk, null); Cell(row, one.Gpu.ToString("0.0") + " %", one.Gpu, null); list.Items.Add(row);
        }
        SetIcons(list, icons);
        // Lo que no se puede dormir no se deja marcar.
        list.ItemCheck += delegate(object sender, ItemCheckEventArgs e) { if (((ProgramRow)list.Items[e.Index].Tag).Choice == null) e.NewValue = e.CurrentValue; }; var picked = new Dictionary<string, bool>(); list.ItemChecked += delegate(object sender, ItemCheckedEventArgs e) { var one = (ProgramRow)e.Item.Tag; if (one.Choice != null && e.Item.ListView != null) picked[one.Name] = e.Item.Checked; };
        if (choices.Count == 0) { Ask("Qué trabaja de fondo", "Hay " + programs.Count + " programas en marcha y ninguno se puede dormir: los necesita Windows o trabajan a propósito.", "Entendido", "", list, 1010); return; } bool on = On("DormirFondo"); int asleep = programs.FindAll(one => one.State == "Dormido").Count;
        string text = Idioma.T("Windows usa " + load.WindowsCpu.ToString("0.0") + " % del procesador y " + Data.Size(load.WindowsBytes) + " de memoria. Tus programas, " + load.YourCpu.ToString("0.0") + " % y " + Data.Size(load.YourBytes) + ". Quedan " + Data.Size(load.Free) + " disponibles.") + "\n" + Idioma.T("Marcados, los que conviene dormir cuando no los usás" + (on ? ": ahora duermen " + asleep : "") + ".") + " " + Idioma.T(LocalAI.Installed(folder) ? "La IA de la app elige y va aprendiendo de cómo los usás, sin mandar nada afuera." : "Si instalás la IA local en Ajustes, aprende de cómo los usás.") + " " + Idioma.T("Si cambiás uno, se respeta tu elección. Los de Windows y los que trabajan a propósito (descargas, copias, llamadas) no se tocan.");
        if (!Ask("Qué trabaja de fondo", text, on ? "Aligerar ahora" : "Dormir los marcados", "Cerrar", list, 1010)) return; Fresh(); List<string> yes = Memory_.Texts(settings, "DormirSi"), no = Memory_.Texts(settings, "DormirNo");
        foreach (ProgramRow one in choices) { bool now; if (!picked.TryGetValue(one.Name, out now) || now == one.Choice.Sleep) continue; yes.RemoveAll(x => Programs.Same(x, one.Name)); no.RemoveAll(x => Programs.Same(x, one.Name)); (now ? yes : no).Add(one.Name); } Put("DormirSi", yes.ToArray()); Put("DormirNo", no.ToArray());
        int before = Sleeper.Count; SetSleep(true);
        // Si durmió algo nuevo, se mide de nuevo: que el resultado se vea en números, no en una promesa.
        if (Sleeper.Count > before) Quiet("carga", () => SleepAI.Total(SleepAI.Report(folder, ProcessBoard.Measure(3000, false))), now => { int count = Sleeper.Names.Length; statusText.Text = "Duermen " + count + One(count, " programa", " programas") + ". Procesador: de " + load.Cpu.ToString("0.0") + " a " + now.Cpu.ToString("0.0") + " %. Memoria disponible: de " + Data.Size(load.Free) + " a " + Data.Size(now.Free) + "."; });
    }

    // ---- Quitar procesos: los cierra y apaga todo lo que los vuelve a abrir

    private void ShowRemovable() { List<AppInfo> known = apps ?? new List<AppInfo>(); Do("Buscando qué se abre solo…", () => { var by = new Launchers(folder); return by.Removable_(known, by.Find(known)); }, RemoveDialog); }
    private void RemoveDialog(List<Removable> programs)
    {
        if (programs.Count == 0) { Tell("Quitar procesos que no uso", "No encontré nada para quitar: lo que trabaja solo lo necesita Windows, tu antivirus o algún aparato de la PC."); return; } List<string> back = new Launchers(folder).Off().FindAll(one => one.Back).ConvertAll(one => one.Id);
        AppList list = IconRows(new[] { "Programa", "Cómo se abre", "Memoria", "Si lo quitás" }, new[] { 280, 170, 90, 340 }, new[] { 2 }, 3, 12, 920, 42); list.CheckBoxes = true; list.DetailColumn = 3; var icons = new Dictionary<string, string>(); var groups = new Dictionary<string, ListViewGroup>();
        foreach (string[] one in new[] { new[] { "Volvio", "Los quitaste y se volvieron a activar" }, new[] { "SinUso", "Parece que no los usás" }, new[] { "Programa", "Programas que trabajan solos" }, new[] { "Windows", "Funciones de Windows que se pueden apagar" } }) { groups[one[0]] = new ListViewGroup(one[0], Idioma.T(one[1])); list.Groups.Add(groups[one[0]]); }
        foreach (Removable one in programs)
        {
            var tip = new List<string> { one.Cost }; foreach (Launcher_ x in one.Pieces) if (!tip.Contains(x.Program)) tip.Add(x.Program); var row = new ListViewItem(one.Name) { Tag = one, Name = one.Id, ToolTipText = Tip("\n", tip.ToArray()), Group = groups[back.Contains(one.Id) ? "Volvio" : one.Group], Checked = back.Contains(one.Id) }; icons[row.Name] = one.Icon; Cell(row, one.How, null, null); Cell(row, one.Bytes > 0 ? Data.Size(one.Bytes) : "–", one.Bytes, null); Cell(row, one.Cost, null, null); list.Items.Add(row);
        }
        SetIcons(list, icons); var chosen = new List<Removable>(); if (!Ask("Quitar procesos que no uso", "Marcá los que no usás. Los cierro y no se vuelven a abrir solos hasta que vos quieras. No desinstalo nada y los recuperás desde la lista de Optimizar.", "Quitar los marcados", "Cancelar", Picks(list, chosen), 970)) return; if (chosen.Count == 0) { statusText.Text = "No marcaste nada, así que no cambié nada."; return; } TurnOffPrograms(chosen);
    }
    private void TurnOffPrograms(List<Removable> chosen)
    {
        Do("Quitando lo que elegiste…", () => new Launchers(folder).TurnOff(chosen, Say), results =>
        {
            List<OffResult> good = results.FindAll(one => one.Ok), bad = results.FindAll(one => !one.Ok), open = good.FindAll(one => one.Open); long bytes = 0; foreach (OffResult one in good) bytes += one.Bytes; tune = null; RefreshRemovable(); RefreshTune();
            string text = Idioma.T(good.Count > 0 ? "Quité " + Listed(good, one => one.Name) + (bytes >= 10485760 ? " y liberé " + Data.Size(bytes) + " de memoria" : "") + "." : "No pude quitar nada."); if (open.Count > 0) text += " " + Idioma.T(Listed(open, one => one.Name) + ": sigue abierto hasta que lo cierres o reinicies."); text += Failed(bad, one => one.Name, one => Idioma.T(one.Why)); OffResult point = results.Find(one => one.Point.Length > 0); if (point != null) text += " " + Idioma.T(SystemPoint.Say(point.Point)); afterScan = text; ScanApps();
        });
    }
    private void ShowOff()
    {
        List<OffProgram> some = new Launchers(folder).Off(); some.Sort((a, b) => string.Compare(a.Name, b.Name, StringComparison.CurrentCultureIgnoreCase)); if (some.Count == 0) { Tell("Volver a activar", "No quitaste ningún proceso todavía."); return; } AppList list = IconRows(new[] { "Programa", "Cuándo lo quité", "Sin él" }, new[] { 280, 170, 340 }, new int[0], 2, Math.Min(8, some.Count) + 2, 820, 42); list.CheckBoxes = true; list.DetailColumn = 2; var icons = new Dictionary<string, string>();
        foreach (OffProgram one in some) { var row = new ListViewItem(one.Name) { Tag = one.Id, Name = one.Id }; icons[row.Name] = OffIcon(one); Cell(row, one.Back ? "Se volvió a activar" : Data.Age(one.Date), null, null); Cell(row, one.Cost, null, null); list.Items.Add(row); } SetIcons(list, icons); var chosen = new List<string>();
        if (!Ask("Volver a activar", "Marcá los que querés de vuelta. Quedan como estaban antes de quitarlos.", "Volver a activar", "Cancelar", Picks(list, chosen), 870)) return; if (chosen.Count == 0) { statusText.Text = "No marcaste nada, así que no cambié nada."; return; } TurnOnPrograms(chosen);
    }
    private void TurnOnPrograms(List<string> ids)
    {
        Do("Volviendo a activar lo que elegiste…", () => new Launchers(folder).TurnOn(ids, Say), results => { List<OffResult> good = results.FindAll(one => one.Ok), bad = results.FindAll(one => !one.Ok); tune = null; RefreshRemovable(); RefreshTune(); afterScan = Idioma.T(good.Count > 0 ? "Volví a activar " + Listed(good, one => one.Name) + ". Si no abre ahora, abre al reiniciar." : "No pude volver a activar nada.") + Failed(bad, one => one.Name, one => Idioma.T(one.Why)); ScanApps(); });
    }

    // ---- Qué usa la memoria y el informe de la semana

    private void ShowMemory()
    {
        Do("Mirando qué usa la memoria…", () => MemoryUse.Read(12), use =>
        {
            AppList list = IconRows(new[] { "Programa", "Memoria", "Procesos" }, new[] { 330, 110, 90 }, new[] { 1, 2 }, 0, use.Programs.Count, 640); var icons = new Dictionary<string, string>(); foreach (LiveProgram one in use.Programs) { var row = new ListViewItem(one.Title) { Name = one.Name, ToolTipText = one.Name }; icons[row.Name] = one.Icon; Cell(row, Data.Size(one.Memory), one.Memory, null); Cell(row, one.Count.ToString(), (long)one.Count, null); list.Items.Add(row); } SetIcons(list, icons);
            string text = Idioma.T("Tus programas ocupan " + Data.Size(use.Yours) + "; los de Windows, " + Data.Size(use.Windows) + ". Otros " + Data.Size(use.Rest) + " son del núcleo de Windows, los controladores y lo que comparten entre ellos.") + "\n\n" + Idioma.T("Hay " + Data.Size(use.Free) + " libres de " + Data.Size(use.Total) + ".") + " " + Idioma.T(use.Share >= 25 ? "Tenés de sobra: cerrar programas no va a acelerar nada." : "Queda poca: cerrá lo que no uses, y apagá en Arranque lo que se abre solo.") + " " + Idioma.T("No «libero RAM»: vaciarla a la fuerza hace que todo vuelva a cargarse más lento.");
            if (Ask("Qué usa la memoria", text, "Ir a Arranque", "Cerrar", list, 690)) Open("Arranque");
        });
    }
    private void ShowWeek()
    {
        Fresh(); string[] family; try { family = Programs.ModelFamily(); } catch (Exception) { family = new string[0]; } WeekReport week = (diary ?? LoadDiary.Read(folder)).Report(settings, DateTime.Now, family, new Memory_(folder).Read()["Cerrados"] as Hashtable); string text = LoadDiary.Say(week); if (week.Programs.Count == 0) { Tell("Informe de la semana", text); return; }
        ModernList list = List_(new[] { "Lo que más cargó de fondo", "Procesador", "Trabajando", "Días", "Qué hago" }, new[] { 270, 100, 100, 60, 230 }, 1, 0, week.Programs.Count, 800); list.Columns[2].TextAlign = list.Columns[3].TextAlign = HorizontalAlignment.Right; foreach (WeekProgram one in week.Programs) { var row = new ListViewItem(one.Title) { ToolTipText = one.Name }; Cell(row, one.Weight.ToString("0.#") + " %", one.Weight, null); Cell(row, one.Present + " %", (long)one.Present, null); Cell(row, one.Days.ToString(), (long)one.Days, null); Cell(row, one.Action, null, null); list.Items.Add(row); }
        // Si todavía no recibe el resumen, se lo ofrece acá.
        bool weekly = On("ResumenSemanal"); if (!Ask("Informe de la semana", text, weekly ? "Poner un límite…" : "Avisarme cada semana", "Cerrar", list, 850)) return; if (weekly) { OpenTool("limites"); return; } Put("ResumenSemanal", true); Put("UltimoResumenSemanal", DateTime.Now.ToString("o")); statusText.Text = "Listo: te aviso una vez por semana.";
    }

    // ---- Apps que vienen con Windows

    private void ShowBundled()
    {
        Do("Buscando las apps que vienen con Windows…", () => BundledApp.Find(folder, null), some =>
        {
            if (some.Count == 0) { Tell("Apps que vienen con Windows", "No queda ninguna de las que se pueden quitar sin problemas."); return; } ModernList list = List_(new[] { "App", "Qué es" }, new[] { 260, 500 }, -1, 1, Math.Min(10, some.Count) + 2, 820); list.CheckBoxes = true; ListViewGroup here = new ListViewGroup("Puesta", Idioma.T("Instaladas: marcá las que querés quitar")), gone = new ListViewGroup("Quitada", Idioma.T("Las que quitaste: marcá las que querés de vuelta")); list.Groups.Add(here); list.Groups.Add(gone);
            foreach (BundledApp one in some) { var row = new ListViewItem(one.Name) { Tag = one, ToolTipText = Idioma.T(one.What), Group = one.Installed ? here : gone }; row.SubItems.Add(one.What); list.Items.Add(row); } var chosen = new List<BundledApp>();
            if (!Ask("Apps que vienen con Windows", "Solo muestro las que se pueden quitar sin que nada deje de andar. Se quitan de tu cuenta y las recuperás desde acá, gratis.", "Aplicar", "Cancelar", Picks(list, chosen), 870)) return; if (chosen.Count == 0) { statusText.Text = "No marcaste nada, así que no cambié nada."; return; }
            Do("Cambiando las apps…", () => { BundledApp.Switch(folder, chosen, Say); return chosen; }, done =>
            {
                List<BundledApp> out_ = done.FindAll(one => one.Ok && one.Installed), back = done.FindAll(one => one.Ok && !one.Installed), store = done.FindAll(one => one.FromStore), bad = done.FindAll(one => one.Why.Length > 0); var text = new List<string>(); Converter<BundledApp, string> name = one => Idioma.T(one.Name);
                if (out_.Count > 0) text.Add(Idioma.T("Quité " + Listed(out_, name) + ".")); if (back.Count > 0) text.Add(Idioma.T("Volvió " + Listed(back, name) + ".")); if (store.Count > 0) text.Add(Idioma.T("Abrí la Microsoft Store para que instales " + Listed(store, name) + ".")); if (bad.Count > 0) text.Add(Idioma.T("No pude con " + Listed(bad, name) + ": Windows no lo permitió."));
                foreach (BundledApp one in store.GetRange(0, Math.Min(3, store.Count))) Launch("ms-windows-store://pdp/?ProductId=" + one.Store); afterScan = string.Join(" ", text.ToArray()); ScanApps();
            });
        });
    }

    // ---- Defender, actualizaciones y aislamiento del núcleo

    private void ShowSecurity() { Do("Mirando cómo está la seguridad…", () => new Tweaker(folder).ReadSecurity(), made => { security = made; SecurityDialog(made); }); }
    private void SecurityDialog(Security state)
    {
        List<Control_> parts = Control_.All(state.Edition); Panel panel = Maker.Box(DockStyle.None, 0, ""); panel.Size = new Size(S(640), S(100 * parts.Count)); var now = new int[parts.Count]; var was = new int[parts.Count];
        for (int i = 0; i < parts.Count; i++)
        {
            int at = i; Control_ part = parts[i]; TextLabel name = Maker.Label(part.Name, Font_("Strong"), "", true), detail = Maker.Label("", Font_("Small"), "muted", false); name.Location = new Point(0, S(100 * i + 5)); detail.Location = new Point(0, S(100 * i + 38)); detail.Size = new Size(S(640), S(54));
            ModernCombo combo = Maker.Combo(290, Font_("Body")); combo.Location = new Point(S(350), S(100 * i)); combo.AccessibleName = Idioma.T(part.Name); foreach (Mode one in part.Modes) combo.Items.Add(Idioma.T(one.Name)); if (part.Id == "actualizaciones" && state.Changed) combo.Items.Add(Idioma.T("Como estaban antes de usar la app"));
            combo.SelectedIndexChanged += delegate { now[at] = combo.SelectedIndex; detail.Text = combo.SelectedIndex < part.Modes.Length ? part.Modes[combo.SelectedIndex].What : "Vuelve a poner lo que había antes de que yo cambiara algo."; }; string mode; state.Modes.TryGetValue(part.Id, out mode); combo.SelectedIndex = Math.Max(0, Array.FindIndex(part.Modes, one => one.Id == mode)); was[i] = now[i] = combo.SelectedIndex; panel.Controls.AddRange(new Control[] { name, combo, detail });
        }
        string text = Idioma.T("Elegí cómo lo querés. Queda así hasta que lo cambies, también después de reiniciar."); if (state.Other) text += " " + Idioma.T("Tenés otro antivirus a cargo: por eso Defender descansa."); if (state.ServiceOff) text += " " + Idioma.T("Otro programa apagó el servicio de actualizaciones, y eso también frena la Microsoft Store: al cambiar esta opción lo vuelvo a habilitar."); if (state.Edition.Home) text += " " + Idioma.T("Tu Windows es Home: Microsoft garantiza las opciones de actualizaciones solo en Pro, así que puede no respetarlas.");
        if (!Ask("Seguridad y actualizaciones", text, "Guardar", "Cancelar", panel, 690)) return; var choices = new Dictionary<string, string>(); bool undo = false;
        for (int i = 0; i < parts.Count; i++)
        {
            if (now[i] == was[i]) continue; Control_ part = parts[i]; if (now[i] >= part.Modes.Length) { undo = true; continue; } Mode mode = part.Modes[now[i]]; if (part.Id == "defender" && mode.Id == "apagado" && state.Locked) { TamperHelp(); continue; }
            if (mode.Risk.Length > 0 && !Ask(Idioma.T(part.Name) + ": " + Idioma.T(mode.Name).ToLower(), Idioma.T(mode.Risk) + "\n\n" + Idioma.T("Lo podés volver atrás desde acá cuando quieras."), "Sí, cambiarlo", "Dejarlo como está", null, 560, true)) continue; choices[part.Id] = mode.Id;
        }
        if (choices.Count > 0 || undo) ChangeSecurity(choices, undo);
    }
    // Con esa protección encendida, Windows no deja que ningún programa apague Defender. La apaga la persona, en la pantalla de Windows.
    private void TamperHelp()
    {
        if (Ask("Falta un paso en Windows", "Windows tiene activada la «Protección contra alteraciones», que impide que un programa apague el antivirus. La tenés que apagar vos:\n\n1.  Tocá «Abrir Seguridad de Windows».\n2.  En «Configuración de antivirus y protección contra amenazas», entrá en «Administrar la configuración».\n3.  Apagá «Protección contra alteraciones».\n4.  Volvé acá y elegí de nuevo «Apagado».\n\nSi es por un solo programa, es más seguro excluir su carpeta: está en el menú Seguridad.", "Abrir Seguridad de Windows", "Cerrar", null, 580)) Launch("windowsdefender://threatsettings");
    }
    private void ChangeSecurity(Dictionary<string, string> choices, bool undo)
    {
        Do("Cambiando la seguridad…", () => { var by = new Tweaker(folder); var done = new List<TweakResult>(); if (undo) done.AddRange(by.Undo(new List<string> { "actualizaciones" }, Say)); if (choices.Count > 0) done.AddRange(by.SetModes(choices, Say)); return new object[] { done, by.ReadSecurity() }; }, made =>
        {
            security = (Security)made[1]; defenderLater = false; FillTweaks(); TuneBanner(); var done = (List<TweakResult>)made[0]; List<TweakResult> ok = done.FindAll(one => one.Ok); string text = ok.Count > 0 ? Idioma.T("Listo.") + " " + string.Join(". ", ok.ConvertAll(one => Idioma.T(one.Name)).ToArray()) + "." : Idioma.T("No cambió nada."); if (ok.Exists(one => one.Restart == "equipo")) text += " " + Idioma.T("Reiniciá la compu para terminar."); statusText.Text = text + Failed(done.FindAll(one => !one.Ok), one => Idioma.T(one.Name), one => Idioma.T(one.Why));
        });
    }
    private void ExcludeFolder() { using (var pick = new FolderBrowserDialog { Description = Idioma.T("Elegí la carpeta del programa que Defender frena por error") }) if (pick.ShowDialog(this) == DialogResult.OK) Exclude(pick.SelectedPath); }
    private void ExcludeFile() { using (var pick = new OpenFileDialog { Title = Idioma.T("Elegí el archivo que Defender frena por error"), DereferenceLinks = true }) if (pick.ShowDialog(this) == DialogResult.OK) Exclude(pick.FileName); }
    private void Exclude(string path)
    {
        try { path = Tweaker.ExclusionPath(path); } catch (Exception fault) { Tell("Esa no", fault.Message); return; } string text = Idioma.T("Windows pide que la agregues vos. Te copio la ruta y te abro la pantalla:") + "\n" + path + "\n\n" + Idioma.T("1.  Bajá hasta «Exclusiones» y tocá «Agregar o quitar exclusiones».\n2.  Tocá «Agregar exclusión» y elegí «Carpeta» o «Archivo».\n3.  Pegá la ruta con Ctrl+V.\n\nDefender no va a revisar nada de lo que haya ahí. Hacelo solo si bajaste el programa de su página oficial. Si ya lo mandó a su cuarentena, restauralo desde «Historial de protección».");
        if (!Ask("Excluir de Defender", text, "Copiar y abrir", "Cancelar", null, 600)) return; try { Clipboard.SetText(path); } catch (Exception) { } Launch("windowsdefender://threatsettings"); statusText.Text = "Copié la ruta: pegala en las exclusiones de Windows.";
    }

    // ---- Lo que llega de otras páginas

    private void OpenTweak(string id) { Open("Optimizar"); if (tweakEasy) TweakView("Todo"); if (tweakFilter.SelectedIndex > 0) tweakFilter.SelectedIndex = 0; SelectRow(tweakList, tag => ((TweakRow)tag).Id == id); }
}
