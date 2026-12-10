# Defogger Graphics-Pipeline Debugging (`gpugfx`)

Pure-assembly graphics-pipeline debugging on top of `gpucap` (`tools/defogger/capture/gpu/`) and KHD (`tools/defogger/desc/`).

> **Privileges & observability boundary:** On Linux `amdgpu`, graphics queues (`AMDGPU_HW_IP_GFX`) cannot be wave-debugged via KFD `DBG_TRAP` without root/kernel support. `defogger` documents this explicitly and makes every observable artifact inspectable without root: full PM4 command streams, per-draw register/pipeline state, shader provenance (`.defogger` SHA-256 content-hash matching to source `file:line`), decoded RDNA2 descriptors (`V#`/`T#`/`S#`), render targets, depth/stencil buffers, EOP timestamps, and CPU-rendered surface/diff viewers.

## 1. Architecture & Modules

| Module | Layer | Role |
|---|---|---|
| `tools/defogger/decode/gfxstate.asm` | 1 | Freestanding AMD GFX10.3 draw-state tracker (`gfxstate_walk_session`). Maintains full Context (`0x28000`), SH (`0xB000`), and UCONFIG (`0x30000`) register shadows with `CONTEXT_CONTROL`, `CLEAR_STATE` (clears Context+SH, preserves UCONFIG), `PKT3_LOAD_*_REG[_INDEX]`, and iterative nested `INDIRECT_BUFFER` traversal (cycle + depth guarded). Decodes RDNA2 `V#`/`T#`/`S#` descriptors and resolves shader VAs → BO → SHA-256 → `.defogger` `SHADERS` → source `file:line`. |
| `tools/defogger/decode/gfxstate_fmt.asm` | 1 | Pure formatters for `gpu draws`, `gpu draw <n> state|shaders|rt|depth`, and `gpu image <va> [format]`. |
| `tools/defogger/decode/gfxstate_cmd.asm` | 2 | CLI dispatcher wired into `tools/defogger/main.asm` under `gpu`. |
| `tools/defogger/ui/gpuimg.asm` | 1 | Freestanding GPU surface decoder, pixel inspector, side-by-side diff engine, and exact last-writer draw attribution (`gpuimg_find_last_writer`). |
| `tools/defogger/ui/gpuimg_gui.asm` | Driver | Standalone CPU-rendered Wayland (`wl_shm` XRGB8888, zero `/dev/dri`) surface viewer, side-by-side diff viewer, pixel inspector, and per-draw timeline (`defogger-gpuimg`). |
| `tools/defogger/descriptions/amd_pm4.asm` + `amd_regs_gen.asm` | Data | KHD v1 additions via `tools/gpu-specgen`: `CB_TARGET_MASK`, `CB_SHADER_MASK`, and `PKT3_LOAD_{UCONFIG,SH,CONFIG,CONTEXT}_REG[_INDEX]` opcodes. |

## 2. Draw-State Tracker (`tools/defogger/decode/gfxstate.asm`)

For each captured GFX IB (`ip_type == AMDGPU_HW_IP_GFX`), the tracker walks PM4 Type-3/Type-2/Type-0 packets (validating opcodes via KHD when loaded) and emits a 1024-byte `GfxDrawSnap` on every draw packet (`DRAW_INDEX_AUTO`, `DRAW_INDEX_2`, `DRAW_INDIRECT`, `DRAW_INDEX_INDIRECT`, `DRAW_INDIRECT_MULTI`, `DRAW_INDEX_INDIRECT_MULTI`):

- **Preamble & state-load semantics:** Tracks `PKT3_CONTEXT_CONTROL`, `PKT3_CLEAR_STATE` (invalidates Context and SH shadow valid bits while preserving UCONFIG per GFX10.3 hardware semantics), and `PKT3_LOAD_{CONTEXT,SH,UCONFIG}_REG[_INDEX]` (resolves shadow VA through the captured BO table).
- **Bound shaders & `.defogger` provenance:** Combines `SPI_SHADER_PGM_LO/HI_{VS,PS}` into 48-bit GPU VAs, reads captured BO bytes, computes SHA-256, and matches against `.defogger` `SHADERS` entries (using `gpu bin <host_binary>` for exact host blob bytes) to report shader name and `file:line`. Captures `RSRC1`/`RSRC2` (Wave32 VGPR count) and `USER_DATA_{VS,PS}_0..15`.
- **RDNA2 descriptors:** Decodes `SQ_BUF_RSRC_WORD0..3` (`V#`), `SQ_IMG_RSRC_WORD0..7` (`T#`), and `SQ_IMG_SAMP_WORD0..3` (`S#`). When `fs_tex_table_va` (`USER_DATA_PS_0..1`) points into a captured BO, `gpu draw <n> state` decodes and displays `T#[0]` and `S#[0]`.
- **Render targets & depth/stencil:** Extracts `CB_COLOR0..7` (`BASE`/`BASE_EXT`, `INFO` format/swap/DCC/FMASK/fast-clear, `ATTRIB2` width×height, `ATTRIB3` swizzle mode, `CB_TARGET_MASK`, `CB_SHADER_MASK`, `CB_COLOR_CONTROL`) and `DB_Z_INFO` (`FORMAT`, `SW_MODE` at bits `[8:4]`), `DB_Z_{READ,WRITE}_BASE`, `DB_DEPTH_CONTROL` (`Z_ENABLE`, `Z_WRITE_ENABLE`, `ZFUNC`, `STENCIL_ENABLE`), `DB_DEPTH_SIZE_XY`.
- **Pipeline state:** Viewport (`PA_CL_VPORT_*`), scissor (`PA_SC_VPORT_SCISSOR_0_*`), blend (`CB_BLEND0_CONTROL`), rasterizer (`PA_SU_SC_MODE_CNTL` culling), primitive topology (`VGT_PRIMITIVE_TYPE`), vertex buffer (`USER_DATA_VS_0..2`), index buffer (`PKT3_INDEX_TYPE`, `PKT3_INDEX_BASE`, `DRAW_INDEX_2`), and submit EOP timestamps (`RELEASE_MEM` `data_sel == 3` + calibrated CPU ns).

