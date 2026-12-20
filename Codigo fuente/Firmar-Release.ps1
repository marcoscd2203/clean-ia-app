# Firma un Release de GitHub con la clave propia y lo publica. Corre en la PC del autor, nunca en GitHub:
# así, quien entre a la cuenta de GitHub no puede publicar una versión que las apps instaladas acepten.
#
#   .\Firmar-Release.ps1 -CrearClave        La primera vez: crea la clave y muestra la parte pública para Motor.ps1.
#   .\Firmar-Release.ps1 -Version 2.6.0     Firma el borrador v2.6.0 que armó GitHub Actions y lo publica.
#
# La clave privada queda en %USERPROFILE%\.clean-ia-app. Respaldala fuera de esta PC: si se pierde, las apps
# instaladas ya no aceptan versiones nuevas y hay que reinstalarlas a mano.
param(
    [string]$Version,
    [switch]$CrearClave,
    [switch]$SinPublicar,
    [string]$Clave = (Join-Path $env:USERPROFILE '.clean-ia-app\clave-releases.xml'),
    [string]$Repo = 'marcoscd2203/clean-ia-app'
)
$ErrorActionPreference = 'Stop'

if ($CrearClave) {
    if ([IO.File]::Exists($Clave)) { throw "Ya hay una clave en $Clave. No la piso: si la reemplazás, las apps instaladas dejan de aceptar versiones." }
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Clave))
    $rsa = New-Object Security.Cryptography.RSACryptoServiceProvider(3072)
    try {
        $rsa.PersistKeyInCsp = $false
        [IO.File]::WriteAllText($Clave, $rsa.ToXmlString($true), (New-Object Text.UTF8Encoding($false)))
        $public = $rsa.ToXmlString($false)
    } finally { $rsa.Dispose() }
    # Solo esta cuenta puede leerla.
    $acl = New-Object Security.AccessControl.FileSecurity
    $acl.SetAccessRuleProtection($true, $false)
    $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule([Security.Principal.WindowsIdentity]::GetCurrent().User, 'FullControl', 'Allow')))
    Set-Acl -LiteralPath $Clave -AclObject $acl
    Write-Output "Clave creada en $Clave. Respaldala fuera de esta PC."
    Write-Output "Parte pública, para `$releaseKeys en Motor.ps1:"
    Write-Output $public
    return
}

if ($Version -notmatch '^\d+\.\d+\.\d+$') { throw 'Indicá la versión, por ejemplo -Version 2.6.0.' }
if (-not [IO.File]::Exists($Clave)) { throw "No encuentro la clave en $Clave." }
$tag = "v$Version"
$info = gh release view $tag --repo $Repo --json isDraft,assets | ConvertFrom-Json
if ($LASTEXITCODE -or -not $info) { throw "No existe el Release $tag." }

$work = Join-Path ([IO.Path]::GetTempPath()) ("firma-$tag-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
[void][IO.Directory]::CreateDirectory($work)
try {
    $names = @($info.assets | ForEach-Object name | Where-Object { $_ -notin 'firma.json', 'firma.sig' })
    if (-not $names.Count) { throw "El Release $tag no tiene archivos para firmar." }
    foreach ($name in $names) {
        gh release download $tag --repo $Repo --dir $work --pattern $name --clobber
        if ($LASTEXITCODE) { throw "No pude bajar $name." }
    }
    $files = [ordered]@{}
    foreach ($name in ($names | Sort-Object)) {
        $sha = [Security.Cryptography.SHA256]::Create()
        $stream = [IO.File]::OpenRead((Join-Path $work $name))
        try { $files[$name] = [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '').ToLowerInvariant() } finally { $stream.Dispose(); $sha.Dispose() }
    }
    # «Programa» conserva el nombre viejo: las versiones instaladas lo comprueban antes de aceptar la actualización.
    $manifest = [ordered]@{ Programa = 'Clean IA App'; Version = $Version; Fecha = (Get-Date).ToUniversalTime().ToString('o'); Archivos = $files }
    $bytes = (New-Object Text.UTF8Encoding($false)).GetBytes((ConvertTo-Json $manifest -Depth 4))
    $rsa = New-Object Security.Cryptography.RSACryptoServiceProvider
    try {
        $rsa.PersistKeyInCsp = $false
        $rsa.FromXmlString([IO.File]::ReadAllText($Clave))
        $signature = $rsa.SignData($bytes, 'SHA256')
    } finally { $rsa.Dispose() }
    [IO.File]::WriteAllBytes((Join-Path $work 'firma.json'), $bytes)
    [IO.File]::WriteAllText((Join-Path $work 'firma.sig'), [Convert]::ToBase64String($signature), [Text.Encoding]::ASCII)
    gh release upload $tag (Join-Path $work 'firma.json') (Join-Path $work 'firma.sig') --repo $Repo --clobber
    if ($LASTEXITCODE) { throw 'No pude subir la firma.' }
    Write-Output "Firmé $($files.Count) archivos de ${tag}."
    if (-not $SinPublicar -and $info.isDraft) {
        gh release edit $tag --repo $Repo --draft=false --latest
        if ($LASTEXITCODE) { throw 'No pude publicar el Release.' }
        Write-Output "Publiqué ${tag}: las apps instaladas lo toman en unos 5 minutos."
    }
} finally { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
