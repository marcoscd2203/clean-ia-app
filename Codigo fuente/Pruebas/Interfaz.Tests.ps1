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
