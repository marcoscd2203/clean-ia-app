# Pruebas de la página Rendimiento: lo que mide, cómo elige los programas y cómo dibuja (Pester 5 o posterior, Windows PowerShell 5.1).

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) {
        Add-Type -Path (Join-Path $source 'Ayudantes.cs'), (Join-Path $source 'Diagnostico.cs'), (Join-Path $source 'Herramientas.cs'), (Join-Path $source 'Guardia.cs'), (Join-Path $source 'Limpieza.cs'), (Join-Path $source 'Sugerencias.cs'), (Join-Path $source 'Ventana.cs') -ReferencedAssemblies System.Windows.Forms, System.Drawing
    }
    # Sin una ventana que las dibuje, las animaciones quedarían empezadas para las pruebas que siguen.
    $motionWas = [Motion]::Off; [Motion]::Off = $true
    $born = [DateTime]'2026-12-25'
    function New-Use($id, $name, $seconds, $memory, $read, $started = $born) { $use = New-Object ProgramUse; $use.Id = $id; $use.Name = $name; $use.Seconds = $seconds; $use.Memory = $memory; $use.Read = $read; $use.Started = $started; $use }
    function New-Photo($uses) { $photo = New-Object 'Collections.Generic.Dictionary[int,ProgramUse]'; foreach ($use in $uses) { $photo[$use.Id] = $use }; , $photo }
    # Cuántos puntos de una zona tienen ese color, más o menos.
    function Measure-Color($bitmap, $color, $area) { $n = 0; for ($x = $area.Left; $x -lt $area.Right; $x += 2) { for ($y = $area.Top; $y -lt $area.Bottom; $y += 2) { $p = $bitmap.GetPixel($x, $y); if ([Math]::Abs($p.R - $color.R) + [Math]::Abs($p.G - $color.G) + [Math]::Abs($p.B - $color.B) -lt 40) { $n++ } } }; $n }
    function Get-Picture($control) { $control.CreateControl(); [void]$control.Handle; $bitmap = New-Object Drawing.Bitmap($control.Width, $control.Height); $control.DrawToBitmap($bitmap, (New-Object Drawing.Rectangle(0, 0, $control.Width, $control.Height))); $bitmap }
}

AfterAll { [Motion]::Off = $motionWas }

Describe 'Cartel sobre el juego' {
    It 'entra en la pantalla, no toma el foco y deja pasar los clics' {
        foreach ($screen in (New-Object Drawing.Rectangle(0, 0, 1920, 1080)), (New-Object Drawing.Rectangle(1920, 0, 800, 600))) {
            $note = New-Object GameNotice('Juego de ejemplo no va a andar de manera óptima', ('Programa de ejemplo está abierto y usa 5,9 GB de la memoria de la placa de video. ' * 2), $screen, [single]1.25, 5)
            try {
                $screen.Contains($note.Bounds) | Should -BeTrue
                $style = $note.GetType().GetProperty('CreateParams', [Reflection.BindingFlags]'Instance,NonPublic').GetValue($note, $null).ExStyle
                ($style -band 0x08000020) | Should -Be 0x08000020
            } finally { $note.Dispose() }
        }
    }
}

