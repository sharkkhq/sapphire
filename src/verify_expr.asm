// src/verify_expr.asm — SSA-expression parser and SMT-LIB2 (QF_ABV) emitter
// for the Sapphire formal verification engine. Portable across sysv_x64 and aapcs64.

// ============================================================================
// Structs & AST/Op Constants
// ============================================================================

struct StrBuf
	data: u64
	len:  u64
	cap:  u64
end
assert StrBuf.SIZE == 24

VE_INT      = 1
VE_REG      = 2
VE_MEM      = 3
VE_UNARY    = 4
VE_BINARY   = 5
VE_ITE      = 6
VE_DISJOINT = 7
VE_IN_RANGE = 8

// Unary ops
VU_NEG      = 1
VU_BNOT     = 2
VU_LNOT     = 3
VU_ZEXT8    = 4
VU_ZEXT16   = 5
VU_ZEXT32   = 6
VU_SEXT8    = 7
VU_SEXT16   = 8
VU_SEXT32   = 9
VU_CLZ64    = 10
VU_CTZ64    = 11
VU_POPCNT64 = 12

// Binary ops
VB_ADD         = 1
VB_SUB         = 2
VB_MUL         = 3
VB_UDIV        = 4
VB_SDIV        = 5
VB_UREM        = 6
VB_SREM        = 7
VB_AND         = 8
VB_OR          = 9
VB_XOR         = 10
VB_SHL         = 11
VB_LSHR        = 12
VB_ASHR        = 13
VB_EQ          = 14
VB_NE          = 15
VB_ULT         = 16
VB_ULE         = 17
VB_UGT         = 18
VB_UGE         = 19
VB_SLT         = 20
VB_SLE         = 21
VB_SGT         = 22
VB_SGE         = 23
VB_LAND        = 24
VB_LOR         = 25
VB_IMP         = 26
VB_NO_UADD_OVF = 27
VB_NO_SADD_OVF = 28
VB_NO_UMUL_OVF = 29
VB_NO_SMUL_OVF = 30

struct VExpr
	kind:   u64
	op:     u64
	val:    u64
	is_old: u64
	a:      u64
	b:      u64
	c:      u64
	d:      u64
end
assert VExpr.SIZE == 64

struct EmitEnv
	cur_regs: u64
	old_regs: u64
	cur_mem:  u64
	old_mem:  u64
end
assert EmitEnv.SIZE == 32

struct Binding
	name: u64
	reg: u64
	next: u64
end

struct Parser
	cur:    u64
	mod_idx: u64
	err:    u64
	in_old: u64
	bindings: u64
end
assert Parser.SIZE == 40

// ============================================================================
// Contracts
// ============================================================================

contract sb_init
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract sb_reserve
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract sb_putc
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract sb_puts
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract sb_putn
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract sb_put_u64
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract sb_put_hex64
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract sb_put_reg_ssa
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract sb_put_mem_ssa
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_make_int
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_make_reg
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_make_mem
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_make_unary
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_make_binary
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_make_ite
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_make_in_range
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_make_disjoint
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_skip_ws
	inputs    abi.arg0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_fail
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_ident_start
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_ident_char
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_mem_width
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_try_op
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_expect
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_read_ident
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_parse_number
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_lookup_const
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_parse_ident_atom
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_parse_call
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_parse_primary
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_parse_unary
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_parse_mul
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_parse_add
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_parse_shift
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_parse_bitand
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_parse_bitxor
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_parse_bitor
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_parse_cmp
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_parse_land
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_parse_lor
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_parse_impl
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_parse_list
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract parse_pred
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract parse_region_pair
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract parse_disjoint_quad
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_is_bool
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract emit_smt_bv64
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract emit_smt_bool
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract emit_smt
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract emit_mem_load_bv
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_emit_reg
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_emit_mem
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_emit_select
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_emit_unary_bv
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_emit_binary_bv
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_emit_binary_bool
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_emit_in_range
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_emit_disjoint
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_emit_clz
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_emit_ctz
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _vx_emit_popcnt
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

// ============================================================================
// Static Strings & Tables
// ============================================================================

vexpr_hexdigits: byte "0123456789abcdef", 0

vexpr_s_space:       byte " ", 0
vexpr_s_mem_:        byte "mem_", 0
vexpr_s_lparen:      byte "(", 0
vexpr_s_rparen:      byte ")", 0
vexpr_s_rparen2:     byte "))", 0
vexpr_s_false:       byte "false", 0
vexpr_s_true:        byte "true", 0

vexpr_op_impl:       byte "==>", 0
vexpr_op_lor:        byte "||", 0
vexpr_op_land:       byte "&&", 0
vexpr_op_eq:         byte "==", 0
vexpr_op_ne:         byte "!=", 0
vexpr_op_ne2:        byte "~=", 0
vexpr_op_ult:        byte "<u", 0
vexpr_op_ule:        byte "<=u", 0
vexpr_op_ugt:        byte ">u", 0
vexpr_op_uge:        byte ">=u", 0
vexpr_op_slt:        byte "<s", 0
vexpr_op_sle:        byte "<=s", 0
vexpr_op_sgt:        byte ">s", 0
vexpr_op_sge:        byte ">=s", 0
vexpr_op_bor:        byte "|", 0
vexpr_op_bxor:       byte "^", 0
vexpr_op_band:       byte "&", 0
vexpr_op_shl:        byte "<<", 0
vexpr_op_shr:        byte ">>", 0
vexpr_op_shru:       byte ">>u", 0
vexpr_op_shrs:       byte ">>s", 0
vexpr_op_add:        byte "+", 0
vexpr_op_sub:        byte "-", 0
vexpr_op_mul:        byte "*", 0
vexpr_op_neg:        byte "-", 0
vexpr_op_bnot:       byte "~", 0
vexpr_op_lnot:       byte "!", 0

vexpr_kw_old:        byte "old", 0
vexpr_kw_true:       byte "true", 0
vexpr_kw_false:      byte "false", 0
vexpr_kw_xzr:        byte "xzr", 0
vexpr_kw_wzr:        byte "wzr", 0
vexpr_kw_sp:         byte "sp", 0
vexpr_kw_rsp:        byte "rsp", 0
vexpr_kw_esp:        byte "esp", 0
vexpr_kw_wsp:        byte "wsp", 0

vexpr_err_expr:      byte "expected expression", 0
vexpr_err_lparen:    byte "expected '('", 0
vexpr_err_rparen:    byte "expected ')'", 0
vexpr_err_lbrack:    byte "expected '['", 0
vexpr_err_rbrack:    byte "expected ']'", 0
vexpr_err_comma:     byte "expected ','", 0
vexpr_err_colon:     byte "expected ':'", 0
vexpr_err_trailing:  byte "unexpected trailing input", 0
vexpr_err_ident:     byte "expected identifier", 0
vexpr_err_number:    byte "invalid number literal", 0
vexpr_err_suffix:    byte "invalid register width suffix", 0
vexpr_err_suffix_reg: byte "width suffix requires a register", 0
vexpr_err_func:      byte "unknown builtin function", 0
vexpr_err_reg:       byte "unknown register or symbol", 0
vexpr_err_abi_role:  byte "unknown abi register role", 0
vexpr_err_abi_kind:  byte "abi role is not a single GP register", 0
vexpr_err_pin:       byte "pin is not mapped on the active ABI", 0
vexpr_err_old_nest:  byte "nested old() is not allowed", 0
vexpr_err_mem_bad:   byte "expected mem8/16/32/64 load", 0
vexpr_err_old_form:  byte "old must be followed by '('", 0

align 8
vexpr_bv_ops:
	qword vexpr_bv_add - vexpr_bv_ops, vexpr_bv_sub - vexpr_bv_ops, vexpr_bv_mul - vexpr_bv_ops, vexpr_bv_udiv - vexpr_bv_ops
	qword vexpr_bv_sdiv - vexpr_bv_ops, vexpr_bv_urem - vexpr_bv_ops, vexpr_bv_srem - vexpr_bv_ops, vexpr_bv_and - vexpr_bv_ops
	qword vexpr_bv_or - vexpr_bv_ops, vexpr_bv_xor - vexpr_bv_ops, vexpr_bv_shl - vexpr_bv_ops, vexpr_bv_lshr - vexpr_bv_ops, vexpr_bv_ashr - vexpr_bv_ops
vexpr_bv_add:  byte "bvadd", 0
vexpr_bv_sub:  byte "bvsub", 0
vexpr_bv_mul:  byte "bvmul", 0
vexpr_bv_udiv: byte "bvudiv", 0
vexpr_bv_sdiv: byte "bvsdiv", 0
vexpr_bv_urem: byte "bvurem", 0
vexpr_bv_srem: byte "bvsrem", 0
vexpr_bv_and:  byte "bvand", 0
vexpr_bv_or:   byte "bvor", 0
vexpr_bv_xor:  byte "bvxor", 0
vexpr_bv_shl:  byte "bvshl", 0
vexpr_bv_lshr: byte "bvlshr", 0
vexpr_bv_ashr: byte "bvashr", 0

// Call table: name, kind, op, nargs (32 bytes/entry)
align 8
vexpr_call_tbl:
	qword vexpr_fn_zext8 - vexpr_call_tbl, VE_UNARY, VU_ZEXT8, 1
	qword vexpr_fn_zext16 - vexpr_call_tbl, VE_UNARY, VU_ZEXT16, 1
	qword vexpr_fn_zext32 - vexpr_call_tbl, VE_UNARY, VU_ZEXT32, 1
	qword vexpr_fn_sext8 - vexpr_call_tbl, VE_UNARY, VU_SEXT8, 1
	qword vexpr_fn_sext16 - vexpr_call_tbl, VE_UNARY, VU_SEXT16, 1
	qword vexpr_fn_sext32 - vexpr_call_tbl, VE_UNARY, VU_SEXT32, 1
	qword vexpr_fn_clz64 - vexpr_call_tbl, VE_UNARY, VU_CLZ64, 1
	qword vexpr_fn_ctz64 - vexpr_call_tbl, VE_UNARY, VU_CTZ64, 1
	qword vexpr_fn_popcnt64 - vexpr_call_tbl, VE_UNARY, VU_POPCNT64, 1
	qword vexpr_fn_udiv - vexpr_call_tbl, VE_BINARY, VB_UDIV, 2
	qword vexpr_fn_sdiv - vexpr_call_tbl, VE_BINARY, VB_SDIV, 2
	qword vexpr_fn_urem - vexpr_call_tbl, VE_BINARY, VB_UREM, 2
	qword vexpr_fn_srem - vexpr_call_tbl, VE_BINARY, VB_SREM, 2
	qword vexpr_fn_asr - vexpr_call_tbl, VE_BINARY, VB_ASHR, 2
	qword vexpr_fn_no_uadd_ovf - vexpr_call_tbl, VE_BINARY, VB_NO_UADD_OVF, 2
	qword vexpr_fn_no_sadd_ovf - vexpr_call_tbl, VE_BINARY, VB_NO_SADD_OVF, 2
	qword vexpr_fn_no_umul_ovf - vexpr_call_tbl, VE_BINARY, VB_NO_UMUL_OVF, 2
	qword vexpr_fn_no_smul_ovf - vexpr_call_tbl, VE_BINARY, VB_NO_SMUL_OVF, 2
	qword vexpr_fn_if - vexpr_call_tbl, VE_ITE, 0, 3
	qword vexpr_fn_ite - vexpr_call_tbl, VE_ITE, 0, 3
	qword vexpr_fn_in_range - vexpr_call_tbl, VE_IN_RANGE, 0, 3
	qword vexpr_fn_disjoint - vexpr_call_tbl, VE_DISJOINT, 0, 4
vexpr_call_cnt = 22

vexpr_fn_zext8:       byte "zext8", 0
vexpr_fn_zext16:      byte "zext16", 0
vexpr_fn_zext32:      byte "zext32", 0
vexpr_fn_sext8:       byte "sext8", 0
vexpr_fn_sext16:      byte "sext16", 0
vexpr_fn_sext32:      byte "sext32", 0
vexpr_fn_clz64:       byte "clz64", 0
vexpr_fn_ctz64:       byte "ctz64", 0
vexpr_fn_popcnt64:    byte "popcnt64", 0
vexpr_fn_udiv:        byte "udiv", 0
vexpr_fn_sdiv:        byte "sdiv", 0
vexpr_fn_urem:        byte "urem", 0
vexpr_fn_srem:        byte "srem", 0
vexpr_fn_asr:         byte "asr", 0
vexpr_fn_no_uadd_ovf: byte "no_uadd_ovf", 0
vexpr_fn_no_sadd_ovf: byte "no_sadd_ovf", 0
vexpr_fn_no_umul_ovf: byte "no_umul_ovf", 0
vexpr_fn_no_smul_ovf: byte "no_smul_ovf", 0
vexpr_fn_if:          byte "if", 0
vexpr_fn_ite:         byte "ite", 0
vexpr_fn_in_range:    byte "in_range", 0
vexpr_fn_disjoint:    byte "disjoint", 0

// ============================================================================
// StrBuf
// ============================================================================

align 4
// sb_init(arg0=sb*, arg1=init_cap)
sb_init:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let sv_sb @ abi.s0, sv_cap @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			sv_sb = a0
			sv_cap = a1
			if sv_cap <u 64 then
				sv_cap = 64
			end
			a0 = sv_cap
			invoke sys.alloc
			t0 = 0
			mem64[sv_sb + StrBuf.data] = r0
			mem64[sv_sb + StrBuf.len] = t0
			mem64[sv_sb + StrBuf.cap] = sv_cap
			mem8[r0] = t0:32
		end
		ret
	end

align 4
// sb_reserve(arg0=sb*, arg1=extra)
sb_reserve:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv_sb @ abi.s0, sv_need @ abi.s1, sv_cap @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(newcap: u64, olddata: u64, olen: u64, newp: u64, idx: u64), align 16
			sv_sb = a0
			sv_need = mem64[sv_sb + StrBuf.len]
			t0 = -1
			t0 -= sv_need
			if a1 >=u t0 then
				a0 = 1
				invoke sys.exit
			end
			sv_need += a1
			sv_need += 1
			sv_cap = mem64[sv_sb + StrBuf.cap]
			if sv_need <=u sv_cap then
				goto .sr_ret
			end
			mem64[stack + frame.newcap] = sv_cap
			t0 = mem64[stack + frame.newcap]
			if t0 <u 64 then
				t0 = 64
				mem64[stack + frame.newcap] = t0
			end
			.sr_grow:
			t0 = mem64[stack + frame.newcap]
			if t0 >=u sv_need then
				goto .sr_alloc
			end
			t0 <<= 1
			if t0 == 0 then
				t0 = sv_need
				mem64[stack + frame.newcap] = t0
				goto .sr_alloc
			end
			mem64[stack + frame.newcap] = t0
			goto .sr_grow
			.sr_alloc:
			t0 = mem64[stack + frame.newcap]
			a0 = t0
			invoke sys.alloc
			mem64[stack + frame.newp] = r0
			t0 = mem64[sv_sb + StrBuf.data]
			mem64[stack + frame.olddata] = t0
			t0 = mem64[sv_sb + StrBuf.len]
			mem64[stack + frame.olen] = t0
			t0 = 0
			mem64[stack + frame.idx] = t0
			.sr_copy:
			t0 = mem64[stack + frame.idx]
			t1 = mem64[stack + frame.olen]
			if t0 >=u t1 then
				goto .sr_copy_done
			end
			t1 = mem64[stack + frame.olddata]
			t1 += t0
			a1:32 = mem8[t1]
			t1 = mem64[stack + frame.newp]
			t1 += t0
			mem8[t1] = a1:32
			t0 += 1
			mem64[stack + frame.idx] = t0
			goto .sr_copy
			.sr_copy_done:
			t0 = mem64[stack + frame.newp]
			t1 = mem64[stack + frame.olen]
			t1 += t0
			a0 = 0
			mem8[t1] = a0:32
			mem64[sv_sb + StrBuf.data] = t0
			t1 = mem64[stack + frame.newcap]
			mem64[sv_sb + StrBuf.cap] = t1
			.sr_ret:
		end
		ret
	end

align 4
// sb_putc(arg0=sb*, arg1=byte)
sb_putc:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let sv_sb @ abi.s0, sv_b @ abi.s1
		let t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, align 16
			sv_sb = a0
			sv_b = a1
			a0 = sv_sb
			a1 = 1
			invoke sb_reserve
			t0 = mem64[sv_sb + StrBuf.len]
			t1 = mem64[sv_sb + StrBuf.data]
			t1 += t0
			mem8[t1] = sv_b:32
			t0 += 1
			t1 += 1
			a1 = 0
			mem8[t1] = a1:32
			mem64[sv_sb + StrBuf.len] = t0
		end
		ret
	end

align 4
// sb_puts(arg0=sb*, arg1=cstr)
sb_puts:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let sv_sb @ abi.s0, sv_str @ abi.s1, sv_len @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			sv_sb = a0
			sv_str = a1
			if sv_str == 0 then
				goto .sp_ret
			end
			a0 = sv_str
			invoke sys.strlen
			sv_len = r0
			a0 = sv_sb
			a1 = sv_str
			a2 = sv_len
			invoke sb_putn
			.sp_ret:
		end
		ret
	end

align 4
// sb_putn(arg0=sb*, arg1=ptr, arg2=len)
sb_putn:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let sv_sb @ abi.s0, sv_ptr @ abi.s1, sv_len @ abi.s2
		let t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(idx: u64, oldlen: u64, dst: u64), align 16
			sv_sb = a0
			sv_ptr = a1
			sv_len = a2
			a0 = sv_sb
			a1 = sv_len
			invoke sb_reserve
			t0 = mem64[sv_sb + StrBuf.len]
			mem64[stack + frame.oldlen] = t0
			t1 = mem64[sv_sb + StrBuf.data]
			t1 += t0
			mem64[stack + frame.dst] = t1
			t0 = 0
			mem64[stack + frame.idx] = t0
			.pn_lp:
			t0 = mem64[stack + frame.idx]
			if t0 >=u sv_len then
				goto .pn_done
			end
			t1 = sv_ptr
			t1 += t0
			a1:32 = mem8[t1]
			t1 = mem64[stack + frame.dst]
			t1 += t0
			mem8[t1] = a1:32
			t0 += 1
			mem64[stack + frame.idx] = t0
			goto .pn_lp
			.pn_done:
			t0 = mem64[stack + frame.oldlen]
			t0 += sv_len
			mem64[sv_sb + StrBuf.len] = t0
			t1 = mem64[stack + frame.dst]
			t1 += sv_len
			a1 = 0
			mem8[t1] = a1:32
		end
		ret
	end

