using System;
using System.Collections;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Windows.Forms;

// Arranque escalonado, copia de controladores, límite de subida y el resumen de lo que hice sola, en la ventana.
public sealed partial class MainWindow
{
    // ---- Arranque escalonado

    private List<PacedEntry> paced = new List<PacedEntry>(); private ModernButton startLater; private ToolStripItem startMenuLater;
    private bool IsPaced(StartupEntry one) { return one != null && !one.On && Paced.Has(paced, one.Mark); }
    private void ReadPaced() { try { paced = Paced.Read(folder); } catch (Exception) { paced = new List<PacedEntry>(); } }
    private void LaterButton(StartupEntry one) { bool on = IsPaced(one); string text = on ? "Apagar" : "Abrir después"; Resize_(startLater, text); startMenuLater.Text = Idioma.T(text); startLater.Enabled = !working && one != null && (on || Paced.Can(one)); startMenuLater.Enabled = startLater.Enabled; }
    private string PacedWhy(StartupEntry one) { double? load = AutoPace.LoadOfPlaced(pacePlaced, one.Mark); return load == null ? "La abro yo cuando la PC queda tranquila." : "La pasé sola: frenaba el encendido " + load.Value.ToString("0.#") + " s."; }
    private void LaterStart()
    {
        StartupEntry one = StartPicked(); if (one == null) { statusText.Text = "Elegí una de la lista."; return; } if (Wait_()) return;
        if (IsPaced(one)) { ScanStarts(() => Startup.Switch(folder, new List<StartupEntry> { one }, false)[0] == null ? "Listo: " + one.Name + " ya no se abre sola." : "No pude cambiarla.", "Cambiando el arranque…"); return; }
        if (!Paced.Can(one)) { statusText.Text = one.On ? "Esa conviene que se abra desde el principio." : "Está apagada. Encendela primero."; return; }
        string text = Idioma.T("Deja de abrirse junto con Windows. La abro yo cuando la PC queda tranquila, entre uno y cuatro minutos después de entrar. Si elegís varias, van de a una."); if (one.Kind == "Store") text += " " + Idioma.T("Por ser de Microsoft Store, puede abrirse con su ventana a la vista."); if (!On("Bandeja")) text += "\n\n" + Idioma.T("Para eso tengo que arrancar con Windows: también activo el piloto automático.");
        if (!Ask("Abrir después " + one.Name, text, "Abrir después", "Cancelar", null, 520)) return; if (!On("Bandeja")) Pilot(true);
        ScanStarts(() => { string why = Paced.Delay(folder, one); if (why == null) AutoPace.Forget(folder, one.Mark); return why == null ? "Listo: " + one.Name + " se abre un rato después de prender la compu." : why == "no diste permiso" ? "Hacía falta permiso de administrador, así que no cambié nada." : "No pude cambiarla: " + why; }, one.Admin ? "Windows te va a pedir permiso…" : "Cambiando el arranque…");
    }
    // Sin nadie en la bandeja no se abrirían más: vuelven a abrirse con Windows.
    private void PacedCheck(bool now)
    {
        if (!Live || Paced.Read(folder).Count == 0) return; if (!now && On("Bandeja") && Paced.Served()) return;
        Quiet("escalonado", () => Paced.Release(folder), bad => { if (bad.Count > 0) statusText.Text = "No pude devolver al arranque: " + string.Join(", ", bad.ToArray()) + "."; else if (Visible) statusText.Text = "Los programas que abría después vuelven a abrirse con Windows."; if (starts != null && startList != null) ScanStarts(null, null); });
    }

    // ---- Escalonar solo

