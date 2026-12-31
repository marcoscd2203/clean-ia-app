# Pruebas de las herramientas de la 2.16 y de la app en inglés (Pester 5, Windows PowerShell 5.1). No abren ventanas ni piden permisos.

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
}

Describe 'Memoria que no para de crecer' {
    It 'avisa después de varias horas creciendo' { [LeakWatch]::Grows([Collections.Generic.List[long]]@(1GB, 1.4GB, 1.9GB, 2.4GB, 3GB)) | Should -BeGreaterThan 3 }
    It 'no avisa si <Caso>' -ForEach @(
        @{ Caso = 'baja en el medio'; Horas = @(1GB, 2GB, 1.2GB, 2.4GB, 3GB) }
        @{ Caso = 'pasó poco tiempo'; Horas = @(1GB, 2GB, 3GB) }
        @{ Caso = 'usa poca memoria'; Horas = @(100MB, 200MB, 300MB, 400MB, 500MB) }
        @{ Caso = 'se quedó quieto'; Horas = @(3GB, 3GB, 3GB, 3GB, 3GB) }
    ) { [LeakWatch]::Grows([Collections.Generic.List[long]]$Horas) | Should -Be 0 }
    It 'no reinicia algo de Windows' { $r = Restart-Program ([pscustomobject]@{ Nombre = 'x'; Proceso = 'x'; Cerrable = $false }) $null; $r.Ok | Should -BeFalse; $r.Nombre | Should -Be 'x' }
}

Describe 'Después de actualizar Windows' {
    BeforeEach {
        foreach ($file in [IO.Directory]::GetFiles($dataFolder)) { [IO.File]::Delete($file) }
        $script:distintos = @()
        Mock Get-DriftedTweaks { $script:distintos }
        Mock Get-Tweaks { foreach ($id in 'a', 'b', 'defender') { if ($id -ne 'defender') { [pscustomobject]@{ Id = $id; Nombre = $id; Pendientes = @(1) } } } }
    }
    It 'la primera vez solo anota' { $script:distintos = @('a'); Watch-WindowsUpdate '1.1' | Should -BeNullOrEmpty; (Get-WindowsDrift).Ajustes | Should -BeNullOrEmpty }
    It 'avisa una vez lo que cambió con la actualización' {
        [void](Watch-WindowsUpdate '1.1'); $script:distintos = @('a')
        (Watch-WindowsUpdate '1.2').Cuantos | Should -Be 1
        Watch-WindowsUpdate '1.2' | Should -BeNullOrEmpty
        @((Get-WindowsDrift).Ajustes).Id | Should -Be 'a'
        Clear-WindowsDrift; (Get-WindowsDrift).Ajustes | Should -BeNullOrEmpty
    }
    It 'lo que ya habías cambiado vos no cuenta' { [void](Watch-WindowsUpdate '1.1'); $script:distintos = @('a'); [void](Watch-WindowsUpdate '1.1'); Watch-WindowsUpdate '1.2' | Should -BeNullOrEmpty }
    It 'no toca la seguridad' { [void](Watch-WindowsUpdate '1.1'); $script:distintos = @('defender'); Watch-WindowsUpdate '1.2' | Should -BeNullOrEmpty }
}