align 4
// sb_put_u64(arg0=sb*, arg1=val) — unsigned decimal
sb_put_u64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let sv_sb @ abi.s0, sv_val @ abi.s1, sv_ptr @ abi.s2, sv_cnt @ abi.s3
		let q @ abi.t0, rm @ abi.t1, ten @ abi.arg4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(buf: u8[32]), align 16
			sv_sb = a0
			sv_val = a1
			if sv_val == 0 then
				a0 = sv_sb
				a1 = '0'
				invoke sb_putc
				goto .su_ret
			end
			addr_stack @sv_ptr, frame.buf
			sv_ptr += 32
			sv_cnt = 0
			ten = 10
			.su_lp:
			if sv_val == 0 then
				goto .su_emit
			end
			if_arch aarch64
				udiv @q, @sv_val, @ten
				msub @rm, @q, @ten, @sv_val
			elseif_arch x86
				mov rax, @sv_val
				xor edx, edx
				div @ten
				mov @q, rax
				mov @rm, rdx
			end
			rm += '0'
			sv_ptr -= 1
			mem8[sv_ptr] = rm:32
			sv_cnt += 1
			sv_val = q
			goto .su_lp
			.su_emit:
			a0 = sv_sb
			a1 = sv_ptr
			a2 = sv_cnt
			invoke sb_putn
			.su_ret:
		end
		ret
	end

align 4
// sb_put_hex64(arg0=sb*, arg1=val) — emits #x<16 lowercase hex digits>
sb_put_hex64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let sv_sb @ abi.s0, sv_val @ abi.s1, sv_ptr @ abi.s2, sv_cnt @ abi.s3
		let sv_tbl @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(buf: u8[18]), align 16
			sv_sb = a0
			sv_val = a1
			addr.near @sv_tbl, vexpr_hexdigits
			addr_stack @sv_ptr, frame.buf
			t0 = '#'
			mem8[sv_ptr] = t0:32
			t0 = 'x'
			mem8[sv_ptr + 1] = t0:32
			sv_ptr += 17
			sv_cnt = 16
			.sh_lp:
			t0 = sv_val
			t0 &= 15
			t1 = sv_tbl
			t1 += t0
			t0:32 = mem8[t1]
			mem8[sv_ptr] = t0:32
			sv_val >>= 4
			sv_ptr -= 1
			sv_cnt -= 1
			if sv_cnt ~= 0 then
				goto .sh_lp
			end
			addr_stack @a1, frame.buf
			a0 = sv_sb
			a2 = 18
			invoke sb_putn
		end
		ret
	end

align 4
// sb_put_reg_ssa(arg0=sb*, arg1=reg_id, arg2=ver) — emits r<id>_<ver>
sb_put_reg_ssa:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let sv_sb @ abi.s0, sv_id @ abi.s1, sv_ver @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			sv_sb = a0
			sv_id = a1
			sv_ver = a2
			a0 = sv_sb
			a1 = 'r'
			invoke sb_putc
			a0 = sv_sb
			a1 = sv_id
			invoke sb_put_u64
			a0 = sv_sb
			a1 = '_'
			invoke sb_putc
			a0 = sv_sb
			a1 = sv_ver
			invoke sb_put_u64
		end
		ret
	end

align 4
// sb_put_mem_ssa(arg0=sb*, arg1=ver) — emits mem_<ver>
sb_put_mem_ssa:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let sv_sb @ abi.s0, sv_ver @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			sv_sb = a0
			sv_ver = a1
			a0 = sv_sb
			addr.near @a1, vexpr_s_mem_
			invoke sb_puts
			a0 = sv_sb
			a1 = sv_ver
			invoke sb_put_u64
		end
		ret
	end

// ============================================================================
// AST Node Constructors (arena-allocated, zero caps)
// ============================================================================

align 4
// _vx_make_int(arg0=val) -> ret0=VExpr*
_vx_make_int:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		let sv_val @ abi.s0
		frame save abi.lr, abi.s0, align 16
			sv_val = a0
			a0 = VExpr.SIZE
			invoke sys.alloc
			t0 = VE_INT
			mem64[r0 + VExpr.kind] = t0
			t0 = 0
			mem64[r0 + VExpr.op] = t0
			mem64[r0 + VExpr.val] = sv_val
			mem64[r0 + VExpr.is_old] = t0
			mem64[r0 + VExpr.a] = t0
			mem64[r0 + VExpr.b] = t0
			mem64[r0 + VExpr.c] = t0
			mem64[r0 + VExpr.d] = t0
		end
		ret
	end

align 4
// _vx_make_reg(arg0=reg_id, arg1=width, arg2=is_old) -> ret0=VExpr*
_vx_make_reg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0
		let sv_reg @ abi.s0, sv_wid @ abi.s1, sv_old @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			sv_reg = a0
			sv_wid = a1
			sv_old = a2
			a0 = VExpr.SIZE
			invoke sys.alloc
			t0 = VE_REG
			mem64[r0 + VExpr.kind] = t0
			mem64[r0 + VExpr.op] = sv_wid
			mem64[r0 + VExpr.val] = sv_reg
			mem64[r0 + VExpr.is_old] = sv_old
			t0 = 0
			mem64[r0 + VExpr.a] = t0
			mem64[r0 + VExpr.b] = t0
			mem64[r0 + VExpr.c] = t0
			mem64[r0 + VExpr.d] = t0
		end
		ret
	end

align 4
// _vx_make_mem(arg0=width, arg1=is_old, arg2=addr) -> ret0=VExpr*
_vx_make_mem:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0
		let sv_wid @ abi.s0, sv_old @ abi.s1, sv_addr @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			sv_wid = a0
			sv_old = a1
			sv_addr = a2
			a0 = VExpr.SIZE
			invoke sys.alloc
			t0 = VE_MEM
			mem64[r0 + VExpr.kind] = t0
			mem64[r0 + VExpr.op] = sv_wid
			t0 = 0
			mem64[r0 + VExpr.val] = t0
			mem64[r0 + VExpr.is_old] = sv_old
			mem64[r0 + VExpr.a] = sv_addr
			mem64[r0 + VExpr.b] = t0
			mem64[r0 + VExpr.c] = t0
			mem64[r0 + VExpr.d] = t0
		end
		ret
	end

align 4
// _vx_make_unary(arg0=op, arg1=child) -> ret0=VExpr*
_vx_make_unary:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0, t0 @ abi.t0
		let sv_op @ abi.s0, sv_child @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			sv_op = a0
			sv_child = a1
			a0 = VExpr.SIZE
			invoke sys.alloc
			t0 = VE_UNARY
			mem64[r0 + VExpr.kind] = t0
			mem64[r0 + VExpr.op] = sv_op
			t0 = 0
			mem64[r0 + VExpr.val] = t0
			mem64[r0 + VExpr.is_old] = t0
			mem64[r0 + VExpr.a] = sv_child
			mem64[r0 + VExpr.b] = t0
			mem64[r0 + VExpr.c] = t0
			mem64[r0 + VExpr.d] = t0
		end
		ret
	end

align 4
// _vx_make_binary(arg0=op, arg1=left, arg2=right) -> ret0=VExpr*
_vx_make_binary:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0
		let sv_op @ abi.s0, sv_left @ abi.s1, sv_right @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			sv_op = a0
			sv_left = a1
			sv_right = a2
			a0 = VExpr.SIZE
			invoke sys.alloc
			t0 = VE_BINARY
			mem64[r0 + VExpr.kind] = t0
			mem64[r0 + VExpr.op] = sv_op
			t0 = 0
			mem64[r0 + VExpr.val] = t0
			mem64[r0 + VExpr.is_old] = t0
			mem64[r0 + VExpr.a] = sv_left
			mem64[r0 + VExpr.b] = sv_right
			mem64[r0 + VExpr.c] = t0
			mem64[r0 + VExpr.d] = t0
		end
		ret
	end

align 4
// _vx_make_ite(arg0=cond, arg1=then, arg2=else) -> ret0=VExpr*
_vx_make_ite:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0
		let sv_cond @ abi.s0, sv_then @ abi.s1, sv_else @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			sv_cond = a0
			sv_then = a1
			sv_else = a2
			a0 = VExpr.SIZE
			invoke sys.alloc
			t0 = VE_ITE
			mem64[r0 + VExpr.kind] = t0
			t0 = 0
			mem64[r0 + VExpr.op] = t0
			mem64[r0 + VExpr.val] = t0
			mem64[r0 + VExpr.is_old] = t0
			mem64[r0 + VExpr.a] = sv_cond
			mem64[r0 + VExpr.b] = sv_then
			mem64[r0 + VExpr.c] = sv_else
			mem64[r0 + VExpr.d] = t0
		end
		ret
	end

align 4
// _vx_make_in_range(arg0=addr, arg1=base, arg2=len) -> ret0=VExpr*
_vx_make_in_range:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0
		let sv_addr @ abi.s0, sv_base @ abi.s1, sv_len @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			sv_addr = a0
			sv_base = a1
			sv_len = a2
			a0 = VExpr.SIZE
			invoke sys.alloc
			t0 = VE_IN_RANGE
			mem64[r0 + VExpr.kind] = t0
			t0 = 0
			mem64[r0 + VExpr.op] = t0
			mem64[r0 + VExpr.val] = t0
			mem64[r0 + VExpr.is_old] = t0
			mem64[r0 + VExpr.a] = sv_addr
			mem64[r0 + VExpr.b] = sv_base
			mem64[r0 + VExpr.c] = sv_len
			mem64[r0 + VExpr.d] = t0
		end
		ret
	end

align 4
// _vx_make_disjoint(arg0=b1, arg1=l1, arg2=b2, arg3=l2) -> ret0=VExpr*
_vx_make_disjoint:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0
		let sv_q0 @ abi.s0, sv_q1 @ abi.s1, sv_q2 @ abi.s2, sv_q3 @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			sv_q0 = a0
			sv_q1 = a1
			sv_q2 = a2
			sv_q3 = a3
			a0 = VExpr.SIZE
			invoke sys.alloc
			t0 = VE_DISJOINT
			mem64[r0 + VExpr.kind] = t0
			t0 = 0
			mem64[r0 + VExpr.op] = t0
			mem64[r0 + VExpr.val] = t0
			mem64[r0 + VExpr.is_old] = t0
			mem64[r0 + VExpr.a] = sv_q0
			mem64[r0 + VExpr.b] = sv_q1
			mem64[r0 + VExpr.c] = sv_q2
			mem64[r0 + VExpr.d] = sv_q3
		end
		ret
	end

// ============================================================================
// Parser Primitives
// ============================================================================

align 4
// _vx_skip_ws(arg0=Parser*)
_vx_skip_ws:
	do
		let p @ abi.arg0, cur @ abi.arg1, cval @ abi.arg2
		cur = mem64[p + Parser.cur]
		cval:32 = mem8[cur]
		.ws_lp:
		if cval:32 == ' ' then
			goto .ws_adv
		end
		if cval:32 == 9 then
			goto .ws_adv
		end
		if cval:32 == 10 then
			goto .ws_adv
		end
		if cval:32 == 13 then
			goto .ws_adv
		end
		goto .ws_done
		.ws_adv:
		cur += 1
		cval:32 = mem8[cur]
		goto .ws_lp
		.ws_done:
		mem64[p + Parser.cur] = cur
		ret
	end

align 4
// _vx_fail(arg0=Parser*, arg1=msg) -> ret0=0
_vx_fail:
	do
		let p @ abi.arg0, msg @ abi.arg1, res @ abi.ret0, t0 @ abi.t0
		t0 = mem64[p + Parser.err]
		if t0 == 0 then
			mem64[p + Parser.err] = msg
		end
		res = 0
		ret
	end

align 4
// _vx_ident_start(arg0=ch) -> ret0=1/0
_vx_ident_start:
	do
		let cval @ abi.arg0, tmp @ abi.arg1, res @ abi.ret0
		tmp = 0
		if cval:32 == '_' then
			tmp = 1
		end
		if cval:32 >=s 'A' then
			if cval:32 <=s 'Z' then
				tmp = 1
			end
		end
		if cval:32 >=s 'a' then
			if cval:32 <=s 'z' then
				tmp = 1
			end
		end
		res = tmp
		ret
	end

align 4
// _vx_ident_char(arg0=ch) -> ret0=1/0
_vx_ident_char:
	do
		let cval @ abi.arg0, tmp @ abi.arg1, res @ abi.ret0
		tmp = 0
		if cval:32 == '_' then
			tmp = 1
		end
		if cval:32 == '.' then
			tmp = 1
		end
		if cval:32 >=s '0' then
			if cval:32 <=s '9' then
				tmp = 1
			end
		end
		if cval:32 >=s 'A' then
			if cval:32 <=s 'Z' then
				tmp = 1
			end
		end
		if cval:32 >=s 'a' then
			if cval:32 <=s 'z' then
				tmp = 1
			end
		end
		res = tmp
		ret
	end

align 4
// _vx_mem_width(arg0=tok_cstr) -> ret0=1/2/4/8 or 0
_vx_mem_width:
	do
		let tok @ abi.arg0, tmp @ abi.arg1, res @ abi.ret0, cval @ abi.arg2
		tmp = 0
		cval:32 = mem8[tok + 0]
		if cval:32 ~= 'm' then
			goto .mw_done
		end
		cval:32 = mem8[tok + 1]
		if cval:32 ~= 'e' then
			goto .mw_done
		end
		cval:32 = mem8[tok + 2]
		if cval:32 ~= 'm' then
			goto .mw_done
		end
		cval:32 = mem8[tok + 3]
		if cval:32 == '8' then
			cval:32 = mem8[tok + 4]
			if cval:32 == 0 then
				tmp = 1
			end
			goto .mw_done
		end
		if cval:32 == '1' then
			cval:32 = mem8[tok + 4]
			if cval:32 ~= '6' then
				goto .mw_done
			end
			cval:32 = mem8[tok + 5]
			if cval:32 == 0 then
				tmp = 2
			end
			goto .mw_done
		end
		if cval:32 == '3' then
			cval:32 = mem8[tok + 4]
			if cval:32 ~= '2' then
				goto .mw_done
			end
			cval:32 = mem8[tok + 5]
			if cval:32 == 0 then
				tmp = 4
			end
			goto .mw_done
		end
		if cval:32 == '6' then
			cval:32 = mem8[tok + 4]
			if cval:32 ~= '4' then
				goto .mw_done
			end
			cval:32 = mem8[tok + 5]
			if cval:32 == 0 then
				tmp = 8
			end
		end
		.mw_done:
		res = tmp
		ret
	end

align 4
// _vx_try_op(arg0=Parser*, arg1=lit) -> ret0=1 if matched (cursor advanced)
_vx_try_op:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1, t2 @ abi.arg2
		let sv_p @ abi.s0, sv_lit @ abi.s1, sv_cur @ abi.s2, sv_i @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			sv_p = a0
			sv_lit = a1
			a0 = sv_p
			invoke _vx_skip_ws
			sv_cur = mem64[sv_p + Parser.cur]
			sv_i = 0
			.to_cmp:
			t0:32 = mem8[sv_lit + sv_i]
			if t0:32 == 0 then
				goto .to_matched
			end
			t1:32 = mem8[sv_cur + sv_i]
			if t1:32 ~= t0:32 then
				goto .to_nomatch
			end
			sv_i += 1
			goto .to_cmp
			.to_matched:
			if sv_i == 1 then
				t0:32 = mem8[sv_lit]
				if t0:32 == '|' then
					t1:32 = mem8[sv_cur + 1]
					if t1:32 == '|' then
						goto .to_nomatch
					end
				end
				if t0:32 == '&' then
					t1:32 = mem8[sv_cur + 1]
					if t1:32 == '&' then
						goto .to_nomatch
					end
				end
			end
			if sv_i == 2 then
				t0:32 = mem8[sv_lit]
				if t0:32 == '=' then
					t0:32 = mem8[sv_lit + 1]
					if t0:32 == '=' then
						t1:32 = mem8[sv_cur + 2]
						if t1:32 == '>' then
							goto .to_nomatch
						end
					end
				end
			end
			t2 = sv_cur
			t2 += sv_i
			mem64[sv_p + Parser.cur] = t2
			r0 = 1
			goto .to_ret
			.to_nomatch:
			r0 = 0
			.to_ret:
		end
		ret
	end

align 4
// _vx_expect(arg0=Parser*, arg1=ch, arg2=msg) -> ret0=1/0
_vx_expect:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv_p @ abi.s0, sv_want @ abi.s1, sv_msg @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			sv_p = a0
			sv_want = a1
			sv_msg = a2
			a0 = sv_p
			invoke _vx_skip_ws
			t0 = mem64[sv_p + Parser.cur]
			t1:32 = mem8[t0]
			if t1:32 ~= sv_want:32 then
				a0 = sv_p
				a1 = sv_msg
				invoke _vx_fail
				r0 = 0
				goto .ex_ret
			end
			t0 += 1
			mem64[sv_p + Parser.cur] = t0
			r0 = 1
			.ex_ret:
		end
		ret
	end

