// Versiones nuevas en la ventana en C#: buscar, avisar, instalar, volver a la anterior y pasar la instalación a tu cuenta. El motor es Actualizador.cs.
using System;
using System.Collections;
using System.Diagnostics;
using System.Drawing;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;

public sealed partial class MainWindow
{
    private readonly System.Windows.Forms.Timer updateTimer = new System.Windows.Forms.Timer { Interval = 60000 }; private Update update; private Task<Update> finding; private Task<string> probe; private bool findManual, updateLater, updateAsked;
    private DateTime updateAt, updateNext, updateMissAt; private string updateFound = "", updateMiss = ""; private Panel updateBox; private TextLabel updateTitle, updateText; private const string NoWait = "Esperá a que termine lo que estoy haciendo.";

    // Se ve en todas las páginas y cuenta los segundos, para que puedas decir «Más tarde».
    private Panel BuildUpdate()
    {
        updateBox = Maker.Box(DockStyle.Top, 98, "page"); updateBox.Padding = Pad(32, 18, 32, 0); updateBox.Visible = false; CardPanel card = Maker.Card(16, "accent"); card.Dock = DockStyle.Fill; card.Height = S(80); updateTitle = Maker.Label("", Font_("Strong"), "", true); updateText = Maker.Label("", Font_("Small"), "muted", true);
        FlowLayoutPanel side = Maker.Flow(DockStyle.Right); ModernButton go = Main_("Actualizar ahora", 0xE896, () => InstallUpdate(true)); go.Margin = Pad(8, 0, 0, 0); side.Controls.AddRange(new Control[] { Button_("Qué trae", 0xE946, PendingNotes, 0), Button_("Más tarde", 0, UpdateLater, 8), go });
        // El lugar crece con su texto. Cambiado en medio del acomodo, se le cortaba el borde.
        Maker.UpdateRoom = need => { int room = need + S(18); if (updateBox.Height == room) return; if (!IsHandleCreated) { updateBox.Height = room; return; } Back(() => { if (updateBox.Height != room) updateBox.Height = room; }); };
        Maker.Banner(card, ((char)0xE896).ToString(), Font_("IconBig"), updateTitle, updateText, side); updateBox.Controls.Add(card); return updateBox;
    }

    // ---- Al abrirse: cómo salió la última, y a mirar si hay otra

    private void StartUpdates()
    {
        updateTimer.Tick += delegate { Try_("cada minuto", () => { OwnPace(); OwnMemory(); StartRelay(); UpdateTick(); }); }; UpdateEnd end = new Updates(folder).Outcome(); System.Version mine;
        // Si dice que salió bien pero sigo siendo la de antes, cuenta como falla: si no, me actualizaría una y otra vez.
        if (end != null && end.Ok && System.Version.TryParse(version, out mine) && mine < new System.Version(end.Version)) { end.Ok = false; end.Message = "Los archivos no cambiaron."; }
        if (end != null && end.Ok) { Put("ActualizacionFallida", null); afterText = "Me actualicé a la versión " + version + "."; string[] one = Updates.Done(News, version, !string.IsNullOrEmpty(settings["VersionOmitida"] as string)); SendNote(one[0], one[1]); }
        else if (end != null) { Put("ActualizacionFallida", new Hashtable { { "Version", end.Version }, { "Fecha", DateTime.Now.ToString("o") }, { "Ocupado", end.Busy } }); string when = end.Busy ? "más tarde." : "en 3 días."; afterText = "No pude instalar la versión " + end.Version + ": " + end.Message + " Vuelvo a probar " + when; SendNote("No pude instalar la versión " + end.Version, end.Message + " Sigo en la " + version + " y vuelvo a probar " + when); }
        updateTimer.Start(); UpdateTick();
    }
    private DateTime countNext;
    // Si no hay internet o el servidor no contesta, prueba más tarde sin decir nada.
    private void CountMe()
    {
        if (!Live || Updates.Testing || Launcher.Length == 0 || exiting || DateTime.Now < countNext) return; countNext = DateTime.Now.AddHours(1); Fresh(); if (!On("ContarVersion")) return; var by = new Updates(folder); if (!by.CountDue(version, DateTime.Now)) return;
        string mine = version; ThreadPool.QueueUserWorkItem(delegate { try { by.Count(mine, DateTime.Now); } catch (Exception) { } });
    }
    private void UpdateTick()
    {
        CountMe();
        if (finding != null) { Found(); return; } if (update != null) { InstallUpdate(false); if (update == null || updateAt != DateTime.MinValue || updateAsked) return; }
        // Con «Actualizarme sola» apagado también miro: la ofrezco, y la instala quien usa la PC. Si una queda esperando y sale otra, vale la última.
        if (Launcher.Length == 0 || exiting) return; string known = update != null ? update.Version : version;
        if (probe != null)
        {
            if (!probe.IsCompleted) return; string at = probe.Status == TaskStatus.RanToCompletion ? probe.Result ?? "" : ""; probe = null; updateTimer.Interval = 60000; Fresh();
            if (Updates.Newer(at, known, settings["ActualizacionFallida"] as Hashtable, settings["VersionOmitida"] as string)) { if (update != null) { update = null; UpdateBanner(); } updateFound = at.Substring(at.LastIndexOf("/v", StringComparison.Ordinal) + 2); LookForUpdate(false, false, false); } return;
        }
        // Cada 5 minutos, y apenas se abre. La pregunta es mínima: lo demás arranca solo si hay una versión nueva.
        if (DateTime.Now < updateNext) return; updateNext = DateTime.Now.AddSeconds(295); probe = ReleaseProbe.Latest(Updates.Site + "/releases/latest"); updateTimer.Interval = 2000;
    }

