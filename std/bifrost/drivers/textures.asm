module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "std/bifrost/resources.asm" as res
import "std/bifrost/drivers/silicon.asm" as hw
import "std/bifrost/drivers/profiles.asm" as prof
import "amd_layout.asm" as tiled

// hydro: function tex_mip_layout(dev: *const bt.Device, tex: *const bt.Texture, mip: u32, out: *bt.MipLayout): i32
contract tex_mip_layout
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 768
	stack_net 0
end

// hydro: function upload_tex_mip(dev: *const bt.Device, tex: *const bt.Texture, desc: *const bt.TexMipUpload): i32
contract upload_tex_mip
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 1408
	stack_net 0
end

// hydro: function cpu_format(fmt: u32): i32
contract cpu_format
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// Driver sets sharing a color attachment encoding. Custom drivers are not inferred.
_amd = 1 << bt.BackendKind.AMD
_intel = 1 << bt.BackendKind.INTEL
_nvidia = 1 << bt.BackendKind.NVIDIA
_adreno = 1 << bt.BackendKind.ADRENO
_metal = 1 << bt.BackendKind.METAL
_cpu = 1 << bt.BackendKind.CPU
_hdr = _amd | _nvidia | _metal | _cpu
_pick = _hdr | _adreno
_targets = _pick | _intel
assert bt.BackendKind.CUSTOM <= 64

// hydro: function format_usage(caps: *const bt.Caps, fmt: u32): u32
contract format_usage
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function binding_stride(dev: *const bt.Device): u64
contract binding_stride
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 512
	stack_net 0
end

contract cb_encode_tex_desc
	callback
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 256
	stack_net 0
end

// hydro: function write_tex_table(dev: *const bt.Device, dst_buf: *const bt.Buffer, bindings: *const bt.TexBinding, count: u32): i32
contract write_tex_table
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 1536
	stack_net 0
end

contract cb_check_handle
	callback
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_net 0
end

// hydro: function check_owner_handle(dev: *const bt.Device, handle: u64, expect_kind: u32): i32
contract check_owner_handle
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function finalize_table_slot(dev: *const bt.Device, slot_buf: *const bt.Buffer, remaining: u32): i32
contract finalize_table_slot
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

region text, align=16

	emit_once tiled.text
	emit_once prof.text

// Portable single-mip layout query across ALL Bifrost backends (zero caps!)
tex_mip_layout:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dev_p: u64, tex_p: u64, out_p: u64, mip: u32, mips: u32, bpp: u32, is_b4: u32, aln: u32, lay_fl: u32, sprof: hw.SiliconProfile), align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a1 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a3 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			mem64[stack + frame.dev_p] = a0
			mem64[stack + frame.tex_p] = a1
			mem32[stack + frame.mip] = a2:32
			mem64[stack + frame.out_p] = a3
			sv0:32 = mem32[a1 + bt.Texture.mip_levels]
			if sv0:32 == 0 then
				sv0:32 = 1
			end
			mem32[stack + frame.mips] = sv0:32
			if a2:32 >=u sv0:32 then
				r0 = bt.Status.INVALID
				goto .done
			end
			// Query SiliconProfile for tiling policy, pitch alignment, and linear mip layout.
			addr_stack @a1, frame.sprof
			invoke prof.fill_profile_device
			if r0 ~= 0 then
				goto .done
			end
			addr_stack @t0, frame.sprof
			t1:32 = mem32[t0 + hw.SiliconProfile.profile_flags]
			t1:32 &= hw.PROF_FLG_TILED_MULTI_MIP
			if t1:32 ~= 0 then
				if sv0:32 >u 1 then
					a0 = mem64[stack + frame.tex_p]
					a1:32 = mem32[stack + frame.mip]
					a2 = mem64[stack + frame.out_p]
					a3 = 0
					invoke tiled.mip_info
					goto .done
				end
			end
			t1:32 = mem32[t0 + hw.SiliconProfile.pitch_align]
			if t1:32 == 0 then
				t1:32 = 16
			end
			mem32[stack + frame.aln] = t1:32
			t1:32 = mem32[t0 + hw.SiliconProfile.mip_layout]
			mem32[stack + frame.lay_fl] = t1:32
			a1 = mem64[stack + frame.tex_p]

			sv1:32 = mem32[a1 + bt.Texture.format]
			a0:32 = sv1:32
			invoke res.format_info
			if r0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			t0:32 = mem8[r0 + bt.FormatInfo.bytes_per_block]
			mem32[stack + frame.bpp] = t0:32
			r0:32 = mem8[r0 + bt.FormatInfo.block_width]
			r0:32 -= 1
			mem32[stack + frame.is_b4] = r0:32

			// Hoist loop state into registers (zero stack traffic in loop):
			//   a0 = cw | (ch<<32), a1 = bpp | (is_b4<<32),
			//   a2 = out_p, a3 = aln | (lay_fl<<32),
			//   sv2 = tex_p, sv3 = mip, sv4 = byte_off, sv0 = index
			sv2 = mem64[stack + frame.tex_p]
			t0:32 = mem32[sv2 + bt.Texture.width]
			t1:32 = mem32[sv2 + bt.Texture.height]
			t1 <<= 32
			t0 |= t1
			a0 = t0
			t0:32 = mem32[stack + frame.bpp]
			t1:32 = mem32[stack + frame.is_b4]
			t1 <<= 32
			t0 |= t1
			a1 = t0
			t0:32 = mem32[stack + frame.aln]
			t1:32 = mem32[stack + frame.lay_fl]
			t1 <<= 32
			t0 |= t1
			a3 = t0
			a2 = mem64[stack + frame.out_p]
			sv3:32 = mem32[stack + frame.mip]
			sv4 = 0 // running byte_off
			sv0:32 = 0
			while sv0:32 <=u sv3:32 do
				t0:32 = a0:32
				t1 = a0
				t1 >>= 32
				if sv0:32 == sv3:32 then
					mem32[a2 + bt.MipLayout.width] = t0:32
					mem32[a2 + bt.MipLayout.height] = t1:32
				end
				sv1 = a1
				sv1 >>= 32
				if sv1:32 ~= 0 then
					t0 += 3
					t0 >>= 2
					t1 += 3
					t1 >>= 2
				end
				sv1:32 = a1:32
				t0 *= sv1
				if sv0:32 == 0 then
					sv1:32 = mem32[sv2 + bt.Texture.pitch]
					if sv1:32 ~= 0 then
						t0 := sv1
					else
						sv1:32 = a3:32
						sv1 -= 1
						t0 += sv1
						sv1 += 1
						sv1 = -sv1
						t0 &= sv1
					end
				else
					sv1:32 = a3:32
					sv1 -= 1
					t0 += sv1
					sv1 += 1
					sv1 = -sv1
					t0 &= sv1
				end
				sv1 = t0
				sv1 *= t1 // mip bytes
				if sv0:32 == sv3:32 then
					mem64[a2 + bt.MipLayout.byte_off] = sv4
					mem64[a2 + bt.MipLayout.size_bytes] = sv1
					mem32[a2 + bt.MipLayout.pitch] = t0:32
					t1 = a3
					t1 >>= 32
					mem32[a2 + bt.MipLayout.flags] = t1:32
				else
					sv4 += sv1
				end
				t0:32 = a0:32
				if t0:32 >u 1 then
					t0:32 >>= 1
				end
				t1 = a0
				t1 >>= 32
				if t1:32 >u 1 then
					t1:32 >>= 1
				end
				t1 <<= 32
				t0 |= t1
				a0 = t0
				sv0:32 += 1
			end
			r0 = bt.Status.OK
			.done:
		end
		ret
	end

