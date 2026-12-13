$ErrorActionPreference = 'Stop'

# Arma el instalador de Inno Setup (Setup-Limpiador-IA-x.y.z.exe) con el .exe ya compilado.
$version = (Get-Content -LiteralPath (Join-Path $PSScriptRoot 'version.txt') -Raw).Trim()
if ($version -notmatch '^\d+\.\d+\.\d+$') { throw "version.txt debe tener el formato 1.2.3 (tiene '$version')." }

$exe = Join-Path (Split-Path -Parent $PSScriptRoot) 'Limpiador-IA.exe'
if (-not (Test-Path -LiteralPath $exe)) { throw 'Falta Limpiador-IA.exe: ejecutá antes Compilar.ps1.' }
$exeVersion = (Get-Item -LiteralPath $exe).VersionInfo.FileVersion
if ($exeVersion -ne "$version.0") { throw "Limpiador-IA.exe es la versión $exeVersion y version.txt dice ${version}: volvé a ejecutar Compilar.ps1." }

# ISCC puede estar instalado para todos, solo para el usuario o en el PATH.
$compiler = @(
    (Get-Command ISCC.exe -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source)
    foreach ($root in 'HKCU:', 'HKLM:', 'HKLM:\SOFTWARE\WOW6432Node') {
        $key = "$root\Software\Microsoft\Windows\CurrentVersion\Uninstall\Inno Setup 6_is1"
        $location = (Get-ItemProperty -LiteralPath $key -ErrorAction SilentlyContinue).InstallLocation
        if ($location) { Join-Path $location 'ISCC.exe' }
    }
    Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 6\ISCC.exe'
    Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe'
    Join-Path $env:ProgramFiles 'Inno Setup 6\ISCC.exe'
) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
if (-not $compiler) { throw 'No encontré Inno Setup 6. Instalalo con: winget install JRSoftware.InnoSetup' }

& $compiler /Q "/DAppVersion=$version" (Join-Path $PSScriptRoot 'Limpiador-IA.iss')
if ($LASTEXITCODE) { throw "Inno Setup terminó con error ($LASTEXITCODE)." }
Get-Item -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) "Setup-Limpiador-IA-$version.exe")