    // La búsqueda y la descarga van en otro hilo, aparte de los trabajos de limpieza.
    private void LookForUpdate(bool asked, bool move, bool back)
    {
        if (finding != null) return; if (update != null && !back) { updateLater = false; UpdateBanner(); return; } Fresh(); var ask = new UpdateAsk { Exe = Launcher, Version = version, Force = asked, Failed = settings["ActualizacionFallida"] as Hashtable, Move = move, Skipped = settings["VersionOmitida"] as string ?? "" }; var by = new Updates(folder);
        findManual = asked; finding = Task.Factory.StartNew(() => back ? by.FindBack(ask) : by.Find(ask), TaskCreationOptions.LongRunning); updateTimer.Interval = 1000; updateTimer.Start(); if (asked) statusText.Text = back ? "Bajando la versión anterior…" : move ? "Bajando el instalador…" : "Buscando versiones nuevas…";
    }
    private void Found()
    {
        if (!finding.IsCompleted) return; Task<Update> done = finding; finding = null; updateTimer.Interval = 60000; Trim();
        if (done.Status != TaskStatus.RanToCompletion || done.Result == null)
        {
            // Encontré la versión pero no la pude bajar: espero un poco más antes de volver a probar. Si mientras tanto vuelve el guardián, que pruebe en una hora y no en seis.
            string why = done.Exception == null ? "" : done.Exception.GetBaseException().Message; updateNext = DateTime.Now.AddMinutes(15); if (updateFound.Length > 0) { updateMiss = updateFound; updateMissAt = DateTime.Now; }
            if (why.Contains("(403)") || why.Contains("(429)")) why = "GitHub recibió demasiadas consultas desde tu conexión. Probá de nuevo en una hora."; if (findManual) statusText.Text = "No pude buscar versiones nuevas: " + why; return;
        }
        Update made = done.Result;
        if (made.State == "Descargada")
        {
            update = made; updateLater = false; updateAt = DateTime.MinValue;
            // La que dejo atrás no se vuelve a instalar sola: solo una más nueva que ella.
            if (made.Back) { Put("VersionOmitida", made.From); statusText.Text = "Vuelvo a la versión " + made.Version + "…"; InstallUpdate(true); return; } if (findManual) statusText.Text = ""; if (made.Move) { InstallUpdate(true); return; } UpdateBanner(); InstallUpdate(false);
        }
        else if (made.State == "SinAnterior") statusText.Text = "No hay una versión anterior firmada a la que volver. Las firmadas empiezan en la 2.6.0."; else if (made.State == "NoMsi") statusText.Text = "Instalada con el MSI no puedo volver a una versión anterior: Windows Installer no lo permite."; else if (findManual) statusText.Text = made.State == "SinVersion" ? "Esta copia no tiene número de versión." : "Tenés la última versión (" + version + ").";
    }

