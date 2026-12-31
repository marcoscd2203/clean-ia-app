// La página Ajustes de la ventana en C#: mismas tarjetas, controles, avisos y textos que la versión completa.
using System;
using System.Collections;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Windows.Forms;

public sealed partial class MainWindow
{
    // El programa compilado y sus novedades: los pone quien abre la ventana. En una prueba quedan vacíos.
    public string Launcher = "", News = "";
    private SmoothScrollPanel setScroll; private CardPanel setAuto, setAi, setLevels, setFolders, setUpdate, setData; private bool setFilling, setFlowing;
    private readonly Dictionary<string, ModernCheck> setChecks = new Dictionary<string, ModernCheck>(); private readonly Dictionary<string, ModernNumber> setNumbers = new Dictionary<string, ModernNumber>(); private readonly Dictionary<string, ModernCombo> setLevelOf = new Dictionary<string, ModernCombo>(); private readonly Dictionary<string, ListBox> setBoxes = new Dictionary<string, ListBox>();
    private readonly List<Panel> setHalves = new List<Panel>(); private readonly List<Control[]> setRows = new List<Control[]>(), setKinds = new List<Control[]>(); private ModernCombo setLanguage, setLetter; private TextLabel aiState, aiDetail; private ModernButton aiOn, aiOff;

    // Cada casilla con su texto: también las encuentra el buscador, sin armar la página.
    private static readonly Dictionary<string, string> setWords = new Dictionary<string, string> {
        { "AutoLimpieza", "Limpiar solo lo que está en nivel Automático, sin preguntar" },
        { "Bandeja", "Quedarme en la bandeja y arrancar con Windows" },
        { "NoMolestar", "No molestar mientras jugás, presentás o usás algo en pantalla completa" },
        { "AtajoGlobal", "Abrirme con Ctrl+Alt+L desde cualquier lado" },
        { "Administrador", "Abrirme siempre como administrador" },
        { "ResumenSemanal", "Mandarme un resumen cada semana: lo que liberé, cómo viene el disco y qué creció" },
        { "Explorador", "Agregar «Analizar con NitroSweep» al clic derecho de las carpetas" },
        { "GeminiAyuda", "Que Gemini me ayude solo: al analizar, al abrir Arranque o Juegos y al terminar una partida" },
        { "Animaciones", "Animaciones de la interfaz" },
        { "PuntoRestauracion", "Crear un punto de restauración de Windows antes de varios cambios que piden permiso" },
        { "VigilarInstalaciones", "Anotar qué deja cada programa que instalo, para quitarlo completo" },
        { "ActualizarSolo", "Actualizarme sola cuando salga una versión nueva" } };

