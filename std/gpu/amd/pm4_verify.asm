// std/gpu/amd/pm4_verify.asm — Layer 1: Portable AMD GFX10.3/11 PM4 Command Processor & Virtual MMU Verifier
// Dependencies: Layer 0 only (pm4_regs.asm, gfx10_regs.asm, gfx10_3d_regs.asm).
// Zero OS/kernel syscalls, zero hidden allocation, 0 bytes emitted on import,
// pin-safe, <= 4 GP args, caller-sized Pm4MmuTable (zero artificial caps), all 6 ABIs.
// Powers both VAPOR offline "Shadow Hardware" fuzzing/ddmin and runtime DEV_FLAG_VALIDATE_PM4 safe mode.

module_version 1, 0, 0

import "pm4_regs.asm" as apm4r
import "gfx10_regs.asm" as ag10r
import "gfx10_3d_regs.asm" as ag3d

// ---- Surface Swizzle Modes (shared by driver_amd.asm, gfx.asm, pm4_verify.asm) ----
SW_LINEAR  = 0
SW_64KB_Z  = 1

// GFX10.3 interleaves Z and stencil base registers (address units of 256 B).
DB_STENCIL_READ_BASE = ag3d.DB_Z_READ_BASE + 4
DB_STENCIL_WRITE_BASE = ag3d.DB_Z_WRITE_BASE + 4
DB_STENCIL_READ_BASE_HI = ag3d.DB_Z_READ_BASE_HI + 4
DB_STENCIL_WRITE_BASE_HI = ag3d.DB_Z_WRITE_BASE_HI + 4
S8_INFO = ag3d.DB_STENCIL_INFO_FORMAT_MASK | (apm4r.ADDR_SW_64KB_Z_X << ag3d.DB_STENCIL_INFO_SW_MODE_SHIFT) | ag3d.DB_STENCIL_INFO_TILE_STENCIL_DISABLE_MASK

// ---- Queue Identifiers (match bt.Queue / gt.GPU_QUEUE_*) ----
QUEUE_GFX     = 0
QUEUE_COMPUTE = 1

// ---- Hardware Single-IB Kernel Limit (Linux amdgpu AMDGPU_IB_MAX_SIZE = 1 MiB) ----
PM4_MAX_IB_BYTES = 1048576

// ---- Deterministic Verifier Status / Error Codes ----
PM4_OK             = 0
PM4_ERR_INVALID    = -1
PM4_ERR_FULL       = -2
PM4_ERR_OVERLAP    = -3
PM4_ERR_NOT_FOUND  = -4
PM4_ERR_IB_SIZE    = -5
PM4_ERR_BAD_HEADER = -6
PM4_ERR_TRUNCATED  = -7
PM4_ERR_BAD_OPCODE = -8
PM4_ERR_RING_VIOL  = -9
PM4_ERR_BAD_REG    = -10
PM4_ERR_PRIV_BIT   = -11
PM4_ERR_MMU_BOUNDS = -12
PM4_ERR_ALIGN      = -13
PM4_ERR_HANG_TRAP  = -14
PM4_ERR_STATE      = -15
PM4_ERR_HAZARD     = -16

// ---- Public Caller-Owned POD Structs (layout=c, zero artificial caps) ----

struct Pm4MmuEntry, layout=c
	base_va: u64    // +0   canonical 48-bit GPU VA
	size: u64       // +8   non-zero mapped byte length
end
assert Pm4MmuEntry.SIZE == 16

struct Pm4MmuTable, layout=c
	entries: u64    // +0   *Pm4MmuEntry (sorted by base_va -> O(log N) binary search)
	count: u32      // +8
	cap: u32        // +12  caller-sized capacity
end
assert Pm4MmuTable.SIZE == 16

struct Pm4VerifyDesc, layout=c
	ib_cpu_va: u64  // +0   host pointer to PM4 u32 stream
	ib_gpu_va: u64  // +8   GPU VA of IB (checked against MMU when != 0)
	ib_bytes: u64   // +16  byte length (must be > 0, 4B-aligned, <= 1 MiB)
	queue: u32      // +24  0 = GFX, 1 = COMPUTE (MEC)
	flags: u32      // +28  reserved (0)
end
assert Pm4VerifyDesc.SIZE == 32

struct Pm4VerifyError, layout=c
	code: i32       // +0   0 = OK, < 0 = PM4_ERR_*
	dword_idx: u32  // +4   offending packet dword offset
	opcode: u32     // +8   offending Type-3 opcode or raw header
	aux: u32        // +12  offending byte register offset / event / count
	bad_va: u64     // +16  offending GPU VA (when applicable)
end
assert Pm4VerifyError.SIZE == 24

// Internal stack-local GFX10.3/11 register shadow file (336 bytes)
struct _Pm4Shadow, layout=c
	// Shader PCs (256B-shifted lo + 8b hi)
	vs_pgm_lo: u32          // +0
	vs_pgm_hi: u32          // +4
	ps_pgm_lo: u32          // +8
	ps_pgm_hi: u32          // +12
	cs_pgm_lo: u32          // +16
	cs_pgm_hi: u32          // +20
	// SPI RSRC3/RSRC2 & Compute thread dimensions
	vs_rsrc3: u32           // +24
	ps_rsrc3: u32           // +28
	ps_rsrc2: u32           // +32
	cs_ntx: u32             // +36
	cs_nty: u32             // +40
	cs_ntz: u32             // +44
	cs_tmpring: u32         // +48
	// Color MRT0..7 & Depth Z32 shadowed context registers
	cb_base: u32[8]         // +52..83
	cb_base_ext: u32[8]     // +84..115
	cb_info: u32[8]         // +116..147
	cb_attrib2: u32[8]      // +148..179
	cb_target_mask: u32     // +180
	cb_shader_mask: u32     // +184
	spi_shader_col_fmt: u32 // +188
	cb_color_ctrl: u32      // +192
	db_z_rd_base: u32       // +196
	db_z_rd_hi: u32         // +200
	db_z_wr_base: u32       // +204
	db_z_wr_hi: u32         // +208
	db_z_info: u32          // +212
	db_depth_ctrl: u32      // +216
	db_depth_size: u32      // +220
	// Draw state machine latches
	num_instances: u32      // +224
	index_bytes: u32        // +228 zero until INDEX_TYPE
	index_mask: u32         // +232 index_bytes - 1
	dirty_cs_pfp: u32       // +236 1 after DISPATCH_DIRECT on GFX until PFP_SYNC_ME
	indirect_base_va: u64   // +240 PKT3_SET_BASE(1)
	index_base_va: u64      // +248 PKT3_INDEX_BASE
	// User-data SGPR shadow files
	vs_ud: u32[16]          // +256..319 (64B)
	ps_ud: u32[12]          // +320..367 (48B)
	cs_ud: u32[8]           // +368..399 (32B; s0..s7 = 4x 64b buf VAs)
	cs_indirect_base_va: u64 // +400 PKT3_SET_BASE(1) with PM4_SHADER_TYPE_COMPUTE
	stencil_read: u32
	stencil_read_hi: u32
	stencil_write: u32
	stencil_write_hi: u32
	db_stencil_info: u32
end
assert ag3d.CB_COLOR0_BASE_EXT - ag3d.CB_COLOR0_BASE == 8 * 0x3c
assert _Pm4Shadow.SIZE == 432
assert _Pm4Shadow.vs_ud == 256
assert _Pm4Shadow.ps_ud == 320
assert _Pm4Shadow.cs_ud == 368

// ============================================================================
// Machine-Checkable Contracts (All 6 ABIs, <= 4 GP Args, Pin-Safe)
// ============================================================================

// hydro: function surface_layout(bpp: u32, sw_mode: u32, width: u32, height: u32): (u64, u64)
contract surface_layout
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function mmu_init(mmu: *Pm4MmuTable, entries: *Pm4MmuEntry, cap: u32): i32
contract mmu_init
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function mmu_map(mmu: *Pm4MmuTable, base_va: u64, size: u64): i32
contract mmu_map
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function mmu_unmap(mmu: *Pm4MmuTable, base_va: u64): i32
contract mmu_unmap
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 48
	stack_net 0
end

// hydro: function mmu_lookup(mmu: *const Pm4MmuTable, va: u64, byte_len: u64, align_mask: u64): u64
contract mmu_lookup
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function verify_ib(mmu: *const Pm4MmuTable, desc: *const Pm4VerifyDesc, out_err: *Pm4VerifyError): i32
contract verify_ib
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 720
	stack_net 0
end

contract _latch_sh_reg
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _latch_ctx_reg
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _check_draw_state
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 160
	stack_net 0
end

contract _check_dispatch_state
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 144
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// surface_layout(bpp: arg0, sw_mode: arg1, width: arg2, height: arg3) -> (pitch: ret0, total_bytes: ret1)
// GFX10.3 linear color (256B pitch) and SW_64KB_Z depth/stencil planes.
surface_layout:
	do
		let bpp @ abi.arg0, sw @ abi.arg1, w @ abi.arg2, h @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
		t0:32 = bpp:32
		if t0:32 == 0 then
			goto .bad
		end
		if t0:32 >u 16 then
			goto .bad
		end
		movi @t0, 16384
		t1:32 = w:32
		if t1:32 == 0 then
			goto .bad
		end
		if t1:32 >u t0:32 then
			goto .bad
		end
		t1:32 = h:32
		if t1:32 == 0 then
			goto .bad
		end
		if t1:32 >u t0:32 then
			goto .bad
		end
		t1:32 = sw:32
		if t1:32 == SW_64KB_Z then
			// S8 has 256x256 texels per 64 KiB tile; Z32 has 128x128.
			if bpp:32 == 1 then
				t0:32 = w:32
				t0 += 255
				t0 &= -256
				t1:32 = h:32
				t1 += 255
				t1 &= -256
				r0 := t0
				r1 := t0
				r1 *= t1
				ret
			end
			t0:32 = w:32
			t0 += 127
			t0 &= -128
			t1:32 = bpp:32
			t0 *= t1                    // pitch = align128(w) * bpp
			t1:32 = h:32
			t1 += 127
			t1 &= -128                  // h_al = align128(h)
			r0 := t0
			r1 := t0
			r1 *= t1
			ret
		end
		if t1:32 == SW_LINEAR then
			// Linear GFX10.3 CB: 256-byte pitch alignment
			t0:32 = w:32
			t1:32 = bpp:32
			t0 *= t1
			t0 += 255
			t0 &= -256                  // pitch = align256(w * bpp)
			t1:32 = h:32
			r0 := t0
			r1 := t0
			r1 *= t1
			ret
		end
		.bad:
		r0 = 0
		r1 = 0
		ret
	end

mmu_init:
	do
		let mmu @ abi.arg0, ents @ abi.arg1, cap @ abi.arg2
		let t0 @ abi.t0, r0 @ abi.ret0
		if mmu == 0 then
			r0 = PM4_ERR_INVALID
			ret
		end
		if cap:32 ~= 0 then
			if ents == 0 then
				r0 = PM4_ERR_INVALID
				ret
			end
		end
		mem64[mmu + Pm4MmuTable.entries] = ents
		t0 = 0
		mem32[mmu + Pm4MmuTable.count] = t0:32
		mem32[mmu + Pm4MmuTable.cap] = cap:32
		r0 = PM4_OK
		ret
	end

