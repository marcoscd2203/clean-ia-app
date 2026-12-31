# Pruebas del actualizador automático (Pester 5, Windows PowerShell 5.1). No usan la red.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) {
        Add-Type -Path (Join-Path $source 'Ayudantes.cs'), (Join-Path $source 'Diagnostico.cs'), (Join-Path $source 'Herramientas.cs'), (Join-Path $source 'Guardia.cs'), (Join-Path $source 'Limpieza.cs'), (Join-Path $source 'Sugerencias.cs'), (Join-Path $source 'Ventana.cs') -ReferencedAssemblies System.Windows.Forms, System.Drawing
    }
    . (Join-Path $source 'Motor.ps1')

    function New-Asset([string]$name, [string]$digest = ('sha256:' + ('a' * 64)), [string]$url) {
        if (-not $url) { $url = "$repoUrl/releases/download/v9.9.9/$name" }
        [pscustomobject]@{ name = $name; browser_download_url = $url; digest = $digest }
    }
    function New-Release([string]$tag, [bool]$prerelease = $false) {
        [pscustomobject]@{
            tag_name = $tag; draft = $false; prerelease = $prerelease
            assets = @((New-Asset 'CleanIAApp.exe'), (New-Asset "Setup-Clean-IA-App-$($tag.TrimStart('v')).exe"), (New-Asset 'Setup-Clean-IA-App.msi'),
                (New-Asset 'firma.json' '' "$repoUrl/releases/download/$tag/firma.json"), (New-Asset 'firma.sig' '' "$repoUrl/releases/download/$tag/firma.sig"))
        }
    }

    # Una clave de prueba hace de la del autor; otra, de alguien que no es el autor.
    $script:testKey = New-Object Security.Cryptography.RSACryptoServiceProvider(2048)
    $script:testKey.PersistKeyInCsp = $false
    $script:otherKey = New-Object Security.Cryptography.RSACryptoServiceProvider(2048)
    $script:otherKey.PersistKeyInCsp = $false
    $releaseKeys = @($script:testKey.ToXmlString($false))
    # Lo que «baja» cada dirección: las firmas se arman al momento, como haría Firmar-Release.ps1.
    $script:urlData = @{}
    function Set-Signature([string]$tag, $files, $key = $script:testKey, [string]$version = $tag.TrimStart('v')) {
        $manifest = [ordered]@{ Programa = 'Clean IA App'; Version = $version; Archivos = $files }
        $bytes = (New-Object Text.UTF8Encoding($false)).GetBytes((ConvertTo-Json $manifest -Depth 4))
        $script:urlData["$repoUrl/releases/download/$tag/firma.json"] = $bytes
        $script:urlData["$repoUrl/releases/download/$tag/firma.sig"] = [Text.Encoding]::ASCII.GetBytes([Convert]::ToBase64String($key.SignData($bytes, 'SHA256')))
    }
    function Set-GoodSignature([string]$tag) {
        $version = $tag.TrimStart('v')
        Set-Signature $tag ([ordered]@{ 'CleanIAApp.exe' = ('a' * 64); "Setup-Clean-IA-App-$version.exe" = ('a' * 64); 'Setup-Clean-IA-App.msi' = ('a' * 64) })
    }
    Mock Get-UrlBytes { $data = $script:urlData[$url]; if (-not $data) { throw "(404) $url" }; ,$data }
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
        Set-GoodSignature 'v2.10.0'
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

    It 'no instala sola la versión que dejaste al volver a la anterior, pero sí una más nueva' {
        Set-GoodSignature 'v2.7.0'; Set-GoodSignature 'v2.7.1'
        Mock Save-UpdateFile { 'C:\descargas\CleanIAApp.exe' }
        Mock Test-UpdateSignature { }
        $exe = Join-Path $TestDrive 'CleanIAApp.exe'
        (Find-Update @{ Version = '2.6.0'; Release = (New-Release 'v2.7.0'); Exe = $exe; Omitida = '2.7.0' }).Estado | Should -Be 'Omitida'
        (Find-Update @{ Version = '2.6.0'; Release = (New-Release 'v2.7.1'); Exe = $exe; Omitida = '2.7.0' }).Estado | Should -Be 'Descargada'
        (Find-Update @{ Version = '2.6.0'; Release = (New-Release 'v2.7.0'); Exe = $exe; Omitida = '2.7.0'; Forzar = $true }).Estado | Should -Be 'Descargada'
    }
}

