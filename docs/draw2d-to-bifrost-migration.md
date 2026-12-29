# draw2d to Bifrost operation migration

This is the authoritative Section 2.2 mapping for every exported symbol in the twelve frozen `std/draw2d/*.hydro` modules. The frozen implementation, call sites, layouts and reference hashes remain in [the freeze baseline](draw2d-freeze-baseline.md). The old modules are deliberately untouched; Section 2.3 migrates consumers and Section 2.4 removes the old modules. Do not import a forwarding layer. The shared rendering API is `std/bifrost/ui2d.hydro` (also exposed as `ui_*` in `std/bifrost/ergo.asm`), backed by the same CPU/GPU Bifrost drivers. CPU kernels live under `std/bifrost/drivers/`, not in a second renderer.

## Common migration rules

- Bifrost UI colors are `0xRRGGBBAA`; draw2d pixel/descriptor colors are `0xAARRGGBB` (little-endian memory is `BB GG RR AA`). `ui2d.rgba_from_argb` and `argb_from_rgba` convert numeric values; `ui2d.premul_rgba` premultiplies straight RGBA. `color.premul_px`, `unpremul_px`, `premul_rgb`, `premul_buffer`, `scale_premul`, `blend_over` and `lerp_rgb` preserve draw2d ARGB arithmetic. `ui2d.rect` and `rect_grad` take straight colors and blend according to the pipeline (`bt.BLEND_ALPHA` or `bt.BLEND_PREMUL`); `ui2d.scale_rgba` scales all four channels. Do not premultiply a UI tint twice.
- `ui2d` uses float screen coordinates, a top-left origin and half-open rectangles, `bt.Rect` scissor (`x,y,w,h`), painter order and 48-byte `UiVertex`; draw2d uses integer pixel coordinates, `BlitSurface`'s signed end-exclusive clip `clip_x0/y0/x1/y1`, and a row stride in **pixels**. `ui2d.begin` initializes the viewport; `push_scissor` intersects with its parent and `pop_scissor` restores it. Invalid Bifrost descriptors return `bt.ERR_INVALID`; full batches return `bt.ERR_OVERFLOW` (ordered runs reserve atomically); empty geometry returns `bt.OK`. Legacy void drawing functions silently skipped invalid/empty inputs; callers relying on that behavior must validate explicitly. Bifrost `bt.OK = 0`, `bt.ERR_INVALID = -1`, `bt.ERR_OVERFLOW = -5`.
- `BlitSurface` is not a Bifrost public type: resources are `bt.Buffer`/`bt.Texture` and CPU kernels take caller-owned `(pointer, stride_px, dimensions)`. Use `ui2d` for drawing; use `bf.copy` for resource transfer (`bt.Copy`), `bf.new_texture`/`bf.upload_tex_mip` for uploads, and `ui2d.bind_texture` for sprite/glyph resources. `bt.Texture` has `width,height,pitch,format`; `bt.Copy` is 48 bytes (`src_va,dst_va,bytes,src_pitch,dst_pitch,width,height,kind`). Pitches in `bf.copy` are **bytes**; 2D copy `width` is bytes, not pixels. `bt.CopyKind.FILL_U32` fills a multiple-of-four byte count; a remainder is ignored. CPU `bf.copy` uses the feature-gated pixel fill; it is not a surface blitter.
- `ui2d.sprite` uses `UiSprite` (56 bytes), with UVs in normalized `[0,1]` coordinates, a pivot and optional flip; `atlas_sprite`/`atlas_batch` use `UiAtlasPage` (16 bytes) and texel-space `UiAtlasSprite` (64 bytes), clamping inset to keep a valid UV rect. `UiAtlasPage.inset` is in texels; it is not the old `BlitScaleOp`'s source origin. `UiNineSlice` (72 bytes) and `UiThreeSlice` (56 bytes) take outer/inner UVs and pixel padding; `UiTilemap` (64 bytes) uses row-major `u32` indices and `TILE_NONE=0xFFFFFFFF` for empty cells. `ui2d.bind_texture` supplies a sampler filter (`bt.Filter.NEAREST` versus `bt.Filter.LINEAR`); `ui2d` does not silently choose bilinear for a nearest request.
- R8 glyphs use `glyph_r8`, SDF glyphs `glyph_sdf`, MSDF glyphs `glyph_msdf`; `UiGlyph` (40 bytes) supports a shadow emitted first at `(x+1,y+1)`. GLYF shaping and VEX parsing stay in `std/font` and `std/vex`; their rendering adapters belong in Bifrost, not in the parser dependency graph. The icon table is binary-compatible: `ui2d_ops.IconDesc` is 8 bytes, align 4, `cov_off:u32@0,width:u16@4,height:u16@6`; keep generated tables unchanged, just change the consumer import in Section 2.3.
- `ui2d` SDF primitives are shader coverage rather than draw2d's 16-sample/16.16 fixed-point implementation. Rounded rects use `clamp(0.5-distance,0,1)`; discs use `clamp((1-r²)*32,0,1)`; `disc_ring` masks a complementary inner disc and optionally draws the inner fill. A zero rim draws the fill; a rim at least the radius draws only the rim, solid to the center; a transparent nonzero rim leaves the rim area untouched (only the inner fill is drawn when it exists). `rect_rounded_grad` interpolates RGBA in shader space; draw2d gradients interpolate linear12, with rounding differences at boundaries. `shadow` is analytical (`blur_px` minimum 1, pad `2*blur`); it is not the old elevation shadow's hard spread rectangle. `rect_border` is a hollow rounded SDF; `polyline` uses bounded miter joins and butt caps, not overlapping segment quads. Rendered comparisons use documented tolerance; CPU resource/data helpers preserve exact frozen values except the intentional HDR overflow fix below.
- `sprite_crossfade` preserves RGB and scales only tint alpha: when both sprites are visible, previous is the opaque/fully tinted base and next is drawn over it with `alpha`; when only one is visible, its own alpha is scaled by `255-alpha` (previous) or `alpha` (next). Both empty draws nothing. This keeps identical opaque white sprites white at midpoint in straight-alpha compositing; it is not a linear RGB crossfade. Use the same currently bound texture table. For distinct textures, explicitly bind and issue separate sprites in painter order, or pack both into one atlas; never change the texture underneath an already emitted batch. The old `crossfade_xrgb_rect` linearly interpolates RGB in linear12 and writes XRGB (`A=255`); Bifrost compositing is not that operation. For an exact CPU value use `color.lerp_linear_rgb` and set `A=255` explicitly.
- `ergo_post.PostChain` is HDR bloom/tonemap, not the old per-half-float LUT: it uses `TonemapMode.ACES/AGX/AGX_PUNCHY/KHRONOS_PBR_NEUTRAL`. `ui2d_ops.half_to_srgb_u8` and `rgba16f_to_{xrgb,argb}8888` retain the old transfer independently of GPU initialization, except for an intentional overflow fix: bright valid half-floats (for example `0x7bff` / 65504.0) now use `u64` for `v*4095` before division; the frozen `std/draw2d/tonemap.hydro` narrows that product to `u32` and can incorrectly wrap to a dark value. Bifrost clamps to `4095` and returns `255` for such values. Negative/NaN map to 0, positive infinity to 255, the RGB transfer is Reinhard `v/(1+v)` followed by linear12 sRGB, and alpha is linear 0..1 rounding, not the RGB transfer.
- `color.hydro`, `geom.hydro`, `motion.hydro` are retained independent data/math helpers under Bifrost (no font/vector/parser imports). They are canonical for Section 2.3; their public layouts and symbols are unchanged. `ui2d_ops.hydro` contains atlas, icon, aspect and half-float data operations. `drivers/cpu_pixel.hydro` and `drivers/cpu_pixel_dispatch.hydro` contain opt-in scalar/SIMD and feature-dispatch kernels; `drivers/cpu.asm` emits `pixel` as part of `core` and actually uses the dispatch for `bt.CopyKind.FILL_U32`. x86 probes `cpu.has_avx2()` before AVX2; `cpu.FEAT_AVX2=8`; ARM64 always selects NEON without a probe. Forced feature selectors are for callers that already probed; never force AVX2 on a host without that feature.

