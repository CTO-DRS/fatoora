#ifndef AppVersion
  #define AppVersion "0.10.24"
#endif

#define AppName "Fatoora"
#define AppExeName "fatoora.exe"

[Setup]
AppId={{5A2DE13B-E9AC-4B6A-97AC-37C482CBEB92}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher=CTO-DRS
DefaultDirName={autopf}\Fatoora
DefaultGroupName=Fatoora
UninstallDisplayName=Fatoora
UninstallDisplayIcon={app}\{#AppExeName}
SetupIconFile=..\..\windows\runner\resources\app_icon.ico
OutputDir=..\..\build\installer
OutputBaseFilename=Fatoora-Setup-x64-{#AppVersion}
ArchitecturesAllowed=x64
ArchitecturesInstallIn64BitMode=x64
PrivilegesRequired=admin
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
DisableProgramGroupPage=yes
VersionInfoCompany=CTO-DRS
VersionInfoDescription=Fatoora Windows Setup
VersionInfoProductName=Fatoora
VersionInfoProductVersion={#AppVersion}

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "arabic"; MessagesFile: "compiler:Languages\Arabic.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Additional icons:"; Flags: unchecked

[Files]
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "..\..\build\prerequisites\vc_redist.x64.exe"; DestDir: "{tmp}"; Flags: deleteafterinstall

[Icons]
Name: "{autoprograms}\Fatoora"; Filename: "{app}\{#AppExeName}"
Name: "{autodesktop}\Fatoora"; Filename: "{app}\{#AppExeName}"; Tasks: desktopicon

[Run]
Filename: "{tmp}\vc_redist.x64.exe"; Parameters: "/install /quiet /norestart"; StatusMsg: "Installing Microsoft Visual C++ Runtime..."; Flags: waituntilterminated
Filename: "{app}\{#AppExeName}"; Description: "Launch Fatoora"; Flags: postinstall nowait skipifsilent
