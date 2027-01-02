# El buscador, los atajos, «Compartir» y el inglés de la ventana en C#. Del motor se cargan solo las funciones que se comparan, nunca sus rutas de datos.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('Finder' -as [type])) { Add-Type -Path (& "$source\Fuentes.ps1") -ReferencedAssemblies System.Windows.Forms, System.Drawing }
    $wanted = @{ 'Cuidado.ps1' = 'ConvertTo-PlainText', 'Find-Entries', 'Get-ShortcutPage'; 'Herramientas.ps1' = @('Get-ShareResults'); 'Diagnostico.ps1' = 'Get-StartupReport', 'Get-FpsTests'; 'Motor.ps1' = 'Get-History', 'Format-Size', 'Read-Json', 'ConvertTo-Hashtable', 'Enter-JsonTurn', 'Exit-JsonTurn', 'Read-SharedText' }; $jsonUnread = @{}
    foreach ($file in $wanted.Keys) {
        $tree = [Management.Automation.Language.Parser]::ParseFile("$source\$file", [ref]$null, [ref]$null)
        foreach ($one in $tree.FindAll({ param($x) $x -is [Management.Automation.Language.FunctionDefinitionAst] }, $false)) { if ($one.Name -in $wanted[$file]) { . ([scriptblock]::Create($one.Extent.Text)) } }
    }
    function Get-Private([string]$name) { [MainWindow].GetMethod($name, [Reflection.BindingFlags]'Instance,NonPublic') }
    # Las acciones del buscador de la versión completa: nombre, página y otras palabras.
    $tree = [Management.Automation.Language.Parser]::ParseFile("$source\Limpiador-IA.ps1", [ref]$null, [ref]$null)
    $table = $tree.Find({ param($x) $x -is [Management.Automation.Language.AssignmentStatementAst] -and "$($x.Left)" -eq '$searchActions' }, $true)
    $old = @($table.FindAll({ param($x) $x -is [Management.Automation.Language.ArrayLiteralAst] -and $x.Elements.Count -eq 4 -and $x.Elements[3] -is [Management.Automation.Language.ScriptBlockExpressionAst] }, $true) | ForEach-Object { , @($_.Elements[0].Value, $_.Elements[1].Value, $_.Elements[2].Value) })
    $table = $tree.Find({ param($x) $x -is [Management.Automation.Language.AssignmentStatementAst] -and "$($x.Left)" -eq '$toolCatalog' }, $true); . ([scriptblock]::Create($table.Extent.Text)); $tools = @($toolCatalog | ForEach-Object { "$($_.Nombre)|Herramientas|$($_.Claves)" })
    $build = $tree.Find({ param($x) $x -is [Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq 'Build-SettingsPage' }, $true); $checks = @($build.FindAll({ param($x) $x -is [Management.Automation.Language.CommandAst] -and $x.GetCommandName() -eq 'New-Check' }, $true) | ForEach-Object { "$($_.CommandElements[1].Value)|Ajustes|" })
}

