# El Asistente en C# contra la versión de siempre (Pester 5, Windows PowerShell 5.1). Usa un servidor de mentira: no sale a internet.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) { Add-Type -Path (& (Join-Path $source 'Fuentes.ps1')) -ReferencedAssemblies System.Windows.Forms, System.Drawing }
    if (-not ('ServidorFalso' -as [type])) { Add-Type -Path (Join-Path $PSScriptRoot 'ServidorFalso.cs') }
    foreach ($file in 'Motor', 'Aplicaciones', 'Optimizar', 'Asistente', 'Diagnostico', 'Herramientas') { . (Join-Path $source "$file.ps1") }
    $dataFolder = Join-Path $TestDrive 'datos'; [void][IO.Directory]::CreateDirectory($dataFolder); $settingsFile = Join-Path $dataFolder 'ajustes.json'; $bootFile = Join-Path $dataFolder 'arranques.json'; $fpsFile = Join-Path $dataFolder 'fps.json'
    $realServer = [Assistant]::Server; $ask = '/v2/preguntar'
    function Get-Events([string]$content, [string]$status = 'completed', [int]$size = 7) {
        $lines = New-Object Collections.Generic.List[string]; $add = { param($data) $lines.Add("data: $(ConvertTo-Json $data -Depth 6 -Compress)"); $lines.Add('') }
        & $add @{ event_type = 'step.delta'; delta = @{ type = 'thought_signature'; signature = 'NO-VA' } }
        for ($i = 0; $i -lt $content.Length; $i += $size) { & $add @{ event_type = 'step.delta'; delta = @{ type = 'text'; text = $content.Substring($i, [Math]::Min($size, $content.Length - $i)) } } }
        & $add @{ event_type = 'interaction.completed'; interaction = @{ status = $status } }; $lines.Add('data: [DONE]'); $lines -join "`n"
    }
    function New-Turns($some) { $list = New-Object Collections.Generic.List[AskTurn]; foreach ($one in @($some)) { if ($one) { $t = New-Object AskTurn; $t.Mine = $one.Quien -eq 'vos'; $t.Text = $one.Texto; $t.Failed = [bool]$one.Fallo; $t.Done = [bool]$one.Hecho; $list.Add($t) } }; , $list }
    $look = [Func[AskData, string]] { param($d) $script:context }
    function Ask-New([string]$question, $before = @(), $data = (New-Object AskData), $job = (New-Object AskJob)) { [Assistant]::Ask($dataFolder, $question, (New-Turns $before), $data, $job, $look) }
    # Los mismos datos, para una y para la otra.
    function New-Both([bool]$codes = $true, [bool]$detail = $false) {
        $old = @{ Analizado = $true; Codigos = $(if ($codes) { @{} }); DetalleArranque = $detail; Unidades = @(@{ Letra = 'C:'; Libre = 50GB; Bytes = 500GB; Dias = 40 }, @{ Letra = 'D:'; Libre = 7GB; Bytes = 900GB; Dias = $null }); Salud = @([pscustomobject]@{ Letras = @('C:'); Tipo = 'SSD'; Estado = 'Atención'; Notas = @('3 errores') }, [pscustomobject]@{ Letras = @('D:', 'E:'); Tipo = 'Disco rígido'; Estado = 'Bien'; Notas = @() })
            Caches = @([pscustomobject]@{ Nombre = 'Chrome'; Bytes = 2GB; Abierta = $true; Admin = $false }, [pscustomobject]@{ Nombre = 'De Windows'; Bytes = 1GB; Abierta = $false; Admin = $true }, [pscustomobject]@{ Nombre = 'Chica'; Bytes = 1MB; Abierta = $false; Admin = $false })
            Sugerencias = @([pscustomobject]@{ Categoria = 'grandes'; Bytes = 3GB; Confianza = 'Alta' }, [pscustomobject]@{ Categoria = 'grandes'; Bytes = 1GB; Confianza = 'Baja' }, [pscustomobject]@{ Categoria = 'capturas'; Bytes = 1GB; Confianza = 'Baja' })
            Aplicaciones = @(1..8 | ForEach-Object { [pscustomobject]@{ Nombre = "Vieja $_"; Bytes = [long]($_ - 1) * 100MB } })
            Arranque = @([pscustomobject]@{ Id = 'r-steam'; Nombre = 'Steam'; Sobra = $true; Encendido = $true; Cuidado = $false; Demora = 8.5; Nivel = 'Poco'; Falta = $false }, [pscustomobject]@{ Id = 'r-son'; Nombre = 'Sonido'; Sobra = $false; Encendido = $true; Cuidado = $true; Demora = $null; Nivel = ''; Falta = $false }, [pscustomobject]@{ Id = 'r-nube'; Nombre = 'Nube'; Sobra = $false; Encendido = $true; Cuidado = $false; Demora = 1.0; Nivel = 'Mucho'; Falta = $false }, [pscustomobject]@{ Id = 'r-ruta'; Nombre = 'C:\Users\Juan Perez\mi raro.exe'; Sobra = $true; Encendido = $true; Cuidado = $false; Demora = $null; Nivel = ''; Falta = $true })
            Ajustes = @([pscustomobject]@{ Id = 'grabacion'; Nombre = 'Grabación de juegos'; Que = 'Deja de grabar de fondo.'; Estado = 'Recomendado'; Grupo = 'Juegos' }, [pscustomobject]@{ Id = 'gpu'; Nombre = 'Placa de video'; Que = 'x'; Estado = 'Opcional'; Grupo = 'Juegos' }, [pscustomobject]@{ Id = 'uac'; Nombre = 'Avisos'; Que = 'y'; Estado = 'Recomendado'; Grupo = 'Seguridad' }, [pscustomobject]@{ Id = 'publicidad'; Nombre = 'Publicidad'; Que = 'x'; Estado = 'Bien'; Grupo = 'Privacidad' })
            Puntaje = 72; Juegos = @([pscustomobject]@{ Nombre = 'Juego Uno'; Ultima = 'hace 3 días' }, [pscustomobject]@{ Nombre = 'Dos'; Ultima = '' }); Seguridad = @{ defender = 'encendido'; actualizaciones = 'manual' }; Cuarentena = @{ Cuantos = 2; Bytes = 1GB }; ModoJuego = $false; Dormir = $false; OptimizarSolo = $true }
        $new = New-Object AskData; $new.Analyzed = $true; $new.StartDetail = $detail; $new.Score = 72; $new.Kept = 2; $new.KeptBytes = 1GB; $new.Auto = $true; if ($codes) { $new.Codes = New-Object 'Collections.Generic.Dictionary[string,AskKey]' }
        foreach ($x in $old.Unidades) { $d = New-Object AskDrive; $d.Letter = $x.Letra; $d.Free = $x.Libre; $d.Bytes = $x.Bytes; $d.Days = $x.Dias; $new.Drives.Add($d) }
        foreach ($x in $old.Salud) { $d = New-Object DiskState; $x.Letras | ForEach-Object { $d.Letters.Add($_) }; $x.Notas | ForEach-Object { $d.Notes.Add($_) }; $d.Kind = $x.Tipo; $d.State = $x.Estado; $new.Health.Add($d) }
        foreach ($x in $old.Caches) { $e = New-Object CacheEntry; $e.Name = $x.Nombre; $e.Id = $x.Nombre; if ($x.Admin) { $e.Admin = 'si' }; $r = New-Object CacheRow; $r.Entry = $e; $r.Bytes = $x.Bytes; $r.Open = $x.Abierta; $new.Caches.Add($r) }
        foreach ($x in $old.Sugerencias) { $d = New-Object Suggestion; $d.Id = "$($x.Categoria)$($x.Bytes)"; $d.Name = 'uno'; $d.Reason = 'Porque sí'; $d.Category = $x.Categoria; $d.Bytes = $x.Bytes; $d.Confidence = $x.Confianza; $new.Ideas.Add($d) }
        foreach ($x in $old.Aplicaciones) { $d = New-Object AppInfo; $d.Name = $x.Nombre; $d.Bytes = $x.Bytes; $new.Apps.Add($d) }
        foreach ($x in $old.Arranque) { $d = New-Object StartupEntry; $d.Id = $x.Id; $d.Name = $x.Nombre; $d.Spare = $x.Sobra; $d.On = $true; $d.Careful = $x.Cuidado; $d.Delay = $x.Demora; $d.Level = $x.Nivel; if ($x.Falta) { $d.Reason = 'Su programa ya no existe: podés apagarla sin problema.' }; $new.Starts.Add($d) }
        $new.Tweaks = New-Object Collections.Generic.List[TweakState]; foreach ($x in $old.Ajustes) { $d = New-Object TweakState; $d.Id = $x.Id; $d.Name = $x.Nombre; $d.What = $x.Que; $d.State = $x.Estado; $d.Group = $x.Grupo; $d.Cost = 'Nada.'; $new.Tweaks.Add($d) }
        foreach ($x in $old.Juegos) { $new.Games.Add([string[]]@($x.Nombre, $x.Ultima)) }; $new.Security = New-Object 'Collections.Generic.Dictionary[string,string]'; foreach ($k in $old.Seguridad.Keys) { $new.Security[$k] = $old.Seguridad[$k] }
        @{ Old = $old; New = $new }
    }
}

