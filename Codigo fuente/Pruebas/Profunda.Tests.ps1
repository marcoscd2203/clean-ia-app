# Pruebas de la limpieza profunda (Pester 5, Windows PowerShell 5.1). Todo pasa en carpetas de mentira: nunca toca Windows.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) {
        Add-Type -Path (Join-Path $source 'Ayudantes.cs'), (Join-Path $source 'Diagnostico.cs'), (Join-Path $source 'Herramientas.cs'), (Join-Path $source 'Guardia.cs'), (Join-Path $source 'Limpieza.cs'), (Join-Path $source 'Sugerencias.cs'), (Join-Path $source 'Ventana.cs') -ReferencedAssemblies System.Windows.Forms, System.Drawing
    }
    . (Join-Path $source 'Motor.ps1')
    $dataFolder = Join-Path $TestDrive 'datos'
    $settingsFile = Join-Path $dataFolder 'ajustes.json'
    $learningFile = Join-Path $dataFolder 'aprendizaje.json'
    $historyFile = Join-Path $dataFolder 'historial.json'
    $logFile = Join-Path $dataFolder 'registro.log'
    [void][IO.Directory]::CreateDirectory($dataFolder)

    # Crea un archivo con su antigüedad, y pone la misma en sus carpetas.
    function New-OldFile([string]$path, [double]$days, [int]$size = 1000, [double]$written = -1) {
        $folder = [IO.Path]::GetDirectoryName($path)
        [void][IO.Directory]::CreateDirectory($folder)
        [IO.File]::WriteAllBytes($path, (New-Object byte[] $size))
        $date = (Get-Date).AddDays(-$days)
        [IO.File]::SetCreationTime($path, $date)
        [IO.File]::SetLastWriteTime($path, $(if ($written -ge 0) { (Get-Date).AddDays(-$written) } else { $date }))
        [IO.File]::SetLastAccessTime($path, $date)
        while ($folder.Length -gt "$TestDrive".Length) {
            [IO.Directory]::SetCreationTime($folder, $date); [IO.Directory]::SetLastWriteTime($folder, $date)
            $folder = [IO.Path]::GetDirectoryName($folder)
        }
    }
}

Describe 'Temporales por bloques' {
    BeforeEach {
        $temp = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory($temp)
    }

    It 'borra entero lo que nadie toca y deja entero lo que está en uso' {
        New-OldFile "$temp\quieta\a\1.bin" 3
        New-OldFile "$temp\quieta\2.bin" 4
        New-OldFile "$temp\suelto.tmp" 3
        New-OldFile "$temp\activa\viejo.bin" 5
        New-OldFile "$temp\activa\nuevo.bin" 0
        $size = [FileTools]::MeasureUnits($temp, 2, 7, @(), @())
        $size.Files | Should -Be 3
        $done = [FileTools]::DeleteUnits($temp, 2, 7, @(), @())
        $done.Bytes | Should -Be $size.Bytes
        [IO.Directory]::Exists("$temp\quieta") | Should -BeFalse
        [IO.File]::Exists("$temp\suelto.tmp") | Should -BeFalse
        [IO.File]::Exists("$temp\activa\viejo.bin") | Should -BeTrue
    }

    It 'lo recién descomprimido con fechas viejas no se toca' {
        New-OldFile "$temp\paquete\programa.bin" 0 1000 400
        [FileTools]::DeleteUnits($temp, 2, 7, @(), @()).Files | Should -Be 0
        [IO.File]::Exists("$temp\paquete\programa.bin") | Should -BeTrue
    }

    It 'un solo archivo abierto salva toda su carpeta' {
        New-OldFile "$temp\abierta\datos.bin" 10
        New-OldFile "$temp\abierta\programa.bin" 10
        $open = [IO.File]::Open("$temp\abierta\programa.bin", 'Open', 'Read', 'ReadWrite')
        try { $done = [FileTools]::DeleteUnits($temp, 2, 7, @(), @()) } finally { $open.Dispose() }
        $done.Files | Should -Be 0
        [IO.File]::Exists("$temp\abierta\datos.bin") | Should -BeTrue
    }

    It 'mira cada sesión por separado y respeta lo que no se toca' {
        New-OldFile "$temp\claude\s\vieja\x.bin" 3
        New-OldFile "$temp\protegida\adentro\x.bin" 30
        New-OldFile "$temp\claude\s\actual\x.bin" 0
        $done = [FileTools]::DeleteUnits($temp, 2, 7, [string[]]@("$temp\claude", "$temp\claude\s"), [string[]]@("$temp\protegida\adentro"))
        $done.Files | Should -Be 1
        [IO.Directory]::Exists("$temp\claude\s\vieja") | Should -BeFalse
        [IO.File]::Exists("$temp\claude\s\actual\x.bin") | Should -BeTrue
        [IO.File]::Exists("$temp\protegida\adentro\x.bin") | Should -BeTrue
    }

    It 'no sigue enlaces' {
        $outside = Join-Path $TestDrive 'afuera'
        New-OldFile "$outside\importante.txt" 30
        New-OldFile "$temp\unidad\x.bin" 30
        cmd /c mklink /J "$temp\unidad\enlace" "$outside" | Out-Null
        cmd /c mklink /J "$temp\enlace" "$outside" | Out-Null
        [void][FileTools]::DeleteUnits($temp, 2, 7, @(), @())
        [IO.File]::Exists("$outside\importante.txt") | Should -BeTrue
    }
}

