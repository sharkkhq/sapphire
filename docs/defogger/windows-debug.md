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
| `bt` | Show the selected thread's current PC and walk its 32-bit EBP chain. Optimized code without frame pointers can yield a partial trace. |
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
its own settings to newly created threads. A command error ends the session
with a nonzero status. EOF and normal shutdown use the same restoration path
as `detach`. Avoid forcibly killing the debugger: OS cleanup alone cannot
restore a byte modified in another process. An incomplete restoration is
reported as an error.

## Verification

`bash tests/defogger/test_issue308.sh OUT` cross-builds the production PE,
checks generated sources, and stages the owned 32-bit test programs. On x64
Windows, run `test_windows_debug.ps1` from `OUT` in PowerShell. The test
requires continued execution of the same child after cleanup, including calls
on its workers. The full native runner in `tests/windows` tests the executable
extracted from the checksummed ZIP.
