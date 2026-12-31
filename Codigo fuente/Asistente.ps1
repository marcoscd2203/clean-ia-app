# Asistente de NitroSweep: contesta preguntas sobre esta PC con Gemini, de Google, a través del servidor de la app (carpeta «servidor»).
# No cambia nada: a lo sumo propone abrir algo de una lista fija. Se carga después de Optimizar.ps1.

# Lo único que puede proponer. Cada cosa abre una página o un análisis, que muestra todo y pregunta antes de tocar algo.
$assistantActions = [ordered]@{
    'plan'         = @{ Boton = 'Ver el plan';            Para = 'preparar en un solo paso lo que la persona pidió: limpiar, optimizar, sacar programas del arranque, preparar la PC para jugar o dormir lo que no se usa' }
    'limpieza'     = @{ Boton = 'Abrir Limpieza';         Para = 'borrar cachés y temporales, que los programas vuelven a crear' }
    'sugerencias'  = @{ Boton = 'Abrir Sugerencias';      Para = 'revisar archivos grandes, repetidos, modelos e instaladores que no se usan' }
    'aplicaciones' = @{ Boton = 'Abrir Aplicaciones';     Para = 'desinstalar programas que no se usan' }
    'arranque'     = @{ Boton = 'Abrir Arranque';         Para = 'elegir qué programas se abren solos con Windows' }
    'analizar-pc'  = @{ Boton = 'Analizar mi PC';         Para = 'ver el plan de mejoras de velocidad de esta PC y elegir cuáles aplicar' }
    'optimizar'    = @{ Boton = 'Abrir Optimizar';        Para = 'ver los ajustes de Windows uno por uno, o deshacerlos' }
    'procesos'     = @{ Boton = 'Qué trabaja de fondo';   Para = 'ver qué programas trabajan de fondo y cuáles dormir' }
    'memoria'      = @{ Boton = 'Qué usa la memoria';     Para = 'ver cuánta memoria usa cada programa' }
    'juegos'       = @{ Boton = 'Abrir Juegos';           Para = 'activar el modo juego o preparar Windows para jugar' }
    'disco'        = @{ Boton = 'Abrir Disco';            Para = 'ver qué carpetas ocupan más espacio o llevarlas a otro disco' }
    'salud'        = @{ Boton = 'Salud de los discos';    Para = 'ver si un disco está fallando' }
    'cuarentena'   = @{ Boton = 'Abrir Cuarentena';       Para = 'recuperar algo que se quitó' }
    'historial'    = @{ Boton = 'Abrir Historial';        Para = 'ver cuánto se liberó y cómo viene el espacio' }
}

# ---------------------------------------------------------------- Servidor

# Un Worker de Cloudflare. Tiene la clave de Gemini, las instrucciones y los límites: acá no hay ninguna clave.
$assistantServer = 'https://clean-ia-app.david-conde2203.workers.dev'
# Lo mismo que acepta el servidor (MAXIMO, en index.js), con un poco de aire.
# Versión de lo que se le cuenta a la persona antes de empezar. Se acepta una sola vez, en la primera ejecución: subirla no vuelve a
# preguntar. Lo que una versión mande de más arranca apagado para quien aceptó antes, y se prende en Ajustes, que ahí sí lo cuenta.
# 2: la charla y los planes. 3: además, la ayuda sola en Optimizar, Juegos y cada partida.
$assistantTerms = 3
function Test-AssistantAccepted($settings) { return [int]$settings.AsistentePermiso -ge 2 }
function Test-AssistantAlone($settings) { return ($settings.GeminiAyuda -ne $false -and [int]$settings.AsistentePermiso -ge 3) }
$assistantMaxContext = 11900; $assistantMaxInput = 11900

function Limit-Text([string]$text, [int]$most) { if ($text.Length -le $most) { $text } else { $text.Substring(0, $most - 1) + '…' } }

function New-ServerRequest([string]$context, [string]$said, [int]$timeout = 90000) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $request = [Net.HttpWebRequest][Net.WebRequest]::Create("$assistantServer/v2/preguntar")
    # No sigue redirecciones a otro lado.
    $request.AllowAutoRedirect = $false; $request.Timeout = $timeout; $request.ReadWriteTimeout = $timeout
    $bytes = [Text.Encoding]::UTF8.GetBytes((ConvertTo-Json @{ contexto = (Limit-Text $context $assistantMaxContext); entrada = (Limit-Text $said $assistantMaxInput) } -Compress))
    $request.Method = 'POST'; $request.ContentType = 'application/json'; $request.ContentLength = $bytes.Length
    try { $stream = $request.GetRequestStream() } catch { throw (Get-ServerError $_.Exception) }
    try { $stream.Write($bytes, 0, $bytes.Length) } finally { $stream.Dispose() }
    return $request
}

