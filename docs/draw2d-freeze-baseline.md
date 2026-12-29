# `std/draw2d/` Behavior Freeze Baseline (WISHLIST Section 2.1)

- **Date:** 2026-12-29
- **Git revision:** `597a420b`
- **Host CPU:** AMD Ryzen 9 7950X 16-Core Processor (`x86_64`, SSE2/SSE4.2/AVX2/FMA3/AVX-512F)
- **Host GPUs:** AMD Radeon RX 6700 XT (Navi 22, PCI `03:00.0`) + AMD Radeon 610M (Raphael, PCI `12:00.0`, `renderD129`)
- **Cross-arch emulator:** `qemu-aarch64` (`aapcs64` NEON bit-exact parity verified)
- **Oracle & benchmark harness:** [`tests/gfx/test_draw2d_freeze_baseline.sh`](../tests/gfx/test_draw2d_freeze_baseline.sh)

---

## 1. Twelve-Module Export & Struct Layout Inventory

All 12 modules under `std/draw2d/*.hydro` are Layer 1 freestanding (`module_version 1, 0, 0`), emit 0 bytes on import, and are pin-safe across all 6 ABIs. Totals: **36 exported structs**, **35 exported constants**, **3 exported function-pointer types**, **155 exported functions**.

### Summary Table

| Module | Regions | Structs | Consts | Types | Exported Functions | Internal `draw2d` Deps |
| --- | --- | ---: | ---: | ---: | ---: | --- |
| `atlas.hydro` | `text` | 2 | 0 | 0 | 4 | none |
| `blit.hydro` | `text`, `text_op`, `text_ui`, `text_aspect` | 9 | 2 | 0 | 38 | none |
| `blur.hydro` | `text` | 7 | 7 | 0 | 14 | `blit`, `color` |
| `color.hydro` | `rodata`, `text` | 0 | 0 | 0 | 9 | none |
| `geom.hydro` | `text` | 2 | 3 | 0 | 14 | none |
| `icon.hydro` | `text` | 1 | 0 | 0 | 2 | none |
| `motion.hydro` | `text` | 3 | 4 | 0 | 18 | none |
| `pixel.hydro` | `rodata`, `text`, `text_avx2` (`requires=avx2`) | 2 | 0 | 0 | 19 | none |
| `pixel_dispatch.hydro` | `text` | 0 | 0 | 3 | 12 | `pixel`, `std/arch/cpu.asm` |
| `sdf.hydro` | `text` | 5 | 5 | 0 | 11 | `blit` |
| `surface.hydro` | `text` | 5 | 14 | 0 | 10 | `blit`, `color` |
| `tonemap.hydro` | `text` | 0 | 0 | 0 | 4 | `color` |

---

### 1.1 `std/draw2d/atlas.hydro`
- **Structs (C layout, verified via `./hydro api --json`):**
  - `AtlasNode` (`size=8, align=2`): `x:u16@0, y:u16@2, width:u16@4, _pad:u16@6`
  - `Atlas` (`size=32, align=8`): `nodes:*AtlasNode@0, node_cap:u32@8, node_len:u32@12, width:u32@16, height:u32@20, used_area:u64@24`
- **Functions (4):** `init`, `reset`, `pack`, `occupancy`

### 1.2 `std/draw2d/blit.hydro`
- **Constants (2):** `MODE_OPAQUE=0`, `MODE_PREMUL=1`
- **Structs (9):**
  - `BlitSurface` (`size=40, align=8`): `pixels:u64@0, width:u32@8, height:u32@12, stride_px:u32@16, _pad:u32@20, clip_x0:i32@24, clip_y0:i32@28, clip_x1:i32@32, clip_y1:i32@36`
  - `BlitMaskView` (`size=16, align=8`): `ptr:u64@0, stride:u32@8, w:u16@12, h:u16@14`
  - `BlitCopyOp` (`size=24, align=4`): `sx:i32@0, sy:i32@4, dx:i32@8, dy:i32@12, w:u32@16, h:u32@20`
  - `BlitScaleOp` (`size=32, align=4`): `sx:i32@0, sy:i32@4, sw:u32@8, sh:u32@12, dx:i32@16, dy:i32@20, dw:u32@24, dh:u32@28`
  - `BlitRoundOp` (`size=32, align=4`): `sx:i32@0, sy:i32@4, dx:i32@8, dy:i32@12, w:u32@16, h:u32@20, radius_px:u32@24, mode:u32@28`
  - `BlitRect` (`size=16, align=4`): `x:i32@0, y:i32@4, w:i32@8, h:i32@12`
  - `Insets` (`size=16, align=4`): `left:i32@0, top:i32@4, right:i32@8, bottom:i32@12`
  - `Rect` (`size=16, align=4`): `x:i32@0, y:i32@4, w:i32@8, h:i32@12`
  - `AspectViewport` (`size=32, align=4`): `src_w:u32@0, src_h:u32@4, dst_w:u32@8, dst_h:u32@12, vp_x:i32@16, vp_y:i32@20, vp_w:u32@24, vp_h:u32@28`
