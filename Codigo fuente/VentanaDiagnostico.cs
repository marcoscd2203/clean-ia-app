using System;
using System.Collections;
using System.Collections.Generic;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Windows.Forms;

// La página Diagnóstico de la ventana en C#, sus ventanas y la nota de la PC en Inicio: mismos textos que la versión completa.
public sealed partial class MainWindow
{
    private ModernList diagList; private TextLabel diagHead, diagText, diagTitle, diagDetail, scoreText; private ModernButton diagRun, diagBack, diagGo; private Panel diagSide; private ModernCheck diagSpikes; private ScoreRing scoreRing; private LinkLabel scoreLink;
    private List<Finding> findings; private DateTime findingsTime; private NetReport network; private PcScore score; private readonly System.Windows.Forms.Timer spikeTimer = new System.Windows.Forms.Timer { Interval = 60000 }, installTimer = new System.Windows.Forms.Timer { Interval = 60000 }; private int heatNote; private readonly HashSet<string> leaksTold = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

    // ---- Armado

    private void BuildDiag()
    {
        PageInfo info = Array.Find(all, p => p.Name == "Diagnóstico"); PageHeader top = Header_(info); top.Subtitle.Text = "Qué le pasa a tu PC y qué podés hacer. Solo miro: no cambio nada.";
        diagRun = Main_("Revisar de nuevo", 0xE72C, () => { findingsTime = DateTime.MinValue; Diagnose(); }); diagBack = Button_("Volver todo como estaba", 0xE7A7, RestoreAll, 8);
        top.Actions.Controls.AddRange(new Control[] { MenuButton("Compartir", 0xEB9F, 8, "Imagen con lo que ganó mi PC…", new Action(ShowShare), "Informe para pedir ayuda…", new Action(SaveReport)), diagBack, diagRun });

        CardPanel head = Maker.Card(14, ""); head.Dock = DockStyle.Top; head.Height = S(76); head.Padding = Pad(18, 13, 16, 10); diagHead = Maker.Label("Revisando tu PC…", Font_("Section"), "", false); diagHead.Dock = DockStyle.Top; diagHead.Height = S(26); diagHead.AutoEllipsis = true;
        diagText = Maker.Label("Miro los momentos lentos, el arranque, la temperatura, el video y los cuelgues.", Font_("Body"), "muted", false); diagText.Dock = DockStyle.Top; diagText.Height = S(24); diagText.AutoEllipsis = true;
        diagSpikes = Check_("Anotar los momentos lentos", "Body", On("MirarPicos"), on => { Put("MirarPicos", on); Watch(on); }); diagSpikes.Location = new Point(S(12), S(12)); Panel side = Maker.Box(DockStyle.Right, 0, ""); side.Width = diagSpikes.PreferredSize.Width + S(16); side.Controls.Add(diagSpikes);
        TextLabel icon = Maker.Label(((char)info.Glyph).ToString(), Font_("IconBig"), "accent", false); icon.Dock = DockStyle.Left; icon.Width = S(44); icon.TextAlign = ContentAlignment.MiddleLeft; Panel text = Maker.Box(DockStyle.Fill, 0, ""); Maker.Stack(text, new Control[] { diagHead, diagText }); Maker.Stack(head, new Control[] { icon, side, text });

        CardPanel card = Maker.Card(6, ""); card.Dock = DockStyle.Fill; diagList = List_(new[] { "Qué miré", "Estado", "Resultado" }, new[] { 250, 110, 440 }, -1, 2, 10, 800); diagList.Dock = DockStyle.Fill; diagList.SmallImageList.ImageSize = new Size(1, S(40)); diagList.MultiSelect = false; diagList.HideSelection = false; diagList.EmptyText = "Revisando…";
        diagList.SelectedIndexChanged += delegate { DiagDetail(); }; diagList.DoubleClick += delegate { if (diagSide.Visible) DiagGo(); }; card.Controls.Add(diagList);
        CardPanel low = Maker.Card(14, ""); low.Dock = DockStyle.Bottom; low.Height = S(112); low.Padding = Pad(18, 12, 18, 10); diagTitle = Maker.Label("", Font_("Strong"), "", false); diagTitle.Dock = DockStyle.Top; diagTitle.Height = S(24); diagTitle.AutoEllipsis = true;
        diagDetail = Maker.Label("", Font_("Small"), "muted", false); diagDetail.Dock = DockStyle.Fill; diagDetail.TextChanged += delegate { DetailRoom(diagDetail, 112, 0); }; diagSide = Maker.Box(DockStyle.Right, 0, ""); diagSide.Width = S(216);
        diagGo = Maker.Button("Ver el detalle", "", true, Font_("Strong"), Font_("Icon")); diagGo.AutoSize = false; diagGo.Width = S(200); diagGo.Location = new Point(S(16), S(24)); diagGo.Click += delegate { DiagGo(); }; diagSide.Controls.Add(diagGo); Maker.Stack(low, new Control[] { diagSide, diagTitle, diagDetail });
        Maker.Stack(info.Body, new Control[] { top.Panel, head, Maker.Box(DockStyle.Top, 10, ""), Maker.Box(DockStyle.Bottom, 8, ""), low, Maker.Box(DockStyle.Bottom, 10, ""), card }); PageScroll(info.Body, 170);
    }
    // Estado de la PC, a la derecha del título de Inicio: sale de lo que encontró Diagnóstico.
    private void BuildScore(PageHeader top)
    {
        scoreRing = new ScoreRing { Size = new Size(S(46), S(46)), Font = Font_("Strong"), Margin = Pad(0, 0, 12, 0), Score = -1, Cursor = Cursors.Hand }; scoreRing.Click += delegate { ShowScore(); }; var side = new FlowLayoutPanel { FlowDirection = FlowDirection.TopDown, AutoSize = true, WrapContents = false, Margin = Pad(0, 2, 0, 0) }; scoreText = Maker.Label("Revisando tu PC…", Font_("Strong"), "", true); scoreText.Margin = Padding.Empty;
        scoreLink = new LinkLabel { AutoSize = true, Font = Font_("Small"), UseMnemonic = false, LinkBehavior = LinkBehavior.HoverUnderline, Margin = Pad(0, 3, 0, 0), Text = Idioma.T("¿Por qué ese número?"), Visible = false }; scoreLink.LinkClicked += delegate { ShowScore(); }; side.Controls.AddRange(new Control[] { scoreText, scoreLink }); top.Actions.Padding = Padding.Empty; top.Actions.Controls.AddRange(new Control[] { scoreRing, side });
    }

    // ---- Revisar

