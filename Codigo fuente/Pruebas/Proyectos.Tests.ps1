# Pruebas de «Proyectos de programación viejos» (Pester 5, Windows PowerShell 5.1). Trabajan en TestDrive.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) {
        Add-Type -Path (Join-Path $source 'Ayudantes.cs'), (Join-Path $source 'Diagnostico.cs'), (Join-Path $source 'Herramientas.cs'), (Join-Path $source 'Guardia.cs'), (Join-Path $source 'Limpieza.cs'), (Join-Path $source 'Sugerencias.cs'), (Join-Path $source 'Ventana.cs') -ReferencedAssemblies System.Windows.Forms, System.Drawing
    }
    . (Join-Path $source 'Motor.ps1')
    $dataFolder = Join-Path $TestDrive 'datos'
    [void][IO.Directory]::CreateDirectory($dataFolder)
    $settingsFile = Join-Path $dataFolder 'ajustes.json'
    $learningFile = Join-Path $dataFolder 'aprendizaje.json'
    $historyFile = Join-Path $dataFolder 'historial.json'
    $logFile = Join-Path $dataFolder 'registro.log'

    function New-File([string]$path, [long]$length = 0, [string]$text = '', [int]$daysOld = 0) {
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
        if ($text) { [IO.File]::WriteAllText($path, $text) }
        else { $stream = [IO.File]::Create($path); $stream.SetLength($length); $stream.Dispose() }
        if ($daysOld) { [IO.File]::SetLastWriteTime($path, (Get-Date).AddDays(-$daysOld)) }
        return $path
    }
    function New-Learning { @{ Aceptaciones = @{}; Rechazos = @{}; Promociones = @{} } }

    # Un proyecto de Node que nadie toca hace 200 días; sus dependencias se instalaron ayer.
    $root = Join-Path $TestDrive 'codigo'
    $old = Join-Path $root 'tienda-web'
    New-File (Join-Path $old 'package.json') -text '{}' -daysOld 200 | Out-Null
    New-File (Join-Path $old 'src\index.js') -text 'x' -daysOld 210 | Out-Null
    New-File (Join-Path $old 'node_modules\react\index.js') 15MB | Out-Null
    New-File (Join-Path $old '.next\cache\a.bin') 10MB | Out-Null
    # Uno de Rust que se tocó la semana pasada: no se sugiere.
    $fresh = Join-Path $root 'motor-rust'
    New-File (Join-Path $fresh 'Cargo.toml') -text 'x' -daysOld 300 | Out-Null
    New-File (Join-Path $fresh 'src\main.rs') -text 'x' -daysOld 5 | Out-Null
    New-File (Join-Path $fresh 'target\debug\app.exe') 30MB | Out-Null
    # Una solución .NET con dos proyectos, abandonada hace 3 años.
    $net = Join-Path $root 'Facturador'
    New-File (Join-Path $net 'Facturador.sln') -text 'x' -daysOld 1100 | Out-Null
    New-File (Join-Path $net 'App\App.csproj') -text 'x' -daysOld 1100 | Out-Null
    New-File (Join-Path $net 'App\bin\Debug\App.dll') 12MB | Out-Null
    New-File (Join-Path $net 'App\obj\x.cache') 5MB | Out-Null
    New-File (Join-Path $net 'Core\Core.csproj') -text 'x' -daysOld 1100 | Out-Null
    New-File (Join-Path $net 'Core\bin\Core.dll') 8MB | Out-Null
    # El de un programa, dentro de una carpeta con punto.
    New-File (Join-Path $root '.herramienta\perfil\package.json') -text '{}' -daysOld 400 | Out-Null
    New-File (Join-Path $root '.herramienta\perfil\node_modules\a.js') 30MB | Out-Null
}

Describe 'Búsqueda de proyectos' {
    It 'reconoce cada tipo por su archivo y no entra en un proyecto' {
        $found = @([FileTools]::FindProjects($root, 4, [string[]]@('node_modules')))
        $found | Should -Contain "node|$old"
        $found | Should -Contain "rust|$fresh"
        $found | Should -Contain "dotnet|$net"
        @($found | Where-Object { $_ -like '*\App' }).Count | Should -Be 0
    }
    It 'el último cambio es el del código, no el de las dependencias' {
        $activity = [FileTools]::LastSourceChange($old, [string[]]$projectNoise, 1000)
        [int]((Get-Date) - $activity.LastChange.ToLocalTime()).TotalDays | Should -Be 200
        $activity.File | Should -BeLike '*package.json'
    }
    It 'cuenta un commit como trabajo, aunque no cambien los archivos' {
        $repo = Join-Path $TestDrive 'con-git'
        New-File (Join-Path $repo 'package.json') -text '{}' -daysOld 400 | Out-Null
        New-File (Join-Path $repo '.git\logs\HEAD') -text 'x' -daysOld 3 | Out-Null
        New-File (Join-Path $repo '.git\objects\pack\viejo.pack') -text 'x' -daysOld 1 | Out-Null
        $activity = [FileTools]::LastSourceChange($repo, [string[]]$projectNoise, 1000)
        [int]((Get-Date) - $activity.LastChange.ToLocalTime()).TotalDays | Should -Be 3
    }
}

