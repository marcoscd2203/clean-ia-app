# Lo de la 2.17: punto de restauración, dispositivos con problemas, copia de carpetas, qué dejó cada instalación, extensiones
# de los navegadores, videos repetidos, archivos grandes, placa de video por juego e informe para pedir ayuda.
# Se carga después de Herramientas.ps1; lo de bajo nivel está en Herramientas.cs.

$copyFile = Join-Path $dataFolder 'copias.json'
$installFile = Join-Path $dataFolder 'instalaciones.json'
$videoFile = Join-Path $dataFolder 'videos.json'

# ---------------------------------------------------------------- Punto de restauración de Windows

# Corre como administrador, antes de los cambios: no depende de nada más que de sí misma.
# Devuelve «creado», «reciente» (Windows acepta uno por día), «apagado» (la protección del sistema está desactivada) o «error».
function New-SystemPoint([string]$name) {
    try {
        $last = { @(Get-WmiObject -Namespace 'root\default' -Class SystemRestore -ErrorAction Stop | Sort-Object SequenceNumber)[-1] }
        $before = & $last
        $code = [int]([wmiclass]'\\.\root\default:SystemRestore').CreateRestorePoint($name, 12, 100).ReturnValue
        if ($code -eq 1058) { return 'apagado' }
        if ($code) { return 'error' }
        $after = & $last
        if (-not $after) { return 'apagado' }
        if ($before -and $after.SequenceNumber -eq $before.SequenceNumber) { return 'reciente' }
        return 'creado'
    } catch { return 'error' }
}

function Get-PointText([string]$point) {
    switch ($point) {
        'creado' { 'Antes creé un punto de restauración de Windows.' }
        'reciente' { 'Windows ya tenía un punto de restauración de las últimas 24 horas.' }
        'apagado' { 'No creé un punto de restauración: la protección del sistema está apagada en Windows. Igual podés deshacer los cambios desde acá.' }
        'error' { 'Windows no pudo crear el punto de restauración. Igual podés deshacer los cambios desde acá.' }
    }
}

# ---------------------------------------------------------------- Dispositivos con problemas

$deviceReasons = @{
    1 = 'No está bien configurado. Suele arreglarse instalando de nuevo su controlador.'
    3 = 'Su controlador está dañado, o falta memoria.'
    10 = 'No arranca. Probá desconectarlo y volver a conectarlo, y después actualizá su controlador.'
    12 = 'Windows no encontró recursos libres para él: otro dispositivo los está usando.'
    14 = 'Necesita que reinicies la PC para terminar de instalarse.'
    18 = 'Hay que volver a instalar su controlador.'
    19 = 'Su configuración en el registro está dañada. Hay que volver a instalar su controlador.'
    28 = 'Le falta el controlador: Windows no sabe usarlo.'
    31 = 'Windows no pudo cargar su controlador. Suele arreglarse con uno más nuevo.'
    32 = 'El servicio de su controlador está apagado.'
    37 = 'Su controlador falló al arrancar. Suele arreglarse con uno más nuevo.'
    39 = 'Su controlador está dañado o falta.'
    43 = 'Avisó que falló y Windows lo detuvo. Desconectalo y volvé a conectarlo; si sigue igual, puede estar roto.'
    48 = 'Windows bloqueó su controlador porque da problemas. Buscá uno más nuevo.'
    52 = 'Su controlador no está bien firmado y Windows no lo acepta. Bajalo de la página del fabricante.'
}
$partPages = [ordered]@{
    'VEN_10DE' = 'NVIDIA', 'https://www.nvidia.com/drivers'
    'VEN_(1002|1022)' = 'AMD', 'https://www.amd.com/support'
    'VEN_8086|VID_8087' = 'Intel', 'https://www.intel.com/content/www/us/en/download-center/home.html'
    'VEN_10EC|VID_0BDA' = 'Realtek', 'https://www.realtek.com/Download'
}
$makerPages = [ordered]@{
    'gigabyte|aorus' = 'Gigabyte', 'https://www.gigabyte.com/Support'
    'asus' = 'ASUS', 'https://www.asus.com/support/'
    'micro-star|\bmsi\b' = 'MSI', 'https://www.msi.com/support'
    'asrock' = 'ASRock', 'https://www.asrock.com/support/index.asp'
    'dell|alienware' = 'Dell', 'https://www.dell.com/support'
    'hewlett|^hp\b' = 'HP', 'https://support.hp.com/drivers'
    'lenovo' = 'Lenovo', 'https://support.lenovo.com'
    'acer' = 'Acer', 'https://www.acer.com/support'
    'microsoft' = 'Microsoft', 'https://support.microsoft.com/surface'
}

# La página del fabricante de la pieza; si no lo conozco, la del fabricante de la PC, que suele tener todos los controladores.
function Get-DriverPage([string]$id, [string]$maker) {
    foreach ($key in $partPages.Keys) { if ($id -match $key) { return [pscustomobject]@{ Marca = $partPages[$key][0]; Pagina = $partPages[$key][1] } } }
    foreach ($key in $makerPages.Keys) { if ($maker -match $key) { return [pscustomobject]@{ Marca = $makerPages[$key][0]; Pagina = $makerPages[$key][1] } } }
}

function Get-DeviceProblems($devices = $null, [string]$maker = '') {
    if ($null -eq $devices) {
        $devices = @(Get-CimInstance Win32_PnPEntity -Filter 'ConfigManagerErrorCode <> 0' -ErrorAction Stop)
        if ($devices.Count -and -not $maker) { try { $maker = [string](Get-CimInstance Win32_ComputerSystem -ErrorAction Stop).Manufacturer } catch { } }
    }
    foreach ($device in $devices) {
        $code = [int]$device.ConfigManagerErrorCode
        # 22: lo apagaste vos. 24 y 45: ya no está conectado. 47: lo expulsaste.
        if ($code -in 0, 22, 24, 45, 47) { continue }
        # Los «ROOT\» los inventa un programa (una pantalla o una red virtual): no hay una pieza rota.
        $virtual = [string]$device.DeviceID -like 'ROOT\*'
        $page = if (-not $virtual) { Get-DriverPage ([string]$device.DeviceID) $maker }
        $reason = if ($deviceReasons[$code]) { $deviceReasons[$code] } else { "Windows avisa que no anda bien (código $code)." }
        if ($virtual) { $reason = 'Es virtual: lo creó un programa, no es una pieza de la PC. Si todo anda bien, no hace falta hacer nada.' }
        [pscustomobject]@{ Nombre = $(if ($device.Name) { [string]$device.Name } else { 'Dispositivo sin nombre' }); Id = [string]$device.DeviceID; Codigo = $code; Motivo = $reason; Virtual = $virtual; Marca = [string]$page.Marca; Pagina = [string]$page.Pagina }
    }
}

# ---------------------------------------------------------------- Copia de carpetas importantes

$copyFolderName = 'NitroSweep - Copias'

function Get-CopyPlan {
    $saved = Read-Json $copyFile @{}
    @{ Carpetas = @($saved.Carpetas | Where-Object { $_ }); Unidad = [string]$saved.Unidad; Serie = [string]$saved.Serie; Cada = $(if ([int]$saved.Cada -gt 0) { [int]$saved.Cada } else { 7 }); Ultima = $saved.Ultima; Aviso = $saved.Aviso }
}
function Save-CopyPlan($plan) { Write-Json $copyFile $plan }

