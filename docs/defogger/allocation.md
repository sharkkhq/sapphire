# Linux allocation tracking

The Linux x86-64 live debugger can measure calls made by an owned x86-64 or
32-bit x86 program between two stops. It groups outstanding allocations by
caller return address. Each row shows a count, the sum of requested bytes, and
the caller's cached `module+offset` identity, sorted by descending bytes.
Allocations that predate the observation window are unknown.

## Run a measurement

Use `./defogger live -m server.map` with a Sapphire symbol map. For a stripped
ELF executable with exported functions, you can make a map from its dynamic
exports without source code:

```sh
{
    echo '## Symbols'
    nm -D -n --defined-only ./server | awk '$2 == "T" {print "0x" $1, $3}'
    echo '## End'
} > server.map
./defogger live -m server.map
```

At the prompt, start or attach to the target. For example, if `allocate`,
`reallocate`, `allocate_zeroed`, `release_block` and `finish_window` are
defined in this executable:

```text
run ./server
break finish_window
allocation add alloc allocate
allocation add realloc reallocate
allocation add calloc allocate_zeroed
allocation add free release_block
allocation fail log
allocation start
c
allocation stop
allocation report
```

`attach PID` works for an already running target. Use a numeric live address
such as `allocation add alloc 0x8049320` for code without a map. The normal
breakpoint resolver also accepts loaded PE module expressions. ELF names
require a map or a provenance sidecar. For a function imported from a shared
object, give its runtime address; the executable's load bias applies to names
in its own link-time map. Defogger does not enumerate dynamic exports in
other loaded ELF objects.

## Report and caller identity

Each report row has the form:

```text
caller=0x401252 (server+0x1252) count=1 bytes=48
```

The `module+offset` identity uses the module's basename and the file offset
from `/proc/PID/maps`, matching the fallback identity in failure backtraces.
Defogger caches the identity when a caller is first seen while the target is
mapped, so `allocation report` still shows `module+offset` after the target
exits, detaches, or is replaced. New callers revalidate `/proc/PID/maps`, so a
`dlclose` followed by a new image mapped at the same address reports the new
module; allocations from an already-known caller reuse its cached identity
without reparsing maps on every entry. Module basenames are interned once, so
repeated alloc/free cycles and repeated failures do not accumulate name
storage. Rows are ordered by descending byte total using an `O(n log n)`
index heapsort; ties are ordered by caller address. Totals and requested sizes
are 128-bit decimal values, so large or overflowing `calloc` products do not
wrap. If adding a record would overflow a caller's 128-bit byte total, the
existing totals are preserved, the record is dropped, `dropped` is incremented,
and an overflow line is printed.

## Endpoints and failure policy

- `allocation add alloc EXPR [arg=N]` records the returned pointer and request
  size. A null result is a failure. A later allocation at the same address
  supersedes the previous entry.
- `allocation add free EXPR [arg=N]` forgets the pointer passed to the call.
- `allocation add reserve EXPR [arg=N] [fail=map_failed]` records a pointer
  like `alloc`. Use `arg=1 fail=map_failed` for a function with an `mmap`-like
  length argument and a `-1` failure sentinel.
- `allocation add commit EXPR [fail=nonzero]` monitors a status result without
  adding a live object. `fail=zero` and `fail=map_failed` are also available.
- `allocation add realloc EXPR [arg=N]` reads the old pointer from argument `N`
  and the requested size from argument `N+1` (defaults `0` and `1`). On
  success it removes the old pointer and records the returned pointer with the
  new size, whether `realloc` moved the block or returned the same address. A
  moving `realloc` removes the old address only when it still holds the live
  generation recorded at entry, so a pointer freed and reused during the call
  keeps its new generation. A `realloc` with a non-null old pointer and a zero
  size that returns `NULL` follows glibc semantics: it is treated as a
  successful free, not a failure, including when zero is below the configured
  minimum. On other failures the old block remains live with its previous size
  and the failure line reports the requested bytes.