// Portable 3-arg multi-mip upload across ALL backends (swizzles SW_4KB_S on AMD multi-mip, linear copy on others!)
upload_tex_mip:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lay: bt.MipLayout, aux: u64, dev_p: u64, tex_p: u64, dst_base: u64, src_ptr: u64, src_pitch: u32, mip: u32, bpe: u32, is_b4: u32, el_w: u32, el_h: u32, bw: u32, bh: u32, in_tail: u32, pitch_blks: u32, sprof: hw.SiliconProfile), align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a1 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a2 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			mem64[stack + frame.dev_p] = a0
			mem64[stack + frame.tex_p] = a1
			t0 = mem64[a2 + bt.TexMipUpload.src_ptr]
			if t0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			mem64[stack + frame.src_ptr] = t0
			t0:32 = mem32[a2 + bt.TexMipUpload.src_pitch]
			mem32[stack + frame.src_pitch] = t0:32
			t0:32 = mem32[a2 + bt.TexMipUpload.mip_level]
			mem32[stack + frame.mip] = t0:32
			t0 = mem64[a2 + bt.TexMipUpload.dst_override]
			if t0 == 0 then
				t0 = mem64[a1 + bt.Texture.cpu_va]
			end
			if t0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			mem64[stack + frame.dst_base] = t0

			sv0:32 = mem32[a1 + bt.Texture.format]
			a0:32 = sv0:32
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

			// Dispatch native tiled multi-mip swizzle vs linear row copy via SiliconProfile
			sv0 = mem64[stack + frame.dev_p]
			sv1 = mem64[stack + frame.tex_p]
			a0 := sv0
			addr_stack @a1, frame.sprof
			invoke prof.fill_profile_device
			if r0 ~= 0 then
				goto .done
			end
			addr_stack @t0, frame.sprof
			t0:32 = mem32[t0 + hw.SiliconProfile.profile_flags]
			t0:32 &= hw.PROF_FLG_TILED_MULTI_MIP
			t1:32 = mem32[sv1 + bt.Texture.mip_levels]
			if t0:32 ~= 0 then
				if t1:32 >u 1 then
					a0 := sv1
					a1:32 = mem32[stack + frame.mip]
					addr_stack @a2, frame.lay
					addr_stack @a3, frame.aux
					invoke tiled.mip_info
					if r0 ~= 0 then
						goto .done
					end
					// Unpack aux: lo32 = in_tail | (pitch_blks << 1), hi32 = (bw << 16) | bh
					t0 = mem64[stack + frame.aux]
					t1:32 = t0:32
					t1:32 &= 1
					mem32[stack + frame.in_tail] = t1:32
					t1:32 = t0:32
					t1:32 >>= 1
					mem32[stack + frame.pitch_blks] = t1:32
					t0 >>= 32
					t1:32 = t0:32
					t1:32 &= 0xffff
					mem32[stack + frame.bh] = t1:32
					t0:32 >>= 16
					mem32[stack + frame.bw] = t0:32

					// Element dims (blocks for BCn, texels for uncompressed)
					t0:32 = mem32[stack + frame.lay + bt.MipLayout.width]
					t1:32 = mem32[stack + frame.lay + bt.MipLayout.height]
					sv2:32 = mem32[stack + frame.is_b4]
					if sv2:32 ~= 0 then
						t0:32 += 3
						t0:32 >>= 2
						t1:32 += 3
						t1:32 >>= 2
					end
					mem32[stack + frame.el_w] = t0:32
					mem32[stack + frame.el_h] = t1:32
					sv2:32 = mem32[stack + frame.src_pitch]
					if sv2:32 == 0 then
						sv2:32 = mem32[stack + frame.bpe]
						sv2:32 *= t0:32
						mem32[stack + frame.src_pitch] = sv2:32
					end

					// Swizzle every element (x, y) into dst_base + mip_off + blk_off + inblock(bpe, bx, by)
					sv4 = mem64[stack + frame.dst_base]
					t0 = mem64[stack + frame.lay + bt.MipLayout.byte_off]
					sv4 += t0 // mip base in tiled allocation
					sv1:32 = 0 // y = 0..el_h-1
					.sw_y:
					t0:32 = mem32[stack + frame.el_h]
					if sv1:32 >=u t0:32 then
						r0 = bt.Status.OK
						goto .done
					end
					sv0:32 = 0 // x = 0..el_w-1
					.sw_x:
					t0:32 = mem32[stack + frame.el_w]
					if sv0:32 >=u t0:32 then
						sv1:32 += 1
						goto .sw_y
					end
					// Compute block offset (0 if in_tail, else ((y/bh)*pitch_blks + (x/bw)) * 4096)
					sv2 = 0
					t0:32 = mem32[stack + frame.in_tail]
					if t0:32 == 0 then
						t0:32 = mem32[stack + frame.bh]
						t1:32 = sv1:32
						// power-of-two divide y / bh
						if t0:32 == 64 then
							t1:32 >>= 6
						elseif t0:32 == 32 then
							t1:32 >>= 5
						else
							t1:32 >>= 4
						end
						sv2 := t1
						t0:32 = mem32[stack + frame.pitch_blks]
						sv2 *= t0
						t0:32 = mem32[stack + frame.bw]
						t1:32 = sv0:32
						if t0:32 == 64 then
							t1:32 >>= 6
						elseif t0:32 == 32 then
							t1:32 >>= 5
						else
							t1:32 >>= 4
						end
						sv2 += t1
						sv2 <<= 12
					end
					// inblock(bpe, x & (bw-1), y & (bh-1))
					a0:32 = mem32[stack + frame.bpe]
					t0:32 = mem32[stack + frame.bw]
					t0:32 -= 1
					a1:32 = sv0:32
					a1:32 &= t0:32
					t1:32 = mem32[stack + frame.bh]
					t1:32 -= 1
					a2:32 = sv1:32
					a2:32 &= t1:32
					invoke tiled.swizzle_offset
					sv2 += r0
					sv2 += sv4 // final dst element ptr

					// src element ptr = src_ptr + y * src_pitch + x * bpe
					t0:32 = mem32[stack + frame.src_pitch]
					sv3 := sv1
					sv3 *= t0
					t1:32 = mem32[stack + frame.bpe]
					t0 := sv0
					t0 *= t1
					sv3 += t0
					t0 = mem64[stack + frame.src_ptr]
					sv3 += t0

					// Copy bpe bytes (1, 2, 4, 8, or 16)
					if t1:32 == 4 then
						t0:32 = mem32[sv3]
						mem32[sv2] = t0:32
					elseif t1:32 == 8 then
						t0 = mem64[sv3]
						mem64[sv2] = t0
					elseif t1:32 == 16 then
						t0 = mem64[sv3]
						mem64[sv2] = t0
						t0 = mem64[sv3 + 8]
						mem64[sv2 + 8] = t0
					elseif t1:32 == 2 then
						t0:32 = mem16[sv3]
						mem16[sv2] = t0:32
					else
						t0:32 = mem8[sv3]
						mem8[sv2] = t0:32
					end
					sv0:32 += 1
					goto .sw_x
				end
			end

			// Linear upload path (CPU, Adreno, Metal staging, SIM, AMD single-mip)
			a0 := sv0
			a1 := sv1
			a2:32 = mem32[stack + frame.mip]
			addr_stack @a3, frame.lay
			invoke tex_mip_layout
			if r0 ~= 0 then
				goto .done
			end
			t0:32 = mem32[stack + frame.lay + bt.MipLayout.width]
			t1:32 = mem32[stack + frame.lay + bt.MipLayout.height]
			sv2:32 = mem32[stack + frame.is_b4]
			if sv2:32 ~= 0 then
				t0:32 += 3
				t0:32 >>= 2
				t1:32 += 3
				t1:32 >>= 2
			end
			sv2:32 = mem32[stack + frame.bpe]
			t0:32 *= sv2:32 // copy row bytes
			mem32[stack + frame.el_w] = t0:32
			mem32[stack + frame.el_h] = t1:32
			sv3:32 = mem32[stack + frame.src_pitch]
			if sv3:32 == 0 then
				sv3:32 = t0:32
				mem32[stack + frame.src_pitch] = sv3:32
			end

			sv4 = mem64[stack + frame.dst_base]
			t0 = mem64[stack + frame.lay + bt.MipLayout.byte_off]
			sv4 += t0 // dst row ptr
			sv3 = mem64[stack + frame.src_ptr] // src row ptr
			sv0:32 = 0 // row = 0..el_h-1
			sv1:32 = mem32[stack + frame.el_h]
			while sv0:32 <u sv1:32 do
				a0 := sv4
				a1 := sv3
				a2:32 = mem32[stack + frame.el_w]
				invoke res._copy
				t0:32 = mem32[stack + frame.lay + bt.MipLayout.pitch]
				sv4 += t0
				t1:32 = mem32[stack + frame.src_pitch]
				sv3 += t1
				sv0:32 += 1
			end
			r0 = bt.Status.OK
			.done:
		end
		ret
	end

