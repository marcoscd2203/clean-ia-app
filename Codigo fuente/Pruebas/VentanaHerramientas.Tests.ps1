# Herramientas en C# contra la versión de siempre (Pester 5, Windows PowerShell 5.1). Trabaja en carpetas y claves propias: no toca tus partidas, tus avisos, tus permisos ni la energía.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) { Add-Type -Path (& (Join-Path $source 'Fuentes.ps1')) -ReferencedAssemblies System.Windows.Forms, System.Drawing }
    foreach ($file in 'Motor', 'Aplicaciones', 'Optimizar', 'Asistente', 'Diagnostico', 'Herramientas', 'Cuidado', 'Utiles') { . (Join-Path $source "$file.ps1") }
    # Todas las rutas de datos se mudan antes de usar nada.
    $dataFolder = Join-Path $TestDrive 'datos'; [void][IO.Directory]::CreateDirectory($dataFolder)
    foreach ($entry in @{ settingsFile = 'ajustes'; tweaksFile = 'optimizar'; optimizerFile = 'optimizador'; offFile = 'apagados'; gameFile = 'juego'; gameLogFile = 'partidas'; historyFile = 'historial'; usageFile = 'uso'; bootFile = 'arranques'; fpsFile = 'fps'
        heatFile = 'calor'; copyFile = 'copias'; savesFile = 'guardados'; speedFile = 'velocidad'; workFile = 'trabajo'; tidyFile = 'orden'; movesFile = 'mudanzas'; quarantineFile = 'cuarentena'; learningFile = 'aprendizaje'; healthFile = 'salud'; spikeFile = 'picos'; loadFile = 'carga' }.GetEnumerator()) { Set-Variable $entry.Key (Join-Path $dataFolder "$($entry.Value).json") }
    $logFile = Join-Path $dataFolder 'registro-limpieza.log'; $errorFile = Join-Path $dataFolder 'errores.log'; $backupFolder = Join-Path $dataFolder 'respaldos'
    $code = [Management.Automation.Language.Parser]::ParseFile((Join-Path $source 'Limpiador-IA.ps1'), [ref]$null, [ref]$null)
    function Get-Assignment([string]$name) { $script:wanted = $name; [scriptblock]::Create($code.Find({ param($x) $x -is [Management.Automation.Language.AssignmentStatementAst] -and $x.Left.Extent.Text -eq $script:wanted }, $true).Extent.Text) }
    foreach ($name in '$toolCatalog', '$taskDays') { . (Get-Assignment $name) }
    function New-Folder([string]$path) { [void][IO.Directory]::CreateDirectory($path); $path }
    function New-Text([string]$path, [string]$text = 'hola') { [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path)); [IO.File]::WriteAllText($path, $text); $path }
    function New-Place([string]$name) { New-Folder (Join-Path $TestDrive "$name-$([guid]::NewGuid().ToString('N'))") }
    function New-List([string]$type, $items) { $list = New-Object "Collections.Generic.List[$type]"; foreach ($item in @($items | Where-Object { $_ })) { $list.Add($item) }; , $list }
    function New-Tables($items) { $list = New-Object 'Collections.Generic.List[Collections.Hashtable]'; foreach ($item in $items) { $list.Add($item) }; , $list }
    function New-Drive([string]$letter, [string]$kind) { $one = New-Object DriveState; $one.Letter = $letter; $one.Kind = $kind; $one }
}

Describe 'La página' {
    It 'tiene las mismas herramientas, en el mismo orden y con los mismos textos' {
        $hidden = [Reflection.BindingFlags]'Instance,NonPublic,Public'; $window = [Runtime.Serialization.FormatterServices]::GetUninitializedObject([MainWindow]); [GC]::SuppressFinalize($window)
        # Las que se sumaron después de la mudanza no están en la versión de siempre.
        $later = 'subida', 'copia-controladores', 'sola', 'workflows', 'cola', 'reparar', 'verificar', 'formatear', 'tirones', 'latencia', 'consumo', 'perfiles', 'red-carga'; $every = [MainWindow].GetMethod('Tools', $hidden).Invoke($window, @()); $mine = @($every | Where-Object { $_.GetType().GetField('Id', $hidden).GetValue($_) -notin $later }); $every.Length - $mine.Length | Should -Be $later.Count; $mine.Length | Should -Be $toolCatalog.Count
        for ($i = 0; $i -lt $mine.Length; $i++) { foreach ($pair in @('Id', 'Id'), @('Group', 'Grupo'), @('Name', 'Nombre'), @('Button', 'Boton'), @('Words', 'Claves'), @('What', 'Que')) { $mine[$i].GetType().GetField($pair[0], $hidden).GetValue($mine[$i]) | Should -BeExactly $toolCatalog[$i][$pair[1]] } }
    }
    It 'ofrece las mismas tareas y los mismos días' {
        $hidden = [Reflection.BindingFlags]'Static,NonPublic'; $days = [MainWindow].GetField('choreDays', $hidden).GetValue($null); $of = [MainWindow].GetMethod('DaysOf', $hidden); $days -join '|' | Should -BeExactly (@($taskDays | ForEach-Object { $_[0] }) -join '|')
        for ($i = 0; $i -lt 9; $i++) { @($of.Invoke($null, @($i))) -join ',' | Should -Be (@($taskDays[$i][1]) -join ',') }
        [Chores]::Ids -join '|' | Should -BeExactly (@($taskNames.Keys) -join '|'); [Chores]::Names -join '|' | Should -BeExactly (@($taskNames.Values) -join '|')
    }
}