Describe 'Sin cupo en GitHub' {
    It 'arma el Release desde la página, con los archivos de la lista firmada' {
        Set-GoodSignature 'v9.9.9'
        $release = Get-DirectRelease "$repoUrl/releases/tag/v9.9.9"
        $release.tag_name | Should -Be 'v9.9.9'; @($release.assets).Count | Should -Be 5
        $asset = Select-UpdateAsset $release 'Inno'; $asset.Nombre | Should -Be 'Setup-Clean-IA-App-9.9.9.exe'; $asset.Sha256 | Should -Be ('a' * 64); $asset.Url | Should -Be "$repoUrl/releases/download/v9.9.9/Setup-Clean-IA-App-9.9.9.exe"
    }
    It 'no acepta otra firma, otra versión ni una respuesta rara' {
        Set-Signature 'v9.9.9' ([ordered]@{ 'CleanIAApp.exe' = ('a' * 64) }) $script:otherKey; { Get-DirectRelease "$repoUrl/releases/tag/v9.9.9" } | Should -Throw
        Set-Signature 'v9.9.9' ([ordered]@{ 'CleanIAApp.exe' = ('a' * 64) }) $script:testKey '9.9.8'; { Get-DirectRelease "$repoUrl/releases/tag/v9.9.9" } | Should -Throw
        foreach ($bad in '', "$repoUrl/releases", "$repoUrl/releases/tag/v9.9") { { Get-DirectRelease $bad } | Should -Throw }
    }
}

Describe 'Firma propia de los Releases' {
    BeforeEach {
        Mock Save-UpdateFile { 'C:\descargas\CleanIAApp.exe' }
        Mock Test-UpdateSignature { }
        $script:exe = Join-Path $TestDrive 'CleanIAApp.exe'
    }
    It 'instala una versión firmada por el autor' {
        Set-GoodSignature 'v3.0.0'
        (Find-Update @{ Version = '2.6.0'; Release = (New-Release 'v3.0.0'); Exe = $script:exe }).Estado | Should -Be 'Descargada'
        Should -Invoke Save-UpdateFile -Times 1
    }
    It 'rechaza un Release sin firma y no baja nada' {
        $release = New-Release 'v3.0.1'
        $release.assets = @($release.assets | Where-Object { $_.name -notlike 'firma.*' })
        { Find-Update @{ Version = '2.6.0'; Release = $release; Exe = $script:exe } } | Should -Throw '*no está firmada*'
        Should -Invoke Save-UpdateFile -Times 0
    }
    It 'rechaza una firma hecha con otra clave' {
        Set-Signature 'v3.0.2' @{ 'CleanIAApp.exe' = ('a' * 64) } $script:otherKey
        { Find-Update @{ Version = '2.6.0'; Release = (New-Release 'v3.0.2'); Exe = $script:exe } } | Should -Throw '*no es válida*'
        Should -Invoke Save-UpdateFile -Times 0
    }
    It 'rechaza una lista firmada que alguien cambió después' {
        Set-GoodSignature 'v3.0.3'
        $url = "$repoUrl/releases/download/v3.0.3/firma.json"
        $script:urlData[$url] = [Text.Encoding]::UTF8.GetBytes(([Text.Encoding]::UTF8.GetString($script:urlData[$url])).Replace('aaaa', 'bbbb'))
        { Find-Update @{ Version = '2.6.0'; Release = (New-Release 'v3.0.3'); Exe = $script:exe } } | Should -Throw '*no es válida*'
    }
    It 'rechaza la firma de otra versión puesta en este Release' {
        Set-Signature 'v3.0.4' @{ 'CleanIAApp.exe' = ('a' * 64) } $script:testKey '3.0.0'
        { Find-Update @{ Version = '2.6.0'; Release = (New-Release 'v3.0.4'); Exe = $script:exe } } | Should -Throw '*no corresponde*'
    }
    It 'rechaza un archivo distinto del que se firmó' {
        Set-Signature 'v3.0.5' @{ 'CleanIAApp.exe' = ('c' * 64) }
        { Find-Update @{ Version = '2.6.0'; Release = (New-Release 'v3.0.5'); Exe = $script:exe } } | Should -Throw '*no es el que firmó*'
        Should -Invoke Save-UpdateFile -Times 0
    }
    It 'no toma una firma que viene de otro lado' {
        Set-GoodSignature 'v3.0.6'
        $release = New-Release 'v3.0.6'
        foreach ($asset in @($release.assets | Where-Object { $_.name -like 'firma.*' })) { $asset.browser_download_url = 'https://ejemplo.com/' + $asset.name }
        { Find-Update @{ Version = '2.6.0'; Release = $release; Exe = $script:exe } } | Should -Throw '*no está firmada*'
    }
    It 'Firmar-Release.ps1 firma de forma que la app lo acepta' {
        # El mismo cálculo que el script: lista ordenada, UTF-8 sin BOM y firma en base64.
        $script = [IO.File]::ReadAllText((Join-Path (Split-Path -Parent $PSScriptRoot) 'Firmar-Release.ps1'))
        $script | Should -Match "SignData\(\`$bytes, 'SHA256'\)"
        $script | Should -Match "Programa = 'Clean IA App'; Version = \`$Version"
        $script | Should -Match "--draft=false"
    }
}

