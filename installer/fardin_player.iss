#define MyAppName "FARDIN PLAYER"
#define MyAppVersion "1.0.0"
#define MyAppPublisher "FARDIN PLAYER"
#define MyAppExeName "fardin_player.exe"

[Setup]
AppId={{A13B43A2-11D2-4A2A-9B45-FA4A2B61D0A1}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName={autopf}\FARDIN PLAYER
DefaultGroupName=FARDIN PLAYER
OutputDir=Output
OutputBaseFilename=FARDIN_PLAYER_Setup
Compression=lzma
SolidCompression=yes
WizardStyle=modern
ArchitecturesInstallIn64BitMode=x64

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\FARDIN PLAYER"; Filename: "{app}\fardin_player.exe"
Name: "{autodesktop}\FARDIN PLAYER"; Filename: "{app}\fardin_player.exe"; Tasks: desktopicon

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Additional icons:"; Flags: unchecked
