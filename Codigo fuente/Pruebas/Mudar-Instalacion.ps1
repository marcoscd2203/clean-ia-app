# Prueba de punta a punta, con el instalador de verdad: de «para todos los usuarios» a «solo para mi cuenta».
# Instala y desinstala, así que corre solo en las máquinas descartables de GitHub.
param([Parameter(Mandatory)][string]$Setup, [Parameter(Mandatory)][string]$Msi)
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

# Un programa del arranque escalonado: la mudanza lo tiene que dejar como está, y la desinstalación de verdad, devolverlo a Windows.
$run = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'; $approved = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'; $later = Join-Path $env:LOCALAPPDATA 'LimpiadorIA\demorados.txt'
function Set-Later {
    foreach ($key in $run, $approved) { if (-not (Test-Path $key)) { [void](New-Item $key -Force) } }; Set-ItemProperty $run 'PruebaDespues' "`"$env:SystemRoot\System32\where.exe`""; Set-ItemProperty $approved 'PruebaDespues' ([byte[]](3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
    # Con el piloto automático, como en uso: sin él nadie abriría el programa, y la app lo devuelve a Windows al arrancar.
    [void][IO.Directory]::CreateDirectory((Split-Path $later)); [IO.File]::WriteAllText((Join-Path (Split-Path $later) 'ajustes.json'), '{"Bandeja":true,"AutoLimpieza":false}'); [IO.File]::WriteAllText($later, "programa`tRegistro`tHKCU\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run`tPruebaDespues`tPrueba`t`r`n")
}
function Test-Later { [IO.File]::Exists($later) -and [IO.File]::ReadAllText($later).Contains('PruebaDespues') -and ((Get-ItemProperty $approved).PruebaDespues[0] -band 1) -eq 1 }
function Test-Back { ((Get-ItemProperty $approved).PruebaDespues[0] -band 1) -eq 0 -and -not ([IO.File]::Exists($later) -and [IO.File]::ReadAllText($later).Contains('PruebaDespues')) }
Set-Later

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
if (-not (Test-Later)) { Write-Host "estado: lista $([IO.File]::Exists($later)), entrada $((Get-ItemProperty $approved).PruebaDespues[0]), app $((Get-ItemProperty $run).LimpiadorIA)"; Get-Content (Join-Path (Split-Path $later) '*.log') -ErrorAction SilentlyContinue }
Assert (Test-Later) 'la mudanza no tocó el arranque escalonado'

$process = Start-Process (Join-Path $mine.InstallLocation 'unins000.exe') -ArgumentList '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART' -Wait -PassThru
for ($wait = 0; $wait -lt 30 -and (Get-Copy 'HKCU'); $wait++) { Start-Sleep -Seconds 1 }
Assert (-not (Get-Copy 'HKCU') -and (Test-Back)) 'al desinstalarla, el programa demorado vuelve a abrirse con Windows'

# Lo mismo con el .msi.
Set-Later; $msi = (Resolve-Path $Msi).Path
$process = Start-Process msiexec.exe -ArgumentList "/i `"$msi`" /qn /norestart" -Wait -PassThru
Assert ($process.ExitCode -eq 0 -and (Test-Later)) 'el .msi se instala sin tocarlo'
$process = Start-Process msiexec.exe -ArgumentList "/x `"$msi`" /qn /norestart" -Wait -PassThru
Assert ($process.ExitCode -eq 0 -and (Test-Back)) 'y al desinstalar el .msi también vuelve'
