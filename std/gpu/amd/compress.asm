// std/gpu/amd/compress.asm — Layer 1: Freestanding AMD RDNA 2 (GFX10.3) HTILE & DCC Compression Emitters (6-ABI Portable)
// Dependencies: Layer 0 (pm4_regs.asm, gfx10_regs.asm, gfx10_3d_regs.asm) + pm4.asm (AmdPm4Stream struct only).
// Zero OS/kernel dependencies, zero hidden allocations, 0 bytes emitted on import, pin-safe across all 6 ABIs.
// Provides:
//   - HTILE sizing (`htile_bytes`), enable (`emit_htile_enable`), and CP-DMA fast-clear (`emit_htile_fast_clear`)
//   - DCC sizing (`dcc_bytes`, `tiled_color_bytes`), fast-clear (`emit_dcc_fast_clear`),
//     enable (`emit_dcc_enable`, `emit_dcc_color_info`), and hardware CB decompress (`emit_dcc_decompress`)
// All PM4 emitters validate stream capacity atomically before writing (never leave partial packets).

module_version 1, 0, 0

import "pm4_regs.asm" as apm4r
import "gfx10_regs.asm" as ag10r
import "gfx10_3d_regs.asm" as ag3d
import "pm4.asm" as apm4

// ============================================================================
// GFX10.3 HTILE & DCC Register Offsets & Constants
// ============================================================================

DB_HTILE_DATA_BASE       = 0x28014
DB_HTILE_DATA_BASE_HI    = 0x28018
DB_DEPTH_CLEAR           = 0x2802c
DB_PRELOAD_CONTROL       = 0x28ab4
DB_HTILE_SURFACE         = 0x28abc

CB_COLOR0_CLEAR_WORD0    = 0x28c8c
CB_COLOR0_CLEAR_WORD1    = 0x28c90
CB_COLOR0_DCC_BASE       = 0x28c94
CB_COLOR0_DCC_BASE_EXT   = 0x28e60

// HTILE 32-bit clear words (GFX10.3):
//   HTILE_CLEAR_Z1           = 0xfffff30f (Z=1.0, ZRANGE=0x3fff, SR0/1=0x3, SMEM=0xf)
//   HTILE_FAST_CLEAR_Z1      = 0xfffff300 (Z=1.0, ZMASK=0x0 fast-clear to DB_DEPTH_CLEAR, SR0=0x3)
//   HTILE_Z_ONLY_CLEAR_Z1    = 0xfffffff0 (Z=1.0, ZMIN=ZMAX=0x3fff, ZMASK=0x0 with TILE_STENCIL_DISABLE=1)
HTILE_CLEAR_Z1           = 0xfffff30f
HTILE_FAST_CLEAR_Z1      = 0xfffff300
HTILE_Z_ONLY_CLEAR_Z1    = 0xfffffff0
F32_ONE                  = 0x3f800000

// DCC fast-clear metadata byte encodings (1 byte per 256B color block):
DCC_CLEAR_0000           = 0x00 // (0, 0, 0, 0)
DCC_CLEAR_0001           = 0x40 // (0, 0, 0, 1)
DCC_CLEAR_1110           = 0x80 // (1, 1, 1, 0)
DCC_CLEAR_1111           = 0xc0 // (1, 1, 1, 1)
DCC_CLEAR_REG            = 0x20 // Uses CB_COLOR0_CLEAR_WORD0 / CB_COLOR0_CLEAR_WORD1
DCC_UNCOMPRESSED         = 0xff // Uncompressed 256B block

// GFX10.3 tiled color swizzle mode for DCC (64 KiB tiled surface: 128x128x4B macrotiles)
SW_64KB_S                = 22

// CB_COLOR0_DCC_CONTROL default:
//   MAX_UNCOMPRESSED_BLOCK_SIZE = 256B (2 << 2)
//   MAX_COMPRESSED_BLOCK_SIZE   = 128B (1 << 5)
//   INDEPENDENT_64B_BLOCKS      = 1    (1 << 9)
//   INDEPENDENT_128B_BLOCKS     = 1    (1 << 20)
DCC_CONTROL_DEFAULT      = (2 << 2) | (1 << 5) | (1 << 9) | (1 << 20)

// CB_COLOR0_ATTRIB3 for 2D SW_64KB_S tiled color target (MIP0_DEPTH=1, RESOURCE_2D=1, RESOURCE_LEVEL=1)
CB_ATTRIB3_SW_64KB_S     = 1 | (SW_64KB_S << ag3d.CB_COLOR0_ATTRIB3_COLOR_SW_MODE_SHIFT) | (apm4r.RADEON_RESOURCE_2D << ag3d.CB_COLOR0_ATTRIB3_RESOURCE_TYPE_SHIFT) | (1 << ag3d.CB_COLOR0_ATTRIB3_RESOURCE_LEVEL_SHIFT)

