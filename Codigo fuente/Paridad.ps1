# Todo lo que tiene la versión completa, contado desde su código: pestañas, botones, menús, casillas, columnas, ventanas, ajustes, mejoras y herramientas.
# «documentos\PARIDAD.md» marca qué ya está en la ventana en C#. Mientras quede algo sin marcar, la prueba no deja sacar la versión completa.
#   powershell -File Paridad.ps1          rehace la lista y conserva las marcas
param([switch]$Mostrar)

function Get-InterfaceItems([string]$source) {
    $seen = New-Object 'Collections.Generic.HashSet[string]'; $out = New-Object 'Collections.Generic.List[object]'
    $add = { param($place, $kind, $text) $text = ([string]$text).Trim(); if ($text -and $seen.Add("$place|$kind|$text")) { $out.Add([pscustomobject]@{ Lugar = $place; Tipo = $kind; Texto = $text }) } }
    $is = { param($type) { param($n) $n -is $type }.GetNewClosure() }
    $tree = [Management.Automation.Language.Parser]::ParseFile((Join-Path $source 'Limpiador-IA.ps1'), [ref]$null, [ref]$null)
    $kinds = @{ 'New-Button' = 'Botón'; 'New-MenuButton' = 'Botón'; 'New-Check' = 'Casilla'; 'New-SettingsCard' = 'Tarjeta'; 'New-NumberRow' = 'Número'; 'New-FolderBox' = 'Lista'; 'New-AskButton' = 'Gemini'; 'New-List' = 'Columna' }
    $page = 'Marco'
    foreach ($call in $tree.FindAll((& $is ([Management.Automation.Language.CommandAst])), $true) | Sort-Object { $_.Extent.StartOffset }) {
        $name = $call.GetCommandName(); $parts = @($call.CommandElements | Select-Object -Skip 1)
        $owner = $call.Parent; while ($owner -and $owner -isnot [Management.Automation.Language.FunctionDefinitionAst]) { $owner = $owner.Parent }
        if ($name -eq 'New-Page' -and -not $owner -and $parts.Count) { $page = [string]$parts[0].Value; & $add $page 'Pestaña' $page; continue }
        if (-not $kinds.ContainsKey([string]$name)) { continue }
        $place = if ($owner) { "Ventana $($owner.Name)" } else { $page }
        # El texto puede salir de una cuenta («Sí» o «No»): se anotan todos los que pueda mostrar.
        $from = if ($name -eq 'New-List') { $parts | Select-Object -First 1 } elseif ($name -eq 'New-MenuButton') { $parts[0], $parts[-1] } elseif ($name -in 'New-NumberRow', 'New-FolderBox') { $parts[2] } else { $parts | Select-Object -First 1 }
        foreach ($part in @($from | Where-Object { $_ })) {
            foreach ($text in $part.FindAll((& $is ([Management.Automation.Language.StringConstantExpressionAst])), $true)) {
                if ($text.StringConstantType -eq 'BareWord') { continue }
                $up = $text.Parent; $inside = $false; while ($up -and $up -ne $part) { if ($up -is [Management.Automation.Language.ScriptBlockExpressionAst]) { $inside = $true }; $up = $up.Parent }
                if (-not $inside) { & $add $place $kinds[$name] $text.Value }
            }
        }
    }
    foreach ($function in $tree.FindAll((& $is ([Management.Automation.Language.FunctionDefinitionAst])), $true)) { if ($function.Name -match '^(Show|Open)-') { & $add 'Ventanas y avisos' 'Función' $function.Name } }
    foreach ($key in $tree.FindAll({ param($n) $n -is [Management.Automation.Language.MemberExpressionAst] -and $n.Extent.Text -match '^\$_\.KeyCode$' }, $true)) { if ($key.Parent -is [Management.Automation.Language.BinaryExpressionAst]) { & $add 'Teclado' 'Tecla' $key.Parent.Right.Extent.Text.Trim("'") } }
    $motor = [Management.Automation.Language.Parser]::ParseFile((Join-Path $source 'Motor.ps1'), [ref]$null, [ref]$null)
    $read = $motor.FindAll({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Read-Settings' }, $true) | Select-Object -First 1
    foreach ($pair in ($read.FindAll((& $is ([Management.Automation.Language.HashtableAst])), $true) | Select-Object -First 1).KeyValuePairs) { & $add 'Ajustes guardados' 'Ajuste' $pair.Item1.Extent.Text }
    foreach ($file in @('Optimizar.ps1', 'Mejoras'), @('Diagnostico.ps1', 'Revisiones de Diagnóstico'), @('Herramientas.ps1', 'Herramientas'), @('Utiles.ps1', 'Útiles'), @('Limpiador-IA.ps1', 'Catálogos de la ventana')) {
        $path = Join-Path $source $file[0]; if (-not (Test-Path -LiteralPath $path)) { continue }
        foreach ($table in ([Management.Automation.Language.Parser]::ParseFile($path, [ref]$null, [ref]$null)).FindAll((& $is ([Management.Automation.Language.HashtableAst])), $true)) {
            $id = @($table.KeyValuePairs | Where-Object { $_.Item1.Extent.Text -eq 'Id' })[0]; $label = @($table.KeyValuePairs | Where-Object { $_.Item1.Extent.Text -in 'Nombre', 'Titulo' })[0]
            if ($id -and $label -and $id.Item2.Extent.Text -match "^'([^']+)'$") { $code = $Matches[1]; if ($label.Item2.Extent.Text -notmatch 'de ejemplo|^.Telemetría de Windows' -and $label.Item2.Extent.Text -match "^'([^']+)'$") { & $add $file[1] 'Opción' "$code · $($Matches[1])" } }
        }
    }
    # Cada revisión de Diagnóstico es un renglón que arma Get-Diagnosis: su código y su nombre son los dos primeros textos.
    $check = [Management.Automation.Language.Parser]::ParseFile((Join-Path $source 'Diagnostico.ps1'), [ref]$null, [ref]$null).FindAll({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Get-Diagnosis' }, $true) | Select-Object -First 1
    foreach ($call in $check.FindAll((& $is ([Management.Automation.Language.CommandAst])), $true)) { if ($call.CommandElements[0].Extent.Text -eq '$row') { $texts = @($call.CommandElements | Where-Object { $_ -is [Management.Automation.Language.StringConstantExpressionAst] -and $_.StringConstantType -ne 'BareWord' }); if ($texts.Count -gt 1) { & $add 'Revisiones de Diagnóstico' 'Revisión' "$($texts[0].Value) · $($texts[1].Value)" } } }
    return $out.ToArray()
}

# Lo que dice el documento: renglón → hecho o no.
function Read-Parity([string]$path) {
    $done = @{}; $place = ''
    if (Test-Path -LiteralPath $path) { foreach ($line in [IO.File]::ReadAllLines($path)) { if ($line -match '^## (.+?)(?: \(\d+ de \d+\))?$') { $place = $Matches[1] } elseif ($line -match '^- \[( |x)\] (.+)$') { $done["$place|$($Matches[2])"] = $Matches[1] -eq 'x' } } }
    return $done
}

function Write-Parity($items, [string]$path) {
    $done = Read-Parity $path; $total = @($items).Count; $ready = @($items | Where-Object { $done["$($_.Lugar)|$($_.Tipo): $($_.Texto)"] }).Count
    $lines = New-Object 'Collections.Generic.List[string]'
    $lines.Add('# Que no se pierda nada'); $lines.Add(''); $lines.Add("Lo que tiene la versión completa y si ya está en la ventana en C#: **$ready de $total**. La lista la hace ``Paridad.ps1`` desde el código; acá se marca con una x, a mano y después de probarlo."); $lines.Add('')
    $lines.Add('La versión completa no se saca hasta que esté todo marcado: lo controla `Pruebas/Paridad.Tests.ps1`.')
    foreach ($group in $items | Group-Object Lugar) {
        $lines.Add(''); $lines.Add("## $($group.Name) ($(@($group.Group | Where-Object { $done["$($_.Lugar)|$($_.Tipo): $($_.Texto)"] }).Count) de $($group.Count))"); $lines.Add('')
        foreach ($item in $group.Group) { $text = "$($item.Tipo): $($item.Texto)"; $lines.Add("- [$(if ($done["$($item.Lugar)|$text"]) { 'x' } else { ' ' })] $text") }
    }
    [IO.File]::WriteAllText($path, ($lines -join "`r`n") + "`r`n", (New-Object Text.UTF8Encoding($false)))
}

if ($MyInvocation.InvocationName -ne '.') {
    $file = Join-Path (Split-Path -Parent $PSScriptRoot) 'documentos\PARIDAD.md'; $items = Get-InterfaceItems $PSScriptRoot
    if ($Mostrar) { $items | Format-Table -AutoSize } else { Write-Parity $items $file; "$(@($items).Count) cosas en $file" }
}
