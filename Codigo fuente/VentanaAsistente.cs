// La página Asistente de la ventana en C#, el botón «Gemini» de cada página, las tarjetas de sus revisiones y el plan que se confirma.
using System;
using System.Collections;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Windows.Forms;

public sealed partial class MainWindow
{
    // La charla vive solo mientras la app está abierta: no se guarda en el disco.
    private readonly List<AskTurn> chat = new List<AskTurn>(); private AskJob asking; private string askKind = "", askSeen = "", askOffered = "\0"; private int askFrom;
    private RichTextBox chatBox; private TextBox askText; private ModernButton askSend, askSee, askNew, askWho; private CardPanel askSetup; private Panel askSetupGap, askOffersBox; private FlowLayoutPanel askOffers;
    private LocalModel AskLocal { get { return LocalModel.Of(settings["AsistenteLocal"]); } }
    private bool AskReady { get { return AskLocal != null || Assistant.Accepted(settings); } }

    private void BuildAssistant()
    {
        PageInfo info = Array.Find(all, p => p.Name == "Asistente"); PageHeader top = Header_(info); AskTitle(top);
        askWho = Button_("Quién contesta", 0xE77B, ChooseWho, 0); askSee = Button_("Qué ve", 0xE946, ShowAskData, 8); askNew = Button_("Charla nueva", 0xE710, () => { chat.Clear(); ShowChat(); AskControls(); }, 8); top.Actions.Controls.AddRange(new Control[] { askWho, askSee, askNew });
        // Antes de la primera pregunta: qué se manda y a quién.
        askSetup = Maker.Card(18, "accent"); askSetup.Dock = DockStyle.Top; askSetup.Height = S(96); FlowLayoutPanel side = Maker.Flow(DockStyle.Right); side.Controls.Add(Main_("Ver y aceptar", 0, ShowTerms));
        Maker.Banner(askSetup, ((char)0xE8BD).ToString(), Font_("IconBig"), Maker.Label("Antes de empezar", Font_("Section"), "", true), Maker.Label("Contesta Gemini, por internet. Mirá qué se manda y, si estás de acuerdo, empezá.", Font_("Body"), "muted", true), side); askSetupGap = Maker.Box(DockStyle.Top, 12, ""); askSetup.Visible = askSetupGap.Visible = false;
        CardPanel card = Maker.Card(18, ""); card.Dock = DockStyle.Fill; chatBox = new RichTextBox { Dock = DockStyle.Fill, ReadOnly = true, BorderStyle = BorderStyle.None, DetectUrls = false, ScrollBars = RichTextBoxScrollBars.Vertical, Font = Font_("Body"), AccessibleName = Idioma.T("Charla con el asistente") }; card.Controls.Add(chatBox);
        // Debajo de la charla: preguntas para empezar o lo que propone la última respuesta.
        askOffersBox = Maker.Box(DockStyle.Bottom, 50, ""); askOffers = Maker.Flow(DockStyle.Fill); askOffers.AutoSize = false; askOffers.WrapContents = true; askOffers.Padding = Pad(0, 8, 0, 0); askOffersBox.Controls.Add(askOffers); askOffered = "\0"; askOffersBox.SizeChanged += delegate { OffersRoom(); };
        Panel bar = Maker.Box(DockStyle.Bottom, 58, ""), right = Maker.Box(DockStyle.Right, 0, ""); askText = new TextBox { Multiline = true, MaxLength = 1000, Font = Font_("Body"), AccessibleName = Idioma.T("Tu pregunta") };
        askText.KeyDown += (s, e) => { if (e.KeyCode != Keys.Enter || e.Shift) return; e.SuppressKeyPress = true; if (askSend.Enabled && asking == null) Send(askText.Text); }; CardPanel field = Field_(askText, 12, 9); field.Dock = DockStyle.Fill;
        askSend = Main_("Preguntar", 0xE724, () => { if (asking != null) asking.Stop(); else Send(askText.Text); }); askSend.Margin = Padding.Empty; right.Width = askSend.Width + S(10); askSend.Location = new Point(S(10), S(12));
        // Con otro tamaño de letra el botón no crece justo lo mismo que su lugar.
        askSend.Resize += delegate { int need = askSend.Width + S(10); if (right.Width != need && asking == null) right.Width = need; }; right.Controls.Add(askSend); Maker.Stack(bar, new Control[] { right, field });
        Maker.Stack(info.Body, new Control[] { top.Panel, askSetup, askSetupGap, Maker.Box(DockStyle.Bottom, 12, ""), bar, askOffersBox, card }); PageScroll(info.Body, 60);
    }
    private void ShowAssistant() { Fresh(); AskControls(); ShowChat(); if (askText.CanFocus) askText.Focus(); }
    // Qué se ve y qué se puede tocar, según lo que falte y lo que esté haciendo.
    private void AskControls()
    {
        if (chatBox == null) return; bool ready_ = AskReady, busy = asking != null, mine = askKind == "pregunta"; Maker.Show(askSetup, !ready_); Maker.Show(askSetupGap, !ready_); askSee.Enabled = askWho.Enabled = !busy; askNew.Enabled = !busy && chat.Count > 0; askText.Enabled = ready_; askSend.Enabled = ready_ && (!busy || mine);
        askSend.Glyph = ((char)(mine ? 0xE711 : 0xE724)).ToString(); Resize_(askSend, mine ? "Detener" : "Preguntar"); Offers(ready_ && !busy);
    }

