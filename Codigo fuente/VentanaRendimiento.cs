using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Windows.Forms;

// La página Rendimiento de la ventana en C#: cómo trabaja la PC ahora, los ventiladores, la guía para conectarlos y los programas con límite. Mismos textos que la versión completa.
public sealed partial class MainWindow
{
    private static readonly string[] perfIds = { "cpu", "ram", "gpu", "disco", "red", "vent" }, perfNames = { "Procesador", "Memoria", "Video", "Disco", "Red", "Ventiladores" }; private static readonly int[] perfGlyphs = { 0xEEA1, 0xEEA0, 0xE7F4, 0xEDA2, 0xE774, 0 };
    private readonly Dictionary<string, PerfTile> perfTiles = new Dictionary<string, PerfTile>(); private PerfScene perfScene; private PerfChart perfChart; private PerfFans perfFans, perfCoolers; private PerfRows perfRows; private PerfHealth perfHealth; private CardPanel perfUse; private Panel perfMain, perfRoom, perfLiquid; private TextLabel perfUseTitle; private ModernCheck liquidCheck; private ModernButton perfLimit, perfReader, perfSpeed, perfGuide;
    private readonly Dictionary<Control, bool> perfAsked = new Dictionary<Control, bool>(); private string perfPart = "cpu", cardName = "", processorName = ""; private int perfSeen = -1, sticks; private PerfMonitor perf; private readonly System.Windows.Forms.Timer perfTimer = new System.Windows.Forms.Timer { Interval = 250 }, fanTimer = new System.Windows.Forms.Timer { Interval = 5000 }, limitTimer = new System.Windows.Forms.Timer { Interval = 55000 };
    private List<PcFan> fanFound = new List<PcFan>(); private DateTime? fanSent; private bool? fanPlaying; private Process readerSetup; private readonly Dictionary<string, uint> limitHeld = new Dictionary<string, uint>(); private bool perfClosing;

    // Cada pieza tiene su color, siempre el mismo. Se distinguen entre vecinos también con daltonismo.
    private Hashtable Hues()
    {
        string[] light = { "#0A8F82", "#7A4FD8", "#D6409F", "#B36B00", "#2478D0", "#5C8A14" }, night = { "#14A896", "#8F6BEB", "#D9519F", "#C27F1A", "#3987E5", "#74A82E" }; var made = new Hashtable(StringComparer.OrdinalIgnoreCase); for (int i = 0; i < perfIds.Length; i++) made[perfIds[i]] = C(dark ? night[i] : light[i]); return made;
    }

    // ---- Armado

