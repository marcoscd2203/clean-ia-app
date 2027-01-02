using System;
using System.Collections;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Text;
using System.Windows.Forms;

// La página Herramientas de la ventana en C#: lo que hacés vos cuando lo necesitás, con sus diálogos, y el reloj del modo trabajo y de las tareas. Mismos textos que la versión completa.
public sealed partial class MainWindow
{
    private sealed class Tool { public string Id, Group, Name, Button, Words, What; public Action Do; }
    private Tool[] tools; private ModernList toolList; private TextLabel toolTitle, toolDetail; private ModernButton toolGo; private WorkState work; private DateTime workSwept; private bool toolBusy; private string powerTask = ""; private AiWait aiWait;
    private readonly System.Windows.Forms.Timer toolTimer = new System.Windows.Forms.Timer { Interval = 20000 }; private Action<bool> power = PowerDown;

    private Tool[] Tools()
    {
        if (tools != null) return tools; Func<string, string, string, string, string, string, Action, Tool> t = (id, group, name, button, words, what, act) => new Tool { Id = id, Group = group, Name = name, Button = button, Words = words, What = what, Do = act };
        return tools = new[] {
            t("historial", "Juegos", "Historial por juego", "Ver el historial", "horas jugadas fps temperatura rendimiento partida", "Cuánto jugaste, a cuántos FPS y con qué temperatura. Te avisa si un juego empieza a andar peor que antes. Los FPS se anotan si activás «Métricas en pantalla».", ShowPlayed),
            t("tirones", "Juegos", "Tirones en los juegos", "Ver los tirones", "stutter microcortes trabas saltos fps cuadros lag congela", "Cuántas veces se trabó cada partida, cuánto duró lo peor y qué pasaba en la PC en ese momento. Se anota solo mientras contás los FPS.", ShowStutters),
            t("partidas", "Juegos", "Copia de partidas", "Elegir y copiar", "guardados saves backup respaldo savegame", "Encuentra las partidas guardadas de tus juegos y las copia a otro disco, solas al terminar de jugar. Guarda las últimas cinco versiones de cada juego.", ShowSaves),
            t("volver", "Juegos", "Recuperar una partida", "Elegir la partida", "restaurar guardado perdido saves", "Vuelve a una copia anterior de un juego. Antes guarda la partida de ahora, así también podés arrepentirte.", ShowSaveBack),
            t("mover", "Juegos", "Mover juegos entre discos", "Ver mis juegos", "ssd pasar carga lento steam", "Muestra cuánto pesa cada juego y en qué disco está, y lo lleva a otro. La tienda lo sigue encontrando donde estaba y se puede traer de vuelta.", ShowGameDrives),
            t("velocidad", "Rendimiento", "Prueba de velocidad", "Abrir la prueba", "benchmark medir rapidez procesador memoria disco", "Mide el procesador, la memoria y el disco en menos de un minuto, y compara con antes de los cambios que hiciste.", ShowSpeed),
            t("red-carga", "Rendimiento", "Internet con la conexión ocupada", "Medir", "ping lag bufferbloat latencia velocidad bajada subida juegos llamadas internet", "Mide cuánto tarda en contestar internet en reposo, bajando y subiendo. Si sube mucho, se traban los juegos y las llamadas, y te propongo el límite de subida.", ShowLoadedNet),
            t("perfiles", "Rendimiento", "Perfiles por actividad", "Elegir", "perfil actividad grabar obs llamada zoom teams render ia bateria silenciar avisos energia", "Cambia Windows según lo que estés haciendo: grabar, una llamada, un render, la IA o con batería. Manda uno solo, y al terminar vuelve todo a como estaba.", ShowProfiles),
            t("consumo", "Rendimiento", "Cuánta luz gasta", "Medir 10 segundos", "electricidad watts vatios energia consumo factura tarifa kwh costo", "Cuántos watts usa la PC ahora y cuánto suma por mes con tu tarifa. La placa de video se mide; lo demás es una estimación, con un mínimo y un máximo.", ShowPower),
            t("latencia", "Rendimiento", "Microcortes de audio", "Medir 20 segundos", "sonido chasquidos ruido cortes latencia dpc isr latencymon crujidos", "Si el sonido hace chasquidos o se corta, mide qué controlador le saca tiempo al procesador. Poné música o lo que haga ruido mientras mide. Solo mira.", ShowLatency),
            t("trabajo", "Rendimiento", "Modo trabajo", "Elegir programas", "concentracion estudiar editar video render silencio avisos", "Como el modo juego, para editar, estudiar o generar imágenes: tus programas van primero, los demás esperan y los avisos se callan. No cierra nada.", ShowWork),
            t("workflows", "IA", "Revisar workflows de ComfyUI", "Revisar", "comfyui modelos nodos faltan lora checkpoint ia imagen workflow", "Busca qué modelos y qué nodos le faltan a cada workflow, y te dice dónde está el modelo si lo moviste. También lee el que queda guardado dentro de una imagen generada. Solo mira: no baja ni mueve nada.", ShowFlows),
            t("cola", "IA", "Cuando termine la IA", "Elegir qué hacer", "comfyui cola generar imagenes terminar apagar liberar memoria video ollama", "Mira cuánto falta en la cola de ComfyUI y, al terminar, te avisa, libera la memoria de video o apaga la PC. Nunca frena ni cierra a la IA.", ShowQueue),
            t("limites", "Rendimiento", "Límite por programa", "Elegir programas", "prioridad baja consume cpu frenar", "El programa que elijas trabaja siempre con prioridad baja y no le saca lugar a los demás. Vale mientras NitroSweep esté abierto o en la bandeja.", ShowProgramLimits),
            t("subida", "Rendimiento", "Límite de subida", "Elegir programas", "internet red ancho de banda ping lag subir nube onedrive", "Un tope a lo que cada programa sube a internet, para que una copia a la nube no te suba el ping mientras jugás. Lo aplica Windows, también con NitroSweep cerrado.", ShowUploadLimits),
            t("semana", "Rendimiento", "Informe de la semana", "Ver el informe", "resumen semanal carga pesado procesador memoria alivio", "Qué programas cargaron más la PC, cuánto alivió el optimizador y cómo viene contra la semana anterior. Todo medido, cada dos minutos.", ShowWeek),
            t("permisos", "Seguridad", "Cámara, micrófono y ubicación", "Ver quién los usa", "permisos privacidad espiar acceso", "Qué programas usaron tu cámara, tu micrófono o tu ubicación, y cuándo. Les podés quitar el acceso y devolvérselo.", ShowConsent),
            t("controladores", "Seguridad", "Controladores con problemas", "Revisar ahora", "drivers viejos dispositivos actualizar", "Qué piezas fallan y cuáles tienen un controlador de hace años, con el enlace a la página oficial. No instalo nada.", CheckDrivers),
            t("copia-controladores", "Seguridad", "Copia de controladores", "Copiar o reponer", "drivers respaldo backup reinstalar formatear windows", "Guarda en otro disco los controladores que no vienen con Windows, para reinstalar sin tener que buscarlos. Después los repone desde la misma copia.", ShowDriverCopy),
            t("borrado", "Seguridad", "Borrado seguro", "Elegir qué borrar", "triturar destruir archivos definitivo wipe shred", "Escribe encima de los archivos antes de borrarlos, para que sea mucho más difícil recuperarlos. En un SSD no se puede asegurar.", PickErase),
            t("verificar", "Seguridad", "Verificar las copias", "Elegir copias", "backup respaldo comprobar suma dañado restaurar prueba partidas controladores carpetas", "Lee enteras tus copias de partidas, carpetas y controladores, busca archivos dañados y repone una muestra en una carpeta aparte para ver que sirven. No toca los archivos de la copia.", ShowVerify),
            t("formatear", "Seguridad", "Preparar para formatear", "Empezar", "reinstalar windows formateo mudanza lista programas guia winget reponer equipaje", "Guarda en otro disco la lista de programas, las partidas, los controladores, tus ajustes y los workflows, con una guía de regreso. Después de reinstalar, los repone. No formatea nada.", ShowLuggage),
            t("reparar", "Seguridad", "Reparar Windows", "Elegir qué reparar", "sfc dism chkdsk winsock errores arreglar internet iconos dañado", "Usa las herramientas de Windows para arreglar sus archivos, el disco, la conexión o los íconos. De a una, cuando vos querés, y te digo cómo quedó.", ShowRepair),
            t("ordenar", "Uso diario", "Ordenar Descargas y Escritorio", "Elegir la carpeta", "organizar archivos carpetas tipo fecha", "Agrupa los archivos sueltos por tipo o por mes. Ves todo antes de mover nada, y después se puede deshacer.", ShowTidy),
            t("tareas", "Uso diario", "Programar tareas", "Ver y agregar", "horario apagar suspender automatico hora", "Limpiar, revisar, copiar las partidas, suspender o apagar la PC a la hora que elijas.", () => { while (ShowChores()) { } }),
            t("sola", "Uso diario", "Lo que hice sola", "Ver el resumen", "resumen automatico piloto proxima limpieza que hizo", "Qué limpié, cerré, copié o ajusté sin que lo pidieras en los últimos 30 días, y cuándo toca la próxima limpieza.", ShowDeeds),
            t("informe", "Uso diario", "Informe mensual", "Guardar el informe", "resumen reporte html pdf mes", "Una página con el espacio liberado, el arranque, las temperaturas, la salud de los discos y tus juegos, para guardar o imprimir.", SaveMonth) };
    }

    // ---- La página

