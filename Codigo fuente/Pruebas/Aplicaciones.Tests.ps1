# Pruebas del desinstalador (Pester 5, Windows PowerShell 5.1). Usan una aplicación de mentira que se
# registra en HKCU y se borra al terminar. Nunca abren el desinstalador de una aplicación de verdad.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) {
        Add-Type -Path (Join-Path $source 'Ayudantes.cs'), (Join-Path $source 'Diagnostico.cs'), (Join-Path $source 'Herramientas.cs'), (Join-Path $source 'Guardia.cs'), (Join-Path $source 'Limpieza.cs'), (Join-Path $source 'Sugerencias.cs'), (Join-Path $source 'Ventana.cs') -ReferencedAssemblies System.Windows.Forms, System.Drawing
    }
    . (Join-Path $source 'Motor.ps1')
    . (Join-Path $source 'Aplicaciones.ps1')
    $dataFolder = Join-Path $TestDrive 'datos'
    $store = Join-Path $localAppData 'PruebaCIA-cuarentena'
    $settingsFile = Join-Path $dataFolder 'ajustes.json'
    $learningFile = Join-Path $dataFolder 'aprendizaje.json'
    $historyFile = Join-Path $dataFolder 'historial.json'
    $quarantineFile = Join-Path $dataFolder 'cuarentena.json'
    $logFile = Join-Path $dataFolder 'registro.log'
    $usageFile = Join-Path $dataFolder 'uso.json'
    $backupFolder = Join-Path $dataFolder 'respaldos'
    [void][IO.Directory]::CreateDirectory($dataFolder)

    $fakeName = 'Zorzal Prueba CIA'
    $fakeFolder = Join-Path $localAppData "Programs\$fakeName"
    $fakeData = Join-Path $roamingAppData $fakeName
    $fakeUninstall = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\ZorzalPruebaCIA"
    $fakeKey = "HKCU:\Software\$fakeName"
    $runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
    $fakeLink = Join-Path ([Environment]::GetFolderPath('Programs')) "$fakeName.lnk"

    function Remove-FakeApp {
        foreach ($folder in $fakeFolder, $fakeData, $store) { if ([IO.Directory]::Exists($folder)) { [IO.Directory]::Delete($folder, $true) } }
        foreach ($key in $fakeUninstall, $fakeKey) { if (Test-Path -LiteralPath $key) { Remove-Item -LiteralPath $key -Recurse -Force } }
        Remove-ItemProperty -LiteralPath $runKey -Name 'ZorzalPruebaCIA' -ErrorAction SilentlyContinue
        if ([IO.File]::Exists($fakeLink)) { [IO.File]::Delete($fakeLink) }
    }
    # Su desinstalador borra la clave y deja todo lo demás, como hacen muchos.
    function Install-FakeApp([string]$uninstaller = 'reg delete "HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\ZorzalPruebaCIA" /f') {
        Remove-FakeApp
        foreach ($folder in $fakeFolder, $fakeData) { [void][IO.Directory]::CreateDirectory($folder) }
        Copy-Item "$env:SystemRoot\System32\where.exe" "$fakeFolder\zorzal.exe"
        [IO.File]::WriteAllText("$fakeFolder\quitar.cmd", "@echo off`r`n$uninstaller >nul`r`n")
        [IO.File]::WriteAllText("$fakeData\perfil.txt", 'datos')
        [void](New-Item $fakeUninstall -Force)
        Set-ItemProperty $fakeUninstall DisplayName "$fakeName 1.2.3"
        Set-ItemProperty $fakeUninstall InstallLocation $fakeFolder
        Set-ItemProperty $fakeUninstall UninstallString "`"$fakeFolder\quitar.cmd`""
        [void](New-Item $fakeKey -Force)
        Set-ItemProperty $fakeKey Idioma 'es'
        # Las máquinas de GitHub no traen esta clave.
        if (-not (Test-Path -LiteralPath $runKey)) { [void](New-Item $runKey -Force) }
        Set-ItemProperty $runKey 'ZorzalPruebaCIA' "`"$fakeFolder\zorzal.exe`" -min"
        $shell = New-Object -ComObject WScript.Shell
        $link = $shell.CreateShortcut($fakeLink); $link.TargetPath = "$fakeFolder\zorzal.exe"; $link.Save()
    }
    function Get-FakeApp { Get-InstalledApps $null | Where-Object { $_.Clave -eq 'ZorzalPruebaCIA' } }
    function New-AppRecord([hashtable]$values) {
        $record = @{ Id = 'x'; Tipo = 'Programa'; Nombre = 'Zorzal'; Corto = 'Zorzal'; Componente = $false; EnUso = $false; Servicio = $false; TieneVentana = $true
            Veces = 0; UltimoUso = $null; Instalada = (Get-Date).AddDays(-200); Programas = @(); Nivel = ''; Recomendada = $false; Motivo = ''; Ignorada = $false }
        foreach ($key in $values.Keys) { $record[$key] = $values[$key] }
        return [pscustomobject]$record
    }
}

AfterAll { Remove-FakeApp }

