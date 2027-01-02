using System;
using System.Collections;
using System.Collections.Generic;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;
using System.Windows.Forms;

// ---------------------------------------------------------------- Buscar en toda la app: las mismas reglas que Find-Entries y Get-ShortcutPage

public sealed class SearchEntry { public string Name, Where, Words = ""; public Action Do; internal string Plain, Everything; }

public static class Finder
{
    // Sin tildes, mayúsculas ni signos: así da igual cómo se escriba.
    public static string Plain(string text)
    {
        return Regex.Replace(Regex.Replace((text ?? "").Normalize(NormalizationForm.FormD), @"\p{Mn}", "").ToLowerInvariant(), @"[^\p{L}\p{N}+]+", " ").Trim();
    }

    // Tienen que estar todas las palabras. Primero lo que empieza con lo escrito, después lo que tiene una palabra que empieza así, y al final el resto.
    public static List<SearchEntry> Find(List<SearchEntry> all, string text, int limit = 40)
    {
        string wanted = Plain(text); var ranks = new List<SearchEntry>[4]; for (int i = 0; i < 4; i++) ranks[i] = new List<SearchEntry>(); string[] words = wanted.Split(' ');
        foreach (SearchEntry one in all)
        {
            if (wanted.Length == 0) { ranks[0].Add(one); continue; }
            if (one.Plain == null) { one.Plain = " " + Plain(Idioma.T(one.Name) + " " + one.Name); one.Everything = one.Plain + " " + Plain(one.Words); }
            if (Array.Exists(words, word => one.Everything.IndexOf(word, StringComparison.Ordinal) < 0)) continue;
            ranks[one.Plain.StartsWith(" " + wanted, StringComparison.Ordinal) ? 0 : one.Plain.Contains(" " + wanted) ? 1 : one.Everything.Contains(" " + words[0]) ? 2 : 3].Add(one);
        }
        var found = new List<SearchEntry>(); foreach (var some in ranks) found.AddRange(some); if (found.Count > limit) found.RemoveRange(limit, found.Count - limit); return found;
    }

    // Ctrl con un número abre esa página del menú; Ctrl+Tab, la que sigue, y con Mayús, la anterior.
    public static string Page(string[] pages, string current, Keys key, bool control, bool shift, bool alt)
    {
        if (!control || alt) return null; int digit = key >= Keys.D1 && key <= Keys.D9 ? key - Keys.D0 : key >= Keys.NumPad1 && key <= Keys.NumPad9 ? key - Keys.NumPad0 : 0;
        if (digit > 0) return !shift && digit <= pages.Length ? pages[digit - 1] : null; if (key != Keys.Tab) return null;
        return pages[(Array.IndexOf(pages, current) + (shift ? pages.Length - 1 : 1)) % pages.Length];
    }
}

// ---------------------------------------------------------------- Lo que ganó la PC: los mismos números que Get-ShareResults

public sealed class Gain
{
    public string Number, Text;

    public static List<Gain> Read(string folder)
    {
        var made = new List<Gain>(); long freed = 0; foreach (object raw in Data.Many(Data.Read(Path.Combine(folder, "historial.json"))["Liberado"])) { var one = raw as Hashtable; if (one != null) freed += Data.Long(one["Bytes"]); }
        if (freed >= 100L * 1048576) made.Add(new Gain { Number = Data.Size(freed), Text = "liberados en el disco" });
        // Hacen falta seis arranques: se compara el del medio de los tres primeros con el de los tres últimos.
        var starts = new List<int>(); foreach (object raw in Data.Many(Data.Read(Path.Combine(folder, "arranques.json"))["Arranques"])) { var one = raw as Hashtable; if (one != null) starts.Add(Convert.ToInt32(one["Segundos"], CultureInfo.InvariantCulture)); }
        if (starts.Count >= 6) { int before = Middle(starts.GetRange(0, 3)), now = Middle(starts.GetRange(starts.Count - 3, 3)); if (before - now >= 3) made.Add(new Gain { Number = before - now + " s", Text = "menos para terminar de prender" }); }
        // Menos de 3 % de diferencia no cuenta como mejora: igual que en Diagnóstico.
        string game = null; double best = 0;
        foreach (object raw in Data.Many(Data.Read(Path.Combine(folder, "fps.json"))["Pruebas"]))
        {
            var one = raw as Hashtable; if (one == null) continue; double with = Convert.ToDouble(one["Con"], CultureInfo.InvariantCulture), without = Convert.ToDouble(one["Sin"], CultureInfo.InvariantCulture);
            if (with >= 1.03 * without && with - without >= 1 && with - without > best) { best = with - without; game = Convert.ToString(one["Nombre"], CultureInfo.InvariantCulture); }
        }
        if (game != null) made.Add(new Gain { Number = "+" + Convert.ToInt32(best) + " FPS", Text = "en " + game }); return made;
    }
    private static int Middle(List<int> some) { some.Sort(); return some[1]; }
}

