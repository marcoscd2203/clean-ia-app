# Pruebas del historial, las novedades y los duplicados de fotos (Pester 5, Windows PowerShell 5.1).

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
    [void][IO.Directory]::CreateDirectory($dataFolder)
    $news = "# Título`n## 2.2.0`n- Uno`n- Dos`n## 2.1.2`n- Tres`n## 2.1.1`n- Cuatro"
}

Describe 'Historial de espacio libre' {
    It 'conserva todo lo reciente y una medición por día de lo viejo' {
        $samples = @()
        foreach ($hours in 0..5) { $samples += @{ Fecha = (Get-Date).Date.AddDays(-200).AddHours($hours).ToString('o'); Libre = @{ 'C:\' = 1GB } } }
        foreach ($hours in 0..5) { $samples += @{ Fecha = (Get-Date).Date.AddDays(-10).AddHours($hours).ToString('o'); Libre = @{ 'C:\' = 2GB } } }
        $samples += @{ Fecha = (Get-Date).AddDays(-500).ToString('o'); Libre = @{ 'C:\' = 3GB } }
        Write-Json $historyFile @{ Muestras = $samples; Liberado = @() }
        Add-FreeSpaceSample
        @((Get-History).Muestras).Count | Should -Be 8
    }
    It 'devuelve como mucho los puntos pedidos, con el primero y el último' {
        $samples = @(foreach ($n in 200..1) { @{ Fecha = (Get-Date).AddHours(-$n).ToString('o'); Libre = @{ 'C:\' = $n } } })
        Write-Json $historyFile @{ Muestras = $samples; Liberado = @() }
        $series = @(Get-FreeSeries 'C:\' 30 50)
        $series.Count | Should -Be 50
        $series[0].Libre | Should -Be 200
        $series[-1].Libre | Should -Be 1
        @(Get-FreeSeries 'Z:\' 30).Count | Should -Be 0
    }
}

Describe 'Novedades' {
    It 'muestra todo lo que cambió desde la versión anterior' {
        $notes = @(Get-ReleaseNotes $news '2.2.0' '2.1.1')
        $notes.Version | Should -Be @('2.2.0', '2.1.2')
        $notes[0].Cambios | Should -Be @('Uno', 'Dos')
    }
    It 'sin versión anterior muestra solo la actual' { @(Get-ReleaseNotes $news '2.1.2').Version | Should -Be @('2.1.2') }
    It 'no adelanta versiones que todavía no tenés' { @(Get-ReleaseNotes $news '2.1.1' '2.1.0').Version | Should -Be @('2.1.1') }
    It 'la versión actual tiene novedades escritas' {
        $version = [IO.File]::ReadAllText((Join-Path $source 'version.txt')).Trim()
        @(Get-ReleaseNotes ([IO.File]::ReadAllText((Join-Path $source 'Novedades.txt'))) $version).Count | Should -Be 1
    }
    It 'limpia las marcas del texto de GitHub' {
        ConvertFrom-ReleaseBody "## Novedades`r`n- Algo **nuevo** y [otra](https://x.y)`r`n**Full Changelog**: https://z" | Should -Be "Novedades`n• Algo nuevo y otra"
    }
    It 'deja afuera lo que el Release trae para la página: descargas, requisitos, imágenes' {
        $body = New-ReleaseBody '9.9.9' @('Uno', 'Dos')
        ConvertFrom-ReleaseBody $body | Should -Be "Novedades de la 9.9.9`n• Uno`n• Dos"
        $body | Should -Match 'Setup-NitroSweep-9\.9\.9\.exe'
        $body | Should -Match 'releases/download/v9\.9\.9/NitroSweep\.exe'
        $body | Should -Match 'Windows 10'
    }
}

Describe 'Fotos repetidas' {
    It 'compara fotos desde 1 MB y otros archivos desde 50 MB' {
        $folder = Join-Path $TestDrive 'fotos'
        [void][IO.Directory]::CreateDirectory($folder)
        $bytes = New-Object byte[] 2MB
        (New-Object Random 7).NextBytes($bytes)
        foreach ($name in 'a.jpg', 'b.jpg', 'a.dat', 'b.dat') { [IO.File]::WriteAllBytes("$folder\$name", $bytes); Start-Sleep -Milliseconds 20 }
        Mock Test-SafePath { $true }
        $levels = @{}; foreach ($key in $Categories.Keys) { if ($key -ne 'duplicados') { $levels[$key] = 'Nunca' } }
        $settings = @{ DiasSinUso = 90; Niveles = $levels; Exclusiones = @(); CarpetasVigiladas = @($folder) }
        $found = @(Get-Suggestions $settings $null)
        $found.Count | Should -Be 1
        $found[0].Nombre | Should -Be 'b.jpg'
        $found[0].Original | Should -Be "$folder\a.jpg"
    }
}

Describe 'La aceptación de Gemini' {
    BeforeAll {
        $code = [IO.File]::ReadAllText((Join-Path $source 'Limpiador-IA.ps1')); $start = $code.IndexOf('function Show-NewsIfUpdated')
        $code = $code.Substring($start, $code.IndexOf('# ---- Ajustes', $start) - $start)
        $helper = [IO.File]::ReadAllText((Join-Path $source 'Asistente.ps1'))
        $helper = [regex]::Matches($helper, '(?m)^function Test-Assistant(Accepted|Alone)[^\r\n]*') | ForEach-Object { $_.Value }
    }
    BeforeEach {
        . ([scriptblock]::Create($code)); . ([scriptblock]::Create($helper -join "`n"))
        $script:asked = 0; $script:news = 0; $script:saved = @{ AsistentePermiso = 0 }; $captureDir = ''; $appVersion = '9.9.9'
        function Get-Settings { $script:saved }
        function Update-Setting($name, $value) { $script:saved[$name] = $value }
        function Show-AssistantTerms { $script:asked++ }
        function Show-News { $script:news++ }
    }
    It 'se pregunta en la primera ejecución y nunca más, aunque diga que no' {
        $App = @{ HadSettings = $false }; Show-NewsIfUpdated; Show-NewsIfUpdated
        $script:asked | Should -Be 1
        foreach ($next in '9.9.9', '10.0.0', '11.0.0') { $appVersion = $next; $App = @{ HadSettings = $true }; Show-NewsIfUpdated }
        $script:asked | Should -Be 1
        $script:news | Should -Be 2
    }
    It 'quien aceptó antes sigue charlando, y lo que se agregó después queda apagado' {
        Test-AssistantAccepted @{ AsistentePermiso = 0 } | Should -BeFalse
        Test-AssistantAccepted @{ AsistentePermiso = 2 } | Should -BeTrue
        Test-AssistantAlone @{ AsistentePermiso = 2; GeminiAyuda = $true } | Should -BeFalse
        Test-AssistantAlone @{ AsistentePermiso = 3; GeminiAyuda = $true } | Should -BeTrue
        Test-AssistantAlone @{ AsistentePermiso = 3; GeminiAyuda = $false } | Should -BeFalse
    }
}

Describe 'Aviso de versión nueva' {
    BeforeAll {
        Add-Type -AssemblyName System.Windows.Forms
        $code = [IO.File]::ReadAllText((Join-Path $source 'Limpiador-IA.ps1'))
        $start = $code.IndexOf('function Test-UpdateNeedsAdmin')
        $code = $code.Substring($start, $code.IndexOf("`nfunction Set-UpdateLater") - $start)
    }
    BeforeEach {
        . ([scriptblock]::Create($code))
        $script:installed = 0; $script:noticed = 0; $script:busy = $false; $script:alone = $true
        # Los avisos de Windows de verdad aparecerían en la pantalla de quien corre las pruebas.
        $script:toasts = @(); $script:breaks = $false
        function Show-Toast($title, $text, $tag) { $script:toasts += "$tag|$title|$($script:installed)"; $true }
        function Hide-Toast($tag) { $script:toasts += "borrado|$tag" }
        function Start-UpdateInstall($update) { if ($script:breaks) { throw 'no se pudo' }; $script:installed++; $script:last = $update }
        function Test-DoNotDisturb { $script:busy }
        $script:asks = $true; $script:using = $false
        function Test-ElevationPrompt { $script:asks }
        $script:onlyMe = $false; $script:failed = $null; $script:last = $null
        function Test-OnlyUser { $script:onlyMe }
        function Test-AppInUse { $script:using }
        function Get-Settings { @{ ActualizarSolo = $script:alone; ActualizacionFallida = $script:failed } }
        function Show-Balloon { $script:noticed++ }
        function Set-Status { }
        function Exit-App { }
        function Update-UpdateBanner { }
        $form = @{ Visible = $true }
        $UI = @{ UpdateTimer = @{ Interval = 60000 }; UpdateText = @{ Text = '' } }
        $App = @{ PendingUpdate = @{ Version = '9.9.9'; Todos = $false; Tipo = 'Inno' } }
    }
    It 'con la ventana abierta y sin usar avisa unos segundos antes y se instala sola' {
        Install-Update $false
        $script:installed | Should -Be 0
        $UI.UpdateText.Text | Should -Match '^Empiezo en (10|9) s'
        ($App.UpdateAt - (Get-Date)).TotalSeconds | Should -BeGreaterThan 7
        $App.UpdateAt = (Get-Date).AddSeconds(-1)
        Install-Update $false
        $script:installed | Should -Be 1
        $App.PendingUpdate | Should -BeNullOrEmpty
    }
    It 'no se instala sola si elegiste «Más tarde» o apagaste el ajuste' {
        $App.UpdateAt = (Get-Date).AddSeconds(-1); $App.UpdateLater = $true
        Install-Update $false
        $App.UpdateAt = (Get-Date).AddSeconds(-1); $App.UpdateLater = $false; $script:alone = $false
        Install-Update $false
        $script:installed | Should -Be 0
    }
    It 'con el ajuste apagado la ofrece igual: un globo por día desde la bandeja, y se instala si lo pedís' {
        $script:alone = $false
        Install-Update $false
        $script:noticed | Should -Be 0
        $form.Visible = $false
        $script:busy = $true; Install-Update $false; $script:noticed | Should -Be 0
        $script:busy = $false; Install-Update $false; Install-Update $false
        $script:noticed | Should -Be 1
        $App.UpdateNotice = (Get-Date).AddHours(-25); Install-Update $false
        $script:noticed | Should -Be 2
        $script:installed | Should -Be 0
        $App.PendingUpdate | Should -Not -BeNullOrEmpty
        $UI.UpdateTimer.Interval | Should -Be 60000
        Install-Update $true
        $script:installed | Should -Be 1
    }
    It 'una limpieza o la pantalla completa reinician la cuenta' {
        $App.UpdateAt = (Get-Date).AddSeconds(-1); $App.Job = @{ }; $App.Job.Nombre = 'limpieza'
        Install-Update $false
        $App.UpdateAt | Should -BeNullOrEmpty
        $App.Job = $null; $App.UpdateAt = (Get-Date).AddSeconds(-1); $script:busy = $true
        Install-Update $false
        $App.UpdateAt | Should -BeNullOrEmpty
        $script:installed | Should -Be 0
    }
    It 'desde la bandeja se instala enseguida, salvo que Windows pida permiso' {
        $form.Visible = $false
        $App.PendingUpdate.Todos = $true
        Install-Update $false
        $script:installed | Should -Be 0
        $script:noticed | Should -Be 1
        $App.PendingUpdate.Todos = $false
        Install-Update $false
        $script:installed | Should -Be 1
    }
    It 'si me estás usando espera, mira seguido y se instala al quedar libre' {
        $script:using = $true; $App.UpdateAt = (Get-Date).AddSeconds(-1)
        Install-Update $false
        $script:installed | Should -Be 0
        $App.UpdateAt | Should -BeNullOrEmpty
        $UI.UpdateTimer.Interval | Should -Be 5000
        $UI.UpdateText.Text | Should -Match '^Apenas dejes de usarme'
        $script:using = $false
        Install-Update $false
        $App.UpdateAt = (Get-Date).AddSeconds(-1)
        Install-Update $false
        $script:installed | Should -Be 1
    }
    It 'desde la bandeja se instala sola para todos los usuarios si Windows no pregunta' {
        $form.Visible = $false; $App.PendingUpdate.Todos = $true; $script:asks = $false
        Install-Update $false
        $script:installed | Should -Be 1
        $script:noticed | Should -Be 0
    }
    It 'si nadie más usa la PC, el permiso sirve para pasar a tu cuenta y es el último' {
        $App.PendingUpdate.Todos = $true; $script:onlyMe = $true
        Update-UpdateText 0; $UI.UpdateText.Text | Should -Match 'por última vez'
        Install-Update $true; $script:last.Mudar | Should -BeTrue
    }
    It 'no se muda si hay otras cuentas, si la vez anterior falló, si es una vuelta atrás o si es el MSI' {
        foreach ($case in @{}, @{ Falla = @{ Version = '9.9.8' }; Sola = $true }, @{ Atras = $true; Sola = $true }, @{ Tipo = 'Msi'; Sola = $true }, @{ Suya = $true; Sola = $true }) {
            $script:onlyMe = [bool]$case.Sola; $script:failed = $case.Falla; $script:last = $null
            $App.PendingUpdate = @{ Version = '9.9.9'; Todos = -not $case.Suya; Tipo = $(if ($case.Tipo) { $case.Tipo } else { 'Inno' }); Anterior = [bool]$case.Atras }
            Install-Update $true; $script:last | Should -Not -BeNullOrEmpty; [bool]$script:last.Mudar | Should -BeFalse
        }
    }
    It 'al terminar un trabajo vuelve a intentarlo' {
        $form.Visible = $false; $App.Job = @{ Nombre = 'limpieza' }
        Install-Update $false
        $script:installed | Should -Be 0
        $App.Job = $null
        Install-Update $false
        $script:installed | Should -Be 1
    }
    It 'avisa que empieza justo antes de instalar, y no mientras espera' {
        $script:using = $true; Install-Update $false; $script:toasts.Count | Should -Be 0
        $script:using = $false; $App.UpdateAt = (Get-Date).AddSeconds(-1); Install-Update $false
        $script:toasts -join ';' | Should -Be 'version|Actualizando a la versión 9.9.9…|0'
    }
    It 'si no pudo empezar, borra el aviso' {
        $script:breaks = $true; Install-Update $true
        $script:toasts[-1] | Should -Be 'borrado|version'
    }
    It 'si lo pedís, se instala sin esperar' {
        $App.PendingUpdate.Todos = $true
        Install-Update $true
        $script:installed | Should -Be 1
    }
}

Describe 'Búsqueda de versiones cada 5 minutos' {
    BeforeAll {
        $code = [IO.File]::ReadAllText((Join-Path $source 'Limpiador-IA.ps1'))
        $start = $code.IndexOf('function Invoke-UpdateTick')
        $code = $code.Substring($start, $code.IndexOf('# Instala la versión publicada antes de esta') - $start)
    }
    BeforeEach {
        . ([scriptblock]::Create($code))
        $script:checks = 0; $script:alone = $true
        $appVersion = '9.9.0'; $launcherPath = 'C:\prueba\CleanIAApp.exe'
        function Get-Settings { @{ ActualizarSolo = $script:alone; ActualizacionFallida = $null; VersionOmitida = '' } }
        function Start-UpdateCheck { $script:checks++ }
        function Install-Update { }
        function Update-UpdateBanner { }
        function New-Answer([string]$version) { @{ IsCompleted = $true; Status = 'RanToCompletion'; Result = "https://github.com/x/y/releases/tag/v$version" } }
        $UI = @{ UpdateTimer = @{ Interval = 60000 } }
        $App = @{ UpdateNext = (Get-Date).AddMinutes(5) }
    }
    It 'busca también con «Actualizarme sola» apagado' {
        foreach ($on in $true, $false) { $script:alone = $on; $App.Probe = New-Answer '9.9.1'; Invoke-UpdateTick }
        $script:checks | Should -Be 2
        $App.Probe = New-Answer '9.9.0'; Invoke-UpdateTick
        $script:checks | Should -Be 2
    }
    It 'si una espera y sale otra, se queda con la última' {
        $App.PendingUpdate = @{ Version = '9.9.1' }
        $App.Probe = New-Answer '9.9.1'; Invoke-UpdateTick
        $script:checks | Should -Be 0
        $App.PendingUpdate.Version | Should -Be '9.9.1'
        $App.Probe = New-Answer '9.9.2'; Invoke-UpdateTick
        $script:checks | Should -Be 1
        $App.PendingUpdate | Should -BeNullOrEmpty
    }
    It 'no cambia la que ya está por instalarse ni la que pediste' {
        foreach ($state in @{ UpdateAt = Get-Date }, @{ UpdateAsked = $true }) {
            $App = @{ UpdateNext = (Get-Date).AddMinutes(5); PendingUpdate = @{ Version = '9.9.1' }; Probe = New-Answer '9.9.2' }
            foreach ($name in $state.Keys) { $App[$name] = $state[$name] }
            Invoke-UpdateTick
            $App.PendingUpdate.Version | Should -Be '9.9.1'
        }
        $script:checks | Should -Be 0
    }
}
