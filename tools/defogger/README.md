# Defogger — Sapphire debugger (pure assembly)

The plan is in [`docs/defogger/ROADMAP.md`](../../docs/defogger/ROADMAP.md) and the design in [`docs/defogger/architecture.md`](../../docs/defogger/architecture.md).

## Rules

- Everything that ships is Sapphire assembly: no libc, no C runtime, no dynamic loader. Use `std/` through `import` and `emit`.
- Every exported routine has a `contract` block, and `sapphire check --contracts` must report zero findings.
- Host-architecture code is selected with `if_arch`. Target ISA decoding is selected by data: an x86-64 host decodes every ISA.
- `core/`, `trace/`, `decode/`, `desc/` and `script/` make no OS calls. The caller supplies buffers and arenas.
- Unknown stays unknown. A decoder that hits an unsupported encoding reports it as unknown and never guesses.
- Tests: `tests/defogger/test_<module>.sh` (`set -euo pipefail`, scratch dir with EXIT cleanup). Deterministic, with no GPU or display access.
- Commits: small and frequent, with scoped subjects such as `defogger/ptrace: add PTRACE_SEIZE attach`.

## Build & Test

`tools/defogger/build.mk` is included by the root `Makefile`:

```sh
make defogger                              # Native host, Studio if Milotic is available
make defogger MILOTIC_DIR=/path/to/milotic # Link the GUI into the same executable
make defogger MILOTIC_DIR=                 # Offline console-only build
make defogger DEFOGGER_ABI=win64_x64       # build/defogger/win64_x64/defogger.exe
make advise-defogger
make test-defogger
```

### One executable per host

`defogger --version` prints the Sapphire version and a 12-digit Git commit
prefix embedded at build time. Make, release packaging and Windows staging
stamp the checked-out commit. For a source archive, set `DEFOGGER_COMMIT` to
its original commit when building. Direct assembly without a revision reports
`commit unknown`. `help`, `--help`, `help memory` and `memory --help` exit 0.

`defogger --help` lists the commands built into the image. The Linux x86-64,
Linux AArch64 and macOS arm64 builds share the workbench, `serve --mcp`,
remote protocol support and `hardware` commands. For example, use
`defogger hardware hw list` and `defogger hardware pcap capture.pcap`.
Linux x86-64 also includes the native `live`, `run`, `-e` and `--mcp` engine.
Desktop builds include `defogger gui FILE` with Milotic and the Studio assets.
These commands call linked entrypoints directly. The old `[tools] linux_live`
and `studio` paths no longer select programs. `sapphire` and `unown` remain
separate development tools for operations that invoke a compiler or solver.

Every production build assembles **`tools/defogger/main.asm`**. `host.asm`
selects modules at assembly time with `if_abi` and supplies their entrypoints
to the shared CLI. There is no platform launcher to install. Examples:

```sh
./sapphire build -t sysv_x64 tools/defogger/main.asm -o defogger
./sapphire build -t win64_x64 tools/defogger/main.asm -o defogger.exe
./sapphire build -t darwin_a64 --sign-macho tools/defogger/main.asm -o defogger
```

The host build matrix includes `sysv_x64`, `aapcs64`, `darwin_x64`,
`darwin_a64`, `win64_x64` and `win64_a64`. The Windows arm64 profile builds
with the portable CLI; native WOW64 inspection is selected on `win64_x64`.
The i386 object profiles are for libraries and debug targets. For a prepared
Milotic checkout, pass `-DDEFOGGER_STUDIO -I /path/to/milotic` on Linux or
macOS. Add `-DMILOTIC_BUNDLED_GLYF` if that checkout provides `font_glyf.asm`.
`make defogger` and `bash tools/build_release.sh --studio` detect this automatically.
The release script defaults to a pinned Milotic revision.

The Windows archive `sapphire-VERSION-windows-x86_64.zip` includes
`defogger.exe` and `SHA256SUMS`. Verify the ZIP against the release's
outer checksum file. After extraction, compare `(Get-FileHash .\defogger.exe -Algorithm SHA256).Hash`
with the hash in the extracted `SHA256SUMS`. No compiler or WSL is required.

### Native Windows workbench

`defogger.exe` also runs the shared workbench and `serve --mcp`.
Use `info`, `disas`, `context` and the other commands listed by `--help` on
Windows paths. The Linux live engine, Unix terminal renderer and Milotic
frontend are not part of this PE build.

