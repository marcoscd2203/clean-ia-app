# Los procesos y el análisis de la PC en C# contra los del motor (Pester 5, Windows PowerShell 5.1).
# Nunca apagan ni cierran nada de verdad: lo que escribe se reemplaza por una lista en memoria.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) { Add-Type -Path (& (Join-Path $source 'Fuentes.ps1')) -ReferencedAssemblies System.Windows.Forms, System.Drawing }
    . (Join-Path $source 'Motor.ps1'); . (Join-Path $source 'Aplicaciones.ps1'); . (Join-Path $source 'Diagnostico.ps1'); . (Join-Path $source 'Optimizar.ps1')
    $dataFolder = Join-Path $TestDrive 'datos'; [void][IO.Directory]::CreateDirectory($dataFolder)
    $logFile = Join-Path $dataFolder 'registro.log'; $settingsFile = Join-Path $dataFolder 'ajustes.json'; $tweaksFile = Join-Path $dataFolder 'optimizar.json'; $optimizerFile = Join-Path $dataFolder 'optimizador.json'; $loadFile = Join-Path $dataFolder 'carga.json'; $offFile = Join-Path $dataFolder 'apagados.json'
    $learningFile = Join-Path $dataFolder 'aprendizaje.json'; $aiFolder = Join-Path $dataFolder 'ia'; $aiModelFile = Join-Path $aiFolder 'modelo.json'
    function Clear-Data { foreach ($file in [IO.Directory]::GetFiles($dataFolder)) { [IO.File]::Delete($file) }; if ([IO.Directory]::Exists($aiFolder)) { [IO.Directory]::Delete($aiFolder, $true) } }
    function New-AI { [void][IO.Directory]::CreateDirectory($aiFolder); [IO.File]::WriteAllText($aiModelFile, '{"Pesos":{},"Ejemplos":0}') }
    function New-Live([string]$name, [double]$cpu, [double]$disk = 0, [bool]$mine = $true) { $one = New-Object LiveProgram; $one.Name = $name; $one.Title = "Programa $name"; $one.File = "C:\Ejemplo\$name.exe"; $one.Cpu = $cpu; $one.Disk = $disk; $one.Mine = $mine; $one }
    function Get-Table($text) { [Data]::Parse($text) }
    $apps = New-Object 'Collections.Generic.List[AppInfo]'
}