    private void BuildTools()
    {
        PageInfo info = Array.Find(all, p => p.Name == "Herramientas"); PageHeader top = Header_(info); top.Subtitle.Text = "Cosas que hacés vos cuando las necesitás. Elegí una y abajo te cuento qué hace.";
        CardPanel card = Maker.Card(6, ""); card.Dock = DockStyle.Fill; toolList = List_(new[] { "Herramienta", "Para", "Ahora" }, new[] { 290, 120, 390 }, -1, 2, 10, 800); toolList.Dock = DockStyle.Fill; toolList.SmallImageList.ImageSize = new Size(1, S(40)); toolList.MultiSelect = false; toolList.HideSelection = false;
        toolList.SelectedIndexChanged += delegate { ToolDetail(); }; toolList.DoubleClick += delegate { RunTool(ToolPicked()); }; card.Controls.Add(toolList);
        CardPanel low = Maker.Card(14, ""); low.Dock = DockStyle.Bottom; low.Height = S(112); low.Padding = Pad(18, 12, 18, 10); toolTitle = Maker.Label("", Font_("Strong"), "", false); toolTitle.Dock = DockStyle.Top; toolTitle.Height = S(24); toolTitle.AutoEllipsis = true;
        toolDetail = Maker.Label("", Font_("Small"), "muted", false); toolDetail.Dock = DockStyle.Fill; toolDetail.TextChanged += delegate { DetailRoom(toolDetail, 112, 0); }; Panel side = Maker.Box(DockStyle.Right, 0, ""); side.Width = S(216);
        toolGo = Maker.Button("Abrir", "", true, Font_("Strong"), Font_("Icon")); toolGo.AutoSize = false; toolGo.Width = S(200); toolGo.Location = new Point(S(16), S(24)); toolGo.Click += delegate { RunTool(ToolPicked()); }; side.Controls.Add(toolGo); Maker.Stack(low, new Control[] { side, toolTitle, toolDetail });
        Maker.Stack(info.Body, new Control[] { top.Panel, Maker.Box(DockStyle.Bottom, 8, ""), low, Maker.Box(DockStyle.Bottom, 10, ""), card }); PageScroll(info.Body, 170);
    }
    private Tool ToolPicked() { return toolList == null || toolList.SelectedItems.Count == 0 ? null : (Tool)toolList.SelectedItems[0].Tag; }
    private void ToolDetail() { Tool one = ToolPicked(); if (one == null) return; toolTitle.Text = one.Name; toolDetail.Text = one.What; toolGo.Text = one.Id == "trabajo" && work != null ? "Terminar" : one.Button; }
    private void ToolsAgain() { if (page != null && page.Name == "Herramientas") FillTools(); }
    private void FillTools()
    {
        Tool chosen = ToolPicked(); Dictionary<string, string> now = ToolStates(); toolList.BeginUpdate(); toolList.Items.Clear();
        foreach (Tool one in Tools()) { ListViewItem row = Row_(one.Name, one, Idioma.T(one.What)); string state; Cell(row, one.Group, null, "Muted"); Cell(row, now.TryGetValue(one.Id, out state) ? state : "—", null, "Muted"); toolList.Items.Add(row); if (one == chosen) row.Selected = true; }
        toolList.EndUpdate(); toolList.FitColumns(); if (chosen == null) toolList.Items[0].Selected = true; ToolDetail();
    }
    // Qué hacer cuando termine de generar. Vale una vez, mientras la app esté abierta o en la bandeja.
    private void ShowQueue()
    {
        if (Wait_()) return; Do("Mirando la cola…", AiQueue.Read, queues =>
        {
            string[] ids = { "", "avisar", "liberar", "apagar" }, names = { "Nada", "Avisarme", "Avisarme y liberar la memoria de video", "Apagar la PC" }; int pick = Math.Max(0, Array.IndexOf(ids, aiWait == null ? "avisar" : aiWait.Then)), running = queues.Sum(one => one.Running), pending = queues.Sum(one => one.Pending); Panel sheet = Sheet(430, 40); sheet.Controls.Add(Pick_("Al terminar", names, pick, 0, 4, 400, at => pick = at));
            string now = queues.Count == 0 ? "ComfyUI no está abierto o no contesta. Si usás otro programa de IA, me fijo si está trabajando." : running + pending == 0 ? "ComfyUI está abierto y sin nada en la cola. Espero a que empiece y a que termine." : "Generando: " + running + ". En espera: " + pending + ".";
            if (!Ask("Cuando termine la IA", Idioma.T(now) + "\n\n" + Idioma.T("Antes de apagar te doy un minuto para cancelarlo."), "Guardar", "Cancelar", sheet, 480)) return;
            aiWait = pick == 0 ? null : new AiWait { Then = ids[pick] }; if (aiWait != null) aiWait.Feed(queues.Count == 0 ? -1 : running + pending); SyncTools(); ToolsAgain(); statusText.Text = aiWait == null ? "No hago nada al terminar." : "Listo: me fijo cada 20 segundos.";
        });
    }
    private void AiTick()
    {
        Quiet("cola", AiQueue.Read, queues =>
        {
            AiWait wait = aiWait; if (wait == null) return; bool known = queues.Count > 0 || Activity.Looked; if (!wait.Feed(queues.Count > 0 ? queues.Sum(one => one.Total) : !known ? -1 : Activity.Now.Kind == "ia" ? 1 : 0)) { ToolsAgain(); return; }
            aiWait = null; SyncTools(); ToolsAgain(); if (wait.Then == "apagar") { PowerCount("Apagar", "Terminó la IA."); return; } if (wait.Then == "avisar") { SendNote("Terminó la IA", "No queda nada en la cola.", "ia"); return; }
            Quiet("cola-liberar", () => queues.Count(one => VideoRoom.Release(one.Id, one.Name)), freed => SendNote("Terminó la IA", freed > 0 ? "Liberé la memoria de video. El programa sigue abierto." : "No queda nada en la cola. No pude liberar la memoria de video.", "ia"));
        });
    }
    private void ShowVerify()
    {
        if (Wait_()) return; Do("Buscando las copias…", () => CopyCheck.Find(folder), found =>
        {
            if (found.Count == 0) { Tell("Verificar las copias", "No encontré ninguna copia. Si está en un disco externo, conectalo y probá de nuevo."); return; }
            ModernList list = List_(new[] { "Copia", "Tipo", "Fecha", "Tamaño" }, new[] { 300, 130, 150, 100 }, 3, 0, Math.Min(10, found.Count), 720); list.CheckBoxes = true; var newest = new HashSet<string>();
            foreach (CopyCase one in found.OrderByDescending(x => x.Date ?? DateTime.MinValue)) { var row = new ListViewItem(one.Kind == "Controladores" ? Path.GetPathRoot(one.Path).TrimEnd('\\') : one.Name) { Tag = one, ToolTipText = one.Path, Checked = newest.Add(one.Kind + "|" + (one.Kind == "Controladores" ? "" : one.Name)) }; Cell(row, one.Kind, null, "Muted"); Cell(row, one.Date.HasValue ? Day_(one.Date.Value, "d/M/yyyy HH:mm") : "—", one.Date ?? DateTime.MinValue, null); Cell(row, Data.Size(one.Bytes), one.Bytes, null); list.Items.Add(row); }
            if (!Ask("Verificar las copias", "Marqué la última de cada una. Leo cada archivo entero, así que las copias grandes tardan: en un disco externo, unos minutos cada 20 GB.", "Verificar", "Cancelar", list, 770)) return; List<CopyCase> chosen = list.CheckedItems.Cast<ListViewItem>().Select(row => (CopyCase)row.Tag).ToList(); if (chosen.Count == 0) return;
            Do("Verificando las copias…", () => chosen.ConvertAll(one => CopyCheck.Check(one, Say)), Verified);
        });
    }
    private void Verified(List<CopyVerdict> made)
    {
        int bad = made.Count(one => !one.Ok); Records.Log(folder, "Copias verificadas", made.Count.ToString(), 0, bad == 0 ? "Sin problemas" : "Con problemas: " + bad); statusText.Text = bad == 0 ? "Las copias están bien." : "Hay copias con problemas.";
        ModernList list = Told_(new[] { "Copia", "Estado", "Detalle" }, new[] { 220, 110, 520 }, -1, 9, 870, 50); foreach (CopyVerdict one in made.OrderBy(x => x.Ok)) { ListViewItem row = Row_(one.Of.Kind == "Controladores" ? Idioma.T("Controladores") : one.Of.Name, one, one.Of.Path); Cell(row, one.Ok ? "Bien" : "Mirar", null, one.Ok ? "Accent" : "Warn"); Cell(row, CopyCheck.Say(one), null, null); list.Items.Add(row); }
        Ask("Verificar las copias", bad == 0 ? "Se pueden leer y la muestra se repuso bien." : "Las que dicen «Mirar» no son de fiar: hacé una copia nueva, y si se repite, cambiá de disco.", "Entendido", "", list, 920);
    }
    private void ShowLuggage()
    {
        if (Wait_()) return; string system = Path.GetPathRoot(Environment.SystemDirectory); List<CopyDrive> discs = null; Do("Mirando tus discos…", () => { discs = CopyDrive.All().FindAll(one => !Programs.Same(one.Unit, system)); return Luggage.All(discs); }, bags =>
        {
            if (discs.Count == 0) { Tell("Preparar para formatear", "Tiene que guardarse en otro disco, porque el de Windows se borra. Conectá uno externo o un pendrive y volvé a entrar."); return; }
            int what = 0, disk = Math.Max(0, discs.FindIndex(one => !one.SameDisk)), bag = 0; bool drivers = true; Panel panel = Sheet(620, bags.Count > 0 ? 170 : 128); var doing = new List<string> { "Guardar todo antes de formatear" }; if (bags.Count > 0) doing.Add("Ya formateé: reponer");
            panel.Controls.AddRange(new Control[] { Word_("Qué hacer", 0, 6, 110), Pick_("Qué hacer", doing, 0, 120, 0, 400, at => what = at), Word_("Guardar en", 0, 50, 110), Pick_("Guardar en", discs.ConvertAll(one => one.Unit.TrimEnd('\\') + " " + one.Name + " · " + Data.Size(one.Free) + " " + Idioma.T("libres") + (one.SameDisk ? " · " + Idioma.T("mismo disco que Windows") : "")), disk, 120, 44, 400, at => disk = at), Word_("Controladores", 0, 94, 110), Pick_("Controladores", new List<string> { "Copiarlos también (pide permiso)", "No copiarlos" }, 0, 120, 88, 400, at => drivers = at == 0) });
            if (bags.Count > 0) panel.Controls.AddRange(new Control[] { Word_("Reponer de", 0, 138, 110), Pick_("Reponer de", bags.ConvertAll(one => Day_(one.Date, "d/M/yyyy HH:mm") + " · " + Path.GetPathRoot(one.Path_).TrimEnd('\\')), 0, 120, 132, 400, at => bag = at) });
            if (!Ask("Preparar para formatear", "No borro ni formateo nada. Tus documentos, fotos y descargas no entran: la guía te dice cuáles siguen sin copia.", "Seguir", "Cerrar", panel, 670)) return; if (what == 1) { Unpack_(bags[Math.Max(0, bag)]); return; }
            CopyDrive to = discs[Math.Max(0, disk)]; if (to.SameDisk && !Ask("Ese lugar se puede borrar", "Está en el mismo disco que Windows. Si al formatear borrás el disco entero, se pierde también esto.", "Guardar igual", "Cancelar", null, 500)) return; List<AppInfo> some = apps ?? new List<AppInfo>();
            Do("Guardando…", () => Luggage.Pack(folder, to, some.Count > 0 ? some : new AppShelf(folder).Find(null), drivers, Say, DateTime.Now), made =>
            {
                ModernList list = Told_(new[] { "Qué", "Estado", "Detalle" }, new[] { 190, 90, 540 }, -1, 6, 840, 50); foreach (LuggageStep one in made.Steps) { ListViewItem row = Row_(Idioma.T(one.Name), one, null); Cell(row, one.State, null, one.State == "Listo" ? "Accent" : "Warn"); Cell(row, one.Detail, null, null); list.Items.Add(row); }
                bool all = made.Steps.TrueForAll(one => one.State == "Listo"); statusText.Text = all ? "Listo: quedó todo guardado en " + made.Path_ + "." : "Guardé lo que se pudo: mirá qué falta antes de formatear."; if (Ask("Preparar para formatear", all ? "Quedó todo guardado y verificado. La guía tiene lo que falta hacer a mano." : "Algo no se guardó. No formatees hasta resolver lo que dice «Falta».", "Abrir la guía", "Cerrar", list, 890)) Launch(made.Guide);
            });
        });
    }
    private void Unpack_(Luggage bag)
    {
        DriverCopy copy = bag.Drivers.Length == 0 ? null : DriverVault.All(Path.GetPathRoot(bag.Drivers)).Find(one => Programs.Same(one.Path, bag.Drivers)); List<WingetApp> programs = Luggage.Packages(bag); string file = Path.Combine(bag.Path_, "NitroSweep - ajustes.json"); int what = 0; var does = new List<Action>(); var names = new List<string>();
        if (bag.Drivers.Length > 0 && (copy != null || Directory.Exists(bag.Drivers))) { if (copy == null) copy = new DriverCopy { Path = bag.Drivers, Date = bag.Date, Count = Directory.GetDirectories(bag.Drivers).Length }; names.Add("Los controladores"); does.Add(() => PutDrivers(copy)); }
        if (programs.Count > 0) { names.Add("Los programas"); does.Add(() => { List<WingetApp> chosen = Tick("Reponer los programas", "Los instalo de a uno con winget, en su última versión. Algunos piden permiso.", "Instalar los marcados", programs, false, one => true); if (chosen != null && chosen.Count > 0) Do("Instalando…", () => { Winget.Put(folder, chosen, false, Say); return chosen; }, done => { afterScan = Winget.Summary("Instalé", done); ScanApps(); }); }); }
        if (bag.Saves.Count > 0) { names.Add("Las partidas"); does.Add(() => Do("Reponiendo las partidas…", () => bag.PutSaves(folder, Say), made => Tell("Reponer las partidas", "Repuestas: " + made[0] + ". Ya había otras y no las toqué: " + made[1] + ". Con problemas: " + made[2] + "."))); }
        if (File.Exists(file)) { names.Add("Los ajustes de NitroSweep"); does.Add(() => ImportFrom(file)); } names.Add("Abrir la guía"); does.Add(() => Launch(bag.Guide));
        Panel panel = Sheet(430, 40); panel.Controls.Add(Pick_("Qué reponer", names, 0, 0, 4, 400, at => what = at)); if (Ask("Reponer después de formatear", "De a una cosa por vez, en este orden. Podés volver a entrar cuando quieras.", "Reponer", "Cancelar", panel, 480)) does[Math.Max(0, what)]();
    }
    private void ShowLoadedNet()
    {
        if (Wait_()) return; if (!Ask("Internet con la conexión ocupada", "Tarda unos 25 segundos y usa hasta 300 MB: si pagás por los datos, mejor no. Los datos de prueba van y vienen del servidor de pruebas de velocidad de Cloudflare, que ve tu dirección de internet, como cualquier página. Cerrá antes las descargas.", "Medir", "Cancelar", null, 600)) return;
        Do("Midiendo la respuesta en reposo…", () => LoadedNet.Measure(Say), made =>
        {
            ModernList list = Told_(new[] { "Momento", "Respuesta", "En los peores", "Velocidad", "Cómo está" }, new[] { 170, 120, 130, 140, 170 }, 1, 3, 760, 36); Right_(list, 2, 3); Action<NetStage, string> add = (one, grade) => { ListViewItem row = Row_(Idioma.T(one.Name), one, Idioma.T(one.Name)); Cell(row, one.Ms < 0 ? "—" : one.Ms.ToString("0") + " ms", one.Ms, null); Cell(row, one.Worst < 0 ? "—" : one.Worst.ToString("0") + " ms", one.Worst, "Muted"); Cell(row, one.Mbps < 0 ? "—" : one.Mbps.ToString("0") + " Mbit/s", one.Mbps, null); Cell(row, grade == "Mal" ? "Atención" : grade == "Mirar" ? "Para mirar" : grade == "Bien" ? "Bien" : "—", null, grade == "Mal" ? "Danger" : grade == "Mirar" ? "Warn" : grade == "Bien" ? "Accent" : "Muted"); list.Items.Add(row); };
            add(made.Rest, ""); add(made.Down, made.DownGrade); add(made.Up, made.UpGrade); int cap = LoadedNet.Cap(made.Up.Mbps, UploadLimits.Caps); bool limit = cap > 0 && (made.UpGrade == "Mal" || made.UpGrade == "Mirar"); string text = Idioma.T(made.Advice()) + (limit ? " " + Idioma.T("Con tu conexión, el tope que conviene es de " + cap + " Mbit/s.") : "") + "\n" + Idioma.T("La prueba usó " + Data.Size(made.Bytes) + ".");
            if (Ask("Internet con la conexión ocupada", text, limit ? "Elegir qué limitar" : "Entendido", limit ? "Cerrar" : "", list, 810) && limit) { Put("TopeSubida", cap); ShowUploadLimits(); }
        });
    }
    private void ShowProfiles()
    {
        List<string> wanted = Memory_.Texts(settings, "Perfiles"); string now = new Profiles(folder).Current; ModernList list = Told_(new[] { "Actividad", "Ahora", "Qué hace" }, new[] { 200, 110, 470 }, -1, 8, 800, 44); list.CheckBoxes = true; var picked = new List<ProfileKind>();
        foreach (ProfileKind one in Profiles.All) if (Array.IndexOf(Profiles.Own, one.Id) >= 0) { ListViewItem row = Row_(Idioma.T(one.Name), one, Idioma.T(one.What)); row.Checked = wanted.Contains(one.Id); Cell(row, now == one.Id ? "Puesto" : "—", null, now == one.Id ? "Accent" : "Muted"); Cell(row, one.What, null, null); list.Items.Add(row); }
        if (!Ask("Perfiles por actividad", "Marcá los que quieras. Si coinciden varios, manda el de más arriba; el modo juego y el modo trabajo van antes que todos. Tardo un par de minutos en reconocer la actividad, y al terminar dejo Windows como estaba.", "Guardar", "Cancelar", Picks(list, picked), 850)) return;
        string[] ids = picked.ConvertAll(one => one.Id).ToArray(); Put("Perfiles", ids.ToArray<object>()); statusText.Text = ids.Length == 0 ? "Los perfiles quedaron apagados." : ids.Length == 1 ? "Listo: 1 perfil encendido." : "Listo: " + ids.Length + " perfiles encendidos."; bool playing = game != null; Quiet("perfil", () => Profiles.Step(folder, ids, playing), made => { profileNow = made; ToolsAgain(); });
    }
    private void ShowPower()
    {
        if (Wait_()) return; Do("Midiendo durante 10 segundos…", () => PowerUse.Measure(10), use =>
        {
            Panel panel = Sheet(760, 330); ModernList list = Told_(new[] { "Qué", "Ahora", "De dónde sale" }, new[] { 300, 150, 290 }, 1, 3, 760, 36); list.SetBounds(0, 0, S(760), S(160)); foreach (PowerPart one in use.Parts) { ListViewItem row = Row_(Idioma.T(one.Name), one, Idioma.T(one.How)); Cell(row, Watts_(one.Low, one.High), one.High, one.Measured ? "Accent" : null); Cell(row, one.How, null, "Muted"); list.Items.Add(row); }
            TextLabel sum = Word_("", 0, 262, 760); sum.Height = S(66); double price = 0; int hours = (int)Math.Max(1, Math.Min(24, Data.Long(settings["HorasLuz"]))); var box = new TextBox { Font = Font_("Body"), MaxLength = 12, AccessibleName = Idioma.T("Precio del kWh"), Text = settings["TarifaLuz"] as string ?? "" }; CardPanel field = Field_(box, 10, 7); field.SetBounds(S(240), S(174), S(130), S(34));
            Action say = () =>
            {
                double value; price = double.TryParse(box.Text.Trim().Replace(',', '.'), System.Globalization.NumberStyles.AllowDecimalPoint, System.Globalization.CultureInfo.InvariantCulture, out value) ? value : 0;
                string text = Idioma.T("Por mes, usándola así " + hours + " horas por día: entre " + PowerUse.Cost(use.Low, hours, 30, 1).ToString("0") + " y " + PowerUse.Cost(use.High, hours, 30, 1).ToString("0") + " kWh."); if (price > 0) text += " " + Idioma.T("Con tu tarifa, entre " + PowerUse.Cost(use.Low, hours, 30, price).ToString("N0") + " y " + PowerUse.Cost(use.High, hours, 30, price).ToString("N0") + "."); sum.Text = text;
            };
            box.TextChanged += delegate { say(); }; var many = new ModernNumber { Minimum = 1, Maximum = 24, Value = hours, Font = Font_("Body"), AccessibleName = Idioma.T("Horas por día") }; many.SetBounds(S(240), S(218), S(130), S(29)); many.ValueChanged += delegate { hours = (int)many.Value; say(); };
            panel.Controls.AddRange(new Control[] { list, Word_("Precio del kWh, de tu factura", 0, 180, 236), field, Word_("Horas de uso por día", 0, 222, 236), many, sum }); say();
            string title = "Ahora gasta " + Watts_(use.Low, use.High), told = use.Whole ? "Lo informa la batería: es lo de toda la PC, con la pantalla." : "Con el procesador al " + use.Cpu + " %. No cuenta el monitor ni los parlantes. Para un número exacto hace falta un medidor de enchufe.";
            if (!Ask(title, told, "Guardar mi tarifa", "Cerrar", panel, 810)) return; Put("TarifaLuz", price > 0 ? box.Text.Trim() : ""); Put("HorasLuz", hours); statusText.Text = "Guardé tu tarifa.";
        });
    }
    private static string Watts_(double low, double high) { return high - low < 1 ? low.ToString("0") + " W" : low.ToString("0") + " a " + high.ToString("0") + " W"; }
    private void ShowLatency()
    {
        if (Wait_()) return; Do("Midiendo durante 20 segundos: usá la PC como cuando se corta el sonido…", () => { try { LatencyReport made = LatencyReport.Parse(Raised.Ask(folder, "latencia", new object[] { new Hashtable { { "Segundos", 20 } } })[0]); if (made != null) made.Names(); return made; } catch (System.ComponentModel.Win32Exception) { return null; } }, made =>
        {
            if (made == null || made.Drivers.Count == 0) { Tell("Microcortes de audio", "No pude medir. Windows tiene que dar permiso, y otro programa de medición abierto lo puede impedir."); return; }
            ModernList list = Told_(new[] { "Controlador", "El más largo", "Veces de más de 1 ms", "Del tiempo", "Qué es" }, new[] { 170, 110, 160, 90, 320 }, -1, 9, 870, 40); foreach (DriverTime one in made.Drivers) { ListViewItem row = Row_(one.File, one, one.Name); Cell(row, (one.Most / 1000).ToString("0.00") + " ms", one.Most, one.Most >= 1000 ? "Warn" : "Accent"); Cell(row, one.Long.ToString(), (long)one.Long, null); Cell(row, (one.Total / 10000 / made.Seconds).ToString("0.00") + " %", one.Total, "Muted"); Cell(row, one.Name, null, null); list.Items.Add(row); }
            DriverTime first = made.Drivers[0]; string who = first.Name.Length > 0 ? first.Name : first.File, text = made.State == "Bien" ? "Ningún controlador frenó al procesador el tiempo suficiente para cortar el sonido. Si igual se corta, mirá el cable, el programa o el Bluetooth." : who + " llegó a ocupar " + (first.Most / 1000).ToString("0.0") + " ms seguidos, y eso puede cortar el sonido. Actualizá ese controlador desde la página del fabricante, o volvé al anterior si empezó después de actualizarlo.";
            Ask("Microcortes de audio", text, "Entendido", "", list, 920);
        });
    }
    private void ShowRepair()
    {
        if (Wait_()) return; ModernList list = Told_(new[] { "Qué", "Tarda", "Cuándo sirve" }, new[] { 220, 110, 520 }, -1, 8, 870, 58); list.MultiSelect = false; RepairJob job = Repair.All[0]; foreach (RepairJob one in Repair.All) { ListViewItem row = Row_(Idioma.T(one.Name), one, Idioma.T(one.When)); Cell(row, one.Time, null, "Muted"); Cell(row, one.When, null, null); list.Items.Add(row); } list.Items[0].Selected = true;
        list.SelectedIndexChanged += delegate { if (list.SelectedItems.Count > 0) job = (RepairJob)list.SelectedItems[0].Tag; };
        if (!Ask("Reparar Windows", "Elegí una. Windows te pide permiso, y mientras tanto podés seguir usando la PC. No toca tus archivos.", "Reparar", "Cancelar", list, 920)) return;
        Do("Reparando: " + Idioma.T(job.Name).ToLower() + "…", () => { if (job.Id == "iconos") return Repair.Icons(); try { return Raised.Ask(folder, "reparar", new object[] { new Hashtable { { "Indice", 0 }, { "Que", job.Id } } }).FirstOrDefault(); } catch (System.ComponentModel.Win32Exception) { return "no diste permiso"; } },
            answer => { string said = Repair.Say(job, answer); Records.Log(folder, "Reparar Windows", job.Name, 0, said); statusText.Text = said; Tell(job.Name, said); });
    }
    private void ShowFlows()
    {
        if (Wait_()) return; Do("Revisando los workflows…", () => { List<string> houses = FlowHouse.Houses(folder); return houses.SelectMany(root => { var by = new FlowHouse(root); return FlowHouse.Saved(root).Select(by.Check); }).ToList(); }, made => FlowsShown(made));
    }
    private void FlowsShown(List<FlowCheck> all)
    {
        ModernList list = Told_(new[] { "Workflow", "Qué", "Cuál", "Detalle" }, new[] { 200, 130, 280, 290 }, -1, 9, 920, 50); list.EmptyText = "No hay workflows guardados en ComfyUI. Elegí un archivo o una imagen generada.";
        foreach (FlowCheck one in all.OrderByDescending(x => x.Gaps.Count + x.Error.Length))
        {
            Action<string, string, string, string> add = (what, name, text, color) => { ListViewItem row = Row_(one.Name, one, one.Path); Cell(row, what, null, color); Cell(row, name, null, null); Cell(row, text, null, null); list.Items.Add(row); };
            if (one.Error.Length > 0) { add("No lo pude leer", "", one.Error, "Warn"); continue; } if (one.Gaps.Count == 0) { add("Listo", Idioma.T(one.Models == 1 ? "1 modelo" : one.Models + " modelos"), "Está todo para usarlo.", "Accent"); continue; }
            foreach (FlowGap gap in one.Gaps) if (gap.State == "Nodo") add("Falta el nodo", gap.Name, "Se instala desde ComfyUI Manager.", "Warn"); else if (gap.State == "Movido") add("Modelo movido", gap.Name, "Está en " + gap.Where, "Warn"); else add("Falta el modelo", gap.Name, gap.From.Length > 0 ? gap.From : "Lo usa " + gap.Node, "Warn");
        }
        if (!Ask("Revisar workflows de ComfyUI", "Comparo lo que pide cada workflow con lo que hay instalado. Lo silenciado no cuenta.", "Elegir un archivo…", "Cerrar", list, 970)) return;
        string path; using (var pick = new OpenFileDialog { Filter = Idioma.T("Workflow o imagen") + " (*.json;*.png)|*.json;*.png" }) { if (pick.ShowDialog(this) != DialogResult.OK) return; path = pick.FileName; }
        Do("Revisando los workflows…", () => { List<string> houses = FlowHouse.Houses(folder); return houses.Select(root => new FlowHouse(root).Check(path)).OrderBy(one => one.Gaps.Count).Take(1).ToList(); }, made => { if (made.Count == 0) { statusText.Text = "No encontré ComfyUI en esta PC."; return; } FlowsShown(made); });
    }
    private void RunTool(Tool one) { if (one == null) return; one.Do(); ToolsAgain(); }
    private void OpenTool(string id) { Open("Herramientas"); SelectRow(toolList, tag => ((Tool)tag).Id == id); RunTool(Array.Find(Tools(), one => one.Id == id)); }

