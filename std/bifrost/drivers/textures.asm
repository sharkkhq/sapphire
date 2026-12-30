module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "std/bifrost/resources.hydro" as res
import "amd_layout.asm" as tiled
import "std/gpu/amd/gfx.hydro" as agfx
import "std/gpu/cpu/abi.hydro" as cabi
import "std/gpu/shader_ir.hydro" as shir
import "cpu_tex_tables.asm" as tables

alias register_tex_table = tables.register

assert bt.Wrap.REPEAT == agfx.AMD_TEX_CLAMP_REPEAT
assert bt.Wrap.CLAMP == agfx.AMD_TEX_CLAMP_EDGE
assert bt.Wrap.MIRROR == agfx.AMD_TEX_CLAMP_MIRROR
assert bt.Wrap.BORDER == agfx.AMD_TEX_CLAMP_BORDER

// hydro: function tex_mip_layout(dev: *const bt.Device, tex: *const bt.Texture, mip: u32, out: *bt.MipLayout): i32
contract tex_mip_layout
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 320
	stack_net 0
end

// hydro: function upload_tex_mip(dev: *const bt.Device, tex: *const bt.Texture, desc: *const bt.TexMipUpload): i32
contract upload_tex_mip
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 512
	stack_net 0
end

contract validate_texture
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _validate_sampler
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract cpu_wrap_flags
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.t0, flags
	stack_max 0
	stack_net 0
end

contract cpu_format
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function texture_slot_capacity(dev: *const bt.Device): u32
contract texture_slot_capacity
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.t0, flags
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
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function write_tex_table(dev: *const bt.Device, dst_buf: *const bt.Buffer, bindings: *const bt.TexBinding, count: u32): i32
contract write_tex_table
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 448
	stack_net 0
end

// Extended BC formats followed by the two packed color formats.
_AMD_ONLY_COUNT = bt.EXTENDED_BC_COUNT + 2
assert bt.Format.RGB10A2 == bt.Format.BC6H_SF16 + 1
assert bt.Format.R11G11B10F == bt.Format.BC2 + _AMD_ONLY_COUNT - 1

region text, align=16
	emit_once tables.text

