$ErrorActionPreference = 'Stop'
$windows = [IO.Directory]::GetParent([Environment]::SystemDirectory).FullName
$compiler = Join-Path $windows 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'

$version = (Get-Content -LiteralPath (Join-Path $PSScriptRoot 'version.txt') -Raw).Trim()
if ($version -notmatch '^\d+\.\d+\.\d+$') { throw "version.txt debe tener el formato 1.2.3 (tiene '$version')." }

$output = Join-Path (Split-Path -Parent $PSScriptRoot) 'CleanIAApp.exe'
$stage = Join-Path ([IO.Path]::GetTempPath()) ('Limpiador-Compilar-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($stage)

try {
    $manifest = Join-Path $stage 'Limpiador.manifest'
    $template = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Limpiador.manifest'))
    $template = $template -replace '(<assemblyIdentity version=")[^"]+(" name="LimpiadorIA")', "`${1}$version.0`${2}"
    [IO.File]::WriteAllText($manifest, $template, [Text.UTF8Encoding]::new($false))

    $assemblyInfo = Join-Path $stage 'AssemblyInfo.cs'
    @"
using System.Reflection;
[assembly: AssemblyTitle("NitroSweep PC Optimizer")]
[assembly: AssemblyProduct("NitroSweep PC Optimizer")]
[assembly: AssemblyCompany("NitroSweep")]
[assembly: AssemblyDescription("Limpiador de disco y optimizador para Windows")]
[assembly: AssemblyCopyright("© 2026 NitroSweep")]
[assembly: AssemblyVersion("$version.0")]
[assembly: AssemblyFileVersion("$version.0")]
[assembly: AssemblyInformationalVersion("$version")]
"@ | Set-Content -LiteralPath $assemblyInfo -Encoding UTF8

    # La lista de palabras y las novedades en inglés.
    . (Join-Path $PSScriptRoot 'Traducir.ps1')
    New-EnglishTexts $stage
    $texts = @('/resource:Novedades.txt,Novedades.txt') + @(Get-ChildItem -LiteralPath $stage -Filter 'en-*' | ForEach-Object { "/resource:$($_.FullName),$($_.Name)" })

    # El lector de ventiladores viaja adentro.
    & (Join-Path $PSScriptRoot 'Preparar-Sensores.ps1')
    $sensors = @(foreach ($name in 'NitroSweepSensores.exe', 'LibreHardwareMonitorLib.dll', 'System.Memory.dll', 'System.Runtime.CompilerServices.Unsafe.dll', 'System.Numerics.Vectors.dll', 'System.Buffers.dll', 'PawnIO_setup.exe', 'LICENCIAS.txt') { "/resource:Externos\$name,Sensores.$name" })

    $sources = @(& (Join-Path $PSScriptRoot 'Fuentes.ps1'))
    Push-Location -LiteralPath $PSScriptRoot
    try {
        & $compiler /nologo /target:winexe /platform:x64 /optimize+ /define:SOLA `
            /reference:System.Windows.Forms.dll /reference:System.Drawing.dll `
            /win32icon:Limpiador-IA.ico "/win32manifest:$manifest" `
            $texts $sensors /resource:Limpiador-IA.ico,Limpiador.ico `
            /resource:Icono\Fondo.png,Icono.Fondo.png /resource:Icono\Letra.png,Icono.Letra.png /resource:Icono\Estrella.png,Icono.Estrella.png /resource:Icono\Turbina.png,Icono.Turbina.png `
            "/out:$output" Launcher.cs $sources $assemblyInfo
        if ($LASTEXITCODE) { throw "Error al compilar ($LASTEXITCODE)." }
    } finally {
        Pop-Location
    }
} finally {
    [IO.Directory]::Delete($stage, $true)
}
Get-Item -LiteralPath $output
