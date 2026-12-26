// Scoped Assembly Extensions (Core + Stage 1 + Stage 2 + Stage 3)
// Implements scoped-assembly-extensions.md for x86-64 and AArch64.
// Strictly macro-like expansion into native instructions & private labels.

// ExtCtx struct layout
struct ExtCtx
	toks:      u64
	ntoks:     u64
	pos_ptr:   u64
	mod_idx:   u64
	scope_ptr: u64
	bits:      u64
	file:      u64
	aliases:   u64              // array of {name(0), reg(8)}, stride 16, max 256
	alias_len: u64
	marks:     u64              // u64 scope mark stack, max 128
	mark_len:  u64
	loops:     u64              // array of {break_sym(0), cont_sym(8)}, stride 16, max 128
	loop_len:  u64
	portable:  u64              // 1 inside `do portable ... end`
	in_native: u64              // 1 inside active native arm
	cur_w32:   u64              // 1 when current statement uses `:32` view
	cur_frame: u64              // ActiveFrame* inside portable `frame ... end`
	end_line:  u64              // line number of last consumed `end`
	at_abi:    u64              // 0 = active ST_ABI, else counterpart ABI for @alias dry-run
	al_mask:   u64              // 6-bit cross-ABI reaching-writer mask + bit 6 = DEAD + bits 8..10 = ret clob + bits 12..14 = ret shared
	al_wname:  u64              // u64[6]: last writer alias name cstr per role bit
	al_wline:  u64              // u64[6]: last writer line per role bit
	al_loops:  u64              // loop alias-state stack, stride ALF_SIZE (128), max 128
	last_at:   u64              // alias cstr captured by parse_port_at_reg
	al_lbls:    u64             // pending forward-goto label-join table: {name(0), mask(8)}, stride 16, max 64
	al_lbl_len: u64             // number of entries in al_lbls
	last_term:  u64             // 1 if previous emitted statement was a terminator (ret/goto/break/continue/tail_invoke*)
	alias_refs: u64             // alias references; intersect with actual CFG operand reads
	alias_first: u64            // bare @alias in the first operand of a native instruction
end
assert ExtCtx.SIZE == 232

EC_TOKS      = ExtCtx.toks
EC_NTOKS     = ExtCtx.ntoks
EC_POS_PTR   = ExtCtx.pos_ptr
EC_MOD       = ExtCtx.mod_idx
EC_SCOPE_PTR = ExtCtx.scope_ptr
EC_BITS      = ExtCtx.bits
EC_FILE      = ExtCtx.file
EC_ALIASES   = ExtCtx.aliases
EC_ALIAS_LEN = ExtCtx.alias_len
EC_MARKS     = ExtCtx.marks
EC_MARK_LEN  = ExtCtx.mark_len
EC_LOOPS     = ExtCtx.loops
EC_LOOP_LEN  = ExtCtx.loop_len
EC_PORTABLE  = ExtCtx.portable
EC_NATIVE    = ExtCtx.in_native
EC_W32       = ExtCtx.cur_w32
EC_FRAME     = ExtCtx.cur_frame
EC_END_LINE  = ExtCtx.end_line
EC_AT_ABI    = ExtCtx.at_abi
EC_AL_MASK   = ExtCtx.al_mask
EC_AL_WNAME  = ExtCtx.al_wname
EC_AL_WLINE  = ExtCtx.al_wline
EC_AL_LOOPS  = ExtCtx.al_loops
EC_LAST_AT   = ExtCtx.last_at
EC_AL_LBLS   = ExtCtx.al_lbls
EC_AL_LBLLEN = ExtCtx.al_lbl_len
EC_LAST_TERM = ExtCtx.last_term
EC_ALIAS_REFS = ExtCtx.alias_refs
EC_ALIAS_FIRST = ExtCtx.alias_first
EC_SIZE      = ExtCtx.SIZE

// Loop alias-state frame (128 bytes)
ALF_BRK      = 0
ALF_CONT     = 8
ALF_FREADS   = 16
ALF_WRITTEN  = 24
ALF_FR_NAME  = 32               // u64[6]
ALF_FR_LINE  = 80               // u64[6]
ALF_SIZE     = 128

EXT_MAX_ALIASES = 256
EXT_MAX_DEPTH   = 128
EXT_MAX_ALLBLS  = 64

// Single scratch-mmap layout for parse_do_block (freed on exit via munmap_anon)
EXT_DO_OFF_ALIASES = EC_SIZE
EXT_DO_OFF_MARKS   = EXT_DO_OFF_ALIASES + EXT_MAX_ALIASES * 32
EXT_DO_OFF_LOOPS   = EXT_DO_OFF_MARKS + EXT_MAX_DEPTH * 8
EXT_DO_OFF_WNAME   = EXT_DO_OFF_LOOPS + EXT_MAX_DEPTH * 16
EXT_DO_OFF_WLINE   = EXT_DO_OFF_WNAME + 6 * 8
EXT_DO_OFF_ALLOOPS = EXT_DO_OFF_WLINE + 6 * 8
EXT_DO_OFF_ALLBLS  = EXT_DO_OFF_ALLOOPS + EXT_MAX_DEPTH * ALF_SIZE
EXT_DO_BUF_BASE    = 16384
EXT_DO_BUF_ADV     = 32768
assert EXT_DO_OFF_WNAME <= EXT_DO_BUF_BASE
assert EXT_DO_OFF_ALLBLS + EXT_MAX_ALLBLS * 16 <= EXT_DO_BUF_ADV

// Portable profile mask: {aapcs64, sysv_x64}
EXT_PORT_MASK = (1 << sapphire.ABI_AAPCS64) | (1 << sapphire.ABI_SYSV_X64)

// Deferred checks use either an instruction patch slot (MOV/LOG) or a
// full-width stack bound (SMEM/ASTK). The width or ABI shadow is at most 64.
PCHK_KIND   = 0
PCHK_AUX1   = 4
PCHK_MOD    = 8
PCHK_SCOPE  = 16
PCHK_FID    = 24
PCHK_EXPR   = 32
PCHK_SLOT   = 40
PCHK_AUX2   = PCHK_SLOT
PCHK_LINE   = 48
PCHK_FILE   = 56
PCHK_SIZE   = 64

PCHK_K_ALU   = 0
PCHK_K_MOV   = 1
PCHK_K_LOG   = 2
PCHK_K_SHIFT = 3
PCHK_K_SMEM  = 4
PCHK_K_ASTK  = 5
PCHK_K_MDISP = 6
PCHK_K_ROT   = 7

// Portable bit/byte builtin kinds (bitop_kind)
BOP_BSWAP16  = 1
BOP_BSWAP32  = 2
BOP_BSWAP64  = 3
BOP_CLZ32    = 4
BOP_CLZ64    = 5
BOP_CTZ32    = 6
BOP_CTZ64    = 7
BOP_POPCNT32 = 8
BOP_POPCNT64 = 9
BOP_ROL32    = 10
BOP_ROR32    = 11
BOP_ROL64    = 12
BOP_ROR64    = 13

// Portable scalar FP builtin kinds (fpop_kind)
// Unary (1..8): dst = op(src)
FPOP_F32_SQRT   = 1
FPOP_F64_SQRT   = 2
FPOP_F32_TO_F64 = 3
FPOP_F64_TO_F32 = 4
FPOP_I64_TO_F32 = 5
FPOP_I64_TO_F64 = 6
FPOP_F32_TO_I64 = 7
FPOP_F64_TO_I64 = 8
// Binary arithmetic (9..20): dst = op(a, b)
FPOP_F32_ADD    = 9
FPOP_F32_SUB    = 10
FPOP_F32_MUL    = 11
FPOP_F32_DIV    = 12
FPOP_F32_MIN    = 13
FPOP_F32_MAX    = 14
FPOP_F64_ADD    = 15
FPOP_F64_SUB    = 16
FPOP_F64_MUL    = 17
FPOP_F64_DIV    = 18
FPOP_F64_MIN    = 19
FPOP_F64_MAX    = 20
// Binary comparison (21..26): dst = op(a, b) -> 0 or 1 (NaN -> 0)
FPOP_F32_CMP_EQ = 21
FPOP_F32_CMP_LT = 22
FPOP_F32_CMP_LE = 23
FPOP_F64_CMP_EQ = 24
FPOP_F64_CMP_LT = 25
FPOP_F64_CMP_LE = 26

// Mirrors x86_enc.XR_XMM & a64_enc.{RCLS_B,RCLS_S,RCLS_D,RCLS_V,ARR_8B,AOP_COND,AOP_BARRIER} (kept local for wp13 stub compatibility)
EXT_X86_XR_XMM      = 9
EXT_X86_RAX         = 0
EXT_X86_RCX         = 1
EXT_X86_RDX         = 2
EXT_X86_CL          = 1
EXT_A64_RCLS_B      = 6
EXT_A64_RCLS_S      = 8
EXT_A64_RCLS_D      = 9
EXT_A64_RCLS_V      = 11
EXT_A64_ARR_8B      = 1
EXT_A64_AOP_COND    = 5
EXT_A64_AOP_BARRIER = 6