    // Lo que dice la columna «Ahora». Un archivo dañado no deja la página sin armar: ese renglón queda con una raya.
    private Dictionary<string, string> ToolStates()
    {
        Fresh(); var made = new Dictionary<string, string>(); Action<string, Func<string>> say = (id, what) => { try { string text = what(); if (text != null) made[id] = text; } catch (Exception) { } }; Func<DateTime, string> age = when => Data.Age(when.ToString("o"));
        say("historial", () => { List<Hashtable> log = GameHistory.Log(folder, settings).Values.OfType<Hashtable>().ToList(); return log.Count == 0 ? "Se arma solo cuando jugás con el modo juego" : log.Count + (log.Count == 1 ? " juego" : " juegos") + ", " + (log.Sum(one => Data.Long(one["Minutos"])) / 60.0).ToString("0.#") + " h"; });
        say("partidas", () => { SavePlan plan = SavePlan.Read(folder); return !plan.Ready ? "Sin configurar" : plan.Error.Length > 0 ? "No pude copiar " + plan.Error : plan.Last.HasValue ? plan.Places.Count + (plan.Places.Count == 1 ? " juego" : " juegos") + ", la última copia es de " + age(plan.Last.Value) : "Todavía no hiciste ninguna"; });
        say("velocidad", () => { List<Hashtable> tests = SpeedBook.Tests(folder); return tests.Count > 0 ? "La última es de " + age(Read_.When(tests[tests.Count - 1]["Fecha"])) : "Todavía sin medir"; });
        say("trabajo", () => work != null ? "Activo: " + work.Quieted + " programas frenados" : "Apagado"); say("cola", () => aiWait == null ? "Apagado" : aiWait.Left > 0 ? "Faltan " + aiWait.Left : "Esperando"); say("limites", () => { int count = Read_.Tables(settings["Limitados"]).Count; return count == 1 ? "1 programa limitado" : count > 0 ? count + " programas limitados" : "Ninguno"; });
        say("subida", () => { int count = UploadLimits.Saved(settings).Count; return count == 0 ? "Ninguno" : (count == 1 ? "1 programa" : count + " programas") + ", hasta " + UploadLimits.Cap(settings) + " Mbit/s"; }); say("copia-controladores", DriverState); say("sola", NextClean);
        say("semana", () => { string since = DateTime.Now.AddDays(-7).ToString("yyyy-MM-dd"); int days = LoadDiary.Read(folder).Week().Keys.Cast<string>().Count(one => string.CompareOrdinal(one, since) > 0); return days == 1 ? "1 día medido" : days > 0 ? days + " días medidos" : "Se arma con «Optimizar solo» activado"; });
        say("tareas", () => { DateTime now = DateTime.Now; var next = Chores.All(settings).Select(one => new { What = Read_.Text(one["Que"]), When = Chores.Next(one, now) }).Where(one => one.When.HasValue).OrderBy(one => one.When.Value).FirstOrDefault(); return next == null ? "Ninguna" : Idioma.T(Chores.NameOf(next.What)) + ", el " + next.When.Value.ToString(Idioma.T("d/M")) + " a las " + next.When.Value.ToString("HH:mm"); });
        say("ordenar", () => { TidyRecord last = new Tidier(folder).History().FirstOrDefault(); return last == null ? null : "La última vez fue " + age(last.Date); }); return made;
    }

