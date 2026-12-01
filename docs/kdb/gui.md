# kdb Wayland GUI (`tools/kdb/ui/kdbgui.asm`)

Freestanding, pure Kyogre x86-64 assembly, **CPU-rendered Wayland GUI** for `kdb`. Zero libc, zero libwayland, zero `/dev/dri` or GPU dependencies (rendering is strictly isolated from any GPU being debugged via `wl_shm` XRGB8888 buffers).

All **239 routines** in `kdbgui` (including shared KTR/KIDX/KDBG/KHD/x86/A64/offline-model libraries) are verified by `kyogre advise --strict --contracts --arch x86 --abi sysv_x64` with **0 violated, 0 unproven, and 0 findings**.

## 1. Architecture & Module Ownership

| File | Layer | OS Calls | Responsibility |
|---|---|---|---|
| `tools/kdb/ui/font8x16.asm` | Layer 1 | None | Embedded 8×16 monospace ASCII bitmap font (`0x20..0x7E`, 95 glyphs, 1520 B) |
| `tools/kdb/ui/raster.asm` | Layer 1 | None | HiDPI-aware XRGB8888 software rasterizer (`FbView`, clipped `rep stosd` rect fills, borders, Bresenham lines, crisp 1×/2×–4× text blitting, zero-alloc number formatting) |
| `tools/kdb/ui/gui_wl.asm` | Layer 2 | Linux | Raw AF_UNIX Wayland wire client: `xdg-shell` toplevel, `wl_shm` **triple buffering** with `wl_buffer.release` tracking, `wl_surface.frame` callbacks, `wl_surface.damage_buffer` (v4+) / `damage`, HiDPI `wl_output.scale` + `wl_surface.preferred_buffer_scale` + `wl_surface.set_buffer_scale`, `wl_keyboard` (US evdev + minimal XKB parser + `wl_seat` capability re-bind), `wl_pointer` (motion, button, axis scroll) |
| `tools/kdb/ui/gui_views.asm` | Layer 2 | None | Rich CPU-rendered visual widgets for all 8 views sharing the exact `UiModelVtable` (`tools/kdb/ui/model.asm`) with `kdbtui` — zero duplicated debugger logic |
| `tools/kdb/ui/gui.asm` | Layer 2 | None | Tiling layout controller (4 presets + zoom), keyboard/pointer dispatcher, `:` command bar, and per-buffer-slot damage-region tracker |
| `tools/kdb/ui/kdbgui.asm` | Driver | Linux | Standalone offline GUI executable (`kdbgui`) + `--bench` 1920×1080 CPU raster benchmark + `--gen-ktr` trace generator |

## 2. Shared View-Model Interface

`kdbgui` consumes the exact same `UiModelVtable` (`tools/kdb/ui/model.asm`) as `kdbtui` (`gui_init(rdi=GuiApp*, rsi=UiModelVtable*, rdx=model_ctx, rcx=lod_buf, r8d=width, r9d=height)`). Any live target model (`model_live.asm`) or offline model (`model_offline.asm`) plugs into both front ends without duplicating disassembly, KTR/KIDX queries, packet decoding, or contract logic.

## 3. Wayland Protocol, SHM Lifecycle & Damage-Limited Redraw

- **CPU-only `wl_shm` triple buffering**: Allocates 1 `memfd_create` pool (`3 × phys_w × phys_h × 4` bytes, `WL_SHM_FORMAT_XRGB8888`) and 3 `wl_buffer` objects. Each slot's ownership is tracked via `wl_buffer.release`.
- **Zero SHM/FD leaks**: On every window resize, HiDPI scale change, or clean close, `gui_wl_destroy_shm` destroys all 3 `wl_buffer` objects, destroys the `wl_shm_pool`, `munmap`s the pool, and `close`s the `memfd`. All `SCM_RIGHTS` fds received on `wl_keyboard.keymap` are queued in an 8-slot FIFO, parsed, unmapped, and closed immediately.
- **Per-slot damage tracking**: `GuiApp.dirty_mask[3]` tracks dirty regions (panes 0–3, top bar, status bar, full clear) independently per swapchain slot. Mutations OR dirty bits into all 3 slots; rendering slot `k` redraws only bits set in `dirty_mask[k]`, emits exact `wl_surface.damage_buffer` rects for those regions, and clears `dirty_mask[k]`.
- **Frame callbacks**: `gui_wl_commit` attaches a `wl_surface.frame` callback before `commit` and throttles redraws until `wl_callback.done`.
- **HiDPI scaling**: Automatically detects compositor integer scale via `wl_surface.preferred_buffer_scale` (v6+) and `wl_output.scale` + `wl_surface.enter` (v2+), resizes SHM buffers to `(logical_w * scale) × (logical_h * scale)`, sends `wl_surface.set_buffer_scale(scale)`, and rasterizes crisp integer-scaled UI geometry and glyphs. `--scale N` overrides auto-detection.

## 4. The 8 Views