Describe 'Lo que usa cada programa' {
    It 'junta los procesos de un programa y reparte el procesador entre todos los núcleos' {
        $before = New-Photo @((New-Use 10 'navegador' 100 1GB 0), (New-Use 11 'navegador' 50 1GB 0), (New-Use 12 'juego' 0 4GB 0))
        $after = New-Photo @((New-Use 10 'navegador' 102 1GB 0), (New-Use 11 'navegador' 52 2GB 20MB), (New-Use 12 'juego' 8 4GB 0))
        $all = [PerfMonitor]::Compare($before, $after, 2.0, 8, $null)
        $browser = $all | Where-Object { $_.Name -eq 'navegador' }
        $browser.Cpu | Should -Be 25; $browser.Memory | Should -Be 3GB; $browser.Disk | Should -Be 10MB
        ($all | Where-Object { $_.Name -eq 'juego' }).Cpu | Should -Be 50
    }
    It 'un número de proceso que se volvió a usar no hereda lo del anterior' {
        $all = [PerfMonitor]::Compare((New-Photo @(New-Use 10 'viejo' 5 1GB 0)), (New-Photo @(New-Use 10 'nuevo' 500 1GB 9GB $born.AddMinutes(5))), 2.0, 8, $null)
        $all.Count | Should -Be 1; $all[0].Cpu | Should -Be 0; $all[0].Disk | Should -Be 0
    }
    It 'ordena por la pieza elegida y deja afuera lo que no usa nada' {
        $gpu = New-Object 'Collections.Generic.Dictionary[int,double]'; $gpu[2] = 80
        $all = [PerfMonitor]::Compare((New-Photo @((New-Use 1 'a' 0 1GB 0), (New-Use 2 'b' 0 3GB 0), (New-Use 3 'c' 0 2GB 0))), (New-Photo @((New-Use 1 'a' 4 1GB 0), (New-Use 2 'b' 0 3GB 0), (New-Use 3 'c' 1 2GB 0))), 2.0, 4, $gpu)
        ([PerfMonitor]::Pick($all, 'cpu', 5) | ForEach-Object Name) | Should -Be @('a', 'c')
        ([PerfMonitor]::Pick($all, 'ram', 2) | ForEach-Object Name) | Should -Be @('b', 'c')
        ([PerfMonitor]::Pick($all, 'gpu', 5) | ForEach-Object Name) | Should -Be @('b')
        [PerfMonitor]::Pick($all, 'disco', 5).Count | Should -Be 0
    }
}

Describe 'Números de la red' {
    It 'el tope del gráfico es redondo y siempre alcanza' {
        [PerfMonitor]::Ceiling([double[]]@(), [double[]]@()) | Should -Be 125000
        foreach ($mb in 0.3, 1, 7, 44, 95, 380, 940) { $bytes = $mb * 1e6 / 8; $top = [PerfMonitor]::Ceiling([double[]]@(0, $bytes), [double[]]@()); $top | Should -BeGreaterOrEqual $bytes; ($top * 8 / 1e6) | Should -BeIn 1, 2, 5, 10, 20, 50, 100, 200, 500, 1000, 2000 }
        [PerfMonitor]::Ceiling([double[]]@(0), [double[]]@(5e6)) | Should -Be 6250000
    }
    It 'pasa bytes a bits y elige la unidad' {
        [PerfMonitor]::Bits(1000) | Should -Be '8 kb/s'; [PerfMonitor]::Bits(12.5e6) | Should -Be '100 Mb/s'; [PerfMonitor]::Bits(125e6) | Should -Match '^1[.,]0 Gb/s$'
        [PerfMonitor]::Bytes(2048) | Should -Be '2 KB/s'; [PerfMonitor]::Bytes(200MB) | Should -Be '200 MB/s'
    }
}

Describe 'El medidor' {
    It 'mide esta PC, se detiene cuando se le pide y vuelve a empezar' {
        $monitor = New-Object PerfMonitor
        try {
            $monitor.Running | Should -BeFalse; $monitor.Count | Should -Be 0
            $monitor.Start()
            foreach ($i in 1..80) { if ($monitor.Count -ge 3) { break }; Start-Sleep -Milliseconds 250 }
            $monitor.Count | Should -BeGreaterOrEqual 3
            $last = $monitor.Last; $last['ram-total'] | Should -BeGreaterThan 0.5; $last['cpu-uso'] | Should -BeIn (0..100); $last['ram-gb'] | Should -BeLessThan $last['ram-total']
            $monitor.Cores.Count | Should -Be ([Environment]::ProcessorCount); foreach ($core in $monitor.Cores) { $core | Should -BeGreaterOrEqual 0; $core | Should -BeLessOrEqual 100 }
            $monitor.Series('ram-uso').Count | Should -BeGreaterOrEqual 3; $monitor.Series('no-existe').Count | Should -Be 0
            $monitor.Top('ram', 5).Count | Should -Be 5
            $monitor.Stop(); Start-Sleep -Milliseconds 1500; $count = $monitor.Count; Start-Sleep -Milliseconds 1500
            $monitor.Running | Should -BeFalse; $monitor.Count | Should -Be $count
            $monitor.Start(); foreach ($i in 1..60) { if ($monitor.Count -gt $count) { break }; Start-Sleep -Milliseconds 250 }
            $monitor.Count | Should -BeGreaterThan $count
        } finally { $monitor.Dispose() }
    }
}

