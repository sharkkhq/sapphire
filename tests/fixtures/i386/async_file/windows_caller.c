// CRT-free PE32 caller for std/i386/async_file.asm.
typedef unsigned char u8;
typedef unsigned int u32;
typedef unsigned long long u64;
typedef int i32;
typedef void *HANDLE;

#include "win-api.h"

typedef struct {
  u32 security;
  u32 length;
  u32 inherit;
} SecurityAttributes;

__declspec(dllimport) void *__stdcall LoadLibraryA(const char *);
__declspec(dllimport) void *__stdcall GetProcAddress(void *, const char *);
__declspec(dllimport) void *__stdcall FreeLibrary(void *);
__declspec(dllimport) void __stdcall ExitProcess(u32);
__declspec(dllimport) void *__stdcall GetModuleHandleA(const char *);
__declspec(dllimport) u32 __stdcall GetModuleFileNameA(void *, char *, u32);
__declspec(dllimport) u32 __stdcall GetLastError(void);
__declspec(dllimport) const char *__stdcall GetCommandLineA(void);
__declspec(dllimport) void *__stdcall GetStdHandle(i32);
__declspec(dllimport) u32 __stdcall WriteFile(void *, const void *, u32, u32 *,
                                              void *);
__declspec(dllimport) void *__stdcall
CreateFileA(const char *, u32, u32, SecurityAttributes *, u32, u32, void *);
__declspec(dllimport) void *__stdcall VirtualAlloc(void *, u32, u32, u32);
__declspec(dllimport) u32 __stdcall VirtualFree(void *, u32, u32);
__declspec(dllimport) u32 __stdcall VirtualProtect(void *, u32, u32, u32 *);
__declspec(dllimport) u32 __stdcall CloseHandle(void *);
__declspec(dllimport) u32 __stdcall DeleteFileA(const char *);
__declspec(dllimport) u32 __stdcall MoveFileExA(const char *, const char *,
                                                u32);
__declspec(dllimport) void *__stdcall
CreateThread(void *, u32, u32(__stdcall *)(void *), void *, u32, u32 *);
__declspec(dllimport) u32 __stdcall SuspendThread(void *);
__declspec(dllimport) u32 __stdcall ResumeThread(void *);
__declspec(dllimport) u32 __stdcall WaitForSingleObject(void *, u32);
__declspec(dllimport) u32 __stdcall ReadFile(void *, void *, u32, u32 *,
                                             void *);
__declspec(dllimport) void *__stdcall CreateNamedPipeA(const char *, u32, u32,
                                                       u32, u32, u32, u32,
                                                       SecurityAttributes *);
__declspec(dllimport) u32 __stdcall ConnectNamedPipe(void *, void *);
__declspec(dllimport) u32 __stdcall GetTickCount(void);
__declspec(dllimport) void __stdcall Sleep(u32);

typedef void(__cdecl *init_fn)(AsyncFileJob *);
typedef i32(__cdecl *read_fn)(AsyncFileJob *, const char *, u32);
typedef i32(__cdecl *write_fn)(AsyncFileJob *, const char *, const void *, u32);
typedef i32(__cdecl *copy_fn)(AsyncFileJob *, const char *, const char *);
typedef i32(__cdecl *wait_fn)(AsyncFileJob *, u64);
typedef i32(__cdecl *job_fn)(AsyncFileJob *);

static void *module;
static init_fn af_init;
static read_fn af_read;
static write_fn af_write;
static copy_fn af_copy;
static wait_fn af_wait;
static job_fn af_release;

static void zero(void *p, u32 n) {
  u8 *b = (u8 *)p;
  while (n--)
    *b++ = 0;
}
static void copy_bytes(void *d, const void *s, u32 n) {
  u8 *x = (u8 *)d;
  const u8 *y = (const u8 *)s;
  while (n--)
    *x++ = *y++;
}
static void append(char *d, u32 *p, const char *s) {
  while (*s)
    d[(*p)++] = *s++;
}
static void fail(u32 code) { ExitProcess(100 + code); }
static void ok(void) {
  u32 n;
  const char s[] = "I386_ASYNC_OK\r\n";
  WriteFile(GetStdHandle(-11), s, sizeof(s) - 1, &n, 0);
}