    // ---- Quién contesta: Gemini, por internet, o un modelo que ya está en esta PC

    private void AskTitle(PageHeader top) { LocalModel local = AskLocal; top.Subtitle.Text = local == null ? "Preguntame por tu PC o pedime que la limpie y la optimice. Contesta Gemini, de Google." : "Preguntame por tu PC o pedime que la limpie y la optimice. Contesta " + local.Name + ", en esta PC y sin internet."; }
    // Bajar el modelo tarda: va aparte, sin frenar la app, y el avance se ve en el mismo botón.
    private AskJob fetching; private readonly System.Windows.Forms.Timer ollamaTimer = new System.Windows.Forms.Timer { Interval = 30000 };
    private void StartOllama() { LocalChat.Wake = () => OwnOllama.Start(folder); ollamaTimer.Tick += delegate { if (asking != null || fetching != null) OwnOllama.Touch(); else OwnOllama.StopIdle(DateTime.UtcNow); if (!OwnOllama.Running && fetching == null) ollamaTimer.Stop(); }; }
    private void EndOllama() { ollamaTimer.Stop(); if (fetching != null) fetching.Stop(); OwnOllama.Stop(); }
    private void FetchModel()
    {
        string size = Data.Size(OwnOllama.ModelBytes + (OwnOllama.Exe(folder) == null ? OwnOllama.ZipBytes : 0)); if (!Ask("Instalar un modelo en esta PC", "Bajo Ollama y el modelo " + OwnOllama.Model + " de sus páginas oficiales: " + size + ". Podés seguir usando la app mientras tanto.\n\nNo queda nada abierto: lo prendo cuando preguntás y lo apago a los tres minutos. Anda mejor con una placa de video de 6 GB o más; sin ella contesta más lento. Lo borrás desde acá cuando quieras.", "Bajar", "Cancelar", null, 560)) return;
        var job = new AskJob(); fetching = job; ollamaTimer.Start(); Resize_(askWho, "Bajando…"); statusText.Text = "Bajando el modelo. Te aviso cuando esté.";
        var by = new System.Threading.Thread(() =>
        {
            string why = ""; try { OwnOllama.Install(folder, job, (what, at) => Back(() => { if (fetching == job) Resize_(askWho, at < 0 ? what + "…" : what + " " + at + " %"); })); } catch (Exception fault) { why = fault.Message; Fault("modelo", fault); }
            Back(() => { if (fetching != job) return; fetching = null; Resize_(askWho, "Quién contesta"); if (job.Cancel) { statusText.Text = "Corté la descarga. Si la retomás, sigue desde donde quedó."; return; } if (why.Length > 0) { statusText.Text = why; Tell("No salió", why); return; } Answers(LocalChat.Ollama + "|" + OwnOllama.Model); });
        }) { IsBackground = true, Priority = System.Threading.ThreadPriority.BelowNormal }; by.Start();
    }
    private void DropModel()
    {
        if (!Ask("Borrar el modelo de esta PC", "Borro Ollama y el modelo que bajé: " + Data.Size(OwnOllama.Bytes(folder)) + ". Vuelve a contestar Gemini. Para usarlo otra vez hay que bajarlo de nuevo.", "Borrar", "Cancelar", null, 500, true)) return;
        Do("Borrando el modelo…", () => { OwnOllama.Remove(folder); return true; }, made => { if (AskLocal != null) Answers(""); statusText.Text = "Listo: borré el modelo. Contesta Gemini."; });
    }
    private void Answers(string chosen)
    {
        Put("AsistenteLocal", chosen); AskTitle(Array.Find(all, p => p.Name == "Asistente").Header); foreach (ModernButton one in askButtons) AskName(one); AskHome(); AskControls(); statusText.Text = chosen.Length == 0 ? "Listo: contesta Gemini." : "Listo: contesta " + AskLocal.Name + ", sin salir de tu PC.";
    }
    private void ChooseWho()
    {
        if (fetching != null) { if (Ask("Bajando el modelo", "Todavía se está bajando. Si lo cortás, después sigue desde donde quedó.", "Cortar la descarga", "Seguir", null, 468) && fetching != null) fetching.Stop(); return; }
        if (asking == null) { ollamaTimer.Start(); WhoAsk(); }
    }
    private void WhoAsk() { Do("Buscando modelos en esta PC…", () => LocalChat.Find(), WhoDialog); }
    private void WhoDialog(List<LocalModel> some)
    {
        LocalModel now = AskLocal; ModernList list = Told_(new[] { "Quién", "Dónde", "Ocupa", "Qué cambia" }, new[] { 250, 110, 90, 330 }, 2, Math.Min(8, some.Count + 2), 800, 58); list.MultiSelect = false; string chosen = now == null ? "" : now.Key;
        ListViewItem first = Row_("Gemini", "", "Gemini"); Cell(first, "Por internet", null, "Muted"); Cell(first, "—", 0L, "Muted"); Cell(first, "Contesta mejor y no usa la memoria de tu PC. Manda la pregunta y el resumen de tu PC a Google.", null, null); list.Items.Add(first);
        foreach (LocalModel one in some) { ListViewItem row = Row_(one.Name, one.Key, one.Name); Cell(row, one.App, null, "Muted"); Cell(row, one.Bytes > 0 ? Data.Size(one.Bytes) : "—", one.Bytes, null); Cell(row, "Nada sale de tu PC. El modelo se carga recién al preguntar y usa memoria de la placa mientras contesta.", null, null); list.Items.Add(row); }
        bool has = some.Exists(one => one.Name == OwnOllama.Model);
        if (!has) { ListViewItem row = Row_("Instalar un modelo liviano", "*bajar", OwnOllama.Model); long size = OwnOllama.ModelBytes + (OwnOllama.Exe(folder) == null ? OwnOllama.ZipBytes : 0); Cell(row, "Se baja", null, "Muted"); Cell(row, Data.Size(size), size, null); Cell(row, "Lo bajo y lo dejo listo. Nada sale de tu PC y anda sin internet.", null, null); list.Items.Add(row); }
        if (OwnOllama.Mine(folder)) { ListViewItem row = Row_("Borrar el modelo de esta PC", "*borrar", "Borrar el modelo de esta PC"); Cell(row, OwnOllama.Model, null, "Muted"); Cell(row, "—", 0L, "Muted"); Cell(row, "Saca Ollama y el modelo que bajé, y devuelve el espacio.", null, null); list.Items.Add(row); }
        foreach (ListViewItem one in list.Items) if ((string)one.Tag == chosen) one.Selected = true; if (list.SelectedItems.Count == 0) { first.Selected = true; chosen = ""; } list.SelectedIndexChanged += delegate { if (list.SelectedItems.Count > 0) chosen = (string)list.SelectedItems[0].Tag; };
        string text = some.Count > 0 ? "Elegí quién contesta tus preguntas. Con un modelo de tu PC no pido consejo solo: contesta nada más que cuando preguntás." : "Elegí quién contesta tus preguntas. En esta PC todavía no hay modelos: si querés, bajo uno liviano.";
        if (!Ask("Quién contesta", text, "Elegir", "Cancelar", list, 850) || chosen == (now == null ? "" : now.Key)) return;
        if (chosen == "*bajar") { FetchModel(); return; } if (chosen == "*borrar") { DropModel(); return; } Answers(chosen);
    }
    private readonly List<ModernButton> askButtons = new List<ModernButton>();
    private ModernButton askHome; private void AskHome() { if (askHome != null) askHome.Text = Idioma.T(AskLocal != null ? "Preguntar al asistente" : "Preguntar a Gemini"); }
    private void AskName(ModernButton one) { bool local = AskLocal != null; Resize_(one, local ? "Asistente" : "Gemini"); one.AccessibleName = Idioma.T(local ? "Preguntale al asistente" : "Preguntale a Gemini"); }

