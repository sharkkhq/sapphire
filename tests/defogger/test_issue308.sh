#!/usr/bin/env bash
# Build an owned 32-bit WOW64 fixture and the native observer for #308 maps.
set -euo pipefail
cd "$(dirname "$0")/../.."
sap=${SAPPHIRE:-./sapphire}
hydro=${HYDRO:-./hydro}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
out=${1:-$tmp/windows308}
mkdir -p "$out"
src=tools/defogger/target/windows/maps
"$hydro" compile -t win64_x64 --reproducible "$src.hydro" -o "$tmp/maps.asm"
cmp "$src.asm" "$tmp/maps.asm"
src=tools/defogger/target/windows/allocation
"$hydro" compile -t win64_x64 --reproducible "$src.hydro" -o "$tmp/allocation.asm"
cmp "$src.asm" "$tmp/allocation.asm"
src=tools/defogger/target/windows/debug
"$hydro" compile -t win64_x64 --reproducible "$src.hydro" -o "$tmp/debug.asm"
cmp "$src.asm" "$tmp/debug.asm"
bash tests/defogger/test_issue309.sh "$out"
if [ ! -f "$out/child32.exe" ]; then exit 0; fi
llvm-readobj --coff-imports "$out/defogger.exe" > "$tmp/imports"
bash tests/defogger/stage_debug_child.sh "$out"
bash tests/defogger/stage_allocation_child.sh "$out"
for fn in DebugActiveProcess DebugActiveProcessStop DebugSetProcessKillOnExit Wow64GetThreadContext Wow64SetThreadContext ContinueDebugEvent FlushInstructionCache CreateToolhelp32Snapshot Thread32First Thread32Next OpenThread NtQueryInformationProcess NtQueryInformationThread; do
	grep -q "Symbol: $fn " "$tmp/imports"
done
cat > "$tmp/fixture.c" <<'EOF'
__declspec(dllimport) void *__stdcall GetStdHandle(int);
__declspec(dllimport) int __stdcall WriteFile(void *, const void *, unsigned, unsigned *, void *);
__declspec(dllimport) int __stdcall ReadFile(void *, void *, unsigned, unsigned *, void *);
__declspec(dllimport) void __stdcall ExitProcess(unsigned);
__declspec(dllimport) void *__stdcall GetProcessHeap(void);
__declspec(dllimport) void *__stdcall HeapAlloc(void *, unsigned, unsigned);
__declspec(dllimport) void *__stdcall VirtualAlloc(void *, unsigned, unsigned, unsigned);
__declspec(dllimport) void *__stdcall CreateThread(void *, unsigned, void *, void *, unsigned, unsigned *);
__declspec(dllimport) void *__stdcall CreateEventA(void *, int, int, const char *);
__declspec(dllimport) int __stdcall SetEvent(void *);
__declspec(dllimport) unsigned __stdcall WaitForSingleObject(void *, unsigned);

static void *g_ready;
static void *g_stop;
static volatile unsigned g_worker_stack;
static volatile unsigned g_worker_teb;
static volatile unsigned g_mode;
static volatile unsigned g_addr1;
static volatile unsigned g_addr2;
static volatile unsigned g_save1;
static volatile unsigned g_save2;
static volatile unsigned g_save3;
static volatile unsigned g_save4;

static unsigned fs_teb(void) {
    unsigned v;
    __asm__ volatile("movl %%fs:0x18, %0" : "=r"(v));
    return v;
}

static unsigned fs_peb(void) {
    unsigned v;
    __asm__ volatile("movl %%fs:0x30, %0" : "=r"(v));
    return v;
}

static unsigned ld32(unsigned addr) { return *(volatile unsigned *)addr; }
static void st32(unsigned addr, unsigned val) { *(volatile unsigned *)addr = val; }
static void st16(unsigned addr, unsigned val) { *(volatile unsigned short *)addr = (unsigned short)val; }

static void put_str(char *line, unsigned *pos, const char *s) {
    while (*s) line[(*pos)++] = *s++;
}

static void put_hex(char *line, unsigned *pos, unsigned value) {
    for (int i = 0; i < 8; ++i) line[(*pos)++] = "0123456789abcdef"[(value >> (28 - i * 4)) & 15];
}

static void write_out(const char *p, unsigned n) {
    unsigned written = 0;
    if (!WriteFile(GetStdHandle(-11), p, n, &written, 0) || written != n) ExitProcess(6);
}

