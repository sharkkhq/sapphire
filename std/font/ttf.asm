// std/font/ttf.asm — Layer 1: Freestanding Dual-Arch TrueType/OpenType Glyph Rasterizer & Cache
// Dependencies: none (100% freestanding, zero OS, zero heap, 0 bytes emitted on import)
// Portable dual-arch (`aapcs64`, `sysv_x64`), promoted from tools/defogger/ui/ttf.asm with full
// SFNT table & glyph-stream bounds hardening.
// Regions: text, text_metrics (0 bytes emitted on import)
//
// Parses unhinted SFNT `glyf` TrueType fonts (head, hhea, maxp, cmap fmt 4 & 12, loca 16/32,
// glyf simple + compound, hmtx), flattens quadratic Bezier outlines, and rasterizes with 4x
// vertical supersampled analytic scanline coverage AA (nonzero winding rule) into a 512-slot
// caller-owned workspace cache. Missing glyphs (gid == 0) render as a crisp tofu box.

module_version 1, 0, 0

// ---- Constants (ABI-compatible with Defogger) ----

TTF_CACHE_SLOTS  = 512          // power of 2
TTF_MAX_GW       = 128          // max physical glyph width
TTF_MAX_GH       = 128          // max physical glyph height
TTF_SLOT_PIXELS  = 16384        // 128 * 128 alpha bytes per slot

// Scratch workspace layout immediately after TtfCacheEntry[512] in caller-supplied workspace_buf:
//   cache[512]   : 512 * 16400 = 8,396,800 bytes (offset 0)
//   pts_x[512]   : 512 * 4 = 2048 bytes          (offset 8396800)
//   pts_y[512]   : 512 * 4 = 2048 bytes          (offset 8398848)
//   pts_flg[512] : 512 * 1 = 512 bytes           (offset 8400896)
//   end_pts[64]  : 64 * 2  = 128 bytes           (offset 8401408)
//   edges[1024]  : 1024 * 16 = 16384 bytes       (offset 8401536)
//   xings[64]    : 64 * 8  = 512 bytes           (offset 8417920)
TTF_OFF_PTS_X    = 8396800
TTF_OFF_PTS_Y    = 8398848
TTF_OFF_PTS_FLG  = 8400896
TTF_OFF_END_PTS  = 8401408
TTF_OFF_EDGES    = 8401536
TTF_OFF_XINGS    = 8417920
TTF_WORKSPACE_SZ = 8421376      // 8,224 KiB aligned to 4096

TTF_MAX_PTS      = 512
TTF_MAX_CONTOURS = 64
TTF_MAX_EDGES    = 1024
TTF_MAX_XINGS    = 64

// ---- Struct Layouts (layout=c, verified offsets) ----

struct TtfCacheEntry, layout=c
	key_cp: u32                 // +0  Unicode codepoint (0xFFFFFFFF = empty)
	key_wh: u32                 // +4  phys_gw | (phys_gh << 16)
	gw:     u16                 // +8
	gh:     u16                 // +10
	valid:  u32                 // +12
	alpha:  u8[16384]           // +16..16399 row-major 8-bit coverage (0..255)
end
assert TtfCacheEntry.SIZE   == 16400
assert TtfCacheEntry.key_cp == 0
assert TtfCacheEntry.key_wh == 4
assert TtfCacheEntry.gw     == 8
assert TtfCacheEntry.gh     == 10
assert TtfCacheEntry.valid  == 12
assert TtfCacheEntry.alpha  == 16

struct TtfEdge, layout=c
	x0: i32                     // +0  1/256-pixel fixed point
	y0: i32                     // +4  1/4-pixel sub-scanline
	x1: i32                     // +8  1/256-pixel fixed point
	y1: i32                     // +12 1/4-pixel sub-scanline
end
assert TtfEdge.SIZE == 16

struct TtfFont, layout=c
	data:         u64           // +0  TTF file base
	size:         u64           // +8  file size in bytes
	cache:        u64           // +16 workspace base (TTF_WORKSPACE_SZ bytes)
	valid:        u32           // +24 1 if TTF loaded & parsed
	upem:         u32           // +28 head.unitsPerEm
	loca_fmt:     u32           // +32 head.indexToLocFormat (0=u16*2, 1=u32)
	num_glyphs:   u32           // +36 maxp.numGlyphs
	ascent:       i32           // +40 hhea.ascender
	descent:      i32           // +44 hhea.descender (<= 0)
	cmap_off:     u32           // +48 chosen cmap subtable offset
	cmap_fmt:     u32           // +52 4 or 12
	loca_off:     u32           // +56 loca table offset
	glyf_off:     u32           // +60 glyf table offset
	glyf_len:     u32           // +64 glyf table length
	hmtx_off:     u32           // +68 hmtx table offset
	num_hmetrics: u32           // +72 hhea.numberOfHMetrics
	adv_width:    u32           // +76 monospace advance width in font units
	edge_cnt:     u32           // +80 transient edge count during rasterization
	line_gap:     i32           // +84 hhea.lineGap
end
assert TtfFont.SIZE         == 88
assert TtfFont.ALIGN        == 8
assert TtfFont.data         == 0
assert TtfFont.size         == 8
assert TtfFont.cache        == 16
assert TtfFont.valid        == 24
assert TtfFont.upem         == 28
assert TtfFont.loca_fmt     == 32
assert TtfFont.num_glyphs   == 36
assert TtfFont.ascent       == 40
assert TtfFont.descent      == 44
assert TtfFont.cmap_off     == 48
assert TtfFont.cmap_fmt     == 52
assert TtfFont.loca_off     == 56
assert TtfFont.glyf_off     == 60
assert TtfFont.glyf_len     == 64
assert TtfFont.hmtx_off     == 68
assert TtfFont.num_hmetrics == 72
assert TtfFont.adv_width    == 76
assert TtfFont.edge_cnt     == 80
assert TtfFont.line_gap     == 84

// Scaled proportional glyph & horizontal line metrics (40 bytes, align 4)
struct TtfGlyphMetrics, layout=c
	advance_px:        i32 // hydro: i32
	left_side_bearing: i32 // hydro: i32
	x0:                i32 // hydro: i32
	y0:                i32 // hydro: i32
	x1:                i32 // hydro: i32
	y1:                i32 // hydro: i32
	ascender:          i32 // hydro: i32
	descender:         i32 // hydro: i32
	line_gap:          i32 // hydro: i32
	_pad:              i32 // hydro: i32
end
assert TtfGlyphMetrics.SIZE              == 40
assert TtfGlyphMetrics.ALIGN             == 4
assert TtfGlyphMetrics.advance_px        == 0
assert TtfGlyphMetrics.left_side_bearing == 4
assert TtfGlyphMetrics.x0                == 8
assert TtfGlyphMetrics.y0                == 12
assert TtfGlyphMetrics.x1                == 16
assert TtfGlyphMetrics.y1                == 20
assert TtfGlyphMetrics.ascender          == 24
assert TtfGlyphMetrics.descender         == 28
assert TtfGlyphMetrics.line_gap          == 32
assert TtfGlyphMetrics._pad              == 36

// ---- Internal Helper Contracts ----

contract _ttf_be16
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _ttf_be16s
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _ttf_be32
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _ttf_sdiv64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.ret1, abi.t0, flags
	stack_max 0
	stack_net 0
end

// ---- Public & Rasterizer Contracts ----

// hydro: function init_checked(font: *TtfFont, data: *const u8, size: usize, workspace: *u8, ws_size: usize): bool
if_abi win64_x64
	contract init_checked
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 448
		stack_net 0
	end
else
	contract init_checked
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 448
		stack_net 0
	end
end

// hydro: function init(font: *TtfFont, data: *const u8, size: usize, workspace: *u8): bool
contract init
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 576
	stack_net 0
end

// hydro: function cmap_lookup(font: *const TtfFont, cp: u32): u32
contract cmap_lookup
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end

// hydro: function add_edge(font: *TtfFont, x0: i32, y0: i32, x1: i32, y1: i32)
if_abi win64_x64
	contract add_edge
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   none
		clobbers  abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end
else
	contract add_edge
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   none
		clobbers  abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end
end

// hydro: function add_quad(font: *TtfFont, x0: i32, y0: i32, cx: i32, cy: i32, x1_y1: u64)
if_abi win64_x64
	contract add_quad
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 288
		stack_net 0
	end
else
	contract add_quad
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 288
		stack_net 0
	end
end

// hydro: function extract_simple(font: *TtfFont, glyf_ptr: *const u8, glyf_end: *const u8, dims_wh: u32, dx_fu: i32, dy_fu: i32)
if_abi win64_x64
	contract extract_simple
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 704
		stack_net 0
	end
else
	contract extract_simple
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 704
		stack_net 0
	end
end

// hydro: function scanline_fill(font: *TtfFont, alpha_buf: *u8, gw: u32, gh: u32)
contract scanline_fill
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

// hydro: function draw_tofu(alpha_buf: *u8, gw: u32, gh: u32)
contract draw_tofu
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function get_glyph(font: *TtfFont, cp: u32, phys_gw: u32, phys_gh: u32): *TtfCacheEntry
contract get_glyph
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 960
	stack_net 0
end

// Internal helper: scale font-unit signed integer to pixel_height with round-half-away-from-zero (emitted via `emit ttf.text_metrics`)
contract _ttf_scale_fu
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function glyph_metrics(font: *const TtfFont, codepoint: u32, pixel_height: u32, out: *TtfGlyphMetrics): i64
// Opt-in proportional glyph metrics query from hmtx/glyf/hhea (emitted via `emit ttf.text_metrics`). Returns 0 ok, -1 err.
contract glyph_metrics
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 448
	stack_net 0
end

// hydro: function measure_utf8(font: *const TtfFont, text: *const u8, len: usize, pixel_height: u32): u64
// Opt-in UTF-8 proportional string width measurement in pixels (emitted via `emit ttf.text_metrics`).
contract measure_utf8
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

// ============================================================================
// Region: text (Layer 1 freestanding dual-arch TrueType rasterizer)
// ============================================================================

region text, align=16

// ---- Alignment-Safe Big-Endian Loaders & Fast Signed 64-bit Divide ----

_ttf_be16:
	do
		let p @ abi.arg0
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		t0 = mem8[p + 0]
		t0 <<= 8
		t1 = mem8[p + 1]
		t0 |= t1
		res = t0
		ret
	end

_ttf_be16s:
	do
		let p @ abi.arg0
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		t0 = mem8[p + 0]
		t0 <<= 8
		t1 = mem8[p + 1]
		t0 |= t1
		t0 <<= 48
		t0 >>>= 48
		res = t0
		ret
	end

_ttf_be32:
	do
		let p @ abi.arg0
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		t0 = mem8[p + 0]
		t0 <<= 24
		t1 = mem8[p + 1]
		t1 <<= 16
		t0 |= t1
		t1 = mem8[p + 2]
		t1 <<= 8
		t0 |= t1
		t1 = mem8[p + 3]
		t0 |= t1
		res = t0
		ret
	end

