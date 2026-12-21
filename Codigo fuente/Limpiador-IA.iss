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
MinVersion=10.0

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
en.RemoveData=Delete your {#AppName} data too?%n%nThis includes settings, history and quarantine: whatever is there is lost forever.%n%nAnything you quarantined from other drives isn't deleted: it stays in the hidden folder LimpiadorIA.Cuarentena on each of them.%n%nIf you choose No, it stays in %1.
es.Comment=Limpia cachés y libera espacio
es.DesktopIcon=Crear un acceso directo en el escritorio
es.Launch=Abrir {#AppName}
es.MsiFound=Ya tenés instalada la versión de {#AppName} (antes «Clean IA App») que usa el instalador MSI.%n%nPara no tener dos copias conviene desinstalarla primero. Tus ajustes y la cuarentena se conservan.%n%n¿La desinstalo ahora?
es.MsiFailed=No se pudo desinstalar la versión MSI (código %1). Podés quitarla desde Configuración > Aplicaciones y volver a abrir este instalador.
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

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  DataDir: String;
  Code: Integer;
begin
  // La app abierta bloquearía su .exe y seguiría usando la carpeta de datos: se cierra antes.
  if CurUninstallStep = usUninstall then
    Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /IM {#AppExe}', '', SW_HIDE, ewWaitUntilTerminated, Code);
  if CurUninstallStep <> usPostUninstall then
    Exit;
  DataDir := ExpandConstant('{localappdata}\LimpiadorIA');
  if UninstallSilent() or not DirExists(DataDir) then
    Exit;
  if MsgBox(FmtMessage(CustomMessage('RemoveData'), [DataDir]), mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES then
    DelTree(DataDir, True, True, True);
end;
