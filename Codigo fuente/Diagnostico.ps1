# Diagnóstico: mide y explica. Se carga después de Asistente.ps1; las mediciones de bajo nivel están en Diagnostico.cs.
# Nada de esto cambia Windows, salvo Restore-Everything, que deshace lo que hizo la app. Lo que se mide queda en esta PC.
# Si algo no se puede saber sin instalar un controlador o sin permisos, se dice: no se inventa un número.

$spikeFile = Join-Path $dataFolder 'picos.json'
$bootFile = Join-Path $dataFolder 'arranques.json'
$fpsFile = Join-Path $dataFolder 'fps.json'
$heatFile = Join-Path $dataFolder 'calor.json'
$fpsFolder = Join-Path $dataFolder 'fps'

function Get-FileTitle([string]$path, [string]$name) {
    $title = ''
    if ($path) { try { $title = ([string][Diagnostics.FileVersionInfo]::GetVersionInfo($path).FileDescription).Trim() } catch { } }
    if ($title) { $title } else { $name }
}

# ---------------------------------------------------------------- ¿Por qué anda lenta?

# Junta los picos seguidos del mismo programa en uno solo. $spikes: lo que anotó SlowWatch.
function Add-Spikes($spikes) {
    $list = New-Object Collections.Generic.List[object]
    $limit = (Get-Date).AddDays(-14)
    foreach ($entry in @((Read-Json $spikeFile @{}).Picos | Where-Object { $_ })) { if ([DateTime]::Parse($entry.Hasta) -ge $limit) { $list.Add($entry) } }
    foreach ($spike in @($spikes | Where-Object { $_ })) {
        # Un juego o un programa que estás usando a propósito puede llenar el procesador: no es un problema.
        if ($spike.Front -and $spike.Kind -eq 'Procesador') { continue }
        $last = $null
        for ($i = $list.Count - 1; $i -ge [Math]::Max(0, $list.Count - 6); $i--) { if ($list[$i].Que -eq $spike.Kind -and $list[$i].Proceso -eq $spike.Name) { $last = $list[$i]; break } }
        if ($last -and ($spike.When - [DateTime]::Parse($last.Hasta)).TotalMinutes -le 3) {
            $last.Hasta = $spike.When.ToString('o'); $last.Valor = [Math]::Max([int]$last.Valor, $spike.Value)
        } else {
            $list.Add(@{ Desde = $spike.When.AddSeconds(-10).ToString('o'); Hasta = $spike.When.ToString('o'); Que = $spike.Kind; Proceso = $spike.Name
                         Nombre = $(if ($spike.Name) { Get-FileTitle $spike.Path $spike.Name } else { 'Tareas de Windows' }); Valor = $spike.Value })
        }
    }
    while ($list.Count -gt 400) { $list.RemoveAt(0) }
    Write-Json $spikeFile @{ Picos = $list.ToArray() }
}

function Get-Spikes([int]$days = 7) {
    $limit = (Get-Date).AddDays(-$days)
    @((Read-Json $spikeFile @{}).Picos | Where-Object { $_ -and [DateTime]::Parse($_.Hasta) -ge $limit } | ForEach-Object {
        $from = [DateTime]::Parse($_.Desde); $to = [DateTime]::Parse($_.Hasta)
        [pscustomobject]@{ Desde = $from; Segundos = [int][Math]::Max(10, ($to - $from).TotalSeconds); Que = [string]$_.Que; Proceso = [string]$_.Proceso; Nombre = [string]$_.Nombre; Valor = [int]$_.Valor }
    }) | Sort-Object Desde -Descending
}

function Format-Seconds([double]$seconds) { if ($seconds -lt 60) { "$([int]$seconds) s" } elseif ($seconds -lt 3600) { "$([int][Math]::Round($seconds / 60)) min" } else { '{0:0.#} h' -f ($seconds / 3600) } }

# El que más tiempo la tuvo al límite, y por qué.
function Get-SpikeSummary($spikes) {
    $spikes = @($spikes | Where-Object { $_ })
    if (-not $spikes.Count) { return }
    $top = @($spikes | Group-Object Que, Nombre | ForEach-Object { [pscustomobject]@{ Que = $_.Group[0].Que; Nombre = $_.Group[0].Nombre; Veces = $_.Count; Segundos = ($_.Group | Measure-Object Segundos -Sum).Sum } } | Sort-Object Segundos -Descending)[0]
    $top
}

# ---------------------------------------------------------------- Arranque

# Corre al iniciar Windows, con prioridad baja: espera a que la PC quede tranquila y anota cuánto tardó y quién trabajó mientras tanto.
function Measure-Startup([int]$limit = 240) {
    $shell = @([Diagnostics.Process]::GetProcessesByName('explorer') | Where-Object { $_.SessionId -eq [Diagnostics.Process]::GetCurrentProcess().SessionId } | Sort-Object StartTime)[0]
    if (-not $shell) { return }
    $start = $shell.StartTime
    $records = @((Read-Json $bootFile @{}).Arranques | Where-Object { $_ })
    if (((Get-Date) - $start).TotalSeconds -gt $limit -or @($records | Where-Object { [Math]::Abs(([DateTime]::Parse($_.Fecha) - $start).TotalSeconds) -lt 5 }).Count) { return }
    $meter = New-Object LoadMeter; [void][SlowWatch]::DiskBusy(); $calm = 0; $ready = $null; $rest = @()
    while (((Get-Date) - $start).TotalSeconds -lt $limit) {
        Start-Sleep -Seconds 2
        $load = $meter.Cpu()
        if ($load -lt 25 -and [SlowWatch]::DiskBusy() -lt 50) { $calm++; $rest += $load; if ($calm -eq 1) { $ready = ((Get-Date) - $start).TotalSeconds - 2 } } else { $calm = 0; $ready = $null; $rest = @() }
        if ($calm -ge 5) { break }
    }
    $seconds = if ($null -ne $ready) { [int]$ready } else { $limit }
    $programs = @([ProgramUse]::All().Values | Where-Object { $_.Id -ne $PID -and $_.Started -ge $start.AddSeconds(-5) } | Group-Object Name | ForEach-Object {
        $first = @($_.Group | Sort-Object Started)[0]; $path = [GameBooster]::PathOf($first.Id)
        if ($path -and -not $path.StartsWith($windowsPrefix, [StringComparison]::OrdinalIgnoreCase)) {
            @{ Proceso = $_.Name; Nombre = Get-FileTitle $path $_.Name; Cpu = [Math]::Round(($_.Group | Measure-Object Seconds -Sum).Sum, 1); Leido = [long]($_.Group | Measure-Object Read -Sum).Sum; A = [int]($first.Started - $start).TotalSeconds }
        }
    } | Sort-Object { $_.Cpu } -Descending | Select-Object -First 15)
    $record = @{ Fecha = $start.ToString('o'); Segundos = $seconds; Programas = $programs }
    # Ya tranquila y sin nada abierto por la persona: el momento parejo para comparar la memoria y el reposo de un día con otro.
    if ($calm -ge 5) {
        $record.Reposo = [Math]::Round(($rest | Measure-Object -Average).Average, 1)
        try { $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop; $record.Usada = ([long]$os.TotalVisibleMemorySize - [long]$os.FreePhysicalMemory) * 1KB } catch { }
    }
    Write-Json $bootFile @{ Arranques = @(@($records) + $record | Select-Object -Last 60) }
}

# Lo mismo, pero medido por el guardián de la bandeja, que al prender la PC es lo único que se carga.
# $first: inicio, segundos, reposo, memoria. $rows: proceso, ruta, procesador, leído, a los cuántos segundos empezó.
function Add-BootRecord([string]$first, [string[]]$rows) {
    $ticks, $seconds, $rest, $used = $first -split "`t"; $start = [DateTime][long]$ticks
    $records = @((Read-Json $bootFile @{}).Arranques | Where-Object { $_ })
    if (@($records | Where-Object { [Math]::Abs(([DateTime]::Parse($_.Fecha) - $start).TotalSeconds) -lt 5 }).Count) { return }
    $us = [Globalization.CultureInfo]::InvariantCulture
    $programs = @(foreach ($row in @($rows | Where-Object { $_ })) { $name, $path, $cpu, $read, $at = $row -split "`t"; @{ Proceso = $name; Nombre = Get-FileTitle $path $name; Cpu = [double]::Parse($cpu, $us); Leido = [long]$read; A = [int]$at } })
    $record = @{ Fecha = $start.ToString('o'); Segundos = [int]$seconds; Programas = @($programs | Sort-Object { $_.Cpu } -Descending | Select-Object -First 15) }
    if ($rest) { $record.Reposo = [double]::Parse($rest, $us); $record.Usada = [long]$used }
    Write-Json $bootFile @{ Arranques = @(@($records) + $record | Select-Object -Last 60) }
}