align 4
// _vx_read_ident(arg0=Parser*) -> ret0=cstr or 0
_vx_read_ident:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1, t2 @ abi.arg2
		let sv_p @ abi.s0, sv_start @ abi.s1, sv_cur @ abi.s2, sv_len @ abi.s3, sv_dst @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(idx: u64), align 16
			sv_p = a0
			sv_cur = mem64[sv_p + Parser.cur]
			a0:32 = mem8[sv_cur]
			invoke _vx_ident_start
			if r0 == 0 then
				a0 = sv_p
				addr.near @a1, vexpr_err_ident
				invoke _vx_fail
				goto .ri_ret
			end
			sv_start = sv_cur
			sv_cur += 1
			.ri_lp:
			a0:32 = mem8[sv_cur]
			invoke _vx_ident_char
			if r0 == 0 then
				goto .ri_end
			end
			sv_cur += 1
			goto .ri_lp
			.ri_end:
			sv_len = sv_cur
			sv_len -= sv_start
			a0 = sv_len
			a0 += 1
			invoke sys.alloc
			sv_dst = r0
			t0 = 0
			mem64[stack + frame.idx] = t0
			.ri_cp:
			t0 = mem64[stack + frame.idx]
			if t0 >=u sv_len then
				goto .ri_cp_done
			end
			t1 = sv_start
			t1 += t0
			t2:32 = mem8[t1]
			t1 = sv_dst
			t1 += t0
			mem8[t1] = t2:32
			t0 += 1
			mem64[stack + frame.idx] = t0
			goto .ri_cp
			.ri_cp_done:
			t0 = sv_dst
			t0 += sv_len
			t2 = 0
			mem8[t0] = t2:32
			mem64[sv_p + Parser.cur] = sv_cur
			r0 = sv_dst
			.ri_ret:
		end
		ret
	end

align 4
// _vx_parse_number(arg0=Parser*) -> ret0=VExpr* or 0
_vx_parse_number:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv_p @ abi.s0, sv_cur @ abi.s1, sv_base @ abi.s2, sv_val @ abi.s3, sv_cnt @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			sv_p = a0
			sv_cur = mem64[sv_p + Parser.cur]
			sv_base = 10
			t0:32 = mem8[sv_cur]
			if t0:32 == '0' then
				t1:32 = mem8[sv_cur + 1]
				t1:32 |= 32
				if t1:32 == 'x' then
					sv_base = 16
					sv_cur += 2
				else
					if t1:32 == 'b' then
						sv_base = 2
						sv_cur += 2
					end
				end
			end
			sv_val = 0
			sv_cnt = 0
			.num_lp:
			t0:32 = mem8[sv_cur]
			if t0:32 == 0 then
				goto .num_done
			end
			if t0:32 == '_' then
				if sv_cnt == 0 then
					goto .num_err
				end
				t1:32 = mem8[sv_cur + 1]
				if t1:32 == 0 then
					goto .num_err
				end
				sv_cur += 1
				goto .num_lp
			end
			if t0:32 >=s '0' then
				if t0:32 <=s '9' then
					t0:32 -= '0'
					goto .num_chk
				end
			end
			t1:32 = t0:32
			t1:32 |= 32
			if t1:32 <s 'a' then
				goto .num_done
			end
			if t1:32 >s 'f' then
				goto .num_done
			end
			t0:32 = t1:32
			t0:32 -= 'a'
			t0:32 += 10
			.num_chk:
			t1 = sv_base
			if t0 >=u t1 then
				goto .num_done
			end
			// Exact 64-bit unsigned overflow check: sv_val <=u (UINT64_MAX - digit) / sv_base
			a0 = -1
			a0 -= t0
			if_arch aarch64
				udiv @a1, @a0, @sv_base
			elseif_arch x86
				mov rax, @a0
				xor edx, edx
				div @sv_base
				mov @a1, rax
			end
			if sv_val >u a1 then
				goto .num_err
			end
			sv_val *= sv_base
			sv_val += t0
			sv_cnt += 1
			sv_cur += 1
			goto .num_lp
			.num_done:
			if sv_cnt == 0 then
				goto .num_err
			end
			mem64[sv_p + Parser.cur] = sv_cur
			a0 = sv_val
			invoke _vx_make_int
			goto .num_ret
			.num_err:
			a0 = sv_p
			addr.near @a1, vexpr_err_number
			invoke _vx_fail
			.num_ret:
		end
		ret
	end

align 4
// _vx_lookup_const(arg0=tok, arg1=mod_idx) -> ret0=val, ret1=found
_vx_lookup_const:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let sv_tok @ abi.s0, sv_tmod @ abi.s1, sv_idx @ abi.s2, sv_cnt @ abi.s3, sv_syms @ abi.s4
		assert_distinct r0, r1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(orig: u64, pass: u64, symp: u64, val: u64, found: u64), align 16
			sv_tok = a0
			mem64[stack + frame.orig] = a1
			sv_tmod = a1
			t0 = 0
			mem64[stack + frame.pass] = t0
			mem64[stack + frame.val] = t0
			mem64[stack + frame.found] = t0
			sv_cnt = mem64[state + sapphire.ST_SYM_LEN]
			sv_syms = mem64[state + sapphire.ST_SYMS]
			.lc_start:
			sv_idx = 0
			.lc_lp:
			if sv_idx >=u sv_cnt then
				goto .lc_scan_done
			end
			t0 = sv_idx
			t1 = sapphire.SM_SIZE
			t0 *= t1
			t0 += sv_syms
			mem64[stack + frame.symp] = t0
			t1 = mem64[t0 + sapphire.SM_KIND]
			if t1 ~= sapphire.SYM_CONST then
				goto .lc_nx
			end
			t1 = mem64[t0 + sapphire.SM_MOD]
			if t1 ~= sv_tmod then
				goto .lc_nx
			end
			t1 = mem64[t0 + sapphire.SM_NAME]
			if t1 == 0 then
				goto .lc_nx
			end
			a0 = sv_tok
			a1 = t1
			invoke sys.streq
			if r0 == 0 then
				goto .lc_nx
			end
			t0 = mem64[stack + frame.symp]
			t1 = mem64[t0 + sapphire.SM_CACHE_LO]
			mem64[stack + frame.val] = t1
			t0 = 1
			mem64[stack + frame.found] = t0
			goto .lc_done
			.lc_nx:
			sv_idx += 1
			goto .lc_lp
			.lc_scan_done:
			t0 = mem64[stack + frame.pass]
			if t0 ~= 0 then
				goto .lc_done
			end
			t0 = mem64[stack + frame.orig]
			if t0 == 0 then
				goto .lc_done
			end
			t0 = 1
			mem64[stack + frame.pass] = t0
			sv_tmod = 0
			goto .lc_start
			.lc_done:
			t0 = mem64[stack + frame.val]
			t1 = mem64[stack + frame.found]
			r0 = t0
			r1 = t1
		end
		ret
	end

align 4
// _vx_parse_ident_atom(arg0=Parser*, arg1=tok) -> ret0=VExpr* or 0
_vx_parse_ident_atom:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let sv_p @ abi.s0, sv_tok @ abi.s1, sv_wid @ abi.s2, sv_expl @ abi.s3, sv_reg @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(kind: u64, val: u64, found: u64), align 16
			sv_p = a0
			sv_tok = a1
			sv_wid = 0
			sv_expl = 0
			a0 = sv_p
			invoke _vx_skip_ws
			t0 = mem64[sv_p + Parser.cur]
			t1:32 = mem8[t0]
			if t1:32 == ':' then
				t1:32 = mem8[t0 + 1]
				if t1:32 == '=' then
					goto .ia_binding
				end
				t0 += 1
				// Contract token reconstruction normalizes integers to hexadecimal.
				mem64[sv_p + Parser.cur] = t0
				a0 = sv_p
				invoke _vx_parse_number
				if r0 == 0 then
					goto .err_suffix
				end
				sv_wid = mem64[r0 + VExpr.val]
				if sv_wid ~= 32 then
					if sv_wid ~= 64 then
						goto .err_suffix
					end
				end
				sv_expl = 1
				t0 = mem64[sv_p + Parser.cur]
				t1:32 = mem8[t0]
				if t1:32 ~= 0 then
					a0 = t1
					invoke _vx_ident_char
					if r0 ~= 0 then
						goto .err_suffix
					end
				end
			end

			.ia_binding:
			sv_reg = mem64[sv_p + Parser.bindings]
			while sv_reg ~= 0 do
				a0 = sv_tok
				a1 = mem64[sv_reg + Binding.name]
				invoke sys.streq
				if r0 ~= 0 then
					t0 = mem64[sv_reg + Binding.reg]
					if sv_expl == 0 then
						sv_wid = mem64[t0 + VExpr.op]
					end
					a0 = mem64[t0 + VExpr.val]
					a1 = sv_wid
					a2 = 0
					invoke _vx_make_reg
					goto .ia_ret
				end
				sv_reg = mem64[sv_reg + Binding.next]
			end

			// true / false
			a0 = sv_tok
			addr.near @a1, vexpr_kw_true
			invoke sys.streq
			if r0 ~= 0 then
				a0 = 1
				invoke _vx_make_int
				goto .ia_ret
			end
			a0 = sv_tok
			addr.near @a1, vexpr_kw_false
			invoke sys.streq
			if r0 ~= 0 then
				a0 = 0
				invoke _vx_make_int
				goto .ia_ret
			end

			// xzr / wzr -> constant 0
			a0 = sv_tok
			addr.near @a1, vexpr_kw_xzr
			invoke sys.streq
			if r0 ~= 0 then
				a0 = 0
				invoke _vx_make_int
				goto .ia_ret
			end
			a0 = sv_tok
			addr.near @a1, vexpr_kw_wzr
			invoke sys.streq
			if r0 ~= 0 then
				a0 = 0
				invoke _vx_make_int
				goto .ia_ret
			end

			// abi.<role>
			t0:32 = mem8[sv_tok + 0]
			if t0:32 ~= 'a' then
				goto .ia_not_abi
			end
			t0:32 = mem8[sv_tok + 1]
			if t0:32 ~= 'b' then
				goto .ia_not_abi
			end
			t0:32 = mem8[sv_tok + 2]
			if t0:32 ~= 'i' then
				goto .ia_not_abi
			end
			t0:32 = mem8[sv_tok + 3]
			if t0:32 ~= '.' then
				goto .ia_not_abi
			end
			a0 = sv_tok
			a0 += 4
			invoke core_abi.abi_resolve_role
			mem64[stack + frame.kind] = r0
			mem64[stack + frame.val] = a1
			t0 = mem64[stack + frame.kind]
			if t0 == 0 then
				goto .err_abi_role
			end
			if t0 ~= 1 then
				goto .err_abi_kind
			end
			t0 = mem64[stack + frame.val]
			sv_reg = t0
			if sv_expl == 0 then
				sv_wid = 64
			end
			a0 = sv_reg
			a1 = sv_wid
			a2 = mem64[sv_p + Parser.in_old]
			invoke _vx_make_reg
			goto .ia_ret

			.ia_not_abi:
			// sp variants
			t0 = mem64[state + sapphire.ST_ARCH]
			mem64[stack + frame.kind] = t0
			a0 = sv_tok
			addr.near @a1, vexpr_kw_sp
			invoke sys.streq
			if r0 ~= 0 then
				t0 = mem64[stack + frame.kind]
				if t0 == sapphire.ARCH_AARCH64 then
					sv_reg = 31
					if sv_expl == 0 then
						sv_wid = 64
					end
				else
					sv_reg = 4
					if sv_expl == 0 then
						sv_wid = 64
					end
				end
				goto .ia_emit_reg
			end
			a0 = sv_tok
			addr.near @a1, vexpr_kw_rsp
			invoke sys.streq
			if r0 ~= 0 then
				t0 = mem64[stack + frame.kind]
				if t0 == sapphire.ARCH_AARCH64 then
					goto .ia_not_sp
				end
				sv_reg = 4
				if sv_expl == 0 then
					sv_wid = 64
				end
				goto .ia_emit_reg
			end
			a0 = sv_tok
			addr.near @a1, vexpr_kw_esp
			invoke sys.streq
			if r0 ~= 0 then
				t0 = mem64[stack + frame.kind]
				if t0 == sapphire.ARCH_AARCH64 then
					goto .ia_not_sp
				end
				sv_reg = 4
				if sv_expl == 0 then
					sv_wid = 32
				end
				goto .ia_emit_reg
			end
			a0 = sv_tok
			addr.near @a1, vexpr_kw_wsp
			invoke sys.streq
			if r0 ~= 0 then
				t0 = mem64[stack + frame.kind]
				if t0 ~= sapphire.ARCH_AARCH64 then
					goto .ia_not_sp
				end
				sv_reg = 31
				if sv_expl == 0 then
					sv_wid = 32
				end
				goto .ia_emit_reg
			end
			goto .ia_not_sp

			.ia_not_sp:
			// physical register via core_abi.parse_contract_reg_num
			a0 = sv_tok
			invoke core_abi.parse_contract_reg_num
			if r0 == 0 then
				goto .ia_try_pin
			end
			t0 = a2
			if t0 ~= 0 then
				goto .err_reg
			end
			sv_reg = a1
			if sv_expl == 0 then
				// infer width from token name and target arch
				t0 = mem64[state + sapphire.ST_ARCH]
				if t0 == sapphire.ARCH_AARCH64 then
					t0:32 = mem8[sv_tok]
					t0:32 |= 32
					if t0:32 == 'w' then
						sv_wid = 32
					else
						sv_wid = 64
					end
				else
					t0:32 = mem8[sv_tok]
					if t0:32 == 'e' then
						sv_wid = 32
					else
						if t0:32 == 'E' then
							sv_wid = 32
						else
							t0 = sv_tok
							a0 = 0
							.wd_lp:
							t1:32 = mem8[t0]
							if t1:32 == 0 then
								goto .wd_end
							end
							a0 = t1
							t0 += 1
							goto .wd_lp
							.wd_end:
							sv_wid = 64
							if a0:32 == 'd' then
								sv_wid = 32
							end
							if a0:32 == 'D' then
								sv_wid = 32
							end
						end
					end
				end
			end
			goto .ia_emit_reg

			.ia_try_pin:
			a0 = sv_tok
			invoke core_abi.pin_find
			if r0 == 0 then
				goto .ia_try_const
			end
			a0 := r0
			invoke core_abi.pin_active_reg
			if r0 <s 0 then
				goto .err_pin
			end
			sv_reg = r0
			if sv_expl == 0 then
				sv_wid = 64
			end
			goto .ia_emit_reg

			.ia_try_const:
			a0 = sv_tok
			a1 = mem64[sv_p + Parser.mod_idx]
			invoke _vx_lookup_const
			mem64[stack + frame.val] = r0
			mem64[stack + frame.found] = r1
			t0 = mem64[stack + frame.found]
			if t0 == 0 then
				goto .err_reg
			end
			if sv_expl ~= 0 then
				goto .err_suffix_reg
			end
			a0 = mem64[stack + frame.val]
			invoke _vx_make_int
			goto .ia_ret

			.ia_emit_reg:
			a0 = sv_reg
			a1 = sv_wid
			a2 = mem64[sv_p + Parser.in_old]
			invoke _vx_make_reg
			goto .ia_ret

			.err_suffix:
			a0 = sv_p
			addr.near @a1, vexpr_err_suffix
			invoke _vx_fail
			goto .ia_ret
			.err_suffix_reg:
			a0 = sv_p
			addr.near @a1, vexpr_err_suffix_reg
			invoke _vx_fail
			goto .ia_ret
			.err_abi_role:
			a0 = sv_p
			addr.near @a1, vexpr_err_abi_role
			invoke _vx_fail
			goto .ia_ret
			.err_abi_kind:
			a0 = sv_p
			addr.near @a1, vexpr_err_abi_kind
			invoke _vx_fail
			goto .ia_ret
			.err_pin:
			a0 = sv_p
			addr.near @a1, vexpr_err_pin
			invoke _vx_fail
			goto .ia_ret
			.err_reg:
			a0 = sv_p
			addr.near @a1, vexpr_err_reg
			invoke _vx_fail
			.ia_ret:
		end
		ret
	end

align 4
// _vx_parse_call(arg0=Parser*, arg1=tok) -> ret0=VExpr* or 0
_vx_parse_call:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let sv_p @ abi.s0, sv_tok @ abi.s1, sv_idx @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(entry: u64, kind: u64, op: u64, nargs: u64, i: u64, va0: u64, va1: u64, va2: u64, va3: u64), align 16
			sv_p = a0
			sv_tok = a1
			t0 = 0
			mem64[stack + frame.entry] = t0
			sv_idx = 0
			.cl_lookup:
			if sv_idx >=u vexpr_call_cnt then
				goto .cl_unknown
			end
			t0 = sv_idx
			t0 <<= 5
			addr.near @t1, vexpr_call_tbl
			t0 += t1
			mem64[stack + frame.entry] = t0
			a0 = sv_tok
			a1 = mem64[t0 + 0]
			a1 += t1
			invoke sys.streq
			if r0 == 0 then
				sv_idx += 1
				goto .cl_lookup
			end
			t0 = mem64[stack + frame.entry]
			t1 = mem64[t0 + 8]
			mem64[stack + frame.kind] = t1
			t1 = mem64[t0 + 16]
			mem64[stack + frame.op] = t1
			t1 = mem64[t0 + 24]
			mem64[stack + frame.nargs] = t1
			a0 = sv_p
			a1 = '('
			addr.near @a2, vexpr_err_lparen
			invoke _vx_expect
			if r0 == 0 then
				goto .cl_fail
			end
			t0 = 0
			mem64[stack + frame.i] = t0
			.cl_args:
			t0 = mem64[stack + frame.i]
			t1 = mem64[stack + frame.nargs]
			if t0 >=u t1 then
				goto .cl_args_done
			end
			if t0 ~= 0 then
				a0 = sv_p
				a1 = ','
				addr.near @a2, vexpr_err_comma
				invoke _vx_expect
				if r0 == 0 then
					goto .cl_fail
				end
			end
			a0 = sv_p
			invoke _vx_parse_impl
			if r0 == 0 then
				goto .cl_fail
			end
			t0 = mem64[stack + frame.i]
			if t0 == 0 then
				mem64[stack + frame.va0] = r0
			else
				if t0 == 1 then
					mem64[stack + frame.va1] = r0
				else
					if t0 == 2 then
						mem64[stack + frame.va2] = r0
					else
						mem64[stack + frame.va3] = r0
					end
				end
			end
			t0 += 1
			mem64[stack + frame.i] = t0
			goto .cl_args
			.cl_args_done:
			a0 = sv_p
			a1 = ')'
			addr.near @a2, vexpr_err_rparen
			invoke _vx_expect
			if r0 == 0 then
				goto .cl_fail
			end
			t0 = mem64[stack + frame.kind]
			if t0 == VE_UNARY then
				a0 = mem64[stack + frame.op]
				a1 = mem64[stack + frame.va0]
				invoke _vx_make_unary
				goto .cl_ret
			end
			if t0 == VE_BINARY then
				a0 = mem64[stack + frame.op]
				a1 = mem64[stack + frame.va0]
				a2 = mem64[stack + frame.va1]
				invoke _vx_make_binary
				goto .cl_ret
			end
			if t0 == VE_ITE then
				a0 = mem64[stack + frame.va0]
				a1 = mem64[stack + frame.va1]
				a2 = mem64[stack + frame.va2]
				invoke _vx_make_ite
				goto .cl_ret
			end
			if t0 == VE_IN_RANGE then
				a0 = mem64[stack + frame.va0]
				a1 = mem64[stack + frame.va1]
				a2 = mem64[stack + frame.va2]
				invoke _vx_make_in_range
				goto .cl_ret
			end
			if t0 == VE_DISJOINT then
				a0 = mem64[stack + frame.va0]
				a1 = mem64[stack + frame.va1]
				a2 = mem64[stack + frame.va2]
				a3 = mem64[stack + frame.va3]
				invoke _vx_make_disjoint
				goto .cl_ret
			end
			r0 = 0
			goto .cl_ret
			.cl_unknown:
			a0 = sv_p
			addr.near @a1, vexpr_err_func
			invoke _vx_fail
			goto .cl_ret
			.cl_fail:
			r0 = 0
			.cl_ret:
		end
		ret
	end

