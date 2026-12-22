# i386 Process Lock (`std/i386/lock.asm`)

`std/i386/lock.asm` is the 32-bit x86 port of [`std/os/lock.asm`](../std/os/lock.asm): an
OS-owned cross-process file lock with holder diagnostics and bounded waits for shared
libraries loaded into 32-bit programs. It targets cdecl `sysv_x86` (PIC ELF32) and
`win32_x86` (COFF/PE32).

## Compatibility and ABI

- **Same on-disk wire protocol** as `std/os/lock.asm` (magic `SHAPLOK1`, version 2,
  96-byte checksummed metadata at offset 64). A 32-bit and a 64-bit process can contend
  on one lock file, read each other's holder metadata, observe crash release, and wake
  one another through the same OS byte-range lock.
- **32-bit pointers and handles:** C arguments/returns are cdecl 32-bit words; `Lock`
  stores 32-bit OS handles. `timeout_ns`, `acquired_ns` and internal clock arithmetic
  remain 64-bit nanoseconds.
- **Public names:** `open`, `try`, `try_labeled`, `acquire`, `acquire_labeled`,
  `release`, `close`, `holder`; constants `OK`, `BUSY`, `UNKNOWN`, `ERR_IO`,
  `ERR_CLOSED`, `ERR_STATE`, `ERR_INVAL`, `ERR_LABEL`, `ERR_PATH`, `STATE_CLOSED`,
  `STATE_OPEN`, `STATE_HELD`, `STATE_INVALID`, `LABEL_MAX`, `META_SIZE`, etc.
- **Results are i32** (the 32-bit cdecl return in `eax`); errors are the same negative
  codes as the 64-bit module. `open` returns `0` or a negative error; `try`/`acquire`
  return `0` acquired, `1` busy/timeout, `2` unknown holder (diagnostics only), or a
  negative error.
- `Lock` is caller-owned, zero-initialized, and **20 bytes**:

  | Offset | Field | Type | Meaning |
  | --- | --- | --- | --- |
  | +0 | `handle` | `i32` | OS fd / `HANDLE` for the lifetime lock (`-1` closed) |
  | +4 | `meta_handle` | `i32` | second handle (same handle on i386; `-1` closed) |
  | +8 | `state` | `u32` | `0` closed, `1` open, `2` held, `3` invalid |
  | +12 | `flags` | `u32` | reserved (`0`) |
  | +16 | `_pad` | `u32` | reserved (`0`) |

- `LockHolder` keeps the same fields, offsets and **80-byte size** as the 64-bit module:
  `pid: u32` +0, `label_len: u32` +4, `acquired_ns: u64` +8, `label: u8[64]` +16.
  Natural alignment of the `u64` is 4 on `sysv_x86` and 8 on `win32_x86`.

```c
typedef struct Lock {
    int32_t handle;
    int32_t meta_handle;
    uint32_t state;
    uint32_t flags;
    uint32_t _pad;
} Lock; /* size 20 */

typedef struct LockHolder {
    uint32_t pid;
    uint32_t label_len;
    uint64_t acquired_ns;
    uint8_t label[64];
} LockHolder; /* size 80 */

int32_t open(Lock *lock, const uint8_t *path);
int32_t try(Lock *lock);
int32_t try_labeled(Lock *lock, const uint8_t *label, size_t label_len);
int32_t acquire(Lock *lock, uint64_t timeout_ns);
int32_t acquire_labeled(Lock *lock, uint64_t timeout_ns,
                        const uint8_t *label, size_t label_len);
int32_t release(Lock *lock);
int32_t close(Lock *lock);
int32_t holder(Lock *lock, LockHolder *info);
```

## File Protocol

Lock files are never unlinked. The OS lock is tied to the open file
description/handle, so process death releases exclusion automatically; leftover bytes
are harmless and cleared under the lock before each new holder publishes metadata.

| File bytes | Purpose |
| --- | --- |
| `0..0` | lifetime exclusive lock, held for the full ownership interval |
| `8..8` | publication marker, held while clearing stale payload and publishing metadata |
| `64..159` | 96-byte `_LockMeta` payload (not OS-locked so diagnostics can read it) |

`_LockMeta` (identical on disk to `std/os/lock.asm`):