# El código del servidor, o el de Google si falló en medio de la respuesta, contado para que se entienda.
function Get-ServerReason([int]$status, [string]$code) {
    switch ($code) {
        'limite_minuto' { return 'Hiciste muchas preguntas seguidas. Esperá un minuto y probá de nuevo.' }
        'limite_dia' { return 'Llegaste al límite de preguntas de hoy. Mañana podés seguir.' }
        'limite_total' { return 'El asistente llegó a su límite de hoy entre todos los que lo usan. Probá mañana.' }
        'limite_google' { return 'Gemini llegó a su límite de uso. Esperá un rato y probá de nuevo.' }
        'pais' { return 'El asistente no está disponible en tu país: Google no lo permite con esta versión.' }
    }
    if ($code -in 'sin_clave', 'clave_rechazada') { return 'El asistente no está disponible por ahora. El resto de la app anda igual.' }
    if ($code -in 'safety', 'recitation', 'language', 'prohibited_content', 'spii', 'blocklist', 'content_blocked') { return 'Gemini no quiso contestar eso. Preguntalo de otra forma.' }
    if ($status -eq 429 -or $code -match 'rate_limit|quota|too_many|RESOURCE_EXHAUSTED') { return 'Gemini llegó a su límite de uso. Esperá un rato y probá de nuevo.' }
    if ($status -in 404, 405 -or $code -eq 'pedido') { return 'Esta versión de la app ya no se entiende con el asistente. Buscá actualizaciones en Ajustes.' }
    if ($status -ge 500 -or $code -match 'service_unavailable|api_error|UNAVAILABLE|gateway_timeout|deadline') { return 'El asistente está saturado. Probá de nuevo en un momento.' }
    return "El asistente contestó con un error$(if ($status) { " ($status)" } elseif ($code) { " ($code)" }). Probá de nuevo."
}

function Get-ServerError($failure) {
    $web = $failure; while ($web -and $web -isnot [Net.WebException]) { $web = $web.InnerException }
    if (-not $web) { if ($failure -is [IO.IOException] -or $failure.InnerException -is [IO.IOException]) { return 'Se cortó la conexión con el asistente. Probá de nuevo.' }; return $failure.Message }
    if ($web.Response) {
        $code = ''
        try { $reader = New-Object IO.StreamReader($web.Response.GetResponseStream(), [Text.Encoding]::UTF8); try { $code = [string](ConvertFrom-Json $reader.ReadToEnd()).error.code } finally { $reader.Dispose() } } catch { }
        return Get-ServerReason ([int]$web.Response.StatusCode) $code
    }
    if ($web.Status -eq 'Timeout') { return 'El asistente tardó demasiado. Probá de nuevo.' }
    return 'No pude llegar al asistente. Fijate que haya internet.'
}

# Lee la respuesta a medida que llega. $each recibe cada aviso; si se corta antes del último, es un error.
function Read-ServerEvents($request, $progress, [scriptblock]$each) {
    $progress.Pedido = $request
    try {
        if ($progress.Cancelar) { return }
        $response = $request.GetResponse()
        try {
            $reader = New-Object IO.StreamReader($response.GetResponseStream(), [Text.Encoding]::UTF8); $finished = $false
            while ($null -ne ($line = $reader.ReadLine())) {
                if ($progress.Cancelar) { return }
                if (-not $line.StartsWith('data:')) { continue }
                $text = $line.Substring(5).Trim()
                if (-not $text -or $text -eq '[DONE]') { continue }
                $part = ConvertFrom-Json $text
                if ($part.error) { throw (Get-ServerReason 0 ([string]$part.error.code)) }
                if ($part.event_type -eq 'interaction.completed') { $finished = $true }
                & $each $part
            }
            if (-not $finished -and -not $progress.Cancelar) { throw 'Se cortó la conexión con el asistente. Probá de nuevo.' }
        } finally { $response.Dispose() }
    } catch {
        if ($progress.Cancelar) { return }
        throw (Get-ServerError $_.Exception)
    } finally { $progress.Pedido = $null }
}

# ---------------------------------------------------------------- Qué sabe de esta PC

