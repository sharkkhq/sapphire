module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "std/bifrost/resources.asm" as res

// Internal: GFX10.3 SW_4KB_S (5) 12-bit intra-block byte offset (bpe=1/2/4/8/16, x, y) -> ret0
contract swizzle_offset
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// Internal: GFX10.3 SW_4KB_S total byte size (fmt, w, h, mip_levels) -> ret0=bytes
// hydro: function total_bytes(fmt: u32, w: u32, h: u32, mips: u32): u64
contract total_bytes
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 128
	stack_net 0
end

// Internal: GFX10.3 SW_4KB_S single mip info (tex*, mip, out_layout*, out_first_tail_and_pitch_blks*) -> ret0=Status
// hydro: function mip_info(tex: *const bt.Texture, mip: u32, out: *bt.MipLayout, aux: *u64): i32
contract mip_info
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 160
	stack_net 0
end

region text, align=16

// GFX10.3 SW_4KB_S (mode 5) exact 12-bit intra-block byte offset (pipe/bank-independent across RDNA2/3!)
swizzle_offset:
	do
		let bpe @ abi.arg0, x @ abi.arg1, y @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		t1:32 = bpe:32
		r0 = 0
		if t1:32 == 4 then
			// [0:0, 1:0, 2:X0, 3:X1, 4:Y0, 5:Y1, 6:Y2, 7:X2, 8:Y3, 9:X3, 10:Y4, 11:X4]
			t0:32 = x:32
			t0:32 &= 3
			t0:32 <<= 2
			r0:32 |= t0:32
			t0:32 = y:32
			t0:32 &= 7
			t0:32 <<= 4
			r0:32 |= t0:32
			t0:32 = x:32
			t0:32 &= 4
			t0:32 <<= 5
			r0:32 |= t0:32
			t0:32 = y:32
			t0:32 &= 8
			t0:32 <<= 5
			r0:32 |= t0:32
			t0:32 = x:32
			t0:32 &= 8
			t0:32 <<= 6
			r0:32 |= t0:32
			t0:32 = y:32
			t0:32 &= 16
			t0:32 <<= 6
			r0:32 |= t0:32
			t0:32 = x:32
			t0:32 &= 16
			t0:32 <<= 7
			r0:32 |= t0:32
		elseif t1:32 == 8 then
			// [0:0, 1:0, 2:0, 3:X0, 4:Y0, 5:Y1, 6:X1, 7:X2, 8:Y2, 9:X3, 10:Y3, 11:X4]
			t0:32 = x:32
			t0:32 &= 1
			t0:32 <<= 3
			r0:32 |= t0:32
			t0:32 = y:32
			t0:32 &= 3
			t0:32 <<= 4
			r0:32 |= t0:32
			t0:32 = x:32
			t0:32 &= 6
			t0:32 <<= 5
			r0:32 |= t0:32
			t0:32 = y:32
			t0:32 &= 4
			t0:32 <<= 6
			r0:32 |= t0:32
			t0:32 = x:32
			t0:32 &= 8
			t0:32 <<= 6
			r0:32 |= t0:32
			t0:32 = y:32
			t0:32 &= 8
			t0:32 <<= 7
			r0:32 |= t0:32
			t0:32 = x:32
			t0:32 &= 16
			t0:32 <<= 7
			r0:32 |= t0:32
		elseif t1:32 == 16 then
			// [0:0, 1:0, 2:0, 3:0, 4:Y0, 5:Y1, 6:X0, 7:X1, 8:Y2, 9:X2, 10:Y3, 11:X3]
			t0:32 = y:32
			t0:32 &= 3
			t0:32 <<= 4
			r0:32 |= t0:32
			t0:32 = x:32
			t0:32 &= 3
			t0:32 <<= 6
			r0:32 |= t0:32
			t0:32 = y:32
			t0:32 &= 4
			t0:32 <<= 6
			r0:32 |= t0:32
			t0:32 = x:32
			t0:32 &= 4
			t0:32 <<= 7
			r0:32 |= t0:32
			t0:32 = y:32
			t0:32 &= 8
			t0:32 <<= 7
			r0:32 |= t0:32
			t0:32 = x:32
			t0:32 &= 8
			t0:32 <<= 8
			r0:32 |= t0:32
		elseif t1:32 == 2 then
			// [0:0, 1:X0, 2:X1, 3:X2, 4:Y0, 5:Y1, 6:Y2, 7:X3, 8:Y3, 9:X4, 10:Y4, 11:X5]
			t0:32 = x:32
			t0:32 &= 7
			t0:32 <<= 1
			r0:32 |= t0:32
			t0:32 = y:32
			t0:32 &= 7
			t0:32 <<= 4
			r0:32 |= t0:32
			t0:32 = x:32
			t0:32 &= 8
			t0:32 <<= 4
			r0:32 |= t0:32
			t0:32 = y:32
			t0:32 &= 8
			t0:32 <<= 5
			r0:32 |= t0:32
			t0:32 = x:32
			t0:32 &= 16
			t0:32 <<= 5
			r0:32 |= t0:32
			t0:32 = y:32
			t0:32 &= 16
			t0:32 <<= 6
			r0:32 |= t0:32
			t0:32 = x:32
			t0:32 &= 32
			t0:32 <<= 6
			r0:32 |= t0:32
		else
			// bpe == 1: [0:X0, 1:X1, 2:X2, 3:X3, 4:Y0, 5:Y1, 6:Y2, 7:Y3, 8:Y4, 9:X4, 10:Y5, 11:X5]
			t0:32 = x:32
			t0:32 &= 15
			r0:32 |= t0:32
			t0:32 = y:32
			t0:32 &= 15
			t0:32 <<= 4
			r0:32 |= t0:32
			t0:32 = y:32
			t0:32 &= 16
			t0:32 <<= 4
			r0:32 |= t0:32
			t0:32 = x:32
			t0:32 &= 16
			t0:32 <<= 5
			r0:32 |= t0:32
			t0:32 = y:32
			t0:32 &= 32
			t0:32 <<= 5
			r0:32 |= t0:32
			t0:32 = x:32
			t0:32 &= 32
			t0:32 <<= 6
			r0:32 |= t0:32
		end
		ret
	end

