// Los ajustes de la persona, con los valores de fábrica de lo que nunca tocó.
using System;
using System.Collections;
using System.IO;

public static class Options
{
    // Lo que no está acá vale nada, no o una lista vacía.
    private static readonly object[] usual = {
        "AutoLimpieza", true, "UmbralGB", 20, "DiasCuarentena", 14, "DiasPapelera", 30, "DiasSinUso", 90, "ActualizarSolo", true, "ContarVersion", true, "AtajoGlobal", true, "NoMolestar", true, "VistaAplicaciones", "Lista", "VistaDisco", "Lista", "VistaOptimizar", "Facil", "OrdenAplicaciones", "Uso", "Animaciones", true,
        "MedirFps", true, "Letra", "Mediana", "PuntoRestauracion", true, "VigilarInstalaciones", true, "MirarPicos", true, "AltoDetalle", 0, "AltoResumen", 0, "AsistentePermiso", 0, "GeminiAyuda", true, "AsistenteLocal", "", "TarifaLuz", "", "HorasLuz", 8, "VentTodos", "", "VentUno", "", "PanelEsquina", "arriba-derecha", "PanelTamano", 1, "PanelColor", 0, "PanelFondo", 0,
        // Ctrl+Shift+F9, F10 y F11, como los guarda Windows.
        "TeclaActivar", 196728, "TeclaMostrar", 196729, "TeclaEsquina", 196730, "Idioma", "auto" };
    private static readonly string[] off = { "Bandeja", "Administrador", "ResumenSemanal", "OptimizarSolo", "ModoJuego", "DormirFondo", "CerrarSinUso", "AsistenteAcepto", "RefriLiquida", "VentPrestado", "PanelJuego", "PanelBarra", "PanelTeclas", "PanelVisto" };
    private static readonly string[] lists = { "Exclusiones", "AppsIgnoradas", "DormirSi", "DormirNo", "JuegosSi", "JuegosNo", "JuegosOcultos", "CerrarAlJugar", "ArranqueApagado", "Limitados", "LimitesSubida", "Tareas", "Perfiles" };

    public static string Place(string folder) { return Path.Combine(folder, "ajustes.json"); }
    public static Hashtable Read(string folder) { return Fill(Data.Read(Place(folder))); }
    public static Hashtable Fill(Hashtable saved)
    {
        var all = new Hashtable(StringComparer.CurrentCultureIgnoreCase); for (int i = 0; i < usual.Length; i += 2) all[usual[i]] = usual[i + 1]; foreach (string name in off) all[name] = false; foreach (string name in lists) all[name] = new object[0];
        all["Usos"] = new object[] { "juegos", "internet", "oficina" }; all["PanelDatos"] = new object[] { "fps", "gpu-uso", "gpu-temp", "gpu-vent", "cpu-uso", "cpu-temp", "ram-uso" }; foreach (DictionaryEntry one in saved) all[one.Key] = one.Value;
        foreach (string name in new[] { "Niveles", "PerfilesJuego" }) if (!(all[name] is Hashtable)) all[name] = new Hashtable(StringComparer.CurrentCultureIgnoreCase);
        foreach (string name in lists) all[name] = Clean(all[name]); all["Usos"] = Clean(all["Usos"]);
        Among(all, "VistaAplicaciones", "Lista", "Cuadricula", "Iconos"); Among(all, "VistaOptimizar", "Facil", "Todo"); Among(all, "VistaDisco", "Lista", "Mapa"); Among(all, "OrdenAplicaciones", "Uso", "Nombre", "Tamaño", "Último uso", "Instalada"); return all;
    }
    private static object[] Clean(object value) { return Array.FindAll(Data.Many(value), one => one != null && !"".Equals(one)); }
    private static void Among(Hashtable all, string name, params string[] some) { if (!Array.Exists(some, one => string.Equals(one, all[name] as string, StringComparison.OrdinalIgnoreCase))) all[name] = some[0]; }

    public static void Put(string folder, string name, object value) { Data.Update(Place(folder), old => { var all = old as Hashtable ?? new Hashtable(StringComparer.CurrentCultureIgnoreCase); all[name] = value; return all; }); }
}
