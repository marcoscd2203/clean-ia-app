# Arranque escalonado, copia de controladores, límite de subida y resumen de lo que hizo sola (Pester 5, Windows PowerShell 5.1).
# No abre programas ni cambia la red: todo va en una carpeta propia y con una entrada de arranque de mentira, que se quita al terminar.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) { Add-Type -Path (& (Join-Path $source 'Fuentes.ps1')) -ReferencedAssemblies System.Windows.Forms, System.Drawing }
    $dataFolder = Join-Path $TestDrive 'datos'; $run = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'; $approved = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'; $mark = 'NitroSweepPrueba'
    foreach ($key in $run, $approved) { if (-not (Test-Path $key)) { [void](New-Item $key -Force) } }
    function Clear-Mark { foreach ($place in $run, $approved) { foreach ($n in 1..3) { Remove-ItemProperty -Path $place -Name "$mark$n" -ErrorAction SilentlyContinue } } }
    function New-Entry([int]$n, [bool]$on = $true) {
        $file = Join-Path $TestDrive "programa$n.exe"; [IO.File]::WriteAllText($file, 'x'); Set-ItemProperty -Path $run -Name "$mark$n" -Value "`"$file`" --oculto"
        $one = New-Object StartupEntry; $one.Id = "p$n"; $one.Kind = 'Registro'; $one.Path = 'HKCU\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'; $one.Value = "$mark$n"; $one.Name = "Programa $n"; $one.Command = "`"$file`" --oculto"; $one.Program = $file; $one.On = $on; $one
    }
    # Un reloj de mentira: esperar no lleva tiempo.
    function New-Hands([datetime]$now, [int]$load = 5) {
        $script:clock = $now; $script:opened = New-Object 'Collections.Generic.List[string]'; $script:load = $load; $script:busyUntil = [datetime]::MinValue; $made = New-Object 'Paced+Hands'
        $made.Now = [Func[datetime]] { $script:clock }; $made.Wait = [Action[int]] { param($s) $script:clock = $script:clock.AddSeconds($s) }; $made.Load = [Func[int]] { $script:load }; $made.Busy = [Func[bool]] { $script:clock -lt $script:busyUntil }
        $made.Running = [Func[string, bool]] { param($file) $false }; $made.Launch = [Action[string, string]] { param($file, $with) $script:opened.Add("$([IO.Path]::GetFileName($file)) $with @$([int]($script:clock - $script:logon).TotalSeconds)") }; $made
    }
    $never = [Func[bool]] { $false }
}
AfterAll { Clear-Mark }

Describe 'Arranque escalonado' {
    BeforeEach { Clear-Mark; if ([IO.Directory]::Exists($dataFolder)) { [IO.Directory]::Delete($dataFolder, $true) }; [void][IO.Directory]::CreateDirectory($dataFolder); $script:logon = (Get-Date).AddSeconds(-10) }
    It 'lo apaga en Windows, lo anota y al volver atrás queda como estaba' {
        $one = New-Entry 1; [Paced]::Delay($dataFolder, $one) | Should -BeNullOrEmpty; ((Get-ItemProperty $approved)."${mark}1"[0] -band 1) | Should -Be 1; [Paced]::Read($dataFolder).Count | Should -Be 1; [Paced]::Read($dataFolder)[0].Name | Should -Be 'Programa 1'
        [Paced]::Release($dataFolder).Count | Should -Be 0; ((Get-ItemProperty $approved)."${mark}1"[0] -band 1) | Should -Be 0; [Paced]::Read($dataFolder).Count | Should -Be 0
    }
    It 'apagarlo o encenderlo desde la lista lo saca de los que se abren después' {
        foreach ($on in $true, $false) { $one = New-Entry 1; [void][Paced]::Delay($dataFolder, $one); $list = New-Object 'Collections.Generic.List[StartupEntry]'; $list.Add($one); [void][Startup]::Switch($dataFolder, $list, $on); [Paced]::Read($dataFolder).Count | Should -Be 0 }
    }
    It 'los abre de a uno, con sus opciones, después del primer minuto' {
        foreach ($n in 1, 2) { [void][Paced]::Delay($dataFolder, (New-Entry $n)) }; $hands = New-Hands (Get-Date); [Paced]::Run($dataFolder, $never, $script:logon, $hands) -join '|' | Should -Be 'Programa 1|Programa 2'
        $script:opened[0] | Should -BeLike 'programa1.exe --oculto @*'; $at = @($script:opened | ForEach-Object { [int]($_ -split '@')[1] }); $at[0] | Should -BeGreaterOrEqual 60; $at[0] | Should -BeLessThan 75; ($at[1] - $at[0]) | Should -BeGreaterOrEqual 6
        [Deeds]::Read($dataFolder, 30, (Get-Date).AddMinutes(1))[0].Detail | Should -Be 'Programa 1, Programa 2'
    }
    It 'si la PC no se calma, igual los abre antes de los cuatro minutos y algo' {
        [void][Paced]::Delay($dataFolder, (New-Entry 1)); [Paced]::Run($dataFolder, $never, $script:logon, (New-Hands (Get-Date) 95)).Count | Should -Be 1; $at = [int]($script:opened[0] -split '@')[1]; $at | Should -BeGreaterOrEqual 240; $at | Should -BeLessThan 250
    }
    It 'con algo en pantalla completa espera' {
        [void][Paced]::Delay($dataFolder, (New-Entry 1)); $hands = New-Hands (Get-Date); $script:busyUntil = (Get-Date).AddMinutes(10); [void][Paced]::Run($dataFolder, $never, $script:logon, $hands); [int]($script:opened[0] -split '@')[1] | Should -BeGreaterOrEqual 600
    }
    It 'una sola vez por sesión, y quien releva sigue con los que faltan' {
        foreach ($n in 1, 2, 3) { [void][Paced]::Delay($dataFolder, (New-Entry $n)) }; $hands = New-Hands (Get-Date); [void][Paced]::Run($dataFolder, [Func[bool]] { $script:opened.Count -ge 1 }, $script:logon, $hands); $script:opened.Count | Should -Be 1
        $hands = New-Hands (Get-Date).AddMinutes(50); [Paced]::Run($dataFolder, $never, $script:logon, $hands) -join '|' | Should -Be 'Programa 2|Programa 3'; $hands = New-Hands (Get-Date); [Paced]::Run($dataFolder, $never, $script:logon, $hands).Count | Should -Be 0
    }
    It 'abierta a mano horas después no abre nada' { [void][Paced]::Delay($dataFolder, (New-Entry 1)); $script:logon = (Get-Date).AddHours(-3); [Paced]::Run($dataFolder, $never, $script:logon, (New-Hands (Get-Date))).Count | Should -Be 0 }
    It 'saltea lo desinstalado y lo que Windows ya abre' {
        foreach ($n in 1, 2, 3) { [void][Paced]::Delay($dataFolder, (New-Entry $n)) }; Remove-ItemProperty $run "${mark}1"; Set-ItemProperty $approved "${mark}2" ([byte[]](2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)); [Paced]::Run($dataFolder, $never, $script:logon, (New-Hands (Get-Date))) -join '|' | Should -Be 'Programa 3'
    }
    It 'no ofrece lo de Windows, la seguridad ni lo apagado' { $one = New-Entry 1; [Paced]::Can($one) | Should -BeTrue; $one.Careful = $true; [Paced]::Can($one) | Should -BeFalse; $one.Careful = $false; $one.On = $false; [Paced]::Can($one) | Should -BeFalse }
    It 'sabe cuándo entraste a Windows' { $at = [Paced]::Logon(); if ($at -ne [datetime]::MinValue) { $at | Should -BeLessThan (Get-Date); $at | Should -BeGreaterThan (Get-Date).AddDays(-60) } }
}

