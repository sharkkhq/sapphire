// std/gpu/nvidia/compute.asm — Layer 1: NVIDIA QMD v0.6/v1.7/v2.1/v2.2/v3.0, CB0 & Compute Pushbuffer Emitters
// Dependencies: Layer 0 (std/gpu/types.asm, std/gpu/nvidia/regs.asm), Layer 1 (std/gpu/nvidia/cmd.asm).
// Strictly freestanding: 0 OS imports, 0 syscalls, 0 bytes emitted on import, dual-arch pin-safe.
// Verified against NVIDIA open-gpu-doc cl{a0,a1,b0,b1,c0,c1,c3,c7}c0qmd.h + nvdriver gv100.rs.

module_version 1, 0, 0

import "../types.asm" as gt
import "./regs.asm" as nvr
import "./cmd.asm" as nvcmd

// ============================================================================
// Compute Dispatch Descriptor (96 bytes)
// ============================================================================

QMD_FLAG_ENABLE_SEM0   = 1 << 0
QMD_FLAG_SEM0_ONE_WORD = 1 << 1
QMD_FLAG_SEM0_64BIT    = 1 << 2
QMD_FLAG_INV_CACHES    = 1 << 3

struct ComputeDesc
	prog_va:       u64 // +0  49-bit shader program VA (128B aligned)
	cb0_va:        u64 // +8  49-bit CB0 VA (256B aligned)
	sem_va:        u64 // +16 40-bit release semaphore 0 VA
	sem_payload:   u64 // +24 32-bit (v2.2) or 64-bit (v3.0) release payload
	grid_x:        u32 // +32 CTA_RASTER_WIDTH
	grid_y:        u32 // +36 CTA_RASTER_HEIGHT
	grid_z:        u32 // +40 CTA_RASTER_DEPTH
	block_x:       u32 // +44 CTA_THREAD_DIMENSION0
	block_y:       u32 // +48 CTA_THREAD_DIMENSION1
	block_z:       u32 // +52 CTA_THREAD_DIMENSION2
	reg_count:     u32 // +56 REGISTER_COUNT_V (clamped >= 4)
	shared_bytes:  u32 // +60 SHARED_MEMORY_SIZE (rounded up to 256B)
	barrier_count: u32 // +64 BARRIER_COUNT (0..16)
	cb0_bytes:     u32 // +68 CB0 size in bytes (16B aligned, default 512)
	qmd_ver:       u32 // +72 0=v0.6 (Kepler A), 1=v1.7 (Kepler B/Maxwell), 21=v2.1 (Pascal), 2=v2.2 (Volta/Turing), 3=v3.0 (Ampere/Ada)
	flags:         u32 // +76 QMD_FLAG_*
	min_smem_cfg:  u32 // +80 0 -> default QMD_SMEM_CFG_8K (3)
	max_smem_cfg:  u32 // +84 0 -> default 25 (v2.2) / 17 (v3.0)
	tgt_smem_cfg:  u32 // +88 0 -> default QMD_SMEM_CFG_8K (3)
	_pad0:         u32 // +92
end
assert ComputeDesc.SIZE == 96

// ============================================================================
// Machine-Checkable Contracts (Portable sysv_x64 & aapcs64, Pin-Safe)
// ============================================================================

// hydro: function pack_qmd(out_qmd256: *u8, desc: *const ComputeDesc): i64
contract pack_qmd
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 32
	stack_net 0
end

// hydro: function pack_cb0(out_cb0: *u8, bufs: *const u64, num_bufs: u32, unifs: *const u32, num_unifs: u32): i64
contract pack_cb0
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_init_windows(stream: *u8, subch: u32, cls_compute: u32): i64
contract emit_init_windows
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

// hydro: function emit_program_region(stream: *u8, subch: u32, prog_va: u64): i64
contract emit_program_region
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

// hydro: function emit_dispatch(stream: *u8, subch: u32, cls_compute: u32, qmd_va: u64): i64
contract emit_dispatch
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

// hydro: function emit_barrier(stream: *u8, subch: u32): i64
contract emit_barrier
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

// hydro: function emit_write32(stream: *u8, subch: u32, va: u64, val32: u32): i64
contract emit_write32
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_write64(stream: *u8, subch: u32, cls_compute: u32, va: u64, val64: u64): i64
contract emit_write64
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 32
	stack_net 0
end

// hydro: function emit_timestamp(stream: *u8, subch: u32, va: u64): i64
contract emit_timestamp
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Portable Implementation (0 bytes emitted until caller writes `emit compute.text`)
// ============================================================================

region text, align=16