// ExpandNote record (40 bytes): --expand note for elided `:=`
EN_REG_IDX  = 0
EN_STMT_IDX = 8
EN_FILE     = 16
EN_LINE     = 24
EN_REG      = 32
EN_SIZE     = 40

// Guard struct layout
struct ExtGuard
	kind:    u64
	reg:     u64
	rhs_reg: u64                // 1 if rhs is reg, 0 if rhs is Expr*
	rhs_val: u64                // rhs reg num or Expr*
end
assert ExtGuard.SIZE == 32

EG_KIND    = ExtGuard.kind
EG_REG     = ExtGuard.reg
EG_RHS_REG = ExtGuard.rhs_reg
EG_RHS_VAL = ExtGuard.rhs_val
EG_SIZE    = ExtGuard.SIZE

// Guard kinds
enum GuardKind
	NZ                          // r ~= 0
	Z                           // r == 0
	FZ                          // flags.z
	FC                          // flags.c
	FN                          // flags.n
	FV                          // flags.v
	NFZ                         // ~flags.z
	NFC                         // ~flags.c
	NFN                         // ~flags.n
	NFV                         // ~flags.v
	CMP_EQ                      // a == rhs
	CMP_NE                      // a ~= rhs
	CMP_ULT                     // a <u rhs
	CMP_ULE                     // a <=u rhs
	CMP_UGT                     // a >u rhs
	CMP_UGE                     // a >=u rhs
	CMP_SLT                     // a <s rhs
	CMP_SLE                     // a <=s rhs
	CMP_SGT                     // a >s rhs
	CMP_SGE                     // a >=s rhs
end
assert GuardKind.COUNT == 20

GK_NZ      = GuardKind.NZ
GK_Z       = GuardKind.Z
GK_FZ      = GuardKind.FZ
GK_FC      = GuardKind.FC
GK_FN      = GuardKind.FN
GK_FV      = GuardKind.FV
GK_NFZ     = GuardKind.NFZ
GK_NFC     = GuardKind.NFC
GK_NFN     = GuardKind.NFN
GK_NFV     = GuardKind.NFV
GK_CMP_EQ  = GuardKind.CMP_EQ
GK_CMP_NE  = GuardKind.CMP_NE
GK_CMP_ULT = GuardKind.CMP_ULT
GK_CMP_ULE = GuardKind.CMP_ULE
GK_CMP_UGT = GuardKind.CMP_UGT
GK_CMP_UGE = GuardKind.CMP_UGE
GK_CMP_SLT = GuardKind.CMP_SLT
GK_CMP_SLE = GuardKind.CMP_SLE
GK_CMP_SGT = GuardKind.CMP_SGT
GK_CMP_SGE = GuardKind.CMP_SGE

// Block stop reasons / bitmasks
STOP_END    = 1
STOP_ELSEIF = 2
STOP_ELSE   = 4
STOP_UNTIL  = 8
STOP_WHEN   = 16

// Unified memory-access parameter/result record (64 bytes):
// used by parse_mem_access, emit_load, emit_store, xop_mem, aop_mem
struct ExtMemArgs
	ctx:        u64
	reg:        u64             // dst (load) or src (store)
	base:       u64             // base reg num
	width:      u64             // 1/2/4/8 (or 0 for lea/addr_stack sz_hint)
	line:       u64
	off_expr:   u64             // Expr* or 0
	idx_reg:    u64             // index reg num or -1
	scale_sign: u64             // (is_signed << 8) | scale
end
assert ExtMemArgs.SIZE == 64

EMA_CTX        = ExtMemArgs.ctx
EMA_REG        = ExtMemArgs.reg
EMA_BASE       = ExtMemArgs.base
EMA_WIDTH      = ExtMemArgs.width
EMA_LINE       = ExtMemArgs.line
EMA_OFF_EXPR   = ExtMemArgs.off_expr
EMA_IDX_REG    = ExtMemArgs.idx_reg
EMA_SCALE_SIGN = ExtMemArgs.scale_sign
EMA_SIZE       = ExtMemArgs.SIZE

// Parameter record for record_port_check (56 bytes)
struct PortCheckArgs
	ctx:  u64
	kind: u64
	expr: u64
	slot: u64
	aux1: u64
	aux2: u64
	line: u64
end
assert PortCheckArgs.SIZE == 56

PCA_CTX  = PortCheckArgs.ctx
PCA_KIND = PortCheckArgs.kind
PCA_EXPR = PortCheckArgs.expr
PCA_SLOT = PortCheckArgs.slot
PCA_AUX1 = PortCheckArgs.aux1
PCA_AUX2 = PortCheckArgs.aux2
PCA_LINE = PortCheckArgs.line
PCA_SIZE = PortCheckArgs.SIZE

// Parameter record for record_match_arm (56 bytes)
struct RecordMatchArmArgs
	ctx:        u64
	line:       u64
	cmp_start:  u64
	body_start: u64
	body_end:   u64
	has_exit:   u64
	exit_idx:   u64
end
assert RecordMatchArmArgs.SIZE == 56

RMAA_CTX        = RecordMatchArmArgs.ctx
RMAA_LINE       = RecordMatchArmArgs.line
RMAA_CMP_START  = RecordMatchArmArgs.cmp_start
RMAA_BODY_START = RecordMatchArmArgs.body_start
RMAA_BODY_END   = RecordMatchArmArgs.body_end
RMAA_HAS_EXIT   = RecordMatchArmArgs.has_exit
RMAA_EXIT_IDX   = RecordMatchArmArgs.exit_idx
RMAA_SIZE       = RecordMatchArmArgs.SIZE

// Parameter record for parse_do_block (56 bytes)
struct ParseDoArgs
	toks:      u64
	ntoks:     u64
	pos_ptr:   u64
	mod_idx:   u64
	scope_ptr: u64
	bits:      u64
	file:      u64
end
assert ParseDoArgs.SIZE == 56

PDOA_TOKS      = ParseDoArgs.toks
PDOA_NTOKS     = ParseDoArgs.ntoks
PDOA_POS_PTR   = ParseDoArgs.pos_ptr
PDOA_MOD       = ParseDoArgs.mod_idx
PDOA_SCOPE_PTR = ParseDoArgs.scope_ptr
PDOA_BITS      = ParseDoArgs.bits
PDOA_FILE      = ParseDoArgs.file
PDOA_SIZE      = ParseDoArgs.SIZE

include once "compiler/syntax/ext_helpers.asm" as ext_helpers
alias cur_tok = ext_helpers.cur_tok
alias peek_tok = ext_helpers.peek_tok
alias is_eol = ext_helpers.is_eol
alias adv = ext_helpers.adv
alias skip_eol = ext_helpers.skip_eol
alias expect_eol = ext_helpers.expect_eol
alias err = ext_helpers.err
alias push_scope = ext_helpers.push_scope
alias pop_scope = ext_helpers.pop_scope
alias push_loop = ext_helpers.push_loop
alias pop_loop = ext_helpers.pop_loop
alias is_syntax_word = ext_helpers.is_syntax_word
alias parse_elig_reg = ext_helpers.parse_elig_reg
alias other_port_abi = ext_helpers.other_port_abi
alias active_port_mask = ext_helpers.active_port_mask
alias a64_mem_disp_ok = ext_helpers.a64_mem_disp_ok
alias is_mech_kw = ext_helpers.is_mech_kw
alias find_alias = ext_helpers.find_alias
alias fill_all_port_abis = ext_helpers.fill_all_port_abis
alias find_alias_for_abi = ext_helpers.find_alias_for_abi
alias try_eval_port_int_quiet = ext_helpers.try_eval_port_int_quiet

include once "compiler/syntax/ext_alias.asm" as ext_alias
alias al_role_bit = ext_alias.al_role_bit
alias al_record = ext_alias.al_record
alias al_read = ext_alias.al_read
alias al_write_bit = ext_alias.al_write_bit
alias al_write = ext_alias.al_write
alias al_copy = ext_alias.al_copy
alias al_clear = ext_alias.al_clear
alias al_join = ext_alias.al_join
alias al_loop_push = ext_alias.al_loop_push
alias al_loop_check_back = ext_alias.al_loop_check_back
alias al_check_ret = ext_alias.al_check_ret
alias al_find_contract = ext_alias.al_find_contract
alias al_check_invoke = ext_alias.al_check_invoke
alias al_goto_label = ext_alias.al_goto_label
alias al_define_label = ext_alias.al_define_label
alias check_unmapped_pin = ext_alias.check_unmapped_pin
alias resolve_reg = ext_alias.resolve_reg
alias is_guard_term = ext_alias.is_guard_term
alias compound_to_binop = ext_alias.compound_to_binop
alias bind_alias = ext_alias.bind_alias
alias mem_width = ext_alias.mem_width
alias extend_kind = ext_alias.extend_kind
alias mmio_width = ext_alias.mmio_width
alias bitop_kind = ext_alias.bitop_kind
alias fpop_kind = ext_alias.fpop_kind

