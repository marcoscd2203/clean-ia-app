using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using System.Text;
using System.Text.RegularExpressions;
using Microsoft.Win32;

// Un archivo publicado, y el resultado de buscar: State dice qué pasó (Descargada, AlDia, Omitida, SinVersion, SinAnterior, NoMsi).
public sealed class ReleaseFile { public string Name = "", Url = "", Hash = ""; }
public sealed class Release { public string Tag = "", Notes = ""; public bool Draft; public List<ReleaseFile> Files = new List<ReleaseFile>(); }
public sealed class InstallKind { public string Kind = "Portable"; public bool All; }
public sealed class Update { public string State = "", Version = "", File = "", Kind = "", Notes = "", Hash = "", From = ""; public bool All, Move, Back; }
public sealed class UpdateAsk { public string Exe = "", Version = "", Skipped = ""; public bool Force, Move; public Hashtable Failed; }
public sealed class UpdateEnd { public string Version = "", Message = ""; public bool Ok, Busy; }

// Buscar, comprobar e instalar versiones. No se instala nada que el autor no haya firmado con su clave.
public sealed class Updates
{
    public const string Site = "https://github.com/marcoscd2203/clean-ia-app", Api = "https://api.github.com/repos/marcoscd2203/clean-ia-app/releases", InnoKey = "{5C0B7E2A-6B1D-4F0E-9A3C-8E2D4B7F1A60}_is1";
    // Parte pública de la clave con la que el autor firma cada Release desde su PC (Firmar-Release.ps1). La privada nunca está en GitHub:
    // quien entre a la cuenta puede subir archivos, pero no firmarlos, y la app no instala nada sin firma.
    public string[] Keys = { @"<RSAKeyValue><Modulus>t0ueCPkVTXb4bPEQg67dhFiZfpHgLd6l5H1fM+Mt6oherbgZGnDleJ5WUt7cSCPXXhCX0AMhLOJ+AWSBavCO3Sh4SxU2DWqEjfH6RzXGAt47796V2mtx3GWDxLwukRzwG7JiNNuogwuxJLS0UC3TdEKktK56PccyAcXpdYRM9VLi3aRQ/be3+dimALsXjQudxKSbdMX+WbqppOYuLjT6GpHvSmrVvwHMO/bCluKoCRID4ImfB/T/zQBjtWefnO/xOjohvZy+dffJoppQH3mGLKOlNhxTZSDQcPekHakaMxqbyPlpZQ0sJJ5HB7S93Q79SY5MSbXHC3W3BU7vaf/PzGUlH3PK1oU/3YSb2fcpVFJ/+TF53My7Gb9LlZ1q4OkUzxn4wB/4AYlf8VCYlYR64wAx3eQ4c5/Z06cqYD9gBpYthE3faCKOJ47nzhrrSj6nxfoUA7RzSAHgDfmn95zy3z+efrfzx62G4YMtIA0cXFANMuU+gPT/eTbKC4b4dRn5</Modulus><Exponent>AQAB</Exponent></RSAKeyValue>" };
    // Para las pruebas: de dónde salen los datos.
    public Func<string, byte[]> Bytes = Download; public Func<string, InstallKind> KindOf = Installed; public Action<string, string> Save_ = (url, file) => { using (WebClient by = Client()) by.DownloadFile(url, file); };
    private readonly string folder;
    public Updates(string folder) { this.folder = folder; }
    public string Place { get { return Path.Combine(folder, "actualizacion"); } }
    private string ResultFile { get { return Path.Combine(Place, "resultado.json"); } }

    private static WebClient Client() { ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12; var made = new WebClient { Encoding = Encoding.UTF8 }; made.Headers["User-Agent"] = "CleanIAApp"; return made; }
    private static byte[] Download(string url) { using (WebClient by = Client()) return by.DownloadData(url); }
    private static string Text(string url) { using (WebClient by = Client()) { by.Headers["Accept"] = "application/vnd.github+json"; return by.DownloadString(url); } }

    // ---- Qué hay publicado