// Sorted insert with strict canonical 48-bit VA, overflow-proof end, and zero-overlap enforcement
mmu_map:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let mmu @ abi.s0, bva @ abi.s1, sz @ abi.s2, end_va @ abi.s3, pos @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			if a0 == 0 then
				r0 = PM4_ERR_INVALID
				goto .done
			end
			if a1 == 0 then
				r0 = PM4_ERR_INVALID
				goto .done
			end
			if a2 == 0 then
				r0 = PM4_ERR_INVALID
				goto .done
			end
			mmu := a0
			bva := a1
			sz := a2
			// Overflow-proof end_va + canonical 48-bit GPU VA check
			end_va := bva
			end_va += sz
			if end_va <u bva then
				r0 = PM4_ERR_INVALID
				goto .done
			end
			t0 := end_va
			t0 >>= 48
			if t0 ~= 0 then
				r0 = PM4_ERR_INVALID
				goto .done
			end
			t0:32 = mem32[mmu + Pm4MmuTable.count]
			t1:32 = mem32[mmu + Pm4MmuTable.cap]
			if t0:32 >=u t1:32 then
				r0 = PM4_ERR_FULL
				goto .done
			end
			a0 = mem64[mmu + Pm4MmuTable.entries]
			if a0 == 0 then
				r0 = PM4_ERR_INVALID
				goto .done
			end

			// Find sorted insertion index pos (first entry with base_va >= bva) and check overlaps
			pos = 0
			a1:32 = mem32[mmu + Pm4MmuTable.count]
			.find:
			if pos:32 <u a1:32 then
				t0 := pos
				t0 <<= 4
				t0 += a0
				t1 = mem64[t0 + Pm4MmuEntry.base_va]
				if t1 <u bva then
					// Previous entry must end <= bva (no overlap)
					a2 = mem64[t0 + Pm4MmuEntry.size]
					t1 += a2
					if t1 >u bva then
						r0 = PM4_ERR_OVERLAP
						goto .done
					end
					pos:32 += 1
					goto .find
				end
				// Next entry starts at t1 >= bva; must satisfy end_va <= t1 (no overlap)
				if end_va >u t1 then
					r0 = PM4_ERR_OVERLAP
					goto .done
				end
			end

			// Shift entries [pos..count) right by 1
			a2 := a1
			.shift:
			if a2:32 >u pos:32 then
				t0 := a2
				t0 -= 1
				t0 <<= 4
				t0 += a0
				t1 = mem64[t0 + Pm4MmuEntry.base_va]
				mem64[t0 + 16 + Pm4MmuEntry.base_va] = t1
				t1 = mem64[t0 + Pm4MmuEntry.size]
				mem64[t0 + 16 + Pm4MmuEntry.size] = t1
				a2:32 -= 1
				goto .shift
			end

			t0 := pos
			t0 <<= 4
			t0 += a0
			mem64[t0 + Pm4MmuEntry.base_va] = bva
			mem64[t0 + Pm4MmuEntry.size] = sz
			a1:32 += 1
			mem32[mmu + Pm4MmuTable.count] = a1:32
			r0 = PM4_OK
			.done:
		end
		ret
	end

mmu_unmap:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let mmu @ abi.s0, bva @ abi.s1, ents @ abi.s2, cnt @ abi.s3, idx @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			if a0 == 0 then
				r0 = PM4_ERR_INVALID
				goto .done
			end
			mmu := a0
			bva := a1
			ents = mem64[mmu + Pm4MmuTable.entries]
			cnt:32 = mem32[mmu + Pm4MmuTable.count]
			if ents == 0 then
				r0 = PM4_ERR_NOT_FOUND
				goto .done
			end
			if cnt:32 == 0 then
				r0 = PM4_ERR_NOT_FOUND
				goto .done
			end

			// Binary search for exact base_va
			a0 = 0                      // lo
			a1 := cnt                   // hi
			.bs:
			if a0:32 >=u a1:32 then
				r0 = PM4_ERR_NOT_FOUND
				goto .done
			end
			idx := a0
			idx += a1
			idx >>= 1
			t0 := idx
			t0 <<= 4
			t0 += ents
			t1 = mem64[t0 + Pm4MmuEntry.base_va]
			if t1 == bva then
				goto .found
			end
			if t1 <u bva then
				a0 := idx
				a0:32 += 1
				goto .bs
			end
			a1 := idx
			goto .bs

			.found:
			cnt:32 -= 1
			.shl:
			if idx:32 <u cnt:32 then
				t0 := idx
				t0 <<= 4
				t0 += ents
				t1 = mem64[t0 + 16 + Pm4MmuEntry.base_va]
				mem64[t0 + Pm4MmuEntry.base_va] = t1
				t1 = mem64[t0 + 16 + Pm4MmuEntry.size]
				mem64[t0 + Pm4MmuEntry.size] = t1
				idx:32 += 1
				goto .shl
			end
			mem32[mmu + Pm4MmuTable.count] = cnt:32
			r0 = PM4_OK
			.done:
		end
		ret
	end

// O(log N) overflow-proof MMU lookup: returns remaining BO bytes from `va` (>= byte_len) or 0 on fault
mmu_lookup:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let ents @ abi.s0, va @ abi.s1, blen @ abi.s2, lo @ abi.s3, hi @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			if a0 == 0 then
				r0 = 0
				goto .done
			end
			if a1 == 0 then
				r0 = 0
				goto .done
			end
			// Canonical 48-bit GPU VA & alignment check
			t0 := a1
			t0 >>= 48
			if t0 ~= 0 then
				r0 = 0
				goto .done
			end
			t0 := a1
			t0 &= a3
			if t0 ~= 0 then
				r0 = 0
				goto .done
			end
			ents = mem64[a0 + Pm4MmuTable.entries]
			hi:32 = mem32[a0 + Pm4MmuTable.count]
			if ents == 0 then
				r0 = 0
				goto .done
			end
			if hi:32 == 0 then
				r0 = 0
				goto .done
			end
			va := a1
			blen := a2

			// Upper-bound binary search: find first entry with base_va > va
			lo = 0
			.bs:
			if lo:32 <u hi:32 then
				t0 := lo
				t0 += hi
				t0 >>= 1
				t1 := t0
				t1 <<= 4
				t1 += ents
				r0 = mem64[t1 + Pm4MmuEntry.base_va]
				if r0 <=u va then
					lo := t0
					lo:32 += 1
				else
					hi := t0
				end
				goto .bs
			end

			if lo:32 == 0 then
				r0 = 0
				goto .done
			end
			lo:32 -= 1
			t0 := lo
			t0 <<= 4
			t0 += ents
			t1 = mem64[t0 + Pm4MmuEntry.base_va]
			r0 = mem64[t0 + Pm4MmuEntry.size]
			// Overflow-proof range check: offset = va - base_va; check offset < size && blen <= size - offset
			t0 := va
			t0 -= t1                    // offset >= 0 (since base_va <= va)
			if t0 >=u r0 then
				r0 = 0
				goto .done
			end
			r0 -= t0                    // rem = size - offset (> 0)
			if blen >u r0 then
				r0 = 0
				goto .done
			end
			.done:
		end
		ret
	end

// Internal helper: latch one SH register write & reject privileged/trap/scratch bits
// _latch_sh_reg(sh: arg0, byte_reg: arg1, val: arg2) -> PM4_OK or PM4_ERR_PRIV_BIT
_latch_sh_reg:
	do
		let sh @ abi.arg0, reg @ abi.arg1, val @ abi.arg2, idx @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		t0:32 = reg:32

		// VS shader PGM & RSRC1..3
		movi @t1, ag3d.SPI_SHADER_PGM_LO_VS
		if t0:32 == t1:32 then
			mem32[sh + _Pm4Shadow.vs_pgm_lo] = val:32
			goto .ok
		end
		movi @t1, ag3d.SPI_SHADER_PGM_HI_VS
		if t0:32 == t1:32 then
			mem32[sh + _Pm4Shadow.vs_pgm_hi] = val:32
			goto .ok
		end
		movi @t1, ag3d.SPI_SHADER_PGM_RSRC1_VS
		if t0:32 == t1:32 then
			t1:32 = val:32
			movi @idx, ag3d.SPI_SHADER_PGM_RSRC1_VS_PRIV_MASK
			t1:32 &= idx:32
			if t1:32 ~= 0 then
				r0 = PM4_ERR_PRIV_BIT
				ret
			end
			goto .ok
		end
		movi @t1, ag3d.SPI_SHADER_PGM_RSRC2_VS
		if t0:32 == t1:32 then
			t1:32 = val:32
			movi @idx, ag3d.SPI_SHADER_PGM_RSRC2_VS_TRAP_PRESENT_MASK | ag3d.SPI_SHADER_PGM_RSRC2_VS_SCRATCH_EN_MASK
			t1:32 &= idx:32
			if t1:32 ~= 0 then
				r0 = PM4_ERR_PRIV_BIT
				ret
			end
			goto .ok
		end
		movi @t1, ag3d.SPI_SHADER_PGM_RSRC3_VS
		if t0:32 == t1:32 then
			mem32[sh + _Pm4Shadow.vs_rsrc3] = val:32
			goto .ok
		end

		// PS shader PGM & RSRC1..3
		movi @t1, ag3d.SPI_SHADER_PGM_LO_PS
		if t0:32 == t1:32 then
			mem32[sh + _Pm4Shadow.ps_pgm_lo] = val:32
			goto .ok
		end
		movi @t1, ag3d.SPI_SHADER_PGM_HI_PS
		if t0:32 == t1:32 then
			mem32[sh + _Pm4Shadow.ps_pgm_hi] = val:32
			goto .ok
		end
		movi @t1, ag3d.SPI_SHADER_PGM_RSRC1_PS
		if t0:32 == t1:32 then
			t1:32 = val:32
			movi @idx, ag3d.SPI_SHADER_PGM_RSRC1_PS_PRIV_MASK
			t1:32 &= idx:32
			if t1:32 ~= 0 then
				r0 = PM4_ERR_PRIV_BIT
				ret
			end
			goto .ok
		end
		movi @t1, ag3d.SPI_SHADER_PGM_RSRC2_PS
		if t0:32 == t1:32 then
			mem32[sh + _Pm4Shadow.ps_rsrc2] = val:32
			t1:32 = val:32
			movi @idx, ag3d.SPI_SHADER_PGM_RSRC2_PS_TRAP_PRESENT_MASK | ag3d.SPI_SHADER_PGM_RSRC2_PS_SCRATCH_EN_MASK
			t1:32 &= idx:32
			if t1:32 ~= 0 then
				r0 = PM4_ERR_PRIV_BIT
				ret
			end
			goto .ok
		end
		movi @t1, ag3d.SPI_SHADER_PGM_RSRC3_PS
		if t0:32 == t1:32 then
			mem32[sh + _Pm4Shadow.ps_rsrc3] = val:32
			goto .ok
		end

		// Compute PGM, RSRC1..2, NUM_THREAD_X/Y/Z, TMPRING_SIZE
		movi @t1, ag10r.COMPUTE_PGM_LO
		if t0:32 == t1:32 then
			mem32[sh + _Pm4Shadow.cs_pgm_lo] = val:32
			goto .ok
		end
		movi @t1, ag10r.COMPUTE_PGM_HI
		if t0:32 == t1:32 then
			mem32[sh + _Pm4Shadow.cs_pgm_hi] = val:32
			goto .ok
		end
		movi @t1, ag10r.COMPUTE_PGM_RSRC1
		if t0:32 == t1:32 then
			t1:32 = val:32
			movi @idx, ag10r.COMPUTE_PGM_RSRC1_PRIV_MASK
			t1:32 &= idx:32
			if t1:32 ~= 0 then
				r0 = PM4_ERR_PRIV_BIT
				ret
			end
			goto .ok
		end
		movi @t1, ag10r.COMPUTE_PGM_RSRC2
		if t0:32 == t1:32 then
			t1:32 = val:32
			t1:32 &= ag10r.COMPUTE_PGM_RSRC2_TRAP_PRESENT_MASK
			if t1:32 ~= 0 then
				r0 = PM4_ERR_PRIV_BIT
				ret
			end
			t1:32 = val:32
			t1:32 &= ag10r.COMPUTE_PGM_RSRC2_SCRATCH_EN_MASK
			if t1:32 ~= 0 then
				idx:32 = mem32[sh + _Pm4Shadow.cs_tmpring]
				if idx:32 == 0 then
					r0 = PM4_ERR_PRIV_BIT
					ret
				end
			end
			goto .ok
		end
		movi @t1, ag10r.COMPUTE_TMPRING_SIZE
		if t0:32 == t1:32 then
			mem32[sh + _Pm4Shadow.cs_tmpring] = val:32
			goto .ok
		end
		movi @t1, ag10r.COMPUTE_NUM_THREAD_X
		if t0:32 == t1:32 then
			mem32[sh + _Pm4Shadow.cs_ntx] = val:32
			goto .ok
		end
		movi @t1, ag10r.COMPUTE_NUM_THREAD_Y
		if t0:32 == t1:32 then
			mem32[sh + _Pm4Shadow.cs_nty] = val:32
			goto .ok
		end
		movi @t1, ag10r.COMPUTE_NUM_THREAD_Z
		if t0:32 == t1:32 then
			mem32[sh + _Pm4Shadow.cs_ntz] = val:32
			goto .ok
		end

		// VS USER_DATA_0..15 (0xb130..0xb16c)
		movi @t1, ag3d.SPI_SHADER_USER_DATA_VS_0
		if t0:32 >=u t1:32 then
			movi @idx, ag3d.SPI_SHADER_USER_DATA_VS_0 + 64
			if t0:32 <u idx:32 then
				t0:32 -= t1:32
				idx := sh
				idx += _Pm4Shadow.vs_ud
				mem32[idx + t0] = val:32
				goto .ok
			end
		end

		// PS USER_DATA_0..11 (0xb030..0xb05c)
		movi @t1, ag3d.SPI_SHADER_USER_DATA_PS_0
		if t0:32 >=u t1:32 then
			movi @idx, ag3d.SPI_SHADER_USER_DATA_PS_0 + 48
			if t0:32 <u idx:32 then
				t0:32 -= t1:32
				idx := sh
				idx += _Pm4Shadow.ps_ud
				mem32[idx + t0] = val:32
				goto .ok
			end
		end

		// COMPUTE USER_DATA_0..7 (0xb900..0xb91c = 4x 64-bit buffer VAs; s8..s15 are scalar push constants!)
		movi @t1, ag10r.COMPUTE_USER_DATA_0
		if t0:32 >=u t1:32 then
			movi @idx, ag10r.COMPUTE_USER_DATA_0 + 32
			if t0:32 <u idx:32 then
				t0:32 -= t1:32
				idx := sh
				idx += _Pm4Shadow.cs_ud
				mem32[idx + t0] = val:32
				goto .ok
			end
		end
		.ok:
		r0 = PM4_OK
		ret
	end