pack_qmd:
	do
		let out @ abi.arg0, desc @ abi.arg1
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		frame save abi.s0, abi.s1, align 16
			let ver @ abi.s0, flg @ abi.s1
			if out == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .pq_ret
			end
			if desc == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .pq_ret
			end
			ver = mem32[desc + ComputeDesc.qmd_ver]
			match ver
				when nvr.QMD_VER_06, nvr.QMD_VER_17, nvr.QMD_VER_21, nvr.QMD_VER_22, nvr.QMD_VER_30 goto .pq_ver_ok
				else
					rv = gt.GPU_ERR_INVALID
					goto .pq_ret
			end
			.pq_ver_ok:
			ta = mem32[desc + ComputeDesc.grid_x]
			if ta == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .pq_ret
			end
			ta = mem32[desc + ComputeDesc.block_x]
			if ta == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .pq_ret
			end
			// Zero all 256 bytes (32 x u64)
			ta = 0
			tb = 0
			while ta <u nvr.QMD_SIZE do
				mem64[out + ta] = tb
				ta = ta + 8
			end

			flg = mem32[desc + ComputeDesc.flags]

			// Pre-Pascal QMD v0.6 (0) & v1.7 (1): Kepler / Maxwell
			if ver <=u nvr.QMD_VER_17 then
				// DW6 (out+24): SEMAPHORE_RELEASE_ENABLE0 (bit 10)
				ta = 0
				tb := flg
				tb = tb & QMD_FLAG_ENABLE_SEM0
				if tb ~= 0 then
					ta = 1 << 10
				end
				mem32[out + 24] = ta

				// DW7 (out+28): INVALIDATE_*_CACHE bits [31:26] = 0xfc000000
				tb := flg
				tb = tb & QMD_FLAG_INV_CACHES
				if tb ~= 0 then
					movi @ta, 0xfc000000
					mem32[out + 28] = ta
				end

				// DW8 (out+32): PROGRAM_OFFSET (32-bit low offset relative to SET_PROGRAM_REGION_A/B)
				ta = mem64[desc + ComputeDesc.prog_va]
				mem32[out + 32] = ta

				// DW11 (out+44): CWD_MEMBAR_TYPE(1<<16) | API_VISIBLE_CALL_LIMIT(1<<26) | RELEASE_MEMBAR_TYPE(1<<14)
				movi @ta, (1 << 16) | (1 << 26)
				tb := flg
				tb = tb & QMD_FLAG_ENABLE_SEM0
				if tb ~= 0 then
					ta = ta | (1 << 14)
				end
				mem32[out + 44] = ta

				// DW12 (out+48): CTA_RASTER_WIDTH
				ta = mem32[desc + ComputeDesc.grid_x]
				mem32[out + 48] = ta
				// DW13 (out+52): CTA_RASTER_HEIGHT[15:0] | CTA_RASTER_DEPTH[31:16]
				ta = mem32[desc + ComputeDesc.grid_y]
				if ta == 0 then
					ta = 1
				end
				ta = ta & 0xffff
				tb = mem32[desc + ComputeDesc.grid_z]
				if tb == 0 then
					tb = 1
				end
				tb = tb & 0xffff
				tb = tb << 16
				ta = ta | tb
				mem32[out + 52] = ta

				// DW17 (out+68): SHARED_MEMORY_SIZE[17:0] (rounded up to 0x100)
				ta = mem32[desc + ComputeDesc.shared_bytes]
				if ta ~= 0 then
					ta = ta + 0xff
					movi @tb, 0x3ff00
					ta = ta & tb
				end
				mem32[out + 68] = ta

				// DW18 (out+72): QMD_VERSION[3:0] | QMD_MAJOR_VERSION[7:4] | CTA_THREAD_DIMENSION0[31:16]
				if ver == nvr.QMD_VER_06 then
					ta = nvr.QMD_VER_0_6_MINOR | (nvr.QMD_VER_0_6_MAJOR << 4)
				else
					ta = nvr.QMD_VER_1_7_MINOR | (nvr.QMD_VER_1_7_MAJOR << 4)
				end
				tb = mem32[desc + ComputeDesc.block_x]
				tb = tb & 0xffff
				tb = tb << 16
				ta = ta | tb
				mem32[out + 72] = ta

				// DW19 (out+76): CTA_THREAD_DIMENSION1[15:0] | CTA_THREAD_DIMENSION2[31:16]
				ta = mem32[desc + ComputeDesc.block_y]
				if ta == 0 then
					ta = 1
				end
				ta = ta & 0xffff
				tb = mem32[desc + ComputeDesc.block_z]
				if tb == 0 then
					tb = 1
				end
				tb = tb & 0xffff
				tb = tb << 16
				ta = ta | tb
				mem32[out + 76] = ta

				// DW20 (out+80): CONSTANT_BUFFER_VALID(0)[0] | L1_CONFIGURATION[31:29] (1=16K, 2=32K, 3=48K)
				ta = 0
				tb = mem64[desc + ComputeDesc.cb0_va]
				if tb ~= 0 then
					ta = 1
				end
				tb = mem32[desc + ComputeDesc.shared_bytes]
				tb = tb + 1023
				tb = tb >> 10
				if tb <=u 16 then
					movi @tb, nvr.QMD_L1_CFG_16K << 29
				elseif tb <=u 32 then
					movi @tb, nvr.QMD_L1_CFG_32K << 29
				else
					movi @tb, nvr.QMD_L1_CFG_48K << 29
				end
				ta = ta | tb
				mem32[out + 80] = ta

				// DW23..25 (out+92..100): Release Semaphore 0
				tb := flg
				tb = tb & QMD_FLAG_ENABLE_SEM0
				if tb ~= 0 then
					ta = mem64[desc + ComputeDesc.sem_va]
					mem32[out + 92] = ta
					ta = ta >> 32
					ta = ta & 0xff
					tb := flg
					tb = tb & QMD_FLAG_SEM0_ONE_WORD
					if tb ~= 0 then
						movi @tb, 0x80000000
						ta = ta | tb
					end
					mem32[out + 96] = ta
					ta = mem64[desc + ComputeDesc.sem_payload]
					mem32[out + 100] = ta
				end

				// DW29..30 (out+116..120): CONSTANT_BUFFER 0 (40-bit VA, INVALIDATE=bit14, SIZE[31:15] unshifted bytes)
				ta = mem64[desc + ComputeDesc.cb0_va]
				if ta ~= 0 then
					mem32[out + 116] = ta
					ta = ta >> 32
					ta = ta & 0xff
					movi @tb, 1 << 14
					ta = ta | tb
					tb = mem32[desc + ComputeDesc.cb0_bytes]
					if tb == 0 then
						tb = nvr.CB0_SIZE
					end
					tb = tb << 15
					ta = ta | tb
					mem32[out + 120] = ta
				end

				// DW45 (out+180): BARRIER_COUNT[31:27]
				ta = mem32[desc + ComputeDesc.barrier_count]
				ta = ta & 0x1f
				ta = ta << 27
				mem32[out + 180] = ta

				// DW46 (out+184): REGISTER_COUNT[31:24] (clamped >= 4)
				ta = mem32[desc + ComputeDesc.reg_count]
				if ta <u 4 then
					ta = 4
				end
				ta = ta & 0xff
				ta = ta << 24
				mem32[out + 184] = ta

				// DW47 (out+188): SASS_VERSION[31:24] = 0x30
				movi @ta, nvr.QMD_SASS_VER_PREVOLTA << 24
				mem32[out + 188] = ta

				rv = 0
				goto .pq_ret
			end

			// DW4 (bits 128..159): SM_GLOBAL_CACHING_ENABLE (bit 134 -> DW4[6])
			// v2.1 & v2.2 also have SEMAPHORE_RELEASE_ENABLE0 (bit 138 -> DW4[10])
			ta = 1 << 6
			if ver ~= nvr.QMD_VER_30 then
				tb := flg
				tb = tb & QMD_FLAG_ENABLE_SEM0
				if tb ~= 0 then
					ta = ta | (1 << 10)
				end
			end
			mem32[out + 16] = ta

			// DW5 (bits 160..191): INVALIDATE_*_CACHE bits [191:186] -> DW5[31:26] = 0xfc000000
			tb := flg
			tb = tb & QMD_FLAG_INV_CACHES
			if tb ~= 0 then
				movi @ta, 0xfc000000
				mem32[out + 20] = ta
			end

			// DW11 (bits 352..383):
			//   bit 366 (DW11[14]) = RELEASE_MEMBAR_TYPE (v2.1/v2.2: 1=FE_SYSMEMBAR)
			//   bits 369:368 (DW11[17:16]) = CWD_MEMBAR_TYPE = 1 (L1_SYSMEMBAR)
			//   bit 378 (DW11[26]) = API_VISIBLE_CALL_LIMIT = 1 (NO_CHECK)
			movi @ta, (1 << 16) | (1 << 26)
			if ver ~= nvr.QMD_VER_30 then
				tb := flg
				tb = tb & QMD_FLAG_ENABLE_SEM0
				if tb ~= 0 then
					ta = ta | (1 << 14)
				end
			end
			mem32[out + 44] = ta

			// DW12..14: CTA_RASTER_WIDTH, HEIGHT[15:0], DEPTH[15:0]
			ta = mem32[desc + ComputeDesc.grid_x]
			mem32[out + 48] = ta
			ta = mem32[desc + ComputeDesc.grid_y]
			if ta == 0 then
				ta = 1
			end
			ta = ta & 0xffff
			mem32[out + 52] = ta
			ta = mem32[desc + ComputeDesc.grid_z]
			if ta == 0 then
				ta = 1
			end
			ta = ta & 0xffff
			mem32[out + 56] = ta

			// DW17 (bits 544..575): SHARED_MEMORY_SIZE[17:0] (rounded up to 0x100)
			//   v2.2/v3.0 add MIN/MAX_SM_CONFIG_SHARED_MEM_SIZE; v2.1 leaves them 0.
			ta = mem32[desc + ComputeDesc.shared_bytes]
			if ta ~= 0 then
				ta = ta + 0xff
				movi @tb, 0x3ff00
				ta = ta & tb
			end
			if ver ~= nvr.QMD_VER_21 then
				tb = mem32[desc + ComputeDesc.min_smem_cfg]
				if tb == 0 then
					tb = nvr.QMD_SMEM_CFG_8K
				end
				if ver == nvr.QMD_VER_30 then
					tb = tb & 0x3f
				else
					tb = tb & 0x7f
				end
				tb = tb << 18
				ta = ta | tb
				tb = mem32[desc + ComputeDesc.max_smem_cfg]
				if tb == 0 then
					if ver == nvr.QMD_VER_22 then
						tb = nvr.QMD_SMEM_CFG_96K
					else
						tb = nvr.QMD_SMEM_CFG_64K
					end
				end
				if ver == nvr.QMD_VER_30 then
					tb = tb & 0x3f
				else
					tb = tb & 0x7f
				end
				tb = tb << 25
				ta = ta | tb
			end
			mem32[out + 68] = ta

			// DW18 (bits 576..607): QMD_VERSION[3:0] | QMD_MAJOR_VERSION[7:4] | CTA_THREAD_DIMENSION0[31:16]
			if ver == nvr.QMD_VER_21 then
				ta = nvr.QMD_VER_2_1_MINOR | (nvr.QMD_VER_2_1_MAJOR << 4)
			elseif ver == nvr.QMD_VER_22 then
				ta = nvr.QMD_VER_2_2_MINOR | (nvr.QMD_VER_2_2_MAJOR << 4)
			else
				ta = nvr.QMD_VER_3_0_MINOR | (nvr.QMD_VER_3_0_MAJOR << 4)
			end
			tb = mem32[desc + ComputeDesc.block_x]
			tb = tb & 0xffff
			tb = tb << 16
			ta = ta | tb
			mem32[out + 72] = ta

			// DW19 (bits 608..639): CTA_THREAD_DIMENSION1[15:0] | CTA_THREAD_DIMENSION2[31:16]
			ta = mem32[desc + ComputeDesc.block_y]
			if ta == 0 then
				ta = 1
			end
			ta = ta & 0xffff
			tb = mem32[desc + ComputeDesc.block_z]
			if tb == 0 then
				tb = 1
			end
			tb = tb & 0xffff
			tb = tb << 16
			ta = ta | tb
			mem32[out + 76] = ta

			// DW20 (bits 640..671):
			//   CONSTANT_BUFFER_VALID(0) [0] = 1 (when cb0_va != 0)
			//   v2.2/v3.0 add REGISTER_COUNT_V [16:8] & TARGET_SM_CONFIG_SHARED_MEM_SIZE
			//   v2.1 puts 8-bit REGISTER_COUNT at DW30[31:24] instead.
			ta = 0
			tb = mem64[desc + ComputeDesc.cb0_va]
			if tb ~= 0 then
				ta = 1
			end
			if ver == nvr.QMD_VER_21 then
				mem32[out + 80] = ta
				tb = mem32[desc + ComputeDesc.reg_count]
				if tb <u 4 then
					tb = 4
				end
				tb = tb & 0xff
				tb = tb << 24
				mem32[out + 120] = tb
			else
				tb = mem32[desc + ComputeDesc.reg_count]
				if tb <u 4 then
					tb = 4
				end
				tb = tb & 0x1ff
				tb = tb << 8
				ta = ta | tb
				tb = mem32[desc + ComputeDesc.tgt_smem_cfg]
				if tb == 0 then
					tb = nvr.QMD_SMEM_CFG_8K
				end
				if ver == nvr.QMD_VER_30 then
					tb = tb & 0x3f
				else
					tb = tb & 0x7f
				end
				tb = tb << 17
				ta = ta | tb
				if ver == nvr.QMD_VER_30 then
					tb = mem32[desc + ComputeDesc.shared_bytes]
					if tb ~= 0 then
						ta = ta | (1 << 23)
					end
				end
				mem32[out + 80] = ta
			end

			// BARRIER_COUNT: v2.1/v2.2 DW29[31:27] (out+116), v3.0 DW23[31:27] (out+92)
			ta = mem32[desc + ComputeDesc.barrier_count]
			ta = ta & 0x1f
			ta = ta << 27
			if ver ~= nvr.QMD_VER_30 then
				mem32[out + 116] = ta
			else
				mem32[out + 92] = ta
			end

			// Release Semaphore 0 (when QMD_FLAG_ENABLE_SEM0 set)
			tb := flg
			tb = tb & QMD_FLAG_ENABLE_SEM0
			if tb ~= 0 then
				if ver ~= nvr.QMD_VER_30 then
					// v2.1/v2.2: DW23=ADDR_LO, DW24[7:0]=ADDR_HI, DW24[31]=STRUCT_SZ (1=1W, 0=4W), DW25=PAYLOAD
					ta = mem64[desc + ComputeDesc.sem_va]
					mem32[out + 92] = ta
					ta = ta >> 32
					ta = ta & 0xff
					tb := flg
					tb = tb & QMD_FLAG_SEM0_ONE_WORD
					if tb ~= 0 then
						movi @tb, 0x80000000
						ta = ta | tb
					end
					mem32[out + 96] = ta
					ta = mem64[desc + ComputeDesc.sem_payload]
					mem32[out + 100] = ta
				else
					// v3.0: DW24=ADDR_LO, DW25[7:0]=ADDR_HI, DW25[19]=MEMBAR(1=FE_SYSMEMBAR),
					//       DW25[23]=ENABLE(1), DW25[29]=PAYLOAD64B, DW25[31:30]=STRUCT_SZ (1=1W, 0=4W)
					//       DW26=PAYLOAD_LO, DW27=PAYLOAD_HI
					ta = mem64[desc + ComputeDesc.sem_va]
					mem32[out + 96] = ta
					ta = ta >> 32
					ta = ta & 0xff
					movi @tb, (1 << 19) | (1 << 23)
					ta = ta | tb
					tb := flg
					tb = tb & QMD_FLAG_SEM0_64BIT
					if tb ~= 0 then
						movi @tb, 1 << 29
						ta = ta | tb
					end
					tb := flg
					tb = tb & QMD_FLAG_SEM0_ONE_WORD
					if tb ~= 0 then
						movi @tb, 1 << 30
						ta = ta | tb
					end
					mem32[out + 100] = ta
					ta = mem64[desc + ComputeDesc.sem_payload]
					mem32[out + 104] = ta
					ta = ta >> 32
					mem32[out + 108] = ta
				end
			end

			// DW32..33 (out+128..132): CONSTANT_BUFFER 0 (49-bit VA, INVALIDATE=1, SIZE_SHIFTED4)
			ta = mem64[desc + ComputeDesc.cb0_va]
			if ta ~= 0 then
				mem32[out + 128] = ta
				ta = ta >> 32
				movi @tb, 0x1ffff
				ta = ta & tb
				movi @tb, 1 << 18 // CONSTANT_BUFFER_INVALIDATE(0)
				ta = ta | tb
				tb = mem32[desc + ComputeDesc.cb0_bytes]
				if tb == 0 then
					tb = nvr.CB0_SIZE
				end
				tb = tb >> 4
				tb = tb & 0x1fff
				tb = tb << 19
				ta = ta | tb
				mem32[out + 132] = ta
			end

			// Program entry: v2.1 uses 32-bit DW8 PROGRAM_OFFSET; v2.2/v3.0 use 49-bit DW48..49 PROGRAM_ADDRESS
			ta = mem64[desc + ComputeDesc.prog_va]
			if ver == nvr.QMD_VER_21 then
				mem32[out + 32] = ta
			else
				mem32[out + 192] = ta
				ta = ta >> 32
				movi @tb, 0x1ffff
				ta = ta & tb
				mem32[out + 196] = ta
			end

			rv = 0
			.pq_ret:
		end
		ret
	end

