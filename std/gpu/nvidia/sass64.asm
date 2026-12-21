// std/gpu/nvidia/sass64.asm — Layer 1: NVIDIA Pre-Volta 64-Bit SASS Lowerer (Kepler SM30/SM32-37, Maxwell SM50-53, Pascal SM60-62)
// Dependencies: Layer 0 (std/gpu/types.asm, std/gpu/nvidia/regs.asm), Layer 1 (std/gpu/shader_ir.asm).
// Strictly freestanding: 0 OS imports, 0 syscalls, 0 bytes emitted on import, dual-arch pin-safe.
// Table-driven 3-ISA encoder verified against Mesa NAK (sm20.rs, sm32.rs, sm50.rs) & 32-lane CRS warp emulator.

module_version 1, 0, 0

import "../types.asm" as gt
import "../shader_ir.asm" as shir
import "./regs.asm" as nvr

// ============================================================================
// Constants & Table Indices
// ============================================================================

ISA_SM30 = 0 // Kepler A (GK104/106/107): 6-bit GPRs (RZ=63), 7+1 64B bundles [4..60]
ISA_SM35 = 1 // Kepler B (GK20A/110/208/210): 8-bit GPRs (RZ=255), 7+1 64B bundles [2..58]
ISA_SM50 = 2 // Maxwell/Pascal (GM10x/20x, GP10x): 8-bit GPRs (RZ=255), 3+1 32B bundles

RZ_SM30  = 63
RZ_SM35  = 255
PRED_P0  = 0
PRED_PT  = 7

SR_LANEID  = 0x00
SR_TID_X   = 0x21
SR_CTAID_X = 0x25

enum SchedKind
	ALU = 0
	ALU_CC = 1
	PRED = 2
	VAR_W = 3
	VAR_R = 4
	VAR_RW = 5
	SYNC = 6
	BAR = 7
	CTRL = 8
	TEXBAR = 9
end

// Table-driven 3-ISA opcode indices (32 bytes/row: sm30_lo, sm30_hi, sm35_lo, sm35_hi, sm50_lo, sm50_hi, sk, 0)
enum OpRow
	NOP = 0
	EXIT = 1
	SYNC = 2
	BRK_NP0 = 3
	BAR = 4
	TEXBAR0 = 5
	S2R = 6
	MOV_REG = 7
	IADD = 8
	ISUB = 9
	IMUL = 10
	LOP_AND = 11
	LOP_OR = 12
	LOP_XOR = 13
	SHL_IMM = 14
	SHRU_IMM = 15
	SHRS_IMM = 16
	MIN_U32 = 17
	MAX_U32 = 18
	MIN_S32 = 19
	MAX_S32 = 20
	FADD = 21
	FSUB = 22
	FNEG = 23
	FABS = 24
	FSAT = 25
	FMUL = 26
	FMIN = 27
	FMAX = 28
	RRO_SC = 29
	RRO_EX2 = 30
	MUFU = 31
	FLOOR = 32
	I2F_U = 33
	I2F_S = 34
	F2I_U = 35
	F2I_S = 36
	F16_LO = 37
	F16_HI = 38
	F32_F16 = 39
	LDG = 40
	STG = 41
	LDS = 42
	STS = 43
	SHFL_BFLY = 44
	MEMBAR_GL = 45
	KIL = 46
end

REL_BRA = 0
REL_SSY = 1
REL_PBK = 2

enum ImmKind
	MOV = 0
	IADD = 1
	AND = 2
	OR = 3
end

CB_MOV   = 0
CB_IADDCC = 1
CB_IADDX = 2

ATOM_ADD_U32 = 0
ATOM_ADD_F32 = 1
ATOM_CAS_U32 = 2

F32_TWO_PI  = 0x40c90fdb
F32_POS_INF = 0x7f800000
F32_255     = 0x437f0000
F32_INV_255 = 0x3b808081

MAX_VREGS  = 128
MAX_BUFS   = 4
MAX_UNIFS  = 64
MAX_TEXS   = 16
CF_MAX     = 16
CF_IF      = 1
CF_IF_ELSE = 2
CF_WHILE   = 3

struct CfEntry
	kind:    u32 // +0
	ssy_off: u32 // +4
	bra_off: u32 // +8
	hdr_off: u32 // +12
end
assert CfEntry.SIZE == 16

struct LowerCtx
	out_buf:    u64 // +0
	out_cap:    u64 // +8
	pos:        u64 // +16
	bundle_hdr: u64 // +24
	prov_sink:  u64 // +32
	cf_base:    u64 // +40
	slot:       u32 // +48
	bundle_n:   u32 // +52
	isa:        u32 // +56
	sm:         u32 // +60
	rz:         u32 // +64
	scr:        u32 // +68
	pending_wt: u32 // +72
	cur_ir_idx: u32 // +76
	cf_sp:      u32 // +80
	max_cf:     u32 // +84
	flags:      u32 // +88
	err:        u32 // +92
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

contract _em_tbl
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract _em_imm32
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract _em_cb0
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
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

contract _em_ffma_prmt
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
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

contract _em_ipa_tex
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
			mem32[out + pos] = lo
			tb := pos
			tb = tb + 4
			mem32[out + tb] = hi

			if isa == ISA_SM50 then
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
						movi @ta, 13 | (7 << 5) | (7 << 8)
						ta = ta | tb
				end
				tb = mem32[ctx + LowerCtx.slot]
				if tb == 1 then
					ta = ta << 21
				elseif tb == 2 then
					ta = ta << 42
				end
			else
				match sk
					when SchedKind.ALU then
						ta = 0x28
					when SchedKind.ALU_CC, SchedKind.PRED then
						ta = 0x2c
					when SchedKind.SYNC then
						ta = 0x00
					when SchedKind.TEXBAR then
						ta = 0xc2
					when SchedKind.VAR_RW then
						ta = 0x37
					else
						ta = 0x2e
				end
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
			end
			tb = mem64[ctx + LowerCtx.bundle_hdr]
			tb = mem64[out + tb]
			ta = ta | tb
			tb = mem64[ctx + LowerCtx.bundle_hdr]
			mem64[out + tb] = ta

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

// ---- Table-Driven 3-ISA Universal Emitter: _em_tbl(ctx, dst, s0, s1, op_row) ----
// Packs (dst, s0, s1) at exact SM30/SM35/SM50 register bit positions and ORs with _op_tbl[op_row]!
_em_tbl:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, align 16
			// Row offset = op_row * 32; within row: isa*8 -> (lo32, hi32), +24 -> sched_kind
			a4 = a4 << 5
			addr.near @ta, _op_tbl
			ta = ta + a4
			tb = mem32[a0 + LowerCtx.isa]
			if tb == ISA_SM30 then
				a1 = a1 & 0x3f
				a1 = a1 << 14
				a2 = a2 & 0x3f
				a2 = a2 << 20
				a1 = a1 | a2
				a3 = a3 & 0x3f
				a3 = a3 << 26
				a1 = a1 | a3
				tb = mem32[ta]
				a1 = a1 | tb
				a2 = mem32[ta + 4]
			elseif tb == ISA_SM35 then
				a1 = a1 & 0xff
				a1 = a1 << 2
				a2 = a2 & 0xff
				a2 = a2 << 10
				a1 = a1 | a2
				a3 = a3 & 0xff
				a3 = a3 << 23
				a1 = a1 | a3
				tb = mem32[ta + 8]
				a1 = a1 | tb
				a2 = mem32[ta + 12]
			else
				a1 = a1 & 0xff
				a2 = a2 & 0xff
				a2 = a2 << 8
				a1 = a1 | a2
				a3 = a3 & 0xff
				a3 = a3 << 20
				a1 = a1 | a3
				tb = mem32[ta + 16]
				a1 = a1 | tb
				a2 = mem32[ta + 20]
			end
			a3 = mem32[ta + 24]
			invoke _emit_raw
		end
		ret
	end

// _em_imm32(ctx, dst, s0, imm32, kind: ImmKind.MOV/IADD/AND/OR)
_em_imm32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, align 16
			ta = mem32[a0 + LowerCtx.isa]
			if ta == ISA_SM30 then
				a1 = a1 & 0x3f
				a1 = a1 << 14
				if a4 ~= ImmKind.MOV then
					a2 = a2 & 0x3f
					a2 = a2 << 20
					a1 = a1 | a2
				end
				tb := a3
				tb = tb << 26
				a1 = a1 | tb
				movi @tb, 2 | (PRED_PT << 10)
				a1 = a1 | tb
				a2 := a3
				a2 = a2 >> 6
				movi @tb, 0x03ffffff
				a2 = a2 & tb
				match a4
					when ImmKind.MOV then
						a1 = a1 | (0xf << 5)
						movi @tb, 0x06 << 26
					when ImmKind.IADD then
						movi @tb, 0x02 << 26
					when ImmKind.AND then
						movi @tb, 0x0e << 26
					else
						a1 = a1 | (1 << 6)
						movi @tb, 0x0e << 26
				end
				a2 = a2 | tb
			elseif ta == ISA_SM35 then
				a1 = a1 & 0xff
				a1 = a1 << 2
				if a4 ~= ImmKind.MOV then
					a2 = a2 & 0xff
					a2 = a2 << 10
					a1 = a1 | a2
				end
				tb := a3
				tb = tb << 23
				a1 = a1 | tb
				movi @tb, PRED_PT << 18
				a1 = a1 | tb
				a2 := a3
				a2 = a2 >> 9
				movi @tb, 0x007fffff
				a2 = a2 & tb
				match a4
					when ImmKind.MOV then
						movi @tb, 2 | (0xf << 14)
						a1 = a1 | tb
						movi @tb, 0x740 << 20
					when ImmKind.IADD then
						a1 = a1 | 1
						movi @tb, 0x400 << 20
					when ImmKind.AND then
						movi @tb, 0x200 << 20
					else
						movi @tb, (0x200 << 20) | (1 << 24)
				end
				a2 = a2 | tb
			else
				a1 = a1 & 0xff
				if a4 ~= ImmKind.MOV then
					a2 = a2 & 0xff
					a2 = a2 << 8
					a1 = a1 | a2
				end
				tb := a3
				tb = tb << 20
				a1 = a1 | tb
				movi @tb, PRED_PT << 16
				a1 = a1 | tb
				a2 := a3
				a2 = a2 >> 12
				movi @tb, 0x000fffff
				a2 = a2 & tb
				match a4
					when ImmKind.MOV then
						a1 = a1 | (0xf << 12)
						movi @tb, 0x0100 << 16
					when ImmKind.IADD then
						movi @tb, 0x1c00 << 16
					when ImmKind.AND then
						movi @tb, 0x0400 << 16
					else
						movi @tb, (0x0400 << 16) | (1 << 21)
				end
				a2 = a2 | tb
			end
			a3 = SchedKind.ALU
			invoke _emit_raw
		end
		ret
	end

