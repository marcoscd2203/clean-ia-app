using System;
using System.Collections;
using System.Collections.Generic;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Windows.Forms;

// Las páginas Aplicaciones y Arranque de la ventana en C#: mismos botones, columnas, grupos y textos que la versión completa.
public sealed partial class MainWindow
{
    private List<AppInfo> apps; private DateTime? appsSince; private List<StartupEntry> starts; private string startsSeen = "", appSection = "Programa", appOrder = "Uso", afterScan;
    private AppList appList, startList; private readonly Dictionary<string, ModernButton> appSections = new Dictionary<string, ModernButton>(), appViews = new Dictionary<string, ModernButton>(); private TextBox appSearch; private ModernCombo appSort;
    private ModernButton appAgain, appIgnore, appRemove, appForce, appUpgrade, startAgain, startSwitch, startSpare; private ToolStripItem appMenuIgnore, startMenuSwitch;
    private static readonly string[] orders = { "Uso", "Nombre", "Tamaño", "Último uso", "Instalada" };

    // Un trabajo en otro hilo, con la ventana avisando y sin trabarse. Falso: ya hay uno.
    private bool Do<T>(string text, Func<T> work, Action<T> done)
    {
        if (working) { statusText.Text = "Esperá a que termine lo que estoy haciendo."; return false; } Busy(true); statusText.Text = text;
        System.Threading.Tasks.Task.Factory.StartNew(() => { T made = default(T); string failed = null; try { made = work(); } catch (Exception fault) { failed = fault.Message; Fault("aplicaciones", fault); } Back(() => { Busy(false); statusText.Text = ""; if (failed != null) { Ask("No salió", failed, "Entendido", "", null, 468); return; } done(made); }); }); return true;
    }
    private AppList Rows(string[] names, int[] wide, int[] right, int[] spare)
    {
        var list = new AppList { Font = Font_("Body"), SmallFont = Font_("Small"), StrongFont = Font_("Strong"), GlyphFont = Font_("IconBig"), Zoom = (float)scale, ShowItemToolTips = true, Dock = DockStyle.Fill, MultiSelect = false, Spare = spare, FillColumn = 0, EmptyText = "Analizando…" };
        for (int i = 0; i < names.Length; i++) { ColumnHeader column = list.Columns.Add(Idioma.T(names[i]), S(wide[i])); if (Array.IndexOf(right, i) >= 0) column.TextAlign = HorizontalAlignment.Right; } list.SmallImageList = new ImageList { ImageSize = new Size(1, S(52)) }; return list;
    }
    private ModernButton Main_(string text, int glyph, Action click) { ModernButton one = Maker.Button(text, ((char)glyph).ToString(), true, Font_("Strong"), Font_("Icon")); one.Margin = Pad(8, 0, 0, 0); one.Click += delegate { click(); }; return one; }
    private static void Resize_(ModernButton one, string text) { one.Text = text; one.Size = one.GetPreferredSize(Size.Empty); }
    private ListViewItem.ListViewSubItem Cell(ListViewItem item, string text, object order, string color) { ListViewItem.ListViewSubItem made = item.SubItems.Add(text); made.Tag = order; if (color != null) made.ForeColor = (Color)colors[color]; return made; }
    private ContextMenuStrip Menu_(Control on) { var made = new ContextMenuStrip { Font = Font_("Body") }; on.ContextMenuStrip = made; made.Opening += delegate { Painter.Paint(made, colors, dark, null, ""); }; return made; }
    private static ToolStripItem Item(ContextMenuStrip menu, string text, Action click) { ToolStripItem made = menu.Items.Add(Idioma.T(text)); made.Click += delegate { click(); }; return made; }
    // Abre la carpeta que lo contiene, con eso elegido. Si ya no está, la de arriba.
    private void OpenPlace(string path) { if (string.IsNullOrEmpty(path)) return; bool here = AppRules.There(path); string up = Path.GetDirectoryName(path); if (!here && !Directory.Exists(up)) { statusText.Text = "Ya no está ahí."; return; } using (System.Diagnostics.Process.Start("explorer.exe", here ? "/select,\"" + path + "\"" : "\"" + up + "\"")) { } }

    // ---- Aplicaciones

