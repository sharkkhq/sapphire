# Asynchronous File Jobs (`std/os/async_file.asm`)

Issue #292: whole-file `read`, `write`, and `copy` operations that run on worker
threads so a slow or stuck disk never freezes a single-threaded main loop. The
module is portable across all six ABI profiles, emits **0 bytes on import**, has
zero hidden mutable globals, and is pin-safe (`r15` / `x28`).

## Public API

All routines take at most four GP arguments and live in `std/os/async_file.asm`.

```sapphire
import "std/os/async_file.asm" as af

af.init(job)                                      // zero an idle AsyncFileJob
af.read_start(job, path, max_bytes) -> i64         // max_bytes == 0 => whole file
af.write_start(job, path, src, len) -> i64
af.copy_start(job, src_path, dst_path) -> i64
af.poll(job) -> i64                                // 0=running, 1=done, <0 invalid
af.wait(job, timeout_ns) -> i64                    // 1=done, 0=timeout, <0 invalid
af.release(job) -> i64                             // join+free if done; abandon if running
af.abandon(job) -> i64                             // explicit alias of release
```

Aliases `start_read`, `start_write`, and `start_copy` mirror `read_start`,
`write_start`, and `copy_start`. `wait` accepts `WAIT_FOREVER`
(`0xffffffffffffffff`) for an unbounded wait; `0` is a non-blocking poll.

### `AsyncFileJob` (64 bytes, caller-owned)

| Offset | Field | Meaning |
|---:|---|---|
| 0 | `op` | Internal operation pointer; `0` means idle/released. |
| 8 | `state` | `STATE_IDLE` (0), `STATE_RUNNING` (1), `STATE_DONE` (2). |
| 12 | `kind` | `KIND_READ` (1), `KIND_WRITE` (2), `KIND_COPY` (3). |
| 16 | `result` | Bytes read/written/copied, or a negative error. |
| 24 | `data` | Operation-owned read result buffer (`READ` only). |
| 32 | `length` | Valid bytes in `data`, or byte count for write/copy. |
| 40 | `capacity` | Allocated capacity of `data` (page-rounded). |
| 48 | `thr_procs` | Optional `AsyncFileDarwinProcs*` (24-byte create/join/detach table) on macOS; ignored elsewhere. |
| 56 | `_rsv` | Reserved. |

`poll`/`wait` copy the completed result descriptor into the caller's job. For
`READ`, `data` points to operation-owned memory valid until `release`. For
`WRITE`/`COPY`, `data` is `0` and `result`/`length` report the byte count.
A negative `result` means failure (I/O errors propagate from `std/os/fs` as
`-errno` on Linux/Darwin or `-1` on Windows; portable validation errors use
`ERR_INVALID` (-1000), `ERR_NOMEM` (-1001), `ERR_SPAWN` (-1002),
`ERR_BUSY` (-1003), `ERR_NOSPACE` (-1004), `ERR_IO` (-1005), and
`ERR_EXISTS` (-1006)).

## Ownership & Safe Abandonment

- `read_start`, `write_start`, and `copy_start` **copy every path and write
  payload into operation-owned page mappings before returning**. The caller may
  mutate or free path/payload buffers immediately after a successful start.
- The worker thread dereferences only its internal operation mapping. It never
  touches the caller's `AsyncFileJob`, path buffers, payload buffers, or stack.
- `release(job)` on a running job marks the operation abandoned and returns
  immediately. The caller may free or unmap the `AsyncFileJob` memory right
  away; the worker still owns all operation state.
- On late completion of an abandoned job the worker closes every file handle,
  frees all operation-owned path/payload/result mappings, and cleans up its
  thread resources:
  - **Linux**: blocks all signals on the old stack, clears
    `CLONE_CHILD_CLEARTID` via `set_tid_address(NULL)` before unmapping, switches
    to the operation page as a temporary cleanup stack, unmaps the old thread
    stack and operation page, and exits with `SYS_EXIT` without touching either
    unmapped stack.
  - **Windows**: closes its own thread handle and frees the operation page.
  - **macOS**: calls the validated `pthread_detach` callback copied into the
    operation, frees the operation page, and returns from the detached pthread.
    There is **no synchronous fallback**: `thr_procs` must point to a valid
    24-byte `AsyncFileDarwinProcs` (`pthread_create`, `pthread_join`,
    `pthread_detach`); missing or null callbacks fail start with `ERR_SPAWN`.
    Callbacks are copied into the operation before returning, so caller memory
    may be freed immediately after a successful start.
