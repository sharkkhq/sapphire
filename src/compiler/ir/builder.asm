// src/compiler/ir/builder.asm — Shared Typed CFG & Direct Machine Statement Builder
// Freestanding, 0-byte import/include when uncalled, 6-ABI pin-safe
// (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Reuses std/ir/semir.asm vocabulary and feeds Sapphire's ST_STMTS directly without re-lexing.
// Regions: text

module_version 1, 0, 0

import "std/ir/semir.asm" as semir
import "src/state.asm" as st

// ============================================================================
// Re-exported Canonical SemIR Vocabulary (from std/ir/semir.asm)
// ============================================================================

IR_ARCH_NONE     = semir.ArchId.NONE
IR_ARCH_X86_64   = semir.ArchId.X86_64
IR_ARCH_AARCH64  = semir.ArchId.AARCH64
IR_ABI_NONE      = semir.AbiId.NONE
IR_ROLE_NONE     = semir.RegRole.NONE
IR_CF_NONE       = semir.CfKind.NONE
IR_CF_CALL       = semir.CfKind.CALL
IR_COND_NONE     = semir.CondKind.NONE
IR_MEM_READ      = semir.MEM_READ
IR_MEM_WRITE     = semir.MEM_WRITE
IR_MEM_STACK_REL = semir.MEM_STACK_REL

// ============================================================================
// IR Flags, Spill Reasons & Frame Record Offsets
// ============================================================================

// IrInst.flags bitmask
IRIF_SIGNED       = 1
IRIF_VOLATILE     = 2
IRIF_TRAP         = 4
IRIF_ALIAS_MAY    = 8
IRIF_ALIAS_NO     = 16
IRIF_READS_FLAGS  = 32
IRIF_WRITES_FLAGS = 64
IRIF_FIXED_REG    = 128
IRIF_EXACT_BARR   = 256
IRIF_PARALLEL_CPY = 512
IRIF_MEM_ORDER_SH = 10 // 3 bits (10..12) encoding IrMemOrder

// IrBlock.flags bitmask
IRBF_ENTRY       = 1
IRBF_EXIT        = 2
IRBF_LOOP_HEADER = 4
IRBF_COLD        = 8
IRBF_EXACT_ASM   = 16
IRBF_TRAP_EXIT   = 32

// IrFunc.flags bitmask
IRFF_LEAF        = 1
IRFF_HAS_CALLS   = 2
IRFF_HAS_TRAPS   = 4
IRFF_HAS_FLAGS   = 8
IRFF_HAS_EXACT   = 16
IRFF_HAS_PAIR    = 32
IRFF_HAS_VECS    = 64
IRFF_VERIFIED    = 128
IRFF_ALLOCATED   = 256

// IrCostFact.flags bitmask
IRCF_HAS_CONTRACT = 1
IRCF_HAS_FRAME    = 2
IRCF_LEAF         = 4
IRCF_ZERO_SPILL   = 8

// IrVal.flags bitmask
IRVF_SIGNED        = 1
IRVF_FLOAT         = 2
IRVF_VEC           = 4
IRVF_PARAM         = 8
IRVF_RET           = 16
IRVF_ADDR_TAKEN    = 32
IRVF_PINNED        = 64
IRVF_MUTABLE       = 128
IRVF_CROSSES_CALL  = 256
IRVF_CROSSES_EXACT = 512
IRVF_STACK_ARG     = 1024
IRVF_DEAD          = 2048

// IrCallEffect bitmask (IrFunc.call_effects / IrRegPlan.call_effects)
IRCE_NONE          = 0
IRCE_READS         = 1
IRCE_WRITES        = 2
IRCE_ALLOC         = 4
IRCE_SYSCALL       = 8
IRCE_EXACT_BARRIER = 16
IRCE_TRAPS         = 32

enum IrMemOrder
	NONE    = 0
	RELAXED = 1
	ACQUIRE = 2
	RELEASE = 3
	ACQ_REL = 4
	SEQ_CST = 5
end

enum IrRegClass
	NONE = 0
	GP   = 1
	FP   = 2
	VEC  = 3
end

enum IrVerifyErrCode
	OK            = 0
	NO_ENTRY      = 1
	BAD_SUCC      = 2
	BAD_PRED      = 3
	UNDEF_VAL     = 4
	BAD_DEF       = 5
	TYPE_MISMATCH = 6
	BAD_WIDTH     = 7
	NO_EXIT       = 8
	BAD_ORIGIN    = 9
	PIN_CLOBBER   = 10
	BAD_BLOCK_ARG = 11
	BAD_MEM_ORDER = 12
	EMPTY_FUNC    = 13