Describe 'Get-ProjectSuggestions' {
    BeforeAll {
        Mock Get-ProjectRoots { @([FileTools]::FindProjects($root, 4, [string[]]$searchSkip) | ForEach-Object { $kind, $path = $_ -split '\|', 2; [pscustomobject]@{ Tipo = $kind; Ruta = $path } }) }
        $settings = @{ Exclusiones = @(); CarpetasVigiladas = @($root) }
        $script:found = @(Get-ProjectSuggestions $settings (New-Learning) 90 @())
    }
    It 'sugiere solo los abandonados, uno por proyecto' {
        @($found | ForEach-Object Proyecto | Sort-Object) | Should -Be @($net, $old) -Because 'el de Rust se tocó hace 5 días'
    }
    It 'dice el nombre, la carpeta, la fecha y hace cuánto quedó abandonado' {
        $item = $found | Where-Object Proyecto -eq $old
        $item.Categoria | Should -Be 'proyectos'
        $item.Nombre | Should -Be 'tienda-web · proyecto Node.js'
        $date = (Get-Date).AddDays(-200).ToString('d/M/yyyy')
        $item.Motivo | Should -BeLike "Sin cambios desde el $date (hace 6 meses)*npm install*"
        $item.Detalle[0] | Should -Be 'Proyecto: tienda-web (Node.js).'
        $item.Detalle[1] | Should -Be "Carpeta: $old"
        $item.Detalle[2] | Should -BeLike "Último cambio en su código: $date, hace 6 meses (package.json)."
        $item.Dias | Should -Be 200
    }
    It 'propone quitar solo lo generado, nunca el código' {
        $item = $found | Where-Object Proyecto -eq $old
        $item.Rutas | Should -Be @((Join-Path $old 'node_modules'), (Join-Path $old '.next'))
        $item.Bytes | Should -Be (25MB)
        $item.Detalle[3] | Should -BeLike "Lo que se quita: node_modules ($(Format-Size 15MB)), .next ($(Format-Size 10MB)).*"
    }
    It 'en una solución .NET junta los compilados de cada proyecto, y cuenta años' {
        $item = $found | Where-Object Proyecto -eq $net
        $item.Rutas | Should -Contain (Join-Path $net 'App\bin')
        $item.Rutas | Should -Contain (Join-Path $net 'App\obj')
        $item.Rutas | Should -Contain (Join-Path $net 'Core\bin')
        $item.Motivo | Should -BeLike '*(hace 3 años)*dotnet build*'
    }
    It 'respeta «Nunca tocar» y los umbrales de días' {
        @(Get-ProjectSuggestions @{ Exclusiones = @($old); CarpetasVigiladas = @($root) } (New-Learning) 90 @() | ForEach-Object Proyecto) | Should -Be @($net)
        @(Get-ProjectSuggestions @{ Exclusiones = @(); CarpetasVigiladas = @($root) } (New-Learning) 1000 @() | ForEach-Object Proyecto) | Should -Be @($net)
    }
    It 'nunca entra en la limpieza automática' {
        Get-CategoryLevel @{ Niveles = @{ proyectos = 'Automatico' } } 'proyectos' | Should -Be 'Sugerido'
    }
    It 'va a la cuarentena y vuelve entero' {
        $item = $found | Where-Object Proyecto -eq $old
        $quarantineFile = Join-Path $dataFolder 'cuarentena.json'
        $moved = Move-ToQuarantine $item @{ Exclusiones = @(); DiasCuarentena = 14 } 'Prueba'
        [IO.Directory]::Exists((Join-Path $old 'node_modules')) | Should -BeFalse
        [IO.File]::Exists((Join-Path $old 'src\index.js')) | Should -BeTrue
        $entry = @(Get-Quarantine)[-1]
        Restore-Quarantine $entry.Id | Out-Null
        [IO.File]::Exists((Join-Path $old 'node_modules\react\index.js')) | Should -BeTrue
        [IO.File]::Exists((Join-Path $old '.next\cache\a.bin')) | Should -BeTrue
    }
}

Describe 'Format-Abandoned' {
    It 'usa días, meses o años según cuánto pasó' {
        Format-Abandoned (Get-Date).AddDays(-45) | Should -Be '45 días'
        Format-Abandoned (Get-Date).AddDays(-400) | Should -Be '13 meses'
        Format-Abandoned (Get-Date).AddDays(-1100) | Should -Be '3 años'
        Format-Abandoned (Get-Date).AddDays(-900) | Should -Be '2,5 años'
    }
}
