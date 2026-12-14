// std/gpu/nvidia/sass64.asm — Layer 1: NVIDIA Pre-Volta 64-Bit SASS Lowerer (Kepler SM30/SM32-37, Maxwell SM50-53, Pascal SM60-62)
// Dependencies: Layer 0 (std/gpu/types.asm, std/gpu/nvidia/regs.asm), Layer 1 (std/gpu/shader_ir.asm).
// Strictly freestanding: 0 OS imports, 0 syscalls, 0 bytes emitted on import, dual-arch pin-safe.
// Verified against Mesa NAK (sm20.rs, sm32.rs, sm50.rs, sm30_instr_latencies.rs) & independent 32-lane warp emulator.

module_version 1, 0, 0

import "../types.asm" as gt
import "../shader_ir.asm" as shir
import "./regs.asm" as nvr

// ============================================================================
// Constants: ISA Variants, Special Registers, Scheduling & Limits
// ============================================================================

ISA_SM30 = 0 // Kepler A (GK104/106/107): 6-bit GPRs (RZ=63), 7+1 64B bundles [4..60]
ISA_SM35 = 1 // Kepler B (GK20A/110/208/210): 8-bit GPRs (RZ=255), 7+1 64B bundles [2..58]
ISA_SM50 = 2 // Maxwell/Pascal (GM10x/20x, GP10x): 8-bit GPRs (RZ=255), 3+1 32B bundles

RZ_SM30  = 63
RZ_SM35  = 255
PRED_P0  = 0
PRED_P1  = 1
PRED_PT  = 7

// Special Registers (S2R)
SR_LANEID  = 0x00
SR_TID_X   = 0x21
SR_TID_Y   = 0x22
SR_TID_Z   = 0x23
SR_CTAID_X = 0x25
SR_CTAID_Y = 0x26
SR_CTAID_Z = 0x27

// Abstract Scheduling Kinds (translated per-ISA inside _emit_raw)
enum SchedKind
	ALU = 0 // Fixed ALU (Kepler delay=9; SM50 stall=6)
	ALU_CC = 1 // Carry-producing IADD.CC (Kepler delay=13; SM50 stall=6)
	PRED = 2 // Predicate-producing ISETP/FSETP (Kepler delay=13; SM50 stall=13)
	VAR_W = 3 // Variable-latency writer (Kepler delay=15; SM50 wr_bar=0)
	VAR_R = 4 // Variable-latency reader (Kepler delay=15; SM50 rd_bar=1)
	VAR_RW = 5 // Variable-latency RW (Kepler delay=15; SM50 wr_bar=0, rd_bar=1)
	SYNC = 6 // Convergence SYNC / NOP.S (Kepler sched=0x00; SM50 stall=13)
	BAR = 7 // BAR.SYNC (Kepler delay=15; SM50 stall=13 + yield + wait_all)
	CTRL = 8 // Control flow: SSY, PBK, BRA, BRK, EXIT
	TEXBAR = 9 // Kepler TEXDEPBAR (Kepler sched=0xc2)
end

// Primitive Operation Sub-Kinds
REL_BRA = 0
REL_SSY = 1
REL_PBK = 2

enum IaddKind
	RR = 0 // dst = s0 + s1
	SUB = 1 // dst = s0 - s1
	IMM = 2 // dst = s0 + imm32
	CBCC = 3 // dst = s0 + c[0][off] (.CC)
	CBX = 4 // dst = RZ + c[0][off] (.X)
end

LOP_AND = 0
LOP_OR  = 1
LOP_XOR = 2

enum ShiftKind
	SHL_REG = 0
	SHL_IMM = 1
	SHRU_REG = 2
	SHRU_IMM = 3
	SHRS_REG = 4
	SHRS_IMM = 5
end

enum FaddKind
	ADD = 0
	SUB = 1
	NEG = 2
	ABS = 3
	SAT = 4
end

enum MufuKind
	COS = 0
	SIN = 1
	EX2 = 2
	LG2 = 3
	RCP = 4
	RSQ = 5
	SQRT = 8 // SM52+ only
end

enum CvtKind
	FLOOR = 0
	TRUNC = 1
	I2F_U32 = 2
	I2F_S32 = 3
	F2I_U32 = 4
	F2I_S32 = 5
	F16_LO = 6
	F16_HI = 7
	F32_F16 = 8
end

enum MemKind
	LDG = 0
	STG = 1
	LDS = 2
	STS = 3
end

ATOM_ADD_U32 = 0
ATOM_ADD_F32 = 1
ATOM_CAS_U32 = 2

// IEEE-754 Constants
F32_TWO_PI  = 0x40c90fdb // 2 * pi (SM30-SM62 RRO/MUFU take radians)
F32_ONE     = 0x3f800000
F32_POS_INF = 0x7f800000
F32_255     = 0x437f0000
F32_INV_255 = 0x3b808081 // 1.0 / 255.0

// Limits & Control-Flow Stack
MAX_VREGS   = 128
MAX_BUFS    = 4
MAX_UNIFS   = 64
MAX_TEXS    = 4
CF_MAX      = 16
CF_IF       = 1
CF_IF_ELSE  = 2
CF_WHILE    = 3

struct CfEntry
	kind:    u32 // +0
	ssy_off: u32 // +4  byte offset of SSY (IF) or PBK (WHILE)
	bra_off: u32 // +8  byte offset of @!P0 BRA (IF)
	hdr_off: u32 // +12 byte offset of loop header (WHILE)
end
assert CfEntry.SIZE == 16

struct LowerCtx
	out_buf:    u64 // +0
	out_cap:    u64 // +8
	pos:        u64 // +16 current write byte offset
	bundle_hdr: u64 // +24 byte offset of active SCHI qword
	prov_sink:  u64 // +32 optional *ShaderProvSink
	cf_base:    u64 // +40 pointer to CfEntry[16] on stack
	slot:       u32 // +48 0..bundle_n
	bundle_n:   u32 // +52 7 (Kepler) or 3 (Maxwell/Pascal)
	isa:        u32 // +56 ISA_SM30 / ISA_SM35 / ISA_SM50
	sm:         u32 // +60 30..37 or 50..62
	rz:         u32 // +64 63 (SM30) or 255 (SM35/SM50)
	scr:        u32 // +68 4-aligned scratch base S0..S3
	pending_wt: u32 // +72 SM50 scoreboard wait mask
	cur_ir_idx: u32 // +76 current ShaderIr op index
	cf_sp:      u32 // +80
	max_cf:     u32 // +84
	flags:      u32 // +88 SMETA_*
	err:        u32 // +92 sticky error code
end
assert LowerCtx.SIZE == 96

// ============================================================================
// Machine-Checkable Contracts (Portable sysv_x64 & aapcs64, Pin-Safe)
// ============================================================================

// hydro: function lower_sm30(ir: *const u8, out_buf: *u8, out_cap: usize, out_art: *u8): i64
contract lower_sm30
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

// hydro: function lower_sm35(ir: *const u8, out_buf: *u8, out_cap: usize, out_art: *u8): i64
contract lower_sm35
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

// hydro: function lower_sm50(ir: *const u8, out_buf: *u8, out_cap: usize, out_art: *u8): i64
contract lower_sm50
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

// hydro: function lower_sm(ir: *const u8, out_buf: *u8, out_cap: usize, out_art: *u8, sm: u32): i64
contract lower_sm
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

// hydro: function lower_with_prov(ir: *const u8, out_buf: *u8, out_cap: usize, out_art: *u8, sm: u32, prov_sink: *u8): i64
contract lower_with_prov
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

// Internal helpers
contract _next_ip
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _emit_raw
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 48
	stack_net 0
end

contract _patch_rel
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 32
	stack_net 0
end

contract _em_simple
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract _em_rel_ctl
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 80
	stack_net 0
end

contract _em_s2r
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract _em_mov_reg
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract _em_mov_imm
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract _em_mov_cb0
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract _em_iadd
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract _em_imul
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract _em_lop
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _em_shift
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract _em_prmt
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract _em_imnmx
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _em_cmp_pred
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _em_sel
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _em_fadd
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract _em_fmul
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract _em_ffma
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _em_fmnmx
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract _em_mufu
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 96
	stack_net 0
end

contract _em_cvt
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract _em_mem
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract _em_atom
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract _em_buf_addr
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 96
	stack_net 0
end

contract _em_gfx
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 80
	stack_net 0
end

// ============================================================================
// Portable Implementation (0 bytes emitted until caller writes `emit sass64.text`)
// ============================================================================

region text, align=16

// ---- Public Entry Points ----

lower_sm30:
	do
		let a4 @ abi.arg4, a5 @ abi.arg5
		a4 = nvr.SM_KEPLER_30
		a5 = 0
		tail_invoke lower_with_prov
	end

lower_sm35:
	do
		let a4 @ abi.arg4, a5 @ abi.arg5
		a4 = nvr.SM_KEPLER_35
		a5 = 0
		tail_invoke lower_with_prov
	end

lower_sm50:
	do
		let a4 @ abi.arg4, a5 @ abi.arg5
		a4 = nvr.SM_MAXWELL_50
		a5 = 0
		tail_invoke lower_with_prov
	end

lower_sm:
	do
		let a5 @ abi.arg5
		a5 = 0
		tail_invoke lower_with_prov
	end

// ---- Streaming 1-Pass Bundler Core ----

// _next_ip(ctx) -> byte offset of the NEXT 64-bit instruction (never points at a SCHI header!)
_next_ip:
	do
		let ctx @ abi.arg0, ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		ta = mem32[ctx + LowerCtx.slot]
		tb = mem32[ctx + LowerCtx.bundle_n]
		rv = mem64[ctx + LowerCtx.pos]
		if ta == tb then
			rv = rv + 8
		end
		ret
	end

// _emit_raw(ctx, lo32, hi32, sched_kind) -> 0 ok / GPU_ERR_OVERFLOW
_emit_raw:
	do
		let ctx @ abi.arg0, lo @ abi.arg1, hi @ abi.arg2, sk @ abi.arg3
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		frame save abi.s0, abi.s1, abi.s2, align 16
			let pos @ abi.s0, out @ abi.s1, isa @ abi.s2
			ta = mem32[ctx + LowerCtx.err]
			if ta ~= 0 then
				rv = sext32(ta)
				goto .er_ret
			end
			pos = mem64[ctx + LowerCtx.pos]
			out = mem64[ctx + LowerCtx.out_buf]
			isa = mem32[ctx + LowerCtx.isa]
			// Start new bundle if slot == bundle_n
			ta = mem32[ctx + LowerCtx.slot]
			tb = mem32[ctx + LowerCtx.bundle_n]
			if ta == tb then
				ta := pos
				ta = ta + 16
				tb = mem64[ctx + LowerCtx.out_cap]
				if ta >u tb then
					ta = gt.GPU_ERR_OVERFLOW
					mem32[ctx + LowerCtx.err] = ta
					rv = gt.GPU_ERR_OVERFLOW
					goto .er_ret
				end
				// Emit SCHI wrapper header
				if isa == ISA_SM30 then
					ta = 0x7
					mem32[out + pos] = ta
					movi @ta, 0x20000000
					tb := pos
					tb = tb + 4
					mem32[out + tb] = ta
				elseif isa == ISA_SM35 then
					ta = 0
					mem32[out + pos] = ta
					movi @ta, 0x08000000
					tb := pos
					tb = tb + 4
					mem32[out + tb] = ta
				else
					ta = 0
					mem64[out + pos] = ta
				end
				mem64[ctx + LowerCtx.bundle_hdr] = pos
				pos = pos + 8
				ta = 0
				mem32[ctx + LowerCtx.slot] = ta
			else
				ta := pos
				ta = ta + 8
				tb = mem64[ctx + LowerCtx.out_cap]
				if ta >u tb then
					ta = gt.GPU_ERR_OVERFLOW
					mem32[ctx + LowerCtx.err] = ta
					rv = gt.GPU_ERR_OVERFLOW
					goto .er_ret
				end
			end
			// Write 64-bit instruction
			mem32[out + pos] = lo
			tb := pos
			tb = tb + 4
			mem32[out + tb] = hi

			// Compute and OR scheduling slot into active SCHI header
			if isa == ISA_SM50 then
				// 21-bit slot: stall[3:0] | yield[4] | wr_bar[7:5] | rd_bar[10:8] | wt_mask[16:11]
				// Default pending_wt applied to every instruction, then cleared!
				tb = mem32[ctx + LowerCtx.pending_wt]
				tb = tb & 0x3f
				tb = tb << 11
				ta = 0
				mem32[ctx + LowerCtx.pending_wt] = ta
				match sk
					when SchedKind.ALU, SchedKind.ALU_CC then
						movi @ta, 6 | (7 << 5) | (7 << 8)
						ta = ta | tb
					when SchedKind.PRED then
						movi @ta, 13 | (7 << 5) | (7 << 8)
						ta = ta | tb
					when SchedKind.VAR_W then
						movi @ta, 2 | (0 << 5) | (7 << 8)
						ta = ta | tb
						tb = 0x01
						mem32[ctx + LowerCtx.pending_wt] = tb
					when SchedKind.VAR_R then
						movi @ta, 2 | (7 << 5) | (1 << 8)
						ta = ta | tb
						tb = 0x02
						mem32[ctx + LowerCtx.pending_wt] = tb
					when SchedKind.VAR_RW then
						movi @ta, 2 | (0 << 5) | (1 << 8)
						ta = ta | tb
						tb = 0x03
						mem32[ctx + LowerCtx.pending_wt] = tb
					when SchedKind.BAR then
						movi @ta, 13 | (1 << 4) | (7 << 5) | (7 << 8) | (0x3f << 11)
					else
						// SchedKind.SYNC, SchedKind.CTRL: stall 13 + wait all active barriers
						movi @ta, 13 | (7 << 5) | (7 << 8)
						ta = ta | tb
				end
				// Shift into slot*21 (slot in 0..2)
				tb = mem32[ctx + LowerCtx.slot]
				if tb == 1 then
					ta = ta << 21
				elseif tb == 2 then
					ta = ta << 42
				end
				tb = mem64[ctx + LowerCtx.bundle_hdr]
				tb = mem64[out + tb]
				ta = ta | tb
				tb = mem64[ctx + LowerCtx.bundle_hdr]
				mem64[out + tb] = ta
			else
				// Kepler 8-bit schedule byte: SM30 at 4+slot*8, SM35 at 2+slot*8
				match sk
					when SchedKind.ALU then
						ta = 0x28 // delay=9 (0x20 | 8)
					when SchedKind.ALU_CC, SchedKind.PRED, SchedKind.CTRL then
						ta = 0x2c // delay=13 (0x20 | 12)
					when SchedKind.SYNC then
						ta = 0x00 // wait 16 cycles for NOP.S
					when SchedKind.TEXBAR then
						ta = 0xc2 // TEXDEPBAR sched byte
					else
						ta = 0x2e // delay=15 (0x20 | 14) for variable-latency ops
				end
				// Shift ta by (isa == ISA_SM30 ? 4 : 2) + slot*8
				if isa == ISA_SM30 then
					ta = ta << 4
				else
					ta = ta << 2
				end
				tb = mem32[ctx + LowerCtx.slot]
				match tb
					when 1 then
						ta = ta << 8
					when 2 then
						ta = ta << 16
					when 3 then
						ta = ta << 24
					when 4 then
						ta = ta << 32
					when 5 then
						ta = ta << 40
					when 6 then
						ta = ta << 48
				end
				tb = mem64[ctx + LowerCtx.bundle_hdr]
				tb = mem64[out + tb]
				ta = ta | tb
				tb = mem64[ctx + LowerCtx.bundle_hdr]
				mem64[out + tb] = ta
			end

			// Optional ShaderProvSink recording (keep ctx intact; use s1=out as temp after storing!)
			ta = mem64[ctx + LowerCtx.prov_sink]
			if ta ~= 0 then
				tb = mem64[ta + shir.ShaderProvSink.rec_cnt]
				out = mem64[ta + shir.ShaderProvSink.rec_cap]
				if tb <u out then
					out = mem64[ta + shir.ShaderProvSink.recs]
					tb = tb << 4
					out = out + tb
					mem32[out + shir.ShaderProvRec.byte_off] = pos
					tb = 8
					mem32[out + shir.ShaderProvRec.byte_len] = tb
					tb = mem32[ctx + LowerCtx.cur_ir_idx]
					mem32[out + shir.ShaderProvRec.ir_op_idx] = tb
					tb = 0
					mem32[out + shir.ShaderProvRec.flags] = tb
					tb = mem64[ta + shir.ShaderProvSink.rec_cnt]
					tb = tb + 1
					mem64[ta + shir.ShaderProvSink.rec_cnt] = tb
				end
			end

			pos = pos + 8
			mem64[ctx + LowerCtx.pos] = pos
			ta = mem32[ctx + LowerCtx.slot]
			ta = ta + 1
			mem32[ctx + LowerCtx.slot] = ta
			rv = 0
			.er_ret:
		end
		ret
	end

// _patch_rel(ctx, insn_off, target_off) -> 0 ok
// Patches signed 24-bit byte delta (target_off - insn_off - 8) into BRA/SSY/PBK.
//   SM30: [49:26], SM35: [46:23], SM50: [43:20]
_patch_rel:
	do
		let ctx @ abi.arg0, ioff @ abi.arg1, toff @ abi.arg2
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		frame save abi.s0, align 16
			let delta @ abi.s0
			delta := toff
			delta = delta - ioff
			delta = delta - 8
			movi @ta, 0xffffff
			delta = delta & ta
			ta = mem32[ctx + LowerCtx.isa]
			if ta == ISA_SM30 then
				delta = delta << 26
			elseif ta == ISA_SM35 then
				delta = delta << 23
			else
				delta = delta << 20
			end
			ta = mem64[ctx + LowerCtx.out_buf]
			ta = ta + ioff
			tb = mem64[ta]
			tb = tb | delta
			mem64[ta] = tb
			rv = 0
		end
		ret
	end

// ---- Primitive Instruction Emitters ----

// _em_simple(ctx, kind: 0=NOP, 1=EXIT, 2=SYNC, 3=BRK_NOTP0, 4=BAR, 5=TEXDEPBAR0) -> i64
_em_simple:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let ta @ abi.t0
		frame save abi.lr, align 16
			ta = mem32[a0 + LowerCtx.isa]
			match a1
				when 0 then
					// NOP
					if ta == ISA_SM30 then
						movi @a1, 0x00001de4
						movi @a2, 0x40000000
					elseif ta == ISA_SM35 then
						movi @a1, 0x001c3c02
						movi @a2, 0x85800000
					else
						movi @a1, 0x00070f00
						movi @a2, 0x50b00000
					end
					a3 = SchedKind.ALU
				when 1 then
					// EXIT
					if ta == ISA_SM30 then
						movi @a1, 0x00001de7
						movi @a2, 0x80000000
					elseif ta == ISA_SM35 then
						movi @a1, 0x001c003c
						movi @a2, 0x18000000
					else
						movi @a1, 0x0007000f
						movi @a2, 0xe3000000
					end
					a3 = SchedKind.CTRL
				when 2 then
					// SYNC (NOP.S on SM30/SM35, SYNC 0xf0f8 on SM50)
					if ta == ISA_SM30 then
						movi @a1, 0x00001df4
						movi @a2, 0x40000000
					elseif ta == ISA_SM35 then
						movi @a1, 0x005c3c02
						movi @a2, 0x85800000
					else
						movi @a1, 0x0007000f
						movi @a2, 0xf0f80000
					end
					a3 = SchedKind.SYNC
				when 3 then
					// @!P0 BRK (pred=0, inv=1 -> pred4 = 8)
					if ta == ISA_SM30 then
						movi @a1, 0x000021e7
						movi @a2, 0xa8000000
					elseif ta == ISA_SM35 then
						movi @a1, 0x0020003c
						movi @a2, 0x1a000000
					else
						movi @a1, 0x0008000f
						movi @a2, 0xe3400000
					end
					a3 = SchedKind.CTRL
				when 4 then
					// BAR.SYNC 0
					if ta == ISA_SM30 then
						movi @a1, 0xfff01c04
						movi @a2, 0x50ee0000
					elseif ta == ISA_SM35 then
						movi @a1, 0x7f9ffc02
						movi @a2, 0x85401c00
					else
						movi @a1, 0x0007ff00
						movi @a2, 0xf0a80380
					end
					a3 = SchedKind.BAR
				else
					// TEXDEPBAR 0 (Kepler only)
					if ta == ISA_SM30 then
						movi @a1, 0x00001de6
						movi @a2, 0xf0000000
					else
						movi @a1, 0x001c0002
						movi @a2, 0x77000000
					end
					a3 = SchedKind.TEXBAR
			end
			invoke _emit_raw
		end
		ret
	end

