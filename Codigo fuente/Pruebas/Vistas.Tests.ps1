# Pruebas de los íconos, las vistas y las secciones de Aplicaciones (Pester 5 o posterior, Windows PowerShell 5.1).

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) {
        Add-Type -Path (Join-Path $source 'Ayudantes.cs'), (Join-Path $source 'Diagnostico.cs'), (Join-Path $source 'Herramientas.cs'), (Join-Path $source 'Guardia.cs'), (Join-Path $source 'Limpieza.cs'), (Join-Path $source 'Sugerencias.cs'), (Join-Path $source 'Ventana.cs') -ReferencedAssemblies System.Windows.Forms, System.Drawing
    }
    . (Join-Path $source 'Motor.ps1')
    . (Join-Path $source 'Aplicaciones.ps1')
    $dataFolder = Join-Path $TestDrive 'datos'
    $settingsFile = Join-Path $dataFolder 'ajustes.json'
    [void][IO.Directory]::CreateDirectory($dataFolder)
    if (-not ('TestMessages' -as [type])) {
        Add-Type 'using System; using System.Runtime.InteropServices; public static class TestMessages { [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr w, int m, IntPtr a, IntPtr b); }'
    }
    $explorer = "$env:SystemRoot\explorer.exe"
}

Describe 'Íconos de las aplicaciones' {
    It 'saca el ícono de un programa, del tamaño pedido' {
        $icon = [AppIcons]::Load("$explorer|0", 48)
        $icon | Should -Not -BeNullOrEmpty
        $icon.Width | Should -Be 48
        $icon.Dispose()
    }
    It 'sigue con el lugar siguiente si el primero no sirve' {
        $icon = [AppIcons]::Load("C:\no-existe\a.exe|0`n$env:SystemRoot\win.ini|0`n$explorer|0", 32)
        $icon | Should -Not -BeNullOrEmpty
        $icon.Dispose()
    }
    It 'sin ícono devuelve vacío y no falla' {
        [AppIcons]::Load('', 32) | Should -BeNullOrEmpty
        [AppIcons]::Load('shell:AppsFolder\No.Existe_0000000000000!App', 32) | Should -BeNullOrEmpty
        [AppIcons]::Load('\\servidor-que-no-existe\a\b.exe|0', 32) | Should -BeNullOrEmpty
    }
    It 'separa el archivo y el número, y deja el desinstalador para el final' {
        $lines = (Get-AppIconSources '"C:\Zorzal\unins000.exe",0' @('C:\Zorzal\zorzal.exe') '' 'zorzal' '') -split "`n"
        $lines | Should -Be @('C:\Zorzal\zorzal.exe|0', 'C:\Zorzal\unins000.exe|0', $windowsInstallerIcon)
        ((Get-AppIconSources 'C:\Zorzal\z.dll,-101' @() '' 'zorzal' '') -split "`n")[0] | Should -Be 'C:\Zorzal\z.dll|-101'
    }
    It 'busca en las subcarpetas si en la principal no hay nada' {
        $root = Join-Path $TestDrive 'Zorzal'
        [void][IO.Directory]::CreateDirectory("$root\v1\bin")
        [IO.File]::WriteAllText("$root\v1\bin\otro.exe", 'x'); [IO.File]::WriteAllText("$root\v1\bin\zorzal.exe", 'x')
        $lines = (Get-AppIconSources '' @() $root 'zorzal' '' 'Zorzal') -split "`n"
        $lines | Should -Be @("$root\v1\bin\zorzal.exe|0", "$root\v1\bin\otro.exe|0", $windowsInstallerIcon)
    }
    It 'un componente conocido lleva el dibujo de su familia y su sigla antes que el del instalador' {
        $lines = (Get-AppIconSources 'C:\ProgramData\Package Cache\{1}\VC_redist.x64.exe,0' @() '' 'microsoftvisualc' '' 'Microsoft Visual C++ v14 Redistributable (x64)') -split "`n"
        $lines[0] | Should -Be $visualStudioIcon
        $lines[1] | Should -Be 'texto:C++|#00599C'
        $lines[-1] | Should -Be $windowsInstallerIcon
        $tile = [AppIcons]::Load($lines[1], 40)
        $tile.Width | Should -Be 40
        $tile.GetPixel(20, 3).ToArgb() | Should -Be ([Drawing.ColorTranslator]::FromHtml('#00599C').ToArgb())
        $tile.Dispose()
    }
    It 'sin carpeta anotada, toma el dibujo de una carpeta con su nombre, pero no de una que solo empieza igual' {
        $root = Join-Path $TestDrive 'Programas'
        [void][IO.Directory]::CreateDirectory("$root\Zorzal Pro"); [void][IO.Directory]::CreateDirectory("$root\Zorzal")
        [IO.File]::WriteAllText("$root\Zorzal Pro\zorzalpro.exe", 'x'); [IO.File]::WriteAllText("$root\Zorzal\otro.exe", 'x')
        $script:IconFolders = @(@('zorzal', "$root\Zorzal"), @('zorzalpro', "$root\Zorzal Pro"))
        try {
            ((Get-AppIconSources '' @() '' 'zorzalpro' '' 'Zorzal Pro') -split "`n")[0] | Should -Be "$root\Zorzal Pro\zorzalpro.exe|0"
            Find-IconFolder 'zorzalprofesionalextendido' | Should -BeNullOrEmpty
        } finally { $script:IconFolders = $null }
    }
    It 'una herramienta de consola sin ícono propio lleva el de la consola' {
        $lines = (Get-AppIconSources '' @() '' 'zorzalcli' '' 'Zorzal CLI') -split "`n"
        $lines | Should -Be (@($consoleIcons) + 'texto:>_|#2B2B2B' + $windowsInstallerIcon)
        [AppIcons]::Load(($lines -join "`n"), 32) | Should -Not -BeNullOrEmpty
    }
    It 'las iniciales salen de las dos primeras palabras' {
        [AppIcons]::Initials('GitHub CLI') | Should -Be 'GC'
        [AppIcons]::Initials('ninja') | Should -Be 'N'
        [AppIcons]::Initials('') | Should -Be '?'
    }
    It 'los íconos aparecen aunque la ventana se vuelva a crear mientras se cargan' {
        $list = New-Object AppList
        try {
            $list.LoadIcons(@('Uno', 'Dos'), @("$explorer|0", ''), $false)
            [void]$list.GetType().GetMethod('RecreateHandle', [Reflection.BindingFlags]'Instance, NonPublic').Invoke($list, @())
            for ($i = 0; $i -lt 50 -and $list.IconCount -lt 2; $i++) { Start-Sleep -Milliseconds 50; [Windows.Forms.Application]::DoEvents(); $list.LoadIcons(@(), @(), $false) }
            $list.IconCount | Should -Be 2
        } finally { $list.Dispose() }
    }
    It 'un código que no es de Windows Installer no rompe nada' {
        Get-MsiIcon 'cualquiera' | Should -BeNullOrEmpty
        Get-MsiIcon '{00000000-0000-0000-0000-000000000000}' | Should -BeNullOrEmpty
    }
}

