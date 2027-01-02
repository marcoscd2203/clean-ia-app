using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Text.RegularExpressions;

// Programas abiertos que hacen el mismo trabajo y se pisan. Solo avisa: no cierra ni cambia nada.
public sealed class Clash { public string Job = "", Why = ""; public bool Bad; public List<string> Names = new List<string>(); }
public static class Clashes
{
    private sealed class Group { public string Job, Why; public int Least; public bool Bad; public string[] Who; }
    private static readonly Group[] groups = {
        new Group { Job = "Ventiladores", Least = 2, Bad = true, Why = "Dos programas mandando sobre los mismos ventiladores los hacen subir y bajar sin sentido. Dejá que los maneje uno solo.", Who = new[] { "^fancontrol$>FanControl", "^(armourycrate.*|armoury ?crate.*|asusfancontrolservice)$>Armoury Crate", "^icue$>iCUE", "^nzxt cam$>NZXT CAM", "^(msi\\.centralserver|msi center|dragoncenter.*)$>MSI Center", "^speedfan$>SpeedFan", "^argus ?monitor$>Argus Monitor" } },
        new Group { Job = "Ajustes de la placa de video", Least = 2, Bad = true, Why = "Cada uno pone su propia velocidad y su propio límite, y gana el último que se abre. Quedate con uno.", Who = new[] { "^msiafterburner$>MSI Afterburner", "^precisionx.*$>EVGA Precision", "^gputweak.*$>GPU Tweak", "^trixx$>TRIXX", "^(xtremeengine|aorus)$>AORUS Engine" } },
        new Group { Job = "Luces", Least = 2, Bad = true, Why = "Se pelean por las mismas luces, y suelen gastar procesador todo el tiempo. Con uno alcanza.", Who = new[] { "^openrgb$>OpenRGB", "^signalrgb.*$>SignalRGB", "^icue$>iCUE", "^rgbfusion$>RGB Fusion", "^(lightingservice|aurasync|aura)$>Aura Sync", "^mysticlight.*$>Mystic Light" } },
        new Group { Job = "Optimizadores", Least = 1, Why = "Hace un trabajo parecido al mío. Si los dos cambian lo mismo, es difícil saber qué sirvió: dejá que cada ajuste lo maneje uno solo.", Who = new[] { "^ccleaner(64)?$>CCleaner", "^(asc|ascservice|asctray)$>Advanced SystemCare", "^(processlasso|processgovernor)$>Process Lasso", "^razercortex$>Razer Cortex", "^(wisecare365|bootbooster)$>Wise Care 365", "^(integrator|memdefrag)$>Glary Utilities" } },
        new Group { Job = "Información sobre el juego", Least = 2, Why = "Cada uno dibuja encima del juego. Si un juego se cierra o da tirones, probá con uno solo.", Who = new[] { "^rtss$>RivaTuner", "^overwolf$>Overwolf", "^nvidia (overlay|share)$>NVIDIA", "^medal$>Medal", "^(fraps|bandicam|bdcam)$>Bandicam", "^radeonsoftware$>AMD Adrenalin" } }
    };
    public static List<Clash> Judge(IEnumerable<string> running)
    {
        List<string> open = running.Distinct(StringComparer.OrdinalIgnoreCase).ToList(); var made = new List<Clash>();
        foreach (Group group in groups) { List<string> names = group.Who.Where(who => open.Exists(one => Regex.IsMatch(one, who.Split('>')[0], RegexOptions.IgnoreCase))).Select(who => who.Split('>')[1]).Distinct().ToList(); if (names.Count >= group.Least) made.Add(new Clash { Job = group.Job, Why = group.Why, Bad = group.Bad, Names = names }); }
        return made;
    }
    public static List<Clash> Look() { var names = new List<string>(); foreach (Process one in Process.GetProcesses()) using (one) names.Add(one.ProcessName); return Judge(names); }
}