    private ModernCheck paceAuto; private List<Hashtable> pacePlaced = new List<Hashtable>();
    private static bool SlowDisk() { return PcProfile.Read().SystemOn == "Disco rígido"; }
    private Banner_ PaceCard()
    {
        paceAuto = Check_("Escalonar solo", "Small", On("EscalonarSolo"), SetPace); paceAuto.Margin = Pad(0, 8, 14, 0); tips.SetToolTip(paceAuto, "Mido cuánto pesa cada programa al prender la compu y paso a «Abrir después» a los que más la frenan.");
        return Strip("escalonado", "Los que más frenan el arranque", 0xE823, "", Button_("Ver cuánto pesan", 0xE9D9, ShowPace, 0), true, paceAuto);
    }
    private void PaceShown()
    {
        if (paceAuto == null) return; try { pacePlaced = AutoPace.Placed(folder); } catch (Exception) { pacePlaced = new List<Hashtable>(); } filling_ = true; paceAuto.Checked = On("EscalonarSolo"); filling_ = false; List<string> names = pacePlaced.FindAll(one => Paced.Has(paced, Read_.Text(one["Marca"]))).ConvertAll(one => Read_.Text(one["Nombre"])); int missing = 0; try { missing = AutoPace.Least - BootBook.All(folder).Count; } catch (Exception) { }
        banners["escalonado"].Text.Text = !On("EscalonarSolo") ? "Mido cuánto pesa cada uno al prender. Si lo activás, a los pesados los abro después, de a uno." : names.Count > 0 ? Idioma.T("Abro después, de a uno:") + " " + string.Join(", ", names.ToArray()) + "." : missing > 0 ? missing == 1 ? "Estoy midiendo: decido la próxima vez que prendas la compu." : "Estoy midiendo: decido después de prender la compu 2 veces." : "Ninguno frena tanto como para abrirlo después. Lo vuelvo a mirar cada vez que prendés la compu.";
    }
    private void ShowPace()
    {
        if (starts == null) { statusText.Text = "Esperá a que termine de analizar los programas."; return; } List<StartupEntry> known = starts;
        Do("Mirando cuánto pesa cada uno…", () => AutoPace.Explain(folder, known, SlowDisk()), rows => Tell("Cuánto pesa cada uno al prender", (rows.Count == 0 ? Idioma.T("Nada se abre solo con Windows.") : string.Join("\n", rows.ConvertAll(one => "•  " + one).ToArray())) + "\n\n" + Idioma.T("Cuento los segundos de procesador y lo que lee del disco, con sus ayudantes, en los últimos cinco encendidos. Desde cuánto frena lo decido según tu PC; a lo que usás mucho le exijo el doble. Si abrís uno antes de su turno, lo adelanto; y si abrirlos después no sirve, los devuelvo.")));
    }
    // Al activarlo muestra a quiénes va a pasar ahora. Después sigue solo, con cada encendido nuevo.
    private void SetPace(bool on)
    {
        if (!on) { Put("EscalonarSolo", false); PaceShown(); statusText.Text = "Ya no sumo programas sola. Los que ya abro después siguen igual."; return; }
        if (starts == null || working) { statusText.Text = "Esperá a que termine de analizar los programas."; PaceShown(); return; } List<StartupEntry> known = starts;
        Do("Mirando cuánto pesa cada uno…", () => AutoPace.Look(folder, known, SlowDisk()), some =>
        {
            string text = Idioma.T("Mido cada encendido y a los que más lo frenan los abro yo, de a uno, cuando la PC queda tranquila. Nunca a los de Windows, la seguridad, el sonido, el teclado y el mouse, los ventiladores, las redes privadas ni los de IA."); text += "\n\n" + (some.Count == 0 ? Idioma.T("Por ahora no hay ninguno para pasar.") : Idioma.T("Ahora paso a estos:") + "\n" + string.Join("\n", some.ConvertAll(one => "•  " + one.Entry.Name + ": " + one.Load.ToString("0.#") + " s").ToArray()));
            if (some.Exists(one => one.Entry.Kind == "Store")) text += "\n\n" + Idioma.T("Los de Microsoft Store pueden abrirse con su ventana a la vista."); text += "\n\n" + Idioma.T("Si sacás alguno de la lista, no lo vuelvo a poner."); if (!On("Bandeja")) text += " " + Idioma.T("También activo el piloto automático, para arrancar con Windows.");
            if (!Ask("Escalonar solo", text, "Activar", "Cancelar", null, 560)) { PaceShown(); return; } if (!On("Bandeja")) Pilot(true); Put("EscalonarSolo", true);
            ScanStarts(() => { AutoPace.Result made = AutoPace.Run(folder, known, SlowDisk(), false); return made.Failed.Count > 0 ? "No pude pasar a " + string.Join(", ", made.Failed.ToArray()) + "." : made.Added.Count > 0 ? "Listo: la próxima vez que prendas la compu, los abro después." : "Listo: los voy midiendo cada vez que prendés la compu."; }, some.Exists(one => one.Entry.Admin) && Raised.Prompts() ? "Windows te va a pedir permiso…" : "Cambiando el arranque…");
        });
    }
    // Con cada encendido nuevo, callado. Nunca hace aparecer el cartel de permiso de Windows.
    private void PaceAlone()
    {
        if (!Live || !On("EscalonarSolo") || !On("Bandeja")) return; List<AppInfo> known = apps;
        Quiet("escalonar", () => { if (!Paced.Served() || !AutoPace.Due(folder)) return null; List<StartupEntry> some = Startup.Find(folder, known ?? new AppShelf(folder).Find(null)); Startup.Sync(folder, some); return AutoPace.Run(folder, some, SlowDisk(), Raised.Prompts()); }, made =>
        {
            if (made == null || (made.Added.Count == 0 && made.Returned.Count == 0)) return; if (made.Added.Count == 0) { Balloon("Corregí tu arranque", string.Join(", ", made.Returned.ToArray()) + ": vuelve a abrirse con Windows, porque así te conviene más.", "Arranque"); return; } List<string> names = made.Added.ConvertAll(one => one.Entry.Name); Balloon("Alivié tu arranque", string.Join(", ", names.ToArray()) + (names.Count == 1 ? " frenaba el encendido: lo abro después." : " frenaban el encendido: los abro después, de a uno."), "Arranque"); if (Visible && starts != null && startList != null && !working) ScanStarts(null, null);
        });
    }

