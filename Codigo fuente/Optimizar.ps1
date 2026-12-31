# Optimizar Windows: revisa ajustes con un efecto conocido, cambia solo lo que se pide y lo deja como estaba.
# Se carga después de Motor.ps1 y Aplicaciones.ps1. El piloto automático solo usa Invoke-AutoOptimize, si la persona lo activó.
#
# Regla para sumar un ajuste: tiene que hacer algo comprobable, decir qué se pierde y poder deshacerse. No entran trucos sin efecto o
# que empeoran (liberar RAM, limpiar el registro, sacar el archivo de paginación, Win32PrioritySeparation, la «reserva de ancho de
# banda»). Tampoco Start_TrackProgs ni la fecha de último acceso de NTFS: la app los necesita para saber qué no usás.
# Lo que baja la seguridad (Defender, actualizaciones, aislamiento del núcleo) está aparte, en Get-ModeCatalog: solo lo elige la
# persona, con su advertencia. El análisis nunca lo propone, y la protección contra alteraciones de Windows no se esquiva.

$tweaksFile = Join-Path $dataFolder 'optimizar.json'
$optimizerFile = Join-Path $dataFolder 'optimizador.json'
# Los ajustes «HKCU» se leen y escriben por el SID: así el proceso con permisos toca los de este usuario y no otros.
$tweakOwner = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$powerPlans = @{
    '381b4222-f694-41f0-9685-ff5bb260df2e' = 'Equilibrado'
    '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c' = 'Alto rendimiento'
    'a1841308-3541-4fab-bc81-f71556f20b4a' = 'Economizador'
    'e9a42b02-d5df-448d-aa00-03f14749eb61' = 'Máximo rendimiento'
}

# ---------------------------------------------------------------- Leer y escribir un valor

