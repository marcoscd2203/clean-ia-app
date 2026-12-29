# Aplicaciones instaladas: cuánto se usan, cuáles conviene desinstalar y cómo quitarlas sin dejar restos.
# Se carga después de Motor.ps1 y usa sus funciones (ajustes, cuarentena, registro de limpieza).

$usageFile = Join-Path $dataFolder 'uso.json'
$backupFolder = Join-Path $dataFolder 'respaldos'
$minInstalledDays = 14
$unusedAppDays = 30

# Nombres que no identifican a ningún programa: nunca alcanzan para decir que una carpeta es suya.
$genericTokens = 'app','apps','application','aplicacion','bin','lib','data','datos','common','commonfiles','client','cliente','core',
    'desktop','escritorio','games','game','juegos','google','microsoft','windows','nvidia','nvidiacorporation','intel','amd','apple','adobe',
    'launcher','install','installer','instalador','setup','uninstall','update','updater','program','programs','programfiles','programas','software','tools','temp','tmp','cache',
    'logs','config','packages','packagecache','system','sistema','user','users','usuario','public','release','current','latest','x64','x86','win64','win32','dist','build',
    'python','java','node','steam','steamapps','steamlibrary','epicgames','classes','clients','policies','wow6432node','registeredapplications','odbc','khronos','default','test','prueba'

# ---------------------------------------------------------------- Qué se puede tocar

# Estas funciones también corren con permisos de administrador (ver Invoke-ElevatedRemoval),
# así que no dependen de nada más que de sí mismas.