static int load_api(void) {
  module = LoadLibraryA("async_file32.dll");
  if (!module)
    return 0;
  af_init = (init_fn)GetProcAddress(module, "init");
  af_read = (read_fn)GetProcAddress(module, "read_start");
  af_write = (write_fn)GetProcAddress(module, "write_start");
  af_copy = (copy_fn)GetProcAddress(module, "copy_start");
  af_wait = (wait_fn)GetProcAddress(module, "wait");
  af_release = (job_fn)GetProcAddress(module, "release");
  return af_init && af_read && af_write && af_copy && af_wait && af_release;
}

static void make_path(char out[320], const char *dir, const char *name) {
  u32 p = 0;
  append(out, &p, dir);
  if (p && out[p - 1] != '\\')
    out[p++] = '\\';
  append(out, &p, name);
  out[p] = 0;
}

static u32 make_payload(void **out) {
  const u32 n = 180000;
  u8 *p = (u8 *)VirtualAlloc(0, n, 0x3000, 4);
  u32 i;
  if (!p)
    return 0;
  for (i = 0; i < n; i++)
    p[i] = (u8)i;
  *out = p;
  return n;
}

typedef struct {
  AsyncFileJob *job;
  u64 timeout;
  i32 result;
} WaitArgs;
static u32 __stdcall wait_thread(void *arg) {
  WaitArgs *w = (WaitArgs *)arg;
  w->result = af_wait(w->job, w->timeout);
  return 0;
}

static int pipe_complete(HANDLE pipe) {
  u32 n = 0;
  int connected = ConnectNamedPipe(pipe, 0) != 0 || GetLastError() == 535;
  if (!connected || !WriteFile(pipe, "x", 1, &n, 0) || n != 1)
    return 0;
  for (u32 i = 0; i < 5000; i++) {
    n = 0;
    if (!WriteFile(pipe, "x", 1, &n, 0)) {
      u32 e = GetLastError();
      return e == 109 || e == 232;
    }
    Sleep(1);
  }
  return 0;
}

static void test_blocked_waits(void) {
  const char finite_name[] = "\\\\.\\pipe\\sapphire_i386_async_finite5";
  AsyncFileJob finite;
  af_init(&finite);
  HANDLE p = CreateNamedPipeA(finite_name, 3, 0, 1, 4096, 4096, 0, 0);
  if ((i32)(u32)p == -1 || af_read(&finite, finite_name, 1) != 0)
    fail(20);
  u32 start = GetTickCount();
  if (af_wait(&finite, 5000000000ULL) != 0)
    fail(21);
  if (GetTickCount() - start < 4900 || af_release(&finite) != 0 ||
      !pipe_complete(p))
    fail(22);
  if (!CloseHandle(p))
    fail(44);

  const char forever_name[] = "\\\\.\\pipe\\sapphire_i386_async_forever";
  AsyncFileJob forever;
  af_init(&forever);
  p = CreateNamedPipeA(forever_name, 3, 0, 1, 4096, 4096, 0, 0);
  if ((i32)(u32)p == -1 || af_read(&forever, forever_name, 1) != 0)
    fail(23);
  WaitArgs wa;
  zero(&wa, sizeof(wa));
  wa.job = &forever;
  wa.timeout = 0xffffffffffffffffULL;
  HANDLE waiter = CreateThread(0, 0, wait_thread, &wa, 0, 0);
  if (!waiter)
    fail(24);
  Sleep(20);
  if (WaitForSingleObject(waiter, 0) == 0)
    fail(25);
  if (!pipe_complete(p) || WaitForSingleObject(waiter, 2000) != 0 ||
      wa.result != 1 || af_release(&forever) != 0)
    fail(26);
  if (!CloseHandle(waiter) || !CloseHandle(p))
    fail(45);
}

static void test_wait_pause(void) {
  AsyncFileJob j;
  af_init(&j);
  WaitArgs wa;
  zero(&wa, sizeof(wa));
  wa.job = &j;
  wa.timeout = 40000000ULL;
  wa.result = 123456789;
  const char pipe_name[] = "\\\\.\\pipe\\sapphire_i386_async_pause";
  HANDLE pipe = CreateNamedPipeA(pipe_name, 3, 0, 1, 4096, 4096, 50, 0);
  if ((i32)(u32)pipe == -1)
    fail(30);
  if (af_read(&j, pipe_name, 8) != 0)
    fail(31);
  HANDLE waiter = CreateThread(0, 0, wait_thread, &wa, 0, 0);
  if (!waiter)
    fail(32);
  u32 start = GetTickCount();
  Sleep(20);
  if (SuspendThread(waiter) == 0xffffffff)
    fail(37);
  Sleep(100);
  if (ResumeThread(waiter) == 0xffffffff)
    fail(38);
  if (WaitForSingleObject(waiter, 1000) != 0 || wa.result != 0 ||
      GetTickCount() - start < 100)
    fail(33);
  if (!CloseHandle(waiter))
    fail(46);
  if (!pipe_complete(pipe))
    fail(34);
  if (af_wait(&j, 1000000000ULL) != 1 || af_release(&j) != 0)
    fail(35);
  if (!CloseHandle(pipe))
    fail(47);
}