// _ttf_sdiv64(arg0=num:i64, arg1=den:i64) -> ret0=num/den (0 if den == 0; clamps INT64_MIN/-1)
_ttf_sdiv64:
	do
		let num @ abi.arg0, den @ abi.arg1
		let res @ abi.ret0
		let t0 @ abi.t0

		if den == 0 then
			res = 0
			ret
		end
		movi @t0, -1
		if den == t0 then
			res := num
			res = -res
			ret
		end
		if_arch aarch64
			sdiv @res, @num, @den
		elseif_arch x86_64
			mov @t0, @den
			mov rax, @num
			cqo
			idiv @t0
		end
		ret
	end

// ---- init / init_checked ----

init:
	do
		let t0 @ abi.t0
		movi @t0, TTF_WORKSPACE_SZ
		frame save abi.lr, align 16
			if_abi win64_x64
				sub rsp, 48
				mov [rsp + 32], @t0
				call init_checked
				add rsp, 48
			elseif_arch x86_64
				mov r8, @t0
				call init_checked
			elseif_arch aarch64
				mov x4, @t0
				bl init_checked
			end
		end
		ret
	end

// init_checked(arg0=font, arg1=data, arg2=size, arg3=workspace, arg4=ws_size) -> ret0=1 ok / 0 fail
init_checked:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let f_s @ abi.s0, dat_s @ abi.s1, sz_s @ abi.s2, ws_s @ abi.s3, idx_s @ abi.s4

		if_abi win64_x64
			mov @t1, [rsp + 40]
		elseif_arch x86_64
			mov @t1, r8
		elseif_arch aarch64
			mov @t1, x4
		end

		if a0 == 0 then
			res = 0
			ret
		end
		movi @t0, TTF_WORKSPACE_SZ
		if t1 <u t0 then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ok_v: u64, head_off: u64, hhea_off: u64, maxp_off: u64, cmap_off: u64, cmap_len: u64, loca_len: u64, hmtx_len: u64, num_tbl: u64, nsub: u64), align 16
			f_s   = a0
			dat_s = a1
			sz_s  = a2
			ws_s  = a3
			t0    = 1
			mem64[stack + frame.ok_v] = t0

			// Zero TtfFont (88 bytes = 11 qwords)
			t0 = 0
			t1 = 0
			while t0 <u TtfFont.SIZE do
				mem64[f_s + t0] = t1
				t0 += 8
			end
			mem64[f_s + TtfFont.data]  = dat_s
			mem64[f_s + TtfFont.size]  = sz_s
			mem64[f_s + TtfFont.cache] = ws_s

			if ws_s == 0 then
				t0 = 0
				mem64[stack + frame.ok_v] = t0
			elseif dat_s == 0 then
				t0 = 0
				mem64[stack + frame.ok_v] = t0
			elseif sz_s <u 12 then
				t0 = 0
				mem64[stack + frame.ok_v] = t0
			end

			// Invalidate all 512 cache slots
			t0 = mem64[stack + frame.ok_v]
			if t0 ~= 0 then
				a0 = ws_s
				a1 = TTF_CACHE_SLOTS
				movi @t0, 0xFFFFFFFF
				t1 = 0
				while a1 ~= 0 do
					mem32[a0 + TtfCacheEntry.key_cp] = t0:32
					mem32[a0 + TtfCacheEntry.valid]  = t1:32
					movi @a2, TtfCacheEntry.SIZE
					a0 += a2
					a1 -= 1
				end

				// Verify SFNT magic: 0x00010000 or 'true' (0x74727565)
				a0 = dat_s
				invoke _ttf_be32
				movi @t0, 0x00010000
				movi @t1, 0x74727565
				if res ~= t0 then
					if res ~= t1 then
						t0 = 0
						mem64[stack + frame.ok_v] = t0
					end
				end
			end

			// Read numTables and bounds-check table directory
			t0 = mem64[stack + frame.ok_v]
			if t0 ~= 0 then
				a0 = dat_s
				a0 += 4
				invoke _ttf_be16
				mem64[stack + frame.num_tbl] = res
				t0 = res
				t0 <<= 4
				t0 += 12
				if t0 >u sz_s then
					t0 = 0
					mem64[stack + frame.ok_v] = t0
				end
			end

			// Scan SFNT table directory
			t0 = mem64[stack + frame.ok_v]
			if t0 ~= 0 then
				t0 = 0
				mem64[stack + frame.head_off] = t0
				mem64[stack + frame.hhea_off] = t0
				mem64[stack + frame.maxp_off] = t0
				mem64[stack + frame.cmap_off] = t0
				mem64[stack + frame.cmap_len] = t0
				mem64[stack + frame.loca_len] = t0
				mem64[stack + frame.hmtx_len] = t0

				idx_s = 0
				t1 = mem64[stack + frame.num_tbl]
				while idx_s <u t1 do
					a1 = idx_s
					a1 <<= 4
					a1 += 12
					a1 += dat_s

					// Read offset (a2) and length (a3), check offset + length <= sz_s
					a0 = a1
					a0 += 8
					invoke _ttf_be32
					a2 = res                    // tbl_off
					a0 = a1
					a0 += 12
					invoke _ttf_be32
					a3 = res                    // tbl_len

					t0 = a2
					t0 += a3
					if t0 >=u a2 then
						if t0 <=u sz_s then
							a0 = a1
							invoke _ttf_be32    // tag BE
							movi @t0, 0x68656164        // 'head' (min 54B)
							if res == t0 then
								if a3 >=u 54 then
									mem64[stack + frame.head_off] = a2
								end
							else
								movi @t0, 0x68686561    // 'hhea' (min 36B)
								if res == t0 then
									if a3 >=u 36 then
										mem64[stack + frame.hhea_off] = a2
									end
								else
									movi @t0, 0x6d617870    // 'maxp' (min 6B)
									if res == t0 then
										if a3 >=u 6 then
											mem64[stack + frame.maxp_off] = a2
										end
									else
										movi @t0, 0x636d6170    // 'cmap' (min 4B)
										if res == t0 then
											if a3 >=u 4 then
												mem64[stack + frame.cmap_off] = a2
												mem64[stack + frame.cmap_len] = a3
											end
										else
											movi @t0, 0x6c6f6361    // 'loca'
											if res == t0 then
												mem32[f_s + TtfFont.loca_off] = a2:32
												mem64[stack + frame.loca_len] = a3
											else
												movi @t0, 0x676c7966    // 'glyf'
												if res == t0 then
													mem32[f_s + TtfFont.glyf_off] = a2:32
													mem32[f_s + TtfFont.glyf_len] = a3:32
												else
													movi @t0, 0x686d7478    // 'hmtx'
													if res == t0 then
														mem32[f_s + TtfFont.hmtx_off] = a2:32
														mem64[stack + frame.hmtx_len] = a3
													end
												end
											end
										end
									end
								end
							end
						end
					end

					idx_s += 1
					t1 = mem64[stack + frame.num_tbl]
				end

				// Verify all required tables were present and valid
				t0 = mem64[stack + frame.head_off]
				if t0 == 0 then
					t0 = 0
					mem64[stack + frame.ok_v] = t0
				end
				t0 = mem64[stack + frame.hhea_off]
				if t0 == 0 then
					t0 = 0
					mem64[stack + frame.ok_v] = t0
				end
				t0 = mem64[stack + frame.maxp_off]
				if t0 == 0 then
					t0 = 0
					mem64[stack + frame.ok_v] = t0
				end
				t0 = mem64[stack + frame.cmap_off]
				if t0 == 0 then
					t0 = 0
					mem64[stack + frame.ok_v] = t0
				end
				t0:32 = mem32[f_s + TtfFont.loca_off]
				if t0 == 0 then
					t0 = 0
					mem64[stack + frame.ok_v] = t0
				end
				t0:32 = mem32[f_s + TtfFont.glyf_off]
				if t0 == 0 then
					t0 = 0
					mem64[stack + frame.ok_v] = t0
				end
			end

			// Parse head (upem >= 64, loca_fmt in 0..1), hhea (ascent, descent, num_hmetrics), maxp (num_glyphs >= 1)
			t0 = mem64[stack + frame.ok_v]
			if t0 ~= 0 then
				a1 = mem64[stack + frame.head_off]
				a1 += dat_s
				a0 = a1
				a0 += 18
				invoke _ttf_be16
				if res <u 64 then
					t0 = 0
					mem64[stack + frame.ok_v] = t0
				else
					mem32[f_s + TtfFont.upem] = res:32
					a0 = a1
					a0 += 50
					invoke _ttf_be16
					if res >u 1 then
						t0 = 0
						mem64[stack + frame.ok_v] = t0
					else
						mem32[f_s + TtfFont.loca_fmt] = res:32
					end
				end
			end

			t0 = mem64[stack + frame.ok_v]
			if t0 ~= 0 then
				a1 = mem64[stack + frame.hhea_off]
				a1 += dat_s
				a0 = a1
				a0 += 4
				invoke _ttf_be16s
				mem32[f_s + TtfFont.ascent] = res:32
				a0 = a1
				a0 += 6
				invoke _ttf_be16s
				mem32[f_s + TtfFont.descent] = res:32
				a0 = a1
				a0 += 8
				invoke _ttf_be16s
				mem32[f_s + TtfFont.line_gap] = res:32
				a0 = a1
				a0 += 34
				invoke _ttf_be16
				mem32[f_s + TtfFont.num_hmetrics] = res:32

				a1 = mem64[stack + frame.maxp_off]
				a1 += dat_s
				a0 = a1
				a0 += 4
				invoke _ttf_be16
				if res == 0 then
					t0 = 0
					mem64[stack + frame.ok_v] = t0
				else
					mem32[f_s + TtfFont.num_glyphs] = res:32
					// Verify loca_len >= (num_glyphs + 1) * (loca_fmt == 0 ? 2 : 4)
					t0 = res
					t0 += 1
					t1:32 = mem32[f_s + TtfFont.loca_fmt]
					if t1 == 0 then
						t0 <<= 1
					else
						t0 <<= 2
					end
					t1 = mem64[stack + frame.loca_len]
					if t1 <u t0 then
						t0 = 0
						mem64[stack + frame.ok_v] = t0
					end
				end
			end

			// Parse cmap subtables: prefer format 12 (full Unicode), fallback format 4 (BMP)
			t0 = mem64[stack + frame.ok_v]
			if t0 ~= 0 then
				a1 = mem64[stack + frame.cmap_off]
				a0 = dat_s
				a0 += a1
				a0 += 2
				invoke _ttf_be16
				mem64[stack + frame.nsub] = res

				// Ensure 4 + 8 * nsub <= cmap_len
				t0 = res
				t0 <<= 3
				t0 += 4
				t1 = mem64[stack + frame.cmap_len]
				if t0 >u t1 then
					t0 = 0
					mem64[stack + frame.ok_v] = t0
				end
			end

			t0 = mem64[stack + frame.ok_v]
			if t0 ~= 0 then
				idx_s = 0
				t1 = mem64[stack + frame.nsub]
				while idx_s <u t1 do
					a1 = idx_s
					a1 <<= 3
					a1 += 4
					t0 = mem64[stack + frame.cmap_off]
					a1 += t0
					a1 += dat_s

					// platformID must be 0 (Unicode) or 3 (Windows)
					a0 = a1
					invoke _ttf_be16
					if res == 0 then
						t0 = 1
					elseif res == 3 then
						t0 = 1
					else
						t0 = 0
					end

					if t0 ~= 0 then
						a0 = a1
						a0 += 4
						invoke _ttf_be32
						a2 = res
						t0 = mem64[stack + frame.cmap_off]
						a2 += t0                // absolute subtable offset in file
						t1 = a2
						t1 += 16
						if t1 >=u a2 then
							if t1 <=u sz_s then
								a0 = dat_s
								a0 += a2
								invoke _ttf_be16
								if res == 12 then
									mem32[f_s + TtfFont.cmap_off] = a2:32
									t0 = 12
									mem32[f_s + TtfFont.cmap_fmt] = t0:32
									break
								elseif res == 4 then
									t0:32 = mem32[f_s + TtfFont.cmap_fmt]
									if t0 ~= 12 then
										mem32[f_s + TtfFont.cmap_off] = a2:32
										t0 = 4
										mem32[f_s + TtfFont.cmap_fmt] = t0:32
									end
								end
							end
						end
					end

					idx_s += 1
					t1 = mem64[stack + frame.nsub]
				end

				t0:32 = mem32[f_s + TtfFont.cmap_fmt]
				if t0 == 0 then
					t0 = 0
					mem64[stack + frame.ok_v] = t0
				end
			end

			// Determine monospace advance width from 'M' in hmtx, fallback upem * 6 / 10
			t0 = mem64[stack + frame.ok_v]
			if t0 ~= 0 then
				a0:32 = mem32[f_s + TtfFont.upem]
				t0 = 6
				a0 *= t0
				a1 = 10
				invoke _ttf_sdiv64 // advise:ignore alias-clobber
				mem32[f_s + TtfFont.adv_width] = res:32

				t0:32 = mem32[f_s + TtfFont.hmtx_off]
				if t0 ~= 0 then
					a0 = f_s
					a1 = 'M'
					invoke cmap_lookup // advise:ignore alias-clobber
					if res ~= 0 then
						t0:32 = mem32[f_s + TtfFont.num_hmetrics]
						if t0 ~= 0 then
							if res >=u t0 then
								res = t0
								res -= 1
							end
							res <<= 2
							t1:32 = mem32[f_s + TtfFont.hmtx_off]
							res += t1
							t0 = res
							t0 += 2
							if t0 <=u sz_s then
								a0 := res
								a0 += dat_s
								invoke _ttf_be16
								if res >=u 64 then
									mem32[f_s + TtfFont.adv_width] = res:32
								end
							end
						end
					end
				end

				t0 = 1
				mem32[f_s + TtfFont.valid] = t0:32
				res = 1
			else
				res = 0
			end
		end
		ret
	end