Describe 'Buscador' {
    BeforeAll {
        $icon = New-Object Drawing.Icon "$source\Limpiador-IA.ico"; $folder = Join-Path $TestDrive 'ventana'; [void][IO.Directory]::CreateDirectory($folder)
        $window = New-Object MainWindow $folder, '1.0.0', $false, $icon; $index = (Get-Private 'SearchIndex').Invoke($window, @())
    }
    AfterAll { $window.Dispose(); $icon.Dispose() }
    It 'tiene todas las herramientas y las acciones de la versión completa, en el mismo orden' {
        $old.Count | Should -BeGreaterThan 30
        # Las que se sumaron después de la mudanza.
        $added = 'Límite de subida', 'Copia de controladores', 'Lo que hice sola', 'Aplicar los ajustes recomendados', 'Escalonar solo el arranque', 'Qué me conviene activar', 'Revisar workflows de ComfyUI', 'Cuando termine la IA', 'Reparar Windows', 'Verificar las copias', 'Preparar para formatear', 'Tirones en los juegos', 'Microcortes de audio', 'Cuánta luz gasta', 'Perfiles por actividad', 'Internet con la conexión ocupada'
        @($index | Select-Object -Skip 15 | Where-Object { $_.Name -notin $added } | ForEach-Object { "$($_.Name)|$($_.Where)|$($_.Words)" }) -join "`n" | Should -Be (@(@($tools) + @($old | ForEach-Object { $_ -join '|' }) + $checks + 'Contar esta PC entre las que usan cada versión|Ajustes|') -join "`n")
        @($index | Where-Object { $_.Name -in $added }).Count | Should -Be $added.Count
        @($index | Where-Object { -not $_.Do }).Count | Should -Be 0
    }
    It 'encuentra lo mismo que el motor: <_>' -ForEach '', '  ', 'mem', 'MEMÓRIA', 'que usa', 'disco', 'fan', 'a', 'limpi', 'video', 'windows update', 'papelera basura', 'zzz', 'fps juego', '¿por qué?' {
        $entries = @($index | ForEach-Object { @{ Nombre = $_.Name; Claves = $_.Words } })
        @([Finder]::Find($index, $_, 40) | ForEach-Object Name) -join '|' | Should -Be (@(Find-Entries $entries $_ | ForEach-Object { $_.Nombre }) -join '|')
    }
    It 'lo que falla en otro hilo queda en el registro de fallas: <Modo>' -ForEach @{ Modo = 'Quiet'; Nombre = 'tarea prueba' }, @{ Modo = 'Work'; Nombre = 'trabajo «prueba»' } {
        $bad = [Delegate]::CreateDelegate([Func[string]], "$folder\no-existe-$Modo.txt", [IO.File].GetMethod('ReadAllText', [type[]]@([string]))); $after = [Action[string]] { }
        $given = if ($Modo -eq 'Quiet') { 'prueba', $bad, $after } else { 'prueba', 'No pude', $bad, $after }; $way = [MainWindow].GetMethods([Reflection.BindingFlags]'Instance,NonPublic') | Where-Object { $_.Name -eq $Modo -and $_.IsGenericMethodDefinition -and $_.GetParameters().Count -eq $given.Count } | Select-Object -First 1; [void]$way.MakeGenericMethod([string]).Invoke($window, [object[]]$given)
        $clock = [Diagnostics.Stopwatch]::StartNew(); $log = ''; while ($log -notmatch "no-existe-$Modo" -and $clock.ElapsedMilliseconds -lt 5000) { Start-Sleep -Milliseconds 50; if ([IO.File]::Exists("$folder\errores.log")) { try { $log = [IO.File]::ReadAllText("$folder\errores.log") } catch { } } }
        $log | Should -Match ([regex]::Escape($Nombre)); $log | Should -Match "no-existe-$Modo"
    }
    It 'los atajos llevan a la misma página que en la versión completa' {
        $pages = 'A', 'B', 'C'
        foreach ($key in 'D1', 'D3', 'D4', 'NumPad2', 'Tab', 'F5', 'K') { foreach ($now in $pages) { foreach ($mix in 0..7) {
            $control = [bool]($mix -band 1); $shift = [bool]($mix -band 2); $alt = [bool]($mix -band 4)
            "$([Finder]::Page($pages, $now, [Windows.Forms.Keys]$key, $control, $shift, $alt))" | Should -Be "$(Get-ShortcutPage $pages $now ([Windows.Forms.Keys]$key) $control $shift $alt)" -Because "$key $now $mix"
        } } }
    }
}

