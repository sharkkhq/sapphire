// std/display/intel.asm — Layer 1: Freestanding Intel Gen9–Xe3 Display Engine Core
// Covers Gen9 (Skylake–Comet/Broxton/Apollo/Gemini/Amber Lake), Gen11 (Ice/Elkhart/Jasper Lake),
// Gen12 (Tiger/Rocket/Alder/Raptor Lake, DG1), Xe (Arc Alchemist/Meteor/Arrow Lake),
// Xe2 (Lunar Lake, Arc Battlemage), and Xe3 (Panther Lake/Wildcat Lake/Nova Lake-U).
// Note: GOP Universal Plane display floor is Gen9 Skylake (0x19xx); Gen8 Broadwell
// (0x16xx) uses legacy byte stride (DSPASTRIDE) rather than 64B Universal Plane stride (<< 6).
// Implements zero-modeset UEFI GOP pipe/plane discovery (Pipes A–C on Gen9/11, A–D on Gen12+),
// atomic VBlank page-flip, PCH GMBUS I2C EDID read, DisplayPort AUX I2C-over-AUX EDID read
// (with DEFER retry), and DPCD native read, feeding `std/display/edid.asm` & `std/display/dpcd.asm`.
// Dependencies: std/abi/pci.asm, std/mem.asm, std/display/edid.asm, std/display/dpcd.asm
// Regions: text (0 bytes on import, zero hidden globals, --no-simd, pin-safe)

module_version 1, 0, 0

import "std/abi/pci.asm" as pci
import "std/mem.asm" as mem
import "std/display/edid.asm" as edid
import "std/display/dpcd.asm" as dpcd

// Status / Error Codes
OK = 0
ERR_INVALID = -1
ERR_RANGE = -2
ERR_NOT_FOUND = -3
ERR_IO = -4
ERR_TIMEOUT = -5
ERR_BUSY = -6

// PCI Identification & Display Generations
PCI_VENDOR_ID = 0x8086

GEN_UNKNOWN = 0 // advise:ignore enum-opportunity
GEN_9 = 1 // Skylake, Kaby Lake, Coffee/Comet Lake, Broxton/Apollo/Gemini/Amber Lake
GEN_11 = 2 // Ice Lake, Elkhart Lake, Jasper Lake
GEN_12 = 3 // Tiger Lake, Rocket Lake, Alder Lake, Raptor Lake, DG1
GEN_XE = 4 // Arc Alchemist, Meteor Lake, Arrow Lake
GEN_XE2 = 5 // Lunar Lake (LNL), Arc Battlemage (BMG)
GEN_XE3 = 6 // Panther Lake (PTL), Wildcat Lake (WCL), Nova Lake-U (NVL-U)

// Display MMIO Register Offsets (within BAR0 GTTMMADR first 2 MiB)
GTTMMADR_MAP_BYTES = 0x00200000

// Pipe & Primary Plane 1 Registers (Pipes A=0, B=1, C=2, D=3; stride 0x1000)
// Gen9/Gen11 expose 3 pipes (A..C); Gen12+ (Gen12/Xe/Xe2/Xe3) expose 4 pipes (A..D).
PIPE_COUNT_GEN9 = 3
PIPE_COUNT = 4
PIPE_STRIDE = 0x1000

REG_PIPESRC_BASE = 0x6001c // (h_active - 1) << 16 | (v_active - 1)
REG_PIPECONF_BASE = 0x70008 // bit 31 = PIPECONF_ENABLE
REG_PIPE_FRMCOUNT_BASE = 0x70040 // PIPE_FRMCOUNT_G4X VBlank frame counter
REG_PLANE_CTL_BASE = 0x70180 // Universal Primary Plane 1 control
REG_PLANE_STRIDE_BASE = 0x70188 // Primary Plane 1 stride (64B chunks when linear)
REG_PLANE_SURF_BASE = 0x7019c // Primary Plane 1 GGTT surface address (arms flip)
REG_PLANE_SURFLIVE_BASE = 0x701ac // Primary Plane 1 live latched GGTT surface address

PIPECONF_ENABLE = 0x80000000 // bit 31
PIPECONF_STATE = 0x40000000 // bit 30
PLANE_CTL_ENABLE = 0x80000000 // bit 31
PLANE_SURF_ADDR_MASK = 0xfffff000 // 4 KiB-aligned 32-bit GGTT surface address

// PCH GMBUS I2C Registers (0xC5100..0xC5120)
REG_GMBUS0 = 0xc5100 // Clock / Pin Pair Select
REG_GMBUS1 = 0xc5104 // Command / Status
REG_GMBUS2 = 0xc5108 // Status
REG_GMBUS3 = 0xc510c // Data Buffer (4 bytes LE)
REG_GMBUS4 = 0xc5110 // Interrupt Mask
REG_GMBUS5 = 0xc5120 // 2-Byte Index

GMBUS_PIN_MASK = 0x1f
GMBUS_SW_CLR_INT = 0x80000000 // bit 31
GMBUS_SW_RDY = 0x40000000 // bit 30
GMBUS_CYCLE_WAIT = 0x02000000 // bit 25 (1 << 25)
GMBUS_CYCLE_INDEX = 0x04000000 // bit 26 (2 << 25)
GMBUS_CYCLE_STOP = 0x08000000 // bit 27 (4 << 25)
GMBUS_SLAVE_READ = 0x00000001 // bit 0

GMBUS_HW_WAIT_PHASE = 0x00004000 // bit 14
GMBUS_HW_RDY = 0x00000800 // bit 11
GMBUS_SATOER = 0x00000400 // bit 10 (NAK / Slave Address Timeout Error)
GMBUS_ACTIVE = 0x00000200 // bit 9

// DisplayPort AUX Channel Registers (DDI A..E: 0x64010 + port * 0x100)
REG_DP_AUX_CTL_BASE = 0x64010
REG_DP_AUX_DATA1_BASE = 0x64014
DP_AUX_PORT_STRIDE = 0x100
DP_AUX_MAX_PORTS = 5

DP_AUX_CTL_SEND_BUSY = 0x80000000 // bit 31
DP_AUX_CTL_DONE = 0x40000000 // bit 30 (W1C)
DP_AUX_CTL_TIMEOUT_ERR = 0x10000000 // bit 28 (W1C)
DP_AUX_CTL_TIMEOUT_MAX = 0x0c000000 // bits 27:26 = 3 (max timeout)
DP_AUX_CTL_RX_ERR = 0x02000000 // bit 25 (W1C)
DP_AUX_CTL_MSG_SZ_SHIFT = 20
DP_AUX_CTL_MSG_SZ_MASK = 0x01f00000 // bits 24:20
DP_AUX_CTL_PRECHARGE = 0x00050020 // 5*2us precharge + 32 sync pulses
DP_AUX_CTL_W1C_MASK = DP_AUX_CTL_DONE | DP_AUX_CTL_TIMEOUT_ERR | DP_AUX_CTL_RX_ERR

// EDID Source Tags
EDID_SRC_NONE = 0 // advise:ignore enum-opportunity
EDID_SRC_DP_AUX = 1
EDID_SRC_GMBUS = 2