Describe 'Volver a la versión anterior' {
    BeforeEach {
        Mock Save-UpdateFile { 'C:\descargas\Setup.exe' }
        Mock Test-UpdateSignature { }
        Mock Get-InstallKind { @{ Tipo = 'Inno'; Todos = $false } }
    }
    It 'elige la anterior firmada más nueva, sin borradores ni versiones de prueba' {
        Set-GoodSignature 'v2.6.1'; Set-GoodSignature 'v2.6.0'
        $draft = New-Release 'v2.6.2'; $draft.draft = $true
        $unsigned = New-Release 'v2.5.2'; $unsigned.assets = @($unsigned.assets | Where-Object { $_.name -notlike 'firma.*' })
        $releases = @((New-Release 'v2.7.0'), $draft, (New-Release 'v2.6.3' $true), (New-Release 'v2.6.0'), (New-Release 'v2.6.1'), $unsigned)
        $result = Find-Rollback @{ Version = '2.7.0'; Releases = $releases; Exe = 'C:\x\CleanIAApp.exe' }
        $result.Estado | Should -Be 'Descargada'
        $result.Version | Should -Be '2.6.1'
        $result.Anterior | Should -BeTrue
        $result.Desde | Should -Be '2.7.0'
    }
    It 'no vuelve a una versión sin firma' {
        $unsigned = New-Release 'v2.5.2'; $unsigned.assets = @($unsigned.assets | Where-Object { $_.name -notlike 'firma.*' })
        (Find-Rollback @{ Version = '2.6.0'; Releases = @((New-Release 'v2.6.0'), $unsigned); Exe = 'C:\x\CleanIAApp.exe' }).Estado | Should -Be 'SinAnterior'
    }
    It 'con el MSI no lo intenta' {
        Mock Get-InstallKind { @{ Tipo = 'Msi'; Todos = $true } }
        (Find-Rollback @{ Version = '2.7.0'; Releases = @(New-Release 'v2.6.0'); Exe = 'C:\x\CleanIAApp.exe' }).Estado | Should -Be 'NoMsi'
    }
}

Describe 'Chequeo liviano' {
    It 'avisa solo si hay una versión más nueva' {
        $base = "$repoUrl/releases/tag/"
        Test-NewerRelease "${base}v2.10.0" '2.9.0' $null | Should -BeTrue
        Test-NewerRelease "${base}v2.9.0" '2.9.0' $null | Should -BeFalse
        Test-NewerRelease "${base}v2.8.0" '2.9.0' $null | Should -BeFalse
        Test-NewerRelease '' '2.9.0' $null | Should -BeFalse
        Test-NewerRelease "${base}v2.10.0" 'dev' $null | Should -BeFalse
    }
    It 'no avisa de la versión que dejaste al volver a la anterior' {
        $base = "$repoUrl/releases/tag/"
        Test-NewerRelease "${base}v2.7.0" '2.6.0' $null '2.7.0' | Should -BeFalse
        Test-NewerRelease "${base}v2.7.1" '2.6.0' $null '2.7.0' | Should -BeTrue
    }
    It 'no insiste con una que falló hace poco' {
        $base = "$repoUrl/releases/tag/"
        Test-NewerRelease "${base}v3.0.0" '2.9.0' @{ Version = '3.0.0'; Fecha = (Get-Date).ToString('o') } | Should -BeFalse
        Test-NewerRelease "${base}v3.0.1" '2.9.0' @{ Version = '3.0.0'; Fecha = (Get-Date).ToString('o') } | Should -BeTrue
        Test-NewerRelease "${base}v3.0.0" '2.9.0' @{ Version = '3.0.0'; Fecha = (Get-Date).AddDays(-4).ToString('o') } | Should -BeTrue
    }
}

