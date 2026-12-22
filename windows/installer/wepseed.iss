[Setup]
AppId={{ED35C1D1-FF8B-4E09-9C68-B5A319540D72}
AppName=WEPSEED
AppVersion={#AppVersion}
AppPublisher=WEP-56
AppPublisherURL=https://github.com/WEP-56/wepseed
DefaultDirName={localappdata}\Programs\WEPSEED
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
DisableProgramGroupPage=yes
UninstallDisplayIcon={app}\wepseed.exe
SetupIconFile=..\runner\resources\app_icon.ico
OutputDir=..\..\dist
OutputBaseFilename=wepseed-{#AppVersion}-windows-x64-setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; Flags: unchecked

[Files]
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{#RuntimeDir}\*.dll"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\WEPSEED"; Filename: "{app}\wepseed.exe"
Name: "{autodesktop}\WEPSEED"; Filename: "{app}\wepseed.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\wepseed.exe"; Description: "{cm:LaunchProgram,WEPSEED}"; Flags: nowait postinstall skipifsilent
