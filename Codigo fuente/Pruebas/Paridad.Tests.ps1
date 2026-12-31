# Que la ventana en C# no pierda nada de la versión completa: la lista sale del código y se marca en documentos\PARIDAD.md.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot; $file = Join-Path (Split-Path -Parent $source) 'documentos\PARIDAD.md'
    . (Join-Path $source 'Paridad.ps1')
    $items = @(if (Test-Path (Join-Path $source 'Limpiador-IA.ps1')) { Get-InterfaceItems $source }); $marks = Read-Parity $file
}

Describe 'No se pierde ninguna función' {
    It 'todo lo de la versión completa está en la lista' {
        if ([IO.File]::Exists("$source\Limpiador-IA.ps1")) { $items.Count | Should -BeGreaterThan 500 }
        @($items | ForEach-Object { "$($_.Lugar)|$($_.Tipo): $($_.Texto)" } | Where-Object { -not $marks.ContainsKey($_) }) -join "`n" | Should -BeNullOrEmpty -Because 'lo nuevo se suma corriendo Paridad.ps1'
    }
    It 'lo marcado como hecho está de verdad en la ventana en C#' {
        $code = [string]::Join("`n", @(Get-ChildItem $source -Filter Ventana*.cs | ForEach-Object { [IO.File]::ReadAllText($_.FullName) }))
        @($marks.Keys | Where-Object { $marks[$_] -and $_ -match '^[^|]+\|(Pestaña|Botón|Columna|Casilla|Tarjeta): (.+)$' -and -not $code.Contains("`"$($Matches[2])`"") }) -join "`n" | Should -BeNullOrEmpty
    }
    It 'la versión completa no se saca mientras falte algo' {
        $left = @($marks.Keys | Where-Object { -not $marks[$_] }).Count; $build = [IO.File]::ReadAllText("$source\Traducir.ps1")
        if ($left) { ([IO.File]::Exists("$source\Limpiador-IA.ps1") -and $build.Contains('Limpiador-IA.ps1')) | Should -BeTrue -Because "faltan $left cosas" }
    }
}
