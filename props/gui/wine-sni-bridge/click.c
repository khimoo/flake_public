#include <windows.h>
#include <shellapi.h>
#include <stdlib.h>

void mainCRTStartup(void) {
    int count;
    LPWSTR *args = CommandLineToArgvW(GetCommandLineW(), &count);
    if (!args || count != 3) ExitProcess(2);
    ULONG xid = wcstoul(args[1], NULL, 10);
    ULONG button = wcstoul(args[2], NULL, 10);
    if (!xid || button < 1 || button > 3) ExitProcess(2);
    UINT down = button == 1 ? WM_LBUTTONDOWN : button == 2 ? WM_MBUTTONDOWN : WM_RBUTTONDOWN;

    HWND icon = NULL;
    while ((icon = FindWindowExW(NULL, icon, L"__wine_tray_icon", NULL))) {
        if ((ULONG_PTR)GetPropW(icon, L"__wine_x11_whole_window") != xid) continue;
        if (!PostMessageW(icon, down, 0, 0)) ExitProcess(1);
        ExitProcess(!PostMessageW(icon, down + 1, 0, 0));
    }
    ExitProcess(1);
}