// pack_cb0(out_cb0, bufs_u64, num_bufs, unifs_u32, num_unifs) -> i64
pack_cb0:
	do
		let out @ abi.arg0, bufs @ abi.arg1, nbufs @ abi.arg2
		let unifs @ abi.arg3, nunifs @ abi.arg4
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		if out == 0 then
			rv = gt.GPU_ERR_INVALID
			ret
		end
		if nbufs >u 4 then
			rv = gt.GPU_ERR_INVALID
			ret
		end
		if nunifs >u 64 then
			rv = gt.GPU_ERR_INVALID
			ret
		end
		// Zero 512 bytes
		ta = 0
		tb = 0
		while ta <u nvr.CB0_SIZE do
			mem64[out + ta] = tb
			ta = ta + 8
		end
		// Copy buffer VAs to [0x00..0x1f]
		if bufs ~= 0 then
			ta = 0
			while ta <u nbufs do
				tb := ta
				tb = tb << 3
				ta = mem64[bufs + tb]
				mem64[out + tb] = ta
				ta := tb
				ta = ta >> 3
				ta = ta + 1
			end
		end
		// Copy uniforms to [0x20..0x11f]
		if unifs ~= 0 then
			ta = 0
			while ta <u nunifs do
				tb := ta
				tb = tb << 2
				ta = mem32[unifs + tb]
				tb = tb + nvr.CB0_UNIF_BASE
				mem32[out + tb] = ta
				tb = tb - nvr.CB0_UNIF_BASE
				ta := tb
				ta = ta >> 2
				ta = ta + 1
			end
		end
		rv = 0
		ret
	end

