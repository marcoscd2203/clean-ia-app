using System;
using System.Collections;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Threading;
using System.Windows.Forms;

// La página Disco de la ventana en C#: papelera, tarjetas, lista, mapa y sus ventanas, con los mismos textos que la versión completa.
public sealed partial class MainWindow
{
    private ModernCombo diskDrive; private readonly List<string> diskRoots = new List<string>(); private ModernList diskList; private TreeMap diskMap; private DriveUsage.Result diskMade; private bool diskMapped; private int recycleDays = 30;
    private ModernButton diskView, diskUp, diskPick, diskScan, diskMore, recycleOld, recycleAll, compactRun, movedShow, aiShow, winShow; private TextLabel recycleTitle, recycleText, healthText, healthIcon;
    private readonly Dictionary<string, Banner_> banners = new Dictionary<string, Banner_>(); private sealed class Banner_ { public CardPanel Card; public Panel Gap; public TextLabel Text; }
    private List<DiskState> health; private DateTime healthTime, aiTime; private List<Mover.AIFolder> aiFolders, aiMovable = new List<Mover.AIFolder>(); private List<SpacePart> winParts = new List<SpacePart>(); private List<VirtualDisks.Item> vdisks = new List<VirtualDisks.Item>(); private readonly HashSet<string> quiet = new HashSet<string>();

    // Trabajos callados: no bloquean la ventana ni muestran progreso, y si fallan no dicen nada.
    private void Quiet<T>(string name, Func<T> work, Action<T> done)
    {
        if (!quiet.Add(name)) return; var by = new Thread(() => { try { Frugal.BeginBackground(); } catch (Exception) { } T made = default(T); bool ok = false; try { made = Turns.Run(name, work); ok = true; } catch (Exception why) { Fault("tarea " + name, why); } Back(() => { quiet.Remove(name); if (ok) Try_("tarea " + name + ", al terminar", () => done(made)); }); }) { IsBackground = true, Priority = ThreadPriority.BelowNormal }; by.SetApartmentState(ApartmentState.MTA); by.Start();
    }

    private Banner_ Strip(string id, string title, int glyph, string text, ModernButton button, bool shown, Control before = null)
    {
        CardPanel card = Maker.Card(16, ""); card.Dock = DockStyle.Top; card.Height = S(76); var made = new Banner_ { Card = card, Gap = Maker.Box(DockStyle.Top, 12, ""), Text = Maker.Label(text, Font_("Small"), "muted", true) }; FlowLayoutPanel side = Maker.Flow(DockStyle.Right); if (before != null) side.Controls.Add(before); side.Controls.Add(button); button.Margin = Padding.Empty;
        Maker.Banner(card, ((char)glyph).ToString(), Font_("IconBig"), Maker.Label(title, Font_("Strong"), "", true), made.Text, side); card.Visible = made.Gap.Visible = shown; banners[id] = made; return made;
    }
    private void Show_(string id, bool on) { Maker.Show(banners[id].Card, on); Maker.Show(banners[id].Gap, on); }

    // Si la ventana es baja, la página se desplaza en lugar de aplastar o cortar lo de abajo.
    private void PageScroll(Panel body, int least)
    {
        body.AutoScroll = true; body.Layout += delegate { int used = 0; foreach (Control one in body.Controls) if (one.Visible && one.Dock == DockStyle.Top) used += one.Height; int wanted = used + S(least) + body.Padding.Vertical; if (body.AutoScrollMinSize.Height != wanted) body.AutoScrollMinSize = new Size(0, wanted); };
    }
    private ModernButton MenuButton(string text, int glyph, double left, params object[] entries)
    {
        var menu = new ContextMenuStrip { Font = Font_("Body") }; for (int i = 0; i < entries.Length; i += 2) Item(menu, (string)entries[i], (Action)entries[i + 1]); ModernButton button = null; button = Button_(text, glyph, () => { Painter.Paint(menu, colors, dark, null, ""); menu.Show(button, new Point(0, button.Height)); }, left); return button;
    }