// GFX10 FORMAT, byte-pitch shift, DST_SEL. BC pitch is in texels (four per block).
align 4
_amd_formats:
	assert $ - _amd_formats == bt.Format.NONE * 4
	byte 0, 0
	word 0x0000
	assert $ - _amd_formats == bt.Format.RGBA8 * 4
	byte 56, 2
	word 0x0fac
	assert $ - _amd_formats == bt.Format.BGRA8 * 4
	byte 56, 2
	word 0x0f2e
	assert $ - _amd_formats == bt.Format.RGBA16F * 4
	byte 71, 3
	word 0x0fac
	assert $ - _amd_formats == bt.Format.RGBA32F * 4
	byte 77, 4
	word 0x0fac
	assert $ - _amd_formats == bt.Format.R32U * 4
	byte 20, 2
	word 0x0204
	assert $ - _amd_formats == bt.Format.D32F * 4
	byte 22, 2
	word 0x0204
	assert $ - _amd_formats == bt.Format.R8 * 4
	byte 1, 0
	word 0x0204
	assert $ - _amd_formats == bt.Format.R32F * 4
	byte 22, 2
	word 0x0204
	assert $ - _amd_formats == bt.Format.RG16F * 4
	byte 29, 2
	word 0x022c
	assert $ - _amd_formats == bt.Format.RGBA8_SRGB * 4
	byte 130, 2
	word 0x0fac
	assert $ - _amd_formats == bt.Format.RGBA8_SNORM * 4
	byte 57, 2
	word 0x0fac
	assert $ - _amd_formats == bt.Format.BC1 * 4
	byte 169, 1
	word 0x0fac
	assert $ - _amd_formats == bt.Format.BC1_SRGB * 4
	byte 170, 1
	word 0x0fac
	assert $ - _amd_formats == bt.Format.BC3 * 4
	byte 173, 2
	word 0x0fac
	assert $ - _amd_formats == bt.Format.BC3_SRGB * 4
	byte 174, 2
	word 0x0fac
	assert $ - _amd_formats == bt.Format.BC4 * 4
	byte 175, 1
	word 0x0204
	assert $ - _amd_formats == bt.Format.BC5 * 4
	byte 177, 2
	word 0x022c
	assert $ - _amd_formats == bt.Format.BC6H_UF16 * 4
	byte 179, 2
	word 0x03ac
	assert $ - _amd_formats == bt.Format.BC7 * 4
	byte 181, 2
	word 0x0fac
	assert $ - _amd_formats == bt.Format.BC7_SRGB * 4
	byte 182, 2
	word 0x0fac
	assert $ - _amd_formats == bt.Format.ASTC_4X4 * 4
	byte 0, 0
	word 0x0000
	assert $ - _amd_formats == bt.Format.ASTC_4X4_SRGB * 4
	byte 0, 0
	word 0x0000
	assert $ - _amd_formats == bt.Format.BC2 * 4
	byte 171, 2
	word 0x0fac
	assert $ - _amd_formats == bt.Format.BC2_SRGB * 4
	byte 172, 2
	word 0x0fac
	assert $ - _amd_formats == bt.Format.BC4_SNORM * 4
	byte 176, 1
	word 0x0204
	assert $ - _amd_formats == bt.Format.BC5_SNORM * 4
	byte 178, 2
	word 0x022c
	assert $ - _amd_formats == bt.Format.BC6H_SF16 * 4
	byte 180, 2
	word 0x03ac
	assert $ - _amd_formats == bt.Format.RGB10A2 * 4
	byte 50, 2 // GFX10 2_10_10_10_UNORM
	word 0x0fac
	assert $ - _amd_formats == bt.Format.R11G11B10F * 4
	byte 36, 2 // GFX10 10_11_11_FLOAT
	word 0x03ac
	assert $ - _amd_formats == bt.FORMAT_COUNT * 4

	emit_once agfx.sampler_modes

	emit_once tiled.text

	// Portable single-mip layout query across ALL Bifrost backends (zero caps!)
tex_mip_layout:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dev_p: u64, tex_p: u64, out_p: u64, mip: u32, mips: u32, bpp: u32, is_b4: u32, aln: u32, lay_fl: u32), align 16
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
			// AMD multi-mip uses GFX10.3 SW_4KB_S tiled mip-tree + mip-tail!
			t0:32 = mem32[a0 + bt.Device.kind]
			if t0:32 == bt.BackendKind.AMD then
				if sv0:32 >u 1 then
					a0 := a1
					a1:32 = a2:32
					a2 := a3
					a3 = 0
					invoke tiled.mip_info
					goto .done
				end
				t1:32 = 256
				t0:32 = bt.MIP_LAYOUT_LINEAR
				mem32[stack + frame.lay_fl] = t0:32
			elseif t0:32 == bt.BackendKind.ADRENO then
				t1:32 = 64
				t0:32 = bt.MIP_LAYOUT_ADRENO_LIN
				mem32[stack + frame.lay_fl] = t0:32
			elseif t0:32 == bt.BackendKind.INTEL then
				t1:32 = 256
				t0:32 = bt.MIP_LAYOUT_LINEAR
				mem32[stack + frame.lay_fl] = t0:32
			elseif t0:32 == bt.BackendKind.NVIDIA then
				t1:32 = 256
				t0:32 = bt.MIP_LAYOUT_LINEAR
				mem32[stack + frame.lay_fl] = t0:32
			elseif t0:32 == bt.BackendKind.METAL then
				if sv0:32 <=u 1 then
					t1:32 = 256
				else
					t1:32 = 16
				end
				t0:32 = bt.MIP_LAYOUT_LINEAR
				mem32[stack + frame.lay_fl] = t0:32
			else
				t1:32 = 16
				t0:32 = bt.MIP_LAYOUT_LINEAR
				mem32[stack + frame.lay_fl] = t0:32
			end
			mem32[stack + frame.aln] = t1:32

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
			if r0:32 ~= 0 then
				t0 = mem64[stack + frame.dev_p]
				t0:32 = mem32[t0 + bt.Device.kind]
				if t0:32 == bt.BackendKind.METAL then
					t1:32 = 1
					mem32[stack + frame.aln] = t1:32
				end
			end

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
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lay: bt.MipLayout, aux: u64, dev_p: u64, tex_p: u64, dst_base: u64, src_ptr: u64, src_pitch: u32, mip: u32, bpe: u32, is_b4: u32, el_w: u32, el_h: u32, bw: u32, bh: u32, in_tail: u32, pitch_blks: u32), align 16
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

			// Dispatch AMD SW_4KB_S multi-mip swizzle vs linear row copy
			sv0 = mem64[stack + frame.dev_p]
			sv1 = mem64[stack + frame.tex_p]
			t0:32 = mem32[sv0 + bt.Device.kind]
			t1:32 = mem32[sv1 + bt.Texture.mip_levels]
			if t0:32 == bt.BackendKind.AMD then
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