static int bytes_same(const u8 *a, const u8 *b, u32 n) {
  while (n--)
    if (*a++ != *b++)
      return 0;
  return 1;
}

static int check_file(const char *path, const char *want, u32 n) {
  u8 buf[64], extra = 0;
  u32 got = 0, more = 0;
  if (n > sizeof(buf))
    return 0;
  HANDLE h = CreateFileA(path, 0x80000000u, 7, 0, 3, 0x80, 0);
  if ((i32)(u32)h == -1)
    return 0;
  int ok = ReadFile(h, buf, n, &got, 0) && got == n &&
           bytes_same(buf, (const u8 *)want, n);
  if (ok)
    ok = ReadFile(h, &extra, 1, &more, 0) && more == 0;
  if (!CloseHandle(h))
    ok = 0;
  return ok;
}

static void make_temp_path(char out[320], const char *dst, u32 op) {
  u32 p = 0;
  append(out, &p, dst);
  append(out, &p, ".aftmp-");
  for (i32 shift = 28; shift >= 0; shift -= 4) {
    u32 d = (op >> (u32)shift) & 15;
    out[p++] = (char)(d < 10 ? '0' + d : 'a' + (d - 10));
  }
  out[p] = 0;
}

static int file_absent(const char *path) {
  HANDLE h = CreateFileA(path, 0x80000000u, 7, 0, 3, 0x80, 0);
  if ((i32)(u32)h != -1) {
    CloseHandle(h);
    return 0;
  }
  return GetLastError() == 2;
}