    private void BuildDisk()
    {
        PageInfo info = Array.Find(all, p => p.Name == "Disco"); PageHeader top = Header_(info); top.Subtitle.Text = "Elegí una unidad o una carpeta para ver qué ocupa espacio. Doble clic para entrar en una carpeta.";
        diskDrive = Maker.Combo(150, Font_("Body")); diskDrive.Margin = Pad(0, 1, 0, 0); diskDrive.SelectedIndexChanged += delegate { ShowRecycle(); };
        diskMore = MenuButton("Más", 0xEDA2, 8, "Optimizar discos (SSD y rígidos)…", new Action(ShowDriveOptimize), "Salud de los discos", new Action(ShowDiskHealth), "Archivos grandes de todas las unidades…", new Action(FindBigFiles)); tips.SetToolTip(diskMore, "Optimizar discos, ver su salud y archivos grandes");
        diskView = Button_("Mapa", 0xE80A, () => { string view = diskMapped ? "Lista" : "Mapa"; DiskView(view); Data.Change(Path.Combine(folder, "ajustes.json"), "VistaDisco", view); }, 8);
        diskUp = Button_("Subir", 0xE74A, () => { if (diskMade == null) return; string up = Path.GetDirectoryName(diskMade.Folder.TrimEnd('\\')) ?? Path.GetPathRoot(diskMade.Folder); if (!string.IsNullOrEmpty(up) && up != diskMade.Folder) ScanDisk(up); }, 8);
        diskPick = Button_("Elegir carpeta", 0xE8B7, () => { using (var pick = new FolderBrowserDialog { Description = Idioma.T("Elegí la carpeta que querés analizar") }) if (pick.ShowDialog(this) == DialogResult.OK) ScanDisk(pick.SelectedPath); }, 8); diskScan = Main_("Analizar unidad", 0xE72C, () => ScanDisk(DiskRoot()));
        top.Actions.Controls.AddRange(new Control[] { diskDrive, diskMore, diskView, diskUp, diskPick, diskScan });

        CardPanel recycle = Maker.Card(16, ""); recycle.Dock = DockStyle.Top; recycle.Height = S(76); recycleTitle = Maker.Label("Papelera", Font_("Strong"), "", true); recycleText = Maker.Label("", Font_("Small"), "muted", true); FlowLayoutPanel side = Maker.Flow(DockStyle.Right); recycleOld = Button_("Vaciar lo viejo", 0xE74D, PurgeRecycle, 0); recycleAll = Button_("Vaciar todo", 0xE738, EmptyRecycle, 8); side.Controls.AddRange(new Control[] { recycleOld, recycleAll });
        Maker.Banner(recycle, ((char)0xE74D).ToString(), Font_("IconBig"), recycleTitle, recycleText, side);
        Banner_ bad = Strip("salud", "Salud de los discos", 0xE73E, "Preguntándole a Windows…", Button_("Ver discos", 0xE946, ShowDiskHealth, 0), false); healthText = bad.Text; foreach (Control one in bad.Card.Controls) if (one is TextLabel && one.Dock == DockStyle.Left) healthIcon = (TextLabel)one;
        aiShow = Button_("Llevar a otro disco", 0xE8DE, ShowAI, 0); winShow = Button_("Revisar", 0xEA18, ShowWindowsSpace, 0); compactRun = Button_("Compactar", 0xE74D, CompactDisks, 0); movedShow = Button_("Ver y traer de vuelta", 0xE7A7, ShowMoved, 0);
        Banner_ ai = Strip("ia", "Carpetas de IA", 0xE99A, "", aiShow, false), win = Strip("windows", "Espacio que guarda Windows", 0xE713, "Versión anterior, hibernación, puntos de restauración y compresión.", winShow, true), wsl = Strip("wsl", "Discos de WSL y Docker", 0xEDA2, "", compactRun, false), moved = Strip("movidas", "Carpetas llevadas a otro disco", 0xE8DE, "", movedShow, false);

        diskList = List_(new[] { "Nombre", "Tamaño", "Del total", "Archivos", "Tipo" }, new[] { 300, 110, 90, 100, 90 }, 1, 0, 10, 690); foreach (int i in new[] { 2, 3 }) diskList.Columns[i].TextAlign = HorizontalAlignment.Right; diskList.Dock = DockStyle.Fill; diskList.Spare = new[] { 4, 3 }; diskList.EmptyText = "Tocá «Analizar unidad» o elegí una carpeta."; diskList.DoubleClick += delegate { EnterDisk(); };
        diskMap = new TreeMap { Dock = DockStyle.Fill, Visible = false, Font = Font_("Body"), SmallFont = Font_("Small"), EmptyText = diskList.EmptyText };
        // La lista sigue siendo la que manda: el mapa elige en ella, y así los menús y las acciones son los mismos.
        diskMap.SelectionChanged += delegate { string key = diskMap.SelectedKey; foreach (ListViewItem row in diskList.Items) row.Selected = key != null && ((DriveUsage.Entry)row.Tag).Path == key; }; diskMap.ItemActivate += delegate { EnterDisk(); };
        diskMap.MouseUp += delegate(object sender, MouseEventArgs e) { if (e.Button == MouseButtons.Right && diskMap.SelectedKey != null) diskList.ContextMenuStrip.Show(diskMap, e.Location); };
        ContextMenuStrip menu = PathMenu(diskList, one => new[] { ((DriveUsage.Entry)one).Path }, null); Item(menu, "Mover a la cuarentena", KeepDisk); Item(menu, "Llevar a otro disco…", () => { DriveUsage.Entry one = DiskPicked(); if (one == null) return; if (!one.Directory) { statusText.Text = "Se pueden llevar carpetas, no archivos sueltos."; return; } MoveFolder(one.Path, one.Bytes); }); menu.Items.Add("-"); Item(menu, "¿Qué es esto?", () => { DriveUsage.Entry one = DiskPicked(); if (one != null) ExplainPath(one.Path); });
        CardPanel card = Maker.Card(6, ""); card.Dock = DockStyle.Fill; card.Controls.Add(diskList); card.Controls.Add(diskMap);
        Maker.Stack(info.Body, new Control[] { top.Panel, recycle, bad.Gap, bad.Card, ai.Gap, ai.Card, win.Gap, win.Card, wsl.Gap, wsl.Card, moved.Gap, moved.Card, Maker.Box(DockStyle.Top, 12, ""), Maker.Box(DockStyle.Bottom, 12, ""), card }); PageScroll(info.Body, 260); DiskView(settings["VistaDisco"] as string ?? "Lista");
        foreach (ModernButton one in DiskButtons()) one.Enabled = !working;
    }
    private ModernButton[] DiskButtons() { return new[] { diskScan, diskPick, diskUp, recycleOld, recycleAll, compactRun, movedShow, aiShow, winShow }; }

