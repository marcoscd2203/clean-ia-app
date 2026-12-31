# Aplicaciones, Arranque y desinstalar en la ventana en C#. Usan una aplicación de mentira en HKCU, que se borra al terminar; nunca abren el desinstalador de una de verdad.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) { Add-Type -Path (& (Join-Path $source 'Fuentes.ps1')) -ReferencedAssemblies System.Windows.Forms, System.Drawing }
    $local = [Environment]::GetFolderPath('LocalApplicationData'); $data = Join-Path $local 'PruebaCIA-ventana'; $name = 'Zorzal Ventana CIA'
    $home_ = "$local\Programs\$name"; $extra = Join-Path ([Environment]::GetFolderPath('ApplicationData')) $name; $entry = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\ZorzalVentanaCIA'; $own = "HKCU:\Software\$name"; $run = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
    $approved = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'; $link = Join-Path ([Environment]::GetFolderPath('Programs')) "$name.lnk"
    function Remove-Fake {
        foreach ($folder in $home_, $extra, $data) { if ([IO.Directory]::Exists($folder)) { [IO.Directory]::Delete($folder, $true) } }
        foreach ($key in $entry, $own) { if (Test-Path -LiteralPath $key) { Remove-Item -LiteralPath $key -Recurse -Force } }
        Remove-ItemProperty -LiteralPath $run -Name 'ZorzalVentanaCIA' -ErrorAction SilentlyContinue; Remove-ItemProperty -LiteralPath $approved -Name 'ZorzalVentanaCIA' -ErrorAction SilentlyContinue; if ([IO.File]::Exists($link)) { [IO.File]::Delete($link) }
    }
    function Install-Fake([string]$uninstaller = 'reg delete "HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\ZorzalVentanaCIA" /f') {
        Remove-Fake; foreach ($folder in $home_, $extra, $data) { [void][IO.Directory]::CreateDirectory($folder) }
        Copy-Item "$env:SystemRoot\System32\where.exe" "$home_\zorzal.exe"; [IO.File]::WriteAllText("$home_\quitar.cmd", "@echo off`r`n$uninstaller >nul`r`n"); [IO.File]::WriteAllText("$extra\perfil.txt", 'datos')
        [void](New-Item $entry -Force); Set-ItemProperty $entry DisplayName "$name 1.2.3"; Set-ItemProperty $entry InstallLocation $home_; Set-ItemProperty $entry UninstallString "`"$home_\quitar.cmd`""
        [void](New-Item $own -Force); Set-ItemProperty $own Idioma 'es'; if (-not (Test-Path -LiteralPath $run)) { [void](New-Item $run -Force) }; Set-ItemProperty $run 'ZorzalVentanaCIA' "`"$home_\zorzal.exe`" -min"
        $shell = New-Object -ComObject WScript.Shell; $made = $shell.CreateShortcut($link); $made.TargetPath = "$home_\zorzal.exe"; $made.Save()
    }
    function Get-Fake { @((New-Object AppShelf $data).Find($null)) | Where-Object { $_.Key -eq 'ZorzalVentanaCIA' } }
    $others = New-Object 'Collections.Generic.List[AppInfo]'
}
AfterAll { Remove-Fake }

Describe 'Aplicaciones en C#' {
    It 'encuentra la aplicación con su carpeta, su programa y su acceso' {
        Install-Fake; $app = Get-Fake
        $app.Folder | Should -Be $home_; $app.Short | Should -Be $name; ($app.Programs -contains "$home_\zorzal.exe") | Should -BeTrue; $app.HasWindow | Should -BeTrue
    }
    It 'opina igual que el motor: <Veces> usos, hace <Dias> días' -ForEach @(
        @{ Veces = 60; Dias = 1; Nivel = 'Mucho'; Aconseja = $false }, @{ Veces = 12; Dias = 5; Nivel = 'Normal'; Aconseja = $false }, @{ Veces = 5; Dias = 45; Nivel = 'Poco'; Aconseja = $true }, @{ Veces = 2; Dias = 20; Nivel = 'Poco'; Aconseja = $true }, @{ Veces = 5; Dias = 20; Nivel = 'Poco'; Aconseja = $false }) {
        $app = New-Object AppInfo; $app.Uses = $Veces; $app.LastUse = (Get-Date).AddDays(-$Dias); $app.Installed = (Get-Date).AddDays(-200); $app.HasWindow = $true; [AppShelf]::Judge($app, (Get-Date).AddDays(-100))
        $app.Level | Should -Be $Nivel; "$($app.Advised)" | Should -Be "$Aconseja"
    }
    It 'recuerda lo que ignorás sin tocar los demás ajustes' {
        [IO.File]::WriteAllText("$data\ajustes.json", '{"Letra":"Grande","AppsIgnoradas":["otra"]}'); [AppShelf]::Ignore($data, 'esta', $true); [AppShelf]::Ignore($data, 'otra', $false)
        $saved = [IO.File]::ReadAllText("$data\ajustes.json") | ConvertFrom-Json; "$($saved.AppsIgnoradas)" | Should -Be 'esta'; $saved.Letra | Should -Be 'Grande'
    }
}

