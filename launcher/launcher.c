/* HWiNFO Launcher
   Opens HWiNFO, or joins the copy already running. Restarts it before the free
   version's 12-hour Shared Memory limit, and installs HWiNFO updates (through
   winget) while it is closed anyway. Ends when HWiNFO is closed. */
#define UNICODE
#define _UNICODE
#include <windows.h>
#include <shellapi.h>
#include <shlobj.h>
#include <tlhelp32.h>
#include <appmodel.h>
#include <stdio.h>
#include <wchar.h>

#ifndef REFRESH_SECONDS                             /* test builds use shorter times */
#define EARLY_SECONDS (11 * 3600)                   /* from here on, unless something is fullscreen */
#define REFRESH_SECONDS (11 * 3600 + 58 * 60)       /* from here on, always */
#define CHECK_SECONDS 60                            /* first look for updates, then daily */
#endif

#define SETTINGS_KEY L"SOFTWARE\\HWiNFO Launcher"
#define PACKAGE L" --id REALiX.HWiNFO --exact --source winget --accept-source-agreements --disable-interactivity"

static wchar_t programs[MAX_PATH], standard[MAX_PATH + 32], dir[MAX_PATH + 32], exe[MAX_PATH + 64], ini[MAX_PATH + 64];

static HANDLE lock; /* held while running, so there is only one launcher */

static int tell(const wchar_t *text)
{
    ReleaseMutex(lock);
    CloseHandle(lock); /* the launcher can be opened again while this is showing */
    MessageBoxW(NULL, text, L"HWiNFO Launcher", MB_ICONWARNING);
    return 1;
}

static int fail(const wchar_t *what)
{
    wchar_t text[256];
    swprintf(text, ARRAYSIZE(text), L"%s\n\nWindows error %lu.", what, GetLastError());
    return tell(text);
}

static void use_folder(const wchar_t *folder)
{
    wcscpy_s(dir, ARRAYSIZE(dir), folder);
    swprintf(exe, ARRAYSIZE(exe), L"%s\\HWiNFO64.EXE", dir);
    swprintf(ini, ARRAYSIZE(ini), L"%s\\HWiNFO64.INI", dir);
}

/* A portable copy beside the launcher comes first, then the normal installation. */
static BOOL choose_folder(void)
{
    wchar_t own[MAX_PATH];
    if (FAILED(SHGetFolderPathW(NULL, CSIDL_PROGRAM_FILES, NULL, 0, programs))) return FALSE;
    swprintf(standard, ARRAYSIZE(standard), L"%s\\HWiNFO64", programs);
    GetModuleFileNameW(NULL, own, ARRAYSIZE(own));
    *wcsrchr(own, L'\\') = 0;
    use_folder(own);
    if (GetFileAttributesW(exe) == INVALID_FILE_ATTRIBUTES) use_folder(standard);
    return TRUE;
}

/* HWiNFO always runs as administrator. Anything else with its name is not to be restarted as one. */
static BOOL elevated(HANDLE p)
{
    HANDLE token;
    TOKEN_ELEVATION e = {0};
    DWORD size;
    if (!OpenProcessToken(p, TOKEN_QUERY, &token)) return FALSE;
    GetTokenInformation(token, TokenElevation, &e, sizeof e, &size);
    CloseHandle(token);
    return e.TokenIsElevated != 0;
}

static HANDLE find(void)
{
    HANDLE p = NULL, snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    PROCESSENTRY32W e = {sizeof e};
    DWORD mine = 0, its = 0;
    ProcessIdToSessionId(GetCurrentProcessId(), &mine);
    for (BOOL more = Process32FirstW(snap, &e); more && !p; more = Process32NextW(snap, &e)) {
        if (_wcsicmp(e.szExeFile, L"HWiNFO64.EXE")) continue;
        if (!ProcessIdToSessionId(e.th32ProcessID, &its) || its != mine) continue;
        p = OpenProcess(SYNCHRONIZE | PROCESS_QUERY_LIMITED_INFORMATION, FALSE, e.th32ProcessID);
        if (p && (WaitForSingleObject(p, 0) != WAIT_TIMEOUT || !elevated(p))) { /* already gone, or not HWiNFO */
            CloseHandle(p);
            p = NULL;
        }
    }
    CloseHandle(snap);
    return p;
}