    private void ShowDiag()
    {
        filling_ = true; diagSpikes.Checked = On("MirarPicos"); filling_ = false; if (findings == null || (DateTime.Now - findingsTime).TotalMinutes >= 5) Diagnose(); else FillDiag();
    }
    // Para la nota de Inicio y el número del menú: al cargar, o al abrir la ventana desde la bandeja. Escondida no hace falta.
    private void DiagnoseIfOld() { if (Visible && (findings == null || (DateTime.Now - findingsTime).TotalHours >= 2)) Diagnose(); }
    private void DiagnoseAgain() { findingsTime = DateTime.MinValue; if (Visible && page != null && page.Name == "Diagnóstico") Diagnose(); }
    private void Diagnose()
    {
        if (quiet.Contains("diagnostico")) return; TakeSpikes(); if (diagRun != null) diagRun.Enabled = false; if (findings == null && diagHead != null) diagHead.Text = "Revisando tu PC…"; NetReport net = network;
        Quiet("diagnostico", () => { try { return Checkup.Run(folder, net, why => Fault("diagnóstico", why)); } catch (Exception why) { Fault("diagnóstico", why); return new List<Finding>(); } }, rows =>
        {
            if (diagRun != null) diagRun.Enabled = !working; if (rows.Count == 0) { if (diagHead != null) { diagHead.Text = "No pude terminar la revisión"; diagText.Text = "Probá de nuevo en un rato."; } if (score == null && scoreText != null) scoreText.Text = "No pude terminar la revisión"; return; }
            findings = rows; findingsTime = DateTime.Now; FillDiag(); Badges(); Score_();
        });
    }
    private Finding DiagPicked() { return diagList.SelectedItems.Count == 0 ? null : (Finding)diagList.SelectedItems[0].Tag; }
    private void FillDiag()
    {
        if (diagList == null || findings == null) return; Finding chosen = DiagPicked(); diagList.BeginUpdate(); diagList.Items.Clear();
        foreach (string level in new[] { "Mal", "Mirar", "Info", "Bien" }) foreach (Finding one in findings) if (one.State == level)
        {
            var row = new ListViewItem(one.Name) { UseItemStyleForSubItems = false, ForeColor = (Color)colors["Ink"], Tag = one, ToolTipText = Idioma.T(one.Result) + "\n" + Idioma.T(one.Detail) }; bool bad = level == "Mal" || level == "Mirar";
            Cell(row, level == "Mal" ? "Atención" : level == "Mirar" ? "Para mirar" : level == "Bien" ? "Bien" : "—", null, level == "Mal" ? "Danger" : level == "Mirar" ? "Warn" : level == "Bien" ? "Accent" : "Muted"); Cell(row, one.Result, null, bad ? "Ink" : "Muted"); diagList.Items.Add(row); if (chosen != null && chosen.Id == one.Id) row.Selected = true;
        }
        diagList.EndUpdate(); diagList.FitColumns(); int watch = DiagCount(); diagHead.Text = watch == 0 ? "No veo problemas en tu PC" : watch == 1 ? "Encontré 1 cosa para mirar" : "Encontré " + watch + " cosas para mirar"; diagText.Text = watch > 0 ? "Empezá por la primera: abajo te digo qué hacer." : "Tocá un renglón para ver el detalle.";
        if (chosen == null && diagList.Items.Count > 0) diagList.Items[0].Selected = true; DiagDetail();
    }
    private int DiagCount() { return findings == null ? 0 : findings.Count(one => one.State == "Mal" || one.State == "Mirar"); }
    private void DiagDetail()
    {
        Finding one = DiagPicked(); diagTitle.Text = one == null ? "Tocá un renglón para ver de qué se trata" : one.Name; diagDetail.Text = one == null ? "" : one.Detail; string button = one == null ? "" : one.Id == "fps" && FpsRunning ? "Cancelar la medición" : one.Button; if (button.Length > 0) diagGo.Text = button; Maker.Show(diagSide, button.Length > 0);
    }
    private void OpenDiagRow(string id) { Open("Diagnóstico"); SelectRow(diagList, tag => ((Finding)tag).Id == id); }

    // ---- La nota de la PC

    private void Score_()
    {
        if (findings == null || scoreRing == null) return; var disk = new DriveInfo(Path.GetPathRoot(Environment.SystemDirectory)); score = PcScore.Of(findings, disk.AvailableFreeSpace, disk.TotalSize, (settings["UmbralGB"] == null ? 20 : Data.Long(settings["UmbralGB"])) * 1073741824);
        bool low = score.Points < 55; scoreRing.Score = score.Points; scoreRing.Tag = low ? "warn" : ""; scoreRing.ForeColor = (Color)colors[low ? "Warn" : "Accent"]; scoreText.Text = score.Text; scoreLink.Visible = true; RoomForActions(Array.Find(all, p => p.Name == "Inicio").Header);
        List<HealthArea> areas; try { areas = HealthBoard.Of(findings, HealthBoard.Disks_(folder), disk.AvailableFreeSpace, disk.TotalSize, (settings["UmbralGB"] == null ? 20 : Data.Long(settings["UmbralGB"])) * 1073741824); } catch (Exception why) { Fault("salud", why); return; }
        foreach (HealthArea one in areas) { Control[] card; if (!areaCards.TryGetValue(one.Name, out card)) continue; string role = one.State == "Mal" ? "danger" : one.State == "Mirar" ? "warn" : one.State == "Bien" ? "accent" : "muted"; card[0].Tag = role; card[0].ForeColor = (Color)colors[role == "danger" ? "Danger" : role == "warn" ? "Warn" : role == "accent" ? "Accent" : "Muted"]; string tip = Idioma.T(one.Name) + ": " + Idioma.T(one.Text) + "\n" + Idioma.T(one.Detail); foreach (Control part in card) tips.SetToolTip(part, tip); card[2].AccessibleName = tip; }
        areaNow = areas;
    }
    private readonly Dictionary<string, Control[]> areaCards = new Dictionary<string, Control[]>(); private List<HealthArea> areaNow;
    private void OpenArea(string name)
    {
        HealthArea one = areaNow == null ? null : areaNow.Find(x => x.Name == name); if (one == null) { Open("Diagnóstico"); return; } if (one.Page != "Diagnóstico") { Open(one.Page); if (one.Id == "salud") ShowDiskHealth(); return; } if (one.Id.Length > 0) OpenDiagRow(one.Id); else Open("Diagnóstico");
    }
    // Qué baja el número, de lo que más resta a lo que menos, y un botón para ir a lo primero o a lo que elijas.
    private void ShowScore()
    {
        if (score == null) { Open("Diagnóstico"); return; } string title = Idioma.T(score.Text) + ": " + Idioma.T(score.Points + " de 100"); if (score.Reasons.Count == 0) { Tell(title, "No encontré nada para mirar. El número sale de Diagnóstico y del espacio en el disco."); return; }
        ModernList list = List_(new[] { "Qué", "Qué encontré", "Resta" }, new[] { 230, 300, 80 }, 2, 1, score.Reasons.Count, 660); list.MultiSelect = false; ScoreReason chosen = score.Reasons[0];
        foreach (ScoreReason one in score.Reasons) { var row = new ListViewItem(one.Name) { Tag = one, ToolTipText = Idioma.T(one.Result) }; Cell(row, one.Result, null, null); Cell(row, "−" + one.Takes, one.Takes, null); list.Items.Add(row); }
        list.SelectedIndexChanged += delegate { if (list.SelectedItems.Count > 0) chosen = (ScoreReason)list.SelectedItems[0].Tag; }; list.DoubleClick += delegate { if (list.SelectedItems.Count > 0) list.FindForm().DialogResult = DialogResult.OK; }; list.Items[0].Selected = true;
        if (Ask(title, "Empiezo en 100 y resto por cada cosa para mirar. Elegí una para ver qué hacer.", "Ver qué hacer", "Cerrar", list, 710)) if (chosen.Page == "Diagnóstico") OpenDiagRow(chosen.Id); else Open(chosen.Page);
    }

