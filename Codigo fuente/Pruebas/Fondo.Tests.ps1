# Lo de Windows, cerrar y volver a abrir, la limpieza a fondo y la automática en C#: cada cosa se compara con el motor.
# Los programas que se cierran son de mentira y se compilan acá: no se toca ninguno de verdad.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('AutoClean' -as [type])) { Add-Type -Path (& (Join-Path $source 'Fuentes.ps1')) -ReferencedAssemblies System.Windows.Forms, System.Drawing }
    foreach ($file in 'Motor.ps1', 'Cuidado.ps1') { . (Join-Path $source $file) }
    $home_ = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) ('PruebaCIA-fondo-' + [guid]::NewGuid().ToString('N').Substring(0, 8)); [void][IO.Directory]::CreateDirectory($home_)
    # Todo lo que el motor escribe va a una carpeta de prueba.
    function Set-Box { $script:box = Join-Path $home_ ([guid]::NewGuid().ToString('N').Substring(0, 8)); [void][IO.Directory]::CreateDirectory($box) }
    $empty = { New-Object Collections.Hashtable ([StringComparer]::CurrentCultureIgnoreCase) }
    $recent = @{ Fecha = (Get-Date).ToString('o'); Lista = @() }
    $never = @{}; foreach ($key in $Categories.Keys) { $never[$key] = 'Nunca' }

    # Con «pregunta» no se deja cerrar; con «bandeja» se esconde en lugar de cerrarse.
    $code = @'
using System; using System.IO; using System.Windows.Forms;
public static class Fake {
    [STAThread] public static void Main(string[] args) {
        string mode = Path.GetFileNameWithoutExtension(Application.ExecutablePath); File.AppendAllText(Application.ExecutablePath + ".log", "[" + string.Join(" ", args) + "]");
        var form = new Form { Text = "Tero", Width = 200, Height = 100 };
        form.FormClosing += delegate(object s, FormClosingEventArgs e) { if (mode.EndsWith("pregunta")) e.Cancel = true; if (mode.EndsWith("bandeja")) { e.Cancel = true; form.Hide(); } };
        Application.Run(form);
    }
}
'@
    $apps = Join-Path $home_ 'apps'; [void][IO.Directory]::CreateDirectory($apps); $base = Join-Path $apps 'teronormal.exe'
    Add-Type -TypeDefinition $code -ReferencedAssemblies System.Windows.Forms -OutputAssembly $base -OutputType WindowsApplication
    foreach ($name in 'teropregunta', 'terobandeja') { Copy-Item $base (Join-Path $apps "$name.exe") }
    function Get-FakeId([string]$name) { @(Get-Process $name -ErrorAction SilentlyContinue | ForEach-Object Id) }
    function Start-Fake([string]$name) {
        $process = Start-Process (Join-Path $apps "$name.exe") -ArgumentList '--perfil uno' -PassThru
        for ($i = 0; $i -lt 40; $i++) { if (@([AppCloser]::WithWindows([int[]]@($process.Id), $true)).Count) { break }; Start-Sleep -Milliseconds 250 }; return $process.Id
    }
    function New-Entry([string]$name) {
        $cache = "$box\cache-$name"; [void][IO.Directory]::CreateDirectory($cache); [IO.File]::WriteAllText("$cache\dato.bin", 'basura')
        $entry = New-Object CacheEntry -Property @{ Id = $name; Name = $name; Category = 'apps'; Process = "^$name`$" }; $entry.Paths.Add($cache); $list = New-Object 'Collections.Generic.List[CacheEntry]'; $list.Add($entry); return , $list
    }
    function New-Row([string]$id, [string]$category, [long]$bytes, [bool]$open, [string]$path, $admin) {
        $entry = New-Object CacheEntry -Property @{ Id = $id; Name = "Origen $id"; Category = $category }; if ($admin) { $entry.Admin = $admin }; $entry.Paths.Add($path)
        New-Object CacheRow -Property @{ Entry = $entry; Bytes = $bytes; Files = 1; Open = $open; Unmeasured = ($admin -eq 'componentes') }
        [pscustomobject]@{ Id = $id; Nombre = "Origen $id"; Categoria = $category; Bytes = $bytes; Archivos = 1; Abierta = $open; SinMedir = ($admin -eq 'componentes'); Entrada = [pscustomobject]@{ Admin = $admin; Rutas = @($path) } }
    }
}
AfterAll { Get-Process teronormal, teropregunta, terobandeja -ErrorAction SilentlyContinue | Stop-Process -Force; Start-Sleep -Milliseconds 500; [void][FileTools]::DeleteTree($home_) }