    // ---- Piezas de los diálogos

    private Panel Sheet(double wide, double tall) { Panel made = Maker.Box(DockStyle.None, 0, ""); made.Size = new Size(S(wide), S(tall)); return made; }
    private TextLabel Word_(string text, double x, double y, double wide) { TextLabel made = Maker.Label(text, Font_("Body"), "", false); made.SetBounds(S(x), S(y), S(wide), S(24)); return made; }
    // Lo elegido se anota al momento: al cerrar el diálogo el control ya no existe.
    private ModernCombo Pick_(string label, IEnumerable<string> options, int index, double x, double y, double wide, Action<int> chosen)
    {
        ModernCombo made = Maker.Combo(wide, Font_("Body")); made.AccessibleName = Idioma.T(label); made.Location = new Point(S(x), S(y)); foreach (string one in options) made.Items.Add(Idioma.T(one)); made.SelectedIndex = Math.Max(0, Math.Min(index, made.Items.Count - 1)); chosen(made.SelectedIndex); made.SelectedIndexChanged += delegate { chosen(made.SelectedIndex); }; return made;
    }
    private ModernCheck Mark_(string text, bool on, double x, double y, Action<bool> chosen) { ModernCheck made = Check_(text, "Body", on, chosen); made.Location = new Point(S(x), S(y)); chosen(on); return made; }
    // Una lista para elegir uno: empieza en el primero.
    private static ModernList Single<T>(ModernList list, Action<T> chosen) { list.MultiSelect = false; list.SelectedIndexChanged += delegate { if (list.SelectedItems.Count > 0) chosen((T)list.SelectedItems[0].Tag); }; if (list.Items.Count > 0) { chosen((T)list.Items[0].Tag); list.Items[0].Selected = true; } return list; }
    private static void Right_(ModernList list, params int[] columns) { foreach (int one in columns) list.Columns[one].TextAlign = HorizontalAlignment.Right; }
    private static string Files_(int count) { return count == 1 ? "1 archivo" : count + " archivos"; }