## Atlas

| draw2d symbol | Exact Bifrost replacement / disposition |
| --- | --- |
| `AtlasNode` | `ui2d_ops.AtlasNode`: unchanged 8 bytes, align 2, `x:u16@0,y:u16@2,width:u16@4,_pad:u16@6`. |
| `Atlas` | `ui2d_ops.Atlas`: unchanged 32 bytes, align 8, `nodes:*AtlasNode@0,node_cap:u32@8,node_len:u32@12,width:u32@16,height:u32@20,used_area:u64@24`. Skyline allocation, not `ui2d.UiAtlasPage` (which only describes UVs). |
| `init` | `ui2d_ops.atlas_init`; `bool`, `size_wh` packs `width` low and `height` high, max 65535 per axis, requires nonnil caller nodes and nonzero capacity. |
| `reset` | `ui2d_ops.atlas_reset`; resets skyline and used area, unchanged. |
| `pack` | `ui2d_ops.atlas_pack`; `i64`: `1` packed, `0` does not fit, `-1` invalid; `out_xy[0]=x, [1]=y`. Unchanged skyline ordering. |
| `occupancy` | `ui2d_ops.atlas_occupancy`; permille `0..1000`, unchanged. |

## Blit

| draw2d symbol | Exact Bifrost replacement / disposition |
| --- | --- |
| `MODE_OPAQUE=0` | `bt.BLEND_OPAQUE=0`; explicit replacement, no draw2d mode type. |
| `MODE_PREMUL=1` | `bt.BLEND_PREMUL=2`; **not** `bt.BLEND_ALPHA=1`. `1` is not portable across the two enums. |
| `BlitSurface` | Intentionally removed; use `bt.Buffer`/`bt.Texture` plus caller `(pointer,stride_px,width,height)`. No implicit global surface or clip. |
| `BlitMaskView` | Intentionally removed; use caller `(u8*, stride, w,h)` plus `ui2d.UiGlyph` and an R8 texture, or `ui2d_ops.icon_get` for packed icon tables. |
| `BlitCopyOp` | Intentionally removed; `bt.Copy` for resource copies or `ui2d.UiSprite` for draws; `sx,sy,dx,dy,w,h` become source UVs and destination screen rect. |
| `BlitScaleOp` | Intentionally removed; `ui2d.UiSprite` (UVs/destination) plus `bt.Filter.NEAREST`/`LINEAR`. |
| `BlitRoundOp` | Intentionally removed; `ui2d.UiSprite` for the textured draw; a rectangular scissor and a separate rounded draw cannot mask a textured sprite. No direct rounded textured-copy operation exists: implement a shader mask (or bake a rounded alpha mask into the texture); `ui2d.disc` supports circular texture masking only, not a rounded rectangle. |
| `BlitRect`, `Rect` | `bt.Rect` for scissor (`w,h` unsigned) or `geom.RectI32` for inclusive/exclusive pixel bounds; `ui2d` takes scalar `x,y,w,h`. |
| `Insets` | `ui2d.UiNineSlice.pad_l/t/r/b`; `UiThreeSlice.pad_l/r`. |
| `AspectViewport` | `ui2d_ops.AspectViewport`: unchanged 32-byte layout, `src_w,src_h,dst_w,dst_h,vp_x,vp_y,vp_w,vp_h` at offsets `0,4,8,12,16,20,24,28`. |
| `_blit_udiv64` | Intentionally removed private implementation detail; Hydro `/` for unsigned `u64`, with its documented zero-divisor result `0`. |
| `_blit_isqrt64_round` | `std/math/fixed.hydro:isqrt_64` for floor; draw2d's rounded variant intentionally removed (round when `n-x*x > x`). |
| `mul255` | `ui2d.mul255`; unchanged `(a*b+128+((a*b+128)>>8))>>8`, inputs masked to 8 bits. |
| `premul_rgb` | `color.premul_rgb`; unchanged RGB24 + alpha, alpha clamped to 255. |
| `_blit_scale_premul` | `color.scale_premul`; unchanged 8-bit per-channel rounding. |
| `blend_over` | `color.blend_over`; unchanged source-over of premultiplied ARGB with saturation. |
| `surface_init`, `set_clip` | Intentionally removed; `ui2d.begin`/`push_scissor` for drawing; `bf.new_buffer`/`new_texture` for storage. |
| `fill_rect`, `fill_rect_op` | `ui2d.rect` (painter draw), or `drivers/cpu_pixel_dispatch.hydro:fill_u32_rect` for raw pixels; packed `dims_wh=(height<<32)|width`. |
| `blend_color_rect`, `blend_color_rect_op` | `ui2d.rect` with `bt.BLEND_PREMUL`; convert ARGB to RGBA, do not premultiply again. |
| `lerp_rgb` | `color.lerp_rgb`; unchanged ARGB encoded-space rounding. |
| `premul_px`, `unpremul_px`, `premul_buffer` | `color.premul_px`, `color.unpremul_px`, `color.premul_buffer`; unchanged zero-alpha and 255 behavior. |
| `surface_validate` | Intentionally removed; use `geom.checked_view_bytes` (returns `0` for invalid), `bf` resource bounds validation and explicit Bifrost status codes. |
| `blend_straight_rect` | `ui2d.rect` with `bt.BLEND_ALPHA` and straight RGBA; or `color.premul_px` + `ui2d.rect` with `bt.BLEND_PREMUL`. |
| `vgrad_rect` | `ui2d.rect_grad`: `c_tl=c_tr=top`, `c_bl=c_br=bottom`. Bifrost interpolates encoded RGBA, not linear12. |
| `_blit_rel_lum_10k` | Intentionally removed private scalar; use `color.contrast_ink` for contrast choice. |
| `relative_luminance_u16`, `contrast_adjust_rgb` | Intentionally removed as draw2d-specific policy; `color.contrast_ink` retains the canonical ink choice. Applications needing a custom ratio must retain their own policy. |
| `alpha_mask_strided`, `alpha_mask`, `alpha_mask_gamma` | `ui2d.glyph_r8` (R8 coverage texture; `UiGlyph`), `ui2d_ops.icon_get`/`icon_dilate_bold` for tables. Gamma LUT is not implicitly applied; bake it into coverage during migration. |
| `fill_round_rect_aa` | `ui2d.rect_rounded` (`UiRectRounded`: 24 bytes; `x,y,w,h,radius_px,rgba`). Shader AA vs old fixed-point coverage. |
| `fill_disc_aa` | `ui2d.disc` (`UiDisc`: 40 bytes; center `cx,cy`, radius, RGBA). |
| `copy_opaque`, `copy_premul` | `ui2d.sprite` (premul/opaque pipeline) for drawing; `bf.copy` for opaque resource transfer. Same-allocation overlapping blits are **not** a guaranteed `bf.copy` operation; use separate source/destination buffers or explicit ordered sprite draws. |
| `scale_nearest`, `scale_bilinear` | `ui2d.sprite` plus `bt.Filter.NEAREST`/`LINEAR`; UVs derived from source rect / source dimensions. Sampling centers and edge rounding are not draw2d's fixed-point formula. |
| `copy_rounded` | `ui2d.sprite` plus a custom rounded-rectangle shader mask or baked texture alpha; rectangular `push_scissor` and independent `rect_rounded` draws do not mask a sprite. No byte-identical rounded copy exists. |
| `_blit_scale_subrect_premul`, `scale_nearest_premul` | `ui2d.sprite`/`atlas_sprite` plus tint and `bt.BLEND_PREMUL`; source rect becomes UVs. |
| `nine_slice` | `ui2d.nine_slice`; `UiNineSlice` explicit UVs and padding; no texture pointer in the op. |
| `aspect_viewport_compute`, `aspect_unmap_point`, `aspect_rgba_to_bgra` | `ui2d_ops.aspect_viewport_compute`, `aspect_unmap_point`, `aspect_rgba_to_bgra`; exact integer floor/center/letterbox behavior retained. |