    public static Release Parse(object item)
    {
        var one = item as Hashtable; var made = new Release(); if (one == null) return made; made.Tag = one["tag_name"] as string ?? ""; made.Notes = one["body"] as string ?? ""; made.Draft = Yes(one["draft"]) || Yes(one["prerelease"]);
        foreach (object x in Data.Many(one["assets"])) { var file = x as Hashtable; if (file == null) continue; Match hash = Regex.Match(file["digest"] as string ?? "", "^sha256:([0-9a-fA-F]{64})$"); made.Files.Add(new ReleaseFile { Name = file["name"] as string ?? "", Url = file["browser_download_url"] as string ?? "", Hash = hash.Success ? hash.Groups[1].Value : "" }); } return made;
    }
    private static bool Yes(object value) { return value is bool && (bool)value; }
    // GitHub contesta 60 preguntas por hora a cada conexión, sumando todos los programas. Sin cupo, se llega por la página.
    private Release Latest() { try { return Parse(Data.Parse(Text(Api + "/latest"))); } catch (Exception) { return Direct(ReleaseProbe.Latest(Site + "/releases/latest").Result); } }
    // El mismo Release armado desde la página: qué archivos trae y su huella salen de la lista firmada por el autor.
    public Release Direct(string location)
    {
        Match tag = Regex.Match(location ?? "", @"/releases/tag/(v(\d+\.\d+\.\d+))$"); if (!tag.Success) throw new InvalidOperationException("GitHub no contesta. Probá de nuevo en un rato."); string from = Site + "/releases/download/" + tag.Groups[1].Value + "/"; var made = new Release { Tag = tag.Groups[1].Value };
        foreach (string one in new[] { "firma.json", "firma.sig" }) made.Files.Add(new ReleaseFile { Name = one, Url = from + one }); foreach (var one in Manifest(made, tag.Groups[2].Value)) made.Files.Add(new ReleaseFile { Name = one.Key, Url = from + one.Key, Hash = one.Value }); return made;
    }
    private static string VersionOf(Release one) { Match tag = Regex.Match(one.Tag, @"^v(\d+\.\d+\.\d+)$"); return one.Draft || !tag.Success ? "" : tag.Groups[1].Value; }

    // ¿La dirección que contestó GitHub es de una versión para instalar sola? La que falló hace poco no se repite, y la que dejaste al volver a la anterior tampoco: solo una más nueva.
    public static bool Newer(string location, string version, Hashtable failed, string skipped) { string found = Guard.Newer(location, version); return found.Length > 0 && !Skipped(found, skipped) && !Failed(failed, found); }
    // Una versión que falló descansa tres días. Si solo encontró el programa ocupado, una hora: eso se pasa solo.
    public static bool Failed(Hashtable failed, string version) { return failed != null && failed["Version"] as string == version && (DateTime.Now - Read_.When(failed["Fecha"])).TotalHours < (Yes(failed["Ocupado"]) ? 1 : 72); }
    public static bool Skipped(string version, string skipped) { Version mark, now; return !string.IsNullOrEmpty(skipped) && System.Version.TryParse(skipped, out mark) && System.Version.TryParse(version, out now) && now <= mark; }

    // ---- La firma