// _em_rel_ctl(ctx, kind: REL_BRA/REL_SSY/REL_PBK, pred4: 7=PT, 0=P0, 8=!P0) -> insn_off (>= 0) or < 0 err
_em_rel_ctl:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			let ctx @ abi.s0, kind @ abi.s1, ioff @ abi.s2
			ctx := a0
			kind := a1
			// Save pred4 in ta via stack? Just compute lo/hi before _next_ip!
			// Actually invoke _next_ip first, keeping pred4 in a3 (wait: _next_ip preserves arg1..arg5? No, save pred4!)
			// Use a3 as pred4? No, let's read pos/slot directly inline (3 instructions) so zero spills!
			ioff = mem64[ctx + LowerCtx.pos]
			ta = mem32[ctx + LowerCtx.slot]
			tb = mem32[ctx + LowerCtx.bundle_n]
			if ta == tb then
				ioff = ioff + 8
			end
			ta = mem32[ctx + LowerCtx.isa]
			if ta == ISA_SM30 then
				a1 := a2
				a1 = a1 << 10
				a1 = a1 | 7 // unit=Exec(7)
				if kind == REL_BRA then
					a1 = a1 | (0xf << 5)
					movi @a2, 0x10 << 26
				elseif kind == REL_SSY then
					movi @a2, 0x18 << 26
				else
					movi @a2, 0x1a << 26
				end
			elseif ta == ISA_SM35 then
				a1 := a2
				a1 = a1 << 18
				a1 = a1 | (0xf << 2)
				if kind == REL_BRA then
					movi @a2, 0x120 << 20
				elseif kind == REL_SSY then
					movi @a2, 0x148 << 20
				else
					movi @a2, 0x150 << 20
				end
			else
				a1 := a2
				a1 = a1 << 16
				a1 = a1 | 0xf
				if kind == REL_BRA then
					movi @a2, 0xe240 << 16
				elseif kind == REL_SSY then
					movi @a2, 0xe290 << 16
				else
					movi @a2, 0xe2a0 << 16
				end
			end
			a0 := ctx
			a3 = SchedKind.CTRL
			invoke _emit_raw
			if rv == 0 then
				rv := ioff
			end
		end
		ret
	end

// _em_s2r(ctx, dst, sr) -> i64
_em_s2r:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, align 16
			ta = mem32[a0 + LowerCtx.isa]
			if ta == ISA_SM30 then
				// unit=Move(4), opc=0x0b, PT=7<<10, dst=[19:14], sr=[35:26]
				tb := a2
				tb = tb << 26
				a1 = a1 & 0x3f
				a1 = a1 << 14
				a1 = a1 | tb
				movi @tb, 4 | (PRED_PT << 10)
				a1 = a1 | tb
				a2 = a2 >> 6
				movi @tb, 0x0b << 26
				a2 = a2 | tb
			elseif ta == ISA_SM35 then
				// fu=2, opc=0x864, PT=7<<18, dst=[9:2], sr=[30:23]
				tb := a2
				tb = tb << 23
				a1 = a1 & 0xff
				a1 = a1 << 2
				a1 = a1 | tb
				movi @tb, 2 | (PRED_PT << 18)
				a1 = a1 | tb
				movi @a2, 0x864 << 20
			else
				// SM50: opc=0xf0c8, PT=7<<16, dst=[7:0], sr=[27:20]
				tb := a2
				tb = tb << 20
				a1 = a1 & 0xff
				a1 = a1 | tb
				movi @tb, PRED_PT << 16
				a1 = a1 | tb
				movi @a2, 0xf0c8 << 16
			end
			a3 = SchedKind.VAR_W
			invoke _emit_raw
		end
		ret
	end

// _em_mov_reg(ctx, dst, src) -> i64
_em_mov_reg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, align 16
			ta = mem32[a0 + LowerCtx.isa]
			if ta == ISA_SM30 then
				// Form B: unit=Move(4), opc=0x0a, quad=0xf[8:5], PT[13:10], dst[19:14], src[31:26]
				a2 = a2 & 0x3f
				tb := a2
				tb = tb << 26
				a1 = a1 & 0x3f
				a1 = a1 << 14
				a1 = a1 | tb
				movi @tb, 4 | (0xf << 5) | (PRED_PT << 10)
				a1 = a1 | tb
				movi @a2, 0x0a << 26
			elseif ta == ISA_SM35 then
				// fu=2, opc=0xe4c, dst[9:2], PT[21:18], src[30:23], quad=0xf[45:42]
				a2 = a2 & 0xff
				tb := a2
				tb = tb << 23
				a1 = a1 & 0xff
				a1 = a1 << 2
				a1 = a1 | tb
				movi @tb, 2 | (PRED_PT << 18)
				a1 = a1 | tb
				movi @a2, (0xe4c << 20) | (0xf << 10)
			else
				// SM50: opc=0x5c98, dst[7:0], PT[19:16], src[27:20], quad=0xf[42:39]
				a2 = a2 & 0xff
				tb := a2
				tb = tb << 20
				a1 = a1 & 0xff
				a1 = a1 | tb
				movi @tb, PRED_PT << 16
				a1 = a1 | tb
				movi @a2, (0x5c98 << 16) | (0xf << 7)
			end
			a3 = SchedKind.ALU
			invoke _emit_raw
		end
		ret
	end

// _em_mov_imm(ctx, dst, imm32) -> i64 (MOV32I)
_em_mov_imm:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, align 16
			ta = mem32[a0 + LowerCtx.isa]
			if ta == ISA_SM30 then
				// Form B Imm32: unit=Imm32(2), opc=0x06, quad=0xf[8:5], PT[13:10], dst[19:14], imm32[57:26]
				tb := a2
				tb = tb << 26
				a1 = a1 & 0x3f
				a1 = a1 << 14
				a1 = a1 | tb
				movi @tb, 2 | (0xf << 5) | (PRED_PT << 10)
				a1 = a1 | tb
				a2 = a2 >> 6
				movi @tb, 0x03ffffff
				a2 = a2 & tb
				movi @tb, 0x06 << 26
				a2 = a2 | tb
			elseif ta == ISA_SM35 then
				// fu=2, opc=0x747 ([63:55]=0xe8, [54:52]=imm[31:29]), dst[9:2], quad=0xf[17:14], PT[21:18], imm32[54:23]
				tb := a2
				tb = tb << 23
				a1 = a1 & 0xff
				a1 = a1 << 2
				a1 = a1 | tb
				movi @tb, 2 | (0xf << 14) | (PRED_PT << 18)
				a1 = a1 | tb
				a2 = a2 >> 9
				movi @tb, 0x007fffff
				a2 = a2 & tb
				movi @tb, 0x740 << 20
				a2 = a2 | tb
			else
				// SM50: opc=0x0100, dst[7:0], quad=0xf[15:12], PT[19:16], imm32[51:20]
				tb := a2
				tb = tb << 20
				a1 = a1 & 0xff
				a1 = a1 | tb
				movi @tb, (0xf << 12) | (PRED_PT << 16)
				a1 = a1 | tb
				a2 = a2 >> 12
				movi @tb, 0x000fffff
				a2 = a2 & tb
				movi @tb, 0x0100 << 16
				a2 = a2 | tb
			end
			a3 = SchedKind.ALU
			invoke _emit_raw
		end
		ret
	end

// _em_mov_cb0(ctx, dst, byte_off) -> i64 (MOV dst, c[0][byte_off])
_em_mov_cb0:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, align 16
			ta = mem32[a0 + LowerCtx.isa]
			if ta == ISA_SM30 then
				// Form B CBuf: unit=Move(4), opc=0x0a, quad=0xf[8:5], PT[13:10], dst[19:14], byte_off[41:26], bank=0[45:42], form=1[47:46]
				a2 = a2 & 0xffff
				tb := a2
				tb = tb << 26
				a1 = a1 & 0x3f
				a1 = a1 << 14
				a1 = a1 | tb
				movi @tb, 4 | (0xf << 5) | (PRED_PT << 10)
				a1 = a1 | tb
				a2 = a2 >> 6
				movi @tb, (0x0a << 26) | (1 << 14)
				a2 = a2 | tb
			elseif ta == ISA_SM35 then
				// fu=2, opc=0x64c, dst[9:2], PT[21:18], (off>>2)[36:23], bank=0[41:37], quad=0xf[45:42]
				a2 = a2 >> 2
				a2 = a2 & 0x3fff
				tb := a2
				tb = tb << 23
				a1 = a1 & 0xff
				a1 = a1 << 2
				a1 = a1 | tb
				movi @tb, 2 | (PRED_PT << 18)
				a1 = a1 | tb
				a2 = a2 >> 9
				movi @tb, (0x64c << 20) | (0xf << 10)
				a2 = a2 | tb
			else
				// SM50: opc=0x4c98, dst[7:0], PT[19:16], (off>>2)[33:20], bank=0[38:34], quad=0xf[42:39]
				a2 = a2 >> 2
				a2 = a2 & 0x3fff
				tb := a2
				tb = tb << 20
				a1 = a1 & 0xff
				a1 = a1 | tb
				movi @tb, PRED_PT << 16
				a1 = a1 | tb
				a2 = a2 >> 12
				movi @tb, (0x4c98 << 16) | (0xf << 7)
				a2 = a2 | tb
			end
			a3 = SchedKind.ALU
			invoke _emit_raw
		end
		ret
	end

// _em_iadd(ctx, dst, s0, s1_or_imm_or_cboff, kind: IADD_*) -> i64
_em_iadd:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, align 16
			ta = mem32[a0 + LowerCtx.isa]
			if a4 == IaddKind.IMM then
				// IADD32I dst, s0, imm32
				if ta == ISA_SM30 then
					// unit=Imm32(2), opc=0x02, PT[13:10], dst[19:14], s0[25:20], imm32[57:26]
					a1 = a1 & 0x3f
					a1 = a1 << 14
					a2 = a2 & 0x3f
					a2 = a2 << 20
					a1 = a1 | a2
					tb := a3
					tb = tb << 26
					a1 = a1 | tb
					movi @tb, 2 | (PRED_PT << 10)
					a1 = a1 | tb
					a2 := a3
					a2 = a2 >> 6
					movi @tb, 0x03ffffff
					a2 = a2 & tb
					movi @tb, 0x02 << 26
					a2 = a2 | tb
				elseif ta == ISA_SM35 then
					// fu=1, opc=0x400, dst[9:2], s0[17:10], PT[21:18], imm32[54:23]
					a1 = a1 & 0xff
					a1 = a1 << 2
					a2 = a2 & 0xff
					a2 = a2 << 10
					a1 = a1 | a2
					tb := a3
					tb = tb << 23
					a1 = a1 | tb
					movi @tb, 1 | (PRED_PT << 18)
					a1 = a1 | tb
					a2 := a3
					a2 = a2 >> 9
					movi @tb, 0x007fffff
					a2 = a2 & tb
					movi @tb, 0x400 << 20
					a2 = a2 | tb
				else
					// SM50: opc=0x1c00, dst[7:0], s0[15:8], PT[19:16], imm32[51:20]
					a1 = a1 & 0xff
					a2 = a2 & 0xff
					a2 = a2 << 8
					a1 = a1 | a2
					tb := a3
					tb = tb << 20
					a1 = a1 | tb
					movi @tb, PRED_PT << 16
					a1 = a1 | tb
					a2 := a3
					a2 = a2 >> 12
					movi @tb, 0x000fffff
					a2 = a2 & tb
					movi @tb, 0x1c00 << 16
					a2 = a2 | tb
				end
				a3 = SchedKind.ALU
			elseif a4 >=u IaddKind.CBCC then
				// IADD.CC or IADD.X with CB0 operand: dst, s0, c[0][byte_off]
				if ta == ISA_SM30 then
					// unit=Int(3), opc=0x12, form=1(CBuf)[47:46], cc=[48], .x=[6], byte_off[41:26]
					a3 = a3 & 0xffff
					a1 = a1 & 0x3f
					a1 = a1 << 14
					a2 = a2 & 0x3f
					a2 = a2 << 20
					a1 = a1 | a2
					tb := a3
					tb = tb << 26
					a1 = a1 | tb
					movi @tb, 3 | (PRED_PT << 10)
					a1 = a1 | tb
					a2 := a3
					a2 = a2 >> 6
					movi @tb, (0x12 << 26) | (1 << 14)
					a2 = a2 | tb
					if a4 == IaddKind.CBCC then
						movi @tb, 1 << 16 // bit 48 = .CC
						a2 = a2 | tb
						a3 = SchedKind.ALU_CC
					else
						a1 = a1 | (1 << 6) // bit 6 = .X
						a3 = SchedKind.ALU
					end
				elseif ta == ISA_SM35 then
					// fu=2, RCR opc=0x208 | (1<<10) = 0x608, (off>>2)[36:23], cc=[50], .x=[46]
					a3 = a3 >> 2
					a3 = a3 & 0x3fff
					a1 = a1 & 0xff
					a1 = a1 << 2
					a2 = a2 & 0xff
					a2 = a2 << 10
					a1 = a1 | a2
					tb := a3
					tb = tb << 23
					a1 = a1 | tb
					movi @tb, 2 | (PRED_PT << 18)
					a1 = a1 | tb
					a2 := a3
					a2 = a2 >> 9
					movi @tb, 0x608 << 20
					a2 = a2 | tb
					if a4 == IaddKind.CBCC then
						movi @tb, 1 << 18 // bit 50 = .CC
						a2 = a2 | tb
						a3 = SchedKind.ALU_CC
					else
						movi @tb, 1 << 14 // bit 46 = .X
						a2 = a2 | tb
						a3 = SchedKind.ALU
					end
				else
					// SM50: opc=0x4c10, (off>>2)[33:20], cc=[47], .x=[43]
					a3 = a3 >> 2
					a3 = a3 & 0x3fff
					a1 = a1 & 0xff
					a2 = a2 & 0xff
					a2 = a2 << 8
					a1 = a1 | a2
					tb := a3
					tb = tb << 20
					a1 = a1 | tb
					movi @tb, PRED_PT << 16
					a1 = a1 | tb
					a2 := a3
					a2 = a2 >> 12
					movi @tb, 0x4c10 << 16
					a2 = a2 | tb
					if a4 == IaddKind.CBCC then
						movi @tb, 1 << 15 // bit 47 = .CC
						a2 = a2 | tb
						a3 = SchedKind.ALU_CC
					else
						movi @tb, 1 << 11 // bit 43 = .X
						a2 = a2 | tb
						a3 = SchedKind.ALU
					end
				end
			else
				// IADD reg-reg (IaddKind.RR or IaddKind.SUB)
				if ta == ISA_SM30 then
					a1 = a1 & 0x3f
					a1 = a1 << 14
					a2 = a2 & 0x3f
					a2 = a2 << 20
					a1 = a1 | a2
					a3 = a3 & 0x3f
					a3 = a3 << 26
					a1 = a1 | a3
					movi @tb, 3 | (PRED_PT << 10)
					a1 = a1 | tb
					if a4 == IaddKind.SUB then
						a1 = a1 | (1 << 8) // neg_src1
					end
					movi @a2, 0x12 << 26
				elseif ta == ISA_SM35 then
					// fu=2, RRR opc=0x208 | (3<<10) = 0xe08
					a1 = a1 & 0xff
					a1 = a1 << 2
					a2 = a2 & 0xff
					a2 = a2 << 10
					a1 = a1 | a2
					a3 = a3 & 0xff
					a3 = a3 << 23
					a1 = a1 | a3
					movi @tb, 2 | (PRED_PT << 18)
					a1 = a1 | tb
					movi @a2, 0xe08 << 20
					if a4 == IaddKind.SUB then
						movi @tb, 1 << 19 // bit 51 = neg_src1
						a2 = a2 | tb
					end
				else
					// SM50: opc=0x5c10, neg_src1 = bit 48
					a1 = a1 & 0xff
					a2 = a2 & 0xff
					a2 = a2 << 8
					a1 = a1 | a2
					a3 = a3 & 0xff
					a3 = a3 << 20
					a1 = a1 | a3
					movi @tb, PRED_PT << 16
					a1 = a1 | tb
					movi @a2, 0x5c10 << 16
					if a4 == IaddKind.SUB then
						movi @tb, 1 << 16 // bit 48
						a2 = a2 | tb
					end
				end
				a3 = SchedKind.ALU
			end
			invoke _emit_raw
		end
		ret
	end

// _em_imul(ctx, dst, s0, s1) -> i64 (IMUL.U32.U32, variable latency!)
_em_imul:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, align 16
			ta = mem32[a0 + LowerCtx.isa]
			if ta == ISA_SM30 then
				a1 = a1 & 0x3f
				a1 = a1 << 14
				a2 = a2 & 0x3f
				a2 = a2 << 20
				a1 = a1 | a2
				a3 = a3 & 0x3f
				a3 = a3 << 26
				a1 = a1 | a3
				movi @tb, 3 | (PRED_PT << 10)
				a1 = a1 | tb
				movi @a2, 0x14 << 26
			elseif ta == ISA_SM35 then
				a1 = a1 & 0xff
				a1 = a1 << 2
				a2 = a2 & 0xff
				a2 = a2 << 10
				a1 = a1 | a2
				a3 = a3 & 0xff
				a3 = a3 << 23
				a1 = a1 | a3
				movi @tb, 2 | (PRED_PT << 18)
				a1 = a1 | tb
				movi @a2, 0xe1c << 20
			else
				a1 = a1 & 0xff
				a2 = a2 & 0xff
				a2 = a2 << 8
				a1 = a1 | a2
				a3 = a3 & 0xff
				a3 = a3 << 20
				a1 = a1 | a3
				movi @tb, PRED_PT << 16
				a1 = a1 | tb
				movi @a2, 0x5c38 << 16
			end
			a3 = SchedKind.VAR_W
			invoke _emit_raw
		end
		ret
	end