    // ---- Un pedido por vez, sin frenar la ventana

    private bool Assist<T>(string kind, string says, Func<AskJob, T> work, Action<T, string> done)
    {
        if (asking != null) return false; var job = new AskJob { Local = AskLocal }; asking = job; askKind = kind; if (job.Local != null) ollamaTimer.Start(); AskControls(); if (kind != "pregunta") statusText.Text = says;
        job.Changed = () => Back(() => { if (asking != job || askKind != "pregunta") return; string now = job.Partial.Length > 0 ? job.Partial : job.Text; if (now != askSeen) { askSeen = now; Pending(now); } });
        System.Threading.Tasks.Task.Factory.StartNew(() =>
        {
            T made = default(T); string why = ""; try { made = work(job); } catch (Exception fault) { why = fault.Message; Fault("asistente", fault); }
            Back(() => { asking = null; askKind = ""; if (kind != "pregunta" && !working && statusText.Text == Idioma.T(says)) statusText.Text = ""; try { done(made, why); } finally { AskControls(); } });
        }, System.Threading.Tasks.TaskCreationOptions.LongRunning); return true;
    }

    // Cuenta qué se manda y a quién. Sin el sí, el asistente no manda nada.
    private void ShowTerms()
    {
        if (asking != null) return; string text = "Con cada pregunta mando lo que escribas, lo último de la charla y el resumen de tu PC que está en «Qué ve»: discos, memoria, ajustes, y nombres de programas y de juegos. Nada de archivos, rutas ni tu usuario.\n\nTambién le pido consejo solo, con ese mismo resumen y el de tu equipo para jugar: al analizar en Optimizar, al abrir Arranque o Juegos y al terminar una partida, con lo que midió. Lo apagás en Ajustes.\n\nPuede prepararte un plan para limpiar, optimizar o jugar. No cambia nada hasta que lo revises y lo confirmes.\n\n" +
            "Va al servidor de NitroSweep, que se lo pasa a Gemini, de Google. El servidor no guarda lo que preguntás: solo cuenta cuántas hacés por día, con un código que cambia todos los días en lugar de tu dirección de internet.\n\nGoogle puede usarlo para mejorar sus productos y lo pueden leer personas: no escribas datos personales. También pide ser mayor de 18 años.";
        if (!Ask("Antes de usar el asistente", text, "Acepto, soy mayor de 18", "Ahora no", null, 600)) return; Put("AsistenteAcepto", true); Put("AsistentePermiso", Assistant.Terms); AskControls(); statusText.Text = "Listo: ya podés preguntar."; if (askText != null && askText.CanFocus) askText.Focus();
    }
    private bool Loaded { get { return apps != null && starts != null && found != null && thoughts != null; } }
    // Se arma en la ventana: son listas que solo ella toca.
    private AskData AskFacts()
    {
        Fresh(); SystemAnalysis known = tune ?? firstTune; var made = new AskData { Analyzed = Loaded, GameMode = On("ModoJuego"), Sleep = On("DormirFondo"), Auto = On("OptimizarSolo"), Tweaks = tweaks ?? (known == null ? null : known.Tweaks), Security = security == null ? null : security.Modes }; if (known != null) made.Score = known.Score; if (health != null) made.Health = health.ToList();
        if (found != null) made.Caches = found.ToList(); if (thoughts != null) made.Ideas = thoughts.ToList(); if (apps != null) made.Apps = apps.FindAll(one => one.Advised && !one.Ignored); if (starts != null) made.Starts = starts.FindAll(one => one.On);
        var history = new HistoryData(Data.Read(Path.Combine(folder, "historial.json"))); foreach (DriveInfo one in DriveInfo.GetDrives()) try { if (one.DriveType != DriveType.Fixed || !one.IsReady) continue; long perDay; int? full; history.Forecast(one.Name, one.AvailableFreeSpace, DateTime.Now, out perDay, out full); made.Drives.Add(new AskDrive { Letter = one.Name.TrimEnd('\\'), Free = one.AvailableFreeSpace, Bytes = one.TotalSize, Days = full > 0 && full <= 365 ? full : null }); } catch (IOException) { }
        if (Loaded) try { made.Games = Games.List(folder, apps, false).OrderByDescending(one => one.Last ?? DateTime.MinValue).Select(one => new[] { one.Name, one.Last.HasValue ? Data.Age(one.Last.Value.ToString("o")) : "" }).ToList(); } catch (Exception) { }
        List<Hashtable> stored = new Quarantine(folder).Items(); made.Kept = stored.Count; made.KeptBytes = stored.Sum(one => Data.Long(one["Bytes"])); return made;
    }