public sealed partial class MainWindow
{
    private ModernButton finder; private bool searching;

    private static SearchEntry Does(string name, string where, string words, Action action) { return new SearchEntry { Name = name, Where = where, Words = words, Do = action }; }

    // Lo que se puede hacer, dónde está y otras palabras con las que alguien lo buscaría. Sin acción: abre su página, que todavía no pasó a esta ventana.
    private List<SearchEntry> SearchIndex()
    {
        var made = new List<SearchEntry>(); foreach (PageInfo one in all) { string name = one.Name; made.Add(Does(name, "Página", "", () => Open(name))); }
        var acts = new[] {
            Does("Limpiar ahora", "Inicio", "liberar espacio basura temporales cache clean junk", CleanNow),
            Does("Qué limpiaría", "Inicio", "previa preview", ShowAutoPreview),
            Does("Limpieza a fondo", "Limpieza", "disco c lleno liberar espacio controladores viejos go deep clean", () => { Open("Limpieza"); FindDeep(); }),
            Does("Registro de limpiezas", "Historial", "log borrado", ShowLog),
            Does("Qué creció en el disco", "Historial", "lleno espacio carpetas growth", ShowGrowth),
            Does("Archivos grandes de todas las unidades", "Disco", "pesados ocupan big large files", () => { Open("Disco"); FindBigFiles(); }),
            Does("Salud de los discos", "Disco", "smart ssd desgaste health", () => { Open("Disco"); ShowDiskHealth(); }),
            Does("Espacio que guarda Windows", "Disco", "restauracion hibernacion windows.old compresion", () => { Open("Disco"); ShowWindowsSpace(); }),
            Does("Vaciar la Papelera", "Disco", "recycle bin basura", () => Open("Disco")),
            Does("Fotos parecidas", "Sugerencias", "imagenes repetidas duplicadas photos", () => { Open("Sugerencias"); FindTwins(false); }),
            Does("Videos repetidos", "Sugerencias", "duplicados", () => { Open("Sugerencias"); FindTwins(true); }),
            Does("Actualizar programas", "Aplicaciones", "winget versiones update upgrade", () => { Open("Aplicaciones"); FindUpgrades(); }),
            Does("Quitar apps que vienen con Windows", "Optimizar", "bloatware preinstaladas", ShowBundled),
            Does("Aplicar los ajustes recomendados", "Optimizar", "optimizar windows todo junto mejorar rapido", UseAdvised),
            Does("Escalonar solo el arranque", "Arranque", "inicio lento programas pesados abrir despues prender", ShowPace),
            Does("Qué me conviene activar", "Inicio", "consejos recomendaciones funciones para esta pc segun uso", ShowAdvice),
            Does("Quitar procesos", "Optimizar", "segundo plano fondo cerrar", ShowRemovable),
            Does("Volver a activar programas", "Optimizar", "restaurar procesos", ShowOff),
            Does("Qué trabaja de fondo", "Optimizar", "procesos cpu administrador de tareas", ShowProcesses),
            Does("Qué usa la memoria", "Optimizar", "ram lenta", ShowMemory),
            Does("Optimizar discos", "Optimizar", "desfragmentar trim ssd hdd disco rigido", ShowDriveOptimize),
            Does("Defender y actualizaciones de Windows", "Optimizar", "antivirus seguridad windows update", ShowSecurity),
            Does("Excluir una carpeta de Defender", "Optimizar", "antivirus exclusion", ExcludeFolder),
            Does("Preparar Windows para jugar", "Juegos", "fps rendimiento modo juego", PrepareGames),
            Does("Métricas en pantalla", "Juegos", "fps temperatura overlay panel", ShowPanelDialog),
            Does("¿Mi PC corre este juego?", "Juegos", "requisitos steam", CheckGame),
            Does("Ping por región", "Juegos", "lag latencia servidores", TestRegions),
            Does("Cerrar programas al jugar", "Juegos", "", ShowGameClose),
            Does("Juegos quitados", "Juegos", "recuperar volver mostrar ocultos lista hidden", ShowHiddenGames),
            Does("Probar la conexión a internet", "Diagnóstico", "wifi lenta dns cortes velocidad", () => { OpenDiagRow("internet"); TestNet(); }),
            Does("Copia de tus carpetas", "Diagnóstico", "backup respaldo seguridad", () => { Open("Diagnóstico"); ShowCopies(); }),
            Does("Volver todo como estaba", "Diagnóstico", "deshacer restaurar undo", RestoreAll),
            Does("Informe para pedir ayuda", "Diagnóstico", "reporte soporte", () => { Open("Diagnóstico"); SaveReport(); }),
            Does("Conectar los ventiladores del gabinete", "Rendimiento", "tutorial modulo hub placa madre cables fan argb", () => { Open("Rendimiento"); ShowFanGuide(0); }),
            Does("Cambiar la velocidad de los ventiladores", "Rendimiento", "fan rpm rapida lenta silenciosa maxima automatica curva control bios", () => { Open("Rendimiento"); PickPart("vent"); }),
            Does("Ventiladores y refrigeración del procesador", "Rendimiento", "fan cooler rpm vueltas bomba liquida watercooler temperatura cooling pump", () => { Open("Rendimiento"); PickPart("vent"); }),
            Does("Uso en vivo del procesador, la placa y la memoria", "Rendimiento", "cpu gpu ram red disco grafico temperatura monitor task manager performance", null),
            Does("Compartir lo que ganó mi PC", "Historial", "imagen resultados", ShowShare),
            Does("Por qué ese puntaje", "Inicio", "estado numero score", ShowScore),
            Does("Novedades de esta versión", "Ajustes", "changelog version", () => ShowNews("")) };
        foreach (Tool one in Tools()) { string id = one.Id; made.Add(Does(one.Name, "Herramientas", one.Words, () => OpenTool(id))); }
        foreach (SearchEntry one in acts) { if (one.Do == null) { string where = one.Where; one.Do = () => Open(where); } made.Add(one); }
        if (findings != null) foreach (Finding one in findings) { string id = one.Id; made.Add(Does(one.Name, "Diagnóstico", one.Result, () => OpenDiagRow(id))); }
        if (tweaks != null) foreach (TweakState one in tweaks) { string id = one.Id; made.Add(Does(one.Name, "Ajuste de Windows", one.What, () => OpenTweak(id))); }
        if (apps != null) foreach (AppInfo one in apps) { AppInfo app = one; made.Add(Does(app.Name, "Aplicaciones", app.Publisher, () => OpenAppRow(app))); }
        if (starts != null) foreach (StartupEntry one in starts) { string name = one.Name; made.Add(Does(name, "Arranque", "", () => OpenStartRow(name))); }
        foreach (string name in setWords.Keys) { string id = name; made.Add(Does(setWords[id], "Ajustes", "", () => OpenSetting(id))); }
        return made;
    }

