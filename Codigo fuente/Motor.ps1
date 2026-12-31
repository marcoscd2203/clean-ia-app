# Motor de NitroSweep: decide qué se puede limpiar, lo limpia y aprende de las decisiones.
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
    # Enteras, aunque se hayan usado hoy: no se pierde nada, pero la próxima vez el programa tarda más.
    'compilado'    = @{ Nombre = 'Compilaciones guardadas';    Tipo = 'cache';     Nivel = 'Sugerido'; SoloPreguntar = $true }
    # El programa sigue andando sin esto, pero lo usa: la próxima actualización baja entera.
    'paquetes'     = @{ Nombre = 'Paquetes para actualizar';   Tipo = 'cache';     Nivel = 'Sugerido'; SoloPreguntar = $true }
    'temporales'   = @{ Nombre = 'Archivos temporales';        Tipo = 'cache';     Nivel = 'Automatico' }
    # SoloPreguntar: nunca pasa a Automático, ni siquiera importando ajustes.
    'windows'      = @{ Nombre = 'Windows (pide permiso)';     Tipo = 'cache';     Nivel = 'Sugerido'; SoloPreguntar = $true }
    'modelos'      = @{ Nombre = 'Modelos de IA sin usar';     Tipo = 'sugerencia'; Nivel = 'Sugerido' }
    'duplicados'   = @{ Nombre = 'Archivos duplicados';        Tipo = 'sugerencia'; Nivel = 'Sugerido' }
    # A pedido, con un botón: nunca entra en la limpieza automática ni tiene nivel propio.
    'parecidas'    = @{ Nombre = 'Fotos parecidas';            Tipo = 'sugerencia'; Nivel = 'Sugerido'; APedido = $true }
    'videos'       = @{ Nombre = 'Videos repetidos';           Tipo = 'sugerencia'; Nivel = 'Sugerido'; APedido = $true }
    'modelos-dup'  = @{ Nombre = 'Modelos repetidos';          Tipo = 'sugerencia'; Nivel = 'Sugerido' }
    'modelos-comfy' = @{ Nombre = 'Modelos de ComfyUI sin usar'; Tipo = 'sugerencia'; Nivel = 'Sugerido'; SoloPreguntar = $true }
    'entornos'     = @{ Nombre = 'Entornos de Python sin usar'; Tipo = 'sugerencia'; Nivel = 'Sugerido' }
    'proyectos'    = @{ Nombre = 'Proyectos de programación viejos'; Tipo = 'sugerencia'; Nivel = 'Sugerido'; SoloPreguntar = $true }
    'capturas'     = @{ Nombre = 'Capturas de pantalla viejas';   Tipo = 'sugerencia'; Nivel = 'Sugerido'; SoloPreguntar = $true }
    'comprimidos'  = @{ Nombre = 'Comprimidos ya descomprimidos'; Tipo = 'sugerencia'; Nivel = 'Sugerido' }
    'emuladores'   = @{ Nombre = 'Android y Gradle sin usar';  Tipo = 'sugerencia'; Nivel = 'Sugerido'; SoloPreguntar = $true }
    'instaladores' = @{ Nombre = 'Instaladores viejos';        Tipo = 'sugerencia'; Nivel = 'Sugerido' }
    'grandes'      = @{ Nombre = 'Archivos grandes sin usar';  Tipo = 'sugerencia'; Nivel = 'Sugerido' }
    'restos'       = @{ Nombre = 'Restos de programas';        Tipo = 'sugerencia'; Nivel = 'Sugerido' }
}
$script:unusedDays = 90
$LevelNames = [ordered]@{ Automatico = 'Automático'; Sugerido = 'Sugerido'; Nunca = 'Nunca' }

# ---------------------------------------------------------------- JSON

function ConvertTo-Hashtable($value) {
    if ('PcLook' -as [type]) {
        $table = [PcLook]::Table($value)
        if ($table -is [array]) { return ,$table }
        return $table
    }
    # Sin los ayudantes en C# (un script suelto que carga solo el motor): más lento, igual resultado. Si fallara, el archivo pasaría por dañado.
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

# Un turno por archivo, entre todos los hilos y copias de la app: al reemplazarlo, Windows deja un instante sin archivo.
function Enter-JsonTurn($path) {
    try {
        $turn = New-Object Threading.Mutex($false, ('Local\LimpiadorIA-datos-' + ($path.ToLowerInvariant() -replace '[\\/:]', '_')))
        # Si quien lo tenía se cerró de golpe, el turno pasa igual. Pasados tres segundos se sigue sin turno.
        try { $mine = $turn.WaitOne(3000) } catch [Threading.AbandonedMutexException] { $mine = $true }
        if ($mine) { return $turn }
        $turn.Dispose()
    } catch { }
}
function Exit-JsonTurn($turn) { if ($turn) { try { $turn.ReleaseMutex() } catch { }; $turn.Dispose() } }

# Lee sin trabar a quien está guardando. Si el archivo está ocupado (antivirus, copia de seguridad), insiste un segundo.
function Read-SharedText($path) {
    for ($try = 0; ; $try++) {
        try {
            $stream = New-Object IO.FileStream($path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]'ReadWrite, Delete')
            try { return (New-Object IO.StreamReader($stream, [Text.Encoding]::UTF8)).ReadToEnd() } finally { $stream.Dispose() }
        } catch {
            if ($try -ge 25) { throw }
            Start-Sleep -Milliseconds 40
        }
    }
}

# Archivos que no se pudieron leer: antes de pisarlos se guarda una copia.
$jsonUnread = @{}

function Read-Json($path, $default) {
    $turn = Enter-JsonTurn $path
    # Ocupado no es dañado: tomarlo por vacío hacía que el guardado siguiente borrara lo que había.
    try {
        if (-not [IO.File]::Exists($path)) { return $default }
        $text = Read-SharedText $path
    } catch { $jsonUnread[$path] = $true; return $default } finally { Exit-JsonTurn $turn }
    $jsonUnread.Remove($path)
    try {
        if ($text.Trim()) { return ConvertTo-Hashtable (ConvertFrom-Json $text) }
    } catch {
        # Un archivo dañado no detiene la app: se guarda aparte y se empieza de nuevo.
        try { Copy-Item -LiteralPath $path -Destination "$path.dañado" -Force } catch { }
    }
    return $default
}

function Write-Json($path, $value) {
    # La carpeta puede haber desaparecido con la app abierta (por ejemplo, al desinstalar).
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
    # Un temporal por hilo: dos tareas que guardan a la vez no se pisan.
    $temp = "$path.$PID-$([Threading.Thread]::CurrentThread.ManagedThreadId).tmp"
    $json = ConvertTo-Json -InputObject $value -Depth 8
    [IO.File]::WriteAllText($temp, $json, (New-Object Text.UTF8Encoding($false)))
    $turn = Enter-JsonTurn $path
    try {
        if ($jsonUnread[$path]) { try { [IO.File]::Copy($path, "$path.anterior", $true) } catch { }; $jsonUnread.Remove($path) }
        for ($try = 0; ; $try++) {
            try {
                if ([IO.File]::Exists($path)) { [IO.File]::Replace($temp, $path, [NullString]::Value) }
                else { [IO.File]::Move($temp, $path) }
                return
            } catch {
                if ($try -ge 25 -or -not [IO.File]::Exists($temp)) { try { [IO.File]::Delete($temp) } catch { }; throw }
                Start-Sleep -Milliseconds 40
            }
        }
    } finally { Exit-JsonTurn $turn }
}

function Get-FilesText($count) { if ($count -eq 1) { '1 archivo' } else { "$count archivos" } }
function Get-ItemsText($count) { if ("$count" -eq '1') { '1 elemento' } else { "$count elementos" } }
function Get-OldItemsText($count, $days) { if ($count -eq 1) { "1 elemento de más de $days días" } else { "$count elementos de más de $days días" } }

# ---------------------------------------------------------------- Ajustes

# Descargas puede estar movida a otra unidad: se lee la carpeta conocida de Windows.
function Get-DownloadsFolder {
    try {
        # Con la API del Registro: el catálogo la pide más de cien veces, y Get-ItemProperty tardaba medio segundo en total.
        $value = [Microsoft.Win32.Registry]::GetValue('HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders', '{374DE290-123F-4565-9164-39C4925E467B}', $null)
        if ($value) { return [Environment]::ExpandEnvironmentVariables($value) }
    } catch { }
    return (Join-Path $userProfile 'Downloads')
}

function Get-DefaultWatchedFolders {
    $downloads = Get-DownloadsFolder
    @([Environment]::GetFolderPath('DesktopDirectory'), $downloads) | Where-Object { $_ -and [IO.Directory]::Exists($_) }
}

# Se piden decenas de veces por minuto: mientras el archivo no cambie, se devuelve una copia de lo ya leído. Recién escrito no se
# guarda, porque dos cambios seguidos pueden quedar con la misma hora.
# Cuánto se agranda todo: letra, botones, filas y tarjetas, en la misma medida. Sale de la letra elegida en Ajustes y del tamaño de la ventana:
# desde 1180 × 760 para arriba crece la mitad de lo que crece la ventana, y el resto queda para ver más cosas.
# Las medidas van sin la escala de Windows, que ya se suma aparte. $screen: alto de la pantalla; un diálogo tiene que entrar siempre.
function Get-TextZoom([string]$size, [double]$width, [double]$height, [double]$screen) {
    $zoom = switch ($size) { 'Pequena' { 1.0 } 'Grande' { 1.25 } default { 1.1 } }
    $grow = [Math]::Min($width / 1180, $height / 760)
    if ($grow -gt 1) { $zoom *= [Math]::Min(1.8, 1 + ($grow - 1) / 2) }
    # La ventana más chica (640 × 520) está pensada para verse sin agrandar.
    $zoom = [Math]::Min($zoom, [Math]::Min([Math]::Min($width / 640, $height / 520), $screen / 690))
    [Math]::Max(1.0, [Math]::Floor($zoom * 20 + 0.001) / 20)
}

function Get-Settings {
    $file = New-Object IO.FileInfo($settingsFile)
    $stamp = if ($file.Exists) { "$settingsFile|$($file.LastWriteTimeUtc.Ticks)|$($file.Length)" }
    if ($stamp -and $script:settingsStamp -eq $stamp) { return Copy-Settings $script:settingsKept }
    $settings = Read-Settings
    if ($stamp -and ([DateTime]::UtcNow - $file.LastWriteTimeUtc).TotalSeconds -gt 2) { $script:settingsKept = Copy-Settings $settings; $script:settingsStamp = $stamp }
    return $settings
}

# Una copia aparte: quien la pidió puede cambiarla sin tocar la guardada.
function Copy-Settings([hashtable]$value) {
    $copy = $value.Clone()
    foreach ($key in @($copy.Keys)) {
        $item = $copy[$key]
        if ($item -is [hashtable]) { $copy[$key] = Copy-Settings $item }
        elseif ($item -is [array] -and $item.Count) { $copy[$key] = @(foreach ($part in $item) { if ($part -is [hashtable]) { Copy-Settings $part } else { , $part } }) }
    }
    return $copy
}

function Read-Settings {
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
        # Cuándo terminó bien el último análisis completo, haya avisado o no.
        UltimoAnalisis = $null
        TemaOscuro = $null
        ActualizarSolo = $true
        ContarVersion = $true
        UltimaBusquedaActualizacion = $null
        ActualizacionFallida = $null
        InstalacionesIA = $null
        AtajoGlobal = $true
        Administrador = $false
        NoMolestar = $true
        UltimoResumenMensual = $null
        AppsIgnoradas = @()
        VistaAplicaciones = 'Lista'
        VistaDisco = 'Lista'
        VistaOptimizar = 'Facil'
        OrdenAplicaciones = 'Uso'
        UltimaVersionVista = $null
        VersionOmitida = $null
        UltimoAvisoDisco = $null
        ResumenSemanal = $false
        Animaciones = $true
        UltimoResumenSemanal = $null
        AnalisisVisto = $null
        OptimizarSolo = $false
        Usos = @('juegos', 'internet', 'oficina')
        ModoJuego = $false
        MedirFps = $true
        Letra = 'Mediana'
        PuntoRestauracion = $true
        VigilarInstalaciones = $true
        DormirFondo = $false
        CerrarSinUso = $false
        DormirSi = @()
        DormirNo = @()
        JuegosSi = @()
        JuegosNo = @()
        JuegosOcultos = @()
        CerrarAlJugar = @()
        PerfilesJuego = @{}
        ArranqueApagado = @()
        Limitados = @()
        Tareas = @()
        MirarPicos = $true
        UltimoAvisoCalor = $null
        UltimoAvisoOptimizar = $null
        UltimoAvisoCierre = $null
        AltoDetalle = 0
        AltoResumen = 0
        UltimoAvisoDefender = $null
        # Resizable BAR apagado en el BIOS: cuándo se avisó por última vez.
        UltimoAvisoBar = $null
        AsistenteAcepto = $false
        AsistentePermiso = 0
        GeminiAyuda = $true
        RefriLiquida = $false
        VentTodos = ''
        VentUno = ''
        VentPrestado = $false
        PanelJuego = $false
        PanelEsquina = 'arriba-derecha'
        PanelDatos = @('fps', 'gpu-uso', 'gpu-temp', 'gpu-vent', 'cpu-uso', 'cpu-temp', 'ram-uso')
        PanelBarra = $false
        PanelTamano = 1
        PanelColor = 0
        PanelFondo = 0
        PanelTeclas = $false
        PanelVisto = $false
        # Ctrl+Shift+F9, F10 y F11, como los guarda Windows.
        TeclaActivar = 196728
        TeclaMostrar = 196729
        TeclaEsquina = 196730
        Idioma = 'auto'
    }
    $saved = Read-Json $settingsFile @{}
    foreach ($key in @($saved.Keys)) { $defaults[$key] = $saved[$key] }
    foreach ($key in 'Niveles', 'PerfilesJuego') { if ($defaults[$key] -isnot [hashtable]) { $defaults[$key] = @{} } }
    $defaults.Exclusiones = @($defaults.Exclusiones | Where-Object { $_ })
    $defaults.CarpetasVigiladas = @($defaults.CarpetasVigiladas | Where-Object { $_ })
    if ($defaults.VistaAplicaciones -notin 'Lista', 'Cuadricula', 'Iconos') { $defaults.VistaAplicaciones = 'Lista' }
    if ($defaults.VistaOptimizar -notin 'Facil', 'Todo') { $defaults.VistaOptimizar = 'Facil' }
    if ($defaults.VistaDisco -notin 'Lista', 'Mapa') { $defaults.VistaDisco = 'Lista' }
    if ($defaults.OrdenAplicaciones -notin 'Uso', 'Nombre', 'Tamaño', 'Último uso', 'Instalada') { $defaults.OrdenAplicaciones = 'Uso' }
    foreach ($name in 'AppsIgnoradas', 'Usos', 'JuegosSi', 'JuegosNo', 'JuegosOcultos', 'CerrarAlJugar', 'DormirSi', 'DormirNo', 'Limitados', 'Tareas') { $defaults[$name] = @($defaults[$name] | Where-Object { $_ }) }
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

function Test-SafePath($path) { [FileTools]::SafePath($path, [string[]]$driveRoots, $windowsPrefix) }