| Offset | Field | Notes |
| --- | --- | --- |
| +0 | `magic: u64` | `0x314B4F4C50414853` (`"SHAPLOK1"`) |
| +8 | `version: u32` | `2` |
| +12 | `label_len: u32` | `0..63`; longer labels return `ERR_LABEL` and are never truncated |
| +16 | `pid: u32` | owner PID (must be non-zero) |
| +20 | `checksum: u32` | FNV-1a 32-bit over bytes `[0..19]` and `[24..95]`; bytes `20..23` are skipped |
| +24 | `acquired_ns: u64` | UTC Unix epoch nanoseconds at acquisition |
| +32 | `label: u8[64]` | zero-padded bytes |

`open` ensures header bytes `0..63` exist by writing a zero byte at offset 63 without
touching the locked ranges or payload. `try_labeled` acquires the lifetime range,
clears the payload, acquires the publication marker, writes the checksummed record, and
then marks the handle held. Release clears the payload before unlocking the marker and
lifetime ranges.

`holder` behavior matches `std/os/lock.asm`:

- A held handle returns its validated record (`1`) or `UNKNOWN` (`2`) if unreadable,
  without probing its own OS locks.
- An open handle probes lifetime and publication-marker ranges nonmutating first. Free
  returns `0` without trusting stale bytes.
- Busy markers cause the payload to be read twice, checksum-validated, compared
  byte-for-byte, and both markers re-probed between reads. A paused diagnostic never
  holds any lock and never reports a dead owner's stale PID.

Release metadata clear failure with successful unlocks is safe under the marker
protocol: the payload is cleared while both lifetime and publication-marker locks are
still held. If clearing fails but both unlocks succeed, `release` reports the clear
error and leaves the handle `STATE_OPEN` with stale bytes still on disk; a diagnostic
observes the lifetime marker free and returns `0` without reading the payload, and the
next holder acquires the lifetime range, clears the payload before taking the
publication marker, and replaces it (or aborts before publishing if its own clear
fails). A racing diagnostic that sees lifetime busy while the marker is free returns
`UNKNOWN`, never the stale owner. `tests/test_i386_lock.sh` injects a `pwrite64`
failure with seccomp on Linux, verifies release returns an error with state `OPEN` and
stale bytes intact, checks `holder` reports free, and confirms a new holder replaces
the payload.

## Platform Implementation

### `sysv_x86` (Linux, PIC ELF32)

The module uses i386 raw syscalls directly and imports no libc symbols. All internal
calls are PC-relative within one text section, so an exported object has **no
relocations** and links cleanly with `-Wl,-z,text -Wl,-z,defs`.

| Operation | i386 syscall | Notes |
| --- | --- | --- |
| `open` | `5` | `O_RDWR \| O_CREAT \| O_CLOEXEC`, mode `0644` |
| `close` | `6` | |
| `pread64` / `pwrite64` | `180` / `181` | offset split into low/high dword |
| `fcntl64` | `221` | `F_OFD_SETLK` (`37`) / `F_OFD_GETLK` (`36`) with 24-byte `struct flock64` |
| `clock_gettime64` | `403` | `CLOCK_MONOTONIC` / `CLOCK_REALTIME`, 64-bit seconds/nanoseconds |
| `nanosleep` | `162` | poll sleeps capped at 2 ms by `acquire_labeled` |
| `getpid` | `20` | |

`F_OFD_SETLK` on i386 needs the 64-bit-offset `struct flock64` layout (24 bytes:
`l_type` +0, `l_whence` +2, `l_start` +4, `l_len` +12, `l_pid` +20). OFD locks are
released automatically when the last descriptor referencing the open file description
closes, including upon process death.

### `win32_x86` (Windows, COFF/PE32)

The module declares KERNEL32 imports with explicit `stdcall` byte counts via
`dll_import`; link the COFF object against a Windows x86 import library
(`kernel32.lib`). Exports use cdecl plain names in a `.def` file or `/EXPORT:_name`
directives generated by `sapphire export --dllexport`.

| KERNEL32 function | Use |
| --- | --- |
| `CreateFileA`, `CloseHandle` | non-inheritable (`NULL` security attributes), read/write sharing |
| `ReadFile`, `WriteFile` | positioned I/O through 20-byte `OVERLAPPED` |
| `LockFileEx`, `UnlockFileEx` | `LOCKFILE_EXCLUSIVE_LOCK \| LOCKFILE_FAIL_IMMEDIATELY` on bytes `0..0` and `8..8` |
| `GetLastError` | only `ERROR_LOCK_VIOLATION` (33) -> `BUSY`; other probe read failures propagate as `ERR_IO` |
| `GetCurrentProcessId` | owner PID |
| `GetSystemTimePreciseAsFileTime` | UTC Unix epoch nanoseconds |
| `QueryPerformanceCounter`, `QueryPerformanceFrequency` | monotonic deadline clock |
| `Sleep` | bounded poll sleep (ceil ns / 1 ms, capped at the poll interval) |

