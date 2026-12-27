@echo off
rem Builds build\HWiNFOLauncher.exe and its installer, build\HWiNFO_Launcher_Setup.exe.
rem "build.cmd test" also builds LauncherTest.exe, the same program with short timers.
setlocal
cd /d "%~dp0"
if not defined VSCMD_VER for /f "usebackq delims=" %%i in (`"%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`) do call "%%i\VC\Auxiliary\Build\vcvars64.bat" >nul
if not exist build mkdir build
rc /nologo /fo build\launcher.res launcher.rc || exit /b 1
set FLAGS=/nologo /std:c11 /W4 /WX /O2 /MT launcher.c build\launcher.res /Fobuild\
set LINKING=/link /subsystem:windows /manifest:embed /manifestuac:"level='requireAdministrator' uiAccess='false'" shell32.lib user32.lib advapi32.lib
cl %FLAGS% /Fe:build\HWiNFOLauncher.exe %LINKING% || exit /b 1
if /i "%~1"=="test" (cl %FLAGS% /DEARLY_SECONDS=40 /DREFRESH_SECONDS=75 /DCHECK_SECONDS=3 /Fe:build\LauncherTest.exe %LINKING% || exit /b 1)
"%ProgramFiles(x86)%\Inno Setup 6\ISCC.exe" /Q installer.iss || exit /b 1