// _em_lop(ctx, dst, s0, s1_or_imm, op: LOP_*, is_imm) -> i64
_em_lop:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5
		let ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, align 16
			ta = mem32[a0 + LowerCtx.isa]
			if a5 ~= 0 then
				// LOP32I
				if ta == ISA_SM30 then
					// unit=Imm32(2), opc=0x0e, op[7:6], PT[13:10], dst[19:14], s0[25:20], imm32[57:26]
					a1 = a1 & 0x3f
					a1 = a1 << 14
					a2 = a2 & 0x3f
					a2 = a2 << 20
					a1 = a1 | a2
					tb := a3
					tb = tb << 26
					a1 = a1 | tb
					a4 = a4 << 6
					a1 = a1 | a4
					movi @tb, 2 | (PRED_PT << 10)
					a1 = a1 | tb
					a2 := a3
					a2 = a2 >> 6
					movi @tb, 0x03ffffff
					a2 = a2 & tb
					movi @tb, 0x0e << 26
					a2 = a2 | tb
				elseif ta == ISA_SM35 then
					// fu=0, opc=0x200, dst[9:2], s0[17:10], PT[21:18], imm32[54:23], op[57:56]
					a1 = a1 & 0xff
					a1 = a1 << 2
					a2 = a2 & 0xff
					a2 = a2 << 10
					a1 = a1 | a2
					tb := a3
					tb = tb << 23
					a1 = a1 | tb
					movi @tb, PRED_PT << 18
					a1 = a1 | tb
					a2 := a3
					a2 = a2 >> 9
					movi @tb, 0x007fffff
					a2 = a2 & tb
					a4 = a4 << 24
					a2 = a2 | a4
					movi @tb, 0x200 << 20
					a2 = a2 | tb
				else
					// SM50: opc=0x0400, dst[7:0], s0[15:8], PT[19:16], imm32[51:20], op[54:53]
					a1 = a1 & 0xff
					a2 = a2 & 0xff
					a2 = a2 << 8
					a1 = a1 | a2
					tb := a3
					tb = tb << 20
					a1 = a1 | tb
					movi @tb, PRED_PT << 16
					a1 = a1 | tb
					a2 := a3
					a2 = a2 >> 12
					movi @tb, 0x000fffff
					a2 = a2 & tb
					a4 = a4 << 21
					a2 = a2 | a4
					movi @tb, 0x0400 << 16
					a2 = a2 | tb
				end
			else
				// LOP reg-reg
				if ta == ISA_SM30 then
					a1 = a1 & 0x3f
					a1 = a1 << 14
					a2 = a2 & 0x3f
					a2 = a2 << 20
					a1 = a1 | a2
					a3 = a3 & 0x3f
					a3 = a3 << 26
					a1 = a1 | a3
					a4 = a4 << 6
					a1 = a1 | a4
					movi @tb, 3 | (PRED_PT << 10)
					a1 = a1 | tb
					movi @a2, 0x1a << 26
				elseif ta == ISA_SM35 then
					a1 = a1 & 0xff
					a1 = a1 << 2
					a2 = a2 & 0xff
					a2 = a2 << 10
					a1 = a1 | a2
					a3 = a3 & 0xff
					a3 = a3 << 23
					a1 = a1 | a3
					movi @tb, 2 | (PRED_PT << 18)
					a1 = a1 | tb
					a2 := a4
					a2 = a2 << 12 // bits [45:44]
					movi @tb, 0xe20 << 20
					a2 = a2 | tb
				else
					// SM50: opc=0x5c40, op[42:41], pred_dst=PT[50:48]
					a1 = a1 & 0xff
					a2 = a2 & 0xff
					a2 = a2 << 8
					a1 = a1 | a2
					a3 = a3 & 0xff
					a3 = a3 << 20
					a1 = a1 | a3
					movi @tb, PRED_PT << 16
					a1 = a1 | tb
					a2 := a4
					a2 = a2 << 9 // bits [42:41]
					movi @tb, (0x5c40 << 16) | (PRED_PT << 16)
					a2 = a2 | tb
				end
			end
			a3 = SchedKind.ALU
			invoke _emit_raw
		end
		ret
	end

// _em_shift(ctx, dst, src, sh_reg_or_imm5, kind: SH_*) -> i64
// Uses wrap=1 on all shifts (& 31 semantics matching ShaderIr).
_em_shift:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, align 16
			ta = mem32[a0 + LowerCtx.isa]
			if ta == ISA_SM30 then
				a1 = a1 & 0x3f
				a1 = a1 << 14
				a2 = a2 & 0x3f
				a2 = a2 << 20
				a1 = a1 | a2
				a3 = a3 & 0x3f
				a3 = a3 << 26
				a1 = a1 | a3
				movi @tb, 3 | (1 << 9) | (PRED_PT << 10) // unit=Int, wrap=1, PT
				a1 = a1 | tb
				// SHL=0x18, SHR=0x16; imm form sets [47:46]=3; signed SHR sets bit 5
				if a4 <=u ShiftKind.SHL_IMM then
					movi @a2, 0x18 << 26
				else
					movi @a2, 0x16 << 26
					if a4 >=u ShiftKind.SHRS_REG then
						a1 = a1 | (1 << 5)
					end
				end
				tb := a4
				tb = tb & 1
				if tb ~= 0 then
					movi @tb, 3 << 14 // bits [47:46]=3 (Imm20)
					a2 = a2 | tb
				end
			elseif ta == ISA_SM35 then
				a1 = a1 & 0xff
				a1 = a1 << 2
				a2 = a2 & 0xff
				a2 = a2 << 10
				a1 = a1 | a2
				a3 = a3 & 0xff
				a3 = a3 << 23
				a1 = a1 | a3
				movi @tb, PRED_PT << 18
				a1 = a1 | tb
				tb := a4
				tb = tb & 1
				if tb ~= 0 then
					// RIR: fu=1, SHL=0xc24, SHR=0xc14
					a1 = a1 | 1
					if a4 == ShiftKind.SHL_IMM then
						movi @a2, (0xc24 << 20) | (1 << 10) // wrap=bit42
					else
						movi @a2, (0xc14 << 20) | (1 << 10)
					end
				else
					// RRR: fu=2, SHL=0xe24, SHR=0xe14
					a1 = a1 | 2
					if a4 == ShiftKind.SHL_REG then
						movi @a2, (0xe24 << 20) | (1 << 10)
					else
						movi @a2, (0xe14 << 20) | (1 << 10)
					end
				end
				if a4 >=u ShiftKind.SHRS_REG then
					movi @tb, 1 << 19 // bit 51 = signed
					a2 = a2 | tb
				end
			else
				// SM50: SHL(reg=0x5c48, imm=0x3848), SHR(reg=0x5c28, imm=0x3828), wrap=bit39, signed=bit48
				a1 = a1 & 0xff
				a2 = a2 & 0xff
				a2 = a2 << 8
				a1 = a1 | a2
				a3 = a3 & 0xff
				a3 = a3 << 20
				a1 = a1 | a3
				movi @tb, PRED_PT << 16
				a1 = a1 | tb
				tb := a4
				tb = tb & 1
				if tb ~= 0 then
					if a4 == ShiftKind.SHL_IMM then
						movi @a2, (0x3848 << 16) | (1 << 7)
					else
						movi @a2, (0x3828 << 16) | (1 << 7)
					end
				else
					if a4 == ShiftKind.SHL_REG then
						movi @a2, (0x5c48 << 16) | (1 << 7)
					else
						movi @a2, (0x5c28 << 16) | (1 << 7)
					end
				end
				if a4 >=u ShiftKind.SHRS_REG then
					movi @tb, 1 << 16 // bit 48 = signed
					a2 = a2 | tb
				end
			end
			a3 = SchedKind.ALU
			invoke _emit_raw
		end
		ret
	end

// _em_prmt(ctx, dst, s0, s1, sel16) -> i64 (PRMT.Index with 16-bit immediate selector)
_em_prmt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, align 16
			ta = mem32[a0 + LowerCtx.isa]
			a4 = a4 & 0xffff
			if ta == ISA_SM30 then
				// Form A Imm20: unit=Move(4), opc=0x09, dst[19:14], s0[25:20], sel[41:26], form=3[47:46], s1[54:49]
				a1 = a1 & 0x3f
				a1 = a1 << 14
				a2 = a2 & 0x3f
				a2 = a2 << 20
				a1 = a1 | a2
				tb := a4
				tb = tb << 26
				a1 = a1 | tb
				movi @tb, 4 | (PRED_PT << 10)
				a1 = a1 | tb
				a2 := a4
				a2 = a2 >> 6
				a3 = a3 & 0x3f
				a3 = a3 << 17 // bits [54:49]
				a2 = a2 | a3
				movi @tb, (0x09 << 26) | (3 << 14)
				a2 = a2 | tb
			elseif ta == ISA_SM35 then
				// RIR: fu=1, opc=0xb60, dst[9:2], s0[17:10], PT[21:18], sel[38:23], s1[49:42]
				a1 = a1 & 0xff
				a1 = a1 << 2
				a2 = a2 & 0xff
				a2 = a2 << 10
				a1 = a1 | a2
				tb := a4
				tb = tb << 23
				a1 = a1 | tb
				movi @tb, 1 | (PRED_PT << 18)
				a1 = a1 | tb
				a2 := a4
				a2 = a2 >> 9
				a3 = a3 & 0xff
				a3 = a3 << 10 // bits [49:42]
				a2 = a2 | a3
				movi @tb, 0xb60 << 20
				a2 = a2 | tb
			else
				// SM50: opc=0x36c0, dst[7:0], s0[15:8], PT[19:16], sel[35:20], s1[46:39]
				a1 = a1 & 0xff
				a2 = a2 & 0xff
				a2 = a2 << 8
				a1 = a1 | a2
				tb := a4
				tb = tb << 20
				a1 = a1 | tb
				movi @tb, PRED_PT << 16
				a1 = a1 | tb
				a2 := a4
				a2 = a2 >> 12
				a3 = a3 & 0xff
				a3 = a3 << 7 // bits [46:39]
				a2 = a2 | a3
				movi @tb, 0x36c0 << 16
				a2 = a2 | tb
			end
			a3 = SchedKind.ALU
			invoke _emit_raw
		end
		ret
	end

// _em_imnmx(ctx, dst, s0, s1, is_max, is_signed) -> i64
_em_imnmx:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5
		let ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, align 16
			// min_pred4 = PT(7) for MIN, !PT(15) for MAX
			if a4 ~= 0 then
				a4 = 0xf
			else
				a4 = 0x7
			end
			ta = mem32[a0 + LowerCtx.isa]
			if ta == ISA_SM30 then
				a1 = a1 & 0x3f
				a1 = a1 << 14
				a2 = a2 & 0x3f
				a2 = a2 << 20
				a1 = a1 | a2
				a3 = a3 & 0x3f
				a3 = a3 << 26
				a1 = a1 | a3
				movi @tb, 3 | (PRED_PT << 10)
				a1 = a1 | tb
				if a5 ~= 0 then
					a1 = a1 | (1 << 5)
				end
				a2 := a4
				a2 = a2 << 17 // [52:49]
				movi @tb, 0x02 << 26
				a2 = a2 | tb
			elseif ta == ISA_SM35 then
				a1 = a1 & 0xff
				a1 = a1 << 2
				a2 = a2 & 0xff
				a2 = a2 << 10
				a1 = a1 | a2
				a3 = a3 & 0xff
				a3 = a3 << 23
				a1 = a1 | a3
				movi @tb, 2 | (PRED_PT << 18)
				a1 = a1 | tb
				a2 := a4
				a2 = a2 << 10 // [45:42]
				movi @tb, 0xe10 << 20
				a2 = a2 | tb
				if a5 ~= 0 then
					movi @tb, 1 << 19 // bit 51
					a2 = a2 | tb
				end
			else
				a1 = a1 & 0xff
				a2 = a2 & 0xff
				a2 = a2 << 8
				a1 = a1 | a2
				a3 = a3 & 0xff
				a3 = a3 << 20
				a1 = a1 | a3
				movi @tb, PRED_PT << 16
				a1 = a1 | tb
				a2 := a4
				a2 = a2 << 7 // [42:39]
				movi @tb, 0x5c20 << 16
				a2 = a2 | tb
				if a5 ~= 0 then
					movi @tb, 1 << 16 // bit 48
					a2 = a2 | tb
				end
			end
			a3 = SchedKind.ALU
			invoke _emit_raw
		end
		ret
	end

// _em_cmp_pred(ctx, pdst, s0, s1, cmp_op: SH_CMP_*, cmp_type: SH_CMPTYPE_*) -> i64
// Writes result predicate to pdst (P0..P6) using ISETP or FSETP.
_em_cmp_pred:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5
		let ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, abi.s0, align 16
			let hw_cmp @ abi.s0
			// Map SH_CMP_*: 0=LT->1, 1=LE->3, 2=GT->4, 3=GE->6, 4=EQ->2, 5=NE->5
			match a4
				when shir.SH_CMP_LT then
					hw_cmp = 1
				when shir.SH_CMP_LE then
					hw_cmp = 3
				when shir.SH_CMP_GT then
					hw_cmp = 4
				when shir.SH_CMP_GE then
					hw_cmp = 6
				when shir.SH_CMP_EQ then
					hw_cmp = 2
				else
					hw_cmp = 5
			end
			ta = mem32[a0 + LowerCtx.isa]
			if a5 == shir.SH_CMPTYPE_F32 then
				// FSETP pdst, PT, s0, s1, PT (AND)
				if ta == ISA_SM30 then
					// unit=Float(0), opc=0x08, pdst1=PT[16:14], pdst0[19:17], s0[25:20], s1[31:26], accum=PT[52:49], cmp[58:55]
					a1 = a1 & 7
					a1 = a1 << 17
					a2 = a2 & 0x3f
					a2 = a2 << 20
					a1 = a1 | a2
					a3 = a3 & 0x3f
					a3 = a3 << 26
					a1 = a1 | a3
					movi @tb, (PRED_PT << 10) | (PRED_PT << 14)
					a1 = a1 | tb
					a2 := hw_cmp
					a2 = a2 << 23 // bits [58:55]
					movi @tb, (0x08 << 26) | (PRED_PT << 17)
					a2 = a2 | tb
				elseif ta == ISA_SM35 then
					// fu=2, RRR opc=0x1d8 | (3<<10) = 0xdd8, pdst1=PT[4:2], pdst0[7:5], s0[17:10], PT[21:18], s1[30:23], accum=PT[45:42], cmp[54:51]
					a1 = a1 & 7
					a1 = a1 << 5
					a2 = a2 & 0xff
					a2 = a2 << 10
					a1 = a1 | a2
					a3 = a3 & 0xff
					a3 = a3 << 23
					a1 = a1 | a3
					movi @tb, 2 | (PRED_PT << 2) | (PRED_PT << 18)
					a1 = a1 | tb
					a2 := hw_cmp
					a2 = a2 << 19 // bits [54:51]
					movi @tb, (0xdd8 << 20) | (PRED_PT << 10)
					a2 = a2 | tb
				else
					// SM50: opc=0x5bb0, pdst1=PT[2:0], pdst0[5:3], s0[15:8], PT[19:16], s1[27:20], accum=PT[42:39], cmp[51:48]
					a1 = a1 & 7
					a1 = a1 << 3
					a2 = a2 & 0xff
					a2 = a2 << 8
					a1 = a1 | a2
					a3 = a3 & 0xff
					a3 = a3 << 20
					a1 = a1 | a3
					movi @tb, PRED_PT | (PRED_PT << 16)
					a1 = a1 | tb
					a2 := hw_cmp
					a2 = a2 << 16 // bits [51:48]
					movi @tb, (0x5bb0 << 16) | (PRED_PT << 7)
					a2 = a2 | tb
				end
			else
				// ISETP pdst, PT, s0, s1, PT (AND)
				if ta == ISA_SM30 then
					// unit=Int(3), opc=0x06, signed=[5], pdst1=PT[16:14], pdst0[19:17], s0[25:20], s1[31:26], accum=PT[52:49], cmp[57:55]
					a1 = a1 & 7
					a1 = a1 << 17
					a2 = a2 & 0x3f
					a2 = a2 << 20
					a1 = a1 | a2
					a3 = a3 & 0x3f
					a3 = a3 << 26
					a1 = a1 | a3
					movi @tb, 3 | (PRED_PT << 10) | (PRED_PT << 14)
					a1 = a1 | tb
					if a5 == shir.SH_CMPTYPE_S32 then
						a1 = a1 | (1 << 5)
					end
					a2 := hw_cmp
					a2 = a2 << 23 // bits [57:55]
					movi @tb, (0x06 << 26) | (PRED_PT << 17)
					a2 = a2 | tb
				elseif ta == ISA_SM35 then
					// fu=2, RRR opc=0x1b0 | (3<<10) = 0xdb0, signed=[51], cmp[54:52]
					a1 = a1 & 7
					a1 = a1 << 5
					a2 = a2 & 0xff
					a2 = a2 << 10
					a1 = a1 | a2
					a3 = a3 & 0xff
					a3 = a3 << 23
					a1 = a1 | a3
					movi @tb, 2 | (PRED_PT << 2) | (PRED_PT << 18)
					a1 = a1 | tb
					a2 := hw_cmp
					a2 = a2 << 20 // bits [54:52]
					movi @tb, (0xdb0 << 20) | (PRED_PT << 10)
					a2 = a2 | tb
					if a5 == shir.SH_CMPTYPE_S32 then
						movi @tb, 1 << 19 // bit 51
						a2 = a2 | tb
					end
				else
					// SM50: opc=0x5b60, signed=[48], cmp[51:49]
					a1 = a1 & 7
					a1 = a1 << 3
					a2 = a2 & 0xff
					a2 = a2 << 8
					a1 = a1 | a2
					a3 = a3 & 0xff
					a3 = a3 << 20
					a1 = a1 | a3
					movi @tb, PRED_PT | (PRED_PT << 16)
					a1 = a1 | tb
					a2 := hw_cmp
					a2 = a2 << 17 // bits [51:49]
					movi @tb, (0x5b60 << 16) | (PRED_PT << 7)
					a2 = a2 | tb
					if a5 == shir.SH_CMPTYPE_S32 then
						movi @tb, 1 << 16 // bit 48
						a2 = a2 | tb
					end
				end
			end
			a3 = SchedKind.PRED
			invoke _emit_raw
		end
		ret
	end

// _em_sel(ctx, dst, s0, s1, pred4, is_s1_imm) -> i64 (dst = pred ? s0 : s1)
_em_sel:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5
		let ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, align 16
			ta = mem32[a0 + LowerCtx.isa]
			a4 = a4 & 0xf
			if ta == ISA_SM30 then
				a1 = a1 & 0x3f
				a1 = a1 << 14
				a2 = a2 & 0x3f
				a2 = a2 << 20
				a1 = a1 | a2
				if a5 ~= 0 then
					tb := a3
					tb = tb & 0x7ffff
					tb = tb << 26
					a1 = a1 | tb
					a2 := a3
					a2 = a2 >> 6
					a2 = a2 & 0x1fff
					movi @tb, (0x08 << 26) | (3 << 14)
					a2 = a2 | tb
				else
					a3 = a3 & 0x3f
					a3 = a3 << 26
					a1 = a1 | a3
					movi @a2, 0x08 << 26
				end
				movi @tb, 4 | (PRED_PT << 10)
				a1 = a1 | tb
				a4 = a4 << 17 // [52:49]
				a2 = a2 | a4
			elseif ta == ISA_SM35 then
				a1 = a1 & 0xff
				a1 = a1 << 2
				a2 = a2 & 0xff
				a2 = a2 << 10
				a1 = a1 | a2
				if a5 ~= 0 then
					tb := a3
					tb = tb & 0x7ffff
					tb = tb << 23
					a1 = a1 | tb
					movi @tb, 1 | (PRED_PT << 18)
					a1 = a1 | tb
					a2 := a3
					a2 = a2 >> 9
					a2 = a2 & 0x3ff
					movi @tb, 0xc50 << 20
					a2 = a2 | tb
				else
					a3 = a3 & 0xff
					a3 = a3 << 23
					a1 = a1 | a3
					movi @tb, 2 | (PRED_PT << 18)
					a1 = a1 | tb
					movi @a2, 0xe50 << 20
				end
				a4 = a4 << 10 // [45:42]
				a2 = a2 | a4
			else
				a1 = a1 & 0xff
				a2 = a2 & 0xff
				a2 = a2 << 8
				a1 = a1 | a2
				if a5 ~= 0 then
					tb := a3
					tb = tb & 0x7ffff
					tb = tb << 20
					a1 = a1 | tb
					a2 := a3
					a2 = a2 >> 12
					a2 = a2 & 0x7f
					movi @tb, 0x38a0 << 16
					a2 = a2 | tb
				else
					a3 = a3 & 0xff
					a3 = a3 << 20
					a1 = a1 | a3
					movi @a2, 0x5ca0 << 16
				end
				movi @tb, PRED_PT << 16
				a1 = a1 | tb
				a4 = a4 << 7 // [42:39]
				a2 = a2 | a4
			end
			a3 = SchedKind.ALU
			invoke _emit_raw
		end
		ret
	end

