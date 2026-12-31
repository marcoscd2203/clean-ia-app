# El programa se compila con el .NET de la máquina, que es más nuevo que el que se pide. Acá se compila contra las referencias de la 4.7.2:
# si usa algo posterior, falla. Corre en GitHub, que baja las referencias oficiales de Microsoft; no deja nada en el repositorio.
$ErrorActionPreference = 'Stop'
$source = Split-Path -Parent $PSScriptRoot; $place = Join-Path ([IO.Path]::GetTempPath()) ('net472-' + [guid]::NewGuid().ToString('N')); [void][IO.Directory]::CreateDirectory($place)
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    (New-Object Net.WebClient).DownloadFile('https://api.nuget.org/v3-flatcontainer/microsoft.netframework.referenceassemblies.net472/1.0.3/microsoft.netframework.referenceassemblies.net472.1.0.3.nupkg', "$place\ref.zip")
    Add-Type -AssemblyName System.IO.Compression.FileSystem; [IO.Compression.ZipFile]::ExtractToDirectory("$place\ref.zip", "$place\ref")
    $folder = (Get-ChildItem -LiteralPath "$place\ref" -Recurse -Filter mscorlib.dll | Select-Object -First 1).DirectoryName; $framework = Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319'
    # Las mismas que agrega el compilador por su cuenta, pero de la 4.7.2.
    $names = @('mscorlib.dll') + @(Get-Content -LiteralPath "$framework\csc.rsp" | Where-Object { $_ -match '^\s*/r:(.+?)\s*$' } | ForEach-Object { $matches[1] })
    $references = @($names | ForEach-Object { Join-Path $folder $_ } | Where-Object { [IO.File]::Exists($_) } | ForEach-Object { "/reference:$_" })
    $files = @((Join-Path $source 'Launcher.cs')) + @(& (Join-Path $source 'Fuentes.ps1'))
    & "$framework\csc.exe" /nologo /noconfig /nostdlib /target:winexe /platform:x64 /define:SOLA $references "/out:$place\prueba.exe" $files
    if ($LASTEXITCODE) { throw 'El programa usa algo que no está en .NET Framework 4.7.2, la versión que piden los instaladores.' }
    "Compila contra .NET Framework 4.7.2 ($($references.Count) referencias)."
} finally { [IO.Directory]::Delete($place, $true) }