// GFX10.3 SW_4KB_S total bytes (exact ShiftCeil NPOT + 4KiB mip tail block)
total_bytes:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(el_w0: u32, el_h0: u32, mips: u32, bw: u32, bh: u32, first_tail: u32, cw: u32, ch: u32), align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
			sv0:32 = a0:32 // fmt
			sv1:32 = a1:32 // w
			sv2:32 = a2:32 // h
			mem32[stack + frame.mips] = a3:32
			if sv1:32 == 0 then
				r0 = 0
				goto .done
			end
			if sv2:32 == 0 then
				r0 = 0
				goto .done
			end
			a0:32 = sv0:32
			invoke res.format_info
			if r0 == 0 then
				r0 = 0
				goto .done
			end
			sv3:32 = mem8[r0 + bt.FormatInfo.bytes_per_block]
			r0:32 = mem8[r0 + bt.FormatInfo.block_width]
			r0:32 -= 1
			if r0:32 ~= 0 then
				sv1:32 += 3
				sv1:32 >>= 2
				sv2:32 += 3
				sv2:32 >>= 2
			end
			mem32[stack + frame.el_w0] = sv1:32
			mem32[stack + frame.el_h0] = sv2:32

			// (blk_w, blk_h) for SW_4KB_S
			if sv3:32 == 1 then
				t0:32 = 64
				t1:32 = 64
			elseif sv3:32 == 2 then
				t0:32 = 64
				t1:32 = 32
			elseif sv3:32 == 4 then
				t0:32 = 32
				t1:32 = 32
			elseif sv3:32 == 8 then
				t0:32 = 32
				t1:32 = 16
			else
				t0:32 = 16
				t1:32 = 16
			end
			mem32[stack + frame.bw] = t0:32
			mem32[stack + frame.bh] = t1:32

			// Find firstMipInTail using iterative ShiftCeil: cw = (cw + 1) >> 1
			sv0:32 = mem32[stack + frame.mips]
			mem32[stack + frame.first_tail] = sv0:32
			sv1:32 = mem32[stack + frame.el_w0]
			sv2:32 = mem32[stack + frame.el_h0]
			sv3:32 = 0
			while sv3:32 <u sv0:32 do
				t0:32 = sv0:32
				t0:32 -= sv3:32
				if t0:32 <=u 8 then
					t1:32 = mem32[stack + frame.bw]
					t1:32 >>= 1
					if sv1:32 <=u t1:32 then
						t1:32 = mem32[stack + frame.bh]
						if sv2:32 <=u t1:32 then
							mem32[stack + frame.first_tail] = sv3:32
							goto .found_tail
						end
					end
				end
				sv1:32 += 1
				sv1:32 >>= 1
				sv2:32 += 1
				sv2:32 >>= 1
				sv3:32 += 1
			end
			.found_tail:
			// Total = (first_tail < mips ? 4096 : 0) + sum_{i=0..first_tail-1} blks_x * blks_y * 4096
			sv4 = 0
			sv1:32 = mem32[stack + frame.first_tail]
			if sv1:32 <u sv0:32 then
				sv4 = 4096
			end
			t0:32 = mem32[stack + frame.el_w0]
			mem32[stack + frame.cw] = t0:32
			t0:32 = mem32[stack + frame.el_h0]
			mem32[stack + frame.ch] = t0:32
			sv3:32 = 0
			while sv3:32 <u sv1:32 do
				t0:32 = mem32[stack + frame.cw]
				t1:32 = mem32[stack + frame.bw]
				t0:32 += t1:32
				t0:32 -= 1
				if t1:32 == 64 then
					t0:32 >>= 6
				elseif t1:32 == 32 then
					t0:32 >>= 5
				else
					t0:32 >>= 4
				end
				sv2 := t0 // blks_x

				t0:32 = mem32[stack + frame.ch]
				t1:32 = mem32[stack + frame.bh]
				t0:32 += t1:32
				t0:32 -= 1
				if t1:32 == 64 then
					t0:32 >>= 6
				elseif t1:32 == 32 then
					t0:32 >>= 5
				else
					t0:32 >>= 4
				end
				sv2 *= t0
				sv2 <<= 12
				sv4 += sv2

				t0:32 = mem32[stack + frame.cw]
				t0:32 += 1
				t0:32 >>= 1
				mem32[stack + frame.cw] = t0:32
				t0:32 = mem32[stack + frame.ch]
				t0:32 += 1
				t0:32 >>= 1
				mem32[stack + frame.ch] = t0:32
				sv3:32 += 1
			end
			r0 := sv4
			.done:
		end
		ret
	end