    private void BuildApps()
    {
        PageInfo info = Array.Find(all, p => p.Name == "Aplicaciones"); PageHeader top = Header_(info); object sort = settings["OrdenAplicaciones"]; if (Array.IndexOf(orders, sort as string) >= 0) appOrder = (string)sort;
        appUpgrade = Button_("Actualizar", 0xE896, FindUpgrades, 0); tips.SetToolTip(appUpgrade, "Busca versiones nuevas de tus aplicaciones con winget y las instala"); appUpgrade.AccessibleName = Idioma.T("Actualizar aplicaciones con winget"); appAgain = Button_("Analizar", 0xE72C, ScanApps, 8); appIgnore = Button_("Ignorar sugerencia", 0xE711, IgnoreApp, 8);
        appForce = Button_("Forzar", 0xE945, ForceApp, 8); tips.SetToolTip(appForce, "Para los programas que no se dejan desinstalar"); appRemove = Main_("Desinstalar", 0xE738, RemoveApps); top.Actions.Controls.AddRange(new Control[] { appUpgrade, appAgain, appIgnore, appForce, appRemove });
        CardPanel card = Maker.Card(6, ""); card.Dock = DockStyle.Fill; Panel bar = Maker.Box(DockStyle.Top, 46, ""), tools = Maker.Box(DockStyle.Top, 46, ""), search = Maker.Box(DockStyle.Fill, 0, ""); FlowLayoutPanel kinds = Maker.Flow(DockStyle.Left), views = Maker.Flow(DockStyle.Right), side = Maker.Flow(DockStyle.Right); kinds.Padding = views.Padding = side.Padding = Pad(0, 2, 0, 0);
        foreach (object[] one in new[] { new object[] { "Programa", "Programas", 0xE71D }, new object[] { "Store", "Microsoft Store", 0xE719 } }) { string kind = (string)one[0]; ModernButton made = Button_((string)one[1], (int)one[2], () => { appSection = kind; FillApps(); }, 4); made.Margin = Pad(4, 0, 4, 0); appSections[kind] = made; kinds.Controls.Add(made); }
        foreach (object[] one in new[] { new object[] { "Lista", "Lista", 0xE8FD }, new object[] { "Cuadricula", "Cuadrícula", 0xE80A }, new object[] { "Iconos", "Íconos grandes", 0xF0E2 } }) { string view = (string)one[0]; ModernButton made = Button_((string)one[1], (int)one[2], () => { AppView(view); Data.Change(Path.Combine(folder, "ajustes.json"), "VistaAplicaciones", view); }, 4); made.Margin = Pad(4, 0, 4, 0); appViews[view] = made; views.Controls.Add(made); }
        bar.Controls.AddRange(new Control[] { kinds, views }); EventHandler fit = delegate { Maker.Compact(views, bar.Width - kinds.Width - S(8), false); }; bar.Resize += fit; kinds.SizeChanged += fit;
        appSearch = new TextBox { Font = Font_("Body"), BorderStyle = BorderStyle.None, Dock = DockStyle.Fill }; appSearch.HandleCreated += delegate { WindowAppearance.SetCue(appSearch.Handle, Idioma.T("Buscar por nombre o empresa")); }; appSearch.TextChanged += delegate { FillApps(); }; appSearch.KeyDown += delegate(object sender, KeyEventArgs e) { if (e.KeyCode == Keys.Escape) { appSearch.Text = ""; e.SuppressKeyPress = true; } };
        var field = new CardPanel { Radius = S(6), Tag = "field", Padding = Pad(10, 6, 10, 6), Location = new Point(S(4), S(3)), Height = S(31) }; field.Controls.Add(appSearch); search.Controls.Add(field); search.Resize += delegate { field.Width = Math.Max(S(120), Math.Min(S(320), search.Width - S(16))); };
        TextLabel by = Maker.Label("Ordenar por", Font_("Small"), "muted", true); by.Margin = Pad(0, 8, 6, 0); appSort = Maker.Combo(130, Font_("Body")); appSort.Margin = Pad(0, 1, 10, 0); foreach (string one in orders) appSort.Items.Add(Idioma.T(one)); appSort.SelectedIndex = Array.IndexOf(orders, appOrder);
        appSort.SelectedIndexChanged += delegate { if (filling_) return; appOrder = orders[appSort.SelectedIndex]; Data.Change(Path.Combine(folder, "ajustes.json"), "OrdenAplicaciones", appOrder); SortApps(); }; ModernButton other = Button_("¿No está en la lista?", 0xE8B7, RemoveManual, 4); other.Margin = Pad(4, 0, 4, 0); side.Controls.AddRange(new Control[] { by, appSort, other });
        tools.Controls.AddRange(new Control[] { search, side }); search.BringToFront(); appList = Rows(new[] { "Aplicación", "Uso", "Último uso", "Tamaño", "Qué pienso" }, new[] { 300, 100, 120, 100, 320 }, new[] { 2, 3 }, new[] { 2, 1 }); appList.AllowMarks = true; appList.SubtitleColumn = 5; appList.EmptyGlyph = info.Nav.Glyph;
        appList.SelectedIndexChanged += delegate { AppButtons(); }; appList.MarkedChanged += delegate { AppButtons(); };
        // Tocar un encabezado también cambia el orden elegido.
        appList.ColumnClick += delegate(object sender, ColumnClickEventArgs e) { if (e.Column > 3) return; appOrder = new[] { "Nombre", "Uso", "Último uso", "Tamaño" }[e.Column]; filling_ = true; appSort.SelectedIndex = Array.IndexOf(orders, appOrder); filling_ = false; Data.Change(Path.Combine(folder, "ajustes.json"), "OrdenAplicaciones", appOrder); };
        ContextMenuStrip menu = Menu_(appList); Item(menu, "Abrir su carpeta", () => { AppInfo one = AppPicked(); if (one != null && one.Folder != null) OpenPlace(one.Folder); else statusText.Text = "No sé en qué carpeta está."; }); appMenuIgnore = Item(menu, "Ignorar sugerencia", IgnoreApp); Item(menu, "Desinstalar", RemoveApps); Item(menu, "Forzar desinstalación…", ForceApp); menu.Items.Add("-");
        Item(menu, "Marcar o desmarcar", () => { AppInfo one = AppPicked(); if (one != null) appList.SetMarked(one.Id, Array.IndexOf(appList.Marked, one.Id) < 0); }); Item(menu, "Desmarcar todas", () => { foreach (string id in appList.Marked) appList.SetMarked(id, false); });
        Maker.Stack(card, new Control[] { bar, tools, appList }); Maker.Stack(info.Body, new Control[] { top.Panel, Maker.Box(DockStyle.Bottom, 12, ""), card }); AppView(settings["VistaAplicaciones"] as string ?? "Lista"); foreach (ModernButton one in new[] { appUpgrade, appAgain, appForce, appRemove }) one.Enabled = !working;
    }
    private void AppView(string view) { if (!appViews.ContainsKey(view)) view = "Lista"; appList.LayoutName = view; foreach (var one in appViews) one.Value.Selected = one.Key == view; }

    private void ScanApps()
    {
        var shelf = new AppShelf(folder); Do("Mirando tus aplicaciones…", () => { List<AppInfo> found = shelf.Find(Say); string now = StartupState.Read(); List<StartupEntry> begin = Startup.Find(folder, found); Startup.Sync(folder, begin); return new object[] { found, begin, now }; }, made =>
        {
            apps = (List<AppInfo>)made[0]; appsSince = shelf.Since; starts = (List<StartupEntry>)made[1]; startsSeen = (string)made[2]; if (appList != null) { foreach (string id in appList.Marked) if (!apps.Exists(one => one.Id == id)) appList.SetMarked(id, false); FillApps(); } if (startList != null) FillStarts(); Badges(); if (afterScan != null) { statusText.Text = afterScan; afterScan = null; } FirstLook(); if (Loaded && !working) Scanned();
        });
    }