    // ---- Qué hace el botón de cada renglón

    private void DiagGo()
    {
        Finding one = DiagPicked(); if (one == null) return;
        switch (one.Id)
        {
            case "lenta": ShowSlow((List<SlowMoment>)one.Data); break; case "arranque": ShowBoot((BootReport)one.Data); break; case "efecto": ShowEffect((ChangeEffect)one.Data); break; case "fps": if (FpsRunning) StopFps(); else StartFps((List<FpsTest>)one.Data); break; case "internet": TestNet(); break;
            case "video": var card = (VideoCard)one.Data; if (card.Page.StartsWith("https://")) Launch(card.Page); break; case "cuelgues": ShowCrashes((List<Crash>)one.Data); break; case "calor": ShowHeat((HeatReport)one.Data); break; case "antivirus": ShowSecurity(); break; case "bateria": ShowProcesses(); break; case "conflictos": ShowClashes((List<Clash>)one.Data); break; case "cambios": ShowChanges((List<PcChange>)one.Data); break; case "suspension": ShowRest((SleepFacts)one.Data); break;
            case "windows": ShowDrift((WindowsDrift)one.Data); break; case "fuga": ShowLeaks((List<Leaking>)one.Data); break; case "mejorar": ShowUpgrades((List<Upgrade>)one.Data); break; case "frenos": ShowLimits((List<HiddenLimit>)one.Data); break; case "dispositivos": ShowDevices((List<BadDevice>)one.Data); break;
            case "copias": ShowCopies(); break; case "extensiones": ShowExtensions((List<Extension>)one.Data); break; case "instalaciones": ShowInstalls((List<InstallNote>)one.Data); break; case "juegos": OpenTool("historial"); break; case "partidas": OpenTool("partidas"); break;
        }
    }
    // Una lista cuya última columna baja a un segundo renglón cuando no entra.
    private ModernList Told_(string[] names, int[] wide, int right, int rows, double width, int tall = 42) { ModernList list = List_(names, wide, right, names.Length - 1, rows, width); list.DetailColumn = names.Length - 1; list.SmallImageList.ImageSize = new Size(1, S(tall)); return list; }
    private ListViewItem Row_(string text, object tag, string tip) { return new ListViewItem(text) { Tag = tag, ToolTipText = tip, UseItemStyleForSubItems = false, ForeColor = (Color)colors["Ink"] }; }
    private static string Day_(DateTime when, string shape) { return when.ToString(Idioma.T(shape)); }