    // ---- La charla

    private void Send(string question)
    {
        question = question.Trim(); if (question.Length == 0) { askText.Focus(); return; } if (asking != null || !AskReady) return; List<AskTurn> before = chat.ToList(); chat.Add(new AskTurn { Mine = true, Text = question }); askSeen = ""; askText.Text = ""; ShowChat(); AskData data = AskFacts();
        Assist("pregunta", "", job => Assistant.Ask(folder, question, before, data, job), (made, why) =>
        {
            // Si falló, la pregunta vuelve a la caja, para no escribirla de nuevo.
            if (why.Length > 0) { askText.Text = question; chat[chat.Count - 1].Failed = true; chat.Add(new AskTurn { Text = why, Failed = true }); ShowChat(); return; }
            string text = made.Text; if (made.Cancelled) text = text.Length > 0 ? text + "…" : "Detenido."; else if (made.Cut) text += "… (la respuesta era muy larga y se cortó)";
            chat.Add(new AskTurn { Text = text, Action = made.Action, Items = made.Items, Failed = made.Cancelled && made.Text.Length == 0 }); ShowChat(); if (page != null && page.Name == "Asistente" && Visible) { askText.Enabled = true; askText.Focus(); }
        }); Pending("Mirando cómo está tu PC…");
    }
    private void Write_(string text, string font, string color) { chatBox.SelectionStart = chatBox.TextLength; chatBox.SelectionLength = 0; chatBox.SelectionFont = Font_(font); chatBox.SelectionColor = (Color)colors[color]; chatBox.AppendText(Idioma.T(text)); }
    private void ShowChat()
    {
        if (chatBox == null) return; chatBox.Clear();
        if (chat.Count == 0) { Write_("¿Qué querés saber de tu PC?", "Section", "Ink"); Write_("\n\n", "Body", "Muted"); Write_("Miro el espacio, la memoria, los discos, el arranque y las mejoras pendientes, y te contesto con eso. Puedo equivocarme: los datos exactos están en cada página.", "Body", "Muted"); Write_("\n\n", "Body", "Muted"); Write_("Pedime que limpie, que optimice o que prepare la PC para jugar: te armo el plan y no cambio nada hasta que lo confirmes. La charla no se guarda en esta PC.", "Body", "Muted"); }
        foreach (AskTurn one in chat) { if (chatBox.TextLength > 0) Write_("\n\n", "Small", "Muted"); Write_(one.Mine ? "Vos" : "Asistente", "Strong", one.Mine ? "Muted" : "Accent"); Write_("\n", "Strong", "Muted"); Write_(one.Text, "Body", one.Failed && !one.Mine ? "Warn" : "Ink"); }
        askFrom = chatBox.TextLength; if (askKind == "pregunta" && askSeen.Length > 0) Pending(askSeen); else { if (chat.Count == 0) chatBox.SelectionStart = 0; chatBox.ScrollToCaret(); }
    }
    // La respuesta mientras llega: solo se reescribe ese pedazo.
    private void Pending(string text)
    {
        if (chatBox == null || asking == null) return; WindowAppearance.HoldPainting(chatBox.Handle);
        try { chatBox.ReadOnly = false; chatBox.Select(askFrom, chatBox.TextLength - askFrom); chatBox.SelectedText = ""; Write_("\n\n", "Small", "Muted"); Write_("Asistente", "Strong", "Accent"); Write_("\n", "Strong", "Muted"); Write_(text, "Body", asking.Partial.Length > 0 ? "Ink" : "Muted"); chatBox.ScrollToCaret(); }
        finally { chatBox.ReadOnly = true; WindowAppearance.ReleasePainting(chatBox.Handle); }
    }
    private static readonly string[] askFirst = { "¿Qué limpio?", "¿Por qué anda lenta?", "¿Qué saco del arranque?", "Preparala para jugar" };
    private void Offers(bool on)
    {
        AskTurn last = chat.Count == 0 ? null : chat[chat.Count - 1]; string[] wanted = !on ? new string[0] : last == null ? askFirst : last.Action.Length > 0 ? new[] { last.Action } : new string[0]; string key = string.Join("|", wanted); if (key == askOffered) return; askOffered = key;
        foreach (Control old in askOffers.Controls.Cast<Control>().ToArray()) { askOffers.Controls.Remove(old); old.Dispose(); }
        foreach (string one in wanted) { string id = one; ModernButton made = last == null ? Button_(id, 0, () => Send(Idioma.T(id)), 0) : Button_(Assistant.ButtonOf(id), 0xE8DE, () => DoOffer(id), 0); made.Margin = Pad(0, 0, 8, 0); askOffers.Controls.Add(made); Painter.Paint(made, colors, dark, Hues(), perfPart); } OffersRoom();
    }
    private void OffersRoom() { if (askOffersBox.Width < 100) return; int tall = Math.Max(S(50), askOffers.GetPreferredSize(new Size(askOffersBox.Width, 0)).Height + S(4)); if (askOffersBox.Height != tall) askOffersBox.Height = tall; }
    // Abre lo que el asistente propuso. Nada de esto borra ni cambia algo sin mostrarlo y preguntar antes.
    private void DoOffer(string id)
    {
        if (id == "plan") { AskTurn last = chat.LastOrDefault(); if (last != null && last.Action == "plan") StartPlan(last.Items); } else if (id == "analizar-pc") { if (Wait_()) return; Open("Optimizar"); Analyze_(); } else if (id == "procesos") { if (!Wait_()) ShowProcesses(); } else if (id == "memoria") { if (!Wait_()) ShowMemory(); }
        else if (id == "salud") { Open("Disco"); ShowDiskHealth(); } else if (Assistant.ButtonOf(id) != null) Open(Capital(id));
    }
    private void ShowAskData()
    {
        AskData data = AskFacts(); Assist("datos", "Juntando lo que ve el asistente…", job => Assistant.Fresh(folder, data), (text, why) =>
        {
            if (why.Length > 0) { Tell("No salió", why); return; } var box = new TextBox { Multiline = true, ReadOnly = true, ScrollBars = ScrollBars.Vertical, Font = Font_("Body"), TabStop = false, Text = string.Join("\r\n\r\n", Assistant.Shown(text)) }; CardPanel field = Field_(box, 12, 10); field.Size = new Size(S(652), S(330));
            Ask("Qué ve el asistente", AskLocal != null ? "Con cada pregunta le paso este resumen, lo que escribiste y lo último de la charla al modelo de tu PC. No sale de acá." : "Con cada pregunta mando este resumen, lo que escribiste y lo último de la charla al servidor de la app, que se lo pasa a Gemini. No lleva rutas, nombres de tus archivos ni tu usuario.", "Entendido", "", field, 700);
        });
    }