- **Functions (38):**
  - `text`: `_blit_udiv64`, `_blit_isqrt64_round`, `mul255`, `premul_rgb`, `_blit_scale_premul`, `blend_over`, `surface_init`, `set_clip`, `fill_rect`, `blend_color_rect`, `lerp_rgb`, `premul_px`, `unpremul_px`, `premul_buffer`, `surface_validate`, `blend_straight_rect`, `vgrad_rect`, `_blit_rel_lum_10k`, `relative_luminance_u16`, `contrast_adjust_rgb`, `alpha_mask_strided`, `alpha_mask`, `alpha_mask_gamma`, `fill_round_rect_aa`, `fill_disc_aa`, `copy_opaque`, `copy_premul`, `scale_nearest`, `scale_bilinear`, `copy_rounded`
  - `text_op`: `fill_rect_op`, `blend_color_rect_op`
  - `text_ui`: `_blit_scale_subrect_premul`, `scale_nearest_premul`, `nine_slice`
  - `text_aspect`: `aspect_viewport_compute`, `aspect_unmap_point`, `aspect_rgba_to_bgra`
- **Overlap semantics:** `copy_opaque` and `copy_premul` support overlapping same-surface blits (`dst.pixels == src.pixels && dst.stride_px == src.stride_px && (dy > sy || (dy == sy && dx > sx))` iterates rows and columns in reverse).

### 1.3 `std/draw2d/blur.hydro`
- **Constants (7):** `MAX_RADIUS=128`, `FLAG_OPAQUE=1`, `FLAG_HAS_GRADE=2`, `SAT_SHIFT=8`, `SAT_MASK=0xFFF`, `BRI_SHIFT=20`, `BRI_MASK=0xFFF`
- **Structs (7):**
  - `ShadowSpec` (`size=32, align=4`): `x:i32@0, y:i32@4, width:i32@8, height:i32@12, corner_radius:i32@16, offset_y:i32@20, spread:i32@24, alpha:u32@28`
  - `ShadowSpecEx` (`size=40, align=4`): `ShadowSpec@0..28, offset_x:i32@32, color_rgb:u32@36`
  - `BlurBandSpec` (`size=24, align=8`): `pixels:u64@0, width:u32@8, height:u32@12, stride_px:u32@16, radius:u32@20`
  - `BlurPyramidPlan` (`size=24, align=4`): `shift_d:u32@0, r1:u32@4, r2:u32@8, r3:u32@12, dw:u32@16, dh:u32@20`
  - `BlurDownsampleSpec` (`size=32, align=8`): `dst_lin12:u64@0, box_x0:i32@8, box_y0:i32@12, box_w:u32@16, box_h:u32@20, shift_d:u32@24, flags:u32@28`
  - `BlurUpsampleSpec` (`size=56, align=8`): `src_lin12:u64@0, dw:u32@8, dh:u32@12, shift_d:u32@16, flags:u32@20, box_x0:i32@24, box_y0:i32@28, box_w:u32@32, box_h:u32@36, r_tl:u32@40, r_tr:u32@44, r_br:u32@48, r_bl:u32@52`
  - `BlurGaussRectSpec` (`size=72, align=8`): `box_x0:i32@0, box_y0:i32@4, box_w:u32@8, box_h:u32@12, r_tl:u32@16, r_tr:u32@20, r_br:u32@24, r_bl:u32@28, sigma_px:u32@32, flags:u32@36, scratch_ptr:u64@40, scratch_bytes:u64@48, src_x0:i32@56, src_y0:i32@60, src_w:u32@64, src_h:u32@68`
