# Pruebas de Diagnóstico (Pester 5, Windows PowerShell 5.1). No abren ventanas, no piden permisos y no salen a internet.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FrameTrace' -as [type])) {
        Add-Type -Path (& (Join-Path $source 'Fuentes.ps1')) -ReferencedAssemblies System.Windows.Forms, System.Drawing
    }
    foreach ($file in 'Motor', 'Aplicaciones', 'Optimizar', 'Asistente', 'Diagnostico') { . (Join-Path $source "$file.ps1") }
    $dataFolder = Join-Path $TestDrive 'datos'; [void][IO.Directory]::CreateDirectory($dataFolder)
    $settingsFile = Join-Path $dataFolder 'ajustes.json'; $tweaksFile = Join-Path $dataFolder 'optimizar.json'; $optimizerFile = Join-Path $dataFolder 'optimizador.json'; $offFile = Join-Path $dataFolder 'apagados.json'
    $gameFile = Join-Path $dataFolder 'juego.json'; $gameLogFile = Join-Path $dataFolder 'partidas.json'
    $logFile = Join-Path $dataFolder 'registro-limpieza.log'; $historyFile = Join-Path $dataFolder 'historial.json'; $usageFile = Join-Path $dataFolder 'uso.json'; $backupFolder = Join-Path $dataFolder 'respaldos'; $healthFile = Join-Path $dataFolder 'salud.json'; $growthFile = Join-Path $dataFolder 'crecimiento.json'; $sleepFile = Join-Path $dataFolder 'dormidos.txt'; $learningFile = Join-Path $dataFolder 'aprendizaje.json'
    $loadFile = Join-Path $dataFolder 'carga.json'; $gameServices = @(); $gameShells = '^$'
    $spikeFile = Join-Path $dataFolder 'picos.json'; $bootFile = Join-Path $dataFolder 'arranques.json'; $fpsFile = Join-Path $dataFolder 'fps.json'; $heatFile = Join-Path $dataFolder 'calor.json'; $errorFile = Join-Path $dataFolder 'errores.log'; $fpsFolder = Join-Path $dataFolder 'fps'
    function New-Spike($when, [string]$kind = 'Procesador', [string]$name = 'ejemplo', [int]$value = 95, [bool]$front = $false) { [pscustomobject]@{ When = $when; Kind = $kind; Name = $name; Path = ''; Value = $value; Front = $front } }
    function New-Use([int]$id, [string]$name, [double]$seconds, [long]$read = 0, [long]$memory = 0) { $use = New-Object ProgramUse; $use.Id = $id; $use.Name = $name; $use.Seconds = $seconds; $use.Read = $read; $use.Memory = $memory; $use }
    function New-Photo($uses) { $photo = New-Object 'Collections.Generic.Dictionary[int,ProgramUse]'; foreach ($use in $uses) { $photo[$use.Id] = $use }; , $photo }
}

Describe 'Momentos lentos' {
    BeforeEach { foreach ($file in [IO.Directory]::GetFiles($dataFolder)) { [IO.File]::Delete($file) } }
    It 'señala al que más procesador usó, juntando sus procesos' {
        $r = @([SlowWatch]::Blame((New-Photo @((New-Use 10 'a' 5), (New-Use 11 'a' 5), (New-Use 12 'b' 5))), (New-Photo @((New-Use 10 'a' 20), (New-Use 11 'a' 20), (New-Use 12 'b' 25))), 10, 95, 0, 0, 4, 12))
        $r.Count | Should -Be 1; $r[0].Name | Should -Be 'a'; $r[0].Kind | Should -Be 'Procesador'; $r[0].Front | Should -BeFalse
    }
    It 'si ninguno lo explica, es trabajo de Windows' { @([SlowWatch]::Blame((New-Photo @((New-Use 10 'a' 5))), (New-Photo @((New-Use 10 'a' 6))), 10, 95, 0, 0, 4, 0))[0].Name | Should -Be '' }
    It 'un proceso nuevo con el mismo número no hereda lo del anterior' { @([SlowWatch]::Blame((New-Photo @((New-Use 10 'viejo' 900))), (New-Photo @((New-Use 10 'nuevo' 30))), 10, 95, 0, 0, 4, 0))[0].Name | Should -Be 'nuevo' }
    It 'dice qué servicio de Windows es, y nada si no es uno' {
        $service = Get-CimInstance Win32_Service -Filter "State='Running' AND ProcessId > 0" | Group-Object ProcessId | Where-Object Count -eq 1 | Select-Object -First 1; [SlowWatch]::ServicesOf([int]$service.Name) | Should -Be $service.Group[0].DisplayName
        [SlowWatch]::ServicesOf($PID) | Should -Be ''
    }
    It 'distingue disco y memoria' {
        $r = @([SlowWatch]::Blame((New-Photo @((New-Use 10 'a' 5 0 100MB), (New-Use 12 'b' 5 0 3GB))), (New-Photo @((New-Use 10 'a' 5 800MB 100MB), (New-Use 12 'b' 5 0 3GB))), 10, 10, 99, 95, 4, 0))
        ($r | Where-Object Kind -eq 'Disco').Name | Should -Be 'a'; ($r | Where-Object Kind -eq 'Memoria').Name | Should -Be 'b'
    }
    It 'junta los seguidos y separa los que no' {
        $t = (Get-Date).AddHours(-2)
        Add-Spikes @((New-Spike $t), (New-Spike $t.AddSeconds(10) -value 99), (New-Spike $t.AddMinutes(30)))
        $r = @(Get-Spikes); $r.Count | Should -Be 2; $r[1].Segundos | Should -Be 20; $r[1].Valor | Should -Be 99
    }
    It 'no cuenta el procesador de lo que estás usando, pero sí su memoria' {
        Add-Spikes @((New-Spike (Get-Date) -front $true), (New-Spike (Get-Date) 'Memoria' -front $true))
        $r = @(Get-Spikes); $r.Count | Should -Be 1; $r[0].Que | Should -Be 'Memoria'
    }
    It 'olvida lo de hace más de dos semanas' { Add-Spikes @(New-Spike (Get-Date).AddDays(-20)); Add-Spikes @(New-Spike (Get-Date)); @((Read-Json $spikeFile @{}).Picos).Count | Should -Be 1 }
    It 'resume por el que más tiempo molestó' {
        $t = (Get-Date).AddHours(-5); Add-Spikes @(0..8 | ForEach-Object { New-Spike $t.AddSeconds(10 * $_) 'Disco' 'largo' }); Add-Spikes @((New-Spike $t.AddHours(1) -name 'corto'), (New-Spike $t.AddHours(2) -name 'corto'))
        $top = Get-SpikeSummary @(Get-Spikes); $top.Nombre | Should -Be 'largo'; $top.Veces | Should -Be 1
    }
    It 'se prende, se apaga y mide de verdad' {
        [SlowWatch]::Start(); [SlowWatch]::Running | Should -BeTrue; [SlowWatch]::Stop(); [SlowWatch]::Running | Should -BeFalse
        [SlowWatch]::MemoryLoad() | Should -BeGreaterThan 1; [ProgramUse]::All().Count | Should -BeGreaterThan 10
        (New-Object LoadMeter).Cpu() | Should -BeIn (0..100); [HeatProbe]::CpuLimit() | Should -BeIn (1..100)
    }
}

