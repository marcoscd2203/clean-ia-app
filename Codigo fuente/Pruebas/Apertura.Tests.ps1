# Pruebas de la apertura: pantalla de carga, ícono y permisos de Windows (Pester 5 o posterior, Windows PowerShell 5.1).

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) {
        Add-Type -Path (Join-Path $source 'Ayudantes.cs'), (Join-Path $source 'Diagnostico.cs') -ReferencedAssemblies System.Windows.Forms, System.Drawing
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