- **Functions (14):** `backdrop_linear_horiz_band`, `backdrop_linear_vert_band`, `box_separable`, `backdrop_linear`, `gaussian_css`, `draw_elevation_shadow_ex`, `draw_elevation_shadow`, `_blur_solve_radii`, `plan_pyramid`, `downsample_lin12`, `lin12_3pass`, `lin12_grade`, `upsample_lin12`, `gaussian_css_rect`

### 1.4 `std/draw2d/color.hydro`
- **Functions (9):** `to_linear12`, `from_linear12`, `blend_straight_over`, `blend_linear_over`, `lerp_linear_rgb`, `contrast_lut_ptr`, `linear_lut_ptrs`, `contrast_ink`, `scale_alpha`

### 1.5 `std/draw2d/geom.hydro`
- **Constants (3):** `Q16_SHIFT=16`, `Q16_ONE=65536`, `Q16_HALF=32768`
- **Structs (2):**
  - `RectI32` (`size=16, align=4`): `x0:i32@0, y0:i32@4, x1:i32@8, y1:i32@12`
  - `DamageRegion` (`size=32, align=8`): `rects:*RectI32@0, cap:u32@8, count:u32@12, bounds:RectI32@16`
- **Functions (14):** `mul_q16`, `div_q16`, `_geom_snap_edge`, `pt_to_px_rect`, `checked_surface_bytes`, `checked_view_bytes`, `rect_is_empty`, `rect_contains_pt`, `rect_union`, `rect_intersect`, `rect_inflate`, `damage_init`, `damage_clear`, `damage_add`

### 1.6 `std/draw2d/icon.hydro`
- **Structs (1):** `IconDesc` (`size=8, align=4`): `cov_off:u32@0, width:u16@4, height:u16@6`
- **Functions (2):** `get`, `dilate_bold`

### 1.7 `std/draw2d/motion.hydro`
- **Constants (4):** `Q16_ONE=65536`, `Q8_ONE=256`, `SCROLL_HALF_LIFE_MS=45`, `SCROLL_SETTLE_Q8=64`
- **Structs (3):**
  - `Tween` (`size=32, align=8`): `start_q16:u32@0, target_q16:u32@4, cur_q16:u32@8, active:u32@12, start_ns:u64@16, dur_ns:u64@24`
  - `SmoothScroller` (`size=32, align=8`): `pos_q8:i32@0, target_q8:i32@4, min_q8:i32@8, max_q8:i32@12, vel_q8:i32@16, active:u32@20, last_ns:u64@24`
  - `ScrollbarSpec` (`size=24, align=4`): `track_len:i32@0, viewport_len:i32@4, content_len:i32@8, scroll_pos:i32@12, min_thumb:i32@16, _pad0:i32@20`
- **Functions (18):** `ease_out_cubic`, `ease_in_out_cubic`, `ease_out_quad`, `progress_q16`, `lerp_i32`, `lerp_u32`, `step_toward_q16`, `tween_init`, `tween_set`, `tween_snap`, `tween_step`, `tween_alpha_u8`, `scroller_init`, `scroller_set_bounds`, `scroller_impulse`, `scroller_jump`, `scroller_step`, `scrollbar_thumb`

### 1.8 `std/draw2d/pixel.hydro`
- **Structs (2):**
  - `BlurDesc` (`size=48, align=8`): `dst:u64@0, src:u64@8, weights:u64@16, width:u64@24, height:u64@32, radius:u64@40`
  - `AtrousDesc` (`size=72, align=8`): `dst:u64@0, src:u64@8, normal:u64@16, depth:u64@24, width:u64@32, height:u64@40, step_size:u64@48, sigma_c:f32@56, sigma_n:f32@60, sigma_z:f32@64, _pad:u32@68`
