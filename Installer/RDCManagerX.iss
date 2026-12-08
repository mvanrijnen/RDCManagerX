; Inno Setup script for RDCManagerX (setup.exe). Built by Tools\make-installers.ps1, which passes:
;   /DAppVersion=<yyyy.mm.dd.xxx> /DStageDir=<folder with exe, DLLs, LICENSE> /DOutputDir=<folder> /DIconFile=<ico>
; The DLLs go next to the exe: the app uses them when their SHA-256 matches its build (RdcmX.PinnedDll,
; RdcmX.Tailscale), so nothing is extracted to the profile. Per machine (Program Files) by default; the first page
; also offers "only for me" (per user, no admin rights).
; User data (%APPDATA%\RDCManagerX, %LOCALAPPDATA%\RDCManagerX, the vault) is never touched by setup or uninstall.

#ifndef AppVersion
  #error AppVersion is not defined: build with Tools\make-installers.ps1
#endif

[Setup]
; Never change AppId: it ties upgrades and the uninstall entry together.
AppId={{8F1E5398-8E37-44DC-AC38-62A63E5F5ED8}
AppName=RDCManagerX
AppVersion={#AppVersion}
AppVerName=RDCManagerX {#AppVersion}
AppPublisher=mvanrijnen
AppPublisherURL=https://github.com/mvanrijnen/RDCManagerX
AppSupportURL=https://github.com/mvanrijnen/RDCManagerX/issues
AppUpdatesURL=https://github.com/mvanrijnen/RDCManagerX/releases
VersionInfoVersion={#AppVersion}
VersionInfoProductName=RDCManagerX
VersionInfoDescription=RDCManagerX setup
DefaultDirName={autopf}\RDCManagerX
DefaultGroupName=RDCManagerX
DisableProgramGroupPage=yes
PrivilegesRequired=admin
PrivilegesRequiredOverridesAllowed=dialog commandline
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
UninstallDisplayIcon={app}\RDCManagerX.exe
UninstallDisplayName=RDCManagerX
SetupIconFile={#IconFile}
WizardStyle=modern
ChangesAssociations=yes
CloseApplications=yes
RestartApplications=no
Compression=lzma2/max
SolidCompression=yes
OutputDir={#OutputDir}
OutputBaseFilename=RDCManagerX-{#AppVersion}-setup
#ifdef SignToolName
; Only with a configured certificate (make-installers.ps1 passes the tool): signs the uninstaller and this setup.
SignTool={#SignToolName}
SignedUninstaller=yes
#endif

[Languages]
Name: "en"; MessagesFile: "compiler:Default.isl"
Name: "nl"; MessagesFile: "compiler:Languages\Dutch.isl"

[CustomMessages]
en.AssocRdcx=Open .rdcx files with RDCManagerX
nl.AssocRdcx=.rdcx-bestanden openen met RDCManagerX
en.AssocRdg=Open .rdg files with RDCManagerX (instead of Remote Desktop Connection Manager)
nl.AssocRdg=.rdg-bestanden openen met RDCManagerX (in plaats van Remote Desktop Connection Manager)
en.FileTypes=File types:
nl.FileTypes=Bestandstypen:
en.RdcxFile=RDCManagerX file
nl.RdcxFile=RDCManagerX-bestand
en.RdgFile=Remote Desktop Connection Manager file
nl.RdgFile=Remote Desktop Connection Manager-bestand
en.MsiInstalled=RDCManagerX is already installed with the MSI package. Uninstall that first (Settings > Apps), or keep using the MSI for updates.
nl.MsiInstalled=RDCManagerX is al geïnstalleerd met het MSI-pakket. Verwijder dat eerst (Instellingen > Apps), of gebruik voor updates de MSI.

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked
Name: "assocrdcx"; Description: "{cm:AssocRdcx}"; GroupDescription: "{cm:FileTypes}"
Name: "assocrdg"; Description: "{cm:AssocRdg}"; GroupDescription: "{cm:FileTypes}"; Flags: unchecked

[Files]
Source: "{#StageDir}\RDCManagerX.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#StageDir}\tsbridge.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#StageDir}\WebView2Loader.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#StageDir}\LICENSE"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\RDCManagerX"; Filename: "{app}\RDCManagerX.exe"
Name: "{autodesktop}\RDCManagerX"; Filename: "{app}\RDCManagerX.exe"; Tasks: desktopicon

[Registry]
; HKA = HKLM for an all-users install, HKCU for "only for me". Uninstall runs these lines in reverse order, so a
; "delete key if empty" line comes before the lines that fill that key.
; .rdcx: own format.
Root: HKA; Subkey: "Software\Classes\.rdcx"; Flags: uninsdeletekeyifempty
Root: HKA; Subkey: "Software\Classes\.rdcx\OpenWithProgids"; ValueType: string; ValueName: "RDCManagerX.rdcx"; ValueData: ""; Flags: uninsdeletevalue uninsdeletekeyifempty
Root: HKA; Subkey: "Software\Classes\.rdcx"; ValueType: string; ValueName: ""; ValueData: "RDCManagerX.rdcx"; Flags: uninsdeletevalue; Tasks: assocrdcx
Root: HKA; Subkey: "Software\Classes\RDCManagerX.rdcx"; ValueType: string; ValueName: ""; ValueData: "{cm:RdcxFile}"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\RDCManagerX.rdcx\DefaultIcon"; ValueType: string; ValueName: ""; ValueData: """{app}\RDCManagerX.exe"",0"
Root: HKA; Subkey: "Software\Classes\RDCManagerX.rdcx\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\RDCManagerX.exe"" ""%1"""
; .rdg: always in "Open with"; the default only when chosen (RDCMan may still be in use).
Root: HKA; Subkey: "Software\Classes\.rdg"; Flags: uninsdeletekeyifempty
Root: HKA; Subkey: "Software\Classes\.rdg\OpenWithProgids"; ValueType: string; ValueName: "RDCManagerX.rdg"; ValueData: ""; Flags: uninsdeletevalue uninsdeletekeyifempty
Root: HKA; Subkey: "Software\Classes\.rdg"; ValueType: string; ValueName: ""; ValueData: "RDCManagerX.rdg"; Flags: uninsdeletevalue; Tasks: assocrdg
Root: HKA; Subkey: "Software\Classes\RDCManagerX.rdg"; ValueType: string; ValueName: ""; ValueData: "{cm:RdgFile}"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\RDCManagerX.rdg\DefaultIcon"; ValueType: string; ValueName: ""; ValueData: """{app}\RDCManagerX.exe"",0"
Root: HKA; Subkey: "Software\Classes\RDCManagerX.rdg\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\RDCManagerX.exe"" ""%1"""
Root: HKA; Subkey: "Software\Classes\Applications\RDCManagerX.exe"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\Applications\RDCManagerX.exe\SupportedTypes"; ValueType: string; ValueName: ".rdcx"; ValueData: ""
Root: HKA; Subkey: "Software\Classes\Applications\RDCManagerX.exe\SupportedTypes"; ValueType: string; ValueName: ".rdg"; ValueData: ""

[Run]
Filename: "{app}\RDCManagerX.exe"; Description: "{cm:LaunchProgram,RDCManagerX}"; Flags: nowait postinstall skipifsilent

[Code]
// The MSI (Installer\RDCManagerX.wxs) installs into the same Program Files folder; two installers owning the same
// files break each other's upgrades and uninstall. Its UpgradeCode D4F03411-290E-414E-A2D7-511285569430, packed the
// way Windows Installer stores it:
const
  MsiUpgradeCodeKey = 'SOFTWARE\Classes\Installer\UpgradeCodes\11430F4DE092E4142A7D152158654903';

function InitializeSetup: Boolean;
begin
  Result := not RegKeyExists(HKLM64, MsiUpgradeCodeKey);
  if not Result then
    SuppressibleMsgBox(CustomMessage('MsiInstalled'), mbError, MB_OK, IDOK);
end;
