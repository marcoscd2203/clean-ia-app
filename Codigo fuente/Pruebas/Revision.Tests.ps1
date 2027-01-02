# La revisión de la PC en C# contra la del motor (Pester 5, Windows PowerShell 5.1). No cambia Windows, no pide permisos y no sale a internet.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) { Add-Type -Path (& (Join-Path $source 'Fuentes.ps1')) -ReferencedAssemblies System.Windows.Forms, System.Drawing }
    foreach ($file in 'Motor', 'Aplicaciones', 'Optimizar', 'Asistente', 'Diagnostico', 'Herramientas', 'Cuidado', 'Utiles') { . (Join-Path $source "$file.ps1") }
    $dataFolder = Join-Path $TestDrive 'datos'; [void][IO.Directory]::CreateDirectory($dataFolder)
    $names = @{ settingsFile = 'ajustes'; tweaksFile = 'optimizar'; optimizerFile = 'optimizador'; loadFile = 'carga'; offFile = 'apagados'; learningFile = 'aprendizaje'; spikeFile = 'picos'; bootFile = 'arranques'; fpsFile = 'fps'; heatFile = 'calor'; buildFile = 'windows'; bundledFile = 'apps-windows'; copyFile = 'copias'; installFile = 'instalaciones'; savesFile = 'guardados'; gameLogFile = 'partidas'; gameFile = 'juego'; historyFile = 'historial' }
    foreach ($key in $names.Keys) { Set-Variable $key (Join-Path $dataFolder "$($names[$key]).json") }
    $logFile = Join-Path $dataFolder 'registro.log'; $errorFile = Join-Path $dataFolder 'errores.log'
    function Clear-Data { foreach ($file in [IO.Directory]::GetFiles($dataFolder)) { [IO.File]::Delete($file) } }
    function Get-Table($value) { $file = Join-Path $TestDrive 'tabla.json'; Write-Json $file @{ V = $value }; ([Data]::Read($file))['V'] }
    function New-ListOf([string]$type, $items) { $list = New-Object "Collections.Generic.List[$type]"; foreach ($item in $items) { $list.Add($item) }; , $list }
    function Compare-Both([string]$new, [string]$old, [string]$why = '') { ($new -replace '\s+', ' ').Trim() | Should -Be ($old -replace '\s+', ' ').Trim() -Because $why }
}

Describe 'Momentos lentos y calor' {
    BeforeEach { Clear-Data }
    It 'anota, junta y resume igual que el motor' {
        $t = (Get-Date).AddHours(-6); $make = { param($seconds, $kind, $name, $value, $front = $false) $one = New-Object SlowWatch+Spike; $one.When = $t.AddSeconds($seconds); $one.Kind = $kind; $one.Name = $name; $one.Path = ''; $one.Value = $value; $one.Front = $front; $one }
        $some = @((& $make 0 'Procesador' 'uno' 91), (& $make 10 'Procesador' 'UNO' 97), (& $make 20 'Disco' '' 100), (& $make 30 'Procesador' 'juego' 99 $true), (& $make 60 'Memoria' 'juego' 95 $true), (& $make 900 'Procesador' 'uno' 90), (& $make 170 'Disco' '' 99), (& $make -1814400 'Disco' 'viejo' 99))
        Add-Spikes $some; $old = @(Get-Spikes); $top = Get-SpikeSummary $old; $first = @((Read-Json $spikeFile @{}).Picos).Count; [IO.File]::Delete($spikeFile)
        [SlowBook]::Add($dataFolder, [SlowWatch+Spike[]]$some); $new = [SlowBook]::Read($dataFolder, 7); @((Read-Json $spikeFile @{}).Picos).Count | Should -Be $first
        $show = { param($r) $r | ForEach-Object { "$($_[0].ToString('o')) $($_[1..5] -join '|')" } }
        @(& $show @($new | ForEach-Object { , @($_.From, $_.Seconds, $_.Kind, $_.Process, $_.Name, $_.Value) })) | Should -Be @(& $show @($old | ForEach-Object { , @($_.Desde, $_.Segundos, $_.Que, $_.Proceso, $_.Nombre, $_.Valor) }))
        $best = [SlowBook]::Top($new); "$($best.Kind) $($best.Name) $($best.Times) $($best.Seconds)" | Should -Be "$($top.Que) $($top.Nombre) $($top.Veces) $($top.Segundos)"; [SlowBook]::Top((New-ListOf 'SlowMoment' @())) | Should -BeNullOrEmpty
    }
    It 'al culpable lo llama por su nombre, también en lo ya anotado, y dice qué hacer' {
        $make = { param($ago, $kind, $name, $path) $one = New-Object SlowWatch+Spike; $one.When = (Get-Date).AddMinutes(-$ago); $one.Kind = $kind; $one.Name = $name; $one.Path = $path; $one.Value = 99; $one }
        [SlowBook]::Add($dataFolder, [SlowWatch+Spike[]]@((& $make 50 'Disco' 'svchost' 'servicio:Windows Update'), (& $make 30 'Disco' 'mi-programa' 'C:\no\existe.exe'), (& $make 10 'Procesador' 'MsMpEng' ''))); ([SlowBook]::Read($dataFolder, 7) | ForEach-Object Name) -join '|' | Should -Be 'Antivirus de Windows|mi-programa|Windows · Windows Update'
        $saved = { param($name) @{ Desde = (Get-Date).AddHours(-2).ToString('o'); Hasta = (Get-Date).AddHours(-1).ToString('o'); Que = 'Disco'; Proceso = $name; Nombre = $name; Valor = 99 } }; Write-Json $spikeFile @{ Picos = @((& $saved 'qemu-system-x86_64-headless')) }
        $top = [SlowBook]::Top([SlowBook]::Read($dataFolder, 7)); $top.Name | Should -Be 'Emulador de Android'; [Programs]::Tip($top.Process) | Should -BeLike '*cerralo.'; [Programs]::Tip('mi-programa') | Should -Be ''; [Programs]::Clear('Mi título', 'svchost') | Should -Be 'Mi título'
    }
    It 'un arranque anotado dos veces no cuenta doble a cada programa' {
        $row = { param($name, $cpu) @{ Proceso = $name; Nombre = $name; Cpu = $cpu; Leido = 1; A = 1 } }; Write-Json $bootFile @{ Arranques = @(@{ Fecha = (Get-Date).ToString('o'); Segundos = 30; Programas = @((& $row 'uno' 5), (& $row 'UNO' 7), (& $row 'dos' 2)) }) }
        $made = [BootBook]::Report($dataFolder); ($made.Programs | ForEach-Object { "$($_.Process)=$($_.Cpu)" }) -join ' ' | Should -Be 'UNO=7 dos=2'
    }
    It 'la historia del calor da lo mismo' {
        $now = Get-Date '2026-12-20 20:00'; foreach ($heat in 70, 80.5, 500) { Add-HeatSample $heat $now }; $old = [IO.File]::ReadAllText($heatFile); [IO.File]::Delete($heatFile); foreach ($heat in 70, 80.5, 500) { [HeatBook]::Add($dataFolder, $heat, $now) }
        (Read-Json $heatFile @{}).Dias[0].Suma | Should -Be 150.5; [HeatBook]::Report($dataFolder, $now) | Should -BeNullOrEmpty
        $make = { param($ago, $heat) @{ Dia = $now.AddDays(-$ago).ToString('yyyy-MM-dd'); Suma = 20 * $heat; Veces = 20; Max = $heat + 4 } }
        foreach ($case in @(@(100, 95, 90, 85, 80), @(5, 3, 1), 77), @(@(100, 95), @(5, 3, 1), 77), @(@(), @(9, 6, 3), 70)) {
            Write-Json $heatFile @{ Dias = @(foreach ($i in $case[0]) { & $make $i 68 }) + @(foreach ($i in $case[1]) { & $make $i $case[2] }) }; $r = Get-HeatReport $now; $n = [HeatBook]::Report($dataFolder, $now)
            "$($n.Rise)|$($n.Since)" | Should -Be "$($r.Subio)|$($r.Desde)"; @($n.Months | ForEach-Object { "$($_.Month) $($_.Days) $($_.Degrees) $($_.Max)" }) | Should -Be @($r.Meses | ForEach-Object { "$($_.Mes) $($_.Dias) $($_.Grados) $($_.Max)" })
        }
    }
}