Describe 'Compartir' {
    BeforeEach { $folder = Join-Path $TestDrive ([guid]::NewGuid().ToString('N')); [void][IO.Directory]::CreateDirectory($folder); $historyFile = "$folder\historial.json"; $bootFile = "$folder\arranques.json"; $fpsFile = "$folder\fps.json" }
    It 'muestra los mismos números que el motor: <Caso>' -ForEach @(
        @{ Caso = 'nada'; H = '{}'; A = '{}'; F = '{}'; N = 0 }
        @{ Caso = 'todo'; H = '{"Liberado":[{"Fecha":"2026-12-01","Bytes":3221225472},{"Fecha":"2026-12-02","Bytes":1073741824}]}'; A = '{"Arranques":[{"Fecha":"2026-12-01","Segundos":70},{"Fecha":"2026-12-02","Segundos":60},{"Fecha":"2026-12-03","Segundos":50},{"Fecha":"2026-12-04","Segundos":45},{"Fecha":"2026-12-05","Segundos":30},{"Fecha":"2026-12-06","Segundos":41}]}'; F = '{"Pruebas":[{"Fecha":"2026-12-01","Nombre":"Uno","Sin":60,"Con":72.5},{"Fecha":"2026-12-02","Nombre":"Dos","Sin":100,"Con":130}]}'; N = 3 }
        @{ Caso = 'poco'; H = '{"Liberado":[{"Fecha":"2026-12-01","Bytes":104857599}]}'; A = '{"Arranques":[{"Fecha":"2026-12-01","Segundos":40},{"Fecha":"2026-12-02","Segundos":40},{"Fecha":"2026-12-03","Segundos":40},{"Fecha":"2026-12-04","Segundos":38},{"Fecha":"2026-12-05","Segundos":38},{"Fecha":"2026-12-06","Segundos":38}]}'; F = '{"Pruebas":[{"Fecha":"2026-12-01","Nombre":"Uno","Sin":100,"Con":102.9}]}'; N = 0 }
        @{ Caso = 'cinco arranques'; H = '{"Liberado":[{"Fecha":"2026-12-01","Bytes":104857600}]}'; A = '{"Arranques":[{"Fecha":"2026-12-01","Segundos":90},{"Fecha":"2026-12-02","Segundos":90},{"Fecha":"2026-12-03","Segundos":90},{"Fecha":"2026-12-04","Segundos":10},{"Fecha":"2026-12-05","Segundos":10}]}'; F = '{}'; N = 1 }
    ) {
        [IO.File]::WriteAllText($historyFile, $H); [IO.File]::WriteAllText($bootFile, $A); [IO.File]::WriteAllText($fpsFile, $F)
        $mine = @([Gain]::Read($folder)); $mine.Count | Should -Be $N
        @($mine | ForEach-Object { "$($_.Number)|$($_.Text)" }) -join "`n" | Should -Be (@(Get-ShareResults | ForEach-Object { "$($_.Numero)|$($_.Texto)" }) -join "`n")
    }
    It 'sin archivos no falla' { @([Gain]::Read($folder)).Count | Should -Be 0 }
}