- **Functions (19):**
  - `text` (baseline SSE2 / NEON): `rgba8_to_f32x4_linear`, `f32x4_to_rgba8_linear`, `rgba8_srgb_to_f32x4`, `f32x4_to_rgba8_srgb`, `color_mat3x3_f32x4`, `blur1d_h_f32x4`, `blur1d_v_f32x4`, `atrous_5x5_f32x4`, `swizzle_rb_row`, `swizzle_rb_rect`, `fill_u32_rect`, `premul_rgba8_to_bgra8`, `unpremul_bgra8_to_rgba8`
  - `text_avx2` (`requires=avx2`, x86-64 only):
    - Genuine AVX2 kernels (`vpshufb`/`vpbroadcastd`/`vzeroupper`): `swizzle_rb_row_avx2`, `swizzle_rb_rect_avx2`, `fill_u32_rect_avx2`
    - Baseline-forwarding stubs (`std/draw2d/pixel.hydro:610-618`, currently delegate directly to the baseline SSE2 `text` implementations): `rgba8_to_f32x4_linear_avx2`, `f32x4_to_rgba8_linear_avx2`, `color_mat3x3_f32x4_avx2`

### 1.9 `std/draw2d/pixel_dispatch.hydro`
- **Types (3):** `SwizzleRowFn`, `SwizzleRectFn`, `FillRectFn`
- **Functions (12):** `select_swizzle_argb_rgba_row`, `select_swizzle_argb_rgba_rect`, `select_fill_u32_rect`, `select_host_swizzle_argb_rgba_row`, `select_host_swizzle_argb_rgba_rect`, `select_host_fill_u32_rect`, `swizzle_argb_rgba_row`, `swizzle_argb_rgba_rect`, `fill_u32_rect`, `swizzle_argb_rgba_row_with_features`, `swizzle_argb_rgba_rect_with_features`, `fill_u32_rect_with_features`

### 1.10 `std/draw2d/sdf.hydro`
- **Constants (5):** `_SDF_BOX_X0=0`, `_SDF_BOX_Y0=8`, `_SDF_BOX_X1=16`, `_SDF_BOX_Y1=24`, `_SDF_BOX_R=32`
- **Structs (5):**
  - `SdfDiscRing` (`size=24, align=4`): `cx16:i32@0, cy16:i32@4, r16:u32@8, rim16:u32@12, fill_premul:u32@16, rim_premul:u32@20`
  - `SdfRoundRectVGrad` (`size=28, align=4`): `x:i32@0, y:i32@4, w:u32@8, h:u32@12, r16:u32@16, top_premul:u32@20, bot_premul:u32@24`
  - `SdfRoundRectBezel` (`size=56, align=4`): `x:i32@0, y:i32@4, w:u32@8, h:u32@12, r16:u32@16, border16:u32@20, top_premul:u32@24, bot_premul:u32@28, border_premul:u32@32, spec_premul:u32@36, sh_dx16:i32@40, sh_dy16:i32@44, sh_blur16:u32@48, sh_premul:u32@52`
  - `SdfSeg16` (`size=24, align=4`): `x0_16:i32@0, y0_16:i32@4, x1_16:i32@8, y1_16:i32@12, hw16:u32@16, premul_argb:u32@20`
  - `SdfRoundRectShadow` (`size=36, align=4`): `x:i32@0, y:i32@4, w:u32@8, h:u32@12, r16:u32@16, dx16:i32@20, dy16:i32@24, blur16:u32@28, shadow_premul:u32@32`
- **Functions (11):** `isqrt64_round`, `coverage16`, `combine_coverage`, `smoothstep_inv`, `_sdf_scale_premul`, `_sdf_rrect_dist16`, `disc_ring`, `round_rect_gradient`, `round_rect_bezel`, `segment_aa`, `round_rect_shadow`