static void read_in(char *out) {
    unsigned got = 0;
    if (!ReadFile(GetStdHandle(-10), out, 1, &got, 0) || got != 1) ExitProcess(7);
}

static unsigned __stdcall worker(void *arg) {
    (void)arg;
    volatile unsigned char local[8];
    local[0] = 1;
    g_worker_stack = (unsigned)&local[0];
    g_worker_teb = fs_teb();
    if (!SetEvent(g_ready)) ExitProcess(9);
    WaitForSingleObject(g_stop, 0xffffffff);
    return 0;
}

static unsigned find_entry(unsigned peb, unsigned base) {
    unsigned ldr = ld32(peb + 0x0c);
    if (!ldr) return 0;
    unsigned head = ldr + 0x0c;
    unsigned cur = ld32(head);
    for (int i = 0; i < 512 && cur != head && cur != 0; ++i) {
        if (ld32(cur + 0x18) == base) return cur;
        cur = ld32(cur);
    }
    return 0;
}

static unsigned find_tail(unsigned peb, unsigned *head_out) {
    unsigned ldr = ld32(peb + 0x0c);
    if (!ldr) return 0;
    unsigned head = ldr + 0x0c;
    unsigned cur = ld32(head);
    if (cur == head || cur == 0) return 0;
    for (int i = 0; i < 512; ++i) {
        unsigned next = ld32(cur);
        if (next == head) { *head_out = head; return cur; }
        if (next == 0) return 0;
        cur = next;
    }
    return 0;
}

static void setup_mode(char mode, unsigned image_base, unsigned peb) {
    g_mode = (unsigned char)mode;
    if (mode == 's') {
        unsigned main_teb = fs_teb();
        unsigned wt = g_worker_teb;
        g_addr1 = wt;
        g_save1 = ld32(main_teb + 4);
        g_save2 = ld32(main_teb + 8);
        g_save3 = ld32(wt + 4);
        g_save4 = ld32(wt + 8);
        st32(wt + 4, g_save1);
        st32(wt + 8, g_save2);
    } else if (mode == 'd' || mode == 'u') {
        unsigned child = find_entry(peb, image_base);
        if (!child) ExitProcess(12);
        unsigned fake = (unsigned)VirtualAlloc(0, 4096, 0x3000, 0x04);
        if (!fake) ExitProcess(11);
        for (unsigned off = 0; off < 0x30; off += 4) st32(fake + off, 0);
        st32(fake + 0x18, image_base);
        st32(fake + 0x20, ld32(child + 0x20));
        st16(fake + 0x24, 2);
        st16(fake + 0x26, 2);
        if (mode == 'd') {
            st16(fake + 0x80, 0x0100);
            st32(fake + 0x28, fake + 0x80);
        } else {
            st32(fake + 0x28, 0x10);
        }
        unsigned ldr = ld32(peb + 0x0c);
        unsigned head = ldr + 0x0c;
        unsigned first = ld32(head);
        g_addr1 = head;
        g_addr2 = first;
        g_save1 = ld32(first + 4);
        st32(fake + 0, first);
        st32(fake + 4, head);
        st32(head, fake);
        st32(first + 4, fake);
    } else if (mode == 'm' || mode == 'n') {
        unsigned child = find_entry(peb, image_base);
        if (!child) ExitProcess(12);
        g_addr1 = child;
        g_save1 = ld32(child + 0x24);
        g_save2 = ld32(child + 0x28);
        if (mode == 'm') {
            st16(child + 0x26, 0);
        } else {
            st16(child + 0x24, 2);
            st16(child + 0x26, 0x20);
            st32(child + 0x28, 0xfffffff0);
        }
    } else if (mode == 'c' || mode == 'i') {
        unsigned head = 0;
        unsigned tail = find_tail(peb, &head);
        if (!tail) ExitProcess(13);
        g_addr1 = tail;
        g_save1 = ld32(tail);
        if (mode == 'c') {
            st32(tail, ld32(head));
        } else {
            st32(tail, 0xffffffd4);
        }
    } else if (mode == 'h' || mode == 'H') {
        g_addr1 = peb;
        g_save1 = ld32(peb + 0x18);
        g_save2 = ld32(peb + 0x88);
        g_save3 = ld32(peb + 0x8c);
        g_save4 = ld32(peb + 0x90);
        st32(peb + 0x18, 0);
        if (mode == 'h') {
            st32(peb + 0x88, 0xffffffff);
            st32(peb + 0x8c, 0xffffffff);
            st32(peb + 0x90, 0xffffff00);
        } else {
            st32(peb + 0x88, 0x1000000);
            st32(peb + 0x8c, 0x1000000);
            st32(peb + 0x90, 0x00010000);
        }
    } else {
        ExitProcess(14);
    }
}