// Internal helper: latch one context register write
_latch_ctx_reg:
	do
		let sh @ abi.arg0, reg @ abi.arg1, val @ abi.arg2, idx @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		t0:32 = reg:32

		// CB_COLOR0..7 interleave BASE and INFO with a 0x3c stride.
		movi @t1, ag3d.CB_COLOR0_BASE
		if t0:32 >=u t1:32 then
			movi @idx, ag3d.CB_COLOR0_BASE_EXT
			if t0:32 <u idx:32 then
				t0:32 -= t1:32
				idx := sh
				while t0:32 >=u 0x3c do
					t0:32 -= 0x3c
					idx += 4
				end
				if t0:32 == 0 then
					mem32[idx + _Pm4Shadow.cb_base] = val:32
				elseif t0:32 == (ag3d.CB_COLOR0_INFO - ag3d.CB_COLOR0_BASE) then
					mem32[idx + _Pm4Shadow.cb_info] = val:32
				end
				goto .ok
			end
		end

		// CB_COLOR{0..7}_BASE_EXT (0x28e40 + i*4)
		movi @t1, ag3d.CB_COLOR0_BASE_EXT
		if t0:32 >=u t1:32 then
			movi @idx, ag3d.CB_COLOR0_BASE_EXT + 32
			if t0:32 <u idx:32 then
				t0:32 -= t1:32
				idx := sh
				idx += _Pm4Shadow.cb_base_ext
				mem32[idx + t0] = val:32
				goto .ok
			end
		end

		// CB_COLOR{0..7}_ATTRIB2 (0x28ec0 + i*4)
		movi @t1, ag3d.CB_COLOR0_ATTRIB2
		if t0:32 >=u t1:32 then
			movi @idx, ag3d.CB_COLOR0_ATTRIB2 + 32
			if t0:32 <u idx:32 then
				t0:32 -= t1:32
				idx := sh
				idx += _Pm4Shadow.cb_attrib2
				mem32[idx + t0] = val:32
				goto .ok
			end
		end

		movi @t1, ag3d.CB_TARGET_MASK
		if t0:32 == t1:32 then
			mem32[sh + _Pm4Shadow.cb_target_mask] = val:32
			goto .ok
		end
		movi @t1, ag3d.CB_SHADER_MASK
		if t0:32 == t1:32 then
			mem32[sh + _Pm4Shadow.cb_shader_mask] = val:32
			goto .ok
		end
		movi @t1, ag3d.SPI_SHADER_COL_FORMAT
		if t0:32 == t1:32 then
			mem32[sh + _Pm4Shadow.spi_shader_col_fmt] = val:32
			goto .ok
		end
		movi @t1, ag3d.CB_COLOR_CONTROL
		if t0:32 == t1:32 then
			mem32[sh + _Pm4Shadow.cb_color_ctrl] = val:32
			goto .ok
		end
		movi @t1, ag3d.DB_Z_READ_BASE
		if t0:32 == t1:32 then
			mem32[sh + _Pm4Shadow.db_z_rd_base] = val:32
			goto .ok
		end
		movi @t1, ag3d.DB_Z_READ_BASE_HI
		if t0:32 == t1:32 then
			mem32[sh + _Pm4Shadow.db_z_rd_hi] = val:32
			goto .ok
		end
		movi @t1, ag3d.DB_Z_WRITE_BASE
		if t0:32 == t1:32 then
			mem32[sh + _Pm4Shadow.db_z_wr_base] = val:32
			goto .ok
		end
		movi @t1, ag3d.DB_Z_WRITE_BASE_HI
		if t0:32 == t1:32 then
			mem32[sh + _Pm4Shadow.db_z_wr_hi] = val:32
			goto .ok
		end
		movi @t1, ag3d.DB_STENCIL_INFO
		if t0:32 == t1:32 then
			mem32[sh + _Pm4Shadow.db_stencil_info] = val:32
			goto .ok
		end
		movi @t1, DB_STENCIL_READ_BASE
		if t0:32 == t1:32 then
			mem32[sh + _Pm4Shadow.stencil_read] = val:32
			goto .ok
		end
		movi @t1, DB_STENCIL_READ_BASE_HI
		if t0:32 == t1:32 then
			mem32[sh + _Pm4Shadow.stencil_read_hi] = val:32
			goto .ok
		end
		movi @t1, DB_STENCIL_WRITE_BASE
		if t0:32 == t1:32 then
			mem32[sh + _Pm4Shadow.stencil_write] = val:32
			goto .ok
		end
		movi @t1, DB_STENCIL_WRITE_BASE_HI
		if t0:32 == t1:32 then
			mem32[sh + _Pm4Shadow.stencil_write_hi] = val:32
			goto .ok
		end
		movi @t1, ag3d.DB_Z_INFO
		if t0:32 == t1:32 then
			mem32[sh + _Pm4Shadow.db_z_info] = val:32
			goto .ok
		end
		movi @t1, ag3d.DB_DEPTH_CONTROL
		if t0:32 == t1:32 then
			mem32[sh + _Pm4Shadow.db_depth_ctrl] = val:32
			goto .ok
		end
		movi @t1, ag3d.DB_DEPTH_SIZE_XY
		if t0:32 == t1:32 then
			mem32[sh + _Pm4Shadow.db_depth_size] = val:32
			goto .ok
		end
		.ok:
		r0 = PM4_OK
		ret
	end