### 1.11 `std/draw2d/surface.hydro`
- **Constants (14):** `BLIT_FLAG_PREMUL=1`, `BLIT_FLAG_BILINEAR=2`, `BLIT_FLAG_GLOBAL_ALPHA=4`, `BLIT_ALPHA_SHIFT=8`, `BLIT_ALPHA_MASK=0xFF00`, `BORDER_SIDE_TOP=1`, `BORDER_SIDE_RIGHT=2`, `BORDER_SIDE_BOTTOM=4`, `BORDER_SIDE_LEFT=8`, `BORDER_SIDE_ALL=15`, `BOX_FLAG_OUTSET_BEVEL=16`, `BOX_FLAG_INSET_RIM=32`, `BOX_BEVEL_WIDTH_SHIFT=6`, `BOX_BEVEL_WIDTH_MASK=0x3C0`
- **Structs (5):**
  - `RoundedBoxSpec` (`size=40, align=4`): `x:i32@0, y:i32@4, width:i32@8, height:i32@12, radius_px:i32@16, _pad:i32@20, fill_top:u32@24, fill_bottom:u32@28, border_color:u32@32, highlight_color:u32@36`
  - `CornerBoxSpec` (`size=56, align=4`): `x:i32@0, y:i32@4, width:i32@8, height:i32@12, radius_tl:i32@16, radius_tr:i32@20, radius_br:i32@24, radius_bl:i32@28, fill_top_argb:u32@32, fill_bottom_argb:u32@36, border_argb:u32@40, border_width_px:u32@44, border_sides_mask:u32@48, inner_highlight_argb:u32@52`
  - `RetinaBlitSpec` (`size=48, align=8`): `src_pixels:u64@0, src_width:u32@8, src_height:u32@12, src_stride_px:u32@16, dst_x:i32@20, dst_y:i32@24, dst_width:i32@28, dst_height:i32@32, corner_radius:i32@36, flags:u32@40, _pad:u32@44`
  - `CrossfadeRectSpec` (`size=48, align=8`): `prev_pixels:u64@0, next_pixels:u64@8, src_stride_px:u32@16, x:i32@20, y:i32@24, width:i32@28, height:i32@32, alpha_u8:u32@36, _pad:u64@40`
  - `CornerClipSpec` (`size=40, align=8`): `x:i32@0, y:i32@4, width:i32@8, height:i32@12, radius_tl:u32@16, radius_tr:u32@20, radius_br:u32@24, radius_bl:u32@28, buf:u64@32`
- **Functions (10):** `_corner_hits16`, `draw_bordered_box_ex`, `_draw_box_impl`, `draw_rounded_box`, `draw_bordered_box`, `blit_retina`, `crossfade_xrgb_rect`, `corner_clip_bytes`, `corner_clip_save`, `corner_clip_restore`

### 1.12 `std/draw2d/tonemap.hydro`
- **Functions (4):** `half_to_srgb_u8`, `half_to_alpha_u8`, `rgba16f_to_xrgb8888`, `rgba16f_to_argb8888`

---

## 2. Repository Call-Site Inventory

### `std/` (outside `std/draw2d/`)
- `std/font/glyf.hydro`: imports `blit`, `color`
- `std/font/glyf3_draw.hydro`: imports `blit`, `color`
- `std/vex/parse.hydro`: imports `color`
- `std/vex/rast.hydro`: imports `blit`, `color`, `blur`
- `std/vex/vex.hydro`: imports `blit`, `color`
- `std/manifest.toml` & `std/README.md`: metadata/index entries

### `tools/`
- `tools/defogger/ui/gpuimg_gui.asm`: imports `blit`
- `tools/defogger/ui/gui_driver.asm`: imports `blit`
- `tools/defogger/ui/raster.asm`: imports `blit` (delegates clamping & rect fills)
- `tools/glyf/main.asm`: imports `blit`, `color`, `blur`
- `tools/svg2sapphire.py`: generates `IconDesc` atlas tables compatible with `icon.hydro`
- `tools/run_suites.py`: registers `test_std_draw2d_pixel_int.sh`, `test_std_draw2d_motion.sh`, `test_draw2d_pixel_dispatch.sh`
- `tools/std_l1_inventory.py`: tracks `draw2d` as L1 freestanding

### `examples/`
- Zero direct `std/draw2d/` imports in `examples/` (examples use `std/bifrost/` or `std/font/`).

### `tests/`
- Dedicated `draw2d` suites: `test_draw2d_pixel_dispatch.sh`, `test_std_draw2d_motion.sh`, `test_std_draw2d_pixel_int.sh`, `test_std_gfx_2d.sh`, `test_std_gfx_aspect.sh`, `test_std_gfx_blur_surface.sh`, `test_std_gfx_geom.sh`, `test_std_gfx_sdf.sh`, `test_std_gfx_ui_ext.sh`, `test_std_gfx_win64.sh`, `test_std_icon.sh`, `test_std_math_fixed.sh`, `test_std_simd_geom_pixel.sh`, `test_std_simd.sh`, `test_std_pin_safety.sh`, `test_opt_safe.sh`, plus new `tests/gfx/test_draw2d_freeze_baseline.sh`.
- Consumer suites: `test_std_glyf.sh`, `test_std_glyf3.sh`, `test_std_vex.sh`, `test_std_vpk2.sh`.

