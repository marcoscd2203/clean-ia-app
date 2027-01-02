# Arma la versión en inglés de los scripts al compilar. El código se escribe en español; las traducciones están en Idiomas\en.txt.
# Trabaja con el árbol del propio PowerShell: solo cambia textos, nunca instrucciones.
#   .\Traducir.ps1 -Faltan        muestra los textos que no tienen traducción
param([switch]$Faltan, [string]$Volcar)

$languageFolder = $PSScriptRoot
$scriptNames = 'Limpiador-IA.ps1', 'Motor.ps1', 'Aplicaciones.ps1', 'Optimizar.ps1', 'Asistente.ps1', 'Diagnostico.ps1', 'Herramientas.ps1', 'Cuidado.ps1', 'Utiles.ps1'

# «es> texto» y debajo «en> texto»; «en> =» o «igual> uno ; otro» quieren decir que queda igual. Los saltos de renglón van como \n.
function Read-Translations([string]$file = (Join-Path $languageFolder 'Idiomas\en.txt')) {
    $table = New-Object 'Collections.Generic.Dictionary[string,string]' ([StringComparer]::Ordinal)
    $key = $null
    foreach ($line in [IO.File]::ReadAllLines($file, [Text.Encoding]::UTF8)) {
        if ($line.StartsWith('es> ')) { $key = $line.Substring(4).Replace('\n', "`n") }
        elseif ($line.StartsWith('en> ') -and $null -ne $key) {
            if ($table.ContainsKey($key)) { throw "Traducción repetida: $key" }
            $text = $line.Substring(4).Replace('\n', "`n"); $table[$key] = $(if ($text -ceq '=') { $key } else { $text }); $key = $null
        }
        elseif ($line.StartsWith('igual> ')) { foreach ($word in ($line.Substring(7) -split ' ; ')) { $table[$word] = $word } }
    }
    , $table
}

function Read-Tree([string]$code) {
    $errors = $null; $tokens = $null
    $tree = [Management.Automation.Language.Parser]::ParseInput($code, [ref]$tokens, [ref]$errors)
    if ($errors) { throw "No pude leer el código: $($errors[0].Message) (línea $($errors[0].Extent.StartLineNumber))" }
    $tree
}

# Un texto que en realidad es código para otro PowerShell.
function Test-CodeText([string]$text) {
    if ($text -notmatch '\$(progress|entrada|settings|script:)') { return $false }
    $errors = $null; $tokens = $null
    [void][Management.Automation.Language.Parser]::ParseInput($text, [ref]$tokens, [ref]$errors)
    -not $errors
}

function Get-Children($node) {
    $node.FindAll({ param($x) $x -is [Management.Automation.Language.StringConstantExpressionAst] -or $x -is [Management.Automation.Language.ExpandableStringExpressionAst] }, $true)
}

# ¿Este texto está donde el programa lo compara o lo usa de clave?
function Test-IdentifierPlace($node) {
    $up = $node.Parent; $child = $node
    while ($up -is [Management.Automation.Language.ArrayLiteralAst] -or $up -is [Management.Automation.Language.ArrayExpressionAst] -or $up -is [Management.Automation.Language.ParenExpressionAst] -or $up -is [Management.Automation.Language.CommandExpressionAst] -or
           $up -is [Management.Automation.Language.PipelineAst] -or $up -is [Management.Automation.Language.StatementBlockAst]) { $child = $up; $up = $up.Parent }
    if ($up -is [Management.Automation.Language.BinaryExpressionAst]) { "$($up.Operator)" -notin 'Format', 'Plus', 'Join', 'Or', 'And' }
          elseif ($up -is [Management.Automation.Language.IndexExpressionAst]) { $up.Index -eq $child }
          elseif ($up -is [Management.Automation.Language.HashtableAst]) { [bool]@($up.KeyValuePairs | Where-Object { $_.Item1 -eq $child }).Count }
          elseif ($up -is [Management.Automation.Language.SwitchStatementAst]) { [bool]@($up.Clauses | Where-Object { $_.Item1 -eq $child }).Count }
          elseif ($up -is [Management.Automation.Language.InvokeMemberExpressionAst]) { $up.Member -ne $child -and "$($up.Member)" -in 'Contains', 'StartsWith', 'EndsWith', 'IndexOf', 'ContainsKey', 'Replace', 'Split' }
}

