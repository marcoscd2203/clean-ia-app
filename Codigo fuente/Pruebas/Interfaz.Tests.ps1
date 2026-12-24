# Pruebas de los controles propios (Pester 5, Windows PowerShell 5.1). No abren ventanas.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    if (-not ('FileTools' -as [type])) {
        Add-Type -Path (Join-Path $source 'Ayudantes.cs'), (Join-Path $source 'Diagnostico.cs'), (Join-Path $source 'Herramientas.cs') -ReferencedAssemblies System.Windows.Forms, System.Drawing
    }
    function Send-Key($control, [string]$method, [string]$key) {
        $flags = [Reflection.BindingFlags]'Instance, NonPublic'
        $keyArgs = New-Object Windows.Forms.KeyEventArgs([Windows.Forms.Keys]$key)
        [void]$control.GetType().GetMethod($method, $flags).Invoke($control, [object[]]@($keyArgs.PSObject.BaseObject))
    }
}

Describe 'Teclado en los botones' {
    It '<Tipo>: <Tecla> solo cuenta si se apretó en el botón' -ForEach @(
        @{ Tipo = 'ModernButton'; Tecla = 'Enter' }, @{ Tipo = 'ModernButton'; Tecla = 'Space' }
        @{ Tipo = 'NavButton'; Tecla = 'Enter' }, @{ Tipo = 'NavButton'; Tecla = 'Space' }
    ) {
        $button = New-Object $Tipo
        $count = @{ Clics = 0 }
        $button.Add_Click({ $count.Clics++ }.GetNewClosure())
        # La tecla venía apretada de otra ventana.
        Send-Key $button 'OnKeyUp' $Tecla
        $count.Clics | Should -Be 0
        Send-Key $button 'OnKeyDown' $Tecla
        Send-Key $button 'OnKeyUp' $Tecla
        $count.Clics | Should -Be 1
        $button.Dispose()
    }
}

Describe 'Animaciones' {
    BeforeEach {
        [Motion]::Off = $false
        $script:window = New-Object Windows.Forms.Form
        $script:bar = New-Object UsageBar
        $window.Controls.Add($bar)
        $script:value = New-Object MotionValue($bar)
    }
    AfterEach { [Motion]::Off = $false; $window.Dispose() }
    It 'lo que no se ve cambia de una vez, sin dejar el reloj andando' {
        $value.Go(1, 500)
        $value.Now | Should -Be 1
        [Motion]::Active | Should -Be 0
    }
    It 'apagadas, el valor llega enseguida' {
        [Motion]::Off = $true
        $value.Play(0, 0.5, 500)
        $value.Now | Should -Be 0.5
    }
    It 'vienen encendidas y se guardan con los ajustes' { (Get-Content (Join-Path $source 'Motor.ps1') -Raw) | Should -Match 'Animaciones = \$true' }
    It 'están las capas del ícono' {
        foreach ($name in 'Fondo', 'Letra', 'Estrella') { Join-Path $source "Icono\$name.png" | Should -Exist }
    }
}

Describe 'Barra de desplazamiento propia' {
    BeforeAll {
        # Fuera de la pantalla: hace falta una ventana de verdad para que haya barra.
        function New-Window($control) {
            $window = New-Object Windows.Forms.Form
            $window.StartPosition = 'Manual'; $window.Location = New-Object Drawing.Point(-9000, -9000); $window.ShowInTaskbar = $false; $window.Size = New-Object Drawing.Size(400, 300)
            $control.Dock = 'Fill'; $window.Controls.Add($control); $window.Show()
            [SlimScroll]::Attach($control, [Drawing.Color]::Gray); [Windows.Forms.Application]::DoEvents(); $window
        }
    }
    It 'en una lista aparece solo si hace falta y mueve la lista' {
        $list = New-Object ModernList; $list.View = 'Details'; [void]$list.Columns.Add('Qué', 200)
        $window = New-Window $list
        try {
            [void]$list.Items.Add('uno'); [Windows.Forms.Application]::DoEvents(); [SlimScroll]::Of($list).Showing | Should -BeFalse
            foreach ($i in 1..80) { [void]$list.Items.Add("fila $i") }
            [Windows.Forms.Application]::DoEvents(); $list.Refresh(); $bar = [SlimScroll]::Of($list)
            $bar.Showing | Should -BeTrue
            $bar.ScrollTo(30); $list.TopItem.Index | Should -Be 30
            $list.EnsureVisible(0); [Windows.Forms.Application]::DoEvents(); $list.Refresh(); $bar.Position | Should -Be 0
        } finally { $window.Dispose() }
    }
    It 'en un panel lo mueve y no cambia el orden de lo demás' {
        $panel = New-Object Windows.Forms.Panel; $panel.AutoScroll = $true
        $tall = New-Object Windows.Forms.Label; $tall.Size = New-Object Drawing.Size(50, 2000); $panel.Controls.Add($tall)
        $window = New-Window $panel
        try {
            $bar = [SlimScroll]::Of($panel); $panel.Refresh(); $bar.Showing | Should -BeTrue
            $bar.ScrollTo(400); -$panel.AutoScrollPosition.Y | Should -Be 400; $bar.Position | Should -Be 400
            $panel.Visible = $false; $bar.Showing | Should -BeFalse -Because 'taparía la página que se abre en su lugar'
            $panel.Visible = $true; $bar.Showing | Should -BeTrue
            [SlimScroll]::Attach($panel, [Drawing.Color]::Red); $window.Controls.Count | Should -Be 2 -Because 'cambiar de tema no agrega otra'
        } finally { $window.Dispose() }
        [SlimScroll]::Of($panel) | Should -BeNullOrEmpty -Because 'se va con su control'
    }
}