The [interactive WOW64 debugger](../../docs/defogger/windows-debug.md) is
available only through `defogger.exe attach --debug PID` on x64 Windows.
Use `allocation start vm` or `allocation start heap` in that session to
measure live requests by module and caller. `allocation report` displays
outstanding blocks and bytes. See the debugger guide for the slot requirements
and filtering options.

### Read-only Windows attachment

On x64 Windows, run the native observer against a 32-bit program you own:

```text
defogger.exe attach PID maps
defogger.exe attach PID read ADDRESS LENGTH
defogger.exe attach PID
```

The last form reads `maps`, `read ADDRESS LENGTH`, `detach` or `quit` from
standard input. Decimal and `0x` hexadecimal numbers are accepted. One-shot
commands, EOF and detach close the process handle. The observer requests query,
read and synchronization rights. It does not change debug privileges, suspend
threads, install breakpoints or modify the target. `maps` walks the low 4 GiB
as `VirtualQueryEx` sees them, using ASCII `/proc/maps`-style rows with
`[image]`, `[mapped]`, `[private]`, `[reserved]` or `[free]` labels. When
read-only OS evidence is available it also emits the target's 32-bit loader
DLL path for unique image ranges, `[heap]` for registered PEB heap ranges, and
`[stack]` for ranges inside a thread's TEB stack bounds via a read-only
Toolhelp thread query. Unmatched or ambiguous images keep `[image]`, and
unmatched private mappings keep `[private]`. Memory can change while a command
runs. Check the exit status before using streamed output; discard a partial
result on read or query failure.

Build the native regression with `bash tests/defogger/test_issue297.sh DIR`,
then run `test_issue297.ps1` from `DIR` on x64 Windows. It creates its own PE32
child, verifies reads and rejected ranges, and checks the child still responds
after detach. `bash tests/defogger/test_issue308.sh DIR` similarly builds the
owned WOW64 maps fixture; `test_issue308.ps1` checks DLL paths, heap and worker
stack labels, the honest `[private]` and `[image]` fallbacks, and continued
execution after maps.

The same executable can compare and capture memory metadata natively:

```text
defogger.exe memory diff BEFORE AFTER [--address-space 2g|3g|4g] [--top N] [--show-unchanged]
defogger.exe memory snapshot PID OUT [--interval DURATION [--count N]]
defogger.exe memory interval PID OUT --interval DURATION [--count N]
```

`memory diff` shares the portable `memory.hydro` parser and report renderer and
produces the same output as host `defogger memory diff` on the same files.
`committed_net` and `reserved_net` separate committed and reserved changes.
`--top N` limits detail while preserving all per-kind totals. New Windows
snapshots include a 2 or 4 GiB policy when the PE header can be validated.
`memory snapshot` writes the same maps rows as `attach PID maps` and publishes
through atomic sibling replacement, preserving an existing destination on
failure. Intervals use monotonic timing, optional zero-based `{n}`/`{i}`/`%d`
path templates or `OUT`, `OUT.1`, ... suffixes, and unbounded `--count` values.
Ctrl-C cancels promptly, and target liveness is checked in every 50 ms wait
slice (including long intervals) and before publication. See
[`docs/defogger/memory.md`](../../docs/defogger/memory.md) for duration syntax,
naming, quoting, exit codes and bounds.

Build the native regressions with `bash tests/defogger/test_issue297.sh DIR`
and `bash tests/defogger/test_issue309.sh DIR309`, then run `test_issue297.ps1`
and `test_issue309.ps1` from their directories on x64 Windows. The first
verifies attachment and reads; the second cross-compares Windows and host diff
bytes, snapshots, atomic-preserve behavior, interval/count/liveness/Ctrl-Break
cancellation, quoting, and errors.

## CLI

```sh
./defogger [-g|--defogger <FILE>] [-d|--source-dir <DIR>] [-m|--map <FILE>] \
           [-l|--list <FILE>] [-x|--script <FILE>] [-e|--command <CMD>] [-h|--help]
```

### Linux allocation tracking

On Linux x86-64, the [allocation tracker](../../docs/defogger/allocation.md)
measures live bytes by caller in 32-bit and 64-bit x86 targets. Use `allocation min BYTES` to filter small requests. Configure
`alloc`, `free`, `realloc` or `calloc` endpoints after launch or attach, then use `allocation
start`, `allocation stop` and `allocation report`. `allocation fail stop|log`
selects the response to allocation, reserve and commit failures.

### Native Linux call stacks

At a stop, `backtrace` (alias `bt`) prints the selected thread's PC as `#0`,
then caller return addresses in stack order. For example:

```sh
./defogger -g ./demo.defogger -e 'run ./demo' -e 'break worker' -e c -e bt
```

