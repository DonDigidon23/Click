#ifndef MyAppVersion
  #define MyAppVersion "1.3.0"
#endif
#ifndef TargetRuntime
  #define TargetRuntime "win-x64"
#endif
#ifndef TargetArchitecture
  #define TargetArchitecture "x64compatible"
#endif
#ifndef PublishDir
  #define PublishDir "artifacts\win-x64\publish"
#endif
#ifndef InstallerDir
  #define InstallerDir "artifacts\installer"
#endif

[Setup]
AppId={{95C38E48-DB16-4E99-944A-7EB58F9E1230}
AppName=Click
AppVersion={#MyAppVersion}
AppPublisher=@trust_mor
AppPublisherURL=https://t.me/trust_mor
AppSupportURL=https://t.me/trust_mor
DefaultDirName={localappdata}\Programs\Click
DefaultGroupName=Click
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed={#TargetArchitecture}
ArchitecturesInstallIn64BitMode={#TargetArchitecture}
OutputDir={#InstallerDir}
OutputBaseFilename=Click-{#MyAppVersion}-{#TargetRuntime}-Setup
SetupIconFile=Assets\Click.ico
UninstallDisplayIcon={app}\Click.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
RestartApplications=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "russian"; MessagesFile: "compiler:Languages\Russian.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{#PublishDir}\Click.exe"; DestDir: "{app}"; Flags: ignoreversion

Source: "ThirdParty\*.txt"; DestDir: "{app}\licenses"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\Click"; Filename: "{app}\Click.exe"
Name: "{autodesktop}\Click"; Filename: "{app}\Click.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\Click.exe"; Description: "{cm:LaunchProgram,Click}"; Flags: nowait postinstall skipifsilent