// emit_init_windows(stream, subch, cls_compute) -> i64
//   SET_OBJECT(cls_compute)
//   Kepler/Maxwell (< 0xc0c0): 32-bit SET_SHADER_SHARED/LOCAL_MEMORY_WINDOW (0x0214 / 0x077c)
//   Pascal..Ada    (>= 0xc0c0): 64-bit SET_SHADER_SHARED/LOCAL_MEMORY_WINDOW_A/B (0x02a0 / 0x07b0)
//   Maxwell/Pascal (0xb0c0..0xc1c0): SET_SELECT_MAXWELL_TEXTURE_HEADERS = 1 (0x0218)
emit_init_windows:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, ta @ abi.t0, rv @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			let st @ abi.s0, sc @ abi.s1, cls @ abi.s2
			st := a0
			sc := a1
			cls := a2
			invoke nvcmd.set_object
			if rv ~= 0 then
				goto .iw_ret
			end
			movi @ta, nvr.CLS_PASCAL_COMPUTE_A
			if cls <u ta then
				a0 := st
				a1 := sc
				a2 = nvr.MTH_CS_PREVOLTA_SET_SHARED_MEM_WINDOW
				movi @a3, nvr.SHADER_SHARED_WINDOW_VA
				invoke nvcmd.inc1
				if rv ~= 0 then
					goto .iw_ret
				end
				a0 := st
				a1 := sc
				a2 = nvr.MTH_CS_PREVOLTA_SET_LOCAL_MEM_WINDOW
				movi @a3, nvr.SHADER_LOCAL_WINDOW_VA
				invoke nvcmd.inc1
				if rv ~= 0 then
					goto .iw_ret
				end
			else
				a0 := st
				a1 := sc
				a2 = nvr.MTH_CS_SET_SHARED_MEM_WINDOW_A
				a3 = 0
				movi @a4, nvr.SHADER_SHARED_WINDOW_VA
				invoke nvcmd.inc2
				if rv ~= 0 then
					goto .iw_ret
				end
				a0 := st
				a1 := sc
				a2 = nvr.MTH_CS_SET_LOCAL_MEM_WINDOW_A
				a3 = 0
				movi @a4, nvr.SHADER_LOCAL_WINDOW_VA
				invoke nvcmd.inc2
				if rv ~= 0 then
					goto .iw_ret
				end
			end
			movi @ta, nvr.CLS_MAXWELL_COMPUTE_A
			if cls >=u ta then
				movi @ta, nvr.CLS_VOLTA_COMPUTE_A
				if cls <u ta then
					a0 := st
					a1 := sc
					a2 = nvr.MTH_CS_SET_MAXWELL_TEX_HDR
					a3 = 1
					invoke nvcmd.inc1
				end
			end
			.iw_ret:
		end
		ret
	end