Describe 'Arranque y efecto de los cambios' {
    BeforeEach { Clear-Data }
    It 'el informe, los costos y el efecto son los del motor' {
        $day = [DateTime]'2026-03-01T09:00:00'
        foreach ($set in @(@(50, 90, 52, 38, 36, 20), @(2.5)), @(@(30, 31, 30, 45, 44, 46), @(2.5)), @(@(50, 51, 50, 48, 47, 48), @(2.5)), @(@(50, 50, 50, 30), @(2.5)), @(@(50, 30, 30, 30), @(0.5)), @(@(80, 80, 80, 50, 50, 50, 30, 30, 30), @(2.5, 5.5)), @(@(80, 80, 80, 60, 30, 30, 30), @(2.5, 3.5)), @(@(40, 40, 40, 40, 40, 40, 40, 40), @(3.5))) {
            $n = 0; $boots = @(foreach ($s in $set[0]) { $far = $n -gt 3; @{ Fecha = $day.AddDays($n++).ToString('o'); Segundos = $s; Usada = $(if ($far) { 3GB } else { 4GB }); Reposo = $(if ($far) { 3.5 } else { 9.0 }); Programas = @(@{ Nombre = 'Charla'; Proceso = 'Charla'; Cpu = 2.5 * $n; Leido = 1MB; A = 3 }, @{ Nombre = 'Poco'; Proceso = 'poco'; Cpu = 0.3; Leido = 5; A = 9 }) } }); Write-Json $bootFile @{ Arranques = $boots }
            $changes = @(foreach ($when in $set[1]) { [pscustomobject]@{ Nombre = "C$when"; Fecha = $day.AddDays($when) } }); $list = New-ListOf 'DatedChange' @($changes | ForEach-Object { $one = New-Object DatedChange; $one.Name = $_.Nombre; $one.Date = $_.Fecha; $one })
            $old = Get-ChangeEffect $changes; $new = [BootBook]::Effect($dataFolder, $list)
            "$($new.Verdict) $($new.Before) $($new.Now) $($new.Missing) $(@($new.Changes | ForEach-Object Name) -join ',') $($new.Memory.Verdict) $($new.Memory.Before) $($new.Rest.Verdict) $($new.Rest.Now)" | Should -Be "$($old.Veredicto) $($old.Antes) $($old.Ahora) $($old.Faltan) $(@($old.Cambios | ForEach-Object Nombre) -join ',') $($old.Memoria.Veredicto) $($old.Memoria.Antes) $($old.Reposo.Veredicto) $($old.Reposo.Ahora)"
            @([BootBook]::Extras($new)) | Should -Be @(Format-EffectExtras $old)
            $r = Get-StartupReport; $n2 = [BootBook]::Report($dataFolder); "$($n2.Date) $($n2.Seconds) $($n2.Count) $($n2.Before) $($n2.Now) $($n2.Programs[0].Name) $($n2.Programs[0].Cpu) $($n2.Programs[0].Read)" | Should -Be "$($r.Fecha) $($r.Segundos) $($r.Cantidad) $($r.Antes) $($r.Ahora) $($r.Programas[0].Nombre) $($r.Programas[0].Cpu) $($r.Programas[0].Leido)"
        }
        $item = New-Object StartupEntry; $item.Id = 'a'; $item.Name = 'Otra cosa'; $item.On = $true; $item.Program = 'C:\P\Update.exe'; $item.Command = '"C:\P\Update.exe" --processStart Charla.exe'
        $costs = Get-StartupCosts @([pscustomobject]@{ Id = 'a'; Nombre = 'Otra cosa'; Encendido = $true; Programa = 'C:\P\Update.exe'; Comando = '"C:\P\Update.exe" --processStart Charla.exe' }); $mine = [BootBook]::Costs($dataFolder, [StartupEntry[]]@($item)); $mine['a'] | Should -Be $costs['a']; $mine.Count | Should -Be 1
    }
    It 'lo que midió el guardián se guarda igual y una sola vez' {
        $first = "$((Get-Date '2026-05-01 08:00').Ticks)`t42`t3.5`t4294967296"; $rows = "a`t`t1.5`t100`t3", "b`t`t9.25`t200`t5"
        Add-BootRecord $first $rows; $old = (Read-Json $bootFile @{}).Arranques[0]; [IO.File]::Delete($bootFile); [BootBook]::Add($dataFolder, $first, [string[]]$rows); [BootBook]::Add($dataFolder, $first, [string[]]$rows); $all = @((Read-Json $bootFile @{}).Arranques); $all.Count | Should -Be 1
        foreach ($key in 'Fecha', 'Segundos', 'Reposo', 'Usada') { $all[0].$key | Should -Be $old.$key }; $all[0].Programas[0].Nombre | Should -Be $old.Programas[0].Nombre; $all[0].Programas[0].Cpu | Should -Be 9.25
        [BootBook]::Report((Join-Path $TestDrive 'nada')) | Should -BeNullOrEmpty
    }
}