include once "compiler/syntax/ext_emit.asm" as ext_emit
alias emit_stmt = ext_emit.emit_stmt
alias alloc_x86 = ext_emit.alloc_x86
alias alloc_a64 = ext_emit.alloc_a64
alias xop_reg = ext_emit.xop_reg
alias xop_mem = ext_emit.xop_mem
alias xop_imm = ext_emit.xop_imm
alias aop_reg = ext_emit.aop_reg
alias aop_mem = ext_emit.aop_mem
alias aop_imm = ext_emit.aop_imm
alias emit_mov_imm = ext_emit.emit_mov_imm
alias emit_copy = ext_emit.emit_copy
alias emit_alu_rr = ext_emit.emit_alu_rr
alias emit_alu_re = ext_emit.emit_alu_re
alias emit_alu_ri = ext_emit.emit_alu_ri
alias emit_shift_reg = ext_emit.emit_shift_reg
alias emit_unary = ext_emit.emit_unary
alias emit_extend = ext_emit.emit_extend
alias emit_bitop = ext_emit.emit_bitop
alias emit_rot = ext_emit.emit_rot
alias _emit_x86_1r = ext_emit._emit_x86_1r
alias _emit_x86_2r = ext_emit._emit_x86_2r
alias _emit_x86_r_imm = ext_emit._emit_x86_r_imm
alias _emit_x86_jcc_priv = ext_emit._emit_x86_jcc_priv
alias _emit_a64_2r = ext_emit._emit_a64_2r
alias emit_umulh = ext_emit.emit_umulh
alias _emit_a64_3r = ext_emit._emit_a64_3r
alias emit_fpop = ext_emit.emit_fpop
alias emit_load = ext_emit.emit_load
alias emit_store = ext_emit.emit_store
alias emit_jump_expr = ext_emit.emit_jump_expr
alias emit_fuzz_edge = ext_emit.emit_fuzz_edge
alias emit_jump_priv = ext_emit.emit_jump_priv
alias emit_false_branch = ext_emit.emit_false_branch
alias emit_true_branch = ext_emit.emit_true_branch
alias emit_direct_match_br = ext_emit.emit_direct_match_br
alias new_priv = ext_emit.new_priv
alias place_priv = ext_emit.place_priv

include once "compiler/syntax/ext_stmt.asm" as ext_stmt
alias parse_guard = ext_stmt.parse_guard
alias parse_let = ext_stmt.parse_let
alias parse_mem_access = ext_stmt.parse_mem_access
alias parse_store = ext_stmt.parse_store
alias parse_binop_rhs = ext_stmt.parse_binop_rhs
alias record_expand_note = ext_stmt.record_expand_note
alias emit_one_note = ext_stmt.emit_one_note
alias flush_notes_at = ext_stmt.flush_notes_at
alias write_expand_with_notes = ext_stmt.write_expand_with_notes
alias write_expand_with_notes_to = ext_stmt.write_expand_with_notes_to
alias parse_elide_copy = ext_stmt.parse_elide_copy
alias parse_umulh_rhs = ext_stmt.parse_umulh_rhs
alias parse_compound = ext_stmt.parse_compound
alias parse_assign = ext_stmt.parse_assign
alias parse_label_target = ext_stmt.parse_label_target
alias parse_invoke = ext_stmt.parse_invoke
alias parse_goto = ext_stmt.parse_goto

include once "compiler/syntax/ext_cf.asm" as ext_cf
alias parse_if = ext_cf.parse_if
alias parse_while = ext_cf.parse_while
alias parse_repeat = ext_cf.parse_repeat
alias snapshot_aliases = ext_cf.snapshot_aliases
alias record_match_arm = ext_cf.record_match_arm
alias parse_match = ext_cf.parse_match
alias buf_app = ext_cf.buf_app
alias parse_any_gp_reg = ext_cf.parse_any_gp_reg
alias fmt_phys_reg = ext_cf.fmt_phys_reg
alias AD_ENTRY_SIZE = ext_cf.AD_ENTRY_SIZE
alias parse_assert_distinct = ext_cf.parse_assert_distinct
alias parse_block = ext_cf.parse_block
alias parse_do_block = ext_cf.parse_do_block

include once "compiler/syntax/ext_native.asm" as ext_native
alias is_any_arch_reg = ext_native.is_any_arch_reg
alias is_portable_role = ext_native.is_portable_role
alias check_w32 = ext_native.check_w32
alias record_port_check = ext_native.record_port_check
alias validate_port_checks = ext_native.validate_port_checks
alias phys_reg_name = ext_native.phys_reg_name
alias resolve_at_line = ext_native.resolve_at_line
alias emit_ret = ext_native.emit_ret
alias parse_port_movi = ext_native.parse_port_movi
alias eval_native_arm_mask = ext_native.eval_native_arm_mask
alias dry_run_native_line = ext_native.dry_run_native_line
alias parse_native_arm = ext_native.parse_native_arm
alias parse_port_frame = ext_native.parse_port_frame
alias parse_port_at_reg = ext_native.parse_port_at_reg
alias parse_port_addr_near = ext_native.parse_port_addr_near
alias parse_port_addr_stack = ext_native.parse_port_addr_stack
alias parse_port_tail_invoke = ext_native.parse_port_tail_invoke
alias parse_port_invoke_ind = ext_native.parse_port_invoke_ind
alias parse_port_barrier = ext_native.parse_port_barrier
alias parse_port_cache = ext_native.parse_port_cache

// ---- String Constants & Tables ----
ext_kw_do:       byte "do", 0
ext_s_eon_pfx:   byte "// := elided: ", 0
ext_s_eon_eq:    byte 0xe2, 0x89, 0xa1, 0
ext_s_eon_cmt:   byte " // ", 0
ext_s_eon_mem:   byte "<mem>", 0
ext_kw_end:      byte "end", 0
ext_kw_let:      byte "let", 0
ext_kw_if:       byte "if", 0
ext_kw_then:     byte "then", 0
ext_kw_elseif:   byte "elseif", 0
ext_kw_else:     byte "else", 0
ext_kw_repeat:   byte "repeat", 0
ext_kw_until:    byte "until", 0
ext_kw_while:    byte "while", 0
ext_kw_match:    byte "match", 0
ext_kw_when:     byte "when", 0
ext_kw_break:    byte "break", 0
ext_kw_continue: byte "continue", 0
ext_kw_goto:     byte "goto", 0
ext_kw_invoke:   byte "invoke", 0
ext_kw_assert_distinct: byte "assert_distinct", 0
ext_kw_pin:    byte "pin", 0
ext_kw_flags:    byte "flags", 0
ext_kw_mem8:     byte "mem8", 0
ext_kw_mem16:    byte "mem16", 0
ext_kw_mem32:    byte "mem32", 0
ext_kw_mem64:    byte "mem64", 0
ext_kw_smem8:    byte "smem8", 0
ext_kw_smem16:   byte "smem16", 0
ext_kw_smem32:   byte "smem32", 0
ext_kw_sext8:    byte "sext8", 0
ext_kw_sext16:   byte "sext16", 0
ext_kw_sext32:   byte "sext32", 0
ext_kw_zext8:    byte "zext8", 0
ext_kw_zext16:   byte "zext16", 0
ext_kw_mmio8:    byte "mmio8", 0
ext_kw_mmio16:   byte "mmio16", 0
ext_kw_mmio32:   byte "mmio32", 0
ext_kw_mmio64:   byte "mmio64", 0
ext_kw_bswap16:  byte "bswap16", 0
ext_kw_bswap32:  byte "bswap32", 0
ext_kw_bswap64:  byte "bswap64", 0
ext_kw_clz32:    byte "clz32", 0
ext_kw_clz64:    byte "clz64", 0
ext_kw_ctz32:    byte "ctz32", 0
ext_kw_ctz64:    byte "ctz64", 0
ext_kw_popcnt32: byte "popcnt32", 0
ext_kw_popcnt64: byte "popcnt64", 0
ext_kw_rol32:    byte "rol32", 0
ext_kw_ror32:    byte "ror32", 0
ext_kw_rol64:    byte "rol64", 0
ext_kw_ror64:    byte "ror64", 0
ext_kw_barrier:  byte "barrier", 0
ext_kw_bar_r:    byte "r", 0
ext_kw_bar_w:    byte "w", 0
ext_kw_bar_rw:   byte "rw", 0
ext_kw_bar_io:   byte "io", 0
ext_kw_cache:    byte "cache", 0
ext_kw_clean:    byte "clean", 0
ext_kw_clean_inval: byte "clean_inval", 0
ext_kw_abi:      byte "abi", 0
ext_kw_native:   byte "native", 0
ext_kw_frame:    byte "frame", 0
ext_kw_stack:    byte "stack", 0
ext_kw_ret:      byte "ret", 0
ext_kw_movi:     byte "movi", 0
ext_kw_umulh:    byte "umulh", 0
ext_kw_if_arch:  byte "if_arch", 0
ext_kw_eif_arch: byte "elseif_arch", 0
ext_kw_if_abi:   byte "if_abi", 0
ext_kw_eif_abi:  byte "elseif_abi", 0
ext_kw_addr:     byte "addr", 0
ext_kw_near:     byte "near", 0
ext_kw_page:     byte "page", 0
ext_kw_far:      byte "far", 0
ext_kw_addr_stack:      byte "addr_stack", 0
ext_kw_tail_invoke:     byte "tail_invoke", 0
ext_kw_invoke_ind:      byte "invoke_ind", 0
ext_kw_tail_invoke_ind: byte "tail_invoke_ind", 0
ext_kw_fz:       byte "z", 0
ext_kw_fc:       byte "c", 0
ext_kw_fn:       byte "n", 0
ext_kw_fv:       byte "v", 0
ext_kw_u:        byte "u", 0
ext_kw_s:        byte "s", 0
ext_al_arg0:     byte "abi.arg0", 0
ext_al_arg1:     byte "abi.arg1", 0
ext_al_arg2:     byte "abi.arg2", 0
ext_al_ret0:     byte "abi.ret0", 0
ext_al_ret1:     byte "abi.ret1", 0