    private CardPanel SetCard(string title, string subtitle, double height)
    {
        CardPanel card = Maker.Card(22, ""); card.Dock = DockStyle.Top; card.Height = S(height); card.Controls.Add(SetText(title, "Section", "", 22, 18)); if (subtitle.Length > 0) card.Controls.Add(SetText(subtitle, "Small", "muted", 22, 44)); return card;
    }
    private TextLabel SetText(string text, string font, string role, double x, double y) { TextLabel made = Maker.Label(text, Font_(font), role, true); made.Location = new Point(S(x), S(y)); return made; }
    private void SetCheck(CardPanel card, string name, double y, Action<bool> changed) { ModernCheck made = Check_(setWords[name], "Body", false, on => { if (!setFilling) changed(on); }); made.Name = name; made.Location = new Point(S(22), S(y)); setChecks[name] = made; card.Controls.Add(made); }
    private void SetNumber(CardPanel card, double y, string before, string after, string name, int min, int max)
    {
        TextLabel label = SetText(before, "Body", "", 22, y + 4), tail = SetText(after, "Body", "muted", 0, y + 4); var number = new ModernNumber { Maximum = max, Minimum = min, Font = Font_("Body"), Size = new Size(S(112), S(29)), Name = name, AccessibleName = Idioma.T(before) }; number.Top = S(y);
        number.ValueChanged += delegate { if (!setFilling) Put(name, (int)number.Value); }; card.Controls.AddRange(new Control[] { label, number, tail }); setNumbers[name] = number; setRows.Add(new Control[] { label, number, tail });
    }
    // Lo que no entra a lo ancho sigue en otro renglón, y lo de abajo se corre. Primero el número y lo que sigue; lo de adelante usa lo que queda.
    private readonly Hashtable setLabelRoom = new Hashtable(); private int setRoomed; private double setScaled;
    private void SetRoom(bool again)
    {
        if (setScroll == null || setHalves.Count < 2 || setAuto.Width < 100 || (!again && setRoomed == setAuto.Width && setScaled == scale)) return; setRoomed = setAuto.Width; setScaled = scale; setScroll.SuspendLayout();
        try
        {
            foreach (Control[] one in setRows) { int after = Math.Min(S(130), one[2].GetPreferredSize(Size.Empty).Width), space = Math.Max(S(120), setAuto.Width - S(60) - one[1].Width - after); setLabelRoom[one[0]] = space; one[0].MaximumSize = new Size(space, 0); one[1].Left = one[0].Left + one[0].GetPreferredSize(new Size(space, 0)).Width + S(8); one[2].Left = one[1].Right + S(8); }
            foreach (CardPanel one in new[] { setAuto, setAi, setLevels, setUpdate, setData }) Maker.CardFlow(one, setLabelRoom); foreach (Control[] one in setKinds) { one[0].Left = Math.Min(S(370), setLevels.Width - one[0].Width - S(22)); one[1].Left = one[0].Left - S(100); one[1].Visible = one[0].Left >= S(365); }
            setFolders.Height = host.DisplayRectangle.Width < S(650) ? S(506) : S(280); SetHalves();
        }
        finally { setScroll.ResumeLayout(); }
    }
    private FlowLayoutPanel SetFlow(CardPanel card, double y, params Control[] some) { FlowLayoutPanel flow = Maker.Flow(DockStyle.None); flow.Location = new Point(S(14), S(y)); flow.Controls.AddRange(some); card.Controls.Add(flow); return flow; }
    private ModernCombo SetPick(CardPanel card, string label, double x, double y, double wide, string[] options, Action<int> chosen)
    {
        ModernCombo made = Maker.Combo(wide, Font_("Body")); made.AccessibleName = Idioma.T(label); made.Location = new Point(S(x), S(y)); foreach (string one in options) made.Items.Add(Idioma.T(one)); made.SelectedIndexChanged += delegate { if (!setFilling && made.SelectedIndex >= 0) chosen(made.SelectedIndex); }; card.Controls.Add(made); return made;
    }