// Bounded Polling & Retry Limits (0% busy-spin; sleep between polls)
FLIP_MAX_POLLS = 64
FLIP_POLL_NS = 1000000 // 1 ms
GMBUS_MAX_POLLS = 200
GMBUS_POLL_NS = 250000 // 250 us
DP_AUX_MAX_POLLS = 100
DP_AUX_POLL_NS = 100000 // 100 us
DP_AUX_MAX_RETRIES = 8
DP_AUX_DEFER_NS = 400000 // 400 us

// Platform MMIO / Sleep Callback Vtable & Caller-Owned Controller State

struct IntelOps, layout=c
	read32: u64 // +0x00 (io_ctx, reg_off) -> u32
	write32: u64 // +0x08 (io_ctx, reg_off, val32)
	sleep_ns: u64 // +0x10 (io_ctx, delta_ns)
	barrier: u64 // +0x18 (io_ctx)
end
assert IntelOps.SIZE == 32

struct IntelState, layout=c
	ops: u64 // +0x00 const IntelOps*
	io_ctx: u64 // +0x08 opaque context passed to all callbacks
	vendor_id: u16 // +0x10 PCI vendor ID (0x8086)
	device_id: u16 // +0x12 PCI device ID
	gen: u32 // +0x14 GEN_*
	active_pipe: u32 // +0x18 0=Pipe A, 1=Pipe B, 2=Pipe C, 3=Pipe D (Gen12+)
	pipe_active: u32 // +0x1C 1 if active GOP pipe discovered
	width: u32 // +0x20 active pipe width (pixels)
	height: u32 // +0x24 active pipe height (pixels)
	plane_ctl: u32 // +0x28 raw PLANE_CTL
	plane_stride: u32 // +0x2C raw PLANE_STRIDE
	stride_bytes: u32 // +0x30 decoded linear byte stride
	surf_addr: u32 // +0x34 live 4 KiB-aligned GGTT surface address
	frame_count: u32 // +0x38 last observed PIPE_FRMCOUNT_G4X
	flip_count: u32 // +0x3C total completed atomic VBlank page flips
	edid_source: u32 // +0x40 EDID_SRC_*
	edid_port: u32 // +0x44 DP port (0..4) or GMBUS pin pair
	edid_len: u32 // +0x48 valid raw EDID bytes (0, 128, or 256)
	has_edid: u32 // +0x4C 1 if edid_info parsed validly
	has_dpcd: u32 // +0x50 1 if dpcd_raw populated
	dpcd_link_kbps: u32 // +0x54 decoded DPCD max link rate in kbps
	aux_defer_count: u32 // +0x58 total DP AUX DEFER retries observed
	_pad_5c: u32 // +0x5C
	dpcd_raw: u8[16] // +0x60 DPCD 0x0000..0x000F
	edid_info: u8[88] // +0x70 parsed 88-byte edid.EdidInfo
	edid_raw: u8[256] // +0xC8 raw EDID bytes (Block 0 + optional Ext 1)
end
assert edid.EdidInfo.SIZE == 88
assert IntelState.edid_info == 0x70
assert IntelState.edid_raw == 0xc8
assert IntelState.SIZE == 456

// Typed Callback Contracts & Internal/Public Engine Contracts