    // Instala la versión publicada antes de esta, por si la nueva trajo un problema.
    private void GoBack()
    {
        if (Launcher.Length == 0) { statusText.Text = "Volver a otra versión funciona solo desde el programa compilado."; return; } if (finding != null || working) { statusText.Text = NoWait; return; }
        if (!Ask("Volver a la versión anterior", "Bajo la versión anterior a la " + version + ", compruebo que la haya firmado el autor, me cierro, la instalo y vuelvo.\n\nTus ajustes y la cuarentena quedan igual. No vuelvo a instalar sola la " + version + ": solo una versión más nueva que ella.", "Volver", "Cancelar", null, 520)) return; update = null; UpdateBanner(); LookForUpdate(true, false, true);
    }
    private bool ForAll() { if (Launcher.Length == 0) return false; InstallKind kind = Updates.Installed(Launcher); return kind.Kind == "Inno" && kind.All; }
    // Cambia «para todos los usuarios» por «solo para mi cuenta», que se actualiza sin permiso de administrador.
    private void MoveInstall()
    {
        if (finding != null || working) { statusText.Text = NoWait; return; }
        if (!Ask("Actualizarme sin pedir permiso", "Hoy estoy instalada para todos los usuarios, y por eso Windows te pide permiso en cada versión.\n\nMe instalo solo para tu cuenta y quito la otra copia. Tus ajustes y la cuarentena quedan igual. Windows te pide permiso esta única vez.\n\nSi otra cuenta de esta PC me usa, ahí voy a dejar de estar. Y si me fijaste en la barra de tareas, tenés que fijarme de nuevo.", "Cambiar", "Cancelar", null, 520)) return; update = null; UpdateBanner(); LookForUpdate(true, true, false);
    }

    // ---- Instalarla apenas estoy libre. Si trabajo, hay algo en pantalla completa o me estás usando, espero y vuelvo a mirar cada 5 segundos.
    // Desde la bandeja es inmediato, salvo que Windows tenga que pedir permiso: ahí aviso y espero.

