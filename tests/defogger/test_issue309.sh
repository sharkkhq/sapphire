#!/usr/bin/env bash
# Build the native Windows memory diff/snapshot observer and stage the native
# regression. The same directory can be copied to an x64 Windows host and run
# from test_issue309.ps1.
set -euo pipefail
cd "$(dirname "$0")/../.."
sap=${SAPPHIRE:-./sapphire}
hydro=${HYDRO:-./hydro}
defogger=${DEFOGGER:-./defogger}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
out=${1:-$tmp/windows309}
mkdir -p "$out"

bash tests/defogger/test_issue297.sh "$out"
if [ ! -f "$out/child32.exe" ]; then exit 0; fi
"$hydro" compile --reproducible tools/defogger/memory.hydro -o "$tmp/memory.asm"
"$hydro" compile --reproducible tools/defogger/memory.hydro -o "$tmp/memory.again.asm"
cmp "$tmp/memory.asm" "$tmp/memory.again.asm"
llvm-readobj --coff-imports "$out/defogger.exe" > "$tmp/imports"
for fn in CreateFileA WriteFile MapViewOfFile GetTickCount64 Sleep SetConsoleCtrlHandler; do
	grep -q "Symbol: $fn " "$tmp/imports"
done

if [ ! -x "$defogger" ]; then
	"$sap" build --opt safe --target sysv_x64 --deps "$tmp/defogger.d" tools/defogger/main.asm -o "$tmp/defogger"
	defogger="$tmp/defogger"
fi

cp tests/defogger/fixtures/memory_before.maps "$out/before.maps"
cp tests/defogger/fixtures/memory_after.maps "$out/after.maps"
cp tests/defogger/fixtures/memory_before.maps "$out/before space.maps"
cp tests/defogger/fixtures/memory_after.maps "$out/after space.maps"
printf '%s\r\n' '00000000-00001000 ---p 00000000 00:00 0 [free]' \
	'00001000-00002000 rw-p 00000000 00:00 0 [private]' \
	'00002000-00003000 ---p 00000000 00:00 0 [free]' \
	'00005000-00006000 r-xp 00000000 00:00 0 [image]' \
	'ffff0000-100000000 ---p 00000000 00:00 0 [reserved]' > "$out/crlf-before.maps"
printf '%s\r\n' '00000000-00001000 ---p 00000000 00:00 0 [free]' \
	'00001000-00002000 rw-p 00000000 00:00 0 [private]' \
	'00002000-00004000 rw-p 00000000 00:00 0 [private]' \
	'00005000-00007000 r-xp 00000000 00:00 0 [image]' \
	'ffff0000-100000000 ---p 00000000 00:00 0 [reserved]' > "$out/crlf-after.maps"
printf '1000-3000 rw-p 00000000 00:00 0\n2000-4000 rw-p 00000000 00:00 0\n' > "$out/overlap.maps"
printf '1000-2000 rw-p 00000000 00:00 0\nnot a map line\n' > "$out/malformed.maps"
"$defogger" memory diff "$out/before.maps" "$out/after.maps" --address-space 3g > "$out/expected-bounded.out"
"$defogger" memory diff "$out/before.maps" "$out/after.maps" > "$out/expected-unbounded.out"
"$defogger" memory diff "$out/before.maps" "$out/after.maps" --top 1 > "$out/expected-top.out"
"$defogger" memory diff "$out/crlf-before.maps" "$out/crlf-after.maps" --address-space 4g > "$out/expected-crlf.out"

cat > "$tmp/ctrl.c" <<'EOF'
typedef unsigned long DWORD;
typedef int BOOL;
typedef void *HANDLE;
typedef struct { HANDLE hProcess; HANDLE hThread; DWORD pid; DWORD tid; } PI;
__declspec(dllimport) char *__stdcall GetCommandLineA(void);
__declspec(dllimport) BOOL __stdcall AllocConsole(void);
__declspec(dllimport) BOOL __stdcall SetConsoleCtrlHandler(void *, BOOL);
__declspec(dllimport) BOOL __stdcall GenerateConsoleCtrlEvent(DWORD, DWORD);
__declspec(dllimport) BOOL __stdcall CreateProcessA(const char *, char *, void *, void *, BOOL, DWORD, void *, const char *, void *, void *);
__declspec(dllimport) DWORD __stdcall WaitForSingleObject(void *, DWORD);
__declspec(dllimport) BOOL __stdcall GetExitCodeProcess(void *, DWORD *);
__declspec(dllimport) BOOL __stdcall TerminateProcess(void *, DWORD);
__declspec(dllimport) BOOL __stdcall CloseHandle(void *);
__declspec(dllimport) void __stdcall Sleep(DWORD);
__declspec(dllimport) DWORD __stdcall GetFileAttributesA(const char *);
__declspec(dllimport) void __stdcall ExitProcess(DWORD);