## Blur

| draw2d symbol | Exact Bifrost replacement / disposition |
| --- | --- |
| `MAX_RADIUS=128` | `drivers/cpu_pixel.hydro:box_separable` clamps radius to 128; no public constant (intentional removal). |
| `FLAG_OPAQUE=1`, `FLAG_HAS_GRADE=2` | Intentionally removed flags: `ergo_post.PostParams`/`PostChain` select HDR/bloom/tonemap passes explicitly; `PostParams` does not expose saturation or brightness and CPU `box_separable` does not grade. |
| `SAT_SHIFT=8`, `SAT_MASK=0xFFF`, `BRI_SHIFT=20`, `BRI_MASK=0xFFF` | Intentionally removed packed linear12 grade bit layout. `ergo_post.PostParams` has no saturation or brightness controls; implement an explicit color-grade shader/pass (or retain the CPU grade policy) rather than substituting exposure or gamma. |
| `ShadowSpec`, `ShadowSpecEx` | `ui2d.UiShadow` (24 bytes) for analytical shadow; `x,y,w,h,blur_px,rgba`. Offset is applied to `x,y`; `spread`, hard mask and corner-radius fields are intentionally removed. |
| `BlurBandSpec` | `drivers/cpu_pixel.hydro:BlurBand` (24 bytes) for band APIs; fields `pixels:u64@0,width:u32@8,height:u32@12,stride_px:u32@16,radius:u32@20`. |
| `BlurPyramidPlan`, `BlurDownsampleSpec`, `BlurUpsampleSpec`, `BlurGaussRectSpec` | Intentionally removed fixed linear12 pyramid descriptors; `ergo_post.PostChain` owns HDR/bloom/downsample resources, `PostParams` configures the chain. No implicit scratch/caller surface. |
| `backdrop_linear_horiz_band`, `backdrop_linear_vert_band` | `drivers/cpu_pixel.hydro:backdrop_linear_horiz_band`, `backdrop_linear_vert_band`; same edge clamping and packed ARGB rounding. |
| `box_separable`, `backdrop_linear`, `gaussian_css` | `drivers/cpu_pixel.hydro:box_separable`, `backdrop_linear`, `gaussian_css`; exact legacy CPU box behavior, caller scratch `max(width,height)` u32s. Radius clamps to 128; CSS sigma maps to `(3*sigma-1)/2`. |
| `draw_elevation_shadow_ex`, `draw_elevation_shadow` | `ui2d.shadow`; analytical SDF differs from old hard spread and original's ignored corner radius. |
| `_blur_solve_radii`, `plan_pyramid`, `downsample_lin12`, `lin12_3pass`, `lin12_grade`, `upsample_lin12`, `gaussian_css_rect` | Intentionally removed legacy linear12 pyramid implementation; use `ergo_post.PostChain` / `PostParams` plus `post_init/post_record` and caller-owned targets for HDR/bloom/tonemap, not linear12 grade. `PostParams` exposes threshold, knee, bloom intensity, exposure, inverse gamma and blur passes; add an explicit saturation/brightness grade pass if required. `drivers/cpu_pixel.hydro:blur1d_h_f32x4`/`blur1d_v_f32x4` provide exact separable f32 kernels when data-level control is needed. |