// ---- cmap_lookup(arg0=font, arg1=cp:u32) -> ret0=gid (0 if missing) ----

cmap_lookup:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let f_s @ abi.s0, cp_s @ abi.s1, sub_s @ abi.s2, end_s @ abi.s3, lo_s @ abi.s4

		if a0 == 0 then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hi_v: u64, segx2: u64, mid_v: u64, start_c: u64, delta_v: u64), align 16
			f_s = a0
			cp_s:32 := a1:32
			sub_s:32 = mem32[f_s + TtfFont.cmap_off]
			t0 = mem64[f_s + TtfFont.data]
			end_s = mem64[f_s + TtfFont.size]
			end_s += t0
			sub_s += t0

			t0:32 = mem32[f_s + TtfFont.cmap_fmt]
			res = 0
			if t0 == 12 then
				// ---- cmap format 12 (full Unicode) ----
				t1 = sub_s
				t1 += 16
				if t1 <=u end_s then
					a0 = sub_s
					a0 += 12
					invoke _ttf_be32        // numGroups
					if res ~= 0 then
						// Bounds-check group array: sub_s + 16 + numGroups * 12 <= end_s
						t0 = res
						t1 = 12
						t0 *= t1
						t0 += 16
						t0 += sub_s
						if t0 >=u sub_s then
							if t0 <=u end_s then
								lo_s = 0
								t1 = res
								t1 -= 1
								mem64[stack + frame.hi_v] = t1
								res = 0
								while lo_s <=s t1 do
									a2 = lo_s
									a2 += t1
									a2 >>= 1
									mem64[stack + frame.mid_v] = a2

									a3 = a2
									t0 = 12
									a3 *= t0
									a3 += 16
									a3 += sub_s
									a0 = a3
									invoke _ttf_be32        // startCharCode
									mem64[stack + frame.start_c] = res
									if cp_s <u res then
										t1 = mem64[stack + frame.mid_v]
										t1 -= 1
										mem64[stack + frame.hi_v] = t1
									else
										a0 = a3
										a0 += 4
										invoke _ttf_be32    // endCharCode
										if cp_s >u res then
											lo_s = mem64[stack + frame.mid_v]
											lo_s += 1
										else
											a0 = a3
											a0 += 8
											invoke _ttf_be32 // startGlyphID
											t0 = cp_s
											t1 = mem64[stack + frame.start_c]
											t0 -= t1
											res += t0
											break
										end
									end
									res = 0
									t1 = mem64[stack + frame.hi_v]
								end
							else
								res = 0
							end
						else
							res = 0
						end
					end
				end
			elseif t0 == 4 then
				// ---- cmap format 4 (BMP only) ----
				movi @t0, 0xFFFF
				if cp_s <=u t0 then
					t1 = sub_s
					t1 += 16
					if t1 <=u end_s then
						a0 = sub_s
						a0 += 6
						invoke _ttf_be16    // segCountX2
						mem64[stack + frame.segx2] = res
						t0 = res
						t0 >>= 1            // segCount
						// Bounds check: sub_s + 16 + 4 * segCountX2 <= end_s
						t1 = res
						t1 <<= 2
						t1 += 16
						t1 += sub_s
						if t0 ~= 0 then
							if t1 >=u sub_s then
								if t1 <=u end_s then
									lo_s = 0
									t1 = t0
									t1 -= 1
									mem64[stack + frame.hi_v] = t1
									a3 = 0          // found flag
									while lo_s <=s t1 do
										a2 = lo_s
										a2 += t1
										a2 >>= 1
										mem64[stack + frame.mid_v] = a2

										a0 = a2
										a0 <<= 1
										a0 += 14
										a0 += sub_s
										invoke _ttf_be16    // endCode[mid]
										if cp_s >u res then
											lo_s = mem64[stack + frame.mid_v]
											lo_s += 1
										else
											a2 = mem64[stack + frame.mid_v]
											if a2 == 0 then
												a3 = 1
												break
											end
											a0 = a2
											a0 <<= 1
											a0 += 12
											a0 += sub_s
											invoke _ttf_be16 // endCode[mid - 1]
											if cp_s >u res then
												a3 = 1
												break
											end
											t1 = mem64[stack + frame.mid_v]
											t1 -= 1
											mem64[stack + frame.hi_v] = t1
										end
										t1 = mem64[stack + frame.hi_v]
									end

									res = 0
									if a3 ~= 0 then
										a2 = mem64[stack + frame.mid_v]
										a2 <<= 1
										// startCode[i] at sub_s + 16 + segx2 + i*2
										a0 = sub_s
										a0 += 16
										t0 = mem64[stack + frame.segx2]
										a0 += t0
										a0 += a2
										invoke _ttf_be16
										if cp_s >=u res then
											mem64[stack + frame.start_c] = res

											// idDelta[i] at startCode + segx2
											a0 = sub_s
											a0 += 16
											t0 = mem64[stack + frame.segx2]
											a0 += t0
											a0 += t0
											a0 += a2
											invoke _ttf_be16s
											mem64[stack + frame.delta_v] = res

											// &idRangeOffset[i] at idDelta + segx2
											a3 = sub_s
											a3 += 16
											t0 = mem64[stack + frame.segx2]
											a3 += t0
											a3 += t0
											a3 += t0
											a3 += a2
											a0 = a3
											invoke _ttf_be16
											if res == 0 then
												res = mem64[stack + frame.delta_v]
												res += cp_s
												res &= 0xFFFF
											else
												// glyphId ptr = &idRangeOffset[i] + range_off + (cp - startCode[i]) * 2
												t0 = cp_s
												t1 = mem64[stack + frame.start_c]
												t0 -= t1
												t0 <<= 1
												a3 += res
												a3 += t0
												t1 = a3
												t1 += 2
												if t1 >=u a3 then
													if t1 <=u end_s then
														a0 = a3
														invoke _ttf_be16
														if res ~= 0 then
															t0 = mem64[stack + frame.delta_v]
															res += t0
															res &= 0xFFFF
														end
													else
														res = 0
													end
												else
													res = 0
												end
											end
										else
											res = 0
										end
									end
								end
							end
						end
					end
				end
			end

			// Clamp against num_glyphs
			t0:32 = mem32[f_s + TtfFont.num_glyphs]
			if res >=u t0 then
				res = 0
			end
		end
		ret
	end

// ---- add_edge(arg0=font, arg1=x0, arg2=y0, arg3=x1, arg4=y1) ----

add_edge:
	do
		let f @ abi.arg0, lx0 @ abi.arg1, ly0 @ abi.arg2, lx1 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		if_abi win64_x64
			mov @t0, [rsp + 40]
		elseif_arch x86_64
			mov @t0, r8
		elseif_arch aarch64
			mov @t0, x4
		end

		if ly0:32 == t0:32 then
			ret
		end
		t0:32 = mem32[f + TtfFont.edge_cnt]
		if t0 >=u TTF_MAX_EDGES then
			ret
		end
		t1 = mem64[f + TtfFont.cache]
		movi @t0, TTF_OFF_EDGES
		t1 += t0
		t0:32 = mem32[f + TtfFont.edge_cnt]
		t0 <<= 4
		t1 += t0
		mem32[t1 + TtfEdge.x0] = lx0:32
		mem32[t1 + TtfEdge.y0] = ly0:32
		mem32[t1 + TtfEdge.x1] = lx1:32
		if_abi win64_x64
			mov @t0, [rsp + 40]
		elseif_arch x86_64
			mov @t0, r8
		elseif_arch aarch64
			mov @t0, x4
		end
		mem32[t1 + TtfEdge.y1] = t0:32
		t0:32 = mem32[f + TtfFont.edge_cnt]
		t0 += 1
		mem32[f + TtfFont.edge_cnt] = t0:32
		ret
	end

// ---- add_quad(arg0=font, arg1=x0, arg2=y0, arg3=cx, arg4=cy, arg5=x1|(y1<<32)) ----
// Flattens quadratic Bezier into 4 line segments (t = 1/4, 2/4, 3/4, 4/4) with full 64-bit signed arithmetic.