Describe 'Catálogo' {
    It 'suma lo nuevo y no incluye las extensiones del navegador' {
        $catalog = @(Get-CacheCatalog (Get-Settings))
        $temporary = $catalog | Where-Object { $_.Id -eq 'tmp:usuario' }
        $temporary.Reposo | Should -Be 2
        $temporary.EdadDias | Should -Be 7
        @($catalog | Where-Object { -not $_.Admin } | ForEach-Object { $_.Rutas } | Where-Object { $_ -like '*ScriptCache*' }).Count | Should -Be 0
        @($catalog | Where-Object Admin).Count | Should -Be 4
    }
    It 'ninguna limpieza apunta a algo tuyo, ni a una carpeta que lo contenga' {
        foreach ($name in 'Documents', 'Documents\My Games', 'Saved Games\x', 'Pictures', 'Desktop\cache', 'Downloads', '.ssh', '.android\avd\x.avd', '.claude\projects\x', '.codex\sessions') { Test-PersonalPath "$userProfile\$name" | Should -BeTrue -Because $name }
        foreach ($path in $userProfile, $localAppData, $roamingAppData, $env:ProgramData, (Split-Path $userProfile), '') { Test-PersonalPath $path $true | Should -BeTrue -Because "contiene cosas tuyas: $path" }
        Test-PersonalPath "$userProfile\Documents\ComfyUI\temp" $true | Should -BeFalse; Test-PersonalPath "$userProfile\Documents\ComfyUI\temp" | Should -BeTrue
        # Una ruta que no se entiende se trata como tuya: nunca se limpia.
        foreach ($path in 'C:\a|b', 'C:\a*b', 'C:\x:y') { Test-PersonalPath $path | Should -BeTrue; Test-PersonalPath $path $true | Should -BeTrue; Test-SafePath $path | Should -BeFalse }
        Test-PersonalPath "$localAppData\Temp" | Should -BeFalse; Test-PersonalPath "$userProfile\.cache\torch\kernels" | Should -BeFalse
        foreach ($entry in @(Get-CacheCatalog (Get-Settings) $true | Where-Object { -not $_.Admin })) { foreach ($path in $entry.Rutas) { Test-PersonalPath $path ($entry.Categoria -eq 'apps-ia') | Should -BeFalse -Because "$($entry.Id): $path" } }
    }
    It 'si la carpeta de Go apunta a tus cosas, no la toca' {
        $was = $env:GOCACHE; $env:GOCACHE = $userProfile
        try { @(Get-CacheCatalog (Get-Settings) $false | Where-Object Id -eq 'todo:go').Count | Should -Be 0 } finally { $env:GOCACHE = $was }
    }
    It 'encuentra las compilaciones de Go y nunca las borra sin preguntar' {
        $was = $env:GOCACHE; $env:GOCACHE = Join-Path $TestDrive 'go-build'
        try {
            New-OldFile "$env:GOCACHE\00\hoy-d" 0 2MB
            @(Get-CacheCatalog (Get-Settings) $false | Where-Object Id -eq 'todo:go').Count | Should -Be 0 -Because 'todavía no tiene la forma de una caché de Go'
            [void](New-Item -ItemType Directory "$env:GOCACHE\ff")
            $go = @(Get-CacheCatalog (Get-Settings) $false | Where-Object Id -eq 'todo:go'); $go.Count | Should -Be 1
            @(Measure-Catalog $go $null)[0].Bytes | Should -Be 2MB
            $settings = Get-Settings; $settings.Niveles = @{ compilado = 'Automatico' }; Get-CategoryLevel $settings 'compilado' | Should -Be 'Sugerido'
        } finally { $env:GOCACHE = $was }
    }
    It 'con poco lugar espera menos, menos en los sombreadores' {
        $low = @(Get-CacheCatalog (Get-Settings) $true); $temporary = $low | Where-Object { $_.Id -eq 'tmp:usuario' }
        $temporary.Reposo | Should -Be 1; $temporary.EdadDias | Should -Be 3
        foreach ($shader in @($low | Where-Object { $_.Id -in 'sys:d3d', 'sys:nvidia' })) { $shader.EdadDias | Should -Be 7 }
        Test-LowSpace @{ UmbralGB = 15 } ([pscustomobject]@{ AvailableFreeSpace = 20GB; TotalSize = 100GB }) | Should -BeFalse
        Test-LowSpace @{ UmbralGB = 15 } ([pscustomobject]@{ AvailableFreeSpace = 40GB; TotalSize = 1000GB }) | Should -BeTrue
    }

    It 'lo que siempre se pregunta no puede quedar en automático' {
        $settings = Get-Settings
        $settings.Niveles = @{ windows = 'Automatico'; emuladores = 'Automatico'; navegadores = 'Automatico' }
        Get-CategoryLevel $settings 'windows' | Should -Be 'Sugerido'
        Get-CategoryLevel $settings 'emuladores' | Should -Be 'Sugerido'
        Get-CategoryLevel $settings 'navegadores' | Should -Be 'Automatico'
    }
}