Describe 'Puntaje, internet, video y cuelgues' {
    It 'el puntaje resta lo mismo' {
        $make = { param($id, $state) $row = New-Object Finding; $row.Id = $id; $row.Name = $id; $row.State = $state; $row.Result = 'algo'; $row }
        foreach ($case in @(@(), 100GB), @(@(@('video', 'Mirar'), @('copias', 'Mirar'), @('antivirus', 'Mal')), 100GB), @(@(, @('cuelgues', 'Mal')), 5GB), @(@(, @('fps', 'Info')), 18GB), @(@(1..9 | ForEach-Object { , @("r$_", 'Mal') }), 5GB)) {
            $new = [PcScore]::Of([Finding[]]@($case[0] | Where-Object { $_ } | ForEach-Object { & $make $_[0] $_[1] }), $case[1], 200GB, 10GB); $old = Get-PcScore @($case[0] | Where-Object { $_ } | ForEach-Object { [pscustomobject]@{ Id = $_[0]; Nombre = $_[0]; Estado = $_[1]; Resultado = 'algo' } }) $case[1] 200GB 10GB
            "$($new.Points) $($new.Text) $(@($new.Reasons | ForEach-Object { "$($_.Id)-$($_.Takes)-$($_.Result)-$($_.Page)" }) -join ',')" | Should -Be "$($old.Puntaje) $($old.Texto) $(@($old.Motivos | ForEach-Object { "$($_.Id)-$($_.Resta)-$($_.Resultado)-$($_.Pagina)" }) -join ',')"
        }
    }
    It 'el veredicto de internet, el consejo de DNS, los cortes y el uso' {
        foreach ($case in @(2, 0, 18, 0, 2, $true), @(60, 0, 18, 0, 2, $true), @(60, 0, 18, 0, 2, $false), @(2, 0, 18, 3, 2, $true), @(0, 15, 18, 0, 2, $true), @(2, 0, 180, 0, 2, $true), @(2, 0, 18, 0, 45, $true), @(2, 0, 0, 30, 0, $true)) {
            $near = New-Object NetProbe+Trip; $near.Sent = 15; $near.Lost = $case[1]; $near.Average = $case[0]; $far = New-Object NetProbe+Trip; $far.Sent = 30; $far.Lost = $case[3]; $far.Average = $case[2]; $far.Jitter = $case[4]
            $new = New-Object NetReport; $new.Connected = $true; $new.Wifi = $case[5]; $new.Near = $near; $new.Far = $far; $new.Cuts.Add((New-Object NetCut)); $old = Get-InternetVerdict ([pscustomobject]@{ Conectado = $true; Wifi = $case[5]; Modem = $near; Afuera = $far; Cortes = @(1) }); $new.Verdict() -join '|' | Should -Be "$($old.Estado)|$($old.Texto)"
        }
        (New-Object NetReport).Verdict()[0] | Should -Be 'Mal'
        foreach ($ms in @(25, 15), @(60, 15), @(-1, 15), @(20, -1)) { $list = New-ListOf 'DnsServer' @(foreach ($i in 0, 1) { $one = New-Object DnsServer; $one.Name = 'El tuyo', 'Cloudflare' | Select-Object -Index $i; $one.Address = "1.1.1.$i"; $one.Own = $i -eq 0; $one.Ms = $ms[$i]; $one }); [NetReport]::AdviceOf($list) | Should -Be "$(Get-DnsAdvice @($list | ForEach-Object { [pscustomobject]@{ Nombre = $_.Name; Servidor = $_.Address; Propio = $_.Own; Ms = $_.Ms } }))" }
        $t = (Get-Date).Date; $events = @(@(10, $false, 'Casa'), @(11, $true, 'casa'), @(100, $false, 'Casa'), @(105, $true, 'Casa'), @(200, $false, 'Casa'), @(400, $true, 'Casa'), @(500, $false, 'Casa'), @(501, $true, 'Otra'))
        $old = @(Select-NetworkCuts @($events | ForEach-Object { [pscustomobject]@{ Hora = $t.AddMinutes($_[0]); Vuelve = $_[1]; Red = $_[2] } }) @($t.AddMinutes(99))); $new = [NetReport]::Select((New-ListOf 'NetEvent' @($events | ForEach-Object { $one = New-Object NetEvent; $one.When = $t.AddMinutes($_[0]); $one.Back = $_[1]; $one.Net = $_[2]; $one })), (New-ListOf 'DateTime' @($t.AddMinutes(99))))
        @($new | ForEach-Object { "$($_.When) $($_.Seconds)" }) | Should -Be @($old | ForEach-Object { "$($_.Hora) $($_.Segundos)" })
        $use = @(@('\device\x\uno\chrome.exe', '', 5MB, 1MB), @('\device\x\dos\Chrome.exe', '', 5MB, 0), @('', '', 3MB, 0), @('Tienda_abc!App', '', 2MB, 0), @('\a\poco.exe', '', 5, 5), @('System', '', 9MB, 0), @('x', 'Con nombre', 4MB, 0)); $list = New-Object 'Collections.Generic.List[string[]]'; foreach ($row in $use) { $list.Add([string[]]$row) }
        @([NetReport]::Join($list) | ForEach-Object { "$($_.Name) $($_.Down) $($_.Up) $($_.Total)" }) | Should -Be @(Join-NetworkUse @($use | ForEach-Object { @{ Id = $_[0]; Nombre = $_[1]; Baja = $_[2]; Sube = $_[3] } }) | ForEach-Object { "$($_.Nombre) $($_.Baja) $($_.Sube) $($_.Total)" })
    }
    It 'lo que Windows cuenta de la conexión y de los cortes de esta PC' {
        @([NetReport]::ReadCuts(7) | ForEach-Object { "$($_.When) $($_.Seconds) $($_.Net)" }) | Should -Be @(Get-NetworkCuts 7 | ForEach-Object { "$($_.Hora) $($_.Segundos) $($_.Red)" })
        $old = @(try { Get-NetworkUse } catch { }); $new = @(try { [NetReport]::ReadUse(24) } catch { if ($old.Count) { throw } }); if ($old.Count) { $new.Count | Should -BeGreaterThan 0; $new[0].Name | Should -Be $old[0].Nombre }
    }
    It 'las placas y los cuelgues, de mentira y de verdad' {
        $cards = @(@('GeForce', 'PCI\VEN_10DE&DEV_1', 30), @('Radeon', 'PCI\VEN_1002&DEV_1', 500), @('Microsoft Basic Display Adapter', 'PCI\VEN_8086&DEV_1', 5), @('Virtual', 'ROOT\X', 900)); $pair = [Collections.Generic.KeyValuePair`2].MakeGenericType([string[]], [Nullable[DateTime]]); $list = [Activator]::CreateInstance([Collections.Generic.List`1].MakeGenericType($pair))
        foreach ($card in $cards) { $list.Add([Activator]::CreateInstance($pair, [object[]]@([string[]]($card[0], $card[1], '1.0'), (Get-Date).AddDays(-$card[2])))) }
        $show = { param($r) @($r | ForEach-Object { "$($_.Name)$($_.Nombre) $($_.Maker)$($_.Marca) $($_.Version) $($_.Days)$($_.Dias) $($_.Basic)$($_.Basico) $($_.Old)$($_.Viejo) $($_.Page)$($_.Pagina)" }) }
        & $show ([VideoCard]::From($list)) | Should -Be (& $show @(Get-VideoCards @($cards | ForEach-Object { [pscustomobject]@{ Name = $_[0]; PNPDeviceID = $_[1]; DriverDate = (Get-Date).AddDays(-$_[2]); DriverVersion = '1.0' } }))); & $show ([VideoCard]::Read()) | Should -Be (& $show @(Get-VideoCards))
        $t = Get-Date; $wer = 'Microsoft-Windows-WER-SystemErrorReporting'; $power = 'Microsoft-Windows-Kernel-Power'
        $events = @(@($wer, 0, @('0x00000116 (0xffff, 0x0)', 'x')), @($power, -1, @('278', '0')), @($power, -600, @('0')), @($power, -900, @('209')), @('Display', -5, @()), @('Application Error', -7, @('juego.exe', '1', 'x', 'nvwgf2umx.dll')), @('Application Error', -8, @('Juego.exe', '1', 'x', 'nvwgf2umx.dll')), @('Application Error', -9, @('otro.exe', '1', 'x', 'ntdll.dll')), @('Application Hang', -3, @('lento.exe')), @($wer, -3000, @('0xC000021A')), @($wer, -5000, @('0x00000999')))
        $notes = New-ListOf 'Journal+Note' @($events | ForEach-Object { $one = New-Object Journal+Note; $one.Source = $_[0]; $one.When = $t.AddMinutes($_[1]); foreach ($x in $_[2]) { $one.Data.Add($x) }; $one })
        $new = @([CrashBook]::Report($notes) | ForEach-Object { "$($_.Kind)|$($_.When)|$($_.Name)|$($_.Times)|$($_.Text)" }); $old = @(Get-CrashReport @($events | ForEach-Object { [pscustomobject]@{ Origen = $_[0]; Hora = $t.AddMinutes($_[1]); Datos = $_[2] } }) | ForEach-Object { "$($_.Tipo)|$($_.Hora)|$($_.Nombre)|$($_.Veces)|$($_.Texto)" }); $new | Should -Be $old
        foreach ($code in $stopCodes.Keys) { [CrashBook]::Reason([long]$code -band 0xFFFFFFFFL) | Should -Be (Get-StopReason ([long]$code -band 0xFFFFFFFFL)) }
        @([CrashBook]::Report($null) | ForEach-Object { "$($_.Kind)|$($_.When)|$($_.Name)|$($_.Times)" }) | Should -Be @(Get-CrashReport | ForEach-Object { "$($_.Tipo)|$($_.Hora)|$($_.Nombre)|$($_.Veces)" })
    }
    It 'la batería' {
        $page = { param($inside) "<?xml version=`"1.0`"?><BatteryReport xmlns=`"http://schemas.microsoft.com/battery/2012`"><Batteries>$inside</Batteries></BatteryReport>" }
        foreach ($full in 33000, 51000) { $text = & $page "<Battery><DesignCapacity>50000</DesignCapacity><FullChargeCapacity>$full</FullChargeCapacity><CycleCount>410</CycleCount></Battery>"; $new = [BatteryReport]::Of($text); $old = Get-BatteryReport $text; "$($new.Health) $($new.Cycles)" | Should -Be "$($old.Salud) $($old.Ciclos)" }; [BatteryReport]::Of((& $page '')) | Should -BeNullOrEmpty
    }
}