## 3. Surface Decoder & RDNA2 Swizzle Addressing (`tools/defogger/ui/gpuimg.asm`)

Supported pixel formats: `RGBA8`, `BGRA8`, `R16G16B16A16F` (`RGBA16F`), `R32F`, `D32F`, `R10G10B10A2`.

Supported GFX10.3 swizzle modes (bit equations derived from Mesa AMD `addrlib` `src/amd/addrlib/src/gfx10/gfx10SwizzlePattern.h` (`NIBBLE01`, `NIBBLE2`, `NIBBLE3`, `PATINFO`), `src/amd/addrlib/src/gfx10/gfx10addrlib.cpp`, and `src/amd/common/ac_surface.c`):

| Swizzle Mode | Value | Tile / Macrotile (4 Bpp / 8 Bpp) | Bit Equation |
|---|---:|---|---|
| `SW_LINEAR` | 0 | Row-major (`pitch_bytes`) | `y * pitch + x * bpp` |
| `SW_256B_S` | 1 | 8×8 / 8×4 (256 B) | `NIBBLE01[2]` (4 Bpp), `NIBBLE01[3]` (8 Bpp) |
| `SW_256B_D` | 2 | 8×8 / 8×4 (256 B) | `NIBBLE01[2]` (4 Bpp), `NIBBLE01[7]` (8 Bpp) |
| `SW_64KB_Z` | 8 | 128×128 / 128×64 (64 KiB) | Morton Z-order interleave of `(x, y)` bits |
| `SW_64KB_S` | 9 | 128×128 / 128×64 (64 KiB) | `NIBBLE01[2/3]` + `NIBBLE2[3/4]` + high `(Y, X)` |
| `SW_64KB_D` | 10 | 128×128 / 128×64 (64 KiB) | `NIBBLE01[2/7]` + `NIBBLE2[3/4]` + high `(Y, X)` |
| `SW_64KB_Z_X` | 24 | 128×128 (64 KiB) | `SW_64KB_Z ^ ((pipe_xor & 0xff) << 8)` |

- **DCC-compressed surfaces:** When `CB_COLORi_INFO.DCC_ENABLE` is set (`dcc_en == 1`), `gpuimg_read_pixel` and `gpuimg_decode_xrgb` return `GPUIMG_ST_DCC_UNAVAIL`, render an explicit purple unavailable hatch/banner, and never fabricate pixel values.
- **Last-writer attribution:** Given per-draw RT snapshots, `gpuimg_find_last_writer` scans backward to report the exact draw index that last modified `(x, y)` (`GPUIMG_EV_EXACT`), or `unavailable` when snapshots are absent.

## 4. CLI Commands & GUI Viewer

```text
gpu bin <host_binary>                           # Load host binary for .defogger shader SHA-256 matching
gpu draws                                       # Per-draw summary & timeline with EOP timestamps
gpu draw <n> [state|shaders|rt|depth]           # Inspect draw N pipeline state, shaders, RTs, or depth
gpu image 0x<va> [RGBA8|BGRA8|RGBA16F|R32F|D32F|R10G10B10A2]  # Inspect surface pixels & DCC status (hex VA; non-hex paths index .defogger shader hashes)
```

Standalone CPU-rendered Wayland viewer (`defogger-gpuimg`, built via `./sapphire build --target sysv_x64 --prune tools/defogger/ui/gpuimg_gui.asm -o defogger-gpuimg` and tested strictly inside the headless `offscreen` Wayland sandbox):

```text
defogger-gpuimg [--img FILE] [--diff FILE] [--snap FILE]... [--width W] [--height H] \
          [--fmt FMT] [--sw MODE] [--dcc] [--kgpu FILE] [--win-w W] [--win-h H] [--app-id ID] [--selftest]
```

Controls: click or `h`/`j`/`k`/`l` move inspected pixel, `d` toggle side-by-side diff, `f` cycle format, `+`/`-` zoom, `n`/`p` select draw on timeline, `q`/`Esc` quit.

## 5. Capture Sources & Verification

- **Headless live GPU capture:** Presenting Wayland DMA-BUF examples (`aquarium`) require compositor `linux-dmabuf` support; for reproducible headless capture on real RDNA2 hardware, `tests/defogger/test_gpugfx.sh` (with `DEFOGGER_GPU_LIVE=1`) captures `examples/gpu/amd_hw_3d_cube.asm` (render-to-BO + readback) under `flock -w 600 /tmp/kdb-gpu.lock` with the fail-closed D-state guard from [`LANES.md`](LANES.md).
- **Offline & offscreen GUI gate:** `bash tests/defogger/test_gpugfx.sh` runs offline golden draw-state/shader-hash/`LOAD_*`/DCC checks, `defogger-gpuimg --selftest` (6 formats + `SW_64KB_Z` bijectivity + DCC + diff + last-writer), and headless `offscreen` Wayland screenshots (single+timeline, side-by-side diff, DCC banner, and exact 0-pixel cross-run determinism).
