# Cerrar una app abierta, limpiarla y volver a abrirla (Pester 5, Windows PowerShell 5.1).
# Usa programas de mentira compilados en TestDrive: no toca ninguna aplicación real.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) {
        Add-Type -Path (Join-Path $source 'Ayudantes.cs'), (Join-Path $source 'Diagnostico.cs'), (Join-Path $source 'Herramientas.cs'), (Join-Path $source 'Guardia.cs'), (Join-Path $source 'Limpieza.cs'), (Join-Path $source 'Sugerencias.cs'), (Join-Path $source 'Ventana.cs') -ReferencedAssemblies System.Windows.Forms, System.Drawing
    }
    . (Join-Path $source 'Motor.ps1')
    # GitHub corre las pruebas como administrador y sin escritorio: acá se prueba el camino común.
    function Test-Elevated { $false }
    $dataFolder = Join-Path $TestDrive 'datos'
    [void][IO.Directory]::CreateDirectory($dataFolder)
    $settingsFile = Join-Path $dataFolder 'ajustes.json'
    $historyFile = Join-Path $dataFolder 'historial.json'
    $logFile = Join-Path $dataFolder 'registro.log'

    # Con «pregunta» no se deja cerrar; con «bandeja» se esconde en lugar de cerrarse.
    $code = @'
using System; using System.IO; using System.Windows.Forms;
public static class Fake {
    [STAThread] public static void Main(string[] args) {
        string mode = Path.GetFileNameWithoutExtension(Application.ExecutablePath);
        File.AppendAllText(Application.ExecutablePath + ".log", "[" + string.Join(" ", args) + "]");
        var form = new Form { Text = "Zorzal", Width = 200, Height = 100 };
        form.FormClosing += delegate(object s, FormClosingEventArgs e) {
            if (mode.EndsWith("pregunta")) e.Cancel = true;
            if (mode.EndsWith("bandeja")) { e.Cancel = true; form.Hide(); }
        };
        Application.Run(form);
    }
}
'@
    $apps = Join-Path $TestDrive 'apps'
    [void][IO.Directory]::CreateDirectory($apps)
    $base = Join-Path $apps 'zorzalnormal.exe'
    Add-Type -TypeDefinition $code -ReferencedAssemblies System.Windows.Forms -OutputAssembly $base -OutputType WindowsApplication
    foreach ($name in 'zorzalpregunta', 'zorzalbandeja') { Copy-Item $base (Join-Path $apps "$name.exe") }

    function Start-Fake([string]$name) {
        $process = Start-Process (Join-Path $apps "$name.exe") -ArgumentList '--perfil uno' -PassThru
        for ($i = 0; $i -lt 40; $i++) { if (@([AppCloser]::WithWindows([int[]]@($process.Id), $true)).Count) { break }; Start-Sleep -Milliseconds 250 }
        return $process.Id
    }
    function New-Row([string]$name) {
        $cache = Join-Path $TestDrive "cache-$name"
        [void][IO.Directory]::CreateDirectory($cache)
        [IO.File]::WriteAllText((Join-Path $cache 'dato.bin'), 'basura')
        [pscustomobject]@{ Entrada = [pscustomobject]@{ Nombre = $name; Proceso = "^$name`$"; Rutas = @($cache); EdadDias = 0; Excluir = @(); Clave = $null } }
    }
    function Get-FakeId([string]$name) { @(Get-Process $name -ErrorAction SilentlyContinue | ForEach-Object Id) }
}

AfterAll { Get-Process zorzalnormal, zorzalpregunta, zorzalbandeja -ErrorAction SilentlyContinue | Stop-Process -Force }

