# Defogger Wayland GUI (`tools/defogger/ui/gui_driver.asm`)

Freestanding, pure Kyogre x86-64 assembly, **CPU-rendered Wayland GUI** for `defogger`. Zero libc, zero libwayland, zero `/dev/dri` or GPU dependencies (rendering is strictly isolated from any GPU being debugged via `wl_shm` XRGB8888 buffers).

All **279 routines** in `defogger-gui` (including shared KTR/KIDX/DFGR/KHD/x86/A64/offline-model, TrueType rasterizer, XKB keymap compiler, and path-elision libraries) are verified by `kyogre advise --strict --contracts --arch x86 --abi sysv_x64` with **0 violated, 0 unproven, and 0 findings**.

## 1. Architecture & Module Ownership

| File | Layer | OS Calls | Responsibility |
|---|---|---|---|
| `tools/defogger/ui/path_elide.asm` | Layer 1 | None | Shared width-aware left path elision (`…/dir/file.asm:14`), preserving basename, parent directories, and `:line` across TUI and GUI |
| `tools/defogger/ui/font8x16.asm` | Layer 1 | None | Embedded 8×16 monospace ASCII bitmap fallback font (`0x20..0x7E`, 95 glyphs, 1520 B) |
| `tools/defogger/ui/ttf.asm` | Layer 1 | None | Pure-assembly SFNT/TrueType glyph rasterizer (`head`, `hhea`, `maxp`, `cmap` fmt 4/12, `loca` 16/32, simple + compound `glyf` outlines, quadratic Bézier flattening, 4× vertical supersampled analytic scanline AA coverage, 512-slot glyph cache, missing-glyph tofu box) |
| `tools/defogger/ui/xkb.asm` | Layer 1 | None | Pure-assembly XKB keymap text compiler (`xkb_keycodes`, `xkb_types` with 4 shift/AltGr levels, `xkb_symbols` multi-group, `modifier_map`, 86-entry FNV-1a named keysym table + `Uxxxx` hex keysyms) |
| `tools/defogger/ui/raster.asm` | Layer 1 | None | Fractional-scale-aware (`scale120`) XRGB8888 software rasterizer (`FbView`, clipped `rep stosd` rect fills, borders, Bresenham lines, full 1–4 byte UTF-8 decoding, alpha-blended TTF glyph blitting with hoisted column clamping and 8×16 ASCII + tofu fallback, division-free 1× `scale120 == 120` fast paths in `rast_draw_char` and `rast_draw_line`, zero-alloc number formatting) |
| `tools/defogger/ui/gpu_views.asm` | Layer 1 | None | Pure GPU shader & calibrated-timeline view helpers (RDNA2 shader disassembly + `.defogger` `SHADER_RANGES` provenance when `--gpu-shader` is supplied) |
| `tools/defogger/ui/gpuimg.asm` | Layer 1 | None | Freestanding GPU surface decoder, pixel inspector, and diff engine (linear and AMD RDNA2 GFX10.3 swizzled surfaces for `RGBA8`, `BGRA8`, `RGBA16F`, `R32F`, `D32F`, `R10G10B10A2`, with a hoisted linear scanline fast path for `RGBA8`/`BGRA8` in `gpuimg_decode_xrgb` and explicit `GPUIMG_ST_DCC_UNAVAIL` handling for DCC-compressed surfaces) |
| `tools/defogger/ui/gui_wl.asm` | Layer 2 | Linux | Raw AF_UNIX Wayland wire client: `xdg-shell` toplevel, `wl_shm` **triple buffering** with `wl_buffer.release` tracking, `wl_surface.frame` callbacks, `wl_surface.damage_buffer` (v4+) / `damage`, fractional HiDPI (`wp_fractional_scale_manager_v1` + `wp_viewporter` + integer fallback `wl_surface.preferred_buffer_scale` / `wl_output.scale`), `wl_keyboard` (full compiled XKB keymap + US evdev fallback + `wl_seat` capability re-bind), `wl_pointer` (motion, button, axis scroll) |
| `tools/defogger/ui/gui_views.asm` | Layer 2 | None | Rich CPU-rendered visual widgets for all 8 views sharing the exact `UiModelVtable` (`tools/defogger/ui/model.asm`) with `defogger-tui` — zero duplicated debugger logic |
| `tools/defogger/ui/gui.asm` | Layer 2 | None | Tiling layout controller (4 presets + zoom), keyboard/pointer dispatcher, `:` command bar, and per-buffer-slot damage-region tracker |
| `tools/defogger/ui/gui_driver.asm` | Driver | Linux | Standalone offline GUI executable (`defogger-gui`) with automatic `/usr/share/fonts` monospace TTF discovery (`--font`, `--no-ttf`, `--ttf-probe`), `--pm4`, `--gpu-shader`, `--width`/`--height`/`--scale`/`--app-id`, `--bench` 1920×1080 CPU raster benchmark, and `--gen-ktr` trace generator |
| `tools/defogger/ui/gpuimg_gui.asm` | Driver | Linux | Standalone CPU-rendered Wayland GPU image & draw-timeline viewer (`defogger-gpuimg`) supporting `--img`, `--diff`, `--snap`, `--fmt`, `--sw`, `--dcc`, `--kgpu`, and `--selftest` |

