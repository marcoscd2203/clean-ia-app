# Lo de la 2.23: historial por juego, copia de partidas, mover juegos, prueba de velocidad, modo trabajo, límite por programa, permisos,
# controladores viejos, borrado seguro, ordenar carpetas, tareas programadas e informe mensual.
# Se carga después de Cuidado.ps1; lo de bajo nivel (SpeedTest y SecureErase) está en Herramientas.cs y la página, en Limpiador-IA.ps1.

$savesFile = Join-Path $dataFolder 'guardados.json'
$speedFile = Join-Path $dataFolder 'velocidad.json'
$workFile = Join-Path $dataFolder 'trabajo.json'
$tidyFile = Join-Path $dataFolder 'orden.json'

# ---------------------------------------------------------------- Historial por juego

# Cada partida queda junto a las horas del juego, en esta PC. Las últimas 60 alcanzan para comparar.
function Add-GameSession([string]$path, $session, [DateTime]$now = (Get-Date)) {
    $log = Read-Json $gameLogFile @{}; $entry = $log[(Get-GameFolder $path).ToLowerInvariant()]
    if (-not $entry) { return }
    $played = @{ Fecha = $now.ToString('o'); Minutos = [int]$session.Minutos; Fps = [int]$session.Fps; Bajo = [int]$session.Bajo; Grados = [int]$session.Grados; Max = [int]$session.Max }
    $entry.Partidas = @(@($entry.Partidas | Where-Object { $_ }) + $played | Select-Object -Last 60)
    Write-Json $gameLogFile $log
}

# ¿Anda peor que antes? Las tres últimas partidas contra las de antes, por la mediana. Una sola partida mala no alcanza para decirlo.
function Get-GameTrend($sessions) {
    $long = @($sessions | Where-Object { $_ -and [int]$_.Minutos -ge 10 } | Sort-Object { [DateTime]::Parse($_.Fecha) })
    $compare = { param($name)
        $values = @($long | Where-Object { [double]$_.$name -gt 0 } | ForEach-Object { [double]$_.$name })
        if ($values.Count -ge 6) { @{ Ahora = Get-Middle @($values | Select-Object -Last 3); Antes = Get-Middle @($values | Select-Object -First ($values.Count - 3) | Select-Object -Last 10) } } }
    $fps = & $compare 'Fps'; $heat = & $compare 'Grados'
    $change = if ($fps) { [int][Math]::Round(100 * ($fps.Ahora - $fps.Antes) / $fps.Antes) }
    $rise = if ($heat) { [int][Math]::Round($heat.Ahora - $heat.Antes) }
    $verdict = if (-not $fps -and -not $heat) { 'Falta' } elseif (($fps -and $change -le -12) -or ($heat -and $rise -ge 6)) { 'Peor' } elseif ($fps -and $change -ge 12) { 'Mejor' } else { 'Igual' }
    [pscustomobject]@{ Veredicto = $verdict; Cambio = $change; Subio = $rise; Antes = $(if ($fps) { [int]$fps.Antes }); Ahora = $(if ($fps) { [int]$fps.Ahora }) }
}

function Get-GameTrendText($trend) {
    switch ($trend.Veredicto) {
        'Peor' { @(if ($null -ne $trend.Cambio -and $trend.Cambio -le -12) { "bajó de $($trend.Antes) a $($trend.Ahora) FPS" }; if ($null -ne $trend.Subio -and $trend.Subio -ge 6) { "calienta $($trend.Subio) °C más que antes" }) -join '; ' }
        'Mejor' { "subió de $($trend.Antes) a $($trend.Ahora) FPS" }
        'Igual' { 'anda como siempre' }
        default { 'faltan partidas para comparar' }
    }
}

function Get-GameHistory {
    $log = Get-GameLog; $compared = Read-Json $fpsFile @{}; $settings = Get-Settings; $asks = Test-ElevationPrompt
    @(foreach ($folder in $log.Keys) {
        $entry = $log[$folder]
        if (-not $entry -or -not $entry.Nombre) { continue }
        $sessions = @($entry.Partidas | Where-Object { $_ }); $last = @($sessions | Select-Object -Last 10)
        $fps = @($last | Where-Object { [int]$_.Fps -gt 0 }); $heat = @($last | Where-Object { [int]$_.Grados -gt 0 }); $trend = Get-GameTrend $sessions
        [pscustomobject]@{
            Nombre = [string]$entry.Nombre; Carpeta = $folder; Minutos = [int]$entry.Minutos; Partidas = $sessions.Count; Ultima = [DateTime]::Parse($entry.Ultima)
            Fps = $(if ($fps.Count) { [int]($fps | ForEach-Object { [int]$_.Fps } | Measure-Object -Average).Average }); Bajo = $(if ($fps.Count) { [int]($fps | ForEach-Object { [int]$_.Bajo } | Measure-Object -Minimum).Minimum })
            Grados = $(if ($heat.Count) { [int]($heat | ForEach-Object { [int]$_.Grados } | Measure-Object -Average).Average }); Tendencia = $trend; Texto = Get-GameTrendText $trend; Modo = Get-FpsNote ([string]$entry.Nombre) $compared $settings $asks
        }
    }) | Sort-Object Ultima -Descending
}

# Un aviso por juego cada dos semanas como mucho.
function Test-GameWarning([string]$path, [DateTime]$now = (Get-Date)) {
    $log = Read-Json $gameLogFile @{}; $entry = $log[(Get-GameFolder $path).ToLowerInvariant()]
    if (-not $entry) { return }
    $trend = Get-GameTrend @($entry.Partidas)
    if ($trend.Veredicto -ne 'Peor' -or ($entry.Avisado -and ($now - [DateTime]::Parse($entry.Avisado)).TotalDays -lt 14)) { return }
    $entry.Avisado = $now.ToString('o'); Write-Json $gameLogFile $log
    [pscustomobject]@{ Nombre = [string]$entry.Nombre; Texto = Get-GameTrendText $trend }
}

# ---------------------------------------------------------------- Cuando un juego va mal

# $m es lo medido con el juego adelante: Fps y Bajo (el 1 % más lento), Hz del monitor, Placa y Memoria en %, Grados, Fondo (procesador que usan los
# demás programas), Disco (bytes por segundo de los demás) y Usual (los FPS de siempre en ese juego).
function Get-GameHealth($m) {
    $answer = { param($state, $causes) [pscustomobject]@{ Estado = $state; Mal = $state -in 'Lento', 'Tirones', 'Peor'; Causas = @($causes) } }
    if (-not $m -or [double]$m.Fps -le 0) { return & $answer 'Sin datos' @() }
    $hz = if ([int]$m.Hz -gt 0) { [int]$m.Hz } else { 60 }
    # Un juego parejo en 30, 40, 60 o lo que da el monitor, con la placa descansada, tiene puesto un tope: no hay nada que arreglar.
    $steady = $m.Bajo -ge 0.8 * $m.Fps -and $m.Placa -lt 90
    if ($steady -and @(30, 40, 60, $hz | Where-Object { [Math]::Abs($m.Fps - $_) -le 0.03 * $_ + 0.5 }).Count) { return & $answer 'Tope' @() }
    $state = if ($m.Fps -lt 0.8 * [Math]::Min(60, $hz)) { 'Lento' } elseif ([double]$m.Usual -gt 0 -and $m.Fps -lt 0.85 * $m.Usual -and $m.Fps -lt 0.95 * $hz) { 'Peor' }
             elseif ($m.Bajo -gt 0 -and $m.Bajo -lt 0.5 * $m.Fps -and $m.Bajo -lt 42) { 'Tirones' } else { 'Bien' }
    if ($state -eq 'Bien') { return & $answer $state @() }
    $causes = @(if ($m.Memoria -ge 85) { 'memoria' }; if ($m.Fondo -ge 6) { 'fondo' }; if ($m.Disco -ge 5MB) { 'disco' }; if ($m.Video -ge 95) { 'video' }; if ($m.Grados -ge 84) { 'calor' }
                if ($m.Placa -ge 93) { 'placa' } elseif ($m.Placa -gt 0 -and $m.Placa -lt 85 -and $m.Memoria -lt 85) { 'procesador' })
    & $answer $state $causes
}

# De todo lo anotado, el valor del medio: el menú y las pantallas de carga no cuentan. $samples: una fila cada cinco segundos.
function Get-GameMeasures($samples, [int]$hz, [double]$usual) {
    $samples = @($samples | Where-Object { $_ }); $m = @{ Hz = $hz; Usual = $usual; Muestras = $samples.Count }
    foreach ($name in 'Fps', 'Bajo', 'Placa', 'Grados', 'Memoria', 'Fondo', 'Disco', 'Video') { $values = @($samples | ForEach-Object { [double]$_[$name] } | Where-Object { $_ -gt 0 }); $m[$name] = if ($values.Count) { [Math]::Round([double](Get-Middle $values), 1) } else { 0.0 } }
    return $m
}

function Get-GameUsual([string]$path) {
    $values = @((Get-GameEntry $path).Partidas | Where-Object { $_ -and [int]$_.Fps -gt 0 -and [int]$_.Minutos -ge 10 } | Select-Object -Last 10 | ForEach-Object { [double]$_.Fps })
    if ($values.Count -ge 3) { [double](Get-Middle $values) } else { 0.0 }
}

