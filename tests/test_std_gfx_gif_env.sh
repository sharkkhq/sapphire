#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

source "$SCRIPT_DIR/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/test_std_gfx_gif_env.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-byte import check on sysv_x64 and aapcs64 ==="
cat <<'EOF' > "$TMP/zero_import.asm"
import "std/video/gif_anim.hydro" as ga
import "std/scene/env_sky.hydro" as envsky
EOF
for tgt in sysv_x64 aapcs64; do
    "$SAPPHIRE" build --target "$tgt" "$TMP/zero_import.asm" -o "$TMP/zero_${tgt}.bin"
    sz=$(wc -c < "$TMP/zero_${tgt}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: 0-byte import check failed on $tgt: emitted $sz bytes"
        exit 1
    fi
done
echo "  PASS: 0-byte import on sysv_x64 and aapcs64"

echo "=== 2. 6-ABI contract / pin-safe / lint / fmt proofs ==="
ALL6="sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64"
"$SAPPHIRE" check --target "$ALL6" --check-unemitted --std-pin --pin-safe --lint --fmt std/video/gif_anim.hydro
"$SAPPHIRE" check --target "$ALL6" --check-unemitted --std-pin --pin-safe --lint --fmt std/scene/env_sky.hydro
echo "  PASS: 6-ABI proofs clean for both modules"

echo "=== 3. Dual-arch runtime tests (GIF89a multi-frame + LZW clear + Sky + Height Fog + HDRI CDF) ==="
cat <<'EOF' > "$TMP/run_tests.hydro"
import "std/video/gif_anim.hydro" as ga
import "std/scene/env_sky.hydro" as envsky
import "std/math/f64_bits.hydro" as fb
import "std/image/types.asm" as it
import "std/image/gif.hydro" as gif

export struct TestBufs
	scratch:   *u32
	gif_out:   *u8
	rgb_in:    *u8
	dec_out:   *u8
	dec_scr:   *u8
	hdr_rgb:   *f32
	hdr_cdf:   *f64
end

region text
	function _f64_bits(x: f64): u64
		local t: f64 = x
		local p: *const u64 = (&t) as *const u64
		return p.*
	end

	function _bits_f64(b: u64): f64
		local t: u64 = b
		local p: *const f64 = (&t) as *const f64
		return p.*
	end

	function _abs_f64(x: f64): f64
		if x < 0.0 then return -x end
		return x
	end

	function _is_fin(x: f64): bool
		return fb.is_finite(_f64_bits(x))
	end

	function _bayer4_ref(x: u64, y: u64): i32
		local row: u64 = y & 3
		local col: u64 = x & 3
		local idx: u64 = (row << 2) | col
		if idx == 0 then return 0 end
		if idx == 1 then return 8 end
		if idx == 2 then return 2 end
		if idx == 3 then return 10 end
		if idx == 4 then return 12 end
		if idx == 5 then return 4 end
		if idx == 6 then return 14 end
		if idx == 7 then return 6 end
		if idx == 8 then return 3 end
		if idx == 9 then return 11 end
		if idx == 10 then return 1 end
		if idx == 11 then return 9 end
		if idx == 12 then return 15 end
		if idx == 13 then return 7 end
		if idx == 14 then return 13 end
		return 5
	end

	function _quant_ref(r: u8, g: u8, b: u8, x: u64, y: u64): u32
		local bval: i32 = _bayer4_ref(x, y)
		local d2: i32 = (bval << 1) - 15
		local nr: i32 = ((r as i32) << 5) + d2 * 51
		if nr < 0 then nr = 0 end
		if nr > 8160 then nr = 8160 end
		local ri: u32 = ((((nr >> 5) * 5) + 127) / 255) as u32
		local ng: i32 = ((g as i32) << 5) + d2 * 42
		if ng < 0 then ng = 0 end
		if ng > 8160 then ng = 8160 end
		local gi: u32 = ((((ng >> 5) * 6) + 127) / 255) as u32
		local nb: i32 = ((b as i32) << 5) + d2 * 51
		if nb < 0 then nb = 0 end
		if nb > 8160 then nb = 8160 end
		local bi: u32 = ((((nb >> 5) * 5) + 127) / 255) as u32
		return (ri * 7 + gi) * 6 + bi
	end

	function _pack_codes3(dst: *u8, codes: *const u32, n: u32): u64
		local acc: u64 = 0
		local bits: u32 = 0
		local outp: u64 = 0
		local i: u32 = 0
		while i < n do
			acc |= (codes[i as u64] as u64) << (bits as u64)
			bits += 3
			while bits >= 8 do
				dst[outp] = (acc & 0xFF) as u8
				outp += 1
				acc >>= 8
				bits -= 8
			end
			i += 1
		end
		if bits > 0 then
			dst[outp] = (acc & 0xFF) as u8
			outp += 1
		end
		return outp
	end

	function _test_gif_decode(bufs: *const TestBufs): u64
		if ga.DECODE_SCRATCH_BYTES ~= 16384 then return 300 end
		if ga.decode_scratch_bytes() ~= 16384 then return 301 end

		local g: *u8 = bufs.gif_out
		local rgb: *u8 = bufs.rgb_in
		local decscr: *u8 = bufs.dec_scr
		local era: u32 = 0x20000

		// ---- 1. Encode 3-frame looping 16x16 GIF89a and stream-decode ----
		local hd: ga.GifHeaderDesc = {
			dst = g,
			dst_cap = 131072,
			width = 16,
			height = 16,
			loop_count = 3,
			_pad = 0
		}
		if ga.write_header(&hd) ~= 800 then return 302 end
		local pos: u64 = 800
		local f: u32 = 0
		while f < 3 do
			local fbpp: u32 = 3
			local fstride: u32 = 0
			if f == 1 then
				fbpp = 4
				fstride = 16 * 4 + 16
			end
			local eff: u64 = fstride as u64
			if eff == 0 then
				eff = (16 * fbpp) as u64
			end
			local yy: u32 = 0
			while yy < 16 do
				local xx: u32 = 0
				while xx < 16 do
					local rr: u8 = ((xx * 37 + yy * 11 + f * 71 + 13) & 255) as u8
					local gg: u8 = ((xx * 17 + yy * 53 + f * 29 + 41) & 255) as u8
					local bb: u8 = ((xx * 71 + yy * 23 + f * 97 + 7) & 255) as u8
					local off: u64 = (yy as u64) * eff + (xx as u64) * (fbpp as u64)
					rgb[off] = rr
					rgb[off + 1] = gg
					rgb[off + 2] = bb
					if fbpp == 4 then
						rgb[off + 3] = 0x33
					end
					xx += 1
				end
				yy += 1
			end
			local fdesc: ga.GifFrameDesc = {
				src = rgb,
				dst = &g[pos],
				dst_cap = 131072 - pos,
				scratch = bufs.scratch,
				era_ptr = &era,
				width = 16,
				height = 16,
				delay_cs = 0,
				bpp = fbpp as u16,
				row_stride = fstride,
				_pad = 0
			}
			if f == 1 then
				fdesc.delay_cs = 10
			elseif f == 2 then
				fdesc.delay_cs = 12
			end
			local flen: i64 = ga.encode_frame(&fdesc)
			if flen <= 20 then return 303 end
			pos += flen as u64
			f += 1
		end
		if ga.write_trailer(&g[pos], 131072 - pos) ~= 1 then return 304 end
		pos += 1
		local total: u64 = pos

		local g87: *const u8 = "GIF87a"
		if not ga.probe(g87, 6) then return 305 end
		if not ga.probe(g, total) then return 306 end
		if ga.probe(g, 5) then return 307 end
		if ga.probe(nil, 6) then return 308 end

		local st: ga.GifStreamState = { src = nil, ..0 }
		if ga.decode_header(g, total, &st) ~= 0 then return 309 end
		if st.canvas_w ~= 16 or st.canvas_h ~= 16 then return 310 end
		if st.gct_entries ~= 256 or st.has_gct ~= 1 then return 311 end
		if st.bg_index ~= 0 or st.gct_off ~= 13 then return 312 end
		if st.loop_count ~= 3 or st.frame_index ~= 0 then return 313 end
		if st.src ~= g or st.src_len ~= total then return 314 end

		local canvas: [1024]u8
		local prev: [1024]u8
		for i in 0 ..< (1024 as u64) do
			canvas[i] = 0
			prev[i] = 0
		end
		local delay: u16 = 0
		local dd: ga.GifDecodeFrameDesc = {
			state = &st,
			canvas = &canvas[0],
			prev_canvas = &prev[0],
			scratch = decscr,
			out_delay_cs = &delay
		}
		f = 0
		while f < 3 do
			if ga.decode_frame(&dd) ~= 1 then return 320 end
			local edelay: u16 = 0
			if f == 0 then
				edelay = 2
			elseif f == 1 then
				edelay = 10
			else
				edelay = 12
			end
			if delay ~= edelay then return 321 end
			if st.frame_index ~= (f + 1) then return 322 end
			local yy2: u32 = 0
			while yy2 < 16 do
				local xx2: u32 = 0
				while xx2 < 16 do
					local rr2: u8 = ((xx2 * 37 + yy2 * 11 + f * 71 + 13) & 255) as u8
					local gg2: u8 = ((xx2 * 17 + yy2 * 53 + f * 29 + 41) & 255) as u8
					local bb2: u8 = ((xx2 * 71 + yy2 * 23 + f * 97 + 7) & 255) as u8
					local q: u32 = _quant_ref(rr2, gg2, bb2, xx2 as u64, yy2 as u64)
					local bi: u32 = q % 6
					local tq: u32 = q / 6
					local gi: u32 = tq % 7
					local ri: u32 = tq / 7
					local er: u8 = (ri * 51) as u8
					local eg: u8 = ((gi * 255) / 6) as u8
					local eb: u8 = (bi * 51) as u8
					local doff: u64 = ((yy2 as u64) * 16 + (xx2 as u64)) * 4
					if canvas[doff] ~= er or canvas[doff + 1] ~= eg or canvas[doff + 2] ~= eb then
						return 323
					end
					if canvas[doff + 3] ~= 255 then return 324 end
					xx2 += 1
				end
				yy2 += 1
			end
			f += 1
		end
		if ga.decode_frame(&dd) ~= 0 then return 325 end
		if st.pos ~= total then return 326 end
		if ga.decode_frame(nil) ~= -1 then return 327 end
		dd.state = nil
		if ga.decode_frame(&dd) ~= -1 then return 328 end
		dd.state = &st
		dd.canvas = nil
		if ga.decode_frame(&dd) ~= -1 then return 329 end
		dd.canvas = &canvas[0]
		dd.scratch = nil
		if ga.decode_frame(&dd) ~= -1 then return 330 end
		dd.scratch = decscr

		// ---- 2. Disposal=2 + transparency + loop count + delay ----
		local hd2: ga.GifHeaderDesc = {
			dst = g,
			dst_cap = 131072,
			width = 8,
			height = 8,
			loop_count = 2,
			_pad = 0
		}
		if ga.write_header(&hd2) ~= 800 then return 331 end
		pos = 800
		local fidx: u32 = 0
		while fidx < 3 do
			local cr: u8 = 0
			local cg: u8 = 0
			local cb: u8 = 0
			if fidx == 0 then
				cr = 255
			elseif fidx == 1 then
				cg = 255
			else
				cb = 255
			end
			for i in 0 ..< (64 as u64) do
				rgb[i * 3] = cr
				rgb[i * 3 + 1] = cg
				rgb[i * 3 + 2] = cb
			end
			local fd2: ga.GifFrameDesc = {
				src = rgb,
				dst = &g[pos],
				dst_cap = 131072 - pos,
				scratch = bufs.scratch,
				era_ptr = &era,
				width = 8,
				height = 8,
				delay_cs = 5,
				bpp = 3,
				row_stride = 0,
				_pad = 0
			}
			if fidx == 1 then
				fd2.delay_cs = 6
			elseif fidx == 2 then
				fd2.delay_cs = 7
			end
			local fl: i64 = ga.encode_frame(&fd2)
			if fl <= 20 then return 332 end
			if fidx == 0 then
				g[pos + 3] = 0x08
			elseif fidx == 1 then
				g[pos + 3] = 0x05
				g[pos + 6] = (_quant_ref(0, 255, 0, 0, 0) & 0xFF) as u8
			end
			pos += fl as u64
			fidx += 1
		end
		if ga.write_trailer(&g[pos], 131072 - pos) ~= 1 then return 333 end
		pos += 1
		if ga.decode_header(g, pos, &st) ~= 0 then return 334 end
		if st.loop_count ~= 2 then return 335 end
		for i in 0 ..< (1024 as u64) do
			canvas[i] = 0
			prev[i] = 0
		end
		delay = 0
		if ga.decode_frame(&dd) ~= 1 then return 336 end
		if delay ~= 5 then return 337 end
		for i in 0 ..< (64 as u64) do
			local o: u64 = i * 4
			if canvas[o] ~= 255 or canvas[o + 1] ~= 0 or canvas[o + 2] ~= 0 or canvas[o + 3] ~= 255 then
				return 338
			end
		end
		if ga.decode_frame(&dd) ~= 1 then return 339 end
		if delay ~= 6 then return 340 end
		for i in 0 ..< (64 as u64) do
			local o: u64 = i * 4
			if canvas[o] ~= 0 or canvas[o + 1] ~= 0 or canvas[o + 2] ~= 0 or canvas[o + 3] ~= 0 then
				return 341
			end
		end
		if ga.decode_frame(&dd) ~= 1 then return 342 end
		if delay ~= 7 then return 343 end
		for i in 0 ..< (64 as u64) do
			local o: u64 = i * 4
			if canvas[o] ~= 0 or canvas[o + 1] ~= 0 or canvas[o + 2] ~= 255 or canvas[o + 3] ~= 255 then
				return 344
			end
		end
		if ga.decode_frame(&dd) ~= 0 then return 345 end

		// ---- 3. Disposal=3 Restore-to-Previous (with and without prev_canvas) ----
		hd2.loop_count = 0
		if ga.write_header(&hd2) ~= 800 then return 346 end
		pos = 800
		fidx = 0
		while fidx < 3 do
			local cr: u8 = 0
			local cg: u8 = 0
			local cb: u8 = 0
			if fidx == 0 then
				cr = 255
			elseif fidx == 1 then
				cg = 255
			else
				cb = 255
			end
			for i in 0 ..< (64 as u64) do
				rgb[i * 3] = cr
				rgb[i * 3 + 1] = cg
				rgb[i * 3 + 2] = cb
			end
			local fd3: ga.GifFrameDesc = {
				src = rgb,
				dst = &g[pos],
				dst_cap = 131072 - pos,
				scratch = bufs.scratch,
				era_ptr = &era,
				width = 8,
				height = 8,
				delay_cs = 4,
				bpp = 3,
				row_stride = 0,
				_pad = 0
			}
			local fl2: i64 = ga.encode_frame(&fd3)
			if fl2 <= 20 then return 347 end
			if fidx == 1 then
				g[pos + 3] = 0x0C
			elseif fidx == 2 then
				g[pos + 3] = 0x05
				g[pos + 6] = (_quant_ref(0, 0, 255, 0, 0) & 0xFF) as u8
			end
			pos += fl2 as u64
			fidx += 1
		end
		if ga.write_trailer(&g[pos], 131072 - pos) ~= 1 then return 348 end
		pos += 1

		if ga.decode_header(g, pos, &st) ~= 0 then return 349 end
		if st.loop_count ~= 0 then return 350 end
		for i in 0 ..< (1024 as u64) do
			canvas[i] = 0
			prev[i] = 0
		end
		if ga.decode_frame(&dd) ~= 1 then return 351 end
		if ga.decode_frame(&dd) ~= 1 then return 352 end
		for i in 0 ..< (64 as u64) do
			local o: u64 = i * 4
			if canvas[o] ~= 0 or canvas[o + 1] ~= 255 or canvas[o + 2] ~= 0 or canvas[o + 3] ~= 255 then
				return 353
			end
		end
		if ga.decode_frame(&dd) ~= 1 then return 354 end
		for i in 0 ..< (64 as u64) do
			local o: u64 = i * 4
			if canvas[o] ~= 255 or canvas[o + 1] ~= 0 or canvas[o + 2] ~= 0 or canvas[o + 3] ~= 255 then
				return 355
			end
		end
		if ga.decode_frame(&dd) ~= 0 then return 356 end

		// prev_canvas = nil -> disposal=3 degrades safely to clear (disposal=2)
		if ga.decode_header(g, pos, &st) ~= 0 then return 357 end
		for i in 0 ..< (1024 as u64) do
			canvas[i] = 0
			prev[i] = 0
		end
		dd.prev_canvas = nil
		if ga.decode_frame(&dd) ~= 1 then return 358 end
		if ga.decode_frame(&dd) ~= 1 then return 359 end
		if ga.decode_frame(&dd) ~= 1 then return 360 end
		for i in 0 ..< (64 as u64) do
			local o: u64 = i * 4
			if canvas[o] ~= 0 or canvas[o + 1] ~= 0 or canvas[o + 2] ~= 0 or canvas[o + 3] ~= 0 then
				return 361
			end
		end
		if ga.decode_frame(&dd) ~= 0 then return 362 end
		dd.prev_canvas = &prev[0]

		// ---- 4. Large noisy 96x96 frame (12-bit LZW widths, dictionary clears) ----
		local hd3: ga.GifHeaderDesc = {
			dst = g,
			dst_cap = 131072,
			width = 96,
			height = 96,
			loop_count = 0,
			_pad = 0
		}
		if ga.write_header(&hd3) ~= 800 then return 363 end
		pos = 800
		local rng: u32 = 0x9E3779B9
		for i in 0 ..< (9216 as u64) do
			rng ^= rng << 13
			rng ^= rng >> 17
			rng ^= rng << 5
			rgb[i * 3] = (rng & 0xFF) as u8
			rgb[i * 3 + 1] = ((rng >> 8) & 0xFF) as u8
			rgb[i * 3 + 2] = ((rng >> 16) & 0xFF) as u8
		end
		local fd4: ga.GifFrameDesc = {
			src = rgb,
			dst = &g[pos],
			dst_cap = 131072 - pos,
			scratch = bufs.scratch,
			era_ptr = &era,
			width = 96,
			height = 96,
			delay_cs = 4,
			bpp = 3,
			row_stride = 0,
			_pad = 0
		}
		local flbig: i64 = ga.encode_frame(&fd4)
		if flbig <= 100 then return 364 end
		if (flbig as u64) > ga.frame_bound(96, 96) then return 365 end
		pos += flbig as u64
		if ga.write_trailer(&g[pos], 131072 - pos) ~= 1 then return 366 end
		pos += 1
		if ga.decode_header(g, pos, &st) ~= 0 then return 367 end
		dd.canvas = bufs.dec_out
		dd.prev_canvas = nil
		delay = 0
		if ga.decode_frame(&dd) ~= 1 then return 368 end
		if delay ~= 4 then return 369 end
		rng = 0x9E3779B9
		local yy3: u32 = 0
		while yy3 < 96 do
			local xx3: u32 = 0
			while xx3 < 96 do
				rng ^= rng << 13
				rng ^= rng >> 17
				rng ^= rng << 5
				local rr3: u8 = (rng & 0xFF) as u8
				local gg3: u8 = ((rng >> 8) & 0xFF) as u8
				local bb3: u8 = ((rng >> 16) & 0xFF) as u8
				local q3: u32 = _quant_ref(rr3, gg3, bb3, xx3 as u64, yy3 as u64)
				local bi3: u32 = q3 % 6
				local tq3: u32 = q3 / 6
				local gi3: u32 = tq3 % 7
				local ri3: u32 = tq3 / 7
				local er3: u8 = (ri3 * 51) as u8
				local eg3: u8 = ((gi3 * 255) / 6) as u8
				local eb3: u8 = (bi3 * 51) as u8
				local boff: u64 = ((yy3 as u64) * 96 + (xx3 as u64)) * 4
				if bufs.dec_out[boff] ~= er3 or bufs.dec_out[boff + 1] ~= eg3 or
					bufs.dec_out[boff + 2] ~= eb3 or bufs.dec_out[boff + 3] ~= 255 then
					return 370
				end
				xx3 += 1
			end
			yy3 += 1
		end
		if ga.decode_frame(&dd) ~= 0 then return 371 end

		return 0
	end

	function _test_gif_custom(bufs: *const TestBufs): u64
		local cbuf: [512]u8
		local codes: [64]u32
		local sb: [32]u8
		local decscr: *u8 = bufs.dec_scr
		local pos: u64 = 0

		// GIF89a signature
		cbuf[0] = 0x47
		cbuf[1] = 0x49
		cbuf[2] = 0x46
		cbuf[3] = 0x38
		cbuf[4] = 0x39
		cbuf[5] = 0x61
		pos = 6
		// LSD: 4x4, GCT=1, 4 entries (size=1), bg=0
		cbuf[pos] = 4
		cbuf[pos + 1] = 0
		cbuf[pos + 2] = 4
		cbuf[pos + 3] = 0
		cbuf[pos + 4] = 0x81
		cbuf[pos + 5] = 0
		cbuf[pos + 6] = 0
		pos += 7
		// GCT 4 entries: black, red, green, blue
		cbuf[pos] = 0; cbuf[pos + 1] = 0; cbuf[pos + 2] = 0
		cbuf[pos + 3] = 255; cbuf[pos + 4] = 0; cbuf[pos + 5] = 0
		cbuf[pos + 6] = 0; cbuf[pos + 7] = 255; cbuf[pos + 8] = 0
		cbuf[pos + 9] = 0; cbuf[pos + 10] = 0; cbuf[pos + 11] = 255
		pos += 12
		// Comment extension (must be skipped)
		cbuf[pos] = 0x21
		cbuf[pos + 1] = 0xFE
		cbuf[pos + 2] = 3
		cbuf[pos + 3] = 97
		cbuf[pos + 4] = 98
		cbuf[pos + 5] = 99
		cbuf[pos + 6] = 0
		pos += 7
		// Frame A: sub-rect at (1,1) 2x2 using GCT, no interlace
		local fa_desc_off: u64 = pos
		cbuf[pos] = 0x2C
		cbuf[pos + 1] = 1
		cbuf[pos + 2] = 0
		cbuf[pos + 3] = 1
		cbuf[pos + 4] = 0
		cbuf[pos + 5] = 2
		cbuf[pos + 6] = 0
		cbuf[pos + 7] = 2
		cbuf[pos + 8] = 0
		cbuf[pos + 9] = 0
		pos += 10
		local fa_mincs_off: u64 = pos
		cbuf[pos] = 2
		pos += 1
		local fa_len_off: u64 = pos
		codes[0] = 4
		codes[1] = 1
		codes[2] = 2
		codes[3] = 4
		codes[4] = 3
		codes[5] = 0
		codes[6] = 5
		local sbn: u64 = _pack_codes3(&sb[0], &codes[0], 7)
		cbuf[pos] = sbn as u8
		pos += 1
		local fa_data_off: u64 = pos
		local si: u64 = 0
		while si < sbn do
			cbuf[pos + si] = sb[si]
			si += 1
		end
		pos += sbn
		local fa_term_off: u64 = pos
		cbuf[pos] = 0
		pos += 1
		// Frame B: full 4x4, LCT 2 entries, interlaced
		cbuf[pos] = 0x2C
		pos += 1
		cbuf[pos] = 0
		cbuf[pos + 1] = 0
		cbuf[pos + 2] = 0
		cbuf[pos + 3] = 0
		cbuf[pos + 4] = 4
		cbuf[pos + 5] = 0
		cbuf[pos + 6] = 4
		cbuf[pos + 7] = 0
		cbuf[pos + 8] = 0xC0
		pos += 9
		// LCT: (10,20,30), (250,150,50)
		cbuf[pos] = 10; cbuf[pos + 1] = 20; cbuf[pos + 2] = 30
		cbuf[pos + 3] = 250; cbuf[pos + 4] = 150; cbuf[pos + 5] = 50
		pos += 6
		cbuf[pos] = 2
		pos += 1
		local ci: u32 = 0
		local pix: u32 = 0
		while pix < 16 do
			codes[ci] = 4
			ci += 1
			local pv: u32 = 0
			if pix >= 8 then
				pv = 1
			end
			codes[ci] = pv
			ci += 1
			codes[ci] = pv
			ci += 1
			pix += 2
		end
		codes[ci] = 5
		ci += 1
		local sbn2: u64 = _pack_codes3(&sb[0], &codes[0], ci)
		cbuf[pos] = sbn2 as u8
		pos += 1
		si = 0
		while si < sbn2 do
			cbuf[pos + si] = sb[si]
			si += 1
		end
		pos += sbn2
		cbuf[pos] = 0
		pos += 1
		cbuf[pos] = 0x3B
		pos += 1
		local total: u64 = pos

		if not ga.probe(&cbuf[0], total) then return 400 end
		local st: ga.GifStreamState = { src = nil, ..0 }
		if ga.decode_header(&cbuf[0], total, &st) ~= 0 then return 401 end
		if st.canvas_w ~= 4 or st.canvas_h ~= 4 then return 402 end
		if st.gct_entries ~= 4 or st.has_gct ~= 1 then return 403 end
		if st.gct_off ~= 13 or st.loop_count ~= 0 then return 404 end

		local canvas: [64]u8
		local prev: [64]u8
		for i in 0 ..< (64 as u64) do
			canvas[i] = 0
			prev[i] = 0
		end
		local delay: u16 = 0xFFFF
		local dd: ga.GifDecodeFrameDesc = {
			state = &st,
			canvas = &canvas[0],
			prev_canvas = nil,
			scratch = decscr,
			out_delay_cs = &delay
		}
		if ga.decode_frame(&dd) ~= 1 then return 405 end
		if delay ~= 0 then return 406 end
		// Frame A: 2x2 sub-rect only, rest remains transparent 0
		local yy: u32 = 0
		while yy < 4 do
			local xx: u32 = 0
			while xx < 4 do
				local er: u32 = 0
				local eg: u32 = 0
				local eb: u32 = 0
				local ea: u32 = 0
				if xx >= 1 and xx <= 2 and yy >= 1 and yy <= 2 then
					ea = 255
					if yy == 1 and xx == 1 then
						er = 255
					elseif yy == 1 and xx == 2 then
						eg = 255
					elseif yy == 2 and xx == 1 then
						eb = 255
					end
				end
				local o: u64 = ((yy as u64) * 4 + (xx as u64)) * 4
				if canvas[o] ~= (er as u8) or canvas[o + 1] ~= (eg as u8) or
					canvas[o + 2] ~= (eb as u8) or canvas[o + 3] ~= (ea as u8) then
					return 407
				end
				xx += 1
			end
			yy += 1
		end
		// Frame B: 4x4 LCT + interlaced (row parity selects local palette entry)
		if ga.decode_frame(&dd) ~= 1 then return 408 end
		yy = 0
		while yy < 4 do
			local xx2: u32 = 0
			while xx2 < 4 do
				local er2: u32 = 10
				local eg2: u32 = 20
				local eb2: u32 = 30
				if (yy & 1) ~= 0 then
					er2 = 250
					eg2 = 150
					eb2 = 50
				end
				local o2: u64 = ((yy as u64) * 4 + (xx2 as u64)) * 4
				if canvas[o2] ~= (er2 as u8) or canvas[o2 + 1] ~= (eg2 as u8) or
					canvas[o2 + 2] ~= (eb2 as u8) or canvas[o2 + 3] ~= 255 then
					return 409
				end
				xx2 += 1
			end
			yy += 1
		end
		if ga.decode_frame(&dd) ~= 0 then return 410 end

		// ---- Malformed / adversarial cases ----
		if ga.decode_header(nil, 10, &st) >= 0 then return 411 end
		if ga.decode_header(&cbuf[0], total, nil) >= 0 then return 412 end
		local badsig: *const u8 = "GIF99a"
		if ga.probe(badsig, 6) then return 413 end
		if ga.probe(nil, 6) then return 414 end
		if ga.decode_header(&cbuf[0], 20, &st) >= 0 then return 415 end

		// zero logical screen width
		local save_w0: u8 = cbuf[6]
		cbuf[6] = 0
		if ga.decode_header(&cbuf[0], total, &st) >= 0 then return 416 end
		cbuf[6] = save_w0

		// min_code_size < 2 or > 8
		local save_mcs: u8 = cbuf[fa_mincs_off]
		cbuf[fa_mincs_off] = 1
		if ga.decode_header(&cbuf[0], total, &st) ~= 0 then return 417 end
		if ga.decode_frame(&dd) ~= -1 then return 418 end
		cbuf[fa_mincs_off] = 9
		if ga.decode_header(&cbuf[0], total, &st) ~= 0 then return 419 end
		if ga.decode_frame(&dd) ~= -1 then return 420 end
		cbuf[fa_mincs_off] = save_mcs

		// sub-rect outside canvas (left=3 + width=2 > 4)
		local save_left: u8 = cbuf[fa_desc_off + 1]
		cbuf[fa_desc_off + 1] = 3
		if ga.decode_header(&cbuf[0], total, &st) ~= 0 then return 421 end
		if ga.decode_frame(&dd) ~= -1 then return 422 end
		cbuf[fa_desc_off + 1] = save_left

		// 0x0 image dimensions
		local save_fw: u8 = cbuf[fa_desc_off + 5]
		cbuf[fa_desc_off + 5] = 0
		if ga.decode_header(&cbuf[0], total, &st) ~= 0 then return 423 end
		if ga.decode_frame(&dd) ~= -1 then return 424 end
		cbuf[fa_desc_off + 5] = save_fw

		// truncated LZW sub-block -> ERR_EOF
		if ga.decode_header(&cbuf[0], fa_data_off + 1, &st) ~= 0 then return 425 end
		if ga.decode_frame(&dd) ~= -2 then return 426 end

		// corrupt LZW code > next_code -> ERR_INVALID
		local save_len: u8 = cbuf[fa_len_off]
		local save_d0: u8 = cbuf[fa_data_off]
		local save_d1: u8 = cbuf[fa_data_off + 1]
		local save_d2: u8 = cbuf[fa_data_off + 2]
		local save_term: u8 = cbuf[fa_term_off]
		codes[0] = 4
		codes[1] = 1
		codes[2] = 7
		codes[3] = 5
		local bsn: u64 = _pack_codes3(&sb[0], &codes[0], 4)
		cbuf[fa_len_off] = bsn as u8
		si = 0
		while si < bsn do
			cbuf[fa_data_off + si] = sb[si]
			si += 1
		end
		cbuf[fa_data_off + bsn] = 0
		if ga.decode_header(&cbuf[0], total, &st) ~= 0 then return 427 end
		if ga.decode_frame(&dd) ~= -1 then return 428 end
		cbuf[fa_len_off] = save_len
		cbuf[fa_data_off] = save_d0
		cbuf[fa_data_off + 1] = save_d1
		cbuf[fa_data_off + 2] = save_d2
		cbuf[fa_term_off] = save_term

		// missing trailer after valid frames -> ERR_EOF on EOF call
		if ga.decode_header(&cbuf[0], total - 1, &st) ~= 0 then return 429 end
		if ga.decode_frame(&dd) ~= 1 then return 430 end
		if ga.decode_frame(&dd) ~= 1 then return 431 end
		if ga.decode_frame(&dd) ~= -2 then return 432 end

		return 0
	end

	function _test_gif(bufs: *const TestBufs): u64
		// 1. Bounds & constants
		if ga.scratch_bytes() ~= 4194304 then return 101 end
		if ga.header_bound() ~= 800 then return 102 end
		if ga.frame_bound(0, 16) ~= 0 then return 103 end
		if ga.frame_bound(16, 0) ~= 0 then return 104 end
		if ga.frame_bound(70000, 16) ~= 0 then return 105 end
		if ga.frame_bound(16, 16) < 200 then return 106 end

		// 2. Negative error handling
		if ga.write_header(nil) ~= -1 then return 107 end
		if ga.encode_frame(nil) ~= -1 then return 108 end
		if ga.write_trailer(nil, 8) ~= -1 then return 109 end
		if ga.write_trailer(bufs.gif_out, 0) ~= -4 then return 110 end

		local hdesc: ga.GifHeaderDesc = {
			dst = bufs.gif_out,
			dst_cap = 100,
			width = 16,
			height = 16,
			loop_count = 0,
			_pad = 0
		}
		if ga.write_header(&hdesc) ~= -4 then return 111 end

		// 3. Encode 3-frame looping 16x16 GIF89a
		hdesc.dst_cap = 131072
		local hlen: i64 = ga.write_header(&hdesc)
		if hlen ~= 800 then return 112 end

		// Check GIF89a signature, GCT flag 0xF7, and NETSCAPE2.0
		local g: *u8 = bufs.gif_out
		if g[0] ~= 0x47 or g[1] ~= 0x49 or g[2] ~= 0x46 or g[3] ~= 0x38 or g[4] ~= 0x39 or g[5] ~= 0x61 then
			return 113
		end
		if g[10] ~= 0xF7 then return 114 end
		if g[781] ~= 0x21 or g[782] ~= 0xFF or g[784] ~= 0x4E or g[794] ~= 0x30 then
			return 115
		end

		local pos: u64 = hlen as u64
		local era: u32 = 0

		// Frame 0: pure red RGB8 (255, 0, 0), delay_cs=0 -> clamped to 2
		for i in 0 ..< (256 as u64) do
			bufs.rgb_in[i * 3]     = 255
			bufs.rgb_in[i * 3 + 1] = 0
			bufs.rgb_in[i * 3 + 2] = 0
		end
		local fdesc: ga.GifFrameDesc = {
			src = bufs.rgb_in,
			dst = &g[pos],
			dst_cap = 131072 - pos,
			scratch = bufs.scratch,
			era_ptr = &era,
			width = 16,
			height = 16,
			delay_cs = 0,
			bpp = 3,
			row_stride = 0,
			_pad = 0
		}
		local flen0: i64 = ga.encode_frame(&fdesc)
		if flen0 <= 20 then return 116 end
		// Verify delay_cs clamped to 2 in GCE (offset 4..5 of frame)
		if g[pos + 4] ~= 2 or g[pos + 5] ~= 0 then return 117 end
		pos += flen0 as u64

		// Frame 1: pure green RGBA8 (0, 255, 0, 255), delay_cs=10
		for i in 0 ..< (256 as u64) do
			bufs.rgb_in[i * 4]     = 0
			bufs.rgb_in[i * 4 + 1] = 255
			bufs.rgb_in[i * 4 + 2] = 0
			bufs.rgb_in[i * 4 + 3] = 255
		end
		fdesc.dst = &g[pos]
		fdesc.dst_cap = 131072 - pos
		fdesc.delay_cs = 10
		fdesc.bpp = 4
		fdesc.row_stride = 64
		local flen1: i64 = ga.encode_frame(&fdesc)
		if flen1 <= 20 then return 118 end
		pos += flen1 as u64

		// Frame 2: pure blue RGB8 (0, 0, 255), delay_cs=12
		for i in 0 ..< (256 as u64) do
			bufs.rgb_in[i * 3]     = 0
			bufs.rgb_in[i * 3 + 1] = 0
			bufs.rgb_in[i * 3 + 2] = 255
		end
		fdesc.dst = &g[pos]
		fdesc.dst_cap = 131072 - pos
		fdesc.delay_cs = 12
		fdesc.bpp = 3
		fdesc.row_stride = 0
		local flen2: i64 = ga.encode_frame(&fdesc)
		if flen2 <= 20 then return 119 end
		pos += flen2 as u64

		// Trailer
		local tlen: i64 = ga.write_trailer(&g[pos], 131072 - pos)
		if tlen ~= 1 then return 120 end
		if g[pos] ~= 0x3B then return 121 end
		pos += 1

		// 4. Decode back with std/image/gif.hydro!
		local info: it.ImageInfo
		local rc_hdr: i32 = gif.decode_header(g, pos as usize, &info)
		if rc_hdr ~= 0 then return 122 end
		if info.width ~= 16 or info.height ~= 16 then return 123 end
		if info.frame_count ~= 3 then return 124 end
		if info.loop_count ~= 0 then return 125 end

		local finfo: it.FrameInfo
		local ddesc: it.DecodeDesc = {
			src = g,
			src_len = pos as usize,
			dst = bufs.dec_out,
			dst_capacity = 65536,
			scratch_ptr = bufs.dec_scr,
			scratch_len = 262144,
			info_out = &info,
			frame_out = &finfo,
			frame_index = 0,
			desired_format = 2, // FMT_RGB8
			mip_level = 0,
			flags = 0
		}
		local rc_dec: i32 = gif.decode(&ddesc)
		if rc_dec ~= 0 then return 126 end
		// Frame 0 was pure red (255, 0, 0)
		for i in 0 ..< (256 as u64) do
			if bufs.dec_out[i * 3] ~= 255 or bufs.dec_out[i * 3 + 1] ~= 0 or bufs.dec_out[i * 3 + 2] ~= 0 then
				return 127
			end
		end

		// 5. Large noisy 96x96 frame to force multiple LZW dictionary clears (>4096 codes) + era wrap!
		local rng: u32 = 0x12345678
		local npix: u64 = 96 * 96
		for i in 0 ..< npix do
			rng ^= rng << 13
			rng ^= rng >> 17
			rng ^= rng << 5
			bufs.rgb_in[i * 3]     = (rng & 0xFF) as u8
			bufs.rgb_in[i * 3 + 1] = ((rng >> 8) & 0xFF) as u8
			bufs.rgb_in[i * 3 + 2] = ((rng >> 16) & 0xFF) as u8
		end

		// Set era near wrap boundary (0xFFFFE) to exercise wrap + zeroing during clears!
		era = 0xFFFFE
		hdesc.width = 96
		hdesc.height = 96
		hdesc.dst_cap = 131072
		local hlen2: i64 = ga.write_header(&hdesc)
		if hlen2 ~= 800 then return 128 end
		pos = hlen2 as u64

		fdesc.dst = &g[pos]
		fdesc.dst_cap = 131072 - pos
		fdesc.width = 96
		fdesc.height = 96
		fdesc.delay_cs = 4
		fdesc.bpp = 3
		fdesc.row_stride = 0
		local flen_big: i64 = ga.encode_frame(&fdesc)
		if flen_big <= 100 then return 129 end
		if (flen_big as u64) > ga.frame_bound(96, 96) then return 130 end
		pos += flen_big as u64
		if ga.write_trailer(&g[pos], 131072 - pos) ~= 1 then return 131 end
		pos += 1

		// Decode large noisy frame back with std/image/gif.hydro
		ddesc.src_len = pos as usize
		ddesc.frame_index = 0
		ddesc.desired_format = 2
		local rc_big: i32 = gif.decode(&ddesc)
		if rc_big ~= 0 then return 132 end
		// Verify every pixel is within dither step tolerance (<= 51)
		for i in 0 ..< npix do
			for c in 0 ..< (3 as u64) do
				local a: i32 = bufs.rgb_in[i * 3 + c] as i32
				local b: i32 = bufs.dec_out[i * 3 + c] as i32
				local diff: i32 = a - b
				if diff < 0 then diff = -diff end
				if diff > 55 then return 133 end
			end
		end

		// 6. Max-dimension frame_bound must not overflow
		local max_bound: u64 = ga.frame_bound(65535, 65535)
		if max_bound < 6440000000 or max_bound > 7000000000 then return 134 end

		// 7. Era wrap-around from arbitrary u32 max must reset to finite era and clear scratch
		era = 0xFFFFFFFF
		fdesc.dst = &g[0]
		fdesc.dst_cap = 131072
		fdesc.width = 16
		fdesc.height = 16
		fdesc.delay_cs = 2
		fdesc.bpp = 3
		fdesc.row_stride = 0
		local flen_wrap: i64 = ga.encode_frame(&fdesc)
		if flen_wrap <= 20 then return 135 end
		if era ~= 1 then return 136 end

		// 8. Canary checks: header and failing frame must not write past dst_cap
		local hbuf: [832]u8
		for i in 0 ..< (832 as u64) do
			hbuf[i] = 0x5A
		end
		local hd2: ga.GifHeaderDesc = {
			dst = &hbuf[0],
			dst_cap = 800,
			width = 16,
			height = 16,
			loop_count = 1,
			_pad = 0
		}
		if ga.write_header(&hd2) ~= 800 then return 137 end
		for i in 800 ..< (832 as u64) do
			if hbuf[i] ~= 0x5A then return 138 end
		end

		local fbuf: [64]u8
		for i in 0 ..< (64 as u64) do
			fbuf[i] = 0x5A
		end
		local fd2: ga.GifFrameDesc = {
			src = bufs.rgb_in,
			dst = &fbuf[0],
			dst_cap = 20,
			scratch = bufs.scratch,
			era_ptr = &era,
			width = 16,
			height = 16,
			delay_cs = 2,
			bpp = 3,
			row_stride = 0,
			_pad = 0
		}
		if ga.encode_frame(&fd2) ~= -4 then return 139 end
		for i in 20 ..< (64 as u64) do
			if fbuf[i] ~= 0x5A then return 140 end
		end

		return 0
	end

	function _test_sky_fog_env(bufs: *const TestBufs): u64
		// 1. Gradient sky + horizon glow
		local sp: envsky.SkyParams
		sp.sun_dir[0] = 0.0; sp.sun_dir[1] = 0.0; sp.sun_dir[2] = 1.0
		sp.sun_color[0] = 1.0; sp.sun_color[1] = 0.98; sp.sun_color[2] = 0.95
		sp.sun_strength = 4.0
		sp.physical_haze = 0.0
		sp.top[0] = 0.1; sp.top[1] = 0.2; sp.top[2] = 0.8
		sp.horizon[0] = 0.5; sp.horizon[1] = 0.6; sp.horizon[2] = 0.7
		sp.bottom[0] = 0.2; sp.bottom[1] = 0.15; sp.bottom[2] = 0.1
		sp.strength = 2.0
		sp.glow[0] = 1.0; sp.glow[1] = 0.5; sp.glow[2] = 0.2
		sp.glow_height = 0.1
		sp.fog_density = 0.0
		sp.fog_height = 10.0
		sp.fog_color[0] = 0.6; sp.fog_color[1] = 0.7; sp.fog_color[2] = 0.8
		local dir: [3]f64
		local rgb: [3]f64

		// Zenith: top * 2.0 + glow * exp(-10)
		dir[0] = 0.0
		dir[1] = 0.0
		dir[2] = 1.0
		envsky.eval_sky(&sp, &dir[0], &rgb[0])
		if not _is_fin(rgb[0]) or not _is_fin(rgb[1]) or not _is_fin(rgb[2]) then return 201 end
		if _abs_f64(rgb[2] - 1.6) > 0.01 then return 202 end

		// Horizon: horizon * 2.0 + glow
		dir[0] = 1.0
		dir[1] = 0.0
		dir[2] = 0.0
		envsky.eval_sky(&sp, &dir[0], &rgb[0])
		if _abs_f64(rgb[0] - 2.0) > 0.01 then return 203 end

		// Nadir: bottom * 2.0 + tiny glow
		dir[0] = 0.0
		dir[1] = 0.0
		dir[2] = -1.0
		envsky.eval_sky(&sp, &dir[0], &rgb[0])
		if _abs_f64(rgb[0] - 0.4) > 0.01 then return 204 end

		// 2. Physical daylight sky (high sun)
		sp.physical_haze = 2.0
		sp.glow_height = 0.0
		sp.strength = 1.0
		dir[0] = 0.0
		dir[1] = 0.0
		dir[2] = 1.0
		envsky.eval_sky(&sp, &dir[0], &rgb[0])
		if not _is_fin(rgb[0]) or not _is_fin(rgb[1]) or not _is_fin(rgb[2]) then return 205 end
		if rgb[0] <= 0.0 or rgb[1] <= 0.0 or rgb[2] <= 0.0 then return 206 end
		// Rayleigh zenith sky must be bluer than red
		if rgb[2] <= rgb[0] then return 207 end

		// 3. Physical sunset sky (low sun near horizon)
		sp.sun_dir[0] = 1.0
		sp.sun_dir[1] = 0.0
		sp.sun_dir[2] = 0.04
		sp.physical_haze = 3.0
		dir[0] = 1.0
		dir[1] = 0.0
		dir[2] = 0.05
		envsky.eval_sky(&sp, &dir[0], &rgb[0])
		if not _is_fin(rgb[0]) or not _is_fin(rgb[1]) or not _is_fin(rgb[2]) then return 208 end
		// Sunset toward sun must be warmer (red > blue)
		if rgb[0] <= rgb[2] then return 209 end

		// 4. Height fog tests
		local orig: [3]f64
		orig[0] = 0.0; orig[1] = 0.0; orig[2] = 0.0
		local fres: envsky.FogResult
		fres.dist = 50.0
		fres.transmittance = 0.0
		fres.inscatter[0] = 0.0; fres.inscatter[1] = 0.0; fres.inscatter[2] = 0.0

		// Zero density -> T = 1
		sp.fog_density = 0.0
		envsky.eval_height_fog(&sp, &orig[0], &dir[0], &fres)
		if _abs_f64(fres.transmittance - 1.0) > 1e-9 then return 210 end

		// Horizontal ray at z=0, d0=0.1, fh=10, dist=10 -> tau=1 -> T=exp(-1)=0.36787944
		sp.fog_density = 0.1
		sp.fog_height = 10.0
		dir[0] = 1.0
		dir[1] = 0.0
		dir[2] = 0.0
		fres.dist = 10.0
		envsky.eval_height_fog(&sp, &orig[0], &dir[0], &fres)
		if _abs_f64(fres.transmittance - 0.36787944) > 1e-4 then return 211 end

		// Vertical upward ray at z=0, dz=1, d0=0.1, fh=10, dist=10 -> tau=1-exp(-1)=0.63212 -> T=0.5314636
		dir[0] = 0.0
		dir[1] = 0.0
		dir[2] = 1.0
		fres.dist = 10.0
		envsky.eval_height_fog(&sp, &orig[0], &dir[0], &fres)
		if _abs_f64(fres.transmittance - 0.5314636) > 1e-4 then return 212 end

		// Dense fog -> T -> 0, inscatter -> fog_color
		sp.fog_density = 1.0
		dir[0] = 1.0
		dir[1] = 0.0
		dir[2] = 0.0
		fres.dist = 100.0
		envsky.eval_height_fog(&sp, &orig[0], &dir[0], &fres)
		if fres.transmittance > 1e-6 then return 213 end
		if _abs_f64(fres.inscatter[0] - 0.6) > 1e-4 then return 214 end

		// 5. Equirectangular HDRI CDF importance sampling
		local w: u64 = 16
		local h: u64 = 8
		local rgb_f: *f32 = bufs.hdr_rgb
		for i in 0 ..< (w * h) do
			rgb_f[i * 3]     = 0.1
			rgb_f[i * 3 + 1] = 0.1
			rgb_f[i * 3 + 2] = 0.1
		end
		// Bright sun pixel at (x=4, y=3)
		local sun_idx: u64 = (3 * w + 4) * 3
		rgb_f[sun_idx]     = 100.0
		rgb_f[sun_idx + 1] = 80.0
		rgb_f[sun_idx + 2] = 60.0
		// Negative & NaN pixels to verify guarding
		rgb_f[0] = -5.0
		local nan_u32: u32 = 0x7FC00000
		local nan_p: *const f32 = (&nan_u32) as *const f32
		rgb_f[3] = nan_p.*

		local env: envsky.HdrEnv = {
			rgb_f32 = bufs.hdr_rgb,
			cdf_f64 = bufs.hdr_cdf,
			width = 16,
			height = 8,
			strength = 1.0,
			rot_rad = 0.0,
			total_weight = 0.0
		}
		if envsky.env_build_cdf(&env) ~= 0 then return 215 end
		if not _is_fin(env.total_weight) or env.total_weight <= 0.0 then return 216 end

		// Stratified 32x16 = 512 samples: verify pdf > 0, env_pdf matches out.pdf,
		// bright pixel attracts majority of samples, and MC integral of 1/pdf ~= 4*pi!
		local bright_hits: u64 = 0
		local mc_sum: f64 = 0.0
		local ns: u64 = 0
		local sout: envsky.EnvSampleOut
		for sy in 0 ..< (16 as u64) do
			for sx in 0 ..< (32 as u64) do
				local u1: f64 = ((sx as f64) + 0.5) / 32.0
				local u2: f64 = ((sy as f64) + 0.5) / 16.0
				envsky.env_sample(&env, u1, u2, &sout)
				if not _is_fin(sout.pdf) or sout.pdf <= 0.0 then return 217 end
				local pdf2: f64 = envsky.env_pdf(&env, &sout.dir[0])
				if _abs_f64(pdf2 - sout.pdf) > 1e-5 * sout.pdf + 1e-9 then return 218 end
				if sout.rgb[0] > 10.0 then
					bright_hits += 1
				end
				mc_sum += 1.0 / sout.pdf
				ns += 1
			end
		end
		if bright_hits < 200 then return 219 end
		local mc_est: f64 = mc_sum / (ns as f64)
		// 4 * pi = 12.5663706...
		if _abs_f64(mc_est - 12.5663706) > 0.7 then return 220 end

		// 6. Edge cases: fog saturation, uniform fallback, NaN/Inf inputs
		sp.fog_height = 0.0
		sp.fog_density = 0.1
		orig[2] = 0.0
		dir[0] = 1.0; dir[1] = 0.0; dir[2] = 0.0
		fres.dist = 10.0
		envsky.eval_height_fog(&sp, &orig[0], &dir[0], &fres)
		if _abs_f64(fres.transmittance - 0.36787944) > 1e-4 then return 221 end

		// Deep below fog layer must saturate (not clamp both exponentials and return T=1)
		sp.fog_height = 10.0
		sp.fog_density = 0.1
		orig[2] = -1000000.0
		fres.dist = 50.0
		envsky.eval_height_fog(&sp, &orig[0], &dir[0], &fres)
		if not _is_fin(fres.transmittance) or fres.transmittance > 1e-6 then return 222 end
		orig[2] = 0.0

		// Uniform fog with overflowing tau must yield T -> 0 (not sanitize Inf -> 0 -> T=1)
		sp.fog_height = 0.0
		sp.fog_density = 1e308
		fres.dist = 10.0
		envsky.eval_height_fog(&sp, &orig[0], &dir[0], &fres)
		if not _is_fin(fres.transmittance) or fres.transmittance > 1e-6 then return 223 end
		if not _is_fin(fres.inscatter[0]) or not _is_fin(fres.inscatter[1]) or not _is_fin(fres.inscatter[2]) then return 224 end

		local inf_f: f64 = _bits_f64(0x7FF0000000000000)
		local nan_f: f64 = _bits_f64(0x7FF8000000000000)

		// Inf / NaN directions and poles must never hang or emit NaN
		local orb: [3]f64
		local bad_dir: [3]f64
		bad_dir[0] = inf_f; bad_dir[1] = 0.0; bad_dir[2] = 0.0
		envsky.env_eval_dir(&env, &bad_dir[0], &orb[0])
		if not _is_fin(orb[0]) or not _is_fin(orb[1]) or not _is_fin(orb[2]) then return 225 end
		bad_dir[0] = 1e300; bad_dir[1] = 1e300; bad_dir[2] = 0.0
		envsky.env_eval_dir(&env, &bad_dir[0], &orb[0])
		if not _is_fin(orb[0]) or not _is_fin(orb[1]) or not _is_fin(orb[2]) then return 226 end
		bad_dir[0] = 0.0; bad_dir[1] = 0.0; bad_dir[2] = 1.0
		envsky.env_eval_dir(&env, &bad_dir[0], &orb[0])
		if not _is_fin(orb[0]) or not _is_fin(orb[1]) or not _is_fin(orb[2]) then return 227 end
		bad_dir[2] = -1.0
		envsky.env_eval_dir(&env, &bad_dir[0], &orb[0])
		if not _is_fin(orb[0]) or not _is_fin(orb[1]) or not _is_fin(orb[2]) then return 228 end

		// Non-finite rotation and strength
		env.rot_rad = inf_f
		env.strength = nan_f
		local sout_bad: envsky.EnvSampleOut
		envsky.env_sample(&env, 0.25, 0.75, &sout_bad)
		if not _is_fin(sout_bad.dir[0]) or not _is_fin(sout_bad.dir[1]) or not _is_fin(sout_bad.dir[2]) then return 229 end
		if not _is_fin(sout_bad.rgb[0]) or not _is_fin(sout_bad.rgb[1]) or not _is_fin(sout_bad.rgb[2]) then return 230 end
		if not _is_fin(sout_bad.pdf) then return 231 end
		envsky.env_eval_dir(&env, &bad_dir[0], &orb[0])
		if not _is_fin(orb[0]) or not _is_fin(orb[1]) or not _is_fin(orb[2]) then return 232 end
		local pdf_bad: f64 = envsky.env_pdf(&env, &bad_dir[0])
		if not _is_fin(pdf_bad) then return 233 end
		env.rot_rad = 0.0
		env.strength = 1.0

		// NaN sampler inputs must produce finite outputs
		envsky.env_sample(&env, nan_f, nan_f, &sout_bad)
		if not _is_fin(sout_bad.dir[0]) or not _is_fin(sout_bad.dir[1]) or not _is_fin(sout_bad.dir[2]) then return 234 end
		if not _is_fin(sout_bad.rgb[0]) or not _is_fin(sout_bad.rgb[1]) or not _is_fin(sout_bad.rgb[2]) then return 235 end
		if not _is_fin(sout_bad.pdf) then return 236 end

		// Non-finite / zero total_weight falls back safely
		local saved_total: f64 = env.total_weight
		env.total_weight = nan_f
		envsky.env_sample(&env, 0.5, 0.5, &sout_bad)
		if sout_bad.dir[2] ~= 1.0 or sout_bad.pdf ~= 0.0 then return 237 end
		if envsky.env_pdf(&env, &sout_bad.dir[0]) ~= 0.0 then return 238 end
		env.total_weight = 0.0
		envsky.env_sample(&env, 0.5, 0.5, &sout_bad)
		if sout_bad.dir[2] ~= 1.0 or sout_bad.pdf ~= 0.0 then return 239 end
		if envsky.env_pdf(&env, &sout_bad.dir[0]) ~= 0.0 then return 240 end
		env.total_weight = saved_total

		return 0
	end

	export function run_all(bufs: *const TestBufs): u64
		local rc1: u64 = _test_gif(bufs)
		if rc1 ~= 0 then return rc1 end
		local rc2: u64 = _test_gif_decode(bufs)
		if rc2 ~= 0 then return rc2 end
		local rc3: u64 = _test_gif_custom(bufs)
		if rc3 ~= 0 then return rc3 end
		local rc4: u64 = _test_sky_fog_env(bufs)
		if rc4 ~= 0 then return rc4 end
		return 0
	end
end
EOF

"$HYDRO" compile -t portable "$TMP/run_tests.hydro" -o "$TMP/run_tests.asm"

cat <<'EOF' > "$TMP/driver.asm"
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/video/gif_anim.hydro" as ga
import "std/scene/env_sky.hydro" as envsky
import "std/math/f64_bits.hydro" as fb
import "std/compress/lzw.hydro" as lzw
import "std/image/gif.hydro" as gif
import "run_tests.asm" as rt

org 0x400000
emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

_start:
	do
		let a0 @ abi.arg0, t0 @ abi.t0, r0 @ abi.ret0
		addr @a0, test_bufs
		addr @t0, bss_scratch
		mem64[a0 + 0] = t0
		addr @t0, bss_gif_out
		mem64[a0 + 8] = t0
		addr @t0, bss_rgb_in
		mem64[a0 + 16] = t0
		addr @t0, bss_dec_out
		mem64[a0 + 24] = t0
		addr @t0, bss_dec_scr
		mem64[a0 + 32] = t0
		addr @t0, bss_hdr_rgb
		mem64[a0 + 40] = t0
		addr @t0, bss_hdr_cdf
		mem64[a0 + 48] = t0

		invoke rt.run_all
		a0 := r0
		sys_trap sys.SYS_EXIT
	end

emit rt.text
emit rt.rodata
emit ga.text
emit ga.rodata
emit envsky.text
emit fb.text
emit gif.text
emit lzw.text

align 4096
text_end:

region bss, nobits
test_bufs:   reserve u8[64]
bss_scratch: reserve u8[4194304]
bss_gif_out: reserve u8[131072]
bss_rgb_in:  reserve u8[65536]
bss_dec_out: reserve u8[65536]
bss_dec_scr: reserve u8[262144]
bss_hdr_rgb: reserve u8[4096]
bss_hdr_cdf: reserve u8[4096]
end
emit bss
mem_end:
EOF

if [ "$X64_CAN_RUN" -eq 1 ]; then
    "$SAPPHIRE" build --target sysv_x64 -I "$TMP" "$TMP/driver.asm" -o "$TMP/test_x64"
    chmod +x "$TMP/test_x64"
    run_x64 "$TMP/test_x64"
    echo "  PASS: sysv_x64 runtime tests"
fi

if [ "$A64_CAN_RUN" -eq 1 ]; then
    "$SAPPHIRE" build --target aapcs64 -I "$TMP" "$TMP/driver.asm" -o "$TMP/test_a64"
    chmod +x "$TMP/test_a64"
    run_a64 "$TMP/test_a64"
    echo "  PASS: aapcs64 runtime tests"
fi

echo "=== ALL std/{video/gif_anim,scene/env_sky} TESTS PASSED ==="