Names come from `.defogger` or `--map`. Otherwise `module+0x…` gives the
mapping's file offset plus the displacement from its start, so the offset
survives relocation. Anonymous executable mappings use `[anonymous]`.

The walk uses EBP/RBP records and Sapphire frame metadata. It also scans
target words up to the end of the mapping containing ESP/RSP, including gaps
between frame records. `[guess]` marks a possible return address supported
only by a preceding `call` or only by a frame-pointer record. The address
must be in executable memory. Stale return addresses can match; tail
calls, stack switches and unreadable memory may leave gaps. There is no fixed
frame count or DWARF CFI interpreter.

`finish` (`fin`) uses four-byte i386 or eight-byte x86-64 stack slots. It
uses recognized entry, return, prologue, epilogue or frame information to
locate the saved PC. Before setting a breakpoint it requires an executable
mapping and a decoded near `call` ending at that PC. For direct calls the
destination must also be executable. This can reject unusual call sequences;
matching x86 bytes alone cannot prove the call ran. `finish` never selects a
return slot from the stack scan. If a temporary trap cannot be installed and
verified, the debugger leaves the thread stopped.

Run `bash tests/defogger/test_issue300.sh` on Linux x86-64 with i386 execution
support, GCC and binutils. The freestanding fixtures require no 32-bit libc.

### Memory snapshots

Portable memory metadata diagnostics are available without attaching or suspending:

```sh
./defogger memory sample <pid> --address-space <2g|3g|4g>
./defogger memory snapshot <pid> <out.maps>
./defogger memory diff <before.maps> <after.maps> [--address-space <2g|3g|4g>]
```

The native Windows observer also implements `memory diff`, `memory snapshot`, and interval snapshots directly from the same portable engine; see the Windows section above. See [docs/defogger/memory.md](../../docs/defogger/memory.md) for the maps-compatible interchange, category accounting, and bound semantics. This interface reads metadata only; it never reads target memory bytes or performs process-control operations.

## Compact function context (v1)

`context` is the opt-in, compact JSON view for large functions. It has the same
implementation for one-shot CLI and resident MCP use:

```sh
./defogger context <bin> <symbol|va> [--expand instructions] \
  [--cursor 0] [--limit 32]

# Resident MCP tool: defogger_context
# arguments: image_id, symbol|va, expand, cursor, limit
```

The response has `schema: "defogger.function-context"` and `version: 1`.
Function IDs are `digest:rva`; `digest` is the `fnv1a64-v1` digest of the exact
opened image bytes. IDs therefore stay stable when the image is reopened and do
not depend on absolute load addresses. The `status` is `complete`, `partial`, or
`unsupported`: an empty facts/evidence array is never used as the sole indication
that analysis was incomplete.

The summary is bounded: callers, direct callees, constants, referenced strings,
memory accesses, switches, unknown regions, unresolved indirect control flow, and user notes are represented
as collection objects with exact `count`, `cursor`, `returned`, `next_cursor`, and
at most the requested preview `items`. The CLI and MCP default is 32.
An instruction expansion retains this compact header and adds only the selected
instruction page; it does not repeat every summary item.

Instruction evidence includes raw bytes, structured register operands, branch
predicates, control-flow targets, and typed memory access. Memory widths are only
reported when the decoded record actually represents that width; x86 `movzx`/
`movsx` source widths are derived from their encoding, while unavailable fields
remain `null`. `syscall` and `trap` remain control-flow kinds.
ABI comes from the image. A type annotation takes precedence over the SemIR
register-argument and return-value hypothesis for x64 and AArch64. Other
signatures can be `unsupported`. Raw function boundaries are inferred.

Indirect calls and jumps appear in `unknown_control_flow`. For guarded i386
tables, `switches` links the compare, guard and indirect jump after every table
entry is checked against a decoded instruction start. A trace observation includes
the function hit count, the first observed PC and the one-based `first_event`
ordinal in the input event stream. Resident images retain their bytes and digest
until closed. Reopen an image to analyze edits made on disk.

Pagination is by instruction ordinal. Continue with the returned `next_cursor`;
`null` means the page is final. Every collection also reports its own preview
cursor/count. Cursors beyond a collection or instruction count clamp to the end
and return no items, which distinguishes an empty page from incomplete or
unsupported analysis. Claims retain `decoded`, `inferred`, or `user` provenance.

The decoder remains responsible for supported encodings. In particular, a mode
or instruction decoder that reports `UNKNOWN` appears as `partial`/unknown-region
evidence rather than being guessed by the context layer.