Describe 'Qué se puede borrar' {
    It 'protege <_>' -ForEach @(
        'C:\', 'C:\Windows', 'C:\Windows\System32\drivers', 'C:\Program Files', 'C:\Program Files (x86)', 'C:\Program Files\Common Files',
        'C:\Program Files\WindowsApps\Algo', 'C:\ProgramData', 'C:\ProgramData\Microsoft', 'C:\ProgramData\Package Cache\x', 'C:\Users', '\\servidor\carpeta\app', 'relativa\app',
        'C:\Program Files\..\Windows\Temp', 'C:\ProgramData\Microsoft\Windows\Start Menu\Programs'
    ) { Test-AppPath $_ | Should -BeFalse }

    It 'protege las carpetas del usuario y lo que las contiene' {
        foreach ($path in @($userProfile, $localAppData, "$localAppData\Programs", "$localAppData\Microsoft", "$localAppData\Packages\x", $roamingAppData, "$localAppData\LimpiadorIA",
                [Environment]::GetFolderPath('MyDocuments'), [Environment]::GetFolderPath('DesktopDirectory'), [Environment]::GetFolderPath('Programs'))) {
            Test-AppPath $path | Should -BeFalse -Because $path
        }
    }

    It 'acepta la carpeta de una aplicación' {
        Test-AppPath 'C:\Program Files\Zorzal' | Should -BeTrue
        Test-AppPath "$localAppData\Zorzal" | Should -BeTrue
    }

    It 'no toca una carpeta con un proyecto adentro' {
        $project = Join-Path $TestDrive 'proyecto'
        [void][IO.Directory]::CreateDirectory("$project\.git")
        Test-AppPath $project | Should -BeFalse
    }

    It 'no sigue enlaces' {
        $target = Join-Path $TestDrive 'real'; $link = Join-Path $TestDrive 'enlace'
        [void][IO.Directory]::CreateDirectory("$target\app")
        cmd /c "mklink /J `"$link`" `"$target`"" | Out-Null
        Test-AppPath "$link\app" | Should -BeFalse
        [IO.Directory]::Delete($link)
    }

    It 'protege la clave <_>' -ForEach @(
        'HKLM\SOFTWARE', 'HKLM\SOFTWARE\Microsoft', 'HKLM\SOFTWARE\Microsoft\Windows', 'HKCU\SOFTWARE\Microsoft\Office', 'HKLM\SOFTWARE\WOW6432Node', 'HKLM\SOFTWARE\WOW6432Node\Microsoft\Windows',
        'HKLM\SOFTWARE\Classes', 'HKLM\SOFTWARE\Classes\.txt', 'HKLM\SOFTWARE\Classes\CLSID', 'HKLM\SOFTWARE\Classes\Directory', 'HKLM\SOFTWARE\Classes\exefile', 'HKLM\SOFTWARE\Classes\*',
        'HKLM\SYSTEM\CurrentControlSet\Services\x', 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM\SOFTWARE\Policies\x', 'HKLM\SOFTWARE\Clients\Media', 'HKCU\SOFTWARE\\Microsoft'
    ) { Test-AppKey $_ | Should -BeFalse }

    It 'acepta la clave <_>' -ForEach @(
        'HKCU\SOFTWARE\Zorzal', 'HKLM\SOFTWARE\WOW6432Node\Empresa\Zorzal', 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Zorzal', 'HKLM\SOFTWARE\Classes\Zorzal.mp3'
    ) { Test-AppKey $_ | Should -BeTrue }
}

Describe 'Recomendaciones' {
    BeforeAll { $since = (Get-Date).AddDays(-300) }

    It 'recomienda lo que no se abre hace mucho' {
        $record = New-AppRecord @{ UltimoUso = (Get-Date).AddDays(-60); Veces = 20 }
        Set-AppLevel $record $since
        $record.Recomendada | Should -BeTrue
    }
    It 'recomienda lo que no dejó ningún rastro de uso' {
        $record = New-AppRecord @{}
        Set-AppLevel $record $since
        $record.Recomendada | Should -BeTrue
    }
    It 'no recomienda si <Caso>' -ForEach @(
        @{ Caso = 'está abierta'; Datos = @{ EnUso = $true } }, @{ Caso = 'es un componente'; Datos = @{ Componente = $true } }, @{ Caso = 'tiene un servicio'; Datos = @{ Servicio = $true } },
        @{ Caso = 'se instaló hace poco'; Datos = @{ Instalada = (Get-Date).AddDays(-3) } }, @{ Caso = 'se usó esta semana'; Datos = @{ UltimoUso = (Get-Date).AddDays(-2) } },
        @{ Caso = 'no tiene programa para abrir'; Datos = @{ TieneVentana = $false } }, @{ Caso = 'se usó y no se sabe cuándo'; Datos = @{ Veces = 3 } }
    ) {
        $record = New-AppRecord $Datos
        Set-AppLevel $record $since
        $record.Recomendada | Should -BeFalse
    }
    It 'sin historia suficiente no opina' {
        $record = New-AppRecord @{}
        Set-AppLevel $record (Get-Date).AddDays(-5)
        $record.Recomendada | Should -BeFalse
    }
    It 'guarda y deshace lo que ignorás' {
        Set-AppIgnored 'HKCU\x' $true; Set-AppIgnored 'HKCU\y' $true
        @((Get-Settings).AppsIgnoradas).Count | Should -Be 2
        Set-AppIgnored 'HKCU\x' $false
        @((Get-Settings).AppsIgnoradas) | Should -Be @('HKCU\y')
    }
}