add_quad:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let f_s @ abi.s0, px_s @ abi.s1, py_s @ abi.s2, k_s @ abi.s3, w0_s @ abi.s4

		if_abi win64_x64
			mov @t0, [rsp + 40]
			mov @t1, [rsp + 48]
		elseif_arch x86_64
			mov @t0, r8
			mov @t1, r9
		elseif_arch aarch64
			mov @t0, x4
			mov @t1, x5
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lx0: u64, ly0: u64, lcx: u64, lcy: u64, lx1: u64, ly1: u64, w1: u64, w2: u64), align 16
			f_s = a0
			// Sign-extend all 6 coordinates from i32 -> i64
			a1 <<= 32
			a1 >>>= 32
			a2 <<= 32
			a2 >>>= 32
			a3 <<= 32
			a3 >>>= 32
			t0 <<= 32
			t0 >>>= 32
			mem64[stack + frame.lx0] = a1
			mem64[stack + frame.ly0] = a2
			mem64[stack + frame.lcx] = a3
			mem64[stack + frame.lcy] = t0
			t0 := t1
			t0 <<= 32
			t0 >>>= 32
			t1 >>>= 32
			mem64[stack + frame.lx1] = t0
			mem64[stack + frame.ly1] = t1
			px_s = a1
			py_s = a2

			k_s = 1
			while k_s <u 4 do
				// w0 = (4-k)^2, w1 = 2*k*(4-k), w2 = k^2
				t0 = 4
				t0 -= k_s
				w0_s = t0
				w0_s *= t0
				a0 = k_s
				a0 *= t0
				a0 <<= 1
				mem64[stack + frame.w1] = a0
				t1 = k_s
				t1 *= k_s
				mem64[stack + frame.w2] = t1

				// nx = (w0*x0 + w1*cx + w2*x1 + 8) >>> 4
				a3 = mem64[stack + frame.lx0]
				a3 *= w0_s
				t0 = mem64[stack + frame.lcx]
				t0 *= a0
				a3 += t0
				t0 = mem64[stack + frame.lx1]
				t0 *= t1
				a3 += t0
				a3 += 8
				a3 >>>= 4

				// ny = (w0*y0 + w1*cy + w2*y1 + 8) >>> 4
				a2 = mem64[stack + frame.ly0]
				a2 *= w0_s
				t0 = mem64[stack + frame.lcy]
				t0 *= a0
				a2 += t0
				t0 = mem64[stack + frame.ly1]
				t0 *= t1
				a2 += t0
				a2 += 8
				a2 >>>= 4
				t0 := a2

				a0 = f_s
				a1 = px_s
				a2 = py_s
				px_s = a3
				py_s = t0
				if_abi win64_x64
					sub rsp, 48
					mov [rsp + 32], @t0
					call add_edge
					add rsp, 48
				elseif_arch x86_64
					mov r8, @t0
					call add_edge
				elseif_arch aarch64
					mov x4, @t0
					bl add_edge
				end
				k_s += 1
			end

			// Final exact segment to (lx1, ly1)
			a0 = f_s
			a1 = px_s
			a2 = py_s
			a3 = mem64[stack + frame.lx1]
			t0 = mem64[stack + frame.ly1]
			if_abi win64_x64
				sub rsp, 48
				mov [rsp + 32], @t0
				call add_edge
				add rsp, 48
			elseif_arch x86_64
				mov r8, @t0
				call add_edge
			elseif_arch aarch64
				mov x4, @t0
				bl add_edge
			end
		end
		ret
	end

// ---- extract_simple(arg0=font, arg1=glyf_ptr, arg2=glyf_end, arg3=dims_wh, arg4=dx_fu, arg5=dy_fu) ----
// Bounds-hardened simple glyph contour decoder -> flattened edges in workspace.

