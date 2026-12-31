# Pruebas de las fotos parecidas (Pester 5 o posterior, Windows PowerShell 5.1). Las fotos se dibujan acá mismo.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) {
        Add-Type -Path (Join-Path $source 'Ayudantes.cs'), (Join-Path $source 'Diagnostico.cs'), (Join-Path $source 'Herramientas.cs'), (Join-Path $source 'Guardia.cs'), (Join-Path $source 'Limpieza.cs'), (Join-Path $source 'Sugerencias.cs'), (Join-Path $source 'Ventana.cs') -ReferencedAssemblies System.Windows.Forms, System.Drawing
    }
    . (Join-Path $source 'Motor.ps1')
    . (Join-Path $source 'Aplicaciones.ps1')
    $dataFolder = Join-Path $TestDrive 'datos'
    $settingsFile = Join-Path $dataFolder 'ajustes.json'
    $learningFile = Join-Path $dataFolder 'aprendizaje.json'
    $quarantineFile = Join-Path $dataFolder 'cuarentena.json'
    $photos = Join-Path $TestDrive 'fotos'
    foreach ($folder in $dataFolder, $photos) { [void][IO.Directory]::CreateDirectory($folder) }

    function New-Photo([int]$seed, [int]$width, [int]$height) {
        $random = New-Object Random $seed
        $bitmap = New-Object Drawing.Bitmap $width, $height
        $graphics = [Drawing.Graphics]::FromImage($bitmap)
        $graphics.Clear([Drawing.Color]::FromArgb($random.Next(255), $random.Next(255), $random.Next(255)))
        for ($i = 0; $i -lt 40; $i++) {
            $brush = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(200, $random.Next(255), $random.Next(255), $random.Next(255)))
            $graphics.FillEllipse($brush, [float](($random.NextDouble() - 0.1) * $width), [float](($random.NextDouble() - 0.1) * $height), [float]($random.NextDouble() * $width * 0.4), [float]($random.NextDouble() * $height * 0.4))
            $brush.Dispose()
        }
        $graphics.Dispose()
        return $bitmap
    }
    function Save-Photo($bitmap, [string]$name, [string]$format = 'Png', [string]$taken = '') {
        if ($taken) {
            $property = [Runtime.Serialization.FormatterServices]::GetUninitializedObject([Drawing.Imaging.PropertyItem])
            $property.Id = 0x9003; $property.Type = 2; $property.Value = [Text.Encoding]::ASCII.GetBytes("$taken`0"); $property.Len = $property.Value.Length
            $bitmap.SetPropertyItem($property)
        }
        $path = Join-Path $photos $name
        $bitmap.Save($path, [Drawing.Imaging.ImageFormat]::$format)
        return $path
    }
    function Find-Pairs([string[]]$paths) { return @([PhotoIndex]::FindSimilar($paths, (Join-Path $dataFolder 'fotos.txt'), $null)) }
}

Describe 'Fotos parecidas' {
    It 'reconoce la misma foto achicada y conserva la grande' {
        $big = New-Photo 1 1500 1000
        $small = New-Object Drawing.Bitmap $big, 600, 400
        $a = Save-Photo $big 'grande.png'; $b = Save-Photo $small 'chica.jpg' 'Jpeg'
        $pairs = Find-Pairs @($b, $a)
        $pairs.Count | Should -Be 1
        $pairs[0].Keep.Path | Should -Be $a
        $pairs[0].Copy.Path | Should -Be $b
        # La segunda vez sale de lo guardado y da lo mismo.
        (Find-Pairs @($b, $a)).Count | Should -Be 1
        $big.Dispose(); $small.Dispose()
    }
    It 'no confunde fotos distintas' {
        $paths = foreach ($seed in 10..21) { $photo = New-Photo $seed 900 600; Save-Photo $photo "otra$seed.png"; $photo.Dispose() }
        (Find-Pairs $paths).Count | Should -Be 0
    }
    It 'dos tomas en momentos distintos son dos fotos' {
        $photo = New-Photo 30 900 600
        $a = Save-Photo $photo 'toma1.jpg' 'Jpeg' '2026:01:01 10:00:00'
        $small = New-Object Drawing.Bitmap $photo, 600, 400
        $b = Save-Photo $small 'toma2.jpg' 'Jpeg' '2026:01:01 10:00:02'
        $c = Save-Photo $small 'toma3.jpg' 'Jpeg' '2026:01:01 10:00:00'
        $pairs = Find-Pairs @($a, $b, $c)
        $pairs.Count | Should -Be 1
        $pairs[0].Copy.Path | Should -Be $c
        $photo.Dispose(); $small.Dispose()
    }
    It 'no compara hojas en blanco, archivos rotos ni copias idénticas' {
        $paths = foreach ($size in 400, 800) { $page = New-Object Drawing.Bitmap $size, $size; $g = [Drawing.Graphics]::FromImage($page); $g.Clear([Drawing.Color]::White); $g.Dispose(); Save-Photo $page "hoja$size.png"; $page.Dispose() }
        $broken = Join-Path $photos 'rota.jpg'; [IO.File]::WriteAllText($broken, 'no soy una foto')
        $photo = New-Photo 40 900 600; $same = Save-Photo $photo 'igual.png'; $photo.Dispose()
        $twin = Join-Path $photos 'gemela.png'; [IO.File]::Copy($same, $twin, $true)
        (Find-Pairs (@($paths) + $broken + $same + $twin)).Count | Should -Be 0
    }
    It 'nunca entra en la limpieza automática ni viene marcada' {
        $Categories['parecidas'].APedido | Should -BeTrue
        $big = New-Photo 50 1500 1000; $small = New-Object Drawing.Bitmap $big, 900, 600
        $folder = Join-Path $photos 'vigilada'; [void][IO.Directory]::CreateDirectory($folder)
        [void](Save-Photo $big 'vigilada\a.png'); [void](Save-Photo $small 'vigilada\b.png')
        $big.Dispose(); $small.Dispose()
        Mock Test-SafePath { $true }
        Mock Get-Settings { @{ CarpetasVigiladas = @($folder); Exclusiones = @([Environment]::GetFolderPath('MyPictures')); Niveles = @{}; DiasCuarentena = 14 } }
        $found = Get-SimilarPhotos $null
        $mine = @($found.Lista | Where-Object { $_.Nombre -eq 'b.png' })
        $mine.Count | Should -Be 1
        $mine[0].Confianza | Should -Not -Be 'Alta'
        [IO.File]::Delete("$folder\a.png")
        { Move-ToQuarantine $mine[0] (Get-Settings) } | Should -Throw '*El otro archivo ya no existe*'
        [IO.File]::Exists("$folder\b.png") | Should -BeTrue
    }
}