align 4
// _vx_parse_primary(arg0=Parser*) -> ret0=VExpr* or 0
_vx_parse_primary:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let sv_p @ abi.s0
		frame save abi.lr, abi.s0, locals(ast: u64, tok: u64, wid: u64), align 16
			sv_p = a0
			a0 = sv_p
			invoke _vx_skip_ws
			t0 = mem64[sv_p + Parser.cur]
			t1:32 = mem8[t0]
			if t1:32 == 0 then
				goto .pr_err_expr
			end
			if t1:32 == '(' then
				t0 += 1
				mem64[sv_p + Parser.cur] = t0
				a0 = sv_p
				invoke _vx_parse_impl
				if r0 == 0 then
					goto .pr_ret
				end
				mem64[stack + frame.ast] = r0
				a0 = sv_p
				a1 = ')'
				addr.near @a2, vexpr_err_rparen
				invoke _vx_expect
				if r0 == 0 then
					goto .pr_ret
				end
				r0 = mem64[stack + frame.ast]
				goto .pr_ret
			end
			if t1:32 >=s '0' then
				if t1:32 <=s '9' then
					a0 = sv_p
					invoke _vx_parse_number
					goto .pr_ret
				end
			end
			a0 = t1
			invoke _vx_ident_start
			if r0 == 0 then
				goto .pr_err_expr
			end
			a0 = sv_p
			invoke _vx_read_ident
			if r0 == 0 then
				goto .pr_ret
			end
			mem64[stack + frame.tok] = r0
			// old keyword
			a0 := r0
			addr.near @a1, vexpr_kw_old
			invoke sys.streq
			if r0 ~= 0 then
				t0 = mem64[sv_p + Parser.in_old]
				if t0 ~= 0 then
					goto .pr_err_old_nest
				end
				a0 = sv_p
				a1 = '('
				addr.near @a2, vexpr_err_old_form
				invoke _vx_expect
				if r0 == 0 then
					goto .pr_ret
				end
				t0 = 1
				mem64[sv_p + Parser.in_old] = t0
				a0 = sv_p
				invoke _vx_parse_impl
				if r0 == 0 then
					t0 = 0
					mem64[sv_p + Parser.in_old] = t0
					goto .pr_ret
				end
				mem64[stack + frame.ast] = r0
				t0 = 0
				mem64[sv_p + Parser.in_old] = t0
				a0 = sv_p
				a1 = ')'
				addr.near @a2, vexpr_err_rparen
				invoke _vx_expect
				if r0 == 0 then
					goto .pr_ret
				end
				r0 = mem64[stack + frame.ast]
				goto .pr_ret
			end

			a0 = sv_p
			invoke _vx_skip_ws
			t0 = mem64[sv_p + Parser.cur]
			t1:32 = mem8[t0]
			a0 = mem64[stack + frame.tok]
			invoke _vx_mem_width
			if r0 ~= 0 then
				mem64[stack + frame.wid] = r0
				t0 = mem64[sv_p + Parser.cur]
				t1:32 = mem8[t0]
				if t1:32 ~= '[' then
					goto .pr_err_mem
				end
				a0 = sv_p
				a1 = '['
				addr.near @a2, vexpr_err_lbrack
				invoke _vx_expect
				if r0 == 0 then
					goto .pr_ret
				end
				a0 = sv_p
				invoke _vx_parse_impl
				if r0 == 0 then
					goto .pr_ret
				end
				mem64[stack + frame.ast] = r0
				a0 = sv_p
				a1 = ']'
				addr.near @a2, vexpr_err_rbrack
				invoke _vx_expect
				if r0 == 0 then
					goto .pr_ret
				end
				a0 = mem64[stack + frame.wid]
				a1 = mem64[sv_p + Parser.in_old]
				a2 = mem64[stack + frame.ast]
				invoke _vx_make_mem
				goto .pr_ret
			end
			t0 = mem64[sv_p + Parser.cur]
			t1:32 = mem8[t0]
			if t1:32 == '(' then
				a0 = sv_p
				a1 = mem64[stack + frame.tok]
				invoke _vx_parse_call
				goto .pr_ret
			end
			a0 = sv_p
			a1 = mem64[stack + frame.tok]
			invoke _vx_parse_ident_atom
			goto .pr_ret
			.pr_err_expr:
			a0 = sv_p
			addr.near @a1, vexpr_err_expr
			invoke _vx_fail
			goto .pr_ret
			.pr_err_mem:
			a0 = sv_p
			addr.near @a1, vexpr_err_mem_bad
			invoke _vx_fail
			goto .pr_ret
			.pr_err_old_nest:
			a0 = sv_p
			addr.near @a1, vexpr_err_old_nest
			invoke _vx_fail
			.pr_ret:
		end
		ret
	end

align 4
// _vx_parse_unary(arg0=Parser*) -> ret0=VExpr* or 0
_vx_parse_unary:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let sv_p @ abi.s0
		frame save abi.lr, abi.s0, locals(child: u64), align 16
			sv_p = a0
			a0 = sv_p
			addr.near @a1, vexpr_op_neg
			invoke _vx_try_op
			if r0 ~= 0 then
				a0 = sv_p
				invoke _vx_parse_unary
				if r0 == 0 then
					goto .un_ret
				end
				mem64[stack + frame.child] = r0
				a0 = VU_NEG
				a1 = mem64[stack + frame.child]
				invoke _vx_make_unary
				goto .un_ret
			end
			a0 = sv_p
			addr.near @a1, vexpr_op_bnot
			invoke _vx_try_op
			if r0 ~= 0 then
				a0 = sv_p
				invoke _vx_parse_unary
				if r0 == 0 then
					goto .un_ret
				end
				mem64[stack + frame.child] = r0
				a0 = VU_BNOT
				a1 = mem64[stack + frame.child]
				invoke _vx_make_unary
				goto .un_ret
			end
			a0 = sv_p
			addr.near @a1, vexpr_op_lnot
			invoke _vx_try_op
			if r0 ~= 0 then
				a0 = sv_p
				invoke _vx_parse_unary
				if r0 == 0 then
					goto .un_ret
				end
				mem64[stack + frame.child] = r0
				a0 = VU_LNOT
				a1 = mem64[stack + frame.child]
				invoke _vx_make_unary
				goto .un_ret
			end
			a0 = sv_p
			invoke _vx_parse_primary
			.un_ret:
		end
		ret
	end

align 4
// _vx_parse_mul(arg0=Parser*) -> ret0=VExpr* or 0
_vx_parse_mul:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let sv_p @ abi.s0
		frame save abi.lr, abi.s0, locals(lh: u64, rh: u64), align 16
			sv_p = a0
			a0 = sv_p
			invoke _vx_parse_unary
			if r0 == 0 then
				goto .mu_ret
			end
			mem64[stack + frame.lh] = r0
			.mu_lp:
			a0 = sv_p
			addr.near @a1, vexpr_op_mul
			invoke _vx_try_op
			if r0 == 0 then
				goto .mu_done
			end
			a0 = sv_p
			invoke _vx_parse_unary
			if r0 == 0 then
				goto .mu_ret
			end
			mem64[stack + frame.rh] = r0
			a0 = VB_MUL
			a1 = mem64[stack + frame.lh]
			a2 = mem64[stack + frame.rh]
			invoke _vx_make_binary
			mem64[stack + frame.lh] = r0
			goto .mu_lp
			.mu_done:
			r0 = mem64[stack + frame.lh]
			.mu_ret:
		end
		ret
	end

align 4
// _vx_parse_add(arg0=Parser*) -> ret0=VExpr* or 0
_vx_parse_add:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0
		let sv_p @ abi.s0
		frame save abi.lr, abi.s0, locals(lh: u64, rh: u64, opv: u64), align 16
			sv_p = a0
			a0 = sv_p
			invoke _vx_parse_mul
			if r0 == 0 then
				goto .ad_ret
			end
			mem64[stack + frame.lh] = r0
			.ad_lp:
			t0 = 0
			mem64[stack + frame.opv] = t0
			a0 = sv_p
			addr.near @a1, vexpr_op_add
			invoke _vx_try_op
			if r0 ~= 0 then
				t0 = VB_ADD
				mem64[stack + frame.opv] = t0
				goto .ad_match
			end
			a0 = sv_p
			addr.near @a1, vexpr_op_sub
			invoke _vx_try_op
			if r0 ~= 0 then
				t0 = VB_SUB
				mem64[stack + frame.opv] = t0
				goto .ad_match
			end
			goto .ad_done
			.ad_match:
			a0 = sv_p
			invoke _vx_parse_mul
			if r0 == 0 then
				goto .ad_ret
			end
			mem64[stack + frame.rh] = r0
			a0 = mem64[stack + frame.opv]
			a1 = mem64[stack + frame.lh]
			a2 = mem64[stack + frame.rh]
			invoke _vx_make_binary
			mem64[stack + frame.lh] = r0
			goto .ad_lp
			.ad_done:
			r0 = mem64[stack + frame.lh]
			.ad_ret:
		end
		ret
	end

align 4
// _vx_parse_shift(arg0=Parser*) -> ret0=VExpr* or 0
_vx_parse_shift:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0
		let sv_p @ abi.s0
		frame save abi.lr, abi.s0, locals(lh: u64, rh: u64, opv: u64), align 16
			sv_p = a0
			a0 = sv_p
			invoke _vx_parse_add
			if r0 == 0 then
				goto .sh_ret
			end
			mem64[stack + frame.lh] = r0
			.sh_lp:
			t0 = 0
			mem64[stack + frame.opv] = t0
			a0 = sv_p
			addr.near @a1, vexpr_op_shrs
			invoke _vx_try_op
			if r0 ~= 0 then
				t0 = VB_ASHR
				mem64[stack + frame.opv] = t0
				goto .sh_match
			end
			a0 = sv_p
			addr.near @a1, vexpr_op_shru
			invoke _vx_try_op
			if r0 ~= 0 then
				t0 = VB_LSHR
				mem64[stack + frame.opv] = t0
				goto .sh_match
			end
			a0 = sv_p
			addr.near @a1, vexpr_op_shr
			invoke _vx_try_op
			if r0 ~= 0 then
				t0 = VB_LSHR
				mem64[stack + frame.opv] = t0
				goto .sh_match
			end
			a0 = sv_p
			addr.near @a1, vexpr_op_shl
			invoke _vx_try_op
			if r0 ~= 0 then
				t0 = VB_SHL
				mem64[stack + frame.opv] = t0
				goto .sh_match
			end
			goto .sh_done
			.sh_match:
			a0 = sv_p
			invoke _vx_parse_add
			if r0 == 0 then
				goto .sh_ret
			end
			mem64[stack + frame.rh] = r0
			a0 = mem64[stack + frame.opv]
			a1 = mem64[stack + frame.lh]
			a2 = mem64[stack + frame.rh]
			invoke _vx_make_binary
			mem64[stack + frame.lh] = r0
			goto .sh_lp
			.sh_done:
			r0 = mem64[stack + frame.lh]
			.sh_ret:
		end
		ret
	end

align 4
// _vx_parse_bitand(arg0=Parser*) -> ret0=VExpr* or 0
_vx_parse_bitand:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let sv_p @ abi.s0
		frame save abi.lr, abi.s0, locals(lh: u64, rh: u64), align 16
			sv_p = a0
			a0 = sv_p
			invoke _vx_parse_shift
			if r0 == 0 then
				goto .ba_ret
			end
			mem64[stack + frame.lh] = r0
			.ba_lp:
			a0 = sv_p
			addr.near @a1, vexpr_op_band
			invoke _vx_try_op
			if r0 == 0 then
				goto .ba_done
			end
			a0 = sv_p
			invoke _vx_parse_shift
			if r0 == 0 then
				goto .ba_ret
			end
			mem64[stack + frame.rh] = r0
			a0 = VB_AND
			a1 = mem64[stack + frame.lh]
			a2 = mem64[stack + frame.rh]
			invoke _vx_make_binary
			mem64[stack + frame.lh] = r0
			goto .ba_lp
			.ba_done:
			r0 = mem64[stack + frame.lh]
			.ba_ret:
		end
		ret
	end

align 4
// _vx_parse_bitxor(arg0=Parser*) -> ret0=VExpr* or 0
_vx_parse_bitxor:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let sv_p @ abi.s0
		frame save abi.lr, abi.s0, locals(lh: u64, rh: u64), align 16
			sv_p = a0
			a0 = sv_p
			invoke _vx_parse_bitand
			if r0 == 0 then
				goto .bx_ret
			end
			mem64[stack + frame.lh] = r0
			.bx_lp:
			a0 = sv_p
			addr.near @a1, vexpr_op_bxor
			invoke _vx_try_op
			if r0 == 0 then
				goto .bx_done
			end
			a0 = sv_p
			invoke _vx_parse_bitand
			if r0 == 0 then
				goto .bx_ret
			end
			mem64[stack + frame.rh] = r0
			a0 = VB_XOR
			a1 = mem64[stack + frame.lh]
			a2 = mem64[stack + frame.rh]
			invoke _vx_make_binary
			mem64[stack + frame.lh] = r0
			goto .bx_lp
			.bx_done:
			r0 = mem64[stack + frame.lh]
			.bx_ret:
		end
		ret
	end

align 4
// _vx_parse_bitor(arg0=Parser*) -> ret0=VExpr* or 0
_vx_parse_bitor:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let sv_p @ abi.s0
		frame save abi.lr, abi.s0, locals(lh: u64, rh: u64), align 16
			sv_p = a0
			a0 = sv_p
			invoke _vx_parse_bitxor
			if r0 == 0 then
				goto .bo_ret
			end
			mem64[stack + frame.lh] = r0
			.bo_lp:
			a0 = sv_p
			addr.near @a1, vexpr_op_bor
			invoke _vx_try_op
			if r0 == 0 then
				goto .bo_done
			end
			a0 = sv_p
			invoke _vx_parse_bitxor
			if r0 == 0 then
				goto .bo_ret
			end
			mem64[stack + frame.rh] = r0
			a0 = VB_OR
			a1 = mem64[stack + frame.lh]
			a2 = mem64[stack + frame.rh]
			invoke _vx_make_binary
			mem64[stack + frame.lh] = r0
			goto .bo_lp
			.bo_done:
			r0 = mem64[stack + frame.lh]
			.bo_ret:
		end
		ret
	end