# Palabras que el programa compara, usa de clave o comparte con C#: si se tradujeran, dejaría de entenderse a sí mismo. Se traducen recién al mostrarlas.
function Get-Identifiers([string[]]$codes, [string]$native) {
    $set = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($code in $codes) {
        $tree = Read-Tree $code
        foreach ($node in @(Get-Children $tree)) {
            if ($node -isnot [Management.Automation.Language.StringConstantExpressionAst]) { continue }
            if ($node.StringConstantType -eq 'BareWord') { if ($node.Parent -is [Management.Automation.Language.HashtableAst] -and @($node.Parent.KeyValuePairs | Where-Object { $_.Item1 -eq $node }).Count) { [void]$set.Add($node.Value) }; continue }
            if (Test-CodeText $node.Value) { foreach ($word in (Get-Identifiers @($node.Value) '')) { [void]$set.Add($word) }; continue }
            if (Test-IdentifierPlace $node) { [void]$set.Add($node.Value) }
        }
    }
    foreach ($match in [regex]::Matches($native, '"((?:[^"\\\r\n]|\\.)*)"')) { [void]$set.Add($match.Groups[1].Value) }
    , $set
}

# Recorre el código y devuelve el mismo código con cada texto cambiado por lo que diga $translate (clave → texto nuevo, o $null para dejarlo).
function Convert-Code([string]$code, [scriptblock]$translate) {
    $tree = Read-Tree $code
    Convert-Range $code $tree 0 $code.Length $translate
}

function Convert-Range([string]$code, $node, [int]$from, [int]$to, [scriptblock]$translate, [bool]$inside = $false) {
    $out = New-Object Text.StringBuilder; $at = $from
    $strings = @(Get-Children $node | Where-Object { $_.Extent.StartOffset -ge $from -and $_.Extent.EndOffset -le $to } | Sort-Object { $_.Extent.StartOffset }, { -$_.Extent.EndOffset })
    foreach ($text in $strings) {
        if ($text.Extent.StartOffset -lt $at -or "$($text.StringConstantType)" -eq 'BareWord') { continue }
        [void]$out.Append($code, $at, $text.Extent.StartOffset - $at)
        [void]$out.Append((Convert-Text $code $text $translate $inside)); $at = $text.Extent.EndOffset
    }
    [void]$out.Append($code, $at, $to - $at)
    $out.ToString()
}