    private void ShowSlow(List<SlowMoment> some)
    {
        ModernList list = List_(new[] { "Cuándo", "Programa", "Al límite", "Hasta", "Duró" }, new[] { 150, 290, 120, 80, 80 }, 3, 1, Math.Min(12, some.Count) + 1, 740); list.Columns[4].TextAlign = HorizontalAlignment.Right;
        foreach (SlowMoment one in some.Take(100)) { var row = new ListViewItem(Day_(one.From, "ddd d/M HH:mm")); bool hot = one.Kind == "Calor"; row.SubItems[0].Tag = one.From; Cell(row, one.Name, null, null); Cell(row, hot ? "Temperatura" : one.Kind, null, null); Cell(row, one.Value + (hot ? " °C" : " %"), one.Value, null); Cell(row, Read_.Seconds(one.Seconds), one.Seconds, null); list.Items.Add(row); }
        if (Ask("¿Por qué anda lenta?", "Cada vez que la PC llegó al límite en los últimos 7 días, y qué programa fue. Si uno se repite y no lo usás, quitalo desde Optimizar.", "Quitar procesos", "Cerrar", list, 790)) { Open("Optimizar"); ShowRemovable(); }
    }
    private void ShowBoot(BootReport report)
    {
        if (report == null) return; ModernList list = List_(new[] { "Programa", "Arrancó a los", "Trabajó", "Leyó del disco" }, new[] { 310, 110, 100, 120 }, 1, 0, Math.Min(12, report.Programs.Count), 680); list.Columns[2].TextAlign = list.Columns[3].TextAlign = HorizontalAlignment.Right;
        foreach (BootProgram one in report.Programs) { var row = new ListViewItem(one.Name); Cell(row, one.At + " s", one.At, null); Cell(row, one.Cpu.ToString("0.0") + " s", one.Cpu, null); Cell(row, Data.Size(one.Read), one.Read, null); list.Items.Add(row); }
        if (Ask("Qué demora el arranque", "El " + Day_(report.Date, "d/M") + " a las " + report.Date.ToString("HH:mm") + " la PC quedó tranquila " + report.Seconds + " segundos después de mostrar el escritorio. Los que más trabajaron en ese rato son los que más la demoran.", "Ir a Arranque", "Cerrar", list, 730)) Open("Arranque");
    }
    private void ShowEffect(ChangeEffect effect)
    {
        List<DatedChange> changes = effect.Changes.OrderByDescending(one => one.Date).ToList(); if (changes.Count == 0) return; ModernList list = List_(new[] { "Qué cambiaste", "Cuándo" }, new[] { 430, 170 }, -1, 0, Math.Min(10, changes.Count) + 1, 660);
        foreach (DatedChange one in changes) { var row = new ListViewItem(one.Name); Cell(row, Day_(one.Date, "d/M/yyyy HH:mm"), one.Date, null); list.Items.Add(row); }
        var parts = new List<string> { effect.Before.HasValue ? "Antes, la PC quedaba tranquila en " + effect.Before + " segundos; ahora, en " + effect.Now + ". Es el valor del medio de hasta cinco arranques de cada lado." : "Todavía no tengo tres arranques medidos de cada lado para comparar." }; parts.AddRange(BootBook.Extras(effect)); parts.Add("Cualquiera se puede deshacer desde Optimizar o Arranque.");
        if (effect.Verdict == "Peor")
        {
            parts.Add("Si volvés atrás, no te los recomiendo más."); if (!Ask("¿Sirvieron los cambios?", Tip(" ", parts.ToArray()), "Volver atrás", "Cerrar", list, 710)) return;
            Do("Dejando todo como estaba…", () => new object[] { Restorer.Some(folder, Restorer.Of(Restorer.Find(folder), effect.Changes), WakeAll, Say), new Tweaker(folder).States() }, made => Restored(made, false)); return;
        }
        if (Ask("¿Sirvieron los cambios?", Tip(" ", parts.ToArray()), "Ir a Optimizar", "Cerrar", list, 710)) Open("Optimizar");
    }
    private void ShowClashes(List<Clash> all)
    {
        if (all.Count == 0) return; ModernList list = Told_(new[] { "Qué manejan", "Quiénes", "Por qué importa" }, new[] { 190, 220, 440 }, -1, all.Count * 2, 860, 58); foreach (Clash one in all) { ListViewItem row = Row_(Idioma.T(one.Job), one, Idioma.T(one.Why)); Cell(row, string.Join(", ", one.Names.ToArray()), null, null); Cell(row, one.Why, null, null); list.Items.Add(row); }
        Ask("Programas que se pisan", "Son programas abiertos ahora que hacen el mismo trabajo. No cierro ninguno: elegís vos.", "Entendido", "", list, 910);
    }
    private void ShowHeat(HeatReport report)
    {
        if (report == null) return; ModernList list = List_(new[] { "Mes", "Lo habitual", "Lo más alto", "Días jugados" }, new[] { 200, 130, 130, 130 }, 1, 0, Math.Min(10, report.Months.Count), 640); list.Columns[2].TextAlign = list.Columns[3].TextAlign = HorizontalAlignment.Right;
        foreach (HeatMonth one in report.Months) { var row = new ListViewItem(CultureInfo.CurrentCulture.TextInfo.ToTitleCase(one.Month.ToString("MMMM yyyy"))); row.SubItems[0].Tag = one.Month; Cell(row, one.Degrees + " °C", one.Degrees, null); Cell(row, one.Max + " °C", one.Max, null); Cell(row, one.Days.ToString(), one.Days, null); list.Items.Add(row); }
        Ask("Temperatura al jugar", !report.Rise.HasValue ? "Miro la placa de video mientras jugás, desde el " + Day_(report.Since, "d/M/yyyy") + ". Con tres días de juego recientes y cinco de hace dos meses o más, te digo si calienta más que antes." : report.Rise >= 6 ? "En las últimas dos semanas calienta " + report.Rise + " °C más que hace unos meses. Suele ser polvo en los ventiladores o pasta térmica gastada. También sube si jugás a algo más pesado." : "Calienta más o menos lo mismo que hace unos meses.", "Entendido", "", list, 690);
    }
    // Qué cambió en los días antes de una falla.
    private static string Recent(List<PcChange> log, DateTime failed)
    {
        List<PcChange> near = ChangeLog.Near(log, failed); if (near.Count == 0) return Idioma.T("No anoté cambios en los tres días anteriores."); return Idioma.T("Poco antes cambió:") + " " + string.Join(", ", near.Take(4).Select(one => one.Name + (one.Now.Length > 0 ? " " + one.Now : "")).ToArray()) + (near.Count > 4 ? "…" : ".") + " " + Idioma.T("Es una pista, no una prueba.");
    }
    private void ShowChanges(List<PcChange> all)
    {
        ModernList list = List_(new[] { "Cuándo", "Qué", "Nombre", "Cómo quedó" }, new[] { 120, 190, 330, 260 }, -1, 2, Math.Min(11, all.Count) + 1, 910);
        foreach (PcChange one in all.Take(200)) { ListViewItem row = Row_(Day_(one.When, "d/M HH:mm"), one, one.Name); Cell(row, Idioma.T(ChangeLog.Title(one.Kind)) + " · " + Idioma.T(one.What), null, null); Cell(row, one.Name, null, null); Cell(row, one.What == "Cambió" && one.Before.Length > 0 ? Idioma.T(one.Before) + " → " + Idioma.T(one.Now) : Idioma.T(one.Now.Length > 0 ? one.Now : one.Before), null, null); list.Items.Add(row); }
        Ask("¿Qué cambió en mi PC?", "Lo más nuevo primero. La hora es la de mi revisión diaria: el cambio fue entre esa y la anterior.", "Entendido", "", list, 960);
    }
    private void ShowCrashes(List<Crash> all)
    {
        List<PcChange> log = ChangeLog.All(folder); TextLabel before = Maker.Label(Idioma.T("Elegí uno para ver qué cambió poco antes."), Font_("Small"), "muted", false); before.AutoSize = false; before.Size = new Size(S(880), S(38));
        ModernList list = Told_(new[] { "Qué pasó", "Dónde", "Veces", "Última vez", "Qué significa" }, new[] { 140, 200, 60, 110, 350 }, 2, Math.Min(9, all.Count) + 2, 880); foreach (Crash one in all.Take(60)) { var row = new ListViewItem(one.Kind) { ToolTipText = Idioma.T(one.Text) }; Cell(row, one.Name, null, null); Cell(row, one.Times.ToString(), one.Times, null); Cell(row, Day_(one.When, "d/M HH:mm"), one.When, null); Cell(row, one.Text, null, null); list.Items.Add(row); }
        list.SelectedIndexChanged += delegate { if (list.SelectedItems.Count > 0) before.Text = Recent(log, all[list.SelectedItems[0].Index].When); }; Panel panel = Maker.Box(DockStyle.None, 0, ""); before.Location = new Point(0, list.Height + S(10)); panel.Size = new Size(list.Width, before.Bottom + S(4)); panel.Controls.AddRange(new Control[] { list, before });
        Ask("Cuelgues y pantallas azules", "Lo que Windows anotó en los últimos 30 días, de lo más grave a lo más leve.", "Entendido", "", panel, 930);
    }

