# Linux allocation tracking

The Linux x86-64 live debugger can measure calls made by an owned x86-64 or
32-bit x86 program between two stops. It groups outstanding allocations by
caller return address. Each row shows a count and the sum of requested bytes.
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
`release_block` and `finish_window` are defined in this executable:

```text
run ./server
break finish_window
allocation add alloc allocate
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
- `allocation fail stop` (default) prints a native backtrace and stops when
  a call fails. `allocation fail log` prints it and continues.

Argument indexes start at zero and default to zero. The 64-bit System V
backend reads register arguments 0–5. The 32-bit backend reads cdecl stack
slots. Use an endpoint matching that calling convention. Native Windows
allocation profiling is not included.

## Lifetime and limits

`allocation start` clears the previous counters and live set only after
arming succeeds. `allocation stop` removes tracker-owned breakpoints and
clears pending calls. Endpoints can be reused in the same address space.
Detach, target exit and exec invalidate the resolved addresses; configure
new endpoints before starting another window. The report remains readable
until the next successful start or `allocation reset`, which also frees the
tracker's storage.

The tracker records every observed call. Breakpoint stops can affect timing.
The live and caller indexes grow with demand. Endpoint and return-site probes
share the debugger's software breakpoint pool. A collision at startup rolls
back the tracker probes and preserves existing user breakpoints. Calls with
unreadable arguments or unavailable return sites increment `dropped`. Check
`storage_errors` as well; either counter being nonzero means the totals may
be incomplete. `pending` counts calls that have entered but have yet to return.