- `release(job)` on a completed job joins the worker, frees all owned mappings,
  and clears the job. If the join fails, `release` returns the join error and
  **retains** the live operation mapping, ownership, and handles so the caller
  can retry; it never frees on a failed join. `release` on an idle/released job
  is a no-op returning 0.
- Caller-side job methods are **sole-caller serialized**: use one owner thread
  for `start`/`poll`/`wait`/`release` on a given `AsyncFileJob`. Distinct jobs
  may run concurrently. Startup cost per job is one 4 KiB operation mapping,
  copied path/payload mappings, a 64 KiB stack mapping + thread on Linux (OS
  stack on Win64, pthread on Darwin), and for copy an exclusive sibling scratch
  file plus atomic rename on success.

## Copy Safety & I/O Details

- `copy_start` never truncates the destination directly. It builds an exclusive
  sibling scratch path (`dest.aftmp-<16 hex>`), retries with a fresh suffix on
  `ERR_EXISTS`, copies source to scratch, propagates delayed destination close
  errors before any replacement, then atomically renames scratch over the
  destination. Same-file, hardlink, and symlink destinations therefore preserve
  the source contents, and scratch files are removed on every failure path.
- Path and payload copies use 8-byte bulk copies; copy data moves in 64 KiB
  buffers. Windows `ReadFile`/`WriteFile` requests are additionally capped at
  1 GiB (`IO_CHUNK_MAX`) so >4 GiB payloads are split into sane DWORD chunks.

## Composability

`std/os/async_file.asm` reuses `std/os/{fs,thread,sync,vm,time}.asm` and
`std/atomic.asm`. For convenience it exposes composable regions:

- `all_text` — emits all dependency text plus async_file text (includes
  `sync.futex_text` on Win64).
- `pe_iat`, `pe_idt`, `pe_rdata` — emit all Win64 PE import regions.

```sapphire
import "std/os/async_file.asm" as af
emit af.all_text
// Win64 PE executables also emit:
emit af.pe_iat
emit af.pe_idt
emit af.pe_rdata
```

## Stuck-Disk Test Helpers

- **Linux/macOS**: create a FIFO with `mkfifo path` and start a read job on it
  with no writer. The job blocks in `open`/`read`; `wait` times out, `abandon`
  returns immediately, and opening/writing/closing the FIFO later drives late
  completion and cleanup.
- **Windows**: use a named pipe that nobody writes to until after the job is
  abandoned. The supplied fixture and runner do this with a delayed PowerShell
  `NamedPipeServerStream` writer.

## Verification

```bash
# Full targeted suite: 6-ABI import/check/proofs, sysv_x64 + aapcs64 runtime,
# negative tests, protected caller memory, >64 KiB remap, FIFO abandon race,
# fd cleanup, and Win64 PE fixture build.
bash tests/test_std_os_async_file.sh
```

### Windows PE fixture

```bash
./sapphire build --target win64_x64 tests/fixtures/async_file_win64.asm -o async_file_win64.exe
powershell -NoProfile -File tests/fixtures/run_async_file_win64.ps1 -Exe .\async_file_win64.exe
```

The runner creates a temporary directory and a unique named pipe before
starting the child. It waits for the pipe connection before delaying the write
and checks that the child succeeds and the copied bytes match. It exercises
read/write/copy, same-file copy preservation, negative validation, caller-page
protection, caller payload free after start, 150000-byte result remap,
`ERR_NOSPACE`, missing-file error, poll/wait timeout, busy rejection, abandon,
and named-pipe late completion.
