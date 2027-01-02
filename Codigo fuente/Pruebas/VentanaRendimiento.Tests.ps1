# Rendimiento en C# contra la versión de siempre (Pester 5, Windows PowerShell 5.1). No toca los ventiladores ni pide permisos: solo frena a los procesos que abre.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) { Add-Type -Path (& (Join-Path $source 'Fuentes.ps1')) -ReferencedAssemblies System.Windows.Forms, System.Drawing }
    foreach ($file in 'Motor', 'Aplicaciones', 'Optimizar', 'Diagnostico', 'Utiles') { . (Join-Path $source "$file.ps1") }
    # Todas las rutas de datos se mudan antes de usar nada.
    $dataFolder = Join-Path $TestDrive 'datos'; [void][IO.Directory]::CreateDirectory($dataFolder); $settingsFile = Join-Path $dataFolder 'ajustes.json'; $optimizerFile = Join-Path $dataFolder 'optimizador.json'; $logFile = Join-Path $dataFolder 'registro.log'; $errorFile = Join-Path $dataFolder 'errores.log'
    $code = [Management.Automation.Language.Parser]::ParseFile((Join-Path $source 'Limpiador-IA.ps1'), [ref]$null, [ref]$null)
    function Get-Piece([scriptblock]$match) { [scriptblock]::Create($code.Find($match, $true).Extent.Text) }
    . (Get-Piece { param($x) $x -is [Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq 'Get-CoolingText' })
    foreach ($name in '$fanSteps', '$fanSpeeds', '$perfParts') { $script:wanted = $name; . (Get-Piece { param($x) $x -is [Management.Automation.Language.AssignmentStatementAst] -and $x.Left.Extent.Text -eq $script:wanted }) }
    $hidden = [Reflection.BindingFlags]'Static,NonPublic'; function Get-Hidden([string]$name) { , [MainWindow].GetField($name, $hidden).GetValue($null) }
    function New-Knob([string]$kind, [int]$place, [int]$index, [double]$rpm, [int]$wanted, [int]$floor) { $one = New-Object FanKnob; $one.Kind = $kind; $one.Place = $place; $one.Index = $index; $one.Rpm = $rpm; $one.Wanted = $wanted; $one.Floor = $floor; $one }
}

