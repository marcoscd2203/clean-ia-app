# Pruebas de las funciones de la versión 2.1 (Pester 5, Windows PowerShell 5.1). Trabajan en TestDrive:
# no tocan los ajustes, el historial ni los modelos de verdad.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) {
        Add-Type -Path (Join-Path $source 'Ayudantes.cs'), (Join-Path $source 'Diagnostico.cs'), (Join-Path $source 'Herramientas.cs'), (Join-Path $source 'Guardia.cs'), (Join-Path $source 'Limpieza.cs'), (Join-Path $source 'Sugerencias.cs'), (Join-Path $source 'Ventana.cs') -ReferencedAssemblies System.Windows.Forms, System.Drawing
    }
    . (Join-Path $source 'Motor.ps1')
    $dataFolder = Join-Path $TestDrive 'datos'
    [void][IO.Directory]::CreateDirectory($dataFolder)
    $settingsFile = Join-Path $dataFolder 'ajustes.json'
    $learningFile = Join-Path $dataFolder 'aprendizaje.json'
    $aiFolder = Join-Path $dataFolder 'ia'
    $aiModelFile = Join-Path $aiFolder 'modelo.json'
    $historyFile = Join-Path $dataFolder 'historial.json'
    $logFile = Join-Path $dataFolder 'registro.log'

    function New-File([string]$path, [long]$length = 0, [string]$text = '') {
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
        if ($text) { [IO.File]::WriteAllText($path, $text) }
        else { $stream = [IO.File]::Create($path); $stream.SetLength($length); $stream.Dispose() }
        return $path
    }
    function New-Learning { @{ Aceptaciones = @{}; Rechazos = @{}; Promociones = @{} } }
}

Describe 'Guardar y leer los datos' {
    It 'varios hilos guardan y leen a la vez sin fallar ni ver el archivo vacío' {
        $file = Join-Path $TestDrive 'a la vez.json'; Write-Json $file @{ Lista = @(1..200); Marca = 'inicio' }
        $names = 'ConvertTo-Hashtable', 'Enter-JsonTurn', 'Exit-JsonTurn', 'Read-SharedText', 'Read-Json', 'Write-Json'
        $functions = @($names | ForEach-Object { "function $_ {$((Get-Command $_).Definition)}" }) -join "`n"
        $work = "param(`$file, `$who)`n`$jsonUnread = @{}`n$functions`n" + '$bad = 0; foreach ($i in 1..60) { if ($who % 2) { try { Write-Json $file @{ Lista = @(1..200); Marca = "$i" } } catch { $bad++ } } elseif (-not (Read-Json $file @{}).Marca) { $bad++ } }; $bad'
        $pool = [runspacefactory]::CreateRunspacePool(1, 4); $pool.Open()
        try {
            $jobs = @(1..4 | ForEach-Object { $ps = [powershell]::Create(); $ps.RunspacePool = $pool; [void]$ps.AddScript($work).AddArgument($file).AddArgument($_); @{ P = $ps; H = $ps.BeginInvoke() } })
            foreach ($job in $jobs) { @($job.P.EndInvoke($job.H))[-1] | Should -Be 0; $job.P.Dispose() }
        } finally { $pool.Dispose() }
        @(Get-ChildItem -LiteralPath $TestDrive -Filter 'a la vez.json*').Count | Should -Be 1
    }
    It 'un archivo ocupado no cuenta como dañado, y antes de pisarlo queda una copia' {
        $file = Join-Path $TestDrive 'ocupado.json'; Write-Json $file @{ Marca = 'lo bueno' }
        $lock = [IO.File]::Open($file, 'Open', 'Read', 'None')
        try { (Read-Json $file @{ Marca = 'vacío' }).Marca | Should -Be 'vacío' } finally { $lock.Dispose() }
        Test-Path -LiteralPath "$file.dañado" | Should -BeFalse
        Write-Json $file @{ Marca = 'nuevo' }
        (Read-Json $file @{}).Marca | Should -Be 'nuevo'; (Read-Json "$file.anterior" @{}).Marca | Should -Be 'lo bueno'
        Write-Json $file @{ Marca = 'otro' }; (Read-Json "$file.anterior" @{}).Marca | Should -Be 'lo bueno'
    }
    It 'si se libera enseguida, lo lee igual' {
        $file = Join-Path $TestDrive 'un rato.json'; Write-Json $file @{ Marca = 'bien' }
        $ready = New-Object Threading.ManualResetEvent $false
        $ps = [powershell]::Create(); [void]$ps.AddScript({ param($file, $ready) $lock = [IO.File]::Open($file, 'Open', 'Read', 'None'); [void]$ready.Set(); Start-Sleep -Milliseconds 300; $lock.Dispose() }).AddArgument($file).AddArgument($ready)
        $wait = $ps.BeginInvoke(); [void]$ready.WaitOne(10000)
        try { (Read-Json $file @{}).Marca | Should -Be 'bien' } finally { [void]$ps.EndInvoke($wait); $ps.Dispose() }
    }
    It 'lo que cambiás en Ajustes durante la limpieza automática no se pierde' {
        Mock Get-CacheCatalog { }; Mock Get-Suggestions { }; Mock Repair-Quarantine { }; Mock Add-FreeSpaceSample { }
        Mock Remove-ExpiredQuarantine { $now = Get-Settings; $now.UmbralGB = 77; Save-Settings $now; 0 }
        $settings = Get-Settings; $settings.UmbralGB = 20; $settings.DiasPapelera = 0; Save-Settings $settings
        [void](Invoke-AutoCleanup $null)
        $after = Get-Settings; $after.UmbralGB | Should -Be 77; $after.UltimaAutoLimpieza | Should -Not -BeNullOrEmpty
        [IO.File]::Delete($settingsFile)
    }
    It 'uno solo va en singular' {
        Get-FilesText 1 | Should -Be '1 archivo'; Get-FilesText 0 | Should -Be '0 archivos'; Get-ItemsText '1' | Should -Be '1 elemento'; Get-ItemsText '1.200' | Should -Be '1.200 elementos'
        Get-OldItemsText 1 15 | Should -Be '1 elemento de más de 15 días'; Get-OldItemsText 2 15 | Should -Be '2 elementos de más de 15 días'
    }
}