Describe 'Escalonar solo' {
    BeforeEach {
        Clear-Mark; if ([IO.Directory]::Exists($dataFolder)) { [IO.Directory]::Delete($dataFolder, $true) }; [void][IO.Directory]::CreateDirectory($dataFolder)
        # Cada encendido: nombre del proceso -> segundos de procesador, o segundos y MB leídos.
        function Set-Boots([object[]]$boots) { $n = 0; $all = @(foreach ($boot in $boots) { $n++; @{ Fecha = (Get-Date '2027-01-01').AddDays($n).ToString('o'); Segundos = 40; Programas = @(foreach ($name in $boot.Keys) { $v = @($boot[$name]); @{ Proceso = $name; Nombre = $name; Cpu = $v[0]; Leido = [long](($v[1] + 0) * 1MB); A = 5 } }) } }); [IO.File]::WriteAllText("$dataFolder\arranques.json", (ConvertTo-Json @{ Arranques = $all } -Depth 6)) }
        function New-List { $made = New-Object 'Collections.Generic.List[StartupEntry]'; foreach ($one in $args) { $made.Add($one) }; , $made }
        function Get-Picked($items, [string[]]$refused = @(), [int]$room = 6, [bool]$slow = $false) { @([AutoPace]::Judge($items, [BootBook]::All($dataFolder), $slow, $refused, $room) | ForEach-Object { $_.Entry.Name }) -join ',' }
        function Named([int]$n, [string]$name) { $one = New-Entry $n; $one.Name = $name; $one.Program = "C:\P\$name.exe"; $one.Command = ''; $one }
    }
    It 'elige los pesados, del más al menos, con sus ayudantes' { Set-Boots @{ grande = 12; steam = 1.5; steamwebhelper = 4; chico = 1 }, @{ grande = 14; steam = 1.5; steamwebhelper = 4; chico = 1 }; Get-Picked (New-List (Named 1 'steam') (Named 2 'chico') (Named 3 'grande')) | Should -Be 'grande,steam'; Get-Picked (New-List (Named 1 'steam') (Named 3 'grande')) @() 1 | Should -Be 'grande' }
    It 'con un solo encendido no decide, y un día raro no alcanza' { Set-Boots @(@{ uno = 20 }); Get-Picked (New-List (Named 1 'uno')) | Should -Be ''; Set-Boots @{ uno = 20 }, @{ otro = 1 }, @{ uno = 1 }; Get-Picked (New-List (Named 1 'uno')) | Should -Be '' }
    It 'uno recién instalado cuenta desde que aparece' { Set-Boots @{ otro = 1 }, @{ otro = 1 }, @{ otro = 1 }, @{ uno = 9 }, @{ uno = 9 }; Get-Picked (New-List (Named 1 'uno')) | Should -Be 'uno' }
    It 'lo que usás mucho tiene que pesar el doble' { Set-Boots @{ uno = 4 }, @{ uno = 4 }; $one = Named 1 'uno'; Get-Picked (New-List $one) | Should -Be 'uno'; $one.Level = 'Mucho'; Get-Picked (New-List $one) | Should -Be '' }
    It 'en un disco rígido, leer mucho también frena' { Set-Boots @{ uno = @(1, 200) }, @{ uno = @(1, 200) }; Get-Picked (New-List (Named 1 'uno')) | Should -Be ''; Get-Picked (New-List (Named 1 'uno')) @() 6 $true | Should -Be 'uno' }
    It 'nunca lo que hace falta desde el principio: <_>' -ForEach 'MSIAfterburner', 'Tailscale', 'AnyDesk', 'KeePass', 'PowerToys', 'ComfyUI', 'KizunaImageForge', 'Logitech G HUB', 'AMD Software', 'Intel Graphics' { [AutoPace]::IsNeeded((Named 1 $_)) | Should -BeTrue }
    It 'no confunde a los demás: <_>' -ForEach 'Steam', 'Discord', 'Spotify', 'Claude', 'OneDrive', 'Free Download Manager', 'Epic Games Launcher' { [AutoPace]::IsNeeded((Named 1 $_)) | Should -BeFalse }
    It 'ni los de Windows, los apagados ni los que sacaste' { Set-Boots @{ uno = 9 }, @{ uno = 9 }; $one = Named 1 'uno'; Get-Picked (New-List $one) @($one.Mark) | Should -Be ''; $one.Careful = $true; Get-Picked (New-List $one) | Should -Be ''; $one.Careful = $false; $one.On = $false; Get-Picked (New-List $one) | Should -Be '' }
    It 'los pasa, los ordena de liviano a pesado después de los tuyos, y no vuelve a mirar hasta el próximo encendido' {
        Set-Boots @{ programa1 = 9; programa2 = 5 }, @{ programa1 = 9; programa2 = 5 }; [void][Paced]::Delay($dataFolder, (New-Entry 3)); [AutoPace]::Due($dataFolder) | Should -BeTrue
        $made = [AutoPace]::Run($dataFolder, (New-List (New-Entry 1) (New-Entry 2)), $false, $true); $made.Added.Count | Should -Be 2; @([Paced]::Read($dataFolder) | ForEach-Object Name) -join ',' | Should -Be 'Programa 3,Programa 2,Programa 1'; [AutoPace]::Due($dataFolder) | Should -BeFalse
        ((Get-ItemProperty $approved)."${mark}1"[0] -band 1) | Should -Be 1; ([Deeds]::Read($dataFolder, 30, (Get-Date).AddMinutes(1)) | Where-Object What -like '*frenaban*').Times | Should -Be 1
    }
    It 'sin permiso a la vista no toca los de todos los usuarios' { Set-Boots @{ programa1 = 9 }, @{ programa1 = 9 }; $one = New-Entry 1; $one.Admin = $true; $made = [AutoPace]::Run($dataFolder, (New-List $one), $false, $true); "$($made.Added.Count) $($made.Waiting)" | Should -Be '0 1'; [Paced]::Read($dataFolder).Count | Should -Be 0 }
    It 'el que sacás vos no vuelve; si lo elegís de nuevo, sí' {
        Set-Boots @{ programa1 = 9 }, @{ programa1 = 9 }; $one = New-Entry 1; $list = New-List $one; [void][AutoPace]::Run($dataFolder, $list, $false, $false); [void][Startup]::Switch($dataFolder, $list, $true)
        [AutoPace]::Run($dataFolder, $list, $false, $false).Added.Count | Should -Be 0; [Paced]::Read($dataFolder).Count | Should -Be 0; [AutoPace]::Placed($dataFolder).Count | Should -Be 0; [AutoPace]::Forget($dataFolder, $one.Mark); [AutoPace]::Run($dataFolder, $list, $false, $false).Added.Count | Should -Be 1
    }
    It 'si se vuelve a encender por su cuenta, lo pasa otra vez' {
        Set-Boots @{ programa1 = 9 }, @{ programa1 = 9 }; $one = New-Entry 1; $list = New-List $one; [void][AutoPace]::Run($dataFolder, $list, $false, $false); Remove-ItemProperty $approved "${mark}1"; [void][AutoPace]::Run($dataFolder, $list, $false, $false)
        ((Get-ItemProperty $approved)."${mark}1"[0] -band 1) | Should -Be 1; [Paced]::Read($dataFolder).Count | Should -Be 1; [AutoPace]::Placed($dataFolder).Count | Should -Be 1
    }
    It 'apagar el piloto automático no cuenta como rechazo' { Set-Boots @{ programa1 = 9 }, @{ programa1 = 9 }; $list = New-List (New-Entry 1); [void][AutoPace]::Run($dataFolder, $list, $false, $false); [void][Paced]::Release($dataFolder); [AutoPace]::Placed($dataFolder).Count | Should -Be 0; [AutoPace]::Run($dataFolder, $list, $false, $false).Added.Count | Should -Be 1 }
    It 'el límite cambia con la PC' { foreach ($case in @(15, 5), @(40, 3), @(90, 2)) { Set-Boots @{ uno = 1 }, @{ uno = 1 }; $boots = [BootBook]::All($dataFolder); foreach ($one in $boots) { $one['Segundos'] = $case[0] }; [AutoPace]::Limit($boots, $false, $false) | Should -Be $case[1]; [AutoPace]::Limit($boots, $false, $true) | Should -Be (2 * $case[1]) }; [AutoPace]::Limit($boots, $true, $false) | Should -Be 2 }
    It 'si abrís uno vos antes de su turno, aprende; a la tercera vuelve a Windows' {
        Set-Boots @{ programa1 = 9 }, @{ programa1 = 9 }; $one = New-Entry 1; $list = New-List $one; [void][AutoPace]::Run($dataFolder, $list, $false, $false); $one.On = $false
        foreach ($n in 1..3) { $script:logon = (Get-Date).AddSeconds(-10 * $n); $hands = New-Hands (Get-Date); $hands.Running = [Func[string, bool]] { param($file) $true }; [Paced]::Run($dataFolder, $never, $script:logon, $hands).Count | Should -Be 0; $made = [AutoPace]::Run($dataFolder, $list, $false, $false); $made.Returned.Count | Should -Be ([int]($n -eq 3)) }
        ((Get-ItemProperty $approved)."${mark}1"[0] -band 1) | Should -Be 0; [Paced]::Read($dataFolder).Count | Should -Be 0; [AutoPace]::Run($dataFolder, $list, $false, $false).Added.Count | Should -Be 0; [AutoPace]::Explain($dataFolder, $list, $false)[0] | Should -BeLike '*lo abrís enseguida*'
    }
    It 'compara con los encendidos de antes' { $make = { param($old, $new) $all = New-Object 'Collections.Generic.List[hashtable]'; $at = Get-Date '2027-01-10'; $d = -9; foreach ($s in $old) { $all.Add(@{ Fecha = $at.AddDays($d++).ToString('o'); Segundos = $s }) }; $d = 1; foreach ($s in $new) { $all.Add(@{ Fecha = $at.AddDays($d++).ToString('o'); Segundos = $s }) }; , $all }; $at = Get-Date '2027-01-10'
        [AutoPace]::Helped((& $make @(40, 42, 41) @(30, 31, 29, 30)), $at) | Should -BeTrue; [AutoPace]::Helped((& $make @(40, 42, 41) @(41, 44, 41, 43)), $at) | Should -BeFalse; [AutoPace]::Helped((& $make @(40, 42, 41) @(30, 31, 29)), $at) | Should -BeNullOrEmpty; [AutoPace]::Helped((& $make @(40, 42) @(30, 31, 29, 30)), $at) | Should -BeNullOrEmpty }
    It 'en una PC rápida abre el primero antes, nunca antes de los 30 segundos' {
        Set-Boots @{ programa1 = 9 }, @{ programa1 = 9 }, @{ programa1 = 9 }; $text = [IO.File]::ReadAllText("$dataFolder\arranques.json") -replace '"Segundos":\s*40', '"Segundos": 22'; [IO.File]::WriteAllText("$dataFolder\arranques.json", $text); [void][AutoPace]::Run($dataFolder, (New-List (New-Entry 1)), $false, $false)
        [Paced]::FirstOf($dataFolder) | Should -Be 37; [void][Paced]::Run($dataFolder, $never, $script:logon, (New-Hands (Get-Date))); $at = [int]($script:opened[0] -split '@')[1]; $at | Should -BeGreaterOrEqual 37; $at | Should -BeLessThan 50; [Paced]::SetFirst($dataFolder, 5); [Paced]::FirstOf($dataFolder) | Should -Be 30
    }
    It 'explica cada uno' { Set-Boots @{ grande = 12; chico = 1 }, @{ grande = 12; chico = 1 }; $rows = [AutoPace]::Explain($dataFolder, (New-List (Named 1 'chico') (Named 2 'grande') (Named 3 'Tailscale')), $false); $rows[0] | Should -BeLike 'grande: 12 s, frena*'; $rows[1] | Should -BeLike 'chico: 1 s, es liviano'; $rows[2] | Should -BeLike 'Tailscale: hace falta*' }
}

Describe 'La limpieza se corta y se retoma' {
    BeforeEach {
        if ([IO.Directory]::Exists($dataFolder)) { [IO.Directory]::Delete($dataFolder, $true) }; [void][IO.Directory]::CreateDirectory($dataFolder); $script:now = Get-Date '2027-01-01 10:00'; $script:playing = $false; $script:away = 600; $script:others = 5
        function New-Watch([bool]$low = $false) { $w = New-Object CleanWatch $low; $w.Now = [Func[datetime]] { $script:now }; $w.Busy = [Func[bool]] { $script:playing }; $w.Idle = [Func[int]] { $script:away }; $w.Others = [Func[int]] { $script:others }; $w.Wait = [Action[int]] { param($s) $script:now = $script:now.AddSeconds($s) }; $w }
        function Step($w, [int]$times = 1) { $go = $true; foreach ($i in 1..$times) { $script:now = $script:now.AddSeconds(1); $go = $w.Go() }; $go }
    }
    It 'un juego la corta enseguida, y no sigue aunque termine' { $w = New-Watch; Step $w | Should -BeTrue; $script:playing = $true; Step $w | Should -BeFalse; $w.Why | Should -Be 'juego'; $script:playing = $false; Step $w | Should -BeFalse }
    It 'un programa pesado la corta si dura; un pico suelto no' { $w = New-Watch; $script:others = 80; Step $w 3 | Should -BeTrue; $script:others = 5; Step $w | Should -BeTrue; $script:others = 80; Step $w 5 | Should -BeFalse; $w.Why | Should -Be 'pesado' }
    It 'con el disco casi lleno solo la corta un juego' { $w = New-Watch $true; $script:others = 90; Step $w 9 | Should -BeTrue; $script:playing = $true; Step $w | Should -BeFalse }
    It 'si volviste a la compu, también para' { $w = New-Watch; [void](Step $w); $script:away = 2; Step $w | Should -BeFalse; $w.Why | Should -Be 'volviste' }
    It 'no retoma con la PC cargada' { $script:others = 80; $w = New-Watch; $w.Calm() | Should -BeFalse; $w.Why | Should -Be 'pesado'; $script:others = 5; (New-Watch).Calm() | Should -BeTrue }
    It 'retoma a los diez minutos con la PC libre, y espera más si la vuelven a cortar' {
        $now = Get-Date; $due = { param($why, $cuts, $minutes, $idle) [AutoClean]::PendingDue(@{ Cortada = $why; Cortes = $cuts; PendientesFecha = $now.AddMinutes(-$minutes).ToString('o'); Pendientes = @('x') }, $idle, $now) }
        & $due 'juego' 1 11 400 | Should -BeTrue; & $due 'pesado' 1 11 400 | Should -BeTrue; & $due 'juego' 1 8 400 | Should -BeFalse; & $due 'juego' 1 11 100 | Should -BeFalse; & $due 'juego' 2 11 400 | Should -BeFalse; & $due 'juego' 9 61 400 | Should -BeTrue; & $due 'volviste' 0 11 400 | Should -BeFalse; & $due 'volviste' 0 181 400 | Should -BeTrue
    }
    # Con un juego «abierto» no llega a tocar ninguna caché de esta PC.
    It 'si al retomar estás jugando, guarda todo lo que falta y espera más' {
        [IO.File]::WriteAllText("$dataFolder\limpiador.json", (ConvertTo-Json @{ Pendientes = @('una', 'otra'); PendientesFecha = (Get-Date).AddHours(-5).ToString('o'); Cortada = 'juego'; Cortes = 1; Resto = $true })); $was = [CleanWatch]::Playing; [CleanWatch]::Playing = [Func[bool]] { $true }
        try { $done = (New-Object AutoClean $dataFolder).RunPending($null) } finally { [CleanWatch]::Playing = $was }; "$($done.Cut) $($done.Pending) $($done.Caches) $($done.Bin)" | Should -Be 'juego 2 0 0'; $m = (New-Object AutoClean $dataFolder).Memory(); "$($m['Resto']) $($m['Cortes']) $(@($m['Pendientes']).Count)" | Should -Be 'True 2 2'
    }
    It 'una caché grande se corta a la mitad' {
        $place = Join-Path $TestDrive 'grande'; [void][IO.Directory]::CreateDirectory($place); foreach ($n in 1..20) { [IO.File]::WriteAllText("$place\$n.tmp", 'x') }; $script:asked = 0
        try { [FileTools]::Go = [Func[bool]] { $script:asked++; $script:asked -le 7 }; [FileTools]::DeleteFiles($place, 0).Files | Should -Be 7 } finally { [FileTools]::Go = $null }; [IO.Directory]::GetFiles($place).Count | Should -Be 13; [FileTools]::DeleteFiles($place, 0).Files | Should -Be 13
    }
    It 'mirar si hay que parar casi no gasta' { $w = New-Object CleanWatch $false; $clock = [Diagnostics.Stopwatch]::StartNew(); foreach ($i in 1..2000) { [void]$w.Go() }; $clock.ElapsedMilliseconds | Should -BeLessThan 1000 }
}