Describe 'Vistas de Aplicaciones' {
    It 'una vista desconocida vuelve a la lista' {
        Write-Json $settingsFile @{ VistaAplicaciones = 'Rara' }
        (Get-Settings).VistaAplicaciones | Should -Be 'Lista'
        Write-Json $settingsFile @{ VistaAplicaciones = 'Iconos' }
        (Get-Settings).VistaAplicaciones | Should -Be 'Iconos'
    }
    It 'en las tarjetas vale el clic en cualquier parte, y la selección sigue al cambiar de vista' {
        $form = New-Object Windows.Forms.Form
        $form.ShowInTaskbar = $false; $form.StartPosition = 'Manual'; $form.Location = New-Object Drawing.Point(-3000, -3000)
        $form.Size = New-Object Drawing.Size(900, 600)
        $list = New-Object AppList
        $list.Dock = 'Fill'; $list.MultiSelect = $false
        foreach ($title in 'Nombre', 'Uso', 'Último', 'Tamaño', 'Opinión') { [void]$list.Columns.Add($title, 120) }
        foreach ($name in 'Uno', 'Dos', 'Tres') {
            $item = New-Object Windows.Forms.ListViewItem($name); $item.Name = $name
            foreach ($text in 'Mucho', 'hoy', '1 MB', 'x') { [void]$item.SubItems.Add($text) }
            [void]$list.Items.Add($item)
        }
        $form.Controls.Add($list)
        try {
            $form.Show()
            $list.LoadIcons(@('Uno', 'Dos', 'Tres'), @("$explorer|0", '', ''), $true)
            $list.IconCount | Should -Be 3
            foreach ($view in 'Cuadricula', 'Iconos') {
                $list.LayoutName = $view
                [Windows.Forms.Application]::DoEvents()
                $list.SelectedItems.Clear()
                $box = $list.Items[1].Bounds
                $point = (($box.Bottom - 6) -shl 16) -bor ($box.Right - 6)
                [void][TestMessages]::SendMessage($list.Handle, 0x0201, [IntPtr]1, [IntPtr]$point)
                $list.SelectedItems.Count | Should -Be 1
                $list.SelectedItems[0].Text | Should -Be 'Dos'
            }
            $list.LayoutName = 'Lista'
            $list.SelectedItems[0].Text | Should -Be 'Dos'
        } finally { $form.Close(); $form.Dispose() }
    }
}