Describe 'Con quién habla, en C#' {
    It 'el mismo servidor, cifrado, los mismos límites, y no sigue redirecciones' { $realServer | Should -Be $assistantServer; [Assistant]::MaxContext | Should -Be $assistantMaxContext; [Assistant]::MaxInput | Should -Be $assistantMaxInput; [Assistant]::Terms | Should -Be $assistantTerms; [IO.File]::ReadAllText((Join-Path $source 'Asistente.cs')) | Should -Match 'AllowAutoRedirect = false' }
    It 'propone lo mismo, con los mismos botones' { $a = [Assistant]::Actions; $mine = @(for ($i = 0; $i -lt $a.GetLength(0); $i++) { "$($a[$i, 0])|$($a[$i, 1])|$($a[$i, 2])" }); $mine | Should -Be @($assistantActions.Keys | ForEach-Object { "$_|$($assistantActions[$_].Boton)|$($assistantActions[$_].Para)" }) }
    It 'pregunta lo mismo en cada revisión' { @([Assistant]::Reviews.Keys | Sort-Object) | Should -Be @($assistantReviews.Keys | Sort-Object); foreach ($k in $assistantReviews.Keys) { [Assistant]::Reviews[$k] | Should -Be $assistantReviews[$k] } }
    It 'el permiso se entiende igual' { foreach ($p in $null, 0, 1, 2, 3) { foreach ($h in $null, $true, $false) { $s = @{ AsistentePermiso = $p; GeminiAyuda = $h }; [Assistant]::Accepted($s) | Should -Be (Test-AssistantAccepted $s) -Because "$p"; [Assistant]::Alone($s) | Should -Be (Test-AssistantAlone $s) -Because "$p $h" } } }
    It 'explica cada error igual' { foreach ($status in 0, 400, 404, 405, 429, 500, 503) { foreach ($code in '', 'limite_minuto', 'limite_dia', 'limite_total', 'limite_google', 'pais', 'sin_clave', 'clave_rechazada', 'safety', 'spii', 'quota', 'RESOURCE_EXHAUSTED', 'pedido', 'api_error', 'raro') { [Assistant]::Reason($status, $code) | Should -Be (Get-ServerReason $status $code) -Because "$status $code" } } }
}