extract_simple:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let f_s @ abi.s0, cur_p @ abi.s1, end_p @ abi.s2, ws_s @ abi.s3, idx_s @ abi.s4

		if_abi win64_x64
			mov @t0, [rsp + 40]
			mov @t1, [rsp + 48]
		elseif_arch x86_64
			mov @t0, r8
			mov @t1, r9
		elseif_arch aarch64
			mov @t0, x4
			mov @t1, x5
		end

		if a0 == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(npts_v: u64, gw: u64, gh: u64, dx_fu: u64, dy_fu: u64, ncont: u64, em_h: u64, adv_w: u64, c_start: u64, c_end: u64, c_idx: u64, cur_x: u64, cur_y: u64, st_x: u64, st_y: u64, has_off: u64, off_x: u64, off_y: u64, run_v: u64, asc_v: u64, ok_v: u64), align 16
			f_s   = a0
			cur_p = a1
			end_p = a2
			ws_s  = mem64[f_s + TtfFont.cache]

			t0 <<= 32
			t0 >>>= 32
			t1 <<= 32
			t1 >>>= 32
			mem64[stack + frame.dx_fu] = t0
			mem64[stack + frame.dy_fu] = t1

			t0 = a3
			t0 &= 0xffff
			t1 = a3
			t1 >>= 16
			t1 &= 0xffff
			mem64[stack + frame.gw] = t0
			mem64[stack + frame.gh] = t1

			t0 = cur_p
			t0 += 10
			if t0 >u end_p then
				goto .es_done
			end

			// em_h = max(ascent - descent, 1) else upem
			t0:32 = mem32[f_s + TtfFont.ascent]
			t0 <<= 32
			t0 >>>= 32
			mem64[stack + frame.asc_v] = t0
			t1:32 = mem32[f_s + TtfFont.descent]
			t1 <<= 32
			t1 >>>= 32
			t0 -= t1
			if t0 <s 1 then
				t0:32 = mem32[f_s + TtfFont.upem]
			end
			mem64[stack + frame.em_h] = t0

			t0:32 = mem32[f_s + TtfFont.adv_width]
			if t0 <u 1 then
				t0:32 = mem32[f_s + TtfFont.upem]
			end
			mem64[stack + frame.adv_w] = t0

			t0 = 1
			mem64[stack + frame.ok_v] = t0

			// Read numberOfContours (1..TTF_MAX_CONTOURS)
			a0 = cur_p
			invoke _ttf_be16s
			if res <s 1 then
				t0 = 0
				mem64[stack + frame.ok_v] = t0
			elseif res >s TTF_MAX_CONTOURS then
				t0 = 0
				mem64[stack + frame.ok_v] = t0
			else
				mem64[stack + frame.ncont] = res
				// Ensure endPtsOfContours[ncont] + instructionLength (2B) fit before end_p
				t0 = res
				t0 <<= 1
				t0 += 12
				t0 += cur_p
				if t0 >u end_p then
					t0 = 0
					mem64[stack + frame.ok_v] = t0
				end
			end

			// Read & validate monotonic endPtsOfContours[]
			t0 = mem64[stack + frame.ok_v]
			if t0 ~= 0 then
				idx_s = 0
				t0 = 0
				mem64[stack + frame.npts_v] = t0 // track previous end_pt + 1
				a1 = mem64[stack + frame.ncont]
				while idx_s <u a1 do
					a0 = idx_s
					a0 <<= 1
					a0 += 10
					a0 += cur_p
					invoke _ttf_be16
					t1 = mem64[stack + frame.npts_v]
					if res <u t1 then
						t0 = 0
						mem64[stack + frame.ok_v] = t0
						break
					end
					movi @t0, TTF_OFF_END_PTS
					t0 += ws_s
					t1 = idx_s
					t1 <<= 1
					mem16[t0 + t1] = res
					t0 = res
					t0 += 1
					mem64[stack + frame.npts_v] = t0
					idx_s += 1
					a1 = mem64[stack + frame.ncont]
				end

				t0 = mem64[stack + frame.npts_v]
				if t0 >u TTF_MAX_PTS then
					t0 = 0
					mem64[stack + frame.ok_v] = t0
				end
			end

			// Advance cur_p past endPtsOfContours + instructions -> flags stream
			t0 = mem64[stack + frame.ok_v]
			if t0 ~= 0 then
				t1 = mem64[stack + frame.ncont]
				t1 <<= 1
				t1 += 10
				cur_p += t1
				a0 = cur_p
				invoke _ttf_be16            // instructionLength
				cur_p += 2
				cur_p += res
				if cur_p >u end_p then
					t0 = 0
					mem64[stack + frame.ok_v] = t0
				end
			end

			// Decode flags stream into pts_flg[0..npts_s-1] (bounds-checked!)
			t0 = mem64[stack + frame.ok_v]
			if t0 ~= 0 then
				movi @a1, TTF_OFF_PTS_FLG
				a1 += ws_s
				idx_s = 0
				t1 = mem64[stack + frame.npts_v]
				while idx_s <u t1 do
					if cur_p >=u end_p then
						t0 = 0
						mem64[stack + frame.ok_v] = t0
						break
					end
					a2 = mem8[cur_p]
					cur_p += 1
					mem8[a1 + idx_s] = a2
					idx_s += 1
					t0 = a2
					t0 &= 0x08              // REPEAT_FLAG
					if t0 ~= 0 then
						if cur_p >=u end_p then
							t0 = 0
							mem64[stack + frame.ok_v] = t0
							break
						end
						a3 = mem8[cur_p]
						cur_p += 1
						while a3 ~= 0 do
							if idx_s >=u t1 then
								break
							end
							mem8[a1 + idx_s] = a2
							idx_s += 1
							a3 -= 1
						end
					end
				end
			end

			// Decode X coordinates -> 1/256-px fixed point in pts_x[0..npts_v-1]
			t0 = mem64[stack + frame.ok_v]
			if t0 ~= 0 then
				t0 = mem64[stack + frame.dx_fu]
				mem64[stack + frame.run_v] = t0
				idx_s = 0
				t1 = mem64[stack + frame.npts_v]
				while idx_s <u t1 do
					movi @a1, TTF_OFF_PTS_FLG
					a1 += ws_s
					a2 = mem8[a1 + idx_s]
					t0 = a2
					t0 &= 0x02              // X_SHORT_VECTOR
					if t0 ~= 0 then
						if cur_p >=u end_p then
							t0 = 0
							mem64[stack + frame.ok_v] = t0
							break
						end
						t1 = mem8[cur_p]
						cur_p += 1
						t0 = a2
						t0 &= 0x10
						if t0 == 0 then
							t0 = 0
							t0 -= t1
							t1 = t0
						end
						t0 = mem64[stack + frame.run_v]
						t0 += t1
						mem64[stack + frame.run_v] = t0
					else
						t0 = a2
						t0 &= 0x10          // same as previous?
						if t0 == 0 then
							t0 = cur_p
							t0 += 2
							if t0 >u end_p then
								t0 = 0
								mem64[stack + frame.ok_v] = t0
								break
							end
							a0 = cur_p
							invoke _ttf_be16s
							cur_p += 2
							t0 = mem64[stack + frame.run_v]
							t0 += res
							mem64[stack + frame.run_v] = t0
						end
					end

					// sx = (run_x * gw * 256) / adv_w (64-bit signed!)
					a0 = mem64[stack + frame.run_v]
					t0 = mem64[stack + frame.gw]
					a0 *= t0
					a0 <<= 8
					a1 = mem64[stack + frame.adv_w]
					invoke _ttf_sdiv64 // advise:ignore alias-clobber
					movi @t0, TTF_OFF_PTS_X
					t0 += ws_s
					t1 = idx_s
					t1 <<= 2
					mem32[t0 + t1] = res:32
					idx_s += 1
					t1 = mem64[stack + frame.npts_v]
				end
			end

			// Decode Y coordinates -> 1/4-px sub-scanlines in pts_y[0..npts_v-1]
			t0 = mem64[stack + frame.ok_v]
			if t0 ~= 0 then
				t0 = mem64[stack + frame.dy_fu]
				mem64[stack + frame.run_v] = t0
				idx_s = 0
				t1 = mem64[stack + frame.npts_v]
				while idx_s <u t1 do
					movi @a1, TTF_OFF_PTS_FLG
					a1 += ws_s
					a2 = mem8[a1 + idx_s]
					t0 = a2
					t0 &= 0x04              // Y_SHORT_VECTOR
					if t0 ~= 0 then
						if cur_p >=u end_p then
							t0 = 0
							mem64[stack + frame.ok_v] = t0
							break
						end
						t1 = mem8[cur_p]
						cur_p += 1
						t0 = a2
						t0 &= 0x20
						if t0 == 0 then
							t0 = 0
							t0 -= t1
							t1 = t0
						end
						t0 = mem64[stack + frame.run_v]
						t0 += t1
						mem64[stack + frame.run_v] = t0
					else
						t0 = a2
						t0 &= 0x20          // same as previous?
						if t0 == 0 then
							t0 = cur_p
							t0 += 2
							if t0 >u end_p then
								t0 = 0
								mem64[stack + frame.ok_v] = t0
								break
							end
							a0 = cur_p
							invoke _ttf_be16s
							cur_p += 2
							t0 = mem64[stack + frame.run_v]
							t0 += res
							mem64[stack + frame.run_v] = t0
						end
					end

					// sy = ((ascent - run_y) * gh * 4) / em_h (64-bit signed!)
					a0 = mem64[stack + frame.asc_v]
					t0 = mem64[stack + frame.run_v]
					a0 -= t0
					t0 = mem64[stack + frame.gh]
					a0 *= t0
					a0 <<= 2
					a1 = mem64[stack + frame.em_h]
					invoke _ttf_sdiv64 // advise:ignore alias-clobber
					movi @t0, TTF_OFF_PTS_Y
					t0 += ws_s
					t1 = idx_s
					t1 <<= 2
					mem32[t0 + t1] = res:32
					idx_s += 1
					t1 = mem64[stack + frame.npts_v]
				end
			end

			// Walk each contour and emit line / quadratic Bezier edges
			t0 = mem64[stack + frame.ok_v]
			if t0 ~= 0 then
				t0 = 0
				mem64[stack + frame.c_start] = t0
				mem64[stack + frame.c_idx]   = t0

				t1 = mem64[stack + frame.ncont]
				while t0 <u t1 do
					movi @a0, TTF_OFF_END_PTS
					a0 += ws_s
					t1 = t0
					t1 <<= 1
					a2 = mem16[a0 + t1]     // c_end
					mem64[stack + frame.c_end] = a2
					a1 = mem64[stack + frame.c_start]
					if a1 <=u a2 then
						// Determine starting on-curve point (st_x, st_y)
						movi @a3, TTF_OFF_PTS_FLG
						a3 += ws_s
						movi @cur_p, TTF_OFF_PTS_X
						cur_p += ws_s
						movi @end_p, TTF_OFF_PTS_Y
						end_p += ws_s

						t0 = mem8[a3 + a1]
						t0 &= 1
						if t0 ~= 0 then
							// First point on-curve
							t1 = a1
							t1 <<= 2
							t0:32 = mem32[cur_p + t1]
							t0 <<= 32
							t0 >>>= 32
							mem64[stack + frame.st_x] = t0
							t0:32 = mem32[end_p + t1]
							t0 <<= 32
							t0 >>>= 32
							mem64[stack + frame.st_y] = t0
							idx_s = a1
							idx_s += 1      // iterate c_start+1..c_end
							mem64[stack + frame.npts_v] = a2 // loop upper bound
						else
							t0 = mem8[a3 + a2]
							t0 &= 1
							if t0 ~= 0 then
								// Last point on-curve -> iterate c_start..c_end-1, close to last!
								t1 = a2
								t1 <<= 2
								t0:32 = mem32[cur_p + t1]
								t0 <<= 32
								t0 >>>= 32
								mem64[stack + frame.st_x] = t0
								t0:32 = mem32[end_p + t1]
								t0 <<= 32
								t0 >>>= 32
								mem64[stack + frame.st_y] = t0
								idx_s = a1
								if a2 >u a1 then
									t0 = a2
									t0 -= 1
									mem64[stack + frame.npts_v] = t0
								else
									idx_s = a2
									idx_s += 1
									mem64[stack + frame.npts_v] = a2
								end
							else
								// Both first and last off-curve -> midpoint(last, first)
								t1 = a2
								t1 <<= 2
								a0:32 = mem32[cur_p + t1]
								a0 <<= 32
								a0 >>>= 32
								t1 = a1
								t1 <<= 2
								t0:32 = mem32[cur_p + t1]
								t0 <<= 32
								t0 >>>= 32
								a0 += t0
								a0 >>>= 1
								mem64[stack + frame.st_x] = a0

								t1 = a2
								t1 <<= 2
								a0:32 = mem32[end_p + t1]
								a0 <<= 32
								a0 >>>= 32
								t1 = a1
								t1 <<= 2
								t0:32 = mem32[end_p + t1]
								t0 <<= 32
								t0 >>>= 32
								a0 += t0
								a0 >>>= 1
								mem64[stack + frame.st_y] = a0
								idx_s = a1
								mem64[stack + frame.npts_v] = a2
							end
						end

						t0 = mem64[stack + frame.st_x]
						mem64[stack + frame.cur_x] = t0
						t0 = mem64[stack + frame.st_y]
						mem64[stack + frame.cur_y] = t0
						t0 = 0
						mem64[stack + frame.has_off] = t0

						t1 = mem64[stack + frame.npts_v]
						while idx_s <=u t1 do
							t1 = idx_s
							t1 <<= 2
							a3:32 = mem32[cur_p + t1]
							a3 <<= 32
							a3 >>>= 32                  // p_x
							a2:32 = mem32[end_p + t1]
							a2 <<= 32
							a2 >>>= 32                  // p_y

							movi @t0, TTF_OFF_PTS_FLG
							t0 += ws_s
							t0 = mem8[t0 + idx_s]
							t0 &= 1
							if t0 == 0 then
								// Off-curve point
								t0 = mem64[stack + frame.has_off]
								if t0 ~= 0 then
									// Consecutive off-curve -> implied on-curve midpoint
									t0 = mem64[stack + frame.off_x]
									t0 += a3
									t0 >>>= 1           // mid_x
									t1 = mem64[stack + frame.off_y]
									t1 += a2
									t1 >>>= 1           // mid_y
									mem64[stack + frame.run_v] = a3
									mem64[stack + frame.asc_v] = a2

									// Load old cur_x/cur_y/off_x BEFORE updating cur_x/cur_y to midpoint
									a0 = f_s
									a1 = mem64[stack + frame.cur_x]
									a2 = mem64[stack + frame.cur_y]
									a3 = mem64[stack + frame.off_x]
									mem64[stack + frame.cur_x] = t0
									mem64[stack + frame.cur_y] = t1

									t1 <<= 32
									t0:32 := t0:32
									t1 |= t0
									t0 = mem64[stack + frame.off_y]
									if_abi win64_x64
										sub rsp, 64
										mov [rsp + 32], @t0
										mov [rsp + 40], @t1
										call add_quad
										add rsp, 64
									elseif_arch x86_64
										mov r8, @t0
										mov r9, @t1
										call add_quad
									elseif_arch aarch64
										mov x4, @t0
										mov x5, @t1
										bl add_quad
									end
									a3 = mem64[stack + frame.run_v]
									a2 = mem64[stack + frame.asc_v]
								end
								mem64[stack + frame.off_x] = a3
								mem64[stack + frame.off_y] = a2
								t0 = 1
								mem64[stack + frame.has_off] = t0
							else
								// On-curve point
								t0 = mem64[stack + frame.has_off]
								if t0 ~= 0 then
									mem64[stack + frame.run_v] = a3
									mem64[stack + frame.asc_v] = a2
									t1 := a2
									t1 <<= 32
									t0:32 := a3:32
									t1 |= t0
									t0 = mem64[stack + frame.off_y]
									a0 = f_s
									a1 = mem64[stack + frame.cur_x]
									a2 = mem64[stack + frame.cur_y]
									a3 = mem64[stack + frame.off_x]
									if_abi win64_x64
										sub rsp, 64
										mov [rsp + 32], @t0
										mov [rsp + 40], @t1
										call add_quad
										add rsp, 64
									elseif_arch x86_64
										mov r8, @t0
										mov r9, @t1
										call add_quad
									elseif_arch aarch64
										mov x4, @t0
										mov x5, @t1
										bl add_quad
									end
									t0 = 0
									mem64[stack + frame.has_off] = t0
									a3 = mem64[stack + frame.run_v]
									a2 = mem64[stack + frame.asc_v]
								else
									mem64[stack + frame.run_v] = a3
									mem64[stack + frame.asc_v] = a2
									t0 := a2
									a0 = f_s
									a1 = mem64[stack + frame.cur_x]
									a2 = mem64[stack + frame.cur_y]
									if_abi win64_x64
										sub rsp, 48
										mov [rsp + 32], @t0
										call add_edge
										add rsp, 48
									elseif_arch x86_64
										mov r8, @t0
										call add_edge
									elseif_arch aarch64
										mov x4, @t0
										bl add_edge
									end
									a3 = mem64[stack + frame.run_v]
									a2 = mem64[stack + frame.asc_v]
								end
								mem64[stack + frame.cur_x] = a3
								mem64[stack + frame.cur_y] = a2
							end
							idx_s += 1
							t1 = mem64[stack + frame.npts_v]
						end

						// Close contour back to (st_x, st_y)
						t0 = mem64[stack + frame.has_off]
						if t0 ~= 0 then
							t1 = mem64[stack + frame.st_y]
							t1 <<= 32
							t0 = mem64[stack + frame.st_x]
							t0:32 := t0:32
							t1 |= t0
							t0 = mem64[stack + frame.off_y]
							a0 = f_s
							a1 = mem64[stack + frame.cur_x]
							a2 = mem64[stack + frame.cur_y]
							a3 = mem64[stack + frame.off_x]
							if_abi win64_x64
								sub rsp, 64
								mov [rsp + 32], @t0
								mov [rsp + 40], @t1
								call add_quad
								add rsp, 64
							elseif_arch x86_64
								mov r8, @t0
								mov r9, @t1
								call add_quad
							elseif_arch aarch64
								mov x4, @t0
								mov x5, @t1
								bl add_quad
							end
						else
							a0 = f_s
							a1 = mem64[stack + frame.cur_x]
							a2 = mem64[stack + frame.cur_y]
							a3 = mem64[stack + frame.st_x]
							t0 = mem64[stack + frame.st_y]
							if_abi win64_x64
								sub rsp, 48
								mov [rsp + 32], @t0
								call add_edge
								add rsp, 48
							elseif_arch x86_64
								mov r8, @t0
								call add_edge
							elseif_arch aarch64
								mov x4, @t0
								bl add_edge
							end
						end
					end

					t0 = mem64[stack + frame.c_end]
					t0 += 1
					mem64[stack + frame.c_start] = t0
					t0 = mem64[stack + frame.c_idx]
					t0 += 1
					mem64[stack + frame.c_idx] = t0
					t1 = mem64[stack + frame.ncont]
				end
			end
			.es_done:
		end
		ret
	end

// ---- scanline_fill(arg0=font, arg1=alpha_buf, arg2=gw, arg3=gh) ----
// 4x vertical supersampled analytic scanline rasterizer (nonzero winding rule).

