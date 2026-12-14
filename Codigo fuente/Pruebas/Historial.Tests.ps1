# Pruebas del historial, las novedades y los duplicados de fotos (Pester 5, Windows PowerShell 5.1).

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) {
        Add-Type -Path (Join-Path $source 'Ayudantes.cs') -ReferencedAssemblies System.Windows.Forms, System.Drawing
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

Describe 'Aviso de versión nueva' {
    BeforeAll { $ui = [IO.File]::ReadAllText((Join-Path $source 'Limpiador-IA.ps1')) }
    It 'con la ventana abierta no se instala sin que lo pidas' {
        $start = $ui.IndexOf('function Install-Update(')
        . ([scriptblock]::Create($ui.Substring($start, $ui.IndexOf("`nfunction Update-UpdateBanner") - $start)))
        $script:installed = 0
        function Start-UpdateInstall { $script:installed++ }
        function Test-DoNotDisturb { $false }
        function Show-Balloon { $script:noticed = $true }
        function Exit-App { }
        function Update-UpdateBanner { }
        $form = @{ Visible = $true }
        $App = @{ PendingUpdate = @{ Version = '9.9.9'; Todos = $false; Tipo = 'Inno' } }
        Install-Update $false
        $script:installed | Should -Be 0
        $form.Visible = $false
        $App.PendingUpdate.Todos = $true
        Install-Update $false
        $script:installed | Should -Be 0
        $script:noticed | Should -BeTrue
        $App.PendingUpdate.Todos = $false
        Install-Update $false
        $script:installed | Should -Be 1
        $App.PendingUpdate = @{ Version = '9.9.9'; Todos = $true; Tipo = 'Inno' }
        $form.Visible = $true
        Install-Update $true
        $script:installed | Should -Be 2
    }
}