Describe 'Arranque' {
    BeforeEach { foreach ($file in [IO.Directory]::GetFiles($dataFolder)) { [IO.File]::Delete($file) } }
    It 'sin medir no inventa' { Get-StartupReport | Should -BeNullOrEmpty }
    It 'compara los primeros con los últimos recién con seis' {
        $make = { param($list) Write-Json $bootFile @{ Arranques = @($list | ForEach-Object { @{ Fecha = (Get-Date).ToString('o'); Segundos = $_; Programas = @(@{ Nombre = 'A'; Proceso = 'a'; Cpu = 3.5; Leido = 10; A = 4 }) } }) } }
        & $make 80, 90, 85, 40, 30; (Get-StartupReport).Antes | Should -BeNullOrEmpty
        & $make 80, 90, 85, 40, 30, 35; $r = Get-StartupReport; $r.Antes | Should -Be 85; $r.Ahora | Should -Be 35; $r.Segundos | Should -Be 35; $r.Programas[0].Cpu | Should -Be 3.5
    }
    It 'dice cuánto trabajó cada programa del arranque, también si lo abre un ayudante' {
        Write-Json $bootFile @{ Arranques = @(foreach ($cpu in 2, 9, 4) { @{ Fecha = (Get-Date).ToString('o'); Segundos = 40; Programas = @(@{ Nombre = 'Charla'; Proceso = 'Charla'; Cpu = $cpu; Leido = 1; A = 1 }) } }) }
        $costs = Get-StartupCosts @([pscustomobject]@{ Id = 'a'; Nombre = 'Otra cosa'; Encendido = $true; Programa = 'C:\P\Update.exe'; Comando = '"C:\P\Update.exe" --processStart Charla.exe' }, [pscustomobject]@{ Id = 'b'; Nombre = 'Nada'; Encendido = $true; Programa = 'C:\P\nada.exe'; Comando = 'C:\P\nada.exe' }, [pscustomobject]@{ Id = 'c'; Nombre = 'Charla'; Encendido = $false; Programa = ''; Comando = '' })
        $costs['a'] | Should -Be 4; $costs.Count | Should -Be 1
    }
    It 'con la PC prendida hace rato no mide' { Measure-Startup 1; [IO.File]::Exists($bootFile) | Should -BeFalse }
}