Describe 'Entrar y salir muy rápido' {
    It 'no se cae ni queda midiendo' {
        $monitor = New-Object PerfMonitor
        foreach ($i in 1..15) { $monitor.Start(); Start-Sleep -Milliseconds (20 * ($i % 4)); $monitor.Stop() }
        Start-Sleep -Seconds 2; $count = $monitor.Count; Start-Sleep -Milliseconds 1300
        $monitor.Running | Should -BeFalse; $monitor.Count | Should -Be $count; $monitor.Dispose(); $monitor.Dispose()
    }
}

Describe 'El dibujo' {
    It 'la curva pasa por los puntos y nunca se va más allá de ellos' {
        $plot = New-Object Drawing.RectangleF(0, 0, 590, 100)
        $path = [PerfPaint]::Curve([double[]]@(0, 0, 100, 100, 0, 30, 0), $plot, 100, 0, 1, 60)
        $path.Flatten(); foreach ($point in $path.PathPoints) { $point.Y | Should -BeGreaterOrEqual -0.01; $point.Y | Should -BeLessOrEqual 100.01 }
        [Math]::Round($path.GetLastPoint().X) | Should -Be 590; $path.Dispose()
    }
    It 'las tarjetas dicen su valor, o que no hay datos' {
        $tile = New-Object PerfTile; $tile.Text = 'Memoria'; $tile.Size = New-Object Drawing.Size(150, 106)
        $tile.Show([double[]]@(40, 62), 100, 62, $true); $tile.AccessibleName | Should -Be 'Memoria: 62 %'
        $tile.Show([double[]]@(), 100, -1, $true); $tile.AccessibleName | Should -Be 'Memoria: Sin datos'
        (Get-Picture $tile).Dispose(); $tile.Dispose()
    }
    It 'cada pieza tiene su animación, con su color, y se mueve solo a la vista' {
        $looks = foreach ($part in 'cpu', 'ram', 'gpu', 'disco', 'red') {
            $scene = New-Object PerfScene; $scene.Size = New-Object Drawing.Size(210, 260); $scene.BackColor = [Drawing.Color]::White; $scene.Hue = [Drawing.Color]::FromArgb(36, 120, 208)
            $scene.Show($part, 50, 50, '%', 'Trabajando', $false, [double[]](10, 90, 50, 20), $true); $scene.Spinning = $true; $scene.Turning | Should -BeFalse -Because 'no está a la vista'
            $picture = Get-Picture $scene; $blue = 0; $look = ''
            for ($x = 50; $x -lt 160; $x += 3) { for ($y = 40; $y -lt 150; $y += 3) { $p = $picture.GetPixel($x, $y); if ($p.B -gt $p.R + 20) { $blue++; $look += '1' } else { $look += '0' } } }
            $blue | Should -BeGreaterThan 60 -Because $part; $picture.Dispose(); $scene.AccessibleName | Should -Be '50 %, Trabajando'; $scene.Dispose(); $look
        }
        @($looks | Select-Object -Unique).Count | Should -Be 5
    }
    It 'al moverse no le borra pedazos al anillo' {
        $paint = [PerfScene].GetMethod('OnPaint', [Reflection.BindingFlags]'NonPublic,Instance'); $disc = [PerfScene].GetMethod('Disc', [Reflection.BindingFlags]'NonPublic,Instance')
        foreach ($part in 'cpu', 'ram', 'gpu', 'disco', 'red') {
            $scene = New-Object PerfScene; $scene.Size = New-Object Drawing.Size(210, 260); $scene.Hue = [Drawing.Color]::FromArgb(36, 120, 208); $scene.Show($part, 100, 100, '%', 'A pleno', $false, [double[]](10, 90), $false)
            $whole = Get-Picture $scene; $again = Get-Picture $scene; $g = [Drawing.Graphics]::FromImage($again); $area = $disc.Invoke($scene, $null)
            $g.SetClip($area); $with = New-Object Windows.Forms.PaintEventArgs($g, $area); [void]$paint.Invoke($scene.PSObject.BaseObject, [object[]]@($with.PSObject.BaseObject)); $g.Dispose(); $other = 0
            for ($x = 0; $x -lt 210; $x += 2) { for ($y = 0; $y -lt 260; $y += 2) { if ([Math]::Abs($whole.GetPixel($x, $y).R - $again.GetPixel($x, $y).R) -gt 12) { $other++ } } }
            $other | Should -Be 0 -Because $part; $whole.Dispose(); $again.Dispose(); $scene.Dispose()
        }
    }
    It 'el gráfico marca el uso, y sin datos lo dice' {
        $chart = New-Object PerfChart; $chart.Size = New-Object Drawing.Size(600, 300); $chart.BackColor = [Drawing.Color]::White; $chart.Hue = [Drawing.Color]::FromArgb(214, 64, 159); $chart.EmptyText = 'Midiendo…'
        $area = New-Object Drawing.Rectangle(0, 50, 600, 180)
        $chart.Show([double[]]@(), $null, 100, '%', $null, $true, $false); $picture = Get-Picture $chart; Measure-Color $picture $chart.Hue $area | Should -Be 0; $picture.Dispose()
        $chart.SetTexts('Placa de video', 'Una placa', [string[]]@('Temperatura'), [string[]]@('60 °C')); $chart.AccessibleName | Should -Be 'Placa de video; Una placa; Temperatura: 60 °C'
        $chart.Show([double[]](1..60), $null, 100, '%', [double[]]@(10, 90), $true, $false); $picture = Get-Picture $chart; Measure-Color $picture $chart.Hue $area | Should -BeGreaterThan 100; $picture.Dispose(); $chart.Dispose()
    }
    It 'los programas se leen en orden, y sin ninguno queda la explicación' {
        $rows = New-Object PerfRows; $rows.Size = New-Object Drawing.Size(600, 150); $rows.EmptyText = 'Nada'
        $rows.SetRows([string[]]@('Uno', 'Dos'), [string[]]@('9 %', '3 %'), [double[]]@(1, 5), $false); $rows.Count | Should -Be 2; $rows.AccessibleName | Should -Be 'Uno: 9 %; Dos: 3 %'
        $rows.SetRows([string[]]@('Dos', 'Uno'), [string[]]@('9 %', '3 %'), [double[]]@(1, 0.5), $true); $rows.AccessibleName | Should -Be 'Dos: 9 %; Uno: 3 %'; (Get-Picture $rows).Dispose()
        $rows.SetRows([string[]]@(), [string[]]@(), [double[]]@(), $true); $rows.AccessibleName | Should -Be 'Nada'; (Get-Picture $rows).Dispose(); $rows.Dispose()
    }
}

