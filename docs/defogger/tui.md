# Defogger Terminal UI (`tools/defogger/ui/`)

Freestanding, pure Sapphire x86-64 assembly terminal user interface for `defogger`, implementing a double-buffered damage-tracked terminal engine, tiling pane manager, command line with history and completion, and 8 strictly virtualized views.

All 262 routines in `defogger-tui` (including imported KTR/KIDX/DFGR/KHD/x86/A64 and path-elision libraries) are verified by `sapphire check --target sysv_x64 --contracts` with **0 findings and 0 UNPROVEN**.

## 1. Architecture & Module Ownership

| File | Layer | OS Calls | Responsibility |
|---|---|---|---|
| `tools/defogger/ui/term.asm` | Layer 1 | None | `Cell` (16B), `TermGrid` double buffer, row dirty-tracking, minimal CUP+SGR diff emitter (24-bit truecolor + xterm-256 fallback), 1–4 byte UTF-8 decoder/encoder, compact East Asian Wide / emoji / combining-mark column-width table (`term_char_width` + `CH_WIDE_CONT` continuation cells), input parser (keys, CSI, SGR 1006 mouse, bracketed paste) |
| `tools/defogger/ui/path_elide.asm` | Layer 1 | None | Shared width-aware left path elision (`…/dir/file.asm:14`) preserving basename, parent directories, and `:line` across TUI and GUI |
| `tools/defogger/ui/term_linux.asm` | Layer 2 | Linux | Raw mode (`TCGETS`/`TCSETS`), window size (`TIOCGWINSZ`), `SIGWINCH` handler (`rt_sigaction` + `SA_RESTORER`), alt-screen / mouse / paste enter+leave sequences, `poll`+`read`, single `write()` per frame |
| `tools/defogger/ui/model.asm` | Layer 0 | None | Target-agnostic view-model ABI (`UiModelVtable`, `UiCursor`, `UiSummary`, row structs) and command-table interface (`UiCmdTable`, `UiCmdEntry`) with `callback` contracts |
| `tools/defogger/ui/model_offline.asm` | Layer 2 | None | Offline `UiModelVtable` implementation backed by KTR v1 + KIDX (1-slot chunk cache + O(log B + W) LOD), `.defogger` provenance & contracts, x86-64 (`arch/x86`) + A64 disassembly, RDNA2 shader provenance (`gpu_views.asm`), and KHD-table PM4 packet decoding with nested IB expansion |
| `tools/defogger/ui/model_live.asm` | Layer 2 | None | Live `UiModelVtable` implementation over the common `TargetHandle` (native ptrace / RSP / KDP) + optional KTR/KIDX + `.defogger` + x86/A64 decoders, wired into `tools/defogger/main.asm` |
| `tools/defogger/ui/gpu_views.asm` | Layer 1 | None | Pure GPU shader & calibrated-timeline view helpers (RDNA2 shader disassembly + `.defogger` `SHADER_RANGES` provenance when a GPU event is selected) |
| `tools/defogger/ui/widgets.asm` | Layer 2 | None | Pure `model → cells` virtualized renderers for all 8 views + UTF-8 box drawing |
| `tools/defogger/ui/tui.asm` | Layer 2 | None | Tiling layout manager (4 presets + zoom), keyboard/mouse dispatcher, `:` command line with Tab completion and 16-entry ring history |
| `tools/defogger/ui/tui_driver.asm` | Driver | Linux | Standalone offline TUI executable (`defogger-tui`) supporting `--ktr`, `--kidx`, `--defogger`, `--code`, `--src`, `--khd`, `--pm4`, `--gpu-shader`, `--256`, `--bench`, and `--gen-ktr` |

The UI never calls `ptrace` or accesses devices directly. All data enters through `UiModelVtable`, and all command completion/dispatch goes through `UiCmdTable`.

## 2. Binding Live Targets

`tools/defogger/ui/model_live.asm` binds `defogger`'s live target (`TargetHandle` for native ptrace, RSP, or KDP) to the TUI by supplying a `UiModelVtable` pointer (defined in `tools/defogger/ui/model.asm`) and an optional `UiCmdTable` to `tui_init`:

```asm
// tui_init(rdi=TuiApp*, rsi=TermGrid*, rdx=UiModelVtable*, rcx=model_ctx, r8=lod_buf, r9=UiCmdTable* or 0)
```

