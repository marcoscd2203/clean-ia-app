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