    // ---- Historial por juego

    private void ShowPlayed()
    {
        List<GameHistory> games = GameHistory.Read(folder); if (games.Count == 0) { Tell("Historial por juego", "Todavía no hay partidas anotadas. Activá el modo juego en la página Juegos: desde la próxima partida anoto cuánto jugás, los FPS y la temperatura."); return; }
        ModernList list = List_(new[] { "Juego", "Jugado", "Partidas", "FPS", "Placa de video", "Sin → con modo juego", "Cómo anda" }, new[] { 190, 75, 75, 130, 110, 165, 225 }, 1, 0, Math.Min(10, games.Count), 1000); Right_(list, 2, 3, 4, 5);
        foreach (GameHistory one in games)
        {
            ListViewItem row = Row_(one.Name, one, Idioma.T(one.Mode.Text)); int fps = one.Fps ?? 0, heat = one.Degrees ?? 0; Cell(row, one.Minutes >= 60 ? (one.Minutes / 60.0).ToString("0.#") + " h" : one.Minutes + " min", one.Minutes, "Ink"); Cell(row, one.Sessions.ToString(), one.Sessions, "Ink"); Cell(row, fps > 0 ? fps + " (mínimo " + (one.Low ?? 0) + ")" : "—", fps, "Ink"); Cell(row, heat > 0 ? heat + " °C" : "—", heat, "Ink");
            Cell(row, one.Mode.Measured ? one.Mode.Without + " → " + one.Mode.With + " FPS" : "Sin medir", one.Mode.Gain, !one.Mode.Measured ? "Muted" : one.Mode.Gain >= 3 ? "Accent" : one.Mode.Gain <= -3 ? "Warn" : "Ink"); string verdict = one.Trend == null ? "" : one.Trend.Verdict; Cell(row, one.Text, null, verdict == "Peor" ? "Warn" : verdict == "Mejor" ? "Accent" : "Muted"); list.Items.Add(row);
        }
        string text = "FPS y temperatura son el promedio de las últimas diez partidas. Comparo las tres últimas con las de antes. Si un juego anda peor puede ser una actualización suya, el controlador de video, calor o que subiste la calidad.";
        // Del último que jugaste y no tiene comparación, por qué.
        GameHistory missing = games.Find(one => !one.Mode.Measured); if (missing != null) text = Idioma.T(text) + "\n\n" + Idioma.T("Sin comparar todavía: " + missing.Name + ".") + " " + Idioma.T(missing.Mode.Text); Ask("Historial por juego", text, "Entendido", "", list, 1050);
    }

    private void ShowStutters()
    {
        List<StutterNote> all = StutterBook.Read(folder); if (all.Count == 0) { Tell("Tirones en los juegos", "Todavía no hay partidas medidas. Activá «Métricas en pantalla» en la página Juegos y jugá unos minutos."); return; }
        ModernList list = Told_(new[] { "Juego", "Cuándo", "Tirones", "El peor", "Por qué" }, new[] { 200, 105, 150, 80, 440 }, -1, Math.Min(8, all.Count), 995, 50); foreach (StutterNote one in all) { ListViewItem row = Row_(one.Game, one, one.Path); Cell(row, Day_(one.Date, "d/M HH:mm"), one.Date, "Muted"); Cell(row, Idioma.T(one.Level) + (one.Count > 0 ? " · " + one.PerHour.ToString("0") + "/h" : ""), one.PerHour, one.PerHour >= 90 ? "Warn" : one.PerHour < 20 ? "Accent" : "Ink"); Cell(row, one.Worst > 0 ? one.Worst + " ms" : "—", one.Worst, null); Cell(row, one.Why(), null, null); list.Items.Add(row); }
        Ask("Tirones en los juegos", "Un tirón es una imagen que tardó más del doble que las de alrededor. Digo una causa solo si aparece en los tirones y no en los momentos parejos.", "Entendido", "", list, 1045);
    }

    // ---- Copia de partidas