align 8
ext_sw_tbl:
	qword ext_kw_do - ext_sw_tbl, ext_kw_end - ext_sw_tbl, ext_kw_let - ext_sw_tbl, ext_kw_if - ext_sw_tbl, ext_kw_then - ext_sw_tbl
	qword ext_kw_elseif - ext_sw_tbl, ext_kw_else - ext_sw_tbl, ext_kw_repeat - ext_sw_tbl, ext_kw_until - ext_sw_tbl
	qword ext_kw_while - ext_sw_tbl, ext_kw_match - ext_sw_tbl, ext_kw_when - ext_sw_tbl, ext_kw_break - ext_sw_tbl, ext_kw_continue - ext_sw_tbl, ext_kw_goto - ext_sw_tbl, ext_kw_invoke - ext_sw_tbl, ext_kw_assert_distinct - ext_sw_tbl, ext_kw_pin - ext_sw_tbl
	qword ext_kw_flags - ext_sw_tbl, ext_kw_mem8 - ext_sw_tbl, ext_kw_mem16 - ext_sw_tbl, ext_kw_mem32 - ext_sw_tbl, ext_kw_mem64 - ext_sw_tbl
	qword ext_kw_smem8 - ext_sw_tbl, ext_kw_smem16 - ext_sw_tbl, ext_kw_smem32 - ext_sw_tbl
	qword ext_kw_sext8 - ext_sw_tbl, ext_kw_sext16 - ext_sw_tbl, ext_kw_sext32 - ext_sw_tbl, ext_kw_zext8 - ext_sw_tbl, ext_kw_zext16 - ext_sw_tbl
	qword ext_kw_mmio8 - ext_sw_tbl, ext_kw_mmio16 - ext_sw_tbl, ext_kw_mmio32 - ext_sw_tbl, ext_kw_mmio64 - ext_sw_tbl
	qword ext_kw_bswap16 - ext_sw_tbl, ext_kw_bswap32 - ext_sw_tbl, ext_kw_bswap64 - ext_sw_tbl
	qword ext_kw_clz32 - ext_sw_tbl, ext_kw_clz64 - ext_sw_tbl, ext_kw_ctz32 - ext_sw_tbl, ext_kw_ctz64 - ext_sw_tbl
	qword ext_kw_popcnt32 - ext_sw_tbl, ext_kw_popcnt64 - ext_sw_tbl
	qword ext_kw_rol32 - ext_sw_tbl, ext_kw_ror32 - ext_sw_tbl, ext_kw_rol64 - ext_sw_tbl, ext_kw_ror64 - ext_sw_tbl, 0

align 8
ext_sw_buckets:
	qword _sw_a - ext_sw_buckets, _sw_b - ext_sw_buckets, _sw_c - ext_sw_buckets, _sw_d - ext_sw_buckets, _sw_e - ext_sw_buckets
	qword _sw_f - ext_sw_buckets, _sw_g - ext_sw_buckets, 0, _sw_i - ext_sw_buckets, 0
	qword 0, _sw_l - ext_sw_buckets, _sw_m - ext_sw_buckets, 0, 0
	qword _sw_p - ext_sw_buckets, 0, _sw_r - ext_sw_buckets, _sw_s - ext_sw_buckets, _sw_t - ext_sw_buckets
	qword _sw_u - ext_sw_buckets, 0, _sw_w - ext_sw_buckets, 0, 0, _sw_z - ext_sw_buckets
_sw_a: qword ext_kw_assert_distinct - ext_sw_buckets, 0
_sw_b: qword ext_kw_break - ext_sw_buckets, ext_kw_bswap16 - ext_sw_buckets, ext_kw_bswap32 - ext_sw_buckets, ext_kw_bswap64 - ext_sw_buckets, 0
_sw_c: qword ext_kw_continue - ext_sw_buckets, ext_kw_clz32 - ext_sw_buckets, ext_kw_clz64 - ext_sw_buckets, ext_kw_ctz32 - ext_sw_buckets, ext_kw_ctz64 - ext_sw_buckets, 0
_sw_d: qword ext_kw_do - ext_sw_buckets, 0
_sw_e: qword ext_kw_end - ext_sw_buckets, ext_kw_elseif - ext_sw_buckets, ext_kw_else - ext_sw_buckets, 0
_sw_f: qword ext_kw_flags - ext_sw_buckets, 0
_sw_g: qword ext_kw_goto - ext_sw_buckets, 0
_sw_i: qword ext_kw_if - ext_sw_buckets, ext_kw_invoke - ext_sw_buckets, 0
_sw_l: qword ext_kw_let - ext_sw_buckets, 0
_sw_m:
	qword ext_kw_match - ext_sw_buckets, ext_kw_mem8 - ext_sw_buckets, ext_kw_mem16 - ext_sw_buckets, ext_kw_mem32 - ext_sw_buckets, ext_kw_mem64 - ext_sw_buckets
	qword ext_kw_mmio8 - ext_sw_buckets, ext_kw_mmio16 - ext_sw_buckets, ext_kw_mmio32 - ext_sw_buckets, ext_kw_mmio64 - ext_sw_buckets, 0
_sw_p: qword ext_kw_pin - ext_sw_buckets, ext_kw_popcnt32 - ext_sw_buckets, ext_kw_popcnt64 - ext_sw_buckets, 0
_sw_r: qword ext_kw_repeat - ext_sw_buckets, ext_kw_rol32 - ext_sw_buckets, ext_kw_ror32 - ext_sw_buckets, ext_kw_rol64 - ext_sw_buckets, ext_kw_ror64 - ext_sw_buckets, 0
_sw_s: qword ext_kw_smem8 - ext_sw_buckets, ext_kw_smem16 - ext_sw_buckets, ext_kw_smem32 - ext_sw_buckets, ext_kw_sext8 - ext_sw_buckets, ext_kw_sext16 - ext_sw_buckets, ext_kw_sext32 - ext_sw_buckets, 0
_sw_t: qword ext_kw_then - ext_sw_buckets, 0
_sw_u: qword ext_kw_until - ext_sw_buckets, 0
_sw_w: qword ext_kw_while - ext_sw_buckets, ext_kw_when - ext_sw_buckets, 0
_sw_z: qword ext_kw_zext8 - ext_sw_buckets, ext_kw_zext16 - ext_sw_buckets, 0

align 8
ext_bitop_tbl:
	qword ext_kw_bswap16 - ext_bitop_tbl, BOP_BSWAP16
	qword ext_kw_bswap32 - ext_bitop_tbl, BOP_BSWAP32
	qword ext_kw_bswap64 - ext_bitop_tbl, BOP_BSWAP64
	qword ext_kw_clz32 - ext_bitop_tbl, BOP_CLZ32
	qword ext_kw_clz64 - ext_bitop_tbl, BOP_CLZ64
	qword ext_kw_ctz32 - ext_bitop_tbl, BOP_CTZ32
	qword ext_kw_ctz64 - ext_bitop_tbl, BOP_CTZ64
	qword ext_kw_popcnt32 - ext_bitop_tbl, BOP_POPCNT32
	qword ext_kw_popcnt64 - ext_bitop_tbl, BOP_POPCNT64
	qword ext_kw_rol32 - ext_bitop_tbl, BOP_ROL32
	qword ext_kw_ror32 - ext_bitop_tbl, BOP_ROR32
	qword ext_kw_rol64 - ext_bitop_tbl, BOP_ROL64
	qword ext_kw_ror64 - ext_bitop_tbl, BOP_ROR64
	qword 0, 0