// Validate shadowed GFX state at Draw time: VS/PS PCs, CU_EN != 0, NUM_INSTANCES > 0,
// CB0 & DB_Z targets (using shared surface_layout!), and VS/PS USER_DATA GPU VAs.
// _check_draw_state(mmu: arg0, sh: arg1, is_indirect: arg2, bad_va_out: arg3) -> PM4_OK or PM4_ERR_*
_check_draw_state:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let mmu @ abi.s0, sh @ abi.s1, is_ind @ abi.s2, bva_p @ abi.s3, va @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp_len: u64, mrt_i: u32, tmask: u32), align 16
			mmu := a0
			sh := a1
			is_ind:32 = a2:32
			bva_p := a3
			t0 = 0
			mem64[bva_p] = t0

			// 1. Hang traps: NUM_INSTANCES > 0 and SPI_SHADER_PGM_RSRC3_{VS,PS}.CU_EN != 0
			t0:32 = mem32[sh + _Pm4Shadow.num_instances]
			if t0:32 == 0 then
				r0 = PM4_ERR_STATE
				goto .done
			end
			t0:32 = mem32[sh + _Pm4Shadow.vs_rsrc3]
			movi @t1, 0xffff
			t0:32 &= t1:32
			if t0:32 == 0 then
				r0 = PM4_ERR_HANG_TRAP
				goto .done
			end
			t0:32 = mem32[sh + _Pm4Shadow.ps_rsrc3]
			t0:32 &= t1:32
			if t0:32 == 0 then
				r0 = PM4_ERR_HANG_TRAP
				goto .done
			end

			// 2. VS & PS shader PCs (256B-shifted lo + 8b hi)
			t0:32 = mem32[sh + _Pm4Shadow.vs_pgm_hi]
			if t0:32 >u 0xff then
				r0 = PM4_ERR_MMU_BOUNDS
				goto .done
			end
			va = mem32[sh + _Pm4Shadow.vs_pgm_lo]
			va <<= 8
			t1 := t0
			t1 <<= 40
			va |= t1
			a0 := mmu
			a1 := va
			a2 = 4
			a3 = 0xff
			invoke mmu_lookup
			if r0 == 0 then
				mem64[bva_p] = va
				r0 = PM4_ERR_MMU_BOUNDS
				goto .done
			end

			t0:32 = mem32[sh + _Pm4Shadow.ps_pgm_hi]
			if t0:32 >u 0xff then
				r0 = PM4_ERR_MMU_BOUNDS
				goto .done
			end
			va = mem32[sh + _Pm4Shadow.ps_pgm_lo]
			va <<= 8
			t1 := t0
			t1 <<= 40
			va |= t1
			a0 := mmu
			a1 := va
			a2 = 4
			a3 = 0xff
			invoke mmu_lookup
			if r0 == 0 then
				mem64[bva_p] = va
				r0 = PM4_ERR_MMU_BOUNDS
				goto .done
			end

			// 3. Color MRT0..7 (only enabled targets; skips depth-only passes!)
			t0:32 = mem32[sh + _Pm4Shadow.cb_color_ctrl]
			t0:32 >>= 4
			t0:32 &= 7
			if t0:32 ~= 0 then
				t0:32 = mem32[sh + _Pm4Shadow.cb_target_mask]
				mem32[stack + frame.tmask] = t0:32
				t0 = 0
				mem32[stack + frame.mrt_i] = t0:32
				.cb_mrt_lp:
				t0:32 = mem32[stack + frame.mrt_i]
				if t0:32 <u 8 then
					t1:32 = mem32[stack + frame.tmask]
					t1:32 &= 0xf
					if t1:32 ~= 0 then
						// Reject unmapped DCC_ENABLE or FAST_CLEAR metadata
						a0 := t0
						a0 <<= 2
						a1 := sh
						a1 += _Pm4Shadow.cb_info
						t0:32 = mem32[a1 + a0]
						movi @t1, ag3d.CB_COLOR0_INFO_DCC_ENABLE_MASK | ag3d.CB_COLOR0_INFO_FAST_CLEAR_MASK
						t1:32 &= t0:32
						if t1:32 ~= 0 then
							r0 = PM4_ERR_STATE
							goto .done
						end
						// Dual-source blend feeds CB0 via MRT1 with CB_COLOR1_INFO == 0 and DISABLE_DUAL_QUAD set.
						t1:32 = mem32[stack + frame.mrt_i]
						if t1:32 == 1 then
							if t0:32 == 0 then
								t1:32 = mem32[sh + _Pm4Shadow.cb_color_ctrl]
								t1:32 &= ag3d.CB_COLOR_CONTROL_DISABLE_DUAL_QUAD_MASK
								if t1:32 ~= 0 then
									goto .cb_mrt_nx
								end
							end
						end
						a1 := sh
						a1 += _Pm4Shadow.cb_base_ext
						t1:32 = mem32[a1 + a0]
						if t1:32 >u 0xff then
							r0 = PM4_ERR_MMU_BOUNDS
							goto .done
						end
						a1 := sh
						a1 += _Pm4Shadow.cb_base
						va = mem32[a1 + a0]
						va <<= 8
						t1 <<= 40
						va |= t1
						// Determine Bpp from CB_COLOR{i}_INFO.FORMAT (bits 6:2)
						t0:32 >>= 2
						t0:32 &= 0x1f
						a1 := sh
						a1 += _Pm4Shadow.cb_attrib2
						t1:32 = mem32[a1 + a0]
						a0 = 4
						if t0:32 == 0xc then
							a0 = 8
						elseif t0:32 == 0xe then
							a0 = 16
						elseif t0:32 == 1 then
							a0 = 1
						end
						a1 = SW_LINEAR
						t0:32 = t1:32
						a2:32 = t0:32
						a2:32 >>= 14
						movi @t1, 0x3fff
						a2:32 &= t1:32
						a2:32 += 1
						a3:32 = t0:32
						a3:32 &= t1:32
						a3:32 += 1
						invoke surface_layout
						if r1 == 0 then
							r0 = PM4_ERR_STATE
							goto .done
						end
						a2 := r1
						a0 := mmu
						a1 := va
						a3 = 0xff
						invoke mmu_lookup
						if r0 == 0 then
							mem64[bva_p] = va
							r0 = PM4_ERR_MMU_BOUNDS
							goto .done
						end
					end
					.cb_mrt_nx:
					t0:32 = mem32[stack + frame.tmask]
					t0:32 >>= 4
					mem32[stack + frame.tmask] = t0:32
					t0:32 = mem32[stack + frame.mrt_i]
					t0:32 += 1
					mem32[stack + frame.mrt_i] = t0:32
					goto .cb_mrt_lp
				end
			end

			// Stencil must use the uncompressed companion plane of a Z32 target.
			t0:32 = mem32[sh + _Pm4Shadow.db_depth_ctrl]
			t0:32 &= ag3d.DB_DEPTH_CONTROL_STENCIL_ENABLE_MASK
			t1:32 = mem32[sh + _Pm4Shadow.db_stencil_info]
			if t0:32 ~= 0 then
				r0 = PM4_ERR_STATE
				movi @t0:32, S8_INFO
				if t1:32 ~= t0:32 then
					goto .done
				end
				t0:32 = mem32[sh + _Pm4Shadow.db_z_info]
				t0:32 &= 3
				if t0:32 ~= ag3d.Z_32_FLOAT then
					goto .done
				end
			elseif t1:32 ~= 0 then
				r0 = PM4_ERR_STATE
				goto .done
			end
			// 4. Depth Z32 target (only when Z_ENABLE or DB_Z_INFO.FORMAT != 0)
			t0:32 = mem32[sh + _Pm4Shadow.db_depth_ctrl]
			t0:32 &= ag3d.DB_DEPTH_CONTROL_Z_ENABLE_MASK
			t1:32 = mem32[sh + _Pm4Shadow.db_z_info]
			t1:32 &= 3
			t0:32 |= t1:32
			if t0:32 ~= 0 then
				// Reject unmapped HTILE (TILE_SURFACE_ENABLE bit 29)
				t0:32 = mem32[sh + _Pm4Shadow.db_z_info]
				movi @t1, 0x20000000
				t0:32 &= t1:32
				if t0:32 ~= 0 then
					r0 = PM4_ERR_STATE
					goto .done
				end
				t0:32 = mem32[sh + _Pm4Shadow.db_depth_size]
				movi @t1, 0x3fff
				a2:32 = t0:32
				a2:32 &= t1:32
				a2:32 += 1
				a3:32 = t0:32
				a3:32 >>= 16
				a3:32 &= t1:32
				a3:32 += 1
				a0 = 4
				a1 = SW_64KB_Z
				invoke surface_layout
				if r1 == 0 then
					r0 = PM4_ERR_STATE
					goto .done
				end
				mem64[stack + frame.tmp_len] = r1

				// Check DB_Z_READ_BASE (64 KiB aligned!)
				t1:32 = mem32[sh + _Pm4Shadow.db_z_rd_hi]
				if t1:32 >u 0xff then
					r0 = PM4_ERR_MMU_BOUNDS
					goto .done
				end
				va = mem32[sh + _Pm4Shadow.db_z_rd_base]
				va <<= 8
				t1 <<= 40
				va |= t1
				a0 := mmu
				a1 := va
				a2 = mem64[stack + frame.tmp_len]
				movi @a3, 0xffff
				invoke mmu_lookup
				if r0 == 0 then
					mem64[bva_p] = va
					r0 = PM4_ERR_MMU_BOUNDS
					goto .done
				end

				// Check DB_Z_WRITE_BASE (64 KiB aligned!)
				t1:32 = mem32[sh + _Pm4Shadow.db_z_wr_hi]
				if t1:32 >u 0xff then
					r0 = PM4_ERR_MMU_BOUNDS
					goto .done
				end
				va = mem32[sh + _Pm4Shadow.db_z_wr_base]
				va <<= 8
				t1 <<= 40
				va |= t1
				a0 := mmu
				a1 := va
				a2 = mem64[stack + frame.tmp_len]
				movi @a3, 0xffff
				invoke mmu_lookup
				if r0 == 0 then
					mem64[bva_p] = va
					r0 = PM4_ERR_MMU_BOUNDS
					goto .done
				end
				t0:32 = mem32[sh + _Pm4Shadow.db_stencil_info]
				if t0:32 ~= 0 then
					t0 = mem64[stack + frame.tmp_len]
					va += t0
					t0 = va
					t0 >>= 8
					r0 = PM4_ERR_MMU_BOUNDS
					t1 = mem64[sh + _Pm4Shadow.stencil_read]
					if t0 == t1 then
						t1 = mem64[sh + _Pm4Shadow.stencil_write]
					end
					if t0 ~= t1 then
						t1 <<= 8
						mem64[bva_p] = t1
						goto .done
					end
					a2:32 = mem32[sh + _Pm4Shadow.db_depth_size]
					a3:32 = a2:32
					a3:32 >>= 16
					movi @t1, 0x3fff
					a2:32 &= t1:32
					a3:32 &= t1:32
					a2 += 1
					a3 += 1
					a0 = 1
					a1 = SW_64KB_Z
					invoke surface_layout
					a2 := r1
					a0 := mmu
					a1 := va
					movi @a3, 0xffff
					invoke mmu_lookup
					if r0 == 0 then
						mem64[bva_p] = va
						r0 = PM4_ERR_MMU_BOUNDS
						goto .done
					end
				end
			end

			// 5. VS USER_DATA: s[0:1]=vb_va (mandatory!), s2=stride (>=16), s[4:5]=vs_unif_va (opt),
			//    s[6:7]=tex_table (direct draws only), s[8:15]=vs_buf[0..3] (opt)
			va = mem64[sh + _Pm4Shadow.vs_ud + 0]
			t0:32 = mem32[sh + _Pm4Shadow.vs_ud + 8]
			if t0:32 <u 16 then
				r0 = PM4_ERR_STATE
				goto .done
			end
			a0 := mmu
			a1 := va
			a2 = 4
			a3 = 3
			invoke mmu_lookup
			if r0 == 0 then
				mem64[bva_p] = va
				r0 = PM4_ERR_MMU_BOUNDS
				goto .done
			end

			va = mem64[sh + _Pm4Shadow.vs_ud + 16]
			if va ~= 0 then
				a0 := mmu
				a1 := va
				a2 = 4
				a3 = 3
				invoke mmu_lookup
				if r0 == 0 then
					mem64[bva_p] = va
					r0 = PM4_ERR_MMU_BOUNDS
					goto .done
				end
			end

			if is_ind:32 == 0 then
				va = mem64[sh + _Pm4Shadow.vs_ud + 24]
				if va ~= 0 then
					a0 := mmu
					a1 := va
					a2 = 48
					a3 = 15
					invoke mmu_lookup
					if r0 == 0 then
						mem64[bva_p] = va
						r0 = PM4_ERR_MMU_BOUNDS
						goto .done
					end
				end
			end

			// Check optional vs_buf[0..3] (vs_ud + 32, 40, 48, 56)
			t0 = 32
			mem64[stack + frame.tmp_len] = t0
			.vs_blp:
			t0 = mem64[stack + frame.tmp_len]
			if t0 <u 64 then
				t1 := sh
				t1 += _Pm4Shadow.vs_ud
				va = mem64[t1 + t0]
				if va ~= 0 then
					a0 := mmu
					a1 := va
					a2 = 4
					a3 = 3
					invoke mmu_lookup
					if r0 == 0 then
						mem64[bva_p] = va
						r0 = PM4_ERR_MMU_BOUNDS
						goto .done
					end
				end
				t0 = mem64[stack + frame.tmp_len]
				t0 += 8
				mem64[stack + frame.tmp_len] = t0
				goto .vs_blp
			end

			// 6. PS USER_DATA: s[0:1]=tex_table_va (opt, 48B 16B-aligned), s[2:3]=buf0, s[4:5]=fs_unif_va
			va = mem64[sh + _Pm4Shadow.ps_ud + 0]
			if va ~= 0 then
				a0 := mmu
				a1 := va
				a2 = 48
				a3 = 15
				invoke mmu_lookup
				if r0 == 0 then
					mem64[bva_p] = va
					r0 = PM4_ERR_MMU_BOUNDS
					goto .done
				end
			end
			// Check PS s[2:3], s[4:5], and s[6:11] when USER_SGPR > 6
			t0:32 = mem32[sh + _Pm4Shadow.ps_rsrc2]
			t0:32 >>= 1
			t0:32 &= 0x1f
			t1 = 24
			if t0:32 >u 6 then
				t1 = 48
			end
			is_ind := t1
			t0 = 8
			mem64[stack + frame.tmp_len] = t0
			.ps_blp:
			t0 = mem64[stack + frame.tmp_len]
			if t0 <u is_ind then
				t1 := sh
				t1 += _Pm4Shadow.ps_ud
				va = mem64[t1 + t0]
				if va ~= 0 then
					a0 := mmu
					a1 := va
					a2 = 4
					a3 = 3
					invoke mmu_lookup
					if r0 == 0 then
						mem64[bva_p] = va
						r0 = PM4_ERR_MMU_BOUNDS
						goto .done
					end
				end
				t0 = mem64[stack + frame.tmp_len]
				t0 += 8
				mem64[stack + frame.tmp_len] = t0
				goto .ps_blp
			end

			r0 = PM4_OK
			.done:
		end
		ret
	end