    private void ShowSaves()
    {
        List<AppInfo> some = apps ?? new List<AppInfo>(); SavePlan plan = SavePlan.Read(folder); string system = Path.GetPathRoot(Environment.SystemDirectory); List<CopyDrive> discs = null;
        Do("Buscando las partidas guardadas…", () => { List<SavePlace> places = SaveBook.Find(SaveBook.GamesOf(folder, some), SaveRoots.Own()); discs = CopyDrive.All().FindAll(one => !Programs.Same(one.Unit, system) || Programs.Same(plan.Unit, system)); return places; }, places => { SaveDialog(plan, places, discs); ToolsAgain(); });
    }
    private void SaveDialog(SavePlan plan, List<SavePlace> places, List<CopyDrive> discs)
    {
        if (places.Count == 0) { Tell("Copia de partidas", "No encontré partidas guardadas en esta PC. Si jugás a algo que guarda en otro lado, sumá esa carpeta desde «Copia de tus carpetas», en Diagnóstico."); return; }
        if (discs.Count == 0) { Tell("Copia de partidas", "Encontré tus partidas, pero para que la copia sirva tiene que estar en otro disco. Conectá uno externo o un pendrive y volvé a entrar."); return; }
        bool used = plan.Ready, auto = plan.Auto; int disk = 0; CopyDrive current = CopyDrive.Find(plan.Serial, plan.Unit, discs); Panel panel = Sheet(700, 400); var picked = new List<SavePlace>(); Predicate<string> out_ = path => plan.No.Exists(one => Programs.Same(one, path));
        panel.Controls.AddRange(new Control[] { Word_("Copiar en", 0, 6, 100), Pick_("Copiar en", discs.ConvertAll(one => one.Unit.TrimEnd('\\') + " " + one.Name + " · " + Data.Size(one.Free) + " " + Idioma.T("libres")), discs.IndexOf(current), 110, 0, 400, at => disk = at), Mark_("Copiar solas al terminar de jugar y una vez por día", auto, 0, 42, on => auto = on) });
        ModernList list = List_(new[] { "Juego", "Dónde", "Tamaño" }, new[] { 220, 350, 90 }, 2, 1, 10, 700); list.CheckBoxes = true; list.SetBounds(0, S(80), S(700), S(320));
        foreach (SavePlace one in places) { bool small = one.Bytes <= 2L << 30; var row = new ListViewItem(one.Name) { Tag = one, ToolTipText = one.Path, Checked = used ? plan.Places.Exists(x => Programs.Same(x.Path, one.Path)) || (!out_(one.Path) && small) : small }; row.SubItems.Add(one.Path); Cell(row, Data.Size(one.Bytes), one.Bytes, null); list.Items.Add(row); }
        panel.Controls.Add(Picks(list, picked)); bool go = Ask("Copia de partidas", "Copio solo cuando algo cambió y guardo las últimas cinco versiones de cada juego. Los originales no se tocan. Los juegos nuevos se suman solos.", "Copiar ahora", "Cerrar", panel, 750); if (!go && !used) return;
        // Lo que ya se copiaba y ahora no aparece (un juego desinstalado) sigue en la lista: su copia se puede recuperar.
        plan.No = places.FindAll(one => !picked.Contains(one)).ConvertAll(one => one.Path); plan.Places = plan.Places.FindAll(one => !out_(one.Path)); plan.Places = SaveBook.Join(plan, picked.ConvertAll(one => new SavePlace { Name = one.Name, Path = one.Path })); plan.Auto = auto; CopyDrive to = discs[Math.Max(0, disk)];
        // Con el disco de siempre desconectado y sin copiar, no se cambia por otro.
        if (go || (current != null && !Programs.Same(to.Serial, current.Serial))) { plan.Unit = to.Unit; plan.Serial = to.Serial; } plan.Save(folder); if (!go) return; if (plan.Places.Count == 0) { statusText.Text = "Listo: sin juegos elegidos, no copio nada."; return; }
        Do("Copiando tus partidas…", () => SaveBook.Run(folder, null, Say), done =>
        {
            List<SaveResult> fresh = done.FindAll(one => one.New), bad = done.FindAll(one => one.Bad); string text = fresh.Count > 0 ? "Copié las partidas de " + fresh.Count + (fresh.Count == 1 ? " juego" : " juegos") + " (" + Data.Size(fresh.Sum(one => one.Bytes)) + ")." : "La copia de tus partidas ya estaba al día.";
            if (bad.Count > 0) text += " Con problemas: " + string.Join("; ", bad.ConvertAll(one => one.Name + " (" + Idioma.T(one.Reason) + ")").ToArray()) + "."; ToolsAgain(); statusText.Text = text;
        });
    }
    // Al terminar una partida y una vez por día. Sin el disco no hace nada ni molesta: vuelve a probar en la próxima.
    private void AutoSaves()
    {
        savesTried = DateTime.Now; SavePlan plan; try { plan = SavePlan.Read(folder); } catch (Exception) { return; } if (!plan.Auto || !plan.Ready) return; List<AppInfo> some = apps ?? new List<AppInfo>();
        Quiet("guardados", () => CopyDrive.Find(plan.Serial, plan.Unit, CopyDrive.All()) == null ? new List<SaveResult>() : SaveBook.Run(folder, SaveBook.GamesOf(folder, some), null), done => { List<string> names = done.FindAll(one => one.New).ConvertAll(one => one.Name); if (names.Count == 0) return; ToolsAgain(); if (Visible && !working) statusText.Text = "Copié las partidas de " + string.Join(", ", names.Take(3).ToArray()) + "."; });
    }
    private void ShowSaveBack()
    {
        if (!SavePlan.Read(folder).Ready) { Tell("Recuperar una partida", "Primero hay que tener copias: elegí tus juegos en «Copia de partidas»."); return; }
        Do("Buscando las copias…", () => SaveBook.All(folder), found => { if (found == null) statusText.Text = "El disco de la copia no está conectado. Conectalo y probá de nuevo."; else SaveBackDialog(found); });
    }
    private void SaveBackDialog(List<SaveVersion> copies)
    {
        if (copies.Count == 0) { Tell("Recuperar una partida", "Todavía no hay ninguna copia. Se hace sola al terminar de jugar, o desde «Copia de partidas»."); return; }
        ModernList list = List_(new[] { "Juego", "Copia del", "Tamaño" }, new[] { 320, 170, 100 }, 2, 0, Math.Min(10, copies.Count), 620); foreach (SaveVersion one in copies) { var row = new ListViewItem(one.Name) { Tag = one, ToolTipText = one.Path }; Cell(row, Day_(one.Date, "d/M/yyyy HH:mm"), one.Date, null); Cell(row, Data.Size(one.Bytes), one.Bytes, null); list.Items.Add(row); } SaveVersion chosen = null;
        if (!Ask("Recuperar una partida", "Cerrá el juego antes. Guardo primero la partida de ahora y después pongo la que elijas. Si el juego usa la nube de su tienda, puede preguntarte cuál querés: elegí la de esta PC.", "Recuperar", "Cancelar", Single<SaveVersion>(list, one => chosen = one), 670)) return;
        if (game != null) { statusText.Text = "Cerrá el juego antes de recuperar una partida."; return; } Do("Recuperando la partida…", () => SaveBook.Restore(folder, chosen.Name, chosen.Path, Say), files => { statusText.Text = "Listo: " + chosen.Name + " volvió a la partida elegida."; });
    }

    // ---- Mover juegos

    private void ShowGameDrives()
    {
        List<AppInfo> some = apps ?? new List<AppInfo>(); Do("Midiendo tus juegos…", () => GameDrive.Read(Games.List(folder, some, false), Disks.Fixed(), new Mover(folder).Can, Say), GameDriveDialog);
    }
    private void GameDriveDialog(List<GameDrive> games)
    {
        if (games.Count == 0) { Tell("Mover juegos entre discos", "No encontré juegos que se puedan mover. Los de Xbox se mueven desde Configuración de Windows, en Aplicaciones."); return; }
        ModernList list = List_(new[] { "Juego", "Tamaño", "Está en", "Consejo" }, new[] { 290, 90, 150, 230 }, 1, 0, Math.Min(10, games.Count), 800); foreach (GameDrive one in games) { var row = new ListViewItem(one.Name) { Tag = one, ToolTipText = one.Path }; Cell(row, Data.Size(one.Bytes), one.Bytes, null); row.SubItems.Add(one.Unit + " " + Idioma.T(one.Kind)); row.SubItems.Add(one.Advised ? "Conviene pasarlo al SSD" : one.Kind == "SSD" ? "Ya está en un SSD" : "—"); list.Items.Add(row); } GameDrive chosen = null;
        if (Ask("Mover juegos entre discos", (games.Exists(one => one.Advised) ? "En un SSD los juegos cargan mucho más rápido; los FPS casi no cambian. " : "Sirve para hacer lugar en el disco de Windows. ") + "Cerrá el juego y su tienda antes. Para traerlo de vuelta, andá a Disco.", "Elegir unidad", "Cerrar", Single<GameDrive>(list, one => chosen = one), 850)) MoveFolder(chosen.Path, chosen.Bytes);
    }

    // ---- Prueba de velocidad

    private void ShowSpeed()
    {
        SpeedReport made = SpeedBook.Report(folder); if (made == null) { if (Ask("Prueba de velocidad", "Mido el procesador, la memoria y el disco en menos de un minuto. Para que sirva, no uses la PC mientras tanto. Conviene hacer una antes de optimizar y otra después.", "Medir ahora", "Cancelar", null, 468)) RunSpeed(); return; }
        ModernList list = List_(new[] { "Qué", "Antes", "Ahora", "Cambio" }, new[] { 260, 150, 150, 130 }, 1, 0, 6, 720); Right_(list, 2);
        foreach (SpeedRow one in made.Rows) { ListViewItem row = Row_(one.Name, one, ""); Cell(row, SpeedBook.Say(one.Id, one.Before), one.Before, "Ink"); Cell(row, SpeedBook.Say(one.Id, one.Now), one.Now, "Ink"); Cell(row, one.Verdict == "Mejor" ? "+" + one.Change + " %" : one.Verdict == "Peor" ? one.Change + " %" : one.Verdict == "Igual" ? "Igual" : "—", one.Change ?? 0, one.Verdict == "Mejor" ? "Accent" : one.Verdict == "Peor" ? "Warn" : "Muted"); list.Items.Add(row); }
        string text = !made.Before.HasValue ? "Es tu primera prueba: con la próxima te muestro qué cambió." : made.Changed ? "Comparo con la prueba del " + Day_(made.Before.Value, "d/M/yyyy") + ", la última antes de los cambios que hiciste con la app." : "Comparo con tu primera prueba, del " + Day_(made.Before.Value, "d/M/yyyy") + ".";
        text += " Las diferencias chicas son normales de una vez a otra. Optimizar libera a la PC de trabajo de fondo: no hace más rápidas las piezas."; if (made.Battery) text += " Una de las pruebas se hizo a batería, y así Windows frena el procesador."; if (Ask("Prueba de velocidad", text, "Medir de nuevo", "Cerrar", list, 770)) RunSpeed();
    }
    private void RunSpeed()
    {
        if (game != null) { statusText.Text = "Cerrá el juego antes de medir: se llevaría toda la PC."; return; } Do("Midiendo la velocidad…", () => SpeedBook.Measure(folder, Say), made => { ToolsAgain(); statusText.Text = "Listo: medí la velocidad de tu PC."; ShowSpeed(); });
    }

    // ---- Modo trabajo

    private static readonly double[] workHours = { 1, 2, 4, 8, 0 };
    private void ShowWork()
    {
        if (work != null) { EndWork(); return; } if (game != null) { statusText.Text = "Ahora está el modo juego: cerrá el juego primero."; return; } List<WorkChoice> some = WorkMode.Choices(); if (some.Count == 0) { Tell("Modo trabajo", "Abrí primero los programas con los que vas a trabajar y volvé acá."); return; }
        int hours = 1; bool silence = true; var picked = new List<WorkChoice>(); Panel panel = Sheet(620, 360); panel.Controls.AddRange(new Control[] { Word_("Durante", 0, 6, 90), Pick_("Durante", new[] { "1 hora", "2 horas", "4 horas", "8 horas", "Hasta que lo apague" }, 1, 100, 0, 220, at => hours = at), Mark_("Silenciar los avisos de Windows", true, 0, 42, on => silence = on) });
        ModernList list = List_(new[] { "Programa", "Memoria que usa" }, new[] { 420, 160 }, 1, 0, 9, 620); list.CheckBoxes = true; list.SetBounds(0, S(80), S(620), S(280)); foreach (WorkChoice one in some) { var row = new ListViewItem(one.Name) { Tag = one, ToolTipText = one.Path }; Cell(row, Data.Size(one.Bytes), one.Bytes, null); list.Items.Add(row); } panel.Controls.Add(Picks(list, picked));
        if (!Ask("Modo trabajo", "Marcá los programas que vas a usar. Los demás esperan su turno sin cerrarse, y al terminar vuelve todo a como estaba. La música o una llamada pueden cortarse si no las marcás.", "Empezar", "Cancelar", panel, 670)) return; if (picked.Count == 0) { statusText.Text = "No marcaste ningún programa: no cambié nada."; return; }
        workSwept = DateTime.Now; Do("Empezando el modo trabajo…", () => new WorkMode(folder).Start(picked.ConvertAll(one => one.Path), workHours[Math.Max(0, hours)], silence), made => { work = made; SyncTools(); ToolsAgain(); statusText.Text = "Modo trabajo: frené " + made.Quieted + " programas" + (made.Until.HasValue ? " hasta las " + made.Until.Value.ToString("HH:mm") : "") + ". Lo terminás desde Herramientas."; });
    }
    private void EndWork()
    {
        if (work == null) return; work = null; try { new WorkMode(folder).Stop(); } catch (Exception fault) { statusText.Text = "No pude deshacer el modo trabajo: " + fault.Message; return; } SyncTools(); ToolsAgain(); statusText.Text = "Terminó el modo trabajo: dejé todo como estaba.";
    }