# Lo que se le cuenta al modelo: frases completas y cuentas ya hechas, porque los modelos a veces suman mal o mezclan números juntos.
# Va tal cual. Sin rutas ni nombres de archivos. $data es lo que la ventana ya analizó.
# $data.Codigos, si viene, se llena con lo que se puede poner en un plan: cada cosa lleva un código entre corchetes y Gemini elige
# códigos, nunca nombres. Lo que no tiene código (Windows, la seguridad, desinstalar) no se puede pedir.
function Get-AssistantContext($data, $facts, $load, $memory, $background) {
    $lines = New-Object Collections.Generic.List[string]
    $codes = $data.Codigos
    $mark = { param([string]$letter, [string]$kind, [string]$key)
        if ($null -eq $codes) { return '' }
        $known = @($codes.Keys | Where-Object { $codes[$_].Tipo -eq $kind -and $codes[$_].Clave -eq $key })
        if ($known.Count) { return " [$($known[0])]" }
        $id = "$letter$(1 + @($codes.Keys | Where-Object { $_ -clike "$letter*" }).Count)"
        $codes[$id] = @{ Tipo = $kind; Clave = $key }
        return " [$id]"
    }
    $sum = { param($items) [long](($items | Measure-Object Bytes -Sum).Sum) }
    # Lo que trae una revisión (juegos, partida) va primero: si el texto es muy largo, se corta lo de abajo.
    foreach ($line in @($data.Extra)) { if ($line) { $lines.Add([string]$line) } }
    if ($data.DetalleArranque) {
        foreach ($line in @(Get-StartupContext @($data.Arranque) $mark)) { $lines.Add($line) }
    }
    if ($facts) {
        $lines.Add("PC: $($facts.Windows), $(Format-Size $facts.Ram) de memoria ($(Format-Size $facts.RamLibre) libres), procesador de $($facts.Nucleos) hilos al $($facts.Procesador) %, Windows en $(if ($facts.Disco) { $facts.Disco } else { 'un disco' }).")
        $lines.Add("Encendida hace $($facts.Encendida) días sin reiniciar.")
        if ($load -and $load.Nombre -eq 'liviana') { $lines.Add("Carga: liviana. No hay un motivo claro para que ande lenta$(if (@($load.Motivos).Count) { "; lo único para revisar es que $(@($load.Motivos) -join ', ')" }).") }
        elseif ($load) { $lines.Add("Carga: $($load.Nombre)$(if (@($load.Motivos).Count) { ", porque $(@($load.Motivos) -join ', ')" }).") }
    }
    $limits = @($facts.Limites | Where-Object { $_ -and $_.Estado -eq 'Mirar' })
    if ($limits.Count) { $lines.Add("Frenos del equipo que no arregla un ajuste: $(@($limits | ForEach-Object { $_.Que.TrimEnd('.') }) -join '; ').") }
    $failing = @(Get-FailingDrives $data)
    foreach ($drive in @($data.Unidades)) { $lines.Add("Disco $(([string]$drive.Letra).TrimEnd(':')): $(Format-Size $drive.Libre) libres de $(Format-Size $drive.Bytes) ($([int](100 * $drive.Libre / [Math]::Max(1L, $drive.Bytes))) % libre)$(if ($drive.Dias) { "; a este ritmo se llena en $($drive.Dias) días" })$(if (([string]$drive.Letra).TrimEnd(':', '\') -in $failing) { '; está fallando, NO sirve para guardar nada' }).") }
    foreach ($disk in @($data.Salud | Where-Object { $_ })) { $lines.Add("Salud del disco $((@($disk.Letras) -join ' ') -replace ':', '') ($($disk.Tipo)): $($disk.Estado)$(if (@($disk.Notas).Count) { " ($(@($disk.Notas) -join '; '))" }).")
        if ($disk.Estado -in 'Atención', 'Mal') { $name = (@($disk.Letras) -join ' ') -replace ':', ''; $lines.Add("AVISO, solo si preguntan por los discos: el $name puede fallar. Hay que copiar lo importante que está en $name a otro disco, y no guardar nada nuevo en $name.") }
    }
    if ($data.Analizado) {
        $caches = @($data.Caches | Where-Object { $_.Bytes -ge 10MB } | Sort-Object Bytes -Descending)
        $lines.Add("Limpieza: $(Format-Size (& $sum $caches)) en cachés y temporales$(if ($caches.Count) { '. Los que más ocupan: ' + (@($caches | Select-Object -First 12 | ForEach-Object { "$($_.Nombre) $(Format-Size $_.Bytes)$(if ($_.Abierta) { ' (abierta ahora)' })$(if (-not $_.Admin) { & $mark 'c' 'Cache' $_.Nombre })" }) -join ', ') }).")
        $groups = @($data.Sugerencias | Where-Object { $_ } | Group-Object Categoria | ForEach-Object { [pscustomobject]@{ Nombre = $(if ($Categories[$_.Name]) { $Categories[$_.Name].Nombre } else { $_.Name }); Cuantos = $_.Count; Bytes = & $sum $_.Group; Clave = $_.Name; Seguros = @($_.Group | Where-Object { $_.Confianza -eq 'Alta' }).Count } } | Sort-Object Bytes -Descending)
        $lines.Add("Sugerencias: $(if ($groups.Count) { @($groups | ForEach-Object { "$($_.Nombre): $(Format-Size $_.Bytes) en $($_.Cuantos) elementos$(if ($_.Seguros) { ", $($_.Seguros) de confianza alta$(& $mark 's' 'Sugerencia' $_.Clave)" })" }) -join '; ' } else { 'ninguna' }).")
        $apps = @($data.Aplicaciones | Where-Object { $_ } | Sort-Object Bytes -Descending)
        $lines.Add("Programas que no se usan: $(if ($apps.Count) { "$($apps.Count)$(if (& $sum $apps) { " que ocupan $(Format-Size (& $sum $apps)) en total" }): " })$(if ($apps.Count) { @($apps | Select-Object -First 6 | ForEach-Object { "$($_.Nombre)$(if ($_.Bytes -gt 0) { " $(Format-Size $_.Bytes)" })" }) -join ', ' } else { 'ninguno' })$(if ($apps.Count -gt 6) { " y $($apps.Count - 6) más" }).")
        $start = @($data.Arranque | Where-Object { $_ })
        $spare = @($start | Where-Object { $_.Sobra } | ForEach-Object { $_.Nombre })
        $lines.Add("Arranque: $($start.Count) programas se abren solos$(if ($start.Count) { ': ' + (@($start | Select-Object -First 20 | ForEach-Object { "$($_.Nombre)$(if ($_.Id -and -not $_.Cuidado) { & $mark 'r' 'Arranque' $_.Id })" }) -join ', ') })$(if ($spare.Count) { ". Conviene apagar: $($spare -join ', ')" }).")
    } else { $lines.Add('Limpieza, sugerencias, programas y arranque: todavía se están analizando.') }
    if ($data.Puntaje) { $lines.Add("Puntaje en Optimizar: $($data.Puntaje) de 100. Baja por lo que pesa en la PC y por lo que falta ajustar.") }
    if ($data.Ajustes) {
        $advised = @($data.Ajustes | Where-Object { $_.Estado -eq 'Recomendado' })
        if ($advised.Count) { $lines.Add("Mejoras que convienen en Optimizar: $(@($advised | ForEach-Object { "$($_.Nombre)$(if ($_.Grupo -ne 'Seguridad') { & $mark 'm' 'Ajuste' $_.Id }) ($(([string]$_.Que).TrimEnd('.')))" }) -join '; ').") }
        else { $lines.Add('Optimizar: no hay ajustes pendientes que convenga cambiar.') }
        $forGames = @($data.Ajustes | Where-Object { $_.Id -in $gameTweaks -and $_.Estado -ne 'Bien' })
        $lines.Add("Preparar Windows para jugar: $(if ($forGames.Count) { 'falta ' + (@($forGames | ForEach-Object { "$($_.Nombre)$(& $mark 'm' 'Ajuste' $_.Id)" }) -join ', ') } else { 'ya está hecho' }).")
    }
    $games = @($data.Juegos | Where-Object { $_ })
    if ($games.Count) { $lines.Add("Juegos: $($games.Count): $(@($games | Select-Object -First 12 | ForEach-Object { "$($_.Nombre)$(if ($_.Ultima) { " (última vez $($_.Ultima))" })" }) -join ', ').") }
    elseif ($data.Analizado) { $lines.Add('Juegos: todavía no encontré ninguno.') }
    if ($memory) { $lines.Add("Lo que más memoria usa ahora: $(@($memory.Programas | Select-Object -First 6 | ForEach-Object { "$($_.Nombre) $(Format-Size $_.Bytes)" }) -join ', ').") }
    $idle = @($background | Where-Object { $_ })
    if ($idle.Count) { $lines.Add("Abiertos de fondo que conviene dormir: $(@($idle | Select-Object -First 8 | ForEach-Object { "$($_.Nombre) $(Format-Size $_.Bytes)" }) -join ', ').") }
    if ($data.Seguridad) { $lines.Add("Defender: $($data.Seguridad.defender). Actualizaciones de Windows: $($data.Seguridad.actualizaciones).") }
    $lines.Add("Cuarentena: $([int]$data.Cuarentena.Cuantos) elementos, $(Format-Size ([long]$data.Cuarentena.Bytes)).")
    $lines.Add("En esta app: modo juego $(if ($data.ModoJuego) { 'activado' } else { "apagado$(& $mark 'j' 'Modo' 'juego')" }), dormir lo que no se usa $(if ($data.Dormir) { 'activado' } else { "apagado$(& $mark 'd' 'Modo' 'dormir')" }), optimizar solo $(if ($data.OptimizarSolo) { 'activado' } else { 'apagado' }).")
    $text = $lines -join "`n"
    # Por las dudas: si un nombre trae una ruta o la cuenta de Windows, no va.
    # Puede tener espacios: se corta recién donde termina el dato.
    $text = [regex]::Replace($text, '(?m)(\b[A-Za-z]:|\\)\\[^,;()\n]*?(?=\.\s+\p{Lu}|[,;()\n]|\.?$)', '(ruta)')
    if ($env:USERNAME -and $env:USERNAME.Length -ge 3) { $text = [regex]::Replace($text, "(?i)\b$([regex]::Escape($env:USERNAME))\b", '(usuario)') }
    if ($env:COMPUTERNAME) { $text = [regex]::Replace($text, "(?i)\b$([regex]::Escape($env:COMPUTERNAME))\b", '(equipo)') }
    return [regex]::Replace($text, '[\w.+-]+@[\w-]+\.[\w.-]+\w', '(correo)')
}