    public static bool Signed(byte[] data, byte[] signature, string[] keys) { foreach (string key in keys) try { using (var rsa = new RSACryptoServiceProvider()) { rsa.PersistKeyInCsp = false; rsa.FromXmlString(key); if (rsa.VerifyData(data, "SHA256", signature)) return true; } } catch (Exception) { } return false; }
    private static string UrlOf(Release release, string name) { ReleaseFile one = release.Files.Find(x => x.Name == name && x.Url.StartsWith(Site + "/releases/download/", StringComparison.OrdinalIgnoreCase)); return one == null ? null : one.Url; }
    // La lista firmada de los archivos del Release: versión y SHA-256 de cada uno. Sin firma válida no se instala nada.
    public Dictionary<string, string> Manifest(Release release, string version)
    {
        string list = UrlOf(release, "firma.json"), sign = UrlOf(release, "firma.sig"); if (list == null || sign == null) throw new InvalidOperationException("La versión " + version + " no está firmada por el autor; no la instalo."); byte[] data = Bytes(list), signature = null; try { signature = Convert.FromBase64String(Encoding.ASCII.GetString(Bytes(sign)).Trim()); } catch (Exception) { }
        if (signature == null || !Signed(data, signature, Keys)) throw new InvalidOperationException("La firma de la versión " + version + " no es válida; no la instalo."); Hashtable read = null; try { read = Data.Parse(Encoding.UTF8.GetString(data)) as Hashtable; } catch (Exception) { } var files = read == null ? null : read["Archivos"] as Hashtable;
        if (files == null || read["Programa"] as string != "Clean IA App" || read["Version"] as string != version) throw new InvalidOperationException("La firma no corresponde a la versión " + version + "; no la instalo."); var made = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase); foreach (DictionaryEntry one in files) made[(string)one.Key] = one.Value as string ?? ""; return made;
    }

    // ---- Cómo está instalada esta copia

    // Con Inno Setup (para el usuario o para todos), con el MSI o suelta.
    public static InstallKind Installed(string exe)
    {
        string place = (Path.GetDirectoryName(exe) ?? "").TrimEnd('\\');
        foreach (bool all in new[] { false, true }) try { using (RegistryKey root = RegistryKey.OpenBaseKey(all ? RegistryHive.LocalMachine : RegistryHive.CurrentUser, RegistryView.Registry64)) using (RegistryKey key = root.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Uninstall\" + InnoKey)) { string at = key == null ? null : key.GetValue("InstallLocation") as string; if (!string.IsNullOrEmpty(at) && Programs.Same(at.TrimEnd('\\'), place)) return new InstallKind { Kind = "Inno", All = all }; } } catch (Exception) { }
        return Programs.Same(place, Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "Clean IA App")) ? new InstallKind { Kind = "Msi", All = true } : new InstallKind();
    }
    // ¿Soy la única persona con cuenta en esta PC? No cuentan las cuentas ocultas de la pantalla de inicio, que crean algunos programas. Ante la duda dice que no.
    public static bool OnlyUser()
    {
        try
        {
            string me; using (var who = System.Security.Principal.WindowsIdentity.GetCurrent()) me = who.User.Value;
            using (RegistryKey root = RegistryKey.OpenBaseKey(RegistryHive.LocalMachine, RegistryView.Registry64)) using (RegistryKey hidden = root.OpenSubKey(@"SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon\SpecialAccounts\UserList")) using (RegistryKey list = root.OpenSubKey(@"SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList"))
                foreach (string sid in list.GetSubKeyNames())
                {
                    if (!Regex.IsMatch(sid, @"^S-1-(5-21|12-1)-[\d-]+$") || sid == me) continue; string home; using (RegistryKey one = list.OpenSubKey(sid)) home = one.GetValue("ProfileImagePath") as string; if (string.IsNullOrEmpty(home) || !Directory.Exists(home)) continue;
                    string name; try { name = new System.Security.Principal.SecurityIdentifier(sid).Translate(typeof(System.Security.Principal.NTAccount)).Value.Split('\\').Last(); } catch (Exception) { name = Path.GetFileName(home); } object shown = hidden == null ? null : hidden.GetValue(name); if (shown is int && (int)shown == 0) continue; return false;
                }
            return true;
        }
        catch (Exception) { return false; }
    }

    // ---- Bajarla

    // El archivo del Release que corresponde a esa instalación. Solo se acepta si viene del repositorio y GitHub publica su SHA-256.
    public static ReleaseFile Pick(Release release, string kind)
    {
        string pattern = kind == "Inno" ? @"^Setup-Clean-IA-App-\d+\.\d+\.\d+\.exe$" : kind == "Msi" ? @"^Setup-Clean-IA-App\.msi$" : @"^CleanIAApp\.exe$"; return release.Files.Find(one => Regex.IsMatch(one.Name, pattern, RegexOptions.IgnoreCase) && one.Hash.Length == 64 && one.Url.StartsWith(Site + "/releases/download/", StringComparison.OrdinalIgnoreCase));
    }
    private static string HashOf(string file) { using (SHA256 sha = SHA256.Create()) using (FileStream read = File.OpenRead(file)) return BitConverter.ToString(sha.ComputeHash(read)).Replace("-", ""); }
    public string Fetch(ReleaseFile one)
    {
        Directory.CreateDirectory(Place); string file = Path.Combine(Place, one.Name), part = file + ".parcial";
        // Ya bajada y sin instalar: si es la misma, no se baja de nuevo.
        try { if (File.Exists(file) && Programs.Same(HashOf(file), one.Hash)) return file; } catch (Exception) { } Save_(one.Url, part); if (!Programs.Same(HashOf(part), one.Hash)) { File.Delete(part); throw new InvalidOperationException("El archivo descargado no coincide con el publicado en GitHub; no lo instalo."); } if (File.Exists(file)) File.Delete(file); File.Move(part, file); return file;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] private struct TrustFile { public int Size; public string Path; public IntPtr Handle, Subject; }
    [StructLayout(LayoutKind.Sequential)] private struct TrustData { public int Size; public IntPtr Policy, Sip; public int Ui, Revocation, Union; public IntPtr File; public int Action; public IntPtr State, Url; public int Flags, Context; }
    [DllImport("wintrust.dll")] private static extern int WinVerifyTrust(IntPtr window, ref Guid action, ref TrustData data);
    // La huella del certificado si la firma de Windows es válida; vacía si no tiene o no sirve.
    public static string Certificate(string file)
    {
        var info = new TrustFile { Size = Marshal.SizeOf(typeof(TrustFile)), Path = file }; IntPtr held = Marshal.AllocHGlobal(info.Size); Marshal.StructureToPtr(info, held, false);
        try { var data = new TrustData { Size = Marshal.SizeOf(typeof(TrustData)), Ui = 2, Union = 1, File = held }; var action = new Guid("00AAC56B-CD44-11d0-8CC2-00C04FC295EE"); if (WinVerifyTrust(new IntPtr(-1), ref action, ref data) != 0) return ""; return new X509Certificate2(X509Certificate.CreateFromSignedFile(file)).Thumbprint; }
        catch (Exception) { return ""; } finally { Marshal.DestroyStructure(held, typeof(TrustFile)); Marshal.FreeHGlobal(held); }
    }
    // Si esta copia está firmada, la nueva tiene que estar firmada con el mismo certificado.
    private static void SameAuthor(string exe, string file) { string mine = File.Exists(exe) ? Certificate(exe) : ""; if (mine.Length > 0 && Certificate(file) != mine) { File.Delete(file); throw new InvalidOperationException("La versión nueva no está firmada por el mismo autor; no la instalo."); } }

    public Update Find(UpdateAsk ask) { Version now; return System.Version.TryParse(ask.Version, out now) ? Find(ask, Latest()) : new Update { State = "SinVersion" }; }
    // Move: pasar de «para todos los usuarios» a «solo para mi cuenta»; también sirve la misma versión que ya está.
    public Update Find(UpdateAsk ask, Release release)
    {
        Version now; if (!System.Version.TryParse(ask.Version, out now)) return new Update { State = "SinVersion" }; string found = VersionOf(release); if (found.Length == 0) return new Update { State = "AlDia" }; var next = new Version(found);
        if (next < now || (next == now && !ask.Move)) return new Update { State = "AlDia", Version = found }; if (!ask.Force && (Failed(ask.Failed, found) || Skipped(found, ask.Skipped))) return new Update { State = "Omitida", Version = found }; return Verified(release, found, KindOf(ask.Exe), ask);
    }
    // Baja el archivo que le corresponde a esta instalación, solo si el autor firmó el Release y el archivo es el firmado.
    private Update Verified(Release release, string version, InstallKind kind, UpdateAsk ask)
    {
        ReleaseFile one = Pick(release, kind.Kind); if (one == null) throw new InvalidOperationException("La versión " + version + " no tiene un archivo verificable para esta instalación."); string signed; if (!Manifest(release, version).TryGetValue(one.Name, out signed) || !Programs.Same(signed, one.Hash)) throw new InvalidOperationException("El archivo de la versión " + version + " no es el que firmó el autor; no lo instalo.");
        string file = Fetch(one); SameAuthor(ask.Exe, file); return new Update { State = "Descargada", Version = version, File = file, Kind = kind.Kind, All = kind.All, Notes = release.Notes, Hash = one.Hash, Move = ask.Move && kind.Kind == "Inno" && kind.All };
    }
    // La versión publicada anterior a la actual, firmada. Las de antes de la 2.6.0 no tienen firma: a esas no se vuelve.
    public static Release Previous(List<Release> all, string version) { var now = new Version(version); return all.FindAll(one => VersionOf(one).Length > 0 && new Version(VersionOf(one)) < now && UrlOf(one, "firma.json") != null && UrlOf(one, "firma.sig") != null).OrderByDescending(one => new Version(VersionOf(one))).FirstOrDefault(); }
    public Update FindBack(UpdateAsk ask) { return FindBack(ask, null); }
    public Update FindBack(UpdateAsk ask, List<Release> all)
    {
        Version now; if (!System.Version.TryParse(ask.Version, out now)) return new Update { State = "SinVersion" }; InstallKind kind = KindOf(ask.Exe); if (kind.Kind == "Msi") return new Update { State = "NoMsi" }; // Windows Installer no instala una versión más vieja encima de una nueva.
        Release last = Previous(all ?? Data.Many(Data.Parse(Text(Api + "?per_page=30"))).Select(Parse).ToList(), ask.Version); if (last == null) return new Update { State = "SinAnterior" }; Update made = Verified(last, VersionOf(last), kind, new UpdateAsk { Exe = ask.Exe }); made.Back = true; made.From = ask.Version; return made;
    }

    // ---- Los textos

    // El texto de un Release de GitHub, sin las marcas de Markdown. Lo que sigue a «<!-- fin de novedades -->» (descargas, requisitos) es para la página de GitHub, no para la app.
    public static string Body(string body)
    {
        // Con la app en inglés se lee la parte en inglés; las versiones viejas no la tienen.
        body = body ?? ""; if (Idioma.English) { Match part = Regex.Match(body, "<!-- english -->(.+)", RegexOptions.Singleline | RegexOptions.IgnoreCase); if (part.Success) body = part.Groups[1].Value; } var lines = new List<string>();
        foreach (string line in Regex.Split(body, "\r?\n"))
        {
            if (Regex.IsMatch(line, @"^\s*<!--\s*fin de novedades\s*-->", RegexOptions.IgnoreCase)) break; if (Regex.IsMatch(line, @"^\s*<")) continue; string plain = Regex.Replace(line, @"^\s*#+\s*", ""); plain = Regex.Replace(plain, @"\*\*|`", ""); plain = Regex.Replace(plain, @"\[([^\]]+)\]\([^)]+\)", "$1"); plain = Regex.Replace(plain, @"^\s*[-*]\s+", "• ").Trim();
            if (plain.Length > 0 && !Regex.IsMatch(plain, "^(full changelog|what's changed)", RegexOptions.IgnoreCase)) lines.Add(plain);
        }
        return string.Join("\n", lines.Take(14).ToArray());
    }
    // El aviso de Windows después de actualizarse: la versión y lo primero que cambió. Windows corta en 255 letras.
    public static string[] Done(string news, string version, bool back)
    {
        if (back) return new[] { "Volví a la versión " + version, "Tus ajustes y la cuarentena siguen igual." }; List<ReleaseNote> notes = Preferences.Notes(news, version, ""); string change = notes.Count > 0 && notes[0].Changes.Count > 0 ? Idioma.T(notes[0].Changes[0]) : "";
        if (change.Length > 180) change = Regex.Replace(change.Substring(0, 180), @"\s+\S*$", "…"); return new[] { "Me actualicé a la versión " + version, (change + " " + Idioma.T("Tocá para ver qué cambió.")).Trim() };
    }

    // ---- Instalarla: un PowerShell aparte espera a que la app se cierre, instala, deja el resultado y la vuelve a abrir.

    private const string script = @"$ErrorActionPreference = 'Stop'
$result = @{ Version = __VERSION__; Ok = $false; Mensaje = '' }
$exe = __EXE__
$held = $null
# Windows y el antivirus abren un programa nuevo para revisarlo: con el archivo tomado, el instalador no lo puede cambiar.
function Wait-Free([string]$path, [int]$seconds) {
    $limit = [DateTime]::UtcNow.AddSeconds($seconds)
    while ([IO.File]::Exists($path)) {
        try { [IO.File]::Open($path, 'Open', 'Read', 'None').Dispose(); return } catch { if ([DateTime]::UtcNow -gt $limit) { return } }
        Start-Sleep -Milliseconds 250
    }
}
# Código 5: el archivo estaba ocupado y el instalador dejó todo como estaba. Se repite, salvo que cada vez Windows te pida permiso.
function Invoke-Setup([hashtable]$run, [int]$tries) {
    while ($true) {
        Wait-Free $exe 30
        $done = Start-Process @run -Wait -PassThru
        if ($done.ExitCode -ne 5 -or --$tries -le 0) { return $done }
        Start-Sleep -Seconds 5
    }
}
function Get-Setup([string]$hive) { Get-ItemProperty -LiteralPath ""${hive}:\Software\Microsoft\Windows\CurrentVersion\Uninstall\__KEY__"" -ErrorAction SilentlyContinue }
try {
    # Se pregunta hasta que no esté: Wait-Process vuelve antes de tiempo si la app ya se estaba cerrando.
    $limit = [DateTime]::UtcNow.AddSeconds(60)
    while (Get-Process -Id __PID__ -ErrorAction SilentlyContinue) {
        if ([DateTime]::UtcNow -gt $limit) { throw 'La app no se cerró a tiempo.' }
        Start-Sleep -Milliseconds 100
    }
    # Se vuelve a comprobar justo antes de instalar, y hasta terminar nadie puede cambiar el archivo.
    $held = [IO.File]::Open(__FILE__, 'Open', 'Read', 'Read')
    if ([BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($held)).Replace('-', '') -ne __SHA__) { throw 'El archivo descargado cambió; no lo instalo.' }
    switch (__KIND__) {
        'Inno' {
            if (__MOVE__) {
                # Primero la copia nueva y después se quita la de todos: si no das permiso, queda todo como estaba.
                # El ícono del escritorio era de la copia de todos y se va con ella: si estaba, se pone el propio.
                $icon = if (@('NitroSweep PC Optimizer', 'Clean IA App' | Where-Object { [IO.File]::Exists((Join-Path ([Environment]::GetFolderPath('CommonDesktopDirectory')) ""$_.lnk"")) }).Count) { ' /TASKS=desktopicon' } else { '' }
                $process = Start-Process -FilePath __FILE__ -ArgumentList ""/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /NOCANCEL /CURRENTUSER$icon"" -Wait -PassThru
                $mine = Get-Setup 'HKCU'
                if ($process.ExitCode -ne 0 -or -not $mine) { throw ""El instalador terminó con el código $($process.ExitCode)."" }
                $quiet = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART'
                try {
                    Start-Process -FilePath ([string](Get-Setup 'HKLM').UninstallString).Trim('""') -ArgumentList $quiet -Verb RunAs -Wait
                    for ($wait = 0; $wait -lt 60 -and (Get-Setup 'HKLM'); $wait++) { Start-Sleep -Seconds 1 }
                    if (Get-Setup 'HKLM') { throw 'sigue instalada para todos' }
                    $exe = Join-Path ([string]$mine.InstallLocation) 'CleanIAApp.exe'
                } catch {
                    Start-Process -FilePath ([string]$mine.UninstallString).Trim('""') -ArgumentList $quiet -Wait
                    throw ""No cambié nada: hacía falta tu permiso para quitar la copia de todos los usuarios.""
                }
                $process = $null
            } elseif (__ALL__) {
                $policy = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -ErrorAction SilentlyContinue
                $silent = $policy.EnableLUA -eq 0 -or $policy.ConsentPromptBehaviorAdmin -eq 0
                $process = Invoke-Setup @{ FilePath = __FILE__; ArgumentList = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /NOCANCEL /ALLUSERS'; Verb = 'RunAs' } $(if ($silent) { 4 } else { 1 })
            } else {
                $process = Invoke-Setup @{ FilePath = __FILE__; ArgumentList = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /NOCANCEL /CURRENTUSER' } 4
            }
            if ($process -and $process.ExitCode -eq 5) { $result.Ocupado = $true; throw 'Windows tenía ocupado el programa.' }
            if ($process -and $process.ExitCode -ne 0) { throw ""El instalador terminó con el código $($process.ExitCode)."" }
        }
        'Msi' {
            $process = Start-Process -FilePath msiexec.exe -ArgumentList ('/i ""{0}"" /qn /norestart' -f __FILE__) -Verb RunAs -Wait -PassThru
            if ($process.ExitCode -notin 0, 3010) { throw ""El instalador terminó con el código $($process.ExitCode)."" }
        }
        default {
            $tries = 0
            while ($true) {
                try { Copy-Item -LiteralPath __FILE__ -Destination __EXE__ -Force; break }
                catch { if (++$tries -ge 10) { throw }; Start-Sleep -Milliseconds 500 }
            }
        }
    }
    $result.Ok = $true
} catch {
    $result.Mensaje = $_.Exception.Message
}
if ($held) { $held.Dispose() }
try { [IO.File]::WriteAllText(__RESULT__, (ConvertTo-Json $result), (New-Object Text.UTF8Encoding($false))) } catch { }
try { Remove-Item -LiteralPath __FILE__ -Force } catch { }
if (__REOPEN__) { Start-Process -FilePath $exe -ArgumentList __REOPEN__ } else { Start-Process -FilePath $exe }";
    private static string Literal(string value) { return "'" + (value ?? "").Replace("'", "''") + "'"; }
    private static string Literal(bool value) { return value ? "$true" : "$false"; }
    public string Script(Update update, string exe, string reopen, int process)
    {
        var values = new[] { new[] { "__KEY__", InnoKey }, new[] { "__VERSION__", Literal(update.Version) }, new[] { "__PID__", process.ToString() }, new[] { "__KIND__", Literal(update.Kind) }, new[] { "__ALL__", Literal(update.All) }, new[] { "__FILE__", Literal(update.File) }, new[] { "__EXE__", Literal(exe) }, new[] { "__RESULT__", Literal(ResultFile) }, new[] { "__REOPEN__", Literal(reopen) }, new[] { "__SHA__", Literal(update.Hash.ToUpperInvariant()) }, new[] { "__MOVE__", Literal(update.Move) } };
        string made = script; foreach (string[] one in values) made = made.Replace(one[0], one[1]); return made;
    }
    public void Start(Update update, string exe, string reopen, int process, bool asked)
    {
        if (File.Exists(ResultFile)) File.Delete(ResultFile); string code = Convert.ToBase64String(Encoding.Unicode.GetBytes(Script(update, exe, reopen, process)));
        using (Process.Start(new ProcessStartInfo(Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe"), "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -EncodedCommand " + code) { UseShellExecute = true, WindowStyle = ProcessWindowStyle.Hidden })) { }
        Records.Log(folder, "Actualización", "versión " + update.Version, 0, "instalador " + update.Kind + " iniciado" + (asked ? " a pedido" : ", sola"));
    }
    // ---- Cuántas PC tienen cada versión

    // Una vez por día, y al cambiar de versión, le dice al servidor de la app un código al azar y la versión. Nada más: ni el nombre de la PC, ni qué tiene. Va en un archivo aparte de los ajustes, que se pueden llevar a otra PC.
    public Action<string, string> Tell = Post; private string CountFile { get { return Path.Combine(folder, "version-avisada.json"); } }
    // Las pruebas abren el programa de verdad y cada una parecería otra PC: GitHub pone CI, y Ejecutar-Pruebas.ps1 también.
    public static bool Testing { get { return Environment.GetEnvironmentVariable("CI") == "true"; } }
    public bool CountDue(string version, DateTime now) { Version made; if (!System.Version.TryParse(version, out made)) return false; Hashtable last = Data.Read(CountFile); return last["Version"] as string != version || Read_.When(last["Fecha"]).Date != now.Date; }
    public void Count(string version, DateTime now)
    {
        string code = Data.Read(CountFile)["Codigo"] as string ?? ""; if (!Regex.IsMatch(code, "^[0-9a-f]{32}$")) code = Guid.NewGuid().ToString("N");
        Tell(Assistant.Server + "/v1/version", Data.Write(new Hashtable { { "codigo", code }, { "version", version } })); Data.Update(CountFile, old => new Hashtable { { "Codigo", code }, { "Version", version }, { "Fecha", now.ToString("o") } });
    }
    private static void Post(string url, string text)
    {
        ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12; var made = (HttpWebRequest)WebRequest.Create(url); made.AllowAutoRedirect = false; made.Timeout = made.ReadWriteTimeout = 15000; byte[] bytes = Encoding.UTF8.GetBytes(text); made.Method = "POST"; made.ContentType = "application/json"; made.ContentLength = bytes.Length;
        using (Stream to = made.GetRequestStream()) to.Write(bytes, 0, bytes.Length); using (made.GetResponse()) { }
    }

    // Lo que dejó la última actualización; se lee una sola vez.
    public UpdateEnd Outcome()
    {
        if (!File.Exists(ResultFile)) return null; Hashtable read = null; try { read = Data.Parse(Data.Shared(ResultFile)) as Hashtable; } catch (Exception) { } try { File.Delete(ResultFile); } catch (Exception) { } if (read == null || read["Version"] == null) return null;
        var made = new UpdateEnd { Version = read["Version"].ToString(), Message = read["Mensaje"] as string ?? "", Ok = Yes(read["Ok"]), Busy = Yes(read["Ocupado"]) }; Records.Log(folder, "Actualización", "versión " + made.Version, 0, made.Ok ? "instalada" : "falló: " + made.Message); return made;
    }
}