# Adónde se puede copiar: cualquier unidad fija o externa lista. La serie identifica al disco aunque Windows le cambie la letra.
function Get-CopyDrives {
    # Dos unidades pueden ser partes del mismo disco: si se rompe, se pierden las dos.
    $disks = @{}; foreach ($part in @(Get-DrivePartitions)) { $disks["$($part.DriveLetter):"] = [string]$part.DiskNumber }
    $main = $disks[$windowsPrefix.Substring(0, 2)]
    foreach ($disk in @(Get-CimInstance Win32_LogicalDisk -ErrorAction Stop | Where-Object { $_.DriveType -in 2, 3 -and $_.Size })) {
        [pscustomobject]@{ Unidad = "$($disk.DeviceID)\"; Nombre = [string]$disk.VolumeName; Serie = [string]$disk.VolumeSerialNumber; Libre = [long]$disk.FreeSpace; MismoDisco = [bool]($main -and $disks[$disk.DeviceID] -eq $main) }
    }
}
function Find-CopyDrive($plan, $drives = $null) {
    if ($null -eq $drives) { $drives = @(Get-CopyDrives) }
    if ($plan.Serie) { @($drives | Where-Object { $_.Serie -eq $plan.Serie })[0] } else { @($drives | Where-Object { $plan.Unidad -and $_.Unidad -eq $plan.Unidad })[0] }
}

# Por qué una carpeta no se puede copiar ahí; vacío si se puede.
function Get-CopyBlock([string]$folder, [string]$root) {
    if (-not $folder -or $folder -notmatch '^[A-Za-z]:\\' -or -not [IO.Directory]::Exists($folder)) { return 'no la encuentro' }
    $full = [IO.Path]::GetFullPath($folder).TrimEnd('\') + '\'
    if ($full.Length -le 3) { return 'es una unidad entera: elegí una carpeta' }
    if ($full.StartsWith($windowsPrefix, [StringComparison]::OrdinalIgnoreCase)) { return 'es de Windows' }
    if ($full -match "\\$([regex]::Escape($copyFolderName))\\") { return 'ya es una copia' }
    if ($root -and [IO.Path]::GetPathRoot($full) -eq $root) { return 'está en el mismo disco que la copia' }
}

function Get-CopyTarget([string]$folder, [string]$root) {
    # La ruta entera, para que dos carpetas con el mismo nombre no se mezclen: C\Users\Ana\Documentos.
    # Combine y no Join-Path: el disco puede no estar conectado.
    [IO.Path]::Combine($root, $copyFolderName, $env:COMPUTERNAME, ($folder.TrimEnd('\') -replace ':', ''))
}

# Sin seguir enlaces (/XJ) ni bajar lo que está solo en la nube (/XA:O). No devuelve si salió bien: eso lo dice CopyState, archivo por archivo.
function Invoke-TreeCopy([string]$from, [string]$to) {
    $process = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\robocopy.exe') -ArgumentList @("`"$($from.TrimEnd('\'))`"", "`"$($to.TrimEnd('\'))`"", '/E', '/COPY:DAT', '/DCOPY:T', '/XJ', '/XA:O', '/FFT', '/R:1', '/W:1', '/NFL', '/NDL', '/NP', '/NJH', '/NJS') -WindowStyle Hidden -Wait -PassThru
    [void]$process.ExitCode
}

# Copia lo nuevo y lo que cambió. Nunca borra nada de la copia, aunque lo hayas borrado del original.
function Invoke-FolderCopy($progress) {
    $plan = Get-CopyPlan
    $drive = Find-CopyDrive $plan
    if (-not $plan.Carpetas.Count) { throw 'Elegí primero qué carpetas copiar.' }
    if (-not $drive) { throw 'No encuentro el disco de la copia. Conectalo y probá de nuevo.' }
    $jobs = @(); $results = @(); $need = 0L; $index = 0
    foreach ($folder in $plan.Carpetas) {
        if ($progress) { $progress.Texto = "Mirando qué cambió en $folder…" }
        $block = Get-CopyBlock $folder $drive.Unidad
        if ($block) { $results += [pscustomobject]@{ Carpeta = $folder; Ok = $false; Archivos = 0; Bytes = 0L; Nube = 0; Motivo = $block }; continue }
        $target = Get-CopyTarget $folder $drive.Unidad
        $state = [CopyState]::Compare($folder, $target); $need += $state.PendingBytes
        $jobs += @{ Carpeta = $folder; Destino = $target; Antes = $state }
    }
    if ($jobs.Count -and $need + 500MB -gt $drive.Libre) { throw "En $($drive.Unidad) no hay lugar: hacen falta $(Format-Size ($need + 500MB)) y quedan $(Format-Size $drive.Libre). No copié nada." }
    foreach ($job in $jobs) {
        if ($progress) { $progress.Total = $jobs.Count; $progress.Hecho = $index++; $progress.Texto = "Copiando $($job.Carpeta)…" }
        $after = $job.Antes
        if ($job.Antes.Pending) {
            [void][IO.Directory]::CreateDirectory($job.Destino)
            Invoke-TreeCopy $job.Carpeta $job.Destino
            # No le creo al código de salida: comparo otra vez archivo por archivo.
            $after = [CopyState]::Compare($job.Carpeta, $job.Destino)
        }
        $missing = $after.Pending + $after.Unread
        $results += [pscustomobject]@{ Carpeta = $job.Carpeta; Ok = -not $missing; Archivos = [Math]::Max(0, $job.Antes.Pending - $after.Pending); Bytes = [Math]::Max(0L, $job.Antes.PendingBytes - $after.PendingBytes); Nube = $after.Cloud
            Motivo = $(if ($after.Pending) { "$($after.Pending) sin copiar, por ejemplo $($after.First): puede estar en uso" } elseif ($after.Unread) { "no pude leer $($after.Unread) carpetas" } else { '' }) }
    }
    $good = @($results | Where-Object { $_.Ok })
    if ($good.Count) { Write-CleanupLog 'Copia de carpetas' "$($good.Count) de $($results.Count)" 0 "-> $($drive.Unidad)" }
    # Si algo no se copió, la fecha no avanza: el aviso sigue pendiente.
    if ($good.Count -eq $results.Count) { $plan.Ultima = (Get-Date).ToString('o'); $plan.Unidad = $drive.Unidad; $plan.Serie = $drive.Serie; Save-CopyPlan $plan }
    $results
}

function Get-CopyState($plan = (Get-CopyPlan), $drives = $null) {
    $days = if ($plan.Ultima) { [int][Math]::Floor(((Get-Date) - [DateTime]::Parse($plan.Ultima)).TotalDays) } else { -1 }
    $ready = [bool]($plan.Carpetas.Count -and ($plan.Serie -or $plan.Unidad))
    [pscustomobject]@{ Lista = $ready; Dias = $days; Vencida = $ready -and ($days -lt 0 -or $days -ge $plan.Cada); Conectado = $ready -and [bool](Find-CopyDrive $plan $drives) }
}

# Un aviso cada tres días como mucho, mientras la copia esté vencida.
function Test-CopyReminder {
    $plan = Get-CopyPlan
    if (-not $plan.Carpetas.Count -or -not ($plan.Serie -or $plan.Unidad)) { return }
    if ($plan.Aviso -and ((Get-Date) - [DateTime]::Parse($plan.Aviso)).TotalDays -lt 3) { return }
    $days = if ($plan.Ultima) { [int][Math]::Floor(((Get-Date) - [DateTime]::Parse($plan.Ultima)).TotalDays) } else { -1 }
    if ($days -ge 0 -and $days -lt $plan.Cada) { return }
    $plan.Aviso = (Get-Date).ToString('o'); Save-CopyPlan $plan
    [pscustomobject]@{ Dias = $days }
}

# ---------------------------------------------------------------- Qué dejó cada instalación

function Get-WatchRoots { @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData, $localAppData, "$localAppData\Programs", "$localAppData`Low", $roamingAppData | Where-Object { $_ }) }
$watchSkip = 'Microsoft', 'Packages', 'Package Cache', 'Temp', 'LimpiadorIA', 'CrashDumps', 'D3DSCache', 'WindowsApps', 'Windows', 'Common Files', 'Classes', 'Policies', 'WOW6432Node', 'RegisteredApplications', 'Clients', 'ConnectedDevicesPlatform', 'Comms', 'VirtualStore', 'SoftwareDistribution', 'USOShared', 'regid.1991-06.com.microsoft'

# Recibe lo que vio InstallWatch y anota qué apareció junto con cada programa nuevo.
# Solo se le adjudica algo si fue el único programa que se instaló en ese rato: ante la duda, no se anota.
function Update-InstallWatch($scan, [DateTime]$now = (Get-Date)) {
    $saved = Read-Json $installFile @{}
    $programs = @{}; foreach ($line in @($scan.Programs)) { $id, $name = $line -split "`t", 2; $programs[$id] = $name }
    $notes = if ($saved.Notas -is [hashtable]) { $saved.Notas } else { @{} }
    if (-not $saved.Lugares) { Write-Json $installFile @{ Lugares = @($scan.Places); Programas = @($programs.Keys); Recientes = @{}; Notas = $notes }; return }
    $known = New-Object 'Collections.Generic.HashSet[string]' ([string[]]@($saved.Lugares), [StringComparer]::OrdinalIgnoreCase)
    $fresh = @($scan.Places | Where-Object { -not $known.Contains($_) })
    $recent = @{}
    if (-not $scan.Gap) {
        if ($saved.Recientes -is [hashtable]) { foreach ($place in $saved.Recientes.Keys) { if (($now - [DateTime]::Parse($saved.Recientes[$place])).TotalMinutes -le 60) { $recent[$place] = $saved.Recientes[$place] } } }
        foreach ($place in $fresh) { $recent[$place] = $now.ToString('o') }
        $added = @($programs.Keys | Where-Object { $_ -notin @($saved.Programas) -and $programs[$_] -notmatch $componentPattern })
        # Recién instalado: lo que crea al abrirse por primera vez también es suyo.
        $active = @($notes.Keys | Where-Object { $programs.ContainsKey($_) -and -not $notes[$_].Varios -and ($now - [DateTime]::Parse($notes[$_].Fecha)).TotalMinutes -le 15 })
        if ($added.Count -eq 1 -and -not $active.Count) { $notes[$added[0]] = @{ Nombre = $programs[$added[0]]; Fecha = $now.ToString('o'); Lugares = @($recent.Keys | Sort-Object); Varios = $false }; $recent = @{} }
        elseif ($added.Count) { foreach ($id in $added) { $notes[$id] = @{ Nombre = $programs[$id]; Fecha = $now.ToString('o'); Lugares = @(); Varios = $true } }; foreach ($id in $active) { $notes[$id].Varios = $true }; $recent = @{} }
        elseif ($active.Count -eq 1 -and $fresh.Count) { $notes[$active[0]].Lugares = @(@($notes[$active[0]].Lugares) + $fresh | Where-Object { $_ } | Select-Object -Unique); $recent = @{} }
    }
    # Lo de un programa que ya no está sirve un tiempo más, por si buscás sus restos después.
    foreach ($id in @($notes.Keys)) {
        if ($programs.ContainsKey($id)) { $notes[$id].Remove('Fuera') }
        elseif (-not $notes[$id].Fuera) { $notes[$id].Fuera = $now.ToString('o') }
        elseif (($now - [DateTime]::Parse($notes[$id].Fuera)).TotalDays -gt 90) { $notes.Remove($id) }
    }
    Write-Json $installFile @{ Lugares = @($scan.Places); Programas = @($programs.Keys); Recientes = $recent; Notas = $notes }
}

# Lo anotado para un programa, sin repetir lo que está adentro de otra carpeta de la lista.
function Get-WatchedPlaces([string]$id) {
    $notes = (Read-Json $installFile @{}).Notas
    if ($notes -isnot [hashtable] -or -not $notes[$id]) { return }
    $places = @($notes[$id].Lugares | Where-Object { $_ } | Sort-Object Length)
    foreach ($place in $places) { if (-not @($places | Where-Object { $place -ne $_ -and $place.StartsWith("$_\", [StringComparison]::OrdinalIgnoreCase) }).Count) { $place } }
}

function Get-InstallNotes {
    $notes = (Read-Json $installFile @{}).Notas
    if ($notes -isnot [hashtable]) { return }
    @(foreach ($id in $notes.Keys) { [pscustomobject]@{ Id = $id; Nombre = [string]$notes[$id].Nombre; Fecha = [DateTime]::Parse($notes[$id].Fecha); Lugares = @(Get-WatchedPlaces $id); Varios = [bool]$notes[$id].Varios; Quitado = [bool]$notes[$id].Fuera } }) | Sort-Object Fecha -Descending
}

# ---------------------------------------------------------------- Extensiones de los navegadores

$extensionPowers = [ordered]@{
    'debugger' = 'controlar el navegador por completo'; 'nativeMessaging' = 'hablar con programas de la PC'; 'proxy' = 'cambiar por dónde sale tu conexión'; 'management' = 'manejar otras extensiones'
    'cookies' = 'leer tus sesiones iniciadas'; 'history' = 'ver tu historial'; 'webRequest' = 'ver lo que pide cada página'; 'clipboardRead' = 'leer lo que copiás'; 'downloads' = 'manejar tus descargas'; 'bookmarks' = 'ver tus favoritos'; 'geolocation' = 'saber dónde estás'
}

function ConvertTo-ExtensionInfo([string]$browser, [string]$name, [string]$version, [bool]$on, [string[]]$permissions, [string]$who) {
    $all = [bool]@($permissions | Where-Object { $_ -eq '<all_urls>' -or $_ -match '^(\*|https?)://\*/' }).Count
    $can = @(if ($all) { 'leer y cambiar todas las páginas' }; foreach ($key in $extensionPowers.Keys) { if ($key -in $permissions) { $extensionPowers[$key] } })
    [pscustomobject]@{ Navegador = $browser; Nombre = $name; Version = $version; Activa = $on; Amplia = $all -or 'debugger' -in $permissions; Puede = $(if ($can.Count) { $can -join ', ' } else { 'nada delicado' }); Perfil = $who }
}

# Las preferencias de Chrome pueden pasar el límite de ConvertFrom-Json.
function Read-BigJson([string]$path) {
    if (-not [IO.File]::Exists($path)) { return }
    Add-Type -AssemblyName System.Web.Extensions
    $reader = New-Object Web.Script.Serialization.JavaScriptSerializer
    $reader.MaxJsonLength = [int]::MaxValue; $reader.RecursionLimit = 500
    # El navegador puede tenerlo abierto.
    $stream = New-Object IO.FileStream($path, 'Open', 'Read', 'ReadWrite, Delete')
    try { $text = (New-Object IO.StreamReader($stream, [Text.Encoding]::UTF8)).ReadToEnd() } finally { $stream.Dispose() }
    , $reader.DeserializeObject($text)
}

# Los nombres suelen venir como «__MSG_appName__»: el texto está en la carpeta de idiomas de la extensión.
function Get-ExtensionName([string]$folder, $manifest) {
    $name = [string]$manifest['name']
    if ($name -notmatch '^__MSG_(.+)__$') { return $name }
    $key = $Matches[1]
    foreach ($language in @([Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName, 'es', [string]$manifest['default_locale'], 'en', 'en_US') | Where-Object { $_ } | Select-Object -Unique) {
        try { $words = Read-BigJson "$folder\_locales\$language\messages.json" } catch { continue }
        if ($words) { foreach ($word in $words.Keys) { if ($word -eq $key) { return [string]$words[$word]['message'] } } }
    }
    [IO.Path]::GetFileName([IO.Path]::GetDirectoryName($folder))
}

function Get-ChromiumExtensions([string]$browser, [string]$data) {
    foreach ($place in @(Get-ChildFolders $data | Where-Object { [IO.Path]::GetFileName($_) -match '^(Default|Profile \d+)$' }) + $data) {
        if (-not [IO.Directory]::Exists("$place\Extensions")) { continue }
        $states = @{}
        foreach ($file in 'Secure Preferences', 'Preferences') {
            try { $settings = (Read-BigJson "$place\$file")['extensions']['settings'] } catch { continue }
            if ($settings) { foreach ($id in $settings.Keys) { if (-not $states[$id] -and $settings[$id]) { $states[$id] = $settings[$id] } } }
        }
        foreach ($folder in @(Get-ChildFolders "$place\Extensions")) {
            $id = [IO.Path]::GetFileName($folder); $state = $states[$id]
            # Sin ficha, es un resto de una que ya se quitó. 5 y 10: las trae el propio navegador.
            if ($id -notmatch '^[a-p]{32}$' -or -not $state -or $state['location'] -in 5, 10) { continue }
            $current = @(Get-ChildFolders $folder | Sort-Object { try { [version](([IO.Path]::GetFileName($_)) -replace '_\d+$', '') } catch { [version]'0.0' } })[-1]
            try { $manifest = Read-BigJson "$current\manifest.json" } catch { continue }
            if (-not $manifest -or $manifest['theme']) { continue }
            $permissions = @(foreach ($key in 'permissions', 'host_permissions') { $manifest[$key] | Where-Object { $_ -is [string] } }; foreach ($script_ in @($manifest['content_scripts'])) { if ($script_) { $script_['matches'] } })
            $off = @($state['disable_reasons'] | Where-Object { $_ }).Count -gt 0 -or ($null -ne $state['state'] -and [int]$state['state'] -eq 0)
            ConvertTo-ExtensionInfo $browser (Get-ExtensionName $current $manifest) ([string]$manifest['version']) (-not $off) $permissions ([IO.Path]::GetFileName($place))
        }
    }
}

function Get-FirefoxExtensions([string]$profiles) {
    foreach ($place in @(Get-ChildFolders $profiles)) {
        try { $data = Read-BigJson "$place\extensions.json" } catch { continue }
        if (-not $data) { continue }
        foreach ($addon in @($data['addons'])) {
            if ($addon['type'] -ne 'extension' -or $addon['location'] -notin 'app-profile', 'winreg-app-global', 'winreg-app-user') { continue }
            $granted = $addon['userPermissions']
            $permissions = @(if ($granted) { $granted['permissions']; $granted['origins'] })
            ConvertTo-ExtensionInfo 'Firefox' ([string]$addon['defaultLocale']['name']) ([string]$addon['version']) ([bool]$addon['active']) $permissions ([IO.Path]::GetFileName($place))
        }
    }
}

# Solo lee: para quitar una hay que hacerlo desde el navegador.
function Get-BrowserExtensions([string]$local = $localAppData, [string]$roaming = $roamingAppData) {
    $list = @(
        foreach ($entry in @(@('Chrome', "$local\Google\Chrome\User Data"), @('Edge', "$local\Microsoft\Edge\User Data"), @('Brave', "$local\BraveSoftware\Brave-Browser\User Data"), @('Vivaldi', "$local\Vivaldi\User Data"), @('Opera', "$roaming\Opera Software\Opera Stable"))) {
            try { Get-ChromiumExtensions $entry[0] $entry[1] } catch { }
        }
        try { Get-FirefoxExtensions "$roaming\Mozilla\Firefox\Profiles" } catch { }
    )
    $list | Sort-Object @{ Expression = 'Activa'; Descending = $true }, @{ Expression = 'Amplia'; Descending = $true }, Navegador, Nombre
}

# ---------------------------------------------------------------- Videos repetidos en otra resolución

$videoExtensions = '.mp4', '.mov', '.mkv', '.avi', '.webm', '.m4v', '.wmv', '.mpg', '.mpeg', '.3gp', '.mts', '.m2ts'

# Windows abre los videos con sus propios códecs, desde su biblioteca moderna: acá se la prepara para usarla sin esperar a ciegas.
function Initialize-VideoReader {
    if ($script:videoWait) { return }
    Add-Type -AssemblyName System.Runtime.WindowsRuntime
    [void][Windows.Media.Editing.MediaClip, Windows.Media, ContentType = WindowsRuntime]
    [void][Windows.Media.Editing.MediaComposition, Windows.Media, ContentType = WindowsRuntime]
    [void][Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
    [void][Windows.Graphics.Imaging.ImageStream, Windows.Graphics, ContentType = WindowsRuntime]
    $script:videoWait = @([WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
}
function Wait-Video($work, [type]$kind) {
    $task = $script:videoWait.MakeGenericMethod($kind).Invoke($null, @($work))
    if (-not $task.Wait(20000)) { throw 'Windows tardó demasiado en leer ese video.' }
    $task.Result
}
function Open-Video([string]$path) {
    $file = Wait-Video ([Windows.Storage.StorageFile]::GetFileFromPathAsync($path)) ([Windows.Storage.StorageFile])
    Wait-Video ([Windows.Media.Editing.MediaClip]::CreateFromFileAsync($file)) ([Windows.Media.Editing.MediaClip])
}
function Get-VideoInfo([string]$path) {
    $clip = Open-Video $path; $format = $clip.GetVideoEncodingProperties()
    @{ Segundos = $clip.OriginalDuration.TotalSeconds; Ancho = [int]$format.Width; Alto = [int]$format.Height }
}
# Cinco momentos repartidos por el video, cada uno resumido como una foto.
function Get-VideoFrames([string]$path) {
    $clip = Open-Video $path; $film = New-Object Windows.Media.Editing.MediaComposition
    [void][Collections.Generic.ICollection[Windows.Media.Editing.MediaClip]].GetMethod('Add').Invoke($film.Clips, @($clip))
    foreach ($part in 0.12, 0.31, 0.5, 0.69, 0.88) {
        $picture = Wait-Video ($film.GetThumbnailAsync([TimeSpan]::FromSeconds($clip.OriginalDuration.TotalSeconds * $part), 320, 0, 'NearestFrame')) ([Windows.Graphics.Imaging.ImageStream])
        $stream = [IO.WindowsRuntimeStreamExtensions]::AsStreamForRead($picture)
        try { $image = [Drawing.Image]::FromStream($stream); try { [PhotoIndex]::Describe($image) } finally { $image.Dispose() } } finally { $stream.Dispose() }
    }
}
# Iguales si coinciden al menos tres momentos con detalle y ninguno contradice. Los negros o lisos no cuentan.
function Test-SameVideo($a, $b) {
    $a = @($a); $b = @($b); $equal = 0
    if ($a.Count -ne 5 -or $b.Count -ne 5) { return $false }
    for ($i = 0; $i -lt 5; $i++) {
        if ($a[$i].Flat -and $b[$i].Flat) { continue }
        if (-not [PhotoIndex]::Similar($a[$i], $b[$i])) { return $false }
        $equal++
    }
    $equal -ge 3
}

function Get-SimilarVideos($progress, $roots = $null) {
    Initialize-VideoReader
    $settings = Get-Settings; $learning = Get-Learning
    if ($null -eq $roots) {
        $roots = @($settings.CarpetasVigiladas)
        foreach ($folder in [Environment]::GetFolderPath('MyVideos'), [Environment]::GetFolderPath('MyPictures')) {
            if ($folder -and $folder -notin $roots -and -not (Test-InsideAny $folder $roots)) { $roots = @($roots | Where-Object { -not (Test-InsideAny $_ @($folder)) }) + $folder }
        }
    }
    if ($progress) { $progress.Texto = 'Buscando videos…' }
    $files = @((Get-WatchedFiles @{ CarpetasVigiladas = @($roots); Exclusiones = $settings.Exclusiones } 500KB) | Where-Object { $_.Extension -in $videoExtensions -and -not [CopyState]::InCloud($_.Attributes) } | Sort-Object FullName -Unique)
    $old = Read-Json $videoFile @{}; $saved = @{}; $videos = @(); $index = 0; $unread = 0
    if ($progress) { $progress.Total = $files.Count }
    foreach ($file in $files) {
        if ($progress) { $progress.Hecho = ++$index; $progress.Texto = "Leyendo $($files.Count) videos…" }
        $stamp = "$($file.Length)|$($file.LastWriteTimeUtc.Ticks)"; $info = $old[$file.FullName]
        # El que no se pudo leer se vuelve a probar otro día: quizás instalaste el códec que faltaba.
        $again = $info -and -not $info.Segundos -and $info.Leido -ne (Get-Date).ToString('yyyy-MM-dd')
        if (-not $info -or $info.Marca -ne $stamp -or $again) { try { $info = Get-VideoInfo $file.FullName } catch { $info = @{ Segundos = 0; Leido = (Get-Date).ToString('yyyy-MM-dd') } }; $info.Marca = $stamp }
        $saved[$file.FullName] = $info
        # Sin códec, dañado o de menos de 3 segundos: no se compara.
        if ($info.Segundos -ge 3) { $videos += [pscustomobject]@{ Archivo = $file; Segundos = [double]$info.Segundos; Ancho = [int]$info.Ancho; Alto = [int]$info.Alto } } elseif (-not $info.Segundos) { $unread++ }
    }
    Write-Json $videoFile $saved
    if ($progress) { $progress.Total = 0; $progress.Texto = 'Comparando los que duran lo mismo…' }
    # Primero el de más resolución; con la misma, el que más pesa.
    $videos = @($videos | Sort-Object @{ Expression = { [long]$_.Ancho * $_.Alto }; Descending = $true }, @{ Expression = { $_.Archivo.Length }; Descending = $true })
    $frames = @{}; $used = @{}
    $look = { param($video) $path = $video.Archivo.FullName; if (-not $frames.ContainsKey($path)) { $frames[$path] = @(try { Get-VideoFrames $path } catch { }) }; , $frames[$path] }
    $list = @(for ($i = 0; $i -lt $videos.Count; $i++) {
        $keep = $videos[$i]
        if ($used[$i]) { continue }
        for ($j = $i + 1; $j -lt $videos.Count; $j++) {
            $copy = $videos[$j]
            if ($used[$j] -or [Math]::Abs($keep.Segundos - $copy.Segundos) -gt 0.5) { continue }
            if (-not (Test-SameVideo (& $look $keep) (& $look $copy))) { continue }
            # Los idénticos ya aparecen como duplicados.
            if ($keep.Archivo.Length -eq $copy.Archivo.Length) { try { if ([FileTools]::SameContent($keep.Archivo.FullName, $copy.Archivo.FullName)) { continue } } catch { continue } }
            $used[$j] = $true
            $why = if ($keep.Ancho -eq $copy.Ancho -and $keep.Alto -eq $copy.Alto) { "Igual de grande que «$($keep.Archivo.Name)», pero con menos calidad" } else { "Es de $($copy.Ancho) × $($copy.Alto); «$($keep.Archivo.Name)» es de $($keep.Ancho) × $($keep.Alto)" }
            $suggestion = New-Suggestion 'videos' $copy.Archivo.Name @($copy.Archivo.FullName) $copy.Archivo.Length $copy.Archivo.LastWriteTime $why 55 $learning
            if ([int]$learning.Rechazos[$suggestion.Id] -ge 2) { continue }
            $suggestion.Puntaje = [Math]::Min(70, $suggestion.Puntaje)
            if ($suggestion.Confianza -eq 'Alta') { $suggestion.Confianza = 'Media' }
            $suggestion | Add-Member NoteProperty Parecida $keep.Archivo.FullName
            $suggestion
        }
    })
    [pscustomobject]@{ Videos = $files.Count; SinLeer = $unread; Lista = $list }
}

# ---------------------------------------------------------------- Archivos grandes en todas las unidades

function Get-BigFiles($progress, [long]$least = 500MB, [int]$seconds = 90) {
    if ($progress) { $progress.Texto = 'Buscando archivos grandes en todas las unidades…' }
    $roots = @([IO.DriveInfo]::GetDrives() | Where-Object { $_.IsReady -and $_.DriveType -eq 'Fixed' } | ForEach-Object { $_.Name })
    $closed = @($windowsPrefix.TrimEnd('\'), '$Recycle.Bin', 'System Volume Information', 'LimpiadorIA.Cuarentena', 'Recovery', 'WindowsApps', (Join-Path $dataFolder 'Cuarentena'))
    $files = foreach ($item in [BigFiles]::Find([string[]]$roots, $least, 200, [string[]]$closed, $seconds)) { [pscustomobject]@{ Ruta = $item.Path; Bytes = $item.Length; Usado = $item.Used; Viejo = $item.Used -lt (Get-Date).AddYears(-1) } }
    [pscustomobject]@{ Lista = @($files | Where-Object { $_ }); Faltan = @([BigFiles]::Unfinished | ForEach-Object { $_.TrimEnd('\') }) }
}

# ---------------------------------------------------------------- Placa de video por juego

$gpuKey = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'

# 0: decide Windows. 1: la que menos gasta. 2: la más potente. Es lo mismo que Configuración › Pantalla › Gráficos.
function Get-GpuChoice([string]$path) {
    $value = try { [string](Get-ItemProperty -LiteralPath $gpuKey -ErrorAction Stop).$path } catch { '' }
    if ($value -match 'GpuPreference=([12]);') { [int]$Matches[1] } else { 0 }
}
function Set-GpuChoice([string]$path, [int]$choice) {
    if ($choice -notin 0, 1, 2 -or (Get-GpuChoice $path) -eq $choice) { return }
    $value = try { [string](Get-ItemProperty -LiteralPath $gpuKey -ErrorAction Stop).$path } catch { '' }
    # Lo demás que Windows guarda en el mismo renglón se respeta.
    $rest = $value -replace 'GpuPreference=\d+;', ''
    if (-not (Test-Path -LiteralPath $gpuKey)) { [void](New-Item -Path $gpuKey -Force) }
    if ($choice) { $rest = "GpuPreference=$choice;$rest" }
    if ($rest) { [void](New-ItemProperty -LiteralPath $gpuKey -Name $path -Value $rest -PropertyType String -Force) } else { Remove-ItemProperty -LiteralPath $gpuKey -Name $path -ErrorAction SilentlyContinue }
}
# Solo tiene sentido elegir si hay dos placas de verdad.
function Test-TwoCards($cards = $null) {
    if ($null -eq $cards) { $cards = @(try { Get-CimInstance Win32_VideoController -ErrorAction Stop } catch { }) }
    @($cards | Where-Object { $_.PNPDeviceID -match '(?i)VEN_(10DE|1002|8086)' }).Count -ge 2
}

# ---------------------------------------------------------------- Llevar los ajustes de Optimizar a otra PC

# Del archivo solo se toman los identificadores: qué valor se escribe lo sigue decidiendo esta app.
function Get-ImportedTweaks([string]$path) {
    $package = try { ConvertTo-Hashtable (ConvertFrom-Json ([IO.File]::ReadAllText($path))) } catch { $null }
    $ids = @($package.Optimizar | Where-Object { $_ -is [string] })
    if ($ids.Count) { @(Get-Tweaks $null $ids | Where-Object { $_.Id -in $ids -and @($_.Pendientes).Count }) }
}

# ---------------------------------------------------------------- Informe para pedir ayuda

# Sin nombres de archivos ni de la cuenta: se puede pegar en un foro.
function Hide-Personal([string]$text) {
    foreach ($entry in @(@($userProfile, '%USERPROFILE%'), @($env:USERNAME, '(usuario)'), @($env:COMPUTERNAME, '(esta PC)'))) { if ($entry[0] -and $entry[0].Length -ge 3) { $text = $text -replace "(?i)(?<![\w])$([regex]::Escape($entry[0]))(?![\w])", $entry[1] } }
    $text
}
# ---- Lo que falla adentro de la app

$errorFile = Join-Path $dataFolder 'errores.log'
$script:errorSeen = @{}

# Un renglón por error, sin tu usuario ni el nombre de la PC. El mismo se anota una vez por sesión. Queda solo en esta PC.
function Write-ErrorLog([string]$where, $failure, [string]$version = '') {
    try {
        if ($null -eq $failure) { return }
        $error1 = if ($failure -is [Management.Automation.ErrorRecord]) { $failure } elseif ($failure.ErrorRecord) { $failure.ErrorRecord } else { $null }
        $inner = if ($error1) { $error1.Exception } else { $failure }
        while ($inner.InnerException) { $inner = $inner.InnerException; if ($inner.ErrorRecord) { $error1 = $inner.ErrorRecord } }
        $text = if ($inner -is [Exception]) { "$($inner.GetType().Name): $($inner.Message)" } else { [string]$failure }
        $line = if ($error1.InvocationInfo.Line) { "$($error1.InvocationInfo.ScriptLineNumber): $(([string]$error1.InvocationInfo.Line).Trim())" } else { '' }
        if ($line.Length -gt 160) { $line = $line.Substring(0, 160) }
        $text = (Hide-Personal "$where | $text | $line") -replace '\s+', ' '
        if ($script:errorSeen[$text] -or $script:errorSeen.Count -ge 100) { return }
        $script:errorSeen[$text] = $true
        [void][IO.Directory]::CreateDirectory($dataFolder)
        $lines = @(if ([IO.File]::Exists($errorFile)) { [IO.File]::ReadAllLines($errorFile) }) + "$((Get-Date).ToString('yyyy-MM-dd HH:mm:ss')) | $version | $text"
        [IO.File]::WriteAllLines($errorFile, [string[]]@($lines | Select-Object -Last 200))
    } catch { }
}
function Get-ErrorLog([int]$last = 15) { try { if ([IO.File]::Exists($errorFile)) { @([IO.File]::ReadAllLines($errorFile) | Where-Object { $_ } | Select-Object -Last $last) } } catch { } }

function Get-HelpReport([string]$version, $rows, $pc = $null) {
    if ($null -eq $pc) { $pc = Get-Hardware }
    $lines = @("Informe de la PC, hecho con NitroSweep $version", "Fecha: $((Get-Date).ToString('d/M/yyyy HH:mm'))", '', "Windows: $(Get-WindowsBuild)", "Procesador: $($pc.Procesador)", "Placa de video: $($pc.Placa)", "Memoria: $($pc.Ram) GB")
    foreach ($drive in [IO.DriveInfo]::GetDrives()) { if ($drive.IsReady -and $drive.DriveType -eq 'Fixed') { $lines += "Disco $($drive.Name.TrimEnd('\')) $(Format-Size $drive.AvailableFreeSpace) libres de $(Format-Size $drive.TotalSize)" } }
    $lines += ''
    $words = @{ Bien = 'Bien'; Mirar = 'Para mirar'; Mal = 'Atención'; Info = 'Dato' }
    foreach ($level in 'Mal', 'Mirar', 'Info', 'Bien') { foreach ($row in @($rows | Where-Object { $_ -and $_.Estado -eq $level -and $_.Id -notin 'extensiones', 'instalaciones', 'copias', 'juegos', 'partidas' })) { $lines += "[$([Idioma]::T($words[$level]))] $($row.Nombre): $($row.Resultado)"; if ($level -in 'Mal', 'Mirar') { $lines += "    $($row.Detalle)" } } }
    $errors = @(Get-ErrorLog)
    if ($errors.Count) { $lines += '', 'Errores de la app:'; $lines += $errors }
    Hide-Personal ($lines -join "`r`n")
}

# ---------------------------------------------------------------- Renglones para Diagnóstico

function Get-CareDiagnosis {
    $row = { param($id, $name, $state, $result, $detail, $button, $data) [pscustomobject]@{ Id = $id; Nombre = $name; Estado = $state; Resultado = $result; Detalle = $detail; Boton = $button; Datos = $data } }
    # Cada parte por su lado: si una falla, las otras salen igual.
    try {
        $defender = Get-DefenderStatus
        $others = @(if (-not $defender.Activo) { Get-CimInstance -Namespace root/SecurityCenter2 -ClassName AntivirusProduct -ErrorAction SilentlyContinue | Where-Object { $_.displayName -notmatch 'Defender' -and ([int]$_.productState -band 0x1000) } })
        if ($defender.Activo) { & $row 'antivirus' 'Antivirus' 'Bien' 'Defender te está cuidando' 'La protección en tiempo real de Windows está encendida.' '' $null }
        elseif ($defender.Otro -or $others.Count) { & $row 'antivirus' 'Antivirus' 'Bien' $(if ($others.Count) { "Te cuida $($others[0].displayName)" } else { 'Te cuida otro antivirus' }) 'Con otro antivirus a cargo, Defender se apaga solo. Es lo normal.' '' $null }
        elseif ($defender.Activo -eq $false) { & $row 'antivirus' 'Antivirus' 'Mal' 'Defender está apagado' 'La PC está sin antivirus. Encendelo apenas termines lo que estabas haciendo.' 'Encender' $null }
    } catch { }
    try {
        $devices = @(Get-DeviceProblems); $real = @($devices | Where-Object { -not $_.Virtual })
        if ($real.Count) { & $row 'dispositivos' 'Dispositivos y controladores' 'Mirar' $(if ($real.Count -eq 1) { "$($real[0].Nombre) no anda bien" } else { "$($real.Count) dispositivos no andan bien" }) "$($real[0].Nombre): $($real[0].Motivo)" 'Ver y arreglar' $devices }
        else { & $row 'dispositivos' 'Dispositivos y controladores' 'Bien' 'Todos andan bien' 'Windows no avisa de ningún controlador faltante ni de piezas que fallen.' $(if ($devices.Count) { 'Ver el detalle' } else { '' }) $devices }
    } catch { }
    try {
        $copy = Get-CopyState
        if (-not $copy.Lista) { & $row 'copias' 'Copia de tus carpetas' 'Info' 'Sin configurar' 'Copio las carpetas que elijas a otro disco y te aviso si hace mucho que no lo hacés. Si se rompe el disco principal, no perdés tus cosas.' 'Elegir carpetas' $null }
        else {
            $when = if ($copy.Dias -lt 0) { 'Todavía no hiciste ninguna' } elseif ($copy.Dias -eq 0) { 'La última es de hoy' } elseif ($copy.Dias -eq 1) { 'La última es de ayer' } else { "La última es de hace $($copy.Dias) días" }
            & $row 'copias' 'Copia de tus carpetas' $(if ($copy.Vencida) { 'Mirar' } else { 'Bien' }) $when $(if (-not $copy.Conectado) { 'No encuentro el disco de la copia: conectalo antes de copiar.' } else { 'Copio solo lo nuevo y lo que cambió. Lo que borres del original queda en la copia.' }) 'Copiar o cambiar' $null
        }
    } catch { }
    try {
        $extensions = @(Get-BrowserExtensions); $on = @($extensions | Where-Object { $_.Activa }); $wide = @($on | Where-Object { $_.Amplia })
        if ($extensions.Count) { & $row 'extensiones' 'Extensiones del navegador' 'Info' "$($on.Count) activas; $($wide.Count) ven todas las páginas" 'Una extensión que ve todas las páginas también ve lo que escribís en ellas. Quitá las que no uses o no reconozcas, desde el navegador.' 'Ver la lista' $extensions }
    } catch { }
    try {
        $notes = @(Get-InstallNotes | Where-Object { $_ })
        if ((Get-Settings).VigilarInstalaciones) { & $row 'instalaciones' 'Qué deja cada instalación' 'Info' $(if ($notes.Count -eq 1) { '1 programa anotado' } elseif ($notes.Count) { "$($notes.Count) programas anotados" } else { 'Vigilando desde ahora' }) 'Cuando instalás un programa anoto qué carpetas y claves aparecen, para encontrar sus restos el día que lo quites. Solo cuento mientras estoy abierto.' $(if ($notes.Count) { 'Ver lo anotado' } else { '' }) $notes }
    } catch { }
}

# ---- Relevo en la bandeja


# Con Ctrl+1 a Ctrl+9 se va a una página, y con Ctrl+Tab a la que sigue (con Mayúsculas, a la anterior). Alt aparte: AltGr llega como Ctrl+Alt.
function Get-ShortcutPage([string[]]$pages, [string]$current, $key, [bool]$control, [bool]$shift, [bool]$alt) {
    if (-not $control -or $alt) { return }
    if ("$key" -match '^(D|NumPad)([1-9])$') { if (-not $shift -and [int]$Matches[2] -le $pages.Count) { return $pages[[int]$Matches[2] - 1] }; return }
    if ("$key" -ne 'Tab') { return }
    $at = [Array]::IndexOf($pages, $current)
    $pages[($at + $(if ($shift) { $pages.Count - 1 } else { 1 })) % $pages.Count]
}

# Buscador: todas las palabras tienen que estar en el nombre o en las claves, sin importar tildes ni mayúsculas. Primero lo que
# empieza con lo escrito, después lo que tiene una palabra que empieza así, y al final el resto. Con igual puntaje, el orden de la lista.
function ConvertTo-PlainText([string]$text) { (($text.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}', '').ToLowerInvariant() -replace '[^\p{L}\p{N}+]+', ' ').Trim() }
function Find-Entries($entries, [string]$text, [int]$limit = 40) {
    $wanted = ConvertTo-PlainText $text
    if (-not $wanted) { return @($entries | Select-Object -First $limit) }
    $words = $wanted.Split(' '); $at = 0
    $found = foreach ($entry in $entries) {
        $at++
        if (-not $entry.Plano) { $entry.Plano = " $(ConvertTo-PlainText "$([Idioma]::T([string]$entry.Nombre)) $($entry.Nombre)")"; $entry.Todo = "$($entry.Plano) $(ConvertTo-PlainText ([string]$entry.Claves))" }
        $all = $true; foreach ($word in $words) { if (-not $entry.Todo.Contains($word)) { $all = $false; break } }
        if (-not $all) { continue }
        $rank = if ($entry.Plano.StartsWith(" $wanted")) { 0 } elseif ($entry.Plano.Contains(" $wanted")) { 1 } elseif ($entry.Todo.Contains(" $($words[0])")) { 2 } else { 3 }
        [pscustomobject]@{ Rango = $rank; Orden = $at; Entrada = $entry }
    }
    @($found | Sort-Object Rango, Orden | Select-Object -First $limit | ForEach-Object { $_.Entrada })
}

# ¿Puede empezar otro trabajo callado? Con la ventana abierta, siempre. En la bandeja espera a que termine el anterior, salvo que lleve
# más de dos minutos: uno trabado no puede frenar a los demás.
function Test-QuietTurn([bool]$visible, $running, [DateTime]$now = (Get-Date)) {
    $visible -or -not @($running | Where-Object { $_ -and ($now - $_.Since).TotalMinutes -lt 2 }).Count
}

# PowerShell no devuelve lo que usó para trabajar, y destruir la ventana tampoco ayuda: en la bandeja se queda el guardián
# (Guardia.cs), que no lo carga. La app completa se va apenas nadie la usa y no hay nada en marcha.
function Test-RelayDue($state) {
    if ($state.Visible -or $state.Ocupada -or $state.Pendiente) { return $false }
    # Recién cerrada puede que la vuelvas a abrir. Con una charla del asistente espera más: vive solo en la memoria.
    return $state.Oculta -ge $(if ($state.Charla) { 120 } elseif ($state.SeAbrio -and -not $state.Justa) { 5 } elseif ($state.Primera) { 4 } else { 1.5 })
}

# ---- Lo que se le pasa al guardián y lo que devuelve. Un renglón por dato: clave, tabulación, valor.

$guardFile = Join-Path $dataFolder 'guardia.txt'
$guardBack = Join-Path $dataFolder 'guardia-vuelta.txt'
$useFile = Join-Path $dataFolder 'uso-real.txt'

# La primera vez se aprovecha lo que ya se sabía de cada programa, pero antes de cerrar algo se mide de verdad unos días.
function Start-UseWatch {
    if ([UseWatch]::Since -ne [DateTime]::MinValue) { return }
    if ([IO.File]::Exists($useFile)) { [UseWatch]::Load($useFile); return }
    $data = Read-Json $usageFile @{}; $from = (Get-Date)
    if ($data.Apps -is [hashtable]) { foreach ($path in $data.Apps.Keys) { try { [UseWatch]::Seen([IO.Path]::GetFileNameWithoutExtension($path), $path, [DateTime]::Parse($data.Apps[$path].Ultimo)) } catch { } } }
    try { if ($data.Desde) { $from = [DateTime]::Parse($data.Desde) } } catch { }
    $most = (Get-Date).AddDays(-4); [UseWatch]::Begin($(if ($from -lt $most) { $most } else { $from })); [UseWatch]::Save($useFile)
}

# $extra: lo que solo sabe la ventana. Las claves con varios valores van en varios renglones.
function Save-GuardState([string]$version, [hashtable]$extra, [DateTime]$now = (Get-Date)) {
    $settings = Get-Settings; $flag = { param($on) if ($on) { '1' } else { '0' } }; $lines = New-Object 'Collections.Generic.List[string]'
    $add = { param($key, $values) foreach ($value in @($values)) { if ($null -ne $value -and "$value" -ne '') { $lines.Add("$key`t$(([string]$value) -replace '[\r\n]+', ' ')") } } }
    & $add 'version' $version; & $add 'sitio' "$repoUrl/releases/latest"
    $failed = $settings.ActualizacionFallida; if ($failed -and $failed.Ocupado) { try { & $add 'ocupada' "$($failed.Version)|$([DateTime]::Parse($failed.Fecha).AddHours(1).Ticks)" } catch { } }
    elseif ($App.UpdateMiss) { & $add 'ocupada' "$($App.UpdateMiss.Version)|$($App.UpdateMiss.Fecha.AddHours(1).Ticks)" }
    & $add 'solo' (& $flag $settings.OptimizarSolo); & $add 'dormir' (& $flag $settings.DormirFondo); & $add 'cerrar' (& $flag ($settings.DormirFondo -and $settings.CerrarSinUso))
    & $add 'juegos' (& $flag $settings.ModoJuego); & $add 'nomolestar' (& $flag $settings.NoMolestar); & $add 'picos' (& $flag $settings.MirarPicos)
    & $add 'instalaciones' (& $flag $settings.VigilarInstalaciones); & $add 'atajo' (& $flag $settings.AtajoGlobal)
    & $add 'ceder' $yieldNever; & $add 'cuidar' $sleepKeep; & $add 'ayudantes' $windowsHelpers; & $add 'windows' $windowsPrefix; & $add 'avisan' "$tellers|$holders"; & $add 'nocerrar' @(Get-NeverClose $now)
    & $add 'carpetasjuego' $gameFolders; & $add 'nojuego' $notGames; & $add 'juegosi' @($settings.JuegosSi); & $add 'juegono' @($settings.JuegosNo)
    & $add 'raiz' @(Get-WatchRoots); & $add 'saltar' $watchSkip
    if ($settings.PanelTeclas) { foreach ($name in 'TeclaActivar', 'TeclaMostrar', 'TeclaEsquina') { & $add 'tecla' "$name`t$([int]$settings[$name])" } }
    foreach ($program in @($settings.Limitados | Where-Object { $_ -and $_.Ruta })) { & $add 'limite' "$($program.Proceso)`t$($program.Ruta)" }
    $task = @($settings.Tareas | Where-Object { $_ } | ForEach-Object { Get-TaskNext $_ $now } | Where-Object { $_ } | Sort-Object)[0]
    if ($task) { & $add 'tarea' $task.Ticks }
    foreach ($key in $extra.Keys) { & $add $key $extra[$key] }
    [GuardFile]::Write($guardFile, $lines)
}

# Desde cuándo vale la pena despertar a la completa con la PC sin usar: hay una limpieza o una revisión del día por hacer.
function Get-GuardIdle([DateTime]$now = (Get-Date)) {
    $settings = Get-Settings; $times = @()
    if ($settings.OptimizarSolo) { $last = (Get-OptimizerState).Fecha; $times += $(if ($last) { [DateTime]::Parse($last).AddHours(24) } else { $now }) }
    if ($settings.AutoLimpieza) { $times += $(if ($settings.UltimaAutoLimpieza) { [DateTime]::Parse($settings.UltimaAutoLimpieza).AddHours(24) } else { $now }) }
    if ($settings.AutoLimpieza) { $memory = Get-CleanerMemory; if (@($memory.Pendientes | Where-Object { $_ }).Count) { $times += [DateTime]::Parse($memory.PendientesFecha).AddHours(3) } }
    $first = @($times | Sort-Object)[0]; if (-not $first) { return $now.AddDays(30) }
    # Si ya miró y todavía no hacía falta, no insiste a cada rato.
    if ($first -lt $now.AddHours(3)) { return $now.AddHours(3) }
    return $first
}

# Lo que vio el guardián, una sola vez. $null si no hay.
function Read-GuardBack {
    if (-not [IO.File]::Exists($guardBack)) { return }
    $data = [GuardFile]::Read($guardBack); try { [IO.File]::Delete($guardBack) } catch { }
    $all = @{}; foreach ($key in $data.Keys) { $all[$key] = @($data[$key]) }
    return $all
}

# Pasa a los archivos de siempre lo que juntó. Cada parte por separado: si una falla, las demás igual se guardan.
function Import-GuardBack([hashtable]$back) {
    $us = [Globalization.CultureInfo]::InvariantCulture; $date = { param($ticks) [DateTime][long]$ticks }
    if ($back.pico) { try { Add-Spikes @($back.pico | ForEach-Object { $p = $_ -split "`t"; [pscustomobject]@{ Kind = $p[1]; Name = $p[2]; Path = $p[3]; Value = [int]$p[4]; Front = $p[5] -eq '1'; When = & $date $p[6] } } | Sort-Object When) } catch { Write-ErrorLog 'guardián: momentos lentos' $_ } }
    if ($back.abierto) { try { Add-UsageSample @($back.abierto | Group-Object { ($_ -split "`t")[0] } | Sort-Object { [long]$_.Name } | ForEach-Object { @{ Fecha = & $date $_.Name; Rutas = @($_.Group | ForEach-Object { ($_ -split "`t")[1] }) } }) } catch { Write-ErrorLog 'guardián: uso' $_ } }
    if ($back.libre) { try { Add-FreeSpaceSample @($back.libre | ForEach-Object { $when, $list = $_ -split "`t"; $free = @{}; foreach ($one in $list -split ';') { $drive, $bytes = $one -split '='; if ($bytes) { $free[$drive] = [long]$bytes } }; @{ Fecha = & $date $when; Libre = $free } } | Sort-Object { $_.Fecha }) } catch { Write-ErrorLog 'guardián: espacio' $_ } }
    if ($back.arranque) { try { Add-BootRecord @($back.arranque)[-1] @($back.arranquep) } catch { Write-ErrorLog 'guardián: arranque' $_ } }
    if ($back.nota) { try { Register-SleepNotes $back.nota } catch { Write-ErrorLog 'guardián: dormidos' $_ } }
    foreach ($file in @([IO.Directory]::GetFiles($dataFolder, 'guardia-mirada-*.txt') | Sort-Object)) {
        try {
            $scan = [GuardFile]::Read($file); [IO.File]::Delete($file)
            Update-InstallWatch ([pscustomobject]@{ Places = @($scan['lugar']); Programs = @($scan['programa']); Gap = $scan['hueco'][0] -eq '1' }) (& $date $scan['cuando'][0])
        } catch { Write-ErrorLog 'guardián: instalaciones' $_ }
    }
}

# Lo de la carga va aparte: el cuaderno de estos días lo tiene abierto la ventana.
function Import-GuardLoad([hashtable]$diary, $back) {
    $us = [Globalization.CultureInfo]::InvariantCulture; $rows = @{}; $order = New-Object Collections.Generic.List[object]; $now = $null
    foreach ($line in @($back.renglones)) {
        $p = $line -split "`t"
        if ($p[0] -eq 'carga') { $now = @{ Fecha = [DateTime][long]$p[1]; Reposo = $p[2] -eq '1'; Adelante = $p[3]; Memoria = $(if ($p.Count -gt 5) { [int]$p[4] } else { -1 }); Duermen = [int]$p[5]; Programas = New-Object Collections.Generic.List[object] }; $order.Add($now) }
        elseif ($now) { $now.Programas.Add([pscustomobject]@{ Name = $p[1]; Title = $p[2]; File = $p[3]; Mine = $p[4] -eq '1'; Cpu = [double]::Parse($p[5], $us); Disk = [double]::Parse($p[6], $us) }) }
    }
    foreach ($one in $order) { Add-LoadSample $diary $one.Programas $one.Reposo $one.Adelante $one.Fecha $one.Memoria $one.Duermen }
}