// Validate shadowed Compute state at DISPATCH_DIRECT: CS PC, workgroup dims 1..1024, s[0:7] buf VAs
_check_dispatch_state:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let mmu @ abi.s0, sh @ abi.s1, bva_p @ abi.s2, va @ abi.s3, off @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			mmu := a0
			sh := a1
			bva_p := a2
			t0 = 0
			mem64[bva_p] = t0

			// 1. Workgroup size 1..1024 (0 hangs SPI/MEC!)
			movi @t1, 0xffff
			t0:32 = mem32[sh + _Pm4Shadow.cs_ntx]
			t0:32 &= t1:32
			if t0:32 == 0 then
				r0 = PM4_ERR_HANG_TRAP
				goto .done
			end
			off := t0
			t0:32 = mem32[sh + _Pm4Shadow.cs_nty]
			t0:32 &= t1:32
			if t0:32 == 0 then
				r0 = PM4_ERR_HANG_TRAP
				goto .done
			end
			off *= t0
			t0:32 = mem32[sh + _Pm4Shadow.cs_ntz]
			t0:32 &= t1:32
			if t0:32 == 0 then
				r0 = PM4_ERR_HANG_TRAP
				goto .done
			end
			off *= t0
			if off >u 1024 then
				r0 = PM4_ERR_HANG_TRAP
				goto .done
			end

			// 2. Compute shader PC (256B-shifted lo + 8b hi)
			t0:32 = mem32[sh + _Pm4Shadow.cs_pgm_hi]
			if t0:32 >u 0xff then
				r0 = PM4_ERR_MMU_BOUNDS
				goto .done
			end
			va = mem32[sh + _Pm4Shadow.cs_pgm_lo]
			va <<= 8
			t1 := t0
			t1 <<= 40
			va |= t1
			a0 := mmu
			a1 := va
			a2 = 4
			a3 = 0xff
			invoke mmu_lookup
			if r0 == 0 then
				mem64[bva_p] = va
				r0 = PM4_ERR_MMU_BOUNDS
				goto .done
			end

			// 3. Optional buffer VAs s[0:1], s[2:3], s[4:5], s[6:7] (s8..s15 are scalar push constants!)
			off = 0
			.cs_blp:
			if off <u 32 then
				t0 := sh
				t0 += _Pm4Shadow.cs_ud
				va = mem64[t0 + off]
				if va ~= 0 then
					a0 := mmu
					a1 := va
					a2 = 4
					a3 = 3
					invoke mmu_lookup
					if r0 == 0 then
						mem64[bva_p] = va
						r0 = PM4_ERR_MMU_BOUNDS
						goto .done
					end
				end
				off += 8
				goto .cs_blp
			end

			r0 = PM4_OK
			.done:
		end
		ret
	end