ext_kw_f32_sqrt:   byte "f32_sqrt", 0
ext_kw_f64_sqrt:   byte "f64_sqrt", 0
ext_kw_f32_to_f64: byte "f32_to_f64", 0
ext_kw_f64_to_f32: byte "f64_to_f32", 0
ext_kw_i64_to_f32: byte "i64_to_f32", 0
ext_kw_i64_to_f64: byte "i64_to_f64", 0
ext_kw_f32_to_i64: byte "f32_to_i64", 0
ext_kw_f64_to_i64: byte "f64_to_i64", 0
ext_kw_f32_add:    byte "f32_add", 0
ext_kw_f32_sub:    byte "f32_sub", 0
ext_kw_f32_mul:    byte "f32_mul", 0
ext_kw_f32_div:    byte "f32_div", 0
ext_kw_f32_min:    byte "f32_min", 0
ext_kw_f32_max:    byte "f32_max", 0
ext_kw_f64_add:    byte "f64_add", 0
ext_kw_f64_sub:    byte "f64_sub", 0
ext_kw_f64_mul:    byte "f64_mul", 0
ext_kw_f64_div:    byte "f64_div", 0
ext_kw_f64_min:    byte "f64_min", 0
ext_kw_f64_max:    byte "f64_max", 0
ext_kw_f32_cmp_eq: byte "f32_cmp_eq", 0
ext_kw_f32_cmp_lt: byte "f32_cmp_lt", 0
ext_kw_f32_cmp_le: byte "f32_cmp_le", 0
ext_kw_f64_cmp_eq: byte "f64_cmp_eq", 0
ext_kw_f64_cmp_lt: byte "f64_cmp_lt", 0
ext_kw_f64_cmp_le: byte "f64_cmp_le", 0

align 8
ext_fpop_tbl:
	qword ext_kw_f32_sqrt - ext_fpop_tbl, FPOP_F32_SQRT
	qword ext_kw_f64_sqrt - ext_fpop_tbl, FPOP_F64_SQRT
	qword ext_kw_f32_to_f64 - ext_fpop_tbl, FPOP_F32_TO_F64
	qword ext_kw_f64_to_f32 - ext_fpop_tbl, FPOP_F64_TO_F32
	qword ext_kw_i64_to_f32 - ext_fpop_tbl, FPOP_I64_TO_F32
	qword ext_kw_i64_to_f64 - ext_fpop_tbl, FPOP_I64_TO_F64
	qword ext_kw_f32_to_i64 - ext_fpop_tbl, FPOP_F32_TO_I64
	qword ext_kw_f64_to_i64 - ext_fpop_tbl, FPOP_F64_TO_I64
	qword ext_kw_f32_add - ext_fpop_tbl, FPOP_F32_ADD
	qword ext_kw_f32_sub - ext_fpop_tbl, FPOP_F32_SUB
	qword ext_kw_f32_mul - ext_fpop_tbl, FPOP_F32_MUL
	qword ext_kw_f32_div - ext_fpop_tbl, FPOP_F32_DIV
	qword ext_kw_f32_min - ext_fpop_tbl, FPOP_F32_MIN
	qword ext_kw_f32_max - ext_fpop_tbl, FPOP_F32_MAX
	qword ext_kw_f64_add - ext_fpop_tbl, FPOP_F64_ADD
	qword ext_kw_f64_sub - ext_fpop_tbl, FPOP_F64_SUB
	qword ext_kw_f64_mul - ext_fpop_tbl, FPOP_F64_MUL
	qword ext_kw_f64_div - ext_fpop_tbl, FPOP_F64_DIV
	qword ext_kw_f64_min - ext_fpop_tbl, FPOP_F64_MIN
	qword ext_kw_f64_max - ext_fpop_tbl, FPOP_F64_MAX
	qword ext_kw_f32_cmp_eq - ext_fpop_tbl, FPOP_F32_CMP_EQ
	qword ext_kw_f32_cmp_lt - ext_fpop_tbl, FPOP_F32_CMP_LT
	qword ext_kw_f32_cmp_le - ext_fpop_tbl, FPOP_F32_CMP_LE
	qword ext_kw_f64_cmp_eq - ext_fpop_tbl, FPOP_F64_CMP_EQ
	qword ext_kw_f64_cmp_lt - ext_fpop_tbl, FPOP_F64_CMP_LT
	qword ext_kw_f64_cmp_le - ext_fpop_tbl, FPOP_F64_CMP_LE
	qword 0, 0

// Mnemonics
ext_mn_mov:   byte "mov", 0
ext_mn_movd:  byte "movd", 0
ext_mn_movq:  byte "movq", 0
ext_mn_xorps: byte "xorps", 0
ext_mn_sqrtss: byte "sqrtss", 0
ext_mn_sqrtsd: byte "sqrtsd", 0
ext_mn_cvtss2sd: byte "cvtss2sd", 0
ext_mn_cvtsd2ss: byte "cvtsd2ss", 0
ext_mn_cvtsi2ss: byte "cvtsi2ss", 0
ext_mn_cvtsi2sd: byte "cvtsi2sd", 0
ext_mn_cvttss2si: byte "cvttss2si", 0
ext_mn_cvttsd2si: byte "cvttsd2si", 0
ext_mn_addss: byte "addss", 0
ext_mn_subss: byte "subss", 0
ext_mn_mulss: byte "mulss", 0
ext_mn_divss: byte "divss", 0
ext_mn_addsd: byte "addsd", 0
ext_mn_subsd: byte "subsd", 0
ext_mn_mulsd: byte "mulsd", 0
ext_mn_divsd: byte "divsd", 0
ext_mn_cmpss: byte "cmpss", 0
ext_mn_cmpsd: byte "cmpsd", 0
ext_mn_ucomiss: byte "ucomiss", 0
ext_mn_ucomisd: byte "ucomisd", 0
ext_mn_orps:  byte "orps", 0
ext_mn_orpd:  byte "orpd", 0
ext_mn_andps: byte "andps", 0
ext_mn_andpd: byte "andpd", 0
ext_mn_movss: byte "movss", 0
ext_mn_movsd: byte "movsd", 0
ext_mn_fsqrt: byte "fsqrt", 0
ext_mn_fcvt:  byte "fcvt", 0
ext_mn_scvtf: byte "scvtf", 0
ext_mn_fcvtzs: byte "fcvtzs", 0
ext_mn_fadd:  byte "fadd", 0
ext_mn_fsub:  byte "fsub", 0
ext_mn_fmul:  byte "fmul", 0
ext_mn_fdiv:  byte "fdiv", 0
ext_mn_fminnm: byte "fminnm", 0
ext_mn_fmaxnm: byte "fmaxnm", 0
ext_mn_fcmp:  byte "fcmp", 0
ext_mn_cset:  byte "cset", 0
ext_mn_movzx: byte "movzx", 0
ext_mn_movsx: byte "movsx", 0
ext_mn_movsxd: byte "movsxd", 0
ext_mn_call:  byte "call", 0
ext_mn_bl:    byte "bl", 0
ext_mn_ldrsb: byte "ldrsb", 0
ext_mn_ldrsh: byte "ldrsh", 0
ext_mn_ldrsw: byte "ldrsw", 0
ext_mn_add:   byte "add", 0
ext_mn_sub:   byte "sub", 0
ext_mn_and:   byte "and", 0
ext_mn_or:    byte "or", 0
ext_mn_xor:   byte "xor", 0
ext_mn_orr:   byte "orr", 0
ext_mn_eor:   byte "eor", 0
ext_mn_shl:   byte "shl", 0
ext_mn_shr:   byte "shr", 0
ext_mn_sar:   byte "sar", 0
ext_mn_lsl:   byte "lsl", 0
ext_mn_lsr:   byte "lsr", 0
ext_mn_asr:   byte "asr", 0
ext_mn_imul:  byte "imul", 0
ext_mn_mul:   byte "mul", 0
ext_mn_xchg:  byte "xchg", 0
ext_mn_neg:   byte "neg", 0
ext_mn_not:   byte "not", 0
ext_mn_mvn:   byte "mvn", 0
ext_mn_sxtb:  byte "sxtb", 0
ext_mn_sxth:  byte "sxth", 0
ext_mn_sxtw:  byte "sxtw", 0
ext_mn_uxtb:  byte "uxtb", 0
ext_mn_uxth:  byte "uxth", 0
ext_mn_bswap: byte "bswap", 0
ext_mn_rol:   byte "rol", 0
ext_mn_ror:   byte "ror", 0
ext_mn_lzcnt: byte "lzcnt", 0
ext_mn_tzcnt: byte "tzcnt", 0
ext_mn_popcnt: byte "popcnt", 0
ext_mn_rev:   byte "rev", 0
ext_mn_rev16: byte "rev16", 0
ext_mn_rbit:  byte "rbit", 0
ext_mn_clz:   byte "clz", 0
ext_mn_fmov:  byte "fmov", 0
ext_mn_cnt:   byte "cnt", 0
ext_mn_addv:  byte "addv", 0
ext_mn_umov:  byte "umov", 0
ext_mn_lfence: byte "lfence", 0
ext_mn_sfence: byte "sfence", 0
ext_mn_mfence: byte "mfence", 0
ext_mn_clflush: byte "clflush", 0
ext_mn_dmb:   byte "dmb", 0
ext_mn_dsb:   byte "dsb", 0
ext_mn_dc:    byte "dc", 0
ext_s_ishld:  byte "ishld", 0
ext_s_ishst:  byte "ishst", 0
ext_s_ish:    byte "ish", 0
ext_s_sy:     byte "sy", 0
ext_s_cvac:   byte "cvac", 0
ext_s_civac:  byte "civac", 0
ext_mn_test:  byte "test", 0
ext_mn_cmp:   byte "cmp", 0
ext_mn_jmp:   byte "jmp", 0
ext_mn_jz:    byte "jz", 0
ext_mn_jnz:   byte "jnz", 0
ext_mn_jc:    byte "jc", 0
ext_mn_jnc:   byte "jnc", 0
ext_mn_js:    byte "js", 0
ext_mn_jns:   byte "jns", 0
ext_mn_jo:    byte "jo", 0
ext_mn_jno:   byte "jno", 0
ext_mn_jae:   byte "jae", 0
ext_mn_ja:    byte "ja", 0
ext_mn_jbe:   byte "jbe", 0
ext_mn_jb:    byte "jb", 0
ext_mn_jge:   byte "jge", 0
ext_mn_jg:    byte "jg", 0
ext_mn_jle:   byte "jle", 0
ext_mn_jl:    byte "jl", 0
ext_mn_jp:    byte "jp", 0
ext_mn_ldr:   byte "ldr", 0
ext_mn_ldrb:  byte "ldrb", 0
ext_mn_ldrh:  byte "ldrh", 0
ext_mn_str:   byte "str", 0
ext_mn_strb:  byte "strb", 0
ext_mn_strh:  byte "strh", 0
ext_mn_b:     byte "b", 0
ext_mn_cbz:   byte "cbz", 0
ext_mn_cbnz:  byte "cbnz", 0
ext_mn_beq:   byte "b.eq", 0
ext_mn_bne:   byte "b.ne", 0
ext_mn_bcs:   byte "b.cs", 0
ext_mn_bcc:   byte "b.cc", 0
ext_mn_bmi:   byte "b.mi", 0
ext_mn_bpl:   byte "b.pl", 0
ext_mn_bvs:   byte "b.vs", 0
ext_mn_bvc:   byte "b.vc", 0
ext_mn_bhs:   byte "b.hs", 0
ext_mn_bhi:   byte "b.hi", 0
ext_mn_bls:   byte "b.ls", 0
ext_mn_blo:   byte "b.lo", 0
ext_mn_bge:   byte "b.ge", 0
ext_mn_bgt:   byte "b.gt", 0
ext_mn_ble:   byte "b.le", 0
ext_mn_blt:   byte "b.lt", 0
ext_mn_lea:   byte "lea", 0
ext_mn_adr:   byte "adr", 0
ext_mn_adrp:  byte "adrp", 0
ext_mn_blr:   byte "blr", 0
ext_mn_br:    byte "br", 0
ext_mn_pushfq: byte "pushfq", 0
ext_mn_popfq:  byte "popfq", 0
ext_mn_push:   byte "push", 0
ext_mn_pop:    byte "pop", 0
ext_mn_inc:    byte "inc", 0
ext_mn_movz:   byte "movz", 0
ext_mn_stp:    byte "stp", 0
ext_mn_ldp:    byte "ldp", 0
ext_s_fcov_prev: byte "__fuzz_cov_prev", 0
ext_s_fcov_map:  byte "__fuzz_cov_map", 0