static BOOL hidden; /* HWiNFO's window was hidden when it was restarted, so it should start that way */

/* Undoes start_minimized. The note is in the registry, so it also works after a shutdown. */
static void restore_minimize(void)
{
    wchar_t path[MAX_PATH + 64];
    DWORD size = sizeof path;
    if (RegGetValueW(HKEY_LOCAL_MACHINE, SETTINGS_KEY, L"StartedMinimized", RRF_RT_REG_SZ, NULL, path, &size)) return;
    if (WritePrivateProfileStringW(L"Settings", L"MinimalizeSensors", NULL, path) ||
        GetFileAttributesW(path) == INVALID_FILE_ATTRIBUTES) /* otherwise tried again next time */
        RegDeleteKeyValueW(HKEY_LOCAL_MACHINE, SETTINGS_KEY, L"StartedMinimized");
}

/* Turns on HWiNFO's own "Minimize Sensors on Startup" for one start, unless you use it anyway. */
static void start_minimized(void)
{
    if (GetPrivateProfileIntW(L"Settings", L"MinimalizeSensors", 0, ini)) return;
    if (!RegSetKeyValueW(HKEY_LOCAL_MACHINE, SETTINGS_KEY, L"StartedMinimized", REG_SZ, ini,
                         (DWORD)((wcslen(ini) + 1) * sizeof *ini)))
        WritePrivateProfileStringW(L"Settings", L"MinimalizeSensors", L"1", ini);
}

/* Only called while HWiNFO is closed, because it saves its own settings on exit. */
static BOOL save_settings(void)
{
    restore_minimize();
    if (hidden) start_minimized();
    return WritePrivateProfileStringW(L"Settings", L"SensorsSM", L"1", ini) &&
           WritePrivateProfileStringW(L"Settings", L"SensorsOnly", L"1", ini) &&
           WritePrivateProfileStringW(L"Settings", L"ShowWelcomeAndProgress", L"0", ini);
}

static HANDLE start(int show)
{
    SHELLEXECUTEINFOW s = {sizeof s};
    s.fMask = SEE_MASK_NOCLOSEPROCESS | SEE_MASK_NOASYNC | SEE_MASK_FLAG_NO_UI;
    s.lpVerb = L"runas";
    s.lpFile = exe;
    s.lpDirectory = dir;
    s.nShow = show;
    return ShellExecuteExW(&s) ? s.hProcess : NULL;
}

/* The real winget.exe, in a folder only administrators can change. The shortcut to it in your profile
   could be replaced by any program, so it is not run with administrator rights. */
static BOOL find_winget(wchar_t *path) /* room for MAX_PATH + 32 */
{
    wchar_t apps[MAX_PATH + 32], names[1024], *name[8];
    UINT32 count = ARRAYSIZE(name), length = ARRAYSIZE(names), size = MAX_PATH;
    swprintf(apps, ARRAYSIZE(apps), L"%s\\WindowsApps\\", programs);
    if (GetPackagesByPackageFamily(L"Microsoft.DesktopAppInstaller_8wekyb3d8bbwe", &count, name, &length, names) || !count ||
        GetPackagePathByFullName(name[0], &size, path) || _wcsnicmp(path, apps, wcslen(apps)))
        return FALSE;
    return !wcscat_s(path, MAX_PATH + 32, L"\\winget.exe");
}