## 2. Shared View-Model Interface

`defogger-gui` consumes the exact same `UiModelVtable` (`tools/defogger/ui/model.asm`) as `defogger-tui` (`gui_init(rdi=GuiApp*, rsi=UiModelVtable*, rdx=model_ctx, rcx=lod_buf, r8d=width, r9d=height)`). Any live target model (`model_live.asm`) or offline model (`model_offline.asm`) plugs into both front ends without duplicating disassembly, KTR/KIDX queries, packet decoding, or contract logic.

## 3. Wayland Protocol, SHM Lifecycle & Damage-Limited Redraw

- **CPU-only `wl_shm` triple buffering**: Allocates 1 `memfd_create` pool (`3 × phys_w × phys_h × 4` bytes, `WL_SHM_FORMAT_XRGB8888`) and 3 `wl_buffer` objects. Each slot's ownership is tracked via `wl_buffer.release`.
- **Zero SHM/FD leaks**: On every window resize, HiDPI scale change, or clean close, `gui_wl_destroy_shm` destroys all 3 `wl_buffer` objects, destroys the `wl_shm_pool`, `munmap`s the pool, and `close`s the `memfd`. All `SCM_RIGHTS` fds received on `wl_keyboard.keymap` are queued in an 8-slot FIFO, parsed, unmapped, and closed immediately.
- **Per-slot damage tracking**: `GuiApp.dirty_mask[3]` tracks dirty regions (panes 0–3, top bar, status bar, full clear) independently per swapchain slot. Mutations OR dirty bits into all 3 slots; rendering slot `k` redraws only bits set in `dirty_mask[k]`, emits exact `wl_surface.damage_buffer` rects for those regions, and clears `dirty_mask[k]`.
- **Frame callbacks**: `gui_wl_commit` attaches a `wl_surface.frame` callback before `commit` and throttles redraws until `wl_callback.done`.
- **Fractional & integer HiDPI scaling**: Binds `wp_fractional_scale_manager_v1` + `wp_viewporter` when advertised by the compositor, receiving `wp_fractional_scale_v1.preferred_scale` in 120ths (`150`=1.25×, `180`=1.5×, `210`=1.75×, `240`=2.0×), allocating exact physical SHM buffers `(logical * scale120 + 60) / 120`, setting `wl_surface.set_buffer_scale(1)` + `wp_viewport.set_destination(logical_w, logical_h)`, and rasterizing TrueType glyph outlines directly at the physical cell size (`10×20`, `12×24`, `14×28`, `16×32`). Falls back cleanly to integer `wl_surface.preferred_buffer_scale` / `wl_output.scale` + `set_buffer_scale` when `wp_viewporter` is unavailable. `--scale N` (integer `1..4` or `scale120` e.g. `150`) overrides auto-detection.
- **UTF-8 TrueType text & fallback**: Automatically discovers a system monospace TrueType font in a fixed deterministic candidate order under `/usr/share/fonts` (NotoSansMono, AdwaitaMono, LiberationMono, DejaVuSansMono; never `readdir` order; overridable via `--font PATH` or disabled via `--no-ttf`), logs the chosen font path and SHA-256 (or `embedded-8x16`) to stderr at startup, rasterizes Latin-1/Latin Extended, Greek, box drawing, and common symbols with 4× vertical supersampled analytic scanline AA into a 512-slot glyph cache, renders missing glyphs as a crisp tofu box, and falls back to the embedded 8×16 bitmap font for ASCII when no `.ttf` is available.
- **1× raster & linear GPU image fast paths**: When `scale120 == 120` (1.0×), `rast_draw_char` skips all 8 divisions by 120 and `rast_draw_line` inlines clipped 32-bit pixel writes directly into `FbView.pixels`; TTF glyph blitting hoists column clamping outside the inner pixel loop. In `gpuimg.asm`, `gpuimg_decode_xrgb` takes a hoisted linear scanline fast path for `RGBA8`/`BGRA8` surfaces (`GPUIMG_SW_LINEAR`, `dcc_en == 0`). All fast paths maintain exact 0-pixel diff against every GUI golden image.
- **Multi-layout XKB keyboard**: Compiles the compositor's `wl_keyboard.keymap` text (`xkb_keycodes`, `xkb_types`, `xkb_symbols`, `modifier_map`) into `XkbKeymap` and resolves evdev keycodes with depressed/latched/locked modifiers and layout group (verified with US, DE QWERTZ, and FR AZERTY keymaps in the offscreen sandbox).