The Windows diagnostic probe uses a nonmutating mandatory-lock `ReadFile` of one byte at
the probed offset. On native Windows an exclusive byte-range lock makes that read fail
with `ERROR_LOCK_VIOLATION` -> `BUSY`; any unrelated failure such as
`ERROR_INVALID_HANDLE` is propagated as `ERR_IO` rather than being misreported as busy
or free. Wine does not enforce mandatory reads, so execute the Windows holder suite on
a native Windows host/VM.

Both monotonic clock backends are checked. Linux `clock_gettime64` failure returns
`ERR_IO` to `acquire`/`acquire_labeled`. Windows checks the `QueryPerformanceCounter`
and `QueryPerformanceFrequency` return values (and rejects a zero frequency), and
handles the full 64-bit QPF without truncation through `_udiv64_64` (fast 32-bit
divisor path, full 64-bit long-division fallback). Clock failures during a bounded wait
propagate `ERR_IO` instead of hanging or retrying forever.

## Bounded Waits

`acquire`/`acquire_labeled` try once immediately. With `timeout_ns == 0` that is the
entire operation and no monotonic clock call is needed. Otherwise the deadline is
`clock_monotonic_ns() + timeout_ns` (saturating to `UINT64_MAX` on unsigned overflow);
a clock API failure returns `ERR_IO`. Each retry sleeps at most `POLL_NS` (2 ms) when
time remains, then **re-reads the monotonic clock and rejects before retrying** if the
deadline has passed. A waiter suspended past its deadline therefore returns `BUSY`
instead of acquiring late.

## Building Shared Libraries

Linux (`sysv_x86`):

```sh
./sapphire export -t sysv_x86 \
  std/i386/lock.asm::open,try,try_labeled,acquire,acquire_labeled,release,close,holder \
  --header lock32.h -o lock32.o
gcc -m32 -shared -Wl,-z,text -Wl,-z,defs lock32.o -o libsap_lock32.so
```

Windows (`win32_x86`):

```sh
./sapphire export -t win32_x86 \
  std/i386/lock.asm::open,try,try_labeled,acquire,acquire_labeled,release,close,holder \
  --def lock32.def --dllexport -o lock32.obj
llvm-dlltool -k -m i386 -d kernel32.def -l kernel32.lib
lld-link /dll /machine:x86 /noentry /out:lock32.dll lock32.obj kernel32.lib
```

`kernel32.def` must list the decorated x86 names (`CreateFileA@28`, `CloseHandle@4`,
`ReadFile@20`, `WriteFile@20`, `LockFileEx@24`, `UnlockFileEx@20`,
`GetLastError@0`, `GetCurrentProcessId@0`, `GetSystemTimePreciseAsFileTime@4`,
`QueryPerformanceCounter@4`, `QueryPerformanceFrequency@4`, `Sleep@4`).

## Tests and Windows Lab Staging

`tests/test_i386_lock.sh` verifies:

1. 0-byte import (0-byte flat on `sysv_x86`; no sections/code on `win32_x86` COFF).
2. Direct `--check-unemitted --contracts --lint --fmt --pin-safe` gate on both targets.
3. Exported ELF32 PIC object (no relocations), generated C99 header, and COFF i386
   object/`.def` plain export names.
4. Linux runtime with `tests/fixtures/i386/lock/linux_caller.c` compiled with
   `gcc -m32` (required when `CI_GROUP=core`): negative/state checks, close-on-exec,
   bounded timeout, paused-waiter deadline regression, release clear-failure marker
   protocol (seccomp `pwrite64` injection), clock-failure propagation (seccomp
   `clock_gettime64` injection), cross-process holder/crash release both directions
   against the 64-bit `tests/fixtures/lock/linux.asm` fixture, graceful cross-arch
   handoff, and a mixed 32/64-bit contention counter (200 increments).
5. Windows PE32 `lock32.dll` and the freestanding PE caller
   `tests/fixtures/i386/lock/windows_caller.c` (no CRT/compiler runtime imports),
   including invalid-handle probe failure propagation.

## Native verification

Run `bash tests/test_i386_lock.sh` for the module checks and Linux C caller.
`bash tests/windows/stage.sh` builds the Win32 DLL and caller under
`build/windows/i386-lock/`. Copy the entire `build/windows` directory to
Windows and run `run.ps1` from there to exercise the native suite.
