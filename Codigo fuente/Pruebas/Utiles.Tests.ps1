# Pruebas de lo nuevo de la 2.23 (Pester 5, Windows PowerShell 5.1). No abren ventanas, no piden permisos y no tocan los datos ni los ajustes reales.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('SpeedTest' -as [type])) {
        Add-Type -Path (Join-Path $source 'Ayudantes.cs'), (Join-Path $source 'Diagnostico.cs'), (Join-Path $source 'Herramientas.cs'), (Join-Path $source 'Guardia.cs'), (Join-Path $source 'Limpieza.cs'), (Join-Path $source 'Sugerencias.cs'), (Join-Path $source 'Ventana.cs') -ReferencedAssemblies System.Windows.Forms, System.Drawing
    }
    foreach ($file in 'Motor', 'Aplicaciones', 'Optimizar', 'Asistente', 'Diagnostico', 'Herramientas', 'Cuidado', 'Utiles') { . (Join-Path $source "$file.ps1") }
    $dataFolder = Join-Path $TestDrive 'datos'; [void][IO.Directory]::CreateDirectory($dataFolder)
    foreach ($entry in @{ settingsFile = 'ajustes'; tweaksFile = 'optimizar'; optimizerFile = 'optimizador'; offFile = 'apagados'; gameFile = 'juego'; gameLogFile = 'partidas'; historyFile = 'historial'; usageFile = 'uso'; bootFile = 'arranques'; fpsFile = 'fps'
        heatFile = 'calor'; copyFile = 'copias'; savesFile = 'guardados'; speedFile = 'velocidad'; workFile = 'trabajo'; tidyFile = 'orden'; movesFile = 'mudanzas'; quarantineFile = 'cuarentena'; learningFile = 'aprendizaje'; healthFile = 'salud'; spikeFile = 'picos' }.GetEnumerator()) { Set-Variable $entry.Key (Join-Path $dataFolder "$($entry.Value).json") }
    $logFile = Join-Path $dataFolder 'registro-limpieza.log'; $errorFile = Join-Path $dataFolder 'errores.log'; $backupFolder = Join-Path $dataFolder 'respaldos'
    $loadFile = Join-Path $dataFolder 'carga.json'; $gameServices = @()
    function New-Folder([string]$path) { [void][IO.Directory]::CreateDirectory($path); $path }
    function New-Text([string]$path, [string]$text = 'hola') { [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path)); [IO.File]::WriteAllText($path, $text); $path }
    function New-Place([string]$name) { New-Folder (Join-Path $TestDrive "$name-$([guid]::NewGuid().ToString('N'))") }
}