scanline_fill:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let edges_s @ abi.s0, xings_s @ abi.s1, sy_s @ abi.s2, xcnt_s @ abi.s3, eidx_s @ abi.s4

		if a0 == 0 then
			ret
		end
		t0:32 = mem32[a0 + TtfFont.edge_cnt]
		if t0 == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(alpha: u64, ecnt: u64, gw: u64, max_sy: u64, max_x8: u64, x_top: u64, dir_v: u64, xa: u64, xb: u64, row_p: u64, wind: u64, j_idx: u64), align 16
			mem64[stack + frame.ecnt]  = t0
			mem64[stack + frame.alpha] = a1
			a2:32 := a2:32
			a3:32 := a3:32
			mem64[stack + frame.gw]    = a2
			t0 = a2
			t0 <<= 8
			mem64[stack + frame.max_x8] = t0
			t0 = a3
			t0 <<= 2
			mem64[stack + frame.max_sy] = t0

			t1 = mem64[a0 + TtfFont.cache]
			movi @edges_s, TTF_OFF_EDGES
			edges_s += t1
			movi @xings_s, TTF_OFF_XINGS
			xings_s += t1

			sy_s = 0
			t1 = mem64[stack + frame.max_sy]
			while sy_s <u t1 do
				// Collect crossings on sub-scanline sy_s: y_min <= sy_s < y_max
				xcnt_s = 0
				eidx_s = 0
				t1 = mem64[stack + frame.ecnt]
				while eidx_s <u t1 do
					t0 = eidx_s
					t0 <<= 4
					t0 += edges_s

					// Load signed (x0, y0, x1, y1)
					a0:32 = mem32[t0 + TtfEdge.y0]
					a0 <<= 32
					a0 >>>= 32
					a1:32 = mem32[t0 + TtfEdge.y1]
					a1 <<= 32
					a1 >>>= 32
					a2:32 = mem32[t0 + TtfEdge.x0]
					a2 <<= 32
					a2 >>>= 32
					a3:32 = mem32[t0 + TtfEdge.x1]
					a3 <<= 32
					a3 >>>= 32
					t0 = 1                  // dir = +1 (downward)
					if a0 >s a1 then
						t1 = a0
						a0 = a1
						a1 = t1
						t1 = a2
						a2 = a3
						a3 = t1
						movi @t0, -1        // dir = -1 (upward)
					end

					if sy_s >=s a0 then
						if sy_s <s a1 then
							if xcnt_s <u TTF_MAX_XINGS then
								// x_int = x_top + ((x_bot - x_top) * (sy - y_min)) / (y_max - y_min)
								mem64[stack + frame.x_top] = a2
								mem64[stack + frame.dir_v] = t0
								a3 -= a2    // dx
								t1 = sy_s
								t1 -= a0    // sy - y_min
								a1 -= a0    // dy > 0
								a0 = a3
								a0 *= t1
								invoke _ttf_sdiv64 // advise:ignore alias-clobber
								t0 = mem64[stack + frame.x_top]
								res += t0

								t1 = xcnt_s
								t1 <<= 3
								mem32[xings_s + t1] = res:32
								t1 += 4
								t0 = mem64[stack + frame.dir_v]
								mem32[xings_s + t1] = t0:32
								xcnt_s += 1
							end
						end
					end

					eidx_s += 1
					t1 = mem64[stack + frame.ecnt]
				end

				if xcnt_s >=u 2 then
					// Insertion sort xings[0..xcnt_s-1] by signed x_int
					eidx_s = 1
					while eidx_s <u xcnt_s do
						t0 = eidx_s
						t0 <<= 3
						a2:32 = mem32[xings_s + t0]
						a2 <<= 32
						a2 >>>= 32                  // key_x
						t0 += 4
						a3:32 = mem32[xings_s + t0] // key_dir

						t0 = eidx_s
						t0 -= 1
						mem64[stack + frame.j_idx] = t0
						while t0 >=s 0 do
							t0 <<= 3
							a0:32 = mem32[xings_s + t0]
							a0 <<= 32
							a0 >>>= 32
							if a0 <=s a2 then
								break
							end
							t1 = t0
							t1 += 4
							a1:32 = mem32[xings_s + t1]
							t0 += 8
							mem32[xings_s + t0] = a0:32
							t0 += 4
							mem32[xings_s + t0] = a1:32
							t0 = mem64[stack + frame.j_idx]
							t0 -= 1
							mem64[stack + frame.j_idx] = t0
						end
						t0 = mem64[stack + frame.j_idx]
						t0 += 1
						t0 <<= 3
						mem32[xings_s + t0] = a2:32
						t0 += 4
						mem32[xings_s + t0] = a3:32
						eidx_s += 1
					end

					// Compute alpha row pointer: py = sy_s >> 2
					t1 = sy_s
					t1 >>= 2
					t0 = mem64[stack + frame.gw]
					t1 *= t0
					t0 = mem64[stack + frame.alpha]
					t1 += t0
					mem64[stack + frame.row_p] = t1

					// Walk sorted crossings with nonzero winding rule
					t0 = 0
					mem64[stack + frame.wind] = t0
					eidx_s = 0
					while eidx_s <u xcnt_s do
						t0 = eidx_s
						t0 += 1
						if t0 >=u xcnt_s then
							break
						end
						t1 = eidx_s
						t1 <<= 3
						t1 += 4
						t0:32 = mem32[xings_s + t1]
						t0 <<= 32
						t0 >>>= 32
						t1 = mem64[stack + frame.wind]
						t1 += t0
						mem64[stack + frame.wind] = t1
						if t1 ~= 0 then
							t1 = eidx_s
							t1 <<= 3
							a0:32 = mem32[xings_s + t1]
							a0 <<= 32
							a0 >>>= 32              // xa
							t1 += 8
							a1:32 = mem32[xings_s + t1]
							a1 <<= 32
							a1 >>>= 32              // xb

							if a0 <s 0 then
								a0 = 0
							end
							t0 = mem64[stack + frame.max_x8]
							if a1 >s t0 then
								a1 = t0
							end
							if a0 <s a1 then
								mem64[stack + frame.xa] = a0
								mem64[stack + frame.xb] = a1
								a2 = a0
								a2 >>= 8            // px0
								a3 = a1
								a3 -= 1
								a3 >>= 8            // px1
								while a2 <=s a3 do
									a0 = a2
									a0 <<= 8        // px_lo
									a1 = a0
									a1 += 256       // px_hi
									t0 = mem64[stack + frame.xa]
									if a0 <s t0 then
										a0 = t0
									end
									t0 = mem64[stack + frame.xb]
									if a1 >s t0 then
										a1 = t0
									end
									a1 -= a0        // overlap 0..256
									a1 += 2
									a1 >>= 2        // 0..64
									t1 = mem64[stack + frame.row_p]
									t0 = mem8[t1 + a2]
									t0 += a1
									if t0 >u 255 then
										t0 = 255
									end
									mem8[t1 + a2] = t0
									a2 += 1
								end
							end
						end
						eidx_s += 1
					end
				end

				sy_s += 1
				t1 = mem64[stack + frame.max_sy]
			end
		end
		ret
	end

// ---- draw_tofu(arg0=alpha_buf, arg1=gw, arg2=gh) ----

draw_tofu:
	do
		let buf @ abi.arg0, gw @ abi.arg1, gh @ abi.arg2
		let lx1 @ abi.arg3, ly1 @ abi.s2, y @ abi.s3
		let t0 @ abi.t0, t1 @ abi.t1
		let row_p @ abi.s0, x @ abi.s1

		gw:32 := gw:32
		gh:32 := gh:32
		if gw <u 4 then
			ret
		end
		if gh <u 6 then
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3
			lx1 = gw
			lx1 -= 2
			ly1 = gh
			ly1 -= 3
			y = 2
			while y <=u ly1 do
				row_p = y
				row_p *= gw
				row_p += buf
				t0 = 220
				if y == 2 then
					x = 1
					while x <=u lx1 do
						mem8[row_p + x] = t0
						x += 1
					end
				elseif y == ly1 then
					x = 1
					while x <=u lx1 do
						mem8[row_p + x] = t0
						x += 1
					end
				else
					mem8[row_p + 1] = t0
					mem8[row_p + lx1] = t0
				end
				y += 1
			end
		end
		ret
	end

// ---- get_glyph(arg0=font, arg1=cp:u32, arg2=phys_gw:u32, arg3=phys_gh:u32) -> ret0=*TtfCacheEntry ----