    // «Abrir ubicación», «Copiar ruta» y, si se pasa never, «No tocar nunca».
    private ContextMenuStrip PathMenu(ListView list, Func<object, string[]> paths, Action<ListViewItem> never)
    {
        ContextMenuStrip menu = Menu_(list); Func<ListViewItem> one = () => list.SelectedItems.Count == 0 ? null : list.SelectedItems[0]; Item(menu, "Abrir ubicación", () => { if (one() != null) { string[] some = paths(one().Tag); if (some.Length > 0) OpenPlace(some[0]); } }); Item(menu, "Copiar ruta", () => { if (one() != null) { string text = string.Join("\r\n", paths(one().Tag)); if (text.Length > 0) Clipboard.SetText(text); } });
        if (never != null)
        {
            menu.Items.Add("-"); Item(menu, "No tocar nunca", () =>
            {
                ListViewItem row = one(); if (row == null) return; string[] some = paths(row.Tag); if (some.Length == 0) { statusText.Text = "Eso es de Windows y siempre te pregunto antes: si no querés que lo toque, no lo marques."; return; }
                try { Data.Update(Path.Combine(folder, "ajustes.json"), old => { var saved = old as Hashtable ?? new Hashtable(StringComparer.CurrentCultureIgnoreCase); var closed = new List<object>(Data.Many(saved["Exclusiones"])); foreach (string path in some) if (!closed.Contains(path)) closed.Add(path); saved["Exclusiones"] = closed.ToArray(); return saved; }); settings = Options.Read(folder); }
                catch (Exception fault) { statusText.Text = "No pude guardarlo: " + fault.Message; return; }
                never(row); statusText.Text = "Listo: no lo voy a tocar más. Lo podés quitar en Ajustes.";
            });
        }
        return menu;
    }

    private void ShowDisk()
    {
        int was = diskDrive.SelectedIndex; diskRoots.Clear(); diskDrive.Items.Clear(); foreach (DriveInfo one in DriveInfo.GetDrives()) { if (!one.IsReady || (one.DriveType != DriveType.Fixed && one.DriveType != DriveType.Removable)) continue; diskRoots.Add(one.Name); diskDrive.Items.Add(Idioma.T(one.Name.TrimEnd('\\') + " · " + Data.Size(one.AvailableFreeSpace) + " libres / " + Data.Size(one.TotalSize))); }
        if (diskDrive.Items.Count > 0) diskDrive.SelectedIndex = Math.Max(0, Math.Min(was, diskDrive.Items.Count - 1)); ShowRecycle(); ShowVirtual(); MovedCard(); WindowsCard(); HealthCard(false); AICard(false);
    }
    private string DiskRoot() { return diskDrive.SelectedIndex < 0 || diskDrive.SelectedIndex >= diskRoots.Count ? Path.GetPathRoot(Environment.SystemDirectory) : diskRoots[diskDrive.SelectedIndex]; }
    private static string Items_(string count) { return count == "1" ? "1 elemento" : count + " elementos"; }

    private void ShowRecycle()
    {
        string root = DiskRoot(); recycleDays = settings["DiasPapelera"] == null ? 30 : (int)Data.Long(settings["DiasPapelera"]); if (recycleDays <= 0) recycleDays = 30; Resize_(recycleOld, "Vaciar lo de más de " + recycleDays + " días"); recycleTitle.Text = "Papelera de " + root.TrimEnd('\\');
        try { DriveRecycleBin.Usage use = DriveRecycleBin.Query(root); recycleText.Text = use.Items > 0 ? Data.Size(use.Bytes) + " en " + Items_(use.Items.ToString("N0")) : "Vacía"; } catch (Exception) { recycleText.Text = "No se pudo leer"; }
    }
    private void PurgeRecycle()
    {
        string root = DiskRoot(); int days = recycleDays; Do("Vaciando lo viejo de la Papelera…", () =>
        {
            DriveRecycleBin.PurgeResult made = DriveRecycleBin.PurgeOlderThan(root, days); if (made.Items > 0) { Records.Log(folder, "Papelera (Manual)", root, made.Bytes, Items_(made.Items.ToString()) + " de más de " + days + " días"); Records.Freed(folder, made.Bytes, "Papelera (Manual)"); } return made;
        }, made => { ShowRecycle(); statusText.Text = made.Items > 0 ? "Borré " + made.Items + " elementos viejos de la Papelera (" + Data.Size(made.Bytes) + ")." : "No había nada tan viejo en la Papelera."; });
    }
    private void EmptyRecycle()
    {
        string root = DiskRoot(); DriveRecycleBin.Usage use = DriveRecycleBin.Query(root); if (use.Items == 0) { statusText.Text = "La Papelera ya está vacía."; return; }
        if (!Ask("Vaciar la Papelera", "Se van a borrar para siempre " + Items_(use.Items.ToString("N0")) + " (" + Data.Size(use.Bytes) + ") de la Papelera de " + root.TrimEnd('\\') + ".", "Vaciar", "Cancelar", null, 468, true)) return;
        try { DriveRecycleBin.Empty(Handle, root); Records.Log(folder, "Papelera (Manual)", root, use.Bytes, Items_(use.Items.ToString())); Records.Freed(folder, use.Bytes, "Papelera (Manual)"); statusText.Text = "Vacié la Papelera: " + Data.Size(use.Bytes) + "."; } catch (Exception fault) { Ask("No salió", fault.Message, "Entendido", "", null, 468); } ShowRecycle();
    }