// GFX10.3 SW_4KB_S single-mip layout query (a0=tex*, a1=mip, a2=out_MipLayout*, a3=out_aux_u64_or_0)
// out_aux packs: lo32 = (in_tail ? 1 : 0) | (pitch_blks << 1), hi32 = (bw << 16) | bh
mip_info:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tex_p: u64, out_p: u64, aux_p: u64, mip: u32, mips: u32, el_w0: u32, el_h0: u32, bw: u32, bh: u32, first_tail: u32, bpe: u32, is_b4: u32, cw: u32, ch: u32, mip_pblks: u32, mip_sz: u64), align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
			mem64[stack + frame.tex_p] = a0
			mem32[stack + frame.mip] = a1:32
			mem64[stack + frame.out_p] = a2
			mem64[stack + frame.aux_p] = a3
			sv0:32 = mem32[a0 + bt.Texture.mip_levels]
			if sv0:32 == 0 then
				sv0:32 = 1
			end
			mem32[stack + frame.mips] = sv0:32
			if a1:32 >=u sv0:32 then
				r0 = bt.Status.INVALID
				goto .done
			end
			sv1:32 = mem32[a0 + bt.Texture.format]
			a0:32 = sv1:32
			invoke res.format_info
			if r0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			t0:32 = mem8[r0 + bt.FormatInfo.bytes_per_block]
			mem32[stack + frame.bpe] = t0:32
			r0:32 = mem8[r0 + bt.FormatInfo.block_width]
			r0:32 -= 1
			mem32[stack + frame.is_b4] = r0:32

			sv2 = mem64[stack + frame.tex_p]
			sv3:32 = mem32[sv2 + bt.Texture.width]
			sv4:32 = mem32[sv2 + bt.Texture.height]
			if r0:32 ~= 0 then
				sv3:32 += 3
				sv3:32 >>= 2
				sv4:32 += 3
				sv4:32 >>= 2
			end
			mem32[stack + frame.el_w0] = sv3:32
			mem32[stack + frame.el_h0] = sv4:32

			t0:32 = mem32[stack + frame.bpe]
			if t0:32 == 1 then
				t0:32 = 64
				t1:32 = 64
			elseif t0:32 == 2 then
				t0:32 = 64
				t1:32 = 32
			elseif t0:32 == 4 then
				t0:32 = 32
				t1:32 = 32
			elseif t0:32 == 8 then
				t0:32 = 32
				t1:32 = 16
			else
				t0:32 = 16
				t1:32 = 16
			end
			mem32[stack + frame.bw] = t0:32
			mem32[stack + frame.bh] = t1:32

			// Find firstMipInTail via iterative ShiftCeil
			sv0:32 = mem32[stack + frame.mips]
			mem32[stack + frame.first_tail] = sv0:32
			sv1:32 = mem32[stack + frame.el_w0]
			sv2:32 = mem32[stack + frame.el_h0]
			sv3:32 = 0
			while sv3:32 <u sv0:32 do
				t0:32 = sv0:32
				t0:32 -= sv3:32
				if t0:32 <=u 8 then
					t1:32 = mem32[stack + frame.bw]
					t1:32 >>= 1
					if sv1:32 <=u t1:32 then
						t1:32 = mem32[stack + frame.bh]
						if sv2:32 <=u t1:32 then
							mem32[stack + frame.first_tail] = sv3:32
							goto .got_ft
						end
					end
				end
				sv1:32 += 1
				sv1:32 >>= 1
				sv2:32 += 1
				sv2:32 >>= 1
				sv3:32 += 1
			end
			.got_ft:
			// Compute actual mip width/height (texels) iteratively
			sv1:32 = mem32[stack + frame.mip]
			sv2 = mem64[stack + frame.tex_p]
			t0:32 = mem32[sv2 + bt.Texture.width]
			t1:32 = mem32[sv2 + bt.Texture.height]
			sv3:32 = 0
			while sv3:32 <u sv1:32 do
				if t0:32 >u 1 then
					t0:32 >>= 1
				end
				if t1:32 >u 1 then
					t1:32 >>= 1
				end
				sv3:32 += 1
			end
			sv3 = mem64[stack + frame.out_p]
			mem32[sv3 + bt.MipLayout.width] = t0:32
			mem32[sv3 + bt.MipLayout.height] = t1:32
			// Natural tight pitch for caller linear source rows
			t1:32 = mem32[stack + frame.is_b4]
			if t1:32 ~= 0 then
				t0:32 += 3
				t0:32 >>= 2
			end
			t1:32 = mem32[stack + frame.bpe]
			t0:32 *= t1:32
			mem32[sv3 + bt.MipLayout.pitch] = t0:32
			t0:32 = bt.MIP_LAYOUT_AMD_SW4KB_S
			mem32[sv3 + bt.MipLayout.flags] = t0:32

			// Offset & size: tail vs non-tail
			sv2:32 = mem32[stack + frame.first_tail]
			if sv1:32 >=u sv2:32 then
				// Tail mip: m = 7 - (mip - first_tail); m=7 -> 0x800 (2048B), m=6 -> 0x600 (512B), m<=5 -> m<<8 (256B)
				t0:32 = sv1:32
				t0:32 -= sv2:32
				t1:32 = 7
				t1:32 -= t0:32 // m in 0..7
				if t1:32 >u 6 then
					t0 = 2048
					mem64[sv3 + bt.MipLayout.byte_off] = t0
					mem64[sv3 + bt.MipLayout.size_bytes] = t0
				else
					t0 := t1
					t0 <<= 8
					mem64[sv3 + bt.MipLayout.byte_off] = t0
					if t1:32 == 6 then
						t0 = 512
					else
						t0 = 256
					end
					mem64[sv3 + bt.MipLayout.size_bytes] = t0
				end
				sv4 = mem64[stack + frame.aux_p]
				if sv4 ~= 0 then
					t0:32 = mem32[stack + frame.bw]
					t0 <<= 16
					t1:32 = mem32[stack + frame.bh]
					t0 |= t1
					t0 <<= 32
					t0 |= 1 // in_tail = 1
					mem64[sv4] = t0
				end
			else
				// Non-tail mip: walk j=0..first_tail-1 with ShiftCeil; accumulate sizes for j > mip, save j == mip
				sv4 = 0
				if sv2:32 <u sv0:32 then
					sv4 = 4096
				end
				t0:32 = mem32[stack + frame.el_w0]
				mem32[stack + frame.cw] = t0:32
				t0:32 = mem32[stack + frame.el_h0]
				mem32[stack + frame.ch] = t0:32
				sv3:32 = 0
				while sv3:32 <u sv2:32 do
					t0:32 = mem32[stack + frame.cw]
					t1:32 = mem32[stack + frame.bw]
					t0:32 += t1:32
					t0:32 -= 1
					if t1:32 == 64 then
						t0:32 >>= 6
					elseif t1:32 == 32 then
						t0:32 >>= 5
					else
						t0:32 >>= 4
					end
					sv0 := t0 // blks_x

					t0:32 = mem32[stack + frame.ch]
					t1:32 = mem32[stack + frame.bh]
					t0:32 += t1:32
					t0:32 -= 1
					if t1:32 == 64 then
						t0:32 >>= 6
					elseif t1:32 == 32 then
						t0:32 >>= 5
					else
						t0:32 >>= 4
					end
					t0 *= sv0
					t0 <<= 12 // blks_x * blks_y * 4096
					if sv3:32 == sv1:32 then
						mem32[stack + frame.mip_pblks] = sv0:32
						mem64[stack + frame.mip_sz] = t0
					elseif sv3:32 >u sv1:32 then
						sv4 += t0
					end

					t0:32 = mem32[stack + frame.cw]
					t0:32 += 1
					t0:32 >>= 1
					mem32[stack + frame.cw] = t0:32
					t0:32 = mem32[stack + frame.ch]
					t0:32 += 1
					t0:32 >>= 1
					mem32[stack + frame.ch] = t0:32
					sv3:32 += 1
				end
				sv3 = mem64[stack + frame.out_p]
				mem64[sv3 + bt.MipLayout.byte_off] = sv4
				t0 = mem64[stack + frame.mip_sz]
				mem64[sv3 + bt.MipLayout.size_bytes] = t0
				sv4 = mem64[stack + frame.aux_p]
				if sv4 ~= 0 then
					t0:32 = mem32[stack + frame.bw]
					t0 <<= 16
					t1:32 = mem32[stack + frame.bh]
					t0 |= t1
					t0 <<= 32
					t1:32 = mem32[stack + frame.mip_pblks]
					t1 <<= 1 // bit0=0 (not tail), bits[31:1]=pitch_blks
					t0 |= t1
					mem64[sv4] = t0
				end
			end
			r0 = bt.Status.OK
			.done:
		end
		ret
	end

end