Describe 'Qué se frena y qué no' {
    It 'las reglas son las del motor' {
        foreach ($pair in @('NotGames', $notGames), @('GameFriends', $gameFriends), @('GameShells', $gameShells), @('Helpers', $windowsHelpers), @('SleepKeep', $sleepKeep), @('YieldNever', $yieldNever), @('Tellers', $tellers), @('Holders', $holders), @('ModelPrograms', $modelPrograms), @('ModelStop', $modelStop)) { "(?i)$([Programs].GetField($pair[0]).GetValue($null))" -replace '^\(\?i\)', '' | Should -Be ($pair[1] -replace '^\(\?i\)', '') -Because $pair[0] }
        foreach ($path in 'C:\Windows\explorer.exe', 'C:\Windows\SystemApps\x\SearchHost.exe', 'C:\Juegos\a\discord.exe', 'C:\Juegos\a\otro.exe', 'D:\b\otro.exe', 'C:\Program Files\Windows Defender\x.exe', '', 'raro') { $name = [IO.Path]::GetFileNameWithoutExtension($path); [Programs]::CanQuiet($name, $path, 'C:\Juegos\a\') | Should -Be (Test-CanQuiet $name $path 'C:\Juegos\a\') -Because $path }
    }
    It 'un programa de IA entero queda afuera, con la ventana que lo abrió' {
        $rows = @(@(9000001, 0, 'explorer', 0), @(9000010, 9000001, 'MiEstudio', 5MB), @(9000011, 9000010, 'python', 3GB), @(9000012, 9000010, 'ayudante', 5MB), @(9000013, 9000010, 'conhost', 1MB), @(9000020, 9000001, 'python', 20MB))
        $old = @($rows | ForEach-Object { [pscustomobject]@{ Id = $_[0]; Padre = $_[1]; Nombre = $_[2]; Bytes = [long]$_[3] } }); $new = New-Object 'Collections.Generic.List[Programs+Running]'
        foreach ($row in $rows) { $one = New-Object Programs+Running; $one.Id, $one.Parent, $one.Name, $one.Bytes = $row; $new.Add($one) }
        @([Programs]::ModelFamily($new) | Sort-Object) | Should -Be @(Get-ModelFamily $old | Sort-Object)
        $use = New-Object 'Collections.Generic.Dictionary[int,long]'; $use[9000011] = 2GB; $use[9000020] = 10MB; $model = [Programs]::ModelApp($new, $use); "$($model.Name) $($model.Bytes)" | Should -Be "MiEstudio $(2GB)"
        [Programs]::ModelWarning($model) | Should -Be (Format-ModelWarning @{ Nombre = 'MiEstudio'; Bytes = 2GB }); [Programs]::HogName('python', 'D:\IA\ComfyUI\venv\Scripts\python.exe') | Should -Be (Get-VideoHogName 'python' 'D:\IA\ComfyUI\venv\Scripts\python.exe')
    }
}

Describe 'Dormir lo que no se usa' {
    BeforeEach { Clear-Data }
    It 'decide y aprende igual que el motor' {
        $names = 'chrome', 'Actualizador-update', 'searchhost', 'olk', 'greenshot', 'zorzal'
        foreach ($ai in $false, $true) {
            if ($ai) { New-AI; foreach ($i in 1..6) { $notes = @('descanso|zorzal|C:\Program Files\Z\zorzal.exe', 'uso|chrome|C:\x\chrome.exe', 'descanso|olk|C:\Users\x\AppData\Local\olk.exe'); Register-SleepNotes $notes 1 }; $mine = Get-Content $aiModelFile -Raw; New-AI; foreach ($i in 1..6) { [SleepAI]::Learn($dataFolder, $notes, 1) }
                $a = (Get-Table $mine)['Dormir']; $b = (Get-Table (Get-Content $aiModelFile -Raw))['Dormir']; $b['Ejemplos'] | Should -Be $a['Ejemplos']; foreach ($part in 'Pesos', 'Veces') { foreach ($key in $a[$part].Keys) { $b[$part][$key] | Should -Be $a[$part][$key] -Because $key } } }
            foreach ($name in $names) { $old = Get-SleepDecision $name "C:\Program Files\Z\$name.exe" (Get-SleepModel) (Get-Settings) 1; $new = [SleepAI]::Decide($name, "C:\Program Files\Z\$name.exe", [LocalAI]::Read($dataFolder, 'Dormir'), @{ }, 1); "$($new.Sleep) $($new.Score) $($new.Why)" | Should -Be "$($old.Dormir) $($old.Puntaje) $($old.Motivo)" -Because $name }
        }
        [SleepAI]::Decide('zorzal', 'x', $null, @{ DormirNo = @('Zorzal') }, 1).Why | Should -Be 'Lo elegiste vos'
    }
    It 'dice de cada programa abierto lo mismo que el motor' {
        $live = [ProcessBoard]::Measure(300, $false); $new = [SleepAI]::Report($dataFolder, $live); $old = @{}; foreach ($row in Get-ProcessReport 1) { $old[$row.Proceso] = $row }; $same = 0
        foreach ($row in $new) { if ($old[$row.Name]) { $row.State | Should -Be $old[$row.Name].Estado -Because $row.Name; $same++ } }; $same | Should -BeGreaterThan 20; [SleepAI]::Total($new).WindowsBytes | Should -BeGreaterThan 50MB
    }
}

Describe 'Qué carga la PC' {
    BeforeEach { Clear-Data }
    It 'el registro de carga, el informe y lo que propone limitar son los del motor' {
        $now = [DateTime]'2026-11-20T12:00:00'; $diary = @{ Dias = @{} }; $mine = New-Object LoadDiary (Get-Table '{}'); $programs = [LiveProgram[]]@((New-Live 'zorzal' 6.3), (New-Live 'limitado' 5), (New-Live 'adelante' 50), (New-Live 'servicio' 3 0 $false), (New-Live 'copia' 0 5MB), (New-Live 'discord' 9), (New-Live 'quieto' 0.4))
        foreach ($day in 27..0) { foreach ($i in 1..25) { $when = $now.AddDays(-$day); $idle = [bool]($i % 2) -or $day -lt 3; Add-LoadSample $diary $programs $idle 'adelante' $when 60 4; $mine.Add($programs, $idle, 'adelante', $when, 60, 4) } }
        Add-WeekReleased $diary 300MB $now; $mine.Released(300MB, $now); Write-Json $loadFile $diary; $file = Join-Path $TestDrive 'nuevo'; [void][IO.Directory]::CreateDirectory($file); $mine.Save($file)
        $a = Get-Table (Get-Content $loadFile -Raw -Encoding UTF8); $b = Get-Table (Get-Content (Join-Path $file 'carga.json') -Raw -Encoding UTF8)
        foreach ($part in 'Dias', 'Semana') { @($b[$part].Keys | Sort-Object) | Should -Be @($a[$part].Keys | Sort-Object); foreach ($key in $a[$part].Keys) { foreach ($name in $a[$part][$key]['Programas'].Keys) { foreach ($field in $a[$part][$key]['Programas'][$name].Keys) { $b[$part][$key]['Programas'][$name][$field] | Should -Be $a[$part][$key]['Programas'][$name][$field] -Because "$key $name $field" } } } }
        $settings = @{ Limitados = @(@{ Ruta = 'C:\Ejemplo\limitado.exe' }); DormirFondo = $true; OptimizarSolo = $true; DormirNo = @() }
        $old = Get-WeekReport $diary $settings $now; $new = $mine.Report($settings, $now, @(), $null); [LoadDiary]::Say($new) | Should -Be (Format-WeekReport $old); $new.Compares | Should -BeTrue
        @($new.Programs | Sort-Object Name | ForEach-Object { "$($_.Name)|$($_.Title)|$($_.Weight)|$($_.Present)|$($_.Days)|$($_.Action)" }) | Should -Be @($old.Programas | Sort-Object Proceso | ForEach-Object { "$($_.Proceso)|$($_.Nombre)|$($_.Peso)|$($_.Presente)|$($_.Dias)|$($_.Hago)" })
        $text = { param($r) "$($r[0]) $($r[1]) $($r[2]) $($r[3]) $($r[4])" }
        @($mine.Chronic() | Sort-Object Name | ForEach-Object { & $text @($_.Name, $_.Days, $_.Cpu, $_.Disk, $_.When) }) | Should -Be @(Get-ChronicLoad $diary | Sort-Object Proceso | ForEach-Object { & $text @($_.Proceso, $_.Dias, $_.Cpu, $_.Disco, $_.Cuando) })
        @($mine.ToLimit($settings, @('copia')) | ForEach-Object { $_.Name }) | Should -Be 'zorzal'
        [LoadDiary]::Say((New-Object LoadDiary (Get-Table '{}')).Report($settings, $now, @(), $null)) | Should -Match 'Todavía no medí'
    }
    It 'lo que se cerró queda anotado, y a la segunda vez en el día no se insiste' {
        $by = New-Object Memory_ $dataFolder; $now = [DateTime]'2026-11-20'; $again = $null
        foreach ($i in 1..2) { $done = $by.Closed(@('zorzal|C:\Ejemplo\zorzal.exe|1000000|9'), $now, [ref]$again) }; $done[0].Days | Should -Be 9; $by.NeverClose($now) | Should -Be 'zorzal'; $by.NeverClose($now.AddDays(1)).Count | Should -Be 0; @(Get-NeverClose $now) | Should -Be 'zorzal'
        [void]$by.Closed(@('zorzal|C:\Ejemplo\zorzal.exe|1000000|9'), $now.AddDays(1), [ref]$again); $again.Count | Should -Be 0; [void]$by.Closed(@('zorzal|C:\Ejemplo\zorzal.exe|1000000|9'), $now.AddDays(2), [ref]$again); $again | Should -Be 'C:\Ejemplo\zorzal.exe'; [void]$by.Closed(@('zorzal|C:\Ejemplo\zorzal.exe|1000000|9'), $now.AddDays(3), [ref]$again); $again.Count | Should -Be 0
    }
}

Describe 'Quitar procesos que no se usan' {
    BeforeEach {
        Clear-Data; $script:calls = New-Object Collections.Generic.List[string]; $script:deny = $false; $script:mine = $false
        function New-Piece([string]$type, [string]$name, [string]$file, [bool]$admin = $true, [bool]$on = $true) { $one = New-Object Launcher_; $one.Kind = $type; $one.Path = $(if ($type -eq 'Tarea') { '\' } elseif ($type -eq 'Registro') { 'HKCU\x' } else { '' }); $one.Value = $name; $one.Name = $name; $one.Program = $file; $one.Admin = $admin; $one.On = $on; $one.Running = $true; $one.Before = 'auto'; $one }
        function New-List($some) { $list = New-Object 'Collections.Generic.List[Launcher_]'; foreach ($one in $some) { $list.Add($one) }; , $list }
        $pieces = @(New-Piece 'Servicio' 'ToolSvc 1.2.3' 'C:\Prueba\Tool\svc.exe'; New-Piece 'Tarea' 'Tool diaria' 'C:\Prueba\Tool\tool.exe'; New-Piece 'Registro' 'Tool' 'C:\Prueba\Tool\tool.exe' $false)
        $by = New-Object Launchers $dataFolder
        $by.Writer = [Func[Collections.Generic.List[Launcher_], bool, string, Collections.Generic.Dictionary[string, string]]] { param($some, $on, $point) $errors = New-Object 'Collections.Generic.Dictionary[string,string]'; foreach ($one in $some) { if ($one.Admin -and $script:deny) { $errors[$one.Id] = 'hacía falta el permiso de Windows' } else { $calls.Add("$($one.Kind) $($one.Value) $on $($one.Before)") } }; , $errors }
        $by.Stopper = [Func[Collections.Generic.List[string], Collections.Generic.List[string]]] { param($files) , (New-Object 'Collections.Generic.List[string]') }; $by.Chosen = [Func[Launcher_, bool]] { param($one) $script:mine }
    }
    It 'encuentra lo mismo que el motor en esta PC, y lo junta igual' {
        $old = @(Get-Launchers @()); $new = $by.Find($apps)
        $line = { param($r) $r -join '|' }
        @($new | ForEach-Object { & $line @($_.Kind, $_.Path, $_.Value, $_.Name, $_.Program, $_.Admin, $_.Windows, $_.Spare, $_.On, $_.Before) } | Sort-Object) -join "`n" | Should -Be (@($old | ForEach-Object { & $line @($_.Tipo, $_.Ruta, $_.Valor, $_.Nombre, $_.Programa, $_.Admin, $_.Windows, $_.Sobra, $_.Encendido, $_.Antes) } | Sort-Object) -join "`n")
        $rows = @($by.Removable_($apps, $new) | ForEach-Object { & $line @($_.Id, $_.Name, $_.How, $_.Group, $_.Cost, $_.Admin, $_.Icon, $_.Pieces.Count) } | Sort-Object); $rows -join "`n" | Should -Be (@(Get-RemovablePrograms @() $old | ForEach-Object { & $line @($_.Id, $_.Nombre, $_.Como, $_.Grupo, $_.Costo, $_.Admin, $_.Icono, @($_.Piezas).Count) } | Sort-Object) -join "`n")
    }
    It 'los servicios de Windows y sus motivos son los del motor' { @([Launchers]::OfWindows | ForEach-Object { $_ -join '|' }) | Should -Be @($offWindows.Keys | ForEach-Object { "$_|$($offWindows[$_][0])|$($offWindows[$_][1])" }); [Launchers]::Protected | Should -Be ($offProtected -replace '^\(\?i\)', '') }
    It 'no deja tocar lo esencial, como el motor: <Tipo> <Valor>' -ForEach @(@{ Tipo = 'Servicio'; Ruta = ''; Valor = 'WinDefend' }, @{ Tipo = 'Servicio'; Ruta = ''; Valor = 'RpcSs' }, @{ Tipo = 'Servicio'; Ruta = ''; Valor = 'Audiosrv' }, @{ Tipo = 'Servicio'; Ruta = ''; Valor = 'wuauserv' }, @{ Tipo = 'Servicio'; Ruta = ''; Valor = 'Tcpip' }, @{ Tipo = 'Servicio'; Ruta = ''; Valor = 'x" & calc' }, @{ Tipo = 'Servicio'; Ruta = ''; Valor = 'NoExisteEste' }, @{ Tipo = 'Tarea'; Ruta = '\Microsoft\Windows\Defrag\'; Valor = 'ScheduledDefrag' }, @{ Tipo = 'Tarea'; Ruta = '\'; Valor = '*' }) {
        $piece = New-Piece $Tipo $Valor ''; $piece.Path = $Ruta; $old = try { Set-Launcher @{ Tipo = $Tipo; Ruta = $Ruta; Valor = $Valor; Encender = $false; Probar = $true } 'x'; '' } catch { $_.Exception.Message }; $new = try { [Launchers]::Set($piece, $false, $true); '' } catch { $_.Exception.InnerException.Message }; $new | Should -Not -BeNullOrEmpty; $new | Should -Be $old
    }
    It 'junta en una fila lo que levanta al mismo programa y saltea lo protegido' { $rows = $by.Removable_($apps, (New-List ($pieces + (New-Piece 'Servicio' 'NVIDIA cosa' 'C:\Prueba\NVIDIA\a.exe') + (New-Piece 'Tarea' 'Apagada' 'C:\Prueba\Otra\b.exe' $true $false)))); $rows.Count | Should -Be 1; $rows[0].How | Should -Be 'Servicio, Tarea, Arranque'; $rows[0].Pieces.Count | Should -Be 3 }
    It 'apaga, lo anota como el motor y lo deja como estaba' {
        $rows = $by.Removable_($apps, (New-List $pieces)); $by.TurnOff($rows, $null)[0].Ok | Should -BeTrue; @(@(Get-OffPrograms)[0].Piezas).Count | Should -Be 3; $calls.Clear(); $ids = [string[]]@($rows[0].Id); $by.TurnOn($ids, $null)[0].Ok | Should -BeTrue; $calls | Should -Contain 'Servicio ToolSvc 1.2.3 True auto'; $by.Off().Count | Should -Be 0
    }
    It 'sin permiso no anota lo que no se apagó' { $script:deny = $true; $result = $by.TurnOff($by.Removable_($apps, (New-List $pieces)), $null)[0]; $result.Why | Should -Be 'hacía falta el permiso de Windows'; $by.Off()[0].Pieces.Count | Should -Be 1 }
    It 'si vuelve solo lo apaga de nuevo, sin pedir permiso y avisando una vez por día' {
        [void]$by.TurnOff($by.Removable_($apps, (New-List $pieces)), $null); $calls.Clear(); $by.Watch((New-List @($pieces[2]))).Again.Count | Should -Be 1; $calls | Should -Contain 'Registro Tool False auto'; $calls.Clear(); $new = New-List @(New-Piece 'Servicio' 'ToolSvc 1.3.0' 'C:\Prueba\Tool\svc.exe'); $by.Watch($new).Waiting.Count | Should -Be 1; $by.Watch($new).Waiting.Count | Should -Be 0; $calls.Count | Should -Be 0
    }
    It 'si lo encendés en el Administrador de tareas, se respeta' { [void]$by.TurnOff($by.Removable_($apps, (New-List $pieces)), $null); $script:mine = $true; $calls.Clear(); [void]$by.Watch((New-List @($pieces[2]))); $script:mine = $false; [void]$by.Watch((New-List @($pieces[2]))); $calls.Count | Should -Be 0; $by.Off()[0].Pieces.Count | Should -Be 2 }
}

Describe 'Frenos ocultos' {
    BeforeAll {
        function Compare-Limits($facts) {
            $f = New-Object LimitFacts; $f.Portable = [bool]$facts.Portatil; $f.Slots = [int]$facts.Ranuras; $f.Threads = [int]$facts.Hilos; $f.Options = [string]$facts.Opciones; $f.Visible = [long]$facts.Visible; $f.Overlay = [long]$facts.Superpuesta
            foreach ($m in $facts.Modulos) { $one = New-Object MemoryModule; $one.Bytes = $m.Bytes; $one.Type = $m.Tipo; $one.Rated = $m.Nominal; $one.Now = $m.Ahora; $one.Part = $m.Pieza; $one.Place = $m.Lugar; $f.Modules.Add($one) }
            $f.Screens = [ScreenRates+Rate[]]@(foreach ($s in $facts.Pantallas) { $one = New-Object ScreenRates+Rate; $one.Now = $s.Now; $one.Max = $s.Max; $one }); foreach ($d in $facts.Discos) { $one = New-Object DriveState; $one.Letter = $d.Letra; $one.Advice = $d.Consejo; $f.Drives.Add($one) }
            if ($facts.Placa) { $c = New-Object CardFacts; $c.Name = $facts.Placa.Nombre; $c.Memory = $facts.Placa.Memoria; $c.Window = [long]$facts.Placa.Ventana; $c.Uefi = [bool]$facts.Placa.Uefi; $c.Lanes = [int]$facts.Placa.Lineas; $c.MostLanes = [int]$facts.Placa.LineasMax; $f.Card = $c }
            $new = @($f.Check() | ForEach-Object { "$($_.Id)|$($_.Name)|$(if ($_.Bad) { 'Mirar' } else { 'Bien' })|$($_.What)|$($_.Fix)" }) -join "`n"; $new | Should -Be (@(Get-HiddenLimits $facts | ForEach-Object { "$($_.Id)|$($_.Nombre)|$($_.Estado)|$($_.Que)|$($_.Arreglo)" }) -join "`n"); $new
        }
        function New-LimitFacts { @{ Modulos = @(@{ Bytes = 8GB; Tipo = 26; Nominal = 3200; Ahora = 3200; Pieza = 'X'; Lugar = 'P0 CHANNEL A DIMM 1' }, @{ Bytes = 8GB; Tipo = 26; Nominal = 3200; Ahora = 3200; Pieza = 'X'; Lugar = 'P0 CHANNEL B DIMM 1' }); Ranuras = 4; Portatil = $false; Hilos = 12; Opciones = ' NOEXECUTE=OPTIN'; Visible = [long](15.9GB); Pantallas = @(@{ Now = 144; Max = 144 }) } }
    }
    It 'mira lo mismo que el motor: <Caso>' -ForEach @(
        @{ Caso = 'bien armada'; Con = {} }, @{ Caso = 'sin XMP'; Con = { foreach ($m in $f.Modulos) { $m.Ahora = 1066; $m.Nominal = 2133; $m.Pieza = 'EJ-3200C16D' } } }, @{ Caso = 'un canal'; Con = { $f.Modulos[1].Lugar = 'P0 CHANNEL A DIMM 2' } }, @{ Caso = 'un módulo'; Con = { $f.Modulos = @($f.Modulos[0]); $f.Visible = [long](7.9GB) } }
        @{ Caso = 'portátil'; Con = { $f.Portatil = $true } }, @{ Caso = 'núcleos, memoria y monitores'; Con = { $f.Opciones = ' NUMPROC=4'; $f.Visible = 4GB; $f.Pantallas = @(@{ Now = 60; Max = 144 }, @{ Now = 60; Max = 60 }) } }, @{ Caso = 'superposición y discos'; Con = { $f.Superpuesta = 310MB; $f.Discos = @(@{ Letra = 'D'; Consejo = 'Conviene' }, @{ Letra = 'C'; Consejo = 'Bien' }) } }
        @{ Caso = 'placa mal'; Con = { $f.Placa = @{ Nombre = 'NVIDIA GeForce RTX 3060'; Memoria = 12GB; Ventana = 256MB; Uefi = $true; Lineas = 4; LineasMax = 16 } } }, @{ Caso = 'placa bien'; Con = { $f.Placa = @{ Nombre = 'AMD Radeon RX 6700 XT'; Memoria = 12GB; Ventana = 12GB; Uefi = $true; Lineas = 16; LineasMax = 16 } } }, @{ Caso = 'placa vieja'; Con = { $f.Placa = @{ Nombre = 'NVIDIA GeForce GTX 1060'; Memoria = 6GB; Ventana = 256MB; Uefi = $true } } }
        @{ Caso = 'sin datos'; Con = { $f.Modulos = @(); $f.Hilos = 0; $f.Visible = 0; $f.Pantallas = @() } }
    ) { $f = New-LimitFacts; . $Con; [void](Compare-Limits $f) }
    It 'esta PC da lo mismo que con el motor' {
        $pc = Get-PcProfile; $old = @(Get-HiddenLimits (Get-LimitFacts $pc.Discos) | ForEach-Object { "$($_.Id)|$($_.Nombre)|$($_.Estado)|$($_.Que -replace '[\d,.]+ (MB|GB) de memoria', '')" }); @([LimitFacts]::Read([PcProfile]::Read().Drives).Check() | ForEach-Object { "$($_.Id)|$($_.Name)|$(if ($_.Bad) { 'Mirar' } else { 'Bien' })|$($_.What -replace '[\d,.]+ (MB|GB) de memoria', '')" }) | Should -Be $old
        $id = [CardFacts]::Read().Id; $starts = @(Get-CimInstance Win32_PnPAllocatedResource | Where-Object { $_.Dependent.DeviceID -eq $id } | ForEach-Object { $_.Antecedent.StartingAddress } | Where-Object { $null -ne $_ })
        [CardFacts]::WindowOf($id) | Should -Be ([long](@(Get-CimInstance Win32_DeviceMemoryAddress | Where-Object { $_.StartingAddress -in $starts } | ForEach-Object { [long]($_.EndingAddress - $_.StartingAddress + 1) }) | Measure-Object -Maximum).Maximum)
    }
    It 'avisa de Resizable BAR cada dos semanas, y una vez al quedar activado' {
        $now = [DateTime]'2026-11-20'; $bar = { param($bad) $list = New-Object 'Collections.Generic.List[HiddenLimit]'; $one = New-Object HiddenLimit; $one.Id = 'rebar'; $one.Bad = $bad; $list.Add($one); , $list }
        [LimitFacts]::BarNotice((& $bar $true), $null, $now)[0] | Should -Match 'activá Resizable'; [LimitFacts]::BarNotice((& $bar $true), $now.AddDays(-13).ToString('o'), $now) | Should -BeNullOrEmpty; [LimitFacts]::BarNotice((& $bar $true), $now.AddDays(-15).ToString('o'), $now) | Should -Not -BeNullOrEmpty; [LimitFacts]::BarNotice((& $bar $false), $null, $now) | Should -BeNullOrEmpty; [LimitFacts]::BarNotice((& $bar $false), '2026-11-01', $now)[2] | Should -Be 'listo'
    }
}

Describe 'Análisis del sistema' {
    BeforeAll {
        function New-Both($change = @{}) {
            $old = @{ Pc = @{}; Windows = 'Windows 11 25H2'; Insider = $false; Ram = 8GB; RamLibre = 1GB; Nucleos = 4; Procesador = 10; Disco = 'SSD'; DiscoLibre = 40; Encendida = 1; Arranque = 4; Xbox = $false; Outlook = $false; Usos = @(); EdgePrincipal = $false; Limites = @() }; foreach ($key in $change.Keys) { $old[$key] = $change[$key] }
            $new = New-Object SystemFacts; $new.Insider = $old.Insider; $new.Ram = $old.Ram; $new.FreeRam = $old.RamLibre; $new.Cores = $old.Nucleos; $new.Cpu = $old.Procesador; $new.Disk = $old.Disco; $new.DiskFree = $old.DiscoLibre; $new.Up = $old.Encendida; $new.Startup = $old.Arranque; $new.Xbox = $old.Xbox; $new.Outlook = $old.Outlook; $new.EdgeMain = $old.EdgePrincipal; foreach ($use in $old.Usos) { $new.Uses.Add($use) }
            $old; $new
        }
        $states = @(foreach ($tweak in Get-TweakCatalog @{ Compilacion = 26200; Portatil = $false; Hibernacion = $true; SistemaEn = 'Disco rígido'; HaySsd = $true; Ram = 8GB; Chrome = $true; Planes = @{ '381b4222-f694-41f0-9685-ff5bb260df2e' = 'Equilibrado' } }) { [pscustomobject]@{ Id = $tweak.Id; Grupo = $tweak.Grupo; Nombre = $tweak.Nombre; Estado = $tweak.Sugerir; Costo = $tweak.Costo; Admin = $true; FaltaReiniciar = $tweak.Id -eq 'sysmain' } })
        $mine = New-Object 'Collections.Generic.List[TweakState]'; foreach ($one in $states) { $t = New-Object TweakState; $t.Id = $one.Id; $t.Group = $one.Grupo; $t.Name = $one.Nombre; $t.State = $one.Estado; $t.Cost = $one.Costo; $t.Admin = $true; $t.NeedsRestart = $one.FaltaReiniciar; $mine.Add($t) }
        $many = @(@{}, @{ Ram = 32GB; RamLibre = 20GB; Nucleos = 12 }, @{ Ram = 4GB; Disco = 'Disco rígido'; Nucleos = 2; Procesador = 80; DiscoLibre = 5; Arranque = 16; Encendida = 9 }, @{ Usos = @('juegos'); Xbox = $true }, @{ Usos = @('juegos', 'internet', 'oficina'); EdgePrincipal = $true; Arranque = 9; Disco = 'Disco rígido' }, @{ Usos = @('oficina'); Insider = $true; Outlook = $true })
    }
    BeforeEach { Clear-Data }
    It 'puntúa cada ajuste y la PC igual que el motor' {
        foreach ($change in $many) { $old, $new = New-Both $change; $a = Get-SystemLoad $old; $b = [SystemLoad]::Of($new); "$($b.Level) $($b.Name) $($b.Points) $($b.Reasons -join ';')" | Should -Be "$($a.Nivel) $($a.Nombre) $($a.Puntos) $($a.Motivos -join ';')"
            foreach ($one in $states) { foreach ($level in 0..2) { [SystemAnalysis]::ScoreOf($one.Id, $one.Grupo, $one.Estado, $new, $level) | Should -Be (Get-TweakScore $one $old $level) -Because "$($one.Id) $level" } } }
    }
    It 'arma el mismo plan y los mismos consejos, también con lo que aprendió la IA' {
        Mock Get-Tweaks { $states }; Mock Get-SystemFacts { $script:old }; Mock Get-ModelFamily { }; Mock Get-PcProfile { @{} }
        $diary = @{ Dias = @{} }; foreach ($day in 1..3) { foreach ($i in 1..20) { Add-LoadSample $diary @(New-Live 'zorzal' 6.5) $true '' (Get-Date).AddDays(-$day) } }; Write-Json $loadFile $diary
        Write-Json $optimizerFile @{ Rechazados = @('dormir'); Muestras = @(1..3 | ForEach-Object { @{ Programas = @(@{ Nombre = 'gordo'; Titulo = 'Programa gordo'; Cpu = 0; Bytes = 900MB; Disco = 0 }, @{ Nombre = 'x'; Titulo = ''; Cpu = 12.5; Bytes = 0; Disco = 0 }) } }) }
        $start = New-Object 'Collections.Generic.List[StartupEntry]'; $begin = @(foreach ($row in @('a', $true, $false), @('b', $true, $true), @('c', $false, $false)) { $s = New-Object StartupEntry; $s.Id = $row[0]; $s.Name = $row[0]; $s.On = $true; $s.Spare = $row[1]; $s.Careful = $row[2]; $s.Reason = 'm'; $start.Add($s); [pscustomobject]@{ Id = $row[0]; Nombre = $row[0]; Encendido = $true; Sobra = $row[1]; Cuidado = $row[2]; Admin = $false; Motivo = 'm' } })
        foreach ($ai in $false, $true) {
            if ($ai) { New-AI; $plan = New-Object 'Collections.Generic.List[PlanItem]'; foreach ($one in $states) { $p = New-Object PlanItem; $p.Id = $one.Id; $p.Group = $one.Grupo; $plan.Add($p) }; $yes = [string[]]@('firewall', 'edge'); Register-TweakDecision $states $yes 2; $a = Get-Content $aiModelFile -Raw; New-AI; [SystemAnalysis]::Learn($dataFolder, $plan, $yes, 2); $x = (Get-Table $a)['Optimizar']['Pesos']; $y = (Get-Table (Get-Content $aiModelFile -Raw))['Optimizar']['Pesos']; foreach ($key in $x.Keys) { $y[$key] | Should -Be $x[$key] } }
            foreach ($change in $many) {
                $script:old, $new = New-Both $change; $a = Get-SystemAnalysis $begin; $b = [SystemAnalysis]::Judge($dataFolder, $start, $mine, $new, @())
                "$($b.Score) $($b.WithAI) $($b.Installed)" | Should -Be "$($a.Puntaje) $($a.ConIA) $($a.Instalada)"; $b.Tips -join "`n" | Should -Be ($a.Consejos -join "`n")
                # Entre dos con el mismo puntaje, el motor no garantiza cuál va primero.
                @($b.Plan | ForEach-Object { "$($_.Kind)|$($_.Id)|$($_.Group)|$($_.Name)|$($_.Cost)|$($_.Admin)|$($_.Score)|$($_.Marked)" } | Sort-Object) -join "`n" | Should -Be (@($a.Plan | ForEach-Object { "$($_.Tipo)|$($_.Id)|$($_.Grupo)|$($_.Nombre)|$($_.Costo)|$($_.Admin)|$($_.Puntaje)|$($_.Marcado)" } | Sort-Object) -join "`n"); @($b.Plan.Score) -join ' ' | Should -Be (@($a.Plan.Puntaje) -join ' ')
            }
        }
    }
    It 'los recomendados son los que convienen y faltan, sin lo que deshiciste ni lo que no es de Windows' {
        $made = New-Object SystemAnalysis; $now = New-Object 'Collections.Generic.List[TweakState]'
        foreach ($row in @('uno', 'Ajuste', $true, 'Recomendado'), @('hecho', 'Ajuste', $true, 'Bien'), @('dudoso', 'Ajuste', $false, 'Recomendado'), @('deshecho', 'Ajuste', $true, 'Recomendado'), @('dormir', 'Dormir', $true, 'Recomendado'), @('dos', 'Ajuste', $true, 'Opcional')) {
            $p = New-Object PlanItem; $p.Id = $row[0]; $p.Kind = $row[1]; $p.Marked = $row[2]; $made.Plan.Add($p); $s = New-Object TweakState; $s.Id = $row[0]; $s.State = $row[3]; $now.Add($s)
        }
        @([SystemAnalysis]::Advised($made, $now, [string[]]@('deshecho')) | ForEach-Object Id) -join ',' | Should -Be 'uno,dos'; [SystemAnalysis]::Advised($null, $now, [string[]]@()).Count | Should -Be 0
    }
    It 'esta PC, de punta a punta, da los mismos hechos' {
        $a = Get-SystemFacts @(); $b = [SystemFacts]::Read($dataFolder, (New-Object 'Collections.Generic.List[StartupEntry]'), $null, $null)
        "$($b.Windows) $($b.Insider) $($b.Ram) $($b.Cores) $($b.Disk) $($b.DiskFree) $($b.Up) $($b.Xbox) $($b.Uses) $($b.EdgeMain) $($b.Outlook)" | Should -Be "$($a.Windows) $($a.Insider) $($a.Ram) $($a.Nucleos) $($a.Disco) $($a.DiscoLibre) $($a.Encendida) $($a.Xbox) $($a.Usos) $($a.EdgePrincipal) $($a.Outlook)"
        [Raised]::Prompts() | Should -Be (Test-ElevationPrompt)
    }
}

Describe 'Optimizador automático' {
    BeforeEach {
        Clear-Data; $script:idle = $true; $script:asks = $true; $script:applied = @()
        function New-Item_([string]$kind, [string]$id, [bool]$admin = $false, [bool]$marked = $true, [string]$cost = 'c') { $one = New-Object PlanItem; $one.Kind = $kind; $one.Id = $id; $one.Name = $id; $one.Cost = $cost; $one.Admin = $admin; $one.Marked = $marked; if ($kind -eq 'Limite') { $one.Limit = New-Object ChronicLoad; $one.Limit.Name = $id }; if ($kind -eq 'Arranque') { $one.Start = New-Object StartupEntry; $one.Start.Name = $id }; $one }
        $script:plan = @((New-Item_ 'Ajuste' 'publicidad'), (New-Item_ 'Ajuste' 'opinion' $false $false), (New-Item_ 'Ajuste' 'transparencias'), (New-Item_ 'Ajuste' 'firewall' $true), (New-Item_ 'Ajuste' 'recomendados' $true))
        $by = New-Object AutoTune $dataFolder; $by.Idle = [Func[bool]] { $script:idle }; $by.Asks = [Func[bool]] { $script:asks }; $by.Sample = [Func[object[]]] { , [object[]]@(@{ Nombre = 'zorzal'; Cpu = 12.5 }) }
        $by.Look = [Func[SystemAnalysis]] { $made = New-Object SystemAnalysis; $made.Load = New-Object SystemLoad; $made.Load.Points = 2; foreach ($one in $script:plan) { $made.Plan.Add($one) }; $made }
        $by.Change = [Func[Collections.Generic.List[string], Collections.Generic.List[TweakResult]]] { param($ids) $script:applied += $ids; $list = New-Object 'Collections.Generic.List[TweakResult]'; foreach ($id in $ids) { $r = New-Object TweakResult; $r.Name = $id; $list.Add($r) }; , $list }
        $by.SwitchOff = [Func[Collections.Generic.List[StartupEntry], Collections.Generic.List[TweakResult]]] { param($items) $list = New-Object 'Collections.Generic.List[TweakResult]'; foreach ($one in $items) { $r = New-Object TweakResult; $r.Name = $one.Name; $list.Add($r) }; , $list }
    }
    It 'solo puede cambiar lo mismo que el motor' { [AutoTune]::Safe | Should -Be $autoTweaks; [AutoTune]::Allowed('transparencias', $true, 1) | Should -BeTrue; [AutoTune]::Allowed('transparencias', $true, 0) | Should -BeFalse; [AutoTune]::Allowed('impresion', $true, 2) | Should -BeFalse }
    It 'aplica solo lo seguro, una vez, y anota como el motor' { $done = $by.Run(); $done.Done | Should -Be 'publicidad'; $done.Waiting | Should -Be 3; $by.Run().Done.Count | Should -Be 0; $script:applied.Count | Should -Be 1; @((Get-OptimizerState).Puntajes).Count | Should -Be 2 }
    It 'si Windows da el permiso sin preguntar, también hace lo que lo necesita' { $script:asks = $false; $by.Run().Done | Should -Be @('publicidad', 'recomendados') }
    It 'lo deshecho no vuelve' { (New-Object Memory_ $dataFolder).Reject([string[]]@('publicidad')); $by.Run().Done.Count | Should -Be 0 }
    It 'si volvés a usar la compu no toca nada' { $script:idle = $false; $by.Run() | Should -BeNullOrEmpty; $script:applied.Count | Should -Be 0 }
    It 'apaga del arranque solo los programas que ya no existen' { $script:plan = @((New-Item_ 'Arranque' 'Fantasma' $false $true 'Su programa ya no existe: podés apagarla sin problema.'), (New-Item_ 'Arranque' 'Vivo')); $by.Run().Done | Should -Be 'Fantasma' }
    It 'limita de a tres, y una sola vez' { $script:plan = @('a', 'b', 'c', 'd' | ForEach-Object { New-Item_ 'Limite' $_ }); @($by.Run().Limits.Name) | Should -Be @('a', 'b', 'c'); @($by.Run().Limits.Name) | Should -Be 'd'; $by.Run().Limits.Count | Should -Be 0 }
    It 'avisa de lo que trabaja de fondo recién a la tercera vez' { foreach ($i in 1..2) { [void]$by.Run() }; $memory = New-Object Memory_ $dataFolder; $memory.Hogs().Count | Should -Be 0; [void]$by.Run(); $memory.Hogs()[0].Name | Should -Be 'zorzal' }
    It 'trabaja una vez por día, enchufada, sin uso y solo si está activado' { $by.Due($true, 900, $false) | Should -BeTrue; $by.Due($true, 900, $true) | Should -BeFalse; $by.Due($true, 300, $false) | Should -BeFalse; $by.Due($false, 900, $false) | Should -BeFalse; [void]$by.Run(); $by.Due($true, 900, $false) | Should -BeFalse }
}

Describe 'Aligerar la PC, midiendo' {
    BeforeAll {
        function script:Room($id, $mb, $unused = 0, $rebounds = 0) { $r = New-Object 'Sleeper+Room'; $r.Id = $id; $r.Bytes = $mb * 1MB; $r.Unused = $unused; $r.Rebounds = $rebounds; $r }
        function script:Pick([object[]]$rooms, [long]$need) { $list = New-Object 'Collections.Generic.List[Sleeper+Room]'; foreach ($r in $rooms) { $list.Add($r) }; (@([Sleeper]::Choose($list, $need)) | ForEach-Object { $_.Id }) -join ',' }
        function script:Weight([long]$free, [double]$cpu) { $w = New-Object 'SleepAI+Weight'; $w.Free = $free; $w.Cpu = $cpu; $w }
        function script:Light([object[]]$weights) {
            $dir = Join-Path $TestDrive ([guid]::NewGuid().ToString('N')); [void][IO.Directory]::CreateDirectory($dir); $script:swept = New-Object Collections.ArrayList; $script:queue = New-Object Collections.Queue; foreach ($w in $weights) { $queue.Enqueue($w) }
            $by = New-Object Lighter $dir; $by.Weigh = { $script:queue.Dequeue() }; $by.Sweep = { param($m, $t) [void]$script:swept.Add("$m/$t"); 1 }; $by.Close = { 0 }; $by.Pause = { }; $script:where = $dir; $by
        }
    }
    It 'les pide memoria a los que más devuelven, y para cuando alcanza' {
        Pick @((Room 1 50), (Room 2 400), (Room 3 100)) 200MB | Should -Be '2'
        Pick @((Room 1 50), (Room 2 400), (Room 3 100)) 300MB | Should -Be '2,3'
        Pick @((Room 1 50), (Room 2 400), (Room 3 100)) ([long]::MaxValue) | Should -Be '2,3,1'
    }
    It 'prefiere al que no usás hace días y deja para el final al que la vuelve a llenar' {
        Pick @((Room 1 100), (Room 2 80 7)) 10MB | Should -Be '2'
        Pick @((Room 1 100 0 2), (Room 2 50)) 10MB | Should -Be '2'
    }
    It 'ni molesta a los que casi no ocupan, ni a nadie si no hace falta' { Pick @((Room 1 1)) 100MB | Should -Be ''; Pick @((Room 1 100)) 0 | Should -Be ''; Pick @((Room 1 100)) -5 | Should -Be '' }
    It 'espera cada vez más antes de insistir, hasta un día' { 0..5 | ForEach-Object { [Sleeper]::Patience($_) } | Should -Be 30, 120, 480, 1440, 1440, 1440 }
    It 'reconoce al que recuperó la memoria: <ahora> MB → <si>' -ForEach @(@{ ahora = 95; si = $true }, @{ ahora = 70; si = $true }, @{ ahora = 40; si = $false }, @{ ahora = 10; si = $false }) { [Sleeper]::Rebounded(100MB, 20MB, $ahora * 1MB) | Should -Be $si }
    It 'repite mientras se note y para cuando ya no mejora' {
        $r = (Light @((Weight 2GB 20), (Weight 3GB 12), (Weight 3GB 12))).Run($true, $false, $null)
        $r.Rounds | Should -Be 2; $r.Slept | Should -Be 2; $r.Freed | Should -Be 1GB; $r.Noticed | Should -BeTrue; $swept | Should -Be '0/100', '0/100'
        $r.Say() | Should -Match '^Liberé 1.* de memoria y bajé el procesador de 20[.,]0 a 12[.,]0 %\.$'
    }
    It 'nunca hace más de tres pasadas' { (Light @((Weight 1GB 50), (Weight 2GB 40), (Weight 3GB 30), (Weight 4GB 20), (Weight 5GB 10))).Run($true, $false, $null).Rounds | Should -Be 3 }
    It 'sola va con calma, y no promete lo que no se nota' {
        $r = (Light @((Weight 2GB 5), (Weight 2GB 5))).Run($false, $false, $null); $swept | Should -Be '5/40'; $r.Noticed | Should -BeFalse; $r.Say() | Should -Match 'ya estaba liviana'
        $note = @((Get-Content "$where\optimizador.json" -Raw | ConvertFrom-Json).Aligeradas); $note | Should -HaveCount 1; $note[0].Sola | Should -BeTrue
    }
    It 'con programas de verdad: no insiste con el que usa su memoria, y sí con el que la tiene de más' {
        $root = Join-Path $TestDrive 'memoria'; $flags = [Reflection.BindingFlags]'NonPublic, Static'; $work = @()
        foreach ($name in 'usamem', 'sobramem') { [void][IO.Directory]::CreateDirectory("$root\$name"); [IO.File]::Copy("$PSHOME\powershell.exe", "$root\$name\$name.exe") }
        try {
            # Los dos piden 120 MB; uno los recorre a cada rato y el otro no los vuelve a mirar.
            $touch = '$m = New-Object byte[] 120MB; for ($i = 0; $i -lt $m.Length; $i += 4096) { $m[$i] = 1 }; '
            $loop = 'while ($true) { [Array]::IndexOf($m, [byte]9) | Out-Null; Start-Sleep -Milliseconds 700 }'
            foreach ($one in @('usamem', ($touch + $loop)), @('sobramem', ($touch + 'Start-Sleep 90'))) { $code = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($one[1])); 
                # Con un intermediario que se va: a lo que abrió un programa protegido, como esta consola, no se lo toca.
                $middle = Start-Process "$env:SystemRoot\System32\cmd.exe" "/c start `"`" /b `"$root\$($one[0])\$($one[0]).exe`" -NoProfile -EncodedCommand $code" -PassThru -WindowStyle Hidden; $middle.WaitForExit(); $work += @([Diagnostics.Process]::GetProcessesByName($one[0]))[0] }
            foreach ($one in $work) { try { $one.PriorityClass = 'Normal' } catch { } }
            $limit = (Get-Date).AddSeconds(25); while (@($work | Where-Object { $_.Refresh(); $_.WorkingSet64 -lt 120MB }).Count -and (Get-Date) -lt $limit) { Start-Sleep -Milliseconds 200 }; Start-Sleep -Seconds 4
            # Al nacer ocupa casi el doble de lo que después usa. Se le saca eso primero, así lo que se mide es lo que de verdad vuelve a llenar.
            [void][Sleeper].GetMethod('Shrink', $flags).Invoke($null, [object[]]@($work[0].Id)); $limit = (Get-Date).AddSeconds(15); do { Start-Sleep -Milliseconds 300; $work[0].Refresh() } while ($work[0].WorkingSet64 -lt 120MB -and (Get-Date) -lt $limit)
            [Sleeper].GetField('rebounds', $flags).GetValue($null).Clear(); [Sleeper].GetField('marks', $flags).GetValue($null).Clear()
            [Sleeper]::Configure('^(?!(usamem|sobramem)$)', '^$', "$env:SystemRoot\", (Join-Path $TestDrive 'dormidos.txt')); $naps = [Sleeper].GetField('naps', $flags).GetValue($null)
            # Al nacer trabajan fuerte y no se los toca: la primera mirada solo anota cuánto llevan gastado.
            [void][Sleeper]::Sweep(0, 0); Start-Sleep -Seconds 6; [void][Sleeper]::Sweep(0, 100); $naps.Count | Should -Be 2; $trimmed = [Sleeper].GetNestedType('Nap', $flags).GetField('Trimmed')
            foreach ($round in 1, 2) { Start-Sleep -Seconds 3; $work[0].Refresh(); $limit = (Get-Date).AddSeconds(15); while ($work[0].WorkingSet64 -lt 120MB -and (Get-Date) -lt $limit) { Start-Sleep -Milliseconds 200; $work[0].Refresh() }; foreach ($nap in @($naps.Values)) { $trimmed.SetValue($nap, [DateTime]::UtcNow.AddMinutes(-31)) }; [void][Sleeper]::Sweep(0, 100) }
            [Sleeper]::Rebounds('usamem') | Should -Be 2; [Sleeper]::Rebounds('sobramem') | Should -BeLessThan 2
            # A la tercera, al que la usa se lo deja en paz.
            Start-Sleep -Seconds 2; foreach ($one in $work) { $one.Refresh() }; $work[0].WorkingSet64 | Should -BeGreaterThan 100MB; $work[1].WorkingSet64 | Should -BeLessThan 40MB
        } finally { [Sleeper]::WakeAll(); foreach ($one in $work) { if (-not $one.HasExited) { $one.Kill(); [void]$one.WaitForExit(5000) } } }
    }
}