### `UiModelVtable` (96 bytes, SysV x86-64 ABI)

| Offset | Slot | Signature | Contract |
|---:|---|---|---|
| `+0` | `get_summary` | `(ctx, UiSummary*) -> rax (0=ok)` | `mdl.ui_vfn_get_summary` |
| `+8` | `get_source_row` | `(ctx, row_idx, isa_mode, UiSourceRow*) -> rax (1=ok, 0=eof)` | `mdl.ui_vfn_get_source_row` |
| `+16` | `get_reg_row` | `(ctx, row_idx, reg_fmt, UiRegRow*) -> rax (1=ok, 0=eof)` | `mdl.ui_vfn_get_reg_row` |
| `+24` | `get_mem_row` | `(ctx, row_idx, space_id, base_addr, UiMemRow*) -> rax (1=ok)` | `mdl.ui_vfn_get_mem_row` |
| `+32` | `get_pkt_row` | `(ctx, row_idx, view_mask, UiPktRow*) -> rax (1=ok, 0=eof)` | `mdl.ui_vfn_get_pkt_row` |
| `+40` | `query_timeline` | `(ctx, t0, t1, width_px, KidxLodBucket*) -> rax (scanned or <0)` | `mdl.ui_vfn_query_timeline` |
| `+48` | `get_event_row` | `(ctx, seq_idx, KtrEvent*) -> rax (1=ok, 0=eof)` | `mdl.ui_vfn_get_event_row` |
| `+56` | `get_contract_info` | `(ctx, pc, UiContractInfo*) -> rax (1=has, 0=none)` | `mdl.ui_vfn_get_contract_info` |
| `+64` | `seek_time` | `(ctx, target_tick, UiCursor*) -> rax (0=ok, <0=err)` | `mdl.ui_vfn_seek_time` |
| `+72` | `seek_seq` | `(ctx, target_seq, UiCursor*) -> rax (0=ok, <0=err)` | `mdl.ui_vfn_seek_seq` |
| `+80` | `get_pkt_count` | `(ctx, view_mask) -> rax (line_count)` | `mdl.ui_vfn_get_pkt_count` |

### `UiCmdTable` (16 bytes) & `UiCmdEntry` (40 bytes)

Each `UiCmdEntry` holds `{ name_ptr, name_len, help_ptr, help_len, handler }` where `handler(rdi=TuiApp*, rsi=arg_ptr, rdx=arg_len) -> rax`. Passing `0` to `tui_init` uses the built-in `tui_default_cmd_table`.

### Unknown / Unobserved Semantics

- `UiRegRow.known == 0` renders `<unknown/unobserved>` in dim style (never fabricated zeros).
- `UiMemRow.known_mask` carries 1 validity bit per byte (`0..15`); unset bits render distinctly as `??` in dim magenta and `?` in the ASCII column.
- `UiContractInfo.check_status` separates static declaration (`CSTAT_DECLARED`) from runtime check outcomes (`CSTAT_PASS`, `CSTAT_FAIL`) and missing contracts (`CSTAT_NO_CONTRACT`).

## 3. Views & Tiling Layouts

### Layouts (`1`..`4`, plus `z` to zoom/maximize focused pane)
- **Layout 1 (Overview)**: 2×2 grid — Source+Disasm (TL), Registers (TR), Timeline LOD (BL), Events (BR).
- **Layout 2 (Perf & Contracts)**: Timeline LOD (top full-width), Counters sparklines (BL), Contract panel (BR).
- **Layout 3 (Memory & Packets)**: Memory hex/ASCII/typed (left), KHD/PM4 Packet Inspector (right).
- **Layout 4 (Single Pane)**: Full-screen focused view (`v` cycles all 8 views).

### Keybindings (vim/gdb-friendly)

