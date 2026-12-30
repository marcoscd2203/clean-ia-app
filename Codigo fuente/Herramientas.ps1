# Herramientas de la 2.16: qué cambió Windows al actualizarse, memoria que no para de crecer, qué conviene mejorar,
# apps que vienen con Windows, ping por región, si un juego corre en esta PC y el resultado para compartir.
# Se carga después de Diagnostico.ps1; lo de bajo nivel está en Herramientas.cs.

$buildFile = Join-Path $dataFolder 'windows.json'
$bundledFile = Join-Path $dataFolder 'apps-windows.json'

# ---------------------------------------------------------------- Lo que Windows vuelve a cambiar al actualizarse

function Get-WindowsBuild {
    $key = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    "$($key.CurrentBuild).$($key.UBR)"
}

# Ajustes puestos por la app que ya no están como los dejó.
function Get-DriftedTweaks { @(Get-TweakChanges | Where-Object { @($_.Valores | Where-Object { -not (Test-TweakKept $_) }).Count } | ForEach-Object { [string]$_.Id }) }

# Mientras Windows sigue igual, lo distinto lo cambiaste vos y se respeta. Si justo después de una actualización aparece algo más distinto, fue Windows.
# Devuelve lo nuevo una sola vez, para avisar; queda anotado hasta que lo resuelvas.
function Watch-WindowsUpdate([string]$build = (Get-WindowsBuild)) {
    $saved = Read-Json $buildFile @{}
    $now = @(Get-DriftedTweaks)
    $waiting = @($saved.Pendientes | Where-Object { $_ })
    if (-not $saved.Compilacion) { Write-Json $buildFile @{ Compilacion = $build; Distintos = $now }; return }
    if ($saved.Compilacion -eq $build) {
        $pending = @($waiting | Where-Object { $_ -in $now })
        if ((@($saved.Distintos) -join '|') -ne ($now -join '|') -or $pending.Count -ne $waiting.Count) { $saved.Distintos = $now; $saved.Pendientes = $pending; Write-Json $buildFile $saved }
        return
    }
    # Defender, las actualizaciones y el núcleo no entran: bajar la seguridad se decide a mano cada vez.
    $known = @(Get-Tweaks | ForEach-Object { $_.Id })
    $changed = @($now | Where-Object { $_ -in $known -and ($_ -notin @($saved.Distintos) -or $_ -in $waiting) })
    Write-Json $buildFile @{ Compilacion = $build; Distintos = $now; Pendientes = $changed; Fecha = (Get-Date).ToString('o') }
    if ($changed.Count) { [pscustomobject]@{ Cuantos = $changed.Count } }
}

function Get-WindowsDrift {
    $saved = Read-Json $buildFile @{}
    $ids = @($saved.Pendientes | Where-Object { $_ })
    $drifted = @(if ($ids.Count) { Get-DriftedTweaks })
    [pscustomobject]@{ Fecha = $(if ($saved.Fecha) { [DateTime]::Parse($saved.Fecha) }); Ajustes = @(if ($drifted.Count) { Get-Tweaks $null $ids | Where-Object { $_.Id -in $ids -and $_.Id -in $drifted -and @($_.Pendientes).Count } }) }
}

function Clear-WindowsDrift { $saved = Read-Json $buildFile @{}; $saved.Pendientes = @(); Write-Json $buildFile $saved }

# ---------------------------------------------------------------- Memoria que crece sin parar

function Get-LeakReport {
    foreach ($leak in [LeakWatch]::Current()) {
        [pscustomobject]@{ Proceso = $leak.Name; Nombre = Get-FileTitle $leak.Path $leak.Name; Ruta = $leak.Path; Antes = [long]$leak.From; Ahora = [long]$leak.Now; Horas = $leak.Hours
                           Cerrable = [bool]$leak.Path -and -not $leak.Path.StartsWith($windowsPrefix, [StringComparison]::OrdinalIgnoreCase) }
    }
}

# Lo cierra como si tocaras la X y lo vuelve a abrir. Si tiene algo sin guardar, pregunta y queda abierto.
function Restart-Program($program, $progress) {
    if (-not $program.Cerrable) { return [pscustomobject]@{ Nombre = $program.Nombre; Ok = $false; Motivo = 'es de Windows: reiniciá la PC' } }
    $state = Close-App @{ Nombre = $program.Nombre; Proceso = "^$([regex]::Escape($program.Proceso))$" } $progress
    if (-not $state.Cerrada) { if ($state.Cierre) { $state.Cierre.Dispose() }; return [pscustomobject]@{ Nombre = $program.Nombre; Ok = $false; Motivo = $state.Motivo } }
    $failed = @(Open-App $state $progress)
    Write-CleanupLog 'Programa reiniciado' $program.Nombre 0 'su memoria no paraba de crecer'
    [pscustomobject]@{ Nombre = $program.Nombre; Ok = -not $failed.Count; Motivo = $(if ($failed.Count) { 'lo cerré, pero no se volvió a abrir solo' } else { '' }) }
}

# ---------------------------------------------------------------- Potencia aproximada de placas y procesadores