validate_texture:
	do
		let desc @ abi.arg0, kind @ abi.arg1, value @ abi.t0, result @ abi.ret0
		let backend @ abi.arg2
		backend:32 = kind:32
		kind:32 &= 255 // AMD also supplies CAP_SAMPLER_STATE for GFX10.3.
		if kind:32 ~= bt.BackendKind.CPU then
			value:32 = mem32[desc + bt.TextureDesc.depth]
			if value:32 >u 1 then
				goto .unsupported
			end
		end
		if kind:32 ~= bt.BackendKind.AMD then
			value:32 = mem32[desc + bt.TextureDesc.format]
			value:32 -= bt.Format.BC2
			if value:32 <u _AMD_ONLY_COUNT then
				goto .unsupported
			end
		end
		kind:32 = mem32[desc + bt.TextureDesc.filter]
		desc:32 = mem32[desc + bt.TextureDesc.wrap]
		tail_invoke _validate_sampler
		.unsupported:
		result = bt.Status.UNSUPPORTED
		ret
	end

_validate_sampler:
	do
		let wrap @ abi.arg0, filtering @ abi.arg1, kind @ abi.arg2
		let low @ abi.t0, high @ abi.t1, result @ abi.ret0
		movi @low:32, 0xc000f002
		low:32 &= filtering:32
		if low:32 ~= 0 then
			goto .invalid
		end
		low:32 = filtering:32
		low:32 &= bt.FILTER_MAG_LINEAR
		if low:32 == 256 then
			goto .invalid
		end
		low:32 = filtering:32
		low:32 &= 112
		if low:32 >u bt.FILTER_ANISO_16X then
			goto .invalid
		end
		low:32 = filtering:32
		low:32 &= 12
		if low:32 == 12 then
			goto .invalid
		end
		high:32 = kind:32
		if high:32 == bt.BackendKind.CPU then
			low:32 = filtering:32
			low:32 >>= bt.FILTER_COMPARE_SHIFT
			low:32 &= 7
			if low:32 ~= 0 then
				goto .unsupported
			end
			low:32 = wrap:32
			low:32 >>= bt.WRAP_V_SHIFT
			low:32 &= 7
			if low:32 >u 4 then
				goto .invalid
			end
			low:32 = wrap:32
			low:32 >>= bt.WRAP_BORDER_SHIFT
			low:32 &= 3
			if low:32 == 3 then
				goto .invalid
			end
			if wrap:32 >=u bt.WRAP_LOD_RANGE then
				goto .unsupported
			end
			goto .legacy_filter
		end
		high:32 &= bt.CAP_SAMPLER_STATE
		if high:32 == 0 then
			low:32 = filtering:32
			low:32 >>= bt.FILTER_COMPARE_SHIFT
			low:32 &= 7
			if low:32 ~= 0 then
				goto .unsupported
			end
			if kind:32 ~= bt.BackendKind.AMD then
				if wrap:32 >u bt.Wrap.CLAMP then
					goto .unsupported
				end
			end
			if wrap:32 >u bt.Wrap.BORDER then
				goto .unsupported
			end
			.legacy_filter:
			high:32 = filtering:32
			high:32 >>= bt.FILTER_LOD_BIAS_SHIFT
			if high:32 ~= 0 then
				goto .unsupported
			end
		else
			low:32 = wrap:32
			low:32 >>= bt.WRAP_V_SHIFT
			low:32 &= 7
			if low:32 >u 4 then
				goto .invalid
			end
			low:32 = wrap:32
			low:32 >>= bt.WRAP_BORDER_SHIFT
			low:32 &= 3
			if low:32 == 3 then
				goto .invalid
			end
			if wrap:32 >=u bt.WRAP_LOD_RANGE then
				low:32 = wrap:32
				low:32 &= bt.WRAP_LOD_RANGE
				if low:32 == 0 then
					goto .invalid
				end
				low:32 = wrap:32
				low:32 >>= bt.WRAP_MIN_LOD_SHIFT
				low:32 &= 4095
				high:32 = wrap:32
				high:32 >>= bt.WRAP_MAX_LOD_SHIFT
				if low:32 >u high:32 then
					goto .invalid
				end
			end
		end
		result = bt.Status.OK
		ret
		.invalid:
		result = bt.Status.INVALID
		ret
		.unsupported:
		result = bt.Status.UNSUPPORTED
		ret
	end