## Color, geometry and motion (retained helpers)

| draw2d symbol | Exact Bifrost replacement / disposition |
| --- | --- |
| `color.to_linear12`, `color.from_linear12` | `std/bifrost/color.hydro:to_linear12`, `from_linear12`; same 256-entry sRGB/4096-entry linear LUTs and saturation. |
| `color.blend_straight_over`, `blend_linear_over`, `lerp_linear_rgb`, `contrast_lut_ptr`, `linear_lut_ptrs`, `contrast_ink`, `scale_alpha` | Same names in `std/bifrost/color.hydro`; exact layouts, alpha-weighted linear12 arithmetic and `contrast_ink` policy retained. |
| `geom.Q16_SHIFT=16`, `Q16_ONE=65536`, `Q16_HALF=32768` | `std/bifrost/geom.hydro:Q16_SHIFT`, `Q16_ONE`, `Q16_HALF`; unchanged. |
| `geom.RectI32` | `geom.RectI32`: 16 bytes align 4, `x0,y0,x1,y1@0,4,8,12`, end-exclusive. |
| `geom.DamageRegion` | `geom.DamageRegion`: 32 bytes align 8, `rects:*RectI32@0,cap:u32@8,count:u32@12,bounds:RectI32@16`. |
| `geom.mul_q16`, `div_q16`, `_geom_snap_edge`, `pt_to_px_rect`, `checked_surface_bytes`, `checked_view_bytes`, `rect_is_empty`, `rect_contains_pt`, `rect_union`, `rect_intersect`, `rect_inflate`, `damage_init`, `damage_clear`, `damage_add` | Same names in `std/bifrost/geom.hydro`. `checked_*` return `0` on invalid; damage is caller-backed and atomically coalesces touching regions. |
| `motion.Q16_ONE=65536`, `Q8_ONE=256`, `SCROLL_HALF_LIFE_MS=45`, `SCROLL_SETTLE_Q8=64` | Same names/values in `std/bifrost/motion.hydro`. |
| `motion.Tween` | `motion.Tween`: 32 bytes align 8; `start_q16,target_q16,cur_q16,active@0,4,8,12;start_ns,dur_ns@16,24`. |
| `motion.SmoothScroller` | `motion.SmoothScroller`: 32 bytes align 8; `pos_q8,target_q8,min_q8,max_q8,vel_q8,active@0,4,8,12,16,20;last_ns@24`. |
| `motion.ScrollbarSpec` | `motion.ScrollbarSpec`: 24 bytes align 4; `track_len,viewport_len,content_len,scroll_pos,min_thumb,_pad0@0,4,8,12,16,20`. |
| `motion.ease_out_cubic`, `ease_in_out_cubic`, `ease_out_quad`, `progress_q16`, `lerp_i32`, `lerp_u32`, `step_toward_q16`, `tween_init`, `tween_set`, `tween_snap`, `tween_step`, `tween_alpha_u8`, `scroller_init`, `scroller_set_bounds`, `scroller_impulse`, `scroller_jump`, `scroller_step`, `scrollbar_thumb` | Same names in `std/bifrost/motion.hydro`; Q16/Q8 and time semantics unchanged. |