Describe '¿Mi PC corre este juego?' {
    BeforeAll {
        $pc = @{ Procesador = 'AMD Ryzen 5 5600X'; PuntosProcesador = 21900; Placa = 'NVIDIA GeForce GTX 1060'; PuntosPlaca = 9900; Ram = 16; Libre = 200GB; Windows = 22631 }
        $html = '<strong>Minimum:</strong><br><ul class="bb_ul"><li>OS: Windows 10</li><li><strong>Processor:</strong> INTEL CORE I5-8400 or AMD RYZEN 3 3300X<br></li><li><strong>Memory:</strong> 12 GB RAM<br></li><li><strong>Graphics:</strong> NVIDIA GEFORCE GTX 1060 3 GB or AMD RADEON RX 580 4 GB<br></li><li><strong>Storage:</strong> 60 GB available space</li></ul>'
    }
    It 'lee la ficha de Steam' { $r = ConvertFrom-Requirements $html; $r.Procesador | Should -BeLike 'INTEL CORE I5-8400*'; $r.Memoria | Should -Be '12 GB RAM'; $r.Placa | Should -BeLike '*GTX 1060*'; $r.Disco | Should -BeLike '60 GB*'; $r.Windows | Should -Be 'Windows 10' }
    It 'reconoce la placa <Texto>' -ForEach @(@{ Texto = 'NVIDIA GeForce RTX 3070 Ti'; Clave = 'rtx3070ti' }, @{ Texto = 'AMD Radeon RX 6600 XT'; Clave = 'rx6600xt' }, @{ Texto = 'Intel(R) UHD Graphics 630'; Clave = 'uhd630' }, @{ Texto = 'Intel Arc A380'; Clave = 'arca380' }) { @(Find-Cards $Texto)[0].Clave | Should -Be $Clave }
    It 'reconoce el procesador <Texto>' -ForEach @(@{ Texto = 'Intel(R) Core(TM) i5-9400F CPU @ 2.90GHz'; Puntos = 9600 }, @{ Texto = 'AMD Ryzen 5 5600X 6-Core Processor'; Puntos = 21900 }, @{ Texto = '12th Gen Intel(R) Core(TM) i7-12700K'; Puntos = 31000 }) { @(Find-Processors $Texto)[0].Puntos | Should -Be $Puntos }
    It 'si llega justo al mínimo, corre' { $low = ConvertFrom-Requirements $html; (Get-GameVerdict @(Compare-Requirements $pc $low @{}) $false).Texto | Should -BeLike 'Sí, llega al mínimo*' }
    It 'dice qué falta' { $high = @{ Placa = 'NVIDIA GeForce RTX 4080'; Memoria = '32 GB RAM'; Procesador = 'Intel Core i5-8400' }; $r = Get-GameVerdict @(Compare-Requirements $pc $high @{}) $false; $r.Estado | Should -Be 'Mal'; $r.Texto | Should -BeLike '*placa de video, memoria*' }
    It 'no inventa cuando no sabe' { (Get-GameVerdict @(Compare-Requirements $pc @{ Placa = 'Una placa rara'; Memoria = '8 GB' } @{}) $false).Estado | Should -Be 'Info'; (Get-GameVerdict @() $false).Estado | Should -Be 'Info' }
    It 'pasa las unidades a GB' { ConvertTo-Gigabytes '512 MB' | Should -Be 0.5; ConvertTo-Gigabytes '1 TB' | Should -Be 1024; ConvertTo-Gigabytes 'nada' | Should -Be 0 }
}

Describe '¿Qué me conviene mejorar?' {
    BeforeEach { $facts = @{ Disco = 'SSD'; DiscoLibre = 50; Ram = 16; Modulos = 2; Ranuras = 4; Memoria = 50; PicosMemoria = 0; PicosProcesador = 0; Juega = $true; Fps = 0; Juego = ''; Placa = 'x'; PuntosPlaca = 20000; Procesador = 'y'; PuntosProcesador = 20000; Portatil = $false } }
    It 'si está todo bien, no manda a gastar' { @(Get-UpgradeAdvice $facts | Where-Object { $_.Estado -ne 'Está bien' }).Count | Should -Be 0 }
    It 'el disco rígido va primero' { $facts.Disco = 'Disco rígido'; $facts.Ram = 8; $r = @(Get-UpgradeAdvice $facts); $r[0].Pieza | Should -Be 'Disco'; $r[0].Estado | Should -Be 'Conviene'; $r[1].Pieza | Should -Be 'Memoria'; $r[1].Porque | Should -BeLike '*2 ranuras libres*' }
    It 'si no sabe qué disco es, no aconseja cambiarlo' { $facts.Disco = 'Disco'; (Get-UpgradeAdvice $facts | Where-Object Pieza -eq 'Disco').Estado | Should -Be 'Está bien' }
    It 'los FPS medidos mandan sobre la placa' { $facts.PuntosPlaca = 3000; $facts.Fps = 90; $facts.Juego = 'z'; (Get-UpgradeAdvice $facts | Where-Object Pieza -eq 'Placa de video').Estado | Should -Be 'Está bien' }
}