align 8
// Indexed by GuardKind 0..19 (x86-64 false-branch mnemonic)
ext_x86_jcc_tbl:
	qword ext_mn_jz - ext_x86_jcc_tbl,  ext_mn_jnz - ext_x86_jcc_tbl
	qword ext_mn_jnz - ext_x86_jcc_tbl, ext_mn_jnc - ext_x86_jcc_tbl, ext_mn_jns - ext_x86_jcc_tbl, ext_mn_jno - ext_x86_jcc_tbl
	qword ext_mn_jz - ext_x86_jcc_tbl,  ext_mn_jc - ext_x86_jcc_tbl,  ext_mn_js - ext_x86_jcc_tbl,  ext_mn_jo - ext_x86_jcc_tbl
	qword ext_mn_jnz - ext_x86_jcc_tbl, ext_mn_jz - ext_x86_jcc_tbl
	qword ext_mn_jae - ext_x86_jcc_tbl, ext_mn_ja - ext_x86_jcc_tbl,  ext_mn_jbe - ext_x86_jcc_tbl, ext_mn_jb - ext_x86_jcc_tbl
	qword ext_mn_jge - ext_x86_jcc_tbl, ext_mn_jg - ext_x86_jcc_tbl,  ext_mn_jle - ext_x86_jcc_tbl, ext_mn_jl - ext_x86_jcc_tbl

// Indexed by (GuardKind - 2) for 2..19 (AArch64 false-branch mnemonic)
ext_a64_bcc_tbl:
	qword ext_mn_bne - ext_a64_bcc_tbl, ext_mn_bcc - ext_a64_bcc_tbl, ext_mn_bpl - ext_a64_bcc_tbl, ext_mn_bvc - ext_a64_bcc_tbl
	qword ext_mn_beq - ext_a64_bcc_tbl, ext_mn_bcs - ext_a64_bcc_tbl, ext_mn_bmi - ext_a64_bcc_tbl, ext_mn_bvs - ext_a64_bcc_tbl
	qword ext_mn_bne - ext_a64_bcc_tbl, ext_mn_beq - ext_a64_bcc_tbl
	qword ext_mn_bhs - ext_a64_bcc_tbl, ext_mn_bhi - ext_a64_bcc_tbl, ext_mn_bls - ext_a64_bcc_tbl, ext_mn_blo - ext_a64_bcc_tbl
	qword ext_mn_bge - ext_a64_bcc_tbl, ext_mn_bgt - ext_a64_bcc_tbl, ext_mn_ble - ext_a64_bcc_tbl, ext_mn_blt - ext_a64_bcc_tbl

// Indexed by GuardKind 0..19 (x86-64 true-branch mnemonic)
ext_x86_tjcc_tbl:
	qword ext_mn_jnz - ext_x86_tjcc_tbl, ext_mn_jz - ext_x86_tjcc_tbl
	qword ext_mn_jz - ext_x86_tjcc_tbl,  ext_mn_jc - ext_x86_tjcc_tbl,  ext_mn_js - ext_x86_tjcc_tbl,  ext_mn_jo - ext_x86_tjcc_tbl
	qword ext_mn_jnz - ext_x86_tjcc_tbl, ext_mn_jnc - ext_x86_tjcc_tbl, ext_mn_jns - ext_x86_tjcc_tbl, ext_mn_jno - ext_x86_tjcc_tbl
	qword ext_mn_jz - ext_x86_tjcc_tbl,  ext_mn_jnz - ext_x86_tjcc_tbl
	qword ext_mn_jb - ext_x86_tjcc_tbl,  ext_mn_jbe - ext_x86_tjcc_tbl, ext_mn_ja - ext_x86_tjcc_tbl,  ext_mn_jae - ext_x86_tjcc_tbl
	qword ext_mn_jl - ext_x86_tjcc_tbl,  ext_mn_jle - ext_x86_tjcc_tbl, ext_mn_jg - ext_x86_tjcc_tbl,  ext_mn_jge - ext_x86_tjcc_tbl

// Indexed by (GuardKind - 2) for 2..19 (AArch64 true-branch mnemonic)
ext_a64_tbcc_tbl:
	qword ext_mn_beq - ext_a64_tbcc_tbl, ext_mn_bcs - ext_a64_tbcc_tbl, ext_mn_bmi - ext_a64_tbcc_tbl, ext_mn_bvs - ext_a64_tbcc_tbl
	qword ext_mn_bne - ext_a64_tbcc_tbl, ext_mn_bcc - ext_a64_tbcc_tbl, ext_mn_bpl - ext_a64_tbcc_tbl, ext_mn_bvc - ext_a64_tbcc_tbl
	qword ext_mn_beq - ext_a64_tbcc_tbl, ext_mn_bne - ext_a64_tbcc_tbl
	qword ext_mn_blo - ext_a64_tbcc_tbl, ext_mn_bls - ext_a64_tbcc_tbl, ext_mn_bhi - ext_a64_tbcc_tbl, ext_mn_bhs - ext_a64_tbcc_tbl
	qword ext_mn_blt - ext_a64_tbcc_tbl, ext_mn_ble - ext_a64_tbcc_tbl, ext_mn_bgt - ext_a64_tbcc_tbl, ext_mn_bge - ext_a64_tbcc_tbl

ext_s_arg1:       byte "arg1", 0
ext_s_arg2:       byte "arg2", 0