Describe 'Pasar a una instalación solo para la cuenta' {
    BeforeEach {
        Mock Save-UpdateFile { 'C:\descargas\Setup.exe' }
        Mock Test-UpdateSignature { }
        Mock Get-InstallKind { @{ Tipo = 'Inno'; Todos = $true } }
        Set-GoodSignature 'v9.9.9'
    }
    It 'acepta la misma versión solo si se pide' {
        (Find-Update @{ Version = '9.9.9'; Release = (New-Release 'v9.9.9') }).Estado | Should -Be 'AlDia'
        $found = Find-Update @{ Version = '9.9.9'; Release = (New-Release 'v9.9.9'); Mudar = $true; Forzar = $true }
        $found.Estado | Should -Be 'Descargada'
        $found.Mudar | Should -BeTrue
        $found.Sha256 | Should -Be ('a' * 64)
    }
    It 'nunca vuelve a una versión anterior' {
        (Find-Update @{ Version = '10.0.0'; Release = (New-Release 'v9.9.9'); Mudar = $true; Forzar = $true }).Estado | Should -Be 'AlDia'
    }
}

Describe 'Cuentas de la PC' {
    BeforeAll {
        # Un registro de mentira, con carpetas de verdad en TestDrive.
        function New-Accounts([string]$name, $accounts, $hidden = @()) {
            $root = "TestRegistry:\$name"; [void](New-Item "$root\ProfileList" -Force); [void](New-Item "$root\Winlogon\SpecialAccounts\UserList" -Force)
            foreach ($account in $accounts) {
                $folder = Join-Path $TestDrive $account.Carpeta; if (-not $account.Borrada) { [void][IO.Directory]::CreateDirectory($folder) }
                [void](New-Item "$root\ProfileList\$($account.Sid)" -Force); [void](New-ItemProperty "$root\ProfileList\$($account.Sid)" -Name ProfileImagePath -Value $folder)
            }
            foreach ($one in $hidden) { [void](New-ItemProperty "$root\Winlogon\SpecialAccounts\UserList" -Name $one -Value 0 -PropertyType DWord) }
            $root
        }
        $me = @{ Sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value; Carpeta = 'yo' }; $system = @{ Sid = 'S-1-5-18'; Carpeta = 'sistema' }
    }
    It 'soy la única si no hay otra persona' {
        Test-OnlyUser (New-Accounts 'a' @($me, $system)) | Should -BeTrue
        Test-OnlyUser (New-Accounts 'b' @($me, @{ Sid = 'S-1-5-21-1-2-3-1009'; Carpeta = 'vieja'; Borrada = $true })) | Should -BeTrue
        Test-OnlyUser (New-Accounts 'c' @($me, @{ Sid = 'S-1-5-21-1-2-3-1004'; Carpeta = 'CuentaOculta' }) @('CuentaOculta')) | Should -BeTrue
    }
    It 'con otra persona, o si no se puede saber, no' {
        Test-OnlyUser (New-Accounts 'd' @($me, @{ Sid = 'S-1-5-21-1-2-3-1005'; Carpeta = 'otra' })) | Should -BeFalse
        Test-OnlyUser (New-Accounts 'e' @($me, @{ Sid = 'S-1-12-1-7-8-9-10'; Carpeta = 'trabajo' })) | Should -BeFalse
        Test-OnlyUser 'TestRegistry:\no-esta' | Should -BeFalse
    }
}

