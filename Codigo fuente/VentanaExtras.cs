using System;
using System.Collections;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Windows.Forms;

// Arranque escalonado, copia de controladores, límite de subida y el resumen de lo que hice sola, en la ventana.
public sealed partial class MainWindow
{
    // ---- Arranque escalonado

    private List<PacedEntry> paced = new List<PacedEntry>(); private ModernButton startLater; private ToolStripItem startMenuLater;
    private bool IsPaced(StartupEntry one) { return one != null && !one.On && Paced.Has(paced, one.Mark); }
    private void ReadPaced() { try { paced = Paced.Read(folder); } catch (Exception) { paced = new List<PacedEntry>(); } }
    private void LaterButton(StartupEntry one) { bool on = IsPaced(one); string text = on ? "Apagar" : "Abrir después"; Resize_(startLater, text); startMenuLater.Text = Idioma.T(text); startLater.Enabled = !working && one != null && (on || Paced.Can(one)); startMenuLater.Enabled = startLater.Enabled; }
    private void LaterStart()
    {
        StartupEntry one = StartPicked(); if (one == null) { statusText.Text = "Elegí una de la lista."; return; } if (Wait_()) return;
        if (IsPaced(one)) { ScanStarts(() => Startup.Switch(folder, new List<StartupEntry> { one }, false)[0] == null ? "Listo: " + one.Name + " ya no se abre sola." : "No pude cambiarla.", "Cambiando el arranque…"); return; }
        if (!Paced.Can(one)) { statusText.Text = one.On ? "Esa conviene que se abra desde el principio." : "Está apagada. Encendela primero."; return; }
        string text = Idioma.T("Deja de abrirse junto con Windows. La abro yo cuando la PC queda tranquila, entre uno y cuatro minutos después de entrar. Si elegís varias, van de a una."); if (one.Kind == "Store") text += " " + Idioma.T("Por ser de Microsoft Store, puede abrirse con su ventana a la vista."); if (!On("Bandeja")) text += "\n\n" + Idioma.T("Para eso tengo que arrancar con Windows: también activo el piloto automático.");
        if (!Ask("Abrir después " + one.Name, text, "Abrir después", "Cancelar", null, 520)) return; if (!On("Bandeja")) Pilot(true);
        ScanStarts(() => { string why = Paced.Delay(folder, one); return why == null ? "Listo: " + one.Name + " se abre un rato después de prender la compu." : why == "no diste permiso" ? "Hacía falta permiso de administrador, así que no cambié nada." : "No pude cambiarla: " + why; }, one.Admin ? "Windows te va a pedir permiso…" : "Cambiando el arranque…");
    }
    // Sin nadie en la bandeja no se abrirían más: vuelven a abrirse con Windows.
    private void PacedCheck(bool now)
    {
        if (!Live || Paced.Read(folder).Count == 0) return; if (!now && On("Bandeja") && Paced.Served()) return;
        Quiet("escalonado", () => Paced.Release(folder), bad => { if (bad.Count > 0) statusText.Text = "No pude devolver al arranque: " + string.Join(", ", bad.ToArray()) + "."; else if (Visible) statusText.Text = "Los programas que abría después vuelven a abrirse con Windows."; if (starts != null && startList != null) ScanStarts(null, null); });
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
