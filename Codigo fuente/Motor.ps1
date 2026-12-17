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
# La IA local es opcional: vive en su propia carpeta y se instala o desinstala desde Ajustes.
$aiFolder = Join-Path $dataFolder 'ia'
$aiModelFile = Join-Path $aiFolder 'modelo.json'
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
    # SoloPreguntar: nunca pasa a Automático, ni siquiera importando ajustes.
    'windows'      = @{ Nombre = 'Windows (pide permiso)';     Tipo = 'cache';     Nivel = 'Sugerido'; SoloPreguntar = $true }
    'modelos'      = @{ Nombre = 'Modelos de IA sin usar';     Tipo = 'sugerencia'; Nivel = 'Sugerido' }
    'duplicados'   = @{ Nombre = 'Archivos duplicados';        Tipo = 'sugerencia'; Nivel = 'Sugerido' }
    # A pedido, con un botón: nunca entra en la limpieza automática ni tiene nivel propio.
    'parecidas'    = @{ Nombre = 'Fotos parecidas';            Tipo = 'sugerencia'; Nivel = 'Sugerido'; APedido = $true }
    'modelos-dup'  = @{ Nombre = 'Modelos repetidos';          Tipo = 'sugerencia'; Nivel = 'Sugerido' }
    'entornos'     = @{ Nombre = 'Entornos de Python sin usar'; Tipo = 'sugerencia'; Nivel = 'Sugerido' }
    'emuladores'   = @{ Nombre = 'Android y Gradle sin usar';  Tipo = 'sugerencia'; Nivel = 'Sugerido'; SoloPreguntar = $true }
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
    # La carpeta puede haber desaparecido con la app abierta (por ejemplo, al desinstalar).
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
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
        ActualizarSolo = $true
        UltimaBusquedaActualizacion = $null
        ActualizacionFallida = $null
        InstalacionesIA = $null
        AtajoGlobal = $true
        Administrador = $false
        NoMolestar = $true
        UltimoResumenMensual = $null
        AppsIgnoradas = @()
        VistaAplicaciones = 'Lista'
        OrdenAplicaciones = 'Uso'
        UltimaVersionVista = $null
    }
    $saved = Read-Json $settingsFile @{}
    foreach ($key in @($saved.Keys)) { $defaults[$key] = $saved[$key] }
    if ($defaults.Niveles -isnot [hashtable]) { $defaults.Niveles = @{} }
    $defaults.Exclusiones = @($defaults.Exclusiones | Where-Object { $_ })
    $defaults.CarpetasVigiladas = @($defaults.CarpetasVigiladas | Where-Object { $_ })
    if ($defaults.VistaAplicaciones -notin 'Lista', 'Cuadricula', 'Iconos') { $defaults.VistaAplicaciones = 'Lista' }
    if ($defaults.OrdenAplicaciones -notin 'Uso', 'Nombre', 'Tamaño', 'Último uso', 'Instalada') { $defaults.OrdenAplicaciones = 'Uso' }
    $defaults.AppsIgnoradas = @($defaults.AppsIgnoradas | Where-Object { $_ })
    return $defaults
}

function Save-Settings($settings) { Write-Json $settingsFile $settings }

function Get-CategoryLevel($settings, $category) {
    $level = $settings.Niveles[$category]
    if ($level -eq 'Automatico' -and $Categories[$category].SoloPreguntar) { return 'Sugerido' }
    if ($level -and $LevelNames.Contains($level)) { return $level }
    return $Categories[$category].Nivel
}

# ---------------------------------------------------------------- Seguridad

$driveRoots = @([IO.DriveInfo]::GetDrives() | Where-Object {
    $_.IsReady -and $_.DriveType -in 'Fixed','Removable'
} | Select-Object -ExpandProperty Name)

