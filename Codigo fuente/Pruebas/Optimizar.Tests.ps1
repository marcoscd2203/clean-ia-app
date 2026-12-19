# Pruebas de Optimizar (Pester 5 o posterior, Windows PowerShell 5.1).
# Nunca cambian el Windows de verdad: lo del usuario va a una clave de prueba, y lo que pide permiso pasa por un reemplazo.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) {
        Add-Type -Path (Join-Path $source 'Ayudantes.cs') -ReferencedAssemblies System.Windows.Forms, System.Drawing
    }
    . (Join-Path $source 'Motor.ps1')
    . (Join-Path $source 'Aplicaciones.ps1')
    . (Join-Path $source 'Optimizar.ps1')
    $dataFolder = Join-Path $TestDrive 'datos'
    [void][IO.Directory]::CreateDirectory($dataFolder)
    $logFile = Join-Path $dataFolder 'registro.log'
    $tweaksFile = Join-Path $dataFolder 'optimizar.json'
    # Todo lo «HKCU» de los ajustes cae debajo de esta clave.
    $sandbox = 'Software\CleanIAPrueba'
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

AfterAll { [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKeyTree('Software\CleanIAPrueba', $false) }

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

Describe 'Memoria y efectos' {
    It 'ordena los programas por lo que usan' {
        $use = Get-MemoryUse 5
        $use.Total | Should -BeGreaterThan $use.Libre
        @($use.Programas).Count | Should -Be 5
        $use.Programas[0].Bytes | Should -BeGreaterOrEqual $use.Programas[4].Bytes
    }
    It 'lee las animaciones de Windows' { [WindowsEffects]::GetAnimations() | Should -Match '^[01],[01]$' }
}