end

enum IrSpillReason
	NONE               = 0
	FRAME_LOCALS       = 1
	CALLEE_SAVES       = 2
	LIVE_PRESSURE      = 3
	ADDRESS_TAKEN      = 4
	EXACT_BARRIER      = 5
	FIXED_REG_CONFLICT = 6
	CALL_CLOBBER       = 7
	ABI_STACK_ARG      = 8
end

// Mirror of debug_info.RecFrame layout stored in State.ST_FRAMES_BUF (88 bytes)
_RF_FID     = 0
_RF_MOD     = 8
_RF_SCOPE   = 16
_RF_FILE    = 24
_RF_LINE    = 32
_RF_FRSZ    = 40
_RF_LOCSZ   = 48
_RF_SAVAREA = 56
_RF_SAVBASE = 64
_RF_GPMASK  = 72
_RF_VECMASK = 80
_RF_SIZE    = 88

_DEFAULT_SYM_CAP  = 131072
_DEFAULT_STMT_CAP = 262144

// ============================================================================
// Structured Typed IR, Provenance & Cost Fact Records
// ============================================================================

// Source & expansion provenance record (32 bytes)
struct IrOrigin, layout=c
	file:     u64
	line:     u64
	col:      u32
	stmt_idx: u32
	exp_id:   u32
	mod_idx:  u32
end
assert IrOrigin.SIZE == 32

// Typed CFG machine instruction with lifetimes, aliasing, memory & fixed-reg constraints (64 bytes)
struct IrInst, layout=c
	imm:         u64
	origin_idx:  u32
	block_id:    u32
	op:          u16 // semir.IrOp
	width:       u16 // bit width: 8, 16, 32, 64, 128
	flags:       u16 // IRIF_*
	mem_flags:   u8  // semir.MEM_* (MEM_READ, MEM_WRITE, MEM_STACK_REL, ...)
	cf_kind:     u8  // semir.CfKind
	cond_kind:   u8  // semir.CondKind
	fixed_dst:   u8  // semir.RegRole (0 = unconstrained)
	fixed_src0:  u8  // semir.RegRole (0 = unconstrained)
	fixed_src1:  u8  // semir.RegRole (0 = unconstrained)
	dst:         i32 // SSA value id (-1 none)
	src0:        i32
	src1:        i32
	src2:        i32
	live_start:  u32 // first inst index in value lifetime
	live_end:    u32 // last inst index in value lifetime
	alias_group: u32 // memory alias class (0 = unknown/may-alias-all)
	target_sym:  i32 // target symbol or block id (-1 none)
	aux:         u32 // false-branch block id or call arg count
end
assert IrInst.SIZE == 64

// Basic block descriptor in a typed CFG (48 bytes)
struct IrBlock, layout=c
	id:           u32
	flags:        u32 // IRBF_*
	first_inst:   u32
	inst_count:   u32
	succ0:        i32 // fallthrough / true successor (-1 none)
	succ1:        i32 // branch / false successor (-1 none)
	pred_count:   u32
	loop_depth:   u32
	label_sym:    i64 // Sapphire symbol index (-1 none)
	live_in_mask: u64 // canonical semir.RegRole live-in bitmask
end
assert IrBlock.SIZE == 48

// Typed SSA / virtual value descriptor (64 bytes)
struct IrVal, layout=c
	id:         u32
	reg_class:  u8  // IrRegClass
	fixed_role: u8  // semir.RegRole (0 = unconstrained)
	width:      u16 // bit width: 8, 16, 32, 64, 128, 256
	flags:      u32 // IRVF_*
	home_reg:   i32 // allocated physical register (-1 = none/spilled)
	spill_slot: i32 // planned stack byte offset (-1 = none)
	def_block:  i32 // defining block id (-1 = entry param)
	def_inst:   i32 // defining inst index (-1 = entry param)
	first_use:  i32 // first inst index (-1 = unused)
	last_use:   i32 // last inst index (-1 = unused)
	origin_idx: u32 // IrOrigin index
	type_id:    u32 // source type id (0 = untyped/machine)
	reserved:   u32
	reserved2:  u32
	name_ptr:   u64 // optional source identifier C-string (0 if temp)
end
assert IrVal.SIZE == 64