Describe 'Apps que vienen con Windows' {
    BeforeEach { foreach ($file in [IO.Directory]::GetFiles($dataFolder)) { [IO.File]::Delete($file) } }
    It 'solo muestra las de la lista segura' {
        $r = @(Get-BundledApps @([pscustomobject]@{ Name = 'Microsoft.WindowsStore'; PackageFullName = 's' }, [pscustomobject]@{ Name = 'Microsoft.BingNews'; PackageFullName = 'n'; PackageFamilyName = 'nf' }, [pscustomobject]@{ Name = 'Microsoft.WindowsMaps'; NonRemovable = $true }))
        $r.Count | Should -Be 1; $r[0].Paquete | Should -Be 'Microsoft.BingNews'
    }
    It 'quita, recuerda y devuelve' {
        $script:puestas = @([pscustomobject]@{ Name = 'Microsoft.BingNews'; PackageFullName = 'n'; PackageFamilyName = 'nf' })
        Mock Get-AppxPackage { $script:puestas }; Mock Remove-AppxPackage { $script:puestas = @() }; Mock Add-AppxPackage { }
        $r = @(Switch-BundledApps @('Microsoft.BingNews') $null); $r[0].Ok | Should -BeTrue; $r[0].Quitada | Should -BeTrue
        @(Get-BundledApps)[0].Instalada | Should -BeFalse
        (@(Switch-BundledApps @('Microsoft.BingNews') $null)[0]).Ok | Should -BeTrue
        Should -Invoke Add-AppxPackage -Times 1; @(Get-BundledApps).Count | Should -Be 0
    }
    It 'si Windows ya no la guarda, manda a la Store' {
        Write-Json $bundledFile @{ Quitadas = @(@{ Paquete = 'Microsoft.BingNews'; Familia = 'nf' }) }
        Mock Get-AppxPackage { }; Mock Add-AppxPackage { throw 'no' }
        $r = @(Switch-BundledApps @('Microsoft.BingNews') $null)[0]; $r.Tienda | Should -Be '9WZDNCRFHVFW'; $r.Ok | Should -BeFalse
    }
}

Describe 'Ping por región' {
    It 'pone en palabras <Ms> ms' -ForEach @(@{ Ms = 20; Dice = 'Excelente' }, @{ Ms = 60; Dice = 'Bien' }, @{ Ms = 100; Dice = 'Se nota' }, @{ Ms = 250; Dice = 'Muy lejos' }, @{ Ms = -1; Dice = 'No contestó' }) { Get-PingWord $Ms | Should -Be $Dice }
    It 'con la red quieta no señala a nadie' { (Select-NetworkBusy 100KB 2 @{} @{} @()).Programas.Count | Should -Be 0 }
    It 'un equipo que no existe da -1' { [RegionProbe]::Connect('no-existe.invalid', 443, 1) | Should -Be -1 }
}