    private void BuildSettings()
    {
        PageInfo info = Array.Find(all, p => p.Name == "Ajustes"); PageHeader top = Header_(info); top.Subtitle.Text = "Todo se guarda al instante."; setScroll = new SmoothScrollPanel { Dock = DockStyle.Fill, Tag = "", Padding = Pad(0, 0, 12, 16) };

        // Modo autónomo.
        setAuto = SetCard("Modo autónomo", "Qué hago solo, sin preguntarte.", 768);
        SetCheck(setAuto, "AutoLimpieza", 80, on => { Put("AutoLimpieza", on); auto.Text = PilotText(); });
        SetCheck(setAuto, "Bandeja", 112, SetAutonomy); setAuto.Controls.Add(SetText("Mido el espacio libre cada 30 minutos, limpio cuando hace falta y te aviso con una notificación.", "Small", "muted", 42, 138));
        SetNumber(setAuto, 174, "Limpiar también cuando queden menos de", "GB en el disco del sistema", "UmbralGB", 1, 2000); SetNumber(setAuto, 212, "Vaciar de la Papelera lo que tenga más de", "días (0 = nunca)", "DiasPapelera", 0, 365);
        SetNumber(setAuto, 250, "Borrar definitivamente de la cuarentena después de", "días", "DiasCuarentena", 1, 365); SetNumber(setAuto, 288, "Sugerir archivos que no usás hace más de", "días", "DiasSinUso", 7, 3650);
        SetCheck(setAuto, "NoMolestar", 330, on => Put("NoMolestar", on)); SetCheck(setAuto, "AtajoGlobal", 362, on => { Put("AtajoGlobal", on); HotKey_(on); });
        SetCheck(setAuto, "Administrador", 394, SetAdmin); setAuto.Controls.Add(SetText("Windows te pregunta una vez al abrirme, y no de nuevo por cada cosa. Desde la bandeja arranco sin ese permiso.", "Small", "muted", 42, 420));
        SetCheck(setAuto, "ResumenSemanal", 464, on => Put("ResumenSemanal", on)); SetCheck(setAuto, "Explorador", 496, SetExplorer);
        SetCheck(setAuto, "GeminiAyuda", 528, on => { Put("GeminiAyuda", on); if (on && Data.Long(settings["AsistentePermiso"]) < 3) { ShowTerms(); SyncSettings(); } });
        SetCheck(setAuto, "Animaciones", 560, on => { Put("Animaciones", on); Motion.Off = !on; }); SetCheck(setAuto, "PuntoRestauracion", 592, on => Put("PuntoRestauracion", on));
        SetCheck(setAuto, "VigilarInstalaciones", 624, on => { Put("VigilarInstalaciones", on); WatchInstalls(on); });
        setAuto.Controls.Add(SetText(Idioma.English ? "Language" : "Idioma · Language", "Body", "", 22, 664)); setLanguage = SetPick(setAuto, "Idioma · Language", 170, 658, 200, new[] { "El de Windows", "Español", "English" }, at => { Put("Idioma", languages[at]); statusText.Text = "Listo: cambio de idioma la próxima vez que me abras. Para que sea ahora, tocá Salir en el ícono de la bandeja y abrime de nuevo."; });
        setAuto.Controls.Add(SetText("Tamaño de la letra", "Body", "", 22, 704)); setLetter = SetPick(setAuto, "Tamaño de la letra", 170, 698, 200, new[] { "Pequeña", "Mediana", "Grande" }, at => { Put("Letra", letters[at]); zoomTimer.Stop(); zoomTimer.Start(); });
        setAuto.Controls.Add(SetText("Además se adapta sola: en una ventana o pantalla más grande, crece todo junto.", "Small", "muted", 22, 734));

        // Un nivel para cada categoría.
        List<string[]> kinds = Preferences.Kinds(); setLevels = SetCard("Qué hacer con cada categoría", "Automático: lo hago solo.  Sugerido: te lo muestro y decidís vos.  Nunca: no lo toco.", 84 + 38 * kinds.Count); double y = 80;
        foreach (string[] one in kinds)
        {
            string id = one[0]; bool ask = Preferences.OnlyAsk(id); setLevels.Controls.Add(SetText(one[1], "Body", "", 22, y + 4)); TextLabel sort = SetText(Preferences.IsCache(id) ? "caché" : "sugerencia", "Small", "muted", 270, y + 6); setLevels.Controls.Add(sort);
            setLevelOf[id] = SetPick(setLevels, one[1], 370, y, 150, ask ? Preferences.LevelNames.Skip(1).ToArray() : Preferences.LevelNames, at => { Preferences.SetLevel(folder, id, Preferences.Levels[ask ? at + 1 : at]); LevelsChanged(); }); setKinds.Add(new Control[] { setLevelOf[id], sort }); y += 38;
        }

        setFolders = SetCard("Carpetas", "", 280); SetBox("Carpetas vigiladas", "Ahí busco instaladores viejos, duplicados y archivos grandes.", "CarpetasVigiladas"); SetBox("Nunca tocar", "Nada dentro de estas carpetas se limpia ni se sugiere.", "Exclusiones"); setFolders.Resize += delegate { SetHalves(); };

        setData = SetCard("Datos y registro", "NitroSweep " + version + " · los datos se guardan en " + folder, 186);
        SetFlow(setData, 80, Button_("Abrir registro", 0xE8A5, () => { string log = Path.Combine(folder, "registro-limpieza.log"); if (File.Exists(log)) Launch2("notepad.exe", "\"" + log + "\""); else statusText.Text = "Todavía no hay registro."; }, 8), Button_("Abrir carpeta de datos", 0xE8B7, () => Launch2("explorer.exe", "\"" + folder + "\""), 8), Button_("Olvidar lo aprendido", 0xE7A7, ForgetLearned, 8));
        SetFlow(setData, 128, Button_("Ver el historial", 0xE9D2, () => Open("Historial"), 8), Button_("Exportar ajustes", 0xE74E, ExportSettings, 8), Button_("Importar ajustes", 0xE8B7, ImportSettings, 8));

        // IA local: opcional, se instala y desinstala desde acá.
        setAi = SetCard("IA local", "Opcional. Aprende qué sugerencias aceptás y elige el mejor momento para limpiar. Funciona sin internet.", 196); aiState = SetText("", "Body", "", 22, 84); aiDetail = SetText("", "Small", "muted", 22, 108); setAi.Controls.Add(aiState); setAi.Controls.Add(aiDetail);
        aiOn = Main_("Instalar la IA", 0xE99A, () => Learn(true)); aiOn.Margin = Pad(8, 0, 0, 0); aiOff = Button_("Desinstalar la IA", 0xE738, () => { if (Ask("Desinstalar la IA", "Borro el modelo y todo lo que aprendió. Las sugerencias vuelven a ordenarse solo con reglas y la limpieza automática pasa a ser una vez por semana.", "Desinstalar", "Cancelar", null, 468)) Learn(false); }, 8); SetFlow(setAi, 147, aiOn, aiOff);

        setUpdate = SetCard("Actualizaciones", "Tenés la versión " + version + ". Las versiones nuevas se publican en GitHub.", 250); SetCheck(setUpdate, "ActualizarSolo", 80, on => Put("ActualizarSolo", on));
        setUpdate.Controls.Add(SetText("Me fijo al abrirme y cada 5 minutos. Espero a quedar libre y la instalo sola. Si lo apagás, te aviso igual y la instalás vos.", "Small", "muted", 42, 106));
        var link = new LinkLabel { Text = Preferences.Site.Substring(8), AutoSize = true, Font = Font_("Body"), UseMnemonic = false, LinkBehavior = LinkBehavior.HoverUnderline, Margin = Pad(14, 9, 0, 0) }; link.LinkClicked += delegate { Launch(Preferences.Site); };
        SetFlow(setUpdate, 152, Button_("Buscar ahora", 0xE72C, () => { if (Launcher.Length == 0) statusText.Text = "Las actualizaciones funcionan solo desde el programa compilado."; else LookForUpdate(true, false, false); }, 8), Button_("Novedades", 0xE946, () => ShowNews(""), 8), link);
        FlowLayoutPanel move = SetFlow(setUpdate, 196, Button_("Volver a la anterior", 0xE7A7, GoBack, 8)); if (ForAll()) move.Controls.Add(Button_("Actualizarme sin pedir permiso", 0xE945, MoveInstall, 8));

        Maker.Stack(setScroll, new Control[] { setAuto, Maker.Box(DockStyle.Top, 14, ""), setAi, Maker.Box(DockStyle.Top, 14, ""), setLevels, Maker.Box(DockStyle.Top, 14, ""), setFolders, Maker.Box(DockStyle.Top, 14, ""), setUpdate, Maker.Box(DockStyle.Top, 14, ""), setData }); Maker.Stack(info.Body, new Control[] { top.Panel, setScroll }); setAuto.SizeChanged += delegate { if (!setFlowing) { setFlowing = true; try { SetRoom(false); } finally { setFlowing = false; } } };
    }
    private static readonly string[] languages = { "auto", "es", "en" }, letters = { "Pequena", "Mediana", "Grande" };
    private void Launch2(string what, string with) { try { using (System.Diagnostics.Process.Start(what, with)) { } } catch (Exception) { statusText.Text = "No pude abrirlo."; } }