/* Runs winget without a window and returns its exit code. With look_only, 0 means it named the package. */
static DWORD winget(const wchar_t *arguments, BOOL look_only, DWORD timeout)
{
    wchar_t system[MAX_PATH], cmd[MAX_PATH + 16], tool[MAX_PATH + 32], filter[MAX_PATH + 32] = L"", line[1024];
    STARTUPINFOW si = {sizeof si};
    PROCESS_INFORMATION pi;
    DWORD code = 1;
    GetSystemDirectoryW(system, ARRAYSIZE(system));
    swprintf(cmd, ARRAYSIZE(cmd), L"%s\\cmd.exe", system);
    if (look_only) swprintf(filter, ARRAYSIZE(filter), L" | \"%s\\find.exe\" \"REALiX\"", system);
    if (!find_winget(tool) ||
        swprintf(line, ARRAYSIZE(line), L"cmd.exe /d /s /c \"\"%s\" %s" PACKAGE L"%s\"", tool, arguments, filter) < 0 ||
        !CreateProcessW(cmd, line, NULL, NULL, FALSE, CREATE_NO_WINDOW, NULL, system, &si, &pi)) return code;
    WaitForSingleObject(pi.hProcess, timeout);
    GetExitCodeProcess(pi.hProcess, &code);
    CloseHandle(pi.hThread);
    CloseHandle(pi.hProcess);
    return code;
}

static BOOL update_ready(void)
{
    DWORD ready = 0, size = sizeof ready;
    RegGetValueW(HKEY_LOCAL_MACHINE, SETTINGS_KEY, L"UpdateReady", RRF_RT_REG_DWORD, NULL, &ready, &size);
    return ready == 1;
}

static void set_update_ready(DWORD ready)
{
    RegSetKeyValueW(HKEY_LOCAL_MACHINE, SETTINGS_KEY, L"UpdateReady", REG_DWORD, &ready, sizeof ready);
}

/* winget exits with 0 whether or not there is an update, but names the package only if there is. */
static DWORD WINAPI look_for_updates(void *unused)
{
    (void)unused;
    Sleep(CHECK_SECONDS * 1000);
    for (;;) {
        if (winget(L"list --upgrade-available", TRUE, INFINITE) == 0) set_update_ready(1);
        Sleep(24 * 3600 * 1000);
    }
}

/* A failed update is tried again after the next daily check. */
static void install_update(BOOL show_progress)
{
    set_update_ready(0);
    winget(show_progress ? L"upgrade --accept-package-agreements" : L"upgrade --silent --accept-package-agreements",
           FALSE, 10 * 60 * 1000);
}

static BOOL fullscreen(void)
{
    QUERY_USER_NOTIFICATION_STATE s;
    return SUCCEEDED(SHQueryUserNotificationState(&s)) &&
           (s == QUNS_BUSY || s == QUNS_RUNNING_D3D_FULL_SCREEN || s == QUNS_PRESENTATION_MODE || s == QUNS_APP);
}

/* HWiNFO's age in seconds, counted from when it itself started, so joining late or sleeping doesn't matter. */
static LONGLONG age(HANDLE p)
{
    FILETIME born, x, y, z, now;
    if (!GetProcessTimes(p, &born, &x, &y, &z)) return 0;
    GetSystemTimeAsFileTime(&now);
    LONGLONG a = (LONGLONG)born.dwHighDateTime << 32 | born.dwLowDateTime;
    LONGLONG b = (LONGLONG)now.dwHighDateTime << 32 | now.dwLowDateTime;
    return b > a ? (b - a) / 10000000 : 0;
}

/* Early only while nothing is fullscreen and HWiNFO is not the window you are using. The time watched
   counts on top of the age HWiNFO had when the launcher began, in case the clock is set back. */
static BOOL due(HANDLE p, LONGLONG joined, ULONGLONG watched)
{
    LONGLONG seconds = age(p), counted = joined + (LONGLONG)((GetTickCount64() - watched) / 1000);
    DWORD front = 0;
    if (seconds < counted) seconds = counted;
    GetWindowThreadProcessId(GetForegroundWindow(), &front);
    return seconds >= REFRESH_SECONDS || (seconds >= EARLY_SECONDS && front != GetProcessId(p) && !fullscreen());
}

