using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using Microsoft.Win32;

// Qué funciones de NitroSweep conviene activar, o apagar, en esta PC y con el uso que se le da.
// No mide nada nuevo: lee lo que ya quedó anotado (partidas, momentos lentos, encendidos). Son unos milisegundos, cada tres días, con la PC libre.

public sealed class UseFacts
{
    public bool Pilot, GameMode, Sleep, Close, Tune, Pace, Clean, Portable; public int Games, GamesEver, MemoryMoments, LoadMoments, BootSeconds, DiskFree = 100, Ram; public double BootLoad; public List<string> Heavies = new List<string>();
}
public sealed class Advice { public string Id = "", Title = "", Why = ""; public int Score; public bool Off; }

public static class Advisor
{
    private static string File_(string folder) { return Path.Combine(folder, "consejos.json"); }
    private static void Change(string folder, Action<Hashtable> with) { Data.Update(File_(folder), old => { var all = old as Hashtable ?? new Hashtable(StringComparer.CurrentCultureIgnoreCase); with(all); return all; }); }

    // ---- El criterio: solo aconseja con una razón medida en esta PC. Del más útil al menos.

    public static List<Advice> Judge(UseFacts f)
    {
        var some = new List<Advice>(); Action<string, int, string, string> add = (id, score, title, why) => some.Add(new Advice { Id = id, Score = score, Title = title, Why = why });
        if (!f.GameMode && f.Games >= 2) add("juegos", 90, "Te conviene el modo juego", "Jugaste " + f.Games + " veces en el último mes. Al jugar, frena lo demás y después deja todo como estaba.");
        if (!f.Clean && f.DiskFree < 15) add("limpiar", 85, "Te conviene la limpieza automática", "Al disco de Windows le queda " + f.DiskFree + " % libre. Limpia sola solo lo que se puede volver a generar.");
        if (!f.Sleep && (f.MemoryMoments >= 3 || (f.Ram > 0 && f.Ram <= 8 && f.MemoryMoments >= 1))) add("dormir", 80, "Te conviene dormir lo que no usás", "La memoria se llenó " + Times(f.MemoryMoments) + " en dos semanas. Duerme los programas sin ventana, sin cerrarlos.");
        if (!f.Pace && f.Heavies.Count > 0 && f.BootSeconds >= 25) add("escalonar", 75, "Te conviene escalonar el arranque", "La PC tarda " + f.BootSeconds + " segundos en quedar libre al prender. Lo que más la frena: " + string.Join(", ", f.Heavies.Take(3).ToArray()) + ".");
        if (!f.Pilot && (f.Games > 0 || f.MemoryMoments + f.LoadMoments > 0 || f.DiskFree < 25)) add("piloto", 70, "Te conviene el piloto automático", "Hay cosas para aliviar en esta PC. Me quedo en la bandeja y hago lo seguro cuando no la usás.");
        if (!f.Tune && f.LoadMoments >= 5) add("optimizar", 65, "Te conviene optimizar solo", "Un programa de fondo llevó la PC al límite " + Times(f.LoadMoments) + " en dos semanas. Lo freno cuando pasa.");
        if (f.Sleep && !f.Close && f.MemoryMoments >= 6) add("cerrar", 60, "Te conviene cerrar lo que no usás", "Aun durmiendo programas, la memoria se llenó " + Times(f.MemoryMoments) + " en dos semanas.");
        // También al revés: una función que mira y no sirve de nada gasta.
        if (f.GameMode && f.Games == 0 && f.GamesEver == 0) some.Add(new Advice { Id = "sin-juegos", Score = 30, Off = true, Title = "Podés apagar el modo juego", Why = "No vi ninguna partida en esta PC. Apagado, miro menos cosas de fondo." });
        return some.OrderByDescending(one => one.Score).ToList();
    }
    private static string Times(int count) { return count == 1 ? "1 vez" : count + " veces"; }

    // ---- Los hechos

    public static UseFacts Look(string folder, DateTime now)
    {
        Hashtable settings = Options.Read(folder); Func<string, bool> on = name => Read_.Yes(settings[name]); var f = new UseFacts { Pilot = on("Bandeja"), GameMode = on("ModoJuego"), Sleep = on("DormirFondo"), Close = on("CerrarSinUso"), Tune = on("OptimizarSolo"), Pace = on("EscalonarSolo"), Clean = on("AutoLimpieza") };
        foreach (object raw in GameHistory.Log(folder, settings).Values) { var game = raw as Hashtable; if (game == null) continue; List<Hashtable> all = Read_.Tables(game["Partidas"]); f.GamesEver += all.Count; f.Games += all.Count(one => (now - Read_.When(one["Fecha"])).TotalDays <= 30); if (all.Count == 0 && Read_.Int(game["Minutos"]) > 0) f.GamesEver++; }
        foreach (SlowMoment one in SlowBook.Read(folder, 14)) if (one.Kind == "Memoria") f.MemoryMoments++; else if (one.Kind == "Procesador") f.LoadMoments++;
        List<Hashtable> boots = BootBook.All(folder); f.BootSeconds = AutoPace.Settles(boots); f.Ram = (int)Math.Round(GameBooster.TotalMemory() / 1073741824.0);
        try { var disk = new DriveInfo(Path.GetPathRoot(Environment.SystemDirectory)); f.DiskFree = (int)(100.0 * disk.AvailableFreeSpace / disk.TotalSize); } catch (IOException) { }
        if (!f.Pace && boots.Count >= AutoPace.Least) f.Heavies = AutoPace.Look(folder, Startup.Find(folder, new List<AppInfo>()), false).ConvertAll(one => one.Entry.Name); return f;
    }

    // ---- Cuándo

    public static bool Due(string folder, int idle, bool battery, DateTime now) { return !battery && idle >= 300 && (now - Read_.When(Data.Read(File_(folder))["Mirado"])).TotalDays >= 3; }
    // Los que quedan por decir: los que dejaste para más tarde vuelven a los noventa días, si todavía hacen falta.
    public static List<Advice> Pending(string folder, List<Advice> some, DateTime now) { var no = Data.Read(File_(folder))["Despues"] as Hashtable; return some.FindAll(one => no == null || (now - Read_.When(no[one.Id])).TotalDays >= 90); }
    public static void Later(string folder, string id, DateTime now) { Change(folder, all => { var no = all["Despues"] as Hashtable ?? new Hashtable(StringComparer.CurrentCultureIgnoreCase); no[id] = now.ToString("o"); all["Despues"] = no; }); }
    public static void Seen(string folder, DateTime now) { Change(folder, all => all["Mirado"] = now.ToString("o")); }
    // Un aviso cada dos semanas como mucho, y nunca dos veces el mismo.
    public static bool Tell(string folder, Advice one, DateTime now)
    {
        Hashtable was = Data.Read(File_(folder)); if (one.Off || (now - Read_.When(was["Avisado"])).TotalDays < 14 || Memory_.Texts(was, "Dichos").Contains(one.Id)) return false; Change(folder, all => { all["Avisado"] = now.ToString("o"); Memory_.AddTo(all, "Dichos", new[] { one.Id }); }); return true;
    }
}