    // ---- Carpetas: una lista al lado de la otra o, si la tarjeta es angosta, una debajo de la otra.

    private void SetBox(string title, string note, string name)
    {
        Panel half = Maker.Box(DockStyle.None, 0, ""); half.Location = new Point(S(22), S(50)); half.Height = S(212); TextLabel heading = Maker.Label(title, Font_("Strong"), "", false), sub = Maker.Label(note, Font_("Small"), "muted", false); heading.Dock = sub.Dock = DockStyle.Top; heading.Height = S(22); sub.Height = S(38); sub.AutoEllipsis = true;
        var box = new ListBox { Font = Font_("Body"), IntegralHeight = false, BorderStyle = BorderStyle.None, Dock = DockStyle.Fill, Name = name, AccessibleName = Idioma.T(title) }; var field = new CardPanel { Radius = S(6), Tag = "field", Padding = Pad(8, 8, 8, 8), Dock = DockStyle.Fill }; field.Controls.Add(box); FlowLayoutPanel flow = Maker.Flow(DockStyle.Bottom); flow.Padding = Pad(0, 8, 0, 0);
        flow.Controls.Add(Button_("Agregar", 0xE710, () => { using (var pick = new FolderBrowserDialog { Description = Idioma.T("Elegí una carpeta") }) if (pick.ShowDialog(this) == DialogResult.OK) ChangeFolder(name, pick.SelectedPath, true); }, 0));
        flow.Controls.Add(Button_("Quitar", 0xE738, () => { if (box.SelectedIndex >= 0) ChangeFolder(name, (string)box.SelectedItem, false); }, 8)); Maker.Stack(half, new Control[] { heading, sub, flow, field }); setFolders.Controls.Add(half); setHalves.Add(half); setBoxes[name] = box;
    }
    private void ChangeFolder(string name, string path, bool add) { try { Preferences.Folder(folder, name, path, add); } catch (Exception fault) { Tell("No salió", fault.Message); return; } SyncSettings(); cleaner = new Cleaner(folder); }
    private void SetHalves()
    {
        if (setFolders == null || setHalves.Count < 2 || setFolders.Width < 100) return; bool stacked = setFolders.Height > S(400);
        int wide = stacked ? setFolders.Width - S(44) : (setFolders.Width - S(68)) / 2; for (int i = 0; i < 2; i++) { setHalves[i].Width = wide; setHalves[i].Location = i == 0 ? new Point(S(22), S(50)) : stacked ? new Point(S(22), S(276)) : new Point(S(46) + wide, S(50)); }
    }