static char command[2048];
static char args[5][512];
static unsigned char si[104];
static PI pi;

static int next_token(char **pp, char *out, int cap) {
    char *p = *pp;
    while (*p == ' ' || *p == '\t') p++;
    if (!*p) { *pp = p; return 0; }
    int quoted = 0, n = 0;
    while (*p) {
        char c = *p;
        if (c == '"') { quoted = !quoted; p++; }
        else if (!quoted && (c == ' ' || c == '\t')) break;
        else {
            if (n < cap - 1) out[n++] = c;
            p++;
        }
    }
    out[n] = 0;
    *pp = p;
    return 1;
}
static void append_str(char **pp, const char *s) {
    while (*s) *(*pp)++ = *s++;
}
static void append_arg(char **pp, const char *s) {
    *(*pp)++ = '"';
    while (*s) *(*pp)++ = *s++;
    *(*pp)++ = '"';
}
void start(void) {
    char *p = GetCommandLineA();
    for (int i = 0; i < 5; ++i) {
        if (!next_token(&p, args[i], 512)) ExitProcess(2);
    }
    char *q = command;
    append_arg(&q, args[2]);
    append_str(&q, " memory snapshot ");
    append_str(&q, args[3]);
    append_str(&q, " ");
    append_arg(&q, args[4]);
    append_str(&q, " --interval 1h --count 2");
    *q = 0;
    for (int i = 0; i < 104; ++i) si[i] = 0;
    *(DWORD *)si = 104;
    pi.hProcess = 0; pi.hThread = 0; pi.pid = 0; pi.tid = 0;
    AllocConsole();
    SetConsoleCtrlHandler(0, 1);
    if (!CreateProcessA(0, command, 0, 0, 0, 0x200, 0, 0, si, &pi)) ExitProcess(10);
    DWORD waited = 0;
    while (GetFileAttributesA(args[1]) == 0xffffffffu) {
        if (waited >= 5000) {
            TerminateProcess(pi.hProcess, 90);
            CloseHandle(pi.hThread); CloseHandle(pi.hProcess);
            ExitProcess(11);
        }
        Sleep(20);
        waited += 20;
    }
    Sleep(50);
    if (!GenerateConsoleCtrlEvent(1, pi.pid)) {
        TerminateProcess(pi.hProcess, 91);
        CloseHandle(pi.hThread); CloseHandle(pi.hProcess);
        ExitProcess(12);
    }
    if (WaitForSingleObject(pi.hProcess, 5000) != 0) {
        TerminateProcess(pi.hProcess, 92);
        CloseHandle(pi.hThread); CloseHandle(pi.hProcess);
        ExitProcess(13);
    }
    DWORD code = 0;
    GetExitCodeProcess(pi.hProcess, &code);
    CloseHandle(pi.hThread);
    CloseHandle(pi.hProcess);
    ExitProcess(code);
}
EOF
printf 'LIBRARY KERNEL32.dll\nEXPORTS\nGetCommandLineA\nAllocConsole\nSetConsoleCtrlHandler\nGenerateConsoleCtrlEvent\nCreateProcessA\nWaitForSingleObject\nGetExitCodeProcess\nTerminateProcess\nCloseHandle\nSleep\nGetFileAttributesA\nExitProcess\n' > "$tmp/k32_64.def"
llvm-dlltool -m i386:x86-64 -d "$tmp/k32_64.def" -l "$tmp/k32_64.lib"
clang --target=x86_64-pc-windows-msvc -ffreestanding -fno-stack-protector -O2 -c "$tmp/ctrl.c" -o "$tmp/ctrl.obj"
lld-link /entry:start /machine:x64 /subsystem:console /nodefaultlib \
	"/out:$out/ctrl.exe" "$tmp/ctrl.obj" "$tmp/k32_64.lib"
cp tests/defogger/test_issue309.ps1 "$out/"
echo 'PASS: Win64 memory observer contracts, imports, reproducibility and native fixture build'
