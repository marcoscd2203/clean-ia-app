# Deja en Externos lo que va dentro del lector de ventiladores. Lo de otros autores se baja de su página oficial y se acepta solo si es
# exactamente el archivo que se probó (SHA-256): para subir de versión hay que cambiar la dirección y la suma acá.
$ErrorActionPreference = 'Stop'
$folder = Join-Path $PSScriptRoot 'Externos'
$sensorFiles = 'NitroSweepSensores.exe', 'LibreHardwareMonitorLib.dll', 'System.Memory.dll', 'System.Runtime.CompilerServices.Unsafe.dll', 'System.Numerics.Vectors.dll', 'System.Buffers.dll', 'PawnIO_setup.exe', 'LICENCIAS.txt'
$downloads = @(
    @{ Archivo = 'LibreHardwareMonitor.zip'; Suma = '086d9f1b5a99e643edc2cfaaac16051685b551e4c5ac0b32a57c58c0e529c001'; Link = 'https://github.com/LibreHardwareMonitor/LibreHardwareMonitor/releases/download/v0.9.6/LibreHardwareMonitor.zip' }
    @{ Archivo = 'PawnIO_setup.exe'; Suma = '1f519a22e47187f70a1379a48ca604981c4fcf694f4e65b734aaa74a9fba3032'; Link = 'https://github.com/namazso/PawnIO.Setup/releases/download/2.2.0/PawnIO_setup.exe' }
)
[void][IO.Directory]::CreateDirectory($folder)
foreach ($one in $downloads) {
    $path = Join-Path $folder $one.Archivo
    if (-not (Test-Path -LiteralPath $path) -or (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $one.Suma) {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        (New-Object Net.WebClient).DownloadFile($one.Link, $path)
        if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $one.Suma) { Remove-Item -LiteralPath $path -Force; throw "$($one.Archivo) no es el archivo esperado." }
    }
}
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$zip = [IO.Compression.ZipFile]::OpenRead((Join-Path $folder 'LibreHardwareMonitor.zip'))
try { foreach ($entry in $zip.Entries) { if ($sensorFiles -contains $entry.FullName) { [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, (Join-Path $folder $entry.FullName), $true) } } } finally { $zip.Dispose() }
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Sensores\LICENCIAS.txt') -Destination $folder -Force
$compiler = Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
& $compiler /nologo /target:winexe /platform:x64 /optimize+ /win32icon:"$PSScriptRoot\Limpiador-IA.ico" "/out:$folder\NitroSweepSensores.exe" /reference:System.ServiceProcess.dll "/reference:$folder\LibreHardwareMonitorLib.dll" "$PSScriptRoot\Sensores\Sensores.cs"
if ($LASTEXITCODE) { throw "Error al compilar el lector de ventiladores ($LASTEXITCODE)." }
foreach ($name in $sensorFiles) { if (-not (Test-Path -LiteralPath (Join-Path $folder $name))) { throw "Falta $name." } }
