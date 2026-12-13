# Pruebas del actualizador automático (Pester 5, Windows PowerShell 5.1). No usan la red.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) {
        Add-Type -Path (Join-Path $source 'Ayudantes.cs') -ReferencedAssemblies System.Windows.Forms, System.Drawing
    }
    . (Join-Path $source 'Motor.ps1')

    function New-Asset([string]$name, [string]$digest = ('sha256:' + ('a' * 64)), [string]$url) {
        if (-not $url) { $url = "$repoUrl/releases/download/v9.9.9/$name" }
        [pscustomobject]@{ name = $name; browser_download_url = $url; digest = $digest }
    }
    function New-Release([string]$tag, [bool]$prerelease = $false) {
        [pscustomobject]@{
            tag_name = $tag; draft = $false; prerelease = $prerelease
            assets = @((New-Asset 'CleanIAApp.exe'), (New-Asset "Setup-Clean-IA-App-$($tag.TrimStart('v')).exe"), (New-Asset 'Setup-Clean-IA-App.msi'))
        }
    }
}

Describe 'Select-UpdateAsset' {
    It 'elige el archivo que corresponde a cada instalación' {
        $release = New-Release 'v9.9.9'
        (Select-UpdateAsset $release 'Inno').Nombre | Should -Be 'Setup-Clean-IA-App-9.9.9.exe'
        (Select-UpdateAsset $release 'Msi').Nombre | Should -Be 'Setup-Clean-IA-App.msi'
        (Select-UpdateAsset $release 'Portable').Nombre | Should -Be 'CleanIAApp.exe'
        (Select-UpdateAsset $release 'Portable').Sha256 | Should -Be ('a' * 64)
    }

    It 'rechaza archivos sin SHA-256 publicado' {
        $release = [pscustomobject]@{ assets = @(New-Asset 'CleanIAApp.exe' '') }
        Select-UpdateAsset $release 'Portable' | Should -BeNullOrEmpty
    }

    It 'rechaza archivos que no vienen del repositorio' {
        $release = [pscustomobject]@{ assets = @(New-Asset 'CleanIAApp.exe' -url 'https://example.com/CleanIAApp.exe') }
        Select-UpdateAsset $release 'Portable' | Should -BeNullOrEmpty
    }
}

Describe 'Find-Update' {
    It 'no hace nada con la misma versión o una anterior' {
        (Find-Update @{ Version = '2.0.0'; Release = (New-Release 'v2.0.0') }).Estado | Should -Be 'AlDia'
        (Find-Update @{ Version = '2.0.0'; Release = (New-Release 'v1.9.9') }).Estado | Should -Be 'AlDia'
        (Find-Update @{ Version = '2.0.0'; Release = (New-Release 'v10.0.0' $true) }).Estado | Should -Be 'AlDia'
        (Find-Update @{ Version = '2.0.0'; Release = (New-Release 'ultima') }).Estado | Should -Be 'AlDia'
    }

    It 'compara versiones como números, no como texto' {
        Mock Save-UpdateFile { 'C:\descargas\CleanIAApp.exe' }
        Mock Test-UpdateSignature { }
        $result = Find-Update @{ Version = '2.9.0'; Release = (New-Release 'v2.10.0'); Exe = (Join-Path $TestDrive 'CleanIAApp.exe') }
        $result.Estado | Should -Be 'Descargada'
        $result.Version | Should -Be '2.10.0'
        $result.Tipo | Should -Be 'Portable'
        Should -Invoke Save-UpdateFile -Times 1
    }

    It 'no reintenta enseguida una versión que falló, salvo que se pida' {
        $failed = @{ Version = '9.9.9'; Fecha = (Get-Date).ToString('o') }
        (Find-Update @{ Version = '2.0.0'; Release = (New-Release 'v9.9.9'); Fallida = $failed }).Estado | Should -Be 'Omitida'
    }

    It 'sin número de versión no busca' {
        (Find-Update @{ Version = 'dev' }).Estado | Should -Be 'SinVersion'
    }
}

Describe 'Save-UpdateFile' {
    BeforeAll {
        $folder = Join-Path $TestDrive 'descarga'
        $origin = Join-Path $TestDrive 'origen.bin'
        [IO.File]::WriteAllBytes($origin, [byte[]](1..200))
        $hash = (Get-FileHash -LiteralPath $origin -Algorithm SHA256).Hash
        $url = ([Uri]$origin).AbsoluteUri
    }

    It 'guarda el archivo si coincide el SHA-256' {
        $file = Save-UpdateFile @{ Nombre = 'CleanIAApp.exe'; Url = $url; Sha256 = $hash.ToLowerInvariant() } $folder
        [IO.File]::ReadAllBytes($file).Length | Should -Be 200
    }

    It 'lo descarta si no coincide' {
        { Save-UpdateFile @{ Nombre = 'Otro.exe'; Url = $url; Sha256 = ('0' * 64) } $folder } | Should -Throw '*no coincide*'
        @(Get-ChildItem -LiteralPath $folder -Filter 'Otro.exe*').Count | Should -Be 0
    }
}

Describe 'Get-InstallKind' {
    It 'una copia suelta es portable' {
        (Get-InstallKind (Join-Path $TestDrive 'CleanIAApp.exe')).Tipo | Should -Be 'Portable'
    }

    It 'la carpeta del MSI se reconoce' {
        (Get-InstallKind (Join-Path $env:ProgramFiles 'Clean IA App\CleanIAApp.exe')).Tipo | Should -BeIn 'Msi', 'Inno'
    }
}

Describe 'Write-Json' {
    It 'vuelve a crear la carpeta si la borraron con la app abierta' {
        $file = Join-Path $TestDrive 'borrada\ajustes.json'
        Write-Json $file @{ Prueba = 1 }
        (Read-Json $file @{}).Prueba | Should -Be 1
    }
}

Describe 'Get-UpdaterScript' {
    It 'genera un script válido aunque las rutas tengan comillas' {
        $update = @{ Version = '9.9.9'; Tipo = 'Inno'; Todos = $true; Archivo = "C:\Users\O'Neil\Setup.exe" }
        $script = Get-UpdaterScript $update "C:\Program Files\Clean IA App\CleanIAApp.exe" '--bandeja' 1234
        $errors = $null
        [void][Management.Automation.Language.Parser]::ParseInput($script, [ref]$null, [ref]$errors)
        $errors.Count | Should -Be 0
        $script | Should -Not -Match '__[A-Z]+__'
        $script | Should -Match ([regex]::Escape("'C:\Users\O''Neil\Setup.exe'"))
        $script | Should -Match 'Wait-Process -Id 1234'
    }
}