    // ---- Qué ocupa

    private DriveUsage.Entry DiskPicked() { return diskList.SelectedItems.Count == 0 ? null : (DriveUsage.Entry)diskList.SelectedItems[0].Tag; }
    private void EnterDisk() { DriveUsage.Entry one = DiskPicked(); if (one != null && one.Directory) ScanDisk(one.Path); }
    private void ScanDisk(string path) { if (string.IsNullOrEmpty(path) || !Directory.Exists(path)) return; Do("Midiendo " + path + "…", () => DriveUsage.ScanAsync(path).Result, made => { diskMade = made; FillDisk(); }); }
    private void FillDisk()
    {
        if (diskMade == null) return; double total = Math.Max(1, diskMade.Used); var map = new List<TreeMapItem>(); diskList.BeginUpdate(); diskList.Items.Clear();
        foreach (DriveUsage.Entry one in diskMade.Entries)
        {
            string name = Path.GetFileName(one.Path), share = (100.0 * one.Bytes / total).ToString("N1") + " %"; if (name.Length == 0) name = one.Path; var row = new ListViewItem(name) { Tag = one, ToolTipText = one.Path }; Cell(row, Data.Size(one.Bytes), one.Bytes, null); Cell(row, share, one.Bytes, null); Cell(row, one.Files.ToString("N0"), one.Files, null); Cell(row, Idioma.T(one.Directory ? "Carpeta" : "Archivo"), null, null); diskList.Items.Add(row);
            map.Add(new TreeMapItem { Key = one.Path, Label = name, Value = one.Bytes, Folder = one.Directory, Detail = Data.Size(one.Bytes) + " · " + share });
        }
        diskList.SortBy(1, true); diskList.EndUpdate(); diskList.FitColumns(); diskMap.SetItems(map.ToArray(), 60); Array.Find(all, p => p.Name == "Disco").Header.Subtitle.Text = diskMade.Folder + "  ·  " + Data.Size(diskMade.Used) + " en " + Items_(diskMade.Entries.Count.ToString()) + (diskMade.Skipped > 0 ? "  ·  " + diskMade.Skipped + " sin acceso" : "");
    }
    private void DiskView(string view)
    {
        // La lista necesita su ventana creada para recordar lo elegido aunque no se vea.
        diskMapped = view == "Mapa"; IntPtr made = diskList.Handle; diskList.Visible = !diskMapped; diskMap.Visible = diskMapped; diskView.Glyph = ((char)(diskMapped ? 0xE8FD : 0xE80A)).ToString(); Resize_(diskView, diskMapped ? "Lista" : "Mapa"); tips.SetToolTip(diskView, diskMapped ? "Ver como lista" : "Ver como mapa: cuanto más grande el rectángulo, más ocupa");
    }
    private void KeepDisk()
    {
        DriveUsage.Entry one = DiskPicked(); if (one == null) return; string name = Path.GetFileName(one.Path); if (!Ask("Mover a la cuarentena", "Voy a mover «" + name + "» (" + Data.Size(one.Bytes) + ") a la cuarentena. Lo podés restaurar durante " + KeepDays() + " días.", "Mover", "Cancelar", null, 468)) return;
        var item = new Suggestion { Id = one.Path.ToLowerInvariant(), Category = "manual", Name = name, Paths = new[] { one.Path }, Bytes = one.Bytes, Reason = "Elegido a mano en Disco" };
        Do("Moviendo a la cuarentena…", () => new Suggester(folder).Apply(item, "Manual"), bytes => { Badges(); if (diskMade != null) ScanDisk(diskMade.Folder); statusText.Text = "Moví 1 a la cuarentena (" + Data.Size(bytes) + "). Lo podés restaurar durante " + KeepDays() + " días."; });
    }
    private void ExplainPath(string path)
    {
        string[] known = null; try { known = PathGuide.Explain(path); } catch (Exception) { } string name = Path.GetFileName(path.TrimEnd('\\')), text; if (name.Length == 0) name = path;
        if (known != null) text = known[0] + "\n\n" + (known[1] == "Sí" ? "Se puede borrar." : known[1] == "No" ? "Mejor no tocarlo a mano." : "Depende de vos.") + " " + known[2] + "\n\n" + path;
        else text = "No la conozco: no tengo una regla para esto." + (AppRules.There(path) ? " Se modificó por última vez el " + File.GetLastWriteTime(path).ToString(Idioma.T("d/M/yyyy")) + "." : "") + "\n\nAbrí la ubicación para ver qué hay adentro, o buscá el nombre en internet. Si no sabés qué es, mejor mandalo a la cuarentena que borrarlo: ahí lo podés devolver.\n\n" + path;
        Ask("¿Qué es «" + name + "»?", text, "Entendido", "", null, 560);
    }

    // ---- Salud de los discos