Describe 'Qué ve, en C#' {
    BeforeAll {
        $facts = @{ Windows = 'Windows 11 25H2'; Ram = 16GB; RamLibre = 4GB; Nucleos = 12; Procesador = 5; Disco = 'SSD'; Encendida = 9; Limites = @([pscustomobject]@{ Que = 'La memoria anda lenta.'; Estado = 'Mirar' }, [pscustomobject]@{ Que = 'x'; Estado = 'Bien' }) }
        $f = New-Object SystemFacts; $f.Windows = 'Windows 11 25H2'; $f.Ram = 16GB; $f.FreeRam = 4GB; $f.Cores = 12; $f.Cpu = 5; $f.Disk = 'SSD'; $f.Up = 9; $f.Limits = New-Object Collections.Generic.List[HiddenLimit]; foreach ($x in @('La memoria anda lenta.', $true), @('x', $false)) { $l = New-Object HiddenLimit; $l.What = $x[0]; $l.Bad = $x[1]; $f.Limits.Add($l) }
        $name = "Programa de $env:USERNAME en $env:COMPUTERNAME para juan.perez@ejemplo.com"; $m = New-Object MemoryUse; $p = New-Object LiveProgram; $p.Title = $name; $p.Memory = 1GB; $m.Programs.Add($p); $idle = New-Object Collections.Generic.List[ProgramRow]; $r = New-Object ProgramRow; $r.Title = 'Fondo'; $r.Bytes = 300MB; $idle.Add($r)
        $oldMemory = [pscustomobject]@{ Programas = @([pscustomobject]@{ Nombre = $name; Bytes = 1GB }) }; $oldIdle = @([pscustomobject]@{ Nombre = 'Fondo'; Bytes = 300MB })
    }
    It 'es letra por letra lo que manda el motor: códigos <Codes>, detalle <Detail>, carga <Level>' -ForEach @(foreach ($c in $true, $false) { foreach ($d in $true, $false) { foreach ($n in 0, 1, 2) { @{ Codes = $c; Detail = $d; Level = $n } } } }) {
        $both = New-Both $Codes $Detail; $load = New-Object SystemLoad; $load.Level = $Level; $load.Reasons.Add('tiene la memoria justa'); $load.Reasons.Add('8 programas se abren solos')
        $old = Get-AssistantContext $both.Old $facts @{ Nombre = $load.Name; Motivos = @($load.Reasons) } $oldMemory $oldIdle; $new = [Assistant]::Context($dataFolder, $both.New, $f, $load, $m, $idle); $new | Should -Be $old; $new | Should -Not -Match 'Perez|\\'
        if ($Codes) { @($both.New.Codes.Keys | Sort-Object | ForEach-Object { "$_=$($both.New.Codes[$_].Kind)|$($both.New.Codes[$_].Key)" }) | Should -Be @($both.Old.Codigos.Keys | Sort-Object | ForEach-Object { "$_=$($both.Old.Codigos[$_].Tipo)|$($both.Old.Codigos[$_].Clave)" }) }
    }
    It 'en inglés se muestra todo traducido, y a Gemini le sigue llegando en español' {
        . "$source\Traducir.ps1"; $place = Join-Path $TestDrive 'ingles'; [void][IO.Directory]::CreateDirectory($place); New-EnglishTexts $place; $both = New-Both $true $false; $f.Limits[0].What = 'x'; $both.New.Tweaks.Clear(); $both.New.Health[0].Notes.Clear()
        $load = New-Object SystemLoad; $load.Level = 2; $load.Reasons.Add('tiene la memoria justa')
        try {
            $plain = [Assistant]::Context($dataFolder, $both.New, $f, $load, $m, $idle); [Assistant]::Shown($plain) -join "`n" | Should -BeExactly $plain
            [Idioma]::Load([IO.File]::ReadAllText("$place\en-palabras.txt")); $both = New-Both $true $false; $both.New.Tweaks.Clear(); $both.New.Health[0].Notes.Clear(); [Assistant]::Context($dataFolder, $both.New, $f, $load, $m, $idle) | Should -BeExactly $plain
            $shown = [Assistant]::Shown($plain); $shown.Count | Should -Be ($plain -split "`n").Count; $shown -join "`n" | Should -Not -MatchExactly '\b(de|que|libres?|en|está|elementos|memoria|confianza|programas?|días|disco|ninguna?|para jugar|ruta|usuario|equipo|correo)\b(?! \((user|computer|email)\))'
            [Assistant]::Shown('Lo que más memoria usa ahora: Servicios de Windows 277 MB, Steam 1,2 GB.') | Should -Be 'What uses the most memory now: Windows services 277 MB, Steam 1,2 GB.'
            $shown | Should -Contain 'Health of disk C (SSD): Attention.'; ($shown -like 'Suggestions:*') | Should -BeLike '*in 2 items, 1 with high confidence `[s1`]; Old screenshots:*in 1 items.'
        } finally { [Idioma]::Load(''); $f.Limits[0].What = 'La memoria anda lenta.' }
    }
    It 'a medio analizar dice lo mismo' { [Assistant]::Context($dataFolder, (New-Object AskData), $null, $null, $null, $null) | Should -Be (Get-AssistantContext @{ Unidades = @(); Salud = @(); Cuarentena = @{} } $null $null $null) }
    It 'con arranques medidos dice lo mismo' { Write-Json $bootFile @{ Arranques = @(1..8 | ForEach-Object { @{ Fecha = "2026-12-0$($_)T08:00:00"; Segundos = 80 - 5 * $_; Programas = @() } }) }; try { $both = New-Both $true $true; [Assistant]::Context($dataFolder, $both.New, $null, $null, $null, $null) | Should -Be (Get-AssistantContext $both.Old $null $null $null) } finally { [IO.File]::Delete($bootFile) } }
    It 'junta los datos reales de esta PC sin rutas' { $t = [Assistant]::Fresh($dataFolder, (New-Both).New); $t | Should -Match 'PC: Windows'; $t | Should -Match 'Lo que más memoria usa ahora'; $t | Should -Not -Match '[A-Z]:\\' }
    It 'el equipo, los FPS y la partida, igual que el motor' {
        [IO.File]::WriteAllText($fpsFile, '{"Pruebas":[{"Nombre":"Juego Uno","Fecha":"2026-12-01T10:00:00","Sin":90,"Con":104,"SinBajo":40,"ConBajo":55}]}'); $session = @{ Nombre = 'Juego Uno'; Minutos = 42; Fps = 87; Bajo = 51; Cpu = 63; Memoria = 78; Frenados = 5 }; $s = New-Object AskSession; $s.Name = 'Juego Uno'; $s.Minutes = 42; $s.Fps = 87; $s.Low = 51; $s.Cpu = 63; $s.Memory = 78; $s.Quieted = 5
        Mock Get-UpgradeFacts { @{ Procesador = 'Procesador de ejemplo'; Placa = 'Placa de ejemplo'; Ram = 16; Modulos = 2; Ranuras = 4; Portatil = $false; Disco = 'SSD'; DiscoLibre = 40; Memoria = 50; PicosMemoria = 0; PicosProcesador = 0; Juega = $true; Fps = 0; Juego = ''; PuntosPlaca = 8000; PuntosProcesador = 9000 } }
        $pc = [Func[UpgradeFacts]] { $u = New-Object UpgradeFacts; $u.Pc.Processor = 'Procesador de ejemplo'; $u.Pc.Card = 'Placa de ejemplo'; $u.Pc.Ram = 16; $u.Pc.Modules = 2; $u.Pc.Slots = 4; $u.Disk = 'SSD'; $u.DiskFree = 40; $u.Memory = 50; $u.Plays = $true; $u.Pc.CardPoints = 8000; $u.Pc.ProcessorPoints = 9000; $u }
        @([Assistant]::GameLines($dataFolder, $s, $pc)) | Should -Be @(Get-GameContext $session); $s.Fps = 0; $session.Fps = 0; $s.Quieted = 0; $session.Frenados = 0; @([Assistant]::GameLines($dataFolder, $s, $pc)) | Should -Be @(Get-GameContext $session); @([Assistant]::GameLines($dataFolder, $null, $pc)) | Should -Be @(Get-GameContext $null)
        @([Assistant]::GameLines($dataFolder, $null, [Func[UpgradeFacts]] { throw 'sin WMI' })).Count | Should -Be 1; [IO.File]::Delete($fpsFile)
    }
}

