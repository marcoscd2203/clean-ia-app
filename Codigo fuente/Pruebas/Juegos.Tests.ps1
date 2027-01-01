# Los juegos en C# contra los del motor (Pester 5, Windows PowerShell 5.1). No cambia Windows, no pide permisos y solo frena a los dos procesos que abre.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) { Add-Type -Path (& (Join-Path $source 'Fuentes.ps1')) -ReferencedAssemblies System.Windows.Forms, System.Drawing }
    if (-not ('ServidorFalso' -as [type])) { Add-Type -Path (Join-Path $PSScriptRoot 'ServidorFalso.cs') }
    foreach ($file in 'Motor', 'Aplicaciones', 'Optimizar', 'Asistente', 'Diagnostico', 'Herramientas', 'Cuidado', 'Utiles') { . (Join-Path $source "$file.ps1") }
    $dataFolder = Join-Path $TestDrive 'datos'; [void][IO.Directory]::CreateDirectory($dataFolder)
    $names = @{ settingsFile = 'ajustes'; tweaksFile = 'optimizar'; optimizerFile = 'optimizador'; loadFile = 'carga'; fpsFile = 'fps'; gameLogFile = 'partidas'; gameFile = 'juego'; historyFile = 'historial' }
    foreach ($key in $names.Keys) { Set-Variable $key (Join-Path $dataFolder "$($names[$key]).json") }
    $logFile = Join-Path $dataFolder 'registro.log'; $errorFile = Join-Path $dataFolder 'errores.log'
    function Clear-Data { foreach ($file in [IO.Directory]::GetFiles($dataFolder)) { [IO.File]::Delete($file) } }
    function New-ListOf([string]$type, $items) { $list = New-Object "Collections.Generic.List[$type]"; foreach ($item in $items) { $list.Add($item) }; , $list }
    function New-One([string]$type, $with) { $one = New-Object $type; foreach ($name in $with.Keys) { $one.$name = $with[$name] }; $one }
    function Save-Options($more) { $all = Get-Settings; foreach ($name in $more.Keys) { $all[$name] = $more[$name] }; Save-Settings $all }
    $none = New-ListOf 'string' @()
}

