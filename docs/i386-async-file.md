# i386 asynchronous file jobs

`std/i386/async_file.asm` implements the `std/os/async_file.asm` job API for loaded 32-bit x86 libraries:

- ELF32 System V `sysv_x86`, PIC-safe shared objects (`-Wl,-z,text`)
- COFF `win32_x86`, linked into a PE32 DLL

Import emits no `.text`. The caller exports selected API symbols with `sapphire export`; the module itself contains no executable startup or writable globals.

## C API

The public `AsyncFileJob` is caller-owned, 32 bytes and 4-byte aligned:

```c
typedef struct {
    uint32_t op;
    int32_t  state;
    int32_t  kind;
    int32_t  result;
    uint32_t data;
    uint32_t length;
    uint32_t capacity;
    uint32_t _rsv;
} AsyncFileJob;
```

All functions are cdecl. Canonical names are `init`, `read_start`, `write_start`, `copy_start`, `poll`, `wait`, `release`, and `abandon`. `start_read`, `start_write`, and `start_copy` are exported aliases/wrappers.

Pointers and `usize` values are 32-bit. The result fits in EAX. The timeout remains a 64-bit value:

```c
int32_t wait(AsyncFileJob *job, uint64_t timeout_ns);
```

On i386 cdecl this is the same 12-byte incoming stack footprint: one 32-bit job pointer followed by the little-endian low/high words of the 64-bit budget. `0,0` polls without sleeping; `0xffffffff,0xffffffff` waits forever. Result/status values remain signed: `wait` and `poll` return `1` on completion, `wait` returns `0` on timeout, and a running `poll` returns `0`.

## Ownership

Initialize each job once, use a single caller at a time for that job, and call `release` before reuse. Different jobs can run concurrently.

A successful start copies every caller path and, for writes, the complete payload into operation-owned heap storage before returning. The worker never accesses the caller's path, payload, stack, or `AsyncFileJob` after acceptance.

`release` on a running operation marks it abandoned and returns immediately. The caller may unmap or recycle its `AsyncFileJob`; the worker later closes descriptors/handles and frees all operation-owned paths, payload, read result, scratch file, synchronization objects, and operation storage. A completed operation remains owned by the caller's job until `release`; `data` is valid only until then.

The library's mapped code must remain loaded until every abandoned worker has completed. `release` intentionally has no caller-visible join handle after abandonment, so a loader must keep the DLL/DSO reference alive (or defer unload at the application level); unloading code while an owned worker is executing is unsafe.

Copy writes an exclusively-created sibling `destination.aftmp-XXXXXXXX`, closes it, then atomically renames it over the destination. Failed copies preserve the old destination and remove their own scratch file. An existing scratch file is left untouched.

The Linux implementation uses owned pthread/libc workers and is PIC-safe through PLT and explicit GOT/`gotoff` addressing. Windows uses `CreateThread`, critical sections/events, and Win32 file APIs through COFF `dll_import` symbols. No system calls are issued directly and no production C implementation is used.

## Differences from `std/os/async_file.asm`

- Job fields are `u32`/`i32` rather than the 64-bit module's pointer/`usize`/`i64` fields; `AsyncFileJob.SIZE` is 32 instead of 64.
- `wait(job, timeout_ns)` takes two C arguments. Only its machine representation splits the budget into two words.
- Results and byte counts are signed/unsigned 32-bit and therefore cannot represent files larger than `INT32_MAX` in the signed `result` field. A request may still fail with `ERR_NOSPACE`; use multiple bounded jobs for larger files.
- Linux finite waits use `clock_gettime(CLOCK_MONOTONIC)`. Windows uses `GetTickCount` but accumulates 32-bit wrap intervals into 64-bit monotonic nanoseconds. Linux rechecks the deadline after each millisecond sleep. Windows rounds up to the next millisecond when waiting on the completion event.
- No Darwin i386 target exists in this module.

## Build and stage

From the repository root:

```sh
make
bash tests/test_i386_async_file.sh

./sapphire export -t sysv_x86 \
  'std/i386/async_file.asm::init,read_start,write_start,copy_start,poll,wait,release,abandon,start_read,start_write,start_copy' \
  -o async_file.o
gcc -m32 -shared -pthread async_file.o -Wl,-z,text -Wl,-z,defs -o libasync-file.so

./sapphire export -t win32_x86 --def async_file.def \
  'std/i386/async_file.asm::init,read_start,write_start,copy_start,poll,wait,release,abandon,start_read,start_write,start_copy' \
  -o async_file.obj
i686-w64-mingw32-gcc -shared async_file.obj async_file.def -o async-file.dll
```

For a native PE32 VM run, set `SAPPHIRE_WINDOWS_STAGE` to the host Windows-shared directory. `tests/test_i386_async_file.sh` stages only `async_file32.dll` and `async_file_caller.exe` under `$SAPPHIRE_WINDOWS_STAGE/i386-async`. The test script does not invoke or configure a VM. A lab runner can copy that directory to `C:\Sapphire`, enter `C:\Sapphire\i386-async`, run `async_file_caller.exe`, and propagate a nonzero exit code.

## Verification notes

The Linux test links a textrel-free ELF32 PIC object and runs it from a 32-bit C loader. It checks large read growth, exact and undersized limits, whole-file writes/copies, caller-buffer ownership, `PROT_NONE` caller pages, timeout, abandonment, aliases, and COFF imports. Both i386 targets require all contracts to pass. The Linux checks also verify call-site alignment and that the external calls use PLT relocations with explicit callback contracts.