Describe 'FPS e historial de juegos' {
    BeforeEach { Clear-Data }
    It 'las notas, los intentos y el resultado' {
        $path = 'C:\Games\steamapps\common\Juego Uno\uno.exe'; $check = { foreach ($s in @{ ModoJuego = $true; MedirFps = $true }, @{ ModoJuego = $false; MedirFps = $true }, @{ ModoJuego = $true; MedirFps = $false }) { foreach ($asks in $true, $false) { $new = [FpsBook]::Note('Juego Uno', [FpsBook]::Read($dataFolder), (Get-Table $s), $asks); $old = Get-FpsNote 'Juego Uno' (Read-Json $fpsFile @{}) $s $asks; "$($new.Measured) $($new.Without) $($new.With) $($new.Gain) $($new.Text)" | Should -Be "$($old.Medido) $($old.Sin) $($old.Con) $($old.Gana) $($old.Texto)" } } }
        & $check; [FpsBook]::Try($dataFolder, 'Juego Uno'); [FpsBook]::Miss($dataFolder, 'Juego Uno', 'Saliste del juego.') | Should -Be 1; & $check; [FpsBook]::Try($dataFolder, 'Juego Uno'); [FpsBook]::Try($dataFolder, 'Juego Uno'); [FpsBook]::Miss($dataFolder, 'Juego Uno', 'Saliste.') | Should -Be 3; & $check; [FpsBook]::Due($dataFolder, 'Juego Uno', (Get-Table @{ MedirFps = $true })) | Should -BeFalse
        $t0 = New-Object DateTime(2026, 1, 1, 0, 0, 0, ([DateTimeKind]::Utc)); $frames = @(); $parts = New-Object 'Collections.Generic.List[Collections.Generic.KeyValuePair[bool,DateTime[]]]'
        foreach ($i in 0..3) { $from = $t0.AddSeconds(30 * $i); $fps = if ($i % 2) { 90 } else { 60 }; for ($k = 0; $k -lt $fps * 10; $k++) { $frames += $from.AddTicks([long](1e7 * $k / $fps)) }; $parts.Add((New-Object 'Collections.Generic.KeyValuePair[bool,DateTime[]]' ([bool]($i % 2)), ([DateTime[]]($from, $from.AddSeconds(10))))) }
        $made = [FpsBook]::Save($dataFolder, 'Juego Uno', [DateTime[]]$frames, $parts); "$($made.Without) $($made.With)" | Should -Be '60 90'; & $check; (Read-Json $fpsFile @{}).Motivos.Count | Should -Be 0; [FpsBook]::Say($made) | Should -Be (Format-FpsResult @(Get-FpsTests)[0])
        foreach ($pair in @(100, 101), @(100, 90)) { $one = New-Object FpsTest; $one.Name = 'J'; $one.Without = $pair[0]; $one.With = $pair[1]; $one.LowWithout = 60; $one.LowWith = 61; [FpsBook]::Say($one) | Should -Be (Format-FpsResult @{ Nombre = 'J'; Sin = $pair[0]; Con = $pair[1]; SinBajo = 60; ConBajo = 61 }) }
        [FpsBook]::Save($dataFolder, 'J', [DateTime[]]@($t0), $parts) | Should -BeNullOrEmpty
    }
    It 'el historial y la tendencia de cada juego' {
        $play = { param($fps, $heat) $n = 0; @(foreach ($f in $fps) { @{ Fecha = (Get-Date '2026-04-01').AddDays($n).ToString('o'); Minutos = 30; Fps = $f; Bajo = [int]($f / 2); Grados = $heat[$n % $heat.Count]; Max = 80 }; $n++ }) }
        Write-Json $gameLogFile @{ 'c:\j\uno\' = @{ Nombre = 'Uno'; Minutos = 300; Ultima = '2026-04-09T10:00:00'; Ruta = 'C:\J\Uno\uno.exe'; Partidas = (& $play @(100, 101, 99, 100, 70, 71, 69) @(60)) }; 'c:\j\dos\' = @{ Nombre = 'Dos'; Minutos = 5; Ultima = '2026-04-10T10:00:00'; Ruta = 'C:\J\Dos\dos.exe'; Partidas = (& $play @(50, 50, 50, 80, 80, 80) @(60)) }
            'c:\j\tres\' = @{ Nombre = 'Tres'; Minutos = 5; Ultima = '2026-04-08T10:00:00'; Partidas = (& $play @(60, 60, 60, 60, 60, 60) @(60, 60, 60, 70, 70, 70)) }; 'c:\j\cuatro\' = @{ Nombre = 'Cuatro'; Minutos = 5; Ultima = '2026-04-07T10:00:00'; Partidas = @() }; 'c:\nav\' = @{ Nombre = 'Navegador'; Minutos = 5; Ultima = '2026-04-07T10:00:00'; Ruta = 'C:\nav\chrome.exe'; Partidas = @() } }
        $new = @([GameHistory]::Read($dataFolder) | ForEach-Object { "$($_.Name) $($_.Folder) $($_.Minutes) $($_.Sessions) $($_.Last) $($_.Fps) $($_.Low) $($_.Degrees) $($_.Trend.Verdict) $($_.Trend.Change) $($_.Trend.Rise) $($_.Text) $($_.Mode.Text)" }); $old = @(Get-GameHistory | ForEach-Object { "$($_.Nombre) $($_.Carpeta) $($_.Minutos) $($_.Partidas) $($_.Ultima) $($_.Fps) $($_.Bajo) $($_.Grados) $($_.Tendencia.Veredicto) $($_.Tendencia.Cambio) $($_.Tendencia.Subio) $($_.Texto) $($_.Modo.Texto)" }); $new | Should -Be $old; $new.Count | Should -Be 4
    }
}

Describe 'Piezas de la PC' {
    It 'reconoce las mismas placas y procesadores' {
        foreach ($text in 'NVIDIA GeForce RTX 3060 Ti', 'NVIDIA GeForce RTX 4070 Ti SUPER', 'GeForce GTX 1650 Laptop GPU', 'GTX 960M', 'AMD Radeon(TM) RX 6700 XT', 'Radeon RX Vega 8', 'AMD Radeon R9 290X', 'Intel(R) Arc(TM) A750 Graphics', 'Intel(R) UHD Graphics 630', 'Intel(R) HD Graphics 520', 'Intel(R) Iris(R) Xe Graphics', 'AMD Radeon(TM) Graphics', 'AMD Radeon 780M', 'GTX 1060 6GB / RX 580 8GB', 'nada') {
            @([Power]::Cards($text) | ForEach-Object { "$($_.Name) $($_.Points)" }) | Should -Be @(Find-Cards $text | ForEach-Object { "$($_.Clave) $($_.Puntos)" }) -Because $text }
        foreach ($text in 'Intel(R) Core(TM) i5-9400F CPU @ 2.90GHz', 'Intel Core i7-1260P', '11th Gen Intel(R) Core(TM) i5-1135G7', 'i3-540', 'Intel(R) Core(TM) i7-8550U', 'AMD Ryzen 5 5600X 6-Core', 'AMD Ryzen 7 PRO 4750U', 'Ryzen Threadripper 3970X', 'AMD FX-8350', 'Intel(R) Core(TM) Ultra 7 265K', 'Core 2 Duo E8400', 'Intel Core i5-13600K or AMD Ryzen 7 7800X3D') { @([Power]::Processors($text) | ForEach-Object { "$($_.Name) $($_.Points)" }) | Should -Be @(Find-Processors $text | ForEach-Object { "$($_.Nombre) $($_.Puntos)" }) -Because $text }
        $new = [Hardware]::Read(); $old = Get-Hardware; "$($new.Processor) $($new.ProcessorPoints) $($new.Card) $($new.CardPoints) $($new.Ram) $($new.Modules) $($new.Slots) $($new.Windows)" | Should -Be "$($old.Procesador) $($old.PuntosProcesador) $($old.Placa) $($old.PuntosPlaca) $($old.Ram) $($old.Modulos) $($old.Ranuras) $($old.Windows)"
    }
    It 'aconseja lo mismo en cada caso' {
        $base = @{ Procesador = 'Ejemplo P'; PuntosProcesador = 9000; Placa = 'Ejemplo G'; PuntosPlaca = 9000; Ram = 16; Modulos = 2; Ranuras = 4; Memoria = 50; PicosMemoria = 0; PicosProcesador = 0; Disco = 'SSD'; DiscoLibre = 40; Portatil = $false; Juega = $true; Fps = 0; Juego = '' }
        foreach ($change in @{}, @{ Disco = 'Disco rígido'; Ram = 8 }, @{ DiscoLibre = 5; Ram = 4; Modulos = 1; Ranuras = 2 }, @{ PicosMemoria = 900; PicosProcesador = 4000 }, @{ Juega = $false; Memoria = 95 }, @{ Fps = 90; Juego = 'J' }, @{ Fps = 30; Juego = 'J' }, @{ PuntosPlaca = 3000; Portatil = $true; PuntosProcesador = 2000 }, @{ PuntosPlaca = 15000; PuntosProcesador = 0; Disco = '' }) {
            $f = $base.Clone(); foreach ($key in $change.Keys) { $f[$key] = $change[$key] }; $n = New-Object UpgradeFacts; $n.Pc.Processor = $f.Procesador; $n.Pc.ProcessorPoints = $f.PuntosProcesador; $n.Pc.Card = $f.Placa; $n.Pc.CardPoints = $f.PuntosPlaca; $n.Pc.Ram = $f.Ram; $n.Pc.Modules = $f.Modulos; $n.Pc.Slots = $f.Ranuras; $n.Memory = $f.Memoria; $n.MemorySeconds = $f.PicosMemoria; $n.ProcessorSeconds = $f.PicosProcesador; $n.Disk = $f.Disco; $n.DiskFree = $f.DiscoLibre; $n.Portable = $f.Portatil; $n.Plays = $f.Juega; $n.Fps = $f.Fps; $n.Game = $f.Juego
            @([Upgrade]::Advice($n) | ForEach-Object { "$($_.Part)|$($_.State)|$($_.What)|$($_.Why)" }) | Should -Be @(Get-UpgradeAdvice $f | ForEach-Object { "$($_.Pieza)|$($_.Estado)|$($_.Que)|$($_.Porque)" })
        }
    }
    It 'los dispositivos con problemas' {
        $some = @(@('Placa', 'PCI\VEN_10DE&DEV_1', 43), @('Red', 'PCI\VEN_10EC&DEV_8168', 28), @('', 'USB\VID_1234', 10), @('Apagado', 'x', 22), @('Virtual', 'ROOT\X', 31), @('Raro', 'x', 77), @('Usb', 'USB\VID_0BDA&PID_1', 1)); foreach ($maker in 'Gigabyte Technology Co., Ltd.', 'HP', 'Nadie') {
            $new = [BadDevice]::From((New-ListOf 'BadDevice' @($some | ForEach-Object { $one = New-Object BadDevice; $one.Name = $_[0]; $one.Id = $_[1]; $one.Code = $_[2]; $one })), $maker); @($new | ForEach-Object { "$($_.Name)|$($_.Id)|$($_.Code)|$($_.Reason)|$($_.Virtual)|$($_.Maker)|$($_.Page)" }) | Should -Be @(Get-DeviceProblems @($some | ForEach-Object { [pscustomobject]@{ Name = $_[0]; DeviceID = $_[1]; ConfigManagerErrorCode = $_[2] } }) $maker | ForEach-Object { "$($_.Nombre)|$($_.Id)|$($_.Codigo)|$($_.Motivo)|$($_.Virtual)|$($_.Marca)|$($_.Pagina)" }) }
    }
}

Describe 'Copia de carpetas, instalaciones y extensiones' {
    BeforeEach { Clear-Data }
    It 'copia solo lo que falta, no borra nada de la copia y anota la fecha' {
        $from = Join-Path $TestDrive 'mis cosas'; $root = Join-Path $TestDrive 'disco'; [void][IO.Directory]::CreateDirectory("$from\sub"); [void][IO.Directory]::CreateDirectory($root); [IO.File]::WriteAllText("$from\a.txt", 'uno'); [IO.File]::WriteAllText("$from\sub\b.txt", 'dos')
        $plan = New-Object FolderCopy $dataFolder; $plan.Ready | Should -BeFalse; { $plan.Run($null, $null) } | Should -Throw '*Elegí primero*'; $plan.Folders.Add($from); $drive = New-Object CopyDrive; $drive.Unit = "$root\"; $drive.Serial = 'ABC'; $drive.Free = 10GB
        $done = $plan.Run($null, $drive); $done[0].Why | Should -Be ''; $done[0].Files | Should -Be 2; $to = [FolderCopy]::Target($from, "$root\"); $to | Should -Be (Get-CopyTarget $from "$root\"); [IO.File]::ReadAllText("$to\sub\b.txt") | Should -Be 'dos'; [FolderCopy]::Say($done) | Should -BeLike 'Copié 2 archivos*'
        $again = New-Object FolderCopy $dataFolder; $again.Serial | Should -Be 'ABC'; $again.Days | Should -Be 0; $again.Late | Should -BeFalse; (Get-CopyPlan).Serie | Should -Be 'ABC'; (Get-CopyPlan).Cada | Should -Be 7
        [IO.File]::Delete("$from\a.txt"); $done = $again.Run($null, $drive); $done[0].Files | Should -Be 0; [IO.File]::Exists("$to\a.txt") | Should -BeTrue; [FolderCopy]::Say($done) | Should -Be 'La copia ya estaba al día.'
        $drive.Free = 1MB; [IO.File]::WriteAllText("$from\c.txt", 'x'); { $again.Run($null, $drive) } | Should -Throw '*no hay lugar*'
        $again.Last = (Get-Date).AddDays(-9); $again.Late | Should -BeTrue; $again.Remind() | Should -Be 9; $again.Remind() | Should -BeNullOrEmpty
    }
    It 'rechaza las mismas carpetas y ve los mismos discos' {
        foreach ($path in 'C:\', 'C:\Windows\System32', 'D:\no\existe', '', $TestDrive, 'relativa') { foreach ($root in '', 'C:\', 'Q:\') { [FolderCopy]::Block($path, $root) | Should -Be "$(Get-CopyBlock $path $root)" -Because "$path $root" } }
        @([CopyDrive]::All() | ForEach-Object { "$($_.Unit) $($_.Name) $($_.Serial) $($_.SameDisk)" }) | Should -Be @(Get-CopyDrives | ForEach-Object { "$($_.Unidad) $($_.Nombre) $($_.Serie) $($_.MismoDisco)" })
    }
    It 'anota qué apareció con cada instalación, igual que el motor' {
        $scan = { param($places, $programs, $gap = $false) $one = New-Object InstallWatch+Scan; $one.Places = $places; $one.Programs = $programs; $one.Gap = $gap; $one }; $now = Get-Date '2026-06-01 10:00'
        $steps = @(@((& $scan @('C:\a') @("k1`tViejo")), 0), @((& $scan @('C:\a', 'C:\b') @("k1`tViejo")), 5), @((& $scan @('C:\a', 'C:\b', 'C:\b\c') @("k1`tViejo", "k2`tNuevo")), 10), @((& $scan @('C:\a', 'C:\b', 'C:\b\c', 'C:\d') @("k1`tViejo", "k2`tNuevo")), 15), @((& $scan @('C:\a', 'C:\e') @("k1`tViejo", "k2`tNuevo", "k3`tTres", "k4`tCuatro", "k5`tMicrosoft Visual C++ Redistributable")), 18), @((& $scan @('C:\a') @("k1`tViejo", "k3`tTres")), 200), @((& $scan @('C:\a') @("k1`tViejo", "k3`tTres")), 200000))
        $show = { $s = Read-Json $installFile @{}; "$(@($s.Notas.Keys | Sort-Object | ForEach-Object { $x = $s.Notas[$_]; "$_=$($x.Nombre),$($x.Fecha),$(@($x.Lugares) -join '+'),$($x.Varios),$($x.Fuera)" }) -join ';') R:$(@($s.Recientes.Keys | Sort-Object) -join ',')" }
        $old = @(foreach ($step in $steps) { Update-InstallWatch $step[0] $now.AddMinutes($step[1]); & $show }); $notes = @(Get-InstallNotes | ForEach-Object { "$($_.Id) $($_.Lugares -join '+') $($_.Varios) $($_.Quitado)" }); [IO.File]::Delete($installFile)
        $new = @(foreach ($step in $steps) { [InstallBook]::Update($dataFolder, $step[0], $now.AddMinutes($step[1])); & $show }); $new | Should -Be $old; @([InstallBook]::Notes($dataFolder) | ForEach-Object { "$($_.Id) $($_.Places -join '+') $($_.Several) $($_.Gone)" }) | Should -Be $notes
        [InstallBook]::Skip -join ',' | Should -Be ($watchSkip -join ','); [InstallBook]::Roots() -join ',' | Should -Be ((Get-WatchRoots) -join ',')
    }
    It 'lee las extensiones igual, las de mentira y las de esta PC' {
        $local = Join-Path $TestDrive 'local'; $roaming = Join-Path $TestDrive 'roaming'; $id = 'a' * 32; $id2 = 'b' * 32; $data = "$local\Google\Chrome\User Data\Default"
        foreach ($one in @($id, '1.10.0_0'), @($id, '1.9.0_0'), @($id2, '2.0_0'), @(('c' * 32), '1.0_0')) { [void][IO.Directory]::CreateDirectory("$data\Extensions\$($one[0])\$($one[1])") }
        [void][IO.Directory]::CreateDirectory("$data\Extensions\$id\1.10.0_0\_locales\es"); [IO.File]::WriteAllText("$data\Extensions\$id\1.10.0_0\_locales\es\messages.json", '{"appName":{"message":"Bloqueador ñ"}}')
        [IO.File]::WriteAllText("$data\Extensions\$id\1.10.0_0\manifest.json", '{"name":"__MSG_appname__","version":"1.10.0","default_locale":"es","permissions":["cookies","history"],"host_permissions":["<all_urls>"]}'); [IO.File]::WriteAllText("$data\Extensions\$id2\2.0_0\manifest.json", '{"name":"Simple","version":"2.0","permissions":["storage"]}')
        [IO.File]::WriteAllText("$data\Secure Preferences", "{`"extensions`":{`"settings`":{`"$id`":{`"location`":1,`"state`":1},`"$id2`":{`"location`":1,`"disable_reasons`":[1]}}}}")
        [void][IO.Directory]::CreateDirectory("$roaming\Mozilla\Firefox\Profiles\x.default"); [IO.File]::WriteAllText("$roaming\Mozilla\Firefox\Profiles\x.default\extensions.json", '{"addons":[{"type":"extension","location":"app-profile","active":true,"version":"3","defaultLocale":{"name":"Zorro"},"userPermissions":{"permissions":["tabs","downloads"],"origins":["https://*/*"]}},{"type":"theme","location":"app-profile"}]}')
        $show = { param($r) @($r | ForEach-Object { "$($_.Browser)$($_.Navegador)|$($_.Name)$($_.Nombre)|$($_.Version)|$($_.On)$($_.Activa)|$($_.Wide)$($_.Amplia)|$($_.Can)$($_.Puede)|$($_.Who)$($_.Perfil)" }) }
        $new = & $show ([Extension]::All($local, $roaming)); $new | Should -Be (& $show @(Get-BrowserExtensions $local $roaming)); $new.Count | Should -Be 3; $new[0] | Should -BeLike '*Bloqueador ñ*'
        (& $show ([Extension]::All([NullString]::Value, [NullString]::Value))) -join "`n" | Should -Be ((& $show @(Get-BrowserExtensions)) -join "`n")
    }
}