// Explicit block-argument / edge-phi descriptor (32 bytes)
struct IrBlockArg, layout=c
	block_id:   u32 // target block receiving param_val
	pred_block: u32 // predecessor block supplying arg_val
	param_val:  i32 // destination IrVal id in block_id
	arg_val:    i32 // source IrVal id from pred_block
	origin_idx: u32
	flags:      u32
	reserved:   u64
end
assert IrBlockArg.SIZE == 32

// Function-level deterministic register allocation & frame plan (112 bytes)
struct IrRegPlan, layout=c
	frame_bytes:       u32
	locals_bytes:      u32
	spill_bytes:       u32
	spill_count:       u32
	saved_gp_mask:     u64
	saved_vec_mask:    u64
	max_live_gp:       u32
	max_live_fp:       u32
	max_live_vec:      u32
	spill_reason:      u32 // IrSpillReason
	spill_val_id:      i32
	spill_origin_idx:  u32
	flags:             u32
	call_effects:      u32 // IRCE_*
	parallel_copies:   u32
	cyclic_copies:     u32
	pin_mask:          u64
	live_summary_mask: u64
	spill_name:        u64 // C-string of spilled value/local (0 if none)
	spill_op:          u64 // C-string of source op/reason context (0 if none)
	reserved:          u64
end
assert IrRegPlan.SIZE == 112

// Structured IR verification failure diagnostic (48 bytes)
struct IrVerifyError, layout=c
	code:     u32 // IrVerifyErrCode
	stage:    u32 // 1 = ir-verify, 2 = ir-regalloc
	block_id: i32
	inst_idx: i32
	val_id:   i32
	line:     u32
	file:     u64
	msg:      u64
	extra:    u64
end
assert IrVerifyError.SIZE == 48

// Planned cost record stored in State.ST_IR_PLANS for reconciliation with decoded artifacts (112 bytes)
struct IrPlannedCost, layout=c
	mod_idx:        u64
	sym_name:       u64
	planned_stack:  u64
	planned_spills: u64
	planned_saves:  u64
	planned_calls:  u64
	spill_reason:   u32 // IrSpillReason
	max_live_gp:    u16
	max_live_fp:    u16
	max_live_vec:   u16
	flags:          u16
	spill_line:     u32
	spill_file:     u64
	spill_op:       u64
	spill_val_name: u64
	live_summary:   u64
	reserved:       u64
	reserved2:      u64
end
assert IrPlannedCost.SIZE == 112

// Function-level typed CFG container (128 bytes)
struct IrFunc, layout=c
	sym_idx:         i64
	mod_idx:         u64
	arch:            u32 // semir.ArchId
	abi_id:          u32 // semir.AbiId
	blocks:          u64 // *IrBlock
	block_len:       u32
	block_cap:       u32
	insts:           u64 // *IrInst
	inst_len:        u32
	inst_cap:        u32
	origins:         u64 // *IrOrigin
	origin_len:      u32
	origin_cap:      u32
	frame_req_bytes: u32
	flags:           u32 // IRFF_*
	vals:            u64 // *IrVal
	val_len:         u32
	val_cap:         u32
	block_args:      u64 // *IrBlockArg
	barg_len:        u32
	barg_cap:        u32
	call_effects:    u32 // IRCE_*
	reserved:        u32
	alloc_plan:      u64 // *IrRegPlan (0 until allocated)
end
assert IrFunc.SIZE == 128

// Per-routine codegen & frame cost summary (64 bytes)
struct IrCostFact, layout=c
	fn_sym_idx:     u64
	code_bytes:     u64
	stack_peak:     u64
	stack_net:      i64
	insn_count:     u32
	block_count:    u32
	call_count:     u32
	spill_count:    u32
	saved_gp_count: u32
	locals_bytes:   u32
	spill_reason:   u32 // IrSpillReason
	flags:          u32 // IRCF_*
end
assert IrCostFact.SIZE == 64

// ============================================================================
// Portable Contracts (6-ABI Pin-Safe, <= 4 GP Args)
// ============================================================================

contract _cstr_eq
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.ret0, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _popcnt64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.ret0, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _alloc_stmt_slot
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract ir_emit_label
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_max 96
	stack_net 0
end

contract ir_emit_align
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract ir_compute_cost_fact
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
	stack_max 192
	stack_net 0
end

// ============================================================================
// Text Region (0-byte import until caller emits text)
// ============================================================================

region text, align=16