Describe 'Búsqueda de instalaciones de IA y entornos' {
    BeforeAll {
        $root = Join-Path $TestDrive 'buscar'
        $comfy = Join-Path $root 'Apps\ComfyUI_portable\ComfyUI'
        New-File (Join-Path $comfy 'main.py') -text 'x' | Out-Null
        [void][IO.Directory]::CreateDirectory((Join-Path $comfy 'comfy'))
        [void][IO.Directory]::CreateDirectory((Join-Path $comfy 'models\checkpoints'))
        $webui = Join-Path $root 'stable-diffusion-webui'
        New-File (Join-Path $webui 'webui.py') -text 'x' | Out-Null
        [void][IO.Directory]::CreateDirectory((Join-Path $webui 'modules'))
        [void][IO.Directory]::CreateDirectory((Join-Path $webui 'models'))
        New-File (Join-Path $root 'proyecto\.venv\pyvenv.cfg') -text 'home = C:\Python' | Out-Null
        New-File (Join-Path $root 'muy\hondo\a\b\c\d\.venv\pyvenv.cfg') -text 'x' | Out-Null
    }

    It 'encuentra ComfyUI y WebUI' {
        $found = @([FileTools]::FindAIInstalls($root, 4, [string[]]$searchSkip))
        $found | Should -Contain "comfyui|$comfy"
        $found | Should -Contain "webui|$webui"
    }

    It 'encuentra entornos virtuales hasta la profundidad pedida' {
        $found = @([FileTools]::FindVirtualEnvs($root, 4, [string[]]$searchSkip))
        $found | Should -Contain ('venv|' + (Join-Path $root 'proyecto\.venv'))
        ($found -join ';') | Should -Not -Match 'hondo'
    }

    It 'nombra las instalaciones' {
        Get-AIInstallName ([pscustomobject]@{ Tipo = 'comfyui'; Ruta = $comfy }) | Should -Be 'ComfyUI (ComfyUI_portable)'
        Get-AIInstallName ([pscustomobject]@{ Tipo = 'webui'; Ruta = $webui }) | Should -Be 'SD WebUI (buscar)'
        Get-AIInstallName ([pscustomobject]@{ Tipo = 'webui'; Ruta = 'D:\IA\forge' }) | Should -Be 'SD WebUI (forge)'
    }
}

Describe 'Entornos de Python sin usar' {
    BeforeAll {
        $userProfile = Join-Path $TestDrive 'perfil'
        $old = Join-Path $userProfile 'viejo\.venv'
        New-File (Join-Path $old 'pyvenv.cfg') -text 'x' | Out-Null
        New-File (Join-Path $old 'Lib\grande.bin') (60MB) | Out-Null
        New-File (Join-Path $userProfile 'viejo\requirements.txt') -text 'torch' | Out-Null
        $small = Join-Path $userProfile 'chico\venv'
        New-File (Join-Path $small 'pyvenv.cfg') -text 'x' | Out-Null
        $inside = Join-Path $userProfile 'ComfyUI\venv'
        New-File (Join-Path $inside 'pyvenv.cfg') -text 'x' | Out-Null
        New-File (Join-Path $inside 'grande.bin') (60MB) | Out-Null
        $past = (Get-Date).AddDays(-400)
        foreach ($item in Get-ChildItem $userProfile -Recurse -Force) { $item.LastWriteTime = $past; $item.LastAccessTime = $past }
        $settings = @{ CarpetasVigiladas = @(); Exclusiones = @() }
    }

    It 'sugiere el entorno viejo y grande, y no el chico ni el de una instalación de IA' {
        $installs = @([pscustomobject]@{ Tipo = 'comfyui'; Ruta = (Join-Path $userProfile 'ComfyUI') })
        $result = @(Get-VirtualEnvSuggestions $settings (New-Learning) 90 $installs)
        $result.Count | Should -Be 1
        $result[0].Rutas[0] | Should -Be $old
        $result[0].Categoria | Should -Be 'entornos'
        $result[0].Motivo | Should -Match 'dependencias'
    }

    It 'respeta las exclusiones' {
        $excluded = @{ CarpetasVigiladas = @(); Exclusiones = @((Join-Path $userProfile 'viejo')) }
        $installs = @([pscustomobject]@{ Tipo = 'comfyui'; Ruta = (Join-Path $userProfile 'ComfyUI') })
        @(Get-VirtualEnvSuggestions $excluded (New-Learning) 90 $installs).Count | Should -Be 0
    }
}

Describe 'Enlaces duros' {
    It 'reemplaza una copia idéntica y las dos rutas siguen leyendo lo mismo' {
        $a = New-File (Join-Path $TestDrive 'enlace\a.bin') -text ('hola' * 1000)
        $b = New-File (Join-Path $TestDrive 'enlace\otra\b.bin') -text ('hola' * 1000)
        [FileTools]::SameFile($a, $b) | Should -BeFalse
        [FileTools]::ReplaceWithHardLink($a, $b) | Should -Be 4000
        [FileTools]::SameFile($a, $b) | Should -BeTrue
        [IO.File]::ReadAllText($b) | Should -Be ('hola' * 1000)
        @(Get-ChildItem (Split-Path $b) -Force).Count | Should -Be 1
    }

    It 'no toca archivos distintos' {
        $a = New-File (Join-Path $TestDrive 'distinto\a.bin') -text 'uno'
        $b = New-File (Join-Path $TestDrive 'distinto\b.bin') -text 'dos'
        { [FileTools]::ReplaceWithHardLink($a, $b) } | Should -Throw
        [IO.File]::ReadAllText($b) | Should -Be 'dos'
    }
}

Describe 'Modelos repetidos' {
    BeforeAll {
        $comfy = Join-Path $TestDrive 'Comfy'
        $first = New-File (Join-Path $comfy 'models\checkpoints\modelo.safetensors') (100MB)
        $copy = New-File (Join-Path $comfy 'models\loras\copia.safetensors') (100MB)
        (Get-Item $first).CreationTime = (Get-Date).AddDays(-10)
        New-File (Join-Path $comfy 'models\otro\texto.txt') (100MB) | Out-Null
        Mock Get-DownloadsFolder { Join-Path $TestDrive 'sin-descargas' }
        $settings = @{ CarpetasVigiladas = @(); Exclusiones = @() }
        $installs = @([pscustomobject]@{ Tipo = 'comfyui'; Ruta = $comfy })
    }

    It 'sugiere unificar la copia con el original más viejo' {
        $result = @(Get-ModelDuplicateSuggestions $settings (New-Learning) $installs)
        $result.Count | Should -Be 1
        $result[0].Rutas[0] | Should -Be $copy
        $result[0].Original | Should -Be $first
        $result[0].Accion | Should -Be 'Unificar'
    }

    It 'Invoke-Suggestion la unifica, la registra y después ya no la sugiere' {
        $suggestion = @(Get-ModelDuplicateSuggestions $settings (New-Learning) $installs)[0]
        (Invoke-Suggestion $suggestion $settings 'Prueba').Bytes | Should -Be (100MB)
        [FileTools]::SameFile($first, $copy) | Should -BeTrue
        @(Get-ModelDuplicateSuggestions $settings (New-Learning) $installs).Count | Should -Be 0
        (Get-MonthlyFreed 1)[0].Bytes | Should -Be (100MB)
    }
}