Describe 'Lo que Windows cambió, volver todo y el informe' {
    BeforeEach { Clear-Data }
    It 'distingue lo que cambiaste vos de lo que cambió Windows' {
        $value = @{ Tipo = 'Registro'; Ruta = 'HKCU\Software\NitroSweepPruebas\NoExiste'; Valor = 'x'; Clase = 'DWord'; Despues = '1'; Existia = $false; Antes = '' }
        Write-Json $tweaksFile @{ Cambios = @(@{ Id = 'widgets'; Nombre = 'Widgets'; Fecha = (Get-Date).ToString('o'); Valores = @($value) }) }
        $kept = (New-Object Tweaker $dataFolder).Kept((New-Object Tweaker $dataFolder).Changes()[0].Values[0]); $kept | Should -Be ([bool](Test-TweakKept @(Get-TweakChanges)[0].Valores[0]))
        [WindowsDrift]::Build() | Should -Be (Get-WindowsBuild); [WindowsDrift]::Watch($dataFolder, '1.1') | Should -Be 0; $first = Read-Json $buildFile @{}; $first.Compilacion | Should -Be '1.1'; @($first.Distintos) | Should -Be $(if ($kept) { @() } else { @('widgets') }); [WindowsDrift]::Watch($dataFolder, '1.1') | Should -Be 0
        Write-Json $buildFile @{ Compilacion = '1.0'; Distintos = @() }; $new = [WindowsDrift]::Watch($dataFolder, '1.1'); $mine = Read-Json $buildFile @{}; Write-Json $buildFile @{ Compilacion = '1.0'; Distintos = @() }; $old = Watch-WindowsUpdate '1.1'; $new | Should -Be ([int]$old.Cuantos); @($mine.Pendientes) -join ',' | Should -Be (@((Read-Json $buildFile @{}).Pendientes) -join ',')
        @([WindowsDrift]::Read($dataFolder).Tweaks | ForEach-Object Id) -join ',' | Should -Be (@((Get-WindowsDrift).Ajustes | ForEach-Object { $_.Id }) -join ','); [WindowsDrift]::Clear($dataFolder); @((Read-Json $buildFile @{}).Pendientes | Where-Object { $_ }).Count | Should -Be 0
    }
    It 'la lista para volver todo es la misma, y apaga primero lo automático' {
        Write-Json $settingsFile @{ ModoJuego = $true; OptimizarSolo = $true; ArranqueApagado = @(@{ Tipo = 'Registro'; Ruta = 'HKCU\x'; Valor = 'E'; Nombre = 'Ejemplo'; Admin = $false; Fecha = (Get-Date).ToString('o') }) }; Write-Json $offFile @{ Programas = @(@{ Id = 'ag'; Nombre = 'Agente'; Fecha = (Get-Date).ToString('o'); Piezas = @(@{ Tipo = 'Tarea' }) }) }
        @([Restorer]::Find($dataFolder) | ForEach-Object { "$($_.Kind)|$($_.Id)|$($_.Name)" }) | Should -Be @(Get-RestoreList | ForEach-Object { "$($_.Tipo)|$($_.Id)|$($_.Nombre)" })
        [IO.File]::Delete($offFile); $script:stops = 0; $r = [Restorer]::Run($dataFolder, [Action] { $script:stops++ }, $null); $script:stops | Should -Be 1; @($r | Where-Object { -not $_.Why } | ForEach-Object Name) | Should -Be 'OptimizarSolo', 'ModoJuego'; ($r | Where-Object Name -eq 'Ejemplo').Why | Should -Not -BeNullOrEmpty -Because 'esa clave no está permitida'
        (Get-Settings).ModoJuego | Should -BeFalse; @((Get-Settings).ArranqueApagado).Count | Should -Be 1
    }
    It 'los valores de fábrica son los del motor' {
        $new = [Options]::Read($dataFolder); $old = Get-Settings; foreach ($key in $old.Keys) { if ($key -eq 'CarpetasVigiladas') { continue }; (@($new[$key]) -join '|') | Should -Be (@($old[$key]) -join '|') -Because $key }
        [Options]::Put($dataFolder, 'DiasSinUso', 45); [Options]::Read($dataFolder)['DiasSinUso'] | Should -Be 45; (Get-Settings).DiasSinUso | Should -Be 45
    }
    It 'el informe es igual y no lleva datos de la persona' {
        $rows = @(@('video', 'Mirar'), @('copias', 'Mirar'), @('cuelgues', 'Mal'), @('fps', 'Info'), @('calor', 'Bien')); $finds = New-ListOf 'Finding' @($rows | ForEach-Object { $one = New-Object Finding; $one.Id = $_[0]; $one.Name = "N $($_[0])"; $one.State = $_[1]; $one.Result = "R $env:USERNAME en $env:USERPROFILE\x"; $one.Detail = "D $env:COMPUTERNAME"; $one })
        [ErrorBook]::Write($dataFolder, 'prueba', (New-Object InvalidOperationException "Falló en $env:USERPROFILE\a"), '1.0'); [ErrorBook]::Write($dataFolder, 'prueba', (New-Object InvalidOperationException "Falló en $env:USERPROFILE\a"), '1.0'); @(Get-ErrorLog).Count | Should -Be 1; @(Get-ErrorLog)[0] | Should -BeLike '*1.0 | prueba | InvalidOperationException: Falló en %USERPROFILE%\a*'
        $new = [ErrorBook]::Report($dataFolder, '9.9', $finds, [Hardware]::Read()); $old = Get-HelpReport '9.9' @($finds | ForEach-Object { [pscustomobject]@{ Id = $_.Id; Nombre = $_.Name; Estado = $_.State; Resultado = $_.Result; Detalle = $_.Detail } }); $new | Should -Be $old; $new | Should -Not -Match ([regex]::Escape($env:USERNAME) + '\b')
    }
}