static BOOL CALLBACK ask_to_close(HWND w, LPARAM pid)
{
    DWORD owner = 0;
    GetWindowThreadProcessId(w, &owner);
    if (owner == (DWORD)pid) PostMessageW(w, WM_CLOSE, 0, 0);
    return TRUE;
}

static HWND before;         /* the window you are using, other than HWiNFO */
static HWND given_back;     /* the window the launcher last gave the focus back to */
static BOOL from_shell;     /* you were last on the taskbar, tray or desktop */
static BOOL leave = TRUE;   /* HWiNFO's windows are yours to arrange */
static ULONGLONG opened_at; /* when the restarted HWiNFO showed its window, or took the focus if it starts hidden */

/* The taskbar, tray, Alt+Tab and desktop, but not folder windows. Explorer's small dialogs count too. */
static BOOL is_shell(HWND w)
{
    DWORD owner = 0, shell = 0;
    wchar_t name[32] = L"";
    GetWindowThreadProcessId(w, &owner);
    GetWindowThreadProcessId(GetShellWindow(), &shell);
    GetClassNameW(w, name, ARRAYSIZE(name));
    return owner == shell && wcscmp(name, L"CabinetWClass");
}

/* HWiNFO's own windows have a minimize button; its tooltips and helper windows don't. */
static BOOL is_open(HWND w, DWORD pid)
{
    DWORD owner = 0;
    GetWindowThreadProcessId(w, &owner);
    return owner == pid && IsWindowVisible(w) && !IsIconic(w) && (GetWindowLongW(w, GWL_STYLE) & WS_MINIMIZEBOX);
}

struct search { DWORD pid; HWND found; };

static BOOL CALLBACK look_for_open(HWND w, LPARAM p)
{
    struct search *s = (struct search *)p;
    if (is_open(w, s->pid)) s->found = w;
    return !s->found;
}

static HWND open_window(DWORD pid)
{
    struct search s = {pid, NULL};
    EnumWindows(look_for_open, (LPARAM)&s);
    return s.found;
}

static void remember_windows(DWORD pid)
{
    DWORD owner = 0;
    before = GetForegroundWindow();
    GetWindowThreadProcessId(before, &owner);
    hidden = !open_window(pid);
    leave = owner == pid; /* you were using HWiNFO itself */
    from_shell = is_shell(before);
    if (leave || from_shell) before = NULL;
    opened_at = 0;
    given_back = NULL;
}

/* Gets the windows from front to back, so it stops at yours. */
static BOOL CALLBACK move_behind(HWND w, LPARAM pid)
{
    if (w == before) return FALSE;
    if (is_open(w, (DWORD)pid) && !(GetWindowLongW(w, GWL_EXSTYLE) & WS_EX_TOPMOST))
        SetWindowPos(w, before, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_ASYNCWINDOWPOS);
    return TRUE;
}

/* Windows often refuses this to a program in the background, hence the two workarounds. */
static void switch_back(DWORD thread)
{
    INPUT nothing = {.type = INPUT_MOUSE}; /* no movement, no click */
    AttachThreadInput(GetCurrentThreadId(), thread, TRUE);
    SetForegroundWindow(before);
    AttachThreadInput(GetCurrentThreadId(), thread, FALSE);
    if (GetForegroundWindow() == before) return;
    SendInput(1, &nothing, sizeof nothing);
    SetForegroundWindow(before);
}

/* Called often while the restarted HWiNFO loads, as it takes the focus once or twice. Stops three
   seconds after its window shows (if it starts hidden, ten seconds after it first takes the focus),
   or as soon as you open HWiNFO from the tray or taskbar. */
