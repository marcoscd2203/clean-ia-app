# Pruebas del asistente (Pester 5, Windows PowerShell 5.1). Usan un servidor de mentira: no salen a internet.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) {
        Add-Type -Path (Join-Path $source 'Ayudantes.cs'), (Join-Path $source 'Diagnostico.cs'), (Join-Path $source 'Herramientas.cs'), (Join-Path $source 'Guardia.cs'), (Join-Path $source 'Limpieza.cs'), (Join-Path $source 'Sugerencias.cs'), (Join-Path $source 'Ventana.cs') -ReferencedAssemblies System.Windows.Forms, System.Drawing
    }
    if (-not ('ServidorFalso' -as [type])) { Add-Type -Path (Join-Path $PSScriptRoot 'ServidorFalso.cs') }
    . (Join-Path $source 'Motor.ps1')
    . (Join-Path $source 'Aplicaciones.ps1')
    . (Join-Path $source 'Optimizar.ps1')
    . (Join-Path $source 'Asistente.ps1')
    $dataFolder = Join-Path $TestDrive 'datos'; [void][IO.Directory]::CreateDirectory($dataFolder)
    $settingsFile = Join-Path $dataFolder 'ajustes.json'
    # Parte una respuesta en pedazos, como la manda Gemini.
    function Get-Events([string]$content, [string]$status = 'completed', [int]$size = 7) {
        $lines = New-Object Collections.Generic.List[string]
        $add = { param($data) $lines.Add("event: $($data.event_type)"); $lines.Add("data: $(ConvertTo-Json $data -Depth 6 -Compress)"); $lines.Add('') }
        & $add @{ event_type = 'interaction.created'; interaction = @{ id = 'x'; status = 'in_progress' } }
        & $add @{ event_type = 'step.start'; index = 0; step = @{ type = 'thought' } }
        & $add @{ event_type = 'step.delta'; index = 0; delta = @{ type = 'thought_signature'; signature = 'NO-VA' } }
        for ($i = 0; $i -lt $content.Length; $i += $size) { & $add @{ event_type = 'step.delta'; index = 1; delta = @{ type = 'text'; text = $content.Substring($i, [Math]::Min($size, $content.Length - $i)) } } }
        & $add @{ event_type = 'interaction.completed'; interaction = @{ id = 'x'; status = $status } }
        $lines.Add('event: done'); $lines.Add('data: [DONE]')
        $lines -join "`n"
    }
    function New-Progress { [hashtable]::Synchronized(@{ Texto = ''; Cancelar = $false; Parcial = ''; Pedido = $null }) }
}

Describe 'Con quién habla' {
    It 'solo con el servidor de la app, cifrado, y no sigue redirecciones' { $assistantServer | Should -Be 'https://clean-ia-app.davidconde36.workers.dev'; (Get-Content (Join-Path $source 'Asistente.ps1') -Raw) | Should -Match 'AllowAutoRedirect = \$false' }
    It 'no lleva ninguna clave' { foreach ($file in (Get-ChildItem $source -Filter *.ps1) + (Get-ChildItem (Join-Path $source '..\servidor') -Recurse -File)) { [IO.File]::ReadAllText($file.FullName) | Should -Not -Match 'AIza[\w-]{30}|AQ\.[\w-]{30}' } }
    It 'el servidor conoce las mismas acciones, con la misma explicación' {
        $code = [IO.File]::ReadAllText((Join-Path $source '..\servidor\src\index.js')); $block = [regex]::Match($code, '(?s)const ACCIONES_2 = \{(.*?)\n\};').Groups[1].Value + [regex]::Match($code, '(?s)const ACCIONES = \{(.*?)\n\};').Groups[1].Value
        $there = @([regex]::Matches($block, "'([a-z-]+)': '([^']+)'") | ForEach-Object { "$($_.Groups[1].Value)=$($_.Groups[2].Value)" })
        $there -join '|' | Should -Be (@($assistantActions.Keys | ForEach-Object { "$_=$($assistantActions[$_].Para)" }) -join '|')
        $limits = [regex]::Match($code, 'contexto: (\d+), entrada: (\d+)'); $assistantMaxContext | Should -BeLessThan ([int]$limits.Groups[1].Value); $assistantMaxInput | Should -BeLessThan ([int]$limits.Groups[2].Value)
    }
}