# Los datos se miran de nuevo en cada pregunta: lo que dice el asistente tiene que ser de ahora.
function Get-FreshContext($data) {
    $facts = $null; $load = $null; $memory = $null; $background = @()
    try { $facts = Get-SystemFacts @($data.Arranque); $load = Get-SystemLoad $facts } catch { }
    try { $memory = Get-MemoryUse 6 } catch { }
    if (-not $data.Ajustes) { try { $data.Ajustes = @(Get-Tweaks) } catch { } }
    try { $background = @(Get-ProcessReport 1 | Where-Object { $_.Estado -eq 'Sin usar' -and $_.Decision.Dormir }) } catch { }
    Get-AssistantContext $data $facts $load $memory $background
}

# ---------------------------------------------------------------- Revisiones: Gemini acompaña a las funciones de la app

# Lo que la app le pregunta sola al terminar un análisis, al abrir Juegos y al terminar una partida. Gemini no cambia nada:
# a lo sumo arma un plan con los códigos de siempre, y la persona lo revisa y lo confirma.
$assistantReviews = @{
    optimizar = 'NitroSweep acaba de analizar la velocidad de mi PC. En 2 o 3 frases cortas decime qué es lo que más la frena y armá el plan con lo que más velocidad le da, primero lo que más se nota. No propongas lo que ya está hecho.'
    juegos    = 'Quiero el mejor rendimiento posible en juegos: más FPS, menos tirones y menos demora. Con los datos de mi PC, de la placa de video y de mis juegos, decime en 3 o 4 frases cortas qué limita más el rendimiento al jugar y armá el plan con todo lo que ayude, primero lo que más se nota en los juegos: el modo juego, dormir lo que no se usa, los ajustes de Windows para jugar y sacar del arranque lo que pesa. No propongas lo que ya está hecho.'
    arranque  = 'Quiero que Windows prenda más rápido. Con la lista de programas que se abren solos y lo que midió NitroSweep, decime en 4 o 5 frases cortas, con sus nombres, cuáles conviene desactivar y por qué, y cuáles conviene dejar activados y por qué. No propongas desactivar la seguridad, el sonido ni los controladores, ni lo que se usa mucho. Armá el plan solo con los que conviene desactivar, primero el que más demora. Si está bien así, decilo y no armes un plan.'
    partida   = 'Terminé de jugar. Con lo que midió NitroSweep en la partida, decime en 3 o 4 frases cortas qué limitó el rendimiento y armá el plan para que la próxima partida ande mejor, primero lo que más FPS da. No propongas lo que ya está hecho.'
}