Describe 'Qué conviene activar' {
    BeforeAll { function Get-Advice([hashtable]$with) { $f = New-Object UseFacts; $f.Pilot = $true; $f.Clean = $true; $f.Ram = 16; foreach ($k in $with.Keys) { $f.$k = $with[$k] }; @([Advisor]::Judge($f) | ForEach-Object Id) -join ',' } }
    BeforeEach { if ([IO.Directory]::Exists($dataFolder)) { [IO.Directory]::Delete($dataFolder, $true) }; [void][IO.Directory]::CreateDirectory($dataFolder) }
    It 'sin motivo no aconseja nada' { Get-Advice @{} | Should -Be '' }
    It 'según el uso' {
        Get-Advice @{ Games = 5; GamesEver = 5 } | Should -Be 'juegos'; Get-Advice @{ Games = 5; GameMode = $true } | Should -Be ''; Get-Advice @{ GameMode = $true } | Should -Be 'sin-juegos'; Get-Advice @{ MemoryMoments = 1 } | Should -Be ''; Get-Advice @{ MemoryMoments = 1; Ram = 8 } | Should -Be 'dormir'
        Get-Advice @{ MemoryMoments = 7; Sleep = $true } | Should -Be 'cerrar'; Get-Advice @{ LoadMoments = 6 } | Should -Be 'optimizar'; Get-Advice @{ DiskFree = 8; Clean = $false } | Should -Be 'limpiar'; Get-Advice @{ Heavies = [Collections.Generic.List[string]]@('A'); BootSeconds = 35 } | Should -Be 'escalonar'; Get-Advice @{ Heavies = [Collections.Generic.List[string]]@('A'); BootSeconds = 12 } | Should -Be ''
    }
    It 'mira cada tres días, enchufada y sin usar' { $now = Get-Date; [Advisor]::Due($dataFolder, 400, $false, $now) | Should -BeTrue; [Advisor]::Due($dataFolder, 100, $false, $now) | Should -BeFalse; [Advisor]::Due($dataFolder, 400, $true, $now) | Should -BeFalse; [Advisor]::Seen($dataFolder, $now); [Advisor]::Due($dataFolder, 400, $false, $now.AddDays(2)) | Should -BeFalse; [Advisor]::Due($dataFolder, 400, $false, $now.AddDays(4)) | Should -BeTrue }
    It 'no insiste' {
        $now = Get-Date; $a = New-Object Advice; $a.Id = 'dormir'; $b = New-Object Advice; $b.Id = 'juegos'; [Advisor]::Tell($dataFolder, $a, $now) | Should -BeTrue; [Advisor]::Tell($dataFolder, $b, $now.AddDays(5)) | Should -BeFalse; [Advisor]::Tell($dataFolder, $a, $now.AddDays(40)) | Should -BeFalse; [Advisor]::Tell($dataFolder, $b, $now.AddDays(41)) | Should -BeTrue
        $list = New-Object 'Collections.Generic.List[Advice]'; $list.Add($a); [Advisor]::Later($dataFolder, 'dormir', $now); [Advisor]::Pending($dataFolder, $list, $now.AddDays(10)).Count | Should -Be 0; [Advisor]::Pending($dataFolder, $list, $now.AddDays(95)).Count | Should -Be 1
    }
    It 'lee los datos anotados, en una PC nueva también' { $f = [Advisor]::Look($dataFolder, (Get-Date)); "$($f.Games) $($f.MemoryMoments) $($f.BootSeconds)" | Should -Be '0 0 0'; $f.Ram | Should -BeGreaterThan 0 }
}

Describe 'El cartel de Juegos se guarda con «Entendido»' {
    BeforeAll { function New-Fixes { $list = New-Object 'Collections.Generic.List[FixRow]'; foreach ($one in $args) { $row = New-Object FixRow; $row.State, $row.Name = $one -split ':'; $list.Add($row) }; , $list } }
    It 'se ve hasta que lo guardás, y vuelve solo con algo nuevo' {
        $rows = New-Fixes 'Falta:Un juego' 'Arreglado:Modo Juego'; [FixRow]::News($null, $rows) | Should -BeTrue; $seen = [FixRow]::Seen($null, $rows); $seen | Should -Be 'Un juego'; [FixRow]::News($seen, $rows) | Should -BeFalse
        [FixRow]::News($seen, (New-Fixes 'Falta:Un juego' 'Arreglado:Modo Juego' 'Arreglado:Otra cosa')) | Should -BeFalse; $more = New-Fixes 'Falta:Un juego' 'Falta:Resizable BAR'; [FixRow]::News($seen, $more) | Should -BeTrue; [FixRow]::News([FixRow]::Seen($seen, $more), $rows) | Should -BeFalse
    }
    It 'sin nada pendiente también queda guardado' { $rows = New-Fixes 'Arreglado:Modo Juego'; $seen = [FixRow]::Seen($null, $rows); $seen.Count | Should -Be 0; [FixRow]::News($seen, $rows) | Should -BeFalse; [FixRow]::News($seen, (New-Object 'Collections.Generic.List[FixRow]')) | Should -BeFalse }
}

Describe 'Las métricas, con motor propio' {
    BeforeAll { function New-Frames([double[]]$gaps, [long]$end) { $q = New-Object 'Collections.Generic.Queue[long]'; $sum = ($gaps | Measure-Object -Sum).Sum; $at = $end - [long]($sum * 10000); $q.Enqueue($at); foreach ($g in $gaps) { $at += [long]($g * 10000); $q.Enqueue($at) }; , $q } }
    It 'cuenta <fps> FPS con menos de medio de error' -ForEach @(@{ fps = 30 }, @{ fps = 59.94 }, @{ fps = 60 }, @{ fps = 144 }, @{ fps = 240 }) { $now = [DateTime]::UtcNow.ToFileTimeUtc(); [Math]::Abs([LiveFrames]::Rate((New-Frames (@(1000 / $fps) * [int](3 * $fps)) ($now - 3000000)), $now) - $fps) | Should -BeLessThan 0.5 }
    It 'un cambio se nota en un segundo' { $now = [DateTime]::UtcNow.ToFileTimeUtc(); [LiveFrames]::Rate((New-Frames (@(1000 / 120) * 240 + @(1000 / 40) * 40) $now), $now) | Should -BeLessThan 41 }
    It 'si el juego deja de dibujar no queda el número viejo, y uno muy lento también se cuenta' { $now = [DateTime]::UtcNow.ToFileTimeUtc(); [LiveFrames]::Rate((New-Frames (@(1000 / 60) * 120) ($now - 25000000)), $now) | Should -Be 0; [Math]::Abs([LiveFrames]::Rate((New-Frames (@(200) * 20) $now), $now) - 5) | Should -BeLessThan 0.2 }
}