contract cb_read32
	callback
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 128
		stack_net 0
	end

	contract cb_write32
		callback
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   none
			clobbers  abi.volatile_gp, flags
			stack_max 128
			stack_net 0
		end

		contract cb_sleep
			callback
				inputs    abi.arg0, abi.arg1
				outputs   none
				clobbers  abi.volatile_gp, flags
				stack_max 192
				stack_net 0
			end

			contract cb_barrier
				callback
					inputs    abi.arg0
					outputs   none
					clobbers  abi.volatile_gp, flags
					stack_max 64
					stack_net 0
				end

				contract _check_state_ops
					inputs    abi.arg0
					outputs   abi.ret0
					clobbers  abi.volatile_gp, flags
					stack_max 0
					stack_net 0
				end

				contract _op_rd32
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile_gp, flags
					stack_max 160
					stack_net 0
				end

				contract _op_wr32
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   none
					clobbers  abi.volatile_gp, flags
					stack_max 160
					stack_net 0
				end

				contract _op_sleep
					inputs    abi.arg0, abi.arg1
					outputs   none
					clobbers  abi.volatile_gp, flags
					stack_max 224
					stack_net 0
				end

				contract _op_barrier
					inputs    abi.arg0
					outputs   none
					clobbers  abi.volatile_gp, flags
					stack_max 96
					stack_net 0
				end

				// hydro: function classify_device(vendor_id: u16, device_id: u16): u32
				contract classify_device
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile_gp, flags
					stack_max 0
					stack_net 0
				end

				// hydro: function is_supported_device(vendor_id: u16, device_id: u16, class_code: u8): bool
				contract is_supported_device
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile_gp, flags
					stack_max 32
					stack_net 0
				end

				// hydro: function discover_gop_pipe(state: *IntelState): i64
				contract discover_gop_pipe
					inputs    abi.arg0
					outputs   abi.ret0
					clobbers  abi.volatile_gp, flags
					stack_max 320
					stack_net 0
				end

				// hydro: function flip_surface(state: *IntelState, ggtt_surf_addr: u64): i64
				contract flip_surface
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile_gp, flags
					stack_max 384
					stack_net 0
				end

				contract _gmbus_reset
					inputs    abi.arg0
					outputs   none
					clobbers  abi.volatile_gp, flags
					stack_max 256
					stack_net 0
				end

				contract _gmbus_read_block
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
					outputs   abi.ret0
					clobbers  abi.volatile_gp, flags
					stack_max 384
					stack_net 0
				end

				// hydro: function gmbus_read_edid(state: *IntelState, pin_pair: u32, out_edid: *u8, max_len: usize): (usize, i64)
				contract gmbus_read_edid
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0, abi.ret1
					clobbers  abi.volatile_gp, flags
					stack_max 448
					stack_net 0
				end

				// hydro: function dp_aux_xfer(state: *IntelState, port: u32, cmd_addr: u32, data: *u8, len: usize, is_read: bool): (usize, i64)
				contract dp_aux_xfer
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
					outputs   abi.ret0, abi.ret1
					clobbers  abi.volatile_gp, flags
					stack_max 480
					stack_net 0
				end

				contract _dp_aux_read_block
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0
					clobbers  abi.volatile_gp, flags
					stack_max 608
					stack_net 0
				end

				// hydro: function dp_aux_read_edid(state: *IntelState, port: u32, out_edid: *u8, max_len: usize): (usize, i64)
				contract dp_aux_read_edid
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0, abi.ret1
					clobbers  abi.volatile_gp, flags
					stack_max 672
					stack_net 0
				end

				// hydro: function dp_aux_read_dpcd(state: *IntelState, port: u32, out_dpcd: *u8): i64
				contract dp_aux_read_dpcd
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile_gp, flags
					stack_max 608
					stack_net 0
				end

				// hydro: function probe_edid(state: *IntelState): i64
				contract probe_edid
					inputs    abi.arg0
					outputs   abi.ret0
					clobbers  abi.volatile_gp, flags
					stack_max 864
					stack_net 0
				end

				// Portable Dual-Arch Implementation

				region text, align=16

				// Internal Vtable Dispatch Helpers

				align 4
				_check_state_ops:
					do
						let st @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
						if st == 0 then
							r0 = 0
							ret
						end
						t0 = mem64[st + IntelState.ops]
						if t0 == 0 then
							r0 = 0
							ret
						end
						t1 = mem64[t0 + IntelOps.read32]
						if t1 == 0 then
							r0 = 0
							ret
						end
						t1 = mem64[t0 + IntelOps.write32]
						if t1 == 0 then
							r0 = 0
							ret
						end
						r0 = 1
						ret
					end

				align 4
				_op_rd32:
					do
						let st @ abi.arg0, ops @ abi.t0, fn_p @ abi.t1
						frame save abi.lr, align 16
							ops = mem64[st + IntelState.ops]
							fn_p = mem64[ops + IntelOps.read32]
							st = mem64[st + IntelState.io_ctx]
							invoke_ind @fn_p // advise:contract cb_read32
						end
						ret
					end

				align 4
				_op_wr32:
					do
						let st @ abi.arg0, ops @ abi.t0, fn_p @ abi.t1
						frame save abi.lr, align 16
							ops = mem64[st + IntelState.ops]
							fn_p = mem64[ops + IntelOps.write32]
							st = mem64[st + IntelState.io_ctx]
							invoke_ind @fn_p // advise:contract cb_write32
						end
						ret
					end

				align 4
				_op_sleep:
					do
						let st @ abi.arg0, ops @ abi.t0, fn_p @ abi.t1
						frame save abi.lr, align 16
							ops = mem64[st + IntelState.ops]
							fn_p = mem64[ops + IntelOps.sleep_ns]
							if fn_p ~= 0 then
								st = mem64[st + IntelState.io_ctx]
								invoke_ind @fn_p // advise:contract cb_sleep
							end
						end
						ret
					end

				align 4
				_op_barrier:
					do
						let st @ abi.arg0, ops @ abi.t0, fn_p @ abi.t1
						frame save abi.lr, align 16
							ops = mem64[st + IntelState.ops]
							fn_p = mem64[ops + IntelOps.barrier]
							if fn_p ~= 0 then
								st = mem64[st + IntelState.io_ctx]
								invoke_ind @fn_p // advise:contract cb_barrier
							end
						end
						ret
					end

				// 1. classify_device(arg0=vendor_id, arg1=device_id) -> ret0=GEN_*
				// Note: Broadwell (0x1602..0x162e) is intentionally excluded — it uses legacy byte
				// stride (DSPASTRIDE) rather than 64B Universal Plane stride (<< 6), so the GOP
				// Universal Plane display floor is Gen9 Skylake (0x19xx).
				align 4
				classify_device:
					do
						let ven @ abi.arg0, dev @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
						ven &= 0xffff
						dev &= 0xffff
						movi @t0, PCI_VENDOR_ID
						if ven ~= t0 then
							r0 = GEN_UNKNOWN
							ret
						end

						// Exact / range matches: Gen9 BXT (0x0A84, 0x1A84..0x1A85), AML (0x87C0, 0x87CA),
						// Gen12 DG1 (0x4905..0x4909), Arrow Lake (0xB640), Panther Lake (0xB080..0xB0B0),
						// Wildcat Lake (0xFD80..0xFD81), Nova Lake-U (0xD740..0xD745)
						movi @t0, 0x0a84
						if dev == t0 then
							r0 = GEN_9
							ret
						end
						movi @t0, 0x1a84
						if dev >=u t0 then
							movi @t0, 0x1a85
							if dev <=u t0 then
								r0 = GEN_9
								ret
							end
						end
						movi @t0, 0x87c0
						if dev == t0 then
							r0 = GEN_9
							ret
						end
						movi @t0, 0x87ca
						if dev == t0 then
							r0 = GEN_9
							ret
						end
						movi @t0, 0x4905
						if dev >=u t0 then
							movi @t0, 0x4909
							if dev <=u t0 then
								r0 = GEN_12
								ret
							end
						end
						movi @t0, 0xb640
						if dev == t0 then
							r0 = GEN_XE
							ret
						end
						movi @t0, 0xb080
						if dev >=u t0 then
							movi @t0, 0xb0b0
							if dev <=u t0 then
								r0 = GEN_XE3
								ret
							end
						end
						movi @t0, 0xfd80
						if dev >=u t0 then
							movi @t0, 0xfd81
							if dev <=u t0 then
								r0 = GEN_XE3
								ret
							end
						end
						movi @t0, 0xd740
						if dev >=u t0 then
							movi @t0, 0xd745
							if dev <=u t0 then
								r0 = GEN_XE3
								ret
							end
						end

						// Check 12-bit prefix matches (Apollo Lake 0x5A8x, Gemini Lake 0x318x)
						t1 := dev
						t1 >>= 4
						match t1
							when 0x5a8, 0x318 then
								r0 = GEN_9
								ret
						end

						// Check 8-bit family prefix (dev >> 8)
						t1 := dev
						t1 >>= 8
						match t1
							when 0x19, 0x59, 0x3e, 0x9b then
								r0 = GEN_9
								ret
							when 0x8a, 0x45, 0x4e then
								r0 = GEN_11
								ret
							when 0x9a, 0x4c, 0x46, 0xa7 then
								r0 = GEN_12
								ret
							when 0x56, 0x7d then
								r0 = GEN_XE
								ret
							when 0x64, 0xe2 then
								r0 = GEN_XE2
								ret
						end

						r0 = GEN_UNKNOWN
						ret
					end

				// 2. is_supported_device(arg0=vendor_id, arg1=device_id, arg2=class_code) -> ret0=1/0
				align 4
				is_supported_device:
					do
						let cls @ abi.arg2, r0 @ abi.ret0
						cls &= 0xff
						if cls ~= pci.CLASS_DISPLAY then
							r0 = 0
							ret
						end
						frame save abi.lr, align 16
							invoke classify_device
							if r0 ~= GEN_UNKNOWN then
								r0 = 1
							else
								r0 = 0
							end
						end
						ret
					end

				// 3. discover_gop_pipe(arg0=state*) -> ret0=status
				// Probes Pipes A..C (0..2) on Gen9/Gen11 or A..D (0..3) on Gen12+ left active by UEFI GOP
				// without disturbing PLLs or links.
				align 4
				discover_gop_pipe:
					do
						let st_s @ abi.s0, pipe_s @ abi.s1, poff_s @ abi.s2, w_s @ abi.s3, h_s @ abi.s4
						let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

						frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(found: u64, pipe_limit: u64), align 16
							st_s := a0
							invoke _check_state_ops
							if r0 == 0 then
								r0 = ERR_INVALID
								goto .done
							end

							t0 = 0
							mem32[st_s + IntelState.pipe_active] = t0:32
							mem64[stack + frame.found] = t0

							t0:32 = mem32[st_s + IntelState.gen]
							if t0 >=u GEN_12 then
								t1 = PIPE_COUNT
							else
								t1 = PIPE_COUNT_GEN9
							end
							mem64[stack + frame.pipe_limit] = t1

							pipe_s = 0
							while pipe_s <u PIPE_COUNT do
								t0 = mem64[stack + frame.pipe_limit]
								if pipe_s >=u t0 then
									break
								end
								poff_s := pipe_s
								poff_s <<= 12 // pipe * 0x1000

								// Read PIPECONF (0x70008 + pipe * 0x1000)
								a0 := st_s
								movi @a1, REG_PIPECONF_BASE
								a1 += poff_s
								invoke _op_rd32

								// Reject all-ones bus abort (0xFFFFFFFF)
								movi @t0, 0xffffffff
								if r0:32 == t0:32 then
									pipe_s += 1
									continue
								end

								movi @t0, PIPECONF_ENABLE
								t0 &= r0
								if t0 == 0 then
									pipe_s += 1
									continue
								end

								// Read PIPESRC (0x6001C + pipe * 0x1000): w = ((v>>16)&0x1FFF)+1, h = (v&0x1FFF)+1
								a0 := st_s
								movi @a1, REG_PIPESRC_BASE
								a1 += poff_s
								invoke _op_rd32

								w_s := r0
								w_s >>= 16
								movi @t0, 0x1fff
								w_s &= t0
								w_s += 1

								h_s := r0
								movi @t0, 0x1fff
								h_s &= t0
								h_s += 1

								if w_s <u 64 then
									pipe_s += 1
									continue
								end
								if h_s <u 64 then
									pipe_s += 1
									continue
								end

								// Read Primary Plane 1 control (0x70180 + pipe * 0x1000)
								a0 := st_s
								movi @a1, REG_PLANE_CTL_BASE
								a1 += poff_s
								invoke _op_rd32

								// Record active pipe (prefer pipe with PLANE_CTL_ENABLE set; keep first active fallback)
								movi @t0, PLANE_CTL_ENABLE
								t0 &= r0
								t1 = mem64[stack + frame.found]
								if t1 ~= 0 then
									if t0 == 0 then
										pipe_s += 1
										continue
									end
								end

								mem32[st_s + IntelState.active_pipe] = pipe_s:32
								t1 = 1
								mem32[st_s + IntelState.pipe_active] = t1:32
								mem32[st_s + IntelState.width] = w_s:32
								mem32[st_s + IntelState.height] = h_s:32
								mem32[st_s + IntelState.plane_ctl] = r0:32

								// Read PLANE_STRIDE (0x70188 + pipe * 0x1000): linear stride is in 64-byte chunks
								a0 := st_s
								movi @a1, REG_PLANE_STRIDE_BASE
								a1 += poff_s
								invoke _op_rd32
								mem32[st_s + IntelState.plane_stride] = r0:32
								t1 := r0
								movi @t0, 0x7ff
								t1 &= t0
								t1 <<= 6 // * 64 bytes
								mem32[st_s + IntelState.stride_bytes] = t1:32

								// Read PLANE_SURFLIVE (0x701AC) and fall back to PLANE_SURF (0x7019C)
								a0 := st_s
								movi @a1, REG_PLANE_SURFLIVE_BASE
								a1 += poff_s
								invoke _op_rd32
								movi @t0, PLANE_SURF_ADDR_MASK
								r0 &= t0
								if r0 == 0 then
									a0 := st_s
									movi @a1, REG_PLANE_SURF_BASE
									a1 += poff_s
									invoke _op_rd32
									movi @t0, PLANE_SURF_ADDR_MASK
									r0 &= t0
								end
								mem32[st_s + IntelState.surf_addr] = r0:32

								// Read initial PIPE_FRMCOUNT_G4X (0x70040 + pipe * 0x1000)
								a0 := st_s
								movi @a1, REG_PIPE_FRMCOUNT_BASE
								a1 += poff_s
								invoke _op_rd32
								mem32[st_s + IntelState.frame_count] = r0:32

								t0 = 1
								mem64[stack + frame.found] = t0
								// If PLANE_CTL_ENABLE was set, this is definitively UEFI GOP's live scanout pipe
								t0:32 = mem32[st_s + IntelState.plane_ctl]
								movi @t1, PLANE_CTL_ENABLE
								t0 &= t1
								if t0 ~= 0 then
									break
								end
								pipe_s += 1
							end

							t0 = mem64[stack + frame.found]
							if t0 ~= 0 then
								r0 = OK
							else
								r0 = ERR_NOT_FOUND
							end
							.done:
						end
						ret
					end

				// 4. flip_surface(arg0=state*, arg1=ggtt_surf_addr) -> ret0=status
				// Arms an atomic VBlank-synchronized flip by writing PLANE_SURF and waits for PLANE_SURFLIVE latch.
				align 4
				flip_surface:
					do
						let st_s @ abi.s0, tgt_s @ abi.s1, poff_s @ abi.s2, prev_s @ abi.s3, f0_s @ abi.s4
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

						frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(live_surf: u64, polls: u64), align 16
							st_s := a0
							tgt_s := a1
							invoke _check_state_ops
							if r0 == 0 then
								r0 = ERR_INVALID
								goto .done
							end
							t0:32 = mem32[st_s + IntelState.pipe_active]
							if t0 == 0 then
								r0 = ERR_INVALID
								goto .done
							end
							poff_s:32 = mem32[st_s + IntelState.active_pipe]
							t0:32 = mem32[st_s + IntelState.gen]
							if t0 >=u GEN_12 then
								t1 = PIPE_COUNT
							else
								t1 = PIPE_COUNT_GEN9
							end
							if poff_s >=u t1 then
								r0 = ERR_INVALID
								goto .done
							end
							poff_s <<= 12

							// GGTT surface address must fit in 32 bits and be 4 KiB-aligned
							t0 := tgt_s
							t0 >>= 32
							if t0 ~= 0 then
								r0 = ERR_RANGE
								goto .done
							end
							movi @t0, PLANE_SURF_ADDR_MASK
							tgt_s &= t0

							prev_s:32 = mem32[st_s + IntelState.surf_addr]

							// Snapshot PIPE_FRMCOUNT_G4X before arming flip
							a0 := st_s
							movi @a1, REG_PIPE_FRMCOUNT_BASE
							a1 += poff_s
							invoke _op_rd32
							f0_s := r0

							// Memory barrier before MMIO doorbell write
							a0 := st_s
							invoke _op_barrier

							// Write PLANE_SURF (0x7019C + pipe * 0x1000) to arm atomic VBlank flip
							a0 := st_s
							movi @a1, REG_PLANE_SURF_BASE
							a1 += poff_s
							a2 := tgt_s
							invoke _op_wr32

							// Poll PLANE_SURFLIVE == tgt_s (or PIPE_FRMCOUNT_G4X advance) with bounded sleep
							t0 = FLIP_MAX_POLLS
							mem64[stack + frame.polls] = t0
							while t0 ~= 0 do
								a0 := st_s
								movi @a1, REG_PLANE_SURFLIVE_BASE
								a1 += poff_s
								invoke _op_rd32
								movi @t0, PLANE_SURF_ADDR_MASK
								t1 := r0
								t1 &= t0
								mem64[stack + frame.live_surf] = t1

								a0 := st_s
								movi @a1, REG_PIPE_FRMCOUNT_BASE
								a1 += poff_s
								invoke _op_rd32

								t1 = mem64[stack + frame.live_surf]
								if t1 == tgt_s then
									if tgt_s ~= prev_s then
										mem32[st_s + IntelState.surf_addr] = tgt_s:32
										mem32[st_s + IntelState.frame_count] = r0:32
										t0:32 = mem32[st_s + IntelState.flip_count]
										t0 += 1
										mem32[st_s + IntelState.flip_count] = t0:32
										r0 = OK
										goto .done
									elseif r0 ~= f0_s then
										mem32[st_s + IntelState.surf_addr] = tgt_s:32
										mem32[st_s + IntelState.frame_count] = r0:32
										t0:32 = mem32[st_s + IntelState.flip_count]
										t0 += 1
										mem32[st_s + IntelState.flip_count] = t0:32
										r0 = OK
										goto .done
									end
								end

								a0 := st_s
								movi @a1, FLIP_POLL_NS
								invoke _op_sleep
								t0 = mem64[stack + frame.polls]
								t0 -= 1
								mem64[stack + frame.polls] = t0
							end

							r0 = ERR_TIMEOUT
							.done:
						end
						ret
					end

				// 5. GMBUS I2C Engine (0xC5100..0xC5120)

				align 4
				_gmbus_reset:
					do
						let st_s @ abi.s0
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
						frame save abi.lr, abi.s0, align 16
							st_s := a0
							a0 := st_s
							movi @a1, REG_GMBUS1
							movi @a2, GMBUS_SW_CLR_INT
							invoke _op_wr32

							a0 := st_s
							movi @a1, REG_GMBUS1
							a2 = 0
							invoke _op_wr32

							a0 := st_s
							movi @a1, REG_GMBUS0
							a2 = 0
							invoke _op_wr32
						end
						ret
					end

				// _gmbus_read_block(arg0=state*, arg1=pin_pair, arg2=offset8, arg3=out_buf*, arg4=len) -> ret0=status
				align 4
				_gmbus_read_block:
					do
						let st_s @ abi.s0, pin_s @ abi.s1, off_s @ abi.s2, buf_s @ abi.s3, len_s @ abi.s4
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
						let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

						frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(polls: u64, pos: u64), align 16
							st_s := a0
							pin_s := a1
							pin_s &= GMBUS_PIN_MASK
							off_s := a2
							off_s &= 0xff
							buf_s := a3
							len_s := a4

							if pin_s == 0 then
								r0 = ERR_INVALID
								goto .done
							end
							if len_s == 0 then
								r0 = ERR_INVALID
								goto .done
							end
							if len_s >u 256 then
								r0 = ERR_INVALID
								goto .done
							end

							// Select GMBUS pin pair (100 kHz), disable GMBUS IRQs & 2-byte index
							a0 := st_s
							movi @a1, REG_GMBUS4
							a2 = 0
							invoke _op_wr32

							a0 := st_s
							movi @a1, REG_GMBUS5
							a2 = 0
							invoke _op_wr32

							a0 := st_s
							movi @a1, REG_GMBUS0
							a2 := pin_s
							invoke _op_wr32

							// Issue GMBUS1: SW_RDY | CYCLE_INDEX | CYCLE_WAIT | (len<<16) | (offset<<8) | (0x50<<1) | READ
							movi @a2, GMBUS_SW_RDY | GMBUS_CYCLE_INDEX | GMBUS_CYCLE_WAIT | (dpcd.DDC_EDID_ADDR << 1) | GMBUS_SLAVE_READ
							t0 := len_s
							t0 <<= 16
							a2 |= t0
							t0 := off_s
							t0 <<= 8
							a2 |= t0

							a0 := st_s
							movi @a1, REG_GMBUS1
							invoke _op_wr32

							// Stream 4-byte LE chunks from GMBUS3 while polling GMBUS2.HW_RDY / NAK
							t0 = 0
							mem64[stack + frame.pos] = t0
							while t0 <u len_s do
								t0 = GMBUS_MAX_POLLS
								mem64[stack + frame.polls] = t0
								t1 = 0 // ready flag
								while t1 == 0 do
									a0 := st_s
									movi @a1, REG_GMBUS2
									invoke _op_rd32

									// Check NAK (SATOER bit 10)
									t0 := r0
									movi @t1, GMBUS_SATOER
									t0 &= t1
									if t0 ~= 0 then
										a0 := st_s
										invoke _gmbus_reset
										r0 = ERR_IO
										goto .done
									end

									// Check HW_RDY (bit 11)
									t0 := r0
									movi @t1, GMBUS_HW_RDY
									t0 &= t1
									if t0 ~= 0 then
										t1 = 1
										break
									end

									t0 = mem64[stack + frame.polls]
									if t0 == 0 then
										a0 := st_s
										invoke _gmbus_reset
										r0 = ERR_TIMEOUT
										goto .done
									end
									t0 -= 1
									mem64[stack + frame.polls] = t0

									a0 := st_s
									movi @a1, GMBUS_POLL_NS
									invoke _op_sleep
									t1 = 0
								end

								// Read 32-bit LE data word from GMBUS3
								a0 := st_s
								movi @a1, REG_GMBUS3
								invoke _op_rd32

								// Unpack up to 4 bytes into out_buf[pos..]
								t1 = mem64[stack + frame.pos]
								t0 = 0
								while t0 <u 4 do
									if t1 >=u len_s then
										break
									end
									mem8[buf_s + t1] = r0
									r0 >>= 8
									t1 += 1
									t0 += 1
								end
								mem64[stack + frame.pos] = t1
								t0 := t1
							end

							// Issue GMBUS STOP cycle
							a0 := st_s
							movi @a1, REG_GMBUS1
							movi @a2, GMBUS_SW_RDY | GMBUS_CYCLE_STOP
							invoke _op_wr32

							// Wait briefly for GMBUS2.ACTIVE to clear
							t0 = 32
							mem64[stack + frame.polls] = t0
							while t0 ~= 0 do
								a0 := st_s
								movi @a1, REG_GMBUS2
								invoke _op_rd32
								movi @t1, GMBUS_ACTIVE
								r0 &= t1
								if r0 == 0 then
									break
								end
								t0 = mem64[stack + frame.polls]
								t0 -= 1
								mem64[stack + frame.polls] = t0
								if t0 ~= 0 then
									a0 := st_s
									movi @a1, GMBUS_POLL_NS
									invoke _op_sleep
									t0 = mem64[stack + frame.polls]
								end
							end

							// Release GMBUS pin pair
							a0 := st_s
							movi @a1, REG_GMBUS0
							a2 = 0
							invoke _op_wr32

							r0 = OK
							.done:
						end
						ret
					end

				// gmbus_read_edid(arg0=state*, arg1=pin_pair, arg2=out_edid_buf*, arg3=max_len) -> (ret0=bytes_read, ret1=status)
				align 4
				gmbus_read_edid:
					do
						let st_s @ abi.s0, pin_s @ abi.s1, buf_s @ abi.s2, max_s @ abi.s3
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
						let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0

						frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
							st_s := a0
							pin_s := a1
							buf_s := a2
							max_s := a3

							invoke _check_state_ops
							if r0 == 0 then
								r0 = 0
								r1 = ERR_INVALID
								goto .done
							end
							if buf_s == 0 then
								r0 = 0
								r1 = ERR_INVALID
								goto .done
							end
							if max_s <u 128 then
								r0 = 0
								r1 = ERR_RANGE
								goto .done
							end

							// Read 128-byte Base EDID Block 0 from I2C 0x50 offset 0
							a0 := st_s
							a1 := pin_s
							a2 = 0
							a3 := buf_s
							a4 = 128
							invoke _gmbus_read_block
							if r0 ~= OK then
								r1 := r0
								r0 = 0
								goto .done
							end

							// Verify Block 0 checksum via std/display/edid.asm
							a0 := buf_s
							invoke edid.verify_block
							if r0 == 0 then
								r0 = 0
								r1 = ERR_IO
								goto .done
							end

							// Optional 128-byte Extension Block 1 if edid[126] > 0 and max_len >= 256
							t0 = mem8[buf_s + 126]
							if t0 ~= 0 then
								if max_s >=u 256 then
									a0 := st_s
									a1 := pin_s
									a2 = 128
									a3 := buf_s
									a3 += 128
									a4 = 128
									invoke _gmbus_read_block
									if r0 == OK then
										a0 := buf_s
										a0 += 128
										invoke edid.verify_block
										if r0 ~= 0 then
											r0 = 256
											r1 = OK
											goto .done
										end
									end
								end
							end

							r0 = 128
							r1 = OK
							.done:
						end
						ret
					end

				// 6. DisplayPort AUX Channel (0x64010 + port * 0x100)

				// dp_aux_xfer(arg0=state*, arg1=port, arg2=cmd_addr, arg3=data_ptr, arg4=len, arg5=is_read) -> (ret0=bytes_done, ret1=status)
				// cmd_addr packs ((dpcd.AUX_* << 20) | (addr20 & 0xFFFFF)).
				// Handles DP_AUX_I2C_REPLY_DEFER / AUX_DEFER retries automatically.
				align 4
				dp_aux_xfer:
					do
						let st_s @ abi.s0, ctl_reg @ abi.s1, dat_reg @ abi.s2, retries @ abi.s3, tx_len @ abi.s4
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
						let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1

						frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tx_buf: u8[24], rx_buf: u8[24], data_p: u64, req_len: u64, is_rd: u64, polls: u64, rx_len: u64, cmd: u64), align 16
							st_s := a0
							a1:32 = a1:32
							ctl_reg := a1
							tx_len := a2
							mem64[stack + frame.data_p] = a3
							mem64[stack + frame.req_len] = a4
							a5 &= 0xff
							mem64[stack + frame.is_rd] = a5

							invoke _check_state_ops
							if r0 == 0 then
								r0 = 0
								r1 = ERR_INVALID
								goto .done
							end
							if ctl_reg >=u DP_AUX_MAX_PORTS then
								r0 = 0
								r1 = ERR_INVALID
								goto .done
							end
							t0 = mem64[stack + frame.req_len]
							if t0 >u 16 then
								r0 = 0
								r1 = ERR_RANGE
								goto .done
							end
							if t0 ~= 0 then
								t1 = mem64[stack + frame.data_p]
								if t1 == 0 then
									r0 = 0
									r1 = ERR_INVALID
									goto .done
								end
							end

							// Compute port MMIO offsets: ctl = 0x64010 + port*0x100, data1 = ctl + 4
							t0 := ctl_reg
							t0 <<= 8
							movi @ctl_reg, REG_DP_AUX_CTL_BASE
							ctl_reg += t0
							dat_reg := ctl_reg
							dat_reg += 4

							// Extract 4-bit AUX command & 20-bit address, encode via std/display/dpcd.asm
							t1 := tx_len
							t1 >>= 20
							t1 &= 0x0f
							mem64[stack + frame.cmd] = t1

							a0 := t1
							a1 := tx_len
							movi @t0, 0xfffff
							a1 &= t0
							a2 = mem64[stack + frame.req_len]
							addr_stack @a3, frame.tx_buf
							invoke dpcd.aux_encode_hdr
							if r0 == 0 then
								r0 = 0
								r1 = ERR_INVALID
								goto .done
							end
							tx_len := r0

							// Zero trailing tx_buf padding bytes [tx_len..20)
							addr_stack @t0, frame.tx_buf
							t1 := tx_len
							while t1 <u 20 do
								a0 = 0
								mem8[t0 + t1] = a0
								t1 += 1
							end

							// If write with payload, copy data_ptr[0..req_len-1] after 4-byte header
							t0 = mem64[stack + frame.is_rd]
							if t0 == 0 then
								a2 = mem64[stack + frame.req_len]
								if a2 ~= 0 then
									addr_stack @a0, frame.tx_buf
									a0 += tx_len
									a1 = mem64[stack + frame.data_p]
									invoke mem.copy
									a2 = mem64[stack + frame.req_len]
									tx_len += a2
								end
							end

							// Retry loop for AUX DEFER and transient timeouts
							retries = DP_AUX_MAX_RETRIES
							while retries ~= 0 do
								// 1. Wait for SEND_BUSY to be idle
								t0 = DP_AUX_MAX_POLLS
								mem64[stack + frame.polls] = t0
								t1 = 0
								while t1 == 0 do
									a0 := st_s
									a1 := ctl_reg
									invoke _op_rd32
									movi @t0, DP_AUX_CTL_SEND_BUSY
									r0 &= t0
									if r0 == 0 then
										t1 = 1
										break
									end
									t0 = mem64[stack + frame.polls]
									if t0 == 0 then
										r0 = 0
										r1 = ERR_BUSY
										goto .done
									end
									t0 -= 1
									mem64[stack + frame.polls] = t0
									a0 := st_s
									movi @a1, DP_AUX_POLL_NS
									invoke _op_sleep
									t1 = 0
								end

								// 2. Pack tx_buf big-endian into DATA1..DATA5
								t0 = 0 // byte offset 0, 4, 8, 12, 16
								while t0 <u tx_len do
									addr_stack @t1, frame.tx_buf
									t1 += t0
									a2 = mem8[t1 + 0]
									a2 <<= 24
									a3 = mem8[t1 + 1]
									a3 <<= 16
									a2 |= a3
									a3 = mem8[t1 + 2]
									a3 <<= 8
									a2 |= a3
									a3 = mem8[t1 + 3]
									a2 |= a3

									a0 := st_s
									a1 := dat_reg
									a1 += t0
									mem64[stack + frame.polls] = t0
									invoke _op_wr32
									t0 = mem64[stack + frame.polls]
									t0 += 4
								end

								// 3. Kick DPA_AUX_CH_CTL (clears old W1C status bits and sets SEND_BUSY + tx_len)
								movi @a2, DP_AUX_CTL_SEND_BUSY | DP_AUX_CTL_W1C_MASK | DP_AUX_CTL_TIMEOUT_MAX | DP_AUX_CTL_PRECHARGE
								t0 := tx_len
								t0 <<= DP_AUX_CTL_MSG_SZ_SHIFT
								a2 |= t0
								a0 := st_s
								a1 := ctl_reg
								invoke _op_wr32

								// 4. Poll SEND_BUSY clear
								t0 = DP_AUX_MAX_POLLS
								mem64[stack + frame.polls] = t0
								t1 = 0
								while t1 == 0 do
									a0 := st_s
									a1 := ctl_reg
									invoke _op_rd32
									movi @t0, DP_AUX_CTL_SEND_BUSY
									t0 &= r0
									if t0 == 0 then
										mem64[stack + frame.polls] = r0
										t1 = 1
										break
									end
									t0 = mem64[stack + frame.polls]
									if t0 == 0 then
										r0 = 0
										r1 = ERR_TIMEOUT
										goto .done
									end
									t0 -= 1
									mem64[stack + frame.polls] = t0
									a0 := st_s
									movi @a1, DP_AUX_POLL_NS
									invoke _op_sleep
									t1 = 0
								end

								// Clear W1C status bits using saved status dword from frame.polls
								t0 = mem64[stack + frame.polls]
								movi @a2, DP_AUX_CTL_W1C_MASK
								a2 &= t0
								a0 := st_s
								a1 := ctl_reg
								invoke _op_wr32

								// 5. Check hardware timeout / RX error
								t0 = mem64[stack + frame.polls]
								movi @t1, DP_AUX_CTL_TIMEOUT_ERR | DP_AUX_CTL_RX_ERR
								t1 &= t0
								if t1 ~= 0 then
									a0 := st_s
									movi @a1, DP_AUX_DEFER_NS
									invoke _op_sleep
									retries -= 1
									continue
								end

								// 6. Extract reply message size (1..20 bytes)
								movi @t1, DP_AUX_CTL_MSG_SZ_MASK
								t0 &= t1
								t0 >>= DP_AUX_CTL_MSG_SZ_SHIFT
								if t0 == 0 then
									r0 = 0
									r1 = ERR_IO
									goto .done
								end
								if t0 >u 20 then
									r0 = 0
									r1 = ERR_IO
									goto .done
								end
								mem64[stack + frame.rx_len] = t0

								// 7. Unpack DATA1..DATA5 big-endian into rx_buf[0..rx_len-1]
								t0 = 0
								t1 = mem64[stack + frame.rx_len]
								while t0 <u t1 do
									mem64[stack + frame.polls] = t0
									a0 := st_s
									a1 := dat_reg
									a1 += t0
									invoke _op_rd32
									t0 = mem64[stack + frame.polls]

									addr_stack @t1, frame.rx_buf
									t1 += t0
									a2 := r0
									a2 >>= 24
									mem8[t1 + 0] = a2
									a2 := r0
									a2 >>= 16
									mem8[t1 + 1] = a2
									a2 := r0
									a2 >>= 8
									mem8[t1 + 2] = a2
									mem8[t1 + 3] = r0

									t0 += 4
									t1 = mem64[stack + frame.rx_len]
								end

								// 8. Decode AUX reply header byte rx_buf[0]
								// Native reply = (rx[0] >> 4) & 3; I2C reply = (rx[0] >> 6) & 3
								addr_stack @t1, frame.rx_buf
								a2 = mem8[t1 + 0]
								t0 := a2
								t0 >>= 4
								t0 &= 3 // native_reply

								t1 = mem64[stack + frame.cmd]
								t1 &= 0x08 // bit 3 = 1 for Native, 0 for I2C-over-AUX
								if t1 == 0 then
									if t0 == dpcd.AUX_ACK then
										t0 := a2
										t0 >>= 6
										t0 &= 3 // i2c_reply
									end
								end

								if t0 == dpcd.AUX_DEFER then
									t1:32 = mem32[st_s + IntelState.aux_defer_count]
									t1 += 1
									mem32[st_s + IntelState.aux_defer_count] = t1:32
									a0 := st_s
									movi @a1, DP_AUX_DEFER_NS
									invoke _op_sleep
									retries -= 1
									continue
								end

								if t0 ~= dpcd.AUX_ACK then
									r0 = 0
									r1 = ERR_IO
									goto .done
								end

								// 9. Success: copy received payload bytes if read
								t0 = mem64[stack + frame.is_rd]
								if t0 ~= 0 then
									t1 = mem64[stack + frame.rx_len]
									t1 -= 1 // strip 1-byte AUX reply header
									a2 = mem64[stack + frame.req_len]
									if t1 >u a2 then
										t1 := a2
									end
									mem64[stack + frame.rx_len] = t1
									if t1 ~= 0 then
										a0 = mem64[stack + frame.data_p]
										addr_stack @a1, frame.rx_buf
										a1 += 1
										a2 := t1
										invoke mem.copy
									end
									r0 = mem64[stack + frame.rx_len]
									r1 = OK
									goto .done
								else
									r0 = mem64[stack + frame.req_len]
									r1 = OK
									goto .done
								end
							end

							r0 = 0
							r1 = ERR_TIMEOUT
							.done:
						end
						ret
					end

				// _dp_aux_read_block(arg0=state*, arg1=port, arg2=offset8, arg3=out_128*) -> ret0=status
				// Writes 1-byte I2C offset to 0x50 with MOT, reads 128 bytes in <=16B chunks, sends I2C STOP.
				align 4
				_dp_aux_read_block:
					do
						let st_s @ abi.s0, port_s @ abi.s1, buf_s @ abi.s2, pos_s @ abi.s3, chk_s @ abi.s4
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
						let r0 @ abi.ret0, r1 @ abi.ret1

						frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(off_b: u8[8]), align 16
							st_s := a0
							port_s := a1
							buf_s := a3

							// Step 1: Write 1-byte DDC offset to I2C 0x50 with MOT
							addr_stack @a3, frame.off_b
							mem8[a3 + 0] = a2
							a0 := st_s
							a1 := port_s
							movi @a2, ((dpcd.AUX_I2C_WRITE | dpcd.AUX_I2C_MOT) << 20) | dpcd.DDC_EDID_ADDR
							a4 = 1
							a5 = 0
							invoke dp_aux_xfer
							if r1 ~= OK then
								// Best-effort I2C STOP before returning error
								chk_s := r1
								a0 := st_s
								a1 := port_s
								movi @a2, (dpcd.AUX_I2C_WRITE << 20) | dpcd.DDC_EDID_ADDR
								a3 = 0
								a4 = 0
								a5 = 0
								invoke dp_aux_xfer
								r0 := chk_s
								goto .done
							end

							// Step 2: Read 128 bytes in 16-byte I2C-over-AUX chunks with MOT
							pos_s = 0
							while pos_s <u 128 do
								chk_s = 128
								chk_s -= pos_s
								if chk_s >u 16 then
									chk_s = 16
								end

								a0 := st_s
								a1 := port_s
								movi @a2, ((dpcd.AUX_I2C_READ | dpcd.AUX_I2C_MOT) << 20) | dpcd.DDC_EDID_ADDR
								a3 := buf_s
								a3 += pos_s
								a4 := chk_s
								a5 = 1
								invoke dp_aux_xfer
								if r1 ~= OK then
									chk_s := r1
									a0 := st_s
									a1 := port_s
									movi @a2, (dpcd.AUX_I2C_READ << 20) | dpcd.DDC_EDID_ADDR
									a3 = 0
									a4 = 0
									a5 = 1
									invoke dp_aux_xfer
									r0 := chk_s
									goto .done
								end
								if r0 == 0 then
									r0 = ERR_IO
									goto .done
								end
								pos_s += r0
							end

							// Step 3: Address-only I2C STOP (MOT = 0, len = 0)
							a0 := st_s
							a1 := port_s
							movi @a2, (dpcd.AUX_I2C_READ << 20) | dpcd.DDC_EDID_ADDR
							a3 = 0
							a4 = 0
							a5 = 1
							invoke dp_aux_xfer
							r0 = OK
							.done:
						end
						ret
					end

				// dp_aux_read_edid(arg0=state*, arg1=port, arg2=out_edid_buf*, arg3=max_len) -> (ret0=bytes_read, ret1=status)
				align 4
				dp_aux_read_edid:
					do
						let st_s @ abi.s0, port_s @ abi.s1, buf_s @ abi.s2, max_s @ abi.s3
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
						let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0

						frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
							st_s := a0
							a1:32 = a1:32
							port_s := a1
							buf_s := a2
							max_s := a3

							invoke _check_state_ops
							if r0 == 0 then
								r0 = 0
								r1 = ERR_INVALID
								goto .done
							end
							if port_s >=u DP_AUX_MAX_PORTS then
								r0 = 0
								r1 = ERR_INVALID
								goto .done
							end
							if buf_s == 0 then
								r0 = 0
								r1 = ERR_INVALID
								goto .done
							end
							if max_s <u 128 then
								r0 = 0
								r1 = ERR_RANGE
								goto .done
							end

							// Read 128-byte Base EDID Block 0
							a0 := st_s
							a1 := port_s
							a2 = 0
							a3 := buf_s
							invoke _dp_aux_read_block
							if r0 ~= OK then
								r1 := r0
								r0 = 0
								goto .done
							end

							// Verify Block 0 checksum via std/display/edid.asm
							a0 := buf_s
							invoke edid.verify_block
							if r0 == 0 then
								r0 = 0
								r1 = ERR_IO
								goto .done
							end

							// Optional 128-byte Extension Block 1 if edid[126] > 0 and max_len >= 256
							t0 = mem8[buf_s + 126]
							if t0 ~= 0 then
								if max_s >=u 256 then
									a0 := st_s
									a1 := port_s
									a2 = 128
									a3 := buf_s
									a3 += 128
									invoke _dp_aux_read_block
									if r0 == OK then
										a0 := buf_s
										a0 += 128
										invoke edid.verify_block
										if r0 ~= 0 then
											r0 = 256
											r1 = OK
											goto .done
										end
									end
								end
							end

							r0 = 128
							r1 = OK
							.done:
						end
						ret
					end

				// dp_aux_read_dpcd(arg0=state*, arg1=port, arg2=out_dpcd_16*) -> ret0=status
				// Reads DPCD 0x0000..0x000F via native DP AUX and populates state DPCD summary fields.
				align 4
				dp_aux_read_dpcd:
					do
						let st_s @ abi.s0, out_s @ abi.s1, port_s @ abi.s2
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
						let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0

						frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
							st_s := a0
							a1:32 = a1:32
							port_s := a1
							out_s := a2

							invoke _check_state_ops
							if r0 == 0 then
								r0 = ERR_INVALID
								goto .done
							end
							if out_s == 0 then
								r0 = ERR_INVALID
								goto .done
							end

							a0 := st_s
							a1 := port_s
							movi @a2, (dpcd.AUX_NATIVE_READ << 20) | dpcd.DPCD_REV
							a3 := out_s
							a4 = 16
							a5 = 1
							invoke dp_aux_xfer
							if r1 ~= OK then
								r0 := r1
								goto .done
							end
							if r0 <u 16 then
								r0 = ERR_IO
								goto .done
							end

							// Mirror into state.dpcd_raw and decode link rate via std/display/dpcd.asm
							a0 := st_s
							a0 += IntelState.dpcd_raw
							a1 := out_s
							a2 = 16
							invoke mem.copy

							a0 = mem8[out_s + dpcd.MAX_LINK_RATE]
							invoke dpcd.link_rate_kbps
							mem32[st_s + IntelState.dpcd_link_kbps] = r0:32
							t0 = 1
							mem32[st_s + IntelState.has_dpcd] = t0:32
							r0 = OK
							.done:
						end
						ret
					end

				// 7. probe_edid(arg0=state*) -> ret0=status
				// Probes DP AUX ports (0..4) first (eDP/DP), then PCH GMBUS pin pairs (5, 4, 6, 1, 2, 3),
				// parses harvested EDID with `std/display/edid.asm` into `state.edid_info`.
				align 4
				probe_edid:
					do
						let st_s @ abi.s0, idx_s @ abi.s1, pin_s @ abi.s2, elen_s @ abi.s3
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
						let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0

						frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(dpcd_tmp: u8[16]), align 16
							st_s := a0
							invoke _check_state_ops
							if r0 == 0 then
								r0 = ERR_INVALID
								goto .done
							end

							t0 = 0
							mem32[st_s + IntelState.has_edid] = t0:32
							mem32[st_s + IntelState.edid_len] = t0:32
							mem32[st_s + IntelState.edid_source] = t0:32
							mem32[st_s + IntelState.has_dpcd] = t0:32

							// Phase 1: Probe DisplayPort / eDP AUX channels 0..4
							idx_s = 0
							while idx_s <u DP_AUX_MAX_PORTS do
								a0 := st_s
								a1 := idx_s
								addr_stack @a2, frame.dpcd_tmp
								invoke dp_aux_read_dpcd

								a0 := st_s
								a1 := idx_s
								a2 := st_s
								movi @t0, IntelState.edid_raw
								a2 += t0
								a3 = 256
								invoke dp_aux_read_edid
								if r1 == OK then
									elen_s := r0
									a0 := st_s
									movi @t0, IntelState.edid_raw
									a0 += t0
									a1 := elen_s
									a2 := st_s
									a2 += IntelState.edid_info
									a3 = 0
									a4 = 0
									invoke edid.parse
									if r0 ~= 0 then
										t0 = EDID_SRC_DP_AUX
										mem32[st_s + IntelState.edid_source] = t0:32
										mem32[st_s + IntelState.edid_port] = idx_s:32
										mem32[st_s + IntelState.edid_len] = elen_s:32
										t0 = 1
										mem32[st_s + IntelState.has_edid] = t0:32
										r0 = OK
										goto .done
									end
								end
								idx_s += 1
							end

							// Phase 2: Probe Intel PCH GMBUS HDMI/DVI pin pairs (5=DDIB, 4=DDIC, 6=DDID, 1, 2, 3)
							t0 = 0
							mem32[st_s + IntelState.has_dpcd] = t0:32
							idx_s = 0
							while idx_s <u 6 do
								match idx_s
									when 0 then
										pin_s = 5
									when 1 then
										pin_s = 4
									when 2 then
										pin_s = 6
									when 3 then
										pin_s = 1
									when 4 then
										pin_s = 2
									else
										pin_s = 3
								end

								a0 := st_s
								a1 := pin_s
								a2 := st_s
								movi @t0, IntelState.edid_raw
								a2 += t0
								a3 = 256
								invoke gmbus_read_edid
								if r1 == OK then
									elen_s := r0
									a0 := st_s
									movi @t0, IntelState.edid_raw
									a0 += t0
									a1 := elen_s
									a2 := st_s
									a2 += IntelState.edid_info
									a3 = 0
									a4 = 0
									invoke edid.parse
									if r0 ~= 0 then
										t0 = EDID_SRC_GMBUS
										mem32[st_s + IntelState.edid_source] = t0:32
										mem32[st_s + IntelState.edid_port] = pin_s:32
										mem32[st_s + IntelState.edid_len] = elen_s:32
										t0 = 1
										mem32[st_s + IntelState.has_edid] = t0:32
										r0 = OK
										goto .done
									end
								end
								idx_s += 1
							end

							r0 = ERR_NOT_FOUND
							.done:
						end
						ret
					end

				end
