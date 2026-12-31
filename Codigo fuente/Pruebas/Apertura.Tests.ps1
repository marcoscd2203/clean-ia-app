# Pruebas de la apertura: pantalla de carga, ícono y permisos de Windows (Pester 5 o posterior, Windows PowerShell 5.1).

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) {
        Add-Type -Path (Join-Path $source 'Ayudantes.cs'), (Join-Path $source 'Diagnostico.cs'), (Join-Path $source 'Herramientas.cs'), (Join-Path $source 'Guardia.cs'), (Join-Path $source 'Limpieza.cs'), (Join-Path $source 'Sugerencias.cs'), (Join-Path $source 'Ventana.cs') -ReferencedAssemblies System.Windows.Forms, System.Drawing
    }
    . (Join-Path $source 'Motor.ps1')
    $ui = [IO.File]::ReadAllText((Join-Path $source 'Limpiador-IA.ps1'))
}

Describe 'Pantalla de carga' {
    AfterEach { [Splash]::Close() }
    It 'se abre una sola vez, acepta avances y se cierra' {
        [Splash]::IsOpen | Should -BeFalse
        [Splash]::Open('1.2.3', $true, $null)
        [Splash]::Open('1.2.3', $true, $null)
        [Splash]::IsOpen | Should -BeTrue
        [Splash]::Report(0.5, 'Preparando…')
        [Splash]::Watch([hashtable]::Synchronized(@{ Texto = 'Midiendo…'; Avance = 0.3 }))
        Start-Sleep -Milliseconds 200
        [Splash]::Close()
        [Splash]::IsOpen | Should -BeFalse
    }
    It 'al cerrarla se va de verdad, aunque la pidan cerrar apenas se abre, y se puede volver a abrir' {
        $calm = [Splash]::Calm; [Splash]::Calm = $true
        $wait = { $clock = [Diagnostics.Stopwatch]::StartNew(); while ([Splash]::Alive -and $clock.ElapsedMilliseconds -lt 5000) { Start-Sleep -Milliseconds 50 } }
        try {
            foreach ($round in 1, 2) {
                [Splash]::Open('1.2.3', $true, $null)
                [Splash]::Alive | Should -Be 1
                [Splash]::Close()
                & $wait
                [Splash]::Alive | Should -Be 0
                [Splash]::IsOpen | Should -BeFalse
            }
        } finally { [Splash]::Calm = $calm }
    }
    It 'si tarda más de 3 segundos en armarse, igual se cierra y no se abre otra' {
        $calm = [Splash]::Calm; [Splash]::Calm = $true; [Splash]::SlowStart = 3500
        try {
            [Splash]::Open('1.2.3', $true, $null)
            [Splash]::Open('1.2.3', $true, $null)
            [Splash]::Close()
            $clock = [Diagnostics.Stopwatch]::StartNew(); while ($clock.ElapsedMilliseconds -lt 6000 -and ($clock.ElapsedMilliseconds -lt 1500 -or [Splash]::Alive)) { Start-Sleep -Milliseconds 50 }
            [Splash]::Alive | Should -Be 0
            [Splash]::IsOpen | Should -BeFalse
        } finally { [Splash]::SlowStart = 0; [Splash]::Calm = $calm }
    }
    It 'sin abrir, avisar o cerrar no falla' {
        { [Splash]::Report(1, 'x'); [Splash]::Watch($null); [Splash]::Close() } | Should -Not -Throw
    }
    It 'el anillo se llena con el avance' {
        [AppMark]::Folder = Join-Path $source 'Icono'
        $count = { param($part) $b = [AppMark]::Render(64, $part); $n = 0; foreach ($x in 0..63) { foreach ($y in 0..63) { if ($b.GetPixel($x, $y).G -gt 225) { $n++ } } }; $b.Dispose(); $n }
        $empty = & $count 0; $half = & $count 0.5; $full = & $count 1
        $half | Should -BeGreaterThan $empty
        $full | Should -BeGreaterThan $half
    }
    It 'la entrada anima el logo y termina igual que sin animación' {
        [AppMark]::Folder = Join-Path $source 'Icono'
        $hash = { param($m) $b = [Splash]::Preview('1.2.3', $true, 0.3, 'x', $m); $ms = New-Object IO.MemoryStream; $b.Save($ms, [Drawing.Imaging.ImageFormat]::Png); $b.Dispose(); [Convert]::ToBase64String([Security.Cryptography.SHA256]::Create().ComputeHash($ms.ToArray())) }
        $frames = @(0.1, 0.5, 0.9, 1.2 | ForEach-Object { & $hash $_ })
        @($frames | Select-Object -Unique).Count | Should -Be 4
        # Al terminar, el logo queda igual al quieto: no salta.
        $mark = { param($m) $b = New-Object Drawing.Bitmap 160, 160; $g = [Drawing.Graphics]::FromImage($b); $g.Clear([Drawing.Color]::Black); $box = New-Object Drawing.RectangleF 20, 20, 120, 120; if ($m -lt 0) { [AppMark]::Draw($g, $box, 0.3, 1) } else { [AppMark]::DrawIntro($g, $box, 0.3, 1, $m, [Drawing.Color]::Black) }; $g.Dispose(); $b }
        $still = & $mark (-1); $end = & $mark ([AppMark]::IntroLength - 0.02); $off = 0
        foreach ($x in 0..159) { foreach ($y in 0..159) { $p = $still.GetPixel($x, $y); $q = $end.GetPixel($x, $y); if ([Math]::Abs($p.R - $q.R) + [Math]::Abs($p.G - $q.G) + [Math]::Abs($p.B - $q.B) -gt 60) { $off++ } } }
        $off | Should -BeLessThan 260
    }
    It 'el logo guardado se ve igual que el recién dibujado' {
        [AppMark]::Folder = Join-Path $source 'Icono'
        # Con el lienzo corrido no usa la copia guardada: sirve para comparar.
        $mark = { param($move, $pulse) $b = New-Object Drawing.Bitmap 160, 160; $g = [Drawing.Graphics]::FromImage($b); $g.Clear([Drawing.Color]::Black); $g.TranslateTransform($move, $move); [AppMark]::Draw($g, (New-Object Drawing.RectangleF (20.5 - $move), (20 - $move), 120, 120), 0.4, $pulse); $g.Dispose(); $b }
        foreach ($pulse in 1, 1.06) {
            $fresh = & $mark 10 $pulse; [void](& $mark 0 $pulse); $kept = & $mark 0 $pulse; $worst = 0
            foreach ($x in 0..159) { foreach ($y in 0..159) { $p = $fresh.GetPixel($x, $y); $q = $kept.GetPixel($x, $y); $worst = [Math]::Max($worst, [Math]::Max([Math]::Abs($p.R - $q.R), [Math]::Max([Math]::Abs($p.G - $q.G), [Math]::Abs($p.B - $q.B)))) } }
            $worst | Should -BeLessThan 6
            $fresh.GetPixel(80, 80).G + $fresh.GetPixel(60, 60).G | Should -BeGreaterThan 0
        }
    }
    It 'sin animaciones se abre directo y se cierra enseguida' {
        [Splash]::Calm = $true
        try {
            [Splash]::Open('1.2.3', $true, $null); $watch = [Diagnostics.Stopwatch]::StartNew(); [Splash]::Close()
            while ([Windows.Forms.Application]::OpenForms.Count -and $watch.ElapsedMilliseconds -lt 3000) { Start-Sleep -Milliseconds 20 }
            $watch.ElapsedMilliseconds | Should -BeLessThan 1500
        } finally { [Splash]::Calm = $false }
    }
}