| Key | Action |
|---|---|
| `Tab` / `Shift-Tab` / `Ctrl-W` | Cycle focused pane |
| `1`..`4` | Switch tiling layout preset |
| `v` | Cycle view in focused pane (all 8 views) |
| `z` | Toggle zoom (maximize) focused pane |
| `j` / `k` or `Down` / `Up` | Scroll / move selection (in Events, moves shared cursor) |
| `Ctrl-D` / `Ctrl-U` or `PgDn` / `PgUp` | Page down / up |
| `g` / `G` or `Home` / `End` | Jump to start / end |
| `h` / `l` or `Left` / `Right` | Pan timeline left / right & seek cursor |
| `+` / `-` (or `=` / `_`) | Zoom timeline in / out |
| `f` | Cycle SIMD register format (`HEX64`/`U32`/`F32`/`U8`) or Memory format |
| `a` | Cycle Memory address space (`CPU_VIRT`, `CPU_PHYS`, `MMIO_BAR`, `GPU_VIRT`, `GPU_LDS`, ...) |
| `i` | Toggle disassembly ISA (`x86-64` ↔ `AArch64`) |
| `s` / `b` / `r` / `p` | Toggle Packet Inspector views: Symbolic / Bitfield / Raw / Protocol |
| `:` | Enter command line (`Tab` completes from `UiCmdTable`, `Up` recalls history, `Enter` runs, `Esc` cancels) |
| `Ctrl-L` | Force full redraw |
| `?` | Show command summary in status bar |
| `q` / `Ctrl-C` | Exit cleanly and restore terminal state |

### Mouse (SGR 1006) & Bracketed Paste
- Left-click focuses the clicked pane; clicking inside the Timeline plot seeks the shared cursor to that column's timestamp.
- Mouse wheel scrolls the focused pane.
- Bracketed paste (`\x1b[200~`…`\x1b[201~`) is ignored in normal mode so pasted text never triggers accidental commands or quits; `Esc`/`Ctrl-C` resets paste state.

### Command Line Commands
`seek <tick>`, `seq <n>`, `view <source|regs|mem|packets|timeline|events|counters|contract>`, `layout <1..4>`, `x <addr>`, `regfmt <hex|u32|f32|u8>`, `space <0..7>`, `isa <x86|a64>`, `color <truecolor|256>`, `help`, `quit`.

## 4. Standalone Driver (`defogger-tui`) & Tests

```sh
# Build standalone defogger-tui
nice -n 10 ./sapphire build --target sysv_x64 --prune tools/defogger/ui/tui_driver.asm -o defogger-tui

# Interactive offline session
./defogger-tui --ktr trace.ktr --kidx trace.kidx --defogger prog.defogger --code prog.bin --src prog.asm --khd amd_pm4.khd

# Run full test suite (contracts + headless PTY golden snapshots + 256-color + resize + mouse + paste + determinism + fuzz + 1e6 benchmark)
nice -n 10 bash tests/defogger/test_tui.sh

# Opt-in 1e8-event benchmark
TUI_BENCH_1E8=1 nice -n 10 bash tests/defogger/test_tui.sh
```

## 5. Measured Performance (120×36 terminal, Zen 4 Linux, warm KIDX)

Budget: **< 16,000 µs (16 ms) p99** for frame build + diff and navigation.

| Benchmark | 1e6 events (p50 / p99 µs) | 1e8 events (p50 / p99 µs) |
|---|---:|---:|
| `view=source` (full build+diff) | 18 / 22 µs | 18 / 22 µs |
| `view=regs` (full build+diff) | 15 / 18 µs | 15 / 18 µs |
| `view=memory` (full build+diff) | 33 / 52 µs | 34 / 38 µs |
| `view=packets` (full build+diff) | 14 / 16 µs | 15 / 15 µs |
| `view=timeline` (LOD build+diff) | 17 / 20 µs | 18 / 22 µs |
| `view=events` (virtual scroll) | 18 / 20 µs | 18 / 34 µs |
| `view=counters` (LOD sparklines) | 17 / 31 µs | 16 / 18 µs |
| `view=contract` (`.defogger` lookup) | 14 / 19 µs | 14 / 17 µs |
| `nav=zoom` (4-pane overview diff) | 14 / 18 µs | 14 / 18 µs |
| `nav=pan` (LOD + `seek_time` + diff) | 470 / 627 µs | 491 / 524 µs |
| `nav=seek` (random `seek_time` + diff) | 484 / 495 µs | 512 / 528 µs |
| `nav=scroll` (cached chunk + diff) | 13 / 16 µs | 14 / 17 µs |

## 6. Known Limitations

1. **Memory-mapped KIDX**: `defogger-tui` loads `.kidx` into an anonymous mapping; for multi-GB `.kidx` files on constrained hosts, switching `model_offline.asm` to `KidxPager` keeps index RAM strictly bounded.
