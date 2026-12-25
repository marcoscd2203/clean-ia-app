# Pruebas de la página Rendimiento: lo que mide, cómo elige los programas y cómo dibuja (Pester 5 o posterior, Windows PowerShell 5.1).

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) {
        Add-Type -Path (Join-Path $source 'Ayudantes.cs'), (Join-Path $source 'Diagnostico.cs'), (Join-Path $source 'Herramientas.cs') -ReferencedAssemblies System.Windows.Forms, System.Drawing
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
    It 'la turbina sale de la hoja de cuadros y toma el color de la pieza' {
        $sheet = New-Object Drawing.Bitmap("$source\Icono\Turbina.png"); $sheet.Width | Should -Be ($sheet.Height * 6 / 4); $sheet.GetPixel(0, 0).A | Should -Be 0; $sheet.Dispose()
        [PerfTurbine]::Folder = Join-Path $source 'Icono'
        $turbine = New-Object PerfTurbine; $turbine.Size = New-Object Drawing.Size(210, 260); $turbine.BackColor = [Drawing.Color]::White; $turbine.Hue = [Drawing.Color]::FromArgb(36, 120, 208)
        $turbine.Show(50, 50, '%', 'Trabajando', $false, $true); $turbine.Spinning = $true
        $turbine.Turning | Should -BeFalse -Because 'no está a la vista'
        $picture = Get-Picture $turbine; $blue = 0
        for ($x = 60; $x -lt 150; $x += 3) { for ($y = 50; $y -lt 140; $y += 3) { $p = $picture.GetPixel($x, $y); if ($p.B -gt $p.R + 30) { $blue++ } } }
        $blue | Should -BeGreaterThan 100; $picture.Dispose(); $turbine.AccessibleName | Should -Be '50 %, Trabajando'; $turbine.Dispose()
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
