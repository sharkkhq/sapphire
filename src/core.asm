// Module manager, symbol table, directive/statement parser, layout & relaxation engine

MOD_INITIAL = 256
SYM_MAX     = 131072
STMT_MAX    = 262144
REG_MAX     = 512
SYM_HT_CAP  = 262144
SYM_HT_MASK = 262143

// ============================================================================
// Parameter Records (>6-arg routines) & Parser Context
// ============================================================================

// define_user_label(args: DefineUserLabelArgs*)
struct DefineUserLabelArgs
	is_local:  u64
	name:      u64
	mod:       u64
	scope_ptr: u64
	bits:      u64
	file:      u64
	line:      u64
end
assert DefineUserLabelArgs.SIZE == 56
DULA_IS_LOCAL  = DefineUserLabelArgs.is_local
DULA_NAME      = DefineUserLabelArgs.name
DULA_MOD       = DefineUserLabelArgs.mod
DULA_SCOPE_PTR = DefineUserLabelArgs.scope_ptr
DULA_BITS      = DefineUserLabelArgs.bits
DULA_FILE      = DefineUserLabelArgs.file
DULA_LINE      = DefineUserLabelArgs.line
DULA_SIZE      = DefineUserLabelArgs.SIZE

// parse_include_ex(args: ParseIncludeArgs*) -> ret0=ok(1/0), ret1=loaded_mid(-1 on err)
struct ParseIncludeArgs
	path:           u64
	inc_file:       u64
	inc_line:       u64
	inherited_bits: u64
	is_root:        u64
	alias:          u64
	is_once:        u64
	is_import:      u64
end
assert ParseIncludeArgs.SIZE == 64
PIA_PATH     = ParseIncludeArgs.path
PIA_INC_FILE = ParseIncludeArgs.inc_file
PIA_INC_LINE = ParseIncludeArgs.inc_line
PIA_BITS     = ParseIncludeArgs.inherited_bits
PIA_IS_ROOT  = ParseIncludeArgs.is_root
PIA_ALIAS    = ParseIncludeArgs.alias
PIA_IS_ONCE  = ParseIncludeArgs.is_once
PIA_IS_IMP   = ParseIncludeArgs.is_import
PIA_SIZE     = ParseIncludeArgs.SIZE

// parse_data_stmt / parse_float_data_stmt(args: ParseDataArgs*)
struct ParseDataArgs
	width:   u64
	toks:    u64
	ntoks:   u64
	pos_ptr: u64
	file:    u64
	line:    u64
	mid:     u64
	scope:   u64
end
assert ParseDataArgs.SIZE == 64
PDA_WIDTH   = ParseDataArgs.width
PDA_TOKS    = ParseDataArgs.toks
PDA_NTOKS   = ParseDataArgs.ntoks
PDA_POS_PTR = ParseDataArgs.pos_ptr
PDA_FILE    = ParseDataArgs.file
PDA_LINE    = ParseDataArgs.line
PDA_MID     = ParseDataArgs.mid
PDA_SCOPE   = ParseDataArgs.scope
PDA_SIZE    = ParseDataArgs.SIZE

struct CondFrame
	p_act:    u64
	taken:    u64
	c_act:    u64
	has_else: u64
	line:     u64
end
assert CondFrame.SIZE == 40
CF_PACT  = CondFrame.p_act
CF_TAKEN = CondFrame.taken
CF_CACT  = CondFrame.c_act
CF_ELSE  = CondFrame.has_else
CF_LINE  = CondFrame.line
CF_SIZE  = CondFrame.SIZE

// Persistent conditional stack mode for multi-slice Hydro raw-asm lowering
PFT_MODE_SLICE = 2
CS_CONDS       = 0
CS_COND_LEN    = 8
CS_SKIP_D      = 16
CS_SIZE        = 24

struct PftCtx
	mid:           u64
	cur_bits:      u64
	toks:          u64
	ntoks:         u64
	cur_scope:     u64
	pos:           u64
	file_path:     u64
	is_root:       u64
	conds_ptr:     u64
	cond_len:      u64
	skip_depth:    u64
	is_import:     u64
	cur_region:    u64
	reg_cdepth:    u64
	reg_line:      u64
	cur_frame:     u64
	prev_nl_lbl:   u64
	stmt_prev_lbl: u64
	kw_tok:        u64
	kw_text:       u64
end
assert PftCtx.SIZE == 160
PC_MID        = PftCtx.mid
PC_BITS       = PftCtx.cur_bits
PC_TOKS       = PftCtx.toks
PC_NTOKS      = PftCtx.ntoks
PC_SCOPE      = PftCtx.cur_scope
PC_POS        = PftCtx.pos
PC_FILE       = PftCtx.file_path
PC_IS_ROOT    = PftCtx.is_root
PC_CONDS      = PftCtx.conds_ptr
PC_COND_LEN   = PftCtx.cond_len
PC_SKIP_D     = PftCtx.skip_depth
PC_IS_IMP     = PftCtx.is_import
PC_CUR_REG    = PftCtx.cur_region
PC_REG_CDEPTH = PftCtx.reg_cdepth
PC_REG_LINE   = PftCtx.reg_line
PC_CUR_FRAME  = PftCtx.cur_frame
PC_PREV_LBL   = PftCtx.prev_nl_lbl
PC_STMT_LBL   = PftCtx.stmt_prev_lbl
PC_KW_TOK     = PftCtx.kw_tok
PC_KW_TEXT    = PftCtx.kw_text
PC_SIZE       = PftCtx.SIZE

// Dynamic EXE library import & slot records (stored in ST_LIB_IMPS / ST_LIB_SLOTS)
struct LibImp
	mod_idx: u64
	lib_id:  u64
	lib_len: u64
	alias:   u64
	req_ver: u64
	line:    u64
end
assert LibImp.SIZE == 48
LI_MOD     = LibImp.mod_idx
LI_ID      = LibImp.lib_id
LI_LEN     = LibImp.lib_len
LI_ALIAS   = LibImp.alias
LI_REQ_VER = LibImp.req_ver
LI_LINE    = LibImp.line
LI_SIZE    = LibImp.SIZE

struct LibSlot
	lib_idx:       u64
	sym_name:      u64
	sym_len:       u64
	slot_sid:      u64
	contract_name: u64
	mod_idx:       u64
	file:          u64
	line:          u64
end
assert LibSlot.SIZE == 64
LS_LIB_IDX  = LibSlot.lib_idx
LS_SYM_NAME = LibSlot.sym_name
LS_SYM_LEN  = LibSlot.sym_len
LS_SLOT_SID = LibSlot.slot_sid
LS_CT_NAME  = LibSlot.contract_name
LS_MOD      = LibSlot.mod_idx
LS_FILE     = LibSlot.file
LS_LINE     = LibSlot.line
LS_SIZE     = LibSlot.SIZE

// ============================================================================
// Portable Contracts (54/54 in src/core.asm)
// ============================================================================

contract mod_ptr
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.ret0, flags
	stack_max 0
	stack_net 0
end

contract sym_ptr
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.ret0, flags
	stack_max 0
	stack_net 0
end

contract stmt_ptr
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.ret0, flags
	stack_max 0
	stack_net 0
end

contract reg_ptr
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.ret0, flags
	stack_max 0
	stack_net 0
end

contract cur_stmt_count
	inputs    state
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.ret0, flags
	stack_max 0
	stack_net 0
end

contract cur_stmt_ptr
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.ret0, flags
	stack_max 0
	stack_net 0
end

contract mark_org_blocked
	inputs    state
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

contract emit_obj_reloc
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
	stack_max 192
	stack_net 0
end

contract symbol_needs_reloc
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg3, abi.arg4, abi.ret0, flags
	stack_max 0
	stack_net 0
end

contract is_directive
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, flags
	stack_max 64
	stack_net 0
end

contract find_mod_alias
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, flags
	stack_max 64
	stack_net 0
end

contract bind_mod_alias
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, flags
	stack_max 192
	stack_net 0
end

contract index_unit_mod_name
	inputs    abi.arg0, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, flags
	stack_max 224
	stack_net 0
end

contract find_mod_by_canon_name
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, flags
	stack_max 64
	stack_net 0
end

contract fmt_mod_disambig
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end

contract find_mod_in_scope
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, flags
	stack_max 128
	stack_net 0
end

contract find_mod_by_name
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, flags
	stack_max 160
	stack_net 0
end

contract find_ordinary_sym
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract find_local_sym
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _symbol_slot
	inputs    abi.arg0, abi.arg1, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract sym_hash
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract resolve_alias_sym
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract _find_ordinary_or_alias_member
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract reset_const_caches
	inputs    state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract skip_eol
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.t0, flags
	stack_max 64
	stack_net 0
end

contract is_reserved
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract alloc_unique_mod_name
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

contract grow_sym_table
	inputs    state
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end
contract add_sym
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
contract add_stmt_region
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end
contract add_stmt_flat_grow
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end
contract add_stmt
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 240
	stack_net 0
end
contract create_priv_label
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 288
	stack_net 0
end
contract place_priv_label
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	clobbers  abi.volatile_gp, flags
	stack_max 272
	stack_net 0
end
contract emit_insn_stmt
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 272
	stack_net 0
end
contract expect_eol
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
contract parse_data_stmt
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract parse_float_data_stmt
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract dir_incbin
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract dir_assert
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract try_eval_region_param
	inputs    abi.arg0, state
	outputs   abi.ret0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract resolve_sym
	inputs    abi.arg0, state
	outputs   abi.ret0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract define_user_label
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract eval_layout_int
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract layout_address_regions
	inputs    state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract parse_labels
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract dir_layout
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract dir_alias
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract dir_export_extern
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract parse_insn
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract handle_inactive
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract handle_cond
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract dir_reserve
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract dir_region
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract dir_emit
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract dir_link
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end
contract parse_include
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract parse_include_ex
	inputs    abi.arg0, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract dir_inc_imp
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract parse_file_tokens
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

// ============================================================================
// Fatal Limit & Array Pointer Helpers
// ============================================================================

align 4
align 4
mod_ptr:
	do
		let idx @ abi.arg0, res @ abi.ret0
		let base @ abi.arg1, stride @ abi.arg2
		base = mem64[state + sapphire.ST_MODS]
		stride = sapphire.MOD_SIZE
		res := idx
		res *= stride
		res += base
		ret
	end

sym_ptr:
	do
		let idx @ abi.arg0, res @ abi.ret0
		let base @ abi.arg1, stride @ abi.arg2
		base = mem64[state + sapphire.ST_SYMS]
		stride = sapphire.SM_SIZE
		res := idx
		res *= stride
		res += base
		ret
	end

stmt_ptr:
	do
		let idx @ abi.arg0, res @ abi.ret0
		let base @ abi.arg1, stride @ abi.arg2
		base = mem64[state + sapphire.ST_STMTS]
		stride = sapphire.SN_SIZE
		res := idx
		res *= stride
		res += base
		ret
	end

reg_ptr:
	do
		let idx @ abi.arg0, res @ abi.ret0
		let base @ abi.arg1, stride @ abi.arg2
		base = mem64[state + sapphire.ST_REGIONS]
		stride = sapphire.RG_SIZE
		res := idx
		res *= stride
		res += base
		ret
	end

cur_stmt_count:
	do
		let res @ abi.ret0, act @ abi.arg1, base @ abi.arg2, stride @ abi.arg3
		act = mem64[state + sapphire.ST_ACT_REG]
		if act <s 0 then
			res = mem64[state + sapphire.ST_STMT_LEN]
			ret
		end
		base = mem64[state + sapphire.ST_REGIONS]
		stride = sapphire.RG_SIZE
		res = act
		res *= stride
		res += base
		res = mem64[res + sapphire.RG_STMT_LEN]
		ret
	end

// cur_stmt_ptr(idx) -> Stmt* in active region or main ST_STMTS
cur_stmt_ptr:
	do
		let idx @ abi.arg0, res @ abi.ret0
		let act @ abi.arg1, base @ abi.arg2, stride @ abi.arg3
		act = mem64[state + sapphire.ST_ACT_REG]
		if act <s 0 then
			tail_invoke stmt_ptr
		end
		base = mem64[state + sapphire.ST_REGIONS]
		stride = sapphire.RG_SIZE
		act *= stride
		act += base
		base = mem64[act + sapphire.RG_STMTS]
		stride = sapphire.SN_SIZE
		res := idx
		res *= stride
		res += base
		ret
	end

mark_org_blocked:
	do
		let act @ abi.t0
		act = mem64[state + sapphire.ST_ACT_REG]
		if act <s 0 then
			act = 1
			mem64[state + sapphire.ST_ORG_BLOCKED] = act
		end
		ret
	end

// emit_obj_reloc(offset, r_type, sym_idx, addend)
emit_obj_reloc:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_off @ abi.s0, s_type @ abi.s1, s_sym @ abi.s2, s_add @ abi.s3, s_reg @ abi.s4
		t0 = mem64[state + sapphire.ST_OUT_FMT]
		if t0 ~= sapphire.FMT_OBJECT then
			ret
		end
		t1 = mem64[state + sapphire.ST_EMIT_REG]
		if t1 <s 0 then
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_off = a0
			s_type = a1
			s_sym = a2
			s_add = a3
			a0 = t1
			invoke reg_ptr
			s_reg = r0
			t0 = mem64[s_reg + sapphire.RG_RELOCS]
			t1 = mem64[s_reg + sapphire.RG_RELOC_LEN]
			a1 = mem64[s_reg + sapphire.RG_RELOC_CAP]
			if t0 == 0 then
				a1 = 256
				mem64[s_reg + sapphire.RG_RELOC_CAP] = a1
				a0 = a1
				a0 <<= 5                // 256 * OR_SIZE (32)
				invoke sys.alloc
				t0 = r0
				mem64[s_reg + sapphire.RG_RELOCS] = t0
				t1 = mem64[s_reg + sapphire.RG_RELOC_LEN]
			elseif t1 >=s a1 then
				if a1 == 0 then
					a1 = 16384
				end
				a1 <<= 1
				mem64[s_reg + sapphire.RG_RELOC_CAP] = a1
				a0 = a1
				a0 <<= 5                // new_cap * OR_SIZE (32)
				invoke sys.alloc
				a1 = mem64[s_reg + sapphire.RG_RELOCS]
				a2 = mem64[s_reg + sapphire.RG_RELOC_LEN]
				a2 <<= 5
				a3 = r0
				while a2 ~= 0 do
					t0 = mem64[a1]
					mem64[a3] = t0
					a1 += 8
					a3 += 8
					a2 -= 8
				end
				t0 = r0
				mem64[s_reg + sapphire.RG_RELOCS] = t0
				t1 = mem64[s_reg + sapphire.RG_RELOC_LEN]
			end
			a0 = t1
			a0 += 1
			mem64[s_reg + sapphire.RG_RELOC_LEN] = a0
			a1 = sapphire.OR_SIZE
			t1 *= a1
			t0 += t1
			mem64[t0 + sapphire.OR_OFFSET] = s_off
			mem64[t0 + sapphire.OR_TYPE] = s_type
			mem64[t0 + sapphire.OR_SYM] = s_sym
			mem64[t0 + sapphire.OR_ADDEND] = s_add
		end
		ret
	end

// symbol_needs_reloc(sym_idx, is_pc_rel) -> 1/0
symbol_needs_reloc:
	do
		let sid @ abi.arg0, is_pc @ abi.arg1, res @ abi.ret0
		let tmp @ abi.arg2, sym @ abi.arg3, v @ abi.arg4
		tmp = mem64[state + sapphire.ST_OUT_FMT]
		if tmp ~= sapphire.FMT_OBJECT then
			res = 0
			ret
		end
		if sid <s 0 then
			res = 0
			ret
		end
		tmp = mem64[state + sapphire.ST_SYM_LEN]
		if sid >=s tmp then
			res = 0
			ret
		end
		sym = mem64[state + sapphire.ST_SYMS]
		tmp = sapphire.SM_SIZE
		tmp *= sid
		sym += tmp
		v = mem64[sym + sapphire.SM_KIND]
		if v == sapphire.SYM_EXTERN then
			res = 1
			ret
		end
		if is_pc == 0 then
			res = 1
			ret
		end
		v = mem64[sym + sapphire.SM_REG_IDX]
		tmp = mem64[state + sapphire.ST_EMIT_REG]
		if v ~= tmp then
			res = 1
			ret
		end
		v = mem64[sym + sapphire.SM_OBJ_META]
		tmp = v
		tmp &= 1
		if tmp == 0 then
			res = 0
			ret
		end
		v &= 8
		if v ~= 0 then
			res = 0
			ret
		end
		res = 1
		ret
	end

// ============================================================================
// Reserved Name Checks
// ============================================================================

// is_directive(name) -> 1/0
is_directive:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let initial @ abi.arg2, base @ abi.arg3
		let s_name @ abi.s0, s_tbl @ abi.s1, s_idx @ abi.s2
		initial:32 = mem8[a0]
		initial |= 32
		initial -= 'a'
		if initial >u 25 then
			r0 = 0
			ret
		end
		addr.near @base, _core_dir_tbl
		initial <<= 1
		a1:32 = mem16[base + initial]
		if a1 == 0 then
			r0 = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_name = a0
			s_tbl = base
			s_idx = a1
			a1 = mem64[s_tbl + s_idx]
			while a1 ~= 0 do
				a1 += s_tbl
				a0 = s_name
				invoke sys.strcaseeq
				if r0 ~= 0 then
					r0 = 1
					goto .id_ret
				end
				s_idx += 8
				a1 = mem64[s_tbl + s_idx]
			end
			r0 = 0
			.id_ret:
		end
		ret
	end

_d_bits:     byte "bits", 0
_d_org:      byte "org", 0
_d_byte:     byte "byte", 0
_d_cstr:     byte "cstr", 0
_d_word:     byte "word", 0
_d_dword:    byte "dword", 0
_d_qword:    byte "qword", 0
_d_f32:      byte "f32", 0
_d_f64:      byte "f64", 0
_d_fill:     byte "fill", 0
_d_align:    byte "align", 0
_d_padto:    byte "padto", 0
_d_reserve:  byte "reserve", 0
_d_include:  byte "include", 0
_d_import:   byte "import", 0
_d_region:   byte "region", 0
_d_emit:     byte "emit", 0
_d_struct:   byte "struct", 0
_d_enum:     byte "enum", 0
_d_bitfield: byte "bitfield", 0
_d_assert:   byte "assert", 0
_d_contract: byte "contract", 0
_d_frame:    byte "frame", 0
_d_shader:   byte "shader", 0
_d_if_arch:  byte "if_arch", 0
_d_eif_arch: byte "elseif_arch", 0
_d_if_abi:   byte "if_abi", 0
_d_eif_abi:  byte "elseif_abi", 0
_d_if_gpu:   byte "if_gpu", 0
_d_eif_gpu:  byte "elseif_gpu", 0
_d_if_const: byte "if_const", 0
_d_eif_const: byte "elseif_const", 0
_d_export:   byte "export", 0
_d_extern:   byte "extern", 0
_d_alias:    byte "alias", 0
_d_dll_imp:  byte "dll_import", 0
_d_pin:      byte "pin", 0
_d_mod_ver:  byte "module_version", 0
_d_exe_kind: byte "exe_kind", 0
_d_lib_id:   byte "library_id", 0
_d_imp_lib:  byte "import_lib", 0
_d_imp_sym:  byte "import_sym", 0
_d_link:     byte "link", 0
align 8
_core_dir_tbl:
	word _dir_a - _core_dir_tbl, _dir_b - _core_dir_tbl, _dir_c - _core_dir_tbl, _dir_d - _core_dir_tbl
	word _dir_e - _core_dir_tbl, _dir_f - _core_dir_tbl, 0, 0, _dir_i - _core_dir_tbl, 0, 0
	word _dir_l - _core_dir_tbl, _dir_m - _core_dir_tbl, 0, _dir_o - _core_dir_tbl, _dir_p - _core_dir_tbl
	word _dir_q - _core_dir_tbl, _dir_r - _core_dir_tbl, _dir_s - _core_dir_tbl, 0, 0, 0, _dir_w - _core_dir_tbl, 0, 0, 0
align 8
_dir_a: qword _d_align - _core_dir_tbl, _d_assert - _core_dir_tbl, _d_alias - _core_dir_tbl, 0
_dir_b: qword _d_bits - _core_dir_tbl, _d_byte - _core_dir_tbl, _d_bitfield - _core_dir_tbl, 0
_dir_c: qword _d_cstr - _core_dir_tbl, _d_contract - _core_dir_tbl, 0
_dir_d: qword _d_dword - _core_dir_tbl, _d_dll_imp - _core_dir_tbl, 0
_dir_e:
	qword _d_emit - _core_dir_tbl, _d_enum - _core_dir_tbl, _d_export - _core_dir_tbl, _d_extern - _core_dir_tbl, _d_exe_kind - _core_dir_tbl
	qword _d_eif_arch - _core_dir_tbl, _d_eif_abi - _core_dir_tbl, _d_eif_gpu - _core_dir_tbl, _d_eif_const - _core_dir_tbl, 0
_dir_f: qword _d_f32 - _core_dir_tbl, _d_f64 - _core_dir_tbl, _d_fill - _core_dir_tbl, _d_frame - _core_dir_tbl, 0
_dir_i:
	qword _d_include - _core_dir_tbl, _d_import - _core_dir_tbl, _d_imp_lib - _core_dir_tbl, _d_imp_sym - _core_dir_tbl
	qword _d_if_arch - _core_dir_tbl, _d_if_abi - _core_dir_tbl, _d_if_gpu - _core_dir_tbl, _d_if_const - _core_dir_tbl, 0
_dir_l: qword _d_lib_id - _core_dir_tbl, 0
_dir_m: qword _d_mod_ver - _core_dir_tbl, 0
_dir_o: qword _d_org - _core_dir_tbl, 0
_dir_p: qword _d_padto - _core_dir_tbl, _d_pin - _core_dir_tbl, 0
_dir_q: qword _d_qword - _core_dir_tbl, 0
_dir_r: qword _d_reserve - _core_dir_tbl, _d_region - _core_dir_tbl, 0
_dir_s: qword _d_struct - _core_dir_tbl, _d_shader - _core_dir_tbl, 0
_dir_w: qword _d_word - _core_dir_tbl, 0

align 4
// is_reserved(name) -> 1/0
is_reserved:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		let s_name @ abi.s0
		frame save abi.lr, abi.s0, align 16
			s_name = a0
			invoke is_directive
			if r0 == 0 then
				a0 = s_name
				t0 = mem64[state + sapphire.ST_ARCH]
				if t0 == sapphire.ARCH_AARCH64 then
					invoke a64_enc.is_reg
				else
					invoke x86_enc.is_reg
				end
			end
		end
		ret
	end

// ============================================================================
// Module & Symbol Lookup Helpers
// ============================================================================

// Stored keys are caller + 1 (zero is empty). Reserve the last key for
// unit names; hash it as caller 0xfffffffe so rehash needs no special case.
UNIT_NAME_KEY = 0xffffffff

// find_mod_alias(mod_idx, name) -> target_mid or -1
find_mod_alias:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
		let s_name @ abi.s0, s_cur @ abi.s1, s_ht @ abi.s2, s_mask @ abi.s3
		if a0 <s 0 then
			r0 = -1
			ret
		end
		movi @a2, UNIT_NAME_KEY
		if a0 == a2 then
			a2 = mem64[state + sapphire.ST_OUT_BUF]
			if a2 == 0 then
				r0 = -1
				ret
			end
			a2 = mem64[state + sapphire.ST_MOD_ALIAS_HT]
			if a2 == 0 then
				r0 = -1
				ret
			end
			a0 -= 1
		else
			a2 = mem64[state + sapphire.ST_MOD_LEN]
			if a0 >=s a2 then
				r0 = -1
				ret
			end
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(h_sv: u64), align 16
			s_name = a1
			// O(1) FNV-1a open-addressed hash table fast path (guarded for compact difftest stubs)
			a2 = mem64[state + sapphire.ST_OUT_BUF]
			if a2 ~= 0 then
				s_ht = mem64[state + sapphire.ST_MOD_ALIAS_HT]
				if s_ht ~= 0 then
					s_mask = mem64[state + sapphire.ST_MOD_ALIAS_MASK]
					s_cur = a0
					s_cur += 1                  // key_mod = mod_idx + 1 (0 = empty)
					movi @a2, 0x811c9dc5
					movi @a3, 0x01000193
					a2:32 ~= a0:32
					a2:32 *= a3:32
					// Unroll the lookup only; preserve the exact bytewise FNV
					// sequence used by insertion and direct-lowering rollback.
					a0 = s_name
					.fma_hash:
					a1:32 = mem8[a0]
					if a1:32 == 0 then
						goto .fma_hashed
					end
					a2:32 ~= a1:32
					a2:32 *= a3:32
					a1:32 = mem8[a0 + 1]
					if a1:32 ~= 0 then
						a2:32 ~= a1:32
						a2:32 *= a3:32
						a0 += 2
						goto .fma_hash
					end
					.fma_hashed:
					a2 &= s_mask
					.fma_probe:
					a3 = a2
					a3 <<= 4
					a3 += s_ht
					a1:32 = mem32[a3]
					if a1:32 == 0 then
						r0 = -1
						goto .fma_ret
					end
					if a1:32 == s_cur:32 then
						a0 = mem64[a3 + 8]
						if a0 == s_name then
							r0:32 = mem32[a3 + 4]
							goto .fma_ret
						end
						mem64[stack + frame.h_sv] = a2
						a1 = s_name
						invoke sys.streq
						a2 = mem64[stack + frame.h_sv]
						if r0 ~= 0 then
							a3 = a2
							a3 <<= 4
							a3 += s_ht
							r0:32 = mem32[a3 + 4]
							goto .fma_ret
						end
					end
					.fma_nx:
					a2 += 1
					a2 &= s_mask
					goto .fma_probe
				end
			end
			invoke mod_ptr
			s_cur = mem64[r0 + sapphire.MOD_ALIASES]
			while s_cur ~= 0 do
				a0 = mem64[s_cur + sapphire.MA_NAME]
				if a0 == s_name then
					r0 = mem64[s_cur + sapphire.MA_TARGET]
					goto .fma_ret
				end
				a1 = s_name
				invoke sys.streq
				if r0 ~= 0 then
					r0 = mem64[s_cur + sapphire.MA_TARGET]
					goto .fma_ret
				end
				s_cur = mem64[s_cur + sapphire.MA_NEXT]
			end
			r0 = -1
			.fma_ret:
		end
		ret
	end

// bind_mod_alias(caller_mid, name, target_mid) -> 1(ok) or 0(conflict)
bind_mod_alias:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0
		let s_cid @ abi.s0, s_name @ abi.s1, s_tid @ abi.s2, s_ht @ abi.s3, s_mask @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(old_ht: u64, old_cap: u64, idx: u64), align 16
			s_cid = a0
			s_name = a1
			s_tid = a2
			invoke find_mod_alias
			if r0 >=s 0 then
				if r0 == s_tid then
					r0 = 1
				else
					r0 = 0
				end
				goto .bma_ret
			end
			movi @t0, UNIT_NAME_KEY
			if s_cid == t0 then
				s_cid -= 1
				goto .bma_index
			end
			a0 = sapphire.MA_SIZE
			invoke sys.alloc
			mem64[r0 + sapphire.MA_NAME] = s_name
			mem64[r0 + sapphire.MA_TARGET] = s_tid
			s_ht = r0
			a0 = s_cid
			invoke mod_ptr
			t0 = mem64[r0 + sapphire.MOD_ALIASES]
			mem64[s_ht + sapphire.MA_NEXT] = t0
			mem64[r0 + sapphire.MOD_ALIASES] = s_ht
			.bma_index:
			// Insert into ST_MOD_ALIAS_HT (guarded for compact difftest stubs; grows geometrically)
			t0 = mem64[state + sapphire.ST_OUT_BUF]
			if t0 ~= 0 then
				s_ht = mem64[state + sapphire.ST_MOD_ALIAS_HT]
				s_mask = mem64[state + sapphire.ST_MOD_ALIAS_MASK]
				a2 = mem64[state + sapphire.ST_MOD_ALIAS_CNT]
				if s_ht == 0 then
					movi @a0, 256 * 16
					invoke sys.alloc
					s_ht = r0
					s_mask = 255
					mem64[state + sapphire.ST_MOD_ALIAS_HT] = s_ht
					mem64[state + sapphire.ST_MOD_ALIAS_MASK] = s_mask
				else
					a3 = a2
					a3 <<= 1
					if a3 >=u s_mask then
						mem64[stack + frame.old_ht] = s_ht
						t0 = s_mask
						t0 += 1
						mem64[stack + frame.old_cap] = t0
						t0 <<= 1
						a0 = t0
						a0 <<= 4
						s_mask = t0
						s_mask -= 1
						invoke sys.alloc
						s_ht = r0
						mem64[state + sapphire.ST_MOD_ALIAS_HT] = s_ht
						mem64[state + sapphire.ST_MOD_ALIAS_MASK] = s_mask
						t0 = 0
						mem64[stack + frame.idx] = t0
						.bma_rehash:
						a2 = mem64[stack + frame.idx]
						a3 = mem64[stack + frame.old_cap]
						if a2 <u a3 then
							a0 = a2
							a0 <<= 4
							t0 = mem64[stack + frame.old_ht]
							a0 += t0
							a1:32 = mem32[a0]
							if a1:32 ~= 0 then
								// Reinsert (caller_mid = a1 - 1, target = mem32[a0+4], name = mem64[a0+8])
								a1 -= 1
								movi @a2, 0x811c9dc5
								movi @a3, 0x01000193
								a2:32 ~= a1:32
								a2:32 *= a3:32
								a1 = mem64[a0 + 8]
								t0:32 = mem8[a1]
								while t0:32 ~= 0 do
									a2:32 ~= t0:32
									a2:32 *= a3:32
									a1 += 1
									t0:32 = mem8[a1]
								end
								a2 &= s_mask
								.bma_rhp:
								a3 = a2
								a3 <<= 4
								a3 += s_ht
								t0:32 = mem32[a3]
								if t0:32 ~= 0 then
									a2 += 1
									a2 &= s_mask
									goto .bma_rhp
								end
								t0 = mem64[a0]
								mem64[a3] = t0
								t0 = mem64[a0 + 8]
								mem64[a3 + 8] = t0
							end
							t0 = mem64[stack + frame.idx]
							t0 += 1
							mem64[stack + frame.idx] = t0
							goto .bma_rehash
						end
					end
				end
				// Hash (s_cid, s_name) and insert into s_ht
				movi @a2, 0x811c9dc5
				movi @a3, 0x01000193
				a2:32 ~= s_cid:32
				a2:32 *= a3:32
				a0 = s_name
				t0:32 = mem8[a0]
				while t0:32 ~= 0 do
					a2:32 ~= t0:32
					a2:32 *= a3:32
					a0 += 1
					t0:32 = mem8[a0]
				end
				a2 &= s_mask
				.bma_ins:
				a3 = a2
				a3 <<= 4
				a3 += s_ht
				t0:32 = mem32[a3]
				if t0:32 ~= 0 then
					a2 += 1
					a2 &= s_mask
					goto .bma_ins
				end
				t0 = s_cid
				t0 += 1
				mem32[a3] = t0:32
				mem32[a3 + 4] = s_tid:32
				mem64[a3 + 8] = s_name
				t0 = mem64[state + sapphire.ST_MOD_ALIAS_CNT]
				t0 += 1
				mem64[state + sapphire.ST_MOD_ALIAS_CNT] = t0
			end
			r0 = 1
			.bma_ret:
		end
		ret
	end

// alloc_unique_mod_name guarantees uniqueness; repeated includes are idempotent.
index_unit_mod_name:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, saved_id @ abi.t0, res @ abi.ret0
		a1 = mem64[state + sapphire.ST_OUT_BUF]
		if a1 == 0 then
			ret
		end
		frame save abi.lr, align 16
			saved_id = a0
			invoke mod_ptr
			a1 = mem64[res + sapphire.MOD_NAME]
			a2 = saved_id
		end
		movi @a0, UNIT_NAME_KEY
		tail_invoke bind_mod_alias
	end

// find_mod_by_canon_name(name) -> idx or -1
find_mod_by_canon_name:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let s_name @ abi.s0, s_i @ abi.s1, s_len @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_name = a0
			s_i = 0
			s_len = mem64[state + sapphire.ST_MOD_LEN]
			while s_i <s s_len do
				a0 = s_i
				invoke mod_ptr
				a1 = mem64[r0 + sapphire.MOD_NAME]
				a0 = s_name
				invoke sys.streq
				if r0 ~= 0 then
					r0 = s_i
					goto .fmcn_ret
				end
				s_i += 1
			end
			r0 = -1
			.fmcn_ret:
		end
		ret
	end

// fmt_mod_disambig(base_cstr, num) -> arena_cstr ("<base>#<num>")
fmt_mod_disambig:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5
		let n @ abi.ret0, rem @ abi.ret1, ten @ abi.t0, q @ abi.t1
		let s_base @ abi.s0, s_num @ abi.s1, s_pos @ abi.s2, s_dst @ abi.s3
		assert_distinct n, rem
		assert_distinct n, ten
		assert_distinct n, q
		assert_distinct rem, ten
		assert_distinct rem, q
		assert_distinct ten, q
		assert_distinct rem, a4
		assert_distinct rem, a5
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(dig_buf: u8[24]), align 16
			s_base = a0
			s_num = a1
			invoke sys.strlen
			s_pos = n
			a0 = s_pos
			a0 += 24
			invoke sys.alloc
			s_dst = n
			a4 = 0
			while a4 <s s_pos do
				a3:32 = mem8[s_base + a4]
				mem8[s_dst + a4] = a3:32
				a4 += 1
			end
			a3 = '#'
			mem8[s_dst + s_pos] = a3:32
			s_pos += 1
			addr_stack @a4, frame.dig_buf
			a5 = 0
			n = s_num
			ten = 10
			repeat
				if_arch aarch64
					udiv @q, @n, @ten
					msub @rem, @q, @ten, @n
					mov @n, @q
				elseif_arch x86
					xor @rem:32, @rem:32
					div @ten
				end
				rem:32 += '0'
				mem8[a4 + a5] = rem:32
				a5 += 1
			until n == 0
			repeat
				a5 -= 1
				a3:32 = mem8[a4 + a5]
				mem8[s_dst + s_pos] = a3:32
				s_pos += 1
			until a5 == 0
			a3 = 0
			mem8[s_dst + s_pos] = a3:32
			n = s_dst
		end
		ret
	end

// alloc_unique_mod_name(preferred_name, path) -> unique_canon_name
alloc_unique_mod_name:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let s_pref @ abi.s0, s_path @ abi.s1, s_cand @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_pref = a0
			s_path = a1
			invoke find_mod_by_canon_name
			if r0 <s 0 then
				r0 = s_pref
				goto .aumn_ret
			end
			a0 = s_path
			invoke sys.path_module_name
			s_cand = r0
			a0 := r0
			invoke sys.is_valid_ident
			if r0 ~= 0 then
				a0 = s_cand
				invoke is_reserved
				if r0 == 0 then
					a0 = s_cand
					invoke find_mod_by_canon_name
					if r0 <s 0 then
						r0 = s_cand
						goto .aumn_ret
					end
				end
			end
			s_cand = 2
			while s_cand >=s 2 do
				a0 = s_pref
				a1 = s_cand
				invoke fmt_mod_disambig
				s_path = r0
				a0 := r0
				invoke find_mod_by_canon_name
				if r0 <s 0 then
					r0 = s_path
					goto .aumn_ret
				end
				s_cand += 1
			end
			.aumn_ret:
		end
		ret
	end

// find_mod_in_scope(cur_mod, name) -> idx or -1
find_mod_in_scope:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let s_cmod @ abi.s0, s_name @ abi.s1, s_i @ abi.s2, s_len @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			s_cmod = a0
			s_name = a1
			if s_cmod <s 0 then
				goto .fms_unit
			end
			s_len = mem64[state + sapphire.ST_MOD_LEN]
			if s_cmod >=s s_len then
				goto .fms_unit
			end
			// 1. Lexical alias table of cur_mod
			a0 = s_cmod
			a1 = s_name
			invoke find_mod_alias
			if r0 >=s 0 then
				goto .fms_ret
			end
			// 2. Self-name of cur_mod
			a0 = s_cmod
			invoke mod_ptr
			s_i = r0
			a0 = mem64[s_i + sapphire.MOD_NAME]
			a1 = s_name
			invoke sys.streq
			if r0 ~= 0 then
				r0 = s_cmod
				goto .fms_ret
			end
			// Imported modules resolve strictly lexically; include-unit modules also see unit bindings
			a0 = mem64[s_i + sapphire.MOD_FLAGS]
			a0 &= sapphire.MODF_UNIT
			if a0 == 0 then
				r0 = -1
				goto .fms_ret
			end
			.fms_unit:
			s_len = mem64[state + sapphire.ST_MOD_LEN]
			if s_len == 0 then
				r0 = -1
				goto .fms_ret
			end
			// 3a. Root module (mod 0) lexical aliases
			a0 = 0
			a1 = s_name
			invoke find_mod_alias
			if r0 >=s 0 then
				goto .fms_ret
			end
			// 3b. Canonical names of include-unit modules
			a0 = mem64[state + sapphire.ST_OUT_BUF]
			if a0 ~= 0 then
				a0 = mem64[state + sapphire.ST_MOD_ALIAS_HT]
				if a0 ~= 0 then
					movi @a0, UNIT_NAME_KEY
					a1 = s_name
					invoke find_mod_alias
					goto .fms_ret
				end
			end
			s_i = 0
			while s_i <s s_len do
				a0 = s_i
				invoke mod_ptr
				a1 = mem64[r0 + sapphire.MOD_FLAGS]
				a1 &= sapphire.MODF_UNIT
				if a1 ~= 0 then
					a0 = mem64[r0 + sapphire.MOD_NAME]
					a1 = s_name
					invoke sys.streq
					if r0 ~= 0 then
						r0 = s_i
						goto .fms_ret
					end
				end
				s_i += 1
			end
			r0 = -1
			.fms_ret:
		end
		ret
	end

// find_mod_by_name(name) -> idx or -1
find_mod_by_name:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let s_name @ abi.s0
		frame save abi.lr, abi.s0, align 16
			s_name = a0
			a0 = mem64[state + sapphire.ST_CUR_MOD]
			a1 = s_name
			invoke find_mod_in_scope
			if r0 <s 0 then
				a0 = s_name
				invoke find_mod_by_canon_name
			end
		end
		ret
	end

// Tail-enter one leaf for both symbol tables. A zero field requests just
// the hash for insertion and growth.
find_ordinary_sym:
	do
		let field @ abi.arg3
		field = sapphire.SM_MOD
		tail_invoke _symbol_slot
	end

find_local_sym:
	do
		let field @ abi.arg3
		field = sapphire.SM_PARENT
		tail_invoke _symbol_slot
	end

sym_hash:
	do
		let field @ abi.arg3
		field = 0
		tail_invoke _symbol_slot
	end

_symbol_slot:
	do
		let owner @ abi.arg0, name @ abi.arg1, hash @ abi.arg2, field @ abi.arg3
		let cursor @ abi.arg4, chunk @ abi.arg5, scan @ abi.t0, tmp @ abi.t1, res @ abi.ret0
		cursor = name
		movi @hash, 0x811c9dc5
		hash:32 ~= owner:32
		tmp = mem64[state + sapphire.ST_OUT_BUF]
		if tmp == 0 then
			movi @tmp, 0x01000193
			hash:32 *= tmp:32
			chunk:32 = mem8[cursor]
			while chunk ~= 0 do
				hash:32 ~= chunk:32
				hash:32 *= tmp:32
				cursor += 1
				chunk:32 = mem8[cursor]
			end
			goto .hashed
		end
		movi @tmp, 0x9e3779b185ebca87
		hash *= tmp
		.words:
		tmp = cursor
		tmp &= 4095
		if tmp >u 4088 then
			// Keep chunk boundaries relative to the name, not the page.
			chunk = 0
			scan = 0
			repeat
				tmp:32 = mem8[cursor + scan]
				if tmp == 0 then
					// Shift the partial word down, padding with zeroes.
					repeat
						chunk >>= 8
						scan += 1
					until scan == 8
					goto .tail
				end
				chunk >>= 8
				tmp <<= 56
				chunk |= tmp
				scan += 1
			until scan == 8
		else
			chunk = mem64[cursor]
			scan = chunk
			movi @tmp, 0x0101010101010101
			scan -= tmp
			tmp = chunk
			tmp = ~tmp
			scan &= tmp
			movi @tmp, 0x8080808080808080
			scan &= tmp
			if scan ~= 0 then
				// The lowest set bit marks the first NUL's high bit.
				// Keep only whole bytes below it, ignoring later flags.
				tmp = scan
				tmp -= 1
				tmp ~= scan
				tmp >>= 8
				chunk &= tmp
				goto .tail
			end
		end
		hash ~= chunk
		movi @tmp, 0x9e3779b185ebca87
		hash *= tmp
		cursor += 8
		goto .words
		.tail:
		movi @tmp, 0x9e3779b185ebca87
		hash ~= chunk
		hash *= tmp
		tmp = hash
		tmp >>= 32
		hash:32 ~= tmp:32
		.hashed:
		if field == 0 then
			res = hash
			ret
		end
		let ht @ abi.arg3, mask @ abi.arg4, cur @ abi.arg5, sid @ abi.t0
		mask = mem64[state + sapphire.ST_OUT_BUF]
		if field == sapphire.SM_PARENT then
			goto .local
		end
		if mask ~= 0 then
			mask = mem64[state + sapphire.ST_SYM_HT_MASK]
		end
		if mask == 0 then
			movi @mask, SYM_HT_MASK
		end
		hash &= mask
		ht = mem64[state + sapphire.ST_SYM_HT]
		.fos_probe:
		sid:32 = mem32[ht + hash * 4]
		if sid == 0 then
			res = -1
			ret
		end
		sid -= 1
		cur = sid
		cur <<= 7
		tmp = mem64[state + sapphire.ST_SYMS]
		cur += tmp
		tmp = mem64[cur + sapphire.SM_MOD]
		if tmp == owner then
			cur = mem64[cur + sapphire.SM_NAME]
			if cur == name then
				res = sid
				ret
			end
			sid = name
			.fos_eq:
			ht:32 = mem8[cur]
			tmp:32 = mem8[sid]
			if ht:32 ~= tmp:32 then
				ht = mem64[state + sapphire.ST_SYM_HT]
				goto .fos_nx
			end
			if ht:32 == 0 then
				ht = mem64[state + sapphire.ST_SYM_HT]
				res:32 = mem32[ht + hash * 4]
				res -= 1
				ret
			end
			cur += 1
			sid += 1
			goto .fos_eq
		end
		.fos_nx:
		hash += 1
		hash &= mask
		goto .fos_probe
		.local:
		if mask ~= 0 then
			mask = mem64[state + sapphire.ST_LOC_HT_MASK]
		end
		if mask == 0 then
			movi @mask, SYM_HT_MASK
		end
		hash &= mask
		ht = mem64[state + sapphire.ST_LOC_HT]
		.fls_probe:
		sid:32 = mem32[ht + hash * 4]
		if sid == 0 then
			res = -1
			ret
		end
		sid -= 1
		cur = sid
		cur <<= 7
		tmp = mem64[state + sapphire.ST_SYMS]
		cur += tmp
		tmp = mem64[cur + sapphire.SM_PARENT]
		if tmp == owner then
			cur = mem64[cur + sapphire.SM_NAME]
			if cur == name then
				res = sid
				ret
			end
			sid = name
			.fls_eq:
			ht:32 = mem8[cur]
			tmp:32 = mem8[sid]
			if ht:32 ~= tmp:32 then
				ht = mem64[state + sapphire.ST_LOC_HT]
				goto .fls_nx
			end
			if ht:32 == 0 then
				ht = mem64[state + sapphire.ST_LOC_HT]
				res:32 = mem32[ht + hash * 4]
				res -= 1
				ret
			end
			cur += 1
			sid += 1
			goto .fls_eq
		end
		.fls_nx:
		hash += 1
		hash &= mask
		goto .fls_probe
	end

// try_eval_region_param(Expr*) -> (lo @ ret0, hi @ arg1, flags @ arg2, ok @ arg3, found @ arg4)
try_eval_region_param:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_ex @ abi.s0, s_reg @ abi.s1, s_params @ abi.s2, s_i @ abi.s3, s_rp @ abi.s4
		assert_distinct r0, a1
		assert_distinct r0, a2
		assert_distinct r0, a3
		assert_distinct r0, a4
		assert_distinct a1, a2
		assert_distinct a1, a3
		assert_distinct a1, a4
		assert_distinct a2, a3
		assert_distinct a2, a4
		assert_distinct a3, a4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ev_rid: u64, plen: u64, sv_mod: u64, sv_scope: u64, sv_reg: u64), align 16
			s_ex = a0
			t0:32 = mem32[s_ex + sapphire.EX_KIND]
			if t0 ~= sapphire.EXPR_SYM then
				goto .tep_none
			end
			t0 = mem64[state + sapphire.ST_EVAL_REGION]
			if t0 <s 0 then
				goto .tep_none
			end
			mem64[stack + frame.ev_rid] = t0
			a0 = t0
			invoke reg_ptr
			s_reg = r0
			s_params = mem64[s_reg + sapphire.RG_PARAMS]
			t0 = mem64[s_reg + sapphire.RG_PARAM_LEN]
			mem64[stack + frame.plen] = t0
			s_i = 0
			.tep_lp:
			t0 = mem64[stack + frame.plen]
			if s_i <s t0 then
				s_rp = sapphire.RP_SIZE
				s_rp *= s_i
				s_rp += s_params
				a0 = mem64[s_rp + sapphire.RP_NAME]
				a1 = mem64[s_ex + sapphire.EX_B]
				invoke sys.streq
				if r0 ~= 0 then
					goto .tep_found
				end
				s_i += 1
				goto .tep_lp
			end
			goto .tep_none
			.tep_found:
			t0 = mem64[s_rp + sapphire.RP_EVAL]
			if t0 ~= 0 then
				a0 = mem64[s_ex + sapphire.EX_FILE]
				a1 = mem64[s_ex + sapphire.EX_LINE]
				addr.near @a2, _m_param_cycle
				invoke sys.diag_err
				r0 = 0
				a1 = 0
				a2 = 0
				a3 = 0
				a4 = 1
				goto .tep_ret
			end
			t0 = 1
			mem64[s_rp + sapphire.RP_EVAL] = t0
			t0 = mem64[s_rp + sapphire.RP_ARG]
			if t0 ~= 0 then
				a1 = mem64[s_rp + sapphire.RP_ARG_MOD]
				a2 = mem64[s_rp + sapphire.RP_ARG_REGION]
			else
				t0 = mem64[s_rp + sapphire.RP_DEFAULT]
				if t0 == 0 then
					goto .tep_none
				end
				a1 = mem64[s_reg + sapphire.RG_MOD]
				a2 = mem64[stack + frame.ev_rid]
			end
			t1 = mem64[state + sapphire.ST_CUR_MOD]
			mem64[stack + frame.sv_mod] = t1
			t1 = mem64[state + sapphire.ST_CUR_SCOPE]
			mem64[stack + frame.sv_scope] = t1
			t1 = mem64[state + sapphire.ST_EVAL_REGION]
			mem64[stack + frame.sv_reg] = t1
			mem64[state + sapphire.ST_CUR_MOD] = a1
			t1 = mem64[s_rp + sapphire.RP_ARG_SCOPE]
			mem64[state + sapphire.ST_CUR_SCOPE] = t1
			mem64[state + sapphire.ST_EVAL_REGION] = a2
			a0 = t0
			invoke expr.eval
			t0 = 0
			mem64[s_rp + sapphire.RP_EVAL] = t0
			t0 = mem64[stack + frame.sv_mod]
			mem64[state + sapphire.ST_CUR_MOD] = t0
			t0 = mem64[stack + frame.sv_scope]
			mem64[state + sapphire.ST_CUR_SCOPE] = t0
			t0 = mem64[stack + frame.sv_reg]
			mem64[state + sapphire.ST_EVAL_REGION] = t0
			a4 = 1
			goto .tep_ret
			.tep_none:
			r0 = 0
			a1 = 0
			a2 = 0
			a3 = 0
			a4 = 0
			.tep_ret:
		end
		ret
	end
_m_param_cycle: byte "cyclic region parameter evaluation", 0
align 4

// ============================================================================
// Symbol Resolution Callback for expr.eval
// ============================================================================

// resolve_alias_sym(sym_idx) -> canonical_sym_idx or -1
resolve_alias_sym:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let s_sid @ abi.s0, s_depth @ abi.s1, s_sym @ abi.s2, s_tmod @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			s_sid = a0
			s_depth = 0
			while s_sid >=s 0 do
				a0 = s_sid
				invoke sym_ptr
				s_sym = r0
				t0 = mem64[s_sym + sapphire.SM_KIND]
				if t0 ~= sapphire.SYM_ALIAS then
					r0 = s_sid
					goto .ras_ret
				end
				if s_depth >=s 32 then
					r0 = -1
					goto .ras_ret
				end
				s_depth += 1
				a1 = mem64[s_sym + sapphire.SM_ADDR]
				if a1 ~= 0 then
					a0 = mem64[s_sym + sapphire.SM_MOD]
					invoke find_mod_in_scope
					s_tmod = r0
					if s_tmod <s 0 then
						r0 = -1
						goto .ras_ret
					end
				else
					s_tmod = mem64[s_sym + sapphire.SM_MOD]
				end
				a0 = s_tmod
				a1 = mem64[s_sym + sapphire.SM_CACHE_LO]
				invoke find_ordinary_sym
				s_sid = r0
			end
			r0 = -1
			.ras_ret:
		end
		ret
	end

// _find_ordinary_or_alias_member(mod_idx: arg0, name: arg1) -> sym_idx or -1
// Tries find_ordinary_sym(mod_idx, name) first; if not found and name has '.',
// splits at first '.' into (prefix, suffix), follows SYM_ALIAS chain on prefix
// (e.g. `alias Pair = s.Pair`), and looks up `<target_prefix>.<suffix>` in target module.
_find_ordinary_or_alias_member:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_mod @ abi.s0, s_name @ abi.s1, s_suf @ abi.s2, s_depth @ abi.s3, s_pref @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_mod = a0
			s_name = a1
			invoke find_ordinary_sym
			if r0 >=s 0 then
				goto .foa_ret
			end
			t0 = s_name
			s_suf = 0
			.foa_scan:
			t1 = mem8[t0]
			if t1:32 == 0 then
				r0 = -1
				goto .foa_ret
			end
			if t1:32 == '.' then
				s_suf = t0
				s_suf += 1
				goto .foa_split
			end
			if t1:32 == '_' then
				t1 = mem8[t0 + 1]
				if t1:32 == '_' then
					s_suf = t0
					goto .foa_split
				end
			end
			t0 += 1
			goto .foa_scan
			.foa_split:
			s_depth = t0
			s_depth -= s_name
			if s_depth == 0 then
				r0 = -1
				goto .foa_ret
			end
			a0 = s_depth
			a0 += 1
			invoke sys.alloc
			s_pref = r0
			a0 = s_pref
			a1 = s_name
			t0 = s_depth
			while t0 ~= 0 do
				t1 = mem8[a1]
				mem8[a0] = t1
				a1 += 1
				a0 += 1
				t0 -= 1
			end
			t1 = 0
			mem8[a0] = t1
			s_depth = 0
			while s_mod >=s 0 do
				if s_depth >=s 32 then
					goto .foa_chain_done
				end
				a0 = s_mod
				a1 = s_pref
				invoke find_ordinary_sym
				if r0 <s 0 then
					goto .foa_chain_done
				end
				a0 := r0
				invoke sym_ptr
				t0 = mem64[r0 + sapphire.SM_KIND]
				if t0 ~= sapphire.SYM_ALIAS then
					goto .foa_chain_done
				end
				s_name = r0
				a1 = mem64[s_name + sapphire.SM_ADDR]
				if a1 ~= 0 then
					a0 = mem64[s_name + sapphire.SM_MOD]
					invoke find_mod_in_scope
					s_mod = r0
				else
					s_mod = mem64[s_name + sapphire.SM_MOD]
				end
				s_pref = mem64[s_name + sapphire.SM_CACHE_LO]
				s_depth += 1
			end
			.foa_chain_done:
			if s_depth == 0 then
				r0 = -1
				goto .foa_ret
			end
			if s_mod <s 0 then
				r0 = -1
				goto .foa_ret
			end
			t0 = mem8[s_suf - 1]
			if t0:32 ~= '.' then
				// Method/variant suffix starts with "__": concatenate s_pref + s_suf
				a0 = s_pref
				invoke sys.strlen
				s_depth = r0
				a0 = s_suf
				invoke sys.strlen
				a0 := r0
				a0 += s_depth
				a0 += 1
				invoke sys.alloc
				s_name = r0
				a0 = s_name
				a1 = s_pref
				.foa_cp1:
				t1 = mem8[a1]
				if t1:32 ~= 0 then
					mem8[a0] = t1
					a0 += 1
					a1 += 1
					goto .foa_cp1
				end
				a1 = s_suf
				.foa_cp2:
				t1 = mem8[a1]
				mem8[a0] = t1
				if t1:32 ~= 0 then
					a0 += 1
					a1 += 1
					goto .foa_cp2
				end
				a1 = s_name
			else
				a0 = s_pref
				a1 = s_suf
				invoke sys.str_join_dot
				a1 = r0
			end
			a0 = s_mod
			invoke find_ordinary_sym
			.foa_ret:
		end
		ret
	end

// resolve_sym(Expr*) -> (lo @ ret0, hi @ arg1, flags @ arg2, ok @ arg3)
resolve_sym:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_ex @ abi.s0, s_sym @ abi.s1, s_sid @ abi.s2, s_tmp @ abi.s3
		assert_distinct r0, a1
		assert_distinct r0, a2
		assert_distinct r0, a3
		assert_distinct a1, a2
		assert_distinct a1, a3
		assert_distinct a2, a3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(sv_mod: u64, sv_scope: u64, sv_dol: u64, sv_mord: u64, sv_dinv: u64), align 16
			s_ex = a0
			t0:32 = mem32[s_ex + sapphire.EX_KIND]
			if t0 == sapphire.EXPR_PRIV_SYM then
				r0 = mem64[s_ex + sapphire.EX_LO]
				goto .rs_got_sid
			end
			if t0 == sapphire.EXPR_LOCAL then
				a0 = mem64[state + sapphire.ST_CUR_SCOPE]
				if a0 <s 0 then
					addr.near @a2, _rs_m_noscope
					goto .rs_diag_fail
				end
				a3 = sapphire.SM_PARENT
				goto .rs_direct
			end
			if t0 == sapphire.EXPR_QUAL then
				// Only the three built-in namespaces can bypass lexical lookup.
				a0 = mem64[s_ex + sapphire.EX_A]
				t0 = mem8[a0]
				if t0 == 'a' then
					goto .rs_abi
				elseif t0 == 'g' then
					goto .rs_gpu
				elseif t0 ~= 'f' then
					goto .rs_qual_mod
				end
				addr.near @a1, _rs_s_frame
				invoke sys.streq
				if r0 ~= 0 then
					a0 = mem64[state + sapphire.ST_EVAL_FRAME]
					if a0 == 0 then
						a0 = mem64[state + sapphire.ST_ACT_FRAME]
					end
					if a0 ~= 0 then
						a1 = mem64[s_ex + sapphire.EX_B]
						invoke frames.lookup_const
						if r1 == 0 then
							addr.near @a2, _rs_m_bad_frame
							goto .rs_diag_fail
						end
						t0 = -1
						mem64[state + sapphire.ST_EV_RSYM] = t0
						mem64[state + sapphire.ST_EV_RREG] = t0
						t0 = 0
						mem64[state + sapphire.ST_EV_RADD] = t0
						mem64[state + sapphire.ST_EV_ROP] = t0
						a1 = 0
						a2 = 0
						a3 = 1
						goto .rs_ret
					end
					goto .rs_qual_mod
				end
				goto .rs_qual_mod
				.rs_abi:
				t0 = mem64[state + sapphire.ST_ABI]
				if t0 ~= 0 then
					a0 = mem64[s_ex + sapphire.EX_A]
					addr.near @a1, _rs_s_abi
					invoke sys.streq
					if r0 ~= 0 then
						a0 = mem64[s_ex + sapphire.EX_B]
						invoke core_abi.abi_lookup_const
						if r1 ~= 0 then
							t0 = -1
							mem64[state + sapphire.ST_EV_RSYM] = t0
							mem64[state + sapphire.ST_EV_RREG] = t0
							t0 = 0
							mem64[state + sapphire.ST_EV_RADD] = t0
							mem64[state + sapphire.ST_EV_ROP] = t0
							a1 = 0
							a2 = 0
							a3 = 1
							goto .rs_ret
						end
						goto .rs_qual_mod
					end
				end
				goto .rs_qual_mod
				.rs_gpu:
				t0 = mem64[state + sapphire.ST_GPU]
				if t0 ~= 0 then
					a0 = mem64[s_ex + sapphire.EX_A]
					addr.near @a1, _rs_s_gpu
					invoke sys.streq
					if r0 ~= 0 then
						a0 = mem64[s_ex + sapphire.EX_B]
						invoke core_abi.gpu_lookup_const
						if r1 ~= 0 then
							t0 = -1
							mem64[state + sapphire.ST_EV_RSYM] = t0
							mem64[state + sapphire.ST_EV_RREG] = t0
							t0 = 0
							mem64[state + sapphire.ST_EV_RADD] = t0
							mem64[state + sapphire.ST_EV_ROP] = t0
							a1 = 0
							a2 = 0
							a3 = 1
							goto .rs_ret
						end
					end
				end
				.rs_qual_mod:
				a0 = mem64[state + sapphire.ST_CUR_MOD]
				a1 = mem64[s_ex + sapphire.EX_A]
				invoke find_mod_in_scope
				if r0 >=s 0 then
					a0 := r0
					a3 = sapphire.SM_MOD
					goto .rs_direct
				end
				// Try local "EX_A.EX_B" (struct/enum member)
				a0 = mem64[s_ex + sapphire.EX_B]
				a1 = '.'
				invoke sys.str_has_char
				if r0 ~= 0 then
					addr.near @a2, _rs_m_badmod
					goto .rs_diag_fail
				end
				a0 = mem64[s_ex + sapphire.EX_A]
				a1 = mem64[s_ex + sapphire.EX_B]
				invoke sys.str_join_dot
				a1 = r0
				a0 = mem64[state + sapphire.ST_CUR_MOD]
				invoke _find_ordinary_or_alias_member
				if r0 <s 0 then
					addr.near @a2, _rs_m_badmod
					goto .rs_diag_fail
				end
				goto .rs_got_sid
			end

			// EXPR_SYM: region params have precedence over module symbols
			t0 = mem64[state + sapphire.ST_EVAL_REGION]
			if t0 >=s 0 then
				a0 = s_ex
				invoke try_eval_region_param
				if a4 ~= 0 then
					goto .rs_ret
				end
			end
			a0 = mem64[state + sapphire.ST_CUR_MOD]
			a3 = sapphire.SM_MOD
			.rs_direct:
			// SYM, LOCAL and QUAL have no operator. Remember a direct hit as
			// sid+1, never a moving Symbol pointer or an alias's final target.
			// Recheck identity and owner on every pass; synthesized names with
			// equal bytes but different addresses still use the full lookup.
			a1 = mem64[s_ex + sapphire.EX_B]
			s_sid:32 = mem32[s_ex + sapphire.EX_OP]
			s_sid -= 1
			t0 = mem64[state + sapphire.ST_SYM_LEN]
			if s_sid >=u t0 then
				goto .rs_lookup
			end
			s_sym = s_sid
			s_sym <<= 7
			t0 = mem64[state + sapphire.ST_SYMS]
			s_sym += t0
			t0 = mem64[s_sym + sapphire.SM_NAME]
			if t0 ~= a1 then
				goto .rs_lookup
			end
			t0 = mem64[s_sym + a3]
			if t0 ~= a0 then
				goto .rs_lookup
			end
			t0 = mem64[s_sym + sapphire.SM_KIND]
			if a3 == sapphire.SM_PARENT then
				if t0 == sapphire.SYM_LOCAL_LABEL then
					goto .rs_have_sym
				end
			elseif t0 ~= sapphire.SYM_LOCAL_LABEL then
				if t0 ~= sapphire.SYM_PRIVATE_LABEL then
					goto .rs_have_sym
				end
			end
			.rs_lookup:
			t0:32 = mem32[s_ex + sapphire.EX_KIND]
			if t0 == sapphire.EXPR_QUAL then
				invoke _find_ordinary_or_alias_member
				if r0 <s 0 then
					goto .rs_got_sid
				end
			else
				invoke _symbol_slot
			end
			if r0 >=s 0 then
				t0 = r0
				t0 += 1
				mem32[s_ex + sapphire.EX_OP] = t0:32
				goto .rs_got_sid
			end
			t0:32 = mem32[s_ex + sapphire.EX_KIND]
			if t0 == sapphire.EXPR_LOCAL then
				goto .rs_got_sid
			end
			// Fallback: global --fuzz-cov bitmap symbols live in root module 0
			t0 = mem64[state + sapphire.ST_FUZZ_COV]
			if t0 ~= 0 then
				a0 = mem64[s_ex + sapphire.EX_B]
				addr.near @a1, _rs_s_fcov_map
				invoke sys.streq
				if r0 == 0 then
					a0 = mem64[s_ex + sapphire.EX_B]
					addr.near @a1, _rs_s_fcov_prev
					invoke sys.streq
				end
				if r0 ~= 0 then
					a0 = 0
					a1 = mem64[s_ex + sapphire.EX_B]
					invoke find_ordinary_sym
					if r0 >=s 0 then
						goto .rs_got_sid
					end
				end
			end
			// Fallback: CLI -D defines
			a0 = mem64[s_ex + sapphire.EX_B]
			invoke core_decl.find_cli_define
			if a2 == 0 then
				addr.near @a2, _rs_m_unres
				goto .rs_diag_fail
			end
			a2 = 0
			a3 = 1
			goto .rs_ret

			.rs_got_sid:
			if r0 <s 0 then
				addr.near @a2, _rs_m_unres
				goto .rs_diag_fail
			end
			s_sid = r0
			a0 := r0
			invoke sym_ptr
			s_sym = r0
			.rs_have_sym:
			t0 = -1
			mem64[state + sapphire.ST_EV_RSYM] = t0
			mem64[state + sapphire.ST_EV_RREG] = t0
			t0 = 0
			mem64[state + sapphire.ST_EV_RADD] = t0
			mem64[state + sapphire.ST_EV_ROP] = t0

			// Follow SYM_ALIAS chain
			t0 = mem64[s_sym + sapphire.SM_KIND]
			if t0 == sapphire.SYM_ALIAS then
				a0 = s_sid
				invoke resolve_alias_sym
				if r0 <s 0 then
					addr.near @a2, _rs_m_alias_unres
					goto .rs_diag_fail
				end
				t0 = mem64[s_sym + sapphire.SM_OBJ_META]
				t0 &= 1
				if t0 == 0 then
					s_sid = r0
				end
				a0 := r0
				invoke sym_ptr
				s_sym = r0
			end

			t0 = mem64[state + sapphire.ST_LAYOUT_ONLY]
			if t0 ~= 0 then
				t0 = mem64[s_sym + sapphire.SM_KIND]
				if t0 ~= sapphire.SYM_CONST then
					addr.near @a2, _rs_m_lay_lbl
					goto .rs_diag_fail
				end
				t0 = mem64[s_sym + sapphire.SM_ORDER]
				t1 = mem64[state + sapphire.ST_MAX_ORD]
				if t0 >=s t1 then
					addr.near @a2, _rs_m_lay_ord
					goto .rs_diag_fail
				end
			end

			t0 = mem64[s_sym + sapphire.SM_KIND]
			if t0 == sapphire.SYM_CONST then
				goto .rs_const
			end
			if t0 == sapphire.SYM_EXTERN then
				t0 = mem64[state + sapphire.ST_OUT_FMT]
				if t0 ~= sapphire.FMT_OBJECT then
					addr.near @a2, _rs_m_ext_raw
					goto .rs_diag_fail
				end
				mem64[state + sapphire.ST_EV_RSYM] = s_sid
				t0 = -1
				mem64[state + sapphire.ST_EV_RREG] = t0
				t0 = 0
				mem64[state + sapphire.ST_EV_RADD] = t0
				mem64[state + sapphire.ST_EV_ROP] = t0
				r0 = 0
				a1 = 0
				a2 = sapphire.EVF_ADDR | sapphire.EVF_LABEL_DEP
				a3 = 1
				goto .rs_ret
			end

			// Label / Local Label
			t0 = mem64[s_sym + sapphire.SM_ADDR_DEF]
			if t0 ~= 0 then
				t0 = mem64[state + sapphire.ST_OUT_FMT]
				if t0 ~= sapphire.FMT_RAW then
					mem64[state + sapphire.ST_EV_RSYM] = s_sid
					t0 = mem64[s_sym + sapphire.SM_REG_IDX]
					mem64[state + sapphire.ST_EV_RREG] = t0
				end
				r0 = mem64[s_sym + sapphire.SM_ADDR]
				a1 = 0
				a2 = sapphire.EVF_ADDR | sapphire.EVF_LABEL_DEP
				a3 = 1
				goto .rs_ret
			end
			t0 = mem64[state + sapphire.ST_ALLOW_UNRES]
			if t0 ~= 0 then
				t0 = mem64[state + sapphire.ST_OUT_FMT]
				if t0 ~= sapphire.FMT_RAW then
					mem64[state + sapphire.ST_EV_RSYM] = s_sid
					t0 = mem64[s_sym + sapphire.SM_REG_IDX]
					mem64[state + sapphire.ST_EV_RREG] = t0
				end
				r0 = 0
				a1 = 0
				a2 = sapphire.EVF_ADDR | sapphire.EVF_LABEL_DEP | sapphire.EVF_UNRES
				a3 = 1
				goto .rs_ret
			end
			t0 = mem64[s_sym + sapphire.SM_REG_IDX]
			if t0 >=s 0 then
				a0 = t0
				invoke reg_ptr
				t0 = mem64[r0 + sapphire.RG_EMITTED]
				if t0 == 0 then
					addr.near @a2, _rs_m_unemit_reg
					goto .rs_diag_fail
				end
			end
			addr.near @a2, _rs_m_unres
			goto .rs_diag_fail

			.rs_const:
			t0 = mem64[s_sym + sapphire.SM_EVAL_ST]
			if t0 <s 0 then
				t1 = mem64[state + sapphire.ST_LAYOUT_ONLY]
				if t1 == 0 then
					r0 = mem64[s_sym + sapphire.SM_CACHE_LO]
					a1 = mem64[s_sym + sapphire.SM_CACHE_HI]
					a2 = mem64[s_sym + sapphire.SM_CACHE_FLG]
					a3 = 1
					goto .rs_ret
				end
			end
			t1 = mem64[state + sapphire.ST_EVAL_GEN]
			t0 -= t1
			if t0 == 2 then
				r0 = mem64[s_sym + sapphire.SM_CACHE_LO]
				a1 = mem64[s_sym + sapphire.SM_CACHE_HI]
				a2 = mem64[s_sym + sapphire.SM_CACHE_FLG]
				goto .rs_const_chk_layout
			end
			if t0 == 1 then
				addr.near @a2, _rs_m_cycle
				goto .rs_diag_fail
			end

			t1 |= 1
			mem64[s_sym + sapphire.SM_EVAL_ST] = t1

			t0 = mem64[state + sapphire.ST_CUR_MOD]
			mem64[stack + frame.sv_mod] = t0
			t0 = mem64[state + sapphire.ST_CUR_SCOPE]
			mem64[stack + frame.sv_scope] = t0
			t0 = mem64[state + sapphire.ST_CUR_DOLLAR]
			mem64[stack + frame.sv_dol] = t0
			t0 = mem64[state + sapphire.ST_MAX_ORD]
			mem64[stack + frame.sv_mord] = t0
			t0 = mem64[state + sapphire.ST_DOLLAR_INV]
			mem64[stack + frame.sv_dinv] = t0

			t0 = mem64[s_sym + sapphire.SM_MOD]
			mem64[state + sapphire.ST_CUR_MOD] = t0
			t0 = mem64[s_sym + sapphire.SM_PARENT]
			mem64[state + sapphire.ST_CUR_SCOPE] = t0
			t0 = mem64[state + sapphire.ST_LAYOUT_ONLY]
			if t0 ~= 0 then
				t0 = mem64[s_sym + sapphire.SM_ORDER]
				mem64[state + sapphire.ST_MAX_ORD] = t0
			else
				s_tmp = mem64[s_sym + sapphire.SM_ADDR_DEF]
				if s_tmp <s 0 then
					t0 = 1
					mem64[state + sapphire.ST_DOLLAR_INV] = t0
				else
					t0 = 0
					mem64[state + sapphire.ST_DOLLAR_INV] = t0
					t0 = mem64[state + sapphire.ST_OUT_FMT]
					if t0 == sapphire.FMT_OBJECT then
						t0 = mem64[s_sym + sapphire.SM_REG_IDX]
						if t0 <s 0 then
							t0 = 1
							mem64[state + sapphire.ST_DOLLAR_INV] = t0
						else
							a0 = t0
							invoke reg_ptr
							t0 = mem64[r0 + sapphire.RG_STMTS]
							t1 = sapphire.SN_SIZE
							t1 *= s_tmp
							t0 += t1
							t0 = mem64[t0 + sapphire.SN_OFFSET]
							mem64[state + sapphire.ST_CUR_DOLLAR] = t0
						end
					else
						t1 = mem64[state + sapphire.ST_STMT_LEN]
						if s_tmp >=s 0 then
							if s_tmp <s t1 then
								a0 = s_tmp
								invoke stmt_ptr
								t0 = mem64[r0 + sapphire.SN_OFFSET]
								t1 = mem64[state + sapphire.ST_ORG]
								t0 += t1
								mem64[state + sapphire.ST_CUR_DOLLAR] = t0
							end
						end
					end
				end
			end

			a0 = mem64[s_sym + sapphire.SM_ADDR]
			invoke expr.eval

			t0 = mem64[stack + frame.sv_mod]
			mem64[state + sapphire.ST_CUR_MOD] = t0
			t0 = mem64[stack + frame.sv_scope]
			mem64[state + sapphire.ST_CUR_SCOPE] = t0
			t0 = mem64[stack + frame.sv_dol]
			mem64[state + sapphire.ST_CUR_DOLLAR] = t0
			t0 = mem64[stack + frame.sv_mord]
			mem64[state + sapphire.ST_MAX_ORD] = t0
			t0 = mem64[stack + frame.sv_dinv]
			mem64[state + sapphire.ST_DOLLAR_INV] = t0

			if a3 == 0 then
				t0 = 0
				mem64[s_sym + sapphire.SM_EVAL_ST] = t0
				goto .rs_fail
			end
			t0 = a2
			t0 &= sapphire.EVF_UNRES
			if t0 ~= 0 then
				t0 = 0
				mem64[s_sym + sapphire.SM_EVAL_ST] = t0
			else
				mem64[s_sym + sapphire.SM_CACHE_LO] = r0
				mem64[s_sym + sapphire.SM_CACHE_HI] = a1
				mem64[s_sym + sapphire.SM_CACHE_FLG] = a2
				t0 = mem64[state + sapphire.ST_EVAL_GEN]
				t0 |= 2
				t1 = a2
				t1 &= sapphire.EVF_ADDR | sapphire.EVF_LABEL_DEP | sapphire.EVF_UNRES
				if t1 == 0 then
					t1 = mem64[state + sapphire.ST_LAYOUT_ONLY]
					if t1 == 0 then
						t1 = mem64[state + sapphire.ST_EVAL_REGION]
						if t1 <s 0 then
							t1 = mem64[state + sapphire.ST_EVAL_FRAME]
							if t1 == 0 then
								t1 = mem64[state + sapphire.ST_ACT_FRAME]
								if t1 == 0 then
									t0 = -1
								end
							end
						end
					end
				end
				mem64[s_sym + sapphire.SM_EVAL_ST] = t0
			end

			.rs_const_chk_layout:
			t0 = mem64[state + sapphire.ST_LAYOUT_ONLY]
			if t0 ~= 0 then
				t0 = a2
				t0 &= sapphire.EVF_ADDR | sapphire.EVF_LABEL_DEP
				if t0 ~= 0 then
					addr.near @a2, _rs_m_lay_lbl
					goto .rs_diag_fail
				end
			end
			a3 = 1
			goto .rs_ret

			.rs_diag_fail:
			a0 = mem64[s_ex + sapphire.EX_FILE]
			a1 = mem64[s_ex + sapphire.EX_LINE]
			invoke sys.diag_err
			.rs_fail:
			r0 = 0
			a1 = 0
			a2 = 0
			a3 = 0
			.rs_ret:
		end
		ret
	end

_rs_s_frame:     byte "frame", 0
_rs_s_fcov_map:  byte "__fuzz_cov_map", 0
_rs_s_fcov_prev: byte "__fuzz_cov_prev", 0
_rs_s_abi:       byte "abi", 0
_rs_s_gpu:       byte "gpu", 0
_rs_m_bad_frame: byte "unknown frame member", 0
_rs_m_ext_raw:   byte "'extern' symbol cannot be resolved in flat-binary ('raw') output", 0
_rs_m_noscope:   byte "local label referenced before any ordinary label", 0
_rs_m_badmod:    byte "unknown module name", 0
_rs_m_unres:     byte "unresolved symbol name", 0
_rs_m_alias_unres: byte "unresolved or cyclic symbol alias target", 0
_rs_m_unemit_reg: byte "symbol belongs to an unemitted region", 0
_rs_m_lay_lbl:   byte "layout expression cannot depend on labels", 0
_rs_m_lay_ord:   byte "layout expression must use earlier numeric constants", 0
_rs_m_cycle:     byte "cyclic constant definition", 0
align 4

// ============================================================================
// Symbol & Statement Insertion Helpers
// ============================================================================

// grow_sym_table() — geometrically double ST_SYMS backing store (zero artificial cap)
grow_sym_table:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		frame save abi.lr, align 16
			a0 = mem64[state + sapphire.ST_SYMS]
			a1 = mem64[state + sapphire.ST_SYM_CAP]
			a2 = sapphire.SM_SIZE
			a3 = a1
			a3 += 1
			invoke storage.grow_array
			mem64[state + sapphire.ST_SYMS] = r0
			mem64[state + sapphire.ST_SYM_CAP] = r1
		end
		ret
	end

// add_sym(kind, name, mod, parent, file, line) -> sym_idx
add_sym:
	do
		let kind @ abi.arg0, name @ abi.arg1, mod @ abi.arg2
		let parent @ abi.arg3, file @ abi.arg4, line @ abi.arg5
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_sid @ abi.s0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(sk: u64, sn: u64, sm: u64, sp: u64, sf: u64, sl: u64), align 16
			t0 = mem64[state + sapphire.ST_SYM_LEN]
			t1 = mem64[state + sapphire.ST_SYM_CAP]
			if t1 == 0 then
				movi @t1, SYM_MAX
			end
			if t0 >=s t1 then
				mem64[stack + frame.sk] = kind
				mem64[stack + frame.sn] = name
				mem64[stack + frame.sm] = mod
				mem64[stack + frame.sp] = parent
				mem64[stack + frame.sf] = file
				mem64[stack + frame.sl] = line
				invoke grow_sym_table
				kind = mem64[stack + frame.sk]
				name = mem64[stack + frame.sn]
				mod = mem64[stack + frame.sm]
				parent = mem64[stack + frame.sp]
				file = mem64[stack + frame.sf]
				line = mem64[stack + frame.sl]
				t0 = mem64[state + sapphire.ST_SYM_LEN]
			end
			s_sid = t0
			t1 = s_sid
			t1 += 1
			mem64[state + sapphire.ST_SYM_LEN] = t1
			t0 = sapphire.SM_SIZE
			t0 *= s_sid
			t1 = mem64[state + sapphire.ST_SYMS]
			t0 += t1
			mem64[t0 + sapphire.SM_KIND] = kind
			mem64[t0 + sapphire.SM_NAME] = name
			mem64[t0 + sapphire.SM_MOD] = mod
			mem64[t0 + sapphire.SM_PARENT] = parent
			mem64[t0 + sapphire.SM_FILE] = file
			mem64[t0 + sapphire.SM_LINE] = line
			t1 = 0
			mem64[t0 + sapphire.SM_STDCALL] = t1
			t1 = mem64[state + sapphire.ST_ACT_REG]
			mem64[t0 + sapphire.SM_REG_IDX] = t1
			t1 = mem64[state + sapphire.ST_PARSE_ORD]
			mem64[t0 + sapphire.SM_ORDER] = t1
			t1 += 1
			mem64[state + sapphire.ST_PARSE_ORD] = t1
			if kind ~= sapphire.SYM_PRIVATE_LABEL then
				if name ~= 0 then
					// Determine active mask (dynamic L1/L2 HT when ST_OUT_BUF != 0 && mask != 0, else SYM_HT_MASK)
					let s_mask @ abi.s1, s_is_loc @ abi.s2
					movi @s_mask, SYM_HT_MASK
					s_is_loc = 0
					if kind == sapphire.SYM_LOCAL_LABEL then
						s_is_loc = 1
					end
					t0 = mem64[state + sapphire.ST_OUT_BUF]
					if t0 ~= 0 then
						if s_is_loc ~= 0 then
							t1 = mem64[state + sapphire.ST_LOC_HT_MASK]
						else
							t1 = mem64[state + sapphire.ST_SYM_HT_MASK]
						end
						if t1 ~= 0 then
							s_mask = t1
							if s_is_loc ~= 0 then
								t0 = mem64[state + sapphire.ST_LOC_HT_CNT]
								t0 += 1
								mem64[state + sapphire.ST_LOC_HT_CNT] = t0
							else
								t0 = mem64[state + sapphire.ST_SYM_HT_CNT]
								t0 += 1
								mem64[state + sapphire.ST_SYM_HT_CNT] = t0
							end
							t0 <<= 1
							if t0 >=u s_mask then
								// Grow HT geometrically x2 and rehash all existing entries in ST_SYMS[0..s_sid]
								t0 = s_mask
								t0 += 1
								t0 <<= 1
								s_mask = t0
								s_mask -= 1
								kind = t0
								kind <<= 2
								invoke sys.alloc
								if s_is_loc ~= 0 then
									mem64[state + sapphire.ST_LOC_HT] = res
									mem64[state + sapphire.ST_LOC_HT_MASK] = s_mask
								else
									mem64[state + sapphire.ST_SYM_HT] = res
									mem64[state + sapphire.ST_SYM_HT_MASK] = s_mask
								end
								// Rehash ST_SYMS[0..s_sid] inclusive (s_sid itself is already stored!)
								file = res
								kind = 0
								while kind <=u s_sid do
									t0 = kind
									t0 <<= 7
									t1 = mem64[state + sapphire.ST_SYMS]
									t0 += t1
									t1 = mem64[t0 + sapphire.SM_KIND]
									if t1 ~= sapphire.SYM_PRIVATE_LABEL then
										name = mem64[t0 + sapphire.SM_NAME]
										if name ~= 0 then
											mod = 0
											if t1 == sapphire.SYM_LOCAL_LABEL then
												mod = 1
											end
											if mod == s_is_loc then
												if s_is_loc ~= 0 then
													line = mem64[t0 + sapphire.SM_PARENT]
												else
													line = mem64[t0 + sapphire.SM_MOD]
												end
												mem64[stack + frame.sk] = kind
												mem64[stack + frame.sf] = file
												kind = line
												invoke sym_hash
												t0 = res
												kind = mem64[stack + frame.sk]
												file = mem64[stack + frame.sf]
												t0:32 &= s_mask:32
												.as_rhp:
												parent:32 = mem32[file + t0 * 4]
												if parent ~= 0 then
													t0:32 += 1
													t0:32 &= s_mask:32
													goto .as_rhp
												end
												parent = kind
												parent += 1
												mem32[file + t0 * 4] = parent:32
											end
										end
									end
									kind += 1
								end
								goto .as_done
							end
						end
					end
					if s_is_loc ~= 0 then
						file = mem64[state + sapphire.ST_LOC_HT]
						line = parent
					else
						file = mem64[state + sapphire.ST_SYM_HT]
						line = mod
					end
					mem64[stack + frame.sf] = file
					kind = line
					invoke sym_hash
					file = mem64[stack + frame.sf]
					t0 = res
					t0:32 &= s_mask:32
					.as_probe:
					parent:32 = mem32[file + t0 * 4]
					if parent ~= 0 then
						t0:32 += 1
						t0:32 &= s_mask:32
						goto .as_probe
					end
					parent = s_sid
					parent += 1
					mem32[file + t0 * 4] = parent:32
					.as_done:
				end
			end
			res = s_sid
		end
		ret
	end

// add_stmt_region(kind, file, line, mod, scope, bits) -> (Stmt*, stmt_idx)
add_stmt_region:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_kind @ abi.s0, s_file @ abi.s1, s_line @ abi.s2, s_mod @ abi.s3, s_reg @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sc_sp: u64, bits_sp: u64), align 16
			s_kind = a0
			s_file = a1
			s_line = a2
			s_mod = a3
			mem64[stack + frame.sc_sp] = a4
			mem64[stack + frame.bits_sp] = a5
			a0 = mem64[state + sapphire.ST_ACT_REG]
			invoke reg_ptr
			s_reg = r0
			t0 = mem64[s_reg + sapphire.RG_STMT_LEN]
			t1 = mem64[s_reg + sapphire.RG_STMT_CAP]
			if t0 >=s t1 then
				a0 = mem64[s_reg + sapphire.RG_STMTS]
				a1 = t1
				a2 = sapphire.SN_SIZE
				a3 = t0
				a3 += 1
				if t1 == 0 then
					a3 = 64
				end
				invoke storage.grow_array
				mem64[s_reg + sapphire.RG_STMTS] = r0
				mem64[s_reg + sapphire.RG_STMT_CAP] = r1
			end
			t0 = mem64[s_reg + sapphire.RG_STMT_LEN]
			t1 = t0
			t1 += 1
			mem64[s_reg + sapphire.RG_STMT_LEN] = t1
			a0 = sapphire.SN_SIZE
			a0 *= t0
			t1 = mem64[s_reg + sapphire.RG_STMTS]
			a0 += t1
			mem32[a0 + sapphire.SN_KIND] = s_kind:32
			mem64[a0 + sapphire.SN_FILE] = s_file
			mem64[a0 + sapphire.SN_LINE] = s_line
			mem64[a0 + sapphire.SN_MOD] = s_mod
			t1 = mem64[stack + frame.sc_sp]
			mem64[a0 + sapphire.SN_SCOPE] = t1
			t1 = mem64[stack + frame.bits_sp]
			mem16[a0 + sapphire.SN_BITS] = t1:32
			t1 = mem64[state + sapphire.ST_ACT_REG]
			mem64[a0 + sapphire.SN_SRC_REG] = t1
			t1 = mem64[state + sapphire.ST_ACT_FRAME]
			mem32[a0 + sapphire.SN_FRAME_ID] = t1:32
			t1 = 0
			mem16[a0 + sapphire.SN_SUGAR] = t1:32
			mem64[a0 + sapphire.SN_FLAGS] = t1
			t1 = mem64[state + sapphire.ST_CUR_EXP]
			mem32[a0 + sapphire.SN_EXP_ID] = t1:32
			r0 := a0
			r1 = t0
		end
		ret
	end

// add_stmt_flat_grow(kind, file, line, mod, scope, bits) -> (Stmt*, stmt_idx)
// Dynamically grows ST_STMTS (doubling ST_STMT_CAP) and appends the new statement.
add_stmt_flat_grow:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_kind @ abi.s0, s_file @ abi.s1, s_line @ abi.s2, s_mod @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(sc_sp: u64, bits_sp: u64), align 16
			s_kind = a0
			s_file = a1
			s_line = a2
			s_mod = a3
			mem64[stack + frame.sc_sp] = a4
			mem64[stack + frame.bits_sp] = a5
			a0 = mem64[state + sapphire.ST_STMTS]
			a1 = mem64[state + sapphire.ST_STMT_CAP]
			a2 = sapphire.SN_SIZE
			a3 = a1
			a3 += 1
			invoke storage.grow_array
			mem64[state + sapphire.ST_STMTS] = r0
			mem64[state + sapphire.ST_STMT_CAP] = r1
			t0 = mem64[state + sapphire.ST_STMT_LEN]
			t1 = t0
			t1 += 1
			mem64[state + sapphire.ST_STMT_LEN] = t1
			a0 = sapphire.SN_SIZE
			a0 *= t0
			t1 = mem64[state + sapphire.ST_STMTS]
			a0 += t1
			mem32[a0 + sapphire.SN_KIND] = s_kind:32
			mem64[a0 + sapphire.SN_FILE] = s_file
			mem64[a0 + sapphire.SN_LINE] = s_line
			mem64[a0 + sapphire.SN_MOD] = s_mod
			t1 = mem64[stack + frame.sc_sp]
			mem64[a0 + sapphire.SN_SCOPE] = t1
			t1 = mem64[stack + frame.bits_sp]
			mem16[a0 + sapphire.SN_BITS] = t1:32
			t1 = mem64[state + sapphire.ST_ACT_REG]
			mem64[a0 + sapphire.SN_SRC_REG] = t1
			t1 = mem64[state + sapphire.ST_ACT_FRAME]
			mem32[a0 + sapphire.SN_FRAME_ID] = t1:32
			t1 = 0
			mem16[a0 + sapphire.SN_SUGAR] = t1:32
			mem64[a0 + sapphire.SN_FLAGS] = t1
			t1 = mem64[state + sapphire.ST_CUR_EXP]
			mem32[a0 + sapphire.SN_EXP_ID] = t1:32
			r0 := a0
			r1 = t0
		end
		ret
	end

// add_stmt(kind, file, line, mod, scope, bits) -> (Stmt*, stmt_idx)
add_stmt:
	do
		let kind @ abi.arg0, file @ abi.arg1, line @ abi.arg2
		let mod @ abi.arg3, scope @ abi.arg4, nbits @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_idx @ abi.s0
		t0 = mem64[state + sapphire.ST_ACT_REG]
		if t0 >=s 0 then
			tail_invoke add_stmt_region
		end
		t0 = mem64[state + sapphire.ST_STMT_LEN]
		t1 = mem64[state + sapphire.ST_STMT_CAP]
		if t1 == 0 then
			movi @t1, STMT_MAX
		end
		if t0 >=s t1 then
			tail_invoke add_stmt_flat_grow
		end
		frame save abi.s0
			s_idx = t0
			t1 = s_idx
			t1 += 1
			mem64[state + sapphire.ST_STMT_LEN] = t1
			t0 = sapphire.SN_SIZE
			t0 *= s_idx
			t1 = mem64[state + sapphire.ST_STMTS]
			t0 += t1
			mem32[t0 + sapphire.SN_KIND] = kind:32
			mem64[t0 + sapphire.SN_FILE] = file
			mem64[t0 + sapphire.SN_LINE] = line
			mem64[t0 + sapphire.SN_MOD] = mod
			mem64[t0 + sapphire.SN_SCOPE] = scope
			mem16[t0 + sapphire.SN_BITS] = nbits:32
			t1 = mem64[state + sapphire.ST_ACT_REG]
			mem64[t0 + sapphire.SN_SRC_REG] = t1
			t1 = mem64[state + sapphire.ST_ACT_FRAME]
			mem32[t0 + sapphire.SN_FRAME_ID] = t1:32
			t1 = 0
			mem16[t0 + sapphire.SN_SUGAR] = t1:32
			mem64[t0 + sapphire.SN_FLAGS] = t1
			t1 = mem64[state + sapphire.ST_CUR_EXP]
			mem32[t0 + sapphire.SN_EXP_ID] = t1:32
			r0 = t0
			r1 = s_idx
		end
		ret
	end

// ============================================================================
// Scoped Extension Core Hooks
// ============================================================================

// create_priv_label(mod, file, line) -> sym_idx
create_priv_label:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		a5 = a2
		a4 = a1
		a2 = a0
		a0 = sapphire.SYM_PRIVATE_LABEL
		addr.near @a1, _priv_empty
		a3 = -1
		tail_invoke add_sym
	end
_priv_empty: byte 0
align 4

// place_priv_label(sym_idx, mod, scope, bits, file, line)
place_priv_label:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1, s_sid @ abi.s0
		frame save abi.lr, abi.s0, align 16
			s_sid = a0
			invoke mark_org_blocked
			t0 = a1
			t1 = a2
			a1 = a4
			a2 = a5
			a5 = a3
			a3 = t0
			a4 = t1
			a0 = sapphire.STMT_LABEL
			invoke add_stmt
			mem64[r0 + sapphire.SN_ARG1] = s_sid
			t0 = 1
			mem16[r0 + sapphire.SN_SUGAR] = t0:32
		end
		ret
	end

// emit_insn_stmt(insn_ptr, mod, scope, bits, file, line)
emit_insn_stmt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1, s_ins @ abi.s0
		frame save abi.lr, abi.s0, align 16
			s_ins = a0
			invoke mark_org_blocked
			t0 = a1
			t1 = a2
			a1 = a4
			a2 = a5
			a5 = a3
			a3 = t0
			a4 = t1
			a0 = sapphire.STMT_INSN
			invoke add_stmt
			mem64[r0 + sapphire.SN_ARG1] = s_ins
			t0 = 1
			mem16[r0 + sapphire.SN_SUGAR] = t0:32
		end
		ret
	end

// define_user_label(args: DefineUserLabelArgs*)
define_user_label:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0
		let s_args @ abi.s0, s_name @ abi.s1, s_mod @ abi.s2, s_scp @ abi.s3, s_sid @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_args = a0
			s_name = mem64[s_args + DULA_NAME]
			s_mod = mem64[s_args + DULA_MOD]
			s_scp = mem64[s_args + DULA_SCOPE_PTR]
			t0 = mem64[s_args + DULA_IS_LOCAL]
			if t0 == 0 then
				a0 = s_name
				invoke is_reserved
				if r0 ~= 0 then
					addr.near @a2, _dl_m_res
					goto .dl_err
				end
				a0 = s_mod
				a1 = s_name
				invoke find_ordinary_sym
				if r0 >=s 0 then
					addr.near @a2, _dl_m_dup
					goto .dl_err
				end
				a0 = sapphire.SYM_LABEL
				a1 = s_name
				a2 = s_mod
				a3 = -1
				a4 = mem64[s_args + DULA_FILE]
				a5 = mem64[s_args + DULA_LINE]
				invoke add_sym
				mem64[s_scp] = r0
				s_sid = r0
				invoke mark_org_blocked
				a0 = sapphire.STMT_LABEL
				a1 = mem64[s_args + DULA_FILE]
				a2 = mem64[s_args + DULA_LINE]
				a3 = s_mod
				a4 = s_sid
				a5 = mem64[s_args + DULA_BITS]
				invoke add_stmt
				mem64[r0 + sapphire.SN_ARG1] = s_sid
				goto .dl_ret
			end
			t0 = mem64[s_scp]
			if t0 <s 0 then
				addr.near @a2, _dl_m_early
				goto .dl_err
			end
			a0 = t0
			a1 = s_name
			invoke find_local_sym
			if r0 >=s 0 then
				addr.near @a2, _dl_m_dup
				goto .dl_err
			end
			a0 = sapphire.SYM_LOCAL_LABEL
			a1 = s_name
			a2 = s_mod
			a3 = mem64[s_scp]
			a4 = mem64[s_args + DULA_FILE]
			a5 = mem64[s_args + DULA_LINE]
			invoke add_sym
			s_sid = r0
			invoke mark_org_blocked
			a0 = sapphire.STMT_LABEL
			a1 = mem64[s_args + DULA_FILE]
			a2 = mem64[s_args + DULA_LINE]
			a3 = s_mod
			a4 = mem64[s_scp]
			a5 = mem64[s_args + DULA_BITS]
			invoke add_stmt
			mem64[r0 + sapphire.SN_ARG1] = s_sid
			goto .dl_ret
			.dl_err:
			a0 = mem64[s_args + DULA_FILE]
			a1 = mem64[s_args + DULA_LINE]
			invoke sys.diag_err
			.dl_ret:
		end
		ret
	end
_dl_m_res:   byte "reserved register or directive name cannot be defined", 0
_dl_m_dup:   byte "duplicate label or constant definition", 0
_dl_m_early: byte "local label before first ordinary label", 0
align 4

// ============================================================================
// Constant Caches, Layout Evaluation & EOL Helpers
// ============================================================================

reset_const_caches:
	do
		let t0 @ abi.t0
		t0 = mem64[state + sapphire.ST_EVAL_GEN]
		t0 += 4
		mem64[state + sapphire.ST_EVAL_GEN] = t0
		ret
	end

// eval_layout_int(Expr*, mod_idx, scope_idx) -> (lo @ ret0, hi @ arg1, ok @ arg2)
eval_layout_int:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, s_ex @ abi.s0
		assert_distinct r0, a1
		assert_distinct r0, a2
		assert_distinct a1, a2
		frame save abi.lr, abi.s0, align 16
			s_ex = a0
			mem64[state + sapphire.ST_CUR_MOD] = a1
			mem64[state + sapphire.ST_CUR_SCOPE] = a2
			t0 = 1
			mem64[state + sapphire.ST_LAYOUT_ONLY] = t0
			t0 = 0
			mem64[state + sapphire.ST_ALLOW_UNRES] = t0
			t0 = mem64[state + sapphire.ST_PARSE_ORD]
			mem64[state + sapphire.ST_MAX_ORD] = t0
			invoke reset_const_caches
			a0 = s_ex
			invoke expr.eval
			t0 = 0
			mem64[state + sapphire.ST_LAYOUT_ONLY] = t0
			if a3 == 0 then
				goto .eli_fail
			end
			t0 = a2
			t0 &= sapphire.EVF_ADDR | sapphire.EVF_LABEL_DEP
			if t0 ~= 0 then
				a0 = mem64[s_ex + sapphire.EX_FILE]
				a1 = mem64[s_ex + sapphire.EX_LINE]
				addr.near @a2, _m_lay_int
				invoke sys.diag_err
				goto .eli_fail
			end
			a2 = 1
			goto .eli_ret
			.eli_fail:
			r0 = 0
			a1 = 0
			a2 = 0
			.eli_ret:
		end
		ret
	end
_m_lay_int: byte "layout directive requires a label-independent integer", 0
align 4

// skip_eol(toks, ntoks, pos_ptr)
skip_eol:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0
		let s_toks @ abi.s0, s_ntoks @ abi.s1, s_posp @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_toks = a0
			s_ntoks = a1
			s_posp = a2
			t0 = mem64[s_posp]
			while t0 <s s_ntoks do
				a0 = s_toks
				a1 = t0
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 == sapphire.TOK_EOF then
					goto .se_done
				end
				a0 = mem64[s_posp]
				a0 += 1
				mem64[s_posp] = a0
				if t0 == sapphire.TOK_NEWLINE then
					goto .se_done
				end
				t0 = a0
			end
			.se_done:
		end
		ret
	end

// expect_eol(toks, ntoks, pos_ptr, file)
expect_eol:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0
		let s_toks @ abi.s0, s_ntoks @ abi.s1, s_posp @ abi.s2, s_file @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			s_toks = a0
			s_ntoks = a1
			s_posp = a2
			s_file = a3
			t0 = mem64[s_posp]
			if t0 <s s_ntoks then
				a0 = s_toks
				a1 = t0
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 == sapphire.TOK_EOF then
					goto .ee_done
				end
				if t0 == sapphire.TOK_NEWLINE then
					t0 = mem64[s_posp]
					t0 += 1
					mem64[s_posp] = t0
					goto .ee_done
				end
				a1 = mem64[r0 + sapphire.TK_LINE]
				a0 = s_file
				addr.near @a2, _m_eol
				invoke sys.diag_err
				a0 = s_toks
				a1 = s_ntoks
				a2 = s_posp
				invoke skip_eol
			end
			.ee_done:
		end
		ret
	end
_m_eol: byte "unexpected trailing tokens at end of statement", 0
align 4

// ============================================================================
// File Include & Recursive Parser
// ============================================================================

// parse_include(path, inc_file, inc_line, inherited_bits, is_root) -> ok(1/0)
parse_include:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.t0, r0 @ abi.ret0, r1 @ abi.ret1
		frame save abi.lr, locals(pia: u8[PIA_SIZE], result: u64, module: u64), align 16
			mem64[stack + frame.pia + PIA_PATH] = a0
			mem64[stack + frame.pia + PIA_INC_FILE] = a1
			mem64[stack + frame.pia + PIA_INC_LINE] = a2
			mem64[stack + frame.pia + PIA_BITS] = a3
			mem64[stack + frame.pia + PIA_IS_ROOT] = a4
			t0 = 0
			mem64[stack + frame.pia + PIA_ALIAS] = t0
			mem64[stack + frame.pia + PIA_IS_ONCE] = t0
			mem64[stack + frame.pia + PIA_IS_IMP] = t0
			addr_stack @a0, frame.pia
			invoke parse_include_ex
			mem64[stack + frame.result] = r0
			mem64[stack + frame.module] = r1
			// All recursive workspaces have unwound, including on parse errors.
			invoke interop.reset_interface_cache
			t0 = mem64[state + sapphire.ST_LOWER_STATS_FLAGS]
			t0 &= 1
			if t0 ~= 0 then
				invoke print_lower_stats
			end
			r0 = mem64[stack + frame.result]
			r1 = mem64[stack + frame.module]
		end
		ret
	end

contract print_lower_stats
	inputs state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
print_lower_stats:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0
		let pos @ abi.s0
		frame save abi.lr, abi.s0, locals(text: u8[256]), align 16
			pos = 0
			addr_stack @a0, frame.text
			a1 = pos
			a2 = 255
			addr.near @a3, _lower_prefix
			invoke sys.buf_append_cstr
			pos = r0
			addr_stack @a0, frame.text
			a1 = pos
			a2 = 255
			t0 = mem64[state + sapphire.ST_HYDRO_LOWER_MODE]
			if t0 == sapphire.HYDRO_LOWER_DIRECT_STRICT then
				addr.near @a3, _lower_strict
			else
				addr.near @a3, _lower_direct
			end
			invoke sys.buf_append_cstr
			pos = r0
			addr_stack @a0, frame.text
			a1 = pos
			a2 = 255
			addr.near @a3, _lower_gen
			invoke sys.buf_append_cstr
			pos = r0
			addr_stack @a0, frame.text
			a1 = pos
			a2 = 255
			a3 = mem64[state + sapphire.ST_GEN_ASM_BYTES]
			invoke sys.buf_append_u64
			pos = r0
			addr_stack @a0, frame.text
			a1 = pos
			a2 = 255
			addr.near @a3, _lower_entries
			invoke sys.buf_append_cstr
			pos = r0
			addr_stack @a0, frame.text
			a1 = pos
			a2 = 255
			a3 = mem64[state + sapphire.ST_GEN_PARSE_ENTRIES]
			invoke sys.buf_append_u64
			pos = r0
			addr_stack @a0, frame.text
			a1 = pos
			a2 = 255
			addr.near @a3, _lower_hand
			invoke sys.buf_append_cstr
			pos = r0
			addr_stack @a0, frame.text
			a1 = pos
			a2 = 255
			a3 = mem64[state + sapphire.ST_HANDWRITTEN_PARSE_ENTRIES]
			invoke sys.buf_append_u64
			pos = r0
			addr_stack @a0, frame.text
			a1 = pos
			a2 = 255
			addr.near @a3, _lower_modules
			invoke sys.buf_append_cstr
			pos = r0
			addr_stack @a0, frame.text
			a1 = pos
			a2 = 255
			a3 = mem64[state + sapphire.ST_DIRECT_HYDRO_MODS]
			invoke sys.buf_append_u64
			pos = r0
			addr_stack @a0, frame.text
			t0 = 10
			mem8[a0 + pos] = t0
			pos += 1
			a1 = a0
			a0 = 2
			a2 = pos
			invoke sys.write_fd
		end
		ret
	end
_lower_prefix: byte "[lower-stats] mode=", 0
_lower_direct: byte "direct", 0
_lower_strict: byte "direct-strict", 0
_lower_gen: byte " gen_asm_bytes=", 0
_lower_entries: byte " gen_parse_entries=", 0
_lower_hand: byte " handwritten_parse_entries=", 0
_lower_modules: byte " direct_hydro_mods=", 0

align 4
// parse_include_ex(args: ParseIncludeArgs*) -> ok(1/0)
parse_include_ex:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_args @ abi.s0, s_norm @ abi.s1, s_bname @ abi.s2, s_mid @ abi.s3, s_tmp @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(caller_mid: u64, caller_alias: u64, src_ptr: u64, src_len: u64, src_cap: u64, err0: u64, sv_reg: u64, sv_exp: u64, toks: u64, ntoks: u64, tok_cap: u64, origin: u64), align 16
			s_args = a0
			t0 = mem64[state + sapphire.ST_CUR_MOD]
			mem64[stack + frame.caller_mid] = t0
			t0 = mem64[state + sapphire.ST_CUR_SRC_ORIGIN]
			mem64[stack + frame.origin] = t0

			a0 = mem64[s_args + PIA_PATH]
			invoke sys.canon_path
			s_norm = r0

			s_bname = mem64[s_args + PIA_ALIAS]
			t0 = mem64[state + sapphire.ST_INC_LOGICAL]
			t1 = 0
			mem64[state + sapphire.ST_INC_LOGICAL] = t1
			if s_bname == 0 then
				if t0 ~= 0 then
					a0 = t0
				else
					a0 = mem64[s_args + PIA_PATH]
				end
				t1:32 = mem8[a0]
				if t1:32 == '-' then
					t1:32 = mem8[a0 + 1]
					if t1:32 == 0 then
						addr.near @s_bname, _pi_m_stdin
					else
						invoke sys.path_module_name
						s_bname = r0
					end
				else
					invoke sys.path_module_name
					s_bname = r0
				end
			end

			mem64[stack + frame.caller_alias] = s_bname
			// Validate module alias / name; root files may derive a basename that
			// collides with a target register/directive (e.g. fs.asm on sysv_x64,
			// x11.asm on aapcs64), so fall back to a safe internal module name.
			a0 = s_bname
			invoke sys.is_valid_ident
			if r0 == 0 then
				goto .pi_mod_bad
			end
			a0 = s_bname
			invoke is_reserved
			if r0 ~= 0 then
				goto .pi_mod_bad
			end
			goto .pi_mod_ok
			.pi_mod_bad:
			t0 = mem64[s_args + PIA_IS_ROOT]
			if t0 == 0 then
				addr.near @a2, _pi_m_bad_mod
				goto .pi_diag_fail
			end
			addr.near @s_bname, _pi_m_root
			.pi_mod_ok:

			// Check caller-local alias collision
			t0 = mem64[s_args + PIA_IS_ROOT]
			if t0 == 0 then
				a0 = mem64[stack + frame.caller_mid]
				a1 = s_bname
				invoke find_mod_alias
				if r0 >=s 0 then
					a0 := r0
					invoke mod_ptr
					a1 = mem64[r0 + sapphire.MOD_NORM]
					a0 = s_norm
					invoke sys.streq
					if r0 == 0 then
						addr.near @a2, _pi_m_dup_mod
						goto .pi_diag_fail
					end
				end
			end

			// Check duplicates and cycles by canonical normalized path
			s_mid = 0
			.pi_mod_lp:
			t0 = mem64[state + sapphire.ST_MOD_LEN]
			if s_mid <s t0 then
				a0 = s_mid
				invoke mod_ptr
				s_tmp = r0
				a1 = mem64[s_tmp + sapphire.MOD_NORM]
				a0 = s_norm
				invoke sys.streq
				if r0 ~= 0 then
					t0 = mem64[s_tmp + sapphire.MOD_IN_STACK]
					if t0 ~= 0 then
						addr.near @a2, _pi_m_inc_cyc
						goto .pi_diag_fail
					end
					t0 = mem64[s_args + PIA_IS_ONCE]
					t1 = mem64[s_args + PIA_IS_IMP]
					t0 |= t1
					if t0 == 0 then
						addr.near @a2, _pi_m_dup_inc
						goto .pi_diag_fail
					end
					if t1 == 0 then
						t0 = mem64[s_tmp + sapphire.MOD_FLAGS]
						t0 |= sapphire.MODF_UNIT
						mem64[s_tmp + sapphire.MOD_FLAGS] = t0
						a0 = s_mid
						invoke index_unit_mod_name
					end
					t0 = mem64[s_args + PIA_IS_ROOT]
					if t0 == 0 then
						a0 = mem64[stack + frame.caller_mid]
						a1 = s_bname
						a2 = s_mid
						invoke bind_mod_alias
						if r0 == 0 then
							addr.near @a2, _pi_m_dup_mod
							goto .pi_diag_fail
						end
					end
					r0 = 1
					r1 = s_mid
					goto .pi_ret
				end
				s_mid += 1
				goto .pi_mod_lp
			end

			// Lower canonical Hydro directly; only assembly enters the source parser.
			a0 = s_norm
			invoke hydro_paths.ends_with_hydro
			if r0 ~= 0 then
				t0 = mem64[state + sapphire.ST_DEP_PATH]
				if t0 ~= 0 then
					a0 = s_norm
					invoke sys.dep_record
				end
				t0 = sapphire.SRC_ORIGIN_DIRECT_TYPED
				mem64[state + sapphire.ST_CUR_SRC_ORIGIN] = t0
				t0 = mem64[s_args + PIA_IS_ROOT]
				if t0 ~= 0 then
					a0 = s_norm
					invoke direct_lower.lower_hydro_root
				else
					a0 = s_norm
					a1 = mem64[s_args + PIA_INC_FILE]
					a2 = mem64[s_args + PIA_INC_LINE]
					invoke hydro_paths.check_hydro_vs_asm_conflict
					if r0 == 0 then
						t0 = mem64[stack + frame.origin]
						mem64[state + sapphire.ST_CUR_SRC_ORIGIN] = t0
						r0 = 0
						r1 = -1
						goto .pi_ret
					end
					a0 = s_norm
					a1 = mem64[s_args + PIA_INC_FILE]
					a2 = mem64[s_args + PIA_INC_LINE]
					addr_stack @a3, frame.caller_mid
					a4 = 0
					invoke direct_lower.lower_hydro_module
				end
				t0 = mem64[stack + frame.origin]
				mem64[state + sapphire.ST_CUR_SRC_ORIGIN] = t0
				goto .pi_ret
			else
				// Temporary mmap when MOD_SRC is unused -> saves ~5+ MiB permanent arena RSS
				t0 = mem64[state + sapphire.ST_OUT_BUF]
				a1 = 0
				if t0 ~= 0 then
					t0 = mem64[state + sapphire.ST_DEFOGGER_PATH]
					t1 = mem64[state + sapphire.ST_LIST_PATH]
					t0 |= t1
					t1 = mem64[state + sapphire.ST_COLLECT_ADV]
					t0 |= t1
					t1 = mem64[state + sapphire.ST_EMBED_SRC]
					t0 |= t1
					t1 = mem64[state + sapphire.ST_OUT_FMT]
					if t1 == sapphire.FMT_EXE then
						t0 |= 1
					end
					if t0 == 0 then
						a1 = 1
					end
				end
				a0 = mem64[s_args + PIA_PATH]
				invoke sys.read_file_ex
				if r0 == 0 then
					a0 = mem64[s_args + PIA_PATH]
					a1 = mem64[s_args + PIA_INC_FILE]
					invoke _diag_missing_asm_hydro
					a2 := r0
					goto .pi_diag_fail
				end
				t0 = sapphire.SRC_ORIGIN_HANDWRITTEN
				mem64[state + sapphire.ST_CUR_SRC_ORIGIN] = t0
				mem64[stack + frame.src_ptr] = r0
				mem64[stack + frame.src_len] = r1
				mem64[stack + frame.src_cap] = a3
				t0 = mem64[s_args + PIA_IS_ROOT]
				if t0 == 0 then
					a0 = s_norm
					a1 = mem64[stack + frame.src_ptr]
					a2 = mem64[stack + frame.src_len]
					a3 = mem64[s_args + PIA_INC_FILE]
					a4 = mem64[s_args + PIA_INC_LINE]
					invoke hydro_paths.check_hydro_companion_conflict
					if r0 == 0 then
						a1 = mem64[stack + frame.src_cap]
						if a1 ~= 0 then
							a0 = mem64[stack + frame.src_ptr]
							movi @a2, sapphire.ST_LEX_SCRATCH
							invoke storage.recycle_scratch
						end
						r0 = 0
						r1 = -1
						goto .pi_ret
					end
				end
			end

			// Recursive parses retain module IDs. Grow before taking the new
			// record's address and copy the existing records into the arena.
			t0 = mem64[state + sapphire.ST_MOD_LEN]
			t1 = mem64[state + sapphire.ST_MOD_CAP]
			if t0 >=u t1 then
				t1 <<= 1
				mem64[state + sapphire.ST_MOD_CAP] = t1
				a0 = sapphire.MOD_SIZE
				a0 *= t1
				invoke sys.alloc
				a1 = mem64[state + sapphire.ST_MODS]
				a2 = mem64[state + sapphire.ST_MOD_LEN]
				t0 = sapphire.MOD_SIZE
				a2 *= t0
				a3 = r0
				while a2 ~= 0 do
					t0 = mem64[a1]
					mem64[a3] = t0
					a1 += 8
					a3 += 8
					a2 -= 8
				end
				mem64[state + sapphire.ST_MODS] = r0
			end
			a0 = s_bname
			a1 = mem64[s_args + PIA_PATH]
			invoke alloc_unique_mod_name
			s_tmp = r0
			s_mid = mem64[state + sapphire.ST_MOD_LEN]
			t0 = s_mid
			t0 += 1
			mem64[state + sapphire.ST_MOD_LEN] = t0
			a0 = s_mid
			invoke mod_ptr
			t0 = mem64[s_args + PIA_PATH]
			mem64[r0 + sapphire.MOD_PATH] = t0
			mem64[r0 + sapphire.MOD_NORM] = s_norm
			mem64[r0 + sapphire.MOD_NAME] = s_tmp
			t0 = mem64[stack + frame.src_cap]
			if t0 ~= 0 then
				t0 = 0
			else
				t0 = mem64[stack + frame.src_ptr]
			end
			mem64[r0 + sapphire.MOD_SRC] = t0
			t0 = 1
			mem64[r0 + sapphire.MOD_IN_STACK] = t0
			t0 = 0
			mem64[r0 + sapphire.MOD_ALIASES] = t0
			t1 = mem64[s_args + PIA_IS_ROOT]
			if t1 ~= 0 then
				t0 = sapphire.MODF_UNIT
			else
				t1 = mem64[s_args + PIA_IS_IMP]
				if t1 == 0 then
					t0 = sapphire.MODF_UNIT
				end
			end
			mem64[r0 + sapphire.MOD_FLAGS] = t0
			if t0 ~= 0 then
				a0 = s_mid
				invoke index_unit_mod_name
			end

			// Bind alias in caller's lexical scope
			t0 = mem64[s_args + PIA_IS_ROOT]
			if t0 == 0 then
				a0 = mem64[stack + frame.caller_mid]
				a1 = s_bname
				a2 = s_mid
				invoke bind_mod_alias
			end

			// Lex source into temporary mmap buffer (freed/cached immediately after parse_file_tokens)
			t0 = mem64[state + sapphire.ST_ERR_COUNT]
			mem64[stack + frame.err0] = t0
			a0 = mem64[s_args + PIA_PATH]
			a1 = mem64[stack + frame.src_ptr]
			a2 = mem64[stack + frame.src_len]
			t0 = mem64[state + sapphire.ST_OUT_BUF]
			if t0 ~= 0 then
				invoke lexer.lex_source_mmap
				mem64[stack + frame.toks] = r0
				mem64[stack + frame.ntoks] = r1
				mem64[stack + frame.tok_cap] = a3
			else
				invoke lexer.lex_source
				mem64[stack + frame.toks] = r0
				mem64[stack + frame.ntoks] = r1
				t0 = 0
				mem64[stack + frame.tok_cap] = t0
			end
			a1 = mem64[stack + frame.src_cap]
			if a1 ~= 0 then
				a0 = mem64[stack + frame.src_ptr]
				t0 = 0
				mem64[stack + frame.src_cap] = t0
				movi @a2, sapphire.ST_LEX_SCRATCH
				invoke storage.recycle_scratch
			end
			t0 = mem64[state + sapphire.ST_ERR_COUNT]
			t1 = mem64[stack + frame.err0]
			if t0 ~= t1 then
				a1 = mem64[stack + frame.tok_cap]
				if a1 ~= 0 then
					a0 = mem64[stack + frame.toks]
					invoke sys.munmap_anon
				end
				a0 = s_mid
				invoke mod_ptr
				t0 = 0
				mem64[r0 + sapphire.MOD_IN_STACK] = t0
				r0 = 0
				r1 = -1
				goto .pi_ret
			end

			// Parse tokens
			t0 = mem64[state + sapphire.ST_ACT_REG]
			mem64[stack + frame.sv_reg] = t0
			t1 = mem64[s_args + PIA_IS_IMP]
			if t1 ~= 0 then
				t0 = -1
				mem64[state + sapphire.ST_ACT_REG] = t0
			end
			t0 = mem64[s_args + PIA_IS_ROOT]
			if t0 == 0 then
				a0 = debug_info.EXP_INCLUDE
				a1 = mem64[s_args + PIA_INC_FILE]
				a2 = mem64[s_args + PIA_INC_LINE]
				a3 = mem64[s_args + PIA_PATH]
				a4 = s_mid
				invoke debug_info.push_exp
				mem64[stack + frame.sv_exp] = r0
			else
				t0 = mem64[state + sapphire.ST_CUR_EXP]
				mem64[stack + frame.sv_exp] = t0
			end
			mem64[state + sapphire.ST_CUR_MOD] = s_mid
			a0 = s_mid
			a1 = mem64[s_args + PIA_BITS]
			a2 = mem64[stack + frame.toks]
			a3 = mem64[stack + frame.ntoks]
			a4 = mem64[s_args + PIA_IS_ROOT]
			a5 = mem64[s_args + PIA_IS_IMP]
			invoke parse_file_tokens
			a1 = mem64[stack + frame.tok_cap]
			if a1 ~= 0 then
				a0 = mem64[stack + frame.toks]
				movi @a2, sapphire.ST_LEX_SCRATCH1
				invoke storage.recycle_scratch
			end
			a0 = mem64[stack + frame.sv_exp]
			invoke debug_info.pop_exp
			t0 = mem64[stack + frame.sv_reg]
			mem64[state + sapphire.ST_ACT_REG] = t0
			t0 = mem64[stack + frame.caller_mid]
			mem64[state + sapphire.ST_CUR_MOD] = t0

			a0 = s_mid
			invoke mod_ptr
			t0 = 0
			mem64[r0 + sapphire.MOD_IN_STACK] = t0

			t0 = mem64[state + sapphire.ST_ERR_COUNT]
			t1 = mem64[stack + frame.err0]
			if t0 == t1 then
				r0 = 1
				r1 = s_mid
			else
				r0 = 0
				r1 = -1
			end
			goto .pi_ret

			.pi_diag_fail:
			a0 = mem64[s_args + PIA_INC_FILE]
			a1 = mem64[s_args + PIA_INC_LINE]
			invoke sys.diag_err
			r0 = 0
			r1 = -1
			.pi_ret:
			t0 = mem64[stack + frame.origin]
			mem64[state + sapphire.ST_CUR_SRC_ORIGIN] = t0
		end
		ret
	end

_pi_m_dup_inc: byte "duplicate placement of included file", 0
_pi_m_inc_cyc: byte "include cycle detected", 0
_pi_m_dup_mod: byte "duplicate module alias in current file", 0
_pi_m_bad_mod: byte "invalid or reserved module name", 0
_pi_m_read:    byte "cannot read source file", 0
_pi_m_read_1:  byte "cannot read '", 0
_pi_m_read_2:  byte "'; canonical Hydro source '", 0
_pi_m_read_3:  byte "' exists", 0
_pi_s_asm:     byte ".asm", 0
_pi_s_hydro:   byte ".hydro", 0
_pi_m_stdin:   byte "stdin", 0
_pi_m_root:    byte "root", 0
align 4

// _diag_missing_asm_hydro(a0=missing_path_cstr, a1=inc_file_cstr) -> r0=diag_msg_cstr
// Diagnostic-only probe: if missing_path ends in ".asm" and the ".hydro" sibling exists,
// returns a located error message pointing to the canonical Hydro source (never redirects).
contract _diag_missing_asm_hydro
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
_diag_missing_asm_hydro:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let path @ abi.s0, inc @ abi.s1, plen @ abi.s2, hpath @ abi.s3, dst @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			path = a0
			inc = a1
			a0 = path
			invoke sys.strlen
			plen = r0
			if plen <u 4 then
				goto .fallback
			end
			a0 = path
			a0 += plen
			a0 -= 4
			addr.near @a1, _pi_s_asm
			invoke sys.streq
			if r0 == 0 then
				goto .fallback
			end
			// Build <stem>.hydro
			a0 = plen
			a0 += 3
			invoke sys.alloc
			hpath = r0
			t0 = 0
			t1 = plen
			t1 -= 4
			while t0 <u t1 do
				a0 = mem8[path + t0]
				mem8[hpath + t0] = a0
				t0 += 1
			end
			addr.near @a1, _pi_s_hydro
			a0 = 0
			while a0 <=u 6 do
				t0 = mem8[a1 + a0]
				mem8[hpath + t1] = t0
				t1 += 1
				a0 += 1
			end
			a0 = hpath
			invoke sys.file_exists
			if r0 == 0 then
				if inc ~= 0 then
					a0 = inc
					a1 = hpath
					invoke core_decl.resolve_inc_path
					hpath = r0
					a0 = hpath
					invoke sys.file_exists
					if r0 == 0 then
						goto .fallback
					end
				else
					goto .fallback
				end
			end
			a0 = hpath
			invoke sys.strlen
			t0 = r0
			t0 += plen
			t0 += 64
			a0 = t0
			invoke sys.alloc
			dst = r0
			t1 = dst
			// Append "cannot read '"
			addr.near @a0, _pi_m_read_1
			a1 = mem8[a0]
			while a1 ~= 0 do
				mem8[t1] = a1
				t1 += 1
				a0 += 1
				a1 = mem8[a0]
			end
			// Append path
			a0 = path
			a1 = mem8[a0]
			while a1 ~= 0 do
				mem8[t1] = a1
				t1 += 1
				a0 += 1
				a1 = mem8[a0]
			end
			// Append "'; canonical Hydro source '"
			addr.near @a0, _pi_m_read_2
			a1 = mem8[a0]
			while a1 ~= 0 do
				mem8[t1] = a1
				t1 += 1
				a0 += 1
				a1 = mem8[a0]
			end
			// Append hpath
			a0 = hpath
			a1 = mem8[a0]
			while a1 ~= 0 do
				mem8[t1] = a1
				t1 += 1
				a0 += 1
				a1 = mem8[a0]
			end
			// Append "' exists" + NUL
			addr.near @a0, _pi_m_read_3
			a1 = mem8[a0]
			while a1 ~= 0 do
				mem8[t1] = a1
				t1 += 1
				a0 += 1
				a1 = mem8[a0]
			end
			a1 = 0
			mem8[t1] = a1
			r0 = dst
			goto .done
			.fallback:
			addr.near @r0, _pi_m_read
			.done:
		end
		ret
	end

// ============================================================================
// parse_file_tokens Helpers (PftCtx* in abi.arg0)
// ============================================================================

// handle_inactive(ctx)
handle_inactive:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_ctx @ abi.s0, s_tok @ abi.s1, s_txt @ abi.s2, s_eol @ abi.s3, s_top @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_ctx = a0
			.phi_lbl_lp:
			s_tok = mem64[s_ctx + PC_KW_TOK]
			t0 = mem64[s_tok + sapphire.TK_KIND]
			if t0 == sapphire.TOK_IDENT then
				goto .phi_lbl_chk
			end
			if t0 ~= sapphire.TOK_DOT_IDENT then
				goto .phi_skip
			end
			.phi_lbl_chk:
			a1 = mem64[s_ctx + PC_POS]
			a1 += 1
			t1 = mem64[s_ctx + PC_NTOKS]
			if a1 <s t1 then
				a0 = mem64[s_ctx + PC_TOKS]
				invoke lexer.tok_ptr
				t1 = mem64[r0 + sapphire.TK_KIND]
				if t1 == sapphire.TOK_COLON then
					a1 = mem64[s_ctx + PC_POS]
					a1 += 2
					mem64[s_ctx + PC_POS] = a1
					t1 = mem64[s_ctx + PC_NTOKS]
					if a1 >=s t1 then
						goto .phi_skip
					end
					a0 = mem64[s_ctx + PC_TOKS]
					invoke lexer.tok_ptr
					mem64[s_ctx + PC_KW_TOK] = r0
					goto .phi_lbl_lp
				end
			end
			t0 = mem64[s_tok + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .phi_skip
			end
			s_txt = mem64[s_tok + sapphire.TK_TEXT]
			// Compute sw_next_eol in s_eol
			s_eol = 1
			a1 = mem64[s_ctx + PC_POS]
			a1 += 1
			t0 = mem64[s_ctx + PC_NTOKS]
			if a1 <s t0 then
				a0 = mem64[s_ctx + PC_TOKS]
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 == sapphire.TOK_NEWLINE then
					goto .phi_got_eol
				end
				if t0 == sapphire.TOK_EOF then
					goto .phi_got_eol
				end
				if t0 == sapphire.TOK_EQ then
					goto .phi_skip
				end
				if t0 == sapphire.TOK_IDENT then
					a0 = mem64[r0 + sapphire.TK_TEXT]
					addr.near @a1, _kw_native
					invoke sys.streq
					if r0 ~= 0 then
						a1 = mem64[s_ctx + PC_POS]
						a1 += 2
						t0 = mem64[s_ctx + PC_NTOKS]
						if a1 >=s t0 then
							goto .phi_got_eol
						end
						a0 = mem64[s_ctx + PC_TOKS]
						invoke lexer.tok_ptr
						t0 = mem64[r0 + sapphire.TK_KIND]
						if t0 == sapphire.TOK_NEWLINE then
							goto .phi_got_eol
						end
						if t0 == sapphire.TOK_EOF then
							goto .phi_got_eol
						end
					end
				end
				s_eol = 0
			end
			.phi_got_eol:
			t0 = mem64[s_ctx + PC_SKIP_D]
			if t0 ~= 0 then
				a0 = s_txt
				addr.near @a1, _kw_if_arch
				invoke sys.strcaseeq
				if r0 ~= 0 then
					goto .phi_inc_d
				end
				a0 = s_txt
				addr.near @a1, _kw_if_abi
				invoke sys.strcaseeq
				if r0 ~= 0 then
					goto .phi_inc_d
				end
				a0 = s_txt
				addr.near @a1, _kw_if_gpu
				invoke sys.strcaseeq
				if r0 ~= 0 then
					goto .phi_inc_d
				end
				a0 = s_txt
				addr.near @a1, _kw_if_const
				invoke sys.strcaseeq
				if r0 ~= 0 then
					goto .phi_inc_d
				end
				a0 = s_txt
				a1 = s_eol
				invoke core_decl.is_end_closed_opener
				if r0 ~= 0 then
					goto .phi_inc_d
				end
				if s_eol ~= 0 then
					a0 = s_txt
					addr.near @a1, _kw_end
					invoke sys.streq
					if r0 ~= 0 then
						t0 = mem64[s_ctx + PC_SKIP_D]
						t0 -= 1
						mem64[s_ctx + PC_SKIP_D] = t0
					end
				end
				goto .phi_skip
				.phi_inc_d:
				t0 = mem64[s_ctx + PC_SKIP_D]
				t0 += 1
				mem64[s_ctx + PC_SKIP_D] = t0
				goto .phi_skip
			end

			// skip_depth == 0
			a0 = s_txt
			addr.near @a1, _kw_if_arch
			invoke sys.strcaseeq
			if r0 ~= 0 then
				goto .phi_push_if
			end
			a0 = s_txt
			addr.near @a1, _kw_if_abi
			invoke sys.strcaseeq
			if r0 ~= 0 then
				goto .phi_push_if
			end
			a0 = s_txt
			addr.near @a1, _kw_if_gpu
			invoke sys.strcaseeq
			if r0 ~= 0 then
				goto .phi_push_if
			end
			a0 = s_txt
			addr.near @a1, _kw_if_const
			invoke sys.strcaseeq
			if r0 ~= 0 then
				goto .phi_push_if
			end
			a0 = s_txt
			addr.near @a1, _kw_eif_arch
			invoke sys.strcaseeq
			if r0 ~= 0 then
				s_eol = 1
				goto .phi_eif
			end
			a0 = s_txt
			addr.near @a1, _kw_eif_abi
			invoke sys.strcaseeq
			if r0 ~= 0 then
				s_eol = 2
				goto .phi_eif
			end
			a0 = s_txt
			addr.near @a1, _kw_eif_gpu
			invoke sys.strcaseeq
			if r0 ~= 0 then
				s_eol = 3
				goto .phi_eif
			end
			a0 = s_txt
			addr.near @a1, _kw_eif_const
			invoke sys.strcaseeq
			if r0 ~= 0 then
				s_eol = 0
				goto .phi_eif
			end
			if s_eol ~= 0 then
				a0 = s_txt
				addr.near @a1, _kw_else
				invoke sys.streq
				if r0 ~= 0 then
					t0 = mem64[s_ctx + PC_COND_LEN]
					t0 -= 1
					s_top = CF_SIZE
					s_top *= t0
					t1 = mem64[s_ctx + PC_CONDS]
					s_top += t1
					t0 = mem64[s_top + CF_ELSE]
					if t0 ~= 0 then
						a0 = mem64[s_ctx + PC_FILE]
						a1 = mem64[s_tok + sapphire.TK_LINE]
						addr.near @a2, _m_cond_else
						invoke sys.diag_err
						goto .phi_skip
					end
					t0 = 1
					mem64[s_top + CF_ELSE] = t0
					t1 = mem64[s_top + CF_PACT]
					a0 = mem64[s_top + CF_TAKEN]
					if t1 ~= 0 then
						if a0 == 0 then
							mem64[s_top + CF_CACT] = t0
							mem64[s_top + CF_TAKEN] = t0
							goto .phi_skip
						end
					end
					t1 = 0
					mem64[s_top + CF_CACT] = t1
					mem64[s_top + CF_TAKEN] = t0
					goto .phi_skip
				end
				a0 = s_txt
				addr.near @a1, _kw_end
				invoke sys.streq
				if r0 ~= 0 then
					t0 = -1
					mem64[s_ctx + PC_PREV_LBL] = t0
					t0 = mem64[s_ctx + PC_COND_LEN]
					t0 -= 1
					mem64[s_ctx + PC_COND_LEN] = t0
					goto .phi_skip
				end
			end
			a0 = s_txt
			a1 = s_eol
			invoke core_decl.is_end_closed_opener
			if r0 ~= 0 then
				t0 = mem64[s_ctx + PC_SKIP_D]
				t0 += 1
				mem64[s_ctx + PC_SKIP_D] = t0
			end
			goto .phi_skip

			.phi_push_if:
			t0 = mem64[s_ctx + PC_COND_LEN]
			if t0 <s 64 then
				s_top = CF_SIZE
				s_top *= t0
				t1 = mem64[s_ctx + PC_CONDS]
				s_top += t1
				t1 = 0
				mem64[s_top + CF_PACT] = t1
				mem64[s_top + CF_CACT] = t1
				mem64[s_top + CF_ELSE] = t1
				t1 = 1
				mem64[s_top + CF_TAKEN] = t1
				t1 = mem64[s_tok + sapphire.TK_LINE]
				mem64[s_top + CF_LINE] = t1
				t0 += 1
				mem64[s_ctx + PC_COND_LEN] = t0
			end
			goto .phi_skip

			.phi_eif:
			t0 = mem64[s_ctx + PC_COND_LEN]
			t0 -= 1
			s_top = CF_SIZE
			s_top *= t0
			t1 = mem64[s_ctx + PC_CONDS]
			s_top += t1
			t0 = mem64[s_top + CF_ELSE]
			if t0 ~= 0 then
				a0 = mem64[s_ctx + PC_FILE]
				a1 = mem64[s_tok + sapphire.TK_LINE]
				addr.near @a2, _m_cond_eif
				invoke sys.diag_err
				goto .phi_skip
			end
			t0 = mem64[s_top + CF_PACT]
			if t0 == 0 then
				goto .phi_skip
			end
			t0 = mem64[s_top + CF_TAKEN]
			if t0 ~= 0 then
				goto .phi_skip
			end
			t0 = mem64[s_ctx + PC_POS]
			t0 += 1
			mem64[s_ctx + PC_POS] = t0
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_NTOKS]
			a2 = s_ctx
			a2 += PC_POS
			a3 = mem64[s_ctx + PC_FILE]
			if s_eol == 0 then
				a4 = mem64[s_ctx + PC_MID]
				a5 = mem64[s_ctx + PC_SCOPE]
				invoke core_decl.eval_const_cond
			elseif s_eol == 2 then
				a4 = mem64[s_tok + sapphire.TK_LINE]
				invoke core_decl.eval_abi_cond
			elseif s_eol == 3 then
				a4 = mem64[s_tok + sapphire.TK_LINE]
				invoke core_decl.eval_gpu_cond
			else
				a4 = mem64[s_ctx + PC_BITS]
				a5 = mem64[s_tok + sapphire.TK_LINE]
				invoke core_decl.eval_arch_cond
			end
			mem64[s_top + CF_CACT] = r0
			if r0 ~= 0 then
				t0 = 1
				mem64[s_top + CF_TAKEN] = t0
			end
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_NTOKS]
			a2 = s_ctx
			a2 += PC_POS
			a3 = mem64[s_ctx + PC_FILE]
			invoke expect_eol
			goto .phi_ret

			.phi_skip:
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_NTOKS]
			a2 = s_ctx
			a2 += PC_POS
			invoke skip_eol
			.phi_ret:
		end
		ret
	end

// handle_cond(ctx) -> handled(1/0)
handle_cond:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_ctx @ abi.s0, s_tok @ abi.s1, s_txt @ abi.s2, s_kind @ abi.s3, s_res @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_ctx = a0
			s_tok = mem64[s_ctx + PC_KW_TOK]
			s_txt = mem64[s_tok + sapphire.TK_TEXT]
			a0 = s_txt
			addr.near @a1, _kw_if_arch
			invoke sys.strcaseeq
			if r0 ~= 0 then
				s_kind = 1
				goto .phc_if
			end
			a0 = s_txt
			addr.near @a1, _kw_if_abi
			invoke sys.strcaseeq
			if r0 ~= 0 then
				s_kind = 2
				goto .phc_if
			end
			a0 = s_txt
			addr.near @a1, _kw_if_gpu
			invoke sys.strcaseeq
			if r0 ~= 0 then
				s_kind = 3
				goto .phc_if
			end
			a0 = s_txt
			addr.near @a1, _kw_if_const
			invoke sys.strcaseeq
			if r0 ~= 0 then
				s_kind = 0
				goto .phc_if
			end
			a0 = s_txt
			addr.near @a1, _kw_eif_arch
			invoke sys.strcaseeq
			if r0 ~= 0 then
				goto .phc_eif
			end
			a0 = s_txt
			addr.near @a1, _kw_eif_abi
			invoke sys.strcaseeq
			if r0 ~= 0 then
				goto .phc_eif
			end
			a0 = s_txt
			addr.near @a1, _kw_eif_gpu
			invoke sys.strcaseeq
			if r0 ~= 0 then
				goto .phc_eif
			end
			a0 = s_txt
			addr.near @a1, _kw_eif_const
			invoke sys.strcaseeq
			if r0 ~= 0 then
				goto .phc_eif
			end

			// Check bare `else` or `end` (only when followed by EOL/EOF)
			a1 = mem64[s_ctx + PC_POS]
			a1 += 1
			t0 = mem64[s_ctx + PC_NTOKS]
			if a1 <s t0 then
				a0 = mem64[s_ctx + PC_TOKS]
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_NEWLINE then
					if t0 ~= sapphire.TOK_EOF then
						r0 = 0
						goto .phc_ret
					end
				end
			end
			a0 = s_txt
			addr.near @a1, _kw_else
			invoke sys.streq
			if r0 ~= 0 then
				t0 = -1
				mem64[s_ctx + PC_PREV_LBL] = t0
				t0 = mem64[s_ctx + PC_COND_LEN]
				if t0 == 0 then
					goto .phc_dup_else
				end
				t1 = mem64[s_ctx + PC_CUR_REG]
				if t1 >=s 0 then
					t1 = mem64[s_ctx + PC_REG_CDEPTH]
					if t0 == t1 then
						goto .phc_dup_else
					end
				end
				t0 -= 1
				s_res = CF_SIZE
				s_res *= t0
				t1 = mem64[s_ctx + PC_CONDS]
				s_res += t1
				t0 = mem64[s_res + CF_ELSE]
				if t0 ~= 0 then
					goto .phc_dup_else
				end
				t0 = 1
				mem64[s_res + CF_ELSE] = t0
				t0 = 0
				mem64[s_res + CF_CACT] = t0
				goto .phc_skip_1
				.phc_dup_else:
				a0 = mem64[s_ctx + PC_FILE]
				a1 = mem64[s_tok + sapphire.TK_LINE]
				addr.near @a2, _m_cond_else
				invoke sys.diag_err
				goto .phc_skip_1
			end

			a0 = s_txt
			addr.near @a1, _kw_end
			invoke sys.streq
			if r0 == 0 then
				r0 = 0
				goto .phc_ret
			end
			// Active `end`
			t0 = -1
			mem64[s_ctx + PC_PREV_LBL] = t0
			t0 = mem64[s_ctx + PC_COND_LEN]
			s_res = mem64[s_ctx + PC_CUR_FRAME]
			t1 = mem64[s_res + frames.FR_ACTIVE]
			if t1 ~= 0 then
				t1 = mem64[s_res + frames.FR_CDEPTH]
				if t0 == t1 then
					a0 = mem64[s_ctx + PC_MID]
					a1 = mem64[s_ctx + PC_SCOPE]
					a2 = mem64[s_ctx + PC_BITS]
					a3 = s_res
					a4 = mem64[s_ctx + PC_FILE]
					a5 = mem64[s_tok + sapphire.TK_LINE]
					invoke frames.emit_epilogue
					invoke debug_info.pop_frame_exp
					t0 = 0
					mem64[s_res + frames.FR_ACTIVE] = t0
					mem64[state + sapphire.ST_ACT_FRAME] = t0
					goto .phc_skip_1
				end
			end
			t1 = mem64[s_ctx + PC_CUR_REG]
			if t1 >=s 0 then
				t1 = mem64[s_ctx + PC_REG_LINE]
				if t1 ~= 0 then
					t1 = mem64[s_ctx + PC_REG_CDEPTH]
					if t0 == t1 then
						t0 = -1
						mem64[s_ctx + PC_CUR_REG] = t0
						mem64[state + sapphire.ST_ACT_REG] = t0
						mem64[s_ctx + PC_SCOPE] = t0
						t0 = 0
						mem64[s_ctx + PC_REG_LINE] = t0
						goto .phc_skip_1
					end
				end
			end
			if t0 == 0 then
				a0 = mem64[s_ctx + PC_FILE]
				a1 = mem64[s_tok + sapphire.TK_LINE]
				addr.near @a2, _m_cond_end
				invoke sys.diag_err
				goto .phc_skip_1
			end
			t0 -= 1
			mem64[s_ctx + PC_COND_LEN] = t0
			goto .phc_skip_1

			.phc_if:
			t0 = -1
			mem64[s_ctx + PC_PREV_LBL] = t0
			t0 = mem64[s_ctx + PC_POS]
			t0 += 1
			mem64[s_ctx + PC_POS] = t0
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_NTOKS]
			a2 = s_ctx
			a2 += PC_POS
			a3 = mem64[s_ctx + PC_FILE]
			if s_kind == 0 then
				a4 = mem64[s_ctx + PC_MID]
				a5 = mem64[s_ctx + PC_SCOPE]
				invoke core_decl.eval_const_cond
			elseif s_kind == 2 then
				a4 = mem64[s_tok + sapphire.TK_LINE]
				invoke core_decl.eval_abi_cond
			elseif s_kind == 3 then
				a4 = mem64[s_tok + sapphire.TK_LINE]
				invoke core_decl.eval_gpu_cond
			else
				a4 = mem64[s_ctx + PC_BITS]
				a5 = mem64[s_tok + sapphire.TK_LINE]
				invoke core_decl.eval_arch_cond
			end
			s_res = r0
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_NTOKS]
			a2 = s_ctx
			a2 += PC_POS
			a3 = mem64[s_ctx + PC_FILE]
			invoke expect_eol
			t0 = mem64[s_ctx + PC_COND_LEN]
			if t0 <s 64 then
				a0 = CF_SIZE
				a0 *= t0
				t1 = mem64[s_ctx + PC_CONDS]
				a0 += t1
				t1 = 1
				mem64[a0 + CF_PACT] = t1
				mem64[a0 + CF_TAKEN] = s_res
				mem64[a0 + CF_CACT] = s_res
				t1 = 0
				mem64[a0 + CF_ELSE] = t1
				t1 = mem64[s_tok + sapphire.TK_LINE]
				mem64[a0 + CF_LINE] = t1
				t0 += 1
				mem64[s_ctx + PC_COND_LEN] = t0
			end
			r0 = 1
			goto .phc_ret

			.phc_eif:
			t0 = -1
			mem64[s_ctx + PC_PREV_LBL] = t0
			t0 = mem64[s_ctx + PC_COND_LEN]
			if t0 == 0 then
				goto .phc_bad_eif
			end
			t1 = mem64[s_ctx + PC_CUR_REG]
			if t1 >=s 0 then
				t1 = mem64[s_ctx + PC_REG_CDEPTH]
				if t0 == t1 then
					goto .phc_bad_eif
				end
			end
			t0 -= 1
			s_res = CF_SIZE
			s_res *= t0
			t1 = mem64[s_ctx + PC_CONDS]
			s_res += t1
			t0 = mem64[s_res + CF_ELSE]
			if t0 ~= 0 then
				goto .phc_bad_eif
			end
			t0 = 0
			mem64[s_res + CF_CACT] = t0
			goto .phc_skip_1
			.phc_bad_eif:
			a0 = mem64[s_ctx + PC_FILE]
			a1 = mem64[s_tok + sapphire.TK_LINE]
			addr.near @a2, _m_cond_eif
			invoke sys.diag_err
			.phc_skip_1:
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_NTOKS]
			a2 = s_ctx
			a2 += PC_POS
			invoke skip_eol
			r0 = 1
			.phc_ret:
		end
		ret
	end

// parse_labels(ctx)
parse_labels:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_ctx @ abi.s0, s_tok @ abi.s1, s_txt @ abi.s2, s_sid @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			s_ctx = a0
			.ppl_lp:
			t0 = mem64[s_ctx + PC_POS]
			t1 = t0
			t1 += 1
			a0 = mem64[s_ctx + PC_NTOKS]
			if t1 >=s a0 then
				goto .ppl_ret
			end
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = t0
			invoke lexer.tok_ptr
			s_tok = r0
			t0 = mem64[s_tok + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				if t0 ~= sapphire.TOK_DOT_IDENT then
					goto .ppl_ret
				end
			end
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_POS]
			a1 += 1
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_COLON then
				goto .ppl_ret
			end
			t0 = mem64[s_ctx + PC_POS]
			t0 += 2
			mem64[s_ctx + PC_POS] = t0

			t0 = mem64[s_ctx + PC_IS_IMP]
			t1 = mem64[state + sapphire.ST_OUT_FMT]
			t0 |= t1
			if t0 ~= 0 then
				t1 = mem64[s_ctx + PC_CUR_REG]
				if t1 <s 0 then
					a0 = mem64[s_ctx + PC_FILE]
					a1 = mem64[s_tok + sapphire.TK_LINE]
					addr.near @a2, _m_imp_placed
					invoke sys.diag_err
					goto .ppl_lp
				end
			end

			s_txt = mem64[s_tok + sapphire.TK_TEXT]
			t0 = mem64[s_tok + sapphire.TK_KIND]
			if t0 == sapphire.TOK_DOT_IDENT then
				t1 = mem64[s_ctx + PC_SCOPE]
				if t1 <s 0 then
					a0 = mem64[s_ctx + PC_FILE]
					a1 = mem64[s_tok + sapphire.TK_LINE]
					addr.near @a2, _m_loc_early
					invoke sys.diag_err
					goto .ppl_lp
				end
				a0 = t1
				a1 = s_txt
				invoke find_local_sym
				if r0 >=s 0 then
					a0 = mem64[s_ctx + PC_FILE]
					a1 = mem64[s_tok + sapphire.TK_LINE]
					addr.near @a2, _m_dup_name
					invoke sys.diag_err
					goto .ppl_lp
				end
				a0 = sapphire.SYM_LOCAL_LABEL
				a1 = s_txt
				a2 = mem64[s_ctx + PC_MID]
				a3 = mem64[s_ctx + PC_SCOPE]
				a4 = mem64[s_ctx + PC_FILE]
				a5 = mem64[s_tok + sapphire.TK_LINE]
				invoke add_sym
				s_sid = r0
				invoke mark_org_blocked
				a0 = sapphire.STMT_LABEL
				a1 = mem64[s_ctx + PC_FILE]
				a2 = mem64[s_tok + sapphire.TK_LINE]
				a3 = mem64[s_ctx + PC_MID]
				a4 = mem64[s_ctx + PC_SCOPE]
				a5 = mem64[s_ctx + PC_BITS]
				invoke add_stmt
				mem64[r0 + sapphire.SN_ARG1] = s_sid
				goto .ppl_lp
			end

			// Ordinary label
			a0 = s_txt
			invoke is_reserved
			if r0 ~= 0 then
				a0 = mem64[s_ctx + PC_FILE]
				a1 = mem64[s_tok + sapphire.TK_LINE]
				addr.near @a2, _m_res_name
				invoke sys.diag_err
				goto .ppl_lp
			end
			a0 = mem64[s_ctx + PC_MID]
			a1 = s_txt
			invoke find_ordinary_sym
			if r0 >=s 0 then
				a0 = mem64[s_ctx + PC_FILE]
				a1 = mem64[s_tok + sapphire.TK_LINE]
				addr.near @a2, _m_dup_name
				invoke sys.diag_err
				goto .ppl_lp
			end
			a0 = sapphire.SYM_LABEL
			a1 = s_txt
			a2 = mem64[s_ctx + PC_MID]
			a3 = -1
			a4 = mem64[s_ctx + PC_FILE]
			a5 = mem64[s_tok + sapphire.TK_LINE]
			invoke add_sym
			s_sid = r0
			mem64[s_ctx + PC_SCOPE] = s_sid
			mem64[s_ctx + PC_PREV_LBL] = s_sid
			invoke mark_org_blocked
			a0 = sapphire.STMT_LABEL
			a1 = mem64[s_ctx + PC_FILE]
			a2 = mem64[s_tok + sapphire.TK_LINE]
			a3 = mem64[s_ctx + PC_MID]
			a4 = s_sid
			a5 = mem64[s_ctx + PC_BITS]
			invoke add_stmt
			mem64[r0 + sapphire.SN_ARG1] = s_sid
			goto .ppl_lp
			.ppl_ret:
		end
		ret
	end

// dir_incbin(ctx)
dir_incbin:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_ctx @ abi.s0, s_tok @ abi.s1, s_rel @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_ctx = a0
			s_tok = mem64[s_ctx + PC_KW_TOK]
			t0 = mem64[s_ctx + PC_IS_IMP]
			t1 = mem64[state + sapphire.ST_OUT_FMT]
			t0 |= t1
			if t0 ~= 0 then
				a0 = mem64[s_ctx + PC_CUR_REG]
				if a0 <s 0 then
					addr.near @a2, _m_imp_placed
					goto .pib_err_skip
				end
				invoke reg_ptr
				t0 = mem64[r0 + sapphire.RG_ATTRS]
				t0 &= 8
				if t0 ~= 0 then
					addr.near @a2, _m_in_nobits
					goto .pib_err_skip
				end
			end
			t0 = mem64[s_ctx + PC_POS]
			t0 += 1
			mem64[s_ctx + PC_POS] = t0
			t1 = mem64[s_ctx + PC_NTOKS]
			if t0 >=s t1 then
				addr.near @a2, _m_ib_str
				goto .pib_err_skip
			end
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = t0
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_STRING then
				addr.near @a2, _m_ib_str
				goto .pib_err_skip
			end
			s_rel = mem64[r0 + sapphire.TK_TEXT]
			t0 = mem64[s_ctx + PC_POS]
			t0 += 1
			mem64[s_ctx + PC_POS] = t0
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_NTOKS]
			a2 = s_ctx
			a2 += PC_POS
			a3 = mem64[s_ctx + PC_FILE]
			invoke expect_eol
			t0 = mem64[s_tok + sapphire.TK_LINE]
			mem64[state + sapphire.ST_CUR_IMPORT_LINE] = t0
			a0 = mem64[s_ctx + PC_FILE]
			a1 = s_rel
			invoke core_decl.resolve_inc_path
			if r0 == 0 then
				a0 = mem64[s_ctx + PC_FILE]
				a1 = mem64[s_tok + sapphire.TK_LINE]
				addr.near @a2, _m_ib_open
				invoke sys.diag_err
				goto .pib_ret
			end
			a0 := r0
			a1 = mem64[s_ctx + PC_FILE]
			a2 = mem64[s_tok + sapphire.TK_LINE]
			a3 = mem64[s_ctx + PC_MID]
			a4 = mem64[s_ctx + PC_SCOPE]
			invoke emit_incbin
			goto .pib_ret
			.pib_err_skip:
			a0 = mem64[s_ctx + PC_FILE]
			a1 = mem64[s_tok + sapphire.TK_LINE]
			invoke sys.diag_err
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_NTOKS]
			a2 = s_ctx
			a2 += PC_POS
			invoke skip_eol
			.pib_ret:
		end
		ret
	end

// Resolved path, declaring file, line, module, scope -> exact length or -1.
contract emit_incbin
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
emit_incbin:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let file @ abi.s0, line @ abi.s1, item @ abi.s2, s_buf @ abi.s3, s_len @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ib_path: u64, mid: u64, scope: u64), align 16
			mem64[stack + frame.ib_path] = a0
			file = a1
			line = a2
			mem64[stack + frame.mid] = a3
			mem64[stack + frame.scope] = a4
			invoke sys.read_file
			if r0 == 0 then
				a0 = file
				a1 = line
				addr.near @a2, _m_ib_open
				invoke sys.diag_err
				r0 = -1
				goto .done
			end
			s_buf = r0
			s_len = r1
			// Record incbin provenance entry (path, data, len, mod_id)
			t0 = mem64[state + sapphire.ST_INCBIN_LEN]
			t1 = mem64[state + sapphire.ST_INCBIN_CAP]
			if t0 >=u t1 then
				if t1 == 0 then
					t1 = 16
				else
					t1 <<= 1
				end
				mem64[state + sapphire.ST_INCBIN_CAP] = t1
				a0 = t1
				a0 <<= 5
				invoke sys.alloc
				a1 = mem64[state + sapphire.ST_INCBINS]
				a2 = mem64[state + sapphire.ST_INCBIN_LEN]
				a2 <<= 5
				t0 = 0
				while t0 <u a2 do
					t1 = mem64[a1 + t0]
					mem64[r0 + t0] = t1
					t0 += 8
				end
				mem64[state + sapphire.ST_INCBINS] = r0
			end
			t0 = mem64[state + sapphire.ST_INCBIN_LEN]
			t1 = t0
			t1 <<= 5
			a0 = mem64[state + sapphire.ST_INCBINS]
			a0 += t1
			t1 = mem64[stack + frame.ib_path]
			mem64[a0 + sapphire.IB_PATH] = t1
			mem64[a0 + sapphire.IB_DATA] = s_buf
			mem64[a0 + sapphire.IB_LEN] = s_len
			t1 = mem64[stack + frame.mid]
			mem64[a0 + sapphire.IB_MOD] = t1
			t0 += 1
			mem64[state + sapphire.ST_INCBIN_LEN] = t0
			a0 = sapphire.DI_SIZE
			invoke sys.alloc
			item = r0
			t0 = 1
			mem64[item + sapphire.DI_KIND] = t0
			mem64[item + sapphire.DI_LINE] = line
			mem64[item + sapphire.DI_PTR] = s_buf
			mem64[item + sapphire.DI_LEN] = s_len
			invoke mark_org_blocked
			a0 = sapphire.STMT_DATA
			a1 = file
			a2 = line
			a3 = mem64[stack + frame.mid]
			a4 = mem64[stack + frame.scope]
			a5 = 64
			invoke add_stmt
			t0 = 1
			mem64[r0 + sapphire.SN_ARG1] = t0
			mem64[r0 + sapphire.SN_ARG2] = item
			mem64[r0 + sapphire.SN_ARG3] = t0
			r0 = s_len
		.done:
		end
		ret
	end

// dir_reserve(ctx)
dir_reserve:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_ctx @ abi.s0, s_tok @ abi.s1, s_sz @ abi.s2, s_al @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			s_ctx = a0
			s_tok = mem64[s_ctx + PC_KW_TOK]
			a0 = mem64[s_ctx + PC_CUR_REG]
			if a0 <s 0 then
				addr.near @a2, _m_res_region
				goto .prs_err_skip
			end
			invoke reg_ptr
			t0 = mem64[r0 + sapphire.RG_ATTRS]
			t1 = sapphire.REG_ATTR_ADDRESS | sapphire.REG_ATTR_NOBITS
			t0 &= t1
			if t0 == 0 then
				addr.near @a2, _m_res_region
				goto .prs_err_skip
			end
			t0 = mem64[s_ctx + PC_POS]
			t0 += 1
			mem64[s_ctx + PC_POS] = t0
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_NTOKS]
			a2 = s_ctx
			a2 += PC_POS
			a3 = mem64[s_ctx + PC_FILE]
			a4 = mem64[s_ctx + PC_MID]
			invoke core_decl.parse_reserve_type
			if a2 == 0 then
				goto .prs_skip
			end
			s_sz = r0
			s_al = a1
			t0 = mem64[s_ctx + PC_POS]
			t1 = mem64[s_ctx + PC_NTOKS]
			if t0 <s t1 then
				a0 = mem64[s_ctx + PC_TOKS]
				a1 = t0
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 == sapphire.TOK_NEWLINE then
					goto .prs_eol
				end
				if t0 == sapphire.TOK_EOF then
					goto .prs_eol
				end
				if t0 ~= sapphire.TOK_COMMA then
					addr.near @a2, _m_res_bad
					goto .prs_err_skip
				end
				t0 = mem64[s_ctx + PC_POS]
				t0 += 1
				mem64[s_ctx + PC_POS] = t0
				t1 = mem64[s_ctx + PC_NTOKS]
				if t0 >=s t1 then
					addr.near @a2, _m_res_bad
					goto .prs_err_skip
				end
				a0 = mem64[s_ctx + PC_TOKS]
				a1 = t0
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					addr.near @a2, _m_res_bad
					goto .prs_err_skip
				end
				a0 = mem64[r0 + sapphire.TK_TEXT]
				addr.near @a1, _kw_align
				invoke sys.strcaseeq
				if r0 == 0 then
					addr.near @a2, _m_res_bad
					goto .prs_err_skip
				end
				t0 = mem64[s_ctx + PC_POS]
				t0 += 1
				mem64[s_ctx + PC_POS] = t0
				t1 = mem64[s_ctx + PC_NTOKS]
				if t0 >=s t1 then
					addr.near @a2, _m_res_bad
					goto .prs_err_skip
				end
				a0 = mem64[s_ctx + PC_TOKS]
				a1 = t0
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_EQ then
					addr.near @a2, _m_res_bad
					goto .prs_err_skip
				end
				t0 = mem64[s_ctx + PC_POS]
				t0 += 1
				mem64[s_ctx + PC_POS] = t0
				a0 = mem64[s_ctx + PC_TOKS]
				a1 = mem64[s_ctx + PC_NTOKS]
				a2 = s_ctx
				a2 += PC_POS
				a3 = mem64[s_ctx + PC_FILE]
				invoke expr.parse
				if r0 == 0 then
					addr.near @a2, _m_res_bad
					goto .prs_err_skip
				end
				a0 := r0
				a1 = mem64[s_ctx + PC_MID]
				a2 = mem64[s_ctx + PC_SCOPE]
				invoke eval_layout_int
				if a2 == 0 then
					addr.near @a2, _m_res_bad
					goto .prs_err_skip
				end
				if a1 ~= 0 then
					addr.near @a2, _m_res_bad
					goto .prs_err_skip
				end
				if r0 == 0 then
					addr.near @a2, _m_res_bad
					goto .prs_err_skip
				end
				t0 = r0
				t0 -= 1
				t0 &= r0
				if t0 ~= 0 then
					addr.near @a2, _m_res_bad
					goto .prs_err_skip
				end
				s_al = r0
			end
			.prs_eol:
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_NTOKS]
			a2 = s_ctx
			a2 += PC_POS
			a3 = mem64[s_ctx + PC_FILE]
			invoke expect_eol
			invoke mark_org_blocked
			a0 = sapphire.STMT_RESERVE
			a1 = mem64[s_ctx + PC_FILE]
			a2 = mem64[s_tok + sapphire.TK_LINE]
			a3 = mem64[s_ctx + PC_MID]
			a4 = mem64[s_ctx + PC_SCOPE]
			a5 = mem64[s_ctx + PC_BITS]
			invoke add_stmt
			mem64[r0 + sapphire.SN_ARG1] = s_sz
			mem64[r0 + sapphire.SN_ARG2] = s_al
			goto .prs_ret
			.prs_err_skip:
			a0 = mem64[s_ctx + PC_FILE]
			a1 = mem64[s_tok + sapphire.TK_LINE]
			invoke sys.diag_err
			.prs_skip:
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_NTOKS]
			a2 = s_ctx
			a2 += PC_POS
			invoke skip_eol
			.prs_ret:
		end
		ret
	end

// dir_layout(ctx, stmt_kind)
dir_layout:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_ctx @ abi.s0, s_kind @ abi.s1, s_e1 @ abi.s2, s_e2 @ abi.s3, s_fill @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_ctx = a0
			s_kind = a1
			t0 = mem64[s_ctx + PC_IS_IMP]
			t1 = mem64[state + sapphire.ST_OUT_FMT]
			t0 |= t1
			if t0 ~= 0 then
				t1 = mem64[s_ctx + PC_CUR_REG]
				if t1 <s 0 then
					a0 = mem64[s_ctx + PC_FILE]
					t0 = mem64[s_ctx + PC_KW_TOK]
					a1 = mem64[t0 + sapphire.TK_LINE]
					addr.near @a2, _m_imp_placed
					invoke sys.diag_err
					goto .pdl_skip
				end
			end
			t0 = mem64[s_ctx + PC_POS]
			t0 += 1
			mem64[s_ctx + PC_POS] = t0
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_NTOKS]
			a2 = s_ctx
			a2 += PC_POS
			a3 = mem64[s_ctx + PC_FILE]
			invoke expr.parse
			if r0 == 0 then
				goto .pdl_skip
			end
			s_e1 = r0
			s_e2 = 0
			t0 = mem64[s_ctx + PC_POS]
			t1 = mem64[s_ctx + PC_NTOKS]
			if t0 <s t1 then
				a0 = mem64[s_ctx + PC_TOKS]
				a1 = t0
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 == sapphire.TOK_COMMA then
					t0 = mem64[s_ctx + PC_POS]
					t0 += 1
					mem64[s_ctx + PC_POS] = t0
					if s_kind == sapphire.STMT_ALIGN then
						t1 = mem64[s_ctx + PC_NTOKS]
						if t0 <s t1 then
							a0 = mem64[s_ctx + PC_TOKS]
							a1 = t0
							invoke lexer.tok_ptr
							t1 = mem64[r0 + sapphire.TK_KIND]
							if t1 == sapphire.TOK_IDENT then
								a0 = mem64[r0 + sapphire.TK_TEXT]
								addr.near @a1, _kw_nop
								invoke sys.strcaseeq
								if r0 ~= 0 then
									// Only treat bare `nop` at EOL/EOF as ALIGN_FILL_NOP, and never shadow a user symbol `nop`
									t0 = mem64[s_ctx + PC_POS]
									t0 += 1
									t1 = mem64[s_ctx + PC_NTOKS]
									if t0 <s t1 then
										a0 = mem64[s_ctx + PC_TOKS]
										a1 = t0
										invoke lexer.tok_ptr
										t1 = mem64[r0 + sapphire.TK_KIND]
										if t1 ~= sapphire.TOK_NEWLINE then
											if t1 ~= 0 then
												goto .pdl_parse_fill_expr
											end
										end
									end
									a0 = mem64[s_ctx + PC_MID]
									addr.near @a1, _kw_nop
									invoke find_ordinary_sym
									if r0 >=s 0 then
										goto .pdl_parse_fill_expr
									end
									t0 = mem64[s_ctx + PC_POS]
									t0 += 1
									mem64[s_ctx + PC_POS] = t0
									s_e2 = -1
									goto .pdl_after_fill
								end
							end
						end
					end
					.pdl_parse_fill_expr:
					a0 = mem64[s_ctx + PC_TOKS]
					a1 = mem64[s_ctx + PC_NTOKS]
					a2 = s_ctx
					a2 += PC_POS
					a3 = mem64[s_ctx + PC_FILE]
					invoke expr.parse
					s_e2 = r0
				end
			end
			.pdl_after_fill:
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_NTOKS]
			a2 = s_ctx
			a2 += PC_POS
			a3 = mem64[s_ctx + PC_FILE]
			invoke expect_eol

			a0 = s_e1
			a1 = mem64[s_ctx + PC_MID]
			a2 = mem64[s_ctx + PC_SCOPE]
			invoke eval_layout_int
			if a2 == 0 then
				goto .pdl_ret
			end
			if a1 ~= 0 then
				addr.near @a2, _m_lay_neg
				goto .pdl_diag
			end
			s_e1 = r0
			if s_kind == sapphire.STMT_ALIGN then
				if s_e1 == 0 then
					addr.near @a2, _m_pow2
					goto .pdl_diag
				end
				t0 = s_e1
				t0 -= 1
				t0 &= s_e1
				if t0 ~= 0 then
					addr.near @a2, _m_pow2
					goto .pdl_diag
				end
			end
			s_fill = 0
			if s_e2 <s 0 then
				s_fill = sapphire.ALIGN_FILL_NOP
				a0 = mem64[s_ctx + PC_CUR_REG]
				if a0 >=s 0 then
					invoke reg_ptr
					t0 = mem64[r0 + sapphire.RG_ATTRS]
					t0 &= 8
					if t0 ~= 0 then
						addr.near @a2, _m_nobits_fill
						goto .pdl_diag
					end
				end
			elseif s_e2 ~= 0 then
				a0 = s_e2
				a1 = mem64[s_ctx + PC_MID]
				a2 = mem64[s_ctx + PC_SCOPE]
				invoke eval_layout_int
				if a2 == 0 then
					goto .pdl_ret
				end
				s_fill = r0
				a0 := r0
				a2 = 8
				invoke sys.i128_fits_data_width
				if r0 == 0 then
					addr.near @a2, _m_fill_rng
					goto .pdl_diag
				end
				s_fill &= 0xff
				if s_fill ~= 0 then
					a0 = mem64[s_ctx + PC_CUR_REG]
					if a0 >=s 0 then
						invoke reg_ptr
						t0 = mem64[r0 + sapphire.RG_ATTRS]
						t0 &= 8
						if t0 ~= 0 then
							addr.near @a2, _m_nobits_fill
							goto .pdl_diag
						end
					end
				end
			end
			invoke mark_org_blocked
			a0 = s_kind
			a1 = mem64[s_ctx + PC_FILE]
			t0 = mem64[s_ctx + PC_KW_TOK]
			a2 = mem64[t0 + sapphire.TK_LINE]
			a3 = mem64[s_ctx + PC_MID]
			a4 = mem64[s_ctx + PC_SCOPE]
			a5 = mem64[s_ctx + PC_BITS]
			invoke add_stmt
			mem64[r0 + sapphire.SN_ARG1] = s_e1
			mem64[r0 + sapphire.SN_ARG2] = s_fill
			goto .pdl_ret
			.pdl_diag:
			a0 = mem64[s_ctx + PC_FILE]
			t0 = mem64[s_ctx + PC_KW_TOK]
			a1 = mem64[t0 + sapphire.TK_LINE]
			invoke sys.diag_err
			goto .pdl_ret
			.pdl_skip:
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_NTOKS]
			a2 = s_ctx
			a2 += PC_POS
			invoke skip_eol
			.pdl_ret:
		end
		ret
	end

// dir_inc_imp(ctx, mode: 0=include, 1=import, 2=module_version, 3=exe_kind, 4=library_id, 5=import_lib, 6=import_sym)
dir_inc_imp:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_ctx @ abi.s0, s_imp @ abi.s1, s_once @ abi.s2, s_rel @ abi.s3, s_alias @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pia: u8[PIA_SIZE], has_req: u64, req_line: u64, req_ver: u64[3], mv_parts: u64[3], mv_vals: u64[3], err_buf: u8[384]), align 16
			s_ctx = a0
			s_imp = a1
			s_once = 0
			s_alias = 0
			t0 = 0
			mem64[stack + frame.has_req] = t0
			mem64[stack + frame.req_line] = t0

			// mode == 2: module_version <major>, <minor>, <patch>
			if s_imp == 2 then
				t0 = mem64[s_ctx + PC_KW_TOK]
				t0 = mem64[t0 + sapphire.TK_LINE]
				mem64[stack + frame.req_line] = t0
				t0 = mem64[s_ctx + PC_POS]
				t0 += 1
				mem64[s_ctx + PC_POS] = t0

				t0 = mem64[s_ctx + PC_CUR_REG]
				if t0 >=s 0 then
					addr.near @a2, _m_mv_in_reg
					goto .pii_err_skip
				end
				a0 = mem64[s_ctx + PC_MID]
				invoke mod_ptr
				s_rel = r0
				t0 = mem64[s_rel + sapphire.MOD_FLAGS]
				t0 &= sapphire.MODF_HAS_VER
				if t0 ~= 0 then
					addr.near @a2, _m_mv_dup
					goto .pii_err_skip
				end
				s_once = 1
				s_alias = 0
				while s_alias <u 3 do
					if s_alias >u 0 then
						t0 = mem64[s_ctx + PC_POS]
						t1 = mem64[s_ctx + PC_NTOKS]
						if t0 >=s t1 then
							addr.near @a2, _m_mv_comma
							goto .pii_err_skip
						end
						a0 = mem64[s_ctx + PC_TOKS]
						a1 = t0
						invoke lexer.tok_ptr
						t0 = mem64[r0 + sapphire.TK_KIND]
						if t0 ~= sapphire.TOK_COMMA then
							addr.near @a2, _m_mv_comma
							goto .pii_err_skip
						end
						t0 = mem64[s_ctx + PC_POS]
						t0 += 1
						mem64[s_ctx + PC_POS] = t0
					end
					a0 = mem64[s_ctx + PC_TOKS]
					a1 = mem64[s_ctx + PC_NTOKS]
					a2 = s_ctx
					a2 += PC_POS
					a3 = mem64[s_ctx + PC_FILE]
					invoke expr.parse
					if r0 == 0 then
						a0 = mem64[s_ctx + PC_TOKS]
						a1 = mem64[s_ctx + PC_NTOKS]
						a2 = s_ctx
						a2 += PC_POS
						invoke skip_eol
						goto .pii_ret
					end
					addr_stack @t0, frame.mv_parts
					mem64[t0 + s_alias * 8] = r0
					s_alias += 1
				end
				a0 = mem64[s_ctx + PC_TOKS]
				a1 = mem64[s_ctx + PC_NTOKS]
				a2 = s_ctx
				a2 += PC_POS
				a3 = mem64[s_ctx + PC_FILE]
				invoke expect_eol
				s_alias = 0
				while s_alias <u 3 do
					addr_stack @a0, frame.mv_parts
					a0 = mem64[a0 + s_alias * 8]
					a1 = mem64[s_ctx + PC_MID]
					a2 = mem64[s_ctx + PC_SCOPE]
					invoke eval_layout_int
					if a2 == 0 then
						s_once = 0
						break
					end
					if a1 ~= 0 then
						a0 = mem64[s_ctx + PC_FILE]
						a1 = mem64[stack + frame.req_line]
						addr.near @a2, _m_mv_rng
						invoke sys.diag_err
						s_once = 0
						break
					end
					movi @t0, 65535
					if r0 >u t0 then
						a0 = mem64[s_ctx + PC_FILE]
						a1 = mem64[stack + frame.req_line]
						addr.near @a2, _m_mv_rng
						invoke sys.diag_err
						s_once = 0
						break
					end
					addr_stack @t0, frame.mv_vals
					mem64[t0 + s_alias * 8] = r0
					s_alias += 1
				end
				if s_once ~= 0 then
					a1 = mem64[s_rel + sapphire.MOD_FLAGS]
					a1 &= sapphire.MODF_UNIT
					a1 |= sapphire.MODF_HAS_VER
					addr_stack @a0, frame.mv_vals
					t0 = mem64[a0]
					t0 <<= 16
					a1 |= t0
					t0 = mem64[a0 + 8]
					t0 <<= 32
					a1 |= t0
					t0 = mem64[a0 + 16]
					t0 <<= 48
					a1 |= t0
					mem64[s_rel + sapphire.MOD_FLAGS] = a1
				end
				goto .pii_ret
			end

			// mode == 3: exe_kind lib[, "<library_id>"]
			// mode == 4: library_id "<library_id>"
			if s_imp == 3 then
				t0 = mem64[s_ctx + PC_POS]
				t0 += 1
				mem64[s_ctx + PC_POS] = t0
				t0 = mem64[state + sapphire.ST_OUT_FMT]
				if t0 ~= sapphire.FMT_EXE then
					addr.near @a2, _m_exe_dir_fmt
					goto .pii_err_skip
				end
				t0 = mem64[s_ctx + PC_CUR_REG]
				if t0 >=s 0 then
					addr.near @a2, _m_exe_in_reg
					goto .pii_err_skip
				end
				t0 = mem64[s_ctx + PC_POS]
				t1 = mem64[s_ctx + PC_NTOKS]
				if t0 >=s t1 then
					addr.near @a2, _m_gk_syn
					goto .pii_err_skip
				end
				a0 = mem64[s_ctx + PC_TOKS]
				a1 = t0
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					addr.near @a2, _m_gk_syn
					goto .pii_err_skip
				end
				a0 = mem64[r0 + sapphire.TK_TEXT]
				addr.near @a1, _kw_lib
				invoke sys.strcaseeq
				if r0 == 0 then
					addr.near @a2, _m_gk_syn
					goto .pii_err_skip
				end
				t0 = mem64[s_ctx + PC_POS]
				t0 += 1
				mem64[s_ctx + PC_POS] = t0
				t1 = 1
				mem64[state + sapphire.ST_EXE_IS_LIB] = t1

				t1 = mem64[s_ctx + PC_NTOKS]
				if t0 <s t1 then
					a0 = mem64[s_ctx + PC_TOKS]
					a1 = t0
					invoke lexer.tok_ptr
					t0 = mem64[r0 + sapphire.TK_KIND]
					if t0 == sapphire.TOK_COMMA then
						t0 = mem64[s_ctx + PC_POS]
						t0 += 1
						mem64[s_ctx + PC_POS] = t0
						goto .pii_parse_lib_id
					end
				end
				a0 = mem64[s_ctx + PC_TOKS]
				a1 = mem64[s_ctx + PC_NTOKS]
				a2 = s_ctx
				a2 += PC_POS
				a3 = mem64[s_ctx + PC_FILE]
				invoke expect_eol
				goto .pii_ret
			end
			if s_imp == 4 then
				t0 = mem64[s_ctx + PC_POS]
				t0 += 1
				mem64[s_ctx + PC_POS] = t0
				t0 = mem64[state + sapphire.ST_OUT_FMT]
				if t0 ~= sapphire.FMT_EXE then
					addr.near @a2, _m_exe_dir_fmt
					goto .pii_err_skip
				end
				t0 = mem64[s_ctx + PC_CUR_REG]
				if t0 >=s 0 then
					addr.near @a2, _m_exe_in_reg
					goto .pii_err_skip
				end
				t1 = 1
				mem64[state + sapphire.ST_EXE_IS_LIB] = t1
				.pii_parse_lib_id:
				t0 = mem64[s_ctx + PC_POS]
				t1 = mem64[s_ctx + PC_NTOKS]
				if t0 >=s t1 then
					addr.near @a2, _m_lib_id_bad
					goto .pii_err_skip
				end
				a0 = mem64[s_ctx + PC_TOKS]
				a1 = t0
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_STRING then
					addr.near @a2, _m_lib_id_bad
					goto .pii_err_skip
				end
				s_rel = mem64[r0 + sapphire.TK_TEXT]
				t1 = mem64[r0 + sapphire.TK_LO]
				if t1 == 0 then
					addr.near @a2, _m_lib_id_bad
					goto .pii_err_skip
				end
				movi @a0, 65535
				if t1 >u a0 then
					addr.near @a2, _m_lib_id_bad
					goto .pii_err_skip
				end
				a0 = 0
				while a0 <u t1 do
					a1 = mem8[s_rel + a0]
					if a1 == 0 then
						addr.near @a2, _m_lib_id_bad
						goto .pii_err_skip
					end
					a0 += 1
				end
				mem64[state + sapphire.ST_EXE_LIB_ID] = s_rel
				t0 = mem64[s_ctx + PC_POS]
				t0 += 1
				mem64[s_ctx + PC_POS] = t0
				a0 = mem64[s_ctx + PC_TOKS]
				a1 = mem64[s_ctx + PC_NTOKS]
				a2 = s_ctx
				a2 += PC_POS
				a3 = mem64[s_ctx + PC_FILE]
				invoke expect_eol
				goto .pii_ret
			end

			// mode == 5: import_lib "<library_id>" as <alias> require ^<major>.<minor>[.<patch>]
			if s_imp == 5 then
				t0 = mem64[s_ctx + PC_POS]
				t0 += 1
				mem64[s_ctx + PC_POS] = t0
				t0 = mem64[state + sapphire.ST_OUT_FMT]
				if t0 ~= sapphire.FMT_EXE then
					addr.near @a2, _m_exe_dir_fmt
					goto .pii_err_skip
				end
				t0 = mem64[s_ctx + PC_CUR_REG]
				if t0 >=s 0 then
					addr.near @a2, _m_exe_in_reg
					goto .pii_err_skip
				end
				t0 = mem64[s_ctx + PC_POS]
				t1 = mem64[s_ctx + PC_NTOKS]
				if t0 >=s t1 then
					addr.near @a2, _m_il_id
					goto .pii_err_skip
				end
				a0 = mem64[s_ctx + PC_TOKS]
				a1 = t0
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_STRING then
					addr.near @a2, _m_il_id
					goto .pii_err_skip
				end
				s_rel = mem64[r0 + sapphire.TK_TEXT]
				t1 = mem64[r0 + sapphire.TK_LO]
				if t1 == 0 then
					addr.near @a2, _m_il_id
					goto .pii_err_skip
				end
				movi @a0, 65535
				if t1 >u a0 then
					addr.near @a2, _m_il_id
					goto .pii_err_skip
				end
				a0 = 0
				while a0 <u t1 do
					a1 = mem8[s_rel + a0]
					if a1 == 0 then
						addr.near @a2, _m_il_id
						goto .pii_err_skip
					end
					a0 += 1
				end
				mem64[stack + frame.mv_vals] = t1
				t0 = mem64[s_ctx + PC_POS]
				t0 += 1
				mem64[s_ctx + PC_POS] = t0

				// Expect 'as'
				t1 = mem64[s_ctx + PC_NTOKS]
				if t0 >=s t1 then
					addr.near @a2, _m_il_syn
					goto .pii_err_skip
				end
				a0 = mem64[s_ctx + PC_TOKS]
				a1 = t0
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					addr.near @a2, _m_il_syn
					goto .pii_err_skip
				end
				a0 = mem64[r0 + sapphire.TK_TEXT]
				addr.near @a1, _kw_as
				invoke sys.strcaseeq
				if r0 == 0 then
					addr.near @a2, _m_il_syn
					goto .pii_err_skip
				end
				t0 = mem64[s_ctx + PC_POS]
				t0 += 1
				mem64[s_ctx + PC_POS] = t0

				// Expect <alias>
				t1 = mem64[s_ctx + PC_NTOKS]
				if t0 >=s t1 then
					addr.near @a2, _m_il_syn
					goto .pii_err_skip
				end
				a0 = mem64[s_ctx + PC_TOKS]
				a1 = t0
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					addr.near @a2, _m_il_syn
					goto .pii_err_skip
				end
				s_alias = mem64[r0 + sapphire.TK_TEXT]
				a0 = s_alias
				invoke is_reserved
				if r0 ~= 0 then
					addr.near @a2, _m_res_name
					goto .pii_err_skip
				end
				// Reject duplicate import_lib alias in current module
				s_once = 0
				t1 = mem64[state + sapphire.ST_LIB_IMP_LEN]
				while s_once <u t1 do
					a0 = s_once
					t0 = LI_SIZE
					a0 *= t0
					t0 = mem64[state + sapphire.ST_LIB_IMPS]
					a0 += t0
					t0 = mem64[a0 + LI_MOD]
					a1 = mem64[s_ctx + PC_MID]
					if t0 == a1 then
						a0 = mem64[a0 + LI_ALIAS]
						a1 = s_alias
						invoke sys.streq
						if r0 ~= 0 then
							addr.near @a2, _m_il_dup
							goto .pii_err_skip
						end
					end
					s_once += 1
					t1 = mem64[state + sapphire.ST_LIB_IMP_LEN]
				end
				t0 = mem64[s_ctx + PC_POS]
				t0 += 1
				mem64[s_ctx + PC_POS] = t0

				// Expect 'require'
				t1 = mem64[s_ctx + PC_NTOKS]
				if t0 >=s t1 then
					addr.near @a2, _m_il_req
					goto .pii_err_skip
				end
				a0 = mem64[s_ctx + PC_TOKS]
				a1 = t0
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					addr.near @a2, _m_il_req
					goto .pii_err_skip
				end
				a0 = mem64[r0 + sapphire.TK_TEXT]
				addr.near @a1, _kw_require
				invoke sys.strcaseeq
				if r0 == 0 then
					addr.near @a2, _m_il_req
					goto .pii_err_skip
				end
				t0 = mem64[s_ctx + PC_POS]
				t0 += 1
				mem64[s_ctx + PC_POS] = t0
				goto .pii_parse_caret
			end

			// mode == 6: import_sym <slot_label> = <alias>.<symbol_name>[, contract=<contract_sym>]
			if s_imp == 6 then
				t0 = mem64[s_ctx + PC_POS]
				t0 += 1
				mem64[s_ctx + PC_POS] = t0
				t0 = mem64[state + sapphire.ST_OUT_FMT]
				if t0 ~= sapphire.FMT_EXE then
					addr.near @a2, _m_exe_dir_fmt
					goto .pii_err_skip
				end
				// Strict Anti-ELF Guardrail: must be placed inside a relro (SEG_RO_REL) region
				a0 = mem64[s_ctx + PC_CUR_REG]
				if a0 <s 0 then
					addr.near @a2, _m_is_relro
					goto .pii_err_skip
				end
				invoke reg_ptr
				t0 = mem64[r0 + sapphire.RG_ATTRS]
				t1 = t0
				t1 &= sapphire.REG_ATTR_RELRO
				if t1 ~= 0 then
					movi @a1, sapphire.REG_ATTR_EXEC | sapphire.REG_ATTR_WRITE | sapphire.REG_ATTR_NOBITS
					t1 = t0
					t1 &= a1
					if t1 ~= 0 then
						addr.near @a2, _m_is_relro
						goto .pii_err_skip
					end
				else
					movi @a1, sapphire.REG_ATTR_EXEC | sapphire.REG_ATTR_WRITE | sapphire.REG_ATTR_NOBITS | sapphire.REG_ATTR_ALLOC
					t1 = t0
					t1 &= a1
					if t1 ~= 0 then
						addr.near @a2, _m_is_relro
						goto .pii_err_skip
					end
					s_rel = mem64[r0 + sapphire.RG_NAME]
					t0 = mem8[s_rel]
					if t0 == '.' then
						s_rel += 1
					end
					a0 = s_rel
					addr.near @a1, _kw_relro
					invoke sys.strcaseeq
					if r0 == 0 then
						a0 = s_rel
						addr.near @a1, _kw_ro_rel
						invoke sys.strcaseeq
					end
					if r0 == 0 then
						addr.near @a2, _m_is_relro
						goto .pii_err_skip
					end
				end

				// Parse <slot_label>
				t0 = mem64[s_ctx + PC_POS]
				t1 = mem64[s_ctx + PC_NTOKS]
				if t0 >=s t1 then
					addr.near @a2, _m_is_syn
					goto .pii_err_skip
				end
				a0 = mem64[s_ctx + PC_TOKS]
				a1 = t0
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					addr.near @a2, _m_is_syn
					goto .pii_err_skip
				end
				s_rel = mem64[r0 + sapphire.TK_TEXT]
				a0 = s_rel
				invoke is_reserved
				if r0 ~= 0 then
					addr.near @a2, _m_res_name
					goto .pii_err_skip
				end
				a0 = mem64[s_ctx + PC_MID]
				a1 = s_rel
				invoke find_ordinary_sym
				if r0 >=s 0 then
					addr.near @a2, _m_dup_name
					goto .pii_err_skip
				end
				t0 = mem64[s_ctx + PC_POS]
				t0 += 1
				mem64[s_ctx + PC_POS] = t0

				// Expect '='
				t1 = mem64[s_ctx + PC_NTOKS]
				if t0 >=s t1 then
					addr.near @a2, _m_is_syn
					goto .pii_err_skip
				end
				a0 = mem64[s_ctx + PC_TOKS]
				a1 = t0
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_EQ then
					addr.near @a2, _m_is_syn
					goto .pii_err_skip
				end
				t0 = mem64[s_ctx + PC_POS]
				t0 += 1
				mem64[s_ctx + PC_POS] = t0

				// Parse <alias> and look up in ST_LIB_IMPS
				t1 = mem64[s_ctx + PC_NTOKS]
				if t0 >=s t1 then
					addr.near @a2, _m_is_syn
					goto .pii_err_skip
				end
				a0 = mem64[s_ctx + PC_TOKS]
				a1 = t0
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					addr.near @a2, _m_is_syn
					goto .pii_err_skip
				end
				s_alias = mem64[r0 + sapphire.TK_TEXT]
				t0 = -1
				mem64[stack + frame.mv_vals] = t0
				s_once = 0
				t1 = mem64[state + sapphire.ST_LIB_IMP_LEN]
				while s_once <u t1 do
					a0 = s_once
					t0 = LI_SIZE
					a0 *= t0
					t0 = mem64[state + sapphire.ST_LIB_IMPS]
					a0 += t0
					t0 = mem64[a0 + LI_MOD]
					a1 = mem64[s_ctx + PC_MID]
					if t0 == a1 then
						a0 = mem64[a0 + LI_ALIAS]
						a1 = s_alias
						invoke sys.streq
						if r0 ~= 0 then
							mem64[stack + frame.mv_vals] = s_once
							break
						end
					end
					s_once += 1
					t1 = mem64[state + sapphire.ST_LIB_IMP_LEN]
				end
				t0 = mem64[stack + frame.mv_vals]
				if t0 <s 0 then
					addr.near @a2, _m_is_alias
					goto .pii_err_skip
				end
				t0 = mem64[s_ctx + PC_POS]
				t0 += 1
				mem64[s_ctx + PC_POS] = t0

				// Expect '.'
				t1 = mem64[s_ctx + PC_NTOKS]
				if t0 >=s t1 then
					addr.near @a2, _m_is_syn
					goto .pii_err_skip
				end
				a0 = mem64[s_ctx + PC_TOKS]
				a1 = t0
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_DOT then
					addr.near @a2, _m_is_syn
					goto .pii_err_skip
				end
				t0 = mem64[s_ctx + PC_POS]
				t0 += 1
				mem64[s_ctx + PC_POS] = t0

				// Parse <symbol_name>
				t1 = mem64[s_ctx + PC_NTOKS]
				if t0 >=s t1 then
					addr.near @a2, _m_is_syn
					goto .pii_err_skip
				end
				a0 = mem64[s_ctx + PC_TOKS]
				a1 = t0
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_IDENT then
					addr.near @a2, _m_is_syn
					goto .pii_err_skip
				end
				a0 = mem64[r0 + sapphire.TK_TEXT]
				mem64[stack + frame.mv_vals + 8] = a0
				invoke sys.strlen
				if r0 == 0 then
					addr.near @a2, _m_is_syn
					goto .pii_err_skip
				end
				movi @t0, 65535
				if r0 >u t0 then
					addr.near @a2, _m_is_syn
					goto .pii_err_skip
				end
				mem64[stack + frame.mv_vals + 16] = r0
				t0 = mem64[s_ctx + PC_POS]
				t0 += 1
				mem64[s_ctx + PC_POS] = t0

				// Optional `, contract=<contract_sym>`
				s_alias = 0
				t1 = mem64[s_ctx + PC_NTOKS]
				if t0 <s t1 then
					a0 = mem64[s_ctx + PC_TOKS]
					a1 = t0
					invoke lexer.tok_ptr
					t0 = mem64[r0 + sapphire.TK_KIND]
					if t0 == sapphire.TOK_COMMA then
						t0 = mem64[s_ctx + PC_POS]
						t0 += 1
						mem64[s_ctx + PC_POS] = t0
						t1 = mem64[s_ctx + PC_NTOKS]
						if t0 >=s t1 then
							addr.near @a2, _m_is_syn
							goto .pii_err_skip
						end
						a0 = mem64[s_ctx + PC_TOKS]
						a1 = t0
						invoke lexer.tok_ptr
						t0 = mem64[r0 + sapphire.TK_KIND]
						if t0 ~= sapphire.TOK_IDENT then
							addr.near @a2, _m_is_syn
							goto .pii_err_skip
						end
						a0 = mem64[r0 + sapphire.TK_TEXT]
						addr.near @a1, _kw_contract
						invoke sys.strcaseeq
						if r0 == 0 then
							addr.near @a2, _m_is_syn
							goto .pii_err_skip
						end
						t0 = mem64[s_ctx + PC_POS]
						t0 += 1
						mem64[s_ctx + PC_POS] = t0
						t1 = mem64[s_ctx + PC_NTOKS]
						if t0 >=s t1 then
							addr.near @a2, _m_is_syn
							goto .pii_err_skip
						end
						a0 = mem64[s_ctx + PC_TOKS]
						a1 = t0
						invoke lexer.tok_ptr
						t0 = mem64[r0 + sapphire.TK_KIND]
						if t0 ~= sapphire.TOK_EQ then
							addr.near @a2, _m_is_syn
							goto .pii_err_skip
						end
						t0 = mem64[s_ctx + PC_POS]
						t0 += 1
						mem64[s_ctx + PC_POS] = t0
						t1 = mem64[s_ctx + PC_NTOKS]
						if t0 >=s t1 then
							addr.near @a2, _m_is_syn
							goto .pii_err_skip
						end
						a0 = mem64[s_ctx + PC_TOKS]
						a1 = t0
						invoke lexer.tok_ptr
						t0 = mem64[r0 + sapphire.TK_KIND]
						if t0 ~= sapphire.TOK_IDENT then
							addr.near @a2, _m_is_syn
							goto .pii_err_skip
						end
						s_alias = mem64[r0 + sapphire.TK_TEXT]
						t0 = mem64[s_ctx + PC_POS]
						t0 += 1
						mem64[s_ctx + PC_POS] = t0
					end
				end

				a0 = mem64[s_ctx + PC_TOKS]
				a1 = mem64[s_ctx + PC_NTOKS]
				a2 = s_ctx
				a2 += PC_POS
				a3 = mem64[s_ctx + PC_FILE]
				invoke expect_eol

				// Emit 8-byte align + slot label + zero-initialized qword 0 into active SEG_RO_REL region
				t0 = mem64[s_ctx + PC_KW_TOK]
				t0 = mem64[t0 + sapphire.TK_LINE]
				mem64[stack + frame.req_line] = t0
				invoke mark_org_blocked

				a0 = sapphire.STMT_ALIGN
				a1 = mem64[s_ctx + PC_FILE]
				a2 = mem64[stack + frame.req_line]
				a3 = mem64[s_ctx + PC_MID]
				a4 = mem64[s_ctx + PC_SCOPE]
				a5 = mem64[s_ctx + PC_BITS]
				invoke add_stmt
				t0 = 8
				mem64[r0 + sapphire.SN_ARG1] = t0
				t0 = 0
				mem64[r0 + sapphire.SN_ARG2] = t0

				a0 = sapphire.SYM_LABEL
				a1 = s_rel
				a2 = mem64[s_ctx + PC_MID]
				a3 = -1
				a4 = mem64[s_ctx + PC_FILE]
				a5 = mem64[stack + frame.req_line]
				invoke add_sym
				s_once = r0
				mem64[s_ctx + PC_SCOPE] = s_once
				mem64[s_ctx + PC_PREV_LBL] = s_once

				a0 = sapphire.STMT_LABEL
				a1 = mem64[s_ctx + PC_FILE]
				a2 = mem64[stack + frame.req_line]
				a3 = mem64[s_ctx + PC_MID]
				a4 = s_once
				a5 = mem64[s_ctx + PC_BITS]
				invoke add_stmt
				mem64[r0 + sapphire.SN_ARG1] = s_once

				a0 = sapphire.EX_SIZE
				invoke sys.alloc
				s_rel = r0
				t0 = 0
				t1 = 0
				while t0 <u sapphire.EX_SIZE do
					mem64[s_rel + t0] = t1
					t0 += 8
				end
				t0 = sapphire.EXPR_INT
				mem32[s_rel + sapphire.EX_KIND] = t0:32
				t0 = mem64[stack + frame.req_line]
				mem64[s_rel + sapphire.EX_LINE] = t0
				t0 = mem64[s_ctx + PC_FILE]
				mem64[s_rel + sapphire.EX_FILE] = t0

				a0 = sapphire.DI_SIZE
				invoke sys.alloc
				t0 = 0
				mem64[r0 + sapphire.DI_KIND] = t0
				mem64[r0 + sapphire.DI_LEN] = t0
				t0 = mem64[stack + frame.req_line]
				mem64[r0 + sapphire.DI_LINE] = t0
				mem64[r0 + sapphire.DI_PTR] = s_rel
				s_rel = r0

				a0 = sapphire.STMT_DATA
				a1 = mem64[s_ctx + PC_FILE]
				a2 = mem64[stack + frame.req_line]
				a3 = mem64[s_ctx + PC_MID]
				a4 = s_once
				a5 = 64
				invoke add_stmt
				t0 = 8
				mem64[r0 + sapphire.SN_ARG1] = t0
				mem64[r0 + sapphire.SN_ARG2] = s_rel
				t0 = 1
				mem64[r0 + sapphire.SN_ARG3] = t0

				// Record LibSlot entry in ST_LIB_SLOTS
				t0 = mem64[state + sapphire.ST_LIB_SLOT_LEN]
				t1 = mem64[state + sapphire.ST_LIB_SLOT_CAP]
				if t0 >=u t1 then
					if t1 == 0 then
						t1 = 16
					else
						t1 <<= 1
					end
					mem64[state + sapphire.ST_LIB_SLOT_CAP] = t1
					a0 = t1
					a0 <<= 6
					invoke sys.alloc
					a1 = mem64[state + sapphire.ST_LIB_SLOTS]
					a2 = mem64[state + sapphire.ST_LIB_SLOT_LEN]
					a2 <<= 6
					t0 = 0
					while t0 <u a2 do
						t1 = mem64[a1 + t0]
						mem64[r0 + t0] = t1
						t0 += 8
					end
					mem64[state + sapphire.ST_LIB_SLOTS] = r0
				end
				t0 = mem64[state + sapphire.ST_LIB_SLOT_LEN]
				t1 = t0
				t1 <<= 6
				a0 = mem64[state + sapphire.ST_LIB_SLOTS]
				a0 += t1
				t1 = mem64[stack + frame.mv_vals]
				mem64[a0 + LS_LIB_IDX] = t1
				t1 = mem64[stack + frame.mv_vals + 8]
				mem64[a0 + LS_SYM_NAME] = t1
				t1 = mem64[stack + frame.mv_vals + 16]
				mem64[a0 + LS_SYM_LEN] = t1
				mem64[a0 + LS_SLOT_SID] = s_once
				mem64[a0 + LS_CT_NAME] = s_alias
				t1 = mem64[s_ctx + PC_MID]
				mem64[a0 + LS_MOD] = t1
				t1 = mem64[s_ctx + PC_FILE]
				mem64[a0 + LS_FILE] = t1
				t1 = mem64[stack + frame.req_line]
				mem64[a0 + LS_LINE] = t1
				t0 += 1
				mem64[state + sapphire.ST_LIB_SLOT_LEN] = t0
				goto .pii_ret
			end
			if s_imp ~= 0 then
				s_once = 1
				t0 = mem64[s_ctx + PC_CUR_REG]
				if t0 >=s 0 then
					addr.near @a2, _m_imp_in_reg
					goto .pii_err_skip
				end
			else
				t0 = mem64[s_ctx + PC_IS_IMP]
				if t0 ~= 0 then
					t1 = mem64[s_ctx + PC_CUR_REG]
					if t1 <s 0 then
						addr.near @a2, _m_imp_placed
						goto .pii_err_skip
					end
				end
			end
			t0 = mem64[s_ctx + PC_POS]
			t0 += 1
			mem64[s_ctx + PC_POS] = t0
			t1 = mem64[s_ctx + PC_NTOKS]
			if t0 >=s t1 then
				goto .pii_bad
			end
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = t0
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if s_imp == 0 then
				if t0 == sapphire.TOK_IDENT then
					a0 = mem64[r0 + sapphire.TK_TEXT]
					addr.near @a1, _kw_once
					invoke sys.strcaseeq
					if r0 == 0 then
						goto .pii_bad
					end
					s_once = 1
					t0 = mem64[s_ctx + PC_POS]
					t0 += 1
					mem64[s_ctx + PC_POS] = t0
					t1 = mem64[s_ctx + PC_NTOKS]
					if t0 >=s t1 then
						goto .pii_bad
					end
					a0 = mem64[s_ctx + PC_TOKS]
					a1 = t0
					invoke lexer.tok_ptr
					t0 = mem64[r0 + sapphire.TK_KIND]
				end
			end
			if t0 ~= sapphire.TOK_STRING then
				goto .pii_bad
			end
			s_rel = mem64[r0 + sapphire.TK_TEXT]
			t0 = mem64[s_ctx + PC_POS]
			t0 += 1
			mem64[s_ctx + PC_POS] = t0

			// Optional `as <alias>`
			t1 = mem64[s_ctx + PC_NTOKS]
			if t0 <s t1 then
				a0 = mem64[s_ctx + PC_TOKS]
				a1 = t0
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 == sapphire.TOK_IDENT then
					a0 = mem64[r0 + sapphire.TK_TEXT]
					addr.near @a1, _kw_as
					invoke sys.strcaseeq
					if r0 ~= 0 then
						t0 = mem64[s_ctx + PC_POS]
						t0 += 1
						t1 = mem64[s_ctx + PC_NTOKS]
						if t0 >=s t1 then
							goto .pii_bad
						end
						a0 = mem64[s_ctx + PC_TOKS]
						a1 = t0
						invoke lexer.tok_ptr
						t0 = mem64[r0 + sapphire.TK_KIND]
						if t0 ~= sapphire.TOK_IDENT then
							goto .pii_bad
						end
						s_alias = mem64[r0 + sapphire.TK_TEXT]
						t0 = mem64[s_ctx + PC_POS]
						t0 += 2
						mem64[s_ctx + PC_POS] = t0
					end
				end
			end

			// Optional `require ^<major>.<minor>[.<patch>]` (import only)
			if s_imp ~= 0 then
				t0 = mem64[s_ctx + PC_POS]
				t1 = mem64[s_ctx + PC_NTOKS]
				if t0 <s t1 then
					a0 = mem64[s_ctx + PC_TOKS]
					a1 = t0
					invoke lexer.tok_ptr
					t0 = mem64[r0 + sapphire.TK_KIND]
					if t0 == sapphire.TOK_IDENT then
						t0 = mem64[r0 + sapphire.TK_LINE]
						mem64[stack + frame.req_line] = t0
						a0 = mem64[r0 + sapphire.TK_TEXT]
						addr.near @a1, _kw_require
						invoke sys.strcaseeq
						if r0 ~= 0 then
							t0 = mem64[s_ctx + PC_POS]
							t0 += 1
							mem64[s_ctx + PC_POS] = t0
							.pii_parse_caret:
							t0 = 0
							mem64[stack + frame.req_ver] = t0
							mem64[stack + frame.req_ver + 8] = t0
							mem64[stack + frame.req_ver + 16] = t0

							// Expect '^'
							t0 = mem64[s_ctx + PC_POS]
							t1 = mem64[s_ctx + PC_NTOKS]
							if t0 >=s t1 then
								addr.near @a2, _m_req_caret
								goto .pii_err_skip
							end
							a0 = mem64[s_ctx + PC_TOKS]
							a1 = t0
							invoke lexer.tok_ptr
							t0 = mem64[r0 + sapphire.TK_KIND]
							if t0 ~= sapphire.TOK_CARET then
								addr.near @a2, _m_req_caret
								goto .pii_err_skip
							end
							t0 = mem64[s_ctx + PC_POS]
							t0 += 1
							mem64[s_ctx + PC_POS] = t0
							t1 = mem64[s_ctx + PC_NTOKS]
							if t0 >=s t1 then
								addr.near @a2, _m_req_ver
								goto .pii_err_skip
							end
							a0 = mem64[s_ctx + PC_TOKS]
							a1 = t0
							invoke lexer.tok_ptr
							t0 = mem64[r0 + sapphire.TK_KIND]
							if t0 == sapphire.TOK_FLOAT then
								a0 = mem64[r0 + sapphire.TK_TEXT]
								if a0 == 0 then
									addr.near @a2, _m_req_ver
									goto .pii_err_skip
								end
								mem64[stack + frame.mv_parts] = a0
								a1 = 0
								repeat
									t0:32 = mem8[a0 + a1]
									if t0:32 == 0 then
										addr.near @a2, _m_req_ver
										goto .pii_err_skip
									end
									if t0:32 == '.' then
										break
									end
									a1 += 1
								until t0:32 == 0
								mem64[stack + frame.mv_parts + 8] = a1
								invoke sys.parse_u16_dec_slice
								if r1 == 0 then
									addr.near @a2, _m_req_ver
									goto .pii_err_skip
								end
								mem64[stack + frame.req_ver] = r0
								a0 = mem64[stack + frame.mv_parts]
								t0 = mem64[stack + frame.mv_parts + 8]
								a0 += t0
								a0 += 1
								mem64[stack + frame.mv_parts] = a0
								invoke sys.strlen
								a1 := r0
								a0 = mem64[stack + frame.mv_parts]
								invoke sys.parse_u16_dec_slice
								if r1 == 0 then
									addr.near @a2, _m_req_ver
									goto .pii_err_skip
								end
								mem64[stack + frame.req_ver + 8] = r0
								t0 = mem64[s_ctx + PC_POS]
								t0 += 1
								mem64[s_ctx + PC_POS] = t0
							elseif t0 == sapphire.TOK_INT then
								t0 = mem64[r0 + sapphire.TK_HI]
								t1 = mem64[r0 + sapphire.TK_LO]
								if t0 ~= 0 then
									addr.near @a2, _m_req_rng
									goto .pii_err_skip
								end
								movi @t0, 65535
								if t1 >u t0 then
									addr.near @a2, _m_req_rng
									goto .pii_err_skip
								end
								mem64[stack + frame.req_ver] = t1
								t0 = mem64[s_ctx + PC_POS]
								t0 += 1
								mem64[s_ctx + PC_POS] = t0
								t1 = mem64[s_ctx + PC_NTOKS]
								if t0 >=s t1 then
									addr.near @a2, _m_req_ver
									goto .pii_err_skip
								end
								a0 = mem64[s_ctx + PC_TOKS]
								a1 = t0
								invoke lexer.tok_ptr
								t0 = mem64[r0 + sapphire.TK_KIND]
								if t0 ~= sapphire.TOK_DOT then
									addr.near @a2, _m_req_ver
									goto .pii_err_skip
								end
								t0 = mem64[s_ctx + PC_POS]
								t0 += 1
								mem64[s_ctx + PC_POS] = t0
								t1 = mem64[s_ctx + PC_NTOKS]
								if t0 >=s t1 then
									addr.near @a2, _m_req_ver
									goto .pii_err_skip
								end
								a0 = mem64[s_ctx + PC_TOKS]
								a1 = t0
								invoke lexer.tok_ptr
								t0 = mem64[r0 + sapphire.TK_KIND]
								if t0 ~= sapphire.TOK_INT then
									addr.near @a2, _m_req_ver
									goto .pii_err_skip
								end
								t0 = mem64[r0 + sapphire.TK_HI]
								t1 = mem64[r0 + sapphire.TK_LO]
								if t0 ~= 0 then
									addr.near @a2, _m_req_rng
									goto .pii_err_skip
								end
								movi @t0, 65535
								if t1 >u t0 then
									addr.near @a2, _m_req_rng
									goto .pii_err_skip
								end
								mem64[stack + frame.req_ver + 8] = t1
								t0 = mem64[s_ctx + PC_POS]
								t0 += 1
								mem64[s_ctx + PC_POS] = t0
							else
								addr.near @a2, _m_req_ver
								goto .pii_err_skip
							end

							// Optional `.<patch>`
							t0 = mem64[s_ctx + PC_POS]
							t1 = mem64[s_ctx + PC_NTOKS]
							if t0 <s t1 then
								a0 = mem64[s_ctx + PC_TOKS]
								a1 = t0
								invoke lexer.tok_ptr
								t0 = mem64[r0 + sapphire.TK_KIND]
								if t0 == sapphire.TOK_DOT then
									t0 = mem64[s_ctx + PC_POS]
									t0 += 1
									mem64[s_ctx + PC_POS] = t0
									t1 = mem64[s_ctx + PC_NTOKS]
									if t0 >=s t1 then
										addr.near @a2, _m_req_pat
										goto .pii_err_skip
									end
									a0 = mem64[s_ctx + PC_TOKS]
									a1 = t0
									invoke lexer.tok_ptr
									t0 = mem64[r0 + sapphire.TK_KIND]
									if t0 ~= sapphire.TOK_INT then
										addr.near @a2, _m_req_pat
										goto .pii_err_skip
									end
									t0 = mem64[r0 + sapphire.TK_HI]
									t1 = mem64[r0 + sapphire.TK_LO]
									if t0 ~= 0 then
										addr.near @a2, _m_req_rng
										goto .pii_err_skip
									end
									movi @t0, 65535
									if t1 >u t0 then
										addr.near @a2, _m_req_rng
										goto .pii_err_skip
									end
									mem64[stack + frame.req_ver + 16] = t1
									t0 = mem64[s_ctx + PC_POS]
									t0 += 1
									mem64[s_ctx + PC_POS] = t0
								end
							end
							if s_imp == 5 then
								a0 = mem64[s_ctx + PC_TOKS]
								a1 = mem64[s_ctx + PC_NTOKS]
								a2 = s_ctx
								a2 += PC_POS
								a3 = mem64[s_ctx + PC_FILE]
								invoke expect_eol

								// Grow ST_LIB_IMPS if needed (LI_SIZE = 48)
								t0 = mem64[state + sapphire.ST_LIB_IMP_LEN]
								t1 = mem64[state + sapphire.ST_LIB_IMP_CAP]
								if t0 >=u t1 then
									if t1 == 0 then
										t1 = 16
									else
										t1 <<= 1
									end
									mem64[state + sapphire.ST_LIB_IMP_CAP] = t1
									a0 = t1
									a1 = LI_SIZE
									a0 *= a1
									invoke sys.alloc
									a1 = mem64[state + sapphire.ST_LIB_IMPS]
									a2 = mem64[state + sapphire.ST_LIB_IMP_LEN]
									t1 = LI_SIZE
									a2 *= t1
									t0 = 0
									while t0 <u a2 do
										t1 = mem64[a1 + t0]
										mem64[r0 + t0] = t1
										t0 += 8
									end
									mem64[state + sapphire.ST_LIB_IMPS] = r0
								end

								t0 = mem64[state + sapphire.ST_LIB_IMP_LEN]
								t1 = t0
								a0 = LI_SIZE
								t1 *= a0
								a0 = mem64[state + sapphire.ST_LIB_IMPS]
								a0 += t1
								t1 = mem64[s_ctx + PC_MID]
								mem64[a0 + LI_MOD] = t1
								mem64[a0 + LI_ID] = s_rel
								t1 = mem64[stack + frame.mv_vals]
								mem64[a0 + LI_LEN] = t1
								mem64[a0 + LI_ALIAS] = s_alias
								// Pack wire SemVer u64: major | (minor << 16) | (patch << 32)
								a1 = mem64[stack + frame.req_ver]
								t1 = mem64[stack + frame.req_ver + 8]
								t1 <<= 16
								a1 |= t1
								t1 = mem64[stack + frame.req_ver + 16]
								t1 <<= 32
								a1 |= t1
								mem64[a0 + LI_REQ_VER] = a1
								t1 = mem64[s_ctx + PC_KW_TOK]
								t1 = mem64[t1 + sapphire.TK_LINE]
								mem64[a0 + LI_LINE] = t1
								t0 += 1
								mem64[state + sapphire.ST_LIB_IMP_LEN] = t0
								goto .pii_ret
							end
							t0 = 1
							mem64[stack + frame.has_req] = t0
						end
					end
				end
			end

			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_NTOKS]
			a2 = s_ctx
			a2 += PC_POS
			a3 = mem64[s_ctx + PC_FILE]
			invoke expect_eol

			if s_imp == 0 then
				invoke mark_org_blocked
			end
			t0 = mem64[s_ctx + PC_KW_TOK]
			t0 = mem64[t0 + sapphire.TK_LINE]
			mem64[state + sapphire.ST_CUR_IMPORT_LINE] = t0
			a0 = mem64[s_ctx + PC_FILE]
			a1 = s_rel
			invoke core_decl.resolve_inc_path
			mem64[state + sapphire.ST_INC_LOGICAL] = r1
			mem64[stack + frame.pia + PIA_PATH] = r0
			t0 = mem64[s_ctx + PC_FILE]
			mem64[stack + frame.pia + PIA_INC_FILE] = t0
			t0 = mem64[s_ctx + PC_KW_TOK]
			t0 = mem64[t0 + sapphire.TK_LINE]
			mem64[stack + frame.pia + PIA_INC_LINE] = t0
			t0 = mem64[s_ctx + PC_BITS]
			mem64[stack + frame.pia + PIA_BITS] = t0
			t0 = 0
			mem64[stack + frame.pia + PIA_IS_ROOT] = t0
			mem64[stack + frame.pia + PIA_ALIAS] = s_alias
			mem64[stack + frame.pia + PIA_IS_ONCE] = s_once
			mem64[stack + frame.pia + PIA_IS_IMP] = s_imp
			t0 = mem64[s_ctx + PC_MID]
			mem64[state + sapphire.ST_CUR_MOD] = t0
			addr_stack @a0, frame.pia
			invoke parse_include_ex
			if r0 ~= 0 then
				t0 = mem64[stack + frame.has_req]
				if t0 ~= 0 then
					a0 = r1
					if a0 >=s 0 then
						invoke mod_ptr
						s_once = r0
						t1 = mem64[s_once + sapphire.MOD_FLAGS]
						t0 := t1
						t0 &= sapphire.MODF_HAS_VER
						if t0 == 0 then
							goto .pii_ver_err
						end
						a0 := t1
						a0 >>= 16
						a0 &= 0xffff
						a1 := t1
						a1 >>= 32
						a1 &= 0xffff
						a2 := t1
						a2 >>= 48
						a2 &= 0xffff
						addr_stack @t0, frame.req_ver
						a3 = mem64[t0]
						a4 = mem64[t0 + 8]
						a5 = mem64[t0 + 16]
						invoke sys.semver_caret_matches
						if r0 == 0 then
							.pii_ver_err:
							addr_stack @a0, frame.err_buf
							a1 = s_rel
							a2 = s_once
							addr_stack @a3, frame.req_ver
							invoke sys.format_semver_err
							a0 = mem64[s_ctx + PC_FILE]
							a1 = mem64[stack + frame.req_line]
							addr_stack @a2, frame.err_buf
							invoke sys.diag_err
						end
					end
				end
			end
			goto .pii_ret

			.pii_bad:
			if s_imp ~= 0 then
				addr.near @a2, _m_imp_str
			else
				addr.near @a2, _m_inc_str
			end
			.pii_err_skip:
			a0 = mem64[s_ctx + PC_FILE]
			t0 = mem64[s_ctx + PC_KW_TOK]
			a1 = mem64[t0 + sapphire.TK_LINE]
			invoke sys.diag_err
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_NTOKS]
			a2 = s_ctx
			a2 += PC_POS
			invoke skip_eol
			.pii_ret:
		end
		ret
	end

// dir_region(ctx)
dir_region:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_ctx @ abi.s0, s_rname @ abi.s1, s_rid @ abi.s2, s_reg @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(p_ptr: u64, p_len: u64, reqs: u64, al: u64, has_a: u64, e_a: u64, a_ex: u64), align 16
			s_ctx = a0
			t0 = mem64[s_ctx + PC_CUR_REG]
			if t0 >=s 0 then
				addr.near @a2, _m_reg_nest
				goto .prg_err_skip
			end
			t0 = mem64[s_ctx + PC_POS]
			t0 += 1
			mem64[s_ctx + PC_POS] = t0
			t1 = mem64[s_ctx + PC_NTOKS]
			if t0 >=s t1 then
				addr.near @a2, _m_reg_name
				goto .prg_err_skip
			end
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = t0
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				addr.near @a2, _m_reg_name
				goto .prg_err_skip
			end
			s_rname = mem64[r0 + sapphire.TK_TEXT]
			t0 = mem64[s_ctx + PC_POS]
			t0 += 1
			mem64[s_ctx + PC_POS] = t0
			a0 = s_rname
			invoke is_reserved
			if r0 ~= 0 then
				addr.near @a2, _m_reg_name
				goto .prg_err_skip
			end
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_NTOKS]
			a2 = s_ctx
			a2 += PC_POS
			a3 = mem64[s_ctx + PC_FILE]
			invoke core_decl.parse_region_params
			mem64[stack + frame.p_ptr] = r0
			mem64[stack + frame.p_len] = r1

			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_NTOKS]
			a2 = s_ctx
			a2 += PC_POS
			a3 = mem64[s_ctx + PC_FILE]
			a4 = mem64[s_ctx + PC_MID]
			a5 = mem64[s_ctx + PC_SCOPE]
			invoke core_decl.parse_region_attrs
			if r0 == 0 then
				goto .prg_skip
			end
			mem64[stack + frame.reqs] = a1
			mem64[stack + frame.al] = a2
			mem64[stack + frame.has_a] = a3
			mem64[stack + frame.e_a] = a4
			mem64[stack + frame.a_ex] = a5

			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_NTOKS]
			a2 = s_ctx
			a2 += PC_POS
			a3 = mem64[s_ctx + PC_FILE]
			invoke expect_eol

			a0 = mem64[s_ctx + PC_MID]
			a1 = s_rname
			invoke core_decl.find_or_create_region
			s_rid = r0
			a0 := r0
			invoke reg_ptr
			s_reg = r0
			t0 = mem64[stack + frame.a_ex]
			mem64[s_reg + sapphire.RG_ADDR_EXPR] = t0
			t0 = mem64[s_ctx + PC_MID]
			mem64[s_reg + sapphire.RG_ADDR_MOD] = t0
			t0 = mem64[s_ctx + PC_SCOPE]
			mem64[s_reg + sapphire.RG_ADDR_SCOPE] = t0
			t0 = mem64[stack + frame.p_ptr]
			mem64[s_reg + sapphire.RG_PARAMS] = t0
			t0 = mem64[stack + frame.p_len]
			mem64[s_reg + sapphire.RG_PARAM_LEN] = t0

			t0 = mem64[s_ctx + PC_IS_IMP]
			if t0 ~= 0 then
				mem64[s_reg + sapphire.RG_FROM_IMP] = t0
			end
			t0 = mem64[s_reg + sapphire.RG_EMITTED]
			if t0 ~= 0 then
				addr.near @a2, _m_reg_reopen
				goto .prg_diag
			end
			t0 = mem64[stack + frame.has_a]
			if t0 ~= 0 then
				t0 = mem64[s_reg + sapphire.RG_HAS_ATTRS]
				if t0 ~= 0 then
					t0 = mem64[s_reg + sapphire.RG_REQS]
					t1 = mem64[stack + frame.reqs]
					if t0 ~= t1 then
						addr.near @a2, _m_reg_conf
						goto .prg_diag
					end
					t0 = mem64[s_reg + sapphire.RG_ALIGN]
					t1 = mem64[stack + frame.al]
					if t0 ~= t1 then
						addr.near @a2, _m_reg_conf
						goto .prg_diag
					end
					t0 = mem64[s_reg + sapphire.RG_ATTRS]
					t1 = mem64[stack + frame.e_a]
					if t0 ~= t1 then
						addr.near @a2, _m_reg_conf
						goto .prg_diag
					end
				else
					t0 = mem64[stack + frame.reqs]
					mem64[s_reg + sapphire.RG_REQS] = t0
					t0 = mem64[stack + frame.al]
					mem64[s_reg + sapphire.RG_ALIGN] = t0
					t0 = mem64[stack + frame.e_a]
					mem64[s_reg + sapphire.RG_ATTRS] = t0
					t0 = 1
					mem64[s_reg + sapphire.RG_HAS_ATTRS] = t0
				end
			end
			mem64[s_ctx + PC_CUR_REG] = s_rid
			mem64[state + sapphire.ST_ACT_REG] = s_rid
			t0 = mem64[s_ctx + PC_COND_LEN]
			mem64[s_ctx + PC_REG_CDEPTH] = t0
			t0 = mem64[s_ctx + PC_KW_TOK]
			t0 = mem64[t0 + sapphire.TK_LINE]
			mem64[s_ctx + PC_REG_LINE] = t0
			t0 = -1
			mem64[s_ctx + PC_SCOPE] = t0
			goto .prg_ret

			.prg_diag:
			a0 = mem64[s_ctx + PC_FILE]
			t0 = mem64[s_ctx + PC_KW_TOK]
			a1 = mem64[t0 + sapphire.TK_LINE]
			invoke sys.diag_err
			goto .prg_ret
			.prg_err_skip:
			a0 = mem64[s_ctx + PC_FILE]
			t0 = mem64[s_ctx + PC_KW_TOK]
			a1 = mem64[t0 + sapphire.TK_LINE]
			invoke sys.diag_err
			.prg_skip:
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_NTOKS]
			a2 = s_ctx
			a2 += PC_POS
			invoke skip_eol
			.prg_ret:
		end
		ret
	end

// dir_emit(ctx, allow_dup)
dir_emit:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_ctx @ abi.s0, s_name @ abi.s1, s_tmod @ abi.s2, s_rid @ abi.s3, s_sv @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(eaa: u8[96], brpa: u8[56], allow_dup: u64, plan_nm: u64), align 16
			s_ctx = a0
			mem64[stack + frame.allow_dup] = a1
			t0 = mem64[s_ctx + PC_IS_IMP]
			t1 = mem64[state + sapphire.ST_OUT_FMT]
			t0 |= t1
			if t0 ~= 0 then
				t1 = mem64[s_ctx + PC_CUR_REG]
				if t1 <s 0 then
					addr.near @a2, _m_imp_placed
					goto .pem_err_skip
				end
			end
			t0 = mem64[s_ctx + PC_POS]
			t0 += 1
			mem64[s_ctx + PC_POS] = t0
			t1 = mem64[s_ctx + PC_NTOKS]
			if t0 >=s t1 then
				addr.near @a2, _m_emit_syn
				goto .pem_err_skip
			end
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = t0
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				addr.near @a2, _m_emit_syn
				goto .pem_err_skip
			end
			s_name = mem64[r0 + sapphire.TK_TEXT]
			mem64[stack + frame.plan_nm] = s_name
			s_tmod = mem64[s_ctx + PC_MID]
			t0 = mem64[s_ctx + PC_POS]
			t0 += 1
			mem64[s_ctx + PC_POS] = t0

			// Optional `.region`
			t1 = t0
			t1 += 1
			a0 = mem64[s_ctx + PC_NTOKS]
			if t1 <s a0 then
				a0 = mem64[s_ctx + PC_TOKS]
				a1 = t0
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 == sapphire.TOK_DOT then
					a0 = mem64[s_ctx + PC_TOKS]
					a1 = mem64[s_ctx + PC_POS]
					a1 += 1
					invoke lexer.tok_ptr
					t0 = mem64[r0 + sapphire.TK_KIND]
					if t0 ~= sapphire.TOK_IDENT then
						addr.near @a2, _m_emit_syn
						goto .pem_err_skip
					end
					s_sv = mem64[r0 + sapphire.TK_TEXT]
					t0 = mem64[s_ctx + PC_POS]
					t0 += 2
					mem64[s_ctx + PC_POS] = t0
					a0 = mem64[s_ctx + PC_MID]
					a1 = s_name
					invoke find_mod_in_scope
					s_name = s_sv
					s_tmod = r0
					if s_tmod <s 0 then
						// Try a named link plan (`emit image.text`)
						a0 = mem64[stack + frame.plan_nm]
						invoke linkplan.find_plan
						if r0 <s 0 then
							addr.near @a2, _m_emit_mod
							goto .pem_err_skip
						end
						t0 = mem64[s_ctx + PC_CUR_REG]
						if t0 >=s 0 then
							addr.near @a2, _m_emit_plan_top
							goto .pem_diag
						end
						a0 = mem64[s_ctx + PC_TOKS]
						a1 = mem64[s_ctx + PC_NTOKS]
						a2 = s_ctx
						a2 += PC_POS
						a3 = mem64[s_ctx + PC_FILE]
						invoke expect_eol
						a0 = mem64[stack + frame.plan_nm]
						a1 = s_name
						a2 = mem64[s_ctx + PC_FILE]
						t0 = mem64[s_ctx + PC_KW_TOK]
						a3 = mem64[t0 + sapphire.TK_LINE]
						invoke linkplan.emit_plan_section
						if r0 ~= 0 then
							goto .pem_ret
						end
						addr.near @a2, _m_emit_mod
						goto .pem_err_skip
					end
				end
			end

			// Check if followed by `as` -> shader emission
			t0 = mem64[s_ctx + PC_POS]
			t1 = mem64[s_ctx + PC_NTOKS]
			if t0 <s t1 then
				a0 = mem64[s_ctx + PC_TOKS]
				a1 = t0
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 == sapphire.TOK_IDENT then
					a0 = mem64[r0 + sapphire.TK_TEXT]
					addr.near @a1, _kw_as
					invoke sys.strcaseeq
					if r0 ~= 0 then
						t0 = mem64[s_ctx + PC_MID]
						mem64[stack + frame.eaa + shdr.EAA_MID] = t0
						t0 = mem64[s_ctx + PC_SCOPE]
						mem64[stack + frame.eaa + shdr.EAA_SCOPE] = t0
						t0 = mem64[s_ctx + PC_BITS]
						mem64[stack + frame.eaa + shdr.EAA_BITS] = t0
						mem64[stack + frame.eaa + shdr.EAA_TARGET_MOD] = s_tmod
						mem64[stack + frame.eaa + shdr.EAA_SH_NAME] = s_name
						t0 = mem64[s_ctx + PC_TOKS]
						mem64[stack + frame.eaa + shdr.EAA_TOKS] = t0
						t0 = mem64[s_ctx + PC_NTOKS]
						mem64[stack + frame.eaa + shdr.EAA_NTOKS] = t0
						t0 = s_ctx
						t0 += PC_POS
						mem64[stack + frame.eaa + shdr.EAA_POS_PTR] = t0
						t0 = mem64[s_ctx + PC_FILE]
						mem64[stack + frame.eaa + shdr.EAA_FILE] = t0
						t0 = mem64[s_ctx + PC_KW_TOK]
						t0 = mem64[t0 + sapphire.TK_LINE]
						mem64[stack + frame.eaa + shdr.EAA_LINE] = t0
						t0 = mem64[s_ctx + PC_STMT_LBL]
						mem64[stack + frame.eaa + shdr.EAA_PREV_LBL] = t0
						t0 = mem64[s_ctx + PC_CUR_REG]
						mem64[stack + frame.eaa + shdr.EAA_CUR_REGION] = t0
						addr_stack @a0, frame.eaa
						invoke shdr.emit_as
						goto .pem_ret
					end
				end
			end

			// Region emission
			a0 = s_tmod
			a1 = s_name
			invoke core_decl.find_region
			if r0 <s 0 then
				addr.near @a2, _m_emit_reg
				goto .pem_diag
			end
			s_rid = r0
			a0 = s_rid
			invoke reg_ptr
			t0 = mem64[r0 + sapphire.RG_EMITTED]
			t1 = mem64[r0 + sapphire.RG_PARAM_LEN]
			if t0 ~= 0 then
				if t1 ~= 0 then
					addr.near @a2, _m_emit_dup
					goto .pem_err_skip
				end
			end
			t0 = mem64[s_ctx + PC_TOKS]
			mem64[stack + frame.brpa + core_decl.BRPA_TOKS] = t0
			t0 = mem64[s_ctx + PC_NTOKS]
			mem64[stack + frame.brpa + core_decl.BRPA_NTOKS] = t0
			t0 = s_ctx
			t0 += PC_POS
			mem64[stack + frame.brpa + core_decl.BRPA_POS_PTR] = t0
			t0 = mem64[s_ctx + PC_FILE]
			mem64[stack + frame.brpa + core_decl.BRPA_FILE] = t0
			mem64[stack + frame.brpa + core_decl.BRPA_RID] = s_rid
			t0 = mem64[s_ctx + PC_MID]
			mem64[stack + frame.brpa + core_decl.BRPA_MOD] = t0
			t0 = mem64[s_ctx + PC_SCOPE]
			mem64[stack + frame.brpa + core_decl.BRPA_SCOPE] = t0
			addr_stack @a0, frame.brpa
			invoke core_decl.bind_region_params
			if r0 == 0 then
				goto .pem_skip
			end
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_NTOKS]
			a2 = s_ctx
			a2 += PC_POS
			a3 = mem64[s_ctx + PC_FILE]
			invoke expect_eol

			t0 = mem64[s_ctx + PC_CUR_REG]
			if s_rid == t0 then
				addr.near @a2, _m_emit_self
				goto .pem_diag
			end
			a0 = s_rid
			invoke reg_ptr
			t0 = mem64[r0 + sapphire.RG_ATTRS]
			t0 &= sapphire.REG_ATTR_ADDRESS
			if t0 ~= 0 then
				addr.near @a2, _m_emit_addr
				goto .pem_diag
			end
			// Library declarations and link plans use these bits as metadata.
			// A direct local flat emit still cannot request ELF permissions.
			t0 = mem64[state + sapphire.ST_OUT_FMT]
			if t0 ~= sapphire.FMT_RAW then
				goto .pem_placement
			end
			t0 = mem64[r0 + sapphire.RG_MOD]
			if t0 ~= 0 then
				goto .pem_placement
			end
			t0 = mem64[s_ctx + PC_CUR_REG]
			if t0 <s 0 then
				t0 = mem64[r0 + sapphire.RG_ATTRS]
				t0 &= sapphire.REG_ATTR_ALLOC | sapphire.REG_ATTR_WRITE | sapphire.REG_ATTR_EXEC
				if t0 ~= 0 then
					addr.near @a2, _m_emit_elf
					goto .pem_diag
				end
			end
			.pem_placement:
			t0 = mem64[r0 + sapphire.RG_EMITTED]
			t1 = mem64[r0 + sapphire.RG_PARAM_LEN]
			if t0 ~= 0 then
				if t1 ~= 0 then
					addr.near @a2, _m_emit_dup
					goto .pem_diag
				end
				// Allow idempotent emit inside library regions (composed facades) or via explicit emit_once;
				// keep bare top-level duplicate `emit` (and `emit` inside `address=` regions) strict.
				t0 = mem64[s_ctx + PC_CUR_REG]
				if t0 <s 0 then
					t0 = mem64[stack + frame.allow_dup]
					if t0 == 0 then
						addr.near @a2, _m_emit_dup
						goto .pem_diag
					end
				else
					a0 = t0
					invoke reg_ptr
					t0 = mem64[r0 + sapphire.RG_ATTRS]
					t0 &= sapphire.REG_ATTR_ADDRESS
					if t0 ~= 0 then
						addr.near @a2, _m_emit_dup
						goto .pem_diag
					end
				end
				goto .pem_ret
			end
			// Defer parameterless region emits inside any region definition until the
			// enclosing region itself is emitted (either via emit_region_into_current or
			// core_decl.expand_region_emits for auto-emitted obj/exe root sections), so
			// shared std/ dependencies are never stolen by imported-but-unemitted facades.
			if t1 == 0 then
				t0 = mem64[s_ctx + PC_CUR_REG]
				if t0 >=s 0 then
					invoke mark_org_blocked
					a0 = sapphire.STMT_EMIT_REG
					a1 = mem64[s_ctx + PC_FILE]
					t0 = mem64[s_ctx + PC_KW_TOK]
					a2 = mem64[t0 + sapphire.TK_LINE]
					a3 = mem64[s_ctx + PC_MID]
					a4 = mem64[s_ctx + PC_SCOPE]
					a5 = mem64[s_ctx + PC_BITS]
					invoke add_stmt
					mem64[r0 + sapphire.SN_ARG1] = s_rid
					goto .pem_ret
				end
			end
			a3 = mem64[r0 + sapphire.RG_NAME]
			if t1 ~= 0 then
				a0 = debug_info.EXP_REGION_PARAM
			else
				a0 = debug_info.EXP_REGION_EMIT
			end
			a1 = mem64[s_ctx + PC_FILE]
			t0 = mem64[s_ctx + PC_KW_TOK]
			a2 = mem64[t0 + sapphire.TK_LINE]
			a4 = s_rid
			invoke debug_info.push_exp
			s_sv = r0
			a0 = s_rid
			invoke core_decl.emit_region_into_current
			a0 = s_sv
			invoke debug_info.pop_exp
			goto .pem_ret

			.pem_diag:
			a0 = mem64[s_ctx + PC_FILE]
			t0 = mem64[s_ctx + PC_KW_TOK]
			a1 = mem64[t0 + sapphire.TK_LINE]
			invoke sys.diag_err
			goto .pem_ret
			.pem_err_skip:
			a0 = mem64[s_ctx + PC_FILE]
			t0 = mem64[s_ctx + PC_KW_TOK]
			a1 = mem64[t0 + sapphire.TK_LINE]
			invoke sys.diag_err
			.pem_skip:
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_NTOKS]
			a2 = s_ctx
			a2 += PC_POS
			invoke skip_eol
			.pem_ret:
		end
		ret
	end

// dir_link(ctx) — `link <mod>.<sym>[, ...] as <image>` (#329)
dir_link:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_ctx @ abi.s0
		frame save abi.lr, abi.s0, locals(file: u64, line: u64, pos: u64, as_pos: i64, eol: u64, build_scan: u64, plan_idx: u64, mod_idx: u64, sym_name: u64, mod_name: u64, plan_name: u64, tokp: u64, kind: u64), align 16
			s_ctx = a0
			t0 = mem64[s_ctx + PC_FILE]
			mem64[stack + frame.file] = t0
			t0 = mem64[s_ctx + PC_KW_TOK]
			t0 = mem64[t0 + sapphire.TK_LINE]
			mem64[stack + frame.line] = t0
			t0 = mem64[s_ctx + PC_CUR_REG]
			if t0 >=s 0 then
				addr.near @a2, _m_link_reg
				goto .dl_diag_skip
			end
			t0 = mem64[s_ctx + PC_POS]
			t0 += 1
			mem64[stack + frame.pos] = t0
			t0 = mem64[s_ctx + PC_NTOKS]
			mem64[stack + frame.eol] = t0
			t0 = -1
			mem64[stack + frame.as_pos] = t0
			t0 = mem64[stack + frame.pos]
			mem64[stack + frame.build_scan] = t0
			.dl_find_as:
			t0 = mem64[stack + frame.build_scan]
			t1 = mem64[stack + frame.eol]
			if t0 >=s t1 then
				goto .dl_syn
			end
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = t0
			invoke lexer.tok_ptr
			mem64[stack + frame.tokp] = r0
			t0 = mem64[r0 + sapphire.TK_KIND]
			mem64[stack + frame.kind] = t0
			if t0 == sapphire.TOK_NEWLINE then
				goto .dl_syn
			end
			if t0 == sapphire.TOK_EOF then
				goto .dl_syn
			end
			if t0 == sapphire.TOK_IDENT then
				a0 = mem64[r0 + sapphire.TK_TEXT]
				addr.near @a1, _kw_as
				invoke sys.strcaseeq
				if r0 ~= 0 then
					t0 = mem64[stack + frame.build_scan]
					mem64[stack + frame.as_pos] = t0
					goto .dl_as_found
				end
			end
			t0 = mem64[stack + frame.build_scan]
			t0 += 1
			mem64[stack + frame.build_scan] = t0
			goto .dl_find_as
			.dl_as_found:
			t0 = mem64[stack + frame.as_pos]
			t1 = mem64[stack + frame.pos]
			if t0 == t1 then
				goto .dl_syn
			end
			t0 += 1
			t1 = mem64[stack + frame.eol]
			if t0 >=s t1 then
				goto .dl_syn
			end
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = t0
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .dl_syn
			end
			t0 = mem64[r0 + sapphire.TK_TEXT]
			mem64[stack + frame.plan_name] = t0
			a0 = mem64[s_ctx + PC_MID]
			a1 := t0
			invoke find_mod_in_scope
			if r0 >=s 0 then
				addr.near @a2, _m_link_name
				goto .dl_diag_skip
			end
			a0 = mem64[stack + frame.plan_name]
			a1 = mem64[stack + frame.file]
			a2 = mem64[stack + frame.line]
			invoke linkplan.get_or_create_plan
			mem64[stack + frame.plan_idx] = r0
			// Parse roots between pos and as_pos
			t0 = mem64[stack + frame.pos]
			mem64[stack + frame.build_scan] = t0
			.dl_root_loop:
			t0 = mem64[stack + frame.build_scan]
			t1 = mem64[stack + frame.as_pos]
			if t0 >=s t1 then
				goto .dl_roots_done
			end
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = t0
			invoke lexer.tok_ptr
			mem64[stack + frame.tokp] = r0
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .dl_syn
			end
			t0 = mem64[r0 + sapphire.TK_TEXT]
			mem64[stack + frame.mod_name] = t0
			mem64[stack + frame.sym_name] = t0
			t0 = mem64[s_ctx + PC_MID]
			mem64[stack + frame.mod_idx] = t0
			t0 = mem64[stack + frame.build_scan]
			t0 += 1
			mem64[stack + frame.build_scan] = t0
			t1 = mem64[stack + frame.as_pos]
			if t0 <s t1 then
				a0 = mem64[s_ctx + PC_TOKS]
				a1 = t0
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 == sapphire.TOK_DOT then
					t0 = mem64[stack + frame.build_scan]
					t0 += 1
					mem64[stack + frame.build_scan] = t0
					t1 = mem64[stack + frame.as_pos]
					if t0 >=s t1 then
						goto .dl_syn
					end
					a0 = mem64[s_ctx + PC_TOKS]
					a1 = t0
					invoke lexer.tok_ptr
					t0 = mem64[r0 + sapphire.TK_KIND]
					if t0 ~= sapphire.TOK_IDENT then
						goto .dl_syn
					end
					t0 = mem64[r0 + sapphire.TK_TEXT]
					mem64[stack + frame.sym_name] = t0
					t0 = mem64[stack + frame.build_scan]
					t0 += 1
					mem64[stack + frame.build_scan] = t0
					a0 = mem64[s_ctx + PC_MID]
					a1 = mem64[stack + frame.mod_name]
					invoke find_mod_in_scope
					if r0 <s 0 then
						addr.near @a2, _m_link_mod
						goto .dl_diag_skip
					end
					mem64[stack + frame.mod_idx] = r0
				end
			end
			a0 = mem64[stack + frame.plan_idx]
			a1 = mem64[stack + frame.mod_idx]
			a2 = mem64[stack + frame.sym_name]
			a3 = mem64[stack + frame.file]
			a4 = mem64[stack + frame.line]
			invoke linkplan.add_plan_root
			if r0 == 0 then
				addr.near @a2, _m_link_root
				goto .dl_diag_skip
			end
			t0 = mem64[stack + frame.build_scan]
			t1 = mem64[stack + frame.as_pos]
			if t0 <s t1 then
				a0 = mem64[s_ctx + PC_TOKS]
				a1 = t0
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 ~= sapphire.TOK_COMMA then
					goto .dl_syn
				end
				t0 = mem64[stack + frame.build_scan]
				t0 += 1
				mem64[stack + frame.build_scan] = t0
				t1 = mem64[stack + frame.as_pos]
				if t0 >=s t1 then
					goto .dl_syn
				end
			end
			goto .dl_root_loop
			.dl_roots_done:
			t0 = mem64[stack + frame.as_pos]
			t0 += 2
			mem64[s_ctx + PC_POS] = t0
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_NTOKS]
			a2 = s_ctx
			a2 += PC_POS
			a3 = mem64[stack + frame.file]
			invoke expect_eol
			goto .dl_ret
			.dl_syn:
			addr.near @a2, _m_link_syn
			.dl_diag_skip:
			a0 = mem64[stack + frame.file]
			a1 = mem64[stack + frame.line]
			invoke sys.diag_err
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_NTOKS]
			a2 = s_ctx
			a2 += PC_POS
			invoke skip_eol
			.dl_ret:
		end
		ret
	end

// dir_assert(ctx)
dir_assert:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_ctx @ abi.s0, s_lhs @ abi.s1, s_op @ abi.s2, s_rhs @ abi.s3, s_tmp @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(raa: u8[64]), align 16
			s_ctx = a0
			t0 = mem64[s_ctx + PC_POS]
			t0 += 1
			mem64[s_ctx + PC_POS] = t0
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_NTOKS]
			a2 = s_ctx
			a2 += PC_POS
			a3 = mem64[s_ctx + PC_FILE]
			invoke expr.parse
			if r0 == 0 then
				a0 = mem64[s_ctx + PC_TOKS]
				a1 = mem64[s_ctx + PC_NTOKS]
				a2 = s_ctx
				a2 += PC_POS
				invoke skip_eol
				goto .pas_ret
			end
			s_lhs = r0
			s_op = 0
			s_rhs = 0
			t0 = mem64[s_ctx + PC_POS]
			t1 = mem64[s_ctx + PC_NTOKS]
			if t0 <s t1 then
				a0 = mem64[s_ctx + PC_TOKS]
				a1 = t0
				invoke lexer.tok_ptr
				s_tmp = mem64[r0 + sapphire.TK_KIND]
				a0 = s_tmp
				invoke core_decl.is_cmp_op
				if r0 ~= 0 then
					s_op = s_tmp
					t0 = mem64[s_ctx + PC_POS]
					t0 += 1
					mem64[s_ctx + PC_POS] = t0
					a0 = mem64[s_ctx + PC_TOKS]
					a1 = mem64[s_ctx + PC_NTOKS]
					a2 = s_ctx
					a2 += PC_POS
					a3 = mem64[s_ctx + PC_FILE]
					invoke expr.parse
					if r0 == 0 then
						a0 = mem64[s_ctx + PC_TOKS]
						a1 = mem64[s_ctx + PC_NTOKS]
						a2 = s_ctx
						a2 += PC_POS
						invoke skip_eol
						goto .pas_ret
					end
					s_rhs = r0
				end
			end
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_NTOKS]
			a2 = s_ctx
			a2 += PC_POS
			a3 = mem64[s_ctx + PC_FILE]
			invoke expect_eol
			t0 = 0
			t1 = mem64[s_ctx + PC_IS_IMP]
			if t1 ~= 0 then
				t1 = mem64[s_ctx + PC_CUR_REG]
				if t1 <s 0 then
					t0 = 1
				end
			end
			mem64[stack + frame.raa + core_decl.RAA_NO_DOLLAR] = t0
			t0 = mem64[s_ctx + PC_MID]
			mem64[stack + frame.raa + core_decl.RAA_MOD] = t0
			t0 = mem64[s_ctx + PC_SCOPE]
			mem64[stack + frame.raa + core_decl.RAA_SCOPE] = t0
			mem64[stack + frame.raa + core_decl.RAA_LHS] = s_lhs
			mem64[stack + frame.raa + core_decl.RAA_OP] = s_op
			mem64[stack + frame.raa + core_decl.RAA_RHS] = s_rhs
			t0 = mem64[s_ctx + PC_KW_TOK]
			t0 = mem64[t0 + sapphire.TK_LINE]
			mem64[stack + frame.raa + core_decl.RAA_LINE] = t0
			t0 = mem64[s_ctx + PC_FILE]
			mem64[stack + frame.raa + core_decl.RAA_FILE] = t0
			addr_stack @a0, frame.raa
			invoke core_decl.record_assert
			.pas_ret:
		end
		ret
	end

// dir_alias(ctx)
dir_alias:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_ctx @ abi.s0, s_name @ abi.s1, s_line @ abi.s2, s_tsym @ abi.s3, s_tmod @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_ctx = a0
			t0 = mem64[s_ctx + PC_POS]
			t0 += 1
			mem64[s_ctx + PC_POS] = t0
			t1 = mem64[s_ctx + PC_NTOKS]
			if t0 >=s t1 then
				goto .pal_bad_syn
			end
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = t0
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .pal_bad_syn
			end
			s_name = mem64[r0 + sapphire.TK_TEXT]
			s_line = mem64[r0 + sapphire.TK_LINE]
			t0 = mem64[s_ctx + PC_POS]
			t0 += 1
			mem64[s_ctx + PC_POS] = t0

			a0 = s_name
			invoke is_reserved
			if r0 ~= 0 then
				a0 = mem64[s_ctx + PC_FILE]
				a1 = s_line
				addr.near @a2, _m_res_name
				invoke sys.diag_err
				goto .pal_skip
			end
			a0 = mem64[s_ctx + PC_MID]
			a1 = s_name
			invoke find_ordinary_sym
			if r0 >=s 0 then
				a0 = mem64[s_ctx + PC_FILE]
				a1 = s_line
				addr.near @a2, _m_dup_name
				invoke sys.diag_err
				goto .pal_skip
			end

			// Expect '='
			t0 = mem64[s_ctx + PC_POS]
			t1 = mem64[s_ctx + PC_NTOKS]
			if t0 >=s t1 then
				goto .pal_bad_syn
			end
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = t0
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_EQ then
				goto .pal_bad_syn
			end
			t0 = mem64[s_ctx + PC_POS]
			t0 += 1
			mem64[s_ctx + PC_POS] = t0
			t1 = mem64[s_ctx + PC_NTOKS]
			if t0 >=s t1 then
				goto .pal_bad_syn
			end
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = t0
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .pal_bad_syn
			end
			s_tsym = mem64[r0 + sapphire.TK_TEXT]
			t0 = mem64[s_ctx + PC_POS]
			t0 += 1
			mem64[s_ctx + PC_POS] = t0
			s_tmod = 0
			t1 = mem64[s_ctx + PC_NTOKS]
			if t0 <s t1 then
				a0 = mem64[s_ctx + PC_TOKS]
				a1 = t0
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 == sapphire.TOK_DOT then
					t0 = mem64[s_ctx + PC_POS]
					t0 += 1
					mem64[s_ctx + PC_POS] = t0
					t1 = mem64[s_ctx + PC_NTOKS]
					if t0 >=s t1 then
						goto .pal_bad_syn
					end
					s_tmod = s_tsym
					a0 = mem64[s_ctx + PC_TOKS]
					a1 = t0
					invoke lexer.tok_ptr
					t0 = mem64[r0 + sapphire.TK_KIND]
					if t0 ~= sapphire.TOK_IDENT then
						goto .pal_bad_syn
					end
					s_tsym = mem64[r0 + sapphire.TK_TEXT]
					t0 = mem64[s_ctx + PC_POS]
					t0 += 1
					mem64[s_ctx + PC_POS] = t0
				end
			end

			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_NTOKS]
			a2 = s_ctx
			a2 += PC_POS
			a3 = mem64[s_ctx + PC_FILE]
			invoke expect_eol

			a0 = sapphire.SYM_ALIAS
			a1 = s_name
			a2 = mem64[s_ctx + PC_MID]
			a3 = mem64[s_ctx + PC_SCOPE]
			a4 = mem64[s_ctx + PC_FILE]
			a5 = s_line
			invoke add_sym
			a0 := r0
			invoke sym_ptr
			mem64[r0 + sapphire.SM_ADDR] = s_tmod
			mem64[r0 + sapphire.SM_CACHE_LO] = s_tsym
			goto .pal_ret

			.pal_bad_syn:
			a0 = mem64[s_ctx + PC_FILE]
			t0 = mem64[s_ctx + PC_KW_TOK]
			a1 = mem64[t0 + sapphire.TK_LINE]
			addr.near @a2, _m_alias_syn
			invoke sys.diag_err
			.pal_skip:
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_NTOKS]
			a2 = s_ctx
			a2 += PC_POS
			invoke skip_eol
			.pal_ret:
		end
		ret
	end

// dir_export_extern(ctx, is_extern)
dir_export_extern:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_ctx @ abi.s0, s_ext @ abi.s1, s_name @ abi.s2, s_meta @ abi.s3, s_attr @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sline: u64, sv_reg: u64), align 16
			s_ctx = a0
			s_ext = a1
			t0 = mem64[s_ctx + PC_POS]
			t0 += 1
			mem64[s_ctx + PC_POS] = t0
			t1 = mem64[s_ctx + PC_NTOKS]
			if t0 >=s t1 then
				goto .pee_bad_syn
			end
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = t0
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .pee_bad_syn
			end
			s_name = mem64[r0 + sapphire.TK_TEXT]
			t0 = mem64[r0 + sapphire.TK_LINE]
			mem64[stack + frame.sline] = t0
			t0 = mem64[s_ctx + PC_POS]
			t0 += 1
			mem64[s_ctx + PC_POS] = t0

			if s_ext ~= 0 then
				a0 = s_name
				invoke is_reserved
				if r0 ~= 0 then
					a0 = mem64[s_ctx + PC_FILE]
					a1 = mem64[stack + frame.sline]
					addr.near @a2, _m_res_name
					invoke sys.diag_err
					goto .pee_skip
				end
			end

			s_meta = sapphire.SYM_BIND_GLOBAL << 1
			.pee_attr_lp:
			t0 = mem64[s_ctx + PC_POS]
			t1 = mem64[s_ctx + PC_NTOKS]
			if t0 >=s t1 then
				goto .pee_attr_done
			end
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = t0
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_COMMA then
				goto .pee_attr_done
			end
			t0 = mem64[s_ctx + PC_POS]
			t0 += 1
			mem64[s_ctx + PC_POS] = t0
			t1 = mem64[s_ctx + PC_NTOKS]
			if t0 >=s t1 then
				goto .pee_bad_syn
			end
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = t0
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 ~= sapphire.TOK_IDENT then
				goto .pee_bad_syn
			end
			s_attr = mem64[r0 + sapphire.TK_TEXT]
			t0 = mem64[s_ctx + PC_POS]
			t0 += 1
			mem64[s_ctx + PC_POS] = t0

			a0 = s_attr
			addr.near @a1, _ka_function
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = s_meta
				t0 &= 64
				if t0 ~= 0 then
					t0 = s_meta
					t0 >>= 4
					t0 &= 3
					if t0 ~= sapphire.SYM_TYPE_FUNC then
						goto .pee_bad_syn
					end
				end
				s_meta &= ~(3 << 4)
				s_meta |= (sapphire.SYM_TYPE_FUNC << 4) | 64
				goto .pee_attr_lp
			end
			a0 = s_attr
			addr.near @a1, _ka_object
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = s_meta
				t0 &= 64
				if t0 ~= 0 then
					t0 = s_meta
					t0 >>= 4
					t0 &= 3
					if t0 ~= sapphire.SYM_TYPE_OBJECT then
						goto .pee_bad_syn
					end
				end
				s_meta &= ~(3 << 4)
				s_meta |= 1 << 4
				s_meta |= 64
				goto .pee_attr_lp
			end
			a0 = s_attr
			addr.near @a1, _ka_weak
			invoke sys.strcaseeq
			if r0 ~= 0 then
				s_meta &= ~6
				s_meta |= sapphire.SYM_BIND_WEAK << 1
				goto .pee_attr_lp
			end
			if s_ext == 0 then
				a0 = s_attr
				addr.near @a1, _ka_hidden
				invoke sys.strcaseeq
				if r0 ~= 0 then
					s_meta |= 8
					goto .pee_attr_lp
				end
			end
			goto .pee_bad_syn

			.pee_attr_done:
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_NTOKS]
			a2 = s_ctx
			a2 += PC_POS
			a3 = mem64[s_ctx + PC_FILE]
			invoke expect_eol
			t0 = mem64[state + sapphire.ST_OUT_FMT]
			t1 = 0
			if t0 == sapphire.FMT_OBJECT then
				t1 = 1
			elseif t0 == sapphire.FMT_EXE then
				if s_ext == 0 then
					t1 = 1                  // allow `export` in --emit exe (reject `extern`)
				end
			end
			if t1 == 0 then
				a0 = mem64[s_ctx + PC_FILE]
				t0 = mem64[s_ctx + PC_KW_TOK]
				a1 = mem64[t0 + sapphire.TK_LINE]
				addr.near @a2, _m_obj_only
				invoke sys.diag_err
				goto .pee_ret
			end

			if s_ext == 0 then
				// Record export (dynamically growing ST_EXPORTS)
				t0 = mem64[state + sapphire.ST_EXPORT_LEN]
				t1 = mem64[state + sapphire.ST_EXPORT_CAP]
				if t1 == 0 then
					a0 = mem64[state + sapphire.ST_EXPORTS]
					if a0 ~= 0 then
						t1 = 4096
						mem64[state + sapphire.ST_EXPORT_CAP] = t1
					end
				end
				if t0 >=s t1 then
					if t1 == 0 then
						t1 = 256
					else
						t1 <<= 1
					end
					mem64[state + sapphire.ST_EXPORT_CAP] = t1
					a0 = sapphire.ED_SIZE
					a0 *= t1
					invoke sys.alloc
					a1 = mem64[state + sapphire.ST_EXPORTS]
					a2 = mem64[state + sapphire.ST_EXPORT_LEN]
					a3 = sapphire.ED_SIZE
					a2 *= a3
					a4 = r0
					while a2 ~= 0 do
						a5 = mem64[a1]
						mem64[a4] = a5
						a1 += 8
						a4 += 8
						a2 -= 8
					end
					mem64[state + sapphire.ST_EXPORTS] = r0
					t0 = mem64[state + sapphire.ST_EXPORT_LEN]
				end
				t1 = t0
				t1 += 1
				mem64[state + sapphire.ST_EXPORT_LEN] = t1
				a0 = sapphire.ED_SIZE
				t0 *= a0
				t1 = mem64[state + sapphire.ST_EXPORTS]
				t0 += t1
				a0 = mem64[s_ctx + PC_MID]
				mem64[t0 + sapphire.ED_MOD] = a0
				mem64[t0 + sapphire.ED_NAME] = s_name
				mem64[t0 + sapphire.ED_META] = s_meta
				a0 = mem64[s_ctx + PC_FILE]
				mem64[t0 + sapphire.ED_FILE] = a0
				a0 = mem64[stack + frame.sline]
				mem64[t0 + sapphire.ED_LINE] = a0
				goto .pee_ret
			end

			// Extern declaration
			a0 = mem64[s_ctx + PC_MID]
			a1 = s_name
			invoke find_ordinary_sym
			if r0 >=s 0 then
				a0 := r0
				invoke sym_ptr
				t0 = mem64[r0 + sapphire.SM_KIND]
				if t0 ~= sapphire.SYM_EXTERN then
					goto .pee_ext_conf
				end
				a1 = mem64[r0 + sapphire.SM_OBJ_META]
				t0 = a1
				t0 &= 6
				t1 = s_meta
				t1 &= 6
				if t0 ~= t1 then
					goto .pee_ext_conf
				end
				t0 = s_meta
				t0 &= 64
				if t0 ~= 0 then
					t1 = a1
					t1 &= 64
					if t1 ~= 0 then
						t0 = a1
						t0 &= 0x30
						t1 = s_meta
						t1 &= 0x30
						if t0 ~= t1 then
							goto .pee_ext_conf
						end
					else
						t0 = s_meta
						t0 &= 0x70
						a1 |= t0
						mem64[r0 + sapphire.SM_OBJ_META] = a1
					end
				end
				goto .pee_ret
				.pee_ext_conf:
				a0 = mem64[s_ctx + PC_FILE]
				a1 = mem64[stack + frame.sline]
				addr.near @a2, _m_ext_conf
				invoke sys.diag_err
				goto .pee_ret
			end

			t0 = mem64[state + sapphire.ST_ACT_REG]
			mem64[stack + frame.sv_reg] = t0
			t0 = -1
			mem64[state + sapphire.ST_ACT_REG] = t0
			a0 = sapphire.SYM_EXTERN
			a1 = s_name
			a2 = mem64[s_ctx + PC_MID]
			a3 = -1
			a4 = mem64[s_ctx + PC_FILE]
			a5 = mem64[stack + frame.sline]
			invoke add_sym
			a0 := r0
			invoke sym_ptr
			t0 = mem64[stack + frame.sv_reg]
			mem64[state + sapphire.ST_ACT_REG] = t0
			mem64[r0 + sapphire.SM_OBJ_META] = s_meta
			goto .pee_ret

			.pee_bad_syn:
			a0 = mem64[s_ctx + PC_FILE]
			t0 = mem64[s_ctx + PC_KW_TOK]
			a1 = mem64[t0 + sapphire.TK_LINE]
			addr.near @a2, _m_exp_syn
			invoke sys.diag_err
			.pee_skip:
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_NTOKS]
			a2 = s_ctx
			a2 += PC_POS
			invoke skip_eol
			.pee_ret:
		end
		ret
	end

// parse_insn(ctx)
parse_insn:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_ctx @ abi.s0, s_ins @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(margs: u8[56]), align 16
			s_ctx = a0
			t0 = mem64[s_ctx + PC_IS_IMP]
			t1 = mem64[state + sapphire.ST_OUT_FMT]
			t0 |= t1
			if t0 ~= 0 then
				a0 = mem64[s_ctx + PC_CUR_REG]
				if a0 <s 0 then
					a0 = mem64[s_ctx + PC_FILE]
					t0 = mem64[s_ctx + PC_KW_TOK]
					a1 = mem64[t0 + sapphire.TK_LINE]
					addr.near @a2, _m_imp_placed
					invoke sys.diag_err
					goto .ppi_skip
				end
				invoke reg_ptr
				t0 = mem64[r0 + sapphire.RG_ATTRS]
				t0 &= 8
				if t0 ~= 0 then
					a0 = mem64[s_ctx + PC_FILE]
					t0 = mem64[s_ctx + PC_KW_TOK]
					a1 = mem64[t0 + sapphire.TK_LINE]
					addr.near @a2, _m_in_nobits
					invoke sys.diag_err
					goto .ppi_skip
				end
			end
			t0 = mem64[s_ctx + PC_TOKS]
			mem64[stack + frame.margs + frames.MA_TOKS] = t0
			t0 = mem64[s_ctx + PC_NTOKS]
			mem64[stack + frame.margs + frames.MA_NTOKS] = t0
			t0 = s_ctx
			t0 += PC_POS
			mem64[stack + frame.margs + frames.MA_POS_PTR] = t0
			t0 = mem64[s_ctx + PC_FILE]
			mem64[stack + frame.margs + frames.MA_FILE] = t0
			t0 = mem64[s_ctx + PC_MID]
			mem64[stack + frame.margs + frames.MA_MOD] = t0
			t0 = mem64[s_ctx + PC_SCOPE]
			mem64[stack + frame.margs + frames.MA_SCOPE] = t0
			t0 = mem64[s_ctx + PC_BITS]
			mem64[stack + frame.margs + frames.MA_BITS] = t0
			addr_stack @a0, frame.margs
			invoke frames.try_expand_mech_insn
			if r0 ~= 0 then
				goto .ppi_ret
			end

			t0 = mem64[state + sapphire.ST_ARCH]
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_NTOKS]
			a2 = s_ctx
			a2 += PC_POS
			a3 = mem64[s_ctx + PC_FILE]
			if t0 == sapphire.ARCH_AARCH64 then
				invoke a64_enc.parse_insn
			else
				a4 = mem64[s_ctx + PC_BITS]
				invoke x86_enc.parse_insn
			end
			if r0 == 0 then
				goto .ppi_skip
			end
			s_ins = r0
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_NTOKS]
			a2 = s_ctx
			a2 += PC_POS
			a3 = mem64[s_ctx + PC_FILE]
			invoke expect_eol
			invoke mark_org_blocked
			a0 = sapphire.STMT_INSN
			a1 = mem64[s_ctx + PC_FILE]
			t0 = mem64[s_ctx + PC_KW_TOK]
			a2 = mem64[t0 + sapphire.TK_LINE]
			a3 = mem64[s_ctx + PC_MID]
			a4 = mem64[s_ctx + PC_SCOPE]
			a5 = mem64[s_ctx + PC_BITS]
			invoke add_stmt
			mem64[r0 + sapphire.SN_ARG1] = s_ins
			goto .ppi_ret
			.ppi_skip:
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_NTOKS]
			a2 = s_ctx
			a2 += PC_POS
			invoke skip_eol
			.ppi_ret:
		end
		ret
	end

// ============================================================================
// parse_file_tokens(mid, cur_bits, toks, ntoks, is_root, is_import)
// ============================================================================

parse_file_tokens:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_ctx @ abi.s0, s_tok @ abi.s1, s_txt @ abi.s2, s_tmp @ abi.s3, s_tmp2 @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ctx: u8[PC_SIZE], args: u8[96], cond_state: u64), align 16
			addr_stack @s_ctx, frame.ctx
			t0 = mem64[state + sapphire.ST_CUR_SRC_ORIGIN]
			if t0 == sapphire.SRC_ORIGIN_GENERATED then
				t1 = mem64[state + sapphire.ST_GEN_PARSE_ENTRIES]
				t1 += 1
				mem64[state + sapphire.ST_GEN_PARSE_ENTRIES] = t1
			elseif t0 == sapphire.SRC_ORIGIN_HANDWRITTEN then
				t1 = mem64[state + sapphire.ST_HANDWRITTEN_PARSE_ENTRIES]
				t1 += 1
				mem64[state + sapphire.ST_HANDWRITTEN_PARSE_ENTRIES] = t1
			end
			mem64[s_ctx + PC_MID] = a0
			mem64[s_ctx + PC_BITS] = a1
			mem64[s_ctx + PC_TOKS] = a2
			mem64[s_ctx + PC_NTOKS] = a3
			t0 = -1
			mem64[s_ctx + PC_SCOPE] = t0
			mem64[s_ctx + PC_PREV_LBL] = t0
			mem64[s_ctx + PC_STMT_LBL] = t0
			t0 = 0
			mem64[s_ctx + PC_POS] = t0
			mem64[s_ctx + PC_REG_CDEPTH] = t0
			mem64[s_ctx + PC_REG_LINE] = t0
			if a5 == PFT_MODE_SLICE then
				mem64[stack + frame.cond_state] = a4
				mem64[s_ctx + PC_IS_ROOT] = t0
				mem64[s_ctx + PC_IS_IMP] = t0
				t1 = mem64[state + sapphire.ST_ACT_REG]
				mem64[s_ctx + PC_CUR_REG] = t1
				t1 = mem64[a4 + CS_COND_LEN]
				mem64[s_ctx + PC_COND_LEN] = t1
				t0 = mem64[s_ctx + PC_CUR_REG]
				if t0 >=s 0 then
					mem64[s_ctx + PC_REG_CDEPTH] = t1
					t0 = 1
					mem64[s_ctx + PC_REG_LINE] = t0
				end
				t1 = mem64[a4 + CS_SKIP_D]
				mem64[s_ctx + PC_SKIP_D] = t1
				r0 = mem64[a4 + CS_CONDS]
				if r0 == 0 then
					a0 = 64 * CF_SIZE
					invoke sys.alloc
					t1 = mem64[stack + frame.cond_state]
					mem64[t1 + CS_CONDS] = r0
				end
				mem64[s_ctx + PC_CONDS] = r0
			else
				mem64[stack + frame.cond_state] = t0
				mem64[s_ctx + PC_IS_ROOT] = a4
				mem64[s_ctx + PC_IS_IMP] = a5
				if a5 == 0 then
					t1 = mem64[state + sapphire.ST_ACT_REG]
					mem64[s_ctx + PC_CUR_REG] = t1
				else
					t1 = -1
					mem64[s_ctx + PC_CUR_REG] = t1
				end
				mem64[s_ctx + PC_COND_LEN] = t0
				mem64[s_ctx + PC_SKIP_D] = t0
				a0 = 64 * CF_SIZE
				invoke sys.alloc
				mem64[s_ctx + PC_CONDS] = r0
			end
			a0 = frames.FR_SIZE
			invoke sys.alloc
			mem64[s_ctx + PC_CUR_FRAME] = r0
			a0 = mem64[s_ctx + PC_MID]
			invoke mod_ptr
			t0 = mem64[r0 + sapphire.MOD_PATH]
			mem64[s_ctx + PC_FILE] = t0

			.pft_loop:
			t0 = mem64[s_ctx + PC_POS]
			t1 = mem64[s_ctx + PC_NTOKS]
			if t0 >=s t1 then
				goto .pft_done
			end
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = t0
			invoke lexer.tok_ptr
			s_tok = r0
			mem64[s_ctx + PC_KW_TOK] = s_tok
			t0 = mem64[s_tok + sapphire.TK_KIND]
			if t0 == sapphire.TOK_EOF then
				goto .pft_done
			end
			if t0 == sapphire.TOK_NEWLINE then
				t1 = mem64[s_ctx + PC_POS]
				t1 += 1
				mem64[s_ctx + PC_POS] = t1
				goto .pft_loop
			end

			// Check inactive conditional branch
			t1 = mem64[s_ctx + PC_COND_LEN]
			if t1 ~= 0 then
				t1 -= 1
				a0 = CF_SIZE
				a0 *= t1
				a1 = mem64[s_ctx + PC_CONDS]
				a0 += a1
				a0 = mem64[a0 + CF_CACT]
				if a0 == 0 then
					a0 = s_ctx
					invoke handle_inactive
					goto .pft_loop
				end
			end

			// Active conditional / end check
			if t0 == sapphire.TOK_IDENT then
				a0 = s_ctx
				invoke handle_cond
				if r0 ~= 0 then
					goto .pft_loop
				end
			end

			// Leading labels: zero or more `name:` or `.local:`
			a0 = s_ctx
			invoke parse_labels

			t0 = mem64[s_ctx + PC_POS]
			t1 = mem64[s_ctx + PC_NTOKS]
			if t0 >=s t1 then
				goto .pft_done
			end
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = t0
			invoke lexer.tok_ptr
			s_tok = r0
			mem64[s_ctx + PC_KW_TOK] = s_tok
			t0 = mem64[s_tok + sapphire.TK_KIND]
			if t0 == sapphire.TOK_EOF then
				goto .pft_done
			end
			if t0 == sapphire.TOK_NEWLINE then
				t1 = mem64[s_ctx + PC_POS]
				t1 += 1
				mem64[s_ctx + PC_POS] = t1
				goto .pft_loop
			end

			t1 = mem64[s_ctx + PC_PREV_LBL]
			mem64[s_ctx + PC_STMT_LBL] = t1
			t1 = -1
			mem64[s_ctx + PC_PREV_LBL] = t1

			if t0 ~= sapphire.TOK_IDENT then
				a0 = mem64[s_ctx + PC_FILE]
				a1 = mem64[s_tok + sapphire.TK_LINE]
				addr.near @a2, _m_bad_st
				invoke sys.diag_err
				goto .pft_skip_line
			end

			s_txt = mem64[s_tok + sapphire.TK_TEXT]
			mem64[s_ctx + PC_KW_TEXT] = s_txt

			// Constant definition: NAME = expr
			t0 = mem64[s_ctx + PC_POS]
			t0 += 1
			t1 = mem64[s_ctx + PC_NTOKS]
			if t0 <s t1 then
				a0 = mem64[s_ctx + PC_TOKS]
				a1 = t0
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 == sapphire.TOK_EQ then
					t0 = mem64[s_ctx + PC_POS]
					t0 += 2
					mem64[s_ctx + PC_POS] = t0
					a0 = s_txt
					invoke is_reserved
					if r0 ~= 0 then
						a0 = mem64[s_ctx + PC_FILE]
						a1 = mem64[s_tok + sapphire.TK_LINE]
						addr.near @a2, _m_res_name
						invoke sys.diag_err
						goto .pft_skip_line
					end
					a0 = mem64[s_ctx + PC_MID]
					a1 = s_txt
					invoke find_ordinary_sym
					if r0 >=s 0 then
						a0 = mem64[s_ctx + PC_FILE]
						a1 = mem64[s_tok + sapphire.TK_LINE]
						addr.near @a2, _m_dup_name
						invoke sys.diag_err
						goto .pft_skip_line
					end
					a0 = mem64[s_ctx + PC_TOKS]
					a1 = mem64[s_ctx + PC_NTOKS]
					a2 = s_ctx
					a2 += PC_POS
					a3 = mem64[s_ctx + PC_FILE]
					invoke expr.parse
					if r0 == 0 then
						goto .pft_skip_line
					end
					s_tmp = r0
					a0 = mem64[s_ctx + PC_TOKS]
					a1 = mem64[s_ctx + PC_NTOKS]
					a2 = s_ctx
					a2 += PC_POS
					a3 = mem64[s_ctx + PC_FILE]
					invoke expect_eol

					// Anchor statement for '$' (unless unplaced top-level of imported module)
					s_tmp2 = 0
					t0 = -1
					mem64[stack + frame.args] = t0
					t0 = mem64[s_ctx + PC_IS_IMP]
					if t0 == 0 then
						goto .pft_const_anch
					end
					t0 = mem64[s_ctx + PC_CUR_REG]
					if t0 >=s 0 then
						.pft_const_anch:
						a0 = sapphire.STMT_ANCHOR
						a1 = mem64[s_ctx + PC_FILE]
						a2 = mem64[s_tok + sapphire.TK_LINE]
						a3 = mem64[s_ctx + PC_MID]
						a4 = mem64[s_ctx + PC_SCOPE]
						a5 = mem64[s_ctx + PC_BITS]
						invoke add_stmt
						s_tmp2 = r0
						mem64[stack + frame.args] = r1
					end
					a0 = sapphire.SYM_CONST
					a1 = s_txt
					a2 = mem64[s_ctx + PC_MID]
					a3 = mem64[s_ctx + PC_SCOPE]
					a4 = mem64[s_ctx + PC_FILE]
					a5 = mem64[s_tok + sapphire.TK_LINE]
					invoke add_sym
					mem64[stack + frame.args + 8] = r0
					a0 := r0
					invoke sym_ptr
					mem64[r0 + sapphire.SM_ADDR] = s_tmp
					t0 = mem64[stack + frame.args]
					mem64[r0 + sapphire.SM_ADDR_DEF] = t0
					if s_tmp2 ~= 0 then
						t0 = mem64[stack + frame.args + 8]
						mem64[s_tmp2 + sapphire.SN_ARG1] = t0
					end
					goto .pft_loop
				end
			end

			// Scoped extension block: exact lowercase "do" [portable] followed by EOL/EOF
			a0 = s_txt
			addr.near @a1, _kw_do
			invoke sys.streq
			if r0 ~= 0 then
				t0 = mem64[s_ctx + PC_POS]
				t0 += 1
				t1 = mem64[s_ctx + PC_NTOKS]
				if t0 >=s t1 then
					goto .pft_enter_do
				end
				a0 = mem64[s_ctx + PC_TOKS]
				a1 = t0
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 == sapphire.TOK_NEWLINE then
					goto .pft_enter_do
				end
				if t0 == sapphire.TOK_EOF then
					goto .pft_enter_do
				end
				if t0 == sapphire.TOK_IDENT then
					a0 = mem64[r0 + sapphire.TK_TEXT]
					addr.near @a1, _kw_native
					invoke sys.streq
					if r0 ~= 0 then
						t0 = mem64[s_ctx + PC_POS]
						t0 += 2
						t1 = mem64[s_ctx + PC_NTOKS]
						if t0 >=s t1 then
							goto .pft_enter_do
						end
						a0 = mem64[s_ctx + PC_TOKS]
						a1 = t0
						invoke lexer.tok_ptr
						t0 = mem64[r0 + sapphire.TK_KIND]
						if t0 == sapphire.TOK_NEWLINE then
							goto .pft_enter_do
						end
						if t0 == sapphire.TOK_EOF then
							goto .pft_enter_do
						end
					end
				end
				goto .pft_not_do
				.pft_enter_do:
				t0 = mem64[s_ctx + PC_IS_IMP]
				t1 = mem64[state + sapphire.ST_OUT_FMT]
				t0 |= t1
				if t0 ~= 0 then
					t1 = mem64[s_ctx + PC_CUR_REG]
					if t1 <s 0 then
						a0 = mem64[s_ctx + PC_FILE]
						a1 = mem64[s_tok + sapphire.TK_LINE]
						addr.near @a2, _m_imp_placed
						invoke sys.diag_err
						goto .pft_skip_line
					end
				end
				// Fast routine-scoped skip under `check/advise --only`: skip non-target `do ... end` bodies
				t0 = mem64[state + sapphire.ST_OUT_BUF]
				if t0 ~= 0 then
					t0 = mem64[state + sapphire.ST_COLLECT_ADV]
					if t0 ~= 0 then
						t0 = mem64[state + sapphire.ST_ONLY_LEN]
						if t0 ~= 0 then
							t1 = mem64[s_ctx + PC_SCOPE]
							if t1 >=s 0 then
								a0 = t1
								invoke sym_ptr
								a4 = mem64[r0 + sapphire.SM_NAME]
								// Check if any --only pattern's bare suffix matches sym_name
								a2 = 0
								a3 = mem64[state + sapphire.ST_ONLY_LEN]
								a5 = 0
								while a2 <u a3 do
									t0 = mem64[state + sapphire.ST_ONLY_SYMS]
									a0 = mem64[t0 + a2 * 8]
									// Advance past optional `mod.` prefix in pattern
									t1 = a0
									.pft_only_dot:
									t0:32 = mem8[t1]
									if t0:32 == 0 then
										goto .pft_only_cmp
									end
									if t0:32 == '.' then
										a0 = t1
										a0 += 1
										goto .pft_only_cmp
									end
									t1 += 1
									goto .pft_only_dot
									.pft_only_cmp:
									a1 = a4
									if a0 == a1 then
										a5 = 1
										break
									end
									t0:32 = mem8[a0]
									t1:32 = mem8[a1]
									if t0:32 == t1:32 then
										mem64[stack + frame.args] = a2
										mem64[stack + frame.args + 8] = a3
										mem64[stack + frame.args + 16] = a4
										invoke sys.streq
										a2 = mem64[stack + frame.args]
										a3 = mem64[stack + frame.args + 8]
										a4 = mem64[stack + frame.args + 16]
										if r0 ~= 0 then
											a5 = 1
											break
										end
									end
									a2 += 1
								end
								if a5 == 0 then
									// Scan forward to matching `end` of this `do` block (line-start keywords only)
									a2 = mem64[s_ctx + PC_POS]
									a2 += 1
									a3 = mem64[s_ctx + PC_NTOKS]
									a1 = sapphire.TK_SIZE
									a1 *= a2
									t0 = mem64[s_ctx + PC_TOKS]
									a1 += t0            // cur_tok_ptr
									a4 = 1              // depth = 1
									a5 = 0              // at_bol = 0
									while a2 <s a3 do
										t0 = mem64[a1 + sapphire.TK_KIND]
										if t0 == sapphire.TOK_EOF then
											break
										end
										if t0 == sapphire.TOK_NEWLINE then
											a5 = 1
											a1 += sapphire.TK_SIZE
											a2 += 1
											continue
										end
										if a5 ~= 0 then
											a5 = 0
											if t0 == sapphire.TOK_IDENT then
												t1 = mem64[a1 + sapphire.TK_TEXT]
												t0:32 = mem8[t1]
												if t0:32 == 'e' then
													t0:32 = mem8[t1 + 1]
													if t0:32 == 'n' then
														t0:32 = mem8[t1 + 2]
														if t0:32 == 'd' then
															t0:32 = mem8[t1 + 3]
															if t0:32 == 0 then
																a4 -= 1
																if a4 == 0 then
																	a2 += 1
																	mem64[s_ctx + PC_POS] = a2
																	goto .pft_loop
																end
															end
														end
													end
												elseif t0:32 == 'd' then
													t0:32 = mem8[t1 + 1]
													if t0:32 == 'o' then
														t0:32 = mem8[t1 + 2]
														if t0:32 == 0 then
															a4 += 1
														end
													end
												elseif t0:32 == 'i' then
													t0:32 = mem8[t1 + 1]
													if t0:32 == 'f' then
														t0:32 = mem8[t1 + 2]
														if t0:32 == 0 then
															a4 += 1
														elseif t0:32 == '_' then
															a4 += 1
														end
													end
												elseif t0:32 == 'w' then
													t0:32 = mem8[t1 + 1]
													if t0:32 == 'h' then
														t0:32 = mem8[t1 + 2]
														if t0:32 == 'i' then
															t0:32 = mem8[t1 + 3]
															if t0:32 == 'l' then
																t0:32 = mem8[t1 + 4]
																if t0:32 == 'e' then
																	t0:32 = mem8[t1 + 5]
																	if t0:32 == 0 then
																		a4 += 1
																	end
																end
															end
														end
													end
												elseif t0:32 == 'f' then
													t0:32 = mem8[t1 + 1]
													if t0:32 == 'r' then
														t0:32 = mem8[t1 + 2]
														if t0:32 == 'a' then
															t0:32 = mem8[t1 + 3]
															if t0:32 == 'm' then
																t0:32 = mem8[t1 + 4]
																if t0:32 == 'e' then
																	t0:32 = mem8[t1 + 5]
																	if t0:32 == 0 then
																		a4 += 1
																	end
																end
															end
														end
													end
												elseif t0:32 == 'm' then
													t0:32 = mem8[t1 + 1]
													if t0:32 == 'a' then
														t0:32 = mem8[t1 + 2]
														if t0:32 == 't' then
															t0:32 = mem8[t1 + 3]
															if t0:32 == 'c' then
																t0:32 = mem8[t1 + 4]
																if t0:32 == 'h' then
																	t0:32 = mem8[t1 + 5]
																	if t0:32 == 0 then
																		a4 += 1
																	end
																end
															end
														end
													end
												end
											end
										end
										a1 += sapphire.TK_SIZE
										a2 += 1
									end
								end
							end
						end
					end
				end
				addr_stack @a0, frame.args
				t0 = mem64[s_ctx + PC_TOKS]
				mem64[a0 + ext.PDOA_TOKS] = t0
				t0 = mem64[s_ctx + PC_NTOKS]
				mem64[a0 + ext.PDOA_NTOKS] = t0
				t0 = s_ctx
				t0 += PC_POS
				mem64[a0 + ext.PDOA_POS_PTR] = t0
				t0 = mem64[s_ctx + PC_MID]
				mem64[a0 + ext.PDOA_MOD] = t0
				t0 = s_ctx
				t0 += PC_SCOPE
				mem64[a0 + ext.PDOA_SCOPE_PTR] = t0
				t0 = mem64[s_ctx + PC_BITS]
				mem64[a0 + ext.PDOA_BITS] = t0
				t0 = mem64[s_ctx + PC_FILE]
				mem64[a0 + ext.PDOA_FILE] = t0
				invoke ext.parse_do_block
				goto .pft_loop
			end

			.pft_not_do:
			// bits
			a0 = s_txt
			addr.near @a1, _kw_bits
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = mem64[s_ctx + PC_POS]
				t0 += 1
				mem64[s_ctx + PC_POS] = t0
				a0 = mem64[s_ctx + PC_TOKS]
				a1 = mem64[s_ctx + PC_NTOKS]
				a2 = s_ctx
				a2 += PC_POS
				a3 = mem64[s_ctx + PC_FILE]
				invoke expr.parse
				if r0 == 0 then
					goto .pft_skip_line
				end
				a0 := r0
				a1 = mem64[s_ctx + PC_MID]
				a2 = mem64[s_ctx + PC_SCOPE]
				invoke eval_layout_int
				if a2 ~= 0 then
					if a1 ~= 0 then
						a0 = mem64[s_ctx + PC_FILE]
						a1 = mem64[s_tok + sapphire.TK_LINE]
						addr.near @a2, _m_bits_bad
						invoke sys.diag_err
					else
						t0 = mem64[state + sapphire.ST_ARCH]
						if t0 == sapphire.ARCH_AARCH64 then
							if r0 == 64 then
								mem64[s_ctx + PC_BITS] = r0
							else
								a0 = mem64[s_ctx + PC_FILE]
								a1 = mem64[s_tok + sapphire.TK_LINE]
								addr.near @a2, _m_bits_a64
								invoke sys.diag_err
							end
						else
							if r0 == 16 then
								mem64[s_ctx + PC_BITS] = r0
							elseif r0 == 32 then
								mem64[s_ctx + PC_BITS] = r0
							elseif r0 == 64 then
								mem64[s_ctx + PC_BITS] = r0
							else
								a0 = mem64[s_ctx + PC_FILE]
								a1 = mem64[s_tok + sapphire.TK_LINE]
								addr.near @a2, _m_bits_bad
								invoke sys.diag_err
							end
						end
					end
				end
				a0 = mem64[s_ctx + PC_TOKS]
				a1 = mem64[s_ctx + PC_NTOKS]
				a2 = s_ctx
				a2 += PC_POS
				a3 = mem64[s_ctx + PC_FILE]
				invoke expect_eol
				goto .pft_loop
			end

			// org
			a0 = s_txt
			addr.near @a1, _kw_org
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = mem64[s_ctx + PC_POS]
				t0 += 1
				mem64[s_ctx + PC_POS] = t0
				a0 = mem64[s_ctx + PC_TOKS]
				a1 = mem64[s_ctx + PC_NTOKS]
				a2 = s_ctx
				a2 += PC_POS
				a3 = mem64[s_ctx + PC_FILE]
				invoke expr.parse
				s_tmp = r0
				t0 = mem64[state + sapphire.ST_OUT_FMT]
				if t0 == sapphire.FMT_OBJECT then
					addr.near @a2, _m_org_obj
					goto .pft_org_err
				end
				t0 = mem64[s_ctx + PC_IS_ROOT]
				if t0 == 0 then
					addr.near @a2, _m_org_root
					goto .pft_org_err
				end
				t0 = mem64[state + sapphire.ST_HAS_ORG]
				if t0 ~= 0 then
					addr.near @a2, _m_org_dup
					goto .pft_org_err
				end
				t0 = mem64[state + sapphire.ST_ORG_BLOCKED]
				if t0 ~= 0 then
					addr.near @a2, _m_org_late
					goto .pft_org_err
				end
				if s_tmp ~= 0 then
					a0 = s_tmp
					a1 = mem64[s_ctx + PC_MID]
					a2 = mem64[s_ctx + PC_SCOPE]
					invoke eval_layout_int
					if a2 ~= 0 then
						if a1 ~= 0 then
							addr.near @a2, _m_org_rng
							goto .pft_org_err
						end
						mem64[state + sapphire.ST_ORG] = r0
						t0 = 1
						mem64[state + sapphire.ST_HAS_ORG] = t0
					end
				end
				goto .pft_org_eol
				.pft_org_err:
				a0 = mem64[s_ctx + PC_FILE]
				a1 = mem64[s_tok + sapphire.TK_LINE]
				invoke sys.diag_err
				.pft_org_eol:
				a0 = mem64[s_ctx + PC_TOKS]
				a1 = mem64[s_ctx + PC_NTOKS]
				a2 = s_ctx
				a2 += PC_POS
				a3 = mem64[s_ctx + PC_FILE]
				invoke expect_eol
				goto .pft_loop
			end

			// byte / cstr / incbin / word / dword / qword / f32 / f64
			a0 = s_txt
			addr.near @a1, _kw_byte
			invoke sys.strcaseeq
			if r0 ~= 0 then
				s_tmp = 1
				goto .pft_do_data
			end
			a0 = s_txt
			addr.near @a1, _kw_cstr
			invoke sys.strcaseeq
			if r0 ~= 0 then
				s_tmp = 0
				goto .pft_do_data
			end
			a0 = s_txt
			addr.near @a1, _kw_incbin
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = s_ctx
				invoke dir_incbin
				goto .pft_loop
			end
			a0 = s_txt
			addr.near @a1, _kw_word
			invoke sys.strcaseeq
			if r0 ~= 0 then
				s_tmp = 2
				goto .pft_do_data
			end
			a0 = s_txt
			addr.near @a1, _kw_dword
			invoke sys.strcaseeq
			if r0 ~= 0 then
				s_tmp = 4
				goto .pft_do_data
			end
			a0 = s_txt
			addr.near @a1, _kw_qword
			invoke sys.strcaseeq
			if r0 ~= 0 then
				s_tmp = 8
				goto .pft_do_data
			end
			a0 = s_txt
			addr.near @a1, _kw_f32
			invoke sys.strcaseeq
			if r0 ~= 0 then
				s_tmp = 4
				goto .pft_do_fdata
			end
			a0 = s_txt
			addr.near @a1, _kw_f64
			invoke sys.strcaseeq
			if r0 ~= 0 then
				s_tmp = 8
				goto .pft_do_fdata
			end

			// fill / align / padto / reserve
			a0 = s_txt
			addr.near @a1, _kw_fill
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = s_ctx
				a1 = sapphire.STMT_FILL
				invoke dir_layout
				goto .pft_loop
			end
			a0 = s_txt
			addr.near @a1, _kw_align
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = s_ctx
				a1 = sapphire.STMT_ALIGN
				invoke dir_layout
				goto .pft_loop
			end
			a0 = s_txt
			addr.near @a1, _kw_padto
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = s_ctx
				a1 = sapphire.STMT_PADTO
				invoke dir_layout
				goto .pft_loop
			end
			a0 = s_txt
			addr.near @a1, _kw_reserve
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = s_ctx
				invoke dir_reserve
				goto .pft_loop
			end

			// module_version / include / import / region / emit / struct / enum / assert / contract / pin / frame / shader / export / alias / dll_import / extern
			a0 = s_txt
			addr.near @a1, _kw_mod_ver
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = s_ctx
				a1 = 2
				invoke dir_inc_imp
				goto .pft_loop
			end
			a0 = s_txt
			addr.near @a1, _kw_exe_kind
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = s_ctx
				a1 = 3
				invoke dir_inc_imp
				goto .pft_loop
			end
			a0 = s_txt
			addr.near @a1, _kw_lib_id
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = s_ctx
				a1 = 4
				invoke dir_inc_imp
				goto .pft_loop
			end
			a0 = s_txt
			addr.near @a1, _kw_imp_lib
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = s_ctx
				a1 = 5
				invoke dir_inc_imp
				goto .pft_loop
			end
			a0 = s_txt
			addr.near @a1, _kw_imp_sym
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = s_ctx
				a1 = 6
				invoke dir_inc_imp
				goto .pft_loop
			end
			a0 = s_txt
			addr.near @a1, _kw_include
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = s_ctx
				a1 = 0
				invoke dir_inc_imp
				goto .pft_loop
			end
			a0 = s_txt
			addr.near @a1, _kw_import
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = s_ctx
				a1 = 1
				invoke dir_inc_imp
				goto .pft_loop
			end
			a0 = s_txt
			addr.near @a1, _kw_region
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = s_ctx
				invoke dir_region
				goto .pft_loop
			end
			a0 = s_txt
			addr.near @a1, _kw_emit
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = s_ctx
				a1 = 0
				invoke dir_emit
				goto .pft_loop
			end
			a0 = s_txt
			addr.near @a1, _kw_emit_once
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = s_ctx
				a1 = 1
				invoke dir_emit
				goto .pft_loop
			end
			a0 = s_txt
			addr.near @a1, _kw_struct
			invoke sys.strcaseeq
			if r0 ~= 0 then
				s_tmp = 0
				goto .pft_dir_dba
			end
			a0 = s_txt
			addr.near @a1, _kw_enum
			invoke sys.strcaseeq
			if r0 ~= 0 then
				s_tmp = 1
				goto .pft_dir_dba
			end
			a0 = s_txt
			addr.near @a1, _kw_bitfield
			invoke sys.strcaseeq
			if r0 ~= 0 then
				s_tmp = 2
				goto .pft_dir_dba
			end
			a0 = s_txt
			addr.near @a1, _kw_assert
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = s_ctx
				invoke dir_assert
				goto .pft_loop
			end
			a0 = s_txt
			addr.near @a1, _kw_contract
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = mem64[s_ctx + PC_POS]
				t0 += 1
				mem64[s_ctx + PC_POS] = t0
				t0 = mem64[s_ctx + PC_MID]
				mem64[stack + frame.args + core_abi.CDA_MOD] = t0
				t0 = mem64[s_ctx + PC_SCOPE]
				mem64[stack + frame.args + core_abi.CDA_SCOPE] = t0
				t0 = mem64[s_ctx + PC_TOKS]
				mem64[stack + frame.args + core_abi.CDA_TOKS] = t0
				t0 = mem64[s_ctx + PC_NTOKS]
				mem64[stack + frame.args + core_abi.CDA_NTOKS] = t0
				t0 = s_ctx
				t0 += PC_POS
				mem64[stack + frame.args + core_abi.CDA_POS_PTR] = t0
				t0 = mem64[s_ctx + PC_FILE]
				mem64[stack + frame.args + core_abi.CDA_FILE] = t0
				t0 = mem64[s_tok + sapphire.TK_LINE]
				mem64[stack + frame.args + core_abi.CDA_LINE] = t0
				addr_stack @a0, frame.args
				invoke core_abi.parse_contract_decl
				goto .pft_loop
			end
			a0 = s_txt
			addr.near @a1, _kw_pin
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = mem64[s_ctx + PC_POS]
				t0 += 1
				mem64[s_ctx + PC_POS] = t0
				a0 = mem64[s_ctx + PC_TOKS]
				a1 = mem64[s_ctx + PC_NTOKS]
				a2 = s_ctx
				a2 += PC_POS
				a3 = mem64[s_ctx + PC_FILE]
				a4 = mem64[s_tok + sapphire.TK_LINE]
				invoke core_abi.parse_pin_decl
				goto .pft_loop
			end
			a0 = s_txt
			addr.near @a1, _kw_frame
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = mem64[s_ctx + PC_IS_IMP]
				t1 = mem64[state + sapphire.ST_OUT_FMT]
				t0 |= t1
				if t0 ~= 0 then
					a0 = mem64[s_ctx + PC_CUR_REG]
					if a0 <s 0 then
						a0 = mem64[s_ctx + PC_FILE]
						a1 = mem64[s_tok + sapphire.TK_LINE]
						addr.near @a2, _m_imp_placed
						invoke sys.diag_err
						goto .pft_skip_line
					end
					invoke reg_ptr
					t0 = mem64[r0 + sapphire.RG_ATTRS]
					t0 &= 8
					if t0 ~= 0 then
						a0 = mem64[s_ctx + PC_FILE]
						a1 = mem64[s_tok + sapphire.TK_LINE]
						addr.near @a2, _m_in_nobits
						invoke sys.diag_err
						goto .pft_skip_line
					end
				end
				s_tmp = mem64[s_ctx + PC_CUR_FRAME]
				t0 = mem64[s_tmp + frames.FR_ACTIVE]
				if t0 ~= 0 then
					a0 = mem64[s_ctx + PC_FILE]
					a1 = mem64[s_tok + sapphire.TK_LINE]
					addr.near @a2, _m_fr_nest
					invoke sys.diag_err
					goto .pft_skip_line
				end
				t0 = mem64[s_ctx + PC_POS]
				t0 += 1
				mem64[s_ctx + PC_POS] = t0
				t0 = mem64[s_ctx + PC_MID]
				mem64[stack + frame.args + frames.POA_MOD] = t0
				t0 = mem64[s_ctx + PC_SCOPE]
				mem64[stack + frame.args + frames.POA_SCOPE] = t0
				t0 = mem64[s_ctx + PC_BITS]
				mem64[stack + frame.args + frames.POA_BITS] = t0
				t0 = mem64[s_ctx + PC_TOKS]
				mem64[stack + frame.args + frames.POA_TOKS] = t0
				t0 = mem64[s_ctx + PC_NTOKS]
				mem64[stack + frame.args + frames.POA_NTOKS] = t0
				t0 = s_ctx
				t0 += PC_POS
				mem64[stack + frame.args + frames.POA_POS_PTR] = t0
				t0 = mem64[s_ctx + PC_FILE]
				mem64[stack + frame.args + frames.POA_FILE] = t0
				t0 = mem64[s_tok + sapphire.TK_LINE]
				mem64[stack + frame.args + frames.POA_KW_LINE] = t0
				t0 = mem64[s_ctx + PC_COND_LEN]
				mem64[stack + frame.args + frames.POA_COND_DEPTH] = t0
				mem64[stack + frame.args + frames.POA_OUT_FR] = s_tmp
				addr_stack @a0, frame.args
				invoke frames.parse_open
				goto .pft_loop
			end
			a0 = s_txt
			addr.near @a1, _kw_shader
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = mem64[s_ctx + PC_MID]
				a1 = mem64[s_ctx + PC_SCOPE]
				a2 = mem64[s_ctx + PC_TOKS]
				a3 = mem64[s_ctx + PC_NTOKS]
				a4 = s_ctx
				a4 += PC_POS
				a5 = mem64[s_ctx + PC_FILE]
				invoke shdr.parse_decl
				goto .pft_loop
			end
			a0 = s_txt
			addr.near @a1, _kw_link
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = s_ctx
				invoke dir_link
				goto .pft_loop
			end
			a0 = s_txt
			addr.near @a1, _kw_export
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = s_ctx
				a1 = 0
				invoke dir_export_extern
				goto .pft_loop
			end
			a0 = s_txt
			addr.near @a1, _kw_alias
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = s_ctx
				invoke dir_alias
				goto .pft_loop
			end
			a0 = s_txt
			addr.near @a1, _kw_dll_imp
			invoke sys.strcaseeq
			if r0 ~= 0 then
				// Win32 imports require a linker. Check the same relocations and
				// IAT symbols as object output, even in a standalone check.
				t0 = mem64[state + sapphire.ST_COLLECT_ADV]
				if t0 ~= 0 then
					t0 = mem64[state + sapphire.ST_ABI]
					if t0 == sapphire.ABI_WIN32_X86 then
						t0 = mem64[state + sapphire.ST_OUT_FMT]
						if t0 == sapphire.FMT_RAW then
							t0 = sapphire.FMT_OBJECT
							mem64[state + sapphire.ST_OUT_FMT] = t0
						end
					end
				end
				t0 = mem64[s_ctx + PC_CUR_REG]
				if t0 >=s 0 then
					a0 = mem64[s_ctx + PC_FILE]
					a1 = mem64[s_tok + sapphire.TK_LINE]
					addr.near @a2, _m_imp_in_reg
					invoke sys.diag_err
					goto .pft_skip_line
				end
				t0 = mem64[s_ctx + PC_POS]
				t0 += 1
				mem64[s_ctx + PC_POS] = t0
				t0 = mem64[s_ctx + PC_MID]
				mem64[stack + frame.args + core_abi.DIA_MOD] = t0
				t0 = mem64[s_ctx + PC_SCOPE]
				mem64[stack + frame.args + core_abi.DIA_SCOPE] = t0
				t0 = mem64[s_ctx + PC_BITS]
				mem64[stack + frame.args + core_abi.DIA_BITS] = t0
				t0 = mem64[s_ctx + PC_TOKS]
				mem64[stack + frame.args + core_abi.DIA_TOKS] = t0
				t0 = mem64[s_ctx + PC_NTOKS]
				mem64[stack + frame.args + core_abi.DIA_NTOKS] = t0
				t0 = s_ctx
				t0 += PC_POS
				mem64[stack + frame.args + core_abi.DIA_POS_PTR] = t0
				t0 = mem64[s_ctx + PC_FILE]
				mem64[stack + frame.args + core_abi.DIA_FILE] = t0
				t0 = mem64[s_tok + sapphire.TK_LINE]
				mem64[stack + frame.args + core_abi.DIA_KW_LINE] = t0
				addr_stack @a0, frame.args
				invoke core_abi.parse_dll_import
				goto .pft_loop
			end
			a0 = s_txt
			addr.near @a1, _kw_extern
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = s_ctx
				a1 = 1
				invoke dir_export_extern
				goto .pft_loop
			end

			// Instruction statement
			a0 = s_ctx
			invoke parse_insn
			goto .pft_loop

			.pft_do_data:
			s_tmp2 = 0
			goto .pft_data_common
			.pft_do_fdata:
			s_tmp2 = 1
			.pft_data_common:
			t0 = mem64[s_ctx + PC_IS_IMP]
			t1 = mem64[state + sapphire.ST_OUT_FMT]
			t0 |= t1
			if t0 ~= 0 then
				a0 = mem64[s_ctx + PC_CUR_REG]
				if a0 <s 0 then
					a0 = mem64[s_ctx + PC_FILE]
					a1 = mem64[s_tok + sapphire.TK_LINE]
					addr.near @a2, _m_imp_placed
					invoke sys.diag_err
					goto .pft_skip_line
				end
				invoke reg_ptr
				t0 = mem64[r0 + sapphire.RG_ATTRS]
				t0 &= 8
				if t0 ~= 0 then
					a0 = mem64[s_ctx + PC_FILE]
					a1 = mem64[s_tok + sapphire.TK_LINE]
					addr.near @a2, _m_in_nobits
					invoke sys.diag_err
					goto .pft_skip_line
				end
			end
			t0 = mem64[s_ctx + PC_POS]
			t0 += 1
			mem64[s_ctx + PC_POS] = t0
			mem64[stack + frame.args + PDA_WIDTH] = s_tmp
			t0 = mem64[s_ctx + PC_TOKS]
			mem64[stack + frame.args + PDA_TOKS] = t0
			t0 = mem64[s_ctx + PC_NTOKS]
			mem64[stack + frame.args + PDA_NTOKS] = t0
			t0 = s_ctx
			t0 += PC_POS
			mem64[stack + frame.args + PDA_POS_PTR] = t0
			t0 = mem64[s_ctx + PC_FILE]
			mem64[stack + frame.args + PDA_FILE] = t0
			t0 = mem64[s_tok + sapphire.TK_LINE]
			mem64[stack + frame.args + PDA_LINE] = t0
			t0 = mem64[s_ctx + PC_MID]
			mem64[stack + frame.args + PDA_MID] = t0
			t0 = mem64[s_ctx + PC_SCOPE]
			mem64[stack + frame.args + PDA_SCOPE] = t0
			addr_stack @a0, frame.args
			if s_tmp2 == 0 then
				invoke parse_data_stmt
			else
				invoke parse_float_data_stmt
			end
			goto .pft_loop

			.pft_dir_dba:
			t0 = mem64[s_ctx + PC_POS]
			t0 += 1
			mem64[s_ctx + PC_POS] = t0
			t0 = mem64[s_ctx + PC_MID]
			mem64[stack + frame.args + core_decl.DBA_MOD] = t0
			t0 = mem64[s_ctx + PC_SCOPE]
			mem64[stack + frame.args + core_decl.DBA_SCOPE] = t0
			t0 = mem64[s_ctx + PC_BITS]
			mem64[stack + frame.args + core_decl.DBA_BITS] = t0
			t0 = mem64[s_ctx + PC_TOKS]
			mem64[stack + frame.args + core_decl.DBA_TOKS] = t0
			t0 = mem64[s_ctx + PC_NTOKS]
			mem64[stack + frame.args + core_decl.DBA_NTOKS] = t0
			t0 = s_ctx
			t0 += PC_POS
			mem64[stack + frame.args + core_decl.DBA_POS_PTR] = t0
			t0 = mem64[s_ctx + PC_FILE]
			mem64[stack + frame.args + core_decl.DBA_FILE] = t0
			t0 = mem64[s_tok + sapphire.TK_LINE]
			mem64[stack + frame.args + core_decl.DBA_KW_LINE] = t0
			addr_stack @a0, frame.args
			if s_tmp == 0 then
				invoke core_decl.parse_struct_decl
			elseif s_tmp == 1 then
				invoke core_decl.parse_enum_decl
			else
				invoke core_decl.parse_bitfield_decl
			end
			goto .pft_loop

			.pft_skip_line:
			a0 = mem64[s_ctx + PC_TOKS]
			a1 = mem64[s_ctx + PC_NTOKS]
			a2 = s_ctx
			a2 += PC_POS
			invoke skip_eol
			goto .pft_loop

			.pft_done:
			s_tmp = mem64[s_ctx + PC_CUR_FRAME]
			t0 = mem64[s_tmp + frames.FR_ACTIVE]
			if t0 ~= 0 then
				a0 = mem64[s_ctx + PC_FILE]
				a1 = mem64[s_tmp + frames.FR_LINE]
				addr.near @a2, _m_fr_eof
				invoke sys.diag_err
				t0 = 0
				mem64[state + sapphire.ST_ACT_FRAME] = t0
			end
			t0 = mem64[s_ctx + PC_CUR_REG]
			if t0 >=s 0 then
				t1 = mem64[stack + frame.cond_state]
				if t1 == 0 then
					t1 = mem64[s_ctx + PC_REG_LINE]
					if t1 ~= 0 then
						a0 = mem64[s_ctx + PC_FILE]
						a1 = t1
						addr.near @a2, _m_reg_eof
						invoke sys.diag_err
						t0 = -1
						mem64[state + sapphire.ST_ACT_REG] = t0
					end
				end
			end
			t1 = mem64[stack + frame.cond_state]
			if t1 ~= 0 then
				t0 = mem64[s_ctx + PC_COND_LEN]
				mem64[t1 + CS_COND_LEN] = t0
				t0 = mem64[s_ctx + PC_SKIP_D]
				mem64[t1 + CS_SKIP_D] = t0
			else
				t0 = mem64[s_ctx + PC_COND_LEN]
				if t0 ~= 0 then
					t0 -= 1
					a0 = CF_SIZE
					a0 *= t0
					a1 = mem64[s_ctx + PC_CONDS]
					a0 += a1
					a1 = mem64[a0 + CF_LINE]
					a0 = mem64[s_ctx + PC_FILE]
					addr.near @a2, _m_cond_eof
					invoke sys.diag_err
				end
			end
		end
		ret
	end

// ============================================================================
// Data & Float Data Statement Parsers (ParseDataArgs*)
// ============================================================================

// parse_data_stmt(args: ParseDataArgs*)
parse_data_stmt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_args @ abi.s0, s_items @ abi.s1, s_cnt @ abi.s2, s_w @ abi.s3, s_tok @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(item_p: u64, cap: u64, on_stack: u64, items_buf: u8[3584]), align 16
			s_args = a0
			s_w = mem64[s_args + PDA_WIDTH]
			addr_stack @s_items, frame.items_buf
			t0 = 112
			mem64[stack + frame.cap] = t0
			t0 = 1
			mem64[stack + frame.on_stack] = t0
			s_cnt = 0

			t0 = mem64[s_args + PDA_POS_PTR]
			t0 = mem64[t0]
			t1 = mem64[s_args + PDA_NTOKS]
			if t0 >=s t1 then
				goto .pds_empty
			end
			a0 = mem64[s_args + PDA_TOKS]
			a1 = t0
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 == sapphire.TOK_NEWLINE then
				goto .pds_empty
			end
			if t0 == sapphire.TOK_EOF then
				goto .pds_empty
			end

			.pds_item_lp:
			t0 = mem64[stack + frame.cap]
			if s_cnt >=u t0 then
				t0 <<= 1
				if t0 <u 256 then
					t0 = 256
				end
				mem64[stack + frame.cap] = t0
				a0 = t0
				a0 <<= 5
				invoke sys.alloc
				a1 = s_items
				a2 = r0
				s_items = r0
				a3 = s_cnt
				a3 <<= 5
				while a3 ~= 0 do
					t0 = mem64[a1]
					mem64[a2] = t0
					a1 += 8
					a2 += 8
					a3 -= 8
				end
				t0 = 0
				mem64[stack + frame.on_stack] = t0
			end
			t0 = mem64[s_args + PDA_POS_PTR]
			a1 = mem64[t0]
			a0 = mem64[s_args + PDA_TOKS]
			invoke lexer.tok_ptr
			s_tok = r0
			t0 = sapphire.DI_SIZE
			t0 *= s_cnt
			t0 += s_items
			mem64[stack + frame.item_p] = t0
			t1 = mem64[s_tok + sapphire.TK_KIND]
			if t1 == sapphire.TOK_STRING then
				if s_w >u 1 then
					a0 = mem64[s_args + PDA_FILE]
					a1 = mem64[s_tok + sapphire.TK_LINE]
					addr.near @a2, _pds_m_str_w
					invoke sys.diag_err
					goto .pds_fail_skip
				end
				t1 = 1
				mem64[t0 + sapphire.DI_KIND] = t1
				t1 = mem64[s_tok + sapphire.TK_LINE]
				mem64[t0 + sapphire.DI_LINE] = t1
				t1 = mem64[s_tok + sapphire.TK_TEXT]
				mem64[t0 + sapphire.DI_PTR] = t1
				t1 = mem64[s_tok + sapphire.TK_LO]
				mem64[t0 + sapphire.DI_LEN] = t1
				s_cnt += 1
				t0 = mem64[s_args + PDA_POS_PTR]
				t1 = mem64[t0]
				t1 += 1
				mem64[t0] = t1
			else
				a0 = mem64[s_args + PDA_TOKS]
				a1 = mem64[s_args + PDA_NTOKS]
				a2 = mem64[s_args + PDA_POS_PTR]
				a3 = mem64[s_args + PDA_FILE]
				invoke expr.parse
				if r0 == 0 then
					goto .pds_fail_skip
				end
				t0 = mem64[stack + frame.item_p]
				t1 = 0
				mem64[t0 + sapphire.DI_KIND] = t1
				t1 = mem64[s_tok + sapphire.TK_LINE]
				mem64[t0 + sapphire.DI_LINE] = t1
				mem64[t0 + sapphire.DI_PTR] = r0
				s_cnt += 1
			end

			t0 = mem64[s_args + PDA_POS_PTR]
			t0 = mem64[t0]
			t1 = mem64[s_args + PDA_NTOKS]
			if t0 <s t1 then
				a0 = mem64[s_args + PDA_TOKS]
				a1 = t0
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 == sapphire.TOK_COMMA then
					t0 = mem64[s_args + PDA_POS_PTR]
					t1 = mem64[t0]
					t1 += 1
					mem64[t0] = t1
					goto .pds_item_lp
				end
			end

			// If width == 0 (cstr), append trailing NUL byte and set width = 1
			if s_w == 0 then
				t0 = mem64[stack + frame.cap]
				if s_cnt >=u t0 then
					t0 <<= 1
					if t0 <u 256 then
						t0 = 256
					end
					mem64[stack + frame.cap] = t0
					a0 = t0
					a0 <<= 5
					invoke sys.alloc
					a1 = s_items
					a2 = r0
					s_items = r0
					a3 = s_cnt
					a3 <<= 5
					while a3 ~= 0 do
						t0 = mem64[a1]
						mem64[a2] = t0
						a1 += 8
						a2 += 8
						a3 -= 8
					end
					t0 = 0
					mem64[stack + frame.on_stack] = t0
				end
				t0 = sapphire.DI_SIZE
				t0 *= s_cnt
				t0 += s_items
				t1 = 1
				mem64[t0 + sapphire.DI_KIND] = t1
				mem64[t0 + sapphire.DI_LEN] = t1
				t1 = mem64[s_args + PDA_LINE]
				mem64[t0 + sapphire.DI_LINE] = t1
				addr.near @t1, _pds_cstr_nul
				mem64[t0 + sapphire.DI_PTR] = t1
				s_cnt += 1
				s_w = 1
			end
			a0 = mem64[s_args + PDA_TOKS]
			a1 = mem64[s_args + PDA_NTOKS]
			a2 = mem64[s_args + PDA_POS_PTR]
			a3 = mem64[s_args + PDA_FILE]
			invoke expect_eol
			invoke mark_org_blocked
			t0 = mem64[stack + frame.on_stack]
			if t0 ~= 0 then
				a0 = s_cnt
				a0 <<= 5
				invoke sys.alloc
				a1 = s_items
				a2 = r0
				s_items = r0
				a3 = s_cnt
				a3 <<= 5
				while a3 ~= 0 do
					t0 = mem64[a1]
					mem64[a2] = t0
					a1 += 8
					a2 += 8
					a3 -= 8
				end
			end
			a0 = sapphire.STMT_DATA
			a1 = mem64[s_args + PDA_FILE]
			a2 = mem64[s_args + PDA_LINE]
			a3 = mem64[s_args + PDA_MID]
			a4 = mem64[s_args + PDA_SCOPE]
			a5 = 64
			invoke add_stmt
			mem64[r0 + sapphire.SN_ARG1] = s_w
			mem64[r0 + sapphire.SN_ARG2] = s_items
			mem64[r0 + sapphire.SN_ARG3] = s_cnt
			goto .pds_ret

			.pds_empty:
			a0 = mem64[s_args + PDA_FILE]
			a1 = mem64[s_args + PDA_LINE]
			addr.near @a2, _pds_m_empty
			invoke sys.diag_err
			.pds_fail_skip:
			a0 = mem64[s_args + PDA_TOKS]
			a1 = mem64[s_args + PDA_NTOKS]
			a2 = mem64[s_args + PDA_POS_PTR]
			invoke skip_eol
			.pds_ret:
		end
		ret
	end
_pds_m_empty:  byte "data directive requires at least one value", 0
_pds_cstr_nul: byte 0
_pds_m_str_w:  byte "string literals are only allowed in 'byte' directives", 0
align 4

// parse_float_data_stmt(args: ParseDataArgs*)
parse_float_data_stmt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_args @ abi.s0, s_items @ abi.s1, s_cnt @ abi.s2, s_w @ abi.s3, s_neg @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tok_p: u64, bits_v: u64, cap: u64, on_stack: u64, items_buf: u8[3584]), align 16
			s_args = a0
			s_w = mem64[s_args + PDA_WIDTH]
			addr_stack @s_items, frame.items_buf
			t0 = 112
			mem64[stack + frame.cap] = t0
			t0 = 1
			mem64[stack + frame.on_stack] = t0
			s_cnt = 0

			t0 = mem64[s_args + PDA_POS_PTR]
			t0 = mem64[t0]
			t1 = mem64[s_args + PDA_NTOKS]
			if t0 >=s t1 then
				goto .pf_empty
			end
			a0 = mem64[s_args + PDA_TOKS]
			a1 = t0
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 == sapphire.TOK_NEWLINE then
				goto .pf_empty
			end
			if t0 == sapphire.TOK_EOF then
				goto .pf_empty
			end

			.pf_lp:
			t0 = mem64[stack + frame.cap]
			if s_cnt >=u t0 then
				t0 <<= 1
				if t0 <u 256 then
					t0 = 256
				end
				mem64[stack + frame.cap] = t0
				a0 = t0
				a0 <<= 5
				invoke sys.alloc
				a1 = s_items
				a2 = r0
				s_items = r0
				a3 = s_cnt
				a3 <<= 5
				while a3 ~= 0 do
					t0 = mem64[a1]
					mem64[a2] = t0
					a1 += 8
					a2 += 8
					a3 -= 8
				end
				t0 = 0
				mem64[stack + frame.on_stack] = t0
			end
			s_neg = 0
			t0 = mem64[s_args + PDA_POS_PTR]
			t0 = mem64[t0]
			t1 = mem64[s_args + PDA_NTOKS]
			if t0 >=s t1 then
				goto .pf_bad
			end
			a0 = mem64[s_args + PDA_TOKS]
			a1 = t0
			invoke lexer.tok_ptr
			t0 = mem64[r0 + sapphire.TK_KIND]
			if t0 == sapphire.TOK_MINUS then
				s_neg = 1
				goto .pf_sgn_adv
			end
			if t0 == sapphire.TOK_PLUS then
				.pf_sgn_adv:
				t0 = mem64[s_args + PDA_POS_PTR]
				t1 = mem64[t0]
				t1 += 1
				mem64[t0] = t1
				t0 = mem64[s_args + PDA_NTOKS]
				if t1 >=s t0 then
					goto .pf_bad
				end
				a0 = mem64[s_args + PDA_TOKS]
				a1 = t1
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
			end

			mem64[stack + frame.tok_p] = r0
			if t0 == sapphire.TOK_FLOAT then
				a0 = mem64[r0 + sapphire.TK_TEXT]
				if s_w == 4 then
					a1 = 1
				else
					a1 = 0
				end
				invoke ieee.parse_float_bits
				if r1 == 0 then
					goto .pf_bad
				end
				goto .pf_sgn
			end
			if t0 == sapphire.TOK_INT then
				a0 = mem64[r0 + sapphire.TK_LO]
				if s_w == 4 then
					a1 = 1
				else
					a1 = 0
				end
				a2 = 0
				invoke ieee.u64_to_fp_bits
				goto .pf_sgn
			end
			if t0 ~= sapphire.TOK_IDENT then
				goto .pf_bad
			end

			// inf / nan
			a0 = mem64[r0 + sapphire.TK_TEXT]
			addr.near @a1, _pf_s_inf
			invoke sys.strcaseeq
			if r0 ~= 0 then
				if s_w == 4 then
					movi @r0, 0x7f800000
				else
					movi @r0, 0x7ff0000000000000
				end
				goto .pf_sgn
			end
			t0 = mem64[stack + frame.tok_p]
			a0 = mem64[t0 + sapphire.TK_TEXT]
			addr.near @a1, _pf_s_nan
			invoke sys.strcaseeq
			if r0 == 0 then
				goto .pf_bad
			end
			if s_w == 4 then
				movi @r0, 0x7fc00000
			else
				movi @r0, 0x7ff8000000000000
			end

			.pf_sgn:
			if s_neg ~= 0 then
				if s_w == 4 then
					movi @t0, 0x80000000
				else
					movi @t0, 0x8000000000000000
				end
				r0 ~= t0
			end
			mem64[stack + frame.bits_v] = r0
			a0 = sapphire.EX_SIZE
			invoke sys.alloc
			t0 = sapphire.EXPR_INT
			mem32[r0 + sapphire.EX_KIND] = t0:32
			t0 = mem64[stack + frame.tok_p]
			t1 = mem64[t0 + sapphire.TK_LINE]
			mem64[r0 + sapphire.EX_LINE] = t1
			t0 = mem64[stack + frame.bits_v]
			mem64[r0 + sapphire.EX_LO] = t0
			t0 = 0
			mem64[r0 + sapphire.EX_HI] = t0
			t0 = mem64[s_args + PDA_FILE]
			mem64[r0 + sapphire.EX_FILE] = t0

			a1 = sapphire.DI_SIZE
			a1 *= s_cnt
			a1 += s_items
			t0 = 0
			mem64[a1 + sapphire.DI_KIND] = t0
			mem64[a1 + sapphire.DI_LINE] = t1
			mem64[a1 + sapphire.DI_PTR] = r0
			s_cnt += 1

			t0 = mem64[s_args + PDA_POS_PTR]
			t1 = mem64[t0]
			t1 += 1
			mem64[t0] = t1
			t0 = mem64[s_args + PDA_NTOKS]
			if t1 <s t0 then
				a0 = mem64[s_args + PDA_TOKS]
				a1 = t1
				invoke lexer.tok_ptr
				t0 = mem64[r0 + sapphire.TK_KIND]
				if t0 == sapphire.TOK_COMMA then
					t0 = mem64[s_args + PDA_POS_PTR]
					t1 = mem64[t0]
					t1 += 1
					mem64[t0] = t1
					goto .pf_lp
				end
			end

			a0 = mem64[s_args + PDA_TOKS]
			a1 = mem64[s_args + PDA_NTOKS]
			a2 = mem64[s_args + PDA_POS_PTR]
			a3 = mem64[s_args + PDA_FILE]
			invoke expect_eol
			invoke mark_org_blocked
			t0 = mem64[stack + frame.on_stack]
			if t0 ~= 0 then
				a0 = s_cnt
				a0 <<= 5
				invoke sys.alloc
				a1 = s_items
				a2 = r0
				s_items = r0
				a3 = s_cnt
				a3 <<= 5
				while a3 ~= 0 do
					t0 = mem64[a1]
					mem64[a2] = t0
					a1 += 8
					a2 += 8
					a3 -= 8
				end
			end
			a0 = sapphire.STMT_DATA
			a1 = mem64[s_args + PDA_FILE]
			a2 = mem64[s_args + PDA_LINE]
			a3 = mem64[s_args + PDA_MID]
			a4 = mem64[s_args + PDA_SCOPE]
			a5 = 64
			invoke add_stmt
			mem64[r0 + sapphire.SN_ARG1] = s_w
			mem64[r0 + sapphire.SN_ARG2] = s_items
			mem64[r0 + sapphire.SN_ARG3] = s_cnt
			goto .pf_ret

			.pf_empty:
			a0 = mem64[s_args + PDA_FILE]
			a1 = mem64[s_args + PDA_LINE]
			addr.near @a2, _pf_m_empty
			invoke sys.diag_err
			goto .pf_skip
			.pf_bad:
			a0 = mem64[s_args + PDA_FILE]
			a1 = mem64[s_args + PDA_LINE]
			addr.near @a2, _pf_m_bad
			invoke sys.diag_err
			.pf_skip:
			a0 = mem64[s_args + PDA_TOKS]
			a1 = mem64[s_args + PDA_NTOKS]
			a2 = mem64[s_args + PDA_POS_PTR]
			invoke skip_eol
			.pf_ret:
		end
		ret
	end
_pf_s_inf:   byte "inf", 0
_pf_s_nan:   byte "nan", 0
_pf_m_empty: byte "f32/f64 directive requires at least one value", 0
_pf_m_bad:   byte "expected floating-point literal, integer, 'inf', or 'nan' in f32/f64", 0
align 4

// ============================================================================
// Address Region Layout
// ============================================================================

// Darwin GUI linkedit bytes share BSS file offsets, but occupy a disjoint VM segment.
contract _lar_linkedit
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
_lar_linkedit:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let index @ abi.s0, reg @ abi.s1, length @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			index := a0
		.loop:
			if index <s 0 then
				goto .no
			end
			a0 := index
			invoke reg_ptr
			reg := r0
			a0 = mem64[reg + sapphire.RG_NAME]
			addr.near @a1, _m_lar_linkedit
			invoke sys.streq
			if r0 ~= 0 then
				goto .host
			end
			a0 = mem64[reg + sapphire.RG_NAME]
			addr.near @a1, _m_lar_linkedit_metal
			invoke sys.streq
			if r0 ~= 0 then
				goto .host
			end
			a0 = mem64[reg + sapphire.RG_NAME]
			addr.near @a1, _m_lar_fixups
			invoke sys.streq
			if r0 ~= 0 then
				goto .macho
			end
			a0 = mem64[reg + sapphire.RG_NAME]
			addr.near @a1, _m_lar_fixups_metal
			invoke sys.streq
			if r0 ~= 0 then
				goto .macho
			end
			goto .parent
		.macho:
			a0 = mem64[reg + sapphire.RG_MOD]
			invoke mod_ptr
			a0 = mem64[r0 + sapphire.MOD_PATH]
			invoke sys.strlen
			if r0 <u 19 then
				goto .parent
			end
			length := r0
			a0 = mem64[reg + sapphire.RG_MOD]
			invoke mod_ptr
			a0 = mem64[r0 + sapphire.MOD_PATH]
			length -= 19
			a0 += length
			addr.near @a1, _m_lar_macho
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
			goto .parent
		.host:
			a0 = mem64[reg + sapphire.RG_MOD]
			invoke mod_ptr
			a0 = mem64[r0 + sapphire.MOD_PATH]
			invoke sys.strlen
			if r0 <u 16 then
				goto .parent
			end
			length := r0
			a0 = mem64[reg + sapphire.RG_MOD]
			invoke mod_ptr
			a0 = mem64[r0 + sapphire.MOD_PATH]
			length -= 16
			a0 += length
			addr.near @a1, _m_lar_host
			invoke sys.streq
			if r0 ~= 0 then
				goto .yes
			end
		.parent:
			index = mem64[reg + sapphire.RG_GC_OWNER]
			if index == 0 then
				goto .no
			end
			index -= 1
			goto .loop
		.yes:
			r0 = 1
			goto .done
		.no:
			r0 = 0
		.done:
		end
		ret
	end

// layout_address_regions() -> ok(1/0)
layout_address_regions:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_i @ abi.s0, s_reg @ abi.s1, s_cur @ abi.s2, s_stmts @ abi.s3, s_j @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(rlen: u64, sv_mod: u64, sv_scope: u64, base_a: u64, slen: u64, st_p: u64, prior: u64), align 16
			t0 = mem64[state + sapphire.ST_REG_LEN]
			mem64[stack + frame.rlen] = t0
			s_i = 0
			.lar_outer:
			t0 = mem64[stack + frame.rlen]
			if s_i <s t0 then
				a0 = s_i
				invoke reg_ptr
				s_reg = r0
				t0 = mem64[s_reg + sapphire.RG_ATTRS]
				t0 &= sapphire.REG_ATTR_ADDRESS
				if t0 == 0 then
					goto .lar_next
				end
				t0 = mem64[s_reg + sapphire.RG_FROM_IMP]
				if t0 ~= 0 then
					goto .lar_next
				end
				a0 = mem64[s_reg + sapphire.RG_ADDR_EXPR]
				if a0 == 0 then
					r0 = 0
					goto .lar_ret
				end
				t0 = mem64[state + sapphire.ST_CUR_MOD]
				mem64[stack + frame.sv_mod] = t0
				t0 = mem64[state + sapphire.ST_CUR_SCOPE]
				mem64[stack + frame.sv_scope] = t0
				mem64[state + sapphire.ST_EVAL_REGION] = s_i
				t0 = mem64[s_reg + sapphire.RG_ADDR_MOD]
				mem64[state + sapphire.ST_CUR_MOD] = t0
				t0 = mem64[s_reg + sapphire.RG_ADDR_SCOPE]
				mem64[state + sapphire.ST_CUR_SCOPE] = t0
				invoke expr.eval
				t0 = mem64[stack + frame.sv_mod]
				mem64[state + sapphire.ST_CUR_MOD] = t0
				t0 = mem64[stack + frame.sv_scope]
				mem64[state + sapphire.ST_CUR_SCOPE] = t0
				if a3 == 0 then
					r0 = 0
					goto .lar_ret
				end
				t0 = a2
				t0 &= sapphire.EVF_UNRES
				if t0 ~= 0 then
					a0 = 0
					a1 = 0
					addr.near @a2, _m_lar_unres
					invoke sys.diag_err
					r0 = 0
					goto .lar_ret
				end
				s_cur = r0
				mem64[stack + frame.base_a] = s_cur
				s_stmts = mem64[s_reg + sapphire.RG_STMTS]
				t0 = mem64[s_reg + sapphire.RG_STMT_LEN]
				mem64[stack + frame.slen] = t0
				s_j = 0
				.lar_inner:
				t0 = mem64[stack + frame.slen]
				if s_j <s t0 then
					a0 = sapphire.SN_SIZE
					a0 *= s_j
					a0 += s_stmts
					mem64[stack + frame.st_p] = a0
					t0:32 = mem32[a0 + sapphire.SN_KIND]
					if t0 == 0 then
						t1 = s_j
						t1 += 1
						a1 = mem64[stack + frame.slen]
						if t1 <s a1 then
							a1 = sapphire.SN_SIZE
							a1 *= t1
							a1 += s_stmts
							t0:32 = mem32[a1 + sapphire.SN_KIND]
							if t0 == sapphire.STMT_RESERVE then
								t0 = mem64[a1 + sapphire.SN_ARG2]
								t1 = t0
								t1 -= 1
								t1 &= s_cur
								if t1 ~= 0 then
									a1 = t0
									a1 -= t1
									t0 = -1
									t0 -= s_cur
									if a1 >u t0 then
										goto .lar_overflow
									end
									s_cur += a1
								end
							end
						end
						a0 = mem64[a0 + sapphire.SN_ARG1]
						invoke sym_ptr
						mem64[r0 + sapphire.SM_ADDR] = s_cur
						t0 = 1
						mem64[r0 + sapphire.SM_ADDR_DEF] = t0
						a0 = mem64[stack + frame.st_p]
						mem64[a0 + sapphire.SN_OFFSET] = s_cur
					elseif t0 == sapphire.STMT_RESERVE then
						t0 = mem64[a0 + sapphire.SN_ARG2]
						t1 = t0
						t1 -= 1
						t1 &= s_cur
						if t1 ~= 0 then
							a1 = t0
							a1 -= t1
							t0 = -1
							t0 -= s_cur
							if a1 >u t0 then
								goto .lar_overflow
							end
							s_cur += a1
						end
						t0 = mem64[a0 + sapphire.SN_ARG1]
						mem64[a0 + sapphire.SN_OFFSET] = s_cur
						mem64[a0 + sapphire.SN_SIZE_B] = t0
						t1 = -1
						t1 -= s_cur
						if t0 >u t1 then
							goto .lar_overflow
						end
						s_cur += t0
					elseif t0 == sapphire.STMT_ALIGN then
						t0 = mem64[a0 + sapphire.SN_ARG1]
						a1 = 0
						if t0 ~= 0 then
							t1 = t0
							t1 -= 1
							t1 &= s_cur
							if t1 ~= 0 then
								a1 = t0
								a1 -= t1
								t0 = -1
								t0 -= s_cur
								if a1 >u t0 then
									goto .lar_overflow
								end
								s_cur += a1
							end
						end
						mem64[a0 + sapphire.SN_OFFSET] = s_cur
						mem64[a0 + sapphire.SN_SIZE_B] = a1
					elseif t0 == sapphire.STMT_ANCHOR then
						a0 = mem64[a0 + sapphire.SN_ARG1]
						invoke sym_ptr
						mem64[r0 + sapphire.SM_ADDR] = s_cur
						t0 = 1
						mem64[r0 + sapphire.SM_ADDR_DEF] = t0
						a0 = mem64[stack + frame.st_p]
						mem64[a0 + sapphire.SN_OFFSET] = s_cur
					else
						a1 = mem64[a0 + sapphire.SN_LINE]
						a0 = mem64[a0 + sapphire.SN_FILE]
						addr.near @a2, _m_lar_bad
						invoke sys.diag_err
						r0 = 0
						goto .lar_ret
					end
					s_j += 1
					goto .lar_inner
				end
				t0 = s_cur
				t1 = mem64[stack + frame.base_a]
				t0 -= t1
				mem64[s_reg + sapphire.RG_DATA_LEN] = t0
				if t0 == 0 then
					goto .lar_next
				end
				s_j = 0
			.lar_prior:
				if s_j >=s s_i then
					goto .lar_file
				end
				a0 = s_j
				invoke reg_ptr
				s_stmts = r0
				t0 = mem64[s_stmts + sapphire.RG_ATTRS]
				t0 &= sapphire.REG_ATTR_ADDRESS
				if t0 == 0 then
					goto .lar_prior_next
				end
				t0 = mem64[s_stmts + sapphire.RG_FROM_IMP]
				if t0 ~= 0 then
					goto .lar_prior_next
				end
				t0 = mem64[s_stmts + sapphire.RG_DATA_LEN]
				if t0 == 0 then
					goto .lar_prior_next
				end
				t0 = mem64[s_stmts + sapphire.RG_ADDR_MOD]
				mem64[state + sapphire.ST_CUR_MOD] = t0
				t0 = mem64[s_stmts + sapphire.RG_ADDR_SCOPE]
				mem64[state + sapphire.ST_CUR_SCOPE] = t0
				mem64[state + sapphire.ST_EVAL_REGION] = s_j
				a0 = mem64[s_stmts + sapphire.RG_ADDR_EXPR]
				invoke expr.eval
				mem64[stack + frame.prior] = r0
				t0 = mem64[stack + frame.sv_mod]
				mem64[state + sapphire.ST_CUR_MOD] = t0
				t0 = mem64[stack + frame.sv_scope]
				mem64[state + sapphire.ST_CUR_SCOPE] = t0
				mem64[state + sapphire.ST_EVAL_REGION] = s_i
				t0 = mem64[stack + frame.prior]
				t1 = mem64[s_stmts + sapphire.RG_DATA_LEN]
				a1 = -1
				a1 -= t0
				if t1 >u a1 then
					goto .lar_overflow
				end
				t1 += t0
				t0 = mem64[stack + frame.base_a]
				if t0 >=u t1 then
					goto .lar_prior_next
				end
				t0 = mem64[stack + frame.prior]
				if t0 >=u s_cur then
					goto .lar_prior_next
				end
				goto .lar_overlap
			.lar_prior_next:
				s_j += 1
				goto .lar_prior
			.lar_file:
				t0 = mem64[state + sapphire.ST_OUT_FMT]
				if t0 ~= sapphire.FMT_RAW then
					goto .lar_next
				end
				s_j = 0
			.lar_file_loop:
				t0 = mem64[state + sapphire.ST_STMT_LEN]
				if s_j >=s t0 then
					goto .lar_next
				end
				t0 = mem64[state + sapphire.ST_STMTS]
				a0 = sapphire.SN_SIZE
				a0 *= s_j
				s_stmts = t0
				s_stmts += a0
				t0 = mem64[s_stmts + sapphire.SN_SIZE_B]
				if t0 == 0 then
					goto .lar_file_next
				end
				t0 = mem64[s_stmts + sapphire.SN_SRC_REG]
				if t0 >=s 0 then
					a0 := t0
					invoke reg_ptr
					t0 = mem64[r0 + sapphire.RG_ATTRS]
					t0 &= sapphire.REG_ATTR_NOBITS
					if t0 ~= 0 then
						goto .lar_file_next
					end
					t0 = mem64[state + sapphire.ST_ABI]
					if t0 == sapphire.ABI_DARWIN_X64 then
						goto .lar_linkedit
					end
					if t0 == sapphire.ABI_DARWIN_A64 then
					.lar_linkedit:
						a0 = mem64[s_stmts + sapphire.SN_SRC_REG]
						invoke _lar_linkedit
						if r0 ~= 0 then
							goto .lar_file_next
						end
					end
				end
				t0 = mem64[s_stmts + sapphire.SN_OFFSET]
				t1 = mem64[state + sapphire.ST_ORG]
				a1 = -1
				a1 -= t1
				if t0 >u a1 then
					goto .lar_overflow
				end
				t0 += t1
				mem64[stack + frame.prior] = t0
				t1 = mem64[s_stmts + sapphire.SN_SIZE_B]
				a1 = -1
				a1 -= t0
				if t1 >u a1 then
					goto .lar_overflow
				end
				t1 += t0
				t0 = mem64[stack + frame.base_a]
				if t0 >=u t1 then
					goto .lar_file_next
				end
				t0 = mem64[stack + frame.prior]
				if t0 >=u s_cur then
					goto .lar_file_next
				end
				goto .lar_overlap
			.lar_file_next:
				s_j += 1
				goto .lar_file_loop
			.lar_overflow:
				a0 = mem64[s_reg + sapphire.RG_ADDR_EXPR]
				a1 = mem64[a0 + sapphire.EX_LINE]
				a0 = mem64[a0 + sapphire.EX_FILE]
				addr.near @a2, _m_lar_overflow
				invoke sys.diag_err
				r0 = 0
				goto .lar_ret
			.lar_overlap:
				a0 = mem64[s_reg + sapphire.RG_ADDR_EXPR]
				a1 = mem64[a0 + sapphire.EX_LINE]
				a0 = mem64[a0 + sapphire.EX_FILE]
				addr.near @a2, _m_lar_overlap
				invoke sys.diag_err
				r0 = 0
				goto .lar_ret
				.lar_next:
				s_i += 1
				goto .lar_outer
			end
			r0 = 1
			.lar_ret:
			t0 = -1
			mem64[state + sapphire.ST_EVAL_REGION] = t0
		end
		ret
	end
_m_lar_unres: byte "unresolved expression in 'address=' region base", 0
_m_lar_bad:   byte "unsupported statement inside 'address=' region", 0
_m_lar_overlap: byte "overlapping address regions or file-backed placement", 0
_m_lar_overflow: byte "address region layout overflow (u64 address range)", 0
_m_lar_linkedit: byte "linkedit_gui", 0
_m_lar_linkedit_metal: byte "linkedit_gui_metal", 0
_m_lar_host: byte "std/host_exe.asm", 0
_m_lar_fixups: byte "fixups_cocoa", 0
_m_lar_fixups_metal: byte "fixups_metal_cocoa", 0
_m_lar_macho: byte "std/macho64_exe.asm", 0

// ============================================================================
// Shared Keyword & Diagnostic String Tables
// ============================================================================

_kw_do:         byte "do", 0
_kw_native:     byte "native", 0
_kw_bits:       byte "bits", 0
_kw_org:        byte "org", 0
_kw_byte:       byte "byte", 0
_kw_cstr:       byte "cstr", 0
_kw_incbin:     byte "incbin", 0
_kw_word:       byte "word", 0
_kw_dword:      byte "dword", 0
_kw_qword:      byte "qword", 0
_kw_f32:        byte "f32", 0
_kw_f64:        byte "f64", 0
_kw_fill:       byte "fill", 0
_kw_align:      byte "align", 0
_kw_nop:        byte "nop", 0
_kw_padto:      byte "padto", 0
_kw_reserve:    byte "reserve", 0
_kw_include:    byte "include", 0
_kw_import:     byte "import", 0
_kw_mod_ver:    byte "module_version", 0
_kw_exe_kind:   byte "exe_kind", 0
_kw_lib_id:     byte "library_id", 0
_kw_imp_lib:    byte "import_lib", 0
_kw_imp_sym:    byte "import_sym", 0
_kw_lib:        byte "lib", 0
_kw_relro:      byte "relro", 0
_kw_ro_rel:     byte "ro_rel", 0
_kw_require:    byte "require", 0
_kw_region:     byte "region", 0
_kw_emit:       byte "emit", 0
_kw_emit_once:  byte "emit_once", 0
_kw_once:       byte "once", 0
_kw_as:         byte "as", 0
_kw_struct:     byte "struct", 0
_kw_enum:       byte "enum", 0
_kw_bitfield:   byte "bitfield", 0
_kw_assert:     byte "assert", 0
_kw_contract:   byte "contract", 0
_kw_pin:        byte "pin", 0
_kw_frame:      byte "frame", 0
_kw_shader:     byte "shader", 0
_kw_export:     byte "export", 0
_kw_extern:     byte "extern", 0
_kw_link:       byte "link", 0
_kw_alias:      byte "alias", 0
_kw_dll_imp:    byte "dll_import", 0
_ka_function:   byte "function", 0
_ka_object:     byte "object", 0
_ka_weak:       byte "weak", 0
_ka_hidden:     byte "hidden", 0
_kw_if_arch:    byte "if_arch", 0
_kw_eif_arch:   byte "elseif_arch", 0
_kw_if_abi:     byte "if_abi", 0
_kw_eif_abi:    byte "elseif_abi", 0
_kw_if_gpu:     byte "if_gpu", 0
_kw_eif_gpu:    byte "elseif_gpu", 0
_kw_if_const:   byte "if_const", 0
_kw_eif_const:  byte "elseif_const", 0
_kw_else:       byte "else", 0
_kw_end:        byte "end", 0

_m_ib_str:      byte "incbin expects a string file path", 0
_m_ib_open:     byte "incbin cannot open file", 0
_m_res_bad:     byte "invalid reserve declaration (expected type[, align=N])", 0
_m_res_region:  byte "'reserve' requires an address or nobits region", 0
_m_reg_conf:    byte "conflicting attributes when reopening region", 0
_m_emit_addr:   byte "address region is non-emitting; reference its labels directly", 0
_m_alias_syn:   byte "malformed 'alias' directive (expected: alias <name> = [<mod>.]<target>)", 0
_m_org_obj:     byte "'org' is not allowed in relocatable object output", 0
_m_in_nobits:   byte "initialized data or instructions are not allowed inside a 'nobits' region", 0
_m_nobits_fill: byte "non-zero fill byte is not allowed inside a 'nobits' region", 0
_m_exp_syn:     byte "malformed 'export' or 'extern' directive", 0
_m_obj_only:    byte "'export'/'extern' requires '--emit obj'", 0
_m_ext_conf:    byte "conflicting 'extern' declaration", 0
_m_cond_eif:    byte "elseif_arch/elseif_const without matching open conditional", 0
_m_cond_else:   byte "else without matching open conditional", 0
_m_cond_end:    byte "end without matching open conditional or region", 0
_m_cond_eof:    byte "unterminated conditional block before EOF", 0
_m_emit_elf:    byte "region attributes (alloc/write/exec) cannot be represented in flat-binary output", 0
_m_imp_placed:  byte "placed statement or label is not allowed outside a 'region' in an imported module", 0
_m_imp_str:     byte "'import' expects a quoted file path", 0
_m_imp_in_reg:  byte "'import' is not allowed inside a 'region' block", 0
_m_mv_in_reg:   byte "'module_version' is not allowed inside a 'region' block", 0
_m_mv_dup:      byte "duplicate 'module_version' declaration in module", 0
_m_mv_comma:    byte "expected ',' in 'module_version <major>, <minor>, <patch>'", 0
_m_mv_rng:      byte "'module_version' component out of u16 range [0, 65535]", 0
_m_req_caret:   byte "expected '^<major>.<minor>[.<patch>]' after 'require' in 'import'", 0
_m_req_ver:     byte "invalid version in 'import ... require' (expected ^<major>.<minor>[.<patch>] with components in 0..65535)", 0
_m_req_pat:     byte "expected patch version integer (0..65535) after '.' in 'import ... require'", 0
_m_req_rng:     byte "version component out of u16 range [0, 65535] in 'import ... require'", 0
_m_exe_dir_fmt: byte "'exe_kind'/'library_id'/'import_lib'/'import_sym' requires '--emit exe' or '--emit exe-lib'", 0
_m_exe_in_reg:  byte "'exe_kind'/'library_id'/'import_lib' is not allowed inside a 'region' block", 0
_m_gk_syn:      byte "expected 'exe_kind lib[, \"<library_id>\"]'", 0
_m_lib_id_bad:  byte "library_id must be a non-empty string with no embedded NUL bytes", 0
_m_il_id:       byte "'import_lib' requires a non-empty library_id string with no embedded NUL bytes", 0
_m_il_syn:      byte "expected 'import_lib \"<library_id>\" as <alias> require ^<major>.<minor>[.<patch>]'", 0
_m_il_dup:      byte "duplicate 'import_lib' alias in module", 0
_m_il_req:      byte "'import_lib' requires 'require ^<major>.<minor>[.<patch>]'", 0
_m_is_relro:    byte "'import_sym' is only allowed inside a 'relro' region (SEG_RO_REL)", 0
_m_is_syn:      byte "expected 'import_sym <slot_label> = <alias>.<symbol>[, contract=<name>]'", 0
_m_is_alias:    byte "unknown library alias in 'import_sym' (declare with 'import_lib' first)", 0
_m_reg_nest:    byte "nested 'region' blocks are not allowed", 0
_m_reg_name:    byte "expected valid region name after 'region'", 0
_m_reg_reopen:  byte "cannot reopen region after it has already been emitted", 0
_m_reg_eof:     byte "unterminated 'region' block before EOF", 0
_m_emit_syn:    byte "'emit' expects a region name (e.g. 'emit mod.text' or 'emit text')", 0
_m_emit_plan_top: byte "link image section emit must appear at top level", 0
_m_emit_mod:    byte "unknown module in 'emit'", 0
_m_link_syn:    byte "malformed link directive (expected: link <mod>.<sym>[, ...] as <image>)", 0
_m_link_reg:    byte "link directive must appear at top level", 0
_m_link_mod:    byte "unknown module in link root", 0
_m_link_name:   byte "link plan name conflicts with an imported module", 0
_m_link_root:   byte "cannot register link plan root", 0
_m_emit_reg:    byte "unknown region in 'emit'", 0
_m_emit_self:   byte "cannot emit a region inside itself", 0
_m_emit_dup:    byte "region has already been emitted", 0
_m_fr_nest:     byte "nested 'frame' blocks are not allowed", 0
_m_fr_eof:      byte "unterminated 'frame' block before EOF", 0
_m_res_name:    byte "reserved register or directive name cannot be defined", 0
_m_dup_name:    byte "duplicate label or constant definition", 0
_m_loc_early:   byte "local label before first ordinary label", 0
_m_bits_a64:    byte "aarch64 only supports 'bits 64'", 0
_m_bits_bad:    byte "invalid bits mode (expected 16, 32, or 64)", 0
_m_org_root:    byte "'org' is only allowed in the root file", 0
_m_org_dup:     byte "'org' is allowed only once", 0
_m_org_late:    byte "'org' must appear before the first label, included file, or emitted byte", 0
_m_org_rng:     byte "'org' address out of 64-bit unsigned range", 0
_m_lay_neg:     byte "layout directive argument must be nonnegative", 0
_m_pow2:        byte "'align' boundary must be a positive power of two", 0
_m_fill_rng:    byte "fill value out of byte range [-128, 255]", 0
_m_inc_str:     byte "'include' expects a quoted file path", 0
_m_bad_st:      byte "unexpected token at start of statement", 0
align 4
