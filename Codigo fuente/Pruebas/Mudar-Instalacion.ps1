# Prueba de punta a punta, con el instalador de verdad: de «para todos los usuarios» a «solo para mi cuenta».
# Instala y desinstala, así que corre solo en las máquinas descartables de GitHub.
param([Parameter(Mandatory)][string]$Setup)
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true') { throw 'Esta prueba instala y desinstala la app: corre solo en GitHub.' }
$source = Split-Path $PSScriptRoot
. (Join-Path $source 'Motor.ps1')
$updateResultFile = Join-Path $env:RUNNER_TEMP 'resultado.json'
$Setup = (Resolve-Path $Setup).Path

function Get-Copy([string]$hive) { Get-ItemProperty -LiteralPath "${hive}:\Software\Microsoft\Windows\CurrentVersion\Uninstall\$innoAppKey" -ErrorAction SilentlyContinue }
function Assert($condition, [string]$text) { if (-not $condition) { throw "MAL: $text" }; Write-Host "bien: $text" }
function Get-Shortcut([string]$folder) { [IO.File]::Exists((Join-Path ([Environment]::GetFolderPath($folder)) 'NitroSweep PC Optimizer.lnk')) }
function Invoke-Move {
    $file = Join-Path $env:RUNNER_TEMP 'nueva.exe'; Copy-Item $Setup $file -Force
    if ([IO.File]::Exists($updateResultFile)) { [IO.File]::Delete($updateResultFile) }
    $update = @{ Version = '9.9.9'; Tipo = 'Inno'; Todos = $true; Mudar = $true; Archivo = $file; Sha256 = (Get-FileHash $file).Hash }
    $path = Join-Path $env:RUNNER_TEMP 'actualizador.ps1'
    [IO.File]::WriteAllText($path, (Get-UpdaterScript $update (Join-Path (Get-Copy 'HKLM').InstallLocation 'CleanIAApp.exe') '--bandeja' 999999), (New-Object Text.UTF8Encoding($true)))
    $run = Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$path`"" -PassThru
    if (-not $run.WaitForExit(240000)) { throw 'El actualizador no terminó en 4 minutos.' }
    Start-Sleep -Seconds 3
    $script:opened = @(Get-Process CleanIAApp -ErrorAction SilentlyContinue | ForEach-Object { $_.Path })
    Get-Process CleanIAApp -ErrorAction SilentlyContinue | Stop-Process -Force
    return (Read-Json $updateResultFile @{ Ok = $false; Mensaje = 'no dejó resultado' })
}

$process = Start-Process $Setup -ArgumentList '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /ALLUSERS /TASKS=desktopicon' -Wait -PassThru
Assert ($process.ExitCode -eq 0 -and (Get-Copy 'HKLM') -and -not (Get-Copy 'HKCU')) 'instalada para todos'
Assert (Get-Shortcut 'CommonDesktopDirectory') 'con su ícono en el escritorio de todos'
$exe = Join-Path (Get-Copy 'HKLM').InstallLocation 'CleanIAApp.exe'
$kind = Get-InstallKind $exe
Assert ($kind.Tipo -eq 'Inno' -and $kind.Todos) 'la app se reconoce instalada para todos'

# Sin poder quitar la de todos, vuelve atrás.
$key = "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\$innoAppKey"; $real = (Get-Copy 'HKLM').UninstallString
Set-ItemProperty -LiteralPath $key -Name UninstallString -Value 'C:\no-existe\unins000.exe'
$result = Invoke-Move
Set-ItemProperty -LiteralPath $key -Name UninstallString -Value $real
Assert (-not $result.Ok) "sin permiso avisa que no cambió nada: $($result.Mensaje)"
for ($wait = 0; $wait -lt 30 -and (Get-Copy 'HKCU'); $wait++) { Start-Sleep -Seconds 1 }
Assert ((Get-Copy 'HKLM') -and -not (Get-Copy 'HKCU') -and [IO.File]::Exists($exe)) 'y queda la de todos, entera'

$result = Invoke-Move
Assert $result.Ok "se mudó $($result.Mensaje)"
$mine = Get-Copy 'HKCU'
Assert ($mine -and -not (Get-Copy 'HKLM') -and -not [IO.File]::Exists($exe)) 'queda solo la de la cuenta'
$new = Join-Path $mine.InstallLocation 'CleanIAApp.exe'
Assert ([IO.File]::Exists($new) -and $new.StartsWith($env:LOCALAPPDATA, 'OrdinalIgnoreCase')) "en la carpeta de la cuenta: $new"
Assert (-not (Get-InstallKind $new).Todos) 'la próxima versión ya no necesita permiso'
Assert ((Get-Shortcut 'DesktopDirectory') -and -not (Get-Shortcut 'CommonDesktopDirectory')) 'el ícono del escritorio pasó a la cuenta'
Assert ($script:opened -contains $new) 'y se abrió la copia nueva'