// Diagnostics
ext_m_mode64:     byte "scoped 'do ... end' blocks require 64-bit mode", 0
ext_m_bad_alias:  byte "invalid alias name (reserved or syntax word)", 0
ext_m_dup_alias:  byte "duplicate active alias name in scope", 0
ext_m_max_alias:  byte "too many active aliases in scope", 0
ext_m_bad_reg:    byte "ineligible register for alias binding", 0
ext_m_bad_let:    byte "malformed 'let' binding (expected 'let name @ reg')", 0
ext_m_bad_mem:    byte "malformed memory operand (expected 'memW[p]' or 'memW[p +- expr]')", 0
ext_m_bad_store:  byte "malformed memory store (expected 'memW[p] = s')", 0
ext_m_bad_dst:    byte "assignment destination must be an active alias or eligible register", 0
ext_m_unk_alias:  byte "unknown alias name in scoped expression", 0
ext_m_log_imm_both: byte "logical immediate cannot be encoded on x86-64 or AArch64 (use movi + register op)", 0
ext_m_log_imm_x64:  byte "logical immediate cannot be encoded on x86-64 (use movi + register op)", 0
ext_m_log_imm_a64:  byte "logical immediate cannot be encoded on AArch64 (use movi + register op)", 0
ext_m_unary_inplace: byte "unary operation must be in-place (e.g. 'd = -d' or 'd = ~d')", 0
ext_m_twoaddr:    byte "binary operation requires destination alias on left-hand side", 0
ext_m_bad_imm:    byte "expected nonnegative integer literal or active alias", 0
ext_m_imm_rng:    byte "immediate operand out of single-instruction range", 0
ext_m_bad_sh:     byte "shift count must be an integer literal in 0..63", 0
ext_m_bad_rhs:    byte "malformed assignment right-hand side", 0
ext_m_shift_width: byte "variable shift count register width must match destination width", 0
ext_m_umulh_32:   byte "32-bit view is not allowed in umulh expression", 0
ext_m_umulh_shape: byte "malformed umulh expression (expected d = umulh(a, b) with 64-bit register aliases)", 0
ext_m_coloneq_np: byte "':=' is only allowed inside portable 'do' blocks", 0
ext_m_bad_flag:   byte "invalid flag guard (expected flags.z/c/n/v or ~flags.z/c/n/v)", 0
ext_m_cmp_sign:   byte "ordered comparison requires explicit signedness (<u, <=u, >u, >=u, <s, <=s, >s, >=s)", 0
ext_m_guard_kw:   byte "missing expected 'then' or 'do' after guard", 0
ext_m_bad_guard:  byte "malformed guard expression", 0
ext_m_bad_match:  byte "malformed 'match' header (expected eligible register or active alias)", 0
ext_m_no_when:    byte "'match' block requires at least one 'when' arm", 0
ext_m_bad_when:   byte "malformed 'when' arm (expected constant expressions followed by 'then' or 'goto')", 0
ext_m_after_goto: byte "expected 'when', 'else', or 'end' after 'when ... goto' arm", 0
ext_m_else_end:   byte "expected 'end' after 'else goto' in 'match' block", 0
ext_m_bad_goto:   byte "goto requires an explicit label target", 0
ext_m_brk:        byte "'break' is only valid inside a 'while' or 'repeat' loop", 0
ext_m_cnt:        byte "'continue' is only valid inside a 'while' or 'repeat' loop", 0
ext_m_dir:        byte "directives are not allowed inside scoped 'do ... end' blocks", 0
ext_m_unexp_kw:   byte "unexpected scoped block keyword", 0
ext_m_bad_st:     byte "unexpected token inside scoped 'do ... end' block", 0
ext_m_eof:        byte "unterminated scoped 'do ... end' block before EOF", 0
ext_m_bad_ad:     byte "malformed 'assert_distinct' (expected at least two comma-separated register names)", 0
ext_s_ad_abidot:  byte "abi.", 0
ext_s_ad_col32:   byte ":32", 0
ext_s_ad_p1:      byte "assert_distinct failed: '", 0
ext_s_ad_p2:      byte "' and '", 0
ext_s_ad_p3:      byte "' both resolve to ", 0
ext_s_ad_p4:      byte " on ", 0
ext_s_ad_a64:     byte "aarch64", 0
ext_s_ad_x64:     byte "x86_64", 0
ext_s_ad_unk1:    byte "assert_distinct: unknown register or alias '", 0
ext_s_ad_unk2:    byte "'", 0
align 4
ext_x64_reg_tbl:
	byte "rax",0, "rcx",0, "rdx",0, "rbx",0, "rsp",0, "rbp",0, "rsi",0, "rdi",0
	byte "r8",0,0, "r9",0,0, "r10",0, "r11",0, "r12",0, "r13",0, "r14",0, "r15",0
ext_m_port_abi:   byte "'do' requires --target sysv_x64, aapcs64, darwin_a64, darwin_x64, win64_x64, or win64_a64 (use 'do native' for arch-specific scoped blocks)", 0
ext_m_port_role:  byte "unavailable or unsupported ABI role in portable block", 0
ext_m_port_phys:  byte "physical register not allowed in portable block outside native arm", 0
ext_m_port_flag:  byte "flag guards ('flags.*') are not allowed in portable blocks", 0
ext_m_port_raw:   byte "raw instruction not allowed in portable block outside native arm", 0
ext_m_port_inv:   byte "'invoke' is not supported in portable milestone 1", 0
ext_m_port_stack: byte "'stack' memory base is only valid inside a 'frame' block", 0
ext_m_port_spill: byte "spill offset outside active frame locals", 0
ext_m_port_align: byte "portable 'invoke' inside 'frame' requires 'align 16'", 0
ext_m_port_fnest: byte "nested 'frame' block is not allowed", 0
ext_m_port_sh:    byte "shift count in portable block must be an integer literal in 1..width-1", 0
ext_m_at_op:      byte "'@alias' is only valid as a register operand inside a native arm", 0
ext_m_bad_at:     byte "malformed '@alias' operand (expected '@name' or '@name:32')", 0
ext_m_na_eif:     byte "elseif_arch/elseif_abi after else in native arm", 0
ext_m_na_else:    byte "duplicate else in native arm", 0
ext_m_exp_at_reg: byte "expected '@alias' register operand", 0
ext_m_at_64:      byte "64-bit '@alias' operand required (':32' not allowed here)", 0
ext_m_an_comma:   byte "expected ',' after destination in 'addr.near'", 0
ext_m_an_sym:     byte "expected symbol after ',' in 'addr.near'", 0
ext_m_as_frame:   byte "'addr_stack' is only valid inside a 'frame' block", 0
ext_m_as_comma:   byte "expected ',' after destination in 'addr_stack'", 0
ext_m_as_oob:     byte "stack address offset outside active frame locals", 0
ext_m_port_int:   byte "portable immediate requires a label-independent integer constant", 0
ext_m_port_tinv_fr: byte "portable 'tail_invoke' is not allowed inside a 'frame' block", 0
ext_m_port_tind_fr: byte "portable 'tail_invoke_ind' is not allowed inside a 'frame' block", 0
ext_m_port_ind_al:  byte "portable 'invoke_ind' inside 'frame' requires 'align 16'", 0
ext_m_mdisp_rng:    byte "memory displacement out of portable single-instruction range", 0
ext_m_astk_rng:     byte "stack address offset out of portable range (0..16 MiB - 1)", 0
ext_m_mmio_idx:     byte "portable mmio requires immediate offset only (no register index)", 0
ext_m_port_rot:     byte "rotate count in portable block must be an integer constant in 0..width-1", 0
ext_m_bad_bar:      byte "expected 'barrier.r', 'barrier.w', 'barrier.rw', or 'barrier.io'", 0
ext_m_bad_cache:    byte "expected 'cache.clean [@]ptr' or 'cache.clean_inval [@]ptr'", 0
ext_m_na_nonex_a64: byte "non-exhaustive native arm in portable block (missing arm for aapcs64)", 0
ext_m_na_nonex_x64: byte "non-exhaustive native arm in portable block (missing arm for sysv_x64)", 0
ext_m_bad_arch_c:   byte "unknown target in conditional (expected x86, x86_16, x86_32, x86_64, or aarch64)", 0
ext_m_bad_abi_c:    byte "unknown ABI target in if_abi/elseif_abi", 0
ext_kw_ldsym:       byte "ldsym", 0
ext_kw_sys_trap:    byte "sys_trap", 0
ext_kw_x86:         byte "x86", 0
ext_kw_x86_64:      byte "x86_64", 0
ext_kw_amd64:       byte "amd64", 0
ext_kw_aarch64:     byte "aarch64", 0
ext_kw_arm64:       byte "arm64", 0
ext_kw_x86_16:      byte "x86_16", 0
ext_kw_x86_32:      byte "x86_32", 0

// Physical register name tables for token-level @name / @name:32 resolution
ext_r_rax: byte "rax", 0
ext_r_rcx: byte "rcx", 0
ext_r_rdx: byte "rdx", 0
ext_r_rbx: byte "rbx", 0
ext_r_rsp: byte "rsp", 0
ext_r_rbp: byte "rbp", 0
ext_r_rsi: byte "rsi", 0
ext_r_rdi: byte "rdi", 0
ext_r_r8:  byte "r8", 0
ext_r_r9:  byte "r9", 0
ext_r_r10: byte "r10", 0
ext_r_r11: byte "r11", 0
ext_r_r12: byte "r12", 0
ext_r_r13: byte "r13", 0
ext_r_r14: byte "r14", 0
ext_r_r15: byte "r15", 0