    // Quién impide suspenderla pide permiso; lo demás se ve siempre.
    private void ShowRest(SleepFacts facts)
    {
        ModernList list = Told_(new[] { "Qué", "Quién", "Detalle" }, new[] { 170, 260, 350 }, 3, 9, 790); Action<string, string, string> add = (what, who, text) => { ListViewItem row = Row_(what, null, text); Cell(row, who, null, null); Cell(row, text, null, null); list.Items.Add(row); };
        foreach (SleepRow one in facts.Blocks) add("No la deja dormir", one.Name, one.Text); foreach (SleepRow one in facts.Timers) add("La va a despertar", one.Name, one.Text);
        if (facts.Woke.HasValue) add("La despertó", facts.WokeBy.Length > 0 ? facts.WokeBy : "Windows no anotó quién", Day_(facts.Woke.Value, "d/M HH:mm")); foreach (string one in facts.Devices) add("Puede despertarla", one, "Se cambia en el Administrador de dispositivos, en «Administración de energía».");
        list.EmptyText = "No hay nada anotado."; string[] said = facts.Say();
        if (facts.Asked) { Ask("¿Por qué no se suspende?", said[1] + ".\n" + said[2], "Entendido", "", list, 840); return; }
        if (!Ask("¿Por qué no se suspende?", said[1] + ".\n" + said[2], "Ver quién lo impide", "Cerrar", list, 840)) return;
        Do("Preguntándole a Windows…", () => { string[] told = Raised.Ask(folder, "suspension", new object[] { new Hashtable { { "Indice", 0 } } }); SleepBook.Add(facts, told.FirstOrDefault()); return facts; }, made => { if (!made.Asked) { statusText.Text = "No diste el permiso de Windows, así que no pude ver quién la mantiene despierta."; return; } ShowRest(made); });
    }

    private void TestNet() { Do("Probando la conexión…", () => NetReport.Read(Say), made => { network = made; statusText.Text = Idioma.T(made.Verdict()[1]) + "."; findingsTime = DateTime.MinValue; Diagnose(); if (made.Connected) ShowNet(made); }); }
    private void ShowNet(NetReport report)
    {
        ModernList list = List_(new[] { "Programa", "Bajó", "Subió" }, new[] { 320, 110, 110 }, 1, 0, Math.Min(9, report.Use.Count), 580); list.Columns[2].TextAlign = HorizontalAlignment.Right; list.EmptyText = "Windows no me dejó ver qué programas usaron internet.";
        foreach (NetUse one in report.Use) { var row = new ListViewItem(one.Name); Cell(row, Data.Size(one.Down), one.Down, null); Cell(row, Data.Size(one.Up), one.Up, null); list.Items.Add(row); }
        string near = report.Near.Lost == report.Near.Sent ? "tu módem no contesta estas pruebas" : Convert.ToInt32(report.Near.Average) + " ms hasta el módem", dns = Listed(report.Dns.FindAll(one => one.Ms >= 0), one => Idioma.T(one.Name) + " " + Convert.ToInt32(one.Ms) + " ms"), last = report.Cuts.Count > 0 ? ", el último el " + Day_(report.Cuts.Max(one => one.When), "d/M HH:mm") : "";
        string text = "•  " + Idioma.T("Respuesta: " + near + " y " + Convert.ToInt32(report.Far.Average) + " ms hasta internet. Se perdieron " + report.Far.Lost + " de " + report.Far.Sent + " pruebas.") + "\n•  " + Tip(" ", "DNS (traduce los nombres de las páginas): " + dns + ".", report.Advice) + "\n•  " + Idioma.T("Cortes en 7 días: " + report.Cuts.Count + last + ".") + "\n\n" + Idioma.T("En las últimas 24 horas los programas movieron " + Data.Size(report.Use.Sum(one => one.Total)) + ":");
        Ask("Tu conexión", text, "Entendido", "", list, 630);
    }

    private void ShowDevices(List<BadDevice> all)
    {
        if (all.Count == 0) return; ModernList list = Told_(new[] { "Dispositivo", "Qué le pasa" }, new[] { 270, 540 }, -1, Math.Min(7, all.Count) * 2, 860, 46); list.MultiSelect = false; foreach (BadDevice one in all) { var row = new ListViewItem(one.Name) { Tag = one, ToolTipText = Idioma.T(one.Reason) + "\n" + one.Id }; Cell(row, one.Reason, null, null); list.Items.Add(row); }
        BadDevice chosen = all.Find(one => one.Page.Length > 0); list.SelectedIndexChanged += delegate { if (list.SelectedItems.Count > 0) chosen = (BadDevice)list.SelectedItems[0].Tag; };
        if (!Ask("Dispositivos y controladores", "Es lo que avisa el Administrador de dispositivos. Elegí uno y te abro la página oficial del fabricante. Antes probá Windows Update: en «Actualizaciones opcionales» suele estar el controlador.", chosen != null ? "Abrir la página oficial" : "Abrir Windows Update", "Cerrar", list, 910)) return;
        Launch(chosen != null && chosen.Page.StartsWith("https://") ? chosen.Page : "ms-settings:windowsupdate-optionalupdates");
    }
    private void ShowExtensions(List<Extension> all)
    {
        if (all.Count == 0) return; ModernList list = Told_(new[] { "Extensión", "Navegador", "Estado", "Qué puede hacer" }, new[] { 260, 100, 90, 440 }, -1, Math.Min(9, all.Count) + 2, 930);
        foreach (Extension one in all) { ListViewItem row = Row_(one.Name, one, one.Name + " " + one.Version + " · " + one.Who + "\n" + Idioma.T(one.Can)); Cell(row, one.Browser, null, "Muted"); Cell(row, one.On ? "Activa" : "Apagada", null, one.On ? "Accent" : "Muted"); Cell(row, one.Can, null, one.On && one.Wide ? "Warn" : "Muted"); list.Items.Add(row); }
        Ask("Extensiones del navegador", "Muchas necesitan ver las páginas para funcionar, como un bloqueador de anuncios: no es malo por sí solo. Desconfiá de las que no recuerdes haber puesto. Para quitar una, abrí el menú de extensiones del navegador.", "Entendido", "", list, 980);
    }
    private void ShowInstalls(List<InstallNote> all)
    {
        if (all.Count == 0) return; ModernList list = Told_(new[] { "Programa", "Instalado", "Qué apareció" }, new[] { 260, 100, 450 }, 1, Math.Min(9, all.Count) + 2, 860);
        foreach (InstallNote one in all) { var row = new ListViewItem(one.Name) { ToolTipText = one.Places.Count > 0 ? string.Join("\n", one.Places.ToArray()) : one.Name }; Cell(row, Day_(one.Date, "d/M/yyyy"), one.Date, null); Cell(row, one.Several ? "Se instaló junto con otro: no sé qué es de cada uno" : one.Places.Count > 0 ? string.Join("; ", one.Places.ToArray()) : "Nada nuevo a la vista", null, null); list.Items.Add(row); }
        Ask("Qué dejó cada instalación", "Cuando quites uno desde Aplicaciones, esto se suma a la búsqueda de restos. Aparece sin marcar, para que lo revises.", "Entendido", "", list, 910);
    }
    private void ShowUpgrades(List<Upgrade> all)
    {
        ModernList list = Told_(new[] { "Pieza", "Estado", "Qué haría", "Por qué" }, new[] { 130, 100, 260, 430 }, -1, all.Count + 1, 950, 58); foreach (Upgrade one in all) { ListViewItem row = Row_(one.Part, one, Idioma.T(one.Why)); Cell(row, one.State, null, one.State == "Conviene" ? "Warn" : one.State == "Está bien" ? "Accent" : "Muted"); Cell(row, one.What, null, "Ink"); Cell(row, one.Why, null, "Muted"); list.Items.Add(row); }
        Ask("¿Qué me conviene mejorar?", "Lo saco de lo que medí en tu PC, no de una lista de ofertas. Antes de comprar, fijate qué piezas acepta tu placa madre.", "Entendido", "", list, 1000);
    }
    private void ShowLimits(List<HiddenLimit> all)
    {
        ModernList list = Told_(new[] { "Qué miré", "Estado", "Qué encontré" }, new[] { 220, 90, 640 }, -1, all.Count + 1, 950, 58); foreach (HiddenLimit one in all.OrderBy(one => !one.Bad)) { string fix = one.Fix ?? ""; ListViewItem row = Row_(one.Name, one, Tip("\n", one.What, fix)); Cell(row, one.Bad ? "Mirar" : "Bien", null, one.Bad ? "Warn" : "Accent"); Cell(row, Tip(" ", one.What, fix), null, fix.Length > 0 ? "Ink" : "Muted"); list.Items.Add(row); }
        bool screen = all.Exists(one => one.Id == "monitor" && one.Bad); if (Ask("Frenos ocultos", "Cosas que frenan la PC sin que se note y que no arregla ningún ajuste. Lo que sí puedo arreglar yo aparece en Optimizar.", screen ? "Abrir Pantalla avanzada" : "Entendido", screen ? "Cerrar" : "", list, 1000) && screen) Launch("ms-settings:display-advanced");
    }