// _em_cb0(ctx, dst, s0, byte_off, kind: CB_MOV/CB_IADDCC/CB_IADDX)
_em_cb0:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, align 16
			ta = mem32[a0 + LowerCtx.isa]
			if ta == ISA_SM30 then
				a3 = a3 & 0xffff
				a1 = a1 & 0x3f
				a1 = a1 << 14
				if a4 ~= CB_MOV then
					a2 = a2 & 0x3f
					a2 = a2 << 20
					a1 = a1 | a2
				end
				tb := a3
				tb = tb << 26
				a1 = a1 | tb
				a2 := a3
				a2 = a2 >> 6
				if a4 == CB_MOV then
					movi @tb, 4 | (0xf << 5) | (PRED_PT << 10)
					a1 = a1 | tb
					movi @tb, (0x0a << 26) | (1 << 14)
					a2 = a2 | tb
					a3 = SchedKind.ALU
				else
					movi @tb, 3 | (PRED_PT << 10)
					a1 = a1 | tb
					movi @tb, (0x12 << 26) | (1 << 14)
					a2 = a2 | tb
					if a4 == CB_IADDCC then
						movi @tb, 1 << 16
						a2 = a2 | tb
						a3 = SchedKind.ALU_CC
					else
						a1 = a1 | (1 << 6)
						a3 = SchedKind.ALU
					end
				end
			elseif ta == ISA_SM35 then
				a3 = a3 >> 2
				a3 = a3 & 0x3fff
				a1 = a1 & 0xff
				a1 = a1 << 2
				if a4 ~= CB_MOV then
					a2 = a2 & 0xff
					a2 = a2 << 10
					a1 = a1 | a2
				end
				tb := a3
				tb = tb << 23
				a1 = a1 | tb
				movi @tb, 2 | (PRED_PT << 18)
				a1 = a1 | tb
				a2 := a3
				a2 = a2 >> 9
				if a4 == CB_MOV then
					movi @tb, (0x64c << 20) | (0xf << 10)
					a2 = a2 | tb
					a3 = SchedKind.ALU
				else
					movi @tb, 0x608 << 20
					a2 = a2 | tb
					if a4 == CB_IADDCC then
						movi @tb, 1 << 18
						a2 = a2 | tb
						a3 = SchedKind.ALU_CC
					else
						movi @tb, 1 << 14
						a2 = a2 | tb
						a3 = SchedKind.ALU
					end
				end
			else
				a3 = a3 >> 2
				a3 = a3 & 0x3fff
				a1 = a1 & 0xff
				if a4 ~= CB_MOV then
					a2 = a2 & 0xff
					a2 = a2 << 8
					a1 = a1 | a2
				end
				tb := a3
				tb = tb << 20
				a1 = a1 | tb
				movi @tb, PRED_PT << 16
				a1 = a1 | tb
				a2 := a3
				a2 = a2 >> 12
				if a4 == CB_MOV then
					movi @tb, (0x4c98 << 16) | (0xf << 7)
					a2 = a2 | tb
					a3 = SchedKind.ALU
				else
					movi @tb, 0x4c10 << 16
					a2 = a2 | tb
					if a4 == CB_IADDCC then
						movi @tb, 1 << 15
						a2 = a2 | tb
						a3 = SchedKind.ALU_CC
					else
						movi @tb, 1 << 11
						a2 = a2 | tb
						a3 = SchedKind.ALU
					end
				end
			end
			invoke _emit_raw
		end
		ret
	end

// _em_rel_ctl(ctx, kind: REL_BRA/SSY/PBK, pred4) -> insn_off (>= 0) or < 0 err
_em_rel_ctl:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			let ctx @ abi.s0, kind @ abi.s1, ioff @ abi.s2
			ctx := a0
			kind := a1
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
				a1 = a1 | 7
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

// _em_cmp_pred(ctx, pdst, s0, s1, cmp_op, cmp_type)
_em_cmp_pred:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5
		let ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, abi.s0, align 16
			let hw_cmp @ abi.s0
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
			if ta == ISA_SM30 then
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
				a2 = a2 << 23
				if a5 == shir.SH_CMPTYPE_F32 then
					movi @tb, (0x08 << 26) | (PRED_PT << 17)
				else
					a1 = a1 | 3
					if a5 == shir.SH_CMPTYPE_S32 then
						a1 = a1 | (1 << 5)
					end
					movi @tb, (0x06 << 26) | (PRED_PT << 17)
				end
				a2 = a2 | tb
			elseif ta == ISA_SM35 then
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
				if a5 == shir.SH_CMPTYPE_F32 then
					a2 = a2 << 19
					movi @tb, (0xdd8 << 20) | (PRED_PT << 10)
				else
					a2 = a2 << 20
					movi @tb, (0xdb0 << 20) | (PRED_PT << 10)
					if a5 == shir.SH_CMPTYPE_S32 then
						a2 = a2 | tb
						movi @tb, 1 << 19
					end
				end
				a2 = a2 | tb
			else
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
				if a5 == shir.SH_CMPTYPE_F32 then
					a2 = a2 << 16
					movi @tb, (0x5bb0 << 16) | (PRED_PT << 7)
				else
					a2 = a2 << 17
					movi @tb, (0x5b60 << 16) | (PRED_PT << 7)
					if a5 == shir.SH_CMPTYPE_S32 then
						a2 = a2 | tb
						movi @tb, 1 << 16
					end
				end
				a2 = a2 | tb
			end
			a3 = SchedKind.PRED
			invoke _emit_raw
		end
		ret
	end

// _em_sel(ctx, dst, s0, s1_or_imm, pred4, is_imm)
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
				a4 = a4 << 17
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
				a4 = a4 << 10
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
				a4 = a4 << 7
				a2 = a2 | a4
			end
			a3 = SchedKind.ALU
			invoke _emit_raw
		end
		ret
	end

// _em_ffma_prmt(ctx, dst, s0, s1_or_sel, s2, mode: 0=FFMA, 1=FNMA, 2=PRMT_IMM)
_em_ffma_prmt:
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
				a2 := a4
				a2 = a2 & 0x3f
				a2 = a2 << 17
				if a5 == 2 then
					a3 = a3 & 0xffff
					tb := a3
					tb = tb << 26
					a1 = a1 | tb
					movi @tb, 4 | (PRED_PT << 10)
					a1 = a1 | tb
					a3 = a3 >> 6
					a2 = a2 | a3
					movi @tb, (0x09 << 26) | (3 << 14)
				else
					a3 = a3 & 0x3f
					a3 = a3 << 26
					a1 = a1 | a3
					movi @tb, PRED_PT << 10
					a1 = a1 | tb
					if a5 == 1 then
						a1 = a1 | (1 << 9)
					end
					movi @tb, 0x0c << 26
				end
				a2 = a2 | tb
			elseif ta == ISA_SM35 then
				a1 = a1 & 0xff
				a1 = a1 << 2
				a2 = a2 & 0xff
				a2 = a2 << 10
				a1 = a1 | a2
				a2 := a4
				a2 = a2 & 0xff
				a2 = a2 << 10
				if a5 == 2 then
					a3 = a3 & 0xffff
					tb := a3
					tb = tb << 23
					a1 = a1 | tb
					movi @tb, 1 | (PRED_PT << 18)
					a1 = a1 | tb
					a3 = a3 >> 9
					a2 = a2 | a3
					movi @tb, 0xb60 << 20
				else
					a3 = a3 & 0xff
					a3 = a3 << 23
					a1 = a1 | a3
					movi @tb, 2 | (PRED_PT << 18)
					a1 = a1 | tb
					movi @tb, 0xcc0 << 20
					if a5 == 1 then
						a2 = a2 | tb
						movi @tb, 1 << 19
					end
				end
				a2 = a2 | tb
			else
				a1 = a1 & 0xff
				a2 = a2 & 0xff
				a2 = a2 << 8
				a1 = a1 | a2
				a2 := a4
				a2 = a2 & 0xff
				a2 = a2 << 7
				if a5 == 2 then
					a3 = a3 & 0xffff
					tb := a3
					tb = tb << 20
					a1 = a1 | tb
					movi @tb, PRED_PT << 16
					a1 = a1 | tb
					a3 = a3 >> 12
					a2 = a2 | a3
					movi @tb, 0x36c0 << 16
				else
					a3 = a3 & 0xff
					a3 = a3 << 20
					a1 = a1 | a3
					movi @tb, PRED_PT << 16
					a1 = a1 | tb
					movi @tb, 0x5980 << 16
					if a5 == 1 then
						a2 = a2 | tb
						movi @tb, 1 << 16
					end
				end
				a2 = a2 | tb
			end
			a3 = SchedKind.ALU
			invoke _emit_raw
		end
		ret
	end