function Convert-Text([string]$code, $text, [scriptblock]$translate, [bool]$inside) {
    $raw = $text.Extent.Text; $kind = "$($text.StringConstantType)"
    if ($text -is [Management.Automation.Language.StringConstantExpressionAst]) {
        $value = $text.Value.Replace("`r`n", "`n")
        if (Test-CodeText $value) {
            $new = Convert-Code $value $translate
            if ($new -ceq $value) { return $raw }
        }
        # Una lista larga de palabras sueltas es para comparar nombres de carpetas, no para leer.
        elseif ($text.Parent -is [Management.Automation.Language.ArrayLiteralAst] -and $text.Parent.Elements.Count -gt 20) { return $raw }
        else { $new = & $translate $value ($inside -and -not (Test-IdentifierPlace $text)); if ($null -eq $new -or $new -ceq $value) { return $raw } }
        if ($kind -like '*HereString') { return "@'`r`n$($new.Replace("`n", "`r`n"))`r`n'@" }
        return "'" + ($new -replace "(['‘’‚‛])", '$1$1') + "'"
    }
    # Entre comillas dobles: lo que se calcula adentro queda igual; si adentro hay más textos, va como {0}, {1}…
    # Las palabras internas que caen adentro de una frase sí se traducen: ahí ya son texto. Con «|» o «\» es una clave o una ruta.
    $phrase = $raw -notmatch '[|\\]'
    $key = New-Object Text.StringBuilder; $holes = @(); $at = $text.Extent.StartOffset
    foreach ($inner in @($text.NestedExpressions | Sort-Object { $_.Extent.StartOffset })) {
        [void]$key.Append($code, $at, $inner.Extent.StartOffset - $at); $at = $inner.Extent.EndOffset
        $piece = $code.Substring($inner.Extent.StartOffset, $at - $inner.Extent.StartOffset)
        $done = Convert-Range $code $inner $inner.Extent.StartOffset $at $translate $phrase
        if (@(Get-Children $inner | Where-Object { "$($_.StringConstantType)" -ne 'BareWord' -and $_.Extent.Text -match '[A-Za-zÁ-ú]{2}' }).Count) { [void]$key.Append("{$($holes.Count)}"); $holes += $done } else { [void]$key.Append($piece) }
    }
    [void]$key.Append($code, $at, $text.Extent.EndOffset - $at)
    $body = $key.ToString()
    if ($kind -like '*HereString') { return $raw }
    $body = $body.Substring(1, $body.Length - 2)
    $new = & $translate $body $true
    if ($null -eq $new) { $new = $body }
    for ($i = 0; $i -lt $holes.Count; $i++) { $new = $new.Replace("{$i}", $holes[$i]) }
    '"' + $new + '"'
}

# ¿Esto lo lee una persona? Rutas, claves, expresiones y palabras sueltas en minúscula no.
function Test-HumanText([string]$text) {
    $plain = $text -replace '\$\([^()]*(?:\([^()]*\)[^()]*)*\)|\$\w+(?::\w+)?(?:\.\w+)*|\{\d[^}]*\}|`.', ' '
    if ($plain -notmatch '[A-Za-zÁ-ú]{2}') { return $false }
    if ($plain -match '[áéíóúñÁÉÍÓÚÑ¿¡…«»]') { return $plain -notmatch '^\(\?i\)|\\[bsdw]|\[\^' }
    if ($plain -match '^\s*(HK(LM|CU)|[A-Za-z]:|\\|/|https?:|--|\(\?|\^|\{?[0-9a-f]{8}-)|[\\|]{1}\w+\\|\\[bsdw]|^\w+\.\w+$|^[\w.]+/[\w./]+$') { return $false }
    if ($plain.Trim() -cmatch '^[A-Z][a-z]+( [A-Za-z]+)*[.:]?$|^[A-Z][a-z]{3,}: |^[A-Z][A-Za-z+]*[^·]* · [A-Za-z]{3,}' -or $plain -cmatch '[a-z]{3,}[,;:]? +\(?[A-Za-z]{3,}|[a-z]ã') { return $true }
    $plain -match '\b(el|la|los|las|de|del|que|no|se|en|con|por|para|un|una|tu|tus|lo|al|es|ya|y|o|solo|sin|hay|más|programas?|cada|ese|esta|este|sigue|ni|si|a|su|Windows)\b' -and $plain -match '\s' -or $plain -match '\b(MB|GB|libres?|hoy|ayer|minutos?|horas?|veces|vez)\b'
}

function Get-SourceCodes { foreach ($name in $scriptNames) { [IO.File]::ReadAllText((Join-Path $languageFolder $name)) } }
function Get-NativeCode {
    # Lo que C# muestra con Idioma.T no es un identificador.
    (@('Ayudantes.cs', 'Diagnostico.cs', 'Herramientas.cs', 'Guardia.cs', 'Launcher.cs') | ForEach-Object { [IO.File]::ReadAllText((Join-Path $languageFolder $_)) }) -join "`n" -replace 'Idioma\.T\("(?:[^"\\]|\\.)*"\)', ''
}

# Las frases de la ventana en C#, con {0}, {1}… donde van los datos. No se cambia el código: se reconocen al mostrarlas (Idioma, en Ayudantes.cs).
# Los cuatro primeros archivos son de antes: traducen con Idioma.T solo lo que hace falta.
function Get-WindowTexts {
    if (-not ('Textos' -as [type])) { Add-Type -Path (Join-Path $languageFolder 'Textos.cs') }
    foreach ($file in & (Join-Path $languageFolder 'Fuentes.ps1')) {
        $name = [IO.Path]::GetFileName($file); if ($name -in 'Ayudantes.cs', 'Diagnostico.cs', 'Herramientas.cs', 'Guardia.cs') { continue }
        # Lo que se anota en errores.log no se muestra traducido.
        $code = [IO.File]::ReadAllText($file) -replace '(Fault|Try_|ForModel)\("(?:[^"\\]|\\.)*"(?: \+ \w+ \+ "(?:[^"\\]|\\.)*")?(?: \+ \w+)?', '$1('
        # «5 archivos»: la palabra sola no parece una frase, pero se muestra.
        foreach ($text in [Textos]::Read($code)) { $text = $text -creplace '^\{0\}(?= [a-zñáéíóú]{3,}$)'; if ((Test-HumanText $text) -or ($text -cmatch '^(1| \(?|\{0\} \(| · )? ?[a-zñáéíóú]{3,}\)?\.?$' -and $text -match '^[ 1{]')) { [pscustomobject]@{ Clave = $text; Archivo = $name; Identificador = $false } } }
    }
}

# Todos los textos que lee una persona: @{ Clave; Archivo; Identificador }.
function Get-HumanTexts {
    $codes = @(Get-SourceCodes); $ids = Get-Identifiers $codes (Get-NativeCode); $seen = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal); $list = New-Object Collections.Generic.List[object]
    for ($i = 0; $i -lt $codes.Count; $i++) {
        $file = $scriptNames[$i]
        [void](Convert-Code $codes[$i] { param($key, $wide) if (-not $seen.Contains($key) -and (Test-HumanText $key)) { [void]$seen.Add($key); $list.Add([pscustomobject]@{ Clave = $key; Archivo = $file; Identificador = -not $wide -and $ids.Contains($key) }) }; $null })
    }
    foreach ($text in Get-WindowTexts) { if ($seen.Add($text.Clave)) { $list.Add($text) } }
    $list
}

# Lo que lleva el programa: la lista de palabras y las novedades en inglés.
function New-EnglishTexts([string]$folder) {
    $table = Read-Translations
    $words = @(foreach ($key in $table.Keys) { if ($key -notmatch '\$\w|\$\(' -and $table[$key] -cne $key) { "$($key.Replace("`n", '\n'))`t$($table[$key].Replace("`n", '\n'))" } })
    [IO.File]::Copy((Join-Path $languageFolder 'Idiomas\Novedades-en.txt'), (Join-Path $folder 'en-Novedades.txt'), $true)
    [IO.File]::WriteAllLines((Join-Path $folder 'en-palabras.txt'), $words, (New-Object Text.UTF8Encoding($false)))
}

# Los scripts en inglés y la lista de palabras que se traducen al mostrarlas (una por renglón: español, tabulación, inglés).
function New-EnglishFiles([string]$folder) {
    $table = Read-Translations; $codes = @(Get-SourceCodes); $ids = Get-Identifiers $codes (Get-NativeCode)
    for ($i = 0; $i -lt $codes.Count; $i++) {
        $new = Convert-Code $codes[$i] { param($key, $wide) if (($wide -or $key.StartsWith('d/M') -or -not $ids.Contains($key)) -and $table.ContainsKey($key)) { $table[$key] } }
        [void](Read-Tree $new)
        [IO.File]::WriteAllText((Join-Path $folder "en-$($scriptNames[$i])"), $new, (New-Object Text.UTF8Encoding($true)))
    }
    New-EnglishTexts $folder
}

if ($Faltan -or $Volcar) {
    $table = if ([IO.File]::Exists((Join-Path $languageFolder 'Idiomas\en.txt'))) { Read-Translations } else { New-Object 'Collections.Generic.Dictionary[string,string]' }
    $missing = @(Get-HumanTexts | Where-Object { -not $table.ContainsKey($_.Clave) })
    $lines = @($missing | ForEach-Object { "$(if ($_.Identificador) { '#' } else { ' ' })$($_.Clave.Replace("`n", '\n'))" })
    if ($Volcar) { [IO.File]::WriteAllLines($Volcar, $lines, (New-Object Text.UTF8Encoding($false))) } else { $lines }
    "Faltan: $($missing.Count)"
}