Describe 'Desinstalar en C#' {
    It 'desinstala, encuentra los restos, los quita y Restaurar los devuelve' {
        Install-Fake; $app = Get-Fake; $by = New-Object Remover $data, $null; $made = $by.Run($app, $others, $false, $false, $false)
        $made.State | Should -Be 'Desinstalada'; $made.Message | Should -BeNullOrEmpty; $kinds = "$(@($made.Left | ForEach-Object { $_.Kind }) | Sort-Object -Unique)"; $kinds | Should -Be 'Archivo Carpeta Clave Valor'
        $sure = New-Object 'Collections.Generic.List[Leftover]'; foreach ($one in $made.Left) { if ($one.Sure -and -not $one.Admin) { $sure.Add($one) } }
        $done = $by.Clean($app, $sure, $false); "$($done.Errors)" | Should -BeNullOrEmpty; $done.Count | Should -Be $sure.Count
        foreach ($path in $home_, $extra, $link) { ([IO.Directory]::Exists($path) -or [IO.File]::Exists($path)) | Should -Be $false }; (Test-Path -LiteralPath $own) | Should -Be $false; (Get-ItemProperty $run).ZorzalVentanaCIA | Should -BeNullOrEmpty
        $item = (New-Object Quarantine $data).Items()[0]; [Quarantine]::Reinstall($item) | Should -Be $name; [Quarantine]::HasRegistry($item) | Should -BeTrue
        (New-Object Quarantine $data).Restore($item.Id); [IO.File]::ReadAllText("$extra\perfil.txt") | Should -Be 'datos'; (Get-ItemProperty $own).Idioma | Should -Be 'es'; (Get-ItemProperty $run).ZorzalVentanaCIA | Should -Be "`"$home_\zorzal.exe`" -min"; (New-Object Quarantine $data).Items().Count | Should -Be 0
    }
    It 'si el desinstalador no la quita, no toca nada' {
        Install-Fake 'rem'; $made = (New-Object Remover $data, $null).Run((Get-Fake), $others, $false, $false, $false); $made.State | Should -Be 'Cancelada'; $made.Left.Count | Should -Be 0; [IO.File]::Exists("$home_\zorzal.exe") | Should -BeTrue
    }
    It 'si falta el desinstalador, igual encuentra su entrada' {
        Install-Fake; $app = Get-Fake; [IO.File]::Delete("$home_\quitar.cmd"); $made = (New-Object Remover $data, $null).Run($app, $others, $false, $false, $false); $made.State | Should -Be 'Rota'; @($made.Left | Where-Object { $_.Path -like '*Uninstall\ZorzalVentanaCIA' }).Count | Should -Be 1
    }
    It 'forzada: si un archivo sigue en uso no deja nada a medias ni la saca de la lista' {
        Install-Fake; $app = Get-Fake; $by = New-Object Remover $data, $null; $made = $by.Run($app, $others, $false, $true, $false); $made.State | Should -Be 'Forzada'
        $only = New-Object 'Collections.Generic.List[Leftover]'; foreach ($one in $made.Left) { if (-not $one.Admin -and ($one.Path -eq $home_ -or $one.Path -like '*Uninstall\ZorzalVentanaCIA')) { $only.Add($one) } }; $only.Count | Should -Be 2
        # Sin permiso de administrador en la prueba: lo que falla queda como estaba.
        $held = [IO.File]::Open("$home_\zorzal.exe", 'Open', 'Read', 'None'); try { $done = $by.Clean($app, $only, $true) } finally { $held.Dispose() }
        $done.Errors.Count | Should -Be 2; [IO.File]::Exists("$home_\zorzal.exe") | Should -BeTrue; (Test-Path -LiteralPath $entry) | Should -BeTrue
    }
    It 'protege <_>' -ForEach @('C:\', 'C:\Windows\System32', 'C:\Program Files', 'C:\Users', '\\servidor\cosa', 'relativa', "$env:LOCALAPPDATA", "$env:LOCALAPPDATA\Packages\Algo_123", "$env:USERPROFILE", "$env:LOCALAPPDATA\LimpiadorIA") { [AppRules]::FreePath($_) | Should -Be $false }
    It 'protege la clave <_>' -ForEach @('HKLM\SOFTWARE\Microsoft', 'HKLM\SYSTEM\CurrentControlSet', 'HKCU\Software\Classes\Directory', 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Run', 'HKCU\Software\*', 'HKLM\SOFTWARE\Classes') { [AppRules]::FreeKey($_) | Should -Be $false }
    It 'no toca una carpeta con un proyecto adentro' { Install-Fake; [AppRules]::FreePath($home_) | Should -BeTrue; [void][IO.Directory]::CreateDirectory("$home_\.git"); [AppRules]::FreePath($home_) | Should -Be $false }
    It 'no importa una copia del registro que toque otra clave' {
        $file = "$data\otra.reg"; [IO.File]::WriteAllText($file, "Windows Registry Editor Version 5.00`r`n`r`n[HKEY_CURRENT_USER\Software\OtraCIA]`r`n`"a`"=`"b`"`r`n", [Text.Encoding]::Unicode)
        { [AppRules]::Restore(@{ Tipo = 'Clave'; Ruta = "HKCU\SOFTWARE\$name"; Archivo = $file }, '') } | Should -Throw; (Test-Path 'HKCU:\Software\OtraCIA') | Should -Be $false
    }
}