get_glyph:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let f_s @ abi.s0, ent_s @ abi.s1, cp_s @ abi.s2, gw_s @ abi.s3, gh_s @ abi.s4, comp_p @ abi.s2

		if a0 == 0 then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(key_wh: u64, c_end: u64, c_cnt: u64, c_flg: u64, c_gid: u64, c_dx: u64, c_dy: u64), align 16
			f_s = a0
			cp_s:32 := a1:32
			gw_s:32 := a2:32
			gh_s:32 := a3:32

			if gw_s <u 1 then
				gw_s = 1
			end
			if gw_s >u TTF_MAX_GW then
				gw_s = TTF_MAX_GW
			end
			if gh_s <u 1 then
				gh_s = 1
			end
			if gh_s >u TTF_MAX_GH then
				gh_s = TTF_MAX_GH
			end

			// key_wh = gw | (gh << 16); fold high bits into 512-slot hash
			t0 = gh_s
			t0 <<= 16
			t0 |= gw_s
			mem64[stack + frame.key_wh] = t0

			movi @t1, 2654435761
			t1 *= cp_s
			a0 = t0
			a0 >>= 9
			t1 ~= t0
			t1 ~= a0
			t1 &= TTF_CACHE_SLOTS - 1
			movi @a0, TtfCacheEntry.SIZE
			t1 *= a0
			ent_s = mem64[f_s + TtfFont.cache]
			ent_s += t1

			// Fast path: cache hit!
			t0:32 = mem32[ent_s + TtfCacheEntry.valid]
			a0 = 0
			if t0 ~= 0 then
				t0:32 = mem32[ent_s + TtfCacheEntry.key_cp]
				if t0 == cp_s then
					t0:32 = mem32[ent_s + TtfCacheEntry.key_wh]
					t1 = mem64[stack + frame.key_wh]
					if t0 == t1 then
						a0 = 1
					end
				end
			end

			if a0 == 0 then
				// Cache miss: clear valid, clear alpha buffer, rasterize
				t0 = 0
				mem32[ent_s + TtfCacheEntry.valid]  = t0:32
				mem32[ent_s + TtfCacheEntry.key_cp] = cp_s:32
				t1 = mem64[stack + frame.key_wh]
				mem32[ent_s + TtfCacheEntry.key_wh] = t1:32
				mem16[ent_s + TtfCacheEntry.gw]     = gw_s
				mem16[ent_s + TtfCacheEntry.gh]     = gh_s

				a0 = ent_s
				a0 += TtfCacheEntry.alpha
				a1 = gw_s
				a1 *= gh_s
				t0 = 0
				t1 = 0
				while t0 <u a1 do
					mem8[a0 + t0] = t1
					t0 += 1
				end

				// Space (U+0020) and NBSP (U+00A0) stay blank
				a0 = 0                      // done flag
				if cp_s == 0x20 then
					a0 = 1
				elseif cp_s == 0xA0 then
					a0 = 1
				end

				if a0 == 0 then
					a0 = f_s
					a1 = cp_s
					invoke cmap_lookup // advise:ignore alias-clobber
					if res == 0 then
						// Missing glyph -> tofu box
						a0 = ent_s
						a0 += TtfCacheEntry.alpha
						a1 = gw_s
						a2 = gh_s
						invoke draw_tofu // advise:ignore alias-clobber
					else
						// Locate glyph [g_start, g_end) via loca table
						t0 = mem64[f_s + TtfFont.data]
						a1:32 = mem32[f_s + TtfFont.loca_off]
						a1 += t0
						t0:32 = mem32[f_s + TtfFont.loca_fmt]
						if t0 == 0 then
							t1 = res
							t1 <<= 1
							a1 += t1
							a0 = a1
							invoke _ttf_be16
							a2 = res
							a2 <<= 1        // g_start
							a0 = a1
							a0 += 2
							invoke _ttf_be16
							a3 = res
							a3 <<= 1        // g_end
						else
							t1 = res
							t1 <<= 2
							a1 += t1
							a0 = a1
							invoke _ttf_be32
							a2 = res        // g_start
							a0 = a1
							a0 += 4
							invoke _ttf_be32
							a3 = res        // g_end
						end

						t0:32 = mem32[f_s + TtfFont.glyf_len]
						if a2 <u a3 then
							if a3 <=u t0 then
								t1:32 = mem32[f_s + TtfFont.glyf_off]
								a1 = mem64[f_s + TtfFont.data]
								comp_p = a1
								comp_p += t1
								comp_p += a2                // glyph start ptr
								a1 += t1
								a1 += a3                    // glyph end ptr
								mem64[stack + frame.c_end] = a1

								t0 = 0
								mem32[f_s + TtfFont.edge_cnt] = t0:32

								t0 = comp_p
								t0 += 10
								if t0 <=u a1 then
									a0 = comp_p
									invoke _ttf_be16s
									if res >s 0 then
										// Simple glyph
										a0 = f_s
										a1 = comp_p
										a2 = mem64[stack + frame.c_end]
										a3 = mem64[stack + frame.key_wh]
										t0 = 0
										t1 = 0
										if_abi win64_x64
											sub rsp, 64
											mov [rsp + 32], @t0
											mov [rsp + 40], @t1
											call extract_simple
											add rsp, 64
										elseif_arch x86_64
											mov r8, @t0
											mov r9, @t1
											call extract_simple
										elseif_arch aarch64
											mov x4, @t0
											mov x5, @t1
											bl extract_simple
										end
									elseif res <s 0 then
										// Compound glyph (up to 8 components, bounds-checked against c_end!)
										comp_p += 10
										t0 = 0
										mem64[stack + frame.c_cnt] = t0
										while t0 <u 8 do
											t1 = comp_p
											t1 += 4
											a1 = mem64[stack + frame.c_end]
											if t1 >u a1 then
												break
											end
											a0 = comp_p
											invoke _ttf_be16
											mem64[stack + frame.c_flg] = res
											a0 = comp_p
											a0 += 2
											invoke _ttf_be16
											mem64[stack + frame.c_gid] = res
											comp_p += 4

											t0 = mem64[stack + frame.c_flg]
											t0 &= 1         // ARG_1_AND_2_ARE_WORDS
											if t0 ~= 0 then
												t1 = comp_p
												t1 += 4
												a1 = mem64[stack + frame.c_end]
												if t1 >u a1 then
													break
												end
												a0 = comp_p
												invoke _ttf_be16s
												mem64[stack + frame.c_dx] = res
												a0 = comp_p
												a0 += 2
												invoke _ttf_be16s
												mem64[stack + frame.c_dy] = res
												comp_p += 4
											else
												t1 = comp_p
												t1 += 2
												a1 = mem64[stack + frame.c_end]
												if t1 >u a1 then
													break
												end
												t0 = mem8[comp_p + 0]
												t0 <<= 56
												t0 >>>= 56
												mem64[stack + frame.c_dx] = t0
												t0 = mem8[comp_p + 1]
												t0 <<= 56
												t0 >>>= 56
												mem64[stack + frame.c_dy] = t0
												comp_p += 2
											end

											// Zero offsets if not ARGS_ARE_XY_VALUES (bit 1)
											t0 = mem64[stack + frame.c_flg]
											t0 &= 2
											if t0 == 0 then
												t0 = 0
												mem64[stack + frame.c_dx] = t0
												mem64[stack + frame.c_dy] = t0
											end

											// Skip optional transform matrix words
											t0 = mem64[stack + frame.c_flg]
											t1 = t0
											t1 &= 0x0008
											if t1 ~= 0 then
												comp_p += 2
											else
												t1 = t0
												t1 &= 0x0040
												if t1 ~= 0 then
													comp_p += 4
												else
													t1 = t0
													t1 &= 0x0080
													if t1 ~= 0 then
														comp_p += 8
													end
												end
											end

											// Look up sub-glyph via loca and extract if simple
											a2 = mem64[stack + frame.c_gid]
											t0:32 = mem32[f_s + TtfFont.num_glyphs]
											if a2 <u t0 then
												t0 = mem64[f_s + TtfFont.data]
												a1:32 = mem32[f_s + TtfFont.loca_off]
												a1 += t0
												t0:32 = mem32[f_s + TtfFont.loca_fmt]
												if t0 == 0 then
													t1 = a2
													t1 <<= 1
													a1 += t1
													a0 = a1
													invoke _ttf_be16
													a2 = res
													a2 <<= 1
													a0 = a1
													a0 += 2
													invoke _ttf_be16
													a3 = res
													a3 <<= 1
												else
													t1 = a2
													t1 <<= 2
													a1 += t1
													a0 = a1
													invoke _ttf_be32
													a2 = res
													a0 = a1
													a0 += 4
													invoke _ttf_be32
													a3 = res
												end

												t0:32 = mem32[f_s + TtfFont.glyf_len]
												if a2 <u a3 then
													if a3 <=u t0 then
														t1:32 = mem32[f_s + TtfFont.glyf_off]
														t0 = mem64[f_s + TtfFont.data]
														a1 = t0
														a1 += t1
														a1 += a2
														a2 = t0
														a2 += t1
														a2 += a3
														a0 = f_s
														a3 = mem64[stack + frame.key_wh]
														t0 = mem64[stack + frame.c_dx]
														t1 = mem64[stack + frame.c_dy]
														if_abi win64_x64
															sub rsp, 64
															mov [rsp + 32], @t0
															mov [rsp + 40], @t1
															call extract_simple
															add rsp, 64
														elseif_arch x86_64
															mov r8, @t0
															mov r9, @t1
															call extract_simple
														elseif_arch aarch64
															mov x4, @t0
															mov x5, @t1
															bl extract_simple
														end
													end
												end
											end

											t0 = mem64[stack + frame.c_cnt]
											t0 += 1
											mem64[stack + frame.c_cnt] = t0
											t1 = mem64[stack + frame.c_flg]
											t1 &= 0x0020    // MORE_COMPONENTS
											if t1 == 0 then
												break
											end
										end
									end

									// Rasterize collected edges into entry->alpha
									a0 = f_s
									a1 = ent_s
									a1 += TtfCacheEntry.alpha
									a2 = gw_s
									a3 = gh_s
									invoke scanline_fill // advise:ignore alias-clobber
								end
							else
								a0 = ent_s
								a0 += TtfCacheEntry.alpha
								a1 = gw_s
								a2 = gh_s
								invoke draw_tofu // advise:ignore alias-clobber
							end
						end
					end
				end

				// Publish valid = 1 only after rasterization completes
				t0 = 1
				mem32[ent_s + TtfCacheEntry.valid] = t0:32
			end

			res = ent_s
		end
		ret
	end

end

// ============================================================================
// Region: text_metrics (Opt-in <= 4-arg proportional TTF metrics & UTF-8 measure)
// Requires `emit ttf.text` for `cmap_lookup`, `_ttf_be16`, `_ttf_be16s`, `_ttf_be32`, `_ttf_sdiv64`.
// ============================================================================

region text_metrics, exec, align=16

// _ttf_scale_fu(arg0=val_fu:i64, arg1=pixel_height:u64, arg2=upem:u64) -> ret0=scaled_px:i64
// Rounds half away from zero: sign(v) * ((|v| * pixel_height + upem / 2) / upem)
_ttf_scale_fu:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		if a2 == 0 then
			res = 0
			ret
		end
		frame save abi.lr, locals(neg_f: u64), align 16
			t0 = 0
			if a0 <s 0 then
				t0 = 1
				a0 = -a0
			end
			mem64[stack + frame.neg_f] = t0
			a0 *= a1
			t1 = a2
			t1 >>= 1
			a0 += t1
			a1 := a2
			invoke _ttf_sdiv64 // advise:ignore alias-clobber
			t0 = mem64[stack + frame.neg_f]
			if t0 ~= 0 then
				res = -res
			end
		end
		ret
	end

