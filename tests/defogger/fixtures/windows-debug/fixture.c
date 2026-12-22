__declspec(dllimport) void *__stdcall GetStdHandle(int);
__declspec(dllimport) int __stdcall WriteFile(void *, const void *, unsigned, unsigned *, void *);
__declspec(dllimport) int __stdcall ReadFile(void *, void *, unsigned, unsigned *, void *);
__declspec(dllimport) void __stdcall ExitProcess(unsigned);
__declspec(dllimport) void __stdcall Sleep(unsigned);
__declspec(dllimport) void *__stdcall CreateThread(void *, unsigned, void *, void *, unsigned, unsigned *);
__declspec(dllimport) unsigned __stdcall GetCurrentThreadId(void);

#define MAX_WORKERS 4

static volatile unsigned marker = 0x13572468u;
static volatile unsigned watched = 0xa1b2c3d4u;
static volatile unsigned sw_count;
static volatile unsigned hw1_count;
static volatile unsigned hw2_count;
static volatile unsigned worker_cmd[MAX_WORKERS];
static volatile unsigned worker_done[MAX_WORKERS];
static volatile unsigned worker_started[MAX_WORKERS];
static volatile unsigned worker_tids[MAX_WORKERS];

__declspec(noinline) void sw_target(void) {
    sw_count += 1;
    marker ^= 0x01020304u;
}

__declspec(noinline) void hw_one(void) {
    hw1_count ^= 0x11111111u;
    marker += hw1_count;
}

__declspec(noinline) void hw_two(void) {
    hw2_count ^= 0x22222222u;
    marker -= hw2_count;
}

// Main and workers share these call sites. Labels immediately after CALL give
// the actual return PCs even when the loader relocates the image. The software
// path saves EBP and clears it across two frameless calls, so only a stack scan
// can recover sw_guess. The hardware paths retain a normal EBP chain.
extern char __ImageBase, sw_return, sw_guess, hw1_return, hw2_return;
void call_sw(void);
void call_hw1(void);
void call_hw2(void);
__asm__(
    "_call_sw: pushl %ebp\n"
    "          xorl %ebp, %ebp\n"
    "          calll _sw_caller\n"
    "_sw_guess: popl %ebp\n"
    "           retl\n"
    "_sw_caller: calll _sw_target\n"
    "_sw_return: retl\n"
    "_call_hw1: pushl %ebp\n"
    "           movl %esp, %ebp\n"
    "           calll _hw_one\n"
    "_hw1_return: popl %ebp\n"
    "             retl\n"
    "_call_hw2: pushl %ebp\n"
    "           movl %esp, %ebp\n"
    "           calll _hw_two\n"
    "_hw2_return: popl %ebp\n"
    "             retl\n");

static __declspec(noinline) void write_byte(void) {
    *(volatile unsigned char *)&watched = 0x5au;
}

static __declspec(noinline) void write_word(void) {
    *(volatile unsigned short *)&watched = 0x3c5au;
}

static __declspec(noinline) void write_dword(void) {
    watched = 0x7b1e3c5au;
}

static void put_str(char *out, unsigned *at, const char *s) {
    while (*s)
        out[(*at)++] = *s++;
}

static void put_hex8(char *out, unsigned *at, unsigned value) {
    static const char digits[] = "0123456789abcdef";
    out[(*at)++] = '0';
    out[(*at)++] = 'x';
    for (unsigned i = 0; i < 8; ++i)
        out[(*at)++] = digits[(value >> (28 - i * 4)) & 15];
}

static void write_out(const char *p, unsigned n) {
    unsigned written = 0;
    if (!WriteFile(GetStdHandle(-11), p, n, &written, 0) || written != n)
        ExitProcess(6);
}

static void write_ok(void) {
    write_out("ok\n", 3);
}

static int read_line(char *buf, unsigned cap) {
    unsigned len = 0;
    for (;;) {
        char c = 0;
        unsigned got = 0;
        if (!ReadFile(GetStdHandle(-10), &c, 1, &got, 0) || got != 1)
            return 0;
        if (c == '\n') {
            buf[len] = 0;
            return 1;
        }
        if (c == '\r')
            continue;
        if (len + 1 < cap)
            buf[len++] = c;
    }
}