static void test_sharing(const char *dir) {
  char sh[320], sdst[320], blk[320], up[320], bad[320], tmp[320];
  AsyncFileJob j;
  make_path(sh, dir, "share.bin");
  make_path(sdst, dir, "share-dst.bin");
  make_path(blk, dir, "blocked.bin");
  make_path(up, dir, "update.bin");
  make_path(bad, dir, "no-such-dir\\out.bin");
  const char initial[] = "shared-data";
  const char payload[] = "NEW!";
  const char olddest[] = "keep-old";
  af_init(&j);
  if (af_write(&j, sh, initial, 11) != 0 ||
      af_wait(&j, 2000000000ULL) != 1 || j.result != 11 ||
      af_release(&j) != 0)
    fail(60);

  // Another program has the source open for appending with read/write sharing.
  HANDLE writer = CreateFileA(sh, 4, 3, 0, 3, 0x80, 0);
  u32 wrote = 0;
  if ((i32)(u32)writer == -1 || !WriteFile(writer, "Z", 1, &wrote, 0) ||
      wrote != 1)
    fail(61);
  af_init(&j);
  if (af_read(&j, sh, 0) != 0 || af_wait(&j, 2000000000ULL) != 1 ||
      j.result != 12 || j.length != 12 ||
      ((u8 *)j.data)[0] != 's' || ((u8 *)j.data)[11] != 'Z' ||
      af_release(&j) != 0)
    fail(62);
  af_init(&j);
  if (af_copy(&j, sh, sdst) != 0 || af_wait(&j, 2000000000ULL) != 1 ||
      j.result != 12 || af_release(&j) != 0)
    fail(63);
  if (!check_file(sdst, "shared-dataZ", 12) || !CloseHandle(writer))
    fail(64);

  // A sharing violation denies read and copy source opens with ERR_IN_USE.
  af_init(&j);
  if (af_write(&j, sdst, olddest, 8) != 0 ||
      af_wait(&j, 2000000000ULL) != 1 || j.result != 8 ||
      af_release(&j) != 0)
    fail(65);
  HANDLE block = CreateFileA(sh, 0x40000000u, 0, 0, 3, 0x80, 0);
  if ((i32)(u32)block == -1)
    fail(66);
  af_init(&j);
  if (af_read(&j, sh, 0) != 0 || af_wait(&j, 2000000000ULL) != 1 ||
      j.result != -1006 || af_release(&j) != 0)
    fail(67);
  af_init(&j);
  if (af_copy(&j, sh, sdst) != 0 || af_wait(&j, 2000000000ULL) != 1 ||
      j.result != -1006)
    fail(68);
  make_temp_path(tmp, sdst, j.op);
  if (!check_file(sdst, olddest, 8) || !file_absent(tmp) ||
      af_release(&j) != 0)
    fail(69);
  if (!CloseHandle(block))
    fail(70);
  af_init(&j);
  if (af_read(&j, sh, 0) != 0 || af_wait(&j, 2000000000ULL) != 1 ||
      j.result != 12 || af_release(&j) != 0)
    fail(71);
  af_init(&j);
  if (af_copy(&j, sh, sdst) != 0 || af_wait(&j, 2000000000ULL) != 1 ||
      j.result != 12 || af_release(&j) != 0)
    fail(72);
  if (!check_file(sdst, "shared-dataZ", 12))
    fail(73);

  // A sharing violation denies writes with ERR_IN_USE, preserving the target.
  HANDLE reader = CreateFileA(sh, 0x80000000u, 1, 0, 3, 0x80, 0);
  if ((i32)(u32)reader == -1)
    fail(74);
  af_init(&j);
  if (af_write(&j, sh, payload, 4) != 0 ||
      af_wait(&j, 2000000000ULL) != 1 || j.result != -1006 ||
      af_release(&j) != 0)
    fail(75);
  if (!check_file(sh, "shared-dataZ", 12) || !CloseHandle(reader))
    fail(76);
  af_init(&j);
  if (af_write(&j, sh, payload, 4) != 0 ||
      af_wait(&j, 2000000000ULL) != 1 || j.result != 4 ||
      af_release(&j) != 0)
    fail(77);
  if (!check_file(sh, "NEW!", 4))
    fail(78);
  af_init(&j);
  if (af_write(&j, bad, payload, 4) != 0 ||
      af_wait(&j, 2000000000ULL) != 1 || j.result != -1005 ||
      af_release(&j) != 0)
    fail(79);

  // A blocked destination replacement reports ERR_IN_USE, keeps the old
  // destination, and removes its own scratch file so the caller can retry.
  af_init(&j);
  if (af_write(&j, up, "new-source", 10) != 0 ||
      af_wait(&j, 2000000000ULL) != 1 || j.result != 10 ||
      af_release(&j) != 0)
    fail(80);
  af_init(&j);
  if (af_write(&j, blk, "old-dest", 8) != 0 ||
      af_wait(&j, 2000000000ULL) != 1 || j.result != 8 ||
      af_release(&j) != 0)
    fail(81);
  HANDLE dstblock = CreateFileA(blk, 0x80000000u, 1, 0, 3, 0x80, 0);
  if ((i32)(u32)dstblock == -1)
    fail(82);
  af_init(&j);
  if (af_copy(&j, up, blk) != 0 || af_wait(&j, 2000000000ULL) != 1 ||
      j.result != -1006)
    fail(83);
  make_temp_path(tmp, blk, j.op);
  if (!check_file(blk, "old-dest", 8) || !file_absent(tmp) ||
      af_release(&j) != 0)
    fail(84);
  if (!CloseHandle(dstblock))
    fail(85);
  af_init(&j);
  if (af_copy(&j, up, blk) != 0 || af_wait(&j, 2000000000ULL) != 1 ||
      j.result != 10)
    fail(86);
  tmp[0] = 0;
  make_temp_path(tmp, blk, j.op);
  if (af_release(&j) != 0 || !check_file(blk, "new-source", 10) ||
      !file_absent(tmp))
    fail(87);
  if (!DeleteFileA(sh) || !DeleteFileA(sdst) || !DeleteFileA(blk) ||
      !DeleteFileA(up))
    fail(88);
}