# Cuánto trabajó cada programa del arranque, por la mediana de los últimos cinco: Id -> segundos de procesador.
function Get-StartupCosts($items) {
    $costs = @{}
    $boots = @((Read-Json $bootFile @{}).Arranques | Where-Object { $_ } | Select-Object -Last 5)
    if (-not $boots.Count) { return $costs }
    foreach ($item in @($items | Where-Object { $_.Encendido })) {
        # Algunos se abren con un ayudante («Update.exe --processStart Discord.exe»): vale cualquiera de los dos.
        $names = @($(if ($item.Programa) { [IO.Path]::GetFileNameWithoutExtension($item.Programa) }); [regex]::Matches([string]$item.Comando, '([^\\/"\s]+)\.exe') | ForEach-Object { $_.Groups[1].Value }) | Where-Object { $_ -and $_ -notin 'update', 'cmd', 'rundll32', 'powershell', 'explorer', 'wscript' } | Select-Object -Unique
        $seen = @(foreach ($boot in $boots) {
            $own = @($boot.Programas | Where-Object { $_ -and ($_.Proceso -in $names -or $_.Nombre -eq $item.Nombre) })
            if ($own.Count) { [double]($own | ForEach-Object { [double]$_.Cpu } | Measure-Object -Sum).Sum }
        })
        if ($seen.Count) { $costs[[string]$item.Id] = [Math]::Round((Get-Middle $seen), 1) }
    }
    return $costs
}

# Último arranque medido y, con seis o más, cómo cambió: los tres primeros contra los tres últimos, por la mediana.
function Get-StartupReport {
    $records = @((Read-Json $bootFile @{}).Arranques | Where-Object { $_ })
    if (-not $records.Count) { return }
    $middle = { param($list) @($list | ForEach-Object { [int]$_.Segundos } | Sort-Object)[1] }
    $last = $records[-1]
    [pscustomobject]@{
        Fecha = [DateTime]::Parse($last.Fecha); Segundos = [int]$last.Segundos; Cantidad = $records.Count
        Programas = @($last.Programas | Where-Object { $_ } | ForEach-Object { [pscustomobject]@{ Nombre = [string]$_.Nombre; Proceso = [string]$_.Proceso; Cpu = [double]$_.Cpu; Leido = [long]$_.Leido; A = [int]$_.A } })
        Antes = $(if ($records.Count -ge 6) { & $middle @($records | Select-Object -First 3) }); Ahora = $(if ($records.Count -ge 6) { & $middle @($records | Select-Object -Last 3) })
    }
}

# Lo que cambiaste con la app y sigue puesto, con su fecha.
function Get-DatedChanges {
    foreach ($change in @(@(Get-TweakChanges) + @(Get-OffPrograms) + @((Get-Settings).ArranqueApagado))) {
        if (-not $change -or -not $change.Fecha) { continue }
        try { [pscustomobject]@{ Nombre = [string]$change.Nombre; Fecha = [DateTime]::Parse($change.Fecha) } } catch { }
    }
}

# ¿Sirvieron los cambios? Compara los arranques de antes con los de después, por la mediana. Los cambios hechos entre los mismos dos
# arranques van juntos: no hay forma de separarlos. Hacen falta tres arranques de cada lado; con menos, dice cuántos faltan.
function Get-ChangeEffect($changes = @(Get-DatedChanges)) {
    $changes = @($changes | Where-Object { $_ } | Sort-Object Fecha)
    $boots = @((Read-Json $bootFile @{}).Arranques | Where-Object { $_ } | ForEach-Object { [pscustomobject]@{ Fecha = [DateTime]::Parse($_.Fecha); Segundos = [int]$_.Segundos; Usada = $_.Usada; Reposo = $_.Reposo } } | Sort-Object Fecha)
    if (-not $changes.Count) { return }
    $middle = { param($list) [int][Math]::Round((Get-Middle @($list | ForEach-Object { $_.Segundos }))) }
    $groups = @($changes | Group-Object { $when = $_.Fecha; @($boots | Where-Object { $_.Fecha -le $when }).Count } | Sort-Object { [int]$_.Name })
    $spans = @(for ($i = $groups.Count - 1; $i -ge 0; $i--) {
        $start = if ($i) { [int]$groups[$i - 1].Name } else { 0 }; $end = if ($i -lt $groups.Count - 1) { [int]$groups[$i + 1].Name } else { $boots.Count }
        @{ Desde = $start; Corte = [int]$groups[$i].Name; Sigue = [int]$groups[$i].Name; Hasta = $end; Cambios = @($groups[$i].Group) }
    })
    # Si ninguno se puede medir por separado, todos juntos: antes del primero contra después del último.
    $spans += @{ Desde = 0; Corte = [int]$groups[0].Name; Sigue = [int]$groups[-1].Name; Hasta = $boots.Count; Cambios = $changes }
    foreach ($span in $spans) {
        $before = @($boots | Select-Object -Skip $span.Desde -First ($span.Corte - $span.Desde) | Select-Object -Last 5); $after = @($boots | Select-Object -Skip $span.Sigue -First ($span.Hasta - $span.Sigue) | Select-Object -First 5)
        if ($before.Count -lt 3 -or $after.Count -lt 3) { continue }
        $old = & $middle $before; $new = & $middle $after; $gap = $old - $new
        # Menos de 3 segundos o del 10 % cambia solo de un día a otro.
        $verdict = if ([Math]::Abs($gap) -lt [Math]::Max(3, $old * 0.1)) { 'Igual' } elseif ($gap -gt 0) { 'Mejor' } else { 'Peor' }
        return [pscustomobject]@{ Veredicto = $verdict; Antes = $old; Ahora = $new; Cambios = @($span.Cambios); Faltan = 0
            Memoria = Compare-Boots $before $after 'Usada' 200MB 0.05; Reposo = Compare-Boots $before $after 'Reposo' 2 0 }
    }
    $last = $spans[-1]
    # Sin arranques medidos antes del cambio ya no hay con qué comparar.
    [pscustomobject]@{ Veredicto = $(if ($last.Corte -lt 3) { 'SinAntes' } else { 'Falta' }); Antes = $null; Ahora = $null; Cambios = @($changes); Faltan = [Math]::Max(0, 3 - ($last.Hasta - $last.Sigue)); Memoria = $null; Reposo = $null }
}

function Get-Middle([double[]]$values) {
    $sorted = @($values | Sort-Object); $half = [int][Math]::Floor($sorted.Count / 2)
    if ($sorted.Count % 2) { $sorted[$half] } else { ($sorted[$half - 1] + $sorted[$half]) / 2 }
}

# Un dato del arranque, antes y después. Los arranques de versiones viejas no lo tienen: sin tres de cada lado, nada. Más es peor.
function Compare-Boots($before, $after, [string]$what, [double]$least, [double]$share) {
    $old = @($before | Where-Object { $null -ne $_.$what } | ForEach-Object { [double]$_.$what }); $new = @($after | Where-Object { $null -ne $_.$what } | ForEach-Object { [double]$_.$what })
    if ($old.Count -lt 3 -or $new.Count -lt 3) { return }
    $was = Get-Middle $old; $is = Get-Middle $new
    [pscustomobject]@{ Antes = $was; Ahora = $is; Veredicto = $(if ([Math]::Abs($was - $is) -lt [Math]::Max($least, $was * $share)) { 'Igual' } elseif ($is -lt $was) { 'Mejor' } else { 'Peor' }) }
}