    // ---- Mostrar lo guardado

    private void SyncSettings()
    {
        if (setScroll == null) return; Fresh(); setFilling = true;
        try
        {
            foreach (var one in setChecks) one.Value.Checked = one.Key == "Explorador" ? Preferences.InMenu() : one.Key == "GeminiAyuda" ? On("GeminiAyuda") && Data.Long(settings["AsistentePermiso"]) >= 3 : On(one.Key);
            int at = Array.IndexOf(letters, settings["Letra"] as string); setLetter.SelectedIndex = at < 0 ? 1 : at; setLanguage.SelectedIndex = Math.Max(0, Array.IndexOf(languages, settings["Idioma"] as string)); ModelState model = Preferences.Model(folder); aiOn.Visible = !model.Installed; aiOff.Visible = model.Installed;
            aiState.Text = !model.Installed ? "No está instalada." : model.Active ? "Activa: aprendió de " + model.Examples + " decisiones tuyas." : "Instalada, aprendiendo: le faltan " + model.Missing + " decisiones tuyas para empezar a opinar.";
            aiDetail.Text = !model.Installed ? "Pesa menos de 50 KB y no corre en segundo plano: solo hace cuentas cuando hay sugerencias para ordenar." : model.Active ? "Ordena las sugerencias, se adelanta si el disco se va a llenar y limpia cuando no usás la compu. Ocupa " + Data.Size(model.Bytes) + "." : "Mientras tanto ya elige el mejor momento para la limpieza automática.";
            foreach (var one in setNumbers) one.Value.Value = Math.Max(one.Value.Minimum, Math.Min(one.Value.Maximum, (decimal)Data.Long(settings[one.Key])));
            foreach (var one in setLevelOf) one.Value.SelectedIndex = Math.Max(0, Array.IndexOf(Preferences.Levels, Preferences.Level(settings, one.Key)) - (Preferences.OnlyAsk(one.Key) ? 1 : 0));
            foreach (var one in setBoxes) { one.Value.Items.Clear(); foreach (string path in Preferences.Folders(folder, settings, one.Key)) one.Value.Items.Add(path); }
        }
        finally { setFilling = false; }
        SetRoom(true);
    }
    // Un control de Ajustes, a la vista y con el foco: lo usa el buscador.
    private void OpenSetting(string name)
    {
        Open("Ajustes"); ModernCheck check; if (page == null || page.Name != "Ajustes" || !setChecks.TryGetValue(name, out check)) return; int top = setScroll.PointToClient(check.PointToScreen(Point.Empty)).Y; setScroll.AutoScrollPosition = new Point(0, Math.Max(0, top - setScroll.AutoScrollPosition.Y - S(80))); check.Focus();
    }
    private void LevelsChanged() { Fresh(); cleaner = new Cleaner(folder); if (found != null && caches != null) FillClean(); }

