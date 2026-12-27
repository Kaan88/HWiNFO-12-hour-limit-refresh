# HWiNFO Launcher

Keeps the free version of HWiNFO sharing its sensor readings past the 12-hour limit, without AutoHotkey.

Open HWiNFO Launcher instead of HWiNFO. There is no window, tray icon or settings of its own: it opens HWiNFO, waits, and ends when you close HWiNFO.

## Why this exists

The free version of HWiNFO switches Shared Memory off after 12 hours, and other programs then stop getting its readings. Restarting HWiNFO in time avoids that, and an AutoHotkey script can do it. But some games' anti-cheat objects to AutoHotkey, whatever the script does, and asks you to close it.

HWiNFO Launcher does the same job as a small program of its own. It uses no AutoHotkey, no keyboard or mouse hooks, and puts no code into other programs. So there is no AutoHotkey left to close.

## Features

- **Restarts HWiNFO in time**, after 11 hours, and waits up to 11 hours 58 minutes while something is fullscreen or you are using HWiNFO.
- **Stays out of your way:** HWiNFO comes back hidden if it was hidden, otherwise behind the window you are using, and you get the focus back.
- **Leaves you in control:** it never forces HWiNFO to close, and if you close HWiNFO, it stays closed.
- **Joins a running HWiNFO** and turns Shared Memory on if it is off.
- **Installs HWiNFO updates** through winget, only while HWiNFO is closed anyway.
- **Works with portable copies**, without updates.
- **Can open HWiNFO when you sign in.**

## Install

Download `HWiNFO_Launcher_Setup.exe` from the [releases page](https://github.com/Kaan88/HWiNFO-12-hour-limit-refresh/releases) and run it. It is not signed, so Windows may show a warning. It offers two options:

- **Desktop shortcut**
- **Open HWiNFO when I sign in** (off by default)

If you use it, turn off HWiNFO's own auto start. To change the options later, run the setup again. Remove it like any other Windows app; HWiNFO itself stays.

## Restarts

- **When:** 11 hours after HWiNFO started, at the first moment nothing is fullscreen and you are not using HWiNFO's own window. Otherwise at 11 hours 58 minutes regardless, because readings would stop at 12 hours anyway.
- **What you notice:** readings are gone for about 8 seconds. If HWiNFO was hidden in the tray or minimized, it starts minimized. If its window was open, it opens behind the window you are using.
- **Focus:** HWiNFO still takes the focus for a moment while it loads, usually less than 0.1 seconds, and the launcher gives it back. Some fullscreen games may flicker then.
- **HWiNFO already open?** The launcher joins it and counts from when HWiNFO started. If Shared Memory is off, it restarts HWiNFO once to turn it on.
- **HWiNFO won't close?** It is never forced. After 30 seconds the launcher tells you and stops watching.
- **HWiNFO crashed, or you updated it with its own setup?** The launcher ends as if you had closed HWiNFO. Open the launcher again.
- **HWiNFO Pro** has no 12-hour limit, but is restarted all the same.

## Updates

- The launcher asks winget for a new HWiNFO version one minute after it starts, then once a day.
- An update is installed only while HWiNFO is closed anyway: at the next restart (not while something is fullscreen), or the next time you open HWiNFO through the launcher. Opening takes longer that time.
- It doesn't matter whether you installed HWiNFO with winget or with its own setup, as long as it is in `C:\Program Files\HWiNFO64`.
- If winget is missing or the update fails, the version you have opens as usual, and the launcher tries again after its next check.
- winget can be a little behind a new HWiNFO release.
- The launcher doesn't update itself.

## Portable HWiNFO

Put `HWiNFOLauncher.exe` in the same folder as `HWiNFO64.exe` and open it from there. Or open HWiNFO first and then the launcher, which joins and restarts that same copy. Portable copies are not updated, because winget can't do that.

## HWiNFO settings it changes

Each time it starts HWiNFO, it saves these in `HWiNFO64.INI`:

| Setting | Effect |
| --- | --- |
| `SensorsSM=1` | Shared Memory Support on |
| `SensorsOnly=1` | Opens only the sensors |
| `ShowWelcomeAndProgress=0` | No start window waiting for a click on Start |
| `MinimalizeSensors=1` | Starts minimized. Only for a restart while HWiNFO was hidden or minimized |

`MinimalizeSensors` is HWiNFO's own "Minimize Sensors on Startup". The launcher removes it again when you close HWiNFO, or after a shutdown, the next time it starts HWiNFO. If you had it on yourself, it stays on.

To get the start window back, set `ShowWelcomeAndProgress` to 1 and open HWiNFO directly.

## Good to know

- It needs administrator rights, because HWiNFO does.
- 64-bit Windows and `HWiNFO64.exe` only.
- It uses no keyboard or mouse hooks and doesn't read or change other programs. It only asks Windows to put your window back in front. If Windows refuses to give the focus back, it sends one empty mouse event (no movement, no click) and tries again.
- Updates run winget with administrator rights, as an administrator terminal would.

## Build and test

`build.cmd` needs the Visual Studio C++ tools and Inno Setup 6. It makes `build\HWiNFOLauncher.exe` and `build\HWiNFO_Launcher_Setup.exe`.

`build.cmd test` also makes `LauncherTest.exe`, the same program with short timers. Then run `test.ps1` as administrator with HWiNFO closed. It uses your real HWiNFO; the top of the file says what it does.