---

## 3. Bifrost CPU Driver & `ui2d.hydro` Coverage Map (for Section 2.2)

- **`std/bifrost/ui2d.hydro`** (Layer 1 freestanding 2D GPU/CPU quad batcher, 48B `UiVertex`, 32B `UiBatch`, 16-deep inline scissor stack + caller-growable stack):
  - Already provides: `MODE_SOLID` (solid & 4-corner gradient rects), `MODE_SPRITE` (UV & texel-space `atlas_sprite`, `sprite_batch`, `atlas_batch`, `tilemap`, `nine_slice`, `three_slice` with pivot/scale/rotation/flip), `MODE_GLYPH_R8` / `MODE_SDF_GLYPH` / `MODE_MSDF_GLYPH` (glyphs + shadow), `MODE_DISC` (solid/textured discs), `MODE_ROUNDED` (SDF rounded rects), `MODE_SHADOW` (analytical rounded-rect shadow), `MODE_BORDER` (hollow rounded borders), `outline`, `polyline` (miter-joined strokes), and `bezier` (quadratic/cubic).
  - Sub-batch coalescing: contiguous draws sharing `(scissor, tex_table_va)` coalesce into a single `UiBatch`.
- **`std/bifrost/drivers/cpu.asm`** (portable software rasterizer + compute driver implementing `bt.DriverOps`):
  - Full `begin`/`finish`/`bind`/`constants`/`begin_pass`/`viewport`/`scissor`/`draw`/`draw_indirect`/`end_pass` pipeline with tiled rasterization (`TileJob`), deterministic 28.4 top-left coverage, 64-bit scissor, and bit-exact parity across `ShaderIR`, `SSE2`, `AVX2`, and `aapcs64 NEON`.
- **Gaps relative to `std/draw2d/`** (staying CPU-native or needing bridges in Section 2.2+):
  - `atlas.hydro` (Skyline packer), `geom.hydro` (Q16.16/DamageRegion), `motion.hydro` (tweens/scrollers), `icon.hydro` (`dilate_bold`), `tonemap.hydro` (f16->sRGB), `color.hydro` (linear12 LUTs / contrast), `blur.hydro` (multi-pass linear12 backdrop/Gaussian blur), `surface.hydro` (`CornerClipSpec` save/restore, `crossfade_xrgb_rect`, `draw_bordered_box_ex` bevels), `blit.hydro` (in-place overlapping blits, `aspect_rgba_to_bgra`), and `pixel.hydro` / `pixel_dispatch.hydro` (SIMD row/rect swizzle/fill/f32x4/atrous kernels).

---

## 4. Frozen CPU Reference Hashes & Timings

Recorded from `bash tests/gfx/test_draw2d_freeze_baseline.sh` on 2026-12-29 (`597a420b`). All 16 FNV-1a 64-bit hashes are **100% bit-identical** across `sysv_x64` (SSE2 + AVX2) and `aapcs64` (NEON via `qemu-aarch64`).

### 4.1 Deterministic Reference Checksums (FNV-1a 64-bit)