# Programa por programa, con lo que hace falta para decidir. $mark pone el código con el que se puede sumar al plan.
function Get-StartupContext($items, $mark) {
    $report = $null; try { $report = Get-StartupReport } catch { }
    if ($report) { "Último arranque medido: Windows quedó tranquilo a los $($report.Segundos) segundos de mostrar el escritorio.$(if ($null -ne $report.Antes) { " Los primeros que medí tardaban $($report.Antes) segundos y los últimos, $($report.Ahora)." })" }
    else { 'Todavía no hay arranques medidos: no se sabe cuántos segundos demora cada programa.' }
    $items = @($items | Where-Object { $_ } | Sort-Object @{ Expression = { [double]$_.Demora }; Descending = $true }, Nombre)
    if (-not $items.Count) { 'Ningún programa se abre solo con Windows.'; return }
    'Programas que se abren solos, primero los que más procesador usan al prender:'
    foreach ($item in @($items | Select-Object -First 30)) {
        $notes = @(
            if ($null -ne $item.Demora) { "usa $('{0:0.#}' -f $item.Demora) segundos de procesador al prender" }
            if ($item.Cuidado) { 'es de Windows, de la seguridad o del sonido: hay que dejarlo activado' }
            elseif ($item.Falta) { 'su programa ya no existe' }
            elseif ($item.Sobra) { 'hace mucho que no se usa' }
            elseif ($item.Nivel -eq 'Mucho') { 'se usa mucho: conviene dejarlo activado' }
            elseif ($item.Nivel -eq 'Poco') { 'se usa poco' }
        )
        "- $($item.Nombre)$(if ($item.Id -and -not $item.Cuidado) { & $mark 'r' 'Arranque' $item.Id })$(if ($notes.Count) { ": $($notes -join '; ')" })."
    }
}