// Keep legacy bit 0 and raw Bifrost U/V/border separately: mirror (2) must not look like clamp.
cpu_wrap_flags:
	do
		let wrap @ abi.arg0, result @ abi.ret0, value @ abi.t0
		value:32 = wrap:32
		value:32 &= 127
		value:32 <<= cabi.CPU_TEX_WRAP_SHIFT
		result:32 = wrap:32
		result:32 &= 3
		if result:32 == bt.Wrap.CLAMP then
			result = 1
		else
			result = 0
		end
		result:32 |= value:32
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
			if fmt:32 == bt.Format.D32F_S8 then
				flags_in:32 = mem32[caps + bt.Caps.flags]
				flags_in:32 &= bt.CAP_STENCIL
				if flags_in:32 == 0 then
					goto .unsupported
				end
				r0 = bt.USAGE_DEPTH | bt.USAGE_STENCIL
				goto .done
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
			required:32 = fmt:32
			required:32 -= bt.Format.BC2
			if required:32 <u _AMD_ONLY_COUNT then
				if kind:32 ~= bt.BackendKind.AMD then
					goto .unsupported
				end
			end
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
			if fmt == bt.Format.D32F then
				r0 |= bt.USAGE_DEPTH
				goto .done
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
				required = _amd | _nvidia | _metal | _cpu
			elseif fmt == bt.Format.R32F then
				required = _amd | _metal | _cpu
			elseif fmt == bt.Format.RG16F then
				required = _amd
			elseif fmt == bt.Format.RGB10A2 then
				required = _amd
			elseif fmt == bt.Format.R11G11B10F then
				required = _amd
			elseif fmt == bt.Format.R8 then
				required = _amd | _metal
			elseif fmt == bt.Format.RGBA8_SRGB then
				required = _amd | _metal
			elseif fmt == bt.Format.RGBA8_SNORM then
				required = _amd | _metal
			else
				goto .done
			end
			flags_in &= required
			if flags_in ~= 0 then
				r0 |= bt.USAGE_COLOR
			end
			// Only uncompressed color formats reach here. Storage writes bypass sRGB conversion.
			if fmt ~= bt.Format.RGBA8_SRGB then
				flags_in:32 = mem32[caps + bt.Caps.flags]
				flags_in:32 &= bt.CAP_STORAGE_IMAGE
				if flags_in:32 ~= 0 then
					r0 |= bt.USAGE_STORAGE
				end
			end
			goto .done
			.unsupported:
			r0 = 0
			.done:
		end
		ret
	end

// Known driver limits also work for unopened descriptors; custom drivers must advertise their own limit.
texture_slot_capacity:
	do
		let dev @ abi.arg0, kind @ abi.t0, result @ abi.ret0
		if dev == 0 then
			result = 0
			ret
		end
		kind:32 = mem32[dev + bt.Device.kind]
		result = 0
		if kind:32 == bt.BackendKind.CPU then
			result = shir.TEX_MAX
		elseif kind:32 >=u bt.BackendKind.AMD then
			if kind:32 <=u bt.BackendKind.METAL then
				result = 16
			end
		end
		ret
	end