| Case | Coverage | Frozen Hash (x86-64 SSE2/AVX2 == AArch64 NEON) |
| --- | --- | --- |
| `empty_clip` | Zero/negative dims, OOB, 4-edge partial clip, guard pixels (`0xCAFEBABE`) | `68285301d7ed7275` |
| `odd_stride` | `37×29` (`stride=43`), sentinel padding (`0xDEADBEEF`), `blit` + `pixel_dispatch` SSE2==AVX2 | `c054cb2ed1f0aa29` |
| `alpha_bounds` | Alpha `{0, 1, 127, 128, 254, 255}` across `blit`, `color`, `pixel` premul/straight | `c2b19293dabf31f0` |
| `overlap_blits` | Independent 4-direction (`+x/+y`, `-x/+y`, `+x/-y`, `-x/-y`) + same-row (`+x/0`) overlaps for BOTH `copy_opaque` and `copy_premul` (`stride=67`), each verified against snapshot reference | `f03cc863baecc5bc` |
| `glyf_draw2d` | `std/font/glyf3` + `glyf3_draw.draw_run` on `80×32` (`stride=83`, clipped) | `680bc49d9fd057e3` |
| `icon_draw2d` | `icon.get`, `icon.dilate_bold` (`dst_stride=13`), `alpha_mask`/`_gamma`/`_strided` | `31e642b690d5d262` |
| `vex_draw2d` | `std/vex/vex.render` multi-primitive doc onto `64×64` (`stride=67`) | `ad7e32310a7ad1f7` |
| `blur` | `draw_elevation_shadow_ex`, `box_separable`, `gaussian_css`, `plan_pyramid`, `gaussian_css_rect` | `ff461195edf4d9b5` |
| `sdf` | `disc_ring`, `round_rect_gradient`, `round_rect_bezel`, `segment_aa`, `coverage16`, `smoothstep_inv` | `09668315279c406e` |
| `surface` | `draw_rounded_box`, `draw_bordered_box_ex`, `blit_retina`, `crossfade_xrgb_rect`, `corner_clip_*` | `fc68b3f74a7eafbe` |
| `tonemap` | `half_to_srgb_u8`, `half_to_alpha_u8`, `rgba16f_to_xrgb8888`, `rgba16f_to_argb8888` | `c0dc3996c2fece9b` |
| `atlas` | `init`, 8 mixed `pack` rects, `occupancy`, `reset` | `bfe1bb2640dde80c` |
| `color` | Full 0..255 `to_linear12`/`from_linear12` roundtrip, `lerp_linear_rgb`, `contrast_ink` | `78e6634efca24b70` |
| `geom` | `mul_q16`, `div_q16`, `pt_to_px_rect`, `checked_*_bytes`, `rect_*`, `damage_*` | `6cc4d1bc0e052a24` |
| `motion` | `ease_*`, `lerp_*`, `step_toward_q16`, `tween_*`, `scroller_*`, `scrollbar_thumb` | `6fdc07f8bdc9526c` |
| `pixel_parity` | Odd `n=1027` `rgba8_to_f32x4`, `f32x4_to_rgba8`, `color_mat3x3` (incl. forwarding `_avx2` parity), sRGB, `swizzle_rb_row` (SSE2==AVX2 via `cpu.FEAT_AVX2=8`) | `29addef98a73cd07` |

### 4.2 Representative CPU Timings (`sysv_x64`, AMD Ryzen 9 7950X)

Note: `fill_u32_rect_256x256_avx2`, `swizzle_row_65536_avx2`, and `swizzle_rect_odd_avx2` execute genuine AVX2 kernels selected via `cpu.FEAT_AVX2` (`8`, gated on `cpu.has_avx2()`). `rgba8_to_f32_65536_avx2` calls `pixel.rgba8_to_f32x4_linear_avx2`, which currently forwards to the baseline SSE2 kernel (`std/draw2d/pixel.hydro:610-612`).