Describe 'Comandos de desinstalación' {
    It 'separa <Comando>' -ForEach @(
        @{ Comando = '"C:\Program Files\A\unins000.exe" /X'; Archivo = 'C:\Program Files\A\unins000.exe'; Argumentos = '/X' }
        @{ Comando = 'C:\Program Files\A\uninst.exe'; Archivo = 'C:\Program Files\A\uninst.exe'; Argumentos = '' }
        @{ Comando = 'C:\Program Files\A B\uninst.exe --quitar'; Archivo = 'C:\Program Files\A B\uninst.exe'; Argumentos = '--quitar' }
        @{ Comando = 'MsiExec.exe /I{00000000-0000-0000-0000-000000000000}'; Archivo = 'MsiExec.exe'; Argumentos = '/I{00000000-0000-0000-0000-000000000000}' }
    ) {
        $parts = Split-UninstallCommand $Comando
        $parts.Archivo | Should -Be $Archivo
        $parts.Argumentos | Should -Be $Argumentos
    }
}

Describe 'Desinstalar de punta a punta' {
    BeforeEach {
        foreach ($file in $quarantineFile, $historyFile) { if ([IO.File]::Exists($file)) { [IO.File]::Delete($file) } }
        Mock Get-QuarantineRoot { $store }
    }

    It 'encuentra la aplicación con su carpeta y su programa' {
        Install-FakeApp
        $found = Get-FakeApp
        $found.Corto | Should -Be $fakeName
        $found.Carpeta | Should -Be $fakeFolder
        $found.Programas | Should -Contain "$fakeFolder\zorzal.exe"
    }

    It 'desinstala, encuentra todos los restos y no deja nada' {
        Install-FakeApp
        $found = Get-FakeApp
        Invoke-AppUninstall $found $null | Should -Be 'Desinstalada'
        $left = @(Find-AppLeftovers $found @() $null)
        $left.Ruta | Should -Contain $fakeFolder
        $left.Ruta | Should -Contain $fakeData
        $left.Ruta | Should -Contain $fakeLink
        $left.Ruta | Should -Contain "HKCU\SOFTWARE\$fakeName"
        $left.Valor | Should -Contain 'ZorzalPruebaCIA'
        @($left | Where-Object { -not $_.Motivo }).Count | Should -Be 0
        @($left | Where-Object { -not $_.Seguro }).Count | Should -Be 0

        $done = Remove-AppLeftovers $found $left $null
        $done.Errores | Should -BeNullOrEmpty
        [IO.Directory]::Exists($fakeFolder) | Should -BeFalse
        [IO.Directory]::Exists($fakeData) | Should -BeFalse
        [IO.File]::Exists($fakeLink) | Should -BeFalse
        Test-Path -LiteralPath $fakeKey | Should -BeFalse
        (Get-ItemProperty $runKey).PSObject.Properties['ZorzalPruebaCIA'] | Should -BeNullOrEmpty
        @(Find-AppLeftovers $found @() $null).Count | Should -Be 0

        # Se puede volver atrás: los archivos desde la cuarentena y el registro desde la copia.
        $entry = @(Get-Quarantine)
        $entry.Count | Should -Be 1
        Restore-Quarantine $entry[0].Id
        [IO.File]::ReadAllText("$fakeData\perfil.txt") | Should -Be 'datos'
        [IO.File]::Exists("$fakeFolder\zorzal.exe") | Should -BeTrue
        @(Get-ChildItem -LiteralPath $done.Respaldo -Filter *.reg | Where-Object { [IO.File]::ReadAllText($_.FullName) -match 'Idioma' }).Count | Should -BeGreaterThan 0
    }

    It 'si el desinstalador no la quita, no toca nada' {
        Install-FakeApp 'rem nada'
        $found = Get-FakeApp
        Mock Start-Sleep { }
        Invoke-AppUninstall $found $null | Should -Be 'Cancelada'
        [IO.Directory]::Exists($fakeFolder) | Should -BeTrue
    }

    It 'si falta el desinstalador, la quita igual con su entrada' {
        Install-FakeApp
        [IO.File]::Delete("$fakeFolder\quitar.cmd")
        $found = Get-FakeApp
        Invoke-AppUninstall $found $null | Should -Be 'Rota'
        $left = @(Find-AppLeftovers $found @() $null)
        $left.Ruta | Should -Contain 'HKCU\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\ZorzalPruebaCIA'
        [void](Remove-AppLeftovers $found $left $null)
        Test-Path -LiteralPath $fakeUninstall | Should -BeFalse
    }

    It 'no toca lo que es de otra aplicación instalada' {
        Install-FakeApp
        $found = Get-FakeApp
        $other = $found.PSObject.Copy(); $other.Id = 'otra'
        $left = @(Find-AppLeftovers $found @($other) $null)
        $left.Ruta | Should -Not -Contain $fakeFolder
        $left.Ruta | Should -Not -Contain $fakeData
        $left.Ruta | Should -Not -Contain "HKCU\SOFTWARE\$fakeName"
    }

    It 'lo que necesita permisos pasa por el PowerShell aparte y vuelve con su resultado' {
        Install-FakeApp
        # Pester 6 pide decir qué hacer con las demás llamadas (la copia del registro): pasan de largo.
        Mock Start-Process { Microsoft.PowerShell.Management\Start-Process -FilePath $FilePath -ArgumentList $ArgumentList -WindowStyle Hidden -Wait:$Wait -PassThru }
        # Igual que de verdad, pero sin el pedido de administrador.
        Mock Start-Process -ParameterFilter { $Verb -eq 'RunAs' } { Microsoft.PowerShell.Management\Start-Process -FilePath $FilePath -ArgumentList $ArgumentList -WindowStyle Hidden -PassThru }
        $found = Get-FakeApp
        $left = @(Find-AppLeftovers $found @() $null | Where-Object { $_.Tipo -in 'Carpeta', 'Clave' })
        foreach ($item in $left) { $item.Admin = $true }
        $bad = [pscustomobject]@{ Tipo = 'Carpeta'; Ruta = 'C:\Windows\System32'; Valor = ''; Seguro = $true; Motivo = 'x'; Admin = $true; Bytes = 0L; Destino = '' }
        $done = Remove-AppLeftovers $found (@($left) + $bad) $null
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $Verb -eq 'RunAs' }
        @($done.Errores).Count | Should -Be 1
        $done.Errores[0] | Should -BeLike 'C:\Windows\System32*'
        [IO.Directory]::Exists($fakeData) | Should -BeFalse
        Test-Path -LiteralPath $fakeKey | Should -BeFalse
        [IO.Directory]::GetFiles((Join-Path $dataFolder 'desinstalar')).Count | Should -Be 0
    }

    It 'si decís que no al permiso, lo cuenta y no deja carpetas vacías en la cuarentena' {
        Install-FakeApp
        Mock Start-Process -ParameterFilter { $Verb -eq 'RunAs' } { throw 'cancelado' }
        $found = Get-FakeApp
        $left = @(Find-AppLeftovers $found @() $null | Where-Object { $_.Ruta -eq $fakeData })
        $left[0].Admin = $true
        $done = Remove-AppLeftovers $found $left $null
        $done.Quitados | Should -Be 0
        [IO.Directory]::Exists($fakeData) | Should -BeTrue
        @(Get-Quarantine).Count | Should -Be 0
        @(Get-ChildItem $store -ErrorAction SilentlyContinue).Count | Should -Be 0
    }
}