$gameCauses = @{
    memoria    = @('la memoria estaba casi llena', 'Cerrá el navegador antes de jugar, o sumalo en «Cerrar al jugar».')
    fondo      = @('otros programas usaban el procesador', '')
    disco      = @('otros programas usaban el disco', '')
    video      = @('la memoria de la placa de video estaba llena', 'Bajá la calidad de las texturas un punto, y cerrá antes de jugar lo que use la placa.')
    calor      = @('la placa de video estaba muy caliente y baja la velocidad para cuidarse', 'Limpiale el polvo o subí los ventiladores en Rendimiento.')
    placa      = @('la placa de video estaba al máximo', 'Lo que más se nota es bajar sombras y resolución, o activar DLSS, FSR o XeSS en el juego.')
    procesador = @('el procesador no llegaba a darle trabajo a la placa', 'En el juego, bajá la distancia de dibujado, las multitudes y la física.')
}

# Al cerrar el juego: mira si lo que se corrigió la vez pasada sirvió y, si anduvo mal, corrige lo que falta. $heavy: los programas que más
# procesador usaron de fondo. Los límites los pone la ventana, que es la que guarda los ajustes.
function Complete-GameTuning([string]$path, $m, $heavy = @()) {
    $log = Read-Json $gameLogFile @{}; $entry = $log[(Get-GameFolder $path).ToLowerInvariant()]
    if (-not $entry -or [double]$m.Fps -le 0) { return }
    $health = Get-GameHealth $m; $state = Get-OptimizerState
    $answer = [pscustomobject]@{ Nombre = [string]$entry.Nombre; Fps = [int]$m.Fps; Estado = $health.Estado; Mal = $health.Mal; Causas = @($health.Causas); Hechos = @(); Limitar = @(); Antes = 0; Deshechos = @() }
    $last = $entry.Mejora
    if ($last -and -not $last.Despues) {
        $last.Despues = [int]$m.Fps; $answer.Antes = [int]$last.Fps
        # Si anduvo bastante peor que antes de tocar Windows, eso vuelve atrás y no se insiste.
        if ($m.Fps -lt 0.85 * $last.Fps -and @($last.Ajustes | Where-Object { $_ }).Count) {
            $ids = @($last.Ajustes | Where-Object { $_ }); $answer.Deshechos = @(Undo-Tweaks $ids | Where-Object { $_.Ok } | ForEach-Object { $_.Nombre }); Add-TweakRejection $ids; $state = Get-OptimizerState
        }
    }
    if ($health.Mal) {
        $done = @(); $names = @()
        if (-not $entry.Exigente) { $entry.Exigente = $true; $names += 'apretar a los demás programas desde que lo abrís' }
        if (-not $answer.Deshechos.Count) {
            # Una sola vez cada uno: si después aparece como estaba, lo cambió alguien y se respeta.
            $quiet = -not (Test-ElevationPrompt)
            $missing = @(Get-GamePreparation | Where-Object { $_.Id -notin $state.Rechazados -and $_.Id -notin $state.Aplicados -and ($quiet -or -not $_.Admin) })
            if ($missing.Count) {
                $results = @(Invoke-Tweaks @($missing | ForEach-Object { $_.Id }) $null | Where-Object { $_.Ok }); $done = @($results | ForEach-Object { $_.Id }); $names += @($results | ForEach-Object { $_.Nombre })
                $state = Get-OptimizerState; $state.Aplicados = @(@($state.Aplicados) + @($missing | ForEach-Object { $_.Id }) | Select-Object -Unique); Write-Json $optimizerFile $state
            }
        }
        $limited = @((Get-Settings).Limitados | ForEach-Object { $_.Ruta })
        $answer.Limitar = @($heavy | Where-Object { $_ -and $_.Cpu -ge 3 -and $_.Ruta -notin $limited -and "limite|$($_.Proceso)" -notin $state.Rechazados -and (Test-CanLimit $_) } | Sort-Object Cpu -Descending | Select-Object -First 2 | ForEach-Object { @{ Proceso = $_.Proceso; Nombre = $_.Nombre; Ruta = $_.Ruta; Solo = $true } })
        $names += @($answer.Limitar | ForEach-Object { "limitar $($_.Nombre)" })
        $answer.Hechos = $names
        if ($names.Count) { $entry.Mejora = @{ Fecha = (Get-Date).ToString('o'); Fps = [int]$m.Fps; Hechos = $names; Ajustes = $done; Causas = @($health.Causas) } }
    }
    $entry.Salud = @{ Fecha = (Get-Date).ToString('o'); Estado = $health.Estado; Causas = @($health.Causas); Fps = [int]$m.Fps }
    $fresh = Read-Json $gameLogFile @{}; $key = (Get-GameFolder $path).ToLowerInvariant()
    if ($fresh[$key]) { $fresh[$key].Exigente = $entry.Exigente; $fresh[$key].Mejora = $entry.Mejora; $fresh[$key].Salud = $entry.Salud; Write-Json $gameLogFile $fresh }
    return $answer
}

# Lo que ya está arreglado para jugar y lo que falta, con quién lo tiene que hacer. $apply: antes, pone lo que falta en Windows y se puede sin preguntar.
# Lo que deshiciste, o lo que ya puse una vez y cambiaste, no se toca de nuevo.
# Juegos jugados hace poco que están en un disco rígido, si hay un SSD adonde llevarlos.
function Get-SlowDiskGames($log, $drives) {
    $slow = @($drives | Where-Object { $_.Tipo -eq 'Disco rígido' } | ForEach-Object { $_.Letra }); if (-not $slow.Count -or -not @($drives | Where-Object { $_.Tipo -eq 'SSD' }).Count) { return }
    @($log.Values | Where-Object { $_ -and $_.Nombre -and $_.Ruta -and ([string]$_.Ruta).Substring(0, 1) -in $slow -and [IO.File]::Exists([string]$_.Ruta) } | Sort-Object { $_.Ultima } -Descending | Select-Object -First 3 | ForEach-Object { [string]$_.Nombre })
}

function Get-GameFixes([bool]$apply = $false, $limits = $null, $drives = $null, $model = $(try { Get-ModelApp } catch { })) {
    if ($null -eq $drives) { $drives = @(try { Get-FixedDrives } catch { }) }
    $row = { param($state, $name, $text, $who) [pscustomobject]@{ Estado = $state; Nombre = [string]$name; Detalle = [string]$text; Quien = $who } }
    $state = Get-OptimizerState; $new = @()
    if ($apply) {
        $quiet = -not (Test-ElevationPrompt)
        $ids = @(Get-GamePreparation | Where-Object { $_.Id -notin $state.Rechazados -and $_.Id -notin $state.Aplicados -and ($quiet -or -not $_.Admin) } | ForEach-Object { $_.Id })
        if ($ids.Count) {
            $new = @(Invoke-Tweaks $ids $null | Where-Object { $_.Ok } | ForEach-Object { $_.Nombre })
            $state = Get-OptimizerState; $state.Aplicados = @(@($state.Aplicados) + $ids | Select-Object -Unique); Write-Json $optimizerFile $state
        }
    }
    $rows = @(
        $missing = @(Get-GamePreparation | ForEach-Object { $_.Id })
        foreach ($tweak in @(Get-Tweaks $null $gameTweaks | Where-Object { $_.Id -in $gameTweaks })) {
            if ($tweak.Estado -eq 'Bien') { & $row $(if ($tweak.Cambiado) { 'Arreglado' } else { 'Bien' }) $tweak.Nombre $(if ($tweak.FaltaReiniciar) { 'Funciona desde que reinicies la PC.' } else { $tweak.Que }) 'app' }
            elseif ($tweak.Id -in $missing) { & $row 'Falta' $tweak.Nombre $(if ($tweak.Id -in $state.Rechazados -or $tweak.Id -in $state.Aplicados) { 'Lo volviste a cambiar vos, así que no lo toco. Está en «Preparar Windows».' } else { 'Lo hago con «Preparar Windows»: necesita tu permiso.' }) 'permiso' }
        }
        foreach ($one in @((Get-Settings).Limitados | Where-Object { $_.Solo })) { & $row 'Arreglado' "$($one.Nombre) limitado" 'Trabajaba de fondo sin parar. Ahora cede el paso.' 'app' }
        foreach ($limit in @($(if ($null -ne $limits) { $limits } else { Get-HiddenLimits }) | Where-Object { $_ -and $_.Estado -eq 'Mirar' })) { & $row 'Falta' $limit.Nombre "$($limit.Que) $($limit.Arreglo)".Trim() 'vos' }
        $log = Read-Json $gameLogFile @{}
        if ($model) { & $row 'Falta' 'Programa de IA abierto' "$(Format-ModelWarning $model) Cerralo vos antes de jugar." 'vos' }
        foreach ($name in @(Get-SlowDiskGames $log $drives)) { & $row 'Falta' $name 'Está en un disco rígido y tenés un SSD: ahí carga más rápido y da menos tirones. Se lleva en Herramientas, «Mover juegos entre discos».' 'vos' }
        foreach ($entry in @($log.Values | Where-Object { $_ -and $_.Nombre -and $_.Salud } | Sort-Object { $_.Salud.Fecha } -Descending | Select-Object -First 6)) {
            $gain = if ($entry.Mejora -and [int]$entry.Mejora.Despues -gt 0) { " Pasó de $($entry.Mejora.Fps) a $($entry.Mejora.Despues) FPS desde lo que corregí." } else { '' }
            if ($entry.Salud.Estado -notin 'Lento', 'Tirones', 'Peor') { if ($entry.Mejora) { & $row 'Arreglado' $entry.Nombre "Ahora anda bien: $($entry.Salud.Fps) FPS.$gain" 'app' }; continue }
            $advice = @($entry.Salud.Causas | ForEach-Object { $gameCauses[$_][1] } | Where-Object { $_ }) -join ' '
            & $row 'Falta' $entry.Nombre "$($entry.Salud.Fps) FPS la última vez.$gain $(if ($advice) { $advice } else { 'La próxima partida aprieto más desde el principio.' })" $(if ($advice) { 'vos' } else { 'app' })
        }
    )
    [pscustomobject]@{ Filas = $rows; Nuevos = $new }
}