    // ---- Copia de controladores

    private void ShowDriverCopy()
    {
        string system = Path.GetPathRoot(Environment.SystemDirectory); Do("Mirando tus discos…", () =>
        {
            List<CopyDrive> discs = CopyDrive.All().FindAll(one => !Programs.Same(one.Unit, system)); var copies = new List<DriverCopy>(); foreach (CopyDrive one in discs) try { copies.AddRange(DriverVault.All(one.Unit)); } catch (Exception) { } copies.Sort((a, b) => b.Date.CompareTo(a.Date)); return new object[] { discs, copies, DriverVault.Needed() };
        }, made => DriverDialog((List<CopyDrive>)made[0], (List<DriverCopy>)made[1], (long)made[2]));
    }
    private void DriverDialog(List<CopyDrive> discs, List<DriverCopy> copies, long need)
    {
        if (discs.Count == 0) { Tell("Copia de controladores", "Para que sirva después de reinstalar tiene que estar en otro disco. Conectá uno externo o un pendrive y volvé a entrar."); return; }
        int what = 0, disk = 0; DriverCopy from = null; Panel panel = Sheet(640, copies.Count > 0 ? 290 : 84); var doing = new List<string> { "Hacer una copia ahora" }; if (copies.Count > 0) doing.Add("Reponer desde la copia elegida");
        panel.Controls.AddRange(new Control[] { Word_("Qué hacer", 0, 6, 100), Pick_("Qué hacer", doing, 0, 110, 0, 400, at => what = at), Word_("Copiar en", 0, 50, 100), Pick_("Copiar en", discs.ConvertAll(one => one.Unit.TrimEnd('\\') + " " + one.Name + " · " + Data.Size(one.Free) + " " + Idioma.T("libres") + (one.SameDisk ? " · " + Idioma.T("mismo disco que Windows") : "")), 0, 110, 44, 400, at => disk = at) });
        if (copies.Count > 0)
        {
            ModernList list = List_(new[] { "Copia", "Controladores", "Tamaño", "Dónde" }, new[] { 150, 120, 100, 250 }, 3, 0, 4, 640); list.SetBounds(0, S(94), S(640), S(196)); Right_(list, 1, 2);
            foreach (DriverCopy one in copies) { var row = new ListViewItem(one.Date.ToString("g")) { Tag = one, ToolTipText = one.Path }; Cell(row, one.Count.ToString(), (long)one.Count, null); Cell(row, Data.Size(one.Bytes), one.Bytes, null); Cell(row, one.Path, null, null); list.Items.Add(row); } panel.Controls.Add(Single<DriverCopy>(list, one => from = one));
        }
        if (!Ask("Copia de controladores", "Guardo los de la placa de video, el sonido, la red y los demás que no vienen con Windows. Después de reinstalar, los reponés desde acá sin buscarlos. Quedan las dos últimas copias. Windows te pide permiso.", "Seguir", "Cerrar", panel, 690)) return;
        if (what == 1) { PutDrivers(from); return; } CopyDrive to = discs[Math.Max(0, disk)]; if (to.Free < need + (500L << 20)) { Tell("Copia de controladores", "No entran en " + to.Unit + ": hacen falta unos " + Data.Size(need + (500L << 20)) + " y hay " + Data.Size(to.Free) + " libres."); return; }
        Do("Copiando los controladores…", () => DriverVault.Save(folder, to.Unit, DateTime.Now), done => { string text = "Listo: guardé " + done.Count + One(done.Count, " controlador", " controladores") + " (" + Data.Size(done.Bytes) + ") en " + done.Path + "."; statusText.Text = text; ToolsAgain(); });
    }
    private void PutDrivers(DriverCopy from)
    {
        if (from == null || !Ask("Reponer controladores", "Le paso a Windows los " + from.Count + " controladores de esa copia. Si ya tiene uno mejor, deja el que está. La pantalla puede parpadear unos segundos.", "Reponer", "Cancelar", null, 500)) return;
        Do("Reponiendo los controladores…", () => DriverVault.Back(folder, from), why => { if (why.Length > 0) Tell("No salió", why); else statusText.Text = "Listo: repuse los controladores. Reiniciá la compu para terminar."; });
    }
    private string DriverState() { HistoryData.Entry last = HistoryData.Log(Data.Shared(Path.Combine(folder, "registro-limpieza.log")), 20000).Find(one => one.Action == "Copia de controladores"); return last == null ? "Todavía no hiciste ninguna" : "La última copia es de " + Data.Age(last.When.ToString("o")); }

