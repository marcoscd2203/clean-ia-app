# Firma los binarios con un certificado de firma de código (.pfx), si hay uno configurado.
# Variables de entorno:
#   CLEAN_FIRMA_PFX    ruta al .pfx
#   CLEAN_FIRMA_CLAVE  contraseña del .pfx
# Sin certificado no hace nada: el resto de la compilación sigue igual, sin firmar.
param([Parameter(Mandatory)][string[]]$Archivos)

$ErrorActionPreference = 'Stop'
$pfx = $env:CLEAN_FIRMA_PFX
if (-not $pfx) { Write-Host 'Sin certificado (CLEAN_FIRMA_PFX vacío): no se firma.'; return }
if (-not (Test-Path -LiteralPath $pfx)) { throw "No existe el certificado $pfx." }

$signtool = Get-Command signtool.exe -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source
if (-not $signtool) {
    $kits = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin'
    $signtool = Get-ChildItem -LiteralPath $kits -Filter signtool.exe -Recurse -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -match '\\x64\\' } | Sort-Object FullName -Descending |
        Select-Object -First 1 -ExpandProperty FullName
}
if (-not $signtool) { throw 'No encontré signtool.exe (viene con el Windows SDK).' }

foreach ($file in $Archivos) {
    $full = (Resolve-Path -LiteralPath $file).Path
    $arguments = @('sign', '/fd', 'SHA256', '/td', 'SHA256', '/tr', 'http://timestamp.digicert.com', '/f', $pfx, '/d', 'NitroSweep PC Optimizer')
    if ($env:CLEAN_FIRMA_CLAVE) { $arguments += @('/p', $env:CLEAN_FIRMA_CLAVE) }
    & $signtool @arguments $full
    if ($LASTEXITCODE) { throw "signtool no pudo firmar $full ($LASTEXITCODE)." }
    Write-Host "Firmado: $full"
}