// _em_atom(ctx, dst, addr_reg, data_reg, kind: ATOM_*)
_em_atom:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, align 16
			ta = mem32[a0 + LowerCtx.isa]
			if ta == ISA_SM30 then
				tb := a3
				tb = tb & 0x3f
				tb = tb << 14
				a2 = a2 & 0x3f
				a2 = a2 << 20
				tb = tb | a2
				a1 = a1 & 0x3f
				a2 := a1
				a2 = a2 << 11
				a1 := tb
				movi @tb, 5 | (PRED_PT << 10)
				a1 = a1 | tb
				if a4 == ATOM_ADD_U32 then
					movi @tb, (0x15 << 26) | (RZ_SM30 << 17)
				elseif a4 == ATOM_ADD_F32 then
					a1 = a1 | (1 << 9)
					movi @tb, (0x1d << 26) | (RZ_SM30 << 17)
				else
					movi @tb, 9 << 5
					a1 = a1 | tb
					a3 = a3 + 1
					a3 = a3 & 0x3f
					a3 = a3 << 17
					a2 = a2 | a3
					movi @tb, 0x15 << 26
				end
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
				if a4 == ATOM_ADD_U32 then
					movi @a2, (0x680 << 20) | (1 << 19)
				elseif a4 == ATOM_ADD_F32 then
					movi @a2, (0x680 << 20) | (1 << 19) | (3 << 20)
				else
					movi @a2, (0x778 << 20) | (1 << 19)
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
				if a4 == ATOM_ADD_U32 then
					movi @a2, 0xed01 << 16
				elseif a4 == ATOM_ADD_F32 then
					movi @a2, 0xed07 << 16
				else
					movi @a2, 0xeef1 << 16
				end
			end
			a3 = SchedKind.VAR_RW
			invoke _emit_raw
		end
		ret
	end

// _em_buf_addr(ctx, bidx, byte_off_reg) -> S0:S1 = c[0][bidx*8] + zext64(byte_off_reg)
_em_buf_addr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let rv @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, align 16
			let ctx @ abi.s0, cb_off @ abi.s1
			ctx := a0
			cb_off := a1
			cb_off = cb_off << 3
			a1 = mem32[ctx + LowerCtx.scr]
			a3 := cb_off
			a4 = CB_IADDCC
			invoke _em_cb0
			if rv ~= 0 then
				goto .ba_ret
			end
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a1 = a1 + 1
			a2 = mem32[ctx + LowerCtx.rz]
			a3 := cb_off
			a3 = a3 + 4
			a4 = CB_IADDX
			invoke _em_cb0
			.ba_ret:
		end
		ret
	end

