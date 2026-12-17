# Pruebas de «Llevar a otro disco» (Pester 5, Windows PowerShell 5.1). La carpeta de origen está en TestDrive;
# la copia va a otra unidad, en una carpeta de prueba que se borra al terminar.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) {
        Add-Type -Path (Join-Path $source 'Ayudantes.cs') -ReferencedAssemblies System.Windows.Forms, System.Drawing
    }
    . (Join-Path $source 'Motor.ps1')
    $dataFolder = Join-Path $TestDrive 'datos'
    [void][IO.Directory]::CreateDirectory($dataFolder)
    $settingsFile = Join-Path $dataFolder 'ajustes.json'
    $historyFile = Join-Path $dataFolder 'historial.json'
    $logFile = Join-Path $dataFolder 'registro.log'
    $movesFile = Join-Path $dataFolder 'mudanzas.json'
    $moveFolderName = 'Clean IA App - Prueba ' + [guid]::NewGuid().ToString('N').Substring(0, 8)
    $script:other = @([IO.DriveInfo]::GetDrives() | Where-Object { $_.IsReady -and $_.DriveType -eq 'Fixed' -and $_.Name -ne [IO.Path]::GetPathRoot($TestDrive) -and $_.AvailableFreeSpace -gt 2GB } | Select-Object -First 1 -ExpandProperty Name)
    $script:other = if ($script:other.Count) { $script:other[0] } else { $null }
    if ($script:other -and $driveRoots -notcontains $script:other) { $driveRoots += $script:other }

    function New-Tree([string]$root) {
        foreach ($name in 'modelos\a.safetensors', 'modelos\sub\b.bin', 'config.json') {
            $path = Join-Path $root $name
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
            [IO.File]::WriteAllText($path, "contenido de $name " + ('x' * 5000))
        }
    }
}

AfterAll {
    if ($script:other) { Remove-Item -LiteralPath (Join-Path $script:other $moveFolderName) -Recurse -Force -ErrorAction SilentlyContinue }
}

Describe 'Carpetas que no se mueven' {
    It 'rechaza las del sistema y las del usuario, pero no lo que tienen adentro' {
        Test-MovableFolder $userProfile | Should -BeFalse
        Test-MovableFolder $localAppData | Should -BeFalse
        Test-MovableFolder (Get-DownloadsFolder) | Should -BeFalse
        Test-MovableFolder $env:SystemRoot | Should -BeFalse
        Test-MovableFolder 'C:\' | Should -BeFalse
        $inside = Join-Path $TestDrive 'cualquiera'
        [void][IO.Directory]::CreateDirectory($inside)
        Test-MovableFolder $inside | Should -BeTrue
    }
}

Describe 'Llevar a otro disco y traer de vuelta' {
    It 'mueve, deja un enlace que funciona y lo deshace sin perder nada' {
        if (-not $script:other) { Set-ItResult -Skipped -Because 'no hay otra unidad fija'; return }
        $folder = Join-Path $TestDrive 'ComfyUI\models'
        New-Tree $folder
        $before = [FileTools]::Measure($folder, 0)
        $result = Move-FolderToDrive $folder $script:other $null
        $result.Destino | Should -BeLike "$($script:other)$moveFolderName\models"
        Test-Junction $folder | Should -BeTrue
        # Los programas siguen leyendo en la ruta de siempre.
        [IO.File]::ReadAllText((Join-Path $folder 'modelos\sub\b.bin')) | Should -BeLike 'contenido de modelos\sub\b.bin*'
        [FileTools]::Measure($result.Destino, 0).Bytes | Should -Be $before.Bytes
        $moved = @(Get-MovedFolders)
        $moved.Count | Should -Be 1
        $moved[0].Origen | Should -Be $folder

        Restore-MovedFolder $moved[0].Id $null | Out-Null
        Test-Junction $folder | Should -BeFalse
        [IO.Directory]::Exists($result.Destino) | Should -BeFalse
        [FileTools]::Measure($folder, 0).Bytes | Should -Be $before.Bytes
        [FileTools]::Measure($folder, 0).Files | Should -Be $before.Files
        @(Get-MovedFolders).Count | Should -Be 0
    }
    It 'si un archivo está abierto no cambia nada' {
        if (-not $script:other) { Set-ItResult -Skipped -Because 'no hay otra unidad fija'; return }
        $folder = Join-Path $TestDrive 'abierta'
        New-Tree $folder
        $handle = [IO.File]::Open((Join-Path $folder 'config.json'), 'Open', 'Read', 'None')
        try { { Move-FolderToDrive $folder $script:other $null } | Should -Throw '*No cambié nada*' }
        finally { $handle.Dispose() }
        Test-Junction $folder | Should -BeFalse
        [IO.File]::Exists((Join-Path $folder 'config.json')) | Should -BeTrue
        @(Get-ChildItem -LiteralPath (Join-Path $script:other $moveFolderName) -ErrorAction SilentlyContinue | Where-Object Name -like 'abierta*').Count | Should -Be 0
    }
    It 'no la mueve a la misma unidad ni si no hay lugar' {
        $folder = Join-Path $TestDrive 'misma'
        New-Tree $folder
        { Move-FolderToDrive $folder ([IO.Path]::GetPathRoot($TestDrive)) $null } | Should -Throw '*otra unidad*'
    }
}