## Icon

| draw2d symbol | Exact Bifrost replacement / disposition |
| --- | --- |
| `IconDesc` | `ui2d_ops.IconDesc`: unchanged 8 bytes align 4, `cov_off:u32@0,width:u16@4,height:u16@6`; generated SVG atlas tables remain binary-compatible. |
| `get` | `ui2d_ops.icon_get`: returns `(coverage, (height<<16)|width)`, nil/0 for invalid/missing entries. |
| `dilate_bold` | `ui2d_ops.icon_dilate_bold`: unchanged left-to-right max coverage (not a 2D dilation), stride checked, empty returns 0, invalid returns -1. |

## Pixel and feature dispatch

| draw2d symbol | Exact Bifrost replacement / disposition |
| --- | --- |
| `pixel.BlurDesc` | `drivers/cpu_pixel.hydro:BlurDesc`: unchanged 48 bytes align 8 (`dst,src,weights,width,height,radius`). |
| `pixel.AtrousDesc` | `drivers/cpu_pixel.hydro:AtrousDesc`: unchanged 72 bytes align 8 (`dst,src,normal,depth,width,height,step_size,sigma_c,sigma_n,sigma_z,_pad`). |
| `pixel.rgba8_to_f32x4_linear`, `f32x4_to_rgba8_linear`, `rgba8_srgb_to_f32x4`, `f32x4_to_rgba8_srgb`, `color_mat3x3_f32x4` | Same names in `drivers/cpu_pixel.hydro`; exact scalar/portable baseline. `rgba8` here is byte order R,G,B,A, not the numeric ARGB value. |
| `pixel.blur1d_h_f32x4`, `blur1d_v_f32x4`, `atrous_5x5_f32x4` | Same names in `drivers/cpu_pixel.hydro`; exact B3 kernel and f32 edge/normal/depth handling. |
| `pixel.swizzle_rb_row`, `swizzle_rb_rect`, `fill_u32_rect` | Same names in `drivers/cpu_pixel.hydro` (baseline SSE2/NEON) and `drivers/cpu_pixel_dispatch.hydro` as `swizzle_argb_rgba_row`, `swizzle_argb_rgba_rect`, `fill_u32_rect` (host dispatch). Rect fill `dims_wh=(height<<32)|width`; strides are pixels. |
| `pixel.premul_rgba8_to_bgra8`, `unpremul_bgra8_to_rgba8` | Same names in `drivers/cpu_pixel.hydro`; exact byte-order conversion and alpha rounding. |
| `pixel.rgba8_to_f32x4_linear_avx2`, `f32x4_to_rgba8_linear_avx2`, `color_mat3x3_f32x4_avx2` | Same names in `drivers/cpu_pixel.hydro:text_avx2`: baseline-forwarding, unchanged; not a claim of AVX2 acceleration. |
| `pixel.swizzle_rb_row_avx2`, `swizzle_rb_rect_avx2`, `fill_u32_rect_avx2` | Same names in `drivers/cpu_pixel.hydro:text_avx2`; actual `vpshufb`/`vpbroadcastd`/`vzeroupper` kernels; only select after feature probe. |
| `pixel_dispatch.SwizzleRowFn`, `SwizzleRectFn`, `FillRectFn` | Same types in `drivers/cpu_pixel_dispatch.hydro`. |
| `pixel_dispatch.select_swizzle_argb_rgba_row`, `select_swizzle_argb_rgba_rect`, `select_fill_u32_rect` | Same names in `drivers/cpu_pixel_dispatch.hydro`; feature-mask selectors, no probe. |
| `pixel_dispatch.select_host_swizzle_argb_rgba_row`, `select_host_swizzle_argb_rgba_rect`, `select_host_fill_u32_rect` | Same names; x86 calls `cpu.has_avx2` and ARM64 directly selects NEON. |
| `pixel_dispatch.swizzle_argb_rgba_row`, `swizzle_argb_rgba_rect`, `fill_u32_rect` | Same names; host-probed, baseline-safe dispatch. |
| `pixel_dispatch.swizzle_argb_rgba_row_with_features`, `swizzle_argb_rgba_rect_with_features`, `fill_u32_rect_with_features` | Same names; explicit feature mask; `cpu.FEAT_AVX2=8`, `0` forces baseline. |