// _em_ipa_tex(ctx, dst, s0_attr_byte_or_uv, s1_invw_or_hnd, mode: 0=IPA_PASS, 1=TEX2D, 2=IPA_MUL)
_em_ipa_tex:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		frame save abi.lr, abi.s0, align 16
			let ctx @ abi.s0
			ctx := a0
			ta = mem32[ctx + LowerCtx.isa]
			if a4 ~= 1 then
				// IPA: a2 = byte attr address (e.g. 0x7c or 0x80+slot*4), a3 = inv_w reg (RZ for PASS, S0 for MUL)
				a2 = a2 & 0x3ff
				if ta == ISA_SM30 then
					a1 = a1 & 0x3f
					a1 = a1 << 14
					a3 = a3 & 0x3f
					a3 = a3 << 26
					a1 = a1 | a3
					movi @tb, (PRED_PT << 10) | (RZ_SM30 << 20)
					a1 = a1 | tb
					if a4 == 2 then
						a1 = a1 | (1 << 6) // InterpFreq::PassMulW = 1
					end
					movi @tb, (0x30 << 26) | (RZ_SM30 << 17)
					a2 = a2 | tb
				elseif ta == ISA_SM35 then
					a1 = a1 & 0xff
					a1 = a1 << 2
					tb := a2
					tb = tb << 31
					a1 = a1 | tb
					a3 = a3 & 0xff
					a3 = a3 << 23
					a1 = a1 | a3
					movi @tb, 2 | (RZ_SM35 << 10) | (PRED_PT << 18)
					a1 = a1 | tb
					a2 = a2 >> 1
					movi @tb, (0x748 << 20) | (RZ_SM35 << 10)
					a2 = a2 | tb
					if a4 == 2 then
						movi @tb, 1 << 21 // bit 53 = PassMulW
						a2 = a2 | tb
					end
				else
					a1 = a1 & 0xff
					tb := a2
					tb = tb << 28
					a1 = a1 | tb
					a3 = a3 & 0xff
					a3 = a3 << 20
					a1 = a1 | a3
					movi @tb, (RZ_SM35 << 8) | (PRED_PT << 16)
					a1 = a1 | tb
					a2 = a2 >> 4
					movi @tb, (0xe000 << 16) | (RZ_SM35 << 7) | (PRED_PT << 15)
					a2 = a2 | tb
					if a4 == 2 then
						movi @tb, 1 << 22 // bit 54 = PassMulW
						a2 = a2 | tb
					end
				end
				a3 = SchedKind.VAR_W
				invoke _emit_raw
			else
				if ta == ISA_SM30 then
					a1 = a1 & 0x3f
					a1 = a1 << 14
					a2 = a2 & 0x3f
					a2 = a2 << 20
					a1 = a1 | a2
					movi @tb, 6 | (2 << 7) | (PRED_PT << 10) | (RZ_SM30 << 26)
					a1 = a1 | tb
					movi @a2, (0x20 << 26) | 0xff | (0xf << 14) | (1 << 18) | (2 << 19) | (1 << 25)
				elseif ta == ISA_SM35 then
					a1 = a1 & 0xff
					a1 = a1 << 2
					a2 = a2 & 0xff
					a2 = a2 << 10
					a1 = a1 | a2
					movi @tb, 2 | (PRED_PT << 18) | (RZ_SM35 << 23)
					a1 = a1 | tb
					movi @a2, (0x7d8 << 20) | 2 | (0xf << 2) | (2 << 6) | (1 << 12)
				else
					a1 = a1 & 0xff
					a2 = a2 & 0xff
					a2 = a2 << 8
					a1 = a1 | a2
					a3 = a3 & 0xff
					a3 = a3 << 20
					a1 = a1 | a3
					movi @tb, (PRED_PT << 16) | (2 << 28) | 0x80000000
					a1 = a1 | tb
					movi @a2, (0xdeb8 << 16) | 0x7 | (1 << 5)
				end
				a0 := ctx
				a3 = SchedKind.VAR_RW
				invoke _emit_raw
				if rv ~= 0 then
					goto .it_ret
				end
				ta = mem32[ctx + LowerCtx.isa]
				if ta ~= ISA_SM50 then
					a0 := ctx
					a1 = 0
					a2 = 0
					a3 = 0
					a4 = OpRow.TEXBAR0
					invoke _em_tbl
				end
			end
			.it_ret:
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
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(out_art: u64, cur_op: u64, tmp_a: u64, tmp_b: u64, ctx: u8[96], cf: u8[256]), align 16
			let ir @ abi.s0, ctx @ abi.s1, idx @ abi.s2, nops @ abi.s3, op_ptr @ abi.s4
			ir := a0
			mem64[stack + frame.out_art] = a3
			addr_stack @ctx, frame.ctx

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

			mem64[ctx + LowerCtx.out_buf] = a1
			mem64[ctx + LowerCtx.out_cap] = a2
			rv = 0
			mem64[ctx + LowerCtx.pos] = rv
			mem64[ctx + LowerCtx.bundle_hdr] = rv
			mem64[ctx + LowerCtx.prov_sink] = a5
			addr_stack @rv, frame.cf
			mem64[ctx + LowerCtx.cf_base] = rv
			mem32[ctx + LowerCtx.slot] = tb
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

			// ---- Pass 1: Compact max_vreg scan (a1 = max_vreg) ----
			nops = mem64[ir + shir.ShaderIr.count]
			op_ptr = mem64[ir + shir.ShaderIr.ops]
			if nops == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end
			if op_ptr == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end
			ta = mem32[ir + shir.ShaderIr.num_bufs]
			ta = ta & 0xff
			if ta >u MAX_BUFS then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end
			a1 = 0
			idx = 0
			while idx <u nops do
				ta := idx
				ta = ta << 3
				ta = ta + op_ptr
				tb = mem8[ta + shir.ShaderIrOp.op]
				// dst is a vreg for all ops except control/meta/store_u32/store_shared/fs_out
				match tb
					when shir.SH_OP_END, shir.SH_OP_STORE_U32, shir.SH_OP_IF, shir.SH_OP_ELSE, shir.SH_OP_ENDIF, shir.SH_OP_WHILE_BEGIN, shir.SH_OP_WHILE_COND, shir.SH_OP_WHILE_END, shir.SH_OP_STORE_SHARED_U32, shir.SH_OP_BARRIER, shir.SH_OP_SHARED_BYTES, shir.SH_OP_FS_OUT, shir.SH_OP_VS_EXPORT_PRIM_ID, shir.SH_OP_DISCARD then
					else
						rv = mem8[ta + shir.ShaderIrOp.dst]
						if tb == shir.SH_OP_SAMPLE_TEX2D then
							rv = rv + 3
						end
						if rv >u a1 then
							a1 := rv
						end
				end
				// src0 is a vreg except mov_imm/unif/sys/load_u32/bary/meta/control-no-args
				match tb
					when shir.SH_OP_END, shir.SH_OP_MOV_IMM, shir.SH_OP_MOV_UNIFORM, shir.SH_OP_MOV_SYS, shir.SH_OP_LOAD_U32, shir.SH_OP_ELSE, shir.SH_OP_ENDIF, shir.SH_OP_WHILE_BEGIN, shir.SH_OP_WHILE_END, shir.SH_OP_BARRIER, shir.SH_OP_SHARED_BYTES, shir.SH_OP_BARY_F, shir.SH_OP_FS_OUT, shir.SH_OP_VS_EXPORT_PRIM_ID, shir.SH_OP_DISCARD then
					else
						rv = mem8[ta + shir.ShaderIrOp.src0]
						if tb == shir.SH_OP_PACK_UNORM4X8_F32 then
							rv = rv + 3
						end
						if rv >u a1 then
							a1 := rv
						end
				end
				// src1 is a vreg for 2+ reg ops & loads/stores
				match tb
					when shir.SH_OP_ADD_U32, shir.SH_OP_SUB_U32, shir.SH_OP_MUL_U32, shir.SH_OP_AND_U32, shir.SH_OP_OR_U32, shir.SH_OP_XOR_U32, shir.SH_OP_STORE_U32, shir.SH_OP_LOAD_U32, shir.SH_OP_FADD, shir.SH_OP_FSUB, shir.SH_OP_FMUL, shir.SH_OP_FMIN, shir.SH_OP_FMAX, shir.SH_OP_FMA, shir.SH_OP_IF, shir.SH_OP_WHILE_COND, shir.SH_OP_STORE_SHARED_U32, shir.SH_OP_ATOMIC_ADD_U32, shir.SH_OP_SAMPLE_TEX2D, shir.SH_OP_SELECT, shir.SH_OP_PACK_F16, shir.SH_OP_CMP, shir.SH_OP_FMAMK, shir.SH_OP_FMAAK, shir.SH_OP_FNMA, shir.SH_OP_ATOMIC_ADD_F32, shir.SH_OP_ATOMIC_CAS_U32, shir.SH_OP_MIN_U32, shir.SH_OP_MAX_U32, shir.SH_OP_MIN_S32, shir.SH_OP_MAX_S32 then
						rv = mem8[ta + shir.ShaderIrOp.src1]
						if rv >u a1 then
							a1 := rv
						end
				end
				// 3rd vreg in imm32[7:0] for FMA/FNMA/SELECT/ATOMIC_CAS_U32
				match tb
					when shir.SH_OP_FMA, shir.SH_OP_FNMA, shir.SH_OP_SELECT, shir.SH_OP_ATOMIC_CAS_U32 then
						rv = mem32[ta + shir.ShaderIrOp.imm32]
						rv = rv & 0xff
						if rv >u a1 then
							a1 := rv
						end
				end
				idx = idx + 1
			end

			if a1 >=u MAX_VREGS then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end
			// 4-aligned scratch S0..S3; enforce <= 63 (SM30) or <= 255 (SM35/SM50)
			a1 = a1 + 4
			a1 = a1 & 0xfc
			mem32[ctx + LowerCtx.scr] = a1
			tb := a1
			tb = tb + 4
			rv = mem32[ctx + LowerCtx.rz]
			if tb >u rv then
				rv = gt.GPU_ERR_OVERFLOW
				goto .done
			end
			mem64[stack + frame.tmp_b] = tb // full_regs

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
			// Preload common operands (a0=ctx, a1=dst, a2=src0, a3=src1) to keep arms tiny!
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem8[ta + shir.ShaderIrOp.src1]
			tb = mem8[ta + shir.ShaderIrOp.op]

			match tb
				when shir.SH_OP_END goto .epilogue
				when shir.SH_OP_MOV_IMM then
					a3 = mem32[ta + shir.ShaderIrOp.imm32]
					a4 = ImmKind.MOV
					invoke _em_imm32
					goto .check_err
				when shir.SH_OP_MOV_REG then
					a3 := a2
					a2 = 0
					a4 = OpRow.MOV_REG
					goto .do_tbl
				when shir.SH_OP_MOV_UNIFORM goto .op_mov_unif
				when shir.SH_OP_MOV_SYS goto .op_mov_sys
				when shir.SH_OP_ADD_U32 then
					a4 = OpRow.IADD
					goto .do_tbl
				when shir.SH_OP_SUB_U32 then
					a4 = OpRow.ISUB
					goto .do_tbl
				when shir.SH_OP_MUL_U32 then
					a4 = OpRow.IMUL
					goto .do_tbl
				when shir.SH_OP_AND_U32 then
					a4 = OpRow.LOP_AND
					goto .do_tbl
				when shir.SH_OP_OR_U32 then
					a4 = OpRow.LOP_OR
					goto .do_tbl
				when shir.SH_OP_XOR_U32 then
					a4 = OpRow.LOP_XOR
					goto .do_tbl
				when shir.SH_OP_SHL_U32_IMM then
					a3 = mem32[ta + shir.ShaderIrOp.imm32]
					a3 = a3 & 31
					a4 = OpRow.SHL_IMM
					goto .do_tbl
				when shir.SH_OP_SHR_U32_IMM then
					a3 = mem32[ta + shir.ShaderIrOp.imm32]
					a3 = a3 & 31
					a4 = OpRow.SHRU_IMM
					goto .do_tbl
				when shir.SH_OP_SHR_S32_IMM then
					a3 = mem32[ta + shir.ShaderIrOp.imm32]
					a3 = a3 & 31
					a4 = OpRow.SHRS_IMM
					goto .do_tbl
				when shir.SH_OP_ADD_U32_IMM then
					a3 = mem32[ta + shir.ShaderIrOp.imm32]
					a4 = ImmKind.IADD
					invoke _em_imm32
					goto .check_err
				when shir.SH_OP_AND_U32_IMM then
					a3 = mem32[ta + shir.ShaderIrOp.imm32]
					a4 = ImmKind.AND
					invoke _em_imm32
					goto .check_err
				when shir.SH_OP_OR_U32_IMM then
					a3 = mem32[ta + shir.ShaderIrOp.imm32]
					a4 = ImmKind.OR
					invoke _em_imm32
					goto .check_err
				when shir.SH_OP_MIN_U32 then
					a4 = OpRow.MIN_U32
					goto .do_tbl
				when shir.SH_OP_MAX_U32 then
					a4 = OpRow.MAX_U32
					goto .do_tbl
				when shir.SH_OP_MIN_S32 then
					a4 = OpRow.MIN_S32
					goto .do_tbl
				when shir.SH_OP_MAX_S32 then
					a4 = OpRow.MAX_S32
					goto .do_tbl
				when shir.SH_OP_FADD then
					a4 = OpRow.FADD
					goto .do_tbl
				when shir.SH_OP_FSUB then
					a4 = OpRow.FSUB
					goto .do_tbl
				when shir.SH_OP_FMUL then
					a4 = OpRow.FMUL
					goto .do_tbl
				when shir.SH_OP_FMIN then
					a4 = OpRow.FMIN
					goto .do_tbl
				when shir.SH_OP_FMAX then
					a4 = OpRow.FMAX
					goto .do_tbl
				when shir.SH_OP_FNEG then
					a3 = mem32[ctx + LowerCtx.rz]
					a4 = OpRow.FNEG
					goto .do_tbl
				when shir.SH_OP_FABS then
					a3 = mem32[ctx + LowerCtx.rz]
					a4 = OpRow.FABS
					goto .do_tbl
				when shir.SH_OP_FSAT then
					a3 = mem32[ctx + LowerCtx.rz]
					a4 = OpRow.FSAT
					goto .do_tbl
				when shir.SH_OP_FMA then
					a4 = mem32[ta + shir.ShaderIrOp.imm32]
					a4 = a4 & 0xff
					a5 = 0
					invoke _em_ffma_prmt
					goto .check_err
				when shir.SH_OP_FNMA then
					a4 = mem32[ta + shir.ShaderIrOp.imm32]
					a4 = a4 & 0xff
					a5 = 1
					invoke _em_ffma_prmt
					goto .check_err
				when shir.SH_OP_FRCP then
					a3 = 4
					a4 = OpRow.MUFU
					goto .do_tbl
				when shir.SH_OP_FRSQ then
					a3 = 5
					a4 = OpRow.MUFU
					goto .do_tbl
				when shir.SH_OP_FLOG2 then
					a3 = 3
					a4 = OpRow.MUFU
					goto .do_tbl
				when shir.SH_OP_FFLOOR then
					a3 := a2
					a2 = 0
					a4 = OpRow.FLOOR
					goto .do_tbl
				when shir.SH_OP_U32_TO_F32 then
					a3 := a2
					a2 = 0
					a4 = OpRow.I2F_U
					goto .do_tbl
				when shir.SH_OP_S32_TO_F32 then
					a3 := a2
					a2 = 0
					a4 = OpRow.I2F_S
					goto .do_tbl
				when shir.SH_OP_F32_TO_U32 then
					a3 := a2
					a2 = 0
					a4 = OpRow.F2I_U
					goto .do_tbl
				when shir.SH_OP_F32_TO_S32 then
					a3 := a2
					a2 = 0
					a4 = OpRow.F2I_S
					goto .do_tbl
				when shir.SH_OP_F16_LO_TO_F32 then
					a3 := a2
					a2 = 0
					a4 = OpRow.F16_LO
					goto .do_tbl
				when shir.SH_OP_F16_HI_TO_F32 then
					a3 := a2
					a2 = 0
					a4 = OpRow.F16_HI
					goto .do_tbl
				when shir.SH_OP_LOAD_SHARED_U32 then
					a3 = 0
					a4 = OpRow.LDS
					goto .do_tbl
				when shir.SH_OP_STORE_SHARED_U32 then
					a1 := a3
					a3 = 0
					a4 = OpRow.STS
					goto .do_tbl
				when shir.SH_OP_BARRIER then
					tb = mem32[ctx + LowerCtx.flags]
					tb = tb | 1
					mem32[ctx + LowerCtx.flags] = tb
					a1 = 0
					a2 = 0
					a3 = 0
					a4 = OpRow.MEMBAR_GL
					invoke _em_tbl
					if rv ~= 0 then
						goto .done
					end
					a0 := ctx
					a1 = 0
					a2 = 0
					a3 = 0
					a4 = OpRow.BAR
					goto .do_tbl
				when shir.SH_OP_SHARED_BYTES then
					tb = mem32[ta + shir.ShaderIrOp.imm32]
					movi @rv, shir.SH_MAX_SHARED_BYTES
					if tb >u rv then
						rv = gt.GPU_ERR_INVALID
						goto .done
					end
					if tb ~= 0 then
						tb = tb + 15
						tb = tb >> 4
					end
					tb = tb & 0xffff
					tb = tb << 8
					ta = mem32[ctx + LowerCtx.flags]
					ta = ta & 0xff
					ta = ta | tb
					mem32[ctx + LowerCtx.flags] = ta
					goto .next_op
				when shir.SH_OP_BARY_F goto .op_bary_f
				when shir.SH_OP_FS_OUT then
					if a1 >=u shir.SH_MRT_MAX then
						rv = gt.GPU_ERR_INVALID
						goto .done
					end
					goto .next_op
				when shir.SH_OP_VS_EXPORT_PRIM_ID goto .next_op
				when shir.SH_OP_DISCARD then
					a1 = 0
					a2 = 0
					a3 = 0
					a4 = OpRow.KIL
					goto .do_tbl
				when shir.SH_OP_LOAD_U32 goto .op_load_u32
				when shir.SH_OP_STORE_U32 goto .op_store_u32
				when shir.SH_OP_ATOMIC_ADD_U32 goto .op_atom_add
				when shir.SH_OP_ATOMIC_ADD_F32 goto .op_atom_add
				when shir.SH_OP_ATOMIC_CAS_U32 goto .op_atom_cas
				when shir.SH_OP_FSQRT goto .op_fsqrt
				when shir.SH_OP_FSIN goto .op_rro_mufu
				when shir.SH_OP_FCOS goto .op_rro_mufu
				when shir.SH_OP_FEXP2 goto .op_rro_mufu
				when shir.SH_OP_FSIN_TURN goto .op_trig_turn
				when shir.SH_OP_FCOS_TURN goto .op_trig_turn
				when shir.SH_OP_FFRACT goto .op_ffract
				when shir.SH_OP_PACK_F16 goto .op_pack_f16
				when shir.SH_OP_CMP goto .op_cmp
				when shir.SH_OP_SELECT goto .op_select
				when shir.SH_OP_IF goto .op_if
				when shir.SH_OP_ELSE goto .op_else
				when shir.SH_OP_ENDIF goto .op_endif
				when shir.SH_OP_WHILE_BEGIN goto .op_while_begin
				when shir.SH_OP_WHILE_COND goto .op_while_cond
				when shir.SH_OP_WHILE_END goto .op_while_end
				when shir.SH_OP_FADD_IMM, shir.SH_OP_FSUB_IMM, shir.SH_OP_FMUL_IMM, shir.SH_OP_FMIN_IMM, shir.SH_OP_FMAX_IMM, shir.SH_OP_FRSUB_IMM, shir.SH_OP_FMAMK, shir.SH_OP_FMAAK goto .op_fp_imm
				when shir.SH_OP_DDX, shir.SH_OP_DDY goto .op_ddxy
				when shir.SH_OP_SAMPLE_TEX2D goto .op_sample_tex2d
				when shir.SH_OP_BFE_U32 goto .op_bfe_u32
				when shir.SH_OP_UNPACK_UNORM4X8_F32 goto .op_unpack_unorm4x8
				when shir.SH_OP_PACK_UNORM4X8_F32 goto .op_pack_unorm4x8
				else
					rv = gt.GPU_ERR_UNSUPPORTED
					goto .done
			end

			.do_tbl:
			invoke _em_tbl
			goto .check_err

			// ---- Composite Lowering Arms ----
			.op_mov_unif:
			if a2 >=u MAX_UNIFS then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end
			a3 := a2
			a3 = a3 << 2
			a3 = a3 + nvr.CB0_UNIF_BASE
			a2 = 0
			a4 = CB_MOV
			invoke _em_cb0
			goto .check_err

			.op_mov_sys:
			if a2 <=u shir.SH_SYS_LOCAL_ID_Z then
				a3 := a2
				a3 = a3 + SR_TID_X
				a2 = 0
				a4 = OpRow.S2R
				goto .do_tbl
			elseif a2 <=u shir.SH_SYS_WG_ID_Z then
				a3 := a2
				a3 = a3 - 3
				a3 = a3 + SR_CTAID_X
				a2 = 0
				a4 = OpRow.S2R
				goto .do_tbl
			elseif a2 <=u shir.SH_SYS_GLOBAL_ID_Z then
				if a2 == shir.SH_SYS_GLOBAL_ID_X then
					ta = mem32[ir + shir.ShaderIr.local_x]
					a3 = SR_CTAID_X
				elseif a2 == shir.SH_SYS_GLOBAL_ID_Y then
					ta = mem32[ir + shir.ShaderIr.local_y]
					a3 = SR_CTAID_X + 1
				else
					ta = mem32[ir + shir.ShaderIr.local_z]
					a3 = SR_CTAID_X + 2
				end
				if ta == 0 then
					ta = 1
				end
				mem64[stack + frame.tmp_a] = ta
				a1 = mem32[ctx + LowerCtx.scr]
				a2 = 0
				a4 = OpRow.S2R
				invoke _em_tbl
				if rv ~= 0 then
					goto .done
				end
				a0 := ctx
				a1 = mem32[ctx + LowerCtx.scr]
				a1 = a1 + 1
				a2 = 0
				a3 = mem64[stack + frame.tmp_a]
				a4 = ImmKind.MOV
				invoke _em_imm32
				if rv ~= 0 then
					goto .done
				end
				a0 := ctx
				a1 = mem32[ctx + LowerCtx.scr]
				a2 := a1
				a3 := a1
				a3 = a3 + 1
				a4 = OpRow.IMUL
				invoke _em_tbl
				if rv ~= 0 then
					goto .done
				end
				ta = mem64[stack + frame.cur_op]
				a3 = mem8[ta + shir.ShaderIrOp.src0]
				a3 = a3 - 6
				a3 = a3 + SR_TID_X
				a0 := ctx
				a1 = mem32[ctx + LowerCtx.scr]
				a1 = a1 + 1
				a2 = 0
				a4 = OpRow.S2R
				invoke _em_tbl
				if rv ~= 0 then
					goto .done
				end
				ta = mem64[stack + frame.cur_op]
				a0 := ctx
				a1 = mem8[ta + shir.ShaderIrOp.dst]
				a2 = mem32[ctx + LowerCtx.scr]
				a3 := a2
				a3 = a3 + 1
				a4 = OpRow.IADD
				goto .do_tbl
			else
				if a2 >=u shir.SH_SYS_COUNT then
					rv = gt.GPU_ERR_INVALID
					goto .done
				end
				a2 = 0
				a3 = 0
				a4 = ImmKind.MOV
				invoke _em_imm32
				goto .check_err
			end

			.op_bary_f:
			// Perspective-correct interpolation: IPA.PASS S0, a[0x7c], RZ -> MUFU.RCP S0, S0 -> IPA.MUL dst, a[0x80+slot*4], S0
			a1 = mem32[ctx + LowerCtx.scr]
			a2 = 0x7c
			a3 = mem32[ctx + LowerCtx.rz]
			a4 = 0
			invoke _em_ipa_tex
			if rv ~= 0 then
				goto .done
			end
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a2 := a1
			a3 = 4 // MUFU.RCP
			a4 = OpRow.MUFU
			invoke _em_tbl
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a2 = a2 + 32
			a2 = a2 << 2
			a3 = mem32[ctx + LowerCtx.scr]
			a4 = 2 // IPA.MUL
			invoke _em_ipa_tex
			goto .check_err

			.op_load_u32:
			if a2 >=u MAX_BUFS then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end
			a1 := a2
			a2 := a3
			invoke _em_buf_addr
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem32[ctx + LowerCtx.scr]
			a3 = 0
			a4 = OpRow.LDG
			goto .do_tbl

			.op_store_u32:
			if a1 >=u MAX_BUFS then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end
			invoke _em_buf_addr
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.src1]
			a2 = mem32[ctx + LowerCtx.scr]
			a3 = 0
			a4 = OpRow.STG
			goto .do_tbl

			.op_atom_add:
			a1 = mem32[ta + shir.ShaderIrOp.imm32]
			if a1 >=u MAX_BUFS then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end
			invoke _em_buf_addr
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			tb = mem8[ta + shir.ShaderIrOp.op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem32[ctx + LowerCtx.scr]
			a3 = mem8[ta + shir.ShaderIrOp.src1]
			if tb == shir.SH_OP_ATOMIC_ADD_U32 then
				a4 = ATOM_ADD_U32
			else
				a4 = ATOM_ADD_F32
			end
			invoke _em_atom
			goto .check_err

			.op_atom_cas:
			a1 = mem32[ta + shir.ShaderIrOp.imm32]
			a1 = a1 >> 8
			a1 = a1 & 0xff
			if a1 >=u MAX_BUFS then
				rv = gt.GPU_ERR_INVALID
				goto .done
			end
			invoke _em_buf_addr
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a1 = a1 + 2
			a2 = 0
			a3 = mem8[ta + shir.ShaderIrOp.src1]
			a4 = OpRow.MOV_REG
			invoke _em_tbl
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a1 = a1 + 3
			a2 = 0
			a3 = mem32[ta + shir.ShaderIrOp.imm32]
			a3 = a3 & 0xff
			a4 = OpRow.MOV_REG
			invoke _em_tbl
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem32[ctx + LowerCtx.scr]
			a3 := a2
			a3 = a3 + 2
			a4 = ATOM_CAS_U32
			invoke _em_atom
			goto .check_err

			.op_rro_mufu:
			// Emit RRO into S0, then MUFU dst, S0, mufu_op (0=COS, 1=SIN, 2=EX2)
			a1 = mem32[ctx + LowerCtx.scr]
			a3 := a2
			a2 = 0
			if tb == shir.SH_OP_FEXP2 then
				a4 = OpRow.RRO_EX2
			else
				a4 = OpRow.RRO_SC
			end
			invoke _em_tbl
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			tb = mem8[ta + shir.ShaderIrOp.op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem32[ctx + LowerCtx.scr]
			if tb == shir.SH_OP_FCOS then
				a3 = 0
			elseif tb == shir.SH_OP_FSIN then
				a3 = 1
			else
				a3 = 2
			end
			a4 = OpRow.MUFU
			goto .do_tbl

			.op_trig_turn:
			// S1 = src0 * 2*pi -> RRO.SINCOS S0, S1 -> MUFU.SIN/COS dst, S0
			a1 = mem32[ctx + LowerCtx.scr]
			a1 = a1 + 1
			a2 = 0
			movi @a3, F32_TWO_PI
			a4 = ImmKind.MOV
			invoke _em_imm32
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a1 = a1 + 1
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 := a1
			a4 = OpRow.FMUL
			invoke _em_tbl
			if rv ~= 0 then
				goto .done
			end
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a2 = 0
			a3 := a1
			a3 = a3 + 1
			a4 = OpRow.RRO_SC
			invoke _em_tbl
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			tb = mem8[ta + shir.ShaderIrOp.op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem32[ctx + LowerCtx.scr]
			if tb == shir.SH_OP_FCOS_TURN then
				a3 = 0
			else
				a3 = 1
			end
			a4 = OpRow.MUFU
			goto .do_tbl

			.op_fsqrt:
			tb = mem32[ctx + LowerCtx.sm]
			if tb >=u 52 then
				a3 = 8
				a4 = OpRow.MUFU
				goto .do_tbl
			end
			// IEEE-754 exact 0.0/-0.0/+inf guarded x * RSQ(x) on SM30/SM35/SM50
			a1 = mem32[ctx + LowerCtx.scr]
			a3 := a2
			a2 = 0
			a4 = OpRow.MOV_REG
			invoke _em_tbl
			if rv ~= 0 then
				goto .done
			end
			a0 := ctx
			a2 = mem32[ctx + LowerCtx.scr]
			a1 := a2
			a1 = a1 + 1
			a3 = 5
			a4 = OpRow.MUFU
			invoke _em_tbl
			if rv ~= 0 then
				goto .done
			end
			a0 := ctx
			a2 = mem32[ctx + LowerCtx.scr]
			a1 := a2
			a1 = a1 + 1
			a3 := a1
			a4 = OpRow.FMUL
			invoke _em_tbl
			if rv ~= 0 then
				goto .done
			end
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
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a1 = a1 + 2
			a2 = 0
			movi @a3, F32_POS_INF
			a4 = ImmKind.MOV
			invoke _em_imm32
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

			.op_ffract:
			a1 = mem32[ctx + LowerCtx.scr]
			a3 := a2
			a2 = 0
			a4 = OpRow.FLOOR
			invoke _em_tbl
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem32[ctx + LowerCtx.scr]
			a4 = OpRow.FSUB
			goto .do_tbl

			.op_pack_f16:
			a1 = mem32[ctx + LowerCtx.scr]
			a3 := a2
			a2 = 0
			a4 = OpRow.F32_F16
			invoke _em_tbl
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a1 = a1 + 1
			a2 = 0
			a3 = mem8[ta + shir.ShaderIrOp.src1]
			a4 = OpRow.F32_F16
			invoke _em_tbl
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem32[ctx + LowerCtx.scr]
			movi @a3, 0x5410
			a4 := a2
			a4 = a4 + 1
			a5 = 2
			invoke _em_ffma_prmt
			goto .check_err

			.op_fp_imm:
			// Shared imm32 -> S0 loader for FADD/FSUB/FMUL/FMIN/FMAX/FRSUB/FMAMK/FMAAK
			a1 = mem32[ctx + LowerCtx.scr]
			a2 = 0
			a3 = mem32[ta + shir.ShaderIrOp.imm32]
			a4 = ImmKind.MOV
			invoke _em_imm32
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			tb = mem8[ta + shir.ShaderIrOp.op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a3 = mem32[ctx + LowerCtx.scr]
			match tb
				when shir.SH_OP_FADD_IMM then
					a4 = OpRow.FADD
					goto .do_tbl
				when shir.SH_OP_FSUB_IMM then
					a4 = OpRow.FSUB
					goto .do_tbl
				when shir.SH_OP_FMUL_IMM then
					a4 = OpRow.FMUL
					goto .do_tbl
				when shir.SH_OP_FMIN_IMM then
					a4 = OpRow.FMIN
					goto .do_tbl
				when shir.SH_OP_FMAX_IMM then
					a4 = OpRow.FMAX
					goto .do_tbl
				when shir.SH_OP_FRSUB_IMM then
					a3 := a2
					a2 = mem32[ctx + LowerCtx.scr]
					a4 = OpRow.FSUB
					goto .do_tbl
				when shir.SH_OP_FMAMK then
					a4 = mem8[ta + shir.ShaderIrOp.src1]
					a5 = 0
					invoke _em_ffma_prmt
					goto .check_err
				else
					// FMAAK
					a4 := a3
					a3 = mem8[ta + shir.ShaderIrOp.src1]
					a5 = 0
					invoke _em_ffma_prmt
					goto .check_err
			end

			.op_cmp:
			tb = mem32[ta + shir.ShaderIrOp.imm32]
			a4 := tb
			a4 = a4 & 0xff
			a5 := tb
			a5 = a5 >> 8
			a5 = a5 & 0xff
			a1 = PRED_P0
			invoke _em_cmp_pred
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem32[ctx + LowerCtx.rz]
			a3 = 1
			a4 = PRED_P0 | 8
			a5 = 1
			invoke _em_sel
			goto .check_err

			.op_select:
			a1 = PRED_P0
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

			// ---- Structured CRS Control Flow ----
			.op_if:
			tb = mem32[ctx + LowerCtx.cf_sp]
			if tb >=u CF_MAX then
				rv = gt.GPU_ERR_UNSUPPORTED
				goto .done
			end
			a1 = REL_SSY
			a2 = PRED_PT
			invoke _em_rel_ctl
			if rv <s 0 then
				goto .done
			end
			mem64[stack + frame.tmp_a] = rv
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
			a0 := ctx
			a1 = REL_BRA
			a2 = PRED_P0 | 8
			invoke _em_rel_ctl
			if rv <s 0 then
				goto .done
			end
			a1 := rv
			ta = mem32[ctx + LowerCtx.cf_sp]
			tb := ta
			tb = tb << 4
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
			a1 = 0
			a2 = 0
			a3 = 0
			a4 = OpRow.SYNC
			invoke _em_tbl
			if rv ~= 0 then
				goto .done
			end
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
			mem64[stack + frame.tmp_a] = tb
			ta = mem32[tb + CfEntry.kind]
			if ta == CF_IF then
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
			a0 := ctx
			a1 = 0
			a2 = 0
			a3 = 0
			a4 = OpRow.SYNC
			invoke _em_tbl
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
			a1 = REL_PBK
			a2 = PRED_PT
			invoke _em_rel_ctl
			if rv <s 0 then
				goto .done
			end
			mem64[stack + frame.tmp_a] = rv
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
			mem32[a0 + CfEntry.hdr_off] = a1
			ta = ta + 1
			mem32[ctx + LowerCtx.cf_sp] = ta
			tb = mem32[ctx + LowerCtx.max_cf]
			if ta >u tb then
				mem32[ctx + LowerCtx.max_cf] = ta
			end
			goto .next_op

			.op_while_cond:
			tb = mem32[ta + shir.ShaderIrOp.imm32]
			a4 := tb
			a4 = a4 & 0xff
			a5 := tb
			a5 = a5 >> 8
			a5 = a5 & 0xff
			a1 = PRED_P0
			invoke _em_cmp_pred
			if rv ~= 0 then
				goto .done
			end
			a0 := ctx
			a1 = 0
			a2 = 0
			a3 = 0
			a4 = OpRow.BRK_NP0
			goto .do_tbl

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
			a0 := ctx
			invoke _next_ip
			a2 := rv
			tb = mem64[stack + frame.tmp_a]
			a1 = mem32[tb + CfEntry.ssy_off]
			a0 := ctx
			invoke _patch_rel
			goto .check_err

			// ---- G3 Pixel / Bitfield & Quad Derivatives ----
			.op_bfe_u32:
			a1 = mem32[ctx + LowerCtx.scr]
			a3 = mem32[ta + shir.ShaderIrOp.imm32]
			a3 = a3 & 31
			a4 = OpRow.SHRU_IMM
			invoke _em_tbl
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
			a4 = ImmKind.AND
			invoke _em_imm32
			goto .check_err

			.op_unpack_unorm4x8:
			a1 = mem32[ctx + LowerCtx.scr]
			a3 = mem32[ta + shir.ShaderIrOp.imm32]
			a3 = a3 & 3
			a3 = a3 << 3
			a4 = OpRow.SHRU_IMM
			invoke _em_tbl
			if rv ~= 0 then
				goto .done
			end
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a2 := a1
			a3 = 0xff
			a4 = ImmKind.AND
			invoke _em_imm32
			if rv ~= 0 then
				goto .done
			end
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a2 = 0
			a3 := a1
			a4 = OpRow.I2F_U
			invoke _em_tbl
			if rv ~= 0 then
				goto .done
			end
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a1 = a1 + 1
			a2 = 0
			movi @a3, F32_INV_255
			a4 = ImmKind.MOV
			invoke _em_imm32
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a1 = mem8[ta + shir.ShaderIrOp.dst]
			a2 = mem32[ctx + LowerCtx.scr]
			a3 := a2
			a3 = a3 + 1
			a4 = OpRow.FMUL
			goto .do_tbl

			.op_pack_unorm4x8:
			a1 = mem32[ctx + LowerCtx.scr]
			a1 = a1 + 1
			a2 = 0
			a3 = 0
			a4 = ImmKind.MOV
			invoke _em_imm32
			if rv ~= 0 then
				goto .done
			end
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a1 = a1 + 2
			a2 = 0
			movi @a3, F32_255
			a4 = ImmKind.MOV
			invoke _em_imm32
			if rv ~= 0 then
				goto .done
			end
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a1 = a1 + 3
			a2 = 0
			movi @a3, 0x3f000000
			a4 = ImmKind.MOV
			invoke _em_imm32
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
				a2 = 0
				a3 = mem32[ctx + LowerCtx.scr]
				a3 = a3 + 1
				a4 = OpRow.MOV_REG
				goto .do_tbl
			end
			tb = mem64[stack + frame.cur_op]
			a2 = mem8[tb + shir.ShaderIrOp.src0]
			a2 = a2 + ta
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a3 = mem32[ctx + LowerCtx.rz]
			a4 = OpRow.FSAT
			invoke _em_tbl
			if rv ~= 0 then
				goto .done
			end
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a2 := a1
			a3 := a1
			a3 = a3 + 2
			a4 := a1
			a4 = a4 + 3
			a5 = 0
			invoke _em_ffma_prmt
			if rv ~= 0 then
				goto .done
			end
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a2 = 0
			a3 := a1
			a4 = OpRow.F2I_U
			invoke _em_tbl
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.tmp_a]
			if ta ~= 0 then
				a3 := ta
				a3 = a3 << 3
				a0 := ctx
				a1 = mem32[ctx + LowerCtx.scr]
				a2 := a1
				a4 = OpRow.SHL_IMM
				invoke _em_tbl
				if rv ~= 0 then
					goto .done
				end
			end
			a0 := ctx
			a2 = mem32[ctx + LowerCtx.scr]
			a1 := a2
			a1 = a1 + 1
			a3 := a1
			a4 = OpRow.LOP_OR
			invoke _em_tbl
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.tmp_a]
			ta = ta + 1
			mem64[stack + frame.tmp_a] = ta
			goto .pu_loop

			.op_ddxy:
			// Shared DDX (lane=1) / DDY (lane=2) across all 4 lanes of a 2x2 quad
			if tb == shir.SH_OP_DDX then
				a3 = 1
			else
				a3 = 2
			end
			mem64[stack + frame.tmp_a] = a3
			a1 = mem32[ctx + LowerCtx.scr]
			a4 = OpRow.SHFL_BFLY
			invoke _em_tbl
			if rv ~= 0 then
				goto .done
			end
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a1 = a1 + 1
			a2 = 0
			a3 = SR_LANEID
			a4 = OpRow.S2R
			invoke _em_tbl
			if rv ~= 0 then
				goto .done
			end
			a0 := ctx
			a1 = mem32[ctx + LowerCtx.scr]
			a1 = a1 + 1
			a2 := a1
			a3 = mem64[stack + frame.tmp_a]
			a4 = ImmKind.AND
			invoke _em_imm32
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
			a4 = OpRow.FSUB
			invoke _em_tbl
			if rv ~= 0 then
				goto .done
			end
			ta = mem64[stack + frame.cur_op]
			a0 := ctx
			a3 = mem32[ctx + LowerCtx.scr]
			a1 := a3
			a1 = a1 + 3
			a2 = mem8[ta + shir.ShaderIrOp.src0]
			a4 = OpRow.FSUB
			invoke _em_tbl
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
			mem64[stack + frame.tmp_a] = tb
			tb = mem32[ctx + LowerCtx.isa]
			if tb ~= ISA_SM50 then
				a1 = mem32[ctx + LowerCtx.scr]
				a2 = 0
				a3 = mem64[stack + frame.tmp_a]
				a4 = CB_MOV
				invoke _em_cb0
				if rv ~= 0 then
					goto .done
				end
				ta = mem64[stack + frame.cur_op]
				a0 := ctx
				a1 = mem32[ctx + LowerCtx.scr]
				a1 = a1 + 1
				a2 = 0
				a3 = mem8[ta + shir.ShaderIrOp.src0]
				a4 = OpRow.MOV_REG
				invoke _em_tbl
				if rv ~= 0 then
					goto .done
				end
				ta = mem64[stack + frame.cur_op]
				a0 := ctx
				a1 = mem32[ctx + LowerCtx.scr]
				a1 = a1 + 2
				a2 = 0
				a3 = mem8[ta + shir.ShaderIrOp.src1]
				a4 = OpRow.MOV_REG
				invoke _em_tbl
				if rv ~= 0 then
					goto .done
				end
				a0 := ctx
				a1 = mem32[ctx + LowerCtx.scr]
				a1 = a1 + 3
				a2 = 0
				a3 = mem32[ctx + LowerCtx.rz]
				a4 = OpRow.MOV_REG
				invoke _em_tbl
				if rv ~= 0 then
					goto .done
				end
				a3 = 0
			else
				a1 = mem32[ctx + LowerCtx.scr]
				a3 := a2
				a2 = 0
				a4 = OpRow.MOV_REG
				invoke _em_tbl
				if rv ~= 0 then
					goto .done
				end
				ta = mem64[stack + frame.cur_op]
				a0 := ctx
				a1 = mem32[ctx + LowerCtx.scr]
				a1 = a1 + 1
				a2 = 0
				a3 = mem8[ta + shir.ShaderIrOp.src1]
				a4 = OpRow.MOV_REG
				invoke _em_tbl
				if rv ~= 0 then
					goto .done
				end
				a0 := ctx
				a1 = mem32[ctx + LowerCtx.scr]
				a1 = a1 + 2
				a2 = 0
				a3 = mem64[stack + frame.tmp_a]
				a4 = CB_MOV
				invoke _em_cb0
				if rv ~= 0 then
					goto .done
				end
				a3 = mem32[ctx + LowerCtx.scr]
				a3 = a3 + 2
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
			a4 = 1
			invoke _em_ipa_tex
			if rv ~= 0 then
				goto .done
			end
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
				a2 = 0
				a3 = mem32[ctx + LowerCtx.scr]
				a3 = a3 + tb
				a0 := ctx
				a4 = OpRow.MOV_REG
				invoke _em_tbl
				if rv ~= 0 then
					goto .done
				end
				tb = mem64[stack + frame.tmp_a]
				tb = tb + 1
				mem64[stack + frame.tmp_a] = tb
				goto .tex_cp
			end
			goto .next_op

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
			a0 := ctx
			a1 = 0
			a2 = 0
			a3 = 0
			a4 = OpRow.EXIT
			invoke _em_tbl
			if rv ~= 0 then
				goto .done
			end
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
			.pad_loop:
			ta = mem64[ctx + LowerCtx.pos]
			tb := ta
			tb = tb & 127
			if tb == 0 then
				goto .pad_done
			end
			a0 := ctx
			a1 = 0
			a2 = 0
			a3 = 0
			a4 = OpRow.NOP
			invoke _em_tbl
			if rv ~= 0 then
				goto .done
			end
			goto .pad_loop
			.pad_done:

			ta = mem64[stack + frame.out_art]
			if ta ~= 0 then
				tb = mem64[ctx + LowerCtx.pos]
				mem64[ta + shir.ShaderArtifact.code_bytes] = tb
				tb = tb >> 3
				mem32[ta + shir.ShaderArtifact.instr_units] = tb
				tb = mem64[stack + frame.tmp_b]
				if tb <u 4 then
					tb = 4
				end
				mem32[ta + shir.ShaderArtifact.full_regs] = tb
				tb = nvr.CB0_SIZE >> 4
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

// ============================================================================
// Compact 3-ISA Opcode Table (45 rows x 32 bytes = 1440 bytes in R+X text)
// Row format: sm30_lo, sm30_hi, sm35_lo, sm35_hi, sm50_lo, sm50_hi, sched_kind, 0
// ============================================================================
align 8
_op_tbl:
	dword 0x00001de4, 0x40000000, 0x001c3c02, 0x85800000, 0x00070f00, 0x50b00000, SchedKind.ALU, 0 // 0: NOP
	dword 0x00001de7, 0x80000000, 0x001c003c, 0x18000000, 0x0007000f, 0xe3000000, SchedKind.CTRL, 0 // 1: EXIT
	dword 0x00001df4, 0x40000000, 0x005c3c02, 0x85800000, 0x0007000f, 0xf0f80000, SchedKind.SYNC, 0 // 2: SYNC
	dword 0x000021e7, 0xa8000000, 0x0020003c, 0x1a000000, 0x0008000f, 0xe3400000, SchedKind.CTRL, 0 // 3: BRK_NP0
	dword 0xfff01c04, 0x50ee0000, 0x7f9ffc02, 0x85401c00, 0x0007ff00, 0xf0a80380, SchedKind.BAR, 0 // 4: BAR
	dword 0x00001de6, 0xf0000000, 0x001c0002, 0x77000000, 0x00070f00, 0x50b00000, SchedKind.TEXBAR, 0 // 5: TEXBAR0
	dword 0x00001c04, 0x2c000000, 0x001c0002, 0x86400000, 0x00070000, 0xf0c80000, SchedKind.VAR_W, 0 // 6: S2R
	dword 0x00001de4, 0x28000000, 0x001c0002, 0xe4c03c00, 0x00070000, 0x5c980780, SchedKind.ALU, 0 // 7: MOV_REG
	dword 0x00001c03, 0x48000000, 0x001c0002, 0xe0800000, 0x00070000, 0x5c100000, SchedKind.ALU, 0 // 8: IADD
	dword 0x00001d03, 0x48000000, 0x001c0002, 0xe0880000, 0x00070000, 0x5c110000, SchedKind.ALU, 0 // 9: ISUB
	dword 0x00001c03, 0x50000000, 0x001c0002, 0xe1c00000, 0x00070000, 0x5c380000, SchedKind.VAR_W, 0 // 10: IMUL
	dword 0x00001c03, 0x68000000, 0x001c0002, 0xe2000000, 0x00070000, 0x5c470000, SchedKind.ALU, 0 // 11: LOP_AND
	dword 0x00001c43, 0x68000000, 0x001c0002, 0xe2001000, 0x00070000, 0x5c470200, SchedKind.ALU, 0 // 12: LOP_OR
	dword 0x00001c83, 0x68000000, 0x001c0002, 0xe2002000, 0x00070000, 0x5c470400, SchedKind.ALU, 0 // 13: LOP_XOR
	dword 0x00001e03, 0x6000c000, 0x001c0001, 0xc2400400, 0x00070000, 0x38480080, SchedKind.ALU, 0 // 14: SHL_IMM
	dword 0x00001e03, 0x5800c000, 0x001c0001, 0xc1400400, 0x00070000, 0x38280080, SchedKind.ALU, 0 // 15: SHRU_IMM
	dword 0x00001e23, 0x5800c000, 0x001c0001, 0xc1480400, 0x00070000, 0x38290080, SchedKind.ALU, 0 // 16: SHRS_IMM
	dword 0x00001c03, 0x080e0000, 0x001c0002, 0xe1001c00, 0x00070000, 0x5c200380, SchedKind.ALU, 0 // 17: MIN_U32
	dword 0x00001c03, 0x081e0000, 0x001c0002, 0xe1003c00, 0x00070000, 0x5c200780, SchedKind.ALU, 0 // 18: MAX_U32
	dword 0x00001c23, 0x080e0000, 0x001c0002, 0xe1081c00, 0x00070000, 0x5c210380, SchedKind.ALU, 0 // 19: MIN_S32
	dword 0x00001c23, 0x081e0000, 0x001c0002, 0xe1083c00, 0x00070000, 0x5c210780, SchedKind.ALU, 0 // 20: MAX_S32
	dword 0x00001c00, 0x50000000, 0x001c0002, 0xe2c00000, 0x00070000, 0x5c580000, SchedKind.ALU, 0 // 21: FADD
	dword 0x00001d00, 0x50000000, 0x001c0002, 0xe2c10000, 0x00070000, 0x5c582000, SchedKind.ALU, 0 // 22: FSUB
	dword 0x00001f00, 0x50000000, 0x001c0002, 0xe2c90000, 0x00070000, 0x5c592000, SchedKind.ALU, 0 // 23: FNEG
	dword 0x00001c80, 0x50000000, 0x001c0002, 0xe2c20000, 0x00070000, 0x5c584000, SchedKind.ALU, 0 // 24: FABS
	dword 0x00001c00, 0x50020000, 0x001c0002, 0xe2e00000, 0x00070000, 0x5c5c0000, SchedKind.ALU, 0 // 25: FSAT
	dword 0x00001c00, 0x58000000, 0x001c0002, 0xe3400000, 0x00070000, 0x5c680000, SchedKind.ALU, 0 // 26: FMUL
	dword 0x00001c00, 0x080e0000, 0x001c0002, 0xe3001c00, 0x00070000, 0x5c600380, SchedKind.ALU, 0 // 27: FMIN
	dword 0x00001c00, 0x081e0000, 0x001c0002, 0xe3003c00, 0x00070000, 0x5c600780, SchedKind.ALU, 0 // 28: FMAX
	dword 0x00001c00, 0x60000000, 0x001c0002, 0xe4800000, 0x00070000, 0x5c900000, SchedKind.VAR_W, 0 // 29: RRO_SC
	dword 0x00001c20, 0x60000000, 0x001c0002, 0xe4800400, 0x00070000, 0x5c900080, SchedKind.VAR_W, 0 // 30: RRO_EX2
	dword 0x00001c00, 0xc8000000, 0x001c0002, 0x84000000, 0x00070000, 0x50800000, SchedKind.VAR_W, 0 // 31: MUFU
	dword 0x01201c84, 0x10020000, 0x001c2802, 0xe5402400, 0x00070a00, 0x5ca80480, SchedKind.VAR_W, 0 // 32: CVT_FLOOR
	dword 0x01201c04, 0x18000000, 0x001c2802, 0xe5c00000, 0x00070a00, 0x5cb80000, SchedKind.VAR_W, 0 // 33: CVT_I2F_U
	dword 0x01201e04, 0x18000000, 0x001ca802, 0xe5c00000, 0x00072a00, 0x5cb80000, SchedKind.VAR_W, 0 // 34: CVT_I2F_S
	dword 0x01201c04, 0x14060000, 0x001c2802, 0xe5800c00, 0x00070a00, 0x5cb00180, SchedKind.VAR_W, 0 // 35: CVT_F2I_U
	dword 0x01201c84, 0x14060000, 0x001c6802, 0xe5800c00, 0x00071a00, 0x5cb00180, SchedKind.VAR_W, 0 // 36: CVT_F2I_S
	dword 0x00a01c04, 0x10000000, 0x001c1802, 0xe5400000, 0x00070600, 0x5ca80000, SchedKind.VAR_W, 0 // 37: CVT_F16_LO
	dword 0x00a01c04, 0x11000000, 0x001c1802, 0xe5401000, 0x00070600, 0x5ca80200, SchedKind.VAR_W, 0 // 38: CVT_F16_HI
	dword 0x01101c04, 0x10000000, 0x001c2402, 0xe5400000, 0x00070900, 0x5ca80000, SchedKind.VAR_W, 0 // 39: CVT_F32_F16
	dword 0x00001d85, 0x84000000, 0x001c0000, 0xcc800000, 0x00070000, 0xeed42000, SchedKind.VAR_RW, 0 // 40: LDG (.CG on Kepler)
	dword 0x00001d85, 0x94000000, 0x001c0000, 0xec800000, 0x00070000, 0xeedc2000, SchedKind.VAR_R, 0 // 41: STG (.CG on Kepler)
	dword 0x00001c85, 0xc1000000, 0x001c0002, 0x7a600000, 0x00070000, 0xef4c0000, SchedKind.VAR_RW, 0 // 42: LDS
	dword 0x00001c85, 0xc9000000, 0x001c0002, 0x7ae00000, 0x00070000, 0xef5c0000, SchedKind.VAR_R, 0 // 43: STS
	dword 0x00001f65, 0x8df00c00, 0x801c0002, 0x78bb8067, 0xf0070000, 0xef17700c, SchedKind.VAR_W, 0 // 44: SHFL_BFLY
	dword 0x00001c25, 0xe0000000, 0x001c0402, 0x7cc00000, 0x00070100, 0xef980000, SchedKind.VAR_RW, 0 // 45: MEMBAR.GL
	dword 0x00001de7, 0x98000000, 0x001c003c, 0x19800000, 0x0007000f, 0xe3300000, SchedKind.CTRL, 0 // 46: KIL
end