# Puntos de rendimiento, redondeados: sirven para ordenar, no para comparar al detalle.
$cardPoints = @{
    gt710 = 650; gt730 = 800; gt1030 = 2500; gtx460 = 2600; gtx550ti = 1600; gtx560 = 3000; gtx570 = 3600; gtx580 = 4300; gtx650 = 1800; gtx650ti = 2600; gtx660 = 4000; gtx660ti = 4500; gtx670 = 5300; gtx680 = 5600
    gtx750 = 3300; gtx750ti = 3900; gtx760 = 4800; gtx770 = 6000; gtx780 = 8000; gtx780ti = 9200; gtx950 = 5400; gtx960 = 6000; gtx970 = 9600; gtx980 = 11200; gtx980ti = 13800
    gtx1050 = 5000; gtx1050ti = 6300; gtx1060 = 9900; gtx1070 = 13500; gtx1070ti = 14500; gtx1080 = 15400; gtx1080ti = 18300; gtx1630 = 4700; gtx1650 = 7800; gtx1650super = 10000; gtx1660 = 11700; gtx1660super = 12700; gtx1660ti = 12900
    rtx2050 = 8000; rtx2060 = 14000; rtx2060super = 16400; rtx2070 = 16000; rtx2070super = 18100; rtx2080 = 18700; rtx2080super = 19500; rtx2080ti = 21800
    rtx3050 = 12800; rtx3060 = 17000; rtx3060ti = 20400; rtx3070 = 22300; rtx3070ti = 23500; rtx3080 = 25100; rtx3080ti = 27000; rtx3090 = 26800; rtx3090ti = 29500
    rtx4050 = 17500; rtx4060 = 19700; rtx4060ti = 22700; rtx4070 = 26900; rtx4070super = 30000; rtx4070ti = 31700; rtx4070tisuper = 32000; rtx4080 = 34600; rtx4080super = 34500; rtx4090 = 38400
    rtx5050 = 17000; rtx5060 = 20900; rtx5060ti = 22700; rtx5070 = 28700; rtx5070ti = 32700; rtx5080 = 36000; rtx5090 = 39500
    hd7750 = 1600; hd7770 = 2100; hd7850 = 3900; hd7870 = 4500; hd7950 = 4600; hd7970 = 5400; r7260x = 3100; r7360 = 3200; r7370 = 4300; r9270 = 4500; r9270x = 4900; r9280 = 5300; r9280x = 6000; r9290 = 8000; r9290x = 8500; r9380 = 6100; r9380x = 6400; r9390 = 8700; r9390x = 9200
    rx460 = 4100; rx470 = 7900; rx480 = 8700; rx550 = 2700; rx560 = 3700; rx570 = 7000; rx580 = 8900; rx590 = 9500; vega56 = 13300; vega64 = 14500; vega8 = 1900; vega11 = 2200; rx5500xt = 9000; rx5600xt = 13800; rx5700 = 14700; rx5700xt = 16900
    rx6400 = 7600; rx6500xt = 9300; rx6600 = 14800; rx6600xt = 16200; rx6650xt = 17000; rx6700 = 17000; rx6700xt = 19700; rx6750xt = 20500; rx6800 = 22300; rx6800xt = 25200; rx6900xt = 27000; rx6950xt = 28300
    rx7600 = 16800; rx7600xt = 17300; rx7700xt = 21000; rx7800xt = 23500; rx7900gre = 26500; rx7900xt = 28500; rx7900xtx = 31000; rx9060xt = 20500; rx9070 = 26500; rx9070xt = 27000; radeon680m = 5500; radeon780m = 6600
    arca380 = 6300; arca580 = 11500; arca750 = 13000; arca770 = 13900; arcb570 = 14000; arcb580 = 15600; hd4000 = 400; hd4600 = 650; hd520 = 850; hd530 = 950; hd620 = 950; hd630 = 1250; uhd620 = 1100; uhd630 = 1250; uhd770 = 1700; uhd = 1200; iris = 2700; radeongraphics = 2400
}

# Todas las placas que nombra un texto, con sus puntos.
function Find-Cards([string]$text) {
    $text = ($text -replace '[®™©]|\(R\)|\(TM\)', '').ToLowerInvariant()
    $found = New-Object Collections.Generic.List[object]
    $add = { param($key, $factor = 1.0) if ($cardPoints.ContainsKey($key)) { $found.Add([pscustomobject]@{ Clave = $key; Puntos = [int]($cardPoints[$key] * $factor) }) } }
    $laptop = if ($text -match 'laptop|mobile|notebook|max-q') { 0.8 } else { 1.0 }
    foreach ($m in [regex]::Matches($text, '\b(gtx|rtx|gt)\s*-?(\d{3,4})(?:\s*(ti super|ti|super)\b|(m)\b)?')) { & $add "$($m.Groups[1].Value)$($m.Groups[2].Value)$($m.Groups[3].Value -replace ' ', '')" $(if ($m.Groups[4].Success) { 0.5 } else { $laptop }) }
    foreach ($m in [regex]::Matches($text, '\brx\s*-?(\d{3,4})\s*(xtx|xt|gre)?\b')) { & $add "rx$($m.Groups[1].Value)$($m.Groups[2].Value)" $laptop }
    foreach ($m in [regex]::Matches($text, '\bvega\s*(56|64|8|11)\b')) { & $add "vega$($m.Groups[1].Value)" }
    foreach ($m in [regex]::Matches($text, '\br([79])\s*-?(\d{3})(x)?\b')) { & $add "r$($m.Groups[1].Value)$($m.Groups[2].Value)$($m.Groups[3].Value)" }
    foreach ($m in [regex]::Matches($text, '\bhd\s*(7\d{3})\b')) { & $add "hd$($m.Groups[1].Value)" }
    foreach ($m in [regex]::Matches($text, '\barc\s*([ab]\d{3})(m)?\b')) { & $add "arc$($m.Groups[1].Value)" $(if ($m.Groups[2].Success) { 0.8 } else { 1.0 }) }
    foreach ($m in [regex]::Matches($text, '\b(u?hd)\s*(?:graphics)?\s*(4000|4600|520|530|620|630|770)\b')) { & $add "$($m.Groups[1].Value)$($m.Groups[2].Value)" }
    if (-not $found.Count) {
        if ($text -match '\b(680m|780m)\b') { & $add "radeon$($Matches[1])" } elseif ($text -match '\biris\b') { & $add 'iris' } elseif ($text -match '\buhd\b') { & $add 'uhd' } elseif ($text -match '^\s*(amd\s+)?radeon\s+graphics') { & $add 'radeongraphics' }
    }
    $found
}