# Más datos para jugar: el equipo, qué conviene mejorar, los FPS medidos y la partida que terminó.
function Get-GameContext($session) {
    $lines = New-Object Collections.Generic.List[string]
    if ($session) {
        $measured = if ($session.Fps) { ". FPS en promedio: $($session.Fps); en los peores momentos: $($session.Bajo)" } else { '. No se midieron los FPS: en Juegos se activan con «Activar FPS»' }
        $lines.Add("Partida recién terminada: $($session.Nombre), $($session.Minutos) minutos con el modo juego$measured. Procesador en promedio al $($session.Cpu) %, memoria hasta el $($session.Memoria) %$(if ($session.Frenados) { ". Frené $($session.Frenados) programas de fondo mientras jugaba" }).")
    }
    try {
        $hardware = Get-UpgradeFacts
        $lines.Add("Equipo para jugar: procesador $($hardware.Procesador), placa de video $(if ($hardware.Placa) { $hardware.Placa } else { 'sin datos' }), $($hardware.Ram) GB de memoria en $($hardware.Modulos) módulos$(if ($hardware.Ranuras) { " ($($hardware.Ranuras) ranuras)" })$(if ($hardware.Portatil) { ', es una portátil' }).")
        $lines.Add("Qué conviene mejorar del equipo: $(@(Get-UpgradeAdvice $hardware | ForEach-Object { "$($_.Pieza): $($_.Estado) ($(([string]$_.Que).TrimEnd('.')))" }) -join '; ').")
    } catch { }
    try {
        $tests = @(Get-FpsTests | Select-Object -First 3)
        if ($tests.Count) { $lines.Add("FPS medidos con y sin modo juego: $(@($tests | ForEach-Object { Format-FpsResult $_ }) -join ' ')") }
    } catch { }
    $lines.ToArray()
}

function Invoke-AssistantReview([string]$kind, $data, $session, $progress) {
    if (-not $assistantReviews.ContainsKey($kind)) { throw 'No sé qué revisar.' }
    $data.Extra = if ($kind -in 'optimizar', 'arranque') { @() } else { @(Get-GameContext $session) }
    $data.DetalleArranque = $kind -eq 'arranque'
    $answer = Invoke-Assistant $assistantReviews[$kind] @() $data $progress
    if ($kind -eq 'arranque') {
        # En esta página el plan es solo del arranque.
        $answer.Elementos = @($answer.Elementos | Where-Object { $_.Tipo -eq 'Arranque' })
        if ($answer.Accion -and -not $answer.Elementos.Count) { $answer.Accion = '' }
    }
    return $answer
}

# ---------------------------------------------------------------- Preguntar

# El texto de la respuesta mientras el JSON todavía está llegando.
function Get-PartialAnswer([string]$json) {
    $found = [regex]::Match($json, '"respuesta"\s*:\s*"((?:[^"\\]|\\u[0-9a-fA-F]{4}|\\[^u])*)')
    if (-not $found.Success) { return '' }
    [regex]::Replace($found.Groups[1].Value, '\\(?:u([0-9a-fA-F]{4})|(.))', {
        param($m)
        if ($m.Groups[1].Success) { return [string][char][Convert]::ToInt32($m.Groups[1].Value, 16) }
        switch -CaseSensitive ($m.Groups[2].Value) { 'n' { "`n" } 'r' { '' } 't' { ' ' } 'b' { '' } 'f' { '' } default { $_ } }
    })
}

