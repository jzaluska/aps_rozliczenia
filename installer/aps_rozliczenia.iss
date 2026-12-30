; Inno Setup script for APS Rozliczenia (Windows x64)
; Preserves per-user encrypted configuration in %APPDATA%\aps_rozliczenia.

#ifndef AppVersion
  #define AppVersion "1.5.0"
#endif

#define AppName "APS Rozliczenia"
#define AppPublisher "APS sp. z o.o."
#define AppURL "https://github.com/jzaluska/aps_rozliczenia"
#define AppExeName "aps_rozliczenia.exe"
#define SourceReleaseDir "..\build\windows\x64\runner\Release"

[Setup]
; Stable GUID for clean in-place upgrades and uninstall detection.
AppId={{8E9A5F1D-4A34-4B76-9F83-2A5D7C6B91E4}}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher={#AppPublisher}
AppPublisherURL={#AppURL}
AppSupportURL={#AppURL}/issues
AppUpdatesURL={#AppURL}/releases
DefaultDirName={autopf}\APS Rozliczenia
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
; Allow both per-user (no UAC) and per-machine (admin) installation.
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog commandline
OutputDir=..\dist
OutputBaseFilename=aps_rozliczenia-{#AppVersion}-windows-x64-setup
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExeName}
UninstallDisplayName={#AppName}
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
RestartApplications=no
VersionInfoVersion={#AppVersion}.0
VersionInfoCompany=APS sp. z o.o.
VersionInfoProductName={#AppName}
VersionInfoDescription=Instalator aplikacji APS Rozliczenia

[Languages]
Name: "polish"; MessagesFile: "compiler:Languages\Polish.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{#SourceReleaseDir}\{#AppExeName}"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#SourceReleaseDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#AppName}"; Filename: "{app}\{#AppExeName}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(AppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent
Filename: "{app}\{#AppExeName}"; Flags: nowait skipifnotsilent; Check: ShouldRelaunchAfterUpdate

[Code]
function ShouldRelaunchAfterUpdate(): Boolean;
begin
  Result := ExpandConstant('{param:APS_RELAUNCH|0}') = '1';
end;