## SDF

| draw2d symbol | Exact Bifrost replacement / disposition |
| --- | --- |
| `_SDF_BOX_X0=0`, `_SDF_BOX_Y0=8`, `_SDF_BOX_X1=16`, `_SDF_BOX_Y1=24`, `_SDF_BOX_R=32` | Intentionally removed packed-box offsets; `ui2d.UiRectRounded` / `UiRectRoundedGrad` / `UiRectBorder` use named fields. |
| `SdfDiscRing` | `ui2d.UiDisc` plus `ui2d.disc_ring(b,desc,rim_px,rim_rgba)`; center/radius and fill are `UiDisc`; ring width/color are explicit. `rim16` is converted from Q16 to float pixels. |
| `SdfRoundRectVGrad` | `ui2d.UiRectRoundedGrad` (32 bytes): `x,y,w,h,radius_px,top_rgba,bottom_rgba`; shader interpolation differs from linear12. |
| `SdfRoundRectBezel` | Compose `ui2d.rect_rounded_grad`, `rect_border`, `shadow`; old bezel/specular offsets and 56-byte packed descriptor are intentionally removed. |
| `SdfSeg16` | `ui2d.UiPoint` (8 bytes), `UiPolyline` (24 bytes), `polyline`; convert Q16 coordinates, use miter joins/butt caps. |
| `SdfRoundRectShadow` | `ui2d.UiShadow` (24 bytes), `shadow`; convert Q16 offset/blur to float pixels; SDF falloff is different. |
| `isqrt64_round` | `std/math/fixed.hydro:isqrt_64` for floor; old rounding detail intentionally removed (round when remainder `n-x*x > x`). |
| `coverage16`, `combine_coverage`, `smoothstep_inv`, `_sdf_scale_premul`, `_sdf_rrect_dist16` | Intentionally removed fixed-point implementation helpers; shader SDFs replace them, `color.scale_premul` retains the 8-bit scale operation. |
| `disc_ring` | `ui2d.disc_ring`; outer rim SDF and optional inner disc in painter order, atomic reservation. |
| `round_rect_gradient` | `ui2d.rect_rounded_grad`; shader interpolation rather than old 16-sample integer coverage. |
| `round_rect_bezel` | `ui2d.rect_rounded_grad` + `rect_border` + `shadow` (ordered); old specular/bezel policy intentionally removed. |
| `segment_aa` | `ui2d.polyline` or `bezier`; shared miter joins and caps, not overlapping old quads. |
| `round_rect_shadow` | `ui2d.shadow`; analytic shader falloff, not old Q16 approximation. |