# Una carpeta o archivo que puede ser de una sola app: nunca una carpeta del sistema, del usuario ni una que las contenga.
function Test-AppPath([string]$path) {
    if (-not $path) { return $false }
    try {
        if (-not [IO.Path]::IsPathRooted($path) -or $path.StartsWith('\\') -or $path -notmatch '^[A-Za-z]:\\') { return $false }
        $full = [IO.Path]::GetFullPath($path).TrimEnd('\')
    } catch { return $false }
    $root = [IO.Path]::GetPathRoot($full)
    if ($full.Length -le $root.Length) { return $false }
    $system = [IO.Directory]::GetParent([Environment]::SystemDirectory).FullName
    $drive = [IO.Path]::GetPathRoot($system)
    $local = [Environment]::GetFolderPath('LocalApplicationData'); $roaming = [Environment]::GetFolderPath('ApplicationData')
    $data = [Environment]::GetFolderPath('CommonApplicationData'); $profile_ = [Environment]::GetFolderPath('UserProfile')
    # Adentro de estas no se toca nada.
    foreach ($closed in @($system, "$drive`Recovery", "$data\Package Cache", "$local\Packages", "$env:ProgramFiles\WindowsApps", "$env:ProgramFiles\Windows Defender")) {
        if (($full + '\').StartsWith($closed.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) { return $false }
    }
    # Estas, y cualquiera que las contenga, tampoco.
    $shared = @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:CommonProgramFiles, ${env:CommonProgramFiles(x86)}, $data, "$data\Microsoft",
        "$data\Microsoft\Windows\Start Menu\Programs\Startup", $local, "$local\Programs", "$local\Microsoft", "$local\Temp", "$local`Low", "$local\LimpiadorIA",
        $roaming, "$roaming\Microsoft", "$roaming\Microsoft\Windows\Start Menu\Programs\Startup", $profile_, "$drive`Users\Public\Desktop",
        "$root`Program Files", "$root`Program Files (x86)", "$root`Users", "$root`Games", "$root`Juegos", "$root`SteamLibrary\steamapps\common", "$root`XboxGames") +
        @('DesktopDirectory', 'MyDocuments', 'MyPictures', 'MyVideos', 'MyMusic', 'CommonDocuments' | ForEach-Object { [Environment]::GetFolderPath($_) })
    foreach ($entry in $shared) {
        if ($entry -and ($entry.TrimEnd('\') + '\').StartsWith($full + '\', [StringComparison]::OrdinalIgnoreCase)) { return $false }
    }
    # Una carpeta con un proyecto adentro es trabajo del usuario aunque comparta lugar con la app.
    foreach ($mark in '.git', '.svn', '.hg', '.claude') { if ([IO.Directory]::Exists("$full\$mark") -or [IO.File]::Exists("$full\$mark")) { return $false } }
    # Ni enlaces: lo que cuelga de ellos está en otro lado.
    for ($part = $full; $part; $part = [IO.Path]::GetDirectoryName($part)) {
        if (([IO.File]::Exists($part) -or [IO.Directory]::Exists($part)) -and ([IO.File]::GetAttributes($part) -band [IO.FileAttributes]::ReparsePoint)) { return $false }
    }
    return $true
}

# Cierra lo que corre desde una carpeta y la mueve. Si alguien tiene abierto un archivo (el Explorador suele retener una
# extensión), la mueve archivo por archivo, que Windows sí permite. O se va entera o queda como estaba.
function Move-InUse([string]$from, [string]$to) {
    if (-not (Test-AppPath $from)) { throw 'Ruta no permitida.' }
    $ours = { param($process) try { $file = $process.MainModule.FileName; $file -eq $from -or $file.StartsWith("$from\", [StringComparison]::OrdinalIgnoreCase) } catch { $false } }
    for ($try = 0; $try -lt 3; $try++) {
        $closed = 0
        foreach ($process in [Diagnostics.Process]::GetProcesses()) {
            try { if ($process.Id -ne $PID -and (& $ours $process)) { $process.Kill(); [void]$process.WaitForExit(5000); $closed++ } } catch { } finally { $process.Dispose() }
        }
        if (-not $closed) { break }
    }
    if ([IO.File]::Exists($from)) { [IO.File]::Move($from, $to); return }
    try { [IO.Directory]::Move($from, $to); return }
    catch {
        $cause = if ($_.Exception.InnerException) { $_.Exception.InnerException } else { $_.Exception }
        # Sin permisos no se prueba archivo por archivo: se vuelve a intentar como administrador.
        if ($cause -is [UnauthorizedAccessException] -or $cause -is [IO.DirectoryNotFoundException]) { throw $cause }
    }
    $moved = New-Object Collections.Generic.List[object]
    $folders = New-Object Collections.Generic.List[string]
    $pending = New-Object Collections.Generic.Queue[string]
    $pending.Enqueue($from)
    try {
        while ($pending.Count) {
            $folder = $pending.Dequeue(); $folders.Add($folder)
            $target = $to + $folder.Substring($from.Length)
            [void][IO.Directory]::CreateDirectory($target)
            foreach ($entry in [IO.Directory]::GetFileSystemEntries($folder)) {
                $attributes = [IO.File]::GetAttributes($entry)
                $isFolder = $attributes -band [IO.FileAttributes]::Directory
                # A un enlace no se entra: se mueve el enlace.
                if ($isFolder -and -not ($attributes -band [IO.FileAttributes]::ReparsePoint)) { $pending.Enqueue($entry); continue }
                $place = Join-Path $target ([IO.Path]::GetFileName($entry))
                try { if ($isFolder) { [IO.Directory]::Move($entry, $place) } else { [IO.File]::Move($entry, $place) } }
                catch { throw "Otro programa está usando $([IO.Path]::GetFileName($entry))." }
                $moved.Add(@($entry, $place, [bool]$isFolder))
            }
        }
    } catch {
        $problem = $_.Exception.Message
        foreach ($pair in $moved) { try { if ($pair[2]) { [IO.Directory]::Move($pair[1], $pair[0]) } else { [IO.File]::Move($pair[1], $pair[0]) } } catch { $problem += " No pude devolver $($pair[0]): quedó en $($pair[1])." } }
        for ($i = $folders.Count - 1; $i -ge 0; $i--) { try { [IO.Directory]::Delete($to + $folders[$i].Substring($from.Length)) } catch { } }
        throw $problem
    }
    # Ya está vacía. Si el Explorador la está mostrando puede quedar la carpeta sola, sin nada adentro.
    for ($i = $folders.Count - 1; $i -ge 0; $i--) { try { [IO.Directory]::Delete($folders[$i]) } catch { } }
}

# Una clave del registro que puede ser de una sola app.
function Test-AppKey([string]$key) {
    if ($key -notmatch '^(HKCU|HKLM)\\(.+)$') { return $false }
    $sub = $Matches[2].TrimEnd('\')
    if ($sub -match '\\\\|[\*\?]') { return $false }
    if ($sub -match '^SOFTWARE\\(WOW6432Node\\)?Microsoft\\Windows\\CurrentVersion\\(Uninstall|App Paths)\\[^\\]+$') { return $true }
    if ($sub -match '^SOFTWARE\\(WOW6432Node\\)?Classes\\(WOW6432Node\\)?(CLSID|Applications)\\[^\\]+$') { return $true }
    # La ficha de un solo producto en Windows Installer.
    if ($sub -match '^SOFTWARE\\(Classes|Microsoft)\\Installer\\(Products|Features)\\[0-9A-F]{32}$') { return $true }
    if ($sub -match '^SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Installer\\UserData\\S-1-5-[\d-]+\\Products\\[0-9A-F]{32}$') { return $true }
    if ($sub -match '^SOFTWARE\\(WOW6432Node\\)?Classes\\(?!(CLSID|Applications|WOW6432Node|Interface|TypeLib|AppID|Directory|Folder|Drive|AllFilesystemObjects|Local Settings|exefile|lnkfile|txtfile|batfile|cmdfile|regfile|Unknown)$)[A-Za-z0-9][^\\]*$') { return $true }
    if ($sub -match '^SOFTWARE\\(WOW6432Node\\)?(?!(Microsoft|Classes|Policies|Clients|WOW6432Node|RegisteredApplications|ODBC|Khronos|Intel|OpenSSH|Windows|DefaultUserEnvironment|AppDataLow)(\\|$))[^\\]+(\\[^\\]+)?$') { return $true }
    return $false
}

# Quita un resto. Los archivos se mueven a la cuarentena; lo del registro se borra (antes se guardó una copia).
function Remove-LeftoverItem($item, [string]$owner) {
    $hive = if ($item.Ruta -like 'HKLM*') { [Microsoft.Win32.Registry]::LocalMachine } else { [Microsoft.Win32.Registry]::CurrentUser }
    $sub = $item.Ruta -replace '^HK(LM|CU)\\', ''
    switch ($item.Tipo) {
        { $_ -in 'Carpeta', 'Archivo' } {
            if (-not (Test-AppPath $item.Ruta)) { throw 'Ruta no permitida.' }
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($item.Destino))
            if ($item.Forzar) { Move-InUse $item.Ruta.TrimEnd('\') $item.Destino }
            elseif ([IO.File]::Exists($item.Ruta)) { [IO.File]::Move($item.Ruta, $item.Destino) }
            elseif ([IO.Directory]::Exists($item.Ruta)) { [IO.Directory]::Move($item.Ruta, $item.Destino) }
            if ($owner) {
                # Lo que era de administrador pasa al usuario, para que la cuarentena lo pueda borrar o restaurar.
                & "$env:SystemRoot\System32\icacls.exe" $item.Destino /setowner "*$owner" /T /C /L /Q 2>&1 | Out-Null
                & "$env:SystemRoot\System32\icacls.exe" $item.Destino /reset /T /C /L /Q 2>&1 | Out-Null
            }
            # La carpeta de la empresa, si quedó vacía, también sobra.
            $parent = [IO.Path]::GetDirectoryName($item.Ruta)
            $grand = [IO.Path]::GetDirectoryName($parent)
            if ($grand -and (Test-AppPath $parent) -and -not (Test-AppPath $grand) -and $grand.Length -gt 3 -and
                [IO.Directory]::Exists($parent) -and -not [IO.Directory]::GetFileSystemEntries($parent).Count) { [IO.Directory]::Delete($parent) }
        }
        'Clave' {
            if (-not (Test-AppKey $item.Ruta)) { throw 'Clave no permitida.' }
            $hive.DeleteSubKeyTree($sub, $false)
            $parent = $sub.Substring(0, $sub.LastIndexOf('\'))
            if ($parent -match '^SOFTWARE\\(WOW6432Node\\)?[^\\]+$' -and (Test-AppKey ($item.Ruta.Substring(0, 5) + $parent))) {
                $left = $hive.OpenSubKey($parent)
                if ($left) { $empty = -not $left.SubKeyCount -and -not $left.ValueCount; $left.Dispose(); if ($empty) { $hive.DeleteSubKey($parent, $false) } }
            }
        }
        'Valor' {
            $key = $hive.OpenSubKey($sub, $true)
            if ($key) { try { $key.DeleteValue($item.Valor, $false) } finally { $key.Dispose() } }
        }
        'Path' {
            $key = $hive.OpenSubKey($sub, $true)
            if ($key) {
                try {
                    $text = [string]$key.GetValue('Path', '', 'DoNotExpandEnvironmentNames')
                    $kept = @($text -split ';' | Where-Object { $_ -and $_ -ne $item.Valor }) -join ';'
                    if ($kept -ne $text) { $key.SetValue('Path', $kept, $key.GetValueKind('Path')) }
                } finally { $key.Dispose() }
            }
        }
        'Tarea' {
            $cut = $item.Ruta.LastIndexOf('\')
            Unregister-ScheduledTask -TaskPath $item.Ruta.Substring(0, $cut + 1) -TaskName $item.Ruta.Substring($cut + 1) -Confirm:$false -ErrorAction Stop
        }
        'Servicio' {
            Stop-Service -Name $item.Ruta -Force -ErrorAction SilentlyContinue
            & "$env:SystemRoot\System32\sc.exe" delete $item.Ruta | Out-Null
            if ($LASTEXITCODE -notin 0, 1060, 1072) { throw "No se pudo quitar el servicio (código $LASTEXITCODE)." }
        }
        default { throw 'Tipo desconocido.' }
    }
}

# Vuelve a poner lo que Remove-LeftoverItem quitó. Solo agrega lo que falta: nunca pisa algo más nuevo.
function Restore-LeftoverItem($item, [string]$owner) {
    $hive = if ($item.Ruta -like 'HKLM*') { [Microsoft.Win32.Registry]::LocalMachine } else { [Microsoft.Win32.Registry]::CurrentUser }
    $sub = $item.Ruta -replace '^HK(LM|CU)\\', ''
    switch ($item.Tipo) {
        'Elemento' {
            if (-not (Test-AppPath $item.Ruta)) { throw 'Ruta no permitida.' }
            if ([IO.File]::Exists($item.Ruta) -or [IO.Directory]::Exists($item.Ruta)) { throw 'Ya existe algo en ese lugar.' }
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($item.Ruta))
            if ([IO.File]::Exists($item.Guardado)) { [IO.File]::Move($item.Guardado, $item.Ruta) } else { [IO.Directory]::Move($item.Guardado, $item.Ruta) }
            if ($owner) {
                & "$env:SystemRoot\System32\icacls.exe" $item.Ruta /setowner '*S-1-5-32-544' /T /C /L /Q 2>&1 | Out-Null
                & "$env:SystemRoot\System32\icacls.exe" $item.Ruta /reset /T /C /L /Q 2>&1 | Out-Null
            }
        }
        { $_ -in 'Clave', 'Servicio' } {
            if ($item.Tipo -eq 'Clave') { if (-not (Test-AppKey $item.Ruta)) { throw 'Clave no permitida.' }; $expected = $item.Ruta }
            else { if ($item.Ruta -notmatch '^[^\\/:*?"<>|]+$') { throw 'Servicio no permitido.' }; $expected = "HKLM\SYSTEM\CurrentControlSet\Services\$($item.Ruta)" }
            $expected = $expected -replace '^HKLM', 'HKEY_LOCAL_MACHINE' -replace '^HKCU', 'HKEY_CURRENT_USER'
            $bytes = [IO.File]::ReadAllBytes($item.Archivo)
            # La copia solo puede tocar esa clave: cualquier otra cosa adentro es que alguien la cambió.
            $reader = New-Object IO.StreamReader((New-Object IO.MemoryStream(,$bytes)), [Text.Encoding]::Unicode, $true)
            foreach ($line in ($reader.ReadToEnd() -split "`r?`n")) {
                if ($line -notmatch '^\s*\[') { continue }
                if (-not ($line.Trim().TrimEnd(']') + '\').StartsWith("[$expected\", [StringComparison]::OrdinalIgnoreCase)) { throw 'La copia del registro no es la que guardé.' }
            }
            $folder = if ($owner) { "$env:SystemRoot\Temp" } else { [IO.Path]::GetTempPath() }
            $copy = [IO.Path]::Combine($folder, "cia-$([guid]::NewGuid().ToString('N')).reg")
            [IO.File]::WriteAllBytes($copy, $bytes)
            try {
                $process = Start-Process -FilePath "$env:SystemRoot\System32\reg.exe" -ArgumentList ('import "{0}"' -f $copy) -WindowStyle Hidden -Wait -PassThru
                if ($process.ExitCode -ne 0) { throw 'Windows no pudo leer la copia del registro.' }
            } finally { [IO.File]::Delete($copy) }
        }
        'Valor' {
            $key = $hive.CreateSubKey($sub)
            try {
                if ($null -eq $key.GetValue($item.Valor)) {
                    $data = switch ($item.Clase) { 'DWord' { [int]$item.Dato } 'QWord' { [long]$item.Dato } 'Binary' { ,[Convert]::FromBase64String($item.Dato) } 'MultiString' { ,[string[]]@($item.Dato) } default { [string]$item.Dato } }
                    $key.SetValue($item.Valor, $data, [Microsoft.Win32.RegistryValueKind]$item.Clase)
                }
            } finally { $key.Dispose() }
        }
        'Path' {
            $key = $hive.OpenSubKey($sub, $true)
            if ($key) {
                try {
                    $parts = @(([string]$key.GetValue('Path', '', 'DoNotExpandEnvironmentNames')) -split ';' | Where-Object { $_ })
                    if ($parts -notcontains $item.Valor) { $key.SetValue('Path', ((@($parts) + $item.Valor) -join ';'), 'ExpandString') }
                } finally { $key.Dispose() }
            }
        }
        'Tarea' {
            $cut = $item.Ruta.LastIndexOf('\')
            [void](Register-ScheduledTask -TaskPath $item.Ruta.Substring(0, $cut + 1) -TaskName $item.Ruta.Substring($cut + 1) -Xml ([IO.File]::ReadAllText($item.Archivo)) -ErrorAction Stop)
        }
        default { throw 'Tipo desconocido.' }
    }
}

# Prende o apaga un programa que arranca con Windows, en el mismo lugar que usa el Administrador de tareas.
function Set-StartupItem($item, [string]$owner) {
    $hive = if ($item.Ruta -like 'HKLM*') { [Microsoft.Win32.Registry]::LocalMachine } else { [Microsoft.Win32.Registry]::CurrentUser }
    $sub = $item.Ruta -replace '^HK(LM|CU)\\', ''
    if ($item.Tipo -eq 'Store') {
        if ($item.Ruta -notmatch '^HKCU\\Software\\Classes\\Local Settings\\Software\\Microsoft\\Windows\\CurrentVersion\\AppModel\\SystemAppData\\[^\\]+\\[^\\]+$') { throw 'Clave no permitida.' }
        $key = $hive.OpenSubKey($sub, $true)
        if (-not $key) { throw 'Esa aplicación ya no está.' }
        try {
            $key.SetValue('State', $(if ($item.Encender) { 2 } else { 1 }), 'DWord')
            if ($item.Encender) { $key.SetValue('UserEnabledStartupOnce', 1, 'DWord') }
            else { $key.SetValue('LastDisabledTime', [int]([DateTime]::UtcNow - [DateTime]'1970-01-01').TotalSeconds, 'DWord') }
        } finally { $key.Dispose() }
        return
    }
    if ($sub -notmatch '^SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Explorer\\StartupApproved\\(Run|Run32|StartupFolder)$') { throw 'Clave no permitida.' }
    $data = New-Object byte[] 12
    if ($item.Encender) { $data[0] = 2 }
    else { $data[0] = 3; [BitConverter]::GetBytes([DateTime]::UtcNow.ToFileTimeUtc()).CopyTo($data, 4) }
    $key = $hive.CreateSubKey($sub)
    try { $key.SetValue($item.Valor, $data, 'Binary') } finally { $key.Dispose() }
}

# ---------------------------------------------------------------- Registro de uso

# Anota qué programas tienen una ventana abierta. Queda solo en esta PC.
# $seen: lo que vio el guardián de la bandeja, como @{ Fecha; Rutas }. Sin eso, mira ahora.
function Add-UsageSample([object[]]$seen = @()) {
    $data = Read-Json $usageFile @{}
    if ($data.Apps -isnot [hashtable]) { $data.Apps = @{} }
    if (-not $data.Desde) { $data.Desde = (Get-Date).ToString('o') }
    if (-not $seen.Count) {
        $seen = @(@{ Fecha = Get-Date; Rutas = @(foreach ($process in [Diagnostics.Process]::GetProcesses()) {
            try { if ($process.MainWindowHandle -ne [IntPtr]::Zero) { $process.MainModule.FileName } } catch { } finally { $process.Dispose() }
        }) })
    }
    foreach ($sample in $seen) {
        $today = $sample.Fecha.ToString('yyyy-MM-dd')
        foreach ($path in @($sample.Rutas)) {
            if (-not $path -or $path.StartsWith($windowsPrefix, [StringComparison]::OrdinalIgnoreCase)) { continue }
            $entry = $data.Apps[$path]
            if ($entry -isnot [hashtable]) { $entry = @{ Dias = 0; Muestras = 0; Ultimo = '' } }
            if (-not ([string]$entry.Ultimo).StartsWith($today)) { $entry.Dias = 1 + [int]$entry.Dias }
            $entry.Muestras = 1 + [int]$entry.Muestras
            $entry.Ultimo = $sample.Fecha.ToString('yyyy-MM-ddTHH:mm:ss')
            $data.Apps[$path] = $entry
        }
    }
    # Lo que no se ve hace más de un año ya no dice nada.
    $limit = (Get-Date).AddDays(-400)
    foreach ($path in @($data.Apps.Keys)) { try { if ([DateTime]::Parse($data.Apps[$path].Ultimo) -lt $limit) { $data.Apps.Remove($path) } } catch { $data.Apps.Remove($path) } }
    Write-Json $usageFile $data
}

function ConvertFrom-Rot13([string]$text) {
    $chars = $text.ToCharArray()
    for ($i = 0; $i -lt $chars.Length; $i++) {
        $c = [int]$chars[$i]
        if ($c -ge 65 -and $c -le 90) { $chars[$i] = [char](($c - 52) % 26 + 65) }
        elseif ($c -ge 97 -and $c -le 122) { $chars[$i] = [char](($c - 84) % 26 + 97) }
    }
    return New-Object string(,$chars)
}

function Expand-KnownFolder([string]$path) {
    $folders = @{
        '{6D809377-6AF0-444B-8957-A3773F02200E}' = $env:ProgramFiles; '{7C5A40EF-A0FB-4BFC-874A-C0F2E0B9FA8E}' = ${env:ProgramFiles(x86)}
        '{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}' = [Environment]::SystemDirectory; '{F38BF404-1D43-42F2-9305-67DE0B28FC23}' = $env:SystemRoot
        '{D65231B0-B2F1-4857-A4CE-A8E7C6EA7D27}' = "$env:SystemRoot\SysWOW64"
    }
    if ($path -match '^(\{[0-9A-Fa-f-]{36}\})(\\.*)$' -and $folders[$Matches[1].ToUpperInvariant()]) { return $folders[$Matches[1].ToUpperInvariant()] + $Matches[2] }
    return $path
}

# Todo lo que Windows y esta app saben sobre qué se abrió. Cada dato: Clave (ruta o identificador), Fecha y Veces.
# Veces solo se llena donde hay un contador; Fecha, donde hay un momento.
function Get-UsageRecords {
    $records = New-Object Collections.Generic.List[object]
    $since = $null
    # Último arranque de cada programa (Windows 11 22H2 o posterior). Las fechas están en UTC.
    try {
        $stream = New-Object IO.FileStream("$env:SystemRoot\appcompat\pca\PcaAppLaunchDic.txt", 'Open', 'Read', 'ReadWrite')
        $reader = New-Object IO.StreamReader($stream, $true)
        try { $lines = $reader.ReadToEnd() -split "`r?`n" } finally { $reader.Dispose() }
        foreach ($line in $lines) {
            $cut = $line.LastIndexOf('|')
            if ($cut -lt 1) { continue }
            $date = [DateTime]::MinValue
            if (-not [DateTime]::TryParse($line.Substring($cut + 1), [Globalization.CultureInfo]::InvariantCulture, 'AssumeUniversal', [ref]$date)) { continue }
            $records.Add([pscustomobject]@{ Clave = $line.Substring(0, $cut); Fecha = $date; Veces = 0 })
            if (-not $since -or $date -lt $since) { $since = $date }
        }
    } catch { }
    # Cuántas veces se pasó a cada ventana desde la barra de tareas.
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Software\Microsoft\Windows\CurrentVersion\Explorer\FeatureUsage\AppSwitched')
    if ($key) {
        foreach ($name in $key.GetValueNames()) { $records.Add([pscustomobject]@{ Clave = (Expand-KnownFolder $name); Fecha = $null; Veces = [int]$key.GetValue($name) }) }
        $key.Dispose()
    }
    # Contador del menú Inicio. Windows lo llena solo si está activado el seguimiento de inicio de aplicaciones.
    foreach ($guid in '{CEBFF5CD-ACE2-4F4F-9178-9926F41749EA}', '{F4E57C4B-2036-45F0-A9AB-443BCFE33D9F}') {
        $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey("Software\Microsoft\Windows\CurrentVersion\Explorer\UserAssist\$guid\Count")
        if (-not $key) { continue }
        foreach ($name in $key.GetValueNames()) {
            $bytes = $key.GetValue($name) -as [byte[]]
            if (-not $bytes -or $bytes.Length -lt 68) { continue }
            $ticks = [BitConverter]::ToInt64($bytes, 60)
            $plain = ConvertFrom-Rot13 $name
            if ($plain.StartsWith('UEME_')) { continue }
            $records.Add([pscustomobject]@{ Clave = (Expand-KnownFolder $plain); Fecha = $(if ($ticks -gt 0) { [DateTime]::FromFileTime($ticks) }); Veces = [BitConverter]::ToInt32($bytes, 4) })
        }
        $key.Dispose()
    }
    # Lo que anotó esta app.
    $own = Read-Json $usageFile @{}
    if ($own.Apps -is [hashtable]) {
        foreach ($path in $own.Apps.Keys) {
            try { $records.Add([pscustomobject]@{ Clave = $path; Fecha = [DateTime]::Parse($own.Apps[$path].Ultimo); Veces = [int]$own.Apps[$path].Dias }) } catch { }
        }
        if (-not $since -and $own.Desde) { $since = [DateTime]::Parse($own.Desde) }
    }
    return @{ Datos = $records; Desde = $since }
}

# Última partida de los juegos de Steam, por número de juego.
function Get-SteamPlayed {
    $played = @{}
    $steam = [string](Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
    if (-not $steam) { return $played }
    $libraries = @($steam.Replace('/', '\'))
    try { $libraries += @([regex]::Matches([IO.File]::ReadAllText("$steam\steamapps\libraryfolders.vdf"), '"path"\s+"([^"]+)"') | ForEach-Object { $_.Groups[1].Value.Replace('\\', '\') }) } catch { }
    foreach ($library in ($libraries | Select-Object -Unique)) {
        if (-not [IO.Directory]::Exists("$library\steamapps")) { continue }
        foreach ($file in [IO.Directory]::GetFiles("$library\steamapps", 'appmanifest_*.acf')) {
            try {
                $text = [IO.File]::ReadAllText($file)
                if ($text -match '"appid"\s+"(\d+)"') {
                    $id = $Matches[1]
                    $stamp = if ($text -match '"LastPlayed"\s+"(\d+)"') { [long]$Matches[1] } else { 0 }
                    $size = if ($text -match '"SizeOnDisk"\s+"(\d+)"') { [long]$Matches[1] } else { 0 }
                    $played[$id] = @{ Fecha = $(if ($stamp) { [DateTimeOffset]::FromUnixTimeSeconds($stamp).LocalDateTime }); Bytes = $size }
                }
            } catch { }
        }
    }
    return $played
}

# ---------------------------------------------------------------- Aplicaciones instaladas

function ConvertTo-AppToken([string]$text) {
    if (-not $text) { return '' }
    return (($text.Normalize('FormD') -replace '\p{Mn}', '').ToLowerInvariant() -replace '[^a-z0-9]', '')
}

# «VLC media player 3.0.24 (64-bit)» -> «VLC media player».
function Get-CleanAppName([string]$name) {
    $clean = $name -replace '\([^)]*\)', ' ' -replace '(?i)\b(versi[oó]n|version|v)?\s*\d+(\.\d+)+\S*', ' ' -replace '(?i)\b(x64|x86|64-bit|32-bit)\b', ' '
    $clean = ($clean -replace '\s+', ' ').Trim(' ', '-', '_')
    if ($clean) { return $clean } else { return $name.Trim() }
}

function Split-UninstallCommand([string]$command) {
    $command = [Environment]::ExpandEnvironmentVariables($command).Trim()
    if ($command -match '^"([^"]+)"\s*(.*)$') { return @{ Archivo = $Matches[1]; Argumentos = $Matches[2] } }
    if ($command -match '(?i)^(.+?\.(?:exe|cmd|bat))(?:\s+(.*))?$') { return @{ Archivo = $Matches[1]; Argumentos = [string]$Matches[2] } }
    return @{ Archivo = $command; Argumentos = '' }
}

function Resolve-AppFolder($values, $shortcuts, [string]$token) {
    $candidates = @()
    $location = ([string]$values.InstallLocation).Trim().Trim('"')
    if ($location) { $candidates += $(if ($location -match '\.exe$') { [IO.Path]::GetDirectoryName($location) } else { $location }) }
    $icon = ([string]$values.DisplayIcon) -replace ',\s*-?\d+$', ''
    $icon = $icon.Trim().Trim('"')
    if ($icon -match '(?i)\.(exe|ico)$') { try { $candidates += [IO.Path]::GetDirectoryName($icon) } catch { } }
    if ($shortcuts[$token]) { $candidates += [IO.Path]::GetDirectoryName($shortcuts[$token]) }
    $file = (Split-UninstallCommand ([string]$values.UninstallString)).Archivo
    if ($file -match '(?i)\.exe$' -and $file -notmatch '(?i)(msiexec|rundll32|steam)\.exe$') { try { $candidates += [IO.Path]::GetDirectoryName($file) } catch { } }
    foreach ($folder in $candidates) {
        try { $folder = [IO.Path]::GetFullPath($folder).TrimEnd('\') } catch { continue }
        # Con proyectos adentro sigue siendo su carpeta, aunque después no se limpie.
        if ($folder.Length -gt 3 -and [IO.Directory]::Exists($folder) -and -not $folder.StartsWith($windowsPrefix.TrimEnd('\'), [StringComparison]::OrdinalIgnoreCase) -and
            $folder -notmatch '(?i)\\(Package Cache|InstallShield Installation Information)(\\|$)' -and $folder -notmatch '(?i)\\Common Files(\\[^\\]+){0,2}$' -and
            $folder -notin $env:ProgramFiles, ${env:ProgramFiles(x86)}, $localAppData, "$localAppData\Programs", $roamingAppData, $userProfile, $env:ProgramData) { return $folder }
    }
    return $null
}

function Get-StartShortcuts {
    $map = @{}
    $shell = New-Object -ComObject WScript.Shell
    foreach ($root in @([Environment]::GetFolderPath('CommonPrograms'), [Environment]::GetFolderPath('Programs'))) {
        if (-not [IO.Directory]::Exists($root)) { continue }
        foreach ($file in @(Get-ChildItem -LiteralPath $root -Filter *.lnk -Recurse -File -ErrorAction SilentlyContinue)) {
            try {
                $target = $shell.CreateShortcut($file.FullName).TargetPath
                if ($target -match '(?i)\.exe$' -and $target -notmatch '(?i)(unins|uninstall|desinstal)') { $map[(ConvertTo-AppToken (Get-CleanAppName $file.BaseName))] = $target }
            } catch { }
        }
    }
    [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($shell)
    return $map
}

# Controladores, bibliotecas y herramientas sin ventana: otras cosas dependen de ellos y no tiene sentido medir su uso.
$componentPattern = '(?i)redistributable|\bruntime\b|\.net\b|\bsdk\b|driver|controlador|visual c\+\+|physx|build tools|framework|maintenance service|openal|gameinput|' +
    '\bjdk\b|openjdk|\bjre\b|java \d|python|add-?on|fonts|compatibility fix|update for|actualizaci[oó]n de seguridad|webview|edge update|visual studio installer|' +
    'xbox service|\bllvm\b|\bcmake\b|\bninja\b|programming language|github cli|^git$|nvidia (app|frameview)|virtualhid|chipset|realtek|intel\(r\)|amd software|microsoft edge|node\.js'

# Windows Installer guarda el ícono de cada producto con su código «empaquetado» (los grupos del GUID al revés).
function Get-MsiIcon([string]$code) {
    $hex = $code -replace '[{}-]', ''
    if ($hex -notmatch '^[0-9A-Fa-f]{32}$') { return $null }
    $packed = ''; $at = 0
    foreach ($size in 8, 4, 4, 2, 2, 2, 2, 2, 2, 2, 2) {
        $part = $hex.Substring($at, $size).ToCharArray(); [Array]::Reverse($part)
        $packed += -join $part; $at += $size
    }
    foreach ($hive in [Microsoft.Win32.Registry]::CurrentUser, [Microsoft.Win32.Registry]::LocalMachine) {
        foreach ($root in 'SOFTWARE\Classes\Installer\Products', 'SOFTWARE\Microsoft\Installer\Products') {
            $key = $hive.OpenSubKey("$root\$packed")
            if (-not $key) { continue }
            $icon = [string]$key.GetValue('ProductIcon'); $key.Dispose()
            if ($icon) { return $icon }
        }
    }
    return $null
}

# Componentes que traen el dibujo de un instalador cualquiera, o ninguno: primero el de un programa de su familia que
# Windows ya tenga (Xbox, Visual Studio, la consola), y si no está, un cuadro con su sigla.
$windowsInstallerIcon = "$env:SystemRoot\System32\msiexec.exe|0"
$consoleIcons = @('shell:AppsFolder\Microsoft.WindowsTerminal_8wekyb3d8bbwe!App', "$env:SystemRoot\System32\cmd.exe|0")
$visualStudioIcon = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\feedback.exe|0"
$iconFamilies = @(
    @('(?i)visual c\+\+', 'C++|#00599C', @($visualStudioIcon)), @('(?i)\.net\b', '.NET|#512BD4', @()),
    @('(?i)\bsdk\b|software development kit|add-?on|compatibility fix', 'SDK|#0F6CBD', @($windowsInstallerIcon)),
    @('(?i)gameinput|\bxbox\b', 'XB|#107C10', @('shell:AppsFolder\Microsoft.GamingApp_8wekyb3d8bbwe!Microsoft.Xbox.App')),
    @('(?i)fonts?$', 'Aa|#7A5C99', @("$env:SystemRoot\System32\fontview.exe|0")),
    @('(?i)\bcli\b|^ninja$|\bcmake\b|\bllvm\b', '>_|#2B2B2B', $consoleIcons)
)

# Programas e íconos de las subcarpetas (hasta 3 niveles), para los que no tienen nada en la principal.
function Find-InnerIcons([string]$folder, [string]$token) {
    $found = New-Object Collections.Generic.List[string]
    $pending = New-Object Collections.Generic.Queue[object]
    $pending.Enqueue(@($folder, 0)); $seen = 0
    while ($pending.Count -and $seen -lt 150 -and $found.Count -lt 40) {
        $here = $pending.Dequeue(); $seen++
        try {
            foreach ($pattern in '*.exe', '*.ico') { foreach ($file in [IO.Directory]::EnumerateFiles($here[0], $pattern)) { if ($found.Count -lt 40) { $found.Add($file) } } }
            if ($here[1] -lt 3) {
                foreach ($child in (New-Object IO.DirectoryInfo($here[0])).GetDirectories()) { if (-not ($child.Attributes -band [IO.FileAttributes]::ReparsePoint)) { $pending.Enqueue(@($child.FullName, ($here[1] + 1))) } }
            }
        } catch { }
    }
    $usable = @($found | Where-Object { $_ -notmatch '(?i)(unins|setup|crash|update|helper|service)[^\\]*$' })
    $same = @($usable | Where-Object { $name = ConvertTo-AppToken ([IO.Path]::GetFileNameWithoutExtension($_)); $name -and ($token.StartsWith($name) -or $name.StartsWith($token)) })
    return @(@($same) + @($usable) | Select-Object -Unique -First 12)
}

# Solo para el dibujo: la carpeta de un programa que no la anota, buscada por su nombre en Program Files,
# AppData\Local\Programs y el PATH. No se usa para buscar restos al desinstalar, porque es una suposición.
$script:IconFolders = $null
function Find-IconFolder([string]$token) {
    if ($token.Length -lt 4) { return $null }
    if ($null -eq $script:IconFolders) {
        $list = New-Object Collections.Generic.List[object]
        foreach ($root in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, "$localAppData\Programs") | Where-Object { $_ }) {
            try { foreach ($dir in [IO.Directory]::EnumerateDirectories($root)) { $list.Add(@((ConvertTo-AppToken ([IO.Path]::GetFileName($dir))), $dir)) } } catch { }
        }
        foreach ($dir in @($env:Path -split ';' | ForEach-Object { $_.Trim().Trim('"') } | Where-Object { $_ -and -not $_.StartsWith($windowsPrefix.TrimEnd('\'), [StringComparison]::OrdinalIgnoreCase) })) {
            # «C:\Program Files\Go\bin» se llama como la carpeta de arriba.
            $named = if ([IO.Path]::GetFileName($dir.TrimEnd('\')) -match '^(?i)bin$') { [IO.Path]::GetDirectoryName($dir.TrimEnd('\')) } else { $dir }
            try { $list.Add(@((ConvertTo-AppToken ([IO.Path]::GetFileName($named.TrimEnd('\')))), $dir)) } catch { }
        }
        $script:IconFolders = @($list | Where-Object { $_[0].Length -ge 4 })
    }
    foreach ($entry in $script:IconFolders) {
        # Casi el mismo nombre: «Microsoft» no es la carpeta de «Microsoft GameInput».
        $short = [Math]::Min($token.Length, $entry[0].Length); $long = [Math]::Max($token.Length, $entry[0].Length)
        if (($token.StartsWith($entry[0]) -or $entry[0].StartsWith($token)) -and $short -ge 0.7 * $long -and [IO.Directory]::Exists($entry[1])) { return $entry[1] }
    }
    return $null
}

# De dónde sacar el dibujo de una aplicación, de lo mejor a lo peor. Es un renglón por lugar: «archivo|índice».
function Get-AppIconSources([string]$display, [string[]]$programs, [string]$folder, [string]$token, [string]$msiCode, [string]$title) {
    $good = @(); $poor = @()
    if (-not $folder -and $token) { $folder = Find-IconFolder $token }
    foreach ($text in @($display) + @($programs) + @(if ($msiCode) { Get-MsiIcon $msiCode })) {
        if (-not $text) { continue }
        $file = [Environment]::ExpandEnvironmentVariables($text).Trim(); $index = 0
        if ($file -match '^(.*),\s*(-?\d+)$') { $file = $Matches[1]; $index = $Matches[2] }
        $entry = '{0}|{1}' -f $file.Trim().Trim('"'), $index
        # El desinstalador suele traer un ícono genérico: queda para el final.
        if ($file -match '(?i)(unins|uninst|setup|msiexec)[^\\]*$|\\Package Cache\\') { $poor += $entry } else { $good += $entry }
    }
    if ($folder) {
        try {
            $files = @([IO.Directory]::EnumerateFiles($folder, '*.exe') | Select-Object -First 60 | Where-Object { $_ -notmatch '(?i)(unins|setup|crash|update|helper|service)[^\\]*$' })
            $same = @($files | Where-Object { $name = ConvertTo-AppToken ([IO.Path]::GetFileNameWithoutExtension($_)); $name -and ($token.StartsWith($name) -or $name.StartsWith($token)) })
            foreach ($file in @($same) + @($files | Select-Object -First 2)) { $good += "$file|0" }
        } catch { }
        if (-not $good.Count) { foreach ($file in @(Find-InnerIcons $folder $token)) { $good += "$file|0" } }
    }
    foreach ($family in $iconFamilies) { if ($title -match $family[0]) { $good += @($family[2]) + "texto:$($family[1])"; break } }
    # Si nada de lo anterior tiene dibujo (por ejemplo, un programa de consola sin ícono propio), el de Windows Installer.
    return (@($good) + @($poor) + $windowsInstallerIcon | Select-Object -Unique) -join "`n"
}

function Get-InstalledApps($progress) {
    $shortcuts = Get-StartShortcuts
    $played = Get-SteamPlayed
    $apps = New-Object Collections.Generic.List[object]
    foreach ($place in @(@('HKCU', 'Software\Microsoft\Windows\CurrentVersion\Uninstall'), @('HKLM', 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'),
                         @('HKLM', 'SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'))) {
        $hive = if ($place[0] -eq 'HKLM') { [Microsoft.Win32.Registry]::LocalMachine } else { [Microsoft.Win32.Registry]::CurrentUser }
        $root = $hive.OpenSubKey($place[1])
        if (-not $root) { continue }
        foreach ($name in $root.GetSubKeyNames()) {
            $key = $root.OpenSubKey($name)
            if (-not $key) { continue }
            $values = @{}
            foreach ($field in 'DisplayName', 'Publisher', 'DisplayVersion', 'DisplayIcon', 'InstallLocation', 'InstallDate', 'EstimatedSize', 'UninstallString',
                               'SystemComponent', 'ParentKeyName', 'ReleaseType', 'WindowsInstaller') { $values[$field] = $key.GetValue($field) }
            $key.Dispose()
            $title = ([string]$values.DisplayName).Trim()
            if (-not $title -or [int]$values.SystemComponent -eq 1 -or $values.ParentKeyName -or $values.ReleaseType) { continue }
            $isMsi = [int]$values.WindowsInstaller -eq 1 -and $name -match '^\{[0-9A-Fa-f-]{36}\}$'
            if (-not $values.UninstallString -and -not $isMsi) { continue }
            # Esta app no se desinstala a sí misma.
            if ($name -eq $innoAppKey -or $title -match '^(Clean IA App|NitroSweep)\b') { continue }
            $token = ConvertTo-AppToken (Get-CleanAppName $title)
            $folder = Resolve-AppFolder $values $shortcuts $token
            $installed = $null
            $date = [DateTime]::MinValue
            if ([DateTime]::TryParseExact([string]$values.InstallDate, 'yyyyMMdd', [Globalization.CultureInfo]::InvariantCulture, 'None', [ref]$date)) { $installed = $date }
            elseif ($folder) { $installed = [IO.Directory]::GetCreationTime($folder) }
            $steamId = if ($name -match '^Steam App (\d+)$') { $Matches[1] } else { $null }
            $bytes = [long]([uint32]([long]$values.EstimatedSize -band 0xFFFFFFFFL)) * 1KB
            if ($steamId -and $played[$steamId].Bytes) { $bytes = $played[$steamId].Bytes }
            $programs = @()
            if ($shortcuts[$token]) { $programs += $shortcuts[$token] }
            if ($folder) { $programs += @($shortcuts.Values | Where-Object { $_.StartsWith("$folder\", [StringComparison]::OrdinalIgnoreCase) }) }
            $icon = (([string]$values.DisplayIcon) -replace ',\s*-?\d+$', '').Trim().Trim('"')
            if ($icon -match '(?i)\.exe$' -and $icon -notmatch '(?i)(unins|setup|install)') { $programs += $icon }
            $apps.Add([pscustomobject]@{
                Id = "$($place[0])\$($place[1])\$name"; Tipo = 'Programa'; Nombre = $title; Corto = (Get-CleanAppName $title); Editor = ([string]$values.Publisher).Trim()
                Version = [string]$values.DisplayVersion; Instalada = $installed; Carpeta = $folder; Programas = @($programs | Select-Object -Unique); Bytes = $bytes
                Comando = $(if ($isMsi) { "msiexec.exe /x $name" } else { [string]$values.UninstallString }); Clave = $name; SteamId = $steamId; Paquete = $null
                Componente = ($title -match $componentPattern); UltimoUso = $null; Veces = 0; EnUso = $false; Servicio = $false
                Nivel = ''; Recomendada = $false; Motivo = ''; Ignorada = $false; TieneVentana = $false
                Icono = (Get-AppIconSources $values.DisplayIcon $programs $folder $token $(if ($isMsi) { $name }) $title)
            })
            $apps[$apps.Count - 1].TieneVentana = [bool]($shortcuts[$token] -or @($programs | Where-Object { $shortcuts.Values -contains $_ }).Count -or $steamId)
        }
        $root.Dispose()
    }
    # El mismo programa anotado dos veces (32 y 64 bits) se muestra una sola.
    $unique = @($apps | Group-Object { "$($_.Nombre)|$($_.Comando)" } | ForEach-Object { $_.Group[0] })
    return @($unique) + @(Get-StoreApps)
}

# Windows tarda casi medio segundo en contestar la lista del menú Inicio, y un mismo análisis la pide tres veces.
function Get-StartEntries {
    if ($script:startEntries -and ((Get-Date) - $script:startEntriesAt).TotalSeconds -lt 30) { return $script:startEntries }
    $script:startEntries = @(Get-StartApps); $script:startEntriesAt = Get-Date
    return $script:startEntries
}

function Get-StoreApps {
    $names = @{}; $ids = @{}
    try { foreach ($entry in Get-StartEntries) { if ($entry.AppID -match '^(.+_[a-z0-9]{13})!') { if (-not $names[$Matches[1]]) { $names[$Matches[1]] = $entry.Name; $ids[$Matches[1]] = $entry.AppID } } } } catch { }
    try { $packages = @(Get-AppxPackage -ErrorAction Stop) } catch { return }
    foreach ($package in $packages) {
        if ($package.IsFramework -or $package.NonRemovable -or $package.IsResourcePackage -or [string]$package.SignatureKind -eq 'System') { continue }
        $title = $names[$package.PackageFamilyName]
        if (-not $title) { continue }
        $installed = $null
        try { $installed = [IO.Directory]::GetCreationTime($package.InstallLocation) } catch { }
        # El certificado suele traer un código en vez del nombre de la empresa: para mostrar se usa el del manifiesto.
        $company = ''
        try { if ([IO.File]::ReadAllText("$($package.InstallLocation)\AppxManifest.xml") -match '<PublisherDisplayName>\s*([^<]+?)\s*<') { $company = [Net.WebUtility]::HtmlDecode($Matches[1]) } } catch { }
        if ($company -like 'ms-resource:*') { $company = '' }
        [pscustomobject]@{
            Id = "Store\$($package.PackageFamilyName)"; Tipo = 'Store'; Nombre = $title; Corto = $title; Editor = (([string]$package.Publisher) -replace '^CN=([^,]+).*$', '$1'); Empresa = $company
            Version = [string]$package.Version; Instalada = $installed; Carpeta = $package.InstallLocation; Programas = @(); Bytes = 0L
            Comando = $package.PackageFullName; Clave = $package.PackageFamilyName; SteamId = $null; Paquete = $package.PackageFamilyName
            # Las de Microsoft son parte de Windows para casi todo el mundo: se listan, pero no se recomienda quitarlas.
            Componente = ($package.Name -match '^(Microsoft\.(?!MinecraftUWP|Office)|MicrosoftWindows|MicrosoftCorporationII|NVIDIACorp|AppUp\.Intel|RealtekSemi|PythonSoftware|AD2F1837|DolbyLab)')
            UltimoUso = $null; Veces = 0; EnUso = $false; Servicio = $false; Nivel = ''; Recomendada = $false; Motivo = ''; Ignorada = $false; TieneVentana = $true
            Icono = "shell:AppsFolder\$($ids[$package.PackageFamilyName])"
        }
    }
}

# Completa cada app con su uso y decide si conviene recomendarla.
function Get-AppUsage($progress) {
    $settings = Get-Settings
    if ($progress) { $progress.Texto = 'Buscando aplicaciones instaladas…' }
    $apps = @(Get-InstalledApps $progress)
    if ($progress) { $progress.Texto = 'Mirando cuánto usás cada una…' }
    $usage = Get-UsageRecords
    $played = Get-SteamPlayed
    $running = @(foreach ($process in [Diagnostics.Process]::GetProcesses()) { try { $process.MainModule.FileName } catch { } finally { $process.Dispose() } }) | Select-Object -Unique
    $services = @()
    $root = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey('SYSTEM\CurrentControlSet\Services')
    if ($root) {
        $services = @(foreach ($name in $root.GetSubKeyNames()) { try { $key = $root.OpenSubKey($name); $path = [string]$key.GetValue('ImagePath'); $key.Dispose(); if ($path -match '^"?([A-Za-z]:\\[^"]+)') { $Matches[1] } } catch { } })
        $root.Dispose()
    }
    $startNames = @{}
    try { foreach ($entry in Get-StartEntries) { $startNames[$entry.AppID] = ConvertTo-AppToken (Get-CleanAppName $entry.Name) } } catch { }

    foreach ($app in $apps) {
        $token = ConvertTo-AppToken $app.Corto
        $prefix = if ($app.Carpeta) { "$($app.Carpeta)\" } else { $null }
        $family = if ($app.Paquete -match '^(.+)_([a-z0-9]{13})$') { @("\WindowsApps\$($Matches[1])_", "__$($Matches[2])\") } else { $null }
        foreach ($record in $usage.Datos) {
            $key = $record.Clave
            $mine = $false
            if ($key.Length -gt 3 -and $key[1] -eq ':') {
                if ($family) { $mine = $key.IndexOf($family[0], [StringComparison]::OrdinalIgnoreCase) -gt 0 -and $key.IndexOf($family[1], [StringComparison]::OrdinalIgnoreCase) -gt 0 }
                elseif ($prefix -and $key.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) { $mine = $key -notmatch '(?i)(unins\w*|uninstall\w*|desinstalar|setup|update\w*|maintenancetool)\.exe$' }
                elseif ($app.Programas -contains $key) { $mine = $true }
            } elseif ($app.Paquete) { $mine = $key.StartsWith("$($app.Paquete)!", [StringComparison]::OrdinalIgnoreCase) }
            elseif ($token.Length -ge 3) { $mine = $startNames[$key] -eq $token -and $key -notmatch '_[a-z0-9]{13}!' }
            if (-not $mine) { continue }
            $app.Veces += $record.Veces
            if ($record.Fecha -and (-not $app.UltimoUso -or $record.Fecha -gt $app.UltimoUso)) { $app.UltimoUso = $record.Fecha }
        }
        if ($app.SteamId -and $played[$app.SteamId].Fecha) { $app.UltimoUso = $played[$app.SteamId].Fecha }
        if ($prefix) {
            $app.EnUso = [bool]@($running | Where-Object { $_ -and $_.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase) }).Count
            if (-not $app.Bytes -and -not $app.Componente) { try { $app.Bytes = [long][FileTools]::Measure($app.Carpeta, 0).Bytes } catch { } }
            $app.Servicio = [bool]@($services | Where-Object { $_.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase) }).Count
        }
        $app.Ignorada = $settings.AppsIgnoradas -contains $app.Id
        Set-AppLevel $app $usage.Desde
    }
    return @{ Apps = $apps; Desde = $usage.Desde }
}

function Set-AppLevel($app, $since) {
    $now = Get-Date
    $days = if ($app.UltimoUso) { [Math]::Max(0, ($now - $app.UltimoUso).TotalDays) } else { $null }
    $app.Nivel = if ($app.Componente) { 'Componente' }
                 elseif ($app.Veces -ge 50 -and ($app.EnUso -or $null -eq $days -or $days -le 14)) { 'Mucho' }
                 elseif ($app.EnUso -or $app.Veces -ge 10 -or ($null -ne $days -and $days -le 7)) { 'Normal' }
                 elseif ($app.Veces -gt 0 -or $null -ne $days) { 'Poco' }
                 else { 'SinDatos' }
    $app.Recomendada = $false
    $age = if ($app.Instalada) { ($now - $app.Instalada).TotalDays } else { $null }
    if ($app.Componente) { $app.Motivo = 'Componente o herramienta: otras cosas pueden necesitarla.'; return }
    $when = if ($app.UltimoUso) { Format-Age $app.UltimoUso } else { '' }
    if ($app.EnUso) { $app.Motivo = 'Está abierta ahora.'; return }
    if ($app.Servicio) { $app.Motivo = if ($when) { "La abriste $when. También trabaja en segundo plano." } elseif ($app.Veces -ge 10) { 'La usás seguido. También trabaja en segundo plano.' } else { 'Trabaja en segundo plano, no sé cuánto la usás.' }; return }
    if ($null -ne $days) {
        if ($days -ge $unusedAppDays) { $app.Recomendada = $true; $app.Motivo = "La última vez que la abriste fue $when." }
        elseif ($days -ge $minInstalledDays -and $app.Veces -le 3) { $app.Recomendada = $true; $app.Motivo = "La usaste muy poco: la última vez fue $when." }
        else { $app.Motivo = "La abriste $when." }
        return
    }
    if ($app.Veces -gt 0) { $app.Motivo = 'La usaste, pero Windows no guardó cuándo.'; return }
    if ($null -eq $age -or $age -lt $minInstalledDays) { $app.Motivo = 'Instalada hace poco: todavía no opino.'; return }
    if (-not $since -or ($now - $since).TotalDays -lt $minInstalledDays -or -not $app.TieneVentana) { $app.Motivo = 'No tengo datos de uso.'; return }
    # Sin rastro de uso. La fecha de acceso del programa puede desmentirlo, así que si es reciente no opino.
    $touched = $null
    foreach ($program in $app.Programas) { try { $access = [IO.File]::GetLastAccessTime($program); if ($access.Year -gt 1601 -and (-not $touched -or $access -gt $touched)) { $touched = $access } } catch { } }
    if ($touched -and $app.Instalada -and ($now - $touched).TotalDays -lt 3) { $app.Motivo = 'No la vi abierta, pero algo leyó su programa hace poco.'; return }
    $app.Recomendada = $true
    $app.Motivo = "No encontré que la hayas abierto en los últimos $([int][Math]::Min($age, ($now - $since).TotalDays)) días."
}

function Set-AppIgnored([string]$id, [bool]$ignored) {
    $settings = Get-Settings
    $settings.AppsIgnoradas = @(@($settings.AppsIgnoradas | Where-Object { $_ -ne $id }) + @(if ($ignored) { $id }))
    Save-Settings $settings
}

# ---------------------------------------------------------------- Desinstalar

function Test-AppInstalled($app) {
    if ($app.Tipo -eq 'Store') { return [bool]@(Get-AppxPackage -ErrorAction SilentlyContinue | Where-Object { $_.PackageFamilyName -eq $app.Paquete }).Count }
    $hive = if ($app.Id.StartsWith('HKLM')) { [Microsoft.Win32.Registry]::LocalMachine } else { [Microsoft.Win32.Registry]::CurrentUser }
    $key = $hive.OpenSubKey($app.Id.Substring(5))
    if (-not $key) { return $false }
    try { return [bool]$key.GetValue('DisplayName') } finally { $key.Dispose() }
}

# Abre el desinstalador propio de la app y espera. Devuelve Desinstalada, Cancelada o Rota (su desinstalador ya no existe).
function Invoke-AppUninstall($app, $progress) {
    if ($progress) { $progress.Texto = "Desinstalando $($app.Corto)… Seguí los pasos en su ventana." }
    if ($app.Tipo -eq 'Store') {
        Remove-AppxPackage -Package $app.Comando -ErrorAction Stop
        return $(if (Test-AppInstalled $app) { 'Cancelada' } else { 'Desinstalada' })
    }
    $command = Split-UninstallCommand $app.Comando
    $isMsi = $command.Archivo -match '(?i)(^|\\)msiexec(\.exe)?$'
    if ($isMsi) {
        $command.Archivo = Join-Path ([Environment]::SystemDirectory) 'msiexec.exe'
        # Muchos MSI anotan /I, que abre «modificar»: se pide quitar.
        if ($command.Argumentos -match '(\{[0-9A-Fa-f-]{36}\})') { $command.Argumentos = "/x $($Matches[1])" }
    } elseif (-not [IO.Path]::IsPathRooted($command.Archivo) -or -not [IO.File]::Exists($command.Archivo)) { return 'Rota' }
    $options = @{ FilePath = $command.Archivo; PassThru = $true }
    if ($command.Argumentos) { $options.ArgumentList = $command.Argumentos }
    if (-not $isMsi) { $options.WorkingDirectory = [IO.Path]::GetDirectoryName($command.Archivo) }
    try { $process = Start-Process @options -ErrorAction Stop }
    catch {
        # El usuario dijo que no al permiso de administrador.
        if ($_.Exception.Message -match '(?i)cancel|1223') { return 'Cancelada' }
        throw
    }
    $process.WaitForExit()
    # Varios desinstaladores se copian a Temp y siguen desde ahí: se espera mientras haya alguno trabajando.
    $limit = (Get-Date).AddMinutes(30)
    $quiet = 0
    $patience = if ($app.SteamId) { 120 } else { 8 }
    while ((Test-AppInstalled $app) -and (Get-Date) -lt $limit -and $quiet -lt $patience) {
        Start-Sleep -Seconds 1
        $busy = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '(?i)^(au_|un_|_iu|_unins|unins|uninst|desinstal)' }).Count
        $quiet = if ($busy) { 0 } else { $quiet + 1 }
    }
    if (Test-AppInstalled $app) { return 'Cancelada' }
    Start-Sleep -Seconds 2
    return 'Desinstalada'
}

# Qué guarda una app de la Store y vale la pena conservar. Lo demás son cachés.
$storeDataFolders = 'LocalState', 'RoamingState', 'Settings', 'LocalCache\Local', 'LocalCache\Roaming'

# Copia los datos de una app de la Store a la cuarentena, porque Windows los borra al quitarla.
# Devuelve la entrada creada, o nada si no guardaba datos.
function Backup-StoreData($app, $progress) {
    $source = "$localAppData\Packages\$($app.Paquete)"
    if ($app.Paquete -notmatch '^[\w\.\-]+_[a-z0-9]{13}$' -or -not [IO.Directory]::Exists($source)) { return $null }
    if ($progress) { $progress.Texto = "Guardando los datos de $($app.Corto)…" }
    $files = New-Object Collections.Generic.List[IO.FileInfo]
    foreach ($name in $storeDataFolders) {
        $pending = New-Object Collections.Generic.Stack[string]
        $pending.Push((Join-Path $source $name))
        while ($pending.Count) {
            try { $children = (New-Object IO.DirectoryInfo($pending.Pop())).GetFileSystemInfos() } catch { continue }
            foreach ($child in $children) {
                if ($child.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
                if ($child -is [IO.DirectoryInfo]) { $pending.Push($child.FullName) } else { $files.Add($child) }
            }
        }
    }
    $total = [long](($files | Measure-Object Length -Sum).Sum)
    if (-not $total) { return $null }
    $settings = Get-Settings
    $id = (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0, 6)
    $base = Join-Path (Get-QuarantineRoot $source) $id
    $target = Join-Path $base "1\$($app.Paquete)"
    if ((New-Object IO.DriveInfo([IO.Path]::GetPathRoot($target))).AvailableFreeSpace -lt $total + 1GB) {
        throw "No hay lugar para copiar los datos de $($app.Corto) ($(Format-Size $total)), así que no la desinstalé. Si no los necesitás, desmarcá la copia."
    }
    $copied = 0L; $skipped = 0; $done = 0
    if ($progress) { $progress.Total = $files.Count }
    try {
        foreach ($file in $files) {
            $done++; if ($progress) { $progress.Hecho = $done }
            $to = $target + $file.FullName.Substring($source.Length)
            try { [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($to)); [IO.File]::Copy($file.FullName, $to, $true); $copied += $file.Length }
            catch { if ([IO.File]::Exists($file.FullName)) { $skipped++ } }
        }
        $entry = @{
            Id = $id; Nombre = "Datos de $($app.Corto)"; Categoria = 'restos'; Bytes = $copied; Saltados = $skipped; Papelera = $false
            Motivo = 'Copia de sus datos: para restaurarla, primero volvé a instalarla'
            Fecha = (Get-Date).ToString('o'); Vence = (Get-Date).AddDays([int]$settings.DiasCuarentena).ToString('o')
            Elementos = @(@{ Original = $source; Guardado = $target; Mezclar = $true })
        }
        Save-Quarantine (@(Get-Quarantine) + $entry)
    } catch {
        if ([IO.Directory]::Exists($base)) { try { [IO.Directory]::Delete($base, $true) } catch { } }
        throw
    } finally { if ($progress) { $progress.Total = 0 } }
    Write-CleanupLog 'Datos guardados' $app.Nombre $copied "$skipped en uso"
    return $entry
}

# Devuelve la copia a su lugar. La app tiene que estar instalada otra vez y cerrada.
function Restore-StoreData($element, [string]$name) {
    if ([IO.Path]::GetDirectoryName($element.Original) -ne "$localAppData\Packages") { throw 'Ruta no permitida.' }
    if (-not [IO.Directory]::Exists($element.Original)) { throw "Primero instalá la aplicación desde la Store y abrila una vez. Después restaurá «$name»." }
    $busy = 0
    foreach ($file in [IO.Directory]::GetFiles($element.Guardado, '*', 'AllDirectories')) {
        $to = $element.Original + $file.Substring($element.Guardado.Length)
        try { [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($to)); [IO.File]::Copy($file, $to, $true) } catch { $busy++ }
    }
    if ($busy) { throw "$busy archivos estaban en uso. Cerrá la aplicación y volvé a restaurar: la copia sigue en la cuarentena." }
}

# Un programa que no figura en la lista de Windows, a partir de su carpeta. Si no se puede, explica por qué.
function New-ManualProgram([string]$folder, $apps) {
    $folder = [IO.Path]::GetFullPath($folder).TrimEnd('\')
    if (-not (Test-AppPath $folder) -or -not (Test-SafePath $folder)) { throw 'Esa carpeta es de Windows, es tuya o la comparten varios programas. Elegí la del programa que querés quitar.' }
    foreach ($other in @($apps | Where-Object { $_.Carpeta })) {
        if (("$folder\").StartsWith("$($other.Carpeta)\", [StringComparison]::OrdinalIgnoreCase)) { throw "Esa carpeta es de $($other.Corto), que está en la lista. Desinstalala desde ahí." }
        if (("$($other.Carpeta)\").StartsWith("$folder\", [StringComparison]::OrdinalIgnoreCase)) { throw "Adentro de esa carpeta está $($other.Corto), que sigue instalada. Elegí una carpeta más chica." }
    }
    $programs = @(Get-ChildItem -LiteralPath $folder -Filter *.exe -File -Recurse -Depth 3 -ErrorAction SilentlyContinue | Select-Object -First 200 | Sort-Object Length -Descending)
    if (-not $programs.Count) { throw 'No veo ningún programa en esa carpeta. Si son archivos tuyos, borralos desde Disco.' }
    foreach ($process in [Diagnostics.Process]::GetProcesses()) {
        $path = try { $process.MainModule.FileName } catch { '' } finally { $process.Dispose() }
        if ($path -and $path.StartsWith("$folder\", [StringComparison]::OrdinalIgnoreCase)) { throw "Está abierto ahora: cerrá $([IO.Path]::GetFileName($path)) y probá de nuevo." }
    }
    $name = [IO.Path]::GetFileName($folder)
    $main = @($programs | Where-Object { $_.Name -notmatch '(?i)(unins|setup|install|update|crash|helper|redist)' }) + $programs | Select-Object -First 1
    $info = [Diagnostics.FileVersionInfo]::GetVersionInfo($main.FullName)
    # Con una carpeta llamada «bin» o «app», el nombre lo dice el programa.
    if ((ConvertTo-AppToken $name) -in $genericTokens -or $name -match '^[\d\._-]+$') {
        $name = if ($info.ProductName) { $info.ProductName.Trim() } else { [IO.Path]::GetFileNameWithoutExtension($main.Name) }
    }
    return [pscustomobject]@{
        Id = "Manual\$folder"; Tipo = 'Manual'; Nombre = $name; Corto = (Get-CleanAppName $name); Editor = ([string]$info.CompanyName).Trim(); Version = [string]$info.ProductVersion
        Instalada = $null; Carpeta = $folder; Programas = @($programs | Where-Object { $_.DirectoryName -eq $folder } | ForEach-Object { $_.FullName }); Bytes = 0L; Comando = ''; Clave = $name
        SteamId = $null; Paquete = $null; Componente = $false; Ignorada = $false; Icono = "$($main.FullName)|0"; EnUso = $false
    }
}

# ---------------------------------------------------------------- Forzar la desinstalación

# Windows Installer guarda los códigos dados vuelta: {12345678-ABCD-…} es 87654321DCBA…
function ConvertTo-PackedCode([string]$guid) {
    $hex = ($guid -replace '[^0-9A-Fa-f]', '').ToUpperInvariant()
    $text = ''; $start = 0
    foreach ($size in 8, 4, 4, 2, 2, 2, 2, 2, 2, 2, 2) {
        $part = $hex.Substring($start, $size).ToCharArray(); [Array]::Reverse($part)
        $text += -join $part; $start += $size
    }
    return $text
}

# Por qué no se puede forzar. Vacío: se puede.
function Get-ForceBlock($app) {
    if ($app.Componente) { return 'Es un componente que usan Windows u otras aplicaciones: quitarlo a la fuerza puede dejarlas sin andar.' }
    if ($app.Tipo -eq 'Store' -or -not $app.Carpeta) { return '' }
    $inside = { param($text) $text -and ([string]$text).IndexOf("$($app.Carpeta)\", [StringComparison]::OrdinalIgnoreCase) -ge 0 }
    $guards = try { @(Get-CimInstance -Namespace root/SecurityCenter2 -ClassName AntivirusProduct -ErrorAction Stop) } catch { @() }
    if (@($guards | Where-Object { (& $inside $_.pathToSignedProductExe) -or (& $inside $_.pathToSignedReportingExe) }).Count) {
        return 'Es un antivirus: se protege solo y quitarlo a la fuerza puede dejar a Windows sin red o sin arrancar. Usá la herramienta de desinstalación de su fabricante.'
    }
    $root = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey('SYSTEM\CurrentControlSet\Services')
    if (-not $root) { return '' }
    try {
        foreach ($name in $root.GetSubKeyNames()) {
            $key = try { $root.OpenSubKey($name) } catch { $null }
            if (-not $key) { continue }
            # Tipo 1 y 2: controladores. Inicio 0 y 1: se cargan con Windows.
            $boot = $key.GetValue('Type') -in 1, 2 -and $key.GetValue('Start') -in 0, 1 -and (& $inside $key.GetValue('ImagePath'))
            $key.Dispose()
            if ($boot) { return 'Instaló un controlador que se carga al prender la compu: quitarlo a la fuerza puede hacer que Windows no arranque.' }
        }
    } finally { $root.Dispose() }
    return ''
}

# Pide a lo que corre desde su carpeta que se cierre y, si no hace caso, lo termina. Lo que es de administrador queda para después.
function Stop-FolderProcesses([string]$folder, $progress, [string]$name) {
    if (-not $folder) { return }
    $find = { @(Get-CimInstance Win32_Process -Property ProcessId, ExecutablePath | Where-Object { $_.ProcessId -ne $PID -and $_.ExecutablePath -and $_.ExecutablePath.StartsWith("$folder\", [StringComparison]::OrdinalIgnoreCase) } | ForEach-Object { [int]$_.ProcessId }) }
    $ids = & $find
    if (-not $ids.Count) { return }
    if ($progress) { $progress.Texto = "Cerrando $name…" }
    $closer = New-Object AppCloser
    try { [void]$closer.Close([int[]]$ids) } catch { } finally { $closer.Dispose() }
    for ($wait = 0; $wait -lt 12 -and @(& $find).Count; $wait++) { Start-Sleep -Milliseconds 250 }
    foreach ($id in & $find) { try { Stop-Process -Id $id -Force -ErrorAction Stop } catch { } }
}

# ---------------------------------------------------------------- Restos

function Get-PublisherToken([string]$publisher) {
    return ConvertTo-AppToken ($publisher -replace '(?i)\b(inc|llc|ltd|limited|corp|corporation|co|gmbh|s\.?a\.?|s\.?r\.?l\.?|bv|ab|team|the|project|foundation|technologies|company)\b\.?', ' ')
}

# Con qué nombres se reconoce lo que dejó una app.
function Get-AppIdentity($app) {
    $strong = @(ConvertTo-AppToken $app.Corto)
    if ($app.Clave -notmatch '^\{' -and $app.Tipo -ne 'Store') { $strong += ConvertTo-AppToken (Get-CleanAppName ($app.Clave -replace '_is1$', '')) }
    $weak = @(); $vendor = @(Get-PublisherToken $app.Editor)
    if ($app.Carpeta -and $app.Tipo -ne 'Store') {
        foreach ($root in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, "$localAppData\Programs", $localAppData, $roamingAppData, $env:ProgramData)) {
            if (-not $root -or -not $app.Carpeta.StartsWith("$root\", [StringComparison]::OrdinalIgnoreCase)) { continue }
            $parts = @($app.Carpeta.Substring($root.Length + 1) -split '\\' | Where-Object { (ConvertTo-AppToken $_) -notin $genericTokens })
            if ($parts.Count -ge 1) { $weak += ConvertTo-AppToken $parts[-1] }
            if ($parts.Count -ge 2) { $vendor += ConvertTo-AppToken $parts[0] }
            break
        }
    }
    foreach ($program in $app.Programas) { $weak += ConvertTo-AppToken ([IO.Path]::GetFileNameWithoutExtension($program)) }
    $valid = { param($list) @($list | Where-Object { $_ -and $_.Length -ge 3 -and $_ -notin $genericTokens -and $_ -notmatch '^(unins|uninst|setup|update)' } | Select-Object -Unique) }
    $strong = & $valid $strong
    return @{
        Fuerte = $strong; Debil = @((& $valid $weak) | Where-Object { $_ -notin $strong })
        Empresa = @($vendor | Where-Object { $_ -and $_.Length -ge 3 } | Select-Object -Unique)
    }
}

# Busca todo lo que quedó de una app que ya se desinstaló. Cada resto dice por qué creo que es suyo.
# Seguro = el nombre coincide del todo o apunta a su carpeta; si no, queda sin marcar para que decida el usuario.
function Find-AppLeftovers($app, $others, $progress) {
    if ($progress) { $progress.Texto = "Buscando lo que dejó $($app.Corto)…" }
    $found = New-Object Collections.Generic.List[object]
    $seen = @{}
    $me = Get-AppIdentity $app
    $taken = @{}; $takenVendors = @{}; $otherFolders = @()
    foreach ($other in @($others)) {
        if ($other.Id -eq $app.Id) { continue }
        $identity = Get-AppIdentity $other
        foreach ($token in @($identity.Fuerte) + @($identity.Debil)) { $taken[$token] = $true }
        foreach ($token in $identity.Empresa) { $takenVendors[$token] = $true }
        if ($other.Carpeta) { $otherFolders += $other.Carpeta }
    }
    $strong = @($me.Fuerte | Where-Object { -not $taken[$_] }); $weak = @($me.Debil | Where-Object { -not $taken[$_] })
    $isOurs = {
        param([string]$name, [bool]$insideVendor)
        $token = ConvertTo-AppToken $name
        if ($strong -contains $token) { return 'Seguro' }
        if ($weak -contains $token) { return $(if ($insideVendor -or $token.Length -ge 5) { 'Seguro' } else { 'Probable' }) }
        return ''
    }
    $add = {
        param([string]$type, [string]$path, [string]$value, [bool]$sure, [string]$why, [bool]$admin)
        $id = "$type|$path|$value".ToLowerInvariant()
        if ($seen[$id]) { return }
        $seen[$id] = $true
        $bytes = 0L
        if ($type -in 'Carpeta', 'Archivo') { try { $bytes = [long][FileTools]::Measure($path, 0).Bytes } catch { } }
        $found.Add([pscustomobject]@{ Tipo = $type; Ruta = $path; Valor = $value; Seguro = $sure; Motivo = $why; Admin = $admin; Bytes = $bytes; Destino = '' })
    }
    $addPath = {
        param([string]$path, [bool]$sure, [string]$why)
        if (-not (Test-AppPath $path) -or -not (Test-SafePath $path)) { return }
        # Nada que contenga a otra app instalada ni que esté adentro de ella.
        foreach ($folder in $otherFolders) {
            if (($folder + '\').StartsWith($path + '\', [StringComparison]::OrdinalIgnoreCase) -or ($path + '\').StartsWith($folder + '\', [StringComparison]::OrdinalIgnoreCase)) { return }
        }
        $isFile = [IO.File]::Exists($path)
        if (-not $isFile -and -not [IO.Directory]::Exists($path)) { return }
        $admin = $false
        foreach ($root in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData, "$($systemRoot)Users\Public")) {
            if ($root -and $path.StartsWith("$root\", [StringComparison]::OrdinalIgnoreCase)) { $admin = $true }
        }
        & $add $(if ($isFile) { 'Archivo' } else { 'Carpeta' }) $path '' $sure $why $admin
    }

    if ($app.Tipo -eq 'Store') {
        # Windows borra los datos de las apps de la Store; a veces queda la carpeta vacía o bloqueada y no se puede tocar a mano.
        return @($found)
    }

    # 1. Su carpeta de instalación.
    $folder = $null
    if ($app.Carpeta -and (Test-AppPath $app.Carpeta)) {
        $folder = $app.Carpeta
        $standard = [bool]@($env:ProgramFiles, ${env:ProgramFiles(x86)}, $localAppData, $roamingAppData, $env:ProgramData | Where-Object { $_ -and $folder.StartsWith("$_\", [StringComparison]::OrdinalIgnoreCase) }).Count
        # Si la eligió el usuario, no hay duda de que es esa.
        & $addPath $folder ($standard -or $app.Tipo -eq 'Manual') $(if ($app.Tipo -eq 'Manual') { 'Es la carpeta que elegiste' } elseif ($standard) { 'Era su carpeta de instalación' } else { 'Era su carpeta de instalación; está en un lugar elegido a mano, fijate que no tenga cosas tuyas' })
        # Programs\Empresa\Application: la carpeta de arriba también es suya si lleva su nombre.
        $parent = [IO.Path]::GetDirectoryName($folder)
        if ($standard -and (& $isOurs ([IO.Path]::GetFileName($parent)) $true) -eq 'Seguro') { & $addPath $parent $true 'Lleva su nombre y contenía su instalación' }
    }

    # 2. Carpetas de datos con su nombre, sueltas o adentro de la de su empresa.
    foreach ($root in @($localAppData, "$localAppData`Low", $roamingAppData, $env:ProgramData, "$localAppData\Programs", $env:ProgramFiles, ${env:ProgramFiles(x86)},
                        "$localAppData\VirtualStore\Program Files", "$localAppData\VirtualStore\Program Files (x86)", "$localAppData\VirtualStore\ProgramData", "$localAppData\CrashDumps")) {
        foreach ($child in @(Get-ChildFolders $root)) {
            $name = [IO.Path]::GetFileName($child)
            $match = & $isOurs $name $false
            if ($match) { & $addPath $child ($match -eq 'Seguro') 'Carpeta de datos con su nombre'; continue }
            $token = ConvertTo-AppToken $name
            $publisher = Get-PublisherToken $name
            if ($me.Empresa -notcontains $token -and $me.Empresa -notcontains $publisher) { continue }
            foreach ($inner in @(Get-ChildFolders $child)) {
                if (& $isOurs ([IO.Path]::GetFileName($inner)) $true) { & $addPath $inner $true "Carpeta de datos con su nombre, en la de $($app.Editor)" }
            }
            if (-not $takenVendors[$token] -and -not $takenVendors[$publisher] -and $token -notin $genericTokens) {
                & $addPath $child $false "Carpeta de su empresa ($name); no encontré otra app instalada de ella"
            }
        }
    }
    # Las carpetas de configuración que empiezan con punto, en la del usuario.
    foreach ($child in @(Get-ChildFolders $userProfile '.*')) {
        if (& $isOurs ([IO.Path]::GetFileName($child)) $false) { & $addPath $child $false 'Carpeta de configuración con su nombre' }
    }

    # 3. Accesos directos que apuntaban a su carpeta, y su grupo del menú Inicio.
    $shell = New-Object -ComObject WScript.Shell
    foreach ($root in @([Environment]::GetFolderPath('Programs'), [Environment]::GetFolderPath('CommonPrograms'), [Environment]::GetFolderPath('DesktopDirectory'),
                        [Environment]::GetFolderPath('CommonDesktopDirectory'), "$roamingAppData\Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar")) {
        if (-not [IO.Directory]::Exists($root)) { continue }
        $deep = $root -match '(?i)Start Menu'
        foreach ($link in @(Get-ChildItem -LiteralPath $root -Filter *.lnk -Recurse:$deep -File -ErrorAction SilentlyContinue)) {
            try { $target = $shell.CreateShortcut($link.FullName).TargetPath } catch { continue }
            if ($folder -and $target -and $target.StartsWith("$folder\", [StringComparison]::OrdinalIgnoreCase)) { & $addPath $link.FullName $true 'Acceso directo a un programa que ya no está' }
        }
        if ($deep) {
            foreach ($group in @(Get-ChildFolders $root)) { if ((& $isOurs ([IO.Path]::GetFileName($group)) $false) -eq 'Seguro') { & $addPath $group $true 'Su grupo en el menú Inicio' } }
        }
    }
    [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($shell)

    # Lo que apareció mientras se instalaba (ver Update-InstallWatch). Nunca viene marcado: pudo coincidir con otra cosa.
    $why = 'Apareció cuando la instalaste'
    foreach ($place in @(if (Get-Command Get-WatchedPlaces -ErrorAction SilentlyContinue) { Get-WatchedPlaces $app.Id })) {
        if ($taken[(ConvertTo-AppToken ([IO.Path]::GetFileName($place)))]) { continue }
        if ($place -match '^HK(CU|LM)\\') { if ((Test-AppKey $place) -and (Test-Path -LiteralPath ($place -replace '^(HK..)', '$1:'))) { & $add 'Clave' $place '' $false $why $place.StartsWith('HKLM') } }
        else { & $addPath $place $false $why }
    }

    # 4. Registro: claves con su nombre.
    if ($progress) { $progress.Texto = "Buscando lo que dejó $($app.Corto) en el registro…" }
    $hives = @(@('HKCU', [Microsoft.Win32.Registry]::CurrentUser), @('HKLM', [Microsoft.Win32.Registry]::LocalMachine))
    foreach ($place in @(@(0, 'Software'), @(1, 'SOFTWARE'), @(1, 'SOFTWARE\WOW6432Node'))) {
        $label, $hive = $hives[$place[0]]
        $root = $hive.OpenSubKey($place[1])
        if (-not $root) { continue }
        foreach ($name in $root.GetSubKeyNames()) {
            $path = "$label\SOFTWARE\$(if ($place[1] -match 'WOW6432Node') { 'WOW6432Node\' })$name"
            $match = & $isOurs $name $false
            if ($match) { if (Test-AppKey $path) { & $add 'Clave' $path '' ($match -eq 'Seguro') 'Configuración con su nombre' ($label -eq 'HKLM') }; continue }
            $token = ConvertTo-AppToken $name
            if ($me.Empresa -notcontains $token -and $me.Empresa -notcontains (Get-PublisherToken $name)) { continue }
            try {
                $vendorKey = $root.OpenSubKey($name)
                foreach ($inner in $vendorKey.GetSubKeyNames()) {
                    if ((& $isOurs $inner $true) -and (Test-AppKey "$path\$inner")) { & $add 'Clave' "$path\$inner" '' $true "Configuración con su nombre, en la de $($app.Editor)" ($label -eq 'HKLM') }
                }
                $vendorKey.Dispose()
            } catch { }
        }
        $root.Dispose()
    }
    # Su propia entrada en la lista de programas, si el desinstalador la dejó.
    if (Test-AppInstalled $app) {
        $path = $app.Id -replace '^(HKCU|HKLM)\\software', '$1\SOFTWARE'
        if (Test-AppKey $path) { & $add 'Clave' $path '' $true 'Su entrada en la lista de programas instalados' $app.Id.StartsWith('HKLM') }
        if ($app.Comando -match '(?i)msiexec.*(\{[0-9A-F-]{36}\})') {
            # Si quedan, Windows la sigue creyendo instalada y no deja volver a instalarla.
            $why = 'Su ficha en el instalador de Windows'
            $code = ConvertTo-PackedCode $Matches[1]
            $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
            $data = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Installer\UserData'
            foreach ($place in "HKLM\SOFTWARE\Classes\Installer\Products\$code", "HKLM\SOFTWARE\Classes\Installer\Features\$code", "HKLM\$data\S-1-5-18\Products\$code",
                              "HKLM\$data\$sid\Products\$code", "HKCU\SOFTWARE\Microsoft\Installer\Products\$code", "HKCU\SOFTWARE\Microsoft\Installer\Features\$code") {
                if (Test-Path -LiteralPath ($place -replace '^(HK..)', '$1:')) { & $add 'Clave' $place '' $true $why $place.StartsWith('HKLM') }
            }
            foreach ($place in 'SOFTWARE\Classes\Installer\UpgradeCodes', 'SOFTWARE\Microsoft\Windows\CurrentVersion\Installer\UpgradeCodes') {
                $root = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($place)
                if (-not $root) { continue }
                foreach ($name in $root.GetSubKeyNames()) {
                    $key = $root.OpenSubKey($name)
                    if ($key) { if ($key.GetValueNames() -contains $code) { & $add 'Valor' "HKLM\$place\$name" $code $true $why $true }; $key.Dispose() }
                }
                $root.Dispose()
            }
        }
        # La ficha del juego: sin esto Steam lo sigue mostrando como instalado.
        if ($app.SteamId -and $folder -match '^(.+\\steamapps)\\common\\[^\\]+$') { & $addPath "$($Matches[1])\appmanifest_$($app.SteamId).acf" $true 'Le dice a Steam que el juego está instalado' }
    }

    if ($folder) {
        # 5. Todo lo que apunta a su carpeta: arranque, rutas de programas, asociaciones de archivos, firewall.
        $points = { param($text) $text -and ([string]$text).IndexOf("$folder\", [StringComparison]::OrdinalIgnoreCase) -ge 0 }
        $current = 'SOFTWARE\Microsoft\Windows\CurrentVersion'
        foreach ($pair in $hives) {
            $label, $hive = $pair
            $admin = $label -eq 'HKLM'
            $lists = @(@("$current\Run", 'Arrancaba con Windows'), @("$current\RunOnce", 'Arrancaba con Windows'))
            if ($admin) {
                $lists += ,@('SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run', 'Arrancaba con Windows')
                $lists += ,@('SYSTEM\CurrentControlSet\Services\SharedAccess\Parameters\FirewallPolicy\FirewallRules', 'Regla del firewall para un programa que ya no está')
            } else {
                $lists += ,@('Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers', 'Opción de compatibilidad de un programa que ya no está')
                $lists += ,@('Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Compatibility Assistant\Store', 'Registro de compatibilidad de un programa que ya no está')
                $lists += ,@('Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\MuiCache', 'Nombre guardado de un programa que ya no está')
            }
            foreach ($entry in $lists) {
                $key = $hive.OpenSubKey($entry[0])
                if (-not $key) { continue }
                foreach ($name in $key.GetValueNames()) {
                    if ((& $points $name) -or (& $points $key.GetValue($name))) { & $add 'Valor' "$label\$($entry[0])" $name $true $entry[1] $admin }
                }
                $key.Dispose()
            }
            $key = $hive.OpenSubKey("$current\App Paths")
            if ($key) {
                foreach ($name in $key.GetSubKeyNames()) {
                    $inner = $key.OpenSubKey($name)
                    if ($inner) { if (& $points $inner.GetValue('')) { & $add 'Clave' "$label\$current\App Paths\$name" '' $true 'Ruta de un programa que ya no está' $admin }; $inner.Dispose() }
                }
                $key.Dispose()
            }
            foreach ($classes in @('SOFTWARE\Classes', 'SOFTWARE\Classes\Applications', 'SOFTWARE\Classes\CLSID', 'SOFTWARE\WOW6432Node\Classes\CLSID')) {
                $key = $hive.OpenSubKey($classes)
                if (-not $key) { continue }
                $subs = if ($classes -like '*CLSID') { 'InprocServer32', 'LocalServer32' } else { 'shell\open\command', 'DefaultIcon' }
                foreach ($name in $key.GetSubKeyNames()) {
                    if ($name[0] -eq '.') { continue }
                    foreach ($sub in $subs) {
                        $inner = $null
                        try { $inner = $key.OpenSubKey("$name\$sub") } catch { }
                        if (-not $inner) { continue }
                        $hit = & $points $inner.GetValue('')
                        $inner.Dispose()
                        if ($hit -and (Test-AppKey "$label\$classes\$name")) { & $add 'Clave' "$label\$classes\$name" '' $true 'Asociación con un programa que ya no está' $admin; break }
                    }
                }
                $key.Dispose()
            }
            $sub = if ($admin) { 'SYSTEM\CurrentControlSet\Control\Session Manager\Environment' } else { 'Environment' }
            $key = $hive.OpenSubKey($sub)
            if ($key) {
                foreach ($entry in (([string]$key.GetValue('Path', '', 'DoNotExpandEnvironmentNames')) -split ';')) {
                    $expanded = [Environment]::ExpandEnvironmentVariables($entry).TrimEnd('\')
                    if ($entry -and (($expanded + '\').StartsWith("$folder\", [StringComparison]::OrdinalIgnoreCase))) { & $add 'Path' "$label\$sub" $entry $true 'Carpeta suya en la variable PATH' $admin }
                }
                $key.Dispose()
            }
        }
        # 6. Tareas programadas y servicios.
        try {
            foreach ($task in @(Get-ScheduledTask -ErrorAction Stop)) {
                if (@($task.Actions | Where-Object { (& $points ([Environment]::ExpandEnvironmentVariables([string]$_.Execute))) -or (& $points $_.Arguments) }).Count) {
                    & $add 'Tarea' "$($task.TaskPath)$($task.TaskName)" '' $true 'Tarea programada de un programa que ya no está' $true
                }
            }
        } catch { }
        $key = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey('SYSTEM\CurrentControlSet\Services')
        if ($key) {
            foreach ($name in $key.GetSubKeyNames()) {
                $inner = $null
                try { $inner = $key.OpenSubKey($name) } catch { }
                if (-not $inner) { continue }
                if (& $points $inner.GetValue('ImagePath')) { & $add 'Servicio' $name '' $true 'Servicio de un programa que ya no está' $true }
                $inner.Dispose()
            }
            $key.Dispose()
        }
    }

    # Si una carpeta ya está en la lista, lo que tiene adentro no se repite.
    $folders = @($found | Where-Object { $_.Tipo -eq 'Carpeta' })
    return @($found | Where-Object {
        $item = $_
        $item.Tipo -notin 'Carpeta', 'Archivo' -or -not @($folders | Where-Object { $_ -ne $item -and ($_.Seguro -or -not $item.Seguro) -and $item.Ruta.StartsWith("$($_.Ruta)\", [StringComparison]::OrdinalIgnoreCase) }).Count
    })
}

# Guarda una copia de todo lo que se va a tocar fuera de los archivos. Devuelve la carpeta y, por cada cosa,
# lo que hace falta para volver atrás: la clave entera, el valor suelto o la tarea programada.
function Backup-AppRegistry($app, $items) {
    $items = @($items | Where-Object { $_.Tipo -in 'Clave', 'Valor', 'Path', 'Servicio', 'Tarea' })
    if (-not $items.Count) { return $null }
    $safe = ($app.Corto -replace '[^\w\- ]', '').Trim()
    $folder = Join-Path $backupFolder ("{0} {1}" -f (Get-Date -Format 'yyyy-MM-dd HHmmss'), $safe)
    [void][IO.Directory]::CreateDirectory($folder)
    $number = 0; $files = @{}
    $steps = @(foreach ($item in $items) {
        $step = @{ Tipo = $item.Tipo; Ruta = $item.Ruta; Valor = $item.Valor; Admin = [bool]$item.Admin }
        if ($item.Tipo -eq 'Tarea') {
            $number++
            $step.Archivo = Join-Path $folder ('{0:00}.xml' -f $number)
            $cut = $item.Ruta.LastIndexOf('\')
            try { [IO.File]::WriteAllText($step.Archivo, [string](Export-ScheduledTask -TaskPath $item.Ruta.Substring(0, $cut + 1) -TaskName $item.Ruta.Substring($cut + 1) -ErrorAction Stop), [Text.Encoding]::Unicode) }
            catch { throw "No pude guardar una copia de la tarea $($item.Ruta), así que no toqué nada." }
            $step; continue
        }
        $key = if ($item.Tipo -eq 'Servicio') { "HKLM\SYSTEM\CurrentControlSet\Services\$($item.Ruta)" } else { $item.Ruta }
        if (-not $files[$key]) {
            $number++
            $files[$key] = Join-Path $folder ('{0:00}.reg' -f $number)
            $process = Start-Process -FilePath "$env:SystemRoot\System32\reg.exe" -ArgumentList ('export "{0}" "{1}" /y' -f $key, $files[$key]) -WindowStyle Hidden -Wait -PassThru
            if ($process.ExitCode -ne 0) { throw "No pude guardar una copia de $key, así que no toqué nada." }
        }
        $step.Archivo = $files[$key]
        if ($item.Tipo -eq 'Valor') {
            $hive = if ($key -like 'HKLM*') { [Microsoft.Win32.Registry]::LocalMachine } else { [Microsoft.Win32.Registry]::CurrentUser }
            $open = $hive.OpenSubKey(($key -replace '^HK(LM|CU)\\', ''))
            if (-not $open) { continue }
            try {
                $data = $open.GetValue($item.Valor, $null, 'DoNotExpandEnvironmentNames')
                if ($null -eq $data) { continue }
                $step.Clase = [string]$open.GetValueKind($item.Valor)
                $step.Dato = if ($data -is [byte[]]) { [Convert]::ToBase64String($data) } else { $data }
            } finally { $open.Dispose() }
        }
        $step
    })
    return @{ Carpeta = $folder; Pasos = $steps }
}

# Lo que necesita permisos va en un PowerShell aparte, con un solo pedido de administrador. Corre las mismas
# funciones de arriba y comprueba que la lista sea la que se le pasó.
$elevatedScript = @'
$ErrorActionPreference = 'Stop'
__FUNCTIONS__
$bytes = [IO.File]::ReadAllBytes(__FILE__)
$sha = [Security.Cryptography.SHA256]::Create()
if ([BitConverter]::ToString($sha.ComputeHash($bytes)) -ne __HASH__) { exit 5 }
$point = ''
if (__POINT__) { $point = New-SystemPoint __POINT__ }
$failed = @()
$results = foreach ($item in (ConvertFrom-Json ([Text.Encoding]::UTF8.GetString($bytes))).Lista) {
    $failure = ''
    try {
        if (@($item.Tras | Where-Object { $failed -contains $_ }).Count) { throw 'La dejo hasta que se pueda quitar su carpeta.' }
        __ACTION__ $item __OWNER__
    } catch { $failure = $_.Exception.Message; $failed += $item.Indice }
    @{ Indice = $item.Indice; Error = $failure }
}
[IO.File]::WriteAllText(__RESULT__, (ConvertTo-Json @{ Lista = @($results); Punto = $point } -Depth 4), (New-Object Text.UTF8Encoding($false)))
'@

# $action: Remove-LeftoverItem, Restore-LeftoverItem, Set-StartupItem, Set-TweakValue, Optimize-Drive, Set-Launcher o Save-FrameTrace.
# $place: carpeta de trabajo. Lo que queda esperando mucho rato usa la suya, para no cruzarse con otro pedido.
# $point: nombre del punto de restauración que se crea antes, con el mismo permiso. Cómo salió queda en $script:lastPoint.
function Invoke-ElevatedRemoval($items, [string]$action = 'Remove-LeftoverItem', [string]$place = 'desinstalar', [string]$point = '') {
    $folder = Join-Path $dataFolder $place
    [void][IO.Directory]::CreateDirectory($folder)
    $list = Join-Path $folder 'lista.json'; $result = Join-Path $folder 'resultado.json'; $scriptFile = Join-Path $folder 'quitar.ps1'
    if ([IO.File]::Exists($result)) { [IO.File]::Delete($result) }
    $bytes = [Text.Encoding]::UTF8.GetBytes((ConvertTo-Json @{ Lista = @($items) } -Depth 5))
    [IO.File]::WriteAllBytes($list, $bytes)
    $sha = [Security.Cryptography.SHA256]::Create()
    $functions = @(foreach ($name in @('Test-AppPath', 'Test-AppKey', 'Move-InUse', 'Set-StartupItem', $action + $(if ($point) { 'New-SystemPoint' }) | Where-Object { $_ } | Select-Object -Unique)) { "function $name {`r`n$((Get-Command $name -CommandType Function).Definition)`r`n}" }) -join "`r`n"
    $script = $elevatedScript.Replace('__FUNCTIONS__', $functions).Replace('__ACTION__', $action).Replace('__POINT__', (ConvertTo-Literal $point)).Replace('__FILE__', (ConvertTo-Literal $list)).Replace('__RESULT__', (ConvertTo-Literal $result)).
        Replace('__HASH__', (ConvertTo-Literal ([BitConverter]::ToString($sha.ComputeHash($bytes))))).Replace('__OWNER__', (ConvertTo-Literal ([Security.Principal.WindowsIdentity]::GetCurrent().User.Value)))
    # El script es largo para la línea de comandos: va en un archivo y la línea lleva su huella.
    $body = [Text.Encoding]::UTF8.GetBytes($script)
    [IO.File]::WriteAllBytes($scriptFile, $body)
    $loader = "`$b=[IO.File]::ReadAllBytes($(ConvertTo-Literal $scriptFile)); if([BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash(`$b)) -ne '$([BitConverter]::ToString($sha.ComputeHash($body)))'){exit 5}; & ([scriptblock]::Create([Text.Encoding]::UTF8.GetString(`$b)))"
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($loader))
    $shell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    try {
        $process = Start-Process -FilePath $shell -Verb RunAs -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -EncodedCommand $encoded"
        $process.WaitForExit()
        $answer = Read-Json $result $null
        if (-not $answer) { throw 'No terminó el trabajo con permisos de administrador.' }
        $script:lastPoint = [string]$answer.Punto
        return @($answer.Lista)
    } finally {
        foreach ($file in $list, $result, $scriptFile) { try { [IO.File]::Delete($file) } catch { } }
    }
}

# Quita los restos elegidos. Los archivos van a la cuarentena y del registro queda una copia.
# $force: cierra lo que la esté usando y deja su entrada en la lista para el final, por si la carpeta no sale.
function Remove-AppLeftovers($app, $items, $progress, [bool]$force = $false) {
    $settings = Get-Settings
    $items = @($items)
    if ($force) {
        $isEntry = { param($item) $item.Tipo -eq 'Clave' -and $item.Ruta -match '\\CurrentVersion\\Uninstall\\[^\\]+$' }
        # Primero lo que la vuelve a abrir, después sus archivos y al final su entrada.
        $items = @($items | Where-Object { $_.Tipo -in 'Servicio', 'Tarea' }) + @($items | Where-Object { $_.Tipo -notin 'Servicio', 'Tarea' -and -not (& $isEntry $_) }) + @($items | Where-Object { & $isEntry $_ })
    }
    if ($progress) { $progress.Texto = 'Guardando una copia del registro…' }
    $backup = Backup-AppRegistry $app $items
    $id = (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0, 6)
    $work = @(for ($i = 0; $i -lt $items.Count; $i++) {
        $item = $items[$i]
        $target = if ($item.Tipo -in 'Carpeta', 'Archivo') { Join-Path (Get-QuarantineRoot $item.Ruta) "$id\$($i + 1)\$([IO.Path]::GetFileName($item.Ruta))" } else { '' }
        @{ Indice = $i; Tipo = $item.Tipo; Ruta = $item.Ruta; Valor = $item.Valor; Destino = $target; Admin = [bool]$item.Admin; Forzar = $force; Tras = @() }
    })
    if ($force) {
        $folders = @($work | Where-Object { $_.Tipo -eq 'Carpeta' -and $app.Carpeta -and ("$($app.Carpeta)\").StartsWith("$($_.Ruta)\", [StringComparison]::OrdinalIgnoreCase) } | ForEach-Object { $_.Indice })
        foreach ($item in $work) { if (& $isEntry $item) { $item.Tras = $folders } }
        foreach ($item in @($work | Where-Object { $_.Tipo -eq 'Carpeta' })) { Stop-FolderProcesses $item.Ruta $progress $app.Corto }
    }
    $errors = @{}
    if ($progress) { $progress.Texto = "Quitando lo que dejó $($app.Corto)…" }
    # Las carpetas de destino las creo yo, sin permisos elevados, para que sean del usuario.
    foreach ($item in $work) { if ($item.Destino) { [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($item.Destino)) } }
    $elevated = @($work | Where-Object { $_.Admin })
    foreach ($item in @($work | Where-Object { -not $_.Admin -and -not $_.Tras.Count })) {
        try { Remove-LeftoverItem $item '' }
        catch [UnauthorizedAccessException] { $elevated += $item }
        catch {
            # Al forzar, lo que sigue en uso se vuelve a intentar como administrador: puede ser un programa que yo no puedo cerrar.
            if ($_.Exception.InnerException -is [UnauthorizedAccessException] -or ($force -and $item.Destino)) { $elevated += $item } else { $errors[$item.Indice] = $_.Exception.Message }
        }
    }
    if ($elevated.Count) {
        $elevated = @($elevated | Sort-Object { $_.Indice })
        if ($progress) { $progress.Texto = 'Windows te va a pedir permiso para quitar lo que falta…' }
        try { foreach ($answer in (Invoke-ElevatedRemoval $elevated)) { if ($answer.Error) { $errors[[int]$answer.Indice] = $answer.Error } } }
        catch { foreach ($item in $elevated) { $errors[$item.Indice] = 'Hacía falta permiso de administrador.' } }
    }
    foreach ($item in @($work | Where-Object { -not $_.Admin -and $_.Tras.Count })) {
        if (@($item.Tras | Where-Object { $errors.ContainsKey($_) }).Count) { $errors[$item.Indice] = 'La dejo hasta que se pueda quitar su carpeta.'; continue }
        try { Remove-LeftoverItem $item '' } catch { $errors[$item.Indice] = $_.Exception.Message }
    }
    $elements = @($work | Where-Object { $_.Destino -and (Test-PathExists $_.Destino) } | ForEach-Object { @{ Original = $_.Ruta; Guardado = $_.Destino } })
    $bytes = [long](($items | Where-Object { $_.Tipo -in 'Carpeta', 'Archivo' } | Where-Object { -not (Test-PathExists $_.Ruta) } | Measure-Object Bytes -Sum).Sum)
    # Solo se puede deshacer lo que de verdad se quitó.
    $failed = @(foreach ($index in $errors.Keys) { "$($items[$index].Tipo)|$($items[$index].Ruta)|$($items[$index].Valor)" })
    $steps = @(if ($backup) { $backup.Pasos | Where-Object { "$($_.Tipo)|$($_.Ruta)|$($_.Valor)" -notin $failed } })
    if (-not $elements.Count) {
        # No se movió nada: no dejo carpetas vacías en la cuarentena.
        foreach ($item in $work) { if ($item.Destino) { try { $slot = [IO.Path]::GetDirectoryName($item.Destino); [IO.Directory]::Delete($slot); [IO.Directory]::Delete([IO.Path]::GetDirectoryName($slot)) } catch { } } }
    }
    if ($elements.Count -or $steps.Count) {
        $entry = @{
            Id = $id; Nombre = $(if ($force) { "$($app.Corto) (forzada)" } else { "Restos de $($app.Corto)" }); Motivo = $(if ($steps.Count) { 'Sus archivos y su registro: Restaurar devuelve todo' } else { 'Lo que dejó al desinstalarla' }); Categoria = 'restos'; Bytes = $bytes
            Fecha = (Get-Date).ToString('o'); Vence = (Get-Date).AddDays([int]$settings.DiasCuarentena).ToString('o'); Elementos = $elements; Papelera = $false
            Registro = $steps
        }
        if (-not $force -and $app.Tipo -eq 'Programa') { $entry.Programa = [string]$app.Corto }
        Save-Quarantine (@(Get-Quarantine) + $entry)
        if ($bytes) { Add-FreedRecord $bytes 'Cuarentena (Desinstalación)' }
    }
    Write-CleanupLog $(if ($force) { 'Desinstalación forzada' } else { 'Restos quitados' }) $app.Nombre $bytes "$($items.Count - $errors.Count) de $($items.Count)"
    return [pscustomobject]@{
        Quitados = $items.Count - $errors.Count; Bytes = $bytes; Respaldo = $(if ($backup) { $backup.Carpeta })
        Errores = @(foreach ($index in $errors.Keys) { "$($items[$index].Ruta): $($errors[$index])" })
    }
}

# ---------------------------------------------------------------- Restos de programas que ya no están

# Programas que se abrieron alguna vez y cuyo archivo ya no existe. Clave: nombre reducido; valor: la prueba.
function Get-GonePrograms {
    $records = @((Get-UsageRecords).Datos | Where-Object { $_.Clave.Length -gt 3 -and $_.Clave[1] -eq ':' } | ForEach-Object { @{ Ruta = $_.Clave; Fecha = $_.Fecha } })
    foreach ($entry in @(@('Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\MuiCache', '\.(FriendlyAppName|ApplicationCompany)$'),
                         @('Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Compatibility Assistant\Store', '$^'))) {
        $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($entry[0])
        if (-not $key) { continue }
        foreach ($name in $key.GetValueNames()) { if ($name -match '^[A-Za-z]:\\') { $records += @{ Ruta = ($name -replace $entry[1], ''); Fecha = $null } } }
        $key.Dispose()
    }
    $gone = @{}; $alive = @{}
    foreach ($record in $records) {
        $path = $record.Ruta
        if ($path -notmatch '(?i)\.exe$' -or $path.StartsWith($windowsPrefix, [StringComparison]::OrdinalIgnoreCase)) { continue }
        if ($path -match '(?i)\\(WindowsApps|Temp|Package Cache|Downloads|Descargas)\\' -or $path -match '(?i)(unins\w*|setup[^\\]*|install[^\\]*|update[^\\]*)\.exe$') { continue }
        # Con la unidad desenchufada no sé si el programa sigue ahí.
        if (-not [IO.Directory]::Exists([IO.Path]::GetPathRoot($path))) { continue }
        $tokens = @(ConvertTo-AppToken ([IO.Path]::GetFileNameWithoutExtension($path)))
        $folder = [IO.Path]::GetDirectoryName($path)
        if ((Split-Path $folder -Leaf) -notmatch '^[\d\.]+$') { $tokens += ConvertTo-AppToken (Split-Path $folder -Leaf) }
        foreach ($token in $tokens) {
            if ($token.Length -lt 4 -or $token -in $genericTokens) { continue }
            # Si el programa existe en algún lado (se mudó o se actualizó), no es un resto.
            if ([IO.File]::Exists($path) -or [IO.Directory]::Exists($folder)) { $alive[$token] = $true; continue }
            if (-not $gone[$token] -or ($record.Fecha -and (-not $gone[$token].Fecha -or $record.Fecha -gt $gone[$token].Fecha))) { $gone[$token] = $record }
        }
    }
    foreach ($token in @($alive.Keys)) { $gone.Remove($token) }
    return $gone
}

# Carpetas de datos que dejaron esos programas. Cada sugerencia lleva en Detalle las pruebas que encontré.
function Get-OrphanSuggestions($settings, $learning, $apps) {
    $gone = Get-GonePrograms
    if (-not $gone.Count) { return }
    if ($null -eq $apps) { $apps = @(Get-InstalledApps $null) }
    $taken = @{}; $folders = @()
    foreach ($app in $apps) {
        $identity = Get-AppIdentity $app
        foreach ($token in @($identity.Fuerte) + @($identity.Debil) + @($identity.Empresa)) { $taken[$token] = $true }
        if ($app.Paquete) { $taken[(ConvertTo-AppToken (($app.Paquete -split '_')[0] -split '\.')[-1])] = $true }
        if ($app.Carpeta) { $folders += $app.Carpeta }
    }
    $running = Get-RunningNames
    foreach ($root in @($localAppData, "$localAppData`Low", $roamingAppData, $env:ProgramData, "$localAppData\Programs")) {
        foreach ($child in @(Get-ChildFolders $root)) {
            $name = [IO.Path]::GetFileName($child)
            $token = ConvertTo-AppToken $name
            $proof = $gone[$token]
            if (-not $proof -or $taken[$token] -or $token -in $genericTokens) { continue }
            if (-not (Test-AppPath $child) -or -not (Test-SafePath $child) -or (Test-Excluded $settings $child)) { continue }
            if (@($folders | Where-Object { $_.StartsWith("$child\", [StringComparison]::OrdinalIgnoreCase) }).Count) { continue }
            if (@($running | Where-Object { (ConvertTo-AppToken $_) -eq $token }).Count) { continue }
            $use = Get-LastUse $child
            if ($use.Bytes -lt 1MB -or ((Get-Date) - $use.Ultimo).TotalDays -lt 7) { continue }
            $suggestion = New-Suggestion 'restos' "Restos de $name" @($child) $use.Bytes $use.Ultimo "Lo dejó $name, que ya no está instalado" 55 $learning
            $suggestion | Add-Member NoteProperty Detalle @(
                $(if ($proof.Fecha) { "Abriste $($proof.Ruta) por última vez el $(([DateTime]$proof.Fecha).ToString('d/M/yyyy')), y ese programa ya no existe." } else { "Windows recuerda a $($proof.Ruta), y ese programa ya no existe." })
                "La carpeta «$name» se llama igual que ese programa."
                'No encontré ninguna aplicación instalada con ese nombre ni de esa empresa.'
                "Nada cambió adentro desde el $($use.Ultimo.ToString('d/M/yyyy'))."
            )
            $suggestion
        }
    }
}

# ---------------------------------------------------------------- Programas que arrancan con Windows

function Get-StartupState([Microsoft.Win32.RegistryKey]$hive, [string]$place, [string]$name) {
    $key = $hive.OpenSubKey("SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\$place")
    if (-not $key) { return $true }
    try { $data = $key.GetValue($name) } finally { $key.Dispose() }
    # Sin dato, o con el primer número par, está encendido.
    return -not ($data -is [byte[]] -and $data.Length -and ($data[0] -band 1))
}

# ¿Lo encendió la persona en el Administrador de tareas? Ahí queda anotado a mano; un programa que se vuelve a anotar solo no lo toca.
function Test-StartupChosen($item) {
    $sub = [string]$item.Ruta -replace '^HK(LM|CU)\\', ''
    $hive = if ($item.Ruta -like 'HKLM*') { [Microsoft.Win32.Registry]::LocalMachine } else { [Microsoft.Win32.Registry]::CurrentUser }
    $key = $hive.OpenSubKey($sub)
    if (-not $key) { return $false }
    try {
        if ($item.Tipo -eq 'Store') { return $key.GetValue('State') -eq 2 }
        $data = $key.GetValue([string]$item.Valor)
        return $data -is [byte[]] -and $data.Length -gt 0 -and -not ($data[0] -band 1)
    } finally { $key.Dispose() }
}

# El Administrador de tareas y la app escriben en el mismo lugar de Windows: manda lo último que hizo la persona, sea donde sea.
# Lo que la app había apagado y ahora está encendido deja de contar como apagado por la app.
function Sync-StartupChoices($items) {
    $settings = Get-Settings; $saved = @($settings.ArranqueApagado | Where-Object { $_ })
    if (-not $saved.Count) { return }
    $on = @{}; foreach ($item in @($items | Where-Object { $_.Encendido })) { $on["$($item.Tipo)|$($item.Ruta)|$($item.Valor)"] = $item }
    $back = @($saved | Where-Object { $on["$($_.Tipo)|$($_.Ruta)|$($_.Valor)"] })
    if (-not $back.Count) { return }
    $settings.ArranqueApagado = @($saved | Where-Object { -not $on["$($_.Tipo)|$($_.Ruta)|$($_.Valor)"] })
    Save-Settings $settings
    foreach ($entry in $back) {
        $item = $on["$($entry.Tipo)|$($entry.Ruta)|$($entry.Valor)"]
        if ((Test-StartupChosen $item) -and (Test-Path Function:\Remove-OffPiece)) { Remove-OffPiece $item }
    }
}

# Todo lo que se abre solo al iniciar sesión. Con la lista de aplicaciones agrega cuánto se usa cada una.
function Get-StartupItems($apps) {
    $user = [Microsoft.Win32.Registry]::CurrentUser; $machine = [Microsoft.Win32.Registry]::LocalMachine
    $found = New-Object Collections.Generic.List[object]
    $add = {
        param($type, $title, $command, $place, $name, $on, $admin, $source, $icon)
        $file = ''
        if ($command) {
            $file = [string](Split-UninstallCommand ([Environment]::ExpandEnvironmentVariables($command))).Archivo
            if ($file -and -not [IO.Path]::IsPathRooted($file)) { $full = Join-Path ([Environment]::SystemDirectory) $file; if ([IO.File]::Exists($full)) { $file = $full } }
        }
        $found.Add([pscustomobject]@{
            Id = "$place|$name"; Tipo = $type; Nombre = $title; Comando = $command; Programa = $file; Ruta = $place; Valor = $name
            Encendido = [bool]$on; Admin = [bool]$admin; Origen = $source; Icono = $(if ($icon) { $icon } elseif ($file) { "$file|0" } else { '' })
            Editor = ''; UltimoUso = $null; EnUso = $false; Motivo = ''; Cuidado = $false; Sobra = $false; Demora = $null; Nivel = ''
        })
    }
    $approved = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved'
    foreach ($entry in @(@($user, 'HKCU', 'SOFTWARE\Microsoft\Windows\CurrentVersion\Run', 'Run', 'Solo vos'),
                         @($machine, 'HKLM', 'SOFTWARE\Microsoft\Windows\CurrentVersion\Run', 'Run', 'Todos los usuarios'),
                         @($machine, 'HKLM', 'SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run', 'Run32', 'Todos los usuarios'))) {
        $key = $entry[0].OpenSubKey($entry[2])
        if (-not $key) { continue }
        foreach ($name in $key.GetValueNames()) {
            $command = [string]$key.GetValue($name)
            # La propia app se maneja desde Ajustes.
            if (-not $name -or -not $command.Trim() -or $name -eq 'LimpiadorIA') { continue }
            & $add 'Registro' $name $command "$($entry[1])\$approved\$($entry[3])" $name (Get-StartupState $entry[0] $entry[3] $name) ($entry[1] -eq 'HKLM') $entry[4] ''
        }
        $key.Dispose()
    }
    $shell = New-Object -ComObject WScript.Shell
    foreach ($entry in @(@($user, 'HKCU', 'Startup', 'Solo vos'), @($machine, 'HKLM', 'CommonStartup', 'Todos los usuarios'))) {
        $folder = [Environment]::GetFolderPath($entry[2])
        if (-not $folder -or -not [IO.Directory]::Exists($folder)) { continue }
        foreach ($file in [IO.Directory]::GetFiles($folder)) {
            $name = [IO.Path]::GetFileName($file)
            if ($name -eq 'desktop.ini') { continue }
            $target = $file
            if ($file -match '(?i)\.lnk$') { try { $link = $shell.CreateShortcut($file).TargetPath; if ($link) { $target = $link } } catch { } }
            & $add 'Carpeta' ([IO.Path]::GetFileNameWithoutExtension($name)) "`"$target`"" "$($entry[1])\$approved\StartupFolder" $name (Get-StartupState $entry[0] 'StartupFolder' $name) ($entry[1] -eq 'HKLM') $entry[3] ''
        }
    }
    [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($shell)
    # Apps de la Store: cada una anota sus tareas de arranque con un estado (2 = encendida).
    $names = @{}; $ids = @{}
    try { foreach ($entry in Get-StartEntries) { if ($entry.AppID -match '^(.+_[a-z0-9]{13})!' -and -not $names[$Matches[1]]) { $names[$Matches[1]] = $entry.Name; $ids[$Matches[1]] = $entry.AppID } } } catch { }
    $base = 'Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\SystemAppData'
    $root = $user.OpenSubKey($base)
    if ($root) {
        foreach ($family in $root.GetSubKeyNames()) {
            if (-not $names[$family]) { continue }
            $package = $root.OpenSubKey($family)
            foreach ($task in $package.GetSubKeyNames()) {
                $key = $package.OpenSubKey($task)
                if (-not $key) { continue }
                $state = $key.GetValue('State'); $key.Dispose()
                # 3 y 4 los fija una directiva de la empresa: no se pueden cambiar.
                if ($null -eq $state -or $state -notin 0, 1, 2) { continue }
                & $add 'Store' $names[$family] '' "HKCU\$base\$family\$task" $family ($state -eq 2) $false 'Microsoft Store' "shell:AppsFolder\$($ids[$family])"
            }
            $package.Dispose()
        }
        $root.Dispose()
    }

    foreach ($item in $found) {
        $owner = $null
        if ($item.Tipo -eq 'Store') { $owner = @($apps | Where-Object { $_.Paquete -eq $item.Valor }) | Select-Object -First 1 }
        elseif ($item.Programa) {
            $owner = @($apps | Where-Object { $_.Carpeta -and $item.Programa.StartsWith("$($_.Carpeta)\", [StringComparison]::OrdinalIgnoreCase) } | Sort-Object { $_.Carpeta.Length } -Descending) | Select-Object -First 1
            if ([IO.File]::Exists($item.Programa)) { try { $item.Editor = ([string][Diagnostics.FileVersionInfo]::GetVersionInfo($item.Programa).CompanyName).Trim() } catch { } }
        }
        if ($owner) { $item.UltimoUso = $owner.UltimoUso; $item.EnUso = $owner.EnUso; if (-not $item.Editor) { $item.Editor = [string]$owner.Editor } }
        # «SecurityHealth» o «electron.app.X» dicen poco: si sé de quién es, va su nombre.
        if ($item.Nombre -eq 'SecurityHealth') { $item.Nombre = 'Seguridad de Windows' }
        elseif ($owner -and $item.Tipo -eq 'Registro' -and $item.Nombre -notmatch ' ') { $item.Nombre = $owner.Corto }
        $item.Cuidado = $item.Programa.StartsWith($windowsPrefix, [StringComparison]::OrdinalIgnoreCase) -or
            "$($item.Nombre) $($item.Editor)" -match '(?i)security|defender|antivirus|realtek|rtk|synaptics|\belan\b|nahimic|dolby|kaspersky|bitdefender|avast|\bavg\b|\beset\b|malwarebytes|mcafee|norton'
        if ($owner) { $item.Nivel = [string]$owner.Nivel }
        $days = if ($item.UltimoUso) { ((Get-Date) - $item.UltimoUso).TotalDays } else { $null }
        # Con la unidad desenchufada no sé si el programa sigue ahí.
        $gone = $false
        try { $gone = $item.Programa -match '^[A-Za-z]:\\' -and -not [IO.File]::Exists($item.Programa) -and [IO.Directory]::Exists([IO.Path]::GetPathRoot($item.Programa)) } catch { }
        if (-not $item.Encendido) { $item.Motivo = 'Apagada: no se abre sola.' }
        elseif ($gone) { $item.Motivo = 'Su programa ya no existe: podés apagarla sin problema.'; $item.Sobra = $true }
        elseif ($item.Cuidado) { $item.Motivo = 'Es de Windows, de la seguridad o del sonido: mejor dejala encendida.' }
        elseif ($owner -and $owner.Nivel -eq 'Poco' -and $null -ne $days -and $days -ge $unusedAppDays) { $item.Motivo = "No la abrís desde $(Format-Age $item.UltimoUso). Apagada, la abrís vos cuando la necesites."; $item.Sobra = $true }
        elseif ($owner -and $owner.Nivel -eq 'Mucho') { $item.Motivo = 'La usás mucho: te conviene que ya esté abierta.' }
        else { $item.Motivo = 'Si la apagás, sigue instalada: solo deja de abrirse sola.' }
    }
    # Lo que midió Diagnóstico en los últimos arranques, si ya hay alguno.
    try {
        if (Get-Command Get-StartupCosts -ErrorAction SilentlyContinue) {
            $costs = Get-StartupCosts $found
            foreach ($item in $found) { if ($costs.ContainsKey($item.Id)) { $item.Demora = $costs[$item.Id]; if ($item.Demora -ge 2) { $item.Motivo += " Al prender usa $('{0:0.#}' -f $item.Demora) s de procesador." } } }
        }
    } catch { }
    return @($found | Sort-Object Nombre)
}

# ---------------------------------------------------------------- Actualizar con winget

function Get-WingetPath {
    $alias = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\winget.exe'
    if ([IO.File]::Exists($alias)) { return $alias }
    $command = Get-Command winget.exe -ErrorAction SilentlyContinue
    if ($command) { return $command.Source }
    return $null
}

# winget escribe en UTF-8: leído de otra forma, un nombre con acentos corre las columnas de su renglón.
function Invoke-Winget([string]$arguments) {
    $winget = Get-WingetPath
    if (-not $winget) { throw 'Esta PC no tiene winget, el instalador de aplicaciones de Windows. Se consigue gratis en la Microsoft Store como «Instalador de aplicación».' }
    $info = New-Object Diagnostics.ProcessStartInfo($winget, $arguments)
    $info.UseShellExecute = $false; $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true; $info.StandardOutputEncoding = [Text.Encoding]::UTF8
    $process = [Diagnostics.Process]::Start($info)
    try {
        $text = $process.StandardOutput.ReadToEnd()
        $process.WaitForExit()
        return [pscustomobject]@{ Codigo = $process.ExitCode; Lineas = @($text -split "`n" | ForEach-Object { $_.TrimEnd("`r") }) }
    } finally { $process.Dispose() }
}

function Get-WingetReason([int]$code) {
    switch ($code) {
        0 { '' }
        -1978335189 { 'ya estaba al día' }
        -1978335135 { 'ya estaba instalada' }
        -1978335212 { 'winget ya no la encuentra' }
        -1978334967 { 'hay que cerrarla primero' }
        -1978334966 { 'hay que reiniciar la compu para terminar' }
        -1978335215 { 'no diste permiso' }
        default { "su instalador terminó con el código $code" }
    }
}

# Busca en winget los programas que se quitaron. Devuelve las coincidencias de cada uno; Exacta: el nombre es el mismo.
function Find-WingetPackages([string[]]$names, $progress) {
    foreach ($name in $names) {
        $clean = (Get-CleanAppName $name) -replace '["\\]', ''
        if ($clean.Trim().Length -lt 2) { continue }
        if ($progress) { $progress.Texto = "Buscando $clean en winget…" }
        $answer = Invoke-Winget "search --name `"$clean`" --source winget --accept-source-agreements --disable-interactivity"
        if ($answer.Codigo -eq -1978335212) { continue }
        if ($answer.Codigo) { throw "winget no pudo buscar (código $($answer.Codigo)). Fijate si hay internet y probá de nuevo." }
        $token = ConvertTo-AppToken $clean
        ConvertFrom-WingetTable $answer.Lineas 3 |
            ForEach-Object { [pscustomobject]@{ Programa = $name; Nombre = $_.Nombre; Id = $_.Id; Version = $_.Version; Exacta = ((ConvertTo-AppToken $_.Nombre) -eq $token) } } |
            Sort-Object { -not $_.Exacta }, { $_.Nombre.Length } | Select-Object -First 6
    }
}

function Install-WingetPackages($packages, $progress) {
    $index = 0
    foreach ($package in @($packages)) {
        $index++
        if ([string]$package.Id -notmatch '^[\w.+\-]+$') { throw "Identificador no válido: $($package.Id)" }
        if ($progress) { $progress.Texto = "Instalando $($package.Nombre)…"; $progress.Hecho = $index - 1; $progress.Total = @($packages).Count }
        $answer = Invoke-Winget "install --id $($package.Id) --exact --source winget --silent --accept-package-agreements --accept-source-agreements --disable-interactivity"
        if (-not $answer.Codigo) { Write-CleanupLog 'Reinstalada con winget' $package.Nombre 0 "$($package.Id) $($package.Version)" }
        [pscustomobject]@{ Nombre = $package.Nombre; Id = $package.Id; Ok = ($answer.Codigo -eq 0); Motivo = Get-WingetReason $answer.Codigo }
    }
}

# El programa que hay que volver a instalar después de restaurar esta entrada, o nada. Forzada, la entrada ya lo trae entero.
function Get-ReinstallName($entry) {
    if ($entry.Programa) { return [string]$entry.Programa }
    # Las entradas de antes de la 2.7.0 no lo anotaban.
    if ($entry.Categoria -eq 'restos' -and $entry.ContainsKey('Registro') -and [string]$entry.Nombre -match '^(?:Restos de|Leftovers of) (.+)$') { return $Matches[1] }
    return $null
}

# Lee las tablas de winget (upgrade: 4 columnas o más; search: 3). Los títulos cambian con el idioma; la posición, no.
function ConvertFrom-WingetTable([string[]]$lines, [int]$least = 4) {
    $lines = @($lines | ForEach-Object { ([string]$_ -split "`r")[-1] })
    $rule = -1
    for ($i = 1; $i -lt $lines.Count; $i++) { if ($lines[$i] -match '^-{10,}\s*$') { $rule = $i; break } }
    if ($rule -lt 1) { return @() }
    $starts = @([regex]::Matches($lines[$rule - 1], '\S+') | ForEach-Object { $_.Index })
    if ($starts.Count -lt $least) { return @() }
    $cut = {
        param($line, $column)
        if ($column -ge $starts.Count) { return '' }
        if ($starts[$column] -ge $line.Length) { return '' }
        $end = if ($column + 1 -lt $starts.Count) { [Math]::Min($starts[$column + 1], $line.Length) } else { $line.Length }
        $line.Substring($starts[$column], $end - $starts[$column]).Trim()
    }
    for ($i = $rule + 1; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        # La tabla termina en el primer renglón vacío; después vienen el total y otras listas.
        if (-not $line.Trim()) { break }
        if ($line.Length -le $starts[$least - 1]) { continue }
        $id = & $cut $line 1
        if (-not $id -or $id -match '[\s…]') { continue }
        [pscustomobject]@{
            Nombre = (& $cut $line 0) -replace '…$', ''; Id = $id; Version = & $cut $line 2; Nueva = & $cut $line 3
            Origen = $(if ($starts.Count -gt 4) { & $cut $line 4 } else { '' })
        }
    }
}

function Get-WingetUpgrades {
    $answer = Invoke-Winget 'upgrade --include-unknown --accept-source-agreements --disable-interactivity'
    return @(ConvertFrom-WingetTable $answer.Lineas | Where-Object { $_.Id -notmatch '(?i)CleanIA' })
}

# Actualiza de a una. Algunas piden permiso de administrador: Windows pregunta por cada una.
function Update-WingetApps($apps, $progress) {
    $index = 0
    foreach ($app in @($apps)) {
        $index++
        if ($progress) { $progress.Texto = "Actualizando $($app.Nombre)…"; $progress.Hecho = $index - 1; $progress.Total = @($apps).Count }
        if ([string]$app.Id -notmatch '^[\w.+\-]+$') { throw "Identificador no válido: $($app.Id)" }
        $code = (Invoke-Winget "upgrade --id $($app.Id) --exact --silent --accept-package-agreements --accept-source-agreements --disable-interactivity").Codigo
        if (-not $code) { Write-CleanupLog 'Actualizada con winget' $app.Nombre 0 "$($app.Version) -> $($app.Nueva)" }
        [pscustomobject]@{ Nombre = $app.Nombre; Id = $app.Id; Ok = ($code -eq 0); Motivo = Get-WingetReason $code }
    }
}

# Lo que la app apagó del arranque, para poder volver todo como estaba (ver Diagnostico.ps1).
function Register-StartupOff($item, [bool]$on) {
    $settings = Get-Settings; $key = "$($item.Tipo)|$($item.Ruta)|$($item.Valor)"
    $settings.ArranqueApagado = @($settings.ArranqueApagado | Where-Object { $_ -and "$($_.Tipo)|$($_.Ruta)|$($_.Valor)" -ne $key })
    if (-not $on) { $settings.ArranqueApagado += @{ Tipo = [string]$item.Tipo; Ruta = [string]$item.Ruta; Valor = [string]$item.Valor; Nombre = [string]$item.Nombre; Admin = [bool]$item.Admin; Fecha = (Get-Date).ToString('o') } }
    Save-Settings $settings
}

# Apaga varios juntos: lo de todos los usuarios va en un solo pedido de permiso.
# Devuelve cuáles se apagaron y cuáles no, con el motivo.
function Disable-StartupItems($items) {
    $done = New-Object Collections.Generic.List[object]
    $own = @($items | Where-Object { -not $_.Admin }); $shared = @($items | Where-Object { $_.Admin })
    foreach ($item in $own) {
        try {
            Set-StartupItem @{ Indice = 0; Tipo = $item.Tipo; Ruta = $item.Ruta; Valor = $item.Valor; Encender = $false } ''
            Write-CleanupLog 'Arranque apagado' $item.Nombre 0 $item.Comando; Register-StartupOff $item $false
            $done.Add([pscustomobject]@{ Nombre = $item.Nombre; Ok = $true; Error = $null })
        } catch { $done.Add([pscustomobject]@{ Nombre = $item.Nombre; Ok = $false; Error = $_.Exception.Message }) }
    }
    if ($shared.Count) {
        $index = 0
        $changes = @(foreach ($item in $shared) { @{ Indice = $index++; Tipo = $item.Tipo; Ruta = $item.Ruta; Valor = $item.Valor; Encender = $false } })
        $answers = @()
        try { $answers = @(Invoke-ElevatedRemoval $changes 'Set-StartupItem') } catch { }
        for ($i = 0; $i -lt $shared.Count; $i++) {
            $answer = @($answers | Where-Object { [int]$_.Indice -eq $i })[0]
            if ($answer -and -not $answer.Error) {
                Write-CleanupLog 'Arranque apagado' $shared[$i].Nombre 0 $shared[$i].Comando; Register-StartupOff $shared[$i] $false
                $done.Add([pscustomobject]@{ Nombre = $shared[$i].Nombre; Ok = $true; Error = $null })
            } else {
                $done.Add([pscustomobject]@{ Nombre = $shared[$i].Nombre; Ok = $false; Error = $(if ($answer) { [string]$answer.Error } else { 'no diste permiso' }) })
            }
        }
    }
    return $done.ToArray()
}

# Prende o apaga uno. Lo de todos los usuarios necesita permiso de administrador.
function Switch-StartupItem($item, [bool]$on) {
    $change = @{ Indice = 0; Tipo = $item.Tipo; Ruta = $item.Ruta; Valor = $item.Valor; Encender = $on }
    if ($item.Admin) {
        try { $answer = @(Invoke-ElevatedRemoval @($change) 'Set-StartupItem') } catch { throw 'Hacía falta permiso de administrador, así que no cambié nada.' }
        if ($answer[0].Error) { throw $answer[0].Error }
    } else { Set-StartupItem $change '' }
    # Si lo prendés vos, deja de vigilarse (ver Optimizar.ps1, que se carga después).
    if ($on -and (Test-Path Function:\Remove-OffPiece)) { Remove-OffPiece $item }
    Write-CleanupLog $(if ($on) { 'Arranque encendido' } else { 'Arranque apagado' }) $item.Nombre 0 $item.Comando
    Register-StartupOff $item $on
}