# Qué se le cuenta a la persona, o nada si no hay novedad. Los números son de partidas distintas: se dice, no se promete.
function Format-GameTuning($r) {
    if (-not $r) { return }
    $better = $r.Antes -gt 0 -and $r.Fps -ge 1.08 * $r.Antes
    if (-not $r.Mal) { if ($better) { return @{ Titulo = "$($r.Nombre) anda mejor"; Texto = "Pasó de $($r.Antes) a $($r.Fps) FPS desde lo que corregí en la partida anterior." } }; return }
    $lines = @()
    if ($better) { $lines += "Mejoró de $($r.Antes) a $($r.Fps) FPS, pero todavía le falta." }
    $why = @($r.Causas | ForEach-Object { $gameCauses[$_][0] }) -join ' y '
    if ($why) { $lines += "La causa: $why." }
    if ($r.Deshechos.Count) { $lines += "Lo que cambié en Windows la vez pasada no ayudó, así que lo dejé como estaba." }
    if ($r.Hechos.Count) { $lines += "Para la próxima partida corregí: $($r.Hechos -join ', ')." }
    $advice = @($r.Causas | ForEach-Object { $gameCauses[$_][1] } | Where-Object { $_ } | Select-Object -First 1)
    if ($advice) { $lines += $advice[0] }
    if (-not $lines.Count) { return }
    @{ Titulo = "$($r.Nombre) $(switch ($r.Estado) { 'Tirones' { 'dio tirones' } 'Peor' { 'anduvo peor que siempre' } default { 'anduvo lento' } }): $($r.Fps) FPS"; Texto = $lines -join ' ' }
}

# ---------------------------------------------------------------- Copia de partidas guardadas

$savesFolderName = 'NitroSweep - Partidas'
$versionName = '^\d{4}-\d{2}-\d{2} \d{2}\.\d{2}\.\d{2}$'