Describe 'El instalador aparte' {
    BeforeAll {
        # Corre el script de verdad, con la copia suelta: reemplaza un archivo de mentira por otro.
        function Invoke-Updater([string]$sha) {
            $exe = Join-Path $TestDrive 'instalada.cmd'; $file = Join-Path $TestDrive 'nueva.cmd'
            $updateResultFile = Join-Path $TestDrive 'resultado.json'
            [IO.File]::WriteAllText($exe, 'rem vieja'); [IO.File]::WriteAllText($file, 'rem nueva')
            if (-not $sha) { $sha = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash([IO.File]::ReadAllBytes($file))).Replace('-', '').ToLowerInvariant() }
            $script = Get-UpdaterScript @{ Version = '9.9.9'; Tipo = 'Portable'; Todos = $false; Archivo = $file; Sha256 = $sha } $exe '' 999999
            # Sin abrir nada al terminar.
            $script = $script.Substring(0, $script.LastIndexOf("if ('') {"))
            & ([scriptblock]::Create($script)) | Out-Null
            return @{ Texto = [IO.File]::ReadAllText($exe); Resultado = (Read-Json $updateResultFile $null); Queda = [IO.File]::Exists($file) }
        }
    }
    It 'reemplaza el programa si el archivo es el publicado' {
        $done = Invoke-Updater ''
        $done.Resultado.Ok | Should -BeTrue
        $done.Texto | Should -Be 'rem nueva'
        $done.Queda | Should -BeFalse
    }
    It 'no instala un archivo cambiado después de bajarlo' {
        $done = Invoke-Updater ('0' * 64)
        $done.Resultado.Ok | Should -BeFalse
        $done.Resultado.Mensaje | Should -BeLike '*cambió*'
        $done.Texto | Should -Be 'rem vieja'
    }
}

