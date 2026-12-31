# Los ajustes de Windows en C# contra los del motor (Pester 5, Windows PowerShell 5.1).
# Nunca cambian el Windows de verdad: se escribe en un registro simulado en memoria, o en una clave de prueba del usuario.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) { Add-Type -Path (& (Join-Path $source 'Fuentes.ps1')) -ReferencedAssemblies System.Windows.Forms, System.Drawing }
    . (Join-Path $source 'Motor.ps1'); . (Join-Path $source 'Aplicaciones.ps1'); . (Join-Path $source 'Optimizar.ps1')
    $dataFolder = Join-Path $TestDrive 'datos'; [void][IO.Directory]::CreateDirectory($dataFolder)
    $logFile = Join-Path $dataFolder 'registro.log'; $settingsFile = Join-Path $dataFolder 'ajustes.json'; $tweaksFile = Join-Path $dataFolder 'optimizar.json'
    $plans = @{ '381b4222-f694-41f0-9685-ff5bb260df2e' = 'Equilibrado'; '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c' = 'Alto rendimiento'; 'a1841308-3541-4fab-bc81-f71556f20b4a' = 'Economizador' }
    $onDesktop = @{ Compilacion = 26200; Portatil = $false; Hibernacion = $true; SistemaEn = 'SSD'; HaySsd = $true; Ram = 32GB; Chrome = $true; Planes = $plans }
    function ConvertTo-Pc($pc) {
        $made = New-Object PcProfile; $made.Build = $pc.Compilacion; $made.Portable = $pc.Portatil; $made.Hibernates = $pc.Hibernacion; $made.SystemOn = $pc.SistemaEn; $made.HasSsd = $pc.HaySsd; $made.Ram = [long]$pc.Ram; $made.Chrome = [bool]$pc.Chrome
        foreach ($id in $pc.Planes.Keys) { $made.Plans[$id] = $pc.Planes[$id] }; $made
    }
    # Un registro simulado, el mismo para las dos versiones.
    $script:registry = @{}
    $read = [Func[TweakValue, TweakNow]] { param($item) $key = "$($item.Kind)|$($item.Path)|$($item.Name)"; $now = New-Object TweakNow; if ($script:registry.ContainsKey($key)) { $now.Exists = $true; $now.Class = $script:registry[$key][0]; $now.Data = $script:registry[$key][1] } else { $now.Class = $item.Class }; $now }
    $write = [Func[Collections.Generic.List[TweakValue], string, Collections.Generic.Dictionary[string, string]]] {
        param($items, $point) $script:point = $point; $errors = New-Object 'Collections.Generic.Dictionary[string,string]'
        foreach ($item in $items) { $key = $item.Key; try { [WindowsValue]::Check($item) } catch { $errors[$key] = $_.Exception.InnerException.Message; continue }; if ($script:refuse -and $item.Admin) { $errors[$key] = 'hacía falta el permiso de Windows'; continue }; if ($item.Delete) { $script:registry.Remove($key) } else { $script:registry[$key] = @($item.Class, $item.Data) } }
        , $errors
    }
    function New-Tweaker { $made = New-Object Tweaker $dataFolder; $made.Reader = $read; $made.Writer = $write; $made }
    function Get-Ids([string[]]$ids) { , [string[]]$ids }
}