    private void HealthCard(bool fresh)
    {
        if (fresh || health == null || (DateTime.Now - healthTime).TotalMinutes >= 30) Quiet("salud", () => { List<DiskState> worse; return Disks.Update(folder, out worse); }, some => { health = some; healthTime = DateTime.Now; HealthShown(); }); HealthShown();
    }
    private void HealthShown()
    {
        if (health == null || healthText == null) return; List<DiskState> bad = health.FindAll(one => one.State == "Atención" || one.State == "Mal");
        healthText.Text = health.Count == 0 ? "Windows no me dio datos de los discos." : bad.Count > 0 ? string.Join("; ", bad.ConvertAll(one => one.Name + (one.Letters.Count > 0 ? " (" + string.Join(" ", one.Letters.ToArray()) + ")" : "") + ": " + Idioma.T(one.State).ToLower()).ToArray()) + ". Hacé una copia de lo importante." : health.Count == 1 ? "El disco está bien, según Windows." : "Los " + health.Count + " discos están bien, según Windows.";
        // Si todo está bien no ocupa lugar: se consulta desde «Más».
        Show_("salud", bad.Count > 0); diskMore.Glyph = ((char)(bad.Count > 0 ? 0xE7BA : 0xEDA2)).ToString(); if (healthIcon != null) { healthIcon.Text = ((char)(bad.Count > 0 ? 0xE7BA : 0xE73E)).ToString(); healthIcon.Tag = bad.Count > 0 ? "danger" : "accent"; Painter.Paint(healthIcon, colors, dark, null, ""); }
    }
    private void ShowDiskHealth()
    {
        if (health == null || health.Count == 0) { HealthCard(true); statusText.Text = "Le estoy preguntando a Windows por los discos…"; return; } ModernList list = List_(new[] { "Disco", "Unidades", "Tipo", "Tamaño", "Estado", "Detalle" }, new[] { 210, 80, 100, 85, 85, 380 }, 3, 5, health.Count * 2, 950); list.DetailColumn = 5; list.SmallImageList.ImageSize = new Size(1, S(58));
        foreach (DiskState one in health) { var notes = new List<string>(one.Notes); if (one.Wear != null) notes.Add("desgaste " + one.Wear + " %"); if (one.Heat != null) notes.Add(one.Heat + " °C"); if (one.Life != null) notes.Add(DiskLives.Say(one.Life, one.Past)); string says = string.Join("; ", notes.ToArray()); var row = new ListViewItem(one.Name) { ToolTipText = one.Name + ": " + Idioma.T(one.State) + ". " + says }; Cell(row, string.Join(" ", one.Letters.ToArray()), null, null); Cell(row, Idioma.T(one.Kind), null, null); Cell(row, Data.Size(one.Bytes), one.Bytes, null); Cell(row, Idioma.T(one.State), null, null); Cell(row, says, null, null); list.Items.Add(row); }
        Ask("Salud de los discos", "Lo que Windows sabe de cada disco. Si uno dice «Atención» o «Mal», copiá lo importante a otro lado cuanto antes. En los discos que no son NVMe, el desgaste y la temperatura solo aparecen si me abrís como administrador.", "Cerrar", "", list, 1000);
    }

    private void ShowDriveOptimize() { Do("Mirando cómo está cada disco…", Disks.Fixed, some => { if (some.Count == 0) { statusText.Text = "No encontré discos internos para optimizar."; return; } PickDrives(some); }); }
    private void PickDrives(List<DriveState> drives_)
    {
        ModernList list = List_(new[] { "Unidad", "Tipo", "Libre", "Optimizado", "Fragmentado", "Mi consejo" }, new[] { 160, 100, 125, 110, 125, 320 }, 2, 0, (int)Math.Ceiling(drives_.Count * 1.45), 960); list.Columns[4].TextAlign = HorizontalAlignment.Right; list.CheckBoxes = true; list.DetailColumn = 5; list.SmallImageList.ImageSize = new Size(1, S(42));
        foreach (DriveState one in drives_)
        {
            var row = new ListViewItem((one.Letter + ": " + one.Name).Trim()) { Tag = one, Checked = one.Advice == "Conviene" }; Cell(row, Idioma.T(one.Kind), null, null); Cell(row, Data.Size(one.Free) + " (" + Math.Round(100.0 * one.Free / Math.Max(1, one.Bytes)) + " %)", one.Free, null); Cell(row, one.Last == null ? Idioma.T("sin fecha") : Data.Age(one.Last.Value.ToString("o")), null, null); Cell(row, one.Kind == "SSD" ? Idioma.T("no aplica") : one.Broken >= 0 ? one.Broken + " %" : Idioma.T("sin medir"), null, null); Cell(row, one.Text, null, null); if (one.Advice == "Dejalo") row.ForeColor = (Color)colors["Warn"]; list.Items.Add(row);
        }
        // Un disco que falla no se puede elegir: desfragmentarlo lo hace trabajar horas y puede terminar de romperlo.
        list.ItemCheck += delegate(object sender, ItemCheckEventArgs e) { if (e.NewValue == CheckState.Checked && ((DriveState)list.Items[e.Index].Tag).Advice == "Dejalo") e.NewValue = CheckState.Unchecked; }; List<DriveState> chosen = drives_.FindAll(one => one.Advice == "Conviene"); bool any = chosen.Count > 0; list.ItemChecked += delegate { chosen.Clear(); foreach (ListViewItem row in list.CheckedItems) chosen.Add((DriveState)row.Tag); };
        if (!Ask("Optimizar discos", (any ? "Marqué los que conviene optimizar." : "Tus discos están al día: no hace falta optimizar ninguno.") + " A los SSD les paso TRIM, que tarda poco; a los rígidos los desfragmento, y puede tardar horas. Uso la herramienta de Windows, con su permiso. No borro tus archivos.", "Optimizar los marcados", "Cancelar", list, 1000)) return; if (chosen.Count == 0) { statusText.Text = "No marcaste ninguno."; return; }
        string[] letters = chosen.ConvertAll(one => one.Letter).ToArray(), made = null; Do("Esperando el permiso de Windows…", () => { made = Disks.Optimize(folder, letters, Say); return Disks.Fixed(); }, now =>
        {
            var ok = new List<string>(); var bad = new List<string>(); string more = ""; for (int i = 0; i < letters.Length; i++) { if (made[i].Length > 0) { bad.Add(letters[i] + ": (" + made[i] + ")"); continue; } ok.Add(letters[i] + ":"); DriveState was = chosen.Find(one => one.Letter == letters[i]), then = now.Find(one => one.Letter == letters[i]); if (was != null && then != null && was.Kind != "SSD" && was.Broken > then.Broken && then.Broken >= 0) more += " " + letters[i] + ": pasó de " + was.Broken + " % a " + then.Broken + " % fragmentado."; }
            statusText.Text = (ok.Count > 0 ? "Listo: optimicé " + string.Join(", ", ok.ToArray()) + "." : "No optimicé ningún disco.") + more + (bad.Count > 0 ? " No pude con " + string.Join(", ", bad.ToArray()) + "." : "");
        });
    }