Describe 'Arranque en C#' {
    It 'lo encuentra, lo apaga y lo vuelve a encender sin borrar nada' {
        Install-Fake; $apps = New-Object 'Collections.Generic.List[AppInfo]'; $apps.Add((Get-Fake)); $find = { @([Startup]::Find($data, $apps)) | Where-Object { $_.Value -eq 'ZorzalVentanaCIA' } }
        $one = & $find; $one.On | Should -BeTrue; $one.Name | Should -Be $name; $list = New-Object 'Collections.Generic.List[StartupEntry]'; $list.Add($one)
        "$([Startup]::Switch($data, $list, $false))".Trim() | Should -BeNullOrEmpty; (& $find).On | Should -Be $false; (Get-ItemProperty $run).ZorzalVentanaCIA | Should -Be "`"$home_\zorzal.exe`" -min"; @(([IO.File]::ReadAllText("$data\ajustes.json") | ConvertFrom-Json).ArranqueApagado).Count | Should -Be 1
        # Encendida a mano desde Windows: deja de contar como apagada por la app.
        Set-ItemProperty $approved 'ZorzalVentanaCIA' ([byte[]](2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)); $list.Clear(); $list.Add((& $find)); [Startup]::Sync($data, $list); @(([IO.File]::ReadAllText("$data\ajustes.json") | ConvertFrom-Json).ArranqueApagado | Where-Object { $_ }).Count | Should -Be 0
    }
    It 'aconseja apagar lo que ya no existe' {
        Install-Fake; [IO.File]::Delete("$home_\zorzal.exe"); $one = @([Startup]::Find($data, $others)) | Where-Object { $_.Value -eq 'ZorzalVentanaCIA' }; $one.Spare | Should -BeTrue
    }
    It 'solo escribe donde Windows anota el arranque' { { [Startup]::Set('Registro', 'HKCU\Software\Microsoft\Windows\CurrentVersion\Run', 'x', $false) } | Should -Throw; { [Startup]::Set('Store', 'HKCU\Software\Otra', 'x', $false) } | Should -Throw }
}

Describe 'winget en C#' {
    It 'lee la tabla aunque cambie el idioma' {
        $rows = [Winget]::Table(@('Nombre      Id           Versión  Disponible Origen', ('-' * 50), 'Editor Año  Editor.Uno   1.0      2.0        winget', 'Sin id      ab cd        1.0      2.0        winget', '', 'Otra        Otra.Cosa    1        2          winget'), 4)
        $rows.Count | Should -Be 1; $rows[0].Id | Should -Be 'Editor.Uno'; $rows[0].New | Should -Be '2.0'
    }
}