Describe 'Encontrar las partidas guardadas en C#' {
    It 'encuentra lo mismo que el motor, con los mismos nombres' {
        $home_ = New-Place 'casa'; $roots = @{ Documentos = "$home_\Doc"; Guardadas = "$home_\Saved Games"; Local = "$home_\Local"; Baja = "$home_\LocalLow"; Roaming = "$home_\Roaming"; Steam = "$home_\Steam"; Ubisoft = "$home_\Ubi" }
        $mine = New-Object SaveRoots; $mine.Documents = $roots.Documentos; $mine.Saved = $roots.Guardadas; $mine.Local = $roots.Local; $mine.Low = $roots.Baja; $mine.Roaming = $roots.Roaming; $mine.Steam = $roots.Steam; $mine.Ubisoft = $roots.Ubisoft
        foreach ($file in 'Doc\My Games\Carreras\a.sav', 'Saved Games\Otro\b.sav', 'Local\Motor\Saved\SaveGames\c.sav', 'Local\Motor\Saved\Logs\registro.log', 'LocalLow\Empresa\juego de prueba 3\d.sav', 'Doc\Juego de prueba 3\x.sav', 'Local\JuegoDePrueba3\Saved\SaveGames\a.sav', 'Local\JuegoDePrueba3\cache.bin', 'Steam\userdata\1\730\remote\e.sav', 'Steam\userdata\1\999\remote\f.sav', 'Roaming\.minecraft\saves\Mundo\level.dat', 'Roaming\Programa\config.ini', 'Ubi\1\s.sav', 'Local\Larian Studios\l.sav') { [void](New-Text "$home_\$file") }; [void](New-Folder "$home_\Saved Games\Vacia")
        $games = @([pscustomobject]@{ Nombre = 'Juego de Prueba® 3'; SteamId = '' }, [pscustomobject]@{ Nombre = 'Nube'; SteamId = '730' }); $own = New-List 'SaveGame' @($games | ForEach-Object { $one = New-Object SaveGame; $one.Name = $_.Nombre; $one.SteamId = $_.SteamId; $one })
        $old = @(Get-SavePlaces $games $roots | ForEach-Object { "$($_.Nombre)|$($_.Ruta)|$($_.Bytes)|$($_.Archivos)" }); $new = @([SaveBook]::Find($own, $mine) | ForEach-Object { "$($_.Name)|$($_.Path)|$($_.Bytes)|$($_.Files)" }); $old.Count | Should -Be 10; $new | Should -Be $old
    }
    It 'suma los juegos nuevos con las mismas reglas' {
        $plan = @{ Lugares = @(@{ Nombre = 'A: B'; Ruta = 'C:\1' }); No = @('C:\3') }; $places = @(@('A B', 'C:\2', 1), @('C', 'C:\3', 1), @('D', 'C:\4', 9GB), @('Z', 'C:\1', 1), @('a? b', 'C:\5', 1), @('...', 'C:\6', 1))
        $new = New-Object SavePlan; $first = New-Object SavePlace; $first.Name = 'A: B'; $first.Path = 'C:\1'; $new.Places.Add($first); $new.No.Add('C:\3')
        $old = Join-SavePlaces $plan @($places | ForEach-Object { [pscustomobject]@{ Nombre = $_[0]; Ruta = $_[1]; Bytes = $_[2] } }); $made = [SaveBook]::Join($new, (New-List 'SavePlace' @($places | ForEach-Object { $one = New-Object SavePlace; $one.Name = $_[0]; $one.Path = $_[1]; $one.Bytes = $_[2]; $one })))
        @($made | ForEach-Object { "$($_.Name)|$($_.Path)" }) | Should -Be @($old | ForEach-Object { "$($_.Nombre)|$($_.Ruta)" }); foreach ($one in $made) { [SaveBook]::FolderOf($one.Name, 'E:\') | Should -BeExactly (Get-SaveFolder $one.Name 'E:\') }
    }
}

Describe 'Copia de partidas en C#' {
    BeforeEach {
        $origin = New-Place 'guardado'; $disk = New-Place 'disco'; [void](New-Text "$origin\a.sav" 'uno'); [void](New-Text "$origin\sub\b.sav" 'dos'); $drive = New-Object CopyDrive; $drive.Unit = "$disk\"; $drive.Serial = 'ABCD'; $drive.Free = 100GB
        $place = New-Object SavePlace; $place.Name = 'Juego'; $place.Path = $origin; $plan = New-Object SavePlan; $plan.Unit = "$disk\"; $plan.Serial = 'ABCD'; $plan.Places.Add($place); $plan.Save($dataFolder); $folder = [SaveBook]::FolderOf('Juego', "$disk\")
    }
    It 'copia todo, y si nada cambió no hace otra; el motor lee lo mismo' {
        $r = [SaveBook]::Run($dataFolder, $null, $null, $drive); $r[0].Ok | Should -BeTrue; $r[0].New | Should -BeTrue; $versions = [SaveBook]::Versions($folder); $versions.Count | Should -Be 1; [IO.File]::ReadAllText("$($versions[0].Path)\sub\b.sav") | Should -Be 'dos'
        [SaveBook]::Run($dataFolder, $null, $null, $drive)[0].New | Should -BeFalse; [SaveBook]::Versions($folder).Count | Should -Be 1; @(Get-SaveVersions $folder)[0].Ruta | Should -Be $versions[0].Path
        $old = Get-SavePlan; $old.Ultima | Should -Not -BeNullOrEmpty; $old.Serie | Should -Be 'ABCD'; $old.Lugares[0].Ruta | Should -Be $origin; [SavePlan]::Read($dataFolder).Last | Should -Be ([DateTime]::Parse($old.Ultima))
    }
    It 'guarda las últimas cinco versiones' {
        foreach ($i in 1..7) { [void](New-Text "$origin\a.sav" ('x' * $i)); [void][SaveBook]::Copy($place, $drive, ([DateTime]'2026-12-01').AddDays($i), '') }
        $all = [SaveBook]::Versions($folder); $all.Count | Should -Be 5; $all[0].Date.Day | Should -Be 8; $all[4].Date.Day | Should -Be 4
    }
    It 'si un archivo está en uso no deja una copia a medias, y sin lugar no copia' {
        $lock = [IO.File]::Open("$origin\a.sav", 'Open', 'ReadWrite', 'None'); try { $r = [SaveBook]::Run($dataFolder, $null, $null, $drive) } finally { $lock.Dispose() }
        $r[0].Ok | Should -BeFalse; @([IO.Directory]::GetDirectories($folder)).Count | Should -Be 0; [SavePlan]::Read($dataFolder).Error | Should -BeLike 'Juego: *en uso'; [SavePlan]::Read($dataFolder).Last | Should -BeNullOrEmpty
        $drive.Free = 1MB; [SaveBook]::Run($dataFolder, $null, $null, $drive)[0].Reason | Should -BeLike '*no hay lugar*'
    }
    It 'vuelve a una versión y guarda antes la de ahora, aunque la elegida sea la más vieja' {
        foreach ($i in 1..5) { [void](New-Text "$origin\a.sav" "version $i"); [IO.File]::SetLastWriteTime("$origin\a.sav", ([DateTime]"2026-12-01").AddDays($i)); [void][SaveBook]::Copy($place, $drive, ([DateTime]'2026-12-01').AddDays($i), '') }
        [void](New-Text "$origin\a.sav" 'la de ahora'); $oldest = [SaveBook]::Versions($folder)[4].Path; [SaveBook]::Restore($dataFolder, 'Juego', $oldest, $null, $drive) | Should -Be 2; [IO.File]::ReadAllText("$origin\a.sav") | Should -Be 'version 1'
        [IO.File]::ReadAllText("$([SaveBook]::Versions($folder)[0].Path)\a.sav") | Should -Be 'la de ahora'; [IO.Directory]::Exists($oldest) | Should -BeTrue
        { [SaveBook]::Restore($dataFolder, 'Juego', $origin, $null, $drive) } | Should -Throw '*ya no está*'
        [IO.Directory]::Delete($origin, $true); [void][SaveBook]::Restore($dataFolder, 'Juego', $oldest, $null, $drive); [IO.File]::ReadAllText("$origin\sub\b.sav") | Should -Be 'dos'
    }
}

Describe 'Mover juegos en C#' {
    It 'recomienda pasar al SSD solo lo que está en un disco rígido' {
        $one = New-Place 'juego'; [void](New-Text "$one\datos.bin" ('x' * 5000)); $letter = $TestDrive.ToString().Substring(0, 1); $games = New-List 'GameRow' @(foreach ($pair in @('Uno', $one), @('Otra vez', "$one\"), @('Xbox', 'D:\XboxGames\Dos')) { $row = New-Object GameRow; $row.Name = $pair[0]; $row.Path = $pair[1]; $row }); $can = [Func[string, bool]] { param($x) $true }
        $r = [GameDrive]::Read($games, (New-List 'DriveState' @((New-Drive $letter 'Disco rígido'), (New-Drive 'Z' 'SSD'))), $can, $null); $r.Count | Should -Be 1; $r[0].Advised | Should -BeTrue; $r[0].Bytes | Should -Be 5000; $r[0].Unit | Should -Be "${letter}:"
        [GameDrive]::Read($games, (New-List 'DriveState' @(New-Drive $letter 'Disco rígido')), $can, $null)[0].Advised | Should -BeFalse; [GameDrive]::Read($games, (New-List 'DriveState' @(New-Drive $letter 'SSD')), $can, $null)[0].Advised | Should -BeFalse
    }
}

Describe 'Prueba de velocidad en C#' {
    BeforeAll { function New-Test([int]$day, [double]$cpu, [int]$read) { @{ Fecha = ([DateTime]'2026-12-01').AddDays($day).ToString('o'); Nucleo = $cpu; Todos = $cpu * 6; Memoria = 10.0; Lectura = $read; Escritura = 400; Sueltas = 9000; Bateria = $false } } }
    It 'mide de verdad, no deja nada en el disco y el motor la lee' {
        foreach ($time in 1, 2) { $test = [SpeedBook]::Measure($dataFolder, $null, 150, 8) }; foreach ($part in 'Nucleo', 'Todos', 'Memoria', 'Lectura', 'Escritura', 'Sueltas') { $test[$part] | Should -BeGreaterThan 0 -Because $part }
        @([IO.Directory]::GetFiles($dataFolder, 'velocidad-*')).Count | Should -Be 0; $old = @(Get-SpeedTests); $old.Count | Should -Be 2; $old[1].Nucleo | Should -Be $test.Nucleo; [SpeedBook]::Tests($dataFolder).Count | Should -Be 2
    }
    It 'compara igual que el motor, con cambios y sin cambios' {
        $sets = @(@((New-Test 0 100 200), (New-Test 2 110 300), (New-Test 6 130 310)), @((New-Test 0 100 200), (New-Test 2 90 300)), @(, (New-Test 0 100 200)), @((New-Test 0 100 0), (New-Test 3 104.4 200)))
        foreach ($tests in $sets) { foreach ($day in $null, '2026-12-04', '2026-11-01', '2027-01-01') {
            $changes = New-Object 'Collections.Generic.List[DatedChange]'; if ($day) { $c = New-Object DatedChange; $c.Date = [DateTime]$day; $changes.Add($c) }; $old = Get-SpeedReport $tests $(if ($day) { @([pscustomobject]@{ Fecha = [DateTime]$day }) } else { @() }); $new = [SpeedBook]::Report((New-Tables $tests), $changes)
            "$($new.Date)|$($new.Before)|$($new.Changed)|$($new.Battery)|$($new.Count)" | Should -BeExactly "$($old.Fecha)|$($old.Antes)|$($old.Cambios)|$([bool]$old.Bateria)|$($old.Cantidad)"
            @($new.Rows | ForEach-Object { "$($_.Id)|$($_.Name)|$($_.Now)|$($_.Before)|$($_.Change)|$($_.Verdict)|$([SpeedBook]::Say($_.Id, $_.Now))" }) | Should -BeExactly @($old.Filas | ForEach-Object { "$($_.Id)|$($_.Nombre)|$($_.Ahora)|$($_.Antes)|$($_.Cambio)|$($_.Veredicto)|$(Format-Speed $_.Id $_.Ahora)" })
        } }
        [SpeedBook]::Report((New-Object 'Collections.Generic.List[Collections.Hashtable]'), (New-Object 'Collections.Generic.List[DatedChange]')) | Should -BeNullOrEmpty
    }
}

Describe 'Modo trabajo en C#' {
    BeforeAll {
        # Un programa de verdad, propio de la prueba, para no tocar los de la persona.
        $home2 = New-Folder (Join-Path $TestDrive 'prog'); $exe = Join-Path $home2 'nstrabajo.exe'; [IO.File]::Copy("$env:SystemRoot\System32\PING.EXE", $exe); $key = "Software\NitroSweepTrabajo-$PID"; $keyPath = "HKCU:\$key"
        function Get-Class($process) { $process.Refresh(); [string]$process.PriorityClass }
        function New-Work { $one = New-Object WorkMode $dataFolder; $one.ToastKey = $key; $one.CanQuiet = [Func[string, string, string, bool]] { param($name, $path, $game) $name -eq 'nstrabajo' }; $script:plan = 'otro'; $one.Get = [Func[string]] { $script:plan }; $one.Set = [Action[string]] { param($x) $script:plan = $x }; $one.HasHigh = [Func[bool]] { $true }; $one.Battery = [Func[bool]] { $false }; $one }
    }
    BeforeEach { $child = Start-Process $exe '-n 100 127.0.0.1' -WindowStyle Hidden -PassThru; $child.PriorityClass = 'Normal' }
    AfterEach { if (-not $child.HasExited) { $child.Kill(); [void]$child.WaitForExit(3000) }; if (Test-Path $keyPath) { Remove-Item $keyPath -Recurse -Force } }
    It 'frena lo que no elegiste y al terminar lo devuelve, con los avisos y la energía como estaban' {
        $by = New-Work; $script:plan = '381b4222-f694-41f0-9685-ff5bb260df2e'; $r = $by.Start((New-List 'string' @('C:\Otro\editor.exe')), 2, $true); $r.Quieted | Should -Be 1; $r.Silent | Should -BeTrue; $r.Plan | Should -BeTrue; Get-Class $child | Should -Be 'BelowNormal'; (Get-ItemProperty $keyPath).ToastEnabled | Should -Be 0; $script:plan | Should -BeLike '8c5e7fda*'
        $r.Until | Should -BeGreaterThan (Get-Date).AddMinutes(110); $by.Sweep().Quieted | Should -Be 1; $old = Get-WorkSummary (Read-Json $workFile $null); $old.Frenados | Should -Be 1; $old.Hasta | Should -Be $r.Until
        $by.Stop() | Should -BeTrue; Get-Class $child | Should -Be 'Normal'; (Get-ItemProperty $keyPath).ToastEnabled | Should -BeNullOrEmpty; $script:plan | Should -BeLike '381b4222*'; [IO.File]::Exists($workFile) | Should -BeFalse; $by.Stop() | Should -BeFalse; $by.Sweep() | Should -BeNullOrEmpty
    }
    It 'no frena lo elegido, y si ya tenías los avisos apagados siguen así' {
        [void](New-Item $keyPath -Force); [void](New-ItemProperty $keyPath ToastEnabled -Value 0 -PropertyType DWord); $by = New-Work; $r = $by.Start((New-List 'string' @($exe)), 0, $true); $r.Quieted | Should -Be 0; $r.Until | Should -BeNullOrEmpty; $r.Silent | Should -BeFalse; $r.Plan | Should -BeFalse; Get-Class $child | Should -Be 'Normal'; [void]$by.Stop(); (Get-ItemProperty $keyPath).ToastEnabled | Should -Be 0
    }
    It 'lo que dejó a medias la versión de siempre lo deshace esta' {
        $toastKey = $keyPath; Mock Get-TweakValue { @{ Dato = 'otro' } }; Mock Test-CanQuiet { $name -eq 'nstrabajo' }; [void](Start-WorkMode @('C:\Otro\editor.exe') 0 $true); Get-Class $child | Should -Be 'BelowNormal'
        (New-Work).Stop() | Should -BeTrue; Get-Class $child | Should -Be 'Normal'; (Get-ItemProperty $keyPath).ToastEnabled | Should -BeNullOrEmpty
    }
}

Describe 'Permisos en C#' {
    BeforeAll {
        $consentPath = "Software\NitroSweepPermisosC-$PID"; $root = "HKCU:\$consentPath"; $realPlace = [Consent]::Place; [Consent]::Place = $consentPath
        function Add-Use([string]$place, [string]$value, $start, $stop) { $k = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey("$consentPath\$place"); if ($value) { $k.SetValue('Value', $value) }; if ($start) { $k.SetValue('LastUsedTimeStart', $start.ToFileTimeUtc(), 'QWord') }; if ($null -ne $stop) { $k.SetValue('LastUsedTimeStop', $(if ($stop -is [int]) { 0L } else { $stop.ToFileTimeUtc() }), 'QWord') }; $k.Dispose() }
        $day = [DateTime]::SpecifyKind([DateTime]'2026-12-20 10:00', 'Local'); Add-Use 'webcam' 'Allow'; Add-Use 'webcam\Empresa.VideoLlamada_abc' 'Allow' $day $day.AddHours(1); Add-Use 'webcam\NonPackaged' 'Allow'; Add-Use 'webcam\NonPackaged\C:#Prog#charla.exe' '' $day 0; Add-Use 'microphone\Otra_abc' 'Deny'
    }
    AfterAll { [Consent]::Place = $realPlace; Remove-Item $root -Recurse -Force }
    It 'lee lo mismo que el motor' {
        $app = New-Object AppInfo; $app.Package = 'Otra_abc'; $app.Name = 'Mi app'; $new = @([Consent]::Read((New-List 'AppInfo' @($app))) | ForEach-Object { "$($_.Kind)|$($_.Id)|$($_.Name)|$($_.Path)|$($_.Desktop)|$($_.Allowed)|$($_.Now)|$($_.Last)" })
        $new.Count | Should -Be 3; $new | Should -BeExactly @(Get-PermissionUse @([pscustomobject]@{ Paquete = 'Otra_abc'; Nombre = 'Mi app' }) | ForEach-Object { "$($_.Permiso)|$($_.Id)|$($_.Nombre)|$($_.Ruta)|$($_.Escritorio)|$($_.Permitido)|$($_.Ahora)|$($_.Ultima)" })
    }
    It 'quita y devuelve el acceso, y no escribe en otro lado' {
        [Consent]::Set('webcam', 'Empresa.VideoLlamada_abc', $false); (Get-ItemProperty "$root\webcam\Empresa.VideoLlamada_abc").Value | Should -Be 'Deny'; [Consent]::Set('webcam', 'Empresa.VideoLlamada_abc', $true); (Get-ItemProperty "$root\webcam\Empresa.VideoLlamada_abc").Value | Should -Be 'Allow'
        { [Consent]::Set('contacts', 'x', $false) } | Should -Throw; { [Consent]::Set('webcam', '..\otro', $false) } | Should -Throw; { [Consent]::Set('webcam', 'no-existe', $false) } | Should -Throw '*ya no está*'
    }
}

Describe 'Controladores viejos en C#' {
    It 'elige los mismos que el motor' {
        $rows = @(@('Red', 'NET', 2019), @('Red', 'NET', 2019), @('Sonido', 'MEDIA', 2016), @('Nueva', 'NET', 2025), @('De Windows', 'NET', 2006, 'Microsoft'), @('Virtual', 'NET', 2015, 'X', 'ROOT\NET'), @('Teclado', 'KEYBOARD', 2010), @('Antigua', 'DISPLAY', 1998), @('Placa', 'display', 2012, 'NVIDIA', 'PCI\VEN_10DE&X')); $now = [DateTime]'2026-12-24'
        $parts = foreach ($x in $rows) { , @($x[0], $x[1], $x[2], $(if ($x[3]) { $x[3] } else { 'Realtek' }), $(if ($x[4]) { $x[4] } else { 'PCI\VEN_10EC&X' })) }
        $old = @(Get-OldDrivers @($parts | ForEach-Object { [pscustomobject]@{ DeviceName = $_[0]; DeviceID = $_[4]; DeviceClass = $_[1]; DriverDate = [DateTime]"$($_[2])-01-10"; DriverVersion = '1.2'; DriverProviderName = $_[3] } }) 'x' $now)
        $new = [OldDrivers]::From((New-Tables @($parts | ForEach-Object { @{ DeviceName = $_[0]; DeviceID = $_[4]; DeviceClass = $_[1]; DriverDate = "$($_[2])0110000000.******+***"; DriverVersion = '1.2'; DriverProviderName = $_[3] } })), 'x', $now)
        $old.Count | Should -Be 3; @($new | ForEach-Object { "$($_.Name)|$($_.Id)|$($_.Maker)|$($_.Page)|$($_.Reason)" }) | Should -BeExactly @($old | ForEach-Object { "$($_.Nombre)|$($_.Id)|$($_.Marca)|$($_.Pagina)|$($_.Motivo)" })
    }
    It 'en esta PC encuentra los mismos' { @([OldDrivers]::Read() | ForEach-Object { "$($_.Name)|$($_.Reason)" } | Sort-Object) | Should -Be @(Get-OldDrivers | ForEach-Object { "$($_.Nombre)|$($_.Motivo)" } | Sort-Object) }
}

Describe 'Borrado seguro en C#' {
    BeforeEach { $place = New-Place 'borrar'; $by = New-Object Eraser $dataFolder }
    It 'borra los archivos y las carpetas, también los de solo lectura, y no entra en un enlace' {
        $other = New-Place 'ajeno'; [void](New-Text "$other\mio.txt"); [void](New-Folder "$other\vacia"); [void](New-Text "$place\a.txt" ('secreto' * 1000)); [void](New-Text "$place\sub\b.txt"); [IO.File]::SetAttributes("$place\sub\b.txt", 'ReadOnly'); [void](New-Text "$place\vacio.txt" ''); New-Junction "$place\enlace" $other
        $r = $by.Run([string[]]@($place), $null); $r.Failed | ForEach-Object { "$($_.Path) $($_.Reason)" } | Should -BeNullOrEmpty; $r.Done | Should -Be 3; [IO.Directory]::Exists("$place\sub") | Should -BeFalse; [IO.File]::Exists("$other\mio.txt") | Should -BeTrue; [IO.Directory]::Exists("$other\vacia") | Should -BeTrue
        [IO.Directory]::Delete("$place\enlace"); [IO.Directory]::Exists($place) | Should -BeTrue; [void]$by.Run([string[]]@($place), $null); [IO.Directory]::Exists($place) | Should -BeFalse
    }
    It 'lo que está en uso queda y lo dice' { [void](New-Text "$place\a.txt" 'xx'); $lock = [IO.File]::Open("$place\a.txt", 'Open', 'Read', 'None'); try { $r = $by.Run([string[]]@($place), $null) } finally { $lock.Dispose() }; $r.Done | Should -Be 0; $r.Failed[0].Reason | Should -BeLike '*usando*'; [IO.File]::Exists("$place\a.txt") | Should -BeTrue }
    It 'rechaza lo mismo que el motor' {
        foreach ($path in 'C:\', 'C:\Windows', 'C:\Windows\notepad.exe', 'C:\Program Files', 'C:\Program Files\Common Files', 'C:\Program Files (x86)\Common Files', 'C:\no-existe-nunca', $env:ProgramData, [Environment]::GetFolderPath('MyDocuments'), [Environment]::GetFolderPath('UserProfile'), $env:LOCALAPPDATA, $dataFolder, $place) { $by.Block($path) | Should -Be "$(Get-EraseBlock $path)" -Because $path }
        $by.Block('C:\Windows') | Should -Not -BeNullOrEmpty; $by.Block([Environment]::GetFolderPath('MyDocuments')) | Should -Not -BeNullOrEmpty; $by.Block((New-Text "$dataFolder\ajustes-copia.json")) | Should -Not -BeNullOrEmpty; $by.Block($place) | Should -BeNullOrEmpty
    }
    It 'en un SSD o un disco que no conoce no lo promete' { $drives = New-List 'DriveState' @((New-Drive 'D' 'Disco rígido'), (New-Drive 'C' 'SSD')); [Eraser]::Sure([string[]]@('D:\a'), $drives) | Should -BeTrue; [Eraser]::Sure([string[]]@('D:\a', 'C:\b'), $drives) | Should -BeFalse; [Eraser]::Sure([string[]]@('F:\a'), $drives) | Should -BeFalse }
}

Describe 'Ordenar una carpeta en C#' {
    BeforeEach {
        $place = New-Place 'bajadas'; $old = (Get-Date).AddDays(-3); $by = New-Object Tidier $dataFolder; if ([IO.File]::Exists($tidyFile)) { [IO.File]::Delete($tidyFile) }
        foreach ($name in 'foto.JPG', 'tema.mp3', 'texto.pdf', 'raro.xyz', 'juego.lnk', 'bajando.crdownload', 'recien.zip', 'oculto.txt') { [void](New-Text "$place\$name" $name); if ($name -ne 'recien.zip') { [IO.File]::SetCreationTime("$place\$name", $old); [IO.File]::SetLastWriteTime("$place\$name", $old) } }; [IO.File]::SetAttributes("$place\oculto.txt", 'Hidden')
    }
    It 'propone lo mismo que el motor, por tipo y por mes' { foreach ($month in $false, $true) { $new = @($by.Plan($place, $month, (Get-Date)) | ForEach-Object { "$($_.Name)|$($_.From)|$($_.Place)|$($_.To)|$($_.Bytes)|$($_.Date)" }); $new.Count | Should -Be 4; $new | Should -BeExactly @(Get-TidyPlan $place $month | ForEach-Object { "$($_.Nombre)|$($_.Desde)|$($_.Lugar)|$($_.Hasta)|$($_.Bytes)|$($_.Fecha)" }) }; { $by.Plan('C:\Windows', $false, (Get-Date)) } | Should -Throw }
    It 'mueve, no pisa nada y se deshace entero' {
        [void](New-Text "$place\Imágenes\foto.JPG" 'otra'); $by.Run($place, $by.Plan($place, $true, (Get-Date)), $null).Done | Should -Be 4; $by.Undo($by.History()[0].Id, $null).Done | Should -Be 4
        [void]$by.Run($place, $by.Plan($place, $false, (Get-Date)), $null); [IO.File]::ReadAllText("$place\Imágenes\foto.JPG") | Should -Be 'otra'; [IO.File]::ReadAllText("$place\Imágenes\foto (2).JPG") | Should -Be 'foto.JPG'; @(Get-TidyHistory).Count | Should -Be 1
        $r = $by.Undo($by.History()[0].Id, $null); $r.Done | Should -Be 4; $r.Failed | Should -Be 0; foreach ($name in 'foto.JPG', 'tema.mp3', 'texto.pdf', 'raro.xyz') { [IO.File]::ReadAllText("$place\$name") | Should -Be $name }
        [IO.Directory]::Exists("$place\Música") | Should -BeFalse; [IO.File]::Exists("$place\Imágenes\foto.JPG") | Should -BeTrue; $by.History().Count | Should -Be 0
    }
    It 'lo que borraste después no frena el resto, y deshace lo que ordenó la versión de siempre' { [void](Invoke-Tidy $place @(Get-TidyPlan $place $false) $null); [IO.File]::Delete("$place\Música\tema.mp3"); $r = $by.Undo($by.History()[0].Id, $null); $r.Done | Should -Be 3; $r.Gone | Should -Be 1 }
}

Describe 'Tareas programadas en C#' {
    BeforeAll { function New-Task($what, $time, $days, $date = '', $made = '2026-12-01', $last = $null) { @{ Id = [guid]::NewGuid().ToString('N'); Que = $what; Hora = $time; Dias = [object[]]@($days); Dia = $date; Creada = ([DateTime]$made).ToString('o'); Ultima = $last } } }
    It 'toca, es la próxima y se lee igual que en el motor' {
        $tasks = @((New-Task 'Limpiar' '22:30' (0..6)), (New-Task 'Apagar' '22:30' (0..6)), (New-Task 'Suspender' '10:00' (1..5)), (New-Task 'Limpiar' '10:00' (0..6) '' '2026-12-01' '2026-12-24T10:00:30'), (New-Task 'Limpiar' '10:00' @(1)), (New-Task 'Limpiar' '10:00' @(4, 0)), (New-Task 'Limpiar' '10:00' (0..6) '' '2026-12-24 11:00'), (New-Task 'Limpiar' 'mal' (0..6)), (New-Task 'Apagar' '10:00' @() '2026-12-24'), (New-Task 'Partidas' '9:05' @() '2027-01-02'))
        $count = 0; foreach ($task in $tasks) { foreach ($now in '2026-12-24 10:00', '2026-12-24 10:05', '2026-12-24 11:01', '2026-12-24 22:29', '2026-12-24 22:31', '2026-12-24 22:50', '2026-12-25 03:00', '2026-12-25 08:00', '2027-01-02 09:06') { $when = [DateTime]$now; $count++; [Chores]::Due($task, $when) | Should -Be (Test-TaskDue $task $when); [Chores]::Next($task, $when) | Should -Be (Get-TaskNext $task $when) }; [Chores]::Days($task) | Should -BeExactly (Format-TaskDays $task) }; $count | Should -Be 90
        [Chores]::Due($tasks[0], [DateTime]'2026-12-24 22:31') | Should -BeTrue; [Chores]::Due($tasks[1], [DateTime]'2026-12-24 22:50') | Should -BeFalse
    }
    It 'se guarda sin perder los otros ajustes, corre una vez y la de un solo día se va de la lista' {
        Save-Settings @{ UmbralGB = 33 }; [Chores]::Add($dataFolder, 'Limpiar', '10:00', [int[]](0..6), ''); [Chores]::Add($dataFolder, 'Apagar', '10:00', [int[]]@(), '2026-12-24'); $settings = Get-Settings; @($settings.Tareas).Count | Should -Be 2; $settings.UmbralGB | Should -Be 33
        foreach ($t in $settings.Tareas) { $t.Creada = '2026-12-01T00:00:00' }; Save-Settings $settings; [Chores]::Take($dataFolder, [DateTime]'2026-12-24 09:59').Count | Should -Be 0; [Chores]::Take($dataFolder, [DateTime]'2026-12-24 10:01') -join ',' | Should -Be 'Limpiar,Apagar'
        [Chores]::Take($dataFolder, [DateTime]'2026-12-24 10:02').Count | Should -Be 0; $left = @((Get-Settings).Tareas); $left.Count | Should -Be 1; $left[0].Que | Should -Be 'Limpiar'; [Chores]::Remove($dataFolder, $left[0].Id); @((Get-Settings).Tareas | Where-Object { $_ }).Count | Should -Be 0; (Get-Settings).UmbralGB | Should -Be 33
    }
}

Describe 'Informe mensual en C#' {
    It 'escribe la misma página que el motor' {
        $now = [DateTime]'2026-12-24 15:30'; $new = New-Object MonthData; $new.Date = $now; $culture = [Globalization.CultureInfo]::CurrentCulture
        foreach ($i in 0..5) { $m = New-Object HistoryData+Month; $m.When = ([DateTime]'2026-07-01').AddMonths($i); $m.Bytes = $i * 1.7GB; $new.Freed.Add($m) }; $unit = New-Object MonthUnit; $unit.Name = 'C:'; $unit.Free = 50GB; $unit.Total = 500GB; $new.Units.Add($unit)
        $boot = New-Object BootReport; $boot.Date = [DateTime]'2026-12-23'; $boot.Seconds = 41; $boot.Before = 60; $boot.Now = 42; $new.Boot = $boot; $heat = New-Object HeatReport; $h = New-Object HeatMonth; $h.Month = [DateTime]'2026-12-01'; $h.Degrees = 70; $h.Max = 81; $heat.Months.Add($h); $new.Heat = $heat
        foreach ($wear in 7, $null) { $d = New-Object DiskState; $d.Name = 'Disco <uno> & "dos"'; $d.Kind = 'SSD'; $d.State = 'Bien'; if ($wear) { $d.Wear = $wear }; $new.Discs.Add($d) }; foreach ($pair in @('Juego', 95, 60), @('Sin medir', 40, 0), @('Corto', 10, 60)) { $g = New-Object GameHistory; $g.Name = $pair[0]; $g.Minutes = $pair[1]; $g.Fps = $pair[2]; $g.Text = 'Anda como siempre'; $new.Played.Add($g) }
        $tests = @(@{ Fecha = '2026-12-01T00:00:00'; Nucleo = 100.0; Todos = 600.0; Memoria = 10.0; Lectura = 200; Escritura = 400; Sueltas = 9000 }, @{ Fecha = '2026-12-20T00:00:00'; Nucleo = 130.0; Todos = 700.0; Memoria = 11.5; Lectura = 0; Escritura = 400; Sueltas = 9000 }); $new.Speed = [SpeedBook]::Report((New-Tables $tests), (New-Object 'Collections.Generic.List[DatedChange]'))
        $old = @{ Fecha = $now; Liberado = @($new.Freed | ForEach-Object { [pscustomobject]@{ Mes = $_.When; Bytes = $_.Bytes } }); Unidades = @([pscustomobject]@{ Nombre = 'C:'; Libre = 50GB; Total = 500GB }); Arranque = [pscustomobject]@{ Fecha = $boot.Date; Segundos = 41; Antes = 60; Ahora = 42 }; Calor = [pscustomobject]@{ Meses = @([pscustomobject]@{ Mes = $h.Month; Grados = 70; Max = 81 }) }
            Discos = @($new.Discs | ForEach-Object { [pscustomobject]@{ Nombre = $_.Name; Tipo = $_.Kind; Estado = $_.State; Desgaste = $_.Wear } }); Juegos = @($new.Played | ForEach-Object { [pscustomobject]@{ Nombre = $_.Name; Minutos = $_.Minutes; Fps = $_.Fps; Texto = $_.Text } }); Velocidad = Get-SpeedReport $tests @() }
        $flat = { param($text) $text.Replace("`r`n", "`n").Trim() }; & $flat $new.Page() | Should -BeExactly (& $flat (ConvertTo-MonthPage $old)); $new.Page() | Should -BeLike '*&lt;uno&gt;*'
    }
    It 'sin datos también se arma, y con los de verdad de esta PC' { (New-Object MonthData).Page() | Should -BeLike '*</html>'; [MonthData]::Read($dataFolder).Page() | Should -BeLike '*Espacio libre*' }
}