Describe 'IA local' {
    BeforeAll { Install-AIEngine }
    AfterAll { Uninstall-AIEngine }

    It 'aprende a no sugerir lo que siempre rechazás y a priorizar lo que aceptás' {
        $model = $null
        for ($i = 0; $i -lt 15; $i++) {
            $model = Update-Model $model (Get-SuggestionFeatures 'instaladores' "D:\Descargas\setup$i.exe" 300MB 200) $true
            $model = Update-Model $model (Get-SuggestionFeatures 'grandes' "D:\Videos\viaje$i.mp4" 3GB 400) $false
        }
        $model.Ejemplos | Should -Be 30
        Get-ModelChance $model (Get-SuggestionFeatures 'instaladores' 'D:\Descargas\nuevo.exe' 250MB 150) | Should -BeGreaterThan 0.75
        Get-ModelChance $model (Get-SuggestionFeatures 'grandes' 'D:\Videos\otro.mp4' 2GB 500) | Should -BeLessThan 0.25
    }

    It 'mezcla su predicción con las reglas solo cuando aprendió lo suficiente' {
        $learning = New-Learning
        $plain = New-Suggestion 'grandes' 'x' @('D:\Videos\a.mp4') 2GB (Get-Date).AddDays(-500) 'Viejo' 60 $learning
        $plain.IA | Should -BeNullOrEmpty
        for ($i = 0; $i -lt 10; $i++) { $learning.Modelo = Update-Model $learning.Modelo (Get-SuggestionFeatures 'grandes' "D:\Videos\b$i.mp4" 2GB 500) $false }
        $smart = New-Suggestion 'grandes' 'x' @('D:\Videos\a.mp4') 2GB (Get-Date).AddDays(-500) 'Viejo' 60 $learning
        $smart.IA | Should -BeLessThan 0.5
        $smart.Puntaje | Should -BeLessThan $plain.Puntaje
        $smart.Motivo | Should -Match 'la IA estima'
    }

    It 'Register-Decision entrena el modelo y lo guarda' {
        Reset-Learning
        $items = @(New-Suggestion 'instaladores' 'x' @('D:\Descargas\a.exe') 100MB (Get-Date).AddDays(-90) 'r' 60 (New-Learning))
        Register-Decision $items $true
        (Get-ModelStatus).Ejemplos | Should -Be 1
        (Get-Learning).Modelo.Pesos['cat:instaladores'] | Should -BeGreaterThan 0
    }

    It 'se desinstala borrando el modelo, y sin ella no aprende ni opina' {
        Uninstall-AIEngine
        Test-AIInstalled | Should -BeFalse
        [IO.Directory]::Exists($aiFolder) | Should -BeFalse
        (Get-Learning).Modelo | Should -BeNullOrEmpty
        $items = @(New-Suggestion 'instaladores' 'x' @('D:\Descargas\b.exe') 100MB (Get-Date).AddDays(-90) 'r' 60 (Get-Learning))
        $items[0].IA | Should -BeNullOrEmpty
        Register-Decision $items $true
        Test-AIInstalled | Should -BeFalse
        (Get-Learning).Aceptaciones['instaladores'] | Should -BeGreaterThan 0
        Install-AIEngine
        (Get-ModelStatus).Instalada | Should -BeTrue
        (Get-ModelStatus).Ejemplos | Should -Be 0
    }

    It 'pasa a su carpeta el modelo que versiones anteriores guardaban en el aprendizaje' {
        Uninstall-AIEngine
        Write-Json $learningFile @{ Aceptaciones = @{}; Rechazos = @{}; Promociones = @{}; Modelo = @{ Pesos = @{ 'cat:x' = 0.5 }; Ejemplos = 12 } }
        Install-AIEngine
        (Get-ModelStatus).Ejemplos | Should -Be 12
        (Read-Json $learningFile @{}).ContainsKey('Modelo') | Should -BeFalse
    }

    It 'no deja crecer el modelo sin límite' {
        $model = $null
        for ($i = 0; $i -lt 130; $i++) { $model = Update-Model $model (Get-SuggestionFeatures "c$i" "D:\x$i\y$i\z$i\w$i\f$i.e$i" 1MB 1) $true }
        $model.Pesos.Count | Should -BeLessOrEqual 500
    }
}

Describe 'Ajustes guardados en memoria' {
    BeforeEach {
        Save-Settings @{ UmbralGB = 33; Niveles = @{ temporales = 'Automatico' }; Exclusiones = @('C:\uno', 'C:\dos'); JuegosOcultos = @('C:\juego') }
        # Recién escrito no se guarda en memoria: con una hora vieja, sí.
        [IO.File]::SetLastWriteTimeUtc($settingsFile, [DateTime]::UtcNow.AddMinutes(-5))
        [void](Get-Settings)
    }

    It 'cambiar lo que devuelve no cambia lo guardado' {
        Mock Read-Settings { throw 'no hacía falta leer el archivo' }
        $first = Get-Settings
        $first.UmbralGB = 1; $first.Niveles.temporales = 'Nunca'; $first.Exclusiones[0] = 'X'
        $second = Get-Settings
        $second.UmbralGB | Should -Be 33
        $second.Niveles.temporales | Should -Be 'Automatico'
        $second.Exclusiones[0] | Should -Be 'C:\uno'
        , $second.JuegosOcultos | Should -BeOfType [array]
        @($second.JuegosOcultos).Count | Should -Be 1
    }

    It 'devuelve lo mismo que leer el archivo' {
        (Get-Settings | ConvertTo-Json -Depth 8 -Compress).Length | Should -Be (Read-Settings | ConvertTo-Json -Depth 8 -Compress).Length
    }

    It 've lo que se acaba de guardar, también dos veces seguidas' {
        foreach ($value in 41, 42, 43) {
            $settings = Get-Settings; $settings.UmbralGB = $value; Save-Settings $settings
            (Get-Settings).UmbralGB | Should -Be $value
        }
    }

    It 've los cambios que hace otro proceso' {
        [IO.File]::WriteAllText($settingsFile, '{"UmbralGB": 58}')
        (Get-Settings).UmbralGB | Should -Be 58
    }
}

Describe 'Exportar e importar ajustes' {
    It 'lleva los ajustes y lo aprendido, sin lo propio de cada computadora' {
        $settings = Get-Settings
        $settings.UmbralGB = 77
        $settings.UltimaAutoLimpieza = '2020-01-01'
        Save-Settings $settings
        Write-Json $learningFile @{ Aceptaciones = @{ instaladores = 5 }; Rechazos = @{}; Promociones = @{} }
        $file = Join-Path $TestDrive 'exportado.json'
        Export-AppSettings $file
        (Get-Content $file -Raw) | Should -Not -Match 'UltimaAutoLimpieza'

        $settings.UmbralGB = 5; $settings.UltimaAutoLimpieza = '2025-05-05'
        Save-Settings $settings
        Reset-Learning
        $imported = Import-AppSettings $file
        $imported.UmbralGB | Should -Be 77
        $imported.UltimaAutoLimpieza | Should -Be '2025-05-05'
        (Get-Learning).Aceptaciones.instaladores | Should -Be 5
    }

    It 'rechaza archivos que no son una exportación' {
        $file = New-File (Join-Path $TestDrive 'otro.json') -text '{"hola": 1}'
        { Import-AppSettings $file } | Should -Throw
    }
}