Describe 'Qué es un juego' {
    BeforeEach { Clear-Data }
    It 'reconoce, nombra y ubica lo mismo que el motor' {
        $folder = Join-Path $TestDrive 'raro'; [void][IO.Directory]::CreateDirectory($folder)
        Save-Options @{ JuegosSi = @('E:\raro\chrome.exe'); JuegosNo = @('D:\SteamLibrary\steamapps\common\Negado\'); JuegosOcultos = @('e:\quitado\') }
        $paths = 'D:\SteamLibrary\steamapps\common\Un Juego\bin\juego.exe', 'C:\XboxGames\Otro\Content\otro.exe', 'E:\Juegos\indie\indie.exe', 'E:\viejo\conocido.exe', 'C:\Program Files\Google\Chrome\Application\chrome.exe', 'C:\Windows\System32\mstsc.exe', 'C:\Program Files (x86)\Epic Games\Launcher\Portal\EpicGamesLauncher.exe',
            'D:\SteamLibrary\steamapps\common\wallpaper_engine\wallpaper64.exe', '', 'E:\raro\chrome.exe', 'D:\SteamLibrary\steamapps\common\Negado\a\x.exe', 'E:\quitado\juego.exe', 'C:\Ejemplo\ShareX.exe', 'C:\Riot Games\VALORANT\live\v.exe', 'C:\Riot Games\Riot Client\r.exe', 'E:\GOG Galaxy\Games\Uno\u.exe'
        $settings = Get-Settings; $mine = [Options]::Read($dataFolder); $known = New-ListOf 'string' @('E:\viejo\conocido.exe')
        foreach ($path in $paths) {
            foreach ($full in $true, $false) { [Games]::Is($path, $full, $mine, $known) | Should -Be (Test-IsGame $path $full $settings @('E:\viejo\conocido.exe')) -Because "$path $full" }
            if ($path) { [Games]::FolderOf($path) | Should -Be (Get-GameFolder $path); [Games]::NameOf($path) | Should -Be (Get-GameName $path) }
        }
        [Games]::NameOf("$env:SystemRoot\notepad.exe") | Should -Be (Get-GameName "$env:SystemRoot\notepad.exe"); @([Games]::Known()) | Should -Be @(Get-KnownGames)
    }
    It 'la lista, quitar, volver, agregar y marcar dejan lo mismo' {
        $folder = Join-Path $TestDrive 'mio'; [void][IO.Directory]::CreateDirectory($folder); $exe = "$folder\mijuego.exe"; [IO.File]::WriteAllText($exe, 'x'); $steam = 'D:\SteamLibrary\steamapps\common\Prueba'
        Write-Json $gameLogFile @{ 'd:\steamlibrary\steamapps\common\prueba\' = @{ Nombre = 'P'; Ruta = "$steam\p.exe"; Ultima = '2026-12-20T10:00:00.0000000'; Minutos = 95 } }
        $old = @([pscustomobject]@{ Nombre = 'Prueba'; SteamId = '1'; Carpeta = $steam; UltimoUso = [DateTime]'2026-11-01' }, [pscustomobject]@{ Nombre = 'Proton 9'; SteamId = '2'; Carpeta = 'D:\x'; UltimoUso = $null })
        $new = [AppInfo[]]@($old | ForEach-Object { $one = New-One 'AppInfo' @{ Name = $_.Nombre; SteamId = $_.SteamId; Folder = $_.Carpeta }; if ($_.UltimoUso) { $one.LastUse = $_.UltimoUso }; $one })
        $same = { foreach ($all in $true, $false) { @([Games]::List($dataFolder, $new, $all) | ForEach-Object { "$($_.Name)|$($_.Path)|$($_.From)|$($_.Last)|$($_.Minutes)|$($_.On)|$($_.Folder)|$($_.Hidden)" }) | Should -Be @(Get-GameList $old -Todos:$all | ForEach-Object { "$($_.Nombre)|$($_.Ruta)|$($_.Origen)|$($_.Ultima)|$($_.Minutos)|$($_.Activo)|$($_.Carpeta)|$($_.Oculto)" }) } }
        & $same; [Games]::Add($dataFolder, $exe); [Games]::Add($dataFolder, $exe); @((Get-Settings).JuegosSi).Count | Should -Be 1; & $same
        $key = "$folder\".ToLowerInvariant(); [Games]::Hide($dataFolder, $key, $true); [Games]::Hide($dataFolder, $key, $true); @((Get-Settings).JuegosOcultos).Count | Should -Be 1; & $same
        [Games]::Is($exe, $true, [Options]::Read($dataFolder), $none) | Should -BeFalse; [Games]::Hide($dataFolder, $key, $false); & $same
        [Games]::Mark($dataFolder, "$steam\", $false); & $same; @([Games]::List($dataFolder, $new, $false) | Where-Object { $_.Name -eq 'Prueba' })[0].On | Should -BeFalse; [Games]::Mark($dataFolder, "$steam\", $true); & $same; [IO.File]::Exists($exe) | Should -BeTrue
    }
    It 'el perfil de un juego se guarda y se lee en las dos partes' {
        $path = 'D:\steamapps\common\Uno\u.exe'; $show = { param($p) "$($p.Cerrar)|$($p.Dejar)|$($p.Plan)|$($p.Propio)|$($p.Fuerte)|$($p.Pantalla)|$($p.Vent)|$($p.Metricas)" }; $mine = { $p = [GameProfile]::Read([Options]::Read($dataFolder), $path); "$($p.Close)|$($p.Leave)|$($p.Plan)|$($p.Own)|$($p.Hard)|$($p.Screen)|$($p.Fans)|$($p.Panel)" }
        & $mine | Should -Be (& $show (Get-GameProfile $path)); Save-GameProfile $path @('a', 'b') @('c') $false @{ Fuerte = $true; Pantalla = $true; Vent = 'p60'; Metricas = 'fps' }; & $mine | Should -Be (& $show (Get-GameProfile $path))
        $p = [GameProfile]::Read([Options]::Read($dataFolder), $path); $p.Plan = $true; $p.Fans = 'p100'; $p.Save($dataFolder, $path); & $mine | Should -Be (& $show (Get-GameProfile $path)); (Get-GameProfile $path).Vent | Should -Be 'p100'
        (New-Object GameProfile).Save($dataFolder, $path); (Get-GameProfile $path).Propio | Should -BeFalse; & $mine | Should -Be (& $show (Get-GameProfile $path)); [GameProfile]::Read([Options]::Read($dataFolder), '').Plan | Should -BeTrue
    }
    It 'los programas para cerrar y los ajustes que faltan son los mismos' {
        Save-Options @{ CerrarAlJugar = @('noexiste') }; @([Games]::ToClose([Options]::Read($dataFolder)) | ForEach-Object { "$($_.Process)|$($_.Name)|$($_.Chosen)" } | Sort-Object) | Should -Be @(Get-GameCloseChoices | ForEach-Object { "$($_.Proceso)|$($_.Nombre)|$($_.Elegido)" } | Sort-Object)
        @([Games]::Missing($dataFolder) | ForEach-Object Id) | Should -Be @(Get-GamePreparation | ForEach-Object Id); [Games]::TwoCards() | Should -Be (Test-TwoCards); [GameMode]::OnBattery() | Should -Be (Test-OnBattery); [Games]::Gpu('Q:\nada.exe') | Should -Be 0
    }
}

Describe 'Modo juego' {
    BeforeAll {
        $folder = Join-Path $TestDrive 'modo'; foreach ($name in 'juego', 'fondo') { [void][IO.Directory]::CreateDirectory("$folder\$name"); [IO.File]::Copy("$env:SystemRoot\System32\PING.EXE", "$folder\$name\$name.exe") }
        # Un plan de mentira: el de la PC no se toca.
        $script:board = @{ Plan = ''; Energia = '' }; $exe = "$folder\juego\juego.exe"
        function New-Mode { $m = New-Object GameMode $dataFolder; $m.Touch = $false; $m.Get = [Func[string, string]] { param($kind) $script:board[$kind] }; $m.Set = [Action[string, string]] { param($kind, $data) $script:board[$kind] = $data }; $m.CanQuiet = [Func[string, string, string, bool]] { param($name, $path, $game) $name -eq 'fondo' }; $m.Battery = [Func[bool]] { $false }; $m.Asks = [Func[bool]] { $true }; $m.HasHigh = [Func[bool]] { $script:high }; $m }
    }
    BeforeEach {
        Clear-Data; $script:board = @{ Plan = '381b4222-f694-41f0-9685-ff5bb260df2e'; Energia = '00000000-0000-0000-0000-000000000000' }; $script:high = $true
        $script:game = Start-Process $exe '-n 120 127.0.0.1' -PassThru -WindowStyle Hidden; $script:other = Start-Process "$folder\fondo\fondo.exe" '-n 120 127.0.0.1' -PassThru -WindowStyle Hidden; $game.PriorityClass = 'Normal'; $other.PriorityClass = 'Normal'
    }
    AfterEach { foreach ($process in $script:game, $script:other) { if (-not $process.HasExited) { $process.Kill(); $process.WaitForExit() } } }
    It 'frena el de fondo, no toca el juego, y lo que anota lo entiende el motor' {
        $before = [GameBooster]::Shape($other.Id); $mine = [GameBooster]::Shape($game.Id); $mode = New-Mode; $done = $mode.Start($game.Id, $exe, $false, $false); $other.Refresh(); $game.Refresh()
        $done.Quieted | Should -Be 1; $done.Plan | Should -BeTrue; $done.Cores | Should -Be @([GameBooster]::SpareCores()).Count; $done.Say() | Should -BeLike 'Frené 1 programa*Al salir vuelve todo a como estaba.'
        $other.PriorityClass | Should -Be 'BelowNormal'; $game.PriorityClass | Should -Be 'Normal'; [GameBooster]::Shape($game.Id) | Should -Be $mine; $script:board.Plan | Should -Be '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
        $r = Get-GameSummary (Read-Json $gameFile $null); "$($r.Id)|$($r.Ruta)|$($r.Nombre)|$($r.Frenados)|$($r.Plan)|$($r.Nucleos)|$($r.Exigente)" | Should -Be "$($done.Id)|$($done.Path)|$($done.Name)|$($done.Quieted)|$($done.Plan)|$($done.Cores)|$($done.Demanding)"
        $mode.Start($game.Id, $exe, $false, $false).Quieted | Should -Be 1; $end = $mode.Stop(); $end.Path | Should -Be $exe; $other.Refresh(); $other.PriorityClass | Should -Be 'Normal'; [GameBooster]::Shape($other.Id) | Should -Be $before
        $script:board.Plan | Should -Be '381b4222-f694-41f0-9685-ff5bb260df2e'; [IO.File]::Exists($gameFile) | Should -BeFalse; $mode.Stop() | Should -BeNullOrEmpty; (Get-GameEntry $exe).Ruta | Should -Be $exe
    }
    It 'lo que empezó el motor lo termina la ventana nueva' {
        $gameShells = '^$'; Mock Test-CanQuiet { $name -eq 'fondo' }; Mock Get-TweakValue { @{ Dato = $script:board[$item.Tipo] } }; Mock Set-TweakValue { $script:board[$item.Tipo] = $item.Dato }; Mock Get-PcProfile { @{ Planes = @{ '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c' = 'x' } } }; Mock Test-OnBattery { $false }; Mock Test-ElevationPrompt { $true }
        $old = Start-GameMode $game.Id $exe; $other.Refresh(); $other.PriorityClass | Should -Be 'BelowNormal'; $mode = New-Mode; $now = $mode.Repair(); "$($now.Name)|$($now.Quieted)|$($now.Cores)|$($now.Plan)" | Should -Be "$($old.Nombre)|$($old.Frenados)|$($old.Nucleos)|$($old.Plan)"
        $game.Kill(); $game.WaitForExit(); $mode.Repair() | Should -BeNullOrEmpty; $other.Refresh(); $other.PriorityClass | Should -Be 'Normal'; $script:board.Plan | Should -Be '381b4222-f694-41f0-9685-ff5bb260df2e'
    }
    It 'respeta un plan propio, el que cambies durante la partida y el modo de energía de las portátiles' {
        $own = '4e9c9904-0000-0000-0000-dd80a9a4ab47'; $script:board.Plan = $own; $mode = New-Mode; $mode.Start($game.Id, $exe, $true, $false).Plan | Should -BeFalse; [void]$mode.Stop(); $script:board.Plan | Should -Be $own
        $script:board.Plan = '381b4222-f694-41f0-9685-ff5bb260df2e'; [void]$mode.Start($game.Id, $exe, $true, $false); $script:board.Plan = 'a1841308-3541-4fab-bc81-f71556f20b4a'; [void]$mode.Stop(); $script:board.Plan | Should -Be 'a1841308-3541-4fab-bc81-f71556f20b4a'
        $script:high = $false; $script:board.Plan = '381b4222-f694-41f0-9685-ff5bb260df2e'; $mode.Start($game.Id, $exe, $true, $false).Mode | Should -BeTrue; $script:board.Energia | Should -Be 'ded574b5-45a0-4f42-8737-46345c09c238'; [void]$mode.Stop(); $script:board.Energia | Should -Be '00000000-0000-0000-0000-000000000000'
    }
    It 'el que elegiste no tocar queda como estaba' { $p = New-Object GameProfile; $p.Leave.Add('fondo'); $p.Save($dataFolder, $exe); $mode = New-Mode; $mode.Start($game.Id, $exe, $false, $false).Quieted | Should -Be 0; [void]$mode.Stop(); $other.Refresh(); $other.PriorityClass | Should -Be 'Normal' }
    It 'donde la medición dio peor no toca nada, y otra medición lo cambia' {
        $note = { param($with, $days) @{ Fecha = (Get-Date).AddDays($days).ToString('o'); Nombre = [Games]::NameOf($exe); Sin = 100; Con = $with; SinBajo = 60; ConBajo = 60 } }; $plan = $script:board.Plan; $mode = New-Mode
        Write-Json $fpsFile @{ Pruebas = @((& $note 120 -9), (& $note 90 -2)) }; $done = $mode.Start($game.Id, $exe, $false, $false); $done.Resting | Should -BeTrue; $done.Quieted | Should -Be 0; $done.Name | Should -Be ([Games]::NameOf($exe)); $done.Say() | Should -BeLike 'Medí este juego*'
        [void]$mode.Start($game.Id, $exe, $false, $true); $other.Refresh(); $other.PriorityClass | Should -Be 'Normal'; $script:board.Plan | Should -Be $plan; $mode.Repair().Resting | Should -BeTrue
        # Para medir se pone igual; si después da mejor, vuelve a usarse en la misma partida.
        $mode.Start($game.Id, $exe, $false, $false, $true).Quieted | Should -Be 1; [void]$mode.Stop(); [void]$mode.Start($game.Id, $exe, $false, $false); Write-Json $fpsFile @{ Pruebas = @((& $note 90 -2), (& $note 120 0)) }
        $again = $mode.Start($game.Id, $exe, $false, $false); $again.Resting | Should -BeFalse; $again.Quieted | Should -Be 1; $mode.Stop().Path | Should -Be $exe; $other.Refresh(); $other.PriorityClass | Should -Be 'Normal'; $script:board.Plan | Should -Be $plan
    }
    It 'para medir hace todo menos cerrar programas, y reparte los tramos parejos' {
        Write-Json $settingsFile @{ CerrarAlJugar = @('fondo') }; $mode = New-Mode; $done = $mode.Start($game.Id, $exe, $false, $false, $true); $done.Quieted | Should -Be 1; $done.Closed | Should -Be 0; (Read-Json $gameFile $null).Entero | Should -BeTrue; [void]$mode.Stop()
        $places = @{ $true = 0; $false = 0 }; for ($i = 0; $i -lt [FpsMeter]::Order.Count; $i++) { $places[[FpsMeter]::Order[$i]] += $i }; $places[$true] | Should -Be $places[$false]
    }
    It 'pide memoria solo si se está por llenar, y una vez a cada programa' {
        $entry = New-Object Collections.Hashtable ([StringComparer]::CurrentCultureIgnoreCase); $entry['Id'] = $other.Id; $entry['Inicio'] = [string][GameBooster]::BornAt($other.Id); $list = New-ListOf 'Collections.Hashtable' @($entry)
        [GameMode]::Trim($list, 50, 80) | Should -Be 0; $entry['Vaciado'] | Should -BeNullOrEmpty; [void][GameMode]::Trim($list, 90, 80); $entry['Vaciado'] | Should -BeTrue; $at = $entry['VaciadoEn']; [GameMode]::Trim($list, 90, 80) | Should -Be 0; $entry['VaciadoEn'] | Should -Be $at
        $entry['VaciadoEn'] = (Get-Date).AddMinutes(-30).ToString('o'); $at = $entry['VaciadoEn']; [void][GameMode]::Trim($list, 90, 80); $entry['VaciadoEn'] | Should -Not -Be $at; $other.HasExited | Should -BeFalse
    }
    It 'terminar una partida conserva lo aprendido del juego' {
        $key = (Get-GameFolder $exe).ToLowerInvariant(); Write-Json $gameLogFile @{ $key = @{ Nombre = 'Juego'; Ruta = $exe; Ultima = '2026-12-01T00:00:00'; Minutos = 9; Exigente = $true; Mejora = @{ Fps = 40; Despues = 60 }; Partidas = @(@{ Fps = 50; Minutos = 20 }) } }
        Write-Json $gameFile @{ Id = 0; Ruta = $exe; Nombre = 'Juego'; Desde = (Get-Date).AddMinutes(-12).ToString('o'); Plan = 'x'; PlanPuesto = ''; Procesos = @() }; (New-Mode).Stop().Minutes | Should -Be 12; $entry = Get-GameEntry $exe; $entry.Minutos | Should -Be 21; $entry.Exigente | Should -BeTrue; $entry.Mejora.Despues | Should -Be 60; @($entry.Partidas).Count | Should -Be 1
    }
    It 'con permiso solo se paran esos tres servicios y solo se graba en su carpeta' {
        $place = Join-Path $TestDrive 'pedido'; [void][IO.Directory]::CreateDirectory($place)
        foreach ($case in @('juego-servicios', '{"Lista":[{"Servicio":"WinDefend","Parar":true}]}', 'Servicio no permitido.'), @('fps-permiso', '{"Lista":[{"Ruta":"C:\\Windows\\fps\\x"}]}', 'Carpeta no permitida.')) {
            [IO.File]::WriteAllText("$place\lista.json", $case[1]); $hash = (Get-FileHash "$place\lista.json").Hash; [Raised]::Run(@('--permiso', $case[0], $place, $hash)) | Should -Be 0; ([IO.File]::ReadAllText("$place\resultado.json") | ConvertFrom-Json).Errores | Should -Be $case[2]
        }
    }
}

Describe 'La placa de video' {
    It 'le pide a ComfyUI que suelte el modelo solo si está libre' {
        $server = New-Object ServidorFalso
        try {
            $ports = [int[]]@($server.Port); $free = { @($server.Requests | Where-Object { $_ -like '*/free*' }).Count }; $server.Answers['/queue'] = '{"queue_running": [], "queue_pending": []}'; $server.Answers['/free'] = '{}'; [VideoRoom]::Release(1, 'python', $ports) | Should -BeTrue; & $free | Should -Be 1
            $server.Answers['/queue'] = '{"queue_running": [[1, "a"]], "queue_pending": []}'; [VideoRoom]::Release(1, 'python', $ports) | Should -BeFalse; $server.Answers['/queue'] = '{"hola": 1}'; [VideoRoom]::Release(1, 'python', $ports) | Should -BeFalse; & $free | Should -Be 1
        } finally { $server.Dispose() }
    }
    It 'un modelo está sin usar recién a los veinte minutos sin trabajar' {
        $seen = New-Object 'Collections.Generic.Dictionary[string,VideoRoom+Seen]'; $start = [DateTime]'2026-12-29 10:00'; $use = { param($seconds) , (New-ListOf 'IdleModel' @(New-One 'IdleModel' @{ Id = 7; Name = 'python'; Seconds = $seconds; Born = '1' })) }
        foreach ($case in @(0, 100, 0), @(10, 101, 0), @(21, 101.5, 1), @(23, 160, 0)) { [VideoRoom]::Idle($seen, $start.AddMinutes($case[0]), (& $use $case[1])).Count | Should -Be $case[2] }; [VideoRoom]::Idle($seen, $start.AddMinutes(25), (New-ListOf 'IdleModel' @())).Count | Should -Be 0; $seen.Count | Should -Be 0
    }
    It 'los que ocupan la placa son los mismos' { $use = [GameBooster]::VideoUse(); foreach ($total in 8GB, 1GB) { @([VideoRoom]::Hogs('?:\', $use, $total) | ForEach-Object { "$($_.Id) $($_.Name) $($_.Bytes)" }) | Should -Be @(Get-VideoHogs '?:\' $use $total | ForEach-Object { "$($_.Id) $($_.Nombre) $($_.Bytes)" }) } }
}

Describe 'Cómo anduvo y qué corregir' {
    BeforeAll {
        $exe = 'C:\Games\steamapps\common\Juego Lento\lento.exe'; $key = (Get-GameFolder $exe).ToLowerInvariant()
        function New-Look([double]$fps, [double]$low, [int]$card = 60, [int]$memory = 50, [double]$others = 0, $more = @{}) { $m = @{ Fps = $fps; Bajo = $low; Placa = $card; Memoria = $memory; Fondo = $others; Disco = 0; Grados = 65; Hz = 144; Usual = 0; Video = 0 }; foreach ($n in $more.Keys) { $m[$n] = $more[$n] }; $m }
        function To-Look($m) { New-One 'GameLook' @{ Fps = $m.Fps; Low = $m.Bajo; Card = $m.Placa; Memory = $m.Memoria; Others = $m.Fondo; Disk = $m.Disco; Degrees = $m.Grados; Hz = [int]$m.Hz; Usual = $m.Usual; Video = $m.Video } }
        function Set-Game($more = @{}) { Clear-Data; $entry = @{ Nombre = 'Juego Lento'; Ruta = $exe; Ultima = (Get-Date).ToString('o'); Minutos = 30 }; foreach ($name in $more.Keys) { $entry[$name] = $more[$name] }; Write-Json $gameLogFile @{ $key = $entry } }
        function New-Tuning([bool]$asks = $false) {
            $t = New-Object GameTuning $dataFolder; $t.Asks = [Func[bool]]([scriptblock]::Create("`$$asks")); $script:applied = 0
            $state = { param($id, $admin, $status, $changed) $one = New-Object TweakState; $one.Id = $id; $one.Admin = $admin; $one.State = $status; $one.Changed = $changed; $one.Name = "Nombre $id"; $one.What = 'q'; $one }
            $script:left = New-ListOf 'TweakState' @((& $state 'grabacion' $false 'Opcional' $false), (& $state 'gpu' $true 'Opcional' $false)); $script:every = New-ListOf 'TweakState' @((& $state 'modo-juego' $false 'Bien' $true), (& $state 'gpu' $true 'Opcional' $false)); $t.Missing = [Func[Collections.Generic.List[TweakState]]] { , $script:left }; $t.States = [Func[Collections.Generic.List[TweakState]]] { , $script:every }
            $done = { param($ids) $script:applied++; , (New-ListOf 'TweakResult' @($ids | ForEach-Object { New-One 'TweakResult' @{ Id = $_; Name = "Ajuste $_" } })) }; $t.Apply = [Func[Collections.Generic.List[string], Collections.Generic.List[TweakResult]]]$done; $t.Undo = [Func[Collections.Generic.List[string], Collections.Generic.List[TweakResult]]]$done
            $t.Limits = [Func[Collections.Generic.List[HiddenLimit]]] { , (New-ListOf 'HiddenLimit' @(New-One 'HiddenLimit' @{ Bad = $true; Name = 'Velocidad'; What = 'Va lenta.'; Fix = 'Entrá al BIOS.' })) }; $t.Drives = [Func[Collections.Generic.List[DriveState]]] { , (New-ListOf 'DriveState' @()) }; $t.Model = [Func[Programs+Model]] { New-One 'Programs+Model' @{ Name = 'MiImagen'; Bytes = 5GB } }; $t
        }
    }
    It 'reconoce si va mal y por qué, igual que el motor' {
        foreach ($m in (New-Look 38 30 98), (New-Look 38 30 55), (New-Look 90 20 60 92), (New-Look 30 29 40), (New-Look 60 57 45), (New-Look 110 80 97), (New-Look 0 0), (New-Look 80 60 60 50 0 @{ Usual = 120 }), (New-Look 80 60 60 50 0 @{ Usual = 90 }), (New-Look 30 10 70 90 9 @{ Hz = 60; Video = 98; Grados = 90; Disco = 9MB }), (New-Look 130 120 50 50 0 @{ Usual = 200 })) { $a = Get-GameHealth $m; $b = [GameHealth]::Of((To-Look $m)); "$($b.State) $($b.Bad) $($b.Causes)" | Should -Be "$($a.Estado) $($a.Mal) $($a.Causas)" }
        $samples = @(foreach ($i in 1..21) { New-Look 50.04 40 97 }) + @(foreach ($i in 1..6) { New-Look 900 2 10 }); $a = Get-GameMeasures $samples 144 3; $b = [GameHealth]::Middle((New-ListOf 'GameLook' @($samples | ForEach-Object { To-Look $_ })), 144, 3); "$($b.Fps) $($b.Low) $($b.Card) $($b.Hz) $($b.Usual) $($b.Samples)" | Should -Be "$($a.Fps) $($a.Bajo) $($a.Placa) $($a.Hz) $($a.Usual) $($a.Muestras)"
    }
    It 'anota las partidas, avisa una vez cada dos semanas y sabe cuánto da siempre' {
        Set-Game; $t = New-Tuning; $now = Get-Date; foreach ($i in 1..62) { $t.AddSession($exe, 30, $(if ($i -gt 59) { 60 } else { 90 }), 50, 70, 76, $now.AddDays(-70 + $i)) }; $kept = @((Get-GameEntry $exe).Partidas); $kept.Count | Should -Be 60; $kept[-1].Fps | Should -Be 60
        [GameTuning]::Usual($dataFolder, $exe) | Should -Be (Get-GameUsual $exe); $w = $t.Warning($exe, $now); $w[0] | Should -Be 'Juego Lento'; $w[1] | Should -Be 'bajó de 90 a 60 FPS'; $t.Warning($exe, $now) | Should -BeNullOrEmpty; $t.Warning($exe, $now.AddDays(15)) | Should -Not -BeNullOrEmpty; $t.AddSession('C:\Otro\x.exe', 9, 9, 9, 9, 9, $now); (Read-Json $gameLogFile @{}).Count | Should -Be 1
    }
    It 'si anduvo mal corrige una sola vez, y el texto es el del motor' {
        Mock Test-ElevationPrompt { $false }; Mock Get-GamePreparation { @([pscustomobject]@{ Id = 'grabacion'; Admin = $false }, [pscustomobject]@{ Id = 'gpu'; Admin = $true }) }; Mock Invoke-Tweaks { foreach ($id in $ids) { [pscustomobject]@{ Id = $id; Nombre = "Ajuste $id"; Ok = $true } } }; Mock Undo-Tweaks { foreach ($id in $ids) { [pscustomobject]@{ Id = $id; Nombre = "Ajuste $id"; Ok = $true } } }
        $heavy = @([pscustomobject]@{ Proceso = 'zorzal'; Nombre = 'Zorzal'; Ruta = 'C:\Ejemplo\zorzal.exe'; Mio = $true; Cpu = 7 }, [pscustomobject]@{ Proceso = 'discord'; Nombre = 'Discord'; Ruta = 'C:\Ejemplo\discord.exe'; Mio = $true; Cpu = 9 }, [pscustomobject]@{ Proceso = 'poco'; Nombre = 'Poco'; Ruta = 'C:\Ejemplo\poco.exe'; Mio = $true; Cpu = 1 })
        $list = New-ListOf 'HeavyOne' @($heavy | ForEach-Object { New-One 'HeavyOne' @{ Process = $_.Proceso; Name = $_.Nombre; Path = $_.Ruta; Mine = $_.Mio; Cpu = $_.Cpu } }); $better = @{ Exigente = $true; Mejora = @{ Fps = 40; Ajustes = @('gpu') } }; $worse = @{ Exigente = $true; Mejora = @{ Fps = 50; Ajustes = @('gpu') } }
        foreach ($case in @(@{}, (New-Look 38 30 98)), @($worse, (New-Look 38 30 98)), @($better, (New-Look 72 60 90)), @($better, (New-Look 46 30 98 90 8)), @(@{}, (New-Look 100 80 90)), @(@{}, (New-Look 90 20 60 92))) {
            Set-Game $case[0]; $a = Complete-GameTuning $exe $case[1] $heavy; $say = Format-GameTuning $a; $file = Get-GameEntry $exe; $kept = Get-OptimizerState
            Set-Game $case[0]; $b = (New-Tuning).Complete($exe, (To-Look $case[1]), $list); $said = $b.Say(); $mine = Get-GameEntry $exe; $kept2 = Get-OptimizerState
            "$($b.Fps) $($b.State) $($b.Bad) $($b.Causes) $($b.Done -join ',') $($b.Undone) $($b.Before) $($b.Limit | ForEach-Object Process)" | Should -Be "$($a.Fps) $($a.Estado) $($a.Mal) $($a.Causas) $($a.Hechos -join ',') $($a.Deshechos) $($a.Antes) $($a.Limitar | ForEach-Object { $_.Proceso })"
            "$($said -join '|')" | Should -Be "$(if ($say) { "$($say.Titulo)|$($say.Texto)" })"; "$([bool]$mine.Exigente) $($mine.Mejora.Fps) $($mine.Mejora.Despues) $($mine.Mejora.Ajustes) $($mine.Salud.Estado) $($mine.Salud.Causas)" | Should -Be "$([bool]$file.Exigente) $($file.Mejora.Fps) $($file.Mejora.Despues) $($file.Mejora.Ajustes) $($file.Salud.Estado) $($file.Salud.Causas)"
            "$($kept2.Rechazados | Sort-Object)|$($kept2.Aplicados | Sort-Object)" | Should -Be "$($kept.Rechazados | Sort-Object)|$($kept.Aplicados | Sort-Object)"
        }
        Set-Game; (New-Tuning $true).Complete($exe, (To-Look (New-Look 38 30 98)), $list).Done | Should -Not -Contain 'Ajuste gpu'
    }
    It 'dice qué arregló, qué falta y quién lo hace, y no insiste' {
        Set-Game @{ Mejora = @{ Fps = 20; Despues = 38 }; Salud = @{ Fecha = (Get-Date).ToString('o'); Estado = 'Lento'; Causas = @('placa'); Fps = 38 } }; Save-Options @{ Limitados = @(@{ Proceso = 'z'; Nombre = 'Zeta'; Ruta = 'C:\z.exe'; Solo = $true }) }; $t = New-Tuning; $fresh = $null; $rows = $t.Fixes($true, [ref]$fresh); $script:applied | Should -Be 1; @($fresh) | Should -Be 'Ajuste grabacion', 'Ajuste gpu'
        Mock Get-Tweaks { @([pscustomobject]@{ Id = 'modo-juego'; Estado = 'Bien'; Cambiado = $true; Nombre = 'Nombre modo-juego'; Que = 'q'; FaltaReiniciar = $false }, [pscustomobject]@{ Id = 'gpu'; Estado = 'Opcional'; Nombre = 'Nombre gpu'; Que = 'q' }) }; Mock Get-GamePreparation { @([pscustomobject]@{ Id = 'grabacion' }, [pscustomobject]@{ Id = 'gpu'; Admin = $true }) }
        $old = Get-GameFixes $false @([pscustomobject]@{ Estado = 'Mirar'; Nombre = 'Velocidad'; Que = 'Va lenta.'; Arreglo = 'Entrá al BIOS.' }) @() @{ Nombre = 'MiImagen'; Bytes = 5GB }
        @($rows | ForEach-Object { "$($_.State)|$($_.Name)|$($_.Text)|$($_.Who)" }) | Should -Be @($old.Filas | ForEach-Object { "$($_.Estado)|$($_.Nombre)|$($_.Detalle)|$($_.Quien)" }); [void]$t.Fixes($true, [ref]$fresh); $script:applied | Should -Be 1
    }
    It 'avisa de los juegos en un disco lento' {
        $real = Join-Path $TestDrive 'lento.exe'; [IO.File]::WriteAllText($real, 'x'); Clear-Data; Write-Json $gameLogFile @{ a = @{ Nombre = 'Lento'; Ruta = $real; Ultima = '2026-12-01' } }; $log = [Data]::Read($gameLogFile); $slow = New-One 'DriveState' @{ Letter = $real.Substring(0, 1); Kind = 'Disco rígido' }; $fast = New-One 'DriveState' @{ Letter = 'Q'; Kind = 'SSD' }
        [GameTuning]::SlowDisk($log, (New-ListOf 'DriveState' @($slow, $fast))) | Should -Be 'Lento'; [GameTuning]::SlowDisk($log, (New-ListOf 'DriveState' @($slow))).Count | Should -Be 0
    }
}

Describe 'Requisitos y ping' {
    It 'la comparación con Steam da lo mismo' {
        $html = '<strong>Minimum:</strong><br><ul class="bb_ul"><li>OS: Windows 10</li><li><strong>Processor:</strong> INTEL CORE I5-8400 or AMD RYZEN 3 3300X<br></li><li><strong>Memory:</strong> 12 GB RAM<br></li><li><strong>Graphics:</strong> NVIDIA GEFORCE GTX 1060 3 GB or AMD RADEON RX 580 4 GB&reg;<br></li><li><strong>Storage:</strong> 60 GB available space</li></ul>'
        $pc = @{ Procesador = 'AMD Ryzen 5 5600X'; PuntosProcesador = 21900; Placa = 'NVIDIA GeForce GTX 1060'; PuntosPlaca = 9900; Ram = 16; Libre = 200GB; Windows = 22631 }; $mine = New-One 'Hardware' @{ Processor = $pc.Procesador; ProcessorPoints = 21900; Card = $pc.Placa; CardPoints = 9900; Ram = 16; Free = 200GB; Windows = 22631 }
        $table = { param($h) $d = New-Object 'Collections.Generic.Dictionary[string,string]'; foreach ($n in $h.Keys) { $d[$n] = $h[$n] }; , $d }; $a = ConvertFrom-Requirements $html; $b = [GameCheck]::Needs($html); foreach ($n in $a.Keys) { $b[$n] | Should -Be $a[$n] }; $b.Count | Should -Be $a.Count
        foreach ($pair in @($a, @{}), @(@{ Placa = 'NVIDIA GeForce RTX 4080'; Memoria = '32 GB RAM'; Procesador = 'Intel Core i5-8400' }, @{}), @(@{ Placa = 'Una placa rara'; Memoria = '8 GB' }, @{}), @(@{}, @{}), @($a, @{ Placa = 'GTX 1050'; Memoria = '8 GB'; Procesador = 'Intel Core i3-2100'; Windows = '11'; Disco = '1 TB' }), @(@{ Placa = 'DirectX 11 compatible' }, @{ Windows = 'Windows 7' })) {
            foreach ($build in 22631, 19045) { $pc.Windows = $build; $mine.Windows = $build; $x = @(Compare-Requirements $pc $pair[0] $pair[1]); $y = [GameCheck]::Compare($mine, (& $table $pair[0]), (& $table $pair[1])); @($y | ForEach-Object { "$($_.Part)|$($_.Mine)|$($_.Low)|$($_.High)|$($_.State)" }) | Should -Be @($x | ForEach-Object { "$($_.Pieza)|$($_.Mio)|$($_.Minimo)|$($_.Recomendado)|$($_.Estado)" }); $v = Get-GameVerdict $x ($pair[1].Count -gt 0); [GameCheck]::Verdict($y, $pair[1].Count -gt 0) | Should -Be @($v.Estado, $v.Texto) }
        }
        foreach ($text in '512 MB', '1 TB', '1,5 GB', 'nada') { [GameCheck]::Gigabytes($text) | Should -Be (ConvertTo-Gigabytes $text) }
    }
    It 'pone el ping en palabras y con la red quieta no señala a nadie' { foreach ($ms in -1, 20, 40, 60, 100, 250) { [RegionReport]::Word($ms) | Should -Be (Get-PingWord $ms) }; $all = [ProgramUse]::All(); [RegionReport]::Use(100KB, 2, $all, $all, @(1)).Busy.Count | Should -Be 0; [RegionReport]::Use(9MB, 2, $all, $all, @(1)).Rate | Should -Be ([long](9MB / 2)) }
}
