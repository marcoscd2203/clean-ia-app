# Lectura de la tabla de «winget upgrade» (Pester 5, Windows PowerShell 5.1). No llama a winget.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) {
        Add-Type -Path (Join-Path $source 'Ayudantes.cs') -ReferencedAssemblies System.Windows.Forms, System.Drawing
    }
    . (Join-Path $source 'Motor.ps1')
    . (Join-Path $source 'Aplicaciones.ps1')
}

Describe 'Tabla de winget' {
    It 'lee la tabla en inglés, con la animación del principio' {
        $lines = @(
            "`r   - `r   \ `rName                Id                          Version       Available      Source",
            '-----------------------------------------------------------------------------------',
            'Epic Games Launcher EpicGames.EpicGamesLauncher 0.134.0       1.3.210.0      winget',
            'OpenAL              CreativeTechnology.OpenAL   Unknown       1.1            winget',
            'Una app con nombre… Vendor.App                  1.0           2.0            winget',
            '3 upgrades available.')
        $apps = @(ConvertFrom-WingetTable $lines)
        $apps.Count | Should -Be 3
        $apps[0].Nombre | Should -Be 'Epic Games Launcher'
        $apps[0].Id | Should -Be 'EpicGames.EpicGamesLauncher'
        $apps[0].Version | Should -Be '0.134.0'
        $apps[0].Nueva | Should -Be '1.3.210.0'
        $apps[2].Nombre | Should -Be 'Una app con nombre'
    }
    It 'lee la tabla en castellano y se detiene en la segunda lista' {
        $lines = @(
            'Nombre         Id               Versión   Disponible  Origen',
            '-------------------------------------------------------------',
            'Google Chrome  Google.Chrome    159.0.1   159.0.2     winget',
            '',
            'Los siguientes paquetes tienen una actualización, pero requieren un destino explícito:',
            'Nombre         Id               Versión   Disponible  Origen',
            '-------------------------------------------------------------',
            'Otro           Otro.Paquete     1.0       2.0         winget')
        $apps = @(ConvertFrom-WingetTable $lines)
        $apps.Count | Should -Be 1
        $apps[0].Id | Should -Be 'Google.Chrome'
    }
    It 'sin tabla no devuelve nada' {
        @(ConvertFrom-WingetTable @('No installed package found matching input criteria.')).Count | Should -Be 0
    }
}
