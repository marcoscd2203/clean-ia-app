# Restos de programas, fotos parecidas, videos repetidos, elegir con cuál quedarse y ofrecer que una categoría se maneje sola: cada cosa se compara con el motor.
# Las fotos y los videos se fabrican acá: no se lee ninguno de la persona.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('VideoReader' -as [type])) { Add-Type -Path (& (Join-Path $source 'Fuentes.ps1')) -ReferencedAssemblies System.Windows.Forms, System.Drawing }
    foreach ($file in 'Motor.ps1', 'Aplicaciones.ps1', 'Cuidado.ps1') { . (Join-Path $source $file) }
    $home_ = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) ('PruebaCIA-pares-' + [guid]::NewGuid().ToString('N').Substring(0, 8)); [void][IO.Directory]::CreateDirectory($home_)
    # Ninguna ruta del motor puede quedar apuntando a los datos de verdad: primero se mudan todas, y cada prueba les pone su carpeta.
    $real = $dataFolder; $names = @{}; foreach ($one in Get-Variable) { if ($one.Value -is [string] -and $one.Name -ne 'real' -and ($one.Value -eq $real -or $one.Value.StartsWith("$real\"))) { $names[$one.Name] = $one.Value.Substring($real.Length); Set-Variable $one.Name ($home_ + $one.Value.Substring($real.Length)) } }
    if ($settingsFile -ne "$home_\ajustes.json" -or $videoFile -ne "$home_\videos.json") { throw 'Las rutas del motor no quedaron en la carpeta de prueba.' }
    function Set-Box([hashtable]$more = @{}) {
        $box = Join-Path $home_ ([guid]::NewGuid().ToString('N').Substring(0, 8)); $look = "$box\Vigilada"; [void][IO.Directory]::CreateDirectory($look); Set-Variable box $box -Scope 1; Set-Variable look $look -Scope 1
        # En el lugar de quien la llama: ahí las ve el motor.
        foreach ($name in $names.Keys) { Set-Variable $name "$box$($names[$name])" -Scope 1 }
        $settings = @{ InstalacionesIA = @{ Fecha = (Get-Date).ToString('o'); Lista = @() }; Exclusiones = @(); CarpetasVigiladas = @($look); DiasSinUso = 30; DiasCuarentena = 9; Niveles = @{} }; foreach ($key in $more.Keys) { $settings[$key] = $more[$key] }; Write-Json "$box\ajustes.json" $settings
    }
    function New-Picture([int]$seed, [int]$width, [int]$height) {
        $random = New-Object Random $seed; $bitmap = New-Object Drawing.Bitmap $width, $height; $g = [Drawing.Graphics]::FromImage($bitmap); $g.Clear([Drawing.Color]::FromArgb($random.Next(255), $random.Next(255), $random.Next(255)))
        for ($i = 0; $i -lt 40; $i++) { $brush = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(200, $random.Next(255), $random.Next(255), $random.Next(255))); $g.FillEllipse($brush, [float](($random.NextDouble() - 0.1) * $width), [float](($random.NextDouble() - 0.1) * $height), [float]($random.NextDouble() * $width * 0.4), [float]($random.NextDouble() * $height * 0.4)); $brush.Dispose() }
        $g.Dispose(); return $bitmap
    }
    function Save-Picture([int]$seed, [int]$width, [int]$height, [string]$path, [int]$smaller = 0) { $made = New-Picture $seed $width $height; if ($smaller) { $small = New-Object Drawing.Bitmap $made, ([int]($width / $smaller)), ([int]($height / $smaller)); $made.Dispose(); $made = $small }; $made.Save($path, $(if ($path -like '*.jpg') { [Drawing.Imaging.ImageFormat]::Jpeg } else { [Drawing.Imaging.ImageFormat]::Png })); $made.Dispose() }
    $mine = { param($one) "$($one.Id)|$($one.Category)|$($one.Name)|$($one.Bytes)|$($one.Days)|$($one.Score)|$($one.Confidence)|$($one.Reason)|$($one.Similar)|$($one.Detail -join '/')" }
    $theirs = { param($one) "$($one.Id)|$($one.Categoria)|$($one.Nombre)|$($one.Bytes)|$($one.Dias)|$($one.Puntaje)|$($one.Confianza)|$($one.Motivo)|$($one.Parecida)|$($one.Detalle -join '/')" }
    function Join-Lines($items, $line) { @($items | Where-Object { $_ } | ForEach-Object { & $line $_ } | Sort-Object) -join "`n" }

    # Un video de verdad, hecho por Windows con cinco fotos de un segundo. Sin códecs (un servidor, por ejemplo) devuelve falso.
    function New-Video([int[]]$seeds, [string]$quality, [string]$path) {
        try {
            Initialize-VideoReader; [void][Windows.Media.MediaProperties.MediaEncodingProfile, Windows.Media, ContentType = WindowsRuntime]; [void][Windows.Storage.StorageFolder, Windows.Storage, ContentType = WindowsRuntime]
            $film = New-Object Windows.Media.Editing.MediaComposition; $add = [Collections.Generic.ICollection[Windows.Media.Editing.MediaClip]].GetMethod('Add')
            foreach ($seed in $seeds) {
                $image = "$home_\cuadro$seed.png"; if (-not [IO.File]::Exists($image)) { Save-Picture $seed 1280 720 $image }
                $file = Wait-Video ([Windows.Storage.StorageFile]::GetFileFromPathAsync($image)) ([Windows.Storage.StorageFile]); [void]$add.Invoke($film.Clips, @((Wait-Video ([Windows.Media.Editing.MediaClip]::CreateFromImageFileAsync($file, [TimeSpan]::FromSeconds(1))) ([Windows.Media.Editing.MediaClip]))))
            }
            [IO.File]::WriteAllBytes($path, (New-Object byte[] 0)); $target = Wait-Video ([Windows.Storage.StorageFile]::GetFileFromPathAsync($path)) ([Windows.Storage.StorageFile])
            $work = $film.RenderToFileAsync($target, 'Fast', [Windows.Media.MediaProperties.MediaEncodingProfile]::CreateMp4([Windows.Media.MediaProperties.VideoEncodingQuality]::$quality)); $status = [Windows.Foundation.IAsyncInfo, Windows.Foundation, ContentType = WindowsRuntime].GetProperty('Status')
            for ($i = 0; $i -lt 200 -and [int]$status.GetValue($work) -eq 0; $i++) { Start-Sleep -Milliseconds 100 }; return [int]$status.GetValue($work) -eq 1 -and (New-Object IO.FileInfo $path).Length -gt 500KB
        } catch { Write-Host "sin video: $_"; return $false }
    }
}
AfterAll { [void][FileTools]::DeleteTree($home_) }

Describe 'Fotos parecidas en C#' {
    BeforeEach {
        Set-Box; Save-Picture 1 1500 1000 "$look\grande.png"; Save-Picture 1 1500 1000 "$look\chica.jpg" 2; Save-Picture 2 1500 1000 "$look\otra.png"; [IO.File]::Copy("$look\grande.png", "$look\igual.png")
    }
    It 'encuentra lo mismo que el motor y nunca con confianza alta' {
        $found = (New-Object Suggester $box).Photos($null, [string[]]@($look)); $found.Files | Should -Be 4; $found.Found.Count | Should -Be 1; $found.Found[0].Paths[0] | Should -Be "$look\chica.jpg"; $found.Found[0].Confidence | Should -Not -Be 'Alta'
        Mock Get-WatchedFiles { $list = New-Object 'Collections.Generic.List[IO.FileInfo]'; foreach ($one in [IO.Directory]::GetFiles($look)) { $list.Add([IO.FileInfo]$one) }; , $list }
        $old = Get-SimilarPhotos $null; $old.Fotos | Should -Be 4; (Join-Lines $found.Found $mine) | Should -Be (Join-Lines $old.Lista $theirs)
    }
    It 'ni con muchas aceptadas pasa de Media, y lo rechazado dos veces no vuelve' {
        Write-Json $learningFile @{ Aceptaciones = @{ parecidas = 9 }; Rechazos = @{}; Promociones = @{} }; [IO.File]::SetLastWriteTime("$look\chica.jpg", (Get-Date).AddYears(-3)); $one = (New-Object Suggester $box).Photos($null, [string[]]@($look)).Found[0]; $one.Score | Should -Be 70; $one.Confidence | Should -Be 'Media'
        Write-Json $learningFile @{ Aceptaciones = @{}; Rechazos = @{ $one.Id = 2 }; Promociones = @{} }; (New-Object Suggester $box).Photos($null, [string[]]@($look)).Found.Count | Should -Be 0
    }
    It 'mueve la que no elegiste, sea cual sea, y no toca nada si falta la otra' {
        $one = (New-Object Suggester $box).Photos($null, [string[]]@($look)).Found[0]; $choose = [MainWindow].GetMethod('Chosen', [Reflection.BindingFlags]'Static,NonPublic')
        $left = $choose.Invoke($null, @($one.PSObject.BaseObject, $one.Similar)); $left.Paths[0] | Should -Be "$look\chica.jpg"; $left.Similar | Should -Be $one.Similar
        $right = $choose.Invoke($null, @($one.PSObject.BaseObject, "$look\chica.jpg")); $right.Paths[0] | Should -Be $one.Similar; $right.Similar | Should -Be "$look\chica.jpg"; $right.Bytes | Should -Be ([IO.FileInfo]$one.Similar).Length
        [IO.File]::Move("$look\chica.jpg", "$look\x.jpg"); { (New-Object Suggester $box).Apply($right, 'Manual') } | Should -Throw '*otro archivo ya no existe*'; [IO.File]::Exists($one.Similar) | Should -BeTrue; [IO.File]::Move("$look\x.jpg", "$look\chica.jpg")
        [void](New-Object Suggester $box).Apply($right, 'Manual'); [IO.File]::Exists($one.Similar) | Should -BeFalse; [IO.File]::Exists("$look\chica.jpg") | Should -BeTrue; $item = @(Get-Quarantine)[0]; $item.Categoria | Should -Be 'parecidas'; [void](Restore-Quarantine $item.Id); [IO.File]::Exists($one.Similar) | Should -BeTrue
    }
    It 'en los duplicados elegidos a mano se vuelve a comparar byte por byte' {
        $one = New-Object Suggestion -Property @{ Id = 'z'; Category = 'duplicados'; Name = 'igual.png'; Reason = 'x'; Paths = [string[]]@("$look\igual.png"); Original = "$look\grande.png" }; $choose = [MainWindow].GetMethod('Chosen', [Reflection.BindingFlags]'Static,NonPublic')
        $right = $choose.Invoke($null, @($one.PSObject.BaseObject, "$look\igual.png")); $right.Paths[0] | Should -Be "$look\grande.png"; $right.Original | Should -Be "$look\igual.png"; Save-Picture 5 900 600 "$look\igual.png"; { (New-Object Suggester $box).Apply($right, 'Manual') } | Should -Throw; [IO.File]::Exists("$look\grande.png") | Should -BeTrue
    }
}

Describe 'Videos repetidos en C#' {
    BeforeAll { $films = "$home_\videos"; [void][IO.Directory]::CreateDirectory($films); $can = (New-Video @(1, 2, 3, 4, 5) 'HD1080p' "$films\grande.mp4") -and (New-Video @(1, 2, 3, 4, 5) 'HD720p' "$films\chico.mp4") -and (New-Video @(6, 7, 8, 9, 10) 'HD720p' "$films\otro.mp4"); [IO.File]::WriteAllBytes("$films\roto.mp4", (New-Object byte[] 600KB)) }
    It 'encuentra lo mismo que el motor' {
        if (-not $can) { Set-ItResult -Skipped -Because 'este Windows no sabe crear videos'; return }
        Set-Box; $found = (New-Object Suggester $box).Videos($null, [string[]]@($films)); $saved = [IO.File]::ReadAllText($videoFile); [IO.File]::Delete($videoFile); $old = Get-SimilarVideos $null @($films)
        $found.Files | Should -Be 4; $found.Unread | Should -Be 1; $found.Found.Count | Should -Be 1; $found.Found[0].Paths[0] | Should -Be "$films\chico.mp4"; $found.Found[0].Similar | Should -Be "$films\grande.mp4"; "$($found.Files) $($found.Unread)" | Should -Be "$($old.Videos) $($old.SinLeer)"
        (Join-Lines $found.Found $mine) | Should -Be (Join-Lines $old.Lista $theirs)
        # Lo que guarda uno le sirve al otro.
        $a = ConvertTo-Hashtable (ConvertFrom-Json $saved); $b = Read-Json $videoFile @{}; foreach ($path in $b.Keys) { "$($a[$path].Marca) $([Math]::Round([double]$a[$path].Segundos, 3)) $($a[$path].Ancho) $($a[$path].Alto) $($a[$path].Leido)" | Should -Be "$($b[$path].Marca) $([Math]::Round([double]$b[$path].Segundos, 3)) $($b[$path].Ancho) $($b[$path].Alto) $($b[$path].Leido)" }
    }
    It 'el que no se pudo leer se prueba de nuevo otro día, no en cada búsqueda' {
        Set-Box; $only = "$box\uno"; [void][IO.Directory]::CreateDirectory($only); [IO.File]::Copy("$films\roto.mp4", "$only\roto.mp4"); $by = { (New-Object Suggester $box).Videos($null, [string[]]@($only)).Unread }; (& $by) | Should -Be 1
        $all = Read-Json $videoFile @{}; $all["$only\roto.mp4"].Leido | Should -Be (Get-Date).ToString('yyyy-MM-dd'); $all["$only\roto.mp4"].Leido = '2020-01-01'; Write-Json $videoFile $all; (& $by) | Should -Be 1; (Read-Json $videoFile @{})["$only\roto.mp4"].Leido | Should -Be (Get-Date).ToString('yyyy-MM-dd')
        [IO.File]::WriteAllText($videoFile, '{"x": '); (& $by) | Should -Be 1; (Read-Json $videoFile @{}).Count | Should -Be 1
    }
    It 'son iguales solo si ningún momento contradice, como en el motor' {
        $make = { param($seed) $picture = New-Picture $seed 320 180; try { [PhotoIndex]::Describe($picture) } finally { $picture.Dispose() } }; $flat = New-Object Drawing.Bitmap 320, 180; $dark = [PhotoIndex]::Describe($flat); $flat.Dispose(); $a = 1..5 | ForEach-Object { & $make $_ }
        $cases = @(, @($a, $a)), @(, @($a, @($a[0..3] + (& $make 9)))), @(, @($a, $a[0..2])), @(, @(@($dark, $dark, $dark, $dark, $dark), @($dark, $dark, $dark, $dark, $dark))), @(, @(@($a[0..2] + $dark + $dark), @($a[0..2] + $dark + $dark))), @(, @(@($a[0..1] + $dark + $dark + $dark), @($a[0..1] + $dark + $dark + $dark))), @(, @($a, @($a[0..3] + $dark)))
        $said = foreach ($case in $cases) { $x = $case[0][0]; $y = $case[0][1]; $new = [VideoReader]::Same([PhotoInfo[]]$x, [PhotoInfo[]]$y); $new | Should -Be ([bool](Test-SameVideo $x $y)); $new }; ($said -join ' ') | Should -Be 'True False False False True False False'
    }
}

Describe 'Restos de programas que ya no están en C#' {
    BeforeAll { $token = 'ZorzalPares' + [guid]::NewGuid().ToString('N').Substring(0, 6); $orphan = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) $token }
    AfterAll { if ($orphan -like '*\ZorzalPares*' -and [IO.Directory]::Exists($orphan)) { [void][FileTools]::DeleteTree($orphan) } }
    BeforeEach {
        Set-Box; [void][IO.Directory]::CreateDirectory($orphan); $data = "$orphan\datos.bin"; [IO.File]::WriteAllBytes($data, (New-Object byte[] 2MB)); $then = (Get-Date).AddDays(-40)
        $age = { param($when) [IO.File]::SetLastWriteTime($data, $when); [IO.File]::SetLastAccessTime($data, $when); [IO.Directory]::SetLastWriteTime($orphan, $when) }; & $age $then
        # La prueba de que existió va en el registro de uso de la app, que acá es de mentira.
        Write-Json $usageFile @{ Desde = (Get-Date).AddDays(-90).ToString('o'); Apps = @{ "C:\PruebaCIA-no-existe\$token\$token.exe" = @{ Ultimo = $then.ToString('o'); Dias = 3 } } }
        $off = @{}; foreach ($key in $Categories.Keys) { if ($key -ne 'restos') { $off[$key] = 'Nunca' } }; $s = Read-Json $settingsFile @{}; $s.Niveles = $off; Write-Json $settingsFile $s
        $seek = { @((New-Object Suggester $box).Find($null) | Where-Object { $_.Paths[0] -eq $orphan }) }
    }
    It 'encuentra lo mismo que el motor, con sus pruebas' {
        $new = & $seek; $new.Count | Should -Be 1; $new[0].Confidence | Should -Not -Be 'Alta'; ($new[0].Detail -join ' ') | Should -Match 'por última vez'
        $old = @(Get-OrphanSuggestions (Get-Settings) (Get-Learning) $null | Where-Object { $_.Rutas[0] -eq $orphan }); (Join-Lines $new $mine) | Should -Be (Join-Lines $old $theirs)
    }
    It 'no sugiere lo que cambió hace poco, lo chico ni lo que está en «Nunca tocar»' {
        & $age (Get-Date).AddDays(-3); (& $seek).Count | Should -Be 0; & $age $then; $s = Read-Json $settingsFile @{}; $s.Exclusiones = @($orphan); Write-Json $settingsFile $s; (& $seek).Count | Should -Be 0
        $s.Exclusiones = @(); Write-Json $settingsFile $s; (& $seek).Count | Should -Be 1; [IO.File]::WriteAllBytes($data, (New-Object byte[] 1000)); & $age $then; (& $seek).Count | Should -Be 0
    }
    It 'si el programa sigue en otro lado, no es un resto' {
        $all = Read-Json $usageFile @{}; $alive = "$box\$token"; [void][IO.Directory]::CreateDirectory($alive); $all.Apps["$alive\$token.exe"] = @{ Ultimo = (Get-Date).ToString('o'); Dias = 1 }; Write-Json $usageFile $all; (& $seek).Count | Should -Be 0
    }
}

Describe 'Ofrecer que una categoría se maneje sola, en C#' {
    It 'ofrece lo mismo que el motor: <Name> <Times> <Level>' -ForEach @(foreach ($name in 'duplicados', 'instaladores', 'parecidas', 'videos', 'proyectos', 'capturas', 'emuladores', 'modelos-comfy', 'restos') { foreach ($pair in @(2, ''), @(3, ''), @(5, 'Sugerido'), @(5, 'Nunca'), @(5, 'Automatico')) { @{ Name = $name; Times = $pair[0]; Level = $pair[1] } } }) {
        Set-Box @{ Niveles = $(if ($Level) { @{ $Name = $Level } } else { @{} }) }; Write-Json $learningFile @{ Aceptaciones = @{ $Name = $Times }; Rechazos = @{}; Promociones = @{} }; [string][Suggester]::Offer($box) | Should -Be ([string](Get-PromotionOffer (Get-Settings)))
    }
    It 'con «Sí» queda automática, con «No» no, y en ninguno de los dos vuelve a preguntar' {
        foreach ($yes in $true, $false) {
            Set-Box @{ Niveles = @{ grandes = 'Nunca' } }; Write-Json $learningFile @{ Aceptaciones = @{ duplicados = 4 }; Rechazos = @{ x = 1 }; Promociones = @{} }; [Suggester]::Offer($box) | Should -Be 'duplicados'; [Suggester]::Answer($box, 'duplicados', $yes); [Suggester]::Offer($box) | Should -BeNullOrEmpty; Get-PromotionOffer (Get-Settings) | Should -BeNullOrEmpty
            $s = Get-Settings; Get-CategoryLevel $s 'duplicados' | Should -Be $(if ($yes) { 'Automatico' } else { 'Sugerido' }); Get-CategoryLevel $s 'grandes' | Should -Be 'Nunca'; [int](Get-Learning).Rechazos['x'] | Should -Be 1; $s.DiasCuarentena | Should -Be 9
        }
    }
}

Describe 'Las tildes al cambiar el tamaño de la letra' {
    It 'lo tildado sigue tildado y lo demás no' {
        $form = New-Object Windows.Forms.Form; $list = New-Object ModernList; $list.CheckBoxes = $true; $list.View = 'Details'; $list.SmallImageList = New-Object Windows.Forms.ImageList; $list.SmallImageList.ImageSize = New-Object Drawing.Size 1, 42; [void]$list.Columns.Add('Nombre'); $form.Controls.Add($list); [void]$form.Handle; [void]$list.Handle
        foreach ($i in 0..4) { $item = $list.Items.Add("fila $i"); $item.Checked = $i -in 1, 3 }
        try { foreach ($pair in @(1.0, 1.25), @(1.25, 1.0)) { [UiZoom]::Apply([Windows.Forms.Control[]]@($list), [float]$pair[0], [float]$pair[1], (New-Object 'Collections.Generic.Dictionary[Drawing.Font,Drawing.Font]')); (@($list.Items | Where-Object Checked | ForEach-Object Text) -join ',') | Should -Be 'fila 1,fila 3' } } finally { $form.Dispose() }
    }
}