Describe 'Los ventiladores' {
    BeforeAll {
        function New-Fan($name, $rpm, $percent = -1, $board = $true, $cooler = $false) { $fan = New-Object PcFan; $fan.Name = $name; $fan.Rpm = $rpm; $fan.Percent = $percent; $fan.Board = $board; $fan.Cooler = $cooler; $fan }
        function New-FanList($fans) { $list = New-Object Collections.Generic.List[PcFan]; foreach ($fan in $fans) { $list.Add($fan) }; , $list }
        function New-Names { , (New-Object 'Collections.Generic.HashSet[string]') }
    }
    It 'entiende lo que manda el lector y descarta lo que no sirve' {
        $heat = 0.0; $fans = [BoardFans]::Parse("ventiladores 1`nv`tCPU Fan`t2250`nv`tSystem Fan #1`t0`nv`tPump Fan`t99999`nv`tSystem Fan #1`t700`nbasura`nt`tCPU`t56`n", [ref]$heat)
        ($fans | ForEach-Object { "$($_.Name)=$($_.Rpm)" }) | Should -Be @('Procesador=2250', 'Gabinete 1=0', 'Gabinete 1 (2)=700'); $heat | Should -Be 56
        $fans[0].Cooler | Should -BeTrue; $fans[1].Cooler | Should -BeFalse
        [BoardFans]::Parse('otra cosa', [ref]$heat) | Should -BeNullOrEmpty
    }
    It 'pone en castellano los nombres de las placas' {
        foreach ($pair in @('CPU Fan', 'Procesador'), @('CPU Optional Fan', 'Procesador 2'), @('System Fan #2', 'Gabinete 2'), @('Chassis Fan #3', 'Gabinete 3'), @('W_PUMP+', 'Bomba de agua'), @('Fan #4', 'Ventilador 4'), @('MOS', 'MOS')) { [BoardFans]::Title($pair[0]) | Should -Be $pair[1] }
    }
    It 'lee la memoria compartida, y espera si se está escribiendo' {
        $name = 'Local\NitroSweepPrueba' + [guid]::NewGuid().ToString('N'); $heat = 0.0
        [BoardFans]::Read($name, [ref]$heat) | Should -BeNullOrEmpty
        $shared = [IO.MemoryMappedFiles.MemoryMappedFile]::CreateNew($name, 8192); $view = $shared.CreateViewAccessor()
        try {
            $text = [Text.Encoding]::UTF8.GetBytes("ventiladores 1`nv`tCPU Fan`t1500`n"); $view.Write(4, [int]$text.Length); $view.WriteArray(8, $text, 0, $text.Length)
            $view.Write(0, [int]3); [BoardFans]::Read($name, [ref]$heat) | Should -BeNullOrEmpty
            $view.Write(0, [int]4); @([BoardFans]::Read($name, [ref]$heat))[0].Rpm | Should -Be 1500
            $view.Write(4, [int]999999); [BoardFans]::Read($name, [ref]$heat) | Should -BeNullOrEmpty
        } finally { $view.Dispose(); $shared.Dispose() }
    }
    It 'muestra solo los conectados, y suma los que aparezcan' {
        $seen = New-Names
        $shown = [PerfMonitor]::Sort((New-FanList @((New-Fan 'Procesador' 1200), (New-Fan 'Gabinete 1' 0))), (New-FanList @(New-Fan 'Placa de video' 0 0 $false)), $seen)
        ($shown | ForEach-Object Name) | Should -Be @('Procesador', 'Placa de video')
        $shown = [PerfMonitor]::Sort((New-FanList @((New-Fan 'Procesador' 0), (New-Fan 'Gabinete 1' 0))), (New-FanList @()), $seen)
        ($shown | ForEach-Object Name) | Should -Be @('Procesador')
        $shown = [PerfMonitor]::Sort((New-FanList @((New-Fan 'Procesador' 900), (New-Fan 'Gabinete 1' 800))), (New-FanList @()), $seen)
        ($shown | ForEach-Object Name) | Should -Be @('Procesador', 'Gabinete 1')
    }
    It 'gira en proporción a sus vueltas, y parado no gira' {
        $slow = [PerfFans]::Pace((New-Fan 'a' 700)); [PerfFans]::Pace((New-Fan 'b' 1400)) | Should -Be (2 * $slow); [PerfFans]::Pace((New-Fan 'c' 0)) | Should -Be 0
        # A 30 cuadros por segundo, medio lugar entre aspas (20 grados) es el máximo antes de que parezca girar al revés.
        [PerfFans]::Pace((New-Fan 'd' 4500)) / 30 | Should -BeLessOrEqual 20
        [PerfFans]::Pace((New-Fan 'e' -1 50 $false)) | Should -BeGreaterThan 0
    }
    It 'entran todos, sin pisarse, con pocos o con muchos y en cualquier tamaño' {
        $flags = [Reflection.BindingFlags]'NonPublic,Instance'; $area = [PerfFans].GetMethod('Area', $flags); $square = [PerfFans].GetMethod('Square', $flags)
        foreach ($size in @(1100, 300), @(620, 190), @(500, 230)) { foreach ($many in 1, 2, 3, 5, 8, 12, 16) {
            $box = New-Object PerfFans; $box.Size = New-Object Drawing.Size($size[0], $size[1]); $box.SetFans([PcFan[]]@(1..$many | ForEach-Object { New-Fan "Gabinete $_" (500 + 50 * $_) }))
            $room = $area.Invoke($box, $null); $all = @(0..($many - 1) | ForEach-Object { $square.Invoke($box, [object[]]@([int]$_, $room.PSObject.BaseObject)) })
            foreach ($one in $all) { $one.Width | Should -BeGreaterOrEqual 24; $one.Left -ge 0 -and $one.Top -ge 0 -and $one.Right -le $size[0] -and $one.Bottom -le $size[1] | Should -BeTrue -Because "$many en $size" }
            for ($i = 0; $i -lt $many; $i++) { for ($j = $i + 1; $j -lt $many; $j++) { $all[$i].IntersectsWith($all[$j]) | Should -BeFalse } }
            $box.Dispose()
        } }
    }
    It 'dibuja uno por ventilador y dice cómo está cada uno' {
        $sheet = New-Object Drawing.Bitmap("$source\Icono\Turbina.png"); $sheet.Width | Should -Be ($sheet.Height * 6 / 4); $sheet.GetPixel(0, 0).A | Should -Be 0; $sheet.Dispose()
        [PerfFans]::Folder = Join-Path $source 'Icono'; $box = New-Object PerfFans; $box.Size = New-Object Drawing.Size(700, 260); $box.BackColor = [Drawing.Color]::White; $box.Hue = [Drawing.Color]::FromArgb(36, 120, 208); $box.EmptyText = 'Nada'
        $box.SetFans([PcFan[]]@()); $box.AccessibleName | Should -Be 'Nada'
        $box.SetFans([PcFan[]]@((New-Fan 'Procesador' 2250), (New-Fan 'Gabinete 1' 0), (New-Fan 'Placa de video' 0 0 $false))); $box.Count | Should -Be 3; $box.Turning | Should -BeFalse
        $box.AccessibleName | Should -Be 'Procesador: 2250 rpm, Girando; Gabinete 1: 0 rpm, Parado; Placa de video: 0 rpm, Parado: no hace falta'
        $picture = Get-Picture $box; foreach ($middle in 116, 349, 582) { $blue = 0; for ($x = $middle - 60; $x -lt $middle + 60; $x += 4) { for ($y = 40; $y -lt 150; $y += 4) { $p = $picture.GetPixel($x, $y); if ($p.B -gt $p.R + 30) { $blue++ } } }; $blue | Should -BeGreaterThan 100 }
        $picture.Dispose(); $box.Dispose()
    }
}