# Barrera de la limpieza: ¿esa carpeta es tuya, o adentro tiene algo tuyo? Documentos, fotos, partidas, conversaciones y teléfonos virtuales nunca son una caché.
# Con $installed, la app de IA que instalaste adentro de Documentos o Descargas puede limpiar su propia carpeta temporal.
function Test-PersonalPath([string]$path, [bool]$installed = $false) {
    [FileTools]::PersonalPath($path, $installed, $userProfile, $localAppData, $roamingAppData, (Get-DownloadsFolder))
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
    if (([IO.Directory]::Exists($path) -or [IO.File]::Exists($path)) -and -not $entry.Rutas.Contains($path)) { $entry.Rutas.Add($path) }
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

# ¿Al disco de Windows le queda poco? Entonces se espera menos antes de limpiar.
function Test-LowSpace($settings, $drive = (New-Object IO.DriveInfo($systemRoot))) {
    return $drive.AvailableFreeSpace -lt [Math]::Max([long]$settings.UmbralGB * 1GB, [long](0.1 * $drive.TotalSize))
}

# $low: con poco lugar, lo que se guarda por las dudas dura menos. Los sombreadores no: rehacerlos traba los juegos.
function Get-CacheCatalog($settings, $low = $null) {
    if (-not $settings) { $settings = Get-Settings }
    if ($null -eq $low) { $low = try { Test-LowSpace $settings } catch { $false } }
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
    # El paquete con el que se instaló el navegador. Chrome ya no lo usa y él mismo lo borra. Brave y Vivaldi le aplican la próxima actualización:
    # sin él bajan el instalador entero. Por eso el de la versión instalada se ofrece aparte y solo el de versiones anteriores se limpia solo.
    # El setup.exe de al lado sirve para desinstalar y no se toca.
    foreach ($browser in @(@('Chrome', 'Google\Chrome', 'chrome.7z'), @('Brave', 'BraveSoftware\Brave-Browser', 'chrome.7z'), @('Vivaldi', 'Vivaldi', 'vivaldi.7z'))) {
        $versions = @(Get-ChildFolders "$localAppData\$($browser[1])\Application" | Where-Object { (Split-Path $_ -Leaf) -match '^\d+(\.\d+){1,3}$' } | Sort-Object { [Version](Split-Path $_ -Leaf) } -Descending)
        for ($i = 0; $i -lt $versions.Count; $i++) {
            $package = "$($versions[$i])\Installer\$($browser[2])"
            if ($i -or $browser[0] -eq 'Chrome') { Add-CatalogPath $table 'apps:instaladores' 'Navegadores · instalador ya usado' 'navegadores' '^setup$' $package 3 }
            else { Add-CatalogPath $table "paquete:$($browser[0].ToLowerInvariant())" "$($browser[0]) · paquete para actualizar" 'paquetes' '^setup$' $package 3 }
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
    # Versiones nuevas que un programa bajó y nunca instaló. Si todavía la necesita, la vuelve a bajar.
    foreach ($folder in Get-ChildFolders $localAppData) { if ($folder -like '*-updater') { Add-CatalogPath $table 'apps:actualizaciones' 'Actualizaciones sin instalar' 'apps' $null "$folder\pending" 14 } }
    foreach ($path in $logs) { Add-CatalogPath $table 'apps:registros' 'Registros viejos de programas' 'apps' $null $path 14 }

    # Instaladores que NVIDIA App ya usó: controlador y app. Si hacen falta, los vuelve a bajar.
    $ota = "$env:ProgramData\NVIDIA Corporation\NVIDIA App\UpdateFramework\ota-artifacts"
    Add-CatalogPath $table 'apps:nvidia-descargas' 'NVIDIA App · descargas viejas' 'apps' $null $ota 0
    $table['apps:nvidia-descargas'].Reposo = 3
    $table['apps:nvidia-descargas'].Contenedores = @(foreach ($channel in Get-ChildFolders $ota) { $channel; "$channel\post-processing" })

    # Sombreadores y Windows: solo lo que no se usó en una semana.
    $localLow = Join-Path (Split-Path $localAppData) 'LocalLow'
    Add-CatalogPath $table 'sys:d3d' 'Windows · DirectX' 'sistema' $null (Join-Path $localAppData 'D3DSCache') 7
    foreach ($path in "$localAppData\NVIDIA\DXCache","$localAppData\NVIDIA\GLCache","$localLow\NVIDIA\PerDriverVersion\DXCache","$localLow\NVIDIA\DXCache") {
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

    Add-CatalogPath $table 'dev:cargo' 'Rust (descargas)' 'desarrollo' $null "$(if ($env:CARGO_HOME) { $env:CARGO_HOME } else { "$userProfile\.cargo" })\registry\cache" 30
    Add-CatalogPath $table 'dev:composer' 'Composer (descargas)' 'desarrollo' $null "$localAppData\Composer\files" 14
    Add-CatalogPath $table 'dev:electron' 'Electron (descargas)' 'desarrollo' $null "$localAppData\electron\Cache" 14
    # Go y compañía guardan cada compilación. Go borra solo lo que nadie usó en cinco días: con proyectos grandes igual llega a varios GB.
    $go = if ($env:GOCACHE) { $env:GOCACHE } else { "$localAppData\go-build" }
    # La carpeta se puede elegir: solo cuenta si adentro tiene la forma de una caché de Go.
    if ([IO.Directory]::Exists("$go\00") -and [IO.Directory]::Exists("$go\ff")) { Add-CatalogPath $table 'todo:go' 'Go · compilaciones' 'compilado' '^(go|compile|link|gopls)$' $go 0 }
    Add-CatalogPath $table 'todo:sccache' 'Rust y C++ · compilaciones (sccache)' 'compilado' '^sccache$' "$localAppData\Mozilla\sccache\cache" 0
    Add-CatalogPath $table 'todo:ccache' 'C++ · compilaciones (ccache)' 'compilado' '^(ccache|cl|clang|gcc)$' "$localAppData\ccache" 0
    Add-CatalogPath $table 'todo:vcpkg' 'vcpkg · paquetes compilados' 'compilado' '^vcpkg$' "$localAppData\vcpkg\archives" 0

    # Lo que los instaladores de NVIDIA y AMD descomprimen en la raíz del disco y dejan ahí.
    foreach ($path in @("${systemRoot}NVIDIA\DisplayDriver") + @(Get-ChildFolders "${systemRoot}AMD" | Where-Object { (Split-Path $_ -Leaf) -match '(?i)radeon|adrenalin|amd-software|chipset|whql' })) { Add-CatalogPath $table 'apps:controladores' 'Instaladores de la placa de video' 'apps' $null $path 0 }
    if ($table.Contains('apps:controladores')) { $table['apps:controladores'].Reposo = 7 }

    # Creación: vistas previas y paquetes que cada programa vuelve a armar o a bajar.
    foreach ($name in 'Media Cache Files', 'Media Cache') { Add-CatalogPath $table 'app:adobe' 'Adobe · vistas previas' 'apps' '^(adobe premiere|afterfx|adobe media encoder|adobe audition)' "$roamingAppData\Adobe\Common\$name" 30 }
    Add-CatalogPath $table 'dev:unity' 'Unity · paquetes' 'desarrollo' '^unity' "$localAppData\Unity\cache\packages" 30
    Add-CatalogPath $table 'dev:unreal' 'Unreal Engine · datos compilados' 'desarrollo' '^(ue4|unreal)editor' "$localAppData\UnrealEngine\Common\DerivedDataCache" 30

    # Temporales del usuario, como el Sensor de almacenamiento.
    $temp = [IO.Path]::GetTempPath().TrimEnd('\')
    Add-CatalogPath $table 'tmp:usuario' 'Temporales del usuario' 'temporales' $null $temp 7
    $table['tmp:usuario'].Excluir = @("$temp\WinhanceWIM")
    # Lo que nadie toca hace 2 días se va entero; en lo que sigue en uso, solo los archivos de más de 7.
    $table['tmp:usuario'].Reposo = 2
    # Claude guarda cada sesión en su carpeta: se mira una por una, porque la de arriba siempre está en uso.
    $table['tmp:usuario'].Contenedores = @("$temp\claude") + @(Get-ChildFolders "$temp\claude")

    if ($low) {
        foreach ($entry in $table.Values) {
            if ($entry.Categoria -eq 'sistema') { continue }
            if ($entry.EdadDias -gt 5) { $entry.EdadDias = [Math]::Max(3, [int][Math]::Floor($entry.EdadDias / 3)) }
            if ($entry.Reposo -gt 1) { $entry.Reposo = [int][Math]::Ceiling($entry.Reposo / 2) }
        }
    }

    $downloads = Get-DownloadsFolder
    foreach ($entry in @($table.Values)) {
        # Las mismas barreras que Test-SafePath, Test-PersonalPath y Test-Excluded, con la lista entera.
        $paths = [FileTools]::CleanPaths($entry.Rutas.ToArray(), ($entry.Categoria -eq 'apps-ia'), [string[]]$driveRoots, $windowsPrefix, $userProfile, $localAppData, $roamingAppData, $downloads, [string[]]@($settings.Exclusiones))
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
            $path = $pending.Pop()
            # Adentro del try: con una ruta de más de 260 letras ya falla al crearlo.
            try {
                $folder = New-Object IO.DirectoryInfo($path)
                if (-not $folder.Exists -or ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint)) { continue }
                foreach ($file in $folder.GetFiles($place[1])) { if (-not ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -and ($part -eq 'descargas' -or $file.LastWriteTime -lt $old)) { $file } }
                if ($place[2]) { foreach ($child in $folder.GetDirectories()) { $pending.Push($child.FullName) } }
            } catch { }
        }
    }
}

# Controladores que quedaron de versiones anteriores: del mismo fabricante y para lo mismo, todos menos el más nuevo.
# $entries: Carpeta, Inf (oem12.inf), Marca, Clase, Fecha y Version. Sin eso, los lee de Windows.
function Get-OldDriverPackages([string]$windows, $entries = $null) {
    if ($null -eq $entries) {
        $base = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey('SYSTEM\DriverDatabase\DriverPackages')
        if (-not $base) { return }
        $entries = @(foreach ($name in $base.GetSubKeyNames()) {
            $key = $base.OpenSubKey($name)
            if (-not $key) { continue }
            $data = $key.GetValue('Version')
            if ($data -is [byte[]] -and $data.Length -ge 40) {
                [pscustomobject]@{ Carpeta = $name; Inf = [string]$key.GetValue(''); Marca = [string]$key.GetValue('Provider'); Clase = [BitConverter]::ToString($data, 8, 16); Fecha = [BitConverter]::ToInt64($data, 24); Version = [BitConverter]::ToUInt64($data, 32) }
            }
            $key.Close()
        })
        $base.Close()
    }
    $groups = @{}
    foreach ($entry in $entries) {
        # Los que trae Windows no se tocan: solo los que se instalaron aparte.
        if ($entry.Inf -notmatch '^oem\d+\.inf$' -or $entry.Carpeta -notmatch '^(.+\.inf)_') { continue }
        $id = "$($Matches[1])|$($entry.Marca)|$($entry.Clase)".ToLower()
        if (-not $groups[$id]) { $groups[$id] = New-Object Collections.ArrayList }
        [void]$groups[$id].Add($entry)
    }
    foreach ($id in $groups.Keys) {
        if ($groups[$id].Count -lt 2) { continue }
        foreach ($entry in @($groups[$id] | Sort-Object Fecha, Version -Descending | Select-Object -Skip 1)) {
            $size = 0L
            try { foreach ($file in (New-Object IO.DirectoryInfo([IO.Path]::Combine($windows, 'System32\DriverStore\FileRepository', $entry.Carpeta))).GetFiles('*', 'AllDirectories')) { $size += $file.Length } } catch { }
            [pscustomobject]@{ Inf = $entry.Inf; Carpeta = $entry.Carpeta; Bytes = $size }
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
    if ($part -eq 'controladores') {
        if (-not $real) { return $result }
        foreach ($driver in @(Get-OldDriverPackages $windows)) {
            # Sin /force: si alguna pieza lo está usando, Windows se niega y queda donde estaba.
            & "$windows\System32\cmd.exe" /d /c "pnputil /delete-driver $($driver.Inf) >nul 2>&1"
            if ($LASTEXITCODE -in 0, 3010) { $result.Bytes += $driver.Bytes; $result.Archivos++ } else { $result.Fallidos++ }
        }
        return $result
    }
    if ($part -eq 'descargas' -and $real) {
        # Lo que se guarda para compartirlo con otras PC. Lo borra Windows.
        try {
            $size = [long](Get-ChildItem -LiteralPath "$windows\ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache" -Recurse -File -Force -ErrorAction Stop | Measure-Object Length -Sum).Sum
            if ($size) { Delete-DeliveryOptimizationCache -Force -ErrorAction Stop; $result.Bytes += $size }
        } catch { }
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
    controladores = @('Controladores viejos', 'Versiones anteriores de la placa de video y otras piezas. Queda la más nueva, y la que esté en uso no se toca. Después no se puede volver a una anterior.')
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
    $functions = @(foreach ($name in 'Get-WindowsLeftFiles', 'Get-OldDriverPackages', 'Clear-WindowsPart') { "function $name {$((Get-Command $name -CommandType Function).Definition)}" }) -join "`n"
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

# ---------------------------------------------------------------- Espacio de Windows

# Lo que Windows guarda por las dudas y se puede achicar: la versión anterior, la hibernación, los puntos de
# restauración y la compresión de sus propios archivos. Todo pide permiso y siempre se pregunta.
$windowsSpaceParts = [ordered]@{
    anterior     = @('Versión anterior de Windows', 'Windows.old: la copia que quedó de la actualización. Borrarla impide volver a esa versión desde Configuración.')
    sobras       = @('Restos de una actualización de Windows', 'Los archivos con los que Windows preparó una versión nueva y no borró. Ya no hacen falta.')
    hibernacion  = @('Hibernación', 'Apaga la hibernación y borra su archivo. También se apaga el inicio rápido: la compu tarda unos segundos más en prender.')
    restauracion = @('Puntos de restauración viejos', 'Deja solo el último punto de restauración del disco del sistema.')
    compactar    = @('Comprimir Windows', 'Comprime los archivos de Windows con su propia herramienta (CompactOS). Libera de 2 a 5 GB y se puede deshacer. Tarda varios minutos.')
}

# Las carpetas que arma Windows para pasar a otra versión, si nadie las tocó en diez días. También corre como administrador.
function Get-UpgradeLeftovers([string]$root) {
    foreach ($name in '$Windows.~BT', '$Windows.~WS', '$GetCurrent') {
        $folder = New-Object IO.DirectoryInfo("$root\$name")
        if ($folder.Exists -and -not ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint) -and $folder.LastWriteTime -lt (Get-Date).AddDays(-10)) { $folder.FullName }
    }
}

function Get-WindowsSpaceInfo([string]$root = $systemRoot.TrimEnd('\')) {
    $old = "$root\Windows.old"
    $hiber = "$root\hiberfil.sys"
    $items = New-Object Collections.Generic.List[object]
    if ([IO.Directory]::Exists($old)) {
        $since = try { ([IO.DirectoryInfo]$old).CreationTime } catch { $null }
        $items.Add([pscustomobject]@{ Parte = 'anterior'; Nombre = $windowsSpaceParts.anterior[0]; Texto = $windowsSpaceParts.anterior[1]; Bytes = $null; Desde = $since })
    }
    $left = @(Get-UpgradeLeftovers $root)
    if ($left.Count) {
        $size = 0L; foreach ($path in $left) { try { $size += [FileTools]::Measure($path, 0).Bytes } catch { } }
        $items.Add([pscustomobject]@{ Parte = 'sobras'; Nombre = $windowsSpaceParts.sobras[0]; Texto = $windowsSpaceParts.sobras[1]; Bytes = $size; Desde = $null })
    }
    if ([IO.File]::Exists($hiber)) {
        $size = try { ([IO.FileInfo]$hiber).Length } catch { $null }
        $items.Add([pscustomobject]@{ Parte = 'hibernacion'; Nombre = $windowsSpaceParts.hibernacion[0]; Texto = $windowsSpaceParts.hibernacion[1]; Bytes = $size; Desde = $null })
    }
    $items.Add([pscustomobject]@{ Parte = 'restauracion'; Nombre = $windowsSpaceParts.restauracion[0]; Texto = $windowsSpaceParts.restauracion[1]; Bytes = $null; Desde = $null })
    $compact = $false
    try {
        $answer = @(& "$env:SystemRoot\System32\compact.exe" /CompactOS:query 2>$null) -join ' '
        $compact = $answer -match '(?i)(está en un estado compacto|is in the compact state)' -and $answer -notmatch '(?i)(no está en un estado compacto|is not in the compact state)'
    } catch { }
    if (-not $compact) { $items.Add([pscustomobject]@{ Parte = 'compactar'; Nombre = $windowsSpaceParts.compactar[0]; Texto = $windowsSpaceParts.compactar[1]; Bytes = $null; Desde = $null }) }
    return $items.ToArray()
}

# Corre como administrador: no depende de nada más que de sí misma. Devuelve cuánto espacio quedó libre.
function Clear-WindowsSpacePart([string]$root, [string]$part) {
    $result = @{ Parte = $part; Bytes = 0L; Motivo = '' }
    $drive = New-Object IO.DriveInfo($root.Substring(0, 1))
    $before = $drive.AvailableFreeSpace
    $system = Join-Path $env:SystemRoot 'System32'
    switch ($part) {
        { $_ -in 'anterior', 'sobras' } {
            $folders = @(if ($part -eq 'sobras') { Get-UpgradeLeftovers $root } elseif ([IO.Directory]::Exists("$root\Windows.old")) { "$root\Windows.old" })
            if (-not $folders.Count) { $result.Motivo = 'ya no estaba'; return $result }
            foreach ($old in $folders) {
            # Los archivos son de TrustedInstaller: primero pasan a ser de Administradores, sin preguntas ni idioma.
            # Por cmd, para que los avisos de los programas no corten el script.
            & "$system\cmd.exe" /d /c "icacls `"$old`" /setowner *S-1-5-32-544 /T /C /Q >nul 2>&1"
            & "$system\cmd.exe" /d /c "icacls `"$old`" /grant *S-1-5-32-544:F /T /C /Q >nul 2>&1"
            & "$system\cmd.exe" /d /c "attrib -r -s -h `"$old\*`" /s /d >nul 2>&1 & rd /s /q `"$old`" >nul 2>&1"
            if ([IO.Directory]::Exists($old)) { $result.Motivo = 'quedaron archivos que Windows no dejó borrar' }
            }
        }
        'hibernacion' {
            & "$system\cmd.exe" /d /c "powercfg /hibernate off >nul 2>&1"
            if ($LASTEXITCODE) { $result.Motivo = "Windows no la apagó (código $LASTEXITCODE)" }
        }
        'restauracion' {
            $volume = (Get-CimInstance Win32_Volume -Filter "DriveLetter='$($root.Substring(0, 2))'" -ErrorAction Stop).DeviceID
            $copies = @(Get-CimInstance Win32_ShadowCopy -ErrorAction Stop | Where-Object { $_.VolumeName -eq $volume } | Sort-Object InstallDate)
            if ($copies.Count -le 1) { $result.Motivo = 'no había puntos viejos'; return $result }
            foreach ($copy in $copies[0..($copies.Count - 2)]) { $copy | Remove-CimInstance -ErrorAction SilentlyContinue }
        }
        'compactar' {
            & "$system\cmd.exe" /d /c "compact /CompactOS:always >nul 2>&1"
            if ($LASTEXITCODE) { $result.Motivo = "Windows no pudo (código $LASTEXITCODE)" }
        }
    }
    $result.Bytes = [Math]::Max(0L, $drive.AvailableFreeSpace - $before)
    return $result
}

# Un solo pedido de permiso para todo lo elegido. El trabajo va entero en la línea de comandos.
function Invoke-WindowsSpace([string[]]$parts, $progress) {
    $parts = @($parts | Where-Object { $windowsSpaceParts.Contains($_) })
    if (-not $parts.Count) { return @() }
    $work = Join-Path $dataFolder 'windows'
    [void][IO.Directory]::CreateDirectory($work)
    $answer = Join-Path $work 'espacio.json'
    if ([IO.File]::Exists($answer)) { [IO.File]::Delete($answer) }
    $function = @(foreach ($name in 'Get-UpgradeLeftovers', 'Clear-WindowsSpacePart') { "function $name {$((Get-Command $name -CommandType Function).Definition)}" }) -join "`n"
    $names = ($parts | ForEach-Object { "'$_'" }) -join ','
    $root = $systemRoot.TrimEnd('\')
    $script = "`$ErrorActionPreference='Stop'`n$function`n`$r=@(foreach(`$p in $names){try{Clear-WindowsSpacePart $(ConvertTo-Literal $root) `$p}catch{@{Parte=`$p;Bytes=0;Motivo=`$_.Exception.Message}}})`n[IO.File]::WriteAllText($(ConvertTo-Literal $answer),(ConvertTo-Json @{Lista=`$r} -Depth 4),(New-Object Text.UTF8Encoding(`$false)))"
    $script = (($script -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('#') }) -join "`n")
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($script))
    if ($progress) { $progress.Texto = if ($parts -contains 'compactar' -or $parts -contains 'anterior') { 'Windows está trabajando. Puede tardar varios minutos…' } else { 'Achicando lo que guarda Windows…' } }
    try {
        $process = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -Verb RunAs -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -EncodedCommand $encoded"
        $process.WaitForExit()
    } catch { return @(foreach ($part in $parts) { [pscustomobject]@{ Parte = $part; Nombre = $windowsSpaceParts[$part][0]; Bytes = 0L; Motivo = 'no diste permiso' } }) }
    $read = Read-Json $answer $null
    try { [IO.File]::Delete($answer) } catch { }
    $results = @(foreach ($part in $parts) {
        $item = @($read.Lista | Where-Object { $_.Parte -eq $part })[0]
        if (-not $item) { $item = @{ Bytes = 0L; Motivo = 'no terminó' } }
        [pscustomobject]@{ Parte = $part; Nombre = $windowsSpaceParts[$part][0]; Bytes = [long]$item.Bytes; Motivo = [string]$item.Motivo }
    })
    foreach ($result in $results) { if ($result.Bytes -gt 0) { Write-CleanupLog 'Espacio de Windows' $result.Nombre $result.Bytes $result.Motivo } }
    $total = [long](($results | Measure-Object Bytes -Sum).Sum)
    if ($total -gt 0) { Add-FreedRecord $total 'Espacio de Windows' }
    return $results
}

# ---------------------------------------------------------------- Limpieza a fondo del disco de Windows

# Todo lo que se puede liberar, junto: las cachés, lo de Windows que pide permiso y lo que guarda por las dudas. $rows sale de Measure-Catalog
# y $space de Get-WindowsSpaceInfo. Viene marcado solo lo que se vuelve a crear solo; lo que no tiene vuelta lo elige la persona.
# Los discos donde se puede limpiar a fondo: los internos, con el de Windows primero.
function Get-DeepDrives {
    $systemRoot
    [IO.DriveInfo]::GetDrives() | Where-Object { $_.IsReady -and $_.DriveType -eq 'Fixed' -and $_.Name -ne $systemRoot } | ForEach-Object { $_.Name }
}

# Lo que el catálogo tiene en un disco, más su carpeta Temp si la hay. Una entrada con carpetas en dos discos queda solo con las de este.
function Select-DriveCatalog($catalog, [string]$root, $settings = (Get-Settings)) {
    foreach ($entry in @($catalog | Where-Object { $_ })) {
        if ($entry.Admin) { if ($root -eq $systemRoot) { $entry }; continue }
        $here = @($entry.Rutas | Where-Object { ([string]$_).StartsWith($root, [StringComparison]::OrdinalIgnoreCase) })
        if (-not $here.Count) { continue }
        $copy = $entry.PSObject.Copy(); $copy.Rutas = New-Object Collections.Generic.List[string]; foreach ($path in $here) { $copy.Rutas.Add($path) }
        $copy
    }
    $table = [ordered]@{}
    foreach ($path in "${root}Temp", "${root}tmp") { if ((Test-SafePath $path) -and -not (Test-PersonalPath $path) -and -not (Test-Excluded $settings $path)) { Add-CatalogPath $table 'tmp:raiz' 'Carpeta Temp del disco' 'temporales' $null $path 0 } }
    if ($table.Contains('tmp:raiz')) { $table['tmp:raiz'].Reposo = 7; $table['tmp:raiz'].Excluir = @($settings.Exclusiones | ForEach-Object { $_.TrimEnd('\') }); $table['tmp:raiz'] }
}

function Get-DeepCleanPlan($rows, $space, [long]$bin = 0, $settings = (Get-Settings), [string]$root = $systemRoot) {
    $new = { param($id, $name, $text, $bytes, $on, $items, $unknown) [pscustomobject]@{ Id = $id; Nombre = $name; Texto = $text; Bytes = [long]$bytes; Marcado = [bool]$on; Elementos = @($items); SinMedir = [bool]$unknown } }
    $ours = @($rows | Where-Object { $_ -and ($_.Bytes -gt 0 -or $_.SinMedir) -and (Get-CategoryLevel $settings $_.Categoria) -ne 'Nunca' -and ($_.Entrada.Admin -or @($_.Entrada.Rutas | Where-Object { ([string]$_).StartsWith($root, [StringComparison]::OrdinalIgnoreCase) }).Count) })
    $open = @($ours | Where-Object { $_.Abierta }); $free = @($ours | Where-Object { -not $_.Abierta })
    $sum = { param($list) [long](@($list) | Measure-Object Bytes -Sum).Sum }
    $names = { param($list) $some = @($list | Sort-Object Bytes -Descending); $first = @($some | Select-Object -First 4 | ForEach-Object { $_.Nombre } | Select-Object -Unique); "$($first -join ', ')$(if ($some.Count -gt 4) { ' y más' })" }
    $caches = @($free | Where-Object { -not $_.Entrada.Admin -and $_.Categoria -notin 'temporales', 'compilado', 'paquetes' })
    if ($caches.Count) { & $new 'programas' 'Cachés de programas' "$(& $names $caches). Se vuelven a crear solas." (& $sum $caches) $true $caches }
    $temporary = @($free | Where-Object { $_.Categoria -eq 'temporales' -and $_.Id -ne 'tmp:raiz' })
    if ($temporary.Count) { & $new 'temporales' 'Archivos temporales' 'Lo que los programas dejaron y nadie tocó en días.' (& $sum $temporary) $true $temporary }
    foreach ($row in @($free | Where-Object { $_.Id -eq 'tmp:raiz' })) { & $new 'raiz|temp' $row.Nombre "Lo que hay en $(@($row.Entrada.Rutas)[0]) y nadie tocó en una semana. Fijate que no guardes nada tuyo ahí." $row.Bytes $false @($row) }
    foreach ($row in @($free | Where-Object { $_.Categoria -eq 'compilado' } | Sort-Object Bytes -Descending)) { & $new "todo|$($row.Id)" $row.Nombre 'No perdés nada: la próxima compilación tarda más, porque se arma de nuevo.' $row.Bytes $true @($row) }
    foreach ($row in @($free | Where-Object { $_.Categoria -eq 'paquetes' })) { & $new "todo|$($row.Id)" $row.Nombre 'El navegador sigue andando igual. La próxima actualización baja entera, en lugar de solo lo que cambió, y después lo vuelve a guardar.' $row.Bytes $false @($row) }
    foreach ($row in @($free | Where-Object { $_.Entrada.Admin })) { & $new "windows|$($row.Entrada.Admin)" $row.Nombre ([string]@($row.Entrada.Rutas)[0]) $row.Bytes ($row.Entrada.Admin -ne 'controladores') @($row) $row.SinMedir }
    # Solo lo que no cambia cómo funciona Windows. La hibernación, los puntos de restauración y la compresión se eligen aparte, en su tarjeta.
    foreach ($item in @($space | Where-Object { $_ -and $_.Parte -in 'anterior', 'sobras' })) { & $new "espacio|$($item.Parte)" $item.Nombre $item.Texto ([long]$item.Bytes) ($item.Parte -eq 'sobras') @($item.Parte) ($null -eq $item.Bytes) }
    if ($bin -gt 0) { & $new 'papelera' 'Papelera' 'Lo que borraste y todavía se puede recuperar. Después de esto, no.' $bin $false @() }
    if ($open.Count) { & $new 'abiertas' 'Está abierto y lo salto' "$(& $names $open). Cerralos antes si querés que los limpie también." (& $sum $open) $false @() }
}

# Qué hacer con cada fila de la limpieza a fondo.
function Get-DeepAdvice($item, $on) {
    if ($item.Id -eq 'abiertas') { 'Cerralo antes' } elseif ($on) { 'Conviene' } else { 'Elegís vos' }
}

function Get-DeepCleanTotal($plan) { [long](@($plan | Where-Object { $_.Marcado }) | Measure-Object Bytes -Sum).Sum }

function Invoke-DeepClean($plan, $progress, [string]$root = $systemRoot) {
    $drive = New-Object IO.DriveInfo($root); $before = $drive.AvailableFreeSpace
    $rows = @($plan | Where-Object { $_.Id -match '^(programas|temporales|raiz\||todo\||windows\|)' } | ForEach-Object { $_.Elementos })
    $clean = @(if ($rows.Count) { Invoke-CacheClean $rows $progress 'A fondo' })
    $parts = @($plan | Where-Object { $_.Id -like 'espacio|*' } | ForEach-Object { $_.Elementos })
    $space = @(if ($parts.Count) { Invoke-WindowsSpace $parts $progress })
    $bin = 0L
    if (@($plan | Where-Object { $_.Id -eq 'papelera' }).Count) {
        if ($progress) { $progress.Texto = 'Vaciando la Papelera…' }
        try { $usage = [DriveRecycleBin]::Query($root); [DriveRecycleBin]::Empty([IntPtr]::Zero, $root); $bin = [long]$usage.Bytes; Write-CleanupLog 'Papelera (A fondo)' $root $bin (Get-ItemsText $usage.Items); Add-FreedRecord $bin 'Papelera (A fondo)' } catch { }
    }
    [pscustomobject]@{ Limpieza = $clean; Espacio = $space; Papelera = $bin; Disco = $root.TrimEnd('\'); Antes = $before; Ahora = $drive.AvailableFreeSpace
                       Bytes = [long](@($clean) | Measure-Object Bytes -Sum).Sum + [long](@($space) | Measure-Object Bytes -Sum).Sum + $bin }
}

# Mide cada entrada del catálogo. $progress es un hashtable sincronizado opcional.
function Measure-Catalog($catalog, $progress) {
    $running = Get-RunningNames
    $index = 0
    foreach ($entry in $catalog) {
        $index++
        if ($progress) { $progress.Texto = "Midiendo $($entry.Nombre)…"; $progress.Hecho = $index; $progress.Total = $catalog.Count }
        $bytes = 0L; $files = 0
        # Si una parte no se puede medir, queda con lo que se llegó a sumar y las demás siguen.
        try { if ($entry.Admin -eq 'controladores') {
            foreach ($driver in @(Get-OldDriverPackages $windowsPrefix.TrimEnd('\'))) { $bytes += $driver.Bytes; $files++ }
        } elseif ($entry.Admin) {
            foreach ($file in @(if ($entry.Admin -ne 'componentes') { Get-WindowsLeftFiles $windowsPrefix.TrimEnd('\') $entry.Admin })) { $bytes += $file.Length; $files++ }
        } else {
            foreach ($path in $entry.Rutas) {
                $size = if ($entry.Reposo) { [FileTools]::MeasureUnits($path, $entry.Reposo, $entry.EdadDias, [string[]]@($entry.Contenedores), [string[]]@($entry.Excluir)) }
                        else { [FileTools]::Measure($path, $entry.EdadDias) }
                $bytes += $size.Bytes; $files += $size.Files
            }
        } } catch { }
        [pscustomobject]@{
            Id = $entry.Id; Nombre = $entry.Nombre; Categoria = $entry.Categoria; Bytes = $bytes; Archivos = $files
            Abierta = (Test-Running $entry.Proceso $running); Entrada = $entry; SinMedir = ($entry.Admin -eq 'componentes')
        }
    }
}

# Pone lo recién medido en el lugar de lo anterior. Lo que no se volvió a medir queda igual.
function Merge-CacheRows($rows, $fresh) {
    $new = @{}; foreach ($row in @($fresh | Where-Object { $_ })) { $new[[string]$row.Id] = $row }
    foreach ($row in @($rows | Where-Object { $_ })) { if ($new.ContainsKey([string]$row.Id)) { $new[[string]$row.Id] } else { $row } }
}

# ---------------------------------------------------------------- Registro

function Write-CleanupLog($action, $source, [long]$bytes, $detail) {
    $line = '{0} | {1} | {2} | {3} bytes | {4}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz'), $action, $source, $bytes, $detail
    [void][IO.Directory]::CreateDirectory($dataFolder)
    # De a uno: dos tareas que anotaban a la vez podían escribir en el mismo lugar.
    $turn = Enter-JsonTurn $logFile
    try {
        $stream = New-Object IO.FileStream($logFile, [IO.FileMode]::Append, [IO.FileAccess]::Write, [IO.FileShare]::ReadWrite)
        $writer = New-Object IO.StreamWriter($stream, (New-Object Text.UTF8Encoding($false)))
        try { $writer.WriteLine($line) } finally { $writer.Dispose() }
    } finally { Exit-JsonTurn $turn }
}

# Las últimas $max líneas del registro, de la más nueva a la más vieja.
function Get-CleanupLog([int]$max = 500) {
    if (-not [IO.File]::Exists($logFile)) { return @() }
    $lines = @()
    try {
        $stream = New-Object IO.FileStream($logFile, 'Open', 'Read', 'ReadWrite')
        $reader = New-Object IO.StreamReader($stream)
        try { $lines = @($reader.ReadToEnd() -split "`r?`n" | Where-Object { $_ }) } finally { $reader.Dispose() }
    } catch { return @() }
    $last = @($lines | Select-Object -Last $max)
    for ($i = $last.Count - 1; $i -ge 0; $i--) {
        $parts = $last[$i] -split ' \| ', 5
        if ($parts.Count -lt 4) { continue }
        $date = [DateTime]::MinValue
        if (-not [DateTime]::TryParse($parts[0], [ref]$date)) { continue }
        [pscustomobject]@{ Fecha = $date; Accion = $parts[1]; Origen = $parts[2]; Bytes = [long]($parts[3] -replace '[^\d-]', ''); Detalle = $(if ($parts.Count -gt 4) { $parts[4] } else { '' }) }
    }
}

# ---------------------------------------------------------------- Permisos de administrador

function Test-Elevated {
    return (New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# Solo si esta misma cuenta puede serlo. Con la clave de otra cuenta, la app miraría los archivos y los ajustes de esa otra.
function Test-CanElevate {
    return [bool]@([Security.Principal.WindowsIdentity]::GetCurrent().Claims | Where-Object { $_.Value -eq 'S-1-5-32-544' }).Count
}

# ¿Windows va a preguntar antes de dar permisos? Con el control de cuentas en «No notificar nunca» un administrador los recibe sin
# ventana, y esperar a que alguien la acepte es esperar para siempre.
function Test-ElevationPrompt {
    if (Test-Elevated) { return $false }
    if (-not (Test-CanElevate)) { return $true }
    try { $policy = Get-ItemProperty -LiteralPath 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Policies\System' -ErrorAction Stop } catch { return $true }
    return -not ($null -ne $policy.ConsentPromptBehaviorAdmin -and [int]$policy.ConsentPromptBehaviorAdmin -eq 0)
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

# $go: se pregunta antes de cada una; si dice que no, las que faltan quedan para después.
# $closeApps: lo abierto se cierra, se limpia y se vuelve a abrir. Sin eso (siempre en la limpieza automática), se omite.
function Invoke-CacheClean($rows, $progress, [string]$origin = 'Manual', [bool]$closeApps = $false, [scriptblock]$go = $null) {
    $running = Get-RunningNames
    $results = New-Object Collections.Generic.List[object]
    $admin = @{}
    Use-CleanupLock {
        $index = 0; $stopped = $false
        foreach ($row in $rows) {
            $index++
            $entry = $row.Entrada
            if ($progress) { $progress.Texto = "Limpiando $($entry.Nombre)…"; $progress.Hecho = $index; $progress.Total = @($rows).Count }
            $closed = $null; $reason = 'abierta'
            $result = [pscustomobject]@{ Nombre = $entry.Nombre; Bytes = 0L; Archivos = 0; Fallidos = 0; Omitida = $false; Error = $null; Motivo = $null; Cerrada = $false; SinAbrir = $false }
            $results.Add($result)
            if ($go -and -not $stopped) { $stopped = -not (& $go) }
            if ($stopped) { $result.Omitida = $true; $result.Motivo = 'después'; continue }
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
                    if (-not (Test-SafePath $path) -or (Test-PersonalPath $path ($entry.Categoria -eq 'apps-ia'))) { continue }
                    $done = if ($entry.Reposo) { [FileTools]::DeleteUnits($path, $entry.Reposo, $entry.EdadDias, [string[]]@($entry.Contenedores), [string[]]@($entry.Excluir)) }
                            else { [FileTools]::DeleteFiles($path, $entry.EdadDias, [string[]]@($entry.Excluir)) }
                    $result.Bytes += $done.Bytes; $result.Archivos += $done.Files; $result.Fallidos += $done.Failed
                    if (-not $result.Error) { $result.Error = $done.FirstError }
                }
                if ($result.Archivos -gt 0) { Write-CleanupLog "Caché ($origin)" $entry.Nombre $result.Bytes "$(Get-FilesText $result.Archivos)$(if ($result.Cerrada) { ', cerrada y vuelta a abrir' })" }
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
                if ($result.Bytes) { Write-CleanupLog "Windows ($origin)" $result.Nombre $result.Bytes (Get-FilesText $result.Archivos) }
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
    $threshold = switch ($category) { 'comprimidos' { 14 } 'instaladores' { 30 } 'emuladores' { 7 } 'duplicados' { 0 } 'parecidas' { 0 } 'videos' { 0 } 'modelos-dup' { 0 } 'modelos-comfy' { $script:unusedDays } 'restos' { 0 } default { $script:unusedDays } }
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
    foreach ($file in @(try { [IO.Directory]::GetFiles($manifests, '*', 'AllDirectories') } catch { })) {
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
$mediaExtensions = '.jpg', '.jpeg', '.png', '.heic', '.heif', '.webp', '.bmp', '.gif', '.tif', '.tiff', '.raw', '.cr2', '.nef', '.arw', '.dng',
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
                    # La copia de tus carpetas no son duplicados para borrar.
                    if ($child.Name -eq 'NitroSweep - Copias') { continue }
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

# ---------------------------------------------------------------- Informe

# Un resumen en texto del estado del disco, para guardar o mandar. Lo usa «--informe <archivo>».
function Get-Report([string]$version, $progress) {
    $settings = Get-Settings
    $lines = New-Object Collections.Generic.List[string]
    $add = { param($text) $lines.Add([string]$text) }
    & $add "Informe de NitroSweep $version"
    & $add "Fecha: $((Get-Date).ToString('d/M/yyyy HH:mm'))"
    & $add ''
    & $add 'UNIDADES'
    foreach ($drive in [IO.DriveInfo]::GetDrives()) {
        if (-not $drive.IsReady -or $drive.DriveType -ne 'Fixed') { continue }
        $text = "  $($drive.Name.TrimEnd('\'))  $(Format-Size $drive.AvailableFreeSpace) libres de $(Format-Size $drive.TotalSize)"
        $forecast = $null; try { $forecast = Get-Forecast $drive.Name } catch { }
        if ($forecast -and $forecast.DiasHastaLleno -and $forecast.DiasHastaLleno -le 365) { $text += "; a este ritmo se llena en $($forecast.DiasHastaLleno) días" }
        & $add $text
    }
    try {
        & $add ''
        & $add 'SALUD DE LOS DISCOS'
        foreach ($disk in @(Get-DiskHealth)) { & $add "  $($disk.Nombre) ($([Idioma]::T($disk.Tipo))$(if ($disk.Letras) { ', ' + ($disk.Letras -join ' ') })): $([Idioma]::T($disk.Estado))" }
    } catch { & $add '  Windows no dio datos.' }
    & $add ''
    & $add 'PARA LIMPIAR (cachés que se regeneran)'
    $rows = @(Measure-Catalog @(Get-CacheCatalog $settings | Where-Object { -not $_.Admin }) $progress | Where-Object { $_.Bytes -ge 1MB } | Sort-Object Bytes -Descending)
    foreach ($row in @($rows | Select-Object -First 15)) { & $add "  $(Format-Size $row.Bytes)`t$($row.Nombre)" }
    & $add "  Total: $(Format-Size ([long](($rows | Measure-Object Bytes -Sum).Sum)))"
    & $add ''
    & $add 'SUGERENCIAS (para revisar)'
    $suggestions = @(Get-Suggestions $settings $progress)
    foreach ($group in @($suggestions | Group-Object Categoria | Sort-Object { ($_.Group | Measure-Object Bytes -Sum).Sum } -Descending)) {
        $bytes = [long](($group.Group | Measure-Object Bytes -Sum).Sum)
        $name = if ($Categories[$group.Name]) { $Categories[$group.Name].Nombre } else { $group.Name }
        & $add "  $(Format-Size $bytes)`t$name ($($group.Count))"
        foreach ($item in @($group.Group | Sort-Object Bytes -Descending | Select-Object -First 3)) { & $add "      $(Format-Size $item.Bytes)`t$($item.Nombre): $($item.Motivo)" }
    }
    if (-not $suggestions.Count) { & $add '  Nada para sugerir.' }
    $growth = $null; try { $growth = Get-Growth } catch { }
    if ($growth -and @($growth.Carpetas).Count) {
        & $add ''
        & $add "QUÉ CRECIÓ (del $($growth.Desde.ToString('d/M')) al $($growth.Hasta.ToString('d/M')))"
        foreach ($folder in $growth.Carpetas) { & $add "  +$(Format-Size $folder.Creció)`t$($folder.Ruta)" }
    }
    $quarantine = @(Get-Quarantine)
    & $add ''
    & $add "CUARENTENA: $(Get-ItemsText $quarantine.Count), $(Format-Size ([long](($quarantine | Measure-Object Bytes -Sum).Sum)))"
    $month = @(Get-MonthlyFreed 1)[0]
    if ($month) { & $add "LIBERADO ESTE MES: $(Format-Size $month.Bytes)" }
    return ($lines -join "`r`n")
}

# ---------------------------------------------------------------- Menú del Explorador

# «Analizar con NitroSweep» al hacer clic derecho en una carpeta o una unidad. Solo para tu cuenta.
$explorerLabel = 'Analizar con NitroSweep'
$explorerVerbs = @('Software\Classes\Directory\shell\LimpiadorIA', 'Software\Classes\Drive\shell\LimpiadorIA')

# Quien lo encendió con el nombre anterior de la app ve el nuevo. Solo si apunta a esta misma copia.
function Update-ExplorerLabel([string]$exe) {
    if (-not $exe) { return }
    foreach ($path in $explorerVerbs) {
        try {
            $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($path, $true)
            if (-not $key) { continue }
            try {
                $command = $key.OpenSubKey('command')
                if (-not $command) { continue }
                try { $mine = ([string]$command.GetValue('')).StartsWith("`"$exe`"", [StringComparison]::OrdinalIgnoreCase) } finally { $command.Dispose() }
                if ($mine -and $key.GetValue('') -ne $explorerLabel) { $key.SetValue('', $explorerLabel) }
            } finally { $key.Dispose() }
        } catch { }
    }
}

function Test-ExplorerMenu {
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey("$($explorerVerbs[0])\command")
    if (-not $key) { return $false }
    $key.Dispose(); return $true
}

function Set-ExplorerMenu([bool]$on, [string]$exe) {
    foreach ($path in $explorerVerbs) {
        if (-not $on) { [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKeyTree($path, $false); continue }
        $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($path)
        try {
            $key.SetValue('', $explorerLabel)
            $key.SetValue('Icon', "`"$exe`",0")
            $command = $key.CreateSubKey('command')
            try { $command.SetValue('', "`"$exe`" --analizar `"%V`"") } finally { $command.Dispose() }
        } finally { $key.Dispose() }
    }
}

# ---------------------------------------------------------------- ¿Qué es esto?

# Reglas, no una IA que conversa: cada una reconoce una carpeta o un tipo de archivo por su ruta.
# Veredicto: 'Sí' se puede borrar, 'Cuidado' depende de vos, 'No' mejor no tocarlo a mano.
# Las que terminan en $true son lugares amplios: lo que hay adentro se reconoce mejor por sí mismo.
$pathRules = @(
    @('\\LimpiadorIA\.Cuarentena(\\|$)', 'La cuarentena de NitroSweep: lo que quitaste y todavía se puede devolver.', 'No', 'Manejala desde la página Cuarentena: ahí devolvés o borrás cada cosa.'),
    @('\\(NitroSweep|Clean IA App) - Movido(\\|$)', 'Carpetas que llevé a este disco. En su lugar original quedó un acceso que apunta acá.', 'No', 'Si borrás esto, los programas que la usaban pierden sus archivos. Traela de vuelta desde Disco › «Ver y traer de vuelta».'),
    @('^[A-Z]:\\Windows\.old(\\|$)', 'La versión anterior de Windows, que quedó después de una actualización grande.', 'Sí', 'Borrala con «Espacio que guarda Windows», en esta misma página: a mano no se deja.'),
    @('^[A-Z]:\\Windows\\WinSxS(\\|$)', 'Los componentes de Windows y sus versiones anteriores.', 'No', 'Nunca a mano. «Limpiar Windows» en Limpieza achica lo que sobra de forma segura.'),
    @('^[A-Z]:\\Windows\\Installer(\\|$)', 'Los instaladores que Windows guarda para reparar o desinstalar programas.', 'No', 'Si los borrás, después hay programas que no se pueden desinstalar ni actualizar.'),
    @('^[A-Z]:\\Windows\\SoftwareDistribution\\Download(\\|$)', 'Actualizaciones de Windows ya bajadas.', 'Sí', 'Se limpian con «Limpiar Windows» en Limpieza; lo que falte se vuelve a bajar.'),
    @('^[A-Z]:\\Windows\\Temp(\\|$)', 'Archivos temporales de Windows y de los instaladores.', 'Sí', 'Los limpia la página Limpieza; lo que esté en uso se saltea solo.'),
    @('^[A-Z]:\\Windows(\\|$)', 'Windows mismo.', 'No', 'No borres nada acá a mano: la compu puede dejar de arrancar.'),
    @('^[A-Z]:\\(pagefile|swapfile)\.sys$', 'La memoria virtual de Windows: lo que no entra en la RAM.', 'No', 'Windows lo maneja solo; si lo achicás, los programas grandes pueden cerrarse.'),
    @('^[A-Z]:\\hiberfil\.sys$', 'Lo que guarda la hibernación y el inicio rápido.', 'Cuidado', 'Se borra apagando la hibernación, desde «Espacio que guarda Windows».'),
    @('^[A-Z]:\\\$Recycle\.Bin(\\|$)', 'La Papelera de reciclaje.', 'Sí', 'Vaciala desde la tarjeta de la Papelera en esta página.'),
    @('^[A-Z]:\\System Volume Information(\\|$)', 'Los puntos de restauración y datos internos de Windows.', 'Cuidado', 'No se borra a mano. Los puntos viejos se quitan desde «Espacio que guarda Windows».'),
    @('\\ProgramData\\Package Cache(\\|$)', 'Instaladores que guardan Visual Studio, .NET y otros para repararse o desinstalarse.', 'No', 'Si los borrás, esos programas no se pueden reparar ni quitar bien.'),
    @('^[A-Z]:\\Program Files( \(x86\))?(\\|$)', 'Programas instalados.', 'No', 'Para quitar uno, desinstalalo desde la página Aplicaciones: así se va entero.'),
    @('\\AppData\\Local\\Temp(\\|$)', 'Tus archivos temporales: los programas los crean y se olvidan de borrarlos.', 'Sí', 'Los limpia la página Limpieza; lo que esté en uso se saltea solo.', $true),
    @('\\AppData\\Local\\Packages(\\|$)', 'Los datos de las aplicaciones de la Microsoft Store.', 'Cuidado', 'Cada carpeta es de una app: si la borrás, la app pierde tus ajustes. Mejor desinstalala desde Aplicaciones.'),
    @('\\AppData\\Local\\NVIDIA\\(DXCache|GLCache)(\\|$)|\\NVIDIA\\ComputeCache(\\|$)|\\D3DSCache(\\|$)', 'Caché de shaders de la placa de video.', 'Sí', 'Se regenera sola; los juegos pueden tardar un poco más la primera vez.'),
    @('\\(Google\\Chrome|Microsoft\\Edge|BraveSoftware\\Brave-Browser)\\User Data(\\|$)', 'Tu perfil del navegador: historial, contraseñas, extensiones y caché.', 'Cuidado', 'La caché se limpia desde Limpieza. El resto son tus datos: no lo borres a mano.'),
    @('\\Mozilla\\Firefox\\Profiles(\\|$)', 'Tu perfil de Firefox: historial, contraseñas y extensiones.', 'Cuidado', 'La caché se limpia desde Limpieza. El resto son tus datos.'),
    @('\\steamapps\\shadercache(\\|$)', 'Shaders de los juegos de Steam ya compilados.', 'Sí', 'Se vuelven a generar; los juegos tardan un poco más la primera vez.'),
    @('\\steamapps\\(common|downloading)(\\|$)', 'Juegos instalados con Steam.', 'Cuidado', 'Desinstalalos desde Steam: a mano, Steam los sigue creyendo instalados.'),
    @('\\Epic Games(\\|$)', 'Juegos instalados con Epic Games.', 'Cuidado', 'Desinstalalos desde Epic Games Launcher.'),
    @('\\node_modules(\\|$)', 'Dependencias de un proyecto de JavaScript.', 'Sí', 'Se vuelven a bajar con «npm install» en la carpeta del proyecto.'),
    @('\\__pycache__(\\|$)', 'Caché de Python.', 'Sí', 'Python la vuelve a crear sola.'),
    @('\\\.git(\\|$)', 'El historial de Git de un proyecto.', 'No', 'Ahí está todo el historial de cambios: sin esto el proyecto pierde su historia.'),
    @('\\(\.venv|venv)(\\|$)', 'Un entorno virtual de Python.', 'Cuidado', 'Se recrea con «python -m venv» y «pip install», si sabés qué paquetes llevaba.'),
    @('\\\.cache\\huggingface(\\|$)', 'Modelos y datos de Hugging Face que bajaron tus programas de IA.', 'Cuidado', 'Se vuelven a bajar solos cuando hacen falta, pero son pesados. Sugerencias te dice cuáles no usás.'),
    @('\\\.ollama\\models(\\|$)', 'Los modelos de Ollama.', 'Cuidado', 'Quitalos con «ollama rm»; Sugerencias te dice cuáles no usás.'),
    @('\\ComfyUI\\models(\\|$)', 'Los modelos de ComfyUI: checkpoints, LoRAs, VAE y demás.', 'Cuidado', 'Sugerencias te dice cuáles no usa ningún workflow ni imagen tuya.'),
    @('\\ComfyUI\\output(\\|$)', 'Las imágenes que generó ComfyUI, con su workflow adentro.', 'Cuidado', 'Son tus imágenes: revisalas antes de borrar.'),
    @('\\ComfyUI\\temp(\\|$)', 'Vistas previas temporales de ComfyUI.', 'Sí', 'ComfyUI las vuelve a crear; las limpia la página Limpieza.'),
    @('\\\.(gradle|m2)(\\|$)', 'Caché de dependencias de Java (Gradle o Maven).', 'Sí', 'Se vuelve a bajar al compilar, si tenés internet.'),
    @('\\\.nuget\\packages(\\|$)', 'Paquetes de .NET bajados.', 'Sí', 'Se vuelven a bajar al compilar.'),
    @('\\\.vscode\\extensions(\\|$)', 'Las extensiones de Visual Studio Code.', 'Cuidado', 'Quitalas desde VS Code; si las borrás acá, VS Code las da por rotas.'),
    @('\\\.(claude|codex)(\\|$)', 'Tus conversaciones y ajustes de Claude Code o Codex.', 'Cuidado', 'Si los borrás, perdés el historial.'),
    @('\\\.android(\\avd)?(\\|$)', 'Teléfonos virtuales del emulador de Android.', 'Cuidado', 'Borralos desde Android Studio › Device Manager.'),
    @('\\Apple Computer\\MobileSync\\Backup(\\|$)|\\Apple\\MobileSync\\Backup(\\|$)', 'Copias de seguridad de un iPhone o iPad.', 'Cuidado', 'Si el teléfono ya tiene copia en iCloud o es viejo, se pueden borrar desde iTunes o la app Dispositivos de Apple.'),
    @('\\Docker\\wsl(\\|$)|\\docker_data\.vhdx$', 'El disco virtual de Docker.', 'Cuidado', 'No lo borres a mano: compactalo desde la tarjeta de discos virtuales.'),
    @('\\ext4\.vhdx$', 'El disco virtual de una distribución de Linux (WSL).', 'No', 'Ahí está todo tu Linux. Compactalo desde la tarjeta de discos virtuales.'),
    @('\\OneDrive( - [^\\]+)?(\\|$)', 'Archivos sincronizados con OneDrive.', 'Cuidado', 'Si lo borrás acá, se borra también en la nube. Para liberar espacio, elegí «Liberar espacio» con clic derecho en el Explorador.', $true),
    @('\\(Downloads|Descargas)(\\|$)', 'Tus descargas.', 'Cuidado', 'Instaladores y comprimidos viejos suelen sobrar: Sugerencias te los muestra.', $true)
)
$extensionRules = @{
    '.iso' = @('Una imagen de disco (un DVD o un instalador entero).', 'Sí', 'Si ya instalaste lo que tenía, sobra.')
    '.img' = @('Una imagen de disco.', 'Cuidado', 'Si ya la usaste, sobra.')
    '.vhd' = @('Un disco virtual.', 'Cuidado', 'Puede ser de una máquina virtual que todavía usás.')
    '.vhdx' = @('Un disco virtual.', 'Cuidado', 'Puede ser de una máquina virtual que todavía usás.')
    '.msi' = @('Un instalador.', 'Sí', 'Si el programa ya está instalado, el instalador sobra.')
    '.zip' = @('Un archivo comprimido.', 'Cuidado', 'Si ya lo descomprimiste, Sugerencias te lo muestra como sobrante.')
    '.rar' = @('Un archivo comprimido.', 'Cuidado', 'Si ya lo descomprimiste, Sugerencias te lo muestra como sobrante.')
    '.7z' = @('Un archivo comprimido.', 'Cuidado', 'Si ya lo descomprimiste, Sugerencias te lo muestra como sobrante.')
    '.safetensors' = @('Un modelo de IA (pesos de una red neuronal).', 'Cuidado', 'Son pesados de volver a bajar: borralo solo si sabés que no lo usás.')
    '.ckpt' = @('Un modelo de IA en formato viejo.', 'Cuidado', 'Si tenés la versión .safetensors del mismo modelo, este sobra.')
    '.gguf' = @('Un modelo de lenguaje para correr en tu PC.', 'Cuidado', 'Borralo solo si no lo usás en LM Studio, Ollama u otro programa.')
    '.dmp' = @('Un volcado de memoria que dejó un programa o Windows al fallar.', 'Sí', 'Solo sirve para buscar la causa de un error.')
    '.log' = @('Un registro de lo que hizo un programa.', 'Sí', 'Si es viejo, sobra.')
    '.bak' = @('Una copia de respaldo.', 'Cuidado', 'Fijate de qué es antes de borrarla.')
    '.blend1' = @('Una copia automática de Blender.', 'Sí', 'Blender la crea al guardar; el archivo .blend es el que importa.')
}

function Get-PathExplanation([string]$path) {
    $path = $path.TrimEnd('\')
    $match = @($pathRules | Where-Object { $path -match "(?i)$($_[0])" } | Select-Object -First 1)
    # Lo que no se toca manda; después, en un archivo, su tipo dice más que la carpeta donde está.
    if ($match.Count -and $match[0][2] -eq 'No') { return [pscustomobject]@{ Que = $match[0][1]; Veredicto = 'No'; Consejo = $match[0][3] } }
    $isFile = [IO.File]::Exists($path)
    if ($isFile) {
        $rule = $extensionRules[[IO.Path]::GetExtension($path).ToLowerInvariant()]
        if ($rule) { return [pscustomobject]@{ Que = $rule[0]; Veredicto = $rule[1]; Consejo = $rule[2] } }
    }
    if ($match.Count -and $match[0].Count -lt 5) { return [pscustomobject]@{ Que = $match[0][1]; Veredicto = $match[0][2]; Consejo = $match[0][3] } }
    if (-not $isFile -and [IO.Directory]::Exists($path)) {
        # Un proyecto de programación: qué parte se regenera.
        $kind = @([FileTools]::FindProjects($path, 0, [string[]]@()) | Select-Object -First 1)
        if ($kind.Count -and $kind[0]) {
            $tag = ([string]$kind[0] -split '\|', 2)[0]
            $artifact = $projectArtifacts[$tag]
            if ($artifact) { return [pscustomobject]@{ Que = "Un proyecto de programación ($($artifact.Tipo))."; Veredicto = 'Cuidado'; Consejo = "Tu código no se borra. Lo que se regenera ($($artifact.Carpetas -join ', ')) se recupera con «$($artifact.Comando)»." } }
        }
    }
    if ($match.Count) { return [pscustomobject]@{ Que = $match[0][1]; Veredicto = $match[0][2]; Consejo = $match[0][3] } }
    return $null
}

# ---------------------------------------------------------------- Capturas y comprimidos

# Capturas de pantalla y grabaciones de la Xbox Game Bar de más de $minDays días: una sugerencia por carpeta.
function Get-ScreenshotSuggestions($settings, $learning, [int]$minDays, $places = $null) {
    $pictures = [Environment]::GetFolderPath('MyPictures'); $videos = [Environment]::GetFolderPath('MyVideos')
    if (-not $places) { $places = @(
        @((Join-Path $pictures 'Screenshots'), 'Capturas de pantalla', '*.png;*.jpg;*.jpeg'),
        @((Join-Path $pictures 'Capturas de pantalla'), 'Capturas de pantalla', '*.png;*.jpg;*.jpeg'),
        @((Join-Path $videos 'Captures'), 'Grabaciones de la Xbox Game Bar', '*.mp4;*.png'),
        @((Join-Path $videos 'Capturas'), 'Grabaciones de la Xbox Game Bar', '*.mp4;*.png')) }
    $seen = @{}
    foreach ($place in $places) {
        $folder = $place[0]
        if (-not [IO.Directory]::Exists($folder) -or $seen[$folder.ToLowerInvariant()] -or -not (Test-SafePath $folder) -or (Test-Excluded $settings $folder)) { continue }
        $seen[$folder.ToLowerInvariant()] = $true
        $limit = (Get-Date).AddDays(-$minDays)
        $files = @(foreach ($mask in $place[2] -split ';') {
            foreach ($file in (New-Object IO.DirectoryInfo($folder)).GetFiles($mask)) { if ($file.LastWriteTime -lt $limit -and -not (Test-Excluded $settings $file.FullName)) { $file } }
        })
        if (-not $files.Count) { continue }
        $bytes = [long](($files | Measure-Object Length -Sum).Sum)
        if ($bytes -lt 20MB) { continue }
        $newest = ($files | Sort-Object LastWriteTime -Descending | Select-Object -First 1).LastWriteTime
        $oldest = ($files | Sort-Object LastWriteTime | Select-Object -First 1).LastWriteTime
        $count = if ($files.Count -eq 1) { '1 archivo' } else { "$($files.Count) archivos" }
        $item = New-Suggestion 'capturas' "$($place[1]) de más de $minDays días" @($files | ForEach-Object FullName) $bytes $newest "$count, del $($oldest.ToString('d/M/yyyy')) al $($newest.ToString('d/M/yyyy'))" 40 $learning
        $item | Add-Member NoteProperty Detalle @("Están en $folder.", "Son $count, la más vieja del $($oldest.ToString('d/M/yyyy')) y la más nueva del $($newest.ToString('d/M/yyyy')).",
            'Las de los últimos días no se tocan. Si alguna te importa, abrí la carpeta y sacala antes.')
        $item
    }
}

# Un .zip, .rar o .7z con una carpeta al lado con el mismo nombre: ya lo descomprimiste y el archivo sobra.
function Get-ExtractedArchiveSuggestions($settings, $learning, $files) {
    foreach ($file in $files) {
        if ($file.Extension -notin '.zip', '.rar', '.7z' -or $file.Length -lt 10MB) { continue }
        if (((Get-Date) - $file.LastWriteTime).TotalDays -lt 14 -or (Test-Excluded $settings $file.FullName)) { continue }
        $folder = Join-Path $file.DirectoryName ([IO.Path]::GetFileNameWithoutExtension($file.Name))
        if (-not [IO.Directory]::Exists($folder)) { continue }
        $inside = [FileTools]::Measure($folder, 0)
        # Una carpeta casi vacía no es lo descomprimido: quizás solo comparte el nombre.
        if ($inside.Files -lt 1 -or $inside.Bytes -lt $file.Length / 4) { continue }
        $item = New-Suggestion 'comprimidos' $file.Name @($file.FullName) $file.Length $file.LastWriteTime "Ya está descomprimido en la carpeta «$([IO.Path]::GetFileName($folder))», al lado" 70 $learning
        $item | Add-Member NoteProperty Detalle @("Al lado del archivo está la carpeta $folder, con $($inside.Files) archivos ($(Format-Size $inside.Bytes)).",
            'Si lo que necesitás está en esa carpeta, el comprimido sobra. Si lo querés guardar como respaldo, no lo quites.')
        $item
    }
}

# ---------------------------------------------------------------- Proyectos de programación viejos

# Lo que cada tipo de proyecto genera solo y vuelve a crear con un comando. El código del proyecto nunca se toca.
$projectArtifacts = @{
    node   = @{ Carpetas = @('node_modules', '.next', '.nuxt', '.parcel-cache', '.turbo', '.svelte-kit', '.angular'); Comando = 'npm install (o pnpm/yarn install)'; Tipo = 'Node.js' }
    rust   = @{ Carpetas = @('target'); Comando = 'cargo build'; Tipo = 'Rust' }
    maven  = @{ Carpetas = @('target'); Comando = 'mvn package'; Tipo = 'Java (Maven)' }
    gradle = @{ Carpetas = @('build', '.gradle'); Comando = 'gradle build'; Tipo = 'Java o Android (Gradle)' }
    dotnet = @{ Carpetas = @('bin', 'obj'); Comando = 'dotnet build'; Tipo = '.NET' }
    python = @{ Carpetas = @('.tox', '.mypy_cache', '.pytest_cache', '.ruff_cache', 'build'); Comando = 'se vuelve a crear al usarlo'; Tipo = 'Python' }
}
# Al medir cuándo se tocó el código, nada de esto cuenta como trabajo tuyo.
$projectNoise = @('node_modules', '.next', '.nuxt', '.parcel-cache', '.turbo', '.svelte-kit', '.angular', 'target', 'build', '.gradle', 'bin', 'obj',
    '.tox', '.mypy_cache', '.pytest_cache', '.ruff_cache', '__pycache__', '.venv', 'venv', 'env', '.vs', '.idea', 'dist', 'out', 'coverage')

function Get-ProjectRoots($settings) {
    $places = New-Object Collections.Generic.List[object]
    foreach ($folder in @($settings.CarpetasVigiladas)) { $places.Add(@($folder, 5)) }
    $places.Add(@($userProfile, 4))
    foreach ($name in 'source\repos', 'Projects', 'Proyectos', 'dev', 'code', 'git', 'repos', 'Documents\GitHub', 'Desktop') {
        $places.Add(@((Join-Path $userProfile $name), 5))
    }
    # Carpetas de proyectos en la raíz de otras unidades (D:\Proyectos, E:\dev…).
    foreach ($root in $driveRoots) {
        foreach ($folder in Get-ChildFolders $root) {
            if ([IO.Path]::GetFileName($folder) -match '^(dev|code|src|git|repos|projects?|proyectos?|programaci[oó]n|desarrollo|workspace)$') { $places.Add(@($folder, 5)) }
        }
    }
    $seen = @{}
    foreach ($place in $places) {
        if (-not [IO.Directory]::Exists($place[0])) { continue }
        foreach ($hit in [FileTools]::FindProjects($place[0], $place[1], [string[]]($searchSkip + 'Downloads', 'Descargas'))) {
            $kind, $path = $hit -split '\|', 2
            if ($seen[$path.ToLowerInvariant()]) { continue }
            $seen[$path.ToLowerInvariant()] = $true
            [pscustomobject]@{ Tipo = $kind; Ruta = $path }
        }
    }
}

# Las carpetas generadas de un proyecto: en .NET también las de cada subproyecto de la solución.
function Get-ProjectArtifacts($project) {
    $names = $projectArtifacts[$project.Tipo].Carpetas
    $owners = @($project.Ruta)
    if ($project.Tipo -eq 'dotnet') {
        foreach ($child in Get-ChildFolders $project.Ruta) {
            if ((Split-Path $child -Leaf) -in $projectNoise) { continue }
            try { if ([IO.Directory]::GetFiles($child, '*.*proj').Count) { $owners += $child } } catch { }
        }
    }
    foreach ($owner in $owners) {
        foreach ($name in $names) {
            $path = Join-Path $owner $name
            if ([IO.Directory]::Exists($path)) { $path }
        }
    }
}

function Format-Abandoned([DateTime]$date) {
    $days = [int]((Get-Date) - $date).TotalDays
    if ($days -lt 60) { return "$days días" }
    if ($days -lt 730) { $months = [int][Math]::Floor($days / 30.4); return "$months meses" }
    $years = [Math]::Round($days / 365.25, 1)
    return "$($years.ToString('0.#', [Globalization.CultureInfo]::GetCultureInfo('es-AR'))) años"
}

# Un proyecto sin cambios en su código hace más de $minDays: se sugiere quitar lo que se genera solo (dependencias,
# compilados). Dice cuál es, dónde está, desde cuándo nadie lo toca y con qué comando vuelve.
function Get-ProjectSuggestions($settings, $learning, [int]$minDays, $installs) {
    $installRoots = @($installs | ForEach-Object Ruta)
    foreach ($project in @(Get-ProjectRoots $settings)) {
        if ((Test-InsideAny $project.Ruta $installRoots) -or $project.Ruta -in $installRoots) { continue }
        # Lo que está dentro de carpetas con punto (.vscode, .dsh…) es de los programas, no un proyecto tuyo.
        if ($project.Ruta -match '\\\.[^\\]+\\') { continue }
        if (-not (Test-SafePath $project.Ruta) -or (Test-Excluded $settings $project.Ruta)) { continue }
        $parts = @(Get-ProjectArtifacts $project | Where-Object { (Test-SafePath $_) -and -not (Test-Excluded $settings $_) })
        if (-not $parts.Count) { continue }
        $activity = [FileTools]::LastSourceChange($project.Ruta, [string[]]$projectNoise, 200000)
        if ($activity.LastChange -eq [DateTime]::MinValue) { continue }
        $last = $activity.LastChange.ToLocalTime()
        $days = [int][Math]::Floor(((Get-Date) - $last).TotalDays)
        if ($days -lt $minDays) { continue }
        $sizes = @(foreach ($part in $parts) { [pscustomobject]@{ Ruta = $part; Bytes = [FileTools]::Measure($part, 0).Bytes } })
        $sizes = @($sizes | Where-Object { $_.Bytes -gt 0 })
        $bytes = [long](($sizes | Measure-Object Bytes -Sum).Sum)
        if ($bytes -lt 20MB) { continue }
        $info = $projectArtifacts[$project.Tipo]
        $name = Split-Path $project.Ruta -Leaf
        $abandoned = Format-Abandoned $last
        $list = (($sizes | ForEach-Object { '{0} ({1})' -f $_.Ruta.Substring($project.Ruta.Length).TrimStart('\'), (Format-Size $_.Bytes) }) -join ', ')
        $item = New-Suggestion 'proyectos' "$name · proyecto $($info.Tipo)" @($sizes | ForEach-Object Ruta) $bytes $last "Sin cambios desde el $($last.ToString('d/M/yyyy')) (hace $abandoned); se recupera con «$($info.Comando)»" 60 $learning
        $item | Add-Member NoteProperty Proyecto $project.Ruta
        $item | Add-Member NoteProperty Detalle @(
            "Proyecto: $name ($($info.Tipo)).",
            "Carpeta: $($project.Ruta)",
            "Último cambio en su código: $($last.ToString('d/M/yyyy')), hace $abandoned$(if ($activity.File) { " ($([IO.Path]::GetFileName($activity.File)))" }).",
            "Lo que se quita: $list. Son dependencias y compilados que se generan solos; tu código no se toca.",
            "Si lo retomás: abrí la carpeta y corré «$($info.Comando)». Mientras tanto queda en la cuarentena, por si lo querés restaurar.")
        $item
    }
}

# Teléfonos virtuales de Android y cachés de Gradle sin usar hace una semana. Siempre se pregunta.
function Get-DevSuggestions($settings, $learning, [int]$minDays = 7) {
    # Con Android Studio, un emulador o algo de Java abierto no se toca nada.
    if (Test-Running '^(studio64|idea64|emulator|qemu-system|java|gradle)' (Get-RunningNames)) { return }
    $home_ = if ($env:ANDROID_AVD_HOME) { $env:ANDROID_AVD_HOME } else { "$userProfile\.android\avd" }
    if ([IO.Directory]::Exists($home_)) {
        foreach ($file in @(try { [IO.Directory]::GetFiles($home_, '*.ini') } catch { })) {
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
    $safe = @($roots | Where-Object { $_ -and [IO.Directory]::Exists($_) -and (Test-SafePath $_) })
    return ,[Engine]::ModelFiles([string[]]$safe, [string[]]@($settings.Exclusiones | Where-Object { $_ }), [string[]]$modelExtensions)
}

# Modelos de ComfyUI que no aparecen en ningún workflow guardado ni en las imágenes generadas (que guardan el workflow
# adentro). Solo se mira lo bajado hace más de $minDays días, y nunca va solo a la cuarentena.
function Get-ComfyModelSuggestions($settings, $learning, [int]$minDays, $installs = $null, [int]$maxImages = 3000) {
    if ($null -eq $installs) { $installs = @(Get-AIInstalls $settings | Where-Object { $_.Tipo -eq 'comfyui' }) }
    foreach ($install in @($installs)) {
        $models = Join-Path $install.Ruta 'models'
        if (-not [IO.Directory]::Exists($models)) { continue }
        $files = Get-ModelFiles @($models) $settings
        if (-not $files.Count) { continue }
        $use = [Engine]::ModelsUsed([string[]]@($files | ForEach-Object Name), [string[]]@((Join-Path $install.Ruta 'user'), (Join-Path $install.Ruta 'workflows')), (Join-Path $install.Ruta 'output'), $maxImages, 8MB)
        $workflows = $use.Workflows; $images = $use.Images
        # Sin workflows ni imágenes no hay con qué comparar: mejor no sugerir nada.
        if (-not ($workflows + $images)) { continue }
        $limit = (Get-Date).AddDays(-$minDays)
        $name = Get-AIInstallName $install
        for ($i = 0; $i -lt $files.Count; $i++) {
            if ($use.Used[$i]) { continue }
            $file = $files[$i]
            # La fecha en que llegó a esta PC: la más nueva entre creación y modificación.
            $arrived = if ($file.CreationTime -gt $file.LastWriteTime) { $file.CreationTime } else { $file.LastWriteTime }
            if ($arrived -gt $limit -or (Test-Excluded $settings $file.FullName)) { continue }
            $kind = $file.FullName.Substring($models.Length).TrimStart('\').Split('\')[0]
            $where = "$workflows workflows y $images imágenes"
            $item = New-Suggestion 'modelos-comfy' "$name · $kind\$($file.Name)" @($file.FullName) $file.Length $arrived "Ninguno de tus $where lo usa; lo bajaste el $($arrived.ToString('d/M/yyyy'))" 45 $learning
            $item | Add-Member NoteProperty Detalle @("Está en $($file.FullName).",
                "Revisé $where de $name y ninguno lo nombra.",
                'Si lo usás desde otra carpeta de workflows o lo pensás usar, no lo quites: un modelo se tarda en volver a bajar.',
                'Va a la cuarentena: si algo lo extraña, lo devolvés desde ahí.')
            $item
        }
    }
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

# Cada parte va en su try: si una carpeta rara hace fallar a una, las demás sugerencias salen igual.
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
        foreach ($file in @(if ([IO.Directory]::Exists("$userProfile\.cache\torch\hub\checkpoints")) { try { [IO.Directory]::GetFiles("$userProfile\.cache\torch\hub\checkpoints") } catch { } })) {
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
        try { & $add (Get-OllamaSuggestions $settings $learning $minDays) } catch { }
    }

    if (-not (& $skipCategory 'modelos-comfy')) {
        if ($progress) { $progress.Texto = 'Revisando qué modelos usan tus workflows…' }
        try { & $add @(Get-ComfyModelSuggestions $settings $learning $minDays) } catch { }
    }

    $watched = $null
    if (-not (& $skipCategory 'instaladores')) {
        if ($progress) { $progress.Texto = 'Buscando instaladores viejos…' }
        $downloads = Get-DownloadsFolder
        if ([IO.Directory]::Exists($downloads) -and -not (Test-Excluded $settings $downloads)) {
            foreach ($file in @(try { (New-Object IO.DirectoryInfo($downloads)).GetFiles() } catch { })) {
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

    if (-not (& $skipCategory 'capturas')) {
        if ($progress) { $progress.Texto = 'Revisando capturas de pantalla…' }
        try { & $add @(Get-ScreenshotSuggestions $settings $learning $minDays) } catch { }
    }

    if (-not (& $skipCategory 'grandes') -or -not (& $skipCategory 'duplicados') -or -not (& $skipCategory 'comprimidos')) {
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

    if ($watched -and -not (& $skipCategory 'comprimidos')) {
        try { & $add @(Get-ExtractedArchiveSuggestions $settings $learning $watched) } catch { }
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
        try { & $add (Get-VirtualEnvSuggestions $settings $learning $minDays $installs) } catch { }
    }

    if (-not (& $skipCategory 'proyectos')) {
        if ($progress) { $progress.Texto = 'Buscando proyectos de programación abandonados…' }
        if ($null -eq $installs) { $installs = @(Get-AIInstalls $settings) }
        try { & $add @(Get-ProjectSuggestions $settings $learning $minDays $installs) } catch { }
    }

    if (-not (& $skipCategory 'emuladores')) {
        if ($progress) { $progress.Texto = 'Revisando Android y Gradle…' }
        try { & $add @(Get-DevSuggestions $settings $learning) } catch { }
    }

    if (-not (& $skipCategory 'modelos-dup')) {
        if ($progress) { $progress.Texto = 'Buscando modelos repetidos…' }
        if ($null -eq $installs) { $installs = @(Get-AIInstalls $settings) }
        $unify = @(try { Get-ModelDuplicateSuggestions $settings $learning $installs } catch { })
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
        Where-Object { $_.Extension -in '.jpg', '.jpeg', '.png', '.bmp', '.tif', '.tiff', '.heic', '.heif', '.webp' -and ([int]$_.Attributes -band 0x441000) -eq 0 } | ForEach-Object { $_.FullName } | Select-Object -Unique)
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
    # El paso se achica en lo que ya vio muchas veces y es grande en lo nuevo: aprende rápido sin dar bandazos.
    if ($model.Pasos -isnot [hashtable]) { $model.Pasos = @{} }
    foreach ($feature in $features) {
        $weight = [double]$model.Pesos[$feature]
        $model.Pasos[$feature] = [Math]::Round([double]$model.Pasos[$feature] + $gap * $gap, 3)
        $model.Pesos[$feature] = [Math]::Round($weight * 0.995 + 0.6 / [Math]::Sqrt(0.5 + $model.Pasos[$feature]) * $gap, 4)
    }
    $model.Ejemplos = 1 + [int]$model.Ejemplos
    # Que el archivo no crezca sin límite: me quedo con los 400 rasgos de más peso.
    if ($model.Pesos.Count -gt 500) {
        $keep = @{}; $steps = @{}
        foreach ($entry in ($model.Pesos.GetEnumerator() | Sort-Object { [Math]::Abs($_.Value) } -Descending | Select-Object -First 400)) {
            $keep[$entry.Key] = $entry.Value; $steps[$entry.Key] = $model.Pasos[$entry.Key]
        }
        $model.Pesos = $keep; $model.Pasos = $steps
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
    if ($suggestion.Parecida -and -not [IO.File]::Exists($suggestion.Parecida)) { throw 'El otro archivo ya no existe, así que este no lo toco.' }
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
            if ($line -notmatch '^(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d) \S+ \| (Cuarentena|Quarantine) \(') { continue }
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
# $seen: las medidas que tomó el guardián de la bandeja, como @{ Fecha; Libre }. Sin eso, mide ahora.
function Add-FreeSpaceSample([object[]]$seen = @()) {
    $history = Get-History
    $last = $history.Muestras | Select-Object -Last 1
    $from = if ($last) { [DateTime]::Parse($last.Fecha) } else { [DateTime]::MinValue }
    $fresh = @(if ($seen.Count) { foreach ($one in $seen) { if (($one.Fecha - $from).TotalMinutes -ge 55) { $from = $one.Fecha; @{ Fecha = $from.ToString('o'); Libre = $one.Libre } } } }
        elseif (((Get-Date) - $from).TotalMinutes -ge 55) {
            $drives = @{}
            foreach ($drive in [IO.DriveInfo]::GetDrives()) { if ($drive.IsReady -and $drive.DriveType -eq 'Fixed') { $drives[$drive.Name] = $drive.AvailableFreeSpace } }
            @{ Fecha = (Get-Date).ToString('o'); Libre = $drives }
        })
    if (-not $fresh.Count) { return }
    # Los últimos 90 días quedan completos; de ahí hasta un año, una medición por día para el gráfico.
    $days = @{}
    $history.Muestras = @(foreach ($sample in $history.Muestras) {
        $date = [DateTime]::Parse($sample.Fecha)
        if ($date -gt (Get-Date).AddDays(-90)) { $sample; continue }
        if ($date -lt (Get-Date).AddDays(-365) -or $days[$date.Date]) { continue }
        $days[$date.Date] = $true
        $sample
    }) + $fresh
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

# Avisar cuando el disco del sistema se llena en menos de $days días, como mucho una vez por semana.
function Test-FullDiskWarning($settings, $forecast, [int]$days = 30) {
    if (-not $forecast -or $null -eq $forecast.DiasHastaLleno -or $forecast.DiasHastaLleno -gt $days) { return $false }
    $last = $settings.UltimoAvisoDisco
    return -not $last -or ((Get-Date) - [DateTime]::Parse($last)).TotalDays -ge 7
}

# ---------------------------------------------------------------- Qué creció

$growthFile = Join-Path $dataFolder 'crecimiento.json'

# Las carpetas donde suele crecer lo que nadie ve: el perfil, AppData y ProgramData, de a un nivel.
function Get-GrowthFolders {
    $profile = $env:USERPROFILE
    $roots = @($profile, $env:LOCALAPPDATA, $env:APPDATA, $env:ProgramData, (Join-Path $env:LOCALAPPDATA 'Packages'))
    $skip = @($env:LOCALAPPDATA, $env:APPDATA, (Split-Path $env:APPDATA), (Join-Path $env:LOCALAPPDATA 'Packages'), $dataFolder) | ForEach-Object { $_.TrimEnd('\').ToLowerInvariant() }
    foreach ($root in $roots) {
        if (-not $root -or -not [IO.Directory]::Exists($root)) { continue }
        try { $children = (New-Object IO.DirectoryInfo($root)).GetDirectories() } catch { continue }
        foreach ($child in $children) {
            if ($child.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
            if ($child.FullName.TrimEnd('\').ToLowerInvariant() -in $skip) { continue }
            $child.FullName
        }
    }
}

# Mide esas carpetas y guarda la foto: la de hoy y la de hace al menos una semana.
function Save-GrowthSnapshot($progress) {
    $data = Read-Json $growthFile @{}
    $folders = @(Get-GrowthFolders)
    $sizes = @{}
    $index = 0
    foreach ($folder in $folders) {
        $index++
        if ($progress) { $progress.Texto = 'Midiendo qué creció…'; $progress.Hecho = $index; $progress.Total = $folders.Count }
        if (-not [IO.Directory]::Exists($folder)) { continue }
        try { $sizes[$folder] = [FileTools]::Measure($folder, 0).Bytes } catch { }
    }
    $now = @{ Fecha = (Get-Date).ToString('o'); Tamaños = $sizes }
    # La foto vieja se queda hasta que la nueva tenga una semana: así siempre se compara contra unos 7 días.
    if (-not $data.Anterior -or ($data.Actual -and ((Get-Date) - [DateTime]::Parse($data.Actual.Fecha)).TotalDays -ge 6.5)) { $data.Anterior = $data.Actual }
    $data.Actual = $now
    Write-Json $growthFile $data
    return Get-Growth
}

# Lo que más creció entre las dos fotos, de mayor a menor. Solo lo que creció al menos $min.
function Get-Growth([long]$min = 200MB, [int]$top = 8) {
    $data = Read-Json $growthFile @{}
    if (-not $data.Anterior -or -not $data.Actual) { return $null }
    $before = $data.Anterior.Tamaños; $after = $data.Actual.Tamaños
    $since = [DateTime]::Parse($data.Anterior.Fecha)
    $items = @(@(foreach ($key in @($after.Keys)) {
        $old = if ($before.ContainsKey($key)) { [long]$before[$key] } else { 0L }
        $delta = [long]$after[$key] - $old
        if ($delta -ge $min) { [pscustomobject]@{ Ruta = $key; Nombre = [IO.Path]::GetFileName($key); Creció = $delta; Tamaño = [long]$after[$key]; Nueva = -not $before.ContainsKey($key) } }
    }) | Sort-Object Creció -Descending | Select-Object -First $top)
    return [pscustomobject]@{ Desde = $since; Hasta = [DateTime]::Parse($data.Actual.Fecha); Carpetas = $items }
}

function Test-GrowthDue {
    $data = Read-Json $growthFile @{}
    return -not $data.Actual -or ((Get-Date) - [DateTime]::Parse($data.Actual.Fecha)).TotalDays -ge 7
}

# ---------------------------------------------------------------- Salud de los discos

$healthFile = Join-Path $dataFolder 'salud.json'

# Lo que Windows sabe de cada disco físico. Sin permisos de administrador no hay desgaste ni temperatura.
# Los discos se le preguntan directo a Windows. Get-PhysicalDisk, Get-Partition y Get-Volume dan lo mismo, pero cargan un módulo que
# no se puede descargar: tardan cinco veces más y dejan memoria ocupada mientras la app siga abierta (30 MB menos en la bandeja sin él).
function Get-StorageItem([string]$kind) { Get-CimInstance -Namespace 'root/Microsoft/Windows/Storage' -ClassName "MSFT_$kind" -ErrorAction Stop }
function Get-DrivePartitions { try { @(Get-StorageItem 'Partition' | Where-Object { [int]$_.DriveLetter }) } catch { } }

# SSD, disco rígido o USB. Lo que Windows no sabe se lo pregunta al disco.
function Get-DiskKind($disk) {
    switch ([int]$disk.MediaType) { 4 { return 'SSD' } 3 { return 'Disco rígido' } }
    if ([int]$disk.BusType -eq 7) { return 'Disco USB' }
    switch (Get-DiskSpin ([int]$disk.DeviceId)) { 1 { return 'Disco rígido' } 0 { return 'SSD' } }
    'Disco'
}
function Get-DiskSpin([int]$number) { [DiskKind]::Spins($number) }

function Get-DiskHealth {
    $letters = @{}
    foreach ($partition in @(Get-DrivePartitions)) {
        $letters[[int]$partition.DiskNumber] = @($letters[[int]$partition.DiskNumber]) + "$($partition.DriveLetter):" | Where-Object { $_ }
    }
    foreach ($disk in @(Get-StorageItem 'PhysicalDisk' | Sort-Object { [int]$_.DeviceId })) {
        $kind = Get-DiskKind $disk
        $state = if ($null -eq $disk.HealthStatus) { 'Sin datos' } else { switch ([int]$disk.HealthStatus) { 0 { 'Bien' } 1 { 'Atención' } 2 { 'Mal' } default { 'Sin datos' } } }
        $notes = @()
        $names = @{ 3 = 'anda con problemas'; 5 = 'va a fallar pronto'; 6 = 'error'; 7 = 'error que no se puede reparar'; 10 = 'detenido'; 12 = 'no responde'; 13 = 'se cortó la comunicación' }
        $operational = @($disk.OperationalStatus | Where-Object { [int]$_ -notin 0, 1, 2 } | ForEach-Object { if ($names[[int]$_]) { [Idioma]::T($names[[int]$_]) } else { "$([Idioma]::T('código')) $_" } })
        if ($operational.Count) { $notes += "Windows informa: $($operational -join ', ')" }
        $wear = $null; $temperature = $null
        try {
            $counter = @(Get-CimAssociatedInstance -InputObject $disk -ResultClassName 'MSFT_StorageReliabilityCounter' -ErrorAction Stop)[0]
            if ($counter.Wear) { $wear = [int]$counter.Wear }
            if ($counter.Temperature) { $temperature = [int]$counter.Temperature }
            if ($counter.ReadErrorsUncorrected) { $notes += "$($counter.ReadErrorsUncorrected) errores de lectura sin corregir"; if ($state -eq 'Bien') { $state = 'Atención' } }
        } catch { }
        if ($null -ne $wear -and $wear -ge 90 -and $state -eq 'Bien') { $state = 'Atención'; $notes += "desgaste del $wear %" }
        [pscustomobject]@{
            Id = [string]$disk.DeviceId; Nombre = ([string]$disk.FriendlyName).Trim(); Tipo = $kind; Bytes = [long]$disk.Size
            Estado = $state; Letras = @($letters[[int]$disk.DeviceId]); Desgaste = $wear; Temperatura = $temperature; Notas = $notes
        }
    }
}

# Mide la salud y dice qué discos empeoraron desde la última vez.
function Update-DiskHealth {
    $previous = Read-Json $healthFile @{}
    $disks = @(Get-DiskHealth)
    $worse = @(foreach ($disk in $disks) {
        $before = if ($previous.Estados) { $previous.Estados[$disk.Nombre] } else { $null }
        if ($disk.Estado -in 'Atención', 'Mal' -and $before -ne $disk.Estado) { $disk }
    })
    $states = @{}; foreach ($disk in $disks) { $states[$disk.Nombre] = $disk.Estado }
    Write-Json $healthFile @{ Fecha = (Get-Date).ToString('o'); Estados = $states }
    return [pscustomobject]@{ Discos = $disks; Empeoraron = $worse }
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

# Lo que la limpieza automática aprende: cuánta basura hay ahora y qué cachés se vuelven a llenar enseguida. Al lado de los ajustes.
function Get-CleanerMemory {
    $memory = Read-Json (Join-Path (Split-Path $settingsFile) 'limpiador.json') @{}
    if ($memory.Caches -isnot [hashtable]) { $memory.Caches = @{} }
    return $memory
}
function Save-CleanerMemory($memory) { Write-Json (Join-Path (Split-Path $settingsFile) 'limpiador.json') $memory }

# Una caché que después de tres limpiezas volvió a llenarse está en uso: vaciarla solo hace más lento al programa. La dejo un mes.
# Con poco lugar, si pesa mucho o si son temporales, se limpia igual. Anota en $memory lo que ve; devuelve los Id que conviene dejar.
function Select-BusyCaches($rows, $memory, [bool]$low = $false, [DateTime]$now = (Get-Date)) {
    foreach ($row in @($rows | Where-Object { $_ -and -not $_.Abierta -and $_.Categoria -ne 'temporales' })) {
        $was = $memory.Caches[[string]$row.Id]
        if ($was -and [long]$was.Bytes -ge 100MB) {
            $back = ($now - [DateTime]::Parse($was.Fecha)).TotalDays -le 10 -and $row.Bytes -ge 0.6 * [long]$was.Bytes
            $was.Vuelve = if ($back) { [int]$was.Vuelve + 1 } else { [Math]::Max(0, [int]$was.Vuelve - 1) }
        }
        if ($was -and -not $low -and $row.Bytes -lt 2GB -and ($was.Dejada -or [int]$was.Vuelve -ge 3)) {
            if (-not $was.Dejada) { $was.Dejada = $now.ToString('o') }
            if (($now - [DateTime]::Parse($was.Dejada)).TotalDays -lt 30) { [string]$row.Id; continue }
            $was.Vuelve = 0
        }
        $memory.Caches[[string]$row.Id] = @{ Fecha = $now.ToString('o'); Bytes = [long]$row.Bytes; Vuelve = $(if ($was) { [int]$was.Vuelve } else { 0 }); Dejada = $null }
    }
}

# Seguir limpiando sola, o dejar el resto para después: con un juego o algo a pantalla completa se corta siempre; si volviste a la compu, también,
# salvo que falte lugar. Si ya la estabas usando cuando empezó, sigue de fondo.
function Test-KeepCleaning([bool]$away, [bool]$low, [bool]$busy, [int]$idle) { -not $busy -and ($low -or -not $away -or $idle -ge 20) }
function Get-CleaningRule([bool]$low) {
    $away = $false; try { $away = [Presence]::IdleSeconds() -ge 180 } catch { }
    [scriptblock]::Create("try { Test-KeepCleaning `$$away `$$low ([Presence]::IsBusy()) ([Presence]::IdleSeconds()) } catch { `$true }")
}

# Lo que quedó sin limpiar porque su programa estaba abierto, o porque volviste: se retoma apenas se puede, sin esperar a la semana que viene.
function Select-PendingCaches($rows, $results) {
    $rows = @($rows); $results = @($results)
    for ($i = 0; $i -lt $rows.Count -and $i -lt $results.Count; $i++) { if ($results[$i].Omitida -and [long]$rows[$i].Bytes -ge 100MB) { [string]$rows[$i].Id } }
}
function Test-PendingDue($memory, [int]$idle, [DateTime]$now = (Get-Date)) {
    @($memory.Pendientes | Where-Object { $_ }).Count -gt 0 -and $idle -ge 180 -and ($now - [DateTime]::Parse($memory.PendientesFecha)).TotalHours -ge 3
}
function Invoke-PendingCleanup($progress) {
    $settings = Get-Settings; $memory = Get-CleanerMemory; $waiting = @($memory.Pendientes | Where-Object { $_ }); $low = Test-LowSpace $settings
    $summary = [pscustomobject]@{ Caches = 0L; Papelera = 0L; Cuarentena = 0L; Vencidos = 0; Omitidas = @(); Movidos = 0; Dejadas = @(); Pendientes = 0 }
    if (-not $waiting.Count) { return $summary }
    # Las que siguen abiertas ni se miden. Si mientras tanto cambiaste el nivel de su grupo, salen de la lista.
    $running = Get-RunningNames
    $mine = @(Get-CacheCatalog $settings $false | Where-Object { -not $_.Admin -and [string]$_.Id -in $waiting -and (Get-CategoryLevel $settings $_.Categoria) -eq 'Automatico' })
    $open = @($mine | Where-Object { Test-Running $_.Proceso $running }); $free = @($mine | Where-Object { -not (Test-Running $_.Proceso $running) }); $left = @($open | ForEach-Object { [string]$_.Id })
    if ($free.Count) {
        $rows = @(Measure-Catalog $free $progress | Where-Object { $_.Bytes -gt 0 } | Sort-Object Bytes -Descending)
        $results = @(if ($rows.Count) { Invoke-CacheClean $rows $progress 'Automática' $false (Get-CleaningRule $low) })
        $summary.Caches = [long](($results | Measure-Object Bytes -Sum).Sum); $left += @(Select-PendingCaches $rows $results)
    }
    $memory = Get-CleanerMemory; $memory.Pendientes = $left; $memory.PendientesFecha = (Get-Date).ToString('o'); Save-CleanerMemory $memory
    $summary.Pendientes = $left.Count
    return $summary
}

# Cuánta basura hay para limpiar sola. Se mide una vez por día, de fondo.
function Test-JunkDue($memory, [DateTime]$now = (Get-Date)) { -not $memory.Basura -or ($now - [DateTime]::Parse($memory.Basura.Fecha)).TotalHours -ge 20 }
function Save-JunkSize {
    $settings = Get-Settings
    $rows = @(Measure-Catalog @(Get-CacheCatalog $settings $false | Where-Object { -not $_.Admin -and (Get-CategoryLevel $settings $_.Categoria) -eq 'Automatico' }) $null)
    $memory = Get-CleanerMemory
    $bytes = [long](@($rows | Where-Object { -not $_.Abierta -and -not $memory.Caches[[string]$_.Id].Dejada }) | Measure-Object Bytes -Sum).Sum
    $memory.Basura = @{ Fecha = (Get-Date).ToString('o'); Bytes = $bytes }; Save-CleanerMemory $memory
}

# ¿Toca buscar sugerencias con la ventana cerrada? Una vez por día como mucho, y solo si pasó la semana entre un aviso y otro.
# Antes la fecha se anotaba recién al avisar: sin 1 GB para mostrar, el análisis completo se repetía en cada vuelta.
function Test-SuggestionDue($settings, [DateTime]$now = (Get-Date)) {
    $since = { param($date) $when = [DateTime]::MinValue; if ($date -and [DateTime]::TryParse([string]$date, [ref]$when) -and $when -le $now) { ($now - $when).TotalDays } else { [double]::MaxValue } }
    return (& $since $settings.UltimoAvisoSugerencias) -ge 7 -and (& $since $settings.UltimoAnalisis) -ge 1
}

function Test-CleanupDue($settings, [int]$idleSeconds = -1) {
    if (-not $settings.AutoLimpieza) { return $false }
    if (-not $settings.UltimaAutoLimpieza) { return $true }
    $drive = New-Object IO.DriveInfo($systemRoot)
    $since = ((Get-Date) - [DateTime]::Parse($settings.UltimaAutoLimpieza)).TotalDays
    $away = $idleSeconds -lt 0 -or $idleSeconds -ge 180
    # Con poco lugar no espero la semana, pero tampoco insisto a cada rato: lo que se podía borrar ya se borró.
    if ($drive.AvailableFreeSpace -lt [long]$settings.UmbralGB * 1GB) { return $since -ge 1 -or ($since -ge 0.25 -and $away) }
    # Se juntó basura de verdad: el 2 % del disco, entre 2 y 10 GB. Se limpia cuando no estás usando la compu.
    $junk = (Get-CleanerMemory).Basura
    if ($junk -and $since -ge 1 -and $away -and [DateTime]::Parse($junk.Fecha) -gt [DateTime]::Parse($settings.UltimaAutoLimpieza) -and
        [long]$junk.Bytes -ge [Math]::Min(10GB, [Math]::Max(2GB, 0.02 * $drive.TotalSize))) { return $true }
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
    $summary = [pscustomobject]@{ Caches = 0L; Papelera = 0L; Cuarentena = 0L; Vencidos = 0; Omitidas = @(); Movidos = 0; Dejadas = @(); Pendientes = 0 }

    # Sola, la app no acorta los plazos aunque falte lugar: eso queda para cuando limpiás vos y lo ves.
    $yours = $origin -eq 'Manual'; $low = Test-LowSpace $settings
    $catalog = @(Get-CacheCatalog $settings ($yours -and $low) | Where-Object { -not $_.Admin -and (Get-CategoryLevel $settings $_.Categoria) -eq 'Automatico' })
    if ($catalog.Count) {
        $rows = @(Measure-Catalog $catalog $progress | Where-Object { $_.Bytes -gt 0 })
        if (-not $yours) {
            try {
                $memory = Get-CleanerMemory; $busy = @(Select-BusyCaches $rows $memory $low); $memory.Basura = $null; Save-CleanerMemory $memory
                $summary.Dejadas = @($rows | Where-Object { [string]$_.Id -in $busy } | ForEach-Object { $_.Nombre }); $rows = @($rows | Where-Object { [string]$_.Id -notin $busy })
            } catch { }
            # Primero lo que más pesa: si se corta, lo grande ya está hecho.
            $rows = @($rows | Sort-Object Bytes -Descending)
        }
        $results = @(Invoke-CacheClean $rows $progress $origin $false $(if ($origin -eq 'Automática') { Get-CleaningRule $low }))
        $summary.Caches = [long](($results | Measure-Object Bytes -Sum).Sum)
        if (-not $yours) {
            try {
                $memory = Get-CleanerMemory; $memory.Pendientes = @(Select-PendingCaches $rows $results); $memory.PendientesFecha = (Get-Date).ToString('o'); Save-CleanerMemory $memory
                $summary.Pendientes = $memory.Pendientes.Count
            } catch { }
        }
        $summary.Omitidas = @($results | Where-Object { $_.Omitida -and $_.Motivo -ne 'después' } | ForEach-Object Nombre)
    }

    if ([int]$settings.DiasPapelera -gt 0) {
        if ($progress) { $progress.Texto = 'Vaciando lo viejo de la Papelera…' }
        foreach ($root in $driveRoots) {
            try {
                $purged = [DriveRecycleBin]::PurgeOlderThan($root, [int]$settings.DiasPapelera)
                if ($purged.Items) {
                    $summary.Papelera += $purged.Bytes
                    Write-CleanupLog "Papelera ($origin)" $root $purged.Bytes (Get-OldItemsText $purged.Items $settings.DiasPapelera)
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

    # Se leen de nuevo: esto tarda minutos, y con la copia del principio se perdía lo que hubieras cambiado mientras tanto.
    $fresh = Get-Settings; $fresh.UltimaAutoLimpieza = (Get-Date).ToString('o')
    Save-Settings $fresh
    try { Add-FreeSpaceSample } catch { }
    return $summary
}

# Lo mismo que haría Invoke-AutoCleanup, sin tocar nada: qué limpiaría, qué omitiría y por qué.
function Get-AutoCleanupPreview($progress) {
    $settings = Get-Settings
    $lines = New-Object Collections.Generic.List[object]
    $add = { param($group, $name, [long]$bytes, $note) $lines.Add([pscustomobject]@{ Grupo = $group; Nombre = $name; Bytes = $bytes; Nota = $note }) }
    $catalog = @(Get-CacheCatalog $settings $false | Where-Object { -not $_.Admin -and (Get-CategoryLevel $settings $_.Categoria) -eq 'Automatico' })
    $rows = @(Measure-Catalog $catalog $progress | Where-Object { $_.Bytes -gt 0 }); $busy = @(Select-BusyCaches $rows (Get-CleanerMemory) (Test-LowSpace $settings))
    foreach ($row in $rows) {
        if ([string]$row.Id -in $busy) { & $add 'Cachés' $row.Nombre 0 "la dejaría: se vuelve a llenar enseguida ($(Format-Size $row.Bytes))" }
        elseif ($row.Abierta) { & $add 'Cachés' $row.Nombre 0 "está abierta: la limpiaría cuando la cierres ($(Format-Size $row.Bytes))" }
        else { & $add 'Cachés' $row.Nombre $row.Bytes (Get-FilesText $row.Archivos) }
    }
    if ([int]$settings.DiasPapelera -gt 0) {
        if ($progress) { $progress.Texto = 'Mirando la Papelera…' }
        foreach ($root in $driveRoots) {
            try {
                $old = [DriveRecycleBin]::MeasureOlderThan($root, [int]$settings.DiasPapelera)
                if ($old.Items) { & $add 'Papelera' "Papelera de $($root.TrimEnd('\'))" $old.Bytes (Get-OldItemsText $old.Items $settings.DiasPapelera) }
            } catch { }
        }
    }
    foreach ($item in @(Get-Quarantine)) {
        try { if ([DateTime]::Parse($item.Vence) -lt (Get-Date)) { & $add 'Cuarentena vencida' $item.Nombre ([long]$item.Bytes) "venció el $([DateTime]::Parse($item.Vence).ToString('d/M/yyyy'))" } } catch { }
    }
    $autoSuggestions = @($Categories.Keys | Where-Object { $Categories[$_].Tipo -eq 'sugerencia' -and (Get-CategoryLevel $settings $_) -eq 'Automatico' })
    if ($autoSuggestions.Count) {
        foreach ($item in @(Get-Suggestions $settings $progress)) {
            if ($item.Categoria -notin $autoSuggestions -or $item.Confianza -ne 'Alta') { continue }
            & $add 'A la cuarentena' $item.Nombre $item.Bytes $item.Motivo
        }
    }
    return [pscustomobject]@{
        Lineas = $lines.ToArray(); Total = [long](($lines | Measure-Object Bytes -Sum).Sum)
        Activa = [bool]$settings.AutoLimpieza; Ultima = $settings.UltimaAutoLimpieza
    }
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

# ---------------------------------------------------------------- Llevar a otro disco

# Una carpeta pesada pasa a otra unidad y en su lugar queda un enlace (junction): los programas la siguen encontrando
# donde estaba. Se copia entera, se comprueba, y recién ahí se quita el original. «Traer de vuelta» lo deshace.
$movesFile = Join-Path $dataFolder 'mudanzas.json'
# Las carpetas que se llevaron con el nombre anterior («Clean IA App - Movido») siguen donde están.
$moveFolderName = 'NitroSweep - Movido'

# Read-Json devuelve la lista adentro de otra: hay que abrirla, o con dos o más carpetas se leen como una sola.
function Get-MovedFolders { @(Read-Json $movesFile @() | ForEach-Object { $_ } | Where-Object { $_ }) }
function Save-MovedFolders($items) { Write-Json $movesFile @($items) }

function Test-Junction([string]$path) {
    try { return ([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) -ne 0 } catch { return $false }
}

# Carpetas que no se mueven: las de Windows y las que el sistema espera en su lugar, aunque dentro de ellas sí se pueda.
function Test-MovableFolder([string]$path) {
    if (-not (Test-SafePath $path) -or -not [IO.Directory]::Exists($path)) { return $false }
    $full = [IO.Path]::GetFullPath($path).TrimEnd('\')
    $fixed = @($userProfile, $localAppData, $roamingAppData, (Split-Path $localAppData), $env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData,
        [Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('MyDocuments'), [Environment]::GetFolderPath('MyPictures'),
        [Environment]::GetFolderPath('MyMusic'), [Environment]::GetFolderPath('MyVideos'), (Get-DownloadsFolder), $dataFolder,
        (Join-Path $localAppData 'Temp'), [IO.Path]::GetTempPath()) | Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\') }
    if ($full -in $fixed) { return $false }
    # La propia app, la cuarentena y lo ya movido, tampoco.
    if ($full.StartsWith($dataFolder.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) { return $false }
    if ($full -match '\\(LimpiadorIA\.Cuarentena|(NitroSweep|Clean IA App) - Movido)(\\|$)') { return $false }
    return $true
}

function Get-MoveTarget([string]$source, [string]$driveRoot) {
    $base = Join-Path $driveRoot $moveFolderName
    $leaf = [IO.Path]::GetFileName($source.TrimEnd('\'))
    $parent = [IO.Path]::GetFileName([IO.Path]::GetDirectoryName($source.TrimEnd('\')))
    $target = Join-Path $base $leaf
    # Dos carpetas «cache» de programas distintos no se pisan.
    if ([IO.Directory]::Exists($target) -and $parent) { $target = Join-Path $base "$parent - $leaf" }
    $n = 2
    $candidate = $target
    while ([IO.Directory]::Exists($candidate)) { $candidate = "$target ($n)"; $n++ }
    return $candidate
}

# Copia con robocopy (atributos, fechas, sin seguir enlaces), rehace los enlaces de adentro y comprueba que llegó todo.
# robocopy saltea los enlaces (/XJ): sin rehacerlos, la carpeta de pnpm o la de Hugging Face llegaría incompleta.
function Copy-FolderVerified([string]$from, [string]$to) {
    $links = @([FileTools]::FindLinks($from))
    $unknown = @($links | Where-Object { $_.Kind -eq 'otro' })
    if ($unknown.Count) { throw "Esa carpeta tiene adentro un enlace que no sé copiar ($($unknown[0].Path)). No cambié nada." }
    [void][IO.Directory]::CreateDirectory($to)
    $robocopy = Join-Path $env:SystemRoot 'System32\robocopy.exe'
    $process = Start-Process -FilePath $robocopy -ArgumentList @("`"$from`"", "`"$to`"", '/E', '/COPY:DAT', '/DCOPY:DAT', '/XJ', '/R:1', '/W:1', '/NFL', '/NDL', '/NP', '/NJH', '/NJS') -WindowStyle Hidden -Wait -PassThru
    if ($process.ExitCode -ge 8) { throw "No pude copiar todo: algún programa está usando esa carpeta o hay archivos que no se pueden leer (código $($process.ExitCode)). No cambié nada." }
    $before = [FileTools]::Measure($from, 0); $after = [FileTools]::Measure($to, 0)
    if ($before.Files -ne $after.Files -or $before.Bytes -ne $after.Bytes) {
        throw "La copia no quedó igual: $($after.Files) de $($before.Files) archivos, $(Format-Size $after.Bytes) de $(Format-Size $before.Bytes)."
    }
    foreach ($link in $links) {
        $path = Join-Path $to $link.Path
        if ($link.Kind -eq 'union') { New-Junction $path $link.Target }
        elseif (-not [FileTools]::CreateSymbolicLink($path, $link.Target, $link.Directory)) {
            throw "Esa carpeta tiene adentro enlaces simbólicos y Windows no me deja copiarlos ($($link.Path)). Probá abriéndome como administrador. No cambié nada."
        }
    }
    if (@([FileTools]::FindLinks($to)).Count -ne $links.Count) { throw 'La copia no quedó igual: faltan enlaces. No cambié nada.' }
    return $before
}

function New-Junction([string]$link, [string]$target) {
    $output = & cmd.exe /d /c "mklink /J `"$link`" `"$target`"" 2>&1
    if ($LASTEXITCODE -or -not (Test-Junction $link)) { throw "Windows no creó el enlace: $output" }
}

function Move-FolderToDrive([string]$source, [string]$driveRoot, $progress) {
    $source = [IO.Path]::GetFullPath($source).TrimEnd('\')
    if (-not (Test-MovableFolder $source)) { throw 'Esa carpeta no se puede mover: Windows o algún programa la necesitan en su lugar.' }
    if ([IO.Path]::GetPathRoot($source) -eq $driveRoot) { throw 'Elegí otra unidad: ya está en esa.' }
    $size = [FileTools]::Measure($source, 0)
    $free = (New-Object IO.DriveInfo($driveRoot)).AvailableFreeSpace
    if ($free -lt $size.Bytes + 1GB) { throw "En $driveRoot no hay lugar: hacen falta $(Format-Size ($size.Bytes + 1GB)) y quedan $(Format-Size $free)." }
    $target = Get-MoveTarget $source $driveRoot
    if ($progress) { $progress.Texto = "Copiando $(Format-Size $size.Bytes) a $driveRoot…" }
    try { [void](Copy-FolderVerified $source $target) }
    # DeleteTree y no Remove-Item: no entra en los enlaces, que apuntan a archivos de verdad.
    catch { [void][FileTools]::DeleteTree($target); throw }
    # Si un programa tiene algo abierto, el cambio de nombre falla y no se toca nada.
    $aside = "$source.cia-mudando"
    try { [IO.Directory]::Move($source, $aside) }
    catch {
        [void][FileTools]::DeleteTree($target)
        if ($_.Exception.InnerException -is [UnauthorizedAccessException] -or $_.Exception -is [UnauthorizedAccessException]) {
            throw 'Para mover esa carpeta hace falta abrirme como administrador. No cambié nada.'
        }
        throw 'Algún programa está usando esa carpeta. Cerralo y probá de nuevo; no cambié nada.'
    }
    try { New-Junction $source $target }
    catch {
        [IO.Directory]::Move($aside, $source)
        [void][FileTools]::DeleteTree($target)
        throw
    }
    if ($progress) { $progress.Texto = 'Quitando la copia original…' }
    $left = [FileTools]::DeleteFiles($aside, 0, [string[]]@())
    [void][FileTools]::DeleteTree($aside)
    $entry = @{ Id = [guid]::NewGuid().ToString('N'); Origen = $source; Destino = $target; Bytes = $size.Bytes; Fecha = (Get-Date).ToString('o') }
    Save-MovedFolders (@(Get-MovedFolders) + $entry)
    Write-CleanupLog 'Movido a otro disco' $source $size.Bytes "-> $target"
    return @{ Bytes = $size.Bytes; Destino = $target; Restos = [IO.Directory]::Exists($aside); Fallidos = $left.Failed }
}

function Restore-MovedFolder([string]$id, $progress) {
    $items = @(Get-MovedFolders)
    $entry = $items | Where-Object { $_.Id -eq $id } | Select-Object -First 1
    if (-not $entry) { throw 'No encuentro esa carpeta en la lista.' }
    $origin = [string]$entry.Origen; $target = [string]$entry.Destino
    if (-not [IO.Directory]::Exists($target)) { throw "La carpeta movida ya no está en $target." }
    if ([IO.Directory]::Exists($origin) -and -not (Test-Junction $origin)) { throw "Ya hay una carpeta de verdad en $origin; no la piso." }
    $size = [FileTools]::Measure($target, 0)
    $free = (New-Object IO.DriveInfo([IO.Path]::GetPathRoot($origin))).AvailableFreeSpace
    if ($free -lt $size.Bytes + 1GB) { throw "En $([IO.Path]::GetPathRoot($origin)) no hay lugar para traerla: hacen falta $(Format-Size ($size.Bytes + 1GB))." }
    if ($progress) { $progress.Texto = "Trayendo $(Format-Size $size.Bytes) de vuelta…" }
    # Primero el enlace: borrarlo no toca lo que hay del otro lado.
    if (Test-Junction $origin) { [IO.Directory]::Delete($origin, $false) }
    try { [void](Copy-FolderVerified $target $origin) }
    catch {
        [void][FileTools]::DeleteTree($origin)
        New-Junction $origin $target
        throw
    }
    [void][FileTools]::DeleteTree($target)
    Save-MovedFolders @($items | Where-Object { $_.Id -ne $id })
    Write-CleanupLog 'Traído de vuelta' $origin $size.Bytes "<- $target"
    return @{ Bytes = $size.Bytes }
}

# Carpetas de IA que conviene llevar a otro disco: modelos y descargas. Van con un enlace, así que lo que se baje después
# también queda en la otra unidad, sin tocar variables de entorno. No se ofrecen las que ya están detrás de un enlace.
function Get-AIFolders($settings, [long]$minBytes = 500MB, $installs = $null) {
    if ($null -eq $installs) { $installs = @(Get-AIInstalls $settings) }
    $places = @(
        @{ Nombre = 'Hugging Face'; Ruta = Get-HuggingFaceRoot }
        @{ Nombre = 'Ollama'; Ruta = $(if ($env:OLLAMA_MODELS) { $env:OLLAMA_MODELS } else { Join-Path $userProfile '.ollama\models' }) }
        @{ Nombre = 'LM Studio'; Ruta = Join-Path $userProfile '.lmstudio\models' }
        @{ Nombre = 'PyTorch'; Ruta = $(if ($env:TORCH_HOME) { $env:TORCH_HOME } else { Join-Path $userProfile '.cache\torch' }) }
        @{ Nombre = 'pip'; Ruta = $(if ($env:PIP_CACHE_DIR) { $env:PIP_CACHE_DIR } else { Join-Path $localAppData 'pip\cache' }) }
    ) + @(foreach ($install in @($installs)) { if ($install) { @{ Nombre = "Modelos de $(Get-AIInstallName $install)"; Ruta = Join-Path $install.Ruta 'models' } } })
    $seen = @{}
    $found = foreach ($place in $places) {
        $path = ([string]$place.Ruta).TrimEnd('\')
        if (-not $path -or $seen[$path] -or -not (Test-MovableFolder $path) -or (Test-BehindLink $path)) { continue }
        $seen[$path] = $true
        $bytes = [long][FileTools]::Measure($path, 0).Bytes
        if ($bytes -ge $minBytes) { [pscustomobject]@{ Nombre = $place.Nombre; Ruta = $path; Bytes = $bytes } }
    }
    return @($found | Sort-Object Bytes -Descending)
}

function Test-BehindLink([string]$path) {
    while ($path) {
        if (Test-Junction $path) { return $true }
        $path = [IO.Path]::GetDirectoryName($path)
    }
    return $false
}

# ---------------------------------------------------------------- Exportar e importar ajustes

# Lo que depende de esta computadora o de esta sesión no se exporta.
$machineSettings = 'AsistentePermiso','UltimaAutoLimpieza','UltimoAvisoSugerencias','UltimoAnalisis','UltimoAvisoDefender','UltimoAvisoBar','UltimaBusquedaActualizacion','ActualizacionFallida',
    'InstalacionesIA','UltimoResumenMensual','Ventana','Administrador','VersionOmitida','UltimoAvisoDisco','UltimoResumenSemanal','Limitados','Tareas'

function Export-AppSettings([string]$path) {
    $settings = Get-Settings
    foreach ($name in $machineSettings) { $settings.Remove($name) }
    # «Programa» conserva el nombre viejo: así los ajustes se importan igual en cualquier versión.
    $package = [ordered]@{ Programa = 'Clean IA App'; Formato = 1; Fecha = (Get-Date).ToString('o'); Ajustes = $settings; Aprendizaje = (Get-Learning)
        # Qué ajustes de Optimizar están puestos: solo sus nombres internos.
        Optimizar = @(if ([IO.File]::Exists($tweaksFile)) { Get-TweakChanges | ForEach-Object { [string]$_.Id } }) }
    Write-Json $path $package
}

function Import-AppSettings([string]$path) {
    $package = $null
    try { $package = ConvertTo-Hashtable (ConvertFrom-Json ([IO.File]::ReadAllText($path))) } catch { }
    if (-not $package -or $package.Programa -ne 'Clean IA App' -or $package.Ajustes -isnot [hashtable]) {
        throw 'Ese archivo no es una exportación de NitroSweep.'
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

# ---- Avisos de Windows que siguen a la vista aunque la app se cierre. Los globos de la bandeja se van con su ícono, y Windows no siempre los muestra.

$toastId = 'NitroSweep.PCOptimizer'
$toastLink = 'nitrosweep'

# Windows pide un nombre y un ícono registrados para la cuenta. Tocar el aviso abre la app por su propio enlace, que no recibe nada de afuera.
function Register-Toast([string]$exe, $icon) {
    $classes = 'HKCU:\Software\Classes'; $key = "$classes\AppUserModelId\$toastId"
    if (-not (Test-Path -LiteralPath $key)) { [void](New-Item -Path $key -Force) }
    Set-ItemProperty -LiteralPath $key -Name 'DisplayName' -Value 'NitroSweep PC Optimizer'
    if ($icon) {
        $picture = Join-Path $dataFolder 'aviso.png'
        if (-not [IO.File]::Exists($picture)) {
            [void][IO.Directory]::CreateDirectory($dataFolder)
            $large = New-Object Drawing.Icon($icon, 64, 64); $bitmap = $large.ToBitmap()
            try { $bitmap.Save($picture, [Drawing.Imaging.ImageFormat]::Png) } finally { $bitmap.Dispose(); $large.Dispose() }
        }
        Set-ItemProperty -LiteralPath $key -Name 'IconUri' -Value $picture
    }
    if ($exe) {
        $command = "$classes\$toastLink\shell\open\command"
        if (-not (Test-Path -LiteralPath $command)) { [void](New-Item -Path $command -Force) }
        Set-ItemProperty -LiteralPath "$classes\$toastLink" -Name '(default)' -Value 'URL:NitroSweep'
        Set-ItemProperty -LiteralPath "$classes\$toastLink" -Name 'URL Protocol' -Value ''
        Set-ItemProperty -LiteralPath $command -Name '(default)' -Value ('"{0}"' -f $exe)
    }
}

function Get-ToastXml([string]$title, [string]$text, [bool]$opens) {
    $xml = New-Object Xml.XmlDocument; $parent = $xml
    foreach ($name in 'toast', 'visual', 'binding') { $parent = $parent.AppendChild($xml.CreateElement($name)) }
    $parent.SetAttribute('template', 'ToastGeneric')
    if ($opens) { $xml.DocumentElement.SetAttribute('activationType', 'protocol'); $xml.DocumentElement.SetAttribute('launch', "${toastLink}:abrir") }
    foreach ($line in $title, $text) { if ($line) { $item = $xml.CreateElement('text'); $item.InnerText = $line; [void]$parent.AppendChild($item) } }
    $xml.OuterXml
}

# Un aviso con la misma etiqueta reemplaza al anterior. Con $minutes, se borra solo. Devuelve si Windows lo aceptó.
function Show-Toast([string]$title, [string]$text, [string]$tag, [string]$exe = '', $icon = $null, [int]$minutes = 0, [bool]$hidden = $false) {
    try {
        Register-Toast $exe $icon
        [void][Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
        [void][Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom, ContentType = WindowsRuntime]
        $xml = New-Object Windows.Data.Xml.Dom.XmlDocument
        $xml.LoadXml((Get-ToastXml $title $text ([bool]$exe)))
        $toast = New-Object Windows.UI.Notifications.ToastNotification $xml
        $toast.Tag = $tag; $toast.Group = $toastLink; $toast.SuppressPopup = $hidden
        if ($minutes) { $toast.ExpirationTime = [DateTimeOffset]::Now.AddMinutes($minutes) }
        [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($toastId).Show($toast)
        return $true
    } catch { return $false }
}

function Hide-Toast([string]$tag) { try { [Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]::History.Remove($tag, $toastLink, $toastId) } catch { } }

# La app se actualiza cuando no la usás: el aviso de cómo salió espera a que toques el teclado o el mouse. Sin ese dato, no espera.
# Las velocidades se guardan como texto: 'auto', 'juego' o 'p60'. VentUno, las de uno por uno: 'cpu-0=p60;video-1=auto'. Vacías: nunca se eligió nada.
function ConvertFrom-FanChoice([string]$text) {
    $all = @{}
    foreach ($pair in $text -split ';') { if ($pair -match '^([a-z]+-\d+)=(auto|juego|p\d{1,3})$') { $all[$Matches[1]] = $Matches[2] } }
    return $all
}

# Qué velocidad le toca a un ventilador: -1, automática; $null, no tocarlo.
function Get-FanWish($knob, $settings, [bool]$playing) {
    # La velocidad del perfil del juego manda mientras se juega. Al salir, el que nunca tuvo una elegida vuelve a la automática.
    $pick = if ($playing -and $settings.VentJuego -and $knob.Connected) { $settings.VentJuego } elseif ($settings.VentUno) { (ConvertFrom-FanChoice $settings.VentUno)[$knob.Key] } elseif ($knob.Connected) { $settings.VentTodos }
    if (-not $pick) { return $(if ($settings.VentPrestado -and $knob.Connected) { -1 }) }
    if ($pick -eq 'juego') { $pick = if ($playing) { 'p80' } else { 'auto' } }
    if ($pick -notmatch '^p(\d{1,3})$') { return -1 }
    # Con refrigeración líquida, en el conector del procesador está la bomba: nunca va lenta.
    $floor = if ($settings.RefriLiquida -and $knob.Kind -eq 'cpu') { 70 } else { $knob.Floor }
    return [Math]::Min(100, [Math]::Max([int]$Matches[1], $floor))
}

# Las órdenes para que el servicio quede como se eligió. Ninguna si ya está así.
function Get-FanOrders($knobs, $settings, [bool]$playing) {
    foreach ($knob in $knobs) {
        $wish = Get-FanWish $knob $settings $playing
        if ($null -eq $wish -or $wish -eq $knob.Wanted) { continue }
        129 + $knob.Index
        if ($wish -lt 0) { 251 } else { 150 + $wish }
    }
}

function Test-UserAway { try { return [Presence]::IdleSeconds() -ge 30 } catch { return $false } }

# El aviso de cuando empieza: la app se cierra enseguida, así que dice qué está pasando y que vuelve sola.
function Get-UpdateStartNote($update, [bool]$permission) {
    @{ Titulo = $(if ($update.Anterior) { "Volviendo a la versión $($update.Version)…" } else { "Actualizando a la versión $($update.Version)…" })
        Texto = $(if ($permission) { 'Me cierro, la instalo y vuelvo. Windows te pide permiso.' } else { 'Me cierro, la instalo y vuelvo. Tarda unos segundos.' }) }
}

# El aviso de Windows después de actualizarse: la versión y lo primero que cambió. Windows corta en 255 letras.
function Get-UpdateNote([string]$news, [string]$version, [bool]$back) {
    if ($back) { return @{ Titulo = "Volví a la versión $version"; Texto = 'Tus ajustes y la cuarentena siguen igual.' } }
    $change = [string]@(@(Get-ReleaseNotes $news $version)[0].Cambios | Where-Object { $_ })[0]
    if ($change.Length -gt 180) { $change = $change.Substring(0, 180) -replace '\s+\S*$', '…' }
    @{ Titulo = "Me actualicé a la versión $version"; Texto = "$change Tocá para ver qué cambió.".Trim() }
}

# El texto de un Release de GitHub, sin las marcas de Markdown. Lo que sigue a «<!-- fin de novedades -->»
# (descargas, requisitos) es para la página de GitHub, no para la app.
function ConvertFrom-ReleaseBody([string]$body) {
    # Con la app en inglés se lee la parte en inglés; las versiones viejas no la tienen.
    if ([Idioma]::English -and $body -match '(?s)<!-- english -->(.+)') { $body = $Matches[1] }
    $lines = @(foreach ($line in ($body -split "`r?`n")) {
        if ($line -match '^\s*<!--\s*fin de novedades\s*-->') { break }
        if ($line -match '^\s*<') { continue }
        $plain = $line -replace '^\s*#+\s*', '' -replace '\*\*|`', '' -replace '\[([^\]]+)\]\([^)]+\)', '$1' -replace '^\s*[-*]\s+', '• '
        if ($plain.Trim() -and $plain -notmatch '(?i)^(full changelog|what''s changed)') { $plain.Trim() }
    })
    return ($lines | Select-Object -First 14) -join "`n"
}

# El texto de la página del Release en GitHub. Las novedades van primero y son lo único que muestra la app.
function New-ReleaseBody([string]$version, [string[]]$changes, [string]$repo = 'marcoscd2203/clean-ia-app', [string[]]$english = @()) {
    $base = "https://github.com/$repo/releases/download/v$version"
    $image = "https://raw.githubusercontent.com/$repo/main/documentos/imagenes"
    return (@(
        "## Novedades de la $version"
        $changes | ForEach-Object { "- $_" }
        '<!-- fin de novedades -->'
        if ($english.Count) {
            ''
            '<!-- english -->'
            "## What is new in $version"
            $english | ForEach-Object { "- $_" }
            '<!-- fin de novedades -->'
        }
        ''
        "<p align=`"center`"><img src=`"$image/inicio.png`" width=`"720`" alt=`"NitroSweep PC Optimizer`"></p>"
        ''
        '## Descargar'
        ''
        '| | Archivo | Para quién |'
        '|---|---|---|'
        "| ⭐ | [**Setup-NitroSweep-$version.exe**]($base/Setup-NitroSweep-$version.exe) | **Recomendado.** Se instala para tu usuario, sin pedir permisos de administrador. |"
        "| 🏢 | [Setup-NitroSweep.msi]($base/Setup-NitroSweep.msi) | Para todos los usuarios de la PC o para instalar en varias PCs. |"
        "| 📦 | [NitroSweep.exe]($base/NitroSweep.exe) | Portátil: se abre sin instalar, desde cualquier carpeta o un pendrive. |"
        ''
        '> Antes se llamaba Clean IA App. Si ya la tenés, no bajes nada: se actualiza sola en unos minutos, cuando no la estás usando. Los archivos con el nombre anterior son los mismos, y están para esa actualización.'
        ''
        '## Requisitos'
        ''
        '- **Windows 10 u 11 de 64 bits.** No hace falta instalar nada más: usa PowerShell 5.1 y .NET Framework 4, que ya vienen con Windows.'
        '- Unos **6 MB** libres en el disco. No necesita placa de video ni una PC potente.'
        '- No necesita permisos de administrador. Internet, solo para buscar actualizaciones.'
        ''
        '<details><summary>Cómo comprobar que la descarga es auténtica</summary>'
        ''
        "``firma.json`` tiene el SHA-256 de cada archivo y ``firma.sig`` es su firma con la clave del autor. La app instalada"
        'comprueba las dos antes de actualizarse: si un archivo no coincide o la firma no es válida, no lo instala.'
        ''
        '</details>'
    ) -join "`n")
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
    # «hoy» también es una clave de la app, así que el traductor no lo toca: dentro de una frase quedaba en español.
    if ($days -le 0) { [Idioma]::T('hoy') } elseif ($days -eq 1) { [Idioma]::T('ayer') } elseif ($days -lt 60) { "hace $days días" }
    elseif ($days -lt 730) { "hace $([int]($days / 30)) meses" } else { "hace $([int]($days / 365)) años" }
}

# ---------------------------------------------------------------- Actualizaciones

$repoUrl = 'https://github.com/marcoscd2203/clean-ia-app'
$releasesApi = 'https://api.github.com/repos/marcoscd2203/clean-ia-app/releases/latest'
$innoAppKey = '{5C0B7E2A-6B1D-4F0E-9A3C-8E2D4B7F1A60}_is1'
$releasesListApi = 'https://api.github.com/repos/marcoscd2203/clean-ia-app/releases?per_page=30'
$updateFolder = Join-Path $dataFolder 'actualizacion'
$updateResultFile = Join-Path $updateFolder 'resultado.json'

# Parte pública de la clave con la que el autor firma cada Release desde su PC (Firmar-Release.ps1). La privada nunca
# está en GitHub: quien entre a la cuenta puede subir archivos, pero no firmarlos, y la app no instala nada sin firma.
$releaseKeys = @(
    '<RSAKeyValue><Modulus>t0ueCPkVTXb4bPEQg67dhFiZfpHgLd6l5H1fM+Mt6oherbgZGnDleJ5WUt7cSCPXXhCX0AMhLOJ+AWSBavCO3Sh4SxU2DWqEjfH6RzXGAt47796V2mtx3GWDxLwukRzwG7JiNNuogwuxJLS0UC3TdEKktK56PccyAcXpdYRM9VLi3aRQ/be3+dimALsXjQudxKSbdMX+WbqppOYuLjT6GpHvSmrVvwHMO/bCluKoCRID4ImfB/T/zQBjtWefnO/xOjohvZy+dffJoppQH3mGLKOlNhxTZSDQcPekHakaMxqbyPlpZQ0sJJ5HB7S93Q79SY5MSbXHC3W3BU7vaf/PzGUlH3PK1oU/3YSb2fcpVFJ/+TF53My7Gb9LlZ1q4OkUzxn4wB/4AYlf8VCYlYR64wAx3eQ4c5/Z06cqYD9gBpYthE3faCKOJ47nzhrrSj6nxfoUA7RzSAHgDfmn95zy3z+efrfzx62G4YMtIA0cXFANMuU+gPT/eTbKC4b4dRn5</Modulus><Exponent>AQAB</Exponent></RSAKeyValue>'
)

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
    # GitHub contesta 60 preguntas por hora a cada conexión, sumando todos los programas. Sin cupo, se llega por la página.
    try { return ConvertFrom-Json $client.DownloadString($releasesApi) } catch { return Get-DirectRelease ([ReleaseProbe]::Latest("$repoUrl/releases/latest").Result) } finally { $client.Dispose() }
}

# El mismo Release armado desde la página: qué archivos trae y su huella salen de la lista firmada por el autor.
function Get-DirectRelease([string]$location) {
    if ($location -notmatch '/releases/tag/(v(\d+\.\d+\.\d+))$') { throw 'GitHub no contesta. Probá de nuevo en un rato.' }
    $tag = $Matches[1]; $version = $Matches[2]; $base = "$repoUrl/releases/download/$tag"
    $release = [pscustomobject]@{ tag_name = $tag; draft = $false; prerelease = $false; body = ''
        assets = @('firma.json', 'firma.sig' | ForEach-Object { [pscustomobject]@{ name = $_; browser_download_url = "$base/$_"; digest = '' } }) }
    $files = (Get-ReleaseManifest $release $version).Archivos
    $release.assets += @($files.Keys | ForEach-Object { [pscustomobject]@{ name = $_; browser_download_url = "$base/$_"; digest = "sha256:$($files[$_])" } })
    return $release
}

function Get-ReleaseList {
    $client = New-WebClient
    $client.Headers['Accept'] = 'application/vnd.github+json'
    $client.Encoding = [Text.Encoding]::UTF8
    try { return @(ConvertFrom-Json $client.DownloadString($releasesListApi)) } finally { $client.Dispose() }
}

function Get-UrlBytes([string]$url) {
    $client = New-WebClient
    try { return ,$client.DownloadData($url) } finally { $client.Dispose() }
}

# ¿La dirección que contestó GitHub es de una versión para instalar sola? La que falló hace poco no se repite, y la
# que dejaste al volver a la anterior tampoco: solo una más nueva.
function Test-NewerRelease([string]$location, [string]$version, $failed, [string]$skipped = '') {
    $current = $null
    if ($location -notmatch '/releases/tag/v(\d+\.\d+\.\d+)$') { return $false }
    $text = $Matches[1]
    if (-not [version]::TryParse($version, [ref]$current) -or [version]$text -le $current) { return $false }
    if (Test-SkippedVersion $text $skipped) { return $false }
    return -not (Test-FailedUpdate $failed $text)
}

# Una versión que falló descansa tres días. Si solo encontró el programa ocupado, una hora: eso se pasa solo.
function Test-FailedUpdate($failed, [string]$version) {
    [bool]($failed -and $failed.Version -eq $version -and ((Get-Date) - [DateTime]::Parse($failed.Fecha)).TotalHours -lt $(if ($failed.Ocupado) { 1 } else { 72 }))
}

function Test-SkippedVersion([string]$version, [string]$skipped) {
    $mark = $null
    return [bool]($skipped -and [version]::TryParse($skipped, [ref]$mark) -and [version]$version -le $mark)
}

function Test-ReleaseSignature([byte[]]$data, [byte[]]$signature, [string[]]$keys = $releaseKeys) {
    foreach ($key in $keys) {
        $rsa = New-Object Security.Cryptography.RSACryptoServiceProvider
        try {
            $rsa.PersistKeyInCsp = $false
            $rsa.FromXmlString($key)
            if ($rsa.VerifyData($data, 'SHA256', $signature)) { return $true }
        } catch { } finally { $rsa.Dispose() }
    }
    return $false
}

function Find-ReleaseAssetUrl($release, [string]$name) {
    $prefix = "$repoUrl/releases/download/"
    foreach ($asset in @($release.assets)) {
        if (-not $asset -or [string]$asset.name -ne $name) { continue }
        $url = [string]$asset.browser_download_url
        if ($url.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) { return $url }
    }
    return $null
}

# La lista firmada de los archivos del Release: versión y SHA-256 de cada uno. Sin firma válida no se instala nada.
function Get-ReleaseManifest($release, [string]$version) {
    $jsonUrl = Find-ReleaseAssetUrl $release 'firma.json'
    $sigUrl = Find-ReleaseAssetUrl $release 'firma.sig'
    if (-not $jsonUrl -or -not $sigUrl) { throw "La versión $version no está firmada por el autor; no la instalo." }
    $data = Get-UrlBytes $jsonUrl
    $signature = $null
    try { $signature = [Convert]::FromBase64String([Text.Encoding]::ASCII.GetString((Get-UrlBytes $sigUrl)).Trim()) } catch { }
    if (-not $signature -or -not (Test-ReleaseSignature $data $signature)) { throw "La firma de la versión $version no es válida; no la instalo." }
    $manifest = $null
    try { $manifest = ConvertTo-Hashtable (ConvertFrom-Json ([Text.Encoding]::UTF8.GetString($data))) } catch { }
    if (-not $manifest -or $manifest.Programa -ne 'Clean IA App' -or [string]$manifest.Version -ne $version -or $manifest.Archivos -isnot [hashtable]) {
        throw "La firma no corresponde a la versión $version; no la instalo."
    }
    return $manifest
}

# ¿Soy la única persona con cuenta en esta PC? No cuentan las cuentas ocultas de la pantalla de inicio, que crean algunos programas.
# Ante la duda dice que no.
function Test-OnlyUser([string]$root = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion') {
    try {
        $me = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        $hidden = Get-ItemProperty -LiteralPath "$root\Winlogon\SpecialAccounts\UserList" -ErrorAction SilentlyContinue
        foreach ($profile in @(Get-ChildItem -LiteralPath "$root\ProfileList" -ErrorAction Stop)) {
            $sid = $profile.PSChildName
            if ($sid -notmatch '^S-1-(5-21|12-1)-[\d-]+$' -or $sid -eq $me) { continue }
            $folder = [string]$profile.GetValue('ProfileImagePath')
            if (-not $folder -or -not [IO.Directory]::Exists($folder)) { continue }
            $name = try { (New-Object Security.Principal.SecurityIdentifier($sid)).Translate([Security.Principal.NTAccount]).Value.Split('\')[-1] } catch { [IO.Path]::GetFileName($folder) }
            if ($hidden -and $null -ne $hidden.$name -and [int]$hidden.$name -eq 0) { continue }
            return $false
        }
        return $true
    } catch { return $false }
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
    # Ya bajada y sin instalar: si es la misma, no se baja de nuevo.
    if ([IO.File]::Exists($file)) {
        $sha = [Security.Cryptography.SHA256]::Create()
        try {
            $stream = [IO.File]::OpenRead($file)
            try { $hash = [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '') } finally { $stream.Dispose() }
            if ($hash -eq $asset.Sha256) { return $file }
        } catch { } finally { $sha.Dispose() }
    }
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
    if (-not $request.Forzar -and (Test-FailedUpdate $request.Fallida $text)) {
        return @{ Estado = 'Omitida'; Version = $text }
    }
    if (-not $request.Forzar -and (Test-SkippedVersion $text ([string]$request.Omitida))) { return @{ Estado = 'Omitida'; Version = $text } }
    $kind = Get-InstallKind $request.Exe
    return Get-VerifiedUpdate $release $text $kind $request
}

# Baja el archivo que le corresponde a esta instalación, solo si el autor firmó el Release y el archivo es el firmado.
function Get-VerifiedUpdate($release, [string]$text, $kind, $request) {
    $asset = Select-UpdateAsset $release $kind.Tipo
    if (-not $asset) { throw "La versión $text no tiene un archivo verificable para esta instalación." }
    $manifest = Get-ReleaseManifest $release $text
    if ([string]$manifest.Archivos[$asset.Nombre] -ne $asset.Sha256) { throw "El archivo de la versión $text no es el que firmó el autor; no lo instalo." }
    $file = Save-UpdateFile $asset $updateFolder
    Test-UpdateSignature $request.Exe $file
    return @{ Estado = 'Descargada'; Version = $text; Archivo = $file; Tipo = $kind.Tipo; Todos = $kind.Todos; Notas = [string]$release.body
        Sha256 = [string]$asset.Sha256; Mudar = [bool]($request.Mudar -and $kind.Tipo -eq 'Inno' -and $kind.Todos) }
}

# La versión publicada anterior a la actual, firmada. Las de antes de la 2.6.0 no tienen firma: a esas no se vuelve.
function Find-PreviousRelease($releases, [string]$current) {
    $now = [version]$current
    $candidates = foreach ($release in @($releases)) {
        if (-not $release -or $release.draft -or $release.prerelease -or [string]$release.tag_name -notmatch '^v(\d+\.\d+\.\d+)$') { continue }
        $version = [version]$Matches[1]
        if ($version -ge $now -or -not (Find-ReleaseAssetUrl $release 'firma.json') -or -not (Find-ReleaseAssetUrl $release 'firma.sig')) { continue }
        [pscustomobject]@{ Version = $version; Release = $release }
    }
    return @($candidates | Sort-Object Version -Descending | Select-Object -First 1)[0]
}

# Entrada: Exe, Version (la actual) y, para las pruebas, Releases. Prepara la versión anterior para instalarla.
function Find-Rollback($request) {
    $current = $null
    if (-not [version]::TryParse([string]$request.Version, [ref]$current)) { return @{ Estado = 'SinVersion' } }
    $kind = Get-InstallKind $request.Exe
    # Windows Installer no instala una versión más vieja encima de una nueva.
    if ($kind.Tipo -eq 'Msi') { return @{ Estado = 'NoMsi' } }
    $releases = if ($request.Releases) { $request.Releases } else { Get-ReleaseList }
    $previous = Find-PreviousRelease $releases ([string]$request.Version)
    if (-not $previous) { return @{ Estado = 'SinAnterior' } }
    $result = Get-VerifiedUpdate $previous.Release ([string]$previous.Version) $kind @{ Exe = $request.Exe }
    $result.Anterior = $true
    $result.Desde = [string]$request.Version
    return $result
}

# Un PowerShell aparte espera a que la app se cierre, instala, deja el resultado y la vuelve a abrir.
$updaterScript = @'
$ErrorActionPreference = 'Stop'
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
function Get-Setup([string]$hive) { Get-ItemProperty -LiteralPath "${hive}:\Software\Microsoft\Windows\CurrentVersion\Uninstall\__KEY__" -ErrorAction SilentlyContinue }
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
                $icon = if (@('NitroSweep PC Optimizer', 'Clean IA App' | Where-Object { [IO.File]::Exists((Join-Path ([Environment]::GetFolderPath('CommonDesktopDirectory')) "$_.lnk")) }).Count) { ' /TASKS=desktopicon' } else { '' }
                $process = Start-Process -FilePath __FILE__ -ArgumentList "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /NOCANCEL /CURRENTUSER$icon" -Wait -PassThru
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
                $policy = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -ErrorAction SilentlyContinue
                $silent = $policy.EnableLUA -eq 0 -or $policy.ConsentPromptBehaviorAdmin -eq 0
                $process = Invoke-Setup @{ FilePath = __FILE__; ArgumentList = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /NOCANCEL /ALLUSERS'; Verb = 'RunAs' } $(if ($silent) { 4 } else { 1 })
            } else {
                $process = Invoke-Setup @{ FilePath = __FILE__; ArgumentList = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /NOCANCEL /CURRENTUSER' } 4
            }
            if ($process -and $process.ExitCode -eq 5) { $result.Ocupado = $true; throw 'Windows tenía ocupado el programa.' }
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

function Start-UpdateInstall($update, [string]$exePath, [string]$reopenArgs, [int]$processId, [bool]$asked = $false) {
    if ([IO.File]::Exists($updateResultFile)) { [IO.File]::Delete($updateResultFile) }
    $script = Get-UpdaterScript $update $exePath $reopenArgs $processId
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($script))
    $shell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    Start-Process -FilePath $shell -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -EncodedCommand $encoded"
    Write-CleanupLog 'Actualización' "versión $($update.Version)" 0 "instalador $($update.Tipo) iniciado$(if ($asked) { ' a pedido' } else { ', sola' })"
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