Describe 'Panel durante el juego' {
    It 'los FPS pasan de un proceso a otro' {
        $a = [FrameLink]::Create(); try { $b = [FrameLink]::Open($a.Name); try { $a.Target = 77; $b.Target | Should -Be 77; $b.Fps = 59.94; $a.Fps | Should -Be 59.9; $a.Alive | Should -BeFalse; $b.Beat = [Environment]::TickCount; $a.Alive | Should -BeTrue } finally { $b.Dispose() } } finally { $a.Dispose() }
    }
    It 'muestra solo lo elegido y lo que pudo medir' {
        $data = New-Object 'Collections.Generic.Dictionary[string,double]'; $data['gpu-uso'] = 97; $data['gpu-vent'] = 0; $data['ram-uso'] = 60; $data['cpu-uso'] = 10
        $rows = @([GamePanel]::Read($data, [string[]]@('fps', 'gpu-uso', 'gpu-vent', 'gpu-temp', 'ram-uso')))
        $rows.Count | Should -Be 2; $rows[0] -join '|' | Should -Be 'GPU|97 %|vent. parado'; $rows[1] -join '|' | Should -Be 'RAM|60 %'
        [GamePanel]::Format($data, 'cpu-temp') | Should -Be ''
    }
    It 'sin porcentaje muestra las vueltas del ventilador' { $data = New-Object 'Collections.Generic.Dictionary[string,double]'; $data['gpu-rpm'] = 1040; [GamePanel]::Format($data, 'gpu-vent') | Should -Be '1040 rpm' }
    It 'lee esta PC sin permisos' { $s = New-Object Sensors; try { [void]$s.Read($null); Start-Sleep -Milliseconds 300; $d = $s.Read($null) } finally { $s.Dispose() }; $d['ram-uso'] | Should -BeGreaterThan 0; $d['ram-gb'] | Should -BeGreaterThan 0; $d.ContainsKey('cpu-uso') | Should -BeTrue; $d.ContainsKey('fps') | Should -BeFalse }
    It 'toma la temperatura del procesador de <Programa>' -ForEach @(@{ Programa = 'Afterburner' }, @{ Programa = 'CoreTemp' }) {
        $name = 'Local\Prueba' + [Guid]::NewGuid().ToString('N'); $map = [IO.MemoryMappedFiles.MemoryMappedFile]::CreateNew($name, 65536); $view = $map.CreateViewAccessor()
        try {
            if ($Programa -eq 'Afterburner') {
                $view.Write(0, [int]0x4D41484D); $view.Write(8, [int]32); $view.Write(12, [int]2); $view.Write(16, [int]1324)
                $text = [Text.Encoding]::ASCII.GetBytes('GPU temperature'); $view.WriteArray(32, $text, 0, $text.Length); $view.Write(32 + 1300, [single]70)
                $text = [Text.Encoding]::ASCII.GetBytes('CPU temperature'); $view.WriteArray(32 + 1324, $text, 0, $text.Length); $view.Write(32 + 1324 + 1300, [single]55)
            } else { $view.Write(1536, [int]2); $view.Write(1540, [int]1); $view.Write(1544, [single]50); $view.Write(1548, [single]55) }
            [Sensors]::$Programa($name) | Should -Be 55
        } finally { $view.Dispose(); $map.Dispose() }
        [Sensors]::$Programa('Local\NoEstaAbierto') | Should -Be 0
    }
    It 'el mínimo señala los tirones' {
        $now = [DateTime]::UtcNow.ToFileTimeUtc(); $queue = New-Object 'Collections.Generic.Queue[long]'; $at = $now - 100000000
        for ($i = 0; $i -lt 500; $i++) { $at += $(if ($i % 100 -eq 50) { 1000000 } else { 100000 }); $queue.Enqueue($at) }
        [LiveFrames]::Worst($queue, $now) | Should -BeLessThan 12; [LiveFrames]::Worst((New-Object 'Collections.Generic.Queue[long]'), $now) | Should -Be 0
    }
    It 'cerrar un panel dos veces no deja sin sensores a los demás' {
        $s = New-Object Sensors; try {
            [void]$s.Read($null); $before = $s.Read($null).ContainsKey('gpu-vent')
            foreach ($i in 1..3) { $p = New-Object GamePanel(0, (New-Object PanelLook), $null, 1); $p.Hushed = $true; $p.Close(); $p.Dispose() }
            Start-Sleep -Milliseconds 800; $s.Read($null).ContainsKey('gpu-vent') | Should -Be $before
        } finally { $s.Dispose() }
    }
    It 'escribe las teclas <Numero> como <Texto>' -ForEach @(@{ Numero = 196728; Texto = 'Ctrl+Shift+F9' }, @{ Numero = 196730; Texto = 'Ctrl+Shift+F11' }, @{ Numero = 262193; Texto = 'Alt+1' }, @{ Numero = 0; Texto = 'Sin tecla' }) {
        $source = [IO.File]::ReadAllText((Join-Path (Split-Path $PSScriptRoot) 'Limpiador-IA.ps1')); $tree = [Management.Automation.Language.Parser]::ParseInput($source, [ref]$null, [ref]$null)
        . ([scriptblock]::Create($tree.Find({ $args[0] -is [Management.Automation.Language.FunctionDefinitionAst] -and $args[0].Name -eq 'Format-Keys' }, $true).Extent.Text))
        Format-Keys $Numero | Should -Be $Texto
    }
    It 'la vista previa cambia con el tamaño y la forma' {
        $data = New-Object 'Collections.Generic.Dictionary[string,double]'; $data['gpu-uso'] = 97; $data['ram-uso'] = 60
        $look = New-Object PanelLook; $look.Items = 'gpu-uso', 'ram-uso'; $list = [GamePanel]::Preview($data, $look, 1); $look.Bar = $true; $bar = [GamePanel]::Preview($data, $look, 1); $look.Size = 1.6; $big = [GamePanel]::Preview($data, $look, 1)
        try { $bar.Width | Should -BeGreaterThan $list.Width; $bar.Height | Should -BeLessThan $list.Height; $big.Height | Should -BeGreaterThan $bar.Height } finally { $list.Dispose(); $bar.Dispose(); $big.Dispose() }
    }
    It 'escribe la hora como la tenga Windows' {
        $data = New-Object 'Collections.Generic.Dictionary[string,double]'; $data['hora'] = (21 * 3600 + 34 * 60 + 5) / 60; $was = [Threading.Thread]::CurrentThread.CurrentCulture
        try {
            [Threading.Thread]::CurrentThread.CurrentCulture = 'en-GB'; [GamePanel]::Format($data, 'hora') | Should -Be '21:34:05'
            [Threading.Thread]::CurrentThread.CurrentCulture = 'en-US'; [GamePanel]::Format($data, 'hora') | Should -Be '9:34:05 PM'
        } finally { [Threading.Thread]::CurrentThread.CurrentCulture = $was }
        @([GamePanel]::Read($data, [string[]]@('hora'))).Count | Should -Be 1; @([GamePanel]::Read($data, [string[]]@('ram-uso'))).Count | Should -Be 0
    }
    It 'el panel no cambia de ancho cuando cambian los números' {
        $look = New-Object PanelLook; $look.Items = 'fps', 'gpu-uso', 'gpu-temp', 'cpu-uso', 'hora'
        foreach ($bar in $false, $true) {
            $look.Bar = $bar; $sizes = foreach ($case in @(7, 1, 40, 3, 61), @(144, 100, 87, 98, 1368)) {
                $data = New-Object 'Collections.Generic.Dictionary[string,double]'; foreach ($i in 0..4) { $data[$look.Items[$i]] = $case[$i] }
                $image = [GamePanel]::Preview($data, $look, 1); "$($image.Size)"; $image.Dispose()
            }
            $sizes[0] | Should -Be $sizes[1]
        }
    }
    It 'sin fondo, lo único que se ve son las letras, y son opacas' {
        $data = New-Object 'Collections.Generic.Dictionary[string,double]'; $data['gpu-uso'] = 97
        $look = New-Object PanelLook; $look.Items = , 'gpu-uso'; $look.Back = 0; $image = [GamePanel]::Preview($data, $look, 1)
        try { $image.GetPixel(0, 0).A | Should -Be 0; $solid = 0; foreach ($x in 0..($image.Width - 1)) { foreach ($y in 0..($image.Height - 1)) { $c = $image.GetPixel($x, $y); if ($c.A -eq 255 -and $c.R -gt 240 -and $c.G -gt 240 -and $c.B -gt 240) { $solid++ } } }; $solid | Should -BeGreaterThan 20 } finally { $image.Dispose() }
    }
    It 'cuenta los FPS del último segundo' {
        $now = [DateTime]::UtcNow.ToFileTimeUtc(); $queue = New-Object 'Collections.Generic.Queue[long]'
        for ($i = 60; $i -ge 1; $i--) { $queue.Enqueue($now - [long]($i * 10000000 / 60)) }
        [LiveFrames]::Rate($queue, $now) | Should -BeGreaterThan 55; [LiveFrames]::Rate($queue, $now) | Should -BeLessThan 65
    }
    It 'el ayudante no acepta un nombre cualquiera' { [LiveFrames]::Serve('Local\Otra', $PID) | Should -Be 2 }
}