Describe 'Marcar varias y ordenar' {
    It 'el clic en la casilla marca sin perder la elección, en las tres vistas' {
        $form = New-Object Windows.Forms.Form
        $form.ShowInTaskbar = $false; $form.StartPosition = 'Manual'; $form.Location = New-Object Drawing.Point(-3000, -3000)
        $form.Size = New-Object Drawing.Size(900, 600)
        $list = New-Object AppList
        $list.Dock = 'Fill'; $list.MultiSelect = $false; $list.AllowMarks = $true
        foreach ($title in 'Nombre', 'Uso', 'Último', 'Tamaño', 'Opinión') { [void]$list.Columns.Add($title, 120) }
        foreach ($name in 'Uno', 'Dos', 'Tres') {
            $item = New-Object Windows.Forms.ListViewItem($name); $item.Name = $name
            foreach ($text in 'Mucho', 'hoy', '1 MB', 'x') { [void]$item.SubItems.Add($text) }
            [void]$list.Items.Add($item)
        }
        $form.Controls.Add($list)
        try {
            $form.Show()
            foreach ($view in 'Lista', 'Cuadricula', 'Iconos') {
                $list.LayoutName = $view
                [Windows.Forms.Application]::DoEvents()
                $box = $list.Items[1].Bounds
                $x = if ($view -eq 'Lista') { $box.Left + 18 } else { $box.Right - 20 }
                $y = if ($view -eq 'Lista') { $box.Top + [int]($box.Height / 2) } else { $box.Top + 20 }
                $point = [IntPtr](($y -shl 16) -bor $x)
                [void][TestMessages]::SendMessage($list.Handle, 0x0201, [IntPtr]1, $point)
                ($list.Marked -join ',') | Should -Be 'Dos'
                $list.SelectedItems[0].Text | Should -Be 'Dos'
                [void][TestMessages]::SendMessage($list.Handle, 0x0201, [IntPtr]1, $point)
                $list.Marked.Count | Should -Be 0
            }
        } finally { $form.Close(); $form.Dispose() }
    }
    It 'las listas comunes marcan con su propia casilla' {
        $form = New-Object Windows.Forms.Form
        $form.ShowInTaskbar = $false; $form.StartPosition = 'Manual'; $form.Location = New-Object Drawing.Point(-3000, -3000)
        $list = New-Object ModernList
        $list.Dock = 'Fill'; $list.CheckBoxes = $true
        [void]$list.Columns.Add('Nombre', 200)
        [void]$list.Items.Add('Uno'); [void]$list.Items.Add('Dos')
        $form.Controls.Add($list)
        try {
            $form.Show()
            [Windows.Forms.Application]::DoEvents()
            $box = $list.Items[1].Bounds
            $point = [IntPtr]((($box.Top + [int]($box.Height / 2)) -shl 16) -bor ($box.Left + 16))
            [void][TestMessages]::SendMessage($list.Handle, 0x0201, [IntPtr]1, $point)
            $list.Items[1].Checked | Should -Be $true
            $list.Items[0].Checked | Should -Be $false
            [void][TestMessages]::SendMessage($list.Handle, 0x0201, [IntPtr]1, $point)
            $list.Items[1].Checked | Should -Be $false
        } finally { $form.Close(); $form.Dispose() }
    }
    It 'recuerda el orden elegido y descarta uno que no existe' {
        $settings = Get-Settings
        $settings.OrdenAplicaciones | Should -Be 'Uso'
        $settings.OrdenAplicaciones = 'Tamaño'; Save-Settings $settings
        (Get-Settings).OrdenAplicaciones | Should -Be 'Tamaño'
        $settings.OrdenAplicaciones = 'Color'; Save-Settings $settings
        (Get-Settings).OrdenAplicaciones | Should -Be 'Uso'
    }
}