Describe 'Ajustes en C#' {
    BeforeEach { $script:registry = @{}; $script:refuse = $false; foreach ($file in $tweaksFile, $settingsFile, $logFile) { if ([IO.File]::Exists($file)) { [IO.File]::Delete($file) } } }

    It 'el catálogo es idéntico al del motor: <Caso>' -ForEach @(
        @{ Caso = 'escritorio'; Cambia = @{}; Plan = '381b4222-f694-41f0-9685-ff5bb260df2e' }
        @{ Caso = 'poca memoria, Alto'; Cambia = @{ Ram = 8GB; Chrome = $false }; Plan = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c' }
        @{ Caso = 'portátil, Windows 10, disco rígido'; Cambia = @{ Compilacion = 19045; Portatil = $true; SistemaEn = 'Disco rígido'; HaySsd = $false }; Plan = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c' }
        @{ Caso = 'Windows 11 viejo, Economizador, sin hibernar'; Cambia = @{ Compilacion = 22000; Hibernacion = $false }; Plan = 'a1841308-3541-4fab-bc81-f71556f20b4a' }
        @{ Caso = 'un plan propio'; Cambia = @{ Portatil = $true }; Plan = '4e9c9904-0000-0000-0000-dd80a9a4ab47' }
        @{ Caso = 'sin plan'; Cambia = @{ Compilacion = 22621 }; Plan = '' }
    ) {
        $pc = $onDesktop.Clone(); foreach ($key in @($Cambia.Keys)) { $pc[$key] = $Cambia[$key] }
        if ($Plan) { $script:registry['Plan||'] = @('', $Plan) }; $script:registry['Registro|HKCU\Software\Microsoft\DirectX\UserGpuPreferences|DirectXUserGlobalSettings'] = @('String', 'VRROptimizeEnable=0;SwapEffectUpgradeEnable=0;')
        Mock Get-TweakValue { $key = Get-TweakKey $item; if ($script:registry.ContainsKey($key)) { @{ Existe = $true; Clase = $script:registry[$key][0]; Dato = $script:registry[$key][1] } } else { @{ Existe = $false; Clase = [string]$item.Clase; Dato = '' } } }
        $tests = '', '0', '1', '2', '3', '4', '5', '10', '18', '24', '26', '38', '99', '100', '149', '150', '151', '400', '5000', '5001', '9000001', 'Off', 'off', 'Warn', 'experimental', 'normal', '?:\pagefile.sys', '961cc777-2547-4f9d-8174-7d86181b8a7a', 'SwapEffectUpgradeEnable=1;'
        $old = @(foreach ($t in Get-TweakCatalog $pc) {
            "$($t.Id)|$($t.Grupo)|$($t.Nombre)|$($t.Sugerir)|$($t.Bien)|$($t.Mal)|$($t.Reinicio)|$($t.Que)|$($t.Costo)|$([bool]$t.SoloSiExiste)|$([bool]$t.SoloSiMal)"
            foreach ($v in $t.Valores) { $fits = if ($v.Sirve) { @($tests | Where-Object { try { & $v.Sirve $_ } catch { $false } }) -join ',' }; "  $(Get-TweakKey $v)|$($v.Clase)|$($v.Dato)|$($v.Defecto)|$([bool]$v.SiExiste)|$(Test-TweakAdmin $v)|$fits" }
        })
        $new = @(foreach ($t in (New-Tweaker).Catalog((ConvertTo-Pc $pc))) {
            "$($t.Id)|$($t.Group)|$($t.Name)|$(if ($t.Advised) { 'Recomendado' } else { 'Opcional' })|$($t.Good)|$($t.Bad)|$($t.Restart)|$($t.What)|$($t.Cost)|$($t.OnlyThere)|$($t.OnlyBad)"
            foreach ($v in $t.Values) { $fits = if ($v.Fits) { @($tests | Where-Object { $v.Fits.Invoke($_) }) -join ',' }; "  $($v.Key)|$($v.Class)|$($v.Data)|$($v.Default)|$($v.OnlyIfThere)|$($v.Admin)|$fits" }
        })
        $new -join "`n" | Should -Be ($old -join "`n")
    }
    It 'todos los valores del catálogo se pueden escribir, también el de las PC con poca memoria' {
        $pc = $onDesktop.Clone(); $pc.Ram = 8GB; $script:registry['Plan||'] = @('', '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c')
        foreach ($t in (New-Tweaker).Catalog((ConvertTo-Pc $pc))) { foreach ($v in $t.Values) {
            { [WindowsValue]::Check($v) } | Should -Not -Throw -Because $v.Key
            { Set-TweakValue @{ Tipo = $v.Kind; Ruta = $v.Path; Valor = $v.Name; Clase = $v.Class; Dato = $v.Data; Probar = $true } 'x' } | Should -Not -Throw -Because $v.Key
        } }
    }
    It 'acepta y rechaza lo mismo que el motor' {
        $ccs = 'HKLM\SYSTEM\CurrentControlSet'; $memory = "$ccs\Control\Session Manager\Memory Management"
        foreach ($c in @(@('Registro', 'HKLM\SOFTWARE\Otra', 'x', 'DWord', '1', $false), @('Registro', "$ccs\Services\wuauserv", 'Start', 'DWord', '4', $false), @('Registro', "$ccs\Services\wuauserv", 'Start', 'DWord', '3', $false), @('Registro', "$ccs\Services\RpcSs", 'Start', 'DWord', '4', $false),
            @('Registro', "$ccs\Services\SysMain", 'Start', 'DWord', '1', $false), @('Registro', "$ccs\Services\SysMain", 'Start', 'DWord', '4', $true), @('Registro', "$ccs\Services\SysMain", 'ImagePath', 'String', 'x', $false), @('Registro', $memory, 'PagingFiles', 'MultiString', '', $false),
            @('Registro', $memory, 'PagingFiles', 'MultiString', "C:\pagefile.sys 0 0`nD:\pagefile.sys", $false), @('Registro', $memory, 'PagingFiles', 'MultiString', "C:\otro.sys", $false), @('Registro', $memory, 'PagingFiles', 'MultiString', "C:\pagefile.sys`n", $false), @('Registro', $memory, 'PagingFiles', 'String', '?:\pagefile.sys', $false), @('Registro', $memory, 'LargeSystemCache', 'Binary', '0', $false),
            @('Plan', '', '', '', 'no', $false), @('Plan', '', '', '', '381b4222-f694-41f0-9685-ff5bb260df2e', $false), @('Tope', '381b4222-f694-41f0-9685-ff5bb260df2e', 'maximo', '', '4', $false), @('Tope', '381b4222-f694-41f0-9685-ff5bb260df2e', 'maximo', '', '100', $false), @('Tope', 'x & calc', 'maximo', '', '100', $false),
            @('Energia', '', 'modo', '', 'x', $false), @('Red', '', '', '', 'normal & calc', $false), @('Red', '', '', '', 'normal', $false), @('Tarea', '\Microsoft\Windows\Defrag\', 'Otra', '', '1', $false), @('Tarea', '\Microsoft\Windows\Defrag\', 'ScheduledDefrag', '', '1', $false), @('Animaciones', '', '', '', '2,0', $false), @('Animaciones', '', '', '', '0,1', $false), @('Otro', '', '', '', '', $false))) {
            $old = ''; $new = ''; $item = New-Object TweakValue; $item.Kind, $item.Path, $item.Name, $item.Class, $item.Data, $item.Delete = $c
            try { Set-TweakValue @{ Tipo = $c[0]; Ruta = $c[1]; Valor = $c[2]; Clase = $c[3]; Dato = $c[4]; Borrar = $c[5]; Probar = $true } 'x' } catch { $old = $_.Exception.Message }
            try { [WindowsValue]::Check($item) } catch { $new = $_.Exception.InnerException.Message }
            $new | Should -Be $old -Because ($c -join ' ')
        }
    }
    It 'esta PC se lee igual que con el motor, sin tocar nada' {
        $pc = Get-PcProfile; $mine = [PcProfile]::Read()
        "$($mine.Build) $($mine.Ram) $($mine.Chrome) $($mine.Portable) $($mine.Hibernates) $($mine.SystemOn) $($mine.HasSsd) $(@($mine.Plans.Keys | Sort-Object | ForEach-Object { "$_=$($mine.Plans[$_])" }))" | Should -Be "$($pc.Compilacion) $($pc.Ram) $($pc.Chrome) $($pc.Portatil) $($pc.Hibernacion) $($pc.SistemaEn) $($pc.HaySsd) $(@($pc.Planes.Keys | Sort-Object | ForEach-Object { "$_=$($pc.Planes[$_])" }))"
        $old = @(Get-Tweaks $pc | ForEach-Object { "$($_.Id)|$($_.Ahora)|$($_.Estado)|$($_.Admin)|$(@($_.Pendientes | ForEach-Object { Get-TweakKey $_ }))" })
        $new = @((New-Object Tweaker $dataFolder).States($mine, $null) | ForEach-Object { "$($_.Id)|$($_.Now)|$($_.State)|$($_.Admin)|$(@($_.Pending | ForEach-Object { $_.Key }))" })
        $new -join "`n" | Should -Be ($old -join "`n")
        $a = Get-SecurityState; $b = (New-Object Tweaker $dataFolder).ReadSecurity()
        "$($b.Modes['actualizaciones']) $($b.Modes['defender']) $($b.Modes['nucleo']) $($b.Locked) $($b.Other) $($b.ByPolicy) $($b.ServiceOff) $($b.Edition.Version) $($b.Edition.Product) $($b.Edition.Home) $($b.Edition.Insider)" |
            Should -Be "$($a.Modos.actualizaciones) $($a.Modos.defender) $($a.Modos.nucleo) $($a.Candado) $($a.OtroAntivirus) $($a.DefenderPorDirectiva) $($a.ServicioApagado) $($a.Edicion.Version) $($a.Edicion.Producto) $($a.Edicion.Home) $($a.Edicion.Insider)"
        [Math]::Abs(([Tweaker]::BootTime() - (Get-BootTime)).TotalSeconds) | Should -BeLessThan 2
    }
    It 'aplica, lo anota como el motor y al deshacer deja todo como estaba' {
        $by = New-Tweaker; $pc = ConvertTo-Pc $onDesktop; $cv = 'HKCU\Software\Microsoft\Windows\CurrentVersion'
        $script:registry["Registro|$cv\AdvertisingInfo|Enabled"] = @('DWord', '1')
        $done = @($by.Apply((Get-Ids 'publicidad', 'apps-solas', 'errores', 'llmnr'), $null, $pc)); @($done | Where-Object { $_.Ok }).Count | Should -Be 4; $script:point | Should -Be 'NitroSweep: antes de los cambios'
        $script:registry["Registro|$cv\AdvertisingInfo|Enabled"][1] | Should -Be '0'; $script:registry["Registro|$cv\ContentDeliveryManager|SilentInstalledAppsEnabled"][1] | Should -Be '0'
        @($by.States($pc, (Get-Ids 'publicidad')))[0].Changed | Should -BeTrue
        # El motor entiende lo que quedó anotado.
        $saved = @(Get-TweakChanges); $saved.Count | Should -Be 4; $one = @($saved | Where-Object { $_.Id -eq 'publicidad' })[0].Valores[0]; "$($one.Existia) $($one.ClaseAntes) $($one.Antes) $($one.Despues)" | Should -Be 'True DWord 1 0'
        [IO.File]::ReadAllText((Join-Path $dataFolder 'registro-limpieza.log')) | Should -Match 'Ajuste de Windows \| Identificador de publicidad'
        @($by.Undo((Get-Ids 'publicidad', 'apps-solas', 'errores', 'llmnr'), $null, $pc) | Where-Object { $_.Ok }).Count | Should -Be 4
        $script:registry.Count | Should -Be 1; $script:registry["Registro|$cv\AdvertisingInfo|Enabled"][1] | Should -Be '1'; $by.Changes().Count | Should -Be 0
    }
    It 'sin permiso lo dice, no lo anota, y lo que cambiaste vos después no se pisa' {
        $by = New-Tweaker; $pc = ConvertTo-Pc $onDesktop; $script:refuse = $true
        $done = @($by.Apply((Get-Ids 'errores', 'publicidad'), $null, $pc)); @($done | ForEach-Object { "$($_.Id):$($_.Why)" }) -join ';' | Should -Be 'errores:hacía falta el permiso de Windows;publicidad:'; @($by.Changes() | ForEach-Object Id) | Should -Be 'publicidad'; $script:point | Should -Be ''
        $script:registry['Registro|HKCU\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo|Enabled'] = @('DWord', '1'); @($by.States($pc, (Get-Ids 'publicidad')))[0].Changed | Should -BeFalse
        [void]$by.Undo((Get-Ids 'publicidad'), $null, $pc); $script:registry['Registro|HKCU\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo|Enabled'][1] | Should -Be '1'
    }
    It 'un valor con un formato raro no se toca' {
        $by = New-Tweaker; $script:registry['Registro|HKCU\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo|Enabled'] = @('Binary', '1 2'); @($by.Apply((Get-Ids 'publicidad'), $null, (ConvertTo-Pc $onDesktop)))[0].Why | Should -Be 'tiene un formato que no conozco'
        $script:registry.Values | ForEach-Object { $_[1] } | Should -Be '1 2'
    }
    It 'si el archivo de cambios está dañado no toca nada' {
        [IO.File]::WriteAllText($tweaksFile, '{"Cambios":['); { (New-Tweaker).Apply((Get-Ids 'publicidad'), $null, (ConvertTo-Pc $onDesktop)) } | Should -Throw; $script:registry.Count | Should -Be 0
    }
}

Describe 'Escribir en una clave de prueba' {
    BeforeAll { $sandbox = "Software\CleanIAPrueba$PID"; $owner = "$([WindowsValue]::Me)\$sandbox"; function New-Value([string]$path, [string]$name, [string]$data, [string]$kind = 'DWord', [bool]$delete = $false) { $made = New-Object TweakValue; $made.Path = $path; $made.Name = $name; $made.Data = $data; $made.Class = $kind; $made.Delete = $delete; $made } }
    AfterAll { [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKeyTree($sandbox, $false) }
    It 'escribe, lee y borra' {
        $one = New-Value 'HKCU\Control Panel\Desktop' 'MenuShowDelay' '100' 'String'; [WindowsValue]::Set($one, $owner); $now = [WindowsValue]::Get($one, $owner); "$($now.Exists) $($now.Class) $($now.Data)" | Should -Be 'True String 100'
        $one.Delete = $true; [WindowsValue]::Set($one, $owner); [WindowsValue]::Get($one, $owner).Exists | Should -BeFalse
    }
    It 'el menú completo se quita borrando la clave entera' {
        $path = 'HKCU\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32'; [WindowsValue]::Set((New-Value $path '' '' 'String'), $owner); [WindowsValue]::Get((New-Value $path '' '' 'String'), $owner).Exists | Should -BeTrue
        [WindowsValue]::Set((New-Value $path '' '' 'String' $true), $owner); $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey("$sandbox\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}"); $key | Should -BeNullOrEmpty
    }
}

Describe 'Seguridad en C#' {
    BeforeEach {
        $script:registry = @{}; $script:refuse = $false; if ([IO.File]::Exists($tweaksFile)) { [IO.File]::Delete($tweaksFile) }; $script:tamper = $false
        $rtp = 'Registro|HKLM\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection|DisableRealtimeMonitoring'; $wu = 'Registro|HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
        $by = New-Tweaker; $by.Edition = [Func[WindowsEdition]] { $made = New-Object WindowsEdition; $made.Version = '25H2'; $made.Product = 'Windows 11'; $made }
        $by.Defender = [Func[DefenderState]] { $made = New-Object DefenderState; $made.On = -not $script:registry.ContainsKey($rtp); $made.Locked = $script:tamper; $made }
        function Set-Mode([string]$id, [string]$mode) { $choice = New-Object 'Collections.Generic.Dictionary[string,string]'; $choice[$id] = $mode; @($by.SetModes($choice, $null)) }
    }
    It 'los modos son los del motor' {
        $info = @{ Version = '25H2'; Producto = 'Windows 11' }
        $old = @(foreach ($c in Get-ModeCatalog $info) { "$($c.Id)|$($c.Nombre)|$($c.Reinicio)|$(@($c.Valores | ForEach-Object { "$(Get-TweakKey $_)/$($_.Clase)" }))"; foreach ($m in $c.Modos) { "$($m.Id)|$($m.Nombre)|$($m.Que)|$($m.Riesgo)|$(@($m.Datos.Keys | Sort-Object | ForEach-Object { "$_=$($m.Datos[$_])" }))" } })
        $new = @(foreach ($c in [Control_]::All($by.Edition.Invoke())) { "$($c.Id)|$($c.Name)|$($c.Restart)|$(@($c.Values | ForEach-Object { "$($_.Key)/$($_.Class)" }))"; foreach ($m in $c.Modes) { "$($m.Id)|$($m.Name)|$($m.What)|$($m.Risk)|$(@($m.Data.Keys | Sort-Object | ForEach-Object { "$_=$($m.Data[$_])" }))" } })
        $new -join "`n" | Should -Be ($old -join "`n")
    }
    It 'cada modo queda como se eligió: <_>' -ForEach 'seguridad', 'manual', 'apagadas', 'automaticas' { (Set-Mode 'actualizaciones' $_)[0].Ok | Should -BeTrue; $by.ReadSecurity().Modes['actualizaciones'] | Should -Be $_ }
    It 'pasar por varios modos conserva lo que había, y se deshace' {
        $script:registry["$wu\AU|AUOptions"] = @('DWord', '2'); $script:registry["$wu|ExcludeWUDriversInQualityUpdate"] = @('DWord', '1')
        foreach ($mode in 'seguridad', 'apagadas', 'automaticas') { [void](Set-Mode 'actualizaciones' $mode) }
        $script:registry.Count | Should -Be 0; $by.ReadSecurity().Changed | Should -BeTrue; @($by.Undo((Get-Ids 'actualizaciones'), $null, (ConvertTo-Pc $onDesktop)))[0].Ok | Should -BeTrue
        $script:registry["$wu\AU|AUOptions"][1] | Should -Be '2'; $script:registry.Count | Should -Be 2; $by.ReadSecurity().Changed | Should -BeFalse
    }
    It 'si otro programa apagó el servicio, lo vuelve a habilitar' { $key = 'Registro|HKLM\SYSTEM\CurrentControlSet\Services\wuauserv|Start'; $script:registry[$key] = @('DWord', '4'); $by.ReadSecurity().ServiceOff | Should -BeTrue; [void](Set-Mode 'actualizaciones' 'automaticas'); $script:registry[$key][1] | Should -Be '3' }
    It 'Defender se apaga, se recuerda sin insistir y se vuelve a encender sin rastros' {
        (Set-Mode 'defender' 'apagado')[0].Ok | Should -BeTrue; $now = Get-Date; $by.DefenderReminder(@{}, $now) | Should -Be 0; $by.DefenderReminder(@{}, $now.AddHours(2.5)) | Should -Be 2; $by.DefenderReminder(@{ UltimoAvisoDefender = $now.AddHours(1).ToString('o') }, $now.AddHours(2.5)) | Should -Be 0
        (Set-Mode 'defender' 'encendido')[0].Name | Should -Be 'Antivirus de Windows (Defender): encendido'; $script:registry.Count | Should -Be 0; $by.Changes().Count | Should -Be 0
    }
    It 'con la protección contra alteraciones no toca Defender; un modo inventado no pasa' { $script:tamper = $true; (Set-Mode 'defender' 'apagado')[0].Why | Should -Match 'Protección contra alteraciones'; $script:registry.Count | Should -Be 0; { Set-Mode 'defender' 'otro' } | Should -Throw '*Opción no permitida.*' }
    It 'excluir acepta y rechaza lo mismo que el motor: <_>' -ForEach 'C:\', 'C:\Windows', 'C:\Windows\System32', 'C:\Program Files', 'C:\Users', 'C:\Users\x\Downloads', 'C:\Users\x\AppData\Local\Temp', 'C:\no-existe-esto', 'relativa', 'C:\a*b', 'C:\Program Files\Common Files\' {
        $path = [string]$_; $old = try { Test-ExclusionPath $path } catch { $_.Exception.Message }; $new = try { [Tweaker]::ExclusionPath($path) } catch { $_.Exception.InnerException.Message }; $new | Should -Be $old
    }
}