Describe 'Ícono' {
    It 'el .ico trae todos los tamaños que usa Windows y se puede leer' {
        $bytes = [IO.File]::ReadAllBytes((Join-Path $source 'Limpiador-IA.ico'))
        $sizes = @(for ($i = 0; $i -lt [BitConverter]::ToUInt16($bytes, 4); $i++) { $w = [int]$bytes[6 + 16 * $i]; if ($w) { $w } else { 256 } })
        $sizes | Should -Be @(16, 20, 24, 32, 40, 48, 64, 96, 128, 256)
        foreach ($size in 16, 32, 48) {
            $icon = New-Object Drawing.Icon((Join-Path $source 'Limpiador-IA.ico'), $size, $size)
            $icon.Width | Should -Be $size
            $picture = $icon.ToBitmap()
            # Tiene la N celeste y la estela blanca.
            $white = 0; $teal = 0
            foreach ($x in 0..($size - 1)) { foreach ($y in 0..($size - 1)) { $dot = $picture.GetPixel($x, $y); if ($dot.R -gt 200) { $white++ } elseif ($dot.G -gt 190 -and $dot.R -lt 60) { $teal++ } } }
            $white | Should -BeGreaterThan 5; $teal | Should -BeGreaterThan 15
            $picture.GetPixel(0, 0).A | Should -BeLessThan 60
            $picture.Dispose(); $icon.Dispose()
        }
    }
}

Describe 'Primer análisis' {
    It 'el trabajo en otro hilo es PowerShell válido' {
        $start = $ui.IndexOf("`$refreshWork = @'"); $end = $ui.IndexOf("`n'@", $start)
        $work = $ui.Substring($start, $end - $start) -replace "^\`$refreshWork = @'\r?\n", ''
        $errors = $null
        [void][Management.Automation.Language.Parser]::ParseInput($work, [ref]$null, [ref]$errors)
        $errors.Count | Should -Be 0
    }
}

Describe 'Permiso de administrador' {
    BeforeEach { $script:elevated = $false; $script:can = $true }
    It 'avisa si Windows va a preguntar' {
        Mock Test-Elevated { $script:elevated }
        Mock Test-CanElevate { $script:can }
        Mock Get-ItemProperty { [pscustomobject]@{ ConsentPromptBehaviorAdmin = $script:level } } -ParameterFilter { $LiteralPath -like '*Policies\System' }
        $script:level = 5; Test-ElevationPrompt | Should -BeTrue
        $script:level = 0; Test-ElevationPrompt | Should -BeFalse
        $script:can = $false; Test-ElevationPrompt | Should -BeTrue
        $script:elevated = $true; Test-ElevationPrompt | Should -BeFalse
    }
}