Describe 'Lo de Windows en C#' {
    BeforeEach {
        Set-Box; $old = (Get-Date).AddDays(-5)
        foreach ($name in 'SoftwareDistribution\Download\a\b.cab', 'SoftwareDistribution\otro.dat', 'Logs\CBS\CbsPersist_1.log', 'Logs\CBS\CBS.log', 'Minidump\1.dmp', 'Minidump\nota.txt', 'LiveKernelReports\x\2.dmp', 'MEMORY.DMP', 'Temp\t.tmp') { [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName("$box\$name")); [IO.File]::WriteAllText("$box\$name", 'xx'); [IO.File]::SetLastWriteTime("$box\$name", $old) }
        [IO.File]::WriteAllText("$box\Minidump\nuevo.dmp", 'xx')
    }
    It 'ofrece las mismas partes que el motor' {
        (@([WindowsParts]::Catalog() | ForEach-Object { "$($_.Id)|$($_.Name)|$($_.Admin)|$($_.Paths[0])" }) -join "`n") | Should -Be (@(Get-WindowsCatalog | ForEach-Object { "$($_.Id)|$($_.Nombre)|$($_.Admin)|$($_.Rutas[0])" }) -join "`n")
    }
    It 'encuentra y borra solo lo suyo: <Part>' -ForEach @(@{ Part = 'descargas'; Count = 1 }, @{ Part = 'registros'; Count = 4 }) {
        $mine = @([WindowsParts]::Files($box, $Part) | ForEach-Object { $_.FullName } | Sort-Object); $mine.Count | Should -Be $Count; ($mine -join "`n") | Should -Be (@(Get-WindowsLeftFiles $box $Part | ForEach-Object { $_.FullName } | Sort-Object) -join "`n")
        $before = @([IO.Directory]::GetFiles($box, '*', 'AllDirectories')).Count; $done = [WindowsParts]::Clear($box, $Part, $false); $done.Files | Should -Be $Count; $done.Bytes | Should -Be (2 * $Count); $done.Failed | Should -Be 0
        @([IO.Directory]::GetFiles($box, '*', 'AllDirectories')).Count | Should -Be ($before - $Count); foreach ($path in $mine) { [IO.File]::Exists($path) | Should -Be $false }
    }
    It 'no entra por un enlace de carpeta' {
        $out = "$home_\afuera-$([guid]::NewGuid().ToString('N').Substring(0, 6))"; [void][IO.Directory]::CreateDirectory($out); [IO.File]::WriteAllText("$out\mio.txt", 'x'); & "$env:SystemRoot\System32\cmd.exe" /d /c mklink /J "$box\SoftwareDistribution\Download\enlace" "$out" | Out-Null
        [WindowsParts]::Clear($box, 'descargas', $false).Files | Should -Be 1; [IO.File]::Exists("$out\mio.txt") | Should -BeTrue; [IO.Directory]::Delete("$box\SoftwareDistribution\Download\enlace")
    }
    It 'rechaza una parte que no conoce' { { [WindowsParts]::Clear($box, 'system32', $false) } | Should -Throw }
    It 'elige los mismos controladores viejos que el motor' {
        $data = @(@('nv.inf_1', 'oem1.inf', 'N', 'V', 10, 1), @('nv.inf_2', 'oem2.inf', 'N', 'V', 30, 1), @('nv.inf_3', 'oem3.inf', 'N', 'V', 30, 5), @('NV.INF_4', 'OEM4.inf', 'n', 'v', 20, 9), @('nv.inf_5', 'nv.inf', 'N', 'V', 1, 1), @('otro.inf_1', 'oem9.inf', 'N', 'V', 1, 1), @('nv.inf_6', 'oem6.inf', 'Otra', 'V', 1, 1), @('nv.inf_7', 'oem7.inf', 'N', 'Audio', 1, 1))
        [void][IO.Directory]::CreateDirectory("$box\System32\DriverStore\FileRepository\nv.inf_1\sub"); [IO.File]::WriteAllText("$box\System32\DriverStore\FileRepository\nv.inf_1\sub\a.sys", '12345'); $all = New-Object 'Collections.Generic.List[WindowsParts+Driver]'
        $theirs = foreach ($one in $data) { $all.Add((New-Object 'WindowsParts+Driver' -Property @{ Folder = $one[0]; Inf = $one[1]; Maker = $one[2]; Kind = $one[3]; Date = $one[4]; Version = $one[5] })); [pscustomobject]@{ Carpeta = $one[0]; Inf = $one[1]; Marca = $one[2]; Clase = $one[3]; Fecha = [long]$one[4]; Version = [uint64]$one[5] } }
        $mine = @([WindowsParts]::Old($box, $all) | ForEach-Object { "$($_.Inf) $($_.Bytes)" } | Sort-Object); ($mine -join ';') | Should -Be 'oem1.inf 5;oem2.inf 0;OEM4.inf 0'; ($mine -join ';') | Should -Be (@(Get-OldDriverPackages $box $theirs | ForEach-Object { "$($_.Inf) $($_.Bytes)" } | Sort-Object) -join ';')
    }
}

