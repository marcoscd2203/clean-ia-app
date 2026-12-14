# Pruebas de los íconos, las vistas y las secciones de Aplicaciones (Pester 5 o posterior, Windows PowerShell 5.1).

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) {
        Add-Type -Path (Join-Path $source 'Ayudantes.cs') -ReferencedAssemblies System.Windows.Forms, System.Drawing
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
        $lines | Should -Be @('C:\Zorzal\zorzal.exe|0', 'C:\Zorzal\unins000.exe|0')
        Get-AppIconSources 'C:\Zorzal\z.dll,-101' @() '' 'zorzal' '' | Should -Be 'C:\Zorzal\z.dll|-101'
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
