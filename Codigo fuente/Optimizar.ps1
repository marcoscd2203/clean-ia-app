# Optimizar Windows: revisa ajustes con un efecto conocido, cambia solo lo que se pide y lo deja como estaba.
# Se carga después de Motor.ps1 y Aplicaciones.ps1. Nunca lo usa el piloto automático.
#
# Regla para sumar un ajuste: tiene que hacer algo comprobable, decir qué se pierde y poder deshacerse. No entra nada que
# baje la seguridad (Defender, Windows Update, aislamiento del núcleo) ni trucos sin efecto o que empeoran (liberar RAM, limpiar el
# registro, sacar el archivo de paginación, Win32PrioritySeparation, la «reserva de ancho de banda»). Tampoco Start_TrackProgs ni la
# fecha de último acceso de NTFS: la app los necesita para saber qué no usás.

$tweaksFile = Join-Path $dataFolder 'optimizar.json'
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
                "$cv\Explorer\Advanced" = 'ShowSyncProviderNotifications', 'Start_IrisRecommendations', 'TaskbarAnimations', 'ListviewShadow', 'ListviewAlphaSelect'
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
                "$hp\Windows\System" = 'PublishUserActivities', 'UploadUserActivities'
                "$hp\Windows\Windows Feeds" = 'EnableFeeds'
                "$hp\Windows\Windows Search" = 'AllowCortana'
                "$hp\Windows\WindowsAI" = 'DisableAIDataAnalysis'
                "$hp\Dsh" = 'AllowNewsAndInterests'
                "$hp\Edge" = 'StartupBoostEnabled', 'BackgroundModeEnabled'
                'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\Maintenance' = 'MaintenanceDisabled'
                'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' = 'SystemResponsiveness', 'NetworkThrottlingIndex'
                "$ccs\Control\GraphicsDrivers" = 'HwSchMode'
                "$ccs\Control\Session Manager\Power" = 'HiberbootEnabled'
                "$ccs\Control\Power\PowerThrottling" = 'PowerThrottlingOff'
                "$ccs\Control\FileSystem" = 'DisableDeleteNotification'
            }
            # De los servicios, solo estos y solo su forma de arrancar.
            foreach ($service in 'SysMain', 'WSearch', 'DiagTrack', 'MapsBroker', 'Fax', 'RetailDemo', 'WMPNetworkSvc', 'XblAuthManager', 'XblGameSave', 'XboxNetApiSvc', 'Spooler') { $allowed["$ccs\Services\$service"] = 'Start' }
            if (-not $allowed.ContainsKey([string]$item.Ruta) -or @($allowed[[string]$item.Ruta]) -notcontains [string]$item.Valor) { throw 'Ajuste no permitido.' }
            $isService = $item.Ruta -like "$ccs\Services\*"
            if ($isService -and ($item.Borrar -or [string]$item.Dato -notmatch '^[234]$')) { throw 'Arranque de servicio no permitido.' }
            if (-not $item.Borrar -and [string]$item.Clase -notin 'DWord', 'String') { throw 'Ese ajuste tiene un formato que no conozco, así que no lo toqué.' }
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
        'Tarea' {
            if ($item.Ruta -ne '\Microsoft\Windows\Defrag\' -or $item.Valor -ne 'ScheduledDefrag') { throw 'Tarea no permitida.' }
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
                    if ($null -ne $value) { $now = @{ Existe = $true; Clase = [string]$key.GetValueKind([string]$item.Valor); Dato = [string]$value } }
                } finally { $key.Dispose() }
            }
        }
        'Plan' {
            $active = (Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes' -ErrorAction SilentlyContinue).ActivePowerScheme
            if ($active) { $now = @{ Existe = $true; Clase = ''; Dato = ([string]$active).ToLower() } }
        }
        'Tarea' {
            $task = Get-ScheduledTask -TaskPath $item.Ruta -TaskName $item.Valor -ErrorAction SilentlyContinue
            if ($task) { $now = @{ Existe = $true; Clase = ''; Dato = $(if ([string]$task.State -eq 'Disabled') { '0' } else { '1' }) } }
        }
        'Animaciones' { $now = @{ Existe = $true; Clase = ''; Dato = [WindowsEffects]::GetAnimations() } }
    }
    return $now
}