Describe 'La ventana en inglés' {
    BeforeAll {
        . "$source\Traducir.ps1"; $place = Join-Path $TestDrive 'ingles'; [void][IO.Directory]::CreateDirectory($place); New-EnglishFiles $place; $words = [IO.File]::ReadAllText("$place\en-palabras.txt"); $texts = @(Get-WindowTexts); $done = Read-Translations
        [Idioma]::Load($words)
    }
    AfterAll { [Idioma]::Load('') }
    It 'junta los pedazos de cada frase del código' {
        $all = [Textos]::Read('a.Text = "Moví " + n + (x ? " de " + y : "") + "."; // "no"' + "`n" + 'if (b) return "Listo" + ''"'' + "!"; f("uno", new[] { "dos" }, @"c:\tres"); s += " y " + z;')
        foreach ($text in 'Moví {0}.', ' de {0}', 'Listo{0}!', 'uno', 'dos', ' y {0}') { $all | Should -Contain $text }
        foreach ($text in 'no', 'c:\tres') { $all | Should -Not -Contain $text }
    }
    It 'están traducidas todas las frases de la ventana' { $texts.Count | Should -BeGreaterThan 1300; @($texts | Where-Object { -not $done.ContainsKey($_.Clave) } | ForEach-Object { "$($_.Archivo): $($_.Clave)" }) -join "`n" | Should -BeNullOrEmpty }
    It 'reconoce una frase con sus datos: <Es>' -ForEach @(
        @{ Es = 'Limpieza'; En = 'Cleanup' }
        @{ Es = 'Restauré Word a su lugar.'; En = 'I restored Word to its place.' }
        @{ Es = 'No pude leer la cuarentena: acceso denegado'; En = "I couldn't read the quarantine: acceso denegado" }
        @{ Es = 'hace 3 días'; En = '3 days ago' }
        @{ Es = 'C:\Users\Ana\Limpieza de 2020.txt'; En = 'C:\Users\Ana\Limpieza de 2020.txt' }
        @{ Es = 'enero de 2026'; En = 'enero de 2026' }
        @{ Es = 'en 5 orígenes'; En = 'in 5 sources' }
        @{ Es = 'Instalador descargado hace más de un mes.'; En = 'Installer downloaded more than a month ago.' }
        @{ Es = 'C: tiene 12,0 GB libres menos que el 7/12. Liberé 18,0 GB en 6 meses.'; En = 'C: has 12,0 GB less free than on 7/12. I freed 18,0 GB in 6 months.' }
        @{ Es = '1662 archivos'; En = '1662 files' }
        @{ Es = 'Steam: está abierta: la limpiaría cuando la cierres (319 MB)'; En = "Steam: it's open: I'd clean it once you close it (319 MB)" }
        @{ Es = 'Instalador descargado hace más de un mes · la IA estima 9 % de que lo aceptes'; En = "Installer downloaded more than a month ago · the AI estimates a 9 % chance you'll accept it" }
        @{ Es = 'La usás mucho: te conviene que ya esté abierta. Al prender usa 17 s de procesador.'; En = "You use it a lot: it's good to have it already open. At startup it uses 17 s of processor time." }
        @{ Es = 'Miré la carga 20 veces en 4 días. Los programas de fondo usaron en promedio el 6.6 % del procesador, con la memoria al 51 %. En promedio dormían 8 procesos. Recuperé 832 MB de memoria de lo que no estabas usando, sumando todas las veces.'; En = 'I checked the load 20 times in 4 days. Background programs used 6.6% of the processor on average, with memory at 51%. On average 8 processes were asleep. I recovered 832 MB of memory from things you weren''t using, adding up every time.' }
        @{ Es = ''; En = '' }
    ) { [Idioma]::T($Es) | Should -Be $En }
    It 'lo que ya está en inglés queda igual' { foreach ($text in 'I restored Word to its place.', 'Cleanup', '3 days ago') { [Idioma]::T($text) | Should -Be $text } }
    It 'cada frase, con datos inventados, sale en inglés' {
        $bad = foreach ($key in @($texts.Clave | Select-Object -Unique)) {
            if ($key -notmatch '\{\d\}' -or $done[$key] -ceq $key -or ($key -replace '\{\d\}' -replace '[^\p{L}]').Length -lt 4) { continue }
            $fill = { param($text) [regex]::Replace($text, '\{(\d)\}', { param($m) "Q$($m.Groups[1].Value)Q" }) }
            $got = [Idioma]::T((& $fill $key)); if ($got -cne (& $fill $done[$key])) { "$key -> $got" }
        }
        @($bad) -join "`n" | Should -BeNullOrEmpty
    }
    It 'en español no cambia nada' { try { [Idioma]::Load(''); foreach ($text in 'Limpieza', 'hace 3 días') { [Idioma]::T($text) | Should -Be $text }; [Idioma]::Culture.Name | Should -Be 'es-AR' } finally { [Idioma]::Load($words) } }
}