align 4
// _vx_parse_cmp(arg0=Parser*) -> ret0=VExpr* or 0
_vx_parse_cmp:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0
		let sv_p @ abi.s0
		frame save abi.lr, abi.s0, locals(lh: u64, rh: u64, opv: u64), align 16
			sv_p = a0
			a0 = sv_p
			invoke _vx_parse_bitor
			if r0 == 0 then
				goto .cm_ret
			end
			mem64[stack + frame.lh] = r0
			.cm_lp:
			t0 = 0
			mem64[stack + frame.opv] = t0
			a0 = sv_p
			addr.near @a1, vexpr_op_ule
			invoke _vx_try_op
			if r0 ~= 0 then
				t0 = VB_ULE
				mem64[stack + frame.opv] = t0
				goto .cm_match
			end
			a0 = sv_p
			addr.near @a1, vexpr_op_uge
			invoke _vx_try_op
			if r0 ~= 0 then
				t0 = VB_UGE
				mem64[stack + frame.opv] = t0
				goto .cm_match
			end
			a0 = sv_p
			addr.near @a1, vexpr_op_sle
			invoke _vx_try_op
			if r0 ~= 0 then
				t0 = VB_SLE
				mem64[stack + frame.opv] = t0
				goto .cm_match
			end
			a0 = sv_p
			addr.near @a1, vexpr_op_sge
			invoke _vx_try_op
			if r0 ~= 0 then
				t0 = VB_SGE
				mem64[stack + frame.opv] = t0
				goto .cm_match
			end
			a0 = sv_p
			addr.near @a1, vexpr_op_ult
			invoke _vx_try_op
			if r0 ~= 0 then
				t0 = VB_ULT
				mem64[stack + frame.opv] = t0
				goto .cm_match
			end
			a0 = sv_p
			addr.near @a1, vexpr_op_ugt
			invoke _vx_try_op
			if r0 ~= 0 then
				t0 = VB_UGT
				mem64[stack + frame.opv] = t0
				goto .cm_match
			end
			a0 = sv_p
			addr.near @a1, vexpr_op_slt
			invoke _vx_try_op
			if r0 ~= 0 then
				t0 = VB_SLT
				mem64[stack + frame.opv] = t0
				goto .cm_match
			end
			a0 = sv_p
			addr.near @a1, vexpr_op_sgt
			invoke _vx_try_op
			if r0 ~= 0 then
				t0 = VB_SGT
				mem64[stack + frame.opv] = t0
				goto .cm_match
			end
			a0 = sv_p
			addr.near @a1, vexpr_op_eq
			invoke _vx_try_op
			if r0 ~= 0 then
				t0 = VB_EQ
				mem64[stack + frame.opv] = t0
				goto .cm_match
			end
			a0 = sv_p
			addr.near @a1, vexpr_op_ne
			invoke _vx_try_op
			if r0 ~= 0 then
				t0 = VB_NE
				mem64[stack + frame.opv] = t0
				goto .cm_match
			end
			a0 = sv_p
			addr.near @a1, vexpr_op_ne2
			invoke _vx_try_op
			if r0 ~= 0 then
				t0 = VB_NE
				mem64[stack + frame.opv] = t0
				goto .cm_match
			end
			goto .cm_done
			.cm_match:
			a0 = sv_p
			invoke _vx_parse_bitor
			if r0 == 0 then
				goto .cm_ret
			end
			mem64[stack + frame.rh] = r0
			a0 = mem64[stack + frame.opv]
			a1 = mem64[stack + frame.lh]
			a2 = mem64[stack + frame.rh]
			invoke _vx_make_binary
			mem64[stack + frame.lh] = r0
			goto .cm_lp
			.cm_done:
			r0 = mem64[stack + frame.lh]
			.cm_ret:
		end
		ret
	end

align 4
// _vx_parse_land(arg0=Parser*) -> ret0=VExpr* or 0
_vx_parse_land:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let sv_p @ abi.s0
		frame save abi.lr, abi.s0, locals(lh: u64, rh: u64), align 16
			sv_p = a0
			a0 = sv_p
			invoke _vx_parse_cmp
			if r0 == 0 then
				goto .la_ret
			end
			mem64[stack + frame.lh] = r0
			.la_lp:
			a0 = sv_p
			addr.near @a1, vexpr_op_land
			invoke _vx_try_op
			if r0 == 0 then
				goto .la_done
			end
			a0 = sv_p
			invoke _vx_parse_cmp
			if r0 == 0 then
				goto .la_ret
			end
			mem64[stack + frame.rh] = r0
			a0 = VB_LAND
			a1 = mem64[stack + frame.lh]
			a2 = mem64[stack + frame.rh]
			invoke _vx_make_binary
			mem64[stack + frame.lh] = r0
			goto .la_lp
			.la_done:
			r0 = mem64[stack + frame.lh]
			.la_ret:
		end
		ret
	end

align 4
// _vx_parse_lor(arg0=Parser*) -> ret0=VExpr* or 0
_vx_parse_lor:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let sv_p @ abi.s0
		frame save abi.lr, abi.s0, locals(lh: u64, rh: u64), align 16
			sv_p = a0
			a0 = sv_p
			invoke _vx_parse_land
			if r0 == 0 then
				goto .lo_ret
			end
			mem64[stack + frame.lh] = r0
			.lo_lp:
			a0 = sv_p
			addr.near @a1, vexpr_op_lor
			invoke _vx_try_op
			if r0 == 0 then
				goto .lo_done
			end
			a0 = sv_p
			invoke _vx_parse_land
			if r0 == 0 then
				goto .lo_ret
			end
			mem64[stack + frame.rh] = r0
			a0 = VB_LOR
			a1 = mem64[stack + frame.lh]
			a2 = mem64[stack + frame.rh]
			invoke _vx_make_binary
			mem64[stack + frame.lh] = r0
			goto .lo_lp
			.lo_done:
			r0 = mem64[stack + frame.lh]
			.lo_ret:
		end
		ret
	end

align 4
// _vx_parse_impl(arg0=Parser*) -> ret0=VExpr* or 0
_vx_parse_impl:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let sv_p @ abi.s0
		frame save abi.lr, abi.s0, locals(lh: u64, rh: u64), align 16
			sv_p = a0
			a0 = sv_p
			invoke _vx_parse_lor
			if r0 == 0 then
				goto .im_ret
			end
			mem64[stack + frame.lh] = r0
			a0 = sv_p
			addr.near @a1, vexpr_op_impl
			invoke _vx_try_op
			if r0 == 0 then
				r0 = mem64[stack + frame.lh]
				goto .im_ret
			end
			a0 = sv_p
			invoke _vx_parse_impl
			if r0 == 0 then
				goto .im_ret
			end
			mem64[stack + frame.rh] = r0
			a0 = VB_IMP
			a1 = mem64[stack + frame.lh]
			a2 = mem64[stack + frame.rh]
			invoke _vx_make_binary
			.im_ret:
		end
		ret
	end

// ============================================================================
// Public Parser Entry Points
// ============================================================================

align 4
// _vx_parse_list(arg0=text, arg1=mod_idx, arg2=out_ptr, arg3=count, arg4=err_out) -> ret0=1/0
_vx_parse_list:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, locals(text: u64, modv: u64, px: u64, out: u64, cnt: u64, i: u64, erp: u64), align 16
			mem64[stack + frame.text] = a0
			mem64[stack + frame.modv] = a1
			mem64[stack + frame.out] = a2
			mem64[stack + frame.cnt] = a3
			mem64[stack + frame.erp] = a4
			a0 = Parser.SIZE
			invoke sys.alloc
			mem64[stack + frame.px] = r0
			t0 = mem64[stack + frame.text]
			mem64[r0 + Parser.cur] = t0
			t0 = mem64[stack + frame.modv]
			mem64[r0 + Parser.mod_idx] = t0
			t0 = 0
			mem64[r0 + Parser.err] = t0
			mem64[r0 + Parser.in_old] = t0
			mem64[r0 + Parser.bindings] = t0
			mem64[stack + frame.i] = t0
			.pl_lp:
			t0 = mem64[stack + frame.i]
			t1 = mem64[stack + frame.cnt]
			if t0 >=u t1 then
				goto .pl_eof
			end
			if t0 ~= 0 then
				a0 = mem64[stack + frame.px]
				a1 = ','
				addr.near @a2, vexpr_err_comma
				invoke _vx_expect
				if r0 == 0 then
					goto .pl_fail
				end
			end
			a0 = mem64[stack + frame.px]
			invoke _vx_parse_impl
			if r0 == 0 then
				goto .pl_fail
			end
			t0 = mem64[stack + frame.i]
			t1 = t0
			t1 <<= 3
			t0 = mem64[stack + frame.out]
			t1 += t0
			mem64[t1] = r0
			t0 = mem64[stack + frame.i]
			t0 += 1
			mem64[stack + frame.i] = t0
			goto .pl_lp
			.pl_eof:
			a0 = mem64[stack + frame.px]
			invoke _vx_skip_ws
			t0 = mem64[stack + frame.px]
			t0 = mem64[t0 + Parser.cur]
			t1:32 = mem8[t0]
			if t1:32 ~= 0 then
				a0 = mem64[stack + frame.px]
				addr.near @a1, vexpr_err_trailing
				invoke _vx_fail
				goto .pl_fail
			end
			r0 = 1
			goto .pl_ret
			.pl_fail:
			t0 = mem64[stack + frame.px]
			t0 = mem64[t0 + Parser.err]
			if t0 == 0 then
				addr.near @t0, vexpr_err_expr
			end
			t1 = mem64[stack + frame.erp]
			if t1 ~= 0 then
				mem64[t1] = t0
			end
			r0 = 0
			.pl_ret:
		end
		ret
	end

align 4
// parse_pred(arg0=text_cstr, arg1=mod_idx, arg2=err_out_ptr) -> ret0=VExpr* or 0
parse_pred:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, locals(text: u64, modv: u64, erp: u64, px: u64, ast: u64), align 16
			mem64[stack + frame.text] = a0
			mem64[stack + frame.modv] = a1
			mem64[stack + frame.erp] = a2
			a0 = Parser.SIZE
			invoke sys.alloc
			mem64[stack + frame.px] = r0
			t0 = mem64[stack + frame.text]
			mem64[r0 + Parser.cur] = t0
			t0 = mem64[stack + frame.modv]
			mem64[r0 + Parser.mod_idx] = t0
			t0 = 0
			mem64[r0 + Parser.err] = t0
			mem64[r0 + Parser.in_old] = t0
			mem64[r0 + Parser.bindings] = t0
			a0 = mem64[stack + frame.px]
			invoke _vx_parse_impl
			if r0 == 0 then
				goto .pp_fail
			end
			mem64[stack + frame.ast] = r0
			a0 = mem64[stack + frame.px]
			invoke _vx_skip_ws
			t0 = mem64[stack + frame.px]
			t0 = mem64[t0 + Parser.cur]
			t1:32 = mem8[t0]
			if t1:32 ~= 0 then
				a0 = mem64[stack + frame.px]
				addr.near @a1, vexpr_err_trailing
				invoke _vx_fail
				goto .pp_fail
			end
			r0 = mem64[stack + frame.ast]
			goto .pp_ret
			.pp_fail:
			t0 = mem64[stack + frame.px]
			t0 = mem64[t0 + Parser.err]
			if t0 == 0 then
				addr.near @t0, vexpr_err_expr
			end
			t1 = mem64[stack + frame.erp]
			if t1 ~= 0 then
				mem64[t1] = t0
			end
			r0 = 0
			.pp_ret:
		end
		ret
	end

align 4
// parse_region_pair(arg0=text, arg1=mod_idx, arg2=out_pair, arg3=err_out) -> ret0=1/0
parse_region_pair:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0
		let sv_er @ abi.s0
		frame save abi.lr, abi.s0, align 16
			sv_er = a3
			a3 = 2
			a4 = sv_er
			invoke _vx_parse_list
		end
		ret
	end

align 4
// parse_disjoint_quad(arg0=text, arg1=mod_idx, arg2=out_quad, arg3=err_out) -> ret0=1/0
parse_disjoint_quad:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0
		let sv_er @ abi.s0
		frame save abi.lr, abi.s0, align 16
			sv_er = a3
			a3 = 4
			a4 = sv_er
			invoke _vx_parse_list
		end
		ret
	end

// ============================================================================
// SMT Emission Static Fragments
// ============================================================================

vexpr_s_reg32_p:    byte "(concat #x00000000 ((_ extract 31 0) ", 0
vexpr_s_bvone:      byte "#x0000000000000001", 0
vexpr_s_bvzero:     byte "#x0000000000000000", 0
vexpr_s_not_eq_p:   byte "(not (= ", 0
vexpr_s_not_eq_s:   byte " #x0000000000000000))", 0
vexpr_s_ite_p:      byte "(ite ", 0
vexpr_s_not_p:      byte "(not ", 0

vexpr_s_mem_let_p:  byte "(let ((_a ", 0
vexpr_s_mem_let_s:  byte ")) ", 0
vexpr_s_mem_c1:     byte "(concat #x00000000000000 ", 0
vexpr_s_mem_c2:     byte "(concat #x000000000000 ", 0
vexpr_s_mem_c4:     byte "(concat #x00000000 ", 0
vexpr_s_mem_c8:     byte "(concat ", 0
vexpr_s_select_p:   byte "(select ", 0
vexpr_s_bvadd_a_p:  byte " (bvadd _a ", 0
vexpr_s_select_a_s: byte " _a)", 0
vexpr_s_bvadd_close: byte "))", 0

vexpr_s_bvneg_p:    byte "(bvneg ", 0
vexpr_s_bvnot_p:    byte "(bvnot ", 0
vexpr_s_zext8_p:    byte "((_ zero_extend 56) ((_ extract 7 0) ", 0
vexpr_s_zext16_p:   byte "((_ zero_extend 48) ((_ extract 15 0) ", 0
vexpr_s_zext32_p:   byte "((_ zero_extend 32) ((_ extract 31 0) ", 0
vexpr_s_sext8_p:    byte "((_ sign_extend 56) ((_ extract 7 0) ", 0
vexpr_s_sext16_p:   byte "((_ sign_extend 48) ((_ extract 15 0) ", 0
vexpr_s_sext32_p:   byte "((_ sign_extend 32) ((_ extract 31 0) ", 0

vexpr_s_eq_p:       byte "(= ", 0
vexpr_s_ne_p:       byte "(not (= ", 0
vexpr_s_ult_p:      byte "(bvult ", 0
vexpr_s_ule_p:      byte "(bvule ", 0
vexpr_s_ugt_p:      byte "(bvugt ", 0
vexpr_s_uge_p:      byte "(bvuge ", 0
vexpr_s_slt_p:      byte "(bvslt ", 0
vexpr_s_sle_p:      byte "(bvsle ", 0
vexpr_s_sgt_p:      byte "(bvsgt ", 0
vexpr_s_sge_p:      byte "(bvsge ", 0
vexpr_s_and_p:      byte "(and ", 0
vexpr_s_or_p:       byte "(or ", 0
vexpr_s_imp_p:      byte "(=> ", 0
vexpr_s_bvand_p:    byte "(bvand ", 0
vexpr_s_shift_s:    byte " #x000000000000003f)", 0

vexpr_s_uadd_p:     byte "(= ((_ extract 64 64) (bvadd ((_ zero_extend 1) ", 0
vexpr_s_uadd_m:     byte ") ((_ zero_extend 1) ", 0
vexpr_s_uadd_s:     byte "))) #b0)", 0
vexpr_s_sadd_p:     byte "(let ((_s (bvadd ((_ sign_extend 1) ", 0
vexpr_s_sadd_m:     byte ") ((_ sign_extend 1) ", 0
vexpr_s_sadd_s:     byte ")))) (= ((_ extract 64 64) _s) ((_ extract 63 63) _s)))", 0
vexpr_s_umul_p:     byte "(= ((_ extract 127 64) (bvmul ((_ zero_extend 64) ", 0
vexpr_s_umul_m:     byte ") ((_ zero_extend 64) ", 0
vexpr_s_umul_s:     byte "))) #x0000000000000000)", 0
vexpr_s_smul_p:     byte "(let ((_p (bvmul ((_ sign_extend 64) ", 0
vexpr_s_smul_m:     byte ") ((_ sign_extend 64) ", 0
vexpr_s_smul_s:     byte ")))) (= _p ((_ sign_extend 64) ((_ extract 63 0) _p))))", 0

vexpr_s_ir_p1:      byte "(let ((_a ", 0
vexpr_s_ir_p2:      byte ") (_b ", 0
vexpr_s_ir_p3:      byte ") (_l ", 0
vexpr_s_ir_s:       byte ")) (let ((_e (bvadd _b _l))) (and (bvuge _e _b) (bvuge _a _b) (bvult _a _e))))", 0

vexpr_s_dj_p1:      byte "(let ((_b1 ", 0
vexpr_s_dj_p2:      byte ") (_l1 ", 0
vexpr_s_dj_p3:      byte ") (_b2 ", 0
vexpr_s_dj_p4:      byte ") (_l2 ", 0
vexpr_s_dj_s:       byte ")) (let ((_e1 (bvadd _b1 _l1)) (_e2 (bvadd _b2 _l2))) (and (bvuge _e1 _b1) (bvuge _e2 _b2) (or (= _l1 #x0000000000000000) (= _l2 #x0000000000000000) (bvule _e1 _b2) (bvule _e2 _b1)))))", 0

// CLZ64
vexpr_s_clz_x_p:    byte "(let ((_x ", 0
vexpr_s_clz_a:      byte ")) (ite (= _x #x0000000000000000) #x0000000000000040 ", 0
vexpr_s_clz_b:      byte "(let ((_t1 (bvult _x #x0000000100000000))) (let ((_q1 (ite _t1 (bvshl _x #x0000000000000020) _x))) ", 0
vexpr_s_clz_c:      byte "(let ((_t2 (bvult _q1 #x0001000000000000))) (let ((_q2 (ite _t2 (bvshl _q1 #x0000000000000010) _q1))) ", 0
vexpr_s_clz_d:      byte "(let ((_t3 (bvult _q2 #x0100000000000000))) (let ((_q3 (ite _t3 (bvshl _q2 #x0000000000000008) _q2))) ", 0
vexpr_s_clz_e:      byte "(let ((_t4 (bvult _q3 #x1000000000000000))) (let ((_q4 (ite _t4 (bvshl _q3 #x0000000000000004) _q3))) ", 0
vexpr_s_clz_f:      byte "(let ((_t5 (bvult _q4 #x4000000000000000))) (let ((_q5 (ite _t5 (bvshl _q4 #x0000000000000002) _q4))) ", 0
vexpr_s_clz_g:      byte "(let ((_t6 (bvult _q5 #x8000000000000000))) (bvadd (ite _t1 #x0000000000000020 #x0000000000000000) (bvadd (ite _t2 #x0000000000000010 #x0000000000000000) (bvadd (ite _t3 #x0000000000000008 #x0000000000000000) (bvadd (ite _t4 #x0000000000000004 #x0000000000000000) (bvadd (ite _t5 #x0000000000000002 #x0000000000000000) (ite _t6 #x0000000000000001 #x0000000000000000)", 0
vexpr_s_clz_s:      byte "))))))))))))))))))", 0