$intelPoints = @{
    3 = @{ 1 = 1800; 2 = 1900; 3 = 2300; 4 = 3400; 5 = 3400; 6 = 4200; 7 = 4300; 8 = 6200; 9 = 6700; 10 = 8800; 11 = 9000; 12 = 14000; 13 = 14700; 14 = 15500 }
    5 = @{ 1 = 2500; 2 = 4000; 3 = 4700; 4 = 5300; 5 = 5400; 6 = 6200; 7 = 6500; 8 = 9300; 9 = 9600; 10 = 12300; 11 = 17000; 12 = 19500; 13 = 25000; 14 = 26000 }
    7 = @{ 1 = 3000; 2 = 5300; 3 = 6400; 4 = 7200; 5 = 7600; 6 = 8000; 7 = 8600; 8 = 13000; 9 = 14500; 10 = 17000; 11 = 21000; 12 = 31000; 13 = 38000; 14 = 43000 }
    9 = @{ 9 = 18500; 10 = 22500; 11 = 25000; 12 = 41000; 13 = 55000; 14 = 57000 }
}
$ryzenPoints = @{
    3 = @{ 1 = 6900; 2 = 7300; 3 = 11700; 4 = 11000; 5 = 13000; 7 = 15000; 8 = 17000 }
    5 = @{ 1 = 12500; 2 = 13200; 3 = 17800; 4 = 16000; 5 = 21900; 7 = 27000; 8 = 25000; 9 = 30000 }
    7 = @{ 1 = 15300; 2 = 17500; 3 = 23000; 4 = 20000; 5 = 28000; 7 = 35500; 8 = 31000; 9 = 37000 }
    9 = @{ 3 = 35000; 5 = 42000; 7 = 58000; 9 = 60000 }
}
function Find-Processors([string]$text) {
    $text = ($text -replace '[®™©]|\(R\)|\(TM\)', ' ').ToLowerInvariant()
    foreach ($m in [regex]::Matches($text, '\bi([3579])[\s-]*(\d{3,5})([a-z]\w*)?')) {
        $number = $m.Groups[2].Value; $tail = $m.Groups[3].Value
        # i5-1135G7 y i7-1260P son de la 11 y la 12, no de la 1.
        $generation = if ($number.Length -eq 3) { 1 } elseif ($number.Length -eq 5 -or $number -match '^1[0-4]') { [int]$number.Substring(0, 2) } else { [int]$number.Substring(0, 1) }
        $points = $intelPoints[[int]$m.Groups[1].Value][$generation]
        if ($points) { [pscustomobject]@{ Nombre = "i$($m.Groups[1].Value)-$number$($tail.ToUpper())"; Puntos = [int]($points * $(if ($tail -match '^[uyg]') { 0.6 } elseif ($tail -match '^[hpm]') { 0.85 } else { 1.0 })) } }
    }
    foreach ($m in [regex]::Matches($text, '\bryzen\s*(?:threadripper|([3579]))[\s-]*(?:pro\s*)?(\d)(\d{3})([a-z]\w*)?')) {
        $points = if ($m.Groups[1].Success) { $ryzenPoints[[int]$m.Groups[1].Value][[int]$m.Groups[2].Value] } else { 30000 }
        if ($points) { [pscustomobject]@{ Nombre = "Ryzen $($m.Groups[1].Value) $($m.Groups[2].Value)$($m.Groups[3].Value)$($m.Groups[4].Value.ToUpper())"; Puntos = [int]($points * $(if ($m.Groups[4].Value -match '^u') { 0.7 } else { 1.0 })) } }
    }
    foreach ($m in [regex]::Matches($text, '\bfx[\s-]*([4689])\d{3}')) { [pscustomobject]@{ Nombre = $m.Value.ToUpper(); Puntos = @{ '4' = 3000; '6' = 4200; '8' = 5900; '9' = 6500 }[$m.Groups[1].Value] } }
    foreach ($m in [regex]::Matches($text, '\bultra\s*([579])\s*(?:processor\s*)?(\d{3})([a-z]*)')) { [pscustomobject]@{ Nombre = "Core Ultra $($m.Groups[1].Value) $($m.Groups[2].Value)"; Puntos = [int](@{ '5' = 40000; '7' = 52000; '9' = 60000 }[$m.Groups[1].Value] * $(if ($m.Groups[3].Value -match '^k') { 1.0 } else { 0.55 })) } }
    if ($text -match '\bcore\s*2\s*quad') { [pscustomobject]@{ Nombre = 'Core 2 Quad'; Puntos = 2300 } } elseif ($text -match '\bcore\s*2\s*duo') { [pscustomobject]@{ Nombre = 'Core 2 Duo'; Puntos = 1200 } }
}

