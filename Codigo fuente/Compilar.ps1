$ErrorActionPreference = 'Stop'
$windows = [IO.Directory]::GetParent([Environment]::SystemDirectory).FullName
$compiler = Join-Path $windows 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$automation = Join-Path $windows 'Microsoft.NET\assembly\GAC_MSIL\System.Management.Automation\v4.0_3.0.0.0__31bf3856ad364e35\System.Management.Automation.dll'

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

    Push-Location -LiteralPath $PSScriptRoot
    try {
        & $compiler /nologo /target:winexe /platform:x64 /optimize+ `
            /reference:System.Windows.Forms.dll /reference:System.Drawing.dll "/reference:$automation" `
            /win32icon:Limpiador-IA.ico "/win32manifest:$manifest" `
            /resource:Limpiador-IA.ps1,Limpiador.ps1 /resource:Motor.ps1,Motor.ps1 `
            /resource:Aplicaciones.ps1,Aplicaciones.ps1 /resource:Optimizar.ps1,Optimizar.ps1 /resource:Asistente.ps1,Asistente.ps1 /resource:Diagnostico.ps1,Diagnostico.ps1 /resource:Novedades.txt,Novedades.txt /resource:Limpiador-IA.ico,Limpiador.ico `
            /resource:Icono\Fondo.png,Icono.Fondo.png /resource:Icono\Letra.png,Icono.Letra.png /resource:Icono\Estrella.png,Icono.Estrella.png `
            "/out:$output" Launcher.cs Ayudantes.cs Diagnostico.cs $assemblyInfo
        if ($LASTEXITCODE) { throw "Error al compilar ($LASTEXITCODE)." }
    } finally {
        Pop-Location
    }
} finally {
    [IO.Directory]::Delete($stage, $true)
}
Get-Item -LiteralPath $output