Describe '¿Sirvieron los cambios?' {
    BeforeEach {
        foreach ($file in [IO.Directory]::GetFiles($dataFolder)) { [IO.File]::Delete($file) }
        $day = [DateTime]'2026-03-01T09:00:00'
        function Set-Boots([int[]]$seconds) { $n = 0; Write-Json $bootFile @{ Arranques = @($seconds | ForEach-Object { @{ Fecha = $day.AddDays($n++).ToString('o'); Segundos = $_; Programas = @() } }) } }
        function New-Change([string]$name, [double]$after) { [pscustomobject]@{ Nombre = $name; Fecha = $day.AddDays($after) } }
    }
    It 'sin cambios no dice nada' { Set-Boots 50, 50, 50, 30, 30, 30; Get-ChangeEffect @() | Should -BeNullOrEmpty }
    It 'reconoce la mejora, lo que empeora y lo que no se nota' {
        Set-Boots 50, 90, 52, 38, 36, 20; $r = Get-ChangeEffect @(New-Change 'A' 2.5); $r.Veredicto | Should -Be 'Mejor'; $r.Antes | Should -Be 52; $r.Ahora | Should -Be 36
        Set-Boots 30, 31, 30, 45, 44, 46; (Get-ChangeEffect @(New-Change 'A' 2.5)).Veredicto | Should -Be 'Peor'
        Set-Boots 50, 51, 50, 48, 47, 48; (Get-ChangeEffect @(New-Change 'A' 2.5)).Veredicto | Should -Be 'Igual'
    }
    It 'cuenta los arranques que faltan y no compara sin un antes' {
        Set-Boots 50, 50, 50, 30; $r = Get-ChangeEffect @(New-Change 'A' 2.5); $r.Veredicto | Should -Be 'Falta'; $r.Faltan | Should -Be 2
        Set-Boots 50, 30, 30, 30; (Get-ChangeEffect @(New-Change 'A' 0.5)).Veredicto | Should -Be 'SinAntes'
        [IO.File]::Delete($bootFile); (Get-ChangeEffect @(New-Change 'A' 0.5)).Veredicto | Should -Be 'SinAntes'
    }
    It 'mide el último cambio por separado, y todos juntos si están pegados' {
        Set-Boots 80, 80, 80, 50, 50, 50, 30, 30, 30; $r = Get-ChangeEffect @((New-Change 'A' 2.5), (New-Change 'B' 5.5)); $r.Antes | Should -Be 50; $r.Ahora | Should -Be 30; @($r.Cambios).Nombre | Should -Be 'B'
        Set-Boots 80, 80, 80, 60, 30, 30, 30; $r = Get-ChangeEffect @((New-Change 'A' 2.5), (New-Change 'B' 3.5)); $r.Antes | Should -Be 80; $r.Ahora | Should -Be 30; @($r.Cambios).Count | Should -Be 2
    }
    It 'junta ajustes, programas quitados y arranque, sin los que no tienen fecha' {
        Mock Get-TweakChanges { @{ Id = 'x'; Nombre = 'Ajuste'; Fecha = '2026-03-01T10:00:00' } }; Mock Get-OffPrograms { @{ Id = 'y'; Nombre = 'Programa'; Fecha = '2026-03-02T10:00:00' } }
        Mock Get-Settings { @{ ArranqueApagado = @(@{ Nombre = 'Viejo' }, @{ Nombre = 'Nuevo'; Fecha = '2026-03-03T10:00:00' }) } }
        @(Get-DatedChanges).Nombre | Should -Be 'Ajuste', 'Programa', 'Nuevo'
    }
}

Describe 'Internet' {
    BeforeEach { foreach ($file in [IO.Directory]::GetFiles($dataFolder)) { [IO.File]::Delete($file) } }
    BeforeAll {
        function New-Net([int]$near = 2, [int]$nearLost = 0, [int]$far = 18, [int]$farLost = 0, [double]$jitter = 2, [bool]$wifi = $true) {
            [pscustomobject]@{ Conectado = $true; Wifi = $wifi; Modem = @{ Sent = 15; Lost = $nearLost; Average = $near }; Afuera = @{ Sent = 30; Lost = $farLost; Average = $far; Jitter = $jitter }; Cortes = @() }
        }
    }
    It 'todo bien' { (Get-InternetVerdict (New-Net)).Estado | Should -Be 'Bien' }
    It 'culpa al wifi si el módem tarda' { (Get-InternetVerdict (New-Net -near 60)).Texto | Should -BeLike '*wifi*' }
    It 'culpa al proveedor si se pierde afuera' { (Get-InternetVerdict (New-Net -farLost 3)).Texto | Should -BeLike '*proveedor*' }
    It 'un módem que nunca contesta no es un problema' { (Get-InternetVerdict (New-Net -nearLost 15 -near 0)).Estado | Should -Be 'Bien' }
    It 'sin conexión lo dice' { (Get-InternetVerdict ([pscustomobject]@{ Conectado = $false })).Estado | Should -Be 'Mal' }
    It 'recomienda otro DNS solo si se nota' {
        $make = { param([double]$own, [double]$other) @([pscustomobject]@{ Nombre = 'El tuyo'; Servidor = '10.0.0.1'; Propio = $true; Ms = $own }, [pscustomobject]@{ Nombre = 'Cloudflare'; Servidor = '1.1.1.1'; Propio = $false; Ms = $other }) }
        Get-DnsAdvice (& $make 25 15) | Should -BeNullOrEmpty; Get-DnsAdvice (& $make 60 15) | Should -BeLike 'Cloudflare*45 ms*'; Get-DnsAdvice (& $make -1 15) | Should -BeLike '*no contestó*'
    }
    It 'arma bien la pregunta de DNS' { $q = [NetProbe]::Question(258, 'ab.com'); ($q -join ',') | Should -Be '1,2,1,0,0,1,0,0,0,0,0,0,2,97,98,3,99,111,109,0,0,1,0,1' }
    It 'cuenta cortes, no apagados ni siestas' {
        $t = (Get-Date).Date; $e = { param($h, $back, $net = 'Casa') [pscustomobject]@{ Hora = $t.AddMinutes($h); Vuelve = $back; Red = $net } }
        $events = @((& $e 10 $false), (& $e 11 $true), (& $e 100 $false), (& $e 105 $true), (& $e 200 $false), (& $e 400 $true), (& $e 500 $false), (& $e 501 $true 'Otra'))
        $cuts = @(Select-NetworkCuts $events @($t.AddMinutes(99))); $cuts.Count | Should -Be 1; $cuts[0].Segundos | Should -Be 60
    }
    It 'junta el uso por programa y reconoce a Windows y a las apps de la Store' {
        $r = @(Join-NetworkUse @(@{ Id = '\device\x\uno\chrome.exe'; Baja = 5MB; Sube = 1MB }, @{ Id = '\device\x\dos\chrome.exe'; Baja = 5MB; Sube = 0 }, @{ Id = ''; Baja = 3MB; Sube = 0 }, @{ Id = 'Tienda_abc!App'; Baja = 2MB; Sube = 0 }, @{ Id = '\a\poco.exe'; Baja = 5; Sube = 5 }))
        $r.Count | Should -Be 3; $r[0].Nombre | Should -Be 'chrome'; $r[0].Total | Should -Be 11MB; $r[1].Nombre | Should -Be 'Windows'; $r[2].Nombre | Should -Be 'Tienda'
    }
}