// CTZ64
vexpr_s_ctz_x_p:    byte "(let ((_x ", 0
vexpr_s_ctz_a:      byte ")) (ite (= _x #x0000000000000000) #x0000000000000040 ", 0
vexpr_s_ctz_b:      byte "(let ((_t1 (= (bvand _x #x00000000ffffffff) #x0000000000000000))) (let ((_q1 (ite _t1 (bvlshr _x #x0000000000000020) _x))) ", 0
vexpr_s_ctz_c:      byte "(let ((_t2 (= (bvand _q1 #x000000000000ffff) #x0000000000000000))) (let ((_q2 (ite _t2 (bvlshr _q1 #x0000000000000010) _q1))) ", 0
vexpr_s_ctz_d:      byte "(let ((_t3 (= (bvand _q2 #x00000000000000ff) #x0000000000000000))) (let ((_q3 (ite _t3 (bvlshr _q2 #x0000000000000008) _q2))) ", 0
vexpr_s_ctz_e:      byte "(let ((_t4 (= (bvand _q3 #x000000000000000f) #x0000000000000000))) (let ((_q4 (ite _t4 (bvlshr _q3 #x0000000000000004) _q3))) ", 0
vexpr_s_ctz_f:      byte "(let ((_t5 (= (bvand _q4 #x0000000000000003) #x0000000000000000))) (let ((_q5 (ite _t5 (bvlshr _q4 #x0000000000000002) _q4))) ", 0
vexpr_s_ctz_g:      byte "(let ((_t6 (= (bvand _q5 #x0000000000000001) #x0000000000000000))) (bvadd (ite _t1 #x0000000000000020 #x0000000000000000) (bvadd (ite _t2 #x0000000000000010 #x0000000000000000) (bvadd (ite _t3 #x0000000000000008 #x0000000000000000) (bvadd (ite _t4 #x0000000000000004 #x0000000000000000) (bvadd (ite _t5 #x0000000000000002 #x0000000000000000) (ite _t6 #x0000000000000001 #x0000000000000000)", 0
vexpr_s_ctz_s:      byte "))))))))))))))))))", 0

// POPCNT64 (6-step SWAR, bvand/bvlshr/bvadd only)
vexpr_s_pc_x_p:     byte "(let ((_x ", 0
vexpr_s_pc_a:       byte ")) (let ((_p1 (bvadd (bvand _x #x5555555555555555) (bvand (bvlshr _x #x0000000000000001) #x5555555555555555)))) ", 0
vexpr_s_pc_b:       byte "(let ((_p2 (bvadd (bvand _p1 #x3333333333333333) (bvand (bvlshr _p1 #x0000000000000002) #x3333333333333333)))) ", 0
vexpr_s_pc_c:       byte "(let ((_p3 (bvadd (bvand _p2 #x0f0f0f0f0f0f0f0f) (bvand (bvlshr _p2 #x0000000000000004) #x0f0f0f0f0f0f0f0f)))) ", 0
vexpr_s_pc_d:       byte "(let ((_p4 (bvadd (bvand _p3 #x00ff00ff00ff00ff) (bvand (bvlshr _p3 #x0000000000000008) #x00ff00ff00ff00ff)))) ", 0
vexpr_s_pc_e:       byte "(let ((_p5 (bvadd (bvand _p4 #x0000ffff0000ffff) (bvand (bvlshr _p4 #x0000000000000010) #x0000ffff0000ffff)))) ", 0
vexpr_s_pc_f:       byte "(let ((_p6 (bvadd (bvand _p5 #x00000000ffffffff) (bvand (bvlshr _p5 #x0000000000000020) #x00000000ffffffff)))) ", 0
vexpr_s_pc_body:    byte "_p6", 0
vexpr_s_pc_s:       byte ")))))))", 0

// ============================================================================
// SMT Emitters
// ============================================================================

align 4
// _vx_emit_reg(arg0=StrBuf*, arg1=VExpr*, arg2=EmitEnv*)
_vx_emit_reg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let sv_sb @ abi.s0, sv_ex @ abi.s1, sv_env @ abi.s2, sv_id @ abi.s3, sv_ver @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			sv_sb = a0
			sv_ex = a1
			sv_env = a2
			sv_id = mem64[sv_ex + VExpr.val]
			t0 = mem64[sv_ex + VExpr.is_old]
			if t0 == 0 then
				t0 = mem64[sv_env + EmitEnv.cur_regs]
			else
				t0 = mem64[sv_env + EmitEnv.old_regs]
			end
			t1 = sv_id
			t1 <<= 3
			t1 += t0
			sv_ver = mem64[t1]
			t0 = mem64[sv_ex + VExpr.op]
			if t0 == 32 then
				a0 = sv_sb
				addr.near @a1, vexpr_s_reg32_p
				invoke sb_puts
				a0 = sv_sb
				a1 = sv_id
				a2 = sv_ver
				invoke sb_put_reg_ssa
				a0 = sv_sb
				addr.near @a1, vexpr_s_rparen2
				invoke sb_puts
			else
				a0 = sv_sb
				a1 = sv_id
				a2 = sv_ver
				invoke sb_put_reg_ssa
			end
		end
		ret
	end

align 4
// _vx_emit_select(arg0=StrBuf*, arg1=mem_ver, arg2=byte_offset)
_vx_emit_select:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let sv_sb @ abi.s0, sv_ver @ abi.s1, sv_off @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			sv_sb = a0
			sv_ver = a1
			sv_off = a2
			a0 = sv_sb
			addr.near @a1, vexpr_s_select_p
			invoke sb_puts
			a0 = sv_sb
			a1 = sv_ver
			invoke sb_put_mem_ssa
			if sv_off == 0 then
				a0 = sv_sb
				addr.near @a1, vexpr_s_select_a_s
				invoke sb_puts
			else
				a0 = sv_sb
				addr.near @a1, vexpr_s_bvadd_a_p
				invoke sb_puts
				a0 = sv_sb
				a1 = sv_off
				invoke sb_put_hex64
				a0 = sv_sb
				addr.near @a1, vexpr_s_bvadd_close
				invoke sb_puts
			end
		end
		ret
	end

align 4
// emit_mem_load_bv(arg0=StrBuf*, arg1=mem_ver, arg2=addr_expr, arg3=width, arg4=EmitEnv*)
emit_mem_load_bv:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0
		let sv_sb @ abi.s0, sv_ver @ abi.s1, sv_addr @ abi.s2, sv_wid @ abi.s3, sv_env @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(i: u64), align 16
			sv_sb = a0
			sv_ver = a1
			sv_addr = a2
			sv_wid = a3
			sv_env = a4
			a0 = sv_sb
			addr.near @a1, vexpr_s_mem_let_p
			invoke sb_puts
			a0 = sv_sb
			a1 = sv_addr
			a2 = sv_env
			invoke emit_smt_bv64
			a0 = sv_sb
			addr.near @a1, vexpr_s_mem_let_s
			invoke sb_puts
			a0 = sv_sb
			if sv_wid == 1 then
				addr.near @a1, vexpr_s_mem_c1
				invoke sb_puts
			else
				if sv_wid == 2 then
					addr.near @a1, vexpr_s_mem_c2
					invoke sb_puts
				else
					if sv_wid == 4 then
						addr.near @a1, vexpr_s_mem_c4
						invoke sb_puts
					else
						addr.near @a1, vexpr_s_mem_c8
						invoke sb_puts
					end
				end
			end
			mem64[stack + frame.i] = sv_wid
			.ml_lp:
			t0 = mem64[stack + frame.i]
			if t0 == 0 then
				goto .ml_done
			end
			t0 -= 1
			mem64[stack + frame.i] = t0
			a0 = sv_sb
			a1 = sv_ver
			a2 = t0
			invoke _vx_emit_select
			t0 = mem64[stack + frame.i]
			if t0 ~= 0 then
				a0 = sv_sb
				addr.near @a1, vexpr_s_space
				invoke sb_puts
			end
			goto .ml_lp
			.ml_done:
			a0 = sv_sb
			addr.near @a1, vexpr_s_rparen2
			invoke sb_puts
		end
		ret
	end

align 4
// _vx_emit_mem(arg0=StrBuf*, arg1=VExpr*, arg2=EmitEnv*)
_vx_emit_mem:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1
		let sv_sb @ abi.s0, sv_wid @ abi.s1, sv_env @ abi.s2, sv_ver @ abi.s3, sv_addr @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			sv_sb = a0
			sv_env = a2
			t0 = mem64[a1 + VExpr.is_old]
			if t0 == 0 then
				t1 = mem64[sv_env + EmitEnv.cur_mem]
			else
				t1 = mem64[sv_env + EmitEnv.old_mem]
			end
			sv_ver = t1
			sv_addr = mem64[a1 + VExpr.a]
			sv_wid = mem64[a1 + VExpr.op]
			a0 = sv_sb
			a1 = sv_ver
			a2 = sv_addr
			a3 = sv_wid
			a4 = sv_env
			invoke emit_mem_load_bv
		end
		ret
	end

align 4
// _vx_emit_unary_bv(arg0=StrBuf*, arg1=VExpr*, arg2=EmitEnv*)
_vx_emit_unary_bv:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0
		let sv_sb @ abi.s0, sv_ex @ abi.s1, sv_env @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(opv: u64, child: u64), align 16
			sv_sb = a0
			sv_ex = a1
			sv_env = a2
			t0 = mem64[sv_ex + VExpr.op]
			mem64[stack + frame.opv] = t0
			t0 = mem64[sv_ex + VExpr.a]
			mem64[stack + frame.child] = t0
			t0 = mem64[stack + frame.opv]
			if t0 == VU_NEG then
				a0 = sv_sb
				addr.near @a1, vexpr_s_bvneg_p
				invoke sb_puts
				goto .ub_emit_child_p
			end
			if t0 == VU_BNOT then
				a0 = sv_sb
				addr.near @a1, vexpr_s_bvnot_p
				invoke sb_puts
				goto .ub_emit_child_p
			end
			if t0 == VU_ZEXT8 then
				a0 = sv_sb
				addr.near @a1, vexpr_s_zext8_p
				invoke sb_puts
				goto .ub_emit_child_p
			end
			if t0 == VU_ZEXT16 then
				a0 = sv_sb
				addr.near @a1, vexpr_s_zext16_p
				invoke sb_puts
				goto .ub_emit_child_p
			end
			if t0 == VU_ZEXT32 then
				a0 = sv_sb
				addr.near @a1, vexpr_s_zext32_p
				invoke sb_puts
				goto .ub_emit_child_p
			end
			if t0 == VU_SEXT8 then
				a0 = sv_sb
				addr.near @a1, vexpr_s_sext8_p
				invoke sb_puts
				goto .ub_emit_child_p
			end
			if t0 == VU_SEXT16 then
				a0 = sv_sb
				addr.near @a1, vexpr_s_sext16_p
				invoke sb_puts
				goto .ub_emit_child_p
			end
			if t0 == VU_SEXT32 then
				a0 = sv_sb
				addr.near @a1, vexpr_s_sext32_p
				invoke sb_puts
				goto .ub_emit_child_p
			end
			if t0 == VU_CLZ64 then
				a0 = sv_sb
				a1 = mem64[stack + frame.child]
				a2 = sv_env
				invoke _vx_emit_clz
				goto .ub_done
			end
			if t0 == VU_CTZ64 then
				a0 = sv_sb
				a1 = mem64[stack + frame.child]
				a2 = sv_env
				invoke _vx_emit_ctz
				goto .ub_done
			end
			if t0 == VU_POPCNT64 then
				a0 = sv_sb
				a1 = mem64[stack + frame.child]
				a2 = sv_env
				invoke _vx_emit_popcnt
				goto .ub_done
			end
			goto .ub_done
			.ub_emit_child_p:
			a0 = sv_sb
			a1 = mem64[stack + frame.child]
			a2 = sv_env
			invoke emit_smt_bv64
			t0 = mem64[stack + frame.opv]
			if t0 == VU_NEG then
				a0 = sv_sb
				addr.near @a1, vexpr_s_rparen
				invoke sb_puts
			else
				if t0 == VU_BNOT then
					a0 = sv_sb
					addr.near @a1, vexpr_s_rparen
					invoke sb_puts
				else
					a0 = sv_sb
					addr.near @a1, vexpr_s_rparen2
					invoke sb_puts
				end
			end
			.ub_done:
		end
		ret
	end

align 4
// _vx_emit_clz(arg0=StrBuf*, arg1=child_expr, arg2=EmitEnv*)
_vx_emit_clz:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let sv_sb @ abi.s0, sv_ch @ abi.s1, sv_env @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			sv_sb = a0
			sv_ch = a1
			sv_env = a2
			a0 = sv_sb
			addr.near @a1, vexpr_s_clz_x_p
			invoke sb_puts
			a0 = sv_sb
			a1 = sv_ch
			a2 = sv_env
			invoke emit_smt_bv64
			a0 = sv_sb
			addr.near @a1, vexpr_s_clz_a
			invoke sb_puts
			a0 = sv_sb
			addr.near @a1, vexpr_s_clz_b
			invoke sb_puts
			a0 = sv_sb
			addr.near @a1, vexpr_s_clz_c
			invoke sb_puts
			a0 = sv_sb
			addr.near @a1, vexpr_s_clz_d
			invoke sb_puts
			a0 = sv_sb
			addr.near @a1, vexpr_s_clz_e
			invoke sb_puts
			a0 = sv_sb
			addr.near @a1, vexpr_s_clz_f
			invoke sb_puts
			a0 = sv_sb
			addr.near @a1, vexpr_s_clz_g
			invoke sb_puts
			a0 = sv_sb
			addr.near @a1, vexpr_s_clz_s
			invoke sb_puts
		end
		ret
	end

align 4
// _vx_emit_ctz(arg0=StrBuf*, arg1=child_expr, arg2=EmitEnv*)
_vx_emit_ctz:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let sv_sb @ abi.s0, sv_ch @ abi.s1, sv_env @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			sv_sb = a0
			sv_ch = a1
			sv_env = a2
			a0 = sv_sb
			addr.near @a1, vexpr_s_ctz_x_p
			invoke sb_puts
			a0 = sv_sb
			a1 = sv_ch
			a2 = sv_env
			invoke emit_smt_bv64
			a0 = sv_sb
			addr.near @a1, vexpr_s_ctz_a
			invoke sb_puts
			a0 = sv_sb
			addr.near @a1, vexpr_s_ctz_b
			invoke sb_puts
			a0 = sv_sb
			addr.near @a1, vexpr_s_ctz_c
			invoke sb_puts
			a0 = sv_sb
			addr.near @a1, vexpr_s_ctz_d
			invoke sb_puts
			a0 = sv_sb
			addr.near @a1, vexpr_s_ctz_e
			invoke sb_puts
			a0 = sv_sb
			addr.near @a1, vexpr_s_ctz_f
			invoke sb_puts
			a0 = sv_sb
			addr.near @a1, vexpr_s_ctz_g
			invoke sb_puts
			a0 = sv_sb
			addr.near @a1, vexpr_s_ctz_s
			invoke sb_puts
		end
		ret
	end

align 4
// _vx_emit_popcnt(arg0=StrBuf*, arg1=child_expr, arg2=EmitEnv*)
_vx_emit_popcnt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let sv_sb @ abi.s0, sv_ch @ abi.s1, sv_env @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			sv_sb = a0
			sv_ch = a1
			sv_env = a2
			a0 = sv_sb
			addr.near @a1, vexpr_s_pc_x_p
			invoke sb_puts
			a0 = sv_sb
			a1 = sv_ch
			a2 = sv_env
			invoke emit_smt_bv64
			a0 = sv_sb
			addr.near @a1, vexpr_s_pc_a
			invoke sb_puts
			a0 = sv_sb
			addr.near @a1, vexpr_s_pc_b
			invoke sb_puts
			a0 = sv_sb
			addr.near @a1, vexpr_s_pc_c
			invoke sb_puts
			a0 = sv_sb
			addr.near @a1, vexpr_s_pc_d
			invoke sb_puts
			a0 = sv_sb
			addr.near @a1, vexpr_s_pc_e
			invoke sb_puts
			a0 = sv_sb
			addr.near @a1, vexpr_s_pc_f
			invoke sb_puts
			a0 = sv_sb
			addr.near @a1, vexpr_s_pc_body
			invoke sb_puts
			a0 = sv_sb
			addr.near @a1, vexpr_s_pc_s
			invoke sb_puts
		end
		ret
	end

align 4
// _vx_emit_binary_bv(arg0=StrBuf*, arg1=VExpr*, arg2=EmitEnv*)
_vx_emit_binary_bv:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let sv_sb @ abi.s0, sv_ex @ abi.s1, sv_env @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(opv: u64, lh: u64, rh: u64, nm: u64), align 16
			sv_sb = a0
			sv_ex = a1
			sv_env = a2
			t0 = mem64[sv_ex + VExpr.op]
			mem64[stack + frame.opv] = t0
			t1 = mem64[sv_ex + VExpr.a]
			mem64[stack + frame.lh] = t1
			t1 = mem64[sv_ex + VExpr.b]
			mem64[stack + frame.rh] = t1
			t0 = mem64[stack + frame.opv]
			t0 -= 1
			t0 <<= 3
			addr.near @t1, vexpr_bv_ops
			t0 += t1
			t0 = mem64[t0]
			t0 += t1
			mem64[stack + frame.nm] = t0
			a0 = sv_sb
			addr.near @a1, vexpr_s_lparen
			invoke sb_puts
			a0 = sv_sb
			a1 = mem64[stack + frame.nm]
			invoke sb_puts
			a0 = sv_sb
			addr.near @a1, vexpr_s_space
			invoke sb_puts
			a0 = sv_sb
			a1 = mem64[stack + frame.lh]
			a2 = sv_env
			invoke emit_smt_bv64
			a0 = sv_sb
			addr.near @a1, vexpr_s_space
			invoke sb_puts
			t0 = mem64[stack + frame.opv]
			if t0 == VB_SHL then
				goto .bb_shift
			end
			if t0 == VB_LSHR then
				goto .bb_shift
			end
			if t0 == VB_ASHR then
				goto .bb_shift
			end
			a0 = sv_sb
			a1 = mem64[stack + frame.rh]
			a2 = sv_env
			invoke emit_smt_bv64
			goto .bb_close
			.bb_shift:
			a0 = sv_sb
			addr.near @a1, vexpr_s_bvand_p
			invoke sb_puts
			a0 = sv_sb
			a1 = mem64[stack + frame.rh]
			a2 = sv_env
			invoke emit_smt_bv64
			a0 = sv_sb
			addr.near @a1, vexpr_s_shift_s
			invoke sb_puts
			.bb_close:
			a0 = sv_sb
			addr.near @a1, vexpr_s_rparen
			invoke sb_puts
		end
		ret
	end

