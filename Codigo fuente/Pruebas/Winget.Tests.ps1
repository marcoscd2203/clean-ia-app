# Lectura de la tabla de «winget upgrade» (Pester 5, Windows PowerShell 5.1). No llama a winget.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) {
        Add-Type -Path (Join-Path $source 'Ayudantes.cs'), (Join-Path $source 'Diagnostico.cs'), (Join-Path $source 'Herramientas.cs'), (Join-Path $source 'Guardia.cs'), (Join-Path $source 'Limpieza.cs'), (Join-Path $source 'Sugerencias.cs'), (Join-Path $source 'Ventana.cs') -ReferencedAssemblies System.Windows.Forms, System.Drawing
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

Describe 'Volver a instalar desde Restaurar' {
    It 'busca por el nombre limpio y pone primero el que se llama igual' {
        Mock Invoke-Winget { [pscustomobject]@{ Codigo = 0; Lineas = @(
            'Name                       Id                   Version',
            '-------------------------------------------------------',
            'VLC media player (Nightly) VideoLAN.VLC.Nightly 4.0.0',
            'VLC media player           VideoLAN.VLC         3.0.24', '') } }
        $found = @(Find-WingetPackages @('VLC media player 3.0.24 (64-bit)') $null)
        $found.Count | Should -Be 2
        $found[0].Id | Should -Be 'VideoLAN.VLC'
        $found[0].Exacta | Should -BeTrue
        $found[1].Exacta | Should -BeFalse
        Should -Invoke Invoke-Winget -Times 1 -Exactly
    }
    It 'si winget no lo tiene no devuelve nada, y si falla lo dice' {
        Mock Invoke-Winget { [pscustomobject]@{ Codigo = -1978335212; Lineas = @('No package found.') } }
        @(Find-WingetPackages @('Nada de nada') $null).Count | Should -Be 0
        Mock Invoke-Winget { [pscustomobject]@{ Codigo = -1; Lineas = @() } }
        { Find-WingetPackages @('Nada de nada') $null } | Should -Throw '*winget no pudo buscar*'
    }
    It 'no acepta un identificador con otras órdenes adentro' {
        Mock Invoke-Winget { throw 'no tenía que llamarlo' }
        { Install-WingetPackages @([pscustomobject]@{ Nombre = 'x'; Id = 'a.b --override "algo"'; Version = '1' }) $null } | Should -Throw '*no válido*'
    }
    It 'sabe qué entradas necesitan reinstalar el programa' {
        Get-ReinstallName @{ Nombre = 'Restos de Uno'; Categoria = 'restos'; Registro = @(); Programa = 'Uno' } | Should -Be 'Uno'
        Get-ReinstallName @{ Nombre = 'Restos de Dos'; Categoria = 'restos'; Registro = @() } | Should -Be 'Dos'
        Get-ReinstallName @{ Nombre = 'Tres (forzada)'; Categoria = 'restos'; Registro = @() } | Should -BeNullOrEmpty
        Get-ReinstallName @{ Nombre = 'Restos de foto.jpg'; Categoria = 'duplicados' } | Should -BeNullOrEmpty
    }
}