# Qué contestó y qué propone. Lo que no está en la lista de acciones no vale.
function ConvertFrom-AssistantAnswer([string]$text) {
    $text = [regex]::Replace($text, '(?s)<think>.*?(</think>|$)', '').Trim()
    $action = ''; $chosen = @()
    $json = [regex]::Replace($text, '^```(?:json)?\s*|\s*```$', '')
    if ($json.StartsWith('{')) {
        $answer = Get-PartialAnswer $json
        $found = [regex]::Match($json, '"accion"\s*:\s*"([a-z-]+)"')
        if ($found.Success -and $assistantActions.Contains($found.Groups[1].Value)) { $action = $found.Groups[1].Value }
        $list = [regex]::Match($json, '"elementos"\s*:\s*\[([^\]]*)\]')
        if ($action -eq 'plan' -and $list.Success) { $chosen = @([regex]::Matches($list.Groups[1].Value, '"([a-z]\d{1,2})"') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique) }
    } else { $answer = $text }
    [pscustomobject]@{ Texto = Format-Answer $answer; Accion = $action; Codigos = $chosen }
}

# Sin las marcas de Markdown ni los códigos del plan, que algunos modelos ponen igual.
function Format-Answer([string]$text) {
    $text = $text -replace "`r", '' -replace '\*\*|__|`', ''
    $text = [regex]::Replace($text, '(?m)^\s*#{1,6}\s+', '')
    $text = [regex]::Replace($text, ' ?[\[(][a-z]\d{1,2}(?:(?:, ?| y )[a-z]\d{1,2})*[\])]', '')
    $text = [regex]::Replace($text, '(?m)^\s*[-*]\s+', '•  ')
    return [regex]::Replace($text, "\n{3,}", "`n`n").Trim()
}