// Both direct bindings and descriptor tables use the CpuTexDesc encoding.
cpu_format:
	do
		let fmt @ abi.arg0, key @ abi.t0, result @ abi.ret0
		key:32 = fmt:32
		result = bt.Status.UNSUPPORTED
		match key
			when bt.Format.RGBA8 then
				result = 0
			when bt.Format.RGBA16F then
				result = 1
			when bt.Format.RGBA32F then
				result = 2
			when bt.Format.BGRA8 then
				result = 3
			when bt.Format.R8 then
				result = 4
			when bt.Format.R32U then
				result = 5
			when bt.Format.R32F then
				result = 6
			when bt.Format.D32F then
				result = 6
			when bt.Format.D32F_S8 then
				result = 6
			when bt.Format.RGBA8_SRGB then
				result = 7
			when bt.Format.BC1 then
				result = 8
			when bt.Format.BC1_SRGB then
				result = 9
			when bt.Format.BC3 then
				result = 10
			when bt.Format.BC3_SRGB then
				result = 11
			when bt.Format.BC4 then
				result = 12
			when bt.Format.BC5 then
				result = 13
			when bt.Format.BC7 then
				result = 14
			when bt.Format.BC7_SRGB then
				result = 15
			when bt.Format.ASTC_4X4 then
				result = 16
			when bt.Format.ASTC_4X4_SRGB then
				result = 17
		end
		ret
	end

