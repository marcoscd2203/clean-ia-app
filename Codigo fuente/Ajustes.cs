using System;
using System.Collections;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text.RegularExpressions;
using System.Threading;
using Microsoft.Win32;

// Los ajustes de Windows, sin PowerShell: el catálogo, cómo está cada uno, cambiarlo y dejarlo como estaba. Las mismas reglas que Optimizar.ps1.
// Para sumar uno: tiene que hacer algo comprobable, decir qué se pierde y poder deshacerse. Lo que baja la seguridad va aparte, en Modes.

// Un valor de Windows: dónde está, qué conviene (Data) y qué hace Windows si no existe (Default). También sirve para anotar cómo estaba antes.
public sealed class TweakValue
{
    public string Kind = "Registro", Path = "", Name = "", Class = "", Data = "", Default = "", ClassBefore = "", Before = ""; public Func<string, bool> Fits; public bool OnlyIfThere, Delete, Existed, Removed;
    public string Key { get { return Kind + "|" + Path + "|" + Name; } }
    public bool Admin { get { return Kind == "Tarea" || Kind == "Red" || Path.StartsWith(@"HKLM\", StringComparison.OrdinalIgnoreCase) || Path.StartsWith(@"HKCU\Software\Policies\", StringComparison.OrdinalIgnoreCase); } }
    public TweakValue If(Func<string, bool> fits) { Fits = fits; return this; }
    public TweakValue Copy() { return (TweakValue)MemberwiseClone(); }
    public bool Good(TweakNow now) { string current = now.Exists ? now.Data : Default; return string.Equals(current, Data, StringComparison.OrdinalIgnoreCase) || (Fits != null && Fits(current)); }

    // En optimizar.json: Data es lo que dejó la app; Before, lo que había.
    internal static TweakValue Saved(Hashtable one)
    {
        Func<string, string> text = name => Convert.ToString(one[name], CultureInfo.InvariantCulture) ?? ""; Func<string, bool> yes = name => one[name] is bool && (bool)one[name];
        return new TweakValue { Kind = text("Tipo"), Path = text("Ruta"), Name = text("Valor"), Class = text("Clase"), Data = text("Despues"), ClassBefore = text("ClaseAntes"), Before = text("Antes"), Existed = yes("Existia"), Removed = yes("Quitado") };
    }
    internal Hashtable Save()
    {
        var one = new Hashtable { { "Tipo", Kind }, { "Ruta", Path }, { "Valor", Name }, { "Clase", Class }, { "Existia", Existed }, { "ClaseAntes", ClassBefore }, { "Antes", Before }, { "Despues", Data } }; if (Removed) one["Quitado"] = true; return one;
    }
    // Para el proceso con permiso.
    internal Hashtable Order() { return new Hashtable { { "Tipo", Kind }, { "Ruta", Path }, { "Valor", Name }, { "Clase", Class }, { "Dato", Data }, { "Borrar", Delete } }; }
    internal static TweakValue Ordered(Hashtable one) { TweakValue made = Saved(one); made.Data = one["Dato"] as string ?? ""; made.Delete = one["Borrar"] is bool && (bool)one["Borrar"]; return made; }
}
public sealed class TweakNow { public bool Exists; public string Class = "", Data = ""; }
public sealed class Tweak { public string Id, Group, Name, Good, Bad, Restart, What, Cost; public bool Advised, OnlyThere, OnlyBad; public TweakValue[] Values; }
// Lo que cambió la app, como queda anotado.
public sealed class TweakChange { public string Id = "", Name = "", Date = ""; public List<TweakValue> Values = new List<TweakValue>(); }
// Un ajuste como está ahora en esta PC. State: Recomendado, Opcional o Bien.
public sealed class TweakState { public string Id, Group, Name, Now, State, What, Cost, Restart, Since; public bool NeedsRestart, Admin, AdminUndo, Changed; public List<TweakValue> Pending = new List<TweakValue>(); }
public sealed class TweakResult { public string Id = "", Name = "", Why = "", Restart = "", Point = ""; public bool Ok { get { return Why.Length == 0; } } }
public sealed class PcProfile
{
    public int Build; public long Ram; public bool Chrome, Portable, Hibernates, HasSsd; public string SystemOn = ""; public List<DriveState> Drives = new List<DriveState>(); public Dictionary<string, string> Plans = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
    private static readonly string[,] known = { { "381b4222-f694-41f0-9685-ff5bb260df2e", "Equilibrado" }, { "8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c", "Alto rendimiento" }, { "a1841308-3541-4fab-bc81-f71556f20b4a", "Economizador" }, { "e9a42b02-d5df-448d-aa00-03f14749eb61", "Máximo rendimiento" } };
    public static PcProfile Read()
    {
        var made = new PcProfile { Ram = GameBooster.TotalMemory(), Drives = Disks.Fixed(), Build = Environment.OSVersion.Version.Build }; string root = Path.GetPathRoot(Environment.SystemDirectory).Substring(0, 1);
        DriveState system = made.Drives.Find(one => string.Equals(one.Letter, root, StringComparison.OrdinalIgnoreCase)); if (system != null) made.SystemOn = system.Kind; made.HasSsd = made.Drives.Exists(one => one.Kind == "SSD");
        foreach (RegistryKey hive in new[] { Registry.LocalMachine, Registry.CurrentUser }) using (RegistryKey key = hive.OpenSubKey(@"SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\chrome.exe")) if (key != null) made.Chrome = true;
        using (RegistryKey all = Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes")) if (all != null) foreach (string id in all.GetSubKeyNames()) using (RegistryKey key = all.OpenSubKey(id))
                    {
                        // Los «overlay» son modos internos de Windows, no planes que se puedan elegir.
                        string name = Convert.ToString(key.GetValue("FriendlyName")) ?? ""; if (name.IndexOf("Overlay", StringComparison.OrdinalIgnoreCase) >= 0) continue; string shown = name.StartsWith("@") ? name.Substring(name.LastIndexOf(',') + 1) : name;
                        for (int i = 0; i < known.GetLength(0); i++) if (string.Equals(id, known[i, 0], StringComparison.OrdinalIgnoreCase)) shown = known[i, 1]; made.Plans[id] = shown;
                    }
        try { made.Portable = WinQuery.Ask(@"root\cimv2", "SELECT PCSystemType FROM Win32_ComputerSystem", "PCSystemType").Exists(one => WinQuery.Long(one["PCSystemType"]) == 2); } catch (Exception) { }
        using (RegistryKey key = Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Control\Power")) made.Hibernates = key != null && Convert.ToString(key.GetValue("HibernateEnabled")) == "1";
        using (RegistryKey key = Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\Windows NT\CurrentVersion")) { int build; if (key != null && int.TryParse(key.GetValue("CurrentBuildNumber") as string, out build)) made.Build = build; } return made;
    }
}

// ---------------------------------------------------------------- Leer y escribir un valor
public static class WindowsValue
{
    private const string Cv = @"HKCU\Software\Microsoft\Windows\CurrentVersion", Policy = @"HKLM\SOFTWARE\Policies\Microsoft", Ccs = @"HKLM\SYSTEM\CurrentControlSet", Schemes = @"SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes";
    private const string Processor = @"54533251-82be-4824-96c1-47b60b740d00", MostSpeed = "bc5038f7-23e0-4960-96da-33abaf5935ec";
    private static readonly string[] network = { "disabled", "highlyrestricted", "restricted", "normal", "experimental" }, modes = { "00000000-0000-0000-0000-000000000000", "961cc777-2547-4f9d-8174-7d86181b8a7a", "3af9b8d9-7c97-431d-ad78-34a8bfea439f", "ded574b5-45a0-4f42-8737-46345c09c238" };
    // Los ajustes «HKCU» se leen y escriben por el SID: así el proceso con permisos toca los de este usuario y no otros.
    public static readonly string Me = System.Security.Principal.WindowsIdentity.GetCurrent().User.Value;
    private static readonly Dictionary<string, string[]> allowed = Allowed();
    private static Dictionary<string, string[]> Allowed()
    {
        var made = new Dictionary<string, string[]>(StringComparer.OrdinalIgnoreCase);
        made[@"HKCU\Software\Microsoft\GameBar"] = new[] { "AutoGameModeEnabled" };
        made[Cv + @"\GameDVR"] = new[] { "HistoricalCaptureEnabled", "AppCaptureEnabled" };
        made[@"HKCU\System\GameConfigStore"] = new[] { "GameDVR_Enabled" };
        made[@"HKCU\Software\Microsoft\DirectX\UserGpuPreferences"] = new[] { "DirectXUserGlobalSettings" };
        made[@"HKCU\Control Panel\Mouse"] = new[] { "MouseSpeed", "MouseThreshold1", "MouseThreshold2" };
        made[@"HKCU\Control Panel\Desktop"] = new[] { "MenuShowDelay", "WaitToKillAppTimeout" };
        made[Cv + @"\Themes\Personalize"] = new[] { "EnableTransparency" };
        made[Cv + @"\ContentDeliveryManager"] = new[] { "SilentInstalledAppsEnabled", "SystemPaneSuggestionsEnabled", "SoftLandingEnabled", "RotatingLockScreenOverlayEnabled", "SubscribedContent-310093Enabled", "SubscribedContent-338387Enabled", "SubscribedContent-338388Enabled", "SubscribedContent-338389Enabled", "SubscribedContent-338393Enabled", "SubscribedContent-353694Enabled", "SubscribedContent-353696Enabled" };
        made[Cv + @"\Explorer\Advanced"] = new[] { "ShowSyncProviderNotifications", "Start_IrisRecommendations", "TaskbarAnimations", "ListviewShadow", "ListviewAlphaSelect", "HideFileExt" };
        made[Cv + @"\Explorer\Serialize"] = new[] { "StartupDelayInMSec" };
        made[Cv + @"\UserProfileEngagement"] = new[] { "ScoobeSystemSettingEnabled" };
        made[Cv + @"\AdvertisingInfo"] = new[] { "Enabled" };
        made[Cv + @"\Privacy"] = new[] { "TailoredExperiencesWithDiagnosticDataEnabled" };
        made[Cv + @"\SearchSettings"] = new[] { "IsDynamicSearchBoxEnabled" };
        made[Cv + @"\BackgroundAccessApplications"] = new[] { "GlobalUserDisabled" };
        made[@"HKCU\Software\Microsoft\Siuf\Rules"] = new[] { "NumberOfSIUFInPeriod" };
        made[@"HKCU\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32"] = new[] { "" };
        made[@"HKCU\Software\Policies\Microsoft\Windows\Explorer"] = new[] { "DisableSearchBoxSuggestions" };
        made[Policy + @"\Windows\AppPrivacy"] = new[] { "LetAppsRunInBackground" };
        made[Policy + @"\Windows\DeliveryOptimization"] = new[] { "DODownloadMode" };
        made[Policy + @"\Windows\DataCollection"] = new[] { "AllowTelemetry" };
        made[Policy + @"\Windows\System"] = new[] { "PublishUserActivities", "UploadUserActivities", "EnableSmartScreen" };
        made[Policy + @"\Windows\Windows Feeds"] = new[] { "EnableFeeds" };
        made[Policy + @"\Windows\Windows Search"] = new[] { "AllowCortana" };
        made[Policy + @"\Windows\WindowsAI"] = new[] { "DisableAIDataAnalysis" };
        made[Policy + @"\Dsh"] = new[] { "AllowNewsAndInterests" };
        made[Policy + @"\Edge"] = new[] { "StartupBoostEnabled", "BackgroundModeEnabled" };
        made[@"HKLM\SOFTWARE\Policies\Google\Chrome"] = new[] { "BackgroundModeEnabled" };
        made[@"HKCU\Software\Microsoft\Windows NT\CurrentVersion\Winlogon"] = new[] { "RestartApps" };
        made[Cv + @"\Explorer\AutoplayHandlers"] = new[] { "DisableAutoplay" };
        made[Policy + @"\Windows\WindowsUpdate"] = new[] { "TargetReleaseVersion", "TargetReleaseVersionInfo", "ProductVersion", "ExcludeWUDriversInQualityUpdate", "SetDisableUXWUAccess" };
        made[Policy + @"\Windows\WindowsUpdate\AU"] = new[] { "NoAutoUpdate", "AUOptions" };
        made[Policy + @"\Windows Defender"] = new[] { "PUAProtection" };
        made[Policy + @"\Windows Defender\Real-Time Protection"] = new[] { "DisableRealtimeMonitoring", "DisableBehaviorMonitoring", "DisableIOAVProtection", "DisableScriptScanning" };
        made[@"HKLM\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient"] = new[] { "EnableMulticast" };
        made[@"HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer"] = new[] { "SmartScreenEnabled" };
        made[@"HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System"] = new[] { "EnableLUA", "ConsentPromptBehaviorAdmin" };
        made[@"HKLM\SOFTWARE\Microsoft\Windows\Windows Error Reporting"] = new[] { "Disabled" };
        made[Ccs + @"\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity"] = new[] { "Enabled" };
        made[Ccs + @"\Control\Lsa"] = new[] { "RunAsPPL" };
        made[Ccs + @"\Control\Terminal Server"] = new[] { "fDenyTSConnections" };
        made[Ccs + @"\Control\Remote Assistance"] = new[] { "fAllowToGetHelp" };
        made[Ccs + @"\Services\LanmanServer\Parameters"] = new[] { "SMB1" };
        made[Ccs + @"\Services\SharedAccess\Parameters\FirewallPolicy\DomainProfile"] = new[] { "EnableFirewall" };
        made[Ccs + @"\Services\SharedAccess\Parameters\FirewallPolicy\StandardProfile"] = new[] { "EnableFirewall" };
        made[Ccs + @"\Services\SharedAccess\Parameters\FirewallPolicy\PublicProfile"] = new[] { "EnableFirewall" };
        made[@"HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\Maintenance"] = new[] { "MaintenanceDisabled" };
        made[@"HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile"] = new[] { "SystemResponsiveness", "NetworkThrottlingIndex" };
        made[Ccs + @"\Control\GraphicsDrivers"] = new[] { "HwSchMode" };
        made[Ccs + @"\Control\Session Manager\Power"] = new[] { "HiberbootEnabled" };
        made[Ccs + @"\Control\Power\PowerThrottling"] = new[] { "PowerThrottlingOff" };
        made[Ccs + @"\Control\FileSystem"] = new[] { "DisableDeleteNotification" };
        made[Ccs + @"\Control\Session Manager\Memory Management"] = new[] { "PagingFiles", "LargeSystemCache" };
        made[Ccs + @"\Control"] = new[] { "SvcHostSplitThresholdInKB" };
        made[Ccs + @"\Control\PriorityControl"] = new[] { "Win32PrioritySeparation" };
        // De los servicios, solo estos y solo su forma de arrancar.
        foreach (string one in new[] { "SysMain", "WSearch", "DiagTrack", "MapsBroker", "Fax", "RetailDemo", "WMPNetworkSvc", "XblAuthManager", "XblGameSave", "XboxNetApiSvc", "Spooler", "wuauserv" }) made[Ccs + @"\Services\" + one] = new[] { "Start" }; return made;
    }
    private static bool In(string one, string[] list) { return Array.Exists(list, x => string.Equals(x, one, StringComparison.OrdinalIgnoreCase)); }
    private static void Run(string file, string arguments, string failed) { int code = AppRules.Launch(file, arguments); if (code != 0) throw new InvalidOperationException(failed + " (código " + code + ")."); }

    // ¿Se puede escribir esto? También lo mira el proceso con permiso: no confía en quien se lo pide.
    public static void Check(TweakValue item)
    {
        Guid plan;
        switch (item.Kind)
        {
            case "Registro":
                string[] names; if (!allowed.TryGetValue(item.Path, out names) || !In(item.Name, names)) throw new InvalidOperationException("Ajuste no permitido."); bool service = Service(item), paging = Same(item.Name, "PagingFiles");
                // El servicio de Windows Update solo se vuelve a habilitar: apagarlo rompe la Microsoft Store.
                if ((item.Path.EndsWith(@"\wuauserv", StringComparison.OrdinalIgnoreCase) && item.Data != "3") || (service && (item.Delete || !Regex.IsMatch(item.Data, @"\A[234]\z")))) throw new InvalidOperationException("Arranque de servicio no permitido.");
                if (paging && (item.Delete || item.Class != "MultiString" || !Regex.IsMatch(item.Data, @"^((\?|[A-Za-z]):\\pagefile\.sys( \d{1,7} \d{1,7})?(\n(?!\z)|\z))*\z", RegexOptions.IgnoreCase))) throw new InvalidOperationException("Memoria virtual no permitida.");
                if (!item.Delete && !paging && item.Class != "DWord" && item.Class != "String") throw new InvalidOperationException("Ese ajuste tiene un formato que no conozco, así que no lo toqué."); return;
            case "Plan": if (!Guid.TryParse(item.Data, out plan)) throw new InvalidOperationException("Plan de energía no permitido."); return;
            case "Tope": if (!Guid.TryParse(item.Path, out plan) || !Regex.IsMatch(item.Data, @"\A([5-9]|[1-9]\d|100)\z")) throw new InvalidOperationException("Tope de procesador no permitido."); return;
            case "Energia": if (!In(item.Data, modes)) throw new InvalidOperationException("Modo de energía no permitido."); return;
            case "Red": if (!In(item.Data, network)) throw new InvalidOperationException("Ajuste de red no permitido."); return;
            case "Tarea": if (!In(item.Path + item.Name, new[] { @"\Microsoft\Windows\Defrag\ScheduledDefrag", @"\Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser" })) throw new InvalidOperationException("Tarea no permitida."); return;
            case "Animaciones": if (!Regex.IsMatch(item.Data, @"\A[01],[01]\z")) throw new InvalidOperationException("Valor no permitido."); return;
            default: throw new InvalidOperationException("Ajuste no permitido.");
        }
    }
    private static bool Same(string a, string b) { return string.Equals(a, b, StringComparison.OrdinalIgnoreCase); }
    private static bool Service(TweakValue item) { return item.Path.StartsWith(Ccs + @"\Services\", StringComparison.OrdinalIgnoreCase) && Same(item.Name, "Start"); }
    private static RegistryKey Hive(string path, string owner, out string sub) { sub = path.Substring(5); if (path.StartsWith(@"HKLM\", StringComparison.OrdinalIgnoreCase)) return Registry.LocalMachine; sub = owner + "\\" + sub; return Registry.Users; }

    public static void Set(TweakValue item, string owner)
    {
        Check(item); Guid plan;
        switch (item.Kind)
        {
            case "Registro":
                string sub; RegistryKey hive = Hive(item.Path, owner, out sub); const string menu = @"\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32";
                // Este ajuste vale con que exista la clave: para deshacerlo hay que quitarla.
                if (item.Delete && sub.EndsWith(menu, StringComparison.OrdinalIgnoreCase)) { hive.DeleteSubKeyTree(sub.Substring(0, sub.LastIndexOf('\\')), false); return; }
                // Un servicio que no está no se inventa.
                using (RegistryKey key = item.Delete || Service(item) ? hive.OpenSubKey(sub, true) : hive.CreateSubKey(sub))
                {
                    if (key == null) return; if (item.Delete) key.DeleteValue(item.Name, false); else if (Same(item.Name, "PagingFiles")) key.SetValue("PagingFiles", item.Data.Split(new[] { '\n' }, StringSplitOptions.RemoveEmptyEntries), RegistryValueKind.MultiString);
                    else if (item.Class == "DWord") key.SetValue(item.Name, int.Parse(item.Data, CultureInfo.InvariantCulture), RegistryValueKind.DWord); else key.SetValue(item.Name, item.Data, RegistryValueKind.String);
                }
                return;
            case "Plan": Run("powercfg.exe", "/setactive " + Guid.Parse(item.Data), "Windows no dejó cambiar el plan de energía"); return;
            // Tope de velocidad del procesador de un plan, enchufada. Si es el plan en uso, recién vale al activarlo de nuevo.
            case "Tope": plan = Guid.Parse(item.Path); Run("powercfg.exe", "/setacvalueindex " + plan + " " + Processor + " " + MostSpeed + " " + item.Data, "Windows no dejó cambiar el tope del procesador"); if (Same(Get(new TweakValue { Kind = "Plan" }, owner).Data, plan.ToString())) AppRules.Launch("powercfg.exe", "/setactive " + plan); return;
            case "Energia": if (!GameBooster.SetPowerMode(item.Data)) throw new InvalidOperationException("Windows no dejó cambiar el modo de energía."); return;
            case "Red": Run("netsh.exe", "int tcp set global autotuninglevel=" + item.Data, "Windows no dejó cambiar la red"); return;
            case "Tarea": Tasks.Enable(item.Path + item.Name, item.Data == "1"); return;
            default: WindowsEffects.SetAnimations(item.Data[0] == '1', item.Data[2] == '1'); return;
        }
    }

    // Cómo está ahora. El dato siempre es texto, para comparar igual lo leído y lo guardado.
    public static TweakNow Get(TweakValue item, string owner)
    {
        var now = new TweakNow { Class = item.Class }; Action<string> is_ = data => { now.Exists = true; now.Class = ""; now.Data = data; };
        switch (item.Kind)
        {
            case "Registro":
                string sub; RegistryKey hive = Hive(item.Path, owner, out sub); using (RegistryKey key = hive.OpenSubKey(sub))
                { object value = key == null ? null : key.GetValue(item.Name, null, RegistryValueOptions.DoNotExpandEnvironmentNames); if (value != null) { var many = value as string[]; now.Exists = true; now.Class = key.GetValueKind(item.Name).ToString(); now.Data = many != null ? string.Join("\n", many) : value is byte[] ? string.Join(" ", Array.ConvertAll((byte[])value, x => x.ToString())) : Convert.ToString(value, CultureInfo.InvariantCulture); } }
                break;
            case "Plan": using (RegistryKey key = Registry.LocalMachine.OpenSubKey(Schemes)) { string active = key == null ? null : key.GetValue("ActivePowerScheme") as string; if (!string.IsNullOrEmpty(active)) is_(active.ToLowerInvariant()); } break;
            case "Tope": using (RegistryKey key = Registry.LocalMachine.OpenSubKey(Schemes + "\\" + item.Path + "\\" + Processor + "\\" + MostSpeed)) { object most = key == null ? null : key.GetValue("ACSettingIndex"); if (most != null) is_(Convert.ToString(most, CultureInfo.InvariantCulture)); } break;
            case "Energia": string mode = GameBooster.PowerMode(); if (mode.Length > 0) is_(mode); break;
            case "Red": try { foreach (Hashtable one in WinQuery.Ask(@"root\StandardCimv2", "SELECT AutoTuningLevelLocal FROM MSFT_NetTCPSetting WHERE SettingName='Internet'", "AutoTuningLevelLocal")) if (one["AutoTuningLevelLocal"] != null && WinQuery.Long(one["AutoTuningLevelLocal"]) <= 4) is_(network[WinQuery.Long(one["AutoTuningLevelLocal"])]); } catch (Exception) { } break;
            case "Tarea": int? state = Tasks.State(item.Path + item.Name); if (state != null) is_(state == 1 ? "0" : "1"); break;
            case "Animaciones": is_(WindowsEffects.GetAnimations()); break;
        }
        return now;
    }
}

// ---------------------------------------------------------------- Punto de restauración de Windows
public static class SystemPoint
{
    // Con permiso, antes de los cambios. «creado», «reciente» (Windows acepta uno por día), «apagado» (la protección del sistema está desactivada) o «error».
    internal static string Create(string name)
    {
        try
        {
            long before = Last(); object service = Com.Call(Com.New("WbemScripting.SWbemLocator"), "ConnectServer", ".", @"root\default"); long code = WinQuery.Long(Com.Call(Com.Call(service, "Get", "SystemRestore"), "CreateRestorePoint", name, 12, 100));
            if (code == 1058) return "apagado"; if (code != 0) return "error"; long after = Last(); return after < 0 ? "apagado" : after == before ? "reciente" : "creado";
        }
        catch (Exception) { return "error"; }
    }
    private static long Last() { long last = -1; foreach (Hashtable one in WinQuery.Ask(@"root\default", "SELECT SequenceNumber FROM SystemRestore", "SequenceNumber")) last = Math.Max(last, WinQuery.Long(one["SequenceNumber"])); return last; }
    // Con varios cambios juntos que piden permiso, antes va un punto de restauración de Windows.
    public static string NameFor(string folder, int count) { object wanted = Data.Read(Path.Combine(folder, "ajustes.json"))["PuntoRestauracion"]; return count >= 2 && !(wanted is bool && !(bool)wanted) ? "NitroSweep: antes de los cambios" : ""; }
    public static string Say(string point)
    {
        switch (point)
        {
            case "creado": return "Antes creé un punto de restauración de Windows.";
            case "reciente": return "Windows ya tenía un punto de restauración de las últimas 24 horas.";
            case "apagado": return "No creé un punto de restauración: la protección del sistema está apagada en Windows. Igual podés deshacer los cambios desde acá.";
            case "error": return "Windows no pudo crear el punto de restauración. Igual podés deshacer los cambios desde acá.";
        }
        return "";
    }
}

// ---------------------------------------------------------------- Los ajustes
public sealed class Tweaker
{
    private const string Cv = @"HKCU\Software\Microsoft\Windows\CurrentVersion", Policy = @"HKLM\SOFTWARE\Policies\Microsoft", Ccs = @"HKLM\SYSTEM\CurrentControlSet";
    private readonly string folder; public string Point = "";
    // Para probar sin tocar Windows: cómo se lee un valor y cómo se escribe la lista. Lo que devuelve el que escribe es por qué falló cada uno.
    public Func<TweakValue, TweakNow> Reader; public Func<List<TweakValue>, string, Dictionary<string, string>> Writer;
    public Tweaker(string folder) { this.folder = folder; Reader = one => WindowsValue.Get(one, WindowsValue.Me); Writer = Write; }
    private string File_ { get { return Path.Combine(folder, "optimizar.json"); } }

    private readonly List<Tweak> made = new List<Tweak>();
    private Tweak T(string id, string group, string name, bool advised, string good, string bad, string restart, string what, string cost, params TweakValue[] values) { var one = new Tweak { Id = id, Group = group, Name = name, Advised = advised, Good = good, Bad = bad, Restart = restart, What = what, Cost = cost, Values = values }; made.Add(one); return one; }
    private static TweakValue V(string path, string name, string good, string usual, string kind = "DWord") { return new TweakValue { Path = path, Name = name, Data = good, Default = usual, Class = kind }; }
    // Cómo arranca un servicio: 2 automático, 3 a pedido, 4 apagado. Si el servicio no está, no cuenta.
    private static TweakValue Service(string name) { TweakValue one = V(Ccs + @"\Services\" + name, "Start", "4", "4"); one.OnlyIfThere = true; return one; }
    private static long Whole(string text) { long value; return long.TryParse(text, NumberStyles.AllowLeadingSign, CultureInfo.InvariantCulture, out value) ? value : long.MaxValue; }
    private static bool Same(string a, string b) { return string.Equals(a, b, StringComparison.OrdinalIgnoreCase); }

    public List<Tweak> Catalog(PcProfile pc)
    {
        lock (made)
        {
            made.Clear(); bool eleven = pc.Build >= 22000;
            T("modo-juego", "Juegos", "Modo Juego", true, "Activado", "Apagado", "", "Le da prioridad al juego y frena Windows Update mientras jugás.", "No perdés nada: solo actúa con un juego abierto.", V(@"HKCU\Software\Microsoft\GameBar", "AutoGameModeEnabled", "1", "1"));
            T("grabacion", "Juegos", "Grabación en segundo plano", true, "Apagada", "Encendida", "", "Deja de grabar todo el tiempo lo que jugás: libera placa de video y disco.", "Perdés «Grabar lo que pasó» de la barra de juegos. Grabar a mano sigue andando.", V(Cv + @"\GameDVR", "HistoricalCaptureEnabled", "0", "0"));
            T("gpu", "Juegos", "Programación de GPU por hardware", false, "Activada", "Apagada", "equipo", "La placa de video organiza su propio trabajo. Hace falta para generar cuadros con DLSS.", "La mejora suele ser chica, y algunas placas viejas andan peor.", V(Ccs + @"\Control\GraphicsDrivers", "HwSchMode", "2", "1")).OnlyThere = true;
            T("captura", "Juegos", "Capturas de la barra de juegos", false, "Apagadas", "Activadas", "sesion", "Apaga del todo el grabador de Xbox. Evita que se cargue con cada juego.", "No vas a poder grabar ni capturar con Windows + G. NVIDIA, AMD y OBS siguen andando.", V(Cv + @"\GameDVR", "AppCaptureEnabled", "0", "1"), V(@"HKCU\System\GameConfigStore", "GameDVR_Enabled", "0", "1"));
            if (eleven)
            {
                // Es una sola línea con varios ajustes: se cambia el que hace falta y el resto queda igual.
                const string direct = @"HKCU\Software\Microsoft\DirectX\UserGpuPreferences"; var line = new List<string>(); foreach (string one in Reader(V(direct, "DirectXUserGlobalSettings", "", "", "String")).Data.Split(';')) if (one.Length > 0 && !one.StartsWith("SwapEffectUpgradeEnable=", StringComparison.OrdinalIgnoreCase)) line.Add(one); line.Add("SwapEffectUpgradeEnable=1");
                T("juegos-ventana", "Juegos", "Juegos en ventana optimizados", false, "Activado", "Apagado", "", "Los juegos de DirectX 10 y 11 en ventana o sin bordes responden más rápido.", "Algún juego viejo puede mostrar fallas de imagen.", V(direct, "DirectXUserGlobalSettings", string.Join(";", line.ToArray()) + ";", "", "String").If(v => v.IndexOf("SwapEffectUpgradeEnable=1", StringComparison.OrdinalIgnoreCase) >= 0));
            }
            T("mouse", "Juegos", "Aceleración del mouse", false, "Apagada", "Activada", "sesion", "El puntero se mueve siempre lo mismo para el mismo movimiento de la mano. Ayuda a apuntar.", "Los primeros días se siente distinto. En una portátil con panel táctil no conviene.", V(@"HKCU\Control Panel\Mouse", "MouseSpeed", "0", "1", "String"), V(@"HKCU\Control Panel\Mouse", "MouseThreshold1", "0", "6", "String"), V(@"HKCU\Control Panel\Mouse", "MouseThreshold2", "0", "10", "String"));
            T("multimedia", "Juegos", "Reserva de procesador y red", false, "Reducida", "Normal", "equipo", "Windows guarda menos procesador para el fondo (10 % en vez de 20 %) y no frena la red con audio o video.", "La mejora casi no se nota. Con mucha red, el sonido puede cortarse.", V(@"HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile", "SystemResponsiveness", "10", "20"), V(@"HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile", "NetworkThrottlingIndex", "-1", "10"));
            string active = Reader(new TweakValue { Kind = "Plan" }).Data; PowerPlan(pc, active);
            // Sin hibernación no hay inicio rápido, diga lo que diga el ajuste.
            const string quick = Ccs + @"\Control\Session Manager\Power";
            if (pc.Hibernates && pc.SystemOn == "SSD") T("inicio-rapido", "Energía", "Inicio rápido", false, "Apagado", "Activado", "", "Al apagar, Windows se cierra del todo. Evita que la compu arrastre problemas de un día para el otro.", "Prende unos segundos más lento; con tu SSD casi no se nota.", V(quick, "HiberbootEnabled", "0", "1"));
            else if (pc.Hibernates && pc.SystemOn == "Disco rígido") T("inicio-rapido", "Energía", "Inicio rápido", true, "Activado", "Apagado", "", "Windows está en un disco rígido: con esto la compu prende bastante más rápido.", "Al apagar no se cierra del todo. Si algo anda raro, usá Reiniciar.", V(quick, "HiberbootEnabled", "1", "1"));
            if (!pc.Portable) T("limite-energia", "Energía", "Freno de energía en segundo plano", false, "Apagado", "Activado", "equipo", "Windows deja de bajarle la velocidad a los programas que no estás mirando. Sirve para procesos largos, como generar imágenes.", "Gasta más energía y calienta más.", V(Ccs + @"\Control\Power\PowerThrottling", "PowerThrottlingOff", "1", "0"));
            T("animaciones", "Fluidez", "Animaciones de Windows", false, "Apagadas", "Activadas", "", "Las ventanas y los menús aparecen de una, sin efectos.", "Se ve más seco. No acelera los programas: solo quita la espera.", new TweakValue { Kind = "Animaciones", Path = @"", Name = "", Data = "0,0", Default = "1,1" });
            T("transparencias", "Fluidez", "Transparencias", false, "Apagadas", "Activadas", "", "Saca el efecto de vidrio de la barra de tareas y los menús. Ayuda en equipos con video integrado.", "Es solo estético. Con una placa de video buena no se nota.", V(Cv + @"\Themes\Personalize", "EnableTransparency", "0", "1"));
            T("menus", "Fluidez", "Demora de los menús", false, "Corta", "Normal", "sesion", "Los submenús clásicos se abren casi al instante (0,1 segundos en lugar de 0,4).", "Pueden abrirse sin querer al pasar el mouse.", V(@"HKCU\Control Panel\Desktop", "MenuShowDelay", "100", "400", "String").If(v => Whole(v) <= 150));
            T("efectos", "Fluidez", "Efectos visuales menores", false, "Apagados", "Activados", "sesion", "Saca las animaciones de la barra de tareas y las sombras de los íconos del escritorio.", "Es estético. En una PC moderna no cambia el rendimiento.", V(Cv + @"\Explorer\Advanced", "TaskbarAnimations", "0", "1"), V(Cv + @"\Explorer\Advanced", "ListviewShadow", "0", "1"), V(Cv + @"\Explorer\Advanced", "ListviewAlphaSelect", "0", "1"));
            T("espera-inicio", "Fluidez", "Espera de los programas de arranque", false, "Sin espera", "Normal", "sesion", "Lo que se abre con Windows arranca enseguida, sin los segundos de espera.", "El escritorio puede tardar más en responder al prender. Mejor apagar en Arranque lo que sobra.", V(Cv + @"\Explorer\Serialize", "StartupDelayInMSec", "0", "10000"));
            T("apagado", "Fluidez", "Espera al apagar", false, "Corta", "Normal", "sesion", "Al apagar, Windows espera 5 segundos y no 20 a los programas que no se cierran.", "Un programa lento puede no llegar a guardar. Guardá tu trabajo antes de apagar.", V(@"HKCU\Control Panel\Desktop", "WaitToKillAppTimeout", "5000", "20000", "String").If(v => Whole(v) <= 5000));
            if (eleven) T("menu-clasico", "Fluidez", "Menú completo del botón derecho", false, "Activado", "Apagado", "sesion", "El menú de Windows 10: muestra todo de una, sin «Mostrar más opciones».", "Perdés el diseño nuevo del menú.", V(@"HKCU\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32", "", "", "no", "String"));
            T("apps-fondo", "Segundo plano", "Apps de la Store en segundo plano", false, "Apagadas", "Permitidas", "sesion", "Las apps de la Store no trabajan si no las abrís. Libera algo de memoria y batería.", "Correo, Alarmas, WhatsApp y otras no avisan con la ventana cerrada.", eleven ? V(Policy + @"\Windows\AppPrivacy", "LetAppsRunInBackground", "2", "0") : V(Cv + @"\BackgroundAccessApplications", "GlobalUserDisabled", "1", "0"));
            T("edge", "Segundo plano", "Edge siempre cargado", false, "Apagado", "Permitido", "sesion", "Edge no queda cargado en memoria cuando lo cerrás ni al prender la compu.", "Abre un poco más lento, y sus ajustes dicen «administrado por tu organización».", V(Policy + @"\Edge", "StartupBoostEnabled", "0", "1"), V(Policy + @"\Edge", "BackgroundModeEnabled", "0", "1"));
            if (pc.Chrome) T("chrome", "Segundo plano", "Chrome abierto después de cerrarlo", false, "Apagado", "Permitido", "sesion", "Chrome se cierra de verdad al cerrar su ventana, y devuelve su memoria.", "Sus avisos llegan solo con Chrome abierto, y sus ajustes dicen «administrado por tu organización».", V(@"HKLM\SOFTWARE\Policies\Google\Chrome", "BackgroundModeEnabled", "0", "1"));
            T("reabrir-apps", "Segundo plano", "Reabrir las apps al volver a entrar", false, "Apagado", "Activado", "sesion", "Al prender la PC, Windows no vuelve a abrir solo lo que habías dejado abierto. Arranca con más memoria libre.", "Lo que tenías abierto al apagar lo abrís vos.", V(@"HKCU\Software\Microsoft\Windows NT\CurrentVersion\Winlogon", "RestartApps", "0", "0"));
            T("widgets", "Segundo plano", eleven ? "Widgets" : "Noticias e intereses", false, "Apagados", "Activados", "equipo", "Saca el panel de clima y noticias, que mantiene varios procesos abiertos.", "Perdés el clima en la barra de tareas.", eleven ? V(Policy + @"\Dsh", "AllowNewsAndInterests", "0", "1") : V(Policy + @"\Windows\Windows Feeds", "EnableFeeds", "0", "1"));
            T("entrega", "Segundo plano", "Compartir actualizaciones con otras PC", false, "Apagado", "Permitido", "", "Tu conexión no se usa para mandarles actualizaciones a otros equipos.", "Con varias PC en casa, cada una baja lo suyo. Windows Update sigue igual.", V(Policy + @"\Windows\DeliveryOptimization", "DODownloadMode", "0", "1").If(v => v == "0" || v == "99"));
            if (pc.SystemOn == "SSD") T("sysmain", "Segundo plano", "Precarga de programas (SysMain)", false, "Apagada", "Activada", "equipo", "Windows deja de adivinar qué vas a abrir. Con un SSD ahorra algo de disco y memoria.", "Los programas que más usás pueden abrir apenas más lento. Si no notás un problema, dejalo.", Service("SysMain"));
            T("indice", "Segundo plano", "Índice de búsqueda", false, "Apagado", "Activado", "equipo", "Windows deja de leer tus archivos para anotarlos. Alivia los discos rígidos lentos.", "Buscar archivos pasa a ser mucho más lento, y la búsqueda de Outlook deja de andar bien.", Service("WSearch"));
            T("impresion", "Segundo plano", "Servicio de impresión", false, "Apagado", "Activado", "equipo", "Si no tenés impresora, es un servicio menos corriendo.", "No vas a poder imprimir, y «Guardar como PDF» de Windows tampoco anda.", Service("Spooler"));
            T("xbox", "Segundo plano", "Servicios de Xbox", false, "Apagados", "Activados", "equipo", "Apaga el inicio de sesión, las partidas guardadas y la red de Xbox.", "Deja de andar Game Pass y los juegos que usan tu cuenta de Xbox. Si no jugás a esos, no perdés nada.", Service("XblAuthManager"), Service("XblGameSave"), Service("XboxNetApiSvc"));
            T("servicios", "Segundo plano", "Servicios que casi nadie usa", false, "Apagados", "Activados", "equipo", "Apaga mapas sin conexión, fax, modo de tienda y compartir música en red.", "Perdés esas funciones. El ahorro es mínimo: casi siempre están quietos.", Service("MapsBroker"), Service("Fax"), Service("RetailDemo"), Service("WMPNetworkSvc"));
            if (pc.Ram > 0 && pc.Ram <= 9126805504L) T("servicios-juntos", "Segundo plano", "Agrupar los servicios de Windows", false, "Agrupados", "Cada uno aparte", "equipo", "Windows abre un proceso por servicio, unos setenta. Juntos ocupan menos memoria, como en las PC con menos de 4 GB.", "Si uno falla, puede arrastrar a los de su grupo.", V(Ccs + @"\Control", "SvcHostSplitThresholdInKB", "67108864", "3670016").If(v => Whole(v) > 9000000 && Whole(v) < long.MaxValue));
            T("compatibilidad", "Segundo plano", "Revisión de compatibilidad", false, "Apagada", "Activada", "", "Windows deja de revisar cada día todos tus programas. Esa tarea carga mucho el disco y el procesador en PC lentas.", "Windows Update puede tardar más en avisar si un programa no va con una versión nueva.", new TweakValue { Kind = "Tarea", Path = @"\Microsoft\Windows\Application Experience\", Name = "Microsoft Compatibility Appraiser", Data = "0", Default = "1" });
            T("errores", "Segundo plano", "Informes de errores", false, "Apagados", "Activados", "", "Cuando un programa falla, Windows no arma ni manda un informe.", "Microsoft no se entera de la falla, y cuesta más averiguar por qué se cerró algo.", V(@"HKLM\SOFTWARE\Microsoft\Windows\Windows Error Reporting", "Disabled", "1", "0"));
            T("sugerencias", "Menos ruido", "Sugerencias y publicidad de Windows", true, "Apagadas", "Activadas", "", "Apaga los consejos, las apps recomendadas y los avisos de OneDrive y Microsoft 365 en Inicio, Configuración y el Explorador.", "No perdés ninguna función.", V(Cv + @"\ContentDeliveryManager", "SystemPaneSuggestionsEnabled", "0", "1"), V(Cv + @"\ContentDeliveryManager", "SoftLandingEnabled", "0", "1"), V(Cv + @"\ContentDeliveryManager", "SubscribedContent-310093Enabled", "0", "1"), V(Cv + @"\ContentDeliveryManager", "SubscribedContent-338388Enabled", "0", "1"), V(Cv + @"\ContentDeliveryManager", "SubscribedContent-338389Enabled", "0", "1"), V(Cv + @"\ContentDeliveryManager", "SubscribedContent-338393Enabled", "0", "1"), V(Cv + @"\ContentDeliveryManager", "SubscribedContent-353694Enabled", "0", "1"), V(Cv + @"\ContentDeliveryManager", "SubscribedContent-353696Enabled", "0", "1"), V(Cv + @"\Explorer\Advanced", "ShowSyncProviderNotifications", "0", "1"), V(Cv + @"\UserProfileEngagement", "ScoobeSystemSettingEnabled", "0", "1"));
            T("apps-solas", "Menos ruido", "Apps que se instalan solas", true, "Apagado", "Permitido", "", "Windows deja de instalar por su cuenta juegos y apps recomendadas.", "No perdés nada. Las que ya tenés quedan; se quitan desde Aplicaciones.", V(Cv + @"\ContentDeliveryManager", "SilentInstalledAppsEnabled", "0", "1"));
            T("publicidad", "Menos ruido", "Identificador de publicidad", true, "Apagado", "Activado", "", "Las apps no pueden usar tu identificador para mostrarte anuncios según lo que hacés.", "Vas a ver la misma cantidad de anuncios, pero menos a tu medida.", V(Cv + @"\AdvertisingInfo", "Enabled", "0", "1"));
            T("buscador", "Menos ruido", "Resultados web en el buscador", false, "Apagados", "Activados", "sesion", "El buscador de Inicio muestra solo lo de tu PC, sin Bing.", "El Explorador tampoco te sugiere tus búsquedas anteriores.", V(@"HKCU\Software\Policies\Microsoft\Windows\Explorer", "DisableSearchBoxSuggestions", "1", "0"));
            T("bloqueo", "Menos ruido", "Consejos en la pantalla de bloqueo", false, "Apagados", "Activados", "", "La pantalla de bloqueo queda sin consejos ni curiosidades.", "Con «Contenido destacado» no vas a ver de dónde es cada foto.", V(Cv + @"\ContentDeliveryManager", "RotatingLockScreenOverlayEnabled", "0", "1"), V(Cv + @"\ContentDeliveryManager", "SubscribedContent-338387Enabled", "0", "1"));
            if (eleven) T("recomendados", "Menos ruido", "Recomendaciones del menú Inicio", true, "Apagadas", "Activadas", "", "Inicio deja de mostrar apps y sitios promocionados.", "No perdés nada: tus archivos recientes siguen ahí.", V(Cv + @"\Explorer\Advanced", "Start_IrisRecommendations", "0", "1"));
            T("destacados", "Menos ruido", "Novedades en el buscador", false, "Apagadas", "Activadas", "", "Saca los dibujos y las efemérides del cuadro de búsqueda.", "Es solo decoración.", V(Cv + @"\SearchSettings", "IsDynamicSearchBoxEnabled", "0", "1"));
            T("opinion", "Menos ruido", "Encuestas de Windows", false, "Apagadas", "Activadas", "", "Windows deja de pedirte opiniones.", "Podés seguir opinando desde el Centro de opiniones.", V(@"HKCU\Software\Microsoft\Siuf\Rules", "NumberOfSIUFInPeriod", "0", "1"));
            T("telemetria", "Privacidad", "Datos de diagnóstico", false, "Al mínimo", "Activados", "equipo", "Manda a Microsoft solo lo obligatorio y apaga el servicio que lo junta.", "Si usás Windows Insider, dejalo como está: puede dejar de recibir versiones.", V(Policy + @"\Windows\DataCollection", "AllowTelemetry", "1", "3").If(v => v == "0" || v == "1"), Service("DiagTrack"));
            T("a-medida", "Privacidad", "Experiencias personalizadas", false, "Apagadas", "Activadas", "", "Microsoft no usa tus datos de diagnóstico para mostrarte consejos y ofertas.", "No perdés ninguna función.", V(Cv + @"\Privacy", "TailoredExperiencesWithDiagnosticDataEnabled", "0", "1"));
            T("actividad", "Privacidad", "Historial de actividad", false, "Apagado", "Activado", "sesion", "Windows no guarda ni sube qué archivos y programas abrís.", "Perdés retomar en otra PC lo que dejaste abierto.", V(Policy + @"\Windows\System", "PublishUserActivities", "0", "1"), V(Policy + @"\Windows\System", "UploadUserActivities", "0", "1"));
            if (pc.Build >= 26100) T("recall", "Privacidad", "Capturas de Recall", false, "Bloqueadas", "Permitidas", "equipo", "Windows no puede sacar fotos de tu pantalla para buscarlas después. Solo existe en las PC Copilot+.", "No vas a poder usar Recall.", V(Policy + @"\Windows\WindowsAI", "DisableAIDataAnalysis", "1", "0"));
            if (!eleven) T("cortana", "Privacidad", "Cortana", false, "Apagada", "Activada", "equipo", "Cortana no corre ni escucha en segundo plano.", "Microsoft ya la retiró: buscar sigue andando igual.", V(Policy + @"\Windows\Windows Search", "AllowCortana", "0", "1"));
            T("firewall", "Seguridad", "Firewall de Windows", true, "Activado", "Apagado", "equipo", "Frena las conexiones que nadie pidió, en redes de casa, del trabajo y públicas.", "Algún programa puede pedirte permiso la primera vez. Si usás el firewall de otro antivirus, no hace falta.", V(Ccs + @"\Services\SharedAccess\Parameters\FirewallPolicy\DomainProfile", "EnableFirewall", "1", "1"), V(Ccs + @"\Services\SharedAccess\Parameters\FirewallPolicy\StandardProfile", "EnableFirewall", "1", "1"), V(Ccs + @"\Services\SharedAccess\Parameters\FirewallPolicy\PublicProfile", "EnableFirewall", "1", "1"));
            T("uac", "Seguridad", "Pedido de permiso (UAC)", false, "Activado", "Apagado", "equipo", "Ningún programa puede cambiar Windows sin que vos digas que sí.", "Vas a ver el cartel de permiso cuando un programa lo necesite.", V(@"HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System", "EnableLUA", "1", "1"), V(@"HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System", "ConsentPromptBehaviorAdmin", "5", "5").If(v => v == "1" || v == "2" || v == "3" || v == "4"));
            T("smartscreen", "Seguridad", "SmartScreen", true, "Activado", "Apagado", "sesion", "Te avisa antes de abrir un programa bajado de internet que nadie conoce.", "A veces desconfía de programas chicos que son buenos: tocás «Más información» y seguís.", V(Policy + @"\Windows\System", "EnableSmartScreen", "1", "1"), V(@"HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer", "SmartScreenEnabled", "Warn", "Warn", "String").If(v => !Same(v, "Off")));
            T("smb1", "Seguridad", "Red antigua (SMB 1)", true, "Apagada", "Activada", "equipo", "Apaga la forma vieja de compartir archivos, la que usó el virus WannaCry.", "Un disco de red o una impresora de hace más de diez años puede dejar de ver esta PC.", V(Ccs + @"\Services\LanmanServer\Parameters", "SMB1", "0", "0"));
            T("pua", "Seguridad", "Bloquear programas molestos", false, "Activado", "Sin definir", "", "Defender frena también los programas que traen publicidad o instalan otros sin avisar.", "Puede frenar algún descargador o activador. Solo sirve con Defender encendido.", V(Policy + @"\Windows Defender", "PUAProtection", "1", "0"));
            T("reproduccion", "Seguridad", "Reproducción automática", false, "Apagada", "Activada", "", "Al enchufar un pendrive no se abre nada solo.", "Lo abrís vos desde el Explorador.", V(Cv + @"\Explorer\AutoplayHandlers", "DisableAutoplay", "1", "0"));
            T("extensiones", "Seguridad", "Ver la extensión de los archivos", false, "Activado", "Apagado", "sesion", "Se nota cuando «factura.pdf.exe» es en realidad un programa.", "Los nombres se ven más largos. Al renombrar, cuidá de no borrar la extensión.", V(Cv + @"\Explorer\Advanced", "HideFileExt", "0", "1"));
            T("escritorio-remoto", "Seguridad", "Escritorio remoto", false, "Apagado", "Permitido", "", "Nadie puede entrar a esta PC desde otra con el Escritorio remoto de Windows.", "Si entrás desde el trabajo o el celular, dejalo. AnyDesk y TeamViewer no dependen de esto.", V(Ccs + @"\Control\Terminal Server", "fDenyTSConnections", "1", "1"));
            T("asistencia", "Seguridad", "Asistencia remota", false, "Apagada", "Permitida", "", "Apaga la ayuda a distancia vieja de Windows, que casi nadie usa.", "No vas a poder invitar a alguien con esa herramienta. «Asistencia rápida» sigue andando.", V(Ccs + @"\Control\Remote Assistance", "fAllowToGetHelp", "0", "1"));
            T("llmnr", "Seguridad", "Búsqueda de nombres en la red", false, "Apagada", "Activada", "equipo", "Evita que otro equipo de la misma red se haga pasar por uno conocido. Sirve en wifi públicas.", "En una red vieja, alguna PC puede no aparecer por su nombre.", V(Policy + @"\Windows NT\DNSClient", "EnableMulticast", "0", "1"));
            if (pc.Build >= 22621) T("lsa", "Seguridad", "Proteger las contraseñas guardadas", false, "Activado", "Sin definir", "equipo", "Otros programas no pueden leer de la memoria las claves de tu sesión.", "Algún lector de tarjetas o programa de acceso viejo puede dejar de andar.", V(Ccs + @"\Control\Lsa", "RunAsPPL", "2", "0").If(v => v == "1"));
            T("mantenimiento", "Discos", "Mantenimiento automático", true, "Activado", "Apagado", "", "Windows vuelve a optimizar los discos solo: TRIM en los SSD y desfragmentar en los rígidos.", "Trabaja unos minutos por día, cuando no estás usando la compu.", V(@"HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\Maintenance", "MaintenanceDisabled", "0", "0"), new TweakValue { Kind = "Tarea", Path = @"\Microsoft\Windows\Defrag\", Name = "ScheduledDefrag", Data = "1", Default = "1" });
            if (pc.HasSsd) T("trim", "Discos", "TRIM en los SSD", true, "Activado", "Apagado", "equipo", "Windows le avisa al SSD qué espacio quedó libre. Sin eso se vuelve lento y se gasta antes.", "Lo borrado es más difícil de recuperar con programas especiales.", V(Ccs + @"\Control\FileSystem", "DisableDeleteNotification", "0", "0"));
            T("memoria-virtual", "Reparar", "Memoria virtual", true, "La maneja Windows", "Apagada", "equipo", "Alguien la apagó. Sin ella, los juegos y programas grandes se cierran solos cuando falta memoria.", "Windows vuelve a ocupar unos GB del disco.", V(Ccs + @"\Control\Session Manager\Memory Management", "PagingFiles", "?:\\pagefile.sys", "?:\\pagefile.sys", "MultiString").If(v => v.Trim().Length > 0)).OnlyBad = true;
            T("cache-servidor", "Reparar", "Memoria repartida como en un servidor", true, "Normal", "De servidor", "equipo", "Windows guarda memoria para archivos y se la saca a tus programas. Vuelve a lo normal.", "No perdés nada: ese modo es para servidores.", V(Ccs + @"\Control\Session Manager\Memory Management", "LargeSystemCache", "0", "0")).OnlyBad = true;
            T("turnos", "Reparar", "Reparto del procesador", true, "Normal", "Cambiado", "", "El programa que estás usando no tiene ventaja sobre los de fondo. Vuelve a tenerla.", "No perdés nada: es como viene Windows.", V(Ccs + @"\Control\PriorityControl", "Win32PrioritySeparation", "2", "2").If(v => Whole(v) < long.MaxValue && (Whole(v) & 3) != 0 && (Whole(v) & 48) != 16)).OnlyBad = true;
            T("red-ventana", "Reparar", "Velocidad de descarga", true, "Normal", "Limitada", "", "Windows tiene un límite que frena las descargas en conexiones rápidas. Lo saca.", "Con un módem muy viejo puede haber cortes. Se deshace desde acá.", new TweakValue { Kind = "Red", Path = @"", Name = "autotuninglevel", Data = "normal", Default = "normal" }.If(v => Same(v, "experimental"))).OnlyBad = true;
            if (!pc.Portable) T("modo-energia", "Reparar", "Modo de energía", true, "Sin freno", "Ahorro", "", "Windows está en «Mejor eficiencia energética»: el procesador tarda más en tomar velocidad. Vuelve al modo equilibrado.", "Gasta algo más de luz.", new TweakValue { Kind = "Energia", Path = @"", Name = "modo", Data = "00000000-0000-0000-0000-000000000000", Default = "00000000-0000-0000-0000-000000000000" }.If(v => !Same(v, "961cc777-2547-4f9d-8174-7d86181b8a7a"))).OnlyBad = true;
            if (active.Length > 0) T("tope-procesador", "Reparar", "Tope del procesador", !pc.Portable, "Sin tope", "Con tope", "", "Tu plan de energía no deja que el procesador llegue a toda su velocidad. Le saca el tope.", "Calienta y gasta más. Si lo pusiste para que no caliente, dejalo.", new TweakValue { Kind = "Tope", Path = active, Name = "maximo", Data = "100", Default = "100" }).OnlyBad = true;
            return new List<Tweak>(made);
        }
    }
    private void PowerPlan(PcProfile pc, string active)
    {
        const string saver = "a1841308-3541-4fab-bc81-f71556f20b4a", balanced = "381b4222-f694-41f0-9685-ff5bb260df2e", high = "8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c", ultimate = "e9a42b02-d5df-448d-aa00-03f14749eb61"; string name, target = pc.Portable || active == saver ? balanced : high; if (!pc.Plans.TryGetValue(active, out name)) name = "Otro"; if (active.Length == 0 || !pc.Plans.ContainsKey(target)) return;
        // En una portátil sobra el plan de máximo consumo; en una de escritorio, el que ahorra.
        bool fine = active != saver && (pc.Portable ? active != high && active != ultimate : active != balanced);
        T("plan", "Energía", "Plan de energía", active != balanced, name, name, "", target == high ? "Pasa a Alto rendimiento: el procesador no baja tanto la velocidad cuando está tranquilo." : active == saver ? "Pasa a Equilibrado: el Economizador le pone un techo a la velocidad." : "Pasa a Equilibrado: rinde casi igual y la batería dura más.",
            target == high ? "Gasta más luz y calienta un poco más. La diferencia suele ser chica." : active == saver ? "Gasta algo más de energía." : "Puede tardar un instante más en tomar velocidad.", new TweakValue { Kind = "Plan", Data = fine ? active : target });
    }

    // ---- Lo que cambió la app

    public List<TweakChange> Changes()
    {
        var found = new List<TweakChange>(); foreach (object raw in Data.Many(Data.Read(File_)["Cambios"]))
        {
            var one = raw as Hashtable; if (one == null || string.IsNullOrEmpty(one["Id"] as string)) continue; var change = new TweakChange { Id = (string)one["Id"], Name = one["Nombre"] as string ?? "", Date = one["Fecha"] as string ?? "" };
            foreach (object value in Data.Many(one["Valores"])) if (value is Hashtable) change.Values.Add(TweakValue.Saved((Hashtable)value)); found.Add(change);
        }
        return found;
    }
    private void Save(List<TweakChange> changes)
    {
        object[] list = changes.FindAll(one => one.Values.Count > 0).ConvertAll(one => (object)new Hashtable { { "Id", one.Id }, { "Nombre", one.Name }, { "Fecha", one.Date }, { "Valores", one.Values.ConvertAll(x => (object)x.Save()).ToArray() } }).ToArray();
        Data.Update(File_, old => { var all = old as Hashtable ?? new Hashtable(StringComparer.CurrentCultureIgnoreCase); all["Cambios"] = list; return all; });
    }
    // ¿Sigue como lo dejó la app? Si lo cambiaste vos después, manda lo tuyo.
    public bool Kept(TweakValue one) { TweakNow now = Reader(one); return one.Removed ? !now.Exists : now.Exists && Same(now.Data, one.Data); }

    // Con el inicio rápido, apagar no cuenta: Windows sigue siendo el mismo hasta que se reinicia.
    public static DateTime BootTime() { try { string text = (string)WinQuery.Ask(@"root\cimv2", "SELECT LastBootUpTime FROM Win32_OperatingSystem", "LastBootUpTime")[0]["LastBootUpTime"]; return DateTime.ParseExact(text.Substring(0, 14), "yyyyMMddHHmmss", CultureInfo.InvariantCulture); } catch (Exception) { return DateTime.Now; } }

    // Estado de cada ajuste. Los que no se aplican a esta PC no aparecen. Con only, revisa solo esos: leer todos cuesta varias veces más.
    public List<TweakState> States(PcProfile pc = null, ICollection<string> only = null)
    {
        pc = pc ?? PcProfile.Read(); List<TweakChange> changes = Changes(); DateTime? boot = null; var found = new List<TweakState>();
        foreach (Tweak tweak in Catalog(pc))
        {
            if (only != null && !only.Contains(tweak.Id)) continue; var pending = new List<TweakValue>(); bool there = false; int absent = 0;
            foreach (TweakValue value in tweak.Values) { TweakNow now = Reader(value); there |= now.Exists; if ((value.Kind == "Tarea" || value.OnlyIfThere) && !now.Exists) { absent++; continue; } if (!value.Good(now)) pending.Add(value); }
            if ((tweak.OnlyThere && !there) || absent == tweak.Values.Length) continue; TweakChange change = changes.Find(one => one.Id == tweak.Id); List<TweakValue> kept = change == null ? new List<TweakValue>() : change.Values.FindAll(Kept);
            // Los frenos ocultos son para arreglar: si Windows está como viene, no hay nada que mostrar.
            if (tweak.OnlyBad && pending.Count == 0 && kept.Count == 0) continue; string shown = pending.Count > 0 ? tweak.Bad : tweak.Good; if (pending.Count > 0 && pending.Count < tweak.Values.Length && tweak.Id == "sugerencias") shown = (pending.Count > 1 ? "Faltan " : "Falta ") + pending.Count;
            // Ya está escrito, pero Windows lo lee recién al prender.
            bool restart = false; DateTime when; if (kept.Count > 0 && pending.Count == 0 && tweak.Restart == "equipo") { if (boot == null) boot = BootTime(); restart = DateTime.TryParse(change.Date, out when) && when > boot; if (restart) shown = "Falta reiniciar"; }
            found.Add(new TweakState { Id = tweak.Id, Group = tweak.Group, Name = tweak.Name, Now = shown, NeedsRestart = restart, State = pending.Count == 0 ? "Bien" : tweak.Advised ? "Recomendado" : "Opcional", What = tweak.What, Cost = tweak.Cost, Restart = tweak.Restart, Admin = pending.Exists(one => one.Admin), AdminUndo = kept.Exists(one => one.Admin), Pending = pending, Changed = kept.Count > 0, Since = kept.Count > 0 ? change.Date : null });
        }
        return found;
    }

    // ---- Cambiar y deshacer

    // Escribe la lista y devuelve por qué falló cada uno. Un solo pedido de permiso para todo lo que lo necesita.
    private Dictionary<string, string> Write(List<TweakValue> items, string point)
    {
        var errors = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase); List<TweakValue> admin = items.FindAll(one => one.Admin);
        foreach (TweakValue one in items) if (!one.Admin) try { WindowsValue.Set(one, WindowsValue.Me); } catch (Exception fault) { errors[one.Key] = fault.Message; }
        if (admin.Count > 0)
        {
            string[] answers = null; try { Hashtable said = Raised.Send(folder, "ajuste", admin.ConvertAll(one => (object)one.Order()).ToArray(), point); answers = Array.ConvertAll(Data.Many(said["Errores"]), one => one as string ?? ""); Point = said["Punto"] as string ?? ""; } catch (Exception) { }
            for (int i = 0; i < admin.Count; i++) if (answers == null || i >= answers.Length) errors[admin[i].Key] = "hacía falta el permiso de Windows"; else if (answers[i].Length > 0) errors[admin[i].Key] = answers[i];
        }
        try { WindowsEffects.Announce(); } catch (Exception) { } return errors;
    }

    // Aplica los elegidos. Antes de tocar nada guarda cómo estaba cada valor; después lee de nuevo y solo cuenta lo que cambió de verdad.
    public List<TweakResult> Apply(ICollection<string> ids, Action<string> says, PcProfile pc = null)
    {
        List<TweakState> chosen = States(pc, ids).FindAll(one => one.Pending.Count > 0); var results = new List<TweakResult>(); if (chosen.Count == 0) return results;
        if (says != null) says(chosen.Exists(one => one.Admin) ? "Esperando el permiso de Windows…" : "Cambiando los ajustes…"); List<TweakChange> changes = Changes(); var items = new List<TweakValue>(); var failed = new Dictionary<string, string>();
        foreach (TweakState tweak in chosen)
        {
            TweakChange old = changes.Find(one => one.Id == tweak.Id); var values = new List<TweakValue>(); if (old != null) { values.AddRange(old.Values.FindAll(one => !tweak.Pending.Exists(x => Same(x.Key, one.Key)) && Kept(one))); changes.Remove(old); }
            foreach (TweakValue value in tweak.Pending)
            {
                TweakNow before = Reader(value); if (value.Kind == "Registro" && before.Exists && before.Class != "DWord" && before.Class != "String" && before.Class != value.Class) { failed[tweak.Id] = "tiene un formato que no conozco"; continue; }
                TweakValue saved = value.Copy(); saved.Existed = before.Exists; saved.ClassBefore = before.Class; saved.Before = before.Data; values.Add(saved); items.Add(value.Copy());
            }
            changes.Add(new TweakChange { Id = tweak.Id, Name = tweak.Name, Date = DateTime.Now.ToString("o"), Values = values });
        }
        Save(changes); Point = ""; Dictionary<string, string> errors = Writer(items, SystemPoint.NameFor(folder, chosen.FindAll(one => one.Admin).Count));
        foreach (TweakChange one in changes) if (ids.Contains(one.Id)) one.Values = one.Values.FindAll(Kept); Save(changes);
        foreach (TweakState tweak in chosen)
        {
            string why; if (!failed.TryGetValue(tweak.Id, out why)) foreach (TweakValue value in tweak.Pending) { if (errors.TryGetValue(value.Key, out why)) break; if (!value.Good(Reader(value))) { why = "Windows lo volvió a dejar como estaba"; break; } }
            if (string.IsNullOrEmpty(why)) Records.Log(folder, "Ajuste de Windows", tweak.Name, 0, "estaba: " + tweak.Now); results.Add(new TweakResult { Id = tweak.Id, Name = tweak.Name, Why = why ?? "", Restart = tweak.Restart, Point = Point });
        }
        return results;
    }

    // Devuelve cada valor exactamente a como estaba. Lo que cambiaste vos después queda como lo dejaste.
    public List<TweakResult> Undo(ICollection<string> ids, Action<string> says, PcProfile pc = null)
    {
        List<TweakChange> changes = Changes(), chosen = changes.FindAll(one => ids.Contains(one.Id)); var results = new List<TweakResult>(); if (chosen.Count == 0) return results; if (says != null) says("Dejando los ajustes como estaban…");
        List<TweakState> states = States(pc, chosen.ConvertAll(one => one.Id)); var items = new List<TweakValue>();
        foreach (TweakChange change in chosen) foreach (TweakValue one in change.Values) if (Kept(one)) items.Add(new TweakValue { Kind = one.Kind, Path = one.Path, Name = one.Name, Class = one.ClassBefore, Data = one.Before, Delete = !one.Existed });
        Dictionary<string, string> errors = items.Count > 0 ? Writer(items, "") : new Dictionary<string, string>();
        foreach (TweakChange change in chosen)
        {
            // Lo que no volvió queda anotado, para poder probar de nuevo.
            change.Values = change.Values.FindAll(Kept); string why = ""; if (change.Values.Count > 0) { foreach (TweakValue one in change.Values) if (errors.TryGetValue(one.Key, out why)) break; if (string.IsNullOrEmpty(why)) why = "Windows no lo dejó cambiar"; } else Records.Log(folder, "Ajuste deshecho", change.Name, 0, "");
            TweakState state = states.Find(one => one.Id == change.Id); results.Add(new TweakResult { Id = change.Id, Name = change.Name, Why = why, Restart = state == null ? "" : state.Restart });
        }
        Save(changes); return results;
    }

    // ---- Actualizaciones, Defender y aislamiento del núcleo

    public Security ReadSecurity()
    {
        WindowsEdition info = Edition(); DefenderState guard = Defender(); Func<string, string, string> read = (path, name) => { TweakNow now = Reader(new TweakValue { Path = path, Name = name }); return now.Exists ? now.Data : ""; }; string update = Policy + @"\Windows\WindowsUpdate"; bool none = read(update + @"\AU", "NoAutoUpdate") == "1", off = read(Policy + @"\Windows Defender\Real-Time Protection", "DisableRealtimeMonitoring") == "1"; string how = read(update + @"\AU", "AUOptions");
        var made = new Security { Edition = info, Locked = guard.Locked, Other = guard.Other, ByPolicy = off, ServiceOff = read(Ccs + @"\Services\wuauserv", "Start") == "4", Changed = Changes().Exists(one => one.Id == "actualizaciones" && one.Values.Exists(Kept)) };
        made.Modes["actualizaciones"] = none && read(update, "SetDisableUXWUAccess") == "1" ? "apagadas" : none || how == "1" || how == "2" ? "manual" : read(update, "TargetReleaseVersion") == "1" ? "seguridad" : "automaticas";
        made.Modes["defender"] = guard.On == null ? off ? "apagado" : "encendido" : guard.On.Value ? "encendido" : "apagado"; made.Modes["nucleo"] = read(Ccs + @"\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity", "Enabled") == "1" ? "encendido" : "apagado"; return made;
    }
    public Func<WindowsEdition> Edition = WindowsEdition.Read; public Func<DefenderState> Defender = DefenderState.Read;

    // Todo va en un solo pedido de permiso. Primero anota cómo estaba y después lee de nuevo. Al pasar de un modo a otro se conserva lo que había antes de que la app tocara algo.
    public List<TweakResult> SetModes(Dictionary<string, string> choices, Action<string> says)
    {
        List<Control_> catalog = Control_.All(Edition()); var results = new List<TweakResult>(); List<TweakChange> changes = Changes(); var items = new List<TweakValue>(); var chosen = new List<KeyValuePair<Control_, Mode>>();
        foreach (var choice in choices)
        {
            Control_ control = catalog.Find(one => one.Id == choice.Key); Mode mode = control == null ? null : Array.Find(control.Modes, one => one.Id == choice.Value); if (mode == null) throw new InvalidOperationException("Opción no permitida.");
            if (control.Id == "defender" && mode.Id == "apagado" && Defender().Locked) { results.Add(new TweakResult { Id = control.Id, Name = control.Name, Why = "primero apagá la «Protección contra alteraciones» en Seguridad de Windows" }); continue; }
            chosen.Add(new KeyValuePair<Control_, Mode>(control, mode)); TweakChange old = changes.Find(one => one.Id == control.Id); var kept = new Dictionary<string, TweakValue>(StringComparer.OrdinalIgnoreCase); if (old != null) foreach (TweakValue one in old.Values) if (Kept(one)) kept[one.Key] = one; var values = new List<TweakValue>();
            foreach (TweakValue value in control.Values)
            {
                TweakNow now = Reader(value); TweakValue before; kept.TryGetValue(value.Key, out before); string wanted; bool remove = !mode.Data.TryGetValue(value.Name, out wanted); wanted = wanted ?? "";
                if (remove ? now.Exists : !now.Exists || !Same(now.Data, wanted)) { TweakValue order = value.Copy(); order.Data = wanted; order.Delete = remove; items.Add(order); }
                bool existed = before != null ? before.Existed : now.Exists; string was = before != null ? before.Before : now.Data;
                // Si queda igual que al principio, no hay nada que deshacer.
                if (remove != existed && (remove || Same(was, wanted))) continue; TweakValue saved = value.Copy(); saved.Existed = existed; saved.Before = was; saved.Data = wanted; saved.Removed = remove; saved.ClassBefore = before != null ? before.ClassBefore : now.Class; values.Add(saved);
            }
            if (old != null) changes.Remove(old); changes.Add(new TweakChange { Id = control.Id, Name = control.Name, Date = DateTime.Now.ToString("o"), Values = values });
            // Si otro programa apagó el servicio de Windows Update, ni las actualizaciones ni la Store andan.
            TweakValue service = V(Ccs + @"\Services\wuauserv", "Start", "3", "3"); if (control.Id == "actualizaciones" && Reader(service).Data == "4") items.Add(service);
        }
        if (chosen.Count == 0) return results; if (says != null) says("Esperando el permiso de Windows…"); Save(changes); Dictionary<string, string> errors = items.Count > 0 ? Writer(items, "") : new Dictionary<string, string>();
        foreach (TweakChange one in changes) if (chosen.Exists(x => x.Key.Id == one.Id)) one.Values = one.Values.FindAll(Kept); Save(changes);
        foreach (var entry in chosen)
        {
            Control_ control = entry.Key; Mode mode = entry.Value; string why = "", restart = control.Restart;
            foreach (TweakValue value in control.Values) { TweakNow now = Reader(value); string wanted; if (mode.Data.TryGetValue(value.Name, out wanted) ? now.Exists && Same(now.Data, wanted) : !now.Exists) continue; if (!errors.TryGetValue(value.Key, out why) || why.Length == 0) why = "Windows no lo dejó cambiar"; break; } why = why ?? "";
            if (why.Length == 0 && control.Id == "defender")
            {
                // Defender tarda unos segundos en enterarse. Si no, lo toma al reiniciar.
                if (says != null) says("Esperando a que Defender responda…"); bool wanted = mode.Id == "encendido"; DefenderState status = Defender(); for (int i = 0; i < 10 && status.On != null && status.On != wanted; i++) { Thread.Sleep(1000); status = Defender(); } if (status.On != null && status.On != wanted) restart = "equipo";
            }
            if (why.Length == 0) Records.Log(folder, "Seguridad", control.Name + ": " + mode.Name, 0, ""); results.Add(new TweakResult { Id = control.Id, Name = control.Name + ": " + mode.Name.ToLower(), Why = why, Restart = restart });
        }
        return results;
    }

    // ¿Quedó apagado Defender y ya pasó una hora desde que lo apagaste acá? Devuelve las horas. Lo recuerda cada tres horas, no más, y con otro antivirus a cargo no avisa.
    public int DefenderReminder(Hashtable settings, DateTime now)
    {
        TweakChange change = Changes().Find(one => one.Id == "defender"); DateTime since, last; if (change == null || !DateTime.TryParse(change.Date, out since)) return 0; double hours = (now - since).TotalHours;
        if (hours < 1 || (DateTime.TryParse(settings["UltimoAvisoDefender"] as string, out last) && (now - last).TotalHours < 3)) return 0; DefenderState status = Defender(); return status.On != false || status.Other ? 0 : (int)Math.Floor(hours);
    }
    // Las exclusiones de Defender las agrega la persona, en la pantalla de Windows. Acá solo se controla que no sea una carpeta tan amplia que deje media PC sin revisar.
    public static string ExclusionPath(string path)
    {
        if (!Regex.IsMatch(path ?? "", @"^[A-Za-z]:\\") || Regex.IsMatch(path, "[*?%\"<>|]")) throw new InvalidOperationException("Esa ruta no sirve para una exclusión."); path = Path.GetFullPath(path).TrimEnd('\\'); string windows = Directory.GetParent(Environment.SystemDirectory).FullName, root = Path.GetPathRoot(windows);
        bool broad = Regex.IsMatch(path, "^[A-Za-z]:$") || (path + "\\").StartsWith(windows + "\\", StringComparison.OrdinalIgnoreCase) || Regex.IsMatch(path, @"^[A-Za-z]:\\Users\\[^\\]+(\\(Downloads|Desktop|Documents|OneDrive[^\\]*|AppData(\\(Local|LocalLow|Roaming)(\\Temp)?)?))?$", RegexOptions.IgnoreCase);
        foreach (string one in new[] { Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86), Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData), root + "Users" }) broad |= Same(path, one);
        if (broad) throw new InvalidOperationException("Es una carpeta demasiado amplia: cualquier virus que caiga ahí pasaría sin revisar. Elegí la del programa."); if (!File.Exists(path) && !Directory.Exists(path)) throw new InvalidOperationException("No encontré esa carpeta o ese archivo."); return path;
    }
}

public sealed class WindowsEdition
{
    public string Version = "", Product = ""; public bool Home, Insider;
    public static WindowsEdition Read()
    {
        var made = new WindowsEdition(); using (RegistryKey key = Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\Windows NT\CurrentVersion")) { int build; int.TryParse(key.GetValue("CurrentBuildNumber") as string, out build); made.Version = key.GetValue("DisplayVersion") as string; if (string.IsNullOrEmpty(made.Version)) made.Version = Convert.ToString(key.GetValue("ReleaseId")) ?? ""; made.Product = build >= 22000 ? "Windows 11" : "Windows 10"; made.Home = (key.GetValue("EditionID") as string ?? "").StartsWith("Core", StringComparison.OrdinalIgnoreCase); }
        using (RegistryKey key = Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\WindowsSelfHost\Applicability")) made.Insider = key != null && Convert.ToString(key.GetValue("IsBuildFlightingEnabled")) == "1"; return made;
    }
}
// Lo que dice el propio Defender. On sin valor: no se pudo saber (por ejemplo, no está instalado).
public sealed class DefenderState
{
    public bool? On; public bool Locked, Other;
    public static DefenderState Read()
    {
        try { Hashtable one = WinQuery.Ask(@"root\Microsoft\Windows\Defender", "SELECT * FROM MSFT_MpComputerStatus", "RealTimeProtectionEnabled", "IsTamperProtected", "AMRunningMode")[0]; return new DefenderState { On = one["RealTimeProtectionEnabled"] is bool && (bool)one["RealTimeProtectionEnabled"], Locked = one["IsTamperProtected"] is bool && (bool)one["IsTamperProtected"], Other = Regex.IsMatch(one["AMRunningMode"] as string ?? "", "Passive|Not running", RegexOptions.IgnoreCase) }; } catch (Exception) { return new DefenderState(); }
    }
}
public sealed class Security { public Dictionary<string, string> Modes = new Dictionary<string, string>(); public bool Locked, Other, ByPolicy, Changed, ServiceOff; public WindowsEdition Edition; }

// Cada control tiene varios modos. Un modo fija todos los valores del control: lo que no figura en Data se borra.
public sealed class Mode { public string Id, Name, What, Risk = ""; public Dictionary<string, string> Data = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase); }
public sealed class Control_
{
    public string Id, Name, Restart = ""; public TweakValue[] Values; public Mode[] Modes;
    private static Mode M(string id, string name, string what, string risk, params string[] data) { var made = new Mode { Id = id, Name = name, What = what, Risk = risk }; for (int i = 0; i < data.Length; i += 2) made.Data[data[i]] = data[i + 1]; return made; }
    public static List<Control_> All(WindowsEdition info)
    {
        const string update = @"HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate", guard = @"HKLM\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection"; Func<string, string, string, TweakValue> v = (path, name, kind) => new TweakValue { Path = path, Name = name, Class = kind };
        return new List<Control_> {
            new Control_ { Id = "actualizaciones", Name = "Actualizaciones de Windows", Values = new[] { v(update + @"\AU", "NoAutoUpdate", "DWord"), v(update + @"\AU", "AUOptions", "DWord"), v(update, "SetDisableUXWUAccess", "DWord"), v(update, "TargetReleaseVersion", "DWord"), v(update, "TargetReleaseVersionInfo", "String"), v(update, "ProductVersion", "String"), v(update, "ExcludeWUDriversInQualityUpdate", "DWord") }, Modes = new[] {
                M("automaticas", "Automáticas", "Windows baja e instala todo solo: seguridad, controladores y versiones nuevas.", ""),
                M("seguridad", "Solo las de seguridad", "El paquete mensual de seguridad se instala solo. Te quedás en la versión " + info.Version + ", sin controladores ni versiones nuevas, hasta que Microsoft deje de darle soporte. Ese paquete también trae correcciones: Microsoft no las separa.", "", "TargetReleaseVersion", "1", "TargetReleaseVersionInfo", info.Version, "ProductVersion", info.Product, "ExcludeWUDriversInQualityUpdate", "1"),
                M("manual", "Solo cuando yo las busque", "Nada se instala solo. Las buscás vos en Configuración › Windows Update.", "Windows deja de instalar solo los arreglos de seguridad. Acordate de buscarlos vos cada tanto.", "NoAutoUpdate", "1"),
                M("apagadas", "Apagadas por completo", "Windows no busca ni instala nada, y el botón para buscar queda bloqueado. La Microsoft Store y tus programas se siguen actualizando.", "Windows no recibe más arreglos de seguridad, ni a mano, hasta que vuelvas a elegir otra opción acá. Cada mes que pasa la PC queda más expuesta.", "NoAutoUpdate", "1", "SetDisableUXWUAccess", "1") } },
            new Control_ { Id = "defender", Name = "Antivirus de Windows (Defender)", Values = Array.ConvertAll(new[] { "DisableRealtimeMonitoring", "DisableBehaviorMonitoring", "DisableIOAVProtection", "DisableScriptScanning" }, name => v(guard, name, "DWord")), Modes = new[] {
                M("encendido", "Encendido", "Revisa cada archivo y programa en el momento en que se abre.", ""),
                M("apagado", "Apagado hasta que lo encienda", "No revisa nada, ni después de reiniciar. Vuelve solo si lo encendés acá.", "La PC queda sin antivirus, también después de reiniciar, hasta que lo enciendas vos. Un virus puede robar tus claves o cifrar tus archivos sin que nada lo frene. Conviene solo si tenés otro antivirus o la PC no usa internet.", "DisableRealtimeMonitoring", "1", "DisableBehaviorMonitoring", "1", "DisableIOAVProtection", "1", "DisableScriptScanning", "1") } },
            new Control_ { Id = "nucleo", Name = "Aislamiento del núcleo", Restart = "equipo", Values = new[] { v(@"HKLM\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity", "Enabled", "DWord") }, Modes = new[] {
                M("encendido", "Encendido", "Impide que un controlador falso tome el control de Windows. Un controlador muy viejo puede dejar de cargar.", "", "Enabled", "1"),
                M("apagado", "Apagado", "Puede sumar algo de velocidad en juegos y en procesadores de antes de 2018.", "Un programa con permisos puede cargar un controlador malicioso y esconderse del antivirus. Algunos juegos en línea piden que esté encendido.", "Enabled", "0") } } };
    }
}