ext_r_eax:  byte "eax", 0
ext_r_ecx:  byte "ecx", 0
ext_r_edx:  byte "edx", 0
ext_r_ebx:  byte "ebx", 0
ext_r_esp:  byte "esp", 0
ext_r_ebp:  byte "ebp", 0
ext_r_esi:  byte "esi", 0
ext_r_edi:  byte "edi", 0
ext_r_r8d:  byte "r8d", 0
ext_r_r9d:  byte "r9d", 0
ext_r_r10d: byte "r10d", 0
ext_r_r11d: byte "r11d", 0
ext_r_r12d: byte "r12d", 0
ext_r_r13d: byte "r13d", 0
ext_r_r14d: byte "r14d", 0
ext_r_r15d: byte "r15d", 0

ext_r_x0:  byte "x0", 0
ext_r_x1:  byte "x1", 0
ext_r_x2:  byte "x2", 0
ext_r_x3:  byte "x3", 0
ext_r_x4:  byte "x4", 0
ext_r_x5:  byte "x5", 0
ext_r_x6:  byte "x6", 0
ext_r_x7:  byte "x7", 0
ext_r_x8:  byte "x8", 0
ext_r_x9:  byte "x9", 0
ext_r_x10: byte "x10", 0
ext_r_x11: byte "x11", 0
ext_r_x12: byte "x12", 0
ext_r_x13: byte "x13", 0
ext_r_x14: byte "x14", 0
ext_r_x15: byte "x15", 0
ext_r_x16: byte "x16", 0
ext_r_x17: byte "x17", 0
ext_r_x18: byte "x18", 0
ext_r_x19: byte "x19", 0
ext_r_x20: byte "x20", 0
ext_r_x21: byte "x21", 0
ext_r_x22: byte "x22", 0
ext_r_x23: byte "x23", 0
ext_r_x24: byte "x24", 0
ext_r_x25: byte "x25", 0
ext_r_x26: byte "x26", 0
ext_r_x27: byte "x27", 0
ext_r_x28: byte "x28", 0
ext_r_x29: byte "x29", 0
ext_r_x30: byte "x30", 0

ext_r_w0:  byte "w0", 0
ext_r_w1:  byte "w1", 0
ext_r_w2:  byte "w2", 0
ext_r_w3:  byte "w3", 0
ext_r_w4:  byte "w4", 0
ext_r_w5:  byte "w5", 0
ext_r_w6:  byte "w6", 0
ext_r_w7:  byte "w7", 0
ext_r_w8:  byte "w8", 0
ext_r_w9:  byte "w9", 0
ext_r_w10: byte "w10", 0
ext_r_w11: byte "w11", 0
ext_r_w12: byte "w12", 0
ext_r_w13: byte "w13", 0
ext_r_w14: byte "w14", 0
ext_r_w15: byte "w15", 0
ext_r_w16: byte "w16", 0
ext_r_w17: byte "w17", 0
ext_r_w18: byte "w18", 0
ext_r_w19: byte "w19", 0
ext_r_w20: byte "w20", 0
ext_r_w21: byte "w21", 0
ext_r_w22: byte "w22", 0
ext_r_w23: byte "w23", 0
ext_r_w24: byte "w24", 0
ext_r_w25: byte "w25", 0
ext_r_w26: byte "w26", 0
ext_r_w27: byte "w27", 0
ext_r_w28: byte "w28", 0
ext_r_w29: byte "w29", 0
ext_r_w30: byte "w30", 0

align 8
ext_bit32_tbl:
	dword 1,2,4,8,16,32,64,128,256,512,1024,2048,4096,8192,16384,32768
align 8
ext_x64_r64_tbl:
	qword ext_r_rax - ext_x64_r64_tbl, ext_r_rcx - ext_x64_r64_tbl, ext_r_rdx - ext_x64_r64_tbl, ext_r_rbx - ext_x64_r64_tbl, ext_r_rsp - ext_x64_r64_tbl, ext_r_rbp - ext_x64_r64_tbl, ext_r_rsi - ext_x64_r64_tbl, ext_r_rdi - ext_x64_r64_tbl
	qword ext_r_r8 - ext_x64_r64_tbl,  ext_r_r9 - ext_x64_r64_tbl,  ext_r_r10 - ext_x64_r64_tbl, ext_r_r11 - ext_x64_r64_tbl, ext_r_r12 - ext_x64_r64_tbl, ext_r_r13 - ext_x64_r64_tbl, ext_r_r14 - ext_x64_r64_tbl, ext_r_r15 - ext_x64_r64_tbl
ext_x64_r32_tbl:
	qword ext_r_eax - ext_x64_r32_tbl,  ext_r_ecx - ext_x64_r32_tbl,  ext_r_edx - ext_x64_r32_tbl,  ext_r_ebx - ext_x64_r32_tbl,  ext_r_esp - ext_x64_r32_tbl,  ext_r_ebp - ext_x64_r32_tbl,  ext_r_esi - ext_x64_r32_tbl,  ext_r_edi - ext_x64_r32_tbl
	qword ext_r_r8d - ext_x64_r32_tbl,  ext_r_r9d - ext_x64_r32_tbl,  ext_r_r10d - ext_x64_r32_tbl, ext_r_r11d - ext_x64_r32_tbl, ext_r_r12d - ext_x64_r32_tbl, ext_r_r13d - ext_x64_r32_tbl, ext_r_r14d - ext_x64_r32_tbl, ext_r_r15d - ext_x64_r32_tbl
ext_a64_x_tbl:
	qword ext_r_x0 - ext_a64_x_tbl,  ext_r_x1 - ext_a64_x_tbl,  ext_r_x2 - ext_a64_x_tbl,  ext_r_x3 - ext_a64_x_tbl,  ext_r_x4 - ext_a64_x_tbl,  ext_r_x5 - ext_a64_x_tbl,  ext_r_x6 - ext_a64_x_tbl,  ext_r_x7 - ext_a64_x_tbl
	qword ext_r_x8 - ext_a64_x_tbl,  ext_r_x9 - ext_a64_x_tbl,  ext_r_x10 - ext_a64_x_tbl, ext_r_x11 - ext_a64_x_tbl, ext_r_x12 - ext_a64_x_tbl, ext_r_x13 - ext_a64_x_tbl, ext_r_x14 - ext_a64_x_tbl, ext_r_x15 - ext_a64_x_tbl
	qword ext_r_x16 - ext_a64_x_tbl, ext_r_x17 - ext_a64_x_tbl, ext_r_x18 - ext_a64_x_tbl, ext_r_x19 - ext_a64_x_tbl, ext_r_x20 - ext_a64_x_tbl, ext_r_x21 - ext_a64_x_tbl, ext_r_x22 - ext_a64_x_tbl, ext_r_x23 - ext_a64_x_tbl
	qword ext_r_x24 - ext_a64_x_tbl, ext_r_x25 - ext_a64_x_tbl, ext_r_x26 - ext_a64_x_tbl, ext_r_x27 - ext_a64_x_tbl, ext_r_x28 - ext_a64_x_tbl, ext_r_x29 - ext_a64_x_tbl, ext_r_x30 - ext_a64_x_tbl
ext_a64_w_tbl:
	qword ext_r_w0 - ext_a64_w_tbl,  ext_r_w1 - ext_a64_w_tbl,  ext_r_w2 - ext_a64_w_tbl,  ext_r_w3 - ext_a64_w_tbl,  ext_r_w4 - ext_a64_w_tbl,  ext_r_w5 - ext_a64_w_tbl,  ext_r_w6 - ext_a64_w_tbl,  ext_r_w7 - ext_a64_w_tbl
	qword ext_r_w8 - ext_a64_w_tbl,  ext_r_w9 - ext_a64_w_tbl,  ext_r_w10 - ext_a64_w_tbl, ext_r_w11 - ext_a64_w_tbl, ext_r_w12 - ext_a64_w_tbl, ext_r_w13 - ext_a64_w_tbl, ext_r_w14 - ext_a64_w_tbl, ext_r_w15 - ext_a64_w_tbl
	qword ext_r_w16 - ext_a64_w_tbl, ext_r_w17 - ext_a64_w_tbl, ext_r_w18 - ext_a64_w_tbl, ext_r_w19 - ext_a64_w_tbl, ext_r_w20 - ext_a64_w_tbl, ext_r_w21 - ext_a64_w_tbl, ext_r_w22 - ext_a64_w_tbl, ext_r_w23 - ext_a64_w_tbl
	qword ext_r_w24 - ext_a64_w_tbl, ext_r_w25 - ext_a64_w_tbl, ext_r_w26 - ext_a64_w_tbl, ext_r_w27 - ext_a64_w_tbl, ext_r_w28 - ext_a64_w_tbl, ext_r_w29 - ext_a64_w_tbl, ext_r_w30 - ext_a64_w_tbl

align 4