// emit_program_region(stream, subch, prog_va) -> i64
// Sets SET_PROGRAM_REGION_A = (prog_va >> 32) & 0x1ffff, SET_PROGRAM_REGION_B = 0
// so QMD v0.6/v1.7/v2.1 32-bit PROGRAM_OFFSET = prog_va & 0xffffffff works at any GPU VA (< 512 TiB).
emit_program_region:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, ta @ abi.t0, rv @ abi.ret0
		frame save abi.lr, align 16
			ta := a2
			ta = ta >> 49
			if ta ~= 0 then
				rv = gt.GPU_ERR_INVALID
				goto .epr_ret
			end
			a3 := a2
			a3 = a3 >> 32
			movi @ta, 0x1ffff
			a3 = a3 & ta
			a4 = 0
			a2 = nvr.MTH_CS_SET_PROGRAM_REGION_A
			invoke nvcmd.inc2
			.epr_ret:
		end
		ret
	end

// emit_dispatch(stream, subch, cls_compute, qmd_va) -> i64
// Validates qmd_va 256B aligned & < 1 TiB; emits SEND_PCAS_A + SEND_SIGNALING_PCAS_B (v2.2) or PCAS2_B (v3.0).
emit_dispatch:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let ta @ abi.t0, rv @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			let st @ abi.s0, sc @ abi.s1, cls @ abi.s2
			st := a0
			sc := a1
			cls := a2
			// Check 256B alignment and < 1 TiB (bits [63:40] == 0)
			ta := a3
			ta = ta & 0xff
			if ta ~= 0 then
				rv = gt.GPU_ERR_INVALID
				goto .ed_ret
			end
			ta := a3
			ta = ta >> 40
			if ta ~= 0 then
				rv = gt.GPU_ERR_INVALID
				goto .ed_ret
			end
			// SEND_PCAS_A = qmd_va >> 8
			a0 := st
			a1 := sc
			a2 = nvr.MTH_CS_SEND_PCAS_A
			a3 = a3 >> 8
			invoke nvcmd.inc1
			if rv ~= 0 then
				goto .ed_ret
			end
			// Volta/Turing (< 0xc6c0): SEND_SIGNALING_PCAS_B (0x02bc) = 3
			// Ampere/Ada   (>= 0xc6c0): SEND_SIGNALING_PCAS2_B (0x02c0) = 3
			a0 := st
			a1 := sc
			movi @ta, nvr.CLS_AMPERE_COMPUTE_A
			if cls <u ta then
				a2 = nvr.MTH_CS_SEND_SIGNALING_PCAS_B
				a3 = nvr.PCAS_B_INVALIDATE_SCHEDULE
			else
				a2 = nvr.MTH_CS_SEND_SIGNALING_PCAS2_B
				a3 = nvr.PCAS2_B_INVALIDATE_COPY_SCHEDULE
			end
			invoke nvcmd.inc1
			.ed_ret:
		end
		ret
	end

