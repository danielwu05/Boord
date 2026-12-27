; The Windows installer, made by .github/workflows/windows.yml:
;   iscc /DVersion=1.0.0 windows\package\borrd.iss
; It installs for one user, so it needs no administrator. Removing borrd leaves
; the data in %APPDATA% alone.
#ifndef Version
  #error Give the version with /DVersion=
#endif

[Setup]
AppId={{8C0B8E1E-5B0B-4F0D-9D0B-6F2A3C7B51D4}
AppName=borrd
AppVersion={#Version}
AppPublisher=danielwu05
PrivilegesRequired=lowest
DefaultDirName={localappdata}\Programs\borrd
DisableDirPage=yes
DisableProgramGroupPage=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
CloseApplications=yes
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\borrd.exe
WizardStyle=modern
Compression=lzma2
SolidCompression=yes
OutputDir=..\..\out
OutputBaseFilename=borrd-{#Version}-windows-x64-setup

[Tasks]
Name: desktop; Description: "Put borrd on the desktop"; Flags: unchecked

[InstallDelete]
; Files of an older version.
Type: filesandordirs; Name: "{app}\data"

[Files]
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{userprograms}\borrd"; Filename: "{app}\borrd.exe"
Name: "{userdesktop}\borrd"; Filename: "{app}\borrd.exe"; Tasks: desktop

[Registry]
; What the setting "Open borrd when the computer starts" writes.
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: none; ValueName: "borrd"; Flags: uninsdeletevalue dontcreatekey

[Run]
Filename: "{app}\borrd.exe"; Description: "Open borrd"; Flags: nowait postinstall skipifsilent