Describe 'Errores' {
    It '<Estado> <Codigo>' -ForEach @(
        @{ Estado = 429; Codigo = 'limite_minuto'; Dice = '*Esperá un minuto*' }, @{ Estado = 429; Codigo = 'limite_dia'; Dice = '*límite de preguntas de hoy*' }, @{ Estado = 429; Codigo = 'limite_total'; Dice = '*entre todos*' }, @{ Estado = 429; Codigo = 'limite_google'; Dice = 'Gemini llegó a su límite*' }
        @{ Estado = 403; Codigo = 'pais'; Dice = '*en tu país*' }, @{ Estado = 503; Codigo = 'sin_clave'; Dice = '*no está disponible por ahora*' }, @{ Estado = 503; Codigo = 'clave_rechazada'; Dice = '*no está disponible por ahora*' }, @{ Estado = 502; Codigo = 'saturado'; Dice = '*saturado*' }
        @{ Estado = 400; Codigo = 'pedido'; Dice = '*Buscá actualizaciones*' }, @{ Estado = 404; Codigo = ''; Dice = '*Buscá actualizaciones*' }, @{ Estado = 0; Codigo = 'safety'; Dice = '*no quiso contestar*' }, @{ Estado = 0; Codigo = 'rate_limit_exceeded'; Dice = 'Gemini llegó a su límite*' }, @{ Estado = 418; Codigo = ''; Dice = '*(418)*' }) {
        Get-ServerReason $Estado $Codigo | Should -BeLike $Dice
    }
}