Describe 'La velocidad de los ventiladores en C#' {
    It 'da las mismas órdenes que el motor en todas las combinaciones' {
        $knobs = [FanKnob[]]@((New-Knob 'cpu' 0 0 2100 -1 50), (New-Knob 'placa' 1 1 0 -1 30), (New-Knob 'placa' 2 2 800 45 30), (New-Knob 'video' 0 3 -1 -1 30), (New-Knob 'placa' 3 4 0 60 30)); $count = 0; $wrong = @()
        foreach ($all in '', 'auto', 'juego', 'p30', 'p60', 'p100', 'p250', 'roto') { foreach ($single in '', 'cpu-0=p60;video-0=juego', 'placa-2=auto;video-0=p80;placa-1=p45', 'cpu-0=p9999;x;=auto', 'CPU-0=P40') { foreach ($own in '', 'p45', 'p100') { foreach ($lent in $true, $false) { foreach ($liquid in $true, $false) { foreach ($playing in $true, $false) {
            $settings = @{ VentTodos = $all; VentUno = $single; VentJuego = $own; VentPrestado = $lent; RefriLiquida = $liquid }; $count++
            if (([FanPlan]::Orders($knobs, $settings, $playing) -join ',') -ne (@(Get-FanOrders $knobs $settings $playing) -join ',')) { $wrong += "$all|$single|$own|$lent|$liquid|$playing" }
        } } } } } }
        $count | Should -Be 960; $wrong | Should -BeNullOrEmpty
    }
    It 'sabe cuándo hace falta mirar si empezó un juego' {
        [FanPlan]::NeedsGame(@{ VentTodos = 'p60' }) | Should -BeFalse; [FanPlan]::NeedsGame(@{ VentTodos = 'juego' }) | Should -BeTrue; [FanPlan]::NeedsGame(@{ VentTodos = 'juego'; VentUno = 'cpu-0=auto' }) | Should -BeFalse
        [FanPlan]::NeedsGame(@{ VentPrestado = $true }) | Should -BeTrue; [FanPlan]::NeedsGame(@{ PerfilesJuego = @{ 'c:\x\' = @{ Vent = 'p80' } } }) | Should -BeTrue; [FanPlan]::NeedsGame(@{ PerfilesJuego = @{ 'c:\x\' = @{ Vent = '' } } }) | Should -BeFalse
    }
    It 'explica la refrigeración con las mismas palabras' {
        $fans = foreach ($pair in @('Ventilador 2', 2228), @('Ventilador 3', 900)) { $one = New-Object PcFan; $one.Name = $pair[0]; $one.Rpm = $pair[1]; $one }; $count = 0; $wrong = @()
        foreach ($state in 'Bien', 'Revisar', 'Problema', 'Midiendo', 'Nada') { foreach ($rpm in -1, 0, 1249.6) { foreach ($liquid in $true, $false) { foreach ($reader in $true, $false) { foreach ($others in 0, 1, 2) {
            $some = [PcFan[]]@($fans | Select-Object -First $others); $old = Get-CoolingText $state 71.5 43.4 $rpm $liquid $reader $some; $new = [FanPlan]::Say($state, 71.5, 43.4, $rpm, $liquid, $reader, $some); $count++
            if ($new[0] -cne $old.Titulo -or $new[1] -cne $old.Texto) { $wrong += "$state|$rpm|$liquid|$reader|$others" }
        } } } } }
        $count | Should -Be 180; $wrong | Should -BeNullOrEmpty
    }
}

Describe 'Los textos de la página' {
    It 'la guía, las velocidades y las piezas son las mismas' {
        $mine = Get-Hidden 'fanSteps'; $mine.Count | Should -Be $fanSteps.Count; for ($i = 0; $i -lt $fanSteps.Count; $i++) { $mine[$i] -join '|' | Should -BeExactly ($fanSteps[$i] -join '|') }
        (Get-Hidden 'speedKeys') -join '|' | Should -BeExactly (@($fanSpeeds.Keys) -join '|'); (Get-Hidden 'speedNames') -join '|' | Should -BeExactly (@($fanSpeeds.Values) -join '|')
        (Get-Hidden 'perfIds') -join '|' | Should -BeExactly (@($perfParts.Keys) -join '|'); (Get-Hidden 'perfNames') -join '|' | Should -BeExactly (@($perfParts.Values | ForEach-Object { $_[0] }) -join '|')
    }
}

Describe 'Programas con límite en C#' {
    BeforeAll {
        $folder = Join-Path $TestDrive 'limite'; foreach ($name in 'uno', 'dos') { [void][IO.Directory]::CreateDirectory("$folder\$name"); [IO.File]::Copy("$env:SystemRoot\System32\PING.EXE", "$folder\$name\nsprueba$name.exe") }
        $made = @{}; foreach ($name in 'uno', 'dos') { $made[$name] = Start-Process "$folder\$name\nsprueba$name.exe" '-n 100 127.0.0.1' -WindowStyle Hidden -PassThru }; Start-Sleep -Milliseconds 500
        function New-Limit([string]$name, [string]$path) { @{ Proceso = "nsprueba$name"; Nombre = $name; Ruta = $path } }
        function Get-Priority([string]$name) { $made[$name].Refresh(); [string]$made[$name].PriorityClass }
        function New-Tables($items) { $list = New-Object 'Collections.Generic.List[Collections.Hashtable]'; foreach ($item in $items) { $list.Add($item) }; , $list }
    }
    AfterAll { foreach ($one in $made.Values) { if (-not $one.HasExited) { $one.Kill(); [void]$one.WaitForExit(3000) } } }
    It 'ofrece los mismos programas que el motor' {
        Save-Settings @{ Limitados = @((New-Limit 'uno' "$folder\uno\nsprueba" ), @{ Proceso = 'cerrado'; Nombre = 'Cerrado'; Ruta = 'Q:\nada\cerrado.exe' }) }
        # A algunos, como el emulador de Android, la app los llama por su nombre y el motor por el del archivo.
        # Los programas abren y cierran procesos: se compara lo que estaba en las dos lecturas del motor.
        $show = { param($all, $path, $name, $limited) @($all | ForEach-Object { "$($_.$path)|$([Programs]::Clear($_.$name, $(if ($_.$path) { [IO.Path]::GetFileNameWithoutExtension($_.$path) })))|$($_.$limited)" }) }; $before = & $show (Get-LimitChoices) 'Ruta' 'Nombre' 'Limitado'; $mine = & $show ([ProgramLimits]::Choices([Options]::Read($dataFolder))) 'Path' 'Name' 'Limited'; $after = & $show (Get-LimitChoices) 'Ruta' 'Nombre' 'Limitado'
        $mine.Count | Should -BeGreaterThan 0; @($before | Where-Object { $_ -in $after -and $_ -notin $mine }) | Should -BeNullOrEmpty; @($mine | Where-Object { $_ -notin $before -and $_ -notin $after }) | Should -BeNullOrEmpty; $mine -contains 'Q:\nada\cerrado.exe|Cerrado|True' | Should -BeTrue
    }
    It 'baja solo al elegido, no lo repite y al sacarlo lo devuelve' {
        # En GitHub heredan una prioridad baja.
        foreach ($one in $made.uno, $made.dos) { $one.PriorityClass = 'Normal' }
        $held = New-Object 'Collections.Generic.Dictionary[string,uint32]'; $first = Get-Priority 'uno'; $limits = New-Tables @(New-Limit 'uno' "$folder\uno\nspruebauno.exe")
        [ProgramLimits]::Sync($limits, $held, 0); $held.Count | Should -Be 1; $low = Get-Priority 'uno'; $low | Should -BeIn 'BelowNormal', 'Idle'; Get-Priority 'dos' | Should -Be $first
        $kept = @($held.Values)[0]; [ProgramLimits]::Sync($limits, $held, 0); @($held.Values)[0] | Should -Be $kept; Get-Priority 'uno' | Should -Be $low
        # Si se subió solo, vuelve a bajar.
        $made.uno.PriorityClass = 'Normal'; [ProgramLimits]::Sync($limits, $held, 0); Get-Priority 'uno' | Should -Be $low
        [ProgramLimits]::Sync((New-Tables @()), $held, 0); $held.Count | Should -Be 0; Get-Priority 'uno' | Should -Be $first
    }
    It 'no toca al juego abierto ni a otro programa con el mismo nombre' {
        $held = New-Object 'Collections.Generic.Dictionary[string,uint32]'; $first = Get-Priority 'uno'
        [ProgramLimits]::Sync((New-Tables @(New-Limit 'uno' "$folder\uno\nspruebauno.exe")), $held, $made.uno.Id); $held.Count | Should -Be 0; [ProgramLimits]::Sync((New-Tables @(New-Limit 'uno' 'Q:\otro\nspruebauno.exe')), $held, 0); $held.Count | Should -Be 0; Get-Priority 'uno' | Should -Be $first
    }
}