    // ---- Memoria que no para de crecer y lo que cambió Windows

    private void ShowLeaks(List<Leaking> all)
    {
        if (all.Count == 0) return; ModernList list = List_(new[] { "Programa", "Empezó con", "Ahora usa", "Hace" }, new[] { 300, 120, 120, 100 }, 1, 0, Math.Min(8, all.Count) + 1, 680); list.Columns[2].TextAlign = list.Columns[3].TextAlign = HorizontalAlignment.Right; list.CheckBoxes = true;
        foreach (Leaking one in all) { var row = new ListViewItem(one.Name) { Tag = one, ToolTipText = one.Path }; Cell(row, Data.Size(one.Before), one.Before, null); Cell(row, Data.Size(one.Now), one.Now, null); Cell(row, one.Hours + " h", one.Hours, null); list.Items.Add(row); } var picks = new List<Leaking>(); list.ItemChecked += delegate { if (list.IsHandleCreated && !list.Disposing) picks = list.CheckedItems.Cast<ListViewItem>().Select(one => (Leaking)one.Tag).ToList(); };
        if (!Ask("Memoria que no para de crecer", "Su memoria creció hora tras hora sin bajar. Marcá los que quieras reiniciar: los cierro como si tocaras la X y los vuelvo a abrir. Si tienen algo sin guardar, preguntan y quedan abiertos.", "Reiniciar los marcados", "Cerrar", list, 730)) return; if (picks.Count == 0) { statusText.Text = "No marcaste nada, así que no cambié nada."; return; }
        Do("Reiniciando lo que elegiste…", () => picks.ConvertAll(one => new KeyValuePair<string, string>(one.Name, one.Restart(folder, Say) ?? "")), made =>
        {
            List<KeyValuePair<string, string>> good = made.FindAll(one => one.Value.Length == 0), bad = made.FindAll(one => one.Value.Length > 0); statusText.Text = (good.Count > 0 ? "Reinicié " + Listed(good, one => one.Key) + "." : "No pude reiniciar nada.") + Failed(bad, one => one.Key, one => one.Value); findingsTime = DateTime.MinValue; Diagnose();
        });
    }
    private void ShowDrift(WindowsDrift drift)
    {
        if (drift == null || drift.Tweaks.Count == 0) return; ModernList list = Told_(new[] { "Ajuste", "Ahora", "Qué cambia" }, new[] { 280, 140, 400 }, -1, Math.Min(9, drift.Tweaks.Count) + 1, 860); foreach (TweakState one in drift.Tweaks) { var row = new ListViewItem(one.Name) { ToolTipText = Idioma.T(one.What) }; Cell(row, one.Now, null, null); Cell(row, one.What, null, null); list.Items.Add(row); }
        string text = Tip(" ", drift.Date.HasValue ? "Después de la última actualización de Windows, del " + Day_(drift.Date.Value, "d/M") + ", estos ajustes ya no están como los dejé." : "Después de la última actualización de Windows estos ajustes ya no están como los dejé.", drift.Tweaks.Exists(one => one.Admin) ? "Para ponerlos otra vez, Windows te pide permiso una sola vez." : "") + "\n\n" + Idioma.T("Si los cambiaste vos, cerrá esta ventana y no los toco.");
        if (!Ask("Windows cambió ajustes tuyos", text, "Ponerlos como estaban", "Dejarlos así", list, 910)) { WindowsDrift.Clear(folder); DiagnoseAgain(); return; }
        List<string> ids = drift.Tweaks.ConvertAll(one => one.Id); Do("Poniendo los ajustes como estaban…", () => { var by = new Tweaker(folder); List<TweakResult> done = by.Apply(ids, Say); WindowsDrift.Watch(folder); return new object[] { done, by.States() }; }, made => { TweaksDone((List<TweakResult>)made[0], (List<TweakState>)made[1], "puse otra vez", "puse otra vez"); DiagnoseAgain(); });
    }

    // ---- Copia de carpetas

