; Instalador do Essentials (Inno Setup 6). Compile com build\build.ps1.
#define AppName "Essentials"
#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif
#define Src ".."

[Setup]
AppId={{6B0E9F3A-4C2D-4E8B-9A71-3F5C2D8E1A47}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher=JoaoLatczuk
AppPublisherURL=https://joaolatczuk.com.br/
DefaultDirName={autopf}\{#AppName}
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
PrivilegesRequired=admin
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir={#Src}\dist
OutputBaseFilename=Essentials-Setup-{#AppVersion}
SetupIconFile={#Src}\assets\essentials.ico
UninstallDisplayIcon={app}\Essentials.exe
WizardStyle=modern
Compression=lzma2/max
SolidCompression=yes
MinVersion=10.0

[Languages]
Name: "ptbr"; MessagesFile: "compiler:Languages\BrazilianPortuguese.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#Src}\dist\Essentials.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#Src}\Essentials.ps1";      DestDir: "{app}"; Flags: ignoreversion
Source: "{#Src}\apps.json";           DestDir: "{app}"; Flags: ignoreversion
Source: "{#Src}\lib\*";               DestDir: "{app}\lib"; Flags: ignoreversion recursesubdirs
Source: "{#Src}\assets\*";            DestDir: "{app}\assets"; Flags: ignoreversion recursesubdirs
#ifdef ComInstaladores
Source: "{#Src}\instaladores\*";      DestDir: "{app}\instaladores"; Excludes: ".gitkeep"; Flags: ignoreversion recursesubdirs skipifsourcedoesntexist
#endif
Source: "{#Src}\README.md";           DestDir: "{app}"; Flags: ignoreversion
; marcador: faz o app guardar backup, logs e config em Documentos\Essentials
Source: "instalado.txt"; DestDir: "{app}"; DestName: ".instalado"; Flags: ignoreversion

[Dirs]
Name: "{app}\instaladores"

[Icons]
Name: "{group}\{#AppName}";         Filename: "{app}\Essentials.exe"; AppUserModelID: "JoaoLatczuk.Essentials"
Name: "{group}\Backups e logs";     Filename: "{userdocs}\Essentials"
Name: "{group}\Desinstalar {#AppName}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#AppName}";   Filename: "{app}\Essentials.exe"; Tasks: desktopicon; AppUserModelID: "JoaoLatczuk.Essentials"

[Run]
Filename: "{app}\Essentials.exe"; Description: "{cm:LaunchProgram,{#AppName}}"; Flags: postinstall nowait skipifsilent runascurrentuser