Describe 'Preguntar' {
    BeforeEach { $fake = New-Object ServidorFalso; $assistantServer = "http://127.0.0.1:$($fake.Port)"; $ask = '/v2/preguntar'; Mock Get-FreshContext { 'Disco C: 10 GB libres de 100 GB.' } }
    AfterEach { $fake.Dispose() }
    It 'contesta, propone y avisa mientras escribe' {
        $fake.Delay = 10; $fake.Answers[$ask] = Get-Events '{"respuesta":"Tenés 10 GB libres.\nConviene «limpiar» ya mismo, porque queda poco lugar.","accion":"limpieza"}'
        $p = New-Progress; $r = Invoke-Assistant '¿Cómo está el disco?' @() @{} $p
        $r.Texto | Should -Be "Tenés 10 GB libres.`nConviene «limpiar» ya mismo, porque queda poco lugar."; $r.Accion | Should -Be 'limpieza'; $r.Cancelado | Should -BeFalse; $r.Cortada | Should -BeFalse
        $p.Parcial | Should -BeLike 'Tenés 10 GB*'; $p.Pedido | Should -BeNullOrEmpty
    }
    It 'manda los datos y la charla anterior, con acentos, y nada más' {
        $fake.Answers[$ask] = Get-Events '{"respuesta":"ok","accion":"ninguna"}'
        $before = @([pscustomobject]@{ Quien = 'vos'; Texto = 'primera'; Accion = ''; Fallo = $false }, [pscustomobject]@{ Quien = 'asistente'; Texto = 'respuesta "vieja"'; Accion = 'disco'; Fallo = $false }, [pscustomobject]@{ Quien = 'asistente'; Texto = 'SE CORTO'; Accion = ''; Fallo = $true })
        [void](Invoke-Assistant '  ¿Qué pasó, señor?  ' $before @{} (New-Progress))
        $text = @($fake.Taken())[0]; $sent = ConvertFrom-Json $text.Substring($ask.Length + 1)
        (@($sent.PSObject.Properties.Name) | Sort-Object) -join ',' | Should -Be 'contexto,entrada'; $sent.contexto | Should -Be 'Disco C: 10 GB libres de 100 GB.'
        $sent.entrada | Should -BeLike '*Persona: primera*Asistente: respuesta "vieja"*Pregunta de ahora: ¿Qué pasó, señor?'; $sent.entrada | Should -Not -Match 'SE CORTO'
    }
    It 'una charla larguísima entra igual, con la pregunta entera' {
        $fake.Answers[$ask] = Get-Events '{"respuesta":"ok","accion":"ninguna"}'; Mock Get-FreshContext { 'd' * 20000 }
        $long = @(1..12 | ForEach-Object { [pscustomobject]@{ Quien = 'asistente'; Texto = 'ñ' * 9000; Accion = ''; Fallo = $false } }); $question = 'p' * 1000
        [void](Invoke-Assistant $question $long @{} (New-Progress)); $sent = ConvertFrom-Json @($fake.Taken())[0].Substring($ask.Length + 1)
        $sent.contexto.Length | Should -Be $assistantMaxContext; $sent.entrada.Length | Should -BeLessThan $assistantMaxInput; $sent.entrada.EndsWith($question) | Should -BeTrue
    }
    It 'una cifra inventada se pregunta de nuevo, una sola vez, y si insiste lo avisa' {
        $fake.Answers[$ask] = Get-Events '{"respuesta":"Tenés 77 GB libres.","accion":"disco"}'
        (Invoke-Assistant '¿Cómo está el disco?' @() @{} (New-Progress)).Texto | Should -BeLike 'Tenés 77 GB libres.*No pude confirmar*'
        $sent = @($fake.Taken()); $sent.Count | Should -Be 2; $sent[1] | Should -BeLike '*no están en los DATOS: 77 GB.*'
        $fake.Answers[$ask] = Get-Events '{"respuesta":"Tenés 10 GB libres.","accion":"disco"}'
        (Invoke-Assistant 'hola' @() @{} (New-Progress)).Texto | Should -Be 'Tenés 10 GB libres.'; @($fake.Taken()).Count | Should -Be 1
    }
    It 'límite del servidor' { $fake.Codes[$ask] = 429; $fake.Answers[$ask] = '{"error":{"code":"limite_dia"}}'; { Invoke-Assistant 'hola' @() @{} (New-Progress) } | Should -Throw '*límite de preguntas de hoy*' }
    It 'un error en medio de la respuesta' { $fake.Answers[$ask] = 'data: {"event_type":"error","error":{"code":"service_unavailable","message":"x"}}'; { Invoke-Assistant 'hola' @() @{} (New-Progress) } | Should -Throw '*saturado*' }
    It 'se corta en el medio' { $fake.Cut = $true; $fake.Answers[$ask] = Get-Events '{"respuesta":"una respuesta larga que no llega a terminar nunca","accion":"ninguna"}'; { Invoke-Assistant 'hola' @() @{} (New-Progress) } | Should -Throw '*asistente*' }
    It 'termina antes sin avisar' { $fake.Answers[$ask] = 'data: {"event_type":"step.delta","delta":{"type":"text","text":"{\"respuesta\":\"a med"}}'; { Invoke-Assistant 'hola' @() @{} (New-Progress) } | Should -Throw 'Se cortó la conexión*' }
    It 'sin internet' { $fake.Dispose(); { Invoke-Assistant 'hola' @() @{} (New-Progress) } | Should -Throw '*Fijate que haya internet*' }
    It 'respuesta vacía' { $fake.Answers[$ask] = Get-Events '{"respuesta":"","accion":"disco"}'; { Invoke-Assistant 'hola' @() @{} (New-Progress) } | Should -Throw '*no contestó nada*' }
    It 'respuesta cortada por larga: muestra lo que llegó' { $fake.Answers[$ask] = Get-Events '{"respuesta":"Esto quedó a medi' 'incomplete'; $r = Invoke-Assistant 'hola' @() @{} (New-Progress); $r.Texto | Should -Be 'Esto quedó a medi'; $r.Cortada | Should -BeTrue; $r.Accion | Should -Be '' }
    It 'detener corta el pedido y guarda lo que llegó, sin proponer nada' {
        $fake.Delay = 40; $fake.Answers[$ask] = Get-Events ('{"respuesta":"' + ('palabra ' * 60) + '","accion":"disco"}')
        $p = New-Progress
        $killer = [powershell]::Create(); [void]$killer.AddScript('param($p) while (-not $p.Parcial) { Start-Sleep -Milliseconds 20 }; $p.Cancelar = $true; $r = $p.Pedido; if ($r) { $r.Abort() }').AddArgument($p); $handle = $killer.BeginInvoke()
        $watch = [Diagnostics.Stopwatch]::StartNew(); $r = Invoke-Assistant 'hola' @() @{} $p
        [void]$killer.EndInvoke($handle); $killer.Dispose()
        $r.Cancelado | Should -BeTrue; $r.Texto | Should -BeLike 'palabra*'; $r.Accion | Should -Be ''; $watch.Elapsed.TotalSeconds | Should -BeLessThan 5
    }
}

