; Built by build.cmd. Output: build\HWiNFO_Launcher_Setup.exe
[Setup]
AppId={{5C0E5B0B-6A43-4B0C-9C0E-7D1B0F6E2A91}
AppName=HWiNFO Launcher
AppVersion=1.2
DefaultDirName={autopf}\HWiNFO Launcher
DisableDirPage=yes
DisableProgramGroupPage=yes
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
SetupIconFile=art\hwinfo_refresh.ico
UninstallDisplayIcon={app}\HWiNFOLauncher.exe
OutputDir=build
OutputBaseFilename=HWiNFO_Launcher_Setup
SolidCompression=yes
WizardStyle=modern
; The launcher holds this for as long as it runs.
AppMutex=Local\HWiNFO_Refresh_Instance_HWiNFO64.EXE

[Messages]
SetupAppRunningError=HWiNFO Launcher is running.%n%nClose HWiNFO (that ends the launcher too), then click OK.
UninstallAppRunningError=HWiNFO Launcher is running.%n%nClose HWiNFO (that ends the launcher too), then click OK.

[Tasks]
Name: desktopicon; Description: "{cm:CreateDesktopIcon}"
Name: autostart; Description: "Open HWiNFO when I sign in"; Flags: unchecked

[Files]
Source: "build\HWiNFOLauncher.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "LICENSE"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\HWiNFO Launcher"; Filename: "{app}\HWiNFOLauncher.exe"
Name: "{autodesktop}\HWiNFO Launcher"; Filename: "{app}\HWiNFOLauncher.exe"; Tasks: desktopicon

[Registry]
Root: HKLM; Subkey: "SOFTWARE\HWiNFO Launcher"; Flags: uninsdeletekey

[Run]
; A task and not a Run key, because the launcher needs administrator rights. The defaults would end it after
; three days, stop it on battery and run HWiNFO at a lower priority.
Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -Command ""$u = [Security.Principal.WindowsIdentity]::GetCurrent().Name; Register-ScheduledTask -Force -TaskName 'HWiNFO Launcher' -Action (New-ScheduledTaskAction -Execute '{app}\HWiNFOLauncher.exe') -Trigger (New-ScheduledTaskTrigger -AtLogOn -User $u) -Principal (New-ScheduledTaskPrincipal -UserId $u -LogonType Interactive -RunLevel Highest) -Settings (New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit 0 -Priority 4)"""; Flags: runhidden; Tasks: autostart
Filename: "{sys}\schtasks.exe"; Parameters: "/delete /f /tn ""HWiNFO Launcher"""; Flags: runhidden; Tasks: not autostart
Filename: "{app}\HWiNFOLauncher.exe"; Description: "{cm:LaunchProgram,HWiNFO}"; Flags: postinstall nowait skipifsilent runascurrentuser

[UninstallRun]
Filename: "{sys}\schtasks.exe"; Parameters: "/delete /f /tn ""HWiNFO Launcher"""; Flags: runhidden; RunOnceId: "RemoveTask"

[Code]
// A launcher that was shut down, not ended by closing HWiNFO, leaves its "start minimized" in HWiNFO64.INI.
procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  Path: String;
begin
  if (CurUninstallStep = usUninstall) and
     RegQueryStringValue(HKLM, 'SOFTWARE\HWiNFO Launcher', 'StartedMinimized', Path) then
    DeleteIniEntry('Settings', 'MinimalizeSensors', Path);
end;