| Benchmark | Workload | Path | Iterations | ns / op | Throughput |
| --- | --- | --- | ---: | ---: | ---: |
| `fill_rect_256x256_scalar` | `256×256` fill (`blit.fill_rect`) | Scalar | 200 | 36,662 ns | 1.79 Gpx/s |
| `fill_u32_rect_256x256_base` | `256×256` fill (`pixel_dispatch`, `feat=0`) | SSE2 | 200 | 6,177 ns | 10.61 Gpx/s |
| `fill_u32_rect_256x256_avx2` | `256×256` fill (`pixel_dispatch`, `FEAT_AVX2=8`) | AVX2 | 200 | 3,434 ns | 19.08 Gpx/s |
| `swizzle_row_65536_base` | `65,536` px RB swizzle (`feat=0`) | SSE2 | 200 | 9,021 ns | 7.26 Gpx/s |
| `swizzle_row_65536_avx2` | `65,536` px RB swizzle (`FEAT_AVX2=8`) | AVX2 | 200 | 3,029 ns | 21.64 Gpx/s |
| `swizzle_rect_odd_base` | `253×251`, `stride=259` (`feat=0`) | SSE2 | 200 | 9,840 ns | 6.45 Gpx/s |
| `swizzle_rect_odd_avx2` | `253×251`, `stride=259` (`FEAT_AVX2=8`) | AVX2 | 200 | 3,318 ns | 19.14 Gpx/s |
| `rgba8_to_f32_65536_base` | `65,536` px `rgba8_to_f32x4_linear` | SSE2 | 100 | 374,645 ns | 175 Mpx/s |
| `rgba8_to_f32_65536_avx2` | `65,536` px `rgba8_to_f32x4_linear_avx2` | SSE2 (fwd) | 100 | 368,389 ns | 178 Mpx/s |
| `blend_color_64x64_scalar` | `64×64` `blit.blend_color_rect` | Scalar | 200 | 49,664 ns | 82.5 Mpx/s |
| `copy_premul_64x64_scalar` | `64×64` `blit.copy_premul` | Scalar | 200 | 52,695 ns | 77.7 Mpx/s |
| `sdf_bezel_64x64_scalar` | `56×56` `sdf.round_rect_bezel` | Scalar | 50 | 237,928 ns | 13.2 Mpx/s |
| `blur_gauss_64x64_scalar` | `56×56` `blur.gaussian_css_rect` (`sigma=4`) | Scalar | 50 | 356,650 ns | 8.8 Mpx/s |
| `vex_render_64x64_scalar` | `64×64` `vex.render` (3 primitives) | Scalar | 20 | 116,165 ns | 35.3 Mpx/s |

---

## 5. Separate GPU & Bifrost Reference Frames / Batch Counts

Captured live on this machine (`Radeon 610M` RDNA2 `renderD129` with `POWER_LOW` + `DEV_FLAG_VALIDATE_PM4`, zero `amdgpu` kernel errors) alongside Bifrost's CPU rasterizer. Submitted batch counts are reported separately from caller `max_batches` buffer capacities:

| Suite | Scene | Submitted Batches | Capacity (`max_batches`) | Backend / Target | Reference Hash / Result |
| --- | --- | --- | --- | --- | --- |
| `tests/test_bifrost_ui_bundle.sh` | `64×64` RGBA8 UI2D scene (4 quads: solid panel, rounded button, disc, hollow border; 16 verts / 24 indices) | **1 `UiBatch`** | 16 | `driver_cpu` `sysv_x64` (`ShaderIR == SSE2 == AVX2`) & `aapcs64` (`ShaderIR == NEON`) | `BUNDLE_HASH=f8167539b4405c6d` (bit-identical) |
| `tests/test_bifrost_ui_bundle.sh` | Same `64×64` UI2D scene | **1 `UiBatch`** | 16 | Live AMD RDNA2 (`610M`, `VALIDATE_PM4`) | `AMD_MAX_DIFF=0` (exact pixel match vs CPU) |
| `tests/test_bifrost_ui2d_live.sh` | `256×256` 3D (Pass 1) + UI2D HUD (Pass 2: rects, sprite, R8 glyphs, nested scissor, disc, atlas sprites, atlas/sprite batches, polyline, beziers, tilemaps) | **7 `UiBatch`es** (Pass 2 HUD) + 1 draw (Pass 1 3D) | 32 | `driver_cpu` `sysv_x64` (SSE2) & `aapcs64` (NEON) | `UI2D_HASH=9e96fa1049e2bef` (bit-identical) |
| `tests/test_bifrost_ui2d_live.sh` | Same `256×256` 3D + UI2D HUD | **7 `UiBatch`es** (Pass 2 HUD) + 1 draw (Pass 1 3D) | 32 | Live AMD RDNA2 (`610M`, `VALIDATE_PM4`) | `UI2D_HASH=2a7619120bab68c8` (0 kernel errors) |
| `tests/test_bifrost_cpu_raster.sh` | Adversarial 28.4 top-left / clip / odd-scissor / thin-tri suite | N/A (direct `bf.draw`) | N/A | `driver_cpu` (`NEON == SSE2 == AVX2`) | `RASTER_H=7b2f3217042a2420` (bit-identical) |