format_usage:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, caps @ abi.s0, fmt @ abi.s1, r0 @ abi.ret0
		let flags_in @ abi.t0, required @ abi.t1, kind @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			caps := a0
			fmt:32 = a1:32
			if caps == 0 then
				goto .unsupported
			end
			a0:32 = fmt:32
			invoke res.format_info
			if r0 == 0 then
				goto .unsupported
			end
			required:32 = mem32[r0 + bt.FormatInfo.sample_caps]
			required:32 |= bt.CapFlags.GFX
			flags_in:32 = mem32[caps + bt.Caps.flags]
			flags_in:32 &= required:32
			if flags_in:32 ~= required:32 then
				goto .unsupported
			end
			kind:32 = mem32[caps + bt.Caps.kind]
			caps := r0 // Preserve FormatInfo across cpu_format.
			if kind:32 == bt.BackendKind.CPU then
				a0:32 = fmt:32
				invoke cpu_format
				if r0 <s 0 then
					goto .unsupported
				end
			elseif kind:32 == bt.BackendKind.METAL then
				if fmt:32 == bt.Format.RG16F then
					goto .unsupported
				end
			end
			if fmt == bt.Format.D32F then
				r0 = bt.USAGE_SAMPLE | bt.USAGE_LINEAR | bt.USAGE_DEPTH
				goto .done
			elseif fmt == bt.Format.D32F_S8 then
				// Depth + 8-bit stencil attachment (point-sampled depth, no linear filtering)
				r0 = bt.USAGE_SAMPLE | bt.USAGE_DEPTH | bt.USAGE_STENCIL
				goto .done
			end
			r0 = bt.USAGE_SAMPLE
			if fmt:32 ~= bt.Format.R32U then
				r0 |= bt.USAGE_LINEAR
			end
			if kind:32 >=u bt.BackendKind.CUSTOM then
				goto .done
			end
			flags_in = 1
			flags_in <<= kind
			flags_in &= _targets
			if flags_in == 0 then
				goto .unsupported
			end
			movi @required, _cpu | _amd
			required &= flags_in
			if required ~= 0 then
				required:32 = mem8[caps + bt.FormatInfo.block_width]
				if required == 1 then
					required:32 = mem8[caps + bt.FormatInfo.bytes_per_block]
					if kind == bt.BackendKind.AMD then
						if required == 4 then
							r0 |= bt.USAGE_MIP_WRITE
						elseif required == 16 then
							r0 |= bt.USAGE_MIP_WRITE
						end
					end
					required &= 3
					if required == 0 then
						r0 |= bt.USAGE_STORAGE
					end
				end
			end
			if fmt == bt.Format.RGBA8 then
				required = _targets
			elseif fmt == bt.Format.BGRA8 then
				required = _targets
			elseif fmt == bt.Format.R32U then
				required = _pick
			elseif fmt == bt.Format.RGBA16F then
				required = _hdr
			elseif fmt == bt.Format.RGBA32F then
				required = _nvidia | _metal | _cpu
			elseif fmt == bt.Format.R32F then
				required = _amd | _metal | _cpu
			elseif fmt == bt.Format.R8 then
				required = _metal
			elseif fmt == bt.Format.RGBA8_SRGB then
				required = _metal
			elseif fmt == bt.Format.RGBA8_SNORM then
				required = _metal
			else
				goto .done
			end
			flags_in &= required
			if flags_in ~= 0 then
				r0 |= bt.USAGE_COLOR
			end
			goto .done
			.unsupported:
			r0 = 0
			.done:
		end
		ret
	end

binding_stride:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, result @ abi.ret0
		frame save abi.lr, locals(sprof: hw.SiliconProfile), align 16
			if a0 == 0 then
				result = 0
				goto .done
			end
			addr_stack @a1, frame.sprof
			invoke prof.fill_profile_device
			if result ~= 0 then
				result = 48
				goto .done
			end
			addr_stack @t0, frame.sprof
			result:32 = mem32[t0 + hw.SiliconProfile.tex_table_stride]
			if result:32 == 0 then
				result = 48
			end
			.done:
		end
		ret
	end