    // ---- Lo que cambia algo más que un ajuste

    private void SetAutonomy(bool on) { Put("Bandeja", on); Preferences.WithWindows(on, Launcher); statusText.Text = on ? "Piloto automático activado. Me vas a encontrar en la bandeja, junto al reloj." : "Piloto automático apagado."; Autonomy(on); auto.Text = PilotText(); GuardSign(); SyncSettings(); }
    private void SetAdmin(bool on)
    {
        if (on && !Preferences.CanElevate()) { SyncSettings(); Tell("No salió", "Tu cuenta de Windows no es de administrador. Con la clave de otra cuenta miraría los archivos de esa cuenta, no los tuyos."); return; }
        Put("Administrador", on); if (!on) { statusText.Text = "Listo: la próxima vez me abro sin permisos de administrador."; return; } if (Elevated() || Launcher.Length == 0) { statusText.Text = "Listo: me voy a abrir como administrador."; return; } if (working) { statusText.Text = "Listo: la próxima vez me abro como administrador."; return; }
        if (!Ask("Reabrirme como administrador", "Me cierro y vuelvo a abrirme. Windows te va a pedir permiso.", "Reabrir ahora", "Más tarde", null, 468)) return; try { using (System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(Launcher, "--administrador") { Verb = "runas", UseShellExecute = true })) { } } catch (Exception) { statusText.Text = "No diste permiso: sigo abierta como estaba."; return; } Close();
    }
    private static bool Elevated() { using (var me = System.Security.Principal.WindowsIdentity.GetCurrent()) return new System.Security.Principal.WindowsPrincipal(me).IsInRole(System.Security.Principal.WindowsBuiltInRole.Administrator); }
    private void SetExplorer(bool on)
    {
        if (Launcher.Length == 0) { statusText.Text = "Esto funciona solo desde el programa compilado."; return; }
        try { Preferences.Menu(on, Launcher); statusText.Text = on ? "Listo: hacé clic derecho en una carpeta y elegí «Analizar con NitroSweep». En Windows 11 está en «Mostrar más opciones»." : "Listo: lo quité del clic derecho."; } catch (Exception fault) { Tell("No salió", fault.Message); }
    }
    private void Learn(bool on) { try { if (on) Preferences.Install(folder); else Preferences.Uninstall(folder); } catch (Exception fault) { Tell("No salió", fault.Message); return; } SyncSettings(); statusText.Text = on ? "IA local instalada. Aprende de cada sugerencia que aceptes o descartes." : "Listo, desinstalé la IA local."; }
    private void ForgetLearned()
    {
        if (!Ask("Olvidar lo aprendido", "Vuelvo a sugerirte lo que descartaste y olvido qué categorías aceptás siempre. Tus ajustes no cambian.", "Olvidar", "Cancelar", null, 468)) return; try { Preferences.Forget(folder); } catch (Exception fault) { Tell("No salió", fault.Message); return; } SyncSettings(); statusText.Text = "Listo. Empiezo a aprender de cero.";
    }
    private void ExportSettings()
    {
        string path; using (var pick = new SaveFileDialog { Filter = Idioma.T("Ajustes de NitroSweep (*.json)|*.json"), FileName = Idioma.T("NitroSweep - ajustes.json") }) { if (pick.ShowDialog(this) != DialogResult.OK) return; path = pick.FileName; } try { Preferences.Export(folder, path); statusText.Text = "Guardé tus ajustes y lo aprendido."; } catch (Exception fault) { Tell("No salió", fault.Message); }
    }
    private void ImportSettings()
    {
        string path; using (var pick = new OpenFileDialog { Filter = Idioma.T("Ajustes de NitroSweep (*.json)|*.json") }) { if (pick.ShowDialog(this) != DialogResult.OK) return; path = pick.FileName; }
        if (Ask("Importar ajustes", "Reemplazo tus ajustes y lo aprendido por los del archivo. Las rutas que no existan en esta computadora se ignoran.", "Importar", "Cancelar", null, 468)) ImportFrom(path);
    }
    private void ImportFrom(string path)
    {
        try { Preferences.Import(folder, path); } catch (Exception fault) { Tell("No salió", fault.Message); return; } SyncSettings(); LevelsChanged(); SetAutonomy(On("Bandeja")); HotKey_(On("AtajoGlobal")); Motion.Off = !On("Animaciones"); zoomTimer.Stop(); zoomTimer.Start(); statusText.Text = "Listo, importé los ajustes.";
        Do("Mirando los ajustes de Optimizar del archivo…", () => Preferences.Brought(folder, path), some =>
        {
            if (some.Count == 0) { statusText.Text = "Listo, importé los ajustes."; return; } ModernList list = List_(new[] { "Ajuste", "Qué se pierde" }, new[] { 260, 530 }, -1, 0, Math.Min(8, some.Count) + 3, 820); list.DetailColumn = 1; list.SmallImageList.ImageSize = new Size(1, S(42));
            foreach (TweakState one in some) { var row = new ListViewItem(one.Name) { ToolTipText = Idioma.T(one.Cost) }; row.SubItems.Add(one.Cost); list.Items.Add(row); }
            if (!Ask("Ajustes de Optimizar de la otra PC", "El archivo trae estos ajustes de Windows, que acá todavía no están. Los podés deshacer después desde Optimizar.", "Aplicarlos", "Ahora no", list, 870)) { statusText.Text = "Listo, importé los ajustes. Los de Optimizar quedaron como estaban."; return; }
            List<string> ids = some.ConvertAll(one => one.Id); Do("Cambiando los ajustes…", () => { var by = new Tweaker(folder); List<TweakResult> done = by.Apply(ids, Say); return new object[] { done, by.States() }; }, made => TweaksDone((List<TweakResult>)made[0], (List<TweakState>)made[1], "apliqué", "apliqué"));
        });
    }

    // ---- Novedades

    private void ShowNews(string since)
    {
        List<ReleaseNote> notes = Preferences.Notes(News, version, since); if (notes.Count == 0) { if (since.Length == 0) statusText.Text = "Esta versión no tiene novedades anotadas."; return; }
        Ask("Novedades de la versión " + version, string.Join("\n\n", notes.Take(3).Select(one => (notes.Count > 1 ? Idioma.T("Versión " + one.Version) + "\n" : "") + string.Join("\n", one.Changes.Select(x => "•  " + Idioma.T(x)).ToArray())).ToArray()), "Entendido", "", null, 620);
    }

    // ---- Provisorio hasta pasar la bandeja, las actualizaciones y el Asistente

    private void HotKey_(bool on) { }
    private void Autonomy(bool on) { }
    private void ShowTerms() { statusText.Text = "El Asistente todavía está en la versión completa."; }
    private bool ForAll() { return false; }
    private void LookForUpdate(bool asked, bool move, bool back) { statusText.Text = "Las actualizaciones funcionan solo desde el programa compilado."; }
    private void GoBack() { statusText.Text = "Volver a otra versión funciona solo desde el programa compilado."; }
    private void MoveInstall() { }
}