    // ---- Límite de subida

    private void ShowUploadLimits() { Fresh(); Hashtable now = settings; Do("Mirando qué programas están abiertos…", () => UploadLimits.Choices(now), UploadDialog); }
    private void UploadDialog(List<UploadChoice> some)
    {
        int cap = UploadLimits.Cap(settings); var chosen = new List<UploadChoice>(); Panel panel = Sheet(640, 360); panel.Controls.AddRange(new Control[] { Word_("Tope para cada uno", 0, 6, 170), Pick_("Tope para cada uno", Array.ConvertAll(UploadLimits.Caps, one => one + " Mbit/s"), Array.IndexOf(UploadLimits.Caps, cap), 180, 0, 180, at => cap = UploadLimits.Caps[at]) });
        ModernList list = List_(new[] { "Programa", "Ahora", "Dónde" }, new[] { 230, 90, 300 }, 2, 0, 9, 640); list.CheckBoxes = true; list.SetBounds(0, S(44), S(640), S(316)); foreach (UploadChoice one in some) { var row = new ListViewItem(one.Name) { Tag = one, Checked = one.Limited, ToolTipText = one.Path }; Cell(row, one.Open ? "abierto" : "cerrado", one.Open ? 1L : 0L, null); Cell(row, one.Path, null, null); list.Items.Add(row); } panel.Controls.Add(Picks(list, chosen));
        if (!Ask("Límite de subida", "Los marcados suben a internet como mucho a ese tope, y a los demás no les cambia nada. Sirve para la nube, las copias y las transmisiones, que suben el ping mientras jugás. Windows no deja limitar así las descargas: a un programa que baja, sumalo a «Cerrar al jugar». Vale también con NitroSweep cerrado.", "Guardar", "Cancelar", panel, 690)) return;
        if (chosen.Count == 0 && UploadLimits.Saved(settings).Count == 0) return;
        Do("Windows te va a pedir permiso…", () => UploadLimits.Apply(folder, chosen, cap), why => { Fresh(); ToolsAgain(); statusText.Text = why == "no diste permiso" ? "Hacía falta permiso de administrador, así que no cambié nada." : why.Length > 0 ? "No pude con todos: " + why : chosen.Count == 0 ? "Listo: ningún programa tiene límite de subida." : chosen.Count == 1 ? "Listo: 1 programa sube a " + cap + " Mbit/s como mucho." : "Listo: " + chosen.Count + " programas suben a " + cap + " Mbit/s como mucho."; });
    }