// glyph_metrics(arg0=font:*const TtfFont, arg1=codepoint:u32, arg2=pixel_height:u32, arg3=out:*TtfGlyphMetrics) -> ret0=0 ok / -1 err
glyph_metrics:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let f_s @ abi.s0, out_s @ abi.s1, pxh_s @ abi.s2, upem_s @ abi.s3, gid_s @ abi.s4

		if a0 == 0 then
			res = -1
			ret
		end
		if a3 == 0 then
			res = -1
			ret
		end
		a2:32 := a2:32
		if a2 == 0 then
			res = -1
			ret
		end
		t0:32 = mem32[a0 + TtfFont.valid]
		if t0 == 0 then
			res = -1
			ret
		end
		t0:32 = mem32[a0 + TtfFont.upem]
		if t0 == 0 then
			res = -1
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(adv_fu: u64, lsb_fu: u64, x0_fu: u64, y0_fu: u64, x1_fu: u64, y1_fu: u64, gptr: u64), align 16
			f_s    = a0
			out_s  = a3
			pxh_s  = a2
			upem_s = t0

			// 1. Resolve codepoint -> glyph ID via cmap
			a1:32 := a1:32
			invoke cmap_lookup // advise:ignore alias-clobber
			gid_s = res

			// 2. Read per-glyph advanceWidth & lsb from hmtx (fallback to font.adv_width / 0)
			t0:32 = mem32[f_s + TtfFont.adv_width]
			mem64[stack + frame.adv_fu] = t0
			t0 = 0
			mem64[stack + frame.lsb_fu] = t0
			mem64[stack + frame.x0_fu]  = t0
			mem64[stack + frame.y0_fu]  = t0
			mem64[stack + frame.x1_fu]  = t0
			mem64[stack + frame.y1_fu]  = t0

			t0:32 = mem32[f_s + TtfFont.hmtx_off]
			if t0 ~= 0 then
				t1:32 = mem32[f_s + TtfFont.num_hmetrics]
				if t1 ~= 0 then
					a2 = mem64[f_s + TtfFont.data]
					a3 = mem64[f_s + TtfFont.size]
					if gid_s <u t1 then
						// Full longHorMetric entry: 4 bytes (u16 adv, i16 lsb)
						a1 = gid_s
						a1 <<= 2
						a1 += t0
						t1 = a1
						t1 += 4
						if t1 <=u a3 then
							a0 = a2
							a0 += a1
							mem64[stack + frame.gptr] = a0
							invoke _ttf_be16
							mem64[stack + frame.adv_fu] = res
							a0 = mem64[stack + frame.gptr]
							a0 += 2
							invoke _ttf_be16s
							mem64[stack + frame.lsb_fu] = res
						end
					else
						// Monospace tail: adv from last longHorMetric, lsb from leftSideBearings[]
						a1 = t1
						a1 -= 1
						a1 <<= 2
						a1 += t0
						a0 = a1
						a0 += 2
						if a0 <=u a3 then
							a0 = a2
							a0 += a1
							invoke _ttf_be16
							mem64[stack + frame.adv_fu] = res
						end
						// lsb_off = hmtx_off + num_hmetrics * 4 + (gid - num_hmetrics) * 2
						t0:32 = mem32[f_s + TtfFont.hmtx_off]
						t1:32 = mem32[f_s + TtfFont.num_hmetrics]
						a1 = t1
						a1 <<= 2
						a1 += t0
						a0 = gid_s
						a0 -= t1
						a0 <<= 1
						a1 += a0
						t0 = a1
						t0 += 2
						a3 = mem64[f_s + TtfFont.size]
						if t0 <=u a3 then
							a0 = mem64[f_s + TtfFont.data]
							a0 += a1
							invoke _ttf_be16s
							mem64[stack + frame.lsb_fu] = res
						end
					end
				end
			end

			// 3. Read glyph bounding box (xMin, yMin, xMax, yMax) from glyf via loca
			t0:32 = mem32[f_s + TtfFont.num_glyphs]
			if gid_s <u t0 then
				a1:32 = mem32[f_s + TtfFont.loca_off]
				t0 = mem64[f_s + TtfFont.data]
				a1 += t0
				t0:32 = mem32[f_s + TtfFont.loca_fmt]
				if t0 == 0 then
					t1 = gid_s
					t1 <<= 1
					a1 += t1
					a0 = a1
					invoke _ttf_be16
					a2 = res
					a2 <<= 1
					a0 = a1
					a0 += 2
					invoke _ttf_be16
					a3 = res
					a3 <<= 1
				else
					t1 = gid_s
					t1 <<= 2
					a1 += t1
					a0 = a1
					invoke _ttf_be32
					a2 = res
					a0 = a1
					a0 += 4
					invoke _ttf_be32
					a3 = res
				end

				t0:32 = mem32[f_s + TtfFont.glyf_len]
				if a2 <u a3 then
					if a3 <=u t0 then
						t1 = a3
						t1 -= a2
						if t1 >=u 10 then
							t0:32 = mem32[f_s + TtfFont.glyf_off]
							a1 = mem64[f_s + TtfFont.data]
							a1 += t0
							a1 += a2
							mem64[stack + frame.gptr] = a1

							a0 = a1
							a0 += 2
							invoke _ttf_be16s
							mem64[stack + frame.x0_fu] = res
							a0 = mem64[stack + frame.gptr]
							a0 += 4
							invoke _ttf_be16s
							mem64[stack + frame.y0_fu] = res
							a0 = mem64[stack + frame.gptr]
							a0 += 6
							invoke _ttf_be16s
							mem64[stack + frame.x1_fu] = res
							a0 = mem64[stack + frame.gptr]
							a0 += 8
							invoke _ttf_be16s
							mem64[stack + frame.y1_fu] = res
						end
					end
				end
			end

			// 4. Scale all metrics from font units to pixel_height and write TtfGlyphMetrics
			a0 = mem64[stack + frame.adv_fu]
			a1 = pxh_s
			a2 = upem_s
			invoke _ttf_scale_fu // advise:ignore alias-clobber
			mem32[out_s + TtfGlyphMetrics.advance_px] = res:32

			a0 = mem64[stack + frame.lsb_fu]
			a1 = pxh_s
			a2 = upem_s
			invoke _ttf_scale_fu // advise:ignore alias-clobber
			mem32[out_s + TtfGlyphMetrics.left_side_bearing] = res:32

			a0 = mem64[stack + frame.x0_fu]
			a1 = pxh_s
			a2 = upem_s
			invoke _ttf_scale_fu // advise:ignore alias-clobber
			mem32[out_s + TtfGlyphMetrics.x0] = res:32

			a0 = mem64[stack + frame.y0_fu]
			a1 = pxh_s
			a2 = upem_s
			invoke _ttf_scale_fu // advise:ignore alias-clobber
			mem32[out_s + TtfGlyphMetrics.y0] = res:32

			a0 = mem64[stack + frame.x1_fu]
			a1 = pxh_s
			a2 = upem_s
			invoke _ttf_scale_fu // advise:ignore alias-clobber
			mem32[out_s + TtfGlyphMetrics.x1] = res:32

			a0 = mem64[stack + frame.y1_fu]
			a1 = pxh_s
			a2 = upem_s
			invoke _ttf_scale_fu // advise:ignore alias-clobber
			mem32[out_s + TtfGlyphMetrics.y1] = res:32

			a0:32 = mem32[f_s + TtfFont.ascent]
			a0 <<= 32
			a0 >>>= 32
			a1 = pxh_s
			a2 = upem_s
			invoke _ttf_scale_fu // advise:ignore alias-clobber
			mem32[out_s + TtfGlyphMetrics.ascender] = res:32

			a0:32 = mem32[f_s + TtfFont.descent]
			a0 <<= 32
			a0 >>>= 32
			a1 = pxh_s
			a2 = upem_s
			invoke _ttf_scale_fu // advise:ignore alias-clobber
			mem32[out_s + TtfGlyphMetrics.descender] = res:32

			a0:32 = mem32[f_s + TtfFont.line_gap]
			a0 <<= 32
			a0 >>>= 32
			a1 = pxh_s
			a2 = upem_s
			invoke _ttf_scale_fu // advise:ignore alias-clobber
			mem32[out_s + TtfGlyphMetrics.line_gap] = res:32

			t0 = 0
			mem32[out_s + TtfGlyphMetrics._pad] = t0:32
			res = 0
		end
		ret
	end

// measure_utf8(arg0=font:*const TtfFont, arg1=text:*const u8, arg2=len:usize, arg3=pixel_height:u32) -> ret0=total_px:u64
measure_utf8:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let f_s @ abi.s0, cur_s @ abi.s1, end_s @ abi.s2, pxh_s @ abi.s3, total_s @ abi.s4

		if a0 == 0 then
			res = 0
			ret
		end
		if a1 == 0 then
			res = 0
			ret
		end
		if a2 == 0 then
			res = 0
			ret
		end
		a3:32 := a3:32
		if a3 == 0 then
			res = 0
			ret
		end
		t0:32 = mem32[a0 + TtfFont.valid]
		if t0 == 0 then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(gm: u8[40]), align 16
			f_s     = a0
			cur_s   = a1
			end_s   = a1
			end_s  += a2
			pxh_s   = a3
			total_s = 0

			while cur_s <u end_s do
				// Decode next UTF-8 codepoint into a1
				t0 = mem8[cur_s]
				if t0 <u 0x80 then
					a1 = t0
					cur_s += 1
				elseif t0 <u 0xC2 then
					// Invalid leading/continuation byte -> U+FFFD
					movi @a1, 0xFFFD
					cur_s += 1
				elseif t0 <u 0xE0 then
					// 2-byte UTF-8 sequence
					a2 = end_s
					a2 -= cur_s
					if a2 >=u 2 then
						t1 = mem8[cur_s + 1]
						a3 = t1
						a3 &= 0xC0
						if a3 == 0x80 then
							a1 = t0
							a1 &= 0x1F
							a1 <<= 6
							t1 &= 0x3F
							a1 |= t1
							cur_s += 2
						else
							movi @a1, 0xFFFD
							cur_s += 1
						end
					else
						movi @a1, 0xFFFD
						cur_s += 1
					end
				elseif t0 <u 0xF0 then
					// 3-byte UTF-8 sequence (RFC 3629: reject overlong < U+0800 and surrogates U+D800..U+DFFF)
					a2 = end_s
					a2 -= cur_s
					if a2 >=u 3 then
						t1 = mem8[cur_s + 1]
						a3 = mem8[cur_s + 2]
						a2 = t1
						a2 &= 0xC0
						if a2 == 0x80 then
							a2 = a3
							a2 &= 0xC0
							if a2 == 0x80 then
								a1 = t0
								a1 &= 0x0F
								a1 <<= 12
								t1 &= 0x3F
								t1 <<= 6
								a1 |= t1
								a3 &= 0x3F
								a1 |= a3
								if a1 <u 0x800 then
									movi @a1, 0xFFFD
									cur_s += 1
								else
									movi @a2, 0xD800
									movi @a3, 0xDFFF
									if a1 >=u a2 then
										if a1 <=u a3 then
											movi @a1, 0xFFFD
											cur_s += 1
										else
											cur_s += 3
										end
									else
										cur_s += 3
									end
								end
							else
								movi @a1, 0xFFFD
								cur_s += 1
							end
						else
							movi @a1, 0xFFFD
							cur_s += 1
						end
					else
						movi @a1, 0xFFFD
						cur_s += 1
					end
				elseif t0 <u 0xF5 then
					// 4-byte UTF-8 sequence (RFC 3629: reject overlong < U+10000 and > U+10FFFF)
					a2 = end_s
					a2 -= cur_s
					if a2 >=u 4 then
						t1 = mem8[cur_s + 1]
						a2 = t1
						a2 &= 0xC0
						if a2 == 0x80 then
							a3 = mem8[cur_s + 2]
							a2 = a3
							a2 &= 0xC0
							if a2 == 0x80 then
								a1 = mem8[cur_s + 3]
								a2 = a1
								a2 &= 0xC0
								if a2 == 0x80 then
									t0 &= 0x07
									t0 <<= 18
									t1 &= 0x3F
									t1 <<= 12
									t0 |= t1
									a3 &= 0x3F
									a3 <<= 6
									t0 |= a3
									a1 &= 0x3F
									a1 |= t0
									movi @a2, 0x10000
									movi @a3, 0x10FFFF
									if a1 <u a2 then
										movi @a1, 0xFFFD
										cur_s += 1
									elseif a1 >u a3 then
										movi @a1, 0xFFFD
										cur_s += 1
									else
										cur_s += 4
									end
								else
									movi @a1, 0xFFFD
									cur_s += 1
								end
							else
								movi @a1, 0xFFFD
								cur_s += 1
							end
						else
							movi @a1, 0xFFFD
							cur_s += 1
						end
					else
						movi @a1, 0xFFFD
						cur_s += 1
					end
				else
					movi @a1, 0xFFFD
					cur_s += 1
				end

				a0 = f_s
				a2 = pxh_s
				addr_stack @a3, frame.gm
				invoke glyph_metrics // advise:ignore alias-clobber
				if res == 0 then
					t0:32 = mem32[stack + frame.gm + TtfGlyphMetrics.advance_px]
					t0 <<= 32
					t0 >>>= 32
					if t0 >s 0 then
						total_s += t0
					end
				end
			end

			res = total_s
		end
		ret
	end

end