## Surface

| draw2d symbol | Exact Bifrost replacement / disposition |
| --- | --- |
| `BLIT_FLAG_PREMUL=1`, `BLIT_FLAG_BILINEAR=2`, `BLIT_FLAG_GLOBAL_ALPHA=4`, `BLIT_ALPHA_SHIFT=8`, `BLIT_ALPHA_MASK=0xFF00` | Intentionally removed packed flags: `bt.BLEND_PREMUL`, `bt.Filter.LINEAR`, `ui2d.UiSprite.rgba` (tint alpha); `ui2d.sprite_crossfade` for an ordered fade. |
| `BORDER_SIDE_TOP=1`, `BORDER_SIDE_RIGHT=2`, `BORDER_SIDE_BOTTOM=4`, `BORDER_SIDE_LEFT=8`, `BORDER_SIDE_ALL=15` | Intentionally removed bitmask: compose `ui2d.rect_outline`/`polyline` for selected edges; `rect_border` for all sides. |
| `BOX_FLAG_OUTSET_BEVEL=16`, `BOX_FLAG_INSET_RIM=32`, `BOX_BEVEL_WIDTH_SHIFT=6`, `BOX_BEVEL_WIDTH_MASK=0x3C0` | Intentionally removed packed policy: compose `ui2d.rect_rounded_grad` + `rect_border`/`rect_outline`. |
| `RoundedBoxSpec` | `ui2d.UiRectRoundedGrad` (32 bytes) plus `UiRectBorder` (32 bytes); old `highlight_color` and 40-byte descriptor intentionally removed. |
| `CornerBoxSpec` | `ui2d.UiRectRoundedGrad` for uniform radius, `UiRectBorder` for border; per-corner radii, side mask and highlight from old 56-byte descriptor intentionally removed (compose scissored primitives if needed). |
| `RetinaBlitSpec` | `ui2d.UiSprite` (56 bytes) plus `bt.Filter`; 48-byte CPU descriptor intentionally removed. |
| `CrossfadeRectSpec` | `ui2d.UiSprite` plus `sprite_crossfade` (same bound texture); 48-byte CPU descriptor intentionally removed. See common alpha/linear12 differences. |
| `CornerClipSpec` | Intentionally removed 40-byte save/restore CPU descriptor; `ui2d.push_scissor`/`pop_scissor` handles rectangular clipping only. A separate rounded shader draw does not clip a textured sprite; use a custom mask or baked texture alpha for that effect. |
| `_corner_hits16`, `_draw_box_impl` | Intentionally removed private fixed-point helpers; compose Bifrost draws. |
| `draw_bordered_box_ex` | `ui2d.rect_rounded_grad` + `rect_border`/`rect_outline`; per-side flags and per-corner radius policy are intentionally removed. |
| `draw_rounded_box` | `ui2d.rect_rounded_grad`; shader coverage and encoded gradient differ. |
| `draw_bordered_box` | `ui2d.rect_rounded_grad` + `ui2d.rect_border`; outer/inner radius policy differs. |
| `blit_retina` | `ui2d.sprite` plus explicit filter and tint; for a rounded textured result, use a custom shader mask or baked texture alpha. Rectangular scissor and a separate rounded draw cannot mask it. |
| `crossfade_xrgb_rect` | `ui2d.sprite_crossfade` for ordered rendering, or `color.lerp_linear_rgb` with `A=255` for exact CPU values. |
| `corner_clip_bytes`, `corner_clip_save`, `corner_clip_restore` | Intentionally removed CPU save/restore; `ui2d` scissor stack and rounded shader masks need no saved pixels. |

## Tonemap

| draw2d symbol | Exact Bifrost replacement / disposition |
| --- | --- |
| `half_to_srgb_u8` | `ui2d_ops.half_to_srgb_u8`; frozen behavior for negative/NaN/infinity, with intentional `u64` overflow correction for bright finite values (see common rules). |
| `half_to_alpha_u8` | `ui2d_ops.half_to_alpha_u8`; exact linear alpha rounding. |
| `rgba16f_to_xrgb8888` | `ui2d_ops.rgba16f_to_xrgb8888`; `A=255`. |
| `rgba16f_to_argb8888` | `ui2d_ops.rgba16f_to_argb8888`; half alpha converted separately. |

## Verification and consumer cutover

The mapped headless scene (`BIFROST_MAPPING_SCENE=1`) adds rounded gradient and disc-ring draws to the frozen bundle scene; CPU `BUNDLE_HASH=8acb75873b57679c` across ShaderIR and the selected SSE2/AVX2/NEON paths; live AMD is optional and has tolerance `2` (previous maximum channel difference `1`). The unmodified bundle scene remains frozen at `f8167539b4405c6d`.

