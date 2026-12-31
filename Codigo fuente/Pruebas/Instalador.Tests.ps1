# El MSI comprueba lo mismo que el instalador .exe. Se arma con un programa de mentira y se le preguntan sus condiciones: no se instala nada.
Describe 'Los requisitos del MSI' {
    BeforeAll {
        $source = Split-Path -Parent $PSScriptRoot
        $folder = Join-Path $TestDrive 'Codigo fuente'; [void][IO.Directory]::CreateDirectory($folder)
        foreach ($name in 'Compilar-Instalador.ps1', 'version.txt', 'Limpiador-IA.ico') { Copy-Item -LiteralPath (Join-Path $source $name) -Destination $folder }
        $version = (Get-Content -LiteralPath (Join-Path $source 'version.txt') -Raw).Trim()
        Add-Type -OutputType WindowsApplication -OutputAssembly (Join-Path $TestDrive 'CleanIAApp.exe') -TypeDefinition "[assembly: System.Reflection.AssemblyFileVersion(`"$version.0`")] public static class Nada { public static void Main() { } }"
        $package = Join-Path $TestDrive 'prueba.msi'
        & (Join-Path $folder 'Compilar-Instalador.ps1') -OutputPath $package | Out-Null

        function Use-Com($object, [string]$name, [string]$kind, [object[]]$values) {
            $object.GetType().InvokeMember($name, $kind, $null, $object, [object[]]@($values | ForEach-Object { $_.PSObject.BaseObject }))
        }
        function Test-Package([hashtable]$changes) {
            foreach ($name in $changes.Keys) { [void](Use-Com $session 'Property' 'SetProperty' @([string]$name, [string]$changes[$name])) }
            @($conditions | Where-Object { (Use-Com $session 'EvaluateCondition' 'InvokeMethod' @($_)) -ne 1 }).Count
        }
        $installer = New-Object -ComObject WindowsInstaller.Installer
        [void](Use-Com $installer 'UILevel' 'SetProperty' @(2))
        $database = Use-Com $installer 'OpenDatabase' 'InvokeMethod' @($package, 0)
        $view = Use-Com $database 'OpenView' 'InvokeMethod' @('SELECT `Condition` FROM `LaunchCondition`')
        [void]$view.GetType().InvokeMember('Execute', 'InvokeMethod', $null, $view, $null)
        $conditions = @(while ($record = $view.GetType().InvokeMember('Fetch', 'InvokeMethod', $null, $view, $null)) { Use-Com $record 'StringData' 'GetProperty' @(1) })
        [void]$view.GetType().InvokeMember('Close', 'InvokeMethod', $null, $view, $null)
        foreach ($one in $view, $database) { [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($one) }
        $session = Use-Com $installer 'OpenPackage' 'InvokeMethod' @($package, 1)
        $searched = Use-Com $session 'DoAction' 'InvokeMethod' @('AppSearch')
    }
    AfterAll {
        foreach ($one in $session, $installer) { if ($one) { [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($one) } }
        [GC]::Collect(); [GC]::WaitForPendingFinalizers()
    }
    It 'la búsqueda anda y una PC al día pasa' {
        $searched | Should -Be 1
        $conditions.Count | Should -Be 4
        Test-Package @{} | Should -Be 0
    }
    It 'los dos instaladores piden el mismo .NET, y es el que necesita el lector de ventiladores' {
        [IO.File]::ReadAllText((Join-Path $source 'Limpiador-IA.iss')) | Should -Match 'Release >= 461808'; [IO.File]::ReadAllText((Join-Path $source 'Compilar-Instalador.ps1')) | Should -Match 'NETRELEASE >= "#461808"'
    }
    It 'frena si falta .NET 4.7.2, PowerShell 5.1 o Windows 10, y nunca al desinstalar' {
        $good = @{ WINDOWSMAJOR = '#10'; NETRELEASE = '#461808'; POWERSHELLVERSION = '5.1.19041.1' }
        Test-Package $good | Should -Be 0
        foreach ($bad in @{ NETRELEASE = '' }, @{ NETRELEASE = '#378389' }, @{ NETRELEASE = '#460805' }, @{ POWERSHELLVERSION = '4.0' }, @{ POWERSHELLVERSION = '' }, @{ WINDOWSMAJOR = '' }) {
            $case = $good.Clone(); foreach ($name in $bad.Keys) { $case[$name] = $bad[$name] }
            Test-Package $case | Should -Be 1
        }
        Test-Package @{ WINDOWSMAJOR = ''; NETRELEASE = ''; POWERSHELLVERSION = ''; Installed = '1' } | Should -Be 0
    }
}
