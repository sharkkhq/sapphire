# 32-bit detached process API

`std/i386/proc.asm` provides a reusable, zero-byte-import implementation for
Sapphire's two 32-bit object ABIs:

- `sysv_x86`: ELF32 Intel i386, i386 System V cdecl entry points, PIC text.
- `win32_x86`: PE/COFF i386, cdecl public entry points, Win32 `stdcall` KERNEL32
  imports.

The library declares no top-level emitted bytes. A consumer emits `text`; the
COFF linker resolves the Win32 import slots. The module exports:

```c
int32_t detached_query(DetachedProc *out);
int32_t spawn_detached(const DetachedSpawn *options, DetachedProc *out);
int32_t detached_close(DetachedProc *process);
```

## C ABI and layout

All arguments and return values use 32-bit stack words. The caller removes
arguments (`cdecl`), and `eax` carries the signed result. Pointers and handles
are 32 bits. Callee-saved `ebx`, `esi`, `edi`, and `ebp` are preserved.

```c
typedef struct {
    uint32_t handle;
    uint32_t pid;
    uint32_t session;
    uint32_t status;
    uint32_t exit_code;
    uint32_t reserved0;
    uint32_t reserved1;
} DetachedProc; /* 28 bytes */

typedef struct {
    const char *path;
    const char *const *argv;
    const char *const *env;
    const char *cwd;
    uint32_t stdin_h;
    uint32_t stdout_h;
    uint32_t stderr_h;
    uint32_t flags;
    uint32_t reserved;
} DetachedSpawn; /* 36 bytes */
```

`DETACHED_NOT_IN_JOB` is 0, `DETACHED_IN_RESTRICTIVE_JOB` is 2,
`DETACHED_IN_BREAKAWAY_JOB` is 3, and `DETACHED_STDIO_INHERIT` is bit 0.
Errors are negative `errno` values on Linux and negative Win32 error values on
Windows. A successful `spawn_detached` returns the positive child PID.

## Linux semantics

Linux uses direct i386 syscalls; it does not require C runtime or PLT calls.
`spawn_detached` creates a `O_CLOEXEC` pipe, forks, creates a session, applies
an optional `cwd`, redirects standard descriptors to `/dev/null` unless
inheritance is requested, closes unrelated descriptors, and calls `execve`.
The child writes a four-byte negative `errno` across the pipe on setup/exec
failure. The parent does not report success until pipe EOF proves `execve`
succeeded; failures are killed and synchronously reaped. The local data address
is obtained through a call/pop PIC sequence, so emitted ELF text has no
absolute relocations.

The `path` and `argv` fields use the ordinary `execve` contract. `env == 0` is
passed through as a null environment pointer. `handle` is always zero on Linux;
`detached_close` only clears the caller-owned result field.

## Windows semantics

Windows checks the current job with `IsProcessInJob` and queries
`JOBOBJECT_EXTENDED_LIMIT_INFORMATION` explicitly. The i386 C layout is 112
bytes: the 44-byte basic-limit fields are padded to 48 bytes, followed by a
48-byte `IO_COUNTERS` and four 32-bit size limits. `LimitFlags` is asserted at
offset 16. A restrictive job returns `ERROR_ACCESS_DENIED`; there is no silent
launch fallback. A breakaway-capable job uses
`CREATE_BREAKAWAY_FROM_JOB` only when `JOB_LIMIT_BREAKAWAY_OK` is present.

The child starts suspended. After `CreateProcessA`, it is checked with
`IsProcessInJob`; a child still in a job is terminated and never resumed. Only
an explicitly verified independent child is resumed. On Windows, `path` is a
mutable command-line string and `argv` is ignored.

The Win32 local wire layouts assert `STARTUPINFOA` at 68 bytes (`dwFlags` +44,
standard handles +56/+60/+64) and `STARTUPINFOEXA` at 72 bytes (`lpAttributeList`
+68). `PROCESS_INFORMATION` is asserted at 16 bytes. Each launch uses disjoint
frame slots for policy, startup data, process information, the handle list, and
child-job status.

When `DETACHED_STDIO_INHERIT` is set, only the non-null handles supplied in
`stdin_h`, `stdout_h`, and `stderr_h` are placed in an extended
`PROC_THREAD_ATTRIBUTE_HANDLE_LIST`. The implementation performs the required
two-call `InitializeProcThreadAttributeList` probe, checks
`ERROR_INSUFFICIENT_BUFFER`, and then initializes the exact allocated size.
No other handle-inheritance fallback is used. The returned process handle is
owned by the caller and is released by `detached_close`.

## Build and test

```sh
./sapphire check --contracts --emit obj -t sysv_x86 std/i386/proc.asm
./sapphire check --contracts --emit obj -t win32_x86 std/i386/proc.asm
tests/test_i386_proc.sh
```

The test emits real ELF32 and COFF32 objects, links a PIC shared object, runs a
32-bit C caller on Linux, verifies stdcall import decoration, and links native
PE32 DLL and freestanding caller images. Set `SAPPHIRE_TEST_WINE=1` to execute
the PE fixture under Wine when available. Set `SAPPHIRE_WINDOWS_STAGE` to copy
`proc.dll` and `caller.exe` below `$SAPPHIRE_WINDOWS_STAGE/i386-proc/` for a real
Windows VM or host. `bash tests/windows/stage.sh` includes this fixture and
`run.ps1` checks the native exit status. The core CI group also requires a
runnable 32-bit Linux C loader.