// CB_COLOR0_INFO base for RGBA8 UNORM + DCC_ENABLE + FAST_CLEAR
CB_INFO_RGBA8_BASE       = (ag3d.COLOR_8_8_8_8 << ag3d.CB_COLOR0_INFO_FORMAT_SHIFT) | ag3d.CB_COLOR0_INFO_BLEND_CLAMP_MASK | ag3d.CB_COLOR0_INFO_SIMPLE_FLOAT_MASK
CB_INFO_DCC_FLAGS        = ag3d.CB_COLOR0_INFO_DCC_ENABLE_MASK | ag3d.CB_COLOR0_INFO_FAST_CLEAR_MASK

// ============================================================================
// Machine-Checkable 6-ABI Pin-Safe Contracts
// ============================================================================

// hydro: function htile_bytes(width: u32, height: u32): u64
contract htile_bytes
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function tiled_color_bytes(width: u32, height: u32, bpp: u32): u64
contract tiled_color_bytes
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function dcc_bytes(width: u32, height: u32, bpp: u32): u64
contract dcc_bytes
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_htile_enable(stream: *apm4.AmdPm4Stream, htile_gpu_va: u64, z_info_base: u32): i64
contract emit_htile_enable
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_htile_fast_clear(stream: *apm4.AmdPm4Stream, htile_gpu_va: u64, htile_size: u64, clear_word: u32): i64
contract emit_htile_fast_clear
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 48
	stack_net 0
end

// hydro: function emit_dcc_fast_clear(stream: *apm4.AmdPm4Stream, dcc_gpu_va: u64, dcc_size: u64, clear_byte: u32): i64
contract emit_dcc_fast_clear
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 48
	stack_net 0
end

// hydro: function emit_dcc_enable(stream: *apm4.AmdPm4Stream, dcc_gpu_va: u64, clear_word0: u32, clear_word1: u32): i64
contract emit_dcc_enable
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 32
	stack_net 0
end

// hydro: function emit_dcc_color_info(stream: *apm4.AmdPm4Stream, color_info_base: u32): i64
contract emit_dcc_color_info
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_dcc_decompress(stream: *apm4.AmdPm4Stream): i64
contract emit_dcc_decompress
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// htile_bytes(arg0=width, arg1=height) -> ret0=HTILE buffer bytes (64 KiB aligned, 0 on invalid dims)
// 1 dword (4 bytes) per 8x8 tile; tile pitch aligned to 16 tiles (64B), total aligned to 64 KiB.
htile_bytes:
	do
		let w @ abi.arg0, h @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		if w:32 == 0 then
			res = 0
			ret
		end
		if h:32 == 0 then
			res = 0
			ret
		end
		movi @t0:32, 16384
		if w:32 >u t0:32 then
			res = 0
			ret
		end
		if h:32 >u t0:32 then
			res = 0
			ret
		end
		t0:32 = w:32
		t0:32 += 7
		t0:32 >>= 3                 // tiles_x = ceil(w / 8)
		t0:32 += 15
		movi @t1:32, ~15
		t0:32 &= t1:32              // 64B-aligned tile pitch (16 tiles * 4B = 64B)
		t1:32 = h:32
		t1:32 += 7
		t1:32 >>= 3                 // tiles_y = ceil(h / 8)
		t0 *= t1                    // total tile count (u64)
		t0 <<= 2                    // 4 bytes per tile
		movi @t1, 65535
		t0 += t1
		movi @t1, ~65535
		t0 &= t1                    // align up to 64 KiB for safe BO allocation
		res := t0
		ret
	end

// tiled_color_bytes(arg0=width, arg1=height, arg2=bpp) -> ret0=SW_64KB_S tiled color bytes (64 KiB aligned, 0 on invalid)
// Aligns width and height to 128 pixels so RGBA8 (bpp=4) is an exact multiple of 64 KiB macrotiles.
tiled_color_bytes:
	do
		let w @ abi.arg0, h @ abi.arg1, bpp @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		if w:32 == 0 then
			res = 0
			ret
		end
		if h:32 == 0 then
			res = 0
			ret
		end
		movi @t0:32, 16384
		if w:32 >u t0:32 then
			res = 0
			ret
		end
		if h:32 >u t0:32 then
			res = 0
			ret
		end
		if bpp:32 == 0 then
			res = 0
			ret
		end
		if bpp:32 >u 16 then
			res = 0
			ret
		end
		// Check bpp is a power of 2 (1, 2, 4, 8, 16)
		t0:32 = bpp:32
		t0:32 -= 1
		t0:32 &= bpp:32
		if t0:32 ~= 0 then
			res = 0
			ret
		end
		t0:32 = w:32
		t0:32 += 127
		movi @t1:32, ~127
		t0:32 &= t1:32              // align_up(w, 128)
		t1:32 = h:32
		t1:32 += 127
		t1:32 &= ~127               // align_up(h, 128)
		t0 *= t1
		t1:32 = bpp:32
		t0 *= t1
		movi @t1, 65535
		t0 += t1
		movi @t1, ~65535
		t0 &= t1
		res := t0
		ret
	end