align 4
// _vx_emit_binary_bool(arg0=StrBuf*, arg1=VExpr*, arg2=EmitEnv*)
_vx_emit_binary_bool:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let sv_sb @ abi.s0, sv_ex @ abi.s1, sv_env @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(opv: u64, lh: u64, rh: u64, pfx: u64, sfx: u64), align 16
			sv_sb = a0
			sv_ex = a1
			sv_env = a2
			t0 = mem64[sv_ex + VExpr.op]
			mem64[stack + frame.opv] = t0
			t1 = mem64[sv_ex + VExpr.a]
			mem64[stack + frame.lh] = t1
			t1 = mem64[sv_ex + VExpr.b]
			mem64[stack + frame.rh] = t1
			t0 = mem64[stack + frame.opv]
			if t0 == VB_NO_UADD_OVF then
				a0 = sv_sb
				addr.near @a1, vexpr_s_uadd_p
				invoke sb_puts
				a0 = sv_sb
				a1 = mem64[stack + frame.lh]
				a2 = sv_env
				invoke emit_smt_bv64
				a0 = sv_sb
				addr.near @a1, vexpr_s_uadd_m
				invoke sb_puts
				a0 = sv_sb
				a1 = mem64[stack + frame.rh]
				a2 = sv_env
				invoke emit_smt_bv64
				a0 = sv_sb
				addr.near @a1, vexpr_s_uadd_s
				invoke sb_puts
				goto .bb_done
			end
			if t0 == VB_NO_SADD_OVF then
				a0 = sv_sb
				addr.near @a1, vexpr_s_sadd_p
				invoke sb_puts
				a0 = sv_sb
				a1 = mem64[stack + frame.lh]
				a2 = sv_env
				invoke emit_smt_bv64
				a0 = sv_sb
				addr.near @a1, vexpr_s_sadd_m
				invoke sb_puts
				a0 = sv_sb
				a1 = mem64[stack + frame.rh]
				a2 = sv_env
				invoke emit_smt_bv64
				a0 = sv_sb
				addr.near @a1, vexpr_s_sadd_s
				invoke sb_puts
				goto .bb_done
			end
			if t0 == VB_NO_UMUL_OVF then
				a0 = sv_sb
				addr.near @a1, vexpr_s_umul_p
				invoke sb_puts
				a0 = sv_sb
				a1 = mem64[stack + frame.lh]
				a2 = sv_env
				invoke emit_smt_bv64
				a0 = sv_sb
				addr.near @a1, vexpr_s_umul_m
				invoke sb_puts
				a0 = sv_sb
				a1 = mem64[stack + frame.rh]
				a2 = sv_env
				invoke emit_smt_bv64
				a0 = sv_sb
				addr.near @a1, vexpr_s_umul_s
				invoke sb_puts
				goto .bb_done
			end
			if t0 == VB_NO_SMUL_OVF then
				a0 = sv_sb
				addr.near @a1, vexpr_s_smul_p
				invoke sb_puts
				a0 = sv_sb
				a1 = mem64[stack + frame.lh]
				a2 = sv_env
				invoke emit_smt_bv64
				a0 = sv_sb
				addr.near @a1, vexpr_s_smul_m
				invoke sb_puts
				a0 = sv_sb
				a1 = mem64[stack + frame.rh]
				a2 = sv_env
				invoke emit_smt_bv64
				a0 = sv_sb
				addr.near @a1, vexpr_s_smul_s
				invoke sb_puts
				goto .bb_done
			end

			t1 = 0
			mem64[stack + frame.pfx] = t1
			mem64[stack + frame.sfx] = t1
			if t0 == VB_EQ then
				addr.near @t1, vexpr_s_eq_p
				mem64[stack + frame.pfx] = t1
				addr.near @t1, vexpr_s_rparen
				mem64[stack + frame.sfx] = t1
				goto .bb_generic
			end
			if t0 == VB_NE then
				addr.near @t1, vexpr_s_ne_p
				mem64[stack + frame.pfx] = t1
				addr.near @t1, vexpr_s_rparen2
				mem64[stack + frame.sfx] = t1
				goto .bb_generic
			end
			if t0 == VB_ULT then
				addr.near @t1, vexpr_s_ult_p
				mem64[stack + frame.pfx] = t1
				addr.near @t1, vexpr_s_rparen
				mem64[stack + frame.sfx] = t1
				goto .bb_generic
			end
			if t0 == VB_ULE then
				addr.near @t1, vexpr_s_ule_p
				mem64[stack + frame.pfx] = t1
				addr.near @t1, vexpr_s_rparen
				mem64[stack + frame.sfx] = t1
				goto .bb_generic
			end
			if t0 == VB_UGT then
				addr.near @t1, vexpr_s_ugt_p
				mem64[stack + frame.pfx] = t1
				addr.near @t1, vexpr_s_rparen
				mem64[stack + frame.sfx] = t1
				goto .bb_generic
			end
			if t0 == VB_UGE then
				addr.near @t1, vexpr_s_uge_p
				mem64[stack + frame.pfx] = t1
				addr.near @t1, vexpr_s_rparen
				mem64[stack + frame.sfx] = t1
				goto .bb_generic
			end
			if t0 == VB_SLT then
				addr.near @t1, vexpr_s_slt_p
				mem64[stack + frame.pfx] = t1
				addr.near @t1, vexpr_s_rparen
				mem64[stack + frame.sfx] = t1
				goto .bb_generic
			end
			if t0 == VB_SLE then
				addr.near @t1, vexpr_s_sle_p
				mem64[stack + frame.pfx] = t1
				addr.near @t1, vexpr_s_rparen
				mem64[stack + frame.sfx] = t1
				goto .bb_generic
			end
			if t0 == VB_SGT then
				addr.near @t1, vexpr_s_sgt_p
				mem64[stack + frame.pfx] = t1
				addr.near @t1, vexpr_s_rparen
				mem64[stack + frame.sfx] = t1
				goto .bb_generic
			end
			if t0 == VB_SGE then
				addr.near @t1, vexpr_s_sge_p
				mem64[stack + frame.pfx] = t1
				addr.near @t1, vexpr_s_rparen
				mem64[stack + frame.sfx] = t1
				goto .bb_generic
			end
			if t0 == VB_LAND then
				addr.near @t1, vexpr_s_and_p
				mem64[stack + frame.pfx] = t1
				addr.near @t1, vexpr_s_rparen
				mem64[stack + frame.sfx] = t1
				goto .bb_generic
			end
			if t0 == VB_LOR then
				addr.near @t1, vexpr_s_or_p
				mem64[stack + frame.pfx] = t1
				addr.near @t1, vexpr_s_rparen
				mem64[stack + frame.sfx] = t1
				goto .bb_generic
			end
			if t0 == VB_IMP then
				addr.near @t1, vexpr_s_imp_p
				mem64[stack + frame.pfx] = t1
				addr.near @t1, vexpr_s_rparen
				mem64[stack + frame.sfx] = t1
				goto .bb_generic
			end
			goto .bb_done
			.bb_generic:
			a0 = sv_sb
			a1 = mem64[stack + frame.pfx]
			invoke sb_puts
			t0 = mem64[stack + frame.opv]
			if t0 >=u VB_LAND then
				a0 = sv_sb
				a1 = mem64[stack + frame.lh]
				a2 = sv_env
				invoke emit_smt_bool
				a0 = sv_sb
				addr.near @a1, vexpr_s_space
				invoke sb_puts
				a0 = sv_sb
				a1 = mem64[stack + frame.rh]
				a2 = sv_env
				invoke emit_smt_bool
			else
				a0 = sv_sb
				a1 = mem64[stack + frame.lh]
				a2 = sv_env
				invoke emit_smt_bv64
				a0 = sv_sb
				addr.near @a1, vexpr_s_space
				invoke sb_puts
				a0 = sv_sb
				a1 = mem64[stack + frame.rh]
				a2 = sv_env
				invoke emit_smt_bv64
			end
			a0 = sv_sb
			a1 = mem64[stack + frame.sfx]
			invoke sb_puts
			.bb_done:
		end
		ret
	end

align 4
// _vx_emit_in_range(arg0=StrBuf*, arg1=VExpr*, arg2=EmitEnv*)
_vx_emit_in_range:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0
		let sv_sb @ abi.s0, sv_ex @ abi.s1, sv_env @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(pa: u64, pb: u64, pl: u64), align 16
			sv_sb = a0
			sv_ex = a1
			sv_env = a2
			t0 = mem64[sv_ex + VExpr.a]
			mem64[stack + frame.pa] = t0
			t0 = mem64[sv_ex + VExpr.b]
			mem64[stack + frame.pb] = t0
			t0 = mem64[sv_ex + VExpr.c]
			mem64[stack + frame.pl] = t0
			a0 = sv_sb
			addr.near @a1, vexpr_s_ir_p1
			invoke sb_puts
			a0 = sv_sb
			a1 = mem64[stack + frame.pa]
			a2 = sv_env
			invoke emit_smt_bv64
			a0 = sv_sb
			addr.near @a1, vexpr_s_ir_p2
			invoke sb_puts
			a0 = sv_sb
			a1 = mem64[stack + frame.pb]
			a2 = sv_env
			invoke emit_smt_bv64
			a0 = sv_sb
			addr.near @a1, vexpr_s_ir_p3
			invoke sb_puts
			a0 = sv_sb
			a1 = mem64[stack + frame.pl]
			a2 = sv_env
			invoke emit_smt_bv64
			a0 = sv_sb
			addr.near @a1, vexpr_s_ir_s
			invoke sb_puts
		end
		ret
	end

align 4
// _vx_emit_disjoint(arg0=StrBuf*, arg1=VExpr*, arg2=EmitEnv*)
_vx_emit_disjoint:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0
		let sv_sb @ abi.s0, sv_ex @ abi.s1, sv_env @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(q0: u64, q1: u64, q2: u64, q3: u64), align 16
			sv_sb = a0
			sv_ex = a1
			sv_env = a2
			t0 = mem64[sv_ex + VExpr.a]
			mem64[stack + frame.q0] = t0
			t0 = mem64[sv_ex + VExpr.b]
			mem64[stack + frame.q1] = t0
			t0 = mem64[sv_ex + VExpr.c]
			mem64[stack + frame.q2] = t0
			t0 = mem64[sv_ex + VExpr.d]
			mem64[stack + frame.q3] = t0
			a0 = sv_sb
			addr.near @a1, vexpr_s_dj_p1
			invoke sb_puts
			a0 = sv_sb
			a1 = mem64[stack + frame.q0]
			a2 = sv_env
			invoke emit_smt_bv64
			a0 = sv_sb
			addr.near @a1, vexpr_s_dj_p2
			invoke sb_puts
			a0 = sv_sb
			a1 = mem64[stack + frame.q1]
			a2 = sv_env
			invoke emit_smt_bv64
			a0 = sv_sb
			addr.near @a1, vexpr_s_dj_p3
			invoke sb_puts
			a0 = sv_sb
			a1 = mem64[stack + frame.q2]
			a2 = sv_env
			invoke emit_smt_bv64
			a0 = sv_sb
			addr.near @a1, vexpr_s_dj_p4
			invoke sb_puts
			a0 = sv_sb
			a1 = mem64[stack + frame.q3]
			a2 = sv_env
			invoke emit_smt_bv64
			a0 = sv_sb
			addr.near @a1, vexpr_s_dj_s
			invoke sb_puts
		end
		ret
	end

align 4
// _vx_is_bool(arg0=VExpr*) -> ret0=1 if Bool-sorted else 0
_vx_is_bool:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		let sv_ex @ abi.s0
		frame save abi.lr, abi.s0, align 16
			sv_ex = a0
			r0 = 0
			if sv_ex == 0 then
				goto .ib_ret
			end
			t0 = mem64[sv_ex + VExpr.kind]
			if t0 == VE_IN_RANGE then
				r0 = 1
				goto .ib_ret
			end
			if t0 == VE_DISJOINT then
				r0 = 1
				goto .ib_ret
			end
			if t0 == VE_ITE then
				a0 = mem64[sv_ex + VExpr.b]
				invoke _vx_is_bool
				goto .ib_ret
			end
			if t0 == VE_UNARY then
				t0 = mem64[sv_ex + VExpr.op]
				if t0 == VU_LNOT then
					r0 = 1
				end
				goto .ib_ret
			end
			if t0 == VE_BINARY then
				t0 = mem64[sv_ex + VExpr.op]
				if t0 >=u VB_EQ then
					if t0 <=u VB_NO_SMUL_OVF then
						r0 = 1
					end
				end
			end
			.ib_ret:
		end
		ret
	end

align 4
contract _same_value
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
// Only compare old and current register views when the physical SSA
// version is still zero. Never infer memory identity across old().
_same_value:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let lhs @ abi.s0, rhs @ abi.s1, regs @ abi.s2, kind @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			lhs = a0
			rhs = a1
			regs = a2
			kind = mem64[lhs + VExpr.kind]
			t0 = mem64[rhs + VExpr.kind]
			if kind ~= t0 then
				goto .different
			end
			t0 = mem64[lhs + VExpr.op]
			t1 = mem64[rhs + VExpr.op]
			if t0 ~= t1 then
				goto .different
			end
			t0 = mem64[lhs + VExpr.val]
			t1 = mem64[rhs + VExpr.val]
			if t0 ~= t1 then
				goto .different
			end
			t0 = mem64[lhs + VExpr.is_old]
			t1 = mem64[rhs + VExpr.is_old]
			if t0 ~= t1 then
				if kind ~= VE_REG then
					goto .different
				elseif regs == 0 then
					goto .different
				end
				t0 = mem64[lhs + VExpr.val]
				t0 = mem64[regs + t0 * 8]
				if t0 ~= 0 then
					goto .different
				end
			end
			if kind == VE_REG then
				goto .equal
			elseif kind == VE_INT then
				goto .equal
			elseif kind >u VE_BINARY then
				goto .different
			end
			a0 = mem64[lhs + VExpr.a]
			a1 = mem64[rhs + VExpr.a]
			invoke _same_value
			if r0 == 0 then
				goto .different
			end
			if kind == VE_BINARY then
				a0 = mem64[lhs + VExpr.b]
				a1 = mem64[rhs + VExpr.b]
				a2 = regs
				invoke _same_value
				goto .done
			end
			.equal:
			r0 = 1
			goto .done
			.different:
			r0 = 0
			.done:
		end
		ret
	end

align 4
contract try_discharge_vexpr_static
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
// Unsigned intervals: only a singleton is a concrete value.
try_discharge_vexpr_static:
	do
		let lo @ abi.ret0, hi @ abi.ret1
		frame save abi.lr, align 16
			invoke eval_vexpr_const
			if lo ~= 0 then
				lo = 1
			elseif hi ~= 0 then
				lo = -1
			end
		end
		ret
	end

contract eval_vexpr_const
	inputs abi.arg0, abi.arg1
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
eval_vexpr_const:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let lo @ abi.ret0, hi @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let node @ abi.s0, op @ abi.s1, left @ abi.s2, upper @ abi.s3, right @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(regs: u64), align 16
			node = a0
			mem64[stack + frame.regs] = a1
			op = mem64[node + VExpr.op]
			t0 = mem64[node + VExpr.kind]
			if t0 == VE_INT then
				lo = mem64[node + VExpr.val]
				goto .exact
			elseif t0 == VE_REG then
				if op == 32 then
					goto .word
				end
				goto .unknown
			elseif t0 == VE_MEM then
				if op == 1 then
					goto .byte_range
				elseif op == 2 then
					goto .half
				elseif op == 4 then
					goto .word
				end
				goto .unknown
			elseif t0 == VE_ITE then
				a0 = mem64[node + VExpr.a]
				invoke try_discharge_vexpr_static
				if lo == 1 then
					a0 = mem64[node + VExpr.b]
				elseif lo == 0 then
					a0 = mem64[node + VExpr.c]
				else
					goto .unknown
				end
				a1 = mem64[stack + frame.regs]
				invoke eval_vexpr_const
				goto .done
			elseif t0 == VE_UNARY then
				a0 = mem64[node + VExpr.a]
				invoke eval_vexpr_const
				if lo ~= hi then
					if op == VU_ZEXT8 then
						.byte_range:
						lo = 0
						hi = 255
						goto .done
					elseif op == VU_ZEXT16 then
						.half:
						lo = 0
						movi @hi, 65535
						goto .done
					elseif op == VU_ZEXT32 then
						.word:
						lo = 0
						movi @hi, 0xffffffff
						goto .done
					end
					goto .unknown
				end
				match op
					when VU_NEG then
						t0 = 0
						t0 -= lo
						lo = t0
					when VU_BNOT then
						t0 = -1
						t0 -= lo
						lo = t0
					when VU_LNOT then
						if lo == 0 then
							goto .yes
						end
						goto .no
					when VU_ZEXT8 then
						lo &= 255
					when VU_ZEXT16 then
						lo &= 65535
					when VU_ZEXT32 then
						movi @t0, 0xffffffff
						lo &= t0
					when VU_SEXT8 then
						lo <<= 56
						lo >>>= 56
					when VU_SEXT16 then
						lo <<= 48
						lo >>>= 48
					when VU_SEXT32 then
						lo <<= 32
						lo >>>= 32
					else
						goto .unknown
				end
				goto .exact
			elseif t0 ~= VE_BINARY then
				goto .unknown
			end
			a0 = mem64[node + VExpr.a]
			invoke eval_vexpr_const
			left = lo
			upper = hi
			a0 = mem64[node + VExpr.b]
			a1 = mem64[stack + frame.regs]
			invoke eval_vexpr_const
			right = lo
			if left == upper then
				if right == hi then
					match op
						when VB_ADD then
							left += right
						when VB_SUB then
							left -= right
						when VB_MUL then
							left *= right
						when VB_AND then
							left &= right
						when VB_OR then
							left |= right
						when VB_XOR then
							left ~= right
						else
							if op >=u VB_LAND then
								goto .logic
							end
							goto .compare
					end
					lo = left
					goto .exact
				end
			end
			.logic:
			match op
				when VB_LAND then
					if upper == 0 then
						goto .no
					elseif hi == 0 then
						goto .no
					elseif left ~= 0 then
						if right ~= 0 then
							goto .yes
						end
					end
				when VB_LOR then
					if left ~= 0 then
						goto .yes
					elseif right ~= 0 then
						goto .yes
					elseif upper == 0 then
						if hi == 0 then
							goto .no
						end
					end
				when VB_IMP then
					if upper == 0 then
						goto .yes
					elseif right ~= 0 then
						goto .yes
					elseif left ~= 0 then
						if hi == 0 then
							goto .no
						end
					end
				when VB_AND then
					lo = 0
					if upper <u hi then
						hi = upper
					end
					goto .done
				when VB_ULT then
					if upper <u right then
						goto .yes
					elseif left >=u hi then
						goto .no
					end
				when VB_ULE then
					if upper <=u right then
						goto .yes
					elseif left >u hi then
						goto .no
					end
				when VB_UGT then
					if left >u hi then
						goto .yes
					elseif upper <=u right then
						goto .no
					end
				when VB_UGE then
					if left >=u hi then
						goto .yes
					elseif upper <u right then
						goto .no
					end
			end
			a0 = mem64[node + VExpr.a]
			a1 = mem64[node + VExpr.b]
			a2 = mem64[stack + frame.regs]
			invoke _same_value
			if lo == 0 then
				goto .unknown
			end
			left = 0
			right = 0
			if op == VB_SUB then
				goto .no
			elseif op == VB_XOR then
				goto .no
			elseif op == VB_IMP then
				goto .yes
			end
			.compare:
			a1 = left
			a2 = right
			a3 = op
			invoke _compare_constants
			if lo >u 1 then
				goto .unknown
			end
			goto .exact
			.no:
			lo = 0
			goto .exact
			.yes:
			lo = 1
			.exact:
			hi = lo
			goto .done
			.unknown:
			lo = 0
			hi = -1
			.done:
		end
		ret
	end

