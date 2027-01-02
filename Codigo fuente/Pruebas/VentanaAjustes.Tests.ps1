# Ajustes en C# contra la versión de siempre (Pester 5, Windows PowerShell 5.1). Trabaja en carpetas y claves propias: no toca tus ajustes ni tu Windows.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) { Add-Type -Path (& (Join-Path $source 'Fuentes.ps1')) -ReferencedAssemblies System.Windows.Forms, System.Drawing }
    foreach ($file in 'Motor', 'Aplicaciones', 'Optimizar', 'Asistente', 'Diagnostico', 'Herramientas', 'Cuidado', 'Utiles') { . (Join-Path $source "$file.ps1") }
    # Todas las rutas de datos se mudan antes de usar nada.
    $dataFolder = Join-Path $TestDrive 'datos'; $aiFolder = Join-Path $dataFolder 'ia'; $aiModelFile = Join-Path $aiFolder 'modelo.json'; $backupFolder = Join-Path $dataFolder 'respaldos'
    foreach ($entry in @{ settingsFile = 'ajustes'; tweaksFile = 'optimizar'; learningFile = 'aprendizaje'; historyFile = 'historial'; optimizerFile = 'optimizador'; quarantineFile = 'cuarentena' }.GetEnumerator()) { Set-Variable $entry.Key (Join-Path $dataFolder "$($entry.Value).json") }
    $logFile = Join-Path $dataFolder 'registro-limpieza.log'; $errorFile = Join-Path $dataFolder 'errores.log'
    function Get-Flat($value) { if ($value -is [Collections.IDictionary]) { '{' + (@($value.Keys | Sort-Object | ForEach-Object { "$_=$(Get-Flat $value[$_])" }) -join ';') + '}' } elseif ($value -is [array]) { '[' + (@($value | ForEach-Object { Get-Flat $_ }) -join ',') + ']' } else { "$value" } }
}