Describe 'Cerrar y volver a abrir en C#' {
    BeforeEach { Set-Box; Write-Json "$box\ajustes.json" @{ InstalacionesIA = $recent }; $cleaner = New-Object Cleaner $box }
    AfterEach { Get-Process teronormal, teropregunta, terobandeja -ErrorAction SilentlyContinue | Stop-Process -Force; Start-Sleep -Milliseconds 300 }
    It 'arma los mismos argumentos que el motor' {
        foreach ($line in '"C:\X\chrome.exe" --profile-directory="Profile 1" --single-argument https://a.b', 'C:\X\brave.exe --no-startup-window --x=1 "--user-data-dir=C:\a b"', '"C:\X\Discord.exe" --start-minimized', 'C:\X\app.exe archivo.txt', '"C:\X\app.exe"', '') {
            foreach ($seen in $true, $false) { foreach ($browser in $true, $false) { "$line|$([AppDoor]::Arguments($line, $seen, $browser))" | Should -Be "$line|$(Get-ReopenArguments $line $seen $browser)" } }
        }
    }
    It 'sin permiso para cerrar, la omite y no la toca' {
        $id = Start-Fake 'teronormal'; $list = New-Entry 'teronormal'; $done = $cleaner.Clean($list, 'Prueba', $null)[0]; $done.Skipped | Should -BeTrue; Get-FakeId 'teronormal' | Should -Be $id; [IO.File]::Exists("$box\cache-teronormal\dato.bin") | Should -BeTrue
    }
    It 'la cierra, la limpia y la abre de nuevo con sus argumentos' {
        # Como administrador (así corre GitHub) la abre el escritorio de Windows, que ahí no está.
        if (-not [Plain]::Elevated()) {
            [IO.File]::Delete("$apps\teronormal.exe.log"); $id = Start-Fake 'teronormal'; $list = New-Entry 'teronormal'; $done = $cleaner.Clean($list, 'Prueba', $null, $true, $null)[0]; "$($done.Skipped) $($done.Closed) $($done.Stuck) $($done.Files)" | Should -Be 'False True False 1'
            Start-Sleep -Seconds 1; $after = @(Get-FakeId 'teronormal'); $after.Count | Should -Be 1; ($after[0] -eq $id) | Should -Be $false; [IO.File]::ReadAllText("$apps\teronormal.exe.log") | Should -Be '[--perfil uno][--perfil uno]'
        }
    }
    It 'si pregunta algo al cerrarse, la deja abierta y no limpia' {
        $id = Start-Fake 'teropregunta'; $list = New-Entry 'teropregunta'; $done = $cleaner.Clean($list, 'Prueba', $null, $true, $null)[0]; $done.Skipped | Should -BeTrue; $done.Reason.Contains('sin guardar') | Should -BeTrue; Get-FakeId 'teropregunta' | Should -Be $id; [IO.File]::Exists("$box\cache-teropregunta\dato.bin") | Should -BeTrue
    }
    It 'si se esconde en la bandeja, la termina y la vuelve a abrir' {
        if (-not [Plain]::Elevated()) { $id = Start-Fake 'terobandeja'; $list = New-Entry 'terobandeja'; $done = $cleaner.Clean($list, 'Prueba', $null, $true, $null)[0]; "$($done.Closed) $($done.Files)" | Should -Be 'True 1'; Start-Sleep -Seconds 1; $after = @(Get-FakeId 'terobandeja'); $after.Count | Should -Be 1; ($after[0] -eq $id) | Should -Be $false }
    }
    It 'no cierra lo que no es seguro que sea de la app, ni Python' {
        $id = Start-Fake 'teronormal'; $entry = New-Object CacheEntry -Property @{ Name = 'Teros'; Process = '^teronormal$'; Key = 'terosdelsur' }; [AppDoor]::Close($entry, $null).Closed | Should -Be $false; Get-FakeId 'teronormal' | Should -Be $id
        foreach ($one in '^python', '^(gamingservices|xboxpcapp)', $null) { [Cleaner]::Closable((New-Object CacheEntry -Property @{ Process = $one })) | Should -Be $false }
    }
}