Describe 'Android y Gradle' {
    BeforeAll {
        $oldAvd = $env:ANDROID_AVD_HOME; $oldGradle = $env:GRADLE_USER_HOME
        $env:ANDROID_AVD_HOME = Join-Path $TestDrive 'avd'; $env:GRADLE_USER_HOME = Join-Path $TestDrive 'gradle'
    }
    AfterAll { $env:ANDROID_AVD_HOME = $oldAvd; $env:GRADLE_USER_HOME = $oldGradle }

    It 'sugiere lo que no se usa y nunca lo da por seguro' {
        Mock Get-RunningNames { @('explorer') }
        $learning = @{ Aceptaciones = @{ emuladores = 50 }; Rechazos = @{} }
        foreach ($name in 'viejo', 'reciente') {
            $days = if ($name -eq 'viejo') { 400 } else { 1 }
            New-OldFile "$env:ANDROID_AVD_HOME\$name.avd\disco.img" $days 110MB
            New-OldFile "$env:ANDROID_AVD_HOME\$name.ini" $days
            [IO.File]::WriteAllText("$env:ANDROID_AVD_HOME\$name.ini", "target=android-35`r`npath=$env:ANDROID_AVD_HOME\$name.avd`r`n")
        }
        New-OldFile "$env:GRADLE_USER_HOME\caches\8.1\x.bin" 30 60MB
        New-OldFile "$env:GRADLE_USER_HOME\caches\modules-2\x.bin" 30 60MB
        $found = @(Get-DevSuggestions (Get-Settings) $learning)
        $found.Count | Should -Be 2
        $phone = $found | Where-Object { $_.Nombre -like 'Emulador*' }
        $phone.Nombre | Should -BeLike '*viejo'
        $phone.Rutas.Count | Should -Be 2
        @($found | Where-Object { $_.Confianza -eq 'Alta' }).Count | Should -Be 0
        $found.Nombre | Should -Contain 'Gradle 8.1 · caché'
    }

    It 'con Android Studio abierto no sugiere nada' {
        Mock Get-RunningNames { @('studio64') }
        @(Get-DevSuggestions (Get-Settings) @{ Aceptaciones = @{}; Rechazos = @{} }).Count | Should -Be 0
    }
}