Describe 'Qué está haciendo la PC' {
    BeforeAll { function New-Live($name, $cpu) { $x = New-Object LiveProgram; $x.Name = $name; $x.Title = $name; $x.Cpu = $cpu; $x }; function Get-Kind([object[]]$all, $cores = 12, $playing = $false, [string[]]$mic = @()) { [Activity]::Judge([LiveProgram[]]$all, $cores, $playing, $mic).Kind } }
    BeforeEach { [Activity]::Forget() }
    AfterAll { [Activity]::Forget() }
    It 'reconoce <kind> con <name>' -ForEach @(@{ kind = 'ia'; name = 'python'; cpu = 7 }, @{ kind = 'ia'; name = 'ollama_llama_server'; cpu = 30 }, @{ kind = 'grabar'; name = 'obs64'; cpu = 4 }, @{ kind = 'render'; name = 'blender'; cpu = 60 }) { Get-Kind @((New-Live $name $cpu), (New-Live 'chrome' 3)) | Should -Be $kind }
    It 'abierto sin trabajar no cuenta: <name>' -ForEach @(@{ name = 'python' }, @{ name = 'obs64' }, @{ name = 'blender' }) { Get-Kind @(New-Live $name 0.4) | Should -Be '' }
    It 'un juego manda, y una llamada va antes que grabar' { Get-Kind @(New-Live 'python' 50) 12 $true | Should -Be 'juego'; Get-Kind @(New-Live 'obs64' 5) 12 $false 'Discord' | Should -Be 'llamada'; Get-Kind @(New-Live 'chrome' 1) 12 $false 'grabadora' | Should -Be '' }
    It 'un pico suelto no la cambia, y para terminar espera tres miradas' {
        $ia = New-Object Doing; $ia.Kind = 'grabar'; $none = New-Object Doing; $at = Get-Date; [void][Activity]::Feed($none, $at); [Activity]::Feed($ia, $at).Kind | Should -Be ''; [Activity]::Feed($none, $at).Kind | Should -Be ''
        [void][Activity]::Feed($ia, $at); [Activity]::Feed($ia, $at).Kind | Should -Be 'grabar'; [Activity]::Hold($at.AddMinutes(5)) | Should -BeTrue; [Activity]::Hold($at.AddHours(13)) | Should -BeFalse; [void][Activity]::Feed($none, $at); [Activity]::Feed($none, $at).Kind | Should -Be 'grabar'; [Activity]::Feed($none, $at).Kind | Should -Be ''; [Activity]::Hold($at) | Should -BeFalse
    }
    It 'con la IA generando la limpieza sola sigue' { $ia = New-Object Doing; $ia.Kind = 'ia'; [void][Activity]::Feed($ia, (Get-Date)); [Activity]::Hold((Get-Date)) | Should -BeFalse; $script:clock = Get-Date; $w = New-Object CleanWatch $false; $w.Now = [Func[datetime]] { $script:clock }; $w.Busy = [Func[bool]] { $false }; $w.Idle = [Func[int]] { 9999 }; $w.Others = [Func[int]] { 95 }; foreach ($i in 1..9) { $script:clock = $clock.AddSeconds(2); $w.Go() | Should -BeTrue } }
    It 'la limpieza sola espera a que termine un render, salvo con el disco casi lleno' {
        $ia = New-Object Doing; $ia.Kind = 'render'; [void][Activity]::Feed($ia, (Get-Date)); foreach ($low in $false, $true) { $w = New-Object CleanWatch $low; $w.Busy = [Func[bool]] { $false }; $w.Idle = [Func[int]] { 9999 }; $w.Others = [Func[int]] { 0 }; $w.Go() | Should -Be $low; $w.Why | Should -Be $(if ($low) { '' } else { 'pesado' }) }
    }
    It 'lee quién usa el micrófono' {
        $place = 'Software\NitroSweepPrueba-' + [Guid]::NewGuid().ToString('N'); try { foreach ($one in @('NonPackaged\C:#a#Discord.exe', 5, 0), @('NonPackaged\C:#a#viejo.exe', 5, 9), @('MSTeams_8wekyb3d8bbwe', 5, 0)) { $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey("$place\microphone\$($one[0])"); $key.SetValue('LastUsedTimeStart', [long]$one[1], 'QWord'); $key.SetValue('LastUsedTimeStop', [long]$one[2], 'QWord'); $key.Close() }; (@([Activity]::Mic($place)) | Sort-Object) -join ',' | Should -Be 'Discord,ms-teams' } finally { [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKeyTree($place, $false) }
    }
}

Describe '¿Por qué no se suspende?' {
    It 'explica según lo que encuentra' {
        $f = New-Object SleepFacts; $f.Minutes = 0; $f.Say()[1] | Should -Be 'Windows no la suspende solo'; $f.Minutes = 30; $f.Say()[0] | Should -Be 'Bien'; $f.Blocked = $true; $f.Say()[0] | Should -Be 'Info'
        $row = New-Object SleepRow; $row.Name = 'chrome'; $f.Blocks.Add($row); $f.Say()[1] | Should -Be 'chrome no la deja suspenderse'; $f.Can = $false; $f.Say()[0] | Should -Be 'Info'
    }
    It 'entiende lo que contesta Windows en <idioma>' -ForEach @(
        @{ idioma = 'inglés'; text = "DISPLAY:`r`n[PROCESS] \Device\HarddiskVolume3\Program Files\vlc\vlc.exe`r`nPlaying`r`n`r`nSYSTEM:`r`n[DRIVER] Realtek Audio (HDAUDIO\FUNC_01&VEN_10EC\5&1)`r`nAn audio stream is currently in use.`r`n[PROCESS] \Device\HarddiskVolume3\Apps\copia.exe`r`n`r`nAWAYMODE:`r`nNone.`r`n`r`nEXECUTION:`r`nNone.`r`n`r`nPERFBOOST:`r`n[PROCESS] \Device\x\otro.exe`r`n" }
        @{ idioma = 'español'; text = "PANTALLA:`r`nNinguno.`r`n`r`nSISTEMA:`r`n[CONTROLADOR] Realtek Audio (HDAUDIO\FUNC_01&VEN_10EC\5&1)`r`nHay una secuencia de audio en uso.`r`n[PROCESO] \Device\HarddiskVolume3\Apps\copia.exe`r`n`r`nMODO AUSENTE:`r`nNinguno.`r`n" }
    ) { $rows = [SleepBook]::Requests($text); ($rows | ForEach-Object Name) -join ',' | Should -Be 'Realtek Audio,copia'; $rows[0].Text | Should -Match 'audio' }
    It 'junta la respuesta con permiso, con las tareas que la despiertan' {
        $f = New-Object SleepFacts; [SleepBook]::Add($f, 'Windows dijo que no'); $f.Asked | Should -BeFalse
        [SleepBook]::Add($f, "ok`nSYSTEM:`nNone.`n`n----`nTimer set by [PROCESS] \Device\HarddiskVolume3\Windows\System32\svchost.exe expires at 3:00:00 on 5/1/2027.`n  Reason: Windows will execute 'NT TASK\Copia nocturna' scheduled task that requested waking the computer.`n"); $f.Asked | Should -BeTrue; $f.Blocks.Count | Should -Be 0; $f.Timers[0].Name | Should -Be 'NT TASK\Copia nocturna'
    }
    It 'saca del registro quién la despertó, y no cuenta «ninguno» como aparato' { [SleepBook]::Waker("<Data Name='WakeSourceText'>Mouse &amp; teclado</Data>") | Should -Be 'Mouse & teclado'; [SleepBook]::Lines("Mouse`r`nNINGUNO`r`n`r`nTeclado").Count | Should -Be 2 }
    It 'lo que se ve sin permisos sale rápido y sin fallar' { $f = [SleepBook]::Read($false); $f.Minutes | Should -BeGreaterOrEqual -1; $f.Say().Count | Should -Be 3 }
}

Describe 'Los navegadores vuelven como estaban' {
    BeforeAll {
        $script:nav = Join-Path ([IO.Path]::GetTempPath()) "nav-$([guid]::NewGuid().ToString('N').Substring(0, 8))"; [void][IO.Directory]::CreateDirectory($nav)
        function New-Run([int]$id, [int]$parent, [string]$line) { $x = New-Object 'AppDoor+Running'; $x.Id = $id; $x.Parent = $parent; $x.Name = 'chrome'; $x.Path = 'C:\x\chrome.exe'; $x.Line = $line; $x }
    }
    AfterAll { if ($nav -like '*\nav-*') { Remove-Item -LiteralPath $nav -Recurse -Force } }
    It 'con varios perfiles abiertos no nombra uno solo' {
        [IO.File]::WriteAllText("$nav\Local State", '{"profile":{"last_active_profiles":["Default","Profile 2"],"x":1}}'); [AppDoor]::Profiles($nav) | Should -Be 2; [AppDoor]::Profiles("$nav\no") | Should -Be 0
        [AppDoor]::Everyone('--profile-directory="Profile 2" --lang=es --restore-last-session') | Should -Be '--lang=es --restore-last-session'; [AppDoor]::Everyone('"--profile-directory=Profile 2" --restore-last-session') | Should -Be '--restore-last-session'
    }
    It 'no cierra el navegador que maneja un asistente con su propia carpeta' {
        $all = New-Object 'Collections.Generic.List[AppDoor+Running]'; $all.Add((New-Run 3 2 'chrome --type=renderer')); $all.Add((New-Run 1 9 '"C:\x\chrome.exe"')); $all.Add((New-Run 2 9 '"C:\x\chrome.exe" "--user-data-dir=C:\a b\otro"')); $all.Add((New-Run 4 1 'chrome --type=gpu')); $all.Add((New-Run 5 3 'chrome'))
        (@([AppDoor]::Mine($all, 'C:\u\User Data')) | ForEach-Object Id) -join ',' | Should -Be '1,4'; [AppDoor]::Mine($all, 'C:\a b\otro').Count | Should -Be 5; [AppDoor]::Mine($all, '').Count | Should -Be 5
    }
    It 'Firefox recupera las pestañas solo en el perfil que se acaba de cerrar' {
        foreach ($p in 'viejo', 'usado') { [void][IO.Directory]::CreateDirectory("$nav\fx\$p"); [IO.File]::WriteAllText("$nav\fx\$p\prefs.js", "// prefs`n"); [IO.File]::WriteAllText("$nav\fx\$p\sessionstore.jsonlz4", 'x') }; [IO.File]::SetLastWriteTime("$nav\fx\viejo\sessionstore.jsonlz4", (Get-Date).AddDays(-3))
        [AppDoor]::Resume("$nav\fx", (Get-Date).AddMinutes(-1)) | Should -Be 1; [IO.File]::ReadAllText("$nav\fx\usado\prefs.js") | Should -Match 'resume_session_once", true'; [IO.File]::ReadAllText("$nav\fx\viejo\prefs.js") | Should -Not -Match 'resume'
    }
    It 'no borra lo que guarda una extensión' {
        $d = "$nav\CacheStorage"; [Cleaner]::Depots($d) | Should -Be $d; foreach ($p in @{ n = 'sitio'; o = 'https://ejemplo.com/' }, @{ n = 'ext'; o = 'chrome-extension://abcdef/' }) { [void][IO.Directory]::CreateDirectory("$d\$($p.n)"); [IO.File]::WriteAllText("$d\$($p.n)\index.txt", "x$($p.o)y") }
        [Cleaner]::Depots($d) | Should -Be "$d\sitio"; [IO.Directory]::Delete("$d\ext", $true); [Cleaner]::Depots($d) | Should -Be $d
    }
}

Describe '¿Qué cambió en mi PC?' {
    BeforeAll {
        $script:logs = Join-Path ([IO.Path]::GetTempPath()) "cambios-$([guid]::NewGuid().ToString('N').Substring(0, 8))"; [void][IO.Directory]::CreateDirectory($logs)
        function New-Shot([hashtable]$rows) { $d = New-Object 'Collections.Generic.Dictionary[string,string]'; foreach ($k in $rows.Keys) { $d[$k] = $rows[$k] }; , $d }
    }
    AfterAll { if ($logs -like '*\cambios-*') { Remove-Item -LiteralPath $logs -Recurse -Force } }
    It 'anota lo nuevo, lo actualizado y lo quitado, y la primera vez solo mira' {
        $t = Get-Date; [ChangeLog]::Update($logs, (New-Shot @{ 'programa|a' = "Charla`t1.0"; 'programa|{1}' = "Editor 2.1`t2.1"; 'controlador|v|Placa' = "Placa`t10"; 'servicio|s' = "Serv`tmanual" }), $t.AddDays(-1)) | Should -Be 0
        [ChangeLog]::Update($logs, (New-Shot @{ 'programa|{2}' = "Editor 2.2`t2.2"; 'programa|n' = "Nuevo`t1"; 'controlador|v|Placa' = "Placa`t11"; 'servicio|s' = "Serv`tmanual" }), $t) | Should -Be 4
        $all = [ChangeLog]::All($logs); (@($all | Where-Object Kind -ne 'ajuste' | ForEach-Object { "$($_.Kind) $($_.What) $($_.Name) $($_.Before)>$($_.Now)" } | Sort-Object) -join ';') | Should -Be 'controlador Cambió Placa 10>11;programa Cambió Editor 2.2 2.1>2.2;programa Nuevo Nuevo >1;programa Quitado Charla 1.0>'
        [ChangeLog]::Due($logs, (Get-Date)) | Should -BeFalse; [ChangeLog]::Due($logs, (Get-Date).AddDays(1)) | Should -BeTrue
    }
    It 'si una parte no se pudo leer, no inventa que se quitó todo' {
        $t = Get-Date; [ChangeLog]::Update($logs, (New-Shot @{ 'programa|n' = "Nuevo`t1"; 'programa|{2}' = "Editor 2.2`t2.2" }), $t) | Should -Be 0; [ChangeLog]::Update($logs, (New-Shot @{ 'programa|n' = "Nuevo`t1"; 'programa|{2}' = "Editor 2.2`t2.2"; 'controlador|v|Placa' = "Placa`t12"; 'servicio|s' = "Serv`tmanual" }), $t) | Should -Be 1
    }
    It 'para una falla trae lo de los días antes, primero los controladores' {
        $list = New-Object 'Collections.Generic.List[PcChange]'; $t = Get-Date; foreach ($r in @('programa', 'P', -1), @('controlador', 'C', -2), @('programa', 'viejo', -9), @('servicio', 'S', -1), @('programa', 'después', 2)) { $x = New-Object PcChange; $x.Kind = $r[0]; $x.Name = $r[1]; $x.What = 'Nuevo'; $x.When = $t.AddDays($r[2]); $x.Since = $x.When.AddDays(-1); $list.Add($x) }
        (@([ChangeLog]::Near($list, $t)) | ForEach-Object Name) -join ',' | Should -Be 'C,P'
    }
    It 'no confunde los servicios de cada sesión ni la versión en el nombre' { [ChangeLog]::Plain_('CDPUserSvc_1a2b3c') | Should -Be 'CDPUserSvc'; [ChangeLog]::Plain_('GoogleUpdater147.0.7') | Should -Be 'GoogleUpdater#' }
    It 'dos fotos seguidas de esta PC son iguales' { $a = [ChangeLog]::Look(); $a.Count | Should -BeGreaterThan 10; [ChangeLog]::Compare($a, [ChangeLog]::Look(), (Get-Date), (Get-Date)).Count | Should -Be 0 }
}

Describe 'Deshacer por sesión' {
    It 'junta lo que se cambió en el mismo rato, de lo último a lo primero' {
        $list = New-Object 'Collections.Generic.List[RestoreItem]'; $t = [datetime]'2027-01-02T10:00:00'; foreach ($m in 0, 5, 14, 60, 62) { $x = New-Object RestoreItem; $x.Kind = 'Ajuste de Windows'; $x.Id = "a$m"; $x.Name = "a$m"; $x.Date = $t.AddMinutes($m).ToString('o'); $list.Add($x) }; $x = New-Object RestoreItem; $x.Id = 'auto'; $x.Name = 'auto'; $list.Add($x)
        $s = [Restorer]::Sessions($list); $s.Count | Should -Be 2; ($s[0].Items | ForEach-Object Id) -join ',' | Should -Be 'a60,a62'; ($s[1].Items | ForEach-Object Id) -join ',' | Should -Be 'a0,a5,a14'
    }
    It 'sacar un límite de subida deja los otros' {
        $d = Join-Path ([IO.Path]::GetTempPath()) "sesion-$([guid]::NewGuid().ToString('N').Substring(0, 8))"; [void][IO.Directory]::CreateDirectory($d)
        try {
            [Options]::Put($d, 'LimitesSubida', [object[]]@(@{ Nombre = 'Uno'; Ruta = 'C:\a\uno.exe' }, @{ Nombre = 'Dos'; Ruta = 'C:\a\dos.exe' })); $gone = New-Object 'Collections.Generic.List[string]'; $gone.Add('C:\a\uno.exe'); $script:sent = $null
            [UploadLimits]::Drop($d, $gone, { param($x) $script:sent = $x; , [string[]]@($x | ForEach-Object { '' }) }) | Should -Be ''; (@($sent | ForEach-Object { "$($_.Ruta) $($_.Tope -gt 0)" }) -join ';') | Should -Be 'C:\a\uno.exe False;C:\a\dos.exe True'
            (@([UploadLimits]::Saved([Options]::Read($d))) | ForEach-Object { $_.Nombre }) -join ',' | Should -Be 'Dos'
        } finally { if ($d -like '*\sesion-*') { Remove-Item -LiteralPath $d -Recurse -Force } }
    }
    It 'deshace solo lo elegido' {
        $d = Join-Path ([IO.Path]::GetTempPath()) "sesion-$([guid]::NewGuid().ToString('N').Substring(0, 8))"; [void][IO.Directory]::CreateDirectory($d)
        try {
            [Options]::Put($d, 'OptimizarSolo', $true); [Options]::Put($d, 'DormirFondo', $true); $all = [Restorer]::Find($d); $pick = New-Object 'Collections.Generic.List[RestoreItem]'; $pick.Add(($all | Where-Object Id -eq 'DormirFondo'))
            $r = [Restorer]::Some($d, $pick, $null, $null); $r.Count | Should -Be 1; $left = [Restorer]::Find($d); @($left | Where-Object Id -eq 'DormirFondo').Count | Should -Be 0; @($left | Where-Object Id -eq 'OptimizarSolo').Count | Should -Be 1
        } finally { if ($d -like '*\sesion-*') { Remove-Item -LiteralPath $d -Recurse -Force } }
    }
}

Describe 'La vida del SSD' {
    It 'lee lo que contesta el disco' {
        $log = New-Object byte[] 512; [BitConverter]::GetBytes([uint16]310).CopyTo($log, 1); $log[3] = 100; $log[5] = 8; [BitConverter]::GetBytes([uint64]66000000).CopyTo($log, 48); [BitConverter]::GetBytes([uint64]22704).CopyTo($log, 128); $l = [DiskLives]::Parse($log)
        "$($l.Heat) $($l.Wear) $($l.Hours) $([math]::Round($l.Written / 1e12, 1)) $($l.Warns)" | Should -Be "37 8 22704 $(33.8) False"; [DiskLives]::Parse((New-Object byte[] 512)) | Should -BeNullOrEmpty
    }
    It 'calcula cuánto le queda, y no inventa con poco uso' { $l = New-Object DiskLife; $l.Wear = 50; $l.Hours = 8766; [DiskLives]::Years($l) | Should -Be 1; $l.Wear = 1; [DiskLives]::Years($l) | Should -Be -1 }
    It 'guarda un punto por día y saca lo escrito por día' {
        $l = New-Object DiskLife; $l.Written = 1e12; $t = Get-Date; $a = [DiskLives]::Add($null, $l, $t.AddDays(-10)); [DiskLives]::Daily([DiskLives]::Points($a.ToArray())) | Should -Be -1
        $l.Written = 1.1e12; $a = [DiskLives]::Add($a.ToArray(), $l, $t); $l.Written = 1.2e12; $a = [DiskLives]::Add($a.ToArray(), $l, $t); $a.Count | Should -Be 2; [math]::Round([DiskLives]::Daily([DiskLives]::Points($a.ToArray())) / 1e9) | Should -Be 20
    }
}

Describe 'Programas que se pisan' {
    It 'avisa con dos que manejan lo mismo, no con uno' { [Clashes]::Judge([string[]]('FanControl', 'chrome')).Count | Should -Be 0; $c = [Clashes]::Judge([string[]]('FanControl', 'iCUE', 'chrome')); $c.Count | Should -Be 1; $c[0].Bad | Should -BeTrue; $c[0].Names -join ',' | Should -Be 'FanControl,iCUE' }
    It 'Afterburner con RivaTuner es lo normal' { [Clashes]::Judge([string[]]('MSIAfterburner', 'RTSS', 'RTSSHooksLoader64', 'nvcontainer')).Count | Should -Be 0 }
    It 'otro optimizador es un dato, no un problema' { $c = [Clashes]::Judge([string[]]('ProcessLasso')); $c.Count | Should -Be 1; $c[0].Bad | Should -BeFalse }
}

Describe 'Si un cambio empeoró' {
    It 'vuelve atrás solo ese' {
        $items = New-Object 'Collections.Generic.List[RestoreItem]'; $t = Get-Date; foreach ($n in 'A', 'B') { $x = New-Object RestoreItem; $x.Name = $n; $x.Id = $n; $x.Date = $t.ToString('o'); $items.Add($x) }; $c = New-Object DatedChange; $c.Name = 'B'; $c.Date = $t; $list = New-Object 'Collections.Generic.List[DatedChange]'; $list.Add($c)
        (@([Restorer]::Of($items, $list)) | ForEach-Object Id) -join ',' | Should -Be 'B'; $c.Date = $t.AddHours(1); [Restorer]::Of($items, $list).Count | Should -Be 0
    }
}

Describe 'Borrar rápido' {
    It 'borra todo lo que puede, cuenta bien y respeta lo que está en uso y los enlaces' {
        $d = Join-Path ([IO.Path]::GetTempPath()) "rapido-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
        try {
            foreach ($s in 1..5) { [void][IO.Directory]::CreateDirectory("$d\c\$s"); foreach ($i in 1..120) { [IO.File]::WriteAllText("$d\c\$s\$i.tmp", '1234') } }; [IO.File]::SetAttributes("$d\c\2\7.tmp", 'ReadOnly'); [void][IO.Directory]::CreateDirectory("$d\afuera"); [IO.File]::WriteAllText("$d\afuera\mio.txt", 'x'); & "$env:SystemRoot\System32\cmd.exe" /d /c mklink /J "$d\c\enlace" "$d\afuera" | Out-Null
            $open = [IO.File]::Open("$d\c\3\50.tmp", 'Open', 'Read', 'ReadWrite, Delete'); try { $r = [FileTools]::DeleteFiles("$d\c", 0) } finally { $open.Dispose() }
            "$($r.Files) $($r.Bytes) $($r.Failed)" | Should -Be '599 2396 1'; $r.FirstError | Should -Match '50\.tmp'; [IO.File]::Exists("$d\c\3\50.tmp") | Should -BeTrue; [IO.File]::Exists("$d\afuera\mio.txt") | Should -BeTrue; [IO.Directory]::Exists("$d\c\1") | Should -BeFalse
        } finally { if ([IO.Directory]::Exists("$d\c\enlace")) { [IO.Directory]::Delete("$d\c\enlace") }; if ($d -like '*\rapido-*') { Remove-Item -LiteralPath $d -Recurse -Force } }
    }
}

Describe 'Workflows de ComfyUI' {
    BeforeAll {
        $script:comfy = Join-Path ([IO.Path]::GetTempPath()) "flujo-$([guid]::NewGuid().ToString('N').Substring(0, 8))"; foreach ($p in 'models\loras\anime', 'models\checkpoints\sub', 'models\vae', 'custom_nodes\extra', 'user\default\workflows', 'otros\loras') { [void][IO.Directory]::CreateDirectory("$comfy\$p") }
        foreach ($p in 'models\loras\anime\a.safetensors', 'models\checkpoints\sub\base.safetensors', 'otros\loras\lejos.safetensors') { [IO.File]::WriteAllText("$comfy\$p", 'x') }; [IO.File]::WriteAllText("$comfy\nodes.py", 'NODE_CLASS_MAPPINGS = { "KSampler": K, "CheckpointLoaderSimple": C, "LoraLoader": L }'); [IO.File]::WriteAllText("$comfy\custom_nodes\extra\x.py", "M = {'Mio': 1}")
        [IO.File]::WriteAllText("$comfy\extra_model_paths.yaml", "# nota`notra:`n    base_path: $($comfy.Replace('\', '/'))/otros/`n    loras: loras`n")
        $script:ui = '{"nodes":[{"type":"KSampler","mode":0},{"type":"Mio","mode":0},{"type":"NoEsta","mode":0},{"type":"Silenciado","mode":4},{"type":"g-1","mode":0},{"type":"LoraLoader","mode":0,"widgets_values":["anime\\a.safetensors",1]},{"type":"LoraLoader","mode":0,"widgets_values":["lejos.safetensors",1]},{"type":"CheckpointLoaderSimple","mode":0,"widgets_values":["base.safetensors"],"properties":{}}],"definitions":{"subgraphs":[{"id":"g-1","nodes":[{"type":"LoraLoader","mode":0,"widgets_values":["falta.safetensors"],"properties":{"models":[{"name":"falta.safetensors","url":"https://ejemplo.com/falta.safetensors"}]}}]}]}}'
        [IO.File]::WriteAllText("$comfy\user\default\workflows\uno.json", $ui)
    }
    AfterAll { if ($comfy -like '*\flujo-*') { Remove-Item -LiteralPath $comfy -Recurse -Force } }
    It 'encuentra lo que falta, lo movido y el nodo sin instalar, y no cuenta lo silenciado' {
        $saved = [FlowHouse]::Saved($comfy); $saved.Count | Should -Be 1; $r = (New-Object FlowHouse $comfy).Check($saved[0]); $r.Error | Should -Be ''; $r.Models | Should -Be 4
        (@($r.Gaps | ForEach-Object { "$($_.State) $($_.Name)" } | Sort-Object) -join ';') | Should -Be 'Falta falta.safetensors;Movido base.safetensors;Nodo NoEsta'; ($r.Gaps | Where-Object State -eq 'Movido').Where | Should -Match 'sub\\base'; ($r.Gaps | Where-Object State -eq 'Falta').From | Should -Be 'https://ejemplo.com/falta.safetensors'
    }
    It 'lee el que está adentro de una imagen, y el formato para la API' {
        function Get-Chunk($kind, [byte[]]$data) { $n = [BitConverter]::GetBytes([int]$data.Length); [Array]::Reverse($n); $n + [Text.Encoding]::ASCII.GetBytes($kind) + $data + [byte[]](0, 0, 0, 0) }
        $api = '{"1":{"class_type":"KSampler","inputs":{"seed":1}},"2":{"class_type":"LoraLoader","inputs":{"lora_name":"nada.safetensors"}}}'; [byte[]]$png = [byte[]](137, 80, 78, 71, 13, 10, 26, 10) + (Get-Chunk 'IHDR' (New-Object byte[] 13)) + (Get-Chunk 'tEXt' ([Text.Encoding]::UTF8.GetBytes("prompt`0$api"))) + (Get-Chunk 'IEND' ([byte[]]@()))
        [IO.File]::WriteAllBytes("$comfy\foto.png", $png); $r = (New-Object FlowHouse $comfy).Check("$comfy\foto.png"); "$($r.Nodes) $($r.Gaps.Count) $($r.Gaps[0].Name)" | Should -Be '2 1 nada.safetensors'
        [IO.File]::WriteAllText("$comfy\otro.json", '{"a":1}'); (New-Object FlowHouse $comfy).Check("$comfy\otro.json").Error | Should -Match 'no es un workflow'
    }
}

Describe 'Cuando termine la IA' {
    It 'lee la cola de ComfyUI' { $q = [AiQueue]::Of('{"queue_running":[[1,"a"]],"queue_pending":[[2,"b"],[3,"c"]]}'); "$($q.Running) $($q.Pending)" | Should -Be '1 2'; [AiQueue]::Of('{"x":1}') | Should -BeNullOrEmpty; [AiQueue]::Of('<html>') | Should -BeNullOrEmpty }
    It 'no confunde un hueco corto con terminar, ni avisa si nunca empezó' {
        $w = New-Object AiWait; 1..5 | ForEach-Object { $w.Feed(0) | Should -BeFalse }; (@(3, 1, 0, 0, 2, 0, -1, 0) | ForEach-Object { $w.Feed($_) }) -contains $true | Should -BeFalse; $w.Feed(0) | Should -BeTrue; $w.Most | Should -Be 3
    }
}

Describe 'Reparar Windows' {
    It 'lee del registro de Windows cómo quedó: <want>' -ForEach @(
        @{ want = 'sano'; log = "x [SR] Verifying 100 components`nx [SR] Verify complete`nx [SR] Repairing 0 components`nx [SR] Repair complete" }
        @{ want = 'arreglado'; log = "x [SR] Verifying 1`nx [SR] Repairing corrupted file [ml:520]`nx [SR] Repair complete" }
        @{ want = 'falta'; log = "x [SR] Verifying 1`nx [SR] Cannot repair member file [l:20]" }
        @{ want = 'nada'; log = 'otra cosa' }
    ) { [Repair]::Judge($log) | Should -Be $want }
    It 'dice el resultado, también cuando no salió' { $j = [Repair]::All[0]; [Repair]::Say($j, 'ok|sano') | Should -Match 'sano'; [Repair]::Say($j, $null) | Should -Match 'No se pudo'; [Repair]::Say($j, 'no diste permiso') | Should -Match 'permiso'; { [Repair]::Run('formatear') } | Should -Throw }
}

Describe 'Verificar copias' {
    BeforeEach {
        $script:vault = Join-Path ([IO.Path]::GetTempPath()) "verif-$([guid]::NewGuid().ToString('N').Substring(0, 8))"; foreach ($p in 'de\sub', 'copia\sub') { [void][IO.Directory]::CreateDirectory("$vault\$p") }
        $script:when = [DateTime]'2026-12-01'; foreach ($p in 'a.txt', 'sub\b.txt') { foreach ($d in 'de', 'copia') { [IO.File]::WriteAllText("$vault\$d\$p", "datos $p"); [IO.File]::SetLastWriteTime("$vault\$d\$p", $when) } }
        $script:case = New-Object CopyCase; $case.Path = "$vault\copia"; $case.Source = "$vault\de"
        function Set-Rot($file) { [IO.File]::WriteAllText($file, 'DATOS a.txt'); [IO.File]::SetLastWriteTime($file, $when) }
    }
    AfterEach { if ($vault -like '*\verif-*') { Remove-Item -LiteralPath $vault -Recurse -Force } }
    It 'compara con el original y repone la muestra, sin tocar la copia' { $r = [CopyCheck]::Check($case, $null); "$($r.Ok) $($r.Files) $($r.Proved) $($r.Sampled)" | Should -Be 'True 2 2 2'; @([IO.Directory]::GetFiles("$vault\copia")).Count | Should -Be 1 }
    It 've un archivo dañado la primera vez, por el original' { Set-Rot "$vault\copia\a.txt"; $r = [CopyCheck]::Check($case, $null); "$($r.Ok) $($r.Bad) $($r.First)" | Should -Be 'False 1 a.txt' }
    It 'sin original usa la suma guardada, y lo sigue diciendo después' {
        $case.Source = ''; $r = [CopyCheck]::Check($case, $null); "$($r.Ok) $($r.Fresh)" | Should -Be 'True 2'; Set-Rot "$vault\copia\a.txt"; 1..2 | ForEach-Object { [CopyCheck]::Check($case, $null).Bad | Should -Be 1 }
        [IO.File]::Delete("$vault\copia\sub\b.txt"); 1..2 | ForEach-Object { [CopyCheck]::Check($case, $null).Missing | Should -Be 1 }
    }
    It 'un archivo que cambiaste de verdad no es un daño' { [void][CopyCheck]::Check($case, $null); foreach ($d in 'de', 'copia') { [IO.File]::WriteAllText("$vault\$d\a.txt", 'otra version'); [IO.File]::SetLastWriteTime("$vault\$d\a.txt", $when.AddDays(1)) }; [CopyCheck]::Check($case, $null).Ok | Should -BeTrue }
}

Describe 'Preparar para formatear e informe técnico' {
    BeforeAll { $script:trip = Join-Path ([IO.Path]::GetTempPath()) "viaje-$([guid]::NewGuid().ToString('N').Substring(0, 8))"; foreach ($p in 'datos', 'disco', 'guardadas\Juego uno') { [void][IO.Directory]::CreateDirectory("$trip\$p") }; [IO.File]::WriteAllText("$trip\guardadas\Juego uno\a.sav", 'partida') }
    AfterAll { if ($trip -like '*\viaje-*') { Remove-Item -LiteralPath $trip -Recurse -Force } }
    It 'guarda, verifica y después repone solo donde no hay nada' {
        [IO.File]::WriteAllText("$trip\datos\ajustes.json", "{""InstalacionesIA"":{""Fecha"":""$([DateTime]::Now.ToString('o'))"",""Lista"":[]}}"); $roots = New-Object SaveRoots; foreach ($f in 'Saved', 'Local', 'Low', 'Roaming', 'Documents', 'Steam', 'Ubisoft') { $roots.$f = "$trip\nada" }; $roots.Saved = "$trip\guardadas"; $disk = New-Object CopyDrive; $disk.Unit = "$trip\disco\"; $disk.Free = 100GB
        $export = [Action[string]] { param($file) [IO.File]::WriteAllText($file, '{"Sources":[{"SourceDetails":{"Name":"winget"},"Packages":[{"PackageIdentifier":"Mozilla.Firefox"},{"PackageIdentifier":"malo & calc"}]}]}') }
        $bag = [Luggage]::Pack("$trip\datos", $disk, (New-Object 'Collections.Generic.List[AppInfo]'), $false, $null, [DateTime]::Now, $export, $roots)
        @($bag.Steps | Where-Object State -ne 'Listo' | ForEach-Object { "$($_.Id): $($_.Detail)" }) -join ';' | Should -Be ''; $discs = New-Object 'Collections.Generic.List[CopyDrive]'; $discs.Add($disk); $back = [Luggage]::All($discs); $back.Count | Should -Be 1; $back[0].Saves.Count | Should -Be 1; @([Luggage]::Packages($back[0]) | ForEach-Object Id) | Should -Be 'Mozilla.Firefox'
        [IO.File]::ReadAllText($bag.Guide) | Should -Match 'Partidas guardadas|Saved games'; ($back[0].PutSaves("$trip\datos", $null) -join ',') | Should -Be '0,1,0'; Remove-Item -LiteralPath "$trip\guardadas\Juego uno" -Recurse -Force; ($back[0].PutSaves("$trip\datos", $null) -join ',') | Should -Be '1,0,0'; [IO.File]::ReadAllText("$trip\guardadas\Juego uno\a.sav") | Should -Be 'partida'
    }
    It 'las rutas sirven aunque el usuario nuevo se llame distinto' { $at = [Environment]::GetFolderPath('LocalApplicationData') + '\Juego'; [Luggage]::Loose($at) | Should -Be '%LOCALAPPDATA%\Juego'; [Luggage]::Fixed('%LOCALAPPDATA%\Juego') | Should -Be $at }
    It 'el informe no lleva tu usuario ni el nombre de la PC, y se puede leer como datos' {
        $row = New-Object Finding; $row.Id = 'calor'; $row.Name = 'Temperatura'; $row.State = 'Bien'; $row.Result = "en $([Environment]::GetFolderPath('UserProfile'))\x <b> de $([Environment]::MachineName)"; $mine = New-Object Finding; $mine.Id = 'juegos'; $mine.Name = 'privado-xyz'; $rows = New-Object 'Collections.Generic.List[Finding]'; $rows.Add($row); $rows.Add($mine)
        $data = [TechReport]::Gather("$trip\datos", '9.9', $rows); $json = [Data]::Write($data); $page = [TechReport]::Page($data); foreach ($text in $json, $page) { $text | Should -Not -Match "(?i)(?<!\w)($([regex]::Escape([Environment]::UserName))|$([regex]::Escape([Environment]::MachineName)))(?!\w)"; $text | Should -Not -Match 'privado-xyz' }
        $page | Should -Match '&lt;b&gt;'; ($json | ConvertFrom-Json).Programa | Should -Be 'NitroSweep 9.9'
    }
}

Describe 'Tirones' {
    BeforeAll {
        function Get-Times([int[]]$gaps) { $at = 133000000000000000L; $all = New-Object 'Collections.Generic.List[long]'; $all.Add($at); foreach ($g in $gaps) { $at += $g * 10000L; $all.Add($at) }; $all.ToArray() }
        function Get-Moment($count, $video, $others, $program) { $m = New-Object StutterMoment; $m.Count = $count; $m.Worst = 60 * [Math]::Min(1, $count); $m.Video = $video; $m.Others = $others; $m.Disk = 0; $m.Program = $program; $m }
        function Get-Note($moments) { $l = New-Object 'Collections.Generic.List[StutterMoment]'; $moments | ForEach-Object { $l.Add($_) }; [StutterNote]::Of('Juego', 'c:\j.exe', 60, [DateTime]'2026-12-01', $l) }
    }
    It 'cuenta las imágenes que tardaron de más, una sola vez, y no las pausas' {
        $t = Get-Times (@(16) * 60 + 80 + @(16) * 60 + 5000 + @(17, 15) * 30 + 55 + @(16) * 200); $f = New-Object StutterFinder; $f.Feed($t, $t[-1] + 20000000); "$($f.Count) $($f.Worst)" | Should -Be '2 80'; $f.Feed($t, $t[-1] + 20000000); $f.Count | Should -Be 2
    }
    It 'un juego lento pero parejo no tiene tirones, ni uno rápido con saltos chicos' { foreach ($g in @(, (@(40) * 300)), @(, (@(5, 9) * 200))) { $t = Get-Times $g[0]; $f = New-Object StutterFinder; $f.Feed($t, $t[-1] + 20000000); $f.Count | Should -Be 0 } }
    It 'lo último queda para la próxima vuelta' { $t = Get-Times (@(16) * 60 + 80 + @(16) * 10); $f = New-Object StutterFinder; $f.Feed($t, $t[-1]); $f.Count | Should -Be 0; $f.Feed($t, $t[-1] + 20000000); $f.Count | Should -Be 1 }
    It 'nombra al programa que acompaña a los tirones' { $n = Get-Note (@(1..6 | ForEach-Object { Get-Moment 2 50 20 'Copiador' }) + @(1..40 | ForEach-Object { Get-Moment 0 50 1 'Otro' })); $n.Count | Should -Be 12; $n.Causes[0].Id | Should -Be 'fondo'; $n.Why() | Should -Match 'Copiador' }
    It 'no acusa a lo que estuvo igual toda la partida' { $n = Get-Note (@(1..6 | ForEach-Object { Get-Moment 1 99 0 '' }) + @(1..40 | ForEach-Object { Get-Moment 0 99 0 '' })); $n.Causes.Count | Should -Be 0; $n.Why() | Should -Match 'propio juego' }
    It 'guarda y vuelve a leer' { $d = Join-Path ([IO.Path]::GetTempPath()) "tiron-$([guid]::NewGuid().ToString('N').Substring(0, 8))"; [void][IO.Directory]::CreateDirectory($d); try { [StutterBook]::Add($d, (Get-Note @(1..5 | ForEach-Object { Get-Moment 1 99 0 '' }))); [StutterBook]::Add($d, (Get-Note @())); $r = [StutterBook]::Read($d); $r.Count | Should -Be 2; @($r | Where-Object Count -eq 5)[0].Causes[0].Id | Should -Be 'video' } finally { Remove-Item -LiteralPath $d -Recurse -Force } }
}

Describe 'Microcortes de audio' {
    It 'le pone el tiempo al controlador que corresponde' {
        $t = New-Object LatencyTrace; $t.Map([uint64[]](5000, 1000, 9000), [string[]]('b.sys', 'a.sys', 'c.sys')); $t.Owner(999) | Should -Be ''; $t.Owner(1000) | Should -Be 'a.sys'; $t.Owner(8999) | Should -Be 'b.sys'
        $ms = [Diagnostics.Stopwatch]::Frequency / 1000; $t.Add(5001, 0, [long](1.5 * $ms)); $t.Add(5002, 0, [long](0.1 * $ms)); $t.Add(1001, 0, [long](0.2 * $ms)); $t.Add(1, 0, 5); $t.Add(1001, 10, 5)
        $r = $t.Report(20, 0); $r.State | Should -Be 'Mirar'; $r.Drivers.Count | Should -Be 2; "$($r.Drivers[0].File) $($r.Drivers[0].Count) $($r.Drivers[0].Long) $([Math]::Round($r.Drivers[0].Most))" | Should -Be 'b.sys 2 1 1500'
        $back = [LatencyReport]::Parse($r.Write()); "$($back.Drivers[0].File) $($back.Drivers[0].Most)" | Should -Be 'b.sys 1500'; [LatencyReport]::Parse('otra cosa') | Should -BeNullOrEmpty
    }
}

Describe 'Panel de salud' {
    BeforeAll { function Get-Find($id, $state) { $f = New-Object Finding; $f.Id = $id; $f.State = $state; $f.Result = "de $id"; $f }; function Get-Areas($rows, $disks, $free = 500GB) { $l = New-Object 'Collections.Generic.List[Finding]'; $rows | ForEach-Object { $l.Add($_) }; $r = @{}; foreach ($a in [HealthBoard]::Of($l, $disks, $free, 1000GB, 20GB)) { $r[$a.Name] = $a }; $r } }
    It 'de cada tema muestra lo peor y lleva a ese renglón' { $r = Get-Areas @((Get-Find 'lenta' 'Bien'), (Get-Find 'arranque' 'Mirar'), (Get-Find 'fuga' 'Mal'), (Get-Find 'calor' 'Bien')) $null; "$($r.Velocidad.State) $($r.Velocidad.Id)" | Should -Be 'Mal fuga'; $r.Temperatura.Text | Should -Be 'Bien'; $r.Copias.Text | Should -Be 'Sin datos'; $r.Count | Should -Be 6 }
    It 'un disco que falla manda sobre el espacio' { $r = Get-Areas @((Get-Find 'calor' 'Bien')) @{ 'Disco A' = 'Atención'; 'Disco B' = 'Mal'; 'Disco C' = 'Bien' } 5GB; "$($r.Discos.State) $($r.Discos.Page)" | Should -Be 'Mal Disco'; $r.Discos.Detail | Should -Match 'Disco B'; (Get-Areas @((Get-Find 'calor' 'Bien')) $null 5GB).Discos.Page | Should -Be 'Limpieza' }
}

Describe 'Consumo' {
    It 'lo medido va exacto y lo demás con un mínimo y un máximo' { $p = [PowerUse]::Of(120, -1, 50, 90, 16, $false); $p.Parts[0].Low | Should -Be 120; $p.Parts[0].Measured | Should -BeTrue; $p.Parts[1].Measured | Should -BeFalse; $p.Low | Should -BeGreaterThan 120; $p.High | Should -BeGreaterThan $p.Low; $p.High | Should -BeLessThan 320 }
    It 'más uso, más gasto; y la batería manda' { [PowerUse]::Of(20, -1, 90, 5, 8, $false).Middle | Should -BeGreaterThan ([PowerUse]::Of(20, -1, 5, 5, 8, $false).Middle); $b = [PowerUse]::Of(-1, 23.5, 50, 5, 8, $true); $b.Parts.Count | Should -Be 1; $b.Middle | Should -Be 23.5 }
    It 'la cuenta del mes' { [PowerUse]::Cost(200, 8, 30, 100) | Should -Be 4800 }
}

Describe 'Asistente en esta PC' {
    BeforeAll {
        if (-not ('ServidorFalso' -as [type])) { Add-Type -Path (Join-Path $PSScriptRoot 'ServidorFalso.cs') }; $was = [LocalChat]::OllamaPort
        function Invoke-Local($app, $name) { $m = New-Object LocalModel; $m.App = $app; $m.Name = $name; $job = New-Object AskJob; $job.Local = $m; $data = New-Object AskData; $look = [Func[AskData, string]] { param($d) 'Disco C: 77 GB libres de 500 GB.' }; [Assistant]::Ask($TestDrive, '¿Cómo está el disco?', (New-Object 'Collections.Generic.List[AskTurn]'), $data, $job, $look) }
    }
    BeforeEach { $fake = New-Object ServidorFalso; [LocalChat]::OllamaPort = $fake.Port }
    AfterEach { $fake.Dispose() }
    AfterAll { [LocalChat]::OllamaPort = $was }
    It 'encuentra los modelos y deja afuera los que no contestan' { $fake.Answers['/api/tags'] = '{"models":[{"name":"qwen3:8b","size":5000},{"name":"nomic-embed-text","size":9}]}'; @([LocalChat]::Find() | ForEach-Object Key) -join ' ' | Should -Be 'Ollama|qwen3:8b' }
    It 'contesta Ollama' {
        $fake.Answers['/api/chat'] = (@('{"message":{"content":"{\"respuesta\":\"Te quedan "}}', '{"message":{"content":"77 GB libres.\",\"accion\":\"disco\",\"elementos\":[]}"}}', '{"message":{"content":""},"done":true,"done_reason":"stop"}') -join "`n"); $r = Invoke-Local 'Ollama' 'qwen3:8b'; $r.Text | Should -Be 'Te quedan 77 GB libres.'; $r.Action | Should -Be 'disco'
        $sent = ConvertFrom-Json $fake.Taken()[0].Substring(10); $sent.model | Should -Be 'qwen3:8b'; $sent.messages[0].content | Should -Match '77 GB libres de 500'; $sent.keep_alive | Should -Be '2m'
    }
    It 'si se corta por larga lo dice' { $fake.Answers['/api/chat'] = (@('{"message":{"content":"{\"respuesta\":\"Quedan 77 GB"}}', '{"message":{"content":""},"done":true,"done_reason":"length"}') -join "`n"); $r = Invoke-Local 'Ollama' 'gemma3'; $r.Text | Should -Be 'Quedan 77 GB'; $r.Cut | Should -BeTrue }
    It 'explica los errores' { $fake.Codes['/api/chat'] = 500; $fake.Answers['/api/chat'] = '{}'; { Invoke-Local 'Ollama' 'x' } | Should -Throw '*elegí otro*'; $fake.Codes['/api/chat'] = 200; $fake.Answers['/api/chat'] = '{"message":{"content":"a"}}'; { Invoke-Local 'Ollama' 'x' } | Should -Throw '*Se cortó*'; $fake.Dispose(); { Invoke-Local 'Ollama' 'x' } | Should -Throw '*no está abierto*' }
    It 'con un modelo propio, Gemini no revisa nada solo' { [Assistant]::Alone(@{ AsistentePermiso = 3 }) | Should -BeTrue; [Assistant]::Alone(@{ AsistentePermiso = 3; AsistenteLocal = 'Ollama|x' }) | Should -BeFalse; [LocalModel]::Of('roto') | Should -BeNullOrEmpty; [LocalModel]::Of('LM Studio|x') | Should -BeNullOrEmpty }
}

Describe 'Ollama propio' {
    BeforeAll {
        if (-not ('ServidorFalso' -as [type])) { Add-Type -Path (Join-Path $PSScriptRoot 'ServidorFalso.cs') }; $was = [LocalChat]::OllamaPort; $wasUrl = [OwnOllama]::Url; $wasHash = [OwnOllama]::Hash; $wasTheirs = [OwnOllama]::Theirs; [OwnOllama]::Theirs = 'C:\no\hay.exe'
        function Find-FreePort { $l = New-Object Net.Sockets.TcpListener ([Net.IPAddress]::Loopback), 0; $l.Start(); $l.LocalEndpoint.Port; $l.Stop() }
        # Un Ollama de mentira: atiende en el puerto que le dicen y no hace nada más.
        $stub = Join-Path $TestDrive 'ollama.exe'; Add-Type -OutputType ConsoleApplication -OutputAssembly $stub -TypeDefinition 'class P { static void Main(string[] a) { var l = new System.Net.Sockets.TcpListener(System.Net.IPAddress.Loopback, int.Parse(System.Environment.GetEnvironmentVariable("OLLAMA_HOST").Split((char)58)[1])); l.Start(); System.Threading.Thread.Sleep(60000); } }'
        function New-Home { $h = Join-Path $TestDrive ([guid]::NewGuid().ToString('N')); [void][IO.Directory]::CreateDirectory($h); $h }
    }
    AfterAll { [OwnOllama]::Stop(); [LocalChat]::OllamaPort = $was; [OwnOllama]::Url = $wasUrl; [OwnOllama]::Hash = $wasHash; [OwnOllama]::Theirs = $wasTheirs }
    It 'lo abre al preguntar y lo cierra a los tres minutos' {
        $h = New-Home; [LocalChat]::OllamaPort = Find-FreePort; [OwnOllama]::Start($h) | Should -BeFalse; [void][IO.Directory]::CreateDirectory("$h\ollama\programa"); [IO.File]::Copy($stub, "$h\ollama\programa\ollama.exe"); [OwnOllama]::Start($h) | Should -BeTrue; [OwnOllama]::Running | Should -BeTrue
        $mine = { @(Get-Process ollama -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$h*" }).Count }; (& $mine) | Should -Be 1; [OwnOllama]::StopIdle([DateTime]::UtcNow.AddMinutes(1)) | Should -BeFalse; [OwnOllama]::StopIdle([DateTime]::UtcNow.AddMinutes(4)) | Should -BeTrue; Start-Sleep -Milliseconds 500; (& $mine) | Should -Be 0
        [OwnOllama]::Remove($h); [IO.Directory]::Exists("$h\ollama") | Should -BeFalse
    }
    It 'no abre nada que no sea el oficial' {
        $fake = New-Object ServidorFalso; try { $h = New-Home; [LocalChat]::OllamaPort = Find-FreePort; $fake.Answers['/o.zip'] = 'otra cosa'; [OwnOllama]::Url = "http://127.0.0.1:$($fake.Port)/o.zip"; { [OwnOllama]::Install($h, (New-Object AskJob), [Action[string, int]] { }) } | Should -Throw '*no es el Ollama oficial*'; @(Get-ChildItem "$h\ollama" -Recurse -File).Count | Should -Be 0 } finally { $fake.Dispose() }
    }
    It 'baja el modelo contando el avance, y avisa si falla' {
        $fake = New-Object ServidorFalso; try { [LocalChat]::OllamaPort = $fake.Port; $half = [long]([OwnOllama]::ModelBytes / 2); $seen = New-Object Collections.ArrayList; $fake.Answers['/api/pull'] = (@('{"status":"pulling manifest"}', "{`"status`":`"x`",`"digest`":`"a`",`"total`":9,`"completed`":$half}", '{"status":"success"}') -join "`n"); [OwnOllama]::Pull((New-Object AskJob), [Action[int]] { param($n) [void]$seen.Add($n) }); $seen | Should -Be @(50); $fake.Taken()[0] | Should -Match ([regex]::Escape([OwnOllama]::Model)) } finally { $fake.Dispose() }
    }
}

Describe 'Perfiles por actividad' {
    BeforeAll {
        $toast = 'HKCU:\Software\NitroSweepPruebaPerfil'; function Get-Doing($kind) { $d = New-Object Doing; $d.Kind = $kind; $d }
        function New-Profile { $script:plan = 'el-mio'; $p = New-Object Profiles $profileFolder; $p.ToastKey = 'Software\NitroSweepPruebaPerfil'; $p.Get = [Func[string]] { $script:plan }; $p.Set = [Action[string]] { param($x) $script:plan = $x }; $p.Has = [Func[string, bool]] { param($x) $true }; $p }
    }
    BeforeEach { $script:profileFolder = Join-Path $TestDrive ([guid]::NewGuid().ToString('N')); [void][IO.Directory]::CreateDirectory($profileFolder); if (Test-Path $toast) { Remove-Item $toast -Recurse } }
    AfterAll { if (Test-Path $toast) { Remove-Item $toast -Recurse } }
    It 'si coinciden varias, manda una sola' {
        [Profiles]::Choose($true, $true, (Get-Doing 'grabar'), $true, $true) | Should -Be 'juego'; [Profiles]::Choose($false, $true, (Get-Doing 'grabar'), $true, $true) | Should -Be 'trabajo'; [Profiles]::Choose($false, $false, (Get-Doing 'llamada'), $true, $true) | Should -Be 'llamada'
        [Profiles]::Choose($false, $false, (Get-Doing 'render'), $true, $true) | Should -Be 'bateria'; [Profiles]::Choose($false, $false, (Get-Doing 'ia'), $false, $true) | Should -Be 'ia'; [Profiles]::Choose($false, $false, (Get-Doing ''), $false, $true) | Should -Be 'mantenimiento'; [Profiles]::Choose($false, $false, (Get-Doing ''), $false, $false) | Should -Be ''
    }
    It 'pasa de uno a otro sin perder lo tuyo' {
        $p = New-Profile; $want = [string[]]('render', 'grabar', 'bateria'); $p.Turn('render', $want) | Should -Be 'render'; $plan | Should -BeLike '8c5e7fda*'; $p.Turn('render', $want) | Should -Be 'render'; $p.Turn('bateria', $want) | Should -Be 'bateria'; $plan | Should -BeLike 'a1841308*'; $p.Turn('', $want) | Should -Be ''; $plan | Should -Be 'el-mio'; $p.Current | Should -Be ''
    }
    It 'calla los avisos y los devuelve' { $p = New-Profile; [void]$p.Turn('grabar', [string[]]('grabar')); (Get-ItemProperty $toast).ToastEnabled | Should -Be 0; $plan | Should -Be 'el-mio'; $p.Stop() | Should -BeTrue; (Get-ItemProperty $toast).ToastEnabled | Should -BeNullOrEmpty; $p.Stop() | Should -BeFalse }
    It 'lo que cambiaste vos en el medio queda' { $p = New-Profile; [void]$p.Turn('ia', [string[]]('ia')); $script:plan = 'otro'; [void]$p.Stop(); $plan | Should -Be 'otro' }
    It 'sin marcarlo no toca nada' { $p = New-Profile; $p.Turn('ia', [string[]]('render')) | Should -Be ''; $p.Turn('juego', [string[]]('juego')) | Should -Be ''; $plan | Should -Be 'el-mio'; Test-Path (Join-Path $profileFolder 'perfil.json') | Should -BeFalse }
}

Describe 'Internet con la conexión ocupada' {
    BeforeAll { function Get-Stage($ms, $mb = 1, $lost = 0) { $s = New-Object NetStage; $s.Ms = $ms; $s.Bytes = $mb; $s.Sent = 50; $s.Lost = $lost; $s }; function Get-Net($down, $up) { $n = New-Object LoadedNet; $n.Rest = Get-Stage 10; $n.Down = Get-Stage $down; $n.Up = Get-Stage $up; $n } }
    It 'juzga por cuánto sube la respuesta, y por lo que se pierde' { [LoadedNet]::Grade((Get-Stage 10), (Get-Stage 25)) | Should -Be 'Bien'; [LoadedNet]::Grade((Get-Stage 10), (Get-Stage 60)) | Should -Be 'Mirar'; [LoadedNet]::Grade((Get-Stage 10), (Get-Stage 300)) | Should -Be 'Mal'; [LoadedNet]::Grade((Get-Stage 10), (Get-Stage 12 1 8)) | Should -Be 'Mal'; [LoadedNet]::Grade((Get-Stage 10), (Get-Stage 300 0)) | Should -Be '' }
    It 'aconseja según lo que falla' { (Get-Net 12 300).Advice() | Should -Match 'límite de subida'; (Get-Net 300 12).Advice() | Should -Match 'QoS'; (Get-Net 12 12).Advice() | Should -Match 'No hace falta' }
    It 'propone un tope que deje lugar' { [LoadedNet]::Cap(30, [UploadLimits]::Caps) | Should -Be 20; [LoadedNet]::Cap(5, [UploadLimits]::Caps) | Should -Be 2; [LoadedNet]::Cap(1, [UploadLimits]::Caps) | Should -Be 0 }
}

Describe 'Lo que corre y las consultas a Windows' {
    It 'la lectura rápida da lo mismo que la consulta' {
        $fast = [Programs]::Tree(); $slow = @{}; foreach ($r in [WinQuery]::Ask('root\cimv2', 'SELECT ProcessId, ParentProcessId, Name FROM Win32_Process', [string[]]('ProcessId', 'ParentProcessId', 'Name'))) { $slow[[int]$r['ProcessId']] = $r }
        $both = @($fast | Where-Object { $slow.ContainsKey($_.Id) }); $both.Count | Should -BeGreaterThan 20; @($both | Where-Object { $_.Parent -ne [int]$slow[$_.Id]['ParentProcessId'] }).Count | Should -Be 0; @($both | Where-Object { "$($_.Name).exe" -ne $slow[$_.Id]['Name'] -and $_.Name -ne $slow[$_.Id]['Name'] }).Count | Should -Be 0; ($fast | Where-Object Id -eq $PID).Bytes | Should -BeGreaterThan 1MB
    }
    It 'un dato que no existe queda vacío y los demás llegan' { $r = [WinQuery]::Ask('root\cimv2', 'SELECT * FROM Win32_OperatingSystem', [string[]]('Caption', 'NoExiste', 'MUILanguages'))[0]; $r['Caption'] | Should -Match 'Windows'; $r['NoExiste'] | Should -BeNullOrEmpty; @($r['MUILanguages']).Count | Should -BeGreaterThan 0 }
}

Describe 'Permisos de una carpeta con enlaces' {
    BeforeEach { $b = Join-Path ([IO.Path]::GetTempPath()) "nitro-own-$(Get-Random)"; [void][IO.Directory]::CreateDirectory("$b\viejo\sub\mas"); [void][IO.Directory]::CreateDirectory("$b\viejo\lisa"); [void][IO.Directory]::CreateDirectory("$b\real\dentro"); foreach ($f in 'real\dentro\a.txt', 'viejo\suelto.txt', 'viejo\sub\b.txt', 'viejo\sub\mas\c.txt', 'viejo\lisa\d.txt') { [IO.File]::WriteAllText("$b\$f", 'x') }
        $own = [AppRules].GetMethod('Own', [Reflection.BindingFlags]'Static,NonPublic'); function Test-Mark($f) { (Get-Acl -LiteralPath "$b\$f").Sddl -match ';;;BG\)' }; function Set-Own { [void]$own.Invoke($null, [object[]]@("$b\viejo", [string[]]@('/grant *S-1-5-32-546:R'))) } }
    AfterEach { & cmd.exe /d /c "rd /s /q `"$b`"" }
    It 'cambia lo de adentro y nada del otro lado del enlace' {
        & cmd.exe /d /c "mklink /J `"$b\viejo\sub\enlace`" `"$b\real`" >nul"; $before = (Get-Acl -LiteralPath "$b\real").Sddl, (Get-Acl -LiteralPath "$b\real\dentro\a.txt").Sddl; Set-Own
        foreach ($f in 'viejo', 'viejo\suelto.txt', 'viejo\sub', 'viejo\sub\b.txt', 'viejo\sub\mas\c.txt', 'viejo\lisa\d.txt') { Test-Mark $f | Should -BeTrue -Because $f }
        (Get-Acl -LiteralPath "$b\real").Sddl, (Get-Acl -LiteralPath "$b\real\dentro\a.txt").Sddl | Should -Be $before
        & cmd.exe /d /c "rd /s /q `"$b\viejo`""; [IO.Directory]::Exists("$b\viejo") | Should -BeFalse; [IO.File]::Exists("$b\real\dentro\a.txt") | Should -BeTrue
    }
    It 'sin enlaces va entera' { Set-Own; foreach ($f in 'viejo', 'viejo\sub\mas\c.txt', 'viejo\lisa\d.txt') { Test-Mark $f | Should -BeTrue -Because $f } }
}

Describe 'Liberar una cantidad' {
    BeforeAll { function New-Plan([hashtable]$sizes) { $list = New-Object 'Collections.Generic.List[DeepItem]'; foreach ($key in $sizes.Keys) { $x = New-Object DeepItem; $x.Id = $key; $x.Name = $key; $x.Bytes = [long]($sizes[$key] * 1GB); $list.Add($x) }; , $list }; function Get-On($plan) { (@($plan | Where-Object On | ForEach-Object Id) | Sort-Object) -join ',' } }
    It 'elige lo que llega con lo que menos sobra' { $p = New-Plan @{ a = 20; b = 6; c = 4.5; d = 3 }; [DeepClean]::Choose($p, [string[]]('a', 'b', 'c', 'd'), 10GB) | Should -Be 0; Get-On $p | Should -Be 'b,c' }
    It 'si no alcanza marca todo lo seguro, dice cuánto falta y no toca lo que no tiene vuelta' { $p = New-Plan @{ a = 2; papelera = 30; abiertas = 9 }; [DeepClean]::Choose($p, [string[]]@('a'), 5GB) | Should -Be 3GB; Get-On $p | Should -Be 'a' }
    It 'con muchas también llega, y rápido' { $sizes = @{}; foreach ($i in 1..40) { $sizes["x$i"] = $i / 4 }; $p = New-Plan $sizes; $w = [Diagnostics.Stopwatch]::StartNew(); [DeepClean]::Choose($p, [string[]]@($sizes.Keys), 25GB) | Should -Be 0; $w.ElapsedMilliseconds | Should -BeLessThan 2000; $sum = ($p | Where-Object On | Measure-Object Bytes -Sum).Sum; $sum | Should -BeGreaterOrEqual 25GB; $sum | Should -BeLessThan 26GB }
}

Describe 'La app se controla a sí misma' {
    It 'si gasta de más mira menos seguido, y vuelve cuando se calma' {
        $w = New-Object SelfWatch; $script:used = 0.0; $script:time = 0.0; function Step-Minutes($count, $share, $resting = $true) { foreach ($i in 1..$count) { $script:time += 60; $script:used += 60 * 12 * $share / 100; [void]$w.Add($used, $time, 12, $resting) } }
        Step-Minutes 6 0.1; $w.Factor | Should -Be 1; Step-Minutes 5 3; $w.Factor | Should -Be 2; Step-Minutes 15 3; $w.Factor | Should -Be 4; Step-Minutes 10 0.1; $w.Factor | Should -Be 1; Step-Minutes 12 9 $false; $w.Factor | Should -Be 1
    }
    It 'lo pesado va de a uno y lo demás no espera' { [Turns]::IsHeavy('crecimiento') | Should -BeTrue; [Turns]::IsHeavy('analisis') | Should -BeFalse }
}

Describe 'Copia de controladores' {
    BeforeEach { if ([IO.Directory]::Exists($dataFolder)) { [IO.Directory]::Delete($dataFolder, $true) }; [void][IO.Directory]::CreateDirectory($dataFolder); $disk = Join-Path $TestDrive ([guid]::NewGuid().ToString('N')); $good = [Func[string, string]] { param($to) foreach ($n in 'video', 'red') { [void][IO.Directory]::CreateDirectory("$to\$n.inf_1"); [IO.File]::WriteAllText("$to\$n.inf_1\$n.inf", 'abc') }; '' } }
    It 'guarda, cuenta y deja las dos últimas' {
        $now = Get-Date '2027-01-01 10:00'; foreach ($day in 0..2) { $made = [DriverVault]::Save($dataFolder, $disk, $now.AddDays($day), $good); $made.Count | Should -Be 2 }; $all = [DriverVault]::All($disk); $all.Count | Should -Be 2; $all[0].Date | Should -Be $now.AddDays(2); $all[0].Count | Should -Be 2
    }
    It 'si falla no deja una copia a medias ni toca las anteriores' {
        [void][DriverVault]::Save($dataFolder, $disk, (Get-Date '2027-01-01 10:00'), $good); { [DriverVault]::Save($dataFolder, $disk, (Get-Date '2027-01-02 10:00'), [Func[string, string]] { param($to) 'no anduvo' }) } | Should -Throw '*no anduvo*'
        { [DriverVault]::Save($dataFolder, $disk, (Get-Date '2027-01-02 10:00'), [Func[string, string]] { param($to) '' }) } | Should -Throw '*ningún controlador*'; [DriverVault]::All($disk).Count | Should -Be 1; @([IO.Directory]::GetDirectories([DriverVault]::Home($disk))).Count | Should -Be 1
    }
    It 'no borra carpetas ajenas' { $home_ = [DriverVault]::Home($disk); [void][IO.Directory]::CreateDirectory("$home_\2020-01-01 10-00-00"); foreach ($day in 1..3) { [void][DriverVault]::Save($dataFolder, $disk, (Get-Date '2027-01-01 10:00').AddDays($day), $good) }; [IO.Directory]::Exists("$home_\2020-01-01 10-00-00") | Should -BeTrue }
    It 'con permiso solo acepta sus carpetas: <_>' -ForEach 'C:\Windows', 'C:\NitroSweep\Controladores\PC\..\..\x', 'D:\NitroSweep\Controladores\PC\otra', 'relativa', '' { [DriverVault]::Allowed($_, $true) | Should -BeFalse; [DriverVault]::Allowed($_, $false) | Should -BeFalse }
}

Describe 'Límite de subida' {
    BeforeEach { if ([IO.Directory]::Exists($dataFolder)) { [IO.Directory]::Delete($dataFolder, $true) }; [void][IO.Directory]::CreateDirectory($dataFolder) }
    It 'anota lo que quedó puesto y vuelve a intentar lo que no se pudo sacar' {
        $pick = { param($name) $one = New-Object UploadChoice; $one.Name = $name; $one.Path = "C:\P\$name.exe"; $one }; $list = { $made = New-Object 'Collections.Generic.List[UploadChoice]'; foreach ($one in $args) { $made.Add((& $pick $one)) }; , $made }; $names = { ([UploadLimits]::Saved([Options]::Read($dataFolder)) | ForEach-Object { $_.Nombre }) -join ',' }
        [UploadLimits]::Apply($dataFolder, (& $list 'a' 'b'), 2, { param($items) , [string[]]('', 'mal') }) | Should -Be 'mal'; & $names | Should -Be 'a'; [UploadLimits]::Cap([Options]::Read($dataFolder)) | Should -Be 2
        [void][UploadLimits]::Apply($dataFolder, (& $list 'b'), 2, { param($items) , [string[]]('mal', '') }); & $names | Should -Be 'a,b'
        [UploadLimits]::Apply($dataFolder, (& $list), 2, { param($items) , [string[]]('', '') }) | Should -Be ''; & $names | Should -Be ''
        [UploadLimits]::Apply($dataFolder, (& $list 'c'), 2, { param($items) throw 'no' }) | Should -Be 'no diste permiso'; & $names | Should -Be ''
    }
    It 'no acepta una ruta rara ni un tope que no ofrece' { foreach ($bad in 'programa.exe', 'C:\x.dll', 'C:\a*.exe', '\\servidor\x.exe') { [UploadLimits]::Allowed($bad) | Should -BeFalse }; { [UploadLimits]::Set('C:\P\a.exe', 3) } | Should -Throw '*no permitido*' }
    It 'dos programas que se llaman igual no comparten regla' { [UploadLimits]::NameOf('C:\A\x.exe') | Should -Not -Be ([UploadLimits]::NameOf('C:\B\x.exe')); [UploadLimits]::NameOf('C:\A\x.exe') | Should -Be ([UploadLimits]::NameOf('c:\a\X.exe').Replace('NitroSweep X', 'NitroSweep x')) }
    # Cambia Windows de verdad: solo en las máquinas descartables de GitHub.
    It 'Windows recibe la regla, la cambia y la saca' -Skip:($env:GITHUB_ACTIONS -ne 'true') {
        $path = 'C:\Carpeta con espacio\prueba.exe'; $name = [UploadLimits]::NameOf($path); $read = { @(Get-NetQosPolicy | Where-Object Name -eq $name) }
        [UploadLimits]::Set($path, 5); $rule = @(& $read); $rule.Count | Should -Be 1; $rule[0].AppPathNameMatchCondition | Should -Be $path; [long]$rule[0].ThrottleRateAction | Should -Be 5000000
        [UploadLimits]::Set($path, 1); $rule = @(& $read); $rule.Count | Should -Be 1; [long]$rule[0].ThrottleRateAction | Should -Be 1000000; [UploadLimits]::Set($path, 0); @(& $read).Count | Should -Be 0
    }
}

Describe 'Lo que hice sola' {
    BeforeEach { if ([IO.Directory]::Exists($dataFolder)) { [IO.Directory]::Delete($dataFolder, $true) }; [void][IO.Directory]::CreateDirectory($dataFolder) }
    It 'cuenta lo automático y deja afuera lo que pediste vos' {
        foreach ($one in @('Caché (Automática)', 'Edge', 1000, ''), @('Caché (Automática)', 'Chrome', 500, ''), @('Caché (Manual)', 'Steam', 9000, ''), @('Programa cerrado', 'Viejo', 0, 'x'), @('Actualización', 'versión 3.1.0', 0, 'instalador iniciado, sola'), @('Actualización', 'versión 3.1.0', 0, 'instalada'), @('Proceso quitado', 'Otro', 0, 'lo pediste')) { [Records]::Log($dataFolder, $one[0], $one[1], $one[2], $one[3]) }
        $all = [Deeds]::Read($dataFolder, 30, (Get-Date).AddMinutes(1)); $all.Count | Should -Be 3; $clean = $all | Where-Object What -eq 'Limpié lo que sobraba'; "$($clean.Times) $($clean.Bytes) $($clean.Detail)" | Should -Be '2 1500 Chrome, Edge'; ($all | Where-Object What -eq 'Me actualicé').Times | Should -Be 1
        [Deeds]::Read($dataFolder, 30, (Get-Date).AddDays(40)).Count | Should -Be 0
    }
    It 'dice cuándo toca limpiar' {
        $now = Get-Date '2027-01-01 10:00'; [Deeds]::Next($false, $true, $now, $now) | Should -BeLike '*apagada.'; [Deeds]::Next($true, $true, $now.AddHours(-1), $now) | Should -BeLike '*cuando dejes la PC libre*'; [Deeds]::Next($true, $true, $now.AddHours(3), $now) | Should -BeLike '*desde las 13:00.'; [Deeds]::Next($true, $true, $now.AddDays(5), $now) | Should -BeLike '*desde el 6/1,*'
    }
}