    // ---- El botón «Gemini»: abre el asistente con la pregunta de esa página

    private static readonly Dictionary<string, string> askPages = new Dictionary<string, string> {
        { "Limpieza", "¿Qué me conviene limpiar? Prepará el plan." }, { "Sugerencias", "¿Qué me conviene sacar para liberar espacio? Prepará el plan." }, { "Aplicaciones", "¿Qué programas me conviene desinstalar?" }, { "Arranque", "Sacá del arranque lo que me conviene." }, { "Optimizar", "Optimizá mi PC para que ande más rápido." },
        { "Juegos", "Prepará mi PC para jugar." }, { "Disco", "¿Cómo están mis discos y cómo libero espacio?" }, { "Diagnóstico", "¿Por qué anda lenta mi PC y qué puedo hacer?" }, { "Rendimiento", "¿Qué está frenando mi PC ahora y qué puedo hacer?" } };
    private void AskButton(PageInfo info)
    {
        string question; if (!askPages.TryGetValue(info.Name, out question)) return; FlowLayoutPanel flow = info.Name == "Juegos" ? gameActions : info.Header.Actions; string name = info.Name; if (flow.Controls.Count > 0) flow.Controls[0].Margin = new Padding(S(8), flow.Controls[0].Margin.Top, flow.Controls[0].Margin.Right, flow.Controls[0].Margin.Bottom);
        ModernButton made = Button_("Gemini", 0xE8BD, () => PageQuestion(name), 0); made.Name = name; made.AccessibleName = Idioma.T("Preguntale a Gemini"); askButtons.Add(made); if (AskLocal != null) AskName(made); flow.Controls.Add(made); flow.Controls.SetChildIndex(made, 0);
    }
    private void PageQuestion(string name) { Open("Asistente"); if (asking != null) return; string question = Idioma.T(askPages[name]); if (!AskReady) askText.Text = question; else Send(question); }