    // ---- Cámara, micrófono y ubicación

    private void ShowConsent() { List<AppInfo> some = apps ?? new List<AppInfo>(); Do("Mirando quién usó la cámara, el micrófono y la ubicación…", () => Consent.Read(some), ConsentDialog); }
    private void ConsentDialog(List<ConsentUse> all)
    {
        // Lo que nunca los usó ocupa lugar sin decir nada, salvo que ya le hayas quitado el acceso.
        List<ConsentUse> uses = all.Where(one => one.Last.HasValue || !one.Allowed).OrderByDescending(one => one.Now).ThenByDescending(one => one.Last ?? DateTime.MinValue).ToList(); if (uses.Count == 0) { Tell("Cámara, micrófono y ubicación", "Windows no anotó que algún programa los haya usado."); return; }
        ModernList list = List_(new[] { "Programa", "Qué usa", "Última vez", "Acceso" }, new[] { 280, 110, 150, 200 }, -1, 0, Math.Min(10, uses.Count), 780); ConsentUse use = null;
        foreach (ConsentUse one in uses) { ListViewItem row = Row_(one.Name, one, one.Path); Cell(row, Consent.NameOf(one.Kind), null, "Ink"); Cell(row, one.Now ? "Ahora mismo" : one.Last.HasValue ? Day_(one.Last.Value, "d/M/yyyy HH:mm") : "—", one.Last ?? DateTime.MinValue, one.Now ? "Warn" : "Ink"); Cell(row, !one.Allowed ? "Quitado" : one.Desktop ? "Permitido (de escritorio)" : "Permitido", null, one.Allowed ? "Ink" : "Accent"); list.Items.Add(row); }
        if (!Ask("Cámara, micrófono y ubicación", "Elegí uno para quitarle el acceso o devolvérselo. A los programas de escritorio, como un navegador, Windows solo se lo quita a todos juntos.", "Cambiar el acceso", "Cerrar", Single<ConsentUse>(list, one => use = one), 830)) return; string what = Idioma.T(Consent.NameOf(use.Kind)).ToLower(); bool allow = !use.Allowed;
        if (use.Desktop && !Ask(allow ? "Devolver el acceso a todos" : "Quitar el acceso a todos", allow ? "Vuelven a poder usarlo todos los programas de escritorio (" + what + ")." : "Ningún programa de escritorio va a poder usarlo (" + what + "): tampoco el navegador, ni los de videollamadas o de voz de los juegos. Se devuelve desde acá mismo.", allow ? "Devolver" : "Quitar", "Cancelar", null, 468)) return;
        try { Consent.Set(use.Kind, use.Id, allow); } catch (Exception fault) { Tell("No salió", fault.Message); return; } string done = allow ? "Listo: devolví el acceso (" + what + ")." : "Listo: quité el acceso (" + what + "). Si el programa está abierto, cerralo y abrilo de nuevo."; List<AppInfo> some = apps ?? new List<AppInfo>(); Do(done, () => Consent.Read(some), again => { statusText.Text = done; ConsentDialog(again); });
    }

    // ---- Controladores

    private void CheckDrivers()
    {
        Do("Revisando los controladores…", () => { List<BadDevice> made = BadDevice.Read(); made.AddRange(OldDrivers.Read()); return made; }, made => { if (made.Count > 0) ShowDevices(made); else Tell("Dispositivos y controladores", "Todas las piezas andan bien y ningún controlador importante tiene más de cuatro años."); });
    }

    // ---- Borrado seguro

    private void PickErase()
    {
        int what = 0; Panel panel = Sheet(440, 34); panel.Controls.Add(Pick_("Qué borrar", new[] { "Archivos sueltos", "Una carpeta entera" }, 0, 0, 0, 300, at => what = at)); if (!Ask("Borrado seguro", "Escribo encima del contenido y recién ahí lo borro. No pasa por la Papelera ni por la cuarentena: no hay vuelta atrás.", "Elegir…", "Cancelar", panel, 500)) return; var paths = new List<string>(); string title = Idioma.T("Elegí qué borrar para siempre");
        if (what == 0) { using (var pick = new OpenFileDialog { Multiselect = true, Title = title, DereferenceLinks = false }) if (pick.ShowDialog(this) == DialogResult.OK) paths.AddRange(pick.FileNames); } else using (var pick = new FolderBrowserDialog { Description = title, ShowNewFolderButton = false }) if (pick.ShowDialog(this) == DialogResult.OK) paths.Add(pick.SelectedPath); if (paths.Count > 0) CountErase(paths);
    }
    private void CountErase(List<string> paths)
    {
        var by = new Eraser(folder); foreach (string one in paths) { string why = by.Block(one); if (why.Length > 0) { Tell("No salió", "No puedo borrar «" + Path.GetFileName(one) + "»: " + why + "."); return; } } bool sure = false; Do("Contando los archivos…", () => { sure = Eraser.Sure(paths, Disks.Fixed()); return Eraser.Files(paths); }, files => EraseDialog(paths, files, sure));
    }
    private void EraseDialog(List<string> paths, List<EraseFile> files, bool sure)
    {
        ModernList list = List_(new[] { "Archivo", "Tamaño" }, new[] { 560, 100 }, 1, 0, Math.Min(8, Math.Max(1, files.Count)), 700); list.EmptyText = "La carpeta está vacía."; foreach (EraseFile one in files.Take(200)) { var row = new ListViewItem(one.Path) { Tag = one, ToolTipText = one.Path }; Cell(row, Data.Size(one.Bytes), one.Bytes, null); list.Items.Add(row); }
        string text = "Voy a borrar " + Files_(files.Count) + " (" + Data.Size(files.Sum(one => one.Bytes)) + ") y no se van a poder recuperar." + (files.Count > 200 ? " Muestro los primeros 200." : ""); if (!sure) text += "\n\nEstán en un SSD o en un disco que no reconozco: ahí el propio disco decide dónde escribe y pueden quedar restos. Si es algo muy delicado, lo que de verdad protege es cifrar el disco.";
        if (!Ask("¿Borrar para siempre?", text, "Borrar para siempre", "Cancelar", list, 750, true)) return;
        Do("Borrando…", () => new Eraser(folder).Run(paths, Say), done => { string say = "Borré " + Files_(done.Done) + " (" + Data.Size(done.Bytes) + ")."; if (done.Failed.Count > 0) say += " Quedaron " + done.Failed.Count + " sin borrar: " + Path.GetFileName(done.Failed[0].Path) + ", " + Idioma.T(done.Failed[0].Reason) + "."; statusText.Text = say; });
    }

    // ---- Ordenar carpetas