    private static void SelectRow(ModernList list, Predicate<object> match)
    {
        foreach (ListViewItem one in list.Items) { if (!match(one.Tag)) continue; list.SelectedItems.Clear(); one.Selected = true; one.Focused = true; one.EnsureVisible(); list.Focus(); return; }
    }
    private void OpenAppRow(AppInfo app) { Open("Aplicaciones"); appSection = app.Kind; if (appSearch.Text.Length > 0) appSearch.Text = ""; else FillApps(); SelectRow(appList, tag => ((AppInfo)tag).Id == app.Id); }
    private void OpenStartRow(string name) { Open("Arranque"); SelectRow(startList, tag => ((StartupEntry)tag).Name == name); }

    private void ShowSearch(string text)
    {
        if (searching) return; searching = true; SearchEntry chosen = null; bool go = false;
        try
        {
            List<SearchEntry> index = SearchIndex(); var box = new TextBox { Font = Font_("Body"), Text = text, AccessibleName = Idioma.T("Buscar"), BorderStyle = BorderStyle.None, Dock = DockStyle.Fill };
            ModernList list = List_(new[] { "Qué", "Dónde" }, new[] { 380, 180 }, -1, 0, 10, 600); list.HeaderStyle = ColumnHeaderStyle.None; list.MultiSelect = false; list.HideSelection = false; list.EmptyText = "No encontré nada con esas palabras.";
            var field = new CardPanel { Radius = S(6), Tag = "field", Padding = Pad(10, 8, 10, 8), Size = new Size(S(600), S(38)) }; field.Controls.Add(box); list.Location = new Point(0, S(50));
            Panel holder = Maker.Box(DockStyle.None, 0, ""); holder.Size = new Size(S(600), list.Bottom); holder.Controls.AddRange(new Control[] { field, list });
            Action fill = () =>
            {
                chosen = null; list.BeginUpdate(); list.Items.Clear();
                foreach (SearchEntry one in Finder.Find(index, box.Text)) { var row = new ListViewItem(one.Name) { Tag = one, UseItemStyleForSubItems = false, ForeColor = (Color)colors["Ink"] }; row.SubItems.Add(one.Where).ForeColor = (Color)colors["Muted"]; list.Items.Add(row); }
                list.EndUpdate(); list.FitColumns(); if (list.Items.Count > 0) { chosen = (SearchEntry)list.Items[0].Tag; list.Items[0].Selected = true; }
            };
            box.HandleCreated += delegate { WindowAppearance.SetCue(box.Handle, Idioma.T("Una función, un ajuste o un programa")); box.BeginInvoke(new Action(() => { box.Focus(); box.SelectionStart = 999; })); };
            box.TextChanged += delegate { fill(); };
            // Las flechas mueven la lista sin salir de la caja.
            box.KeyDown += delegate(object sender, KeyEventArgs e)
            {
                int step = e.KeyCode == Keys.Down ? 1 : e.KeyCode == Keys.Up ? -1 : 0; if (step == 0 || list.Items.Count == 0) return; e.SuppressKeyPress = true;
                int at = Math.Max(0, Math.Min(list.Items.Count - 1, (list.SelectedIndices.Count > 0 ? list.SelectedIndices[0] : 0) + step)); list.Items[at].Selected = true; list.EnsureVisible(at);
            };
            list.SelectedIndexChanged += delegate { if (list.SelectedItems.Count > 0) chosen = (SearchEntry)list.SelectedItems[0].Tag; };
            list.DoubleClick += delegate { if (list.SelectedItems.Count > 0) list.FindForm().DialogResult = DialogResult.OK; };
            fill(); go = Ask("Buscar en NitroSweep", "Escribí qué querés hacer o encontrar.", "Ir", "Cerrar", holder, 648);
        }
        finally { searching = false; }
        if (go && chosen != null) chosen.Do();
    }