Describe 'Qué contesta' {
    It 'una acción que no está en la lista no vale' { foreach ($name in 'formatear', 'ninguna', 'rm -rf', '') { (ConvertFrom-AssistantAnswer "{`"respuesta`":`"hola`",`"accion`":`"$name`"}").Accion | Should -Be '' } }
    It 'la acción puede venir antes' { $r = ConvertFrom-AssistantAnswer '{ "accion": "salud", "respuesta": "Mirá el disco." }'; $r.Accion | Should -Be 'salud'; $r.Texto | Should -Be 'Mirá el disco.' }
    It 'una acción escrita dentro del texto no cuenta' { (ConvertFrom-AssistantAnswer '{"respuesta":"poné \"accion\":\"disco\" y listo","accion":"ninguna"}').Accion | Should -Be '' }
    It 'texto suelto, con razonamiento o en un bloque' {
        (ConvertFrom-AssistantAnswer '<think>a ver {"accion":"disco"}</think>Hola').Texto | Should -Be 'Hola'
        $r = ConvertFrom-AssistantAnswer "``````json`n{`"respuesta`":`"Hola`",`"accion`":`"disco`"}`n``````"; $r.Texto | Should -Be 'Hola'; $r.Accion | Should -Be 'disco'
    }
    It 'saca el Markdown' { Format-Answer "## Título`n**Liberá** espacio:`n- uno`n* dos`n`n`n`nfin" | Should -Be "Título`nLiberá espacio:`n•  uno`n•  dos`n`nfin" }
    It 'lee el texto a medio llegar: <Json>' -ForEach @(@{ Json = '{"resp'; Texto = '' }, @{ Json = '{"respuesta":"Ten\u00e9s 5'; Texto = 'Tenés 5' }, @{ Json = '{"respuesta":"uno\'; Texto = 'uno' }, @{ Json = '{"respuesta":"uno\u00e'; Texto = 'uno' }
        @{ Json = '{"respuesta":"C:\\dos \"x\"\ny","ac'; Texto = "C:\dos `"x`"`ny" }) { Get-PartialAnswer $Json | Should -Be $Texto }
    It 'cada acción tiene su botón y su explicación' { foreach ($id in $assistantActions.Keys) { $assistantActions[$id].Boton | Should -Not -BeNullOrEmpty; $assistantActions[$id].Para | Should -Not -BeNullOrEmpty; $id | Should -Match '^[a-z-]+$' } }
    It 'ninguna acción toca la seguridad ni borra' { (@($assistantActions.Keys) -join ' ') | Should -Not -Match 'defender|seguridad|actualiza|borrar|eliminar|apagar' }
}

Describe 'Disco que falla' {
    BeforeAll { $sick = @{ Salud = @([pscustomobject]@{ Letras = @('C:'); Estado = 'Bien' }, [pscustomobject]@{ Letras = @('D:', 'E:'); Estado = 'Atención' }) } }
    It 'el aviso lo pone la app: <Pregunta> / <Respuesta>' -ForEach @(@{ Pregunta = '¿Dónde pongo mis fotos?'; Respuesta = 'Donde quieras.'; Sale = $true }, @{ Pregunta = 'hola'; Respuesta = 'Usá el D.'; Sale = $true }
        @{ Pregunta = 'hola'; Respuesta = '¿Qué te gustaría ver?'; Sale = $false }, @{ Pregunta = '¿Qué saco del arranque?'; Respuesta = 'Spotify.'; Sale = $false }) {
        $text = Get-DiskWarning $sick $Pregunta $Respuesta; [bool]$text | Should -Be $Sale; if ($Sale) { $text | Should -BeLike '*discos D y E pueden fallar*' }
    }
    It 'con los discos bien no dice nada' { Get-DiskWarning @{ Salud = @([pscustomobject]@{ Letras = @('C:'); Estado = 'Bien' }) } '¿Dónde guardo mis fotos?' 'En el C.' | Should -Be ''; Get-DiskWarning @{} 'fotos' 'disco' | Should -Be '' }
    It 'llega a la respuesta' {
        $fake = New-Object ServidorFalso; $assistantServer = "http://127.0.0.1:$($fake.Port)"; Mock Get-FreshContext { 'nada' }
        try { $fake.Answers['/v2/preguntar'] = Get-Events '{"respuesta":"Guardalas en el D.","accion":"disco"}'
            (Invoke-Assistant '¿Y mis fotos?' @() $sick (New-Progress)).Texto | Should -BeLike 'Guardalas en el D.*no guardes nada nuevo ahí.' } finally { $fake.Dispose() }
    }
}

Describe 'Cifras inventadas' {
    It '<Texto>: <Mal>' -ForEach @(@{ Texto = 'son 31 GB y 18,4 gigas'; Mal = '' }, @{ Texto = 'casi 5 gigas'; Mal = '' }, @{ Texto = 'son 4,31 GB'; Mal = '4,31 GB' }, @{ Texto = 'quedan 35 días y 13 %'; Mal = '' }, @{ Texto = 'quedan 13 días'; Mal = '13 días' }
        @{ Texto = 'está a 60 grados'; Mal = '60 grados' }, @{ Texto = '0,6 GB de Steam'; Mal = '' }, @{ Texto = '2 programas y 3 pasos'; Mal = '' }, @{ Texto = ''; Mal = '' }) {
        @(Get-InventedFigures $Texto '31,0 GB en 4 elementos; 18,4 GB; Chrome 4,8 GB; Steam 620 MB; 35 días; 13 %') -join ' ' | Should -Be $Mal
    }
}

Describe 'Qué ve' {
    BeforeAll {
        $data = @{ Analizado = $true; Unidades = @(@{ Letra = 'C:'; Libre = 50GB; Bytes = 500GB; Dias = 40 }); Salud = @([pscustomobject]@{ Letras = @('C:'); Tipo = 'SSD'; Estado = 'Atención'; Notas = @('3 errores') })
            Caches = @([pscustomobject]@{ Nombre = 'Chrome'; Bytes = 2GB }, [pscustomobject]@{ Nombre = 'Chica'; Bytes = 1MB })
            Sugerencias = @([pscustomobject]@{ Categoria = 'grandes'; Bytes = 3GB }, [pscustomobject]@{ Categoria = 'grandes'; Bytes = 1GB }); Aplicaciones = @([pscustomobject]@{ Nombre = 'Vieja'; Bytes = 0 })
            Arranque = @([pscustomobject]@{ Nombre = 'Steam'; Sobra = $true }, [pscustomobject]@{ Nombre = 'C:\Users\Juan Perez\mi raro.exe'; Sobra = $false }); Puntaje = 72; Juegos = @([pscustomobject]@{ Nombre = 'Juego Uno'; Ultima = 'hace 3 días' })
            Ajustes = @([pscustomobject]@{ Id = 'grabacion'; Nombre = 'Grabación de juegos'; Que = 'Deja de grabar de fondo.'; Estado = 'Recomendado' }, [pscustomobject]@{ Id = 'gpu'; Nombre = 'Placa de video'; Que = 'x'; Estado = 'Opcional' }, [pscustomobject]@{ Id = 'publicidad'; Nombre = 'Publicidad'; Que = 'x'; Estado = 'Bien' })
            Seguridad = @{ defender = 'encendido'; actualizaciones = 'manual' }; Cuarentena = @{ Cuantos = 2; Bytes = 1GB }; ModoJuego = $true; Dormir = $false; OptimizarSolo = $false }
        $facts = @{ Windows = 'Windows 11 25H2'; Ram = 16GB; RamLibre = 4GB; Nucleos = 12; Procesador = 5; Disco = 'SSD'; Encendida = 9 }
        $text = Get-AssistantContext $data $facts @{ Nombre = 'algo cargada'; Motivos = @('tiene la memoria justa') } ([pscustomobject]@{ Programas = @([pscustomobject]@{ Nombre = "Programa de $env:USERNAME en $env:COMPUTERNAME para juan.perez@ejemplo.com"; Bytes = 1GB }) }) @([pscustomobject]@{ Nombre = 'Fondo'; Bytes = 300MB })
    }
    It 'cuenta <Dato>' -ForEach @(@{ Dato = 'Disco C: 50 GB libres de 500 GB (10 % libre); a este ritmo se llena en 40 días' }, @{ Dato = 'Atención (3 errores)' }, @{ Dato = 'Archivos grandes sin usar: 4 GB en 2 elementos' }, @{ Dato = 'Programas que no se usan: 1: Vieja.' }, @{ Dato = 'el C puede fallar. Hay que copiar lo importante que está en C a otro disco' }
        @{ Dato = 'Arranque: 2 programas' }, @{ Dato = 'Conviene apagar: Steam.' }, @{ Dato = 'convienen en Optimizar: Grabación de juegos (Deja de grabar de fondo).' }, @{ Dato = 'para jugar: falta Grabación de juegos, Placa de video.' }, @{ Dato = 'Puntaje en Optimizar: 72 de 100' }, @{ Dato = 'Juegos: 1: Juego Uno (última vez hace 3 días)' }, @{ Dato = 'conviene dormir: Fondo 300 MB' }, @{ Dato = 'Defender: encendido' }, @{ Dato = 'modo juego activado' }, @{ Dato = 'porque tiene la memoria justa' }) {
        ($text -replace '(\d)[.,]0+ ', '$1 ').Contains($Dato) | Should -BeTrue
    }
    It 'no lleva rutas ni el nombre de la cuenta' { $text | Should -Not -Match '\\'; $text | Should -Match '\(ruta\)\. Conviene'; $text | Should -Not -Match 'Perez|raro'; $text | Should -Match 'Programa de \(usuario\) en \(equipo\) para \(correo\)'; $text | Should -Not -Match 'Chica' }
    It 'si la PC está liviana no da motivos de lentitud' { $light = Get-AssistantContext @{ Cuarentena = @{} } $facts @{ Nombre = 'liviana'; Motivos = @('8 programas se abren solos') } $null; $light | Should -Match 'No hay un motivo claro para que ande lenta; lo único para revisar es que 8 programas'; $light | Should -Not -Match 'porque' }
    It 'con los datos a medio analizar lo dice, y no inventa ceros' { $half = Get-AssistantContext @{ Cuarentena = @{} } $null $null $null; $half | Should -Match 'todavía se están analizando'; $half | Should -Not -Match 'Limpieza: 0' }
    It 'junta los datos reales de esta PC sin cambiar nada' { $fresh = Get-FreshContext $data; $fresh | Should -Match '^PC: Windows'; $fresh | Should -Match 'Lo que más memoria usa ahora'; $fresh | Should -Not -Match '[A-Z]:\\' }
}

Describe 'El plan' {
    BeforeAll {
        function New-PlanData { @{ Codigos = @{}; Analizado = $true; Cuarentena = @{}; ModoJuego = $false; Dormir = $false
            Caches = @([pscustomobject]@{ Nombre = 'Chrome'; Bytes = 2GB; Abierta = $true; Admin = $false }, [pscustomobject]@{ Nombre = 'De Windows'; Bytes = 1GB; Abierta = $false; Admin = $true })
            Sugerencias = @([pscustomobject]@{ Categoria = 'grandes'; Bytes = 3GB; Confianza = 'Alta' }, [pscustomobject]@{ Categoria = 'otras'; Bytes = 1GB; Confianza = 'Baja' })
            Aplicaciones = @([pscustomobject]@{ Nombre = 'Vieja'; Bytes = 1GB })
            Arranque = @([pscustomobject]@{ Id = 'id-steam'; Nombre = 'Steam'; Sobra = $true; Cuidado = $false }, [pscustomobject]@{ Id = 'id-sonido'; Nombre = 'Sonido'; Sobra = $false; Cuidado = $true })
            Ajustes = @([pscustomobject]@{ Id = 'grabacion'; Nombre = 'Grabación'; Que = 'x'; Estado = 'Recomendado' }, [pscustomobject]@{ Id = 'uac'; Nombre = 'UAC'; Que = 'x'; Estado = 'Recomendado'; Grupo = 'Seguridad' }, [pscustomobject]@{ Id = 'publicidad'; Nombre = 'Publicidad'; Que = 'x'; Estado = 'Bien' }) } }
    }
    It 'pone códigos solo a lo que se puede hacer sin riesgo' {
        $data = New-PlanData; $text = Get-AssistantContext $data $null $null $null
        $text | Should -Match 'Chrome 2[.,]0+ GB \(abierta ahora\) \[c1\]'; $text | Should -Match 'Steam \[r1\]'; $text | Should -Match '\[s1\]'; $text | Should -Match 'apagado \[j1\]'; $text | Should -Match 'apagado \[d1\]'
        # Lo que pide permisos para borrar, lo dudoso, el sonido, lo que ya está bien y desinstalar quedan afuera.
        (@($data.Codigos.Keys) | Sort-Object) -join ',' | Should -Be 'c1,d1,j1,m1,r1,s1'
        # El mismo ajuste conviene en general y para jugar: lleva un solo código.
        ([regex]::Matches($text, '\[m1\]')).Count | Should -Be 2
    }
    It 'sin pedirlos no hay códigos' { $data = New-PlanData; $data.Codigos = $null; Get-AssistantContext $data $null $null $null | Should -Not -Match '\[[a-z]\d' }
    It 'lo activado no se ofrece' { $data = New-PlanData; $data.ModoJuego = $true; $data.Dormir = $true; [void](Get-AssistantContext $data $null $null $null); $data.Codigos.Keys | Should -Not -Contain 'j1'; $data.Codigos.Keys | Should -Not -Contain 'd1' }
    It 'lee los códigos, sin repetir ni aceptar cualquier cosa' {
        (ConvertFrom-AssistantAnswer '{"respuesta":"ok","accion":"plan","elementos":["c1","m2","c1","rm -rf","C:\\Windows",7,"z"]}').Codigos -join ',' | Should -Be 'c1,m2'
        @((ConvertFrom-AssistantAnswer '{"respuesta":"ok","accion":"disco","elementos":["c1"]}').Codigos).Count | Should -Be 0
        @((ConvertFrom-AssistantAnswer '{"respuesta":"poné \"elementos\":[\"c9\"]","accion":"plan","elementos":[]}').Codigos).Count | Should -Be 0
    }
    It 'saca los códigos del texto: <Texto>' -ForEach @(@{ Texto = 'Limpio Chrome [c1] y Steam (r1).'; Queda = 'Limpio Chrome y Steam.' }, @{ Texto = 'Son tres [c1, c2 y c3].'; Queda = 'Son tres.' }, @{ Texto = 'El disco (D) tiene 3 GB (poco).'; Queda = 'El disco (D) tiene 3 GB (poco).' }) { Format-Answer $Texto | Should -Be $Queda }
    Context 'con el servidor' {
        BeforeEach { $fake = New-Object ServidorFalso; $assistantServer = "http://127.0.0.1:$($fake.Port)"; $ask = '/v2/preguntar'
            Mock Get-FreshContext { $data.Codigos['c1'] = @{ Tipo = 'Cache'; Clave = 'Chrome' }; $data.Codigos['m1'] = @{ Tipo = 'Ajuste'; Clave = 'grabacion' }; 'Chrome [c1], Grabación [m1]' } }
        AfterEach { $fake.Dispose() }
        It 'devuelve solo lo que estaba en la lista' {
            $fake.Answers[$ask] = Get-Events '{"respuesta":"Te preparé Chrome.","accion":"plan","elementos":["c1","c44","m1"]}'
            $r = Invoke-Assistant 'limpiá' @() @{} (New-Progress); $r.Accion | Should -Be 'plan'; @($r.Elementos | ForEach-Object { "$($_.Tipo)=$($_.Clave)" }) -join ',' | Should -Be 'Cache=Chrome,Ajuste=grabacion'
        }
        It 'un plan vacío o inventado no se ofrece' { foreach ($list in '[]', '["c9"]') { $fake.Answers[$ask] = Get-Events "{`"respuesta`":`"hola`",`"accion`":`"plan`",`"elementos`":$list}"; (Invoke-Assistant 'hola' @() @{} (New-Progress)).Accion | Should -Be '' } }
        It 'las cifras de un plan ya hecho se pueden repetir' {
            $fake.Answers[$ask] = Get-Events '{"respuesta":"Se liberaron 3,2 GB.","accion":"ninguna","elementos":[]}'
            (Invoke-Assistant '¿cuánto?' @([pscustomobject]@{ Quien = 'asistente'; Texto = 'Plan hecho. Liberé 3,2 GB.'; Hecho = $true; Fallo = $false }) @{} (New-Progress)).Texto | Should -Be 'Se liberaron 3,2 GB.'
        }
    }
}

Describe 'Revisiones de Gemini' {
    BeforeAll {
        . (Join-Path $source 'Diagnostico.ps1')
        . (Join-Path $source 'Herramientas.ps1')
    }
    BeforeEach {
        $fake = New-Object ServidorFalso; $assistantServer = "http://127.0.0.1:$($fake.Port)"; $ask = '/v2/preguntar'
        Mock Get-SystemFacts { $null }; Mock Get-MemoryUse { $null }; Mock Get-ProcessReport { @() }; Mock Get-Tweaks { @() }
        Mock Get-UpgradeFacts { @{ Procesador = 'Procesador de ejemplo'; Placa = 'Placa de ejemplo'; Ram = 16; Modulos = 2; Ranuras = 4; Portatil = $false; Disco = 'SSD'; DiscoLibre = 40; Memoria = 50; PicosMemoria = 0; PicosProcesador = 0; Juega = $true; Fps = 0; Juego = ''; PuntosPlaca = 8000; PuntosProcesador = 9000 } }
        Mock Get-FpsTests { @([pscustomobject]@{ Nombre = 'Juego Uno'; Sin = 90; Con = 104; SinBajo = 40; ConBajo = 55 }) }
        $fake.Answers[$ask] = Get-Events '{"respuesta":"Lo que más te frena es la grabación de fondo.","accion":"ninguna"}'
    }
    AfterEach { $fake.Dispose() }
    It 'en juegos manda el equipo, qué conviene mejorar y los FPS medidos, antes que lo demás' {
        $r = Invoke-AssistantReview 'juegos' @{ Cuarentena = @{} } $null (New-Progress)
        $r.Texto | Should -Be 'Lo que más te frena es la grabación de fondo.'
        $sent = ConvertFrom-Json @($fake.Taken())[0].Substring($ask.Length + 1)
        $sent.contexto | Should -Match '^Equipo para jugar: procesador Procesador de ejemplo, placa de video Placa de ejemplo, 16 GB de memoria en 2 módulos \(4 ranuras\)\.'
        $sent.contexto | Should -Match 'Qué conviene mejorar del equipo: Placa de video: Falta medir'
        $sent.contexto | Should -Match 'Juego Uno: 90 FPS sin modo juego y 104 con él'
        $sent.entrada | Should -Match 'mejor rendimiento posible en juegos'
    }
    It 'una partida manda lo que se midió mientras jugaba' {
        [void](Invoke-AssistantReview 'partida' @{ Cuarentena = @{} } @{ Nombre = 'Juego Uno'; Minutos = 42; Fps = 87; Bajo = 51; Cpu = 63; Memoria = 78; Frenados = 5 } (New-Progress))
        $sent = ConvertFrom-Json @($fake.Taken())[0].Substring($ask.Length + 1)
        $sent.contexto | Should -Match '^Partida recién terminada: Juego Uno, 42 minutos con el modo juego\. FPS en promedio: 87; en los peores momentos: 51\. Procesador en promedio al 63 %, memoria hasta el 78 %\. Frené 5 programas'
        $sent.entrada | Should -Match '^Terminé de jugar'
    }
    It 'sin FPS medidos lo dice, para que Gemini no los invente' {
        [void](Invoke-AssistantReview 'partida' @{ Cuarentena = @{} } @{ Nombre = 'Juego Uno'; Minutos = 10; Fps = 0; Bajo = 0; Cpu = 20; Memoria = 40; Frenados = 0 } (New-Progress))
        (ConvertFrom-Json @($fake.Taken())[0].Substring($ask.Length + 1)).contexto | Should -Match 'No se midieron los FPS'
    }
    It 'en Optimizar no manda los datos de juegos' {
        [void](Invoke-AssistantReview 'optimizar' @{ Cuarentena = @{} } $null (New-Progress))
        $sent = ConvertFrom-Json @($fake.Taken())[0].Substring($ask.Length + 1)
        $sent.contexto | Should -Not -Match 'Equipo para jugar'
        $sent.entrada | Should -Match 'acaba de analizar la velocidad'
    }
    It 'en Arranque manda programa por programa, y al plan solo entra lo del arranque' {
        Mock Get-StartupReport { [pscustomobject]@{ Segundos = 52; Antes = $null; Ahora = $null; Programas = @() } }
        $items = @([pscustomobject]@{ Id = 's'; Nombre = 'Sonido'; Encendido = $true; Cuidado = $true; Sobra = $false; Demora = $null; Nivel = ''; Falta = $false }
                   [pscustomobject]@{ Id = 'v'; Nombre = 'Viejo'; Encendido = $true; Cuidado = $false; Sobra = $true; Demora = 8.5; Nivel = 'Poco'; Falta = $false }
                   [pscustomobject]@{ Id = 'n'; Nombre = 'Nube'; Encendido = $true; Cuidado = $false; Sobra = $false; Demora = 1; Nivel = 'Mucho'; Falta = $false })
        $fake.Answers[$ask] = Get-Events '{"respuesta":"Conviene desactivar Viejo.","accion":"plan","elementos":["r1","r9"]}'
        $r = Invoke-AssistantReview 'arranque' @{ Cuarentena = @{}; Arranque = $items } $null (New-Progress)
        $sent = ConvertFrom-Json @($fake.Taken())[0].Substring($ask.Length + 1)
        $sent.contexto | Should -Match 'tranquilo a los 52 segundos'
        $sent.contexto | Should -Match 'Viejo \[r1\]: usa 8[.,]5 segundos de procesador al prender; hace mucho que no se usa\.'
        $sent.contexto | Should -Match '- Sonido: es de Windows, de la seguridad o del sonido: hay que dejarlo activado\.'
        $sent.contexto | Should -Match 'Nube \[r2\]: .*se usa mucho: conviene dejarlo activado'
        $sent.contexto | Should -Not -Match 'Equipo para jugar'
        $r.Accion | Should -Be 'plan'; @($r.Elementos | ForEach-Object { "$($_.Tipo)=$($_.Clave)" }) -join ',' | Should -Be 'Arranque=v'
    }
    It 'solo revisa lo que conoce' { { Invoke-AssistantReview 'otra' @{} $null (New-Progress) } | Should -Throw '*No sé qué revisar*' }
    It 'si falla el equipo, manda lo demás igual' {
        Mock Get-UpgradeFacts { throw 'sin WMI' }
        [void](Invoke-AssistantReview 'juegos' @{ Cuarentena = @{} } $null (New-Progress))
        (ConvertFrom-Json @($fake.Taken())[0].Substring($ask.Length + 1)).contexto | Should -Match '^FPS medidos'
    }
}