static int same(const char *a, const char *b) {
    while (*a && *a == *b) {
        ++a;
        ++b;
    }
    return *a == *b;
}

static unsigned function_code(const char *name) {
    if (same(name, "sw"))
        return 1;
    if (same(name, "hw1"))
        return 2;
    if (same(name, "hw2"))
        return 3;
    return 0;
}

static unsigned __stdcall worker(void *arg) {
    unsigned index = (unsigned)arg;
    worker_tids[index] = GetCurrentThreadId();
    worker_started[index] = 1;
    for (;;) {
        unsigned command = worker_cmd[index];
        if (!command) {
            Sleep(1);
            continue;
        }
        worker_cmd[index] = 0;
        if (command == 1)
            call_sw();
        else if (command == 2)
            call_hw1();
        else if (command == 3)
            call_hw2();
        worker_done[index] = 1;
    }
}

void start(void) {
    unsigned main_tid = GetCurrentThreadId();
    unsigned tid = 0;
    void *thread = CreateThread(0, 0, (void *)worker, (void *)0, 0, &tid);
    if (!thread)
        ExitProcess(5);
    while (!worker_started[0])
        Sleep(1);

    char line[128];
    unsigned at = 0;
    put_str(line, &at, "break=");
    put_hex8(line, &at, (unsigned)sw_target);
    put_str(line, &at, " hw1=");
    put_hex8(line, &at, (unsigned)hw_one);
    put_str(line, &at, " hw2=");
    put_hex8(line, &at, (unsigned)hw_two);
    put_str(line, &at, " watch=");
    put_hex8(line, &at, (unsigned)&watched);
    put_str(line, &at, " main=");
    put_hex8(line, &at, main_tid);
    put_str(line, &at, " worker=");
    put_hex8(line, &at, worker_tids[0]);
    line[at++] = '\n';
    write_out(line, at);

    unsigned next_worker = 1;
    char command[64];
    while (read_line(command, sizeof command)) {
        if (same(command, "sites")) {
            at = 0;
            put_str(line, &at, "image=");
            put_hex8(line, &at, (unsigned)&__ImageBase);
            put_str(line, &at, " sw=");
            put_hex8(line, &at, (unsigned)&sw_return);
            put_str(line, &at, " hw1=");
            put_hex8(line, &at, (unsigned)&hw1_return);
            put_str(line, &at, " hw2=");
            put_hex8(line, &at, (unsigned)&hw2_return);
            put_str(line, &at, " guess=");
            put_hex8(line, &at, (unsigned)&sw_guess);
            line[at++] = '\n';
            write_out(line, at);
        } else if (same(command, "sw")) {
            call_sw();
            write_ok();
        } else if (same(command, "hw1")) {
            call_hw1();
            write_ok();
        } else if (same(command, "hw2")) {
            call_hw2();
            write_ok();
        } else if (same(command, "p1")) {
            write_byte();
            write_ok();
        } else if (same(command, "p2")) {
            write_word();
            write_ok();
        } else if (same(command, "p4")) {
            write_dword();
            write_ok();
        } else if (same(command, "new")) {
            if (next_worker >= MAX_WORKERS)
                ExitProcess(9);
            unsigned index = next_worker++;
            unsigned new_tid = 0;
            void *created = CreateThread(0, 0, (void *)worker, (void *)index, 0, &new_tid);
            if (!created)
                ExitProcess(5);
            char reply[16];
            unsigned reply_at = 0;
            put_str(reply, &reply_at, "new=");
            put_hex8(reply, &reply_at, new_tid);
            reply[reply_at++] = '\n';
            write_out(reply, reply_at);
        } else if (command[0] == 'w' && command[1] >= '0' && command[1] <= '9' && command[2] == ' ') {
            unsigned index = command[1] - '0';
            unsigned code = function_code(command + 3);
            if (index >= next_worker || !code)
                ExitProcess(7);
            worker_done[index] = 0;
            worker_cmd[index] = code;
            while (!worker_done[index])
                Sleep(1);
            write_ok();
        } else if (same(command, "ack")) {
            write_out("ACK\n", 4);
        } else if (same(command, "x")) {
            ExitProcess(0);
        } else {
            ExitProcess(7);
        }
    }
    ExitProcess(4);
}