binding_stride:
	do
		let dev @ abi.arg0, kind @ abi.t0, result @ abi.ret0
		if dev == 0 then
			result = 0
			ret
		end
		kind:32 = mem32[dev + bt.Device.kind]
		result = 48
		if kind:32 == bt.BackendKind.ADRENO then
			result = 32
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
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(stride: u64, tex_p: u64, dev: u64, gpu: u64, flt: u32, wrp: u32, mips: u32, last_mip: u32, lod: u32), align 16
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
			mem64[stack + frame.dev] = a0
			kind:32 = mem32[a0 + bt.Device.kind]
			if kind:32 == bt.BackendKind.AMD then
				t0:32 = mem32[a0 + bt.Device.flags]
				t0:32 &= bt.CAP_SAMPLER_STATE
				kind:32 |= t0:32
			end
			t0 = mem64[a1 + bt.Buffer.gpu_va]
			mem64[stack + frame.gpu] = t0
			dst = mem64[a1 + bt.Buffer.cpu_va]
			if dst == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			binds := a2
			cnt:32 = a3:32
			invoke binding_stride
			mem64[stack + frame.stride] = r0
			t1:32 = cnt:32
			t1 *= r0
			t0 = mem64[a1 + bt.Buffer.size]
			if t0 <u t1 then
				r0 = bt.Status.OVERFLOW
				goto .done
			end

			// Publishing a descriptor must not overwrite any prevalidated binding.
			t0 := binds
			t0 -= dst
			if t0 <u t1 then
				goto .invalid_binding
			end
			t0 := dst
			t0 -= binds
			t1 := cnt
			t1 <<= 4
			if t0 <u t1 then
				goto .invalid_binding
			end
			// Reject malformed sampler state anywhere in the batch before publishing slots.
			idx = 0
			while idx <u cnt do
				t0 := idx
				t0 <<= 4
				t0 += binds
				t1 = mem64[t0 + bt.TexBinding.tex]
				if t1 == 0 then
					if kind:32 == bt.BackendKind.CPU then
						idx += 1
						continue
					end
					goto .invalid_binding
				end
				a0:32 = mem32[t0 + bt.TexBinding.wrap]
				a1:32 = mem32[t0 + bt.TexBinding.filter]
				t1:32 = a0:32
				t1:32 |= a1:32
				if t1:32 >u 1 then
					a2:32 = kind:32
					invoke _validate_sampler
					if r0 ~= bt.Status.OK then
						goto .done
					end
				end
				idx += 1
			end
			kind:32 &= 255
			idx = 0
			while idx <u cnt do
				// Load TexBinding[idx]
				t0 := idx
				t0 <<= 4
				t0 += binds
				a0 = mem64[t0 + bt.TexBinding.tex]
				if a0 == 0 then
					a1 = mem64[stack + frame.stride]
					a1 *= idx
					a1 += dst
					t0 = 0
					mem64[a1] = t0
					idx += 1
					continue
				end
				if kind:32 ~= bt.BackendKind.AMD then
					t1:32 = mem32[a0 + bt.Texture.format]
					t1:32 -= bt.Format.BC2
					if t1:32 <u _AMD_ONLY_COUNT then
						r0 = bt.Status.UNSUPPORTED
						goto .done
					end
				end
				mem64[stack + frame.tex_p] = a0
				t1:32 = mem32[t0 + bt.TexBinding.filter]
				mem32[stack + frame.flt] = t1:32
				t1:32 = mem32[t0 + bt.TexBinding.wrap]
				mem32[stack + frame.wrp] = t1:32

				// Compute slot pointer = dst + idx * stride
				a1 = mem64[stack + frame.stride]
				a1 *= idx
				a1 += dst
				t0:32 = mem32[a0 + bt.Texture.mip_levels]
				if t0:32 == 0 then
					t0:32 = 1
				end
				if t0:32 >u 16 then
					t0:32 = 16
				end
				mem32[stack + frame.mips] = t0:32
				t0:32 -= 1
				mem32[stack + frame.last_mip] = t0:32
				if kind:32 == bt.BackendKind.AMD then
					// Clamp both ends to LAST_LEVEL before packing the Q4.8 range.
					t0:32 <<= 8
					a2:32 = 0
					if t1:32 >=u bt.WRAP_LOD_RANGE then
						a2:32 = t1:32
						a2:32 >>= bt.WRAP_MIN_LOD_SHIFT
						a2:32 &= 4095
						t1:32 >>= bt.WRAP_MAX_LOD_SHIFT
						if t1:32 <u t0:32 then
							t0:32 = t1:32
						end
						if a2:32 >u t0:32 then
							a2:32 = t0:32
						end
					end
					t0:32 <<= 12
					t0:32 |= a2:32
					mem32[stack + frame.lod] = t0:32
					// GFX10.3 linear 2D T# (32B) + S# (16B) = 48B
					a2 = mem64[a0 + bt.Texture.gpu_va]
					if a2 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0:32 = mem32[a0 + bt.Texture.width]
					t1:32 = mem32[a0 + bt.Texture.height]
					t0:32 -= 1
					t1:32 -= 1
					t0:32 |= t1:32
					t0:32 >>= 14
					if t0:32 ~= 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0 = a2
					t1:32 = mem32[stack + frame.last_mip]
					if t1:32 == 0 then
						t0 &= 255
					else
						t0 &= 4095
					end
					if t0 ~= 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0:32 = mem32[a0 + bt.Texture.format]
					if t0:32 >=u bt.FORMAT_COUNT then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0 <<= 2
					addr.near @t1, _amd_formats
					t1 += t0
					a3:32 = mem8[t1]
					if a3:32 == 0 then
						r0 = bt.Status.UNSUPPORTED
						goto .done
					end
					t0:32 = mem8[t1 + 1]
					t1:32 = mem16[t1 + 2]
					t1:32 |= 1 << 31
					t1:32 |= 1 << 28
					// rsrc[3]: base DST_SEL/TYPE + if mips > 1: LAST_LEVEL[19:16] | SW_4KB_S(5)[24:20]
					// rsrc[4]: 0 for tiled (mips > 1), else pitch_texels - 1
					// rsrc[5]: MAX_MIP[7:4] | PERF_MOD(4 << 20)
					a2:32 = mem32[stack + frame.last_mip]
					if a2:32 ~= 0 then
						t0:32 = a2:32
						t0:32 <<= 16
						t1:32 |= t0:32
						movi @t0:32, 5 << 20
						t1:32 |= t0:32
						t0:32 = 0
					else
						// GFX10.3 linear pitch uses PITCH_MSB:DEPTH (14 bits).
						let pitch @ abi.arg2
						pitch:32 = mem32[a0 + bt.Texture.pitch]
						if pitch:32 ~= 0 then
							pitch >>= t0
						else
							pitch:32 = mem32[a0 + bt.Texture.width]
						end
						t0:32 = mem32[a0 + bt.Texture.width]
						if pitch:32 <u t0:32 then
							r0 = bt.Status.INVALID
							goto .done
						end
						movi @t0:32, 16384
						if pitch:32 >u t0:32 then
							r0 = bt.Status.INVALID
							goto .done
						end
						t0:32 = pitch:32
						t0:32 -= 1
					end
					a2 = mem64[a0 + bt.Texture.gpu_va]
					mem32[a1 + 12] = t1:32
					mem32[a1 + 16] = t0:32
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
					t0 = 0
					mem64[a1 + 24] = t0
					t0:32 = mem32[stack + frame.wrp]
					t0:32 >>= bt.WRAP_BORDER_SHIFT
					t0:32 <<= 30
					mem32[a1 + 44] = t0:32
					// Extract extended filter bits: min(bit0), mip_f([3:2]), aniso([6:4]), mag_ovr(bit7), mag(bit8)
					a2:32 = mem32[stack + frame.flt]
					a3:32 = a2:32
					a3:32 >>= 4
					a3:32 &= 7 // aniso_ratio (0..4)
					// samp[0]: CLAMP_X[2:0] | CLAMP_Y[5:3] | CLAMP_Z[8:6] | MAX_ANISO_RATIO[11:9] |
					//          DEPTH_COMPARE_FUNC[14:12] | ANISO_THRESHOLD[18:16] |
					//          ANISO_BIAS[26:21] | DISABLE_CUBE_WRAP[28]
					t1:32 = mem32[stack + frame.wrp]
					addr.near @a0, agfx.sampler_word
					t0:32 = t1:32
					t0:32 &= 3
					t0:32 = mem32[a0 + t0 * 4]
					t1:32 >>= bt.WRAP_V_SHIFT
					t1:32 &= 7
					if t1:32 ~= 0 then
						t1:32 -= 1
						t1:32 = mem32[a0 + t1 * 4]
						t1:32 &= 56
						movi @a0:32, ~56
						t0:32 &= a0:32
						t0:32 |= t1:32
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
					// Raw GFX10 compare function from filter[11:9]; 0 preserves the default word.
					t1:32 = a2:32
					t1:32 >>= bt.FILTER_COMPARE_SHIFT
					t1:32 &= 7
					t1:32 <<= 12
					t0:32 |= t1:32
					mem32[a1 + 32] = t0:32
					// samp[1]: MIN_LOD[11:0] | MAX_LOD[23:12] | PERF_MIP[27:24]
					t0:32 = mem32[stack + frame.lod]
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
						t1:32 <<= 26
						t0:32 |= t1:32
					end
					a2:32 >>= bt.FILTER_LOD_BIAS_SHIFT
					t0:32 |= a2:32
					mem32[a1 + 40] = t0:32
				elseif kind:32 == bt.BackendKind.CPU then
					// CpuTexDesc (48B): data_ptr, w, h, stride, fmt, flags, mip_levels
					a0:32 = mem32[a0 + bt.Texture.format]
					invoke cpu_format
					if r0 <s 0 then
						goto .done
					end
					mem32[a1 + 20] = r0:32
					a0 = mem64[stack + frame.tex_p]
					t0 = 0
					mem64[a1 + 32] = t0
					mem64[a1 + 40] = t0
					t0 = mem64[a0 + bt.Texture.cpu_va]
					if t0 == 0 then
						t0 = mem64[a0 + bt.Texture.gpu_va]
					end
					mem64[a1 + 0] = t0
					t0:32 = mem32[a0 + bt.Texture.width]
					mem32[a1 + 8] = t0:32
					t0:32 = mem32[a0 + bt.Texture.height]
					mem32[a1 + 12] = t0:32
					t0:32 = mem32[a0 + bt.Texture.pitch]
					mem32[a1 + 16] = t0:32
					// flags: legacy clamp, min/mip/aniso/mag, plus Bifrost U/V/border in bits 9..15.
					a0:32 = mem32[stack + frame.wrp]
					invoke cpu_wrap_flags
					t0:32 = r0:32
					a0 = mem64[stack + frame.tex_p]
					t1:32 = mem32[stack + frame.flt]
					a2:32 = t1:32
					a2:32 &= 1
					if a2:32 == 0 then
						t0:32 |= 2
					end
					t1:32 &= 0x1fc // preserve MIP_FILTER[3:2] | ANISO[6:4] | MAG[8:7]
					t0:32 |= t1:32
					mem32[a1 + 24] = t0:32
					t0:32 = mem32[stack + frame.mips]
					mem32[a1 + 28] = t0:32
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
			if kind:32 == bt.BackendKind.CPU then
				a0 = mem64[stack + frame.dev]
				a1 = mem64[stack + frame.gpu]
				a2 := dst
				a3:32 = cnt:32
				invoke tables.register
				if r0 ~= bt.Status.OK then
					goto .done
				end
			end
			r0 = bt.Status.OK
			goto .done
			.invalid_binding:
			r0 = bt.Status.INVALID
			.done:
		end
		ret
	end

end