emit_barrier:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, align 16
			let st @ abi.s0, sc @ abi.s1
			st := a0
			sc := a1
			a2 = nvr.MTH_WAIT_FOR_IDLE
			a3 = 0
			invoke nvcmd.inc1
			if rv ~= 0 then
				goto .eb_ret
			end
			a0 := st
			a1 := sc
			a2 = nvr.MTH_CS_INVALIDATE_SHADER_CACHES_NO_WFI
			movi @a3, nvr.INV_CACHE_ALL
			invoke nvcmd.inc1
			.eb_ret:
		end
		ret
	end

// emit_write32(stream, subch, va, val32) -> i64
// Atomic 5-dword legacy REPORT_SEMAPHORE_A..D 1-word release.
emit_write32:
	do
		let st @ abi.arg0, sc @ abi.arg1, va @ abi.arg2, val32 @ abi.arg3
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		ta = mem32[st + nvcmd.PushStream.err]
		if ta ~= 0 then
			rv = sext32(ta)
			ret
		end
		ta = mem32[st + nvcmd.PushStream.pos_dw]
		ta = ta + 5
		tb = mem32[st + nvcmd.PushStream.cap_dw]
		if ta >u tb then
			ta = gt.GPU_ERR_OVERFLOW
			mem32[st + nvcmd.PushStream.err] = ta
			rv = gt.GPU_ERR_OVERFLOW
			ret
		end
		tb = mem32[st + nvcmd.PushStream.pos_dw]
		tb = tb + 5
		mem32[st + nvcmd.PushStream.pos_dw] = tb
		tb = tb - 5
		tb = tb << 2
		rv = mem64[st + nvcmd.PushStream.base]
		rv = rv + tb
		movi @ta, (nvr.PB_OP_INC << nvr.PB_OP_SHIFT) | (4 << nvr.PB_COUNT_SHIFT) | (nvr.MTH_CS_REPORT_SEM_A >> 2)
		tb := sc
		tb = tb & 7
		tb = tb << nvr.PB_SUBCH_SHIFT
		ta = ta | tb
		mem32[rv] = ta
		ta := va
		ta = ta >> 32
		ta = ta & 0xff
		mem32[rv + 4] = ta
		mem32[rv + 8] = va
		mem32[rv + 12] = val32
		movi @ta, nvr.REPORT_SEM_D_OP_RELEASE | nvr.REPORT_SEM_D_STRUCT_ONE_WORD
		mem32[rv + 16] = ta
		rv = 0
		ret
	end

