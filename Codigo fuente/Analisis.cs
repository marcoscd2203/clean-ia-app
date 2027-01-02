using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Text.RegularExpressions;
using Microsoft.Win32;

// El análisis de la PC, sin PowerShell: cómo está, qué la frena sin que se vea, qué conviene cambiar y el optimizador automático. Las mismas reglas que Optimizar.ps1.

// ---------------------------------------------------------------- Frenos ocultos del equipo

// Lo que hace andar a la PC por debajo de lo que puede y ningún ajuste arregla: está en el BIOS, en los módulos o en el monitor.
public sealed class MemoryModule { public long Bytes; public int Type, Rated, Now; public string Part = "", Place = ""; }
public sealed class CardFacts
{
    public string Name = "", Id = ""; public long Memory, Window; public bool Uefi; public int Lanes, MostLanes;
    // Memoria de la placa, en bytes. Win32_VideoController se queda en 4 GB: el dato bueno está en el registro.
    public static long MemoryOf(string name)
    {
        long most = 0; using (RegistryKey all = Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}")) if (all != null) foreach (string sub in all.GetSubKeyNames()) if (Regex.IsMatch(sub, @"^\d{4}$")) try { using (RegistryKey key = all.OpenSubKey(sub)) { if (name.Length > 0 && !Programs.Same(Convert.ToString(key.GetValue("DriverDesc")), name)) continue; object size = key.GetValue("HardwareInformation.qwMemorySize"); if (size is long) most = Math.Max(most, (long)size); } } catch (Exception) { } return most;
    }
    // De a cuánta memoria de la placa ve el procesador, según lo que Windows le reservó.
    public static long WindowOf(string id)
    {
        long most = 0; var starts = new HashSet<string>(); foreach (Hashtable one in WinQuery.Ask(@"root\cimv2", "SELECT * FROM Win32_PnPAllocatedResource", "Antecedent", "Dependent"))
        {
            Match m = Regex.Match(one["Antecedent"] as string ?? "", "Win32_DeviceMemoryAddress.*StartingAddress=\"?(\\d+)"), d = Regex.Match(one["Dependent"] as string ?? "", "DeviceID=\"(.*)\"$"); if (m.Success && d.Success && Programs.Same(d.Groups[1].Value.Replace(@"\\", @"\"), id)) starts.Add(m.Groups[1].Value);
        }
        foreach (Hashtable one in WinQuery.Ask(@"root\cimv2", "SELECT StartingAddress, EndingAddress FROM Win32_DeviceMemoryAddress", "StartingAddress", "EndingAddress")) if (starts.Contains(Convert.ToString(one["StartingAddress"], CultureInfo.InvariantCulture))) most = Math.Max(most, WinQuery.Long(one["EndingAddress"]) - WinQuery.Long(one["StartingAddress"]) + 1); return most;
    }
    // La placa de video principal: cuánta memoria tiene, de a cuánta la ve el procesador y por cuántas líneas se habla con él.
    public static CardFacts Read()
    {
        CardFacts card = null; foreach (Hashtable one in WinQuery.Ask(@"root\cimv2", "SELECT Name, PNPDeviceID FROM Win32_VideoController", "Name", "PNPDeviceID")) { string id = one["PNPDeviceID"] as string ?? "", name = one["Name"] as string ?? ""; if (!id.StartsWith(@"PCI\", StringComparison.OrdinalIgnoreCase)) continue; long memory = MemoryOf(name); if (card == null || memory > card.Memory) card = new CardFacts { Name = name, Id = id, Memory = memory }; }
        if (card == null) return null; card.Uefi = Environment.GetEnvironmentVariable("firmware_type") == "UEFI";
        // NVIDIA lo dice derecho. En las demás se deduce: apagado, siempre hay una zona de 256 MB; encendido, esa zona no está o es más grande.
        if (Programs.Like(card.Name, "NVIDIA")) card.Window = Sensors.CardWindow(); if (card.Window == 0) try { card.Window = WindowOf(card.Id); } catch (Exception) { } int[] lanes = PcLook.Lanes(card.Id); card.Lanes = lanes[0]; card.MostLanes = lanes[1]; return card;
    }
}
public sealed class HiddenLimit { public string Id, Name, What, Fix; public bool Bad; }
public sealed class LimitFacts
{
    // Placas que aceptan que el procesador vea toda su memoria: RTX 30 en adelante, Radeon RX 6000 en adelante e Intel Arc.
    private const string wide = @"RTX\s*[3-9]0[5-9]0|RX\s*(6|7|9)\d{3}|\bArc\b"; private const long GB = 1L << 30;
    public List<MemoryModule> Modules = new List<MemoryModule>(); public int Slots, Threads; public bool Portable = true; public string Options = ""; public long Visible, Overlay; public ScreenRates.Rate[] Screens = new ScreenRates.Rate[0]; public CardFacts Card; public List<DriveState> Drives = new List<DriveState>();
    private static void Try(Action work) { try { work(); } catch (Exception) { } }
    private static List<Hashtable> Ask(string from, params string[] names) { return WinQuery.Ask(@"root\cimv2", "SELECT " + string.Join(", ", names) + " FROM " + from, names); }
    public static LimitFacts Read(List<DriveState> drives)
    {
        var made = new LimitFacts { Drives = drives ?? Disks.Fixed() };
        Try(() => made.Modules = Ask("Win32_PhysicalMemory", "Capacity", "SMBIOSMemoryType", "Speed", "ConfiguredClockSpeed", "PartNumber", "BankLabel", "DeviceLocator").ConvertAll(one => new MemoryModule { Bytes = WinQuery.Long(one["Capacity"]), Type = (int)WinQuery.Long(one["SMBIOSMemoryType"]), Rated = (int)WinQuery.Long(one["Speed"]), Now = (int)WinQuery.Long(one["ConfiguredClockSpeed"]), Part = one["PartNumber"] as string ?? "", Place = one["BankLabel"] + " " + one["DeviceLocator"] }));
        Try(() => { foreach (Hashtable one in Ask("Win32_PhysicalMemoryArray", "MemoryDevices")) made.Slots += (int)WinQuery.Long(one["MemoryDevices"]); }); Try(() => { foreach (Hashtable one in Ask("Win32_ComputerSystem", "PCSystemType", "TotalPhysicalMemory")) { made.Portable = WinQuery.Long(one["PCSystemType"]) == 2; made.Visible = WinQuery.Long(one["TotalPhysicalMemory"]); } }); Try(() => { foreach (Hashtable one in Ask("Win32_Processor", "ThreadCount")) made.Threads += (int)WinQuery.Long(one["ThreadCount"]); });
        Try(() => { using (RegistryKey key = Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Control")) made.Options = Convert.ToString(key.GetValue("SystemStartOptions")); }); Try(() => made.Screens = ScreenRates.All()); Try(() => made.Card = CardFacts.Read()); Try(() => { foreach (Process one in Process.GetProcessesByName("NVIDIA Overlay")) using (one) made.Overlay += one.PrivateMemorySize64; }); return made;
    }
    // Velocidad de fábrica de un módulo: la que informa, o la que dice su código si es mayor (sin XMP, muchos informan la básica).
    private static int Rating(MemoryModule one)
    {
        int[] known = one.Type == 34 ? new[] { 4800, 5200, 5600, 6000, 6200, 6400, 6600, 6800, 7000, 7200, 7600, 7800, 8000 } : one.Type == 26 ? new[] { 2400, 2666, 2800, 2933, 3000, 3200, 3333, 3466, 3600, 3733, 3800, 4000, 4133, 4266, 4400 } : null; if (known == null) return 0;
        foreach (Match m in Regex.Matches(one.Part, @"(?<!\d)[0-9]{4}(?!\d)")) if (Array.IndexOf(known, int.Parse(m.Value)) >= 0) return Math.Max(one.Rated, int.Parse(m.Value)); return one.Rated;
    }

    // Uno por cosa revisada. Lo que no se pudo leer no aparece.
    public List<HiddenLimit> Check()
    {
        var rows = new List<HiddenLimit>(); Action<string, string, bool, string, string> row = (id, name, bad, what, fix) => rows.Add(new HiddenLimit { Id = id, Name = name, Bad = bad, What = what, Fix = fix }); List<MemoryModule> modules = Modules.FindAll(one => one.Bytes > 0); long total = 0; foreach (MemoryModule one in modules) total += one.Bytes;
        // En una portátil la velocidad la fija el fabricante, y no siempre se pueden sumar módulos.
        if (!Portable && modules.Count > 0)
        {
            int rated = int.MaxValue, now = int.MaxValue; var channels = new List<string>();
            // Algunas placas madre informan la mitad: la memoria trabaja dos veces por ciclo.
            foreach (MemoryModule one in modules) { rated = Math.Min(rated, Rating(one)); now = Math.Min(now, one.Now > 0 && one.Now < (one.Type == 34 ? 4000 : 2133) ? 2 * one.Now : one.Now); Match m = Regex.Match(one.Place, @"channel\s*-?([A-H])", RegexOptions.IgnoreCase); if (m.Success) channels.Add(m.Groups[1].Value.ToUpperInvariant()); }
            if (rated > 0 && now > 0) { if (now < 0.95 * rated) row("velocidad", "Velocidad de la memoria", true, "Tu memoria trabaja a " + now + " y puede llegar a " + rated + ".", "Entrá al BIOS al prender la PC y activá el perfil XMP, EXPO o DOCP. Si no aparece, tu placa madre o tu procesador no lo permiten."); else row("velocidad", "Velocidad de la memoria", false, "Trabaja a " + now + ", su velocidad completa.", ""); }
            if (modules.Count == 1 && Slots >= 2) row("canal", "Memoria de a pares", true, "Hay un solo módulo de memoria: va a la mitad de lo que puede.", "Sumá otro módulo igual. Se nota sobre todo en juegos.");
            else if (modules.Count >= 2 && channels.Count == modules.Count) { if (channels.TrueForAll(one => one == channels[0])) row("canal", "Memoria de a pares", true, "Tus módulos están en el mismo canal: van a la mitad de lo que pueden.", "Con la PC desenchufada, cambiá uno de ranura. El manual de tu placa madre dice cuáles van juntas."); else row("canal", "Memoria de a pares", false, "Los módulos trabajan de a pares.", ""); }
        }
        if (total > 0 && Visible > 0)
        {
            long lost = total - Visible; if (lost >= 0.25 * total && lost >= GB) row("oculta", "Memoria que Windows puede usar", true, "Windows no puede usar " + Data.Size(lost) + " de los " + Data.Size(total) + " que tenés.", "Con Windows + R abrí msconfig y en Arranque, Opciones avanzadas, destildá Cantidad máxima de memoria. Si el video es integrado, esa memoria es para él."); else row("oculta", "Memoria que Windows puede usar", false, "Usa los " + Data.Size(total) + " que tenés.", "");
        }
        if (Threads > 0)
        {
            Match m = Regex.Match(Options, @"NUMPROC=(\d+)", RegexOptions.IgnoreCase); int cap = m.Success ? int.Parse(m.Groups[1].Value) : 0;
            if (cap > 0 && cap < Threads) row("nucleos", "Núcleos del procesador", true, "Windows arranca limitado: usa " + cap + " de los " + Threads + " hilos de tu procesador.", "Apretá Windows + R, escribí msconfig y en Arranque, Opciones avanzadas, destildá Número de procesadores. Después reiniciá."); else row("nucleos", "Núcleos del procesador", false, "Windows usa los " + Threads + " hilos.", "");
        }
        if (Card != null && !Portable)
        {
            // Apagado, la ventana es de 256 MB justos. Con un arranque antiguo (sin UEFI) no se propone: Windows no prendería.
            if (Card.Uefi && Programs.Like(Card.Name, wide) && Card.Memory >= 4 * GB)
            {
                if (Card.Window == 256L << 20) row("rebar", "Resizable BAR", true, "El procesador ve la memoria de tu " + Card.Name + " de a 256 MB, y puede verla entera. Activarlo beneficia a los juegos nuevos: las texturas llegan más directo, con algunos FPS más y menos tirones. En unos pocos juegos suma hasta un 10 %, y en otros no cambia nada.", "Es una sugerencia: entrá al BIOS al prender la PC y activá «Above 4G Decoding» y «Re-Size BAR» (en placas AMD, «Smart Access Memory»). Si no aparecen, actualizá el BIOS desde la página de tu placa madre.");
                else if (Card.Window > 0) row("rebar", "Resizable BAR", false, "Activado: el procesador ve toda la memoria de la placa.", "");
            }
            if (Card.Lanes > 0 && Card.MostLanes >= 8) { if (Card.Lanes <= 4) row("ranura", "Conexión de la placa de video", true, "Tu placa de video usa " + Card.Lanes + " líneas de las " + Card.MostLanes + " que tiene: los datos le llegan más despacio.", "Con la PC desenchufada, pasala a la ranura larga más cercana al procesador y empujala hasta que trabe."); else row("ranura", "Conexión de la placa de video", false, "Usa " + Card.Lanes + " líneas.", ""); }
        }
        // Se apaga solo desde NVIDIA App: cerrarla o tocar el registro no sirve, el servicio la vuelve a abrir.
        if (Overlay > 0) row("superposicion", "Superposición de NVIDIA", true, "Está abierta todo el tiempo y usa " + Data.Size(Overlay) + " de memoria. Con los filtros de juego encendidos puede restar hasta un 10 % de los FPS.", "Si no grabás ni la abrís con Alt + Z, apagala: en NVIDIA App, Configuración, «Superposición de NVIDIA».");
        List<DriveState> late = Drives.FindAll(one => one.Advice == "Conviene"); if (late.Count > 0) row("discos", "Optimización de los discos", true, string.Join(", ", late.ConvertAll(one => one.Letter + ":").ToArray()) + " lleva más de un mes sin optimizarse o tiene los archivos en pedazos: abrir y guardar tarda más.", "Tocá «Optimizar discos», en Optimizar o en Disco › Más."); else if (Drives.Exists(one => one.Advice == "Bien")) row("discos", "Optimización de los discos", false, "Windows los optimizó hace menos de un mes.", "");
        for (int i = 0; i < Screens.Length; i++)
        {
            ScreenRates.Rate one = Screens[i]; string name = Screens.Length > 1 ? "Monitor " + (i + 1) : "Monitor"; if (one.Max >= 75 && one.Now <= one.Max - 10) row("monitor", name, true, "Está a " + one.Now + " Hz y puede mostrar " + one.Max + " Hz: todo se vería más fluido.", "En Configuración de Windows, Pantalla, Pantalla avanzada, elegí la frecuencia más alta."); else if (one.Now > 1) row("monitor", name, false, "Está a " + one.Now + " Hz, lo más alto que permite con esta resolución.", "");
        }
        return rows;
    }
    // Qué avisar sobre Resizable BAR, que se enciende en el BIOS y la app no puede cambiar: cada dos semanas mientras siga apagado, y una vez al quedar bien. Título, texto y si ya está listo.
    public static string[] BarNotice(List<HiddenLimit> limits, string last, DateTime now)
    {
        HiddenLimit bar = limits.Find(one => one.Id == "rebar"); if (bar == null) return null; DateTime when; bool said = DateTime.TryParse(last, out when); if (!bar.Bad) return said ? new[] { "Resizable BAR ya está activado", "El procesador ve toda la memoria de tu placa de video.", "listo" } : null; if (said && (now - when).TotalDays < 14) return null;
        return new[] { "Sugerencia: activá Resizable BAR en el BIOS", "El procesador pasa a ver toda la memoria de la placa de video, y no de a 256 MB: más FPS y menos tirones en varios juegos. Los pasos están en Juegos, «Qué arreglé y qué falta».", "" };
    }
}

// ---------------------------------------------------------------- Análisis del sistema
public sealed class SystemFacts
{
    public PcProfile Pc; public string Windows = "", Disk = ""; public bool Insider, Xbox = true, EdgeMain, Outlook; public long Ram, FreeRam; public int Cores, Cpu, DiskFree, Up, Startup; public List<string> Uses = new List<string>(); public List<HiddenLimit> Limits = new List<HiddenLimit>();
    public static bool Edge() { using (RegistryKey key = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\Shell\Associations\UrlAssociations\https\UserChoice")) return key != null && Convert.ToString(key.GetValue("ProgId")).StartsWith("MSEdge", StringComparison.OrdinalIgnoreCase); }
    public static List<string> UsesOf(Hashtable settings) { return settings.ContainsKey("Usos") ? Memory_.Texts(settings, "Usos") : new List<string> { "juegos", "internet", "oficina" }; }
    // clock: el uso del procesador se mide mientras se lee lo demás.
    public static SystemFacts Read(string folder, List<StartupEntry> startup, PcProfile pc, long[] clock)
    {
        clock = clock ?? PcLook.Times(); pc = pc ?? PcProfile.Read(); WindowsEdition edition = WindowsEdition.Read(); var drive = new DriveInfo(Path.GetPathRoot(Environment.SystemDirectory)); var made = new SystemFacts { Pc = pc, Windows = edition.Product + " " + edition.Version, Insider = edition.Insider, Ram = GameBooster.TotalMemory(), FreeRam = GameBooster.FreeMemory(), Cores = PcLook.Cores(), Disk = pc.SystemOn, DiskFree = (int)Math.Round(100.0 * drive.AvailableFreeSpace / Math.Max(1, drive.TotalSize)), Up = (int)Math.Round((DateTime.Now - Tweaker.BootTime()).TotalDays), Startup = startup.FindAll(one => one.On).Count, Uses = UsesOf(Data.Read(Path.Combine(folder, "ajustes.json"))), EdgeMain = Edge() };
        // Si no se pudo averiguar, cuenta como que se usa: ante la duda no se toca.
        try { var names = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase); AppShelf.StoreNames(names, new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase)); if (names.Count > 0) { made.Xbox = false; foreach (string family in names.Keys) if (family.StartsWith("Microsoft.GamingApp_", StringComparison.OrdinalIgnoreCase)) made.Xbox = true; } } catch (Exception) { }
        using (RegistryKey key = Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\OUTLOOK.EXE")) made.Outlook = key != null; try { made.Limits = LimitFacts.Read(pc.Drives).Check(); } catch (Exception) { } made.Cpu = PcLook.Percent(clock, 500); return made;
    }
}
// Qué tan cargada está la PC (0 liviana, 1 algo cargada, 2 muy cargada) y por qué.
public sealed class SystemLoad
{
    public int Level, Points; public List<string> Reasons = new List<string>(); public string Name { get { return new[] { "liviana", "algo cargada", "muy cargada" }[Level]; } } private const double GB = 1L << 30;
    private void Add(int points, string why) { Points += points; Reasons.Add(why); }
    public static SystemLoad Of(SystemFacts facts)
    {
        var made = new SystemLoad(); double free = 100.0 * facts.FreeRam / Math.Max(1, facts.Ram);
        if (facts.Ram <= 4.5 * GB) made.Add(3, "tiene poca memoria"); else if (facts.Ram <= 8.5 * GB) made.Add(1, "tiene la memoria justa"); if (free < 15) made.Add(3, "le queda " + (int)Math.Round(free) + " % de memoria libre"); else if (free < 25) made.Add(1, "la memoria está bastante ocupada");
        if (facts.Cores <= 2) made.Add(3, "el procesador es chico"); else if (facts.Cores <= 4) made.Add(1, "el procesador es modesto"); if (facts.Cpu >= 70) made.Add(2, "el procesador está al " + facts.Cpu + " %"); if (facts.Disk == "Disco rígido") made.Add(3, "Windows está en un disco rígido"); if (facts.DiskFree < 10) made.Add(2, "al disco le queda " + facts.DiskFree + " % libre");
        if (facts.Startup >= 8) made.Add(facts.Startup >= 15 ? 2 : 1, facts.Startup + " programas se abren solos"); made.Level = made.Points >= 5 ? 2 : made.Points >= 2 ? 1 : 0; return made;
    }
}

// Algo que conviene hacer. Kind: Ajuste, Dormir, Solo, Cerrar, Limite o Arranque.
public sealed class PlanItem { public string Kind, Id, Group, Name, Cost; public bool Admin, Marked; public int Score; public StartupEntry Start; public ChronicLoad Limit; }
public sealed class SystemAnalysis
{
    public int Score; public SystemFacts Facts; public SystemLoad Load; public List<PlanItem> Plan = new List<PlanItem>(); public List<string> Tips = new List<string>(); public bool WithAI, Installed; public List<TweakState> Tweaks = new List<TweakState>();
    private static readonly Dictionary<string, int> basis = new Dictionary<string, int> { { "entrega", 70 }, { "compatibilidad", 68 }, { "telemetria", 65 }, { "widgets", 63 }, { "edge", 63 }, { "reabrir-apps", 62 }, { "chrome", 58 }, { "servicios", 62 }, { "servicios-juntos", 56 }, { "xbox", 62 }, { "destacados", 61 }, { "opinion", 61 }, { "a-medida", 61 }, { "bloqueo", 50 }, { "actividad", 50 }, { "errores", 48 }, { "efectos", 48 }, { "transparencias", 48 }, { "animaciones", 46 }, { "sysmain", 35 }, { "indice", 35 } };
    private static bool In(string one, params string[] some) { return Array.IndexOf(some, one) >= 0; }

    // Puntaje de 0 a 100 según esta PC. 0: no se propone. Lo que no está en la tabla es cuestión de gusto o rompe algo que podés estar usando (impresora, avisos de las apps de la Store, Game Pass), así que el análisis no lo toca: queda en la lista para marcarlo a mano.
    public static int ScoreOf(string id, string group, string state, SystemFacts facts, int level)
    {
        bool games = facts.Uses.Contains("juegos"), office = facts.Uses.Contains("oficina"), web = facts.Uses.Contains("internet"); if (state == "Bien" || (id == "xbox" && facts.Xbox) || (id == "telemetria" && facts.Insider) || (id == "indice" && (facts.Outlook || facts.Disk != "Disco rígido"))) return 0;
        // Para qué se usa la PC. Se suman: lo que un uso necesita no se toca, aunque a otro le convenga. Sin «limite-energia», los programas de fondo compiten de igual a igual con el juego.
        if ((games && In(id, "xbox", "limite-energia")) || (office && In(id, "indice", "actividad")) || (web && facts.EdgeMain && id == "edge")) return 0;
        // Los avisos de permiso los decide cada uno: están en «Ver todos», pero el análisis no los propone.
        if (id == "uac") return 0; if (state == "Recomendado") return 88; if (games && In(id, "gpu", "juegos-ventana", "multimedia")) return 66; if (web && id == "entrega") return 80; if (office && id == "menus") return 64;
        int made; if (!basis.TryGetValue(id, out made)) return 0; if (group == "Segundo plano" || group == "Fluidez") { made += 8 * level; if (facts.Ram <= 8.5 * (1L << 30) || facts.Cores <= 4) made += 10; } return Math.Min(95, made);
    }
    // De 0 a 100: baja por lo que pesa en esta PC (hasta 50) y por lo que falta mejorar (hasta 40). No es una medida de velocidad.
    public static int Tune(int points, int missing) { return 100 - Math.Min(50, 5 * points) - Math.Min(40, 4 * missing); }
    private static string[] Features(string id, string group, int level) { return new[] { "aj", "aj:" + id, "aj-grupo:" + group, "aj-carga:" + group + "/" + level }; }
    // La IA aprende de cada plan: qué dejaste marcado, qué sacaste y qué deshiciste. Va aparte de lo que aprende de las sugerencias.
    public static void Learn(string folder, IEnumerable<PlanItem> tweaks, ICollection<string> accepted, int level) { LocalAI.Learn(folder, "Optimizar", model => { foreach (PlanItem one in tweaks) Suggester.Teach(model, Features(one.Id, one.Group, level), accepted.Contains(one.Id)); }); }

    // El análisis completo: cómo está la PC, qué conviene cambiar y qué no puede arreglar un ajuste.
    public static SystemAnalysis Read(string folder, List<StartupEntry> startup, Action<string> says)
    {
        if (says != null) says("Analizando tu PC…"); long[] clock = PcLook.Times(); PcProfile pc = PcProfile.Read(); List<TweakState> tweaks = new Tweaker(folder).States(pc); startup = startup ?? Startup.Find(folder, new List<AppInfo>()); return Judge(folder, startup, tweaks, SystemFacts.Read(folder, startup, pc, clock), Programs.ModelFamily());
    }
    public static SystemAnalysis Judge(string folder, List<StartupEntry> startup, List<TweakState> tweaks, SystemFacts facts, string[] family)
    {
        SystemLoad load = SystemLoad.Of(facts); var memory = new Memory_(folder); List<string> refused = Memory_.Texts(memory.Read(), "Rechazados"); Hashtable settings = Data.Read(Path.Combine(folder, "ajustes.json")), model = LocalAI.Read(folder, "Optimizar"); Func<string, bool> on = name => settings[name] is bool && (bool)settings[name];
        double seen = model == null ? 0 : LocalAI.Number(model["Ejemplos"]); var made = new SystemAnalysis { Facts = facts, Load = load, Tweaks = tweaks, Installed = LocalAI.Installed(folder), WithAI = seen >= LocalAI.Least }; List<PlanItem> plan = made.Plan;
        foreach (TweakState one in tweaks)
        {
            double score = ScoreOf(one.Id, one.Group, one.State, facts, load.Level); if (score == 0) continue;
            // Lo que deshiciste o dejaste sin marcar baja; lo que aceptás, sube. Cuantas más decisiones tuyas vio, más pesa su opinión, hasta un 40 %.
            if (made.WithAI) { double weight = Math.Min(0.4, seen / 60); score = (1 - weight) * score + 100 * weight * Suggester.Chance(model, Features(one.Id, one.Group, load.Level)); } if (score >= 45) plan.Add(new PlanItem { Kind = "Ajuste", Id = one.Id, Group = one.Group, Name = one.Name, Cost = one.Cost, Admin = one.Admin, Score = (int)Math.Round(score), Marked = score >= 60 });
        }
        made.Plan = plan = Order.Stable(plan, (a, b) => b.Score.CompareTo(a.Score)); Func<string, string, string, string, int, bool, PlanItem> own = (kind, id, name, cost, score, marked) => new PlanItem { Kind = kind, Id = id, Group = "Segundo plano", Name = name, Cost = cost, Score = score, Marked = marked && !refused.Contains(id) };
        if (!on("DormirFondo")) plan.Insert(0, own("Dormir", "dormir", "Dormir lo que no uso", "Los programas sin ventana a la vista trabajan al mínimo, sin cerrarse. Al abrirlos se despiertan.", 90, true));
        if (!on("OptimizarSolo")) plan.Add(own("Solo", "solo", "Revisar la carga cada tanto y aligerarla", "Para que dure: miro cada dos minutos y, si algo carga la PC, lo pongo a trabajar al mínimo. Me quedo en la bandeja.", 85, on("Bandeja")));
        if (!on("CerrarSinUso")) plan.Add(own("Cerrar", "cerrar", "Cerrar lo que no uso", "Los que no tienen ventana y no usás hace una semana. Nunca impresoras, la nube, descargas ni algo abierto. Te aviso cuáles.", 84, on("OptimizarSolo")));
        foreach (ChronicLoad one in LoadDiary.Read(folder).ToLimit(settings, family)) { PlanItem limit = own("Limite", "limite|" + one.Name, "Limitar " + one.Title, "De fondo " + (one.Cpu >= 2 ? "usa " + one.Cpu.ToString(CultureInfo.InvariantCulture) + " % del procesador" : "no para de usar el disco") + " casi todos los días. Sigue andando, pero cede el paso. Se saca en Herramientas, «Límite por programa».", 75, true); limit.Limit = one; plan.Add(limit); }
        foreach (StartupEntry one in startup) if (one.On && one.Spare && !one.Careful) plan.Add(new PlanItem { Kind = "Arranque", Id = "arranque|" + one.Id, Group = "Arranque", Name = "Que " + one.Name + " no se abra solo", Cost = one.Reason, Admin = one.Admin, Score = 80, Marked = true, Start = one });
        List<string> tips = made.Tips; List<TweakState> waiting = tweaks.FindAll(one => one.NeedsRestart); if (waiting.Count > 0) tips.Add("Reiniciá la compu para que se noten estos cambios: " + string.Join(", ", waiting.ConvertAll(one => one.Name).ToArray()) + "."); else if (facts.Up >= 7) tips.Add("Reiniciá la compu: hace " + facts.Up + " días que no se apaga del todo.");
        if (facts.DiskFree < 15) tips.Add("Liberá espacio con «Limpieza a fondo», en Limpieza: con el disco lleno, Windows se arrastra."); if (facts.Disk == "Disco rígido") tips.Add("Pasar Windows a un SSD acelera más que todos los ajustes juntos."); else if (facts.Ram <= 4.5 * (1L << 30)) tips.Add("Sumar memoria es lo que más se va a notar."); foreach (HiddenLimit one in facts.Limits) if (one.Bad) tips.Add(one.What + " " + one.Fix);
        List<Hog> hogs = memory.Hogs(); for (int i = 0; i < Math.Min(2, hogs.Count); i++) { Hog one = hogs[i]; tips.Add(one.What == "memoria" ? one.Name + " ocupa " + Data.Size(one.Bytes) + " de memoria aunque no lo uses. Si no lo necesitás, cerralo o quitalo de los que se abren solos." : one.What == "disco" ? one.Name + " usa el disco sin parar cuando no estás. Si no lo dejás trabajando a propósito, fijate si lo necesitás." : one.Name + " usa " + one.Cpu + " % del procesador cuando no estás. Si no lo dejás trabajando a propósito, fijate si lo necesitás."); }
        made.Score = Tune(load.Points, plan.FindAll(one => one.Marked).Count); return made;
    }

    // Los ajustes de Windows que el análisis recomienda y siguen sin hacer. Lo que deshiciste no vuelve: para eso hay que marcarlo a mano.
    public static List<TweakState> Advised(SystemAnalysis made, List<TweakState> now, ICollection<string> refused)
    {
        var some = new List<TweakState>(); if (made == null || now == null) return some; List<PlanItem> plan = made.Plan.FindAll(one => one.Kind == "Ajuste" && one.Marked && !refused.Contains(one.Id)); foreach (PlanItem one in plan) { TweakState state = now.Find(x => x.Id == one.Id); if (state != null && state.State != "Bien") some.Add(state); } return some;
    }

    // Aplica lo elegido del plan. plan es todo lo que se ofreció, para que la IA aprenda también de lo que no quisiste.
    public static List<TweakResult> Apply(string folder, List<PlanItem> plan, ICollection<string> ids, int level, Action<string> says, Tweaker with = null)
    {
        List<PlanItem> tweaks = plan.FindAll(one => one.Kind == "Ajuste"); var done = new List<TweakResult>(); List<string> chosen = tweaks.FindAll(one => ids.Contains(one.Id)).ConvertAll(one => one.Id); if (chosen.Count > 0) done.AddRange((with ?? new Tweaker(folder)).Apply(chosen, says)); done.AddRange(SwitchOff(folder, plan.FindAll(one => one.Kind == "Arranque" && ids.Contains(one.Id)).ConvertAll(one => one.Start)));
        // Si no diste permiso no es un rechazo: solo cuenta lo que se llegó a hacer.
        if (done.Exists(one => one.Ok)) Learn(folder, tweaks, ids, level); return done;
    }
    internal static List<TweakResult> SwitchOff(string folder, List<StartupEntry> items) { var done = new List<TweakResult>(); if (items.Count == 0) return done; string[] errors = Startup.Switch(folder, items, false); for (int i = 0; i < items.Count; i++) done.Add(new TweakResult { Name = items[i].Name, Why = errors[i] ?? "" }); return done; }
}

// ---------------------------------------------------------------- Optimizador automático
public sealed class AutoResult { public List<string> Done = new List<string>(); public int Waiting, Score; public List<ChronicLoad> Limits = new List<ChronicLoad>(); public LightResult Light; }
public sealed class AutoTune
{
    // Lo único que puede cambiar solo: nada de esto quita una función, cambia cómo se ve Windows ni pide permiso. El resto espera tu visto bueno.
    public static readonly string[] Safe = { "modo-juego", "grabacion", "apps-solas", "publicidad", "sugerencias", "recomendados", "destacados", "opinion", "a-medida", "espera-inicio", "menus", "entrega", "edge", "compatibilidad", "turnos", "red-ventana", "cache-servidor", "modo-energia", "trim", "mantenimiento" };
    // En una PC con pocos recursos y cargada, además, lo que es solo adorno: se nota al mover ventanas y no se pierde ninguna función.
    public static bool Allowed(string id, bool weak, int level) { return Array.IndexOf(Safe, id) >= 0 || (weak && level >= 1 && (id == "transparencias" || id == "efectos")); }

    private readonly string folder;
    // Para probar sin tocar Windows.
    public Func<bool> Idle, Asks; public Func<object[]> Sample; public Func<SystemAnalysis> Look; public Func<List<string>, List<TweakResult>> Change; public Func<List<StartupEntry>, List<TweakResult>> SwitchOff; public Func<LightResult> Lighten;
    public AutoTune(string folder)
    {
        this.folder = folder; Idle = () => { try { return Presence.IdleSeconds() >= 60 && !Presence.IsBusy(); } catch (Exception) { return false; } }; Asks = Raised.Prompts; Sample = () => SampleNow(5); Look = () => SystemAnalysis.Read(folder, null, null); Change = ids => new Tweaker(folder).Apply(ids, null); SwitchOff = items => SystemAnalysis.SwitchOff(folder, items);
        // Solo si elegiste dormir lo que no usás: sin eso no se toca a ningún programa.
        Lighten = () => { Hashtable settings = Data.Read(Path.Combine(folder, "ajustes.json")); return Sleeper.Ready && settings["DormirFondo"] is bool && (bool)settings["DormirFondo"] ? new Lighter(folder).Run(false, false, null) : null; };
    }
    // Una vez por día, con la compu enchufada y sin tocar por diez minutos. idle: segundos sin uso, o -1 si no se sabe.
    public bool Due(bool on, int idle, bool battery) { DateTime last; return on && !battery && idle >= 600 && (!DateTime.TryParse(new Memory_(folder).Read()["Fecha"] as string, out last) || (DateTime.Now - last).TotalHours >= 24); }
    // Qué programas cargan la PC cuando está libre: procesador, disco, o mucha memoria sin tener una ventana. Solo los que se notan.
    private static object[] SampleNow(int seconds)
    {
        double big = Math.Max(700.0 * (1 << 20), 0.06 * GameBooster.TotalMemory()); var found = new List<object>();
        foreach (LiveProgram one in ProcessBoard.Measure(1000 * seconds, false)) { if (Programs.Ours(one.Name)) continue; double cpu = Math.Round(one.Cpu, 1); bool heavy = one.Kind == "Fondo" && one.Memory >= big, disk = one.Disk >= 1 << 20; if (cpu >= 3 || heavy || disk) found.Add(new Hashtable { { "Nombre", one.Name }, { "Titulo", one.Title }, { "Cpu", cpu >= 3 ? cpu : 0.0 }, { "Bytes", heavy ? one.Memory : 0L }, { "Disco", disk ? (long)one.Disk : 0L } }); } return found.ToArray();
    }
    private static object[] Last(object list, object one, int most) { var all = new List<object>(); foreach (object x in Data.Many(list)) if (x != null) all.Add(x); all.Add(one); if (all.Count > most) all.RemoveRange(0, all.Count - most); return all.ToArray(); }

    // Aplica lo seguro y deja anotado el resto. Si volvés a usar la compu, no cambia nada y prueba otro día.
    public AutoResult Run()
    {
        if (!Idle()) return null; object[] programs = Sample(); SystemAnalysis tune = Look(); if (!Idle()) return null; var memory = new Memory_(folder); Hashtable state = memory.Read(); List<string> refused = Memory_.Texts(state, "Rechazados"), used = Memory_.Texts(state, "Aplicados");
        // Lo que necesita permisos también, si Windows los da sin mostrar su cartel.
        bool silent = !Asks(); List<PlanItem> safe = tune.Plan.FindAll(one => one.Kind == "Ajuste" && one.Marked && (silent || !one.Admin) && Allowed(one.Id, Sleeper.Weak, tune.Load.Level) && !refused.Contains(one.Id) && !used.Contains(one.Id)), dead = tune.Plan.FindAll(one => one.Kind == "Arranque" && !one.Admin && one.Cost.StartsWith("Su programa ya no existe", StringComparison.Ordinal) && !used.Contains(one.Id));
        var done = new List<TweakResult>(); if (safe.Count > 0) done.AddRange(Change(safe.ConvertAll(one => one.Id))); if (dead.Count > 0) done.AddRange(SwitchOff(dead.ConvertAll(one => one.Start)));
        // Los límites los pone la ventana, que es la que guarda los ajustes. Pocos por vez: así se nota cuál molestó, si alguno molesta.
        List<PlanItem> limits = tune.Plan.FindAll(one => one.Kind == "Limite" && one.Marked && !refused.Contains(one.Id) && !used.Contains(one.Id)); if (limits.Count > 3) limits.RemoveRange(3, limits.Count - 3); var made = new AutoResult { Limits = limits.ConvertAll(one => one.Limit) }; foreach (TweakResult one in done) if (one.Ok) made.Done.Add(one.Name); foreach (PlanItem one in limits) made.Done.Add(one.Name);
        // Una sola vez cada uno: si después aparece de nuevo como estaba, lo cambió alguien y se respeta.
        var tried = new List<string>(); foreach (List<PlanItem> some in new[] { safe, dead, limits }) foreach (PlanItem one in some) tried.Add(one.Id); made.Waiting = tune.Plan.FindAll(one => one.Marked && !tried.Contains(one.Id) && !refused.Contains(one.Id)).Count; made.Score = SystemAnalysis.Tune(tune.Load.Points, made.Waiting);
        memory.Change(all => { string now = DateTime.Now.ToString("o"); Memory_.AddTo(all, "Aplicados", tried); all["Muestras"] = Last(all["Muestras"], new Hashtable { { "Fecha", now }, { "Programas", programs } }, 14); all["Puntajes"] = Last(all["Puntajes"], new Hashtable { { "Fecha", now }, { "Puntaje", made.Score } }, 60); all["Fecha"] = now; all["Ultimos"] = made.Done.ToArray(); all["Esperan"] = made.Waiting; });
        // Al final, y con lo de recién ya cambiado, aligera lo que está andando y mide cuánto se ganó.
        if (Idle()) try { made.Light = Lighten(); } catch (Exception) { } return made;
    }
}

// ---------------------------------------------------------------- Qué usa la memoria
public sealed class MemoryUse
{
    public long Total, Free, Windows, Yours; public List<LiveProgram> Programs = new List<LiveProgram>(); public long Rest { get { return Math.Max(0, Total - Free - Windows - Yours); } } public int Share { get { return (int)Math.Round(100.0 * Free / Math.Max(1, Total)); } }
    public static MemoryUse Read(int top)
    {
        var made = new MemoryUse { Total = GameBooster.TotalMemory(), Free = GameBooster.FreeMemory() }; foreach (LiveProgram one in ProcessBoard.Measure(0, false)) { if (one.Kind == "Windows") made.Windows += one.Memory; else made.Yours += one.Memory; if (made.Programs.Count < top) made.Programs.Add(one); } return made;
    }
}

// ---------------------------------------------------------------- Apps que vienen con Windows
public sealed class BundledApp
{
    public string Package = "", Name = "", What = "", Store = "", Full = "", Family = "", Why = ""; public bool Installed, FromStore; public bool Ok { get { return Why.Length == 0 && !FromStore; } }
    // Solo las que nada más necesita, con su lugar en la Microsoft Store para volver. Paquete, nombre, qué se pierde y código de la Store.
    public static readonly string[][] Known = {
        new[] { "Microsoft.BingNews", "Noticias", "Las noticias de Microsoft. No afecta a los navegadores.", "9WZDNCRFHVFW" },
        new[] { "Microsoft.BingWeather", "El Tiempo", "La app del pronóstico.", "9WZDNCRFJ3Q2" },
        new[] { "Microsoft.GetHelp", "Obtener ayuda", "La ayuda de Microsoft. Algunos solucionadores de problemas de Configuración la usan.", "9PKDZBMV1H3T" },
        new[] { "Microsoft.Getstarted", "Sugerencias", "Los consejos para aprender a usar Windows.", "9WZDNCRDTBJJ" },
        new[] { "Microsoft.MicrosoftSolitaireCollection", "Solitario", "Los juegos de cartas de Microsoft.", "9WZDNCRFHWD2" },
        new[] { "Microsoft.MicrosoftOfficeHub", "Microsoft 365", "El acceso a Office. Word, Excel y los demás siguen instalados.", "9WZDNCRD29V9" },
        new[] { "Microsoft.People", "Contactos", "La agenda de contactos vieja.", "9NBLGGH10PG8" },
        new[] { "Microsoft.Todos", "Microsoft To Do", "Las listas de tareas. Quedan guardadas en tu cuenta de Microsoft.", "9NBLGGH5R558" },
        new[] { "Microsoft.WindowsFeedbackHub", "Centro de opiniones", "Mandarle quejas y sugerencias a Microsoft.", "9NBLGGH4R32N" },
        new[] { "Microsoft.WindowsMaps", "Mapas", "Los mapas de Microsoft.", "9WZDNCRDTBVB" },
        new[] { "Clipchamp.Clipchamp", "Clipchamp", "El editor de videos.", "9P1J8S7CCWWT" },
        new[] { "Microsoft.PowerAutomateDesktop", "Power Automate", "Automatizar tareas repetitivas.", "9NFTCH6J7FHV" },
        new[] { "Microsoft.ZuneVideo", "Películas y TV", "El reproductor de videos viejo.", "9WZDNCRFJ3P2" },
        new[] { "Microsoft.Microsoft3DViewer", "Visor 3D", "Abrir modelos 3D.", "9NBLGGH42THS" },
        new[] { "Microsoft.MSPaint", "Paint 3D", "El Paint para dibujar en 3D. El Paint común queda.", "9NBLGGH5FV99" },
        new[] { "Microsoft.YourPhone", "Enlace Móvil", "Ver las fotos, los mensajes y las llamadas del celular en la PC.", "9NMPJ99VJBWV" },
        new[] { "MicrosoftCorporationII.MicrosoftFamily", "Family Safety", "El control de las cuentas de los chicos. Si la usás, no la quites.", "9PDJDJS743XF" },
        new[] { "Microsoft.OutlookForWindows", "Outlook nuevo", "El correo. Si lo leés ahí, no la quites.", "9NRX63209R7B" },
        new[] { "Microsoft.Copilot", "Copilot", "El asistente de Microsoft.", "9NHT9RB2F4HD" },
        new[] { "7EE7776C.LinkedInforWindows", "LinkedIn", "El acceso a LinkedIn.", "9WZDNCRFJ4Q7" },
        new[] { "MicrosoftCorporationII.QuickAssist", "Asistencia rápida", "Dejar que otra persona maneje tu PC para ayudarte.", "9P7BP5VNWKX5" } };
    private static string File_(string folder) { return Path.Combine(folder, "apps-windows.json"); }
    private static List<Hashtable> Gone(string folder) { var made = new List<Hashtable>(); foreach (object one in Data.Many(Data.Read(File_(folder))["Quitadas"])) if (one is Hashtable) made.Add((Hashtable)one); return made; }
    // packages: nombre, nombre completo y familia de cada paquete; nada, los de Windows.
    public static List<BundledApp> Find(string folder, List<string[]> packages)
    {
        packages = packages ?? AppShelf.PackageNames(); List<Hashtable> gone = Gone(folder); var made = new List<BundledApp>();
        foreach (string[] one in Known) { string[] here = packages.Find(x => Programs.Same(x[0], one[0])); Hashtable old = gone.Find(x => Programs.Same(x["Paquete"] as string, one[0])); if (here != null || old != null) made.Add(new BundledApp { Package = one[0], Name = one[1], What = one[2], Store = one[3], Installed = here != null, Full = here == null ? "" : here[1], Family = here != null ? here[2] : old["Familia"] as string ?? "" }); } return made;
    }
    // Quita o vuelve a poner. Es solo para tu cuenta: no pide permiso de administrador.
    public static void Switch(string folder, List<BundledApp> some, Action<string> says)
    {
        foreach (BundledApp one in some)
        {
            says(one.Installed ? "Quitando " + one.Name + "…" : "Volviendo a instalar " + one.Name + "…"); BundledApp app = one; Action<bool> note = off => Data.Update(File_(folder), was => { var all = was as Hashtable ?? new Hashtable(StringComparer.CurrentCultureIgnoreCase); List<object> list = Gone(folder).FindAll(x => !Programs.Same(x["Paquete"] as string, app.Package)).ConvertAll(x => (object)x); if (off) list.Add(new Hashtable { { "Paquete", app.Package }, { "Familia", app.Family }, { "Fecha", DateTime.Now.ToString("o") } }); all["Quitadas"] = list.ToArray(); return all; });
            try
            {
                if (one.Installed) { Remover.RemovePackage(one.Full); note(true); Records.Log(folder, "App de Windows quitada", one.Name, 0, ""); }
                // Si Windows todavía guarda los archivos, vuelve al instante; si no, se baja de la Store.
                else { try { Remover.RegisterPackage(one.Family); } catch (Exception) { one.FromStore = true; } if (!one.FromStore) { note(false); Records.Log(folder, "App de Windows de vuelta", one.Name, 0, ""); } }
            }
            catch (Exception) { one.Why = "Windows no lo permitió"; }
        }
    }
}