    // ---- Qué conviene activar en esta PC

    private Advice advice;
    private void AdviceTick(int idle, bool battery)
    {
        if (!Live || !Advisor.Due(folder, idle, battery, DateTime.Now)) return; Quiet("consejos", () => { DateTime now = DateTime.Now; Advisor.Seen(folder, now); Advice first = Advisor.Pending(folder, Advisor.Judge(Advisor.Look(folder, now)), now).FirstOrDefault(); return new object[] { first, first != null && Advisor.Tell(folder, first, now) }; }, made => { advice = (Advice)made[0]; TuneBanner(); if ((bool)made[1]) Balloon(advice.Title, advice.Why, "Inicio"); });
    }
    private void ShowAdvice()
    {
        Do("Mirando cómo usás la PC…", () => Advisor.Judge(Advisor.Look(folder, DateTime.Now)), some =>
        {
            if (some.Count == 0) { Tell("Qué me conviene activar", "Nada más: lo que tenés activado va bien con esta PC y con cómo la usás."); return; } ModernList list = List_(new[] { "Consejo", "Por qué" }, new[] { 250, 690 }, -1, 1, some.Count, 980);
            foreach (Advice one in some) { var row = new ListViewItem(Idioma.T(one.Title)) { Tag = one, ToolTipText = Idioma.T(one.Why) }; Cell(row, Idioma.T(one.Why), null, "Muted"); list.Items.Add(row); } list.Items[0].Selected = true;
            if (!Ask("Qué me conviene activar", "Sale de tus partidas, los momentos lentos y los encendidos que ya tengo anotados en esta PC. Elegí uno.", "Hacerlo", "Cerrar", list, 1030) || list.SelectedItems.Count == 0) return; TakeAdvice((Advice)list.SelectedItems[0].Tag);
        });
    }
    // Lleva a activarla por su camino de siempre, con su explicación y su pregunta.
    private void TakeAdvice(Advice one)
    {
        switch (one.Id)
        {
            case "juegos": GameAuto(true); break; case "sin-juegos": GameAuto(false); break; case "limpiar": Put("AutoLimpieza", true); if (!On("Bandeja")) Pilot(true); auto.Text = PilotText(); statusText.Text = "Limpieza automática activada."; break; case "dormir": SetSleep(true); if (!On("Bandeja")) Pilot(true); break;
            case "escalonar": Open("Arranque"); SetPace(true); break; case "piloto": Pilot(true); break; case "optimizar": AutoOptimize(true, false); break; case "cerrar": CloseUnused(true, false); break;
        }
        if (advice != null && advice.Id == one.Id) { advice = null; TuneBanner(); }
    }

    // ---- Lo que hice sola

    private string NextClean() { bool pilot = On("Bandeja"), cleans = On("AutoLimpieza"); return Deeds.Next(pilot, cleans, pilot && cleans ? new AutoClean(folder).Next(DateTime.Now) : DateTime.MinValue, DateTime.Now); }
    private void ShowDeeds()
    {
        Fresh(); const int days = 30; List<Deed> some = Deeds.Read(folder, days, DateTime.Now); string next = NextClean(); if (some.Count == 0) { Tell("Lo que hice sola", Idioma.T("En los últimos 30 días no hizo falta que hiciera nada por mi cuenta.") + " " + Idioma.T(next)); return; }
        ModernList list = List_(new[] { "Qué hice", "Veces", "Liberado", "Última vez", "Detalle" }, new[] { 290, 60, 90, 120, 300 }, 4, 0, some.Count, 880); Right_(list, 1, 2);
        foreach (Deed one in some) { var row = new ListViewItem(Idioma.T(one.What)) { ToolTipText = one.Detail }; Cell(row, one.Times.ToString(), (long)one.Times, null); Cell(row, one.Bytes > 0 ? Data.Size(one.Bytes) : "—", one.Bytes, null); Cell(row, Data.Age(one.Last.ToString("o")), one.Last, null); Cell(row, one.Detail, null, "Muted"); list.Items.Add(row); }
        if (Ask("Lo que hice sola", Idioma.T("Los últimos 30 días, según mi registro.") + " " + Idioma.T(next), "Ver todo el historial", "Cerrar", list, 930)) Open("Historial");
    }
}