- `allocation add calloc EXPR [arg=N]` reads the element count from argument
  `N` and element size from argument `N+1` (defaults `0` and `1`) and records
  their full 128-bit product. Multiplication overflow is retained rather than
  truncated; a failed call reports the exact requested bytes, including values
  above 64 bits.
- `allocation fail stop` (default) prints a native backtrace and stops when
  a call fails. `allocation fail log` prints it and continues. The failure line
  includes the caller address, cached identity when available, and `bytes=N`
  with the requested size.

Argument indexes start at zero and default to zero. The 64-bit System V
backend reads register arguments 0–5, so paired `realloc` and `calloc`
endpoints accept `arg=0` through `arg=4` on 64-bit targets. The 32-bit backend
reads cdecl stack slots. Use an endpoint matching that calling convention.
Native Windows allocation profiling is not included.

## Minimum size

`allocation min BYTES` sets the smallest requested allocation size to track
(default `0`, accepting every size). Requests below the threshold are not
captured: for `alloc`, `reserve`, `calloc`, and `realloc` below the threshold,
the tracker skips the return-site breakpoint and host storage, and below-min
failures are not reported. A `realloc` that shrinks a currently tracked block
below the threshold still removes the old block on success; on failure the old
block survives unchanged. A below-min `realloc(non-null, 0)` still removes the
tracked old block because the zero-size free is treated as success. `free` and
`commit` are unaffected. Minimum values and `arg=` indexes that do not fit in
64 bits (including decimal `18446744073709551616` and hexadecimal
`0x10000000000000000`) are rejected before changing configuration. The setting
is locked while tracking is active, persists across `start`/`stop` windows,
and returns to `0` after `allocation reset`.

## Cost

Every tracked call stops all target threads at the entry breakpoint and again
at the return-site breakpoint. On an AMD Ryzen 9 7950X running Linux
7.3.8-4-omarchy, the checked-in `tests/defogger/fixtures/cpu/alloc_cost.c`
fixture (10,000 calls to a 32-byte allocator, median of three runs of
`tests/defogger/test_alloc_track_cost.sh`) measured:

- untracked run: `0.0009–0.0010 s`
- tracked with two stops per call: `0.28–0.31 s`, about `28–31 µs/call`
  (roughly `14–15 µs` per all-stop breakpoint stop plus bookkeeping)
- tracked with `allocation min 64` (entry stop only, 32-byte calls skipped):
  `0.17–0.19 s`, about `17–19 µs/call`

The minimum filter removes the return stop and storage for small calls, but
the entry breakpoint still stops all threads to read the size argument. Cost
scales with the number of observed calls and with the number of threads that
must be stopped; use `allocation min` to exclude small allocations from a busy
allocator.

## Interrupts and terminal closure

For a target attached by PID, Defogger handles SIGINT (Ctrl-C), SIGTERM and
SIGHUP by leaving the command loop, stopping the target threads, restoring
owned probes and detaching. The same process continues running. A program
launched by Defogger is instead terminated and reaped. An interrupted
session exits with 128 plus the signal number. These paths cannot run after
SIGKILL, a power loss or an unrecoverable OS error. Use `allocation stop`
and `detach` when performing an orderly shutdown.

## Lifetime and limits

`allocation start` clears the previous counters and live set only after
arming succeeds. `allocation stop` removes tracker-owned breakpoints and
clears pending calls. Endpoints can be reused in the same address space.
Detach, target exit and exec invalidate the resolved addresses; configure
new endpoints before starting another window. The report remains readable
until the next successful start or `allocation reset`, which also frees the
tracker's storage and cached caller identities.

The tracker records every observed call above the minimum. Breakpoint stops
can affect timing. The live and caller indexes grow with demand, and report
sorting allocates one temporary index array for the current caller count with
no fixed cap. Endpoint and return-site probes share the debugger's software
breakpoint pool. A collision at startup rolls back the tracker probes and
preserves existing user breakpoints. Calls with unreadable arguments or
unavailable return sites increment `dropped`. Check `storage_errors` as well;
either counter being nonzero means the totals may be incomplete. `pending`
counts calls that have entered but have yet to return.