static void restore_mode(void) {
    unsigned mode = g_mode;
    if (mode == 's') {
        st32(g_addr1 + 4, g_save3);
        st32(g_addr1 + 8, g_save4);
    } else if (mode == 'd' || mode == 'u') {
        st32(g_addr1, g_addr2);
        st32(g_addr2 + 4, g_save1);
    } else if (mode == 'm' || mode == 'n') {
        st32(g_addr1 + 0x24, g_save1);
        st32(g_addr1 + 0x28, g_save2);
    } else if (mode == 'c' || mode == 'i') {
        st32(g_addr1, g_save1);
    } else if (mode == 'h' || mode == 'H') {
        unsigned peb = g_addr1;
        st32(peb + 0x18, g_save1);
        st32(peb + 0x88, g_save2);
        st32(peb + 0x8c, g_save3);
        st32(peb + 0x90, g_save4);
    }
}

void start(void) {
    volatile unsigned char main_local[8];
    main_local[0] = 1;
    void *heap = HeapAlloc(GetProcessHeap(), 8, 64);
    if (!heap) ExitProcess(2);
    volatile unsigned char *hp = (volatile unsigned char *)heap;
    hp[0] = 1;
    void *priv = VirtualAlloc(0, 4096, 0x1000 | 0x2000, 0x04);
    if (!priv) ExitProcess(3);
    volatile unsigned char *pp = (volatile unsigned char *)priv;
    pp[0] = 1;
    g_ready = CreateEventA(0, 0, 0, 0);
    g_stop = CreateEventA(0, 0, 0, 0);
    if (!g_ready || !g_stop) ExitProcess(4);
    void *thread = CreateThread(0, 0, worker, 0, 0, 0);
    if (!thread || WaitForSingleObject(g_ready, 5000) != 0) ExitProcess(5);
    unsigned peb = fs_peb();
    unsigned image = ld32(peb + 0x08);
    char line[192];
    unsigned pos = 0;
    put_str(line, &pos, "image=0x"); put_hex(line, &pos, image);
    put_str(line, &pos, " heap=0x"); put_hex(line, &pos, (unsigned)heap);
    put_str(line, &pos, " stack=0x"); put_hex(line, &pos, (unsigned)&main_local[0]);
    put_str(line, &pos, " worker=0x"); put_hex(line, &pos, g_worker_stack);
    put_str(line, &pos, " private=0x"); put_hex(line, &pos, (unsigned)priv);
    line[pos++] = '\n';
    write_out(line, pos);
    char cmd = 0;
    read_in(&cmd);
    if (cmd == 'x') ExitProcess(0);
    setup_mode(cmd, image, peb);
    write_out("ready\n", 6);
    char token = 0;
    read_in(&token);
    restore_mode();
    if (hp[0] != 1 || pp[0] != 1 || main_local[0] != 1) ExitProcess(8);
    ExitProcess(0);
}
EOF
printf 'LIBRARY KERNEL32.dll\nEXPORTS\nGetStdHandle@4\nWriteFile@20\nReadFile@20\nExitProcess@4\nGetProcessHeap@0\nHeapAlloc@12\nVirtualAlloc@16\nCreateThread@24\nCreateEventA@16\nSetEvent@4\nWaitForSingleObject@8\n' > "$tmp/k32.def"
llvm-dlltool -k -m i386 -d "$tmp/k32.def" -l "$tmp/k32.lib"
clang --target=i686-pc-windows-msvc -ffreestanding -O2 -c "$tmp/fixture.c" -o "$tmp/child.obj"
lld-link /entry:start /machine:x86 /largeaddressaware /subsystem:console /nodefaultlib \
	"/out:$out/maps32.exe" "$tmp/child.obj" "$tmp/k32.lib"
cp tests/defogger/test_issue308.ps1 "$out/"
echo 'PASS: Win64 maps contracts, read-only imports, reproducibility and owned WOW64 maps fixture build'