# La charla viaja entera en cada pedido, porque no se le pide a Google que la guarde. Va solo lo último.
# $history: lo anterior, con Quien ('vos' o 'asistente') y Texto.
function Get-AssistantInput([string]$question, $history) {
    $turns = @($history | Where-Object { $_ -and $_.Texto -and -not $_.Fallo } | Select-Object -Last 6 | ForEach-Object { "$(if ($_.Quien -eq 'asistente') { 'Asistente' } else { 'Persona' }): $(Limit-Text $_.Texto 1200)" })
    if (-not $turns.Count) { return $question }
    return "Lo anterior de la charla:`n$($turns -join "`n")`n`nPregunta de ahora: $question"
}

# Letras de los discos que Windows da por malos.
function Get-FailingDrives($data) { @($data.Salud | Where-Object { $_ -and $_.Estado -in 'Atención', 'Mal' } | ForEach-Object { $_.Letras } | Where-Object { $_ } | ForEach-Object { ([string]$_).TrimEnd(':', '\') }) }

# Lo escribe la app, no el modelo: probando con un modelo chico, 1 de 2 veces sugirió guardar las fotos en el disco que fallaba.
function Get-DiskWarning($data, [string]$question, [string]$answer) {
    $bad = @(Get-FailingDrives $data)
    if (-not $bad.Count) { return '' }
    $mentions = $answer -cmatch "\b($($bad -join '|'))\b" -or "$question $answer" -match 'disco|guard|copi|respald|backup|fotos|mover|pasar|disk|save|copy|photo|move'
    if (-not $mentions) { return '' }
    if ($bad.Count -eq 1) { return "Ojo: Windows dice que el disco $($bad[0]) puede fallar. Copiá lo importante a otro disco y no guardes nada nuevo ahí." }
    return "Ojo: Windows dice que los discos $($bad -join ' y ') pueden fallar. Copiá lo importante a otro y no guardes nada nuevo ahí."
}

# Cantidades con unidad que no salen de los datos (se acepta redondear). Los modelos a veces inventan o juntan cifras.
function Get-InventedFigures([string]$answer, [string]$known) {
    $pattern = '(\d+(?:[.,]\d+)?)\s*(GB|MB|KB|TB|gigas?|megas?|%|días?|days?|grados?|degrees?|°)'
    $read = { param($text) foreach ($m in [regex]::Matches($text, $pattern, 'IgnoreCase')) {
        $unit = $m.Groups[2].Value.ToLowerInvariant(); $scale = 1.0
        if ($unit -match '^(gb|giga)') { $unit = 'b'; $scale = 1024.0 } elseif ($unit -eq 'tb') { $unit = 'b'; $scale = 1048576.0 } elseif ($unit -match '^(mb|mega)') { $unit = 'b' } elseif ($unit -eq 'kb') { $unit = 'b'; $scale = 1 / 1024.0 } elseif ($unit -match '^d') { $unit = 'd' } elseif ($unit -match '^g|°') { $unit = 'g' }
        [pscustomobject]@{ Texto = $m.Value; Valor = $scale * [double]::Parse($m.Groups[1].Value.Replace(',', '.'), [Globalization.CultureInfo]::InvariantCulture); Unidad = $unit } } }
    $real = @(& $read $known)
    @(& $read $answer | Where-Object { $one = $_; -not @($real | Where-Object { $_.Unidad -eq $one.Unidad -and [Math]::Abs($_.Valor - $one.Valor) -le 0.05 * $_.Valor + $(if ($one.Unidad -eq 'b') { 0.5 } else { 0 }) }).Count } | ForEach-Object { $_.Texto })
}

function Invoke-Assistant([string]$question, $history, $data, $progress) {
    $question = $question.Trim()
    if (-not $question) { throw 'Escribí una pregunta.' }
    $progress.Texto = 'Mirando cómo está tu PC…'
    $data.Codigos = @{}
    if ($question -match '(?i)arranque|se abren? sol[oa]s?|\bprend|al iniciar|startup|boot') { $data.DetalleArranque = $true }
    $context = Get-FreshContext $data
    if ($progress.Cancelar) { return [pscustomobject]@{ Texto = ''; Accion = ''; Elementos = @(); Cancelado = $true; Cortada = $false } }
    $progress.Texto = 'Pensando…'
    $said = Get-AssistantInput $question $history
    # El servidor pide las respuestas en español: con la app en inglés se lo aclaro acá.
    if ([Idioma]::English) { $said += "`n`n(Answer in English, not in Spanish.)" }
    $doubt = $false
    # Si da una cifra que no está en los datos, se le pide una vez más; si insiste, se avisa.
    foreach ($try in 1, 2) {
        $raw = New-Object Text.StringBuilder; $state = @{ Final = ''; Pintado = [Diagnostics.Stopwatch]::StartNew() }
        Read-ServerEvents (New-ServerRequest $context $said) $progress {
            param($part)
            if ($part.event_type -eq 'step.delta' -and $part.delta.type -eq 'text') { [void]$raw.Append([string]$part.delta.text) }
            if ($part.event_type -eq 'interaction.completed') { $state.Final = [string]$part.interaction.status }
            if ($state.Pintado.ElapsedMilliseconds -ge 80) { $progress.Parcial = Format-Answer (Get-PartialAnswer $raw.ToString()); $state.Pintado.Restart() }
        }
        $answer = ConvertFrom-AssistantAnswer $raw.ToString()
        if ($progress.Cancelar) { break }
        $wrong = @(Get-InventedFigures $answer.Texto "$context $question $(@($history | ForEach-Object { if ($_.Quien -eq 'vos' -or $_.Hecho) { $_.Texto } }) -join ' ')")
        $doubt = [bool]$wrong.Count
        if (-not $doubt) { break }
        if ($try -eq 1) { $said = "$said`n`nTu respuesta anterior fue: $(Limit-Text $answer.Texto 1500)`nEstas cifras no están en los DATOS: $($wrong -join ', '). Contestá de nuevo la misma pregunta usando solo cifras copiadas de los DATOS, sin mencionar esta corrección." }
    }
    $warning = Get-DiskWarning $data $question $answer.Texto
    if ($warning -and $answer.Texto -and -not $progress.Cancelar) { $answer.Texto += "`n`n$warning" }
    if ($doubt -and $answer.Texto) { $answer.Texto += "`n`nNo pude confirmar alguna de estas cifras: mirala en su página." }
    if (-not $answer.Texto -and -not $progress.Cancelar) { throw 'Gemini no contestó nada. Probá de nuevo.' }
    # Solo lo que de verdad estaba en la lista. Un plan sin nada adentro no se ofrece.
    $items = @($answer.Codigos | Where-Object { $data.Codigos.ContainsKey($_) } | ForEach-Object { [pscustomobject]$data.Codigos[$_] })
    $action = if ($progress.Cancelar -or ($answer.Accion -eq 'plan' -and -not $items.Count)) { '' } else { $answer.Accion }
    [pscustomobject]@{ Texto = $answer.Texto; Accion = $action; Elementos = $items; Cancelado = [bool]$progress.Cancelar; Cortada = $state.Final -eq 'incomplete' }
}