    private AppInfo AppPicked() { return appList.SelectedItems.Count == 0 ? null : (AppInfo)appList.SelectedItems[0].Tag; }
    private List<AppInfo> AppChosen() { var ids = new List<string>(appList.Marked); List<AppInfo> some = apps == null ? new List<AppInfo>() : apps.FindAll(one => ids.Contains(one.Id)); AppInfo picked = AppPicked(); if (some.Count == 0 && picked != null) some.Add(picked); return some; }

    private void FillApps()
    {
        if (appList == null) return; TextLabel says = Array.Find(all, p => p.Name == "Aplicaciones").Header.Subtitle; if (apps == null) { says.Text = "Analizando…"; AppButtons(); return; }
        appList.BeginUpdate(); appList.Items.Clear(); appList.Groups.Clear(); var groups = new Dictionary<string, ListViewGroup>();
        foreach (string[] one in new[] { new[] { "Rec", "Te recomiendo desinstalarlas" }, new[] { "Mucho", "Las que más usás" }, new[] { "Normal", "Las que usás seguido" }, new[] { "Poco", "Las que menos usás" }, new[] { "SinDatos", "Sin datos de uso" }, new[] { "Componente", "Componentes y herramientas: otras cosas los necesitan" } }) { groups[one[0]] = new ListViewGroup(one[0], Idioma.T(one[1])); appList.Groups.Add(groups[one[0]]); }
        string wanted = appSearch.Text.Trim(); CompareInfo compare = CultureInfo.CurrentCulture.CompareInfo; int bad = 0; long sum = 0; var levels = new List<string> { "Componente", "SinDatos", "Poco", "Normal", "Mucho" }; string[] shown = { "—", "Sin datos", "Poco", "Seguido", "Mucho" }, tones = { "Muted", "Muted", "Warn", "Ink", "Accent" };
        foreach (AppInfo app in apps)
        {
            bool advise = app.Advised && !app.Ignored; if (advise) { bad++; sum += app.Bytes; } if (app.Kind != appSection) continue;
            // Sin distinguir mayúsculas ni acentos.
            if (wanted.Length > 0 && compare.IndexOf(app.Name + " " + app.Publisher + " " + app.Company, wanted, CompareOptions.IgnoreCase | CompareOptions.IgnoreNonSpace) < 0) continue; int level = levels.IndexOf(app.Level);
            var item = new ListViewItem(app.Name) { UseItemStyleForSubItems = false, ForeColor = (Color)colors["Ink"], Tag = app, Name = app.Id, Group = groups[advise ? "Rec" : app.Level] }; var tip = new List<string> { app.Name }; if (app.Publisher.Length > 0) tip.Add(app.Publisher); if (app.Version.Length > 0) tip.Add("Versión " + app.Version); if (app.Installed != null) tip.Add("Instalada el " + app.Installed.Value.ToString(Idioma.T("d/M/yyyy")));
            if (app.Uses > 0) tip.Add(app.Uses == 1 ? "La trajiste al frente una vez" : "La trajiste al frente " + app.Uses + " veces"); if (app.Folder != null) tip.Add(app.Folder); item.ToolTipText = string.Join("\n", tip.ToArray());
            Cell(item, Idioma.T(shown[level]), (long)(100000 * level + Math.Min(99999, app.Uses)), tones[level]); Cell(item, app.Open ? Idioma.T("ahora") : app.LastUse == null ? "—" : Data.Age(app.LastUse.Value.ToString("o")), app.Open ? DateTime.Now : app.LastUse ?? DateTime.MinValue, null); Cell(item, app.Bytes > 0 ? Data.Size(app.Bytes) : "—", app.Bytes, null);
            Cell(item, app.Advised && app.Ignored ? "Ignorás la sugerencia. " + app.Reason : app.Reason, null, advise ? "Ink" : "Muted");
            // Sin columna propia: la empresa va debajo del nombre, y el valor sirve para ordenar por fecha de instalación.
            Cell(item, app.Company.Length > 0 ? app.Company : AppShelf.Like(app.Publisher, "^[0-9A-F]{8}-") ? "" : app.Publisher, app.Installed ?? DateTime.MinValue, null); appList.Items.Add(item);
        }
        appList.EmptyText = wanted.Length > 0 ? "No encontré ninguna con ese nombre en esta sección." : apps.Count > 0 ? "No encontré aplicaciones de este tipo." : "No pude leer tus aplicaciones. Tocá «Analizar» para probar de nuevo."; SortApps(); appList.EndUpdate(); if (appList.LayoutName == "Lista") appList.FitColumns();
        foreach (var one in appSections) { List<AppInfo> mine = apps.FindAll(app => app.Kind == one.Key); int review = mine.FindAll(app => app.Advised && !app.Ignored).Count; one.Value.Selected = one.Key == appSection; Resize_(one.Value, Idioma.T(one.Key == "Store" ? "Microsoft Store" : "Programas") + (mine.Count > 0 ? " (" + mine.Count + ")" : "") + (review > 0 && ClientSize.Width >= S(1000) ? " · " + review + " para revisar" : "")); }
        Icons(appList, item => ((AppInfo)item.Tag).Icon); says.Text = bad > 0 ? "Te recomiendo desinstalar " + bad + (sum > 0 ? " (" + Data.Size(sum) + ")" : "") + ". Si no querés, ignorá la sugerencia." : "No hay nada para recomendarte."; if (appsSince != null) tips.SetToolTip(says, says.Text + " Windows anota el uso desde el " + appsSince.Value.ToString(Idioma.T("d/M/yyyy")) + "."); AppButtons();
    }
    private void Icons(AppList list, Func<ListViewItem, string> source) { if (page == null || !page.Body.Contains(list) || list.Items.Count == 0) return; string[] keys = new string[list.Items.Count], from = new string[keys.Length]; for (int i = 0; i < keys.Length; i++) { keys[i] = list.Items[i].Name; from[i] = source(list.Items[i]); } list.LoadIcons(keys, from, false); }
    // Por uso se ven los grupos; con cualquier otro orden, una sola lista.
    private void SortApps() { int at = Array.IndexOf(orders, appOrder); appList.ShowGroups = at == 0; appList.SortBy(new[] { 1, 0, 3, 2, 5 }[at], at != 1); }
    private void AppButtons()
    {
        AppInfo one = AppPicked(); string text = one != null && one.Ignored ? "Volver a sugerir" : "Ignorar sugerencia"; Resize_(appIgnore, text); appMenuIgnore.Text = Idioma.T(text); bool can = one != null && (one.Advised || one.Ignored); appMenuIgnore.Enabled = can; appIgnore.Enabled = can && !working; int count = appList.Marked.Length; Resize_(appRemove, count > 0 ? "Desinstalar (" + count + ")" : "Desinstalar"); PageInfo info = Array.Find(all, p => p.Name == "Aplicaciones"); if (info.Header != null) RoomForActions(info.Header);
    }
    private void IgnoreApp()
    {
        AppInfo one = AppPicked(); if (one == null || !(one.Advised || one.Ignored)) { statusText.Text = "Elegí una de las aplicaciones que te recomiendo desinstalar."; return; } bool ignored = !one.Ignored; try { AppShelf.Ignore(folder, one.Id, ignored); } catch (Exception fault) { statusText.Text = "No pude guardarlo: " + fault.Message; return; }
        one.Ignored = ignored; FillApps(); Badges(); statusText.Text = ignored ? "Listo: no te sugiero más desinstalar " + one.Short + "." : "Listo: vuelvo a opinar sobre " + one.Short + ".";
    }