Describe 'Versión ya bajada' {
    It 'no la baja de nuevo si es la misma, y sí si no coincide' {
        $folder = Join-Path $TestDrive 'bajada'; [void][IO.Directory]::CreateDirectory($folder)
        $file = Join-Path $folder 'CleanIAApp.exe'; [IO.File]::WriteAllText($file, 'contenido')
        $hash = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash
        Mock New-WebClient { throw 'bajando' }
        Save-UpdateFile @{ Nombre = 'CleanIAApp.exe'; Url = 'http://x/'; Sha256 = $hash.ToLowerInvariant() } $folder | Should -Be $file
        { Save-UpdateFile @{ Nombre = 'CleanIAApp.exe'; Url = 'http://x/'; Sha256 = ('0' * 64) } $folder } | Should -Throw 'bajando'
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

Describe 'Get-UpdateNote' {
    It 'dice la versión y lo primero que cambió, sin pasarse de lo que muestra Windows' {
        $note = Get-UpdateNote "## 2.0.0`n- Primer cambio.`n- Segundo.`n## 1.0.0`n- Viejo." '2.0.0' $false
        $note.Titulo | Should -Be 'Me actualicé a la versión 2.0.0'
        $note.Texto | Should -Be 'Primer cambio. Tocá para ver qué cambió.'
        $long = Get-UpdateNote "## 2.0.0`n- $('palabra ' * 60)" '2.0.0' $false
        $long.Texto.Length | Should -BeLessThan 256
        $long.Titulo.Length | Should -BeLessThan 64
        (Get-UpdateNote '' '2.0.0' $false).Texto | Should -Be 'Tocá para ver qué cambió.'
        (Get-UpdateNote '' '1.0.0' $true).Titulo | Should -Be 'Volví a la versión 1.0.0'
    }
}

Describe 'Avisos de Windows al actualizar' {
    It 'dice que empieza, y si vuelve a una anterior o hace falta permiso' {
        $note = Get-UpdateStartNote @{ Version = '2.0.0' } $false
        $note.Titulo | Should -Be 'Actualizando a la versión 2.0.0…'; $note.Texto | Should -Not -Match 'permiso'
        (Get-UpdateStartNote @{ Version = '1.0.0'; Anterior = $true } $false).Titulo | Should -Be 'Volviendo a la versión 1.0.0…'
        (Get-UpdateStartNote @{ Version = '2.0.0' } $true).Texto | Should -Match 'permiso'
    }
    It 'el del final espera a que estés frente a la PC' {
        Test-UserAway | Should -Be ([Presence]::IdleSeconds() -ge 30)
        $code = [IO.File]::ReadAllText("$source\Limpiador-IA.ps1"); $tree = [Management.Automation.Language.Parser]::ParseInput($code, [ref]$null, [ref]$null)
        $tick = $tree.Find({ param($x) $x -is [Management.Automation.Language.InvokeMemberExpressionAst] -and $x.Expression.Extent.Text -eq '$UI.NoteTimer' -and $x.Member.Extent.Text -eq 'Add_Tick' }, $true).Arguments[0].ScriptBlock.Extent.Text.Trim('{', '}').Replace('$this', '$timer')
        $timer = [pscustomobject]@{ Interval = 0; Paro = 0 } | Add-Member ScriptMethod Stop { $this.Paro++ } -PassThru
        $App = @{ UpdateNote = @{ Titulo = 'T'; Texto = 'X' } }; $script:shown = 0; $script:away = $true
        function Test-DoNotDisturb { $false }; function Test-UserAway { $script:away }; function Show-Toast { $script:shown++; $true }
        . ([scriptblock]::Create($tick)); $script:shown | Should -Be 0; $App.UpdateNote | Should -Not -BeNullOrEmpty; $timer.Interval | Should -Be 2000; $timer.Paro | Should -Be 0
        $script:away = $false; . ([scriptblock]::Create($tick)); $script:shown | Should -Be 1; $App.UpdateNote | Should -BeNullOrEmpty; $timer.Paro | Should -Be 1
    }
    It 'arma un aviso válido aunque el texto tenga signos' {
        $xml = [xml](Get-ToastXml 'A & B <c>' 'Dice "hola"' $true)
        $xml.toast.visual.binding.text[0] | Should -Be 'A & B <c>'; $xml.toast.visual.binding.text[1] | Should -Be 'Dice "hola"'
        $xml.toast.launch | Should -Be 'nitrosweep:abrir'
        ([xml](Get-ToastXml 'A' 'B' $false)).toast.HasAttribute('launch') | Should -BeFalse
    }
    It 'el del final reemplaza al del principio, y se puede borrar' {
        # Con otro nombre y sin mostrarse: solo se mira que Windows lo reciba.
        $toastId = 'NitroSweep.Prueba' + [guid]::NewGuid().ToString('N'); $toastLink = $toastId.ToLowerInvariant(); $classes = 'HKCU:\Software\Classes'; $dataFolder = Join-Path $TestDrive 'avisos'
        try {
            if (-not (Show-Toast 'Empieza' 'Uno' 'version' 'C:\Con espacio\a.exe' ([Drawing.SystemIcons]::Application) 10 $true)) { Set-ItResult -Skipped -Because 'este Windows no recibe avisos'; return }
            (Get-ItemProperty "$classes\$toastLink\shell\open\command").'(default)' | Should -Be '"C:\Con espacio\a.exe"'
            [IO.File]::Exists((Get-ItemProperty "$classes\AppUserModelId\$toastId").IconUri) | Should -BeTrue
            Start-Sleep -Milliseconds 700; Show-Toast 'Termina' 'Dos' 'version' '' $null 0 $true | Should -BeTrue; Start-Sleep -Milliseconds 700
            $seen = @([Windows.UI.Notifications.ToastNotificationManager]::History.GetHistory($toastId))
            if (-not $seen.Count) { Set-ItResult -Skipped -Because 'este Windows no guarda avisos'; return }
            $seen.Count | Should -Be 1; $seen[0].Content.GetXml() | Should -Match 'Termina'
            Hide-Toast 'version'; Start-Sleep -Milliseconds 700
            @([Windows.UI.Notifications.ToastNotificationManager]::History.GetHistory($toastId) | Where-Object { $_ }).Count | Should -Be 0
        } finally { foreach ($key in "$classes\AppUserModelId\$toastId", "$classes\$toastLink") { Remove-Item -LiteralPath $key -Recurse -Force -ErrorAction SilentlyContinue } }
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
        $script | Should -Match 'Get-Process -Id 1234'
        $update.Mudar = $true; [void][Management.Automation.Language.Parser]::ParseInput((Get-UpdaterScript $update 'C:\a.exe' '' 1), [ref]$null, [ref]$errors); $errors.Count | Should -Be 0
    }

    It 'si Windows tiene ocupado el programa, espera y vuelve a probar' {
        $exe = Join-Path $TestDrive 'ocupado.exe'; [IO.File]::WriteAllText($exe, 'x')
        $script = Get-UpdaterScript @{ Version = '9.9.9'; Tipo = 'Inno'; Archivo = 'C:\nada.exe' } $exe '' 1
        $start = $script.IndexOf('function Wait-Free'); $tools = [scriptblock]::Create($script.Substring($start, $script.IndexOf('function Get-Setup') - $start))
        & {
            . $tools
            function Start-Sleep { }; $script:runs = 0; $script:busy = 2
            function Start-Process { $script:runs++; @{ ExitCode = $(if ($script:runs -le $script:busy) { 5 } else { 0 }) } }
            (Invoke-Setup @{ FilePath = 'x' } 4).ExitCode | Should -Be 0; $script:runs | Should -Be 3
            $script:runs = 0; $script:busy = 99; (Invoke-Setup @{ FilePath = 'x' } 4).ExitCode | Should -Be 5; $script:runs | Should -Be 4
            $script:runs = 0; (Invoke-Setup @{ FilePath = 'x' } 1).ExitCode | Should -Be 5; $script:runs | Should -Be 1
            # Con el archivo tomado, espera hasta el límite y sigue.
            $held = [IO.File]::Open($exe, 'Open', 'Read', 'ReadWrite'); $clock = [Diagnostics.Stopwatch]::StartNew()
            try { Wait-Free $exe 1 } finally { $held.Dispose() }
            $clock.ElapsedMilliseconds | Should -BeGreaterThan 900
            $clock.Restart(); Wait-Free $exe 20; $clock.ElapsedMilliseconds | Should -BeLessThan 5000
        }
    }

    It 'lo ocupado descansa una hora y lo demás tres días' {
        $ago = { param($hours, $busy) @{ Version = '3.0.0'; Fecha = (Get-Date).AddHours(-$hours).ToString('o'); Ocupado = $busy } }
        Test-FailedUpdate (& $ago 0.5 $true) '3.0.0' | Should -BeTrue
        Test-FailedUpdate (& $ago 2 $true) '3.0.0' | Should -BeFalse
        Test-FailedUpdate (& $ago 2 $false) '3.0.0' | Should -BeTrue
        Test-FailedUpdate (& $ago 80 $false) '3.0.0' | Should -BeFalse
        Test-FailedUpdate (& $ago 0.5 $true) '3.0.1' | Should -BeFalse
        Test-FailedUpdate $null '3.0.0' | Should -BeFalse
    }

    It 'espera a la app aunque ya se esté cerrando' {
        # La espera de verdad, sin la instalación, arrancando justo cuando el proceso termina.
        $update = @{ Version = '9.9.9'; Tipo = 'Inno'; Archivo = 'C:\nada.exe' }
        $failures = foreach ($turn in 1..12) {
            $name = 'prueba-' + [guid]::NewGuid().ToString('N')
            $signal = New-Object Threading.EventWaitHandle($false, 'ManualReset', $name)
            $code = "`$x = New-Object byte[] 100MB; for (`$i = 0; `$i -lt `$x.Length; `$i += 4096) { `$x[`$i] = 1 }; [void][Threading.EventWaitHandle]::OpenExisting('$name').Set()"
            $process = Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -EncodedCommand $([Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($code)))"
            $id = $process.Id
            $process.Dispose()
            $script = Get-UpdaterScript $update 'C:\nada\CleanIAApp.exe' '' $id
            $start = $script.IndexOf('    # Se pregunta hasta')
            $wait = [scriptblock]::Create($script.Substring($start, $script.IndexOf('    # Se vuelve a comprobar') - $start))
            if (-not $signal.WaitOne(30000)) { 'no arrancó'; continue }
            $signal.Dispose()
            Start-Sleep -Milliseconds ($turn % 4)
            try { & $wait } catch { $_.Exception.Message }
            if (Get-Process -Id $id -ErrorAction SilentlyContinue) { 'siguió sin esperar' }
        }
        @($failures) | Should -BeNullOrEmpty
    }
}