// ============================================================================
// Main Layer-1 GFX10.3/11 Command Processor & Virtual MMU Verifier
// verify_ib(mmu: arg0, desc: arg1, out_err: arg2) -> PM4_OK (0) or PM4_ERR_* (< 0)
// ============================================================================
verify_ib:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let mmu @ abi.s0, base @ abi.s1, cur @ abi.s2, total_dw @ abi.s3, queue @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sh: _Pm4Shadow, err_p: u64, pkt_op: u32, pkt_cnt: u32, pkt_tot: u32, reg_cur: u32, reg_end: u32, reg_idx: u32, bad_va: u64), align 16
			mem64[stack + frame.err_p] = a2
			if a2 ~= 0 then
				t0 = 0
				mem64[a2 + 0] = t0
				mem64[a2 + 8] = t0
				mem64[a2 + 16] = t0
			end
			if a0 == 0 then
				r0 = PM4_ERR_INVALID
				goto .fail_early
			end
			if a1 == 0 then
				r0 = PM4_ERR_INVALID
				goto .fail_early
			end
			mmu := a0
			base = mem64[a1 + Pm4VerifyDesc.ib_cpu_va]
			t0 = mem64[a1 + Pm4VerifyDesc.ib_bytes]
			queue:32 = mem32[a1 + Pm4VerifyDesc.queue]
			if base == 0 then
				r0 = PM4_ERR_INVALID
				goto .fail_early
			end
			if queue:32 >u QUEUE_COMPUTE then
				r0 = PM4_ERR_INVALID
				goto .fail_early
			end
			// IB size: must be > 0, 4B-aligned, <= 1 MiB (AMDGPU_IB_MAX_SIZE)
			if t0 == 0 then
				r0 = PM4_ERR_IB_SIZE
				goto .fail_early
			end
			t1 := t0
			t1 &= 3
			if t1 ~= 0 then
				r0 = PM4_ERR_IB_SIZE
				goto .fail_early
			end
			movi @t1, PM4_MAX_IB_BYTES
			if t0 >u t1 then
				r0 = PM4_ERR_IB_SIZE
				goto .fail_early
			end
			total_dw := t0
			total_dw >>= 2

			// Validate IB GPU VA itself is mapped in MMU (when ib_gpu_va != 0)
			t1 = mem64[a1 + Pm4VerifyDesc.ib_gpu_va]
			if t1 ~= 0 then
				mem64[stack + frame.bad_va] = t1
				a0 := mmu
				a1 := t1
				a2 := t0
				a3 = 3
				invoke mmu_lookup
				if r0 == 0 then
					cur = 0
					t0 = 0
					mem32[stack + frame.pkt_op] = t0:32
					r0 = PM4_ERR_MMU_BOUNDS
					t1 = mem64[stack + frame.bad_va]
					goto .fail_va
				end
			end

			// Zero stack-local register shadow file
			addr_stack @a0, frame.sh
			t0 = 0
			t1 = 0
			.z_sh:
			if t0 <u _Pm4Shadow.SIZE then
				mem64[a0 + t0] = t1
				t0 += 8
				goto .z_sh
			end

			cur = 0
			.pkt_loop:
			if cur >=u total_dw then
				r0 = PM4_OK
				goto .done
			end

			// Decode PM4 Type-3 header at base[cur]
			t0 := cur
			t0 <<= 2
			a0:32 = mem32[base + t0]
			// Top 2 bits MUST be 3 (Type-3); catches 0x00000000 and 0x3f800000!
			t1:32 = a0:32
			t1:32 >>= 30
			if t1:32 ~= 3 then
				mem32[stack + frame.pkt_op] = a0:32
				r0 = PM4_ERR_BAD_HEADER
				goto .fail
			end
			// Reserved header bits [7:2] must be 0
			t1:32 = a0:32
			t1:32 &= 0xfc
			if t1:32 ~= 0 then
				mem32[stack + frame.pkt_op] = a0:32
				r0 = PM4_ERR_BAD_HEADER
				goto .fail
			end

			t0:32 = a0:32
			t0:32 >>= 8
			t0:32 &= 0xff
			mem32[stack + frame.pkt_op] = t0:32     // opcode
			t1:32 = a0:32
			t1:32 >>= 16
			movi @a1, 0x3fff
			t1:32 &= a1:32
			mem32[stack + frame.pkt_cnt] = t1:32    // count

			// Special 1-dword header-only NOP pad (0xffff1000: op=0x10, count=0x3fff)
			if t0:32 == apm4r.PKT3_NOP then
				if t1:32 == a1:32 then
					t0 = 1
					mem32[stack + frame.pkt_tot] = t0:32
					goto .next_pkt
				end
			end

			// All other Type-3 packets occupy count + 2 dwords
			t1:32 += 2
			mem32[stack + frame.pkt_tot] = t1:32
			a1 := cur
			a1 += t1
			if a1 >u total_dw then
				r0 = PM4_ERR_TRUNCATED
				goto .fail
			end

			// Pointer to packet dwords in a3 = base + cur * 4
			a3 := cur
			a3 <<= 2
			a3 += base

			// Dispatch by Type-3 opcode
			if t0:32 == apm4r.PKT3_NOP then
				goto .next_pkt
			end

			if t0:32 == apm4r.PKT3_SET_SH_REG then
				t1:32 = mem32[stack + frame.pkt_cnt]
				if t1:32 == 0 then
					r0 = PM4_ERR_BAD_HEADER
					goto .fail
				end
				a0:32 = mem32[a3 + 4]
				t0:32 = a0:32
				t0:32 >>= 16
				if t0:32 ~= 0 then
					r0 = PM4_ERR_BAD_REG
					goto .fail
				end
				// byte_start = 0xb000 + (reg_dw << 2); byte_end = byte_start + (count << 2)
				a0:32 <<= 2
				movi @t0, apm4r.SI_SH_REG_OFFSET
				a0:32 += t0:32
				t1:32 <<= 2
				a1:32 = a0:32
				a1:32 += t1:32
				if queue:32 == QUEUE_COMPUTE then
					movi @t0, 0x0000b800
					movi @t1, 0x0000ba00
					if a0:32 <u t0:32 then
						a1:32 = a0:32
						r0 = PM4_ERR_RING_VIOL
						goto .fail_aux
					end
					if a1:32 >u t1:32 then
						a1:32 = a0:32
						r0 = PM4_ERR_RING_VIOL
						goto .fail_aux
					end
				else
					movi @t0, 0x0000b000
					movi @t1, 0x0000c000
					if a0:32 <u t0:32 then
						a1:32 = a0:32
						r0 = PM4_ERR_BAD_REG
						goto .fail_aux
					end
					if a1:32 >u t1:32 then
						a1:32 = a0:32
						r0 = PM4_ERR_BAD_REG
						goto .fail_aux
					end
				end
				mem32[stack + frame.reg_cur] = a0:32
				mem32[stack + frame.reg_end] = a1:32
				t0 = 0
				mem32[stack + frame.reg_idx] = t0:32
				.sh_lp:
				t0:32 = mem32[stack + frame.reg_cur]
				t1:32 = mem32[stack + frame.reg_end]
				if t0:32 <u t1:32 then
					a1:32 = t0:32
					t1:32 = mem32[stack + frame.reg_idx]
					t1 += 2
					t1 <<= 2
					a2 := cur
					a2 <<= 2
					a2 += base
					a2:32 = mem32[a2 + t1]
					addr_stack @a0, frame.sh
					invoke _latch_sh_reg
					if r0 ~= PM4_OK then
						a1:32 = mem32[stack + frame.reg_cur]
						goto .fail_aux
					end
					t0:32 = mem32[stack + frame.reg_cur]
					t0:32 += 4
					mem32[stack + frame.reg_cur] = t0:32
					t0:32 = mem32[stack + frame.reg_idx]
					t0:32 += 1
					mem32[stack + frame.reg_idx] = t0:32
					goto .sh_lp
				end
				goto .next_pkt
			end

			if t0:32 == apm4r.PKT3_SET_CONTEXT_REG then
				if queue:32 == QUEUE_COMPUTE then
					r0 = PM4_ERR_RING_VIOL
					goto .fail
				end
				t1:32 = mem32[stack + frame.pkt_cnt]
				if t1:32 == 0 then
					r0 = PM4_ERR_BAD_HEADER
					goto .fail
				end
				a0:32 = mem32[a3 + 4]
				t0:32 = a0:32
				t0:32 >>= 16
				if t0:32 ~= 0 then
					r0 = PM4_ERR_BAD_REG
					goto .fail
				end
				a0:32 <<= 2
				movi @t0, apm4r.SI_CONTEXT_REG_OFFSET
				a0:32 += t0:32
				t1:32 <<= 2
				a1:32 = a0:32
				a1:32 += t1:32
				movi @t0, 0x00028000
				movi @t1, 0x00029000
				if a0:32 <u t0:32 then
					a1:32 = a0:32
					r0 = PM4_ERR_BAD_REG
					goto .fail_aux
				end
				if a1:32 >u t1:32 then
					a1:32 = a0:32
					r0 = PM4_ERR_BAD_REG
					goto .fail_aux
				end
				mem32[stack + frame.reg_cur] = a0:32
				mem32[stack + frame.reg_end] = a1:32
				t0 = 0
				mem32[stack + frame.reg_idx] = t0:32
				.ctx_lp:
				t0:32 = mem32[stack + frame.reg_cur]
				t1:32 = mem32[stack + frame.reg_end]
				if t0:32 <u t1:32 then
					a1:32 = t0:32
					t1:32 = mem32[stack + frame.reg_idx]
					t1 += 2
					t1 <<= 2
					a2 := cur
					a2 <<= 2
					a2 += base
					a2:32 = mem32[a2 + t1]
					addr_stack @a0, frame.sh
					invoke _latch_ctx_reg
					t0:32 = mem32[stack + frame.reg_cur]
					t0:32 += 4
					mem32[stack + frame.reg_cur] = t0:32
					t0:32 = mem32[stack + frame.reg_idx]
					t0:32 += 1
					mem32[stack + frame.reg_idx] = t0:32
					goto .ctx_lp
				end
				goto .next_pkt
			end

			if t0:32 == apm4r.PKT3_SET_UCONFIG_REG then
				goto .do_uconfig
			end
			if t0:32 == apm4r.PKT3_SET_UCONFIG_REG_INDEX then
				.do_uconfig:
				if queue:32 == QUEUE_COMPUTE then
					r0 = PM4_ERR_RING_VIOL
					goto .fail
				end
				t1:32 = mem32[stack + frame.pkt_cnt]
				if t1:32 == 0 then
					r0 = PM4_ERR_BAD_HEADER
					goto .fail
				end
				a0:32 = mem32[a3 + 4]
				if t0:32 == apm4r.PKT3_SET_UCONFIG_REG then
					t0:32 = a0:32
					t0:32 >>= 16
					if t0:32 ~= 0 then
						r0 = PM4_ERR_BAD_REG
						goto .fail
					end
				else
					movi @t0, 0x0fff0000
					t0:32 &= a0:32
					if t0:32 ~= 0 then
						r0 = PM4_ERR_BAD_REG
						goto .fail
					end
					movi @t0, 0xffff
					a0:32 &= t0:32
				end
				// Strictly enforce unprivileged 3D VGT/GE UCONFIG window [0x30900, 0x31200)
				// Rejects GRBM_GFX_INDEX (0x30800) & perfmon/RLC privileged regs!
				a0:32 <<= 2
				movi @t0, apm4r.CIK_UCONFIG_REG_OFFSET
				a0:32 += t0:32
				t1:32 <<= 2
				a1:32 = a0:32
				a1:32 += t1:32
				movi @t0, 0x00030900
				movi @t1, 0x00031200
				if a0:32 <u t0:32 then
					a1:32 = a0:32
					r0 = PM4_ERR_BAD_REG
					goto .fail_aux
				end
				if a1:32 >u t1:32 then
					a1:32 = a0:32
					r0 = PM4_ERR_BAD_REG
					goto .fail_aux
				end
				goto .next_pkt
			end

			if t0:32 == apm4r.PKT3_CONTEXT_CONTROL then
				if queue:32 == QUEUE_COMPUTE then
					r0 = PM4_ERR_RING_VIOL
					goto .fail
				end
				t1:32 = mem32[stack + frame.pkt_cnt]
				if t1:32 ~= 1 then
					r0 = PM4_ERR_BAD_HEADER
					goto .fail
				end
				goto .next_pkt
			end

			if t0:32 == apm4r.PKT3_CLEAR_STATE then
				if queue:32 == QUEUE_COMPUTE then
					r0 = PM4_ERR_RING_VIOL
					goto .fail
				end
				t1:32 = mem32[stack + frame.pkt_cnt]
				if t1:32 ~= 0 then
					r0 = PM4_ERR_BAD_HEADER
					goto .fail
				end
				// Reset context register shadow on CLEAR_STATE
				t0 = 0
				mem32[stack + frame.sh + _Pm4Shadow.cb_target_mask] = t0:32
				mem32[stack + frame.sh + _Pm4Shadow.cb_shader_mask] = t0:32
				mem32[stack + frame.sh + _Pm4Shadow.spi_shader_col_fmt] = t0:32
				mem32[stack + frame.sh + _Pm4Shadow.cb_color_ctrl] = t0:32
				mem32[stack + frame.sh + _Pm4Shadow.db_depth_ctrl] = t0:32
				mem32[stack + frame.sh + _Pm4Shadow.db_z_info] = t0:32
				mem32[stack + frame.sh + _Pm4Shadow.db_stencil_info] = t0:32
				mem64[stack + frame.sh + _Pm4Shadow.stencil_read] = t0
				mem64[stack + frame.sh + _Pm4Shadow.stencil_write] = t0
				mem32[stack + frame.sh + _Pm4Shadow.index_bytes] = t0:32
				goto .next_pkt
			end

			if t0:32 == apm4r.PKT3_PFP_SYNC_ME then
				if queue:32 == QUEUE_COMPUTE then
					r0 = PM4_ERR_RING_VIOL
					goto .fail
				end
				t1:32 = mem32[stack + frame.pkt_cnt]
				if t1:32 ~= 0 then
					r0 = PM4_ERR_BAD_HEADER
					goto .fail
				end
				t0 = 0
				mem32[stack + frame.sh + _Pm4Shadow.dirty_cs_pfp] = t0:32
				goto .next_pkt
			end

			if t0:32 == apm4r.PKT3_NUM_INSTANCES then
				if queue:32 == QUEUE_COMPUTE then
					r0 = PM4_ERR_RING_VIOL
					goto .fail
				end
				t1:32 = mem32[stack + frame.pkt_cnt]
				if t1:32 ~= 0 then
					r0 = PM4_ERR_BAD_HEADER
					goto .fail
				end
				a0:32 = mem32[a3 + 4]
				if a0:32 == 0 then
					r0 = PM4_ERR_STATE
					goto .fail
				end
				mem32[stack + frame.sh + _Pm4Shadow.num_instances] = a0:32
				goto .next_pkt
			end

			if t0:32 == apm4r.PKT3_INDEX_TYPE then
				if queue:32 == QUEUE_COMPUTE then
					r0 = PM4_ERR_RING_VIOL
					goto .fail
				end
				t1:32 = mem32[stack + frame.pkt_cnt]
				if t1:32 ~= 0 then
					r0 = PM4_ERR_BAD_HEADER
					goto .fail
				end
				a0:32 = mem32[a3 + 4]
				if a0:32 >u apm4r.VGT_INDEX_8 then
					r0 = PM4_ERR_STATE
					goto .fail
				end
				t0 = 1
				if a0:32 == apm4r.VGT_INDEX_16 then
					t0 = 2
				elseif a0:32 == apm4r.VGT_INDEX_32 then
					t0 = 4
				end
				mem32[stack + frame.sh + _Pm4Shadow.index_bytes] = t0:32
				t0 -= 1
				mem32[stack + frame.sh + _Pm4Shadow.index_mask] = t0:32
				goto .next_pkt
			end

			if t0:32 == apm4r.PKT3_SET_BASE then
				if queue:32 == QUEUE_COMPUTE then
					r0 = PM4_ERR_RING_VIOL
					goto .fail
				end
				t1:32 = mem32[stack + frame.pkt_cnt]
				if t1:32 ~= 2 then
					r0 = PM4_ERR_BAD_HEADER
					goto .fail
				end
				a0:32 = mem32[a3 + 4]
				if a0:32 ~= 1 then
					r0 = PM4_ERR_STATE
					goto .fail
				end
				t0 = mem32[a3 + 8]
				t1 = mem32[a3 + 12]
				t1 <<= 32
				t0 |= t1
				a0:32 = mem32[a3 + 0]
				a0:32 &= 2                  // PM4_SHADER_TYPE_COMPUTE << PM4_SHADER_TYPE_SHIFT
				if a0:32 ~= 0 then
					mem64[stack + frame.sh + _Pm4Shadow.cs_indirect_base_va] = t0
				else
					mem64[stack + frame.sh + _Pm4Shadow.indirect_base_va] = t0
				end
				goto .next_pkt
			end

			if t0:32 == apm4r.PKT3_INDEX_BASE then
				if queue:32 == QUEUE_COMPUTE then
					r0 = PM4_ERR_RING_VIOL
					goto .fail
				end
				t1:32 = mem32[stack + frame.pkt_cnt]
				if t1:32 ~= 1 then
					r0 = PM4_ERR_BAD_HEADER
					goto .fail
				end
				t0 = mem32[a3 + 4]
				t1 = mem32[a3 + 8]
				t1 <<= 32
				t0 |= t1
				mem64[stack + frame.sh + _Pm4Shadow.index_base_va] = t0
				a0 := mmu
				a1 := t0
				a2:32 = mem32[stack + frame.sh + _Pm4Shadow.index_bytes]
				if a2 == 0 then
					a2 = 1
				end
				a3 := a2
				a3 -= 1
				mem64[stack + frame.bad_va] = t0
				invoke mmu_lookup
				if r0 == 0 then
					t1 = mem64[stack + frame.bad_va]
					r0 = PM4_ERR_MMU_BOUNDS
					goto .fail_va
				end
				goto .next_pkt
			end

			if t0:32 == apm4r.PKT3_INDEX_BUFFER_SIZE then
				if queue:32 == QUEUE_COMPUTE then
					r0 = PM4_ERR_RING_VIOL
					goto .fail
				end
				t1:32 = mem32[stack + frame.pkt_cnt]
				if t1:32 ~= 0 then
					r0 = PM4_ERR_BAD_HEADER
					goto .fail
				end
				goto .next_pkt
			end

			if t0:32 == apm4r.PKT3_DRAW_INDEX_AUTO then
				if queue:32 == QUEUE_COMPUTE then
					r0 = PM4_ERR_RING_VIOL
					goto .fail
				end
				t1:32 = mem32[stack + frame.pkt_cnt]
				if t1:32 ~= 1 then
					r0 = PM4_ERR_BAD_HEADER
					goto .fail
				end
				t0:32 = mem32[a3 + 4]
				if t0:32 == 0 then
					r0 = PM4_ERR_STATE
					goto .fail
				end
				t0:32 = mem32[a3 + 8]
				if t0:32 ~= apm4r.DI_SRC_SEL_AUTO_INDEX then
					r0 = PM4_ERR_STATE
					goto .fail
				end
				a0 := mmu
				addr_stack @a1, frame.sh
				a2 = 0
				addr_stack @a3, frame.bad_va
				invoke _check_draw_state
				if r0 ~= PM4_OK then
					t1 = mem64[stack + frame.bad_va]
					goto .fail_va
				end
				goto .next_pkt
			end

			if t0:32 == apm4r.PKT3_DRAW_INDEX_2 then
				if queue:32 == QUEUE_COMPUTE then
					r0 = PM4_ERR_RING_VIOL
					goto .fail
				end
				t1:32 = mem32[stack + frame.pkt_cnt]
				if t1:32 ~= 4 then
					r0 = PM4_ERR_BAD_HEADER
					goto .fail
				end
				// Require PKT3_INDEX_TYPE prior to DRAW_INDEX_2
				t0:32 = mem32[stack + frame.sh + _Pm4Shadow.index_bytes]
				if t0:32 == 0 then
					r0 = PM4_ERR_STATE
					goto .fail
				end
				t0:32 = mem32[a3 + 16]      // index_count
				t1:32 = mem32[a3 + 4]       // max_size
				if t0:32 == 0 then
					r0 = PM4_ERR_STATE
					goto .fail
				end
				if t0:32 >u t1:32 then
					r0 = PM4_ERR_STATE
					goto .fail
				end
				// Validate index buffer VA & full index byte range in MMU
				a1 = mem32[a3 + 8]
				a2 = mem32[a3 + 12]
				a2 <<= 32
				a1 |= a2
				mem64[stack + frame.bad_va] = a1
				a2:32 = mem32[stack + frame.sh + _Pm4Shadow.index_bytes]
				a2 *= t0
				a3:32 = mem32[stack + frame.sh + _Pm4Shadow.index_mask]
				a0 := mmu
				invoke mmu_lookup
				if r0 == 0 then
					t1 = mem64[stack + frame.bad_va]
					r0 = PM4_ERR_MMU_BOUNDS
					goto .fail_va
				end
				a0 := mmu
				addr_stack @a1, frame.sh
				a2 = 0
				addr_stack @a3, frame.bad_va
				invoke _check_draw_state
				if r0 ~= PM4_OK then
					t1 = mem64[stack + frame.bad_va]
					goto .fail_va
				end
				goto .next_pkt
			end

			if t0:32 == apm4r.PKT3_DRAW_INDEX_INDIRECT then
				if queue:32 == QUEUE_COMPUTE then
					r0 = PM4_ERR_RING_VIOL
					goto .fail
				end
				t1:32 = mem32[stack + frame.pkt_cnt]
				if t1:32 ~= 3 then
					r0 = PM4_ERR_BAD_HEADER
					goto .fail
				end
				// Reject same-IB compute->indirect without PFP_SYNC_ME!
				t0:32 = mem32[stack + frame.sh + _Pm4Shadow.dirty_cs_pfp]
				if t0:32 ~= 0 then
					r0 = PM4_ERR_HAZARD
					goto .fail
				end
				t0:32 = mem32[stack + frame.sh + _Pm4Shadow.index_bytes]
				if t0:32 == 0 then
					r0 = PM4_ERR_STATE
					goto .fail
				end
				t0 = mem64[stack + frame.sh + _Pm4Shadow.index_base_va]
				if t0 == 0 then
					r0 = PM4_ERR_STATE
					goto .fail
				end
				t1:32 = mem32[stack + frame.sh + _Pm4Shadow.index_mask]
				t0 &= t1
				if t0 ~= 0 then
					r0 = PM4_ERR_ALIGN
					goto .fail
				end
				t1 = mem64[stack + frame.sh + _Pm4Shadow.indirect_base_va]
				a0:32 = mem32[a3 + 4]       // byte offset in indirect buffer
				t0:32 = a0:32
				t0:32 &= 3
				if t0:32 ~= 0 then
					r0 = PM4_ERR_ALIGN
					goto .fail
				end
				t1 += a0
				mem64[stack + frame.bad_va] = t1
				a0 := mmu
				a1 := t1
				a2 = apm4r.AmdDrawIndexedIndirectCmd.SIZE
				a3 = 3
				invoke mmu_lookup
				if r0 == 0 then
					t1 = mem64[stack + frame.bad_va]
					r0 = PM4_ERR_MMU_BOUNDS
					goto .fail_va
				end
				// Hardware overwrites VS_6..7 with base_vertex/start_instance
				t0 = 0
				mem64[stack + frame.sh + _Pm4Shadow.vs_ud + 24] = t0
				a0 := mmu
				addr_stack @a1, frame.sh
				a2 = 1
				addr_stack @a3, frame.bad_va
				invoke _check_draw_state
				if r0 ~= PM4_OK then
					t1 = mem64[stack + frame.bad_va]
					goto .fail_va
				end
				goto .next_pkt
			end

			if t0:32 == apm4r.PKT3_DRAW_INDEX_INDIRECT_MULTI then
				goto .do_draw_ind_multi
			end
			if t0:32 == apm4r.PKT3_DRAW_INDIRECT_MULTI then
				.do_draw_ind_multi:
				if queue:32 == QUEUE_COMPUTE then
					r0 = PM4_ERR_RING_VIOL
					goto .fail
				end
				t1:32 = mem32[stack + frame.pkt_cnt]
				if t1:32 ~= 8 then
					r0 = PM4_ERR_BAD_HEADER
					goto .fail
				end
				// Reject same-IB compute->indirect without PFP_SYNC_ME!
				t0:32 = mem32[stack + frame.sh + _Pm4Shadow.dirty_cs_pfp]
				if t0:32 ~= 0 then
					r0 = PM4_ERR_HAZARD
					goto .fail
				end
				t0:32 = mem32[stack + frame.pkt_op]
				if t0:32 == apm4r.PKT3_DRAW_INDEX_INDIRECT_MULTI then
					t0:32 = mem32[stack + frame.sh + _Pm4Shadow.index_bytes]
					if t0:32 == 0 then
						r0 = PM4_ERR_STATE
						goto .fail
					end
					t0 = mem64[stack + frame.sh + _Pm4Shadow.index_base_va]
					if t0 == 0 then
						r0 = PM4_ERR_STATE
						goto .fail
					end
					t1:32 = mem32[stack + frame.sh + _Pm4Shadow.index_mask]
					t0 &= t1
					if t0 ~= 0 then
						r0 = PM4_ERR_ALIGN
						goto .fail
					end
				end
				t1 = mem64[stack + frame.sh + _Pm4Shadow.indirect_base_va]
				if t1 == 0 then
					r0 = PM4_ERR_STATE
					goto .fail
				end
				a0:32 = mem32[a3 + 4]       // pkt[1]: byte offset in indirect buffer
				t0:32 = a0:32
				t0:32 &= 3
				if t0:32 ~= 0 then
					r0 = PM4_ERR_ALIGN
					goto .fail
				end
				a1:32 = mem32[a3 + 20]      // pkt[5]: max_draws
				if a1:32 == 0 then
					r0 = PM4_ERR_STATE
					goto .fail
				end
				t0:32 = mem32[a3 + 32]      // pkt[8]: stride
				a2 := a1
				a2 *= t0                    // max_draws * stride (64-bit)
				if a2 <u 16 then
					a2 = 16
				end
				t1 += a0
				mem64[stack + frame.bad_va] = t1
				a0 := mmu
				a1 := t1
				a3 = 3
				invoke mmu_lookup
				if r0 == 0 then
					t1 = mem64[stack + frame.bad_va]
					r0 = PM4_ERR_MMU_BOUNDS
					goto .fail_va
				end
				// If COUNT_INDIRECT_ENABLE (pkt[4] bit 30), validate 4B-aligned count_va (pkt[6..7])
				a3 := cur
				a3 <<= 2
				a3 += base
				t0:32 = mem32[a3 + 16]      // pkt[4]
				movi @t1, apm4r.S_2C3_COUNT_INDIRECT_ENABLE
				t0:32 &= t1:32
				if t0:32 ~= 0 then
					t0 = mem32[a3 + 24]     // pkt[6]: count_va lo
					t1 = mem32[a3 + 28]     // pkt[7]: count_va hi
					t1 <<= 32
					t0 |= t1
					mem64[stack + frame.bad_va] = t0
					t1 := t0
					t1 &= 3
					if t1 ~= 0 then
						t1 = mem64[stack + frame.bad_va]
						r0 = PM4_ERR_ALIGN
						goto .fail_va
					end
					a0 := mmu
					a1 := t0
					a2 = 4
					a3 = 3
					invoke mmu_lookup
					if r0 == 0 then
						t1 = mem64[stack + frame.bad_va]
						r0 = PM4_ERR_MMU_BOUNDS
						goto .fail_va
					end
				end
				// Hardware overwrites VS_6..7 with base_vertex/start_instance
				t0 = 0
				mem64[stack + frame.sh + _Pm4Shadow.vs_ud + 24] = t0
				a0 := mmu
				addr_stack @a1, frame.sh
				a2 = 1
				addr_stack @a3, frame.bad_va
				invoke _check_draw_state
				if r0 ~= PM4_OK then
					t1 = mem64[stack + frame.bad_va]
					goto .fail_va
				end
				goto .next_pkt
			end

			if t0:32 == apm4r.PKT3_DISPATCH_DIRECT then
				t1:32 = mem32[stack + frame.pkt_cnt]
				if t1:32 ~= 3 then
					r0 = PM4_ERR_BAD_HEADER
					goto .fail
				end
				t0:32 = mem32[a3 + 4]       // dim_x
				if t0:32 == 0 then
					r0 = PM4_ERR_STATE
					goto .fail
				end
				t0:32 = mem32[a3 + 8]       // dim_y
				if t0:32 == 0 then
					r0 = PM4_ERR_STATE
					goto .fail
				end
				t0:32 = mem32[a3 + 12]      // dim_z
				if t0:32 == 0 then
					r0 = PM4_ERR_STATE
					goto .fail
				end
				t0:32 = mem32[a3 + 16]      // initiator: COMPUTE_SHADER_EN bit 0
				t0:32 &= 1
				if t0:32 == 0 then
					r0 = PM4_ERR_STATE
					goto .fail
				end
				a0 := mmu
				addr_stack @a1, frame.sh
				addr_stack @a2, frame.bad_va
				invoke _check_dispatch_state
				if r0 ~= PM4_OK then
					t1 = mem64[stack + frame.bad_va]
					goto .fail_va
				end
				if queue:32 == QUEUE_GFX then
					t0 = 1
					mem32[stack + frame.sh + _Pm4Shadow.dirty_cs_pfp] = t0:32
				end
				goto .next_pkt
			end

			if t0:32 == apm4r.PKT3_DISPATCH_INDIRECT then
				if queue:32 == QUEUE_COMPUTE then
					t1:32 = mem32[stack + frame.pkt_cnt]
					if t1:32 ~= 2 then
						r0 = PM4_ERR_BAD_HEADER
						goto .fail
					end
					t0:32 = mem32[a3 + 12]  // pkt[3]: initiator
					t0:32 &= 1
					if t0:32 == 0 then
						r0 = PM4_ERR_STATE
						goto .fail
					end
					t0 = mem32[a3 + 4]      // pkt[1]: va lo
					t1 = mem32[a3 + 8]      // pkt[2]: va hi
					t1 <<= 32
					t0 |= t1
					mem64[stack + frame.bad_va] = t0
					t1 := t0
					t1 &= 3
					if t1 ~= 0 then
						t1 = mem64[stack + frame.bad_va]
						r0 = PM4_ERR_ALIGN
						goto .fail_va
					end
					a0 := mmu
					a1 := t0
					a2 = 12
					a3 = 3
					invoke mmu_lookup
					if r0 == 0 then
						t1 = mem64[stack + frame.bad_va]
						r0 = PM4_ERR_MMU_BOUNDS
						goto .fail_va
					end
				else
					t1:32 = mem32[stack + frame.pkt_cnt]
					if t1:32 ~= 1 then
						r0 = PM4_ERR_BAD_HEADER
						goto .fail
					end
					t0:32 = mem32[stack + frame.sh + _Pm4Shadow.dirty_cs_pfp]
					if t0:32 ~= 0 then
						r0 = PM4_ERR_HAZARD
						goto .fail
					end
					t0:32 = mem32[a3 + 8]   // pkt[2]: initiator
					t0:32 &= 1
					if t0:32 == 0 then
						r0 = PM4_ERR_STATE
						goto .fail
					end
					t1 = mem64[stack + frame.sh + _Pm4Shadow.cs_indirect_base_va]
					if t1 == 0 then
						r0 = PM4_ERR_STATE
						goto .fail
					end
					a0:32 = mem32[a3 + 4]   // pkt[1]: byte offset
					t1 += a0
					mem64[stack + frame.bad_va] = t1
					t0 := t1
					t0 &= 3
					if t0 ~= 0 then
						t1 = mem64[stack + frame.bad_va]
						r0 = PM4_ERR_ALIGN
						goto .fail_va
					end
					a0 := mmu
					a1 := t1
					a2 = 12
					a3 = 3
					invoke mmu_lookup
					if r0 == 0 then
						t1 = mem64[stack + frame.bad_va]
						r0 = PM4_ERR_MMU_BOUNDS
						goto .fail_va
					end
				end
				a0 := mmu
				addr_stack @a1, frame.sh
				addr_stack @a2, frame.bad_va
				invoke _check_dispatch_state
				if r0 ~= PM4_OK then
					t1 = mem64[stack + frame.bad_va]
					goto .fail_va
				end
				if queue:32 == QUEUE_GFX then
					t0 = 1
					mem32[stack + frame.sh + _Pm4Shadow.dirty_cs_pfp] = t0:32
				end
				goto .next_pkt
			end

			if t0:32 == apm4r.PKT3_DMA_DATA then
				t1:32 = mem32[stack + frame.pkt_cnt]
				if t1:32 ~= 5 then
					r0 = PM4_ERR_BAD_HEADER
					goto .fail
				end
				a0:32 = mem32[a3 + 4]       // header word 1
				if queue:32 == QUEUE_COMPUTE then
					// MEC forbids PFP engine (bit 0 == 1)
					t0:32 = a0:32
					t0:32 &= 1
					if t0:32 ~= 0 then
						r0 = PM4_ERR_RING_VIOL
						goto .fail
					end
				end
				// Reject GDS src_sel==1 or dst_sel==1
				t0:32 = a0:32
				t0:32 >>= 29
				t0:32 &= 3
				if t0:32 == 1 then
					r0 = PM4_ERR_STATE
					goto .fail
				end
				t1:32 = a0:32
				t1:32 >>= 20
				t1:32 &= 3
				if t1:32 == 1 then
					r0 = PM4_ERR_STATE
					goto .fail
				end

				// Check dst_va + byte_count against MMU (catches D32F/CB BO overruns!)
				a1:32 = mem32[a3 + 24]
				movi @t1, 0x03ffffff
				a1:32 &= t1:32              // byte_count (26-bit)
				if a1:32 == 0 then
					r0 = PM4_ERR_STATE
					goto .fail
				end
				mem32[stack + frame.reg_cur] = t0:32    // save src_sel
				mem32[stack + frame.reg_end] = a1:32    // save byte_count
				t0 = mem32[a3 + 16]
				t1 = mem32[a3 + 20]
				t1 <<= 32
				t0 |= t1
				mem64[stack + frame.bad_va] = t0
				a0 := mmu
				a2 := a1
				a1 := t0
				a3 = 3
				invoke mmu_lookup
				if r0 == 0 then
					t1 = mem64[stack + frame.bad_va]
					r0 = PM4_ERR_MMU_BOUNDS
					goto .fail_va
				end
				// If src_sel is address (0 or 3, not 2=SRC_DATA fill), also validate src_va!
				t0:32 = mem32[stack + frame.reg_cur]
				if t0:32 ~= 2 then
					a3 := cur
					a3 <<= 2
					a3 += base
					t0 = mem32[a3 + 8]
					t1 = mem32[a3 + 12]
					t1 <<= 32
					t0 |= t1
					mem64[stack + frame.bad_va] = t0
					a0 := mmu
					a1 := t0
					a2 = mem32[stack + frame.reg_end]
					a3 = 3
					invoke mmu_lookup
					if r0 == 0 then
						t1 = mem64[stack + frame.bad_va]
						r0 = PM4_ERR_MMU_BOUNDS
						goto .fail_va
					end
				end
				goto .next_pkt
			end

			if t0:32 == apm4r.PKT3_WRITE_DATA then
				t1:32 = mem32[stack + frame.pkt_cnt]
				if t1:32 <u 3 then
					r0 = PM4_ERR_BAD_HEADER
					goto .fail
				end
				a0:32 = mem32[a3 + 4]       // control word
				// Reject DST_SEL == 0 (raw privileged MMIO register write!)
				t0:32 = a0:32
				t0:32 >>= 8
				t0:32 &= 0xf
				if t0:32 == 0 then
					r0 = PM4_ERR_PRIV_BIT
					goto .fail
				end
				if t0:32 ~= 1 then
					if t0:32 ~= 2 then
						if t0:32 ~= 5 then
							r0 = PM4_ERR_STATE
							goto .fail
						end
					end
				end
				if queue:32 == QUEUE_COMPUTE then
					// Reject PFP engine on MEC
					t0:32 = a0:32
					t0:32 >>= 30
					if t0:32 ~= 0 then
						r0 = PM4_ERR_RING_VIOL
						goto .fail
					end
				end
				// byte_len = 4 if ADDR_NO_INCR else (count - 2) * 4
				t0:32 = a0:32
				movi @a2, 0x10000
				t0:32 &= a2:32
				if t0:32 ~= 0 then
					a2 = 4
				else
					a2:32 = t1:32
					a2:32 -= 2
					a2 <<= 2
				end
				t0 = mem32[a3 + 8]
				t1 = mem32[a3 + 12]
				t1 <<= 32
				t0 |= t1
				mem64[stack + frame.bad_va] = t0
				a0 := mmu
				a1 := t0
				a3 = 3
				invoke mmu_lookup
				if r0 == 0 then
					t1 = mem64[stack + frame.bad_va]
					r0 = PM4_ERR_MMU_BOUNDS
					goto .fail_va
				end
				goto .next_pkt
			end

			if t0:32 == apm4r.PKT3_EVENT_WRITE then
				t1:32 = mem32[stack + frame.pkt_cnt]
				if t1:32 ~= 0 then
					r0 = PM4_ERR_BAD_HEADER
					goto .fail
				end
				a0:32 = mem32[a3 + 4]
				a0:32 &= 0x3f               // event_type
				if queue:32 == QUEUE_COMPUTE then
					// On MEC allow CS_PARTIAL_FLUSH (0x07) only
					if a0:32 ~= ag10r.CS_PARTIAL_FLUSH then
						a1:32 = a0:32
						r0 = PM4_ERR_RING_VIOL
						goto .fail_aux
					end
				end
				goto .next_pkt
			end

			if t0:32 == apm4r.PKT3_RELEASE_MEM then
				t1:32 = mem32[stack + frame.pkt_cnt]
				if t1:32 ~= 6 then
					r0 = PM4_ERR_BAD_HEADER
					goto .fail
				end
				a0:32 = mem32[a3 + 4]
				a0:32 &= 0x3f               // event_type
				if queue:32 == QUEUE_COMPUTE then
					// Reject PS_DONE (0x30) & GFX-only events on MEC
					if a0:32 ~= ag10r.BOTTOM_OF_PIPE_TS then
						if a0:32 ~= 0x2f then
							if a0:32 ~= 0x04 then
								if a0:32 ~= ag10r.CACHE_FLUSH_AND_INV_TS_EVENT then
									a1:32 = a0:32
									r0 = PM4_ERR_RING_VIOL
									goto .fail_aux
								end
							end
						end
					end
				end
				// data_sel = (pkt[2] >> 29) & 7: 0=DISCARD (no write!), 1=32b, 2=64b, 3=TS(64b)
				t0:32 = mem32[a3 + 8]
				t0:32 >>= 29
				t0:32 &= 7
				if t0:32 == 0 then
					goto .next_pkt
				end
				if t0:32 >u 3 then
					r0 = PM4_ERR_STATE
					goto .fail
				end
				a2 = 8
				a3 = 7
				if t0:32 == 1 then
					a2 = 4
					a3 = 3
				end
				t0 := cur
				t0 <<= 2
				t0 += base
				a1 = mem32[t0 + 12]
				t1 = mem32[t0 + 16]
				t1 <<= 32
				a1 |= t1
				mem64[stack + frame.bad_va] = a1
				a0 := mmu
				invoke mmu_lookup
				if r0 == 0 then
					t1 = mem64[stack + frame.bad_va]
					r0 = PM4_ERR_MMU_BOUNDS
					goto .fail_va
				end
				goto .next_pkt
			end

			if t0:32 == apm4r.PKT3_ACQUIRE_MEM then
				t1:32 = mem32[stack + frame.pkt_cnt]
				if t1:32 ~= 6 then
					r0 = PM4_ERR_BAD_HEADER
					goto .fail
				end
				goto .next_pkt
			end

			// Fail-closed: reject INDIRECT_BUFFER, LOAD_*_REG, and any unknown opcode!
			r0 = PM4_ERR_BAD_OPCODE
			goto .fail

			.next_pkt:
			t0:32 = mem32[stack + frame.pkt_tot]
			cur += t0
			goto .pkt_loop

			.fail_early:
			a2 = mem64[stack + frame.err_p]
			if a2 ~= 0 then
				mem32[a2 + Pm4VerifyError.code] = r0:32
			end
			goto .done

			.fail:
			a1 = 0
			.fail_aux:
			t1 = 0
			goto .fail_rec

			.fail_va:
			a1 = 0
			.fail_rec:
			a2 = mem64[stack + frame.err_p]
			if a2 ~= 0 then
				mem32[a2 + Pm4VerifyError.code] = r0:32
				mem32[a2 + Pm4VerifyError.dword_idx] = cur:32
				t0:32 = mem32[stack + frame.pkt_op]
				mem32[a2 + Pm4VerifyError.opcode] = t0:32
				mem32[a2 + Pm4VerifyError.aux] = a1:32
				mem64[a2 + Pm4VerifyError.bad_va] = t1
			end
			.done:
		end
		ret
	end

end