    // ---- Desinstalar. Las marcadas o, si no hay ninguna, la elegida. Con varias, van una atrás de otra.

    private Queue<AppInfo> queue = new Queue<AppInfo>(); private readonly List<string> removed = new List<string>(); private bool keepStore;
    private static string Joined(List<AppInfo> some) { return string.Join(", ", some.ConvertAll(one => one.Short).ToArray()); }

    private void RemoveApps()
    {
        List<AppInfo> some = AppChosen(); if (some.Count == 0) { statusText.Text = "Elegí una aplicación de la lista o marcá varias."; return; } if (working) { statusText.Text = "Esperá a que termine lo que estoy haciendo."; return; }
        List<AppInfo> store = some.FindAll(one => one.Kind == "Store"), classic = some.FindAll(one => one.Kind != "Store"), risky = some.FindAll(one => one.Component), open = some.FindAll(one => one.Open && !one.Component); var parts = new List<string>(); bool many = some.Count > 1;
        if (many) parts.Add(string.Join("\n", some.GetRange(0, Math.Min(10, some.Count)).ConvertAll(one => "•  " + one.Short).ToArray()) + (some.Count > 10 ? "\n…y " + (some.Count - 10) + " más" : ""));
        if (risky.Count > 0) parts.Add("Ojo: " + Joined(risky) + (risky.Count == 1 ? " es un componente o una herramienta" : " son componentes o herramientas") + ", y otras aplicaciones pueden dejar de andar."); if (open.Count > 0) parts.Add((open.Count == 1 ? "Está abierta" : "Están abiertas") + ": " + Joined(open) + ". Guardá lo que estés haciendo y cerrá antes de seguir.");
        if (classic.Count > 0) parts.Add("Abro " + (many ? "el desinstalador de cada una, de a una por vez" : "su propio desinstalador") + ": seguí los pasos en su ventana. Cuando termine, busco lo que haya dejado y te lo muestro antes de quitarlo."); if (store.Count > 0) parts.Add((classic.Count > 0 ? "Las de la Store las quita Windows" : "Windows la quita") + " junto con sus datos. " + (store.Count == 1 ? "La podés" : "Las podés") + " volver a instalar desde la Store.");
        ModernCheck keep = null; if (store.Count > 0) { keep = new ModernCheck { UseMnemonic = false, Font = Font_("Body"), Text = "Guardar una copia de sus datos en la cuarentena (" + KeepDays() + " días)", AutoSize = true, Checked = true }; keepStore = true; keep.CheckedChanged += delegate { keepStore = keep.Checked; }; }
        if (!Ask(many ? "Desinstalar " + some.Count + " aplicaciones" : "Desinstalar " + some[0].Short, string.Join("\n\n", parts.ToArray()), "Desinstalar", "Cancelar", keep, many ? 540 : 500, true)) return; queue = new Queue<AppInfo>(some.GetRange(1, some.Count - 1)); removed.Clear(); Uninstall_(some[0], false, false);
    }
    // Un programa que Windows no tiene anotado: se elige su carpeta y busco todo lo suyo.
    private void RemoveManual()
    {
        if (apps == null || working) { statusText.Text = "Esperá a que termine de analizar."; return; } string place; using (var pick = new FolderBrowserDialog { Description = Idioma.T("Elegí la carpeta del programa que querés quitar"), ShowNewFolderButton = false }) { if (pick.ShowDialog(this) != DialogResult.OK) return; place = pick.SelectedPath; }
        AppInfo one; try { one = new Remover(folder, null).Manual(place, apps); } catch (Exception fault) { Ask("Esa carpeta no", fault.Message, "Entendido", "", null, 468); return; } queue.Clear(); removed.Clear(); Uninstall_(one, false, false);
    }
    // Para lo que no se deja desinstalar: sin su desinstalador, quito yo sus archivos y su registro. Va de a una.
    private void ForceApp()
    {
        List<AppInfo> some = AppChosen(); if (some.Count == 0) { statusText.Text = "Elegí una aplicación de la lista."; return; } if (some.Count > 1) { statusText.Text = "A la fuerza va de a una: dejá marcada una sola."; return; } if (working) { statusText.Text = "Esperá a que termine lo que estoy haciendo."; return; } keepStore = true; if (!SureToForce(some[0])) return; queue.Clear(); removed.Clear(); Uninstall_(some[0], false, true);
    }
    private bool SureToForce(AppInfo one)
    {
        string block = Remover.Block(one); if (block.Length > 0) { Ask("No conviene forzar " + one.Short, block, "Entendido", "", null, 468); return false; }
        string text = one.Kind == "Store" ? "La cierro y le pido a Windows que la quite. Guardo una copia de sus datos en la cuarentena." : "Usalo solo si no se deja desinstalar de la forma normal. No abro su desinstalador: la cierro, busco sus archivos, servicios y registro, y te los muestro antes de quitarlos.\n\nSi te arrepentís, Restaurar en Cuarentena la devuelve durante " + KeepDays() + " días.";
        return Ask("Forzar la desinstalación de " + one.Short, text + "\n\nGuardá lo que tengas abierto en ella: la voy a cerrar.", "Forzar", "Cancelar", null, 520, true);
    }
    private void Uninstall_(AppInfo one, bool check, bool force)
    {
        List<AppInfo> others = apps.FindAll(app => app.Id != one.Id); bool keep = keepStore; var by = new Remover(folder, Say); Do(one.Kind == "Manual" || force ? "Buscando lo que es de " + one.Short + "…" : "Desinstalando " + one.Short + "…", () => by.Run(one, others, check, force, keep), made => Finish(one, made, force));
    }
    // Botón que ofrece forzar adentro de otro aviso.
    private bool forceNow; private ModernButton Offer(AppInfo one, bool forcing) { forceNow = false; if (forcing || one.Component) return null; ModernButton made = Button_("Forzar desinstalación", 0xE945, delegate { }, 0); made.Click += delegate { forceNow = true; made.FindForm().DialogResult = DialogResult.Cancel; }; return made; }