function Get-SaveRoots {
    $steam = try { ([string](Get-ItemProperty -LiteralPath 'HKCU:\Software\Valve\Steam' -ErrorAction Stop).SteamPath).Replace('/', '\') } catch { '' }
    @{ Documentos = [Environment]::GetFolderPath('MyDocuments'); Guardadas = "$userProfile\Saved Games"; Local = $localAppData; Baja = "$localAppData`Low"; Roaming = $roamingAppData; Steam = $steam; Ubisoft = "${env:ProgramFiles(x86)}\Ubisoft\Ubisoft Game Launcher\savegames" }
}

# «The Witcher® 3» y «the witcher 3» son el mismo juego.
function ConvertTo-GameKey([string]$name) { (ConvertTo-PlainText $name) -replace '[^\p{L}\p{N}]', '' }

# Dónde guardan los juegos. Primero los lugares que solo usan para eso; después, carpetas que se llaman igual que un juego que tenés.
# Los juegos instalados, con su número de Steam si lo tienen. También los quitados de la lista: sus partidas se siguen copiando.
function Get-SaveGames($apps) {
    $apps = @($apps | Where-Object { $_ })
    foreach ($app in $apps) { if ($app.SteamId) { [pscustomobject]@{ Nombre = [string]$app.Nombre; SteamId = [string]$app.SteamId } } }
    $known = @($apps | Where-Object { $_.SteamId } | ForEach-Object { $_.Nombre })
    foreach ($game in @(Get-GameList $apps -Todos)) { if ($game.Nombre -notin $known) { [pscustomobject]@{ Nombre = [string]$game.Nombre; SteamId = '' } } }
}

# $games: Nombre y SteamId. Una carpeta que contiene a otra ya encontrada no se suma: sería copiar todo lo demás del programa.
function Get-SavePlaces($games, $roots = (Get-SaveRoots)) {
    $found = [ordered]@{}; $titles = @{}; $steamIds = @{}
    foreach ($game in @($games | Where-Object { $_ -and $_.Nombre })) {
        $key = ConvertTo-GameKey $game.Nombre; if ($key.Length -ge 4) { $titles[$key] = [string]$game.Nombre }
        if ($game.SteamId) { $steamIds[[string]$game.SteamId] = [string]$game.Nombre }
    }
    $add = { param([string]$name, [string]$path)
        $path = $path.TrimEnd('\')
        if (-not [IO.Directory]::Exists($path) -or [CopyState]::IsLink($path)) { return }
        foreach ($other in @($found.Keys)) { if ($other -eq $path -or $other.StartsWith("$path\", [StringComparison]::OrdinalIgnoreCase) -or $path.StartsWith("$other\", [StringComparison]::OrdinalIgnoreCase)) { return } }
        $size = [FileTools]::Measure($path, 0)
        if (-not $size.Files) { return }
        $key = ConvertTo-GameKey $name; if ($titles[$key]) { $name = $titles[$key] }
        $found[$path] = [pscustomobject]@{ Nombre = $name; Ruta = $path; Bytes = [long]$size.Bytes; Archivos = [int]$size.Files }
    }
    $leaf = { param($path) [IO.Path]::GetFileName($path) }
    foreach ($folder in @(Get-ChildFolders $roots.Local)) { if ([IO.Directory]::Exists("$folder\Saved\SaveGames")) { & $add (& $leaf $folder) "$folder\Saved\SaveGames" } }
    foreach ($folder in @(Get-ChildFolders "$($roots.Documentos)\My Games") + @(Get-ChildFolders $roots.Guardadas)) { & $add (& $leaf $folder) $folder }
    & $add 'Minecraft' "$($roots.Roaming)\.minecraft\saves"
    & $add 'Rockstar Games' "$($roots.Documentos)\Rockstar Games"; & $add 'Larian Studios' "$($roots.Local)\Larian Studios"; & $add 'Ubisoft Connect' ([string]$roots.Ubisoft)
    if ($roots.Steam) {
        foreach ($user in @(Get-ChildFolders "$($roots.Steam)\userdata")) { foreach ($id in $steamIds.Keys) { & $add $steamIds[$id] "$user\$id\remote" } }
    }
    foreach ($root in $roots.Documentos, $roots.Local, $roots.Baja, $roots.Roaming) {
        foreach ($folder in @(Get-ChildFolders $root)) {
            if ($titles[(ConvertTo-GameKey (& $leaf $folder))]) { & $add (& $leaf $folder) $folder; continue }
            # «Empresa\Juego», como lo arma Unity.
            if ($root -ne $roots.Documentos -and (& $leaf $folder) -notin 'Microsoft', 'Packages', 'Temp') { foreach ($child in @(Get-ChildFolders $folder)) { if ($titles[(ConvertTo-GameKey (& $leaf $child))]) { & $add (& $leaf $child) $child } } }
        }
    }
    # Dos lugares del mismo juego van a carpetas distintas.
    $seen = @{}
    foreach ($place in $found.Values) { $seen[$place.Nombre] = 1 + [int]$seen[$place.Nombre]; if ($seen[$place.Nombre] -gt 1) { $place.Nombre = "$($place.Nombre) ($($seen[$place.Nombre]))" }; $place }
}

function Get-SavePlan {
    $saved = Read-Json $savesFile @{}
    @{ Unidad = [string]$saved.Unidad; Serie = [string]$saved.Serie; Solo = $false -ne $saved.Solo; Lugares = @($saved.Lugares | Where-Object { $_ -and $_.Ruta }); No = @($saved.No | Where-Object { $_ }); Ultima = $saved.Ultima; Error = [string]$saved.Error }
}
function Save-SavePlan($plan) { Write-Json $savesFile $plan }
function Test-SavePlan($plan = (Get-SavePlan)) { [bool]($plan.Lugares.Count -and ($plan.Serie -or $plan.Unidad)) }

# Los nombres ya elegidos no cambian: de ellos depende la carpeta de la copia. Los juegos nuevos se suman solos, salvo los que desmarcaste
# y los muy pesados: esos se eligen a mano.
function Join-SavePlaces($plan, $places) {
    $clean = { param($name) [IO.Path]::GetFileName((Get-SaveFolder $name 'C:\')) }
    $names = @($plan.Lugares | ForEach-Object { & $clean $_.Nombre }); $list = New-Object Collections.Generic.List[object]
    foreach ($place in $plan.Lugares) { $list.Add($place) }
    foreach ($place in @($places | Where-Object { $_ })) {
        if ($place.Ruta -in @($plan.Lugares | ForEach-Object { $_.Ruta }) -or $place.Ruta -in $plan.No -or $place.Bytes -gt 2GB) { continue }
        $name = $place.Nombre; $n = 2; while ((& $clean $name) -in $names) { $name = "$($place.Nombre) ($n)"; $n++ }
        $names += & $clean $name; $list.Add(@{ Nombre = $name; Ruta = $place.Ruta })
    }
    , $list.ToArray()
}

function Get-SaveFolder([string]$name, [string]$root) {
    $clean = (($name -replace '[\\/:*?"<>|\x00-\x1f]', ' ') -replace '\s+', ' ').Trim().TrimEnd('.')
    if (-not $clean) { $clean = 'Juego' }
    [IO.Path]::Combine($root, $savesFolderName, $env:COMPUTERNAME, $clean)
}

# Las copias de un juego, de la más nueva a la más vieja.
function Get-SaveVersions([string]$folder) {
    foreach ($path in @(Get-ChildFolders $folder | Where-Object { [IO.Path]::GetFileName($_) -match $versionName } | Sort-Object -Descending)) {
        [pscustomobject]@{ Ruta = $path; Fecha = [DateTime]::ParseExact([IO.Path]::GetFileName($path), 'yyyy-MM-dd HH.mm.ss', [Globalization.CultureInfo]::InvariantCulture) }
    }
}

# Una versión nueva solo si algo cambió. Quedan las últimas cinco: si una partida se arruina, la anterior sigue ahí. $protect no se saca nunca.
function Copy-SavePlace($place, $drive, [DateTime]$now = (Get-Date), [string]$protect = '') {
    $result = @{ Nombre = [string]$place.Nombre; Ruta = [string]$place.Ruta; Ok = $true; Nueva = $false; Bytes = 0L; Motivo = '' }
    if (-not [IO.Directory]::Exists($place.Ruta)) { $result.Ok = $false; $result.Motivo = 'no la encuentro'; return [pscustomobject]$result }
    $folder = Get-SaveFolder $place.Nombre $drive.Unidad; $versions = @(Get-SaveVersions $folder)
    $latest = if ($versions.Count) { $versions[0].Ruta } else { "$folder\-" }
    $state = [CopyState]::Compare($place.Ruta, $latest)
    if (-not $state.Pending -and -not $state.Unread) { return [pscustomobject]$result }
    if ($state.Bytes + 500MB -gt $drive.Libre) { $result.Ok = $false; $result.Motivo = "no hay lugar en $($drive.Unidad)"; return [pscustomobject]$result }
    # Lo que quedó a medias si se cortó la luz.
    foreach ($half in @(Get-ChildFolders $folder | Where-Object { $_ -like '*.copiando' })) { [void][FileTools]::DeleteTree($half) }
    do { $target = [IO.Path]::Combine($folder, $now.ToString('yyyy-MM-dd HH.mm.ss')); $now = $now.AddSeconds(1) } while ([IO.Directory]::Exists($target))
    $part = "$target.copiando"
    [void][IO.Directory]::CreateDirectory($part)
    Invoke-TreeCopy $place.Ruta $part
    $after = [CopyState]::Compare($place.Ruta, $part)
    if ($after.Pending -or $after.Unread) { [void][FileTools]::DeleteTree($part); $result.Ok = $false; $result.Motivo = 'algún archivo está en uso'; return [pscustomobject]$result }
    [IO.Directory]::Move($part, $target)
    $drive.Libre -= $state.Bytes; $result.Nueva = $true; $result.Bytes = [long]$state.Bytes
    $keep = if ($state.Bytes -gt 500MB) { 2 } else { 5 }
    foreach ($old in @(Get-SaveVersions $folder | Select-Object -Skip $keep | Where-Object { $_.Ruta -ne $protect })) { [void][FileTools]::DeleteTree($old.Ruta) }
    [pscustomobject]$result
}

# $games: si vienen, busca de nuevo y suma los juegos que aparecieron.
function Invoke-SaveCopy($games, $progress) {
    $plan = Get-SavePlan; $drive = Find-CopyDrive $plan
    if (-not $drive) { throw 'No encuentro el disco de la copia. Conectalo y probá de nuevo.' }
    if ($games) { $plan.Lugares = Join-SavePlaces $plan @(Get-SavePlaces $games) }
    $index = 0
    $results = @(foreach ($place in $plan.Lugares) {
        if ($progress) { $progress.Total = $plan.Lugares.Count; $progress.Hecho = $index++; $progress.Texto = "Copiando las partidas de $($place.Nombre)…" }
        Copy-SavePlace $place $drive
    })
    # Un juego desinstalado con sus guardados no es un error: su copia sigue.
    $bad = @($results | Where-Object { -not $_.Ok -and $_.Motivo -ne 'no la encuentro' })
    $plan.Unidad = $drive.Unidad; $plan.Serie = $drive.Serie; $plan.Error = if ($bad.Count) { "$($bad[0].Nombre): $($bad[0].Motivo)" } else { '' }
    if (-not $bad.Count) { $plan.Ultima = (Get-Date).ToString('o') }
    Save-SavePlan $plan
    $fresh = @($results | Where-Object { $_.Nueva })
    if ($fresh.Count) { Write-CleanupLog 'Copia de partidas' "$($fresh.Count) juegos" 0 "-> $($drive.Unidad)" }
    $results
}

# Antes de volver atrás copia lo que hay ahora: así también se puede volver de la vuelta.
function Restore-SaveCopy([string]$name, [string]$version, $progress) {
    $plan = Get-SavePlan; $drive = Find-CopyDrive $plan; $place = @($plan.Lugares | Where-Object { $_.Nombre -eq $name })[0]
    if (-not $drive -or -not $place) { throw 'No encuentro el disco de la copia. Conectalo y probá de nuevo.' }
    $folder = Get-SaveFolder $name $drive.Unidad
    if ($version -notin @(Get-SaveVersions $folder | ForEach-Object { $_.Ruta })) { throw 'Esa copia ya no está.' }
    if ([IO.Directory]::Exists($place.Ruta)) {
        $now = Copy-SavePlace $place $drive (Get-Date) $version
        if (-not $now.Ok) { throw "No pude guardar antes las partidas de ahora ($($now.Motivo)). Cerrá el juego y probá de nuevo; no cambié nada." }
    }
    if ($progress) { $progress.Texto = "Volviendo a las partidas de $name…" }
    [void][IO.Directory]::CreateDirectory($place.Ruta)
    Invoke-TreeCopy $version $place.Ruta
    $state = [CopyState]::Compare($version, $place.Ruta)
    if ($state.Pending -or $state.Unread) { throw "Quedaron $($state.Pending) archivos sin restaurar: el juego puede estar abierto. Cerralo y probá de nuevo." }
    Write-CleanupLog 'Partidas restauradas' $place.Ruta 0 "<- $version"
    [pscustomobject]@{ Nombre = $name; Archivos = $state.Files }
}

# ---------------------------------------------------------------- Mover juegos entre discos

# Los juegos con su tamaño y el disco donde están. Los de Xbox los maneja Windows y no se mueven así.
function Get-GameDrives($games, $progress, $drives = $null) {
    if ($null -eq $drives) { $drives = @(Get-FixedDrives) }
    $kinds = @{}; foreach ($drive in $drives) { $kinds["$($drive.Letra):\"] = $drive }
    $fast = @($drives | Where-Object { $_.Tipo -eq 'SSD' })
    $seen = @{}
    @(foreach ($game in @($games | Where-Object { $_ })) {
        $path = [string]$game.Ruta
        if ([IO.File]::Exists($path)) { $path = Get-GameFolder $path }
        $path = $path.TrimEnd('\')
        if ($seen[$path] -or $path -match '(?i)\\(XboxGames|WindowsApps)(\\|$)' -or -not (Test-MovableFolder $path)) { continue }
        $seen[$path] = $true
        if ($progress) { $progress.Texto = "Midiendo $($game.Nombre)…" }
        $here = $kinds[[IO.Path]::GetPathRoot($path)]; $slow = $here -and $here.Tipo -eq 'Disco rígido' -and $fast.Count
        [pscustomobject]@{ Nombre = [string]$game.Nombre; Ruta = $path; Bytes = [long][FileTools]::Measure($path, 0).Bytes; Unidad = [IO.Path]::GetPathRoot($path).TrimEnd('\'); Tipo = $(if ($here) { $here.Tipo } else { 'Disco' }); Conviene = [bool]$slow }
    }) | Sort-Object @{ Expression = 'Conviene'; Descending = $true }, @{ Expression = 'Bytes'; Descending = $true }
}

# ---------------------------------------------------------------- Prueba de velocidad

function Get-SpeedTests { @((Read-Json $speedFile @{}).Pruebas | Where-Object { $_ } | Sort-Object { [DateTime]::Parse($_.Fecha) }) }

function Measure-PcSpeed($progress, [int]$milliseconds = 6000, [int]$megabytes = 1024) {
    $say = { param($text, $done) if ($progress) { $progress.Total = 4; $progress.Hecho = $done; $progress.Texto = $text } }
    & $say 'Midiendo el procesador, un núcleo…' 0; $one = [SpeedTest]::Cpu(1, $milliseconds)
    & $say 'Midiendo el procesador, todos los núcleos…' 1; $all = [SpeedTest]::Cpu([Environment]::ProcessorCount, $milliseconds)
    & $say 'Midiendo la memoria…' 2; $memory = [SpeedTest]::Memory([int]($milliseconds / 2))
    & $say 'Midiendo el disco…' 3
    $disk = $null
    [void][IO.Directory]::CreateDirectory($dataFolder)
    if ((New-Object IO.DriveInfo([IO.Path]::GetPathRoot($dataFolder))).AvailableFreeSpace -gt ($megabytes * 1MB) + 1GB) { $disk = [SpeedTest]::Disk((Join-Path $dataFolder "velocidad-$([guid]::NewGuid().ToString('N')).tmp"), $megabytes, $milliseconds) }
    $test = @{ Fecha = (Get-Date).ToString('o'); Nucleo = [Math]::Round($one, 1); Todos = [Math]::Round($all, 1); Memoria = [Math]::Round($memory, 1); Bateria = Test-OnBattery
        Lectura = $(if ($disk) { [int]$disk.Read } else { 0 }); Escritura = $(if ($disk) { [int]$disk.Write } else { 0 }); Sueltas = $(if ($disk) { [int]$disk.Random } else { 0 }) }
    Write-Json $speedFile @{ Pruebas = @(@(Get-SpeedTests) + $test | Select-Object -Last 30) }
    $test
}

$speedParts = @(@('Nucleo', 'Procesador, un núcleo', 5), @('Todos', 'Procesador, todos los núcleos', 5), @('Memoria', 'Memoria', 8), @('Lectura', 'Disco, lectura', 15), @('Escritura', 'Disco, escritura', 15), @('Sueltas', 'Disco, archivos chicos', 15))

function Format-Speed([string]$part, $value) {
    if (-not $value) { return '—' }
    switch ($part) { 'Memoria' { '{0:0.0} GB/s' -f $value } { $_ -in 'Lectura', 'Escritura' } { '{0:N0} MB/s' -f $value } 'Sueltas' { "$('{0:N0}' -f $value) $([Idioma]::T('por segundo'))" } default { "$('{0:N0}' -f $value) $([Idioma]::T('puntos'))" } }
}

# La última contra una de antes: la más nueva de las que hiciste antes de cambiar algo con la app; si no hay, la primera.
# Las diferencias chicas son normales de una vez a otra y no se cuentan como mejora.
function Get-SpeedReport($tests = @(Get-SpeedTests), $changes = @(Get-DatedChanges)) {
    $tests = @($tests | Where-Object { $_ })
    if (-not $tests.Count) { return }
    $last = $tests[-1]; $when = [DateTime]::Parse($last.Fecha); $before = $null; $changed = $false
    $dates = @($changes | Where-Object { $_ -and $_.Fecha -lt $when } | Sort-Object Fecha)
    if ($dates.Count) { $before = @($tests | Where-Object { [DateTime]::Parse($_.Fecha) -lt $dates[-1].Fecha })[-1]; $changed = [bool]$before }
    if (-not $before -and $tests.Count -gt 1) { $before = $tests[0] }
    $rows = @(foreach ($part in $speedParts) {
        $now = [double]$last[$part[0]]; $old = if ($before) { [double]$before[$part[0]] } else { 0 }
        $change = if ($now -and $old) { [int][Math]::Round(100 * ($now - $old) / $old) }
        [pscustomobject]@{ Id = $part[0]; Nombre = $part[1]; Ahora = $now; Antes = $old; Cambio = $change; Veredicto = $(if ($null -eq $change) { '' } elseif ($change -ge $part[2]) { 'Mejor' } elseif ($change -le -$part[2]) { 'Peor' } else { 'Igual' }) }
    })
    [pscustomobject]@{ Fecha = $when; Antes = $(if ($before) { [DateTime]::Parse($before.Fecha) }); Cambios = $changed; Filas = $rows; Bateria = [bool]$last.Bateria -or ($before -and [bool]$before.Bateria); Cantidad = $tests.Count }
}

# ---------------------------------------------------------------- Modo trabajo

$toastKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\PushNotifications'

# Los programas con ventana, para elegir con cuáles vas a trabajar.
function Get-WorkChoices {
    $found = @{}
    foreach ($process in [Diagnostics.Process]::GetProcesses()) {
        try {
            if ($process.Id -eq $PID -or $process.MainWindowHandle -eq [IntPtr]::Zero) { continue }
            $path = [GameBooster]::PathOf($process.Id)
            if ($path -notmatch '^[A-Za-z]:\\' -or $path.StartsWith($windowsPrefix, [StringComparison]::OrdinalIgnoreCase) -or $process.ProcessName -match "(?i)$windowsHelpers") { continue }
            if (-not $found[$path]) { $found[$path] = [pscustomobject]@{ Proceso = $process.ProcessName; Nombre = Get-FileTitle $path $process.ProcessName; Ruta = $path; Bytes = 0L } }
            $found[$path].Bytes += $process.PrivateMemorySize64
        } catch { } finally { $process.Dispose() }
    }
    $found.Values | Sort-Object Bytes -Descending
}

# Frena todo menos lo elegido y lo que está en su misma carpeta (sus ayudantes). Como en el modo juego, no cierra nada.
function Start-WorkMode([string[]]$paths, [double]$hours, [bool]$silence) {
    if ([IO.File]::Exists($workFile)) { [void](Stop-WorkMode) }
    $active = (Get-TweakValue @{ Tipo = 'Plan' }).Dato; $high = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
    $state = @{ Desde = (Get-Date).ToString('o'); Hasta = $(if ($hours -gt 0) { (Get-Date).AddHours($hours).ToString('o') } else { '' }); Dejar = @($paths | ForEach-Object { [IO.Path]::GetDirectoryName($_).TrimEnd('\') + '\' } | Select-Object -Unique)
        Nombres = @($paths | ForEach-Object { Get-FileTitle $_ ([IO.Path]::GetFileNameWithoutExtension($_)) } | Select-Object -Unique); Plan = $active; PlanPuesto = ''; Avisos = ''; Procesos = @() }
    if ($active -in '381b4222-f694-41f0-9685-ff5bb260df2e', 'a1841308-3541-4fab-bc81-f71556f20b4a' -and (Get-PcProfile).Planes[$high] -and -not (Test-OnBattery)) { $state.PlanPuesto = $high }
    if ($silence) { $old = (Get-ItemProperty -LiteralPath $toastKey -ErrorAction SilentlyContinue).ToastEnabled; if ($old -ne 0) { $state.Avisos = if ($null -eq $old) { 'sin valor' } else { [string]$old } } }
    # Se anota antes de cambiar: si la app se corta, al abrirla de nuevo lo deja como estaba.
    Write-Json $workFile $state
    if ($state.PlanPuesto) { try { Set-TweakValue @{ Tipo = 'Plan'; Dato = $high } '' } catch { $state.PlanPuesto = '' } }
    if ($state.Avisos) { if (-not (Test-Path -LiteralPath $toastKey)) { [void](New-Item -Path $toastKey -Force) }; [void](New-ItemProperty -LiteralPath $toastKey -Name ToastEnabled -Value 0 -PropertyType DWord -Force) }
    Write-Json $workFile $state
    Update-WorkMode
}

# Cada tanto, por los programas que se abren después.
function Update-WorkMode {
    $state = Read-Json $workFile $null
    if (-not $state) { return }
    $list = New-Object Collections.Generic.List[object]; $done = @{}; $session = [Diagnostics.Process]::GetCurrentProcess().SessionId
    foreach ($entry in @($state.Procesos | Where-Object { $_ })) { $list.Add($entry); $done["$($entry.Id)|$($entry.Inicio)"] = $true }
    foreach ($process in [Diagnostics.Process]::GetProcesses()) {
        try {
            if ($process.SessionId -ne $session -or $process.Id -eq $PID) { continue }
            $path = [GameBooster]::PathOf($process.Id)
            if (-not (Test-CanQuiet $process.ProcessName $path '?:\') -or @($state.Dejar | Where-Object { $path.StartsWith($_, [StringComparison]::OrdinalIgnoreCase) }).Count) { continue }
            $born = [string][GameBooster]::BornAt($process.Id)
            if ($done["$($process.Id)|$born"]) { continue }
            $before = [GameBooster]::Quiet($process.Id)
            if ($before) { $list.Add(@{ Id = $process.Id; Inicio = $born; Prioridad = [string]$before }) }
        } catch { } finally { $process.Dispose() }
    }
    $state.Procesos = $list.ToArray(); Write-Json $workFile $state
    Get-WorkSummary $state
}

function Get-WorkSummary($state) { [pscustomobject]@{ Nombres = @($state.Nombres | Where-Object { $_ }); Desde = [DateTime]::Parse($state.Desde); Hasta = $(if ($state.Hasta) { [DateTime]::Parse($state.Hasta) }); Frenados = @($state.Procesos | Where-Object { $_ }).Count; Avisos = [bool]$state.Avisos; Plan = [bool]$state.PlanPuesto } }

function Stop-WorkMode {
    $state = Read-Json $workFile $null
    if (-not $state) { return }
    foreach ($entry in @($state.Procesos | Where-Object { $_ })) {
        try { if ([string][GameBooster]::BornAt([int]$entry.Id) -eq [string]$entry.Inicio) { [GameBooster]::Restore([int]$entry.Id, [uint32]$entry.Prioridad) } } catch { }
    }
    [void][GameBooster]::HealAll()
    if ($state.PlanPuesto -and (Get-TweakValue @{ Tipo = 'Plan' }).Dato -eq $state.PlanPuesto) { try { Set-TweakValue @{ Tipo = 'Plan'; Dato = $state.Plan } '' } catch { } }
    # Si los volviste a prender vos, no se tocan.
    if ($state.Avisos -and (Get-ItemProperty -LiteralPath $toastKey -ErrorAction SilentlyContinue).ToastEnabled -eq 0) {
        if ($state.Avisos -eq 'sin valor') { Remove-ItemProperty -LiteralPath $toastKey -Name ToastEnabled -ErrorAction SilentlyContinue } else { [void](New-ItemProperty -LiteralPath $toastKey -Name ToastEnabled -Value ([int]$state.Avisos) -PropertyType DWord -Force) }
    }
    [IO.File]::Delete($workFile)
    [pscustomobject]@{ Minutos = [int]((Get-Date) - [DateTime]::Parse($state.Desde)).TotalMinutes }
}

# ---------------------------------------------------------------- Límite por programa

# Lo que está abierto y se puede limitar, del que más procesador lleva usado al que menos.
function Get-LimitChoices {
    $found = @{}; $limited = @((Get-Settings).Limitados | ForEach-Object { $_.Ruta })
    foreach ($process in [Diagnostics.Process]::GetProcesses()) {
        try {
            $path = [GameBooster]::PathOf($process.Id)
            if ($process.Id -eq $PID -or $path.StartsWith($windowsPrefix, [StringComparison]::OrdinalIgnoreCase) -or -not (Test-CanQuiet $process.ProcessName $path '?:\')) { continue }
            if (-not $found[$path]) { $found[$path] = [pscustomobject]@{ Proceso = $process.ProcessName; Nombre = Get-FileTitle $path $process.ProcessName; Ruta = $path; Bytes = 0L; Segundos = 0.0; Limitado = $path -in $limited } }
            $found[$path].Bytes += $process.PrivateMemorySize64; $found[$path].Segundos += [GameBooster]::Spent($process.Id)
        } catch { } finally { $process.Dispose() }
    }
    foreach ($item in @((Get-Settings).Limitados)) { if (-not $found[$item.Ruta]) { $found[$item.Ruta] = [pscustomobject]@{ Proceso = $item.Proceso; Nombre = $item.Nombre; Ruta = $item.Ruta; Bytes = 0L; Segundos = 0.0; Limitado = $true } } }
    $found.Values | Sort-Object @{ Expression = 'Limitado'; Descending = $true }, @{ Expression = 'Segundos'; Descending = $true } | Select-Object -First 40
}

# $held recuerda lo que ya se frenó: sirve para no hacerlo dos veces y para devolverlo si sacás el límite. $skip: el juego abierto.
function Sync-ProgramLimits($programs, [hashtable]$held, [int]$skip = 0) {
    $programs = @($programs | Where-Object { $_ -and $_.Ruta }); $alive = @{}
    foreach ($program in $programs) {
        foreach ($process in [Diagnostics.Process]::GetProcessesByName([string]$program.Proceso)) {
            try {
                if ($process.Id -eq $skip -or $process.Id -eq $PID -or [GameBooster]::PathOf($process.Id) -ne $program.Ruta) { continue }
                $key = "$($process.Id)|$([GameBooster]::BornAt($process.Id))"; $alive[$key] = $true
                # Si otro modo lo soltó (terminó el juego o el modo trabajo) o el programa se subió solo, se vuelve a bajar.
                if ($held.ContainsKey($key) -and [string]$process.PriorityClass -in 'Normal', 'AboveNormal') { [GameBooster]::Restore($process.Id, 0); $held.Remove($key) }
                if (-not $held.ContainsKey($key)) { $before = [GameBooster]::Quiet($process.Id); if ($before) { $held[$key] = $before } }
            } catch { } finally { $process.Dispose() }
        }
    }
    foreach ($key in @($held.Keys)) {
        if ($alive[$key]) { continue }
        $id, $born = $key -split '\|'
        if ([string][GameBooster]::BornAt([int]$id) -eq $born) { [GameBooster]::Restore([int]$id, [uint32]$held[$key]) }
        $held.Remove($key)
    }
}

# ---------------------------------------------------------------- Permisos de cámara, micrófono y ubicación

$consentPath = 'Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore'
$consentNames = [ordered]@{ webcam = 'Cámara'; microphone = 'Micrófono'; location = 'Ubicación' }

# Windows anota cuándo empezó y terminó cada uso. A los programas de escritorio no les puede quitar el permiso de a uno: van todos juntos.
# $apps: las de la Tienda, para mostrar su nombre.
function Get-PermissionUse($apps = @()) {
    $names = @{}; foreach ($program in @($apps | Where-Object { $_ -and $_.Paquete })) { $names[[string]$program.Paquete] = [string]$program.Nombre }
    $read = { param($key, $kind, $id, $name, $path, $desktop, $allowed)
        $start = [long]$key.GetValue('LastUsedTimeStart', 0L); $stop = [long]$key.GetValue('LastUsedTimeStop', 0L)
        [pscustomobject]@{ Permiso = $kind; Id = $id; Nombre = $name; Ruta = $path; Escritorio = $desktop; Permitido = $allowed; Ultima = $(if ($start -gt 0) { [DateTime]::FromFileTimeUtc([Math]::Max($start, $stop)).ToLocalTime() }); Ahora = $start -gt 0 -and $stop -eq 0 } }
    foreach ($kind in $consentNames.Keys) {
        $root = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey("$consentPath\$kind")
        if (-not $root) { continue }
        try {
            foreach ($id in $root.GetSubKeyNames()) {
                $key = $root.OpenSubKey($id)
                if (-not $key) { continue }
                try {
                    if ($id -ne 'NonPackaged') {
                        $name = if ($names[$id]) { $names[$id] } else { ($id -replace '_[^_]+$', '' -split '\.')[-1] -creplace '(?<=[a-z])(?=[A-Z])', ' ' }
                        & $read $key $kind $id $name '' $false ([string]$key.GetValue('Value') -ne 'Deny')
                        continue
                    }
                    $open = [string]$key.GetValue('Value') -ne 'Deny'
                    foreach ($child in $key.GetSubKeyNames()) {
                        $program = $key.OpenSubKey($child)
                        if ($program) { try { $path = $child.Replace('#', '\'); & $read $program $kind 'NonPackaged' (Get-FileTitle $path ([IO.Path]::GetFileNameWithoutExtension($path))) $path $true $open } finally { $program.Dispose() } }
                    }
                } finally { $key.Dispose() }
            }
        } finally { $root.Dispose() }
    }
}

# Solo cambia permisos que Windows ya tiene anotados, y es lo mismo que hace su propia pantalla de Privacidad.
function Set-PermissionUse([string]$kind, [string]$id, [bool]$allow) {
    if (-not $consentNames.Contains($kind) -or -not $id -or $id -match '[\\/]') { throw 'No conozco ese permiso.' }
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey("$consentPath\$kind\$id", $true)
    if (-not $key) { throw 'Ese programa ya no está en la lista de Windows.' }
    try { $key.SetValue('Value', $(if ($allow) { 'Allow' } else { 'Deny' })) } finally { $key.Dispose() }
}

# ---------------------------------------------------------------- Controladores viejos

# De más de cuatro años, solo de las piezas donde uno nuevo suele cambiar algo. Los de Microsoft llevan fechas viejas a propósito.
function Get-OldDrivers($drivers = $null, [string]$maker = '', [DateTime]$now = (Get-Date)) {
    if ($null -eq $drivers) {
        $drivers = @(Get-CimInstance Win32_PnPSignedDriver -Property DeviceName, DeviceID, DeviceClass, DriverDate, DriverVersion, DriverProviderName -ErrorAction Stop)
        try { $maker = [string](Get-CimInstance Win32_ComputerSystem -ErrorAction Stop).Manufacturer } catch { }
    }
    $parts = @{ NET = 'Red'; MEDIA = 'Sonido'; BLUETOOTH = 'Bluetooth'; DISPLAY = 'Video'; CAMERA = 'Cámara' }; $seen = @{}
    @(foreach ($driver in $drivers) {
        $part = $parts[[string]$driver.DeviceClass]
        if (-not $part -or -not $driver.DriverDate -or [string]$driver.DriverProviderName -match 'Microsoft' -or [string]$driver.DeviceID -match '^(ROOT|SWD)\\' -or $seen[[string]$driver.DeviceName]) { continue }
        $years = ($now - [DateTime]$driver.DriverDate).TotalDays / 365.25
        if ($years -lt 4 -or $years -gt 25) { continue }
        $seen[[string]$driver.DeviceName] = $true; $page = Get-DriverPage ([string]$driver.DeviceID) $maker
        [pscustomobject]@{ Nombre = [string]$driver.DeviceName; Id = [string]$driver.DeviceID; Codigo = 0; Virtual = $false; Marca = [string]$page.Marca; Pagina = [string]$page.Pagina; Anios = [int][Math]::Floor($years)
            Motivo = "$([Idioma]::T($part)): su controlador es del $(([DateTime]$driver.DriverDate).Year), versión $($driver.DriverVersion). Si anda bien, no hace falta cambiarlo." }
    }) | Sort-Object Anios -Descending
}

# ---------------------------------------------------------------- Borrado seguro

# Por qué no se puede borrar esto; vacío si se puede. Las carpetas propias de Windows y las tuyas enteras quedan afuera.
function Get-EraseBlock([string]$path) {
    if ([IO.File]::Exists($path)) { if (-not (Test-SafePath $path) -or $path.StartsWith($dataFolder.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) { 'es de Windows o está detrás de un enlace' }; return }
    if (-not [IO.Directory]::Exists($path)) { return 'ya no está' }
    if (-not (Test-MovableFolder $path)) { return 'es una carpeta de Windows o una de las tuyas entera: elegí una de adentro' }
    foreach ($root in $env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData) { if ($root -and ("$($path.TrimEnd('\'))\").StartsWith("$root\", [StringComparison]::OrdinalIgnoreCase)) { return 'es de un programa: desinstalalo desde Aplicaciones' } }
}

# La carpeta y las de adentro, sin entrar en enlaces: del otro lado hay cosas que nadie pidió borrar.
function Get-EraseFolders([string]$path) {
    $folders = New-Object Collections.Generic.Stack[string]; $folders.Push($path)
    while ($folders.Count) {
        $folder = $folders.Pop(); $folder
        try { foreach ($child in [IO.Directory]::GetDirectories($folder)) { if (-not (Test-Junction $child)) { $folders.Push($child) } } } catch { }
    }
}
function Get-EraseFiles([string[]]$paths) {
    foreach ($path in $paths) { if ([IO.File]::Exists($path)) { $path } else { foreach ($folder in @(Get-EraseFolders $path)) { try { [IO.Directory]::GetFiles($folder) } catch { } } } }
}

function Invoke-SecureErase([string[]]$paths, $progress) {
    $done = 0; $bytes = 0L; $failed = @()
    $allowed = @(foreach ($path in $paths) { $block = Get-EraseBlock $path; if ($block) { $failed += [pscustomobject]@{ Ruta = $path; Motivo = $block } } else { $path } })
    $files = @(Get-EraseFiles $allowed)
    foreach ($file in $files) {
        if ($progress) { $progress.Total = $files.Count; $progress.Hecho = $done + $failed.Count; $progress.Texto = "Borrando $([IO.Path]::GetFileName($file))…" }
        $size = try { (New-Object IO.FileInfo($file)).Length } catch { 0L }
        $reason = [SecureErase]::Erase($file)
        if ($reason) { $failed += [pscustomobject]@{ Ruta = $file; Motivo = [Idioma]::T($reason) } } else { $done++; $bytes += $size }
    }
    # Las carpetas se quitan solo si quedaron vacías: lo que no se pudo borrar sigue en su lugar.
    foreach ($path in $allowed) {
        if (-not [IO.Directory]::Exists($path)) { continue }
        foreach ($folder in @(Get-EraseFolders $path | Sort-Object Length -Descending)) { try { [IO.Directory]::Delete($folder, $false) } catch { } }
    }
    # En el registro no queda qué era: solo cuántos.
    if ($done) { Write-CleanupLog 'Borrado seguro' (Get-FilesText $done) $bytes '' }
    [pscustomobject]@{ Borrados = $done; Bytes = $bytes; Fallidos = $failed }
}

# En un SSD (o si no se sabe qué disco es) escribir encima no asegura que se pise el mismo lugar.
function Test-SureErase([string[]]$paths, $drives = $null) {
    if ($null -eq $drives) { $drives = @(Get-FixedDrives) }
    -not @($paths | Where-Object { $letter = $_.Substring(0, 1); -not @($drives | Where-Object { $_.Letra -eq $letter -and $_.Tipo -eq 'Disco rígido' }).Count }).Count
}

# ---------------------------------------------------------------- Ordenar una carpeta

$tidyKinds = [ordered]@{
    'Imágenes' = 'jpg|jpeg|png|gif|webp|bmp|heic|avif|tif|tiff|svg|psd|raw|cr2|nef|arw|dng'
    'Videos' = 'mp4|mov|mkv|avi|webm|m4v|wmv|mpg|mpeg|3gp|mts'
    'Música' = 'mp3|wav|flac|ogg|m4a|aac|wma|opus|mid'
    'Documentos' = 'pdf|doc|docx|odt|rtf|txt|md|xls|xlsx|ods|csv|ppt|pptx|odp|epub|mobi'
    'Instaladores' = 'exe|msi|msix|msixbundle|appx|appxbundle|iso|img'
    'Comprimidos' = 'zip|rar|7z|tar|gz|bz2|xz'
}
function Get-TidyKind([string]$name) {
    $extension = [IO.Path]::GetExtension($name).TrimStart('.').ToLowerInvariant()
    foreach ($kind in $tidyKinds.Keys) { if ($extension -and $extension -in ($tidyKinds[$kind] -split '\|')) { return $kind } }
    'Otros'
}

# Qué iría adónde, sin mover nada. Quedan en su lugar los accesos directos, lo oculto, lo que se está bajando y lo de la última hora.
function Get-TidyPlan([string]$folder, [bool]$byMonth, [DateTime]$now = (Get-Date)) {
    if (-not (Test-SafePath $folder)) { throw 'Esa carpeta no se puede ordenar.' }
    foreach ($file in (New-Object IO.DirectoryInfo($folder)).GetFiles()) {
        if ($file.Extension -match '^\.(lnk|url|ini|crdownload|part|partial|tmp|download|opdownload)$' -or ($file.Attributes -band [IO.FileAttributes]'Hidden, System')) { continue }
        $written = if ($file.CreationTime -gt $file.LastWriteTime) { $file.CreationTime } else { $file.LastWriteTime }
        if (($now - $written).TotalHours -lt 1) { continue }
        # El nombre de la carpeta va en el idioma de la app.
        $kind = [Idioma]::T((Get-TidyKind $file.Name)); $place = if ($byMonth) { "$kind\$($file.LastWriteTime.ToString('yyyy-MM'))" } else { $kind }
        [pscustomobject]@{ Nombre = $file.Name; Desde = $file.FullName; Lugar = $place; Hasta = "$($folder.TrimEnd('\'))\$place\$($file.Name)"; Bytes = $file.Length; Fecha = $file.LastWriteTime }
    }
}

function Get-FreeName([string]$path) {
    $base = [IO.Path]::Combine([IO.Path]::GetDirectoryName($path), [IO.Path]::GetFileNameWithoutExtension($path)); $extension = [IO.Path]::GetExtension($path); $n = 2; $free = $path
    while ([IO.File]::Exists($free) -or [IO.Directory]::Exists($free)) { $free = "$base ($n)$extension"; $n++ }
    $free
}

function Invoke-Tidy([string]$folder, $moves, $progress) {
    $done = New-Object Collections.Generic.List[object]; $failed = 0; $record = @{ Id = [guid]::NewGuid().ToString('N'); Fecha = (Get-Date).ToString('o'); Carpeta = $folder; Archivos = @() }
    $history = @((Read-Json $tidyFile @{}).Ordenes | Where-Object { $_ } | Select-Object -Last 9); $total = @($moves).Count
    $save = { $record.Archivos = $done.ToArray(); Write-Json $tidyFile @{ Ordenes = @($history) + $record } }
    try {
        foreach ($move in $moves) {
            if ($progress) { $progress.Total = $total; $progress.Hecho = $done.Count + $failed; $progress.Texto = "Ordenando $($move.Nombre)…" }
            try {
                [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($move.Hasta)); $target = Get-FreeName $move.Hasta
                [IO.File]::Move($move.Desde, $target); $done.Add(@{ Desde = $move.Desde; Hasta = $target })
            } catch { $failed++ }
            # Si la app se corta en el medio, lo ya movido igual se puede deshacer.
            if ($done.Count % 25 -eq 1) { & $save }
        }
    } finally { if ($done.Count) { & $save } }
    [pscustomobject]@{ Movidos = $done.Count; Fallidos = $failed }
}

function Get-TidyHistory { @((Read-Json $tidyFile @{}).Ordenes | Where-Object { $_ -and @($_.Archivos).Count } | Sort-Object { [DateTime]::Parse($_.Fecha) } -Descending) }

# Cada archivo vuelve a su lugar. Lo que borraste o moviste después no se busca; si en su lugar hay otro con ese nombre, no se pisa.
function Undo-Tidy([string]$id, $progress) {
    $all = @((Read-Json $tidyFile @{}).Ordenes | Where-Object { $_ }); $record = @($all | Where-Object { $_.Id -eq $id })[0]
    if (-not $record) { throw 'No encuentro ese orden en la lista.' }
    $back = 0; $gone = 0; $left = New-Object Collections.Generic.List[object]; $folders = @{}
    foreach ($file in @($record.Archivos)) {
        if (-not [IO.File]::Exists($file.Hasta)) { $gone++; continue }
        try { [IO.File]::Move($file.Hasta, (Get-FreeName $file.Desde)); $back++; $folders[[IO.Path]::GetDirectoryName($file.Hasta)] = $true } catch { $left.Add($file) }
    }
    # Las carpetas que quedaron vacías se van; si tienen algo, Windows no deja.
    foreach ($folder in @($folders.Keys)) { for ($path = $folder; $path.Length -gt $record.Carpeta.TrimEnd('\').Length; $path = [IO.Path]::GetDirectoryName($path)) { try { [IO.Directory]::Delete($path, $false) } catch { break } } }
    $record.Archivos = $left.ToArray()
    Write-Json $tidyFile @{ Ordenes = @($all | Where-Object { @($_.Archivos).Count }) }
    [pscustomobject]@{ Vueltos = $back; Faltan = $gone; Fallidos = $left.Count }
}

# ---------------------------------------------------------------- Tareas programadas

$taskNames = [ordered]@{ Limpiar = 'Limpiar'; Analizar = 'Revisar la PC'; Partidas = 'Copiar las partidas'; Suspender = 'Suspender la PC'; Apagar = 'Apagar la PC' }

# La última vez que tocaba, contando desde hace una semana. Dias: 0 es domingo, como en Windows. Con Dia es una sola vez.
function Get-TaskMoments($task, [DateTime]$from, [int]$days) {
    if ([string]$task.Hora -notmatch '^([01]?\d|2[0-3]):([0-5]\d)$') { return }
    $time = New-TimeSpan -Hours ([int]$Matches[1]) -Minutes ([int]$Matches[2])
    for ($i = 0; $i -le $days; $i++) {
        $day = $from.Date.AddDays($i)
        if ($task.Dia) { if ($day.ToString('yyyy-MM-dd') -ne [string]$task.Dia) { continue } } elseif ([int]$day.DayOfWeek -notin @($task.Dias | ForEach-Object { [int]$_ })) { continue }
        $day + $time
    }
}

# Limpiar o revisar se hacen aunque la PC se haya prendido más tarde; apagarla no: a las tres horas ya la estás usando de nuevo.
function Test-TaskDue($task, [DateTime]$now = (Get-Date)) {
    $grace = if ($task.Que -in 'Apagar', 'Suspender') { 5 } else { 360 }
    $since = [DateTime]::Parse($(if ($task.Ultima) { $task.Ultima } else { $task.Creada }))
    [bool]@(Get-TaskMoments $task $now.AddDays(-1) 1 | Where-Object { $_ -le $now -and $_ -gt $since -and ($now - $_).TotalMinutes -le $grace }).Count
}

function Get-TaskNext($task, [DateTime]$now = (Get-Date)) { @(Get-TaskMoments $task $now 400 | Where-Object { $_ -gt $now })[0] }

function Format-TaskDays($task) {
    if ($task.Dia) { return [DateTime]::ParseExact([string]$task.Dia, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture).ToString('d/M/yyyy') }
    $days = @($task.Dias | ForEach-Object { [int]$_ })
    if ($days.Count -eq 7) { return 'Todos los días' }
    if ($days.Count -eq 5 -and 0 -notin $days -and 6 -notin $days) { return 'De lunes a viernes' }
    @($days | ForEach-Object { [Idioma]::T(('Domingo', 'Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes', 'Sábado')[$_]) }) -join ', '
}

function Add-ProgramTask([string]$what, [string]$time, [int[]]$days, [string]$date) {
    $settings = Get-Settings
    $settings.Tareas = @(@($settings.Tareas) + @{ Id = [guid]::NewGuid().ToString('N'); Que = $what; Hora = $time; Dias = @($days); Dia = $date; Creada = (Get-Date).ToString('o'); Ultima = $null } | Where-Object { $_ })
    Save-Settings $settings
}
function Remove-ProgramTask([string]$id) { $settings = Get-Settings; $settings.Tareas = @($settings.Tareas | Where-Object { $_.Id -ne $id }); Save-Settings $settings }

# Se anota antes de hacerla: si es apagar la PC, después no hay momento. Las de una sola vez se van de la lista cuando pasan.
function Get-DueTasks([DateTime]$now = (Get-Date)) {
    $settings = Get-Settings; $tasks = @($settings.Tareas | Where-Object { $_ })
    if (-not $tasks.Count) { return }
    $due = @($tasks | Where-Object { Test-TaskDue $_ $now })
    foreach ($task in $due) { $task.Ultima = $now.ToString('o') }
    $keep = @($tasks | Where-Object { -not $_.Dia -or (Get-TaskNext $_ $now) })
    if ($due.Count -or $keep.Count -ne $tasks.Count) { $settings.Tareas = $keep; Save-Settings $settings }
    $due
}

# ---------------------------------------------------------------- Informe mensual

function Get-MonthData {
    $part = { param([scriptblock]$work) try { & $work } catch { } }
    @{ Fecha = Get-Date; Liberado = @(& $part { Get-MonthlyFreed 6 }); Arranque = & $part { Get-StartupReport }; Calor = & $part { Get-HeatReport }; Discos = @(& $part { Get-DiskHealth }); Juegos = @(& $part { Get-GameHistory }); Velocidad = & $part { Get-SpeedReport }
        Unidades = @(& $part { [IO.DriveInfo]::GetDrives() | Where-Object { $_.IsReady -and $_.DriveType -eq 'Fixed' } | ForEach-Object { [pscustomobject]@{ Nombre = $_.Name.TrimEnd('\'); Libre = $_.AvailableFreeSpace; Total = $_.TotalSize } } }) }
}

# Una página sola, sin nada de afuera: se abre en cualquier navegador y se puede imprimir o guardar como PDF.
function ConvertTo-MonthPage($data) {
    $safe = { param($text) [Security.SecurityElement]::Escape([Idioma]::T([string]$text)) }
    $table = { param([string[]]$head, $rows) "<table><tr>$(@($head | ForEach-Object { "<th>$(& $safe $_)</th>" }) -join '')</tr>$(@($rows | ForEach-Object { "<tr>$(@($_ | ForEach-Object { "<td>$(& $safe $_)</td>" }) -join '')</tr>" }) -join '')</table>" }
    $parts = New-Object Collections.Generic.List[string]; $culture = Get-Culture
    $section = { param([string]$title, [string]$body) $parts.Add("<section><h2>$(& $safe $title)</h2>$body</section>") }
    $months = @($data.Liberado | Where-Object { $_ })
    if ($months.Count) {
        $top = [Math]::Max(1.0, [double]($months | Measure-Object Bytes -Maximum).Maximum)
        & $section 'Espacio liberado' ((@($months | ForEach-Object { "<div class=bar><span>$(& $safe $_.Mes.ToString('MMMM yyyy', $culture))</span><i style=`"width:$([int](55 * $_.Bytes / $top))%`"></i><b>$(& $safe (Format-Size $_.Bytes))</b></div>" }) -join ''))
    }
    if (@($data.Unidades).Count) { & $section 'Espacio libre' (& $table @('Unidad', 'Libre', 'Total') @($data.Unidades | ForEach-Object { , @($_.Nombre, (Format-Size $_.Libre), (Format-Size $_.Total)) })) }
    if ($data.Arranque) {
        $text = "El último arranque medido fue el $($data.Arranque.Fecha.ToString('d/M/yyyy')): la PC quedó tranquila en $($data.Arranque.Segundos) segundos."
        if ($null -ne $data.Arranque.Antes) { $text += " Los primeros que medí tardaban $($data.Arranque.Antes) s y los últimos, $($data.Arranque.Ahora) s." }
        & $section 'Arranque' "<p>$(& $safe $text)</p>"
    }
    if ($data.Calor) { & $section 'Temperatura al jugar' (& $table @('Mes', 'Lo habitual', 'Lo más alto') @($data.Calor.Meses | Select-Object -First 6 | ForEach-Object { , @($_.Mes.ToString('MMMM yyyy', $culture), "$($_.Grados) °C", "$($_.Max) °C") })) }
    if (@($data.Discos).Count) { & $section 'Salud de los discos' (& $table @('Disco', 'Tipo', 'Estado', 'Desgaste') @($data.Discos | ForEach-Object { , @($_.Nombre, $_.Tipo, $_.Estado, $(if ($null -ne $_.Desgaste) { "$($_.Desgaste) %" } else { '—' })) })) }
    $games = @($data.Juegos | Where-Object { $_ -and $_.Minutos -ge 30 } | Select-Object -First 10)
    if ($games.Count) { & $section 'Juegos' (& $table @('Juego', 'Jugado', 'FPS', 'Cómo anda') @($games | ForEach-Object { , @($_.Nombre, ('{0:0.#} h' -f ($_.Minutos / 60)), $(if ($_.Fps) { [string]$_.Fps } else { '—' }), $_.Texto) })) }
    if ($data.Velocidad) { & $section 'Prueba de velocidad' (& $table @('Qué', 'Antes', 'Ahora') @($data.Velocidad.Filas | ForEach-Object { , @($_.Nombre, (Format-Speed $_.Id $_.Antes), (Format-Speed $_.Id $_.Ahora)) })) }
    $title = & $safe "Informe de la PC: $($data.Fecha.ToString('MMMM yyyy', $culture))"
    @"
<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>$title</title><style>
body{font:15px/1.5 "Segoe UI",sans-serif;max-width:760px;margin:32px auto;padding:0 20px;color:#1c2430}h1{font-size:26px;margin:0}h2{font-size:17px;margin:0 0 10px}
.when{color:#667;margin:2px 0 22px}section{border:1px solid #dde2ea;border-radius:12px;padding:16px 20px;margin:14px 0;break-inside:avoid}table{width:100%;border-collapse:collapse}
th{text-align:left;font-weight:600;color:#667}th,td{padding:5px 8px 5px 0;border-bottom:1px solid #eef1f5}.bar{display:flex;align-items:center;gap:10px;margin:5px 0}.bar span{width:150px}
.bar i{height:12px;min-width:2px;border-radius:6px;background:#12a150;-webkit-print-color-adjust:exact;print-color-adjust:exact}.bar b{font-weight:600}</style></head><body>
<h1>$title</h1><p class="when">NitroSweep · $($data.Fecha.ToString('d/M/yyyy HH:mm'))</p>
$($parts -join "`r`n")
</body></html>
"@
}

# ---------------------------------------------------------------- Renglones para Diagnóstico

function Get-ExtraDiagnosis {
    $row = { param($id, $name, $state, $result, $detail, $button) [pscustomobject]@{ Id = $id; Nombre = $name; Estado = $state; Resultado = $result; Detalle = $detail; Boton = $button; Datos = $null } }
    try {
        $games = @(Get-GameHistory | Where-Object { $_.Partidas }); $worse = @($games | Where-Object { $_.Tendencia.Veredicto -eq 'Peor' })
        if ($worse.Count) { & $row 'juegos' 'Cómo andan tus juegos' 'Mirar' "$($worse[0].Nombre) anda peor que antes" "$($worse[0].Nombre): $($worse[0].Texto). Puede ser una actualización del juego, el controlador de video, calor o que subiste la calidad." 'Ver el historial' }
        elseif ($games.Count) { & $row 'juegos' 'Cómo andan tus juegos' 'Bien' 'Ninguno anda peor que antes' 'Comparo las últimas partidas de cada juego con las anteriores.' 'Ver el historial' }
    } catch { }
    try {
        $plan = Get-SavePlan
        if (Test-SavePlan $plan) {
            if ($plan.Error) { & $row 'partidas' 'Copia de partidas' 'Mirar' 'La última copia no salió completa' "No pude copiar $($plan.Error)" 'Ver y copiar' }
            else { & $row 'partidas' 'Copia de partidas' 'Bien' $(if ($plan.Ultima) { "La última es de $(Format-Age ([DateTime]::Parse($plan.Ultima)))" } else { 'Todavía no hiciste ninguna' }) 'Copio las partidas guardadas de tus juegos a otro disco cuando cambian.' 'Ver y copiar' }
        }
    } catch { }
}