Describe 'Lista del buscador' {
    It 'cada función tiene nombre, lugar, claves y algo que existe' {
        $errors = $null; $tokens = $null
        $tree = [Management.Automation.Language.Parser]::ParseFile((Join-Path $source 'Limpiador-IA.ps1'), [ref]$tokens, [ref]$errors)
        $list = $tree.Find({ param($n) $n -is [Management.Automation.Language.AssignmentStatementAst] -and "$($n.Left)" -eq '$searchActions' }, $true)
        $actions = & ([scriptblock]::Create($list.Right.Extent.Text))
        $known = @($tree.FindAll({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] }, $true) | ForEach-Object { $_.Name })
        $pages = [regex]::Matches([IO.File]::ReadAllText((Join-Path $source 'Limpiador-IA.ps1')), "New-Page '([^']+)'") | ForEach-Object { $_.Groups[1].Value }
        $actions.Count | Should -BeGreaterThan 25
        foreach ($action in $actions) {
            @($action).Count | Should -Be 4 -Because "«$action»"
            $pages | Should -Contain $action[1]
            foreach ($call in $action[3].Ast.FindAll({ param($n) $n -is [Management.Automation.Language.CommandAst] }, $true)) { $known | Should -Contain $call.GetCommandName() }
        }
    }
}

Describe 'Animaciones' {
    BeforeAll {
        function Wait-Motion([int]$most = 3000) { $watch = [Diagnostics.Stopwatch]::StartNew(); do { [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 10 } while ([Motion]::Active -and $watch.ElapsedMilliseconds -lt $most); [Windows.Forms.Application]::DoEvents() }
        $window = New-Object Windows.Forms.Form
        $window.StartPosition = 'Manual'; $window.Location = New-Object Drawing.Point(-9000, -9000); $window.ShowInTaskbar = $false; $window.Size = New-Object Drawing.Size(400, 300)
    }
    AfterAll { [Motion]::Off = $false; $window.Dispose() }
    It 'terminan todas y no dejan nada encima' {
        [Motion]::Off = $false
        $script:list = New-Object ModernList; [void]$list.Columns.Add('a', 90); foreach ($i in 1..30) { [void]$list.Items.Add("$i") }
        $chart = New-Object HistoryChart; $chart.Bars = $true; $chart.SetData(@(1, 2), @('a', 'b'), @('a', 'b'), @(0, 1))
        $script:bar = New-Object UsageBar; $bar.Value = 0.8; $script:one = New-Object NavButton; $two = New-Object NavButton; $two.Top = 50
        $window.Controls.AddRange(@($list, $chart, $bar, $one, $two)); $window.Show()
        $bar.Value = 0.4; $one.Badge = '3'; $one.Selected = $true; $one.Selected = $false; $two.Selected = $true
        $many = $window.Controls.Count
        $veil = [Dissolve]::Take($window); $window.Controls.Count | Should -Be ($many + 1); $veil.Go()
        [Motion]::Active | Should -BeGreaterThan 0
        Wait-Motion; [Motion]::Active | Should -Be 0; $window.Controls.Count | Should -Be $many
    }
    It 'las filas de una lista aparecen de arriba hacia abajo' {
        [Motion]::Off = $false
        $rows = New-Object ModernList; $rows.View = 'Details'; $rows.Dock = 'Fill'; $rows.BackColor = 'Black'; $rows.ForeColor = 'White'; [void]$rows.Columns.Add('a', 300)
        foreach ($i in 1..8) { [void]$rows.Items.Add('MMMMMMMMMMMM') }
        $own = New-Object Windows.Forms.Form; $own.StartPosition = 'Manual'; $own.Location = New-Object Drawing.Point(-9000, -9000); $own.ShowInTaskbar = $false; $own.Size = New-Object Drawing.Size(400, 260)
        # Lo más claro que se ve en una fila.
        function Get-Light([int]$index) {
            $pic = New-Object Drawing.Bitmap $rows.Width, $rows.Height
            try { $rows.DrawToBitmap($pic, (New-Object Drawing.Rectangle(0, 0, $rows.Width, $rows.Height))); $at = $rows.GetItemRect($index); $top = 0
                foreach ($y in ($at.Y + 4)..($at.Bottom - 4)) { foreach ($x in 30..90) { $top = [Math]::Max($top, $pic.GetPixel($x, $y).R) } }; $top } finally { $pic.Dispose() }
        }
        try {
            $own.Controls.Add($rows); $own.Show(); Wait-Motion; $full = Get-Light 7; $full | Should -BeGreaterThan 150
            $rows.Appear(); Get-Light 0 | Should -BeLessThan 40; Get-Light 7 | Should -BeLessThan 40
            $gap = 0; $watch = [Diagnostics.Stopwatch]::StartNew()
            while ([Motion]::Active -and $watch.ElapsedMilliseconds -lt 4000) { [Windows.Forms.Application]::DoEvents(); $gap = [Math]::Max($gap, (Get-Light 0) - (Get-Light 7)) }
            $gap | Should -BeGreaterThan 60
            Get-Light 7 | Should -Be $full
        } finally { $own.Dispose() }
    }
    It 'apagadas en Ajustes no se mueve nada' {
        [Motion]::Off = $true
        [Dissolve]::Take($window) | Should -BeNullOrEmpty
        $list.Appear(); $bar.Value = 0.1; $one.Badge = '4'; [Motion]::Active | Should -Be 0
    }
}