Describe 'Historial por juego' {
    BeforeAll {
        function New-Session([int]$day, [int]$fps, [int]$heat = 0, [int]$minutes = 40) { @{ Fecha = ([DateTime]'2026-11-01').AddDays($day).ToString('o'); Minutos = $minutes; Fps = $fps; Bajo = $fps - 20; Grados = $heat; Max = $heat + 5 } }
        $path = 'C:\Juegos\steamapps\common\Prueba\juego.exe'; $folder = (Get-GameFolder $path).ToLowerInvariant()
    }
    It 'suma la partida al juego sin perder las horas' {
        Write-Json $gameLogFile @{ $folder = @{ Nombre = 'Prueba'; Ruta = $path; Ultima = (Get-Date).ToString('o'); Minutos = 90 } }
        Add-GameSession $path @{ Minutos = 30; Fps = 80; Bajo = 55; Grados = 70; Max = 76 }; Add-GameSession $path @{ Minutos = 60; Fps = 90; Bajo = 50; Grados = 72; Max = 79 }
        $game = @(Get-GameHistory)[0]; $game.Nombre | Should -Be 'Prueba'; $game.Minutos | Should -Be 90; $game.Partidas | Should -Be 2; $game.Fps | Should -Be 85; $game.Bajo | Should -Be 50; $game.Grados | Should -Be 71
    }
    It 'lo que se anotó por error como juego no sale en el historial, salvo que lo agregues vos' {
        $shot = 'C:\Ejemplo\Lightshot\Lightshot.exe'; $before = Read-Json $gameLogFile @{}; $more = Read-Json $gameLogFile @{}
        $more['c:\ejemplo\lightshot\'] = @{ Nombre = 'Lightshot'; Ruta = $shot; Ultima = (Get-Date).ToString('o'); Minutos = 220 }; Write-Json $gameLogFile $more
        @(Get-GameHistory).Nombre | Should -Be 'Prueba'; (Read-Json $gameLogFile @{}).Count | Should -Be 2
        $settings = Get-Settings; $settings.JuegosSi = @($shot); Mock Get-Settings { $settings }; @(Get-GameHistory).Count | Should -Be 2
        Write-Json $gameLogFile $before
    }
    It 'de un juego que no conoce no anota nada' { Add-GameSession 'C:\Otro\x.exe' @{ Minutos = 30 }; (Read-Json $gameLogFile @{}).Count | Should -Be 1 }
    It 'guarda las últimas sesenta' {
        Write-Json $gameLogFile @{ $folder = @{ Nombre = 'Prueba'; Ruta = $path; Ultima = (Get-Date).ToString('o'); Minutos = 9; Partidas = @(foreach ($i in 1..60) { New-Session $i 60 }) } }
        Add-GameSession $path @{ Minutos = 30; Fps = 99 }; $kept = @((Read-Json $gameLogFile @{})[$folder].Partidas); $kept.Count | Should -Be 60; $kept[-1].Fps | Should -Be 99
    }
    It 'terminar otra partida conserva las anteriores' {
        Mock Get-TweakValue { @{ Dato = 'x' } }
        Write-Json $gameFile @{ Id = 0; Ruta = $path; Nombre = 'Prueba'; Desde = (Get-Date).AddMinutes(-12).ToString('o'); Plan = 'x'; PlanPuesto = ''; Procesos = @() }
        $done = Stop-GameMode; $done.Ruta | Should -Be $path; @((Read-Json $gameLogFile @{})[$folder].Partidas).Count | Should -Be 60
    }
    It 'dice que anda peor si bajaron los FPS o si calienta más' {
        $before = @(foreach ($i in 1..6) { New-Session $i 90 65 })
        $slow = Get-GameTrend ($before + @(foreach ($i in 10..12) { New-Session $i 70 65 })); $slow.Veredicto | Should -Be 'Peor'; Get-GameTrendText $slow | Should -BeLike '*90*70 FPS*'
        $hot = Get-GameTrend ($before + @(foreach ($i in 10..12) { New-Session $i 90 73 })); $hot.Veredicto | Should -Be 'Peor'; Get-GameTrendText $hot | Should -BeLike '*8 °C*'
        (Get-GameTrend ($before + @(foreach ($i in 10..12) { New-Session $i 110 65 }))).Veredicto | Should -Be 'Mejor'
    }
    It 'una sola partida mala, partidas cortas o pocas no alcanzan' {
        $before = @(foreach ($i in 1..6) { New-Session $i 90 })
        (Get-GameTrend ($before + @((New-Session 10 90), (New-Session 11 40), (New-Session 12 91)))).Veredicto | Should -Be 'Igual'
        (Get-GameTrend ($before + @(foreach ($i in 10..12) { New-Session $i 40 0 5 }))).Veredicto | Should -Be 'Igual'
        (Get-GameTrend @((New-Session 1 90), (New-Session 2 40))).Veredicto | Should -Be 'Falta'; (Get-GameTrend @()).Veredicto | Should -Be 'Falta'
    }
    It 'avisa una vez cada dos semanas' {
        Write-Json $gameLogFile @{ $folder = @{ Nombre = 'Prueba'; Ruta = $path; Ultima = (Get-Date).ToString('o'); Minutos = 9; Partidas = @(foreach ($i in 1..6) { New-Session $i 90 }) + @(foreach ($i in 7..9) { New-Session $i 60 }) } }
        (Test-GameWarning $path).Nombre | Should -Be 'Prueba'; Test-GameWarning $path | Should -BeNullOrEmpty; Test-GameWarning $path (Get-Date).AddDays(15) | Should -Not -BeNullOrEmpty
    }
}

Describe 'Encontrar las partidas guardadas' {
    BeforeEach {
        $home_ = New-Place 'casa'; $roots = @{ Documentos = "$home_\Doc"; Guardadas = "$home_\Saved Games"; Local = "$home_\Local"; Baja = "$home_\LocalLow"; Roaming = "$home_\Roaming"; Steam = "$home_\Steam"; Ubisoft = "$home_\Ubi" }
        $games = @([pscustomobject]@{ Nombre = 'Juego de Prueba® 3'; SteamId = '' }, [pscustomobject]@{ Nombre = 'Nube'; SteamId = '730' })
    }
    It 'en los lugares de siempre, en los de Unreal y Unity, en Steam y en Minecraft' {
        foreach ($file in 'Doc\My Games\Carreras\a.sav', 'Saved Games\Otro\b.sav', 'Local\Motor\Saved\SaveGames\c.sav', 'Local\Motor\Saved\Logs\registro.log', 'LocalLow\Empresa\juego de prueba 3\d.sav', 'Steam\userdata\1\730\remote\e.sav', 'Steam\userdata\1\999\remote\f.sav', 'Roaming\.minecraft\saves\Mundo\level.dat', 'Roaming\Programa\config.ini') { [void](New-Text "$home_\$file") }
        $found = @(Get-SavePlaces $games $roots)
        $found.Ruta | Sort-Object | Should -Be (@("$home_\Doc\My Games\Carreras", "$home_\Saved Games\Otro", "$home_\Local\Motor\Saved\SaveGames", "$home_\LocalLow\Empresa\juego de prueba 3", "$home_\Steam\userdata\1\730\remote", "$home_\Roaming\.minecraft\saves") | Sort-Object)
        @($found | Where-Object { $_.Ruta -like '*LocalLow*' })[0].Nombre | Should -Be 'Juego de Prueba® 3'; @($found | Where-Object { $_.Ruta -like '*Steam*' })[0].Nombre | Should -Be 'Nube'
    }
    It 'no suma carpetas vacías ni la que contiene a otra ya encontrada, y no repite nombres' {
        [void](New-Folder "$home_\Saved Games\Vacia"); [void](New-Text "$home_\Local\JuegoDePrueba3\Saved\SaveGames\a.sav"); [void](New-Text "$home_\Local\JuegoDePrueba3\cache.bin"); [void](New-Text "$home_\Doc\Juego de prueba 3\b.sav")
        $found = @(Get-SavePlaces $games $roots); $found.Count | Should -Be 2; $found.Ruta | Should -Contain "$home_\Local\JuegoDePrueba3\Saved\SaveGames"; @($found.Nombre | Select-Object -Unique).Count | Should -Be 2
    }
    It 'sin juegos ni carpetas no falla' { @(Get-SavePlaces @() $roots).Count | Should -Be 0 }
}

Describe 'Cuando un juego va mal' {
    BeforeAll {
        $gameServices = @(); $loadFile = Join-Path $dataFolder 'carga.json'; $script:exe = 'C:\Games\steamapps\common\Juego Lento\lento.exe'; $script:key = (Get-GameFolder $script:exe).ToLowerInvariant()
        function New-Look([double]$fps, [double]$low, [int]$card = 60, [int]$memory = 50, [double]$others = 0) { @{ Fps = $fps; Bajo = $low; Placa = $card; Memoria = $memory; Fondo = $others; Disco = 0; Grados = 65; Hz = 144; Usual = 0 } }
        function Reset-Game($more = @{}) { $entry = @{ Nombre = 'Juego Lento'; Ruta = $script:exe; Ultima = (Get-Date).ToString('o'); Minutos = 30 }; foreach ($name in $more.Keys) { $entry[$name] = $more[$name] }; Write-Json $gameLogFile @{ $script:key = $entry }; [IO.File]::Delete($optimizerFile) }
    }
    BeforeEach {
        Mock Test-ElevationPrompt { $false }; Mock Get-GamePreparation { @([pscustomobject]@{ Id = 'grabacion'; Admin = $false }, [pscustomobject]@{ Id = 'gpu'; Admin = $true }) }
        Mock Invoke-Tweaks { foreach ($id in $ids) { [pscustomobject]@{ Id = $id; Nombre = "Ajuste $id"; Ok = $true } } }; Mock Undo-Tweaks { foreach ($id in $ids) { [pscustomobject]@{ Id = $id; Nombre = "Ajuste $id"; Ok = $true } } }
    }
    It 'reconoce si va mal y por qué: <State>' -ForEach @(
        @{ Look = @(38, 30, 98); State = 'Lento'; Why = 'placa' }, @{ Look = @(38, 30, 55); State = 'Lento'; Why = 'procesador' }, @{ Look = @(90, 20, 60, 92); State = 'Tirones'; Why = 'memoria' }
        @{ Look = @(30, 29, 40); State = 'Tope'; Why = $null }, @{ Look = @(60, 57, 45); State = 'Tope'; Why = $null }, @{ Look = @(110, 80, 97); State = 'Bien'; Why = $null }, @{ Look = @(0, 0); State = 'Sin datos'; Why = $null }
    ) {
        $health = Get-GameHealth (New-Look @Look); $health.Estado | Should -Be $State; @($health.Causas)[0] | Should -Be $Why; $health.Mal | Should -Be ($State -in 'Lento', 'Tirones')
    }
    It 'la letra <Letra> agranda <Veces> en una ventana de <Ancho> × <Alto>' -ForEach @(
        @{ Letra = 'Pequena'; Ancho = 1180; Alto = 760; Pantalla = 1040; Veces = 1.0 }
        @{ Letra = 'Mediana'; Ancho = 1180; Alto = 760; Pantalla = 1040; Veces = 1.1 }
        @{ Letra = 'Grande'; Ancho = 1180; Alto = 760; Pantalla = 1040; Veces = 1.25 }
        @{ Letra = 'otra'; Ancho = 1180; Alto = 760; Pantalla = 1040; Veces = 1.1 }
        @{ Letra = 'Mediana'; Ancho = 1920; Alto = 1040; Pantalla = 1040; Veces = 1.3 }
        @{ Letra = 'Mediana'; Ancho = 640; Alto = 520; Pantalla = 1040; Veces = 1.0 }
        @{ Letra = 'Mediana'; Ancho = 3840; Alto = 2100; Pantalla = 2100; Veces = 1.95 }
        @{ Letra = 'Grande'; Ancho = 1366; Alto = 728; Pantalla = 728; Veces = 1.05 }
    ) { Get-TextZoom $Letra $Ancho $Alto $Pantalla | Should -Be $Veces }

    It 'nota si anda peor que siempre' { $look = New-Look 80 60 60; $look.Usual = 120; (Get-GameHealth $look).Estado | Should -Be 'Peor'; $look.Usual = 90; (Get-GameHealth $look).Estado | Should -Be 'Bien' }
    It 'toma el valor del medio: ni el menú ni la carga cuentan' {
        $samples = @(foreach ($i in 1..21) { @{ Fps = 50.0; Bajo = 40.0; Placa = 97 } }) + @(foreach ($i in 1..6) { @{ Fps = 900.0; Bajo = 2.0; Placa = 10 } })
        $m = Get-GameMeasures $samples 144 0; $m.Fps | Should -Be 50; $m.Bajo | Should -Be 40; $m.Placa | Should -Be 97; $m.Hz | Should -Be 144
    }
    It 'si anduvo mal corrige una sola vez, y desde ahí aprieta al empezar' {
        Reset-Game; Test-GameSlow $script:exe | Should -BeFalse
        $r = Complete-GameTuning $script:exe (New-Look 38 30 98) @([pscustomobject]@{ Proceso = 'zorzal'; Nombre = 'Zorzal'; Ruta = 'C:\Ejemplo\zorzal.exe'; Mio = $true; Cpu = 7 }, [pscustomobject]@{ Proceso = 'discord'; Nombre = 'Discord'; Ruta = 'C:\Ejemplo\discord.exe'; Mio = $true; Cpu = 9 })
        $r.Mal | Should -BeTrue; $r.Hechos | Should -Contain 'Ajuste gpu'; @($r.Limitar).Count | Should -Be 1; $r.Limitar[0].Proceso | Should -Be 'zorzal'
        Test-GameSlow $script:exe | Should -BeTrue; (Get-GameEntry $script:exe).Mejora.Ajustes | Should -Be @('grabacion', 'gpu')
        (Format-GameTuning $r).Texto | Should -Match 'DLSS'
        $again = Complete-GameTuning $script:exe (New-Look 40 30 98); $again.Hechos.Count | Should -Be 0; $again.Antes | Should -Be 38
        Should -Invoke Invoke-Tweaks -Times 1 -Exactly
    }
    It 'sin permiso silencioso no toca lo que lo necesita' { Mock Test-ElevationPrompt { $true }; Reset-Game; (Complete-GameTuning $script:exe (New-Look 38 30 98)).Hechos | Should -Not -Contain 'Ajuste gpu' }
    It 'si después anduvo peor, deshace lo de Windows y no insiste; si mejoró, lo cuenta' {
        Reset-Game @{ Exigente = $true; Mejora = @{ Fps = 50; Ajustes = @('gpu') } }
        $r = Complete-GameTuning $script:exe (New-Look 38 30 98); $r.Deshechos | Should -Be 'Ajuste gpu'; 'gpu' -in (Get-OptimizerState).Rechazados | Should -BeTrue; Should -Invoke Invoke-Tweaks -Times 0 -Exactly
        Reset-Game @{ Exigente = $true; Mejora = @{ Fps = 40; Ajustes = @('gpu') } }
        $r = Complete-GameTuning $script:exe (New-Look 72 60 90); $r.Mal | Should -BeFalse; (Format-GameTuning $r).Texto | Should -Match 'de 40 a 72 FPS'
        Reset-Game; Format-GameTuning (Complete-GameTuning $script:exe (New-Look 100 80 90)) | Should -BeNullOrEmpty
    }
    It 'una partida nueva no pierde lo aprendido del juego' {
        Reset-Game @{ Exigente = $true; Mejora = @{ Fps = 40; Despues = 60 } }
        Write-Json $gameFile @{ Id = 1; Ruta = $script:exe; Nombre = 'Juego Lento'; Desde = (Get-Date).AddMinutes(-9).ToString('o'); Plan = 'x'; PlanPuesto = ''; Procesos = @() }
        [void](Stop-GameMode); Test-GameSlow $script:exe | Should -BeTrue; (Get-GameEntry $script:exe).Mejora.Despues | Should -Be 60
    }
    It 'dice qué arregló, qué falta y quién lo hace' {
        Reset-Game @{ Salud = @{ Fecha = (Get-Date).ToString('o'); Estado = 'Lento'; Causas = @('placa'); Fps = 38 } }
        Mock Get-Tweaks { @([pscustomobject]@{ Id = 'grabacion'; Estado = 'Bien'; Cambiado = $true; Nombre = 'Grabación'; Que = 'q'; FaltaReiniciar = $false }, [pscustomobject]@{ Id = 'gpu'; Estado = 'Opcional'; Nombre = 'Placa'; Que = 'q' }) }
        Mock Get-GamePreparation { @([pscustomobject]@{ Id = 'gpu'; Admin = $true }) }
        $found = Get-GameFixes $true @([pscustomobject]@{ Estado = 'Mirar'; Nombre = 'Velocidad'; Que = 'Va lenta.'; Arreglo = 'Entrá al BIOS.' })
        $found.Nuevos | Should -Be 'Ajuste gpu'
        ($found.Filas | Where-Object Nombre -eq 'Grabación').Estado | Should -Be 'Arreglado'
        ($found.Filas | Where-Object Nombre -eq 'Velocidad').Quien | Should -Be 'vos'
        ($found.Filas | Where-Object Nombre -eq 'Juego Lento').Detalle | Should -Match '38 FPS.*DLSS'
        # La segunda vez no insiste con lo mismo.
        [void](Get-GameFixes $true @()); Should -Invoke Invoke-Tweaks -Times 1 -Exactly
    }
    It 'avisa si el programa de IA está abierto' {
        Mock Get-Tweaks { }; Mock Get-GamePreparation { }
        ((Get-GameFixes $false @() @() @{ Nombre = 'MiImagen'; Bytes = 5GB }).Filas | Where-Object Nombre -eq 'Programa de IA abierto').Detalle | Should -Match 'MiImagen está abierto'
        @((Get-GameFixes $false @() @() $null).Filas | Where-Object Nombre -eq 'Programa de IA abierto').Count | Should -Be 0
    }
    It 'avisa de los juegos en un disco lento' {
        $real = Join-Path $TestDrive 'lento.exe'; [IO.File]::WriteAllText($real, 'x'); $log = @{ a = @{ Nombre = 'Lento'; Ruta = $real; Ultima = '2026-12-01' } }; $letter = $real.Substring(0, 1)
        $slow = [pscustomobject]@{ Letra = $letter; Tipo = 'Disco rígido' }; $fast = [pscustomobject]@{ Letra = 'Q'; Tipo = 'SSD' }
        Get-SlowDiskGames $log @($slow, $fast) | Should -Be 'Lento'; @(Get-SlowDiskGames $log @($slow)).Count | Should -Be 0; @(Get-SlowDiskGames $log @($fast)).Count | Should -Be 0
        (Get-GameHealth @{ Fps = 30; Hz = 60; Bajo = 10; Video = 98; Placa = 70; Memoria = 90 }).Causas | Should -Contain 'video'
    }
    It 'solo puede parar los tres servicios que no hacen falta para jugar' { { Set-GameService @{ Servicio = 'WinDefend'; Parar = $true } '' } | Should -Throw 'Servicio no permitido.' }
}

Describe 'Copia de partidas' {
    BeforeEach {
        $origin = New-Place 'guardado'; $disk = New-Place 'disco'; [void](New-Text "$origin\a.sav" 'uno'); [void](New-Text "$origin\sub\b.sav" 'dos')
        $drive = [pscustomobject]@{ Unidad = "$disk\"; Nombre = 'Prueba'; Serie = 'ABCD'; Libre = 100GB }; Mock Get-CopyDrives { $drive }; Mock Write-CleanupLog { }
        Save-SavePlan @{ Unidad = "$disk\"; Serie = 'ABCD'; Solo = $true; Lugares = @(@{ Nombre = 'Juego'; Ruta = $origin }); No = @() }
        $folder = Get-SaveFolder 'Juego' "$disk\"
    }
    It 'copia todo, y si nada cambió no hace otra' {
        $r = @(Invoke-SaveCopy $null $null); $r[0].Ok | Should -BeTrue; $r[0].Nueva | Should -BeTrue; @(Get-SaveVersions $folder).Count | Should -Be 1
        [IO.File]::ReadAllText("$(@(Get-SaveVersions $folder)[0].Ruta)\sub\b.sav") | Should -Be 'dos'; @(Invoke-SaveCopy $null $null)[0].Nueva | Should -BeFalse; @(Get-SaveVersions $folder).Count | Should -Be 1; (Get-SavePlan).Ultima | Should -Not -BeNullOrEmpty
    }
    It 'guarda las últimas cinco versiones' {
        $place = @{ Nombre = 'Juego'; Ruta = $origin }
        foreach ($i in 1..7) { [void](New-Text "$origin\a.sav" ('x' * $i)); [void](Copy-SavePlace $place $drive ([DateTime]'2026-12-01').AddDays($i)) }
        $all = @(Get-SaveVersions $folder); $all.Count | Should -Be 5; $all[0].Fecha.Day | Should -Be 8; $all[-1].Fecha.Day | Should -Be 4
    }
    It 'si un archivo está en uso no deja una copia a medias' {
        $lock = [IO.File]::Open("$origin\a.sav", 'Open', 'ReadWrite', 'None'); try { $r = @(Invoke-SaveCopy $null $null) } finally { $lock.Dispose() }
        $r[0].Ok | Should -BeFalse; @(Get-ChildFolders $folder).Count | Should -Be 0; (Get-SavePlan).Error | Should -BeLike 'Juego*'; (Get-SavePlan).Ultima | Should -BeNullOrEmpty
    }
    It 'sin lugar o sin el disco no copia' { $drive.Libre = 1MB; @(Invoke-SaveCopy $null $null)[0].Motivo | Should -BeLike '*no hay lugar*'; Mock Get-CopyDrives { }; { Invoke-SaveCopy $null $null } | Should -Throw '*No encuentro el disco*' }
    It 'vuelve a una versión y guarda antes la de ahora, aunque la elegida sea la más vieja' {
        $place = @{ Nombre = 'Juego'; Ruta = $origin }
        foreach ($i in 1..5) { [void](New-Text "$origin\a.sav" "version $i"); [void](Copy-SavePlace $place $drive ([DateTime]'2026-12-01').AddDays($i)) }
        [void](New-Text "$origin\a.sav" 'la de ahora'); $oldest = @(Get-SaveVersions $folder)[-1].Ruta
        (Restore-SaveCopy 'Juego' $oldest $null).Archivos | Should -Be 2; [IO.File]::ReadAllText("$origin\a.sav") | Should -Be 'version 1'
        [IO.File]::ReadAllText("$(@(Get-SaveVersions $folder)[0].Ruta)\a.sav") | Should -Be 'la de ahora'; [IO.Directory]::Exists($oldest) | Should -BeTrue
    }
    It 'no vuelve a una carpeta que no es una copia suya' { { Restore-SaveCopy 'Juego' $origin $null } | Should -Throw '*ya no está*' }
    It 'recupera las partidas de un juego que ya no las tiene' { [void](Invoke-SaveCopy $null $null); [IO.Directory]::Delete($origin, $true); [void](Restore-SaveCopy 'Juego' @(Get-SaveVersions $folder)[0].Ruta $null); [IO.File]::ReadAllText("$origin\sub\b.sav") | Should -Be 'dos' }
    It 'suma los juegos nuevos, menos los que desmarcaste y los muy pesados, y no cambia los nombres' {
        $plan = @{ Lugares = @(@{ Nombre = 'A: B'; Ruta = 'C:\1' }); No = @('C:\3') }
        $list = Join-SavePlaces $plan @([pscustomobject]@{ Nombre = 'A B'; Ruta = 'C:\2'; Bytes = 1 }, [pscustomobject]@{ Nombre = 'C'; Ruta = 'C:\3'; Bytes = 1 }, [pscustomobject]@{ Nombre = 'D'; Ruta = 'C:\4'; Bytes = 9GB }, [pscustomobject]@{ Nombre = 'Z'; Ruta = 'C:\1'; Bytes = 1 })
        @($list | ForEach-Object { $_.Ruta }) | Should -Be 'C:\1', 'C:\2'; $list[0].Nombre | Should -Be 'A: B'; Get-SaveFolder $list[1].Nombre 'E:\' | Should -Not -Be (Get-SaveFolder 'A: B' 'E:\')
    }
}

Describe 'Mover juegos' {
    It 'recomienda pasar al SSD solo lo que está en un disco rígido' {
        $one = New-Place 'juego'; [void](New-Text "$one\datos.bin" ('x' * 5000)); Mock Test-MovableFolder { $true }
        $letter = $TestDrive.ToString().Substring(0, 1); $games = @([pscustomobject]@{ Nombre = 'Uno'; Ruta = $one }, [pscustomobject]@{ Nombre = 'Xbox'; Ruta = 'D:\XboxGames\Dos' })
        $r = @(Get-GameDrives $games $null @([pscustomobject]@{ Letra = $letter; Tipo = 'Disco rígido' }, [pscustomobject]@{ Letra = 'Z'; Tipo = 'SSD' })); $r.Count | Should -Be 1; $r[0].Conviene | Should -BeTrue; $r[0].Bytes | Should -Be 5000
        @(Get-GameDrives $games $null @([pscustomobject]@{ Letra = $letter; Tipo = 'Disco rígido' }))[0].Conviene | Should -BeFalse; @(Get-GameDrives $games $null @([pscustomobject]@{ Letra = $letter; Tipo = 'SSD' }))[0].Conviene | Should -BeFalse
    }
}

Describe 'Prueba de velocidad' {
    BeforeAll { function New-Test([int]$day, [double]$cpu, [int]$read) { @{ Fecha = ([DateTime]'2026-12-01').AddDays($day).ToString('o'); Nucleo = $cpu; Todos = $cpu * 6; Memoria = 10.0; Lectura = $read; Escritura = 400; Sueltas = 9000; Bateria = $false } } }
    It 'mide de verdad y no deja nada en el disco' {
        $test = Measure-PcSpeed $null 150 8; foreach ($part in 'Nucleo', 'Todos', 'Memoria', 'Lectura', 'Escritura', 'Sueltas') { $test[$part] | Should -BeGreaterThan 0 -Because $part }
        @([IO.Directory]::GetFiles($dataFolder, 'velocidad-*')).Count | Should -Be 0; @(Get-SpeedTests).Count | Should -Be 1
    }
    It 'compara con la última prueba anterior a los cambios' {
        $r = Get-SpeedReport @((New-Test 0 100 200), (New-Test 2 110 300), (New-Test 6 130 310)) @([pscustomobject]@{ Fecha = ([DateTime]'2026-12-04') })
        $r.Cambios | Should -BeTrue; $r.Antes.Day | Should -Be 3; $r.Filas[0].Cambio | Should -Be 18; $r.Filas[0].Veredicto | Should -Be 'Mejor'; @($r.Filas | Where-Object Id -eq 'Lectura')[0].Veredicto | Should -Be 'Igual'
    }
    It 'sin cambios compara con la primera, y con una sola prueba no compara' {
        $r = Get-SpeedReport @((New-Test 0 100 200), (New-Test 2 90 300)) @(); $r.Cambios | Should -BeFalse; $r.Filas[0].Veredicto | Should -Be 'Peor'
        $one = Get-SpeedReport @(New-Test 0 100 200) @(); $one.Antes | Should -BeNullOrEmpty; $one.Filas[0].Veredicto | Should -Be ''; Get-SpeedReport @() @() | Should -BeNullOrEmpty
    }
}

Describe 'Modo trabajo y límites' {
    BeforeAll {
        # Un programa de verdad, propio de la prueba, para no tocar los de la persona.
        $home2 = New-Folder (Join-Path $TestDrive 'prog'); $exe = Join-Path $home2 'NitroEspera.exe'
        Add-Type -OutputAssembly $exe -OutputType ConsoleApplication -TypeDefinition 'public static class P { public static void Main() { System.Threading.Thread.Sleep(60000); } }'
        $key = "HKCU:\Software\NitroSweepPrueba-$PID"
        function Get-Class($process) { $process.Refresh(); [string]$process.PriorityClass }
    }
    BeforeEach { # En GitHub las pruebas corren con prioridad baja, y el programa la hereda.
        $child = Start-Process $exe -WindowStyle Hidden -PassThru; $child.PriorityClass = 'Normal'; $toastKey = $key; Mock Get-TweakValue { @{ Dato = 'otro' } } }
    AfterEach { if (-not $child.HasExited) { $child.Kill() }; if (Test-Path $key) { Remove-Item $key -Recurse -Force } }
    It 'frena lo que no elegiste y al terminar lo devuelve, con los avisos como estaban' {
        # Solo se ve el programa de la prueba.
        Mock Test-CanQuiet { $name -eq 'NitroEspera' }
        $r = Start-WorkMode @('C:\Otro\editor.exe') 2 $true; $r.Frenados | Should -Be 1; Get-Class $child | Should -Be 'BelowNormal'; (Get-ItemProperty $key).ToastEnabled | Should -Be 0; $r.Hasta | Should -BeGreaterThan (Get-Date).AddMinutes(110)
        (Update-WorkMode).Frenados | Should -Be 1
        [void](Stop-WorkMode); Get-Class $child | Should -Be 'Normal'; (Get-ItemProperty $key).ToastEnabled | Should -BeNullOrEmpty; [IO.File]::Exists($workFile) | Should -BeFalse; Stop-WorkMode | Should -BeNullOrEmpty
    }
    It 'no frena lo elegido, y si ya tenías los avisos apagados siguen así' {
        Mock Test-CanQuiet { $name -eq 'NitroEspera' }; [void](New-Item $key -Force); [void](New-ItemProperty $key ToastEnabled -Value 0 -PropertyType DWord)
        (Start-WorkMode @($exe) 0 $true).Frenados | Should -Be 0; Get-Class $child | Should -Be 'Normal'; [void](Stop-WorkMode); (Get-ItemProperty $key).ToastEnabled | Should -Be 0
    }
    It 'si el modo trabajo lo suelta, el límite lo vuelve a bajar' {
        Mock Test-CanQuiet { $name -eq 'NitroEspera' }; $held = @{}; $program = @{ Proceso = 'NitroEspera'; Nombre = 'x'; Ruta = $exe }
        [void](Start-WorkMode @('C:\Otro\editor.exe') 0 $false); Sync-ProgramLimits @($program) $held; [void](Stop-WorkMode); Sync-ProgramLimits @($program) $held; Get-Class $child | Should -Be 'BelowNormal'
        Sync-ProgramLimits @() $held; Get-Class $child | Should -Be 'Normal'
    }
    It 'limita solo ese programa, una sola vez, y al sacarlo vuelve a lo normal' {
        $held = @{}; $program = @{ Proceso = 'NitroEspera'; Nombre = 'x'; Ruta = $exe }
        Sync-ProgramLimits @($program) $held; Get-Class $child | Should -Be 'BelowNormal'; $held.Count | Should -Be 1; Sync-ProgramLimits @($program) $held; $held.Count | Should -Be 1
        Sync-ProgramLimits @() $held; Get-Class $child | Should -Be 'Normal'; $held.Count | Should -Be 0
        Sync-ProgramLimits @(@{ Proceso = 'NitroEspera'; Ruta = 'C:\Otro\NitroEspera.exe' }) $held; $held.Count | Should -Be 0; Sync-ProgramLimits @($program) $held $child.Id; $held.Count | Should -Be 0
    }
}

Describe 'Permisos' {
    BeforeAll {
        $consentPath = "Software\NitroSweepPermisos-$PID"; $root = "HKCU:\$consentPath"
        function Add-Use([string]$place, [string]$value, $start, $stop) { $k = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey("$consentPath\$place"); if ($value) { $k.SetValue('Value', $value) }; if ($start) { $k.SetValue('LastUsedTimeStart', $start.ToFileTimeUtc(), 'QWord') }; if ($null -ne $stop) { $k.SetValue('LastUsedTimeStop', $(if ($stop -is [int]) { 0L } else { $stop.ToFileTimeUtc() }), 'QWord') }; $k.Dispose() }
        $day = [DateTime]::SpecifyKind([DateTime]'2026-12-20 10:00', 'Local')
        Add-Use 'webcam' 'Allow'; Add-Use 'webcam\Empresa.VideoLlamada_abc' 'Allow' $day $day.AddHours(1); Add-Use 'webcam\NonPackaged' 'Allow'; Add-Use 'webcam\NonPackaged\C:#Prog#charla.exe' '' $day 0
        Add-Use 'microphone\Otra_abc' 'Deny'
    }
    AfterAll { Remove-Item $root -Recurse -Force }
    It 'dice quién lo usó, cuándo y si lo está usando' {
        $all = @(Get-PermissionUse @([pscustomobject]@{ Paquete = 'Otra_abc'; Nombre = 'Mi app' })); $all.Count | Should -Be 3
        $video = @($all | Where-Object { $_.Id -like 'Empresa*' })[0]; $video.Nombre | Should -Be 'Video Llamada'; $video.Ultima | Should -Be $day.AddHours(1); $video.Ahora | Should -BeFalse; $video.Permitido | Should -BeTrue
        $chat = @($all | Where-Object Escritorio)[0]; $chat.Ruta | Should -Be 'C:\Prog\charla.exe'; $chat.Nombre | Should -Be 'charla'; $chat.Ahora | Should -BeTrue
        $other = @($all | Where-Object Permiso -eq 'microphone')[0]; $other.Nombre | Should -Be 'Mi app'; $other.Permitido | Should -BeFalse; $other.Ultima | Should -BeNullOrEmpty
    }
    It 'quita y devuelve el acceso; los de escritorio van todos juntos' {
        Set-PermissionUse 'webcam' 'Empresa.VideoLlamada_abc' $false; (Get-ItemProperty "$root\webcam\Empresa.VideoLlamada_abc").Value | Should -Be 'Deny'; Set-PermissionUse 'webcam' 'Empresa.VideoLlamada_abc' $true; (Get-ItemProperty "$root\webcam\Empresa.VideoLlamada_abc").Value | Should -Be 'Allow'
        Set-PermissionUse 'webcam' 'NonPackaged' $false; @(Get-PermissionUse | Where-Object Escritorio)[0].Permitido | Should -BeFalse
    }
    It 'no escribe en otro lado' { { Set-PermissionUse 'contacts' 'x' $false } | Should -Throw; { Set-PermissionUse 'webcam' '..\otro' $false } | Should -Throw; { Set-PermissionUse 'webcam' 'no-existe' $false } | Should -Throw '*ya no está*' }
}

Describe 'Controladores viejos' {
    It 'solo piezas de verdad, de otra marca y de más de cuatro años' {
        function New-Driver($name, $class, $year, $who = 'Realtek', $id = 'PCI\VEN_10EC&X') { [pscustomobject]@{ DeviceName = $name; DeviceID = $id; DeviceClass = $class; DriverDate = [DateTime]"$year-01-10"; DriverVersion = '1.2'; DriverProviderName = $who } }
        $r = @(Get-OldDrivers @((New-Driver 'Red' 'NET' 2019), (New-Driver 'Red' 'NET' 2019), (New-Driver 'Sonido' 'MEDIA' 2016), (New-Driver 'Nueva' 'NET' 2025), (New-Driver 'De Windows' 'NET' 2006 'Microsoft'), (New-Driver 'Virtual' 'NET' 2015 'X' 'ROOT\NET'), (New-Driver 'Teclado' 'KEYBOARD' 2010)) 'x' ([DateTime]'2026-12-24'))
        $r.Nombre | Should -Be 'Sonido', 'Red'; $r[1].Pagina | Should -BeLike 'https://*realtek*'; $r[1].Motivo | Should -BeLike '*2019*'
    }
}

Describe 'Borrado seguro' {
    BeforeEach { $place = New-Place 'borrar'; Mock Test-SafePath { $true }; Mock Test-MovableFolder { $true }; Mock Write-CleanupLog { } }
    It 'borra los archivos y las carpetas, también los de solo lectura' {
        [void](New-Text "$place\a.txt" ('secreto' * 1000)); [void](New-Text "$place\sub\b.txt"); [IO.File]::SetAttributes("$place\sub\b.txt", 'ReadOnly'); [void](New-Text "$place\vacio.txt" '')
        $r = Invoke-SecureErase @($place) $null; $r.Borrados | Should -Be 3; $r.Fallidos.Count | Should -Be 0; [IO.Directory]::Exists($place) | Should -BeFalse
    }
    It 'escribe encima del contenido, no solo lo borra' {
        # Otro nombre del mismo archivo permite ver qué quedó en el disco; con dos nombres no se toca.
        $file = New-Text "$place\a.txt" ('secreto' * 1000); [void](cmd.exe /d /c "mklink /H `"$place\b.txt`" `"$file`""); [SecureErase]::Erase($file) | Should -Not -BeNullOrEmpty; [IO.File]::ReadAllText("$place\b.txt") | Should -BeLike 'secreto*'
        # Un lector que deja borrar, pero no escribir, hace fallar el borrado: el archivo sigue entero.
        $lock = [IO.File]::Open("$place\b.txt", 'Open', 'Read', 'Read, Delete'); try { [SecureErase]::Erase("$place\b.txt") | Should -BeLike '*usando*' } finally { $lock.Dispose() }; [IO.File]::Exists("$place\b.txt") | Should -BeTrue
    }
    It 'no entra en un enlace: lo del otro lado sigue' {
        $other = New-Place 'ajeno'; [void](New-Text "$other\mio.txt"); [void](New-Folder "$other\vacia"); [void](New-Text "$place\a.txt"); New-Junction "$place\enlace" $other
        [void](Invoke-SecureErase @($place) $null); [IO.File]::Exists("$other\mio.txt") | Should -BeTrue; [IO.Directory]::Exists("$other\vacia") | Should -BeTrue; [IO.File]::Exists("$place\a.txt") | Should -BeFalse; [IO.Directory]::Delete("$place\enlace")
    }
    It 'en un SSD o un disco que no conoce no lo promete' {
        $drives = @([pscustomobject]@{ Letra = 'D'; Tipo = 'Disco rígido' }, [pscustomobject]@{ Letra = 'C'; Tipo = 'SSD' }); Test-SureErase @('D:\a') $drives | Should -BeTrue; Test-SureErase @('D:\a', 'C:\b') $drives | Should -BeFalse; Test-SureErase @('F:\a') $drives | Should -BeFalse
    }
}

Describe 'Qué no se puede borrar así' { It 'rechaza <_>' -ForEach 'C:\', 'C:\Windows', 'C:\Windows\notepad.exe', 'C:\Program Files', 'C:\Program Files\Common Files', 'C:\no-existe-nunca' { Get-EraseBlock $_ | Should -Not -BeNullOrEmpty } ; It 'rechaza tus carpetas enteras' { Get-EraseBlock ([Environment]::GetFolderPath('MyDocuments')) | Should -Not -BeNullOrEmpty } }

Describe 'Ordenar una carpeta' {
    BeforeEach {
        $place = New-Place 'bajadas'; Mock Test-SafePath { $true }; $old = (Get-Date).AddDays(-3)
        foreach ($name in 'foto.JPG', 'tema.mp3', 'texto.pdf', 'raro.xyz', 'juego.lnk', 'bajando.crdownload', 'recien.zip', 'oculto.txt') { [void](New-Text "$place\$name" $name) }
        foreach ($name in 'foto.JPG', 'tema.mp3', 'texto.pdf', 'raro.xyz', 'juego.lnk', 'bajando.crdownload', 'oculto.txt') { [IO.File]::SetCreationTime("$place\$name", $old); [IO.File]::SetLastWriteTime("$place\$name", $old) }
        [IO.File]::SetAttributes("$place\oculto.txt", 'Hidden')
    }
    It 'agrupa por tipo y deja los accesos directos, lo oculto y lo que se está bajando' {
        $plan = @(Get-TidyPlan $place $false); $plan.Nombre | Sort-Object | Should -Be 'foto.JPG', 'raro.xyz', 'tema.mp3', 'texto.pdf'; @($plan | Where-Object Nombre -eq 'foto.JPG')[0].Lugar | Should -Be 'Imágenes'
        @(Get-TidyPlan $place $true | Where-Object Nombre -eq 'tema.mp3')[0].Lugar | Should -Be "Música\$($old.ToString('yyyy-MM'))"; [IO.File]::Exists("$place\foto.JPG") | Should -BeTrue
    }
    It 'mueve, no pisa nada y se deshace entero' {
        [void](New-Text "$place\Imágenes\foto.JPG" 'otra')
        $r = Invoke-Tidy $place @(Get-TidyPlan $place $true) $null; $r.Movidos | Should -Be 4; $r = Undo-Tidy @(Get-TidyHistory)[0].Id $null; $r.Vueltos | Should -Be 4
        [void](Invoke-Tidy $place @(Get-TidyPlan $place $false) $null); [IO.File]::ReadAllText("$place\Imágenes\foto.JPG") | Should -Be 'otra'; [IO.File]::ReadAllText("$place\Imágenes\foto (2).JPG") | Should -Be 'foto.JPG'
        $last = @(Get-TidyHistory)[0]; $r = Undo-Tidy $last.Id $null; $r.Vueltos | Should -Be 4; $r.Fallidos | Should -Be 0
        foreach ($name in 'foto.JPG', 'tema.mp3', 'texto.pdf', 'raro.xyz') { [IO.File]::ReadAllText("$place\$name") | Should -Be $name }
        [IO.Directory]::Exists("$place\Música") | Should -BeFalse; [IO.File]::Exists("$place\Imágenes\foto.JPG") | Should -BeTrue; @(Get-TidyHistory).Count | Should -Be 0
    }
    It 'lo que borraste después no frena el resto' { [void](Invoke-Tidy $place @(Get-TidyPlan $place $false) $null); [IO.File]::Delete("$place\Música\tema.mp3"); $r = Undo-Tidy @(Get-TidyHistory)[0].Id $null; $r.Vueltos | Should -Be 3; $r.Faltan | Should -Be 1 }
}

Describe 'Tareas programadas' {
    BeforeAll { function New-Task($what, $time, $days, $date = '', $made = '2026-12-01', $last = $null) { @{ Id = [guid]::NewGuid().ToString('N'); Que = $what; Hora = $time; Dias = $days; Dia = $date; Creada = ([DateTime]$made).ToString('o'); Ultima = $last } } }
    It '<Que> a las 22:30 y son las <Son>: <Toca>' -TestCases @(
        @{ Que = 'Limpiar'; Son = '2026-12-24 22:29'; Toca = $false }, @{ Que = 'Limpiar'; Son = '2026-12-24 22:31'; Toca = $true }, @{ Que = 'Limpiar'; Son = '2026-12-25 03:00'; Toca = $true }, @{ Que = 'Limpiar'; Son = '2026-12-25 08:00'; Toca = $false }
        @{ Que = 'Apagar'; Son = '2026-12-24 22:31'; Toca = $true }, @{ Que = 'Apagar'; Son = '2026-12-24 22:50'; Toca = $false }
    ) { param($Que, $Son, $Toca) Test-TaskDue (New-Task $Que '22:30' (0..6)) ([DateTime]$Son) | Should -Be $Toca }
    It 'una sola vez por turno, solo sus días y nunca por una hora anterior a crearla' {
        Test-TaskDue (New-Task 'Limpiar' '10:00' (0..6) '' '2026-12-01' '2026-12-24T10:00:30') ([DateTime]'2026-12-24 10:05') | Should -BeFalse
        Test-TaskDue (New-Task 'Limpiar' '10:00' @(1)) ([DateTime]'2026-12-24 10:05') | Should -BeFalse; Test-TaskDue (New-Task 'Limpiar' '10:00' @(4)) ([DateTime]'2026-12-24 10:05') | Should -BeTrue
        Test-TaskDue (New-Task 'Limpiar' '10:00' (0..6) '' '2026-12-24 11:00') ([DateTime]'2026-12-24 11:01') | Should -BeFalse; Test-TaskDue (New-Task 'Limpiar' 'mal' (0..6)) ([DateTime]'2026-12-24 10:05') | Should -BeFalse
    }
    It 'dice cuándo es la próxima' { Get-TaskNext (New-Task 'Limpiar' '10:00' @(1)) ([DateTime]'2026-12-24 12:00') | Should -Be ([DateTime]'2026-12-28 10:00'); Get-TaskNext (New-Task 'Apagar' '10:00' @() '2026-12-20') ([DateTime]'2026-12-24') | Should -BeNullOrEmpty }
    It 'se guarda, corre una vez y la de un solo día se va de la lista' {
        Add-ProgramTask 'Limpiar' '10:00' (0..6) ''; Add-ProgramTask 'Apagar' '10:00' @() '2026-12-24'; $settings = Get-Settings; foreach ($t in $settings.Tareas) { $t.Creada = '2026-12-01T00:00:00' }; Save-Settings $settings
        $now = [DateTime]'2026-12-24 10:02'; @(Get-DueTasks $now).Count | Should -Be 2; @(Get-DueTasks $now.AddMinutes(1)).Count | Should -Be 0; $left = @((Get-Settings).Tareas); $left.Count | Should -Be 1; $left[0].Que | Should -Be 'Limpiar'
        Remove-ProgramTask $left[0].Id; @((Get-Settings).Tareas).Count | Should -Be 0; Get-DueTasks | Should -BeNullOrEmpty
    }
    It 'nombra los días' { Format-TaskDays (New-Task 'Limpiar' '1:00' (0..6)) | Should -Be 'Todos los días'; Format-TaskDays (New-Task 'Limpiar' '1:00' (1..5)) | Should -Be 'De lunes a viernes'; Format-TaskDays (New-Task 'Limpiar' '1:00' @(2)) | Should -Be 'Martes' }
}

Describe 'Informe mensual' {
    It 'arma una página completa y no deja pasar código en los nombres' {
        $data = @{ Fecha = [DateTime]'2026-12-24'; Liberado = @([pscustomobject]@{ Mes = [DateTime]'2026-11-01'; Bytes = 2GB }, [pscustomobject]@{ Mes = [DateTime]'2026-12-01'; Bytes = 1GB }); Unidades = @([pscustomobject]@{ Nombre = 'C:'; Libre = 50GB; Total = 100GB })
            Arranque = [pscustomobject]@{ Fecha = [DateTime]'2026-12-20'; Segundos = 31; Antes = 50; Ahora = 30 }; Calor = [pscustomobject]@{ Meses = @([pscustomobject]@{ Mes = [DateTime]'2026-12-01'; Grados = 66; Max = 74 }) }
            Discos = @([pscustomobject]@{ Nombre = 'Disco <script>'; Tipo = 'SSD'; Estado = 'Bien'; Desgaste = 3 }); Juegos = @([pscustomobject]@{ Nombre = 'Uno & dos'; Minutos = 600; Fps = 80; Texto = 'anda como siempre' }); Velocidad = Get-SpeedReport @(@{ Fecha = '2026-12-01T00:00:00'; Nucleo = 100; Todos = 500; Memoria = 9.5; Lectura = 500; Escritura = 400; Sueltas = 9000 }) @() }
        $page = ConvertTo-MonthPage $data; foreach ($part in '2,0 GB|2\.0 GB', '31 segundos', '66 °C', '&lt;script&gt;', 'Uno &amp; dos', '3 %', '9[.,]5 GB/s', 'width:55%') { $page | Should -Match $part }
        $page | Should -Not -Match '<script'; $page | Should -Not -Match 'https?://'; ([regex]::Matches($page, '<section>')).Count | Should -Be 7
    }
    It 'sin datos igual sale' { ConvertTo-MonthPage @{ Fecha = Get-Date } | Should -BeLike '*</html>*' }
}