// _cstr_eq(a, b) -> 1 if NUL-terminated strings match, else 0
_cstr_eq:
	do
		let pa @ abi.arg0, pb @ abi.arg1
		let r0 @ abi.ret0, c0 @ abi.t0, c1 @ abi.t1
		if pa == pb then
			r0 = 1
			ret
		end
		if pa == 0 then
			r0 = 0
			ret
		end
		if pb == 0 then
			r0 = 0
			ret
		end
		while pa ~= 0 do
			c0:32 = mem8[pa]
			c1:32 = mem8[pb]
			if c0:32 ~= c1:32 then
				r0 = 0
				ret
			end
			if c0:32 == 0 then
				r0 = 1
				ret
			end
			pa += 1
			pb += 1
		end
		r0 = 0
		ret
	end

// _popcnt64(mask) -> number of set bits in mask
_popcnt64:
	do
		let m @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		t0 = 0
		while m ~= 0 do
			t0 += 1
			t1 = m
			t1 -= 1
			m &= t1
		end
		r0 := t0
		ret
	end

// _alloc_stmt_slot(state_ptr) -> (stmt_ptr, stmt_idx), or (0, -1) if full
_alloc_stmt_slot:
	do
		let stp @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		t0 = mem64[stp + st.ST_ACT_REG]
		if t0 >=s 0 then
			// Append to active region's RG_STMTS
			t1 = mem64[stp + st.ST_REG_LEN]
			if t0 >=u t1 then
				r0 = 0
				r1 = -1
				ret
			end
			a1 = st.RG_SIZE
			a1 *= t0
			t1 = mem64[stp + st.ST_REGIONS]
			if t1 == 0 then
				r0 = 0
				r1 = -1
				ret
			end
			a1 += t1
			t0 = mem64[a1 + st.RG_STMT_LEN]
			t1 = mem64[a1 + st.RG_STMT_CAP]
			if t0 >=u t1 then
				r0 = 0
				r1 = -1
				ret
			end
			a2 = mem64[a1 + st.RG_STMTS]
			if a2 == 0 then
				r0 = 0
				r1 = -1
				ret
			end
			t1 = t0
			t1 += 1
			mem64[a1 + st.RG_STMT_LEN] = t1
			a1 = st.SN_SIZE
			a1 *= t0
			a1 += a2
			r0 = a1
			r1 = t0
			ret
		end
		// Append to flat ST_STMTS
		t0 = mem64[stp + st.ST_STMT_LEN]
		t1 = mem64[stp + st.ST_STMT_CAP]
		if t1 == 0 then
			movi @t1, _DEFAULT_STMT_CAP
		end
		if t0 >=u t1 then
			r0 = 0
			r1 = -1
			ret
		end
		a2 = mem64[stp + st.ST_STMTS]
		if a2 == 0 then
			r0 = 0
			r1 = -1
			ret
		end
		t1 = t0
		t1 += 1
		mem64[stp + st.ST_STMT_LEN] = t1
		a1 = st.SN_SIZE
		a1 *= t0
		a1 += a2
		r0 = a1
		r1 = t0
		ret
	end