    private void Finish(AppInfo one, Remover.Outcome made, bool forcing)
    {
        string state = made.State;
        if (state == "Error") { Ask("No pude desinstalar " + one.Short, made.Message, "Entendido", "", Offer(one, forcing), 468); if (forceNow && SureToForce(one)) Uninstall_(one, false, true); else Next(one, "No pude desinstalar " + one.Short + "."); return; }
        if (state == "Cancelada")
        {
            if (Ask("No se desinstaló", one.Short + " sigue en la lista de programas, así que no toqué nada. Si su desinstalador todavía está trabajando, esperá a que termine y tocá «Ya terminó».", "Ya terminó", queue.Count > 0 ? "Seguir con la próxima" : "Dejarla", Offer(one, forcing), 468)) Uninstall_(one, true, false);
            else if (forceNow && SureToForce(one)) Uninstall_(one, false, true); else Next(one, "No desinstalé " + one.Short + "."); return;
        }
        long skipped = made.Copy == null ? 0 : Data.Long(made.Copy["Saltados"]); string copy = made.Copy == null ? "" : " Guardé una copia de sus datos (" + Data.Size(Data.Long(made.Copy["Bytes"])) + ")" + (skipped > 0 ? ", menos " + skipped + " archivos que estaban en uso" : "") + ".";
        // Ya no está: lo que comparta su nombre no la protege más.
        if (state == "Desinstalada") { Records.Log(folder, "Desinstalada", one.Name, 0, one.Version); apps.RemoveAll(app => app.Id == one.Id); if (kept != null) ShowQuarantine(); }
        if (made.Left.Count == 0) { Next(one, state == "Rota" ? "El desinstalador de " + one.Short + " ya no existe y no encontré nada suyo." : state == "Forzada" || state == "Manual" ? "No encontré nada de " + one.Short + " que pueda quitar sin riesgo." : "Desinstalé " + one.Short + " y no encontré restos." + copy); return; }
        List<Leftover> chosen = ShowLeftovers(one, made.Left, state); if (chosen.Count == 0) { Next(one, state == "Desinstalada" ? "Desinstalé " + one.Short + " y dejé sus restos como estaban." : "No toqué nada de " + one.Short + "."); return; }
        var by = new Remover(folder, Say); Do("Quitando lo que dejó " + one.Short + "…", () => { try { return by.Clean(one, chosen, state == "Forzada"); } catch (Exception fault) { return new Remover.Removed { Count = -1, Errors = new List<string> { fault.Message } }; } }, done =>
        {
            if (done.Count < 0) { Ask("No salió", done.Errors[0], "Entendido", "", null, 468); Next(one, "No quité los restos de " + one.Short + "."); return; } if (kept != null) ShowQuarantine(); else Badges();
            if (done.Errors.Count > 0) Ask("No salió todo", "Quité " + done.Count + ", pero esto no pude:\n" + string.Join("\n", done.Errors.GetRange(0, Math.Min(6, done.Errors.Count)).ConvertAll(x => "• " + x).ToArray()) + (done.Errors.Count > 6 ? "\n…y " + (done.Errors.Count - 6) + " más" : "") + "\n\nSuele pasar cuando algo sigue en uso. " + (state == "Forzada" ? "Reiniciá la compu y volvé a forzarla antes de abrir nada." : "Reiniciá la compu y borralo desde Disco."), "Entendido", "", null, 560);
            Next(one, "Quité " + done.Count + (done.Count == 1 ? " resto" : " restos") + " de " + one.Short + (done.Bytes > 0 ? " (" + Data.Size(done.Bytes) + ")" : "") + ". Si te arrepentís, restauralos desde Cuarentena: tenés " + KeepDays() + " días.");
        });
    }
    // Cierra una desinstalación y sigue con la próxima de la cola.
    private void Next(AppInfo one, string text)
    {
        removed.Add(text); appList.SetMarked(one.Id, false); if (queue.Count > 0) { Uninstall_(queue.Dequeue(), false, false); return; }
        if (removed.Count > 1) { Ask("Terminé", string.Join("\n\n", removed.ConvertAll(x => "•  " + x).ToArray()), "Entendido", "", null, 560); afterScan = "Terminé con las " + removed.Count + " aplicaciones."; } else afterScan = text; removed.Clear(); ScanApps();
    }