    private void FindBigFiles()
    {
        Do("Buscando archivos grandes en todas las unidades…", () => { var roots = new List<string>(); foreach (DriveInfo one in DriveInfo.GetDrives()) if (one.IsReady && one.DriveType == DriveType.Fixed) roots.Add(one.Name); return BigFiles.Find(roots.ToArray(), 500L * 1048576, 200, new[] { Directory.GetParent(Environment.SystemDirectory).FullName, "$Recycle.Bin", "System Volume Information", "LimpiadorIA.Cuarentena", "Recovery", "WindowsApps", Path.Combine(folder, "Cuarentena") }, 90); }, files =>
        {
            string slow = BigFiles.Unfinished.Length > 0 ? " No llegué a revisar completo " + string.Join(", ", Array.ConvertAll(BigFiles.Unfinished, one => one.TrimEnd('\\'))) + " porque es lento o tiene muchísimos archivos." : ""; if (files.Length == 0) { Ask("Archivos grandes", "No encontré archivos de más de 500 MB fuera de Windows." + slow, "Entendido", "", null, 468); return; }
            ModernList list = List_(new[] { "Archivo", "Tamaño", "Último uso", "Dónde está" }, new[] { 280, 100, 110, 360 }, 1, 3, 11, 900); list.Columns[2].TextAlign = HorizontalAlignment.Right; list.MultiSelect = false; long sum = 0; int old = 0; string chosen = files[0].Path; DateTime year = DateTime.Now.AddYears(-1);
            foreach (BigFiles.Item one in files) { sum += one.Length; bool late = one.Used < year; if (late) old++; var row = new ListViewItem(Path.GetFileName(one.Path)) { UseItemStyleForSubItems = false, ForeColor = (Color)colors["Ink"], Tag = one.Path, ToolTipText = one.Path }; Cell(row, Data.Size(one.Length), one.Length, "Ink"); Cell(row, one.Used.ToString(Idioma.T("d/M/yyyy")), one.Used.Ticks, late ? "Warn" : "Muted"); Cell(row, Path.GetDirectoryName(one.Path), null, "Muted"); list.Items.Add(row); }
            list.SelectedIndexChanged += delegate { if (list.SelectedItems.Count > 0) chosen = (string)list.SelectedItems[0].Tag; }; list.DoubleClick += delegate { if (list.SelectedItems.Count > 0) OpenPlace((string)list.SelectedItems[0].Tag); };
            if (Ask("Archivos grandes", "Los " + files.Length + " más grandes suman " + Data.Size(sum) + "." + (old > 0 ? " Sin usar hace más de un año: " + old + ", con la fecha resaltada." : "") + " No borro nada: elegí uno y te abro su carpeta. Los de un juego o un programa se quitan desinstalándolo." + slow, "Abrir su carpeta", "Cerrar", list, 950)) OpenPlace(chosen);
        });
    }

    // ---- Espacio que guarda Windows

