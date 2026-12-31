# Pruebas de la cuarentena (Pester 5, Windows PowerShell 5.1). Trabajan en TestDrive:
# no tocan la cuarentena, el historial ni el registro de verdad.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) {
        Add-Type -Path (Join-Path $source 'Ayudantes.cs'), (Join-Path $source 'Diagnostico.cs'), (Join-Path $source 'Herramientas.cs'), (Join-Path $source 'Guardia.cs'), (Join-Path $source 'Limpieza.cs'), (Join-Path $source 'Sugerencias.cs'), (Join-Path $source 'Ventana.cs') -ReferencedAssemblies System.Windows.Forms, System.Drawing
    }
    . (Join-Path $source 'Motor.ps1')
    $dataFolder = Join-Path $TestDrive 'datos'
    $store = Join-Path $TestDrive 'cuarentena'
    $origin = Join-Path $TestDrive 'origen'
    $settingsFile = Join-Path $dataFolder 'ajustes.json'
    $learningFile = Join-Path $dataFolder 'aprendizaje.json'
    $historyFile = Join-Path $dataFolder 'historial.json'
    $quarantineFile = Join-Path $dataFolder 'cuarentena.json'
    $logFile = Join-Path $dataFolder 'registro.log'
    $settings = @{ Exclusiones = @(); DiasCuarentena = 14 }

    function New-Suggestion([string]$name) {
        [void][IO.Directory]::CreateDirectory($origin)
        $file = Join-Path $origin $name
        [IO.File]::WriteAllText($file, "contenido de $name")
        [pscustomobject]@{ Nombre = $name; Motivo = 'Prueba'; Categoria = 'instaladores'; Rutas = @($file); Original = $null }
    }
    function Add-Items([int]$count) {
        foreach ($n in 1..$count) { Move-ToQuarantine (New-Suggestion "archivo$n.exe") $settings }
    }
    # Un elemento que está en disco y no en la lista, con la fecha que se pida.
    function New-Orphan([DateTime]$date, [string]$name) {
        $id = $date.ToString('yyyyMMdd-HHmmss') + '-abc123'
        $folder = Join-Path $store "$id\1"
        [void][IO.Directory]::CreateDirectory($folder)
        [IO.File]::WriteAllText((Join-Path $folder $name), 'huérfano')
        return $id
    }
}

Describe 'Cuarentena con varios elementos' {
    BeforeEach {
        foreach ($folder in $dataFolder, $store, $origin) { if ([IO.Directory]::Exists($folder)) { [IO.Directory]::Delete($folder, $true) } }
        [void][IO.Directory]::CreateDirectory($dataFolder)
        Mock Get-QuarantineRoot { $store }
    }

    It 'sin nada guardado devuelve una lista vacía' {
        @(Get-Quarantine).Count | Should -Be 0
    }

    It 'conserva todos los elementos' {
        $ids = @(Add-Items 4 | ForEach-Object { $_.Id })
        $items = @(Get-Quarantine)
        $items.Count | Should -Be 4
        @($items | ForEach-Object { $_.Id }) | Should -Be $ids
        @($items | ForEach-Object { $_.Elementos[0].Guardado } | Where-Object { [IO.File]::Exists($_) }).Count | Should -Be 4
    }

    It 'restaura uno y deja los demás' {
        $items = @(Add-Items 3)
        Restore-Quarantine $items[1].Id
        [IO.File]::ReadAllText((Join-Path $origin 'archivo2.exe')) | Should -Be 'contenido de archivo2.exe'
        @(Get-Quarantine | ForEach-Object { $_.Nombre }) | Should -Be @('archivo1.exe', 'archivo3.exe')
    }

    It 'elimina uno por uno hasta vaciarla' {
        $left = 3
        foreach ($item in @(Add-Items 3)) {
            Remove-Quarantine $item.Id
            $left--
            @(Get-Quarantine).Count | Should -Be $left
        }
        @([IO.Directory]::GetDirectories($store)).Count | Should -Be 0
    }

    It 'borra solo lo vencido' {
        [void](Add-Items 3)
        $items = @(Get-Quarantine)
        $items[0].Vence = (Get-Date).AddDays(-1).ToString('o')
        $items[2].Vence = (Get-Date).AddMinutes(-1).ToString('o')
        Save-Quarantine $items
        Remove-ExpiredQuarantine | Should -Be 2
        @(Get-Quarantine | ForEach-Object { $_.Nombre }) | Should -Be @('archivo2.exe')
    }

    It 'no pisa un archivo que ya existe al restaurar' {
        $item = Add-Items 1
        [void](New-Suggestion 'archivo1.exe')
        { Restore-Quarantine $item.Id } | Should -Throw '*Ya existe*'
        @(Get-Quarantine).Count | Should -Be 1
    }

    It 'avisa si los archivos ya no están, en lugar de decir que restauró' {
        $item = Add-Items 1
        [IO.File]::Delete($item.Elementos[0].Guardado)
        { Restore-Quarantine $item.Id } | Should -Throw '*No encuentro sus archivos*'
    }
}

