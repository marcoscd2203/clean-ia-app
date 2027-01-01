# La bandeja y las actualizaciones en C# contra la versión de siempre (Pester 5, Windows PowerShell 5.1). Sin red, sin instalar nada y en carpetas propias.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) { Add-Type -Path (& (Join-Path $source 'Fuentes.ps1')) -ReferencedAssemblies System.Windows.Forms, System.Drawing }
    foreach ($file in 'Motor', 'Aplicaciones', 'Optimizar', 'Asistente', 'Diagnostico', 'Herramientas', 'Cuidado', 'Utiles') { . (Join-Path $source "$file.ps1") }
    # Todas las rutas de datos se mudan antes de usar nada.
    $dataFolder = Join-Path $TestDrive 'datos'; $backupFolder = Join-Path $dataFolder 'respaldos'; $aiFolder = Join-Path $dataFolder 'ia'; $aiModelFile = Join-Path $aiFolder 'modelo.json'
    foreach ($entry in @{ settingsFile = 'ajustes'; tweaksFile = 'optimizar'; learningFile = 'aprendizaje'; historyFile = 'historial'; optimizerFile = 'optimizador'; quarantineFile = 'cuarentena'; growthFile = 'crecimiento'; usageFile = 'uso' }.GetEnumerator()) { Set-Variable $entry.Key (Join-Path $dataFolder "$($entry.Value).json") }
    $logFile = Join-Path $dataFolder 'registro-limpieza.log'; $errorFile = Join-Path $dataFolder 'errores.log'; $guardFile = Join-Path $dataFolder 'guardia.txt'; $guardBack = Join-Path $dataFolder 'guardia-vuelta.txt'; $useFile = Join-Path $dataFolder 'uso-real.txt'
    $App = @{}
    function New-Table([hashtable]$from) { $made = [Collections.Hashtable]::new([StringComparer]::CurrentCultureIgnoreCase); foreach ($key in $from.Keys) { $made[$key] = $from[$key] }; $made }

    # Una clave de prueba hace de la del autor; otra, de alguien que no es el autor.
    $script:mine = New-Object Security.Cryptography.RSACryptoServiceProvider(2048); $script:mine.PersistKeyInCsp = $false
    $script:other = New-Object Security.Cryptography.RSACryptoServiceProvider(2048); $script:other.PersistKeyInCsp = $false
    $site = [Updates]::Site; $script:web = New-Object 'Collections.Generic.Dictionary[string,byte[]]'; $script:saved = New-Object 'Collections.Generic.List[string]'
    $good = [Text.Encoding]::ASCII.GetBytes('programa nuevo'); $sha = [Security.Cryptography.SHA256]::Create(); $hash = [BitConverter]::ToString($sha.ComputeHash($good)).Replace('-', '').ToLowerInvariant()
    function Get-Names([string]$version) { 'CleanIAApp.exe', "Setup-Clean-IA-App-$version.exe", 'Setup-Clean-IA-App.msi' }
    function Set-Sign([string]$version, $files, $key = $script:mine, [string]$says = $version, [string]$program = 'Clean IA App') {
        $bytes = (New-Object Text.UTF8Encoding($false)).GetBytes((ConvertTo-Json ([ordered]@{ Programa = $program; Version = $says; Archivos = $files }) -Depth 4))
        $script:web["$site/releases/download/v$version/firma.json"] = $bytes; $script:web["$site/releases/download/v$version/firma.sig"] = [Text.Encoding]::ASCII.GetBytes([Convert]::ToBase64String($key.SignData($bytes, 'SHA256')))
    }
    function Set-Good([string]$version) { $files = [ordered]@{}; foreach ($name in Get-Names $version) { $files[$name] = $hash }; Set-Sign $version $files }
    function New-Item_([string]$version, [bool]$pre = $false, [bool]$draft = $false, [bool]$signed = $true, [string]$from = "$site/releases/download/v$version") {
        $assets = @(foreach ($name in Get-Names $version) { @{ name = $name; browser_download_url = "$from/$name"; digest = "sha256:$hash" } }); if ($signed) { $assets += @{ name = 'firma.json'; browser_download_url = "$from/firma.json" }, @{ name = 'firma.sig'; browser_download_url = "$from/firma.sig" } }
        [Updates]::Parse([Data]::Parse((ConvertTo-Json @{ tag_name = "v$version"; draft = $draft; prerelease = $pre; body = 'Novedades'; assets = $assets } -Depth 5)))
    }
    function New-Updates([string]$kind = 'Portable', [bool]$all = $false) {
        $made = [Updates]::new((Join-Path $dataFolder "act-$kind")); $made.Keys = [string[]]@($script:mine.ToXmlString($false)); $web = $script:web; $saved = $script:saved; $body = $good
        $made.Bytes = [Func[string, byte[]]] { param($url) if (-not $web.ContainsKey($url)) { throw "(404) $url" }; , $web[$url] }.GetNewClosure(); $made.Save_ = [Action[string, string]] { param($url, $file) $saved.Add($url); [IO.File]::WriteAllBytes($file, $body) }.GetNewClosure()
        $answer = [InstallKind]::new(); $answer.Kind = $kind; $answer.All = $all; $made.KindOf = [Func[string, InstallKind]] { param($exe) $answer }.GetNewClosure(); $made
    }
    function New-Ask([string]$version, [string]$skipped = '', $failed = $null, [bool]$force = $false, [bool]$move = $false) { $ask = [UpdateAsk]::new(); $ask.Version = $version; $ask.Exe = Join-Path $TestDrive 'no-esta.exe'; $ask.Skipped = $skipped; if ($failed) { $ask.Failed = New-Table $failed }; $ask.Force = $force; $ask.Move = $move; $ask }
}