    private void WindowsCard() { Quiet("windows", () => WindowsSpace.Info(null), some => { winParts = some; WindowsShown(); }); }
    private void WindowsShown()
    {
        var parts = winParts.ConvertAll(one => one.Id == "anterior" ? "versión anterior de Windows" + (one.Since != null ? " (del " + one.Since.Value.ToString(Idioma.T("d/M/yyyy")) + ")" : "") : one.Id == "sobras" ? "restos de una actualización (" + Data.Size(one.Bytes) + ")" : one.Id == "hibernacion" ? "hibernación" + (one.Bytes > 0 ? " (" + Data.Size(one.Bytes) + ")" : "") : one.Id == "restauracion" ? "puntos de restauración" : "compresión");
        string text = string.Join(", ", parts.ConvertAll(one => Idioma.T(one)).ToArray()); if (text.Length > 0) text = text.Substring(0, 1).ToUpper() + text.Substring(1) + ". Siempre te pregunto y Windows te pide permiso."; banners["windows"].Text.Text = text; Show_("windows", winParts.Count > 0);
    }
    private void ShowWindowsSpace()
    {
        if (winParts.Count == 0) return; Panel panel = Maker.Box(DockStyle.None, 0, ""); panel.Width = S(560); int y = 0; var checks = new List<ModernCheck>();
        foreach (SpacePart one in winParts)
        {
            var check = new ModernCheck { UseMnemonic = false, Font = Font_("Body"), Text = one.Name + (one.Bytes > 0 ? " · " + Data.Size(one.Bytes) : one.Id == "anterior" && one.Since != null ? " · del " + one.Since.Value.ToString(Idioma.T("d/M/yyyy")) : ""), AutoSize = true, Location = new Point(0, y), Tag = one }; TextLabel note = Maker.Label(one.Text, Font_("Small"), "muted", true); note.MaximumSize = new Size(S(530), 0);
            panel.Controls.Add(check); panel.Controls.Add(note); check.Height = check.PreferredSize.Height; note.Size = note.PreferredSize; note.Location = new Point(S(26), check.Bottom + S(2)); checks.Add(check); y = note.Bottom + S(14);
        }
        panel.Height = y; if (!Ask("Espacio que guarda Windows", "Marcá lo que quieras achicar. Nada viene marcado: cada cosa tiene su costo, y lo explico abajo.", "Achicar lo marcado", "Cancelar", panel, 620)) return; List<SpacePart> parts = checks.FindAll(one => one.Checked).ConvertAll(one => (SpacePart)one.Tag); if (parts.Count == 0) { statusText.Text = "No marcaste nada."; return; }
        if (parts.Exists(one => one.Id == "anterior") && !Ask("Borrar la versión anterior de Windows", "Después de esto no vas a poder volver a la versión anterior de Windows desde Configuración. ¿Seguro?", "Borrar", "Cancelar", null, 468, true)) return;
        Do("Esperando el permiso de Windows…", () => { WindowsSpace.Shrink(folder, parts, Say); return parts; }, done => { long total = 0; foreach (SpacePart one in done) total += one.Bytes; string bad = string.Join("; ", done.FindAll(one => one.Why.Length > 0).ConvertAll(one => one.Name + ": " + one.Why).ToArray()); statusText.Text = (total > 0 ? "Listo: liberé " + Data.Size(total) + "." : "No se liberó espacio.") + (bad.Length > 0 ? " " + bad + "." : ""); WindowsCard(); });
    }

    // ---- Discos de WSL y Docker

    private void ShowVirtual() { try { vdisks = VirtualDisks.All(); } catch (Exception) { vdisks = new List<VirtualDisks.Item>(); } Show_("wsl", vdisks.Count > 0); if (vdisks.Count == 0) return; long total = 0; foreach (VirtualDisks.Item one in vdisks) total += one.Bytes; banners["wsl"].Text.Text = Data.Size(total) + " en " + string.Join(", ", vdisks.ConvertAll(one => one.Name).ToArray()) + ". No se achican solos cuando borrás cosas adentro."; }
    private void CompactDisks()
    {
        if (vdisks.Count == 0 || !Ask("Compactar discos de WSL y Docker", "Apago WSL (se cierran las terminales de Linux abiertas) y compacto los discos para devolverle a Windows el espacio que ya no usan. Windows te va a pedir permiso de administrador. Puede tardar unos minutos.", "Compactar", "Cancelar", null, 468)) return; List<VirtualDisks.Item> some = vdisks;
        Do("Compactando los discos de WSL y Docker…", () => VirtualDisks.Compact(folder, some), freed => { ShowVirtual(); statusText.Text = freed > 0 ? "Compacté los discos y recuperé " + Data.Size(freed) + "." : "Los discos ya estaban compactos: no había espacio para recuperar."; });
    }

    // ---- Llevar a otro disco