// dcc_bytes(arg0=width, arg1=height, arg2=bpp) -> ret0=DCC metadata bytes (64 KiB aligned, 0 on invalid)
// GFX10.3 DCC uses 1 byte per 256B color block (tiled_color_bytes / 256), aligned up to 64 KiB.
dcc_bytes:
	do
		let w @ abi.arg0, h @ abi.arg1, bpp @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		if w:32 == 0 then
			res = 0
			ret
		end
		if h:32 == 0 then
			res = 0
			ret
		end
		movi @t0:32, 16384
		if w:32 >u t0:32 then
			res = 0
			ret
		end
		if h:32 >u t0:32 then
			res = 0
			ret
		end
		if bpp:32 == 0 then
			res = 0
			ret
		end
		if bpp:32 >u 16 then
			res = 0
			ret
		end
		t0:32 = bpp:32
		t0:32 -= 1
		t0:32 &= bpp:32
		if t0:32 ~= 0 then
			res = 0
			ret
		end
		t0:32 = w:32
		t0:32 += 127
		movi @t1:32, ~127
		t0:32 &= t1:32
		t1:32 = h:32
		t1:32 += 127
		t1:32 &= ~127
		t0 *= t1
		t1:32 = bpp:32
		t0 *= t1
		t0 >>= 8                    // 1 byte per 256B color block
		movi @t1, 65535
		t0 += t1
		movi @t1, ~65535
		t0 &= t1
		res := t0
		ret
	end