`tests/gfx/test_bifrost_draw2d_mapping.sh` checks Bifrost against independent scalar references and concrete invariants for pixel kernels (including odd stride/tail, feature mask `0` and `8`, and host dispatch), box blur, atlas packing, icon dilation, color/sRGB curves, aspect letterboxing, all 65,536 half-float encodings (with independent widened HDR arithmetic for bright finite inputs), Q16 multiplication and geometry/motion boundaries; it also checks `ui2d` batching/gradient/ring/crossfade geometry and invokes the real headless CPU shader bundle suite (no GPU init, enforcing golden hashes `f8167539b4405c6d` and `8acb75873b57679c`) on `sysv_x64` and `aapcs64` via QEMU when available. The bundle tests rendered solid/transparent rings and midpoint white/empty crossfades, and exercises `bf.copy` `FILL_U32` through the CPU driver. `tests/gfx/test_draw2d_freeze_baseline.sh` enforces the 5 unchanged frozen baseline hashes (`atlas`, `color`, `geom`, `motion`, `pixel_parity`) plus the pinned corrected HDR `tonemap` hash (`c0dc3996c2fece9b`), while the historical 16-hash baseline remains preserved in `docs/draw2d-freeze-baseline.md`.

Consumer imports in Section 2.3: `std/font/glyf*.hydro` switches color to `std/bifrost/color.hydro` and rendering to Bifrost glyph batches/resources; `std/vex/*.hydro` switches color and `box_separable` (CPU kernel), then separates vector data from rendering; Defogger UI uses `ui2d` draws or the CPU driver pixel fill for raw raster buffers; `tools/glyf/main.asm` switches color and CPU operations; `tools/svg2sapphire.py` keeps the binary-compatible icon data layout and updates the target import/name. No Bifrost module imports font/vector parsers for these paths.

## Cutover and parity proof (Sections 2.4–2.5)

`std/draw2d/` is removed with no permanent forwarding layer; `tests/test_no_draw2d_imports.sh` (registered in `tools/run_suites.py`) rejects any `std/draw2d` import in active `src/`, `std/`, `tools/`, `tests/`, and `examples/` files while retaining historical baselines (`docs/draw2d-freeze-baseline.md`, `docs/milestone*.json`) and this guide.

### Verified parity results

| Workload / check | CPU ShaderIR / AOT parity | GPU / target parity | Metrics & notes |
| --- | --- | --- | --- |
| Frozen CPU helpers (`tests/gfx/test_draw2d_freeze_baseline.sh`) | `sysv_x64` == `aapcs64` (QEMU): `atlas=bfe1bb2640dde80c`, `color=78e6634efca24b70`, `geom=6cc4d1bc0e052a24`, `motion=6fdc07f8bdc9526c`, `pixel_parity=29addef98a73cd07`, corrected HDR `tonemap=c0dc3996c2fece9b` | CPU-only helpers | 5 exact byte-for-byte frozen hashes + documented `u64` HDR fix |
| UI bundle scene (`tests/test_bifrost_ui_bundle.sh`) | `sysv_x64` (ShaderIR == SSE2 == AVX2) == `aapcs64` (ShaderIR == NEON): `BUNDLE_HASH=f8167539b4405c6d` | Live AMD RDNA2 (`610M`, `POWER_LOW` + `VALIDATE_PM4`): `AMD_MAX_DIFF=0` | 6-ABI contracts: 0 violated, 0 unproven, 0 findings; 0 kernel errors |
| Mapped draw2d scene (`tests/gfx/test_bifrost_draw2d_mapping.sh`) | `sysv_x64` (ShaderIR == SSE2 == AVX2) == `aapcs64` (ShaderIR == NEON): `BUNDLE_HASH=8acb75873b57679c` | Live AMD RDNA2 (`610M`, `POWER_LOW` + `VALIDATE_PM4`): `AMD_MAX_DIFF=1` (tolerance `<= 2`) | `DRAW=2`, `UPLOAD=4`, `MEMORY=39,440 B` (`0x9a10`), `ARENA=65,536 B` (`0x10000`), native x64 frame `~0.57 ms` |
| CPU rasterizer (`tests/test_bifrost_cpu_raster.sh`) | `sysv_x64` SSE2 == AVX2 == `aapcs64` NEON: `RASTER_H=7b2f3217042a2420` | CPU driver parity | `std/bifrost/drivers/cpu.asm` 6-ABI contracts: 0 violated, 0 unproven, 0 findings |
| Standard & Defogger suites | `make test-std`, `tests/test_std_pin_safety.sh`, `tests/test_bifrost_pixel_dispatch.sh`, `tests/test_std_bifrost_{motion,pixel}.sh`, `tests/test_std_gfx_*.sh`, `tests/test_gui_profile.sh`, `tests/defogger/test_{tui,m3_wb_tui}.sh` all PASS | Headless CPU + PTY | Pre-existing unrelated failures noted separately: `examples/gfx/d3d12_mesh.asm:459` in `make test-gfx` and `std/gpu/adreno/pm4.hydro` (`x16` clobber) in `make test-gpu` |