    // ---- Resultado para compartir

    private void ShowShare()
    {
        List<Gain> some = Gain.Read(folder);
        if (some.Count == 0) { Ask("Todavía no hay nada para mostrar", "Cuando limpie al menos 100 MB, mida que Windows prende más rápido o que un juego ganó FPS, armo la imagen con esos números.", "Entendido", "", null, 468); return; }
        using (Bitmap image = ResultCard.Render(Idioma.T("Lo que ganó mi PC"), some.ConvertAll(one => one.Number).ToArray(), some.ConvertAll(one => Idioma.T(one.Text)).ToArray(), Idioma.T("Gratis para Windows 10 y 11  ·  nitrosweep.github.io")))
        {
            Panel panel = Maker.Box(DockStyle.None, 0, ""); panel.Size = new Size(S(600), S(362)); var picture = new PictureBox { SizeMode = PictureBoxSizeMode.Zoom, Image = image, Size = new Size(S(600), S(315)), AccessibleName = Idioma.T("Vista previa de la imagen") };
            ModernButton save = Button_("Guardar como…", 0xE74E, () => SaveShare(image, panel), 0); save.Location = new Point(0, S(326)); panel.Controls.AddRange(new Control[] { picture, save });
            if (!Ask("Compartir el resultado", "Son números que medí en esta PC. No lleva tu nombre ni nada tuyo, y no la mando a ningún lado: la compartís vos.", "Copiar imagen", "Cerrar", panel, 648)) return;
            try { Clipboard.SetImage(image); statusText.Text = "Copié la imagen: pegala en WhatsApp, Discord o donde quieras."; } catch (Exception) { statusText.Text = "No pude copiar la imagen. Probá de nuevo."; }
        }
    }
    private void SaveShare(Bitmap image, Control on)
    {
        using (var pick = new SaveFileDialog { Filter = Idioma.T("Imagen PNG (*.png)|*.png"), FileName = "NitroSweep.png", InitialDirectory = Environment.GetFolderPath(Environment.SpecialFolder.MyPictures) })
        {
            if (pick.ShowDialog(on.FindForm()) != DialogResult.OK) return;
            try { image.Save(pick.FileName, System.Drawing.Imaging.ImageFormat.Png); statusText.Text = "Guardé la imagen en " + pick.FileName + "."; } catch (Exception) { statusText.Text = "No pude guardar la imagen ahí."; }
        }
    }
}
