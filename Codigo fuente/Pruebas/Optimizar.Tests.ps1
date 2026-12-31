# Pruebas de Optimizar (Pester 5 o posterior, Windows PowerShell 5.1).
# Nunca cambian el Windows de verdad: lo del usuario va a una clave de prueba, y lo que pide permiso pasa por un reemplazo.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) {
        Add-Type -Path (Join-Path $source 'Ayudantes.cs'), (Join-Path $source 'Diagnostico.cs'), (Join-Path $source 'Herramientas.cs'), (Join-Path $source 'Guardia.cs'), (Join-Path $source 'Limpieza.cs'), (Join-Path $source 'Sugerencias.cs'), (Join-Path $source 'Ventana.cs') -ReferencedAssemblies System.Windows.Forms, System.Drawing
    }
    . (Join-Path $source 'Motor.ps1')
    . (Join-Path $source 'Aplicaciones.ps1')
    . (Join-Path $source 'Optimizar.ps1')
    $dataFolder = Join-Path $TestDrive 'datos'
    [void][IO.Directory]::CreateDirectory($dataFolder)
    $logFile = Join-Path $dataFolder 'registro.log'
    $tweaksFile = Join-Path $dataFolder 'optimizar.json'
    $optimizerFile = Join-Path $dataFolder 'optimizador.json'
    $gameFile = Join-Path $dataFolder 'juego.json'; $gameLogFile = Join-Path $dataFolder 'partidas.json'; $settingsFile = Join-Path $dataFolder 'ajustes.json'; $loadFile = Join-Path $dataFolder 'carga.json'; $gameServices = @(); $gameShells = '^$'
    $learningFile = Join-Path $dataFolder 'aprendizaje.json'; $aiFolder = Join-Path $dataFolder 'ia'; $aiModelFile = Join-Path $aiFolder 'modelo.json'
    # Todo lo «HKCU» de los ajustes cae debajo de esta clave.
    $sandbox = "Software\CleanIAPrueba$PID"
    $tweakOwner = "$([Security.Principal.WindowsIdentity]::GetCurrent().User.Value)\$sandbox"
    $desktop = @{ Compilacion = 26200; Portatil = $false; Hibernacion = $true; SistemaEn = 'SSD'; HaySsd = $true
        Planes = @{ '381b4222-f694-41f0-9685-ff5bb260df2e' = 'Equilibrado'; '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c' = 'Alto rendimiento'; 'a1841308-3541-4fab-bc81-f71556f20b4a' = 'Economizador' } }
    function Set-Sandbox([string]$path, [string]$name, $value, [string]$kind = 'DWord') {
        $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey("$sandbox\$path")
        try { $key.SetValue($name, $value, $kind) } finally { $key.Dispose() }
    }
    function Get-Sandbox([string]$path, [string]$name) {
        $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey("$sandbox\$path")
        if ($key) { try { $key.GetValue($name) } finally { $key.Dispose() } }
    }
    $cv = 'Software\Microsoft\Windows\CurrentVersion'
}

