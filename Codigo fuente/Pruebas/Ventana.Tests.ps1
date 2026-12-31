# La ventana en C# tiene que mostrar lo mismo que la de siempre: cada dato se compara con el que da el motor.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('MainWindow' -as [type])) {
        Add-Type -Path (& (Join-Path $source 'Fuentes.ps1')) -ReferencedAssemblies System.Windows.Forms, System.Drawing
    }
    . (Join-Path $source 'Motor.ps1')
    $place = Join-Path ([IO.Path]::GetTempPath()) ('ventana-' + [guid]::NewGuid().ToString('N')); [void][IO.Directory]::CreateDirectory($place)
    $historyFile = Join-Path $place 'historial.json'; $logFile = Join-Path $place 'registro.log'; $growthFile = Join-Path $place 'crecimiento.json'
    $now = Get-Date; $random = New-Object Random 7
    $samples = foreach ($i in 0..899) { @{ Fecha = $now.AddHours(-2 * (900 - $i)).ToString('o'); Libre = @{ 'C:\' = [long](100GB + $random.Next(-20000, 20000) * 1MB); 'D:\' = [long](300GB - $i * 7MB) } } }
    $freed = foreach ($i in 0..60) { @{ Fecha = $now.AddDays(-6 * $i).ToString('o'); Bytes = [long]($random.Next(-300, 5000) * 1MB); Origen = 'Cachés "á" \ prueba' } }
    Write-Json $historyFile @{ Muestras = @($samples); Liberado = @($freed) }
    $history = New-Object HistoryData ([Data]::Read($historyFile))
}
AfterAll { [IO.Directory]::Delete($place, $true) }

Describe 'Historial en C#' {
    It 'lee los datos igual que el motor' {
        $mine = [Data]::Parse('{ "A": [1, -2.5, true, null, "ñ\u00e1\n\"x\\"], "b": {}, "C": [] }')
        $mine['a'].Count | Should -Be 5; $mine['a'][0] | Should -Be 1; $mine['a'][1] | Should -Be -2.5; $mine['a'][2] | Should -BeTrue; $mine['a'][3] | Should -BeNullOrEmpty; $mine['a'][4] | Should -Be "ñá`n`"x\"
        $mine['B'].Count | Should -Be 0; $mine['c'].Count | Should -Be 0
        foreach ($bad in '{', '{"a":1', '[1,]', '{"a" 1}', '"x', '{} x', 'hola') { { [Data]::Parse($bad) } | Should -Throw }
        [IO.File]::WriteAllText("$place\roto.json", '{"a":'); [Data]::Read("$place\roto.json").Count | Should -Be 0; [Data]::Read("$place\no-esta.json").Count | Should -Be 0
    }
    It 'da el mismo espacio libre de <Dias> días en <Unidad>' -ForEach @(@{ Dias = 30; Unidad = 'C:\' }, @{ Dias = 90; Unidad = 'D:\' }, @{ Dias = 365; Unidad = 'C:\' }, @{ Dias = 30; Unidad = 'Z:\' }) {
        $old = @(Get-FreeSeries $Unidad $Dias); $new = @($history.Series($Unidad, $Dias, 400, (Get-Date)))
        $new.Count | Should -Be $old.Count
        (@($new | ForEach-Object { "$($_.When.Ticks) $($_.Bytes)" }) -join ';') | Should -Be (@($old | ForEach-Object { "$($_.Fecha.Ticks) $($_.Libre)" }) -join ';')
    }
    It 'suma lo mismo por mes' {
        foreach ($count in 6, 12) {
            $old = @(Get-MonthlyFreed $count); $new = @($history.Months($count, (Get-Date)))
            (@($new | ForEach-Object { "$($_.When.ToString('yyyy-MM')) $($_.Name) $($_.Bytes)" }) -join ';') | Should -Be (@($old | ForEach-Object { "$($_.Mes.ToString('yyyy-MM')) $($_.Nombre) $($_.Bytes)" }) -join ';')
        }
    }
    It 'hace el mismo pronóstico y suma lo mismo este mes' {
        $history.ThisMonth((Get-Date)) | Should -Be (Get-FreedThisMonth); $root = $systemRoot; $free = (New-Object IO.DriveInfo($root)).AvailableFreeSpace
        foreach ($perStep in -300MB, 0, 200MB) {
            $lines = foreach ($i in 0..199) { @{ Fecha = $now.AddHours(-2 * (200 - $i)).ToString('o'); Libre = @{ $root = [long](500GB + $i * $perStep) } } }; Write-Json $historyFile @{ Muestras = @($lines); Liberado = @() }
            $old = Get-Forecast $root; $day = 0L; $full = $null; (New-Object HistoryData ([Data]::Read($historyFile))).Forecast($root, $free, (Get-Date), [ref]$day, [ref]$full) | Should -BeTrue
            ([Math]::Abs($day - $old.BytesPorDia) -le 1) | Should -BeTrue; if ($null -eq $old.DiasHastaLleno) { $full | Should -BeNullOrEmpty } else { ([Math]::Abs($full - $old.DiasHastaLleno) -le 1) | Should -BeTrue }
        }
        Write-Json $historyFile @{ Muestras = @($lines[0..4]); Liberado = @() }; Get-Forecast $root | Should -BeNullOrEmpty; $day = 0L; $full = $null; (New-Object HistoryData ([Data]::Read($historyFile))).Forecast($root, $free, (Get-Date), [ref]$day, [ref]$full) | Should -Be $false
        Write-Json $historyFile @{ Muestras = @($samples); Liberado = @($freed) }
    }
    It 'escribe los tamaños y las fechas igual' {
        foreach ($bytes in 0, 1, 1023, 1024, 1536, 104857600, 123456789, 5368709120, 1234567890123, -4096) { [Data]::Size($bytes) | Should -Be (Format-Size $bytes) }
        foreach ($days in 0, 0.4, 1, 1.6, 2.6, 30, 61, 400, 800) { $date = (Get-Date).AddDays(-$days); [Data]::Age($date.ToString('o')) | Should -Be (Format-Age $date) }
    }
    It 'guarda un ajuste sin perder los demás, y el motor lo lee igual' {
        $file = "$place\ajustes.json"; $all = @{ Letra = 'Grande'; Exclusiones = @('C:\Mis "cosas"\ñandú', "dos`nrenglones"); Vacia = @(); Una = @(5); Niveles = @{ temporales = 'Nunca' }; Ventana = @{ Ancho = 1300; X = -8 }; Nada = $null; Numero = 1.5; Largo = 5368709120; TemaOscuro = $false }
        Write-Json $file $all; [Data]::Change($file, 'TemaOscuro', $true) | Should -BeTrue; $read = Read-Json $file @{}
        $read.TemaOscuro | Should -BeTrue; $read.Count | Should -Be $all.Count; $all.TemaOscuro = $true
        foreach ($key in $all.Keys) { (ConvertTo-Json $read[$key] -Compress -Depth 5) | Should -Be (ConvertTo-Json $all[$key] -Compress -Depth 5) }
        [IO.File]::WriteAllText($file, '{"Letra": "Gra'); [Data]::Change($file, 'TemaOscuro', $true) | Should -Be $false; [IO.File]::ReadAllText($file) | Should -Be '{"Letra": "Gra'
        @([IO.Directory]::GetFiles($place, '*.tmp')).Count | Should -Be 0
    }
    It 'elige el mismo tamaño de letra' {
        foreach ($size in 'Pequena', 'Mediana', 'Grande') { foreach ($room in @(640, 520, 700), @(1180, 760, 1040), @(1920, 1040, 1040), @(3840, 2100, 2100)) { [MainWindow]::TextZoom($size, $room[0], $room[1], $room[2]) | Should -Be (Get-TextZoom $size $room[0] $room[1] $room[2]) } }
    }
    It 'lee el registro igual' {
        foreach ($i in 1..30) { Write-CleanupLog 'Caché (Manual)' "Programa $i" ($i * 1MB) "$i archivos | con barra" }
        [IO.File]::AppendAllText($logFile, "un renglón roto`r`n")
        $old = @(Get-CleanupLog 20); $new = @([HistoryData]::Log([Data]::Shared($logFile), 20)); $new.Count | Should -Be $old.Count
        (@($new | ForEach-Object { "$($_.When.Ticks)|$($_.Action)|$($_.Source)|$($_.Bytes)|$($_.Detail)" }) -join ';') | Should -Be (@($old | ForEach-Object { "$($_.Fecha.Ticks)|$($_.Accion)|$($_.Origen)|$($_.Bytes)|$($_.Detalle)" }) -join ';')
    }
    It 'encuentra lo mismo que creció' {
        Write-Json $growthFile @{ Anterior = @{ Fecha = $now.AddDays(-7).ToString('o'); Tamaños = @{ 'C:\A' = 1GB; 'C:\B' = 5GB } }; Actual = @{ Fecha = $now.ToString('o'); Tamaños = @{ 'C:\A' = 3GB; 'C:\B' = 5GB; 'C:\Nueva' = 900MB } } }
        $old = @((Get-Growth).Carpetas); $new = @([HistoryData]::Growth([Data]::Read($growthFile), 200MB, 8))
        (@($new | ForEach-Object { "$($_.Path) $($_.More) $($_.Now) $($_.New)" }) -join ';') | Should -Be (@($old | ForEach-Object { "$($_.Ruta) $($_.Creció) $($_.Tamaño) $($_.Nueva)" }) -join ';')
    }
}

Describe 'Cuarentena en C#' {
    BeforeEach {
        $box = Join-Path $place ([guid]::NewGuid().ToString('N')); $id = '20260101-101010-abcdef'; $slot = "$box\Cuarentena\$id\1"; $home_ = "$box\Casa"; $quarantineFile = "$box\cuarentena.json"; $dataFolder = $box
        [void][IO.Directory]::CreateDirectory("$slot\Carpeta"); [IO.File]::WriteAllText("$slot\Carpeta\a.txt", 'hola'); $other = @{ Id = 'otro'; Nombre = 'Otro "más"'; Bytes = 9; Elementos = @(); Papelera = $false }
        $one = @{ Id = $id; Nombre = 'Carpeta ñ'; Motivo = 'x'; Categoria = 'viejos'; Bytes = 4; Fecha = (Get-Date).ToString('o'); Vence = (Get-Date).AddDays(9).ToString('o'); Papelera = $false; Elementos = @(@{ Original = "$home_\Carpeta"; Guardado = "$slot\Carpeta" }) }
        Write-Json $quarantineFile @($one, $other); $store = New-Object Quarantine $box
    }
    It 'restaura en su lugar y deja los demás' {
        $store.Restore($id); [IO.File]::ReadAllText("$home_\Carpeta\a.txt") | Should -Be 'hola'; [IO.Directory]::Exists("$box\Cuarentena\$id") | Should -Be $false
        $left = @(Get-Quarantine); $left.Count | Should -Be 1; $left[0].Nombre | Should -Be 'Otro "más"'
        $history = Read-Json "$box\historial.json" @{}; @($history.Liberado).Count | Should -Be 1; @($history.Liberado)[0].Bytes | Should -Be -4
        ([IO.File]::ReadAllText("$box\registro-limpieza.log") -match ' \| Restaurado \| Carpeta ñ \| 4 bytes \| ') | Should -BeTrue
    }
    It 'no pisa lo que ya existe' {
        [void][IO.Directory]::CreateDirectory("$home_\Carpeta"); { $store.Restore($id) } | Should -Throw; [IO.File]::Exists("$slot\Carpeta\a.txt") | Should -BeTrue; @(Get-Quarantine).Count | Should -Be 2
    }
    It 'elimina solo lo suyo' {
        $store.Remove($id); [IO.Directory]::Exists("$box\Cuarentena\$id") | Should -Be $false; [IO.Directory]::Exists("$box\Cuarentena") | Should -BeTrue; @(Get-Quarantine).Count | Should -Be 1; $store.Remove('no-existe'); @(Get-Quarantine).Count | Should -Be 1
    }
    It 'nunca borra una carpeta que no es de la cuarentena' {
        foreach ($bad in "$box\Fotos\$id\1\x.txt", "$box\Cuarentena\otra\1\x.txt", "$box\Cuarentena\$id\..\..\Fotos\1\x.txt") {
            $full = [IO.Path]::GetFullPath($bad); [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($full)); [IO.File]::WriteAllText($full, 'mio')
            $one.Elementos = @(@{ Original = 'x'; Guardado = "$slot\Carpeta" }, @{ Original = 'x'; Guardado = $bad }); Write-Json $quarantineFile @($one, $other)
            { $store.Remove($id) } | Should -Throw; [IO.File]::Exists($full) | Should -BeTrue; [IO.File]::Exists("$slot\Carpeta\a.txt") | Should -BeTrue; @(Get-Quarantine).Count | Should -Be 2
        }
    }
    It 'con la lista dañada no toca nada' {
        [IO.File]::WriteAllText($quarantineFile, '[{"Id": "2026'); foreach ($what in 'Restore', 'Remove') { { $store.$what($id) } | Should -Throw }
        [IO.File]::ReadAllText($quarantineFile) | Should -Be '[{"Id": "2026'; [IO.File]::Exists("$slot\Carpeta\a.txt") | Should -BeTrue
    }
    It 'lo del registro que no puede volver sigue en la cuarentena y los archivos vuelven' {
        # Una clave protegida no se toca nunca, aunque la lista la nombre.
        $one.Registro = @(@{ Tipo = 'Clave'; Ruta = 'HKCU\Software\Microsoft'; Archivo = "$box\nada.reg"; Admin = $false }); Write-Json $quarantineFile @($one, $other); { $store.Restore($id) } | Should -Throw
        [IO.File]::Exists("$home_\Carpeta\a.txt") | Should -BeTrue; $left = @(Get-Quarantine | Where-Object Id -eq $id); $left.Count | Should -Be 1; @($left[0].Registro).Count | Should -Be 1; @($left[0].Elementos | Where-Object { $_ }).Count | Should -Be 0
    }
}

Describe 'Limpieza en C#' {
    BeforeEach {
        $box = Join-Path $place ([guid]::NewGuid().ToString('N')); $dataFolder = $box; $settingsFile = "$box\ajustes.json"; $cache = "$box\Prueba\Cache"; [void][IO.Directory]::CreateDirectory("$cache\Viejo"); [void][IO.Directory]::CreateDirectory("$cache\Cuidado")
        foreach ($name in 'Viejo\a.bin', 'Cuidado\b.bin', 'nuevo.bin') { [IO.File]::WriteAllText("$cache\$name", '12345') }; foreach ($name in 'Viejo\a.bin', 'Cuidado\b.bin') { [IO.File]::SetLastWriteTime("$cache\$name", (Get-Date).AddDays(-30)) }
        $recent = @{ Fecha = (Get-Date).ToString('o'); Lista = @() }; Write-Json $settingsFile @{ InstalacionesIA = $recent; Exclusiones = @() }
        $entry = New-Object CacheEntry -Property @{ Id = 'x'; Name = 'Caché ñ'; Category = 'apps'; Age = 7 }; $entry.Paths.Add($cache); $list = New-Object 'Collections.Generic.List[CacheEntry]'; $list.Add($entry); $cleaner = New-Object Cleaner $box
    }
    It 'arma el mismo catálogo que el motor, poco lugar <Low>' -ForEach @(@{ Low = $false }, @{ Low = $true }) {
        $settings = @{ InstalacionesIA = $recent; Exclusiones = @("$localAppData\npm-cache"); Niveles = @{}; UmbralGB = 20 }; Write-Json $settingsFile $settings
        $line = { param($id, $name, $category, $process, $paths, $age, $skip, $key, $idle, $groups) "$id|$name|$category|$process|$((@($paths) | Sort-Object) -join ',')|$age|$((@($skip) | Sort-Object -Unique) -join ',')|$key|$idle|$((@($groups) | Sort-Object) -join ',')" }
        $old = @(Get-CacheCatalog $settings $Low | Where-Object { -not $_.Admin } | ForEach-Object { & $line $_.Id $_.Nombre $_.Categoria $_.Proceso $_.Rutas $_.EdadDias $_.Excluir $_.Clave $_.Reposo $_.Contenedores } | Sort-Object)
        $new = @((New-Object Cleaner $box).Catalog($Low) | ForEach-Object { & $line $_.Id $_.Name $_.Category $_.Process $_.Paths $_.Age $_.Skip $_.Key $_.Idle $_.Groups } | Sort-Object)
        ($new -join "`n") | Should -Be ($old -join "`n")
    }
    It 'borra lo viejo y deja lo nuevo' {
        $done = $cleaner.Clean($list, 'Manual', $null)[0]; $done.Files | Should -Be 2; $done.Bytes | Should -Be 10; [IO.File]::Exists("$cache\nuevo.bin") | Should -BeTrue; [IO.Directory]::Exists($cache) | Should -BeTrue; [IO.File]::Exists("$cache\Viejo\a.bin") | Should -Be $false
        @((Read-Json "$box\historial.json" @{}).Liberado)[0].Bytes | Should -Be 10; ([IO.File]::ReadAllText("$box\registro-limpieza.log") -match ' \| Caché \(Manual\) \| Caché ñ \| 10 bytes \| 2 archivos') | Should -BeTrue
    }
    It 'respeta «Nunca tocar» aunque lo agregues después de analizar' {
        Write-Json $settingsFile @{ InstalacionesIA = $recent; Exclusiones = @("$cache\Cuidado\") }; $cleaner.Clean($list, 'Manual', $null)[0].Files | Should -Be 1; [IO.File]::Exists("$cache\Cuidado\b.bin") | Should -BeTrue
        Write-Json $settingsFile @{ InstalacionesIA = $recent; Exclusiones = @("$box\Prueba") }; $entry.Age = 0; $entry.Paths.Add($cache); $cleaner.Clean($list, 'Manual', $null)[0].Files | Should -Be 0; [IO.File]::Exists("$cache\nuevo.bin") | Should -BeTrue
    }
    It 'con los ajustes dañados no borra nada' {
        [IO.File]::WriteAllText($settingsFile, '{"Exclusiones": ["C:'); { $cleaner.Clean($list, 'Manual', $null) } | Should -Throw; { New-Object Cleaner $box } | Should -Throw; [IO.File]::Exists("$cache\Viejo\a.bin") | Should -BeTrue
    }
    It 'no toca lo que está abierto ni entra por un acceso directo de carpeta' {
        $entry.Process = '^' + [Diagnostics.Process]::GetCurrentProcess().ProcessName + '$'; $done = $cleaner.Clean($list, 'Manual', $null)[0]; $done.Skipped | Should -BeTrue; [IO.File]::Exists("$cache\Viejo\a.bin") | Should -BeTrue
        $entry.Process = $null; & "$env:SystemRoot\System32\cmd.exe" /d /c mklink /J "$box\Enlace" "$box\Prueba" | Out-Null; $entry.Paths.Clear(); $entry.Paths.Add("$box\Enlace\Cache"); $cleaner.Clean($list, 'Manual', $null)[0].Files | Should -Be 0; [IO.File]::Exists("$cache\Viejo\a.bin") | Should -BeTrue; [IO.Directory]::Delete("$box\Enlace")
    }
    It 'de a una limpieza por vez' {
        $ready = Join-Path $box 'listo'; $other = [powershell]::Create().AddScript({ param($ready) $made = $false; $turn = New-Object Threading.Mutex($false, 'Local\LimpiadorIA.Limpieza', [ref]$made); [void]$turn.WaitOne(5000); [IO.File]::WriteAllText($ready, ''); Start-Sleep -Seconds 2; $turn.ReleaseMutex(); $turn.Dispose() }).AddArgument($ready)
        $run = $other.BeginInvoke(); while (-not [IO.File]::Exists($ready)) { Start-Sleep -Milliseconds 50 }; { $cleaner.Clean($list, 'Manual', $null) } | Should -Throw; [IO.File]::Exists("$cache\Viejo\a.bin") | Should -BeTrue; $other.EndInvoke($run); $other.Dispose()
    }
}

Describe 'Sugerencias en C#' {
    BeforeEach {
        $box = Join-Path $place ([guid]::NewGuid().ToString('N')); $dataFolder = $box; $settingsFile = "$box\ajustes.json"; $quarantineFile = "$box\cuarentena.json"; $learningFile = "$box\aprendizaje.json"; $aiFolder = "$box\ia"; $aiModelFile = "$aiFolder\modelo.json"; $look = "$box\Vigilada"
        [void][IO.Directory]::CreateDirectory("$look\paquete"); [void][IO.Directory]::CreateDirectory("$look\Cuidado")
        $make = { param($name, [long]$size, $days, $seed) $data = New-Object byte[] $size; (New-Object Random $seed).NextBytes($data); [IO.File]::WriteAllBytes("$look\$name", $data); $when = (Get-Date).AddDays(-$days); [IO.File]::SetCreationTime("$look\$name", $when); [IO.File]::SetLastWriteTime("$look\$name", $when); [IO.File]::SetLastAccessTime("$look\$name", $when) }
        & $make 'foto.jpg' 2MB 60 1; & $make 'foto - copia.jpg' 2MB 21 1; & $make 'otra.jpg' 2MB 40 2; & $make 'paquete.zip' 11MB 80 3; & $make 'paquete\dentro.bin' 11MB 80 4; & $make 'Cuidado\foto.jpg' 2MB 30 1
        $off = @{}; foreach ($one in 'modelos', 'modelos-dup', 'modelos-comfy', 'entornos', 'proyectos', 'capturas', 'emuladores', 'instaladores', 'restos') { $off[$one] = 'Nunca' }
        $settings = @{ InstalacionesIA = @{ Fecha = (Get-Date).ToString('o'); Lista = @() }; Exclusiones = @("$look\Cuidado"); CarpetasVigiladas = @($look); Niveles = $off; DiasSinUso = 30; DiasCuarentena = 9 }; Write-Json $settingsFile $settings
        $line = { param($a, $b, $c, $d, $e, $f, $g) "$a|$b|$c|$d|$e|$f|$g" }
        $mine = { @((New-Object Suggester $box).Find($null) | ForEach-Object { & $line $_.Id $_.Category $_.Bytes $_.Days $_.Score $_.Confidence $_.Reason } | Sort-Object) -join "`n" }
        $theirs = { @(Get-Suggestions (Get-Settings) $null | ForEach-Object { & $line $_.Id $_.Categoria $_.Bytes $_.Dias $_.Puntaje $_.Confianza $_.Motivo } | Sort-Object) -join "`n" }
        $copy = @((New-Object Suggester $box).Find($null) | Where-Object { $_.Category -eq 'duplicados' })
    }
    It 'sugiere lo mismo que el motor y respeta «Nunca tocar»' { $copy.Count | Should -Be 1; $copy[0].Paths[0] | Should -Be "$look\foto - copia.jpg"; (& $mine) | Should -Be (& $theirs) }
    It 'aprende igual que el motor' {
        [void][IO.Directory]::CreateDirectory($aiFolder); Write-Json $aiModelFile @{ Pesos = @{}; Ejemplos = 0 }
        $old = @(Get-Suggestions (Get-Settings) $null); $new = New-Object 'Collections.Generic.List[Suggestion]'; foreach ($one in $old) { $new.Add(@((New-Object Suggester $box).Find($null) | Where-Object { $_.Id -eq $one.Id })[0]) }
        foreach ($i in 1..5) { Register-Decision $old $true }; Register-Decision @($old[0]) $false; $a = Read-Json $aiModelFile @{}; $said = [string](& $theirs); $learnt = Read-Json $learningFile @{}
        Remove-Item -LiteralPath $learningFile; Write-Json $aiModelFile @{ Pesos = @{}; Ejemplos = 0 }; foreach ($i in 1..5) { [Suggester]::Decide($box, $new, $true) }; $one = New-Object 'Collections.Generic.List[Suggestion]'; $one.Add($new[0]); [Suggester]::Decide($box, $one, $false); $b = Read-Json $aiModelFile @{}
        [int]$b.Ejemplos | Should -Be ([int]$a.Ejemplos); foreach ($key in $a.Pesos.Keys) { [Math]::Round([double]$b.Pesos[$key], 4) | Should -Be ([Math]::Round([double]$a.Pesos[$key], 4)) }; (& $mine) | Should -Be $said; ($said -match 'la IA estima') | Should -BeTrue
        [int](Read-Json $learningFile @{}).Aceptaciones['duplicados'] | Should -Be ([int]$learnt.Aceptaciones['duplicados'])
    }
    It 'mueve a la cuarentena y se puede restaurar desde el motor' {
        (New-Object Suggester $box).Apply($copy[0], 'Manual') | Should -Be 2MB; [IO.File]::Exists("$look\foto - copia.jpg") | Should -Be $false; [IO.File]::Exists("$look\foto.jpg") | Should -BeTrue
        $item = @(Get-Quarantine)[0]; $item.Nombre | Should -Be 'foto - copia.jpg'; [Math]::Round(([DateTime]::Parse($item.Vence) - (Get-Date)).TotalDays) | Should -Be 9; (New-Object Quarantine $box).Restore($item.Id); [IO.File]::Exists("$look\foto - copia.jpg") | Should -BeTrue; @(Get-Quarantine).Count | Should -Be 0
    }
    It 'no mueve nada si cambió, si falta el original o si está en «Nunca tocar»' {
        $by = New-Object Suggester $box; & $make 'foto - copia.jpg' 2MB 40 9; { $by.Apply($copy[0], 'Manual') } | Should -Throw; & $make 'foto - copia.jpg' 2MB 40 1; [IO.File]::Move("$look\foto.jpg", "$look\f.jpg"); { $by.Apply($copy[0], 'Manual') } | Should -Throw; [IO.File]::Move("$look\f.jpg", "$look\foto.jpg")
        $settings.Exclusiones = @($look); Write-Json $settingsFile $settings; { $by.Apply($copy[0], 'Manual') } | Should -Throw; [IO.File]::Exists("$look\foto - copia.jpg") | Should -BeTrue; [IO.File]::Exists($quarantineFile) | Should -Be $false
    }
    It 'si no puede anotarlo en la lista, lo devuelve a su lugar' {
        [IO.File]::WriteAllText($quarantineFile, '[{"Id": '); { (New-Object Suggester $box).Apply($copy[0], 'Manual') } | Should -Throw; [IO.File]::Exists("$look\foto - copia.jpg") | Should -BeTrue; [IO.File]::ReadAllText($quarantineFile) | Should -Be '[{"Id": '
    }
    It 'si una parte está en uso, devuelve las que ya movió' {
        $two = New-Object Suggestion -Property @{ Id = 'x'; Category = 'grandes'; Name = 'Dos'; Reason = 'prueba'; Paths = [string[]]@("$look\otra.jpg", "$look\paquete.zip") }; $held = [IO.File]::Open("$look\paquete.zip", 'Open', 'Read', 'None')
        try { { (New-Object Suggester $box).Apply($two, 'Manual') } | Should -Throw } finally { $held.Dispose() }; [IO.File]::Exists("$look\otra.jpg") | Should -BeTrue; [IO.File]::Exists("$look\paquete.zip") | Should -BeTrue
    }
    It 'unifica un modelo repetido sin perder ninguna de las dos rutas' {
        $twin = New-Object Suggestion -Property @{ Id = 'y'; Category = 'modelos-dup'; Name = 'Modelo'; Reason = 'prueba'; Paths = [string[]]@("$look\foto - copia.jpg"); Original = "$look\foto.jpg"; Unify = $true }
        (New-Object Suggester $box).Apply($twin, 'Manual') | Should -Be 2MB; [FileTools]::SameFile("$look\foto.jpg", "$look\foto - copia.jpg") | Should -BeTrue; [IO.File]::Exists($quarantineFile) | Should -Be $false
    }
}