## Module layout

| Directory | Contents |
|---|---|
| `main.asm`, `build.mk` | Unified x86-64 freestanding binary entry, subsystem wiring, build/test rules |
| `api/` | Zero-byte schema/type/event definitions (`types.asm`, `event.asm`) |
| `core/` | CLI parser, declarative `CmdRegistry`, symbol map, provenance, effects ledger, decode hooks |
| `platform/linux/` | Linux syscall wrappers and buffered I/O |
| `target/linux/` | Native Linux ptrace backend, memory, breakpoints/watchpoints, xstate, DRM ioctl tracing |
| `target/common/` | Common `TargetOps` vtable, native/RSP/KDP adapters, Kscript host bridge |
| `target/rsp/` | GDB Remote Serial Protocol client, target XML parser, Linux transport |
| `target/kdp/` | KDP v1 wire protocol definitions, COBS/CRC codec, host client, Unix transport |
| `target/kfd/` | AMD KFD live GPU wave inspection, CWSR register decoding, breakpoints, hazard table |
| `arch/x86/` | Native x86 16/32/64 structured decoder and formatter |
| `arch/a64/` | Native AArch64 (ARMv8.0–v9.6, SVE/SVE2, SME/SME2) structured decoder and formatter |
| `arch/gpu/` | Native GPU ISA decoders/formatters: AMD RDNA2/3 (`rdna/`), Adreno A7xx (`ir3/`), SPIR-V (`spirv/`), unified `api.asm` |
| `provenance/` | `.defogger` v1 sidecar reader (`sidecar.asm`, CPU + GPU shader provenance) and listing import |
| `desc/`, `decode/`, `descriptions/` | KHD v1 hardware descriptions, offline AMD/Adreno PM4 decoder, GFX10.3 per-draw state tracker |
| `trace/` | KTR v1 trace store, codecs (RAW/RLE/VARINT_DELTA/COLUMNAR/LZ4), cached SSE4.2 CRC32C, KIDX v2 index & LOD pager |
| `capture/` | Single-step audit recorder, CPU PMU/IBS/LBR perf capture, GPU DRM/SQTT/SPM capture & RGP `.rgp` exporter |
| `replay/` | Audit/QEMU reverse replay controller, rr-style native Linux record/replay (`replay/native/`), GPU dispatch replay (`replay/gpu/`) |
| `export/` | Pure-assembly Perfetto protobuf export |
| `contract/` | Runtime contract checker (live + offline) |
| `diff/` | Cross-architecture (x86↔A64) and GPU (RDNA2↔RDNA3) differential alignment and root-cause slicing |
| `script/` | Bounded deterministic Kscript compiler, verifier, VM, and in-stub `KSP1` predicate engine |
| `stub/` | Freestanding bare-metal KDP stubs (`x86_64/`, `aarch64/`, `common/`, `board/`) and RDNA2 GPU trap handler (`gpu/`) |
| `adapters/qemu/` | Freestanding QEMU TCG observation plugin (`elf64-obj`) |
| `ui/` | Shared live/offline view model, terminal TUI, pure-asm CPU-rendered Wayland GUI, TrueType/XKB/surface viewer |

## Adding commands

The CLI dispatches every command through the declarative `CmdRegistry` (`tools/defogger/core/cmd_table.asm`), and `help` is generated directly from the registered tables. To contribute new commands from another module:

1. Define a `rodata` table of `cmdt.CmdDesc` entries (56 bytes each: `name_ptr`, `alias_ptr` (comma-separated or `0`), `args_ptr`, `help_ptr`, `handler`, `req_caps` (`ct.TCAP_*` bitmask), `flags` (`0` or `cmdt.CMD_FLAG_PREFIX`), `_pad0=0`) in your module's command file (e.g. `tools/defogger/contract/cmd_table.asm` or `tools/defogger/diff/cmd_table.asm`).
2. Implement each handler matching the `cmdt.cmd_handler_cb` contract: `(args_ptr=rdi, args_end=rsi, tok_ptr=rdx, tok_len=rcx) -> rax (0=ok, <0=err)`.
3. `import` your command module in `tools/defogger/main.asm`, `emit` its `text`/`rodata` regions, and register the table during startup with:
   ```asm
   lea rdi, [g_cmd_reg]
   lea rsi, [my_mod.my_cmds]
   mov edx, my_mod.MY_CMD_COUNT
   call cmdt.cmd_reg_add
   ```
4. Capability gating (`req_caps`) and `help` output are handled automatically by `cmd_table.asm`.