AfterAll { [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKeyTree("Software\CleanIAPrueba$PID", $false) }

Describe 'Ajustes de Windows' {
    BeforeEach {
        [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKeyTree($sandbox, $false)
        if ([IO.File]::Exists($tweaksFile)) { [IO.File]::Delete($tweaksFile) }
        Mock Get-PcProfile { $desktop }
        # Como administrador, pero solo con lo del usuario, que está en la clave de prueba.
        Mock Invoke-ElevatedRemoval {
            foreach ($item in $items) {
                $failure = ''
                if ($item.Ruta -notlike 'HKCU\*') { $failure = 'no se toca en las pruebas' } else { try { Set-TweakValue $item $tweakOwner } catch { $failure = $_.Exception.Message } }
                @{ Indice = $item.Indice; Error = $failure }
            }
        }
        Mock Write-CleanupLog { }
    }

    It 'todo ajuste tiene su explicación y todos sus valores están permitidos' {
        foreach ($pc in $desktop, @{ Compilacion = 19045; Portatil = $true; Hibernacion = $true; SistemaEn = 'Disco rígido'; HaySsd = $true; Planes = $desktop.Planes }) {
            $catalog = @(Get-TweakCatalog $pc)
            @($catalog.Id | Select-Object -Unique).Count | Should -Be $catalog.Count
            foreach ($tweak in $catalog) {
                foreach ($field in 'Grupo', 'Nombre', 'Que', 'Costo', 'Bien', 'Mal') { $tweak[$field] | Should -Not -BeNullOrEmpty -Because "$($tweak.Id) necesita $field" }
                $tweak.Sugerir | Should -BeIn 'Recomendado', 'Opcional'
                foreach ($value in $tweak.Valores) {
                    $probe = $value.Clone(); $probe.Remove('Sirve'); $probe.Probar = $true
                    { Set-TweakValue $probe 'x' } | Should -Not -Throw -Because "$($tweak.Id) usa $($value.Ruta) $($value.Valor)"
                }
            }
        }
    }
    It 'rechaza lo que no está en la lista: <Ruta> <Valor>' -ForEach @(
        @{ Tipo = 'Registro'; Ruta = 'HKLM\SOFTWARE\Policies\Microsoft\Windows Defender'; Valor = 'DisableAntiSpyware'; Dato = '1' }
        @{ Tipo = 'Registro'; Ruta = 'HKCU\Software\Microsoft\GameBar'; Valor = 'Otro'; Dato = '1' }
        @{ Tipo = 'Tarea'; Ruta = '\Microsoft\Windows\WindowsUpdate\'; Valor = 'Scheduled Start'; Dato = '0' }
        @{ Tipo = 'Plan'; Ruta = ''; Valor = ''; Dato = '1 & calc' }
        @{ Tipo = 'Comando'; Ruta = ''; Valor = ''; Dato = '' }
    ) {
        { Set-TweakValue @{ Tipo = $Tipo; Ruta = $Ruta; Valor = $Valor; Clase = 'DWord'; Dato = $Dato; Probar = $true } 'x' } | Should -Throw
    }
    It 'si el valor no existe cuenta lo que hace Windows por defecto' {
        $all = @(Get-Tweaks)
        ($all | Where-Object Id -eq 'modo-juego').Estado | Should -Be 'Bien'
        ($all | Where-Object Id -eq 'publicidad').Estado | Should -Be 'Recomendado'
        ($all | Where-Object Id -eq 'transparencias').Estado | Should -Be 'Opcional'
        @($all | Where-Object Cambiado).Count | Should -Be 0
    }
    It 'pidiendo unos pocos ajustes salen iguales, y una lista vacía no significa todos' {
        $all = @(Get-Tweaks | Where-Object { $_.Id -in 'menus', 'publicidad' }); $some = @(Get-Tweaks $null @('menus', 'publicidad'))
        ($some | ConvertTo-Json -Depth 6) | Should -Be ($all | ConvertTo-Json -Depth 6); $some.Count | Should -Be 2
        @(Get-Tweaks $null @()).Count | Should -Be 0
        @(Invoke-Tweaks $null $null).Count | Should -Be 0; @(Get-TweakChanges).Count | Should -Be 0
    }
    It 'acepta otros valores buenos' {
        Set-Sandbox 'Control Panel\Desktop' 'MenuShowDelay' '0' 'String'
        (Get-Tweaks | Where-Object Id -eq 'menus').Estado | Should -Be 'Bien'
        Set-Sandbox 'Control Panel\Desktop' 'MenuShowDelay' '400' 'String'
        (Get-Tweaks | Where-Object Id -eq 'menus').Estado | Should -Be 'Opcional'
    }
    It 'aplica y deshace: lo que no existía se borra y lo que existía vuelve igual' {
        Set-Sandbox 'Control Panel\Desktop' 'MenuShowDelay' '320' 'String'
        $done = @(Invoke-Tweaks @('publicidad', 'menus') $null)
        @($done | Where-Object Ok).Count | Should -Be 2
        Get-Sandbox "$cv\AdvertisingInfo" 'Enabled' | Should -Be 0
        Get-Sandbox 'Control Panel\Desktop' 'MenuShowDelay' | Should -Be '100'
        $changed = @(Get-Tweaks | Where-Object Cambiado)
        @($changed.Id | Sort-Object) | Should -Be @('menus', 'publicidad')
        @(Undo-Tweaks @('publicidad', 'menus') $null | Where-Object Ok).Count | Should -Be 2
        Get-Sandbox "$cv\AdvertisingInfo" 'Enabled' | Should -BeNullOrEmpty
        Get-Sandbox 'Control Panel\Desktop' 'MenuShowDelay' | Should -Be '320'
        @(Get-TweakChanges).Count | Should -Be 0
    }
    It 'solo toca los valores que hacían falta' {
        Set-Sandbox "$cv\ContentDeliveryManager" 'SoftLandingEnabled' 0
        [void](Invoke-Tweaks @('sugerencias') $null)
        $saved = @(Get-TweakChanges)[0]
        @($saved.Valores | ForEach-Object Valor) | Should -Not -Contain 'SoftLandingEnabled'
        @($saved.Valores).Count | Should -Be 9
        [void](Undo-Tweaks @('sugerencias') $null)
        Get-Sandbox "$cv\ContentDeliveryManager" 'SoftLandingEnabled' | Should -Be 0
        Get-Sandbox "$cv\ContentDeliveryManager" 'SystemPaneSuggestionsEnabled' | Should -BeNullOrEmpty
    }
    It 'si Windows vuelve a encender una parte, aplicar de nuevo conserva cómo estaba el resto' {
        Set-Sandbox "$cv\ContentDeliveryManager" 'SystemPaneSuggestionsEnabled' 1
        [void](Invoke-Tweaks @('sugerencias') $null)
        Set-Sandbox "$cv\ContentDeliveryManager" 'SoftLandingEnabled' 1
        (Get-Tweaks | Where-Object Id -eq 'sugerencias').Ahora | Should -Be 'Falta 1'
        [void](Invoke-Tweaks @('sugerencias') $null)
        @(@(Get-TweakChanges)[0].Valores).Count | Should -Be 10
        [void](Undo-Tweaks @('sugerencias') $null)
        Get-Sandbox "$cv\ContentDeliveryManager" 'SystemPaneSuggestionsEnabled' | Should -Be 1
        Get-Sandbox "$cv\ContentDeliveryManager" 'SoftLandingEnabled' | Should -Be 1
        Get-Sandbox "$cv\ContentDeliveryManager" 'SubscribedContent-338388Enabled' | Should -BeNullOrEmpty
    }
    It 'lo que cambiaste vos después no se pisa' {
        Set-Sandbox 'Control Panel\Desktop' 'MenuShowDelay' '400' 'String'
        [void](Invoke-Tweaks @('menus') $null)
        Set-Sandbox 'Control Panel\Desktop' 'MenuShowDelay' '50' 'String'
        (Get-Tweaks | Where-Object Id -eq 'menus').Cambiado | Should -BeFalse
        [void](Undo-Tweaks @('menus') $null)
        Get-Sandbox 'Control Panel\Desktop' 'MenuShowDelay' | Should -Be '50'
    }
    It 'lo que pide permiso va junto, en un solo pedido, y también se deshace' {
        (Get-Tweaks | Where-Object Id -eq 'buscador').Admin | Should -BeTrue
        (@(Invoke-Tweaks @('buscador', 'publicidad') $null) | Where-Object Ok).Count | Should -Be 2
        Should -Invoke Invoke-ElevatedRemoval -Times 1 -Exactly
        Get-Sandbox 'Software\Policies\Microsoft\Windows\Explorer' 'DisableSearchBoxSuggestions' | Should -Be 1
        (Get-Tweaks | Where-Object Id -eq 'buscador').AdminDeshacer | Should -BeTrue
        [void](Undo-Tweaks @('buscador') $null)
        Get-Sandbox 'Software\Policies\Microsoft\Windows\Explorer' 'DisableSearchBoxSuggestions' | Should -BeNullOrEmpty
    }
    It 'sin permiso no cambia nada, lo dice y no lo anota como cambiado' {
        Mock Invoke-ElevatedRemoval { throw 'cancelado' }
        $done = @(Invoke-Tweaks @('buscador') $null)
        $done[0].Ok | Should -BeFalse
        $done[0].Motivo | Should -Be 'hacía falta el permiso de Windows'
        @(Get-TweakChanges).Count | Should -Be 0
    }
    It 'cada Windows ve lo suyo' {
        $ten = $desktop.Clone(); $ten.Compilacion = 19045
        $ids = @(Get-TweakCatalog $ten | ForEach-Object { $_.Id })
        $ids | Should -Contain 'cortana'
        foreach ($id in 'recall', 'menu-clasico', 'recomendados', 'juegos-ventana') { $ids | Should -Not -Contain $id }
        (Get-TweakCatalog $ten | Where-Object { $_.Id -eq 'apps-fondo' }).Valores[0].Valor | Should -Be 'GlobalUserDisabled'
        $ids = @(Get-TweakCatalog $desktop | ForEach-Object { $_.Id })
        $ids | Should -Contain 'recall'
        $ids | Should -Not -Contain 'cortana'
    }
    It 'el menú completo se quita borrando la clave entera' {
        [void](Invoke-Tweaks @('menu-clasico') $null)
        (Get-Tweaks | Where-Object Id -eq 'menu-clasico').Estado | Should -Be 'Bien'
        (@(Undo-Tweaks @('menu-clasico') $null))[0].Ok | Should -BeTrue
        $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey("$sandbox\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}")
        $key | Should -BeNullOrEmpty
    }
    It 'juegos en ventana conserva los otros ajustes de la misma línea' {
        $path = 'Software\Microsoft\DirectX\UserGpuPreferences'
        Set-Sandbox $path 'DirectXUserGlobalSettings' 'VRROptimizeEnable=0;SwapEffectUpgradeEnable=0;' 'String'
        [void](Invoke-Tweaks @('juegos-ventana') $null)
        Get-Sandbox $path 'DirectXUserGlobalSettings' | Should -Be 'VRROptimizeEnable=0;SwapEffectUpgradeEnable=1;'
        (Get-Tweaks | Where-Object Id -eq 'juegos-ventana').Cambiado | Should -BeTrue
        [void](Undo-Tweaks @('juegos-ventana') $null)
        Get-Sandbox $path 'DirectXUserGlobalSettings' | Should -Be 'VRROptimizeEnable=0;SwapEffectUpgradeEnable=0;'
    }
    It 'de un servicio solo cambia cómo arranca, y nunca lo crea ni lo borra' {
        $service = @{ Tipo = 'Registro'; Ruta = 'HKLM\SYSTEM\CurrentControlSet\Services\SysMain'; Valor = 'Start'; Clase = 'DWord'; Dato = '4'; Probar = $true }
        { Set-TweakValue $service 'x' } | Should -Not -Throw
        foreach ($change in @{ Dato = '0' }, @{ Borrar = $true }, @{ Ruta = 'HKLM\SYSTEM\CurrentControlSet\Services\WinDefend' }, @{ Ruta = 'HKLM\SYSTEM\CurrentControlSet\Services\wuauserv' }) {
            $bad = $service.Clone(); foreach ($key in $change.Keys) { $bad[$key] = $change[$key] }
            { Set-TweakValue $bad 'x' } | Should -Throw
        }
    }
    It 'un servicio que no está en la PC no aparece ni se cuenta' {
        Mock Get-TweakCatalog { @{ Id = 'x'; Grupo = 'g'; Nombre = 'n'; Sugerir = 'Opcional'; Bien = 'b'; Mal = 'm'; Reinicio = ''; Que = 'q'; Costo = 'c'; Valores = @(New-TweakService 'ZorzalNoExiste') } }
        @(Get-Tweaks).Count | Should -Be 0
    }
    It 'si no se puede deshacer queda anotado para probar de nuevo' {
        [void](Invoke-Tweaks @('buscador') $null)
        Mock Invoke-ElevatedRemoval { throw 'cancelado' }
        (@(Undo-Tweaks @('buscador') $null))[0].Ok | Should -BeFalse
        (Get-Tweaks | Where-Object Id -eq 'buscador').Cambiado | Should -BeTrue
    }
    It 'un valor con un formato raro no se toca' {
        Set-Sandbox "$cv\AdvertisingInfo" 'Enabled' ([byte[]](1, 2)) 'Binary'
        (@(Invoke-Tweaks @('publicidad') $null))[0].Ok | Should -BeFalse
        (Get-Sandbox "$cv\AdvertisingInfo" 'Enabled') | Should -Be @(1, 2)
    }
}

Describe 'Plan de energía' {
    BeforeAll {
        function Get-Plan([string]$active, [bool]$portable) {
            Mock Get-TweakValue { @{ Existe = $true; Clase = ''; Dato = $active } }
            $pc = $desktop.Clone(); $pc.Portatil = $portable
            $plan = Get-TweakCatalog $pc | Where-Object { $_.Id -eq 'plan' }
            @{ Plan = $plan; Bien = $plan.Valores[0].Dato -eq $active }
        }
    }
    It '<Caso>' -ForEach @(
        @{ Caso = 'escritorio, Equilibrado: opcional pasar a Alto'; Activo = '381b4222-f694-41f0-9685-ff5bb260df2e'; Portatil = $false; Bien = $false; Destino = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'; Sugerir = 'Opcional' }
        @{ Caso = 'escritorio, Economizador: conviene Equilibrado'; Activo = 'a1841308-3541-4fab-bc81-f71556f20b4a'; Portatil = $false; Bien = $false; Destino = '381b4222-f694-41f0-9685-ff5bb260df2e'; Sugerir = 'Recomendado' }
        @{ Caso = 'escritorio, Alto: está bien'; Activo = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'; Portatil = $false; Bien = $true; Destino = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'; Sugerir = 'Recomendado' }
        @{ Caso = 'portátil, Alto: conviene Equilibrado'; Activo = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'; Portatil = $true; Bien = $false; Destino = '381b4222-f694-41f0-9685-ff5bb260df2e'; Sugerir = 'Recomendado' }
        @{ Caso = 'portátil, Equilibrado: está bien'; Activo = '381b4222-f694-41f0-9685-ff5bb260df2e'; Portatil = $true; Bien = $true; Destino = '381b4222-f694-41f0-9685-ff5bb260df2e'; Sugerir = 'Opcional' }
        @{ Caso = 'escritorio, un plan propio: se respeta'; Activo = '4e9c9904-0000-0000-0000-dd80a9a4ab47'; Portatil = $false; Bien = $true; Destino = '4e9c9904-0000-0000-0000-dd80a9a4ab47'; Sugerir = 'Recomendado' }
    ) {
        $answer = Get-Plan $Activo $Portatil
        $answer.Bien | Should -Be $Bien
        $answer.Plan.Valores[0].Dato | Should -Be $Destino
        $answer.Plan.Sugerir | Should -Be $Sugerir
    }
}

Describe 'Con permiso de administrador' {
    It 'el script anda solo, sin el resto del motor, y rechaza lo que no corresponde' {
        # En otro PowerShell y sin permisos: los válidos solo se comprueban.
        Mock Start-Process {
            $encoded = ($ArgumentList -split ' ')[-1]
            & "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -EncodedCommand $encoded | Out-Null
            [pscustomobject]@{ } | Add-Member ScriptMethod WaitForExit { } -PassThru
        }
        $answers = @(Invoke-ElevatedRemoval @(
            @{ Indice = 0; Tipo = 'Registro'; Ruta = 'HKLM\SYSTEM\CurrentControlSet\Control\GraphicsDrivers'; Valor = 'HwSchMode'; Clase = 'DWord'; Dato = '2'; Probar = $true },
            @{ Indice = 1; Tipo = 'Registro'; Ruta = 'HKLM\SOFTWARE\Microsoft\Windows'; Valor = 'Otro'; Clase = 'DWord'; Dato = '1'; Probar = $true }) 'Set-TweakValue')
        $answers.Count | Should -Be 2
        $answers[0].Error | Should -BeNullOrEmpty
        $answers[1].Error | Should -Be 'Ajuste no permitido.'
        # Set-Launcher usa Set-StartupItem: las dos tienen que viajar al script con permisos.
        $answers = @(Invoke-ElevatedRemoval @(@{ Indice = 0; Tipo = 'Servicio'; Ruta = ''; Valor = 'WSearch'; Encender = $false; Probar = $true },
            @{ Indice = 1; Tipo = 'Servicio'; Ruta = ''; Valor = 'RpcSs'; Encender = $false; Probar = $true },
            @{ Indice = 2; Tipo = 'Registro'; Ruta = 'HKLM\SOFTWARE\Otra'; Valor = 'x'; Encender = $false }) 'Set-Launcher')
        $answers[0].Error | Should -BeNullOrEmpty
        $answers[1].Error | Should -Be 'Servicio no permitido.'
        $answers[2].Error | Should -Be 'Clave no permitida.'
    }
    It 'optimizar discos solo acepta letras de unidad' {
        { Optimize-Drive @{ Letra = 'C & calc' } '' } | Should -Throw 'Unidad no permitida.'
        Mock Invoke-ElevatedRemoval { throw 'no debería llamarse' }
        @(Invoke-DriveOptimize @('C: & calc') $null).Count | Should -Be 0
    }
    It 'optimizar discos dice cuál falló' {
        Mock Write-CleanupLog { }
        Mock Invoke-ElevatedRemoval { @{ Indice = 0; Error = '' }; @{ Indice = 1; Error = 'Windows no pudo (código 1)' } }
        $done = @(Invoke-DriveOptimize @('C', 'D') $null)
        $done[0].Ok | Should -BeTrue
        $done[1].Motivo | Should -Be 'Windows no pudo (código 1)'
    }
}

# Un registro de mentira en memoria: acá está todo en HKLM y no se puede tocar de verdad.
Describe 'Seguridad y actualizaciones' {
    BeforeEach {
        if ([IO.File]::Exists($tweaksFile)) { [IO.File]::Delete($tweaksFile) }
        $script:registry = @{}; $script:tamper = $false
        $edition = @{ Version = '25H2'; Producto = 'Windows 11'; Home = $false; Insider = $false }
        Mock Get-WindowsEdition { $edition }
        Mock Get-TweakValue { $key = "$($item.Ruta)|$($item.Valor)"; if ($script:registry.ContainsKey($key)) { @{ Existe = $true; Clase = 'DWord'; Dato = $script:registry[$key] } } else { @{ Existe = $false; Clase = [string]$item.Clase; Dato = '' } } }
        Mock Write-TweakValues {
            foreach ($item in $items) {
                $probe = $item.Clone(); $probe.Probar = $true; Set-TweakValue $probe 'x'
                if ($item.Borrar) { $script:registry.Remove("$($item.Ruta)|$($item.Valor)") } else { $script:registry["$($item.Ruta)|$($item.Valor)"] = [string]$item.Dato }
            }
            @{}
        }
        Mock Get-DefenderStatus { @{ Activo = $script:registry["$rtp|DisableRealtimeMonitoring"] -ne '1'; Candado = $script:tamper; Otro = $false } }
        Mock Write-CleanupLog { }
        Mock Get-Tweaks { }
        $wu = 'HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'; $rtp = 'HKLM\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection'
    }
    It 'todos los modos usan valores permitidos' {
        foreach ($control in Get-ModeCatalog) {
            foreach ($mode in $control.Modos) {
                foreach ($name in $mode.Datos.Keys) { @($control.Valores.Valor) | Should -Contain $name }
                foreach ($value in $control.Valores) {
                    $probe = $value.Clone(); $probe.Dato = [string]$mode.Datos[$value.Valor]; $probe.Borrar = -not $mode.Datos.ContainsKey($value.Valor); $probe.Probar = $true
                    { Set-TweakValue $probe 'x' } | Should -Not -Throw
                }
            }
        }
    }
    It 'cada modo de actualizaciones queda como se eligió: <_>' -ForEach 'seguridad', 'manual', 'apagadas', 'automaticas' {
        @(Set-SystemModes @(@{ Id = 'actualizaciones'; Modo = $_ }) $null)[0].Ok | Should -BeTrue
        (Get-SecurityState).Modos.actualizaciones | Should -Be $_
    }
    It 'solo seguridad se queda en la versión actual y sigue automática' {
        [void](Set-SystemModes @(@{ Id = 'actualizaciones'; Modo = 'seguridad' }) $null)
        $script:registry["$wu|TargetReleaseVersionInfo"] | Should -Be '25H2'
        $script:registry.ContainsKey("$wu\AU|NoAutoUpdate") | Should -BeFalse
    }
    It 'apagar las actualizaciones no toca el servicio, que la Store necesita' {
        [void](Set-SystemModes @(@{ Id = 'actualizaciones'; Modo = 'apagadas' }) $null)
        @($script:registry.Keys | Where-Object { $_ -like '*Services*' }).Count | Should -Be 0
        $service = @{ Tipo = 'Registro'; Ruta = 'HKLM\SYSTEM\CurrentControlSet\Services\wuauserv'; Valor = 'Start'; Clase = 'DWord'; Probar = $true }
        { Set-TweakValue ($service + @{ Dato = '4' }) 'x' } | Should -Throw
        { Set-TweakValue ($service + @{ Dato = '3' }) 'x' } | Should -Not -Throw
    }
    It 'si otro programa apagó el servicio, lo vuelve a habilitar' {
        $script:registry['HKLM\SYSTEM\CurrentControlSet\Services\wuauserv|Start'] = '4'
        (Get-SecurityState).ServicioApagado | Should -BeTrue
        [void](Set-SystemModes @(@{ Id = 'actualizaciones'; Modo = 'automaticas' }) $null)
        $script:registry['HKLM\SYSTEM\CurrentControlSet\Services\wuauserv|Start'] | Should -Be '3'
    }
    It 'pasar por varios modos conserva lo que había antes de la app' {
        $script:registry["$wu\AU|AUOptions"] = '2'; $script:registry["$wu|ExcludeWUDriversInQualityUpdate"] = '1'
        foreach ($mode in 'seguridad', 'apagadas', 'automaticas') { [void](Set-SystemModes @(@{ Id = 'actualizaciones'; Modo = $mode }) $null) }
        $script:registry.Count | Should -Be 0
        (Get-SecurityState).Cambiado | Should -BeTrue
        @(Undo-Tweaks @('actualizaciones') $null)[0].Ok | Should -BeTrue
        $script:registry.Count | Should -Be 2
        $script:registry["$wu\AU|AUOptions"] | Should -Be '2'
        (Get-SecurityState).Cambiado | Should -BeFalse
    }
    It 'volver al punto de partida no deja nada para deshacer' {
        foreach ($mode in 'apagadas', 'automaticas') { [void](Set-SystemModes @(@{ Id = 'actualizaciones'; Modo = $mode }) $null) }
        @(Get-TweakChanges).Count | Should -Be 0
    }
    It 'Defender se apaga y se vuelve a encender sin dejar rastros' {
        @(Set-SystemModes @(@{ Id = 'defender'; Modo = 'apagado' }) $null)[0].Ok | Should -BeTrue
        (Get-SecurityState).Modos.defender | Should -Be 'apagado'
        @(Set-SystemModes @(@{ Id = 'defender'; Modo = 'encendido' }) $null)[0].Ok | Should -BeTrue
        (Get-SecurityState).Modos.defender | Should -Be 'encendido'
        $script:registry.Count | Should -Be 0
    }
    It 'recuerda que Defender quedó apagado, sin insistir' {
        [void](Set-SystemModes @(@{ Id = 'defender'; Modo = 'apagado' }) $null); $now = Get-Date
        Test-DefenderReminder @{} $now | Should -Be 0
        Test-DefenderReminder @{} $now.AddHours(2.5) | Should -Be 2
        Test-DefenderReminder @{ UltimoAvisoDefender = $now.AddHours(1).ToString('o') } $now.AddHours(2.5) | Should -Be 0
        [void](Set-SystemModes @(@{ Id = 'defender'; Modo = 'encendido' }) $null)
        Test-DefenderReminder @{} $now.AddHours(2.5) | Should -Be 0
    }
    It 'con la protección contra alteraciones no toca Defender y dice qué falta' {
        $script:tamper = $true
        $done = @(Set-SystemModes @(@{ Id = 'defender'; Modo = 'apagado' }) $null)
        $done[0].Ok | Should -BeFalse
        $done[0].Motivo | Should -BeLike '*Protección contra alteraciones*'
        Should -Invoke Write-TweakValues -Times 0 -Exactly
        $script:registry.Count | Should -Be 0
    }
    It 'un modo inventado no pasa' { { Set-SystemModes @(@{ Id = 'defender'; Modo = 'otro' }) $null } | Should -Throw 'Opción no permitida.' }
    It 'excluir rechaza lo demasiado amplio: <_>' -ForEach 'C:\', 'C:\Windows', 'C:\Windows\System32', 'C:\Program Files', 'C:\Users', 'C:\Users\x\Downloads', 'C:\Users\x\AppData\Local\Temp', 'C:\Users\x', '\\otra\carpeta', 'C:\juegos\*.exe', 'C:\Program Files\..\Windows', 'C:\zorzal-no-existe' {
        { Test-ExclusionPath $_ } | Should -Throw
    }
    It 'excluir acepta la carpeta de un programa' {
        $folder = Join-Path $TestDrive 'programa'; [void][IO.Directory]::CreateDirectory($folder)
        Test-ExclusionPath "$folder\" | Should -Be $folder
    }
    # Defender revisa los tres archivos juntos, como los arma Launcher.cs: por separado puede no decir nada.
    It 'el motor completo carga sin que el antivirus lo bloquee' {
        $source = Split-Path $PSScriptRoot
        $text = @('Motor.ps1', 'Aplicaciones.ps1', 'Optimizar.ps1', 'Asistente.ps1', 'Diagnostico.ps1', 'Herramientas.ps1', 'Cuidado.ps1', 'Utiles.ps1' | ForEach-Object { [IO.File]::ReadAllText("$source\$_") }) -join "`r`n"
        $shell = [PowerShell]::Create()
        try { { $shell.AddScript($text).Invoke() } | Should -Not -Throw } finally { $shell.Dispose() }
    }
}

Describe 'Frenos ocultos' {
    BeforeAll {
        $repair = @{}; $plan = '381b4222-f694-41f0-9685-ff5bb260df2e'
        foreach ($tweak in Get-TweakCatalog ($desktop + @{ PlanActivo = $plan; Plan = $plan })) { if ($tweak.Grupo -eq 'Reparar') { $repair[$tweak.Id] = $tweak } }
        function New-LimitFacts { @{ Modulos = @(@{ Bytes = 8GB; Tipo = 26; Nominal = 3200; Ahora = 3200; Pieza = 'X'; Lugar = 'P0 CHANNEL A DIMM 1' }, @{ Bytes = 8GB; Tipo = 26; Nominal = 3200; Ahora = 3200; Pieza = 'X'; Lugar = 'P0 CHANNEL B DIMM 1' }); Ranuras = 4; Portatil = $false; Hilos = 12; Opciones = ' NOEXECUTE=OPTIN'; Visible = 15.9GB; Pantallas = @(@{ Now = 144; Max = 144 }) } }
        function Get-Bad($facts) { @(Get-HiddenLimits $facts | Where-Object { $_.Estado -eq 'Mirar' } | ForEach-Object { $_.Id }) -join ',' }
    }
    It 'reconoce lo que está bien y lo que frena: <Id> = <Dato>' -ForEach @(
        @{ Id = 'turnos'; Dato = '2'; Bien = $true }, @{ Id = 'turnos'; Dato = '38'; Bien = $true }, @{ Id = 'turnos'; Dato = '24'; Bien = $false }, @{ Id = 'turnos'; Dato = '22'; Bien = $false }
        @{ Id = 'memoria-virtual'; Dato = ''; Bien = $false }, @{ Id = 'memoria-virtual'; Dato = 'D:\pagefile.sys 0 0'; Bien = $true }
        @{ Id = 'cache-servidor'; Dato = '1'; Bien = $false }, @{ Id = 'red-ventana'; Dato = 'disabled'; Bien = $false }, @{ Id = 'red-ventana'; Dato = 'normal'; Bien = $true }
    ) { [bool](Test-TweakValue $repair[$Id].Valores[0] @{ Existe = $true; Clase = ''; Dato = $Dato }) | Should -Be $Bien }
    It 'si están como vienen, no ocupan lugar en la lista; si frenan, aparecen' {
        Mock Get-TweakCatalog { $repair['cache-servidor'] }; Mock Get-TweakChanges { @() }
        Mock Get-TweakValue { @{ Existe = $true; Clase = 'DWord'; Dato = '0' } }; @(Get-Tweaks).Count | Should -Be 0
        Mock Get-TweakValue { @{ Existe = $true; Clase = 'DWord'; Dato = '1' } }; @(Get-Tweaks)[0].Ahora | Should -Be 'De servidor'
    }
    It 'solo acepta los valores previstos' {
        $memory = @{ Tipo = 'Registro'; Ruta = 'HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management'; Valor = 'PagingFiles'; Clase = 'MultiString'; Probar = $true }
        foreach ($good in '', '?:\pagefile.sys', "C:\pagefile.sys 0 0`nD:\pagefile.sys 1024 4096") { { Set-TweakValue ($memory + @{ Dato = $good }) '' } | Should -Not -Throw }
        foreach ($bad in 'C:\otro.sys', "C:\pagefile.sys`n", '\\servidor\pagefile.sys') { { Set-TweakValue ($memory + @{ Dato = $bad }) '' } | Should -Throw }
        { Set-TweakValue ($memory + @{ Dato = ''; Borrar = $true }) '' } | Should -Throw
        { Set-TweakValue @{ Tipo = 'Red'; Dato = 'normal & calc'; Probar = $true } '' } | Should -Throw
        { Set-TweakValue @{ Tipo = 'Red'; Dato = 'normal'; Probar = $true } '' } | Should -Not -Throw
        { Set-TweakValue @{ Tipo = 'Tope'; Ruta = $plan; Dato = '100'; Probar = $true } '' } | Should -Not -Throw
        foreach ($bad in '4', '101', '100 & calc') { { Set-TweakValue @{ Tipo = 'Tope'; Ruta = $plan; Dato = $bad; Probar = $true } '' } | Should -Throw }
        { Set-TweakValue @{ Tipo = 'Tope'; Ruta = 'x & calc'; Dato = '100'; Probar = $true } '' } | Should -Throw
    }
    It 'una PC bien armada no tiene nada para mirar' { Get-Bad (New-LimitFacts) | Should -Be '' }
    It 'encuentra la memoria sin XMP, aunque el módulo informe la básica o la placa informe la mitad' {
        $f = New-LimitFacts; foreach ($m in $f.Modulos) { $m.Ahora = 2133 }; Get-Bad $f | Should -Be 'velocidad'
        foreach ($m in $f.Modulos) { $m.Nominal = 2133; $m.Pieza = 'EJ-3200C16D' }; Get-Bad $f | Should -Be 'velocidad'
        foreach ($m in $f.Modulos) { $m.Ahora = 1600 }; Get-Bad $f | Should -Be ''
    }
    It 'encuentra un solo canal' {
        $f = New-LimitFacts; $f.Modulos[1].Lugar = 'P0 CHANNEL A DIMM 2'; Get-Bad $f | Should -Be 'canal'
        $f.Modulos = @($f.Modulos[0]); $f.Visible = 7.9GB; Get-Bad $f | Should -Be 'canal'
        $f.Portatil = $true; Get-Bad $f | Should -Be ''
    }
    It 'encuentra núcleos, memoria y monitor limitados' {
        $f = New-LimitFacts; $f.Opciones = ' NUMPROC=4'; $f.Visible = 4GB; $f.Pantallas = @(@{ Now = 60; Max = 144 }); Get-Bad $f | Should -Be 'oculta,nucleos,monitor'
        $f = New-LimitFacts; $f.Opciones = ' NUMPROC=12'; $f.Pantallas = @(@{ Now = 60; Max = 60 }); Get-Bad $f | Should -Be ''
    }
    It 'sugiere apagar la superposición de NVIDIA solo si está abierta' {
        $f = New-LimitFacts; $f.Superpuesta = 310MB; Get-Bad $f | Should -Be 'superposicion'; $f.Superpuesta = 0L; Get-Bad $f | Should -Be ''
    }
    It 'sugiere optimizar los discos solo si hace falta' {
        $f = New-LimitFacts; $f.Discos = @(@{ Letra = 'D'; Consejo = 'Conviene' }, @{ Letra = 'C'; Consejo = 'Bien' }); Get-Bad $f | Should -Be 'discos'
        $f.Discos = @(@{ Letra = 'C'; Consejo = 'Bien' }); Get-Bad $f | Should -Be ''
    }
    It 'sin datos no inventa' { @(Get-HiddenLimits @{ Modulos = @(); Ranuras = 0; Portatil = $false; Hilos = 0; Opciones = ''; Visible = 0; Pantallas = @() }).Count | Should -Be 0 }
    It 'dice qué cambios esperan un reinicio' {
        Mock Get-TweakCatalog { $repair['cache-servidor'] }; Mock Get-TweakValue { @{ Existe = $true; Clase = 'DWord'; Dato = '0' } }; Mock Test-TweakKept { $true }
        Mock Get-TweakChanges { @{ Id = 'cache-servidor'; Fecha = '2026-05-02T10:00:00'; Valores = @(@{ Tipo = 'Registro'; Valor = 'LargeSystemCache' }) } }
        Mock Get-BootTime { [DateTime]'2026-05-01' }; @(Get-Tweaks)[0].Ahora | Should -Be 'Falta reiniciar'
        Mock Get-BootTime { [DateTime]'2026-05-03' }; @(Get-Tweaks)[0].FaltaReiniciar | Should -BeFalse
    }
}

Describe 'Datos de la PC para el análisis' {
    It 'lee los discos una sola vez y usa lo que ya le dieron' {
        Mock Get-FixedDrives { [pscustomobject]@{ Letra = $systemRoot.Substring(0, 1); Nombre = 'Prueba'; Tipo = 'SSD'; Bytes = 100GB; Libre = 50GB; Salud = 0; Volumen = '' } }
        $facts = Get-SystemFacts @()
        Should -Invoke Get-FixedDrives -Times 1 -Exactly
        $facts.Disco | Should -Be 'SSD'
        @($facts.Limites | Where-Object { $_.Id -eq 'discos' }).Count | Should -Be 1
        [void](Get-SystemFacts @() $facts.Pc)
        Should -Invoke Get-FixedDrives -Times 1 -Exactly
    }
}

Describe 'Análisis del sistema' {
    BeforeEach {
        $script:facts = @{ Pc = $desktop; Windows = 'Windows 11 25H2'; Insider = $false; Ram = 8GB; RamLibre = 1GB; Nucleos = 4; Procesador = 10; Disco = 'SSD'; DiscoLibre = 40; Encendida = 1; Arranque = 4; Xbox = $false; Outlook = $false; Usos = @(); EdgePrincipal = $false }
        $script:ids = 'widgets', 'xbox', 'telemetria', 'impresion', 'apps-fondo', 'indice', 'firewall'
        Mock Get-SystemFacts { $script:facts }
        Mock Get-Tweaks { foreach ($tweak in Get-TweakCatalog $desktop) { if ($tweak.Id -in $script:ids) { [pscustomobject]@{ Id = $tweak.Id; Grupo = $tweak.Grupo; Nombre = $tweak.Nombre; Estado = $tweak.Sugerir; Costo = $tweak.Costo; Admin = $true } } } }
        Mock Write-CleanupLog { }
        if ([IO.Directory]::Exists($aiFolder)) { [IO.Directory]::Delete($aiFolder, $true) }
    }
    It 'distingue una PC liviana de una cargada y dice por qué' {
        (Get-SystemLoad $script:facts).Nivel | Should -Be 2
        $fast = $script:facts.Clone(); $fast.Ram = 32GB; $fast.RamLibre = 20GB; $fast.Nucleos = 12
        (Get-SystemLoad $fast).Nivel | Should -Be 0
        $old = $fast.Clone(); $old.Disco = 'Disco rígido'
        (Get-SystemLoad $old).Motivos | Should -Contain 'Windows está en un disco rígido'
    }
    It 'nunca propone lo que rompe algo que se usa, ni Defender o las actualizaciones' {
        $plan = @((Get-SystemAnalysis @()).Plan.Id)
        $plan | Should -Contain 'widgets'; $plan | Should -Contain 'firewall'; $plan | Should -Contain 'xbox'
        foreach ($id in 'impresion', 'apps-fondo', 'indice', 'defender', 'actualizaciones', 'nucleo') { $plan | Should -Not -Contain $id }
        $script:facts.Xbox = $true; $script:facts.Insider = $true
        $plan = @((Get-SystemAnalysis @()).Plan.Id)
        $plan | Should -Not -Contain 'xbox'; $plan | Should -Not -Contain 'telemetria'
    }
    It 'suma los programas de arranque que sobran, no los delicados' {
        $startup = @([pscustomobject]@{ Id = 'a'; Nombre = 'Viejo'; Encendido = $true; Sobra = $true; Cuidado = $false; Admin = $false; Motivo = 'm' }
                     [pscustomobject]@{ Id = 'b'; Nombre = 'Antivirus'; Encendido = $true; Sobra = $true; Cuidado = $true; Admin = $false; Motivo = 'm' })
        $items = @((Get-SystemAnalysis $startup).Plan | Where-Object { $_.Tipo -eq 'Arranque' })
        $items.Count | Should -Be 1
        $items[0].Id | Should -Be 'arranque|a'
    }
    It 'la IA aprende de lo que se rechaza, sin mezclarse con las sugerencias' {
        Install-AIEngine
        $tweaks = @(Get-Tweaks)
        foreach ($i in 1..10) { Register-TweakDecision $tweaks @('firewall', 'xbox') 2 }
        $learning = Get-Learning
        [int]$learning.Modelo.Ejemplos | Should -Be 0
        [int]$learning.Modelo.Optimizar.Ejemplos | Should -Be (10 * $tweaks.Count)
        $tune = Get-SystemAnalysis @()
        $tune.ConIA | Should -BeTrue
        ($tune.Plan | Where-Object Id -eq 'firewall').Marcado | Should -BeTrue
        @($tune.Plan | Where-Object { $_.Id -eq 'widgets' -and $_.Marcado }).Count | Should -Be 0
    }
    It 'sin la IA instalada el análisis anda igual y no guarda nada' {
        Register-TweakDecision @(Get-Tweaks) @() 2
        Test-AIInstalled | Should -BeFalse
        (Get-SystemAnalysis @()).ConIA | Should -BeFalse
    }
    It 'cancelar el permiso no cuenta como rechazo' {
        Install-AIEngine
        $plan = @((Get-SystemAnalysis @()).Plan)
        Mock Invoke-Tweaks { [pscustomobject]@{ Id = 'widgets'; Nombre = 'Widgets'; Ok = $false; Motivo = 'x'; Reinicio = '' } }
        [void](Invoke-SystemPlan $plan @('widgets') 2 $null)
        (Get-Learning).Modelo.Optimizar | Should -BeNullOrEmpty
    }
}

Describe 'Perfiles de uso' {
    BeforeAll {
        function Get-Score([string]$id, [string[]]$uses, $change = @{}) {
            $facts = @{ Ram = 16GB; Nucleos = 8; Disco = 'Disco rígido'; Insider = $false; Xbox = $false; Outlook = $false; EdgePrincipal = $false; Usos = $uses }
            foreach ($key in $change.Keys) { $facts[$key] = $change[$key] }
            $tweak = Get-TweakCatalog $desktop | Where-Object { $_.Id -eq $id }
            Get-TweakScore ([pscustomobject]@{ Id = $id; Grupo = $tweak.Grupo; Estado = $tweak.Sugerir }) $facts 2
        }
    }
    It 'cada uso suma lo suyo, y juntos también' {
        $all = 'juegos', 'internet', 'oficina'
        foreach ($pair in @('gpu', 'juegos'), @('menus', 'oficina')) {
            Get-Score $pair[0] @() | Should -Be 0
            Get-Score $pair[0] @($pair[1]) | Should -BeGreaterOrEqual 60
            Get-Score $pair[0] $all | Should -BeGreaterOrEqual 60
        }
    }
    It 'lo que un uso necesita no se toca aunque a otro le convenga' {
        Get-Score 'xbox' @('oficina') | Should -BeGreaterThan 0
        Get-Score 'xbox' @('juegos', 'oficina') | Should -Be 0
        Get-Score 'indice' @('juegos') | Should -BeGreaterThan 0
        Get-Score 'indice' @('juegos', 'oficina') | Should -Be 0
        Get-Score 'edge' @('internet') @{ EdgePrincipal = $true } | Should -Be 0
    }
    It 'para juegos no propone quitar el freno de los programas de fondo' { Get-Score 'limite-energia' @('juegos') | Should -Be 0 }
    It 'los avisos de permiso de Windows no se proponen' { Get-Score 'uac' @() | Should -Be 0; (Get-TweakCatalog $desktop | Where-Object { $_.Id -eq 'uac' }).Sugerir | Should -Be 'Opcional' }
}

Describe 'Dormir lo que no se usa' {
    BeforeAll {
        $script:root = Join-Path $TestDrive 'dormir'; $script:note = Join-Path $TestDrive 'dormidos.txt'
        foreach ($name in 'sinusar', 'padre') { [void][IO.Directory]::CreateDirectory("$root\$name"); [IO.File]::Copy("$env:SystemRoot\System32\PING.EXE", "$root\$name\$name.exe") }
    }
    BeforeEach { 
        $middle = Start-Process "$env:SystemRoot\System32\cmd.exe" "/c start `"`" /b `"$root\sinusar\sinusar.exe`" -n 120 127.0.0.1" -PassThru -WindowStyle Hidden; $middle.WaitForExit()
        $script:nap = @([Diagnostics.Process]::GetProcessesByName('sinusar'))[0]
        # En GitHub las pruebas corren con prioridad baja, y se hereda. Y al nacer un programa usa el procesador: se lo deja calmar.
        $nap.PriorityClass = 'Normal'
        while (((Get-Date) - $nap.StartTime).TotalSeconds -lt 2) { Start-Sleep -Milliseconds 100 }
    }
    AfterEach { [Sleeper]::WakeAll(); if (-not $nap.HasExited) { $nap.Kill(); $nap.WaitForExit() } }
    It 'duerme el que no se usa, y lo despierta al volver' {
        # Solo se permite tocar el programa de la prueba.
        [Sleeper]::Configure('^(?!sinusar$)', '^$', $windowsPrefix, $note)
        [Sleeper]::Sweep(0, 0) | Should -Be 1
        $nap.Refresh(); $nap.PriorityClass | Should -Be 'BelowNormal'
        [IO.File]::Exists($note) | Should -BeTrue
        [Sleeper]::Wake('sinusar')
        $nap.Refresh(); $nap.PriorityClass | Should -Be 'Normal'
        # Recién usado: no se vuelve a dormir.
        [Sleeper]::Sweep(5, 0) | Should -Be 0
        [IO.File]::Exists($note) | Should -BeFalse
    }
    It 'al que trabaja fuerte sin ventana le pide que ceda el turno, sin frenarlo' {
        $busy = "$root\cede"; [void][IO.Directory]::CreateDirectory($busy); [IO.File]::Copy("$PSHOME\powershell.exe", "$busy\cede.exe", $true)
        $work = Start-Process "$busy\cede.exe" '-NoProfile -Command "while($true){}"' -PassThru -WindowStyle Hidden
        try {
            $work.PriorityClass = 'Normal'; Start-Sleep -Seconds 3
            [Sleeper]::Configure('.', '^$', $windowsPrefix, $note); [Sleeper]::Courtesy('^(?!cede$)')
            [void][Sleeper]::Sweep(5, 0); $work.Refresh(); $work.PriorityClass | Should -Be 'BelowNormal'
            @([Sleeper]::Yielding) | Should -Be @('cede'); [Sleeper]::Count | Should -Be 0; [Sleeper]::CloseUnused(0, 0) | Should -Be 0; $work.HasExited | Should -BeFalse
            # Queda anotado, y al pasar adelante vuelve a lo suyo.
            [IO.File]::ReadAllText($note) | Should -Match "^$($work.Id)\|"
            [Sleeper]::Wake('cede'); $work.Refresh(); $work.PriorityClass | Should -Be 'Normal'; @([Sleeper]::TakeNotes()) -like '*|cede|*' | Should -HaveCount 0
            # Apagado, a nadie se le pide nada.
            [Sleeper]::Courtesy(''); [void][Sleeper]::Sweep(5, 0); $work.Refresh(); $work.PriorityClass | Should -Be 'Normal'
            [Sleeper]::Courtesy('cede'); [void][Sleeper]::Sweep(5, 0); $work.Refresh(); $work.PriorityClass | Should -Be 'Normal'
        } finally { [Sleeper]::Courtesy(''); [Sleeper]::WakeAll(); $work.Kill(); $work.WaitForExit() }
    }
    It 'nunca le pide que ceda a <_>' -ForEach 'python', 'ollama', 'discord', 'obs64', 'spotify', 'hpscan' { $_ | Should -Match "(?i)$yieldNever" }
    It 'a <_> sí se lo puede pedir' -ForEach 'qemu-system-x86_64-headless', 'ffmpeg', 'handbrake', 'cl', 'node' { $_ | Should -Not -Match "(?i)$yieldNever" }
    It 'mide el procesador, y no duerme lo que está trabajando fuerte' {
        # Un programa desconocido que ocupa un núcleo entero.
        [IO.File]::Copy("$env:SystemRoot\System32\cmd.exe", "$root\padre\ocupado.exe", $true)
        $middle = Start-Process "$env:SystemRoot\System32\cmd.exe" "/c start `"`" /b `"$root\padre\ocupado.exe`" /c `"for /l %i in (0,0,1) do @rem`"" -PassThru -WindowStyle Hidden; $middle.WaitForExit()
        $busy = @([Diagnostics.Process]::GetProcessesByName('ocupado'))[0]
        try {
            $busy.PriorityClass = 'Normal'
            Measure-Background @($busy.Id) 1500 | Should -BeGreaterThan (40 / [Environment]::ProcessorCount)
            [Sleeper]::Configure('^(?!ocupado$)', '^$', $windowsPrefix, $note)
            [Sleeper]::Sweep(0, 0) | Should -Be 0
            $busy.Refresh(); $busy.PriorityClass | Should -Be 'Normal'
        } finally { $busy.Kill(); $busy.WaitForExit() }
    }
    It 'con un juego lento baja un escalón más, y vuelve a como estaba' {
        $done = [GameBooster]::Quiet($nap.Id); [GameBooster]::Press($nap.Id) | Should -BeTrue; $nap.Refresh(); $nap.PriorityClass | Should -Be 'Idle'
        [GameBooster]::Restore($nap.Id, $done); $nap.Refresh(); $nap.PriorityClass | Should -Be 'Normal'
        [GameBooster]::Press($nap.Id) | Should -BeFalse
    }
    It 'también cede el disco y la placa, y con poca memoria la suya aunque ya durmiera' {
        [Sleeper]::Configure('^(?!sinusar$)', '^$', $windowsPrefix, $note); $before = [GameBooster]::Shape($nap.Id)
        [Sleeper]::Sweep(0, 0) | Should -Be 1
        if ($before[0] -eq 2) { [GameBooster]::Shape($nap.Id)[0] | Should -Be 1 }
        $full = $nap.WorkingSet64; [void][Sleeper]::Sweep(0, 100); $nap.Refresh(); $nap.WorkingSet64 | Should -BeLessThan $full
        [Sleeper]::Wake('sinusar'); [GameBooster]::Shape($nap.Id)[0..1] | Should -Be $before[0..1]
    }
    It 'respeta al que la IA deja despierto, y lo despierta si ya dormía' {
        [Sleeper]::Configure('^(?!sinusar$)', '^$', $windowsPrefix, $note); [void][Sleeper]::TakeNotes()
        try {
            [Sleeper]::Avoid(@('SinUsar')); [Sleeper]::Sweep(0, 0) | Should -Be 0
            [Sleeper]::Avoid(@()); [Sleeper]::Sweep(0, 0) | Should -Be 1
            [Sleeper]::Wake('sinusar')
            @([Sleeper]::TakeNotes()) -like 'pronto|sinusar|*' | Should -HaveCount 1
            @([Sleeper]::Candidates()) -like 'sinusar|*' | Should -HaveCount 1
        } finally { [Sleeper]::Avoid(@()) }
    }
    It 'pasa de una copia a la otra sin despertarse' {
        [Sleeper]::Configure('^(?!sinusar$)', '^$', $windowsPrefix, $note); [Sleeper]::Sweep(0, 0) | Should -Be 1
        $packed = @([Sleeper]::Pack()); $packed | Should -HaveCount 1
        # La otra copia: no sabe de nadie y recibe los datos.
        $field = [Sleeper].GetField('naps', [Reflection.BindingFlags]'NonPublic, Static'); $field.GetValue($null).Clear()
        [Sleeper]::Unpack(@($packed[0] -replace '^(\d+)\|\d+', '$1|5')); [Sleeper]::Count | Should -Be 0
        [Sleeper]::Unpack($packed); @([Sleeper]::Names) | Should -Be @('sinusar')
        [Sleeper]::Wake('sinusar'); $nap.Refresh(); $nap.PriorityClass | Should -Be 'Normal'
    }
    Context 'cerrar lo que no se usa' {
        BeforeEach { [UseWatch]::Reset(); [UseWatch]::Begin((Get-Date).AddDays(-20)); [Sleeper]::NoClose(@()); [Sleeper]::Avoid(@()); [void][Sleeper]::TakeClosed()
            [Sleeper].GetField('tries', [Reflection.BindingFlags]'NonPublic, Static').GetValue($null).Clear()
            [Sleeper]::Configure('^(?!sinusar$)', '^$', $windowsPrefix, $note); [void][Sleeper]::Sweep(0, 0) }
        AfterAll { [UseWatch]::Reset(); [Sleeper]::NoClose(@()) }
        It 'cierra el que duerme, no tiene ventana y no se usa hace días' {
            [Sleeper]::CloseUnused(7, 0) | Should -Be 1; $nap.HasExited | Should -BeTrue
            @([Sleeper]::TakeClosed())[0] | Should -Match '^sinusar\|.+\|\d+\|(19|20)$'; [Sleeper]::Count | Should -Be 0
        }
        It 'lo deja si <Caso>' -ForEach @(
            @{ Caso = 'todavía no se midió una semana'; Antes = { [UseWatch]::Reset(); [UseWatch]::Begin((Get-Date).AddDays(-5)) } }
            @{ Caso = 'lo usaste hace poco'; Antes = { [UseWatch]::Seen('sinusar', 'x', (Get-Date).AddDays(-2)) } }
            @{ Caso = 'elegiste no tocarlo'; Antes = { [Sleeper]::NoClose(@('SinUsar')) } }
            @{ Caso = 'está despierto'; Antes = { [Sleeper]::Wake('sinusar') } }
        ) { & $Antes; [Sleeper]::CloseUnused(7, 0) | Should -Be 0; $nap.HasExited | Should -BeFalse }
        It 'lo deja si se durmió recién' { [Sleeper]::CloseUnused(7, 30) | Should -Be 0; $nap.HasExited | Should -BeFalse }
    }
    Context 'la IA elige' {
        BeforeEach { Install-AIEngine; Reset-Learning; $script:none = @{ DormirSi = @(); DormirNo = @() } }
        AfterAll { Uninstall-AIEngine }
        It 'arranca con criterio: <n> → <si>' -ForEach @(
            @{ n = 'GoogleUpdate'; si = $true }, @{ n = 'msedge'; si = $true }, @{ n = 'zorzal'; si = $true }, @{ n = 'olk'; si = $false }, @{ n = 'Lightshot'; si = $false }) {
            (Get-SleepDecision $n "C:\Program Files\x\$n.exe" (Get-SleepModel) $none).Dormir | Should -Be $si
        }
        It 'aprende del uso, por franja del día, y cambia de idea' {
            $path = 'C:\Program Files\x\zorzal.exe'
            Register-SleepNotes @("pronto|zorzal|$path") 1
            (Get-SleepDecision 'zorzal' $path (Get-SleepModel) $none 1).Dormir | Should -BeFalse
            (Get-SleepDecision 'zorzal' $path (Get-SleepModel) $none 3).Dormir | Should -BeTrue
            foreach ($i in 1..4) { Register-SleepNotes @("descanso|zorzal|$path") 1 }
            (Get-SleepDecision 'zorzal' $path (Get-SleepModel) $none 1).Dormir | Should -BeTrue
            # Aprender de uno no cambia las sugerencias de limpieza ni los ajustes.
            (Get-Learning).Modelo.Ejemplos | Should -Be 0
        }
        It 'acierta más que las reglas solas con un uso simulado' {
            $random = New-Object Random 7; $right = 0; $rules = 0; $total = 0; $model = @{ Pesos = @{}; Ejemplos = 0; Veces = @{} }
            Mock Get-Learning { @{ Modelo = @{ Dormir = $script:trial } } }; Mock Save-Learning { $script:trial = $learning.Modelo.Dormir }; Mock Get-ProgramCompany { 'x' }
            $script:trial = $model
            # Doce programas: la mitad se usa seguido, aunque por el nombre parezca que no.
            foreach ($i in 1..240) {
                $n = $random.Next(12); $often = $n % 2 -eq 0; $path = "C:\x\prog$n.exe"
                if ($i -gt 60) { $total++; if ((Get-SleepDecision "prog$n" $path $script:trial $none 1).Dormir -ne $often) { $right++ }; if (-not $often) { $rules++ } }
                $quick = $random.NextDouble() -lt $(if ($often) { 0.85 } else { 0.15 })
                Register-SleepNotes @("$(if ($quick) { 'pronto' } else { 'descanso' })|prog$n|$path") 1
            }
            $right / $total | Should -BeGreaterThan 0.88
            $right | Should -BeGreaterThan $rules
        }
        It 'lo que elige la persona manda siempre' {
            foreach ($i in 1..5) { Register-SleepNotes @('descanso|zorzal|C:\x\zorzal.exe') }
            (Get-SleepDecision 'zorzal' 'C:\x\zorzal.exe' (Get-SleepModel) @{ DormirSi = @(); DormirNo = @('Zorzal') }).Dormir | Should -BeFalse
            (Get-SleepDecision 'olk' 'C:\x\olk.exe' (Get-SleepModel) @{ DormirSi = @('olk'); DormirNo = @() }).Dormir | Should -BeTrue
        }
        It 'sin la IA instalada decide igual, sin aprender' {
            Uninstall-AIEngine; Register-SleepNotes @('pronto|zorzal|C:\x\zorzal.exe')
            Get-SleepModel | Should -BeNullOrEmpty
            (Get-SleepDecision 'zorzal' 'C:\x\zorzal.exe' $null $none).Dormir | Should -BeTrue
        }
    }
    It 'lo que abre un programa dormido no queda frenado' {
        $info = New-Object Diagnostics.ProcessStartInfo('powershell.exe', '-NoProfile -Command "foreach ($i in 1, 2) { [void][Console]::In.ReadLine(); (Start-Process ping.exe ''-n 60 127.0.0.1'' -WindowStyle Hidden -PassThru).Id }; [void][Console]::In.ReadLine()"')
        $info.UseShellExecute = $false; $info.CreateNoWindow = $true; $info.RedirectStandardInput = $true; $info.RedirectStandardOutput = $true
        $parent = [Diagnostics.Process]::Start($info); $children = @()
        try {
            $parent.PriorityClass = 'Normal'
            $done = [GameBooster]::Quiet($parent.Id)
            foreach ($i in 1, 2) { $parent.StandardInput.WriteLine(); $children += [Diagnostics.Process]::GetProcessById([int]$parent.StandardOutput.ReadLine()) }
            $children[0].PriorityClass | Should -Be 'BelowNormal'
            [GameBooster]::Heal($children[0].Id) | Should -BeTrue
            $children[0].Refresh(); $children[0].PriorityClass | Should -Be 'Normal'
            # Al frenado a propósito no se lo toca, y al despertarlo vuelve a lo normal, no a lo heredado.
            $own = [GameBooster]::Quiet($children[1].Id)
            [GameBooster]::Heal($children[1].Id) | Should -BeFalse
            [GameBooster]::Restore($children[1].Id, $own)
            $children[1].Refresh(); $children[1].PriorityClass | Should -Be 'Normal'
            [GameBooster]::Restore($parent.Id, $done)
            $parent.Refresh(); $parent.PriorityClass | Should -Be 'Normal'
        } finally { foreach ($process in @($children) + $parent) { if (-not $process.HasExited) { $process.Kill(); $process.WaitForExit() } } }
    }
    It 'si la app se corta, la próxima vez lo despierta' {
        $done = [GameBooster]::Quiet($nap.Id)
        [IO.File]::WriteAllText($note, "$($nap.Id)|$([GameBooster]::BornAt($nap.Id))|$done")
        [Sleeper]::Configure('^(?!sinusar$)', '^$', $windowsPrefix, $note); [Sleeper]::Repair()
        $nap.Refresh(); $nap.PriorityClass | Should -Be 'Normal'
    }
    It 'no duerme lo que trabaja a propósito: <_>' -ForEach 'python', 'node', 'ffmpeg', 'qbittorrent', 'Code', 'claude', 'WhatsApp', 'Discord', 'NordVPN', 'Spotify', 'MsMpEng', 'OneDrive', 'Playnite.DesktopApp', 'MinecraftLauncher' {
        [Sleeper]::Configure($sleepKeep, $windowsHelpers, $windowsPrefix, $note)
        [Sleeper]::CanSleep($_, "C:\Program Files\x\$_.exe") | Should -BeFalse
    }
    It 'duerme ayudantes y actualizadores, nunca lo que Windows necesita' {
        [Sleeper]::Configure($sleepKeep, $windowsHelpers, $windowsPrefix, $note)
        [Sleeper]::CanSleep('GoogleUpdate', 'C:\Program Files (x86)\Google\Update\GoogleUpdate.exe') | Should -BeTrue
        [Sleeper]::CanSleep('Widgets', 'C:\Program Files\WindowsApps\x\Widgets.exe') | Should -BeTrue
        foreach ($name in 'explorer', 'dwm', 'svchost', 'csrss', 'ctfmon') { [Sleeper]::CanSleep($name, "$env:SystemRoot\System32\$name.exe") | Should -BeFalse }
    }
}

Describe 'Modo juego' {
    BeforeEach {
        foreach ($file in $gameFile, $gameLogFile, $settingsFile) { if ([IO.File]::Exists($file)) { [IO.File]::Delete($file) } }
        $script:plan = '381b4222-f694-41f0-9685-ff5bb260df2e'
        Mock Get-PcProfile { $desktop }
        Mock Test-OnBattery { $false }
        Mock Get-TweakValue { @{ Existe = $true; Clase = ''; Dato = $script:plan } }
        Mock Set-TweakValue { $script:plan = $item.Dato }
        $blank = @{ JuegosSi = @(); JuegosNo = @() }
    }
    It 'reconoce un juego: <Ruta>' -ForEach @(
        @{ Ruta = 'D:\SteamLibrary\steamapps\common\Un Juego\bin\juego.exe'; Completa = $false; Es = $true }
        @{ Ruta = 'C:\XboxGames\Otro\Content\otro.exe'; Completa = $false; Es = $true }
        @{ Ruta = 'E:\Juegos\indie\indie.exe'; Completa = $true; Es = $true }
        @{ Ruta = 'E:\Juegos\indie\indie.exe'; Completa = $false; Es = $false }
        @{ Ruta = 'E:\viejo\conocido.exe'; Completa = $false; Es = $true }
        @{ Ruta = 'C:\Program Files\Google\Chrome\Application\chrome.exe'; Completa = $true; Es = $false }
        @{ Ruta = 'C:\Program Files\VideoLAN\VLC\vlc.exe'; Completa = $true; Es = $false }
        @{ Ruta = 'C:\Windows\System32\mstsc.exe'; Completa = $true; Es = $false }
        @{ Ruta = 'C:\Program Files (x86)\Epic Games\Launcher\Portal\Binaries\Win64\EpicGamesLauncher.exe'; Completa = $false; Es = $false }
        @{ Ruta = 'D:\SteamLibrary\steamapps\common\wallpaper_engine\wallpaper64.exe'; Completa = $true; Es = $false }
        @{ Ruta = ''; Completa = $true; Es = $false }
    ) { Test-IsGame $Ruta $Completa $blank @('E:\viejo\conocido.exe') | Should -Be $Es }
    It 'lo que decís vos manda' {
        $path = 'D:\SteamLibrary\steamapps\common\Un Juego\bin\juego.exe'
        Test-IsGame $path $true @{ JuegosSi = @(); JuegosNo = @('D:\SteamLibrary\steamapps\common\Un Juego') } @() | Should -BeFalse
        # Los de capturas ocupan toda la pantalla y no son juegos.
        foreach ($name in 'Lightshot', 'ShareX', 'Greenshot', 'SnippingTool') { Test-IsGame "C:\Ejemplo\$name.exe" $true @{ JuegosSi = @(); JuegosNo = @() } @("C:\Ejemplo\$name.exe") | Should -BeFalse }
        Test-IsGame 'E:\raro\chrome.exe' $false @{ JuegosSi = @('E:\raro\chrome.exe'); JuegosNo = @() } @() | Should -BeTrue
    }
    It 'el que quitaste de la lista no vuelve ni activa el modo juego, y se recupera como estaba' {
        $folder = Join-Path $TestDrive 'quitado'; [void][IO.Directory]::CreateDirectory($folder)
        $exe = "$folder\mijuego.exe"; [IO.File]::WriteAllText($exe, 'x')
        $settings = Get-Settings; $settings.JuegosSi = @($exe); Save-Settings $settings
        $mine = { @(Get-GameList @() | Where-Object { $_.Ruta -eq $exe }) }
        $game = @(& $mine)[0]; $game | Should -Not -BeNullOrEmpty
        Set-GameHidden $game.Carpeta $true; Set-GameHidden $game.Carpeta $true
        @((Get-Settings).JuegosOcultos).Count | Should -Be 1
        @(& $mine).Count | Should -Be 0
        @(Get-GameList @() -Todos | Where-Object { $_.Oculto }).Ruta | Should -Be $exe
        Test-IsGame $exe $true (Get-Settings) @($exe) | Should -BeFalse
        Test-IsGame 'E:\otro\otro.exe' $true (Get-Settings) @() | Should -BeTrue
        [IO.File]::Exists($exe) | Should -BeTrue
        Set-GameHidden $game.Carpeta $false
        @(& $mine).Count | Should -Be 1
        Test-IsGame $exe $false (Get-Settings) @() | Should -BeTrue
    }
    It 'quita también uno de Steam, aunque siga instalado' {
        $steam = [pscustomobject]@{ Nombre = 'Juego de prueba'; SteamId = '1'; Carpeta = 'D:\SteamLibrary\steamapps\common\Prueba'; UltimoUso = $null }
        $game = @(Get-GameList @($steam) | Where-Object { $_.Nombre -eq 'Juego de prueba' })[0]
        Set-GameHidden $game.Carpeta $true
        @(Get-GameList @($steam) | Where-Object { $_.Nombre -eq 'Juego de prueba' }).Count | Should -Be 0
        Test-IsGame 'D:\SteamLibrary\steamapps\common\Prueba\bin\x.exe' $true (Get-Settings) @() | Should -BeFalse
    }
    It 'no frena lo que hace falta para jugar: <_>' -ForEach 'Discord', 'obs64', 'steam', 'NVDisplay.Container', 'lghub_agent', 'EasyAntiCheat_EOS', 'vgc', 'MsMpEng', 'Spotify', 'RTSS' {
        Test-CanQuiet $_ "C:\Program Files\x\$_.exe" 'D:\juego\' | Should -BeFalse
    }
    It 'frena lo demás, pero no Windows ni la carpeta del juego' {
        Test-CanQuiet 'chrome' 'C:\Program Files\Google\chrome.exe' 'D:\juego\' | Should -BeTrue
        Test-CanQuiet 'svchost' "$env:SystemRoot\System32\svchost.exe" 'D:\juego\' | Should -BeFalse
        Test-CanQuiet 'ayudante' 'D:\juego\ayudante.exe' 'D:\juego\' | Should -BeFalse
    }
    It 'frena los ayudantes de Windows, pero no el escritorio ni el sonido' {
        foreach ($name in 'SearchHost', 'Widgets', 'PhoneExperienceHost') { Test-CanQuiet $name "$env:SystemRoot\SystemApps\x\$name.exe" 'D:\juego\' | Should -BeTrue }
        foreach ($name in 'explorer', 'dwm', 'ctfmon', 'sihost', 'audiodg', 'TextInputHost') { Test-CanQuiet $name "$env:SystemRoot\System32\$name.exe" 'D:\juego\' | Should -BeFalse }
    }
    Context 'núcleos para los demás programas' {
        BeforeAll {
            # Lo que informa Windows de cada procesador lógico: 32 bytes. $cores: @(núcleo, clase de eficiencia).
            function Get-CoreData($cores) { [byte[]]$data = @(); $id = 256; foreach ($core in $cores) { $one = New-Object byte[] 32; $one[0] = 32; [BitConverter]::GetBytes([int]$id++).CopyTo($one, 8); $one[15] = $core[0]; $one[18] = $core[1]; $data += $one }; , $data }
        }
        It 'con todos iguales aparta un tercio, y siempre núcleos enteros' {
            [GameBooster]::PickSpare((Get-CoreData @(0..11 | ForEach-Object { , @(([Math]::Floor($_ / 2) * 2), 0) }))) | Sort-Object | Should -Be 264, 265, 266, 267
        }
        It 'si hay núcleos de bajo consumo, usa esos' {
            [GameBooster]::PickSpare((Get-CoreData (@(0..7 | ForEach-Object { , @(([Math]::Floor($_ / 2) * 2), 1) }) + @(8..11 | ForEach-Object { , @($_, 0) })))) | Should -Be 264, 265, 266, 267
        }
        It 'con menos de cuatro núcleos no reparte' { @([GameBooster]::PickSpare((Get-CoreData @(@(0, 0), @(0, 0), @(2, 0), @(2, 0))))).Count | Should -Be 0 }
        It 'con cuatro sin hilos dobles deja dos' { @([GameBooster]::PickSpare((Get-CoreData @(@(0, 0), @(1, 0), @(2, 0), @(3, 0))))).Count | Should -Be 2 }
    }
    Context 'con procesos de verdad' {
        BeforeAll {
            # Dos copias de un programa inofensivo: una hace de juego y otra de programa de fondo.
            $script:folder = Join-Path $TestDrive 'modo'
            foreach ($name in 'juego', 'fondo') { [void][IO.Directory]::CreateDirectory("$folder\$name"); [IO.File]::Copy("$env:SystemRoot\System32\PING.EXE", "$folder\$name\$name.exe") }
        }
        BeforeEach {
            $script:game = Start-Process "$folder\juego\juego.exe" '-n 120 127.0.0.1' -PassThru -WindowStyle Hidden
            $script:other = Start-Process "$folder\fondo\fondo.exe" '-n 120 127.0.0.1' -PassThru -WindowStyle Hidden
            $game.PriorityClass = 'Normal'; $other.PriorityClass = 'Normal'
            # Solo se prueba con estos dos: los programas de la persona no se tocan.
            Mock Test-CanQuiet { $name -eq 'fondo' }
        }
        AfterEach { foreach ($process in $script:game, $script:other) { if (-not $process.HasExited) { $process.Kill(); $process.WaitForExit() } } }
        It 'frena el de fondo, no toca el juego, y al terminar deja todo igual' {
            $done = Start-GameMode $game.Id "$folder\juego\juego.exe"
            $done.Frenados | Should -Be 1
            $other.Refresh(); $game.Refresh()
            $other.PriorityClass | Should -Be 'BelowNormal'
            $game.PriorityClass | Should -Be 'Normal'
            $script:plan | Should -Be '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
            # Repasar no lo cuenta dos veces.
            (Start-GameMode $game.Id "$folder\juego\juego.exe").Frenados | Should -Be 1
            [void](Stop-GameMode)
            $other.Refresh(); $other.PriorityClass | Should -Be 'Normal'
            $script:plan | Should -Be '381b4222-f694-41f0-9685-ff5bb260df2e'
            [IO.File]::Exists($gameFile) | Should -BeFalse
        }
        It 'le deja al juego el disco y los núcleos, y al terminar los devuelve' {
            $before = [GameBooster]::Shape($other.Id); $mine = [GameBooster]::Shape($game.Id)
            $cores = [GameBooster]::SpareCores()
            (Start-GameMode $game.Id "$folder\juego\juego.exe").Nucleos | Should -Be $cores.Count
            $during = [GameBooster]::Shape($other.Id)
            $during[0] | Should -Be 1
            $during[2] | Should -Be $cores.Count
            [GameBooster]::Shape($game.Id) | Should -Be $mine
            [void](Stop-GameMode)
            [GameBooster]::Shape($other.Id) | Should -Be $before
        }
        It 'pide memoria solo si se está por llenar, y una vez a cada programa' {
            $entry = @{ Id = $other.Id; Inicio = [string][GameBooster]::BornAt($other.Id) }
            [void](Clear-GameMemory @($entry) 50); $entry.Vaciado | Should -BeNullOrEmpty
            [void](Clear-GameMemory @($entry) 90); $entry.Vaciado | Should -BeTrue
            Clear-GameMemory @($entry) 90 | Should -Be 0
            # Al empezar la partida se hace lugar antes; y a los veinte minutos puede volver a pedir.
            $entry.Vaciado = $null; [void](Clear-GameMemory @($entry) 60 55); $entry.Vaciado | Should -BeTrue
            $old = (Get-Date).AddMinutes(-30).ToString('o'); $entry.VaciadoEn = $old; [void](Clear-GameMemory @($entry) 90); $entry.VaciadoEn | Should -Not -Be $old
            $other.HasExited | Should -BeFalse
        }
        It 'si la app se corta, al volver sigue la partida o la deshace' {
            [void](Start-GameMode $game.Id "$folder\juego\juego.exe")
            (Repair-GameMode).Nombre | Should -Not -BeNullOrEmpty
            $game.Kill(); $game.WaitForExit()
            Repair-GameMode | Should -BeNullOrEmpty
            $other.Refresh(); $other.PriorityClass | Should -Be 'Normal'
        }
        It 'respeta un plan propio y el que cambies durante la partida' {
            $script:plan = '4e9c9904-0000-0000-0000-dd80a9a4ab47'
            (Start-GameMode $game.Id "$folder\juego\juego.exe").Plan | Should -BeFalse
            [void](Stop-GameMode); $script:plan | Should -Be '4e9c9904-0000-0000-0000-dd80a9a4ab47'
            $script:plan = '381b4222-f694-41f0-9685-ff5bb260df2e'
            [void](Start-GameMode $game.Id "$folder\juego\juego.exe")
            $script:plan = 'a1841308-3541-4fab-bc81-f71556f20b4a'
            [void](Stop-GameMode); $script:plan | Should -Be 'a1841308-3541-4fab-bc81-f71556f20b4a'
        }
        It 'suma el tiempo jugado' {
            [void](Start-GameMode $game.Id "$folder\juego\juego.exe"); [void](Stop-GameMode)
            $list = @(Get-GameList @() | Where-Object { $_.Ruta -like "$folder*" })
            $list.Count | Should -Be 1
            $list[0].Ultima | Should -Not -BeNullOrEmpty
        }
    }
}

Describe 'La placa de video' {
    BeforeAll {
        if (-not ('ServidorFalso' -as [type])) { Add-Type -Path (Join-Path $PSScriptRoot 'ServidorFalso.cs') }
        function Get-Card($card, $portable = $false) { @(Get-HiddenLimits @{ Portatil = $portable; Placa = $card } | Where-Object { $_.Id -in 'rebar', 'ranura' }) }
    }
    It 'avisa si Resizable BAR está apagado, solo donde se puede encender' {
        $card = @{ Nombre = 'NVIDIA GeForce RTX 3070 Ti'; Memoria = 8GB; Ventana = 256MB; Uefi = $true; Lineas = 16; LineasMax = 16 }
        $rows = Get-Card $card; ($rows | Where-Object Id -eq 'rebar').Estado | Should -Be 'Mirar'; ($rows | Where-Object Id -eq 'ranura').Estado | Should -Be 'Bien'
        @(Get-Card $card $true).Count | Should -Be 0
        $card.Ventana = 32MB; (Get-Card $card | Where-Object Id -eq 'rebar').Estado | Should -Be 'Bien' -Because 'activado, Windows deja de listar la zona de 256 MB'
        $card.Ventana = 0; @(Get-Card $card | Where-Object Id -eq 'rebar').Count | Should -Be 0 -Because 'no se pudo leer'
        $card.Ventana = 8GB; (Get-Card $card | Where-Object Id -eq 'rebar').Estado | Should -Be 'Bien'
        $card.Ventana = 256MB; $card.Uefi = $false; @(Get-Card $card | Where-Object Id -eq 'rebar').Count | Should -Be 0
        foreach ($name in 'NVIDIA GeForce GTX 1070', 'NVIDIA GeForce RTX 2060', 'AMD Radeon RX 580 Series') { @(Get-Card @{ Nombre = $name; Memoria = 8GB; Ventana = 256MB; Uefi = $true }).Count | Should -Be 0 -Because $name }
        foreach ($name in 'NVIDIA GeForce RTX 5090', 'AMD Radeon RX 6700 XT', 'AMD Radeon RX 9070', 'Intel(R) Arc(TM) A770') { @(Get-Card @{ Nombre = $name; Memoria = 8GB; Ventana = 256MB; Uefi = $true }).Count | Should -Be 1 -Because $name }
    }
    It 'avisa de Resizable BAR cada dos semanas, y una vez cuando queda activado' {
        $off = [pscustomobject]@{ Id = 'rebar'; Estado = 'Mirar' }; $on = [pscustomobject]@{ Id = 'rebar'; Estado = 'Bien' }; $now = [DateTime]'2026-12-29'
        (Get-BarNotice @($off) $null $now).Texto | Should -Match 'más FPS y menos tirones'
        Get-BarNotice @($off) $now.AddDays(-3).ToString('o') $now | Should -BeNullOrEmpty; (Get-BarNotice @($off) $now.AddDays(-15).ToString('o') $now).Listo | Should -BeFalse
        (Get-BarNotice @($on) $now.AddDays(-3).ToString('o') $now).Listo | Should -BeTrue; Get-BarNotice @($on) $null $now | Should -BeNullOrEmpty; Get-BarNotice @() $null $now | Should -BeNullOrEmpty
    }
    It 'avisa si la placa quedó en una ranura lenta' { (Get-Card @{ Nombre = 'x'; Memoria = 8GB; Lineas = 4; LineasMax = 16 }).Estado | Should -Be 'Mirar'; @(Get-Card @{ Nombre = 'x'; Memoria = 4GB; Lineas = 4; LineasMax = 4 }).Count | Should -Be 0 }
    It 'encuentra quién ocupa la memoria de la placa, sin contar a Windows' {
        $me = [Diagnostics.Process]::Start((New-Object Diagnostics.ProcessStartInfo("$env:SystemRoot\System32\ping.exe", '-n 30 127.0.0.1') -Property @{ CreateNoWindow = $true; UseShellExecute = $false }))
        try { @(Get-VideoHogs 'Q:\juego\' @{ $me.Id = 5GB } 8GB).Count | Should -Be 0 } finally { $me.Kill(); $me.Dispose() }
        Get-VideoHogName 'python' 'D:\IA\MiPrograma\.venv\Scripts\python.exe' | Should -Be 'python (MiPrograma)'
        Get-VideoHogName 'python' 'D:\ComfyUI_portable\python_embeded\python.exe' | Should -Be 'python (ComfyUI_portable)'
    }
    It 'le pide a ComfyUI que suelte el modelo solo si está libre' {
        $server = New-Object ServidorFalso
        try {
            $server.Answers['/queue'] = '{"queue_running": [], "queue_pending": []}'; $server.Answers['/free'] = '{}'
            [GameBooster]::Ports($PID) | Should -Contain $server.Port
            Request-VideoRelease 1 'python' @($server.Port) | Should -BeTrue
            @($server.Requests | Where-Object { $_ -like '*/free*' }).Count | Should -Be 1
            $server.Answers['/queue'] = '{"queue_running": [[1, "a"]], "queue_pending": []}'
            Request-VideoRelease 1 'python' @($server.Port) | Should -BeFalse
            # Otro programa cualquiera que atiende en ese puerto: no se le pide nada.
            $server.Answers['/queue'] = '{"hola": 1}'; Request-VideoRelease 1 'python' @($server.Port) | Should -BeFalse
            @($server.Requests | Where-Object { $_ -like '*/free*' }).Count | Should -Be 1
        } finally { $server.Dispose() }
    }
    It 'un programa de IA entero queda afuera, con la ventana que lo abrió' {
        $one = { param($id, $parent, $name, $bytes = 10MB) [pscustomobject]@{ Id = $id; Padre = $parent; Nombre = $name; Bytes = [long]$bytes } }
        $all = @((& $one 1 0 'explorer'), (& $one 2 1 'MiImagen'), (& $one 3 2 'MiImagenMotor'), (& $one 4 2 'python' 6GB), (& $one 5 1 'chrome' 3GB), (& $one 6 1 'python'), (& $one 7 6 'otro'))
        @(Get-ModelFamily $all | Sort-Object) | Should -Be @('MiImagen', 'MiImagenMotor', 'python')
        $model = Get-ModelApp $all @{ 4 = 5GB; 5 = 2GB }; $model.Nombre | Should -Be 'MiImagen'; $model.Bytes | Should -Be 5GB
        Format-ModelWarning $model | Should -Match '^MiImagen está abierto.*No lo cierro.*óptima'
        Get-ModelApp $all @{ 5 = 2GB } | Should -BeNullOrEmpty -Because 'el programa de IA está abierto pero no usa la placa'
        @(Get-ModelFamily @((& $one 1 0 'explorer'), (& $one 2 1 'chrome' 3GB))).Count | Should -Be 0
    }
    It 'un modelo está sin usar recién a los veinte minutos sin trabajar' {
        $seen = @{}; $start = [DateTime]'2026-12-29 10:00'; $use = { param($seconds) @([pscustomobject]@{ Id = 7; Nombre = 'python'; Segundos = $seconds; Nacio = '1' }) }
        @(Find-IdleModels $seen $start (& $use 100)).Count | Should -Be 0
        @(Find-IdleModels $seen $start.AddMinutes(10) (& $use 101)).Count | Should -Be 0
        @(Find-IdleModels $seen $start.AddMinutes(21) (& $use 101.5)).Count | Should -Be 1
        @(Find-IdleModels $seen $start.AddMinutes(23) (& $use 160)).Count | Should -Be 0
        @(Find-IdleModels $seen $start.AddMinutes(25) @()).Count | Should -Be 0; $seen.Count | Should -Be 0
    }
    It 'el modo de energía solo acepta los de Windows' {
        { Set-TweakValue @{ Tipo = 'Energia'; Dato = '11111111-0000-0000-0000-000000000000'; Probar = $true } '' } | Should -Throw 'Modo de energía no permitido.'
        { Set-TweakValue @{ Tipo = 'Energia'; Dato = 'ded574b5-45a0-4f42-8737-46345c09c238'; Probar = $true } '' } | Should -Not -Throw
        [GameBooster]::PowerMode() | Should -Match '^([0-9a-f-]{36})?$'
    }
}

Describe 'Optimizador automático' {
    BeforeEach {
        if ([IO.File]::Exists($optimizerFile)) { [IO.File]::Delete($optimizerFile) }
        $item = { param($id, $admin, $marked = $true) [pscustomobject]@{ Tipo = 'Ajuste'; Id = $id; Nombre = $id; Costo = 'c'; Admin = $admin; Marcado = $marked; Elemento = $null } }
        $script:plan = @((& $item 'publicidad' $false), (& $item 'opinion' $false $false), (& $item 'transparencias' $false), (& $item 'firewall' $true), (& $item 'recomendados' $true))
        $script:idle = $true
        Mock Test-StillIdle { $script:idle }
        Mock Get-ProcessSample { @{ Nombre = 'zorzal'; Cpu = 12.5 } }
        Mock Get-StartupItems { }
        Mock Get-SystemAnalysis { [pscustomobject]@{ Plan = $script:plan; Carga = @{ Puntos = 2 } } }
        Mock Invoke-Tweaks { foreach ($id in $ids) { [pscustomobject]@{ Id = $id; Nombre = $id; Ok = $true } } }
        Mock Disable-StartupItems { foreach ($entry in $items) { [pscustomobject]@{ Nombre = $entry.Nombre; Ok = $true; Error = $null } } }
        Mock Invoke-ElevatedRemoval { throw 'nunca pide permiso solo' }
        Mock Write-CleanupLog { }; $script:asks = $true; Mock Test-ElevationPrompt { $script:asks }
    }
    It 'si Windows da el permiso sin preguntar, también hace lo que lo necesita' {
        $script:asks = $false; (Invoke-AutoOptimize).Hechos | Should -Be @('publicidad', 'recomendados')
    }
    It 'aplica solo lo seguro: ni lo que pide permiso, ni lo que cambia cómo se ve, ni lo que no conviene' {
        $done = Invoke-AutoOptimize
        $done.Hechos | Should -Be 'publicidad'
        $done.Esperan | Should -Be 3
        Should -Invoke Invoke-Tweaks -Times 1 -Exactly -ParameterFilter { "$ids" -eq 'publicidad' }
    }
    It 'lo que puede cambiar solo nunca es de seguridad ni quita algo que se use' {
        $catalog = @(Get-TweakCatalog $desktop)
        foreach ($id in $autoTweaks) {
            $tweak = $catalog | Where-Object { $_.Id -eq $id }
            $tweak | Should -Not -BeNullOrEmpty
            $tweak.Grupo | Should -Not -Be 'Seguridad'
        }
        foreach ($id in 'apps-fondo', 'telemetria', 'buscador', 'impresion', 'xbox', 'indice', 'animaciones', 'memoria-virtual', 'tope-procesador') { $autoTweaks | Should -Not -Contain $id }
    }
    It 'los adornos los saca solo si la PC tiene pocos recursos y además está cargada' {
        Test-AutoTweak 'transparencias' $true 1 | Should -BeTrue; Test-AutoTweak 'transparencias' $true 0 | Should -BeFalse; Test-AutoTweak 'transparencias' $false 2 | Should -BeFalse
        Test-AutoTweak 'publicidad' $false 0 | Should -BeTrue; Test-AutoTweak 'impresion' $true 2 | Should -BeFalse; Test-AutoTweak 'animaciones' $true 2 | Should -BeFalse
    }
    It 'lo deshecho no vuelve, y no insiste con lo que ya aplicó' {
        Add-TweakRejection @('publicidad')
        @((Invoke-AutoOptimize).Hechos).Count | Should -Be 0
        [IO.File]::Delete($optimizerFile)
        [void](Invoke-AutoOptimize)
        @((Invoke-AutoOptimize).Hechos).Count | Should -Be 0
    }
    It 'si volvés a usar la compu no toca nada' {
        $script:idle = $false
        Invoke-AutoOptimize | Should -BeNullOrEmpty
        Should -Invoke Invoke-Tweaks -Times 0 -Exactly
    }
    It 'apaga del arranque solo los programas que ya no existen' {
        $script:plan = @([pscustomobject]@{ Tipo = 'Arranque'; Id = 'arranque|a'; Nombre = 'a'; Costo = 'Su programa ya no existe: podés apagarla sin problema.'; Admin = $false; Marcado = $true; Elemento = [pscustomobject]@{ Nombre = 'Fantasma' } }
                         [pscustomobject]@{ Tipo = 'Arranque'; Id = 'arranque|b'; Nombre = 'b'; Costo = 'No la abrís desde hace 90 días.'; Admin = $false; Marcado = $true; Elemento = [pscustomobject]@{ Nombre = 'Vivo' } })
        (Invoke-AutoOptimize).Hechos | Should -Be 'Fantasma'
    }
    It 'avisa de un programa que trabaja de fondo recién a la tercera vez' {
        foreach ($i in 1..2) { [void](Invoke-AutoOptimize) }
        @(Get-BackgroundHogs).Count | Should -Be 0
        [void](Invoke-AutoOptimize)
        $hog = @(Get-BackgroundHogs)
        $hog.Count | Should -Be 1
        $hog[0].Nombre | Should -Be 'zorzal'
        @((Get-OptimizerState).Puntajes).Count | Should -Be 3
    }
    It 'trabaja una vez por día, enchufada, sin uso y solo si está activado' {
        $on = @{ OptimizarSolo = $true }
        Test-OptimizeDue $on 900 $false | Should -BeTrue
        Test-OptimizeDue $on 900 $true | Should -BeFalse
        Test-OptimizeDue $on 300 $false | Should -BeFalse
        Test-OptimizeDue $on -1 $false | Should -BeFalse
        Test-OptimizeDue @{ OptimizarSolo = $false } 900 $false | Should -BeFalse
        [void](Invoke-AutoOptimize)
        Test-OptimizeDue $on 900 $false | Should -BeFalse
    }
    It 'limita una sola vez a lo que carga siempre, y avisa a la ventana cuáles' {
        $limit = { param($name) [pscustomobject]@{ Tipo = 'Limite'; Id = "limite|$name"; Nombre = "Limitar $name"; Costo = 'c'; Admin = $false; Marcado = $true; Elemento = @{ Proceso = $name; Ruta = "C:\x\$name.exe" } } }
        $script:plan = @(foreach ($name in 'a', 'b', 'c', 'd') { & $limit $name })
        $first = Invoke-AutoOptimize; $first.Limitar.Proceso | Should -Be @('a', 'b', 'c'); $first.Hechos | Should -Be @('Limitar a', 'Limitar b', 'Limitar c')
        (Invoke-AutoOptimize).Limitar.Proceso | Should -Be 'd'
        @((Invoke-AutoOptimize).Limitar).Count | Should -Be 0
    }
    It 'avisa también de la memoria y del disco' {
        Mock Get-ProcessSample { @{ Nombre = 'gordo'; Titulo = 'Programa gordo'; Cpu = 0; Bytes = 900MB; Disco = 0L }; @{ Nombre = 'lector'; Titulo = 'Lector'; Cpu = 0; Bytes = 0L; Disco = 3MB } }
        foreach ($i in 1..3) { [void](Invoke-AutoOptimize) }
        $hogs = @(Get-BackgroundHogs); ($hogs | Where-Object { $_.Que -eq 'memoria' }).Nombre | Should -Be 'Programa gordo'; ($hogs | Where-Object { $_.Que -eq 'disco' }).Nombre | Should -Be 'Lector'
    }
    It 'el puntaje queda entre 0 y 100' {
        Get-TuneScore 0 0 | Should -Be 100
        Get-TuneScore 50 50 | Should -Be 10
    }
}

Describe 'Qué carga la PC' {
    BeforeAll {
        function New-Live([string]$name, [double]$cpu, [string]$kind = 'Fondo', [double]$disk = 0, [bool]$mine = $true) { $one = New-Object LiveProgram; $one.Name = $name; $one.Title = "Programa $name"; $one.File = "C:\Ejemplo\$name.exe"; $one.Kind = $kind; $one.Cpu = $cpu; $one.Disk = $disk; $one.Mine = $mine; $one }
        function New-Diary([int]$days, $programs, [string]$front = '', [int]$times = 20, [bool]$idle = $true) {
            $diary = @{ Dias = @{} }
            foreach ($day in 1..$days) { foreach ($i in 1..$times) { Add-LoadSample $diary $programs $idle $front ([DateTime]'2026-11-01').AddDays($day) } }
            $diary
        }
    }
    It 'el informe de la semana suma lo medido y lo compara con la anterior solo si alcanza' {
        $diary = @{ Dias = @{} }; $now = [DateTime]'2026-11-20T12:00:00'; $settings = @{ Limitados = @(@{ Ruta = 'C:\Ejemplo\limitado.exe' }); DormirFondo = $true; OptimizarSolo = $true }
        foreach ($day in 0..13) { $heavy = if ($day -ge 7) { 20 } else { 10 }; foreach ($i in 1..40) { Add-LoadSample $diary @((New-Live 'pesa' $heavy), (New-Live 'limitado' 5), (New-Live 'adelante' 50), (New-Live 'sistema' 3 'Fondo' 0 $false)) $false 'adelante' $now.AddDays(-$day) 60 4 } }
        Add-WeekReleased $diary 300MB $now; Add-WeekReleased $diary 200MB $now.AddDays(-1); Add-WeekReleased $diary 900MB $now.AddDays(-9)
        $week = Get-WeekReport $diary $settings $now
        $week.Dias | Should -Be 7; $week.Veces | Should -Be 280; $week.Fondo | Should -Be 18; $week.FondoAntes | Should -Be 28; $week.Compara | Should -BeTrue; $week.Ocupada | Should -Be 60; $week.Duermen | Should -Be 4; $week.Liberada | Should -Be 500MB
        @($week.Programas.Proceso) | Should -Be @('pesa', 'limitado', 'sistema'); $week.Programas[0].Peso | Should -Be 10; $week.Programas[0].Presente | Should -Be 100
        @($week.Programas.Hago) | Should -Be @('Lo duermo si no lo usás', 'Tiene un límite', 'Es del sistema: no lo toco')
        Format-WeekReport $week | Should -Match 'semana anterior'
        $few = @{ Dias = @{} }; foreach ($i in 1..20) { Add-LoadSample $few @((New-Live 'pesa' 10)) $false '' $now }
        (Get-WeekReport $few $settings $now).Compara | Should -BeFalse; Format-WeekReport (Get-WeekReport $few $settings $now) | Should -Not -Match 'semana anterior'
        Format-WeekReport (Get-WeekReport @{ Dias = @{} } $settings $now) | Should -Match 'Todavía no medí'
    }
    It 'el informe arranca con lo que ya estaba medido, guarda tres semanas y no cambia los límites' {
        $diary = New-Diary 4 @((New-Live 'pesa' 10)); $diary.Remove('Semana'); (Get-WeekDays $diary).Count | Should -Be 4; $diary.Semana['2026-11-03'].Veces | Should -Be 20; $diary.Semana['2026-11-03'].Programas.pesa.Cpu | Should -Be 200
        $long = New-Diary 28 @((New-Live 'pesa' 10)); $long.Semana.Count | Should -Be 21; $long.Dias.Count | Should -Be 7
    }
    It 'del programa de IA y del emulador dice la verdad' {
        $settings = @{ Limitados = @(); DormirFondo = $true; OptimizarSolo = $true }; $one = { param($name) [pscustomobject]@{ Proceso = $name; Ruta = "D:\Ejemplo\$name.exe"; Mio = $true } }
        Get-LoadAction (& $one 'python') $settings | Should -Be 'Lo dejo trabajar'; Get-LoadAction (& $one 'qemu-system-x86_64') $settings | Should -Be 'Te cede el paso'
        Get-LoadAction (& $one 'propio') $settings @('propio') | Should -Be 'Lo dejo trabajar'; Get-LoadAction (& $one 'qemu-system-x86_64') @{ Limitados = @() } | Should -Be 'Lo dejo trabajar'
    }
    It 'lee todos los procesos de una vez, también los que no se dejan abrir' {
        $all = [ProgramUse]::All(); $mine = $all[$PID]
        $mine.Name | Should -Be ([Diagnostics.Process]::GetCurrentProcess().ProcessName)
        $mine.InUse | Should -BeGreaterThan 1MB; $mine.Seconds | Should -BeGreaterThan 0; $mine.Session | Should -Be ([Diagnostics.Process]::GetCurrentProcess().SessionId)
        [Math]::Abs(($mine.Started - [Diagnostics.Process]::GetCurrentProcess().StartTime).TotalSeconds) | Should -BeLessThan 2
        @($all.Values | Where-Object { $_.Name -eq 'csrss' -and $_.InUse -gt 0 }).Count | Should -BeGreaterThan 0
        # Lo mismo que dice Windows, proceso por proceso.
        foreach ($process in [Diagnostics.Process]::GetProcessesByName('svchost') | Select-Object -First 5) { $all[$process.Id].Name | Should -Be 'svchost' }
    }
    It 'sabe qué archivo es cada uno y de dónde sale su ícono' {
        $id = @([Diagnostics.Process]::GetProcessesByName('services'))[0].Id
        [GameBooster]::FileOf($id) | Should -Be "$env:SystemRoot\System32\services.exe"
        [GameBooster]::FileOf($PID) | Should -Be ([Diagnostics.Process]::GetCurrentProcess().MainModule.FileName)
        foreach ($source in [ProcessBoard]::ServiceIcon, [ProcessBoard]::PlainIcon, [ProcessBoard]::IconOf("$env:SystemRoot\explorer.exe"), [ProcessBoard]::IconOf("$env:SystemRoot\System32\svchost.exe"), [ProcessBoard]::IconOf('')) {
            $icon = [AppIcons]::Load($source, 32); $icon | Should -Not -BeNullOrEmpty -Because $source; $icon.Dispose()
        }
        Get-ProgramIcon @() | Should -Be ([ProcessBoard]::ServiceIcon)
        (Get-ProgramIcon @('C:\Ejemplo\actualizador.exe') "C:\Ejemplo\app.exe|0") -split "`n" | Should -Be @('C:\Ejemplo\actualizador.exe|0', 'C:\Ejemplo\app.exe|0', [ProcessBoard]::PlainIcon)
    }
    It 'junta los procesos de cada programa y separa lo de Windows' {
        $all = @([ProcessBoard]::Measure(300, $false)); $services = $all | Where-Object { $_.Name -eq 'svchost' }
        $services.Kind | Should -Be 'Windows'; $services.Count | Should -BeGreaterThan 3; $services.Title | Should -Be 'Servicios de Windows'
        @($all | Where-Object { -not $_.Icon }).Count | Should -Be 0
        $report = @(Get-ProcessReport 1); @($report | Where-Object { $_.Proceso -eq 'svchost' })[0].Decision | Should -BeNullOrEmpty
        @($report | Where-Object { $_.Estado -eq 'Es un servicio' -and $_.Decision }).Count | Should -Be 0
        $load = Get-PcLoad $report; $load.Libre | Should -BeGreaterThan 0; $load.WindowsBytes | Should -BeGreaterThan 50MB
    }
    It 'aprieta más con un programa pesado, con poca memoria o con mucho trabajo de fondo' {
        (Get-SweepPlan $true '' 40 2 $false 60).Minutos | Should -Be 5
        (Get-SweepPlan $true 'Editor' 40 2 $false 60).Minutos | Should -Be 1; (Get-SweepPlan $true 'Editor' 40 2 $false 60).Apretar | Should -Be 50
        (Get-SweepPlan $true '' 75 2 $false 60).Motivo | Should -Be 'memoria'; (Get-SweepPlan $true '' 40 22 $false 60).Motivo | Should -Be 'procesador'
        # Recién prendida, y en una PC con pocos recursos, actúa antes.
        (Get-SweepPlan $true '' 40 2 $false 3).Motivo | Should -Be 'arranque'; (Get-SweepPlan $true '' 62 2 $true 60).Motivo | Should -Be 'memoria'; (Get-SweepPlan $true '' 62 2 $false 60).Motivo | Should -Be ''
        (Get-SweepPlan $true '' 40 2 $true 60).Minutos | Should -Be 3; (Get-SweepPlan $false '' 40 2 $true 3).Minutos | Should -Be 5
        # Sin «Optimizar solo» no cambia nada de lo que ya hacía.
        (Get-SweepPlan $false 'Editor' 95 50).Minutos | Should -Be 5
    }
    It 'reconoce lo que carga la PC varios días, y no una tarea suelta ni lo que estás usando' {
        $found = @(Get-ChronicLoad (New-Diary 3 @((New-Live 'zorzal' 6), (New-Live 'quieto' 0.5), (New-Live 'editor' 40)) 'editor'))
        $found.Proceso | Should -Be 'zorzal'; $found[0].Cpu | Should -Be 6; $found[0].Dias | Should -Be 3; $found[0].Cuando | Should -Be 'en reposo'
        @(Get-ChronicLoad (New-Diary 2 @(New-Live 'zorzal' 6))).Count | Should -Be 0
        @(Get-ChronicLoad (New-Diary 3 @(New-Live 'zorzal' 6) '' 8)).Count | Should -Be 0
        @(Get-ChronicLoad (New-Diary 3 @(New-Live 'copia' 0 'Fondo' 5MB) '' 20 $false))[0].Cuando | Should -Be 'mientras la usás'
        (New-Diary 12 @(New-Live 'zorzal' 6)).Dias.Count | Should -Be 7
    }
    It 'el registro se guarda y se lee igual' {
        Write-Json $loadFile (New-Diary 3 @(New-Live 'zorzal' 6))
        (Get-ChronicLoad (Get-LoadDiary)).Cpu | Should -Be 6
    }
    It 'propone un límite solo para lo tuyo: ni Windows, ni servicios, ni lo que trabaja a propósito' {
        Write-Json $loadFile (New-Diary 3 @((New-Live 'zorzal' 6), (New-Live 'servicio' 9 'Fondo' 0 $false), (New-Live 'discord' 9), (New-Live 'ffmpeg' 60)))
        try {
            $plan = @(Get-LimitPlan); $plan.Id | Should -Be 'limite|zorzal'; $plan[0].Marcado | Should -BeTrue; $plan[0].Elemento.Ruta | Should -Be 'C:\Ejemplo\zorzal.exe'
            $settings = Get-Settings; $settings.Limitados = @($plan[0].Elemento); Save-Settings $settings; @(Get-LimitPlan).Count | Should -Be 0
            $settings.Limitados = @(); Save-Settings $settings; Add-TweakRejection @('limite|zorzal'); @(Get-LimitPlan)[0].Marcado | Should -BeFalse
        } finally { [IO.File]::Delete($loadFile); [IO.File]::Delete($optimizerFile); [IO.File]::Delete($settingsFile) }
    }
}

Describe 'Memoria y efectos' {
    It 'ordena los programas por lo que usan' {
        $use = Get-MemoryUse 5
        $use.Total | Should -BeGreaterThan $use.Libre
        @($use.Programas).Count | Should -Be 5
        $use.Programas[0].Bytes | Should -BeGreaterOrEqual $use.Programas[4].Bytes
    }
    It 'lee las animaciones de Windows' { [WindowsEffects]::GetAnimations() | Should -Match '^[01],[01]$' }
}

Describe 'Quitar procesos que no se usan' {
    BeforeEach {
        $offFile = Join-Path $dataFolder 'apagados.json'
        if ([IO.File]::Exists($offFile)) { [IO.File]::Delete($offFile) }
        function New-Piece([string]$type, [string]$name, [string]$file, [bool]$admin = $true, [bool]$on = $true) {
            [pscustomobject]@{ Tipo = $type; Ruta = $(if ($type -eq 'Tarea') { '\' } elseif ($type -eq 'Registro') { 'HKCU\x' } else { '' }); Valor = $name; Nombre = $name; Programa = $file; Admin = $admin; Windows = $false; Sobra = $false; Encendido = $on; Andando = $true; Antes = 'auto' }
        }
        $pieces = @(New-Piece 'Servicio' 'ToolSvc 1.2.3' 'C:\Prueba\Tool\svc.exe'; New-Piece 'Tarea' 'Tool diaria' 'C:\Prueba\Tool\tool.exe'; New-Piece 'Registro' 'Tool' 'C:\Prueba\Tool\tool.exe' $false)
        $script:calls = New-Object Collections.Generic.List[string]
        Mock Set-Launcher { $calls.Add("$($item.Tipo) $($item.Valor) $($item.Encender)") }
        Mock Invoke-ElevatedRemoval { foreach ($item in $items) { $calls.Add("admin $($item.Tipo) $($item.Valor) $($item.Encender) $($item.Antes)"); @{ Indice = $item.Indice; Error = '' } } }
        Mock Stop-OffProcesses { }
        Mock Write-CleanupLog { }
    }

    It 'no deja tocar lo esencial: <Tipo> <Valor>' -ForEach @(
        @{ Tipo = 'Servicio'; Ruta = ''; Valor = 'WinDefend' }, @{ Tipo = 'Servicio'; Ruta = ''; Valor = 'RpcSs' }, @{ Tipo = 'Servicio'; Ruta = ''; Valor = 'Audiosrv' }, @{ Tipo = 'Servicio'; Ruta = ''; Valor = 'wuauserv' }
        @{ Tipo = 'Servicio'; Ruta = ''; Valor = 'Tcpip' }, @{ Tipo = 'Servicio'; Ruta = ''; Valor = 'x" & calc' }, @{ Tipo = 'Servicio'; Ruta = ''; Valor = 'NoExisteEste' }
        @{ Tipo = 'Tarea'; Ruta = '\Microsoft\Windows\Defrag\'; Valor = 'ScheduledDefrag' }, @{ Tipo = 'Tarea'; Ruta = '\'; Valor = '*' }
    ) {
        $real = [scriptblock]::Create((Get-Content (Join-Path (Split-Path $PSScriptRoot) 'Optimizar.ps1') -Raw -Encoding UTF8)).Ast.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Set-Launcher' }, $true).Body.GetScriptBlock()
        { & $real @{ Tipo = $Tipo; Ruta = $Ruta; Valor = $Valor; Encender = $false; Probar = $true } 'x' } | Should -Throw
    }
    It 'junta en una fila todo lo que levanta al mismo programa y saltea lo protegido' {
        $rows = @(Get-RemovablePrograms @() @($pieces + (New-Piece 'Servicio' 'NVIDIA cosa' 'C:\Prueba\NVIDIA\a.exe') + (New-Piece 'Tarea' 'Apagada' 'C:\Prueba\Otra\b.exe' $true $false)))
        $rows.Count | Should -Be 1
        @($rows[0].Piezas).Count | Should -Be 3
        $rows[0].Como | Should -Be 'Servicio, Tarea, Arranque'
    }
    It 'cuenta la memoria de un servicio por su número de proceso' {
        $piece = New-Piece 'Servicio' 'ToolSvc' 'C:\Prueba\Tool\svc.exe'
        $piece | Add-Member Proceso $PID
        @(Get-RemovablePrograms @() @($piece))[0].Bytes | Should -BeGreaterThan 1MB
    }
    It 'apaga todo con un solo permiso y después lo deja como estaba' {
        $rows = @(Get-RemovablePrograms @() $pieces)
        @(Disable-Programs $rows $null)[0].Ok | Should -BeTrue
        Should -Invoke Invoke-ElevatedRemoval -Times 1 -Exactly
        @(Get-OffPrograms)[0].Piezas.Count | Should -Be 3
        $calls.Clear()
        @(Enable-Programs @($rows[0].Id) $null)[0].Ok | Should -BeTrue
        $calls | Should -Contain 'admin Servicio ToolSvc 1.2.3 True auto'
        $calls | Should -Contain 'Registro Tool True'
        @(Get-OffPrograms).Count | Should -Be 0
    }
    It 'sin permiso no anota lo que no se apagó' {
        Mock Invoke-ElevatedRemoval { throw 'cancelado' }
        $result = @(Disable-Programs @(Get-RemovablePrograms @() $pieces) $null)[0]
        $result.Ok | Should -BeFalse
        @(@(Get-OffPrograms)[0].Piezas).Count | Should -Be 1
        Should -Invoke Stop-OffProcesses -Times 0 -Exactly
    }
    It 'si vuelve solo, lo apaga de nuevo sin pedir permiso, aunque haya cambiado de versión' {
        [void](Disable-Programs @(Get-RemovablePrograms @() $pieces) $null); $calls.Clear()
        (Watch-OffPrograms @($pieces[2])).DeNuevo.Count | Should -Be 1
        $calls | Should -Contain 'Registro Tool False'
        $watch = Watch-OffPrograms @(New-Piece 'Servicio' 'ToolSvc 1.3.0' 'C:\Prueba\Tool\svc.exe')
        $watch.Esperan.Count | Should -Be 1
        # Avisa una vez por día y nunca abre el pedido de permiso.
        (Watch-OffPrograms @(New-Piece 'Servicio' 'ToolSvc 1.3.0' 'C:\Prueba\Tool\svc.exe')).Esperan.Count | Should -Be 0
        Should -Invoke Invoke-ElevatedRemoval -Times 1 -Exactly
    }
    It 'si lo prendés vos desde Arranque, deja de vigilarlo' {
        [void](Disable-Programs @(Get-RemovablePrograms @() $pieces) $null)
        Remove-OffPiece $pieces[2]
        $calls.Clear(); [void](Watch-OffPrograms @($pieces[2]))
        $calls.Count | Should -Be 0
    }
    It 'si lo encendés en el Administrador de tareas, se respeta' {
        [void](Disable-Programs @(Get-RemovablePrograms @() $pieces) $null)
        Mock Test-StartupChosen { $true }
        $calls.Clear(); [void](Watch-OffPrograms @($pieces[2])); $calls.Count | Should -Be 0
        # Y no vuelve a vigilarlo, aunque después no quede la marca. Lo demás del programa sigue vigilado.
        Mock Test-StartupChosen { $false }
        [void](Watch-OffPrograms @($pieces[2])); $calls.Count | Should -Be 0
        @(@(Get-OffPrograms)[0].Piezas).Count | Should -Be 2
    }
    It 'todos los servicios de Windows que ofrece están permitidos y explicados' {
        $source = Get-Content (Join-Path (Split-Path $PSScriptRoot) 'Optimizar.ps1') -Raw -Encoding UTF8
        foreach ($name in $offWindows.Keys) { ([regex]::Matches($source, "'$name'")).Count | Should -BeGreaterThan 0; $offWindows[$name][1] | Should -Not -BeNullOrEmpty }
    }
}

Describe 'Qué programas se usan' {
    BeforeEach { [UseWatch]::Reset() }
    AfterAll { [UseWatch]::Reset() }
    It 'sin una semana de datos no dice nada' {
        $now = Get-Date; [UseWatch]::Unused('uno', $now) | Should -Be -1
        [UseWatch]::Begin($now.AddDays(-6)); [UseWatch]::Unused('uno', $now) | Should -Be -1
        [UseWatch]::Begin($now.AddDays(-8)); [UseWatch]::Unused('uno', $now) | Should -Be 8
    }
    It 'cuenta días y rato de uso, y queda guardado' {
        $now = Get-Date; $file = Join-Path $TestDrive 'uso-real.txt'
        [UseWatch]::Begin($now.AddDays(-30)); foreach ($day in 9, 5, 3) { [UseWatch]::Seen('uno', 'C:\x\uno.exe', $now.AddDays(-$day)) }
        [UseWatch]::Unused('uno', $now) | Should -Be 3; [UseWatch]::Week('uno', $now) | Should -Be 2
        [UseWatch]::Front('dos', 'C:\x\dos.exe', $now.AddHours(-9)); [UseWatch]::Front('uno', 'C:\x\uno.exe', $now); [UseWatch]::Hours('dos') | Should -Be 0.5
        [UseWatch]::Save($file); [UseWatch]::Reset(); [UseWatch]::Load($file)
        [UseWatch]::Unused('uno', $now) | Should -Be 0; [UseWatch]::Week('uno', $now) | Should -Be 3; [UseWatch]::Hours('dos') | Should -Be 0.5
    }
    It 'un archivo roto no molesta' { $file = Join-Path $TestDrive 'roto.txt'; [IO.File]::WriteAllText($file, "desde`tx`nuno`tdos`n`t`t`t`t`t"); [UseWatch]::Load($file); [UseWatch]::Since | Should -Be ([DateTime]::MinValue) }
}

Describe 'Lo que se cerró por falta de uso' {
    BeforeAll { function Get-FileTitle([string]$path, [string]$name) { $name } }
    BeforeEach { if ([IO.File]::Exists($optimizerFile)) { [IO.File]::Delete($optimizerFile) }; $line = 'viejo|C:\Ejemplo\viejo.exe|104857600|12' }
    It 'a la segunda vez en el día queda dormido, y al otro día se vuelve a probar' {
        $now = Get-Date; @(Register-ClosedPrograms $line $now)[0].Bytes | Should -Be 100MB; @(Get-NeverClose $now) | Should -Not -Contain 'viejo'
        [void](Register-ClosedPrograms $line $now); @(Get-NeverClose $now) | Should -Contain 'viejo'; @(Get-NeverClose $now.AddDays(1)) | Should -Not -Contain 'viejo'
    }
    It 'a los tres días distintos lo saca del arranque, una sola vez' {
        Mock Get-StartupItems { [pscustomobject]@{ Programa = 'C:\Ejemplo\viejo.exe'; Encendido = $true; Admin = $false; Nombre = 'Viejo' } }; Mock Disable-StartupItems { }
        foreach ($day in 0, 1) { [void](Register-ClosedPrograms $line (Get-Date).AddDays($day)) }; Should -Invoke Disable-StartupItems -Times 0
        foreach ($day in 2, 3) { [void](Register-ClosedPrograms $line (Get-Date).AddDays($day)) }; Should -Invoke Disable-StartupItems -Times 1 -Exactly
    }
    It 'impresoras y nube no se tocan: <_>' -ForEach @('HPScan', 'E_YATIYKE', 'EPSON Status Monitor', 'CNMNSST2', 'BrStMonW', 'PrintDisp', 'OneDrive', 'GoogleDriveFS', 'Dropbox', 'iCloudServices', 'MEGAsync', 'pCloud') { $_ -match "(?i)$sleepKeep" | Should -BeTrue }
}

Describe 'Tareas programadas' {
    It 'una tarea que no existe no tiene estado, y las de Windows no aparecen entre las propias' {
        Get-TaskState '\No existe\' 'nada' | Should -BeNullOrEmpty
        @(Get-OwnTasks | Where-Object { $_.TaskPath -like '\Microsoft\*' }).Count | Should -Be 0
    }
    It 'da el mismo estado que Windows' {
        foreach ($task in @(Get-ScheduledTask | Select-Object -First 15)) { (Get-TaskState $task.TaskPath $task.TaskName) -eq 1 | Should -Be ([string]$task.State -eq 'Disabled') }
    }
}