// _em_fadd(ctx, dst, s0, s1, kind: FADD_*) -> i64
_em_fadd:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, align 16
			ta = mem32[a0 + LowerCtx.isa]
			if ta == ISA_SM30 then
				// unit=Float(0), opc=0x14, abs0=[7], neg1=[8], neg0=[9], sat=[49]
				a1 = a1 & 0x3f
				a1 = a1 << 14
				a2 = a2 & 0x3f
				a2 = a2 << 20
				a1 = a1 | a2
				a3 = a3 & 0x3f
				a3 = a3 << 26
				a1 = a1 | a3
				movi @tb, PRED_PT << 10
				a1 = a1 | tb
				movi @a2, 0x14 << 26
				if a4 == FaddKind.SUB then
					a1 = a1 | (1 << 8)
				elseif a4 == FaddKind.NEG then
					a1 = a1 | (1 << 9)
				elseif a4 == FaddKind.ABS then
					a1 = a1 | (1 << 7)
				elseif a4 == FaddKind.SAT then
					movi @tb, 1 << 17 // bit 49
					a2 = a2 | tb
				end
			elseif ta == ISA_SM35 then
				// fu=2, RRR opc=0xe2c, neg1=[48], abs0=[49], neg0=[51], sat=[53]
				a1 = a1 & 0xff
				a1 = a1 << 2
				a2 = a2 & 0xff
				a2 = a2 << 10
				a1 = a1 | a2
				a3 = a3 & 0xff
				a3 = a3 << 23
				a1 = a1 | a3
				movi @tb, 2 | (PRED_PT << 18)
				a1 = a1 | tb
				movi @a2, 0xe2c << 20
				if a4 == FaddKind.SUB then
					movi @tb, 1 << 16 // bit 48
					a2 = a2 | tb
				elseif a4 == FaddKind.NEG then
					movi @tb, 1 << 19 // bit 51
					a2 = a2 | tb
				elseif a4 == FaddKind.ABS then
					movi @tb, 1 << 17 // bit 49
					a2 = a2 | tb
				elseif a4 == FaddKind.SAT then
					movi @tb, 1 << 21 // bit 53
					a2 = a2 | tb
				end
			else
				// SM50: opc=0x5c58, neg1=[45], abs0=[46], neg0=[48], sat=[50]
				a1 = a1 & 0xff
				a2 = a2 & 0xff
				a2 = a2 << 8
				a1 = a1 | a2
				a3 = a3 & 0xff
				a3 = a3 << 20
				a1 = a1 | a3
				movi @tb, PRED_PT << 16
				a1 = a1 | tb
				movi @a2, 0x5c58 << 16
				if a4 == FaddKind.SUB then
					movi @tb, 1 << 13 // bit 45
					a2 = a2 | tb
				elseif a4 == FaddKind.NEG then
					movi @tb, 1 << 16 // bit 48
					a2 = a2 | tb
				elseif a4 == FaddKind.ABS then
					movi @tb, 1 << 14 // bit 46
					a2 = a2 | tb
				elseif a4 == FaddKind.SAT then
					movi @tb, 1 << 18 // bit 50
					a2 = a2 | tb
				end
			end
			a3 = SchedKind.ALU
			invoke _emit_raw
		end
		ret
	end

// _em_fmul(ctx, dst, s0, s1) -> i64
_em_fmul:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, align 16
			ta = mem32[a0 + LowerCtx.isa]
			if ta == ISA_SM30 then
				a1 = a1 & 0x3f
				a1 = a1 << 14
				a2 = a2 & 0x3f
				a2 = a2 << 20
				a1 = a1 | a2
				a3 = a3 & 0x3f
				a3 = a3 << 26
				a1 = a1 | a3
				movi @tb, PRED_PT << 10
				a1 = a1 | tb
				movi @a2, 0x16 << 26
			elseif ta == ISA_SM35 then
				a1 = a1 & 0xff
				a1 = a1 << 2
				a2 = a2 & 0xff
				a2 = a2 << 10
				a1 = a1 | a2
				a3 = a3 & 0xff
				a3 = a3 << 23
				a1 = a1 | a3
				movi @tb, 2 | (PRED_PT << 18)
				a1 = a1 | tb
				movi @a2, 0xe34 << 20
			else
				a1 = a1 & 0xff
				a2 = a2 & 0xff
				a2 = a2 << 8
				a1 = a1 | a2
				a3 = a3 & 0xff
				a3 = a3 << 20
				a1 = a1 | a3
				movi @tb, PRED_PT << 16
				a1 = a1 | tb
				movi @a2, 0x5c68 << 16
			end
			a3 = SchedKind.ALU
			invoke _emit_raw
		end
		ret
	end

// _em_ffma(ctx, dst, s0, s1, s2, neg_ab) -> i64
_em_ffma:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5
		let ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, align 16
			ta = mem32[a0 + LowerCtx.isa]
			if ta == ISA_SM30 then
				a1 = a1 & 0x3f
				a1 = a1 << 14
				a2 = a2 & 0x3f
				a2 = a2 << 20
				a1 = a1 | a2
				a3 = a3 & 0x3f
				a3 = a3 << 26
				a1 = a1 | a3
				movi @tb, PRED_PT << 10
				a1 = a1 | tb
				if a5 ~= 0 then
					a1 = a1 | (1 << 9)
				end
				a2 := a4
				a2 = a2 & 0x3f
				a2 = a2 << 17 // [54:49]
				movi @tb, 0x0c << 26
				a2 = a2 | tb
			elseif ta == ISA_SM35 then
				// fu=2, RRR opc=0x0c0 | (3<<10) = 0xcc0, s2[49:42], neg_ab=[51]
				a1 = a1 & 0xff
				a1 = a1 << 2
				a2 = a2 & 0xff
				a2 = a2 << 10
				a1 = a1 | a2
				a3 = a3 & 0xff
				a3 = a3 << 23
				a1 = a1 | a3
				movi @tb, 2 | (PRED_PT << 18)
				a1 = a1 | tb
				a2 := a4
				a2 = a2 & 0xff
				a2 = a2 << 10 // [49:42]
				movi @tb, 0xcc0 << 20
				a2 = a2 | tb
				if a5 ~= 0 then
					movi @tb, 1 << 19 // bit 51
					a2 = a2 | tb
				end
			else
				// SM50: opc=0x5980, s2[46:39], neg_ab=[48]
				a1 = a1 & 0xff
				a2 = a2 & 0xff
				a2 = a2 << 8
				a1 = a1 | a2
				a3 = a3 & 0xff
				a3 = a3 << 20
				a1 = a1 | a3
				movi @tb, PRED_PT << 16
				a1 = a1 | tb
				a2 := a4
				a2 = a2 & 0xff
				a2 = a2 << 7 // [46:39]
				movi @tb, 0x5980 << 16
				a2 = a2 | tb
				if a5 ~= 0 then
					movi @tb, 1 << 16 // bit 48
					a2 = a2 | tb
				end
			end
			a3 = SchedKind.ALU
			invoke _emit_raw
		end
		ret
	end

// _em_fmnmx(ctx, dst, s0, s1, is_max) -> i64
_em_fmnmx:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, align 16
			if a4 ~= 0 then
				a4 = 0xf
			else
				a4 = 0x7
			end
			ta = mem32[a0 + LowerCtx.isa]
			if ta == ISA_SM30 then
				a1 = a1 & 0x3f
				a1 = a1 << 14
				a2 = a2 & 0x3f
				a2 = a2 << 20
				a1 = a1 | a2
				a3 = a3 & 0x3f
				a3 = a3 << 26
				a1 = a1 | a3
				movi @tb, PRED_PT << 10
				a1 = a1 | tb
				a2 := a4
				a2 = a2 << 17
				movi @tb, 0x02 << 26
				a2 = a2 | tb
			elseif ta == ISA_SM35 then
				a1 = a1 & 0xff
				a1 = a1 << 2
				a2 = a2 & 0xff
				a2 = a2 << 10
				a1 = a1 | a2
				a3 = a3 & 0xff
				a3 = a3 << 23
				a1 = a1 | a3
				movi @tb, 2 | (PRED_PT << 18)
				a1 = a1 | tb
				a2 := a4
				a2 = a2 << 10
				movi @tb, 0xe30 << 20
				a2 = a2 | tb
			else
				a1 = a1 & 0xff
				a2 = a2 & 0xff
				a2 = a2 << 8
				a1 = a1 | a2
				a3 = a3 & 0xff
				a3 = a3 << 20
				a1 = a1 | a3
				movi @tb, PRED_PT << 16
				a1 = a1 | tb
				a2 := a4
				a2 = a2 << 7
				movi @tb, 0x5c60 << 16
				a2 = a2 | tb
			end
			a3 = SchedKind.ALU
			invoke _emit_raw
		end
		ret
	end

// _em_mufu(ctx, dst, src, op: MUFU_*) -> i64
// Automatically prepends RRO.SINCOS before SIN/COS and RRO.EX2 before EX2 (required on all SM < 70!).
_em_mufu:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			let ctx @ abi.s0, dst @ abi.s1, src @ abi.s2, op @ abi.s3
			ctx := a0
			dst := a1
			src := a2
			op := a3
			if op <=u MufuKind.EX2 then
				// Emit RRO into S0: rro_op = (op == MufuKind.EX2 ? 1 : 0)
				ta = mem32[ctx + LowerCtx.isa]
				a1 = mem32[ctx + LowerCtx.scr]
				if ta == ISA_SM30 then
					// Form B: unit=Float(0), opc=0x18, op=[5], PT[13:10], dst[19:14], src[31:26]
					a1 = a1 & 0x3f
					a1 = a1 << 14
					tb := src
					tb = tb & 0x3f
					tb = tb << 26
					a1 = a1 | tb
					movi @tb, PRED_PT << 10
					a1 = a1 | tb
					if op == MufuKind.EX2 then
						a1 = a1 | (1 << 5)
					end
					movi @a2, 0x18 << 26
				elseif ta == ISA_SM35 then
					// fu=2, opc=0xe48, dst[9:2], PT[21:18], src[30:23], op=[42]
					a1 = a1 & 0xff
					a1 = a1 << 2
					tb := src
					tb = tb & 0xff
					tb = tb << 23
					a1 = a1 | tb
					movi @tb, 2 | (PRED_PT << 18)
					a1 = a1 | tb
					movi @a2, 0xe48 << 20
					if op == MufuKind.EX2 then
						movi @tb, 1 << 10 // bit 42
						a2 = a2 | tb
					end
				else
					// SM50: opc=0x5c90, dst[7:0], PT[19:16], src[27:20], op=[39]
					a1 = a1 & 0xff
					tb := src
					tb = tb & 0xff
					tb = tb << 20
					a1 = a1 | tb
					movi @tb, PRED_PT << 16
					a1 = a1 | tb
					movi @a2, 0x5c90 << 16
					if op == MufuKind.EX2 then
						movi @tb, 1 << 7 // bit 39
						a2 = a2 | tb
					end
				end
				a0 := ctx
				a3 = SchedKind.VAR_W
				invoke _emit_raw
				if rv ~= 0 then
					goto .mf_ret
				end
				src = mem32[ctx + LowerCtx.scr]
			end
			// Emit MUFU dst, src, op
			ta = mem32[ctx + LowerCtx.isa]
			if ta == ISA_SM30 then
				// unit=Float(0), opc=0x32, PT[13:10], dst[19:14], src[25:20], op[29:26]
				a1 := dst
				a1 = a1 & 0x3f
				a1 = a1 << 14
				tb := src
				tb = tb & 0x3f
				tb = tb << 20
				a1 = a1 | tb
				tb := op
				tb = tb & 0xf
				tb = tb << 26
				a1 = a1 | tb
				movi @tb, PRED_PT << 10
				a1 = a1 | tb
				movi @a2, 0x32 << 26
			elseif ta == ISA_SM35 then
				// fu=2, opc=0x840, dst[9:2], src[17:10], PT[21:18], op[26:23]
				a1 := dst
				a1 = a1 & 0xff
				a1 = a1 << 2
				tb := src
				tb = tb & 0xff
				tb = tb << 10
				a1 = a1 | tb
				tb := op
				tb = tb & 0xf
				tb = tb << 23
				a1 = a1 | tb
				movi @tb, 2 | (PRED_PT << 18)
				a1 = a1 | tb
				movi @a2, 0x840 << 20
			else
				// SM50: opc=0x5080, dst[7:0], src[15:8], PT[19:16], op[23:20]
				a1 := dst
				a1 = a1 & 0xff
				tb := src
				tb = tb & 0xff
				tb = tb << 8
				a1 = a1 | tb
				tb := op
				tb = tb & 0xf
				tb = tb << 20
				a1 = a1 | tb
				movi @tb, PRED_PT << 16
				a1 = a1 | tb
				movi @a2, 0x5080 << 16
			end
			a0 := ctx
			a3 = SchedKind.VAR_W
			invoke _emit_raw
			.mf_ret:
		end
		ret
	end

// _em_cvt(ctx, dst, src, kind: CVT_*) -> i64 (F2F / F2I / I2F)
_em_cvt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, align 16
			ta = mem32[a0 + LowerCtx.isa]
			if ta == ISA_SM30 then
				// Form B: unit=Move(4), F2F=0x04, F2I=0x05, I2F=0x06
				// dst[19:14], src[31:26], dst_sz[21:20], src_sz[24:23], rnd[50:49], hi=[56]
				a1 = a1 & 0x3f
				a1 = a1 << 14
				a2 = a2 & 0x3f
				a2 = a2 << 26
				a1 = a1 | a2
				movi @tb, 4 | (PRED_PT << 10)
				a1 = a1 | tb
				match a3
					when CvtKind.FLOOR then
						a1 = a1 | (1 << 7) // int_rnd
						movi @tb, (2 << 20) | (2 << 23)
						a1 = a1 | tb
						movi @a2, (0x04 << 26) | (1 << 17) // RM=1
					when CvtKind.TRUNC then
						a1 = a1 | (1 << 7)
						movi @tb, (2 << 20) | (2 << 23)
						a1 = a1 | tb
						movi @a2, (0x04 << 26) | (3 << 17) // RZ=3
					when CvtKind.I2F_U32 then
						movi @tb, (2 << 20) | (2 << 23)
						a1 = a1 | tb
						movi @a2, 0x06 << 26
					when CvtKind.I2F_S32 then
						movi @tb, (1 << 9) | (2 << 20) | (2 << 23)
						a1 = a1 | tb
						movi @a2, 0x06 << 26
					when CvtKind.F2I_U32 then
						movi @tb, (2 << 20) | (2 << 23)
						a1 = a1 | tb
						movi @a2, (0x05 << 26) | (3 << 17) // RZ=3
					when CvtKind.F2I_S32 then
						movi @tb, (1 << 7) | (2 << 20) | (2 << 23)
						a1 = a1 | tb
						movi @a2, (0x05 << 26) | (3 << 17) // RZ=3
					when CvtKind.F16_LO then
						movi @tb, (2 << 20) | (1 << 23) // F32 <- F16
						a1 = a1 | tb
						movi @a2, 0x04 << 26
					when CvtKind.F16_HI then
						movi @tb, (2 << 20) | (1 << 23)
						a1 = a1 | tb
						movi @a2, (0x04 << 26) | (1 << 24) // bit 56 = .H1
					else
						// CvtKind.F32_F16
						movi @tb, (1 << 20) | (2 << 23) // F16 <- F32
						a1 = a1 | tb
						movi @a2, 0x04 << 26
				end
			elseif ta == ISA_SM35 then
				// fu=2, F2F=0xe54, F2I=0xe58, I2F=0xe5c
				// dst[9:2], dst_sz[11:10], src_sz[13:12], PT[21:18], src[30:23], rnd[43:42], hi=[44], int_rnd=[45]
				a1 = a1 & 0xff
				a1 = a1 << 2
				a2 = a2 & 0xff
				a2 = a2 << 23
				a1 = a1 | a2
				movi @tb, 2 | (PRED_PT << 18)
				a1 = a1 | tb
				match a3
					when CvtKind.FLOOR then
						movi @tb, (2 << 10) | (2 << 12)
						a1 = a1 | tb
						movi @a2, (0xe54 << 20) | (1 << 10) | (1 << 13) // RM=1, int_rnd
					when CvtKind.TRUNC then
						movi @tb, (2 << 10) | (2 << 12)
						a1 = a1 | tb
						movi @a2, (0xe54 << 20) | (3 << 10) | (1 << 13) // RZ=3, int_rnd
					when CvtKind.I2F_U32 then
						movi @tb, (2 << 10) | (2 << 12)
						a1 = a1 | tb
						movi @a2, 0xe5c << 20
					when CvtKind.I2F_S32 then
						movi @tb, (2 << 10) | (2 << 12) | (1 << 15)
						a1 = a1 | tb
						movi @a2, 0xe5c << 20
					when CvtKind.F2I_U32 then
						movi @tb, (2 << 10) | (2 << 12)
						a1 = a1 | tb
						movi @a2, (0xe58 << 20) | (3 << 10) // RZ=3
					when CvtKind.F2I_S32 then
						movi @tb, (2 << 10) | (2 << 12) | (1 << 14)
						a1 = a1 | tb
						movi @a2, (0xe58 << 20) | (3 << 10)
					when CvtKind.F16_LO then
						movi @tb, (2 << 10) | (1 << 12)
						a1 = a1 | tb
						movi @a2, 0xe54 << 20
					when CvtKind.F16_HI then
						movi @tb, (2 << 10) | (1 << 12)
						a1 = a1 | tb
						movi @a2, (0xe54 << 20) | (1 << 12) // bit 44 = .H1
					else
						movi @tb, (1 << 10) | (2 << 12)
						a1 = a1 | tb
						movi @a2, 0xe54 << 20
				end
			else
				// SM50: F2F=0x5ca8, F2I=0x5cb0, I2F=0x5cb8
				// dst[7:0], dst_sz[9:8], src_sz[11:10], PT[19:16], src[27:20], rnd[40:39], hi=[41], int_rnd=[42]
				a1 = a1 & 0xff
				a2 = a2 & 0xff
				a2 = a2 << 20
				a1 = a1 | a2
				movi @tb, PRED_PT << 16
				a1 = a1 | tb
				match a3
					when CvtKind.FLOOR then
						movi @tb, (2 << 8) | (2 << 10)
						a1 = a1 | tb
						movi @a2, (0x5ca8 << 16) | (1 << 7) | (1 << 10)
					when CvtKind.TRUNC then
						movi @tb, (2 << 8) | (2 << 10)
						a1 = a1 | tb
						movi @a2, (0x5ca8 << 16) | (3 << 7) | (1 << 10)
					when CvtKind.I2F_U32 then
						movi @tb, (2 << 8) | (2 << 10)
						a1 = a1 | tb
						movi @a2, 0x5cb8 << 16
					when CvtKind.I2F_S32 then
						movi @tb, (2 << 8) | (2 << 10) | (1 << 13)
						a1 = a1 | tb
						movi @a2, 0x5cb8 << 16
					when CvtKind.F2I_U32 then
						movi @tb, (2 << 8) | (2 << 10)
						a1 = a1 | tb
						movi @a2, (0x5cb0 << 16) | (3 << 7)
					when CvtKind.F2I_S32 then
						movi @tb, (2 << 8) | (2 << 10) | (1 << 12)
						a1 = a1 | tb
						movi @a2, (0x5cb0 << 16) | (3 << 7)
					when CvtKind.F16_LO then
						movi @tb, (2 << 8) | (1 << 10)
						a1 = a1 | tb
						movi @a2, 0x5ca8 << 16
					when CvtKind.F16_HI then
						movi @tb, (2 << 8) | (1 << 10)
						a1 = a1 | tb
						movi @a2, (0x5ca8 << 16) | (1 << 9) // bit 41 = .H1
					else
						movi @tb, (1 << 8) | (2 << 10)
						a1 = a1 | tb
						movi @a2, 0x5ca8 << 16
				end
			end
			a3 = SchedKind.VAR_W
			invoke _emit_raw
		end
		ret
	end