function Get-Hardware {
    $cpu = @(try { Get-CimInstance Win32_Processor -Property Name -ErrorAction Stop } catch { })[0]
    $cards = @(try { Get-CimInstance Win32_VideoController -ErrorAction Stop | Where-Object { $_.PNPDeviceID -match '(?i)VEN_(10DE|1002|8086)' } } catch { })
    $best = @($cards | ForEach-Object { [pscustomobject]@{ Nombre = [string]$_.Name; Puntos = [int](@(Find-Cards $_.Name | Sort-Object Puntos -Descending)[0].Puntos) } } | Sort-Object Puntos -Descending)[0]
    $sticks = @(try { Get-CimInstance Win32_PhysicalMemory -ErrorAction Stop } catch { })
    $slots = [int](@(try { Get-CimInstance Win32_PhysicalMemoryArray -ErrorAction Stop } catch { }) | Measure-Object MemoryDevices -Sum).Sum
    $ram = [long]($sticks | Measure-Object Capacity -Sum).Sum
    if (-not $ram) { $ram = [long](Get-CimInstance Win32_OperatingSystem).TotalVisibleMemorySize * 1KB }
    @{ Procesador = ([string]$cpu.Name).Trim(); PuntosProcesador = [int](@(Find-Processors $cpu.Name)[0].Puntos); Placa = [string]$best.Nombre; PuntosPlaca = [int]$best.Puntos
       Ram = [int][Math]::Round($ram / 1GB); Modulos = $sticks.Count; Ranuras = $slots; Windows = [int](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').CurrentBuild
       Libre = [long](@([IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq 'Fixed' -and $_.IsReady }) | Measure-Object AvailableFreeSpace -Maximum).Maximum }
}

# ---------------------------------------------------------------- ¿Qué me conviene mejorar?

function Get-UpgradeFacts {
    $facts = Get-Hardware; $pc = Get-PcProfile; $spikes = @(Get-Spikes); $drive = New-Object IO.DriveInfo($systemRoot)
    $time = { param($kind) [int](($spikes | Where-Object { $_.Que -eq $kind } | Measure-Object Segundos -Sum).Sum) }
    $facts.Memoria = [SlowWatch]::MemoryLoad(); $facts.PicosMemoria = & $time 'Memoria'; $facts.PicosProcesador = & $time 'Procesador'
    $facts.Disco = $pc.SistemaEn; $facts.DiscoLibre = [int](100 * $drive.AvailableFreeSpace / [Math]::Max(1L, $drive.TotalSize)); $facts.Portatil = [bool]$pc.Portatil
    $facts.Juega = 'juegos' -in @((Get-Settings).Usos); $test = @(Get-FpsTests)[0]
    $facts.Fps = $(if ($test) { [int]$test.Con } else { 0 }); $facts.Juego = $(if ($test) { [string]$test.Nombre } else { '' })
    $facts
}

# Primero lo que conviene cambiar. Si no hace falta gastar, lo dice.
function Get-UpgradeAdvice($facts = (Get-UpgradeFacts)) {
    $row = { param($part, $state, $what, $why) [pscustomobject]@{ Pieza = $part; Estado = $state; Que = $what; Porque = $why } }
    $rows = @(
        if ($facts.Disco -eq 'Disco rígido') { & $row 'Disco' 'Conviene' 'Pasar Windows a un SSD' 'Windows está en un disco rígido. Es el cambio que más se nota: prende y abre programas varias veces más rápido.' }
        elseif ($facts.DiscoLibre -lt 10) { & $row 'Disco' 'Conviene' 'Un SSD más grande' "Al disco de Windows le queda $($facts.DiscoLibre) % libre. Antes de comprar, probá con Limpieza." }
        else { & $row 'Disco' 'Está bien' 'No hace falta' "$(if ($facts.Disco -eq 'SSD') { 'Windows ya está en un SSD' } else { 'No veo problemas con el disco' }). Le queda $($facts.DiscoLibre) % libre." }

        $spare = $facts.Ranuras - $facts.Modulos
        $slots = if ($spare -gt 0 -and $facts.Modulos) { if ($spare -eq 1) { ' Según Windows, queda 1 ranura libre.' } else { " Según Windows, quedan $spare ranuras libres." } } else { '' }
        if ($facts.Ram -le 8) { & $row 'Memoria' 'Conviene' 'Llegar a 16 GB' "Tenés $($facts.Ram) GB y ahora se usa el $($facts.Memoria) %. Con poca memoria, Windows usa el disco y todo se frena.$slots" }
        elseif ($facts.PicosMemoria -ge 600 -or $facts.Memoria -ge 90) { & $row 'Memoria' 'Conviene' "Sumar memoria a los $($facts.Ram) GB que tenés" "Estuvo casi llena $(Format-Seconds $facts.PicosMemoria) en 7 días. Fijate antes en «¿Por qué anda lenta?» si es un solo programa.$slots" }
        else { & $row 'Memoria' 'Está bien' 'No hace falta' "Tenés $($facts.Ram) GB y ahora se usa el $($facts.Memoria) %." }

        if (-not $facts.Juega) { & $row 'Placa de video' 'Está bien' 'No hace falta' 'Para internet y oficina alcanza cualquiera. En Optimizar no marcaste que la usás para jugar.' }
        elseif ($facts.Fps -ge 60) { & $row 'Placa de video' 'Está bien' 'No hace falta' "$($facts.Juego) te anda a $($facts.Fps) FPS." }
        elseif ($facts.Fps) { & $row 'Placa de video' 'Conviene' 'Una placa más potente' "$($facts.Juego) te anda a $($facts.Fps) FPS. Antes de comprar, probá bajar sombras y resolución." }
        elseif ($facts.PuntosPlaca -and $facts.PuntosPlaca -lt 6000) { & $row 'Placa de video' 'Conviene' $(if ($facts.Portatil) { 'En una portátil no se puede cambiar' } else { 'Una placa más potente, si jugás a juegos nuevos' }) "$($facts.Placa) alcanza para juegos livianos o de hace años." }
        elseif ($facts.PuntosPlaca -ge 12000) { & $row 'Placa de video' 'Está bien' 'No hace falta' "$($facts.Placa) corre casi todo en 1080p." }
        else { & $row 'Placa de video' 'Falta medir' 'Medí los FPS de un juego' "Con eso te digo si tu placa te queda corta.$(if ($facts.Placa) { " Tenés $($facts.Placa)." })" }

        if ($facts.PuntosProcesador -and $facts.PuntosProcesador -lt 4500) { & $row 'Procesador' 'Conviene' $(if ($facts.Portatil) { 'En una portátil no se puede cambiar' } else { 'Uno más nuevo, después de lo demás' }) "$($facts.Procesador) ya tiene varios años. Casi siempre obliga a cambiar también la placa madre y la memoria: dejalo para el final." }
        elseif ($facts.PicosProcesador -ge 1800) { & $row 'Procesador' 'Falta medir' 'Mirá primero qué lo ocupa' "Estuvo al límite $(Format-Seconds $facts.PicosProcesador) en 7 días. En «¿Por qué anda lenta?» ves qué programa fue: suele alcanzar con quitarlo." }
        else { & $row 'Procesador' 'Está bien' 'No hace falta' "$($facts.Procesador) no pasa mucho tiempo al límite." }
    )
    foreach ($level in 'Conviene', 'Falta medir', 'Está bien') { $rows | Where-Object { $_.Estado -eq $level } }
}

# ---------------------------------------------------------------- ¿Mi PC corre este juego?

function Get-SteamJson([string]$path) {
    $client = New-WebClient
    try { $client.Encoding = [Text.Encoding]::UTF8; ConvertFrom-Json $client.DownloadString("https://store.steampowered.com/api/$path") } finally { $client.Dispose() }
}

function Find-SteamGames([string]$name) {
    $answer = Get-SteamJson "storesearch/?term=$([Uri]::EscapeDataString($name))&cc=US&l=english"
    @($answer.items | Where-Object { $_.type -eq 'app' -and $_.platforms.windows } | Select-Object -First 8 | ForEach-Object { [pscustomobject]@{ Id = [int]$_.id; Nombre = [string]$_.name } })
}

# De la ficha de Steam a los datos que se comparan.
function ConvertFrom-Requirements([string]$html) {
    $text = [Net.WebUtility]::HtmlDecode(($html -replace '(?i)<br\s*/?>|</li>|</p>', "`n" -replace '<[^>]+>', ''))
    $data = @{}
    foreach ($line in $text -split "`n") {
        if ($line -notmatch '^\s*([A-Za-z ]+?)\s*:\s*(\S.*)$') { continue }
        $label = $Matches[1]; $value = $Matches[2].Trim()
        $key = switch -Regex ($label) { '^(Processor|CPU)' { 'Procesador'; break } '^((System )?Memory|RAM)' { 'Memoria'; break } '^(Graphics|Video)' { 'Placa'; break } '^(Storage|Hard (Drive|Disk))' { 'Disco'; break } '^(OS|Operating System|Supported OS)' { 'Windows'; break } default { '' } }
        if ($key -and -not $data[$key]) { $data[$key] = $value }
    }
    $data
}

function ConvertTo-Gigabytes([string]$text) {
    if ($text -notmatch '(\d+(?:[.,]\d+)?)\s*(TB|GB|MB)') { return 0.0 }
    $number = [double]::Parse(($Matches[1] -replace ',', '.'), [Globalization.CultureInfo]::InvariantCulture)
    switch ($Matches[2].ToUpper()) { 'TB' { $number * 1024 } 'MB' { $number / 1024 } default { $number } }
}

# $true si llega, $false si no, $null si no se puede saber. Entre placas parecidas la diferencia no se nota: se perdona un 8 %.
function Compare-Need([double]$mine, [double]$need) { if ($need -and $mine) { $mine -ge 0.92 * $need } }

function Compare-Requirements($pc, $minimum, $recommended) {
    # «Placa A o placa B»: alcanza con cualquiera, así que cuenta la más floja de las que nombra.
    $least = { param($found) [double](@($found | Where-Object { $_ }) | Measure-Object Puntos -Minimum).Minimum }
    $clean = { param($text) ([string]$text) -replace '[®™©]|\(R\)|\(TM\)', '' }
    $new = $pc.Windows -ge 22000
    $parts = @(
        @{ Pieza = 'Procesador'; Dato = 'Procesador'; Mio = $pc.Procesador; Tengo = [double]$pc.PuntosProcesador; Pide = { param($text) & $least (Find-Processors $text) } }
        @{ Pieza = 'Placa de video'; Dato = 'Placa'; Mio = $pc.Placa; Tengo = [double]$pc.PuntosPlaca; Pide = { param($text) $need = & $least (Find-Cards $text); if (-not $need -and $text -match '(?i)directx|shader model') { 1000.0 } else { $need } } }
        @{ Pieza = 'Memoria'; Dato = 'Memoria'; Mio = "$($pc.Ram) GB"; Tengo = [double]$pc.Ram; Pide = { param($text) ConvertTo-Gigabytes $text } }
        @{ Pieza = 'Disco'; Dato = 'Disco'; Mio = "$(Format-Size $pc.Libre) libres"; Tengo = [double]($pc.Libre / 1GB); Pide = { param($text) ConvertTo-Gigabytes $text } }
        @{ Pieza = 'Windows'; Dato = 'Windows'; Mio = $(if ($new) { 'Windows 11' } else { 'Windows 10' }); Tengo = $(if ($new) { 11.0 } else { 10.0 }); Pide = { param($text) if ($text -match '(?i)\b(7|8|8\.1|10|XP|Vista)\b') { 9.0 } elseif ($text -match '\b11\b') { 12.0 } else { 0.0 } } }
    )
    foreach ($part in $parts) {
        $low = [string]$minimum[$part.Dato]; $high = [string]$recommended[$part.Dato]
        if (-not $low -and -not $high) { continue }
        $a = if ($low) { Compare-Need $part.Tengo (& $part.Pide $low) }; $b = if ($high) { Compare-Need $part.Tengo (& $part.Pide $high) }
        # 12 × 0,92 da 11,04: Windows 11 se compara derecho.
        if ($part.Pieza -eq 'Windows' -and $new) { $a = if ($low) { $true }; $b = if ($high) { $true } }
        $state = if ($a -eq $false) { 'No llega' } elseif ($b) { 'Le sobra' } elseif ($a) { 'Alcanza' } else { 'No lo sé' }
        if ($part.Pieza -in 'Disco', 'Windows' -and $state -eq 'Le sobra') { $state = 'Alcanza' }
        [pscustomobject]@{ Pieza = $part.Pieza; Mio = & $clean $part.Mio; Minimo = & $clean $low; Recomendado = & $clean $high; Estado = $state }
    }
}

function Get-GameVerdict($rows, [bool]$recommended) {
    $power = @($rows | Where-Object { $_.Pieza -in 'Procesador', 'Placa de video', 'Memoria' }); $bad = @($rows | Where-Object { $_.Estado -eq 'No llega' }); $unknown = @($power | Where-Object { $_.Estado -eq 'No lo sé' })
    $names = { param($list) @($list | ForEach-Object { [Idioma]::T($_.Pieza).ToLower() }) -join ', ' }
    if (-not $power.Count) { return @{ Estado = 'Info'; Texto = 'Este juego no publica requisitos que pueda comparar.' } }
    if ($bad.Count) { return @{ Estado = 'Mal'; Texto = "No llega al mínimo. Lo que falta: $(& $names $bad)." } }
    if ($unknown.Count) { return @{ Estado = 'Info'; Texto = "Lo demás alcanza, pero esto no lo pude comparar: $(& $names $unknown)." } }
    if ($recommended -and -not @($power | Where-Object { $_.Estado -ne 'Le sobra' }).Count) { return @{ Estado = 'Bien'; Texto = 'Sí, y llega a lo recomendado: debería andar bien.' } }
    if ($recommended) { return @{ Estado = 'Bien'; Texto = 'Sí, pero no llega a todo lo recomendado: quizás tengas que bajar la calidad.' } }
    @{ Estado = 'Bien'; Texto = 'Sí, llega al mínimo que pide. El juego no dice qué recomienda.' }
}

function Get-GameCheck([int]$id, [string]$name, $progress) {
    if ($progress) { $progress.Texto = 'Leyendo qué pide el juego…' }
    $answer = (Get-SteamJson "appdetails?appids=$id&l=english&filters=basic")."$id"
    if (-not $answer.success) { throw 'Steam no me dio la ficha de ese juego. Probá de nuevo en un rato.' }
    $needs = $answer.data.pc_requirements
    $minimum = ConvertFrom-Requirements ([string]$needs.minimum); $recommended = ConvertFrom-Requirements ([string]$needs.recommended)
    $rows = @(Compare-Requirements (Get-Hardware) $minimum $recommended)
    [pscustomobject]@{ Nombre = $name; Filas = $rows; Veredicto = Get-GameVerdict $rows ($recommended.Count -gt 0) }
}

# ---------------------------------------------------------------- Ping por región

# Centros de datos de Amazon: muchos juegos en línea tienen ahí sus servidores, y los demás suelen estar en las mismas zonas.
$pingRegions = @(@('Brasil (São Paulo)', 'sa-east-1'), @('Estados Unidos, este', 'us-east-1'), @('Estados Unidos, oeste', 'us-west-2'), @('México', 'mx-central-1'), @('España', 'eu-south-2'), @('Alemania', 'eu-central-1'), @('Japón', 'ap-northeast-1'), @('Australia', 'ap-southeast-2'))

function Get-PingWord([double]$ms) { if ($ms -lt 0) { 'No contestó' } elseif ($ms -le 40) { 'Excelente' } elseif ($ms -le 80) { 'Bien' } elseif ($ms -le 130) { 'Se nota' } else { 'Muy lejos' } }

# Windows no dice sin permisos cuánta red usa cada programa: se mira quién tiene conexiones abiertas y movió datos a la par.
function Select-NetworkBusy([long]$bytes, [double]$seconds, $before, $now, [int[]]$connected) {
    $rate = $bytes / [Math]::Max(0.1, $seconds)
    if ($rate -lt 250KB) { return [pscustomobject]@{ PorSegundo = [long]$rate; Programas = @() } }
    $moved = @{}; $sample = @{}
    foreach ($id in $connected) {
        $use = $now[$id]; $old = $before[$id]; if (-not $use -or -not $old -or $id -eq $PID) { continue }
        $moved[$use.Name] = [long]$moved[$use.Name] + [Math]::Max(0L, ($use.Read + $use.Written + $use.Other) - ($old.Read + $old.Written + $old.Other)); $sample[$use.Name] = $id
    }
    [pscustomobject]@{ PorSegundo = [long]$rate; Programas = @($moved.Keys | Where-Object { $moved[$_] -ge 0.25 * $bytes } | Sort-Object { -$moved[$_] } | Select-Object -First 3 | ForEach-Object { Get-FileTitle ([GameBooster]::PathOf($sample[$_])) $_ }) }
}

function Get-RegionReport($progress) {
    if ($progress) { $progress.Texto = 'Mirando si algo está usando la conexión…' }
    $before = [ProgramUse]::All(); $start = [RegionProbe]::Traffic(); $clock = [Diagnostics.Stopwatch]::StartNew()
    Start-Sleep -Milliseconds 2000
    $busy = Select-NetworkBusy ([RegionProbe]::Traffic() - $start) $clock.Elapsed.TotalSeconds $before ([ProgramUse]::All()) ([RegionProbe]::Connected())
    if ($progress) { $progress.Total = $pingRegions.Count }
    $rows = @(for ($i = 0; $i -lt $pingRegions.Count; $i++) {
        if ($progress) { $progress.Texto = "Midiendo hasta $($pingRegions[$i][0])…"; $progress.Hecho = $i }
        $ms = [RegionProbe]::Connect("dynamodb.$($pingRegions[$i][1]).amazonaws.com", 443, 4)
        [pscustomobject]@{ Region = $pingRegions[$i][0]; Ms = $ms; Estado = Get-PingWord $ms }
    })
    [pscustomobject]@{ Regiones = @($rows | Sort-Object { if ($_.Ms -lt 0) { 99999 } else { $_.Ms } }); Uso = $busy }
}

# ---------------------------------------------------------------- Apps que vienen con Windows

# Solo las que nada más necesita, con su lugar en la Microsoft Store para volver. Paquete, nombre, qué se pierde y código de la Store.
$bundledApps = @(
    @('Microsoft.BingNews', 'Noticias', 'Las noticias de Microsoft. No afecta a los navegadores.', '9WZDNCRFHVFW'),
    @('Microsoft.BingWeather', 'El Tiempo', 'La app del pronóstico.', '9WZDNCRFJ3Q2'),
    @('Microsoft.GetHelp', 'Obtener ayuda', 'La ayuda de Microsoft. Algunos solucionadores de problemas de Configuración la usan.', '9PKDZBMV1H3T'),
    @('Microsoft.Getstarted', 'Sugerencias', 'Los consejos para aprender a usar Windows.', '9WZDNCRDTBJJ'),
    @('Microsoft.MicrosoftSolitaireCollection', 'Solitario', 'Los juegos de cartas de Microsoft.', '9WZDNCRFHWD2'),
    @('Microsoft.MicrosoftOfficeHub', 'Microsoft 365', 'El acceso a Office. Word, Excel y los demás siguen instalados.', '9WZDNCRD29V9'),
    @('Microsoft.People', 'Contactos', 'La agenda de contactos vieja.', '9NBLGGH10PG8'),
    @('Microsoft.Todos', 'Microsoft To Do', 'Las listas de tareas. Quedan guardadas en tu cuenta de Microsoft.', '9NBLGGH5R558'),
    @('Microsoft.WindowsFeedbackHub', 'Centro de opiniones', 'Mandarle quejas y sugerencias a Microsoft.', '9NBLGGH4R32N'),
    @('Microsoft.WindowsMaps', 'Mapas', 'Los mapas de Microsoft.', '9WZDNCRDTBVB'),
    @('Clipchamp.Clipchamp', 'Clipchamp', 'El editor de videos.', '9P1J8S7CCWWT'),
    @('Microsoft.PowerAutomateDesktop', 'Power Automate', 'Automatizar tareas repetitivas.', '9NFTCH6J7FHV'),
    @('Microsoft.ZuneVideo', 'Películas y TV', 'El reproductor de videos viejo.', '9WZDNCRFJ3P2'),
    @('Microsoft.Microsoft3DViewer', 'Visor 3D', 'Abrir modelos 3D.', '9NBLGGH42THS'),
    @('Microsoft.MSPaint', 'Paint 3D', 'El Paint para dibujar en 3D. El Paint común queda.', '9NBLGGH5FV99'),
    @('Microsoft.YourPhone', 'Enlace Móvil', 'Ver las fotos, los mensajes y las llamadas del celular en la PC.', '9NMPJ99VJBWV'),
    @('MicrosoftCorporationII.MicrosoftFamily', 'Family Safety', 'El control de las cuentas de los chicos. Si la usás, no la quites.', '9PDJDJS743XF'),
    @('Microsoft.OutlookForWindows', 'Outlook nuevo', 'El correo. Si lo leés ahí, no la quites.', '9NRX63209R7B'),
    @('Microsoft.Copilot', 'Copilot', 'El asistente de Microsoft.', '9NHT9RB2F4HD'),
    @('7EE7776C.LinkedInforWindows', 'LinkedIn', 'El acceso a LinkedIn.', '9WZDNCRFJ4Q7'),
    @('MicrosoftCorporationII.QuickAssist', 'Asistencia rápida', 'Dejar que otra persona maneje tu PC para ayudarte.', '9P7BP5VNWKX5')
)

function Get-BundledApps($packages = $null) {
    if ($null -eq $packages) { $packages = @(Get-AppxPackage -ErrorAction Stop) }
    $gone = @((Read-Json $bundledFile @{}).Quitadas | Where-Object { $_ })
    foreach ($app in $bundledApps) {
        $package = @($packages | Where-Object { $_.Name -eq $app[0] -and -not $_.NonRemovable })[0]
        $old = @($gone | Where-Object { $_.Paquete -eq $app[0] })[0]
        if (-not $package -and -not $old) { continue }
        [pscustomobject]@{ Paquete = $app[0]; Nombre = $app[1]; Que = $app[2]; Tienda = $app[3]; Instalada = [bool]$package; Completo = [string]$package.PackageFullName; Familia = $(if ($package) { [string]$package.PackageFamilyName } else { [string]$old.Familia }) }
    }
}

# Quita o vuelve a poner. Es solo para tu cuenta: no pide permiso de administrador.
function Switch-BundledApps([string[]]$names, $progress) {
    $apps = @(Get-BundledApps | Where-Object { $_.Paquete -in $names }); $index = 0
    foreach ($app in $apps) {
        if ($progress) { $progress.Total = $apps.Count; $progress.Hecho = $index++; $progress.Texto = $(if ($app.Instalada) { "Quitando $($app.Nombre)…" } else { "Volviendo a instalar $($app.Nombre)…" }) }
        $reason = ''; $store = $false
        $saved = @((Read-Json $bundledFile @{}).Quitadas | Where-Object { $_ -and $_.Paquete -ne $app.Paquete })
        try {
            if ($app.Instalada) {
                Remove-AppxPackage -Package $app.Completo -ErrorAction Stop
                Write-Json $bundledFile @{ Quitadas = @($saved) + @{ Paquete = $app.Paquete; Familia = $app.Familia; Fecha = (Get-Date).ToString('o') } }
                Write-CleanupLog 'App de Windows quitada' $app.Nombre 0 ''
            } else {
                # Si Windows todavía guarda los archivos, vuelve al instante; si no, se baja de la Store.
                try { Add-AppxPackage -RegisterByFamilyName -MainPackage $app.Familia -ErrorAction Stop } catch { $store = $true }
                if (-not $store) { Write-Json $bundledFile @{ Quitadas = $saved }; Write-CleanupLog 'App de Windows de vuelta' $app.Nombre 0 '' }
            }
        } catch { $reason = 'Windows no lo permitió' }
        [pscustomobject]@{ Nombre = $app.Nombre; Quitada = $app.Instalada; Ok = -not $reason -and -not $store; Motivo = $reason; Tienda = $(if ($store) { $app.Tienda } else { '' }) }
    }
}

# ---------------------------------------------------------------- Resultado para compartir

function Get-ShareResults {
    $freed = [long]0; foreach ($record in (Get-History).Liberado) { $freed += [long]$record.Bytes }
    if ($freed -ge 100MB) { [pscustomobject]@{ Numero = Format-Size $freed; Texto = 'liberados en el disco' } }
    $boot = Get-StartupReport
    if ($boot -and $null -ne $boot.Antes -and $boot.Antes - $boot.Ahora -ge 3) { [pscustomobject]@{ Numero = "$($boot.Antes - $boot.Ahora) s"; Texto = 'menos para terminar de prender' } }
    # Menos de 3 % de diferencia no cuenta como mejora: igual que en Diagnóstico.
    $best = @(Get-FpsTests | Where-Object { $_.Con -ge 1.03 * $_.Sin -and $_.Con - $_.Sin -ge 1 } | Sort-Object { $_.Con - $_.Sin } -Descending)[0]
    if ($best) { [pscustomobject]@{ Numero = "+$([int]($best.Con - $best.Sin)) FPS"; Texto = "en $($best.Nombre)" } }
}

# ---------------------------------------------------------------- Renglones para Diagnóstico

function Get-ToolDiagnosis {
    $row = { param($id, $name, $state, $result, $detail, $button, $data) [pscustomobject]@{ Id = $id; Nombre = $name; Estado = $state; Resultado = $result; Detalle = $detail; Boton = $button; Datos = $data } }
    [void](Watch-WindowsUpdate)
    $drift = Get-WindowsDrift; $count = $drift.Ajustes.Count
    if ($count) { & $row 'windows' 'Después de actualizar Windows' 'Mirar' $(if ($count -eq 1) { 'Windows cambió 1 ajuste tuyo' } else { "Windows cambió $count ajustes tuyos" }) "Después de la última actualización, esto ya no está como lo dejé: $(@($drift.Ajustes | ForEach-Object { $_.Nombre }) -join ', ')." 'Ver qué cambió' $drift }
    else { & $row 'windows' 'Después de actualizar Windows' 'Bien' 'Tus ajustes siguen como los dejaste' 'Después de cada actualización de Windows reviso los ajustes que hice, porque a veces los vuelve atrás. Si pasa, te aviso.' '' $null }

    $leaks = @(Get-LeakReport)
    if ($leaks.Count) { & $row 'fuga' 'Memoria que no para de crecer' 'Mirar' "$($leaks[0].Nombre) ya usa $(Format-Size $leaks[0].Ahora)" "Hace $($leaks[0].Horas) horas usaba $(Format-Size $leaks[0].Antes) y no paró de crecer. Reiniciarlo la libera; actualizarlo suele arreglarlo." 'Ver y reiniciar' $leaks }
    else { & $row 'fuga' 'Memoria que no para de crecer' 'Bien' 'Ningún programa sospechoso' 'Miro si algún programa pide cada vez más memoria durante horas y no la devuelve. Solo cuento mientras estoy abierto.' '' $null }

    $limits = @(Get-HiddenLimits); $slow = @($limits | Where-Object { $_.Estado -eq 'Mirar' })
    if ($slow.Count) { & $row 'frenos' 'Frenos ocultos' 'Mirar' $slow[0].Que $slow[0].Arreglo 'Ver qué revisé' $limits }
    elseif ($limits.Count) { & $row 'frenos' 'Frenos ocultos' 'Bien' 'Tu equipo trabaja a su velocidad' 'Miro si la memoria, el procesador o el monitor están por debajo de lo que pueden dar.' 'Ver qué revisé' $limits }

    $advice = @(Get-UpgradeAdvice); $first = @($advice | Where-Object { $_.Estado -eq 'Conviene' })[0]
    & $row 'mejorar' '¿Qué me conviene mejorar?' 'Info' $(if ($first) { $first.Que } else { 'No hace falta gastar' }) $(if ($first) { $first.Porque } else { 'Por lo que medí, ninguna pieza te está frenando.' }) 'Ver pieza por pieza' $advice
}