    private void MovedCard()
    {
        List<Hashtable> some = new Mover(folder).Moved(); Show_("movidas", some.Count > 0); if (some.Count == 0) return; long total = 0; var where = new List<string>(); foreach (Hashtable one in some) { total += Data.Long(one["Bytes"]); string drive = Path.GetPathRoot((string)one["Destino"]).TrimEnd('\\'); if (!where.Contains(drive)) where.Add(drive); }
        banners["movidas"].Text.Text = (some.Count == 1 ? "1 carpeta" : some.Count + " carpetas") + ", " + Data.Size(total) + ", en " + string.Join(", ", where.ToArray()) + ". Siguen funcionando donde estaban: en su lugar hay un enlace.";
    }
    private void MoveFolder(string path, long bytes)
    {
        var by = new Mover(folder); string name = Path.GetFileName(path), here = Path.GetPathRoot(path); if (!by.Can(path)) { Ask("No salió", "«" + name + "» no se puede mover: Windows o algún programa la necesitan en su lugar. Probá con una carpeta de adentro.", "Entendido", "", null, 468); return; }
        List<DriveInfo> places = new List<DriveInfo>(DriveInfo.GetDrives()).FindAll(one => one.IsReady && one.DriveType == DriveType.Fixed && one.Name != here && one.AvailableFreeSpace > bytes + 1073741824); if (places.Count == 0) { Ask("No salió", "No hay otra unidad con lugar para " + Data.Size(bytes) + ".", "Entendido", "", null, 468); return; }
        ModernCombo combo = Maker.Combo(300, Font_("Body")); foreach (DriveInfo one in places) combo.Items.Add(one.Name.TrimEnd('\\') + (string.IsNullOrEmpty(one.VolumeLabel) ? "" : "  " + one.VolumeLabel) + " · " + Data.Size(one.AvailableFreeSpace) + " libres"); combo.SelectedIndex = 0;
        if (!Ask("Llevar a otro disco", "Copio «" + name + "» (" + Data.Size(bytes) + ") a la unidad que elijas, compruebo que llegó todo y recién ahí borro el original. En su lugar dejo un enlace: los programas la siguen encontrando donde estaba.\n\nSi algo la tiene abierta no cambio nada. Lo deshacés con «Traer de vuelta».", "Llevar", "Cancelar", combo, 540)) return; string target = places[Math.Max(0, combo.SelectedIndex)].Name;
        Do("Llevando «" + name + "» a " + target.TrimEnd('\\') + "…", () => by.Move(path, target, Say), made => AfterMove("Listo: liberé " + Data.Size(made.Bytes) + " en " + here.TrimEnd('\\') + ". Ahora está en " + made.Target + "." + (made.Left ? " Quedaron algunos archivos del original que no se pudieron borrar." : "")));
    }
    private void AfterMove(string text) { MovedCard(); AICard(true); if (diskMade != null && Directory.Exists(diskMade.Folder)) Do(text, () => DriveUsage.ScanAsync(diskMade.Folder).Result, made => { diskMade = made; FillDisk(); statusText.Text = text; }); else statusText.Text = text; }
    private void AICard(bool fresh) { if (fresh || aiFolders == null || (DateTime.Now - aiTime).TotalMinutes >= 30) Quiet("ia", () => new Mover(folder).AI(500L * 1048576), some => { aiFolders = some; aiTime = DateTime.Now; AIShown(); }); AIShown(); }
    private void AIShown()
    {
        // Solo las que tienen adónde ir: otra unidad fija con lugar.
        List<DriveInfo> places = new List<DriveInfo>(DriveInfo.GetDrives()).FindAll(one => one.IsReady && one.DriveType == DriveType.Fixed); aiMovable = (aiFolders ?? new List<Mover.AIFolder>()).FindAll(one => places.Exists(drive => drive.Name != Path.GetPathRoot(one.Path) && drive.AvailableFreeSpace > one.Bytes + 1073741824)); Show_("ia", aiMovable.Count > 0); if (aiMovable.Count == 0) return;
        long total = 0; foreach (Mover.AIFolder one in aiMovable) total += one.Bytes; banners["ia"].Text.Text = Data.Size(total) + " en modelos y descargas: " + string.Join(", ", aiMovable.GetRange(0, Math.Min(3, aiMovable.Count)).ConvertAll(one => one.Name).ToArray()) + (aiMovable.Count > 3 ? " y más" : "") + ".";
    }
    private void ShowAI()
    {
        if (aiMovable.Count == 0) return; ModernList list = List_(new[] { "Qué", "Dónde", "Tamaño" }, new[] { 220, 370, 100 }, 2, 1, aiMovable.Count, 720); foreach (Mover.AIFolder one in aiMovable) { var row = new ListViewItem(one.Name) { Tag = one, ToolTipText = one.Path }; Cell(row, one.Path, null, null); Cell(row, Data.Size(one.Bytes), one.Bytes, null); list.Items.Add(row); }
        Mover.AIFolder chosen = aiMovable[0]; list.SelectedIndexChanged += delegate { if (list.SelectedItems.Count > 0) chosen = (Mover.AIFolder)list.SelectedItems[0].Tag; }; list.Items[0].Selected = true; if (Ask("Carpetas de IA", "Elegí una para llevarla a otra unidad. El programa la sigue encontrando donde estaba, y lo que bajes después también va a la otra unidad. Cerrá antes el programa que la usa.", "Elegir unidad", "Cancelar", list, 770)) MoveFolder(chosen.Path, chosen.Bytes);
    }
    private void ShowMoved()
    {
        var by = new Mover(folder); List<Hashtable> some = by.Moved(); if (some.Count == 0) { MovedCard(); return; } ModernList list = List_(new[] { "Carpeta", "Ahora en", "Tamaño" }, new[] { 330, 260, 90 }, 2, 0, some.Count, 700);
        foreach (Hashtable one in some) { var row = new ListViewItem((string)one["Origen"]) { Tag = one }; Cell(row, (string)one["Destino"], null, null); Cell(row, Data.Size(Data.Long(one["Bytes"])), Data.Long(one["Bytes"]), null); if (!Directory.Exists((string)one["Destino"])) row.ToolTipText = "La copia ya no está en esa unidad."; list.Items.Add(row); }
        Hashtable chosen = some[0]; list.SelectedIndexChanged += delegate { if (list.SelectedItems.Count > 0) chosen = (Hashtable)list.SelectedItems[0].Tag; }; list.Items[0].Selected = true; if (!Ask("Carpetas llevadas a otro disco", "Elegí una para traerla de vuelta a su lugar. La copio, compruebo que llegó todo, y recién ahí borro la de la otra unidad.", "Traer de vuelta", "Cerrar", list, 750)) return; string origin = (string)chosen["Origen"];
        Do("Trayendo la carpeta de vuelta…", () => { by.Back((string)chosen["Id"], Say); return true; }, done => AfterMove("Listo: «" + Path.GetFileName(origin) + "» volvió a " + origin + "."));
    }
}