// _em_mem(ctx, reg, addr_reg, kind: MemKind.LDG/STG/LDS/STS) -> i64
// All global ops use 64-bit even-aligned addr_reg (A64=.E, B32=4); shared ops use 32-bit byte offset.
_em_mem:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, align 16
			ta = mem32[a0 + LowerCtx.isa]
			if ta == ISA_SM30 then
				// unit=Mem(5), mtype=B32(4)[7:5], PT[13:10], reg[19:14], addr[25:20]
				// LD.E: opc=0x20, a64=[58] -> hi |= 0x21<<26; ST.E: opc=0x24, a64=[58] -> hi |= 0x25<<26
				// LDS:  opc=0x30, shared=[56]; STS: opc=0x32, shared=[56]
				a1 = a1 & 0x3f
				a1 = a1 << 14
				a2 = a2 & 0x3f
				a2 = a2 << 20
				a1 = a1 | a2
				movi @tb, 5 | (4 << 5) | (PRED_PT << 10)
				a1 = a1 | tb
				if a3 == MemKind.LDG then
					movi @a2, (0x20 << 26) | (1 << 26) // bit 58 = A64
					a3 = SchedKind.VAR_RW
				elseif a3 == MemKind.STG then
					movi @a2, (0x24 << 26) | (1 << 26)
					a3 = SchedKind.VAR_R
				elseif a3 == MemKind.LDS then
					movi @a2, (0x30 << 26) | (1 << 24) // bit 56 = shared
					a3 = SchedKind.VAR_RW
				else
					movi @a2, (0x32 << 26) | (1 << 24)
					a3 = SchedKind.VAR_R
				end
			elseif ta == ISA_SM35 then
				a1 = a1 & 0xff
				a1 = a1 << 2
				a2 = a2 & 0xff
				a2 = a2 << 10
				a1 = a1 | a2
				movi @tb, PRED_PT << 18
				a1 = a1 | tb
				if a3 == MemKind.LDG then
					// fu=0, opc=0xc00, a64=[55], mtype=4[58:56]
					movi @a2, (0xc00 << 20) | (1 << 23) | (4 << 24)
					a3 = SchedKind.VAR_RW
				elseif a3 == MemKind.STG then
					// fu=0, opc=0xe00, a64=[55], mtype=4[58:56]
					movi @a2, (0xe00 << 20) | (1 << 23) | (4 << 24)
					a3 = SchedKind.VAR_R
				elseif a3 == MemKind.LDS then
					// fu=2, opc=0x7a4, mtype=4[53:51]
					a1 = a1 | 2
					movi @a2, (0x7a4 << 20) | (4 << 19)
					a3 = SchedKind.VAR_RW
				else
					// fu=2, opc=0x7ac, mtype=4[53:51]
					a1 = a1 | 2
					movi @a2, (0x7ac << 20) | (4 << 19)
					a3 = SchedKind.VAR_R
				end
			else
				// SM50: reg[7:0], addr[15:8], PT[19:16], a64=[45], mtype=4[50:48]
				a1 = a1 & 0xff
				a2 = a2 & 0xff
				a2 = a2 << 8
				a1 = a1 | a2
				movi @tb, PRED_PT << 16
				a1 = a1 | tb
				if a3 == MemKind.LDG then
					movi @a2, (0xeed0 << 16) | (1 << 13) | (4 << 16)
					a3 = SchedKind.VAR_RW
				elseif a3 == MemKind.STG then
					movi @a2, (0xeed8 << 16) | (1 << 13) | (4 << 16)
					a3 = SchedKind.VAR_R
				elseif a3 == MemKind.LDS then
					movi @a2, (0xef48 << 16) | (4 << 16)
					a3 = SchedKind.VAR_RW
				else
					movi @a2, (0xef58 << 16) | (4 << 16)
					a3 = SchedKind.VAR_R
				end
			end
			invoke _emit_raw
		end
		ret
	end

// _em_atom(ctx, dst, addr_reg, data_reg, kind: ATOM_*) -> i64
// For ATOM_CAS_U32, data_reg MUST be an even-aligned 2-register pair [expected, desired]!
_em_atom:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, align 16
			ta = mem32[a0 + LowerCtx.isa]
			if ta == ISA_SM30 then
				// unit=Mem(5), opc=0x11, op[8:5], typ[0]=[9], typ[3:1]=[61:59]
				// data[19:14], addr[25:20], dst[48:43]; for CAS: [54:49] = data_reg + 1
				tb := a3
				tb = tb & 0x3f
				tb = tb << 14
				a2 = a2 & 0x3f
				a2 = a2 << 20
				tb = tb | a2
				a1 = a1 & 0x3f
				a2 := a1
				a2 = a2 << 11 // dst at [48:43] -> hi[16:11]
				a1 := tb
				movi @tb, 5 | (PRED_PT << 10)
				a1 = a1 | tb
				if a4 == ATOM_ADD_U32 then
					// op=0, typ=4 (bit9=0, [61:59]=2 -> (0x11 | (2<<1)) = 0x15? Wait: 0x11<<26 has bits [63:58]; [61:59] is bits [29:27] of hi32!)
					// Wait: opc=0x11 sets [63:58]=0b010001; set_field(59..62, typ>>1) OVERWRITES [61:59]!
					// U32: typ=4 -> typ>>1 = 2 -> [63:58] = 0b01_010_1 = 0x15 -> 0x15 << 26
					movi @tb, 0x15 << 26
					a2 = a2 | tb
				elseif a4 == ATOM_ADD_F32 then
					// op=0, typ=0xd -> bit9=1, typ>>1 = 6 -> [63:58] = 0b01_110_1 = 0x1d
					a1 = a1 | (1 << 9)
					movi @tb, 0x1d << 26
					a2 = a2 | tb
				else
					// CAS: op=9[8:5], typ=4 (bit9=0, [61:59]=2 -> 0x15<<26), cas_hi=[54:49]=data+1
					movi @tb, 9 << 5
					a1 = a1 | tb
					a3 = a3 + 1
					a3 = a3 & 0x3f
					a3 = a3 << 17 // [54:49]
					a2 = a2 | a3
					movi @tb, 0x15 << 26
					a2 = a2 | tb
				end
			elseif ta == ISA_SM35 then
				// fu=2, dst[9:2], addr[17:10], PT[21:18], data[30:23], a64=[51]
				a1 = a1 & 0xff
				a1 = a1 << 2
				a2 = a2 & 0xff
				a2 = a2 << 10
				a1 = a1 | a2
				a3 = a3 & 0xff
				a3 = a3 << 23
				a1 = a1 | a3
				movi @tb, 2 | (PRED_PT << 18)
				a1 = a1 | tb
				if a4 == ATOM_ADD_U32 then
					// opc=0x680, typ=0(U32)[54:52], op=0(ADD)[58:55]
					movi @a2, (0x680 << 20) | (1 << 19)
				elseif a4 == ATOM_ADD_F32 then
					// opc=0x680, typ=3(F32)[54:52], op=0(ADD)[58:55]
					movi @a2, (0x680 << 20) | (1 << 19) | (3 << 20)
				else
					// CAS: opc=0x778, a64=[51], typ=0(U32)[52], layout=0(Packed)[54:53]
					movi @a2, (0x778 << 20) | (1 << 19)
				end
			else
				// SM50: dst[7:0], addr[15:8], PT[19:16], data[27:20], a64=[48]
				a1 = a1 & 0xff
				a2 = a2 & 0xff
				a2 = a2 << 8
				a1 = a1 | a2
				a3 = a3 & 0xff
				a3 = a3 << 20
				a1 = a1 | a3
				movi @tb, PRED_PT << 16
				a1 = a1 | tb
				if a4 == ATOM_ADD_U32 then
					// opc=0xed00, a64=[48], typ=0[51:49], op=0[55:52]
					movi @a2, 0xed01 << 16
				elseif a4 == ATOM_ADD_F32 then
					// opc=0xed00, a64=[48], typ=3[51:49] -> 0xed07
					movi @a2, 0xed07 << 16
				else
					// CAS: opc=0xee00, a64=[48], typ=0[49], layout=0[51:50], op=0xf[55:52] -> 0xee01 | 0x00f0 = 0xeef1
					movi @a2, 0xeef1 << 16
				end
			end
			a3 = SchedKind.VAR_RW
			invoke _emit_raw
		end
		ret
	end

// _em_buf_addr(ctx, bidx, byte_off_reg) -> i64
// Computes 64-bit GPU VA into even-aligned S0:S1 = c[0][bidx*8] + zext64(byte_off_reg) in 2 instructions!
_em_buf_addr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let rv @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, align 16
			let ctx @ abi.s0, cb_off @ abi.s1
			ctx := a0
			cb_off := a1
			cb_off = cb_off << 3 // bidx * 8
			// 1. IADD.CC S0, byte_off_reg, c[0][bidx*8]
			a1 = mem32[ctx + LowerCtx.scr]
			// a2 already == byte_off_reg
			a3 := cb_off
			a4 = IaddKind.CBCC
			invoke _em_iadd
			if rv ~= 0 then
				goto .ba_ret
			end
			// 2. IADD.X S1, RZ, c[0][bidx*8 + 4]
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a1 = a1 + 1
			a2 = mem32[ctx + LowerCtx.rz]
			a3 := cb_off
			a3 = a3 + 4
			a4 = IaddKind.CBX
			invoke _em_iadd
			.ba_ret:
		end
		ret
	end

// _em_gfx(ctx, dst, s0, s1_or_lane, kind: 0=IPA, 1=SHFL_BFLY_QUAD, 2=TEX2D_BINDLESS) -> i64
_em_gfx:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		frame save abi.lr, abi.s0, align 16
			let ctx @ abi.s0
			ctx := a0
			ta = mem32[ctx + LowerCtx.isa]
			if a4 == 0 then
				// IPA.PASS dst, a[attr_byte_addr] (s0 = vpc_slot -> attr_byte = (s0 + 32) * 4)
				a2 = a2 + 32
				a2 = a2 << 2
				a2 = a2 & 0x3ff
				if ta == ISA_SM30 then
					// unit=Float(0), opc=0x30, PT[13:10], dst[19:14], ind=RZ[25:20], inv_w=RZ[31:26], addr[41:32], off=RZ[54:49]
					a1 = a1 & 0x3f
					a1 = a1 << 14
					movi @tb, (PRED_PT << 10) | (RZ_SM30 << 20) | (RZ_SM30 << 26)
					a1 = a1 | tb
					a2 = a2 | (RZ_SM30 << 17)
					movi @tb, 0x30 << 26
					a2 = a2 | tb
				elseif ta == ISA_SM35 then
					// fu=2, opc=0x748, dst[9:2], ind=RZ[17:10], PT[21:18], inv_w=RZ[30:23], addr[41:31], off=RZ[49:42]
					a1 = a1 & 0xff
					a1 = a1 << 2
					tb := a2
					tb = tb << 31
					a1 = a1 | tb
					movi @tb, 2 | (RZ_SM35 << 10) | (PRED_PT << 18) | (RZ_SM35 << 23)
					a1 = a1 | tb
					a2 = a2 >> 1
					movi @tb, (0x748 << 20) | (RZ_SM35 << 10)
					a2 = a2 | tb
				else
					// SM50: opc=0xe000, dst[7:0], ind=RZ[15:8], PT[19:16], inv_w=RZ[27:20], addr[37:28], off=RZ[46:39], pdst=PT[49:47]
					a1 = a1 & 0xff
					tb := a2
					tb = tb << 28
					a1 = a1 | tb
					movi @tb, (RZ_SM35 << 8) | (PRED_PT << 16) | (RZ_SM35 << 20)
					a1 = a1 | tb
					a2 = a2 >> 4
					movi @tb, (0xe000 << 16) | (RZ_SM35 << 7) | (PRED_PT << 15)
					a2 = a2 | tb
				end
				a3 = SchedKind.VAR_W
				invoke _emit_raw
			elseif a4 == 1 then
				// SHFL.BFLY dst, s0, lane_imm(a3=1 or 2), 0x1c03 (quad width 4)
				if ta == ISA_SM30 then
					// unit=Mem(5), opc=0x22, lane_imm=[5]=1, c_imm=[6]=1, in_bounds=PT([9:8]=3, [58]=1 -> opc=0x23)
					// dst[19:14], src[25:20], lane[31:26], c=0x1c03[54:42], op=BFLY(3)[56:55]
					a1 = a1 & 0x3f
					a1 = a1 << 14
					a2 = a2 & 0x3f
					a2 = a2 << 20
					a1 = a1 | a2
					a3 = a3 & 0x1f
					a3 = a3 << 26
					a1 = a1 | a3
					movi @tb, 5 | (1 << 5) | (1 << 6) | (3 << 8) | (PRED_PT << 10)
					a1 = a1 | tb
					movi @a2, (0x23 << 26) | (3 << 23) | (0x1c03 << 10)
				elseif ta == ISA_SM35 then
					// fu=2, opc=0x788, dst[9:2], src[17:10], PT[21:18], lane[27:23], lane_imm=[31]=1
					// c_imm=[32]=1, op=BFLY(3)[34:33], c=0x1c03[49:37], in_bounds=PT[53:51]
					a1 = a1 & 0xff
					a1 = a1 << 2
					a2 = a2 & 0xff
					a2 = a2 << 10
					a1 = a1 | a2
					a3 = a3 & 0x1f
					a3 = a3 << 23
					a1 = a1 | a3
					movi @tb, 2 | (PRED_PT << 18) | 0x80000000
					a1 = a1 | tb
					movi @a2, (0x788 << 20) | 1 | (3 << 1) | (0x1c03 << 5) | (PRED_PT << 19)
				else
					// SM50: opc=0xef10, dst[7:0], src[15:8], PT[19:16], lane[24:20], lane_imm=[28]=1, c_imm=[29]=1, op=BFLY(3)[31:30]
					// c=0x1c03[46:34], in_bounds=PT[50:48]
					a1 = a1 & 0xff
					a2 = a2 & 0xff
					a2 = a2 << 8
					a1 = a1 | a2
					a3 = a3 & 0x1f
					a3 = a3 << 20
					a1 = a1 | a3
					movi @tb, (PRED_PT << 16) | (1 << 28) | (1 << 29) | 0xc0000000
					a1 = a1 | tb
					movi @a2, (0xef10 << 16) | (0x1c03 << 2) | (PRED_PT << 16)
				end
				a3 = SchedKind.VAR_W
				invoke _emit_raw
			else
				// Bindless 2D TEX (mask=0xf, dim=2=2D, lod=Zero(1))
				// SM30/SM35: src0=s0(4-aligned [handle,u,v,0]), src1=RZ; + TEXDEPBAR 0
				// SM50:      src0=s0([u,v]), src1=s1([handle])
				if ta == ISA_SM30 then
					// unit=Tex(6), opc=0x20, phase=2[8:7], PT[13:10], dst[19:14], src0[25:20], src1=RZ[31:26]
					// idx=0xff[39:32], mask=0xf[49:46], b=1[50], dim=2[53:51], lod=1[58:57]
					a1 = a1 & 0x3f
					a1 = a1 << 14
					a2 = a2 & 0x3f
					a2 = a2 << 20
					a1 = a1 | a2
					movi @tb, 6 | (2 << 7) | (PRED_PT << 10) | (RZ_SM30 << 26)
					a1 = a1 | tb
					movi @a2, (0x20 << 26) | 0xff | (0xf << 14) | (1 << 18) | (2 << 19) | (1 << 25)
				elseif ta == ISA_SM35 then
					// fu=2, opc=0x7d8, dst[9:2], src0[17:10], PT[21:18], src1=RZ[30:23]
					// phase=2[33:32], mask=0xf[37:34], dim=2[40:38], lod=1[46:44]
					a1 = a1 & 0xff
					a1 = a1 << 2
					a2 = a2 & 0xff
					a2 = a2 << 10
					a1 = a1 | a2
					movi @tb, 2 | (PRED_PT << 18) | (RZ_SM35 << 23)
					a1 = a1 | tb
					movi @a2, (0x7d8 << 20) | 2 | (0xf << 2) | (2 << 6) | (1 << 12)
				else
					// SM50: opc=0xdeb8, dst[7:0], src0[15:8], PT[19:16], src1[27:20], dim=2[30:28], mask=0xf[34:31], lod=1[38:37]
					a1 = a1 & 0xff
					a2 = a2 & 0xff
					a2 = a2 << 8
					a1 = a1 | a2
					a3 = a3 & 0xff
					a3 = a3 << 20
					a1 = a1 | a3
					movi @tb, (PRED_PT << 16) | (2 << 28) | 0x80000000 // mask bit0 at bit 31
					a1 = a1 | tb
					movi @a2, (0xdeb8 << 16) | 0x7 | (1 << 5) // mask bits[3:1] at [34:32], lod=1 at [38:37]
				end
				a0 := ctx
				a3 = SchedKind.VAR_RW
				invoke _emit_raw
				if rv ~= 0 then
					goto .gx_ret
				end
				// Kepler requires explicit TEXDEPBAR 0 before consuming TEX result!
				ta = mem32[ctx + LowerCtx.isa]
				if ta ~= ISA_SM50 then
					a0 := ctx
					a1 = 5
					invoke _em_simple
				end
			end
			.gx_ret:
		end
		ret
	end

// ============================================================================
// Main Lowering Engine: lower_with_prov(ir, out_buf, out_cap, out_art, sm, prov_sink) -> i64
// ============================================================================

