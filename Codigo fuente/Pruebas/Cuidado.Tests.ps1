# Pruebas de lo nuevo de la 2.17 (Pester 5, Windows PowerShell 5.1). No abren ventanas ni piden permisos.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('LeakWatch' -as [type])) {
        Add-Type -Path (Join-Path $source 'Ayudantes.cs'), (Join-Path $source 'Diagnostico.cs'), (Join-Path $source 'Herramientas.cs'), (Join-Path $source 'Guardia.cs'), (Join-Path $source 'Limpieza.cs'), (Join-Path $source 'Sugerencias.cs'), (Join-Path $source 'Ventana.cs') -ReferencedAssemblies System.Windows.Forms, System.Drawing
    }
    foreach ($file in 'Motor', 'Aplicaciones', 'Optimizar', 'Asistente', 'Diagnostico', 'Herramientas', 'Cuidado') { . (Join-Path $source "$file.ps1") }
    $dataFolder = Join-Path $TestDrive 'datos'; [void][IO.Directory]::CreateDirectory($dataFolder)
    $settingsFile = Join-Path $dataFolder 'ajustes.json'; $tweaksFile = Join-Path $dataFolder 'optimizar.json'; $optimizerFile = Join-Path $dataFolder 'optimizador.json'; $offFile = Join-Path $dataFolder 'apagados.json'
    $gameFile = Join-Path $dataFolder 'juego.json'; $gameLogFile = Join-Path $dataFolder 'partidas.json'
    $logFile = Join-Path $dataFolder 'registro-limpieza.log'; $historyFile = Join-Path $dataFolder 'historial.json'; $usageFile = Join-Path $dataFolder 'uso.json'; $backupFolder = Join-Path $dataFolder 'respaldos'; $healthFile = Join-Path $dataFolder 'salud.json'; $growthFile = Join-Path $dataFolder 'crecimiento.json'; $sleepFile = Join-Path $dataFolder 'dormidos.txt'; $learningFile = Join-Path $dataFolder 'aprendizaje.json'
    $loadFile = Join-Path $dataFolder 'carga.json'; $gameServices = @()
    $spikeFile = Join-Path $dataFolder 'picos.json'; $bootFile = Join-Path $dataFolder 'arranques.json'; $fpsFile = Join-Path $dataFolder 'fps.json'; $heatFile = Join-Path $dataFolder 'calor.json'; $errorFile = Join-Path $dataFolder 'errores.log'; $fpsFolder = Join-Path $dataFolder 'fps'
    $buildFile = Join-Path $dataFolder 'windows.json'; $bundledFile = Join-Path $dataFolder 'apps-windows.json'
    $quarantineFile = Join-Path $dataFolder 'cuarentena.json'
    function New-Use([string]$name, [long]$memory, $born) { $use = New-Object ProgramUse; $use.Id = 5; $use.Name = $name; $use.Memory = $memory; $use.Path = "C:\Ejemplo\$name.exe"; $use }
    $copyFile = Join-Path $dataFolder 'copias.json'; $installFile = Join-Path $dataFolder 'instalaciones.json'; $videoFile = Join-Path $dataFolder 'videos.json'; $relayFile = Join-Path $dataFolder 'relevo.json'
    $learningFile = Join-Path $dataFolder 'aprendizaje.json'
    function New-Folder([string]$path) { [void][IO.Directory]::CreateDirectory($path); $path }
    function New-Text([string]$path, [string]$text = 'hola') { [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path)); [IO.File]::WriteAllText($path, $text); $path }
}