    private T Meter_<T>(T made, string font, string value) where T : Control
    {
        made.Font = Font_(font); foreach (string[] one in new[] { new[] { "ValueFont", value }, new[] { "SmallFont", "Small" }, new[] { "StrongFont", "Strong" } }) { FieldInfo field = typeof(T).GetField(one[0]); if (field != null) field.SetValue(made, Font_(one[1])); } typeof(T).GetField("Zoom").SetValue(made, (float)scale); return made;
    }
    private void BuildPerf()
    {
        PageInfo info = Array.Find(all, p => p.Name == "Rendimiento"); PageHeader top = Header_(info); top.Subtitle.Text = "Cómo está trabajando tu PC en este momento. Tocá una pieza para verla en detalle.";
        ModernButton boost = MenuButton("Aligerar", 0xE945, 0, "Aligerar la PC ahora", new Action(() => Lighten(false)), "Preparar para jugar", new Action(() => Lighten(true)), "Qué trabaja de fondo", new Action(ShowProcesses), "Qué usa la memoria", new Action(ShowMemory)), test = Button_("Prueba de velocidad", 0xEC4A, () => OpenTool("velocidad"), 8), show = Button_("Verlo mientras juego", 0xE7FC, ShowPanelDialog, 8);
        tips.SetToolTip(show, "Muestra FPS, temperatura y uso arriba del juego"); tips.SetToolTip(boost, "Duerme lo que no usás, recupera memoria y te muestra la diferencia"); top.Actions.Controls.AddRange(new Control[] { boost, test, show });

        var tiles = new TableLayoutPanel { Dock = DockStyle.Top, Height = S(106), Tag = "page", ColumnCount = perfIds.Length, RowCount = 1 }; tiles.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        for (int i = 0; i < perfIds.Length; i++)
        {
            string id = perfIds[i]; PerfTile tile = Meter_(new PerfTile { Name = id, Text = Idioma.T(perfNames[i]), Glyph = perfGlyphs[i] == 0 ? "ventilador" : ((char)perfGlyphs[i]).ToString(), Order = i, GlyphFont = Font_("Icon"), Dock = DockStyle.Fill, Chosen = id == perfPart, Margin = Pad(0, 0, i < perfIds.Length - 1 ? 10 : 0, 0) }, "Section", "Value");
            if (id == "red") tile.Unit = "red"; else if (id == "vent") tile.Unit = "rpm"; tile.Click += delegate { PickPart(id); }; tiles.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100f / perfIds.Length)); tiles.Controls.Add(tile, i, 0); perfTiles[id] = tile;
        }

        CardPanel card = Maker.Card(18, ""); card.Dock = DockStyle.Fill; card.Padding = Pad(14, 14, 20, 10); perfScene = Meter_(new PerfScene { Dock = DockStyle.Left, Width = S(210) }, "Section", "Hero"); perfFans = Meter_(new PerfFans { Dock = DockStyle.Fill, Visible = false, EmptyText = Idioma.T("Midiendo…") }, "Body", "Value");
        perfChart = Meter_(new PerfChart { Dock = DockStyle.Fill, EmptyText = Idioma.T("Midiendo…"), HeadingFont = Font_("Section") }, "Body", "Value"); Panel space = Maker.Box(DockStyle.Left, 0, ""); space.Width = S(18); perfMain = Maker.Box(DockStyle.Fill, 0, ""); Maker.Stack(perfMain, new Control[] { perfScene, space, perfChart }); Maker.Stack(card, new Control[] { perfMain, perfFans });

        perfUse = Maker.Card(16, ""); perfUse.Dock = DockStyle.Bottom; perfUse.Height = S(196); perfUse.Padding = Pad(18, 10, 18, 6); Panel head = Maker.Box(DockStyle.Top, 38, ""); perfUseTitle = Maker.Label("", Font_("Strong"), "", false); perfUseTitle.Dock = DockStyle.Fill; perfUseTitle.TextAlign = ContentAlignment.MiddleLeft; perfUseTitle.AutoEllipsis = true;
        // Con los ventiladores: el lector de la placa madre, que se instala una vez, y qué refrigeración tiene.
        perfLimit = Button_("Limitar un programa", 0xE74B, ShowProgramLimits, 0); perfReader = Main_("Ver los de la placa madre", 0xE896, () => InstallReader(false)); perfSpeed = Main_("Cambiar velocidad", 0xEC4A, ShowFanSpeed); perfGuide = Button_("Conectar ventiladores", 0xE946, () => ShowFanGuide(0), 0); foreach (ModernButton one in new[] { perfLimit, perfReader, perfSpeed, perfGuide }) one.Dock = DockStyle.Right; perfReader.Visible = perfSpeed.Visible = perfGuide.Visible = false;
        liquidCheck = Check_("Tengo refrigeración líquida", "Body", On("RefriLiquida"), on => { Put("RefriLiquida", on); UpdatePerf(false, false); }); perfLiquid = Maker.Box(DockStyle.Right, 0, ""); perfLiquid.Width = liquidCheck.PreferredSize.Width + S(14); perfLiquid.Visible = false; liquidCheck.Location = new Point(S(4), S(9)); perfLiquid.Controls.Add(liquidCheck);
        Panel gap = Maker.Box(DockStyle.Right, 0, ""); gap.Width = S(8); Maker.Stack(head, new Control[] { perfLimit, perfSpeed, gap, perfReader, perfGuide, perfLiquid, perfUseTitle });
        perfRows = Meter_(new PerfRows { Dock = DockStyle.Fill }, "Body", ""); perfRows.SmallFont = Font_("Strong"); perfHealth = Meter_(new PerfHealth { Dock = DockStyle.Fill, Visible = false, TitleFont = Font_("Section") }, "Body", "");
        // Los ventiladores girando, a la vista en todas las piezas. Al tocarlos se abre el detalle.
        perfCoolers = Meter_(new PerfFans { Dock = DockStyle.Right, Width = S(400), Visible = false, Cursor = Cursors.Hand }, "Body", "Value"); perfCoolers.Click += delegate { PickPart("vent"); }; tips.SetToolTip(perfCoolers, "Tus ventiladores ahora. Tocá para ver el detalle y cambiar la velocidad."); perfRoom = Maker.Box(DockStyle.Right, 24, ""); perfRoom.Width = S(24); perfRoom.Visible = false;
        Maker.Stack(perfUse, new Control[] { head, perfCoolers, perfRoom, perfRows, perfHealth }); Maker.Stack(info.Body, new Control[] { top.Panel, tiles, Maker.Box(DockStyle.Top, 12, ""), Maker.Box(DockStyle.Bottom, 8, ""), perfUse, Maker.Box(DockStyle.Bottom, 12, ""), card }); PageScroll(info.Body, 226); PerfShape();
        info.Body.VisibleChanged += delegate { if (info.Body.Visible && perf != null) perfTimer.Start(); };
    }
    private void PerfShape()
    {
        if (perfScene == null) return; bool narrow = host.ClientSize.Width - host.Padding.Horizontal < S(650); perfScene.Width = S(narrow ? 150 : 210); perfGuide.Compact = narrow; tips.SetToolTip(perfGuide, narrow ? "Conectar ventiladores" : ""); PerfSpace();
    }
    // La refrigeración ocupa menos que los programas: lo que sobra es para los ventiladores.
    private void PerfSpace()
    {
        int tall = S(perfPart != "vent" ? 196 : perfScene.Width < S(200) ? 172 : 136); if (perfUse.Height != tall) perfUse.Height = tall; perfCoolers.Width = Convert.ToInt32(perfUse.Width * (perfCoolers.Count > 1 ? 0.44 : 0.24));
    }
    // Los ventiladores usan las mismas dos tarjetas que las demás piezas, con otro contenido.
    private void PerfView()
    {
        bool fans = perfPart == "vent", reader = Reads(), side = !fans && perfCoolers.Count > 0 && perfUse.Width >= S(620); Action<Control, bool> put = (control, on) => { bool was; if (perfAsked.TryGetValue(control, out was) && was == on) return; perfAsked[control] = on; Maker.Show(control, on); };
        // Visible dice que no si la página está oculta: se compara con lo último que se pidió.
        put(perfMain, !fans); put(perfFans, fans); put(perfCoolers, side); put(perfRoom, side); put(perfRows, !fans); put(perfHealth, fans); put(perfLimit, perfPart != "red" && !fans); put(perfReader, fans && !reader); put(perfGuide, fans); put(perfSpeed, fans && reader); put(perfLiquid, fans && reader); PerfSpace();
    }
    private bool Reads() { return Assembly.GetEntryAssembly() == null || perf == null || perf.Count == 0 || perf.Reader; }

    // ---- Medir

    private void StartPerf()
    {
        perfTimer.Tick += delegate { WatchPerf(); }; fanTimer.Tick += delegate { try { FanTick(); } catch (Exception) { } }; limitTimer.Tick += delegate { LimitTick(); }; SetFanTimer(); LimitTick();
    }
    // Al cerrar del todo: lo frenado se suelta y los ventiladores que se prestaron al juego vuelven a lo suyo.
    private void EndPerf()
    {
        perfClosing = true; perfTimer.Stop(); fanTimer.Stop(); limitTimer.Stop(); try { ProgramLimits.Sync(new List<Hashtable>(), limitHeld, 0); if (FanPlan.NeedsGame(settings)) { fanSent = null; SyncFans(); } } catch (Exception) { } if (perf != null) { perf.Dispose(); perf = null; }
    }
    private void ShowPerf()
    {
        if (perf == null)
        {
            perf = new PerfMonitor { Focus = perfPart }; try { using (Microsoft.Win32.RegistryKey key = Microsoft.Win32.Registry.LocalMachine.OpenSubKey(@"HARDWARE\DESCRIPTION\System\CentralProcessor\0")) processorName = ((key == null ? null : key.GetValue("ProcessorNameString") as string) ?? "").Trim(); } catch (Exception) { }
            Quiet("piezas", Hardware.Read, made => { cardName = made.Card; sticks = made.Modules; if (perf != null) UpdatePerf(false, false); });
        }
        perfTimer.Start(); WatchPerf();
    }
    // Mide aparte y solo con la página a la vista: al irse, al minimizar o en la bandeja no gasta nada.
    private void WatchPerf()
    {
        if (perf == null || perfScene == null) { perfTimer.Stop(); return; } bool shown = Visible && page != null && page.Name == "Rendimiento", awake = shown && WindowState != FormWindowState.Minimized; perfScene.Spinning = perfFans.Spinning = perfCoolers.Spinning = awake;
        if (awake) { perf.Start(); int count = perf.Count; if (count != perfSeen) { perfSeen = count; UpdatePerf(true, false); } return; }
        // Minimizada, el reloj queda para notar cuándo vuelve.
        perf.Stop(); if (!shown) perfTimer.Stop();
    }
    private void PickPart(string id)
    {
        if (perfPart == id) return; perfPart = id; if (perf != null) perf.Focus = id; if (perfScene == null) return; foreach (PerfTile one in perfTiles.Values) one.Chosen = one.Name == id; foreach (Control one in new Control[] { perfScene, perfChart, perfRows }) Painter.Paint(one, colors, dark, Hues(), perfPart); PerfView(); UpdatePerf(false, true);
    }
    private static double Most(double[] some) { return some.Length == 0 ? 0 : some.Max(); }

    // Los datos sueltos de cada pieza. Lo que la PC no informa no figura.
    private List<string[]> Facts(string id, Dictionary<string, double> data)
    {
        var made = new List<string[]>(); Action<string, string> add = (name, text) => made.Add(new[] { name, text }); Func<string, double> of = name => { double value; return data.TryGetValue(name, out value) ? value : 0; }; Func<string, string> peak = name => Most(perf.Series(name)).ToString("0") + " %";
        if (id == "cpu") { if (of("cpu-mhz") != 0) add("Velocidad", (of("cpu-mhz") / 1000).ToString("0.0") + " GHz"); if (of("cpu-temp") != 0) add("Temperatura", of("cpu-temp").ToString("0") + " °C"); add("Hilos", Environment.ProcessorCount.ToString()); add("Lo más alto", peak("cpu-uso")); }
        else if (id == "ram") { double total = of("ram-total"), used = of("ram-gb"); if (total != 0) { add("En uso", used.ToString("0.0") + " GB"); add("Libre", (total - used).ToString("0.0") + " GB"); add("Total", total.ToString("0.0") + " GB"); } add("Lo más alto", peak("ram-uso")); }
        else if (id == "gpu") { if (of("gpu-temp") != 0) add("Temperatura", of("gpu-temp").ToString("0") + " °C"); if (of("gpu-mhz") != 0) add("Velocidad", of("gpu-mhz").ToString("0") + " MHz"); if (of("gpu-mem") != 0) add("Memoria de video", of("gpu-mem").ToString("0.0") + " GB"); if (of("gpu-watts") != 0) add("Consumo", of("gpu-watts").ToString("0") + " W"); else add("Lo más alto", peak("gpu-uso")); }
        else if (id == "disco") { add("Lee", PerfMonitor.Bytes(of("disco-lee"))); add("Escribe", PerfMonitor.Bytes(of("disco-escribe"))); string root = Path.GetPathRoot(Environment.SystemDirectory); try { add("Libre en " + root.TrimEnd('\\'), Data.Size(new DriveInfo(root).AvailableFreeSpace)); } catch (Exception) { } add("Lo más alto", peak("disco-uso")); }
        else if (id == "red") { add("Descarga", PerfMonitor.Bits(of("red-baja"))); add("Subida", PerfMonitor.Bits(of("red-sube"))); add("Lo más alto", PerfMonitor.Bits(Most(perf.Series("red-baja")))); } return made;
    }

    // fresh: llegó una lectura nueva. switched: se eligió otra pieza.
    private void UpdatePerf(bool fresh, bool switched)
    {
        if (perf == null || perfScene == null) return; string id = perfPart; Dictionary<string, double> data = perf.Last; PcFan[] wheels = perf.Fans; bool percent = !data.ContainsKey("vent-rpm") && data.ContainsKey("vent-por"); double value;
        Func<string, string> key = part => part == "red" ? "red-baja" : part != "vent" ? part + "-uso" : percent ? "vent-por" : "vent-rpm"; Func<string, double> now = part => { double found; return data.TryGetValue(key(part), out found) ? found : -1; };
        // Sin las vueltas, el porcentaje.
        perfTiles["vent"].Unit = percent ? "%" : "rpm"; double fanTop = percent ? 100 : Math.Max(1000, Math.Ceiling(Most(perf.Series("vent-rpm")) / 500 + 0.4) * 500), netTop = PerfMonitor.Ceiling(perf.Series("red-baja"), perf.Series("red-sube"));
        foreach (string part in perfIds) perfTiles[part].Show(perf.Series(key(part)), part == "red" ? netTop : part == "vent" ? fanTop : 100, now(part), fresh);
        // Hasta cuatro, primero los que giran: todos, en el detalle.
        perfCoolers.SetFans(wheels.Where(one => one.Spinning).Concat(wheels.Where(one => !one.Spinning)).Take(4).ToArray()); PerfView(); if (id == "vent") { perfUseTitle.Text = perfGuide.Compact ? "" : "Refrigeración del procesador"; UpdateFans(wheels); return; }

        value = now(id); bool measured = data.Count > 0; double top = id == "red" ? netTop : 100, share = 100 * value / top;
        // La red al tope de su gráfico no es un problema: ese tope se acomoda solo. Una placa de video a pleno mientras jugás es lo esperado: tampoco se marca.
        bool tight = id != "red" && id != "gpu" && share >= 90; string word = value < 0 ? (measured ? "Sin datos" : "Midiendo…") : tight ? (id == "ram" ? "Casi llena" : "Al límite") : id == "red" ? (value >= 12500 ? "Bajando" : "Tranquila") : id == "ram" ? (share >= 70 ? "Bastante llena" : "Con lugar de sobra") : share >= 90 ? "A pleno" : share >= 60 ? "Trabajando mucho" : share >= 25 ? "Trabajando" : "Con lugar de sobra", unit = id == "red" ? "red" : "%";
        double[] load = id == "cpu" ? perf.Cores : new double[0]; perfScene.Show(id, share, value, unit, Idioma.T(word), tight, load, switched); List<string[]> facts = measured ? Facts(id, data) : new List<string[]>();
        string about = id == "cpu" ? processorName : id == "gpu" ? cardName : id == "red" ? perf.Network : id == "disco" ? "El disco que más trabaja" : sticks > 1 ? sticks + " módulos" : sticks == 1 ? "1 módulo" : ""; perfChart.EmptyText = Idioma.T(measured && value < 0 ? "Esta PC no informa este dato." : "Midiendo…");
        perfChart.SetTexts(Idioma.T(id == "gpu" ? "Placa de video" : perfNames[Array.IndexOf(perfIds, id)]), Idioma.T(about), facts.ConvertAll(one => Idioma.T(one[0])).ToArray(), facts.ConvertAll(one => one[1]).ToArray()); perfChart.Show(perf.Series(key(id)), id == "red" ? perf.Series("red-sube") : new double[0], top, unit, load, fresh, switched);

        perfUseTitle.Text = id == "cpu" ? "Lo que más usa el procesador" : id == "ram" ? "Lo que más memoria ocupa" : id == "gpu" ? "Lo que más usa la placa de video" : id == "disco" ? "Lo que más lee y escribe" : "Programas que usan la red";
        perfRows.EmptyText = Idioma.T(id == "red" ? "Windows no dice cuánto usa cada programa sin permisos de administrador." : !measured || switched ? "Midiendo…" : "Ningún programa lo está usando."); PerfProgram[] some = id == "red" ? new PerfProgram[0] : perf.Top(id, 5); double ram; data.TryGetValue("ram-total", out ram);
        // Las barras se comparan con el que más usa, pero con un piso: un 1 % no tiene que llenar la barra.
        double most = Math.Max(id == "ram" ? Math.Max(1, ram) * 1073741824 / 6 : id == "disco" ? 5 * 1048576 : 20, Most(Array.ConvertAll(some, one => PerfMonitor.Value(one, id))));
        perfRows.SetRows(Array.ConvertAll(some, one => one.Title), Array.ConvertAll(some, one => { double used = PerfMonitor.Value(one, id); return id == "ram" ? Data.Size((long)used) : id == "disco" ? PerfMonitor.Bytes(used) : used.ToString("0.0") + " %"; }), Array.ConvertAll(some, one => PerfMonitor.Value(one, id) / most), !switched);
    }

    // ---- Los ventiladores

    private void UpdateFans(PcFan[] some)
    {
        bool liquid = liquidCheck.Checked;
        // El conector del procesador, con refrigeración líquida, es el de la bomba.
        if (liquid) foreach (PcFan one in some) if (one.Cooler && one.Name == Idioma.T("Procesador")) one.Name = Idioma.T("Bomba del procesador"); perfFans.EmptyText = Idioma.T(perf.Count > 0 ? "Esta PC no informa sus ventiladores." : "Midiendo…"); fanFound = some.Where(one => one.Knob != null).ToList(); perfFans.SetFans(some); SyncFans();
        string[] words = FanPlan.Say(perf.CoolingState, perf.CoolingHeat, perf.CoolingLoad, perf.CoolingRpm, liquid, perf.Reader, Array.FindAll(some, one => one.Board && one.Rpm > 0)); perfHealth.Show(perf.CoolingState, Idioma.T(words[0]), Idioma.T(words[1]));
    }

    // Paso a paso para conectar los ventiladores del gabinete. Los dibujos son de FanGuide, en Ayudantes.cs: uno por paso.
    private static readonly string[][] fanSteps = {
        new[] { "Así queda todo", "Los ventiladores del gabinete van al módulo. Del módulo salen dos cables: uno a la fuente, que le da corriente, y otro a la placa madre, que maneja la velocidad.", "Si tu gabinete no trae módulo, enchufá cada ventilador a la placa madre: mirá el paso 5." },
        new[] { "Apagá y desenchufá", "Apagá la PC, poné la llave de la fuente en O y sacá el cable de la pared. Después apretá el botón de encendido unos segundos, para que se descargue.", "Tocá una parte de metal del gabinete antes de agarrar los cables: descarga la electricidad estática." },
        new[] { "Los ventiladores, al módulo", "El módulo suele estar atrás, del otro lado de la placa madre. Enchufá ahí cada ventilador. La guía del enchufe entra de un solo lado: no hagas fuerza.", "Usá solo el módulo que vino con tu gabinete. Si el enchufe es de otra forma, es propio de esa marca." },
        new[] { "Corriente para el módulo", "Buscá en la fuente un cable SATA de corriente, chato y ancho, y conectalo al módulo. Algunos usan uno de 4 patas grandes, llamado Molex.", "Si tu módulo no tiene esta entrada, se alimenta de la placa madre. Fijate en su manual cuántos ventiladores soporta." },
        new[] { "El módulo, a la placa madre", "Llevá el cable de 4 agujeros del módulo a un conector que diga SYS_FAN o CHA_FAN. El nombre está impreso al lado. Uno de 3 agujeros también entra, siguiendo la guía.", "No uses CPU_FAN: es para el ventilador o la bomba del procesador." },
        new[] { "Las luces van aparte", "Si tienen luces, llevan otro cable. El de 3 pines va al conector de 5V, que suele decir ARGB, ADD_GEN o JRAINBOW.", "Nunca lo enchufes en el de 12V, de 4 pines: puede quemar las luces para siempre." },
        new[] { "Prendé y miralo acá", "Cerrá el gabinete, enchufá la PC y prendela. Abrí Rendimiento, «Ventiladores»: el nuevo aparece solo.", "Con un módulo es normal ver uno solo por todos: la mayoría informa las vueltas de uno. Si gira y no aparece, tu módulo no informa la velocidad." } };
    private void ShowFanGuide(int first)
    {
        Panel panel = Maker.Box(DockStyle.None, 0, ""); panel.Size = new Size(S(752), S(330)); var draw = new FanGuide { Zoom = (float)scale, SmallFont = Font_("Small"), StrongFont = Font_("Strong") }; draw.SetBounds(0, 0, S(448), S(330)); int y = 4;
        TextLabel count = Maker.Label("", Font_("Small"), "muted", true), title = Maker.Label("", Font_("Section"), "", true), text = Maker.Label("", Font_("Body"), "", true), care = Maker.Label("", Font_("Body"), "warn", true); foreach (TextLabel one in new[] { count, title, text, care }) { one.MaximumSize = new Size(S(284), 0); one.Location = new Point(S(468), S(y)); y += 22; }
        ModernButton before = null, next = null; Action<int> go = step =>
        {
            draw.Step = step; step = draw.Step; string[] words = fanSteps[step]; count.Text = "Paso " + (step + 1) + " de " + fanSteps.Length; title.Text = words[0]; text.Text = words[1]; care.Text = words[2]; draw.AccessibleName = Idioma.T(words[0]) + ". " + Idioma.T(words[1]);
            text.Top = title.Bottom + S(10); care.Top = text.Bottom + S(14); before.Enabled = step > 0; next.Enabled = step < fanSteps.Length - 1;
        };
        before = Button_("Anterior", 0, () => go(draw.Step - 1), 0); before.Location = new Point(S(468), S(292)); next = Main_("Siguiente", 0, () => go(draw.Step + 1)); next.Glyph = ""; next.Size = next.GetPreferredSize(Size.Empty); next.Location = new Point(before.Right + S(8), S(292)); panel.Controls.AddRange(new Control[] { draw, count, title, text, care, before, next }); go(first);
        Ask("Conectar los ventiladores del gabinete", "Si tu gabinete trae ventiladores que no aparecen acá, puede que falte conectarlos a la placa madre.", "Cerrar", "", panel, 800);
    }

    // Instala el servicio que lee la placa madre (Launcher.cs, --sensores). Windows pide permiso una sola vez.
    private void InstallReader(bool newer)
    {
        if (readerSetup != null) return; string text = newer ? "El lector que tenés instalado solo mira los ventiladores. El nuevo también puede cambiarles la velocidad, con un mínimo seguro y a pleno si algo se calienta." : "Para leer los ventiladores y la temperatura del procesador hace falta un controlador de Windows. Instalo PawnIO, que es libre y está firmado, y un lector chico basado en LibreHardwareMonitor.\n\nTrabaja mientras mirás esta página. Si elegís una velocidad para tus ventiladores, queda trabajando y arranca con Windows para mantenerla.\n\nSe quita desde Aplicaciones instaladas de Windows: «NitroSweep - lector de ventiladores».";
        if (!Ask(newer ? "Actualizar el lector de ventiladores" : "Ver los ventiladores de la placa madre", text, newer ? "Actualizar" : "Instalar", "Ahora no", null, 520)) return; Assembly app = Assembly.GetEntryAssembly();
        try { if (app == null) throw new InvalidOperationException(); readerSetup = Process.Start(new ProcessStartInfo(app.Location, "--sensores") { Verb = "runas", UseShellExecute = true, WindowStyle = ProcessWindowStyle.Hidden }); } catch (Exception) { } if (readerSetup == null) { statusText.Text = "No diste permiso: sigo mostrando solo los de la placa de video."; return; }
        if (perfReader != null) perfReader.Enabled = false; statusText.Text = "Instalando el lector de ventiladores…"; var check = new System.Windows.Forms.Timer { Interval = 500 }; check.Tick += delegate
        {
            int code = -1; try { if (!readerSetup.HasExited) return; code = readerSetup.ExitCode; } catch (Exception) { } check.Dispose(); readerSetup.Dispose(); readerSetup = null; if (perfReader != null) perfReader.Enabled = true; fanSent = null;
            statusText.Text = code == 0 ? "Listo: en unos segundos aparecen los ventiladores de la placa madre." : "No pude instalar el lector de ventiladores. Probá de nuevo o reiniciá la PC.";
        }; check.Start();
    }

    // La velocidad de los ventiladores. La aplica y la vigila el servicio; acá se elige y se guarda.
    private static readonly string[] speedKeys = { "auto", "p30", "p45", "p60", "p80", "p100", "juego", "propia" }, speedNames = { "Automática: la decide tu PC", "Silenciosa · 30 %", "Lenta · 45 %", "Intermedia · 60 %", "Rápida · 80 %", "Máxima · 100 %", "Rápida solo al jugar", "Personalizada" };
    private sealed class FanPick { public string Key = "", Value = ""; public ModernCombo List; public ModernNumber Number; public TextLabel Name; }
    private FanPick Speed_(Panel on, string key, string name, string choice, double y)
    {
        var made = new FanPick { Key = key, Name = Maker.Label(name, Font_("Body"), "", false), List = Maker.Combo(226, Font_("Body")), Number = new ModernNumber { Maximum = 100, Minimum = 30, Font = Font_("Body"), AccessibleName = Idioma.T(name) + " %" } }; made.Name.AutoEllipsis = true; made.Name.TextAlign = ContentAlignment.MiddleLeft; made.Name.SetBounds(0, S(y), S(176), S(30));
        made.List.Location = new Point(S(184), S(y)); made.List.AccessibleName = Idioma.T(name); foreach (string one in speedNames) made.List.Items.Add(Idioma.T(one)); made.Number.SetBounds(S(420), S(y), S(84), S(29)); int known = string.IsNullOrEmpty(choice) ? 0 : Array.IndexOf(speedKeys, choice), number; made.Number.Value = choice != null && choice.StartsWith("p") && int.TryParse(choice.Substring(1), out number) ? Math.Max(30, Math.Min(100, number)) : 60;
        // Se anota con cada cambio: cuando el aviso se cierra, sus controles ya no están.
        Action read = () => { string pick = speedKeys[Math.Max(0, made.List.SelectedIndex)]; made.Value = pick == "propia" ? "p" + (int)made.Number.Value : pick; }; made.List.SelectedIndex = known >= 0 ? known : speedKeys.Length - 1; read(); made.Number.Visible = known < 0;
        made.List.SelectedIndexChanged += delegate { read(); made.Number.Visible = made.List.Enabled && made.List.SelectedIndex == speedKeys.Length - 1; }; made.Number.ValueChanged += delegate { read(); }; on.Controls.AddRange(new Control[] { made.Name, made.List, made.Number }); return made;
    }
    private void ShowFanSpeed()
    {
        if (readerSetup != null) return; if (BoardFans.Version == 1) { InstallReader(true); return; } if (fanFound.Count == 0) { statusText.Text = "No encontré ventiladores que se puedan manejar en esta PC. Si recién abrís la página, esperá unos segundos."; return; }
        Fresh(); string everyone = settings["VentTodos"] as string ?? "", own = settings["VentUno"] as string ?? ""; Dictionary<string, string> each = FanPlan.Choices(own); List<PcFan> fans = fanFound; Panel panel = Maker.Box(DockStyle.None, 0, ""); panel.AutoScroll = fans.Count > 6; FanPick all_ = Speed_(panel, "", "Todos a la vez", everyone.Length > 0 ? everyone : "auto", 0);
        var picks = new List<FanPick>(); double y = 78; foreach (PcFan one in fans) { string start; if (!each.TryGetValue(one.Knob.Key, out start)) start = everyone.Length > 0 ? everyone : "auto"; picks.Add(Speed_(panel, one.Knob.Key, one.Name, start, y)); y += 38; } bool single = own.Length > 0; Action mode = () =>
        {
            foreach (FanPick one in picks.Concat(new[] { all_ }))
            {
                // Windows dibuja en relieve un rótulo apagado y en oscuro no se lee: se lo pinta más suave.
                bool on = one == all_ ? !single : single; one.List.Enabled = on; one.Name.Tag = on ? "" : "muted"; one.Name.ForeColor = (Color)colors[on ? "Ink" : "Muted"]; one.Number.Visible = on && one.List.SelectedIndex == speedKeys.Length - 1;
            }
        };
        ModernCheck check = Check_("Elegir uno por uno", "Body", single, on => { single = on; mode(); }); check.Location = new Point(0, S(44)); panel.Controls.Add(check); panel.Size = new Size(S(524), S(Math.Min(y, 306))); mode();
        string text = Idioma.T("Queda guardada y se aplica sola cada vez que prendés la PC. Si algo se calienta, los subo a pleno hasta que se enfríe, y ninguno baja de un mínimo seguro."); if (On("RefriLiquida")) text += " " + Idioma.T("La bomba nunca baja del 70 %."); if (!On("ModoJuego")) text += "\n\n" + Idioma.T("«Rápida solo al jugar» necesita el modo juego activado."); if (BoardFans.Stuck) text += "\n\n" + Idioma.T("El lector se cerró de golpe. Para volver a la velocidad automática, reiniciá la PC.");
        if (!Ask("Velocidad de los ventiladores", text, "Aplicar", "Cancelar", panel, 572)) return; Put("VentTodos", all_.Value); Put("VentUno", single ? string.Join(";", picks.ConvertAll(one => one.Key + "=" + one.Value)) : ""); fanSent = null; SyncFans(); SetFanTimer(); statusText.Text = "Listo: guardé la velocidad de los ventiladores.";
    }
    private Hashtable FanSettings() { var made = new Hashtable(settings, StringComparer.CurrentCultureIgnoreCase); made["VentJuego"] = game == null ? "" : GameProfile.Read(settings, game.Path).Fans; return made; }
    // Compara lo elegido con lo que hace el servicio y manda solo lo que cambió. Se le da tiempo a responder antes de insistir.
    private void SyncFans()
    {
        if (fanSent.HasValue && (DateTime.Now - fanSent.Value).TotalSeconds < 5) return; Hashtable now = FanSettings(); bool lent = On("VentPrestado"), own = ((string)now["VentJuego"]).Length > 0; if (!lent && !own && string.IsNullOrEmpty(now["VentTodos"] as string) || BoardFans.Version < 2) return; bool playing = game != null && !perfClosing; int[] orders = FanPlan.Orders(BoardFans.Knobs, now, playing);
        // Queda anotado antes de cambiar: si la app se corta en plena partida, al abrirse de nuevo los devuelve.
        if (playing && own && !lent) Put("VentPrestado", true); else if (!playing && lent && orders.Length == 0 && BoardFans.Knobs.Length > 0) Put("VentPrestado", false); if (orders.Length > 0) { fanSent = DateTime.Now; BoardFans.Send(orders); }
    }
    // «Solo al jugar» cambia con la página cerrada: es lo único que hace falta mirar desde afuera.
    private void SetFanTimer() { fanPlaying = null; if (FanPlan.NeedsGame(settings)) fanTimer.Start(); else fanTimer.Stop(); }
    private void FansChanged() { SetFanTimer(); }
    private void FanTick()
    {
        bool playing = game != null; double heat; if (fanPlaying == playing || !BoardFans.Wake() || BoardFans.Read(BoardFans.Map, out heat) == null || BoardFans.Version < 2) return;
        Hashtable now = FanSettings(); if (FanPlan.Orders(BoardFans.Knobs, now, playing).Length > 0 || On("VentPrestado") != (playing && ((string)now["VentJuego"]).Length > 0)) SyncFans(); else fanPlaying = playing;
    }

    // ---- Programas con límite

    private void LimitTick()
    {
        List<Hashtable> some = Read_.Tables(settings["Limitados"]); int skip = game == null ? 0 : game.Id; if (some.Count > 0 || limitHeld.Count > 0) try { ProgramLimits.Sync(some, limitHeld, skip); } catch (Exception) { } if (some.Count > 0 || limitHeld.Count > 0) limitTimer.Start(); else limitTimer.Stop();
    }
    private void ShowProgramLimits()
    {
        Fresh(); List<LimitChoice> some = ProgramLimits.Choices(settings); if (some.Count == 0) return; ModernList list = List_(new[] { "Programa", "Memoria", "Procesador usado" }, new[] { 330, 110, 160 }, 1, 0, 10, 640); list.Columns[2].TextAlign = HorizontalAlignment.Right; list.CheckBoxes = true;
        foreach (LimitChoice one in some) { var row = new ListViewItem(one.Name) { Tag = one, Checked = one.Limited, ToolTipText = one.Path }; Cell(row, one.Bytes > 0 ? Data.Size(one.Bytes) : Idioma.T("cerrado"), one.Bytes, null); Cell(row, one.Seconds >= 1 ? Read_.Seconds(one.Seconds) : "—", one.Seconds, null); list.Items.Add(row); } var chosen = new List<LimitChoice>();
        if (!Ask("Límite por programa", "Los marcados trabajan siempre con prioridad baja: usan lo que sobra. No los marques si reproducen música o video. Para que valga siempre, dejame en la bandeja.", "Guardar", "Cancelar", Picks(list, chosen), 690)) return;
        Put("Limitados", chosen.ConvertAll(one => (object)new Hashtable { { "Proceso", one.Process }, { "Nombre", one.Name }, { "Ruta", one.Path } }).ToArray()); LimitTick(); if (chosen.Count > 0 && !On("Bandeja")) Pilot(true);
        statusText.Text = chosen.Count == 1 ? "Listo: 1 programa va con prioridad baja." : chosen.Count > 0 ? "Listo: " + chosen.Count + " programas van con prioridad baja." : "Listo: ningún programa tiene límite.";
    }
}