Describe 'Leer la respuesta, en C#' {
    It 'entiende lo mismo que el motor' {
        foreach ($text in '{"respuesta":"hola","accion":"formatear"}', '{ "accion": "salud", "respuesta": "Mirá el disco." }', '{"respuesta":"poné \"accion\":\"disco\" y listo","accion":"ninguna"}', '<think>mmm</think>{"respuesta":"a","accion":"disco"}', "``````json`n{`"respuesta`":`"b`",`"accion`":`"plan`",`"elementos`":[`"c1`",`"c1`",`"r12`",`"malo`"]}`n``````", 'suelto **fuerte**', '{"respuesta":"Limpio Chrome [c1] y Steam (r1).","accion":"plan","elementos":[]}', '', '{"resp') {
            $a = ConvertFrom-AssistantAnswer $text; $b = [Assistant]::Read($text); "$($b.Text)|$($b.Action)|$($b.Codes -join ',')" | Should -Be "$($a.Texto)|$($a.Accion)|$($a.Codigos -join ',')" -Because $text
        }
        foreach ($json in '{"resp', '{"respuesta":"Ten\u00e9s 5', '{"respuesta":"uno\', '{"respuesta":"a\nb\tc\"d\\e', '{"respuesta":"x\u00') { [Assistant]::Partial($json) | Should -Be (Get-PartialAnswer $json) -Because $json }
        foreach ($text in "## Título`n**Liberá** espacio:`n- uno`n* dos`n`n`n`nfin", 'Son tres [c1, c2 y c3].', 'La unidad (C) y [d]') { [Assistant]::Clean($text) | Should -Be (Format-Answer $text) }
    }
    It 'descubre las mismas cifras inventadas' { $known = '31,0 GB en 4 elementos; 18,4 GB; Chrome 4,8 GB; Steam 620 MB; 35 días; 13 %; 1 TB; 40 grados'; foreach ($text in 'son 31 GB y 18,4 gigas', 'casi 5 gigas', 'son 4,31 GB', 'quedan 35 días', 'quedan 36 days', '14 %', 'está a 60 grados', '41°', '0,6 GB', '900 KB', '1024 gb', '2 megas', '') { @([Assistant]::Invented($text, $known)) -join ' ' | Should -Be (@(Get-InventedFigures $text $known) -join ' ') -Because $text } }
    It 'avisa del disco que falla en los mismos casos' { foreach ($n in 0, 1, 2) { $d = New-Object AskData; $o = @{ Salud = @() }; foreach ($l in @('C:', 'D:')[0..($n - 1)]) { if ($n) { $x = New-Object DiskState; $x.State = 'Mal'; $x.Letters.Add($l); $d.Health.Add($x); $o.Salud += [pscustomobject]@{ Letras = @($l); Estado = 'Mal' } } }; foreach ($q in @('¿Dónde pongo mis fotos?', 'Donde quieras.'), @('hola', 'Usá el C.'), @('hola', 'chau'), @('hola', 'usá el c')) { [Assistant]::DiskWarning($d, $q[0], $q[1]) | Should -Be (Get-DiskWarning $o $q[0] $q[1]) -Because "$n $q" } } }
    It 'la charla viaja igual' { $talk = @(1..9 | ForEach-Object { [pscustomobject]@{ Quien = $(if ($_ % 2) { 'vos' } else { 'asistente' }); Texto = "$_ " + 'ñ' * (300 * $_); Fallo = $_ -eq 5 } }); foreach ($some in @(), $talk[0], $talk) { [Assistant]::Input('¿y?', (New-Turns $some)) | Should -Be (Get-AssistantInput '¿y?' $some) } }
}

Describe 'Preguntar, en C#' {
    BeforeEach { $fake = New-Object ServidorFalso; [Assistant]::Server = "http://127.0.0.1:$($fake.Port)"; $script:context = 'Disco C: 10 GB libres de 100 GB.' }
    AfterEach { $fake.Dispose(); [Assistant]::Server = $realServer }
    It 'contesta, propone y avisa mientras escribe' {
        $fake.Delay = 10; $fake.Answers[$ask] = Get-Events '{"respuesta":"Tenés 10 GB libres.\nConviene «limpiar» ya mismo, porque queda poco lugar.","accion":"limpieza"}'; $job = New-Object AskJob; $r = Ask-New '¿Cómo está el disco?' @() (New-Object AskData) $job
        $r.Text | Should -Be "Tenés 10 GB libres.`nConviene «limpiar» ya mismo, porque queda poco lugar."; $r.Action | Should -Be 'limpieza'; $r.Cancelled | Should -BeFalse; $r.Cut | Should -BeFalse; $job.Partial | Should -BeLike 'Tenés 10 GB*'
    }
    It 'manda los datos y la charla, con acentos, y nada más' {
        $fake.Answers[$ask] = Get-Events '{"respuesta":"ok","accion":"ninguna"}'; $before = @([pscustomobject]@{ Quien = 'vos'; Texto = 'primera' }, [pscustomobject]@{ Quien = 'asistente'; Texto = 'respuesta "vieja"' }, [pscustomobject]@{ Quien = 'asistente'; Texto = 'SE CORTO'; Fallo = $true }); [void](Ask-New '  ¿Qué pasó, señor?  ' $before)
        $sent = ConvertFrom-Json @($fake.Taken())[0].Substring($ask.Length + 1); (@($sent.PSObject.Properties.Name) | Sort-Object) -join ',' | Should -Be 'contexto,entrada'; $sent.contexto | Should -Be $script:context; $sent.entrada | Should -BeLike '*Persona: primera*Asistente: respuesta "vieja"*Pregunta de ahora: ¿Qué pasó, señor?'; $sent.entrada | Should -Not -Match 'SE CORTO'
    }
    It 'una charla larguísima entra igual' { $fake.Answers[$ask] = Get-Events '{"respuesta":"ok","accion":"ninguna"}'; $script:context = 'd' * 20000; $q = 'p' * 1000; [void](Ask-New $q @(1..12 | ForEach-Object { [pscustomobject]@{ Quien = 'asistente'; Texto = 'ñ' * 9000 } })); $sent = ConvertFrom-Json @($fake.Taken())[0].Substring($ask.Length + 1); $sent.contexto.Length | Should -Be $assistantMaxContext; $sent.entrada.EndsWith($q) | Should -BeTrue }
    It 'una cifra inventada se pregunta de nuevo, una sola vez' { $fake.Answers[$ask] = Get-Events '{"respuesta":"Tenés 77 GB libres.","accion":"disco"}'; (Ask-New '¿Cómo está el disco?').Text | Should -BeLike 'Tenés 77 GB libres.*No pude confirmar*'; $sent = @($fake.Taken()); $sent.Count | Should -Be 2; $sent[1] | Should -BeLike '*no están en los DATOS: 77 GB.*'; $fake.Answers[$ask] = Get-Events '{"respuesta":"Tenés 10 GB libres.","accion":"disco"}'; (Ask-New 'hola').Text | Should -Be 'Tenés 10 GB libres.'; @($fake.Taken()).Count | Should -Be 1 }
    It 'cada falla se cuenta bien' {
        $fake.Codes[$ask] = 429; $fake.Answers[$ask] = '{"error":{"code":"limite_dia"}}'; { Ask-New 'hola' } | Should -Throw '*límite de preguntas de hoy*'; $fake.Codes[$ask] = 200
        $fake.Answers[$ask] = 'data: {"event_type":"error","error":{"code":"service_unavailable"}}'; { Ask-New 'hola' } | Should -Throw '*saturado*'; $fake.Answers[$ask] = 'data: {"event_type":"step.delta","delta":{"type":"text","text":"{\"respuesta\":\"a med"}}'; { Ask-New 'hola' } | Should -Throw '*Se cortó la conexión*'
        $fake.Answers[$ask] = Get-Events '{"respuesta":"","accion":"disco"}'; { Ask-New 'hola' } | Should -Throw '*no contestó nada*'; { Ask-New '  ' } | Should -Throw '*Escribí una pregunta*'; $fake.Cut = $true; $fake.Answers[$ask] = Get-Events '{"respuesta":"una respuesta larga que no termina","accion":"ninguna"}'; { Ask-New 'hola' } | Should -Throw '*asistente*'; $fake.Dispose(); { Ask-New 'hola' } | Should -Throw '*Fijate que haya internet*'
    }
    It 'cortada por larga muestra lo que llegó' { $fake.Answers[$ask] = Get-Events '{"respuesta":"Esto quedó a medi' 'incomplete'; $r = Ask-New 'hola'; $r.Text | Should -Be 'Esto quedó a medi'; $r.Cut | Should -BeTrue }
    It 'detener corta el pedido y no propone nada' {
        $fake.Delay = 40; $fake.Answers[$ask] = Get-Events ('{"respuesta":"' + ('palabra ' * 60) + '","accion":"disco"}'); $job = New-Object AskJob; $killer = [powershell]::Create(); [void]$killer.AddScript('param($p) while (-not $p.Partial) { Start-Sleep -Milliseconds 20 }; $p.Stop()').AddArgument($job); $handle = $killer.BeginInvoke(); $watch = [Diagnostics.Stopwatch]::StartNew(); $r = Ask-New 'hola' @() (New-Object AskData) $job
        [void]$killer.EndInvoke($handle); $killer.Dispose(); $r.Cancelled | Should -BeTrue; $r.Text | Should -BeLike 'palabra*'; $r.Action | Should -Be ''; $watch.Elapsed.TotalSeconds | Should -BeLessThan 5
    }
    It 'el plan trae solo lo que estaba en la lista, y en Arranque solo lo del arranque' {
        $marks = [Func[AskData, string]] { param($d) [void]$d.Mark('c', 'Cache', 'Chrome'); [void]$d.Mark('r', 'Arranque', 'r-steam'); 'datos' }; $fake.Answers[$ask] = Get-Events '{"respuesta":"dale","accion":"plan","elementos":["c1","r1","c9"]}'
        $r = [Assistant]::Ask($dataFolder, 'hola', (New-Turns @()), (New-Object AskData), (New-Object AskJob), $marks); $r.Action | Should -Be 'plan'; @($r.Items | ForEach-Object { $_.Key }) | Should -Be @('Chrome', 'r-steam'); $r = [Assistant]::Review($dataFolder, 'arranque', (New-Object AskData), $null, (New-Object AskJob), $marks, $null); @($r.Items | ForEach-Object { $_.Key }) | Should -Be @('r-steam')
        $fake.Answers[$ask] = Get-Events '{"respuesta":"dale","accion":"plan","elementos":["c9"]}'; ([Assistant]::Ask($dataFolder, 'hola', (New-Turns @()), (New-Object AskData), (New-Object AskJob), $marks)).Action | Should -Be ''; { [Assistant]::Review($dataFolder, 'otra', (New-Object AskData), $null, (New-Object AskJob), $marks, $null) } | Should -Throw '*No sé qué revisar*'
    }
}

Describe 'El plan, en C#' {
    It 'pone solo lo seguro, aunque Gemini pida otra cosa' {
        $d = (New-Both).New; $keys = New-Object Collections.Generic.List[AskKey]; foreach ($x in 'Cache|Chrome', 'Cache|De Windows', 'Sugerencia|grandes', 'Sugerencia|capturas', 'Arranque|r-steam', 'Arranque|r-son', 'Ajuste|grabacion', 'Ajuste|uac', 'Ajuste|publicidad', 'Modo|dormir', 'Modo|juego') { $k = New-Object AskKey; $k.Kind, $k.Key = $x.Split('|'); $keys.Add($k) }
        $plan = [Assistant]::Plan($keys, $d.Caches, $d.Ideas, $d.Starts, $d.Tweaks, @{ Bandeja = $false }); @($plan | ForEach-Object { $_.Id }) | Should -Be @('cache|Chrome', "sugerencia|grandes$(3GB)", 'arranque|r-steam', 'grabacion', 'dormir', 'juego'); $plan[5].Note | Should -BeLike '*piloto automático*'; $plan[0].Note | Should -BeLike 'Está abierta*'; $plan[1].Note | Should -Be 'Porque sí.'
        @([Assistant]::Plan($keys, $d.Caches, $d.Ideas, $d.Starts, $d.Tweaks, @{ ModoJuego = $true; DormirFondo = $true })).Count | Should -Be 4
    }
    It 'limpia y manda a la cuarentena de verdad, solo lo marcado, y lo cuenta' {
        $junk = Join-Path $TestDrive 'cache'; [void][IO.Directory]::CreateDirectory($junk); [IO.File]::WriteAllBytes("$junk\a.tmp", (New-Object byte[] 5000)); $keep = Join-Path $TestDrive 'viejo.zip'; [IO.File]::WriteAllBytes($keep, (New-Object byte[] 7000)); $other = Join-Path $TestDrive 'otro.zip'; [IO.File]::WriteAllBytes($other, (New-Object byte[] 10))
        $e = New-Object CacheEntry; $e.Id = 'prueba'; $e.Name = 'De prueba'; $e.Category = 'apps'; $e.Paths.Add($junk); $row = New-Object CacheRow; $row.Entry = $e; $row.Bytes = 5000; $all = New-Object Collections.Generic.List[AskItem]; $i = New-Object AskItem; $i.Kind = 'Cache'; $i.Id = 'x'; $i.Source = $row; $all.Add($i)
        foreach ($path in $keep, $other) { $s = New-Object Suggestion; $s.Id = $path; $s.Name = [IO.Path]::GetFileName($path); $s.Category = 'grandes'; $s.Reason = 'x'; $s.Confidence = 'Alta'; $s.Paths = [string[]]@($path); $s.Detail = [string[]]@(); $s.Bytes = 7000; $i = New-Object AskItem; $i.Kind = 'Sugerencia'; $i.Id = $path; $i.Source = $s; $all.Add($i) }
        $done = [Assistant]::Run($dataFolder, $all, $all.GetRange(0, 2), 0, [Action[string]] { param($t) }); [IO.File]::Exists("$junk\a.tmp") | Should -BeFalse; [IO.File]::Exists($keep) | Should -BeFalse; [IO.File]::Exists($other) | Should -BeTrue; $done.Kept | Should -Be 1; $done.Failed.Count | Should -Be 0; $done.Tweaks.Count | Should -BeGreaterThan 10; [Assistant]::Say($done) | Should -Match '^Liberé .+ Moví 1 a la cuarentena \('
    }
}