// emit_htile_enable(arg0=AmdPm4Stream*, arg1=htile_gpu_va, arg2=z_info_base) -> ret0=1/0
// Emits 15 dwords:
//   - DB_HTILE_DATA_BASE    (0x28014) = htile_gpu_va >> 8
//   - DB_HTILE_DATA_BASE_HI (0x28018) = (htile_gpu_va >> 40) & 0xff
//   - DB_HTILE_SURFACE      (0x28abc) = 0
//   - DB_PRELOAD_CONTROL    (0x28ab4) = 0
//   - DB_Z_INFO             (0x28040) = z_info_base | (1 << 29) (TILE_SURFACE_ENABLE = 1)
emit_htile_enable:
	do
		let st @ abi.arg0, hva @ abi.arg1, zinfo @ abi.arg2
		let ptr @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		if st == 0 then
			res = 0
			ret
		end
		if hva == 0 then
			res = 0
			ret
		end
		t0 := hva
		t0 &= 255
		if t0 ~= 0 then
			res = 0
			ret
		end
		t0 = mem64[st + apm4.AmdPm4Stream.dwords]
		t1 := t0
		t1 += 15
		if t1 <u t0 then
			res = 0
			ret
		end
		ptr = mem64[st + apm4.AmdPm4Stream.cap]
		if t1 >u ptr then
			res = 0
			ret
		end
		ptr = mem64[st + apm4.AmdPm4Stream.base]
		if ptr == 0 then
			res = 0
			ret
		end
		mem64[st + apm4.AmdPm4Stream.dwords] = t1
		t0 <<= 2
		ptr += t0

		// Header for PKT3_SET_CONTEXT_REG (1 register = 3 dwords, count = 1)
		movi @t0:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_CONTEXT_REG << apm4r.PM4_OPCODE_SHIFT)

		// 1. DB_HTILE_DATA_BASE = htile_gpu_va >> 8
		mem32[ptr + 0] = t0:32
		movi @t1:32, (DB_HTILE_DATA_BASE - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
		mem32[ptr + 4] = t1:32
		t1 := hva
		t1 >>= 8
		mem32[ptr + 8] = t1:32

		// 2. DB_HTILE_DATA_BASE_HI = (htile_gpu_va >> 40) & 0xff
		mem32[ptr + 12] = t0:32
		movi @t1:32, (DB_HTILE_DATA_BASE_HI - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
		mem32[ptr + 16] = t1:32
		t1 := hva
		t1 >>= 40
		t1:32 &= 0xff
		mem32[ptr + 20] = t1:32

		// 3. DB_HTILE_SURFACE = 0
		mem32[ptr + 24] = t0:32
		movi @t1:32, (DB_HTILE_SURFACE - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
		mem32[ptr + 28] = t1:32
		t1:32 = 0
		mem32[ptr + 32] = t1:32

		// 4. DB_PRELOAD_CONTROL = 0
		mem32[ptr + 36] = t0:32
		movi @t1:32, (DB_PRELOAD_CONTROL - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
		mem32[ptr + 40] = t1:32
		t1:32 = 0
		mem32[ptr + 44] = t1:32

		// 5. DB_Z_INFO = z_info_base | TILE_SURFACE_ENABLE (1 << 29)
		mem32[ptr + 48] = t0:32
		movi @t1:32, (ag3d.DB_Z_INFO - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
		mem32[ptr + 52] = t1:32
		t1:32 = zinfo:32
		t1:32 |= ag3d.DB_Z_INFO_TILE_SURFACE_ENABLE_MASK
		mem32[ptr + 56] = t1:32

		res = 1
		ret
	end

// emit_htile_fast_clear(arg0=AmdPm4Stream*, arg1=htile_gpu_va, arg2=htile_size, arg3=clear_word) -> ret0=1/0
// Emits:
//   - PKT3_DMA_DATA constant 32-bit fill of [htile_gpu_va, htile_gpu_va + htile_size) with clear_word
//   - DB_DEPTH_CLEAR (0x2802c) = 0x3f800000 (1.0f)
//   - PKT3_EVENT_WRITE(FLUSH_AND_INV_DB_META) + PKT3_ACQUIRE_MEM (GL2 WB/INV + GL1/GLV INV)
// Atomically rolls back stream->dwords on capacity overflow.
emit_htile_fast_clear:
	do
		let st @ abi.arg0, dst @ abi.arg1, rem @ abi.arg2, cword @ abi.arg3
		let saved_dw @ abi.s0, base @ abi.s1, chunk @ abi.s2
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		frame save abi.s0, abi.s1, abi.s2, align 16
			if st == 0 then
				res = 0
				goto .done
			end
			if dst == 0 then
				res = 0
				goto .done
			end
			t0 := dst
			t0 &= 3
			if t0 ~= 0 then
				res = 0
				goto .done
			end
			if rem == 0 then
				res = 0
				goto .done
			end
			t0 := rem
			t0 &= 3
			if t0 ~= 0 then
				res = 0
				goto .done
			end
			base = mem64[st + apm4.AmdPm4Stream.base]
			if base == 0 then
				res = 0
				goto .done
			end
			saved_dw = mem64[st + apm4.AmdPm4Stream.dwords]

			// 1. CP-DMA constant fill (7 dwords per chunk)
			while rem ~= 0 do
				t0 = mem64[st + apm4.AmdPm4Stream.dwords]
				t1 := t0
				t1 += 7
				chunk = mem64[st + apm4.AmdPm4Stream.cap]
				if t1 >u chunk then
					mem64[st + apm4.AmdPm4Stream.dwords] = saved_dw
					res = 0
					goto .done
				end
				movi @chunk, apm4r.DMA_DATA_MAX_CHUNK
				if rem <=u chunk then
					chunk := rem
				end
				mem64[st + apm4.AmdPm4Stream.dwords] = t1
				t0 <<= 2
				t0 += base
				movi @t1:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (5 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_DMA_DATA << apm4r.PM4_OPCODE_SHIFT)
				mem32[t0 + 0] = t1:32
				movi @t1:32, apm4r.DMA_DATA_CP_SYNC | apm4r.DMA_DATA_SRC_DATA | apm4r.DMA_DATA_DST_TC_L2
				mem32[t0 + 4] = t1:32
				mem32[t0 + 8] = cword:32
				t1:32 = 0
				mem32[t0 + 12] = t1:32
				mem32[t0 + 16] = dst:32
				t1 := dst
				t1 >>= 32
				mem32[t0 + 20] = t1:32
				mem32[t0 + 24] = chunk:32
				dst += chunk
				rem -= chunk
			end

			// 2. DB_DEPTH_CLEAR (3 dw) + EVENT_WRITE(FLUSH_AND_INV_DB_META, 2 dw) + ACQUIRE_MEM (8 dw) = 13 dwords
			t0 = mem64[st + apm4.AmdPm4Stream.dwords]
			t1 := t0
			t1 += 13
			chunk = mem64[st + apm4.AmdPm4Stream.cap]
			if t1 >u chunk then
				mem64[st + apm4.AmdPm4Stream.dwords] = saved_dw
				res = 0
				goto .done
			end
			mem64[st + apm4.AmdPm4Stream.dwords] = t1
			t0 <<= 2
			t0 += base

			// DB_DEPTH_CLEAR = 1.0f (0x3f800000)
			movi @t1:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_CONTEXT_REG << apm4r.PM4_OPCODE_SHIFT)
			mem32[t0 + 0] = t1:32
			movi @t1:32, (DB_DEPTH_CLEAR - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
			mem32[t0 + 4] = t1:32
			movi @t1:32, F32_ONE
			mem32[t0 + 8] = t1:32

			// PKT3_EVENT_WRITE(FLUSH_AND_INV_DB_META, EVENT_INDEX_OTHER)
			movi @t1:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (0 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_EVENT_WRITE << apm4r.PM4_OPCODE_SHIFT)
			mem32[t0 + 12] = t1:32
			movi @t1:32, ag10r.FLUSH_AND_INV_DB_META | (apm4r.EVENT_INDEX_OTHER << apm4r.EVENT_INDEX_SHIFT)
			mem32[t0 + 16] = t1:32

			// PKT3_ACQUIRE_MEM (GFX10+ 8 dwords: hdr, 0, ~0, 0x1ff, 0, 0, 0xa, gcr_cntl)
			movi @t1:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (6 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_ACQUIRE_MEM << apm4r.PM4_OPCODE_SHIFT)
			mem32[t0 + 20] = t1:32
			t1:32 = 0
			mem32[t0 + 24] = t1:32
			movi @t1:32, 0xffffffff
			mem32[t0 + 28] = t1:32
			movi @t1:32, 0x1ff
			mem32[t0 + 32] = t1:32
			t1:32 = 0
			mem32[t0 + 36] = t1:32
			mem32[t0 + 40] = t1:32
			t1:32 = 0xa
			mem32[t0 + 44] = t1:32
			movi @t1:32, apm4r.GCR_GLV_INV | apm4r.GCR_GL1_INV | apm4r.GCR_GL2_WB | apm4r.GCR_GL2_INV
			mem32[t0 + 48] = t1:32

			res = 1
			.done:
		end
		ret
	end

// emit_dcc_fast_clear(arg0=AmdPm4Stream*, arg1=dcc_gpu_va, arg2=dcc_size, arg3=clear_byte) -> ret0=1/0
// Replicates (clear_byte & 0xff) across 4 bytes and fills [dcc_gpu_va, dcc_gpu_va + dcc_size)
// via CP-DMA, followed by FLUSH_AND_INV_CB_META + ACQUIRE_MEM.
emit_dcc_fast_clear:
	do
		let st @ abi.arg0, dst @ abi.arg1, rem @ abi.arg2, cbyte @ abi.arg3
		let saved_dw @ abi.s0, base @ abi.s1, chunk @ abi.s2
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		frame save abi.s0, abi.s1, abi.s2, align 16
			if st == 0 then
				res = 0
				goto .done
			end
			if dst == 0 then
				res = 0
				goto .done
			end
			t0 := dst
			t0 &= 3
			if t0 ~= 0 then
				res = 0
				goto .done
			end
			if rem == 0 then
				res = 0
				goto .done
			end
			t0 := rem
			t0 &= 3
			if t0 ~= 0 then
				res = 0
				goto .done
			end
			base = mem64[st + apm4.AmdPm4Stream.base]
			if base == 0 then
				res = 0
				goto .done
			end
			saved_dw = mem64[st + apm4.AmdPm4Stream.dwords]

			// Replicate low byte across 32-bit dword: cword = (b & 0xff) * 0x01010101
			cbyte:32 &= 0xff
			t0:32 = cbyte:32
			t0:32 <<= 8
			cbyte:32 |= t0:32
			t0:32 = cbyte:32
			t0:32 <<= 16
			cbyte:32 |= t0:32

			// 1. CP-DMA constant fill (7 dwords per chunk)
			while rem ~= 0 do
				t0 = mem64[st + apm4.AmdPm4Stream.dwords]
				t1 := t0
				t1 += 7
				chunk = mem64[st + apm4.AmdPm4Stream.cap]
				if t1 >u chunk then
					mem64[st + apm4.AmdPm4Stream.dwords] = saved_dw
					res = 0
					goto .done
				end
				movi @chunk, apm4r.DMA_DATA_MAX_CHUNK
				if rem <=u chunk then
					chunk := rem
				end
				mem64[st + apm4.AmdPm4Stream.dwords] = t1
				t0 <<= 2
				t0 += base
				movi @t1:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (5 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_DMA_DATA << apm4r.PM4_OPCODE_SHIFT)
				mem32[t0 + 0] = t1:32
				movi @t1:32, apm4r.DMA_DATA_CP_SYNC | apm4r.DMA_DATA_SRC_DATA | apm4r.DMA_DATA_DST_TC_L2
				mem32[t0 + 4] = t1:32
				mem32[t0 + 8] = cbyte:32
				t1:32 = 0
				mem32[t0 + 12] = t1:32
				mem32[t0 + 16] = dst:32
				t1 := dst
				t1 >>= 32
				mem32[t0 + 20] = t1:32
				mem32[t0 + 24] = chunk:32
				dst += chunk
				rem -= chunk
			end

			// 2. EVENT_WRITE(FLUSH_AND_INV_CB_META, 2 dw) + ACQUIRE_MEM (8 dw) = 10 dwords
			t0 = mem64[st + apm4.AmdPm4Stream.dwords]
			t1 := t0
			t1 += 10
			chunk = mem64[st + apm4.AmdPm4Stream.cap]
			if t1 >u chunk then
				mem64[st + apm4.AmdPm4Stream.dwords] = saved_dw
				res = 0
				goto .done
			end
			mem64[st + apm4.AmdPm4Stream.dwords] = t1
			t0 <<= 2
			t0 += base

			movi @t1:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (0 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_EVENT_WRITE << apm4r.PM4_OPCODE_SHIFT)
			mem32[t0 + 0] = t1:32
			movi @t1:32, ag10r.FLUSH_AND_INV_CB_META | (apm4r.EVENT_INDEX_OTHER << apm4r.EVENT_INDEX_SHIFT)
			mem32[t0 + 4] = t1:32

			movi @t1:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (6 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_ACQUIRE_MEM << apm4r.PM4_OPCODE_SHIFT)
			mem32[t0 + 8] = t1:32
			t1:32 = 0
			mem32[t0 + 12] = t1:32
			movi @t1:32, 0xffffffff
			mem32[t0 + 16] = t1:32
			movi @t1:32, 0x1ff
			mem32[t0 + 20] = t1:32
			t1:32 = 0
			mem32[t0 + 24] = t1:32
			mem32[t0 + 28] = t1:32
			t1:32 = 0xa
			mem32[t0 + 32] = t1:32
			movi @t1:32, apm4r.GCR_GLV_INV | apm4r.GCR_GL1_INV | apm4r.GCR_GL2_WB | apm4r.GCR_GL2_INV
			mem32[t0 + 36] = t1:32

			res = 1
			.done:
		end
		ret
	end

// emit_dcc_enable(arg0=AmdPm4Stream*, arg1=dcc_gpu_va, arg2=clear_word0, arg3=clear_word1) -> ret0=1/0
// Emits 21 dwords configuring GFX10.3 CB_COLOR0 DCC registers for SW_64KB_S tiled color:
//   - CB_COLOR0_DCC_BASE      (0x28c94) = dcc_gpu_va >> 8
//   - CB_COLOR0_DCC_BASE_EXT  (0x28e60) = (dcc_gpu_va >> 40) & 0xff
//   - CB_COLOR0_DCC_CONTROL   (0x28c78) = DCC_CONTROL_DEFAULT
//   - CB_COLOR0_CLEAR_WORD0   (0x28c8c) = clear_word0
//   - CB_COLOR0_CLEAR_WORD1   (0x28c90) = clear_word1
//   - CB_COLOR0_ATTRIB        (0x28c74) = SW_64KB_S (22)
//   - CB_COLOR0_ATTRIB3       (0x28ee0) = CB_ATTRIB3_SW_64KB_S
emit_dcc_enable:
	do
		let st @ abi.arg0, dva @ abi.arg1, cw0 @ abi.arg2, cw1 @ abi.arg3
		let ptr @ abi.s0, t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		frame save abi.s0, align 16
			if st == 0 then
				res = 0
				goto .done
			end
			if dva == 0 then
				res = 0
				goto .done
			end
			t0 := dva
			t0 &= 255
			if t0 ~= 0 then
				res = 0
				goto .done
			end
			t0 = mem64[st + apm4.AmdPm4Stream.dwords]
			t1 := t0
			t1 += 21
			if t1 <u t0 then
				res = 0
				goto .done
			end
			ptr = mem64[st + apm4.AmdPm4Stream.cap]
			if t1 >u ptr then
				res = 0
				goto .done
			end
			ptr = mem64[st + apm4.AmdPm4Stream.base]
			if ptr == 0 then
				res = 0
				goto .done
			end
			mem64[st + apm4.AmdPm4Stream.dwords] = t1
			t0 <<= 2
			ptr += t0

			movi @t0:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_CONTEXT_REG << apm4r.PM4_OPCODE_SHIFT)

			// 1. CB_COLOR0_DCC_BASE = dcc_gpu_va >> 8
			mem32[ptr + 0] = t0:32
			movi @t1:32, (CB_COLOR0_DCC_BASE - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
			mem32[ptr + 4] = t1:32
			t1 := dva
			t1 >>= 8
			mem32[ptr + 8] = t1:32

			// 2. CB_COLOR0_DCC_BASE_EXT = (dcc_gpu_va >> 40) & 0xff
			mem32[ptr + 12] = t0:32
			movi @t1:32, (CB_COLOR0_DCC_BASE_EXT - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
			mem32[ptr + 16] = t1:32
			t1 := dva
			t1 >>= 40
			t1:32 &= 0xff
			mem32[ptr + 20] = t1:32

			// 3. CB_COLOR0_DCC_CONTROL = DCC_CONTROL_DEFAULT
			mem32[ptr + 24] = t0:32
			movi @t1:32, (ag3d.CB_COLOR0_DCC_CONTROL - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
			mem32[ptr + 28] = t1:32
			movi @t1:32, DCC_CONTROL_DEFAULT
			mem32[ptr + 32] = t1:32

			// 4. CB_COLOR0_CLEAR_WORD0 = clear_word0
			mem32[ptr + 36] = t0:32
			movi @t1:32, (CB_COLOR0_CLEAR_WORD0 - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
			mem32[ptr + 40] = t1:32
			mem32[ptr + 44] = cw0:32

			// 5. CB_COLOR0_CLEAR_WORD1 = clear_word1
			mem32[ptr + 48] = t0:32
			movi @t1:32, (CB_COLOR0_CLEAR_WORD1 - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
			mem32[ptr + 52] = t1:32
			mem32[ptr + 56] = cw1:32

			// 6. CB_COLOR0_ATTRIB = SW_64KB_S (22)
			mem32[ptr + 60] = t0:32
			movi @t1:32, (ag3d.CB_COLOR0_ATTRIB - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
			mem32[ptr + 64] = t1:32
			t1:32 = SW_64KB_S
			mem32[ptr + 68] = t1:32

			// 7. CB_COLOR0_ATTRIB3 = CB_ATTRIB3_SW_64KB_S
			mem32[ptr + 72] = t0:32
			movi @t1:32, (ag3d.CB_COLOR0_ATTRIB3 - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
			mem32[ptr + 76] = t1:32
			movi @t1:32, CB_ATTRIB3_SW_64KB_S
			mem32[ptr + 80] = t1:32

			res = 1
			.done:
		end
		ret
	end

// emit_dcc_color_info(arg0=AmdPm4Stream*, arg1=color_info_base) -> ret0=1/0
// Emits CB_COLOR0_INFO (0x28c70) = color_info_base | DCC_ENABLE (1<<28) | FAST_CLEAR (1<<13).
emit_dcc_color_info:
	do
		let st @ abi.arg0, cinfo @ abi.arg1
		let ptr @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		if st == 0 then
			res = 0
			ret
		end
		t0 = mem64[st + apm4.AmdPm4Stream.dwords]
		t1 := t0
		t1 += 3
		if t1 <u t0 then
			res = 0
			ret
		end
		ptr = mem64[st + apm4.AmdPm4Stream.cap]
		if t1 >u ptr then
			res = 0
			ret
		end
		ptr = mem64[st + apm4.AmdPm4Stream.base]
		if ptr == 0 then
			res = 0
			ret
		end
		mem64[st + apm4.AmdPm4Stream.dwords] = t1
		t0 <<= 2
		ptr += t0

		movi @t0:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_CONTEXT_REG << apm4r.PM4_OPCODE_SHIFT)
		mem32[ptr + 0] = t0:32
		movi @t1:32, (ag3d.CB_COLOR0_INFO - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
		mem32[ptr + 4] = t1:32
		t1:32 = cinfo:32
		movi @t0:32, CB_INFO_DCC_FLAGS
		t1:32 |= t0:32
		mem32[ptr + 8] = t1:32

		res = 1
		ret
	end

// emit_dcc_decompress(arg0=AmdPm4Stream*) -> ret0=1/0
// Emits 31 dwords for hardware CB_DCC_DECOMPRESS pass:
//   - CB_COLOR_CONTROL (0x28808) = (CB_DCC_DECOMPRESS << 4) | (ROP3_COPY << 16)
//   - PKT3_DRAW_INDEX_AUTO (3 vertices, fullscreen triangle)
//   - PKT3_EVENT_WRITE (PS_PARTIAL_FLUSH)
//   - PKT3_EVENT_WRITE (FLUSH_AND_INV_CB_META)
//   - PKT3_EVENT_WRITE (CACHE_FLUSH_AND_INV_EVENT)
//   - PKT3_RELEASE_MEM (FLUSH_AND_INV_CB_DATA_TS, GL2 WB + INV)
//   - PKT3_ACQUIRE_MEM (GLM + GLV + GL1 + GL2 WB/INV)
//   - CB_COLOR_CONTROL (0x28808) = (CB_NORMAL << 4) | (ROP3_COPY << 16)
emit_dcc_decompress:
	do
		let st @ abi.arg0
		let ptr @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		if st == 0 then
			res = 0
			ret
		end
		t0 = mem64[st + apm4.AmdPm4Stream.dwords]
		t1 := t0
		t1 += 31
		if t1 <u t0 then
			res = 0
			ret
		end
		ptr = mem64[st + apm4.AmdPm4Stream.cap]
		if t1 >u ptr then
			res = 0
			ret
		end
		ptr = mem64[st + apm4.AmdPm4Stream.base]
		if ptr == 0 then
			res = 0
			ret
		end
		mem64[st + apm4.AmdPm4Stream.dwords] = t1
		t0 <<= 2
		ptr += t0

		// 1. CB_COLOR_CONTROL = CB_DCC_DECOMPRESS(6) | ROP3_COPY(0xcc) (3 dw)
		movi @t0:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_CONTEXT_REG << apm4r.PM4_OPCODE_SHIFT)
		mem32[ptr + 0] = t0:32
		movi @t1:32, (ag3d.CB_COLOR_CONTROL - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
		mem32[ptr + 4] = t1:32
		movi @t1:32, (ag3d.CB_DCC_DECOMPRESS << ag3d.CB_COLOR_CONTROL_MODE_SHIFT) | (ag3d.ROP3_COPY << ag3d.CB_COLOR_CONTROL_ROP3_SHIFT)
		mem32[ptr + 8] = t1:32

		// 2. PKT3_DRAW_INDEX_AUTO(3, DI_SRC_SEL_AUTO_INDEX) (3 dw)
		movi @t1:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_DRAW_INDEX_AUTO << apm4r.PM4_OPCODE_SHIFT)
		mem32[ptr + 12] = t1:32
		t1:32 = 3
		mem32[ptr + 16] = t1:32
		t1:32 = apm4r.DI_SRC_SEL_AUTO_INDEX
		mem32[ptr + 20] = t1:32

		// 3. PKT3_EVENT_WRITE(PS_PARTIAL_FLUSH, EVENT_INDEX_PARTIAL_FLUSH) (2 dw)
		movi @t1:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (0 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_EVENT_WRITE << apm4r.PM4_OPCODE_SHIFT)
		mem32[ptr + 24] = t1:32
		movi @t1:32, ag10r.PS_PARTIAL_FLUSH | (apm4r.EVENT_INDEX_PARTIAL_FLUSH << apm4r.EVENT_INDEX_SHIFT)
		mem32[ptr + 28] = t1:32

		// 4. PKT3_EVENT_WRITE(FLUSH_AND_INV_CB_META, EVENT_INDEX_OTHER) (2 dw)
		movi @t1:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (0 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_EVENT_WRITE << apm4r.PM4_OPCODE_SHIFT)
		mem32[ptr + 32] = t1:32
		movi @t1:32, ag10r.FLUSH_AND_INV_CB_META | (apm4r.EVENT_INDEX_OTHER << apm4r.EVENT_INDEX_SHIFT)
		mem32[ptr + 36] = t1:32

		// 5. PKT3_EVENT_WRITE(CACHE_FLUSH_AND_INV_EVENT, EVENT_INDEX_OTHER) (2 dw, synchronous CB flush)
		movi @t1:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (0 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_EVENT_WRITE << apm4r.PM4_OPCODE_SHIFT)
		mem32[ptr + 40] = t1:32
		movi @t1:32, ag10r.CACHE_FLUSH_AND_INV_EVENT | (apm4r.EVENT_INDEX_OTHER << apm4r.EVENT_INDEX_SHIFT)
		mem32[ptr + 44] = t1:32

		// 6. PKT3_RELEASE_MEM(FLUSH_AND_INV_CB_DATA_TS, EOP_DATA_SEL_DISCARD, GL2 WB+INV) (8 dw)
		movi @t1:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (6 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_RELEASE_MEM << apm4r.PM4_OPCODE_SHIFT)
		mem32[ptr + 48] = t1:32
		movi @t1:32, ag10r.FLUSH_AND_INV_CB_DATA_TS | (apm4r.EVENT_INDEX_EOP << apm4r.EVENT_INDEX_SHIFT) | apm4r.RELEASE_MEM_GL2_WB | apm4r.RELEASE_MEM_GL2_INV
		mem32[ptr + 52] = t1:32
		t1:32 = 0
		mem32[ptr + 56] = t1:32     // data_sel = DISCARD, dst_sel = MEM
		mem32[ptr + 60] = t1:32     // addr_lo = 0
		mem32[ptr + 64] = t1:32     // addr_hi = 0
		mem32[ptr + 68] = t1:32     // data_lo = 0
		mem32[ptr + 72] = t1:32     // data_hi = 0
		mem32[ptr + 76] = t1:32     // int_ctxid = 0

		// 7. PKT3_ACQUIRE_MEM(GCR_GLM_WB | GCR_GLM_INV | GCR_GLV_INV | GCR_GL1_INV | GCR_GL2_WB | GCR_GL2_INV) (8 dw)
		movi @t1:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (6 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_ACQUIRE_MEM << apm4r.PM4_OPCODE_SHIFT)
		mem32[ptr + 80] = t1:32
		t1:32 = 0
		mem32[ptr + 84] = t1:32
		movi @t1:32, 0xffffffff
		mem32[ptr + 88] = t1:32
		movi @t1:32, 0x1ff
		mem32[ptr + 92] = t1:32
		t1:32 = 0
		mem32[ptr + 96] = t1:32
		mem32[ptr + 100] = t1:32
		t1:32 = 0xa
		mem32[ptr + 104] = t1:32
		movi @t1:32, apm4r.GCR_GLM_WB | apm4r.GCR_GLM_INV | apm4r.GCR_GLV_INV | apm4r.GCR_GL1_INV | apm4r.GCR_GL2_WB | apm4r.GCR_GL2_INV
		mem32[ptr + 108] = t1:32

		// 8. Restore CB_COLOR_CONTROL = CB_NORMAL(1) | ROP3_COPY(0xcc) (3 dw)
		mem32[ptr + 112] = t0:32
		movi @t1:32, (ag3d.CB_COLOR_CONTROL - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
		mem32[ptr + 116] = t1:32
		movi @t1:32, (ag3d.CB_NORMAL << ag3d.CB_COLOR_CONTROL_MODE_SHIFT) | (ag3d.ROP3_COPY << ag3d.CB_COLOR_CONTROL_ROP3_SHIFT)
		mem32[ptr + 120] = t1:32

		res = 1
		ret
	end

end
