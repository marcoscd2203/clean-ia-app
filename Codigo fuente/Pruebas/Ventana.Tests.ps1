# La ventana en C# tiene que mostrar lo mismo que la de siempre: cada dato se compara con el que da el motor.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('MainWindow' -as [type])) {
        Add-Type -Path (@('Ayudantes.cs', 'Diagnostico.cs', 'Herramientas.cs', 'Guardia.cs', 'Ventana.cs') | ForEach-Object { Join-Path $source $_ }) -ReferencedAssemblies System.Windows.Forms, System.Drawing
    }
    . (Join-Path $source 'Motor.ps1')
    $place = Join-Path ([IO.Path]::GetTempPath()) ('ventana-' + [guid]::NewGuid().ToString('N')); [void][IO.Directory]::CreateDirectory($place)
    $historyFile = Join-Path $place 'historial.json'; $logFile = Join-Path $place 'registro.log'; $growthFile = Join-Path $place 'crecimiento.json'
    $now = Get-Date; $random = New-Object Random 7
    $samples = foreach ($i in 0..899) { @{ Fecha = $now.AddHours(-2 * (900 - $i)).ToString('o'); Libre = @{ 'C:\' = [long](100GB + $random.Next(-20000, 20000) * 1MB); 'D:\' = [long](300GB - $i * 7MB) } } }
    $freed = foreach ($i in 0..60) { @{ Fecha = $now.AddDays(-6 * $i).ToString('o'); Bytes = [long]($random.Next(-300, 5000) * 1MB); Origen = 'Cachés "á" \ prueba' } }
    Write-Json $historyFile @{ Muestras = @($samples); Liberado = @($freed) }
    $history = New-Object HistoryData ([Data]::Read($historyFile))
}
AfterAll { [IO.Directory]::Delete($place, $true) }

Describe 'Historial en C#' {
    It 'lee los datos igual que el motor' {
        $mine = [Data]::Parse('{ "A": [1, -2.5, true, null, "ñ\u00e1\n\"x\\"], "b": {}, "C": [] }')
        $mine['a'].Count | Should -Be 5; $mine['a'][0] | Should -Be 1; $mine['a'][1] | Should -Be -2.5; $mine['a'][2] | Should -BeTrue; $mine['a'][3] | Should -BeNullOrEmpty; $mine['a'][4] | Should -Be "ñá`n`"x\"
        $mine['B'].Count | Should -Be 0; $mine['c'].Count | Should -Be 0
        foreach ($bad in '{', '{"a":1', '[1,]', '{"a" 1}', '"x', '{} x', 'hola') { { [Data]::Parse($bad) } | Should -Throw }
        [IO.File]::WriteAllText("$place\roto.json", '{"a":'); [Data]::Read("$place\roto.json").Count | Should -Be 0; [Data]::Read("$place\no-esta.json").Count | Should -Be 0
    }
    It 'da el mismo espacio libre de <Dias> días en <Unidad>' -ForEach @(@{ Dias = 30; Unidad = 'C:\' }, @{ Dias = 90; Unidad = 'D:\' }, @{ Dias = 365; Unidad = 'C:\' }, @{ Dias = 30; Unidad = 'Z:\' }) {
        $old = @(Get-FreeSeries $Unidad $Dias); $new = @($history.Series($Unidad, $Dias, 400, (Get-Date)))
        $new.Count | Should -Be $old.Count
        (@($new | ForEach-Object { "$($_.When.Ticks) $($_.Bytes)" }) -join ';') | Should -Be (@($old | ForEach-Object { "$($_.Fecha.Ticks) $($_.Libre)" }) -join ';')
    }
    It 'suma lo mismo por mes' {
        foreach ($count in 6, 12) {
            $old = @(Get-MonthlyFreed $count); $new = @($history.Months($count, (Get-Date)))
            (@($new | ForEach-Object { "$($_.When.ToString('yyyy-MM')) $($_.Name) $($_.Bytes)" }) -join ';') | Should -Be (@($old | ForEach-Object { "$($_.Mes.ToString('yyyy-MM')) $($_.Nombre) $($_.Bytes)" }) -join ';')
        }
    }
    It 'escribe los tamaños y las fechas igual' {
        foreach ($bytes in 0, 1, 1023, 1024, 1536, 104857600, 123456789, 5368709120, 1234567890123, -4096) { [Data]::Size($bytes) | Should -Be (Format-Size $bytes) }
        foreach ($days in 0, 0.4, 1, 1.5, 2.5, 30, 61, 400, 800) { $date = (Get-Date).AddDays(-$days); [Data]::Age($date.ToString('o')) | Should -Be (Format-Age $date) }
    }
    It 'guarda un ajuste sin perder los demás, y el motor lo lee igual' {
        $file = "$place\ajustes.json"; $all = @{ Letra = 'Grande'; Exclusiones = @('C:\Mis "cosas"\ñandú', "dos`nrenglones"); Vacia = @(); Una = @(5); Niveles = @{ temporales = 'Nunca' }; Ventana = @{ Ancho = 1300; X = -8 }; Nada = $null; Numero = 1.5; Largo = 5368709120; TemaOscuro = $false }
        Write-Json $file $all; [Data]::Change($file, 'TemaOscuro', $true) | Should -BeTrue; $read = Read-Json $file @{}
        $read.TemaOscuro | Should -BeTrue; $read.Count | Should -Be $all.Count; $all.TemaOscuro = $true
        foreach ($key in $all.Keys) { (ConvertTo-Json $read[$key] -Compress -Depth 5) | Should -Be (ConvertTo-Json $all[$key] -Compress -Depth 5) }
        [IO.File]::WriteAllText($file, '{"Letra": "Gra'); [Data]::Change($file, 'TemaOscuro', $true) | Should -Be $false; [IO.File]::ReadAllText($file) | Should -Be '{"Letra": "Gra'
        @([IO.Directory]::GetFiles($place, '*.tmp')).Count | Should -Be 0
    }
    It 'elige el mismo tamaño de letra' {
        foreach ($size in 'Pequena', 'Mediana', 'Grande') { foreach ($room in @(640, 520, 700), @(1180, 760, 1040), @(1920, 1040, 1040), @(3840, 2100, 2100)) { [MainWindow]::TextZoom($size, $room[0], $room[1], $room[2]) | Should -Be (Get-TextZoom $size $room[0] $room[1] $room[2]) } }
    }
    It 'lee el registro igual' {
        foreach ($i in 1..30) { Write-CleanupLog 'Caché (Manual)' "Programa $i" ($i * 1MB) "$i archivos | con barra" }
        [IO.File]::AppendAllText($logFile, "un renglón roto`r`n")
        $old = @(Get-CleanupLog 20); $new = @([HistoryData]::Log([Data]::Shared($logFile), 20)); $new.Count | Should -Be $old.Count
        (@($new | ForEach-Object { "$($_.When.Ticks)|$($_.Action)|$($_.Source)|$($_.Bytes)|$($_.Detail)" }) -join ';') | Should -Be (@($old | ForEach-Object { "$($_.Fecha.Ticks)|$($_.Accion)|$($_.Origen)|$($_.Bytes)|$($_.Detalle)" }) -join ';')
    }
    It 'encuentra lo mismo que creció' {
        Write-Json $growthFile @{ Anterior = @{ Fecha = $now.AddDays(-7).ToString('o'); Tamaños = @{ 'C:\A' = 1GB; 'C:\B' = 5GB } }; Actual = @{ Fecha = $now.ToString('o'); Tamaños = @{ 'C:\A' = 3GB; 'C:\B' = 5GB; 'C:\Nueva' = 900MB } } }
        $old = @((Get-Growth).Carpetas); $new = @([HistoryData]::Growth([Data]::Read($growthFile), 200MB, 8))
        (@($new | ForEach-Object { "$($_.Path) $($_.More) $($_.Now) $($_.New)" }) -join ';') | Should -Be (@($old | ForEach-Object { "$($_.Ruta) $($_.Creció) $($_.Tamaño) $($_.Nueva)" }) -join ';')
    }
}
