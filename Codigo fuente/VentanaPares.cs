using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Windows.Forms;

// Lo de Sugerencias que se busca a pedido o se mira de a dos: fotos parecidas, videos repetidos, comparar lado a lado y ofrecer que una categoría se maneje sola.
public sealed partial class MainWindow
{
    // Lo encontrado a pedido se conserva entre un análisis y otro.
    private readonly List<Suggestion> twins = new List<Suggestion>(); private Panel offerGap; private CardPanel offer; private TextLabel offerText; private string offered;

    private static bool Paired(Suggestion one) { return one.Category == "duplicados" || one.Category == "parecidas" || one.Category == "videos"; }
    private void WhyButton()
    {
        List<Suggestion> some = Picked(false); bool pair = some.Count > 0 && Paired(some[0]); string text = pair ? "Comparar" : "¿Por qué?"; if (ideaWhy.Text == Idioma.T(text)) return; ideaWhy.Glyph = ((char)(pair ? 0xE89A : 0xE946)).ToString(); Resize_(ideaWhy, Idioma.T(text));
    }
    private void Forget(Suggestion gone) { thoughts.RemoveAll(one => one.Id == gone.Id); twins.RemoveAll(one => one.Id == gone.Id); }
    private List<Suggestion> Known(List<Suggestion> now) { return twins.FindAll(one => !now.Exists(other => other.Id == one.Id) && File.Exists(one.Paths[0]) && File.Exists(one.Similar)); }

    // ---- Buscar a pedido

    private Panel TwinBar()
    {
        Panel bar = Maker.Box(DockStyle.Bottom, 48, ""); FlowLayoutPanel side = Maker.Flow(DockStyle.Right); side.Padding = Pad(0, 6, 0, 0); ideaPhotos = Button_("Buscar fotos parecidas", 0xE91B, () => FindTwins(false), 0); ideaVideos = Button_("Buscar videos repetidos", 0xE89A, () => FindTwins(true), 8); side.Controls.AddRange(new Control[] { ideaPhotos, ideaVideos });
        TextLabel note = Maker.Label("Lo mismo en otro tamaño o con menos calidad: busco en Imágenes, Videos y tus carpetas vigiladas.", Font_("Small"), "muted", false); note.Dock = DockStyle.Fill; note.TextAlign = ContentAlignment.MiddleLeft; note.AutoEllipsis = true; note.Padding = Pad(10, 0, 8, 0); Maker.Stack(bar, new Control[] { side, note }); return bar;
    }
    private void FindTwins(bool video)
    {
        string kind = video ? "videos" : "parecidas";
        Work(video ? "Buscando videos…" : "Buscando fotos…", video ? "No pude comparar los videos" : "No pude comparar las fotos", () => { var by = new Suggester(folder); return video ? by.Videos(Say) : by.Photos(Say); }, made =>
        {
            twins.RemoveAll(one => one.Category == kind); twins.AddRange(made.Found); if (thoughts == null) thoughts = new List<Suggestion>(); thoughts.RemoveAll(one => one.Category == "parecidas" || one.Category == "videos"); thoughts.AddRange(Known(thoughts)); IdeasChanged(); int count = made.Found.Count;
            if (video) statusText.Text = "Comparé " + made.Files + " videos y " + (count > 0 ? "encontré " + count + (count == 1 ? " repetido" : " repetidos") + " con menos calidad. No los marqué: elegí uno y tocá «Comparar»." : "no encontré ninguno repetido.") + (made.Unread > 0 ? " No pude leer " + made.Unread + ": a Windows le falta el códec o están dañados." : "");
            else statusText.Text = "Comparé " + made.Files + " fotos y " + (count > 0 ? "encontré " + count + (count == 1 ? " parecida" : " parecidas") + " a otra mejor. No las marqué: elegí una y tocá «Comparar»." : "no encontré ninguna repetida en otro tamaño.");
            foreach (ListViewItem one in ideas.Items) if (((Suggestion)one.Tag).Category == kind) { one.EnsureVisible(); break; }
        });
    }

    // ---- Comparar