static void run(const char *dir) {
  char src[320], dst[320];
  AsyncFileJob j;
  u8 *payload;
  u32 n, old;
  make_path(src, dir, "src.bin");
  make_path(dst, dir, "dst.bin");
  n = make_payload((void **)&payload);
  if (!n)
    fail(1);
  af_init(&j);
  if (af_write(&j, src, payload, n) != 0 || af_wait(&j, 2000000000ULL) != 1 ||
      j.result != (i32)n || af_release(&j) != 0)
    fail(2);
  zero(payload, n);
  af_init(&j);
  if (af_read(&j, src, 0) != 0 || af_wait(&j, 2000000000ULL) != 1 ||
      j.result != (i32)n || j.length != n ||
      ((u8 *)j.data)[n - 1] != (u8)(n - 1) || af_release(&j) != 0)
    fail(3);
  HANDLE d = CreateFileA(dst, 0x40000000, 0, 0, 2, 0x80, 0);
  if ((i32)(u32)d == -1 || !WriteFile(d, "keep", 4, &old, 0) || old != 4 ||
      !CloseHandle(d))
    fail(39);
  af_init(&j);
  if (af_copy(&j, src, dst) != 0 || af_wait(&j, 2000000000ULL) != 1 ||
      j.result != (i32)n || af_release(&j) != 0)
    fail(4);
  af_init(&j);
  if (af_copy(&j, "missing-source.bin", dst) != 0 ||
      af_wait(&j, 2000000000ULL) != 1 || j.result != -1005 || af_release(&j) != 0)
    fail(5);
  HANDLE verify = CreateFileA(dst, 0x80000000, 0, 0, 3, 0x80, 0);
  u8 verify_bytes[4];
  if ((i32)(u32)verify == -1 || !ReadFile(verify, verify_bytes, 4, &old, 0) ||
      old != 4 || verify_bytes[0] || verify_bytes[1] != 1 ||
      verify_bytes[2] != 2 || verify_bytes[3] != 3) {
    CloseHandle(verify);
    fail(6);
  }
  if (!CloseHandle(verify))
    fail(40);
  test_sharing(dir);
  HANDLE page = (HANDLE)VirtualAlloc(0, 4096, 0x3000, 4);
  if (!page)
    fail(5);
  AsyncFileJob *ab = (AsyncFileJob *)page;
  char *path = (char *)VirtualAlloc(0, 4096, 0x3000, 4);
  if (!path)
    fail(6);
  static const char pipe_name[] = "\\\\.\\pipe\\sapphire_i386_async_abandon";
  copy_bytes(path, pipe_name, sizeof(pipe_name));
  af_init(ab);
  HANDLE pipe = CreateNamedPipeA(path, 3, 0, 1, 4096, 4096, 0, 0);
  if ((i32)(u32)pipe == -1)
    fail(7);
  if (af_read(ab, path, 1) != 0 || af_wait(ab, 50000000ULL) != 0 ||
      af_release(ab) != 0)
    fail(8);
  old = 4;
  if (!VirtualProtect(path, 4096, 1, &old) ||
      !VirtualProtect(ab, 4096, 1, &old))
    fail(41);
  if (!pipe_complete(pipe))
    fail(9);
  if (!CloseHandle(pipe))
    fail(42);
  if (!VirtualFree(ab, 0, 0x8000) || !VirtualFree(path, 0, 0x8000))
    fail(10);
  // Keep the DLL mapped through process exit for detached worker epilogues.
  if (!VirtualFree(payload, 0, 0x8000) || !DeleteFileA(src) ||
      !DeleteFileA(dst))
    fail(43);
  test_blocked_waits();
  test_wait_pause();
  ok();
}

static void cross_process(void) {
  AsyncFileJob j;
  af_init(&j);
  if (af_read(&j, "live.log", 0) || af_wait(&j, 2000000000ULL) != 1 ||
      j.result != 1 || *(u8 *)j.data != 'A' || af_release(&j))
    fail(89);
  if (af_copy(&j, "live.log", "copy.log") || af_wait(&j, 2000000000ULL) != 1 ||
      j.result != 1 || af_release(&j) || !check_file("copy.log", "A", 1))
    fail(90);
  if (af_copy(&j, "live.log", "readonly.log") || af_wait(&j, 2000000000ULL) != 1 ||
      j.result != -1005 || af_release(&j) || !check_file("readonly.log", "old", 3))
    fail(91);
}

void __cdecl start(void) {
  if (!load_api())
    ExitProcess(91);
  const char *cmd = GetCommandLineA();
  const char *end = cmd;
  while (*end) ++end;
  if (end - cmd >= 10 && bytes_same((const u8 *)(end - 10), (const u8 *)" --interop", 10))
    cross_process();
  run(".");
  ExitProcess(0);
}
