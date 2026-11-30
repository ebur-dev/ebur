; Inno Setup script for the Ebur installer. Built by build\build.ps1, which
; passes AppVersion, StageDir (the built programs) and OutDir.
;
; Per-user install into C:\ebur, no administrator rights needed (SRS §2.4:
; only the hosts file needs elevation). The only registry entry is the
; standard per-user uninstall entry, which Windows needs to list Ebur in
; Settings > Apps.

#ifndef AppVersion
  #define AppVersion "0.1.0-dev"
#endif
#ifndef NumVersion
  ; Numeric part only: Windows version fields cannot hold "-dev".
  #define NumVersion "0.0.0"
#endif
#ifndef StageDir
  #error StageDir must point at the built programs
#endif
#ifndef OutDir
  #define OutDir "..\dist"
#endif

[Setup]
AppId={{6B0E3C1A-0F7D-4C1B-9E2A-EB0B0E8B5A11}
AppName=Ebur
AppVersion={#AppVersion}
AppVerName=Ebur {#AppVersion}
AppPublisher=Ebur
AppPublisherURL=https://github.com/ebur-dev/ebur
LicenseFile={#StageDir}\LICENSE.txt
DefaultDirName={sd}\ebur
UsePreviousAppDir=yes
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
; Off: Inno Setup's RedirectionGuard (6.7+) passes to the programs Setup
; starts, so Ebur opened from "Start Ebur" could not follow the junctions
; `ebur link` makes ("untrusted mount point"). It guards elevated setups
; against junction tricks; this one never runs elevated.
RedirectionGuard=no
OutputDir={#OutDir}
OutputBaseFilename=ebur-setup-{#AppVersion}
SetupIconFile=ebur.ico
UninstallDisplayIcon={app}\ebur.ico
UninstallDisplayName=Ebur
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.19044
VersionInfoVersion={#NumVersion}
VersionInfoProductVersion={#NumVersion}
VersionInfoProductTextVersion={#AppVersion}
VersionInfoDescription=Ebur setup

[Tasks]
Name: "startatsignin"; Description: "Open Ebur when I sign in to Windows, so sites are ready after a restart"
Name: "desktopicon"; Description: "Create a desktop shortcut"; Flags: unchecked
; Listed only when the PC's runtime is missing or too old for PHP (see
; VCRuntimeTooOld). Downloaded from Microsoft; Windows asks for permission.
Name: "vcredist"; Description: "Update the Microsoft Visual C++ runtime, which PHP needs (downloads about 25 MB from Microsoft; Windows will ask for permission)"; Check: VCRuntimeTooOld

[Registry]
; SVC-06. The same entry as Settings > Startup and `ebur startup signin`
; (core/startup): the tray app, without its window. Uninstalling always
; removes it, however it was turned on.
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "Ebur"; ValueData: """{app}\ebur-app.exe"" --background"; Tasks: startatsignin
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: none; ValueName: "Ebur"; Flags: uninsdeletevalue

[Files]
Source: "{#StageDir}\ebur.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#StageDir}\ebur-app.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#StageDir}\ebur-helper.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#StageDir}\ebur.ico"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#StageDir}\THIRD_PARTY.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#StageDir}\LICENSE.txt"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#StageDir}\licenses\*"; DestDir: "{app}\licenses"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\Ebur"; Filename: "{app}\ebur-app.exe"; IconFilename: "{app}\ebur.ico"; Comment: "Local PHP development environment"
Name: "{autoprograms}\Ebur terminal"; Filename: "{app}\ebur.exe"; Parameters: "terminal"; IconFilename: "{app}\ebur.ico"; Comment: "Console with Ebur's PHP, Composer and MariaDB on PATH"
Name: "{autodesktop}\Ebur"; Filename: "{app}\ebur-app.exe"; IconFilename: "{app}\ebur.ico"; Tasks: desktopicon

[Run]
; Opens the window, which shows the first-run wizard on a new install.
Filename: "{app}\ebur-app.exe"; Description: "Start Ebur"; Flags: postinstall nowait skipifsilent

[UninstallRun]
; Stop every service first, then undo the two changes outside the Ebur
; folder. Each shows its own Windows prompt; declining leaves that change.
Filename: "{app}\ebur.exe"; Parameters: "quit"; Flags: runhidden waituntilterminated; RunOnceId: "StopEbur"
Filename: "{app}\ebur.exe"; Parameters: "ssl uninstall"; Flags: runhidden waituntilterminated; RunOnceId: "RemoveCA"
Filename: "{app}\ebur.exe"; Parameters: "hosts clear"; Flags: runhidden waituntilterminated; RunOnceId: "ClearHosts"

[UninstallDelete]
; Downloaded runtimes, generated configs, logs and certificates go.
; www\ (your sites) and data\ (your databases) are kept.
Type: filesandordirs; Name: "{app}\bin"
Type: filesandordirs; Name: "{app}\etc"
Type: filesandordirs; Name: "{app}\logs"
Type: filesandordirs; Name: "{app}\ssl"
Type: filesandordirs; Name: "{app}\templates"
Type: files; Name: "{app}\ebur.json"

[Code]
// PHP refuses to start with a Visual C++ runtime older than the one it was
// built with (PHP 8.5 Windows builds link 14.44). Raise this when the
// catalog's newest PHP needs more; Ebur's setup also names the version
// PHP asks for (core/provision).
const
  VCNeedMajor = 14;
  VCNeedMinor = 44;
  VCRedistURL = 'https://aka.ms/vs/17/release/vc_redist.x64.exe';

var
  DownloadPage: TDownloadWizardPage;

function VCRuntimeTooOld: Boolean;
var
  MS, LS: Cardinal;
begin
  // {sys} is the 64-bit System32 because the installer runs in 64-bit mode.
  if not GetVersionNumbers(ExpandConstant('{sys}\vcruntime140.dll'), MS, LS) then
    Result := True
  else
    Result := ((MS shr 16) < VCNeedMajor) or
      (((MS shr 16) = VCNeedMajor) and ((MS and $FFFF) < VCNeedMinor));
end;

procedure InitializeWizard;
begin
  DownloadPage := CreateDownloadPage(SetupMessage(msgWizardPreparing),
    'Downloading the Microsoft Visual C++ runtime...', nil);
end;

function NextButtonClick(CurPageID: Integer): Boolean;
begin
  Result := True;
  if (CurPageID = wpReady) and WizardIsTaskSelected('vcredist') then begin
    DownloadPage.Clear;
    // No pinned hash: Microsoft replaces this file with each runtime update.
    // It comes over HTTPS from Microsoft and is signed by Microsoft.
    DownloadPage.Add(VCRedistURL, 'vc_redist.x64.exe', '');
    DownloadPage.Show;
    try
      try
        DownloadPage.Download;
      except
        // Not fatal: Ebur installs, and its setup explains what to install.
        SuppressibleMsgBox('The Visual C++ runtime could not be downloaded (' +
          GetExceptionMessage + '). Ebur will still install; get the runtime from ' +
          VCRedistURL + ' before setting up PHP.', mbError, MB_OK, IDOK);
      end;
    finally
      DownloadPage.Hide;
    end;
  end;
end;

procedure InstallVCRuntime;
var
  Exe: String;
  Code: Integer;
begin
  Exe := ExpandConstant('{tmp}\vc_redist.x64.exe');
  if not FileExists(Exe) then
    Exit;
  WizardForm.StatusLabel.Caption := 'Installing the Microsoft Visual C++ runtime...';
  // 'runas': the runtime installs for the whole PC, so it needs permission,
  // although Ebur itself does not. 1638: a newer one is already there;
  // 3010: installed, takes full effect after a restart.
  if not ShellExec('runas', Exe, '/install /quiet /norestart', '', SW_HIDE,
      ewWaitUntilTerminated, Code) or
     ((Code <> 0) and (Code <> 1638) and (Code <> 3010)) then
    SuppressibleMsgBox('The Visual C++ runtime was not installed (code ' + IntToStr(Code) +
      '). PHP needs it: install it from ' + VCRedistURL + ', then use Try again in Ebur.',
      mbError, MB_OK, IDOK);
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssPostInstall then
    InstallVCRuntime;
end;

// Stop a running Ebur before files are replaced on an upgrade.
function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  Code: Integer;
begin
  if FileExists(ExpandConstant('{app}\ebur.exe')) then
    Exec(ExpandConstant('{app}\ebur.exe'), 'quit', '', SW_HIDE, ewWaitUntilTerminated, Code);
  Result := '';
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usPostUninstall then
    if DirExists(ExpandConstant('{app}\www')) or DirExists(ExpandConstant('{app}\data')) then
      SuppressibleMsgBox('Ebur was removed. Your sites (www) and databases (data) were kept in ' +
        ExpandConstant('{app}') + '. Delete that folder yourself if you no longer need them.',
        mbInformation, MB_OK, IDOK);
end;