    // Muestra los restos agrupados y devuelve los que quedaron marcados.
    private List<Leftover> ShowLeftovers(AppInfo one, List<Leftover> items, string state)
    {
        ModernList list = List_(new[] { "Qué", "Por qué creo que es suyo", "Tamaño" }, new[] { 380, 350, 90 }, 2, 0, 12, 852); list.CheckBoxes = true; ListViewGroup sure = new ListViewGroup("Seguro", Idioma.T("Son de esta aplicación")), maybe = new ListViewGroup("Probable", Idioma.T("Pueden ser suyos: fijate antes de marcarlos")); list.Groups.Add(sure); list.Groups.Add(maybe);
        // Cada carpeta va en su fila. Lo del registro se junta por motivo: VLC sola deja más de cien asociaciones.
        var rows = new List<List<Leftover>>(); var bundles = new Dictionary<string, List<Leftover>>(); foreach (Leftover item in items) if (Array.IndexOf(new[] { "Carpeta", "Archivo", "Tarea", "Servicio" }, item.Kind) >= 0) rows.Add(new List<Leftover> { item }); foreach (Leftover item in items) { if (Array.IndexOf(new[] { "Carpeta", "Archivo", "Tarea", "Servicio" }, item.Kind) >= 0) continue; List<Leftover> group; if (!bundles.TryGetValue(item.Why + "|" + item.Sure, out group)) { bundles[item.Why + "|" + item.Sure] = group = new List<Leftover>(); rows.Add(group); } group.Add(item); }
        foreach (List<Leftover> group in rows)
        {
            Leftover first = group[0]; string title = group.Count > 1 ? group.Count + " entradas del registro" : first.Kind == "Tarea" ? "Tarea programada: " + first.Path : first.Kind == "Servicio" ? "Servicio: " + first.Path : first.Kind == "Valor" ? "Registro: " + first.Value : first.Kind == "Path" ? "PATH: " + first.Value : first.Path; long bytes = 0; foreach (Leftover x in group) bytes += x.Bytes;
            var item = new ListViewItem(title) { Tag = group, Group = first.Sure ? sure : maybe, Checked = first.Sure, ToolTipText = string.Join("\n", group.GetRange(0, Math.Min(15, group.Count)).ConvertAll(x => x.Path + (x.Value.Length > 0 ? " → " + x.Value : "")).ToArray()) + (group.Count > 15 ? "\n…y " + (group.Count - 15) + " más" : "") }; item.SubItems.Add(first.Why); item.SubItems.Add(bytes > 0 ? Data.Size(bytes) : "").Tag = bytes; list.Items.Add(item);
        }
        bool broken = state != "Desinstalada"; string text = state == "Manual" ? "Esto es lo que encontré de " + one.Short + ". Fijate que no haya archivos tuyos antes de quitarlo." : state == "Forzada" ? "Esto es todo lo que encontré de " + one.Short + ". Lo que está sin marcar puede ser de otro programa: fijate antes." : broken ? "El desinstalador de " + one.Short + " ya no existe, pero la puedo quitar igual. Esto es todo lo suyo que encontré." : one.Short + " ya se desinstaló. Esto es lo que dejó" + (items.Exists(x => x.Kind == "Carpeta") ? ", incluidos sus datos y tu configuración" : "") + ".";
        text += " Los archivos van a la cuarentena y del registro guardo una copia, así que se puede volver atrás." + (items.Exists(x => x.Admin) ? " Windows te va a pedir permiso." : ""); var chosen = new List<Leftover>(); list.ItemChecked += delegate { chosen.Clear(); foreach (ListViewItem x in list.CheckedItems) chosen.AddRange((List<Leftover>)x.Tag); }; foreach (ListViewItem x in list.Items) if (x.Checked) chosen.AddRange((List<Leftover>)x.Tag);
        return Ask(broken ? "Quitar " + one.Short : "Lo que dejó " + one.Short, text, "Quitar lo marcado", "Dejar todo", list, 900) ? chosen : new List<Leftover>();
    }

    // ---- winget