Describe 'Punto de restauración' {
    It 'solo con dos cambios o más, y si no lo apagaste' {
        Get-PointName 1 | Should -Be ''; Get-PointName 2 | Should -Not -BeNullOrEmpty
        Mock Get-Settings { @{ PuntoRestauracion = $false } }; Get-PointName 5 | Should -Be ''
    }
    It 'no depende de otras funciones de la app: corre solo, como administrador' {
        $tree = (Get-Command New-SystemPoint).ScriptBlock.Ast
        $own = @(Get-ChildItem $source -Filter *.ps1 | ForEach-Object { $e = $null; $t = $null; ([Management.Automation.Language.Parser]::ParseFile($_.FullName, [ref]$t, [ref]$e)).FindAll({ param($x) $x -is [Management.Automation.Language.FunctionDefinitionAst] }, $true) } | ForEach-Object Name)
        @($tree.FindAll({ param($x) $x -is [Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() } | Where-Object { $_ -in $own }).Count | Should -Be 0
    }
    It 'dice «<Punto>» con su texto' -ForEach @{ Punto = 'creado' }, @{ Punto = 'reciente' }, @{ Punto = 'apagado' }, @{ Punto = 'error' } { Get-PointText $Punto | Should -Not -BeNullOrEmpty }
    It 'sin punto no dice nada' { Get-PointText '' | Should -BeNullOrEmpty }
    It 'le pasa el nombre al pedido de permiso' {
        Mock Invoke-ElevatedRemoval { param($items, $action, $place, $point) $script:seen = $point; foreach ($item in $items) { @{ Indice = $item.Indice; Error = '' } } }
        $items = foreach ($i in 1, 2) { @{ Tweak = "t$i"; Indice = $i; Ruta = 'HKLM\SOFTWARE\NitroSweepPrueba'; Nombre = 'x'; Valor = 1; Tipo = 'DWord'; Admin = $true } }
        [void](Write-TweakValues $items 'Punto de prueba'); $script:seen | Should -Be 'Punto de prueba'
    }
}

Describe 'Dispositivos con problemas' {
    BeforeAll { function New-Device($name, $id, $code) { [pscustomobject]@{ Name = $name; DeviceID = $id; ConfigManagerErrorCode = $code } } }
    It 'explica el que no tiene controlador y manda a la página oficial' {
        $r = @(Get-DeviceProblems @(New-Device $null 'PCI\VEN_10EC&DEV_8168' 28) 'Gigabyte Technology')
        $r.Count | Should -Be 1; $r[0].Marca | Should -Be 'Realtek'; $r[0].Pagina | Should -BeLike 'https://*realtek*'; $r[0].Nombre | Should -Be 'Dispositivo sin nombre'; $r[0].Motivo | Should -BeLike '*controlador*'
    }
    It 'si no conoce la pieza, va a la página de la marca de la PC' { @(Get-DeviceProblems @(New-Device 'X' 'ACPI\ABC' 10) 'Micro-Star International')[0].Marca | Should -Be 'MSI' }
    It 'no cuenta lo que apagaste o desconectaste: código <_>' -ForEach 0, 22, 24, 45, 47 { @(Get-DeviceProblems @(New-Device 'X' 'USB\X' $_) 'x').Count | Should -Be 0 }
    It 'un dispositivo virtual no es una pieza rota' { $r = @(Get-DeviceProblems @(New-Device 'Pantalla' 'ROOT\DISPLAY\0000' 28) 'x')[0]; $r.Virtual | Should -BeTrue; $r.Pagina | Should -Be '' }
    It 'un código que no conoce también lo cuenta' { @(Get-DeviceProblems @(New-Device 'X' 'USB\X' 99) 'x')[0].Motivo | Should -BeLike '*99*' }
    It 'sin problemas no devuelve nada' { @(Get-DeviceProblems @() 'x').Count | Should -Be 0 }
}

Describe 'Copia de carpetas' {
    BeforeEach {
        $origin = New-Folder (Join-Path $TestDrive "origen-$([guid]::NewGuid().ToString('N'))"); $disk = New-Folder (Join-Path $TestDrive "disco-$([guid]::NewGuid().ToString('N'))")
        [void](New-Text "$origin\a.txt" 'uno'); [void](New-Text "$origin\sub\b.txt" 'dos')
        # El disco de prueba es una carpeta: acá solo se simula en qué unidad está.
        $drive = [pscustomobject]@{ Unidad = "$disk\"; Nombre = 'Prueba'; Serie = 'ABCD1234'; Libre = 100GB }
        Mock Get-CopyDrives { $drive }; Mock Get-CopyBlock { }; Mock Write-CleanupLog { }
        Save-CopyPlan @{ Carpetas = @($origin); Unidad = "$disk\"; Serie = 'ABCD1234'; Cada = 7; Ultima = $null; Aviso = $null }
    }
    It 'copia todo, y la segunda vez no tiene nada que copiar' {
        $r = @(Invoke-FolderCopy $null); $r[0].Ok | Should -BeTrue; $r[0].Archivos | Should -Be 2
        [IO.File]::ReadAllText((Join-Path (Get-CopyTarget $origin "$disk\") 'sub\b.txt')) | Should -Be 'dos'
        (Get-CopyPlan).Ultima | Should -Not -BeNullOrEmpty
        @(Invoke-FolderCopy $null)[0].Archivos | Should -Be 0
    }
    It 'lleva los cambios y conserva lo que borraste del original' {
        [void](Invoke-FolderCopy $null); [void](New-Text "$origin\a.txt" 'uno cambiado'); [IO.File]::Delete("$origin\sub\b.txt")
        $r = @(Invoke-FolderCopy $null); $r[0].Archivos | Should -Be 1
        $target = Get-CopyTarget $origin "$disk\"; [IO.File]::ReadAllText("$target\a.txt") | Should -Be 'uno cambiado'; [IO.File]::Exists("$target\sub\b.txt") | Should -BeTrue
    }
    It 'si un archivo está en uso lo dice y la fecha no avanza' {
        $lock = [IO.File]::Open("$origin\a.txt", 'Open', 'ReadWrite', 'None')
        try { $r = @(Invoke-FolderCopy $null) } finally { $lock.Dispose() }
        $r[0].Ok | Should -BeFalse; $r[0].Motivo | Should -BeLike '*a.txt*'; (Get-CopyPlan).Ultima | Should -BeNullOrEmpty
    }
    It 'sin lugar no copia nada' { $drive.Libre = 1MB; { Invoke-FolderCopy $null } | Should -Throw '*no hay lugar*'; @([IO.Directory]::GetFileSystemEntries($disk)).Count | Should -Be 0 }
    It 'sin el disco avisa' { Mock Get-CopyDrives { }; { Invoke-FolderCopy $null } | Should -Throw '*No encuentro el disco*' }
    It 'encuentra el disco aunque le cambie la letra, y no lo confunde con otro' {
        (Find-CopyDrive (Get-CopyPlan) @([pscustomobject]@{ Unidad = 'Z:\'; Serie = 'ABCD1234' })).Unidad | Should -Be 'Z:\'
        Find-CopyDrive (Get-CopyPlan) @([pscustomobject]@{ Unidad = "$disk\"; Serie = 'OTRA' }) | Should -BeNullOrEmpty
    }
    It 'avisa si está vencida, y no insiste antes de tres días' {
        (Test-CopyReminder).Dias | Should -Be -1; Test-CopyReminder | Should -BeNullOrEmpty
        $plan = Get-CopyPlan; $plan.Aviso = (Get-Date).AddDays(-4).ToString('o'); $plan.Ultima = (Get-Date).AddDays(-8).ToString('o'); Save-CopyPlan $plan; (Test-CopyReminder).Dias | Should -Be 8
        $plan.Ultima = (Get-Date).AddDays(-2).ToString('o'); Save-CopyPlan $plan; Test-CopyReminder | Should -BeNullOrEmpty
    }
}

Describe 'Qué se puede copiar' {
    It 'rechaza <_>' -ForEach 'C:\', 'C:\Windows', 'C:\Windows\System32', 'C:\no-existe-nunca', '\\otra\carpeta', '' { Get-CopyBlock $_ 'Z:\' | Should -Not -BeNullOrEmpty }
    It 'rechaza el mismo disco y una copia anterior' {
        $folder = New-Folder (Join-Path $TestDrive 'mia'); Get-CopyBlock $folder ([IO.Path]::GetPathRoot($folder)) | Should -Not -BeNullOrEmpty; Get-CopyBlock $folder 'Z:\' | Should -BeNullOrEmpty
        Get-CopyBlock (New-Folder (Join-Path $TestDrive 'NitroSweep - Copias\PC\x')) 'Z:\' | Should -Not -BeNullOrEmpty
    }
    It 'dos carpetas con el mismo nombre no se mezclan' { Get-CopyTarget 'C:\a\Fotos' 'Z:\' | Should -Not -Be (Get-CopyTarget 'C:\b\Fotos' 'Z:\') }
    It 'la copia no aparece como archivos repetidos' {
        $root = New-Folder (Join-Path $TestDrive 'vigilada'); [void](New-Text "$root\x.txt"); [void](New-Text "$root\NitroSweep - Copias\PC\x.txt")
        @(Get-WatchedFiles @{ CarpetasVigiladas = @($root); Exclusiones = @() } 1).Count | Should -Be 1
    }
}

Describe 'Qué dejó cada instalación' {
    BeforeEach {
        [IO.File]::Delete($installFile); $t0 = [DateTime]'2026-01-01T10:00:00'
        function Scan($places, $programs, $gap = $false) { $s = New-Object InstallWatch+Scan; $s.Places = [string[]]$places; $s.Programs = [string[]]$programs; $s.Gap = $gap; $s }
        Update-InstallWatch (Scan @('C:\P\Viejo') @("HKLM\V`tViejo")) $t0
    }
    It 'la primera vez no le adjudica nada a nadie' { @(Get-InstallNotes | Where-Object { $_ }).Count | Should -Be 0 }
    It 'anota lo que apareció junto con el programa, también si apareció un rato antes' {
        Update-InstallWatch (Scan @('C:\P\Viejo', 'C:\P\Nuevo') @("HKLM\V`tViejo")) $t0.AddMinutes(4)
        Update-InstallWatch (Scan @('C:\P\Viejo', 'C:\P\Nuevo', 'C:\P\Nuevo\bin', 'HKCU\SOFTWARE\Nuevo') @("HKLM\V`tViejo", "HKLM\N`tNuevo")) $t0.AddMinutes(8)
        @(Get-WatchedPlaces 'HKLM\N') | Sort-Object | Should -Be @('C:\P\Nuevo', 'HKCU\SOFTWARE\Nuevo')
        # Lo que crea al abrirse por primera vez.
        Update-InstallWatch (Scan @('C:\P\Viejo', 'C:\P\Nuevo', 'C:\P\Nuevo\bin', 'HKCU\SOFTWARE\Nuevo', 'C:\D\Nuevo') @("HKLM\V`tViejo", "HKLM\N`tNuevo")) $t0.AddMinutes(12)
        @(Get-WatchedPlaces 'HKLM\N') | Should -Contain 'C:\D\Nuevo'
        # Una hora después ya no.
        Update-InstallWatch (Scan @('C:\P\Viejo', 'C:\P\Nuevo', 'C:\P\Nuevo\bin', 'HKCU\SOFTWARE\Nuevo', 'C:\D\Nuevo', 'C:\D\Ajeno') @("HKLM\V`tViejo", "HKLM\N`tNuevo")) $t0.AddMinutes(75)
        @(Get-WatchedPlaces 'HKLM\N') | Should -Not -Contain 'C:\D\Ajeno'
    }
    It 'con dos programas a la vez no adivina' {
        Update-InstallWatch (Scan @('C:\P\Viejo', 'C:\P\A', 'C:\P\B') @("HKLM\V`tViejo", "HKLM\A`tA", "HKLM\B`tB")) $t0.AddMinutes(4)
        @(Get-WatchedPlaces 'HKLM\A').Count | Should -Be 0; @(Get-InstallNotes | Where-Object { $_.Varios }).Count | Should -Be 2
    }
    It 'después de un relevo sigue contando, y al abrir de cero no' {
        $kind = [InstallWatch]; $flags = [Reflection.BindingFlags]'NonPublic, Static'; $root = New-Folder (Join-Path $TestDrive "relevo-$([guid]::NewGuid().ToString('N'))")
        foreach ($follow in $true, $false) {
            [InstallWatch]::Stop(); [InstallWatch]::Start([string[]]@($root), [string[]]@())
            try { if ($follow) { [InstallWatch]::Continue() }; [void]$kind.GetMethod('Look', $flags).Invoke($null, @()); [InstallWatch]::Take().Gap | Should -Be (-not $follow) } finally { [InstallWatch]::Stop() }
        }
    }
    It 'si la PC estuvo apagada no adjudica nada' { Update-InstallWatch (Scan @('C:\P\Viejo', 'C:\P\A') @("HKLM\V`tViejo", "HKLM\A`tA") $true) $t0.AddMinutes(4); @(Get-WatchedPlaces 'HKLM\A').Count | Should -Be 0 }
    It 'guarda lo de un programa quitado 90 días' {
        Update-InstallWatch (Scan @('C:\P\Viejo', 'C:\P\A') @("HKLM\V`tViejo", "HKLM\A`tA")) $t0.AddMinutes(4); Update-InstallWatch (Scan @('C:\P\Viejo') @("HKLM\V`tViejo")) $t0.AddDays(1)
        @(Get-InstallNotes)[0].Quitado | Should -BeTrue; Update-InstallWatch (Scan @('C:\P\Viejo') @("HKLM\V`tViejo")) $t0.AddDays(95); @(Get-InstallNotes | Where-Object { $_ }).Count | Should -Be 0
    }
    It 'mira dos niveles y saltea lo compartido' {
        $root = New-Folder (Join-Path $TestDrive 'programas'); foreach ($p in 'Empresa\App\bin', 'Microsoft\X') { [void](New-Folder "$root\$p") }
        [InstallWatch]::Places([string[]]@($root), [string[]]@('Microsoft'), $false) | Should -Be @("$root\Empresa", "$root\Empresa\App")
    }
    It 'usa el mismo id que la lista de aplicaciones' {
        $watched = @([InstallWatch]::Programs() | ForEach-Object { ($_ -split "`t")[0] }); $apps = @(Get-InstalledApps | Where-Object { $_.Id -match '^HK' } | ForEach-Object { $_.Id })
        if (-not $apps.Count) { Set-ItResult -Skipped -Because 'no hay aplicaciones'; return }
        @($apps | Where-Object { $_ -in $watched }).Count | Should -BeGreaterThan ($apps.Count * 0.8)
    }
}

Describe 'Extensiones del navegador' {
    BeforeAll {
        $local = New-Folder (Join-Path $TestDrive 'local'); $roaming = New-Folder (Join-Path $TestDrive 'roaming'); $profile_ = "$local\Google\Chrome\User Data\Default"
        $a = 'a' * 32; $b = 'b' * 32; $c = 'c' * 32; $d = 'd' * 32
        [void](New-Text "$profile_\Extensions\$a\1.9_0\manifest.json" '{"name":"Vieja","version":"1.9"}')
        [void](New-Text "$profile_\Extensions\$a\1.10_0\manifest.json" '{"name":"__MSG_appName__","default_locale":"en","version":"1.10","permissions":["cookies"],"host_permissions":["<all_urls>"]}')
        [void](New-Text "$profile_\Extensions\$a\1.10_0\_locales\en\messages.json" '{"AppName":{"message":"Bloqueador"}}')
        [void](New-Text "$profile_\Extensions\$b\1.0_0\manifest.json" '{"name":"Simple","version":"1.0","permissions":["storage"]}')
        [void](New-Text "$profile_\Extensions\$c\1.0_0\manifest.json" '{"name":"Del navegador","version":"1.0"}')
        [void](New-Text "$profile_\Extensions\$d\1.0_0\manifest.json" '{"name":"Resto","version":"1.0"}')
        [void](New-Text "$profile_\Preferences" "{`"extensions`":{`"settings`":{`"$a`":{`"location`":1},`"$b`":{`"location`":1,`"disable_reasons`":[1]},`"$c`":{`"location`":5}}}}")
        [void](New-Text "$roaming\Mozilla\Firefox\Profiles\x.default\extensions.json" '{"addons":[{"type":"extension","location":"app-profile","active":true,"version":"2","defaultLocale":{"name":"Zorro"},"userPermissions":{"permissions":["history"],"origins":["*://*/*"]}},{"type":"extension","location":"app-builtin","active":true,"defaultLocale":{"name":"Interna"}}]}')
        $all = @(Get-BrowserExtensions $local $roaming)
    }
    It 'encuentra las tuyas y saltea las del navegador y los restos' { ($all.Nombre | Sort-Object) -join ',' | Should -Be 'Bloqueador,Simple,Zorro' }
    It 'lee la versión más nueva y sus permisos' { $x = $all | Where-Object Nombre -eq 'Bloqueador'; $x.Version | Should -Be '1.10'; $x.Amplia | Should -BeTrue; $x.Activa | Should -BeTrue; $x.Puede | Should -BeLike '*sesiones*' }
    It 'distingue la apagada y la que no pide nada' { $x = $all | Where-Object Nombre -eq 'Simple'; $x.Activa | Should -BeFalse; $x.Amplia | Should -BeFalse; $x.Puede | Should -Be 'nada delicado' }
    It 'lee Firefox' { $x = $all | Where-Object Nombre -eq 'Zorro'; $x.Amplia | Should -BeTrue; $x.Puede | Should -BeLike '*historial*' }
    It 'sin navegadores no falla' { @(Get-BrowserExtensions (Join-Path $TestDrive 'nada') (Join-Path $TestDrive 'nada')).Count | Should -Be 0 }
}

Describe 'Fotos WebP y videos' {
    It 'reconoce qué abre con los códecs de Windows' { [WicPhoto]::Handles('a.HEIC') | Should -BeTrue; [WicPhoto]::Handles('a.webp') | Should -BeTrue; [WicPhoto]::Handles('a.jpg') | Should -BeFalse }
    It 'lee una foto igual que .NET' {
        $file = Join-Path $TestDrive 'foto.png'; $picture = New-Object Drawing.Bitmap(320, 200); $g = [Drawing.Graphics]::FromImage($picture); $g.Clear([Drawing.Color]::Navy); $g.FillEllipse([Drawing.Brushes]::Orange, 30, 20, 150, 120); $g.FillRectangle([Drawing.Brushes]::White, 200, 90, 90, 80); $g.Dispose(); $picture.Save($file)
        $info = New-Object PhotoInfo; $read = [WicPhoto]::Load($file, $info)
        try { $read.Width | Should -Be 320; [PhotoIndex]::Similar([PhotoIndex]::Describe($read), [PhotoIndex]::Describe($picture)) | Should -BeTrue } finally { $read.Dispose(); $picture.Dispose() }
    }
    It 'un archivo dañado falla sin romper la búsqueda' { $file = New-Text (Join-Path $TestDrive 'mala.webp') 'no es una foto'; { [WicPhoto]::Load($file, (New-Object PhotoInfo)) } | Should -Throw }
    It 'un video que no se pudo leer se prueba de nuevo otro día, no en cada búsqueda' {
        $root = New-Folder (Join-Path $TestDrive 'sin-codec'); [IO.File]::WriteAllBytes("$root\x.mp4", (New-Object byte[] 600KB))
        Mock Initialize-VideoReader { }; Mock Get-VideoInfo { throw 'sin códec' }
        (Get-SimilarVideos $null @($root)).SinLeer | Should -Be 1; [void](Get-SimilarVideos $null @($root))
        Should -Invoke Get-VideoInfo -Times 1 -Exactly
        $saved = Read-Json $videoFile @{}; $saved["$root\x.mp4"].Leido = '2026-01-01'; Write-Json $videoFile $saved
        Mock Get-VideoInfo { @{ Segundos = 8; Ancho = 1280; Alto = 720 } }
        (Get-SimilarVideos $null @($root)).SinLeer | Should -Be 0
    }
    It 'dos videos son iguales solo si ningún momento contradice' {
        $make = { param($x, $flat) $p = New-Object Drawing.Bitmap(200, 120); $g = [Drawing.Graphics]::FromImage($p); $g.Clear([Drawing.Color]::Black); if (-not $flat) { $g.FillRectangle([Drawing.Brushes]::White, $x, 10, 60, 90); $g.FillEllipse([Drawing.Brushes]::Red, 140 - $x, 40, 50, 50) }; $g.Dispose(); [PhotoIndex]::Describe($p); $p.Dispose() }
        $a = @(0, 30, 60, 90, 120 | ForEach-Object { & $make $_ }); $b = @(0, 30, 60, 90, 120 | ForEach-Object { & $make $_ }); $dark = @(1..5 | ForEach-Object { & $make 0 $true })
        Test-SameVideo $a $b | Should -BeTrue; $c = @($b); $c[4] = & $make 0; Test-SameVideo $a $c | Should -BeFalse
        Test-SameVideo $dark $dark | Should -BeFalse; Test-SameVideo $a $a[0..2] | Should -BeFalse
    }
}

Describe 'Archivos grandes, placa de video e informe' {
    It 'ordena por tamaño y saltea lo cerrado' {
        $root = New-Folder (Join-Path $TestDrive 'grandes'); foreach ($x in @('chico.bin', 10), @('medio.bin', 3000), @('sub\grande.bin', 9000), @('Cerrada\otro.bin', 9999)) { $f = New-Text "$root\$($x[0])" ('x' * $x[1]) }
        @([BigFiles]::Find([string[]]@($root), 1000, 10, [string[]]@('Cerrada'), 30) | ForEach-Object { [IO.Path]::GetFileName($_.Path) }) | Should -Be @('grande.bin', 'medio.bin')
    }
    It 'no espera para siempre a un disco lento, y dice cuál faltó' {
        $root = New-Folder (Join-Path $TestDrive 'grandes'); [void][BigFiles]::Find([string[]]@($root), 1, 10, [string[]]@(), -1); [BigFiles]::Unfinished | Should -Be $root
        [void][BigFiles]::Find([string[]]@($root), 1, 10, [string[]]@(), 30); @([BigFiles]::Unfinished).Count | Should -Be 0
    }
    It 'guarda la placa elegida sin pisar lo demás y vuelve a dejarlo como estaba' {
        $gpuKey = "HKCU:\Software\NitroSweepPrueba-$PID"
        try {
            [void](New-Item $gpuKey -Force); [void](New-ItemProperty $gpuKey 'C:\j.exe' -Value 'SwapEffectUpgradeEnable=1;')
            Set-GpuChoice 'C:\j.exe' 2; Get-GpuChoice 'C:\j.exe' | Should -Be 2; (Get-ItemProperty $gpuKey).'C:\j.exe' | Should -BeLike '*SwapEffectUpgradeEnable=1;*'
            Set-GpuChoice 'C:\j.exe' 0; (Get-ItemProperty $gpuKey).'C:\j.exe' | Should -Be 'SwapEffectUpgradeEnable=1;'
        } finally { Remove-Item $gpuKey -Recurse -Force }
    }
    It 'pide elegir placa solo si hay dos' { Test-TwoCards @([pscustomobject]@{ PNPDeviceID = 'PCI\VEN_10DE&X' }) | Should -BeFalse; Test-TwoCards @([pscustomobject]@{ PNPDeviceID = 'PCI\VEN_10DE&X' }, [pscustomobject]@{ PNPDeviceID = 'PCI\VEN_8086&X' }) | Should -BeTrue; Test-TwoCards @([pscustomobject]@{ PNPDeviceID = 'PCI\VEN_10DE&X' }, [pscustomobject]@{ PNPDeviceID = 'ROOT\DISPLAY' }) | Should -BeFalse }
    It 'el informe no lleva tu usuario ni el nombre de la PC' {
        $rows = [pscustomobject]@{ Id = 'x'; Nombre = 'Prueba'; Estado = 'Mal'; Resultado = "En $userProfile\cosas"; Detalle = "La PC $env:COMPUTERNAME" }, [pscustomobject]@{ Id = 'extensiones'; Nombre = 'Privado'; Estado = 'Info'; Resultado = 'x'; Detalle = '' }
        $text = Get-HelpReport '9.9' $rows @{ Procesador = 'P'; Placa = 'G'; Ram = 16 }
        $text | Should -Not -Match ([regex]::Escape($userProfile)); $text | Should -Not -Match "\b$([regex]::Escape($env:COMPUTERNAME))\b"; $text | Should -Match 'Prueba'; $text | Should -Not -Match 'Privado'
    }
    It 'del archivo de otra PC solo toma ajustes que conoce y que acá faltan' {
        Mock Get-Tweaks { [pscustomobject]@{ Id = 'uno'; Pendientes = @(1) }, [pscustomobject]@{ Id = 'dos'; Pendientes = @() } }
        $file = New-Text (Join-Path $TestDrive 'ajustes.json') '{"Optimizar":["uno","dos","inventado",{"Id":"uno"}]}'
        @(Get-ImportedTweaks $file).Id | Should -Be 'uno'; @(Get-ImportedTweaks (New-Text (Join-Path $TestDrive 'mal.json') 'no')).Count | Should -Be 0
    }
}

Describe 'Íconos de la lista de aplicaciones' {
    BeforeAll {
        function Wait-Icons($list, [int]$count) { $w = [Diagnostics.Stopwatch]::StartNew(); while ($list.IconCount -lt $count -and $w.ElapsedMilliseconds -lt 5000) { [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 10 }; [Windows.Forms.Application]::DoEvents() }
        function Get-Icon($list, $key) { $field = [AppList].GetField('icons', [Reflection.BindingFlags]'NonPublic,Instance'); $all = $field.GetValue($list); if ($all.ContainsKey($key)) { $all[$key] } }
        $explorer = "$env:SystemRoot\explorer.exe|0"
    }
    BeforeEach { $list = New-Object AppList; $list.CreateControl(); [void]$list.Handle; [AppList]::RetrySeconds = 0 }
    AfterEach { [AppList]::RetrySeconds = 20; $list.Dispose() }
    It 'trae los de varios discos aunque uno no exista' {
        $list.LoadIcons(@('a', 'b', 'c'), @($explorer, 'Q:\nada\x.exe|0', ''), $false); Wait-Icons $list 3
        Get-Icon $list 'a' | Should -Not -BeNullOrEmpty; Get-Icon $list 'b' | Should -BeNullOrEmpty; $list.IconCount | Should -Be 3
    }
    It 'vuelve a intentar el que no encontró' {
        $file = Join-Path $TestDrive 'tarde.exe'; $list.LoadIcons(@('a'), @("$file|0"), $true); Get-Icon $list 'a' | Should -BeNullOrEmpty
        [IO.File]::Copy("$env:SystemRoot\explorer.exe", $file); $list.LoadIcons(@('a'), @("$file|0"), $true); Get-Icon $list 'a' | Should -Not -BeNullOrEmpty
    }
    It 'si el programa cambia de ícono lo relee, y si falla conserva el que tenía' {
        $list.LoadIcons(@('a'), @(''), $true); Get-Icon $list 'a' | Should -BeNullOrEmpty
        $list.LoadIcons(@('a'), @($explorer), $true); Get-Icon $list 'a' | Should -Not -BeNullOrEmpty
        $list.LoadIcons(@('a'), @('Q:\nada.exe|0'), $true); Get-Icon $list 'a' | Should -Not -BeNullOrEmpty
    }
    It 'no relee lo que ya tiene' { $list.LoadIcons(@('a'), @($explorer), $true); $one = Get-Icon $list 'a'; $list.LoadIcons(@('a'), @($explorer), $true); [object]::ReferenceEquals($one, (Get-Icon $list 'a')) | Should -BeTrue }
}

Describe 'Relevo en la bandeja' {
    BeforeEach { $state = @{ Visible = $false; Ocupada = $false; Pendiente = $false; Oculta = 6; SeAbrio = $true; Charla = $false; Primera = $true } }
    It 'le deja el lugar al guardián cuando la cerraste hace un rato' { Test-RelayDue $state | Should -BeTrue }
    It 'no releva si <Caso>' -ForEach @(
        @{ Caso = 'está a la vista'; Cambio = @{ Visible = $true } }, @{ Caso = 'está trabajando'; Cambio = @{ Ocupada = $true } }
        @{ Caso = 'le falta la revisión que vino a hacer'; Cambio = @{ Pendiente = $true } }, @{ Caso = 'recién la cerraste'; Cambio = @{ Oculta = 3 } }
        @{ Caso = 'hay una charla de hace poco'; Cambio = @{ Charla = $true; Oculta = 60 } }, @{ Caso = 'recién arrancó la PC'; Cambio = @{ SeAbrio = $false; Oculta = 2 } }
    ) { foreach ($key in $Cambio.Keys) { $state[$key] = $Cambio[$key] }; Test-RelayDue $state | Should -BeFalse }
    It 'la que abrió el guardián se va apenas termina' { $state.SeAbrio = $false; $state.Primera = $false; $state.Oculta = 2; Test-RelayDue $state | Should -BeTrue }
    It 'el seguimiento de la memoria sigue donde estaba' {
        [LeakWatch]::Reset(); $born = Get-Date
        try {
            foreach ($gb in 1, 1.5, 2, 2.6) { foreach ($i in 1..[LeakWatch]::PerHour) { $all = New-Object 'Collections.Generic.Dictionary[int,ProgramUse]'; $all[5] = New-Use 'crece' ($gb * 1GB) $born; [LeakWatch]::Add($all) } }
            $saved = [LeakWatch]::Save(); [LeakWatch]::Reset(); [LeakWatch]::Current().Count | Should -Be 0
            [LeakWatch]::Load($saved + 'roto' + $null)
            foreach ($i in 1..[LeakWatch]::PerHour) { $all = New-Object 'Collections.Generic.Dictionary[int,ProgramUse]'; $all[5] = New-Use 'crece' 3.3GB $born; [LeakWatch]::Add($all) }
            [LeakWatch]::Current().Count | Should -Be 1; [LeakWatch]::Current()[0].Hours | Should -Be 4
        } finally { [LeakWatch]::Reset() }
    }
}

Describe 'Discos sin el módulo de Windows' {
    BeforeAll {
        function New-Disk([int]$id, [int]$media, [int]$bus, $health, [int[]]$state) { [pscustomobject]@{ DeviceId = "$id"; FriendlyName = "Disco $id "; Size = 100GB; MediaType = $media; BusType = $bus; HealthStatus = $health; OperationalStatus = $state } }
    }
    BeforeEach {
        Mock Get-CimAssociatedInstance { throw 'sin permiso' }
        Mock Get-DiskSpin { -1 }
        Mock Get-StorageItem { @((New-Disk 1 3 11 1 @(5)), (New-Disk 0 4 17 0 @(2)), (New-Disk 2 0 7 2 @(6, 99)), (New-Disk 3 0 11 5 @(0))) } -ParameterFilter { $kind -eq 'PhysicalDisk' }
        Mock Get-StorageItem { @([pscustomobject]@{ DriveLetter = [char]'C'; DiskNumber = 0 }, [pscustomobject]@{ DriveLetter = [char]0; DiskNumber = 0 }, [pscustomobject]@{ DriveLetter = [char]'D'; DiskNumber = 1 }, [pscustomobject]@{ DriveLetter = [char]'E'; DiskNumber = 2 }) } -ParameterFilter { $kind -eq 'Partition' }
        Mock Get-StorageItem { @('C', 'D', 'E' | ForEach-Object { [pscustomobject]@{ DriveLetter = [char]$_; DriveType = 3; FileSystem = 'NTFS'; FileSystemLabel = "Unidad $_"; Size = 90GB } }) } -ParameterFilter { $kind -eq 'Volume' }
    }
    It 'dice de qué tipo es cada disco, cómo está y qué letras tiene' {
        $disks = @(Get-DiskHealth); $disks.Id | Should -Be '0', '1', '2', '3'; $disks.Tipo | Should -Be 'SSD', 'Disco rígido', 'Disco USB', 'Disco'
        $disks.Estado | Should -Be 'Bien', 'Atención', 'Mal', 'Sin datos'; $disks[0].Letras | Should -Be @('C:'); $disks[0].Notas.Count | Should -Be 0
        $disks[1].Notas[0] | Should -BeLike '*va a fallar pronto*'; $disks[2].Notas[0] | Should -BeLike '*error, código 99*'
    }
    It 'las unidades para optimizar no incluyen las USB' { $drives = @(Get-FixedDrives); $drives.Letra | Should -Be 'C', 'D'; $drives.Tipo | Should -Be 'SSD', 'Disco rígido' }
    It 'le pregunta al disco cuando Windows no sabe el tipo' {
        Mock Get-DiskSpin { 1 }; Get-DiskKind (New-Disk 3 0 11 0 @(0)) | Should -Be 'Disco rígido'
        Mock Get-DiskSpin { 0 }; Get-DiskKind (New-Disk 3 0 11 0 @(0)) | Should -Be 'SSD'; Get-DiskKind (New-Disk 3 0 7 0 @(0)) | Should -Be 'Disco USB'
        [DiskKind]::Spins(999) | Should -Be -1
    }
    It 'aconseja qué hacer con cada disco: <Tipo>, <Dias> días, <Frag> %, <Libre> libre, salud <Salud> = <Es>' -ForEach @(
        @{ Tipo = 'SSD'; Dias = 3; Frag = 0; Libre = 50; Salud = 0; Es = 'Bien' }, @{ Tipo = 'SSD'; Dias = 40; Frag = 0; Libre = 50; Salud = 0; Es = 'Conviene' }, @{ Tipo = 'SSD'; Dias = 3; Frag = 60; Libre = 50; Salud = 0; Es = 'Bien' }
        @{ Tipo = 'SSD'; Dias = 3; Frag = 0; Libre = 5; Salud = 0; Es = 'Liberar' }, @{ Tipo = 'SSD'; Dias = 40; Frag = 0; Libre = 5; Salud = 0; Es = 'Conviene' }, @{ Tipo = 'SSD'; Dias = -1; Frag = -1; Libre = 50; Salud = 0; Es = 'Conviene' }
        @{ Tipo = 'Disco rígido'; Dias = 3; Frag = 2; Libre = 50; Salud = 0; Es = 'Bien' }, @{ Tipo = 'Disco rígido'; Dias = 3; Frag = 14; Libre = 50; Salud = 0; Es = 'Conviene' }, @{ Tipo = 'Disco rígido'; Dias = 60; Frag = 14; Libre = 4; Salud = 0; Es = 'Liberar' }
        @{ Tipo = 'Disco rígido'; Dias = 60; Frag = 14; Libre = 50; Salud = 1; Es = 'Dejalo' }
    ) {
        $now = Get-Date
        $advice = @(Get-DriveAdvice @{ Tipo = $Tipo; Libre = $Libre; Bytes = 100; Salud = $Salud; Fragmentado = $Frag; Ultima = $(if ($Dias -ge 0) { $now.AddDays(-$Dias) }) } $now)
        $advice[0] | Should -Be $Es; $advice[1] | Should -Not -BeNullOrEmpty
    }
    It 'lee la fecha y la fragmentación que anotó Windows' {
        $raw = [byte[]]@(234, 7, 12, 0, 0, 0, 27, 0, 12, 0, 30, 0, 0, 0, 0, 0)
        Mock Get-ItemProperty { [pscustomobject]@{ LastRunTime = $raw; MovableFiles = 100; LastRunPercentFragmentation = 14 } }
        $read = Read-DriveStatistics '\\?\Volume{5103098e-0000-0000-0000-100000000000}\'; $read.Fragmentado | Should -Be 14; $read.Ultima | Should -Be ([DateTime]'2026-12-27T12:30:00')
        Mock Get-ItemProperty { [pscustomobject]@{ LastRunTime = (New-Object byte[] 16); MovableFiles = 0 } }; Read-DriveStatistics '\\?\Volume{5103098e-0000-0000-0000-100000000000}\' | Should -BeNullOrEmpty
        Read-DriveStatistics '..\otra' | Should -BeNullOrEmpty
    }
    It 'el código no vuelve a cargar ese módulo, que no se puede descargar' {
        foreach ($file in 'Motor', 'Aplicaciones', 'Optimizar', 'Asistente', 'Diagnostico', 'Herramientas', 'Cuidado', 'Utiles', 'Limpiador-IA') {
            $ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $source "$file.ps1"), [ref]$null, [ref]$null)
            @($ast.FindAll({ param($node) $node -is [Management.Automation.Language.CommandAst] -and $node.GetCommandName() -in 'Get-PhysicalDisk', 'Get-Partition', 'Get-Volume', 'Get-Disk', 'Get-StorageReliabilityCounter' }, $true)).Count | Should -Be 0 -Because $file
        }
    }
}

Describe 'Trabajos callados de a uno' {
    It 'en la bandeja espera al anterior, con la ventana abierta no, y uno trabado no frena a los demás' {
        $now = Get-Date; $recent = @{ Since = $now.AddSeconds(-20) }; $stuck = @{ Since = $now.AddMinutes(-3) }
        Test-QuietTurn $false @() $now | Should -BeTrue; Test-QuietTurn $false @($recent) $now | Should -BeFalse
        Test-QuietTurn $true @($recent) $now | Should -BeTrue; Test-QuietTurn $false @($stuck) $now | Should -BeTrue
        Test-QuietTurn $false @($stuck, $recent) $now | Should -BeFalse
    }
}

Describe 'Atajos de teclado' {
    It '<Tecla> con Ctrl, Mayúsculas <Mayus> y Alt <Alt> desde la primera lleva a «<Va>»' -TestCases @(
        @{ Tecla = 'D1'; Mayus = $false; Alt = $false; Va = 'A' }, @{ Tecla = 'NumPad3'; Mayus = $false; Alt = $false; Va = 'C' }
        @{ Tecla = 'D4'; Mayus = $false; Alt = $false; Va = '' }, @{ Tecla = 'D2'; Mayus = $false; Alt = $true; Va = '' }
        @{ Tecla = 'Tab'; Mayus = $false; Alt = $false; Va = 'B' }, @{ Tecla = 'Tab'; Mayus = $true; Alt = $false; Va = 'C' }
        @{ Tecla = 'F5'; Mayus = $false; Alt = $false; Va = '' }
    ) { param($Tecla, $Mayus, $Alt, $Va) "$(Get-ShortcutPage @('A', 'B', 'C') 'A' ([Windows.Forms.Keys]$Tecla) $true $Mayus $Alt)" | Should -Be $Va }
    It 'da la vuelta al llegar al final y sin Ctrl no hace nada' {
        Get-ShortcutPage @('A', 'B', 'C') 'C' ([Windows.Forms.Keys]::Tab) $true $false $false | Should -Be 'A'
        Get-ShortcutPage @('A', 'B', 'C') 'A' ([Windows.Forms.Keys]::D2) $false $false $false | Should -BeNullOrEmpty
    }
}

Describe 'Buscador' {
    BeforeAll {
        $entries = @(@{ Nombre = 'Qué usa la memoria'; Claves = 'ram' }, @{ Nombre = 'Papelera'; Claves = 'basura' }, @{ Nombre = 'Memoria virtual'; Claves = '' }, @{ Nombre = 'Notepad++'; Claves = '' })
    }
    It 'no le importan las tildes ni las mayúsculas' { @(Find-Entries $entries 'QUE USA').Nombre | Should -Be @('Qué usa la memoria') }
    It 'primero lo que empieza con lo escrito' { @(Find-Entries $entries 'memoria').Nombre | Should -Be @('Memoria virtual', 'Qué usa la memoria') }
    It 'encuentra por las claves y por partes de palabras' { @(Find-Entries $entries 'ram').Nombre | Should -Be @('Qué usa la memoria'); @(Find-Entries $entries 'peler').Nombre | Should -Be @('Papelera') }
    It 'pide todas las palabras' { @(Find-Entries $entries 'memoria papelera').Count | Should -Be 0; @(Find-Entries $entries 'notepad++').Count | Should -Be 1 }
    It 'sin texto muestra el principio de la lista' { @(Find-Entries $entries '  ' 2).Count | Should -Be 2 }
}

Describe 'Registro de errores' {
    BeforeEach { $script:errorSeen = @{}; if ([IO.File]::Exists($errorFile)) { [IO.File]::Delete($errorFile) } }
    It 'anota dónde falló, una vez por sesión y sin tu usuario' {
        foreach ($i in 1..3) { try { throw "no encontré $env:USERPROFILE\algo" } catch { Write-ErrorLog 'ventana, Inicio' $_ '2.21.0' } }
        $lines = @(Get-ErrorLog); $lines.Count | Should -Be 1
        $lines[0] | Should -BeLike '*2.21.0 | ventana, Inicio | *no encontré*algo*throw*'
        $lines[0] | Should -Not -Match ([regex]::Escape($env:USERPROFILE))
    }
    It 'no pasa de 200 renglones y nunca falla' {
        [IO.File]::WriteAllLines($errorFile, [string[]](1..230 | ForEach-Object { "viejo $_" }))
        Write-ErrorLog 'x' (New-Object Exception 'nuevo'); @([IO.File]::ReadAllLines($errorFile)).Count | Should -Be 200
        { Write-ErrorLog 'x' $null; Write-ErrorLog 'x' 'solo texto' } | Should -Not -Throw
    }
    It 'sale en el informe de ayuda' {
        Write-ErrorLog 'tarea calor' (New-Object Exception 'se rompió')
        Get-HelpReport '9.9' @() @{ Procesador = 'P'; Placa = 'G'; Ram = 16 } | Should -BeLike '*Errores de la app:*se rompió*'
    }
}

Describe 'Guardián de la bandeja' {
    BeforeAll {
        $guardFile = Join-Path $dataFolder 'guardia.txt'; $guardBack = Join-Path $dataFolder 'guardia-vuelta.txt'; $useFile = Join-Path $dataFolder 'uso-real.txt'
        function New-Rule([string]$text) { New-Object Text.RegularExpressions.Regex($text, 'IgnoreCase') }
    }
    It 'lee lo que le deja la app completa' {
        $App = @{ UpdateMiss = @{ Version = '9.9.10'; Fecha = [DateTime]'2026-01-01' } }; Save-GuardState '9.9.9' @{}; [GuardFile]::Read($guardFile)['ocupada'][0] | Should -Be "9.9.10|$(([DateTime]'2026-01-01 01:00').Ticks)"; $App = @{}
        Save-GuardState '9.9.9' @{ control = 5; visto = @('a', "b`nc"); aviso = "Listo`tMe actualicé." }
        $data = [GuardFile]::Read($guardFile); $data['aviso'][0] | Should -Be "Listo`tMe actualicé."; $data['version'][0] | Should -Be '9.9.9'; $data['control'][0] | Should -Be '5'; @($data['visto']) | Should -Be @('a', 'b c')
        # Lo que el guardián compila tiene que ser una expresión válida, y conocer las impresoras.
        foreach ($key in 'cuidar', 'ayudantes', 'avisan', 'carpetasjuego', 'nojuego') { { New-Rule $data[$key][0] } | Should -Not -Throw }
        (New-Rule $data['cuidar'][0]).IsMatch('epsonscan') | Should -BeTrue
    }
    It 'reconoce un juego, y no un navegador en pantalla completa' {
        $games = New-Rule $gameFolders; $never = New-Rule $notGames; $none = [string[]]@(); $check = { param($path, $full, $yes, $no) [Guard]::Maybe($path, $full, $games, $never, $none, [string[]]@($yes), [string[]]@($no), $windowsPrefix) }
        & $check 'D:\SteamLibrary\steamapps\common\Juego\juego.exe' $false @() @() | Should -BeTrue
        & $check 'C:\Raro\juego.exe' $true @() @() | Should -BeTrue
        & $check 'C:\Raro\juego.exe' $false @() @() | Should -BeFalse
        & $check 'C:\Raro\juego.exe' $false @('C:\Raro\juego.exe') @() | Should -BeTrue
        & $check 'C:\Raro\juego.exe' $true @() @('C:\Raro') | Should -BeFalse
        & $check 'C:\Program Files\Google\Chrome\Application\chrome.exe' $true @() @() | Should -BeFalse
    }
    It 'ofrece solo una versión más nueva' {
        [Guard]::Newer('https://github.com/a/b/releases/tag/v2.40.0', '2.33.1') | Should -Be '2.40.0'
        [Guard]::Newer('https://github.com/a/b/releases/tag/v2.33.1', '2.33.1') | Should -Be ''; [Guard]::Newer($null, '2.33.1') | Should -Be ''; [Guard]::Newer('https://otro/x', '2.33.1') | Should -Be ''
    }
    It 'si la versión nueva encontró el programa ocupado, vuelve a preguntar en una hora' {
        $at = [DateTime]'2026-12-31 07:20'; $busy = "2.40.0|$($at.Ticks)"
        [Guard]::AskMark('2.40.0', $at, '') | Should -Be ([Guard]::AskMark('2.40.0', $at.AddHours(4), ''))
        [Guard]::AskMark('2.40.0', $at.AddMinutes(-1), $busy) | Should -Be ''
        [Guard]::AskMark('2.40.0', $at, $busy) | Should -Not -Be ([Guard]::AskMark('2.40.0', $at, ''))
        [Guard]::AskMark('2.40.0', $at, $busy) | Should -Not -Be ([Guard]::AskMark('2.40.0', $at.AddHours(1), $busy))
        [Guard]::AskMark('2.41.0', $at, $busy) | Should -Be ([Guard]::AskMark('2.41.0', $at, ''))
    }
    It 'lo que juntó queda en los archivos de siempre' {
        foreach ($file in $usageFile, $spikeFile, $bootFile, $historyFile) { if ([IO.File]::Exists($file)) { [IO.File]::Delete($file) } }
        $now = (Get-Date).AddMinutes(-90); $us = $now.Ticks
        [GuardFile]::Write($guardBack, [Collections.Generic.List[string]]@("motivo`tcontrol`t", "abierto`t$us`tC:\Ejemplo\uno.exe", "abierto`t$us`tC:\Ejemplo\dos.exe", "libre`t$us`tC:\=5000;D:\=7000"
            "arranque`t$us`t42`t3.5`t1000", "arranquep`tuno`tC:\Ejemplo\uno.exe`t2.5`t300`t4", "pico`t$us`tcpu`tuno`tC:\Ejemplo\uno.exe`t95`t0`t$us"))
        $back = Read-GuardBack; [IO.File]::Exists($guardBack) | Should -BeFalse; Read-GuardBack | Should -BeNullOrEmpty
        Import-GuardBack $back
        $apps = (Read-Json $usageFile @{}).Apps; $apps['C:\Ejemplo\uno.exe'].Muestras | Should -Be 1; $apps.Count | Should -Be 2
        $boot = @((Read-Json $bootFile @{}).Arranques); $boot[0].Segundos | Should -Be 42; $boot[0].Reposo | Should -Be 3.5; $boot[0].Programas[0].Proceso | Should -Be 'uno'
        [IO.File]::ReadAllText($historyFile) | Should -Match '7000'
        [IO.File]::Exists($spikeFile) | Should -BeTrue
        [IO.File]::Exists($errorFile) | Should -BeFalse
    }
    It 'la carga que midió suma a la de estos días' {
        $diary = @{ Dias = @{} }; $us = (Get-Date).Ticks
        Import-GuardLoad $diary @{ renglones = @("carga`t$us`t0`tuno", "cargap`tdos`tDos`tC:\Ejemplo\dos.exe`t1`t12.5`t0") }
        ConvertTo-Json $diary -Depth 8 | Should -Match 'dos'
        # Con los renglones de la versión anterior no hay memoria ni dormidos; con los nuevos, sí.
        $day = @($diary.Semana.Values)[0]; $day.ConMemoria | Should -Be 0
        Import-GuardLoad $diary @{ renglones = @("carga`t$us`t0`tuno`t55`t3") }; $day.ConMemoria | Should -Be 1; $day.Memoria | Should -Be 55; $day.Duermen | Should -Be 3; $day.Veces | Should -Be 2
    }
    It 'la primera vez aprovecha lo que ya se sabía, pero mide unos días antes de decidir' {
        [UseWatch]::Reset(); Write-Json $usageFile @{ Desde = (Get-Date).AddDays(-60).ToString('o'); Apps = @{ 'C:\Ejemplo\uno.exe' = @{ Dias = 5; Muestras = 9; Ultimo = (Get-Date).AddDays(-1).ToString('s') } } }
        Start-UseWatch; [UseWatch]::Week('uno', (Get-Date)) | Should -Be 1; [UseWatch]::Unused('otro', (Get-Date)) | Should -Be -1; [UseWatch]::Unused('otro', (Get-Date).AddDays(3.1)) | Should -Be 7
        [UseWatch]::Reset()
    }
}