    private void ShowTidy()
    {
        var by = new Tidier(folder); TidyRecord last = by.History().FirstOrDefault(); var options = new List<string> { "Ordenar Descargas", "Ordenar el Escritorio" }; if (last != null) options.Add(Idioma.T("Deshacer lo último:") + " " + Path.GetFileName(last.Folder) + ", " + Day_(last.Date, "d/M HH:mm") + " (" + last.Count + ")");
        int what = 0, how = 0; Panel panel = Sheet(480, 80); panel.Controls.AddRange(new Control[] { Word_("Qué hacer", 0, 6, 100), Pick_("Qué hacer", options, 0, 110, 0, 370, at => what = at), Word_("Agrupar", 0, 50, 100), Pick_("Agrupar", new[] { "Por tipo", "Por tipo y mes" }, 0, 110, 44, 370, at => how = at) });
        if (!Ask("Ordenar una carpeta", "Junto los archivos sueltos en carpetas: Imágenes, Videos, Documentos… Los accesos directos, las carpetas y lo que se está bajando quedan donde están.", "Seguir", "Cancelar", panel, 530)) return;
        if (what == 2) { Do("Volviendo cada archivo a su lugar…", () => by.Undo(last.Id, Say), done => { ToolsAgain(); statusText.Text = "Listo: " + done.Done + " archivos volvieron a su lugar." + (done.Gone > 0 ? " " + done.Gone + " ya no estaban." : "") + (done.Failed > 0 ? " " + done.Failed + " están en uso: probá de nuevo." : ""); }); return; }
        string path = what == 1 ? Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory) : new Cleaner(folder).downloads; List<TidyMove> plan; try { plan = by.Plan(path, how == 1, DateTime.Now); } catch (Exception fault) { Tell("No salió", fault.Message); return; } TidyDialog(path, plan);
    }
    private void TidyDialog(string path, List<TidyMove> plan)
    {
        if (plan.Count == 0) { statusText.Text = "Esa carpeta ya está ordenada: no hay archivos sueltos para mover."; return; } ModernList list = List_(new[] { "Archivo", "Va a", "Tamaño" }, new[] { 380, 180, 90 }, 2, 0, 10, 700); list.CheckBoxes = true; var picked = new List<TidyMove>();
        foreach (TidyMove one in plan.OrderBy(x => x.Place).ThenBy(x => x.Name)) { var row = new ListViewItem(one.Name) { Tag = one, ToolTipText = one.Name, Checked = true }; row.SubItems.Add(one.Place); Cell(row, Data.Size(one.Bytes), one.Bytes, null); list.Items.Add(row); }
        if (!Ask("Esto es lo que movería", "Son " + Files_(plan.Count) + " de " + path + ". Desmarcá lo que quieras dejar. Se deshace desde acá mismo.", "Ordenar", "Cancelar", Picks(list, picked), 750) || picked.Count == 0) return;
        Do("Ordenando…", () => new Tidier(folder).Run(path, picked, Say), done => { ToolsAgain(); statusText.Text = "Listo: ordené " + done.Done + " archivos." + (done.Failed > 0 ? " " + done.Failed + " están en uso y quedaron donde estaban." : ""); });
    }

    // ---- Tareas programadas

    private static readonly string[] choreDays = { "Todos los días", "De lunes a viernes", "Lunes", "Martes", "Miércoles", "Jueves", "Viernes", "Sábado", "Domingo", "Hoy, una sola vez", "Mañana, una sola vez" };
    private static int[] DaysOf(int at) { return at == 0 ? new[] { 0, 1, 2, 3, 4, 5, 6 } : at == 1 ? new[] { 1, 2, 3, 4, 5 } : at >= 9 ? new int[0] : new[] { at == 8 ? 0 : at - 1 }; }
    // Devuelve si hay que mostrarlo de nuevo, con el cambio hecho.
    private bool ShowChores()
    {
        Fresh(); List<Hashtable> some = Chores.All(settings); int what = 0, when = 0, hour = 22, minute = 6; Hashtable chosen = null; bool removed = false; Panel panel = Sheet(640, 300); DateTime now = DateTime.Now;
        ModernButton remove = Button_("Quitar la elegida", 0xE738, () => { if (chosen == null) return; Chores.Remove(folder, Read_.Text(chosen["Id"])); removed = true; panel.FindForm().Close(); }, 0); remove.Location = new Point(0, S(92)); remove.Enabled = some.Count > 0;
        ModernList list = List_(new[] { "Tarea", "Cuándo", "Próxima vez" }, new[] { 210, 210, 170 }, -1, 0, 5, 640); list.SetBounds(0, S(136), S(640), S(164)); list.EmptyText = "Todavía no hay tareas."; foreach (Hashtable one in some) { DateTime? next = Chores.Next(one, now); var row = new ListViewItem(Chores.NameOf(Read_.Text(one["Que"]))) { Tag = one }; row.SubItems.Add(Idioma.T(Chores.Days(one)) + ", " + Read_.Text(one["Hora"])); Cell(row, next.HasValue ? Day_(next.Value, "d/M/yyyy HH:mm") : "—", next ?? DateTime.MaxValue, null); list.Items.Add(row); }
        panel.Controls.AddRange(new Control[] { Word_("Qué", 0, 6, 80), Pick_("Qué", Chores.Names, 0, 90, 0, 260, at => what = at), Word_("Cuándo", 0, 50, 80), Pick_("Cuándo", choreDays, 0, 90, 44, 260, at => when = at), Word_("A las", 370, 50, 50), Pick_("Hora", Enumerable.Range(0, 24).Select(one => one.ToString("00")), 22, 430, 44, 90, at => hour = at), Pick_("Minutos", Enumerable.Range(0, 12).Select(one => (5 * one).ToString("00")), 6, 530, 44, 90, at => minute = at), remove, Single<Hashtable>(list, one => chosen = one) });
        bool add = Ask("Programar tareas", "Funcionan mientras esté abierta o en la bandeja. Antes de apagar o suspender te aviso un minuto antes, para que puedas cancelarlo; si estás jugando, no lo hago.", "Agregar", "Cerrar", panel, 690);
        if (removed) { Fresh(); SyncTools(); statusText.Text = "Listo: quité esa tarea."; return true; } if (!add) return false; string id = Chores.Ids[what], time = hour.ToString("00") + ":" + (5 * minute).ToString("00"), date = when == 9 ? now.ToString("yyyy-MM-dd") : when == 10 ? now.AddDays(1).ToString("yyyy-MM-dd") : "";
        if (when == 9 && now.Date.AddMinutes(60 * hour + 5 * minute) <= DateTime.Now) { Tell("No salió", "Esa hora de hoy ya pasó. Elegí otra, o «Mañana, una sola vez»."); return true; } if (id == "Partidas" && !SavePlan.Read(folder).Ready) { Tell("No salió", "Primero elegí los juegos y el disco en «Copia de partidas»."); return true; }
        Chores.Add(folder, id, time, DaysOf(when), date); Fresh(); if (!On("Bandeja")) Pilot(true); SyncTools(); statusText.Text = "Listo: tarea agregada."; return true;
    }
    private void RunChore(string what)
    {
        if (what == "Limpiar") Work("Limpieza programada…", "No pude limpiar", () => new AutoClean(folder).Run("Programada", Say), done => { Fresh(); string text = AutoClean.Say(done); Balloon("Limpieza programada", text, "Inicio"); Analyze(null, text); });
        else if (what == "Partidas") AutoSaves(); else if (what == "Apagar" || what == "Suspender") powerTask = what;
        else if (what == "Analizar")
        {
            NetReport net = network; Quiet("programada", () => Checkup.Run(folder, net, why => Fault("diagnóstico", why)), rows =>
            {
                if (rows.Count == 0) return; findings = rows; findingsTime = DateTime.Now; FillDiag(); Badges(); Score_(); int watch = DiagCount(); Finding first = rows.Find(one => one.State == "Mal") ?? rows.Find(one => one.State == "Mirar");
                Balloon("Revisé tu PC", watch == 0 ? "No veo problemas." : "Hay " + watch + (watch == 1 ? " cosa" : " cosas") + " para mirar: " + first.Name + ". Tocá para ver el detalle.", "Diagnóstico");
            });
        }
    }
    // Un minuto para arrepentirse. No obliga a cerrar: si un programa tiene algo sin guardar, Windows lo pregunta.
    private void PowerCount(string what, string why = "Es la tarea que programaste.")
    {
        bool off = what == "Apagar"; int left = 60; TextLabel label = Maker.Label("60", Font_("Title"), "accent", true); bool go;
        // Puede aparecer mientras escribís: Enter y la barra espaciadora tienen que cancelar, no apagar.
        label.VisibleChanged += delegate { Form window = label.FindForm(); if (window != null && window.CancelButton != null) { window.AcceptButton = null; window.ActiveControl = (Control)window.CancelButton; } };
        using (var clock = new System.Windows.Forms.Timer { Interval = 1000 })
        {
            clock.Tick += delegate { left--; Form window = label.FindForm(); if (window == null) return; if (!window.TopMost) window.TopMost = true; label.Text = left.ToString(); if (left <= 0) { clock.Stop(); window.DialogResult = DialogResult.OK; } }; clock.Start();
            go = Ask(off ? "Voy a apagar la PC" : "Voy a suspender la PC", Idioma.T(why) + " " + Idioma.T(off ? "Guardá lo que tengas abierto. Segundos que faltan:" : "Segundos que faltan:"), off ? "Apagar ahora" : "Suspender ahora", "Cancelar", label, 468);
        }
        if (!go) { statusText.Text = off ? "No apago la PC." : "No suspendo la PC."; return; } power(off);
    }
    private static void PowerDown(bool off) { if (off) AppRules.Launch("shutdown.exe", "/s /t 0"); else Application.SetSuspendState(PowerState.Suspend, false, false); }

    // ---- Informe mensual

    private void SaveMonth()
    {
        string path = null; using (var pick = new SaveFileDialog { Filter = Idioma.T("Página web (*.html)|*.html"), FileName = Idioma.T("Informe de la PC") + " " + DateTime.Now.ToString("yyyy-MM") + ".html" }) if (pick.ShowDialog(this) == DialogResult.OK) path = pick.FileName; if (path == null) return;
        Do("Armando el informe…", () => { File.WriteAllText(path, MonthData.Read(folder).Page(), new UTF8Encoding(true)); return true; }, done => { statusText.Text = "Guardé el informe y te lo abro. Desde el navegador lo podés imprimir o guardar como PDF."; Launch(path); });
    }

    // ---- El reloj del modo trabajo y de las tareas. Anda solo si hace falta; el de los límites es otro.

    private void StartTools()
    {
        toolTimer.Tick += delegate { if (toolBusy) return; toolBusy = true; try { ToolTick(); } catch (Exception why) { Fault("herramientas", why); } finally { toolBusy = false; } };
        // Si la app se cortó en medio del modo trabajo, se deja todo como estaba.
        Quiet("trabajo-viejo", () => work == null && new WorkMode(folder).Stop(), done => SyncTools()); SyncTools();
    }
    private void EndTools() { toolTimer.Stop(); if (work != null) { work = null; try { new WorkMode(folder).Stop(); } catch (Exception) { } } }
    private void SyncTools() { if (work != null || aiWait != null || Chores.All(settings).Count > 0) toolTimer.Start(); else toolTimer.Stop(); }
    private void ToolTick()
    {
        if (IsDisposed) return;
        if (work != null)
        {
            if (work.Until.HasValue && work.Until.Value <= DateTime.Now) { EndWork(); Balloon("Terminó el modo trabajo", "Dejé todo como estaba.", "Herramientas"); }
            else if ((DateTime.Now - workSwept).TotalMinutes >= 2) { workSwept = DateTime.Now; Quiet("trabajo", () => new WorkMode(folder).Sweep(), now => { if (work != null && now != null) work = now; }); }
        }
        if (aiWait != null) AiTick();
        // Jugando o en medio de otro trabajo, las tareas esperan.
        if (game != null || working) return; foreach (string one in Chores.Take(folder, DateTime.Now)) RunChore(one); if (powerTask.Length > 0 && !working) { string what = powerTask; powerTask = ""; PowerCount(what); } Fresh(); SyncTools();
    }

    // Lo que sigue a una partida de cinco minutos o más.
    private void AfterGame(GameEnd done, int fps, int low, int cpu, int memory, int quieted) { AutoSaves(); GeminiReview("partida", 0, new AskSession { Name = done.Name, Minutes = done.Minutes, Fps = fps, Low = low, Cpu = cpu, Memory = memory, Quieted = quieted }); }
}