Describe 'La revisión entera' {
    BeforeAll {
        Clear-Data; $n = 0; Write-Json $bootFile @{ Arranques = @(foreach ($s in 80, 82, 81, 40, 41, 42) { @{ Fecha = (Get-Date).AddDays(-10 + $n++).ToString('o'); Segundos = $s; Programas = @(@{ Nombre = 'Charla'; Proceso = 'charla'; Cpu = 3.5; Leido = 5MB; A = 2 }) } }) }
        Write-Json $settingsFile @{ ArranqueApagado = @(@{ Tipo = 'Registro'; Ruta = 'HKCU\x'; Valor = 'E'; Nombre = 'Ejemplo'; Admin = $false; Fecha = (Get-Date).AddDays(-7.5).ToString('o') }) }; Write-Json $spikeFile @{ Picos = @(@{ Desde = (Get-Date).AddHours(-3).ToString('o'); Hasta = (Get-Date).AddHours(-2.9).ToString('o'); Que = 'Disco'; Proceso = 'uno'; Nombre = 'Uno'; Valor = 99 }) }
        Write-Json $copyFile @{ Carpetas = @('C:\no'); Unidad = 'Q:\'; Serie = 'ZZZ'; Cada = 7; Ultima = (Get-Date).AddDays(-20).ToString('o') }; Write-Json $savesFile @{ Unidad = 'Q:\'; Lugares = @(@{ Nombre = 'J'; Ruta = 'C:\j' }); Ultima = (Get-Date).AddDays(-3).ToString('o') }
        $faults = New-Object 'Collections.Generic.List[string]'; $script:every = [Checkup]::Run($dataFolder, $null, [Action[Exception]] { param($e) $faults.Add("$e") })
        # Lo que se sumó después de la mudanza a C# no está en el motor viejo.
        $script:rows = @($every | Where-Object { $_.Id -notin 'suspension', 'cambios', 'conflictos' })
        $script:old = @(Get-Diagnosis $null) + @(Get-ToolDiagnosis) + @(Get-CareDiagnosis) + @(Get-ExtraDiagnosis)
    }
    It 'da los mismos renglones en esta PC, sin fallas' { $faults -join "`n" | Should -Be ''; @($rows | ForEach-Object Id) | Should -Be @($old | ForEach-Object { $_.Id }) }
    It 'con el mismo estado, resultado, detalle y botón' {
        foreach ($row in $rows) { $same = @($old | Where-Object { $_.Id -eq $row.Id })[0]; $clean = { param($t) if ($row.Id -in 'calor', 'mejorar') { $t -replace '\d+', 'n' } else { $t } }; & $clean "$($row.Name)|$($row.State)|$($row.Result)|$($row.Detail)|$($row.Button)" | Should -Be (& $clean "$($same.Nombre)|$($same.Estado)|$($same.Resultado)|$($same.Detalle)|$($same.Boton)") }
    }
}