function Test-SafePath($path) {
    if (-not $path) { return $false }
    try {
        # Solo rutas completas; con GetFullPath, «C:\Temp\..\Windows» se compara como «C:\Windows».
        if (-not [IO.Path]::IsPathRooted($path) -or $path.StartsWith('\\')) { return $false }
        $path = [IO.Path]::GetFullPath($path)
    } catch { return $false }
    $root = [IO.Path]::GetPathRoot($path)
    if ($root -notin $driveRoots) { return $false }
    if ($path.TrimEnd('\') -eq $root.TrimEnd('\')) { return $false }
    if (($path.TrimEnd('\') + '\').StartsWith($windowsPrefix, [StringComparison]::OrdinalIgnoreCase)) { return $false }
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

# ComfyUI puede estar a mitad de una imagen, y los servicios de juegos son de Windows: esos no se cierran nunca.
$neverClose = '^python', '^(gamingservices|xboxpcapp)'

function Test-Closable($entry) { [bool]$entry.Proceso -and $entry.Proceso -notin $neverClose }

# Procesos de la app que se pueden cerrar. $null si hay alguno que no es del usuario, es de administrador o no es seguro que sea de ella.
function Get-AppProcesses($entry) {
    if (-not (Test-Closable $entry)) { return $null }
    $session = [Diagnostics.Process]::GetCurrentProcess().SessionId
    $found = New-Object Collections.Generic.List[object]
    foreach ($process in Get-CimInstance Win32_Process -Property ProcessId, ParentProcessId, Name, ExecutablePath, CommandLine, SessionId) {
        if (($process.Name -replace '\.exe$', '').ToLowerInvariant() -notmatch $entry.Proceso) { continue }
        if ($process.ProcessId -eq $PID -or $process.SessionId -ne $session -or -not $process.ExecutablePath) { return $null }
        if ($process.ExecutablePath.StartsWith($windowsPrefix, [StringComparison]::OrdinalIgnoreCase)) { return $null }
        if ($entry.Clave -and -not ($process.ExecutablePath.ToLowerInvariant() -replace '[^a-z0-9]', '').Contains($entry.Clave)) { return $null }
        $found.Add($process)
    }
    return ,$found.ToArray()
}

function Get-AliveProcesses($processes) {
    @(foreach ($process in $processes) {
        try {
            $live = [Diagnostics.Process]::GetProcessById([int]$process.ProcessId)
            # Windows reutiliza los números: tiene que ser el mismo programa.
            if (-not $live.HasExited -and $live.ProcessName -eq ($process.Name -replace '\.exe$', '')) { [int]$process.ProcessId }
            $live.Dispose()
        } catch { }
    })
}

# Con qué argumentos se vuelve a abrir. $visible: tenía una ventana a la vista.
function Get-ReopenArguments([string]$commandLine, [bool]$visible, [bool]$chromium) {
    $arguments = ($commandLine -replace '^\s*("[^"]*"|\S+)\s*', '').Trim()
    if ($chromium) {
        # Se conservan las opciones (por ejemplo, el perfil) y no la página con la que se abrió.
        $kept = @([regex]::Matches($arguments, '(?:^|\s)(--(?!single-argument|restore-last-session|no-startup-window)[^\s"=]+(?:=(?:"[^"]*"|\S+))?|"--[^"]+")') | ForEach-Object { $_.Groups[1].Value })
        if ($visible) { $kept += '--restore-last-session' } else { $kept += '--no-startup-window' }
        return ($kept -join ' ')
    }
    # Arrancó escondida con Windows pero la estabas usando: vuelve con su ventana.
    if ($visible -and $arguments -match 'minimi|hidden|tray|background|startup|autostart|autorun|silent') { return '' }
    return $arguments
}

# Cierra la app y devuelve lo necesario para volver a abrirla. Si no se deja, no fuerza y avisa en Motivo.
function Close-App($entry, $progress) {
    $state = [pscustomobject]@{ Nombre = $entry.Nombre; Cerrada = $false; Motivo = $null; Abrir = @(); Cierre = $null }
    $processes = Get-AppProcesses $entry
    if ($null -eq $processes) { $state.Motivo = 'no la puedo cerrar yo'; return $state }
    if (-not $processes.Count) { $state.Cerrada = $true; return $state }
    if ($progress) { $progress.Texto = "Cerrando $($entry.Nombre)…" }
    $ids = @($processes | ForEach-Object { [int]$_.ProcessId })
    $visible = @([AppCloser]::WithWindows([int[]]$ids, $true))
    $mains = @($processes | Where-Object { [int]$_.ParentProcessId -notin $ids })
    $state.Abrir = @($mains | Group-Object ExecutablePath | ForEach-Object {
        $first = $_.Group[0]
        $chromium = [IO.Path]::GetFileName($first.ExecutablePath) -in 'chrome.exe', 'msedge.exe', 'brave.exe', 'vivaldi.exe', 'opera.exe'
        [pscustomobject]@{
            Ruta = $first.ExecutablePath; Tienda = [AppCloser]::StoreId([int]$first.ProcessId)
            Argumentos = (Get-ReopenArguments $first.CommandLine ($visible.Count -gt 0) $chromium)
        }
    })
    $targets = @(@($mains | ForEach-Object { [int]$_.ProcessId }) + @([AppCloser]::WithWindows([int[]]$ids, $false)) | Select-Object -Unique)
    $state.Cierre = New-Object AppCloser
    [void]$state.Cierre.Close([int[]]$targets)
    for ($wait = 0; $wait -lt 20 -and @(Get-AliveProcesses $processes).Count; $wait++) { Start-Sleep -Milliseconds 250 }
    $alive = @(Get-AliveProcesses $processes)
    if ($alive.Count) {
        if (@([AppCloser]::WithWindows([int[]]$alive, $true)).Count) { $state.Motivo = 'no se quiso cerrar (puede tener algo sin guardar)'; return $state }
        # Quedó solo en la bandeja, sin ninguna ventana: no hay nada sin guardar a la vista.
        foreach ($id in $alive) { try { Stop-Process -Id $id -Force -ErrorAction Stop } catch { } }
        for ($wait = 0; $wait -lt 20 -and @(Get-AliveProcesses $processes).Count; $wait++) { Start-Sleep -Milliseconds 250 }
        if (@(Get-AliveProcesses $processes).Count) { $state.Motivo = 'no se quiso cerrar'; return $state }
    }
    $state.Cerrada = $true
    return $state
}

function Test-ExeRunning([string]$path) {
    $name = [IO.Path]::GetFileNameWithoutExtension($path)
    foreach ($process in [Diagnostics.Process]::GetProcessesByName($name)) {
        try { if ($process.MainModule.FileName -eq $path) { return $true } } catch { } finally { $process.Dispose() }
    }
    return $false
}

# Devuelve los nombres de lo que no se pudo volver a abrir.
function Open-App($state, $progress) {
    $failed = @()
    try {
        if (-not $state.Abrir.Count) { return $failed }
        if ($progress) { $progress.Texto = "Volviendo a abrir $($state.Nombre)…" }
        # Primero Windows: los navegadores le dejan dicho cómo recuperar sus ventanas.
        # Con permisos de administrador no: las apps los heredarían.
        if ($state.Cierre -and -not (Test-Elevated)) { [void]$state.Cierre.Restart(); Start-Sleep -Milliseconds 500 }
        foreach ($item in $state.Abrir) {
            if (Test-ExeRunning $item.Ruta) { continue }
            try {
                if ($item.Tienda) { Start-AsUser "$env:SystemRoot\explorer.exe" "shell:AppsFolder\$($item.Tienda)" }
                else { Start-AsUser $item.Ruta $item.Argumentos ([IO.Path]::GetDirectoryName($item.Ruta)) }
            } catch { $failed += $state.Nombre }
        }
    } finally { if ($state.Cierre) { $state.Cierre.Dispose(); $state.Cierre = $null } }
    return @($failed | Select-Object -Unique)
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
            Rutas = New-Object Collections.Generic.List[string]; EdadDias = $age; Excluir = @(); Clave = $null
            # Reposo > 0: se limpia por bloques que nadie toca hace esos días. Contenedores: carpetas que agrupan bloques.
            Reposo = 0; Contenedores = @(); Admin = $null
        }
    }
    $entry = $table[$id]
    if ([IO.Directory]::Exists($path) -and -not $entry.Rutas.Contains($path)) { $entry.Rutas.Add($path) }
}

# Carpetas que nunca se recorren al buscar instalaciones o entornos.
$searchSkip = 'Windows','Program Files','Program Files (x86)','ProgramData','$RECYCLE.BIN','System Volume Information',
    'Recovery','PerfLogs','AppData','node_modules','.git','site-packages','LimpiadorIA.Cuarentena','steamapps',
    'WindowsApps','.cache','__pycache__','Lib','include','Scripts'

# ComfyUI y Stable Diffusion WebUI pueden estar en cualquier unidad: se buscan una vez por semana.
function Get-AIInstalls($settings, [bool]$refresh = $false) {
    if (-not $settings) { $settings = Get-Settings }
    $saved = $settings.InstalacionesIA
    if (-not $refresh -and $saved -and $saved.Fecha -and ((Get-Date) - [DateTime]::Parse($saved.Fecha)).TotalDays -lt 7) {
        return @($saved.Lista | Where-Object { $_ -and [IO.Directory]::Exists($_.Ruta) } | ForEach-Object { [pscustomobject]$_ })
    }
    $found = New-Object Collections.Generic.List[object]
    $places = @($driveRoots | ForEach-Object { ,@($_, 4) }) + ,@($userProfile, 4)
    foreach ($place in $places) {
        foreach ($hit in [FileTools]::FindAIInstalls($place[0], $place[1], [string[]]$searchSkip)) {
            $kind, $path = $hit -split '\|', 2
            if (@($found | Where-Object { $_.Ruta -eq $path }).Count) { continue }
            $found.Add([pscustomobject]@{ Tipo = $kind; Ruta = $path })
        }
    }
    try {
        $fresh = Get-Settings
        $fresh.InstalacionesIA = @{ Fecha = (Get-Date).ToString('o'); Lista = @($found | ForEach-Object { @{ Tipo = $_.Tipo; Ruta = $_.Ruta } }) }
        Save-Settings $fresh
    } catch { }
    return $found.ToArray()
}

function Get-AIInstallName($install) {
    $leaf = Split-Path $install.Ruta -Leaf
    $parent = Split-Path (Split-Path $install.Ruta) -Leaf
    $label = if ($install.Tipo -eq 'comfyui') { 'ComfyUI' } else { 'SD WebUI' }
    # «ComfyUI_windows_portable\ComfyUI» se ve mejor con el nombre de la carpeta de arriba.
    if ($leaf -match '^(ComfyUI|stable-diffusion-webui.*|webui)$' -and $parent) { return "$label ($parent)" }
    return "$label ($leaf)"
}

function Get-CacheCatalog($settings) {
    if (-not $settings) { $settings = Get-Settings }
    $table = [ordered]@{}

    # Apps de IA locales: archivos temporales de ComfyUI y kernels que CUDA, Triton y PyTorch compilan y vuelven a compilar.
    foreach ($install in @(Get-AIInstalls $settings)) {
        if ($install.Tipo -eq 'comfyui') {
            $id = 'ia:comfyui:' + $install.Ruta.ToLowerInvariant()
            Add-CatalogPath $table $id "$(Get-AIInstallName $install) · temporales" 'apps-ia' '^python' (Join-Path $install.Ruta 'temp') 0
        }
    }
    Add-CatalogPath $table 'ia:cuda' 'CUDA · kernels compilados' 'apps-ia' $null "$roamingAppData\NVIDIA\ComputeCache" 7
    Add-CatalogPath $table 'ia:triton' 'Triton · kernels' 'apps-ia' '^python' "$userProfile\.triton\cache" 14
    Add-CatalogPath $table 'ia:torch' 'PyTorch · kernels' 'apps-ia' '^python' "$userProfile\.cache\torch\kernels" 14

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
            # ScriptCache no: ahí están las extensiones, y borrarlo las deja sin andar.
            foreach ($name in @($cacheNames) + 'Service Worker\CacheStorage') {
                Add-CatalogPath $table "app:$($browser.ToLowerInvariant())" $browser 'navegadores' $browsers[$browser][1] (Join-Path $profile $name) 0
            }
        }
        foreach ($name in 'GrShaderCache','ShaderCache','GraphiteDawnCache','component_crx_cache','extensions_crx_cache','BrowserMetrics','Crashpad\reports') {
            Add-CatalogPath $table "app:$($browser.ToLowerInvariant())" $browser 'navegadores' $browsers[$browser][1] (Join-Path $base $name) 0
        }
    }
    foreach ($profile in Get-ChildFolders "$localAppData\Mozilla\Firefox\Profiles") {
        Add-CatalogPath $table 'app:firefox' 'Firefox' 'navegadores' '^firefox$' (Join-Path $profile 'cache2') 0
        Add-CatalogPath $table 'app:firefox' 'Firefox' 'navegadores' '^firefox$' (Join-Path $profile 'startupCache') 0
    }

    # Apps Electron, CEF y WebView2: se detectan por estructura, no por una lista fija.
    $skip = @($cacheNames) + 'Packages','Temp','Google','BraveSoftware','Mozilla','Vivaldi','Opera Software','Programs','torch_extensions',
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
            # El proceso se adivinó por las primeras letras: para cerrarlo, su ruta tiene que tener el nombre entero.
            if (-not $known -and $table.Contains($id)) { $table[$id].Clave = $key }
            foreach ($log in 'logs', 'Crashpad\reports') { Add-CatalogPath $table 'apps:registros' 'Registros viejos de programas' 'apps' $null (Join-Path $profile $log) 14 }
        }
    }

    # Registros de más de dos semanas: los programas los escriben y no los vuelven a leer.
    $logs = @("$localAppData\Claude\logs", "$localAppData\Google\DriveFS\Logs")
    $steam = try { [string](Get-ItemProperty -LiteralPath 'HKCU:\Software\Valve\Steam' -ErrorAction Stop).SteamPath } catch { '' }
    if ($steam) {
        $steam = [IO.Path]::GetFullPath($steam)
        $logs += "$steam\logs", "$steam\dumps"
        Add-CatalogPath $table 'app:steam' 'Steam' 'apps' '^steam' "$steam\appcache\httpcache" 0
    }
    foreach ($path in $logs) { Add-CatalogPath $table 'apps:registros' 'Registros viejos de programas' 'apps' $null $path 14 }

    # Instaladores que NVIDIA App ya usó: controlador y app. Si hacen falta, los vuelve a bajar.
    $ota = "$env:ProgramData\NVIDIA Corporation\NVIDIA App\UpdateFramework\ota-artifacts"
    Add-CatalogPath $table 'apps:nvidia-descargas' 'NVIDIA App · descargas viejas' 'apps' $null $ota 0
    $table['apps:nvidia-descargas'].Reposo = 3
    $table['apps:nvidia-descargas'].Contenedores = @(foreach ($channel in Get-ChildFolders $ota) { $channel; "$channel\post-processing" })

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
    # Lo que nadie toca hace 2 días se va entero; en lo que sigue en uso, solo los archivos de más de 7.
    $table['tmp:usuario'].Reposo = 2
    # Claude guarda cada sesión en su carpeta: se mira una por una, porque la de arriba siempre está en uso.
    $table['tmp:usuario'].Contenedores = @("$temp\claude") + @(Get-ChildFolders "$temp\claude")

    foreach ($entry in @($table.Values)) {
        $paths = @($entry.Rutas | Where-Object { (Test-SafePath $_) -and -not (Test-Excluded $settings $_) })
        $entry.Rutas.Clear()
        foreach ($path in $paths) { $entry.Rutas.Add($path) }
        # Lo que está en «Nunca tocar» también se respeta si cae adentro de una caché.
        $entry.Excluir = @(@($entry.Excluir) + @($settings.Exclusiones | ForEach-Object { $_.TrimEnd('\') }) | Where-Object { $_ })
        if ($entry.Rutas.Count -eq 0) { $table.Remove($entry.Id) }
    }
    return @($table.Values) + @(Get-WindowsCatalog)
}

# ---------------------------------------------------------------- Windows, con permiso de administrador

# Las dos funciones que siguen corren también como administrador: no dependen de nada más que de sí mismas.

# Registros y volcados que Windows ya cerró. No incluye Windows\Temp: ahí escribe cualquiera.
function Get-WindowsLeftFiles([string]$windows, [string]$part) {
    $old = (Get-Date).AddDays(-1)
    $places = @(,@('SoftwareDistribution\Download', '*', $true))
    if ($part -ne 'descargas') { $places = @(@('Logs\CBS', 'CbsPersist_*', $false), @('Minidump', '*.dmp', $false), @('LiveKernelReports', '*.dmp', $true), @('', 'MEMORY.DMP', $false)) }
    foreach ($place in $places) {
        $pending = New-Object Collections.Generic.Stack[string]
        $pending.Push($(if ($place[0]) { [IO.Path]::Combine($windows, $place[0]) } else { $windows }))
        while ($pending.Count) {
            $folder = New-Object IO.DirectoryInfo($pending.Pop())
            try {
                if (-not $folder.Exists -or ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint)) { continue }
                foreach ($file in $folder.GetFiles($place[1])) { if (-not ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -and ($part -eq 'descargas' -or $file.LastWriteTime -lt $old)) { $file } }
                if ($place[2]) { foreach ($child in $folder.GetDirectories()) { $pending.Push($child.FullName) } }
            } catch { }
        }
    }
}

# Limpia las partes pedidas y devuelve cuánto liberó cada una.
function Clear-WindowsPart([string]$windows, [string]$part, [bool]$real) {
    $result = @{ Parte = $part; Bytes = 0L; Archivos = 0; Fallidos = 0; Motivo = '' }
    if ($real -and $part -ne 'registros') {
        $component = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion'
        if ((Test-Path "$component\Component Based Servicing\RebootPending") -or (Test-Path "$component\WindowsUpdate\Auto Update\RebootRequired")) {
            $result.Motivo = 'hay una actualización esperando que reinicies'; return $result
        }
        $busy = try { (New-Object -ComObject Microsoft.Update.Installer).IsBusy } catch { $false }
        if ($busy) { $result.Motivo = 'Windows está instalando una actualización'; return $result }
    }
    if ($part -eq 'componentes') {
        if (-not $real) { return $result }
        $drive = New-Object IO.DriveInfo($windows.Substring(0, 1))
        $before = $drive.AvailableFreeSpace
        # Sin /ResetBase: las actualizaciones instaladas se pueden seguir desinstalando.
        $process = Start-Process -FilePath "$windows\System32\Dism.exe" -ArgumentList '/Online /Cleanup-Image /StartComponentCleanup /NoRestart /Quiet' -WindowStyle Hidden -PassThru
        $null = $process.Handle
        $process.WaitForExit()
        if ($process.ExitCode -notin 0, 3010) { $result.Motivo = "Windows no pudo (código $($process.ExitCode))" }
        $result.Bytes = [Math]::Max(0L, $drive.AvailableFreeSpace - $before)
        return $result
    }
    $service = $null
    if ($real -and $part -eq 'descargas') {
        $service = Get-Service wuauserv -ErrorAction SilentlyContinue
        if ($service -and $service.Status -eq 'Running') {
            try { Stop-Service wuauserv -Force -ErrorAction Stop } catch { $result.Motivo = 'Windows Update no se dejó detener'; return $result }
        } else { $service = $null }
    }
    try {
        foreach ($file in @(Get-WindowsLeftFiles $windows $part)) {
            $size = $file.Length
            try { $file.Attributes = 'Normal'; $file.Delete(); $result.Bytes += $size; $result.Archivos++ } catch { $result.Fallidos++ }
        }
    } finally { if ($service) { Start-Service wuauserv -ErrorAction SilentlyContinue } }
    return $result
}

$windowsParts = [ordered]@{
    descargas   = @('Actualizaciones ya descargadas', 'Lo que Windows Update bajó. Si falta algo, lo vuelve a bajar.')
    registros   = @('Registros y volcados de Windows', 'Registros cerrados de actualizaciones y copias de memoria de errores pasados.')
    componentes = @('Componentes viejos de Windows', 'Versiones reemplazadas por actualizaciones. Las quita Windows y puede tardar varios minutos.')
}

function Get-WindowsCatalog {
    $windows = $windowsPrefix.TrimEnd('\')
    foreach ($part in $windowsParts.Keys) {
        [pscustomobject]@{ Id = "win:$part"; Nombre = $windowsParts[$part][0]; Categoria = 'windows'; Proceso = $null; Rutas = @($windowsParts[$part][1])
            EdadDias = 0; Excluir = @(); Clave = $null; Reposo = 0; Contenedores = @(); Admin = $part }
    }
}

# Pide permiso una sola vez para todo lo elegido. El trabajo va entero en la línea de comandos: no hay un archivo que otro pueda cambiar.
function Invoke-WindowsCleanup([string[]]$parts, $progress) {
    $work = Join-Path $dataFolder 'windows'
    [void][IO.Directory]::CreateDirectory($work)
    $answer = Join-Path $work 'resultado.json'
    if ([IO.File]::Exists($answer)) { [IO.File]::Delete($answer) }
    $functions = @(foreach ($name in 'Get-WindowsLeftFiles', 'Clear-WindowsPart') { "function $name {$((Get-Command $name -CommandType Function).Definition)}" }) -join "`n"
    $names = @($parts | Where-Object { $windowsParts.Contains($_) } | ForEach-Object { "'$_'" }) -join ','
    $script = "`$ErrorActionPreference='Stop'`n$functions`n`$r=@(foreach(`$p in $names){try{Clear-WindowsPart $(ConvertTo-Literal $windowsPrefix.TrimEnd('\')) `$p `$true}catch{@{Parte=`$p;Bytes=0;Archivos=0;Fallidos=0;Motivo=`$_.Exception.Message}}})`n[IO.File]::WriteAllText($(ConvertTo-Literal $answer),(ConvertTo-Json @{Lista=`$r} -Depth 4),(New-Object Text.UTF8Encoding(`$false)))"
    # Sin comentarios ni sangrías: la línea de comandos de Windows tiene un máximo.
    $script = (($script -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('#') }) -join "`n")
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($script))
    if ($progress) { $progress.Texto = if ($parts -contains 'componentes') { 'Windows está quitando lo viejo. Puede tardar varios minutos…' } else { 'Limpiando lo que dejó Windows…' } }
    try {
        $process = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -Verb RunAs -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -EncodedCommand $encoded"
        $process.WaitForExit()
    } catch { return @{} }
    $read = Read-Json $answer $null
    try { [IO.File]::Delete($answer) } catch { }
    $table = @{}
    if ($read) { foreach ($item in @($read.Lista)) { $table[[string]$item.Parte] = $item } }
    else { foreach ($part in $parts) { $table[$part] = @{ Bytes = 0L; Archivos = 0; Fallidos = 0; Motivo = 'no terminó' } } }
    return $table
}

# Mide cada entrada del catálogo. $progress es un hashtable sincronizado opcional.
function Measure-Catalog($catalog, $progress) {
    $running = Get-RunningNames
    $index = 0
    foreach ($entry in $catalog) {
        $index++
        if ($progress) { $progress.Texto = "Midiendo $($entry.Nombre)…"; $progress.Hecho = $index; $progress.Total = $catalog.Count }
        $bytes = 0L; $files = 0
        if ($entry.Admin) {
            foreach ($file in @(if ($entry.Admin -ne 'componentes') { Get-WindowsLeftFiles $windowsPrefix.TrimEnd('\') $entry.Admin })) { $bytes += $file.Length; $files++ }
        } else {
            foreach ($path in $entry.Rutas) {
                $size = if ($entry.Reposo) { [FileTools]::MeasureUnits($path, $entry.Reposo, $entry.EdadDias, [string[]]@($entry.Contenedores), [string[]]@($entry.Excluir)) }
                        else { [FileTools]::Measure($path, $entry.EdadDias) }
                $bytes += $size.Bytes; $files += $size.Files
            }
        }
        [pscustomobject]@{
            Id = $entry.Id; Nombre = $entry.Nombre; Categoria = $entry.Categoria; Bytes = $bytes; Archivos = $files
            Abierta = (Test-Running $entry.Proceso $running); Entrada = $entry; SinMedir = ($entry.Admin -eq 'componentes')
        }
    }
}

# ---------------------------------------------------------------- Registro

function Write-CleanupLog($action, $source, [long]$bytes, $detail) {
    $line = '{0} | {1} | {2} | {3} bytes | {4}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz'), $action, $source, $bytes, $detail
    [void][IO.Directory]::CreateDirectory($dataFolder)
    $stream = New-Object IO.FileStream($logFile, [IO.FileMode]::Append, [IO.FileAccess]::Write, [IO.FileShare]::ReadWrite)
    $writer = New-Object IO.StreamWriter($stream, (New-Object Text.UTF8Encoding($false)))
    try { $writer.WriteLine($line) } finally { $writer.Dispose() }
}

# ---------------------------------------------------------------- Permisos de administrador

function Test-Elevated {
    return (New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# Solo si esta misma cuenta puede serlo. Con la clave de otra cuenta, la app miraría los archivos y los ajustes de esa otra.
function Test-CanElevate {
    return [bool]@([Security.Principal.WindowsIdentity]::GetCurrent().Claims | Where-Object { $_.Value -eq 'S-1-5-32-544' }).Count
}

# Sin esto, lo que crea la app con permisos no lo puede abrir la misma app sin permisos (la limpieza programada, la bandeja).
function New-SharedMutex([string]$name) {
    $rules = New-Object Security.AccessControl.MutexSecurity
    $rules.AddAccessRule((New-Object Security.AccessControl.MutexAccessRule([Security.Principal.WindowsIdentity]::GetCurrent().User, 'FullControl', 'Allow')))
    $created = $false
    return (New-Object Threading.Mutex($false, $name, [ref]$created, $rules))
}

function New-SharedEvent([string]$name) {
    $rules = New-Object Security.AccessControl.EventWaitHandleSecurity
    $rules.AddAccessRule((New-Object Security.AccessControl.EventWaitHandleAccessRule([Security.Principal.WindowsIdentity]::GetCurrent().User, 'FullControl', 'Allow')))
    $created = $false
    return (New-Object Threading.EventWaitHandle($false, [Threading.EventResetMode]::AutoReset, $name, [ref]$created, $rules))
}

# Abre algo sin heredar los permisos de administrador: se lo pide al escritorio de Windows, que corre sin ellos.
function Start-AsUser([string]$file, [string]$arguments = '', [string]$folder = '') {
    if (-not (Test-Elevated)) {
        $start = New-Object Diagnostics.ProcessStartInfo($file, $arguments)
        $start.UseShellExecute = $true
        if ($folder) { $start.WorkingDirectory = $folder }
        $opened = [Diagnostics.Process]::Start($start)
        if ($opened) { $opened.Dispose() }
        return
    }
    $windows = [Activator]::CreateInstance([Type]::GetTypeFromCLSID([guid]'9BA05972-F6A8-11CF-A442-00A0C90A8F39'))
    $handle = 0
    $desktop = $windows.FindWindowSW([ref]0, [ref]$null, 8, [ref]$handle, 1)
    # Si el escritorio no responde no se abre: peor sería abrirlo con permisos de más.
    if (-not $desktop) { throw 'No pude abrirlo sin permisos de administrador.' }
    $desktop.Document.Application.ShellExecute($file, $arguments, $folder, 'open', 1)
}

function Use-CleanupLock([scriptblock]$work) {
    $mutex = New-SharedMutex 'Local\LimpiadorIA.Limpieza'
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

# $closeApps: lo abierto se cierra, se limpia y se vuelve a abrir. Sin eso (siempre en la limpieza automática), se omite.
function Invoke-CacheClean($rows, $progress, [string]$origin = 'Manual', [bool]$closeApps = $false) {
    $running = Get-RunningNames
    $results = New-Object Collections.Generic.List[object]
    $admin = @{}
    Use-CleanupLock {
        $index = 0
        foreach ($row in $rows) {
            $index++
            $entry = $row.Entrada
            if ($progress) { $progress.Texto = "Limpiando $($entry.Nombre)…"; $progress.Hecho = $index; $progress.Total = @($rows).Count }
            $closed = $null; $reason = 'abierta'
            $result = [pscustomobject]@{ Nombre = $entry.Nombre; Bytes = 0L; Archivos = 0; Fallidos = 0; Omitida = $false; Error = $null; Motivo = $null; Cerrada = $false; SinAbrir = $false }
            $results.Add($result)
            # Lo de Windows va al final, con un solo pedido de permiso.
            if ($entry.Admin) { $admin[$entry.Admin] = $result; continue }
            try {
                if (Test-Running $entry.Proceso $(if ($closeApps) { Get-RunningNames } else { $running })) {
                    if ($closeApps) { $closed = Close-App $entry $progress; $reason = $closed.Motivo }
                    if (-not $closed -or -not $closed.Cerrada) { $result.Omitida = $true; $result.Motivo = $reason; continue }
                    $result.Cerrada = $closed.Abrir.Count -gt 0
                    if ($progress) { $progress.Texto = "Limpiando $($entry.Nombre)…" }
                }
                foreach ($path in $entry.Rutas) {
                    if (-not (Test-SafePath $path)) { continue }
                    $done = if ($entry.Reposo) { [FileTools]::DeleteUnits($path, $entry.Reposo, $entry.EdadDias, [string[]]@($entry.Contenedores), [string[]]@($entry.Excluir)) }
                            else { [FileTools]::DeleteFiles($path, $entry.EdadDias, [string[]]@($entry.Excluir)) }
                    $result.Bytes += $done.Bytes; $result.Archivos += $done.Files; $result.Fallidos += $done.Failed
                    if (-not $result.Error) { $result.Error = $done.FirstError }
                }
                if ($result.Archivos -gt 0) { Write-CleanupLog "Caché ($origin)" $entry.Nombre $result.Bytes "$($result.Archivos) archivos$(if ($result.Cerrada) { ', cerrada y vuelta a abrir' })" }
            } finally {
                # Pase lo que pase con la limpieza, lo que cerré se vuelve a abrir.
                if ($closed) { $result.SinAbrir = @(Open-App $closed $progress).Count -gt 0 }
            }
        }
        if ($admin.Count) {
            $answers = Invoke-WindowsCleanup @($admin.Keys) $progress
            foreach ($part in @($admin.Keys)) {
                $result = $admin[$part]; $answer = $answers[$part]
                if (-not $answer) { $result.Omitida = $true; $result.Motivo = 'no diste permiso'; continue }
                $result.Bytes = [long]$answer.Bytes; $result.Archivos = [int]$answer.Archivos; $result.Fallidos = [int]$answer.Fallidos
                if ($answer.Motivo) { $result.Omitida = $true; $result.Motivo = [string]$answer.Motivo }
                if ($result.Bytes) { Write-CleanupLog "Windows ($origin)" $result.Nombre $result.Bytes "$($result.Archivos) archivos" }
            }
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
    $threshold = switch ($category) { 'instaladores' { 30 } 'emuladores' { 7 } 'duplicados' { 0 } 'parecidas' { 0 } 'modelos-dup' { 0 } 'restos' { 0 } default { $script:unusedDays } }
    $score = $base + [Math]::Min(20, [Math]::Max(0, ($days - $threshold) / 6))
    if ($bytes -ge 1GB) { $score += 5 }
    $accepted = [int]$learning.Aceptaciones[$category]
    $score += [Math]::Min(10, 3 * $accepted)
    $key = ($paths | Select-Object -First 1)
    $rejected = [int]$learning.Rechazos[$key.ToLowerInvariant()]
    $score -= 20 * $rejected
    # La IA local: con suficientes decisiones tuyas, mezcla su predicción con las reglas.
    $chance = $null
    if ($learning.Modelo -and [int]$learning.Modelo.Ejemplos -ge $script:modelMinExamples) {
        $chance = Get-ModelChance $learning.Modelo (Get-SuggestionFeatures $category $key $bytes $days)
        $score = 0.6 * $score + 40 * $chance
        $reason = "$reason · la IA estima $([int][Math]::Round(100 * $chance)) % de que lo aceptes"
    }
    $score = [Math]::Max(0, [Math]::Min(100, [int]$score))
    $confidence = if ($score -ge 75) { 'Alta' } elseif ($score -ge 50) { 'Media' } else { 'Baja' }
    [pscustomobject]@{
        Id = $key.ToLowerInvariant(); Categoria = $category; Nombre = $name; Rutas = @($paths); Bytes = $bytes
        UltimoUso = $lastUse; Dias = $days; Motivo = $reason; Puntaje = $score; Confianza = $confidence; IA = $chance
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
$mediaExtensions = '.jpg', '.jpeg', '.png', '.heic', '.webp', '.bmp', '.gif', '.tif', '.tiff', '.raw', '.cr2', '.nef', '.arw', '.dng',
    '.mp4', '.mov', '.mkv', '.avi', '.webm', '.m4v', '.wmv', '.mpg', '.mpeg', '.3gp', '.mts', '.m2ts'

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

function Test-InsideAny($path, $roots) {
    foreach ($root in $roots) {
        if ($path.StartsWith($root.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    return $false
}

# Entornos virtuales de Python que no se usan hace mucho. Los de ComfyUI o WebUI no se tocan.
function Get-VirtualEnvSuggestions($settings, $learning, [int]$minDays, $installs) {
    $installRoots = @($installs | ForEach-Object Ruta)
    $seen = @{}
    $places = @($settings.CarpetasVigiladas | ForEach-Object { ,@($_, 5) }) + ,@($userProfile, 4)
    foreach ($place in $places) {
        if (-not [IO.Directory]::Exists($place[0])) { continue }
        foreach ($hit in [FileTools]::FindVirtualEnvs($place[0], $place[1], [string[]]$searchSkip)) {
            $path = ($hit -split '\|', 2)[1]
            if ($seen[$path.ToLowerInvariant()]) { continue }
            $seen[$path.ToLowerInvariant()] = $true
            if ((Test-InsideAny $path $installRoots) -or -not (Test-SafePath $path) -or (Test-Excluded $settings $path)) { continue }
            $use = Get-LastUse $path
            $days = [int]((Get-Date) - $use.Ultimo).TotalDays
            if ($use.Bytes -lt 50MB -or $days -lt $minDays) { continue }
            $project = [IO.Path]::GetDirectoryName($path)
            $name = '{0}\{1}' -f (Split-Path $project -Leaf), (Split-Path $path -Leaf)
            $reason = if ([IO.File]::Exists((Join-Path $project 'requirements.txt')) -or [IO.File]::Exists((Join-Path $project 'pyproject.toml'))) {
                "Sin usar hace $days días; se vuelve a crear con las dependencias del proyecto"
            } else { "Entorno de Python sin usar hace $days días" }
            New-Suggestion 'entornos' "Python · $name" @($path) $use.Bytes $use.Ultimo $reason 55 $learning
        }
    }
}

# Teléfonos virtuales de Android y cachés de Gradle sin usar hace una semana. Siempre se pregunta.
function Get-DevSuggestions($settings, $learning, [int]$minDays = 7) {
    # Con Android Studio, un emulador o algo de Java abierto no se toca nada.
    if (Test-Running '^(studio64|idea64|emulator|qemu-system|java|gradle)' (Get-RunningNames)) { return }
    $home_ = if ($env:ANDROID_AVD_HOME) { $env:ANDROID_AVD_HOME } else { "$userProfile\.android\avd" }
    if ([IO.Directory]::Exists($home_)) {
        foreach ($file in [IO.Directory]::GetFiles($home_, '*.ini')) {
            $name = [IO.Path]::GetFileNameWithoutExtension($file)
            $text = try { [IO.File]::ReadAllText($file) } catch { continue }
            $folder = if ($text -match '(?m)^path=(.+?)\s*$') { $Matches[1] } else { "$home_\$name.avd" }
            if (-not [IO.Directory]::Exists($folder) -or $folder -notmatch '\.avd$' -or -not (Test-SafePath $folder) -or (Test-Excluded $settings $folder)) { continue }
            $use = Get-LastUse $folder
            $days = [int][Math]::Floor(((Get-Date) - $use.Ultimo).TotalDays)
            if ($use.Bytes -lt 100MB -or $days -lt $minDays) { continue }
            $item = New-Suggestion 'emuladores' "Emulador de Android · $name" @($folder, $file) $use.Bytes $use.Ultimo "Teléfono virtual sin abrir hace $days días" 30 $learning
            $item | Add-Member NoteProperty Detalle @('Es un teléfono virtual que creaste en Android Studio, con las apps y los datos que le instalaste.',
                "Nadie lo abre desde el $($use.Ultimo.ToString('d/M/yyyy')).", 'Lo podés crear de nuevo, pero vacío. Si tenés algo adentro que te importe, no lo quites.')
            $item
        }
    }
    $gradle = if ($env:GRADLE_USER_HOME) { $env:GRADLE_USER_HOME } else { "$userProfile\.gradle" }
    $versions = @(Get-ChildFolders "$gradle\caches" | Where-Object { [IO.Path]::GetFileName($_) -match '^\d+(\.\d+)+' }) + @(Get-ChildFolders "$gradle\wrapper\dists")
    foreach ($folder in $versions) {
        if (-not (Test-SafePath $folder) -or (Test-Excluded $settings $folder)) { continue }
        $use = Get-LastUse $folder
        $days = [int][Math]::Floor(((Get-Date) - $use.Ultimo).TotalDays)
        if ($use.Bytes -lt 50MB -or $days -lt $minDays) { continue }
        $leaf = [IO.Path]::GetFileName($folder)
        $name = if ($leaf -match '^\d') { "Gradle $leaf · caché" } else { "$leaf · programa" }
        $item = New-Suggestion 'emuladores' $name @($folder) $use.Bytes $use.Ultimo "Sin usar hace $days días; se vuelve a bajar al compilar" 45 $learning
        $item | Add-Member NoteProperty Detalle @('Gradle compila proyectos de Android y Java, y guarda esto para ir más rápido.', 'Tus proyectos están en otro lado: no se tocan.',
            "Nadie lo usa desde el $($use.Ultimo.ToString('d/M/yyyy')). La próxima compilación va a tardar más y necesita internet.")
        $item
    }
}

$modelExtensions = '.safetensors','.ckpt','.gguf','.pt','.pth','.bin','.onnx','.sft'

function Get-ModelFiles($roots, $settings) {
    $files = New-Object Collections.Generic.List[IO.FileInfo]
    $seen = @{}
    foreach ($root in $roots) {
        if (-not $root -or -not [IO.Directory]::Exists($root) -or -not (Test-SafePath $root)) { continue }
        $pending = New-Object Collections.Generic.Stack[string]
        $pending.Push($root)
        while ($pending.Count) {
            $folder = $pending.Pop()
            if ($seen[$folder.ToLowerInvariant()] -or (Test-Excluded $settings $folder)) { continue }
            $seen[$folder.ToLowerInvariant()] = $true
            try { $children = (New-Object IO.DirectoryInfo($folder)).GetFileSystemInfos() } catch { continue }
            foreach ($child in $children) {
                if (($child.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
                if ($child -is [IO.DirectoryInfo]) {
                    if (-not (Test-ProjectFolder $child.FullName)) { $pending.Push($child.FullName) }
                } elseif ($child.Length -ge 100MB -and $modelExtensions -contains $child.Extension.ToLowerInvariant()) {
                    $files.Add($child)
                }
            }
        }
    }
    return ,$files
}

# El mismo modelo copiado en varias carpetas (ComfyUI, WebUI, Descargas…): se reemplaza la copia por un
# enlace duro, así las dos rutas siguen funcionando y el archivo ocupa lugar una sola vez.
function Get-ModelDuplicateSuggestions($settings, $learning, $installs) {
    $roots = @($installs | ForEach-Object { Join-Path $_.Ruta 'models' }) +
        "$userProfile\.lmstudio\models", "$userProfile\.cache\lm-studio\models", (Get-DownloadsFolder) + @($settings.CarpetasVigiladas)
    $files = Get-ModelFiles $roots $settings
    $done = @{}
    foreach ($group in ($files | Group-Object Length | Where-Object Count -gt 1)) {
        $byHash = @{}
        foreach ($file in $group.Group) {
            if ($done[$file.FullName.ToLowerInvariant()]) { continue }
            $done[$file.FullName.ToLowerInvariant()] = $true
            try { $hash = [FileTools]::SampleHash($file.FullName) } catch { continue }
            if (-not $byHash[$hash]) { $byHash[$hash] = New-Object Collections.Generic.List[IO.FileInfo] }
            $byHash[$hash].Add($file)
        }
        foreach ($same in $byHash.Values) {
            if ($same.Count -lt 2) { continue }
            $ordered = @($same | Sort-Object CreationTime)
            $keep = $ordered[0]
            foreach ($copy in $ordered[1..($ordered.Count - 1)]) {
                if ([IO.Path]::GetPathRoot($copy.FullName) -ne [IO.Path]::GetPathRoot($keep.FullName)) { continue }
                if (-not (Test-SafePath $copy.FullName) -or (Test-Excluded $settings $copy.FullName)) { continue }
                try { if ([FileTools]::SameFile($keep.FullName, $copy.FullName)) { continue } } catch { continue }
                $suggestion = New-Suggestion 'modelos-dup' $copy.Name @($copy.FullName) $copy.Length $copy.LastWriteTime "Igual a $($keep.FullName). Lo convierto en un enlace a ese archivo: las dos rutas siguen funcionando" 82 $learning
                $suggestion | Add-Member NoteProperty Original $keep.FullName
                $suggestion | Add-Member NoteProperty Accion 'Unificar'
                $suggestion
            }
        }
    }
}

# Reemplaza la copia de un modelo repetido por un enlace duro al original. No pasa por la cuarentena:
# el contenido sigue disponible en las dos rutas.
function Join-Duplicate($suggestion, $settings, [string]$origin = 'Manual') {
    if (-not $settings) { $settings = Get-Settings }
    $copy = @($suggestion.Rutas)[0]
    foreach ($path in @($copy, $suggestion.Original)) {
        if (-not (Test-SafePath $path)) { throw "Ruta no permitida: $path" }
    }
    if (Test-Excluded $settings $copy) { throw "Ruta excluida: $copy" }
    if (-not [IO.File]::Exists($suggestion.Original)) { throw 'El original ya no existe.' }
    if (-not [IO.File]::Exists($copy)) { throw 'La copia ya no existe.' }
    $bytes = [FileTools]::ReplaceWithHardLink($suggestion.Original, $copy)
    Write-CleanupLog "Unificado ($origin)" $suggestion.Nombre $bytes "$copy -> $($suggestion.Original)"
    if ($bytes -gt 0) { Add-FreedRecord $bytes "Modelos unificados ($origin)" }
    return @{ Bytes = $bytes }
}

# Aplica una sugerencia: los modelos repetidos se unifican y el resto va a la cuarentena.
function Invoke-Suggestion($suggestion, $settings, [string]$origin = 'Manual') {
    if ($suggestion.Accion -eq 'Unificar') { return Join-Duplicate $suggestion $settings $origin }
    return Move-ToQuarantine $suggestion $settings $origin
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
                $list[$list.Count - 1] | Add-Member NoteProperty Detalle @('Winhance copia ahí la imagen de Windows mientras la modifica y no la borra al terminar.',
                    'Está en la carpeta de temporales: la imagen que guardaste vos está en otro lado.', "Nadie la usa desde el $($use.Ultimo.ToString('d/M/yyyy')).")
            }
        }
        foreach ($backup in Get-ChildFolders $roamingAppData 'suyu.backup-*') {
            $use = Get-LastUse $backup
            & $add (New-Suggestion 'restos' "Copia de Suyu ($(Split-Path $backup -Leaf))" @($backup) $use.Bytes $use.Ultimo 'Copia de seguridad vieja de un emulador' 70 $learning)
            $list[$list.Count - 1] | Add-Member NoteProperty Detalle @('El nombre («suyu.backup-…») es el que usa el emulador Suyu cuando guarda una copia antes de actualizarse.',
                'Es una copia: la carpeta que usa el emulador es otra y no la toco.', "Nadie la usa desde el $($use.Ultimo.ToString('d/M/yyyy')).", 'Puede tener partidas guardadas. Si no estás seguro, abrí la ubicación y mirá.')
        }
    }

    if (-not (& $skipCategory 'restos') -and (Get-Command Get-OrphanSuggestions -ErrorAction SilentlyContinue)) {
        if ($progress) { $progress.Texto = 'Buscando restos de programas que ya no están…' }
        # Si falla la lista de programas, el resto de las sugerencias sigue.
        try { & $add @(Get-OrphanSuggestions $settings $learning $script:installedApps) } catch { }
    }

    if (-not (& $skipCategory 'grandes') -or -not (& $skipCategory 'duplicados')) {
        if ($progress) { $progress.Texto = 'Revisando carpetas vigiladas…' }
        $watched = Get-WatchedFiles $settings 1MB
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
        # Las fotos y los videos se comparan desde 1 MB; lo demás, desde 50 MB.
        $candidates = @($watched | Where-Object { $_.Length -ge 50MB -or $mediaExtensions -contains $_.Extension })
        foreach ($group in ($candidates | Group-Object Length | Where-Object Count -gt 1)) {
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
                    # Dos enlaces duros al mismo archivo no ocupan el doble: moverlos no libera nada.
                    try { if ([FileTools]::SameFile($keep.FullName, $copy.FullName)) { continue } } catch { continue }
                    & $add (New-Suggestion 'duplicados' $copy.Name @($copy.FullName) $copy.Length $copy.LastWriteTime "Copia idéntica de $($keep.FullName)" 82 $learning)
                    $list[$list.Count - 1] | Add-Member NoteProperty Original $keep.FullName
                }
            }
        }
    }

    $installs = $null
    if (-not (& $skipCategory 'entornos')) {
        if ($progress) { $progress.Texto = 'Buscando entornos de Python…' }
        $installs = @(Get-AIInstalls $settings)
        & $add (Get-VirtualEnvSuggestions $settings $learning $minDays $installs)
    }

    if (-not (& $skipCategory 'emuladores')) {
        if ($progress) { $progress.Texto = 'Revisando Android y Gradle…' }
        & $add @(Get-DevSuggestions $settings $learning)
    }

    if (-not (& $skipCategory 'modelos-dup')) {
        if ($progress) { $progress.Texto = 'Buscando modelos repetidos…' }
        if ($null -eq $installs) { $installs = @(Get-AIInstalls $settings) }
        $unify = @(Get-ModelDuplicateSuggestions $settings $learning $installs)
        if ($unify.Count) {
            # Un modelo repetido se unifica en lugar de ir a la cuarentena como duplicado común.
            $ids = @($unify | ForEach-Object Id)
            foreach ($item in @($list | Where-Object { $_.Categoria -eq 'duplicados' -and $ids -contains $_.Id })) { [void]$list.Remove($item) }
            & $add $unify
        }
    }

    # Lo que rechazaste dos veces no se vuelve a sugerir.
    $visible = @($list | Where-Object { [int]$learning.Rechazos[$_.Id] -lt 2 })
    return @($visible | Sort-Object Puntaje, Bytes -Descending)
}

# ---------------------------------------------------------------- Aprendizaje

# Fotos que son la misma con otro tamaño o calidad. Se conserva la de más resolución.
# Nunca vienen marcadas: dos tomas casi iguales pueden ser dos recuerdos.
function Get-SimilarPhotos($progress) {
    $settings = Get-Settings; $learning = Get-Learning
    $pictures = [Environment]::GetFolderPath('MyPictures')
    $roots = @($settings.CarpetasVigiladas)
    if ($pictures -and $pictures -notin $roots -and -not (Test-InsideAny $pictures $roots)) { $roots = @($roots | Where-Object { -not (Test-InsideAny $_ @($pictures)) }) + $pictures }
    if ($progress) { $progress.Texto = 'Buscando fotos…' }
    $files = @((Get-WatchedFiles @{ CarpetasVigiladas = $roots; Exclusiones = $settings.Exclusiones } 30KB) |
        Where-Object { $_.Extension -in '.jpg', '.jpeg', '.png', '.bmp', '.tif', '.tiff' } | ForEach-Object { $_.FullName } | Select-Object -Unique)
    if ($progress) { $progress.Texto = "Comparando $($files.Count) fotos…" }
    $list = @(foreach ($pair in [PhotoIndex]::FindSimilar([string[]]$files, (Join-Path $dataFolder 'fotos.txt'), $progress)) {
        $copy = [IO.FileInfo]$pair.Copy.Path
        $why = if ($pair.Copy.Width -eq $pair.Keep.Width -and $pair.Copy.Height -eq $pair.Keep.Height) { "Igual de grande que «$([IO.Path]::GetFileName($pair.Keep.Path))», pero con menos calidad" }
               else { "Es de $($pair.Copy.Width) × $($pair.Copy.Height); «$([IO.Path]::GetFileName($pair.Keep.Path))» es de $($pair.Keep.Width) × $($pair.Keep.Height)" }
        $suggestion = New-Suggestion 'parecidas' $copy.Name @($copy.FullName) $copy.Length $copy.LastWriteTime $why 55 $learning
        if ([int]$learning.Rechazos[$suggestion.Id] -ge 2) { continue }
        $suggestion.Puntaje = [Math]::Min(70, $suggestion.Puntaje)
        if ($suggestion.Confianza -eq 'Alta') { $suggestion.Confianza = 'Media' }
        $suggestion | Add-Member NoteProperty Parecida $pair.Keep.Path
        $suggestion
    })
    return [pscustomobject]@{ Fotos = $files.Count; Lista = $list }
}

function Get-Learning {
    $data = Read-Json $learningFile @{}
    if ($data.Rechazos -isnot [hashtable]) { $data.Rechazos = @{} }
    if ($data.Aceptaciones -isnot [hashtable]) { $data.Aceptaciones = @{} }
    if ($data.Promociones -isnot [hashtable]) { $data.Promociones = @{} }
    # Versiones de prueba guardaban el modelo acá: si la IA está instalada lo paso a su carpeta.
    $legacy = $data.Modelo
    $data.Remove('Modelo')
    if (Test-AIInstalled) {
        $model = Read-Json $aiModelFile @{}
        if ($legacy -is [hashtable] -and -not $model.Pesos) { $model = $legacy; Write-Json $aiModelFile $model }
        if ($model.Pesos -isnot [hashtable]) { $model = @{ Pesos = @{}; Ejemplos = 0 } }
        $data.Modelo = $model
    }
    return $data
}

function Save-Learning($learning) {
    $copy = @{}
    foreach ($name in @($learning.Keys)) { if ($name -ne 'Modelo') { $copy[$name] = $learning[$name] } }
    Write-Json $learningFile $copy
    if ($learning.Modelo -is [hashtable] -and (Test-AIInstalled)) { Write-Json $aiModelFile $learning.Modelo }
}

# ---------------------------------------------------------------- IA local (opcional)

function Test-AIInstalled { [IO.File]::Exists($aiModelFile) }

# Instalar es crear el modelo vacío: pesa unos pocos KB y no usa nada mientras no hay sugerencias que ordenar.
function Install-AIEngine {
    [void][IO.Directory]::CreateDirectory($aiFolder)
    if (-not (Test-AIInstalled)) {
        $model = @{ Pesos = @{}; Ejemplos = 0; Instalada = (Get-Date).ToString('o') }
        $learning = Read-Json $learningFile @{}
        $legacy = $learning.Modelo
        if ($legacy -is [hashtable] -and $legacy.Pesos -is [hashtable]) { $model.Pesos = $legacy.Pesos; $model.Ejemplos = [int]$legacy.Ejemplos }
        Write-Json $aiModelFile $model
        if ($learning.ContainsKey('Modelo')) { $learning.Remove('Modelo'); Write-Json $learningFile $learning }
    }
    Write-CleanupLog 'IA' 'Instalada' 0 'Modelo local creado'
}

# Desinstalar borra el modelo y todo lo que aprendió. Las reglas y tus descartes siguen funcionando.
function Uninstall-AIEngine {
    if ([IO.Directory]::Exists($aiFolder)) { [IO.Directory]::Delete($aiFolder, $true) }
    $data = Read-Json $learningFile $null
    if ($data -is [hashtable] -and $data.ContainsKey('Modelo')) { $data.Remove('Modelo'); Write-Json $learningFile $data }
    Write-CleanupLog 'IA' 'Desinstalada' 0 'Modelo local borrado'
}

function Register-Decision($suggestions, [bool]$accepted) {
    $learning = Get-Learning
    foreach ($item in $suggestions) {
        if ($accepted) { $learning.Aceptaciones[$item.Categoria] = 1 + [int]$learning.Aceptaciones[$item.Categoria] }
        else { $learning.Rechazos[$item.Id] = 1 + [int]$learning.Rechazos[$item.Id] }
        if ($item.Categoria -and $item.Rutas) {
            $features = Get-SuggestionFeatures $item.Categoria (@($item.Rutas)[0]) ([long]$item.Bytes) ([int]$item.Dias)
            if (Test-AIInstalled) { $learning.Modelo = Update-Model $learning.Modelo $features $accepted }
        }
    }
    Save-Learning $learning
}

# ---------------------------------------------------------------- IA local
# Una regresión logística chiquita que aprende de lo que aceptás y rechazás. Corre en microsegundos, ocupa
# unos KB en aprendizaje.json y no necesita descargar nada. Ve rasgos simples de cada sugerencia (categoría,
# tipo de archivo, carpeta, tamaño, antigüedad) y estima la probabilidad de que la aceptes.

$script:modelMinExamples = 8

function Get-SuggestionFeatures([string]$category, [string]$path, [long]$bytes, [int]$days) {
    $features = New-Object Collections.Generic.List[string]
    $features.Add('sesgo')
    $features.Add("cat:$category")
    $ext = [IO.Path]::GetExtension($path).ToLowerInvariant()
    if ($ext) { $features.Add("ext:$ext") } else { $features.Add('ext:carpeta') }
    $parent = [IO.Path]::GetDirectoryName($path.TrimEnd('\'))
    if ($parent) {
        $parts = $parent.ToLowerInvariant().Split([char]'\', [StringSplitOptions]::RemoveEmptyEntries)
        $features.Add('dir:' + ($parts | Select-Object -Last 1))
        if ($parts.Count -ge 4) { $features.Add('raiz:' + ($parts[0..3] -join '\')) }
    }
    $sizeBucket = if ($bytes -le 0) { 0 } else { [int][Math]::Floor([Math]::Log($bytes / 1MB + 1, 4)) }
    $features.Add("tam:$sizeBucket")
    $ageBucket = if ($days -lt 30) { 'mes' } elseif ($days -lt 90) { 'trimestre' } elseif ($days -lt 365) { 'año' } else { 'viejo' }
    $features.Add("edad:$ageBucket")
    $features.Add("cat-edad:$category/$ageBucket")
    return $features.ToArray()
}

function Get-ModelChance($model, [string[]]$features) {
    $sum = 0.0
    foreach ($feature in $features) { $sum += [double]$model.Pesos[$feature] }
    return 1.0 / (1.0 + [Math]::Exp(-$sum))
}

# Un paso de descenso por gradiente con regularización suave. Olvida de a poco lo viejo.
function Update-Model($model, [string[]]$features, [bool]$accepted) {
    if (-not $model -or $model.Pesos -isnot [hashtable]) { $model = @{ Pesos = @{}; Ejemplos = 0 } }
    $target = if ($accepted) { 1.0 } else { 0.0 }
    $gap = $target - (Get-ModelChance $model $features)
    $rate = 0.3
    foreach ($feature in $features) {
        $weight = [double]$model.Pesos[$feature]
        $model.Pesos[$feature] = [Math]::Round($weight * 0.995 + $rate * $gap, 4)
    }
    $model.Ejemplos = 1 + [int]$model.Ejemplos
    # Que el archivo no crezca sin límite: me quedo con los 400 rasgos de más peso.
    if ($model.Pesos.Count -gt 500) {
        $keep = @{}
        foreach ($entry in ($model.Pesos.GetEnumerator() | Sort-Object { [Math]::Abs($_.Value) } -Descending | Select-Object -First 400)) {
            $keep[$entry.Key] = $entry.Value
        }
        $model.Pesos = $keep
    }
    return $model
}

function Get-ModelStatus {
    $installed = Test-AIInstalled
    $model = if ($installed) { Read-Json $aiModelFile @{} } else { $null }
    $examples = if ($model) { [int]$model.Ejemplos } else { 0 }
    $size = if ($installed) { (New-Object IO.FileInfo($aiModelFile)).Length } else { 0 }
    [pscustomobject]@{
        Instalada = $installed; Ejemplos = $examples; Bytes = $size
        Activa = ($installed -and $examples -ge $script:modelMinExamples); Faltan = [Math]::Max(0, $script:modelMinExamples - $examples)
    }
}

# Categoría sugerida que ya aceptaste tantas veces que conviene volverla automática.
function Get-PromotionOffer($settings) {
    $learning = Get-Learning
    foreach ($category in $learning.Aceptaciones.Keys) {
        if ([int]$learning.Aceptaciones[$category] -lt 3) { continue }
        if ($learning.Promociones[$category]) { continue }
        if (-not $Categories.Contains($category) -or $Categories[$category].APedido -or $Categories[$category].SoloPreguntar) { continue }
        if ((Get-CategoryLevel $settings $category) -ne 'Sugerido') { continue }
        return $category
    }
    return $null
}

function Set-PromotionAnswered($category) {
    $learning = Get-Learning
    $learning.Promociones[$category] = (Get-Date).ToString('o')
    Save-Learning $learning
}

function Reset-Learning {
    if ([IO.File]::Exists($learningFile)) { [IO.File]::Delete($learningFile) }
    if (Test-AIInstalled) { Write-Json $aiModelFile @{ Pesos = @{}; Ejemplos = 0; Instalada = (Get-Date).ToString('o') } }
}

# ---------------------------------------------------------------- Cuarentena

# Read-Json devuelve la lista como un solo objeto, así que se recorre para entregar los elementos de a uno.
# Hasta la 2.1.1 eso faltaba y la lista anterior se guardaba anidada en { value, Count }: también se desarma.
function Expand-QuarantineList($list) {
    foreach ($item in @($list)) {
        if ($item -is [array]) { Expand-QuarantineList $item }
        elseif ($item -is [hashtable]) {
            if ($item.ContainsKey('Id')) { $item }
            elseif ($item.ContainsKey('value')) { Expand-QuarantineList $item['value'] }
        }
    }
}

function Get-Quarantine {
    $data = Read-Json $quarantineFile @()
    Expand-QuarantineList $data
}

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
    if ($suggestion.Parecida -and -not [IO.File]::Exists($suggestion.Parecida)) { throw 'La otra foto ya no existe, así que esta no la toco.' }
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

# Devuelve todo a su lugar: los archivos y, si vino de una desinstalación, también el registro.
# Lo que no se pudo queda en la cuarentena para probar de nuevo.
function Restore-Quarantine($id) {
    $items = @(Get-Quarantine)
    $item = $items | Where-Object { $_.Id -eq $id } | Select-Object -First 1
    if (-not $item) { throw 'Ese elemento ya no está en la cuarentena.' }
    $registry = @($item.Registro | Where-Object { $_ })
    $stored = @($item.Elementos | Where-Object { $_ -and $_.Guardado })
    if (-not @($stored | Where-Object { Test-PathExists $_.Guardado }).Count -and ($stored.Count -or -not $registry.Count)) {
        throw 'No encuentro sus archivos en la cuarentena. Si están en una unidad externa, conectala y probá de nuevo.'
    }
    foreach ($element in $stored) {
        if (-not $element.Mezclar -and (Test-PathExists $element.Original)) {
            throw "Ya existe algo en $($element.Original). Movelo o renombralo antes de restaurar."
        }
    }
    $errors = @(); $pending = @(); $leftFiles = @(); $leftKeys = @()
    foreach ($element in $stored) {
        if (-not (Test-PathExists $element.Guardado)) { continue }
        if ($element.Mezclar) {
            try { Restore-StoreData $element $item.Nombre } catch { $errors += $_.Exception.Message; $leftFiles += $element }
            continue
        }
        try {
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($element.Original))
            if ([IO.File]::Exists($element.Guardado)) { [IO.File]::Move($element.Guardado, $element.Original) }
            else { [IO.Directory]::Move($element.Guardado, $element.Original) }
        } catch {
            $cause = if ($_.Exception.InnerException) { $_.Exception.InnerException } else { $_.Exception }
            # Lo que estaba en Archivos de programa vuelve con permiso de administrador.
            if ($cause -is [UnauthorizedAccessException] -and $item.Categoria -eq 'restos') {
                $pending += @{ Tipo = 'Elemento'; Ruta = $element.Original; Guardado = $element.Guardado; Origen = $element }
            } else { $errors += "$($element.Original): $($cause.Message)"; $leftFiles += $element }
        }
    }
    foreach ($step in $registry) {
        if ($step.Admin) { $pending += $step; continue }
        try { Restore-LeftoverItem $step '' } catch { $errors += "$($step.Ruta): $($_.Exception.Message)"; $leftKeys += $step }
    }
    if ($pending.Count) {
        $answers = @{}; $denied = $false
        $send = @(for ($i = 0; $i -lt $pending.Count; $i++) {
            $copy = @{ Indice = $i }
            foreach ($key in $pending[$i].Keys) { if ($key -ne 'Origen') { $copy[$key] = $pending[$i][$key] } }
            $copy
        })
        try { foreach ($answer in @(Invoke-ElevatedRemoval $send 'Restore-LeftoverItem')) { $answers[[int]$answer.Indice] = [string]$answer.Error } } catch { $denied = $true }
        if ($denied) { $errors += 'Hacía falta permiso de administrador para devolver una parte.' }
        for ($i = 0; $i -lt $pending.Count; $i++) {
            if ($answers.ContainsKey($i) -and -not $answers[$i]) { continue }
            if (-not $denied) { $errors += "$($pending[$i].Ruta): $(if ($answers[$i]) { $answers[$i] } else { 'no se pudo' })" }
            if ($pending[$i].Origen) { $leftFiles += $pending[$i].Origen } else { $leftKeys += $pending[$i] }
        }
    }
    if ($leftFiles.Count -or $leftKeys.Count) {
        $item.Elementos = @($leftFiles); $item.Registro = @($leftKeys)
        Save-Quarantine $items
        throw ((@($errors | Select-Object -First 4) -join "`n") + "`nLo que falta sigue en la cuarentena.")
    }
    Remove-QuarantineFolder $item
    Save-Quarantine @($items | Where-Object { $_.Id -ne $id })
    Write-CleanupLog 'Restaurado' $item.Nombre $item.Bytes ''
    # Una copia de datos nunca contó como espacio liberado.
    if ([long]$item.Bytes -and -not @($stored | Where-Object { $_.Mezclar }).Count) { Add-FreedRecord (-[long]$item.Bytes) 'Restaurado' }
}

function Remove-QuarantineFolder($item) {
    foreach ($element in $item.Elementos) {
        if (-not $element.Guardado) { continue }
        $folder = [IO.Path]::GetDirectoryName([IO.Path]::GetDirectoryName($element.Guardado))
        if ([IO.Path]::GetFileName($folder) -eq $item.Id -and [IO.Directory]::Exists($folder)) {
            $failed = [FileTools]::DeleteTree($folder)
            if ($failed) { throw $failed }
        }
    }
}

function Remove-Quarantine($id) {
    $items = @(Get-Quarantine)
    $item = $items | Where-Object { $_.Id -eq $id } | Select-Object -First 1
    if (-not $item) { return }
    try { Remove-QuarantineFolder $item } catch {
        # Lo que sí se borró deja de contarse.
        $left = 0L
        foreach ($element in @($item.Elementos | Where-Object { $_.Guardado })) {
            if ([IO.File]::Exists($element.Guardado)) { $left += ([IO.FileInfo]$element.Guardado).Length }
            elseif ([IO.Directory]::Exists($element.Guardado)) { $left += [FileTools]::Measure($element.Guardado, 0).Bytes }
        }
        $item.Bytes = $left
        Save-Quarantine $items
        throw
    }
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

function Test-PathExists([string]$path) { [IO.File]::Exists($path) -or [IO.Directory]::Exists($path) }

# De dónde salió un archivo de la cuarentena, según el registro. Si no figura, una carpeta de recuperados.
function Find-QuarantineOrigin([string]$stored, [DateTime]$date) {
    $name = [IO.Path]::GetFileName($stored)
    $root = [IO.Path]::GetPathRoot($stored)
    if ([IO.File]::Exists($logFile)) {
        foreach ($line in [IO.File]::ReadAllLines($logFile)) {
            if ($line -notmatch '^(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d) \S+ \| Cuarentena \(') { continue }
            $when = [DateTime]::ParseExact($Matches[1], 'yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture)
            if ($when -lt $date -or $when -gt $date.AddMinutes(10)) { continue }
            foreach ($path in (($line -split ' \| ', 5)[4] -split '; ')) {
                try {
                    if ([IO.Path]::GetFileName($path) -eq $name -and [IO.Path]::GetPathRoot($path) -eq $root) { return $path }
                } catch { }
            }
        }
    }
    $base = if ($root -eq $systemRoot) { $userProfile } else { $root }
    return (Join-Path $base "Recuperado de la cuarentena\$name")
}

# Fuera de la unidad del sistema, la carpeta de cuarentena es la misma para todos los usuarios de la PC.
function Test-ForeignOwner([string]$folder) {
    try {
        $owner = [IO.Directory]::GetAccessControl($folder, 'Owner').GetOwner([Security.Principal.SecurityIdentifier]).Value
        return $owner.StartsWith('S-1-5-21-') -and $owner -ne [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    } catch { return $false }
}

# Deja la lista de acuerdo con lo que hay en disco: vuelve a anotar lo que quedó afuera (pasaba hasta la 2.1.1)
# y quita lo que ya no existe. Lo recuperado vence a partir de hoy, para que haya tiempo de revisarlo.
function Repair-Quarantine([string[]]$folders) {
    $settings = Get-Settings
    if (-not $folders) {
        $folders = @($driveRoots | ForEach-Object {
            if ($_ -eq $systemRoot) { Join-Path $dataFolder 'Cuarentena' } else { Join-Path $_ 'LimpiadorIA.Cuarentena' }
        })
    }
    $items = @(Get-Quarantine)
    $known = @($items | ForEach-Object { $_.Id })
    $keep = @($items | Where-Object {
        $stored = @($_.Elementos | Where-Object { $_.Guardado } | ForEach-Object { $_.Guardado })
        # Con la unidad desconectada no se sabe si están: se conservan. Y hay desinstalaciones que solo tocaron el registro.
        (-not $stored.Count -and @($_.Registro | Where-Object { $_ }).Count) -or @($stored | Where-Object { (Test-PathExists $_) -or -not [IO.Directory]::Exists([IO.Path]::GetPathRoot($_)) }).Count
    })
    $found = [ordered]@{}
    foreach ($folder in $folders) {
        foreach ($entry in @(Get-ChildFolders $folder)) {
            $id = [IO.Path]::GetFileName($entry)
            if ($id -notmatch '^(\d{8}-\d{6})-[0-9a-f]{6}$' -or $id -in $known) { continue }
            $date = [DateTime]::MinValue
            if (-not [DateTime]::TryParseExact($Matches[1], 'yyyyMMdd-HHmmss', [Globalization.CultureInfo]::InvariantCulture, 'None', [ref]$date)) { continue }
            # Lo recién movido puede ser de una limpieza en curso que todavía no lo anotó.
            if ($date -gt (Get-Date).AddMinutes(-10)) { continue }
            if (Test-ForeignOwner $entry) { continue }
            foreach ($slot in @(Get-ChildFolders $entry)) {
                foreach ($path in @([IO.Directory]::GetFileSystemEntries($slot))) {
                    if (-not $found.Contains($id)) { $found[$id] = @{ Fecha = $date; Elementos = @(); Bytes = 0L } }
                    $found[$id].Elementos += @{ Original = (Find-QuarantineOrigin $path $date); Guardado = $path }
                    $found[$id].Bytes += [long][FileTools]::Measure($path, 0).Bytes
                }
            }
        }
    }
    $recovered = @(foreach ($id in $found.Keys) {
        $data = $found[$id]
        @{
            Id = $id; Nombre = [IO.Path]::GetFileName($data.Elementos[0].Guardado); Motivo = 'Recuperado: no figuraba en la lista'
            Categoria = ''; Bytes = $data.Bytes; Fecha = $data.Fecha.ToString('o')
            Vence = (Get-Date).AddDays([int]$settings.DiasCuarentena).ToString('o')
            Elementos = $data.Elementos; Papelera = $false
        }
    })
    if ($recovered.Count -or $keep.Count -ne $items.Count) {
        Save-Quarantine (@($keep) + $recovered)
        foreach ($item in $recovered) { Write-CleanupLog 'Recuperado en la cuarentena' $item.Nombre $item.Bytes '' }
    }
    return $recovered.Count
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
    # Los últimos 90 días quedan completos; de ahí hasta un año, una medición por día para el gráfico.
    $days = @{}
    $history.Muestras = @(foreach ($sample in $history.Muestras) {
        $date = [DateTime]::Parse($sample.Fecha)
        if ($date -gt (Get-Date).AddDays(-90)) { $sample; continue }
        if ($date -lt (Get-Date).AddDays(-365) -or $days[$date.Date]) { continue }
        $days[$date.Date] = $true
        $sample
    }) +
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

function Test-CleanupDue($settings, [int]$idleSeconds = -1) {
    if (-not $settings.AutoLimpieza) { return $false }
    $free = (New-Object IO.DriveInfo($systemRoot)).AvailableFreeSpace
    if ($free -lt [long]$settings.UmbralGB * 1GB) { return $true }
    if (-not $settings.UltimaAutoLimpieza) { return $true }
    $since = ((Get-Date) - [DateTime]::Parse($settings.UltimaAutoLimpieza)).TotalDays
    # Sin la IA: una vez por semana, sin más vueltas.
    if (-not (Test-AIInstalled)) { return $since -ge 7 }
    # Con la IA: si al ritmo actual el disco se llena en menos de dos semanas, me adelanto.
    $forecast = $null
    try { $forecast = Get-Forecast $systemRoot } catch { }
    $due = $since -ge 7 -or ($since -ge 1 -and $forecast -and $forecast.DiasHastaLleno -and $forecast.DiasHastaLleno -le 14)
    if (-not $due) { return $false }
    # Y prefiero limpiar cuando no estás usando la compu. Si pasaron 9 días, limpio igual.
    if ($idleSeconds -ge 0 -and $idleSeconds -lt 180 -and $since -lt 9) { return $false }
    return $true
}

# Hace sola todo lo que está en nivel Automático. Nada de lo que hace es irreversible salvo las cachés,
# que las apps vuelven a generar.
function Invoke-AutoCleanup($progress, [string]$origin = 'Automática') {
    $settings = Get-Settings
    $summary = [pscustomobject]@{ Caches = 0L; Papelera = 0L; Cuarentena = 0L; Vencidos = 0; Omitidas = @(); Movidos = 0 }

    $catalog = @(Get-CacheCatalog $settings | Where-Object { -not $_.Admin -and (Get-CategoryLevel $settings $_.Categoria) -eq 'Automatico' })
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

    try { [void](Repair-Quarantine) } catch { }
    $summary.Vencidos = Remove-ExpiredQuarantine

    $autoSuggestions = @($Categories.Keys | Where-Object {
        $Categories[$_].Tipo -eq 'sugerencia' -and (Get-CategoryLevel $settings $_) -eq 'Automatico'
    })
    if ($autoSuggestions.Count) {
        foreach ($item in @(Get-Suggestions $settings $progress)) {
            if ($item.Categoria -notin $autoSuggestions -or $item.Confianza -ne 'Alta') { continue }
            try {
                $moved = Invoke-Suggestion $item $settings $origin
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

# ---------------------------------------------------------------- Discos virtuales de WSL y Docker

# Los .vhdx crecen pero nunca se achican solos: lo borrado dentro de Linux sigue ocupando lugar en Windows.
function Get-VirtualDisks {
    $disks = New-Object Collections.Generic.List[object]
    $add = {
        param($name, $path)
        if (-not $path -or -not [IO.File]::Exists($path)) { return }
        if (@($disks | Where-Object { $_.Ruta -eq $path }).Count) { return }
        $disks.Add([pscustomobject]@{ Nombre = $name; Ruta = $path; Bytes = ([IO.FileInfo]$path).Length })
    }
    $lxss = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Lxss'
    if (Test-Path -LiteralPath $lxss) {
        foreach ($key in Get-ChildItem -LiteralPath $lxss -ErrorAction SilentlyContinue) {
            try {
                $item = Get-ItemProperty -LiteralPath $key.PSPath -ErrorAction Stop
                if (-not $item.BasePath) { continue }
                $base = ([string]$item.BasePath) -replace '^\\\\\?\\', ''
                & $add "WSL · $($item.DistributionName)" (Join-Path $base 'ext4.vhdx')
            } catch { }
        }
    }
    & $add 'Docker · datos' "$localAppData\Docker\wsl\disk\docker_data.vhdx"
    & $add 'Docker · datos' "$localAppData\Docker\wsl\data\ext4.vhdx"
    & $add 'Docker · sistema' "$localAppData\Docker\wsl\main\ext4.vhdx"
    return $disks.ToArray()
}

# Apaga WSL y compacta los discos con diskpart. Necesita permiso de administrador: Windows lo pide.
function Invoke-CompactVirtualDisks($disks) {
    $disks = @($disks | Where-Object { [IO.File]::Exists($_.Ruta) })
    if (-not $disks.Count) { return @() }
    if (Test-Running '^(docker desktop|com\.docker\.backend)$' (Get-RunningNames)) {
        throw 'Cerrá Docker Desktop antes de compactar: tiene el disco abierto.'
    }
    $before = @{}
    foreach ($disk in $disks) { $before[$disk.Ruta] = ([IO.FileInfo]$disk.Ruta).Length }
    $work = Join-Path $dataFolder 'compactar'
    [void][IO.Directory]::CreateDirectory($work)
    $script = Join-Path $work 'diskpart.txt'
    $log = Join-Path $work 'diskpart.log'
    $lines = foreach ($disk in $disks) {
        "select vdisk file=`"$($disk.Ruta)`""
        'attach vdisk readonly'
        'compact vdisk'
        'detach vdisk'
    }
    [IO.File]::WriteAllLines($script, [string[]]$lines, (New-Object Text.UTF8Encoding($false)))
    $command = "wsl.exe --shutdown; Start-Sleep -Seconds 3; diskpart.exe /s '$($script -replace "'", "''")' *> '$($log -replace "'", "''")'"
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command))
    Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -Wait -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', $encoded
    $results = foreach ($disk in $disks) {
        $after = ([IO.FileInfo]$disk.Ruta).Length
        [pscustomobject]@{ Nombre = $disk.Nombre; Ruta = $disk.Ruta; Antes = $before[$disk.Ruta]; Despues = $after; Bytes = [Math]::Max(0L, $before[$disk.Ruta] - $after) }
    }
    $total = [long](($results | Measure-Object Bytes -Sum).Sum)
    Write-CleanupLog 'Discos virtuales compactados' (($disks | ForEach-Object Nombre) -join ', ') $total ''
    if ($total -gt 0) { Add-FreedRecord $total 'Discos virtuales' }
    return @($results)
}

# ---------------------------------------------------------------- Exportar e importar ajustes

# Lo que depende de esta computadora o de esta sesión no se exporta.
$machineSettings = 'UltimaAutoLimpieza','UltimoAvisoSugerencias','UltimaBusquedaActualizacion','ActualizacionFallida',
    'InstalacionesIA','UltimoResumenMensual','Ventana','Administrador'

function Export-AppSettings([string]$path) {
    $settings = Get-Settings
    foreach ($name in $machineSettings) { $settings.Remove($name) }
    $package = [ordered]@{ Programa = 'Clean IA App'; Formato = 1; Fecha = (Get-Date).ToString('o'); Ajustes = $settings; Aprendizaje = (Get-Learning) }
    Write-Json $path $package
}

function Import-AppSettings([string]$path) {
    $package = $null
    try { $package = ConvertTo-Hashtable (ConvertFrom-Json ([IO.File]::ReadAllText($path))) } catch { }
    if (-not $package -or $package.Programa -ne 'Clean IA App' -or $package.Ajustes -isnot [hashtable]) {
        throw 'Ese archivo no es una exportación de Clean IA App.'
    }
    $settings = Get-Settings
    $known = @($settings.Keys)
    foreach ($name in @($package.Ajustes.Keys)) {
        if ($name -in $machineSettings -or $name -notin $known) { continue }
        $settings[$name] = $package.Ajustes[$name]
    }
    Save-Settings $settings
    if ($package.Aprendizaje -is [hashtable]) { Save-Learning $package.Aprendizaje }
    return Get-Settings
}

# ---------------------------------------------------------------- Resumen mensual

# Lo liberado en cada uno de los últimos meses, del más viejo al actual.
function Get-MonthlyFreed([int]$months = 6) {
    $start = (Get-Date -Day 1).Date.AddMonths(-($months - 1))
    $totals = [ordered]@{}
    for ($i = 0; $i -lt $months; $i++) { $totals[$start.AddMonths($i).ToString('yyyy-MM')] = 0L }
    foreach ($record in (Get-History).Liberado) {
        try { $key = [DateTime]::Parse($record.Fecha).ToString('yyyy-MM') } catch { continue }
        if ($totals.Contains($key)) { $totals[$key] += [long]$record.Bytes }
    }
    $culture = [Globalization.CultureInfo]::GetCultureInfo('es-AR')
    foreach ($key in $totals.Keys) {
        $date = [DateTime]::ParseExact($key, 'yyyy-MM', $null)
        [pscustomobject]@{ Mes = $date; Nombre = $culture.DateTimeFormat.GetMonthName($date.Month); Bytes = [Math]::Max(0L, [long]$totals[$key]) }
    }
}

# Espacio libre de una unidad a lo largo del tiempo, para el gráfico: como mucho $max puntos.
function Get-FreeSeries([string]$drive, [int]$days = 90, [int]$max = 400) {
    $limit = (Get-Date).AddDays(-$days)
    $points = @(foreach ($sample in (Get-History).Muestras) {
        $free = $sample.Libre[$drive]
        if ($null -eq $free) { continue }
        $date = [DateTime]::Parse($sample.Fecha)
        if ($date -ge $limit) { [pscustomobject]@{ Fecha = $date; Libre = [double]$free } }
    })
    if ($points.Count -le $max) { return $points }
    $step = ($points.Count - 1) / [double]($max - 1)
    return @(for ($i = 0; $i -lt $max; $i++) { $points[[int][Math]::Round($i * $step)] })
}

# Las novedades de cada versión vienen dentro de la app: «## 2.2.0» y debajo una línea «- …» por cambio.
# Devuelve las versiones posteriores a $since (o solo la actual) hasta $current, de la más nueva a la más vieja.
function Get-ReleaseNotes([string]$text, [string]$current, [string]$since = '') {
    $now = $null; $from = $null
    if (-not [version]::TryParse($current, [ref]$now)) { return }
    [void][version]::TryParse($since, [ref]$from)
    $entry = $null
    $all = New-Object Collections.Generic.List[object]
    foreach ($line in ($text -split "`r?`n")) {
        if ($line -match '^##\s+v?(\d+\.\d+\.\d+)') { $entry = [pscustomobject]@{ Version = $Matches[1]; Cambios = New-Object Collections.Generic.List[string] }; $all.Add($entry) }
        elseif ($entry -and $line -match '^\s*-\s+(.+)$') { $entry.Cambios.Add($Matches[1].Trim()) }
    }
    return @($all | Where-Object { $v = [version]$_.Version; $_.Cambios.Count -and $v -le $now -and $(if ($from) { $v -gt $from } else { $v -eq $now }) } | Sort-Object { [version]$_.Version } -Descending)
}

# El texto de un Release de GitHub, sin las marcas de Markdown.
function ConvertFrom-ReleaseBody([string]$body) {
    $lines = @(foreach ($line in ($body -split "`r?`n")) {
        $plain = $line -replace '^\s*#+\s*', '' -replace '\*\*|`', '' -replace '\[([^\]]+)\]\([^)]+\)', '$1' -replace '^\s*[-*]\s+', '• '
        if ($plain.Trim() -and $plain -notmatch '(?i)^(full changelog|what''s changed)') { $plain.Trim() }
    })
    return ($lines | Select-Object -First 14) -join "`n"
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

# ---------------------------------------------------------------- Actualizaciones

$repoUrl = 'https://github.com/marcoscd2203/clean-ia-app'
$releasesApi = 'https://api.github.com/repos/marcoscd2203/clean-ia-app/releases/latest'
$innoAppKey = '{5C0B7E2A-6B1D-4F0E-9A3C-8E2D4B7F1A60}_is1'
$updateFolder = Join-Path $dataFolder 'actualizacion'
$updateResultFile = Join-Path $updateFolder 'resultado.json'

function New-WebClient {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $client = New-Object Net.WebClient
    $client.Headers['User-Agent'] = 'CleanIAApp'
    return $client
}

function Get-LatestRelease {
    $client = New-WebClient
    $client.Headers['Accept'] = 'application/vnd.github+json'
    $client.Encoding = [Text.Encoding]::UTF8
    try { return ConvertFrom-Json $client.DownloadString($releasesApi) } finally { $client.Dispose() }
}

# ¿La dirección que contestó GitHub es de una versión para instalar sola? La que falló hace poco no se repite.
function Test-NewerRelease([string]$location, [string]$version, $failed) {
    $current = $null
    if ($location -notmatch '/releases/tag/v(\d+\.\d+\.\d+)$') { return $false }
    $text = $Matches[1]
    if (-not [version]::TryParse($version, [ref]$current) -or [version]$text -le $current) { return $false }
    return -not ($failed -and $failed.Version -eq $text -and ((Get-Date) - [DateTime]::Parse($failed.Fecha)).TotalDays -lt 3)
}

# Cómo está instalada esta copia: con Inno Setup (para el usuario o para todos), con el MSI o suelta.
function Get-InstallKind([string]$exePath) {
    $folder = [IO.Path]::GetDirectoryName($exePath).TrimEnd('\')
    foreach ($hive in @(@{ Raiz = 'HKCU:'; Todos = $false }, @{ Raiz = 'HKLM:'; Todos = $true })) {
        $key = "$($hive.Raiz)\Software\Microsoft\Windows\CurrentVersion\Uninstall\$innoAppKey"
        try {
            $location = [string](Get-ItemProperty -LiteralPath $key -Name InstallLocation -ErrorAction Stop).InstallLocation
            if ($location -and $location.TrimEnd('\') -eq $folder) { return @{ Tipo = 'Inno'; Todos = $hive.Todos } }
        } catch { }
    }
    if ($folder -eq (Join-Path $env:ProgramFiles 'Clean IA App')) { return @{ Tipo = 'Msi'; Todos = $true } }
    return @{ Tipo = 'Portable'; Todos = $false }
}

# El archivo del Release que corresponde a esa instalación. Solo se acepta si viene del repositorio
# y GitHub publica su SHA-256.
function Select-UpdateAsset($release, [string]$kind) {
    $pattern = switch ($kind) {
        'Inno' { '^Setup-Clean-IA-App-\d+\.\d+\.\d+\.exe$' }
        'Msi' { '^Setup-Clean-IA-App\.msi$' }
        default { '^CleanIAApp\.exe$' }
    }
    $prefix = "$repoUrl/releases/download/"
    foreach ($asset in @($release.assets)) {
        if (-not $asset) { continue }
        $url = [string]$asset.browser_download_url
        if ([string]$asset.name -match $pattern -and $url.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase) -and
            [string]$asset.digest -match '^sha256:([0-9a-fA-F]{64})$') {
            return @{ Nombre = [string]$asset.name; Url = $url; Sha256 = $Matches[1] }
        }
    }
    return $null
}

function Save-UpdateFile($asset, [string]$folder) {
    [void][IO.Directory]::CreateDirectory($folder)
    $file = Join-Path $folder $asset.Nombre
    $partial = "$file.parcial"
    $client = New-WebClient
    try { $client.DownloadFile($asset.Url, $partial) } finally { $client.Dispose() }
    # Con .NET y no con Get-FileHash: ese cmdlet vive en un módulo que puede no cargar (ver Launcher.cs).
    $sha = [Security.Cryptography.SHA256]::Create()
    $stream = [IO.File]::OpenRead($partial)
    try { $hash = [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '') } finally { $stream.Dispose(); $sha.Dispose() }
    if ($hash -ne $asset.Sha256) {
        Remove-Item -LiteralPath $partial -Force
        throw 'El archivo descargado no coincide con el publicado en GitHub; no lo instalo.'
    }
    if ([IO.File]::Exists($file)) { [IO.File]::Delete($file) }
    [IO.File]::Move($partial, $file)
    return $file
}

# Si esta copia está firmada, la nueva tiene que estar firmada con el mismo certificado.
function Test-UpdateSignature([string]$exePath, [string]$file) {
    if (-not $exePath -or -not [IO.File]::Exists($exePath)) { return }
    $current = Get-AuthenticodeSignature -LiteralPath $exePath
    if ($current.Status -ne 'Valid') { return }
    $new = Get-AuthenticodeSignature -LiteralPath $file
    if ($new.Status -ne 'Valid' -or $new.SignerCertificate.Thumbprint -ne $current.SignerCertificate.Thumbprint) {
        Remove-Item -LiteralPath $file -Force
        throw 'La versión nueva no está firmada por el mismo autor; no la instalo.'
    }
}

# Entrada: Exe, Version (la actual), Forzar, Fallida (@{Version; Fecha}), Mudar y, para las pruebas, Release.
# Mudar: pasar de «para todos los usuarios» a «solo para mi cuenta»; también sirve la misma versión que ya está.
function Find-Update($request) {
    $current = $null
    if (-not [version]::TryParse([string]$request.Version, [ref]$current)) { return @{ Estado = 'SinVersion' } }
    $release = if ($request.Release) { $request.Release } else { Get-LatestRelease }
    if ($release.draft -or $release.prerelease -or [string]$release.tag_name -notmatch '^v(\d+\.\d+\.\d+)$') {
        return @{ Estado = 'AlDia' }
    }
    $text = $Matches[1]
    if ([version]$text -lt $current -or ([version]$text -eq $current -and -not $request.Mudar)) { return @{ Estado = 'AlDia'; Version = $text } }
    $failed = $request.Fallida
    if (-not $request.Forzar -and $failed -and $failed.Version -eq $text -and
        ((Get-Date) - [DateTime]::Parse($failed.Fecha)).TotalDays -lt 3) {
        return @{ Estado = 'Omitida'; Version = $text }
    }
    $kind = Get-InstallKind $request.Exe
    $asset = Select-UpdateAsset $release $kind.Tipo
    if (-not $asset) { throw "La versión $text no tiene un archivo verificable para esta instalación." }
    $file = Save-UpdateFile $asset $updateFolder
    Test-UpdateSignature $request.Exe $file
    return @{ Estado = 'Descargada'; Version = $text; Archivo = $file; Tipo = $kind.Tipo; Todos = $kind.Todos; Notas = [string]$release.body
        Sha256 = [string]$asset.Sha256; Mudar = [bool]($request.Mudar -and $kind.Tipo -eq 'Inno' -and $kind.Todos) }
}

# Un PowerShell aparte espera a que la app se cierre, instala, deja el resultado y la vuelve a abrir.
$updaterScript = @'
$ErrorActionPreference = 'Stop'
$result = @{ Version = __VERSION__; Ok = $false; Mensaje = '' }
$exe = __EXE__
$held = $null
function Get-Setup([string]$hive) { Get-ItemProperty -LiteralPath "${hive}:\Software\Microsoft\Windows\CurrentVersion\Uninstall\__KEY__" -ErrorAction SilentlyContinue }
try {
    try { Wait-Process -Id __PID__ -Timeout 60 } catch { }
    if (Get-Process -Id __PID__ -ErrorAction SilentlyContinue) { throw 'La app no se cerró a tiempo.' }
    # Se vuelve a comprobar justo antes de instalar, y hasta terminar nadie puede cambiar el archivo.
    $held = [IO.File]::Open(__FILE__, 'Open', 'Read', 'Read')
    if ([BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($held)).Replace('-', '') -ne __SHA__) { throw 'El archivo descargado cambió; no lo instalo.' }
    switch (__KIND__) {
        'Inno' {
            if (__MOVE__) {
                # Primero la copia nueva y después se quita la de todos: si no das permiso, queda todo como estaba.
                $process = Start-Process -FilePath __FILE__ -ArgumentList '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /NOCANCEL /CURRENTUSER' -Wait -PassThru
                $mine = Get-Setup 'HKCU'
                if ($process.ExitCode -ne 0 -or -not $mine) { throw "El instalador terminó con el código $($process.ExitCode)." }
                $quiet = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART'
                try {
                    Start-Process -FilePath ([string](Get-Setup 'HKLM').UninstallString).Trim('"') -ArgumentList $quiet -Verb RunAs -Wait
                    for ($wait = 0; $wait -lt 60 -and (Get-Setup 'HKLM'); $wait++) { Start-Sleep -Seconds 1 }
                    if (Get-Setup 'HKLM') { throw 'sigue instalada para todos' }
                    $exe = Join-Path ([string]$mine.InstallLocation) 'CleanIAApp.exe'
                } catch {
                    Start-Process -FilePath ([string]$mine.UninstallString).Trim('"') -ArgumentList $quiet -Wait
                    throw "No cambié nada: hacía falta tu permiso para quitar la copia de todos los usuarios."
                }
                $process = $null
            } elseif (__ALL__) {
                $process = Start-Process -FilePath __FILE__ -ArgumentList '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /NOCANCEL /ALLUSERS' -Verb RunAs -Wait -PassThru
            } else {
                $process = Start-Process -FilePath __FILE__ -ArgumentList '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /NOCANCEL /CURRENTUSER' -Wait -PassThru
            }
            if ($process -and $process.ExitCode -ne 0) { throw "El instalador terminó con el código $($process.ExitCode)." }
        }
        'Msi' {
            $process = Start-Process -FilePath msiexec.exe -ArgumentList ('/i "{0}" /qn /norestart' -f __FILE__) -Verb RunAs -Wait -PassThru
            if ($process.ExitCode -notin 0, 3010) { throw "El instalador terminó con el código $($process.ExitCode)." }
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
if (__REOPEN__) { Start-Process -FilePath $exe -ArgumentList __REOPEN__ } else { Start-Process -FilePath $exe }
'@

function ConvertTo-Literal($value) {
    if ($value -is [bool]) { if ($value) { return '$true' } else { return '$false' } }
    if ($value -is [int]) { return [string]$value }
    return "'" + ([string]$value).Replace("'", "''") + "'"
}

function Get-UpdaterScript($update, [string]$exePath, [string]$reopenArgs, [int]$processId) {
    $values = [ordered]@{
        __VERSION__ = [string]$update.Version; __PID__ = $processId; __KIND__ = [string]$update.Tipo; __ALL__ = [bool]$update.Todos
        __FILE__ = [string]$update.Archivo; __EXE__ = $exePath; __RESULT__ = $updateResultFile; __REOPEN__ = $reopenArgs
        __SHA__ = ([string]$update.Sha256).ToUpperInvariant(); __MOVE__ = [bool]$update.Mudar
    }
    $script = $updaterScript.Replace('__KEY__', $innoAppKey)
    foreach ($name in $values.Keys) { $script = $script.Replace($name, (ConvertTo-Literal $values[$name])) }
    return $script
}

function Start-UpdateInstall($update, [string]$exePath, [string]$reopenArgs, [int]$processId) {
    if ([IO.File]::Exists($updateResultFile)) { [IO.File]::Delete($updateResultFile) }
    $script = Get-UpdaterScript $update $exePath $reopenArgs $processId
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($script))
    $shell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    Start-Process -FilePath $shell -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -EncodedCommand $encoded"
    Write-CleanupLog 'Actualización' "versión $($update.Version)" 0 "instalador $($update.Tipo) iniciado"
}

# Lo que dejó la última actualización; se lee una sola vez.
function Get-UpdateOutcome {
    $result = Read-Json $updateResultFile $null
    if ([IO.File]::Exists($updateResultFile)) { try { [IO.File]::Delete($updateResultFile) } catch { } }
    if ($result) {
        $detail = if ($result.Ok) { 'instalada' } else { "falló: $($result.Mensaje)" }
        Write-CleanupLog 'Actualización' "versión $($result.Version)" 0 $detail
    }
    return $result
}