    private List<WingetApp> Tick(string title, string text, string ok, List<WingetApp> some, bool update, Predicate<WingetApp> marked)
    {
        ModernList list = update ? List_(new[] { "Aplicación", "Tenés", "Nueva", "Id" }, new[] { 260, 130, 130, 240 }, -1, 0, some.Count, 820) : List_(new[] { "Programa", "Versión", "Id" }, new[] { 270, 130, 300 }, -1, 0, some.Count, 760); list.CheckBoxes = true; var chosen = new List<WingetApp>();
        foreach (WingetApp one in some) { var item = new ListViewItem(one.Name) { Tag = one, Checked = marked(one) }; item.SubItems.Add(update && AppShelf.Like(one.Version, "^(Unknown|Desconocid)") ? "no se sabe" : one.Version); if (update) item.SubItems.Add(one.New); item.SubItems.Add(one.Id); list.Items.Add(item); if (item.Checked) chosen.Add(one); }
        list.ItemChecked += delegate { chosen.Clear(); foreach (ListViewItem one in list.CheckedItems) chosen.Add((WingetApp)one.Tag); }; if (!Ask(title, text, ok, "Cancelar", list, update ? 870 : 810)) return null; if (chosen.Count == 0) statusText.Text = "No marcaste ninguna."; return chosen;
    }
    private void FindUpgrades()
    {
        Do("Preguntándole a winget qué hay para actualizar…", Winget.Upgrades, some =>
        {
            if (some.Count == 0) { Ask("Actualizar aplicaciones", "Todas tus aplicaciones que conoce winget están al día.", "Entendido", "", null, 468); return; }
            List<WingetApp> chosen = Tick("Actualizar aplicaciones", "Hay " + (some.Count == 1 ? "1 actualización" : some.Count + " actualizaciones") + ". Las instalo de a una, sin ventanas. Si alguna está abierta, quizás haya que cerrarla; y las que se instalaron para todos los usuarios piden permiso.", "Actualizar las marcadas", some, true, one => true);
            if (chosen != null && chosen.Count > 0) Do("Actualizando…", () => { Winget.Put(folder, chosen, true, Say); return chosen; }, done => statusText.Text = Winget.Summary("Actualicé", done));
        });
    }
    // Restaurar devuelve los archivos y el registro, pero no el programa: si ya no está instalado, se ofrece buscarlo en winget.
    private void Reinstall(List<string> names)
    {
        if (apps != null) names.RemoveAll(name => apps.Exists(one => Engine.Token(one.Short) == Engine.Token(name))); if (names.Count == 0 || apps == null || Winget.Place() == null) return; string what = "«" + string.Join("», «", names.ToArray()) + "»";
        if (!Ask("Volver a instalar", "Volvió lo que había dejado " + what + ", pero el programa no está instalado. ¿Lo busco en winget para volver a instalarlo? Antes de instalar te muestro qué encontré.", "Buscar", "No hace falta", null, 468)) return;
        Do("Buscando en winget…", () => Winget.Search(names, Say), some =>
        {
            if (some.Count == 0) { Ask("Volver a instalar", "winget no tiene " + string.Join(", ", names.ToArray()) + ". Bajalo de su página oficial: tus datos ya están en su lugar.", "Entendido", "", null, 468); return; }
            // Solo viene marcado el que se llama igual, y uno por programa.
            var seen = new HashSet<string>(); List<WingetApp> chosen = Tick("Volver a instalar", "Marcá el que tenías. Fijate en el Id, que dice de quién es: si ninguno es el tuyo, cancelá. Si se instala para todos los usuarios, Windows te pide permiso.", "Instalar lo marcado", some, false, one => one.Exact && seen.Add(one.Program));
            if (chosen != null && chosen.Count > 0) Do("Instalando…", () => { Winget.Put(folder, chosen, false, Say); return chosen; }, done => { afterScan = Winget.Summary("Instalé", done); ScanApps(); });
        });
    }

    // ---- Arranque