align 4
contract _compare_constants
	inputs abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
_compare_constants:
	do
		let lhs @ abi.arg1, rhs @ abi.arg2, op @ abi.arg3
		let result @ abi.ret0
		match op
			when VB_EQ then
				if lhs == rhs then
					goto .yes
				end
			when VB_NE then
				if lhs ~= rhs then
					goto .yes
				end
			when VB_ULT then
				if lhs <u rhs then
					goto .yes
				end
			when VB_ULE then
				if lhs <=u rhs then
					goto .yes
				end
			when VB_UGT then
				if lhs >u rhs then
					goto .yes
				end
			when VB_UGE then
				if lhs >=u rhs then
					goto .yes
				end
			when VB_SLT then
				if lhs <s rhs then
					goto .yes
				end
			when VB_SLE then
				if lhs <=s rhs then
					goto .yes
				end
			when VB_SGT then
				if lhs >s rhs then
					goto .yes
				end
			when VB_SGE then
				if lhs >=s rhs then
					goto .yes
				end
			else
				goto .unknown
		end
		.no:
		result = 0
		ret
		.yes:
		result = 1
		ret
		.unknown:
		result = -1
		ret
	end

align 4
// Direct lowering accepts only pure terms. A non-entry register version or
// memory access needs the enclosing SSA definitions, never a fresh variable.
NO_TERM = 0xffffffff

struct DirectEnv
	cur_regs: u64
	old_regs: u64
	terms: u64[32] // Entry register term + 1, zero if not referenced.
end
// VB_* -> BV_OP_* in third_party/unown/unown/abi/types.asm. EXE1
// includes this file inside a region, where imports are not permitted.
_vx_unown_ops:
	byte 0, 108, 109, 110, 111, 113, 112, 114
	byte 102, 103, 104, 116, 117, 118, 0, 0
	byte 121, 122, 123, 124, 125, 126, 127, 128

contract lower_vexpr_bv64
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
lower_vexpr_bv64:
	do
		let want_bool @ abi.arg3
		want_bool = 0
		tail_invoke _lower_term
	end

contract lower_vexpr_bool
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
lower_vexpr_bool:
	do
		let want_bool @ abi.arg3
		want_bool = 1
		tail_invoke _lower_term
	end

contract _lower_term
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
// (session, node, zero-initialized DirectEnv*, want_bool) -> term or NO_TERM.
_lower_term:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let session @ abi.s0, node @ abi.s1, env @ abi.s2, lhs @ abi.s3, op @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(name: u8[StrBuf.SIZE], condition: u64, want: u64), align 16
			session = a0
			node = a1
			env = a2
			mem64[stack + frame.want] = a3
			t0 = mem64[node + VExpr.kind]
			op = mem64[node + VExpr.op]
			if t0 == VE_ITE then
				a1 = mem64[node + VExpr.a]
				invoke lower_vexpr_bool
				movi @t0, NO_TERM
				if r0 == t0 then
					goto .bad
				end
				mem64[stack + frame.condition] = r0
				a0 = session
				a1 = mem64[node + VExpr.b]
				a2 = env
				a3 = mem64[stack + frame.want]
				invoke _lower_term
				lhs = r0
				a0 = session
				a1 = mem64[node + VExpr.c]
				a2 = env
				a3 = mem64[stack + frame.want]
				invoke _lower_term
				movi @t0, NO_TERM
				if lhs == t0 then
					goto .bad
				elseif r0 == t0 then
					goto .bad
				end
				a3 = r0
				a0 = session
				a1 = mem64[stack + frame.condition]
				a2 = lhs
				invoke unown_solver.mk_ite
				goto .done
			end
			if a3 ~= 0 then
				if t0 == VE_UNARY then
					if op == VU_LNOT then
						a1 = mem64[node + VExpr.a]
						invoke lower_vexpr_bool
						goto .negate
					end
				elseif t0 == VE_BINARY then
					if op >u VB_IMP then
						goto .bad
					elseif op >=u VB_EQ then
						goto .children
					end
				end
				invoke lower_vexpr_bv64
				lhs = r0
				op = VB_NE
				a2 = 0
				goto .literal_rhs
			end
			if t0 == VE_INT then
				a1 = 64
				a2 = mem64[node + VExpr.val]
				invoke unown_solver.mk_bv_u64
				goto .done
			elseif t0 == VE_REG then
				t0 = mem64[node + VExpr.is_old]
				if t0 == 0 then
					t0 = mem64[env + DirectEnv.cur_regs]
				else
					t0 = mem64[env + DirectEnv.old_regs]
				end
				t1 = mem64[node + VExpr.val]
				t0 = mem64[t0 + t1 * 8]
				if t0 ~= 0 then
					goto .bad
				end
				t0 = env
				t0 += DirectEnv.terms
				t0 = mem64[t0 + t1 * 8]
				if t0 ~= 0 then
					t0 -= 1
					r0 = t0
					goto .reg_view
				end
				a1 = 64
				invoke unown_solver.sort_bv
				lhs = r0
				movi @t0, NO_TERM
				if lhs == t0 then
					goto .bad
				end
				addr_stack @a0, frame.name
				a1 = 64
				invoke sb_init
				addr_stack @a0, frame.name
				a1 = mem64[node + VExpr.val]
				a2 = 0
				invoke sb_put_reg_ssa
				a0 = session
				a1 = mem64[stack + frame.name + StrBuf.data]
				a2 = mem64[stack + frame.name + StrBuf.len]
				a3 = lhs
				invoke unown_solver.mk_const
				movi @t0, NO_TERM
				if r0 == t0 then
					goto .bad
				end
				t0 = env
				t0 += DirectEnv.terms
				t1 = mem64[node + VExpr.val]
				a1 = r0
				a1 += 1
				mem64[t0 + t1 * 8] = a1
				.reg_view:
				if op == 64 then
					goto .done
				elseif op ~= 32 then
					goto .bad
				end
				lhs = r0
				goto .mask32
			elseif t0 == VE_UNARY then
				a1 = mem64[node + VExpr.a]
				invoke lower_vexpr_bv64
				lhs = r0
				movi @t0, NO_TERM
				if lhs == t0 then
					goto .bad
				end
				if op == VU_ZEXT8 then
					a2 = 255
				elseif op == VU_ZEXT16 then
					movi @a2, 65535
				elseif op == VU_ZEXT32 then
					.mask32:
					movi @a2, 0xffffffff
				elseif op == VU_NEG then
					a1 = 101
					goto .unary
				elseif op == VU_BNOT then
					a1 = 100
					.unary:
					a0 = session
					a2 = lhs
					a3 = 0
					a4 = 0
					invoke unown_solver.mk_bv_op
					goto .done
				elseif op >=u VU_SEXT8 then
					if op >u VU_SEXT32 then
						goto .bad
					end
					a0 = session
					a1 = 64
					a2 = 32
					if op == VU_SEXT8 then
						a2 = 56
					elseif op == VU_SEXT16 then
						a2 = 48
					end
					invoke unown_solver.mk_bv_u64
					op = r0
					a0 = session
					a1 = 116
					a2 = lhs
					a3 = op
					a4 = 0
					invoke unown_solver.mk_bv_op
					lhs = r0
					r0 = op
					op = VB_ASHR
					goto .binary
				else
					goto .bad
				end
				op = VB_AND
				.literal_rhs:
				a0 = session
				a1 = 64
				invoke unown_solver.mk_bv_u64
				goto .binary
			elseif t0 ~= VE_BINARY then
				goto .bad
			elseif op >=u VB_EQ then
				goto .bad
			end
			.children:
			a1 = mem64[node + VExpr.a]
			a3 = 0
			if op >=u VB_LAND then
				a3 = 1
			end
			invoke _lower_term
			lhs = r0
			a0 = session
			a1 = mem64[node + VExpr.b]
			a2 = env
			a3 = 0
			if op >=u VB_LAND then
				a3 = 1
			end
			invoke _lower_term
			.binary:
			movi @t0, NO_TERM
			if r0 == t0 then
				goto .bad
			elseif lhs == t0 then
				goto .bad
			end
			a2 = r0
			a1 = lhs
			a0 = session
			match op
				when VB_LAND then
					invoke unown_solver.mk_and2
				when VB_LOR then
					invoke unown_solver.mk_or2
				when VB_IMP then
					invoke unown_solver.mk_implies
				when VB_EQ then
					invoke unown_solver.mk_eq
				when VB_NE then
					invoke unown_solver.mk_eq
					.negate:
					movi @t0, NO_TERM
					if r0 == t0 then
						goto .bad
					end
					a1 = r0
					a0 = session
					invoke unown_solver.mk_not
				else
					a3 = a2
					a2 = lhs
					addr.near @t0, _vx_unown_ops
					a1:32 = mem8[t0 + op]
					a4 = 0
					invoke unown_solver.mk_bv_op
			end
			goto .done
			.bad:
			movi @r0, NO_TERM
			.done:
		end
		ret
	end

align 4
// emit_smt_bool(arg0=StrBuf*, arg1=VExpr*, arg2=EmitEnv*)
emit_smt_bool:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0
		let sv_sb @ abi.s0, sv_ex @ abi.s1, sv_env @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			sv_sb = a0
			sv_ex = a1
			sv_env = a2
			t0 = mem64[sv_ex + VExpr.kind]
			if t0 == VE_INT then
				t0 = mem64[sv_ex + VExpr.val]
				if t0 == 0 then
					a0 = sv_sb
					addr.near @a1, vexpr_s_false
					invoke sb_puts
				else
					a0 = sv_sb
					addr.near @a1, vexpr_s_true
					invoke sb_puts
				end
				goto .sb_done
			end
			a0 = sv_ex
			invoke _vx_is_bool
			if r0 ~= 0 then
				a0 = sv_sb
				a1 = sv_ex
				a2 = sv_env
				invoke emit_smt
				goto .sb_done
			end
			a0 = sv_sb
			addr.near @a1, vexpr_s_not_eq_p
			invoke sb_puts
			a0 = sv_sb
			a1 = sv_ex
			a2 = sv_env
			invoke emit_smt_bv64
			a0 = sv_sb
			addr.near @a1, vexpr_s_not_eq_s
			invoke sb_puts
			.sb_done:
		end
		ret
	end

align 4
// emit_smt_bv64(arg0=StrBuf*, arg1=VExpr*, arg2=EmitEnv*)
emit_smt_bv64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let sv_sb @ abi.s0, sv_ex @ abi.s1, sv_env @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			sv_sb = a0
			sv_ex = a1
			sv_env = a2
			a0 = sv_ex
			invoke _vx_is_bool
			if r0 == 0 then
				a0 = sv_sb
				a1 = sv_ex
				a2 = sv_env
				invoke emit_smt
				goto .bv_done
			end
			a0 = sv_sb
			addr.near @a1, vexpr_s_ite_p
			invoke sb_puts
			a0 = sv_sb
			a1 = sv_ex
			a2 = sv_env
			invoke emit_smt_bool
			a0 = sv_sb
			addr.near @a1, vexpr_s_space
			invoke sb_puts
			a0 = sv_sb
			addr.near @a1, vexpr_s_bvone
			invoke sb_puts
			a0 = sv_sb
			addr.near @a1, vexpr_s_space
			invoke sb_puts
			a0 = sv_sb
			addr.near @a1, vexpr_s_bvzero
			invoke sb_puts
			a0 = sv_sb
			addr.near @a1, vexpr_s_rparen
			invoke sb_puts
			.bv_done:
		end
		ret
	end

align 4
// emit_smt(arg0=StrBuf*, arg1=VExpr*, arg2=EmitEnv*) -> ret0=is_bool(0/1)
emit_smt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let sv_sb @ abi.s0, sv_ex @ abi.s1, sv_env @ abi.s2, sv_kind @ abi.s3, sv_op @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			sv_sb = a0
			sv_ex = a1
			sv_env = a2
			sv_kind = mem64[sv_ex + VExpr.kind]
			if sv_kind == VE_INT then
				a0 = sv_sb
				a1 = mem64[sv_ex + VExpr.val]
				invoke sb_put_hex64
				r0 = 0
				goto .es_ret
			end
			if sv_kind == VE_REG then
				a0 = sv_sb
				a1 = sv_ex
				a2 = sv_env
				invoke _vx_emit_reg
				r0 = 0
				goto .es_ret
			end
			if sv_kind == VE_MEM then
				a0 = sv_sb
				a1 = sv_ex
				a2 = sv_env
				invoke _vx_emit_mem
				r0 = 0
				goto .es_ret
			end
			if sv_kind == VE_UNARY then
				sv_op = mem64[sv_ex + VExpr.op]
				if sv_op == VU_LNOT then
					a0 = sv_sb
					addr.near @a1, vexpr_s_not_p
					invoke sb_puts
					a0 = sv_sb
					a1 = mem64[sv_ex + VExpr.a]
					a2 = sv_env
					invoke emit_smt_bool
					a0 = sv_sb
					addr.near @a1, vexpr_s_rparen
					invoke sb_puts
					r0 = 1
					goto .es_ret
				end
				a0 = sv_sb
				a1 = sv_ex
				a2 = sv_env
				invoke _vx_emit_unary_bv
				r0 = 0
				goto .es_ret
			end
			if sv_kind == VE_BINARY then
				sv_op = mem64[sv_ex + VExpr.op]
				if sv_op >=u VB_EQ then
					if sv_op <=u VB_NO_SMUL_OVF then
						a0 = sv_sb
						a1 = sv_ex
						a2 = sv_env
						invoke _vx_emit_binary_bool
						r0 = 1
						goto .es_ret
					end
				end
				a0 = sv_sb
				a1 = sv_ex
				a2 = sv_env
				invoke _vx_emit_binary_bv
				r0 = 0
				goto .es_ret
			end
			if sv_kind == VE_ITE then
				a0 = mem64[sv_ex + VExpr.b]
				invoke _vx_is_bool
				sv_kind = r0
				a0 = sv_sb
				addr.near @a1, vexpr_s_ite_p
				invoke sb_puts
				a0 = sv_sb
				a1 = mem64[sv_ex + VExpr.a]
				a2 = sv_env
				invoke emit_smt_bool
				a0 = sv_sb
				addr.near @a1, vexpr_s_space
				invoke sb_puts
				if sv_kind ~= 0 then
					a0 = sv_sb
					a1 = mem64[sv_ex + VExpr.b]
					a2 = sv_env
					invoke emit_smt_bool
				else
					a0 = sv_sb
					a1 = mem64[sv_ex + VExpr.b]
					a2 = sv_env
					invoke emit_smt_bv64
				end
				a0 = sv_sb
				addr.near @a1, vexpr_s_space
				invoke sb_puts
				if sv_kind ~= 0 then
					a0 = sv_sb
					a1 = mem64[sv_ex + VExpr.c]
					a2 = sv_env
					invoke emit_smt_bool
				else
					a0 = sv_sb
					a1 = mem64[sv_ex + VExpr.c]
					a2 = sv_env
					invoke emit_smt_bv64
				end
				a0 = sv_sb
				addr.near @a1, vexpr_s_rparen
				invoke sb_puts
				r0 = sv_kind
				goto .es_ret
			end
			if sv_kind == VE_IN_RANGE then
				a0 = sv_sb
				a1 = sv_ex
				a2 = sv_env
				invoke _vx_emit_in_range
				r0 = 1
				goto .es_ret
			end
			if sv_kind == VE_DISJOINT then
				a0 = sv_sb
				a1 = sv_ex
				a2 = sv_env
				invoke _vx_emit_disjoint
				r0 = 1
				goto .es_ret
			end
			r0 = 0
			.es_ret:
		end
		ret
	end
