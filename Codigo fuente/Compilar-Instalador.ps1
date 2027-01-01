param([string]$OutputPath)

$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
if (-not $OutputPath) { $OutputPath = Join-Path $project 'Setup-Clean-IA-App.msi' }
$OutputPath = [IO.Path]::GetFullPath($OutputPath)
$app = Get-Item -LiteralPath (Join-Path $project 'CleanIAApp.exe')
$version = (Get-Content -LiteralPath (Join-Path $PSScriptRoot 'version.txt') -Raw).Trim()
if ($version -notmatch '^\d+\.\d+\.\d+$') { throw "version.txt debe tener el formato 1.2.3 (tiene '$version')." }
$exeVersion = $app.VersionInfo.FileVersion
if ($exeVersion -ne "$version.0") { throw "CleanIAApp.exe es la versión $exeVersion; compilá primero con Compilar.ps1." }
$icon = Join-Path $PSScriptRoot 'Limpiador-IA.ico'
$stage = Join-Path ([IO.Path]::GetTempPath()) ('Limpiador-MSI-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($stage)

function Invoke-Sql($sql, $record) {
    $view = $database.OpenView($sql)
    try { if ($null -eq $record) { $view.Execute() } else { $view.Execute($record) } }
    finally { $view.Close(); [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($view) }
}

function Set-ComField($object, $name, [int]$index, $value) {
    [void]$object.GetType().InvokeMember($name, 'SetProperty', $null, $object, @($index, $value))
}

function Add-Row($table, [string[]]$columns, [object[]]$values) {
    $record = $installer.CreateRecord($columns.Count)
    try {
        for ($index = 0; $index -lt $values.Count; $index++) {
            $value = $values[$index]
            if ($null -eq $value) { continue }
            if ($value -is [IO.FileInfo]) { $record.SetStream($index + 1, $value.FullName) }
            elseif ($value -is [int]) { Set-ComField $record 'IntegerData' ($index + 1) $value }
            else { Set-ComField $record 'StringData' ($index + 1) ([string]$value) }
        }
        $quoted = ($columns | ForEach-Object { '`{0}`' -f $_ }) -join ', '
        $parameters = (($columns | ForEach-Object { '?' }) -join ', ')
        Invoke-Sql ('INSERT INTO `{0}` ({1}) VALUES ({2})' -f $table,$quoted,$parameters) $record
    } finally { [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($record) }
}

$ddf = Join-Path $stage 'payload.ddf'
$cab = Join-Path $stage 'payload.cab'
$package = Join-Path $stage 'Limpiador.msi'
$installer = $database = $summary = $null
try {
try {
    @"
.OPTION EXPLICIT
.Set Cabinet=ON
.Set Compress=ON
.Set CompressionType=LZX
.Set MaxDiskSize=0
.Set DiskDirectoryTemplate="$stage"
.Set CabinetNameTemplate=payload.cab
.Set InfFileName="$stage\payload.inf"
.Set RptFileName="$stage\payload.rpt"
"$($app.FullName)" MainExe
"@ | Set-Content -LiteralPath $ddf -Encoding ascii
    & (Join-Path ([Environment]::SystemDirectory) 'makecab.exe') /F $ddf | Out-Null
    if ($LASTEXITCODE -or -not [IO.File]::Exists($cab)) { throw 'No se pudo crear el gabinete de instalación.' }
    # Sin MaxDiskSize lo corta cada 1,44 MB, como para disquetes, y el MSI queda con el programa por la mitad. Se comprueba que salga entero.
    $check = Join-Path $stage 'sale'; [void][IO.Directory]::CreateDirectory($check)
    & (Join-Path ([Environment]::SystemDirectory) 'expand.exe') $cab '-F:*' $check | Out-Null
    $back = @(Get-ChildItem -LiteralPath $check -File)
    if ($back.Count -ne 1 -or (Get-FileHash -LiteralPath $back[0].FullName).Hash -ne (Get-FileHash -LiteralPath $app.FullName).Hash) { throw 'El programa no sale entero del gabinete de instalación.' }

    $installer = New-Object -ComObject WindowsInstaller.Installer
    $database = $installer.OpenDatabase($package, 3)
    $schema = @"
CREATE TABLE ``Property`` (``Property`` CHAR(72) NOT NULL, ``Value`` CHAR(0) LOCALIZABLE PRIMARY KEY ``Property``)
CREATE TABLE ``Directory`` (``Directory`` CHAR(72) NOT NULL, ``Directory_Parent`` CHAR(72), ``DefaultDir`` CHAR(255) NOT NULL LOCALIZABLE PRIMARY KEY ``Directory``)
CREATE TABLE ``Component`` (``Component`` CHAR(72) NOT NULL, ``ComponentId`` CHAR(38), ``Directory_`` CHAR(72) NOT NULL, ``Attributes`` SHORT NOT NULL, ``Condition`` CHAR(255), ``KeyPath`` CHAR(72) PRIMARY KEY ``Component``)
CREATE TABLE ``Feature`` (``Feature`` CHAR(38) NOT NULL, ``Feature_Parent`` CHAR(38), ``Title`` CHAR(64) LOCALIZABLE, ``Description`` CHAR(255) LOCALIZABLE, ``Display`` SHORT, ``Level`` SHORT NOT NULL, ``Directory_`` CHAR(72), ``Attributes`` SHORT NOT NULL PRIMARY KEY ``Feature``)
CREATE TABLE ``FeatureComponents`` (``Feature_`` CHAR(38) NOT NULL, ``Component_`` CHAR(72) NOT NULL PRIMARY KEY ``Feature_``, ``Component_``)
CREATE TABLE ``File`` (``File`` CHAR(72) NOT NULL, ``Component_`` CHAR(72) NOT NULL, ``FileName`` CHAR(255) NOT NULL LOCALIZABLE, ``FileSize`` LONG NOT NULL, ``Version`` CHAR(72), ``Language`` CHAR(20), ``Attributes`` SHORT, ``Sequence`` SHORT NOT NULL PRIMARY KEY ``File``)
CREATE TABLE ``Media`` (``DiskId`` SHORT NOT NULL, ``LastSequence`` SHORT NOT NULL, ``DiskPrompt`` CHAR(64) LOCALIZABLE, ``Cabinet`` CHAR(255), ``VolumeLabel`` CHAR(32), ``Source`` CHAR(72) PRIMARY KEY ``DiskId``)
CREATE TABLE ``Shortcut`` (``Shortcut`` CHAR(72) NOT NULL, ``Directory_`` CHAR(72) NOT NULL, ``Name`` CHAR(128) NOT NULL LOCALIZABLE, ``Component_`` CHAR(72) NOT NULL, ``Target`` CHAR(72) NOT NULL, ``Arguments`` CHAR(255), ``Description`` CHAR(255) LOCALIZABLE, ``Hotkey`` SHORT, ``Icon_`` CHAR(72), ``IconIndex`` SHORT, ``ShowCmd`` SHORT, ``WkDir`` CHAR(72), ``DisplayResourceDLL`` CHAR(255), ``DisplayResourceId`` SHORT, ``DescriptionResourceDLL`` CHAR(255), ``DescriptionResourceId`` SHORT PRIMARY KEY ``Shortcut``)
CREATE TABLE ``Icon`` (``Name`` CHAR(72) NOT NULL, ``Data`` OBJECT NOT NULL PRIMARY KEY ``Name``)
CREATE TABLE ``InstallExecuteSequence`` (``Action`` CHAR(72) NOT NULL, ``Condition`` CHAR(255), ``Sequence`` SHORT PRIMARY KEY ``Action``)
CREATE TABLE ``CustomAction`` (``Action`` CHAR(72) NOT NULL, ``Type`` SHORT NOT NULL, ``Source`` CHAR(72), ``Target`` CHAR(255) PRIMARY KEY ``Action``)
CREATE TABLE ``AdminExecuteSequence`` (``Action`` CHAR(72) NOT NULL, ``Condition`` CHAR(255), ``Sequence`` SHORT PRIMARY KEY ``Action``)
CREATE TABLE ``InstallUISequence`` (``Action`` CHAR(72) NOT NULL, ``Condition`` CHAR(255), ``Sequence`` SHORT PRIMARY KEY ``Action``)
CREATE TABLE ``Upgrade`` (``UpgradeCode`` CHAR(38) NOT NULL, ``VersionMin`` CHAR(20), ``VersionMax`` CHAR(20), ``Language`` CHAR(255), ``Attributes`` LONG NOT NULL, ``Remove`` CHAR(255), ``ActionProperty`` CHAR(72) NOT NULL PRIMARY KEY ``UpgradeCode``, ``VersionMin``, ``VersionMax``, ``Language``, ``Attributes``)
CREATE TABLE ``LaunchCondition`` (``Condition`` CHAR(255) NOT NULL, ``Description`` CHAR(255) NOT NULL LOCALIZABLE PRIMARY KEY ``Condition``)
CREATE TABLE ``AppSearch`` (``Property`` CHAR(72) NOT NULL, ``Signature_`` CHAR(72) NOT NULL PRIMARY KEY ``Property``, ``Signature_``)
CREATE TABLE ``Signature`` (``Signature`` CHAR(72) NOT NULL, ``FileName`` CHAR(255) NOT NULL, ``MinVersion`` CHAR(20), ``MaxVersion`` CHAR(20), ``MinSize`` LONG, ``MaxSize`` LONG, ``MinDate`` LONG, ``MaxDate`` LONG, ``Languages`` CHAR(255) PRIMARY KEY ``Signature``)
CREATE TABLE ``RegLocator`` (``Signature_`` CHAR(72) NOT NULL, ``Root`` SHORT NOT NULL, ``Key`` CHAR(255) NOT NULL, ``Name`` CHAR(255), ``Type`` SHORT PRIMARY KEY ``Signature_``)
"@
    foreach ($definition in ($schema -split '\r?\n')) { Invoke-Sql $definition $null }

    $upgradeCode = '{971DA232-086F-40CD-8B24-1E1AE6AFB1D8}'
    $properties = [ordered]@{
        ProductName = 'NitroSweep PC Optimizer'
        Manufacturer = 'NitroSweep'
        ProductVersion = $version
        ProductLanguage = '3082'
        # Cada compilación es un producto nuevo: la tabla Upgrade desinstala la versión anterior.
        ProductCode = [guid]::NewGuid().ToString('B').ToUpperInvariant()
        UpgradeCode = $upgradeCode
        SecureCustomProperties = 'PREVIOUSVERSIONSINSTALLED;NEWERVERSIONDETECTED'
        ALLUSERS = '1'
        ARPPRODUCTICON = 'Limpiador.ico'
        ARPNOMODIFY = '1'
        ARPNOREPAIR = '1'
    }
    foreach ($property in $properties.GetEnumerator()) {
        Add-Row 'Property' @('Property','Value') @($property.Key,$property.Value)
    }

    $dirColumns = 'Directory','Directory_Parent','DefaultDir'
    Add-Row 'Directory' $dirColumns @('TARGETDIR',$null,'SourceDir')
    Add-Row 'Directory' $dirColumns @('ProgramFiles64Folder','TARGETDIR','.')
    # La carpeta y el .exe conservan el nombre viejo: las versiones instaladas se vuelven a abrir desde ahí al actualizarse.
    Add-Row 'Directory' $dirColumns @('INSTALLFOLDER','ProgramFiles64Folder','CLEANIA|Clean IA App')
    Add-Row 'Directory' $dirColumns @('ProgramMenuFolder','TARGETDIR','.')

    Add-Row 'Component' @('Component','ComponentId','Directory_','Attributes','KeyPath') @(
        'AppComponent','{A1E2E01A-AEE8-405A-BB68-6267BEBC36EC}','INSTALLFOLDER',256,'MainExe')
    Add-Row 'Feature' @('Feature','Title','Display','Level','Directory_','Attributes') @(
        'App','NitroSweep',2,1,'INSTALLFOLDER',0)
    Add-Row 'FeatureComponents' @('Feature_','Component_') @('App','AppComponent')
    Add-Row 'File' @('File','Component_','FileName','FileSize','Version','Attributes','Sequence') @(
        'MainExe','AppComponent','CLEANIA.EXE|CleanIAApp.exe',[int]$app.Length,"$version.0",16384,1)
    $upgradeColumns = 'UpgradeCode','VersionMin','VersionMax','Attributes','ActionProperty'
    # Versiones anteriores o iguales: se reemplazan. Versiones más nuevas: se bloquea la instalación.
    Add-Row 'Upgrade' $upgradeColumns @($upgradeCode,$null,$version,512,'PREVIOUSVERSIONSINSTALLED')
    Add-Row 'Upgrade' $upgradeColumns @($upgradeCode,$version,$null,2,'NEWERVERSIONDETECTED')
    Add-Row 'LaunchCondition' @('Condition','Description') @(
        'NOT NEWERVERSIONDETECTED','Ya hay instalada una versión más nueva de NitroSweep.')
    # Lo mismo que mira el instalador .exe. «Installed» delante: sin eso, faltando algo tampoco se podría desinstalar.
    # Un número del registro llega como «#461808», y así se compara como texto: por eso .NET lleva los seis dígitos.
    # Tipo 18: el valor tal cual, en el registro de 64 bits.
    foreach ($need in @(
        @('WINDOWSMAJOR','SOFTWARE\Microsoft\Windows NT\CurrentVersion','CurrentMajorVersionNumber','Installed OR WINDOWSMAJOR','NitroSweep necesita Windows 10 u 11.'),
        @('NETRELEASE','SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full','Release','Installed OR NETRELEASE >= "#461808"','Falta .NET Framework 4.7.2 o posterior. El instalador Setup-NitroSweep .exe lo descarga solo.'),
        @('POWERSHELLVERSION','SOFTWARE\Microsoft\PowerShell\3\PowerShellEngine','PowerShellVersion','Installed OR POWERSHELLVERSION >< "5.1"','Falta Windows PowerShell 5.1, que viene con Windows 10 y 11.'))) {
        Add-Row 'AppSearch' @('Property','Signature_') @($need[0],"Busca$($need[0])")
        Add-Row 'RegLocator' @('Signature_','Root','Key','Name','Type') @("Busca$($need[0])",2,$need[1],$need[2],18)
        Add-Row 'LaunchCondition' @('Condition','Description') @($need[3],$need[4])
    }
    Add-Row 'Media' @('DiskId','LastSequence','Cabinet') @(1,1,'#payload.cab')
    Add-Row '_Streams' @('Name','Data') @('payload.cab',(Get-Item -LiteralPath $cab))
    Add-Row 'Icon' @('Name','Data') @('Limpiador.ico',(Get-Item -LiteralPath $icon))
    Add-Row 'Shortcut' @('Shortcut','Directory_','Name','Component_','Target','Description','Icon_','IconIndex','ShowCmd','WkDir') @(
        'StartMenuLink','ProgramMenuFolder','NITROSWP|NitroSweep PC Optimizer','AppComponent','[#MainExe]',
        'Revisa y limpia archivos del disco','Limpiador.ico',0,1,'INSTALLFOLDER')

    $execute = [ordered]@{
        FindRelatedProducts=25; AppSearch=50; LaunchConditions=100
        CostInitialize=800; FileCost=900; CostFinalize=1000; MigrateFeatureStates=1200; InstallValidate=1400
        RemoveExistingProducts=1450; InstallInitialize=1500; ProcessComponents=1600; UnpublishFeatures=1800
        RemoveShortcuts=3200; RemoveFiles=3500; InstallFiles=4000; CreateShortcuts=4500
        RegisterUser=6000; RegisterProduct=6100; PublishFeatures=6300; PublishProduct=6400; InstallFinalize=6600
    }
    $admin = [ordered]@{
        CostInitialize=800; FileCost=900; CostFinalize=1000; InstallValidate=1400
        InstallInitialize=1500; InstallAdminPackage=3900; InstallFiles=4000; InstallFinalize=6600
    }
    foreach ($action in $execute.GetEnumerator()) {
        Add-Row 'InstallExecuteSequence' @('Action','Sequence') @($action.Key,$action.Value)
    }
    # Al desinstalar del todo, no al actualizar: los programas del arranque escalonado vuelven a abrirse con Windows y se quitan los límites de subida.
    # Tipo 18, un programa ya instalado, más 64: si falla, la desinstalación sigue.
    Add-Row 'CustomAction' @('Action','Type','Source','Target') @('Soltar',82,'MainExe','--soltar')
    Add-Row 'InstallExecuteSequence' @('Action','Condition','Sequence') @('Soltar','REMOVE="ALL" AND NOT UPGRADINGPRODUCTCODE',1420)
    foreach ($action in $admin.GetEnumerator()) {
        Add-Row 'AdminExecuteSequence' @('Action','Sequence') @($action.Key,$action.Value)
    }
    foreach ($action in ([ordered]@{FindRelatedProducts=25;AppSearch=50;LaunchConditions=100;CostInitialize=800;FileCost=900;CostFinalize=1000;MigrateFeatureStates=1200;ExecuteAction=1300}).GetEnumerator()) {
        Add-Row 'InstallUISequence' @('Action','Sequence') @($action.Key,$action.Value)
    }

    $summary = $database.SummaryInformation(12)
    foreach ($entry in ([ordered]@{
        2='Instalador de NitroSweep PC Optimizer'; 3='NitroSweep PC Optimizer'; 4='NitroSweep'; 7='x64;3082'
        9=([guid]::NewGuid().ToString('B').ToUpperInvariant()); 14=500; 15=2
    }).GetEnumerator()) {
        Set-ComField $summary 'Property' $entry.Key $entry.Value
    }
    $summary.Persist()
    $database.Commit()
} finally {
    foreach ($object in $summary,$database,$installer) {
        if ($object) { [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($object) }
    }
}
    Copy-Item -LiteralPath $package -Destination $OutputPath -Force
} finally {
    if ([IO.Directory]::Exists($stage)) { [IO.Directory]::Delete($stage, $true) }
}
Get-Item -LiteralPath $OutputPath
