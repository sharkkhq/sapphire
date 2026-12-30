# Debugging a 32-bit program on Windows x64

With a local program you own, use `defogger.exe attach PID maps` for a
read-only view. This preserves the non-suspending observer. To attach as a
debugger, choose the explicit mode **before** the PID:

```text
defogger.exe attach --debug PID
```

The process must be a live WOW64 process accessible with the caller's existing
permissions. This command can pause every target thread. It uses the same
`defogger.exe` that provides the workbench and observer.

Enter one command per line. Addresses and thread IDs can be decimal or
`0x`-prefixed. Use the current process addresses; ASLR can change them on the
next launch.

| Command | Effect |
| --- | --- |
| `threads` | List thread IDs. `*` marks the selected thread. |
| `thread TID` | Select a thread for `bt`. |
| `bt` | Show the selected thread's PC, callers, and available `module+0xOFFSET` labels. Stack-scan candidates are marked `[guess]`. |
| `help` | List commands and arguments. |
| `break ADDRESS` | Set a software execution breakpoint at an instruction boundary. |
| `hbreak ADDRESS` | Set a hardware execution breakpoint. |
| `watch ADDRESS SIZE` | Stop after a write to an aligned 1-, 2- or 4-byte location. |
| `delete ADDRESS` | Remove the software breakpoint, or the hardware execution breakpoint if there is no software breakpoint there. |
| `delete-watch ADDRESS 1` | Remove a write watchpoint. The final argument is the write access code. |
| `wait MS` | Report `stop KIND thread TID address ADDRESS` or `timeout` after the specified milliseconds. |
| `continue` | Resume the stopped event and rearm a software breakpoint after executing the original instruction. |
| `detach` or `quit` | Restore owned changes, detach, and exit. |

The debugger starts with the application running. A stop stays pending until
continued or detached. Hardware breakpoints and watches share four processor
slots. Defogger skips slots already enabled by the application and applies
its own settings to newly created threads. Mistyped commands print an error
and keep the session and thread selection. A failed OS mutation still ends
the session through cleanup. EOF and normal shutdown use the same restoration
path as `detach`. On console close, the control handler waits for the main
debug loop to finish cleanup. Windows can still enforce its shutdown deadline.
Force-killing the debugger can leave modified code in the target.

At an execution stop on a function's first instruction, `bt` checks the
return PC at ESP before following EBP. It reads the committed stack region in
chunks and checks executable candidate addresses against the i386 decoder.
When a frame pointer is absent, a plausible call site can be stale, so treat
`[guess]` rows as clues. Labels use validated WOW64 loader names and offsets
relative to each module's image base. Unresolved frames keep the raw PC.

## Tracking allocations in a running WOW64 program

Start `defogger.exe attach --debug PID` on a local program you own. For
address-space pressure, begin with the less frequent VM calls:

```text
allocation min 65536
allocation depth 3
allocation fail log
allocation start vm
allocation report
allocation stop
```

The calls run while the debugger waits for commands. `allocation report`
sorts live groups by requested bytes descending (ties in first-seen order).
The key is the first caller PC outside Windows runtime DLLs (ntdll, kernel32,
kernelbase, CRT and vcruntime). Repeat `allocation skip MODULE.dll` before
starting to exclude additional basenames, case-insensitively. Reset clears
the list. `via` shows a representative path, not part of the key. Unresolved
PCs retain raw addresses; all-skipped paths share `unknown`. Offsets use the
current WOW64 image list. `NtAllocateVirtualMemoryEx` and mapped files are
not tracked, so totals need not match virtual size.
The default depth is one; try `allocation depth 8` for VM wrappers. Greater depths follow validated frame pointers;
optimized code can truncate a path. `pending` counts calls still executing,
`failures` counts failed allocation requests, and `dropped` flags incomplete
observations. The default minimum is zero. Configure minimum size and depth
before starting a window. A successful start clears the previous report;
`allocation stop` retains it, and `allocation reset` releases storage and
restores default options.

- **`allocation start vm`** (also `allocation start`) tracks local-process
  `NtAllocateVirtualMemory` and `NtFreeVirtualMemory` calls using the standard
  current-process pseudo-handle. It counts requested reservation bytes,
  including new allocations made with a null base. Committing an already
  reserved range does not increase the total. Decommit preserves it until
  `MEM_RELEASE`. Explicit process handles and calls made by other processes
  are excluded. These figures can differ from page-rounded map totals.
- **`allocation start heap`** tracks `RtlAllocateHeap`, `RtlReAllocateHeap`,
  and `RtlFreeHeap`. A failed reallocation preserves the old record. A
  successful shrink below the minimum retires it. A thread's outermost
  request is tracked so calls internal to a reallocation do not double count.
- **`allocation fail stop`** (default) and **`allocation fail log`** both
  report the requested size and a backtrace. In stop mode, use `wait MS` to
  observe the stop and `continue` to resume. Log mode resumes automatically.

The debugger resolves the selected exports in the running 32-bit `ntdll.dll`.
It uses hardware execution slots for entry and a separate per-thread return
slot, and checks the post-return ESP including stdcall argument cleanup. VM
mode needs three free slots and heap mode needs four. The profiler makes no
code writes. Every entry still incurs a debug event. Small untracked requests
avoid return events, and calls to free an unknown block do likewise. On a
local Windows 11 KVM test, 512 tracked 1 KiB heap allocations split between
two workers took 33–41 ms including the command round trip. Measure your
own workload before using heap mode for extended sessions.

## Verification

`bash tests/defogger/test_issue308.sh OUT` cross-builds the production PE,
checks generated sources, and stages the owned 32-bit test programs. On x64
Windows, run `test_windows_debug.ps1` from `OUT` in PowerShell. The test
requires continued execution of the same child after cleanup, including calls
on its workers. It checks exact direct callers, a frameless chain and a real
`WM_CLOSE` on a dedicated hidden console. The native runner in `tests/windows` tests the executable
extracted from the checksummed ZIP.