Describe 'Resultado para compartir' {
    BeforeEach { foreach ($file in [IO.Directory]::GetFiles($dataFolder)) { [IO.File]::Delete($file) } }
    It 'sin nada medido no inventa' { Mock Get-History { @{ Liberado = @() } }; Mock Get-StartupReport { }; Mock Get-FpsTests { }; @(Get-ShareResults).Count | Should -Be 0 }
    It 'junta solo mejoras de verdad' {
        Mock Get-History { @{ Liberado = @(@{ Bytes = 3GB }, @{ Bytes = 1GB }) } }; Mock Get-StartupReport { [pscustomobject]@{ Antes = 60; Ahora = 41 } }; Mock Get-FpsTests { [pscustomobject]@{ Nombre = 'x'; Sin = 100; Con = 101 } }
        $r = @(Get-ShareResults); $r.Count | Should -Be 2; $r[1].Numero | Should -Be '19 s'
    }
    It 'arma la imagen' { $image = [ResultCard]::Render('t', [string[]]@('1', '2'), [string[]]@('a', 'b'), 'p'); try { $image.Width | Should -Be 1200; $image.Height | Should -Be 630 } finally { $image.Dispose() } }
}

Describe 'La app en inglés' {
    BeforeAll {
        . (Join-Path $source 'Traducir.ps1')
        $english = Join-Path $TestDrive 'ingles'; [void][IO.Directory]::CreateDirectory($english); New-EnglishFiles $english
        $table = Read-Translations
    }
    It 'no falta traducir ningún texto' { @(Get-HumanTexts | Where-Object { -not $table.ContainsKey($_.Clave) } | ForEach-Object { "$($_.Archivo): $($_.Clave)" }) -join "`n" | Should -Be '' }
    It 'cada traducción conserva sus datos' {
        $holes = { param($text) @([regex]::Matches($text, '\{\d[^}]*\}') | ForEach-Object Value | Sort-Object -Unique) -join ' ' }
        @($table.Keys | Where-Object { $_ -notmatch '\$\(' -and (& $holes $_) -ne (& $holes $table[$_]) }) -join "`n" | Should -Be ''
    }
    It 'los scripts en inglés tienen las mismas funciones' {
        $names = { param($file) $e = $null; $t = $null; $tree = [Management.Automation.Language.Parser]::ParseFile($file, [ref]$t, [ref]$e); $e.Count | Should -Be 0; @($tree.FindAll({ param($x) $x -is [Management.Automation.Language.FunctionDefinitionAst] }, $true) | ForEach-Object Name) -join ' ' }
        foreach ($name in $scriptNames) { & $names (Join-Path $english "en-$name") | Should -Be (& $names (Join-Path $source $name)) }
    }
    It 'las palabras de C# están en la lista' {
        foreach ($file in 'Ayudantes.cs', 'Diagnostico.cs', 'Herramientas.cs', 'Guardia.cs') { foreach ($m in [regex]::Matches([IO.File]::ReadAllText((Join-Path $source $file)), 'Idioma\.T\("([^"]+)"\)')) { $table.ContainsKey($m.Groups[1].Value) | Should -BeTrue -Because $m.Groups[1].Value } }
    }
    It 'traduce al mostrar y vuelve al español' {
        try { [Idioma]::Load([IO.File]::ReadAllText((Join-Path $english 'en-palabras.txt'))); [Idioma]::English | Should -BeTrue; [Idioma]::T('Limpieza') | Should -Be 'Cleanup'; [Idioma]::T('algo que no está') | Should -Be 'algo que no está' } finally { [Idioma]::Load('') }
        [Idioma]::T('Limpieza') | Should -Be 'Limpieza'
    }
    It 'dentro de una frase, el día también va en inglés' {
        try { [Idioma]::Load([IO.File]::ReadAllText((Join-Path $english 'en-palabras.txt'))); Format-Age (Get-Date) | Should -Be 'today'; Format-Age (Get-Date).AddDays(-1) | Should -Be 'yesterday' } finally { [Idioma]::Load('') }
        Format-Age (Get-Date) | Should -Be 'hoy'
    }
    It 'las novedades de esta versión están en los dos idiomas' {
        $version = [IO.File]::ReadAllText((Join-Path $source 'version.txt')).Trim(); $both = foreach ($file in 'Novedades.txt', 'Idiomas\Novedades-en.txt') { @(Get-ReleaseNotes ([IO.File]::ReadAllText((Join-Path $source $file))) $version)[0].Cambios.Count }
        $both[0] | Should -BeGreaterThan 0; $both[1] | Should -Be $both[0]
    }
    It 'del Release muestra las novedades en su idioma' {
        $body = New-ReleaseBody '9.9.9' @('Uno') 'x/y' @('One')
        ConvertFrom-ReleaseBody $body | Should -Be "Novedades de la 9.9.9`n• Uno"
        try { [Idioma]::Load("a`tb"); ConvertFrom-ReleaseBody $body | Should -Be "What is new in 9.9.9`n• One" } finally { [Idioma]::Load('') }
    }
}