# Lo que pasó con la memoria y el procesador en reposo, en palabras.
function Format-EffectExtras($effect) {
    if ($effect.Memoria) {
        $gap = Format-Size ([long][Math]::Abs($effect.Memoria.Antes - $effect.Memoria.Ahora))
        switch ($effect.Memoria.Veredicto) { 'Mejor' { "Recién prendida, usa $gap menos de memoria." } 'Peor' { "Recién prendida, usa $gap más de memoria." } default { 'La memoria que usa recién prendida no cambió.' } }
    }
    if ($effect.Reposo -and $effect.Reposo.Veredicto -ne 'Igual') { "El procesador en reposo pasó de $('{0:0.#}' -f $effect.Reposo.Antes) % a $('{0:0.#}' -f $effect.Reposo.Ahora) %." }
}

# ---------------------------------------------------------------- Historia del calor

# La placa de video mientras jugás, un renglón por día: cuántas veces la miré, la suma y lo más alto. Queda solo en esta PC.
function Add-HeatSample([double]$celsius, [DateTime]$now = (Get-Date)) {
    if ($celsius -lt 10 -or $celsius -gt 130) { return }
    $day = $now.ToString('yyyy-MM-dd'); $days = @((Read-Json $heatFile @{}).Dias | Where-Object { $_ })
    $today = @($days | Where-Object { $_.Dia -eq $day })[0]
    if ($today) { $today.Suma = [double]$today.Suma + $celsius; $today.Veces = [int]$today.Veces + 1; $today.Max = [Math]::Max([double]$today.Max, $celsius) }
    else { $days += @{ Dia = $day; Suma = $celsius; Veces = 1; Max = $celsius } }
    Write-Json $heatFile @{ Dias = @($days | Select-Object -Last 400) }
}

# ¿Calienta más que hace unos meses? Las dos últimas semanas contra lo de hace dos meses o más, por la mediana de los días jugados.
# Los días con menos de diez minutos de juego no cuentan: la placa ni llega a calentarse.
function Get-HeatReport([DateTime]$now = (Get-Date)) {
    $days = @((Read-Json $heatFile @{}).Dias | Where-Object { $_ -and [int]$_.Veces -ge 10 } | ForEach-Object {
        [pscustomobject]@{ Dia = [DateTime]::ParseExact($_.Dia, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture); Grados = [double]$_.Suma / [int]$_.Veces; Max = [double]$_.Max } } | Sort-Object Dia)
    if (-not $days.Count) { return }
    $recent = @($days | Where-Object { ($now - $_.Dia).TotalDays -le 15 }); $old = @($days | Where-Object { ($now - $_.Dia).TotalDays -ge 60 })
    $rise = if ($recent.Count -ge 3 -and $old.Count -ge 5) { [int][Math]::Round((Get-Middle @($recent.Grados)) - (Get-Middle @($old.Grados))) }
    $months = @($days | Group-Object { $_.Dia.ToString('yyyy-MM') } | Sort-Object Name -Descending | ForEach-Object {
        [pscustomobject]@{ Mes = $_.Group[0].Dia; Dias = $_.Count; Grados = [int][Math]::Round((Get-Middle @($_.Group.Grados))); Max = [int]($_.Group | Measure-Object Max -Maximum).Maximum } })
    [pscustomobject]@{ Subio = $rise; Desde = $days[0].Dia; Meses = $months }
}

# ---------------------------------------------------------------- Estado de la PC

# De 0 a 100, restando por cada cosa que encontró Diagnóstico y por el disco. Cada resta se muestra: el número no es un misterio.
# Lo que solo conviene (una copia vieja, una pieza para cambiar) resta poco: la PC anda igual.
function Get-PcScore($rows, [long]$free, [long]$total, [long]$low) {
    $soft = 'copias', 'mejorar', 'efecto'
    $reasons = @(foreach ($row in @($rows | Where-Object { $_ -and $_.Estado -in 'Mal', 'Mirar' })) {
        $points = if ($row.Id -eq 'antivirus') { 25 } elseif ($row.Estado -eq 'Mal') { 18 } elseif ($row.Id -in $soft) { 3 } else { 7 }
        [pscustomobject]@{ Id = [string]$row.Id; Nombre = [string]$row.Nombre; Resultado = [string]$row.Resultado; Resta = $points; Pagina = 'Diagnóstico' }
    })
    if ($total -gt 0 -and ($free -lt $low -or $free -lt 0.1 * $total)) {
        $reasons += [pscustomobject]@{ Id = 'disco'; Nombre = 'Disco del sistema'; Resultado = "Quedan $(Format-Size $free) libres"; Resta = $(if ($free -lt $low) { 15 } else { 8 }); Pagina = 'Limpieza' }
    }
    $score = [Math]::Max(5, 100 - [int]($reasons | Measure-Object Resta -Sum).Sum)
    [pscustomobject]@{ Puntaje = $score; Motivos = @($reasons | Sort-Object @{ Expression = 'Resta'; Descending = $true }, Nombre)
        Texto = $(if ($score -ge 90) { 'Tu PC está muy bien' } elseif ($score -ge 75) { 'Tu PC está bien' } elseif ($score -ge 55) { 'Hay cosas para mejorar' } else { 'Necesita atención' }) }
}

# ---------------------------------------------------------------- Internet

function Get-DnsAdvice($results) {
    $own = @($results | Where-Object { $_.Propio -and $_.Ms -ge 0 } | Sort-Object Ms)[0]; $best = @($results | Where-Object { -not $_.Propio -and $_.Ms -ge 0 } | Sort-Object Ms)[0]
    if (-not $own -and $best) { return "Tu DNS no contestó y $($best.Nombre) sí: cambialo en la configuración de red de Windows o del módem." }
    # Menos de 20 ms no se nota al navegar.
    if ($own -and $best -and $own.Ms - $best.Ms -ge 20) { return "$($best.Nombre) ($($best.Servidor)) responde $([int]($own.Ms - $best.Ms)) ms antes que el tuyo: las páginas empezarían a abrir un poco antes." }
}

