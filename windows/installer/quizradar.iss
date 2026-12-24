; QuizRadar Windows x64 Inno Setup 6 Installer Script
; Built automatically in GitHub Actions via:
;   ISCC.exe /DMyAppVersion=7.2.1 /DBuildDir=..\..\build\windows\x64\runner\Release /DOutDir=..\..\dist windows\installer\quizradar.iss

#ifndef MyAppVersion
  #define MyAppVersion "7.2.1"
#endif

#ifndef BuildDir
  #define BuildDir "..\..\build\windows\x64\runner\Release"
#endif

#ifndef OutDir
  #define OutDir "..\..\dist"
#endif

#define MyAppName "QuizRadar"
#define MyAppPublisher "TheDragonSoft"
#define MyAppURL "https://github.com/TheDragonSoft/QuizRadar"
#define MyAppExeName "quizradar.exe"

[Setup]
; Stable GUID so upgrades replace prior versions cleanly without duplicate entries
AppId={{8E3C6B4A-7F19-4C2B-9E83-6A2F5B419D0E}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}/issues
AppUpdatesURL={#MyAppURL}/releases
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
DisableWelcomePage=no
DisableProgramGroupPage=yes
; Per-user install by default (no UAC admin prompt required); user can still choose All Users
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir={#OutDir}
OutputBaseFilename=QuizRadar-windows-x64-setup
SetupIconFile=..\runner\resources\app_icon.ico
WizardImageFile=wizard_banner.bmp
WizardSmallImageFile=wizard_small.bmp
WizardImageStretch=yes
UninstallDisplayIcon={app}\{#MyAppExeName}
UninstallDisplayName={#MyAppName}
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
CloseApplications=force
CloseApplicationsFilter=*.exe
RestartApplications=yes
VersionInfoVersion={#MyAppVersion}
VersionInfoCompany={#MyAppPublisher}
VersionInfoDescription={#MyAppName} Installer
VersionInfoProductName={#MyAppName}
VersionInfoProductVersion={#MyAppVersion}

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Messages]
BeveledLabel=QuizRadar - Celestial Observatory
WelcomeLabel1=Welcome to [name]
WelcomeLabel2=This installs [name/ver] on your PC, reconciling Moodle deadlines, professor emails, ICS feeds, and offline timetable scans into one local SQLite database with zero cloud accounts.%n%nUpgrading? Any running tray instance is closed automatically and your local schedule, courses, and grades stay untouched.
FinishedHeadingLabel=[name] is ready
FinishedLabel=Setup has finished installing [name] on your computer. Launch it now to open your Academic Radar.
FinishedLabelNoIcons=Setup has finished installing [name] on your computer. Launch it now to open your Academic Radar.

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"
Name: "autostart"; Description: "Launch {#MyAppName} automatically when Windows starts"; GroupDescription: "Startup:"; Flags: unchecked

[Files]
Source: "{#BuildDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; IconFilename: "{app}\{#MyAppExeName}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; IconFilename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "{#MyAppName}"; ValueData: """{app}\{#MyAppExeName}"""; Flags: uninsdeletevalue; Tasks: autostart

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent

[Code]
function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  ResultCode: Integer;
begin
  { Ensure any tray-minimized instance exits cleanly before overwriting DLLs/binaries }
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /IM quizradar.exe', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  Result := '';
end;