    private readonly System.Windows.Forms.Timer startWatch = new System.Windows.Forms.Timer { Interval = 2000 }; private bool startReading;
    private void BuildStarts()
    {
        PageInfo info = Array.Find(all, p => p.Name == "Arranque"); PageHeader top = Header_(info); startSpare = Button_("Apagar los que sobran", 0xE7E8, SpareOff, 0); startSpare.Visible = false; startAgain = Button_("Analizar", 0xE72C, () => ScanStarts(null, null), 8); startLater = Button_("Abrir después", 0xE823, LaterStart, 8); tips.SetToolTip(startLater, "La abro yo un rato después de prender, cuando la PC queda tranquila."); startSwitch = Main_("Apagar", 0xE7E8, SwitchStart); top.Actions.Controls.AddRange(new Control[] { startSpare, startAgain, startLater, startSwitch });
        startList = Rows(new[] { "Programa", "Estado", "Último uso", "Para quién", "Qué pienso" }, new[] { 280, 92, 100, 142, 290 }, new[] { 2 }, new[] { 3, 2 }); startList.EmptyGlyph = info.Nav.Glyph; startList.SelectedIndexChanged += delegate { StartButton(); }; startList.DoubleClick += delegate { SwitchStart(); };
        ContextMenuStrip menu = Menu_(startList); startMenuSwitch = Item(menu, "Apagar", SwitchStart); startMenuLater = Item(menu, "Abrir después", LaterStart); Item(menu, "Abrir ubicación", () => { StartupEntry one = StartPicked(); if (one != null && one.Program.Length > 0) OpenPlace(one.Program); else statusText.Text = "No sé en qué carpeta está."; });
        Banner_ pace = PaceCard(); CardPanel card = Maker.Card(6, ""); card.Dock = DockStyle.Fill; card.Controls.Add(startList); Maker.Stack(info.Body, new Control[] { top.Panel, GeminiCard("Arranque"), gemini["Arranque"].Gap, pace.Card, pace.Gap, Maker.Box(DockStyle.Bottom, 12, ""), card }); PageScroll(info.Body, 210); foreach (ModernButton one in new[] { startSpare, startAgain, startLater, startSwitch }) one.Enabled = !working;
        startWatch.Tick += delegate { if (Visible && info.Body.Visible) { if (WindowState != FormWindowState.Minimized) WatchStarts(); } else startWatch.Stop(); };
    }
    private void ScanStarts(Func<string> before, string text) { List<AppInfo> known = apps ?? new List<AppInfo>(); string says = null; Do(text ?? "Mirando qué arranca con Windows…", () => { if (before != null) says = before(); startsSeen = StartupState.Read(); List<StartupEntry> some = Startup.Find(folder, known); Startup.Sync(folder, some); return some; }, some => { starts = some; FillStarts(); if (says != null) statusText.Text = says; }); }
    // Con la página a la vista, lo que se cambie en el Administrador de tareas aparece acá en unos segundos. Al revés ya pasa: es el mismo lugar.
    private void WatchStarts()
    {
        if (working || startReading || starts == null) return; string now; try { now = StartupState.Read(); } catch (Exception) { return; } if (now == startsSeen) return; startsSeen = now; startReading = true; List<AppInfo> known = apps ?? new List<AppInfo>();
        System.Threading.Tasks.Task.Factory.StartNew(() =>
        {
            List<StartupEntry> some = null; try { some = Startup.Find(folder, known); Startup.Sync(folder, some); } catch (Exception why) { Fault("arranque", why); }
            Back(() =>
            {
                // Si mientras tanto la app cambió algo, esta lista ya es vieja: se lee de nuevo.
                startReading = false; if (working) { startsSeen = ""; return; } if (some == null) return; List<StartupEntry> was = starts, moved = some.FindAll(one => was.Exists(old => old.Id == one.Id && old.On != one.On)); starts = some; FillStarts();
                if (moved.Count == 1) statusText.Text = moved[0].Name + (moved[0].On ? " se encendió" : " se apagó") + " desde Windows: ya lo ves acá."; else if (moved.Count > 1) statusText.Text = "Cambiaron " + moved.Count + " programas del arranque desde Windows: ya los ves acá.";
            });
        });
    }
    private StartupEntry StartPicked() { return startList.SelectedItems.Count == 0 ? null : (StartupEntry)startList.SelectedItems[0].Tag; }
    private void StartButton() { StartupEntry one = StartPicked(); string text = one != null && !one.On ? "Encender" : "Apagar"; Resize_(startSwitch, text); startMenuSwitch.Text = Idioma.T(text); LaterButton(one); }
    private void FillStarts()
    {
        if (startList == null) return; PageHeader top = Array.Find(all, p => p.Name == "Arranque").Header; if (starts == null) { top.Subtitle.Text = "Analizando…"; return; } StartupEntry chosen = StartPicked(); startList.BeginUpdate(); startList.Items.Clear(); startList.Groups.Clear(); var groups = new List<ListViewGroup>(); ReadPaced(); PaceShown(); foreach (string one in new[] { "Te conviene apagarlas", "Se abren solas", "Se abren después", "Apagadas" }) { groups.Add(new ListViewGroup(one, Idioma.T(one))); startList.Groups.Add(groups[groups.Count - 1]); }
        foreach (StartupEntry one in starts)
        {
            bool later = IsPaced(one); var tip = new List<string> { one.Name, one.Publisher, one.Command }; tip.RemoveAll(string.IsNullOrEmpty); var item = new ListViewItem(one.Name) { UseItemStyleForSubItems = false, ForeColor = (Color)colors["Ink"], Tag = one, Name = one.Id, Group = groups[one.Spare ? 0 : one.On ? 1 : later ? 2 : 3], ToolTipText = string.Join("\n", tip.ToArray()) };
            Cell(item, Idioma.T(one.On ? "Encendida" : later ? "Después" : "Apagada"), one.On ? 2L : later ? 1L : 0L, one.Spare ? "Warn" : one.On || later ? "Accent" : "Muted"); Cell(item, one.Open ? Idioma.T("ahora") : one.LastUse == null ? "—" : Data.Age(one.LastUse.Value.ToString("o")), one.Open ? DateTime.Now : one.LastUse ?? DateTime.MinValue, "Muted"); Cell(item, one.Source, null, "Muted"); bool advised = one.On && startAdvice.Contains(one.Id); Cell(item, later ? PacedWhy(one) : !advised ? one.Reason : one.Spare ? "Gemini: conviene apagarla. " + one.Reason : one.Delay >= 2 ? "Gemini: conviene apagarla. Al prender usa " + one.Delay.Value.ToString("0.#") + " s de procesador." : "Gemini: conviene apagarla.", null, advised ? "Accent" : one.Spare ? "Ink" : "Muted"); startList.Items.Add(item); if (chosen != null && chosen.Id == one.Id) item.Selected = true;
        }
        startList.EmptyText = "Nada se abre solo con Windows."; startList.SortBy(0, false); startList.EndUpdate(); startList.FitColumns(); Icons(startList, item => ((StartupEntry)item.Tag).Icon); int on = starts.FindAll(one => one.On).Count, spare = starts.FindAll(one => one.Spare).Count;
        top.Subtitle.Text = (on == 1 ? "Se abre 1 aplicación sola" : "Se abren " + on + " aplicaciones solas") + " al prender la compu" + (spare > 0 ? "; te conviene apagar " + spare : "") + ". Apagar algo no lo desinstala."; startSpare.Visible = spare > 0; StartButton(); RoomForActions(top); if (page != null && page.Name == "Arranque") startWatch.Start();
    }
    private void SwitchStart()
    {
        StartupEntry one = StartPicked(); if (one == null) { statusText.Text = "Elegí una de la lista."; return; } if (working) { statusText.Text = "Esperá a que termine lo que estoy haciendo."; return; } bool on = !one.On;
        if (!on && one.Careful && !Ask("Apagar " + one.Name, one.Name + " es de Windows, de la seguridad o del sonido. Si la apagás, algo puede dejar de andar hasta que la vuelvas a encender.", "Apagar igual", "Cancelar", null, 468, true)) return;
        ScanStarts(() => { string failed = Startup.Switch(folder, new List<StartupEntry> { one }, on)[0]; return failed == "no diste permiso" ? "Hacía falta permiso de administrador, así que no cambié nada." : failed != null ? "No pude cambiarla: " + failed : on ? "Listo: " + one.Name + " se abre sola la próxima vez que prendas la compu." : "Listo: " + one.Name + " ya no se abre sola."; }, one.Admin ? "Windows te va a pedir permiso…" : "Cambiando el arranque…");
    }
    private void SpareOff()
    {
        List<StartupEntry> spare = (starts ?? new List<StartupEntry>()).FindAll(one => one.Spare && one.On); if (spare.Count == 0) return; if (working) { statusText.Text = "Esperá a que termine lo que estoy haciendo."; return; }
        string text = string.Join("\n", spare.ConvertAll(one => "•  " + one.Name + ": " + one.Reason).ToArray()) + "\n\nSiguen instaladas: solo dejan de abrirse solas. Las volvés a encender desde esta lista." + (spare.Exists(one => one.Admin) ? " Algunas son de todos los usuarios: Windows te pide permiso una vez." : ""); if (!Ask(spare.Count == 1 ? "Apagar 1 que sobra" : "Apagar " + spare.Count + " que sobran", text, "Apagar", "Cancelar", null, 560)) return;
        ScanStarts(() => { string[] errors = Startup.Switch(folder, spare, false); var bad = new List<string>(); for (int i = 0; i < errors.Length; i++) if (errors[i] != null) bad.Add(spare[i].Name + " (" + errors[i] + ")"); return "Listo: apagué " + (spare.Count - bad.Count) + "." + (bad.Count > 0 ? " No pude con " + string.Join(", ", bad.ToArray()) + "." : ""); }, "Apagando lo que sobra…");
    }
}