Describe 'Reparación de la cuarentena' {
    BeforeEach {
        foreach ($folder in $dataFolder, $store, $origin) { if ([IO.Directory]::Exists($folder)) { [IO.Directory]::Delete($folder, $true) } }
        [void][IO.Directory]::CreateDirectory($dataFolder)
        Mock Get-QuarantineRoot { $store }
    }

    It 'lee las listas anidadas que dejaban las versiones anteriores' {
        $json = '[{"value":[{"value":[{"Id":"a"}],"Count":1},{"Id":"b"}],"Count":2},{"Id":"c"}]'
        [IO.File]::WriteAllText($quarantineFile, $json)
        @(Get-Quarantine | ForEach-Object { $_.Id }) | Should -Be @('a', 'b', 'c')
    }

    It 'vuelve a anotar lo que quedó afuera y encuentra su lugar en el registro' {
        $date = (Get-Date).AddDays(-30)
        $id = New-Orphan $date 'Setup.exe'
        $original = Join-Path $origin 'Setup.exe'
        $line = "$($date.AddSeconds(1).ToString('yyyy-MM-dd HH:mm:ss')) -03:00 | Cuarentena (Manual) | Setup.exe | 8 bytes | $original"
        [IO.File]::WriteAllText($logFile, "$line`r`n")
        Repair-Quarantine @($store) | Should -Be 1
        $item = @(Get-Quarantine)[0]
        $item.Id | Should -Be $id
        $item.Elementos[0].Original | Should -Be $original
        [DateTime]::Parse($item.Vence) | Should -BeGreaterThan (Get-Date).AddDays(1)
        Restore-Quarantine $id
        [IO.File]::Exists($original) | Should -BeTrue
        # La segunda vez no hay nada para hacer.
        Repair-Quarantine @($store) | Should -Be 0
    }

    It 'sin registro propone una carpeta de recuperados' {
        [void](New-Orphan (Get-Date).AddDays(-3) 'Otro.exe')
        Repair-Quarantine @($store) | Should -Be 1
        @(Get-Quarantine)[0].Elementos[0].Original | Should -BeLike '*\Recuperado de la cuarentena\Otro.exe'
    }

    It 'no toca lo recién movido ni carpetas ajenas' {
        [void](New-Orphan (Get-Date) 'EnCurso.exe')
        [void][IO.Directory]::CreateDirectory((Join-Path $store 'otra cosa\1\algo'))
        Repair-Quarantine @($store) | Should -Be 0
        @(Get-Quarantine).Count | Should -Be 0
    }

    It 'no se queda con lo de otro usuario de la PC' {
        [void](New-Orphan (Get-Date).AddDays(-3) 'Ajeno.exe')
        Mock Test-ForeignOwner { $true }
        Repair-Quarantine @($store) | Should -Be 0
    }

    It 'reconoce como propias las carpetas que crea' {
        Test-ForeignOwner $dataFolder | Should -BeFalse
    }

    It 'elimina carpetas y archivos de solo lectura, sin seguir enlaces' {
        $folder = Join-Path $origin 'Juego'; $outside = Join-Path $TestDrive 'afuera'
        [void][IO.Directory]::CreateDirectory("$folder\datos\mas"); [void][IO.Directory]::CreateDirectory($outside)
        [IO.File]::WriteAllText("$folder\datos\a.bin", 'x'); [IO.File]::WriteAllText("$outside\importante.txt", 'x')
        cmd /c mklink /J "$folder\datos\enlace" "$outside" | Out-Null
        foreach ($path in "$folder\datos\a.bin", "$folder\datos\mas", "$folder\datos") { [IO.File]::SetAttributes($path, ([IO.File]::GetAttributes($path) -bor [IO.FileAttributes]::ReadOnly)) }
        Save-Quarantine @(@{ Id = 'solo-lectura'; Nombre = 'Juego'; Bytes = 1; Elementos = @(@{ Original = $folder; Guardado = "$store\solo-lectura\1\Juego" }) })
        [void][IO.Directory]::CreateDirectory("$store\solo-lectura\1")
        [IO.Directory]::Move($folder, "$store\solo-lectura\1\Juego")
        Remove-Quarantine 'solo-lectura'
        [IO.Directory]::Exists("$store\solo-lectura") | Should -BeFalse
        [IO.File]::Exists("$outside\importante.txt") | Should -BeTrue
        @(Get-Quarantine | Where-Object { $_.Id -eq 'solo-lectura' }).Count | Should -Be 0
    }

    It 'si algo está en uso borra el resto y lo deja en la lista con lo que queda' {
        [void][IO.Directory]::CreateDirectory("$store\en-uso\1\Juego")
        [IO.File]::WriteAllText("$store\en-uso\1\Juego\libre.bin", '12345'); [IO.File]::WriteAllText("$store\en-uso\1\Juego\usado.bin", '123')
        Save-Quarantine @(@{ Id = 'en-uso'; Nombre = 'Juego'; Bytes = 8; Elementos = @(@{ Original = "$origin\Juego"; Guardado = "$store\en-uso\1\Juego" }) })
        $open = [IO.File]::Open("$store\en-uso\1\Juego\usado.bin", 'Open', 'Read', 'None')
        try { { Remove-Quarantine 'en-uso' } | Should -Throw } finally { $open.Dispose() }
        [IO.File]::Exists("$store\en-uso\1\Juego\libre.bin") | Should -BeFalse
        [long]@(Get-Quarantine | Where-Object { $_.Id -eq 'en-uso' })[0].Bytes | Should -Be 3
        Remove-Quarantine 'en-uso'
        [IO.Directory]::Exists("$store\en-uso") | Should -BeFalse
    }

    It 'quita lo que ya no está en disco y conserva el resto' {
        $items = @(Add-Items 2)
        [IO.File]::Delete($items[0].Elementos[0].Guardado)
        Repair-Quarantine @($store) | Should -Be 0
        @(Get-Quarantine | ForEach-Object { $_.Nombre }) | Should -Be @('archivo2.exe')
    }

    It 'conserva lo que está en una unidad desconectada' {
        $free = 'Z', 'Y', 'X', 'W', 'V' | Where-Object { -not [IO.Directory]::Exists("${_}:\") } | Select-Object -First 1
        Save-Quarantine @(@{ Id = 'x'; Elementos = @(@{ Original = "${free}:\a"; Guardado = "${free}:\LimpiadorIA.Cuarentena\x\1\a" }) })
        Repair-Quarantine @($store) | Should -Be 0
        @(Get-Quarantine).Count | Should -Be 1
    }
}
