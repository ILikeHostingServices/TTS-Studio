; installer.iss
; 2026-12-25
; Version: v1.0.0
;
; PURPOSE:
; Inno Setup installer for the Windows app (built first with
; packaging/tts-studio.spec). Installs for all users under Program Files\ILHS,
; or for the current user only; adds a Start Menu shortcut, an optional
; desktop shortcut, and an uninstaller; and can install FFmpeg with winget.
; Settings, keys, and recordings are never touched by uninstalling.
;
;   iscc /DAppVersion=2.0.0 packaging\installer.iss

#define AppName "TTS Studio"
#define AppExe "TTS Studio.exe"
#ifndef AppVersion
  #error Pass the version: iscc /DAppVersion=X.Y.Z packaging\installer.iss
#endif

[Setup]
; Never change AppId: Windows uses it to recognize upgrades and to uninstall
AppId={{8F1B2C7E-5D34-4E0A-9B61-2A7C3F9D4E15}
AppName={#AppName}
AppVersion={#AppVersion}
AppPublisher=ILHS Software, LLC
AppPublisherURL=https://github.com/ILikeHostingServices/TTS-Studio
AppSupportURL=https://github.com/ILikeHostingServices/TTS-Studio/issues
DefaultDirName={autopf}\ILHS\TTS-Studio
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
PrivilegesRequired=admin
PrivilegesRequiredOverridesAllowed=dialog commandline
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
LicenseFile=..\LICENSE
SetupIconFile=..\assets\icon.ico
UninstallDisplayIcon={app}\{#AppExe}
WizardStyle=modern
Compression=lzma2
SolidCompression=yes
OutputDir=..\release
OutputBaseFilename=TTS-Studio-v{#AppVersion}-windows-x64-setup
VersionInfoVersion={#AppVersion}.0
CloseApplications=yes

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; Flags: unchecked
Name: "ffmpeg"; Description: "Install FFmpeg with winget (required to make recordings)"

[Files]
Source: "..\dist\TTS-Studio\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppExe}"; AppUserModelID: "ILHS.TTSStudio.GUI"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon

[Run]
Filename: "{cmd}"; Parameters: "/c winget install --exact --id Gyan.FFmpeg --source winget"; StatusMsg: "Installing FFmpeg..."; Tasks: ffmpeg; Flags: runasoriginaluser skipifsilent
Filename: "{app}\{#AppExe}"; Description: "Start TTS Studio"; Flags: nowait postinstall skipifsilent runasoriginaluser