Describe 'Limpieza a fondo en C#' {
    BeforeEach { Set-Box; Write-Json "$box\ajustes.json" @{ InstalacionesIA = $recent; Niveles = @{ desarrollo = 'Nunca' } }; $cleaner = New-Object Cleaner $box; $settings = @{ Niveles = @{ desarrollo = 'Nunca' } } }
    It 'arma la misma lista que el motor' {
        $mine = New-Object 'Collections.Generic.List[CacheRow]'; $theirs = @()
        foreach ($one in @('a', 'apps', 500MB, $false), @('b', 'navegadores', 900MB, $true), @('c', 'apps-ia', 100MB, $false), @('d', 'sistema', 1MB, $false), @('e', 'apps', 2MB, $false), @('f', 'apps', 3MB, $false), @('z', 'apps', 0, $false), @('dev', 'desarrollo', 5GB, $false), @('tmp:usuario', 'temporales', 7MB, $false), @('tmp:raiz', 'temporales', 8MB, $false), @('go', 'compilado', 11GB, $false), @('sc', 'compilado', 12GB, $false), @('pq', 'paquetes', 549MB, $false)) { $pair = New-Row $one[0] $one[1] $one[2] $one[3] "C:\x\$($one[0])"; $mine.Add($pair[0]); $theirs += $pair[1] }
        $pair = New-Row 'afuera' 'apps' 9GB $false 'D:\x'; $mine.Add($pair[0]); $theirs += $pair[1]; foreach ($part in 'descargas', 'controladores', 'componentes') { $pair = New-Row "win:$part" 'windows' $(if ($part -eq 'componentes') { 0 } else { 40MB }) $false 'Texto' $part; $mine.Add($pair[0]); $theirs += $pair[1] }
        $space = New-Object 'Collections.Generic.List[SpacePart]'; $old = @(); foreach ($one in @('anterior', $null), @('sobras', 5MB), @('hibernacion', 6GB)) { $space.Add((New-Object SpacePart -Property @{ Id = $one[0]; Name = "N $($one[0])"; Text = 'T'; Bytes = $(if ($null -eq $one[1]) { -1 } else { $one[1] }) })); $old += [pscustomobject]@{ Parte = $one[0]; Nombre = "N $($one[0])"; Texto = 'T'; Bytes = $one[1] } }
        $made = @([DeepClean]::Plan($cleaner, $mine, $space, 77MB, 'C:\')); $was = @(Get-DeepCleanPlan $theirs $old 77MB $settings 'C:\'); $made.Count | Should -Be 13
        (@($made | ForEach-Object { "$($_.Id)|$($_.Name)|$($_.Text)|$($_.Bytes)|$($_.On)|$($_.Unmeasured)|$([DeepClean]::Advice($_, $_.On))" }) -join "`n") | Should -Be (@($was | ForEach-Object { "$($_.Id)|$($_.Nombre)|$($_.Texto)|$($_.Bytes)|$($_.Marcado)|$($_.SinMedir)|$(Get-DeepAdvice $_ $_.Marcado)" }) -join "`n")
    }
    It 'limpia solo lo elegido y cuenta lo que liberó' {
        $yes = New-Entry 'elegida'; [void](New-Entry 'otra'); $item = New-Object DeepItem -Property @{ Id = 'programas'; Name = 'Cachés' }; $item.Rows.Add((New-Object CacheRow -Property @{ Entry = $yes[0]; Bytes = 6 })); $plan = New-Object 'Collections.Generic.List[DeepItem]'; $plan.Add($item)
        $done = [DeepClean]::Run($box, $plan, $systemRoot, $null); $done.Bytes | Should -Be 6; [IO.File]::Exists("$box\cache-elegida\dato.bin") | Should -Be $false; [IO.File]::Exists("$box\cache-otra\dato.bin") | Should -BeTrue; [DeepClean]::Say($done).StartsWith('Liberé 6 B. ') | Should -BeTrue
        @((Read-Json "$box\historial.json" @{}).Liberado)[0].Origen | Should -Be 'Cachés (A fondo)'
    }
}

Describe 'Limpieza automática en C#' {
    BeforeEach { Set-Box; $dataFolder = $box; $settingsFile = "$box\ajustes.json"; $quarantineFile = "$box\cuarentena.json"; $historyFile = "$box\historial.json"; $logFile = "$box\registro-limpieza.log"; $learningFile = "$box\aprendizaje.json"; $aiFolder = "$box\ia"; $aiModelFile = "$aiFolder\modelo.json" }
    It 'deja las mismas cachés que se vuelven a llenar' {
        $random = New-Object Random 11; $a = @(); $b = @()
        foreach ($turn in 1..25) {
            $was = @{ Caches = @{} }; $mine = (& $empty).PSObject.BaseObject; $mine['Caches'] = (& $empty).PSObject.BaseObject; $now = [DateTime]'2026-06-01'
            foreach ($step in 1..8) {
                $now = $now.AddDays($random.Next(1, 16)); $low = $random.Next(8) -eq 0; $old = @(); $rows = New-Object 'Collections.Generic.List[CacheRow]'
                foreach ($one in @('x', 'apps'), @('y', 'sistema'), @('t', 'temporales')) { $pair = New-Row $one[0] $one[1] $(if ($random.Next(4)) { 150MB } else { [long]$random.Next(1, 3000) * 1MB }) ($random.Next(6) -eq 0) 'C:\x'; $rows.Add($pair[0]); $old += $pair[1] }
                $a += (@(Select-BusyCaches $old $was $low $now) -join ',') + '|' + (@($was.Caches.Keys | Sort-Object | ForEach-Object { "$_ $($was.Caches[$_].Vuelve) $($was.Caches[$_].Dejada)" }) -join ';'); $b += ([AutoClean]::Busy($rows, $mine, $low, $now) -join ',') + '|' + (@($mine['Caches'].Keys | Sort-Object | ForEach-Object { "$_ $($mine['Caches'][$_].Vuelve) $($mine['Caches'][$_].Dejada)" }) -join ';')
            }
        }
        @($a | Where-Object { $_ -match '^[xy]' }).Count | Should -BeGreaterThan 3; ($b -join "`n") | Should -Be ($a -join "`n")
    }
    It 'sigue o corta igual que el motor' { foreach ($away in $true, $false) { foreach ($low in $true, $false) { foreach ($busy in $true, $false) { foreach ($idle in 0, 19, 20, 500) { "$away $low $busy $idle $([AutoClean]::Keep($away, $low, $busy, $idle))" | Should -Be "$away $low $busy $idle $(Test-KeepCleaning $away $low $busy $idle)" } } } } }
    It 'le toca cuando le toca al motor' {
        # Lo que el motor hacía solo con su IA instalada ahora vale siempre.
        $a = @(); $b = @(); [void][IO.Directory]::CreateDirectory($aiFolder); [IO.File]::WriteAllText($aiModelFile, '{}')
        foreach ($junk in 0, 1GB, 50GB) { foreach ($limit in 0, 100000) { foreach ($days in $null, 0.3, 1.5, 8, 10) {
            Write-Json "$box\limpiador.json" @{ Caches = @{}; Basura = $(if ($junk) { @{ Fecha = (Get-Date).ToString('o'); Bytes = $junk } } else { $null }) }; $set = @{ AutoLimpieza = $true; UmbralGB = $limit; UltimaAutoLimpieza = $(if ($null -ne $days) { (Get-Date).AddDays(-$days).ToString('o') } else { $null }) }; Write-Json $settingsFile $set; $by = New-Object AutoClean $box
            foreach ($idle in -1, 10, 200) { $a += "$junk $limit $days $idle $([bool](Test-CleanupDue (Get-Settings) $idle))"; $b += "$junk $limit $days $idle $($by.Due($idle))" }
        } } }
        ($b -join "`n") | Should -Be ($a -join "`n"); @($a | Where-Object { $_ -match 'True$' }).Count | Should -BeGreaterThan 10; Write-Json $settingsFile @{ AutoLimpieza = $false }; (New-Object AutoClean $box).Due(-1) | Should -Be $false
    }
    It 'retoma lo pendiente, mide la basura y busca sugerencias cuando el motor' {
        $now = Get-Date
        foreach ($hours in 1, 5) { foreach ($idle in 10, 300) { foreach ($some in @(), @('x')) { Write-Json "$box\limpiador.json" @{ Pendientes = $some; PendientesFecha = $now.AddHours(-$hours).ToString('o') }; [AutoClean]::PendingDue((New-Object AutoClean $box).Memory(), $idle, $now) | Should -Be ([bool](Test-PendingDue (Get-CleanerMemory) $idle $now)) } } }
        foreach ($hours in 5, 30) { Write-Json "$box\limpiador.json" @{ Basura = @{ Fecha = $now.AddHours(-$hours).ToString('o'); Bytes = 5 } }; [AutoClean]::JunkDue((New-Object AutoClean $box).Memory(), $now) | Should -Be ([bool](Test-JunkDue (Get-CleanerMemory) $now)) }
        foreach ($told in $null, 2, 9, -3) { foreach ($last in $null, 0.5, 2) { $set = @{}; if ($null -ne $told) { $set.UltimoAvisoSugerencias = $now.AddDays(-$told).ToString('o') }; if ($null -ne $last) { $set.UltimoAnalisis = $now.AddDays(-$last).ToString('o') }; [AutoClean]::IdeasDue($set, $now) | Should -Be ([bool](Test-SuggestionDue $set $now)) } }
    }
    It 'la vista previa no toca nada, y al limpiar borra lo vencido y guarda la fecha' {
        # Todo en «Nunca» y sin Papelera: acá solo puede tocar la cuarentena de prueba.
        Write-Json $settingsFile @{ InstalacionesIA = $recent; Niveles = $never; DiasPapelera = 0; Tuyo = 'queda' }; $slot = "$box\Cuarentena\20260101-000000-abcdef\1"; [void][IO.Directory]::CreateDirectory($slot); [IO.File]::WriteAllText("$slot\a.txt", '12345')
        Write-Json $quarantineFile @(@{ Id = '20260101-000000-abcdef'; Nombre = 'vencida'; Bytes = 5; Vence = '2026-02-01T00:00:00'; Elementos = @(@{ Original = 'C:\x\a.txt'; Guardado = "$slot\a.txt" }) }, @{ Id = 'reg'; Nombre = 'vigente'; Bytes = 7; Vence = '2099-02-01T00:00:00'; Elementos = @(); Registro = @(@{ Tipo = 'Clave' }) }); $by = New-Object AutoClean $box
        $lines = @($by.Preview($null)); $lines.Count | Should -Be 1; "$($lines[0].Group)|$($lines[0].Name)|$($lines[0].Bytes)|$($lines[0].Note)" | Should -Be (@((Get-AutoCleanupPreview $null).Lineas | ForEach-Object { "$($_.Grupo)|$($_.Nombre)|$($_.Bytes)|$($_.Nota)" }) -join "`n"); [IO.File]::Exists("$slot\a.txt") | Should -BeTrue
        $done = $by.Run('Manual', $null); $done.Expired | Should -Be 1; [IO.File]::Exists("$slot\a.txt") | Should -Be $false; @(Get-Quarantine).Count | Should -Be 1; $set = Read-Json $settingsFile @{}; $set.Tuyo | Should -Be 'queda'; ((Get-Date) - [DateTime]::Parse($set.UltimaAutoLimpieza)).TotalMinutes | Should -BeLessThan 2
        [AutoClean]::Say($done) | Should -Be 'No había nada para limpiar. Borré 1 elemento vencido de la cuarentena.'
    }
}

Describe 'Reparar la cuarentena en C#' {
    BeforeEach { Set-Box; $dataFolder = $box; $settingsFile = "$box\ajustes.json"; $quarantineFile = "$box\cuarentena.json"; $logFile = "$box\registro-limpieza.log"; $store = "$box\Cuarentena"; $made = { param($date, $name) $id = "$($date.ToString('yyyyMMdd-HHmmss'))-abcdef"; [void][IO.Directory]::CreateDirectory("$store\$id\1"); [IO.File]::WriteAllText("$store\$id\1\$name", '12345678'); $id } }
    It 'anota lo que quedó afuera, con su lugar, y saca lo que ya no está, igual que el motor' {
        $date = (Get-Date).AddDays(-30); $id = & $made $date 'Setup.exe'; [void](& $made (Get-Date).AddDays(-3) 'Otro.exe'); [void](& $made (Get-Date) 'EnCurso.exe'); [void][IO.Directory]::CreateDirectory("$store\otra cosa\1\algo")
        [IO.File]::WriteAllText($logFile, "$($date.AddSeconds(1).ToString('yyyy-MM-dd HH:mm:ss')) -03:00 | Cuarentena (Manual) | Setup.exe | 8 bytes | $box\origen\Setup.exe`r`n")
        $letter = 'Z', 'Y', 'X', 'W', 'V' | Where-Object { -not [IO.Directory]::Exists("${_}:\") } | Select-Object -First 1; $was = @(@{ Id = 'lejos'; Nombre = 'lejos'; Elementos = @(@{ Original = 'x'; Guardado = "${letter}:\LimpiadorIA.Cuarentena\lejos\1\a" }) }, @{ Id = 'no-esta'; Nombre = 'no-esta'; Elementos = @(@{ Original = 'x'; Guardado = "$store\no-esta\1\a" }) }, @{ Id = 'reg'; Nombre = 'reg'; Elementos = @(); Registro = @(@{ Tipo = 'Clave' }) })
        $line = { @(Get-Quarantine | ForEach-Object { "$($_.Id)|$($_.Nombre)|$($_.Motivo)|$($_.Bytes)|$(@($_.Elementos | ForEach-Object { "$($_.Original)>$($_.Guardado)" }) -join ',')|$(if ($_.Vence) { ([DateTime]::Parse($_.Vence) - (Get-Date)).TotalDays.ToString('0') })" } | Sort-Object) -join "`n" }
        Write-Json $quarantineFile $was; $count = Repair-Quarantine @($store); $old = & $line; Write-Json $quarantineFile $was; $by = New-Object Quarantine $box; $by.Repair(@($store)) | Should -Be $count; $count | Should -Be 2; (& $line) | Should -Be $old; $old.Contains("$box\origen\Setup.exe") | Should -BeTrue; $by.Repair(@($store)) | Should -Be 0
        $by.Items().Count | Should -Be 4; [IO.Directory]::Delete("$store\$id", $true)
    }
}