    private void ShowCopies()
    {
        var plan = new FolderCopy(folder); bool ready_ = plan.Serial.Length > 0 || plan.Unit.Length > 0;
        // La primera vez propone las de siempre; se guardan recién si elegís un disco.
        if (plan.Folders.Count == 0) foreach (Environment.SpecialFolder one in new[] { Environment.SpecialFolder.MyDocuments, Environment.SpecialFolder.DesktopDirectory, Environment.SpecialFolder.MyPictures }) { string path = Environment.GetFolderPath(one); if (path.Length > 0 && Directory.Exists(path)) plan.Folders.Add(path); }
        string system = Path.GetPathRoot(Environment.SystemDirectory); Do("Mirando tus discos…", () => CopyDrive.All().FindAll(one => !Programs.Same(one.Unit, system) || Programs.Same(plan.Unit, system)), found => CopyDialog(plan, found, ready_));
    }
    private void CopyDialog(FolderCopy plan, List<CopyDrive> discs, bool used)
    {
        CopyDrive current = CopyDrive.Find(plan.Serial, plan.Unit, discs);
        // El disco elegido no está: se muestra igual, para no cambiarlo por otro sin que te des cuenta.
        if (current == null && used) { current = new CopyDrive { Unit = plan.Unit, Serial = plan.Serial, Missing = true }; discs.Insert(0, current); } if (discs.Count == 0) { Tell("Copia de tus carpetas", "Para que la copia sirva tiene que estar en otro disco. Conectá uno externo o un pendrive y volvé a entrar."); return; }
        var panel = Maker.Box(DockStyle.None, 0, ""); panel.Size = new Size(S(600), S(268)); var box = new ListBox { Font = Font_("Body"), IntegralHeight = false, BorderStyle = BorderStyle.None, Dock = DockStyle.Fill, AccessibleName = Idioma.T("Carpetas para copiar") }; box.Items.AddRange(plan.Folders.ToArray());
        var field = new CardPanel { Radius = S(6), Tag = "field", Padding = Pad(8, 8, 8, 8), Size = new Size(S(600), S(130)) }; field.Controls.Add(box); List<string> chosen = plan.Folders; Action keep = () => chosen = box.Items.Cast<string>().ToList();
        ModernButton add = Button_("Agregar", 0xE710, () => { using (var pick = new FolderBrowserDialog { Description = Idioma.T("Elegí una carpeta") }) { if (pick.ShowDialog(panel.FindForm()) != DialogResult.OK || box.Items.Contains(pick.SelectedPath)) return; string why = FolderCopy.Block(pick.SelectedPath, ""); if (why.Length > 0) MessageBox.Show(panel.FindForm(), Idioma.T("No puedo copiar esa carpeta: " + why + "."), "NitroSweep"); else { box.Items.Add(pick.SelectedPath); keep(); } } }, 0); add.Location = new Point(0, S(140));
        ModernButton remove = Button_("Quitar", 0xE738, () => { if (box.SelectedIndex >= 0) { box.Items.RemoveAt(box.SelectedIndex); keep(); } }, 0); remove.Location = new Point(add.Right + S(8), S(140));
        TextLabel where = Maker.Label("Copiar en", Font_("Body"), "", false), often = Maker.Label("Avisarme si pasaron", Font_("Body"), "", false); where.SetBounds(0, S(194), S(190), S(24)); often.SetBounds(0, S(238), S(190), S(24)); ModernCombo disk = Maker.Combo(390, Font_("Body")), each = Maker.Combo(200, Font_("Body")); disk.Location = new Point(S(200), S(188)); each.Location = new Point(S(200), S(232)); disk.AccessibleName = Idioma.T("Copiar en"); each.AccessibleName = Idioma.T("Avisarme si pasaron");
        foreach (CopyDrive one in discs) disk.Items.Add(one.Unit.TrimEnd('\\') + " " + one.Name + " · " + (one.Missing ? Idioma.T("no está conectado") : Data.Size(one.Free) + " " + Idioma.T("libres") + (one.SameDisk ? " · " + Idioma.T("mismo disco que Windows") : ""))); int[] days = { 7, 15, 30 }; foreach (int one in days) each.Items.Add(Idioma.T(one + " días"));
        int at = disk.SelectedIndex = Math.Max(0, discs.IndexOf(current)), pace = each.SelectedIndex = Math.Max(0, Array.IndexOf(days, plan.Each)); disk.SelectedIndexChanged += delegate { at = disk.SelectedIndex; }; each.SelectedIndexChanged += delegate { pace = each.SelectedIndex; }; panel.Controls.AddRange(new Control[] { field, add, remove, where, disk, often, each });
        bool go = Ask("Copia de tus carpetas", "Copio solo lo nuevo y lo que cambió, y guardo la última versión de cada archivo. Lo que borres del original queda en la copia. No bajo lo que está solo en la nube.", "Copiar ahora", "Cerrar", panel, 650);
        // Sin apretar «Copiar ahora» también se guarda, si ya la usabas: es la forma de sacar una carpeta o de no usarla más.
        if (!go && !used) return; CopyDrive to = discs[Math.Max(0, at)]; plan.Folders = chosen; plan.Each = days[Math.Max(0, pace)]; if (go && !to.Missing) { plan.Unit = to.Unit; plan.Serial = to.Serial; }
        // Sin carpetas la copia queda sin usar: si después solo mirás el diálogo, no se guardan las que propone.
        if (plan.Folders.Count == 0) plan.Unit = plan.Serial = ""; if (used || plan.Folders.Count > 0) plan.Save(); if (plan.Folders.Count == 0) { statusText.Text = "Listo: sin carpetas elegidas, no copio ni te aviso."; DiagnoseAgain(); return; } if (!go) { DiagnoseAgain(); return; }
        if (to.Missing) { statusText.Text = "El disco de la copia no está conectado. Conectalo y probá de nuevo, o elegí otro."; return; } Do("Copiando tus carpetas…", () => plan.Run(Say), done => { statusText.Text = FolderCopy.Say(done); DiagnoseAgain(); });
    }

    // ---- Informe para pedir ayuda

    private void SaveReport()
    {
        if (findings == null) { statusText.Text = "Esperá a que termine la revisión."; return; } string path; using (var pick = new SaveFileDialog { Filter = Idioma.T("Texto (*.txt)|*.txt") + "|" + Idioma.T("Informe técnico") + " (*.html)|*.html|" + Idioma.T("Datos") + " (*.json)|*.json", FileName = Idioma.T("Informe de la PC") }) { if (pick.ShowDialog(this) != DialogResult.OK) return; path = pick.FileName; }
        List<Finding> rows = findings; Do("Armando el informe…", () => { string end = Path.GetExtension(path).ToLowerInvariant(); File.WriteAllText(path, end == ".html" ? TechReport.Page(TechReport.Gather(folder, version, rows)) : end == ".json" ? Data.Write(TechReport.Gather(folder, version, rows)) : ErrorBook.Report(folder, version, rows, Hardware.Read()), new System.Text.UTF8Encoding(end != ".json")); return true; }, made => { statusText.Text = "Guardé el informe. Saqué tu usuario y el nombre de la PC; dale una leída antes de mandarlo."; OpenPlace(path); });
    }

    // ---- Volver todo como estaba

