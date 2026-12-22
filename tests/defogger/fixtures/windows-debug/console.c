// Give only the test debugger a console. Keep the PowerShell harness pipes,
// and close that console on request while the WOW64 fixture is stopped.
typedef unsigned long DWORD;
typedef void *HANDLE;
typedef struct { HANDLE process, thread; DWORD pid, tid; } Process;
typedef struct {
    DWORD size;
    char *reserved, *desktop, *title;
    DWORD x, y, width, height, cols, rows, attr, flags;
    unsigned short show, bytes;
    void *extra;
    HANDLE input, output, error;
} Startup;
__declspec(dllimport) HANDLE GetStdHandle(DWORD);
__declspec(dllimport) char *GetCommandLineA(void);
__declspec(dllimport) HANDLE OpenEventA(DWORD, int, const char *);
__declspec(dllimport) int CreateProcessA(const char *, char *, void *, void *, int, DWORD, void *, const char *, Startup *, Process *);
__declspec(dllimport) DWORD WaitForMultipleObjects(DWORD, const HANDLE *, int, DWORD);
__declspec(dllimport) DWORD WaitForSingleObject(HANDLE, DWORD);
__declspec(dllimport) int GetExitCodeProcess(HANDLE, DWORD *);
__declspec(dllimport) int AttachConsole(DWORD);
__declspec(dllimport) int FreeConsole(void);
__declspec(dllimport) HANDLE GetConsoleWindow(void);
__declspec(dllimport) int PostMessageW(HANDLE, DWORD, unsigned long long, long long);
__declspec(dllimport) __declspec(noreturn) void ExitProcess(DWORD);

void start(void) {
    char *cmd = GetCommandLineA();
    char *pid = cmd;
    while (*pid) ++pid;
    char *end = pid;
    while (pid > cmd && pid[-1] >= '0' && pid[-1] <= '9') --pid;
    if (pid == end || end - pid > 10) ExitProcess(10);
    static char args[64] = "defogger.exe attach --debug ";
    static char event[64] = "Local\\SapphireConsoleClose-";
    char *a = args, *e = event;
    while (*a) ++a;
    while (*e) ++e;
    while (*pid) *a++ = *e++ = *pid++;
    HANDLE trigger = OpenEventA(0x100000, 0, event);
    if (!trigger) ExitProcess(11);
    static Startup si;
    si.size = sizeof(si);
    si.flags = 0x101; // USESTDHANDLES | USESHOWWINDOW (hidden)
    si.input = GetStdHandle(-10);
    si.output = GetStdHandle(-11);
    si.error = GetStdHandle(-12);
    Process child;
    if (!CreateProcessA(".\\defogger.exe", args, 0, 0, 1, 0x10, 0, 0, &si, &child)) ExitProcess(12);
    HANDLE handles[] = { child.process, trigger };
    if (WaitForMultipleObjects(2, handles, 0, 30000) != 1) ExitProcess(13);
    FreeConsole();
    if (!AttachConsole(child.pid)) ExitProcess(14);
    HANDLE window = GetConsoleWindow();
    if (!window || !FreeConsole()) ExitProcess(15);
    if (!PostMessageW(window, 0x10, 0, 0)) ExitProcess(16); // WM_CLOSE
    if (WaitForSingleObject(child.process, 7000) != 0) ExitProcess(17);
    DWORD code;
    if (!GetExitCodeProcess(child.process, &code)) ExitProcess(18);
    ExitProcess(code == 0xc000013a ? 0 : code);
}