Describe 'Forzar la desinstalación' {
    BeforeEach {
        foreach ($file in $quarantineFile, $historyFile) { if ([IO.File]::Exists($file)) { [IO.File]::Delete($file) } }
        Mock Get-QuarantineRoot { $store }
        Mock Start-Process { Microsoft.PowerShell.Management\Start-Process -FilePath $FilePath -ArgumentList $ArgumentList -WindowStyle Hidden -Wait:$Wait -PassThru }
        # Sin pedido de administrador: lo que lo necesite falla como si dijeras que no.
        Mock Start-Process -ParameterFilter { $Verb -eq 'RunAs' } { throw 'cancelado' }
    }

    It 'cierra el programa, quita todo aunque su desinstalador no ande, y Restaurar lo devuelve' {
        Install-FakeApp 'rem nada'
        Copy-Item "$env:SystemRoot\System32\ping.exe" "$fakeFolder\zorzal.exe" -Force
        $running = Microsoft.PowerShell.Management\Start-Process "$fakeFolder\zorzal.exe" '-n 60 127.0.0.1' -WindowStyle Hidden -PassThru
        $found = Get-FakeApp
        Get-ForceBlock $found | Should -Be ''
        $left = @(Find-AppLeftovers $found @() $null)
        $done = Remove-AppLeftovers $found $left $null $true
        $done.Errores | Should -BeNullOrEmpty
        $running.HasExited | Should -BeTrue
        [IO.Directory]::Exists($fakeFolder) | Should -BeFalse
        Test-AppInstalled $found | Should -BeFalse
        $entry = @(Get-Quarantine)
        $entry[0].Nombre | Should -Be "$fakeName (forzada)"
        Restore-Quarantine $entry[0].Id
        [IO.File]::Exists("$fakeFolder\zorzal.exe") | Should -BeTrue
        Test-AppInstalled $found | Should -BeTrue
    }

    It 'si un archivo sigue en uso no deja nada a medias ni la saca de la lista' {
        Install-FakeApp 'rem nada'
        $busy = [IO.File]::Open("$fakeFolder\datos.bin", 'Create', 'ReadWrite', 'None')
        try {
            $found = Get-FakeApp
            $done = Remove-AppLeftovers $found @(Find-AppLeftovers $found @() $null) $null $true
            @($done.Errores).Count | Should -Be 2
            [IO.File]::Exists("$fakeFolder\zorzal.exe") | Should -BeTrue
            [IO.File]::Exists("$fakeFolder\quitar.cmd") | Should -BeTrue
            Test-AppInstalled $found | Should -BeTrue
            [IO.Directory]::Exists($fakeData) | Should -BeFalse
        } finally { $busy.Dispose() }
    }

    It 'mueve archivo por archivo si alguien retiene una biblioteca' {
        Install-FakeApp
        $dll = "$fakeFolder\sub\extension.dll"
        [void][IO.Directory]::CreateDirectory("$fakeFolder\sub")
        Copy-Item "$env:SystemRoot\System32\version.dll" $dll
        # Como el Explorador con una extensión: está cargada en otro programa.
        [IO.File]::WriteAllText("$dataFolder\cargar.ps1", @'
param($dll, $listo)
Add-Type -Namespace P -Name L -MemberDefinition '[DllImport("kernel32", CharSet=CharSet.Unicode)] public static extern IntPtr LoadLibrary(string f);'
if ([P.L]::LoadLibrary($dll) -ne [IntPtr]::Zero) { [IO.File]::WriteAllText($listo, 'ok') }
Start-Sleep 60
'@)
        $holder = Microsoft.PowerShell.Management\Start-Process powershell.exe "-NoProfile -ExecutionPolicy Bypass -File `"$dataFolder\cargar.ps1`" `"$dll`" `"$dataFolder\lista.txt`"" -WindowStyle Hidden -PassThru
        try {
            for ($i = 0; $i -lt 100 -and -not [IO.File]::Exists("$dataFolder\lista.txt"); $i++) { Start-Sleep -Milliseconds 200 }
            [IO.File]::Exists("$dataFolder\lista.txt") | Should -BeTrue
            { [IO.Directory]::Move($fakeFolder, "$store\directo") } | Should -Throw
            [void][IO.Directory]::CreateDirectory($store)
            Move-InUse $fakeFolder "$store\zorzal"
            [IO.File]::Exists("$store\zorzal\sub\extension.dll") | Should -BeTrue
            [IO.File]::Exists("$store\zorzal\zorzal.exe") | Should -BeTrue
            [IO.Directory]::Exists($fakeFolder) | Should -BeFalse
            $holder.HasExited | Should -BeFalse
        } finally { $holder.Kill(); [void]$holder.WaitForExit(5000) }
    }

    It 'la parte con permisos tampoco quita la entrada si la carpeta no salió' {
        Install-FakeApp 'rem nada'
        Mock Start-Process -ParameterFilter { $Verb -eq 'RunAs' } { Microsoft.PowerShell.Management\Start-Process -FilePath $FilePath -ArgumentList $ArgumentList -WindowStyle Hidden -PassThru }
        $busy = [IO.File]::Open("$fakeFolder\datos.bin", 'Create', 'ReadWrite', 'None')
        try {
            $found = Get-FakeApp
            $left = @(Find-AppLeftovers $found @() $null)
            foreach ($item in $left) { $item.Admin = $true }
            $done = Remove-AppLeftovers $found $left $null $true
            @($done.Errores).Count | Should -Be 2
            Test-AppInstalled $found | Should -BeTrue
            [IO.File]::Exists("$fakeFolder\zorzal.exe") | Should -BeTrue
        } finally { $busy.Dispose() }
    }

    It 'no fuerza componentes ni antivirus' {
        Get-ForceBlock (New-AppRecord @{ Componente = $true }) | Should -Not -BeNullOrEmpty
        Mock Get-CimInstance { [pscustomobject]@{ pathToSignedProductExe = 'C:\Program Files\Guardian\av.exe'; pathToSignedReportingExe = '' } }
        Get-ForceBlock (New-AppRecord @{ Carpeta = 'C:\Program Files\Guardian' }) | Should -BeLike '*antivirus*'
        Get-ForceBlock (New-AppRecord @{ Carpeta = 'C:\Program Files\Otro' }) | Should -Be ''
    }

    It 'da vuelta el código de Windows Installer' {
        ConvertTo-PackedCode '{90160000-008C-0000-1000-0000000FF1CE}' | Should -Be '00006109C80000000100000000F01FEC'
        Test-AppKey 'HKLM\SOFTWARE\Classes\Installer\Products\00006109C80000000100000000F01FEC' | Should -BeTrue
        Test-AppKey 'HKLM\SOFTWARE\Classes\Installer\Products' | Should -BeFalse
        Test-AppKey 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Installer\UserData\S-1-5-18\Products' | Should -BeFalse
    }
}

Describe 'Deshacer una desinstalación' {
    BeforeEach {
        foreach ($file in $quarantineFile, $historyFile) { if ([IO.File]::Exists($file)) { [IO.File]::Delete($file) } }
        Mock Get-QuarantineRoot { $store }
    }

    It 'restaurar devuelve los archivos y el registro, sin pisar lo que cambió después' {
        Install-FakeApp
        Set-ItemProperty $runKey 'ZorzalVecinoCIA' 'antes'
        try {
            $found = Get-FakeApp
            $left = @(Find-AppLeftovers $found @() $null | Where-Object { $_.Tipo -in 'Carpeta', 'Clave', 'Valor' })
            [void](Remove-AppLeftovers $found $left $null)
            Set-ItemProperty $runKey 'ZorzalVecinoCIA' 'después'
            Restore-Quarantine @(Get-Quarantine)[0].Id
            [IO.File]::ReadAllText("$fakeData\perfil.txt") | Should -Be 'datos'
            (Get-ItemProperty $fakeKey).Idioma | Should -Be 'es'
            (Get-ItemProperty $runKey).ZorzalPruebaCIA | Should -Be "`"$fakeFolder\zorzal.exe`" -min"
            (Get-ItemProperty $runKey).ZorzalVecinoCIA | Should -Be 'después'
            @(Get-Quarantine).Count | Should -Be 0
        } finally { Remove-ItemProperty -LiteralPath $runKey -Name 'ZorzalVecinoCIA' -ErrorAction SilentlyContinue }
    }

    It 'si solo se tocó el registro también se puede volver atrás' {
        Install-FakeApp
        $found = Get-FakeApp
        $left = @(Find-AppLeftovers $found @() $null | Where-Object { $_.Tipo -eq 'Clave' -and $_.Ruta -like '*Zorzal Prueba CIA' })
        [void](Remove-AppLeftovers $found $left $null)
        Test-Path -LiteralPath $fakeKey | Should -BeFalse
        [void](Repair-Quarantine @($store))
        @(Get-Quarantine).Count | Should -Be 1
        Restore-Quarantine @(Get-Quarantine)[0].Id
        (Get-ItemProperty $fakeKey).Idioma | Should -Be 'es'
    }

    It 'lo que necesita permisos vuelve por el PowerShell aparte' {
        Install-FakeApp
        Mock Start-Process { Microsoft.PowerShell.Management\Start-Process -FilePath $FilePath -ArgumentList $ArgumentList -WindowStyle Hidden -Wait:$Wait -PassThru }
        Mock Start-Process -ParameterFilter { $Verb -eq 'RunAs' } { Microsoft.PowerShell.Management\Start-Process -FilePath $FilePath -ArgumentList $ArgumentList -WindowStyle Hidden -PassThru }
        $found = Get-FakeApp
        $left = @(Find-AppLeftovers $found @() $null | Where-Object { $_.Tipo -eq 'Clave' -and $_.Ruta -like '*Zorzal Prueba CIA' })
        $left[0].Admin = $true
        [void](Remove-AppLeftovers $found $left $null)
        Test-Path -LiteralPath $fakeKey | Should -BeFalse
        Restore-Quarantine @(Get-Quarantine)[0].Id
        (Get-ItemProperty $fakeKey).Idioma | Should -Be 'es'
        Should -Invoke Start-Process -Times 2 -Exactly -ParameterFilter { $Verb -eq 'RunAs' }
    }

    It 'si decís que no al permiso, lo que falta sigue en la cuarentena' {
        Install-FakeApp
        $found = Get-FakeApp
        $left = @(Find-AppLeftovers $found @() $null | Where-Object { $_.Ruta -eq $fakeData -or ($_.Tipo -eq 'Clave' -and $_.Ruta -like '*Zorzal Prueba CIA') })
        [void](Remove-AppLeftovers $found $left $null)
        $items = @(Get-Quarantine)
        $items[0].Registro[0].Admin = $true
        Save-Quarantine $items
        Mock Invoke-ElevatedRemoval { throw 'cancelado' }
        { Restore-Quarantine $items[0].Id } | Should -Throw '*permiso*'
        [IO.Directory]::Exists($fakeData) | Should -BeTrue
        $again = @(Get-Quarantine)
        $again.Count | Should -Be 1
        @($again[0].Registro).Count | Should -Be 1
        @($again[0].Elementos | Where-Object { $_ }).Count | Should -Be 0
    }

    It 'no importa una copia del registro que toque otra clave' {
        $file = Join-Path $dataFolder 'trampa.reg'
        [IO.File]::WriteAllText($file, "Windows Registry Editor Version 5.00`r`n`r`n[HKEY_CURRENT_USER\Software\Zorzal Prueba CIA]`r`n[HKEY_CURRENT_USER\Software\OtraPruebaCIA]`r`n`"a`"=`"b`"`r`n", [Text.Encoding]::Unicode)
        { Restore-LeftoverItem @{ Tipo = 'Clave'; Ruta = 'HKCU\SOFTWARE\Zorzal Prueba CIA'; Archivo = $file } '' } | Should -Throw '*no es la que guardé*'
        Test-Path 'HKCU:\Software\OtraPruebaCIA' | Should -BeFalse
    }
}

Describe 'Datos de las apps de la Store' {
    It 'los copia antes de quitarla y los devuelve cuando está instalada otra vez' {
        Mock Get-QuarantineRoot { $store }
        $family = 'ZorzalPruebaCIA_abcdefgh12345'
        $folder = "$localAppData\Packages\$family"
        $record = New-AppRecord @{ Tipo = 'Store'; Paquete = $family }
        try {
            foreach ($name in 'LocalState\fotos', 'AC\Temp') { [void][IO.Directory]::CreateDirectory("$folder\$name") }
            [IO.File]::WriteAllText("$folder\LocalState\fotos\a.txt", 'mío'); [IO.File]::WriteAllText("$folder\AC\Temp\b.txt", 'caché')
            $entry = Backup-StoreData $record $null
            [IO.File]::Exists("$($entry.Elementos[0].Guardado)\LocalState\fotos\a.txt") | Should -BeTrue
            [IO.File]::Exists("$($entry.Elementos[0].Guardado)\AC\Temp\b.txt") | Should -BeFalse
            [IO.Directory]::Delete($folder, $true)
            { Restore-Quarantine $entry.Id } | Should -Throw '*Primero instalá*'
            [void][IO.Directory]::CreateDirectory($folder)
            Restore-Quarantine $entry.Id
            [IO.File]::ReadAllText("$folder\LocalState\fotos\a.txt") | Should -Be 'mío'
            @(Get-Quarantine | Where-Object { $_.Id -eq $entry.Id }).Count | Should -Be 0
        } finally { foreach ($path in $folder, $store) { if ([IO.Directory]::Exists($path)) { [IO.Directory]::Delete($path, $true) } } }
    }
    It 'si no guardaba nada, no crea una copia' {
        Backup-StoreData (New-AppRecord @{ Tipo = 'Store'; Paquete = 'NoExisteCIA_abcdefgh12345' }) $null | Should -BeNullOrEmpty
    }
}

Describe 'Quitar un programa que no está en la lista' {
    It 'arma el programa a partir de su carpeta y encuentra lo suyo' {
        Install-FakeApp
        Remove-Item -LiteralPath $fakeUninstall -Recurse -Force
        $program = New-ManualProgram $fakeFolder @()
        $program.Corto | Should -Be $fakeName
        $left = @(Find-AppLeftovers $program @() $null)
        ($left | Where-Object { $_.Ruta -eq $fakeFolder }).Seguro | Should -BeTrue
        $left.Ruta | Should -Contain $fakeData
        $left.Ruta | Should -Contain "HKCU\SOFTWARE\$fakeName"
    }
    It 'no acepta carpetas compartidas, sin programas o de otra aplicación' {
        Install-FakeApp
        { New-ManualProgram $env:ProgramFiles @() } | Should -Throw '*comparten varios*'
        { New-ManualProgram $fakeData @() } | Should -Throw '*No veo ningún programa*'
        { New-ManualProgram $fakeFolder @(New-AppRecord @{ Corto = 'Zorzal'; Carpeta = $fakeFolder }) } | Should -Throw '*está en la lista*'
        { New-ManualProgram $fakeFolder @(New-AppRecord @{ Corto = 'Zorzal'; Carpeta = "$fakeFolder\adentro" }) } | Should -Throw '*sigue instalada*'
    }
}

Describe 'Programas que arrancan con Windows' {
    BeforeAll { $approvedKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run' }
    AfterAll { Remove-ItemProperty -LiteralPath $approvedKey -Name 'ZorzalPruebaCIA' -ErrorAction SilentlyContinue }

    It 'los encuentra, los apaga y los vuelve a encender sin borrar nada' {
        Install-FakeApp
        $item = Get-StartupItems @() | Where-Object { $_.Valor -eq 'ZorzalPruebaCIA' }
        $item.Encendido | Should -BeTrue
        $item.Programa | Should -Be "$fakeFolder\zorzal.exe"
        Switch-StartupItem $item $false
        (Get-StartupItems @() | Where-Object { $_.Valor -eq 'ZorzalPruebaCIA' }).Encendido | Should -BeFalse
        (Get-ItemProperty $runKey).ZorzalPruebaCIA | Should -Not -BeNullOrEmpty
        Switch-StartupItem $item $true
        (Get-StartupItems @() | Where-Object { $_.Valor -eq 'ZorzalPruebaCIA' }).Encendido | Should -BeTrue
    }
    It 'lo que se cambia en el Administrador de tareas se ve acá, y al revés' {
        Install-FakeApp
        $get = { Get-StartupItems @() | Where-Object { $_.Valor -eq 'ZorzalPruebaCIA' } }
        $item = & $get; Switch-StartupItem $item $false
        # La app dejó la misma marca que deja Windows.
        ((Get-ItemProperty $approvedKey).ZorzalPruebaCIA[0] -band 1) | Should -Be 1
        $before = [StartupState]::Read()
        # Encendido desde afuera, como lo hace el Administrador de tareas.
        Set-ItemProperty -LiteralPath $approvedKey -Name 'ZorzalPruebaCIA' -Value ([byte[]](2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
        [StartupState]::Read() | Should -Not -Be $before
        $item = & $get; $item.Encendido | Should -BeTrue; Test-StartupChosen $item | Should -BeTrue
        @((Get-Settings).ArranqueApagado | Where-Object { $_.Valor -eq 'ZorzalPruebaCIA' }).Count | Should -Be 1
        Sync-StartupChoices @($item)
        @((Get-Settings).ArranqueApagado | Where-Object { $_.Valor -eq 'ZorzalPruebaCIA' }).Count | Should -Be 0
        # Sin marca no lo eligió nadie: el programa se anotó solo.
        Remove-ItemProperty -LiteralPath $approvedKey -Name 'ZorzalPruebaCIA'
        Test-StartupChosen (& $get) | Should -BeFalse
    }
    It 'aconseja apagar lo que no se usa y lo que ya no existe' {
        Install-FakeApp
        $record = New-AppRecord @{ Corto = $fakeName; Editor = ''; Carpeta = $fakeFolder; Paquete = $null; Nivel = 'Poco'; UltimoUso = (Get-Date).AddDays(-90) }
        $item = Get-StartupItems @($record) | Where-Object { $_.Valor -eq 'ZorzalPruebaCIA' }
        $item.Sobra | Should -BeTrue
        $item.Nombre | Should -Be $fakeName
        [IO.File]::Delete("$fakeFolder\zorzal.exe")
        (Get-StartupItems @() | Where-Object { $_.Valor -eq 'ZorzalPruebaCIA' }).Motivo | Should -Match 'ya no existe'
    }
    It 'solo escribe donde Windows anota el arranque' {
        { Set-StartupItem @{ Tipo = 'Registro'; Ruta = 'HKCU\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'; Valor = 'x'; Encender = $true } '' } | Should -Throw
        { Set-StartupItem @{ Tipo = 'Store'; Ruta = 'HKCU\SOFTWARE\Otra\Cosa'; Valor = 'x'; Encender = $true } '' } | Should -Throw
    }
}

Describe 'Restos de programas que ya no están' {
    It 'los encuentra por el rastro que dejaron y explica por qué' {
        Remove-FakeApp
        [void][IO.Directory]::CreateDirectory($fakeData)
        [IO.File]::WriteAllBytes("$fakeData\datos.bin", (New-Object byte[] 2MB))
        $old = (Get-Date).AddDays(-60)
        [IO.File]::SetLastWriteTime("$fakeData\datos.bin", $old); [IO.File]::SetLastAccessTime("$fakeData\datos.bin", $old); [IO.Directory]::SetLastWriteTime($fakeData, $old)
        Mock Get-GonePrograms { @{ 'zorzalpruebacia' = @{ Ruta = "$fakeFolder\zorzal.exe"; Fecha = $old } } }
        $settings = Get-Settings
        $found = @(Get-OrphanSuggestions $settings (Get-Learning) @())
        $found.Count | Should -Be 1
        $found[0].Rutas | Should -Be @($fakeData)
        $found[0].Confianza | Should -Not -Be 'Alta'
        ($found[0].Detalle -join ' ') | Should -Match 'por última vez'

        $installed = New-AppRecord @{ Nombre = $fakeName; Corto = $fakeName; Clave = 'z'; Editor = ''; Carpeta = $null; Paquete = $null }
        @(Get-OrphanSuggestions $settings (Get-Learning) @($installed)).Count | Should -Be 0
    }
}

Describe 'Registro de uso' {
    It 'decodifica los nombres de UserAssist' { ConvertFrom-Rot13 'P:\Cebtenz Svyrf\iyp.rkr' | Should -Be 'C:\Program Files\vlc.exe' }
    It 'anota cada programa una vez por día' {
        Add-UsageSample; Add-UsageSample
        $data = Read-Json $usageFile @{}
        $data.Desde | Should -Not -BeNullOrEmpty
        foreach ($entry in $data.Apps.Values) { $entry.Dias | Should -Be 1 }
    }
}

Describe 'Tamaño de los programas' {
    It 'recuerda una semana lo que ocupa un programa, o hasta que su carpeta cambie' {
        $folder = Join-Path $TestDrive 'tamano-programa'; [void][IO.Directory]::CreateDirectory($folder); [IO.File]::WriteAllBytes("$folder\a.bin", (New-Object byte[] 1000))
        $known = @{}; $now = [DateTime]'2026-12-30T10:00:00'
        Get-KnownFolderSize $folder $known $now | Should -Be 1000
        $known['*'] | Should -Be $true; $known.Remove('*')
        $known[$folder].Bytes = 7
        Get-KnownFolderSize $folder $known $now.AddDays(6) | Should -Be 7
        $known.ContainsKey('*') | Should -BeFalse
        Get-KnownFolderSize $folder $known $now.AddDays(8) | Should -Be 1000
        $known[$folder].Bytes = 7; [IO.Directory]::SetLastWriteTimeUtc($folder, [DateTime]'2020-01-01')
        Get-KnownFolderSize $folder $known $now.AddDays(8) | Should -Be 1000
    }
}

Describe 'Nombres de aplicaciones en C#' {
    It 'quita versión, bits y aclaraciones, y si no queda nada deja el nombre' {
        foreach ($pair in @('Foo 1.2.3 (x64)', 'Foo'), @('Versión 3.4', 'Versión 3.4'), @('K-Lite 64-BIT Codec', 'K-Lite Codec'), @('Juego v2.0.1 beta', 'Juego beta'), @('', '')) { Get-CleanAppName $pair[0] | Should -Be $pair[1] }
        Get-PublisherToken 'The Ejemplo Company, Inc.' | Should -Be 'ejemplo'
    }
    It 'separa los nombres seguros, los probables y los de la empresa' {
        $app = [pscustomobject]@{ Corto = 'Mi Programa'; Clave = 'MiPrograma2_is1'; Tipo = 'Programa'; Editor = 'Ejemplo Ltd.'; Carpeta = "$env:ProgramFiles\Fabrica\Taller\bin"
            Programas = @('C:\x\taller.exe', 'C:\x\unins000.exe', 'C:\x\setup.exe', 'C:\x\ab.exe', 'C:\x\lanzador.exe') }
        $names = Get-AppIdentity $app
        $names.Fuerte | Should -Be @('miprograma', 'miprograma2'); $names.Debil | Should -Be @('taller', 'lanzador'); $names.Empresa | Should -Be @('ejemplo', 'fabrica')
        $app.Tipo = 'Store'; $app.Programas = @(); $names = Get-AppIdentity $app
        $names.Fuerte | Should -Be 'miprograma'; @($names.Debil).Count | Should -Be 0; $names.Empresa | Should -Be 'ejemplo'
        $app.Clave = '{0A1B}'; $app.Tipo = 'Programa'; $app.Carpeta = $null; $app.Editor = $null; (Get-AppIdentity $app).Fuerte | Should -Be 'miprograma'
    }
}