Describe 'Resumen mensual' {
    It 'suma lo liberado por mes y deja en cero los meses sin datos' {
        $now = Get-Date
        Write-Json $historyFile @{ Muestras = @(); Liberado = @(
            @{ Fecha = $now.ToString('o'); Bytes = 1GB }
            @{ Fecha = $now.ToString('o'); Bytes = 1GB }
            @{ Fecha = (Get-Date -Day 1).AddMonths(-2).ToString('o'); Bytes = 5GB }
            @{ Fecha = $now.AddYears(-2).ToString('o'); Bytes = 9GB }
        ) }
        $months = @(Get-MonthlyFreed 3)
        $months.Count | Should -Be 3
        $months[2].Bytes | Should -Be (2GB)
        $months[1].Bytes | Should -Be 0
        $months[0].Bytes | Should -Be (5GB)
    }
}

Describe 'Piloto automático' {
    BeforeAll { Install-AIEngine }
    AfterAll { Uninstall-AIEngine }

    It 'sin la IA limpia una vez por semana, sin pronóstico ni espera' {
        Uninstall-AIEngine
        Mock Get-Forecast { [pscustomobject]@{ BytesPorDia = -1GB; DiasHastaLleno = 3; Muestras = 20 } }
        $settings = @{ AutoLimpieza = $true; UmbralGB = 0; UltimaAutoLimpieza = (Get-Date).AddDays(-2).ToString('o') }
        Test-CleanupDue $settings 600 | Should -BeFalse
        $settings.UltimaAutoLimpieza = (Get-Date).AddDays(-8).ToString('o')
        Test-CleanupDue $settings 10 | Should -BeTrue
        Install-AIEngine
    }

    It 'espera a que no estés usando la compu, salvo que esté muy atrasado' {
        Mock Get-Forecast { $null }
        $settings = @{ AutoLimpieza = $true; UmbralGB = 0; UltimaAutoLimpieza = (Get-Date).AddDays(-8).ToString('o') }
        Test-CleanupDue $settings 10 | Should -BeFalse
        Test-CleanupDue $settings 600 | Should -BeTrue
        $settings.UltimaAutoLimpieza = (Get-Date).AddDays(-10).ToString('o')
        Test-CleanupDue $settings 10 | Should -BeTrue
    }

    It 'se adelanta si se juntó basura de verdad, y con poco lugar no se repite a cada rato' {
        Mock Get-Forecast { $null }; Mock Get-CleanerMemory { @{ Caches = @{}; Basura = @{ Fecha = (Get-Date).ToString('o'); Bytes = $script:junk } } }
        $settings = @{ AutoLimpieza = $true; UmbralGB = 0; UltimaAutoLimpieza = (Get-Date).AddDays(-2).ToString('o') }
        $script:junk = 200MB; Test-CleanupDue $settings 600 | Should -BeFalse
        $script:junk = 11GB; Test-CleanupDue $settings 600 | Should -BeTrue; Test-CleanupDue $settings 10 | Should -BeFalse -Because 'estás usando la compu'
        $settings = @{ AutoLimpieza = $true; UmbralGB = 900000; UltimaAutoLimpieza = (Get-Date).AddMinutes(-30).ToString('o') }
        Test-CleanupDue $settings 600 | Should -BeFalse; $settings.UltimaAutoLimpieza = (Get-Date).AddHours(-7).ToString('o'); Test-CleanupDue $settings 600 | Should -BeTrue
    }

    It 'aprende qué cachés se llenan enseguida y las deja un mes' {
        $memory = @{ Caches = @{} }; $now = [DateTime]'2026-12-01'
        $row = { param($id, $bytes, $kind = 'apps', $open = $false) [pscustomobject]@{ Id = $id; Categoria = $kind; Bytes = [long]$bytes; Abierta = $open } }
        $rows = @((& $row 'vuelve' 500MB), (& $row 'pesada' 5GB), (& $row 'tmp' 500MB 'temporales'), (& $row 'abierta' 500MB 'apps' $true))
        foreach ($week in 0..2) { @(Select-BusyCaches $rows $memory $false $now.AddDays(7 * $week)).Count | Should -Be 0 }
        @(Select-BusyCaches $rows $memory $false $now.AddDays(21)) | Should -Be @('vuelve')
        @(Select-BusyCaches $rows $memory $true $now.AddDays(22)).Count | Should -Be 0 -Because 'con poco lugar se limpia igual'
        $memory.Caches.vuelve = @{ Fecha = $now.ToString('o'); Bytes = 500MB; Vuelve = 3; Dejada = $now.ToString('o') }
        @(Select-BusyCaches $rows $memory $false $now.AddDays(20)) | Should -Be @('vuelve'); @(Select-BusyCaches $rows $memory $false $now.AddDays(31)).Count | Should -Be 0
        @(Select-BusyCaches @((& $row 'vuelve' 5MB)) $memory $false $now.AddDays(38)).Count | Should -Be 0; $memory.Caches.vuelve.Vuelve | Should -Be 0
    }

    It 'se corta si volvés o abrís un juego, salvo que falte lugar' {
        Test-KeepCleaning $true $false $false 600 | Should -BeTrue; Test-KeepCleaning $true $false $false 2 | Should -BeFalse -Because 'volviste'
        Test-KeepCleaning $true $true $false 2 | Should -BeTrue -Because 'falta lugar'; Test-KeepCleaning $false $false $false 2 | Should -BeTrue -Because 'ya estabas cuando empezó'
        Test-KeepCleaning $true $true $true 600 | Should -BeFalse -Because 'hay un juego'
        (& (Get-CleaningRule $true)) | Should -BeOfType [bool]
    }

    It 'con la ventana cerrada analiza una vez por día, aunque no haya nada para avisar' {
        $now = Get-Date; $ago = { param($days) $now.AddDays(-$days).ToString('o') }; $due = { param($told, $looked) Test-SuggestionDue @{ UltimoAvisoSugerencias = $told; UltimoAnalisis = $looked } $now }
        (& $due $null $null) | Should -BeTrue -Because 'nunca miró'
        (& $due $null (& $ago 0.2)) | Should -BeFalse -Because 'miró hace cinco horas y no había qué avisar'
        (& $due $null (& $ago 1.1)) | Should -BeTrue; (& $due (& $ago 3) (& $ago 2)) | Should -BeFalse -Because 'avisó esta semana'; (& $due (& $ago 8) (& $ago 2)) | Should -BeTrue
        (& $due $null (& $ago -5)) | Should -BeTrue -Because 'una fecha del futuro no puede frenarlo'; (& $due 'x' 'x') | Should -BeTrue
    }
    It 'después de una limpieza automática no vuelve a analizar todo si nadie mira' {
        $tree = [Management.Automation.Language.Parser]::ParseInput([IO.File]::ReadAllText("$source\Limpiador-IA.ps1"), [ref]$null, [ref]$null)
        . ([scriptblock]::Create(($tree.FindAll({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Start-IdleRefresh' }, $true) | Select-Object -First 1).Extent.Text))
        $script:runs = 0; function Start-Refresh($notify) { $script:runs++ }; function Request-Trim { }; function Get-Settings { @{ UltimoAnalisis = $script:looked } }
        $script:looked = (Get-Date).AddHours(-3).ToString('o'); $form = @{ Visible = $false }; $App = @{ Loaded = $true }; Start-IdleRefresh; $script:runs | Should -Be 0; $App.Loaded | Should -BeFalse -Because 'al abrir la ventana se mide de nuevo'
        $form.Visible = $true; Start-IdleRefresh; $script:runs | Should -Be 1; $form.Visible = $false; $script:looked = $null; Start-IdleRefresh; $script:runs | Should -Be 2
    }
    It 'retoma lo que quedó abierto apenas se cierra, y nada más' {
        $keepFile = $settingsFile; $settingsFile = Join-Path $TestDrive 'pend\ajustes.json'; [void][IO.Directory]::CreateDirectory("$TestDrive\pend")
        $bytes = New-Object byte[] 1MB
        foreach ($name in 'uno', 'dos', 'tres') { [void][IO.Directory]::CreateDirectory("$TestDrive\pend\$name"); $file = "$TestDrive\pend\$name\a.bin"; [IO.File]::WriteAllBytes($file, $bytes); [IO.File]::SetLastWriteTime($file, (Get-Date).AddDays(-60)); [IO.File]::SetLastAccessTime($file, (Get-Date).AddDays(-60)) }
        $script:opened = @('dos', 'uno')
        Mock Get-CacheCatalog { foreach ($name in 'uno', 'dos', 'tres') { @{ Id = $name; Nombre = $name; Categoria = 'apps'; Rutas = @("$TestDrive\pend\$name"); EdadDias = 0; Proceso = $name } } }
        Mock Test-Running { $script:opened -contains "$name" -or $script:opened -contains "$($args[0])" -or @($PesterBoundParameters.Values | Where-Object { $_ -is [string] -and $_ -in $script:opened }).Count -gt 0 }
        Mock Test-SafePath { $true }; Mock Test-PersonalPath { $false }; Mock Get-CleaningRule { { $true } }; Mock Add-FreedRecord { }; Mock Write-CleanupLog { }
        try {
            # Las que pesan menos de 100 MB no vale la pena perseguirlas.
            $rows = @([pscustomobject]@{ Id = 'a'; Bytes = 200MB }, [pscustomobject]@{ Id = 'b'; Bytes = 200MB }, [pscustomobject]@{ Id = 'c'; Bytes = 5MB }); $done = @([pscustomobject]@{ Omitida = $true }, [pscustomobject]@{ Omitida = $false }, [pscustomobject]@{ Omitida = $true })
            @(Select-PendingCaches $rows $done) | Should -Be @('a')
            Save-CleanerMemory @{ Caches = @{}; Pendientes = @('uno', 'dos'); PendientesFecha = (Get-Date).AddHours(-4).ToString('o') }
            Test-PendingDue (Get-CleanerMemory) 600 | Should -BeTrue; Test-PendingDue (Get-CleanerMemory) 10 | Should -BeFalse; Test-PendingDue @{ Pendientes = @() } 600 | Should -BeFalse
            $script:opened = @('dos'); $result = Invoke-PendingCleanup $null
            $result.Caches | Should -Be 1MB; $result.Pendientes | Should -Be 1; @((Get-CleanerMemory).Pendientes) | Should -Be @('dos')
            Test-Path "$TestDrive\pend\uno\a.bin" | Should -BeFalse; Test-Path "$TestDrive\pend\dos\a.bin" | Should -BeTrue; Test-Path "$TestDrive\pend\tres\a.bin" | Should -BeTrue -Because 'no estaba pendiente'
            Test-PendingDue (Get-CleanerMemory) 600 | Should -BeFalse -Because 'acaba de probar'
            # Cortada antes de empezar: todo queda para después y no se borra nada.
            $script:opened = @(); $rows = @(Measure-Catalog @(Get-CacheCatalog) $null | Where-Object { $_.Bytes })
            @(Invoke-CacheClean $rows $null 'Automática' $false { $false } | Where-Object Omitida).Count | Should -Be $rows.Count; Test-Path "$TestDrive\pend\dos\a.bin" | Should -BeTrue
        } finally { $settingsFile = $keepFile }
    }

    It 'se adelanta si el disco se va a llenar pronto' {
        Mock Get-Forecast { [pscustomobject]@{ BytesPorDia = -1GB; DiasHastaLleno = 10; Muestras = 20 } }
        $settings = @{ AutoLimpieza = $true; UmbralGB = 0; UltimaAutoLimpieza = (Get-Date).AddDays(-2).ToString('o') }
        Test-CleanupDue $settings 600 | Should -BeTrue
        Mock Get-Forecast { $null }
        Test-CleanupDue $settings 600 | Should -BeFalse
    }
}

Describe 'Discos virtuales' {
    It 'no falla si no hay WSL ni Docker' {
        { Get-VirtualDisks } | Should -Not -Throw
    }
}

Describe 'Consumo de recursos' {
    BeforeAll { $script:window = [IO.File]::ReadAllText((Join-Path (Split-Path -Parent $PSScriptRoot) 'Limpiador-IA.ps1')) }
    It 'después de limpiar cambia solo lo que se volvió a medir' {
        $rows = @([pscustomobject]@{ Id = 'a'; Bytes = 10 }, [pscustomobject]@{ Id = 'b'; Bytes = 20 }, [pscustomobject]@{ Id = 'c'; Bytes = 30 })
        $now = @(Merge-CacheRows $rows @([pscustomobject]@{ Id = 'b'; Bytes = 0 }))
        $now.Id | Should -Be @('a', 'b', 'c'); $now.Bytes | Should -Be @(10, 0, 30)
        @(Merge-CacheRows $rows @()).Bytes | Should -Be @(10, 20, 30)
        @(Merge-CacheRows @() @()).Count | Should -Be 0
    }
    It 'una revisión automática de Gemini no cuenta como una charla: no frena al guardián' {
        $window | Should -Match 'Charla = \[bool\]\$App\.Assist\.Tuya'
        $review = $window.Substring($window.IndexOf('function Complete-GeminiReview'), 1800)
        $review | Should -Not -Match 'Assist\.Tuya'
    }
    It 'un aviso que espera a que vuelvas no frena al guardián: se lo lleva él' {
        $window | Should -Match '\$App\.UpdateNote -and -not \(Test-UserAway\)'
        $window | Should -Match 'aviso = \$\(if \(\$App\.UpdateNote\)'
        $window | Should -Match '\$back\.aviso -and -not \$App\.UpdateNote'
    }
    It 'devuelve la memoria también con la ventana abierta' {
        $trim = $window.Substring($window.IndexOf('function Request-Trim'), 120)
        $trim | Should -Not -Match 'form\.Visible'
        $window | Should -Not -Match 'ClearScriptBlockCache'
    }
    It 'devuelve memoria a Windows y baja la prioridad de un hilo de fondo' {
        [Frugal]::Trim() | Should -BeGreaterThan 0
        { [Frugal]::Collect() } | Should -Not -Throw
        $result = [powershell]::Create().AddScript('[Frugal]::BeginBackground(); [Frugal]::EndBackground()').Invoke()
        @($result) | Should -Be @($true, $true)
    }
}

Describe 'Motor en C#' {
    BeforeAll {
        function New-Sized([string]$path, [long]$bytes) {
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
            $file = [IO.File]::Create($path); try { $file.SetLength($bytes) } finally { $file.Dispose() }
        }
        $script:place = Join-Path $TestDrive 'motor'
    }
    It 'reduce los nombres a letras y números, sin acentos' {
        [Engine]::Token('Cañón Pro – Edición 2.0') | Should -Be 'canonproedicion20'
        [Engine]::Token('7-Zip') | Should -Be '7zip'
        [Engine]::Token($null) | Should -Be ''
    }
    It 'encuentra todos los modelos que nombra un workflow, también si un nombre está adentro de otro' {
        $flows = Join-Path $place 'user\default'; [void][IO.Directory]::CreateDirectory($flows)
        [IO.File]::WriteAllText("$flows\uno.json", '{"a":"SDXL\\Anime-Estilo-V2.safetensors","b":"ojo"}')
        [IO.File]::WriteAllText("$flows\dos.json", '{"c":"xxanimanime-estilo"}')
        $names = 'anime-estilo-v2.safetensors', 'estilo.pt', 'estilo-v3.safetensors', 'ojos.pt', 'nime-e.ckpt'
        $use = [Engine]::ModelsUsed([string[]]$names, [string[]]@((Join-Path $place 'user'), 'C:\no\existe'), (Join-Path $place 'sin-imagenes'), 10, 1MB)
        $use.Workflows | Should -Be 2; $use.Images | Should -Be 0
        $use.Used | Should -Be @($true, $true, $false, $false, $true)
    }
    It 'busca modelos sin entrar en lo excluido ni en proyectos, y solo los de 100 MB o más' {
        $models = Join-Path $place 'models'
        New-Sized "$models\loras\si.safetensors" 120MB; New-Sized "$models\loras\chico.safetensors" 1MB; New-Sized "$models\loras\otro.zip" 120MB
        New-Sized "$models\venv\no.pt" 120MB; New-Sized "$models\guardados\no.ckpt" 120MB; New-Sized "$models\repo\no.bin" 120MB
        [void][IO.Directory]::CreateDirectory("$models\repo\.git")
        $found = Get-ModelFiles @($models, $models, 'C:\no\existe') @{ Exclusiones = @("$models\Guardados\") }
        @($found | ForEach-Object Name) | Should -Be @('si.safetensors')
    }
    It 'reconoce el uso de cada aplicación' {
        $keys = [string[]]@('C:\App\app.exe', 'C:\App\unins000.exe', 'C:\Otra\otra.exe', 'Familia_abcdefghijklm!App', 'Juego.Id')
        $starts = @{ 'Juego.Id' = 'juego'; 'Familia_abcdefghijklm!App' = 'juego' }
        [Engine]::UsesOf($keys, 'c:\app\', $null, @(), $null, 'app', $starts) | Should -Be @(0)
        [Engine]::UsesOf($keys, $null, $null, @('c:\otra\OTRA.exe'), $null, 'zzz', $starts) | Should -Be @(2)
        [Engine]::UsesOf($keys, $null, $null, @(), 'Familia_abcdefghijklm', 'juego', $starts) | Should -Be @(3)
        [Engine]::UsesOf($keys, $null, $null, @(), $null, 'juego', $starts) | Should -Be @(4)
    }
    It 'un programa cuenta como borrado solo si no queda en ningún lado' {
        $gone = [Engine]::Gone([string[]]@('C:\NoExiste1\Perdido\perdido.exe', 'C:\NoExiste1\Perdido\perdido.exe', 'C:\NoExiste1\x\explorer.exe', 'C:\Windows\nada.exe', 'C:\NoExiste1\Cosa\setup.exe'), [long[]]@(0, 5, 0, 0, 0), 'C:\Windows\', [string[]]@('explorer'))
        @($gone.Keys) | Should -Be @('perdido'); $gone['perdido'] | Should -Be 1
        $alive = [Engine]::Gone([string[]]@('C:\NoExiste1\y\explorer.exe', "$env:SystemRoot\explorer.exe"), [long[]]@(0, 0), 'Z:\', [string[]]@())
        $alive.ContainsKey('explorer') | Should -BeFalse
    }
    It 'reconoce el tipo de proyecto por el archivo que más pesa' {
        $code = Join-Path $place 'codigo'
        New-Sized "$code\web\setup.py" 1; New-Sized "$code\web\package.json" 1; New-Sized "$code\net\Cosa.CSPROJ" 1; New-Sized "$code\nada\leeme.txt" 1
        @([FileTools]::FindProjects($code, 3, [string[]]@()) | Sort-Object) | Should -Be @("dotnet|$code\net", "node|$code\web")
    }
    It 'lee los accesos directos y las aplicaciones del menú Inicio' {
        $folder = Join-Path $place 'inicio\sub'; [void][IO.Directory]::CreateDirectory($folder)
        $shell = New-Object -ComObject WScript.Shell; $link = $shell.CreateShortcut("$folder\Bloc.lnk"); $link.TargetPath = "$env:SystemRoot\System32\cmd.exe"; $link.Save()
        [IO.File]::WriteAllText("$folder\roto.lnk", 'no es un acceso')
        $found = @([Engine]::Shortcuts((Join-Path $place 'inicio')) | Where-Object { $_.Target })
        $found.Count | Should -Be 1; $found[0].Name | Should -Be 'Bloc'; $found[0].Target | Should -Be "$env:SystemRoot\System32\cmd.exe"
        # Se recuerda adónde lleva cada uno, pero si el archivo cambia se vuelve a leer, y si se borra ya no está.
        $link.TargetPath = "$env:SystemRoot\System32\where.exe"; $link.Save()
        @([Engine]::Shortcuts((Join-Path $place 'inicio')) | Where-Object { $_.Target })[0].Target | Should -Be "$env:SystemRoot\System32\where.exe"
        [IO.File]::Delete("$folder\Bloc.lnk"); @([Engine]::Shortcuts((Join-Path $place 'inicio')) | Where-Object { $_.Target }).Count | Should -Be 0
        { [Engine]::StartEntries() } | Should -Not -Throw
        @([Engine]::Running()).Count | Should -BeGreaterThan 0
    }
}

Describe 'Colores del tema en C#' {
    BeforeAll {
        $names = 'Background', 'Sidebar', 'Surface', 'Border', 'Ink', 'Muted', 'Accent', 'OnAccent', 'Hover', 'Selected', 'Track', 'Warn', 'Danger'
        $colors = @{}; $n = 1; foreach ($name in $names) { $colors[$name] = [Drawing.Color]::FromArgb(255, $n, $n, $n); $n++ }
        $hues = @{ cpu = [Drawing.Color]::Red; vent = [Drawing.Color]::Green }
    }
    It 'pinta cada control según lo que es y todo lo que tiene adentro' {
        $page = New-Object Windows.Forms.Panel; $page.Tag = 'page'
        $card = New-Object CardPanel; $card.Tag = 'accent'; $inner = New-Object Windows.Forms.Panel; $inner.Tag = ''
        $label = New-Object TextLabel; $label.Tag = 'warn'; $button = New-Object ModernButton; $tile = New-Object PerfTile; $tile.Name = 'cpu'
        $inner.Controls.AddRange(@($label, $button, $tile)); $card.Controls.Add($inner); $page.Controls.Add($card)
        try {
            [Painter]::Paint($page, $colors, $false, $hues, 'cpu')
            $page.BackColor | Should -Be $colors.Background; $card.BackColor | Should -Be $colors.Surface; $card.BorderColor | Should -Be $colors.Accent
            $inner.BackColor | Should -Be $colors.Surface; $label.ForeColor | Should -Be $colors.Warn; $button.BackColor | Should -Be $colors.Surface
            $button.AccentColor | Should -Be $colors.Accent; $tile.Hue | Should -Be ([Drawing.Color]::Red)
            $label.Tag = 'danger'; [Painter]::Paint($label, $colors, $false, $hues, 'cpu'); $label.ForeColor | Should -Be $colors.Danger
        } finally { $page.Dispose() }
    }
    It 'los márgenes siguen la escala y redondean como siempre' {
        foreach ($scale in 1, 1.25, 1.5) { foreach ($n in 0..30) { [Painter]::Pad($scale, $n, 0, 0, 0).Left | Should -Be ([int][Math]::Round($n * $scale)) } }
    }
}

Describe 'Las piezas de la ventana en C#' {
    BeforeAll { $font = New-Object Drawing.Font('Segoe UI', 10) }
    BeforeEach { $keep = [Maker]::Scale, [Maker]::Tips, [Maker]::PageLayout; [Maker]::Scale = 1.0; [Maker]::Tips = $null; [Maker]::PageLayout = $null }
    AfterEach { [Maker]::Scale = $keep[0]; [Maker]::Tips = $keep[1]; [Maker]::PageLayout = $keep[2] }
    AfterAll { $font.Dispose() }
    It 'las medidas siguen la escala y redondean como siempre' {
        [Maker]::Scale = 1.25
        [Maker]::S(10) | Should -Be ([int][Math]::Round(12.5)); [Maker]::S(-2) | Should -Be ([int][Math]::Round(-2.5))
        $box = [Maker]::Box('Left', 0, 'x'); $box.Height | Should -Be (New-Object Windows.Forms.Panel).Height; "$($box.Dock)" | Should -Be 'Left'
        [Maker]::Card(20, '').Padding.Left | Should -Be 25
    }
    It 'si los botones no entran, quedan con su ícono; el principal, solo si se pide' {
        $flow = [Maker]::Flow('None')
        try {
            $second = [Maker]::Button('Abrir la carpeta', 'x', $false, $font, $font); $main = [Maker]::Button('Limpiar todo ahora', 'x', $true, $font, $font); $flow.Controls.AddRange(@($second, $main))
            [Maker]::Compact($flow, 2000, $true); $second.Compact | Should -BeFalse; $main.Compact | Should -BeFalse
            [Maker]::Compact($flow, 10, $false); $second.Compact | Should -BeTrue; $main.Compact | Should -BeFalse
            [Maker]::Compact($flow, 10, $true); $main.Compact | Should -BeTrue
            [Maker]::Compact($flow, 2000, $true); $second.Compact | Should -BeFalse; $main.Compact | Should -BeFalse
        } finally { $flow.Dispose() }
        { [Maker]::Compact($null, 10, $false) } | Should -Not -Throw
    }
    It 'un cartel angosto pasa sus botones abajo y crece con el texto' {
        $form = New-Object Windows.Forms.Form; $card = [Maker]::Card(20, ''); $flow = [Maker]::Flow('None')
        try {
            $flow.Controls.Add([Maker]::Button('Revisar', 'x', $true, $font, $font)); $card.Size = New-Object Drawing.Size(1000, 64); $form.Controls.Add($card)
            $text = [Maker]::Label(('Un texto largo que ocupa varios renglones cuando la ventana queda angosta. ' * 3), $font, 'muted', $true)
            [Maker]::Banner($card, 'x', $font, $null, $text, $flow); $card.PerformLayout()
            "$($card.Controls['Botones'].Dock)" | Should -Be 'Right'; $wide = $card.Height
            $card.Width = 300; $card.PerformLayout(); $card.Controls | ForEach-Object { $_.PerformLayout() }
            "$($card.Controls['Botones'].Dock)" | Should -Be 'Bottom'; $card.Height | Should -BeGreaterThan $wide
        } finally { $form.Dispose() }
    }
    It 'con la letra más grande, el alto mínimo del cartel crece también' {
        $form = New-Object Windows.Forms.Form; $card = [Maker]::Card(20, ''); $flow = [Maker]::Flow('None'); $scale = [Maker]::Scale
        try {
            $card.Size = New-Object Drawing.Size(1000, 90); $form.Controls.Add($card)
            [Maker]::Banner($card, 'x', $font, $null, [Maker]::Label('Corto', $font, 'muted', $true), $flow); $card.PerformLayout()
            $card.Height | Should -Be 90; [Maker]::Scale = $scale * 1.5
            foreach ($one in @($card.Controls | Where-Object { $_ -is [Windows.Forms.TableLayoutPanel] })) { $one.PerformLayout() }
            $card.Height | Should -Be 135
        } finally { [Maker]::Scale = $scale; $form.Dispose() }
    }
    It 'al mostrar un bloque, los demás no cambian de lugar' {
        $form = New-Object Windows.Forms.Form
        try {
            $blocks = @(foreach ($n in 1..4) { [Maker]::Box('Top', 20, "$n") }); $blocks[1].Visible = $false; [Maker]::Stack($form, $blocks)
            $order = @($form.Controls | ForEach-Object { $_.Tag }); [Maker]::Show($blocks[1], $true)
            @($form.Controls | ForEach-Object { $_.Tag }) | Should -Be $order; $order | Should -Be @('4', '3', '2', '1')
        } finally { $form.Dispose() }
    }
}

Describe 'Restos de actualizaciones y lecturas rápidas' {
    BeforeAll {
        $place = Join-Path $TestDrive 'restos'
        foreach ($file in 'BraveSoftware\Brave-Browser\Application\1.2\Installer\chrome.7z', 'BraveSoftware\Brave-Browser\Application\1.2\Installer\setup.exe', 'BraveSoftware\Brave-Browser\Application\1.3\Installer\chrome.7z', 'algo-updater\pending\nueva.exe', 'algo-updater\installer.exe') {
            [void][IO.Directory]::CreateDirectory((Split-Path "$place\$file")); [IO.File]::WriteAllBytes("$place\$file", (New-Object byte[] 1000))
            if ($file -notlike '*1.3*') { [IO.File]::SetLastWriteTime("$place\$file", (Get-Date).AddDays(-30)) }
        }
    }
    It 'limpia solo el paquete de versiones anteriores y deja el que sirve para desinstalar' {
        $localAppData = $place
        $rows = @(Get-CacheCatalog (Get-Settings) $false | Where-Object { $_.Id -eq 'apps:instaladores' }); $rows.Count | Should -Be 1
        @($rows[0].Rutas) | Should -Be @("$place\BraveSoftware\Brave-Browser\Application\1.2\Installer\chrome.7z")
        [long]@(Measure-Catalog $rows $null)[0].Bytes | Should -Be 1000
        foreach ($path in $rows[0].Rutas) { [void][FileTools]::DeleteFiles($path, $rows[0].EdadDias, [string[]]@()) }
        $base = "$place\BraveSoftware\Brave-Browser\Application"
        [IO.File]::Exists("$base\1.2\Installer\chrome.7z") | Should -Be $false
        [IO.File]::Exists("$base\1.2\Installer\setup.exe") | Should -Be $true
        [IO.File]::Exists("$base\1.3\Installer\chrome.7z") | Should -Be $true
    }
    It 'el paquete que Brave usa para actualizarse se pregunta siempre y viene sin marcar' {
        $localAppData = $place; $settings = Get-Settings; $settings.Niveles = @{ paquetes = 'Automatico' }
        $rows = @(Get-CacheCatalog $settings $false | Where-Object { $_.Categoria -eq 'paquetes' })
        @($rows | ForEach-Object Id) | Should -Be @('paquete:brave')
        @($rows[0].Rutas) | Should -Be @("$place\BraveSoftware\Brave-Browser\Application\1.3\Installer\chrome.7z")
        Get-CategoryLevel $settings 'paquetes' | Should -Be 'Sugerido'
        $row = [pscustomobject]@{ Id = 'paquete:brave'; Nombre = 'Brave'; Categoria = 'paquetes'; Bytes = [long]5; Archivos = 1; Abierta = $false; SinMedir = $false; Entrada = $rows[0] }
        $plan = @(Get-DeepCleanPlan @($row) @() 0 $settings ([IO.Path]::GetPathRoot($place)))
        @($plan | ForEach-Object Id) | Should -Be @('todo|paquete:brave'); $plan[0].Marcado | Should -BeFalse
    }
    It 'de un actualizador, solo lo que quedó sin instalar' {
        $localAppData = $place
        $rows = @(Get-CacheCatalog (Get-Settings) $false | Where-Object { $_.Id -eq 'apps:actualizaciones' }); @($rows[0].Rutas) | Should -Be @("$place\algo-updater\pending")
        $rows[0].EdadDias | Should -Be 14
    }
    It 'un archivo en uso o que es un enlace no se borra' {
        $file = "$place\uso.7z"; [IO.File]::WriteAllBytes($file, (New-Object byte[] 10)); $open = [IO.File]::Open($file, 'Open', 'Read', 'Read')
        try { [FileTools]::DeleteFiles($file, 0, [string[]]@()).Failed | Should -Be 1 } finally { $open.Dispose() }
        [IO.File]::Exists($file) | Should -Be $true
    }
    It 'los datos guardados se leen en tablas y listas comunes, también vacías o una adentro de otra' {
        $read = ConvertTo-Hashtable (ConvertFrom-Json '{"Vacia":[],"Una":[1],"Listas":[[1,2],[],[null]],"Nada":null,"Tabla":{"Adentro":[{"z":1.5}]},"Texto":"hola"}')
        $read -is [hashtable] | Should -Be $true; $read.vacia -is [array] | Should -Be $true; $read.Vacia.Count | Should -Be 0
        $read.Una -is [array] | Should -Be $true; $read.Listas.Count | Should -Be 3; $read.Listas[0].Count | Should -Be 2; $read.Listas[1].Count | Should -Be 0; $read.Listas[2].Count | Should -Be 1
        $read.ContainsKey('Nada') | Should -Be $true; $read.TABLA.adentro[0] -is [hashtable] | Should -Be $true; $read.Tabla.Adentro[0].z | Should -Be 1.5; $read.Texto | Should -Be 'hola'
        $list = ConvertTo-Hashtable (ConvertFrom-Json '[{"a":1}]'); @($list)[0].a | Should -Be 1; $null -eq (ConvertTo-Hashtable $null) | Should -Be $true
    }
    It 'el motor solo, sin los ayudantes en C#, también lee los datos y no los toma por dañados' {
        $file = Join-Path $TestDrive 'suelto.json'; [IO.File]::WriteAllText($file, '{"Ok":true,"Lista":[[1],[]]}')
        $run = Join-Path $TestDrive 'suelto.ps1'
        $code = ". '$(Join-Path $source 'Motor.ps1')'`n" + '$r = Read-Json $args[0] @{ Ok = $false }; "$([bool](''PcLook'' -as [type]))|$($r.Ok)|$($r.Lista.Count)"'
        [IO.File]::WriteAllText($run, $code, (New-Object Text.UTF8Encoding($true)))
        @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $run $file)[-1] | Should -Be 'False|True|2'
        Test-Path -LiteralPath "$file.dañado" | Should -BeFalse
    }
    It 'el uso del procesador sale de dos lecturas, sin contar a la app' {
        [PcLook]::Use([long[]](0, 0, 0, 0), [long[]](0, 50, 100, 10)) | Should -Be 40
        [PcLook]::Use([long[]](0, 0, 0, 0), [long[]](0, 100, 100, 30)) | Should -Be 0
        [PcLook]::Use([long[]](0, 5, 5, 5), [long[]](0, 5, 5, 5)) | Should -Be 0
        [PcLook]::Cores() | Should -Be ([Environment]::ProcessorCount)
        @([PcLook]::Lanes('NO\EXISTE')) | Should -Be @(0, 0)
    }
}
