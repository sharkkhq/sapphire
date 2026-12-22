// Owned PE32 process. No CRT or formatted I/O in the measured allocation window.
__declspec(dllimport) void *__stdcall GetStdHandle(int);
__declspec(dllimport) int __stdcall ReadFile(void *, void *, unsigned, unsigned *, void *);
__declspec(dllimport) int __stdcall WriteFile(void *, const void *, unsigned, unsigned *, void *);
__declspec(dllimport) __declspec(noreturn) void __stdcall ExitProcess(unsigned);
__declspec(dllimport) unsigned __stdcall GetCurrentThreadId(void);
__declspec(dllimport) void *__stdcall HeapCreate(unsigned, unsigned, unsigned);
__declspec(dllimport) void *__stdcall CreateEventA(void *, int, int, const char *);
__declspec(dllimport) int __stdcall SetEvent(void *);
__declspec(dllimport) unsigned __stdcall WaitForSingleObject(void *, unsigned);
__declspec(dllimport) void *__stdcall CreateThread(void *, unsigned, unsigned (__stdcall *)(void *), void *, unsigned, unsigned *);
__declspec(dllimport) int __stdcall NtAllocateVirtualMemory(void *, void **, unsigned, unsigned *, unsigned, unsigned);
__declspec(dllimport) int __stdcall NtFreeVirtualMemory(void *, void **, unsigned *, unsigned);
__declspec(dllimport) void *__stdcall RtlAllocateHeap(void *, unsigned, unsigned);
__declspec(dllimport) void *__stdcall RtlReAllocateHeap(void *, unsigned, void *, unsigned);
__declspec(dllimport) unsigned char __stdcall RtlFreeHeap(void *, unsigned, void *);

extern char __ImageBase;
static unsigned via;

// Two workers share the same allocation and return instructions. Synchronize
// only at phase boundaries so simultaneous outstanding calls are possible.
typedef struct { void *go, *done, *heap, *items[256]; } Worker;
static Worker workers[2];
static unsigned __stdcall worker(void *arg) {
    Worker *w = arg;
    for (;;) {
        if (WaitForSingleObject(w->go, ~0u)) ExitProcess(15);
        for (unsigned i = 0; i < 256; ++i) {
            w->items[i] = RtlAllocateHeap(w->heap, 0, 1024);
            if (!w->items[i]) ExitProcess(16);
        }
        if (!SetEvent(w->done) || WaitForSingleObject(w->go, ~0u)) ExitProcess(17);
        for (unsigned i = 0; i < 256; ++i)
            if (!RtlFreeHeap(w->heap, 0, w->items[i])) ExitProcess(18);
        if (!SetEvent(w->done)) ExitProcess(19);
    }
}

static void reply(const char *text, unsigned length) {
    unsigned written;
    if (!WriteFile(GetStdHandle(-11), text, length, &written, 0) || written != length)
        ExitProcess(2);
}

static void address(unsigned value) {
    char line[] = "0x00000000\n";
    for (unsigned i = 0; i < 8; ++i)
        line[9 - i] = "0123456789abcdef"[(value >> (4 * i)) & 15];
    reply(line, sizeof line - 1);
}

// Both successful requests use the same direct and outer return PCs. Report
// the latter independently so the test can verify the EBP walk under ASLR.
static __declspec(noinline) void *reserve_pages(unsigned bytes, unsigned type) {
    void *base = 0;
    via = (unsigned)__builtin_return_address(0);
    int status = NtAllocateVirtualMemory((void *)-1, &base, 0, &bytes, type, 4); // PAGE_READWRITE
    if (type ? (status < 0 || !base) : (status >= 0 || base))
        ExitProcess(3);
    return base;
}

void start(void) {
    void *heap = HeapCreate(0, 65536, 65536);
    if (!heap)
        ExitProcess(4);
    for (unsigned i = 0; i < 2; ++i) {
        Worker *w = &workers[i];
        w->go = CreateEventA(0, 0, 0, 0);
        w->done = CreateEventA(0, 0, 0, 0);
        w->heap = HeapCreate(0, 0, 0);
        if (!w->go || !w->done || !w->heap || !CreateThread(0, 0, worker, w, 0, 0)) ExitProcess(14);
    }
    void *blocks[3] = {0}, *pages[2] = {0};
    address((unsigned)&__ImageBase);
    address(GetCurrentThreadId());

    for (;;) {
        char command;
        unsigned got;
        if (!ReadFile(GetStdHandle(-10), &command, 1, &got, 0) || got != 1)
            ExitProcess(5);
        switch (command) {
        case '\r': case '\n':
            continue;
        case 'm':
            for (unsigned i = 0; i < 2; ++i) if (!SetEvent(workers[i].go)) ExitProcess(20);
            for (unsigned i = 0; i < 2; ++i) if (WaitForSingleObject(workers[i].done, 15000)) ExitProcess(21);
            break;
        case 'b':
            // A fixed 64 KiB heap cannot grow the existing allocation to 1 MiB.
            if (RtlReAllocateHeap(heap, 16, blocks[2], 1048576)) ExitProcess(22);
            break;
        case 's':
            blocks[2] = RtlReAllocateHeap(heap, 0, blocks[2], 128);
            if (!blocks[2]) ExitProcess(23);
            break;
        case 'h':
            if (blocks[0])
                ExitProcess(10);
            for (unsigned i = 0; i < 3; ++i) {
                blocks[i] = RtlAllocateHeap(heap, 0, 512u << i);
                if (!blocks[i])
                    ExitProcess(6);
            }
            break;
        case 'r':
            if (!blocks[2])
                ExitProcess(10);
            blocks[2] = RtlReAllocateHeap(heap, 0, blocks[2], 1536);
            if (!blocks[2])
                ExitProcess(7);
            break;
        case 'f':
            for (unsigned i = 0; i < 3; ++i) {
                if (!blocks[i] || !RtlFreeHeap(heap, 0, blocks[i]))
                    ExitProcess(8);
                blocks[i] = 0;
            }
            break;
        case 'v':
            if (pages[0])
                ExitProcess(10);
            for (unsigned i = 0; i < 2; ++i)
                pages[i] = reserve_pages(4096u << i, 0x3000); // MEM_RESERVE | MEM_COMMIT
            address(via);
            break;
        case 'u':
            for (unsigned i = 0; i < 2; ++i) {
                unsigned bytes = 0;
                if (!pages[i] || NtFreeVirtualMemory((void *)-1, &pages[i], &bytes, 0x8000) < 0) // MEM_RELEASE
                    ExitProcess(9);
                pages[i] = 0;
            }
            break;
        case 'c': {
            void *base = pages[0];
            unsigned bytes = 4096;
            if (NtFreeVirtualMemory((void *)-1, &base, &bytes, 0x4000) < 0 ||
                NtAllocateVirtualMemory((void *)-1, &base, 0, &bytes, 0x1000, 4) < 0)
                ExitProcess(24);
            break;
        }
        case 'e':
            reserve_pages(16384, 0); // Invalid allocation type; no memory pressure required.
            break;
        case 'x':
            ExitProcess(0);
        default:
            ExitProcess(10);
        }
        reply("ok\n", 3);
    }
}