1. **Source + Disasm**: Address, raw instruction bytes, x86-64/AArch64 disassembly, `.kdbg` provenance badge (`file:line`) + source text, cursor & provenance row tinting.
2. **Registers**: Grouped GP/FLAGS/SIMD/CTRL rows, amber changed-register highlights, distinct purple `<unknown/unobserved>` badges (never fabricated zeros), format toggle (`HEX64`/`U32`/`F32`/`U8`).
3. **Memory**: Address space + base header, 16-byte hex + ASCII rows with distinct purple `??` / `?` cells for unobserved bytes (`known_mask`).
4. **Packet Inspector (KHD/PM4)**: Tree-style nested IB guides (`depth` vertical/horizontal connectors), colored left accent bars for `PKT_F_HEADER` (cyan), `PKT_F_IB` (amber), and `PKT_F_ERR` (red).
5. **Timeline (LOD + Call Nesting)**: Per-pixel LOD up to 1920 columns (`query_timeline`), 4 color-coded activity lanes (`CPU`, `MEM`, `GPU`, `SYS`) + red loss markers, vertical cursor hairline, and a flamegraph-style call-nesting strip derived from a bounded window of events around the cursor.
6. **Events**: Virtualized event table (Seq, Tick, colored Kind tag, Actor, PC, Addr) synced with the shared cursor.
7. **Counters**: Graphical multi-series charts (Event Rate blue area + cyan polyline; Value Envelope amber polyline with 128-bit `mul`/`div` scaling).
8. **Contract**: Status pill (`DECLARED`/`PASS`/`FAIL`/`NO CONTRACT`), symbol, address, `stack_max`/`stack_net`, and 16-register GP bitmask grid (`IN` green, `OUT` cyan, `CLOB` amber).

## 5. Controls

- **Layouts**: `1` Overview (2×2), `2` Perf & Contracts, `3` Memory & Packets, `4` Single Pane; `z` toggle zoom; `Tab` cycle focused pane; `v` cycle view (all 8 views).
- **Navigation**: `j`/`k` or `Down`/`Up` scroll/select; `h`/`l` or `Left`/`Right` pan timeline & seek; `+`/`-` zoom timeline; `f` cycle register format; `a` cycle address space; `i` toggle x86-64/AArch64 ISA; `:` command bar (`seek <t>`, `seq <n>`, `layout <1..4>`, `x <addr>`, `q`); `q`/`Esc` quit.
- **Pointer**: Left-click focuses pane (clicking inside Timeline seeks cursor to that column's tick); scroll wheel scrolls focused pane.

## 6. Build, Tests & Measured Performance

```sh
# Build standalone kdbgui
nice -n 10 ./kyogre as --abi sysv_x64 --gc -I . tools/kdb/ui/kdbgui.asm -o kdbgui

# Run full GUI test suite (runs strictly inside isolated headless offscreen Wayland sandbox)
nice -n 10 bash tests/kdb/test_gui.sh

# Opt-in 1e8-event 1920x1080 benchmark
GUI_BENCH_1E8=1 nice -n 10 bash tests/kdb/test_gui.sh
```

### Measured 1920×1080 CPU Rasterization Latency (Zen 4 Linux, warm KIDX, 1e6 events)

Budget: **< 8,000 µs (8 ms) p99** for every view at 1920×1080.

| Benchmark (1920×1080, 1e6 events) | p50 (µs) | p99 (µs) |
|---|---:|---:|
| `view=source` (full frame) | 171 | 219 |
| `view=regs` (full frame) | 186 | 196 |
| `view=memory` (full frame) | 318 | 333 |
| `view=packets` (full frame) | 154 | 163 |
| `view=timeline` (1920-col LOD + 4 lanes + flamegraph) | 2201 | 2621 |
| `view=events` (virtual scroll) | 276 | 292 |
| `view=counters` (LOD line+area charts) | 617 | 645 |
| `view=contract` (`.kdbg` lookup + grid) | 141 | 155 |
| `nav=dmg1pane` (damage-limited single-pane redraw) | 82 | 87 |
| `nav=zoom` (4-pane overview) | 759 | 779 |
| `nav=pan` (LOD + `seek_time` + render) | 1311 | 1376 |
| `nav=seek` (random `seek_time` + render) | 1339 | 1365 |
| `nav=scroll` (cached chunk + render) | 669 | 686 |

Golden image comparisons in `tests/kdb/test_gui.sh` enforce **exact 0-pixel diff** (`compare_png.py eq ... 0`) for Layouts 1–3, HiDPI 2× (`1600x1000`), and cross-run determinism.

## 7. Known Limitations

1. **Minimal XKB / US QWERTY keyboard layout**: `gui_wl.asm` maps hardware evdev scancodes using a built-in US QWERTY table (with Shift/Ctrl/Alt modifiers) and parses minimal synthetic XKB keymaps (such as `wtype`'s `<Kn>` hex/named keysyms). Full multi-layout / dead-key / compose XKB keymaps are not parsed.
2. **Integer HiDPI scale only**: Supports integer buffer scales `1..4` via `wl_surface.set_buffer_scale`; fractional scaling (`wp_fractional_scale_v1`) is not implemented.
3. **ASCII bitmap font**: Embedded 8×16 monospace font covers printable ASCII `0x20..0x7E`; non-ASCII codepoints render as `?`.