Describe 'Ajustes en C#' {
    BeforeEach { if ([IO.Directory]::Exists($dataFolder)) { [IO.Directory]::Delete($dataFolder, $true) }; [void][IO.Directory]::CreateDirectory($dataFolder) }

Context 'Los niveles en C#' {
    It 'son los del motor, con cualquier cosa guardada' {
        $ids = @($Categories.Keys | Where-Object { -not $Categories[$_].APedido }); @([Preferences]::Kinds() | ForEach-Object { "$($_[0])|$($_[1])" }) | Should -Be @($ids | ForEach-Object { "$_|$($Categories[$_].Nombre)" })
        [Preferences]::LevelNames -join '|' | Should -Be (@($LevelNames.Values) -join '|'); [Preferences]::Levels -join '|' | Should -Be (@($LevelNames.Keys) -join '|')
        foreach ($id in $ids) { [Preferences]::OnlyAsk($id) | Should -Be ([bool]$Categories[$id].SoloPreguntar); [Preferences]::IsCache($id) | Should -Be ($Categories[$id].Tipo -eq 'cache'); foreach ($level in $null, 'Automatico', 'Sugerido', 'Nunca', 'raro') { $s = @{ Niveles = @{ $id = $level } }; [Preferences]::Level($s, $id) | Should -Be (Get-CategoryLevel $s $id) -Because "$id $level" } }
    }
    It 'se guardan sin perder lo demás, y no dejan poner en Automático lo que siempre pregunta' {
        Save-Settings @{ UmbralGB = 33; Niveles = @{ apps = 'Nunca' } }; [Preferences]::SetLevel($dataFolder, 'grandes', 'Automatico'); $s = Get-Settings; $s.UmbralGB | Should -Be 33; $s.Niveles.apps | Should -Be 'Nunca'; Get-CategoryLevel $s 'grandes' | Should -Be 'Automatico'
        { [Preferences]::SetLevel($dataFolder, 'windows', 'Automatico') } | Should -Throw; { [Preferences]::SetLevel($dataFolder, 'inventada', 'Nunca') } | Should -Throw; { [Preferences]::SetLevel($dataFolder, 'apps', 'x') } | Should -Throw
    }
}

Context 'Las carpetas en C#' {
    It 'empiezan con las del motor, y al agregar una quedan las que había' {
        @([Preferences]::Folders($dataFolder, [Options]::Read($dataFolder), 'CarpetasVigiladas')) | Should -Be @((Get-Settings).CarpetasVigiladas); $before = @((Get-Settings).CarpetasVigiladas).Count
        [Preferences]::Folder($dataFolder, 'CarpetasVigiladas', 'C:\Una', $true); [Preferences]::Folder($dataFolder, 'CarpetasVigiladas', 'c:\una', $true); @((Get-Settings).CarpetasVigiladas).Count | Should -Be ($before + 1)
        foreach ($path in @((Get-Settings).CarpetasVigiladas)) { [Preferences]::Folder($dataFolder, 'CarpetasVigiladas', $path, $false) }; @((Get-Settings).CarpetasVigiladas).Count | Should -Be 0; [Preferences]::Folders($dataFolder, [Options]::Read($dataFolder), 'CarpetasVigiladas').Count | Should -Be 0
        [Preferences]::Folder($dataFolder, 'Exclusiones', 'C:\Mía', $true); @((Get-Settings).Exclusiones) | Should -Be @('C:\Mía')
    }
}

Context 'La IA propia de antes' {
    It 'se borra al abrir y solo queda la cuenta de los programas que despertás' {
        [void][IO.Directory]::CreateDirectory($aiFolder); Write-Json $aiModelFile @{ Pesos = @{ sesgo = 0.5 }; Ejemplos = 9; Dormir = @{ Pesos = @{ do = 1 }; Ejemplos = 3; Veces = @{ 'zorzal|si' = 2.5 } } }; Write-Json $learningFile @{ Rechazos = @{ x = 1 }; Modelo = @{ Ejemplos = 4 } }
        [SleepHabit]::DropOldModel($dataFolder); [IO.Directory]::Exists($aiFolder) | Should -BeFalse; [SleepHabit]::Read($dataFolder)['zorzal|si'] | Should -Be 2.5; $left = Read-Json $learningFile $null; $left.ContainsKey('Modelo') | Should -BeFalse; $left.Rechazos.x | Should -Be 1
        $log = [IO.File]::ReadAllText($logFile); $log | Should -BeLike '*Desinstalada*'; [SleepHabit]::DropOldModel($dataFolder); [IO.File]::ReadAllText($logFile) | Should -Be $log
        [Preferences]::Forget($dataFolder); [SleepHabit]::Read($dataFolder) | Should -BeNullOrEmpty; [IO.File]::Exists($learningFile) | Should -BeFalse
    }
    It 'si su carpeta es un enlace, saca el enlace y no lo de adentro' {
        $far = Join-Path $TestDrive 'lejos'; [void][IO.Directory]::CreateDirectory($far); [IO.File]::WriteAllText("$far\mio.txt", 'x'); [void](New-Item -ItemType Junction -Path $aiFolder -Target $far)
        [SleepHabit]::DropOldModel($dataFolder); [IO.Directory]::Exists($aiFolder) | Should -BeFalse; [IO.File]::Exists("$far\mio.txt") | Should -BeTrue
    }
}

Context 'Exportar e importar en C#' {
    BeforeAll { $out = Join-Path $TestDrive 'ajustes-otra.json' }
    BeforeEach {
        Save-Settings @{ UmbralGB = 44; TemaOscuro = $true; Administrador = $true; Limitados = @(@{ Ruta = 'C:\x.exe' }); Niveles = @{ apps = 'Nunca' }; Exclusiones = @('C:\No'); Letra = 'Grande'; UltimaVersionVista = '2.0.0'; AsistentePermiso = 3 }; Write-Json $learningFile @{ Rechazos = @{ x = 2 }; Aceptaciones = @{}; Promociones = @{} }
    }
    It 'lo que exporta una lo importa la otra, y queda igual' {
        [Preferences]::Export($dataFolder, $out); $package = ConvertTo-Hashtable (ConvertFrom-Json ([IO.File]::ReadAllText($out))); $package.Ajustes.ContainsKey('Administrador') | Should -BeFalse; $package.Ajustes.ContainsKey('Limitados') | Should -BeFalse; $package.Ajustes.ContainsKey('AsistentePermiso') | Should -BeFalse
        foreach ($maker in 'C#', 'motor') {
            if ($maker -eq 'motor') { Save-Settings @{ UmbralGB = 44; TemaOscuro = $true; Niveles = @{ apps = 'Nunca' }; Exclusiones = @('C:\No'); Letra = 'Grande'; UltimaVersionVista = '2.0.0' }; Export-AppSettings $out }
            $text = [IO.File]::ReadAllText($out).Replace('"UmbralGB":', '"Inventado": 1, "UmbralGB":'); [IO.File]::WriteAllText($out, $text)
            Save-Settings @{ Administrador = $true; UmbralGB = 1 }; [void](Import-AppSettings $out); $old = Get-Flat (Get-Settings); Save-Settings @{ Administrador = $true; UmbralGB = 1 }; [IO.File]::Delete($learningFile); [Preferences]::Import($dataFolder, $out); $new = Get-Flat (Get-Settings)
            # Los de la 3.3.0: el motor viejo no los conoce.
            foreach ($one in 'AsistenteLocal=;', 'HorasLuz=8;', 'Perfiles=[];', 'TarifaLuz=;') { $new = $new.Replace($one, '') }
            $new | Should -Be $old -Because $maker; (Get-Settings).UmbralGB | Should -Be 44; (Get-Settings).Administrador | Should -BeTrue; (Read-Json $settingsFile $null).ContainsKey('Inventado') | Should -BeFalse; (Get-Learning).Rechazos.x | Should -Be 2
        }
    }
    It 'rechaza un archivo que no es suyo, sin tocar nada' { $was = [IO.File]::ReadAllText($settingsFile); foreach ($text in 'no', '{}', '{"Programa":"Otro","Ajustes":{}}', '{"Programa":"Clean IA App","Ajustes":3}') { [IO.File]::WriteAllText($out, $text); { [Preferences]::Import($dataFolder, $out) } | Should -Throw '*no es una exportación*' }; [IO.File]::ReadAllText($settingsFile) | Should -Be $was }
    It 'los ajustes de Optimizar que trae y faltan son los mismos' {
        [IO.File]::WriteAllText($out, '{"Programa":"Clean IA App","Ajustes":{},"Optimizar":["mouse","menus","animaciones","transparencias","inventado",3]}'); @([Preferences]::Brought($dataFolder, $out) | ForEach-Object { $_.Id }) | Should -Be @(Get-ImportedTweaks $out | ForEach-Object { $_.Id })
        [IO.File]::WriteAllText($out, '{"Programa":"Clean IA App","Ajustes":{}}'); [Preferences]::Brought($dataFolder, $out).Count | Should -Be 0
    }
}

Context 'Lo de Windows en C#' {
    BeforeAll { $root = "Software\NitroSweepAjustes-$PID"; $verbs = [Preferences]::Verbs; $run = [Preferences]::RunKey; [Preferences]::Verbs = [string[]]@("$root\uno\shell\X", "$root\dos\shell\X"); [Preferences]::RunKey = "$root\Run" }
    AfterAll { [Preferences]::Verbs = $verbs; [Preferences]::RunKey = $run; if (Test-Path "HKCU:\$root") { Remove-Item "HKCU:\$root" -Recurse -Force } }
    It 'el clic derecho queda como lo pone el motor' {
        $explorerVerbs = [Preferences]::Verbs; $read = { foreach ($verb in $explorerVerbs) { $k = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($verb); $c = $k.OpenSubKey('command'); "$($k.GetValue(''))|$($k.GetValue('Icon'))|$($c.GetValue(''))"; $c.Dispose(); $k.Dispose() } }
        [Preferences]::InMenu() | Should -BeFalse; Set-ExplorerMenu $true 'C:\Mi app\a.exe'; $old = & $read; Set-ExplorerMenu $false ''; [Preferences]::Menu($true, 'C:\Mi app\a.exe'); [Preferences]::InMenu() | Should -BeTrue; & $read | Should -Be $old; [Preferences]::Menu($false, ''); [Preferences]::InMenu() | Should -BeFalse; Test-ExplorerMenu | Should -BeFalse
    }
    It 'arranca con Windows solo si está activado' { [Preferences]::WithWindows($true, 'C:\Mi app\a.exe'); (Get-ItemProperty "HKCU:\$root\Run").LimpiadorIA | Should -Be '"C:\Mi app\a.exe" --bandeja'; [Preferences]::WithWindows($false, ''); (Get-ItemProperty "HKCU:\$root\Run").LimpiadorIA | Should -BeNullOrEmpty; [Preferences]::WithWindows($false, '') }
    It 'sabe si la cuenta puede dar permisos' { [Preferences]::CanElevate() | Should -Be (Test-CanElevate) }
}

Context 'Las novedades en C#' {
    It 'cuenta lo mismo que el motor' {
        $text = [IO.File]::ReadAllText((Join-Path $source 'Novedades.txt')); foreach ($now in '2.36.12', '2.30.0', '9.9.9', 'mal') { foreach ($since in '', '2.1.2', '2.36.10', '2.29.0', 'x') { @([Preferences]::Notes($text, $now, $since) | ForEach-Object { "$($_.Version):$($_.Changes -join '|')" }) | Should -Be @(Get-ReleaseNotes $text $now $since | Where-Object { $_ } | ForEach-Object { "$($_.Version):$($_.Cambios -join '|')" }) -Because "$now $since" } }
    }
}

}