// ir_emit_label(state_ptr, name_ptr, name_len, line) -> (stmt_ptr, sym_idx)
// Directly creates a SYM_LABEL and appends a STMT_LABEL to ST_STMTS (or active region) without re-lexing.
ir_emit_label:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let stp @ abi.s0, nptr @ abi.s1, nlen @ abi.s2, line @ abi.s3, sid @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(stmt_p: u64), align 16
			stp = a0
			nptr = a1
			nlen = a2
			line = a3
			if stp == 0 then
				r0 = 0
				r1 = -1
				goto .iel_done
			end
			if nptr == 0 then
				r0 = 0
				r1 = -1
				goto .iel_done
			end
			if nlen == 0 then
				r0 = 0
				r1 = -1
				goto .iel_done
			end
			movi @t0, 0x7fffffff
			if nlen >u t0 then
				r0 = 0
				r1 = -1
				goto .iel_done
			end

			// Validate bump arena [ST_ARENA_CUR..ST_ARENA_END) before mutating state
			a0 = mem64[stp + st.ST_ARENA_CUR]
			a1 = mem64[stp + st.ST_ARENA_END]
			if a0 == 0 then
				r0 = 0
				r1 = -1
				goto .iel_done
			end
			if a0 >=u a1 then
				r0 = 0
				r1 = -1
				goto .iel_done
			end
			t0 = nlen
			t0 += 8
			t0 &= -8
			t1 = a0
			t1 += t0
			if t1 <u a0 then
				r0 = 0
				r1 = -1
				goto .iel_done
			end
			if t1 >u a1 then
				r0 = 0
				r1 = -1
				goto .iel_done
			end

			// Validate Symbol slot availability before mutating state
			t0 = mem64[stp + st.ST_SYM_LEN]
			t1 = mem64[stp + st.ST_SYM_CAP]
			if t1 == 0 then
				movi @t1, _DEFAULT_SYM_CAP
			end
			if t0 >=u t1 then
				r0 = 0
				r1 = -1
				goto .iel_done
			end
			a1 = mem64[stp + st.ST_SYMS]
			if a1 == 0 then
				r0 = 0
				r1 = -1
				goto .iel_done
			end

			// Allocate STMT_LABEL slot BEFORE mutating arena/symbol/scope/org state
			a0 = stp
			invoke _alloc_stmt_slot
			if r0 == 0 then
				r1 = -1
				goto .iel_done
			end
			mem64[stack + frame.stmt_p] = r0

			// Commit NUL-terminated label name into bump arena
			a0 = mem64[stp + st.ST_ARENA_CUR]
			t0 = nlen
			t0 += 8
			t0 &= -8
			t1 = a0
			t1 += t0
			mem64[stp + st.ST_ARENA_CUR] = t1
			a2 = 0
			while a2 <u nlen do
				t0:32 = mem8[nptr + a2]
				mem8[a0 + a2] = t0:32
				a2 += 1
			end
			t0 = 0
			mem8[a0 + nlen] = t0:32
			// Save copied name pointer in nptr
			nptr = a0

			// Commit Symbol slot in ST_SYMS
			sid = mem64[stp + st.ST_SYM_LEN]
			t1 = sid
			t1 += 1
			mem64[stp + st.ST_SYM_LEN] = t1
			a1 = mem64[stp + st.ST_SYMS]
			a0 = st.SM_SIZE
			a0 *= sid
			a0 += a1
			t0 = st.SYM_LABEL
			mem64[a0 + st.SM_KIND] = t0
			mem64[a0 + st.SM_NAME] = nptr
			t0 = mem64[stp + st.ST_CUR_MOD]
			mem64[a0 + st.SM_MOD] = t0
			t1:32 = mem8[nptr]
			if t1:32 == 46 then
				// Local .label preserves enclosing function scope
				t0 = mem64[stp + st.ST_CUR_SCOPE]
			else
				t0 = -1
				mem64[stp + st.ST_CUR_SCOPE] = sid
			end
			mem64[a0 + st.SM_PARENT] = t0
			t0 = mem64[stp + st.ST_CUR_FILE]
			mem64[a0 + st.SM_FILE] = t0
			mem64[a0 + st.SM_LINE] = line
			t0 = mem64[stp + st.ST_PARSE_ORD]
			mem64[a0 + st.SM_ORDER] = t0
			t0 += 1
			mem64[stp + st.ST_PARSE_ORD] = t0
			t0 = 0
			mem64[a0 + st.SM_ADDR] = t0
			mem64[a0 + st.SM_ADDR_DEF] = t0
			mem64[a0 + st.SM_EVAL_ST] = t0
			mem64[a0 + st.SM_CACHE_LO] = t0
			mem64[a0 + st.SM_CACHE_HI] = t0
			mem64[a0 + st.SM_CACHE_FLG] = t0
			mem64[a0 + st.SM_OBJ_META] = t0
			mem64[a0 + st.SM_SYM_SIZE] = t0
			t0 = mem64[stp + st.ST_ACT_REG]
			mem64[a0 + st.SM_REG_IDX] = t0

			// Block org only when emitting outside a region
			if t0 <s 0 then
				t0 = 1
				mem64[stp + st.ST_ORG_BLOCKED] = t0
			end

			// Populate STMT_LABEL fields
			r0 = mem64[stack + frame.stmt_p]
			t0 = st.STMT_LABEL
			mem32[r0 + st.SN_KIND] = t0:32
			t0 = mem64[stp + st.ST_CUR_FILE]
			mem64[r0 + st.SN_FILE] = t0
			mem64[r0 + st.SN_LINE] = line
			t0 = mem64[stp + st.ST_CUR_MOD]
			mem64[r0 + st.SN_MOD] = t0
			t0 = mem64[stp + st.ST_CUR_SCOPE]
			mem64[r0 + st.SN_SCOPE] = t0
			t0 = mem64[stp + st.ST_DIS_BITS]
			if t0 == 0 then
				t0 = 64
			end
			mem16[r0 + st.SN_BITS] = t0:32
			t0 = 0
			mem64[r0 + st.SN_OFFSET] = t0
			mem64[r0 + st.SN_SIZE_B] = t0
			mem64[r0 + st.SN_ARG1] = sid
			mem64[r0 + st.SN_ARG2] = t0
			mem64[r0 + st.SN_ARG3] = t0
			mem64[r0 + st.SN_MECH_CALL] = t0
			mem64[r0 + st.SN_FLAGS] = t0
			t0 = mem64[stp + st.ST_ACT_REG]
			mem64[r0 + st.SN_SRC_REG] = t0
			t0 = mem64[stp + st.ST_ACT_FRAME]
			mem64[r0 + st.SN_FRAME_ID] = t0
			t0 = 1
			mem16[r0 + st.SN_SUGAR] = t0:32
			t0 = mem64[stp + st.ST_CUR_EXP]
			mem64[r0 + st.SN_EXP_ID] = t0
			r1 = sid
			.iel_done:
		end
		ret
	end