// emit_write64(stream, subch, cls_compute, va, val64) -> i64
// Uses Ampere+ 64-bit report semaphore (0x0158..0x0168, 6 dwords) when cls >= 0xc6c0,
// or two 32-bit report semaphores (10 dwords) on Volta/Turing.
emit_write64:
	do
		let st @ abi.arg0, sc @ abi.arg1, cls @ abi.arg2
		let va @ abi.arg3, val64 @ abi.arg4
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		frame save abi.s0, align 16
			let pos @ abi.s0
			ta = mem32[st + nvcmd.PushStream.err]
			if ta ~= 0 then
				rv = sext32(ta)
				goto .ew64_ret
			end
			movi @ta, nvr.CLS_AMPERE_COMPUTE_A
			if cls >=u ta then
				pos = mem32[st + nvcmd.PushStream.pos_dw]
				ta := pos
				ta = ta + 6
				tb = mem32[st + nvcmd.PushStream.cap_dw]
				if ta >u tb then
					ta = gt.GPU_ERR_OVERFLOW
					mem32[st + nvcmd.PushStream.err] = ta
					rv = gt.GPU_ERR_OVERFLOW
					goto .ew64_ret
				end
				ta := pos
				ta = ta + 6
				mem32[st + nvcmd.PushStream.pos_dw] = ta
				tb := pos
				tb = tb << 2
				rv = mem64[st + nvcmd.PushStream.base]
				rv = rv + tb
				movi @ta, (nvr.PB_OP_INC << nvr.PB_OP_SHIFT) | (5 << nvr.PB_COUNT_SHIFT) | (nvr.MTH_CS_SEM_PAYLOAD_LO >> 2)
				tb := sc
				tb = tb & 7
				tb = tb << nvr.PB_SUBCH_SHIFT
				ta = ta | tb
				mem32[rv] = ta
				mem32[rv + 4] = val64
				ta := val64
				ta = ta >> 32
				mem32[rv + 8] = ta
				mem32[rv + 12] = va
				ta := va
				ta = ta >> 32
				ta = ta & 0xff
				mem32[rv + 16] = ta
				movi @ta, nvr.CS_SEM_EXEC_OP_RELEASE | nvr.CS_SEM_EXEC_STRUCT_TWO_WORDS | nvr.CS_SEM_EXEC_PAYLOAD_64BIT
				mem32[rv + 20] = ta
				rv = 0
			else
				pos = mem32[st + nvcmd.PushStream.pos_dw]
				ta := pos
				ta = ta + 10
				tb = mem32[st + nvcmd.PushStream.cap_dw]
				if ta >u tb then
					ta = gt.GPU_ERR_OVERFLOW
					mem32[st + nvcmd.PushStream.err] = ta
					rv = gt.GPU_ERR_OVERFLOW
					goto .ew64_ret
				end
				ta := pos
				ta = ta + 10
				mem32[st + nvcmd.PushStream.pos_dw] = ta
				tb := pos
				tb = tb << 2
				rv = mem64[st + nvcmd.PushStream.base]
				rv = rv + tb
				movi @ta, (nvr.PB_OP_INC << nvr.PB_OP_SHIFT) | (4 << nvr.PB_COUNT_SHIFT) | (nvr.MTH_CS_REPORT_SEM_A >> 2)
				tb := sc
				tb = tb & 7
				tb = tb << nvr.PB_SUBCH_SHIFT
				ta = ta | tb
				mem32[rv] = ta
				tb := va
				tb = tb >> 32
				tb = tb & 0xff
				mem32[rv + 4] = tb
				mem32[rv + 8] = va
				mem32[rv + 12] = val64
				movi @tb, nvr.REPORT_SEM_D_OP_RELEASE | nvr.REPORT_SEM_D_STRUCT_ONE_WORD
				mem32[rv + 16] = tb
				mem32[rv + 20] = ta
				ta := va
				ta = ta + 4
				tb := ta
				tb = tb >> 32
				tb = tb & 0xff
				mem32[rv + 24] = tb
				mem32[rv + 28] = ta
				ta := val64
				ta = ta >> 32
				mem32[rv + 32] = ta
				movi @tb, nvr.REPORT_SEM_D_OP_RELEASE | nvr.REPORT_SEM_D_STRUCT_ONE_WORD
				mem32[rv + 36] = tb
				rv = 0
			end
			.ew64_ret:
		end
		ret
	end