    // ---- Gemini acompaña: revisa solo al analizar, al abrir Arranque o Juegos y al terminar una partida

    private sealed class Gemini_ { public CardPanel Card; public Panel Gap; public TextLabel Title, Text; public ModernButton Plan, Chat; }
    private readonly Dictionary<string, Gemini_> gemini = new Dictionary<string, Gemini_>(); private readonly Dictionary<string, DateTime> geminiAsked = new Dictionary<string, DateTime>(); private readonly Dictionary<string, AskAnswer> geminiSaid = new Dictionary<string, AskAnswer>(); private readonly Dictionary<string, Action> geminiLate = new Dictionary<string, Action>(); private List<string> startAdvice = new List<string>();
    // La tarjeta, arriba de la página. Se oculta hasta que hay algo para mostrar.
    private CardPanel GeminiCard(string name)
    {
        var made = new Gemini_ { Card = Maker.Card(16, "accent"), Gap = Maker.Box(DockStyle.Top, 10, ""), Title = Maker.Label("", Font_("Strong"), "", true), Text = Maker.Label("", Font_("Body"), "muted", true) }; made.Card.Dock = DockStyle.Top; made.Card.Height = S(96); FlowLayoutPanel flow = Maker.Flow(DockStyle.Right); ModernButton hide = Button_("Ocultar", 0, () => HideGemini(name), 0);
        made.Chat = Button_("Seguir en el chat", 0xE8BD, () => Open("Asistente"), 8); made.Plan = Main_("Ver el plan", 0xE73E, () => { AskAnswer said; if (geminiSaid.TryGetValue(name, out said) && said.Items.Count > 0 && !Wait_()) StartPlan(said.Items); }); flow.Controls.AddRange(new Control[] { hide, made.Chat, made.Plan });
        // En Optimizar la lista va primero: una franja de un renglón, que se agranda al tocarla.
        bool thin = name == "Optimizar"; if (thin) { made.Card.Height = S(46); hide.Text = ""; hide.Glyph = ((char)0xE711).ToString(); hide.Padding = Pad(6, 7, 6, 7); hide.Size = hide.GetPreferredSize(Size.Empty); tips.SetToolTip(hide, "Ocultar"); }
        Maker.Banner(made.Card, ((char)0xE8BD).ToString(), Font_("IconBig"), thin ? null : made.Title, made.Text, flow);
        if (thin) { made.Card.Padding = Pad(14, 4, 10, 4); made.Text.Font = Font_("Small"); made.Text.Name = "Fino"; made.Text.AutoSize = false; made.Text.AutoEllipsis = true; made.Text.Height = S(20); made.Text.Cursor = Cursors.Hand; tips.SetToolTip(made.Text, "Tocá para leerlo entero"); made.Text.Click += delegate { made.Text.AutoSize = !made.Text.AutoSize; if (!made.Text.AutoSize) made.Text.Height = S(20); made.Card.PerformLayout(); PageAgain(); }; }
        made.Card.Visible = made.Gap.Visible = false; gemini[name] = made; return made.Card;
    }
    // Un cartel cambia su alto mientras se acomoda la página: se vuelve a acomodar una sola vez, apenas termina.
    private bool pageAgain;
    private void PageAgain() { if (pageAgain || !IsHandleCreated) return; pageAgain = true; Back(() => { pageAgain = false; if (page == null) return; foreach (Control one in page.Body.Controls.Cast<Control>().ToArray()) if (one.Visible && one is CardPanel) one.PerformLayout(); page.Body.PerformLayout(); }); }
    private void ShowGemini(string name, string title, string text, bool plan)
    {
        // Si la página todavía no se abrió, la tarjeta aparece al abrirla.
        Gemini_ one; if (!gemini.TryGetValue(name, out one)) { geminiLate[name] = () => ShowGemini(name, title, text, plan); return; } one.Title.Text = title; string flat = Assistant.Limit(System.Text.RegularExpressions.Regex.Replace(text, @"\s*\n+\s*", " "), name == "Arranque" ? 640 : 420);
        if (name == "Optimizar") { one.Text.AutoSize = false; one.Text.Height = S(20); flat = Idioma.T(title) + ". " + Idioma.T(flat); } one.Text.Text = flat; one.Plan.Visible = plan; one.Chat.Visible = askKind != "revision"; Maker.Show(one.Card, true); Maker.Show(one.Gap, true); PageAgain();
    }
    private void HideGemini(string name) { geminiLate.Remove(name); Gemini_ one; if (gemini.TryGetValue(name, out one)) { Maker.Show(one.Card, false); Maker.Show(one.Gap, false); } }
    // Cada revisión cuenta para el límite diario de Gemini: se repite a lo sumo cada tantas horas, salvo la de una partida.
    private bool GeminiReview(string kind, double hours = 6, AskSession session = null)
    {
        DateTime last; if (!Assistant.Alone(settings) || !Loaded || (geminiAsked.TryGetValue(kind, out last) && (DateTime.Now - last).TotalHours < hours)) return false; string on = kind == "optimizar" ? "Optimizar" : kind == "arranque" ? "Arranque" : "Juegos"; if (asking != null) return false;
        string says = kind == "optimizar" ? "Gemini está revisando el análisis…" : kind == "arranque" ? "Gemini está revisando qué se abre con Windows…" : "Gemini está buscando cómo mejorar tus juegos…"; AskData data = AskFacts();
        if (!Assist("revision", says, job => Assistant.Review(folder, kind, data, session, job), (made, why) => Reviewed(kind, on, session, made, why))) return false; geminiAsked[kind] = DateTime.Now;
        ShowGemini(on, kind == "partida" ? "Gemini está revisando tu partida de " + session.Name + "…" : says, "Seguís usando la app mientras tanto. No cambio nada sin que lo confirmes.", false); return true;
    }
    private void Reviewed(string kind, string on, AskSession session, AskAnswer made, string why)
    {
        // Sin la revisión, la página sigue igual. Si se acabó el límite, se vuelve a probar en unas horas.
        if (why.Length > 0 || made == null || made.Cancelled || made.Text.Length == 0) { HideGemini(on); if (why.Length > 0) statusText.Text = "Gemini no pudo revisar: " + why; return; }
        chat.Add(new AskTurn { Mine = true, Text = Assistant.Reviews[kind] }); chat.Add(new AskTurn { Text = made.Text, Action = made.Action, Items = made.Items }); if (page != null && page.Name == "Asistente") ShowChat(); geminiSaid[on] = made;
        string title = kind == "partida" ? "Gemini revisó tu partida de " + session.Name : kind == "optimizar" ? "Gemini revisó el análisis" : kind == "arranque" ? "Gemini revisó tu arranque" : "Gemini: para que tus juegos anden mejor"; if (kind == "arranque") { startAdvice = made.Items.ConvertAll(one => one.Key); FillStarts(); }
        ShowGemini(on, title, made.Text, made.Action == "plan" && made.Items.Count > 0); if (page == null || page.Name != on) statusText.Text = title + ". Lo ves en " + on + ".";
    }