static void keep_your_window_in_front(DWORD pid)
{
    HWND front = GetForegroundWindow(), open = open_window(pid);
    DWORD owner = 0, thread = GetWindowThreadProcessId(front, &owner);
    if (front && owner != pid) {
        from_shell = is_shell(front);
        if (!from_shell) before = front;
    }
    if (!opened_at && (open || (hidden && owner == pid))) opened_at = GetTickCount64();
    if ((owner == pid && from_shell) || (opened_at && GetTickCount64() > opened_at + (open ? 3000 : 10000))) {
        leave = TRUE;
        return;
    }
    if (open && hidden && !from_shell) { /* in case it did not start minimized */
        PostMessageW(open, WM_SYSCOMMAND, SC_MINIMIZE, 0);
        hidden = FALSE;
    }
    if (!before || !IsWindow(before)) return;
    if (owner == pid) {
        switch_back(thread);
        given_back = before;
    }
    if (front != before) return;
    EnumWindows(move_behind, pid);
    if (before == given_back && IsIconic(before)) ShowWindowAsync(before, SW_RESTORE); /* some games minimize when they lose the focus */
}

int WINAPI wWinMain(HINSTANCE inst, HINSTANCE prev, PWSTR args, int show)
{
    (void)inst; (void)prev; (void)args; (void)show;
    lock = CreateMutexW(NULL, FALSE, L"Local\\HWiNFO_Refresh_Instance_HWiNFO64.EXE");
    if (WaitForSingleObject(lock, 1500) == WAIT_TIMEOUT) return 0; /* already watching */
    if (!choose_folder()) return tell(L"Program Files not found.");

    for (BOOL first = TRUE;; first = FALSE) {
        HANDLE p = find();
        if (!p && !_wcsicmp(dir, standard) && update_ready() && (first || !fullscreen())) {
            save_settings();
            install_update(first);
            for (int i = 0; i < 10 && !(p = find()); i++) Sleep(500); /* its installer opens HWiNFO itself */
        }
        if (p) { /* stay with this copy, wherever it is */
            wchar_t path[MAX_PATH];
            DWORD length = ARRAYSIZE(path);
            if (!QueryFullProcessImageNameW(p, 0, path, &length)) return fail(L"Could not tell which HWiNFO is running.");
            *wcsrchr(path, L'\\') = 0;
            use_folder(path);
        }
        BOOL restart = p && GetPrivateProfileIntW(L"Settings", L"SensorsSM", 0, ini) != 1;
        if (!p) {
            if (GetFileAttributesW(exe) == INVALID_FILE_ATTRIBUTES)
                return tell(L"HWiNFO64.exe was not found in Program Files\\HWiNFO64 or beside the launcher.\n\n"
                            L"Install HWiNFO, or open your portable HWiNFO first and then the launcher.");
            if (!save_settings() && GetPrivateProfileIntW(L"Settings", L"SensorsSM", 0, ini) != 1)
                return fail(L"Could not save HWiNFO's settings.");
            if (!(p = start(first ? SW_SHOWNORMAL : SW_SHOWNOACTIVATE))) return fail(L"Could not start HWiNFO.");
        }
        if (first && !_wcsicmp(dir, standard)) CreateThread(NULL, 0, look_for_updates, NULL, 0, NULL);

        DWORD pid = GetProcessId(p);
        LONGLONG joined = age(p);
        ULONGLONG watched = GetTickCount64(), settled = watched + 60000;
        while (!restart && !due(p, joined, watched)) {
            BOOL settling = !leave && GetTickCount64() < settled;
            if (WaitForSingleObject(p, settling ? 100 : 5000) != WAIT_TIMEOUT) { /* you closed HWiNFO */
                restore_minimize();
                return 0;
            }
            if (settling) keep_your_window_in_front(pid);
        }

        if (!restart) remember_windows(pid); /* otherwise you just opened it, so let it come to the front */
        EnumWindows(ask_to_close, pid);
        if (WaitForSingleObject(p, 30000) != WAIT_OBJECT_0)
            return tell(L"HWiNFO did not close within 30 seconds. It was not forced and is no longer watched.\n\n"
                        L"If it closes later, open HWiNFO Launcher again.");
        CloseHandle(p);
    }
}