## 4. The 8 Views

1. **Source + Disasm**: Address, raw instruction bytes, x86-64/AArch64 disassembly, `.defogger` provenance badge (`file:line`) + source text, cursor & provenance row tinting.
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
# Build standalone defogger-gui
nice -n 10 ./kyogre as --abi sysv_x64 --gc -I . tools/defogger/ui/gui_driver.asm -o defogger-gui

# Run full GUI test suite (runs strictly inside isolated headless offscreen Wayland sandbox)
nice -n 10 bash tests/defogger/test_gui.sh

# Opt-in 1e8-event 1920x1080 benchmark
GUI_BENCH_1E8=1 nice -n 10 bash tests/defogger/test_gui.sh
```

### Measured 1920×1080 CPU Rasterization Latency (Zen 4 Linux, warm KIDX, 1e6 events, TTF AA)

Budget: **< 8,000 µs (8 ms) p99** for every view at 1920×1080.

| Benchmark (1920×1080, 1e6 events) | p50 (µs) | p99 (µs) |
|---|---:|---:|
| `view=source` (full frame, TTF AA) | 264 | 338 |
| `view=regs` (full frame, TTF AA) | 254 | 300 |
| `view=memory` (full frame, TTF AA) | 616 | 633 |
| `view=packets` (full frame, TTF AA) | 199 | 209 |
| `view=timeline` (1920-col LOD + 4 lanes + flamegraph) | 2241 | 2370 |
| `view=events` (virtual scroll, TTF AA) | 528 | 539 |
| `view=counters` (LOD line+area charts) | 628 | 663 |
| `view=contract` (`.defogger` lookup + grid) | 167 | 175 |
| `nav=dmg1pane` (damage-limited single-pane redraw) | 196 | 218 |
| `nav=zoom` (4-pane overview) | 1052 | 1097 |
| `nav=pan` (LOD + `seek_time` + render) | 949 | 968 |
| `nav=seek` (random `seek_time` + render) | 959 | 983 |
| `nav=scroll` (cached chunk + render) | 945 | 956 |

Golden image comparisons in `tests/defogger/test_gui.sh` enforce **exact 0-pixel diff** (`compare_png.py eq ... 0`) using the repo-owned embedded 8×16 font (`--no-ttf`) for Layouts 1–3, HiDPI 2× (`1600x1000`), and cross-run determinism (zero host font dependency). TTF rasterization is verified deterministically via in-test synthetic SFNT unit tests (`test_ttf_synth.py`: `cmap` fmt 4/12, `loca` 16/32, quadratic Bézier AA at 1.0–2.0×, compound glyphs, tofu box, SHA-256 reporting) plus a SHA-256-pinned system font check (skipped explicitly if absent). Multi-layout XKB (`US`/`DE`/`FR`) uses self-contained pinned keymaps with zero `xkbcomp` dependency.

## 7. Known Limitations

1. **CFF/OTF (`CFF ` cubic outlines) & TrueType hinting**: `ttf.asm` rasterizes TrueType quadratic (`glyf`) outlines with 4× vertical supersampled analytic scanline AA (no bytecode hinting, no `CFF ` cubic outlines).
2. **Dead keys & compose sequences**: `xkb.asm` compiles multi-layout/multi-level XKB keymaps (including Shift/Lock/AltGr levels and modifier maps) but does not implement multi-keystroke dead-key compose tables.