# Cortes de los últimos días. No cuenta cuando la PC se apagó, se durmió o recién prendía.
function Get-NetworkCuts([int]$days = 7) {
    $since = (Get-Date).AddDays(-$days)
    $events = @(try { Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-NetworkProfile/Operational'; Id = 10000, 10001; StartTime = $since } -ErrorAction Stop } catch { })
    $power = @(try { Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-Power'; Id = 42, 107, 109, 506, 507; StartTime = $since } -ErrorAction Stop | ForEach-Object { $_.TimeCreated } } catch { }) +
        @(try { Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-General'; Id = 12, 13; StartTime = $since } -ErrorAction Stop | ForEach-Object { $_.TimeCreated } } catch { })
    Select-NetworkCuts @($events | ForEach-Object { [pscustomobject]@{ Hora = $_.TimeCreated; Vuelve = $_.Id -eq 10000; Red = [string]$_.Properties[0].Value } }) $power
}
function Select-NetworkCuts($events, $power) {
    $events = @($events | Sort-Object Hora)
    for ($i = 0; $i -lt $events.Count; $i++) {
        $cut = $events[$i]; if ($cut.Vuelve) { continue }
        $back = @($events | Where-Object { $_.Vuelve -and $_.Red -eq $cut.Red -and $_.Hora -gt $cut.Hora })[0]
        if (-not $back -or ($back.Hora - $cut.Hora).TotalMinutes -gt 30) { continue }
        if (@($power | Where-Object { $_ -ge $cut.Hora.AddMinutes(-2) -and $_ -le $back.Hora.AddMinutes(1) }).Count) { continue }
        [pscustomobject]@{ Hora = $cut.Hora; Segundos = [int]($back.Hora - $cut.Hora).TotalSeconds; Red = $cut.Red }
    }
}

# Lo que Windows contó por programa en las últimas 24 horas: lo mismo que muestra en Configuración › Uso de datos.
function Get-NetworkUse([int]$hours = 24) {
    [void][Windows.Networking.Connectivity.NetworkInformation, Windows.Networking.Connectivity, ContentType = WindowsRuntime]
    Add-Type -AssemblyName System.Runtime.WindowsRuntime
    $profile_ = [Windows.Networking.Connectivity.NetworkInformation]::GetInternetConnectionProfile()
    if (-not $profile_) { return }
    $wait = @([WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
    $work = $profile_.GetAttributedNetworkUsageAsync([DateTimeOffset]::Now.AddHours(-$hours), [DateTimeOffset]::Now, (New-Object Windows.Networking.Connectivity.NetworkUsageStates))
    $task = $wait.MakeGenericMethod([Collections.Generic.IReadOnlyList[Windows.Networking.Connectivity.AttributedNetworkUsage]]).Invoke($null, @($work))
    if (-not $task.Wait(15000)) { return }
    Join-NetworkUse @($task.Result | ForEach-Object { @{ Id = [string]$_.AttributionId; Nombre = [string]$_.AttributionName; Baja = [long]$_.BytesReceived; Sube = [long]$_.BytesSent } })
}
function Join-NetworkUse($entries) {
    $groups = @{}
    foreach ($entry in $entries) {
        $file = if ($entry.Id -match '\\([^\\]+)\.exe$') { $Matches[1] } else { '' }
        $name = if ($entry.Nombre) { $entry.Nombre } elseif ($file) { $file } elseif (-not $entry.Id -or $entry.Id -match '^(?i)system') { 'Windows' } else { ($entry.Id -split '[_!]')[0] }
        if (-not $groups[$name]) { $groups[$name] = [pscustomobject]@{ Nombre = $name; Baja = 0L; Sube = 0L; Total = 0L } }
        $groups[$name].Baja += $entry.Baja; $groups[$name].Sube += $entry.Sube; $groups[$name].Total += $entry.Baja + $entry.Sube
    }
    @($groups.Values | Where-Object { $_.Total -ge 1MB } | Sort-Object Total -Descending | Select-Object -First 12)
}

function Get-InternetReport($progress) {
    $adapter = @([Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() | Where-Object { $_.OperationalStatus -eq 'Up' -and $_.NetworkInterfaceType -ne 'Loopback' -and @($_.GetIPProperties().GatewayAddresses | Where-Object { $_.Address.AddressFamily -eq 'InterNetwork' -and "$($_.Address)" -ne '0.0.0.0' }).Count })[0]
    if (-not $adapter) { return [pscustomobject]@{ Conectado = $false } }
    $ip = $adapter.GetIPProperties(); $gateway = [string]@($ip.GatewayAddresses | Where-Object { $_.Address.AddressFamily -eq 'InterNetwork' })[0].Address
    if ($progress) { $progress.Texto = 'Midiendo la conexión con el módem…' }
    $near = [NetProbe]::Ping($gateway, 15, 60)
    if ($progress) { $progress.Texto = 'Midiendo la conexión con internet…' }
    $far = [NetProbe]::Ping('1.1.1.1', 30, 100)
    if ($progress) { $progress.Texto = 'Comparando servidores DNS…' }
    $own = @($ip.DnsAddresses | Where-Object { $_.AddressFamily -eq 'InterNetwork' } | ForEach-Object { "$_" } | Select-Object -First 2)
    $servers = @($own | ForEach-Object { [pscustomobject]@{ Nombre = 'El tuyo'; Servidor = $_; Propio = $true; Ms = -1.0 } }) + @(@('Cloudflare', '1.1.1.1'), @('Google', '8.8.8.8'), @('Quad9', '9.9.9.9') | Where-Object { $_[1] -notin $own } | ForEach-Object { [pscustomobject]@{ Nombre = $_[0]; Servidor = $_[1]; Propio = $false; Ms = -1.0 } })
    foreach ($server in $servers) {
        $times = @('www.wikipedia.org', 'www.microsoft.com', 'www.google.com', 'github.com', 'store.steampowered.com' | ForEach-Object { [NetProbe]::Dns($server.Servidor, $_) } | Where-Object { $_ -ge 0 } | Sort-Object)
        if ($times.Count -ge 3) { $server.Ms = [double]$times[[int][Math]::Floor($times.Count / 2)] }
    }
    if ($progress) { $progress.Texto = 'Mirando qué programas usan la conexión…' }
    [pscustomobject]@{ Conectado = $true; Wifi = "$($adapter.NetworkInterfaceType)" -like 'Wireless*'; Modem = $near; Afuera = $far; Dns = $servers; Consejo = Get-DnsAdvice $servers
                       Cortes = @(Get-NetworkCuts); Uso = @(try { Get-NetworkUse } catch { }); Fecha = Get-Date }
}

# Dónde está el problema, en una frase.
function Get-InternetVerdict($report) {
    if (-not $report.Conectado) { return @{ Estado = 'Mal'; Texto = 'No hay conexión a internet' } }
    $near = $report.Modem; $far = $report.Afuera
    if ($far.Lost -eq $far.Sent) { return @{ Estado = 'Mal'; Texto = 'Internet no contesta' } }
    $loss = 100 * $far.Lost / $far.Sent; $place = if ($report.Wifi) { 'el wifi' } else { 'el cable o el módem' }
    # Algunos módems no contestan nunca: ahí no se los puede culpar.
    if ($near.Lost -lt $near.Sent -and ($near.Average -gt 20 -or 100 * $near.Lost / $near.Sent -ge 5)) { return @{ Estado = 'Mirar'; Texto = "El problema está en ${place}: tarda $([int]$near.Average) ms en llegar al módem" } }
    if ($loss -ge 3) { return @{ Estado = 'Mirar'; Texto = "Se pierde el $([int]$loss) % de los datos: avisale a tu proveedor" } }
    if ($far.Average -gt 100 -or $far.Jitter -gt 30) { return @{ Estado = 'Mirar'; Texto = "Responde lento: $([int]$far.Average) ms, con saltos de $([int]$far.Jitter) ms" } }
    @{ Estado = 'Bien'; Texto = "Responde en $([int]$far.Average) ms, sin perder datos" + $(if (@($report.Cortes).Count) { ", con $(@($report.Cortes).Count) $(if (@($report.Cortes).Count -eq 1) { 'corte' } else { 'cortes' }) en 7 días" }) }
}

# ---------------------------------------------------------------- Placa de video

function Get-VideoCards($cards = $null) {
    if ($null -eq $cards) { $cards = @(try { Get-CimInstance Win32_VideoController -ErrorAction Stop } catch { }) }
    foreach ($card in $cards) {
        $maker = if ($card.PNPDeviceID -match '(?i)VEN_10DE') { 'NVIDIA' } elseif ($card.PNPDeviceID -match '(?i)VEN_1002') { 'AMD' } elseif ($card.PNPDeviceID -match '(?i)VEN_8086') { 'Intel' } else { '' }
        # Pantallas virtuales y escritorios remotos no cuentan.
        if (-not $maker) { continue }
        $basic = "$($card.Name)" -match '(?i)basic|básic|VGA'
        $age = if ($card.DriverDate) { [int]((Get-Date) - [DateTime]$card.DriverDate).TotalDays } else { 0 }
        [pscustomobject]@{ Nombre = [string]$card.Name; Marca = $maker; Version = [string]$card.DriverVersion; Dias = $age; Basico = $basic; Viejo = $basic -or $age -gt 365
                           Pagina = @{ NVIDIA = 'https://www.nvidia.com/es-la/drivers/'; AMD = 'https://www.amd.com/es/support'; Intel = 'https://www.intel.la/content/www/xl/es/download-center/home.html' }[$maker] }
    }
}

# ---------------------------------------------------------------- Pantallas azules y cuelgues

# Código de la pantalla azul, en palabras simples. Los que no están en la lista se muestran con su número.
$stopCodes = @{
    0x0A = 'Un controlador usó mal la memoria.'; 0xD1 = 'Un controlador usó mal la memoria, muchas veces el de red o el de video.'; 0x1A = 'Hubo un error con la memoria RAM: conviene probarla.'
    0x50 = 'Algo leyó memoria que no existe: puede ser la RAM o un controlador.'; 0x1E = 'Falló un controlador.'; 0x3B = 'Falló un controlador o el propio Windows.'; 0x7E = 'Falló un controlador al trabajar.'
    0x7F = 'Error grave del procesador o la memoria: revisá el overclock y la temperatura.'; 0x124 = 'El equipo avisó una falla física: procesador, voltaje, temperatura u overclock.'; 0x9F = 'Un aparato no supo dormirse o despertarse.'
    0x116 = 'La placa de video dejó de responder.'; 0x117 = 'La placa de video tardó demasiado en responder.'; 0x119 = 'Falló el controlador de la placa de video.'; 0x133 = 'Un controlador tardó demasiado, seguido el del disco.'
    0x139 = 'Windows encontró datos dañados en la memoria.'; 0xEF = 'Se cerró una parte vital de Windows.'; 0xF4 = 'Se cerró una parte vital de Windows, a veces por el disco.'; 0x7B = 'Windows no pudo leer el disco de arranque.'
    0xC2 = 'Un controlador manejó mal la memoria.'; 0x101 = 'Un núcleo del procesador dejó de responder: revisá el overclock.'; 0x154 = 'Falló la memoria guardada en el disco: revisá la salud del disco.'; 0xC000021A = 'Falló una parte vital de Windows.'
}
function Get-StopReason([long]$code) { if ($stopCodes.ContainsKey([int]($code -band 0xFFFF)) -and $code -lt 0x10000) { $stopCodes[[int]$code] } elseif ($code -eq 0xC000021AL) { 'Falló una parte vital de Windows.' } else { 'Es un código poco común: buscalo en internet con ese número.' } }

function Get-CrashEvents([int]$days = 30) {
    $since = (Get-Date).AddDays(-$days)
    $read = { param($log, $source, $id) @(try { Get-WinEvent -FilterHashtable @{ LogName = $log; ProviderName = $source; Id = $id; StartTime = $since } -MaxEvents 300 -ErrorAction Stop } catch { }) | ForEach-Object { [pscustomobject]@{ Origen = $source; Hora = $_.TimeCreated; Datos = @($_.Properties | ForEach-Object { [string]$_.Value }) } } }
    @(& $read 'System' 'Microsoft-Windows-WER-SystemErrorReporting' 1001) + @(& $read 'System' 'Microsoft-Windows-Kernel-Power' 41) + @(& $read 'System' 'Display' 4101) +
        @(& $read 'Application' 'Application Error' 1000) + @(& $read 'Application' 'Application Hang' 1002)
}

# Cada apagón deja varios anuncios: se junta lo que pasó en los mismos 5 minutos.
function Get-CrashReport($events = $null) {
    if ($null -eq $events) { $events = @(Get-CrashEvents) }
    $result = New-Object Collections.Generic.List[object]
    foreach ($entry in @($events | Where-Object { $_.Origen -eq 'Microsoft-Windows-WER-SystemErrorReporting' })) {
        $code = if ("$($entry.Datos -join ' ')" -match '0x([0-9a-fA-F]{8})') { [Convert]::ToInt64($Matches[1], 16) } else { 0L }
        $result.Add([pscustomobject]@{ Tipo = 'Pantalla azul'; Hora = $entry.Hora; Nombre = ('Código 0x{0:X}' -f $code); Veces = 1; Texto = Get-StopReason $code })
    }
    foreach ($entry in @($events | Where-Object { $_.Origen -eq 'Microsoft-Windows-Kernel-Power' })) {
        if (@($result | Where-Object { $_.Tipo -eq 'Pantalla azul' -and [Math]::Abs(($_.Hora - $entry.Hora).TotalMinutes) -le 5 }).Count) { continue }
        $code = 0L; [void][long]::TryParse([string]@($entry.Datos)[0], [ref]$code)
        if ($code) { $result.Add([pscustomobject]@{ Tipo = 'Pantalla azul'; Hora = $entry.Hora; Nombre = ('Código 0x{0:X}' -f $code); Veces = 1; Texto = Get-StopReason $code }) }
        else { $result.Add([pscustomobject]@{ Tipo = 'Se apagó de golpe'; Hora = $entry.Hora; Nombre = 'La PC'; Veces = 1; Texto = 'Se cortó sin apagarse bien: un corte de luz, el botón de apagado, la fuente o un cuelgue total.' }) }
    }
    $video = @($events | Where-Object { $_.Origen -eq 'Display' } | Sort-Object Hora)
    if ($video.Count) { $result.Add([pscustomobject]@{ Tipo = 'Video'; Hora = $video[-1].Hora; Nombre = 'Placa de video'; Veces = $video.Count; Texto = 'El controlador de video se colgó y Windows lo reinició.' }) }
    foreach ($group in @($events | Where-Object { $_.Origen -in 'Application Error', 'Application Hang' } | Group-Object { "$($_.Origen)|$(@($_.Datos)[0])" })) {
        $hang = $group.Group[0].Origen -eq 'Application Hang'; $module = if ($hang) { '' } else { [string]@($group.Group[0].Datos)[3] }
        $text = if ($hang) { 'Dejó de responder y Windows lo cerró.' } elseif ($module -match '(?i)^(nvwgf|nvoglv|nvd3d|atidx|amdxx|atio|igd)') { 'Se cerró por un error en el controlador de video.' } else { 'Se cerró solo por un error suyo.' }
        $result.Add([pscustomobject]@{ Tipo = $(if ($hang) { 'No respondió' } else { 'Se cerró' }); Hora = @($group.Group | Sort-Object Hora)[-1].Hora; Nombre = [IO.Path]::GetFileNameWithoutExtension([string]@($group.Group[0].Datos)[0]); Veces = $group.Count; Texto = $text })
    }
    $order = 'Pantalla azul', 'Se apagó de golpe', 'Video', 'Se cerró', 'No respondió'
    @($result | Sort-Object { [array]::IndexOf($order, $_.Tipo) }, @{ Expression = 'Veces'; Descending = $true }, @{ Expression = 'Hora'; Descending = $true })
}

# ---------------------------------------------------------------- Batería

function Get-BatteryReport([string]$text = '') {
    if (-not $text) {
        if (-not @(try { Get-CimInstance Win32_Battery -ErrorAction Stop } catch { }).Count) { return }
        $file = Join-Path $dataFolder 'bateria.xml'
        try {
            [void](& (Join-Path $env:SystemRoot 'System32\powercfg.exe') /batteryreport /XML /OUTPUT $file 2>&1)
            $text = [IO.File]::ReadAllText($file)
        } catch { return } finally { try { [IO.File]::Delete($file) } catch { } }
    }
    $battery = @(([xml]$text).BatteryReport.Batteries.Battery | Where-Object { $_ })[0]
    if (-not $battery) { return }
    $design = [long]$battery.DesignCapacity; $full = [long]$battery.FullChargeCapacity
    if ($design -le 0 -or $full -le 0) { return }
    # Una batería nueva puede guardar un poco más de lo que dice la etiqueta.
    [pscustomobject]@{ Salud = [int][Math]::Min(100, [Math]::Round(100 * $full / $design)); Diseno = $design; Carga = $full; Ciclos = [int]$battery.CycleCount }
}

# ---------------------------------------------------------------- FPS: con y sin modo juego, en la misma partida

# Corre como administrador (ver Invoke-ElevatedRemoval): graba solo la hora de cada imagen que dibujan los programas. No depende de nada más.
function Save-FrameTrace($item, [string]$owner) {
    $folder = [string]$item.Ruta
    if ($folder -notmatch '^[A-Za-z]:\\[^"<>|*?]+\\fps\\[0-9a-f]{32}$' -or -not [IO.Directory]::Exists($folder)) { throw 'Carpeta no permitida.' }
    if ([IO.File]::GetAttributes($folder) -band [IO.FileAttributes]::ReparsePoint) { throw 'Carpeta no permitida.' }
    $tool = Join-Path $env:SystemRoot 'System32\logman.exe'; $name = 'NitroSweepFps'
    $wait = { param($signal, $seconds) $clock = [Diagnostics.Stopwatch]::StartNew(); while ($clock.Elapsed.TotalSeconds -lt $seconds) { if ([IO.File]::Exists("$folder\cancelar")) { return $false }; if ([IO.File]::Exists("$folder\$signal")) { return $true }; Start-Sleep -Milliseconds 500 }; $false }
    # Listo para cuando empiece el juego, sin volver a pedir permiso. A los 30 minutos se cansa.
    if (-not (& $wait 'empezar' 1800)) { return }
    [void](& $tool stop $name -ets 2>&1)
    [void](& $tool start $name -p '{ca11c036-0102-4a2d-a6ad-f03cfed5d3c9}' 0x2 5 -o "$folder\traza.etl" -bs 128 -nb 16 64 -max 400 -ets 2>&1)
    if ($LASTEXITCODE) { throw "Windows no dejó medir ($LASTEXITCODE)." }
    try {
        foreach ($provider in '{783aca0a-790e-4d7f-8451-aa850511c6b9} 0x2', '{802ec45a-1e99-4b83-9920-87c98277ba9d} 0x8000000') { $id, $keys = $provider -split ' '; [void](& $tool update $name -p $id $keys 5 -ets 2>&1) }
        [IO.File]::WriteAllText("$folder\grabando", '')
        [void](& $wait 'terminar' 300)
    } finally { [void](& $tool stop $name -ets 2>&1) }
}

# Corre callado mientras la persona abre el juego. Cuatro tramos alternados (sin, con, sin, con): así un cambio de escena no favorece a ninguno.
# $auto: la primera vez que se juega a algo, sin que nadie la pida. El modo juego queda puesto mientras espera a que empiece la partida.
function Measure-GameFps([string]$folder, [int]$part = 25, [int]$warm = 40, [int]$patience = 1500, [bool]$auto = $false) {
    $stop = { param($text) try { [IO.File]::WriteAllText("$folder\cancelar", '') } catch { }; [pscustomobject]@{ Ok = $false; Motivo = $text } }
    $reason = { $text = ''; try { $text = [IO.File]::ReadAllText("$folder\cancelar") } catch { }; if (-not $text) { $text = 'Cancelaste la medición.' }; [pscustomobject]@{ Ok = $false; Motivo = $text } }
    $clock = [Diagnostics.Stopwatch]::StartNew(); $known = @(Get-KnownGames); $seen = 0; $game = $null
    while (-not $game) {
        if ([IO.File]::Exists("$folder\cancelar")) { return & $reason }
        if ($clock.Elapsed.TotalSeconds -gt $patience) { return & $stop 'No abriste ningún juego, así que no medí nada.' }
        Start-Sleep -Seconds 3
        $front = [GameBooster]::Foreground()
        if ($front.Path -and $front.Id -ne $PID -and (Test-IsGame $front.Path $front.FullScreen (Get-Settings) $known)) { if ($seen -eq $front.Id) { $game = $front } else { $seen = $front.Id } } else { $seen = 0 }
    }
    if ($auto) { [void](Start-GameMode $game.Id $game.Path $true) }
    # El menú y la carga no cuentan.
    Start-Sleep -Seconds $warm
    [IO.File]::WriteAllText("$folder\empezar", '')
    for ($i = 0; $i -lt 40 -and -not [IO.File]::Exists("$folder\grabando"); $i++) { Start-Sleep -Milliseconds 500 }
    if ([IO.File]::Exists("$folder\cancelar")) { return & $reason }
    if (-not [IO.File]::Exists("$folder\grabando")) { return & $stop 'Windows no dejó medir: falta el permiso.' }
    $parts = @()
    try {
        foreach ($on in $false, $true, $false, $true) {
            if ($on) { [void](Start-GameMode $game.Id $game.Path $true) } else { [void](Stop-GameMode) }
            Start-Sleep -Seconds 3
            $from = [DateTime]::UtcNow; $away = 0
            for ($i = 0; $i -lt $part; $i++) { Start-Sleep -Seconds 1; if ([GameBooster]::Foreground().Id -ne $game.Id) { $away++ } }
            if ([GameBooster]::PathOf($game.Id) -ne $game.Path) { return & $stop 'Cerraste el juego antes de terminar.' }
            if ($away -gt $part / 4) { return & $stop 'Saliste del juego mientras medía. Probá de nuevo sin cambiar de ventana.' }
            $parts += @{ Con = $on; Desde = $from; Hasta = [DateTime]::UtcNow }
        }
    } finally { [IO.File]::WriteAllText("$folder\terminar", ''); if (-not (Get-Settings).ModoJuego) { [void](Stop-GameMode) } }
    # La traza se cierra del lado del administrador: se espera a poder abrirla.
    $frames = $null; for ($i = 0; $i -lt 30 -and $null -eq $frames; $i++) { Start-Sleep -Seconds 1; try { $file = [IO.File]::Open("$folder\traza.etl", 'Open', 'Read', 'None'); $file.Dispose(); $frames = [FrameTrace]::Read("$folder\traza.etl", $game.Id) } catch { } }
    if (-not $frames -or $frames.Count -lt 200) { return & $stop 'Ese juego no me dejó contar las imágenes.' }
    Save-FpsResult (Get-GameName $game.Path) $frames $parts
}

function Save-FpsResult([string]$name, [DateTime[]]$frames, $parts) {
    $measure = { param($on) $mine = @($parts | Where-Object { $_.Con -eq $on }); [FrameTrace]::Measure($frames, [DateTime[]]@($mine | ForEach-Object { $_.Desde }), [DateTime[]]@($mine | ForEach-Object { $_.Hasta })) }
    $off = & $measure $false; $on = & $measure $true
    if ($off.Frames -lt 60 -or $on.Frames -lt 60) { return [pscustomobject]@{ Ok = $false; Motivo = 'Salieron muy pocas imágenes para comparar.' } }
    $entry = @{ Fecha = (Get-Date).ToString('o'); Nombre = $name; Sin = [Math]::Round($off.Average, 1); Con = [Math]::Round($on.Average, 1); SinBajo = [Math]::Round($off.Low, 1); ConBajo = [Math]::Round($on.Low, 1) }
    $saved = Read-Json $fpsFile @{}; $saved.Pruebas = @(@($saved.Pruebas | Where-Object { $_ }) + $entry | Select-Object -Last 30)
    foreach ($part in 'Intentos', 'Motivos') { if ($saved[$part] -is [hashtable]) { $saved[$part].Remove($name) } }
    Write-Json $fpsFile $saved
    [pscustomobject]@{ Ok = $true; Prueba = $entry }
}
# ¿Toca medir solo este juego? Una vez por mes cada uno, y si no sale en tres partidas no se insiste.
# Nunca si Windows va a mostrar el cartel de permiso: sacaría a la persona de la partida.
function Test-FpsDue([string]$path) {
    if (-not (Get-Settings).MedirFps) { return $false }
    $name = Get-GameName $path; $saved = Read-Json $fpsFile @{}
    if ($saved.Intentos -is [hashtable] -and [int]$saved.Intentos[$name] -ge 3) { return $false }
    if (@($saved.Pruebas | Where-Object { $_ -and $_.Nombre -eq $name -and ((Get-Date) - [DateTime]::Parse($_.Fecha)).TotalDays -lt 30 }).Count) { return $false }
    return -not (Test-ElevationPrompt)
}

function Add-FpsTry([string]$path) {
    $name = Get-GameName $path; $saved = Read-Json $fpsFile @{}
    if ($saved.Intentos -isnot [hashtable]) { $saved.Intentos = @{} }
    $saved.Intentos[$name] = 1 + [int]$saved.Intentos[$name]; Write-Json $fpsFile $saved
}

# Por qué no salió la comparación. Devuelve cuántas veces se probó: a la tercera no se insiste, y ahí se avisa.
function Save-FpsMiss([string]$name, [string]$why) {
    $saved = Read-Json $fpsFile @{}; if ($saved.Motivos -isnot [hashtable]) { $saved.Motivos = @{} }
    $saved.Motivos[$name] = @{ Fecha = (Get-Date).ToString('o'); Motivo = $why }; Write-Json $fpsFile $saved
    if ($saved.Intentos -is [hashtable]) { [int]$saved.Intentos[$name] } else { 0 }
}

# Con y sin modo juego en ese juego: la última medición o por qué todavía no hay.
function Get-FpsNote([string]$name, $saved, $settings, [bool]$asks) {
    $test = @($saved.Pruebas | Where-Object { $_ -and $_.Nombre -eq $name } | Sort-Object { $_.Fecha } -Descending)[0]
    $miss = if ($saved.Motivos -is [hashtable]) { $saved.Motivos[$name] }; $tries = if ($saved.Intentos -is [hashtable]) { [int]$saved.Intentos[$name] } else { 0 }
    $text = if ($test) { Format-FpsResult $test }
            elseif ($miss -and $tries -ge 3) { "$($miss.Motivo) Probé tres veces y no insisto: medilo desde Diagnóstico, «FPS antes y después»." }
            elseif ($miss) { "$($miss.Motivo) La próxima vez que lo juegues lo mido otra vez." }
            elseif (-not $settings.ModoJuego) { 'Se compara solo con el modo juego activado.' }
            elseif (-not $settings.MedirFps) { 'Apagaste «Medir y mejorar los juegos solo».' }
            elseif ($asks) { 'Windows pide permiso para contar las imágenes: medilo desde Diagnóstico, «FPS antes y después».' }
            else { 'Lo comparo solo la próxima vez que lo juegues. Hacen falta unos seis minutos sin cambiar de ventana.' }
    [pscustomobject]@{ Medido = [bool]$test; Sin = [int]$test.Sin; Con = [int]$test.Con; Gana = $(if ($test) { [int][Math]::Round(100 * ($test.Con - $test.Sin) / [Math]::Max(1, $test.Sin)) } else { 0 }); Texto = $text }
}

function Get-FpsTests { @((Read-Json $fpsFile @{}).Pruebas | Where-Object { $_ } | Sort-Object { $_.Fecha } -Descending) }

# Menos de 3 % de diferencia entra en lo que varía una partida de un momento a otro: no se vende como mejora.
function Format-FpsResult($test) {
    $gain = 100 * ($test.Con - $test.Sin) / [Math]::Max(1, $test.Sin); $low = 100 * ($test.ConBajo - $test.SinBajo) / [Math]::Max(1, $test.SinBajo)
    $text = "$($test.Nombre): $([int]$test.Sin) FPS sin modo juego y $([int]$test.Con) con él. En los peores momentos, $([int]$test.SinBajo) y $([int]$test.ConBajo)."
    $text + $(if ($gain -ge 3 -or $low -ge 5) { ' El modo juego ayuda.' } elseif ($gain -le -3 -or $low -le -5) { ' Con el modo juego anduvo peor, así que en este juego no lo uso. Para probar otra vez, medilo desde Diagnóstico.' } else { ' No cambia nada que se note: en este juego, los demás programas no molestaban.' })
}

# ---------------------------------------------------------------- Volver todo como estaba

function Get-RestoreList {
    $settings = Get-Settings
    foreach ($change in @(Get-TweakChanges)) { if (@($change.Valores | Where-Object { Test-TweakKept $_ }).Count) { [pscustomobject]@{ Tipo = 'Ajuste de Windows'; Id = $change.Id; Nombre = $change.Nombre; Fecha = $change.Fecha } } }
    foreach ($program in @(Get-OffPrograms)) { [pscustomobject]@{ Tipo = 'Proceso quitado'; Id = $program.Id; Nombre = $program.Nombre; Fecha = $program.Fecha } }
    foreach ($item in @($settings.ArranqueApagado | Where-Object { $_ })) { [pscustomobject]@{ Tipo = 'Arranque apagado'; Id = "$($item.Tipo)|$($item.Ruta)|$($item.Valor)"; Nombre = $item.Nombre; Fecha = $item.Fecha } }
    foreach ($entry in @('OptimizarSolo', 'Optimizar solo'), @('DormirFondo', 'Dormir lo que no uso'), @('ModoJuego', 'Modo juego')) { if ($settings[$entry[0]]) { [pscustomobject]@{ Tipo = 'Trabajo automático'; Id = $entry[0]; Nombre = $entry[1]; Fecha = $null } } }
}

function Restore-Everything($progress) {
    # Primero lo automático: si no, volvería a cambiar lo mismo.
    $settings = Get-Settings; $auto = @('OptimizarSolo', 'DormirFondo', 'ModoJuego' | Where-Object { $settings[$_] })
    foreach ($name in $auto) { $settings[$name] = $false; [pscustomobject]@{ Nombre = $name; Ok = $true; Motivo = '' } }
    if ($auto.Count) { Save-Settings $settings }
    [void](Stop-GameMode)
    $tweaks = @(Get-TweakChanges | ForEach-Object { $_.Id })
    if ($tweaks.Count) { Undo-Tweaks $tweaks $progress; Add-TweakRejection $tweaks }
    $off = @(Get-OffPrograms | ForEach-Object { $_.Id })
    if ($off.Count) { Enable-Programs $off $progress }
    $items = @((Get-Settings).ArranqueApagado | Where-Object { $_ })
    if ($items.Count) {
        if ($progress) { $progress.Texto = 'Volviendo a encender el arranque…' }
        $errors = @{}; $shared = @($items | Where-Object { $_.Admin })
        $change = { param($item, $index) @{ Indice = $index; Tipo = $item.Tipo; Ruta = $item.Ruta; Valor = $item.Valor; Encender = $true } }
        foreach ($item in @($items | Where-Object { -not $_.Admin })) { try { Set-StartupItem (& $change $item 0) '' } catch { $errors[$item.Nombre] = $_.Exception.Message } }
        if ($shared.Count) {
            $list = @(for ($i = 0; $i -lt $shared.Count; $i++) { & $change $shared[$i] $i }); $answers = @()
            try { $answers = @(Invoke-ElevatedRemoval $list 'Set-StartupItem') } catch { }
            for ($i = 0; $i -lt $shared.Count; $i++) { $answer = @($answers | Where-Object { [int]$_.Indice -eq $i })[0]; if (-not $answer) { $errors[$shared[$i].Nombre] = 'no diste permiso' } elseif ($answer.Error) { $errors[$shared[$i].Nombre] = [string]$answer.Error } }
        }
        foreach ($item in $items) { [pscustomobject]@{ Nombre = $item.Nombre; Ok = -not $errors[$item.Nombre]; Motivo = [string]$errors[$item.Nombre] } }
        $settings = Get-Settings; $settings.ArranqueApagado = @($items | Where-Object { $errors[$_.Nombre] }); Save-Settings $settings
        Write-CleanupLog 'Arranque encendido' "$($items.Count - $errors.Count) programas, al volver todo como estaba" 0 ''
    }
}

# ---------------------------------------------------------------- Todo junto

# Solo lo que se mira sin salir a internet. $internet: el último resultado, si la persona lo pidió.
function Get-Diagnosis($internet = $null) {
    $row = { param($id, $name, $state, $result, $detail, $button, $data) [pscustomobject]@{ Id = $id; Nombre = $name; Estado = $state; Resultado = $result; Detalle = $detail; Boton = $button; Datos = $data } }
    $spikes = @(Get-Spikes); $top = Get-SpikeSummary $spikes
    if ($top) {
        $what = @{ Procesador = 'el procesador'; Disco = 'el disco'; Memoria = 'la memoria'; Calor = 'la temperatura' }[$top.Que]
        & $row 'lenta' '¿Por qué anda lenta?' $(if ($top.Segundos -ge 120) { 'Mirar' } else { 'Bien' }) "$($top.Nombre) llevó $what al límite" "En los últimos 7 días, $($top.Nombre) tuvo $what al límite $(Format-Seconds $top.Segundos) en total, en $($top.Veces) $(if ($top.Veces -eq 1) { 'momento' } else { 'momentos' }). Solo cuento mientras estoy abierto." 'Ver cada momento' $spikes
    } else { & $row 'lenta' '¿Por qué anda lenta?' 'Bien' 'Sin momentos lentos en 7 días' 'Miro cada 10 segundos si el procesador, el disco o la memoria llegan al límite, y anoto qué programa fue. Solo cuento mientras estoy abierto.' '' $spikes }

    $boot = Get-StartupReport
    if ($boot) {
        $heavy = @($boot.Programas | Where-Object { $_.Cpu -ge 1 })[0]
        $detail = "La última vez, Windows quedó tranquilo $($boot.Segundos) segundos después de mostrar el escritorio.$(if ($heavy) { " El que más trabajó fue $($heavy.Nombre), con $('{0:0.#}' -f $heavy.Cpu) s de procesador." })"
        $detail += $(if ($null -ne $boot.Antes) { " Los primeros arranques que medí tardaban $($boot.Antes) s y los últimos, $($boot.Ahora) s." } else { ' Con seis arranques medidos te muestro si mejoró.' })
        & $row 'arranque' 'Arranque' $(if ($boot.Segundos -gt 60) { 'Mirar' } else { 'Bien' }) "Tranquila en $($boot.Segundos) s" $detail 'Ver qué demora' $boot
    } else { & $row 'arranque' 'Arranque' 'Info' 'Todavía sin medir' 'Lo mido cuando prendés la PC, si arranco con Windows (piloto automático). Después te digo cuánto tarda y qué programa la demora.' '' $null }

    $effect = Get-ChangeEffect
    if ($effect -and $effect.Veredicto -ne 'SinAntes') {
        $count = @($effect.Cambios).Count; $what = if ($count -eq 1) { "el cambio «$($effect.Cambios[0].Nombre)»" } else { "los $count cambios" }
        $result = switch ($effect.Veredicto) { 'Mejor' { "El arranque bajó de $($effect.Antes) a $($effect.Ahora) s" } 'Peor' { "El arranque subió de $($effect.Antes) a $($effect.Ahora) s" } 'Igual' { "El arranque tarda lo mismo: $($effect.Ahora) s" } default { "Te lo digo en $($effect.Faltan) $(if ($effect.Faltan -eq 1) { 'arranque' } else { 'arranques' }) más" } }
        $detail = switch ($effect.Veredicto) {
            'Falta' { 'Comparo cuánto tarda en quedar tranquila la PC antes y después de lo que cambiaste con la app. Necesito tres arranques de cada lado.' }
            'Igual' { "Comparé los arranques de antes y de después de $what. La diferencia es tan chica que no se nota. Un cambio también puede servir para otra cosa, como la memoria o los juegos." }
            'Peor' { "Comparé los arranques de antes y de después de $what. Puede ser por eso o por algo que instalaste en esos días: mirá qué demora en «Arranque»." }
            default { "Comparé los arranques de antes y de después de $what. En esos días pudieron cambiar otras cosas, como una actualización de Windows." }
        }
        $state = switch ($effect.Veredicto) { 'Mejor' { 'Bien' } 'Peor' { 'Mirar' } default { 'Info' } }
        # El arranque no cambió pero la memoria sí: eso es lo que hay para contar.
        if ($effect.Veredicto -eq 'Igual' -and $effect.Memoria -and $effect.Memoria.Veredicto -eq 'Mejor') { $state = 'Bien'; $result = "Usa $(Format-Size ([long]($effect.Memoria.Antes - $effect.Memoria.Ahora))) menos de memoria"; $detail = "Comparé los arranques de antes y de después de $what. El arranque tarda lo mismo: $($effect.Ahora) s." }
        $extras = @(Format-EffectExtras $effect)
        & $row 'efecto' '¿Sirvieron los cambios?' $state $result (@($detail) + $extras -join ' ') 'Ver los cambios' $effect
    }

    $tests = @(Get-FpsTests); $saved = Read-Json $fpsFile @{}
    $missed = if ($saved.Motivos -is [hashtable]) { $name = @($saved.Motivos.Keys | Sort-Object { $saved.Motivos[$_].Fecha } -Descending)[0]; if ($name) { [pscustomobject]@{ Nombre = $name; Texto = (Get-FpsNote $name $saved (Get-Settings) $false).Texto } } }
    if ($tests.Count) { & $row 'fps' 'FPS antes y después' 'Info' "$($tests[0].Nombre): $([int]$tests[0].Sin) → $([int]$tests[0].Con) FPS" (Format-FpsResult $tests[0]) 'Medir un juego' $tests }
    elseif ($missed) { & $row 'fps' 'FPS antes y después' 'Info' "No pude medir $($missed.Nombre)" $missed.Texto 'Medir un juego' $tests }
    else { & $row 'fps' 'FPS antes y después' 'Info' 'Todavía sin medir' 'Compara los FPS de un juego con y sin modo juego, en la misma partida, para que veas si sirve. Con el modo juego activado lo mido solo la primera vez que jugás a algo, si Windows no pide permiso.' 'Medir un juego' $tests }

    if ($internet) {
        $verdict = Get-InternetVerdict $internet
        & $row 'internet' 'Internet' $verdict.Estado $verdict.Texto $(if ($internet.Conectado) { "Al módem: $([int]$internet.Modem.Average) ms. Afuera: $([int]$internet.Afuera.Average) ms. $($internet.Consejo)" } else { 'Revisá el cable o el wifi, y reiniciá el módem.' }) 'Probar de nuevo' $internet
    } else { & $row 'internet' 'Internet' 'Info' 'Tocá para probar' 'Mido la respuesta del módem y de internet, comparo servidores DNS y te muestro los cortes y qué programas usaron la conexión.' 'Probar la conexión' $null }

    $cards = @([HeatProbe]::Cards()); $limit = [HeatProbe]::CpuLimit(); $hot = @($cards | Sort-Object Celsius -Descending)[0]; $past = @($spikes | Where-Object { $_.Que -eq 'Calor' })
    $heat = Get-HeatReport; $rise = if ($heat) { [int]$heat.Subio } else { 0 }
    $state = if (($hot -and $hot.Celsius -ge 88) -or $past.Count -or $rise -ge 6) { 'Mirar' } else { 'Bien' }
    $result = if ($rise -ge 6) { "Al jugar calienta $rise °C más que antes" } elseif ($hot) { "Placa de video a $([int]$hot.Celsius) °C" } elseif ($limit -lt 90) { "Procesador frenado al $limit %" } else { 'Sin frenos por calor' }
    $detail = $(if ($limit -lt 90) { "Ahora Windows deja el procesador al $limit % de su velocidad: puede ser calor, batería o el plan de energía. " } else { 'Windows no está frenando el procesador. ' }) +
        $(if ($past.Count) { "La placa de video pasó los 88 °C $($past.Count) $(if ($past.Count -eq 1) { 'vez' } else { 'veces' }) en 7 días: limpiá los ventiladores y dejale aire. " }) +
        $(if ($rise -ge 6) { 'Suele ser polvo en los ventiladores o pasta térmica gastada. ' }) + 'Los grados del procesador se ven en Rendimiento, «Ventiladores», instalando su lector.'
    & $row 'calor' 'Temperatura' $state $result $detail $(if ($heat) { 'Ver la historia' } else { '' }) $heat

    $video = @(Get-VideoCards); $old = @($video | Where-Object { $_.Viejo })[0]; $first = @($video)[0]
    if ($old) { & $row 'video' 'Controlador de video' 'Mirar' $(if ($old.Basico) { 'Falta el controlador de la placa' } else { "Tiene $([int]($old.Dias / 30)) meses" }) "$($old.Nombre), versión $($old.Version). Bajá el nuevo de la página oficial de $($old.Marca): suele mejorar juegos y arreglar cuelgues." 'Abrir la página oficial' $old }
    elseif ($first) { & $row 'video' 'Controlador de video' 'Bien' "Al día: tiene $([Math]::Max(0, $first.Dias)) días" "$($first.Nombre), versión $($first.Version)." '' $first }

    $crashes = @(Get-CrashReport); $blue = @($crashes | Where-Object { $_.Tipo -eq 'Pantalla azul' }).Count; $cut = @($crashes | Where-Object { $_.Tipo -eq 'Se apagó de golpe' }).Count; $apps = @($crashes | Where-Object { $_.Tipo -in 'Se cerró', 'No respondió' })
    $repeat = @($apps | Where-Object { $_.Veces -ge 3 })[0]; $screen = @($crashes | Where-Object { $_.Tipo -eq 'Video' })[0]
    $result = if ($blue) { "$blue $(if ($blue -eq 1) { 'pantalla azul' } else { 'pantallas azules' })" } elseif ($cut) { "Se apagó de golpe $cut $(if ($cut -eq 1) { 'vez' } else { 'veces' })" } elseif ($screen) { 'Se colgó la placa de video' } elseif ($repeat) { "$($repeat.Nombre) se cerró $($repeat.Veces) veces" } elseif ($apps.Count) { 'Solo fallas sueltas' } else { 'Sin fallas en 30 días' }
    $worst = @($crashes)[0]
    & $row 'cuelgues' 'Cuelgues y pantallas azules' $(if ($blue) { 'Mal' } elseif ($cut -or $screen -or $repeat) { 'Mirar' } else { 'Bien' }) $result $(if ($worst) { "Lo más importante de los últimos 30 días: $($worst.Nombre). $($worst.Texto)" } else { 'Windows no anotó pantallas azules, apagones ni programas que se cerraran solos.' }) $(if ($crashes.Count) { 'Ver el detalle' } else { '' }) $crashes

    $battery = Get-BatteryReport
    if ($battery) { & $row 'bateria' 'Batería' $(if ($battery.Salud -lt 70) { 'Mirar' } else { 'Bien' }) "Guarda el $($battery.Salud) % de cuando era nueva" "$(if ($battery.Ciclos) { "Tuvo $($battery.Ciclos) cargas completas. " })$(if ($battery.Salud -lt 70) { 'Ya dura bastante menos: pensá en cambiarla. ' })Lo que más la gasta es el brillo y los programas que trabajan de fondo." 'Ver qué la gasta' $battery }
}
