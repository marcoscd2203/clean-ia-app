# Pruebas de «Llevar a otro disco» (Pester 5, Windows PowerShell 5.1). La carpeta de origen está en TestDrive;
# la copia va a otra unidad, en una carpeta de prueba que se borra al terminar.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) {
        Add-Type -Path (Join-Path $source 'Ayudantes.cs'), (Join-Path $source 'Diagnostico.cs'), (Join-Path $source 'Herramientas.cs'), (Join-Path $source 'Guardia.cs'), (Join-Path $source 'Limpieza.cs'), (Join-Path $source 'Sugerencias.cs'), (Join-Path $source 'Ventana.cs') -ReferencedAssemblies System.Windows.Forms, System.Drawing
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
    It 'con varias carpetas llevadas lee cada una por separado' {
        $movesFile = Join-Path $TestDrive 'mudanzas-varias.json'
        Save-MovedFolders @(@{ Id = 'a'; Origen = 'C:\x' }, @{ Id = 'b'; Origen = 'C:\y' })
        $moved = @(Get-MovedFolders)
        $moved.Count | Should -Be 2
        $moved[1].Id | Should -Be 'b'
    }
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

Describe 'Enlaces adentro de la carpeta' {
    BeforeEach {
        $base = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $from = Join-Path $base 'origen'; $to = Join-Path $base 'copia'
        New-Tree $from
        New-Junction (Join-Path $from 'union') (Join-Path $from 'modelos\sub')
    }
    It 'la copia conserva las uniones, sin copiar dos veces lo que apuntan' {
        Copy-FolderVerified $from $to | Out-Null
        $links = @([FileTools]::FindLinks($to))
        $links.Count | Should -Be 1
        $links[0].Path | Should -Be 'union'
        $links[0].Kind | Should -Be 'union'
        $links[0].Directory | Should -BeTrue
        $links[0].Target | Should -Be (Join-Path $from 'modelos\sub')
        [FileTools]::Measure($to, 0).Files | Should -Be 3
    }
    It 'la copia conserva los enlaces simbólicos relativos, o avisa si Windows no deja' {
        $link = Join-Path $from 'modelos\enlace.bin'
        if (-not [FileTools]::CreateSymbolicLink($link, 'sub\b.bin', $false)) { Set-ItResult -Skipped -Because 'esta cuenta no puede crear enlaces simbólicos'; return }
        Copy-FolderVerified $from $to | Out-Null
        $copied = @([FileTools]::FindLinks($to) | Where-Object Kind -eq 'simbolico')
        $copied.Count | Should -Be 1
        $copied[0].Target | Should -Be 'sub\b.bin'
        [IO.File]::ReadAllText((Join-Path $to 'modelos\enlace.bin')) | Should -BeLike 'contenido de modelos\sub\b.bin*'
    }
    It 'ida y vuelta a otro disco: los enlaces siguen y funcionan' {
        if (-not $script:other) { Set-ItResult -Skipped -Because 'no hay otra unidad fija'; return }
        Move-FolderToDrive $from $script:other $null | Out-Null
        [IO.File]::ReadAllText((Join-Path $from 'union\b.bin')) | Should -BeLike 'contenido de modelos\sub\b.bin*'
        Restore-MovedFolder @(Get-MovedFolders)[-1].Id $null | Out-Null
        Test-Junction $from | Should -BeFalse
        Test-Junction (Join-Path $from 'union') | Should -BeTrue
        [IO.File]::ReadAllText((Join-Path $from 'union\b.bin')) | Should -BeLike 'contenido de modelos\sub\b.bin*'
    }
    It 'si falla a mitad, deshacer no borra lo que está del otro lado de un enlace' {
        if (-not $script:other) { Set-ItResult -Skipped -Because 'no hay otra unidad fija'; return }
        $outside = Join-Path $base 'afuera'
        New-Tree $outside
        New-Junction (Join-Path $from 'externa') $outside
        $handle = [IO.File]::Open((Join-Path $from 'config.json'), 'Open', 'Read', 'Read')
        try { { Move-FolderToDrive $from $script:other $null } | Should -Throw '*cambié nada*' } finally { $handle.Dispose() }
        [FileTools]::Measure($outside, 0).Files | Should -Be 3
        [FileTools]::Measure($from, 0).Files | Should -Be 3
        Test-Junction $from | Should -BeFalse
    }
}

Describe 'Carpetas de IA' {
    It 'ofrece las pesadas, de mayor a menor, y no las que ya están detrás de un enlace' {
        $userProfile = Join-Path $TestDrive 'perfil'; $localAppData = Join-Path $userProfile 'AppData\Local'
        $keep = @{}; foreach ($name in 'HF_HOME', 'HF_HUB_CACHE', 'HUGGINGFACE_HUB_CACHE', 'OLLAMA_MODELS', 'TORCH_HOME', 'PIP_CACHE_DIR') { $keep[$name] = [Environment]::GetEnvironmentVariable($name); [Environment]::SetEnvironmentVariable($name, $null) }
        try {
            New-Tree (Join-Path $userProfile '.cache\huggingface\hub')
            New-Tree (Join-Path $userProfile '.ollama\models')
            New-Tree (Join-Path $userProfile '.ollama\models\mas')
            New-Tree (Join-Path $userProfile 'aparte\torch')
            New-Junction (Join-Path $userProfile '.cache\torch') (Join-Path $userProfile 'aparte\torch')
            $install = [pscustomobject]@{ Tipo = 'comfyui'; Ruta = Join-Path $userProfile 'ComfyUI' }
            [void][IO.Directory]::CreateDirectory((Join-Path $install.Ruta 'models'))
            $found = @(Get-AIFolders @{} 1KB @($install))
            $found.Nombre | Should -Be @('Ollama', 'Hugging Face')
        } finally { foreach ($name in $keep.Keys) { [Environment]::SetEnvironmentVariable($name, $keep[$name]) } }
    }
}