// ir_emit_align(state_ptr, align_bytes, line) -> (stmt_ptr, stmt_idx)
// Directly appends a power-of-two STMT_ALIGN (NOP fill) to ST_STMTS (or active region).
ir_emit_align:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let stp @ abi.s0, aln @ abi.s1, line @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			stp = a0
			aln = a1
			line = a2
			if stp == 0 then
				r0 = 0
				r1 = -1
				goto .iea_done
			end
			// Reject 0 or non-power-of-two alignment
			if aln == 0 then
				r0 = 0
				r1 = -1
				goto .iea_done
			end
			t0 = aln
			t0 -= 1
			t1 = aln
			t1 &= t0
			if t1 ~= 0 then
				r0 = 0
				r1 = -1
				goto .iea_done
			end

			a0 = stp
			invoke _alloc_stmt_slot
			if r0 == 0 then
				r1 = -1
				goto .iea_done
			end
			t0 = mem64[stp + st.ST_ACT_REG]
			if t0 <s 0 then
				t0 = 1
				mem64[stp + st.ST_ORG_BLOCKED] = t0
			end
			t0 = st.STMT_ALIGN
			mem32[r0 + st.SN_KIND] = t0:32
			t0 = mem64[stp + st.ST_CUR_FILE]
			mem64[r0 + st.SN_FILE] = t0
			mem64[r0 + st.SN_LINE] = line
			t0 = mem64[stp + st.ST_CUR_MOD]
			mem64[r0 + st.SN_MOD] = t0
			t0 = mem64[stp + st.ST_CUR_SCOPE]
			mem64[r0 + st.SN_SCOPE] = t0
			t0 = mem64[stp + st.ST_DIS_BITS]
			if t0 == 0 then
				t0 = 64
			end
			mem16[r0 + st.SN_BITS] = t0:32
			t0 = 0
			mem64[r0 + st.SN_OFFSET] = t0
			mem64[r0 + st.SN_SIZE_B] = t0
			mem64[r0 + st.SN_ARG1] = aln
			t1 = st.ALIGN_FILL_NOP
			mem64[r0 + st.SN_ARG2] = t1
			mem64[r0 + st.SN_ARG3] = t0
			mem64[r0 + st.SN_MECH_CALL] = t0
			mem64[r0 + st.SN_FLAGS] = t0
			t0 = mem64[stp + st.ST_ACT_REG]
			mem64[r0 + st.SN_SRC_REG] = t0
			t0 = mem64[stp + st.ST_ACT_FRAME]
			mem64[r0 + st.SN_FRAME_ID] = t0
			t0 = 1
			mem16[r0 + st.SN_SUGAR] = t0:32
			t0 = mem64[stp + st.ST_CUR_EXP]
			mem64[r0 + st.SN_EXP_ID] = t0
			.iea_done:
		end
		ret
	end