    private string ShortPath(string path, Font font, int width) { string text = path; while (TextRenderer.MeasureText(text, font).Width > width) { int cut = text.IndexOf('\\', 2); if (cut < 0) break; text = "…" + text.Substring(cut); } return text; }
    // Solo abre fotos y videos; cualquier otra cosa se muestra en su carpeta, para no ejecutar nada.
    private void OpenMedia(string path) { if (Suggester.IsMedia(path)) try { Plain.Open(path, null, null); return; } catch (Exception) { } OpenPlace(path); }
    private static string MediaDetail(FileInfo file)
    {
        var parts = new List<string> { Data.Size(file.Length), "creado el " + file.CreationTime.ToString(Idioma.T("d/M/yyyy")) };
        try
        {
            object shell = Com.New("Shell.Application"), entry = Com.Call(Com.Call(shell, "NameSpace", file.DirectoryName), "ParseName", file.Name); Func<string, object> ask = name => Com.Call(entry, "ExtendedProperty", name);
            object wide = ask("System.Image.HorizontalSize") ?? ask("System.Video.FrameWidth"), high = ask("System.Image.VerticalSize") ?? ask("System.Video.FrameHeight"), length = ask("System.Media.Duration");
            if (wide != null && high != null) parts.Add(wide + " × " + high); if (length != null) parts.Add(TimeSpan.FromTicks(Convert.ToInt64(length)).ToString(@"h\:mm\:ss"));
        }
        catch (Exception) { }
        return string.Join("  ·  ", parts.ToArray());
    }

    // Los dos archivos lado a lado. Se elige cuál conservar; el otro va a la cuarentena.
    private void Compare(Suggestion one)
    {
        bool video = one.Category == "videos", alike = video || one.Category == "parecidas"; string first = alike ? one.Similar : one.Original, copy = one.Paths[0], keep = null;
        foreach (string path in new[] { first, copy }) if (!File.Exists(path)) { Ask("No salió", "Ya no existe:\n" + path + "\n\nTocá «Analizar» para actualizar la lista.", "Entendido", "", null, 468); return; }
        var panel = new Panel { Size = new Size(S(386) + S(366), S(386)) }; var images = new List<Image>(); double x = 0;
        foreach (string[] side in new[] { new[] { video ? "El de más calidad" : alike ? "La de más calidad" : "El más antiguo", first }, new[] { video ? "El repetido" : alike ? "La parecida" : "La copia", copy } })
        {
            var file = new FileInfo(side[1]); string path = file.FullName; Action<Control, double, double, double> put = (what, top, wide, high) => { what.SetBounds(S(x), S(top), S(wide), S(high)); panel.Controls.Add(what); };
            TextLabel caption = Maker.Label(side[0], Font_("Strong"), "accent", true); caption.Location = new Point(S(x), 0); panel.Controls.Add(caption);
            var box = new PictureBox { SizeMode = PictureBoxSizeMode.Zoom, BorderStyle = BorderStyle.FixedSingle, Cursor = Cursors.Hand }; Image thumb = ShellThumbnail.Get(path, S(732), S(460)); if (thumb != null) { box.Image = thumb; images.Add(thumb); } box.Click += delegate { OpenMedia(path); }; put(box, 26, 366, 230);
            TextLabel name = Maker.Label("", Font_("Strong"), "", false), place = Maker.Label("", Font_("Small"), "muted", false), detail = Maker.Label("", Font_("Small"), "muted", false); name.Text = file.Name; place.Text = ShortPath(file.DirectoryName, Font_("Small"), S(360)); detail.Text = MediaDetail(file); name.AutoEllipsis = place.AutoEllipsis = true; tips.SetToolTip(place, file.DirectoryName);
            put(name, 264, 366, 22); put(place, 288, 366, 20); put(detail, 310, 366, 20); ModernButton open = Button_("Abrir", 0xE8B7, () => OpenMedia(path), 0), stay = null; open.Location = new Point(S(x), S(342));
            stay = Button_(video ? "Quedarme con este" : "Quedarme con esta", 0xE73E, () => { keep = path; stay.FindForm().DialogResult = DialogResult.OK; }, 0); stay.Location = new Point(open.Right + S(8), S(342)); panel.Controls.Add(open); panel.Controls.Add(stay); x += 386;
        }
        string text = video ? "Duran lo mismo y coinciden en los momentos que comparé, pero no los vi enteros. Abrilos y elegí con cuál te quedás: el otro va a la cuarentena y lo podés restaurar." : alike ? "Parecen la misma foto, pero no son archivos iguales. Miralas bien y elegí con cuál te quedás: la otra va a la cuarentena y la podés restaurar." :
            "Tienen el mismo contenido. Elegí con cuál te quedás: la otra va a la cuarentena y la podés restaurar. Antes de moverla las comparo byte por byte.";
        try { Ask(video ? "Comparar videos repetidos" : alike ? "Comparar fotos parecidas" : "Comparar duplicados", text, "Cerrar", "", panel, 800); } finally { foreach (Image image in images) image.Dispose(); } if (keep == null) return;
        MoveIdeas(new List<Suggestion> { Chosen(one, keep) });
    }
    // Lo que se va si te quedás con «keep»: puede ser la copia o el de la izquierda.
    internal static Suggestion Chosen(Suggestion one, string keep)
    {
        bool video = one.Category == "videos", alike = video || one.Category == "parecidas"; string first = alike ? one.Similar : one.Original, drop = string.Equals(keep, first, StringComparison.OrdinalIgnoreCase) ? one.Paths[0] : first;
        return new Suggestion { Id = one.Id, Category = one.Category, Name = Path.GetFileName(drop), Paths = new[] { drop }, Bytes = new FileInfo(drop).Length, Days = one.Days, LastUse = one.LastUse, Score = one.Score, Confidence = one.Confidence, Original = alike ? null : keep, Similar = alike ? keep : null,
            Reason = video ? "Repetido de " + keep + ", el que elegiste conservar" : alike ? "Parecida a " + keep + ", la que elegiste conservar" : "Copia idéntica de " + keep };
    }