    private void RestoreAll()
    {
        if (Wait_()) return; Do("Mirando qué cambié en Windows…", () => new object[] { Restorer.Find(folder), Restorer.Later(folder) }, found =>
        {
            var items = (List<RestoreItem>)found[0]; var later = (List<string>)found[1];
            if (items.Count == 0) { Tell("Volver todo como estaba", "No hay nada para deshacer: no tengo anotado ningún cambio mío en Windows."); return; } ModernList list = List_(new[] { "Qué cambié", "Tipo", "Cuándo" }, new[] { 340, 170, 130 }, -1, 0, Math.Min(9, items.Count), 680); list.CheckBoxes = true;
            foreach (RestoreItem one in items) { var row = new ListViewItem(one.Name) { Tag = one, Checked = true }; Cell(row, one.Kind, null, null); Cell(row, string.IsNullOrEmpty(one.Date) ? "encendido" : Data.Age(one.Date), one.Date, null); list.Items.Add(row); }
            // Por sesión: lo que cambiaste en un mismo rato. Siempre se puede marcar de a uno.
            List<RestoreSession> sessions = Restorer.Sessions(items).Take(12).ToList(); ModernCombo which = Maker.Combo(330, Font_("Body")); which.AccessibleName = Idioma.T("Qué deshacer"); which.Items.Add(Idioma.T("Todo")); foreach (RestoreSession one in sessions) which.Items.Add(Day_(one.Date, "d/M/yyyy HH:mm") + " · " + Idioma.T(one.Items.Count == 1 ? "1 cambio" : one.Items.Count + " cambios")); which.SelectedIndex = 0;
            which.SelectedIndexChanged += delegate { int at = which.SelectedIndex - 1; foreach (ListViewItem row in list.Items) row.Checked = at < 0 || sessions[at].Items.Contains((RestoreItem)row.Tag); };
            Panel panel = Maker.Box(DockStyle.None, 0, ""); which.Location = Point.Empty; list.Location = new Point(0, which.Height + S(8)); panel.Size = new Size(list.Width, list.Bottom); panel.Controls.AddRange(new Control[] { which, list }); string moved = later.Count == 0 ? "" : "\n\n" + Idioma.T("Esto cambió después y no lo toco: " + string.Join(", ", later.Take(5).ToArray()) + (later.Count > 5 ? "…" : "") + ".");
            if (!Ask("Volver todo como estaba", Idioma.T("Deshago lo marcado, también lo que cambiaste en «Seguridad». Windows puede pedirte permiso hasta tres veces.") + "\n\n" + Idioma.T("No vuelven los archivos que limpiaste ni los programas que desinstalaste: lo que esté en la cuarentena lo recuperás desde ahí.") + moved, "Deshacer lo marcado", "Cancelar", panel, 730, true)) return;
            List<RestoreItem> picks = list.Items.Cast<ListViewItem>().Where(row => row.Checked).Select(row => (RestoreItem)row.Tag).ToList(); if (picks.Count == 0) { statusText.Text = "No marcaste nada, así que no cambié nada."; return; } bool whole = picks.Count == items.Count;
            if (whole || picks.Exists(one => one.Id == "ModoJuego")) StopGames(); Do("Dejando todo como estaba…", () => new object[] { whole ? Restorer.Run(folder, WakeAll, Say) : Restorer.Some(folder, picks, WakeAll, Say), new Tweaker(folder).States() }, made => Restored(made, whole));
        });
    }
    private void Restored(object[] made, bool whole)
    {
        List<RestoreResult> bad = ((List<RestoreResult>)made[0]).FindAll(one => !string.IsNullOrEmpty(one.Why)); Fresh(); tweaks = (List<TweakState>)made[1]; tune = null; if (tweakList != null) { FillTweaks(); RefreshTune(); } auto.Text = PilotText(); findingsTime = DateTime.MinValue; Diagnose();
        afterScan = bad.Count > 0 ? "Volví casi todo." + Failed(bad, one => one.Name, one => one.Why) : !whole ? "Listo: deshice lo que marcaste. Reiniciá la compu para terminar." : "Listo: quedó todo como estaba. Reiniciá la compu para terminar."; ScanApps();
    }

    // ---- Momentos lentos, calor e instalaciones: se anotan mientras la app está abierta

    private void Watch(bool on) { if (on) { SlowWatch.Start(); LeakWatch.Start(); spikeTimer.Start(); } else { SlowWatch.Stop(); LeakWatch.Stop(); spikeTimer.Stop(); } }
    private void WatchInstalls(bool on) { if (on) { InstallWatch.Start(InstallBook.Roots(), InstallBook.Skip); installTimer.Start(); } else { InstallWatch.Stop(); installTimer.Stop(); } }
    private void StartWatching()
    {
        spikeTimer.Tick += delegate { Try_("vigilar la PC", () => { TakeSpikes(); HeatWarning(); LeakWarning(); }); };
        installTimer.Tick += delegate { if (quiet.Contains("instalaciones")) return; InstallWatch.Scan scan = InstallWatch.Take(); if (scan != null) Quiet("instalaciones", () => { InstallBook.Update(folder, scan, DateTime.Now); return true; }, made => { }); };
        Watch(On("MirarPicos")); WatchInstalls(On("VigilarInstalaciones"));
    }
    // La placa de video se mira solo con algo a pantalla completa: preguntarle seguido no la dejaría descansar.
    private void TakeSpikes()
    {
        var found = new List<SlowWatch.Spike>(SlowWatch.Take()); if (SlowWatch.Running && Presence.IsBusy())
        {
            HeatProbe.Card hot = HeatProbe.Cards().OrderByDescending(one => one.Celsius).FirstOrDefault(); if (hot != null) try { HeatBook.Add(folder, hot.Celsius, DateTime.Now); } catch (Exception) { }
            if (hot != null && hot.Celsius >= 88) { heatNote = Convert.ToInt32(hot.Celsius); found.Add(new SlowWatch.Spike { When = DateTime.Now, Kind = "Calor", Name = "Placa de video", Path = "", Value = heatNote }); }
        }
        if (found.Count > 0) SlowBook.Add(folder, found);
    }
    private DateTime driveHeat;
    private void HeatWarning()
    {
        // Los SSD, cada diez minutos: pasados los 70 °C se frenan solos.
        if ((DateTime.Now - driveHeat).TotalMinutes >= 10) { driveHeat = DateTime.Now; if (!Hushed() && (DateTime.Now - Read_.When(settings["UltimoAvisoSsd"])).TotalDays >= 3) Quiet("calor-ssd", DiskLives.Hottest, most => { if (most < 70) return; Put("UltimoAvisoSsd", DateTime.Now.ToString("o")); Balloon("Un SSD se calentó", "Llegó a " + most + " °C. Con ese calor se frena solo: dejale aire o ponele un disipador.", "Disco"); }); }
        if (heatNote == 0 || Hushed()) return; int heat = heatNote; heatNote = 0; DateTime last = Read_.When(settings["UltimoAvisoCalor"]); if ((DateTime.Now - last).TotalDays < 3) return; Put("UltimoAvisoCalor", DateTime.Now.ToString("o")); Balloon("La placa de video se calentó", "Llegó a " + heat + " °C. Limpiá los ventiladores y dejale aire.", "Diagnóstico");
    }
    private void LeakWarning() { if (Hushed()) return; foreach (Leaking one in Leaking.Read()) if (leaksTold.Add(one.Process)) { Balloon("Un programa no para de pedir memoria", one.Name + " ya usa " + Data.Size(one.Now) + ". Tocá para ver qué hacer.", "Diagnóstico"); return; } }

}