lower_with_prov:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ctx: u8[96], cf: u8[256], out_art: u64, cur_op: u64, tmp_a: u64, tmp_b: u64), align 16
			let ir @ abi.s0, ctx @ abi.s1, idx @ abi.s2, nops @ abi.s3, op_ptr @ abi.s4
			ir := a0
			mem64[stack + frame.out_art] = a3
			addr_stack @ctx, frame.ctx

			// Validate pointers & SM target
			if ir == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end
			if a1 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end
			if a2 <u 128 then
				rv = gt.GPU_ERR_OVERFLOW
				goto .done
			end

			// Validate SM: 30 (SM30), 32..37 (SM35), 50..62 (SM50)
			if a4 == 30 then
				ta = ISA_SM30
				tb = 7
			elseif a4 >=u 32 then
				if a4 <=u 37 then
					ta = ISA_SM35
					tb = 7
				elseif a4 >=u 50 then
					if a4 <=u 62 then
						ta = ISA_SM50
						tb = 3
					else
						rv = gt.GPU_ERR_INVALID
						goto .done
					end
				else
					rv = gt.GPU_ERR_INVALID
					goto .done
				end
			else
				rv = gt.GPU_ERR_INVALID
				goto .done
			end

			// Zero LowerCtx
			mem64[ctx + LowerCtx.out_buf] = a1
			mem64[ctx + LowerCtx.out_cap] = a2
			rv = 0
			mem64[ctx + LowerCtx.pos] = rv
			mem64[ctx + LowerCtx.bundle_hdr] = rv
			mem64[ctx + LowerCtx.prov_sink] = a5
			addr_stack @rv, frame.cf
			mem64[ctx + LowerCtx.cf_base] = rv
			mem32[ctx + LowerCtx.slot] = tb // slot == bundle_n forces SCHI on 1st insn
			mem32[ctx + LowerCtx.bundle_n] = tb
			mem32[ctx + LowerCtx.isa] = ta
			mem32[ctx + LowerCtx.sm] = a4
			if ta == ISA_SM30 then
				rv = RZ_SM30
			else
				rv = RZ_SM35
			end
			mem32[ctx + LowerCtx.rz] = rv
			rv = 0
			mem32[ctx + LowerCtx.pending_wt] = rv
			mem32[ctx + LowerCtx.cur_ir_idx] = rv
			mem32[ctx + LowerCtx.cf_sp] = rv
			mem32[ctx + LowerCtx.max_cf] = rv
			mem32[ctx + LowerCtx.flags] = rv
			mem32[ctx + LowerCtx.err] = rv

			// ---- Pass 1: Scan max vreg & compute 4-aligned scratch base S0..S3 ----
			nops = mem32[ir + shir.ShaderIr.count]
			op_ptr = mem64[ir + shir.ShaderIr.ops]
			if op_ptr == 0 then
				if nops ~= 0 then
					rv = gt.GPU_ERR_INVALID
					goto .done
				end
			end
			ta = 0
			mem64[stack + frame.tmp_a] = ta // max_vreg
			idx = 0
			while idx <u nops do
				ta := idx
				ta = ta << 3 // ShaderIrOp.SIZE == 8
				ta = ta + op_ptr
				tb = mem8[ta + shir.ShaderIrOp.op]
				// Only scan real vreg operands (skip control/meta/buf/unif/sys indices)
				if tb == shir.SH_OP_LOAD_U32 then
					// dst=vreg, src0=buf_idx, src1=byte_off_vreg
					tb = mem8[ta + shir.ShaderIrOp.dst]
					rv = mem64[stack + frame.tmp_a]
					if tb >u rv then
						mem64[stack + frame.tmp_a] = tb
					end
					tb = mem8[ta + shir.ShaderIrOp.src1]
					rv = mem64[stack + frame.tmp_a]
					if tb >u rv then
						mem64[stack + frame.tmp_a] = tb
					end
				elseif tb == shir.SH_OP_STORE_U32 then
					// dst=buf_idx, src0=byte_off_vreg, src1=val_vreg
					tb = mem8[ta + shir.ShaderIrOp.src0]
					rv = mem64[stack + frame.tmp_a]
					if tb >u rv then
						mem64[stack + frame.tmp_a] = tb
					end
					tb = mem8[ta + shir.ShaderIrOp.src1]
					rv = mem64[stack + frame.tmp_a]
					if tb >u rv then
						mem64[stack + frame.tmp_a] = tb
					end
				elseif tb == shir.SH_OP_MOV_UNIFORM then
					tb = mem8[ta + shir.ShaderIrOp.dst]
					rv = mem64[stack + frame.tmp_a]
					if tb >u rv then
						mem64[stack + frame.tmp_a] = tb
					end
				elseif tb == shir.SH_OP_MOV_SYS then
					tb = mem8[ta + shir.ShaderIrOp.dst]
					rv = mem64[stack + frame.tmp_a]
					if tb >u rv then
						mem64[stack + frame.tmp_a] = tb
					end
				elseif tb == shir.SH_OP_BARY_F then
					tb = mem8[ta + shir.ShaderIrOp.dst]
					rv = mem64[stack + frame.tmp_a]
					if tb >u rv then
						mem64[stack + frame.tmp_a] = tb
					end
				elseif tb == shir.SH_OP_SAMPLE_TEX2D then
					tb = mem8[ta + shir.ShaderIrOp.dst]
					tb = tb + 3
					rv = mem64[stack + frame.tmp_a]
					if tb >u rv then
						mem64[stack + frame.tmp_a] = tb
					end
					tb = mem8[ta + shir.ShaderIrOp.src0]
					rv = mem64[stack + frame.tmp_a]
					if tb >u rv then
						mem64[stack + frame.tmp_a] = tb
					end
					tb = mem8[ta + shir.ShaderIrOp.src1]
					rv = mem64[stack + frame.tmp_a]
					if tb >u rv then
						mem64[stack + frame.tmp_a] = tb
					end
				elseif tb == shir.SH_OP_PACK_UNORM4X8_F32 then
					tb = mem8[ta + shir.ShaderIrOp.dst]
					rv = mem64[stack + frame.tmp_a]
					if tb >u rv then
						mem64[stack + frame.tmp_a] = tb
					end
					tb = mem8[ta + shir.ShaderIrOp.src0]
					tb = tb + 3
					rv = mem64[stack + frame.tmp_a]
					if tb >u rv then
						mem64[stack + frame.tmp_a] = tb
					end
				elseif tb == shir.SH_OP_FS_OUT then
					// declarative MRT metadata; dst is MRT slot 0..7
				elseif tb == shir.SH_OP_SHARED_BYTES then
					// metadata
				elseif tb == shir.SH_OP_BARRIER then
					// no regs
				elseif tb == shir.SH_OP_END then
					// no regs
				elseif tb == shir.SH_OP_ELSE then
				elseif tb == shir.SH_OP_ENDIF then
				elseif tb == shir.SH_OP_WHILE_BEGIN then
				elseif tb == shir.SH_OP_WHILE_END then
				elseif tb == shir.SH_OP_VS_EXPORT_PRIM_ID then
				else
					// Standard ops: dst (unless IF/WHILE_COND/STORE_SHARED), src0, src1
					if tb ~= shir.SH_OP_IF then
						if tb ~= shir.SH_OP_WHILE_COND then
							if tb ~= shir.SH_OP_STORE_SHARED_U32 then
								rv = mem8[ta + shir.ShaderIrOp.dst]
								tb = mem64[stack + frame.tmp_a]
								if rv >u tb then
									mem64[stack + frame.tmp_a] = rv
								end
							end
						end
					end
					tb = mem8[ta + shir.ShaderIrOp.op]
					if tb ~= shir.SH_OP_MOV_IMM then
						rv = mem8[ta + shir.ShaderIrOp.src0]
						tb = mem64[stack + frame.tmp_a]
						if rv >u tb then
							mem64[stack + frame.tmp_a] = rv
						end
						rv = mem8[ta + shir.ShaderIrOp.src1]
						tb = mem64[stack + frame.tmp_a]
						if rv >u tb then
							mem64[stack + frame.tmp_a] = rv
						end
					end
					tb = mem8[ta + shir.ShaderIrOp.op]
					if tb == shir.SH_OP_FMA then
						rv = mem32[ta + shir.ShaderIrOp.imm32]
						rv = rv & 0xff
						tb = mem64[stack + frame.tmp_a]
						if rv >u tb then
							mem64[stack + frame.tmp_a] = rv
						end
					elseif tb == shir.SH_OP_SELECT then
						rv = mem32[ta + shir.ShaderIrOp.imm32]
						rv = rv & 0xff
						tb = mem64[stack + frame.tmp_a]
						if rv >u tb then
							mem64[stack + frame.tmp_a] = rv
						end
					elseif tb == shir.SH_OP_ATOMIC_CAS_U32 then
						rv = mem32[ta + shir.ShaderIrOp.imm32]
						rv = rv & 0xff
						tb = mem64[stack + frame.tmp_a]
						if rv >u tb then
							mem64[stack + frame.tmp_a] = rv
						end
					end
				end
				idx = idx + 1
			end

			// scr = (max_vreg + 4) & ~3 (4-aligned for Kepler TEX & even-aligned for LD.E/CAS!)
			ta = mem64[stack + frame.tmp_a]
			if ta >=u MAX_VREGS then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end
			ta = ta + 4
			ta = ta & 0xfc
			mem32[ctx + LowerCtx.scr] = ta
			// full_regs = scr + 4; enforce SM30 <= 63, SM35/SM50 <= 255 (never wrap into RZ!)
			tb := ta
			tb = tb + 4
			rv = mem32[ctx + LowerCtx.rz]
			if tb >u rv then
				rv = gt.GPU_ERR_OVERFLOW
				goto .done
			end
			mem64[stack + frame.tmp_b] = tb // save full_regs

			// ---- Pass 2: Main 83-op Lowering Loop ----
			idx = 0
			.op_loop:
			if idx >=u nops then
				goto .epilogue
			end
			mem32[ctx + LowerCtx.cur_ir_idx] = idx
			ta := idx
			ta = ta << 3
			ta = ta + op_ptr
			mem64[stack + frame.cur_op] = ta
			tb = mem8[ta + shir.ShaderIrOp.op]

			match tb
				when shir.SH_OP_END goto .op_end
				when shir.SH_OP_MOV_IMM goto .op_mov_imm
				when shir.SH_OP_MOV_UNIFORM goto .op_mov_unif
				when shir.SH_OP_MOV_SYS goto .op_mov_sys
				when shir.SH_OP_ADD_U32 goto .op_add_u32
				when shir.SH_OP_SUB_U32 goto .op_sub_u32
				when shir.SH_OP_MUL_U32 goto .op_mul_u32
				when shir.SH_OP_AND_U32 goto .op_and_u32
				when shir.SH_OP_OR_U32 goto .op_or_u32
				when shir.SH_OP_XOR_U32 goto .op_xor_u32
				when shir.SH_OP_SHL_U32_IMM goto .op_shl_imm
				when shir.SH_OP_SHR_U32_IMM goto .op_shru_imm
				when shir.SH_OP_ADD_U32_IMM goto .op_add_u32_imm
				when shir.SH_OP_AND_U32_IMM goto .op_and_imm
				when shir.SH_OP_OR_U32_IMM goto .op_or_imm
				when shir.SH_OP_STORE_U32 goto .op_store_u32
				when shir.SH_OP_LOAD_U32 goto .op_load_u32
				when shir.SH_OP_MOV_REG goto .op_mov_reg
				when shir.SH_OP_FADD goto .op_fadd
				when shir.SH_OP_FSUB goto .op_fsub
				when shir.SH_OP_FMUL goto .op_fmul
				when shir.SH_OP_FMIN goto .op_fmin
				when shir.SH_OP_FMAX goto .op_fmax
				when shir.SH_OP_FMA goto .op_fma
				when shir.SH_OP_FNEG goto .op_fneg
				when shir.SH_OP_FABS goto .op_fabs
				when shir.SH_OP_FRCP goto .op_frcp
				when shir.SH_OP_FRSQ goto .op_frsqrt
				when shir.SH_OP_FSQRT goto .op_fsqrt
				when shir.SH_OP_FFLOOR goto .op_ffloor
				when shir.SH_OP_U32_TO_F32 goto .op_u32_to_f32
				when shir.SH_OP_F32_TO_U32 goto .op_f32_to_u32
				when shir.SH_OP_S32_TO_F32 goto .op_s32_to_f32
				when shir.SH_OP_F32_TO_S32 goto .op_f32_to_s32
				when shir.SH_OP_IF goto .op_if
				when shir.SH_OP_ELSE goto .op_else
				when shir.SH_OP_ENDIF goto .op_endif
				when shir.SH_OP_WHILE_BEGIN goto .op_while_begin
				when shir.SH_OP_WHILE_COND goto .op_while_cond
				when shir.SH_OP_WHILE_END goto .op_while_end
				when shir.SH_OP_LOAD_SHARED_U32 goto .op_load_shared
				when shir.SH_OP_STORE_SHARED_U32 goto .op_store_shared
				when shir.SH_OP_BARRIER goto .op_barrier
				when shir.SH_OP_ATOMIC_ADD_U32 goto .op_atom_add_u32
				when shir.SH_OP_SHARED_BYTES goto .op_shared_bytes
				when shir.SH_OP_BARY_F goto .op_bary_f
				when shir.SH_OP_SAMPLE_TEX2D goto .op_sample_tex2d
				when shir.SH_OP_FSIN goto .op_fsin
				when shir.SH_OP_FCOS goto .op_fcos
				when shir.SH_OP_FEXP2 goto .op_fexp2
				when shir.SH_OP_FLOG2 goto .op_flog2
				when shir.SH_OP_FFRACT goto .op_ffract
				when shir.SH_OP_SELECT goto .op_select
				when shir.SH_OP_F16_LO_TO_F32 goto .op_f16_lo
				when shir.SH_OP_F16_HI_TO_F32 goto .op_f16_hi
				when shir.SH_OP_PACK_F16 goto .op_pack_f16
				when shir.SH_OP_DDX goto .op_ddx
				when shir.SH_OP_DDY goto .op_ddy
				when shir.SH_OP_CMP goto .op_cmp
				when shir.SH_OP_FADD_IMM goto .op_fadd_imm
				when shir.SH_OP_FSUB_IMM goto .op_fsub_imm
				when shir.SH_OP_FMUL_IMM goto .op_fmul_imm
				when shir.SH_OP_FMIN_IMM goto .op_fmin_imm
				when shir.SH_OP_FMAX_IMM goto .op_fmax_imm
				when shir.SH_OP_FRSUB_IMM goto .op_frsub_imm
				when shir.SH_OP_FMAMK goto .op_fmamk
				when shir.SH_OP_FMAAK goto .op_fmaak
				when shir.SH_OP_FNMA goto .op_fnma
				when shir.SH_OP_FSIN_TURN goto .op_fsin_turn
				when shir.SH_OP_FCOS_TURN goto .op_fcos_turn
				when shir.SH_OP_FS_OUT goto .op_fs_out
				when shir.SH_OP_ATOMIC_ADD_F32 goto .op_atom_add_f32
				when shir.SH_OP_ATOMIC_CAS_U32 goto .op_atom_cas_u32
				when shir.SH_OP_VS_EXPORT_PRIM_ID goto .op_nop_meta
				when shir.SH_OP_BFE_U32 goto .op_bfe_u32
				when shir.SH_OP_UNPACK_UNORM4X8_F32 goto .op_unpack_unorm4x8
				when shir.SH_OP_PACK_UNORM4X8_F32 goto .op_pack_unorm4x8
				when shir.SH_OP_FSAT goto .op_fsat
				when shir.SH_OP_SHR_S32_IMM goto .op_shrs_imm
				when shir.SH_OP_MIN_U32 goto .op_min_u32
				when shir.SH_OP_MAX_U32 goto .op_max_u32
				when shir.SH_OP_MIN_S32 goto .op_min_s32
				when shir.SH_OP_MAX_S32 goto .op_max_s32
				else
					rv = gt.GPU_ERR_UNSUPPORTED
					goto .done
			end

			// ---- Moves & System IDs ----
			.op_mov_imm:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem32[ta + shir.ShaderIrOp.imm32]
			invoke _em_mov_imm
			goto .check_err

			.op_mov_reg:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			invoke _em_mov_reg
			goto .check_err

			.op_mov_unif:
			tb = mem8[ta + shir.ShaderIrOp.src0]
			if tb >=u MAX_UNIFS then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 := tb
			a2 = a2 << 2
			a2 = a2 + nvr.CB0_UNIF_BASE
			invoke _em_mov_cb0
			goto .check_err

			.op_mov_sys:
			tb = mem8[ta + shir.ShaderIrOp.src0]
			if tb <=u shir.SH_SYS_LOCAL_ID_Z then
				a0 := ctx
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a2 := tb
				a2 = a2 + SR_TID_X
				invoke _em_s2r
				goto .check_err
			elseif tb <=u shir.SH_SYS_WG_ID_Z then
				a0 := ctx
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a2 := tb
				a2 = a2 - 3
				a2 = a2 + SR_CTAID_X
				invoke _em_s2r
				goto .check_err
			elseif tb <=u shir.SH_SYS_GLOBAL_ID_Z then
				// GLOBAL_ID = CTAID * local_dim + TID
				// Save local_dim in tmp_a, axis in a3
				if tb == shir.SH_SYS_GLOBAL_ID_X then
					a3 = mem32[ir + shir.ShaderIr.local_x]
					a2 = SR_CTAID_X
				elseif tb == shir.SH_SYS_GLOBAL_ID_Y then
					a3 = mem32[ir + shir.ShaderIr.local_y]
					a2 = SR_CTAID_Y
				else
					a3 = mem32[ir + shir.ShaderIr.local_z]
					a2 = SR_CTAID_Z
				end
				if a3 == 0 then
					a3 = 1
				end
				mem64[stack + frame.tmp_a] = a3
				// S0 = CTAID, S1 = local_dim, S0 = S0 * S1, S1 = TID, dst = S0 + S1
				a0 := ctx
				a1 = mem32[ctx + LowerCtx.scr]
				invoke _em_s2r
				if rv ~= 0 then
					goto .done
				end
				a0 := ctx
				a1 = mem32[ctx + LowerCtx.scr]
				a1 = a1 + 1
				a2 = mem64[stack + frame.tmp_a]
				invoke _em_mov_imm
				if rv ~= 0 then
					goto .done
				end
				a0 := ctx
				a1 = mem32[ctx + LowerCtx.scr]
				a2 := a1
				a3 := a1
				a3 = a3 + 1
				invoke _em_imul
				if rv ~= 0 then
					goto .done
				end
				ta = mem64[stack + frame.cur_op]
				tb = mem8[ta + shir.ShaderIrOp.src0]
				a2 := tb
				a2 = a2 - 6
				a2 = a2 + SR_TID_X
				a0 := ctx
				a1 = mem32[ctx + LowerCtx.scr]
				a1 = a1 + 1
				invoke _em_s2r
				if rv ~= 0 then
					goto .done
				end
				ta = mem64[stack + frame.cur_op]
				a0 := ctx
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a2 = mem32[ctx + LowerCtx.scr]
				a3 := a2
				a3 = a3 + 1
				a4 = IaddKind.RR
				invoke _em_iadd
				goto .check_err
			else
				// Vertex/instance/prim/graphics sys IDs -> 0 placeholder in compute
				a0 := ctx
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a2 = 0
				invoke _em_mov_imm
				goto .check_err
			end

			// ---- Integer ALU ----
			.op_add_u32:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem8[ta + shir.ShaderIrOp.src1]
			a4 = IaddKind.RR
			invoke _em_iadd
			goto .check_err

			.op_add_u32_imm:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem32[ta + shir.ShaderIrOp.imm32]
			a4 = IaddKind.IMM
			invoke _em_iadd
			goto .check_err

			.op_sub_u32:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem8[ta + shir.ShaderIrOp.src1]
			a4 = IaddKind.SUB
			invoke _em_iadd
			goto .check_err

			.op_mul_u32:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem8[ta + shir.ShaderIrOp.src1]
			invoke _em_imul
			goto .check_err

			.op_shl_imm:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem32[ta + shir.ShaderIrOp.imm32]
			a3 = a3 & 31
			a4 = ShiftKind.SHL_IMM
			invoke _em_shift
			goto .check_err

			.op_shru_imm:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem32[ta + shir.ShaderIrOp.imm32]
			a3 = a3 & 31
			a4 = ShiftKind.SHRU_IMM
			invoke _em_shift
			goto .check_err

			.op_shrs_imm:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem32[ta + shir.ShaderIrOp.imm32]
			a3 = a3 & 31
			a4 = ShiftKind.SHRS_IMM
			invoke _em_shift
			goto .check_err

			.op_and_u32:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem8[ta + shir.ShaderIrOp.src1]
			a4 = LOP_AND
			a5 = 0
			invoke _em_lop
			goto .check_err

			.op_or_u32:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem8[ta + shir.ShaderIrOp.src1]
			a4 = LOP_OR
			a5 = 0
			invoke _em_lop
			goto .check_err

			.op_xor_u32:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem8[ta + shir.ShaderIrOp.src1]
			a4 = LOP_XOR
			a5 = 0
			invoke _em_lop
			goto .check_err

			.op_and_imm:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem32[ta + shir.ShaderIrOp.imm32]
			a4 = LOP_AND
			a5 = 1
			invoke _em_lop
			goto .check_err

			.op_or_imm:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem32[ta + shir.ShaderIrOp.imm32]
			a4 = LOP_OR
			a5 = 1
			invoke _em_lop
			goto .check_err

			.op_min_u32:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem8[ta + shir.ShaderIrOp.src1]
			a4 = 0
			a5 = 0
			invoke _em_imnmx
			goto .check_err

			.op_max_u32:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem8[ta + shir.ShaderIrOp.src1]
			a4 = 1
			a5 = 0
			invoke _em_imnmx
			goto .check_err

			.op_min_s32:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem8[ta + shir.ShaderIrOp.src1]
			a4 = 0
			a5 = 1
			invoke _em_imnmx
			goto .check_err

			.op_max_s32:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem8[ta + shir.ShaderIrOp.src1]
			a4 = 1
			a5 = 1
			invoke _em_imnmx
			goto .check_err

			// ---- Global & Shared Memory, Barriers, Atomics ----
			.op_load_u32:
			tb = mem8[ta + shir.ShaderIrOp.src0]
			if tb >=u MAX_BUFS then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end
			a0 := ctx
			a1 := tb
			a2 = mem8[ta + shir.ShaderIrOp.src1]
			invoke _em_buf_addr
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem32[ctx + LowerCtx.scr]
			a3 = MemKind.LDG
			invoke _em_mem
			goto .check_err

			.op_store_u32:
			tb = mem8[ta + shir.ShaderIrOp.dst]
			if tb >=u MAX_BUFS then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end
			a0 := ctx
			a1 := tb
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			invoke _em_buf_addr
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.src1]
			a2 = mem32[ctx + LowerCtx.scr]
			a3 = MemKind.STG
			invoke _em_mem
			goto .check_err

			.op_shared_bytes:
			tb = mem32[ta + shir.ShaderIrOp.imm32]
			tb = tb >> 4
			tb = tb & 0xffff
			tb = tb << 8
			ta = mem32[ctx + LowerCtx.flags]
			ta = ta & 0xff
			ta = ta | tb
			mem32[ctx + LowerCtx.flags] = ta
			goto .next_op

			.op_load_shared:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = MemKind.LDS
			invoke _em_mem
			goto .check_err

			.op_store_shared:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.src1]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = MemKind.STS
			invoke _em_mem
			goto .check_err

			.op_barrier:
			tb = mem32[ctx + LowerCtx.flags]
			tb = tb | 1
			mem32[ctx + LowerCtx.flags] = tb
			a0 := ctx
			a1 = 4
			invoke _em_simple
			goto .check_err

			.op_atom_add_u32:
			tb = mem32[ta + shir.ShaderIrOp.imm32]
			if tb >=u MAX_BUFS then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end
			a0 := ctx
			a1 := tb
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			invoke _em_buf_addr
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem32[ctx + LowerCtx.scr]
			a3 = mem8[ta + shir.ShaderIrOp.src1]
			a4 = ATOM_ADD_U32
			invoke _em_atom
			goto .check_err

			.op_atom_add_f32:
			tb = mem32[ta + shir.ShaderIrOp.imm32]
			if tb >=u MAX_BUFS then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end
			a0 := ctx
			a1 := tb
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			invoke _em_buf_addr
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem32[ctx + LowerCtx.scr]
			a3 = mem8[ta + shir.ShaderIrOp.src1]
			a4 = ATOM_ADD_F32
			invoke _em_atom
			goto .check_err

			.op_atom_cas_u32:
			// imm32 = (buf << 8) | desired_vreg; pack [expected(src1), desired] into even pair S2:S3!
			tb = mem32[ta + shir.ShaderIrOp.imm32]
			tb = tb >> 8
			tb = tb & 0xff
			if tb >=u MAX_BUFS then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end
			a0 := ctx
			a1 := tb
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			invoke _em_buf_addr
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a1 = a1 + 2
			a2 = mem8[ta + shir.ShaderIrOp.src1]
			invoke _em_mov_reg
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a1 = a1 + 3
			a2 = mem32[ta + shir.ShaderIrOp.imm32]
			a2 = a2 & 0xff
			invoke _em_mov_reg
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem32[ctx + LowerCtx.scr]
			a3 := a2
			a3 = a3 + 2 // even-aligned S2:S3
			a4 = ATOM_CAS_U32
			invoke _em_atom
			goto .check_err

			// ---- Floating-Point ALU, SFU & Conversions ----
			.op_fadd:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem8[ta + shir.ShaderIrOp.src1]
			a4 = FaddKind.ADD
			invoke _em_fadd
			goto .check_err

			.op_fsub:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem8[ta + shir.ShaderIrOp.src1]
			a4 = FaddKind.SUB
			invoke _em_fadd
			goto .check_err

			.op_fabs:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem32[ctx + LowerCtx.rz]
			a4 = FaddKind.ABS
			invoke _em_fadd
			goto .check_err

			.op_fneg:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem32[ctx + LowerCtx.rz]
			a4 = FaddKind.NEG
			invoke _em_fadd
			goto .check_err

			.op_fsat:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem32[ctx + LowerCtx.rz]
			a4 = FaddKind.SAT
			invoke _em_fadd
			goto .check_err

			.op_fmul:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem8[ta + shir.ShaderIrOp.src1]
			invoke _em_fmul
			goto .check_err

			.op_fma:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem8[ta + shir.ShaderIrOp.src1]
			a4 = mem32[ta + shir.ShaderIrOp.imm32]
			a4 = a4 & 0xff
			a5 = 0
			invoke _em_ffma
			goto .check_err

			.op_fnma:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem8[ta + shir.ShaderIrOp.src1]
			a4 = mem32[ta + shir.ShaderIrOp.imm32]
			a4 = a4 & 0xff
			a5 = 1
			invoke _em_ffma
			goto .check_err

			.op_fmin:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem8[ta + shir.ShaderIrOp.src1]
			a4 = 0
			invoke _em_fmnmx
			goto .check_err

			.op_fmax:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem8[ta + shir.ShaderIrOp.src1]
			a4 = 1
			invoke _em_fmnmx
			goto .check_err

			.op_fmul_imm:
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a2 = mem32[ta + shir.ShaderIrOp.imm32]
			invoke _em_mov_imm
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem32[ctx + LowerCtx.scr]
			invoke _em_fmul
			goto .check_err

			.op_fadd_imm:
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a2 = mem32[ta + shir.ShaderIrOp.imm32]
			invoke _em_mov_imm
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem32[ctx + LowerCtx.scr]
			a4 = FaddKind.ADD
			invoke _em_fadd
			goto .check_err

			.op_fsub_imm:
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a2 = mem32[ta + shir.ShaderIrOp.imm32]
			invoke _em_mov_imm
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem32[ctx + LowerCtx.scr]
			a4 = FaddKind.SUB
			invoke _em_fadd
			goto .check_err

			.op_frsub_imm:
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a2 = mem32[ta + shir.ShaderIrOp.imm32]
			invoke _em_mov_imm
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem32[ctx + LowerCtx.scr]
			a3 = mem8[ta + shir.ShaderIrOp.src0]
			a4 = FaddKind.SUB
			invoke _em_fadd
			goto .check_err

			.op_fmin_imm:
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a2 = mem32[ta + shir.ShaderIrOp.imm32]
			invoke _em_mov_imm
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem32[ctx + LowerCtx.scr]
			a4 = 0
			invoke _em_fmnmx
			goto .check_err

			.op_fmax_imm:
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a2 = mem32[ta + shir.ShaderIrOp.imm32]
			invoke _em_mov_imm
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem32[ctx + LowerCtx.scr]
			a4 = 1
			invoke _em_fmnmx
			goto .check_err

			.op_fmamk:
			// dst = src0 * imm32 + src1
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a2 = mem32[ta + shir.ShaderIrOp.imm32]
			invoke _em_mov_imm
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem32[ctx + LowerCtx.scr]
			a4 = mem8[ta + shir.ShaderIrOp.src1]
			a5 = 0
			invoke _em_ffma
			goto .check_err

			.op_fmaak:
			// dst = src0 * src1 + imm32
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a2 = mem32[ta + shir.ShaderIrOp.imm32]
			invoke _em_mov_imm
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem8[ta + shir.ShaderIrOp.src1]
			a4 = mem32[ctx + LowerCtx.scr]
			a5 = 0
			invoke _em_ffma
			goto .check_err

			.op_frcp:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = MufuKind.RCP
			invoke _em_mufu
			goto .check_err

			.op_frsqrt:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = MufuKind.RSQ
			invoke _em_mufu
			goto .check_err

			.op_fsqrt:
			// Native MUFU.SQRT on SM52..SM62; IEEE-754 exact 0.0/-0.0/+inf guarded x * RSQ(x) on SM30/SM35/SM50!
			tb = mem32[ctx + LowerCtx.sm]
			if tb >=u 52 then
				a0 := ctx
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a2 = mem8[ta + shir.ShaderIrOp.src0]
				a3 = MufuKind.SQRT
				invoke _em_mufu
				goto .check_err
			end
			// Guarded sqrt(x): S0 = x (safe if dst == src0), S1 = RSQ(S0), S1 = S0 * S1,
			//   P0 = (S0 == 0.0), S2 = +inf, P1 = (S0 == +inf), S1 = P0 ? S0 : S1, dst = P1 ? S0 : S1
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			invoke _em_mov_reg
			if rv ~= 0 then
				goto .done
			end
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a2 := a1
			a1 = a1 + 1
			a3 = MufuKind.RSQ
			invoke _em_mufu
			if rv ~= 0 then
				goto .done
			end
			a0 := ctx
			a2 = mem32[ctx + LowerCtx.scr]
			a1 := a2
			a1 = a1 + 1
			a3 := a1
			invoke _em_fmul
			if rv ~= 0 then
				goto .done
			end
			// P0 = (S0 == 0.0)
			a0 := ctx
			a1 = PRED_P0
			a2 = mem32[ctx + LowerCtx.scr]
			a3 = mem32[ctx + LowerCtx.rz]
			a4 = shir.SH_CMP_EQ
			a5 = shir.SH_CMPTYPE_F32
			invoke _em_cmp_pred
			if rv ~= 0 then
				goto .done
			end
			// S1 = P0 ? S0 : S1
			a0 := ctx
			a2 = mem32[ctx + LowerCtx.scr]
			a1 := a2
			a1 = a1 + 1
			a3 := a1
			a4 = PRED_P0
			a5 = 0
			invoke _em_sel
			if rv ~= 0 then
				goto .done
			end
			// S2 = +inf; P0 = (S0 == +inf); dst = P0 ? S0 : S1
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a1 = a1 + 2
			movi @a2, F32_POS_INF
			invoke _em_mov_imm
			if rv ~= 0 then
				goto .done
			end
			a0 := ctx
			a1 = PRED_P0
			a2 = mem32[ctx + LowerCtx.scr]
			a3 := a2
			a3 = a3 + 2
			a4 = shir.SH_CMP_EQ
			a5 = shir.SH_CMPTYPE_F32
			invoke _em_cmp_pred
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem32[ctx + LowerCtx.scr]
			a3 := a2
			a3 = a3 + 1
			a4 = PRED_P0
			a5 = 0
			invoke _em_sel
			goto .check_err

			.op_fsin:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = MufuKind.SIN
			invoke _em_mufu
			goto .check_err

			.op_fcos:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = MufuKind.COS
			invoke _em_mufu
			goto .check_err

			.op_fsin_turn:
			// Pre-Volta RRO/MUFU take radians -> multiply turns by 2*pi first!
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a1 = a1 + 1
			movi @a2, F32_TWO_PI
			invoke _em_mov_imm
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a1 = a1 + 1
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 := a1
			invoke _em_fmul
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem32[ctx + LowerCtx.scr]
			a2 = a2 + 1
			a3 = MufuKind.SIN
			invoke _em_mufu
			goto .check_err

			.op_fcos_turn:
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a1 = a1 + 1
			movi @a2, F32_TWO_PI
			invoke _em_mov_imm
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a1 = a1 + 1
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 := a1
			invoke _em_fmul
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem32[ctx + LowerCtx.scr]
			a2 = a2 + 1
			a3 = MufuKind.COS
			invoke _em_mufu
			goto .check_err

			.op_fexp2:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = MufuKind.EX2
			invoke _em_mufu
			goto .check_err

			.op_flog2:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = MufuKind.LG2
			invoke _em_mufu
			goto .check_err

			.op_ffloor:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = CvtKind.FLOOR
			invoke _em_cvt
			goto .check_err

			.op_ffract:
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = CvtKind.FLOOR
			invoke _em_cvt
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem32[ctx + LowerCtx.scr]
			a4 = FaddKind.SUB
			invoke _em_fadd
			goto .check_err

			.op_u32_to_f32:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = CvtKind.I2F_U32
			invoke _em_cvt
			goto .check_err

			.op_s32_to_f32:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = CvtKind.I2F_S32
			invoke _em_cvt
			goto .check_err

			.op_f32_to_u32:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = CvtKind.F2I_U32
			invoke _em_cvt
			goto .check_err

			.op_f32_to_s32:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = CvtKind.F2I_S32
			invoke _em_cvt
			goto .check_err

			.op_f16_lo:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = CvtKind.F16_LO
			invoke _em_cvt
			goto .check_err

			.op_f16_hi:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = CvtKind.F16_HI
			invoke _em_cvt
			goto .check_err

			.op_pack_f16:
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = CvtKind.F32_F16
			invoke _em_cvt
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a1 = a1 + 1
			a2 = mem8[ta + shir.ShaderIrOp.src1]
			a3 = CvtKind.F32_F16
			invoke _em_cvt
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem32[ctx + LowerCtx.scr]
			a3 := a2
			a3 = a3 + 1
			movi @a4, 0x5410
			invoke _em_prmt
			goto .check_err

			// ---- Compare & Select ----
			.op_cmp:
			tb = mem32[ta + shir.ShaderIrOp.imm32]
			a4 := tb
			a4 = a4 & 0xff
			a5 := tb
			a5 = a5 >> 8
			a5 = a5 & 0xff
			a0 := ctx
			a1 = PRED_P0
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem8[ta + shir.ShaderIrOp.src1]
			invoke _em_cmp_pred
			if rv ~= 0 then
				goto .done
			end
			// SEL dst, RZ, 1, !P0 -> dst = P0 ? 1 : 0 (Wait: SEL dst, s0, imm: pred ? s0 : imm -> !P0 ? 0 : 1 = P0 ? 1 : 0!)
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem32[ctx + LowerCtx.rz]
			a3 = 1
			a4 = PRED_P0 | 8 // !P0
			a5 = 1
			invoke _em_sel
			goto .check_err

			.op_select:
			// dst = (src0 != 0) ? src1 : v[imm32]
			a0 := ctx
			a1 = PRED_P0
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem32[ctx + LowerCtx.rz]
			a4 = shir.SH_CMP_NE
			a5 = shir.SH_CMPTYPE_U32
			invoke _em_cmp_pred
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src1]
			a3 = mem32[ta + shir.ShaderIrOp.imm32]
			a3 = a3 & 0xff
			a4 = PRED_P0
			a5 = 0
			invoke _em_sel
			goto .check_err

			// ---- Structured Control Flow (CRS-Safe SSY/SYNC & PBK/BRK) ----
			.op_if:
			tb = mem32[ctx + LowerCtx.cf_sp]
			if tb >=u CF_MAX then
				rv = gt.GPU_ERR_UNSUPPORTED
				goto .done
			end
			// 1. SSY @after_sync
			a0 := ctx
			a1 = REL_SSY
			a2 = PRED_PT
			invoke _em_rel_ctl
			if rv <s 0 then
				goto .done
			end
			mem64[stack + frame.tmp_a] = rv // ssy_off
			// 2. CMP P0, src0, src1
			ta = mem64[stack + frame.cur_op]
			tb = mem32[ta + shir.ShaderIrOp.imm32]
			a4 := tb
			a4 = a4 & 0xff
			a5 := tb
			a5 = a5 >> 8
			a5 = a5 & 0xff
			a0 := ctx
			a1 = PRED_P0
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem8[ta + shir.ShaderIrOp.src1]
			invoke _em_cmp_pred
			if rv ~= 0 then
				goto .done
			end
			// 3. @!P0 BRA @else_or_sync
			a0 := ctx
			a1 = REL_BRA
			a2 = PRED_P0 | 8
			invoke _em_rel_ctl
			if rv <s 0 then
				goto .done
			end
			// Push CfEntry (save rv=bra_off into a1 before touching a0!)
			a1 := rv
			ta = mem32[ctx + LowerCtx.cf_sp]
			tb := ta
			tb = tb << 4 // CfEntry.SIZE == 16
			a0 = mem64[ctx + LowerCtx.cf_base]
			a0 = a0 + tb
			tb = CF_IF
			mem32[a0 + CfEntry.kind] = tb
			tb = mem64[stack + frame.tmp_a]
			mem32[a0 + CfEntry.ssy_off] = tb
			mem32[a0 + CfEntry.bra_off] = a1
			tb = 0
			mem32[a0 + CfEntry.hdr_off] = tb
			ta = ta + 1
			mem32[ctx + LowerCtx.cf_sp] = ta
			tb = mem32[ctx + LowerCtx.max_cf]
			if ta >u tb then
				mem32[ctx + LowerCtx.max_cf] = ta
			end
			goto .next_op

			.op_else:
			ta = mem32[ctx + LowerCtx.cf_sp]
			if ta == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end
			ta = ta - 1
			ta = ta << 4
			tb = mem64[ctx + LowerCtx.cf_base]
			tb = tb + ta
			ta = mem32[tb + CfEntry.kind]
			if ta ~= CF_IF then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end
			ta = CF_IF_ELSE
			mem32[tb + CfEntry.kind] = ta
			// End of <then>: emit SYNC (switches to @else if diverged, or jumps to @after_sync if uniform true!)
			a0 := ctx
			a1 = 2
			invoke _em_simple
			if rv ~= 0 then
				goto .done
			end
			// Patch @!P0 BRA to @else_body (= _next_ip)
			a0 := ctx
			invoke _next_ip
			a2 := rv
			ta = mem32[ctx + LowerCtx.cf_sp]
			ta = ta - 1
			ta = ta << 4
			tb = mem64[ctx + LowerCtx.cf_base]
			tb = tb + ta
			a1 = mem32[tb + CfEntry.bra_off]
			a0 := ctx
			invoke _patch_rel
			goto .check_err

			.op_endif:
			ta = mem32[ctx + LowerCtx.cf_sp]
			if ta == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end
			ta = ta - 1
			mem32[ctx + LowerCtx.cf_sp] = ta
			ta = ta << 4
			tb = mem64[ctx + LowerCtx.cf_base]
			tb = tb + ta
			mem64[stack + frame.tmp_a] = tb // *CfEntry
			ta = mem32[tb + CfEntry.kind]
			if ta == CF_IF then
				// Patch @!P0 BRA -> @at_sync so all-false lanes still pop SSY!
				a0 := ctx
				invoke _next_ip
				a2 := rv
				tb = mem64[stack + frame.tmp_a]
				a1 = mem32[tb + CfEntry.bra_off]
				a0 := ctx
				invoke _patch_rel
			elseif ta ~= CF_IF_ELSE then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end
			// Emit SYNC, then patch SSY -> @after_sync (= _next_ip after SYNC)
			a0 := ctx
			a1 = 2
			invoke _em_simple
			if rv ~= 0 then
				goto .done
			end
			a0 := ctx
			invoke _next_ip
			a2 := rv
			tb = mem64[stack + frame.tmp_a]
			a1 = mem32[tb + CfEntry.ssy_off]
			a0 := ctx
			invoke _patch_rel
			goto .check_err

			.op_while_begin:
			tb = mem32[ctx + LowerCtx.cf_sp]
			if tb >=u CF_MAX then
				rv = gt.GPU_ERR_UNSUPPORTED
				goto .done
			end
			// Emit PBK @after_loop
			a0 := ctx
			a1 = REL_PBK
			a2 = PRED_PT
			invoke _em_rel_ctl
			if rv <s 0 then
				goto .done
			end
			mem64[stack + frame.tmp_a] = rv // pbk_off
			a0 := ctx
			invoke _next_ip
			a1 := rv
			ta = mem32[ctx + LowerCtx.cf_sp]
			tb := ta
			tb = tb << 4
			a0 = mem64[ctx + LowerCtx.cf_base]
			a0 = a0 + tb
			tb = CF_WHILE
			mem32[a0 + CfEntry.kind] = tb
			tb = mem64[stack + frame.tmp_a]
			mem32[a0 + CfEntry.ssy_off] = tb
			tb = 0
			mem32[a0 + CfEntry.bra_off] = tb
			mem32[a0 + CfEntry.hdr_off] = a1 // loop header IP
			ta = ta + 1
			mem32[ctx + LowerCtx.cf_sp] = ta
			tb = mem32[ctx + LowerCtx.max_cf]
			if ta >u tb then
				mem32[ctx + LowerCtx.max_cf] = ta
			end
			goto .next_op

			.op_while_cond:
			// CMP P0, src0, src1; @!P0 BRK
			tb = mem32[ta + shir.ShaderIrOp.imm32]
			a4 := tb
			a4 = a4 & 0xff
			a5 := tb
			a5 = a5 >> 8
			a5 = a5 & 0xff
			a0 := ctx
			a1 = PRED_P0
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem8[ta + shir.ShaderIrOp.src1]
			invoke _em_cmp_pred
			if rv ~= 0 then
				goto .done
			end
			a0 := ctx
			a1 = 3 // @!P0 BRK
			invoke _em_simple
			goto .check_err

			.op_while_end:
			ta = mem32[ctx + LowerCtx.cf_sp]
			if ta == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end
			ta = ta - 1
			mem32[ctx + LowerCtx.cf_sp] = ta
			ta = ta << 4
			tb = mem64[ctx + LowerCtx.cf_base]
			tb = tb + ta
			mem64[stack + frame.tmp_a] = tb
			ta = mem32[tb + CfEntry.kind]
			if ta ~= CF_WHILE then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end
			// Emit unconditional BRA @loop_hdr
			a0 := ctx
			a1 = REL_BRA
			a2 = PRED_PT
			invoke _em_rel_ctl
			if rv <s 0 then
				goto .done
			end
			a1 := rv
			tb = mem64[stack + frame.tmp_a]
			a2 = mem32[tb + CfEntry.hdr_off]
			a0 := ctx
			invoke _patch_rel
			// Patch PBK -> @after_loop (= _next_ip)
			a0 := ctx
			invoke _next_ip
			a2 := rv
			tb = mem64[stack + frame.tmp_a]
			a1 = mem32[tb + CfEntry.ssy_off]
			a0 := ctx
			invoke _patch_rel
			goto .check_err

			// ---- G3 Pixel / Bitfield Ops (74..76) ----
			.op_bfe_u32:
			// dst = (src0 >> (imm32 & 31)) & ((1 << ((imm32 >> 8) & 31)) - 1)
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem32[ta + shir.ShaderIrOp.imm32]
			a3 = a3 & 31
			a4 = ShiftKind.SHRU_IMM
			invoke _em_shift
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			tb = mem32[ta + shir.ShaderIrOp.imm32]
			tb = tb >> 8
			tb = tb & 31
			if tb == 0 then
				a3 = 0
			else
				// Build (1 << width) - 1 cleanly in portable do
				a3 = 1
				while tb >u 0 do
					a3 = a3 << 1
					tb = tb - 1
				end
				a3 = a3 - 1
			end
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem32[ctx + LowerCtx.scr]
			a4 = LOP_AND
			a5 = 1
			invoke _em_lop
			goto .check_err

			.op_unpack_unorm4x8:
			// dst = f32((src0 >> ((imm32&3)*8)) & 0xff) * (1/255.0)
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem32[ta + shir.ShaderIrOp.imm32]
			a3 = a3 & 3
			a3 = a3 << 3
			a4 = ShiftKind.SHRU_IMM
			invoke _em_shift
			if rv ~= 0 then
				goto .done
			end
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a2 := a1
			a3 = 0xff
			a4 = LOP_AND
			a5 = 1
			invoke _em_lop
			if rv ~= 0 then
				goto .done
			end
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a2 := a1
			a3 = CvtKind.I2F_U32
			invoke _em_cvt
			if rv ~= 0 then
				goto .done
			end
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a1 = a1 + 1
			movi @a2, F32_INV_255
			invoke _em_mov_imm
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem32[ctx + LowerCtx.scr]
			a3 := a2
			a3 = a3 + 1
			invoke _em_fmul
			goto .check_err

			.op_pack_unorm4x8:
			// Pack 4 channels src0..src0+3 into dst using only S0..S3 (S1=acc, S2=255.0, S3=0.5f)
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a1 = a1 + 1
			a2 = 0
			invoke _em_mov_imm
			if rv ~= 0 then
				goto .done
			end
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a1 = a1 + 2
			movi @a2, F32_255
			invoke _em_mov_imm
			if rv ~= 0 then
				goto .done
			end
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a1 = a1 + 3
			movi @a2, 0x3f000000 // 0.5f
			invoke _em_mov_imm
			if rv ~= 0 then
				goto .done
			end
			ta = 0
			mem64[stack + frame.tmp_a] = ta
			.pu_loop:
			ta = mem64[stack + frame.tmp_a]
			if ta >=u 4 then
				ta = mem64[stack + frame.cur_op]
				a0 := ctx
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a2 = mem32[ctx + LowerCtx.scr]
				a2 = a2 + 1
				invoke _em_mov_reg
				goto .check_err
			end
			// S0 = sat(src0 + lane)
			tb = mem64[stack + frame.cur_op]
			a2 = mem8[tb + shir.ShaderIrOp.src0]
			a2 = a2 + ta
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a3 = mem32[ctx + LowerCtx.rz]
			a4 = FaddKind.SAT
			invoke _em_fadd
			if rv ~= 0 then
				goto .done
			end
			// S0 = S0 * 255.0 + 0.5
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a2 := a1
			a3 := a1
			a3 = a3 + 2
			a4 := a1
			a4 = a4 + 3
			a5 = 0
			invoke _em_ffma
			if rv ~= 0 then
				goto .done
			end
			// S0 = u32(S0)
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a2 := a1
			a3 = CvtKind.F2I_U32
			invoke _em_cvt
			if rv ~= 0 then
				goto .done
			end
			// S0 = S0 << (lane * 8)
			ta = mem64[stack + frame.tmp_a]
			if ta ~= 0 then
				a3 := ta
				a3 = a3 << 3
				a0 := ctx
				a1 = mem32[ctx + LowerCtx.scr]
				a2 := a1
				a4 = ShiftKind.SHL_IMM
				invoke _em_shift
				if rv ~= 0 then
					goto .done
				end
			end
			// S1 |= S0
			a0 := ctx
			a2 = mem32[ctx + LowerCtx.scr]
			a1 := a2
			a1 = a1 + 1
			a3 := a1
			a4 = LOP_OR
			a5 = 0
			invoke _em_lop
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.tmp_a]
			ta = ta + 1
			mem64[stack + frame.tmp_a] = ta
			goto .pu_loop

			// ---- Fragment / Graphics Ops ----
			.op_bary_f:
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = 0
			a4 = 0
			invoke _em_gfx
			goto .check_err

			.op_ddx:
			// Exact 2x2 quad DDX across all 4 lanes via SHFL.BFLY(1) + lane_id&1 select
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = 1
			a4 = 1
			invoke _em_gfx
			if rv ~= 0 then
				goto .done
			end
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a1 = a1 + 1
			a2 = SR_LANEID
			invoke _em_s2r
			if rv ~= 0 then
				goto .done
			end
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a1 = a1 + 1
			a2 := a1
			a3 = 1
			a4 = LOP_AND
			a5 = 1
			invoke _em_lop
			if rv ~= 0 then
				goto .done
			end
			a0 := ctx
			a1 = PRED_P0
			a2 = mem32[ctx + LowerCtx.scr]
			a2 = a2 + 1
			a3 = mem32[ctx + LowerCtx.rz]
			a4 = shir.SH_CMP_NE
			a5 = shir.SH_CMPTYPE_U32
			invoke _em_cmp_pred
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a2 = mem32[ctx + LowerCtx.scr]
			a1 := a2
			a1 = a1 + 2
			a3 = mem8[ta + shir.ShaderIrOp.src0]
			a4 = FaddKind.SUB // S2 = S0 - src0 (even lane: TR - TL)
			invoke _em_fadd
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a3 = mem32[ctx + LowerCtx.scr]
			a1 := a3
			a1 = a1 + 3
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a4 = FaddKind.SUB // S3 = src0 - S0 (odd lane: TR - TL)
			invoke _em_fadd
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a3 = mem32[ctx + LowerCtx.scr]
			a2 := a3
			a2 = a2 + 3
			a3 = a3 + 2
			a4 = PRED_P0
			a5 = 0
			invoke _em_sel
			goto .check_err

			.op_ddy:
			// Exact 2x2 quad DDY across all 4 lanes via SHFL.BFLY(2) + lane_id&2 select
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = 2
			a4 = 1
			invoke _em_gfx
			if rv ~= 0 then
				goto .done
			end
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a1 = a1 + 1
			a2 = SR_LANEID
			invoke _em_s2r
			if rv ~= 0 then
				goto .done
			end
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a1 = a1 + 1
			a2 := a1
			a3 = 2
			a4 = LOP_AND
			a5 = 1
			invoke _em_lop
			if rv ~= 0 then
				goto .done
			end
			a0 := ctx
			a1 = PRED_P0
			a2 = mem32[ctx + LowerCtx.scr]
			a2 = a2 + 1
			a3 = mem32[ctx + LowerCtx.rz]
			a4 = shir.SH_CMP_NE
			a5 = shir.SH_CMPTYPE_U32
			invoke _em_cmp_pred
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a2 = mem32[ctx + LowerCtx.scr]
			a1 := a2
			a1 = a1 + 2
			a3 = mem8[ta + shir.ShaderIrOp.src0]
			a4 = FaddKind.SUB // S2 = S0 - src0 (top row: BL - TL)
			invoke _em_fadd
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a3 = mem32[ctx + LowerCtx.scr]
			a1 := a3
			a1 = a1 + 3
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a4 = FaddKind.SUB // S3 = src0 - S0 (bottom row: BL - TL)
			invoke _em_fadd
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a3 = mem32[ctx + LowerCtx.scr]
			a2 := a3
			a2 = a2 + 3
			a3 = a3 + 2
			a4 = PRED_P0
			a5 = 0
			invoke _em_sel
			goto .check_err

			.op_sample_tex2d:
			tb = mem32[ta + shir.ShaderIrOp.imm32]
			if tb >=u MAX_TEXS then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end
			tb = tb << 2
			tb = tb + nvr.CB0_TEX_BASE
			mem64[stack + frame.tmp_a] = tb // cb0 tex handle offset
			tb = mem32[ctx + LowerCtx.isa]
			if tb ~= ISA_SM50 then
				// Kepler: 4-aligned S0..S3 = [handle, u, v, 0]
				a0 := ctx
				a1 = mem32[ctx + LowerCtx.scr]
				a2 = mem64[stack + frame.tmp_a]
				invoke _em_mov_cb0
				if rv ~= 0 then
					goto .done
				end
				ta = mem64[stack + frame.cur_op]
				a0 := ctx
				a1 = mem32[ctx + LowerCtx.scr]
				a1 = a1 + 1
				a2 = mem8[ta + shir.ShaderIrOp.src0]
				invoke _em_mov_reg
				if rv ~= 0 then
					goto .done
				end
				ta = mem64[stack + frame.cur_op]
				a0 := ctx
				a1 = mem32[ctx + LowerCtx.scr]
				a1 = a1 + 2
				a2 = mem8[ta + shir.ShaderIrOp.src1]
				invoke _em_mov_reg
				if rv ~= 0 then
					goto .done
				end
				a0 := ctx
				a1 = mem32[ctx + LowerCtx.scr]
				a1 = a1 + 3
				a2 = mem32[ctx + LowerCtx.rz]
				invoke _em_mov_reg
				if rv ~= 0 then
					goto .done
				end
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				tb := a1
				tb = tb & 3
				if tb ~= 0 then
					a1 = mem32[ctx + LowerCtx.scr]
				end
				a0 := ctx
				a2 = mem32[ctx + LowerCtx.scr]
				a3 = 0
				a4 = 2
				invoke _em_gfx
				if rv ~= 0 then
					goto .done
				end
			else
				// SM50: S0=u, S1=v, S2=handle
				a0 := ctx
				a1 = mem32[ctx + LowerCtx.scr]
				a2 = mem8[ta + shir.ShaderIrOp.src0]
				invoke _em_mov_reg
				if rv ~= 0 then
					goto .done
				end
				ta = mem64[stack + frame.cur_op]
				a0 := ctx
				a1 = mem32[ctx + LowerCtx.scr]
				a1 = a1 + 1
				a2 = mem8[ta + shir.ShaderIrOp.src1]
				invoke _em_mov_reg
				if rv ~= 0 then
					goto .done
				end
				a0 := ctx
				a1 = mem32[ctx + LowerCtx.scr]
				a1 = a1 + 2
				a2 = mem64[stack + frame.tmp_a]
				invoke _em_mov_cb0
				if rv ~= 0 then
					goto .done
				end
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				tb := a1
				tb = tb & 3
				if tb ~= 0 then
					a1 = mem32[ctx + LowerCtx.scr]
				end
				a0 := ctx
				a2 = mem32[ctx + LowerCtx.scr]
				a3 := a2
				a3 = a3 + 2
				a4 = 2
				invoke _em_gfx
				if rv ~= 0 then
					goto .done
				end
			end
			// If dst was not 4-aligned, copy S0..S3 -> dst..dst+3
			ta = mem64[stack + frame.cur_op]
			tb = mem8[ta + shir.ShaderIrOp.dst]
			tb = tb & 3
			if tb ~= 0 then
				tb = 0
				mem64[stack + frame.tmp_a] = tb
				.tex_cp:
				tb = mem64[stack + frame.tmp_a]
				if tb >=u 4 then
					goto .next_op
				end
				ta = mem64[stack + frame.cur_op]
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a1 = a1 + tb
				a2 = mem32[ctx + LowerCtx.scr]
				a2 = a2 + tb
				a0 := ctx
				invoke _em_mov_reg
				if rv ~= 0 then
					goto .done
				end
				tb = mem64[stack + frame.tmp_a]
				tb = tb + 1
				mem64[stack + frame.tmp_a] = tb
				goto .tex_cp
			end
			goto .next_op

			.op_fs_out:
			tb = mem8[ta + shir.ShaderIrOp.dst]
			if tb >=u shir.SH_MRT_MAX then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end
			goto .next_op

			.op_nop_meta:
			goto .next_op

			.op_end:
			goto .epilogue

			.check_err:
			if rv ~= 0 then
				goto .done
			end

			.next_op:
			idx = idx + 1
			goto .op_loop

			// ---- Epilogue: Verify balanced CF, emit EXIT + BRA $ + pad to 128B ----
			.epilogue:
			ta = mem32[ctx + LowerCtx.cf_sp]
			if ta ~= 0 then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end
			// EXIT
			a0 := ctx
			a1 = 1
			invoke _em_simple
			if rv ~= 0 then
				goto .done
			end
			// Self-branch BRA $ (rel_offset = -8)
			a0 := ctx
			a1 = REL_BRA
			a2 = PRED_PT
			invoke _em_rel_ctl
			if rv <s 0 then
				goto .done
			end
			a1 := rv
			a2 := rv
			a0 := ctx
			invoke _patch_rel
			// Pad with NOPs to 128-byte boundary (lcm(64, 128) == lcm(32, 128) == 128!)
			.pad_loop:
			ta = mem64[ctx + LowerCtx.pos]
			tb := ta
			tb = tb & 127
			if tb == 0 then
				goto .pad_done
			end
			a0 := ctx
			a1 = 0
			invoke _em_simple
			if rv ~= 0 then
				goto .done
			end
			goto .pad_loop
			.pad_done:

			// Populate optional ShaderArtifact (32 bytes, matching sass.asm)
			ta = mem64[stack + frame.out_art]
			if ta ~= 0 then
				tb = mem64[ctx + LowerCtx.pos]
				mem64[ta + shir.ShaderArtifact.code_bytes] = tb
				tb = tb >> 3
				mem32[ta + shir.ShaderArtifact.instr_units] = tb
				tb = mem64[stack + frame.tmp_b] // full_regs
				if tb <u 4 then
					tb = 4
				end
				mem32[ta + shir.ShaderArtifact.full_regs] = tb
				tb = nvr.CB0_SIZE >> 4 // 32 vec4s
				mem32[ta + shir.ShaderArtifact.const_vec4s] = tb
				tb = nvr.CB0_BUF_CBASE_VEC4
				mem32[ta + shir.ShaderArtifact.buf_cbase] = tb
				tb = nvr.CB0_USER_CBASE_VEC4
				mem32[ta + shir.ShaderArtifact.user_cbase] = tb
				tb = mem32[ctx + LowerCtx.flags]
				rv = mem32[ctx + LowerCtx.sm]
				rv = rv << 24
				tb = tb | rv
				mem32[ta + shir.ShaderArtifact.flags] = tb
			end
			rv = mem64[ctx + LowerCtx.pos]
			.done:
		end
		ret
	end
end