Describe 'Video' {
    BeforeEach { foreach ($file in [IO.Directory]::GetFiles($dataFolder)) { [IO.File]::Delete($file) } }
    It 'avisa si tiene más de un año o falta, e ignora las pantallas virtuales' {
        $make = { param($name, $vendor, $days) [pscustomobject]@{ Name = $name; PNPDeviceID = $vendor; DriverDate = (Get-Date).AddDays(-$days); DriverVersion = '1.0' } }
        $r = @(Get-VideoCards @((& $make 'GeForce' 'PCI\VEN_10DE&DEV_1' 30), (& $make 'Radeon' 'PCI\VEN_1002&DEV_1' 500), (& $make 'Microsoft Basic Display Adapter' 'PCI\VEN_8086&DEV_1' 5), (& $make 'Virtual' 'ROOT\X' 900)))
        $r.Count | Should -Be 3; $r[0].Viejo | Should -BeFalse; $r[1].Viejo | Should -BeTrue; $r[2].Basico | Should -BeTrue; $r[2].Viejo | Should -BeTrue
        foreach ($card in $r) { ([uri]$card.Pagina).Host | Should -Match '(nvidia\.com|amd\.com|intel\.la)$'; $card.Pagina | Should -BeLike 'https://*' }
    }
}

Describe 'Cuelgues' {
    BeforeEach { foreach ($file in [IO.Directory]::GetFiles($dataFolder)) { [IO.File]::Delete($file) } }
    It 'explica la pantalla azul y no la cuenta dos veces' {
        $t = Get-Date; $r = @(Get-CrashReport @([pscustomobject]@{ Origen = 'Microsoft-Windows-WER-SystemErrorReporting'; Hora = $t; Datos = @('0x00000116 (0xffff, 0x0)', 'C:\x.dmp') }, [pscustomobject]@{ Origen = 'Microsoft-Windows-Kernel-Power'; Hora = $t.AddMinutes(-1); Datos = @('278', '0') }))
        $r.Count | Should -Be 1; $r[0].Tipo | Should -Be 'Pantalla azul'; $r[0].Nombre | Should -Be 'Código 0x116'; $r[0].Texto | Should -BeLike '*placa de video*'
    }
    It 'distingue un corte de luz de una pantalla azul' {
        $r = @(Get-CrashReport @([pscustomobject]@{ Origen = 'Microsoft-Windows-Kernel-Power'; Hora = (Get-Date); Datos = @('0') }, [pscustomobject]@{ Origen = 'Microsoft-Windows-Kernel-Power'; Hora = (Get-Date).AddDays(-1); Datos = @('209') }))
        $r[0].Nombre | Should -Be 'Código 0xD1'; $r[1].Tipo | Should -Be 'Se apagó de golpe'
    }
    It 'junta las veces de cada programa y reconoce al controlador de video' {
        $make = { param($name, $module) [pscustomobject]@{ Origen = 'Application Error'; Hora = (Get-Date); Datos = @($name, '1', 'x', $module) } }
        $r = @(Get-CrashReport @((& $make 'juego.exe' 'nvwgf2umx.dll'), (& $make 'juego.exe' 'nvwgf2umx.dll'), (& $make 'otro.exe' 'ntdll.dll')))
        $r[0].Nombre | Should -Be 'juego'; $r[0].Veces | Should -Be 2; $r[0].Texto | Should -BeLike '*video*'; $r[1].Texto | Should -BeLike '*error suyo*'
    }
    It 'los códigos raros también se muestran' { Get-StopReason 0x999 | Should -BeLike '*poco común*'; Get-StopReason 0xC000021AL | Should -BeLike '*vital*'; Get-StopReason 0x1A | Should -BeLike '*RAM*' }
    It 'sin nada, nada' { @(Get-CrashReport @()).Count | Should -Be 0 }
}