Describe 'Windows' {
    BeforeEach {
        $fake = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-OldFile "$fake\SoftwareDistribution\Download\a\x.cab" 3
        New-OldFile "$fake\Logs\CBS\CbsPersist_1.log" 3
        New-OldFile "$fake\Logs\CBS\CBS.log" 3
        New-OldFile "$fake\System32\algo.dll" 300
        New-OldFile "$fake\MEMORY.DMP" 3
    }

    It 'borra solo lo suyo' {
        (Clear-WindowsPart $fake 'descargas' $false).Archivos | Should -Be 1
        (Clear-WindowsPart $fake 'registros' $false).Archivos | Should -Be 2
        [IO.File]::Exists("$fake\Logs\CBS\CBS.log") | Should -BeTrue
        [IO.File]::Exists("$fake\System32\algo.dll") | Should -BeTrue
    }

    It 'de cada controlador deja el más nuevo, y no mira los que trae Windows' {
        $one = { param($folder, $inf, $date, $brand = 'Marca', $class = 'A') [pscustomobject]@{ Carpeta = $folder; Inf = $inf; Marca = $brand; Clase = $class; Fecha = [long]$date; Version = [uint64]1 } }
        New-OldFile "$fake\System32\DriverStore\FileRepository\nv_dispi.inf_amd64_aaa\x.dll" 300 3MB
        $old = @(Get-OldDriverPackages $fake @((& $one 'nv_dispi.inf_amd64_aaa' 'oem1.inf' 10), (& $one 'nv_dispi.inf_amd64_bbb' 'oem2.inf' 30), (& $one 'nv_dispi.inf_amd64_ccc' 'oem3.inf' 20 'Otra marca'),
            (& $one 'net.inf_amd64_a' 'net.inf' 10), (& $one 'net.inf_amd64_b' 'net.inf' 20), (& $one 'audio.inf_amd64_a' 'oem4.inf' 5), (& $one 'audio.inf_amd64_b' 'oem5.inf' 6 'Marca' 'B')))
        $old.Inf | Should -Be 'oem1.inf'; $old.Bytes | Should -Be 3MB
        { Get-OldDriverPackages "$env:SystemRoot" } | Should -Not -Throw
    }

    # La app corre con el límite viejo de 260 letras; PowerShell no. Por eso se prueba en un ejecutable como el de la app.
    It 'una ruta demasiado larga no corta el análisis' {
        $deep = "$fake\SoftwareDistribution\Download\a"
        while ($deep.Length -lt 320) { $deep += '\carpeta-con-un-nombre-bastante-largo-0123456789' }
        [void](cmd /c "mkdir `"\\?\$deep`"")
        $hostExe = Join-Path $TestDrive 'como-la-app.exe'
        Add-Type -OutputAssembly $hostExe -OutputType ConsoleApplication -ReferencedAssemblies ([psobject].Assembly.Location) -TypeDefinition @'
using System; using System.IO; using System.Management.Automation;
public static class ComoLaApp { public static void Main(string[] args) { using (var shell = PowerShell.Create()) {
    shell.AddScript(File.ReadAllText(args[0]));
    try { foreach (var item in shell.Invoke()) Console.WriteLine(item); } catch (Exception error) { Console.WriteLine("FALLA " + error.Message); }
    foreach (var error in shell.Streams.Error) Console.WriteLine("FALLA " + error); } } }
'@
        $script = Join-Path $TestDrive 'larga.ps1'
        [IO.File]::WriteAllText($script, "`$ErrorActionPreference = 'Stop'`nfunction Get-WindowsLeftFiles {$((Get-Command Get-WindowsLeftFiles -CommandType Function).Definition)}`n@(Get-WindowsLeftFiles '$fake' 'descargas').Count", (New-Object Text.UTF8Encoding($true)))
        try { & $hostExe $script | Should -Be '1' } finally { [void](cmd /c "rmdir /s /q `"\\?\$fake\SoftwareDistribution`"") }
    }

    It 'si una parte no se puede medir, las demás siguen' {
        Mock Get-WindowsLeftFiles { throw 'no se puede' }
        $rows = @(Measure-Catalog @([pscustomobject]@{ Id = 'a'; Nombre = 'A'; Admin = 'descargas' }, [pscustomobject]@{ Id = 'b'; Nombre = 'B'; Admin = 'componentes' }) $null)
        $rows.Id | Should -Be @('a', 'b')
        $rows[0].Bytes | Should -Be 0
    }

    It 'el trabajo con permisos arma un script válido y lee su respuesta' {
        # Sin pedir permiso ni tocar Windows: se cambia la carpeta y se apaga lo real.
        Mock Start-Process -ParameterFilter { $Verb -eq 'RunAs' } {
            $code = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String(($ArgumentList -split ' ')[-1]))
            $code = $code.Replace("'$($windowsPrefix.TrimEnd('\'))'", "'$fake'").Replace('$p $true', '$p $false')
            if ($code -notlike "*'$fake'*" -or $code -like '*$p $true*') { throw 'No se cambió la carpeta.' }
            $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($code))
            Microsoft.PowerShell.Management\Start-Process -FilePath $FilePath -ArgumentList "-NoProfile -ExecutionPolicy Bypass -EncodedCommand $encoded" -WindowStyle Hidden -PassThru
        }
        $rows = @(Get-WindowsCatalog | Where-Object { $_.Admin -notin 'componentes', 'controladores' } | ForEach-Object { [pscustomobject]@{ Entrada = $_ } })
        $results = @(Invoke-CacheClean $rows $null 'Prueba')
        ($results | Measure-Object Archivos -Sum).Sum | Should -Be 3
        @($results | Where-Object Omitida).Count | Should -Be 0
        [IO.File]::Exists("$fake\MEMORY.DMP") | Should -BeFalse
    }

    It 'si decís que no al permiso, lo cuenta y no falla' {
        Mock Start-Process -ParameterFilter { $Verb -eq 'RunAs' } { throw 'cancelado' }
        $row = [pscustomobject]@{ Entrada = @(Get-WindowsCatalog)[0] }
        $result = @(Invoke-CacheClean @($row) $null 'Prueba')[0]
        $result.Omitida | Should -BeTrue
        $result.Motivo | Should -Be 'no diste permiso'
    }

    It 'la limpieza automática nunca pide permiso' {
        Mock Get-CacheCatalog { Get-WindowsCatalog }
        Mock Invoke-CacheClean { throw 'no tenía que limpiar nada' }
        Mock Repair-Quarantine { 0 }
        Mock Remove-ExpiredQuarantine { 0 }
        Mock Get-Settings { @{ Niveles = @{ windows = 'Automatico' }; DiasPapelera = 0; Exclusiones = @(); CarpetasVigiladas = @(); DiasSinUso = 90 } }
        (Invoke-AutoCleanup $null).Caches | Should -Be 0
    }
}