// ir_compute_cost_fact(state_ptr, fn_sym_idx, out_cost_ptr) -> 1 on success, 0 on invalid input
// Computes exact code_bytes, stack_peak, stack_net, spill_count, saved_gp_count, call_count,
// insn_count, block_count, and spill_reason from ST_STMTS, ST_CONTRACTS, and ST_FRAMES_BUF.
ir_compute_cost_fact:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let stp @ abi.s0, fsid @ abi.s1, outp @ abi.s2, idx @ abi.s3, ptr @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(mod_id: u64, sym_name: u64, code_b: u64, spk: u64, snet: u64, insns: u32, blks: u32, calls: u32, locs: u32, svgp: u32, cflgs: u32, max_fid: u64), align 16
			stp = a0
			fsid = a1
			outp = a2
			if stp == 0 then
				r0 = 0
				goto .icf_done
			end
			if outp == 0 then
				r0 = 0
				goto .icf_done
			end

			// Zero output IrCostFact (64 bytes = 8 qwords)
			t0 = 0
			idx = 0
			while idx <u IrCostFact.SIZE do
				mem64[outp + idx] = t0
				idx += 8
			end

			// Validate fn_sym_idx < ST_SYM_LEN
			t0 = mem64[stp + st.ST_SYM_LEN]
			if fsid >=u t0 then
				r0 = 0
				goto .icf_done
			end
			ptr = mem64[stp + st.ST_SYMS]
			if ptr == 0 then
				r0 = 0
				goto .icf_done
			end
			t0 = st.SM_SIZE
			t0 *= fsid
			ptr += t0
			t0 = mem64[ptr + st.SM_MOD]
			mem64[stack + frame.mod_id] = t0
			t0 = mem64[ptr + st.SM_NAME]
			mem64[stack + frame.sym_name] = t0

			// Initialize accumulators
			t0 = 0
			mem64[stack + frame.code_b] = t0
			mem64[stack + frame.spk] = t0
			mem64[stack + frame.snet] = t0
			mem64[stack + frame.max_fid] = t0
			mem32[stack + frame.insns] = t0:32
			mem32[stack + frame.blks] = t0:32
			mem32[stack + frame.calls] = t0:32
			mem32[stack + frame.locs] = t0:32
			mem32[stack + frame.svgp] = t0:32
			mem32[stack + frame.cflgs] = t0:32

			// 1. Scan active region's RG_STMTS (when ST_ACT_REG >= 0) or flat ST_STMTS
			t0 = mem64[stp + st.ST_ACT_REG]
			if t0 >=s 0 then
				t1 = mem64[stp + st.ST_REG_LEN]
				if t0 >=u t1 then
					r0 = 0
					goto .icf_done
				end
				a0 = mem64[stp + st.ST_REGIONS]
				if a0 == 0 then
					r0 = 0
					goto .icf_done
				end
				t1 = st.RG_SIZE
				t1 *= t0
				a0 += t1
				ptr = mem64[a0 + st.RG_STMTS]
				a3 = mem64[a0 + st.RG_STMT_LEN]
			else
				ptr = mem64[stp + st.ST_STMTS]
				a3 = mem64[stp + st.ST_STMT_LEN]
			end
			if a3 ~= 0 then
				if ptr == 0 then
					r0 = 0
					goto .icf_done
				end
			end
			if ptr ~= 0 then
				idx = 0
				while idx <u a3 do
					t0 = st.SN_SIZE
					t0 *= idx
					a0 = ptr
					a0 += t0
					t1 = mem64[a0 + st.SN_SCOPE]
					if t1 == fsid then
						t0 = mem64[a0 + st.SN_SIZE_B]
						t1 = mem64[stack + frame.code_b]
						t1 += t0
						mem64[stack + frame.code_b] = t1

						t0:32 = mem32[a0 + st.SN_KIND]
						if t0:32 == st.STMT_INSN then
							t1:32 = mem32[stack + frame.insns]
							t1 += 1
							mem32[stack + frame.insns] = t1:32
						elseif t0:32 == st.STMT_LABEL then
							t1:32 = mem32[stack + frame.blks]
							t1 += 1
							mem32[stack + frame.blks] = t1:32
						end

						t0 = mem64[a0 + st.SN_MECH_CALL]
						if t0 ~= 0 then
							t1:32 = mem32[stack + frame.calls]
							t1 += 1
							mem32[stack + frame.calls] = t1:32
						end

						t0 = mem64[a0 + st.SN_FRAME_ID]
						if t0 ~= 0 then
							t1 = mem64[stack + frame.max_fid]
							if t0 >u t1 then
								mem64[stack + frame.max_fid] = t0
							end
						end
					end
					idx += 1
				end
			end

			// 2. Scan ST_FRAMES_BUF for RecFrame entries matching fsid (RF_SCOPE == fsid)
			ptr = mem64[stp + st.ST_FRAMES_BUF]
			a3 = mem64[stp + st.ST_FRAMES_LEN]
			if a3 ~= 0 then
				if ptr == 0 then
					r0 = 0
					goto .icf_done
				end
			end
			if ptr ~= 0 then
				idx = 0
				while idx <u a3 do
					t0 = _RF_SIZE
					t0 *= idx
					a1 = ptr
					a1 += t0
					t1 = mem64[a1 + _RF_SCOPE]
					if t1 == fsid then
						t0:32 = mem32[stack + frame.cflgs]
						t0 |= IRCF_HAS_FRAME
						mem32[stack + frame.cflgs] = t0:32

						t0 = mem64[a1 + _RF_FRSZ]
						t1 = mem64[stack + frame.spk]
						if t0 >u t1 then
							mem64[stack + frame.spk] = t0
						end

						t0 = mem64[a1 + _RF_LOCSZ]
						movi @t1, 0xffffffff
						if t0 >u t1 then
							t0 = t1
						end
						t1:32 = mem32[stack + frame.locs]
						if t0 >u t1 then
							mem32[stack + frame.locs] = t0:32
						end

						a0 = mem64[a1 + _RF_GPMASK]
						invoke _popcnt64
						t1:32 = mem32[stack + frame.svgp]
						if r0 >u t1 then
							mem32[stack + frame.svgp] = r0:32
						end
					end
					idx += 1
				end
			end

			// 3. Scan ST_CONTRACTS for matching (CT_MOD == mod_id && CT_NAME == sym_name)
			ptr = mem64[stp + st.ST_CONTRACTS]
			a3 = mem64[stp + st.ST_CONTRACT_LEN]
			if ptr ~= 0 then
				idx = 0
				while idx <u a3 do
					t0 = st.CT_SIZE
					t0 *= idx
					a2 = ptr
					a2 += t0
					t0 = mem64[a2 + st.CT_MOD]
					t1 = mem64[stack + frame.mod_id]
					if t0 == t1 then
						a0 = mem64[a2 + st.CT_NAME]
						a1 = mem64[stack + frame.sym_name]
						invoke _cstr_eq
						if r0 ~= 0 then
							t0 = st.CT_SIZE
							t0 *= idx
							a2 = ptr
							a2 += t0
							t0:32 = mem32[stack + frame.cflgs]
							t0 |= IRCF_HAS_CONTRACT
							mem32[stack + frame.cflgs] = t0:32

							t0 = mem64[a2 + st.CT_FLAGS]
							t1 = t0
							t1 &= st.CT_FLG_HAS_SNET
							if t1 ~= 0 then
								t1 = mem64[a2 + st.CT_STACK_NET]
								mem64[stack + frame.snet] = t1
							end
							break
						end
					end
					idx += 1
				end
			end

			// 4. Populate IrCostFact
			mem64[outp + IrCostFact.fn_sym_idx] = fsid
			t0 = mem64[stack + frame.code_b]
			mem64[outp + IrCostFact.code_bytes] = t0
			t0 = mem64[stack + frame.spk]
			mem64[outp + IrCostFact.stack_peak] = t0
			t0 = mem64[stack + frame.snet]
			mem64[outp + IrCostFact.stack_net] = t0
			t0:32 = mem32[stack + frame.insns]
			mem32[outp + IrCostFact.insn_count] = t0:32
			t0:32 = mem32[stack + frame.blks]
			if t0:32 == 0 then
				t1:32 = mem32[stack + frame.insns]
				if t1:32 ~= 0 then
					t0 = 1
				end
			end
			mem32[outp + IrCostFact.block_count] = t0:32
			t0:32 = mem32[stack + frame.calls]
			mem32[outp + IrCostFact.call_count] = t0:32
			if t0:32 == 0 then
				t1:32 = mem32[stack + frame.cflgs]
				t1 |= IRCF_LEAF
				mem32[stack + frame.cflgs] = t1:32
			end

			// Deliberate local storage is distinct from spills; spill_count stays 0 without explicit spill provenance
			t0:32 = mem32[stack + frame.locs]
			mem32[outp + IrCostFact.locals_bytes] = t0:32
			t0 = 0
			mem32[outp + IrCostFact.spill_count] = t0:32
			t1:32 = mem32[stack + frame.cflgs]
			t1 |= IRCF_ZERO_SPILL
			mem32[stack + frame.cflgs] = t1:32

			t0:32 = mem32[stack + frame.svgp]
			mem32[outp + IrCostFact.saved_gp_count] = t0:32

			a0 = IrSpillReason.NONE
			mem32[outp + IrCostFact.spill_reason] = a0:32

			t0:32 = mem32[stack + frame.cflgs]
			mem32[outp + IrCostFact.flags] = t0:32
			r0 = 1
			.icf_done:
		end
		ret
	end

end