Describe 'Cerrar, limpiar y volver a abrir' {
    It 'sin permiso para cerrar, la omite y no la toca' {
        $id = Start-Fake 'zorzalnormal'
        $row = New-Row 'zorzalnormal'
        $result = @(Invoke-CacheClean @($row) $null 'Prueba')[0]
        $result.Omitida | Should -BeTrue
        Get-FakeId 'zorzalnormal' | Should -Be $id
        [IO.File]::Exists((Join-Path $row.Entrada.Rutas[0] 'dato.bin')) | Should -BeTrue
    }

    It 'la cierra, la limpia y la abre de nuevo con sus argumentos' {
        $before = Get-FakeId 'zorzalnormal'
        $row = New-Row 'zorzalnormal'
        $result = @(Invoke-CacheClean @($row) $null 'Prueba' $true)[0]
        $result.Omitida | Should -BeFalse
        $result.Cerrada | Should -BeTrue
        $result.SinAbrir | Should -BeFalse
        $result.Archivos | Should -Be 1
        Start-Sleep -Seconds 1
        $after = @(Get-FakeId 'zorzalnormal')
        $after.Count | Should -Be 1
        $after[0] | Should -Not -Be $before
        [IO.File]::ReadAllText((Join-Path $apps 'zorzalnormal.exe.log')) | Should -Be '[--perfil uno][--perfil uno]'
    }

    It 'si pregunta algo al cerrarse, la deja abierta y no limpia' {
        $id = Start-Fake 'zorzalpregunta'
        $row = New-Row 'zorzalpregunta'
        $result = @(Invoke-CacheClean @($row) $null 'Prueba' $true)[0]
        $result.Omitida | Should -BeTrue
        $result.Motivo | Should -Match 'sin guardar'
        Get-FakeId 'zorzalpregunta' | Should -Be $id
        [IO.File]::Exists((Join-Path $row.Entrada.Rutas[0] 'dato.bin')) | Should -BeTrue
    }

    It 'si se esconde en la bandeja, la termina y la vuelve a abrir' {
        $id = Start-Fake 'zorzalbandeja'
        $result = @(Invoke-CacheClean @(New-Row 'zorzalbandeja') $null 'Prueba' $true)[0]
        $result.Cerrada | Should -BeTrue
        $result.Archivos | Should -Be 1
        Start-Sleep -Seconds 1
        @(Get-FakeId 'zorzalbandeja').Count | Should -Be 1
        Get-FakeId 'zorzalbandeja' | Should -Not -Be $id
    }

    It 'la vuelve a abrir aunque falle la limpieza' {
        $row = New-Row 'zorzalnormal'
        $before = Get-FakeId 'zorzalnormal'
        Mock Test-SafePath { throw 'falla de prueba' }
        { Invoke-CacheClean @($row) $null 'Prueba' $true } | Should -Throw
        Start-Sleep -Seconds 1
        @(Get-FakeId 'zorzalnormal').Count | Should -Be 1
        Get-FakeId 'zorzalnormal' | Should -Not -Be $before
    }
}

Describe 'Qué no se cierra nunca' {
    It 'ni Python ni los servicios de juegos' {
        Test-Closable ([pscustomobject]@{ Proceso = '^python' }) | Should -BeFalse
        Test-Closable ([pscustomobject]@{ Proceso = $KnownApps['gamingservices'][2] }) | Should -BeFalse
        Test-Closable ([pscustomobject]@{ Proceso = $null }) | Should -BeFalse
        Test-Closable ([pscustomobject]@{ Proceso = '^chrome$' }) | Should -BeTrue
    }

    It 'un proceso adivinado cuya ruta no tiene el nombre de la app' {
        [void](Start-Fake 'zorzalnormal')
        $entry = [pscustomobject]@{ Nombre = 'Zorzales'; Proceso = '^zorzal'; Clave = 'zorzalesdelsur' }
        (Close-App $entry $null).Cerrada | Should -BeFalse
        @(Get-FakeId 'zorzalnormal').Count | Should -BeGreaterThan 0
    }
}

Describe 'Argumentos para volver a abrir' {
    It 'en los navegadores conserva el perfil, descarta la página y recupera las ventanas' {
        Get-ReopenArguments '"C:\X\chrome.exe" --profile-directory="Profile 1" --single-argument https://ejemplo.com' $true $true |
            Should -Be '--profile-directory="Profile 1" --restore-last-session'
        Get-ReopenArguments '"C:\X\chrome.exe" --no-startup-window' $false $true | Should -Be '--no-startup-window'
    }

    It 'si arrancó minimizada pero estaba a la vista, vuelve con ventana' {
        Get-ReopenArguments '"C:\X\Discord.exe" --start-minimized' $true $false | Should -Be ''
        Get-ReopenArguments '"C:\X\Discord.exe" --start-minimized' $false $false | Should -Be '--start-minimized'
        Get-ReopenArguments 'C:\X\app.exe archivo.txt' $true $false | Should -Be 'archivo.txt'
    }
}

Describe 'Permisos de administrador' {
    It 'viene apagado y no se exporta con los ajustes' {
        [IO.File]::Delete($settingsFile)
        (Get-Settings).Administrador | Should -BeFalse
        $machineSettings -contains 'Administrador' | Should -BeTrue
    }
    It 'el bloqueo compartido lo puede abrir la misma cuenta' {
        $name = 'Local\Zorzal.' + [guid]::NewGuid().ToString('N')
        $mutex = New-SharedMutex $name
        try {
            $mutex.WaitOne(0) | Should -BeTrue
            $again = [Threading.Mutex]::OpenExisting($name); $again.Dispose()
            $me = [Security.Principal.WindowsIdentity]::GetCurrent().User
            @($mutex.GetAccessControl().GetAccessRules($true, $false, [Security.Principal.SecurityIdentifier]) | Where-Object { $_.IdentityReference -eq $me }).Count | Should -Be 1
            $mutex.ReleaseMutex()
        } finally { $mutex.Dispose() }
        $signal = New-SharedEvent $name.Replace('Zorzal', 'Aviso')
        try { [void]$signal.Set(); $signal.WaitOne(0) | Should -BeTrue } finally { $signal.Dispose() }
    }
}
