# Motor de Clean IA App: decide qué se puede limpiar, lo limpia y aprende de las decisiones.
# No usa la interfaz: lo cargan la ventana, la bandeja y los análisis en segundo plano.
# Necesita los tipos de Ayudantes.cs (FileTools, DriveRecycleBin, DriveUsage).

$ErrorActionPreference = 'Stop'
$localAppData = [Environment]::GetFolderPath('LocalApplicationData')
$roamingAppData = [Environment]::GetFolderPath('ApplicationData')
$userProfile = [Environment]::GetFolderPath('UserProfile')
$windowsPrefix = [IO.Directory]::GetParent([Environment]::SystemDirectory).FullName.TrimEnd('\') + '\'
$systemRoot = [IO.Path]::GetPathRoot([Environment]::SystemDirectory)
# La carpeta conserva el nombre de las versiones anteriores para no perder ajustes ni la cuarentena.
$dataFolder = Join-Path $localAppData 'LimpiadorIA'
[void][IO.Directory]::CreateDirectory($dataFolder)
$settingsFile = Join-Path $dataFolder 'ajustes.json'
$learningFile = Join-Path $dataFolder 'aprendizaje.json'
$historyFile = Join-Path $dataFolder 'historial.json'
$quarantineFile = Join-Path $dataFolder 'cuarentena.json'
$logFile = Join-Path $dataFolder 'registro-limpieza.log'

# ---------------------------------------------------------------- Categorías

$Categories = [ordered]@{
    'apps-ia'      = @{ Nombre = 'Apps de IA';                 Tipo = 'cache';     Nivel = 'Automatico' }
    'navegadores'  = @{ Nombre = 'Navegadores';                Tipo = 'cache';     Nivel = 'Automatico' }
    'apps'         = @{ Nombre = 'Otros programas';            Tipo = 'cache';     Nivel = 'Automatico' }
    'sistema'      = @{ Nombre = 'Sombreadores y Windows';     Tipo = 'cache';     Nivel = 'Automatico' }
    'desarrollo'   = @{ Nombre = 'Herramientas de desarrollo'; Tipo = 'cache';     Nivel = 'Automatico' }
    'temporales'   = @{ Nombre = 'Archivos temporales';        Tipo = 'cache';     Nivel = 'Automatico' }
    'modelos'      = @{ Nombre = 'Modelos de IA sin usar';     Tipo = 'sugerencia'; Nivel = 'Sugerido' }
    'duplicados'   = @{ Nombre = 'Archivos duplicados';        Tipo = 'sugerencia'; Nivel = 'Sugerido' }
    'instaladores' = @{ Nombre = 'Instaladores viejos';        Tipo = 'sugerencia'; Nivel = 'Sugerido' }
    'grandes'      = @{ Nombre = 'Archivos grandes sin usar';  Tipo = 'sugerencia'; Nivel = 'Sugerido' }
    'restos'       = @{ Nombre = 'Restos de programas';        Tipo = 'sugerencia'; Nivel = 'Sugerido' }
}
$script:unusedDays = 90
$LevelNames = [ordered]@{ Automatico = 'Automático'; Sugerido = 'Sugerido'; Nunca = 'Nunca' }

# ---------------------------------------------------------------- JSON

function ConvertTo-Hashtable($value) {
    if ($null -eq $value) { return $null }
    if ($value -is [Management.Automation.PSCustomObject]) {
        $table = @{}
        foreach ($property in $value.PSObject.Properties) { $table[$property.Name] = ConvertTo-Hashtable $property.Value }
        return $table
    }
    if ($value -is [Collections.IEnumerable] -and $value -isnot [string]) {
        return ,@(foreach ($item in $value) { ConvertTo-Hashtable $item })
    }
    return $value
}

function Read-Json($path, $default) {
    try {
        if ([IO.File]::Exists($path)) {
            $text = [IO.File]::ReadAllText($path)
            if ($text.Trim()) { return ConvertTo-Hashtable (ConvertFrom-Json $text) }
        }
    } catch {
        # Un archivo dañado no detiene la app: se guarda aparte y se empieza de nuevo.
        try { Copy-Item -LiteralPath $path -Destination "$path.dañado" -Force } catch { }
    }
    return $default
}

function Write-Json($path, $value) {
    $temp = "$path.tmp"
    $json = ConvertTo-Json -InputObject $value -Depth 8
    [IO.File]::WriteAllText($temp, $json, (New-Object Text.UTF8Encoding($false)))
    if ([IO.File]::Exists($path)) { [IO.File]::Replace($temp, $path, [NullString]::Value) }
    else { [IO.File]::Move($temp, $path) }
}

# ---------------------------------------------------------------- Ajustes

# Descargas puede estar movida a otra unidad: se lee la carpeta conocida de Windows.
function Get-DownloadsFolder {
    try {
        $key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'
        $value = (Get-ItemProperty -LiteralPath $key -ErrorAction Stop).'{374DE290-123F-4565-9164-39C4925E467B}'
        if ($value) { return [Environment]::ExpandEnvironmentVariables($value) }
    } catch { }
    return (Join-Path $userProfile 'Downloads')
}

function Get-DefaultWatchedFolders {
    $downloads = Get-DownloadsFolder
    @([Environment]::GetFolderPath('DesktopDirectory'), $downloads) | Where-Object { $_ -and [IO.Directory]::Exists($_) }
}

function Get-Settings {
    $defaults = @{
        AutoLimpieza = $true
        Bandeja = $false
        UmbralGB = 20
        DiasCuarentena = 14
        DiasPapelera = 30
        DiasSinUso = 90
        Niveles = @{}
        Exclusiones = @()
        CarpetasVigiladas = @(Get-DefaultWatchedFolders)
        UltimaAutoLimpieza = $null
        UltimoAvisoSugerencias = $null
        TemaOscuro = $null
    }
    $saved = Read-Json $settingsFile @{}
    foreach ($key in @($saved.Keys)) { $defaults[$key] = $saved[$key] }
    if ($defaults.Niveles -isnot [hashtable]) { $defaults.Niveles = @{} }
    $defaults.Exclusiones = @($defaults.Exclusiones | Where-Object { $_ })
    $defaults.CarpetasVigiladas = @($defaults.CarpetasVigiladas | Where-Object { $_ })
    return $defaults
}

function Save-Settings($settings) { Write-Json $settingsFile $settings }

function Get-CategoryLevel($settings, $category) {
    $level = $settings.Niveles[$category]
    if ($level -and $LevelNames.Contains($level)) { return $level }
    return $Categories[$category].Nivel
}

# ---------------------------------------------------------------- Seguridad

$driveRoots = @([IO.DriveInfo]::GetDrives() | Where-Object {
    $_.IsReady -and $_.DriveType -in 'Fixed','Removable'
} | Select-Object -ExpandProperty Name)

function Test-SafePath($path) {
    if (-not $path) { return $false }
    if ([IO.Path]::GetPathRoot($path) -notin $driveRoots) { return $false }
    if ($path.StartsWith($windowsPrefix, [StringComparison]::OrdinalIgnoreCase)) { return $false }
    try {
        for ($part = $path; $part; $part = [IO.Path]::GetDirectoryName($part)) {
            if (-not ([IO.File]::Exists($part) -or [IO.Directory]::Exists($part))) { continue }
            if (([IO.File]::GetAttributes($part) -band [IO.FileAttributes]::ReparsePoint) -ne 0) { return $false }
        }
        return $true
    } catch { return $false }
}

function Test-Excluded($settings, $path) {
    foreach ($excluded in $settings.Exclusiones) {
        $prefix = $excluded.TrimEnd('\')
        if ($path.Equals($prefix, [StringComparison]::OrdinalIgnoreCase) -or
            $path.StartsWith($prefix + '\', [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    return $false
}

# ---------------------------------------------------------------- Procesos abiertos

function Get-RunningNames {
    @(Get-Process | ForEach-Object { $_.ProcessName.ToLowerInvariant() } | Sort-Object -Unique)
}

function Test-Running($pattern, $running) {
    if (-not $pattern) { return $false }
    foreach ($name in $running) { if ($name -match $pattern) { return $true } }
    return $false
}

# ---------------------------------------------------------------- Catálogo de cachés

$cacheNames = 'Cache','Code Cache','GPUCache','GPUPersistentCache','GrShaderCache','ShaderCache','DawnGraphiteCache','DawnWebGPUCache'

# Nombre normalizado de carpeta -> nombre visible, categoría y procesos.
$KnownApps = @{
    claude = @('Claude','apps-ia','^claude'); claudedata = @('Claude','apps-ia','^claude')
    codex = @('Codex','apps-ia','^(codex(?:$|-(?!windows-sandbox-service$))|chatgpt)')
    chatgpt = @('ChatGPT','apps-ia','^chatgpt'); cursor = @('Cursor','apps-ia','^cursor')
    windsurf = @('Windsurf','apps-ia','^windsurf'); perplexity = @('Perplexity','apps-ia','^perplexity')
    lmstudio = @('LM Studio','apps-ia','^(lm studio|lmstudio|lms|llmster)(?:$|[- ])')
    jan = @('Jan','apps-ia','^jan'); msty = @('Msty','apps-ia','^msty'); anythingllm = @('AnythingLLM','apps-ia','^anythingllm')
    gpt4all = @('GPT4All','apps-ia','^(gpt4all|chat)$'); pinokio = @('Pinokio','apps-ia','^pinokio')
    ollama = @('Ollama','apps-ia','^ollama'); copilot = @('Copilot','apps-ia','^copilot')
    code = @('VS Code','apps','^code(?:$|[ -])'); discord = @('Discord','apps','^discord'); slack = @('Slack','apps','^slack')
    teams = @('Teams','apps','^(ms-teams|teams)(?:$|-)'); msteams = @('Teams','apps','^(ms-teams|teams)(?:$|-)')
    githubdesktop = @('GitHub Desktop','apps','^githubdesktop')
    epicgameslauncher = @('Epic Games Launcher','apps','^(epicgameslauncher|epicwebhelper)')
    spotify = @('Spotify','apps','^spotify'); notion = @('Notion','apps','^notion'); obsidian = @('Obsidian','apps','^obsidian')
    whatsapp = @('WhatsApp','apps','^whatsapp'); figma = @('Figma','apps','^figma'); postman = @('Postman','apps','^postman')
    eglv2 = @('Epic Games Launcher','apps','^(epicgameslauncher|epicwebhelper)')
    nvidiacorporation = @('NVIDIA App','apps','^nvidia'); whatsappdesktop = @('WhatsApp','apps','^whatsapp')
    gamingservices = @('Gaming Services','apps','^(gamingservices|xboxpcapp)'); photos = @('Fotos de Windows','apps','^photos')
    steam = @('Steam','apps','^steam'); signal = @('Signal','apps','^signal'); telegramdesktop = @('Telegram','apps','^telegram')
}

function Get-AppKey($name) {
    # "OpenAI.Codex_2p2nqsd0c76g0" -> "codex"; "Claude-Data" -> "claudedata".
    $clean = $name -replace '_[a-z0-9]{13}$', ''
    if ($clean -match '\.') { $clean = ($clean -split '\.')[-1] }
    return ($clean.ToLowerInvariant() -replace '[^a-z0-9]', '')
}

function Get-ChildFolders($path, $mask = '*') {
    if (-not [IO.Directory]::Exists($path)) { return @() }
    try { @([IO.Directory]::GetDirectories($path, $mask)) } catch { @() }
}

function Add-CatalogPath($table, $id, $name, $category, $process, $path, $age) {
    if (-not $table.Contains($id)) {
        $table[$id] = [pscustomobject]@{
            Id = $id; Nombre = $name; Categoria = $category; Proceso = $process
            Rutas = New-Object Collections.Generic.List[string]; EdadDias = $age; Excluir = @()
        }
    }
    $entry = $table[$id]
    if ([IO.Directory]::Exists($path) -and -not $entry.Rutas.Contains($path)) { $entry.Rutas.Add($path) }
}

function Get-CacheCatalog($settings) {
    if (-not $settings) { $settings = Get-Settings }
    $table = [ordered]@{}

    # Navegadores.
    $browsers = @{
        Chrome = @('Google\Chrome\User Data','^chrome$'); Edge = @('Microsoft\Edge\User Data','^msedge$')
        Brave = @('BraveSoftware\Brave-Browser\User Data','^brave$'); Vivaldi = @('Vivaldi\User Data','^vivaldi$')
        Opera = @('..\Roaming\Opera Software\Opera Stable','^opera$')
    }
    foreach ($browser in $browsers.Keys) {
        $base = [IO.Path]::GetFullPath((Join-Path $localAppData $browsers[$browser][0]))
        $profiles = @(Get-ChildFolders $base | Where-Object { (Split-Path $_ -Leaf) -match '^(Default|Profile \d+|Guest Profile)$' })
        if ($browser -eq 'Opera') { $profiles = @($base) }
        foreach ($profile in $profiles) {
            foreach ($name in $cacheNames) {
                Add-CatalogPath $table "app:$($browser.ToLowerInvariant())" $browser 'navegadores' $browsers[$browser][1] (Join-Path $profile $name) 0
            }
        }
        foreach ($name in 'GrShaderCache','ShaderCache','GraphiteDawnCache') {
            Add-CatalogPath $table "app:$($browser.ToLowerInvariant())" $browser 'navegadores' $browsers[$browser][1] (Join-Path $base $name) 0
        }
    }
    foreach ($profile in Get-ChildFolders "$localAppData\Mozilla\Firefox\Profiles") {
        Add-CatalogPath $table 'app:firefox' 'Firefox' 'navegadores' '^firefox$' (Join-Path $profile 'cache2') 0
    }

    # Apps Electron, CEF y WebView2: se detectan por estructura, no por una lista fija.
    $skip = @($cacheNames) + 'Packages','Temp','Google','BraveSoftware','Mozilla','Vivaldi','Opera Software','Programs',
        'D3DSCache','NVIDIA','AMD','pip','uv','npm-cache','Yarn','NuGet','LimpiadorIA','node_modules','.git',
        'Extensions','IndexedDB','Local Storage','Session Storage','databases','blob_storage','User Data'
    $places = New-Object Collections.Generic.List[object]
    $places.Add(@($roamingAppData, 4, $null))
    $places.Add(@($localAppData, 4, $null))
    foreach ($package in Get-ChildFolders "$localAppData\Packages") {
        $places.Add(@((Join-Path $package 'LocalCache'), 5, (Split-Path $package -Leaf)))
        $places.Add(@((Join-Path $package 'LocalState'), 3, (Split-Path $package -Leaf)))
    }
    foreach ($place in $places) {
        $root = $place[0]
        if (-not [IO.Directory]::Exists($root)) { continue }
        foreach ($profile in [FileTools]::FindChromiumProfiles($root, $place[1], [string[]]$skip)) {
            $relative = $profile.Substring($root.TrimEnd('\').Length + 1)
            $owner = if ($place[2]) { $place[2] } else { ($relative -split '\\')[0] }
            # Microsoft\Teams y similares: la app es la segunda carpeta.
            if (-not $place[2] -and $owner -in 'Microsoft','Programs' -and ($relative -split '\\').Count -gt 1) { $owner = ($relative -split '\\')[1] }
            if (-not $place[2] -and $owner -eq 'EpicGamesLauncher') { $owner = 'EpicGamesLauncher' }
            $key = Get-AppKey $owner
            if (-not $key) { continue }
            $known = $KnownApps[$key]
            if ($known) { $name = $known[0]; $category = $known[1]; $process = $known[2] }
            else {
                $name = ($owner -replace '_[a-z0-9]{13}$', '')
                if ($name -match '\.') { $name = ($name -split '\.')[-1] }
                $category = 'apps'
                $process = '^' + [regex]::Escape($key.Substring(0, [Math]::Min(6, $key.Length)))
            }
            $id = 'app:' + (Get-AppKey $name)
            foreach ($cache in $cacheNames) { Add-CatalogPath $table $id $name $category $process (Join-Path $profile $cache) 0 }
        }
    }

    # Sombreadores y Windows: solo lo que no se usó en una semana.
    $localLow = Join-Path (Split-Path $localAppData) 'LocalLow'
    Add-CatalogPath $table 'sys:d3d' 'Windows · DirectX' 'sistema' $null (Join-Path $localAppData 'D3DSCache') 7
    foreach ($path in "$localAppData\NVIDIA\DXCache","$localAppData\NVIDIA\GLCache","$localLow\NVIDIA\PerDriverVersion\DXCache") {
        Add-CatalogPath $table 'sys:nvidia' 'NVIDIA · sombreadores' 'sistema' $null $path 7
    }
    foreach ($path in "$localAppData\AMD\DxCache","$localAppData\AMD\DxcCache","$localAppData\AMD\VkCache","$localAppData\AMD\GLCache") {
        Add-CatalogPath $table 'sys:amd' 'AMD · sombreadores' 'sistema' $null $path 7
    }
    Add-CatalogPath $table 'sys:intel' 'Intel · sombreadores' 'sistema' $null "$localLow\Intel\ShaderCache" 7
    Add-CatalogPath $table 'sys:eden' 'Eden · sombreadores' 'sistema' '^(eden|eden-emu)(?:$|[- ])' "$roamingAppData\eden\cache\shader" 0
    Add-CatalogPath $table 'sys:wer' 'Informes de errores' 'sistema' $null "$localAppData\Microsoft\Windows\WER\ReportArchive" 7
    Add-CatalogPath $table 'sys:wer' 'Informes de errores' 'sistema' $null "$localAppData\Microsoft\Windows\WER\ReportQueue" 7
    Add-CatalogPath $table 'sys:wer' 'Informes de errores' 'sistema' $null "$localAppData\CrashDumps" 7

    # Herramientas de desarrollo: lo que no se tocó en dos semanas, para no romper una instalación en curso.
    $pip = if ($env:PIP_CACHE_DIR) { $env:PIP_CACHE_DIR } else { "$localAppData\pip\cache" }
    Add-CatalogPath $table 'dev:pip' 'pip' 'desarrollo' $null $pip 14
    $uv = if ($env:UV_CACHE_DIR) { $env:UV_CACHE_DIR } else { "$localAppData\uv\cache" }
    Add-CatalogPath $table 'dev:uv' 'uv' 'desarrollo' $null $uv 14
    Add-CatalogPath $table 'dev:npm' 'npm' 'desarrollo' $null "$localAppData\npm-cache\_cacache" 14
    Add-CatalogPath $table 'dev:yarn' 'Yarn' 'desarrollo' $null "$localAppData\Yarn\Cache" 14
    Add-CatalogPath $table 'dev:pnpm' 'pnpm' 'desarrollo' $null "$localAppData\pnpm-cache" 14
    Add-CatalogPath $table 'dev:nuget' 'NuGet (descargas)' 'desarrollo' $null "$localAppData\NuGet\v3-cache" 14
    Add-CatalogPath $table 'dev:gradle' 'Gradle (descargas)' 'desarrollo' $null "$userProfile\.gradle\caches\modules-2\files-2.1" 30

    # Temporales del usuario, como el Sensor de almacenamiento.
    $temp = [IO.Path]::GetTempPath().TrimEnd('\')
    Add-CatalogPath $table 'tmp:usuario' 'Temporales del usuario' 'temporales' $null $temp 7
    $table['tmp:usuario'].Excluir = @("$temp\WinhanceWIM")

    foreach ($entry in @($table.Values)) {
        $paths = @($entry.Rutas | Where-Object { (Test-SafePath $_) -and -not (Test-Excluded $settings $_) })
        $entry.Rutas.Clear()
        foreach ($path in $paths) { $entry.Rutas.Add($path) }
        if ($entry.Rutas.Count -eq 0) { $table.Remove($entry.Id) }
    }
    return @($table.Values)
}

# Mide cada entrada del catálogo. $progress es un hashtable sincronizado opcional.
function Measure-Catalog($catalog, $progress) {
    $running = Get-RunningNames
    $index = 0
    foreach ($entry in $catalog) {
        $index++
        if ($progress) { $progress.Texto = "Midiendo $($entry.Nombre)…"; $progress.Hecho = $index; $progress.Total = $catalog.Count }
        $bytes = 0L; $files = 0
        foreach ($path in $entry.Rutas) {
            $size = [FileTools]::Measure($path, $entry.EdadDias)
            $bytes += $size.Bytes; $files += $size.Files
        }
        [pscustomobject]@{
            Id = $entry.Id; Nombre = $entry.Nombre; Categoria = $entry.Categoria; Bytes = $bytes; Archivos = $files
            Abierta = (Test-Running $entry.Proceso $running); Entrada = $entry
        }
    }
}

# ---------------------------------------------------------------- Registro

function Write-CleanupLog($action, $source, [long]$bytes, $detail) {
    $line = '{0} | {1} | {2} | {3} bytes | {4}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz'), $action, $source, $bytes, $detail
    $stream = New-Object IO.FileStream($logFile, [IO.FileMode]::Append, [IO.FileAccess]::Write, [IO.FileShare]::ReadWrite)
    $writer = New-Object IO.StreamWriter($stream, (New-Object Text.UTF8Encoding($false)))
    try { $writer.WriteLine($line) } finally { $writer.Dispose() }
}

function Use-CleanupLock([scriptblock]$work) {
    $mutex = New-Object Threading.Mutex($false, 'Local\LimpiadorIA.Limpieza')
    $owned = $false
    try {
        try { $owned = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $owned = $true }
        if (-not $owned) { throw 'Ya hay una limpieza en curso.' }
        & $work
    } finally {
        if ($owned) { $mutex.ReleaseMutex() }
        $mutex.Dispose()
    }
}

# ---------------------------------------------------------------- Limpieza de cachés

function Invoke-CacheClean($rows, $progress, [string]$origin = 'Manual') {
    $running = Get-RunningNames
    $results = New-Object Collections.Generic.List[object]
    Use-CleanupLock {
        $index = 0
        foreach ($row in $rows) {
            $index++
            $entry = $row.Entrada
            if ($progress) { $progress.Texto = "Limpiando $($entry.Nombre)…"; $progress.Hecho = $index; $progress.Total = @($rows).Count }
            if (Test-Running $entry.Proceso $running) {
                $results.Add([pscustomobject]@{ Nombre = $entry.Nombre; Bytes = 0L; Archivos = 0; Fallidos = 0; Omitida = $true; Error = $null })
                continue
            }
            $bytes = 0L; $files = 0; $failed = 0; $firstError = $null
            foreach ($path in $entry.Rutas) {
                if (-not (Test-SafePath $path)) { continue }
                $done = [FileTools]::DeleteFiles($path, $entry.EdadDias, [string[]]@($entry.Excluir))
                $bytes += $done.Bytes; $files += $done.Files; $failed += $done.Failed
                if (-not $firstError) { $firstError = $done.FirstError }
            }
            if ($files -gt 0) { Write-CleanupLog "Caché ($origin)" $entry.Nombre $bytes "$files archivos" }
            $results.Add([pscustomobject]@{ Nombre = $entry.Nombre; Bytes = $bytes; Archivos = $files; Fallidos = $failed; Omitida = $false; Error = $firstError })
        }
    }
    $total = ($results | Measure-Object Bytes -Sum).Sum
    if ($total -gt 0) { Add-FreedRecord ([long]$total) "Cachés ($origin)" }
    return $results.ToArray()
}

# ---------------------------------------------------------------- Sugerencias

function Get-LastUse($path) {
    $size = [FileTools]::Measure($path, 0)
    $info = if ([IO.File]::Exists($path)) { [IO.FileInfo]$path } else { [IO.DirectoryInfo]$path }
    $last = $size.LastUse
    if ($info.LastWriteTimeUtc -gt $last) { $last = $info.LastWriteTimeUtc }
    return @{ Bytes = $size.Bytes; Ultimo = $last.ToLocalTime() }
}

function New-Suggestion($category, $name, $paths, [long]$bytes, $lastUse, $reason, [int]$base, $learning) {
    $days = if ($lastUse) { [int]((Get-Date) - $lastUse).TotalDays } else { 0 }
    # Cuanto más tiempo pasó desde el umbral de la categoría, más seguro es sugerirlo.
    $threshold = switch ($category) { 'instaladores' { 30 } 'duplicados' { 0 } 'restos' { 0 } default { $script:unusedDays } }
    $score = $base + [Math]::Min(20, [Math]::Max(0, ($days - $threshold) / 6))
    if ($bytes -ge 1GB) { $score += 5 }
    $accepted = [int]$learning.Aceptaciones[$category]
    $score += [Math]::Min(10, 3 * $accepted)
    $key = ($paths | Select-Object -First 1)
    $rejected = [int]$learning.Rechazos[$key.ToLowerInvariant()]
    $score -= 20 * $rejected
    $score = [Math]::Max(0, [Math]::Min(100, [int]$score))
    $confidence = if ($score -ge 75) { 'Alta' } elseif ($score -ge 50) { 'Media' } else { 'Baja' }
    [pscustomobject]@{
        Id = $key.ToLowerInvariant(); Categoria = $category; Nombre = $name; Rutas = @($paths); Bytes = $bytes
        UltimoUso = $lastUse; Dias = $days; Motivo = $reason; Puntaje = $score; Confianza = $confidence
    }
}

function Get-HuggingFaceRoot {
    if ($env:HF_HUB_CACHE) { return $env:HF_HUB_CACHE }
    if ($env:HUGGINGFACE_HUB_CACHE) { return $env:HUGGINGFACE_HUB_CACHE }
    if ($env:HF_HOME) { return (Join-Path $env:HF_HOME 'hub') }
    return (Join-Path $userProfile '.cache\huggingface\hub')
}

function Get-OllamaSuggestions($settings, $learning, $minDays) {
    $root = if ($env:OLLAMA_MODELS) { $env:OLLAMA_MODELS } else { Join-Path $userProfile '.ollama\models' }
    $manifests = Join-Path $root 'manifests'
    if (-not [IO.Directory]::Exists($manifests)) { return }
    # Con Ollama abierto no se toca nada: podría estar cargando el modelo.
    if (Test-Running '^ollama' (Get-RunningNames)) { return }
    $models = @()
    foreach ($file in [IO.Directory]::GetFiles($manifests, '*', 'AllDirectories')) {
        try {
            $manifest = ConvertFrom-Json ([IO.File]::ReadAllText($file))
            $digests = @($manifest.layers | ForEach-Object { $_.digest }) + @($manifest.config.digest) | Where-Object { $_ }
            $relative = $file.Substring($manifests.Length + 1) -split '\\'
            $name = if ($relative.Count -ge 2) { '{0}:{1}' -f $relative[-2], $relative[-1] } else { $relative[-1] }
            $models += [pscustomobject]@{ Nombre = $name; Archivo = $file; Digests = $digests }
        } catch { }
    }
    $uses = @{}
    foreach ($model in $models) { foreach ($digest in $model.Digests) { $uses[$digest] = 1 + [int]$uses[$digest] } }
    foreach ($model in $models) {
        $paths = @($model.Archivo)
        $bytes = 0L
        $last = ([IO.FileInfo]$model.Archivo).LastWriteTime
        foreach ($digest in $model.Digests) {
            if ($uses[$digest] -ne 1) { continue }
            $blob = Join-Path $root ('blobs\' + ($digest -replace ':', '-'))
            if (-not [IO.File]::Exists($blob)) { continue }
            $info = [IO.FileInfo]$blob
            $bytes += $info.Length
            $paths += $blob
            $use = if ($info.LastAccessTime -gt $info.LastWriteTime) { $info.LastAccessTime } else { $info.LastWriteTime }
            if ($use -gt $last) { $last = $use }
        }
        if ($bytes -lt 100MB -or ((Get-Date) - $last).TotalDays -lt $minDays) { continue }
        if (@($paths | Where-Object { (-not (Test-SafePath $_)) -or (Test-Excluded $settings $_) }).Count) { continue }
        New-Suggestion 'modelos' "Ollama · $($model.Nombre)" $paths $bytes $last "Modelo de Ollama sin usar hace $([int]((Get-Date) - $last).TotalDays) días" 60 $learning
    }
}

function Test-ProjectFolder($path) {
    $name = [IO.Path]::GetFileName($path)
    if ($name -in 'node_modules','.git','.venv','venv','env','site-packages','AppData','$RECYCLE.BIN','System Volume Information','LimpiadorIA.Cuarentena') { return $true }
    return [IO.Directory]::Exists((Join-Path $path '.git'))
}

# Archivos de las carpetas vigiladas, sin entrar en proyectos ni carpetas protegidas.
function Get-WatchedFiles($settings, [long]$minBytes) {
    $files = New-Object Collections.Generic.List[IO.FileInfo]
    foreach ($root in $settings.CarpetasVigiladas) {
        if (-not [IO.Directory]::Exists($root) -or -not (Test-SafePath $root)) { continue }
        $pending = New-Object Collections.Generic.Stack[string]
        $pending.Push($root)
        while ($pending.Count) {
            $folder = $pending.Pop()
            if ((Test-Excluded $settings $folder)) { continue }
            try { $dir = New-Object IO.DirectoryInfo($folder); $children = $dir.GetFileSystemInfos() } catch { continue }
            foreach ($child in $children) {
                if (($child.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
                if ($child -is [IO.DirectoryInfo]) {
                    if (-not (Test-ProjectFolder $child.FullName)) { $pending.Push($child.FullName) }
                } elseif ($child.Length -ge $minBytes -and ($child.Attributes -band [IO.FileAttributes]::System) -eq 0) {
                    $files.Add($child)
                }
            }
        }
    }
    return ,$files
}

function Get-Suggestions($settings, $progress) {
    if (-not $settings) { $settings = Get-Settings }
    $learning = Get-Learning
    $minDays = [int]$settings.DiasSinUso
    $script:unusedDays = $minDays
    $list = New-Object Collections.Generic.List[object]
    $add = { param($items) foreach ($item in $items) { if ($item) { $list.Add($item) } } }
    $skipCategory = { param($category) (Get-CategoryLevel $settings $category) -eq 'Nunca' }

    if (-not (& $skipCategory 'modelos')) {
        if ($progress) { $progress.Texto = 'Revisando modelos de IA…' }
        # Hugging Face: cada repositorio descargado es una sugerencia.
        $hub = Get-HuggingFaceRoot
        foreach ($repo in @(Get-ChildFolders $hub 'models--*') + @(Get-ChildFolders $hub 'datasets--*')) {
            if (-not (Test-SafePath $repo) -or (Test-Excluded $settings $repo)) { continue }
            $use = Get-LastUse $repo
            if ($use.Bytes -lt 50MB -or ((Get-Date) - $use.Ultimo).TotalDays -lt $minDays) { continue }
            $name = (Split-Path $repo -Leaf) -replace '^(models|datasets)--', '' -replace '--', '/'
            & $add (New-Suggestion 'modelos' "Hugging Face · $name" @($repo) $use.Bytes $use.Ultimo "Descargado y sin usar hace $([int]((Get-Date) - $use.Ultimo).TotalDays) días; se vuelve a bajar solo si hace falta" 65 $learning)
        }
        # PyTorch Hub.
        foreach ($file in @(if ([IO.Directory]::Exists("$userProfile\.cache\torch\hub\checkpoints")) { [IO.Directory]::GetFiles("$userProfile\.cache\torch\hub\checkpoints") })) {
            $use = Get-LastUse $file
            if ($use.Bytes -lt 50MB -or ((Get-Date) - $use.Ultimo).TotalDays -lt $minDays -or (Test-Excluded $settings $file)) { continue }
            & $add (New-Suggestion 'modelos' "PyTorch · $(Split-Path $file -Leaf)" @($file) $use.Bytes $use.Ultimo 'Pesos descargados por PyTorch; se vuelven a bajar si hacen falta' 65 $learning)
        }
        # LM Studio: editor\modelo.
        foreach ($root in "$userProfile\.lmstudio\models","$userProfile\.cache\lm-studio\models") {
            foreach ($publisher in Get-ChildFolders $root) {
                foreach ($model in Get-ChildFolders $publisher) {
                    if (-not (Test-SafePath $model) -or (Test-Excluded $settings $model)) { continue }
                    $use = Get-LastUse $model
                    if ($use.Bytes -lt 100MB -or ((Get-Date) - $use.Ultimo).TotalDays -lt $minDays) { continue }
                    & $add (New-Suggestion 'modelos' "LM Studio · $(Split-Path $model -Leaf)" @($model) $use.Bytes $use.Ultimo "Modelo sin usar hace $([int]((Get-Date) - $use.Ultimo).TotalDays) días" 55 $learning)
                }
            }
        }
        & $add (Get-OllamaSuggestions $settings $learning $minDays)
    }

    $watched = $null
    if (-not (& $skipCategory 'instaladores')) {
        if ($progress) { $progress.Texto = 'Buscando instaladores viejos…' }
        $downloads = Get-DownloadsFolder
        if ([IO.Directory]::Exists($downloads) -and -not (Test-Excluded $settings $downloads)) {
            foreach ($file in (New-Object IO.DirectoryInfo($downloads)).GetFiles()) {
                if ($file.Extension -notin '.exe','.msi','.msix','.msixbundle','.appx','.iso') { continue }
                if ($file.Length -lt 5MB -or ((Get-Date) - $file.LastWriteTime).TotalDays -lt 30) { continue }
                & $add (New-Suggestion 'instaladores' $file.Name @($file.FullName) $file.Length $file.LastWriteTime 'Instalador descargado hace más de un mes' 72 $learning)
            }
        }
    }

    if (-not (& $skipCategory 'restos')) {
        $wim = Join-Path ([IO.Path]::GetTempPath()) 'WinhanceWIM'
        if ([IO.Directory]::Exists($wim) -and (Test-SafePath $wim)) {
            $use = Get-LastUse $wim
            if ($use.Bytes -gt 0 -and ((Get-Date) - $use.Ultimo).TotalDays -ge 1) {
                & $add (New-Suggestion 'restos' 'Imagen de Winhance' @($wim) $use.Bytes $use.Ultimo 'Imagen de Windows que Winhance dejó en Temp' 80 $learning)
            }
        }
        foreach ($backup in Get-ChildFolders $roamingAppData 'suyu.backup-*') {
            $use = Get-LastUse $backup
            & $add (New-Suggestion 'restos' "Copia de Suyu ($(Split-Path $backup -Leaf))" @($backup) $use.Bytes $use.Ultimo 'Copia de seguridad vieja de un emulador' 70 $learning)
        }
    }

    if (-not (& $skipCategory 'grandes') -or -not (& $skipCategory 'duplicados')) {
        if ($progress) { $progress.Texto = 'Revisando carpetas vigiladas…' }
        $watched = Get-WatchedFiles $settings 50MB
    }

    if ($watched -and -not (& $skipCategory 'grandes')) {
        foreach ($file in $watched) {
            if ($file.Length -lt 256MB) { continue }
            $use = if ($file.LastAccessTime -gt $file.LastWriteTime) { $file.LastAccessTime } else { $file.LastWriteTime }
            if (((Get-Date) - $use).TotalDays -lt $minDays) { continue }
            & $add (New-Suggestion 'grandes' $file.Name @($file.FullName) $file.Length $use "Archivo grande sin abrir hace $([int]((Get-Date) - $use).TotalDays) días" 45 $learning)
        }
    }

    if ($watched -and -not (& $skipCategory 'duplicados')) {
        if ($progress) { $progress.Texto = 'Buscando duplicados…' }
        foreach ($group in ($watched | Group-Object Length | Where-Object Count -gt 1)) {
            $byHash = @{}
            foreach ($file in $group.Group) {
                try { $hash = [FileTools]::SampleHash($file.FullName) } catch { continue }
                if (-not $byHash[$hash]) { $byHash[$hash] = New-Object Collections.Generic.List[IO.FileInfo] }
                $byHash[$hash].Add($file)
            }
            foreach ($same in $byHash.Values) {
                if ($same.Count -lt 2) { continue }
                # Se conserva el más antiguo: suele ser el original.
                $ordered = @($same | Sort-Object CreationTime)
                $keep = $ordered[0]
                foreach ($copy in $ordered[1..($ordered.Count - 1)]) {
                    & $add (New-Suggestion 'duplicados' $copy.Name @($copy.FullName) $copy.Length $copy.LastWriteTime "Copia idéntica de $($keep.FullName)" 82 $learning)
                    $list[$list.Count - 1] | Add-Member NoteProperty Original $keep.FullName
                }
            }
        }
    }

    # Lo que rechazaste dos veces no se vuelve a sugerir.
    $visible = @($list | Where-Object { [int]$learning.Rechazos[$_.Id] -lt 2 })
    return @($visible | Sort-Object Puntaje, Bytes -Descending)
}

# ---------------------------------------------------------------- Aprendizaje

function Get-Learning {
    $data = Read-Json $learningFile @{}
    if ($data.Rechazos -isnot [hashtable]) { $data.Rechazos = @{} }
    if ($data.Aceptaciones -isnot [hashtable]) { $data.Aceptaciones = @{} }
    if ($data.Promociones -isnot [hashtable]) { $data.Promociones = @{} }
    return $data
}

function Register-Decision($suggestions, [bool]$accepted) {
    $learning = Get-Learning
    foreach ($item in $suggestions) {
        if ($accepted) { $learning.Aceptaciones[$item.Categoria] = 1 + [int]$learning.Aceptaciones[$item.Categoria] }
        else { $learning.Rechazos[$item.Id] = 1 + [int]$learning.Rechazos[$item.Id] }
    }
    Write-Json $learningFile $learning
}

# Categoría sugerida que ya aceptaste tantas veces que conviene volverla automática.
function Get-PromotionOffer($settings) {
    $learning = Get-Learning
    foreach ($category in $learning.Aceptaciones.Keys) {
        if ([int]$learning.Aceptaciones[$category] -lt 3) { continue }
        if ($learning.Promociones[$category]) { continue }
        if (-not $Categories.Contains($category)) { continue }
        if ((Get-CategoryLevel $settings $category) -ne 'Sugerido') { continue }
        return $category
    }
    return $null
}

function Set-PromotionAnswered($category) {
    $learning = Get-Learning
    $learning.Promociones[$category] = (Get-Date).ToString('o')
    Write-Json $learningFile $learning
}

function Reset-Learning { if ([IO.File]::Exists($learningFile)) { [IO.File]::Delete($learningFile) } }

# ---------------------------------------------------------------- Cuarentena

function Get-Quarantine { @(Read-Json $quarantineFile @()) | Where-Object { $_ } }

function Save-Quarantine($items) { Write-Json $quarantineFile @($items) }

function Get-QuarantineRoot($path) {
    $root = [IO.Path]::GetPathRoot($path)
    if ($root -eq $systemRoot) { return (Join-Path $dataFolder 'Cuarentena') }
    $folder = Join-Path $root 'LimpiadorIA.Cuarentena'
    if (-not [IO.Directory]::Exists($folder)) {
        $info = [IO.Directory]::CreateDirectory($folder)
        $info.Attributes = $info.Attributes -bor [IO.FileAttributes]::Hidden
    }
    return $folder
}

# Mueve las rutas de una sugerencia a la cuarentena. En la misma unidad es un simple cambio de nombre.
function Move-ToQuarantine($suggestion, $settings, [string]$origin = 'Manual') {
    if (-not $settings) { $settings = Get-Settings }
    foreach ($path in $suggestion.Rutas) {
        if (-not (Test-SafePath $path)) { throw "Ruta no permitida: $path" }
        if (Test-Excluded $settings $path) { throw "Ruta excluida: $path" }
    }
    if ($suggestion.Original -and -not [IO.File]::Exists($suggestion.Original)) { throw 'El original del duplicado ya no existe.' }
    if ($suggestion.Original -and -not [FileTools]::SameContent($suggestion.Original, $suggestion.Rutas[0])) { throw 'El archivo ya no es idéntico al original.' }

    $id = (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0, 6)
    $elements = @()
    $moved = 0L
    $recycled = $false
    try {
        $index = 0
        foreach ($path in $suggestion.Rutas) {
            $index++
            $isFile = [IO.File]::Exists($path)
            if (-not $isFile -and -not [IO.Directory]::Exists($path)) { continue }
            $size = [FileTools]::Measure($path, 0).Bytes
            try {
                $folder = Join-Path (Get-QuarantineRoot $path) "$id\$index"
                [void][IO.Directory]::CreateDirectory($folder)
                $target = Join-Path $folder ([IO.Path]::GetFileName($path))
                if ($isFile) { [IO.File]::Move($path, $target) } else { [IO.Directory]::Move($path, $target) }
                $elements += @{ Original = $path; Guardado = $target }
            } catch [UnauthorizedAccessException] {
                # Sin permiso para crear la cuarentena en esa unidad: se usa la Papelera.
                [DriveRecycleBin]::Recycle([IntPtr]::Zero, $path)
                $elements += @{ Original = $path; Guardado = $null }
                $recycled = $true
            }
            $moved += $size
        }
    } catch {
        # Si algo falla a mitad, se devuelve lo que ya se movió.
        foreach ($element in $elements) {
            if (-not $element.Guardado) { continue }
            try {
                if ([IO.File]::Exists($element.Guardado)) { [IO.File]::Move($element.Guardado, $element.Original) }
                else { [IO.Directory]::Move($element.Guardado, $element.Original) }
            } catch { }
        }
        throw
    }
    $item = @{
        Id = $id; Nombre = $suggestion.Nombre; Motivo = $suggestion.Motivo; Categoria = $suggestion.Categoria
        Bytes = $moved; Fecha = (Get-Date).ToString('o')
        Vence = (Get-Date).AddDays([int]$settings.DiasCuarentena).ToString('o')
        Elementos = $elements; Papelera = $recycled
    }
    if (-not $recycled -or @($elements | Where-Object { $_.Guardado }).Count) {
        $all = @(Get-Quarantine) + $item
        Save-Quarantine $all
    }
    Write-CleanupLog "Cuarentena ($origin)" $suggestion.Nombre $moved ($suggestion.Rutas -join '; ')
    Add-FreedRecord $moved "Cuarentena ($origin)"
    return $item
}

function Restore-Quarantine($id) {
    $items = @(Get-Quarantine)
    $item = $items | Where-Object { $_.Id -eq $id } | Select-Object -First 1
    if (-not $item) { throw 'Ese elemento ya no está en la cuarentena.' }
    foreach ($element in $item.Elementos) {
        if (-not $element.Guardado) { continue }
        if ([IO.File]::Exists($element.Original) -or [IO.Directory]::Exists($element.Original)) {
            throw "Ya existe algo en $($element.Original). Movelo o renombralo antes de restaurar."
        }
    }
    foreach ($element in $item.Elementos) {
        if (-not $element.Guardado) { continue }
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($element.Original))
        if ([IO.File]::Exists($element.Guardado)) { [IO.File]::Move($element.Guardado, $element.Original) }
        elseif ([IO.Directory]::Exists($element.Guardado)) { [IO.Directory]::Move($element.Guardado, $element.Original) }
    }
    Remove-QuarantineFolder $item
    Save-Quarantine @($items | Where-Object { $_.Id -ne $id })
    Write-CleanupLog 'Restaurado' $item.Nombre $item.Bytes ''
    Add-FreedRecord (-[long]$item.Bytes) 'Restaurado'
}

function Remove-QuarantineFolder($item) {
    foreach ($element in $item.Elementos) {
        if (-not $element.Guardado) { continue }
        $folder = [IO.Path]::GetDirectoryName([IO.Path]::GetDirectoryName($element.Guardado))
        if ([IO.Path]::GetFileName($folder) -eq $item.Id -and [IO.Directory]::Exists($folder)) {
            [IO.Directory]::Delete($folder, $true)
        }
    }
}

function Remove-Quarantine($id) {
    $items = @(Get-Quarantine)
    $item = $items | Where-Object { $_.Id -eq $id } | Select-Object -First 1
    if (-not $item) { return }
    Remove-QuarantineFolder $item
    Save-Quarantine @($items | Where-Object { $_.Id -ne $id })
    Write-CleanupLog 'Eliminado de la cuarentena' $item.Nombre $item.Bytes ''
}

function Remove-ExpiredQuarantine {
    $count = 0
    foreach ($item in @(Get-Quarantine)) {
        if ([DateTime]::Parse($item.Vence) -lt (Get-Date)) {
            try { Remove-Quarantine $item.Id; $count++ } catch { }
        }
    }
    return $count
}

# ---------------------------------------------------------------- Historial y pronóstico

function Get-History {
    $data = Read-Json $historyFile @{}
    if (-not $data.Muestras) { $data.Muestras = @() }
    if (-not $data.Liberado) { $data.Liberado = @() }
    $data.Muestras = @($data.Muestras); $data.Liberado = @($data.Liberado)
    return $data
}

function Add-FreedRecord([long]$bytes, $origin) {
    try {
        $history = Get-History
        $history.Liberado = @($history.Liberado | Where-Object { [DateTime]::Parse($_.Fecha) -gt (Get-Date).AddDays(-400) }) +
            @{ Fecha = (Get-Date).ToString('o'); Bytes = $bytes; Origen = $origin }
        Write-Json $historyFile $history
    } catch { }
}

# Guarda el espacio libre de cada unidad, como mucho una vez por hora.
function Add-FreeSpaceSample {
    $history = Get-History
    $last = $history.Muestras | Select-Object -Last 1
    if ($last -and ((Get-Date) - [DateTime]::Parse($last.Fecha)).TotalMinutes -lt 55) { return }
    $drives = @{}
    foreach ($drive in [IO.DriveInfo]::GetDrives()) {
        if ($drive.IsReady -and $drive.DriveType -eq 'Fixed') { $drives[$drive.Name] = $drive.AvailableFreeSpace }
    }
    $history.Muestras = @($history.Muestras | Where-Object { [DateTime]::Parse($_.Fecha) -gt (Get-Date).AddDays(-90) }) +
        @{ Fecha = (Get-Date).ToString('o'); Libre = $drives }
    Write-Json $historyFile $history
}

# Regresión lineal del espacio libre de los últimos 30 días.
function Get-Forecast($drive) {
    if (-not $drive) { $drive = $systemRoot }
    $points = @(foreach ($sample in (Get-History).Muestras) {
        $date = [DateTime]::Parse($sample.Fecha)
        if ($date -lt (Get-Date).AddDays(-30)) { continue }
        $free = $sample.Libre[$drive]
        if ($null -ne $free) { ,@(($date - [DateTime]::Today).TotalDays, [double]$free) }
    })
    if ($points.Count -lt 6) { return $null }
    $span = $points[-1][0] - $points[0][0]
    if ($span -lt 2) { return $null }
    $n = $points.Count; $sx = 0.0; $sy = 0.0; $sxx = 0.0; $sxy = 0.0
    foreach ($p in $points) { $sx += $p[0]; $sy += $p[1]; $sxx += $p[0] * $p[0]; $sxy += $p[0] * $p[1] }
    $den = $n * $sxx - $sx * $sx
    if ($den -eq 0) { return $null }
    $slope = ($n * $sxy - $sx * $sy) / $den
    $free = (New-Object IO.DriveInfo($drive)).AvailableFreeSpace
    $days = if ($slope -lt -1MB) { [int]($free / -$slope) } else { $null }
    return [pscustomobject]@{ BytesPorDia = [long]$slope; DiasHastaLleno = $days; Muestras = $n }
}

function Get-FreedThisMonth {
    $start = Get-Date -Day 1 -Hour 0 -Minute 0 -Second 0
    $sum = 0L
    foreach ($record in (Get-History).Liberado) {
        if ([DateTime]::Parse($record.Fecha) -ge $start) { $sum += [long]$record.Bytes }
    }
    return [Math]::Max([long]0, [long]$sum)
}

# ---------------------------------------------------------------- Limpieza automática

function Test-CleanupDue($settings) {
    if (-not $settings.AutoLimpieza) { return $false }
    $free = (New-Object IO.DriveInfo($systemRoot)).AvailableFreeSpace
    if ($free -lt [long]$settings.UmbralGB * 1GB) { return $true }
    if (-not $settings.UltimaAutoLimpieza) { return $true }
    return ((Get-Date) - [DateTime]::Parse($settings.UltimaAutoLimpieza)).TotalDays -ge 7
}

# Hace sola todo lo que está en nivel Automático. Nada de lo que hace es irreversible salvo las cachés,
# que las apps vuelven a generar.
function Invoke-AutoCleanup($progress, [string]$origin = 'Automática') {
    $settings = Get-Settings
    $summary = [pscustomobject]@{ Caches = 0L; Papelera = 0L; Cuarentena = 0L; Vencidos = 0; Omitidas = @(); Movidos = 0 }

    $catalog = @(Get-CacheCatalog $settings | Where-Object { (Get-CategoryLevel $settings $_.Categoria) -eq 'Automatico' })
    if ($catalog.Count) {
        $rows = @(Measure-Catalog $catalog $progress | Where-Object { $_.Bytes -gt 0 })
        $results = Invoke-CacheClean $rows $progress $origin
        $summary.Caches = [long](($results | Measure-Object Bytes -Sum).Sum)
        $summary.Omitidas = @($results | Where-Object Omitida | ForEach-Object Nombre)
    }

    if ([int]$settings.DiasPapelera -gt 0) {
        if ($progress) { $progress.Texto = 'Vaciando lo viejo de la Papelera…' }
        foreach ($root in $driveRoots) {
            try {
                $purged = [DriveRecycleBin]::PurgeOlderThan($root, [int]$settings.DiasPapelera)
                if ($purged.Items) {
                    $summary.Papelera += $purged.Bytes
                    Write-CleanupLog "Papelera ($origin)" $root $purged.Bytes "$($purged.Items) elementos de más de $($settings.DiasPapelera) días"
                }
            } catch { }
        }
        if ($summary.Papelera) { Add-FreedRecord $summary.Papelera "Papelera ($origin)" }
    }

    $summary.Vencidos = Remove-ExpiredQuarantine

    $autoSuggestions = @($Categories.Keys | Where-Object {
        $Categories[$_].Tipo -eq 'sugerencia' -and (Get-CategoryLevel $settings $_) -eq 'Automatico'
    })
    if ($autoSuggestions.Count) {
        foreach ($item in @(Get-Suggestions $settings $progress)) {
            if ($item.Categoria -notin $autoSuggestions -or $item.Confianza -ne 'Alta') { continue }
            try {
                $moved = Move-ToQuarantine $item $settings $origin
                $summary.Cuarentena += [long]$moved.Bytes
                $summary.Movidos++
            } catch { }
        }
    }

    $settings.UltimaAutoLimpieza = (Get-Date).ToString('o')
    Save-Settings $settings
    try { Add-FreeSpaceSample } catch { }
    return $summary
}

# ---------------------------------------------------------------- Formato

function Format-Size([long]$bytes) {
    $negative = $bytes -lt 0
    $value = [double][Math]::Abs($bytes)
    $units = 'B','KB','MB','GB','TB'
    $unit = 0
    while ($value -ge 1024 -and $unit -lt $units.Count - 1) { $value /= 1024; $unit++ }
    $text = if ($unit -eq 0) { '{0:N0} {1}' -f $value, $units[$unit] } elseif ($value -ge 100) { '{0:N0} {1}' -f $value, $units[$unit] } else { '{0:N1} {1}' -f $value, $units[$unit] }
    if ($negative) { "-$text" } else { $text }
}

function Format-Age($date) {
    if (-not $date) { return '—' }
    $days = [int]((Get-Date) - [DateTime]$date).TotalDays
    if ($days -le 0) { 'hoy' } elseif ($days -eq 1) { 'ayer' } elseif ($days -lt 60) { "hace $days días" }
    elseif ($days -lt 730) { "hace $([int]($days / 30)) meses" } else { "hace $([int]($days / 365)) años" }
}