// write_tex_table(dev: arg0, dst_buf: arg1, bindings: arg2, count: arg3) -> Status.OK / -err
// Packs native hardware/CPU texture descriptors into dst_buf.cpu_va for the active backend.
write_tex_table:
	do
		let kind @ abi.s0, dst @ abi.s1, binds @ abi.s2, cnt @ abi.s3, idx @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(stride: u64, tex_p: u64, flt: u32, wrp: u32, mips: u32, last_mip: u32, first: u32, levels: u32, device: u64, dst_size: u64, sprof: hw.SiliconProfile, sops: hw.SiliconOps, layout_info: bt.MipLayout), align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a1 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a3:32 == 0 then
				r0 = bt.Status.OK
				goto .done
			end
			if a2 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			mem64[stack + frame.device] = a0
			kind:32 = mem32[a0 + bt.Device.kind]
			dst = mem64[a1 + bt.Buffer.cpu_va]
			if dst == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			t0 = mem64[a1 + bt.Buffer.size]
			mem64[stack + frame.dst_size] = t0
			binds := a2
			cnt:32 = a3:32
			addr_stack @a1, frame.sprof
			invoke prof.fill_profile_device
			if r0 ~= 0 then
				goto .done
			end
			addr_stack @t0, frame.sprof
			r0:32 = mem32[t0 + hw.SiliconProfile.tex_table_stride]
			if r0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			t1 = r0
			t1 &= 7
			if t1 ~= 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			mem64[stack + frame.stride] = r0
			t1:32 = cnt:32
			t1 *= r0
			t0 = mem64[stack + frame.dst_size]
			if t0 <u t1 then
				r0 = bt.Status.OVERFLOW
				goto .done
			end
			// Probe driver-provided SiliconOps.encode_tex_desc hook (pluggable / custom drivers)
			a0 = mem64[stack + frame.device]
			addr_stack @a1, frame.sops
			invoke prof.fill_silicon_ops
			if r0 ~= 0 then
				goto .done
			end
			addr_stack @t0, frame.sops
			t0 = mem64[t0 + hw.SiliconOps.encode_tex_desc]
			if t0 ~= 0 then
				idx = 0
				while idx <u cnt do
					movi @t0, bt.TexBinding.SIZE
					t0 *= idx
					t0 += binds
					a0 = mem64[t0 + bt.TexBinding.tex]
					if a0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					a1 = mem64[stack + frame.stride]
					a1 *= idx
					a1 += dst
					a2 = 0
					a3 = mem64[stack + frame.stride]
					while a2 <u a3 do
						t1 = 0
						mem64[a1 + a2] = t1
						a2 += 8
					end
					a0 := t0
					addr_stack @t1, frame.sops
					t1 = mem64[t1 + hw.SiliconOps.encode_tex_desc]
					invoke_ind @t1 // advise:contract cb_encode_tex_desc
					if r0 ~= 0 then
						goto .done
					end
					idx += 1
				end
				r0 = bt.Status.OK
				goto .done
			end

			idx = 0
			while idx <u cnt do
				// Load TexBinding[idx]
				movi @t0, bt.TexBinding.SIZE
				t0 *= idx
				t0 += binds
				a0 = mem64[t0 + bt.TexBinding.tex]
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				mem64[stack + frame.tex_p] = a0
				t1:32 = mem32[t0 + bt.TexBinding.filter]
				mem32[stack + frame.flt] = t1:32
				t1:32 = mem32[t0 + bt.TexBinding.wrap]
				mem32[stack + frame.wrp] = t1:32

				a2:32 = mem32[t0 + bt.TexBinding.first_mip]
				a3:32 = mem32[t0 + bt.TexBinding.mip_count]
				t0:32 = mem32[a0 + bt.Texture.mip_levels]
				if t0:32 == 0 then
					t0:32 = 1
				end
				if a2:32 >=u t0:32 then
					r0 = bt.Status.INVALID
					goto .done
				end
				mem32[stack + frame.mips] = t0:32
				t1:32 = t0:32
				t1:32 -= a2:32
				if a3:32 == 0 then
					a3:32 = t1:32
				end
				if a3:32 >u t1:32 then
					r0 = bt.Status.INVALID
					goto .done
				end
				mem32[stack + frame.first] = a2:32
				mem32[stack + frame.levels] = a3:32
				t0:32 -= 1
				mem32[stack + frame.last_mip] = t0:32
				if kind:32 == bt.BackendKind.AMD then
					if t0:32 >u 15 then
						r0 = bt.Status.UNSUPPORTED
						goto .done
					end
				elseif kind:32 == bt.BackendKind.CPU then
					if a2:32 ~= 0 then
						a1 := a0
						a0 = mem64[stack + frame.device]
						addr_stack @a3, frame.layout_info
						invoke tex_mip_layout
						if r0 ~= 0 then
							goto .done
						end
					end
				else
					t0:32 += 1
					if a3:32 ~= t0:32 then
						r0 = bt.Status.UNSUPPORTED
						goto .done
					end
				end

				// Compute slot pointer = dst + idx * stride
				a1 = mem64[stack + frame.stride]
				a1 *= idx
				a1 += dst
				// Zero slot
				a2 = 0
				a3 = mem64[stack + frame.stride]
				while a2 <u a3 do
					t0 = 0
					mem64[a1 + a2] = t0
					a2 += 8
				end

				a0 = mem64[stack + frame.tex_p]
				if kind:32 == bt.BackendKind.AMD then
					// GFX10.3 / GFX11 2D T# (32B) + S# (16B).
					t0:32 = mem32[a0 + bt.Texture.width]
					t1:32 = mem32[a0 + bt.Texture.height]
					movi @a3:32, 16384
					if t0:32 >u a3:32 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
					if t1:32 >u a3:32 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
					a2 = mem64[a0 + bt.Texture.gpu_va]
					if a2 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0:32 = mem32[a0 + bt.Texture.width]
					t1:32 = mem32[a0 + bt.Texture.height]
					if t0:32 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					if t1:32 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					// Map bt.Format -> (gfx10_fmt in a3:32, rsrc3 stored directly to [a1+12], bpp in t0:32)
					t0:32 = mem32[a0 + bt.Texture.format]
					movi @t1:32, 0x90000fac
					a3:32 = 56
					if t0:32 == bt.Format.BGRA8 then
						movi @t1:32, 0x90000f2e
						t0:32 = 4
					elseif t0:32 == bt.Format.R8 then
						a3:32 = 1
						movi @t1:32, 0x90000204
						t0:32 = 1
					elseif t0:32 == bt.Format.R32U then
						a3:32 = 20
						movi @t1:32, 0x90000204
						t0:32 = 4
					elseif t0:32 == bt.Format.R32F then
						a3:32 = 22
						movi @t1:32, 0x90000204
						t0:32 = 4
					elseif t0:32 == bt.Format.D32F then
						a3:32 = 22
						movi @t1:32, 0x90000204
						t0:32 = 4
					elseif t0:32 == bt.Format.RG16F then
						a3:32 = 29
						movi @t1:32, 0x9000022c
						t0:32 = 4
					elseif t0:32 == bt.Format.RGBA16F then
						a3:32 = 71
						t0:32 = 8
					elseif t0:32 == bt.Format.RGBA32F then
						a3:32 = 77
						t0:32 = 16
					elseif t0:32 == bt.Format.RGBA8_SRGB then
						a3:32 = 130
						t0:32 = 4
					elseif t0:32 == bt.Format.RGBA8_SNORM then
						a3:32 = 57
						t0:32 = 4
					elseif t0:32 == bt.Format.BC1 then
						a3:32 = 169
						t0:32 = 2
					elseif t0:32 == bt.Format.BC1_SRGB then
						a3:32 = 170
						t0:32 = 2
					elseif t0:32 == bt.Format.BC3 then
						a3:32 = 173
						t0:32 = 4
					elseif t0:32 == bt.Format.BC3_SRGB then
						a3:32 = 174
						t0:32 = 4
					elseif t0:32 == bt.Format.BC4 then
						a3:32 = 175
						movi @t1:32, 0x90000204
						t0:32 = 2
					elseif t0:32 == bt.Format.BC5 then
						a3:32 = 177
						movi @t1:32, 0x9000022c
						t0:32 = 4
					elseif t0:32 == bt.Format.BC6H_UF16 then
						a3:32 = 179
						movi @t1:32, 0x900003ac
						t0:32 = 4
					elseif t0:32 == bt.Format.BC7 then
						a3:32 = 181
						t0:32 = 4
					elseif t0:32 == bt.Format.BC7_SRGB then
						a3:32 = 182
						t0:32 = 4
					else
						t0:32 = 4
					end
					// rsrc[3]: base DST_SEL/TYPE + if mips > 1: LAST_LEVEL[19:16] | SW_4KB_S(5)[24:20]
					// rsrc[4]: 0 for tiled (mips > 1), else pitch_texels - 1
					// rsrc[5]: MAX_MIP[7:4] | PERF_MOD(4 << 20)
					mem32[a1 + 12] = t1:32
					t1:32 = mem32[stack + frame.mips]
					if t1:32 >u 1 then
						t0:32 = mem32[a1 + 12]
						// Keep MAX_MIP tied to the allocation, not the sampled range.
						a2:32 = mem32[stack + frame.first]
						t1:32 = mem32[stack + frame.levels]
						t1:32 -= 1
						t1:32 += a2:32
						a2:32 <<= 12
						t0:32 |= a2:32
						a2 = mem64[a0 + bt.Texture.gpu_va]
						t1:32 <<= 16
						t0:32 |= t1:32
						movi @t1:32, 5 << 20 // SW_4KB_S = 5
						t0:32 |= t1:32
						mem32[a1 + 12] = t0:32
						t0:32 = 0
						mem32[a1 + 16] = t0:32 // DEPTH = 0 for tiled 2D!
					else
						t1:32 = mem32[a0 + bt.Texture.pitch]
						if t1:32 ~= 0 then
							if t0:32 == 16 then
								t1:32 >>= 4
							elseif t0:32 == 8 then
								t1:32 >>= 3
							elseif t0:32 == 4 then
								t1:32 >>= 2
							elseif t0:32 == 2 then
								t1:32 >>= 1
							end
						else
							t1:32 = mem32[a0 + bt.Texture.width]
						end
						if t1:32 >u 0 then
							t1:32 -= 1
						end
						mem32[a1 + 16] = t1:32
					end
					// rsrc[0] = gpu_va >> 8
					t0 := a2
					t0 >>= 8
					mem32[a1 + 0] = t0:32
					// w - 1 in t1:32
					t1:32 = mem32[a0 + bt.Texture.width]
					t1:32 -= 1
					// rsrc[1] = ((va >> 40) & 0xff) | (gfx10_fmt << 20) | (((w - 1) & 3) << 30)
					t0 := a2
					t0 >>= 40
					t0:32 &= 0xff
					a3:32 <<= 20
					t0:32 |= a3:32
					a3:32 = t1:32
					a3:32 &= 3
					a3:32 <<= 30
					t0:32 |= a3:32
					mem32[a1 + 4] = t0:32
					// rsrc[2] = ((w - 1) >> 2) | ((h - 1) << 14) | 0x80000000
					t0:32 = t1:32
					t0:32 >>= 2
					a3:32 = mem32[a0 + bt.Texture.height]
					a3:32 -= 1
					a3:32 <<= 14
					t0:32 |= a3:32
					movi @a3:32, 0x80000000
					t0:32 |= a3:32
					mem32[a1 + 8] = t0:32
					// rsrc[5] = (last_mip << 4) | PERF_MOD(4 << 20)
					movi @t0:32, 4 << 20
					t1:32 = mem32[stack + frame.mips]
					if t1:32 >u 1 then
						t1:32 = mem32[stack + frame.last_mip]
						t1:32 <<= 4
						t0:32 |= t1:32
					end
					mem32[a1 + 20] = t0:32
					t0 = mem64[stack + frame.device]
					t0 = mem64[t0 + bt.Device.state]
					if t0 ~= 0 then
						t0:32 = mem32[t0 + bt.ResTable.isa_id]
						if t0:32 == bt.IsaId.AMD_RDNA3 then
							// GFX11 compacts FORMAT, moves MAX_MIP to word 1 and drops RESOURCE_LEVEL.
							t0:32 = mem32[a1 + 4]
							t1:32 = t0:32
							t1:32 >>= 20
							t1:32 &= 511
							match t1
								when 56, 57, 71, 77 then
									t1:32 -= 14
								when 130 then
									t1:32 = 66
								when 169, 170, 173, 174, 175, 177, 179, 181, 182 then
									t1:32 -= 60
							end
							t1:32 <<= 20
							movi @a3:32, 0xc00000ff
							t0:32 &= a3:32
							t0:32 |= t1:32
							t1:32 = mem32[stack + frame.last_mip]
							t1:32 <<= 16
							t0:32 |= t1:32
							mem32[a1 + 4] = t0:32
							t0:32 = mem32[a1 + 8]
							t0:32 &= 0x7fffffff
							mem32[a1 + 8] = t0:32
							movi @t0:32, 4 << 20
							mem32[a1 + 20] = t0:32
						end
					end
					// Extract extended filter bits: min(bit0), mip_f([3:2]), aniso([6:4]), mag_ovr(bit7), mag(bit8)
					a2:32 = mem32[stack + frame.flt]
					a3:32 = a2:32
					a3:32 >>= 4
					a3:32 &= 7 // aniso_ratio (0..4)
					if a3:32 >u 4 then
						a3:32 = 4
					end
					// samp[0]: CLAMP_X[2:0] | CLAMP_Y[5:3] | CLAMP_Z[8:6] | MAX_ANISO_RATIO[11:9] | DEPTH_COMPARE[14:12] | DISABLE_CUBE_WRAP(1<<28)
					// Extended wrap encoding (bit 31 set): u[3:0] | v[7:4] | w[11:8] | border[15:12] | compare[19:16]
					t1:32 = mem32[stack + frame.wrp]
					a0:32 = t1:32
					a0:32 >>= 31
					if a0:32 == 0 then
						t1:32 &= 1
						if t1:32 == bt.Wrap.CLAMP then
							movi @t0:32, (1 << 28) | 2 | (2 << 3) | (2 << 6)
						else
							movi @t0:32, 1 << 28
						end
						a0:32 = 0
						mem32[a1 + 44] = a0:32
					else
						movi @t0:32, 1 << 28
						// U axis -> SQ_TEX_CLAMP: 0=WRAP, 1=CLAMP_LAST(2), 2=MIRROR(1), 3=CLAMP_BORDER(6), 4=MIRROR_ONCE(3)
						a0:32 = t1:32
						a0:32 &= 15
						if a0:32 == 1 then
							a0:32 = 2
						elseif a0:32 == 2 then
							a0:32 = 1
						elseif a0:32 == 3 then
							a0:32 = 6
						elseif a0:32 == 4 then
							a0:32 = 3
						else
							a0:32 = 0
						end
						t0:32 |= a0:32
						// V axis
						a0:32 = t1:32
						a0:32 >>= 4
						a0:32 &= 15
						if a0:32 == 1 then
							a0:32 = 2
						elseif a0:32 == 2 then
							a0:32 = 1
						elseif a0:32 == 3 then
							a0:32 = 6
						elseif a0:32 == 4 then
							a0:32 = 3
						else
							a0:32 = 0
						end
						a0:32 <<= 3
						t0:32 |= a0:32
						// W axis
						a0:32 = t1:32
						a0:32 >>= 8
						a0:32 &= 15
						if a0:32 == 1 then
							a0:32 = 2
						elseif a0:32 == 2 then
							a0:32 = 1
						elseif a0:32 == 3 then
							a0:32 = 6
						elseif a0:32 == 4 then
							a0:32 = 3
						else
							a0:32 = 0
						end
						a0:32 <<= 6
						t0:32 |= a0:32
						// DEPTH_COMPARE_FUNC[14:12]
						a0:32 = t1:32
						a0:32 >>= 16
						a0:32 &= 7
						a0:32 <<= 12
						t0:32 |= a0:32
						// BORDER_COLOR_TYPE[31:30] in samp[3]
						a0:32 = t1:32
						a0:32 >>= 12
						a0:32 &= 3
						a0:32 <<= 30
						mem32[a1 + 44] = a0:32
					end
					if a3:32 >u 0 then
						t1:32 = a3:32
						t1:32 <<= 9
						t0:32 |= t1:32
						t1:32 = a3:32
						t1:32 >>= 1
						t1:32 <<= 16
						t0:32 |= t1:32
						t1:32 = a3:32
						t1:32 <<= 21
						t0:32 |= t1:32
					end
					mem32[a1 + 32] = t0:32
					// samp[1]: MIN_LOD=0 | MAX_LOD=(last_mip << 20) | PERF_MIP=((aniso+6)<<24)
					t0:32 = 0
					t1:32 = mem32[stack + frame.mips]
					if t1:32 >u 1 then
						t0:32 = mem32[stack + frame.levels]
						t0:32 -= 1
						t0:32 <<= 20
					end
					if a3:32 >u 0 then
						t1:32 = a3:32
						t1:32 += 6
						t1:32 <<= 24
						t0:32 |= t1:32
					end
					mem32[a1 + 36] = t0:32
					// samp[2]: XY_MAG_FILTER[21:20] | XY_MIN_FILTER[23:22] | MIP_FILTER[27:26]
					t0:32 = a2:32
					t0:32 &= 1 // min_f
					t1:32 = t0:32             // mag_f = min_f unless MAG_OVERRIDE(bit7)
					a0:32 = a2:32
					a0:32 &= 128
					if a0:32 ~= 0 then
						t1:32 = a2:32
						t1:32 >>= 8
						t1:32 &= 1
					end
					if a3:32 >u 0 then
						t0:32 |= 2 // ANISO_POINT / ANISO_BILINEAR
						t1:32 |= 2
					end
					t0:32 <<= 22
					t1:32 <<= 20
					t0:32 |= t1:32
					t1:32 = mem32[stack + frame.mips]
					if t1:32 >u 1 then
						t1:32 = a2:32
						t1:32 >>= 2
						t1:32 &= 3
						if t1:32 == 3 then
							t1:32 = 2
						end
						t1:32 <<= 26
						t0:32 |= t1:32
					end
					mem32[a1 + 40] = t0:32
				elseif kind:32 == bt.BackendKind.CPU then
					// CpuTexDesc (48B): data_ptr, w, h, stride, fmt, flags, mip_levels
					t0 = mem64[a0 + bt.Texture.cpu_va]
					if t0 == 0 then
						t0 = mem64[a0 + bt.Texture.gpu_va]
					end
					t1:32 = mem32[stack + frame.first]
					if t1:32 ~= 0 then
						t1 = mem64[stack + frame.layout_info + bt.MipLayout.byte_off]
						t0 += t1
						t1 = mem64[stack + frame.layout_info + bt.MipLayout.width]
						mem64[a1 + 8] = t1
						t1:32 = mem32[stack + frame.layout_info + bt.MipLayout.pitch]
					else
						t1 = mem64[a0 + bt.Texture.width]
						mem64[a1 + 8] = t1
						t1:32 = mem32[a0 + bt.Texture.pitch]
					end
					mem64[a1 + 0] = t0
					mem32[a1 + 16] = t1:32
					a0:32 = mem32[a0 + bt.Texture.format]
					invoke cpu_format
					if r0 <s 0 then
						goto .done
					end
					mem32[a1 + 20] = r0:32
					// flags: bit0=WRAP_CLAMP, bit1=MIN_NEAREST, bits[3:2]=MIP_FILTER, bits[6:4]=ANISO, bits[8:7]=MAG
					t0:32 = mem32[stack + frame.wrp]
					t0:32 &= 1
					t1:32 = mem32[stack + frame.flt]
					a2:32 = t1:32
					a2:32 &= 1
					if a2:32 == 0 then
						t0:32 |= 2
					end
					t1:32 &= 0x1fc // preserve MIP_FILTER[3:2] | ANISO[6:4] | MAG[8:7]
					t0:32 |= t1:32
					mem32[a1 + 24] = t0:32
					t0:32 = mem32[stack + frame.levels]
					mem32[a1 + 28] = t0:32
					// CpuTexDesc reserved tail: remaining descriptors from this slot, including it.
					t0 := cnt
					t0 -= idx
					mem64[a1 + 40] = t0
				elseif kind:32 == bt.BackendKind.ADRENO then
					// GfxTexDesc (32B): gpu_va, w, h, pitch, filter (full flags), wrap|(mips<<16), format
					t0 = mem64[a0 + bt.Texture.gpu_va]
					mem64[a1 + 0] = t0
					t0:32 = mem32[a0 + bt.Texture.width]
					mem32[a1 + 8] = t0:32
					t0:32 = mem32[a0 + bt.Texture.height]
					mem32[a1 + 12] = t0:32
					t0:32 = mem32[a0 + bt.Texture.pitch]
					mem32[a1 + 16] = t0:32
					t0:32 = mem32[stack + frame.flt]
					mem32[a1 + 20] = t0:32
					t0:32 = mem32[stack + frame.wrp]
					t0:32 &= 1
					t1:32 = mem32[stack + frame.mips]
					t1:32 <<= 16
					t0:32 |= t1:32
					mem32[a1 + 24] = t0:32
					t0:32 = mem32[a0 + bt.Texture.format]
					mem32[a1 + 28] = t0:32
				else
					// Portable 48B descriptor for Metal/Intel/NVIDIA/SIM/Custom:
					// +0 gpu_va, +8 cpu_va, +16 handle, +24 width, +28 height, +32 pitch, +36 format, +40 filter, +44 wrap|(mips<<16)
					t0 = mem64[a0 + bt.Texture.gpu_va]
					mem64[a1 + 0] = t0
					t0 = mem64[a0 + bt.Texture.cpu_va]
					mem64[a1 + 8] = t0
					t0 = mem64[a0 + bt.Texture.handle]
					mem64[a1 + 16] = t0
					t0:32 = mem32[a0 + bt.Texture.width]
					mem32[a1 + 24] = t0:32
					t0:32 = mem32[a0 + bt.Texture.height]
					mem32[a1 + 28] = t0:32
					t0:32 = mem32[a0 + bt.Texture.pitch]
					mem32[a1 + 32] = t0:32
					t0:32 = mem32[a0 + bt.Texture.format]
					mem32[a1 + 36] = t0:32
					t0:32 = mem32[stack + frame.flt]
					mem32[a1 + 40] = t0:32
					t0:32 = mem32[stack + frame.wrp]
					t0:32 &= 1
					t1:32 = mem32[stack + frame.mips]
					t1:32 <<= 16
					t0:32 |= t1:32
					mem32[a1 + 44] = t0:32
				end
				idx += 1
			end
			r0 = bt.Status.OK
			.done:
		end
		ret
	end