Describe 'Mapa del disco' {
    It 'reparte todo el lugar según el tamaño, sin encimar, y junta lo muy chico' {
        $map = New-Object TreeMap
        try {
            $map.Size = New-Object Drawing.Size(800, 400)
            $values = 600000, 300000, 90000, 9000, 500, 400, 0
            $number = 0
            $map.SetItems([TreeMapItem[]]@(foreach ($value in $values) { $number++; New-Object TreeMapItem -Property @{ Key = "C:\x$number"; Label = "x$number"; Value = $value; Folder = $true } }), 60)
            $map.Items.Count | Should -Be 5
            $map.Items[4].Label | Should -Be 'Otros (2)'
            $map.Items[4].Key | Should -BeNullOrEmpty
            $total = 999900
            for ($i = 0; $i -lt 5; $i++) {
                $area = $map.AreaOf($i)
                [Math]::Abs($area.Width * $area.Height / 320000 - $map.Items[$i].Value / $total) | Should -BeLessThan 0.001
                $area.Right | Should -BeLessOrEqual 800.5
                $area.Bottom | Should -BeLessOrEqual 400.5
                for ($j = $i + 1; $j -lt 5; $j++) {
                    $shared = [Drawing.RectangleF]::Intersect($area, $map.AreaOf($j))
                    ($shared.Width * $shared.Height) | Should -BeLessThan 0.5
                }
            }
        } finally { $map.Dispose() }
    }
    It 'vacío o sin lugar no falla' {
        $map = New-Object TreeMap
        try { $map.SetItems($null, 60); $map.Size = New-Object Drawing.Size(0, 0); $map.Items.Count | Should -Be 0 } finally { $map.Dispose() }
    }
}

