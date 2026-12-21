; Icarus Pango addition — Apache-2.0
;
; Per-user Windows installer for Pango Comms.
; Builds PangoComms-Setup-<version>.exe from the Flutter Release folder and
; the sidecar project tree (models stay in %LOCALAPPDATA%\IcarusPango).

#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif
#ifndef AppBuildNumber
  #define AppBuildNumber "1"
#endif
#ifndef SourceDir
  #define SourceDir "..\build\windows\x64\runner\Release"
#endif
#ifndef SidecarDir
  #define SidecarDir "..\sidecar"
#endif
#ifndef OutputDir
  #define OutputDir "..\build\installer"
#endif
#ifndef AppIcon
  #define AppIcon "..\windows\runner\resources\app_icon.ico"
#endif

#define AppName "Pango Comms"
#define AppPublisher "Gjorgji Mladenovski (Pango Coach)"
#define AppCopyright "Copyright (C) 2026 Gjorgji Mladenovski - Pango Coach"
#define AppExeName "pango.exe"
#define AppId "PangoComms"
#define InstallDirName "Pango Comms"

[Setup]
AppId={{A7C3E2F1-9B4D-4E8A-8F21-6D0C0A5B1E01}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher={#AppPublisher}
AppCopyright={#AppCopyright}
AppPublisherURL=https://pango-coach.app
AppSupportURL=https://github.com/GjorgjiML/pango-comms
DefaultDirName={localappdata}\Programs\{#InstallDirName}
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
LicenseFile=..\LICENSE
InfoBeforeFile=NOTICE.txt
OutputDir={#OutputDir}
OutputBaseFilename=PangoComms-Setup-{#AppVersion}
SetupIconFile={#AppIcon}
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
UninstallDisplayIcon={app}\{#AppExeName}
UninstallDisplayName={#AppName}
VersionInfoVersion={#AppVersion}.{#AppBuildNumber}
VersionInfoCompany={#AppPublisher}
VersionInfoCopyright={#AppCopyright}
VersionInfoDescription={#AppName} Setup
VersionInfoProductName={#AppName}
VersionInfoProductVersion={#AppVersion}
CloseApplications=yes
RestartApplications=yes
MinVersion=10.0
; Leave %LOCALAPPDATA%\IcarusPango alone on uninstall.
[Code]
function InitializeUninstall(): Boolean;
begin
  Result := True;
end;

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked
Name: "downloadmodels"; Description: "Prepare AI models after install (opens Downloads in the app)"; GroupDescription: "Optional:"; Flags: unchecked

[Files]
; Flutter Windows Release output (exe, dlls, data/).
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
; Sidecar project: pyproject + lock + source + vocab. First run creates .venv.
; Exclude caches, tests, samples, training, and local venvs.
Source: "{#SidecarDir}\pyproject.toml"; DestDir: "{app}\sidecar"; Flags: ignoreversion
Source: "{#SidecarDir}\uv.lock"; DestDir: "{app}\sidecar"; Flags: ignoreversion
Source: "{#SidecarDir}\README.md"; DestDir: "{app}\sidecar"; Flags: ignoreversion
Source: "{#SidecarDir}\src\*"; DestDir: "{app}\sidecar\src"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{#SidecarDir}\vocab\*"; DestDir: "{app}\sidecar\vocab"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{#SidecarDir}\assets\*"; DestDir: "{app}\sidecar\assets"; Flags: ignoreversion recursesubdirs createallsubdirs
; Asset manifest at {app}\assets\manifest.json so the sidecar finds it alongside data\flutter_assets.
Source: "..\assets\manifest.json"; DestDir: "{app}\assets"; Flags: ignoreversion
; Licence notices next to the app.
Source: "..\LICENSE"; DestDir: "{app}"; Flags: ignoreversion
Source: "NOTICE.txt"; DestDir: "{app}"; DestName: "NOTICE"; Flags: ignoreversion

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppExeName}"
Name: "{group}\{cm:UninstallProgram,{#AppName}}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExeName}"; Description: "{cm:LaunchProgram,{#AppName}}"; Flags: nowait postinstall skipifsilent

[UninstallDelete]
; Drop empty dirs the app may leave under the install folder. Never touch
; %LOCALAPPDATA%\IcarusPango (analyses, models, settings).
Type: filesandordirs; Name: "{app}\sidecar\.venv"
Type: dirifempty; Name: "{app}\sidecar"
Type: dirifempty; Name: "{app}"