// Portable generational handle validation across CPU, AMD, SIM and ResTable-backed drivers.
check_owner_handle:
	do
		let dev @ abi.arg0, h @ abi.arg1, kind @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, align 16
			if dev == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			t0:32 = mem32[dev + bt.Device.lost]
			if t0:32 ~= 0 then
				r0 = bt.Status.LOST
				goto .done
			end
			t0:32 = mem32[dev + bt.Device.kind]
			if t0:32 == bt.BackendKind.CPU then
				t0 = mem64[dev + bt.Device.aux0]
				if t0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				invoke_ind @t0 // advise:contract cb_check_handle
				goto .done
			end
			t0 = mem64[dev + bt.Device.res_table]
			if t0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			t1 := h
			t1 >>= 32 // gen
			if t1:32 == 0 then
				r0 = bt.Status.STALE
				goto .done
			end
			h:32 = h:32 // id (zero-extended)
			r0:32 = mem32[t0 + bt.ResTable.bump]
			if h >=u r0 then
				r0 = bt.Status.STALE
				goto .done
			end
			r0 = mem64[t0 + bt.ResTable.slots]
			if r0 == 0 then
				r0 = bt.Status.STALE
				goto .done
			end
			movi @t0, bt.ResSlot.SIZE
			t0 *= h
			r0 += t0
			t0:32 = mem32[r0 + bt.ResSlot.gen]
			if t0:32 ~= t1:32 then
				r0 = bt.Status.STALE
				goto .done
			end
			t0:32 = mem32[r0 + bt.ResSlot.kind]
			if t0:32 == bt.ResKind.NONE then
				r0 = bt.Status.STALE
				goto .done
			end
			if kind:32 ~= 0 then
				if t0:32 ~= kind:32 then
					if kind:32 == bt.ResKind.BUFFER then
						if t0:32 == bt.ResKind.SLAB then
							r0 = bt.Status.OK
							goto .done
						end
					end
					r0 = bt.Status.INVALID
					goto .done
				end
			end
			r0 = bt.Status.OK
			.done:
		end
		ret
	end

// Update driver-private remaining-slot metadata after single-slot encoding.
finalize_table_slot:
	do
		let dev @ abi.arg0, slot_buf @ abi.arg1, rem @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		if dev == 0 then
			r0 = bt.Status.INVALID
			goto .done
		end
		if slot_buf == 0 then
			r0 = bt.Status.INVALID
			goto .done
		end
		t0:32 = mem32[dev + bt.Device.kind]
		if t0:32 == bt.BackendKind.CPU then
			t1 = mem64[slot_buf + bt.Buffer.cpu_va]
			if t1 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			rem:32 = rem:32
			mem64[t1 + 40] = rem
		end
		r0 = bt.Status.OK
		.done:
		ret
	end

end