    private static bool NeedsAdmin(Update one) { return (one.All || one.Kind == "Msi") && Raised.Prompts(); }
    // Instalada para todos, Windows pide permiso en cada versión. Si nadie más usa la PC, ese permiso se aprovecha para pasarme a tu cuenta: es el último, y desde ahí me actualizo sola. Si la vez anterior falló, va por el camino de siempre.
    private bool Moves(Update one) { return one.Kind == "Inno" && one.All && !one.Back && On("ActualizarSolo") && settings["ActualizacionFallida"] == null && NeedsAdmin(one) && Updates.OnlyUser(); }
    // Me estás usando si hay un diálogo abierto, o si mi ventana está adelante y tocaste el teclado o el mouse hace menos de un minuto.
    private bool InUse() { foreach (Form one in Application.OpenForms) if (one.Modal) return true; if (askKind == "pregunta" || askKind == "clave") return true; return WindowState != FormWindowState.Minimized && Form.ActiveForm != null && Presence.IdleSeconds() < 60; }
    // El globo que la ofrece desde la bandeja, una vez por día.
    private void Offer_(Update one)
    {
        if ((DateTime.Now - updateNotice).TotalHours < 24) return; updateNotice = DateTime.Now; Balloon("Hay una versión nueva", "La versión " + one.Version + " está lista. Tocá para ver qué trae e instalarla." + (Moves(one) ? " Windows te pide permiso por última vez: después me actualizo sola." : ""), "");
    }
    private void InstallUpdate(bool asked)
    {
        if (update == null || exiting) return; Update one = update; asked |= updateAsked;
        if (working) { StopCount(); if (asked && !updateAsked) { updateAsked = true; statusText.Text = "Termino lo que estoy haciendo y me actualizo."; } return; }
        if (!asked)
        {
            if (Hushed() || Activity.Hold(DateTime.Now)) { StopCount(); return; } Fresh();
            // Apagado, no la instalo sola: con la ventana abierta está el cartel; desde la bandeja, un aviso por día.
            if (!On("ActualizarSolo")) { StopCount(); updateTimer.Interval = 60000; if (!Visible) Offer_(one); return; }
            if (Visible) { if (updateLater || InUse()) { StopCount(); return; } if (updateAt == DateTime.MinValue) { updateAt = DateTime.Now.AddSeconds(10); updateTimer.Interval = 1000; } int left = (int)Math.Ceiling((updateAt - DateTime.Now).TotalSeconds); if (left > 0) { UpdateSays(left); return; } }
            else if (NeedsAdmin(one)) { StopCount(); Offer_(one); return; }
        }
        updateAsked = false; update = null; StopCount(); string reopen = Visible || opening ? "" : "--bandeja"; if (Moves(one)) one.Move = true;
        // Queda a la vista mientras se instala, con la app cerrada; el de cómo salió lo reemplaza. Si algo la frena, se borra a los 10 minutos.
        Toast.Show(folder, Idioma.T((one.Back ? "Volviendo a la versión " : "Actualizando a la versión ") + one.Version + "…"), Idioma.T(NeedsAdmin(one) ? "Me cierro, la instalo y vuelvo. Windows te pide permiso." : "Me cierro, la instalo y vuelvo. Tarda unos segundos."), "version", Launcher, picture, 10);
        try { int id; using (Process me = Process.GetCurrentProcess()) id = me.Id; Installs(one, reopen, id, asked); } catch (Exception fault) { Toast.Hide("version"); UpdateBanner(); statusText.Text = "No pude instalar la versión " + one.Version + ": " + fault.Message; return; } Exit();
    }
    // Aparte, para que una prueba no instale nada.
    private Action<Update, string, int, bool> installer = null; private void Installs(Update one, string reopen, int id, bool asked) { if (installer != null) installer(one, reopen, id, asked); else new Updates(folder).Start(one, Launcher, reopen, id, asked); }

    private void UpdateBanner()
    {
        if (trayUpdate != null) trayUpdate.Visible = update != null; if (updateBox == null) return; Maker.Show(updateBox, update != null && !updateLater); if (update == null) return; if (trayUpdate != null) trayUpdate.Text = Idioma.T("Instalar la versión " + update.Version); updateTitle.Text = "Está lista la versión " + update.Version; UpdateSays(0);
    }
    // left: segundos que faltan para instalarla sola; 0 si no hay cuenta.
    private void UpdateSays(int left)
    {
        string text = "Me cierro, la instalo y vuelvo. " + (Moves(update) ? "Windows te pide permiso por última vez: después me actualizo sola." : NeedsAdmin(update) ? "Windows te pide permiso." : "Tarda unos segundos."); updateText.Text = left > 0 ? "Empiezo en " + left + " s. " + text : updateLater || !On("ActualizarSolo") ? text : "Apenas dejes de usarme la instalo sola. " + text;
    }
    private void StopCount() { updateAt = DateTime.MinValue; updateTimer.Interval = update != null ? 5000 : 60000; if (update != null) UpdateSays(0); }
    private void UpdateLater()
    {
        if (update == null) return; updateLater = true; StopCount(); UpdateBanner(); if (!On("ActualizarSolo")) { statusText.Text = "Bueno. Cuando quieras, la instalás desde Ajustes con «Buscar ahora»."; return; } statusText.Text = On("Bandeja") && !NeedsAdmin(update) ? "Bueno. La instalo cuando cierres la ventana y me quede en la bandeja." : "Bueno. La instalo la próxima vez que me abras.";
    }
    private void PendingNotes()
    {
        if (update == null) return; string text = Updates.Body(update.Notes); if (Ask("Qué trae la versión " + update.Version, text.Length > 0 ? text : "Esta versión no trae una descripción.", "Actualizar ahora", "Cerrar", null, 620)) InstallUpdate(true);
    }
}