function Test-TweakAdmin($item) { $item.Tipo -eq 'Tarea' -or $item.Ruta -like 'HKLM\*' -or $item.Ruta -like 'HKCU\Software\Policies\*' }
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
        Compilacion = $build
        Portatil = $portable; Planes = $plans; Hibernacion = ($power -and [string]$power.HibernateEnabled -eq '1')
        SistemaEn = $(if ($system) { $system.Tipo } else { '' }); HaySsd = [bool]@($disks | Where-Object { $_.Tipo -eq 'SSD' }).Count
    }
}

# Unidades internas que Windows sabe optimizar, y cuándo lo hizo por última vez. Las USB quedan afuera.
function Get-FixedDrives {
    $kinds = @{}
    try { foreach ($disk in @(Get-PhysicalDisk -ErrorAction Stop)) { $kinds[[string]$disk.DeviceId] = $disk } } catch { }
    $volumes = @{}
    foreach ($volume in @(Get-Volume -ErrorAction SilentlyContinue | Where-Object { $_.DriveLetter -and [string]$_.DriveType -eq 'Fixed' -and [string]$_.FileSystemType -in 'NTFS', 'ReFS' })) { $volumes[[string]$volume.DriveLetter] = $volume }
    foreach ($partition in @(Get-Partition -ErrorAction SilentlyContinue | Where-Object { $_.DriveLetter } | Sort-Object DriveLetter)) {
        $letter = [string]$partition.DriveLetter
        $disk = $kinds[[string]$partition.DiskNumber]
        if (-not $volumes[$letter] -or ($disk -and [string]$disk.BusType -eq 'USB')) { continue }
        $kind = switch ([string]$disk.MediaType) { 'SSD' { 'SSD' } 'HDD' { 'Disco rígido' } default { 'Disco' } }
        [pscustomobject]@{ Letra = $letter; Nombre = [string]$volumes[$letter].FileSystemLabel; Tipo = $kind; Bytes = [long]$volumes[$letter].Size }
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

    @{ Id = 'mantenimiento'; Grupo = 'Discos'; Nombre = 'Mantenimiento automático'; Sugerir = 'Recomendado'; Bien = 'Activado'; Mal = 'Apagado'; Reinicio = ''
       Que = 'Windows vuelve a optimizar los discos solo: TRIM en los SSD y desfragmentar en los rígidos.'; Costo = 'Trabaja unos minutos por día, cuando no estás usando la compu.'
       Valores = @((New-TweakValue 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\Maintenance' 'MaintenanceDisabled' 0 0),
                   @{ Tipo = 'Tarea'; Ruta = '\Microsoft\Windows\Defrag\'; Valor = 'ScheduledDefrag'; Clase = ''; Dato = '1'; Defecto = '1' }) }
    if ($pc.HaySsd) {
        @{ Id = 'trim'; Grupo = 'Discos'; Nombre = 'TRIM en los SSD'; Sugerir = 'Recomendado'; Bien = 'Activado'; Mal = 'Apagado'; Reinicio = 'equipo'
           Que = 'Windows le avisa al SSD qué espacio quedó libre. Sin eso se vuelve lento y se gasta antes.'; Costo = 'Lo borrado es más difícil de recuperar con programas especiales.'
           Valores = @(New-TweakValue 'HKLM\SYSTEM\CurrentControlSet\Control\FileSystem' 'DisableDeleteNotification' 0 0) }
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
    return $now.Existe -and $now.Dato -eq [string]$entry.Despues
}

# Estado de cada ajuste. Los que no se aplican a esta PC no aparecen.
function Get-Tweaks($pc = $null) {
    if (-not $pc) { $pc = Get-PcProfile }
    $changes = @(Get-TweakChanges)
    foreach ($tweak in @(Get-TweakCatalog $pc)) {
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
        $state = $(if ($pending.Count) { $tweak.Mal } else { $tweak.Bien })
        if ($pending.Count -and $pending.Count -lt @($tweak.Valores).Count -and $tweak.Id -eq 'sugerencias') { $state = "Falta$(if ($pending.Count -gt 1) { 'n' }) $($pending.Count)" }
        [pscustomobject]@{
            Id = $tweak.Id; Grupo = $tweak.Grupo; Nombre = $tweak.Nombre; Ahora = $state
            Estado = $(if ($pending.Count) { $tweak.Sugerir } else { 'Bien' }); Que = $tweak.Que; Costo = $tweak.Costo; Reinicio = $tweak.Reinicio
            Admin = [bool]@($pending | Where-Object { Test-TweakAdmin $_ }).Count
            AdminDeshacer = [bool]@($kept | Where-Object { Test-TweakAdmin $_ }).Count
            Pendientes = $pending.ToArray(); Cambiado = [bool]$kept.Count; Desde = $(if ($kept.Count) { [string]$change.Fecha } else { $null })
        }
    }
}

# Escribe la lista y devuelve por qué falló cada uno (vacío si salió bien). Un solo pedido de permiso para todo lo que lo necesita.
function Write-TweakValues($items) {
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
        try { $answers = @(Invoke-ElevatedRemoval $list 'Set-TweakValue') } catch { }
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
    $chosen = @(Get-Tweaks | Where-Object { $_.Id -in $ids -and @($_.Pendientes).Count })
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
            if ($value.Tipo -eq 'Registro' -and $before.Existe -and $before.Clase -notin 'DWord', 'String') { $results[$tweak.Id] = 'tiene un formato que no conozco'; continue }
            $values += @{ Tipo = $value.Tipo; Ruta = $value.Ruta; Valor = $value.Valor; Clase = $value.Clase; Existia = $before.Existe; ClaseAntes = $before.Clase; Antes = $before.Dato; Despues = [string]$value.Dato }
            $items.Add(@{ Tipo = $value.Tipo; Ruta = $value.Ruta; Valor = $value.Valor; Clase = $value.Clase; Dato = [string]$value.Dato; Borrar = $false })
        }
        if ($old) { [void]$changes.Remove($old) }
        $changes.Add(@{ Id = $tweak.Id; Nombre = $tweak.Nombre; Fecha = (Get-Date).ToString('o'); Valores = @($values) })
    }
    Save-TweakChanges $changes
    $errors = Write-TweakValues $items.ToArray()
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
        [pscustomobject]@{ Id = $tweak.Id; Nombre = $tweak.Nombre; Ok = -not $results[$tweak.Id]; Motivo = [string]$results[$tweak.Id]; Reinicio = $tweak.Reinicio }
    }
}

# Devuelve cada valor exactamente a como estaba. Lo que cambiaste vos después queda como lo dejaste.
function Undo-Tweaks([string[]]$ids, $progress) {
    $changes = @(Get-TweakChanges)
    $chosen = @($changes | Where-Object { $_.Id -in $ids })
    if (-not $chosen.Count) { return @() }
    if ($progress) { $progress.Texto = 'Dejando los ajustes como estaban…' }
    $restart = @{}; foreach ($tweak in @(Get-Tweaks)) { $restart[$tweak.Id] = $tweak.Reinicio }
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

# Junta los procesos de un mismo programa. La memoria privada es la que de verdad se libera al cerrarlo.
function Get-MemoryUse([int]$top = 12) {
    $groups = @{}
    foreach ($process in [Diagnostics.Process]::GetProcesses()) {
        try {
            $name = $process.ProcessName
            if ($name -in 'Idle', 'System', 'Registry', 'Memory Compression') { continue }
            if (-not $groups[$name]) { $groups[$name] = @{ Bytes = 0L; Procesos = 0; Titulo = '' } }
            $groups[$name].Bytes += $process.PrivateMemorySize64; $groups[$name].Procesos++
            if (-not $groups[$name].Titulo) { $groups[$name].Titulo = try { ([string]$process.MainModule.FileVersionInfo.FileDescription).Trim() } catch { '' } }
        } catch { } finally { $process.Dispose() }
    }
    $os = Get-CimInstance Win32_OperatingSystem
    $list = @($groups.Keys | Sort-Object { -$groups[$_].Bytes } | Select-Object -First $top | ForEach-Object {
        $title = $groups[$_].Titulo
        [pscustomobject]@{ Proceso = $_; Nombre = $(if ($_ -eq 'svchost') { 'Servicios de Windows' } elseif ($title) { $title } else { $_ }); Procesos = $groups[$_].Procesos; Bytes = [long]$groups[$_].Bytes }
    })
    return [pscustomobject]@{ Total = [long]$os.TotalVisibleMemorySize * 1KB; Libre = [long]$os.FreePhysicalMemory * 1KB; Programas = $list }
}