Describe 'Batería' {
    BeforeEach { foreach ($file in [IO.Directory]::GetFiles($dataFolder)) { [IO.File]::Delete($file) } }
    BeforeAll { function New-Battery([string]$inside) { "<?xml version=`"1.0`"?><BatteryReport xmlns=`"http://schemas.microsoft.com/battery/2012`"><Batteries>$inside</Batteries></BatteryReport>" } }
    It 'calcula cuánto le queda' { $r = Get-BatteryReport (New-Battery '<Battery><DesignCapacity>50000</DesignCapacity><FullChargeCapacity>33000</FullChargeCapacity><CycleCount>410</CycleCount></Battery>'); $r.Salud | Should -Be 66; $r.Ciclos | Should -Be 410 }
    It 'nunca pasa de 100' { (Get-BatteryReport (New-Battery '<Battery><DesignCapacity>50000</DesignCapacity><FullChargeCapacity>51000</FullChargeCapacity><CycleCount>0</CycleCount></Battery>')).Salud | Should -Be 100 }
    It 'sin batería no muestra nada' { Get-BatteryReport (New-Battery '') | Should -BeNullOrEmpty }
}

Describe 'FPS' {
    BeforeEach { foreach ($file in [IO.Directory]::GetFiles($dataFolder)) { [IO.File]::Delete($file) } }
    BeforeAll {
        $t0 = New-Object DateTime(2026, 1, 1, 0, 0, 0, ([DateTimeKind]::Utc))
        function New-Frames($start, [double]$fps, [int]$seconds) { for ($i = 0; $i -lt $fps * $seconds; $i++) { $start.AddTicks([long](1e7 * $i / $fps)) } }
    }
    It 'saca el promedio y el 1 % más lento' {
        $frames = [DateTime[]]@(@(New-Frames $t0 100 10) + $t0.AddSeconds(10.09)); $r = [FrameTrace]::Measure($frames, [DateTime[]]@($t0), [DateTime[]]@($t0.AddSeconds(11)))
        $r.Average | Should -BeGreaterThan 98; $r.Average | Should -BeLessThan 100; $r.Low | Should -BeLessThan 60
    }
    It 'compara los tramos sin mezclarlos y lo guarda' {
        $frames = @(); $parts = @()
        foreach ($i in 0..3) { $from = $t0.AddSeconds(30 * $i); $frames += @(New-Frames $from $(if ($i % 2) { 90 } else { 60 }) 20); $parts += @{ Con = [bool]($i % 2); Desde = $from; Hasta = $from.AddSeconds(20) } }
        $r = Save-FpsResult 'Juego' $frames $parts; $r.Ok | Should -BeTrue; $r.Prueba.Sin | Should -Be 60; $r.Prueba.Con | Should -Be 90; @(Get-FpsTests).Count | Should -Be 1
        Format-FpsResult $r.Prueba | Should -BeLike '*60 FPS*90*ayuda*'
    }
    It 'no vende como mejora una diferencia que no se nota' {
        Format-FpsResult @{ Nombre = 'J'; Sin = 100; Con = 101; SinBajo = 60; ConBajo = 61 } | Should -BeLike '*No cambia nada*'
        Format-FpsResult @{ Nombre = 'J'; Sin = 100; Con = 90; SinBajo = 60; ConBajo = 50 } | Should -BeLike '*peor*'
    }
    It 'solo se mide sola la primera vez, sin insistir, y nunca si Windows va a preguntar' {
        [IO.File]::Delete($fpsFile); $path = 'C:\Games\steamapps\common\Juego Uno\uno.exe'; $script:asks = $false
        Mock Test-ElevationPrompt { $script:asks }
        Test-FpsDue $path | Should -BeTrue
        $script:asks = $true; Test-FpsDue $path | Should -BeFalse; $script:asks = $false
        foreach ($i in 1..3) { Add-FpsTry $path }; Test-FpsDue $path | Should -BeFalse
        Write-Json $fpsFile @{ Pruebas = @(@{ Nombre = 'Juego Uno'; Fecha = (Get-Date).AddDays(-3).ToString('o') }) }; Test-FpsDue $path | Should -BeFalse
        Write-Json $fpsFile @{ Pruebas = @(@{ Nombre = 'Juego Uno'; Fecha = (Get-Date).AddDays(-40).ToString('o') }) }; Test-FpsDue $path | Should -BeTrue
        Mock Get-Settings { @{ MedirFps = $false } }; Test-FpsDue $path | Should -BeFalse
        [IO.File]::Delete($fpsFile)
    }
    It 'si no pudo comparar, dice por qué, y al medirlo se olvida' {
        $on = @{ ModoJuego = $true; MedirFps = $true }; $path = 'C:\Games\steamapps\common\Juego Uno\uno.exe'; $note = { param($settings = $on, $asks = $false) (Get-FpsNote 'Juego Uno' (Read-Json $fpsFile @{}) $settings $asks).Texto }
        & $note | Should -Match 'próxima vez'; & $note $on $true | Should -Match 'pide permiso'; & $note @{ ModoJuego = $false } | Should -Match 'modo juego activado'; & $note @{ ModoJuego = $true; MedirFps = $false } | Should -Match 'Apagaste'
        Add-FpsTry $path; Save-FpsMiss 'Juego Uno' 'Saliste del juego.' | Should -Be 1; & $note | Should -Be 'Saliste del juego. La próxima vez que lo juegues lo mido otra vez.'
        foreach ($i in 1..2) { Add-FpsTry $path }; Save-FpsMiss 'Juego Uno' 'Saliste del juego.' | Should -Be 3; & $note | Should -Match 'tres veces'
        $parts = @(foreach ($i in 0..3) { @{ Con = [bool]($i % 2); Desde = $t0.AddSeconds(30 * $i); Hasta = $t0.AddSeconds(30 * $i + 20) } }); $frames = @(foreach ($i in 0..3) { New-Frames $t0.AddSeconds(30 * $i) $(if ($i % 2) { 90 } else { 60 }) 20 })
        [void](Save-FpsResult 'Juego Uno' $frames $parts); $done = Get-FpsNote 'Juego Uno' (Read-Json $fpsFile @{}) $on $false
        $done.Medido | Should -BeTrue; $done.Sin | Should -Be 60; $done.Con | Should -Be 90; $done.Gana | Should -Be 50; (Read-Json $fpsFile @{}).Motivos.Count | Should -Be 0
        [IO.File]::Delete($fpsFile)
    }
    It 'con pocas imágenes no opina' { (Save-FpsResult 'J' @(New-Frames $t0 5 4) @(@{ Con = $false; Desde = $t0; Hasta = $t0.AddSeconds(2) }, @{ Con = $true; Desde = $t0.AddSeconds(2); Hasta = $t0.AddSeconds(4) })).Ok | Should -BeFalse; [IO.File]::Exists($fpsFile) | Should -BeFalse }
    It 'la parte con permisos solo escribe en su carpeta' -ForEach @('C:\Windows\System32', 'C:\x\fps\..\..\Windows', 'C:\x\fps\corto', '\\otra\fps\0123456789abcdef0123456789abcdef') { { Save-FrameTrace @{ Ruta = $_ } '' } | Should -Throw 'Carpeta no permitida.' }
    It 'si se cancela antes de empezar, no graba ni llama a Windows' {
        $folder = Join-Path $fpsFolder ('a' * 32); [void][IO.Directory]::CreateDirectory($folder); [IO.File]::WriteAllText("$folder\cancelar", 'Cancelado.')
        Save-FrameTrace @{ Ruta = $folder } ''; [IO.File]::Exists("$folder\traza.etl") | Should -BeFalse
        $r = Measure-GameFps $folder; $r.Ok | Should -BeFalse; $r.Motivo | Should -Be 'Cancelado.'
    }
    It 'sin juego se cansa y avisa a la parte con permisos' {
        $folder = Join-Path $fpsFolder ('b' * 32); [void][IO.Directory]::CreateDirectory($folder); Mock Test-IsGame { $false }
        (Measure-GameFps $folder 1 0 0).Motivo | Should -BeLike 'No abriste*'; [IO.File]::Exists("$folder\cancelar") | Should -BeTrue
    }
    It 'alterna cuatro tramos y deja el modo juego como estaba' {
        $folder = Join-Path $fpsFolder ('c' * 32); [void][IO.Directory]::CreateDirectory($folder); [IO.File]::WriteAllText("$folder\grabando", '')
        $script:order = @(); $me = [Diagnostics.Process]::GetCurrentProcess(); $path = [GameBooster]::PathOf($PID)
        Mock Start-Sleep { }; Mock Test-IsGame { $true }; Mock Start-GameMode { $script:order += 'con' }; Mock Stop-GameMode { $script:order += 'sin' }
        # El juego de mentira es la ventana de adelante: si ahora no hay ninguna, no se puede probar.
        $front = [GameBooster]::Foreground(); if (-not $front.Path) { Set-ItResult -Skipped -Because 'no hay ninguna ventana adelante'; return }
        $r = Measure-GameFps $folder 1 0 30
        ($order | Select-Object -First 4) -join ',' | Should -Be 'sin,con,sin,con'; $order[-1] | Should -Be 'sin'; $r.Ok | Should -BeFalse; [IO.File]::Exists("$folder\terminar") | Should -BeTrue
    }
}

Describe 'Perfil de un juego' {
    BeforeEach { foreach ($file in [IO.Directory]::GetFiles($dataFolder)) { [IO.File]::Delete($file) } }
    It 'se guarda por juego y sin nada propio se borra' {
        $path = 'D:\Steam\steamapps\common\Ejemplo\bin\juego.exe'
        (Get-GameProfile $path).Propio | Should -BeFalse; (Get-GameProfile $path).Plan | Should -BeTrue
        Save-GameProfile $path @('navegador') @('grabador') $false
        $own = Get-GameProfile 'D:\Steam\steamapps\common\Ejemplo\'; $own.Cerrar | Should -Be 'navegador'; $own.Dejar | Should -Be 'grabador'; $own.Plan | Should -BeFalse
        (Get-GameProfile 'D:\Steam\steamapps\common\Otro\x.exe').Propio | Should -BeFalse
        (Get-GameProfile '').Propio | Should -BeFalse; (Get-GameProfile '').Plan | Should -BeTrue
        Save-GameProfile $path @() @() $true; (Get-GameProfile $path).Propio | Should -BeFalse
    }
    It 'guarda ventiladores, métricas, pantalla y fuerza, y descarta lo que no entiende' {
        $path = 'D:\J\Ejemplo\juego.exe'
        Save-GameProfile $path @() @() $true @{ Fuerte = $true; Pantalla = $true; Vent = 'p80'; Metricas = 'fps' }
        $own = Get-GameProfile $path; $own.Propio | Should -BeTrue; $own.Fuerte | Should -BeTrue; $own.Pantalla | Should -BeTrue; $own.Vent | Should -Be 'p80'; $own.Metricas | Should -Be 'fps'; $own.Plan | Should -BeTrue
        Save-GameProfile $path @() @() $true @{ Vent = 'rapido'; Metricas = 'otra' }
        $own = Get-GameProfile $path; $own.Vent | Should -Be ''; $own.Metricas | Should -Be ''; $own.Fuerte | Should -BeFalse
        Save-GameProfile $path @() @() $true @{ Fuerte = $false; Pantalla = $false; Vent = ''; Metricas = '' }; (Get-GameProfile $path).Propio | Should -BeFalse
    }
    It 'un perfil guardado por una versión anterior sigue valiendo' {
        $settings = Get-Settings; $settings.PerfilesJuego[(Get-GameFolder 'C:\J\juego.exe').ToLowerInvariant()] = @{ Cerrar = @('navegador'); Dejar = @(); Plan = $false }; Save-Settings $settings
        $own = Get-GameProfile 'C:\J\juego.exe'; $own.Cerrar | Should -Be 'navegador'; $own.Plan | Should -BeFalse; $own.Fuerte | Should -BeFalse; $own.Vent | Should -Be ''; $own.Metricas | Should -Be ''
    }
    It 'con el perfil a fondo aprieta desde el principio y lo cuenta' {
        Mock Test-CanQuiet { $false }; Mock Get-TweakValue { @{ Dato = 'x' } }; Mock Measure-Background { 0 }; Mock Switch-GameServices { }; Mock Clear-GameMemory { 0 }; Mock Clear-VideoMemory { @{ Quedan = @(); Liberada = 0 } }
        Save-GameProfile 'C:\J\juego.exe' @() @() $true @{ Fuerte = $true }
        $r = Start-GameMode 999999 'C:\J\juego.exe'; $r.Exigente | Should -BeTrue; $r.Fuerte | Should -BeTrue; $r.Propio | Should -BeTrue; [void](Stop-GameMode)
    }
    It 'el monitor se devuelve solo si sigue como lo dejó la app' {
        [ScreenRates]::Now('\\.\NOEXISTE') | Should -Be 0; [ScreenRates]::Raise('\\.\NOEXISTE') | Should -Be 0; [ScreenRates]::Put('\\.\NOEXISTE', 60) | Should -BeFalse
        Get-GameScreen 999999 | Should -BeNullOrEmpty
    }
    It 'a lo que pediste no tocar no lo frena' {
        $path = [GameBooster]::PathOf($PID); $name = [Diagnostics.Process]::GetCurrentProcess().ProcessName
        $other = Start-Process (Join-Path $env:SystemRoot 'System32\ping.exe') '-n 60 127.0.0.1' -WindowStyle Hidden -PassThru
        try {
            Mock Test-CanQuiet { $name -eq 'PING' }; Mock Get-TweakValue { @{ Dato = 'x' } }; Mock Measure-Background { 0 }
            Save-GameProfile 'C:\J\juego.exe' @() @('PING') $true
            (Start-GameMode 999999 'C:\J\juego.exe').Frenados | Should -Be 0; [void](Stop-GameMode)
            Save-GameProfile 'C:\J\juego.exe' @() @() $true
            (Start-GameMode 999999 'C:\J\juego.exe').Frenados | Should -BeGreaterThan 0; [void](Stop-GameMode)
        } finally { Stop-Process -Id $other.Id -Force }
    }
}

Describe 'Volver todo como estaba' {
    BeforeEach { foreach ($file in [IO.Directory]::GetFiles($dataFolder)) { [IO.File]::Delete($file) } }
    It 'anota lo que apaga del arranque y lo olvida si lo prendés' {
        $item = [pscustomobject]@{ Tipo = 'Registro'; Ruta = 'HKCU\x'; Valor = 'Ejemplo'; Nombre = 'Ejemplo'; Admin = $false; Comando = '' }
        Mock Set-StartupItem { }; Switch-StartupItem $item $false; @((Get-Settings).ArranqueApagado).Count | Should -Be 1
        Switch-StartupItem $item $false; @((Get-Settings).ArranqueApagado).Count | Should -Be 1
        Switch-StartupItem $item $true; @((Get-Settings).ArranqueApagado).Count | Should -Be 0
    }
    It 'junta todo lo que cambió la app y lo deshace' {
        Mock Test-TweakKept { $true }; Mock Set-StartupItem { $script:on = $item.Encender }; Mock Undo-Tweaks { [pscustomobject]@{ Nombre = 'Widgets'; Ok = $true; Motivo = '' } }; Mock Enable-Programs { [pscustomobject]@{ Nombre = 'Agente'; Ok = $false; Motivo = 'no diste permiso' } }; Mock Stop-GameMode { }
        Write-Json $tweaksFile @{ Cambios = @(@{ Id = 'widgets'; Nombre = 'Widgets'; Fecha = (Get-Date).ToString('o'); Valores = @(@{ Valor = 'a' }) }) }
        Write-Json $offFile @{ Programas = @(@{ Id = 'ag'; Nombre = 'Agente'; Fecha = (Get-Date).ToString('o'); Piezas = @(@{ Tipo = 'Tarea' }) }) }
        Save-Settings (& { $s = Get-Settings; $s.ModoJuego = $true; $s.ArranqueApagado = @(@{ Tipo = 'Registro'; Ruta = 'HKCU\x'; Valor = 'E'; Nombre = 'E'; Admin = $false; Fecha = (Get-Date).ToString('o') }); $s })
        @(Get-RestoreList).Count | Should -Be 4
        $r = @(Restore-Everything $null)
        @($r | Where-Object Ok).Count | Should -Be 3; @($r | Where-Object { -not $_.Ok })[0].Nombre | Should -Be 'Agente'; $script:on | Should -BeTrue
        (Get-Settings).ModoJuego | Should -BeFalse; @((Get-Settings).ArranqueApagado).Count | Should -Be 0
    }
    It 'lo que no pudo prender queda anotado' {
        Mock Set-StartupItem { throw 'no' }; Mock Stop-GameMode { }
        Save-Settings (& { $s = Get-Settings; $s.ArranqueApagado = @(@{ Tipo = 'Registro'; Ruta = 'HKCU\x'; Valor = 'E'; Nombre = 'E'; Admin = $false; Fecha = (Get-Date).ToString('o') }); $s })
        @(Restore-Everything $null)[0].Ok | Should -BeFalse; @((Get-Settings).ArranqueApagado).Count | Should -Be 1
    }
    It 'sin cambios, la lista está vacía' { @(Get-RestoreList).Count | Should -Be 0 }
}

Describe 'Todo junto' {
    BeforeEach { foreach ($file in [IO.Directory]::GetFiles($dataFolder)) { [IO.File]::Delete($file) } }
    It 'arma la revisión con los datos de esta PC, sin salir a internet' {
        Mock Get-InternetReport { throw 'no tenía que salir' }
        $rows = @(Get-Diagnosis); $ids = @($rows | ForEach-Object { $_.Id })
        foreach ($id in 'lenta', 'arranque', 'fps', 'internet', 'calor', 'cuelgues') { $ids | Should -Contain $id }
        foreach ($row in $rows) { $row.Estado | Should -BeIn 'Bien', 'Mirar', 'Mal', 'Info'; $row.Resultado | Should -Not -BeNullOrEmpty; $row.Detalle | Should -Not -BeNullOrEmpty; "$($row.Resultado) $($row.Detalle)" | Should -Not -Match '\$\(|@\{' }
        Should -Invoke Get-InternetReport -Times 0
    }
}

Describe 'Memoria y reposo antes y después' {
    BeforeEach {
        $day = (Get-Date).Date.AddDays(-20)
        $boot = { param($i, $used, $rest) @{ Fecha = $day.AddDays($i).ToString('o'); Segundos = 40; Usada = $used; Reposo = $rest; Programas = @() } }
        $change = @([pscustomobject]@{ Nombre = 'Widgets'; Fecha = $day.AddDays(4.5) })
    }
    It 'cuenta la memoria y el reposo que cambiaron' {
        Write-Json $bootFile @{ Arranques = @(foreach ($i in 1..8) { if ($i -le 4) { & $boot $i ([long]4GB) 9 } else { & $boot $i ([long]3GB) 3 } }) }
        $effect = Get-ChangeEffect $change
        $effect.Veredicto | Should -Be 'Igual'; $effect.Memoria.Veredicto | Should -Be 'Mejor'; $effect.Reposo.Veredicto | Should -Be 'Mejor'
        @(Format-EffectExtras $effect).Count | Should -Be 2; @(Format-EffectExtras $effect)[0] | Should -BeLike '*1?0 GB menos*'
    }
    It 'una diferencia chica no cuenta y sin esos datos no inventa' {
        Write-Json $bootFile @{ Arranques = @(foreach ($i in 1..8) { & $boot $i ([long]4GB + $i * 10MB) 3 }) }
        (Get-ChangeEffect $change).Memoria.Veredicto | Should -Be 'Igual'
        Write-Json $bootFile @{ Arranques = @(foreach ($i in 1..8) { @{ Fecha = $day.AddDays($i).ToString('o'); Segundos = 40; Programas = @() } }) }
        (Get-ChangeEffect $change).Memoria | Should -BeNullOrEmpty
    }
}

Describe 'Historia del calor' {
    BeforeEach { if ([IO.File]::Exists($heatFile)) { [IO.File]::Delete($heatFile) }; $now = Get-Date '2026-12-20 20:00' }
    It 'junta lo de un día en un solo renglón y descarta lo imposible' {
        Add-HeatSample 70 $now; Add-HeatSample 80 $now; Add-HeatSample 500 $now
        $days = @((Read-Json $heatFile @{}).Dias); $days.Count | Should -Be 1; [int]$days[0].Veces | Should -Be 2; [double]$days[0].Max | Should -Be 80
        Get-HeatReport $now | Should -BeNullOrEmpty -Because 'dos minutos de juego no alcanzan'
    }
    It 'avisa cuánto subió contra hace unos meses' {
        $make = { param($ago, $heat) @{ Dia = $now.AddDays(-$ago).ToString('yyyy-MM-dd'); Suma = 20 * $heat; Veces = 20; Max = $heat + 4 } }
        Write-Json $heatFile @{ Dias = @(foreach ($i in 100, 95, 90, 85, 80) { & $make $i 68 }) + @(foreach ($i in 5, 3, 1) { & $make $i 77 }) }
        $report = Get-HeatReport $now; $report.Subio | Should -Be 9; $report.Meses.Count | Should -BeGreaterThan 1; $report.Meses[0].Max | Should -Be 81
    }
    It 'con pocos meses no compara' {
        Write-Json $heatFile @{ Dias = @(foreach ($i in 9, 6, 3, 1) { @{ Dia = $now.AddDays(-$i).ToString('yyyy-MM-dd'); Suma = 1400; Veces = 20; Max = 75 } }) }
        $report = Get-HeatReport $now; $report.Subio | Should -BeNullOrEmpty; $report.Meses[0].Grados | Should -Be 70
    }
}

Describe 'Estado de la PC' {
    BeforeAll { function New-Row($id, $state) { [pscustomobject]@{ Id = $id; Nombre = $id; Estado = $state; Resultado = 'algo' } } }
    It 'sin problemas da 100' { $score = Get-PcScore @((New-Row 'video' 'Bien'), (New-Row 'fps' 'Info')) 100GB 200GB 20GB; $score.Puntaje | Should -Be 100; $score.Motivos.Count | Should -Be 0 }
    It 'resta más lo grave y lo pone primero' {
        $score = Get-PcScore @((New-Row 'video' 'Mirar'), (New-Row 'copias' 'Mirar'), (New-Row 'antivirus' 'Mal')) 100GB 200GB 20GB
        $score.Puntaje | Should -Be 65; $score.Motivos[0].Id | Should -Be 'antivirus'; $score.Motivos[-1].Id | Should -Be 'copias'
    }
    It 'el disco lleno resta y nunca baja de 5' {
        (Get-PcScore @() 5GB 200GB 20GB).Puntaje | Should -Be 85
        (Get-PcScore @(foreach ($i in 1..9) { New-Row "r$i" 'Mal' }) 5GB 200GB 20GB).Puntaje | Should -Be 5
    }
}