Describe 'Desplazamiento de Ajustes' {
    BeforeAll {
        # Una página más alta que la ventana, con un número que asoma a medias abajo. No se muestra en pantalla.
        $script:frame = New-Object Windows.Forms.Form
        $frame.ShowInTaskbar = $false; $frame.StartPosition = 'Manual'; $frame.Location = New-Object Drawing.Point(-30000, -30000); $frame.ClientSize = New-Object Drawing.Size(400, 300)
        $script:pane = New-Object SmoothScrollPanel
        $pane.Dock = 'Fill'
        $tall = New-Object Windows.Forms.Panel
        $tall.SetBounds(0, 0, 360, 2000)
        $script:number = New-Object Windows.Forms.NumericUpDown
        $number.Location = New-Object Drawing.Point(10, 290)
        $tall.Controls.Add($number); $pane.Controls.Add($tall); $frame.Controls.Add($pane)
        # Fuera de la pantalla y transparente: Windows solo arma la barra de una ventana que se muestra.
        $frame.Opacity = 0; $frame.Show(); [Windows.Forms.Application]::DoEvents()
        $script:wasOff = [Motion]::Off
    }
    AfterAll { [Motion]::Off = $wasOff; $frame.Dispose() }
    BeforeEach { $pane.AutoScrollPosition = New-Object Drawing.Point(0, 0) }

    It 'baja y sube lo pedido, sin pasarse de los bordes' {
        [Motion]::Off = $true
        $pane.ScrollBy(250); -$pane.AutoScrollPosition.Y | Should -Be 250
        $pane.ScrollBy(-1000); -$pane.AutoScrollPosition.Y | Should -Be 0
        $pane.ScrollBy(99999); -$pane.AutoScrollPosition.Y | Should -Be ($pane.DisplayRectangle.Height - $pane.ClientSize.Height)
    }
    It 'con las animaciones encendidas llega igual, de a poco' {
        [Motion]::Off = $false
        $pane.ScrollBy(300); -$pane.AutoScrollPosition.Y | Should -BeLessThan 300
        $clock = [Diagnostics.Stopwatch]::StartNew()
        while (-$pane.AutoScrollPosition.Y -ne 300 -and $clock.ElapsedMilliseconds -lt 3000) { [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 10 }
        -$pane.AutoScrollPosition.Y | Should -Be 300
    }
    It 'dos movimientos seguidos se suman' {
        [Motion]::Off = $false
        $pane.ScrollBy(200); $pane.ScrollBy(200)
        $clock = [Diagnostics.Stopwatch]::StartNew()
        while (-$pane.AutoScrollPosition.Y -ne 400 -and $clock.ElapsedMilliseconds -lt 3000) { [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 10 }
        -$pane.AutoScrollPosition.Y | Should -Be 400
    }
    It 'la rueda mueve la página sobre un número o una lista cerrada, pero no sobre una lista con barra propia' {
        $pane.Takes($number) | Should -BeTrue
        $pane.Takes($number.Controls[1]) | Should -BeTrue
        $combo = New-Object Windows.Forms.ComboBox; $list = New-Object Windows.Forms.ListBox; $outside = New-Object Windows.Forms.Button
        $pane.Controls[0].Controls.AddRange(@($combo, $list))
        try {
            $pane.Takes($combo) | Should -BeTrue
            $pane.Takes($list) | Should -BeFalse
            $pane.Takes($outside) | Should -BeFalse
            $pane.Takes($null) | Should -BeFalse
        } finally { $pane.Controls[0].Controls.Remove($combo); $pane.Controls[0].Controls.Remove($list); $combo.Dispose(); $list.Dispose(); $outside.Dispose() }
    }
    It 'tocar algo que asoma a medias no hace saltar la página' {
        [Motion]::Off = $true
        $pane.ScrollControlIntoView($number)
        -$pane.AutoScrollPosition.Y | Should -Be 0
    }
}

Describe 'Animaciones de la interfaz' {
    BeforeAll {
        $script:frame = New-Object Windows.Forms.Form
        $frame.ShowInTaskbar = $false; $frame.StartPosition = 'Manual'; $frame.Location = New-Object Drawing.Point(-30000, -30000); $frame.BackColor = [Drawing.Color]::Black
        $script:label = New-Object Windows.Forms.Label
        $frame.Controls.Add($label)
        $frame.Opacity = 0; $frame.Show(); [Windows.Forms.Application]::DoEvents()
        $script:wasOff = [Motion]::Off
        function script:Wait-Until([scriptblock]$done) {
            $clock = [Diagnostics.Stopwatch]::StartNew()
            while (-not (& $done) -and $clock.ElapsedMilliseconds -lt 3000) { [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 10 }
        }
    }
    AfterAll { [Motion]::Off = $wasOff; $frame.Dispose() }

    It 'el número cuenta hasta el nuevo y termina con el texto exacto' {
        [Motion]::Off = $false
        [Flourish]::Count($label, 1GB, '1,0 GB libres de 10 GB', '1,0 GB')
        $label.Text | Should -Be '1,0 GB libres de 10 GB'
        [Flourish]::Count($label, 5GB, '5,0 GB libres de 10 GB', '5,0 GB')
        $label.Text | Should -Be '1,0 GB libres de 10 GB'
        Wait-Until { $label.Text -match 'libres de 10 GB$' -and $label.Text -ne '1,0 GB libres de 10 GB' }
        $label.Text | Should -Match ' libres de 10 GB$'
        Wait-Until { $label.Text -eq '5,0 GB libres de 10 GB' }
        $label.Text | Should -Be '5,0 GB libres de 10 GB'
    }
    It 'un texto sin número corta la cuenta, y con las animaciones apagadas el cambio es directo' {
        [Motion]::Off = $false
        [Flourish]::Count($label, 9GB, '9,0 GB', '9,0 GB')
        [Flourish]::Put($label, '…')
        [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 100; [Windows.Forms.Application]::DoEvents()
        $label.Text | Should -Be '…'
        [Motion]::Off = $true
        [Flourish]::Count($label, 2GB, '2,0 GB', '2,0 GB')
        $label.Text | Should -Be '2,0 GB'
    }
    It 'un mensaje se enciende desde el fondo y termina en su color' {
        [Motion]::Off = $false
        [Flourish]::Light($label, [Drawing.Color]::Lime)
        $label.ForeColor.ToArgb() | Should -Not -Be ([Drawing.Color]::Lime.ToArgb())
        Wait-Until { $label.ForeColor.ToArgb() -eq [Drawing.Color]::Lime.ToArgb() }
        $label.ForeColor.ToArgb() | Should -Be ([Drawing.Color]::Lime.ToArgb())
        [Motion]::Off = $true
        [Flourish]::Light($label, [Drawing.Color]::Red)
        $label.ForeColor.ToArgb() | Should -Be ([Drawing.Color]::Red.ToArgb())
    }
    It 'el diálogo aparece del todo, y con las animaciones apagadas no se toca' {
        [Motion]::Off = $false
        $dialog = New-Object Windows.Forms.Form
        try {
            $dialog.ShowInTaskbar = $false; $dialog.StartPosition = 'Manual'; $dialog.Location = New-Object Drawing.Point(-30000, -30000)
            [Flourish]::Rise($dialog)
            $dialog.Opacity | Should -Be 0
            $dialog.Show()
            Wait-Until { $dialog.Opacity -eq 1 -and $dialog.Top -eq -30000 }
            $dialog.Opacity | Should -Be 1
            $dialog.Top | Should -Be -30000
        } finally { $dialog.Dispose() }
        [Motion]::Off = $true
        $still = New-Object Windows.Forms.Form
        try { [Flourish]::Rise($still); $still.Opacity | Should -Be 1 } finally { $still.Dispose() }
    }
}