// emit_timestamp(stream, subch, va) -> i64
// 4-word REPORT_SEMAPHORE write: GPU writes {0, 0, timestamp_lo, timestamp_hi} to va.
emit_timestamp:
	do
		let st @ abi.arg0, sc @ abi.arg1, va @ abi.arg2
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		ta = mem32[st + nvcmd.PushStream.err]
		if ta ~= 0 then
			rv = sext32(ta)
			ret
		end
		ta = mem32[st + nvcmd.PushStream.pos_dw]
		ta = ta + 5
		tb = mem32[st + nvcmd.PushStream.cap_dw]
		if ta >u tb then
			ta = gt.GPU_ERR_OVERFLOW
			mem32[st + nvcmd.PushStream.err] = ta
			rv = gt.GPU_ERR_OVERFLOW
			ret
		end
		tb = mem32[st + nvcmd.PushStream.pos_dw]
		tb = tb + 5
		mem32[st + nvcmd.PushStream.pos_dw] = tb
		tb = tb - 5
		tb = tb << 2
		rv = mem64[st + nvcmd.PushStream.base]
		rv = rv + tb
		movi @ta, (nvr.PB_OP_INC << nvr.PB_OP_SHIFT) | (4 << nvr.PB_COUNT_SHIFT) | (nvr.MTH_CS_REPORT_SEM_A >> 2)
		tb := sc
		tb = tb & 7
		tb = tb << nvr.PB_SUBCH_SHIFT
		ta = ta | tb
		mem32[rv] = ta
		ta := va
		ta = ta >> 32
		ta = ta & 0xff
		mem32[rv + 4] = ta
		mem32[rv + 8] = va
		ta = 0
		mem32[rv + 12] = ta
		movi @ta, nvr.REPORT_SEM_D_OP_RELEASE | nvr.REPORT_SEM_D_STRUCT_FOUR_WORDS
		mem32[rv + 16] = ta
		rv = 0
		ret
	end
end