    // ---- Ofrecer que una categoría se maneje sola

    private CardPanel OfferCard()
    {
        offer = Maker.Card(16, "accent"); offer.Dock = DockStyle.Top; offer.Height = S(88); offerGap = Maker.Box(DockStyle.Top, 12, ""); offerText = Maker.Label("", Font_("Body"), "", true); FlowLayoutPanel side = Maker.Flow(DockStyle.Right);
        ModernButton no = Button_("No, preguntame", 0, () => AnswerOffer(false), 0), yes = Maker.Button("Sí, que lo haga solo", ((char)0xE73E).ToString(), true, Font_("Strong"), Font_("Icon")); yes.Margin = Pad(8, 0, 0, 0); yes.Click += delegate { AnswerOffer(true); }; side.Controls.AddRange(new Control[] { no, yes });
        Maker.Banner(offer, ((char)0xE945).ToString(), Font_("IconBig"), null, offerText, side); offer.Visible = offerGap.Visible = false; return offer;
    }
    private static string CategoryName(string id) { return Array.Find(Suggester.Categories, one => one[0] == id)[1]; }
    private void ShowOffer()
    {
        offered = null; try { offered = Suggester.Offer(folder); } catch (Exception) { }
        if (offered != null) offerText.Text = "Aceptaste varias veces «" + CategoryName(offered) + "». ¿Querés que lo mueva a la cuarentena solo, sin preguntarte? Solo lo de confianza alta."; Maker.Show(offer, offered != null); Maker.Show(offerGap, offered != null);
    }
    private void AnswerOffer(bool alone)
    {
        if (offered == null) return; string id = offered; try { Suggester.Answer(folder, id, alone); } catch (Exception fault) { statusText.Text = "No pude guardarlo: " + fault.Message; return; }
        settings = Data.Read(Path.Combine(folder, "ajustes.json")); ShowOffer(); if (alone) statusText.Text = "Listo: «" + CategoryName(id) + "» ahora se maneja solo.";
    }
}