    // ---- El plan: Gemini elige de la lista, la app lo muestra y la persona confirma

    // Los ajustes se miran de nuevo: entre la respuesta y el clic pudo cambiar algo.
    private void StartPlan(List<AskKey> items) { if (!Loaded) { statusText.Text = "Esperá a que termine de analizar la PC."; return; } Do("Armando el plan…", () => new Tweaker(folder).States(), now => { tweaks = now; if (tweakList != null) FillTweaks(); Fresh(); ShowPlan(Assistant.Plan(items, found, thoughts, starts, now, settings)); }); }
    private void ShowPlan(List<AskItem> plan)
    {
        if (plan.Count == 0) { Tell("Plan del asistente", "Ya está todo hecho: no queda nada de lo que propuso para cambiar."); return; } ModernList list = List_(new[] { "Qué", "Sección", "Tamaño", "Qué pasa" }, new[] { 270, 130, 85, 380 }, 2, 0, Math.Min(7, plan.Count) + 2, 900); list.CheckBoxes = true; list.DetailColumn = 3; list.SmallImageList.ImageSize = new Size(1, S(42)); var chosen = new List<AskItem>();
        foreach (AskItem one in plan) { var row = new ListViewItem(one.Name) { Tag = one, Checked = true, ToolTipText = one.Name + ": " + one.Note }; row.SubItems.Add(one.Group); row.SubItems.Add(one.Bytes > 0 ? Data.Size(one.Bytes) : "—").Tag = one.Bytes; row.SubItems.Add(one.Note); list.Items.Add(row); }
        Func<string, bool> has = kind => plan.Exists(one => one.Kind == kind); string text = Idioma.T("Lo eligió el asistente con los datos de tu PC. Destildá lo que no quieras: solo hago lo marcado."); if (has("Cache")) text += " " + Idioma.T("La limpieza no se puede deshacer, pero los programas vuelven a crear eso solos."); if (has("Sugerencia")) text += " " + Idioma.T("Lo que va a la cuarentena lo podés restaurar durante " + KeepDays() + " días.");
        if (has("Ajuste") || has("Arranque") || has("Modo")) text += " " + Idioma.T("Los cambios de Windows y del arranque se pueden deshacer."); if (plan.Exists(one => one.Admin)) text += " " + Idioma.T("Windows te puede pedir permiso.");
        if (!Ask("Plan del asistente", text, "Hacer lo marcado", "Cancelar", Picks(list, chosen), 950)) return; if (chosen.Count == 0) { statusText.Text = "No marcaste nada, así que no cambié nada."; return; } int level = tune == null ? 0 : tune.Load.Level;
        Do("Haciendo el plan…", () => Assistant.Run(folder, plan, chosen, level, Say), done => PlanFinished(chosen, done));
    }
    private void PlanFinished(List<AskItem> chosen, Assistant.PlanDone done)
    {
        tweaks = done.Tweaks; if (tweakList != null) FillTweaks(); if (chosen.Exists(one => one.Id == "dormir")) SetSleep(true); if (chosen.Exists(one => one.Id == "juego")) EnableGames(); if (done.Clean.Count > 0) { lastClean = done.Clean; if (cleanDetail != null) cleanDetail.Visible = true; } string text = Assistant.Say(done);
        // Queda en la charla: así Gemini sabe qué se hizo si se le sigue preguntando.
        if (asking == null) { chat.Add(new AskTurn { Text = "Plan hecho. " + text, Done = true }); ShowChat(); AskControls(); }
        foreach (Suggestion one in done.Moved) Forget(one); if (done.Moved.Count > 0) IdeasChanged(); RefreshTune(); bool begins = chosen.Exists(one => one.Kind == "Arranque"); if (done.Clean.Count > 0) { if (begins) startsAgain = true; Analyze(null, text); } else if (begins) ScanStarts(() => text, "Mirando qué arranca con Windows…"); else statusText.Text = text;
    }
    private bool startsAgain; // Al terminar de analizar, mirar también el arranque: el plan lo cambió.
}
