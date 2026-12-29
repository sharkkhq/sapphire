# Defogger

Follow a build from source to instructions, then compare what the binary contains with what a trace recorded. The same debugger handles CPU code, GPU packets and shader disassembly. Start offline: no process attachment or GPU is needed.

## Inspect a program you built

From the repository root on Linux x86-64:

```sh
make defogger
./sapphire build --debug tests/fixtures/qualification/fold.hydro -o fold
./defogger info ./fold summary
./defogger disas ./fold _start 4
```

Check the JSON summary for `ELF64`, `x86_64` and the entry address. The second query returns four instructions at `_start`, before [the Hydro program](../../tests/fixtures/qualification/fold.hydro) runs. `--debug` also writes `fold.defogger`; keep that [source map](../../docs/defogger/defogger-format.md) with its exact binary. An entry symbol alone does not imply source information was loaded.

## Choose your next observation

| Question | Start here |
| --- | --- |
| Which path leads here? | `./defogger cfg ./fold _start` or `./defogger tui ./fold` for the [terminal interface](../../docs/defogger/tui.md) |
| What actually ran? | `chmod +x fold && ./defogger run ./fold` on Linux x86-64 with tracing permitted; see [record and replay](../../docs/defogger/record-replay.md) and [KTR events](../../docs/defogger/ktr-format.md) |
| Which mappings grew? | [Memory snapshots and diffs](../../docs/defogger/memory.md) and [allocation tracking](../../docs/defogger/allocation.md) |
| What did the GPU receive? | [Packet fixtures](../../tests/defogger/fixtures/packets/), [shader decoders](arch/gpu/README.md) and [GPU debugging](../../docs/defogger/gpu.md) |
| How do I automate an inspection? | `./defogger --help` for commands, [Kscript](../../docs/defogger/kscript.md) for predicates, `./defogger serve --mcp` for a stdio client |

Live GPU work is opt-in. Read the [hardware safety rules](AGENTS.md) before capture. Never run unfrozen SPM/SQTT capture on a display GPU or force-kill a live KFD trap session.

## Extend the debugger

[main.asm](main.asm) is the executable root. [host.asm](host.asm) selects host capabilities; [commands](commands/) handles live operations and the [workbench](wb/) handles portable analysis. See the [x86](arch/x86/README.md) and [A64](arch/a64/README.md) harnesses for instruction-level tests.

Run `make advise-defogger` for cross-profile checks or `make test-defogger` for the debugger suite. A cross-build is not a native run; see [Windows debugging](../../docs/defogger/windows-debug.md) for platform-specific behavior.