# También corre como administrador (ver Invoke-ElevatedRemoval): no depende de nada más que de sí misma.
# $item: Tipo (Registro, Plan, Tarea, Animaciones), Ruta, Valor, Clase, Dato y Borrar. Con Probar solo dice si está permitido.
function Set-TweakValue($item, [string]$owner) {
    switch ([string]$item.Tipo) {
        'Registro' {
            $cv = 'HKCU\Software\Microsoft\Windows\CurrentVersion'; $hp = 'HKLM\SOFTWARE\Policies\Microsoft'; $ccs = 'HKLM\SYSTEM\CurrentControlSet'
            $allowed = @{
                'HKCU\Software\Microsoft\GameBar' = 'AutoGameModeEnabled'
                "$cv\GameDVR" = 'HistoricalCaptureEnabled', 'AppCaptureEnabled'
                'HKCU\System\GameConfigStore' = 'GameDVR_Enabled'
                'HKCU\Software\Microsoft\DirectX\UserGpuPreferences' = 'DirectXUserGlobalSettings'
                'HKCU\Control Panel\Mouse' = 'MouseSpeed', 'MouseThreshold1', 'MouseThreshold2'
                'HKCU\Control Panel\Desktop' = 'MenuShowDelay', 'WaitToKillAppTimeout'
                "$cv\Themes\Personalize" = 'EnableTransparency'
                "$cv\ContentDeliveryManager" = 'SilentInstalledAppsEnabled', 'SystemPaneSuggestionsEnabled', 'SoftLandingEnabled', 'RotatingLockScreenOverlayEnabled', 'SubscribedContent-310093Enabled',
                    'SubscribedContent-338387Enabled', 'SubscribedContent-338388Enabled', 'SubscribedContent-338389Enabled', 'SubscribedContent-338393Enabled', 'SubscribedContent-353694Enabled', 'SubscribedContent-353696Enabled'
                "$cv\Explorer\Advanced" = 'ShowSyncProviderNotifications', 'Start_IrisRecommendations', 'TaskbarAnimations', 'ListviewShadow', 'ListviewAlphaSelect', 'HideFileExt'
                "$cv\Explorer\Serialize" = 'StartupDelayInMSec'
                "$cv\UserProfileEngagement" = 'ScoobeSystemSettingEnabled'
                "$cv\AdvertisingInfo" = 'Enabled'
                "$cv\Privacy" = 'TailoredExperiencesWithDiagnosticDataEnabled'
                "$cv\SearchSettings" = 'IsDynamicSearchBoxEnabled'
                "$cv\BackgroundAccessApplications" = 'GlobalUserDisabled'
                'HKCU\Software\Microsoft\Siuf\Rules' = 'NumberOfSIUFInPeriod'
                'HKCU\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32' = ''
                'HKCU\Software\Policies\Microsoft\Windows\Explorer' = 'DisableSearchBoxSuggestions'
                "$hp\Windows\AppPrivacy" = 'LetAppsRunInBackground'
                "$hp\Windows\DeliveryOptimization" = 'DODownloadMode'
                "$hp\Windows\DataCollection" = 'AllowTelemetry'
                "$hp\Windows\System" = 'PublishUserActivities', 'UploadUserActivities', 'EnableSmartScreen'
                "$hp\Windows\Windows Feeds" = 'EnableFeeds'
                "$hp\Windows\Windows Search" = 'AllowCortana'
                "$hp\Windows\WindowsAI" = 'DisableAIDataAnalysis'
                "$hp\Dsh" = 'AllowNewsAndInterests'
                "$hp\Edge" = 'StartupBoostEnabled', 'BackgroundModeEnabled'
                'HKLM\SOFTWARE\Policies\Google\Chrome' = 'BackgroundModeEnabled'
                'HKCU\Software\Microsoft\Windows NT\CurrentVersion\Winlogon' = 'RestartApps'
                "$cv\Explorer\AutoplayHandlers" = 'DisableAutoplay'
                "$hp\Windows\WindowsUpdate" = 'TargetReleaseVersion', 'TargetReleaseVersionInfo', 'ProductVersion', 'ExcludeWUDriversInQualityUpdate', 'SetDisableUXWUAccess'
                "$hp\Windows\WindowsUpdate\AU" = 'NoAutoUpdate', 'AUOptions'
                "$hp\Windows Defender" = 'PUAProtection'
                "$hp\Windows Defender\Real-Time Protection" = 'DisableRealtimeMonitoring', 'DisableBehaviorMonitoring', 'DisableIOAVProtection', 'DisableScriptScanning'
                'HKLM\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient' = 'EnableMulticast'
                'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer' = 'SmartScreenEnabled'
                'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' = 'EnableLUA', 'ConsentPromptBehaviorAdmin'
                'HKLM\SOFTWARE\Microsoft\Windows\Windows Error Reporting' = 'Disabled'
                "$ccs\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity" = 'Enabled'
                "$ccs\Control\Lsa" = 'RunAsPPL'
                "$ccs\Control\Terminal Server" = 'fDenyTSConnections'
                "$ccs\Control\Remote Assistance" = 'fAllowToGetHelp'
                "$ccs\Services\LanmanServer\Parameters" = 'SMB1'
                "$ccs\Services\SharedAccess\Parameters\FirewallPolicy\DomainProfile" = 'EnableFirewall'
                "$ccs\Services\SharedAccess\Parameters\FirewallPolicy\StandardProfile" = 'EnableFirewall'
                "$ccs\Services\SharedAccess\Parameters\FirewallPolicy\PublicProfile" = 'EnableFirewall'
                'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\Maintenance' = 'MaintenanceDisabled'
                'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' = 'SystemResponsiveness', 'NetworkThrottlingIndex'
                "$ccs\Control\GraphicsDrivers" = 'HwSchMode'
                "$ccs\Control\Session Manager\Power" = 'HiberbootEnabled'
                "$ccs\Control\Power\PowerThrottling" = 'PowerThrottlingOff'
                "$ccs\Control\FileSystem" = 'DisableDeleteNotification'
                "$ccs\Control\Session Manager\Memory Management" = 'PagingFiles', 'LargeSystemCache'
                "$ccs\Control" = 'SvcHostSplitThresholdInKB'
                "$ccs\Control\PriorityControl" = 'Win32PrioritySeparation'
            }
            # De los servicios, solo estos y solo su forma de arrancar.
            foreach ($service in 'SysMain', 'WSearch', 'DiagTrack', 'MapsBroker', 'Fax', 'RetailDemo', 'WMPNetworkSvc', 'XblAuthManager', 'XblGameSave', 'XboxNetApiSvc', 'Spooler', 'wuauserv') { $allowed["$ccs\Services\$service"] = 'Start' }
            if (-not $allowed.ContainsKey([string]$item.Ruta) -or @($allowed[[string]$item.Ruta]) -notcontains [string]$item.Valor) { throw 'Ajuste no permitido.' }
            $isService = $item.Ruta -like "$ccs\Services\*" -and $item.Valor -eq 'Start'
            # El servicio de Windows Update solo se vuelve a habilitar: apagarlo rompe la Microsoft Store.
            if ($item.Ruta -like '*\wuauserv' -and [string]$item.Dato -ne '3') { throw 'Arranque de servicio no permitido.' }
            if ($isService -and ($item.Borrar -or [string]$item.Dato -notmatch '^[234]$')) { throw 'Arranque de servicio no permitido.' }
            $paging = $item.Valor -eq 'PagingFiles'
            if ($paging -and ($item.Borrar -or $item.Clase -ne 'MultiString' -or [string]$item.Dato -notmatch '^((\?|[A-Za-z]):\\pagefile\.sys( \d{1,7} \d{1,7})?(\n(?!\z)|\z))*\z')) { throw 'Memoria virtual no permitida.' }
            if (-not $item.Borrar -and -not $paging -and [string]$item.Clase -notin 'DWord', 'String') { throw 'Ese ajuste tiene un formato que no conozco, así que no lo toqué.' }
            if ($item.Probar) { return }
            $sub = ([string]$item.Ruta).Substring(5)
            $hive = if ($item.Ruta -like 'HKLM\*') { [Microsoft.Win32.Registry]::LocalMachine } else { $sub = "$owner\$sub"; [Microsoft.Win32.Registry]::Users }
            if ($item.Borrar -and $sub -match '\\\{86ca1aa0[^\\]+\}\\InprocServer32$') {
                # Este ajuste vale con que exista la clave: para deshacerlo hay que quitarla.
                $hive.DeleteSubKeyTree(($sub -replace '\\InprocServer32$', ''), $false)
                return
            }
            # Un servicio que no está no se inventa.
            $key = if ($item.Borrar -or $isService) { $hive.OpenSubKey($sub, $true) } else { $hive.CreateSubKey($sub) }
            if (-not $key) { return }
            try {
                if ($item.Borrar) { $key.DeleteValue([string]$item.Valor, $false) }
                elseif ($paging) { $key.SetValue('PagingFiles', [string[]]@(([string]$item.Dato) -split "`n" | Where-Object { $_ }), 'MultiString') }
                elseif ($item.Clase -eq 'DWord') { $key.SetValue([string]$item.Valor, [int]$item.Dato, 'DWord') }
                else { $key.SetValue([string]$item.Valor, [string]$item.Dato, 'String') }
            } finally { $key.Dispose() }
        }
        'Plan' {
            $plan = [guid]::Empty
            if (-not [guid]::TryParse([string]$item.Dato, [ref]$plan)) { throw 'Plan de energía no permitido.' }
            if ($item.Probar) { return }
            # Por cmd, para que un aviso del programa no corte el script.
            & "$env:SystemRoot\System32\cmd.exe" /d /c "powercfg /setactive $plan >nul 2>&1"
            if ($LASTEXITCODE) { throw "Windows no dejó cambiar el plan de energía (código $LASTEXITCODE)." }
        }
        # Tope de velocidad del procesador de un plan, enchufada. En Ruta va el plan.
        'Tope' {
            $plan = [guid]::Empty
            if (-not [guid]::TryParse([string]$item.Ruta, [ref]$plan) -or [string]$item.Dato -notmatch '^([5-9]|[1-9]\d|100)$') { throw 'Tope de procesador no permitido.' }
            if ($item.Probar) { return }
            & "$env:SystemRoot\System32\cmd.exe" /d /c "powercfg /setacvalueindex $plan 54533251-82be-4824-96c1-47b60b740d00 bc5038f7-23e0-4960-96da-33abaf5935ec $([int]$item.Dato) >nul 2>&1"
            if ($LASTEXITCODE) { throw "Windows no dejó cambiar el tope del procesador (código $LASTEXITCODE)." }
            # Si es el plan en uso, recién vale al activarlo de nuevo.
            $active = (Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes' -ErrorAction SilentlyContinue).ActivePowerScheme
            if ([string]$active -eq "$plan") { & "$env:SystemRoot\System32\cmd.exe" /d /c "powercfg /setactive $plan >nul 2>&1" }
        }
        # El «Modo de energía» de Configuración: normal, eficiencia, intermedio o máximo rendimiento.
        'Energia' {
            if ([string]$item.Dato -notin '00000000-0000-0000-0000-000000000000', '961cc777-2547-4f9d-8174-7d86181b8a7a', '3af9b8d9-7c97-431d-ad78-34a8bfea439f', 'ded574b5-45a0-4f42-8737-46345c09c238') { throw 'Modo de energía no permitido.' }
            if ($item.Probar) { return }
            if (-not [GameBooster]::SetPowerMode([string]$item.Dato)) { throw 'Windows no dejó cambiar el modo de energía.' }
        }
        # Cuánto puede recibir Windows de una vez por internet.
        'Red' {
            if ([string]$item.Dato -notin 'disabled', 'highlyrestricted', 'restricted', 'normal', 'experimental') { throw 'Ajuste de red no permitido.' }
            if ($item.Probar) { return }
            & "$env:SystemRoot\System32\cmd.exe" /d /c "netsh int tcp set global autotuninglevel=$($item.Dato) >nul 2>&1"
            if ($LASTEXITCODE) { throw "Windows no dejó cambiar la red (código $LASTEXITCODE)." }
        }
        'Tarea' {
            if ("$($item.Ruta)$($item.Valor)" -notin '\Microsoft\Windows\Defrag\ScheduledDefrag', '\Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser') { throw 'Tarea no permitida.' }
            if ($item.Probar) { return }
            if ([string]$item.Dato -eq '1') { [void](Enable-ScheduledTask -TaskPath $item.Ruta -TaskName $item.Valor -ErrorAction Stop) }
            else { [void](Disable-ScheduledTask -TaskPath $item.Ruta -TaskName $item.Valor -ErrorAction Stop) }
        }
        'Animaciones' {
            if ([string]$item.Dato -notmatch '^[01],[01]$') { throw 'Valor no permitido.' }
            if ($item.Probar) { return }
            $parts = ([string]$item.Dato).Split(',')
            [WindowsEffects]::SetAnimations(($parts[0] -eq '1'), ($parts[1] -eq '1'))
        }
        default { throw 'Ajuste no permitido.' }
    }
}

# Cómo está ahora: Existe, Clase y Dato (siempre texto, para comparar igual lo leído y lo guardado).
# Estado de una tarea programada (1: deshabilitada), o nada si no existe. Get-ScheduledTask tarda 350 ms por cada una; esto, 5.
function Get-TaskState([string]$path, [string]$name) {
    try { $service = New-Object -ComObject Schedule.Service; $service.Connect() } catch {
        $task = Get-ScheduledTask -TaskPath $path -TaskName $name -ErrorAction SilentlyContinue
        if ($task) { return [int]$task.State }
        return
    }
    try { [int]$service.GetFolder($(if ($path -eq '\') { '\' } else { $path.TrimEnd('\') })).GetTask($name).State } catch { }
}

# Las tareas programadas que no son de Windows, con lo que abre cada una. Una carpeta por vez, sin entrar en la de Microsoft.
function Get-OwnTasks {
    try { $service = New-Object -ComObject Schedule.Service; $service.Connect(); $first = $service.GetFolder('\') } catch {
        foreach ($task in @(Get-ScheduledTask -ErrorAction Stop | Where-Object { $_.TaskPath -notlike '\Microsoft\*' })) { [pscustomobject]@{ TaskPath = [string]$task.TaskPath; TaskName = [string]$task.TaskName; State = [int]$task.State; Execute = [string]@($task.Actions)[0].Execute } }
        return
    }
    $pending = New-Object Collections.Generic.Stack[object]; $pending.Push($first)
    while ($pending.Count) {
        $folder = $pending.Pop(); $path = ([string]$folder.Path).TrimEnd('\') + '\'
        if ($path -like '\Microsoft\*') { continue }
        try { foreach ($child in $folder.GetFolders(0)) { $pending.Push($child) } } catch { }
        try { $tasks = @($folder.GetTasks(1)) } catch { continue }
        foreach ($task in $tasks) {
            $run = ''; try { $action = $task.Definition.Actions.Item(1); if ([int]$action.Type -eq 0) { $run = [string]$action.Path } } catch { }
            [pscustomobject]@{ TaskPath = $path; TaskName = [string]$task.Name; State = [int]$task.State; Execute = $run }
        }
    }
}

function Get-TweakValue($item) {
    $now = @{ Existe = $false; Clase = [string]$item.Clase; Dato = '' }
    switch ([string]$item.Tipo) {
        'Registro' {
            $sub = ([string]$item.Ruta).Substring(5)
            $hive = if ($item.Ruta -like 'HKLM\*') { [Microsoft.Win32.Registry]::LocalMachine } else { $sub = "$tweakOwner\$sub"; [Microsoft.Win32.Registry]::Users }
            $key = $hive.OpenSubKey($sub)
            if ($key) {
                try {
                    $value = $key.GetValue([string]$item.Valor, $null, 'DoNotExpandEnvironmentNames')
                    if ($null -ne $value) { $now = @{ Existe = $true; Clase = [string]$key.GetValueKind([string]$item.Valor); Dato = $(if ($value -is [string[]]) { $value -join "`n" } else { [string]$value }) } }
                } finally { $key.Dispose() }
            }
        }
        'Plan' {
            $active = (Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes' -ErrorAction SilentlyContinue).ActivePowerScheme
            if ($active) { $now = @{ Existe = $true; Clase = ''; Dato = ([string]$active).ToLower() } }
        }
        'Tope' {
            $limit = (Get-ItemProperty -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes\$($item.Ruta)\54533251-82be-4824-96c1-47b60b740d00\bc5038f7-23e0-4960-96da-33abaf5935ec" -ErrorAction SilentlyContinue).ACSettingIndex
            if ($null -ne $limit) { $now = @{ Existe = $true; Clase = ''; Dato = [string]$limit } }
        }
        'Energia' { $mode = [GameBooster]::PowerMode(); if ($mode) { $now = @{ Existe = $true; Clase = ''; Dato = $mode } } }
        'Red' {
            $level = (Get-CimInstance -Namespace root/StandardCimv2 -ClassName MSFT_NetTCPSetting -Filter "SettingName='Internet'" -ErrorAction SilentlyContinue).AutoTuningLevelLocal
            if ($null -ne $level -and [int]$level -le 4) { $now = @{ Existe = $true; Clase = ''; Dato = @('disabled', 'highlyrestricted', 'restricted', 'normal', 'experimental')[[int]$level] } }
        }
        'Tarea' {
            $state = Get-TaskState $item.Ruta $item.Valor
            if ($null -ne $state) { $now = @{ Existe = $true; Clase = ''; Dato = $(if ($state -eq 1) { '0' } else { '1' }) } }
        }
        'Animaciones' { $now = @{ Existe = $true; Clase = ''; Dato = [WindowsEffects]::GetAnimations() } }
    }
    return $now
}

function Test-TweakAdmin($item) { $item.Tipo -in 'Tarea', 'Red' -or $item.Ruta -like 'HKLM\*' -or $item.Ruta -like 'HKCU\Software\Policies\*' }
function Get-TweakKey($item) { "$($item.Tipo)|$($item.Ruta)|$($item.Valor)" }

# ---------------------------------------------------------------- Qué tiene esta PC

function Get-PcProfile {
    $disks = @(Get-FixedDrives)
    $system = $disks | Where-Object { $_.Letra -eq $systemRoot.Substring(0, 1) } | Select-Object -First 1
    $plans = @{}
    $schemes = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey('SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes')
    if ($schemes) {
        try {
            foreach ($id in $schemes.GetSubKeyNames()) {
                $scheme = $schemes.OpenSubKey($id)
                # Los «overlay» son modos internos de Windows, no planes que se puedan elegir.
                try { $name = [string]$scheme.GetValue('FriendlyName') } finally { $scheme.Dispose() }
                if ($name -notmatch 'Overlay') { $plans[$id.ToLower()] = if ($powerPlans[$id]) { $powerPlans[$id] } elseif ($name.StartsWith('@')) { ($name -split ',')[-1] } else { $name } }
            }
        } finally { $schemes.Dispose() }
    }
    $portable = $false
    try { $portable = [int](Get-CimInstance Win32_ComputerSystem -ErrorAction Stop).PCSystemType -eq 2 } catch { }
    $power = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' -ErrorAction SilentlyContinue
    $build = [Environment]::OSVersion.Version.Build
    try { $build = [int](Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop).CurrentBuildNumber } catch { }
    return @{
        Compilacion = $build; Ram = [GameBooster]::TotalMemory()
        Chrome = [bool]@('HKLM:', 'HKCU:' | Where-Object { Test-Path -LiteralPath "$_\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\chrome.exe" }).Count
        Discos = $disks; Portatil = $portable; Planes = $plans; Hibernacion = ($power -and [string]$power.HibernateEnabled -eq '1')
        SistemaEn = $(if ($system) { $system.Tipo } else { '' }); HaySsd = [bool]@($disks | Where-Object { $_.Tipo -eq 'SSD' }).Count
    }
}

# Unidades internas que Windows sabe optimizar, y cuándo lo hizo por última vez. Las USB quedan afuera.
function Get-FixedDrives {
    $kinds = @{}
    try { foreach ($disk in @(Get-StorageItem 'PhysicalDisk')) { $kinds[[string]$disk.DeviceId] = $disk } } catch { }
    $volumes = @{}
    foreach ($volume in @(try { Get-StorageItem 'Volume' | Where-Object { [int]$_.DriveLetter -and [int]$_.DriveType -eq 3 -and [string]$_.FileSystem -in 'NTFS', 'ReFS' } } catch { })) { $volumes[[string]$volume.DriveLetter] = $volume }
    foreach ($partition in @(Get-DrivePartitions | Sort-Object DriveLetter)) {
        $letter = [string]$partition.DriveLetter
        $disk = $kinds[[string]$partition.DiskNumber]
        if (-not $volumes[$letter] -or ($disk -and [int]$disk.BusType -eq 7)) { continue }
        [pscustomobject]@{ Letra = $letter; Nombre = [string]$volumes[$letter].FileSystemLabel; Tipo = $(if ($disk) { Get-DiskKind $disk } else { 'Disco' }); Bytes = [long]$volumes[$letter].Size
                           Libre = [long]$volumes[$letter].SizeRemaining; Salud = $(if ($disk) { [int]$disk.HealthStatus } else { 0 }); Volumen = [string]$volumes[$letter].UniqueId }
    }
}

# Lo que anotó Windows la última vez que optimizó una unidad: la fecha y cuánto quedó fragmentada. Se lee sin permiso.
function Read-DriveStatistics([string]$volume) {
    if ($volume -notmatch 'Volume\{[0-9a-fA-F-]+\}') { return }
    $saved = Get-ItemProperty -LiteralPath "HKLM:\SOFTWARE\Microsoft\Dfrg\Statistics\$($Matches[0])" -ErrorAction SilentlyContinue
    $raw = [byte[]]$saved.LastRunTime
    if (-not $raw -or $raw.Length -lt 16) { return }
    $n = @(0..7 | ForEach-Object { [BitConverter]::ToUInt16($raw, 2 * $_) })
    if ($n[0] -lt 2000) { return }
    try { @{ Ultima = New-Object DateTime($n[0], $n[1], $n[3], $n[4], $n[5], $n[6]); Fragmentado = $(if ([long]$saved.MovableFiles) { [int]$saved.LastRunPercentFragmentation } else { -1 }) } } catch { }
}

# Qué conviene hacer con una unidad: el consejo y por qué. Windows las revisa cada semana; si pasó un mes, no lo está haciendo.
function Get-DriveAdvice($drive, [DateTime]$now = (Get-Date)) {
    $ssd = $drive.Tipo -eq 'SSD'; $share = $drive.Libre / [Math]::Max(1.0, [double]$drive.Bytes); $days = if ($drive.Ultima) { ($now - $drive.Ultima).TotalDays } else { -1 }
    if ($drive.Salud -in 1, 2) { return 'Dejalo', 'El disco avisa que está fallando. Copiá tus archivos antes que nada.' }
    if (-not $ssd -and $share -lt 0.1) { return 'Liberar', 'Liberá lugar primero: sin espacio no se puede desfragmentar bien.' }
    if (-not $ssd -and $drive.Fragmentado -ge 10) { return 'Conviene', 'Conviene: los archivos están en pedazos y tardan más en abrir.' }
    if ($days -lt 0) { return 'Conviene', $(if ($ssd) { 'Conviene: Windows nunca le pasó TRIM.' } else { 'Conviene: Windows nunca lo optimizó.' }) }
    if ($days -gt 30) { return 'Conviene', $(if ($ssd) { 'Conviene: hace más de un mes que no recibe TRIM.' } else { 'Conviene: hace más de un mes que no se optimiza.' }) }
    if ($share -lt 0.1) { return 'Liberar', 'Al día, pero casi lleno: un SSD sin lugar escribe más lento.' }
    'Bien', 'Al día: no hace falta.'
}

function Get-DriveHealth($drives = $null) {
    foreach ($drive in @(if ($null -ne $drives) { $drives } else { Get-FixedDrives })) {
        $saved = Read-DriveStatistics $drive.Volumen
        $one = [pscustomobject]@{ Letra = $drive.Letra; Nombre = $drive.Nombre; Tipo = $drive.Tipo; Bytes = $drive.Bytes; Libre = $drive.Libre; Salud = $drive.Salud
                                  Ultima = $(if ($saved) { $saved.Ultima }); Fragmentado = $(if ($saved) { $saved.Fragmentado } else { -1 }); Consejo = ''; Texto = '' }
        $one.Consejo, $one.Texto = Get-DriveAdvice $one
        $one
    }
}

# ---------------------------------------------------------------- Los ajustes

function New-TweakValue([string]$path, [string]$name, $good, $default, [string]$kind = 'DWord') {
    @{ Tipo = 'Registro'; Ruta = $path; Valor = $name; Clase = $kind; Dato = [string]$good; Defecto = [string]$default }
}

# Cómo arranca un servicio: 2 automático, 3 a pedido, 4 apagado. Si el servicio no está, no cuenta.
function New-TweakService([string]$name) {
    (New-TweakValue "HKLM\SYSTEM\CurrentControlSet\Services\$name" 'Start' 4 4) + @{ SiExiste = $true }
}

# Cada ajuste: Sugerir es «Recomendado» (conviene a casi todos) u «Opcional» (a gusto de cada uno); Bien y Mal dicen cómo está ahora.
# Defecto es lo que hace Windows cuando el valor no existe. Sirve acepta otros valores buenos además de Dato.
function Get-TweakCatalog($pc) {
    $cv = 'HKCU\Software\Microsoft\Windows\CurrentVersion'
    $content = "$cv\ContentDeliveryManager"
    $policy = 'HKLM\SOFTWARE\Policies\Microsoft'
    $eleven = $pc.Compilacion -ge 22000
    @{ Id = 'modo-juego'; Grupo = 'Juegos'; Nombre = 'Modo Juego'; Sugerir = 'Recomendado'; Bien = 'Activado'; Mal = 'Apagado'; Reinicio = ''
       Que = 'Le da prioridad al juego y frena Windows Update mientras jugás.'; Costo = 'No perdés nada: solo actúa con un juego abierto.'
       Valores = @(New-TweakValue 'HKCU\Software\Microsoft\GameBar' 'AutoGameModeEnabled' 1 1) }
    @{ Id = 'grabacion'; Grupo = 'Juegos'; Nombre = 'Grabación en segundo plano'; Sugerir = 'Recomendado'; Bien = 'Apagada'; Mal = 'Encendida'; Reinicio = ''
       Que = 'Deja de grabar todo el tiempo lo que jugás: libera placa de video y disco.'; Costo = 'Perdés «Grabar lo que pasó» de la barra de juegos. Grabar a mano sigue andando.'
       Valores = @(New-TweakValue "$cv\GameDVR" 'HistoricalCaptureEnabled' 0 0) }
    # Si el valor no existe, el controlador no informa que la placa lo soporte: no se ofrece.
    @{ Id = 'gpu'; Grupo = 'Juegos'; Nombre = 'Programación de GPU por hardware'; Sugerir = 'Opcional'; Bien = 'Activada'; Mal = 'Apagada'; Reinicio = 'equipo'; SoloSiExiste = $true
       Que = 'La placa de video organiza su propio trabajo. Hace falta para generar cuadros con DLSS.'; Costo = 'La mejora suele ser chica, y algunas placas viejas andan peor.'
       Valores = @(New-TweakValue 'HKLM\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'HwSchMode' 2 1) }

    @{ Id = 'captura'; Grupo = 'Juegos'; Nombre = 'Capturas de la barra de juegos'; Sugerir = 'Opcional'; Bien = 'Apagadas'; Mal = 'Activadas'; Reinicio = 'sesion'
       Que = 'Apaga del todo el grabador de Xbox. Evita que se cargue con cada juego.'; Costo = 'No vas a poder grabar ni capturar con Windows + G. NVIDIA, AMD y OBS siguen andando.'
       Valores = @((New-TweakValue "$cv\GameDVR" 'AppCaptureEnabled' 0 1), (New-TweakValue 'HKCU\System\GameConfigStore' 'GameDVR_Enabled' 0 1)) }
    if ($eleven) {
        # Es una sola línea con varios ajustes: se cambia el que hace falta y el resto queda igual.
        $path = 'HKCU\Software\Microsoft\DirectX\UserGpuPreferences'
        $line = (Get-TweakValue @{ Tipo = 'Registro'; Ruta = $path; Valor = 'DirectXUserGlobalSettings' }).Dato
        $line = (@($line -split ';' | Where-Object { $_ -and $_ -notlike 'SwapEffectUpgradeEnable=*' }) + 'SwapEffectUpgradeEnable=1') -join ';'
        @{ Id = 'juegos-ventana'; Grupo = 'Juegos'; Nombre = 'Juegos en ventana optimizados'; Sugerir = 'Opcional'; Bien = 'Activado'; Mal = 'Apagado'; Reinicio = ''
           Que = 'Los juegos de DirectX 10 y 11 en ventana o sin bordes responden más rápido.'; Costo = 'Algún juego viejo puede mostrar fallas de imagen.'
           Valores = @((New-TweakValue $path 'DirectXUserGlobalSettings' "$line;" '' 'String') + @{ Sirve = { param($v) $v -match 'SwapEffectUpgradeEnable=1' } }) }
    }
    @{ Id = 'mouse'; Grupo = 'Juegos'; Nombre = 'Aceleración del mouse'; Sugerir = 'Opcional'; Bien = 'Apagada'; Mal = 'Activada'; Reinicio = 'sesion'
       Que = 'El puntero se mueve siempre lo mismo para el mismo movimiento de la mano. Ayuda a apuntar.'; Costo = 'Los primeros días se siente distinto. En una portátil con panel táctil no conviene.'
       Valores = @((New-TweakValue 'HKCU\Control Panel\Mouse' 'MouseSpeed' 0 1 'String'), (New-TweakValue 'HKCU\Control Panel\Mouse' 'MouseThreshold1' 0 6 'String'), (New-TweakValue 'HKCU\Control Panel\Mouse' 'MouseThreshold2' 0 10 'String')) }
    $path = 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'
    @{ Id = 'multimedia'; Grupo = 'Juegos'; Nombre = 'Reserva de procesador y red'; Sugerir = 'Opcional'; Bien = 'Reducida'; Mal = 'Normal'; Reinicio = 'equipo'
       Que = 'Windows guarda menos procesador para el fondo (10 % en vez de 20 %) y no frena la red con audio o video.'; Costo = 'La mejora casi no se nota. Con mucha red, el sonido puede cortarse.'
       Valores = @((New-TweakValue $path 'SystemResponsiveness' 10 20), (New-TweakValue $path 'NetworkThrottlingIndex' -1 10)) }

    $saver = 'a1841308-3541-4fab-bc81-f71556f20b4a'; $balanced = '381b4222-f694-41f0-9685-ff5bb260df2e'; $high = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'; $ultimate = 'e9a42b02-d5df-448d-aa00-03f14749eb61'
    $active = (Get-TweakValue @{ Tipo = 'Plan' }).Dato
    $planName = if ($pc.Planes[$active]) { $pc.Planes[$active] } else { 'Otro' }
    $target = if ($pc.Portatil -or $active -eq $saver) { $balanced } else { $high }
    if ($active -and $pc.Planes[$target]) {
        # En una portátil sobra el plan de máximo consumo; en una de escritorio, el que ahorra.
        $fine = if ($pc.Portatil) { $active -notin $saver, $high, $ultimate } else { $active -notin $saver, $balanced }
        @{ Id = 'plan'; Grupo = 'Energía'; Nombre = 'Plan de energía'; Bien = $planName; Mal = $planName; Reinicio = ''
           Sugerir = $(if ($active -eq $balanced) { 'Opcional' } else { 'Recomendado' })
           Que = $(if ($target -eq $high) { 'Pasa a Alto rendimiento: el procesador no baja tanto la velocidad cuando está tranquilo.' }
                   elseif ($active -eq $saver) { 'Pasa a Equilibrado: el Economizador le pone un techo a la velocidad.' }
                   else { 'Pasa a Equilibrado: rinde casi igual y la batería dura más.' })
           Costo = $(if ($target -eq $high) { 'Gasta más luz y calienta un poco más. La diferencia suele ser chica.' } elseif ($active -eq $saver) { 'Gasta algo más de energía.' } else { 'Puede tardar un instante más en tomar velocidad.' })
           Valores = @(@{ Tipo = 'Plan'; Ruta = ''; Valor = ''; Clase = ''; Dato = $(if ($fine) { $active } else { $target }); Defecto = '' }) }
    }
    # Sin hibernación no hay inicio rápido, diga lo que diga el ajuste.
    if ($pc.Hibernacion -and $pc.SistemaEn -in 'SSD', 'Disco rígido') {
        $path = 'HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Power'
        if ($pc.SistemaEn -eq 'SSD') {
            @{ Id = 'inicio-rapido'; Grupo = 'Energía'; Nombre = 'Inicio rápido'; Sugerir = 'Opcional'; Bien = 'Apagado'; Mal = 'Activado'; Reinicio = ''
               Que = 'Al apagar, Windows se cierra del todo. Evita que la compu arrastre problemas de un día para el otro.'; Costo = 'Prende unos segundos más lento; con tu SSD casi no se nota.'
               Valores = @(New-TweakValue $path 'HiberbootEnabled' 0 1) }
        } else {
            @{ Id = 'inicio-rapido'; Grupo = 'Energía'; Nombre = 'Inicio rápido'; Sugerir = 'Recomendado'; Bien = 'Activado'; Mal = 'Apagado'; Reinicio = ''
               Que = 'Windows está en un disco rígido: con esto la compu prende bastante más rápido.'; Costo = 'Al apagar no se cierra del todo. Si algo anda raro, usá Reiniciar.'
               Valores = @(New-TweakValue $path 'HiberbootEnabled' 1 1) }
        }
    }

    if (-not $pc.Portatil) {
        @{ Id = 'limite-energia'; Grupo = 'Energía'; Nombre = 'Freno de energía en segundo plano'; Sugerir = 'Opcional'; Bien = 'Apagado'; Mal = 'Activado'; Reinicio = 'equipo'
           Que = 'Windows deja de bajarle la velocidad a los programas que no estás mirando. Sirve para procesos largos, como generar imágenes.'; Costo = 'Gasta más energía y calienta más.'
           Valores = @(New-TweakValue 'HKLM\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling' 'PowerThrottlingOff' 1 0) }
    }

    @{ Id = 'animaciones'; Grupo = 'Fluidez'; Nombre = 'Animaciones de Windows'; Sugerir = 'Opcional'; Bien = 'Apagadas'; Mal = 'Activadas'; Reinicio = ''
       Que = 'Las ventanas y los menús aparecen de una, sin efectos.'; Costo = 'Se ve más seco. No acelera los programas: solo quita la espera.'
       Valores = @(@{ Tipo = 'Animaciones'; Ruta = ''; Valor = ''; Clase = ''; Dato = '0,0'; Defecto = '1,1' }) }
    @{ Id = 'transparencias'; Grupo = 'Fluidez'; Nombre = 'Transparencias'; Sugerir = 'Opcional'; Bien = 'Apagadas'; Mal = 'Activadas'; Reinicio = ''
       Que = 'Saca el efecto de vidrio de la barra de tareas y los menús. Ayuda en equipos con video integrado.'; Costo = 'Es solo estético. Con una placa de video buena no se nota.'
       Valores = @(New-TweakValue "$cv\Themes\Personalize" 'EnableTransparency' 0 1) }
    @{ Id = 'menus'; Grupo = 'Fluidez'; Nombre = 'Demora de los menús'; Sugerir = 'Opcional'; Bien = 'Corta'; Mal = 'Normal'; Reinicio = 'sesion'
       Que = 'Los submenús clásicos se abren casi al instante (0,1 segundos en lugar de 0,4).'; Costo = 'Pueden abrirse sin querer al pasar el mouse.'
       Valores = @((New-TweakValue 'HKCU\Control Panel\Desktop' 'MenuShowDelay' 100 400 'String') + @{ Sirve = { param($v) $n = 0; [int]::TryParse($v, [ref]$n) -and $n -le 150 } }) }

    @{ Id = 'efectos'; Grupo = 'Fluidez'; Nombre = 'Efectos visuales menores'; Sugerir = 'Opcional'; Bien = 'Apagados'; Mal = 'Activados'; Reinicio = 'sesion'
       Que = 'Saca las animaciones de la barra de tareas y las sombras de los íconos del escritorio.'; Costo = 'Es estético. En una PC moderna no cambia el rendimiento.'
       Valores = @(foreach ($name in 'TaskbarAnimations', 'ListviewShadow', 'ListviewAlphaSelect') { New-TweakValue "$cv\Explorer\Advanced" $name 0 1 }) }
    @{ Id = 'espera-inicio'; Grupo = 'Fluidez'; Nombre = 'Espera de los programas de arranque'; Sugerir = 'Opcional'; Bien = 'Sin espera'; Mal = 'Normal'; Reinicio = 'sesion'
       Que = 'Lo que se abre con Windows arranca enseguida, sin los segundos de espera.'; Costo = 'El escritorio puede tardar más en responder al prender. Mejor apagar en Arranque lo que sobra.'
       Valores = @(New-TweakValue "$cv\Explorer\Serialize" 'StartupDelayInMSec' 0 10000) }
    @{ Id = 'apagado'; Grupo = 'Fluidez'; Nombre = 'Espera al apagar'; Sugerir = 'Opcional'; Bien = 'Corta'; Mal = 'Normal'; Reinicio = 'sesion'
       Que = 'Al apagar, Windows espera 5 segundos y no 20 a los programas que no se cierran.'; Costo = 'Un programa lento puede no llegar a guardar. Guardá tu trabajo antes de apagar.'
       Valores = @((New-TweakValue 'HKCU\Control Panel\Desktop' 'WaitToKillAppTimeout' 5000 20000 'String') + @{ Sirve = { param($v) $n = 0; [int]::TryParse($v, [ref]$n) -and $n -le 5000 } }) }
    if ($eleven) {
        @{ Id = 'menu-clasico'; Grupo = 'Fluidez'; Nombre = 'Menú completo del botón derecho'; Sugerir = 'Opcional'; Bien = 'Activado'; Mal = 'Apagado'; Reinicio = 'sesion'
           Que = 'El menú de Windows 10: muestra todo de una, sin «Mostrar más opciones».'; Costo = 'Perdés el diseño nuevo del menú.'
           Valores = @(New-TweakValue 'HKCU\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32' '' '' 'no' 'String') }
    }

    $background = if ($eleven) { New-TweakValue "$policy\Windows\AppPrivacy" 'LetAppsRunInBackground' 2 0 } else { New-TweakValue "$cv\BackgroundAccessApplications" 'GlobalUserDisabled' 1 0 }
    @{ Id = 'apps-fondo'; Grupo = 'Segundo plano'; Nombre = 'Apps de la Store en segundo plano'; Sugerir = 'Opcional'; Bien = 'Apagadas'; Mal = 'Permitidas'; Reinicio = 'sesion'
       Que = 'Las apps de la Store no trabajan si no las abrís. Libera algo de memoria y batería.'; Costo = 'Correo, Alarmas, WhatsApp y otras no avisan con la ventana cerrada.'; Valores = @($background) }
    @{ Id = 'edge'; Grupo = 'Segundo plano'; Nombre = 'Edge siempre cargado'; Sugerir = 'Opcional'; Bien = 'Apagado'; Mal = 'Permitido'; Reinicio = 'sesion'
       Que = 'Edge no queda cargado en memoria cuando lo cerrás ni al prender la compu.'; Costo = 'Abre un poco más lento, y sus ajustes dicen «administrado por tu organización».'
       Valores = @((New-TweakValue "$policy\Edge" 'StartupBoostEnabled' 0 1), (New-TweakValue "$policy\Edge" 'BackgroundModeEnabled' 0 1)) }
    if ($pc.Chrome) {
        @{ Id = 'chrome'; Grupo = 'Segundo plano'; Nombre = 'Chrome abierto después de cerrarlo'; Sugerir = 'Opcional'; Bien = 'Apagado'; Mal = 'Permitido'; Reinicio = 'sesion'
           Que = 'Chrome se cierra de verdad al cerrar su ventana, y devuelve su memoria.'; Costo = 'Sus avisos llegan solo con Chrome abierto, y sus ajustes dicen «administrado por tu organización».'
           Valores = @(New-TweakValue 'HKLM\SOFTWARE\Policies\Google\Chrome' 'BackgroundModeEnabled' 0 1) }
    }
    @{ Id = 'reabrir-apps'; Grupo = 'Segundo plano'; Nombre = 'Reabrir las apps al volver a entrar'; Sugerir = 'Opcional'; Bien = 'Apagado'; Mal = 'Activado'; Reinicio = 'sesion'
       Que = 'Al prender la PC, Windows no vuelve a abrir solo lo que habías dejado abierto. Arranca con más memoria libre.'; Costo = 'Lo que tenías abierto al apagar lo abrís vos.'
       Valores = @(New-TweakValue 'HKCU\Software\Microsoft\Windows NT\CurrentVersion\Winlogon' 'RestartApps' 0 0) }
    $widgets = if ($eleven) { New-TweakValue "$policy\Dsh" 'AllowNewsAndInterests' 0 1 } else { New-TweakValue "$policy\Windows\Windows Feeds" 'EnableFeeds' 0 1 }
    @{ Id = 'widgets'; Grupo = 'Segundo plano'; Nombre = $(if ($eleven) { 'Widgets' } else { 'Noticias e intereses' }); Sugerir = 'Opcional'; Bien = 'Apagados'; Mal = 'Activados'; Reinicio = 'equipo'
       Que = 'Saca el panel de clima y noticias, que mantiene varios procesos abiertos.'; Costo = 'Perdés el clima en la barra de tareas.'; Valores = @($widgets) }
    @{ Id = 'entrega'; Grupo = 'Segundo plano'; Nombre = 'Compartir actualizaciones con otras PC'; Sugerir = 'Opcional'; Bien = 'Apagado'; Mal = 'Permitido'; Reinicio = ''
       Que = 'Tu conexión no se usa para mandarles actualizaciones a otros equipos.'; Costo = 'Con varias PC en casa, cada una baja lo suyo. Windows Update sigue igual.'
       Valores = @((New-TweakValue "$policy\Windows\DeliveryOptimization" 'DODownloadMode' 0 1) + @{ Sirve = { param($v) $v -in '0', '99' } }) }
    if ($pc.SistemaEn -eq 'SSD') {
        @{ Id = 'sysmain'; Grupo = 'Segundo plano'; Nombre = 'Precarga de programas (SysMain)'; Sugerir = 'Opcional'; Bien = 'Apagada'; Mal = 'Activada'; Reinicio = 'equipo'
           Que = 'Windows deja de adivinar qué vas a abrir. Con un SSD ahorra algo de disco y memoria.'; Costo = 'Los programas que más usás pueden abrir apenas más lento. Si no notás un problema, dejalo.'; Valores = @(New-TweakService 'SysMain') }
    }
    @{ Id = 'indice'; Grupo = 'Segundo plano'; Nombre = 'Índice de búsqueda'; Sugerir = 'Opcional'; Bien = 'Apagado'; Mal = 'Activado'; Reinicio = 'equipo'
       Que = 'Windows deja de leer tus archivos para anotarlos. Alivia los discos rígidos lentos.'; Costo = 'Buscar archivos pasa a ser mucho más lento, y la búsqueda de Outlook deja de andar bien.'; Valores = @(New-TweakService 'WSearch') }
    @{ Id = 'impresion'; Grupo = 'Segundo plano'; Nombre = 'Servicio de impresión'; Sugerir = 'Opcional'; Bien = 'Apagado'; Mal = 'Activado'; Reinicio = 'equipo'
       Que = 'Si no tenés impresora, es un servicio menos corriendo.'; Costo = 'No vas a poder imprimir, y «Guardar como PDF» de Windows tampoco anda.'; Valores = @(New-TweakService 'Spooler') }
    @{ Id = 'xbox'; Grupo = 'Segundo plano'; Nombre = 'Servicios de Xbox'; Sugerir = 'Opcional'; Bien = 'Apagados'; Mal = 'Activados'; Reinicio = 'equipo'
       Que = 'Apaga el inicio de sesión, las partidas guardadas y la red de Xbox.'; Costo = 'Deja de andar Game Pass y los juegos que usan tu cuenta de Xbox. Si no jugás a esos, no perdés nada.'
       Valores = @(foreach ($name in 'XblAuthManager', 'XblGameSave', 'XboxNetApiSvc') { New-TweakService $name }) }
    @{ Id = 'servicios'; Grupo = 'Segundo plano'; Nombre = 'Servicios que casi nadie usa'; Sugerir = 'Opcional'; Bien = 'Apagados'; Mal = 'Activados'; Reinicio = 'equipo'
       Que = 'Apaga mapas sin conexión, fax, modo de tienda y compartir música en red.'; Costo = 'Perdés esas funciones. El ahorro es mínimo: casi siempre están quietos.'
       Valores = @(foreach ($name in 'MapsBroker', 'Fax', 'RetailDemo', 'WMPNetworkSvc') { New-TweakService $name }) }

    # Con memoria de sobra, separados son más seguros: solo se ofrece donde el lugar falta.
    if ($pc.Ram -and $pc.Ram -le 8.5GB) {
        @{ Id = 'servicios-juntos'; Grupo = 'Segundo plano'; Nombre = 'Agrupar los servicios de Windows'; Sugerir = 'Opcional'; Bien = 'Agrupados'; Mal = 'Cada uno aparte'; Reinicio = 'equipo'
           Que = 'Windows abre un proceso por servicio, unos setenta. Juntos ocupan menos memoria, como en las PC con menos de 4 GB.'; Costo = 'Si uno falla, puede arrastrar a los de su grupo.'
           Valores = @((New-TweakValue 'HKLM\SYSTEM\CurrentControlSet\Control' 'SvcHostSplitThresholdInKB' 67108864 3670016) + @{ Sirve = { param($v) [long]$v -gt 9000000 } }) }
    }
    @{ Id = 'compatibilidad'; Grupo = 'Segundo plano'; Nombre = 'Revisión de compatibilidad'; Sugerir = 'Opcional'; Bien = 'Apagada'; Mal = 'Activada'; Reinicio = ''
       Que = 'Windows deja de revisar cada día todos tus programas. Esa tarea carga mucho el disco y el procesador en PC lentas.'; Costo = 'Windows Update puede tardar más en avisar si un programa no va con una versión nueva.'
       Valores = @(@{ Tipo = 'Tarea'; Ruta = '\Microsoft\Windows\Application Experience\'; Valor = 'Microsoft Compatibility Appraiser'; Clase = ''; Dato = '0'; Defecto = '1' }) }
    @{ Id = 'errores'; Grupo = 'Segundo plano'; Nombre = 'Informes de errores'; Sugerir = 'Opcional'; Bien = 'Apagados'; Mal = 'Activados'; Reinicio = ''
       Que = 'Cuando un programa falla, Windows no arma ni manda un informe.'; Costo = 'Microsoft no se entera de la falla, y cuesta más averiguar por qué se cerró algo.'
       Valores = @(New-TweakValue 'HKLM\SOFTWARE\Microsoft\Windows\Windows Error Reporting' 'Disabled' 1 0) }

    @{ Id = 'sugerencias'; Grupo = 'Menos ruido'; Nombre = 'Sugerencias y publicidad de Windows'; Sugerir = 'Recomendado'; Bien = 'Apagadas'; Mal = 'Activadas'; Reinicio = ''
       Que = 'Apaga los consejos, las apps recomendadas y los avisos de OneDrive y Microsoft 365 en Inicio, Configuración y el Explorador.'; Costo = 'No perdés ninguna función.'
       Valores = @(@(foreach ($name in 'SystemPaneSuggestionsEnabled', 'SoftLandingEnabled', 'SubscribedContent-310093Enabled', 'SubscribedContent-338388Enabled', 'SubscribedContent-338389Enabled',
                                  'SubscribedContent-338393Enabled', 'SubscribedContent-353694Enabled', 'SubscribedContent-353696Enabled') { New-TweakValue $content $name 0 1 }) +
                   (New-TweakValue "$cv\Explorer\Advanced" 'ShowSyncProviderNotifications' 0 1) + (New-TweakValue "$cv\UserProfileEngagement" 'ScoobeSystemSettingEnabled' 0 1)) }
    @{ Id = 'apps-solas'; Grupo = 'Menos ruido'; Nombre = 'Apps que se instalan solas'; Sugerir = 'Recomendado'; Bien = 'Apagado'; Mal = 'Permitido'; Reinicio = ''
       Que = 'Windows deja de instalar por su cuenta juegos y apps recomendadas.'; Costo = 'No perdés nada. Las que ya tenés quedan; se quitan desde Aplicaciones.'
       Valores = @(New-TweakValue $content 'SilentInstalledAppsEnabled' 0 1) }
    @{ Id = 'publicidad'; Grupo = 'Menos ruido'; Nombre = 'Identificador de publicidad'; Sugerir = 'Recomendado'; Bien = 'Apagado'; Mal = 'Activado'; Reinicio = ''
       Que = 'Las apps no pueden usar tu identificador para mostrarte anuncios según lo que hacés.'; Costo = 'Vas a ver la misma cantidad de anuncios, pero menos a tu medida.'
       Valores = @(New-TweakValue "$cv\AdvertisingInfo" 'Enabled' 0 1) }
    @{ Id = 'buscador'; Grupo = 'Menos ruido'; Nombre = 'Resultados web en el buscador'; Sugerir = 'Opcional'; Bien = 'Apagados'; Mal = 'Activados'; Reinicio = 'sesion'
       Que = 'El buscador de Inicio muestra solo lo de tu PC, sin Bing.'; Costo = 'El Explorador tampoco te sugiere tus búsquedas anteriores.'
       Valores = @(New-TweakValue 'HKCU\Software\Policies\Microsoft\Windows\Explorer' 'DisableSearchBoxSuggestions' 1 0) }

    @{ Id = 'bloqueo'; Grupo = 'Menos ruido'; Nombre = 'Consejos en la pantalla de bloqueo'; Sugerir = 'Opcional'; Bien = 'Apagados'; Mal = 'Activados'; Reinicio = ''
       Que = 'La pantalla de bloqueo queda sin consejos ni curiosidades.'; Costo = 'Con «Contenido destacado» no vas a ver de dónde es cada foto.'
       Valores = @((New-TweakValue $content 'RotatingLockScreenOverlayEnabled' 0 1), (New-TweakValue $content 'SubscribedContent-338387Enabled' 0 1)) }
    if ($eleven) {
        @{ Id = 'recomendados'; Grupo = 'Menos ruido'; Nombre = 'Recomendaciones del menú Inicio'; Sugerir = 'Recomendado'; Bien = 'Apagadas'; Mal = 'Activadas'; Reinicio = ''
           Que = 'Inicio deja de mostrar apps y sitios promocionados.'; Costo = 'No perdés nada: tus archivos recientes siguen ahí.'; Valores = @(New-TweakValue "$cv\Explorer\Advanced" 'Start_IrisRecommendations' 0 1) }
    }
    @{ Id = 'destacados'; Grupo = 'Menos ruido'; Nombre = 'Novedades en el buscador'; Sugerir = 'Opcional'; Bien = 'Apagadas'; Mal = 'Activadas'; Reinicio = ''
       Que = 'Saca los dibujos y las efemérides del cuadro de búsqueda.'; Costo = 'Es solo decoración.'; Valores = @(New-TweakValue "$cv\SearchSettings" 'IsDynamicSearchBoxEnabled' 0 1) }
    @{ Id = 'opinion'; Grupo = 'Menos ruido'; Nombre = 'Encuestas de Windows'; Sugerir = 'Opcional'; Bien = 'Apagadas'; Mal = 'Activadas'; Reinicio = ''
       Que = 'Windows deja de pedirte opiniones.'; Costo = 'Podés seguir opinando desde el Centro de opiniones.'; Valores = @(New-TweakValue 'HKCU\Software\Microsoft\Siuf\Rules' 'NumberOfSIUFInPeriod' 0 1) }

    @{ Id = 'telemetria'; Grupo = 'Privacidad'; Nombre = 'Datos de diagnóstico'; Sugerir = 'Opcional'; Bien = 'Al mínimo'; Mal = 'Activados'; Reinicio = 'equipo'
       Que = 'Manda a Microsoft solo lo obligatorio y apaga el servicio que lo junta.'; Costo = 'Si usás Windows Insider, dejalo como está: puede dejar de recibir versiones.'
       Valores = @(((New-TweakValue "$policy\Windows\DataCollection" 'AllowTelemetry' 1 3) + @{ Sirve = { param($v) $v -in '0', '1' } }), (New-TweakService 'DiagTrack')) }
    @{ Id = 'a-medida'; Grupo = 'Privacidad'; Nombre = 'Experiencias personalizadas'; Sugerir = 'Opcional'; Bien = 'Apagadas'; Mal = 'Activadas'; Reinicio = ''
       Que = 'Microsoft no usa tus datos de diagnóstico para mostrarte consejos y ofertas.'; Costo = 'No perdés ninguna función.'; Valores = @(New-TweakValue "$cv\Privacy" 'TailoredExperiencesWithDiagnosticDataEnabled' 0 1) }
    @{ Id = 'actividad'; Grupo = 'Privacidad'; Nombre = 'Historial de actividad'; Sugerir = 'Opcional'; Bien = 'Apagado'; Mal = 'Activado'; Reinicio = 'sesion'
       Que = 'Windows no guarda ni sube qué archivos y programas abrís.'; Costo = 'Perdés retomar en otra PC lo que dejaste abierto.'
       Valores = @((New-TweakValue "$policy\Windows\System" 'PublishUserActivities' 0 1), (New-TweakValue "$policy\Windows\System" 'UploadUserActivities' 0 1)) }
    if ($pc.Compilacion -ge 26100) {
        @{ Id = 'recall'; Grupo = 'Privacidad'; Nombre = 'Capturas de Recall'; Sugerir = 'Opcional'; Bien = 'Bloqueadas'; Mal = 'Permitidas'; Reinicio = 'equipo'
           Que = 'Windows no puede sacar fotos de tu pantalla para buscarlas después. Solo existe en las PC Copilot+.'; Costo = 'No vas a poder usar Recall.'; Valores = @(New-TweakValue "$policy\Windows\WindowsAI" 'DisableAIDataAnalysis' 1 0) }
    }
    if (-not $eleven) {
        @{ Id = 'cortana'; Grupo = 'Privacidad'; Nombre = 'Cortana'; Sugerir = 'Opcional'; Bien = 'Apagada'; Mal = 'Activada'; Reinicio = 'equipo'
           Que = 'Cortana no corre ni escucha en segundo plano.'; Costo = 'Microsoft ya la retiró: buscar sigue andando igual.'; Valores = @(New-TweakValue "$policy\Windows\Windows Search" 'AllowCortana' 0 1) }
    }

    $fire = 'HKLM\SYSTEM\CurrentControlSet\Services\SharedAccess\Parameters\FirewallPolicy'
    @{ Id = 'firewall'; Grupo = 'Seguridad'; Nombre = 'Firewall de Windows'; Sugerir = 'Recomendado'; Bien = 'Activado'; Mal = 'Apagado'; Reinicio = 'equipo'
       Que = 'Frena las conexiones que nadie pidió, en redes de casa, del trabajo y públicas.'; Costo = 'Algún programa puede pedirte permiso la primera vez. Si usás el firewall de otro antivirus, no hace falta.'
       Valores = @(foreach ($name in 'DomainProfile', 'StandardProfile', 'PublicProfile') { New-TweakValue "$fire\$name" 'EnableFirewall' 1 1 }) }
    $path = 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
    @{ Id = 'uac'; Grupo = 'Seguridad'; Nombre = 'Pedido de permiso (UAC)'; Sugerir = 'Opcional'; Bien = 'Activado'; Mal = 'Apagado'; Reinicio = 'equipo'
       Que = 'Ningún programa puede cambiar Windows sin que vos digas que sí.'; Costo = 'Vas a ver el cartel de permiso cuando un programa lo necesite.'
       Valores = @((New-TweakValue $path 'EnableLUA' 1 1), ((New-TweakValue $path 'ConsentPromptBehaviorAdmin' 5 5) + @{ Sirve = { param($v) $v -in '1', '2', '3', '4' } })) }
    @{ Id = 'smartscreen'; Grupo = 'Seguridad'; Nombre = 'SmartScreen'; Sugerir = 'Recomendado'; Bien = 'Activado'; Mal = 'Apagado'; Reinicio = 'sesion'
       Que = 'Te avisa antes de abrir un programa bajado de internet que nadie conoce.'; Costo = 'A veces desconfía de programas chicos que son buenos: tocás «Más información» y seguís.'
       Valores = @((New-TweakValue "$policy\Windows\System" 'EnableSmartScreen' 1 1),
                   ((New-TweakValue 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer' 'SmartScreenEnabled' 'Warn' 'Warn' 'String') + @{ Sirve = { param($v) $v -ne 'Off' } })) }
    @{ Id = 'smb1'; Grupo = 'Seguridad'; Nombre = 'Red antigua (SMB 1)'; Sugerir = 'Recomendado'; Bien = 'Apagada'; Mal = 'Activada'; Reinicio = 'equipo'
       Que = 'Apaga la forma vieja de compartir archivos, la que usó el virus WannaCry.'; Costo = 'Un disco de red o una impresora de hace más de diez años puede dejar de ver esta PC.'
       Valores = @(New-TweakValue 'HKLM\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters' 'SMB1' 0 0) }
    @{ Id = 'pua'; Grupo = 'Seguridad'; Nombre = 'Bloquear programas molestos'; Sugerir = 'Opcional'; Bien = 'Activado'; Mal = 'Sin definir'; Reinicio = ''
       Que = 'Defender frena también los programas que traen publicidad o instalan otros sin avisar.'; Costo = 'Puede frenar algún descargador o activador. Solo sirve con Defender encendido.'
       Valores = @(New-TweakValue "$policy\Windows Defender" 'PUAProtection' 1 0) }
    @{ Id = 'reproduccion'; Grupo = 'Seguridad'; Nombre = 'Reproducción automática'; Sugerir = 'Opcional'; Bien = 'Apagada'; Mal = 'Activada'; Reinicio = ''
       Que = 'Al enchufar un pendrive no se abre nada solo.'; Costo = 'Lo abrís vos desde el Explorador.'; Valores = @(New-TweakValue "$cv\Explorer\AutoplayHandlers" 'DisableAutoplay' 1 0) }
    @{ Id = 'extensiones'; Grupo = 'Seguridad'; Nombre = 'Ver la extensión de los archivos'; Sugerir = 'Opcional'; Bien = 'Activado'; Mal = 'Apagado'; Reinicio = 'sesion'
       Que = 'Se nota cuando «factura.pdf.exe» es en realidad un programa.'; Costo = 'Los nombres se ven más largos. Al renombrar, cuidá de no borrar la extensión.'; Valores = @(New-TweakValue "$cv\Explorer\Advanced" 'HideFileExt' 0 1) }
    @{ Id = 'escritorio-remoto'; Grupo = 'Seguridad'; Nombre = 'Escritorio remoto'; Sugerir = 'Opcional'; Bien = 'Apagado'; Mal = 'Permitido'; Reinicio = ''
       Que = 'Nadie puede entrar a esta PC desde otra con el Escritorio remoto de Windows.'; Costo = 'Si entrás desde el trabajo o el celular, dejalo. AnyDesk y TeamViewer no dependen de esto.'
       Valores = @(New-TweakValue 'HKLM\SYSTEM\CurrentControlSet\Control\Terminal Server' 'fDenyTSConnections' 1 1) }
    @{ Id = 'asistencia'; Grupo = 'Seguridad'; Nombre = 'Asistencia remota'; Sugerir = 'Opcional'; Bien = 'Apagada'; Mal = 'Permitida'; Reinicio = ''
       Que = 'Apaga la ayuda a distancia vieja de Windows, que casi nadie usa.'; Costo = 'No vas a poder invitar a alguien con esa herramienta. «Asistencia rápida» sigue andando.'
       Valores = @(New-TweakValue 'HKLM\SYSTEM\CurrentControlSet\Control\Remote Assistance' 'fAllowToGetHelp' 0 1) }
    @{ Id = 'llmnr'; Grupo = 'Seguridad'; Nombre = 'Búsqueda de nombres en la red'; Sugerir = 'Opcional'; Bien = 'Apagada'; Mal = 'Activada'; Reinicio = 'equipo'
       Que = 'Evita que otro equipo de la misma red se haga pasar por uno conocido. Sirve en wifi públicas.'; Costo = 'En una red vieja, alguna PC puede no aparecer por su nombre.'
       Valores = @(New-TweakValue 'HKLM\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient' 'EnableMulticast' 0 1) }
    # 2 es la variante sin candado en el firmware: con 1 no se podría deshacer.
    if ($pc.Compilacion -ge 22621) {
        @{ Id = 'lsa'; Grupo = 'Seguridad'; Nombre = 'Proteger las contraseñas guardadas'; Sugerir = 'Opcional'; Bien = 'Activado'; Mal = 'Sin definir'; Reinicio = 'equipo'
           Que = 'Otros programas no pueden leer de la memoria las claves de tu sesión.'; Costo = 'Algún lector de tarjetas o programa de acceso viejo puede dejar de andar.'
           Valores = @((New-TweakValue 'HKLM\SYSTEM\CurrentControlSet\Control\Lsa' 'RunAsPPL' 2 0) + @{ Sirve = { param($v) $v -eq '1' } }) }
    }

    @{ Id = 'mantenimiento'; Grupo = 'Discos'; Nombre = 'Mantenimiento automático'; Sugerir = 'Recomendado'; Bien = 'Activado'; Mal = 'Apagado'; Reinicio = ''
       Que = 'Windows vuelve a optimizar los discos solo: TRIM en los SSD y desfragmentar en los rígidos.'; Costo = 'Trabaja unos minutos por día, cuando no estás usando la compu.'
       Valores = @((New-TweakValue 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\Maintenance' 'MaintenanceDisabled' 0 0),
                   @{ Tipo = 'Tarea'; Ruta = '\Microsoft\Windows\Defrag\'; Valor = 'ScheduledDefrag'; Clase = ''; Dato = '1'; Defecto = '1' }) }
    if ($pc.HaySsd) {
        @{ Id = 'trim'; Grupo = 'Discos'; Nombre = 'TRIM en los SSD'; Sugerir = 'Recomendado'; Bien = 'Activado'; Mal = 'Apagado'; Reinicio = 'equipo'
           Que = 'Windows le avisa al SSD qué espacio quedó libre. Sin eso se vuelve lento y se gasta antes.'; Costo = 'Lo borrado es más difícil de recuperar con programas especiales.'
           Valores = @(New-TweakValue 'HKLM\SYSTEM\CurrentControlSet\Control\FileSystem' 'DisableDeleteNotification' 0 0) }
    }

    # Lo que dejan otros optimizadores o un truco viejo y frena la PC. Solo aparecen si están mal, y vuelven a como viene Windows.
    $path = 'HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management'
    @{ Id = 'memoria-virtual'; Grupo = 'Reparar'; Nombre = 'Memoria virtual'; Sugerir = 'Recomendado'; Bien = 'La maneja Windows'; Mal = 'Apagada'; Reinicio = 'equipo'; SoloSiMal = $true
       Que = 'Alguien la apagó. Sin ella, los juegos y programas grandes se cierran solos cuando falta memoria.'; Costo = 'Windows vuelve a ocupar unos GB del disco.'
       Valores = @((New-TweakValue $path 'PagingFiles' '?:\pagefile.sys' '?:\pagefile.sys' 'MultiString') + @{ Sirve = { param($v) [bool]([string]$v).Trim() } }) }
    @{ Id = 'cache-servidor'; Grupo = 'Reparar'; Nombre = 'Memoria repartida como en un servidor'; Sugerir = 'Recomendado'; Bien = 'Normal'; Mal = 'De servidor'; Reinicio = 'equipo'; SoloSiMal = $true
       Que = 'Windows guarda memoria para archivos y se la saca a tus programas. Vuelve a lo normal.'; Costo = 'No perdés nada: ese modo es para servidores.'
       Valores = @(New-TweakValue $path 'LargeSystemCache' 0 0) }
    # Los dos primeros bits: cuánta ventaja lleva el programa que estás usando. Los de 16 y 32: turnos largos (servidor) o cortos.
    @{ Id = 'turnos'; Grupo = 'Reparar'; Nombre = 'Reparto del procesador'; Sugerir = 'Recomendado'; Bien = 'Normal'; Mal = 'Cambiado'; Reinicio = ''; SoloSiMal = $true
       Que = 'El programa que estás usando no tiene ventaja sobre los de fondo. Vuelve a tenerla.'; Costo = 'No perdés nada: es como viene Windows.'
       Valores = @((New-TweakValue 'HKLM\SYSTEM\CurrentControlSet\Control\PriorityControl' 'Win32PrioritySeparation' 2 2) + @{ Sirve = { param($v) $n = [int]$v; ($n -band 3) -ne 0 -and ($n -band 48) -ne 16 } }) }
    @{ Id = 'red-ventana'; Grupo = 'Reparar'; Nombre = 'Velocidad de descarga'; Sugerir = 'Recomendado'; Bien = 'Normal'; Mal = 'Limitada'; Reinicio = ''; SoloSiMal = $true
       Que = 'Windows tiene un límite que frena las descargas en conexiones rápidas. Lo saca.'; Costo = 'Con un módem muy viejo puede haber cortes. Se deshace desde acá.'
       Valores = @(@{ Tipo = 'Red'; Ruta = ''; Valor = 'autotuninglevel'; Clase = ''; Dato = 'normal'; Defecto = 'normal'; Sirve = { param($v) $v -eq 'experimental' } }) }
    # En una portátil puede estar así a propósito, para que la batería dure.
    if (-not $pc.Portatil) {
        @{ Id = 'modo-energia'; Grupo = 'Reparar'; Nombre = 'Modo de energía'; Sugerir = 'Recomendado'; Bien = 'Sin freno'; Mal = 'Ahorro'; Reinicio = ''; SoloSiMal = $true
           Que = 'Windows está en «Mejor eficiencia energética»: el procesador tarda más en tomar velocidad. Vuelve al modo equilibrado.'; Costo = 'Gasta algo más de luz.'
           Valores = @(@{ Tipo = 'Energia'; Ruta = ''; Valor = 'modo'; Clase = ''; Dato = '00000000-0000-0000-0000-000000000000'; Defecto = '00000000-0000-0000-0000-000000000000'; Sirve = { param($v) $v -ne '961cc777-2547-4f9d-8174-7d86181b8a7a' } }) }
    }
    if ($active) {
        @{ Id = 'tope-procesador'; Grupo = 'Reparar'; Nombre = 'Tope del procesador'; Sugerir = $(if ($pc.Portatil) { 'Opcional' } else { 'Recomendado' }); Bien = 'Sin tope'; Mal = 'Con tope'; Reinicio = ''; SoloSiMal = $true
           Que = 'Tu plan de energía no deja que el procesador llegue a toda su velocidad. Le saca el tope.'; Costo = 'Calienta y gasta más. Si lo pusiste para que no caliente, dejalo.'
           Valores = @(@{ Tipo = 'Tope'; Ruta = $active; Valor = 'maximo'; Clase = ''; Dato = '100'; Defecto = '100' }) }
    }
}

function Test-TweakValue($value, $now) {
    $current = if ($now.Existe) { $now.Dato } else { [string]$value.Defecto }
    if ($current -eq [string]$value.Dato) { return $true }
    return [bool]($value.Sirve -and (& $value.Sirve $current))
}

# ---------------------------------------------------------------- Lo que cambió la app

function Get-TweakChanges { @((Read-Json $tweaksFile @{}).Cambios | Where-Object { $_ -and $_.Id }) }
function Save-TweakChanges($changes) { Write-Json $tweaksFile @{ Cambios = @($changes | Where-Object { @($_.Valores).Count }) } }

# ¿Sigue como lo dejó la app? Si lo cambiaste vos después, manda lo tuyo.
function Test-TweakKept($entry) {
    $now = Get-TweakValue $entry
    if ($entry.Quitado) { return -not $now.Existe }
    return $now.Existe -and $now.Dato -eq [string]$entry.Despues
}

# Con el inicio rápido, apagar no cuenta: Windows sigue siendo el mismo hasta que se reinicia.
function Get-BootTime { try { (Get-CimInstance -Query 'SELECT LastBootUpTime FROM Win32_OperatingSystem' -ErrorAction Stop).LastBootUpTime } catch { Get-Date } }

# Estado de cada ajuste. Los que no se aplican a esta PC no aparecen.
# Con $only revisa solo esos ajustes: leer todos para quedarse con unos pocos cuesta varias veces más.
function Get-Tweaks($pc = $null, $only = $null) {
    if (-not $pc) { $pc = Get-PcProfile }
    $changes = @(Get-TweakChanges); $boot = $null
    foreach ($tweak in @(Get-TweakCatalog $pc)) {
        if ($null -ne $only -and $tweak.Id -notin $only) { continue }
        $pending = New-Object Collections.Generic.List[object]
        $exists = $false; $absent = 0
        foreach ($value in @($tweak.Valores)) {
            $now = Get-TweakValue $value
            if ($now.Existe) { $exists = $true }
            if (($value.Tipo -eq 'Tarea' -or $value.SiExiste) -and -not $now.Existe) { $absent++; continue }
            if (-not (Test-TweakValue $value $now)) { $pending.Add($value) }
        }
        if (($tweak.SoloSiExiste -and -not $exists) -or $absent -eq @($tweak.Valores).Count) { continue }
        $change = @($changes | Where-Object { $_.Id -eq $tweak.Id })[0]
        $kept = @(if ($change) { $change.Valores | Where-Object { Test-TweakKept $_ } })
        # Los frenos ocultos son para arreglar: si Windows está como viene, no hay nada que mostrar.
        if ($tweak.SoloSiMal -and -not $pending.Count -and -not $kept.Count) { continue }
        $state = $(if ($pending.Count) { $tweak.Mal } else { $tweak.Bien })
        if ($pending.Count -and $pending.Count -lt @($tweak.Valores).Count -and $tweak.Id -eq 'sugerencias') { $state = "Falta$(if ($pending.Count -gt 1) { 'n' }) $($pending.Count)" }
        # Ya está escrito, pero Windows lo lee recién al prender.
        $restart = $false
        if ($kept.Count -and -not $pending.Count -and $tweak.Reinicio -eq 'equipo') {
            if (-not $boot) { $boot = Get-BootTime }
            try { $restart = [DateTime]::Parse($change.Fecha) -gt $boot } catch { }
            if ($restart) { $state = 'Falta reiniciar' }
        }
        [pscustomobject]@{
            Id = $tweak.Id; Grupo = $tweak.Grupo; Nombre = $tweak.Nombre; Ahora = $state; FaltaReiniciar = $restart
            Estado = $(if ($pending.Count) { $tweak.Sugerir } else { 'Bien' }); Que = $tweak.Que; Costo = $tweak.Costo; Reinicio = $tweak.Reinicio
            Admin = [bool]@($pending | Where-Object { Test-TweakAdmin $_ }).Count
            AdminDeshacer = [bool]@($kept | Where-Object { Test-TweakAdmin $_ }).Count
            Pendientes = $pending.ToArray(); Cambiado = [bool]$kept.Count; Desde = $(if ($kept.Count) { [string]$change.Fecha } else { $null })
        }
    }
}

# Con varios cambios juntos que piden permiso, antes va un punto de restauración de Windows.
function Get-PointName([int]$count) {
    if ($count -ge 2 -and (Get-Settings).PuntoRestauracion) { 'NitroSweep: antes de los cambios' } else { '' }
}

# Escribe la lista y devuelve por qué falló cada uno (vacío si salió bien). Un solo pedido de permiso para todo lo que lo necesita.
function Write-TweakValues($items, [string]$point = '') {
    $errors = @{}
    $admin = New-Object Collections.Generic.List[object]
    foreach ($item in $items) {
        if (Test-TweakAdmin $item) { $admin.Add($item); continue }
        try { Set-TweakValue $item $tweakOwner } catch { $errors[(Get-TweakKey $item)] = $_.Exception.Message }
    }
    if ($admin.Count) {
        $index = 0
        $list = @(foreach ($item in $admin) { @{ Indice = $index++; Tipo = $item.Tipo; Ruta = $item.Ruta; Valor = $item.Valor; Clase = $item.Clase; Dato = [string]$item.Dato; Borrar = [bool]$item.Borrar } })
        $answers = $null
        try { $answers = @(Invoke-ElevatedRemoval $list 'Set-TweakValue' 'desinstalar' $point) } catch { }
        for ($i = 0; $i -lt $admin.Count; $i++) {
            $answer = @($answers | Where-Object { $_ -and [int]$_.Indice -eq $i })[0]
            if (-not $answer) { $errors[(Get-TweakKey $admin[$i])] = 'hacía falta el permiso de Windows' }
            elseif ($answer.Error) { $errors[(Get-TweakKey $admin[$i])] = [string]$answer.Error }
        }
    }
    try { [WindowsEffects]::Announce() } catch { }
    return $errors
}

# Aplica los elegidos. Antes de tocar nada guarda cómo estaba cada valor; después lee de nuevo y solo cuenta lo que cambió de verdad.
function Invoke-Tweaks([string[]]$ids, $progress) {
    $chosen = @(Get-Tweaks $null @($ids) | Where-Object { $_.Id -in $ids -and @($_.Pendientes).Count })
    if (-not $chosen.Count) { return @() }
    if ($progress) { $progress.Texto = if (@($chosen | Where-Object Admin).Count) { 'Esperando el permiso de Windows…' } else { 'Cambiando los ajustes…' } }
    $changes = New-Object Collections.Generic.List[object]
    foreach ($change in @(Get-TweakChanges)) { $changes.Add($change) }
    $items = New-Object Collections.Generic.List[object]
    $results = @{}
    foreach ($tweak in $chosen) {
        $old = @($changes | Where-Object { $_.Id -eq $tweak.Id })[0]
        $keys = @($tweak.Pendientes | ForEach-Object { Get-TweakKey $_ })
        $values = @(if ($old) { $old.Valores | Where-Object { (Get-TweakKey $_) -notin $keys -and (Test-TweakKept $_) } })
        foreach ($value in @($tweak.Pendientes)) {
            $before = Get-TweakValue $value
            if ($value.Tipo -eq 'Registro' -and $before.Existe -and $before.Clase -notin 'DWord', 'String' -and $before.Clase -ne $value.Clase) { $results[$tweak.Id] = 'tiene un formato que no conozco'; continue }
            $values += @{ Tipo = $value.Tipo; Ruta = $value.Ruta; Valor = $value.Valor; Clase = $value.Clase; Existia = $before.Existe; ClaseAntes = $before.Clase; Antes = $before.Dato; Despues = [string]$value.Dato }
            $items.Add(@{ Tipo = $value.Tipo; Ruta = $value.Ruta; Valor = $value.Valor; Clase = $value.Clase; Dato = [string]$value.Dato; Borrar = $false })
        }
        if ($old) { [void]$changes.Remove($old) }
        $changes.Add(@{ Id = $tweak.Id; Nombre = $tweak.Nombre; Fecha = (Get-Date).ToString('o'); Valores = @($values) })
    }
    Save-TweakChanges $changes
    $script:lastPoint = ''
    $errors = Write-TweakValues $items.ToArray() (Get-PointName @($chosen | Where-Object Admin).Count)
    foreach ($change in $changes) { if ($change.Id -in $ids) { $change.Valores = @($change.Valores | Where-Object { Test-TweakKept $_ }) } }
    Save-TweakChanges $changes
    foreach ($tweak in $chosen) {
        foreach ($value in @($tweak.Pendientes)) {
            $key = Get-TweakKey $value
            if ($results[$tweak.Id]) { break }
            if ($errors[$key]) { $results[$tweak.Id] = $errors[$key] }
            elseif (-not (Test-TweakValue $value (Get-TweakValue $value))) { $results[$tweak.Id] = 'Windows lo volvió a dejar como estaba' }
        }
        if (-not $results[$tweak.Id]) { Write-CleanupLog 'Ajuste de Windows' $tweak.Nombre 0 "estaba: $($tweak.Ahora)" }
        [pscustomobject]@{ Id = $tweak.Id; Nombre = $tweak.Nombre; Ok = -not $results[$tweak.Id]; Motivo = [string]$results[$tweak.Id]; Reinicio = $tweak.Reinicio; Punto = $script:lastPoint }
    }
}

# Devuelve cada valor exactamente a como estaba. Lo que cambiaste vos después queda como lo dejaste.
function Undo-Tweaks([string[]]$ids, $progress) {
    $changes = @(Get-TweakChanges)
    $chosen = @($changes | Where-Object { $_.Id -in $ids })
    if (-not $chosen.Count) { return @() }
    if ($progress) { $progress.Texto = 'Dejando los ajustes como estaban…' }
    $restart = @{}; foreach ($tweak in @(Get-Tweaks $null @($chosen | ForEach-Object { $_.Id }))) { $restart[$tweak.Id] = $tweak.Reinicio }
    $items = @(foreach ($change in $chosen) { foreach ($entry in @($change.Valores | Where-Object { Test-TweakKept $_ })) {
        @{ Tipo = $entry.Tipo; Ruta = $entry.Ruta; Valor = $entry.Valor; Clase = $entry.ClaseAntes; Dato = [string]$entry.Antes; Borrar = -not $entry.Existia }
    } })
    $errors = if ($items.Count) { Write-TweakValues $items } else { @{} }
    foreach ($change in $chosen) {
        # Lo que no volvió queda anotado, para poder probar de nuevo.
        $change.Valores = @($change.Valores | Where-Object { Test-TweakKept $_ })
        $reason = [string]@($change.Valores | ForEach-Object { $errors[(Get-TweakKey $_)] } | Where-Object { $_ })[0]
        if ($change.Valores.Count -and -not $reason) { $reason = 'Windows no lo dejó cambiar' }
        if (-not $change.Valores.Count) { Write-CleanupLog 'Ajuste deshecho' $change.Nombre 0 '' }
        [pscustomobject]@{ Id = $change.Id; Nombre = $change.Nombre; Ok = -not $change.Valores.Count; Motivo = $reason; Reinicio = [string]$restart[$change.Id] }
    }
    Save-TweakChanges $changes
}

# ---------------------------------------------------------------- Actualizaciones, Defender y aislamiento del núcleo

# Cada control tiene varios modos. Un modo fija todos los valores del control: lo que no figura en Datos se borra.
function Get-ModeCatalog($info = $null) {
    if (-not $info) { $info = Get-WindowsEdition }
    $wu = 'HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'; $rtp = 'HKLM\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection'
    $value = { param($path, $name, $kind = 'DWord') @{ Tipo = 'Registro'; Ruta = $path; Valor = $name; Clase = $kind } }
    @{ Id = 'actualizaciones'; Nombre = 'Actualizaciones de Windows'; Reinicio = ''
       Valores = @((& $value "$wu\AU" 'NoAutoUpdate'), (& $value "$wu\AU" 'AUOptions'), (& $value $wu 'SetDisableUXWUAccess'), (& $value $wu 'TargetReleaseVersion'),
                   (& $value $wu 'TargetReleaseVersionInfo' 'String'), (& $value $wu 'ProductVersion' 'String'), (& $value $wu 'ExcludeWUDriversInQualityUpdate'))
       Modos = @(
           @{ Id = 'automaticas'; Nombre = 'Automáticas'; Datos = @{}; Riesgo = ''; Que = 'Windows baja e instala todo solo: seguridad, controladores y versiones nuevas.' }
           @{ Id = 'seguridad'; Nombre = 'Solo las de seguridad'; Riesgo = ''
              Datos = @{ TargetReleaseVersion = '1'; TargetReleaseVersionInfo = $info.Version; ProductVersion = $info.Producto; ExcludeWUDriversInQualityUpdate = '1' }
              Que = "El paquete mensual de seguridad se instala solo. Te quedás en la versión $($info.Version), sin controladores ni versiones nuevas, hasta que Microsoft deje de darle soporte. Ese paquete también trae correcciones: Microsoft no las separa." }
           @{ Id = 'manual'; Nombre = 'Solo cuando yo las busque'; Datos = @{ NoAutoUpdate = '1' }
              Riesgo = 'Windows deja de instalar solo los arreglos de seguridad. Acordate de buscarlos vos cada tanto.'
              Que = 'Nada se instala solo. Las buscás vos en Configuración › Windows Update.' }
           @{ Id = 'apagadas'; Nombre = 'Apagadas por completo'; Datos = @{ NoAutoUpdate = '1'; SetDisableUXWUAccess = '1' }
              Riesgo = 'Windows no recibe más arreglos de seguridad, ni a mano, hasta que vuelvas a elegir otra opción acá. Cada mes que pasa la PC queda más expuesta.'
              Que = 'Windows no busca ni instala nada, y el botón para buscar queda bloqueado. La Microsoft Store y tus programas se siguen actualizando.' }) }
    @{ Id = 'defender'; Nombre = 'Antivirus de Windows (Defender)'; Reinicio = ''
       Valores = @(foreach ($name in 'DisableRealtimeMonitoring', 'DisableBehaviorMonitoring', 'DisableIOAVProtection', 'DisableScriptScanning') { & $value $rtp $name })
       Modos = @(
           @{ Id = 'encendido'; Nombre = 'Encendido'; Datos = @{}; Riesgo = ''; Que = 'Revisa cada archivo y programa en el momento en que se abre.' }
           @{ Id = 'apagado'; Nombre = 'Apagado hasta que lo encienda'; Datos = @{ DisableRealtimeMonitoring = '1'; DisableBehaviorMonitoring = '1'; DisableIOAVProtection = '1'; DisableScriptScanning = '1' }
              Riesgo = 'La PC queda sin antivirus, también después de reiniciar, hasta que lo enciendas vos. Un virus puede robar tus claves o cifrar tus archivos sin que nada lo frene. Conviene solo si tenés otro antivirus o la PC no usa internet.'
              Que = 'No revisa nada, ni después de reiniciar. Vuelve solo si lo encendés acá.' }) }
    @{ Id = 'nucleo'; Nombre = 'Aislamiento del núcleo'; Reinicio = 'equipo'
       Valores = @(& $value 'HKLM\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity' 'Enabled')
       Modos = @(
           @{ Id = 'encendido'; Nombre = 'Encendido'; Datos = @{ Enabled = '1' }; Riesgo = ''; Que = 'Impide que un controlador falso tome el control de Windows. Un controlador muy viejo puede dejar de cargar.' }
           @{ Id = 'apagado'; Nombre = 'Apagado'; Datos = @{ Enabled = '0' }
              Riesgo = 'Un programa con permisos puede cargar un controlador malicioso y esconderse del antivirus. Algunos juegos en línea piden que esté encendido.'
              Que = 'Puede sumar algo de velocidad en juegos y en procesadores de antes de 2018.' }) }
}

function Get-WindowsEdition {
    $key = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue
    $flight = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\WindowsSelfHost\Applicability' -ErrorAction SilentlyContinue
    @{ Version = $(if ($key.DisplayVersion) { [string]$key.DisplayVersion } else { [string]$key.ReleaseId }); Producto = $(if ([int]$key.CurrentBuildNumber -ge 22000) { 'Windows 11' } else { 'Windows 10' })
       Home = [string]$key.EditionID -like 'Core*'; Insider = [string]$flight.IsBuildFlightingEnabled -eq '1' }
}

# Lo que dice el propio Defender. $null en Activo: no se pudo saber (por ejemplo, no está instalado).
function Get-DefenderStatus {
    try {
        $status = Get-CimInstance -Namespace 'root/Microsoft/Windows/Defender' -ClassName MSFT_MpComputerStatus -ErrorAction Stop
        @{ Activo = [bool]$status.RealTimeProtectionEnabled; Candado = [bool]$status.IsTamperProtected; Otro = [string]$status.AMRunningMode -match 'Passive|Not running' }
    } catch { @{ Activo = $null; Candado = $false; Otro = $false } }
}

function Get-SecurityState {
    $info = Get-WindowsEdition; $defender = Get-DefenderStatus
    $read = { param($path, $name) $now = Get-TweakValue @{ Tipo = 'Registro'; Ruta = $path; Valor = $name }; if ($now.Existe) { $now.Dato } else { '' } }
    $wu = 'HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
    $none = (& $read "$wu\AU" 'NoAutoUpdate') -eq '1'
    $updates = if ($none -and (& $read $wu 'SetDisableUXWUAccess') -eq '1') { 'apagadas' }
               elseif ($none -or (& $read "$wu\AU" 'AUOptions') -in '1', '2') { 'manual' }
               elseif ((& $read $wu 'TargetReleaseVersion') -eq '1') { 'seguridad' } else { 'automaticas' }
    $off = (& $read 'HKLM\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection' 'DisableRealtimeMonitoring') -eq '1'
    $changed = @(Get-TweakChanges | Where-Object { $_.Id -eq 'actualizaciones' } | ForEach-Object { $_.Valores | Where-Object { Test-TweakKept $_ } })
    @{
        Modos = @{ actualizaciones = $updates
                   defender = $(if ($null -eq $defender.Activo) { if ($off) { 'apagado' } else { 'encendido' } } elseif ($defender.Activo) { 'encendido' } else { 'apagado' })
                   nucleo = $(if ((& $read 'HKLM\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity' 'Enabled') -eq '1') { 'encendido' } else { 'apagado' }) }
        Candado = $defender.Candado; OtroAntivirus = $defender.Otro; DefenderPorDirectiva = $off; Edicion = $info; Cambiado = [bool]$changed.Count
        ServicioApagado = (& $read 'HKLM\SYSTEM\CurrentControlSet\Services\wuauserv' 'Start') -eq '4'
    }
}

# $choices: lista de Id y Modo. Todo va en un solo pedido de permiso. Igual que con los ajustes, primero anota cómo estaba y después
# lee de nuevo. Al pasar de un modo a otro se conserva lo que había antes de que la app tocara algo.
function Set-SystemModes($choices, $progress) {
    $catalog = @(Get-ModeCatalog)
    $results = New-Object Collections.Generic.List[object]
    $changes = New-Object Collections.Generic.List[object]
    foreach ($change in @(Get-TweakChanges)) { $changes.Add($change) }
    $items = New-Object Collections.Generic.List[object]
    $chosen = New-Object Collections.Generic.List[object]
    foreach ($choice in @($choices)) {
        $control = @($catalog | Where-Object { $_.Id -eq $choice.Id })[0]
        $mode = @($control.Modos | Where-Object { $_.Id -eq $choice.Modo })[0]
        if (-not $mode) { throw 'Opción no permitida.' }
        if ($control.Id -eq 'defender' -and $mode.Id -eq 'apagado' -and (Get-DefenderStatus).Candado) {
            $results.Add([pscustomobject]@{ Id = $control.Id; Nombre = $control.Nombre; Ok = $false; Motivo = 'primero apagá la «Protección contra alteraciones» en Seguridad de Windows'; Reinicio = '' })
            continue
        }
        $chosen.Add(@{ Control = $control; Modo = $mode })
        $old = @($changes | Where-Object { $_.Id -eq $control.Id })[0]
        $kept = @{}
        foreach ($entry in @(if ($old) { $old.Valores })) { if (Test-TweakKept $entry) { $kept[(Get-TweakKey $entry)] = $entry } }
        $values = @(foreach ($value in $control.Valores) {
            $now = Get-TweakValue $value; $before = $kept[(Get-TweakKey $value)]
            $wanted = [string]$mode.Datos[$value.Valor]; $remove = -not $mode.Datos.ContainsKey($value.Valor)
            if ($(if ($remove) { $now.Existe } else { -not $now.Existe -or $now.Dato -ne $wanted })) {
                $items.Add(@{ Tipo = $value.Tipo; Ruta = $value.Ruta; Valor = $value.Valor; Clase = $value.Clase; Dato = $wanted; Borrar = $remove })
            }
            $existed = if ($before) { [bool]$before.Existia } else { $now.Existe }; $was = if ($before) { [string]$before.Antes } else { $now.Dato }
            # Si queda igual que al principio, no hay nada que deshacer.
            if ($remove -ne $existed -and ($remove -or $was -eq $wanted)) { continue }
            @{ Tipo = $value.Tipo; Ruta = $value.Ruta; Valor = $value.Valor; Clase = $value.Clase; Existia = $existed; Antes = $was; Despues = $wanted; Quitado = $remove
               ClaseAntes = $(if ($before) { $before.ClaseAntes } else { $now.Clase }) }
        })
        if ($old) { [void]$changes.Remove($old) }
        $changes.Add(@{ Id = $control.Id; Nombre = $control.Nombre; Fecha = (Get-Date).ToString('o'); Valores = $values })
        # Si otro programa apagó el servicio de Windows Update, ni las actualizaciones ni la Store andan.
        $service = @{ Tipo = 'Registro'; Ruta = 'HKLM\SYSTEM\CurrentControlSet\Services\wuauserv'; Valor = 'Start'; Clase = 'DWord'; Dato = '3'; Borrar = $false }
        if ($control.Id -eq 'actualizaciones' -and (Get-TweakValue $service).Dato -eq '4') { $items.Add($service) }
    }
    if (-not $chosen.Count) { return $results.ToArray() }
    if ($progress) { $progress.Texto = 'Esperando el permiso de Windows…' }
    Save-TweakChanges $changes
    $errors = if ($items.Count) { Write-TweakValues $items.ToArray() } else { @{} }
    foreach ($change in $changes) { if ($change.Id -in @($chosen | ForEach-Object { $_.Control.Id })) { $change.Valores = @($change.Valores | Where-Object { Test-TweakKept $_ }) } }
    Save-TweakChanges $changes
    foreach ($entry in $chosen) {
        $control = $entry.Control; $mode = $entry.Modo; $reason = ''; $restart = $control.Reinicio
        foreach ($value in $control.Valores) {
            $now = Get-TweakValue $value
            $right = if ($mode.Datos.ContainsKey($value.Valor)) { $now.Existe -and $now.Dato -eq [string]$mode.Datos[$value.Valor] } else { -not $now.Existe }
            if (-not $right) { $reason = [string]$errors[(Get-TweakKey $value)]; if (-not $reason) { $reason = 'Windows no lo dejó cambiar' }; break }
        }
        if (-not $reason -and $control.Id -eq 'defender') {
            # Defender tarda unos segundos en enterarse. Si no, lo toma al reiniciar.
            if ($progress) { $progress.Texto = 'Esperando a que Defender responda…' }
            $wanted = $mode.Id -eq 'encendido'; $status = Get-DefenderStatus
            for ($i = 0; $i -lt 10 -and $null -ne $status.Activo -and $status.Activo -ne $wanted; $i++) { Start-Sleep -Seconds 1; $status = Get-DefenderStatus }
            if ($null -ne $status.Activo -and $status.Activo -ne $wanted) { $restart = 'equipo' }
        }
        if (-not $reason) { Write-CleanupLog 'Seguridad' "$($control.Nombre): $($mode.Nombre)" 0 '' }
        $results.Add([pscustomobject]@{ Id = $control.Id; Nombre = "$($control.Nombre): $($mode.Nombre.ToLower())"; Ok = -not $reason; Motivo = $reason; Reinicio = $restart })
    }
    return $results.ToArray()
}

# ¿Quedó apagado Defender y ya pasó una hora desde que lo apagaste acá? Devuelve las horas. Lo recuerda cada tres horas, no más.
# No lo enciendo sola: Windows pide permiso, y puede que sigas en lo tuyo. Con otro antivirus a cargo no hay nada que avisar.
function Test-DefenderReminder($settings, [DateTime]$now = (Get-Date)) {
    $change = @(Get-TweakChanges | Where-Object { $_.Id -eq 'defender' })[0]
    if (-not $change -or -not $change.Fecha) { return 0 }
    $hours = ($now - [DateTime]::Parse($change.Fecha)).TotalHours
    if ($hours -lt 1 -or ($settings.UltimoAvisoDefender -and ($now - [DateTime]::Parse($settings.UltimoAvisoDefender)).TotalHours -lt 3)) { return 0 }
    $status = Get-DefenderStatus
    if ($status.Activo -ne $false -or $status.Otro) { return 0 }
    return [int][Math]::Floor($hours)
}

# ---------------------------------------------------------------- Exclusiones de Defender

# La app no agrega exclusiones: es lo que hace un virus para esconderse, y Defender bloquea a quien lo intenta. Las agrega la persona, en la
# pantalla de Windows. Acá solo se controla que no sea una carpeta tan amplia que deje media PC sin revisar.
function Test-ExclusionPath([string]$path) {
    if ($path -notmatch '^[A-Za-z]:\\' -or $path -match '[*?%"<>|]') { throw 'Esa ruta no sirve para una exclusión.' }
    $path = [IO.Path]::GetFullPath($path).TrimEnd('\')
    $broad = @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData, "$env:SystemDrive\Users") | Where-Object { $_ }
    $isBroad = $path -match '^[A-Za-z]:$' -or $path -in $broad -or "$path\" -like "$env:SystemRoot\*" -or
        $path -match '^[A-Za-z]:\\Users\\[^\\]+(\\(Downloads|Desktop|Documents|OneDrive[^\\]*|AppData(\\(Local|LocalLow|Roaming)(\\Temp)?)?))?$'
    if ($isBroad) { throw 'Es una carpeta demasiado amplia: cualquier virus que caiga ahí pasaría sin revisar. Elegí la del programa.' }
    if (-not [IO.File]::Exists($path) -and -not [IO.Directory]::Exists($path)) { throw 'No encontré esa carpeta o ese archivo.' }
    return $path
}

# ---------------------------------------------------------------- Optimizar discos ahora

# Corre como administrador: no depende de nada más que de sí misma. /O hace lo que corresponde a cada disco.
function Optimize-Drive($item, [string]$owner) {
    if ([string]$item.Letra -notmatch '^[A-Za-z]$') { throw 'Unidad no permitida.' }
    & "$env:SystemRoot\System32\cmd.exe" /d /c "defrag $($item.Letra): /O >nul 2>&1"
    if ($LASTEXITCODE) { throw "Windows no pudo (código $LASTEXITCODE)" }
}

function Invoke-DriveOptimize([string[]]$letters, $progress) {
    $letters = @($letters | Where-Object { $_ -match '^[A-Za-z]$' })
    if (-not $letters.Count) { return @() }
    if ($progress) { $progress.Texto = 'Windows está optimizando los discos. Un disco rígido puede tardar horas…' }
    $index = 0
    $list = @(foreach ($letter in $letters) { @{ Indice = $index++; Letra = $letter } })
    $answers = $null
    try { $answers = @(Invoke-ElevatedRemoval $list 'Optimize-Drive') } catch { }
    for ($i = 0; $i -lt $letters.Count; $i++) {
        $answer = @($answers | Where-Object { $_ -and [int]$_.Indice -eq $i })[0]
        $reason = if (-not $answer) { 'hacía falta el permiso de Windows' } else { [string]$answer.Error }
        if (-not $reason) { Write-CleanupLog 'Disco optimizado' "$($letters[$i]):" 0 '' }
        [pscustomobject]@{ Nombre = "$($letters[$i]):"; Ok = -not $reason; Motivo = $reason }
    }
}

# ---------------------------------------------------------------- Qué usa la memoria

# Junta los procesos de un mismo programa. El número es el del Administrador de tareas: lo que ocupa ahora, sin lo compartido.
# Sistema y Tuyos son la suma de todos, no solo de los que se muestran.
function Get-MemoryUse([int]$top = 12) {
    $os = Get-CimInstance Win32_OperatingSystem
    $all = @([ProcessBoard]::Measure(0, $false)); $system = 0L; $yours = 0L
    foreach ($program in $all) { if ($program.Kind -eq 'Windows') { $system += $program.Memory } else { $yours += $program.Memory } }
    $list = @($all | Select-Object -First $top | ForEach-Object { [pscustomobject]@{ Proceso = $_.Name; Nombre = $_.Title; Procesos = $_.Count; Bytes = [long]$_.Memory; Icono = $_.Icon } })
    return [pscustomobject]@{ Total = [long]$os.TotalVisibleMemorySize * 1KB; Libre = [long]$os.FreePhysicalMemory * 1KB; Sistema = $system; Tuyos = $yours; Programas = $list }
}

# ---------------------------------------------------------------- Frenos ocultos del equipo

# Lo que hace andar a la PC por debajo de lo que puede y ningún ajuste arregla: está en el BIOS, en los módulos o en el monitor.
function Get-LimitFacts($drives = $null) {
    $facts = @{ Modulos = @(); Ranuras = 0; Portatil = $true; Hilos = 0; Opciones = ''; Visible = 0L; Pantallas = @() }
    try { $facts.Modulos = @(Get-CimInstance Win32_PhysicalMemory -ErrorAction Stop | ForEach-Object { @{ Bytes = [long]$_.Capacity; Tipo = [int]$_.SMBIOSMemoryType; Nominal = [int]$_.Speed; Ahora = [int]$_.ConfiguredClockSpeed; Pieza = [string]$_.PartNumber; Lugar = "$($_.BankLabel) $($_.DeviceLocator)" } }) } catch { }
    try { $facts.Ranuras = [int](Get-CimInstance Win32_PhysicalMemoryArray -ErrorAction Stop | Measure-Object MemoryDevices -Sum).Sum } catch { }
    try { $system = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop; $facts.Portatil = [int]$system.PCSystemType -eq 2; $facts.Visible = [long]$system.TotalPhysicalMemory } catch { }
    try { $facts.Hilos = [int](Get-CimInstance -Query 'SELECT ThreadCount FROM Win32_Processor' -ErrorAction Stop | Measure-Object ThreadCount -Sum).Sum } catch { }
    $facts.Opciones = [string](Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control' -ErrorAction SilentlyContinue).SystemStartOptions
    try { $facts.Pantallas = @([ScreenRates]::All()) } catch { }
    try { $facts.Placa = Get-CardFacts } catch { }
    try { $facts.Discos = @(Get-DriveHealth $drives) } catch { }
    try { $facts.Superpuesta = [long](Get-Process 'NVIDIA Overlay' -ErrorAction SilentlyContinue | Measure-Object PrivateMemorySize64 -Sum).Sum } catch { }
    return $facts
}

# La placa de video principal: cuánta memoria tiene, de a cuánta la ve el procesador y por cuántas líneas se habla con él.
function Get-CardFacts {
    $card = @(Get-CimInstance Win32_VideoController -ErrorAction Stop | Where-Object { $_.PNPDeviceID -like 'PCI\*' } | ForEach-Object { @{ Nombre = [string]$_.Name; Id = [string]$_.PNPDeviceID; Memoria = Get-VideoMemory ([string]$_.Name) } } | Sort-Object { $_.Memoria } -Descending)[0]
    if (-not $card) { return }
    $card.Uefi = $env:firmware_type -eq 'UEFI'
    # NVIDIA lo dice derecho. En las demás se deduce: apagado, siempre hay una zona de 256 MB; encendido, esa zona no está o es más grande.
    $own = if ($card.Nombre -match 'NVIDIA') { [Sensors]::CardWindow() } else { 0 }
    if ($own) { $card.Ventana = $own }
    else {
        $starts = @(Get-CimInstance Win32_PnPAllocatedResource -ErrorAction SilentlyContinue | Where-Object { $_.Dependent.DeviceID -eq $card.Id } | ForEach-Object { $_.Antecedent.StartingAddress } | Where-Object { $null -ne $_ })
        $card.Ventana = [long](@(Get-CimInstance Win32_DeviceMemoryAddress -ErrorAction SilentlyContinue | Where-Object { $_.StartingAddress -in $starts } | ForEach-Object { [long]($_.EndingAddress - $_.StartingAddress + 1) }) | Measure-Object -Maximum).Maximum
    }
    $lanes = [PcLook]::Lanes($card.Id); if ($lanes[0]) { $card.Lineas = $lanes[0] }; if ($lanes[1]) { $card.LineasMax = $lanes[1] }
    return $card
}

# Memoria de la placa, en bytes. Win32_VideoController se queda en 4 GB: el dato bueno está en el registro.
function Get-VideoMemory([string]$name = '') {
    $most = 0L
    foreach ($key in @(Get-ChildItem -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}' -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^\d{4}$' })) {
        if ($name -and [string]$key.GetValue('DriverDesc') -ne $name) { continue }
        $size = $key.GetValue('HardwareInformation.qwMemorySize'); if ($null -ne $size -and $size -isnot [byte[]]) { $most = [Math]::Max($most, [long]$size) }
    }
    return $most
}

# Placas que aceptan que el procesador vea toda su memoria: RTX 30 en adelante, Radeon RX 6000 en adelante e Intel Arc.
$wideCards = '(?i)RTX\s*[3-9]0[5-9]0|RX\s*(6|7|9)\d{3}|\bArc\b'

# Velocidad de fábrica de un módulo: la que informa, o la que dice su código si es mayor (sin XMP, muchos informan la básica).
function Get-MemoryRating($module) {
    $known = if ($module.Tipo -eq 34) { 4800, 5200, 5600, 6000, 6200, 6400, 6600, 6800, 7000, 7200, 7600, 7800, 8000 } elseif ($module.Tipo -eq 26) { 2400, 2666, 2800, 2933, 3000, 3200, 3333, 3466, 3600, 3733, 3800, 4000, 4133, 4266, 4400 } else { return 0 }
    $coded = @([regex]::Matches([string]$module.Pieza, '(?<!\d)\d{4}(?!\d)') | ForEach-Object { [int]$_.Value } | Where-Object { $_ -in $known } | Select-Object -First 1)
    return [Math]::Max([int]$module.Nominal, [int]$coded[0])
}

# Uno por cosa revisada: Estado es Bien o Mirar. Lo que no se pudo leer no aparece.
function Get-HiddenLimits($facts = (Get-LimitFacts)) {
    $row = { param($id, $name, $bad, $what, $fix) [pscustomobject]@{ Id = $id; Nombre = $name; Estado = $(if ($bad) { 'Mirar' } else { 'Bien' }); Que = $what; Arreglo = $fix } }
    $modules = @($facts.Modulos | Where-Object { $_ -and $_.Bytes })
    # En una portátil la velocidad la fija el fabricante, y no siempre se pueden sumar módulos.
    if (-not $facts.Portatil -and $modules.Count) {
        $rated = [int](@($modules | ForEach-Object { Get-MemoryRating $_ }) | Measure-Object -Minimum).Minimum
        # Algunas placas madre informan la mitad: la memoria trabaja dos veces por ciclo.
        $now = [int](@($modules | ForEach-Object { $floor = if ($_.Tipo -eq 34) { 4000 } else { 2133 }; if ($_.Ahora -and $_.Ahora -lt $floor) { 2 * $_.Ahora } else { $_.Ahora } }) | Measure-Object -Minimum).Minimum
        if ($rated -and $now) {
            if ($now -lt 0.95 * $rated) { & $row 'velocidad' 'Velocidad de la memoria' $true "Tu memoria trabaja a $now y puede llegar a $rated." 'Entrá al BIOS al prender la PC y activá el perfil XMP, EXPO o DOCP. Si no aparece, tu placa madre o tu procesador no lo permiten.' }
            else { & $row 'velocidad' 'Velocidad de la memoria' $false "Trabaja a $now, su velocidad completa." '' }
        }
        $channels = @($modules | ForEach-Object { if ($_.Lugar -match '(?i)channel\s*-?([A-H])') { $Matches[1].ToUpper() } })
        if ($modules.Count -eq 1 -and $facts.Ranuras -ge 2) { & $row 'canal' 'Memoria de a pares' $true 'Hay un solo módulo de memoria: va a la mitad de lo que puede.' 'Sumá otro módulo igual. Se nota sobre todo en juegos.' }
        elseif ($modules.Count -ge 2 -and $channels.Count -eq $modules.Count) {
            if (@($channels | Select-Object -Unique).Count -eq 1) { & $row 'canal' 'Memoria de a pares' $true 'Tus módulos están en el mismo canal: van a la mitad de lo que pueden.' 'Con la PC desenchufada, cambiá uno de ranura. El manual de tu placa madre dice cuáles van juntas.' }
            else { & $row 'canal' 'Memoria de a pares' $false 'Los módulos trabajan de a pares.' '' }
        }
    }
    $total = [long]($modules | ForEach-Object { $_.Bytes } | Measure-Object -Sum).Sum
    if ($total -and $facts.Visible) {
        $lost = $total - $facts.Visible
        if ($lost -ge 0.25 * $total -and $lost -ge 1GB) { & $row 'oculta' 'Memoria que Windows puede usar' $true "Windows no puede usar $(Format-Size $lost) de los $(Format-Size $total) que tenés." 'Con Windows + R abrí msconfig y en Arranque, Opciones avanzadas, destildá Cantidad máxima de memoria. Si el video es integrado, esa memoria es para él.' }
        else { & $row 'oculta' 'Memoria que Windows puede usar' $false "Usa los $(Format-Size $total) que tenés." '' }
    }
    if ($facts.Hilos) {
        $cap = if ($facts.Opciones -match '(?i)NUMPROC=(\d+)') { [int]$Matches[1] } else { 0 }
        if ($cap -and $cap -lt $facts.Hilos) { & $row 'nucleos' 'Núcleos del procesador' $true "Windows arranca limitado: usa $cap de los $($facts.Hilos) hilos de tu procesador." 'Apretá Windows + R, escribí msconfig y en Arranque, Opciones avanzadas, destildá Número de procesadores. Después reiniciá.' }
        else { & $row 'nucleos' 'Núcleos del procesador' $false "Windows usa los $($facts.Hilos) hilos." '' }
    }
    $card = $facts.Placa
    if ($card -and -not $facts.Portatil) {
        # Apagado, la ventana es de 256 MB justos. Con un arranque antiguo (sin UEFI) no se propone: Windows no prendería.
        if ($card.Uefi -and $card.Nombre -match $wideCards -and $card.Memoria -ge 4GB) {
            if ($card.Ventana -eq 256MB) { & $row 'rebar' 'Resizable BAR' $true "El procesador ve la memoria de tu $($card.Nombre) de a 256 MB, y puede verla entera. Activarlo beneficia a los juegos nuevos: las texturas llegan más directo, con algunos FPS más y menos tirones. En unos pocos juegos suma hasta un 10 %, y en otros no cambia nada." 'Es una sugerencia: entrá al BIOS al prender la PC y activá «Above 4G Decoding» y «Re-Size BAR» (en placas AMD, «Smart Access Memory»). Si no aparecen, actualizá el BIOS desde la página de tu placa madre.' }
            elseif ($card.Ventana -gt 0) { & $row 'rebar' 'Resizable BAR' $false 'Activado: el procesador ve toda la memoria de la placa.' '' }
        }
        if ($card.Lineas -and $card.LineasMax -ge 8) {
            if ($card.Lineas -le 4) { & $row 'ranura' 'Conexión de la placa de video' $true "Tu placa de video usa $($card.Lineas) líneas de las $($card.LineasMax) que tiene: los datos le llegan más despacio." 'Con la PC desenchufada, pasala a la ranura larga más cercana al procesador y empujala hasta que trabe.' }
            else { & $row 'ranura' 'Conexión de la placa de video' $false "Usa $($card.Lineas) líneas." '' }
        }
    }
    # Se apaga solo desde NVIDIA App: cerrarla o tocar el registro no sirve, el servicio la vuelve a abrir.
    if ($facts.Superpuesta) { & $row 'superposicion' 'Superposición de NVIDIA' $true "Está abierta todo el tiempo y usa $(Format-Size $facts.Superpuesta) de memoria. Con los filtros de juego encendidos puede restar hasta un 10 % de los FPS." 'Si no grabás ni la abrís con Alt + Z, apagala: en NVIDIA App, Configuración, «Superposición de NVIDIA».' }
    $late = @($facts.Discos | Where-Object { $_ -and $_.Consejo -eq 'Conviene' })
    if ($late.Count) { & $row 'discos' 'Optimización de los discos' $true "$(@($late | ForEach-Object { "$($_.Letra):" }) -join ', ') lleva más de un mes sin optimizarse o tiene los archivos en pedazos: abrir y guardar tarda más." 'Tocá «Optimizar discos», en Optimizar o en Disco › Más.' }
    elseif (@($facts.Discos | Where-Object { $_ -and $_.Consejo -eq 'Bien' }).Count) { & $row 'discos' 'Optimización de los discos' $false 'Windows los optimizó hace menos de un mes.' '' }
    $index = 0
    foreach ($screen in @($facts.Pantallas | Where-Object { $_ })) {
        $index++; $name = if (@($facts.Pantallas).Count -gt 1) { "Monitor $index" } else { 'Monitor' }
        if ($screen.Max -ge 75 -and $screen.Now -le $screen.Max - 10) { & $row 'monitor' $name $true "Está a $($screen.Now) Hz y puede mostrar $($screen.Max) Hz: todo se vería más fluido." 'En Configuración de Windows, Pantalla, Pantalla avanzada, elegí la frecuencia más alta.' }
        elseif ($screen.Now -gt 1) { & $row 'monitor' $name $false "Está a $($screen.Now) Hz, lo más alto que permite con esta resolución." '' }
    }
}

# Qué avisar sobre Resizable BAR, que se enciende en el BIOS y la app no puede cambiar: cada dos semanas mientras siga apagado, y una vez al quedar bien.
function Get-BarNotice($limits, $last, [DateTime]$now = (Get-Date)) {
    $bar = @($limits | Where-Object { $_ -and $_.Id -eq 'rebar' })[0]
    if (-not $bar) { return }
    if ($bar.Estado -eq 'Bien') { if ($last) { return @{ Titulo = 'Resizable BAR ya está activado'; Texto = 'El procesador ve toda la memoria de tu placa de video.'; Listo = $true } }; return }
    if ($last -and ($now - [DateTime]::Parse($last)).TotalDays -lt 14) { return }
    @{ Titulo = 'Sugerencia: activá Resizable BAR en el BIOS'; Texto = 'El procesador pasa a ver toda la memoria de la placa de video, y no de a 256 MB: más FPS y menos tirones en varios juegos. Los pasos están en Juegos, «Qué arreglé y qué falta».'; Listo = $false }
}

# ---------------------------------------------------------------- Análisis del sistema

# Solo lectura. $startup es la lista de Arranque, si ya está hecha.
function Test-EdgeMain { [string](Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\Shell\Associations\UrlAssociations\https\UserChoice' -ErrorAction SilentlyContinue).ProgId -like 'MSEdge*' }

# $pc y $clock: lo que quien llama ya leyó, para no pedirlo dos veces.
function Get-SystemFacts($startup = $null, $pc = $null, $clock = $null) {
    # El uso del procesador se mide mientras se lee lo demás: preguntárselo a Windows (LoadPercentage) era esperar un segundo entero.
    if ($null -eq $clock) { $clock = [PcLook]::Times() }
    if (-not $pc) { $pc = Get-PcProfile }
    $edition = Get-WindowsEdition
    $os = Get-CimInstance Win32_OperatingSystem
    $drive = New-Object IO.DriveInfo($systemRoot)
    if ($null -eq $startup) { $startup = @(Get-StartupItems @()) }
    $store = $null
    try { $store = @(Get-AppxPackage -Name 'Microsoft.GamingApp' -ErrorAction Stop) } catch { }
    $limits = @(try { Get-HiddenLimits (Get-LimitFacts $pc.Discos) } catch { })
    @{
        Pc = $pc; Windows = "$($edition.Producto) $($edition.Version)"; Insider = $edition.Insider
        Ram = [long]$os.TotalVisibleMemorySize * 1KB; RamLibre = [long]$os.FreePhysicalMemory * 1KB
        Nucleos = [PcLook]::Cores(); Procesador = [PcLook]::Percent($clock, 500)
        Disco = $pc.SistemaEn; DiscoLibre = [int](100 * $drive.AvailableFreeSpace / [Math]::Max(1L, $drive.TotalSize))
        Encendida = [int]((Get-Date) - $os.LastBootUpTime).TotalDays
        Arranque = @($startup | Where-Object { $_ -and $_.Encendido }).Count
        # Si no se pudo averiguar, cuenta como que se usa: ante la duda no se toca.
        Xbox = $null -eq $store -or $store.Count -gt 0
        Usos = @((Get-Settings).Usos)
        EdgePrincipal = Test-EdgeMain
        Outlook = [bool](Get-Item -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\OUTLOOK.EXE' -ErrorAction SilentlyContinue)
        Limites = $limits
    }
}

# Qué tan cargada está la PC (0 liviana, 1 algo cargada, 2 muy cargada) y por qué.
function Get-SystemLoad($facts) {
    $points = 0; $reasons = New-Object Collections.Generic.List[string]
    $free = 100 * $facts.RamLibre / [Math]::Max(1L, $facts.Ram)
    if ($facts.Ram -le 4.5GB) { $points += 3; $reasons.Add('tiene poca memoria') } elseif ($facts.Ram -le 8.5GB) { $points += 1; $reasons.Add('tiene la memoria justa') }
    if ($free -lt 15) { $points += 3; $reasons.Add("le queda $([int]$free) % de memoria libre") } elseif ($free -lt 25) { $points += 1; $reasons.Add('la memoria está bastante ocupada') }
    if ($facts.Nucleos -le 2) { $points += 3; $reasons.Add('el procesador es chico') } elseif ($facts.Nucleos -le 4) { $points += 1; $reasons.Add('el procesador es modesto') }
    if ($facts.Procesador -ge 70) { $points += 2; $reasons.Add("el procesador está al $($facts.Procesador) %") }
    if ($facts.Disco -eq 'Disco rígido') { $points += 3; $reasons.Add('Windows está en un disco rígido') }
    if ($facts.DiscoLibre -lt 10) { $points += 2; $reasons.Add("al disco le queda $($facts.DiscoLibre) % libre") }
    if ($facts.Arranque -ge 15) { $points += 2; $reasons.Add("$($facts.Arranque) programas se abren solos") } elseif ($facts.Arranque -ge 8) { $points += 1; $reasons.Add("$($facts.Arranque) programas se abren solos") }
    $level = if ($points -ge 5) { 2 } elseif ($points -ge 2) { 1 } else { 0 }
    @{ Nivel = $level; Nombre = @('liviana', 'algo cargada', 'muy cargada')[$level]; Motivos = $reasons.ToArray(); Puntos = $points }
}

# Puntaje de 0 a 100 según esta PC. 0: no se propone. Lo que no está en la tabla es cuestión de gusto o rompe algo que podés estar usando
# (impresora, avisos de las apps de la Store, Game Pass), así que el análisis no lo toca: queda en la lista para marcarlo a mano.
function Get-TweakScore($tweak, $facts, [int]$level) {
    if ($tweak.Estado -eq 'Bien') { return 0 }
    if ($tweak.Id -eq 'xbox' -and $facts.Xbox) { return 0 }
    if ($tweak.Id -eq 'telemetria' -and $facts.Insider) { return 0 }
    if ($tweak.Id -eq 'indice' -and ($facts.Outlook -or $facts.Disco -ne 'Disco rígido')) { return 0 }
    # Para qué se usa la PC. Se suman: lo que un uso necesita no se toca, aunque a otro le convenga.
    $games = 'juegos' -in $facts.Usos; $office = 'oficina' -in $facts.Usos; $web = 'internet' -in $facts.Usos
    # Sin ese freno, los programas de fondo compiten de igual a igual con el juego.
    if ($games -and $tweak.Id -in 'xbox', 'limite-energia') { return 0 }
    if ($office -and $tweak.Id -in 'indice', 'actividad') { return 0 }
    if ($web -and $facts.EdgePrincipal -and $tweak.Id -eq 'edge') { return 0 }
    # Quien apagó los carteles de permiso lo hizo a propósito: se ofrece, sin marcar.
    # Los avisos de permiso los decide cada uno: están en «Ver todos», pero el análisis no los propone.
    if ($tweak.Id -eq 'uac') { return 0 }
    if ($tweak.Estado -eq 'Recomendado') { return 88 }
    if ($games -and $tweak.Id -in 'gpu', 'juegos-ventana', 'multimedia') { return 66 }
    if ($web -and $tweak.Id -eq 'entrega') { return 80 }
    if ($office -and $tweak.Id -eq 'menus') { return 64 }
    $weak = $facts.Ram -le 8.5GB -or $facts.Nucleos -le 4
    $base = @{ entrega = 70; compatibilidad = 68; telemetria = 65; widgets = 63; edge = 63; 'reabrir-apps' = 62; chrome = 58; servicios = 62; 'servicios-juntos' = 56; xbox = 62; destacados = 61; opinion = 61; 'a-medida' = 61
               bloqueo = 50; actividad = 50; errores = 48; efectos = 48; transparencias = 48; animaciones = 46; sysmain = 35; indice = 35 }[[string]$tweak.Id]
    if (-not $base) { return 0 }
    if ($tweak.Grupo -in 'Segundo plano', 'Fluidez') { $base += 8 * $level; if ($weak) { $base += 10 } }
    return [Math]::Min(95, $base)
}

$script:tweakModelMin = 8
function Get-TweakFeatures($tweak, [int]$level) { @('aj', "aj:$($tweak.Id)", "aj-grupo:$($tweak.Grupo)", "aj-carga:$($tweak.Grupo)/$level") }

# La IA aprende de cada plan: qué dejaste marcado, qué sacaste y qué deshiciste. Va aparte de lo que aprende de las sugerencias.
function Register-TweakDecision($tweaks, [string[]]$accepted, [int]$level) {
    if (-not (Test-AIInstalled)) { return }
    $learning = Get-Learning
    foreach ($tweak in @($tweaks)) { $learning.Modelo.Optimizar = Update-Model $learning.Modelo.Optimizar (Get-TweakFeatures $tweak $level) ($tweak.Id -in $accepted) }
    Save-Learning $learning
}

# El análisis completo: cómo está la PC, qué conviene cambiar y qué no puede arreglar un ajuste.
function Get-SystemAnalysis($startup = $null, $progress = $null) {
    if ($progress) { $progress.Texto = 'Analizando tu PC…' }
    # Los ajustes se revisan mientras se mide el procesador, que necesita medio segundo de muestra.
    $clock = [PcLook]::Times(); $pc = Get-PcProfile
    $tweaks = @(Get-Tweaks $pc)
    $facts = Get-SystemFacts $startup $pc $clock
    $load = Get-SystemLoad $facts
    $model = if (Test-AIInstalled) { (Get-Learning).Modelo.Optimizar } else { $null }
    $trained = $model -is [hashtable] -and [int]$model.Ejemplos -ge $script:tweakModelMin
    $plan = @(foreach ($tweak in $tweaks) {
        $score = Get-TweakScore $tweak $facts $load.Nivel
        if (-not $score) { continue }
        # Lo que deshiciste o dejaste sin marcar baja; lo que aceptás, sube.
        # Cuantas más decisiones tuyas vio, más pesa su opinión, hasta un 40 %.
        if ($trained) { $weight = [Math]::Min(0.4, [int]$model.Ejemplos / 60); $score = (1 - $weight) * $score + 100 * $weight * (Get-ModelChance $model (Get-TweakFeatures $tweak $load.Nivel)) }
        if ($score -lt 45) { continue }
        [pscustomobject]@{ Tipo = 'Ajuste'; Id = $tweak.Id; Grupo = $tweak.Grupo; Nombre = $tweak.Nombre; Costo = $tweak.Costo; Admin = $tweak.Admin; Puntaje = [int]$score; Marcado = $score -ge 60; Elemento = $null }
    })
    $plan = @($plan | Sort-Object Puntaje -Descending)
    if (-not (Get-Settings).DormirFondo) {
        $plan = @([pscustomobject]@{ Tipo = 'Dormir'; Id = 'dormir'; Grupo = 'Segundo plano'; Nombre = 'Dormir lo que no uso'; Costo = 'Los programas sin ventana a la vista trabajan al mínimo, sin cerrarse. Al abrirlos se despiertan.'; Admin = $false; Puntaje = 90; Marcado = 'dormir' -notin (Get-OptimizerState).Rechazados; Elemento = $null }) + $plan
    }
    $settings = Get-Settings
    if (-not $settings.OptimizarSolo) {
        $plan += [pscustomobject]@{ Tipo = 'Solo'; Id = 'solo'; Grupo = 'Segundo plano'; Nombre = 'Revisar la carga cada tanto y aligerarla'; Costo = 'Para que dure: miro cada dos minutos y, si algo carga la PC, lo pongo a trabajar al mínimo. Me quedo en la bandeja.'; Admin = $false; Puntaje = 85
                                   Marcado = [bool]$settings.Bandeja -and 'solo' -notin (Get-OptimizerState).Rechazados; Elemento = $null }
    }
    if (-not $settings.CerrarSinUso) {
        $plan += [pscustomobject]@{ Tipo = 'Cerrar'; Id = 'cerrar'; Grupo = 'Segundo plano'; Nombre = 'Cerrar lo que no uso'; Costo = 'Los que no tienen ventana y no usás hace una semana. Nunca impresoras, la nube, descargas ni algo abierto. Te aviso cuáles.'; Admin = $false; Puntaje = 84
                                   Marcado = [bool]$settings.OptimizarSolo -and 'cerrar' -notin (Get-OptimizerState).Rechazados; Elemento = $null }
    }
    $plan += @(Get-LimitPlan)
    $plan += @($startup | Where-Object { $_ -and $_.Encendido -and $_.Sobra -and -not $_.Cuidado } | ForEach-Object {
        [pscustomobject]@{ Tipo = 'Arranque'; Id = "arranque|$($_.Id)"; Grupo = 'Arranque'; Nombre = "Que $($_.Nombre) no se abra solo"; Costo = $_.Motivo; Admin = $_.Admin; Puntaje = 80; Marcado = $true; Elemento = $_ }
    })
    $tips = New-Object Collections.Generic.List[string]
    $waiting = @($tweaks | Where-Object { $_.FaltaReiniciar } | ForEach-Object { $_.Nombre })
    if ($waiting.Count) { $tips.Add("Reiniciá la compu para que se noten estos cambios: $($waiting -join ', ').") }
    elseif ($facts.Encendida -ge 7) { $tips.Add("Reiniciá la compu: hace $($facts.Encendida) días que no se apaga del todo.") }
    if ($facts.DiscoLibre -lt 15) { $tips.Add('Liberá espacio con «Limpieza a fondo», en Limpieza: con el disco lleno, Windows se arrastra.') }
    if ($facts.Disco -eq 'Disco rígido') { $tips.Add('Pasar Windows a un SSD acelera más que todos los ajustes juntos.') }
    elseif ($facts.Ram -le 4.5GB) { $tips.Add('Sumar memoria es lo que más se va a notar.') }
    foreach ($limit in @($facts.Limites | Where-Object { $_ -and $_.Estado -eq 'Mirar' })) { $tips.Add("$($limit.Que) $($limit.Arreglo)") }
    foreach ($hog in @(Get-BackgroundHogs | Select-Object -First 2)) {
        $tips.Add($(switch ($hog.Que) {
            'memoria' { "$($hog.Nombre) ocupa $(Format-Size $hog.Bytes) de memoria aunque no lo uses. Si no lo necesitás, cerralo o quitalo de los que se abren solos." }
            'disco' { "$($hog.Nombre) usa el disco sin parar cuando no estás. Si no lo dejás trabajando a propósito, fijate si lo necesitás." }
            default { "$($hog.Nombre) usa $($hog.Cpu) % del procesador cuando no estás. Si no lo dejás trabajando a propósito, fijate si lo necesitás." }
        }))
    }
    [pscustomobject]@{ Puntaje = Get-TuneScore $load.Puntos @($plan | Where-Object { $_.Marcado }).Count; Hechos = $facts; Carga = $load; Plan = $plan; Consejos = $tips.ToArray(); ConIA = [bool]$trained; Instalada = Test-AIInstalled; Ajustes = $tweaks }
}

# Aplica lo elegido del plan. $plan es todo lo que se ofreció, para que la IA aprenda también de lo que no quisiste.
function Invoke-SystemPlan($plan, [string[]]$ids, [int]$level, $progress) {
    $tweaks = @($plan | Where-Object { $_.Tipo -eq 'Ajuste' })
    $done = @(Invoke-Tweaks @($tweaks | Where-Object { $_.Id -in $ids } | ForEach-Object { $_.Id }) $progress)
    $items = @($plan | Where-Object { $_.Tipo -eq 'Arranque' -and $_.Id -in $ids } | ForEach-Object { $_.Elemento })
    if ($items.Count) {
        $done += @(Disable-StartupItems $items | ForEach-Object { [pscustomobject]@{ Id = ''; Nombre = $_.Nombre; Ok = $_.Ok; Motivo = [string]$_.Error; Reinicio = '' } })
    }
    # Si no diste permiso no es un rechazo: solo cuenta lo que se llegó a hacer.
    if (@($done | Where-Object { $_.Ok }).Count) { Register-TweakDecision $tweaks $ids $level }
    return $done
}

# De 0 a 100: baja por lo que pesa en esta PC (hasta 50) y por lo que falta mejorar (hasta 40). No es una medida de velocidad.
function Get-TuneScore([int]$points, [int]$missing) { 100 - [Math]::Min(50, 5 * $points) - [Math]::Min(40, 4 * $missing) }

# ---------------------------------------------------------------- Qué programas se frenan y cuáles no

# Pantalla completa, pero no son juegos.
$notGames = '^(chrome|msedge|firefox|opera|opera_gx|brave|vivaldi|iexplore|vlc|mpc-hc.*|mpc-be.*|potplayer.*|kodi|plex.*|stremio.*|netflix|spotify|powerpnt|winword|excel|outlook|ms-teams|teams|zoom|slack|mstsc|anydesk|teamviewer|parsecd|rustdesk|explorer|applicationframehost|searchhost|lockapp|obs64|code|devenv|photoshop|illustrator|premiere.*|afterfx|resolve|blender|wallpaper(32|64)|steam|steamwebhelper|epicgameslauncher|battle\.net|cleaniaapp|nitrosweep|powershell|pwsh|windowsterminal|vmware.*|virtualbox.*|vmconnect|lightshot|sharex|greenshot|snagit.*|picpick|flameshot|screenpresso|gyazo.*|snippingtool|screenclippinghost|screensketch)$'
# Con un juego abierto se siguen necesitando: tiendas, voz, grabación, sonido, música, placa de video, periféricos, antitrampas y antivirus.
$gameFriends = '^(.*launcher.*|playnite.*|heroic.*|itch|rockstar.*|socialclub.*|amazon games.*|steam.*|gameoverlayui.*|epic.*|eos.*|battle\.net.*|agent|riot.*|valorant.*|ea(desktop|background.*|launcher|app)?|origin.*|ubisoft.*|upc|uplay.*|gog.*|galaxy.*|xbox.*|gaming.*|gamebar.*|gameinput.*|discord.*|teamspeak.*|ts3client.*|mumble|obs.*|streamlabs.*|medal.*|spotify|nv.*|nvidia.*|amd.*|radeon.*|atie.*|igfx.*|intel.*|rtss.*|msiafterburner|lghub.*|lcore|razer.*|rz.*|steelseries.*|corsair.*|icue.*|hyperx.*|ngenuity.*|logi.*|joytokey|ds4windows|rewasd.*|rtk.*|realtek.*|nahimic.*|voicemeeter.*|audio.*|easyanticheat.*|beservice.*|battleye.*|vgc|vgtray|vgk|faceit.*|esea.*|msmpeng|parsec.*|sunshine|virtualdesktop.*|vr.*|oculus.*|ovr.*|cleaniaapp)$'

# Las ventanas de las tiendas son navegadores enteros: durante la partida nadie las mira. La tienda en sí, sus descargas y la nube siguen igual.
$gameShells = '^(steamwebhelper|epicwebhelper|battle\.net helper|galaxyclient helper|uplaywebcore|upcwebcore|eacefsubprocess|qtwebengineprocess|socialclubhelper|riotclientuxrender)$'

# Ayudantes de Windows que se pueden frenar sin que se note. El escritorio, el sonido, el teclado y todo lo demás de Windows no se toca.
$windowsHelpers = '^(searchhost|searchapp|searchui|startmenuexperiencehost|widgets|widgetservice|widgetboard|phoneexperiencehost|yourphone.*|crossdevice(service|resume)|backgroundtaskhost|onedrive.*|onedrivesetup|compattelrunner|mobsync|useroobebroker|copilot.*|aihost|msteams.*)$'

# ---------------------------------------------------------------- Dormir lo que no se usa

$sleepFile = Join-Path $dataFolder 'dormidos.txt'
# Trabajan a propósito sin que los mires: frenarlos sería romper lo que les pediste. También los que avisan cosas en el momento.
$workers = '^(fdm|.*download.*|.*forge.*|.*diffusion.*|.*render.*|.*encod.*|tabtip.*|osk|defender.*|python.*|node|deno|bun|ruby|perl|php|java|javaw|ffmpeg.*|comfyui.*|ollama.*|lm studio|lmstudio|koboldcpp.*|llama.*|stable.*|blender.*|handbrake.*|resolve|fusion.*|adobe.*|premiere.*|afterfx|photoshop|lightroom.*|media encoder|audacity|reaper|fl64|ableton.*|davinci.*|unity.*|unrealeditor.*|godot.*|devenv|msbuild|vbcscompiler|cl|link|cargo|rustc|gcc|g\+\+|clang.*|gradle.*|dotnet|docker.*|com\.docker.*|wsl.*|vmware.*|vmmem.*|vmwp|virtualbox.*|vbox.*|qemu.*|7z.*|winrar|rar|robocopy|rsync|qbittorrent|utorrent|bittorrent|transmission.*|deluge.*|jdownloader.*|idman|aria2c|megasync|googledrivefs|dropbox.*|onedrive.*|nextcloud|syncthing.*|.*backup.*|veeam.*|macrium.*|reflect.*|acronis.*|setup.*|.*installer.*|msiexec|winget|claude.*|code|cursor|windsurf|git.*|bash|sh|cmd|powershell|pwsh|conhost|openconsole|windowsterminal|.*vpn.*|wireguard|tailscale.*|warp.*|whatsapp.*|telegram.*|signal|slack|ms-teams|teams|zoom.*|skype.*|anydesk|teamviewer.*|rustdesk|vlc|foobar2000|itunes|applemusic.*|deezer|tidal.*|aimp|musicbee|wallpaper.*|rainmeter|autohotkey.*|powertoys.*|sharex|keepass.*|bitwarden|1password.*|nvda|jaws|.*antivirus.*|avast.*|avg.*|avp.*|bdagent|mbam.*|ekrn|egui)$'
# La impresora, el escáner y la nube trabajan cuando les toca, no cuando los mirás.
$printers = '^(.*print.*|.*spool.*|splwow64|hp(scan|ews|network|wuschd|smart|dj|lj|officejet|laserjet).*|hpqt.*|.*epson.*|e_[a-z0-9]+|escndl|eeventmanager|.*canon.*|cnm.*|cnq.*|ijplm.*|brother.*|br(ctrlcntr|statmon|stmon|mfimon|yns|ccm).*|.*lexmark.*|lxk.*|.*kyocera.*|.*ricoh.*|.*pantum.*|.*xerox.*|.*scan(ner|snap).*)$'
$clouds = '^(icloud.*|appledav.*|applephoto.*|boxdrive|box|boxsync|pcloud|mega.*|google ?drive.*|tresorit|seafile.*|resilio.*|btsync|owncloud|cryptomator|koofr.*|protondrive.*|proton ?drive.*|filen.*|amazonphotos|amazondrive|yandexdisk.*|s3drive|rclone|raidrive|insync)$'
$sleepKeep = "$($gameFriends)|$workers|$printers|$clouds"
# Los que trabajan fuerte sin ventana (un emulador, un compilador, una conversión) no se frenan: ceden el turno a lo que estás usando. Estos, ni eso.
$yieldNever = "$($gameFriends)|$printers|^(python|ollama|llama|koboldcpp|lm ?studio|comfyui|stable|.*diffusion|.*forge)"
# Avisan cosas en el momento, o manejan un aparato o un atajo: de entrada se los deja despiertos.
$tellers = 'mail|outlook|olk|thunderbird|calend|alarm|clock|remind|todo|notif|chat|messenger|sync|cloud|phone'
$holders = 'shot|captur|snip|clip|ditto|hotkey|keyboard|mouse|macro|flow|everything|monitor|display|fan|light'

# ---- La IA decide a quién conviene dormir. Nunca elige sobre lo de $sleepKeep ni lo de Windows: eso es fijo.

# Punto de partida, por lo que el programa es. Desde ahí la IA corrige con lo que pasa de verdad en esta PC.
function Get-SleepStart([string]$name, [string]$company) {
    if ($name -match '(?i)updat|crash|telemetry|report') { return @(95, 'Busca versiones o informa fallas') }
    if ($name -match "(?i)$windowsHelpers") { return @(90, 'Ayudante de Windows') }
    if ($name -match '(?i)^(chrome|msedge.*|brave|firefox|opera.*|vivaldi)$') { return @(85, 'Navegador sin ventana a la vista') }
    if ($name -match "(?i)$tellers") { return @(35, 'Avisa cosas en el momento') }
    if ($name -match "(?i)$holders") { return @(45, 'Responde a un atajo o maneja un aparato') }
    return @(70, 'Sin ventana a la vista')
}

function Get-SleepFeatures([string]$name, [string]$path, [string]$company) {
    $place = if ($path -like '*\WindowsApps\*') { 'tienda' } elseif ($path -like '*\AppData\*') { 'usuario' } elseif ($path -like '*\Program Files*') { 'programas' } else { 'otra' }
    @('do', "do:$($name.ToLowerInvariant())", "do-empresa:$($company.ToLowerInvariant())", "do-lugar:$place")
}

function Get-ProgramCompany([string]$path) { try { ([string][Diagnostics.FileVersionInfo]::GetVersionInfo($path).CompanyName).Trim() } catch { '' } }

# $null si la IA local no está instalada: entonces decide solo el punto de partida.
function Get-SleepModel { if (Test-AIInstalled) { $model = (Get-Learning).Modelo.Dormir; if ($model -is [hashtable]) { $model } else { @{ Pesos = @{}; Ejemplos = 0; Veces = @{} } } } }

# $band es la franja del día: hay programas que se usan seguido a la mañana y nunca a la noche.
function Get-SleepDecision([string]$name, [string]$path, $model, $settings, [int]$band = [Math]::Floor((Get-Date).Hour / 6)) {
    if ($name -in @($settings.DormirNo)) { return [pscustomobject]@{ Dormir = $false; Puntaje = 0; Motivo = 'Lo elegiste vos' } }
    if ($name -in @($settings.DormirSi)) { return [pscustomobject]@{ Dormir = $true; Puntaje = 100; Motivo = 'Lo elegiste vos' } }
    $company = Get-ProgramCompany $path
    $score, $why = Get-SleepStart $name $company
    $chance = $score / 100.0
    if ($model) {
        # De uno nuevo opina también por otros parecidos. Después manda lo que pasó con ese programa, primero en general y más fino en esta franja.
        if ([int]$model.Ejemplos -ge $script:tweakModelMin) { $chance = 0.75 * $chance + 0.25 * (Get-ModelChance $model (Get-SleepFeatures $name $path $company)) }
        $key = $name.ToLowerInvariant(); $times = $model.Veces
        if ($times -is [hashtable] -and ($times["$key|si"] -or $times["$key|no"])) {
            $yes = [double]$times["$key|si"]; $no = [double]$times["$key|no"]
            $chance = (3 * $chance + $yes) / (3 + $yes + $no)
            $chance = (4 * $chance + [double]$times["$key|$band|si"]) / (4 + [double]$times["$key|$band|si"] + [double]$times["$key|$band|no"])
            $total = [Math]::Max(1, [int][Math]::Round($yes + $no)); $why = "No lo necesitaste $([Math]::Min($total, [int][Math]::Round($yes))) de $total $(if ($total -eq 1) { 'vez' } else { 'veces' })"
        }
    }
    [pscustomobject]@{ Dormir = $chance -ge 0.5; Puntaje = [int][Math]::Round(100 * $chance); Motivo = $why }
}

# Aprende de lo que pasó: despertarlo enseguida o encontrarlo trabajando va en contra; horas sin usarse, a favor. Lo viejo pesa cada vez menos.
function Register-SleepNotes([string[]]$notes, [int]$band = [Math]::Floor((Get-Date).Hour / 6)) {
    if (-not (Test-AIInstalled)) { return }
    $learning = Get-Learning; $model = $learning.Modelo.Dormir
    foreach ($note in $notes) {
        $kind, $name, $path = $note.Split([char[]]'|', 3); $good = $kind -eq 'descanso'
        $model = Update-Model $model (Get-SleepFeatures $name $path (Get-ProgramCompany $path)) $good
        if ($model.Veces -isnot [hashtable] -or $model.Veces.Count -gt 1200) { $model.Veces = @{} }
        foreach ($key in $name.ToLowerInvariant(), "$($name.ToLowerInvariant())|$band") {
            $model.Veces["$key|si"] = [Math]::Round(0.97 * [double]$model.Veces["$key|si"] + [int]$good, 2)
            $model.Veces["$key|no"] = [Math]::Round(0.97 * [double]$model.Veces["$key|no"] + [int](-not $good), 2)
        }
    }
    $learning.Modelo.Dormir = $model
    Save-Learning $learning
}

# Qué es cada programa abierto y qué se hace con él. Solo mira. Con $video también dice cuánto usa de la placa: tarda un segundo más.
function Get-ProcessReport([int]$seconds = 3, [bool]$video = $false) {
    $programs = @([ProcessBoard]::Measure(1000 * $seconds, $video))
    $visible = [Sleeper]::Visible(); $sleeping = [Sleeper]::Names; $model = Get-SleepModel; $settings = Get-Settings
    $rows = foreach ($program in $programs) {
        $name = $program.Name; $path = $program.File
        $state = if ($name -in $sleeping) { 'Dormido' } elseif (-not $path -or ($path.StartsWith($windowsPrefix, [StringComparison]::OrdinalIgnoreCase) -and $name -notmatch "(?i)$windowsHelpers")) { 'Lo necesita Windows' }
                 elseif (-not $program.Mine) { 'Es un servicio' } elseif ($visible.Contains($name)) { 'En uso' } elseif ($name -match "(?i)$sleepKeep") { 'Lo dejo trabajar' } else { 'Sin usar' }
        $decision = if ($state -in 'Dormido', 'En uso', 'Sin usar' -and $name -notmatch "(?i)$sleepKeep") { Get-SleepDecision $name $path $model $settings } else { $null }
        if ($state -eq 'Sin usar' -and -not $decision.Dormir) { $state = 'Lo dejo despierto' }
        [pscustomobject]@{ Proceso = $name; Nombre = $program.Title; Estado = $state; Decision = $decision; Cpu = [double]$program.Cpu; Bytes = [long]$program.Memory; Disco = [double]$program.Disk; Placa = [double]$program.Gpu
                           Procesos = $program.Count; Clase = $program.Kind; Icono = $program.Icon }
    }
    @($rows) | Sort-Object @{ Expression = { [Math]::Round($_.Cpu, 1) }; Descending = $true }, @{ Expression = 'Bytes'; Descending = $true }
}

# Cuánto pesa todo junto. Lo de la propia app no cuenta: mientras mide, trabaja.
function Get-PcLoad($programs) {
    $sum = { param($rows, $field) [double](@($rows) | Measure-Object $field -Sum).Sum }
    $others = @($programs | Where-Object { $_ -and $_.Proceso -notin 'CleanIAApp', 'powershell' }); $windows = @($others | Where-Object { $_.Clase -eq 'Windows' }); $rest = @($others | Where-Object { $_.Clase -ne 'Windows' })
    @{ Cpu = & $sum $others 'Cpu'; Disco = & $sum $others 'Disco'; Libre = [GameBooster]::FreeMemory()
       WindowsCpu = & $sum $windows 'Cpu'; WindowsBytes = [long](& $sum $windows 'Bytes'); TuyosCpu = & $sum $rest 'Cpu'; TuyosBytes = [long](& $sum $rest 'Bytes') }
}

# Cada cuánto y con qué fuerza se duerme lo que no se usa. Tranquila: a los cinco minutos sin usarse, y solo se pide memoria si queda poca.
# Con un programa pesado adelante (un juego sin modo juego, un editor de video) o con la PC cargada, enseguida. $heavy: el nombre del pesado.
function Get-SweepPlan([bool]$auto, [string]$heavy, [int]$memory, [double]$background, [bool]$weak = [Sleeper]::Weak, [double]$up = [Sleeper]::SinceLogon()) {
    # La cuenta está en C#: es la misma que usa el guardián de la bandeja.
    $plan = [Sleeper]::Plan($auto, $heavy, $memory, $background, $weak, $up)
    return @{ Minutos = $plan.Minutes; Apretar = $plan.Tight; Motivo = $plan.Why }
}

# ---- Cerrar lo que no se usa: lo decide y lo hace Sleeper.CloseUnused. Acá queda anotado y se aprende de lo que pasó.

function Get-ClosedPrograms { $state = Get-OptimizerState; if ($state.Cerrados -is [hashtable]) { $state.Cerrados } else { @{} } }

# Cada renglón es nombre|ruta|memoria|días. El que se cerró en tres días distintos vuelve siempre solo: se lo saca del arranque, una única vez.
function Register-ClosedPrograms([string[]]$lines, [DateTime]$now = (Get-Date)) {
    $lines = @($lines | Where-Object { $_ }); if (-not $lines.Count) { return }
    $state = Get-OptimizerState; if ($state.Cerrados -isnot [hashtable]) { $state.Cerrados = @{} }
    $today = $now.ToString('yyyy-MM-dd'); $again = @()
    $done = @(foreach ($line in $lines) {
        $name, $path, $bytes, $days = $line -split '\|'; $title = Get-FileTitle $path $name
        Write-CleanupLog 'Programa cerrado' $title 0 "hace $days días que no lo usabas; ocupaba $(Format-Size ([long]$bytes))"
        $entry = $state.Cerrados[$name]; if ($entry -isnot [hashtable]) { $entry = $state.Cerrados[$name] = @{ Dias = @(); Hoy = 0; Ruta = $path; Arranque = $false } }
        if ($today -in @($entry.Dias)) { $entry.Hoy = 1 + [int]$entry.Hoy } else { $entry.Dias = @(@($entry.Dias | Where-Object { $_ }) + $today | Select-Object -Last 10); $entry.Hoy = 1 }
        if (@($entry.Dias).Count -ge 3 -and -not $entry.Arranque) { $entry.Arranque = $true; $again += $path }
        [pscustomobject]@{ Nombre = $title; Bytes = [long]$bytes; Dias = [int]$days; Arranque = $false }
    })
    Write-Json $optimizerFile $state
    if ($again.Count) {
        $items = @(Get-StartupItems @() | Where-Object { -not $_.Admin -and $_.Programa -in $again -and $_.Encendido })
        if ($items.Count) { [void](Disable-StartupItems $items) }
    }
    $done
}

# A quién no cerrar: lo que elegiste dejar despierto y lo que hoy ya se cerró dos veces y volvió, que lo abre algo que lo necesita.
function Get-NeverClose([DateTime]$now = (Get-Date)) {
    $today = $now.ToString('yyyy-MM-dd'); $closed = Get-ClosedPrograms
    @(@((Get-Settings).DormirNo) + @($closed.Keys | Where-Object { [int]$closed[$_].Hoy -ge 2 -and @($closed[$_].Dias)[-1] -eq $today }) | Where-Object { $_ })
}

# ---------------------------------------------------------------- Optimizador automático

# Lo único que puede cambiar solo: nada de esto quita una función, cambia cómo se ve Windows ni pide permiso. El resto espera tu visto bueno.
$autoTweaks = 'modo-juego', 'grabacion', 'apps-solas', 'publicidad', 'sugerencias', 'recomendados', 'destacados', 'opinion', 'a-medida',
    'espera-inicio', 'menus', 'entrega', 'edge', 'compatibilidad', 'turnos', 'red-ventana', 'cache-servidor', 'modo-energia', 'trim', 'mantenimiento'
# En una PC con pocos recursos y cargada, además, lo que es solo adorno: se nota al mover ventanas y no se pierde ninguna función.
$weakTweaks = 'transparencias', 'efectos'
function Test-AutoTweak([string]$id, [bool]$weak = [Sleeper]::Weak, [int]$level = 0) { $id -in $autoTweaks -or ($weak -and $level -ge 1 -and $id -in $weakTweaks) }

function Get-OptimizerState {
    $state = Read-Json $optimizerFile @{}
    foreach ($name in 'Rechazados', 'Aplicados', 'Muestras', 'Puntajes') { $state[$name] = @($state[$name] | Where-Object { $_ }) }
    return $state
}

# Lo que deshiciste no se vuelve a poner solo nunca más.
function Add-TweakRejection([string[]]$ids) {
    if (-not @($ids).Count) { return }
    $state = Get-OptimizerState
    $state.Rechazados = @(@($state.Rechazados) + $ids | Select-Object -Unique)
    Write-Json $optimizerFile $state
}

# Una vez por día, con la compu enchufada y sin tocar por diez minutos. $idle: segundos sin uso, o -1 si no se sabe.
function Test-OptimizeDue($settings, [int]$idle, [bool]$battery) {
    if (-not $settings.OptimizarSolo -or $battery -or $idle -lt 600) { return $false }
    $last = (Get-OptimizerState).Fecha
    return -not $last -or ((Get-Date) - [DateTime]::Parse($last)).TotalHours -ge 24
}

function Test-StillIdle { try { [Presence]::IdleSeconds() -ge 60 -and -not [Presence]::IsBusy() } catch { $false } }

# Qué programas cargan la PC cuando está libre: procesador, disco, o mucha memoria sin tener una ventana. Solo los que se notan.
function Get-ProcessSample([int]$seconds = 5) {
    $big = [Math]::Max(700MB, 0.06 * [GameBooster]::TotalMemory())
    foreach ($program in [ProcessBoard]::Measure(1000 * $seconds, $false)) {
        if ($program.Name -in 'CleanIAApp', 'powershell') { continue }
        $cpu = [Math]::Round($program.Cpu, 1); $heavy = $program.Kind -eq 'Fondo' -and $program.Memory -ge $big; $disk = $program.Disk -ge 1MB
        if ($cpu -ge 3 -or $heavy -or $disk) { @{ Nombre = $program.Name; Titulo = $program.Title; Cpu = $(if ($cpu -ge 3) { $cpu } else { 0 }); Bytes = $(if ($heavy) { [long]$program.Memory } else { 0L }); Disco = $(if ($disk) { [long]$program.Disk } else { 0L }) } }
    }
}

# Los que aparecen en al menos tres de los últimos análisis. Uno solo puede ser una tarea suelta.
function Get-BackgroundHogs {
    $seen = @{}
    foreach ($sample in (Get-OptimizerState).Muestras) { foreach ($program in @($sample.Programas | Where-Object { $_ })) { $name = [string]$program.Nombre; if (-not $seen[$name]) { $seen[$name] = New-Object Collections.Generic.List[object] }; $seen[$name].Add($program) } }
    $found = foreach ($name in $seen.Keys) {
        # Uno por programa: lo que más se nota primero.
        foreach ($kind in @('procesador', 'Cpu'), @('memoria', 'Bytes'), @('disco', 'Disco')) {
            $values = @($seen[$name] | ForEach-Object { [double]$_[$kind[1]] } | Where-Object { $_ -gt 0 })
            if ($values.Count -lt 3) { continue }
            $average = ($values | Measure-Object -Average).Average; $title = [string]@($seen[$name] | ForEach-Object { $_.Titulo } | Where-Object { $_ })[-1]
            [pscustomobject]@{ Nombre = $(if ($title) { $title } else { $name }); Que = $kind[0]; Veces = $values.Count; Cpu = $(if ($kind[0] -eq 'procesador') { [int][Math]::Round($average) } else { 0 }); Bytes = $(if ($kind[0] -eq 'procesador') { 0L } else { [long]$average }) }
            break
        }
    }
    @($found) | Where-Object { $_ } | Sort-Object Cpu, Bytes -Descending
}

# ---- Lo que carga la PC día tras día

# Cada dos minutos se anota qué programas de fondo estaban trabajando, con la PC en reposo o en uso. Una vez es una tarea suelta; casi siempre, varios
# días seguidos, es una carga: ahí conviene un límite que quede, no frenarlo un rato.
$loadFile = Join-Path $dataFolder 'carga.json'
function Get-LoadDiary { $diary = Read-Json $loadFile @{}; if ($diary.Dias -isnot [hashtable]) { $diary.Dias = @{} }; [void](Get-WeekDays $diary); $diary }

# El resumen de cada día, para el informe semanal: tres semanas, así se puede comparar una con la anterior. La primera vez sale de lo que ya había.
function Get-WeekDays([hashtable]$diary) {
    if ($diary.Semana -isnot [hashtable]) {
        $diary.Semana = @{}
        foreach ($key in @($diary.Dias.Keys)) {
            $day = $diary.Dias[$key]; $new = $diary.Semana[$key] = New-WeekDay; $new.Veces = [int]$day.Reposo + [int]$day.Uso
            foreach ($name in @($day.Programas.Keys)) { $one = $day.Programas[$name]; $new.Cpu += [double]$one.Cpu; $new.Programas[$name] = @{ Titulo = [string]$one.Titulo; Ruta = [string]$one.Ruta; Mio = [bool]$one.Mio; Veces = [int]$one.Reposo + [int]$one.Uso; Cpu = [double]$one.Cpu } }
        }
    }
    $diary.Semana
}
function New-WeekDay { @{ Veces = 0; Cpu = 0.0; Memoria = 0; ConMemoria = 0; Duermen = 0; Liberada = 0L; Programas = @{} } }
function Get-WeekDay([hashtable]$diary, [DateTime]$now) {
    $days = Get-WeekDays $diary; $key = $now.ToString('yyyy-MM-dd')
    if ($days[$key] -isnot [hashtable]) { $days[$key] = New-WeekDay; $oldest = $now.AddDays(-21).ToString('yyyy-MM-dd'); foreach ($day in @($days.Keys)) { if ($day -le $oldest) { $days.Remove($day) } } }
    $days[$key]
}
function Add-WeekReleased([hashtable]$diary, [long]$bytes, [DateTime]$now = (Get-Date)) { if ($bytes -gt 0) { $day = Get-WeekDay $diary $now; $day.Liberada = [long]$day.Liberada + $bytes } }

# $front: el proceso que está adelante, que trabaja porque lo estás usando.
function Add-LoadSample([hashtable]$diary, $programs, [bool]$idle, [string]$front, [DateTime]$now = (Get-Date), [int]$memory = -1, [int]$asleep = 0) {
    $week = Get-WeekDay $diary $now; $week.Veces++; $week.Duermen += $asleep; if ($memory -ge 0) { $week.Memoria += $memory; $week.ConMemoria++ }
    $key = $now.ToString('yyyy-MM-dd'); $when = if ($idle) { 'Reposo' } else { 'Uso' }
    if ($diary.Dias[$key] -isnot [hashtable]) {
        $diary.Dias[$key] = @{ Reposo = 0; Uso = 0; Programas = @{} }
        $oldest = $now.AddDays(-7).ToString('yyyy-MM-dd'); foreach ($day in @($diary.Dias.Keys)) { if ($day -le $oldest) { $diary.Dias.Remove($day) } }
    }
    $today = $diary.Dias[$key]; $today[$when] = 1 + [int]$today[$when]
    foreach ($program in $programs) {
        if (($program.Cpu -lt 2 -and $program.Disk -lt 2MB) -or $program.Name -eq $front -or $program.Name -in 'CleanIAApp', 'powershell') { continue }
        $entry = $today.Programas[$program.Name]
        if ($entry -isnot [hashtable]) { $entry = $today.Programas[$program.Name] = @{ Titulo = $program.Title; Ruta = $program.File; Mio = $program.Mine; Reposo = 0; Uso = 0; Cpu = 0.0; Disco = 0.0 } }
        $entry[$when] = 1 + [int]$entry[$when]; $entry.Cpu = [Math]::Round([double]$entry.Cpu + $program.Cpu, 1); $entry.Disco = [Math]::Round([double]$entry.Disco + $program.Disk)
        $row = $week.Programas[$program.Name]; if ($row -isnot [hashtable]) { $row = $week.Programas[$program.Name] = @{ Titulo = $program.Title; Ruta = $program.File; Mio = $program.Mine; Veces = 0; Cpu = 0.0 } }
        $row.Veces++; $row.Cpu = [Math]::Round([double]$row.Cpu + $program.Cpu, 1); $week.Cpu = [Math]::Round([double]$week.Cpu + $program.Cpu, 1)
    }
}

# Lo que hace la app con ese programa, para decirlo en el informe.
function Get-LoadAction($program, $settings, $family = @()) {
    if ($program.Ruta -and $program.Ruta -in @($settings.Limitados | ForEach-Object { $_.Ruta })) { return 'Tiene un límite' }
    if (-not $program.Mio -or -not $program.Ruta -or $program.Ruta.StartsWith($windowsPrefix, [StringComparison]::OrdinalIgnoreCase)) { return 'Es del sistema: no lo toco' }
    if ($program.Proceso -in $family -or $program.Proceso -match "(?i)$yieldNever") { return 'Lo dejo trabajar' }
    if ($settings.DormirFondo -and $program.Proceso -notmatch "(?i)$sleepKeep") { return 'Lo duermo si no lo usás' }
    if ($settings.OptimizarSolo -and $settings.DormirFondo) { return 'Te cede el paso' }
    'Lo dejo trabajar'
}

# La semana y la anterior, todo medido. Solo se comparan si las dos tienen al menos tres días y cien miradas: con menos, la diferencia es casualidad.
function Get-WeekReport([hashtable]$diary, $settings = (Get-Settings), [DateTime]$now = (Get-Date), $family = @()) {
    $days = Get-WeekDays $diary; $start = $now.AddDays(-7).ToString('yyyy-MM-dd'); $before = $now.AddDays(-14).ToString('yyyy-MM-dd'); $today = $now.ToString('yyyy-MM-dd')
    $sum = {
        param($keys)
        $all = @{ Dias = 0; Veces = 0; Cpu = 0.0; Memoria = 0; ConMemoria = 0; Duermen = 0; Liberada = 0L }
        foreach ($key in $keys) { $all.Dias++; foreach ($name in 'Veces', 'Cpu', 'Memoria', 'ConMemoria', 'Duermen', 'Liberada') { $all[$name] += $days[$key][$name] } }
        $all.Fondo = [Math]::Round($all.Cpu / [Math]::Max(1, $all.Veces), 1); $all.Ocupada = if ($all.ConMemoria) { [int]($all.Memoria / $all.ConMemoria) } else { -1 }; $all
    }
    $mine = @($days.Keys | Where-Object { $_ -gt $start -and $_ -le $today }); $this = & $sum $mine; $last = & $sum @($days.Keys | Where-Object { $_ -gt $before -and $_ -le $start })
    $programs = @{}
    foreach ($key in $mine) {
        foreach ($name in @($days[$key].Programas.Keys)) {
            $one = $days[$key].Programas[$name]; if (-not $programs[$name]) { $programs[$name] = @{ Titulo = ''; Ruta = ''; Mio = $true; Veces = 0; Cpu = 0.0; Dias = 0 } }
            $all = $programs[$name]; $all.Dias++; $all.Veces += [int]$one.Veces; $all.Cpu += [double]$one.Cpu; if ($one.Titulo) { $all.Titulo = [string]$one.Titulo }; if ($one.Ruta) { $all.Ruta = [string]$one.Ruta }; $all.Mio = [bool]$one.Mio
        }
    }
    $list = @(foreach ($name in $programs.Keys) {
        $one = $programs[$name]; $row = [pscustomobject]@{ Proceso = $name; Nombre = $(if ($one.Titulo) { $one.Titulo } else { $name }); Ruta = $one.Ruta; Mio = $one.Mio; Dias = $one.Dias; Peso = [Math]::Round($one.Cpu / [Math]::Max(1, $this.Veces), 1); Presente = [int](100 * $one.Veces / [Math]::Max(1, $this.Veces)); Hago = '' }
        $row.Hago = Get-LoadAction $row $settings $family; $row
    })
    $closed = 0; $saved = (Get-OptimizerState).Cerrados
    if ($saved -is [hashtable]) { foreach ($one in $saved.Values) { if (@($one.Dias | Where-Object { $_ -gt $start }).Count) { $closed++ } } }
    [pscustomobject]@{ Dias = $this.Dias; Veces = $this.Veces; Fondo = $this.Fondo; Ocupada = $this.Ocupada; Liberada = [long]$this.Liberada; Duermen = [int][Math]::Round($this.Duermen / [Math]::Max(1, $this.ConMemoria)); Cerrados = $closed
                       Compara = $this.Dias -ge 3 -and $last.Dias -ge 3 -and $this.Veces -ge 100 -and $last.Veces -ge 100; FondoAntes = $last.Fondo; OcupadaAntes = $last.Ocupada
                       Programas = @($list | Where-Object { $_.Peso -ge 0.1 } | Sort-Object Peso -Descending | Select-Object -First 10) }
}

# Los números de la semana en palabras. Lo que cambió puede deberse a lo que hizo la persona, y se dice.
function Format-WeekReport($week) {
    if ($week.Veces -lt 15) { return 'Todavía no medí lo suficiente. Con «Optimizar solo» activado miro la carga cada dos minutos: en un rato ya hay algo para ver.' }
    $us = [Globalization.CultureInfo]::CurrentCulture
    $parts = @("Miré la carga $($week.Veces) veces en $($week.Dias) $(if ($week.Dias -eq 1) { 'día' } else { 'días' }). Los programas de fondo usaron en promedio el $($week.Fondo.ToString('0.#', $us)) % del procesador$(if ($week.Ocupada -ge 0) { ", con la memoria al $($week.Ocupada) %" }).")
    if ($week.Compara) {
        $parts += "La semana anterior fue $($week.FondoAntes.ToString('0.#', $us)) %$(if ($week.Ocupada -ge 0 -and $week.OcupadaAntes -ge 0) { " y la memoria estuvo al $($week.OcupadaAntes) %" }). También influye para qué usaste la PC."
    }
    if ($week.Duermen) { $parts += "En promedio $(if ($week.Duermen -eq 1) { 'dormía 1 proceso' } else { "dormían $($week.Duermen) procesos" })." }
    if ($week.Liberada -ge 50MB) { $parts += "Recuperé $(Format-Size $week.Liberada) de memoria de lo que no estabas usando, sumando todas las veces." }
    if ($week.Cerrados) { $parts += "Cerré $(if ($week.Cerrados -eq 1) { '1 programa que no usabas' } else { "$($week.Cerrados) programas que no usabas" })." }
    $parts -join ' '
}

# Los que estaban trabajando en un tercio de las veces que se miró, en tres días distintos o más.
function Get-ChronicLoad($diary) {
    $seen = @{}
    foreach ($day in $diary.Dias.Values) {
        foreach ($when in 'Reposo', 'Uso') {
            if ([int]$day[$when] -lt 15) { continue }
            foreach ($name in $day.Programas.Keys) {
                $entry = $day.Programas[$name]; if ([int]$entry[$when] -lt [int]$day[$when] / 3) { continue }
                if (-not $seen[$name]) { $seen[$name] = @{ Dias = @{}; Cuando = @{}; Veces = 0; Cpu = 0.0; Disco = 0.0; Entrada = $entry } }
                $seen[$name].Dias[$day] = $true; $seen[$name].Cuando[$when] = $true
                if ($seen[$name].Dias.Count -gt $seen[$name].Vistos) { $seen[$name].Vistos = $seen[$name].Dias.Count; $seen[$name].Veces += [int]$entry.Reposo + [int]$entry.Uso; $seen[$name].Cpu += [double]$entry.Cpu; $seen[$name].Disco += [double]$entry.Disco }
            }
        }
    }
    foreach ($name in $seen.Keys) {
        $one = $seen[$name]; if ($one.Dias.Count -lt 3) { continue }
        [pscustomobject]@{ Proceso = $name; Nombre = [string]$one.Entrada.Titulo; Ruta = [string]$one.Entrada.Ruta; Mio = [bool]$one.Entrada.Mio; Dias = $one.Dias.Count; Cpu = [Math]::Round($one.Cpu / [Math]::Max(1, $one.Veces), 1)
                           Disco = [long]($one.Disco / [Math]::Max(1, $one.Veces)); Cuando = $(if ($one.Cuando.Count -eq 2) { 'siempre' } elseif ($one.Cuando.Reposo) { 'en reposo' } else { 'mientras la usás' }) }
    }
}

# Se puede limitar lo tuyo que no trabaja a propósito. Windows, el antivirus, los servicios y lo que hace falta para jugar quedan como están.
function Test-CanLimit($load) {
    $load.Mio -and $load.Ruta -and $load.Proceso -notmatch "(?i)$sleepKeep" -and -not $load.Ruta.StartsWith($windowsPrefix, [StringComparison]::OrdinalIgnoreCase) -and (Test-CanQuiet $load.Proceso $load.Ruta '?:\')
}

function Get-LimitPlan {
    $limited = @((Get-Settings).Limitados | ForEach-Object { $_.Ruta }); $family = @(try { Get-ModelFamily } catch { })
    foreach ($load in @(Get-ChronicLoad (Get-LoadDiary) | Where-Object { $_.Ruta -notin $limited -and $_.Proceso -notin $family -and (Test-CanLimit $_) } | Sort-Object Cpu -Descending)) {
        $use = if ($load.Cpu -ge 2) { "usa $($load.Cpu) % del procesador" } else { 'no para de usar el disco' }
        [pscustomobject]@{ Tipo = 'Limite'; Id = "limite|$($load.Proceso)"; Grupo = 'Segundo plano'; Nombre = "Limitar $($load.Nombre)"; Costo = "De fondo $use casi todos los días. Sigue andando, pero cede el paso. Se saca en Herramientas, «Límite por programa»."
                           Admin = $false; Puntaje = 75; Marcado = "limite|$($load.Proceso)" -notin (Get-OptimizerState).Rechazados; Elemento = @{ Proceso = $load.Proceso; Nombre = $load.Nombre; Ruta = $load.Ruta; Solo = $true } }
    }
}

# Analiza con prioridad baja, aplica lo seguro y deja anotado el resto. Si volvés a usar la compu, no cambia nada y prueba otro día.
function Invoke-AutoOptimize {
    if (-not (Test-StillIdle)) { return }
    $programs = @(Get-ProcessSample)
    $tune = Get-SystemAnalysis @(Get-StartupItems @())
    if (-not (Test-StillIdle)) { return }
    $state = Get-OptimizerState
    # Lo que necesita permisos también, si Windows los da sin mostrar su cartel.
    $silent = -not (Test-ElevationPrompt)
    $safe = @($tune.Plan | Where-Object { $_.Tipo -eq 'Ajuste' -and $_.Marcado -and ($silent -or -not $_.Admin) -and (Test-AutoTweak $_.Id ([Sleeper]::Weak) $tune.Carga.Nivel) -and $_.Id -notin $state.Rechazados -and $_.Id -notin $state.Aplicados })
    $gone = 'Su programa ya no existe*'
    $dead = @($tune.Plan | Where-Object { $_.Tipo -eq 'Arranque' -and -not $_.Admin -and $_.Costo -like $gone -and $_.Id -notin $state.Aplicados })
    $done = @(if ($safe.Count) { Invoke-Tweaks @($safe | ForEach-Object { $_.Id }) $null })
    if ($dead.Count) { $done += @(Disable-StartupItems @($dead | ForEach-Object { $_.Elemento }) | ForEach-Object { [pscustomobject]@{ Nombre = $_.Nombre; Ok = $_.Ok } }) }
    # Los límites los pone la ventana, que es la que guarda los ajustes. Pocos por vez: así se nota cuál molestó, si alguno molesta.
    $limits = @($tune.Plan | Where-Object { $_.Tipo -eq 'Limite' -and $_.Marcado -and $_.Id -notin $state.Rechazados -and $_.Id -notin $state.Aplicados } | Select-Object -First 3)
    $names = @(@($done | Where-Object { $_.Ok } | ForEach-Object { $_.Nombre }) + @($limits | ForEach-Object { $_.Nombre }))
    # Una sola vez cada uno: si después aparece de nuevo como estaba, lo cambió alguien y se respeta.
    $state.Aplicados = @(@($state.Aplicados) + @($safe + $dead + $limits | ForEach-Object { $_.Id }) | Select-Object -Unique)
    $tried = @($safe + $dead + $limits | ForEach-Object { $_.Id })
    $waiting = @($tune.Plan | Where-Object { $_.Marcado -and $_.Id -notin $tried -and $_.Id -notin $state.Rechazados }).Count
    $score = Get-TuneScore $tune.Carga.Puntos $waiting
    $state.Muestras = @(@($state.Muestras) + @{ Fecha = (Get-Date).ToString('o'); Programas = $programs } | Select-Object -Last 14)
    $state.Puntajes = @(@($state.Puntajes) + @{ Fecha = (Get-Date).ToString('o'); Puntaje = $score } | Select-Object -Last 60)
    $state.Fecha = (Get-Date).ToString('o'); $state.Ultimos = $names; $state.Esperan = $waiting
    Write-Json $optimizerFile $state
    [pscustomobject]@{ Hechos = $names; Esperan = $waiting; Puntaje = $score; Limitar = @($limits | ForEach-Object { $_.Elemento }) }
}

# ---------------------------------------------------------------- Modo juego

# Mientras hay un juego abierto, los demás programas pasan a segundo plano para Windows: menos procesador, menos energía y su memoria es la
# primera que se cede. No cierra nada ni toca el proceso del juego: un antitrampas podría tomarlo a mal, y con frenar al resto alcanza.
$gameFile = Join-Path $dataFolder 'juego.json'
$gameLogFile = Join-Path $dataFolder 'partidas.json'
$gameFolders = '\\steamapps\\common\\[^\\]+\\|\\XboxGames\\[^\\]+\\|\\Epic Games\\(?!Launcher\\)[^\\]+\\|\\GOG Games\\[^\\]+\\|\\GOG Galaxy\\Games\\[^\\]+\\|\\Riot Games\\(?!Riot Client\\)[^\\]+\\|\\(EA|Origin) Games\\[^\\]+\\|\\Ubisoft Game Launcher\\games\\[^\\]+\\'
function Get-KnownGames {
    $root = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('System\GameConfigStore\Children')
    if (-not $root) { return }
    try {
        foreach ($id in $root.GetSubKeyNames()) { $key = $root.OpenSubKey($id); if ($key) { try { $path = [string]$key.GetValue('MatchedExeFullPath') } finally { $key.Dispose() }; if ($path -match '^[A-Za-z]:\\') { $path } } }
    } finally { $root.Dispose() }
}

# Lo que pertenece al juego: su carpeta en la tienda, o la del programa.
function Get-GameFolder([string]$path) {
    if ($path -match "(?i)^(.*?($gameFolders))") { return $Matches[1] }
    return [IO.Path]::GetDirectoryName($path).TrimEnd('\') + '\'
}

# $known: rutas que Windows ya reconoció como juegos. Lo que dijo la persona manda sobre todo lo demás.
function Test-IsGame([string]$path, [bool]$fullScreen, $settings, $known) {
    if ($path -notmatch '^[A-Za-z]:\\') { return $false }
    foreach ($entry in $settings.JuegosNo) { if ($path -eq $entry -or $path.StartsWith("$($entry.TrimEnd('\'))\", [StringComparison]::OrdinalIgnoreCase)) { return $false } }
    if ($settings.JuegosOcultos -and (Get-GameFolder $path) -in $settings.JuegosOcultos) { return $false }
    if ($path -in $settings.JuegosSi) { return $true }
    $name = [IO.Path]::GetFileNameWithoutExtension($path)
    if ($name -match "(?i)$notGames" -or $path.StartsWith($windowsPrefix, [StringComparison]::OrdinalIgnoreCase)) { return $false }
    return $path -match "(?i)$gameFolders" -or $path -in $known -or $fullScreen
}

# Las partidas anotadas, sin los programas que antes se tomaron por juegos (los de capturas ocupan toda la pantalla). No se borra nada: si lo agregás a mano, vuelve.
function Get-GameLog {
    $log = Read-Json $gameLogFile @{}; $mine = @((Get-Settings).JuegosSi)
    foreach ($key in @($log.Keys)) { $path = [string]$log[$key].Ruta; if ($path -and $path -notin $mine -and [IO.Path]::GetFileNameWithoutExtension($path) -match "(?i)$notGames") { $log.Remove($key) } }
    $log
}

function Get-GameName([string]$path) {
    if ($path -match '(?i)\\(?:steamapps\\common|XboxGames|Epic Games|GOG Games)\\([^\\]+)\\') { return $Matches[1] }
    $title = ''
    try { $title = ([string][Diagnostics.FileVersionInfo]::GetVersionInfo($path).FileDescription).Trim() } catch { }
    if ($title -and $title -notmatch '(?i)bootstrap|unreal|unity|launcher') { $title } else { [IO.Path]::GetFileNameWithoutExtension($path) }
}

# ¿Se puede frenar este programa mientras jugás?
function Test-CanQuiet([string]$name, [string]$path, [string]$gameFolder) {
    return $path -match '^[A-Za-z]:\\' -and $name -notmatch "(?i)$gameFriends" -and
        ($name -match "(?i)$windowsHelpers" -or -not $path.StartsWith($windowsPrefix, [StringComparison]::OrdinalIgnoreCase)) -and
        -not $path.StartsWith($gameFolder, [StringComparison]::OrdinalIgnoreCase) -and $path -notmatch '(?i)\\(Windows Defender|WindowsApps\\Microsoft\.(Gaming|Xbox))'
}

# Cuánto procesador usan entre todos, en % de la PC, durante unos segundos.
function Measure-Background([int[]]$ids, [int]$milliseconds = 2000) {
    $start = @{}; foreach ($id in $ids) { $start[$id] = [GameBooster]::Spent($id) }
    $watch = [Diagnostics.Stopwatch]::StartNew(); Start-Sleep -Milliseconds $milliseconds
    $spent = 0.0; foreach ($id in $ids) { $spent += [Math]::Max(0.0, [GameBooster]::Spent($id) - $start[$id]) }
    return [Math]::Round(100 * $spent / $watch.Elapsed.TotalSeconds / [Environment]::ProcessorCount, 1)
}

# Lo que la persona eligió para un juego en particular. Se suma a «Cerrar al jugar», que vale para todos.
function Get-GameProfile([string]$path) {
    # Sin ruta (una partida guardada a medias), lo mismo que los demás juegos.
    $saved = if ($path) { (Get-Settings).PerfilesJuego[(Get-GameFolder $path).ToLowerInvariant()] }
    @{ Cerrar = @($saved.Cerrar | Where-Object { $_ }); Dejar = @($saved.Dejar | Where-Object { $_ }); Plan = -not $saved -or $false -ne $saved.Plan; Propio = [bool]$saved
       Fuerte = [bool]$saved.Fuerte; Pantalla = [bool]$saved.Pantalla; Vent = $(if ($saved.Vent -match '^p\d{2,3}$') { [string]$saved.Vent } else { '' }); Metricas = $(if ($saved.Metricas -in 'fps', 'todas', 'no') { [string]$saved.Metricas } else { '' }) }
}

function Save-GameProfile([string]$path, [string[]]$close, [string[]]$leave, [bool]$plan, $more = @{}) {
    $settings = Get-Settings; $key = (Get-GameFolder $path).ToLowerInvariant()
    # Igual que los demás juegos: no hace falta guardar nada.
    if (-not $close -and -not $leave -and $plan -and -not $more.Fuerte -and -not $more.Pantalla -and -not $more.Vent -and -not $more.Metricas) { $settings.PerfilesJuego.Remove($key) }
    else { $settings.PerfilesJuego[$key] = @{ Cerrar = @($close | Where-Object { $_ }); Dejar = @($leave | Where-Object { $_ }); Plan = $plan; Fuerte = [bool]$more.Fuerte; Pantalla = [bool]$more.Pantalla; Vent = [string]$more.Vent; Metricas = [string]$more.Metricas } }
    Save-Settings $settings
}

# El monitor donde está el juego. Sin ventana todavía, ninguno: se prueba en la vuelta siguiente.
function Get-GameScreen([int]$id) {
    try { $process = [Diagnostics.Process]::GetProcessById($id); $window = $process.MainWindowHandle; $process.Dispose(); if ($window -ne [IntPtr]::Zero) { [Windows.Forms.Screen]::FromHandle($window).DeviceName } } catch { }
}

function Get-GameEntry([string]$path) { (Read-Json $gameLogFile @{})[(Get-GameFolder $path).ToLowerInvariant()] }
# ¿La última vez anduvo mal? Entonces se aprieta desde el principio.
function Test-GameSlow([string]$path) { [bool](Get-GameEntry $path).Exigente }

# ---- La memoria de la placa de video

# Cuando no alcanza, el juego manda texturas a la memoria común y da tirones. Un programa de IA puede dejar cargado un modelo de varios GB
# aunque no esté haciendo nada. $use: lo que ocupa cada proceso, de más a menos sale lo que se nota.
function Get-VideoHogs([string]$gameFolder = '?:\', $use = [GameBooster]::VideoUse(), [long]$total = (Get-VideoMemory)) {
    $least = [Math]::Max(400MB, 0.06 * $total)
    foreach ($id in @($use.Keys | Sort-Object { $use[$_] } -Descending)) {
        if ($use[$id] -lt $least -or $id -eq $PID) { continue }
        $path = [GameBooster]::FileOf($id); $name = [IO.Path]::GetFileNameWithoutExtension($path)
        if (-not $path -or -not (Test-CanQuiet $name $path $gameFolder)) { continue }
        [pscustomobject]@{ Id = [int]$id; Proceso = $name; Nombre = Get-VideoHogName $name $path; Bytes = [long]$use[$id] }
    }
}

# «python» solo no dice nada: se suma la carpeta del programa que lo trae.
function Get-VideoHogName([string]$name, [string]$path) {
    if ($name -notmatch '(?i)^(python|pythonw|node|java|javaw)[\d.]*$') { $title = try { ([string][Diagnostics.FileVersionInfo]::GetVersionInfo($path).FileDescription).Trim() } catch { '' }; if ($title) { return $title } else { return $name } }
    for ($folder = [IO.Path]::GetDirectoryName($path); $folder -and $folder.Length -gt 3; $folder = [IO.Path]::GetDirectoryName($folder)) {
        $leaf = [IO.Path]::GetFileName($folder)
        if ($leaf -notmatch '(?i)^(\.?v?env|scripts|bin|python.*|embed.*|runtime|motor|engine|programs|local|appdata|program files.*)$') { return "$name ($leaf)" }
    }
    return $name
}

function Invoke-LocalAnswer([int]$port, [string]$path, [string]$body = '') {
    $request = [Net.HttpWebRequest][Net.WebRequest]::Create("http://127.0.0.1:$port$path"); $request.Proxy = $null; $request.Timeout = 2500; $request.ReadWriteTimeout = 2500
    if ($body) { $request.Method = 'POST'; $request.ContentType = 'application/json'; $bytes = [Text.Encoding]::UTF8.GetBytes($body); $request.ContentLength = $bytes.Length; $stream = $request.GetRequestStream(); try { $stream.Write($bytes, 0, $bytes.Length) } finally { $stream.Dispose() } }
    $answer = $request.GetResponse()
    try { $reader = New-Object IO.StreamReader($answer.GetResponseStream()); $reader.ReadToEnd() } finally { $answer.Dispose() }
}

# Le pide a ComfyUI o a Ollama que saquen el modelo de la placa, con su propio pedido para eso. El programa sigue abierto y lo carga de nuevo
# cuando haga falta. Si está trabajando no se toca. Devuelve si lo pidió.
function Request-VideoRelease([int]$id, [string]$name, [int[]]$ports = [GameBooster]::Ports($id)) {
    if ($name -match '(?i)^ollama') {
        # El que atiende es otro proceso del mismo programa.
        foreach ($port in @(@($ports) + @(Get-Process ollama -ErrorAction SilentlyContinue | ForEach-Object { [GameBooster]::Ports($_.Id) }) | Select-Object -Unique)) {
            try { $models = @((ConvertFrom-Json (Invoke-LocalAnswer $port '/api/ps')).models | Where-Object { $_.name }) } catch { continue }
            foreach ($model in $models) { [void](Invoke-LocalAnswer $port '/api/generate' (ConvertTo-Json @{ model = [string]$model.name; keep_alive = 0 } -Compress)) }
            return [bool]$models.Count
        }
        return $false
    }
    foreach ($port in $ports) {
        try { $queue = ConvertFrom-Json (Invoke-LocalAnswer $port '/queue') } catch { continue }
        if ($null -eq $queue.PSObject.Properties['queue_running'] -or $null -eq $queue.PSObject.Properties['queue_pending']) { continue }
        if (@($queue.queue_running | Where-Object { $_ }).Count + @($queue.queue_pending | Where-Object { $_ }).Count) { return $false }
        try { [void](Invoke-LocalAnswer $port '/free' '{"unload_models":true,"free_memory":true}'); return $true } catch { return $false }
    }
    return $false
}

# Programas de IA con mucha memoria que no trabajan hace al menos veinte minutos. $seen guarda, entre una vuelta y otra, cuánto procesador llevaban usado.
function Find-IdleModels([hashtable]$seen, [DateTime]$now = (Get-Date), $processes = $null) {
    if ($null -eq $processes) {
        $processes = @(foreach ($process in @(Get-Process python*, ollama* -ErrorAction SilentlyContinue)) {
            try { if ($process.PrivateMemorySize64 -ge 1500MB) { [pscustomobject]@{ Id = $process.Id; Nombre = $process.ProcessName; Segundos = $process.TotalProcessorTime.TotalSeconds; Nacio = [string][GameBooster]::BornAt($process.Id) } } } catch { } finally { $process.Dispose() }
        })
    }
    $alive = @{}
    foreach ($process in $processes) {
        $key = "$($process.Id)|$($process.Nacio)"; $alive[$key] = $true; $was = $seen[$key]
        # Más de dos segundos de procesador entre una vuelta y otra: está haciendo algo.
        if (-not $was -or $process.Segundos - $was.Segundos -gt 2) { $seen[$key] = @{ Segundos = $process.Segundos; Desde = $now }; continue }
        $was.Segundos = $process.Segundos
        if (($now - $was.Desde).TotalMinutes -ge 20) { @{ Id = [int]$process.Id; Nombre = [string]$process.Nombre } }
    }
    foreach ($key in @($seen.Keys)) { if (-not $alive[$key]) { $seen.Remove($key) } }
}

# Programas para generar imágenes o texto en la propia PC. Que ocupen la placa mientras trabajan es lo normal: no se avisa.
$modelPrograms = '(?i)^(python|pythonw|ollama|llama-server|koboldcpp|lm studio)'

$modelStop = '(?i)^(explorer|cmd|powershell|pwsh|conhost|windowsterminal|openconsole|svchost|services|wininit|winlogon|sihost|system|steam|cleaniaapp|bash|sh|claude|code|cursor|devenv|node)$'
function Get-ProcessTree { @(Get-CimInstance -Query 'SELECT ProcessId, ParentProcessId, Name, PrivatePageCount FROM Win32_Process' -ErrorAction SilentlyContinue | ForEach-Object { [pscustomobject]@{ Id = [int]$_.ProcessId; Padre = [int]$_.ParentProcessId; Nombre = [IO.Path]::GetFileNameWithoutExtension($_.Name); Bytes = [long]$_.PrivatePageCount } }) }

# Un programa de IA suele ser varios: el que trabaja con la placa y los que lo abrieron, como su ventana. A ninguno se lo duerme ni se lo limita.
# $processes: Id, Padre, Nombre y Bytes de cada proceso abierto.
function Get-ModelFamily($processes = (Get-ProcessTree)) {
    $byId = @{}; foreach ($one in $processes) { $byId[$one.Id] = $one }; $family = @{}; $ids = @{}
    foreach ($worker in @($processes | Where-Object { $_.Nombre -match $modelPrograms -and $_.Bytes -ge 1GB })) {
        for (($one = $worker), ($turn = 0); $one -and $turn -lt 6 -and $one.Nombre -notmatch $modelStop; $turn++) { $family[$one.Nombre] = $true; $ids[$one.Id] = $true; $one = $byId[$one.Padre] }
    }
    # Los otros procesos que abrió la misma ventana son parte del mismo programa.
    foreach ($one in $processes) { if ($ids[$one.Padre] -and $one.Nombre -ne 'conhost') { $family[$one.Nombre] = $true } }
    @($family.Keys)
}

# El programa de IA que está abierto y usando la placa, con el nombre de su ventana y no el del motor. Nada si no hay ninguno.
function Get-ModelApp($processes = (Get-ProcessTree), $use = [GameBooster]::VideoUse()) {
    $byId = @{}; foreach ($one in $processes) { $byId[$one.Id] = $one }; $found = @{}
    foreach ($worker in @($processes | Where-Object { $_.Nombre -match $modelPrograms -and [long]$use[$_.Id] -ge 100MB })) {
        $top = $worker
        for ($turn = 0; $turn -lt 6; $turn++) { $parent = $byId[$top.Padre]; if (-not $parent -or $parent.Nombre -match $modelStop) { break }; $top = $parent }
        if (-not $found[$top.Id]) { $path = [GameBooster]::FileOf($top.Id); $found[$top.Id] = @{ Nombre = $(if ($path) { Get-VideoHogName $top.Nombre $path } else { $top.Nombre }); Bytes = 0L } }
        $found[$top.Id].Bytes += [long]$use[$worker.Id]
    }
    @($found.Values | Sort-Object { $_.Bytes } -Descending)[0]
}

function Format-ModelWarning($model) { "$($model.Nombre) está abierto y usa $(Format-Size $model.Bytes) de la memoria de la placa de video. No lo cierro, pero así los juegos no van a andar de manera óptima." }

# Al empezar la partida. Devuelve cuánto se liberó y quiénes siguen ocupándola.
function Clear-VideoMemory([string]$gameFolder, [string[]]$leave = @()) {
    $family = @(try { Get-ModelFamily } catch { }); $total = Get-VideoMemory; $use = [GameBooster]::VideoUse(); $model = Get-ModelApp (Get-ProcessTree) $use; $hogs = @(Get-VideoHogs $gameFolder $use $total | Where-Object { $_.Proceso -notin $leave }); $freed = 0L
    $asked = @($hogs | Where-Object { try { Request-VideoRelease $_.Id $_.Proceso } catch { $false } })
    if ($asked.Count) {
        Start-Sleep -Milliseconds 2500; $use = [GameBooster]::VideoUse()
        foreach ($hog in $asked) { $now = [long]$use[$hog.Id]; $freed += [Math]::Max(0L, $hog.Bytes - $now); $hog.Bytes = $now }
    }
    @{ IA = $model; Total = $total; Liberada = $freed; Quedan = @($hogs | Where-Object { $_.Proceso -notmatch $modelPrograms -and $_.Proceso -notin $family -and $_.Bytes -ge [Math]::Max(400MB, 0.06 * $total) } | Select-Object -First 3 | ForEach-Object { @{ Nombre = $_.Nombre; Bytes = $_.Bytes } }) }
}

# Servicios de Windows que usan disco y procesador y que un juego no necesita: el índice del buscador, la carga anticipada y el envío de datos de uso.
# Se paran solo durante la partida. No se cambia cómo arrancan: aunque se corte la luz, al prender la PC están de nuevo. Defender, el sonido, la red
# y las actualizaciones no se tocan.
$gameServices = 'WSearch', 'SysMain', 'DiagTrack'

# También corre como administrador (ver Invoke-ElevatedRemoval): no depende de nada más que de sí misma.
function Set-GameService($item, [string]$owner) {
    if ([string]$item.Servicio -notin 'WSearch', 'SysMain', 'DiagTrack') { throw 'Servicio no permitido.' }
    if ($item.Parar) { Stop-Service -Name $item.Servicio -Force -ErrorAction Stop } else { Start-Service -Name $item.Servicio -ErrorAction Stop }
}

function Switch-GameServices([string[]]$names, [bool]$stop) {
    if (-not @($names).Count -or (Test-ElevationPrompt)) { return }
    $index = 0; $items = @(foreach ($name in $names) { @{ Indice = $index++; Servicio = $name; Parar = $stop } })
    try { [void](Invoke-ElevatedRemoval $items 'Set-GameService' 'juego-servicios') } catch { }
}

# También sirve para repasar durante la partida: suma lo que se abrió después y no repite lo ya hecho.
# $bare: sin cerrar programas, para medir (ver Measure-GameFps). $hard: el juego va lento, así que lo demás trabaja solo con lo que sobra.
function Start-GameMode([int]$id, [string]$path, [bool]$bare = $false, [bool]$hard = $false) {
    $own = Get-GameProfile $path
    $state = Read-Json $gameFile $null
    if ($state -and [int]$state.Id -ne $id) { [void](Stop-GameMode); $state = $null }
    if (-not $state) {
        $active = (Get-TweakValue @{ Tipo = 'Plan' }).Dato
        $state = @{ Id = $id; Ruta = $path; Nombre = Get-GameName $path; Desde = (Get-Date).ToString('o'); Plan = $active; PlanPuesto = ''; Procesos = @() }
        # El plan propio o el de máximo rendimiento se respeta. A batería no se toca.
        $high = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
        if ($own.Plan -and $active -in '381b4222-f694-41f0-9685-ff5bb260df2e', 'a1841308-3541-4fab-bc81-f71556f20b4a' -and (Get-PcProfile).Planes[$high] -and -not (Test-OnBattery)) { $state.PlanPuesto = $high }
        # Se anota antes de cambiar: si la app se corta, al abrirla de nuevo lo deja como estaba.
        Write-Json $gameFile $state
        if ($state.PlanPuesto) { try { Set-TweakValue @{ Tipo = 'Plan'; Dato = $high } '' } catch { $state.PlanPuesto = '' } }
        # Muchas portátiles traen un solo plan: ahí lo que manda es el «Modo de energía» de Windows.
        elseif ($own.Plan -and $active -eq '381b4222-f694-41f0-9685-ff5bb260df2e' -and -not (Test-OnBattery)) {
            $best = 'ded574b5-45a0-4f42-8737-46345c09c238'; $mode = (Get-TweakValue @{ Tipo = 'Energia' }).Dato
            if ($mode -and $mode -ne $best) { $state.Modo = $mode; $state.ModoPuesto = $best; Write-Json $gameFile $state; try { Set-TweakValue @{ Tipo = 'Energia'; Dato = $best } '' } catch { $state.ModoPuesto = '' } }
        }
    }
    if ($own.Pantalla -and -not $state.Pantalla -and -not (Test-OnBattery) -and -not [Presence]::OwnsScreen()) {
        $screen = Get-GameScreen $id
        if ($screen) {
            # También se anota antes: así se sabe a cuántos Hz estaba.
            $state.Pantalla = $screen; $state.Hz = [ScreenRates]::Now($screen); $state.HzPuesto = 0; Write-Json $gameFile $state
            $state.HzPuesto = [ScreenRates]::Raise($screen); Write-Json $gameFile $state
        }
    }
    # Si lo abrió un programa frenado, el juego nació frenado: se le devuelve lo normal. Es lo único que se le toca.
    [void][GameBooster]::Heal($id)
    $folder = Get-GameFolder $path
    $session = [Diagnostics.Process]::GetCurrentProcess().SessionId
    $list = New-Object Collections.Generic.List[object]
    $done = @{}
    $first = $null -eq $state.Antes
    if ($first) { $state.Antes = 0; $state.Despues = 0; $state.Cerrados = @() }
    # Una vez por partida, aunque antes se haya puesto a medias para medir.
    $full = -not $bare -and -not $state.Entero
    if ($full) {
        $state.Entero = $true; $hard = $hard -or $own.Fuerte -or (Test-GameSlow $path)
        $state.Servicios = @(if (-not (Test-ElevationPrompt)) { foreach ($name in $gameServices) { $service = Get-Service $name -ErrorAction SilentlyContinue; if ($service -and $service.Status -eq 'Running') { $name } } })
        Write-Json $gameFile $state
        Switch-GameServices $state.Servicios $true
    }
    if ($hard) { $state.Exigente = $true }
    foreach ($entry in @($state.Procesos | Where-Object { $_ })) { $list.Add($entry); $done["$($entry.Id)|$($entry.Inicio)"] = $true }
    $close = @(if ($full) { @((Get-Settings).CerrarAlJugar) + $own.Cerrar | Where-Object { $_ -and $_ -notin $own.Dejar } })
    $found = New-Object Collections.Generic.List[object]
    # Los demás programas van a unos pocos núcleos aparte. El juego puede usar todos.
    $cores = [GameBooster]::SpareCores()
    foreach ($process in [Diagnostics.Process]::GetProcesses()) {
        try {
            if ($process.SessionId -ne $session -or $process.Id -in $id, $PID -or $process.ProcessName -in $own.Dejar) { continue }
            $shell = $process.ProcessName -match "(?i)$gameShells"
            if (-not $shell -and -not (Test-CanQuiet $process.ProcessName ([GameBooster]::PathOf($process.Id)) $folder)) { continue }
            # Como tocar la X: si hay algo sin guardar, el programa pregunta y queda abierto.
            if ($process.ProcessName -in $close -and $process.CloseMainWindow()) { $state.Cerrados = @(@($state.Cerrados) + $process.ProcessName | Select-Object -Unique) }
            $born = [string][GameBooster]::BornAt($process.Id)
            if (-not $done["$($process.Id)|$born"]) { $found.Add(@{ Id = $process.Id; Inicio = $born; Prioridad = ''; Nombre = $process.ProcessName; Tienda = $shell }) }
        } catch { } finally { $process.Dispose() }
    }
    if ($first -and $found.Count) { $state.Antes = Measure-Background @($found | ForEach-Object { $_.Id }) }
    foreach ($entry in $found) {
        $before = [GameBooster]::Quiet($entry.Id)
        if ($before) { $entry.Prioridad = [string]($before -bor [GameBooster]::Yield($entry.Id, $(if ($entry.Tienda) { $null } else { $cores }))); $list.Add($entry) }
    }
    if ($state.Exigente) { foreach ($entry in $list) { if ([string][GameBooster]::BornAt([int]$entry.Id) -eq [string]$entry.Inicio) { [void][GameBooster]::Press([int]$entry.Id) } } }
    if ($found.Count) { $state.Nucleos = @($cores).Count }
    # Al empezar se hace lugar antes: lo que el juego carga al principio ya encuentra memoria libre. Después, solo si se está por llenar.
    if (-not $bare) { $state.Liberada = [long]$state.Liberada + (Clear-GameMemory $list ([GameBooster]::Memory()) $(if ($state.Exigente) { 45 } elseif ($full) { 55 } else { 80 })) }
    $state.Procesos = $list.ToArray()
    Write-Json $gameFile $state
    # La placa se mira al empezar y, si el juego viene mal, otra vez.
    if ($full -or ($hard -and -not $state.VideoOtra)) {
        if (-not $full) { $state.VideoOtra = $true }
        try { $video = Clear-VideoMemory $folder $own.Dejar; $state.Video = @($video.Quedan); $state.IA = $video.IA; $state.VideoLibre = [long]$state.VideoLibre + $video.Liberada; Write-Json $gameFile $state } catch { }
    }
    if ($first -and $found.Count) { $state.Despues = Measure-Background @($found | ForEach-Object { $_.Id }); Write-Json $gameFile $state }
    return Get-GameSummary $state
}

# Con la memoria casi llena, el juego espera al disco. Se saca lo que los frenados no están usando.
function Clear-GameMemory($entries, [int]$load = [GameBooster]::Memory(), [int]$from = 80) {
    if ($load -lt $from) { return 0L }
    $before = [GameBooster]::FreeMemory(); $any = $false
    foreach ($entry in $entries) {
        # Otra vez, recién a los veinte minutos: repetirlo seguido haría trabajar al disco.
        if (($entry.Vaciado -and (-not $entry.VaciadoEn -or ((Get-Date) - [DateTime]::Parse($entry.VaciadoEn)).TotalMinutes -lt 20)) -or [string][GameBooster]::BornAt([int]$entry.Id) -ne [string]$entry.Inicio) { continue }
        if ([GameBooster]::Trim([int]$entry.Id)) { $entry.Vaciado = $true; $entry.VaciadoEn = (Get-Date).ToString('o'); $any = $true }
    }
    if ($any) { return [Math]::Max(0L, [GameBooster]::FreeMemory() - $before) }
    return 0L
}

# Lo que muestra la página Juegos.
function Get-GameSummary($state) {
    [pscustomobject]@{ Id = [int]$state.Id; Ruta = $state.Ruta; Nombre = $state.Nombre; Desde = $state.Desde; Frenados = @($state.Procesos | Where-Object { $_ }).Count; Plan = [bool]$state.PlanPuesto
                       Antes = [double]$state.Antes; Despues = [double]$state.Despues; Cerrados = @($state.Cerrados | Where-Object { $_ }).Count
                       Nucleos = [int]$state.Nucleos; Liberada = [long]$state.Liberada; Exigente = [bool]$state.Exigente; Hz = [int]$state.HzPuesto; Propio = (Get-GameProfile $state.Ruta).Propio; Fuerte = (Get-GameProfile $state.Ruta).Fuerte; Servicios = @($state.Servicios | Where-Object { $_ }).Count
                       Modo = [bool]$state.ModoPuesto; Video = @($state.Video | Where-Object { $_ }); VideoLibre = [long]$state.VideoLibre; IA = $state.IA }
}

# Programas abiertos con ventana que se podrían cerrar antes de jugar, del que más memoria usa al que menos.
function Get-GameCloseChoices {
    $chosen = @((Get-Settings).CerrarAlJugar); $groups = @{}
    $processes = [Diagnostics.Process]::GetProcesses()
    $windows = @($processes | Where-Object { try { $_.MainWindowHandle -ne [IntPtr]::Zero } catch { $false } } | ForEach-Object { $_.ProcessName } | Select-Object -Unique)
    foreach ($process in $processes) {
        try {
            $name = $process.ProcessName
            if ($name -notin $windows) { continue }
            $path = [GameBooster]::PathOf($process.Id)
            if ($name -match "(?i)$windowsHelpers" -or -not (Test-CanQuiet $name $path '?:\')) { continue }
            if (-not $groups[$name]) { $title = ([string][Diagnostics.FileVersionInfo]::GetVersionInfo($path).FileDescription).Trim(); $groups[$name] = [pscustomobject]@{ Proceso = $name; Nombre = $(if ($title) { $title } else { $name }); Bytes = 0L; Elegido = $name -in $chosen } }
            $groups[$name].Bytes += $process.PrivateMemorySize64
        } catch { } finally { $process.Dispose() }
    }
    foreach ($name in $chosen) { if (-not $groups[$name]) { $groups[$name] = [pscustomobject]@{ Proceso = $name; Nombre = $name; Bytes = 0L; Elegido = $true } } }
    $groups.Values | Sort-Object Bytes -Descending
}

# Ajustes de Windows con efecto en los juegos que todavía faltan. Solo los que le sacan trabajo a la PC mientras jugás, sin bajar la seguridad.
$gameTweaks = 'modo-juego', 'grabacion', 'gpu', 'juegos-ventana', 'multimedia', 'apps-fondo', 'entrega', 'edge', 'compatibilidad'
function Get-GamePreparation {
    $missing = @(Get-Tweaks $null $gameTweaks | Where-Object { $_.Id -in $gameTweaks -and $_.Estado -ne 'Bien' })
    $edge = 'internet' -in @((Get-Settings).Usos) -and (Test-EdgeMain)
    foreach ($id in $gameTweaks) { $missing | Where-Object { $_.Id -eq $id -and -not ($id -eq 'edge' -and $edge) } }
}

function Test-OnBattery {
    try { $battery = @(Get-CimInstance Win32_Battery -ErrorAction Stop); return [bool]@($battery | Where-Object { [int]$_.BatteryStatus -eq 1 }).Count } catch { return $false }
}

# Todo vuelve a como estaba. El plan solo si nadie lo cambió durante la partida.
function Stop-GameMode {
    $state = Read-Json $gameFile $null
    if (-not $state) { return }
    foreach ($entry in @($state.Procesos | Where-Object { $_ })) {
        # El mismo número puede ser ya de otro programa: se compara cuándo nació.
        try { if ([string][GameBooster]::BornAt([int]$entry.Id) -eq [string]$entry.Inicio) { [GameBooster]::Restore([int]$entry.Id, [uint32]$entry.Prioridad) } } catch { }
    }
    [void][GameBooster]::HealAll()
    Switch-GameServices @($state.Servicios | Where-Object { $_ }) $false
    if ($state.PlanPuesto -and (Get-TweakValue @{ Tipo = 'Plan' }).Dato -eq $state.PlanPuesto) { try { Set-TweakValue @{ Tipo = 'Plan'; Dato = $state.Plan } '' } catch { } }
    # Solo si sigue como lo dejó la app: si en el medio lo cambió la persona, vale lo suyo.
    if ($state.HzPuesto -and [ScreenRates]::Now($state.Pantalla) -eq [int]$state.HzPuesto) { [void][ScreenRates]::Put($state.Pantalla, [int]$state.Hz) }
    if ($state.ModoPuesto -and (Get-TweakValue @{ Tipo = 'Energia' }).Dato -eq $state.ModoPuesto) { try { Set-TweakValue @{ Tipo = 'Energia'; Dato = $state.Modo } '' } catch { } }
    $minutes = [int]((Get-Date) - [DateTime]::Parse($state.Desde)).TotalMinutes
    $log = Read-Json $gameLogFile @{}
    $folder = (Get-GameFolder $state.Ruta).ToLowerInvariant()
    $old = $log[$folder]
    $log[$folder] = @{ Nombre = $state.Nombre; Ruta = $state.Ruta; Ultima = (Get-Date).ToString('o'); Minutos = $minutes + $(if ($old) { [int]$old.Minutos } else { 0 }) }
    if ($old) { $log[$folder].Partidas = @($old.Partidas | Where-Object { $_ }); $log[$folder].Avisado = $old.Avisado; $log[$folder].Exigente = $old.Exigente; $log[$folder].Mejora = $old.Mejora; $log[$folder].Salud = $old.Salud }
    Write-Json $gameLogFile $log
    [IO.File]::Delete($gameFile)
    return [pscustomobject]@{ Nombre = $state.Nombre; Minutos = $minutes; Ruta = $state.Ruta }
}

# Si la app se cerró en medio de una partida: sigue si el juego sigue abierto; si no, deja todo como estaba.
function Repair-GameMode {
    $state = Read-Json $gameFile $null
    if (-not $state) { return }
    if ([GameBooster]::PathOf([int]$state.Id) -eq $state.Ruta) { return Get-GameSummary $state }
    [void](Stop-GameMode)
}

# Los de Steam salen de las aplicaciones; el resto, de lo que Windows reconoció, lo que se jugó con la app y lo agregado a mano.
# Los que la persona quitó de la lista no salen, salvo con -Todos.
function Get-GameList($apps, [switch]$Todos) {
    $settings = Get-Settings; $log = Read-Json $gameLogFile @{}
    $found = [ordered]@{}
    foreach ($entry in @($apps | Where-Object { $_.SteamId -and $_.Carpeta -and $_.Nombre -notmatch '(?i)^(Steamworks|Steam Linux|Proton|Wallpaper Engine)' })) { $folder = $entry.Carpeta.TrimEnd('\') + '\'; $found[$folder.ToLowerInvariant()] = @{ Nombre = $entry.Nombre; Ruta = $folder; Origen = 'Steam'; Ultima = $entry.UltimoUso } }
    foreach ($path in @(Get-KnownGames) + @($settings.JuegosSi) + @($log.Values | ForEach-Object { $_.Ruta })) {
        if (-not $path -or -not [IO.File]::Exists($path)) { continue }
        $folder = Get-GameFolder $path; $key = $folder.ToLowerInvariant()
        if ($found.Contains($key) -or ($path -notin $settings.JuegosSi -and [IO.Path]::GetFileNameWithoutExtension($path) -match "(?i)$notGames")) { continue }
        $found[$key] = @{ Nombre = Get-GameName $path; Ruta = $(if ($path -match "(?i)$gameFolders") { $folder } else { $path }); Origen = $(if ($path -in $settings.JuegosSi) { 'Lo agregaste vos' } elseif ($path -match '(?i)\\steamapps\\') { 'Steam' } elseif ($path -match '(?i)\\XboxGames\\') { 'Xbox' } elseif ($path -match '(?i)\\Epic Games\\') { 'Epic Games' } else { 'Lo reconoció Windows' }); Ultima = $null }
    }
    foreach ($key in $found.Keys) {
        $hidden = $key -in $settings.JuegosOcultos
        if ($hidden -and -not $Todos) { continue }
        $game = $found[$key]; $played = $log[$key]
        $last = $game.Ultima; if ($played) { $date = [DateTime]::Parse($played.Ultima); if (-not $last -or $date -gt $last) { $last = $date } }
        $off = @($settings.JuegosNo | Where-Object { $_.TrimEnd('\') -eq $game.Ruta.TrimEnd('\') }).Count
        [pscustomobject]@{ Nombre = $game.Nombre; Ruta = $game.Ruta; Origen = $game.Origen; Ultima = $last; Minutos = $(if ($played) { [int]$played.Minutos } else { 0 }); Activo = -not $off; Carpeta = $key; Oculto = $hidden }
    }
}

# Se guarda la carpeta, no el programa: así no vuelve con otro nombre. No toca el juego, sus horas ni lo que estaba marcado.
function Set-GameHidden([string]$folder, [bool]$hide) {
    $settings = Get-Settings
    $list = @($settings.JuegosOcultos | Where-Object { $_ -ne $folder })
    if ($hide) { $list += $folder.ToLowerInvariant() }
    $settings.JuegosOcultos = $list
    Save-Settings $settings
}

# ---------------------------------------------------------------- Quitar procesos que no se usan

# Un programa vuelve solo porque algo lo levanta: un servicio, una tarea programada o el arranque de Windows. Se apagan los tres, se
# guarda cómo estaban y se vigila que sigan así. No se desinstala nada ni se bloquea el programa: si lo abrís vos, anda.
$offFile = Join-Path $dataFolder 'apagados.json'
# Seguridad, controladores, sonido, antitrampas y lo que mantiene a Office: ni se ofrecen.
$offProtected = '(?i)security|defender|antivirus|anti-?malware|firewall|kaspersky|bitdefender|avast|\bavg\b|\beset\b|malwarebytes|mcafee|norton|sophos|realtek|\brtk|synaptics|\belan\b|nahimic|dolby|audio|nvidia|\bintel|\bamd\b|radeon|bluetooth|wi-?fi|clicktorun|easyanticheat|battleye|\bvgc\b|vanguard|faceit|bitlocker|clean ?ia|limpiador'
# De los servicios de Windows, solo estos: se sabe qué se pierde con cada uno.
$offWindows = [ordered]@{
    DiagTrack = @('Telemetría de Windows', 'Windows manda menos datos de uso a Microsoft. No perdés ninguna función.')
    MapsBroker = @('Mapas sin conexión', 'Los mapas descargados dejan de actualizarse.')
    Fax = @('Fax', 'No vas a poder mandar faxes.')
    RetailDemo = @('Modo de demostración de tienda', 'Solo lo usan las PC en exhibición.')
    WMPNetworkSvc = @('Compartir música en la red', 'Otros aparatos no ven tu biblioteca del Reproductor multimedia.')
    PhoneSvc = @('Telefonía', 'Dejan de andar las llamadas desde la PC.')
    lfsvc = @('Ubicación', 'Las apps no saben dónde estás: el clima y los mapas te lo van a preguntar.')
    StiSvc = @('Escáner y cámaras', 'No vas a poder escanear.')
    Spooler = @('Impresión', 'No vas a poder imprimir ni usar «Guardar como PDF» de Windows.')
    WSearch = @('Índice de búsqueda', 'Buscar archivos pasa a ser más lento, y la búsqueda de Outlook anda mal.')
    XblAuthManager = @('Cuenta de Xbox', 'Dejan de andar Game Pass y los juegos que usan tu cuenta de Xbox.')
    XblGameSave = @('Partidas guardadas de Xbox', 'Los juegos de Xbox no guardan en la nube.')
    XboxNetApiSvc = @('Red de Xbox', 'Deja de andar el multijugador de los juegos de Xbox.')
}

# También corre como administrador: no depende más que de sí misma y de Set-StartupItem.
# $item: Tipo, Ruta, Valor, Encender y, al volver a prender, Antes (auto, delayed-auto o demand) y Andaba.
function Set-Launcher($item, [string]$owner) {
    $name = [string]$item.Valor
    $bad = '(?i)security|defender|antivirus|anti-?malware|firewall|kaspersky|bitdefender|avast|\beset\b|malwarebytes|mcafee|norton|sophos|bitlocker'
    if ($item.Tipo -eq 'Servicio') {
        if ($name -notmatch '^[\w .\-$]{1,200}$' -or $name -match $bad) { throw 'Servicio no permitido.' }
        $key = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey("SYSTEM\CurrentControlSet\Services\$name")
        if (-not $key) { throw 'Ese servicio ya no está.' }
        try { $image = [Environment]::ExpandEnvironmentVariables([string]$key.GetValue('ImagePath')); $type = [int]$key.GetValue('Type'); $guard = [int]$key.GetValue('LaunchProtected', 0) } finally { $key.Dispose() }
        $known = 'DiagTrack', 'MapsBroker', 'Fax', 'RetailDemo', 'WMPNetworkSvc', 'PhoneSvc', 'lfsvc', 'StiSvc', 'Spooler', 'WSearch', 'XblAuthManager', 'XblGameSave', 'XboxNetApiSvc'
        # Los controladores, lo protegido por Windows y los servicios propios del sistema no se tocan.
        $system = $image -notmatch '^\s*"?[A-Za-z]:\\' -or $image.Trim(' "').StartsWith("$env:SystemRoot\", [StringComparison]::OrdinalIgnoreCase)
        if ($name -notin $known -and (-not ($type -band 0x30) -or $guard -or $system -or $image -match $bad)) { throw 'Servicio no permitido.' }
        $mode = if (-not $item.Encender) { 'disabled' } elseif ([string]$item.Antes -in 'auto', 'delayed-auto', 'demand') { [string]$item.Antes } else { throw 'Arranque no permitido.' }
        if ($item.Probar) { return }
        [void](& "$env:SystemRoot\System32\sc.exe" config $name start= $mode)
        if ($LASTEXITCODE) { throw "Windows no dejó cambiar el servicio (código $LASTEXITCODE)." }
        # Si no se puede parar o arrancar ahora, vale igual desde el próximo inicio.
        [void](& "$env:SystemRoot\System32\sc.exe" $(if (-not $item.Encender) { 'stop' } elseif ($item.Andaba) { 'start' } else { 'query' }) $name)
        return
    }
    if ($item.Tipo -eq 'Tarea') {
        $path = [string]$item.Ruta
        if ($path -notmatch '^\\' -or $path -like '\Microsoft\*' -or "$path$name" -match '[*?\[\]]' -or $name -match $bad) { throw 'Tarea no permitida.' }
        if ($item.Probar) { return }
        if (-not (Get-ScheduledTask -TaskPath $path -TaskName $name -ErrorAction SilentlyContinue)) { throw 'Esa tarea ya no está.' }
        if ($item.Encender) { [void](Enable-ScheduledTask -TaskPath $path -TaskName $name -ErrorAction Stop); return }
        [void](Disable-ScheduledTask -TaskPath $path -TaskName $name -ErrorAction Stop)
        Stop-ScheduledTask -TaskPath $path -TaskName $name -ErrorAction SilentlyContinue
        return
    }
    if ($item.Probar) { return }
    Set-StartupItem @{ Indice = 0; Tipo = $item.Tipo; Ruta = $item.Ruta; Valor = $name; Encender = [bool]$item.Encender } $owner
}

# Todo lo que levanta programas en esta PC, prendido o apagado. Solo mira.
function Get-Launchers($apps) {
    try {
        foreach ($service in @(Get-CimInstance Win32_Service -ErrorAction Stop)) {
            $name = [string]$service.Name
            $known = $offWindows.Contains($name)
            $file = if ($service.PathName) { [string](Split-UninstallCommand ([Environment]::ExpandEnvironmentVariables([string]$service.PathName))).Archivo } else { '' }
            if (-not $known -and (-not $file -or $file -notmatch '^[A-Za-z]:\\' -or $file.StartsWith($windowsPrefix, [StringComparison]::OrdinalIgnoreCase))) { continue }
            if (-not $known -and (Get-ItemProperty -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Services\$name" -ErrorAction SilentlyContinue).LaunchProtected) { continue }
            [pscustomobject]@{ Tipo = 'Servicio'; Ruta = ''; Valor = $name; Nombre = [string]$service.DisplayName; Programa = $file; Admin = $true; Windows = $known; Sobra = $false
                Encendido = [string]$service.StartMode -ne 'Disabled'; Andando = [string]$service.State -eq 'Running'; Proceso = [int]$service.ProcessId
                Antes = $(if ([string]$service.StartMode -eq 'Auto') { if ($service.DelayedAutoStart) { 'delayed-auto' } else { 'auto' } } else { 'demand' }) }
        }
    } catch { }
    try {
        foreach ($task in @(Get-OwnTasks)) {
            $file = [Environment]::ExpandEnvironmentVariables($task.Execute).Trim(' "')
            # Las que corren algo de Windows (un script, por ejemplo) las armó alguien a propósito.
            if ($file -notmatch '^[A-Za-z]:\\' -or $file.StartsWith($windowsPrefix, [StringComparison]::OrdinalIgnoreCase)) { continue }
            [pscustomobject]@{ Tipo = 'Tarea'; Ruta = [string]$task.TaskPath; Valor = [string]$task.TaskName; Nombre = [string]$task.TaskName; Programa = $file; Admin = $true; Windows = $false; Sobra = $false
                Encendido = $task.State -ne 1; Andando = $task.State -eq 4; Antes = '' }
        }
    } catch { }
    foreach ($item in @(Get-StartupItems $apps)) {
        if ($item.Cuidado) { continue }
        [pscustomobject]@{ Tipo = $item.Tipo; Ruta = $item.Ruta; Valor = $item.Valor; Nombre = $item.Nombre; Programa = $item.Programa; Admin = $item.Admin; Windows = $false; Sobra = $item.Sobra
            Encendido = $item.Encendido; Andando = $false; Antes = '' }
    }
}

# Los actualizadores cambian el número de versión de su servicio: sin números sigue siendo el mismo.
function Get-LauncherKey($piece) { ("$($piece.Tipo)|$($piece.Ruta)|$($piece.Valor)" -replace '\{[0-9A-Fa-f\-]{36}\}', '' -replace '\d+(\.\d+)*', '#').ToLowerInvariant() }

# Un actualizador suele venir sin dibujo: ahí sirve el del programa al que pertenece.
function Get-ProgramIcon([string[]]$files, [string]$app = '') {
    $files = @($files | Where-Object { $_ })
    if (-not $files.Count) { return $(if ($app) { "$app`n$([ProcessBoard]::ServiceIcon)" } else { [ProcessBoard]::ServiceIcon }) }
    $own = @($files | ForEach-Object { [ProcessBoard]::IconOf($_) -split "`n" })
    (@($own | Where-Object { $_ -notin [ProcessBoard]::PlainIcon, [ProcessBoard]::ServiceIcon }) + @($app -split "`n" | Where-Object { $_ }) + @($own[-1]) | Select-Object -Unique) -join "`n"
}

function Get-OffPrograms { @((Read-Json $offFile @{}).Programas | Where-Object { $_ -and $_.Id }) }
function Save-OffPrograms($programs) { Write-Json $offFile @{ Programas = @($programs | Where-Object { @($_.Piezas).Count }) } }

# Qué se pierde, en una línea.
function Get-OffCost([string]$text, [bool]$service, [bool]$updater) {
    if ($text -match '(?i)tailscale|vpn|anydesk|teamviewer|rustdesk|sunshine|parsec|remote|splashtop') { return 'Sin él no anda la conexión o el acceso remoto que da.' }
    if ($updater) { return 'Deja de actualizarse solo: hacelo vos cada tanto.' }
    if ($text -match '(?i)steam|epic|gaming|xbox|riot|ubisoft|battle\.net|gog|gameinput|rockstar') { return 'Lo usan los juegos o su tienda: si jugás, mejor dejalo.' }
    if ($text -match '(?i)backup|respaldo|sync|drive|dropbox|onedrive|cloud') { return 'Deja de guardar o sincronizar solo tus archivos.' }
    if ($service) { return 'Su programa sigue instalado, pero puede necesitar este servicio para andar.' }
    return 'Sigue instalado: lo abrís vos cuando lo necesites.'
}

# Una fila por programa, con todo lo que lo levanta. Solo lo que está prendido y trabaja o va a trabajar solo.
function Get-RemovablePrograms($apps, $launchers = $null) {
    if ($null -eq $launchers) { $launchers = @(Get-Launchers $apps) }
    $memory = @{}; $byId = @{}
    foreach ($process in [Diagnostics.Process]::GetProcesses()) {
        try { $byId[$process.Id] = $process.PrivateMemorySize64; $path = [GameBooster]::PathOf($process.Id); if ($path) { $memory[$path] = [long]$memory[$path] + $process.PrivateMemorySize64 } } catch { } finally { $process.Dispose() }
    }
    $groups = [ordered]@{}; $titles = @{}; $known = @{}
    foreach ($piece in @($launchers | Where-Object { $_.Encendido })) {
        # Un servicio a pedido y parado no ocupa nada.
        if ($piece.Tipo -eq 'Servicio' -and $piece.Antes -eq 'demand' -and -not $piece.Andando) { continue }
        # Del mismo fabricante y con el mismo nombre es el mismo programa, aunque tenga partes en otra carpeta.
        $company = ''; $title = ''
        if ($piece.Programa -and -not $piece.Windows) { try { $info = [Diagnostics.FileVersionInfo]::GetVersionInfo($piece.Programa); $company = ([string]$info.CompanyName).Trim(); $title = ([string]$info.FileDescription).Trim() } catch { } }
        # Hay quien publica su programa sin completar la descripción.
        if ($title -match '[<>]|^TODO') { $title = '' }
        $folder = if ($piece.Programa) { [IO.Path]::GetDirectoryName($piece.Programa).ToLowerInvariant() } else { "$($piece.Ruta)|$($piece.Valor)".ToLowerInvariant() }
        $same = "$company|$title".ToLowerInvariant()
        $key = if ($piece.Windows) { "windows|$($piece.Valor)" } elseif ($groups.Contains($folder)) { $folder } elseif ($title -and $known[$same]) { $known[$same] } else { $folder }
        if ($title -and -not $known[$same]) { $known[$same] = $key }
        if (-not $titles[$key] -or -not $titles[$key][0]) { $titles[$key] = @($title, $company) }
        if (-not $groups.Contains($key)) { $groups[$key] = New-Object Collections.Generic.List[object] }
        $groups[$key].Add($piece)
    }
    $rows = foreach ($key in $groups.Keys) {
        $pieces = $groups[$key].ToArray(); $first = $pieces[0]
        $title, $company = $titles[$key]
        $app = @($apps | Where-Object { $_ -and $_.Carpeta -and $first.Programa -and $first.Programa.StartsWith("$($_.Carpeta)\", [StringComparison]::OrdinalIgnoreCase) } | Sort-Object { $_.Carpeta.Length } -Descending)[0]
        $name = if ($first.Windows) { $offWindows[$first.Valor][0] } elseif ($title) { $title } elseif ($app) { [string]$app.Corto } else {
            # «update-S-1-5-21…» no dice nada: sin los códigos, y si solo queda «update», con el nombre de la carpeta de arriba.
            $plain = ($first.Nombre -replace 'S-1-5-[\d\-]+|\{[0-9A-Fa-f\-]+\}|\b[0-9A-F]{12,}\b', '').Trim(' -_')
            if ($plain -match '^(?i)updat\w*$' -and $first.Programa) { "Actualizador de $([IO.Path]::GetFileName([IO.Path]::GetDirectoryName([IO.Path]::GetDirectoryName($first.Programa))))" } elseif ($plain) { $plain } else { $first.Nombre }
        }
        $text = "$name $company $(@($pieces | ForEach-Object { "$($_.Nombre) $($_.Valor)" }) -join ' ') $($first.Programa)"
        if (-not $first.Windows -and $text -match $offProtected) { continue }
        $bytes = 0L
        if (-not $first.Windows) {
            foreach ($file in @($pieces | ForEach-Object { $_.Programa } | Where-Object { $_ } | Select-Object -Unique)) { $bytes += [long]$memory[$file] }
            # De los servicios del sistema, Windows no dice qué archivo son sin ser administrador: van por número.
            foreach ($id in @($pieces | Where-Object { $_.Proceso -and -not $memory[$_.Programa] } | ForEach-Object { $_.Proceso } | Select-Object -Unique)) { $bytes += [long]$byId[$id] }
        }
        $unused = [bool]@($pieces | Where-Object { $_.Sobra }).Count -or ($app -and $app.Nivel -eq 'Poco' -and $app.UltimoUso -and ((Get-Date) - $app.UltimoUso).TotalDays -ge $unusedAppDays)
        $how = @($pieces | ForEach-Object { switch ($_.Tipo) { 'Servicio' { 'Servicio' } 'Tarea' { 'Tarea' } default { 'Arranque' } } } | Select-Object -Unique) -join ', '
        $files = @($pieces | ForEach-Object { $_.Programa } | Where-Object { $_ } | Select-Object -Unique)
        [pscustomobject]@{
            Id = $key; Nombre = $name; Como = $how; Icono = Get-ProgramIcon $files ([string]$app.Icono); Bytes = $bytes; Andando = [bool]($bytes -or @($pieces | Where-Object { $_.Andando }).Count)
            Grupo = $(if ($first.Windows) { 'Windows' } elseif ($unused) { 'SinUso' } else { 'Programa' })
            Costo = $(if ($first.Windows) { $offWindows[$first.Valor][1] } else { Get-OffCost $text ([bool]@($pieces | Where-Object { $_.Tipo -eq 'Servicio' }).Count) (-not @($pieces | Where-Object { "$title $($_.Nombre) $($_.Programa)" -notmatch '(?i)updat|upgrade|actualiz' }).Count) })
            Admin = [bool]@($pieces | Where-Object { $_.Admin }).Count; Piezas = $pieces
        }
    }
    @($rows | Sort-Object @{ Expression = 'Bytes'; Descending = $true }, Nombre)
}

# Prende o apaga las piezas, con un solo permiso para todas. Devuelve los errores por pieza.
function Write-Launchers($pieces, [bool]$on, [string]$point = '') {
    $errors = @{}; $admin = New-Object Collections.Generic.List[object]
    foreach ($piece in $pieces) {
        if ($piece.Admin) { $admin.Add($piece); continue }
        try { Set-Launcher @{ Tipo = $piece.Tipo; Ruta = $piece.Ruta; Valor = $piece.Valor; Encender = $on } $tweakOwner } catch { $errors["$($piece.Tipo)|$($piece.Ruta)|$($piece.Valor)"] = $_.Exception.Message }
    }
    if ($admin.Count) {
        $index = 0; $answers = $null
        $list = @(foreach ($piece in $admin) { @{ Indice = $index++; Tipo = $piece.Tipo; Ruta = $piece.Ruta; Valor = $piece.Valor; Encender = $on; Antes = [string]$piece.Antes; Andaba = [bool]$piece.Andando } })
        try { $answers = @(Invoke-ElevatedRemoval $list 'Set-Launcher' 'desinstalar' $point) } catch { }
        for ($i = 0; $i -lt $admin.Count; $i++) {
            $answer = @($answers | Where-Object { $_ -and [int]$_.Indice -eq $i })[0]
            $reason = if (-not $answer) { 'hacía falta el permiso de Windows' } else { [string]$answer.Error }
            if ($reason) { $errors["$($admin[$i].Tipo)|$($admin[$i].Ruta)|$($admin[$i].Valor)"] = $reason }
        }
    }
    return $errors
}

# Cierra lo que quedó abierto, salvo que tenga una ventana a la vista: ahí puede haber algo sin guardar.
function Stop-OffProcesses([string[]]$files) {
    $visible = [Sleeper]::Visible(); $open = New-Object Collections.Generic.List[string]
    foreach ($process in [Diagnostics.Process]::GetProcesses()) {
        try {
            $path = [GameBooster]::PathOf($process.Id)
            if (-not $path -or $path -notin $files -or $path.StartsWith($windowsPrefix, [StringComparison]::OrdinalIgnoreCase)) { continue }
            if ($visible.Contains($process.ProcessName)) { $open.Add($path); continue }
            $process.Kill(); [void]$process.WaitForExit(3000)
        } catch { if ($path) { $open.Add($path) } } finally { $process.Dispose() }
    }
    return $open.ToArray()
}

# Apaga los elegidos y anota cómo estaba cada pieza antes de tocarla.
function Disable-Programs($programs, $progress) {
    $programs = @($programs)
    if (-not $programs.Count) { return @() }
    if ($progress) { $progress.Texto = if (@($programs | Where-Object { $_.Admin }).Count) { 'Esperando el permiso de Windows…' } else { 'Apagando lo que elegiste…' } }
    $saved = New-Object Collections.Generic.List[object]
    foreach ($entry in @(Get-OffPrograms)) { $saved.Add($entry) }
    $script:lastPoint = ''
    $errors = Write-Launchers @($programs | ForEach-Object { $_.Piezas }) $false (Get-PointName @($programs | Where-Object { $_.Admin }).Count)
    foreach ($program in $programs) {
        $done = @($program.Piezas | Where-Object { -not $errors["$($_.Tipo)|$($_.Ruta)|$($_.Valor)"] })
        $failed = @($program.Piezas | ForEach-Object { $errors["$($_.Tipo)|$($_.Ruta)|$($_.Valor)"] } | Where-Object { $_ })
        $open = @(if ($done.Count -and -not $failed.Count) { Stop-OffProcesses @($program.Piezas | Where-Object { -not $_.Windows } | ForEach-Object { $_.Programa } | Where-Object { $_ }) })
        if ($done.Count) {
            $old = @($saved | Where-Object { $_.Id -eq $program.Id })[0]
            $keys = @($done | ForEach-Object { Get-LauncherKey $_ })
            # Si volvió con otro número, la pieza nueva reemplaza a la anotada.
            $pieces = @(if ($old) { $old.Piezas | Where-Object { (Get-LauncherKey $_) -notin $keys } }) + @($done | ForEach-Object { @{ Tipo = $_.Tipo; Ruta = $_.Ruta; Valor = $_.Valor; Nombre = $_.Nombre; Programa = $_.Programa; Admin = $_.Admin; Antes = $_.Antes; Andando = $_.Andando } })
            if ($old) { [void]$saved.Remove($old) }
            $saved.Add(@{ Id = $program.Id; Nombre = $program.Nombre; Costo = $program.Costo; Fecha = (Get-Date).ToString('o'); Piezas = $pieces })
            Write-CleanupLog 'Proceso quitado' $program.Nombre ([long]$program.Bytes) $program.Como
        }
        [pscustomobject]@{ Nombre = $program.Nombre; Ok = -not $failed.Count; Motivo = [string]$failed[0]; Abierto = [bool]$open.Count; Bytes = $(if ($open.Count -or $failed.Count) { 0L } else { [long]$program.Bytes }); Punto = $script:lastPoint }
    }
    Save-OffPrograms $saved
}

# Deja cada pieza como estaba. Lo que ya no existe se olvida.
function Enable-Programs([string[]]$ids, $progress) {
    $saved = @(Get-OffPrograms); $chosen = @($saved | Where-Object { $_.Id -in $ids })
    if (-not $chosen.Count) { return @() }
    if ($progress) { $progress.Texto = 'Volviendo a activar lo que elegiste…' }
    $errors = Write-Launchers @($chosen | ForEach-Object { $_.Piezas }) $true; $gone = 'ya no está'
    foreach ($program in $chosen) {
        $left = @($program.Piezas | Where-Object { $errors["$($_.Tipo)|$($_.Ruta)|$($_.Valor)"] -and $errors["$($_.Tipo)|$($_.Ruta)|$($_.Valor)"] -notmatch $gone })
        $reason = if ($left.Count) { [string]$errors["$($left[0].Tipo)|$($left[0].Ruta)|$($left[0].Valor)"] } else { '' }
        $program.Piezas = $left
        if (-not $left.Count) { Write-CleanupLog 'Proceso reactivado' $program.Nombre 0 '' }
        [pscustomobject]@{ Nombre = $program.Nombre; Ok = -not $left.Count; Motivo = $reason }
    }
    Save-OffPrograms $saved
}

# Si prendés una pieza desde otra parte de la app, manda eso: deja de vigilarse.
function Remove-OffPiece($item) {
    $saved = @(Get-OffPrograms)
    if (-not $saved.Count) { return }
    $key = Get-LauncherKey $item
    foreach ($program in $saved) { $program.Piezas = @($program.Piezas | Where-Object { (Get-LauncherKey $_) -ne $key }) }
    Save-OffPrograms $saved
}

# Algunos programas se vuelven a anotar al actualizarse. Lo que no pide permiso se apaga de nuevo; lo demás se avisa, una vez por día.
# Nunca abre solo un pedido de permiso.
function Watch-OffPrograms($launchers = $null) {
    $saved = @(Get-OffPrograms)
    if (-not $saved.Count) { return }
    if ($null -eq $launchers) { $launchers = @(Get-Launchers @()) }
    $on = @{}; foreach ($piece in @($launchers | Where-Object { $_.Encendido })) { $on[(Get-LauncherKey $piece)] = $piece }
    $again = New-Object Collections.Generic.List[string]; $waiting = New-Object Collections.Generic.List[string]
    foreach ($program in $saved) {
        $back = @($program.Piezas | ForEach-Object { $on[(Get-LauncherKey $_)] } | Where-Object { $_ })
        $program.Volvio = $false
        # Si lo encendiste en el Administrador de tareas, se respeta: ese ya no se vigila.
        $chosen = @($back | Where-Object { $_.Tipo -in 'Registro', 'Carpeta', 'Store' -and (Test-StartupChosen $_) } | ForEach-Object { Get-LauncherKey $_ })
        if ($chosen.Count) {
            $program.Piezas = @($program.Piezas | Where-Object { (Get-LauncherKey $_) -notin $chosen })
            $back = @($back | Where-Object { (Get-LauncherKey $_) -notin $chosen })
        }
        if (-not $back.Count) { continue }
        $errors = Write-Launchers @($back | Where-Object { -not $_.Admin }) $false
        if (@($back | Where-Object { $_.Admin }).Count -or $errors.Count) {
            $program.Volvio = $true
            if ($program.Aviso -ne (Get-Date).ToString('yyyy-MM-dd')) { $program.Aviso = (Get-Date).ToString('yyyy-MM-dd'); $waiting.Add($program.Nombre) }
        } else { $again.Add($program.Nombre); Write-CleanupLog 'Proceso quitado' $program.Nombre 0 'se había vuelto a activar solo' }
    }
    Save-OffPrograms $saved
    [pscustomobject]@{ DeNuevo = $again.ToArray(); Esperan = $waiting.ToArray() }
}
