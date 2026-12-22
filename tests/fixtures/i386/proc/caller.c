#define _POSIX_C_SOURCE 200809L
#include <stdint.h>
#ifndef _WIN32
#include <dlfcn.h>
#include <sys/wait.h>
#include <unistd.h>
#include <signal.h>
#include <fcntl.h>
#include <errno.h>
#include <time.h>
#include <string.h>
#endif

#include "proc.h"
#define DETACHED_IN_RESTRICTIVE_JOB 2
#define DETACHED_STDIO_INHERIT 1
_Static_assert(sizeof(void *) == 4, "i386 pointer");
_Static_assert(sizeof(DetachedProc) == 28, "DetachedProc layout");
_Static_assert(sizeof(DetachedSpawn) == 36, "DetachedSpawn layout");

extern int32_t checked_call(void *fn, const void *first, void *second);

#ifndef _WIN32
static void poison(void *memory, unsigned size) {
    unsigned char *bytes = (unsigned char *)memory;
    while (size) bytes[--size] = 0xa5;
}
static int file_exists(const char *path) { return access(path, F_OK) == 0; }
static int wait_pid(pid_t pid) {
    int status, result;
    do result = waitpid(pid, &status, 0); while (result < 0 && errno == EINTR);
    if (result == pid && WIFEXITED(status) && WEXITSTATUS(status) == 0) return 1;
    return 0;
}
static int wait_file(const char *path, unsigned milliseconds) {
    struct timespec pause = { 0, 1000000 };
    for (unsigned i = 0; i < milliseconds; ++i) {
        if (file_exists(path)) return 1;
        nanosleep(&pause, 0);
    }
    return 0;
}
static int test_linux(void) {
    void *lib = dlopen("./proc.so", RTLD_NOW | RTLD_LOCAL);
    if (!lib) return 10;
    void *query = dlsym(lib, "detached_query");
    void *spawn = dlsym(lib, "spawn_detached");
    void *closep = dlsym(lib, "detached_close");
    if (!query || !spawn || !closep) return 11;
    DetachedProc out;
    poison(&out, sizeof out);
    if (checked_call(query, &out, NULL) != 0 || out.status != 0 || out.pid != 0 || out.handle != 0) return 12;

    char *closed_args[] = { (char *)"/bin/sh", (char *)"-c",
        (char *)"test ! -t 0 && test ! -t 1 && test ! -t 2 || exit 2; sleep 1; : > child-state", NULL };
    DetachedSpawn opts = { "/bin/sh", closed_args, NULL, NULL, 0,0,0,0,0 };
    poison(&out, sizeof out);
    int32_t pid = checked_call(spawn, &opts, &out);
    if (pid <= 0 || (uint32_t)pid != out.pid || out.session != out.pid || out.status != 0) return 13;
    if (getpgid((pid_t)pid) != pid || getsid((pid_t)pid) != pid) return 14;
    if (checked_call(closep, &out, NULL) != 0 || out.handle != 0) return 15;
    if (!wait_file("child-state", 5000) || !wait_pid(pid)) return 16;

    char *inherit_args[] = { (char *)"/bin/sh", (char *)"-c",
        (char *)"printf inherited >&1; printf inherited >&2", NULL };
    opts.path = "/bin/sh";
    opts.argv = inherit_args;
    opts.flags = DETACHED_STDIO_INHERIT;
    int saved_out = dup(1), saved_err = dup(2);
    if (saved_out < 0 || saved_err < 0) return 171;
    int inherited_log = open("inherit-output", O_WRONLY | O_CREAT | O_TRUNC, 0600);
    if (inherited_log < 0 || dup2(inherited_log, 1) < 0 || dup2(inherited_log, 2) < 0) return 172;

    pid = checked_call(spawn, &opts, &out);
    if (pid <= 0) return 17;
    if (checked_call(closep, &out, NULL) != 0 || !wait_pid(pid)) return 18;
    if (dup2(saved_out, 1) < 0 || dup2(saved_err, 2) < 0) return 182;
    close(saved_out);
    close(saved_err);
    close(inherited_log);
    int capture = open("inherit-output", O_RDONLY);
    char bytes[32];
    if (capture < 0 || read(capture, bytes, sizeof bytes) != 18 ||
        memcmp(bytes, "inheritedinherited", 18)) return 183;
    close(capture);

    if (checked_call(spawn, &opts, NULL) != -22) return 19;
    pid = fork();
    if (pid < 0) return 191;
    if (pid == 0) {
        close(0); close(1); close(2);
        char *low_args[] = { (char *)"/bin/true", NULL };
        DetachedSpawn low = { "/bin/true", low_args, NULL, NULL, 0,0,0,0,0 };
        DetachedProc low_out;
        int low_pid = checked_call(spawn, &low, &low_out);
        if (low_pid <= 0 || !wait_pid(low_pid)) _exit(192);
        _exit(0);
    }
    if (!wait_pid(pid)) return 193;

    pid = fork();
    if (pid < 0) return 20;
    if (pid == 0) {
        opts.path = "/definitely/not/a/program";
        opts.flags = 0;
        poison(&out, sizeof out);
        int32_t failed = checked_call(spawn, &opts, &out);
        if (failed != -2 || out.pid != 0) _exit(21);
        if (waitpid(-1, 0, WNOHANG) != -1 || errno != ECHILD) _exit(22);
        _exit(0);
    }
    if (!wait_pid(pid)) return 23;

    unlink("parent-pid");
    char *lifetime_args[] = { (char *)"/bin/sh", (char *)"-c",
        (char *)"sleep 1; if kill -0 $(cat parent-pid) 2>/dev/null; then exit 3; fi; echo survived > parent-exited", NULL };
    opts.path = "/bin/sh";
    opts.argv = lifetime_args;
    pid = fork();
    if (pid < 0) return 22;
    if (pid == 0) {
        char pid_value[32];
        unsigned v = (unsigned)getpid(), n = 0;
        char rev[32];
        do { rev[n++] = (char)('0' + v % 10); v /= 10; } while (v);
        for (unsigned i = 0; i < n; ++i) pid_value[i] = rev[n - i - 1];
        pid_value[n] = 0;
        int fd = open("parent-pid", O_WRONLY | O_CREAT | O_TRUNC, 0600);
        if (fd < 0 || write(fd, pid_value, n) != (int)n) _exit(23);
        close(fd);
        DetachedProc child;
        int32_t launched = checked_call(spawn, &opts, &child);
        if (launched <= 0) _exit(24);
        _exit(0);
    }
    if (!wait_pid(pid)) return 25;
    if (!wait_file("parent-exited", 5000)) return 26;
    return 0;
}
int main(void) { return test_linux(); }
#else
#ifdef __clang__
__declspec(dllimport) void *__stdcall LoadLibraryA(const char *);
__declspec(dllimport) void *__stdcall GetProcAddress(void *, const char *);
__declspec(dllimport) void __stdcall ExitProcess(unsigned);
__declspec(dllimport) void *__stdcall CreateJobObjectA(void *, const char *);
__declspec(dllimport) int __stdcall AssignProcessToJobObject(void *, void *);
__declspec(dllimport) void *__stdcall GetCurrentProcess(void);
__declspec(dllimport) int __stdcall CloseHandle(void *);
__declspec(dllimport) uint32_t __stdcall WaitForSingleObject(void *, uint32_t);
__declspec(dllimport) uint32_t __stdcall GetExitCodeProcess(void *, uint32_t *);
__declspec(dllimport) void *__stdcall GetStdHandle(uint32_t);
__declspec(dllimport) int __stdcall CreatePipe(void **, void **, void *, uint32_t);
__declspec(dllimport) int __stdcall ReadFile(void *, void *, uint32_t, uint32_t *, void *);
#else
#error use clang for fixture
#endif
void start(void) {
    void *lib = LoadLibraryA("proc.dll");
    if (!lib) ExitProcess(30);
    void *query = GetProcAddress(lib, "detached_query");
    void *spawn = GetProcAddress(lib, "spawn_detached");
    void *closep = GetProcAddress(lib, "detached_close");
    if (!query || !spawn || !closep) ExitProcess(31);

    DetachedProc out;
    void *job = 0;
    int32_t result = checked_call(query, &out, NULL);
    if (result != 0) ExitProcess(32);
    job = CreateJobObjectA(0, 0);
    if (!job) ExitProcess(301);
    out.handle = (uint32_t)job;
    if (checked_call(closep, &out, NULL) != 0 || out.handle != 0) ExitProcess(302);
    job = 0;
    char command[] = "cmd.exe /d /c exit 0";
    DetachedSpawn opts = { command, 0, 0, 0, 0,0,0,0,0 };

    if (out.status == DETACHED_IN_RESTRICTIVE_JOB) {
        if (checked_call(spawn, &opts, &out) != -5) ExitProcess(33);
        ExitProcess(0);
    }

    int32_t pid = checked_call(spawn, &opts, &out);
    if (pid <= 0 || (uint32_t)pid != out.pid || out.session != 0) ExitProcess(34);
    if (WaitForSingleObject((void *)out.handle, 5000) != 0) ExitProcess(35);
    uint32_t child_code = 1;
    if (!GetExitCodeProcess((void *)out.handle, &child_code) || child_code != 0) ExitProcess(36);
    if (checked_call(closep, &out, NULL) != 0) ExitProcess(37);
    if (out.handle != 0) ExitProcess(371);

    uint32_t attributes[3] = { 12, 0, 1 };
    void *reader, *writer;
    if (!CreatePipe(&reader, &writer, attributes, 0)) ExitProcess(45);
    char inherited[] = "cmd.exe /d /c echo inherited";
    opts.path = inherited;
    opts.stdin_h = (uint32_t)GetStdHandle((uint32_t)-10);
    opts.stdout_h = (uint32_t)writer;
    opts.stderr_h = (uint32_t)GetStdHandle((uint32_t)-12);
    opts.flags = DETACHED_STDIO_INHERIT;
    pid = checked_call(spawn, &opts, &out);
    if (pid <= 0 || WaitForSingleObject((void *)out.handle, 5000) != 0) ExitProcess(38);
    if (!GetExitCodeProcess((void *)out.handle, &child_code) || child_code != 0) ExitProcess(39);
    CloseHandle(writer);
    char bytes[16];
    uint32_t count;
    if (!ReadFile(reader, bytes, sizeof bytes, &count, 0) || count != 11) ExitProcess(46);
    for (unsigned i = 0; i < count; ++i)
        if (bytes[i] != "inherited\r\n"[i]) ExitProcess(47);
    CloseHandle(reader);
    if (checked_call(closep, &out, NULL) != 0) ExitProcess(40);
    opts.flags = 0;

    if (result == 0 && out.status == 0) {
        job = CreateJobObjectA(0, 0);
        if (!job || !AssignProcessToJobObject(job, GetCurrentProcess())) ExitProcess(41);
        if (checked_call(query, &out, NULL) != 0) ExitProcess(42);
        if (out.status != DETACHED_IN_RESTRICTIVE_JOB) ExitProcess(44);
        if (checked_call(spawn, &opts, &out) != -5) ExitProcess(43);
        CloseHandle(job);
    }
    ExitProcess(0);
}
#endif