Describe 'La refrigeración del procesador' {
    It 'mira la temperatura junto con el trabajo' {
        foreach ($case in @(55, 6, 2250, $false, 'Bien'), @(84, 100, 2250, $false, 'Bien'), @(76, 5, 2250, $false, 'Revisar'), @(92, 100, 1500, $false, 'Revisar'), @(88, 10, 2250, $false, 'Problema'), @(98, 100, 2250, $false, 'Problema'), @(50, 5, 0, $true, 'Problema'), @(60, 20, -1, $false, 'Bien'), @(-1, 20, -1, $false, 'Nada')) {
            [Cooling]::Judge($case[0], $case[1], $case[2], $case[3]) | Should -Be $case[4] -Because "$($case[0]) grados con $($case[1]) %"
        }
    }
    It 'explica qué mirar, distinto con refrigeración líquida' {
        $tree = [Management.Automation.Language.Parser]::ParseFile("$source\Limpiador-IA.ps1", [ref]$null, [ref]$null)
        . ([scriptblock]::Create($tree.Find({ param($x) $x -is [Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq 'Get-CoolingText' }, $true).Extent.Text))
        $good = Get-CoolingText 'Bien' 55 6 2250 $true $true; $good.Titulo | Should -Be 'Funciona bien'; $good.Texto | Should -Match '55 °C con 6 %.*bomba gira a 2250 rpm'
        (Get-CoolingText 'Bien' 55 6 1200 $false $true).Texto | Should -Match 'Su ventilador gira a 1200 rpm'
        # La placa no nombra el del procesador, pero sí informa las vueltas: no puede decir que no las ve.
        $one = @([pscustomobject]@{ Name = 'Ventilador 2'; Rpm = 2228 }); $two = $one + [pscustomobject]@{ Name = 'Ventilador 3'; Rpm = 900 }
        (Get-CoolingText 'Bien' 72 67 -1 $false $true $one).Texto | Should -Match 'Ventilador 2 gira a 2228 rpm'
        (Get-CoolingText 'Bien' 72 67 -1 $false $true $two).Texto | Should -Match 'Veo 2 ventiladores girando, a 2228, 900 rpm'
        (Get-CoolingText 'Bien' 72 67 -1 $false $true @()).Texto | Should -Match 'No puedo ver las vueltas'
        (Get-CoolingText 'Problema' 50 5 0 $true $true).Texto | Should -Match '^La bomba giraba y se detuvo'
        (Get-CoolingText 'Problema' 98 20 900 $false $true).Texto | Should -Match 'disipador'
        (Get-CoolingText 'Nada' -1 5 -1 $false $false).Texto | Should -Match 'Ver los de la placa madre'
    }
    It 'muestra el resultado con un signo y no solo con color' {
        $health = New-Object PerfHealth; $health.Size = New-Object Drawing.Size(500, 100); $pictures = foreach ($state in 'Bien', 'Revisar', 'Problema') { $health.Show($state, 'Título', 'Texto'); $health.GoodColor = $health.WarnColor = $health.BadColor = [Drawing.Color]::Black; $picture = Get-Picture $health; $look = ''; for ($x = 10; $x -lt 45; $x++) { for ($y = 10; $y -lt 45; $y++) { $look += [int]($picture.GetPixel($x, $y).R -lt 90) } }; $picture.Dispose(); $look }
        @($pictures | Select-Object -Unique).Count | Should -Be 3; $health.AccessibleName | Should -Be 'Título. Texto'; $health.Dispose()
    }
}

Describe 'El tutorial para conectar ventiladores' {
    It 'tiene un dibujo distinto por cada paso, y no se pasa de los extremos' {
        $code = [IO.File]::ReadAllText("$source\Limpiador-IA.ps1"); $tree = [Management.Automation.Language.Parser]::ParseInput($code, [ref]$null, [ref]$null)
        . ([scriptblock]::Create($tree.Find({ param($x) $x -is [Management.Automation.Language.AssignmentStatementAst] -and $x.Left.Extent.Text -eq '$fanSteps' }, $true).Extent.Text)); $fanSteps.Count | Should -Be ([FanGuide]::Steps)
        $guide = New-Object FanGuide; $guide.Size = New-Object Drawing.Size(448, 330); $guide.ForeColor = [Drawing.Color]::Black; $guide.BackColor = [Drawing.Color]::White
        $looks = for ($i = 0; $i -lt [FanGuide]::Steps; $i++) { $guide.Step = $i; $picture = Get-Picture $guide; $look = ''; for ($x = 0; $x -lt 448; $x += 8) { for ($y = 0; $y -lt 330; $y += 8) { $look += [int]($picture.GetPixel($x, $y).GetBrightness() -lt 0.8) } }; $picture.Dispose(); $look }
        @($looks | Select-Object -Unique).Count | Should -Be ([FanGuide]::Steps); $guide.Step = 99; $guide.Step | Should -Be 6; $guide.Step = -4; $guide.Step | Should -Be 0; $guide.Moving | Should -BeFalse; $guide.Dispose()
    }
}

Describe 'La velocidad de los ventiladores' {
    BeforeAll {
        # Solo estas funciones: el motor entero no hace falta.
        $tree = [Management.Automation.Language.Parser]::ParseFile((Join-Path $source 'Motor.ps1'), [ref]$null, [ref]$null)
        foreach ($name in 'ConvertFrom-FanChoice', 'Get-FanWish', 'Get-FanOrders') { . ([scriptblock]::Create($tree.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name }, $true).Extent.Text)) }
        $said = "ventiladores 1`nv`tCPU Fan`t2100`nv`tSystem Fan #1`t0`nv`tSystem Fan #2`t800`nt`tCPU`t50`nm`t2`t0`t-`nc`t0`tcpu`t0`t-1`t50`t0`nc`t1`tplaca`t1`t-1`t30`t0`nc`t2`tplaca`t2`t45`t30`t1`nc`t3`tvideo`t0`t-1`t30`t0`nc`t99`tplaca`t0`t-1`t30`t0`nc`t4`tvideo`t1`t500`t30`t0`n"
    }
    BeforeEach { $heat = 0.0; $fans = [BoardFans]::Parse($said, [ref]$heat); $knobs = [BoardFans]::Knobs }
    It 'une cada control con su ventilador y descarta los que vienen mal' {
        $fans.Count | Should -Be 3; $knobs.Count | Should -Be 4; [BoardFans]::Version | Should -Be 2
        $fans[2].Knob.Wanted | Should -Be 45; $fans[2].Knob.Real | Should -Be 100; $fans[0].Knob.Rpm | Should -Be 2100
    }
    It 'reconoce al lector viejo, que solo mira' {
        [void][BoardFans]::Parse("ventiladores 1`nv`tCPU Fan`t2100`n", [ref]$heat); [BoardFans]::Version | Should -Be 1; [BoardFans]::Knobs.Count | Should -Be 0
    }
    It 'todos a la vez: respeta los mínimos y no toca un conector vacío' {
        @(Get-FanOrders $knobs @{ VentTodos = 'p30'; VentUno = ''; RefriLiquida = $false } $false) -join ',' | Should -Be '129,200,131,180,132,180'
    }
    It 'con refrigeración líquida la bomba no baja del 70 %' {
        Get-FanWish $knobs[0] @{ VentTodos = 'p30'; VentUno = ''; RefriLiquida = $true } $false | Should -Be 70
        Get-FanWish $knobs[0] @{ VentTodos = 'p100'; VentUno = ''; RefriLiquida = $true } $false | Should -Be 100
    }
    It 'uno por uno: solo los elegidos' {
        @(Get-FanOrders $knobs @{ VentTodos = 'p100'; VentUno = 'placa-2=auto;video-0=p80' } $false) -join ',' | Should -Be '131,251,132,230'
    }
    It 'solo al jugar: rápida durante el juego y automática después' {
        $settings = @{ VentTodos = 'auto'; VentUno = 'video-0=juego' }
        Get-FanWish $knobs[3] $settings $true | Should -Be 80; Get-FanWish $knobs[3] $settings $false | Should -Be -1
    }
    It 'la velocidad del perfil del juego manda al jugar y al salir se devuelve' {
        $settings = @{ VentTodos = ''; VentUno = ''; VentJuego = 'p100'; VentPrestado = $true }
        Get-FanWish $knobs[2] $settings $true | Should -Be 100; Get-FanWish $knobs[2] $settings $false | Should -Be -1
        $settings.VentTodos = 'p60'; Get-FanWish $knobs[2] $settings $true | Should -Be 100; Get-FanWish $knobs[2] $settings $false | Should -Be 60
        $settings.VentUno = 'placa-2=p45'; Get-FanWish $knobs[2] $settings $false | Should -Be 45
    }
    It 'si nunca se eligió nada no manda ninguna orden, y un texto dañado tampoco' {
        @(Get-FanOrders $knobs @{ VentTodos = ''; VentUno = '' } $true).Count | Should -Be 0
        (ConvertFrom-FanChoice 'cpu-0=p9999;x;placa-1=;=auto').Count | Should -Be 0
    }
    It 'no une los de la placa de video si no son la misma cantidad' {
        $one = New-Object 'Collections.Generic.List[PcFan]'; $one.Add((New-Object PcFan)); [PerfMonitor]::Join($one, $knobs); $one[0].Knob.Key | Should -Be 'video-0'
        $two = New-Object 'Collections.Generic.List[PcFan]'; $two.Add((New-Object PcFan)); $two.Add((New-Object PcFan)); [PerfMonitor]::Join($two, $knobs); $two[0].Knob | Should -BeNullOrEmpty
    }
}