Describe 'La bandeja y las actualizaciones en C#' {
    BeforeEach { if ([IO.Directory]::Exists($dataFolder)) { [IO.Directory]::Delete($dataFolder, $true) }; [void][IO.Directory]::CreateDirectory($dataFolder); $script:web.Clear(); $script:saved.Clear() }

Context 'Qué versión instala' {
    It 'usa la misma dirección y la misma clave que la versión de siempre' { [Updates]::Site | Should -Be $repoUrl; ([Updates]::new($dataFolder)).Keys | Should -Be @($releaseKeys) }
    It 'elige el archivo de cada instalación, y ninguno sin huella o de otro lado' {
        $one = New-Item_ '9.9.9'; [Updates]::Pick($one, 'Inno').Name | Should -Be 'Setup-Clean-IA-App-9.9.9.exe'; [Updates]::Pick($one, 'Msi').Name | Should -Be 'Setup-Clean-IA-App.msi'; [Updates]::Pick($one, 'Portable').Name | Should -Be 'CleanIAApp.exe'
        [Updates]::Pick((New-Item_ '9.9.9' -from 'https://example.com/x'), 'Portable') | Should -BeNullOrEmpty; $one.Files | ForEach-Object { $_.Hash = '' }; [Updates]::Pick($one, 'Portable') | Should -BeNullOrEmpty
    }
    It 'compara como números y no baja la misma, una anterior ni una de prueba' {
        $by = New-Updates; foreach ($pair in @('2.0.0', $false), @('1.9.9', $false), @('10.0.0', $true)) { $by.Find((New-Ask '2.0.0'), (New-Item_ $pair[0] $pair[1])).State | Should -Be 'AlDia' }; $script:saved.Count | Should -Be 0
        Set-Good '2.10.0'; $done = $by.Find((New-Ask '2.9.0'), (New-Item_ '2.10.0')); $done.State | Should -Be 'Descargada'; $done.Version | Should -Be '2.10.0'; $done.Kind | Should -Be 'Portable'; $done.Hash | Should -Be $hash; [IO.File]::ReadAllBytes($done.File) | Should -Be $good
        [void]$by.Find((New-Ask '2.9.0'), (New-Item_ '2.10.0')); $script:saved.Count | Should -Be 1 -Because 'ya estaba bajada'; $by.Find((New-Ask 'dev'), (New-Item_ '2.10.0')).State | Should -Be 'SinVersion'
    }
    It 'respeta la que falló y la que dejaste, salvo que lo pidas' {
        Set-Good '2.7.0'; Set-Good '2.7.1'; $by = New-Updates; $failed = @{ Version = '2.7.0'; Fecha = (Get-Date).ToString('o') }
        $by.Find((New-Ask '2.6.0' '' $failed), (New-Item_ '2.7.0')).State | Should -Be 'Omitida'; $by.Find((New-Ask '2.6.0' '2.7.0'), (New-Item_ '2.7.0')).State | Should -Be 'Omitida'
        $by.Find((New-Ask '2.6.0' '2.7.0'), (New-Item_ '2.7.1')).State | Should -Be 'Descargada'; $by.Find((New-Ask '2.6.0' '2.7.0' $failed $true), (New-Item_ '2.7.0')).State | Should -Be 'Descargada'
    }
    It 'avisa y descansa igual que el motor' {
        $base = "$site/releases/tag/"; foreach ($place in "${base}v2.10.0", "${base}v2.9.0", "${base}v2.8.0", '', "${base}v2.7.0") { foreach ($now in '2.9.0', '2.6.0') { foreach ($skip in '', '2.7.0') { foreach ($hours in 0.5, 2, 80) { foreach ($busy in $true, $false) {
            $failed = @{ Version = '2.10.0'; Fecha = (Get-Date).AddHours(-$hours).ToString('o'); Ocupado = $busy }; [Updates]::Newer($place, $now, (New-Table $failed), $skip) | Should -Be ([bool](Test-NewerRelease $place $now $failed $skip)) -Because "$place $now $skip $hours $busy"; [Updates]::Failed((New-Table $failed), '2.10.0') | Should -Be ([bool](Test-FailedUpdate $failed '2.10.0'))
        } } } } }
    }
    It 'vuelve a la anterior firmada más nueva; con el MSI no' {
        Set-Good '2.6.1'; Set-Good '2.6.0'; $all = [Collections.Generic.List[Release]]@((New-Item_ '2.7.0'), (New-Item_ '2.6.2' -draft $true), (New-Item_ '2.6.3' $true), (New-Item_ '2.6.0'), (New-Item_ '2.6.1'), (New-Item_ '2.6.5' -signed $false))
        $done = (New-Updates 'Inno').FindBack((New-Ask '2.7.0'), $all); $done.State | Should -Be 'Descargada'; $done.Version | Should -Be '2.6.1'; $done.Back | Should -BeTrue; $done.From | Should -Be '2.7.0'
        (New-Updates 'Msi' $true).FindBack((New-Ask '2.7.0'), $all).State | Should -Be 'NoMsi'; (New-Updates).FindBack((New-Ask '2.6.0'), $all).State | Should -Be 'SinAnterior'
    }
    It 'para pasar a tu cuenta acepta la misma versión, nunca una anterior' {
        Set-Good '9.9.9'; $by = New-Updates 'Inno' $true; $by.Find((New-Ask '9.9.9'), (New-Item_ '9.9.9')).State | Should -Be 'AlDia'; $done = $by.Find((New-Ask '9.9.9' '' $null $true $true), (New-Item_ '9.9.9')); $done.State | Should -Be 'Descargada'; $done.Move | Should -BeTrue
        $by.Find((New-Ask '10.0.0' '' $null $true $true), (New-Item_ '9.9.9')).State | Should -Be 'AlDia'
    }
}

Context 'La firma del autor' {
    It 'sin firma, con otra clave, cambiada, de otra versión, de otro programa o de otro archivo, no baja nada' {
        $by = New-Updates; { $by.Find((New-Ask '2.6.0'), (New-Item_ '3.0.1' -signed $false)) } | Should -Throw '*no está firmada*'
        $files = @{ 'CleanIAApp.exe' = $hash }; Set-Sign '3.0.2' $files $script:other; { $by.Find((New-Ask '2.6.0'), (New-Item_ '3.0.2')) } | Should -Throw '*no es válida*'
        Set-Good '3.0.3'; $url = "$site/releases/download/v3.0.3/firma.json"; $script:web[$url] = [Text.Encoding]::UTF8.GetBytes([Text.Encoding]::UTF8.GetString($script:web[$url]).Replace($hash, 'b' * 64)); { $by.Find((New-Ask '2.6.0'), (New-Item_ '3.0.3')) } | Should -Throw '*no es válida*'
        Set-Sign '3.0.4' $files $script:mine '3.0.0'; { $by.Find((New-Ask '2.6.0'), (New-Item_ '3.0.4')) } | Should -Throw '*no corresponde*'; Set-Sign '3.0.4' $files $script:mine '3.0.4' 'Otro'; { $by.Find((New-Ask '2.6.0'), (New-Item_ '3.0.4')) } | Should -Throw '*no corresponde*'
        Set-Sign '3.0.5' @{ 'CleanIAApp.exe' = 'c' * 64 }; { $by.Find((New-Ask '2.6.0'), (New-Item_ '3.0.5')) } | Should -Throw '*no es el que firmó*'; $script:saved.Count | Should -Be 0
    }
    It 'si lo que bajó no es lo firmado, lo borra' {
        $by = New-Updates; Set-Sign '3.1.0' @{ 'CleanIAApp.exe' = 'd' * 64 }; $one = New-Item_ '3.1.0'; $one.Files | Where-Object Name -eq 'CleanIAApp.exe' | ForEach-Object { $_.Hash = 'd' * 64 }
        { $by.Find((New-Ask '2.6.0'), $one) } | Should -Throw '*no coincide*'; @([IO.Directory]::GetFiles($by.Place)).Count | Should -Be 0
    }
    It 'sin cupo en GitHub arma lo mismo desde la página, con la misma exigencia' {
        Set-Good '9.9.9'; $by = New-Updates; $one = $by.Direct("$site/releases/tag/v9.9.9"); $one.Files.Count | Should -Be 5; [Updates]::Pick($one, 'Inno').Hash | Should -Be $hash; $by.Find((New-Ask '2.0.0'), $one).State | Should -Be 'Descargada'
        Set-Sign '9.9.9' @{ 'CleanIAApp.exe' = $hash } $script:other; { $by.Direct("$site/releases/tag/v9.9.9") } | Should -Throw; foreach ($bad in '', "$site/releases", "$site/releases/tag/v9.9") { { $by.Direct($bad) } | Should -Throw }
    }
    It 'lee la firma de Windows igual que el motor' { foreach ($file in "$env:SystemRoot\explorer.exe", (Join-Path $source 'Motor.ps1')) { $sign = Get-AuthenticodeSignature $file; if ($sign.SignatureType -eq 'Catalog') { continue }; [Updates]::Certificate($file) | Should -Be $(if ($sign.Status -eq 'Valid') { $sign.SignerCertificate.Thumbprint } else { '' }) } }
}

Context 'El instalador aparte' {
    BeforeAll { function New-Update_([string]$kind, [string]$file, [string]$sum = $hash) { $one = [Update]::new(); $one.Version = '9.9.9'; $one.Kind = $kind; $one.File = $file; $one.Hash = $sum; $one } }
    It 'el guion es el mismo que el del motor' {
        foreach ($kind in 'Inno', 'Msi', 'Portable') { foreach ($all in $true, $false) { foreach ($move in $true, $false) {
            $one = New-Update_ $kind "C:\Users\O'Neil\Setup.exe"; $one.All = $all; $one.Move = $move; $mine = ([Updates]::new($dataFolder)).Script($one, 'C:\Program Files\Clean IA App\CleanIAApp.exe', '--bandeja', 1234)
            $updateResultFile = Join-Path $dataFolder 'actualizacion\resultado.json'; $old = Get-UpdaterScript @{ Version = '9.9.9'; Tipo = $kind; Todos = $all; Archivo = $one.File; Sha256 = $hash; Mudar = $move } 'C:\Program Files\Clean IA App\CleanIAApp.exe' '--bandeja' 1234
            $mine.Replace("`r`n", "`n").Trim() | Should -Be $old.Replace("`r`n", "`n").Trim()
        } } }
    }
    It 'reemplaza el programa solo si el archivo es el publicado, y deja dicho cómo le fue' {
        foreach ($case in @($hash, $true), @(('0' * 64), $false)) {
            $exe = Join-Path $TestDrive 'instalada.cmd'; $file = Join-Path $TestDrive 'nueva.cmd'; [IO.File]::WriteAllText($exe, 'rem vieja'); [IO.File]::WriteAllBytes($file, $good); $by = [Updates]::new($dataFolder); [void][IO.Directory]::CreateDirectory($by.Place)
            $code = $by.Script((New-Update_ 'Portable' $file $case[0]), $exe, '', 999999); $code = $code.Substring(0, $code.LastIndexOf("if ('') {")); & ([scriptblock]::Create($code)) | Out-Null
            $end = $by.Outcome(); $end.Ok | Should -Be $case[1]; $end.Version | Should -Be '9.9.9'; [IO.File]::ReadAllText($exe) | Should -Be $(if ($case[1]) { 'programa nuevo' } else { 'rem vieja' }); $by.Outcome() | Should -BeNullOrEmpty -Because 'se lee una sola vez'
        }
        [IO.File]::ReadAllText($logFile) | Should -Match 'instalada'
    }
    It 'sabe cómo está instalada, igual que el motor' { foreach ($exe in (Join-Path $TestDrive 'CleanIAApp.exe'), (Join-Path $env:ProgramFiles 'Clean IA App\CleanIAApp.exe')) { $new = [Updates]::Installed($exe); $old = Get-InstallKind $exe; "$($new.Kind)|$($new.All)" | Should -Be "$($old.Tipo)|$([bool]$old.Todos)" }; [Updates]::OnlyUser() | Should -Be ([bool](Test-OnlyUser)) }
}

Context 'Cuántas PC tienen cada versión' {
    It 'avisa una vez por día y al cambiar de versión, siempre con el mismo código y nada más' {
        $by = [Updates]::new($dataFolder); $sent = New-Object 'Collections.Generic.List[string]'; $by.Tell = [Action[string, string]] { param($url, $text) $sent.Add("$url|$text") }.GetNewClosure(); $now = Get-Date
        $by.CountDue('dev', $now) | Should -BeFalse; $by.CountDue('2.0.0', $now) | Should -BeTrue; $by.Count('2.0.0', $now); $by.CountDue('2.0.0', $now) | Should -BeFalse; $by.CountDue('2.0.1', $now) | Should -BeTrue; $by.CountDue('2.0.0', $now.AddDays(1)) | Should -BeTrue; $by.Count('2.0.1', $now)
        $one, $two = @($sent | ForEach-Object { $url, $text = $_ -split '\|', 2; $url | Should -Be ([Assistant]::Server + '/v1/version'); ConvertFrom-Json $text }); $one.codigo | Should -Match '^[0-9a-f]{32}$'; $two.codigo | Should -Be $one.codigo; $two.version | Should -Be '2.0.1'; @($one.PSObject.Properties.Name | Sort-Object) | Should -Be @('codigo', 'version')
    }
    It 'las máquinas de prueba no cuentan como una PC' {
        $before = $env:CI; try { $env:CI = 'true'; [Updates]::Testing | Should -BeTrue; $env:CI = $null; [Updates]::Testing | Should -BeFalse } finally { $env:CI = $before }
        Get-Content (Join-Path (Split-Path -Parent $PSScriptRoot) 'VentanaActualizar.cs') -Raw | Should -Match '!Live \|\| Updates\.Testing'
    }
    It 'si no llega, vuelve a probar, y no viaja con los ajustes' {
        $by = [Updates]::new($dataFolder); $by.Tell = [Action[string, string]] { throw 'sin internet' }; { $by.Count('2.0.0', (Get-Date)) } | Should -Throw; $by.CountDue('2.0.0', (Get-Date)) | Should -BeTrue; [Options]::Read($dataFolder)['ContarVersion'] | Should -BeTrue
        $by.Tell = [Action[string, string]] { }; $by.Count('2.0.0', (Get-Date)); $out = Join-Path $TestDrive 'exp.json'; [Preferences]::Export($dataFolder, $out); [IO.File]::ReadAllText($out) | Should -Not -Match 'Codigo'
    }
}

Context 'Los avisos' {
    It 'el de Windows es el mismo' { foreach ($opens in $true, $false) { foreach ($text in 'Dice "hola"', '', "A & B <c> 'd'") { ([xml][Toast]::Xml('A & B <c>', $text, $opens)).OuterXml | Should -Be ([xml](Get-ToastXml 'A & B <c>' $text $opens)).OuterXml } } }
    It 'el del final cuenta lo primero que cambió' {
        $news = "## 2.0.0`n- Primer cambio.`n- Segundo.`n## 1.0.0`n- Viejo."; foreach ($case in @($news, '2.0.0', $false), @("## 2.0.0`n- $('palabra ' * 60)", '2.0.0', $false), @('', '2.0.0', $false), @('', '1.0.0', $true)) { $old = Get-UpdateNote $case[0] $case[1] $case[2]; [Updates]::Done($case[0], $case[1], $case[2]) -join '|' | Should -Be "$($old.Titulo)|$($old.Texto)" }
    }
    It 'del disco que se llena avisa una vez por semana y a menos de 30 días' {
        $now = Get-Date; $rows = @(for ($i = 20; $i -ge 0; $i -= 2) { @{ Fecha = $now.AddDays(-$i).ToString('o'); Libre = @{ 'C:\' = 20GB + $i * 1GB } } }); $data = New-Table @{ Muestras = $rows; Liberado = @() }; $history = [HistoryData]::new($data)
        [Watchman]::FullDisk($history, (New-Table @{}), 'C:\', 20GB, $now)[0] | Should -Match '^El disco C: se llena en \d+ días$'; [Watchman]::FullDisk($history, (New-Table @{ UltimoAvisoDisco = $now.AddDays(-2).ToString('o') }), 'C:\', 20GB, $now) | Should -BeNullOrEmpty; [Watchman]::FullDisk($history, (New-Table @{ UltimoAvisoDisco = $now.AddDays(-8).ToString('o') }), 'C:\', 20GB, $now) | Should -Not -BeNullOrEmpty; [Watchman]::FullDisk($history, (New-Table @{}), 'C:\', 900GB, $now) | Should -BeNullOrEmpty
    }
    It 'el del mes no sale la primera vez' {
        $now = Get-Date; $data = New-Table @{ Muestras = @(); Liberado = @(@{ Fecha = $now.AddMonths(-1).ToString('o'); Bytes = 3GB; Origen = 'Manual' }) }; $history = [HistoryData]::new($data)
        [Watchman]::Month($history, (New-Table @{}), $now) | Should -BeNullOrEmpty; $made = [Watchman]::Month($history, (New-Table @{ UltimoResumenMensual = 'x' }), $now); $made[1] | Should -Match '^Liberé 3'; $made[2] | Should -Be 'Historial'
    }
}

Context 'Lo que se mide solo' {
    It 'la foto de lo que creció se guarda y se compara como en el motor' {
        $box = Join-Path $TestDrive 'crece'; [void][IO.Directory]::CreateDirectory("$box\a"); [IO.File]::WriteAllBytes("$box\a\x", (New-Object byte[] 5000)); $places = [Collections.Generic.List[string]]@("$box\a", "$box\no-esta")
        [Watchman]::GrowthDue($dataFolder, (Get-Date)) | Should -BeTrue; [Watchman]::Growth($dataFolder, $places); [Watchman]::GrowthDue($dataFolder, (Get-Date)) | Should -BeFalse; Test-GrowthDue | Should -BeFalse; Get-Growth | Should -BeNullOrEmpty
        $data = Read-Json $growthFile @{}; $data.Actual.Fecha = (Get-Date).AddDays(-8).ToString('o'); Write-Json $growthFile $data; [Watchman]::GrowthDue($dataFolder, (Get-Date)) | Should -BeTrue; [IO.File]::WriteAllBytes("$box\a\x", (New-Object byte[] 9000)); [Watchman]::Growth($dataFolder, $places); $seen = Get-Growth 1; @($seen.Carpetas).Count | Should -Be 1; $seen.Carpetas[0].Creció | Should -Be 4000
    }
    It 'mira las mismas carpetas' { @([Watchman]::GrowthFolders($dataFolder) | Sort-Object) | Should -Be @(Get-GrowthFolders | Sort-Object) }
}

Context 'El pase al guardián' {
    It 'se va cuando se iría la de siempre' {
        foreach ($visible in $true, $false) { foreach ($busy in $true, $false) { foreach ($hidden in 1, 2, 4.5, 6, 130) { foreach ($opened in $true, $false) { foreach ($first in $true, $false) { foreach ($chat in $true, $false) { foreach ($tight in $true, $false) {
            [Watchman]::RelayDue($visible, $busy, $false, $hidden, $opened, $first, $chat, $tight) | Should -Be ([bool](Test-RelayDue @{ Visible = $visible; Ocupada = $busy; Pendiente = $false; Oculta = $hidden; SeAbrio = $opened; Primera = $first; Charla = $chat; Justa = $tight }))
        } } } } } } }
    }
    It 'le deja escrito lo mismo que el motor' {
        $save = @{ OptimizarSolo = $true; DormirFondo = $true; CerrarSinUso = $true; ModoJuego = $true; MirarPicos = $true; AtajoGlobal = $true; NoMolestar = $true; VigilarInstalaciones = $true; JuegosSi = @('C:\a.exe', 'C:\b.exe'); JuegosNo = @('C:\c.exe'); PanelTeclas = $true; TeclaActivar = 131148; Limitados = @(@{ Proceso = 'uno'; Ruta = 'C:\uno.exe' }) }
        foreach ($some in $save, @{ OptimizarSolo = $false; DormirFondo = $false; CerrarSinUso = $true }) {
            Save-Settings $some; $now = [DateTime]'2026-03-04 05:06:07'; Save-GuardState '9.9.9' @{ control = @('5'); visto = @('a', "b`nc") } $now; $old = @([IO.File]::ReadAllLines($guardFile) | Sort-Object); $extra = New-Object 'Collections.Generic.Dictionary[string,Collections.Generic.IEnumerable[string]]'; $extra['control'] = [string[]]@('5'); $extra['visto'] = [string[]]@('a', "b`nc")
            [Watchman]::Hand($dataFolder, '9.9.9', [Options]::Read($dataFolder), '', $extra, $now); @([IO.File]::ReadAllLines($guardFile) | Sort-Object) -join "`n" | Should -Be ($old -join "`n")
        }
    }
    It 'despierta a la completa solo cuando puede tocar algo' {
        $now = Get-Date; $from = { [Math]::Round(([Watchman]::IdleFrom($dataFolder, [Options]::Read($dataFolder), $now) - $now).TotalDays, 2) }; $save = { param($days, $auto = $true, $space = 0) Save-Settings @{ OptimizarSolo = $false; AutoLimpieza = $auto; UmbralGB = $space; UltimaAutoLimpieza = $(if ($null -ne $days) { $now.AddDays(-$days).ToString('o') }) } }
        # Ya limpió hace tres días y no hay apuro: recién a la semana. Antes la despertaba cada tres horas.
        & $save 3; & $from | Should -Be 4; & $save 9; & $from | Should -Be 0.12; & $save $null; & $from | Should -Be 0.12; & $save 3 $false; & $from | Should -Be 30
        # Con poco lugar o con basura junta, al día siguiente.
        & $save 0.5 $true 900000; & $from | Should -Be 0.5; & $save 0.5; Write-Json (Join-Path $dataFolder 'limpiador.json') @{ Basura = @{ Fecha = $now.ToString('o'); Bytes = 20GB }; Caches = @{} }; & $from | Should -Be 0.5
        Save-Settings @{ OptimizarSolo = $true; AutoLimpieza = $false }; & $from | Should -Be 0.12
    }
    It 'recibe lo que vio, una sola vez, y lo guarda donde lo lee el motor' {
        $ticks = (Get-Date).AddHours(-1).Ticks; $all = [Collections.Generic.List[string]]@("motivo`tcontrol`t", "abierto`t$ticks`tC:\Ejemplo\uno.exe", "abierto`t$ticks`tC:\Ejemplo\dos.exe", "libre`t$ticks`tC:\=5000;D:\=7000")
        $made = foreach ($who in 'motor', 'C#') {
            Remove-Item $usageFile, $historyFile -ErrorAction SilentlyContinue; [GuardFile]::Write($guardBack, $all); if ($who -eq 'motor') { Import-GuardBack (Read-GuardBack) } else { $back = [Watchman]::Back($dataFolder); [IO.File]::Exists($guardBack) | Should -BeFalse; [Watchman]::Back($dataFolder) | Should -BeNullOrEmpty; [Watchman]::Import($dataFolder, $back, '9.9.9') }
            $use = Read-Json $usageFile @{}; $free = Read-Json $historyFile @{}; "$(@($use.Apps.Keys | Sort-Object | ForEach-Object { "$_=$(ConvertTo-Json $use.Apps[$_] -Compress)" }) -join ';')|$(@($free.Muestras).Count)|$(@($free.Muestras)[-1].Libre['C:\'])|$(@($free.Muestras)[-1].Libre['D:\'])"
        }
        $made[0] | Should -Match 'uno\.exe'; ($made[1] -replace '\s') | Should -Be ($made[0] -replace '\s'); [IO.File]::Exists($errorFile) | Should -BeFalse
    }
    It 'la carga de esas horas se suma al cuaderno' {
        $ticks = (Get-Date).Ticks; $lines = [Collections.Generic.List[string]]@("carga`t$ticks`t0`tuno`t55`t3", "cargap`tdos`tDos`tC:\Ejemplo\dos.exe`t1`t12.5`t0", "carga`t$ticks`t1`t`t60`t2"); $back = New-Object 'Collections.Generic.Dictionary[string,Collections.Generic.List[string]]'; $back['renglones'] = $lines; [Watchman]::ImportLoad([LoadDiary]::Read($dataFolder), $back) | Should -Be 2
    }
    It 'una sola copia a la vez' {
        $name = 'Local\NitroPrueba' + [guid]::NewGuid().ToString('N'); $one = [Watchman]::Only($name); try { $one.WaitOne(0) | Should -BeTrue; $job = [PowerShell]::Create().AddScript({ param($n) $two = [Threading.Mutex]::OpenExisting($n); $got = $two.WaitOne(0); if ($got) { $two.ReleaseMutex() }; $two.Dispose(); $got }).AddArgument($name); $job.Invoke()[0] | Should -BeFalse; $job.Dispose() } finally { $one.ReleaseMutex(); $one.Dispose() }
        $signal = [Watchman]::Signal($name + 'S'); $same = [Watchman]::Signal($name + 'S'); try { [void]$signal.Set(); $same.WaitOne(0) | Should -BeTrue; $same.WaitOne(0) | Should -BeFalse } finally { $signal.Dispose(); $same.Dispose() }
    }
}
}
