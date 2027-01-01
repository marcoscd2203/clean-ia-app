; Instalador de NitroSweep PC Optimizer para Inno Setup 6.5 o posterior.
; Se compila con Compilar-Setup.ps1, que pasa la versión de version.txt.

#ifndef AppVersion
  #error Compilá con Compilar-Setup.ps1 o pasá /DAppVersion=x.y.z a ISCC.
#endif

#define AppName "NitroSweep PC Optimizer"
; El .exe y el instalador conservan el nombre viejo: las versiones instaladas los buscan así para actualizarse.
#define OldName "Clean IA App"
#define AppExe "CleanIAApp.exe"
#define OldExe "Limpiador-IA.exe"
#define MsiUpgradeCode "{971DA232-086F-40CD-8B24-1E1AE6AFB1D8}"

[Setup]
AppId={{5C0B7E2A-6B1D-4F0E-9A3C-8E2D4B7F1A60}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher=NitroSweep
VersionInfoVersion={#AppVersion}.0
VersionInfoProductName={#AppName}
VersionInfoDescription=Instalador de {#AppName}

; La app limpia el perfil de quien la usa: por defecto se instala solo para ese usuario,
; sin pedir administrador. El diálogo permite instalarla para todos.
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=commandline dialog
DefaultDirName={autopf}\NitroSweep
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
UsedUserAreasWarning=no

ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
; 1607: la primera que admite .NET Framework 4.8, que es el que se baja si falta, y trae PowerShell 5.1.
MinVersion=10.0.14393

OutputDir=..
OutputBaseFilename=Setup-Clean-IA-App-{#AppVersion}
SetupIconFile=Limpiador-IA.ico
UninstallDisplayIcon={app}\{#AppExe}
UninstallDisplayName={#AppName}
WizardStyle=modern dynamic
Compression=lzma2/ultra64
SolidCompression=yes

; Si la app está abierta (aunque sea en la bandeja) se cierra sola antes de copiar.
CloseApplications=force
CloseApplicationsFilter=*.exe
RestartApplications=no

[Languages]
; Arranca en el idioma de Windows. Si no es ninguno de los dos, en inglés, que por eso va primero.
Name: "en"; MessagesFile: "compiler:Default.isl"
Name: "es"; MessagesFile: "compiler:Languages\Spanish.isl"

[CustomMessages]
en.DesktopIcon=Create a desktop shortcut
en.Launch=Open {#AppName}
en.Comment=Cleans caches and frees up space
en.MsiFound=You already have the MSI version of {#AppName} (formerly "Clean IA App") installed.%n%nTo avoid having two copies, it's best to uninstall it first. Your settings and quarantine are kept.%n%nUninstall it now?
en.MsiFailed=The MSI version couldn't be uninstalled (code %1). You can remove it from Settings > Apps and open this installer again.
en.NeedsTitle=What {#AppName} needs
en.NeedsSub=I checked this PC. What's missing can be installed now.
en.NeedsNote=Checked items will be installed at the end, from Microsoft Store; by leaving them checked you accept their terms. The fan reader comes with this installer: it adds the signed PawnIO driver and asks for permission. The app works without the optional ones.
en.NeedsAll=This PC has everything it needs. There is nothing to install.
en.NeedOk=Installed
en.NeedMissing=Missing
en.NeedOptional=Missing (optional)
en.NeedWindows=Windows 10 (1607 or later) or 11, 64-bit
en.NeedNet=.NET Framework 4.7.2 or later
en.NeedShell=Windows PowerShell 5.1
en.NeedMedia=Windows media features: to compare videos
en.NeedWebp=WebP photos: to find similar photos
en.NeedHeif=HEIC photos, the iPhone ones: to find similar photos
en.NeedWinget=winget: to update and reinstall programs
en.NeedFans=Fan reader: shows every fan and how the processor cooling is doing
en.NeedNoShell=Windows PowerShell 5.1 is part of Windows, but it's missing or damaged on this PC, and the app can't update itself without it.%n%nInstall pending Windows updates and open this installer again.
en.NetDownload=Downloading .NET Framework from Microsoft...
en.NetFailed=.NET Framework couldn't be installed (%1). Check your internet connection, or download it from dotnet.microsoft.com, and open this installer again.
en.NeedInstalling=Installing %1...
en.NeedFailed=I couldn't install this on its own:%n%n%1%nThe app is installed and works anyway. I'll open the Microsoft Store page so you can finish it.
en.RemoveData=Delete your {#AppName} data too?%n%nThis includes settings, history and quarantine: whatever is there is lost forever.%n%nAnything you quarantined from other drives isn't deleted: it stays in the hidden folder LimpiadorIA.Cuarentena on each of them.%n%nIf you choose No, it stays in %1.
es.Comment=Limpia cachés y libera espacio
es.DesktopIcon=Crear un acceso directo en el escritorio
es.Launch=Abrir {#AppName}
es.MsiFound=Ya tenés instalada la versión de {#AppName} (antes «Clean IA App») que usa el instalador MSI.%n%nPara no tener dos copias conviene desinstalarla primero. Tus ajustes y la cuarentena se conservan.%n%n¿La desinstalo ahora?
es.MsiFailed=No se pudo desinstalar la versión MSI (código %1). Podés quitarla desde Configuración > Aplicaciones y volver a abrir este instalador.
es.NeedsTitle=Lo que necesita {#AppName}
es.NeedsSub=Revisé esta PC. Lo que falte se puede instalar ahora.
es.NeedsNote=Lo marcado se instala al final, desde Microsoft Store; al dejarlo marcado aceptás sus condiciones. El lector de ventiladores viene en este instalador: agrega el controlador firmado PawnIO y pide permiso. Sin lo opcional la app funciona igual.
es.NeedsAll=Esta PC tiene todo lo necesario. No hace falta instalar nada.
es.NeedOk=Instalado
es.NeedMissing=Falta
es.NeedOptional=Falta (opcional)
es.NeedWindows=Windows 10 (1607 o posterior) u 11, de 64 bits
es.NeedNet=.NET Framework 4.7.2 o posterior
es.NeedShell=Windows PowerShell 5.1
es.NeedMedia=Funciones multimedia de Windows: para comparar videos
es.NeedWebp=Fotos WebP: para buscar fotos parecidas
es.NeedHeif=Fotos HEIC, las del iPhone: para buscar fotos parecidas
es.NeedWinget=winget: para actualizar y reinstalar programas
es.NeedFans=Lector de ventiladores: muestra cada uno y cómo anda la refrigeración
es.NeedNoShell=Windows PowerShell 5.1 es parte de Windows, pero en esta PC falta o está dañado, y sin él la app no puede actualizarse.%n%nInstalá las actualizaciones pendientes de Windows y volvé a abrir este instalador.
es.NetDownload=Bajando .NET Framework de Microsoft...
es.NetFailed=No se pudo instalar .NET Framework (%1). Revisá la conexión a internet, o bajalo de dotnet.microsoft.com, y volvé a abrir este instalador.
es.NeedInstalling=Instalando %1...
es.NeedFailed=No pude instalar esto por mi cuenta:%n%n%1%nLa app quedó instalada y funciona igual. Te abro la página de Microsoft Store para que lo termines.
es.RemoveData=¿Borrar también tus datos de {#AppName}?%n%nIncluye los ajustes, el historial y la cuarentena: lo que esté ahí se pierde para siempre.%n%nLo que hayas mandado a la cuarentena desde otras unidades no se borra: queda en la carpeta oculta LimpiadorIA.Cuarentena de cada una.%n%nSi elegís No, quedan en %1.

[Tasks]
Name: "desktopicon"; Description: "{cm:DesktopIcon}"; Flags: unchecked

[Files]
Source: "..\{#AppExe}"; DestDir: "{app}"; Flags: ignoreversion

[InstallDelete]
; El .exe de las versiones que se llamaban «Limpiador de IA».
Type: files; Name: "{app}\{#OldExe}"
Type: files; Name: "{autoprograms}\Limpiador de IA.lnk"
Type: files; Name: "{autodesktop}\Limpiador de IA.lnk"
; Los accesos directos con el nombre anterior.
Type: files; Name: "{autoprograms}\{#OldName}.lnk"
Type: files; Name: "{autodesktop}\{#OldName}.lnk"

[Icons]
Name: "{autoprograms}\{#AppName}"; Filename: "{app}\{#AppExe}"; Comment: "{cm:Comment}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon

[Registry]
; La app crea este valor si activás «arrancar con Windows»; al desinstalar se quita.
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: none; ValueName: "LimpiadorIA"; Flags: dontcreatekey uninsdeletevalue
; El nombre y el enlace que usan los avisos de Windows: los crea la app y se van con ella.
Root: HKCU; Subkey: "Software\Classes\AppUserModelId\NitroSweep.PCOptimizer"; ValueType: none; Flags: dontcreatekey uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\nitrosweep"; ValueType: none; Flags: dontcreatekey uninsdeletekey

[Run]
Filename: "{app}\{#AppExe}"; Description: "{cm:Launch}"; Flags: nowait postinstall skipifsilent

[Code]
function MsiEnumRelatedProducts(UpgradeCode: String; Reserved: DWORD; Index: DWORD; ProductCode: String): Cardinal;
  external 'MsiEnumRelatedProductsW@msi.dll stdcall';

function FindMsiProduct(var ProductCode: String): Boolean;
var
  Buffer: String;
begin
  Buffer := StringOfChar(' ', 39);
  Result := MsiEnumRelatedProducts('{#MsiUpgradeCode}', 0, 0, Buffer) = 0;
  if Result then
    ProductCode := Copy(Buffer, 1, 38);
end;

function InitializeSetup(): Boolean;
var
  ProductCode: String;
  Code: Integer;
begin
  Result := True;
  if not FindMsiProduct(ProductCode) then
    Exit;
  if WizardSilent() then
    Exit;
  if MsgBox(CustomMessage('MsiFound'), mbConfirmation, MB_YESNO) <> IDYES then
    Exit;
  // msiexec pide los permisos que necesite por su cuenta.
  if not Exec(ExpandConstant('{sys}\msiexec.exe'), '/x ' + ProductCode + ' /passive /norestart', '',
              SW_SHOW, ewWaitUntilTerminated, Code) or ((Code <> 0) and (Code <> 3010)) then
  begin
    MsgBox(FmtMessage(CustomMessage('MsiFailed'), [IntToStr(Code)]), mbError, MB_OK);
    Result := False;
  end;
end;

// ---- Lo que la app necesita. Actualizándose sola (en silencio) no pregunta ni baja nada.
const
  PackagesKey = 'Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\Repository\Packages';
  NetLink = 'https://go.microsoft.com/fwlink/?LinkId=2085155';

var
  NeedsPage: TWizardPage;
  NeedsList: TNewCheckListBox;
  NetPage: TDownloadWizardPage;
  WebpRow, HeifRow, WingetRow, MediaRow, FansRow: Integer;

// 461808 es la 4.7.2: la pide el lector de ventiladores (LibreHardwareMonitor). Windows la trae desde la 1803.
function HasNet(): Boolean;
var
  Release: Cardinal;
begin
  Result := RegQueryDWordValue(HKLM64, 'SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full', 'Release', Release) and (Release >= 461808);
end;

function HasShell(): Boolean;
var
  Version: String;
begin
  Result := RegQueryStringValue(HKLM64, 'SOFTWARE\Microsoft\PowerShell\3\PowerShellEngine', 'PowerShellVersion', Version)
    and (Pos('5.1', Version) = 1) and FileExists(ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'));
end;

function HasMedia(): Boolean;
begin
  Result := FileExists(ExpandConstant('{sys}\mfplat.dll')) and FileExists(ExpandConstant('{sys}\mfreadwrite.dll'));
end;

function HasFans(): Boolean;
begin
  Result := RegKeyExists(HKLM64, 'SYSTEM\CurrentControlSet\Services\NitroSweepSensores');
end;

function HasPackage(Name: String): Boolean;
var
  Names: TArrayOfString;
  I: Integer;
begin
  Result := False;
  if RegGetSubkeyNames(HKCU, PackagesKey, Names) then
    for I := 0 to GetArrayLength(Names) - 1 do
      if Pos(Lowercase(Name) + '_', Lowercase(Names[I])) = 1 then
        Result := True;
end;

// Agrega un renglón. Lo que ya está queda fijo; lo opcional que falta viene marcado y se puede desmarcar.
function AddNeed(Name: String; Present, Optional: Boolean): Integer;
var
  State: String;
begin
  if Present then State := CustomMessage('NeedOk')
  else if Optional then State := CustomMessage('NeedOptional')
  else State := CustomMessage('NeedMissing');
  Result := NeedsList.AddCheckBox(CustomMessage(Name), State, 0, True, Optional and not Present, False, True, nil);
  Log('Requisito ' + Name + ': ' + State);
end;

procedure InitializeWizard();
var
  Note: TNewStaticText;
begin
  NetPage := CreateDownloadPage(SetupMessage(msgWizardPreparing), CustomMessage('NetDownload'), nil);
  NeedsPage := CreateCustomPage(wpSelectTasks, CustomMessage('NeedsTitle'), CustomMessage('NeedsSub'));
  NeedsList := TNewCheckListBox.Create(NeedsPage);
  NeedsList.Parent := NeedsPage.Surface;
  NeedsList.Width := NeedsPage.SurfaceWidth;
  NeedsList.Height := NeedsPage.SurfaceHeight - ScaleY(70);
  NeedsList.Anchors := [akLeft, akTop, akRight, akBottom];
  AddNeed('NeedWindows', True, False);
  AddNeed('NeedNet', HasNet(), False);
  AddNeed('NeedShell', HasShell(), False);
  MediaRow := AddNeed('NeedMedia', HasMedia(), True);
  WebpRow := AddNeed('NeedWebp', HasPackage('Microsoft.WebpImageExtension'), True);
  HeifRow := AddNeed('NeedHeif', HasPackage('Microsoft.HEIFImageExtension'), True);
  WingetRow := AddNeed('NeedWinget', HasPackage('Microsoft.DesktopAppInstaller'), True);
  FansRow := AddNeed('NeedFans', HasFans(), True);
  Note := TNewStaticText.Create(NeedsPage);
  Note.Parent := NeedsPage.Surface;
  Note.AutoSize := False;
  Note.WordWrap := True;
  Note.Top := NeedsList.Top + NeedsList.Height + ScaleY(8);
  Note.Width := NeedsPage.SurfaceWidth;
  Note.Height := ScaleY(62);
  Note.Anchors := [akLeft, akRight, akBottom];
  if HasNet() and HasShell() and not (NeedsList.ItemEnabled[MediaRow] or NeedsList.ItemEnabled[WebpRow] or NeedsList.ItemEnabled[HeifRow] or NeedsList.ItemEnabled[WingetRow] or NeedsList.ItemEnabled[FansRow]) then
    Note.Caption := CustomMessage('NeedsAll')
  else
    Note.Caption := CustomMessage('NeedsNote');
end;

// Solo se ejecuta si lo firmó Microsoft.
function SignedByMicrosoft(FileName: String): Boolean;
var
  Code: Integer;
begin
  Result := Exec(ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'), '-NoProfile -NonInteractive -Command "$s = Get-AuthenticodeSignature -LiteralPath ''' + FileName +
    '''; if ($s.Status -ne ''Valid'' -or $s.SignerCertificate.Subject -notmatch ''O=Microsoft Corporation(,|$)'') { exit 1 }"', '', SW_HIDE, ewWaitUntilTerminated, Code) and (Code = 0);
end;

// Lo obligatorio va antes de copiar nada: sin eso la app no abre.
function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  Code: Integer;
  Setup: String;
begin
  Result := '';
  if WizardSilent() then
    Exit;
  if not HasShell() then
  begin
    Result := CustomMessage('NeedNoShell');
    Exit;
  end;
  if HasNet() then
    Exit;
  Setup := ExpandConstant('{tmp}\ndp48-web.exe');
  NetPage.Clear;
  NetPage.Add(NetLink, 'ndp48-web.exe', '');
  NetPage.Show;
  try
    try
      NetPage.Download;
    except
      Result := FmtMessage(CustomMessage('NetFailed'), [GetExceptionMessage]);
      Exit;
    end;
  finally
    NetPage.Hide;
  end;
  if not SignedByMicrosoft(Setup) then
    Result := FmtMessage(CustomMessage('NetFailed'), ['Microsoft'])
  else if not ShellExec('runas', Setup, '/passive /norestart', '', SW_SHOW, ewWaitUntilTerminated, Code) then
    Result := FmtMessage(CustomMessage('NetFailed'), [SysErrorMessage(Code)])
  else if (Code = 3010) or (Code = 1641) then
    NeedsRestart := True
  else if Code <> 0 then
    Result := FmtMessage(CustomMessage('NetFailed'), [IntToStr(Code)]);
end;

function Wanted(Row: Integer): Boolean;
begin
  Result := NeedsList.ItemEnabled[Row] and NeedsList.Checked[Row];
end;

// Con winget, sin ventanas y como la persona que abrió el instalador: los códecs se instalan por usuario.
function InstallFromStore(Name, Id: String): Boolean;
var
  Code: Integer;
begin
  WizardForm.StatusLabel.Caption := FmtMessage(CustomMessage('NeedInstalling'), [CustomMessage(Name)]);
  Result := ExecAsOriginalUser(ExpandConstant('{cmd}'), '/c winget install --id ' + Id + ' --source msstore --accept-source-agreements --accept-package-agreements --disable-interactivity', '',
    SW_HIDE, ewWaitUntilTerminated, Code) and (Code = 0);
  Log('Instalar ' + Name + ': ' + IntToStr(Code));
end;

procedure OpenPage(Link: String);
var
  Code: Integer;
begin
  ShellExecAsOriginalUser('open', Link, '', '', SW_SHOW, ewNoWait, Code);
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  Failed, Page: String;
  Code: Integer;
begin
  if (CurStep <> ssPostInstall) or WizardSilent() then
    Exit;
  Failed := '';
  Page := '';
  if Wanted(WebpRow) and not InstallFromStore('NeedWebp', '9PG2DK419DRG') then
  begin
    Failed := Failed + '- ' + CustomMessage('NeedWebp') + #13#10;
    Page := 'ms-windows-store://pdp/?ProductId=9PG2DK419DRG';
  end;
  if Wanted(HeifRow) and not InstallFromStore('NeedHeif', '9PMMSR1CGPWG') then
  begin
    Failed := Failed + '- ' + CustomMessage('NeedHeif') + #13#10;
    Page := 'ms-windows-store://pdp/?ProductId=9PMMSR1CGPWG';
  end;
  // El lector viaja adentro de la app. Si no se da el permiso, la página Rendimiento lo vuelve a ofrecer.
  if Wanted(FansRow) then
  begin
    WizardForm.StatusLabel.Caption := FmtMessage(CustomMessage('NeedInstalling'), [CustomMessage('NeedFans')]);
    if not ShellExec('runas', ExpandConstant('{app}\{#AppExe}'), '--sensores', '', SW_HIDE, ewWaitUntilTerminated, Code) then
      Code := -1;
    Log('Instalar NeedFans: ' + IntToStr(Code));
  end;
  // winget no se puede instalar a sí mismo, y lo multimedia de Windows N se agrega desde Configuración.
  if Wanted(WingetRow) then
  begin
    Failed := Failed + '- ' + CustomMessage('NeedWinget') + #13#10;
    Page := 'ms-windows-store://pdp/?ProductId=9NBLGGH4NNS1';
  end;
  if Failed <> '' then
  begin
    MsgBox(FmtMessage(CustomMessage('NeedFailed'), [Failed]), mbInformation, MB_OK);
    OpenPage(Page);
  end;
  if Wanted(MediaRow) then
    OpenPage('ms-settings:optionalfeatures');
end;

// Al mudarse de «para todos» a la cuenta, o si la mudanza se arrepiente, se quita una copia y queda la otra.
function OtherCopy(): Boolean;
var
  Key: String;
begin
  Key := 'Software\Microsoft\Windows\CurrentVersion\Uninstall\{5C0B7E2A-6B1D-4F0E-9A3C-8E2D4B7F1A60}_is1';
  if IsAdminInstallMode() then
    Result := RegKeyExists(HKCU, Key)
  else
    Result := RegKeyExists(HKLM64, Key) or RegKeyExists(HKLM32, Key);
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  DataDir: String;
  Code: Integer;
begin
  // La app abierta bloquearía su .exe y seguiría usando la carpeta de datos: se cierra antes.
  if CurUninstallStep = usUninstall then
  begin
    Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /IM {#AppExe}', '', SW_HIDE, ewWaitUntilTerminated, Code);
    // Los programas que abría la app vuelven a abrirse con Windows, y se quitan los límites de subida.
    if not OtherCopy() then
      Exec(ExpandConstant('{app}\{#AppExe}'), '--soltar', '', SW_HIDE, ewWaitUntilTerminated, Code);
  end;
  if CurUninstallStep <> usPostUninstall then
    Exit;
  // El lector de ventiladores se va con la app. En silencio no: así también se muda la app de «para todos» a la cuenta, y ahí tiene que quedar.
  if not UninstallSilent() and FileExists(ExpandConstant('{commonpf64}\NitroSweep Sensores\NitroSweepSensores.exe')) then
    ShellExec('runas', ExpandConstant('{commonpf64}\NitroSweep Sensores\NitroSweepSensores.exe'), '--quitar', '', SW_HIDE, ewWaitUntilTerminated, Code);
  DataDir := ExpandConstant('{localappdata}\LimpiadorIA');
  if UninstallSilent() or not DirExists(DataDir) then
    Exit;
  if MsgBox(FmtMessage(CustomMessage('RemoveData'), [DataDir]), mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES then
    DelTree(DataDir, True, True, True);
end;
