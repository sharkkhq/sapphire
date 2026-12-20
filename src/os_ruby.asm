// src/os_ruby.asm — Ruby Capability-Handle OS Seam & Compiler Runtime (`sapphire.exe`)
// Portable across sysv_x64 and aapcs64. Zero POSIX paths, zero `/proc/self/exe`, zero ambient traversal.
// Included as both `sys` and `sapphire` by `src/sapphire_exe.asm`; all OS calls route through RubySandboxCaps.

// ---- Ruby Capability Descriptor (passed in abi.arg0 to `_start`) ----
struct RubySandboxCaps, layout=c
	vm_space:    u64            // +0   VM address-space capability handle
	std_dir_cap: u64            // +8   Read-only directory capability for `std/`
	src_dir_cap: u64            // +16  Read-only directory capability for input sources & `sapphire.toml`
	out_dir_cap: u64            // +24  Write/create directory capability for compiler outputs
	stdout_cap:  u64            // +32  Stream capability handle for standard output (fd 1)
	stderr_cap:  u64            // +40  Stream capability handle for standard error (fd 2)
	argv_ptr:    u64            // +48  Pointer to argv[0..argc-1] C-string array
	argc:        u64            // +56  Argument count
end
assert RubySandboxCaps.SIZE == 64

// ---- Explicit Ruby Capability Syscall ABI (<= 3 args: abi.arg0..arg2 -> abi.ret0) ----
RUBY_SYS_PROC_EXIT  = 0x01   // (code) -> noreturn
RUBY_SYS_VM_MAP     = 0x10   // (vm_space_cap, bytes, prot_flags) -> addr or <0
RUBY_SYS_VM_UNMAP   = 0x11   // (vm_space_cap, addr, bytes) -> 0 or <0
RUBY_SYS_CAP_OPEN   = 0x20   // (dir_cap, rel_path, open_flags) -> file_cap or <0
RUBY_SYS_CAP_READ   = 0x21   // (file_cap, buf, len) -> bytes_read or <0
RUBY_SYS_CAP_WRITE  = 0x22   // (cap, buf, len) -> bytes_written or <0
RUBY_SYS_CAP_CLOSE  = 0x23   // (cap) -> 0
RUBY_SYS_CAP_STAT   = 0x24   // (dir_cap, rel_path) -> 0 if exists or <0

RUBY_VM_PROT_RW     = 3      // READ | WRITE (strict W^X; never EXEC)
RUBY_OPEN_READ      = 1      // Read-only relative open within dir_cap
RUBY_OPEN_WRCREAT   = 2      // Create/truncate relative open within out_dir_cap

// ---- Toolchain Version Constants (matches root version.toml) ----
SAPPHIRE_VER_MAJOR = 0
SAPPHIRE_VER_MINOR = 1
SAPPHIRE_VER_PATCH = 0
STDLIB_VER_MAJOR = 1
STDLIB_VER_MINOR = 0
STDLIB_VER_PATCH = 0

// ---- Architecture & Mode Constants ----
ARCH_X86     = 0
ARCH_AARCH64 = 1

// ---- Canonical ABI Profile Constants ----
ABI_NONE       = 0
ABI_SYSV_X64   = 1
ABI_WIN64_X64  = 2
ABI_AAPCS64    = 3
ABI_WIN64_A64  = 4
ABI_DARWIN_A64 = 5
ABI_DARWIN_X64 = 6

// ---- Canonical GPU Target Profile Constants ----
GPU_NONE        = 0
GPU_ADRENO_A7XX = 1
GPU_AMD_RDNA2   = 2
GPU_AMD_RDNA3   = 3
GPU_SPIRV10     = 4
GPU_SHADER_IR   = 5
GPU_APPLE_MSL   = 6
GPU_INTEL_XE    = 7
GPU_NVIDIA_SM80 = 8
GPU_NVIDIA_SM30 = 9
GPU_NVIDIA_SM35 = 10
GPU_NVIDIA_SM50 = 11
GPU_INTEL_GEN9  = 12
GPU_INTEL_GEN12 = 13
GPU_INTEL_XE2   = 14
GPU_DXIL        = 15
GPU_CPU_SSE2    = 16
GPU_CPU_AVX2    = 17
GPU_CPU_NEON    = 18

FMT_RAW       = 0
FMT_ELF64_OBJ = 1
FMT_EXE       = 2

// ---- Optimization Levels (`--opt`) & NOP Alignment Sentinel ----
OPT_LVL_NONE   = 0
OPT_LVL_SAFE   = 1
OPT_LVL_MAX    = 2
ALIGN_FILL_NOP = 0x100

// ---- Relocation Operators (for --format elf64-obj) ----
RELOC_OP_NONE       = 0
RELOC_OP_LO12       = 1
RELOC_OP_GOT        = 2
RELOC_OP_GOT_LO12   = 3
RELOC_OP_TPREL_HI12 = 4
RELOC_OP_TPREL_LO12 = 5
RELOC_OP_GOTPCREL   = 6
RELOC_OP_PLT        = 7
RELOC_OP_TPOFF      = 8

// ---- ELF Region Attributes & Symbol Linkage ----
REG_ATTR_ALLOC        = 1
REG_ATTR_WRITE        = 2
REG_ATTR_EXEC         = 4
REG_ATTR_NOBITS       = 8
REG_ATTR_HAS_REQUIRES = 16
REG_ATTR_RELRO        = 32
REG_ATTR_ADDRESS      = 64
REG_ATTR_ALLOW_SIMD   = 128

// ---- Advise Flags & Contract Flags ----
ADVF_CONTRACTS    = 1
ADVF_EXPLAIN      = 2
ADVF_INTENT       = 4
ADVF_STRICT       = 8
ADVF_NO_SIMD      = 16
ADVF_LINT         = 32
ADVF_FMT          = 64
ADVF_FIX          = 128
ADVF_UNSAFE       = 256
ADVF_DIFF         = 512
ADVF_ALL_FILES    = 1024
ADVF_PIN_SAFE     = 2048
ADVF_NO_LINT      = 4096
ADVF_NO_FMT       = 8192
ADVF_CHECK_UNEMITTED = 16384
ADVF_FAILURES_ONLY = 32768
ADVF_JSON         = 65536
ADVF_STD_PIN      = 131072
ADVF_FIX_CONTRACTS = 262144

CT_FLG_CLOB_FLAGS = 1
CT_FLG_HAS_SMAX   = 2
CT_FLG_HAS_SNET   = 4
CT_FLG_NORETURN   = 8
CT_FLG_CALLBACK   = 16
CT_FLG_RAW_ENTRY  = 32

SYM_BIND_LOCAL  = 0
SYM_BIND_GLOBAL = 1
SYM_BIND_WEAK   = 2
SYM_VIS_DEFAULT = 0
SYM_VIS_HIDDEN  = 1
SYM_TYPE_NOTYPE = 0
SYM_TYPE_OBJECT = 1
SYM_TYPE_FUNC   = 2

// ---- Explicit CPU Feature Bits (matching C17 asm_core.h) ----
CPU_FEAT_ASIMD = 1
CPU_FEAT_SSE2  = 2
CPU_FEAT_SSE41 = 4
CPU_FEAT_AVX   = 8
CPU_FEAT_AVX2  = 16
CPU_FEAT_FMA3  = 32
CPU_FEAT_SHANI = 64


ARENA_SLAB_INIT = 4 * 1024 * 1024   // 4 MiB initial bump slab (holds State + CLI/early allocs)
ARENA_SLAB_MIN  = 8 * 1024 * 1024   // 8 MiB minimum chained slab size
SLAB_HDR_SIZE   = 24                // 24-byte slab header: (next_slab, slab_size, _pad)
OUT_INIT_CAP    = 512 * 1024        // 512 KiB initial output buffer (dedicated mmap, doubles on demand)

// ---- Global State Struct (pointed to by x28) ----
struct State
	arena_cur:   u64
	arena_end:   u64
	arch:        u64
	org:         u64
	has_org:     u64
	org_blocked: u64
	err_count:   u64
	out_buf:     u64
	out_len:     u64
	out_cap:     u64
	mods:        u64
	mod_len:     u64
	mod_cap:     u64
	syms:        u64
	sym_len:     u64
	sym_cap:     u64
	stmts:       u64
	stmt_len:    u64
	stmt_cap:    u64
	parse_ord:   u64
	dis_bits:    u64
	dis_src:     u64
	dis_fd:      u64
	tmp_buf:     u64
	cur_file:    u64
	cur_mod:     u64
	cur_scope:   u64
	cur_dollar:  u64
	allow_unres: u64
	layout_only: u64
	max_ord:     u64
	had_unres:   u64
	mcases:      u64
	mcase_len:   u64
	mcase_cap:   u64
	next_mid:    u64
	inc_dirs:    u64
	inc_len:     u64
	cli_defs:    u64
	cli_def_len: u64
	asserts:     u64
	assert_len:  u64
	assert_cap:  u64
	regions:     u64
	reg_len:     u64
	act_reg:     u64
	dollar_inv:  u64
	sym_ht:      u64
	loc_ht:      u64
	map_path:    u64
	list_path:   u64
	act_frame:   u64
	eval_frame:  u64
	next_frame:  u64
	frame_consts:    u64
	frame_const_len: u64
	frame_const_cap: u64
	out_fmt:         u64
	emit_reg:        u64
	exports:         u64
	export_len:      u64
	ev_rsym:         u64
	ev_rreg:         u64
	ev_radd:         u64
	ev_rop:          u64
	cur_stmt_off:    u64
	contracts:       u64
	contract_len:    u64
	adv_flags:       u64
	adv_hides:       u64
	adv_hide_len:    u64
	adv_ignores:     u64
	adv_ignore_len:  u64
	collect_adv:     u64
	diag_quiet:      u64
	eval_region:     i64
	shaders:         u64
	shader_len:      u64
	shader_cap:      u64
	show_expand:     u64
	marms:           u64
	marm_len:        u64
	abi:             u64
	abi_name:        u64
	arch_explicit:   u64
	inc_logical:     u64
	gpu:             u64
	gpu_name:        u64
	gc_enabled:      u64
	gc_kept:         u64
	gc_pruned:       u64
	gc_stmts_rm:     u64
	defogger_path:       u64
	cur_exp:         u64
	exp_buf:         u64
	exp_len:         u64
	exp_cap:         u64
	frames_buf:      u64
	frames_len:      u64
	defogger_ranges:     u64
	defogger_rlen:       u64
	defogger_rcap:       u64
	defogger_resv:       u64
	defogger_resv_len:   u64
	defogger_elf:        u64
	cb_fields:       u64
	cb_field_len:    u64
	pmap_old:        u64
	pmap_new:        u64
	pmap_len:        u64
	defogger_shaders:    u64
	defogger_shader_len: u64
	defogger_shader_cap: u64
	defogger_flc:        u64
	dep_path:        u64
	dep_list:        u64
	dep_len:         u64
	dep_cap:         u64
	pins:            u64
	pin_len:         u64
	port_chks:       u64
	port_chk_len:    u64
	port_chk_cap:    u64
	expand_notes:    u64
	expand_note_len: u64
	expand_note_cap: u64
	eval_gen:        u64
	proj_root:       u64
	config_path:     u64
	std_dir:         u64
	pkg_names:       u64
	pkg_paths:       u64
	pkg_len:         u64
	expand_out:      u64
	exe_ctx:         u64
	al_clobs:        u64
	al_clob_len:     u64
	slab_head:       u64
	out_mmap:        u64
	cwd_cache:       u64
	intern_tbl:      u64
	lex_scratch:     u64
	lex_scratch_cap: u64
	lex_scratch1:    u64
	lex_scratch1_cap: u64
	lex_scratch2:    u64
	lex_scratch2_cap: u64
	lex_scratch3:    u64
	lex_scratch3_cap: u64
	do_scratch:      u64
	do_scratch_cap:  u64
	embed_src:       u64
	incbins:         u64
	incbin_len:      u64
	incbin_cap:      u64
	exe_is_lib:      u64
	exe_lib_id:      u64
	lib_imps:        u64
	lib_imp_len:     u64
	lib_imp_cap:     u64
	lib_slots:       u64
	lib_slot_len:    u64
	lib_slot_cap:    u64
	export_cap:      u64
	contract_cap:    u64
	reg_cap:         u64
	contract_steps:  u64
	pkg_cap:         u64
	fuzz_cov:        u64
	fuzz_cov_id:     u64
	dfg_hlocs:       u64
	dfg_hloc_len:    u64
	dfg_hloc_cap:    u64
	dfg_hlocals:     u64
	dfg_hlocal_len:  u64
	dfg_hlocal_cap:  u64
	stdin_buf:       u64
	stdin_len:       u64
	only_syms:       u64
	only_len:        u64
	only_cap:        u64
	base_dir:        u64
	cli_pins:        u64
	cli_pin_len:     u64
	cli_pin_cap:     u64
	last_err_file:   u64
	last_err_line:   u64
	last_err_msg:    u64
	query_line:      u64
	query_out:       u64
	mod_alias_ht:    u64
	mod_alias_mask:  u64
	mod_alias_cnt:   u64
	ct_ht:           u64
	ct_ht_mask:      u64
	adv_ctx_out:     u64
	sym_ht_mask:     u64
	loc_ht_mask:     u64
	sym_ht_cnt:      u64
	loc_ht_cnt:      u64
	opt_level:       u64
	opt_applied:     u64
	prove_clauses:   u64
	prove_clause_len: u64
	prove_clause_cap: u64
	prove_annots:    u64
	prove_annot_len: u64
	prove_annot_cap: u64
	dllexport:       u64
	proj_name:       u64
	proj_targets:    u64
	proj_opt:        u64
	proj_prune:      u64
	proj_gpu:        u64
	proj_include:    u64
	chk_profile:     u64
	chk_flags_set:   u64
	chk_flags_val:   u64
	bin_tbl:         u64
	bin_len:         u64
	bin_cap:         u64
	chk_max_steps:   u64
end
assert State.SIZE == 1776
assert (State.SIZE & 7) == 0
assert State.lex_scratch3_cap + 8 == State.lex_scratch + 64

// AliasClobRec (48 bytes): cross-target `let` alias clobber record from ext.asm
ALC_FILE  = 0
ALC_LINE  = 8
ALC_RD    = 16
ALC_WR    = 24
ALC_WLINE = 32
ALC_SLOT  = 40      // 0 = aapcs64 (x0), 1 = aapcs64 (x1), 2 = sysv_x64 (rdx)
ALC_SIZE  = 48

ST_ARENA_CUR   = State.arena_cur
ST_ARENA_END   = State.arena_end
ST_ARCH        = State.arch
ST_ORG         = State.org
ST_HAS_ORG     = State.has_org
ST_ORG_BLOCKED = State.org_blocked
ST_ERR_COUNT   = State.err_count
ST_OUT_BUF     = State.out_buf
ST_OUT_LEN     = State.out_len
ST_OUT_CAP     = State.out_cap
ST_MODS        = State.mods
ST_MOD_LEN     = State.mod_len
ST_MOD_CAP     = State.mod_cap
ST_SYMS        = State.syms
ST_SYM_LEN     = State.sym_len
ST_SYM_CAP     = State.sym_cap
ST_STMTS       = State.stmts
ST_STMT_LEN    = State.stmt_len
ST_STMT_CAP    = State.stmt_cap
ST_PARSE_ORD   = State.parse_ord
ST_DIS_BITS    = State.dis_bits
ST_DIS_SRC     = State.dis_src
ST_DIS_FD      = State.dis_fd
ST_TMP_BUF     = State.tmp_buf
ST_CUR_FILE    = State.cur_file
ST_CUR_MOD     = State.cur_mod
ST_CUR_SCOPE   = State.cur_scope
ST_CUR_DOLLAR  = State.cur_dollar
ST_ALLOW_UNRES = State.allow_unres
ST_LAYOUT_ONLY = State.layout_only
ST_MAX_ORD     = State.max_ord
ST_HAD_UNRES   = State.had_unres
ST_MCASES      = State.mcases
ST_MCASE_LEN   = State.mcase_len
ST_MCASE_CAP   = State.mcase_cap
ST_NEXT_MID    = State.next_mid
ST_INC_DIRS    = State.inc_dirs
ST_INC_LEN     = State.inc_len
ST_CLI_DEFS    = State.cli_defs
ST_CLI_DEF_LEN = State.cli_def_len
ST_ASSERTS     = State.asserts
ST_ASSERT_LEN  = State.assert_len
ST_ASSERT_CAP  = State.assert_cap
ST_REGIONS     = State.regions
ST_REG_LEN     = State.reg_len
ST_ACT_REG     = State.act_reg
ST_DOLLAR_INV  = State.dollar_inv
ST_SYM_HT          = State.sym_ht
ST_LOC_HT          = State.loc_ht
ST_MAP_PATH        = State.map_path
ST_LIST_PATH       = State.list_path
ST_DEP_PATH        = State.dep_path
ST_DEP_LIST        = State.dep_list
ST_DEP_LEN         = State.dep_len
ST_DEP_CAP         = State.dep_cap
ST_ACT_FRAME       = State.act_frame
ST_EVAL_FRAME      = State.eval_frame
ST_NEXT_FRAME      = State.next_frame
ST_FRAME_CONSTS    = State.frame_consts
ST_FRAME_CONST_LEN = State.frame_const_len
ST_FRAME_CONST_CAP = State.frame_const_cap
ST_OUT_FMT         = State.out_fmt
ST_EMIT_REG        = State.emit_reg
ST_EXPORTS         = State.exports
ST_EXPORT_LEN      = State.export_len
ST_EV_RSYM         = State.ev_rsym
ST_EV_RREG         = State.ev_rreg
ST_EV_RADD         = State.ev_radd
ST_EV_ROP          = State.ev_rop
ST_CUR_STMT_OFF    = State.cur_stmt_off
ST_CONTRACTS       = State.contracts
ST_CONTRACT_LEN    = State.contract_len
ST_PINS            = State.pins
ST_PIN_LEN         = State.pin_len
ST_ADV_FLAGS       = State.adv_flags
ST_ADV_HIDES       = State.adv_hides
ST_ADV_HIDE_LEN    = State.adv_hide_len
ST_ADV_IGNORES     = State.adv_ignores
ST_ADV_IGNORE_LEN  = State.adv_ignore_len
ST_CB_FIELDS       = State.cb_fields
ST_CB_FIELD_LEN    = State.cb_field_len
ST_COLLECT_ADV     = State.collect_adv
ST_DIAG_QUIET      = State.diag_quiet
ST_EVAL_REGION     = State.eval_region
ST_SHADERS         = State.shaders
ST_SHADER_LEN      = State.shader_len
ST_SHADER_CAP      = State.shader_cap
ST_SHOW_EXPAND     = State.show_expand
ST_MARMS           = State.marms
ST_MARM_LEN        = State.marm_len
ST_ABI             = State.abi
ST_ABI_NAME        = State.abi_name
ST_ARCH_EXPLICIT   = State.arch_explicit
ST_INC_LOGICAL     = State.inc_logical
ST_GPU             = State.gpu
ST_GPU_NAME        = State.gpu_name
ST_GC_ENABLED      = State.gc_enabled
ST_GC_KEPT         = State.gc_kept
ST_GC_PRUNED       = State.gc_pruned
ST_GC_STMTS_RM     = State.gc_stmts_rm
ST_DEFOGGER_PATH   = State.defogger_path
ST_CUR_EXP         = State.cur_exp
ST_EXP_BUF         = State.exp_buf
ST_EXP_LEN         = State.exp_len
ST_EXP_CAP         = State.exp_cap
ST_FRAMES_BUF      = State.frames_buf
ST_FRAMES_LEN      = State.frames_len
ST_DFG_RANGES      = State.defogger_ranges
ST_DFG_RLEN        = State.defogger_rlen
ST_DFG_RCAP        = State.defogger_rcap
ST_DFG_RESV        = State.defogger_resv
ST_DFG_RESV_LEN    = State.defogger_resv_len
ST_DFG_ELF         = State.defogger_elf
ST_PMAP_OLD        = State.pmap_old
ST_PMAP_NEW        = State.pmap_new
ST_PMAP_LEN        = State.pmap_len
ST_DFG_SHADERS     = State.defogger_shaders
ST_DFG_SHLEN       = State.defogger_shader_len
ST_DFG_SHCAP       = State.defogger_shader_cap
ST_DFG_FLC         = State.defogger_flc
ST_PCHKS           = State.port_chks
ST_PCHK_LEN        = State.port_chk_len
ST_PCHK_CAP        = State.port_chk_cap
ST_EXPAND_NOTES    = State.expand_notes
ST_EXPAND_NOTE_LEN = State.expand_note_len
ST_EXPAND_NOTE_CAP = State.expand_note_cap
ST_EVAL_GEN        = State.eval_gen
ST_PROJ_ROOT       = State.proj_root
ST_CONFIG_PATH     = State.config_path
ST_STD_DIR         = State.std_dir
ST_PKG_NAMES       = State.pkg_names
ST_PKG_PATHS       = State.pkg_paths
ST_PKG_LEN         = State.pkg_len
ST_PKG_CAP         = State.pkg_cap
ST_FUZZ_COV        = State.fuzz_cov
ST_FUZZ_COV_ID     = State.fuzz_cov_id
ST_DFG_HLOCS       = State.dfg_hlocs
ST_DFG_HLOC_LEN    = State.dfg_hloc_len
ST_DFG_HLOC_CAP    = State.dfg_hloc_cap
ST_DFG_HLOCALS     = State.dfg_hlocals
ST_DFG_HLOCAL_LEN  = State.dfg_hlocal_len
ST_DFG_HLOCAL_CAP  = State.dfg_hlocal_cap
ST_EXPAND_OUT      = State.expand_out
ST_EXE_CTX         = State.exe_ctx
ST_AL_CLOBS        = State.al_clobs
ST_AL_CLOB_LEN     = State.al_clob_len
ST_SLAB_HEAD       = State.slab_head
ST_OUT_MMAP        = State.out_mmap
ST_CWD_CACHE       = State.cwd_cache
ST_INTERN_TBL       = State.intern_tbl
ST_LEX_SCRATCH      = State.lex_scratch
ST_LEX_SCRATCH_CAP  = State.lex_scratch_cap
ST_LEX_SCRATCH1     = State.lex_scratch1
ST_LEX_SCRATCH1_CAP = State.lex_scratch1_cap
ST_LEX_SCRATCH2     = State.lex_scratch2
ST_LEX_SCRATCH2_CAP = State.lex_scratch2_cap
ST_LEX_SCRATCH3     = State.lex_scratch3
ST_LEX_SCRATCH3_CAP = State.lex_scratch3_cap
ST_DO_SCRATCH       = State.do_scratch
ST_DO_SCRATCH_CAP   = State.do_scratch_cap
ST_EMBED_SRC       = State.embed_src
ST_INCBINS         = State.incbins
ST_INCBIN_LEN      = State.incbin_len
ST_INCBIN_CAP      = State.incbin_cap
ST_EXE_IS_LIB      = State.exe_is_lib
ST_EXE_LIB_ID      = State.exe_lib_id
ST_LIB_IMPS        = State.lib_imps
ST_LIB_IMP_LEN     = State.lib_imp_len
ST_LIB_IMP_CAP     = State.lib_imp_cap
ST_LIB_SLOTS       = State.lib_slots
ST_LIB_SLOT_LEN    = State.lib_slot_len
ST_LIB_SLOT_CAP    = State.lib_slot_cap
ST_EXPORT_CAP      = State.export_cap
ST_CONTRACT_CAP    = State.contract_cap
ST_REG_CAP         = State.reg_cap
ST_CONTRACT_STEPS  = State.contract_steps
ST_STDIN_BUF       = State.stdin_buf
ST_STDIN_LEN       = State.stdin_len
ST_ONLY_SYMS       = State.only_syms
ST_ONLY_LEN        = State.only_len
ST_ONLY_CAP        = State.only_cap
ST_BASE_DIR        = State.base_dir
ST_CLI_PINS        = State.cli_pins
ST_CLI_PIN_LEN     = State.cli_pin_len
ST_CLI_PIN_CAP     = State.cli_pin_cap
ST_LAST_ERR_FILE   = State.last_err_file
ST_LAST_ERR_LINE   = State.last_err_line
ST_LAST_ERR_MSG    = State.last_err_msg
ST_QUERY_LINE      = State.query_line
ST_QUERY_OUT       = State.query_out
ST_MOD_ALIAS_HT    = State.mod_alias_ht
ST_MOD_ALIAS_MASK  = State.mod_alias_mask
ST_MOD_ALIAS_CNT   = State.mod_alias_cnt
ST_CT_HT           = State.ct_ht
ST_CT_HT_MASK      = State.ct_ht_mask
ST_ADV_CTX_OUT     = State.adv_ctx_out
ST_SYM_HT_MASK     = State.sym_ht_mask
ST_LOC_HT_MASK     = State.loc_ht_mask
ST_SYM_HT_CNT      = State.sym_ht_cnt
ST_LOC_HT_CNT      = State.loc_ht_cnt
ST_OPT_LEVEL       = State.opt_level
ST_OPT_APPLIED     = State.opt_applied
ST_PROVE_CLAUSES   = State.prove_clauses
ST_PROVE_CLAUSE_LEN = State.prove_clause_len
ST_PROVE_CLAUSE_CAP = State.prove_clause_cap
ST_PROVE_ANNOTS    = State.prove_annots
ST_PROVE_ANNOT_LEN = State.prove_annot_len
ST_PROVE_ANNOT_CAP = State.prove_annot_cap
ST_DLLEXPORT       = State.dllexport
ST_PROJ_NAME       = State.proj_name
ST_PROJ_TARGETS    = State.proj_targets
ST_PROJ_OPT        = State.proj_opt
ST_PROJ_PRUNE      = State.proj_prune
ST_PROJ_GPU        = State.proj_gpu
ST_PROJ_INCLUDE    = State.proj_include
ST_CHK_PROFILE     = State.chk_profile
ST_CHK_FLAGS_SET   = State.chk_flags_set
ST_CHK_FLAGS_VAL   = State.chk_flags_val
ST_BIN_TBL         = State.bin_tbl
ST_BIN_LEN         = State.bin_len
ST_BIN_CAP         = State.bin_cap
ST_CHK_MAX_STEPS   = State.chk_max_steps
ST_SIZE            = State.SIZE

// MatchArmMeta (64 bytes, recorded during --advise for direct-match-dispatch)
MAM_FILE       = 0
MAM_LINE       = 8
MAM_CMP_START  = 16
MAM_BODY_START = 24
MAM_BODY_END   = 32
MAM_HAS_EXIT   = 40
MAM_EXIT_IDX   = 48
MAM_MOD        = 56
MAM_SIZE       = 64

struct ContractDecl
	mod_idx:   u64
	sym_name:  u64
	file:      u64
	line:      u64
	in_mask:   u64
	in_vec:    u64
	out_mask:  u64
	out_vec:   u64
	clob_mask: u64
	clob_vec:  u64
	flags:     u64
	stack_max: u64
	stack_net: u64
end
assert ContractDecl.SIZE == 104
CT_MOD       = ContractDecl.mod_idx
CT_NAME      = ContractDecl.sym_name
CT_FILE      = ContractDecl.file
CT_LINE      = ContractDecl.line
CT_IN_MASK   = ContractDecl.in_mask
CT_IN_VEC    = ContractDecl.in_vec
CT_OUT_MASK  = ContractDecl.out_mask
CT_OUT_VEC   = ContractDecl.out_vec
CT_CLOB_MASK = ContractDecl.clob_mask
CT_CLOB_VEC  = ContractDecl.clob_vec
CT_FLAGS     = ContractDecl.flags
CT_STACK_MAX = ContractDecl.stack_max
CT_STACK_NET = ContractDecl.stack_net
CT_SIZE      = ContractDecl.SIZE

// Formal verification clauses attached to contracts (side-table ST_PROVE_CLAUSES)
PC_REQUIRES = 1
PC_ENSURES  = 2
PC_READS    = 3
PC_WRITES   = 4
PC_DISJOINT = 5

struct ProveClause
	contract_idx: u64
	kind:         u64
	file:         u64
	line:         u64
	text:         u64
	mod_idx:      u64
end
assert ProveClause.SIZE == 48
PCL_CT_IDX = ProveClause.contract_idx
PCL_KIND   = ProveClause.kind
PCL_FILE   = ProveClause.file
PCL_LINE   = ProveClause.line
PCL_TEXT   = ProveClause.text
PCL_MOD    = ProveClause.mod_idx
PCL_SIZE   = ProveClause.SIZE

// Inline formal verification annotations from // prove: ... (ST_PROVE_ANNOTS)
PA_INVARIANT = 1
PA_ASSERT    = 2
PA_ASSUME    = 3
PA_DECREASES = 4

struct ProveAnnot
	file:     u64
	line:     u64
	kind:     u64
	text:     u64
	reserved: u64
end
assert ProveAnnot.SIZE == 40
PAN_FILE = ProveAnnot.file
PAN_LINE = ProveAnnot.line
PAN_KIND = ProveAnnot.kind
PAN_TEXT = ProveAnnot.text
PAN_SIZE = ProveAnnot.SIZE

// Prove mode flags (CliCfg.prove_flags)
PROVEF_EQUIV       = 1
PROVEF_CHECK_MEM   = 2
PROVEF_CHECK_ARITH = 4

struct AdvIgnore
	file: u64
	line: u64
	text: u64
end
assert AdvIgnore.SIZE == 24
AI_IGN_FILE = AdvIgnore.file
AI_IGN_LINE = AdvIgnore.line
AI_IGN_TEXT = AdvIgnore.text
AI_IGN_SIZE = AdvIgnore.SIZE

struct CbFieldRec
	mod_idx:  u64
	sname:    u64
	fname:    u64
	offset:   u64
	file:     u64
	line:     u64
	cb_text:  u64
	reserved: u64
end
assert CbFieldRec.SIZE == 64
CBF_MOD    = CbFieldRec.mod_idx
CBF_SNAME  = CbFieldRec.sname
CBF_FNAME  = CbFieldRec.fname
CBF_OFF    = CbFieldRec.offset
CBF_FILE   = CbFieldRec.file
CBF_LINE   = CbFieldRec.line
CBF_TEXT   = CbFieldRec.cb_text
CBF_SIZE   = CbFieldRec.SIZE

struct RegRec
	mod_idx:     u64
	name:        u64
	emitted:     u64
	stmts:       u64
	stmt_len:    u64
	stmt_cap:    u64
	asserts:     u64
	asrt_len:    u64
	asrt_cap:    u64
	mcases:      u64
	mcase_len:   u64
	mcase_cap:   u64
	reqs:        u64
	align_v:     u64
	has_attrs:   u64
	attrs:       u64
	from_import: u64
	data_buf:    u64
	data_len:    u64
	relocs:      u64
	reloc_len:   u64
	address_expr: u64
	address_mod: i64
	address_scope: i64
	params:      u64
	param_len:   u64
	marms:       u64
	marm_len:    u64
	reloc_cap:   u64
end
assert RegRec.SIZE == 232

RG_MOD       = RegRec.mod_idx
RG_NAME      = RegRec.name
RG_EMITTED   = RegRec.emitted
RG_STMTS     = RegRec.stmts
RG_STMT_LEN  = RegRec.stmt_len
RG_STMT_CAP  = RegRec.stmt_cap
RG_ASSERTS   = RegRec.asserts
RG_ASRT_LEN  = RegRec.asrt_len
RG_ASRT_CAP  = RegRec.asrt_cap
RG_MCASES    = RegRec.mcases
RG_MCASE_LEN = RegRec.mcase_len
RG_MCASE_CAP = RegRec.mcase_cap
RG_REQS      = RegRec.reqs
RG_ALIGN     = RegRec.align_v
RG_HAS_ATTRS = RegRec.has_attrs
RG_ATTRS     = RegRec.attrs
RG_FROM_IMP  = RegRec.from_import
RG_DATA_BUF  = RegRec.data_buf
RG_DATA_LEN  = RegRec.data_len
RG_RELOCS    = RegRec.relocs
RG_RELOC_LEN = RegRec.reloc_len
RG_ADDR_EXPR = RegRec.address_expr
RG_ADDR_MOD  = RegRec.address_mod
RG_ADDR_SCOPE = RegRec.address_scope
RG_PARAMS    = RegRec.params
RG_PARAM_LEN = RegRec.param_len
RG_MARMS     = RegRec.marms
RG_MARM_LEN  = RegRec.marm_len
RG_RELOC_CAP = RegRec.reloc_cap
RG_SIZE      = RegRec.SIZE

struct RegionParam
	name:      u64
	default_expr: u64
	arg_expr:  u64
	arg_mod:   i64
	arg_scope: i64
	arg_region: i64
	evaluating: u64
end
assert RegionParam.SIZE == 56
RP_NAME = RegionParam.name
RP_DEFAULT = RegionParam.default_expr
RP_ARG = RegionParam.arg_expr
RP_ARG_MOD = RegionParam.arg_mod
RP_ARG_SCOPE = RegionParam.arg_scope
RP_ARG_REGION = RegionParam.arg_region
RP_EVAL = RegionParam.evaluating
RP_SIZE = RegionParam.SIZE

struct ExportDecl
	mod_idx: u64
	name:    u64
	meta:    u64
	file:    u64
	line:    u64
end
assert ExportDecl.SIZE == 40
ED_MOD  = ExportDecl.mod_idx
ED_NAME = ExportDecl.name
ED_META = ExportDecl.meta
ED_FILE = ExportDecl.file
ED_LINE = ExportDecl.line
ED_SIZE = ExportDecl.SIZE

struct ObjReloc
	offset:  u64
	r_type:  u64
	sym_idx: u64
	addend:  u64
end
assert ObjReloc.SIZE == 32
OR_OFFSET = ObjReloc.offset
OR_TYPE   = ObjReloc.r_type
OR_SYM    = ObjReloc.sym_idx
OR_ADDEND = ObjReloc.addend
OR_SIZE   = ObjReloc.SIZE

struct MatchCase
	mid:      u64
	mod_idx:  u64
	scope:    u64
	is_zero:  u64
	expr_ptr: u64
	line:     u64
	file:     u64
	stmt_idx: u64
end
assert MatchCase.SIZE == 64

MC_MID      = MatchCase.mid
MC_MOD      = MatchCase.mod_idx
MC_SCOPE    = MatchCase.scope
MC_IS_ZERO  = MatchCase.is_zero
MC_EXPR     = MatchCase.expr_ptr
MC_LINE     = MatchCase.line
MC_FILE     = MatchCase.file
MC_STMT_IDX = MatchCase.stmt_idx
MC_SIZE     = MatchCase.SIZE

struct AssertCheck
	mod_idx:  u64
	scope:    u64
	stmt_idx: u64
	lhs:      u64
	op:       u64
	rhs:      u64
	line:     u64
	file:     u64
end
assert AssertCheck.SIZE == 64

AS_MOD      = AssertCheck.mod_idx
AS_SCOPE    = AssertCheck.scope
AS_STMT     = AssertCheck.stmt_idx
AS_LHS      = AssertCheck.lhs
AS_OP       = AssertCheck.op
AS_RHS      = AssertCheck.rhs
AS_LINE     = AssertCheck.line
AS_FILE     = AssertCheck.file
AS_SIZE     = AssertCheck.SIZE

// ---- Token Kinds & Struct ----
enum Tok
	EOF
	NEWLINE
	IDENT
	DOT_IDENT
	INT
	STRING
	DOLLAR
	COLON
	COMMA
	LBRACKET
	RBRACKET
	LPAREN
	RPAREN
	PLUS
	MINUS
	STAR
	TILDE
	AMP
	CARET
	PIPE
	SHL
	SHR
	EQ
	DOT
	HASH
	BANG
	EQEQ
	NEQ
	AT
	LT
	LE
	GT
	GE
	PLUSEQ
	MINUSEQ
	AMPEQ
	PIPEEQ
	SHLEQ
	SHREQ
	FLOAT
	LBRACE
	RBRACE
	STAREQ
	ASHREQ
	COLONEQ
	CARETEQ
end
assert Tok.COUNT == 46

TOK_EOF       = Tok.EOF
TOK_NEWLINE   = Tok.NEWLINE
TOK_IDENT     = Tok.IDENT
TOK_DOT_IDENT = Tok.DOT_IDENT
TOK_INT       = Tok.INT
TOK_STRING    = Tok.STRING
TOK_DOLLAR    = Tok.DOLLAR
TOK_COLON     = Tok.COLON
TOK_COMMA     = Tok.COMMA
TOK_LBRACKET  = Tok.LBRACKET
TOK_RBRACKET  = Tok.RBRACKET
TOK_LPAREN    = Tok.LPAREN
TOK_RPAREN    = Tok.RPAREN
TOK_PLUS      = Tok.PLUS
TOK_MINUS     = Tok.MINUS
TOK_STAR      = Tok.STAR
TOK_TILDE     = Tok.TILDE
TOK_AMP       = Tok.AMP
TOK_CARET     = Tok.CARET
TOK_PIPE      = Tok.PIPE
TOK_SHL       = Tok.SHL
TOK_SHR       = Tok.SHR
TOK_EQ        = Tok.EQ
TOK_DOT       = Tok.DOT
TOK_HASH      = Tok.HASH
TOK_BANG      = Tok.BANG
TOK_EQEQ      = Tok.EQEQ
TOK_NEQ       = Tok.NEQ
TOK_AT        = Tok.AT
TOK_LT        = Tok.LT
TOK_LE        = Tok.LE
TOK_GT        = Tok.GT
TOK_GE        = Tok.GE
TOK_PLUSEQ    = Tok.PLUSEQ
TOK_MINUSEQ   = Tok.MINUSEQ
TOK_AMPEQ     = Tok.AMPEQ
TOK_PIPEEQ    = Tok.PIPEEQ
TOK_SHLEQ     = Tok.SHLEQ
TOK_SHREQ     = Tok.SHREQ
TOK_FLOAT     = Tok.FLOAT
TOK_LBRACE    = Tok.LBRACE
TOK_RBRACE    = Tok.RBRACE
TOK_STAREQ    = Tok.STAREQ
TOK_ASHREQ    = Tok.ASHREQ
TOK_COLONEQ   = Tok.COLONEQ
TOK_CARETEQ   = Tok.CARETEQ

struct Token
	kind: u64
	line: u64
	text: u64
	lo:   u64
	hi:   u64
end
assert Token.SIZE == 40

TK_KIND = Token.kind
TK_LINE = Token.line
TK_TEXT = Token.text
TK_LO   = Token.lo
TK_HI   = Token.hi
TK_SIZE = Token.SIZE

// ---- Expr Kinds & Struct ----
enum ExprKind
	INT
	DOLLAR
	SYM
	LOCAL
	QUAL
	UNARY
	BINARY
	PRIV_SYM
	RELOC
end
assert ExprKind.COUNT == 9

EXPR_INT      = ExprKind.INT
EXPR_DOLLAR   = ExprKind.DOLLAR
EXPR_SYM      = ExprKind.SYM
EXPR_LOCAL    = ExprKind.LOCAL
EXPR_QUAL     = ExprKind.QUAL
EXPR_UNARY    = ExprKind.UNARY
EXPR_BINARY   = ExprKind.BINARY
EXPR_PRIV_SYM = ExprKind.PRIV_SYM
EXPR_RELOC    = ExprKind.RELOC

struct Expr
	kind: u64
	line: u64
	lo:   u64
	hi:   u64
	a:    u64
	b:    u64
	op:   u64
	file: u64
end
assert Expr.SIZE == 64

EX_KIND = Expr.kind
EX_LINE = Expr.line
EX_LO   = Expr.lo
EX_HI   = Expr.hi
EX_A    = Expr.a
EX_B    = Expr.b
EX_OP   = Expr.op
EX_FILE = Expr.file
EX_SIZE = Expr.SIZE

// EvalResult flags (returned in x2 alongside x0=lo, x1=hi)
EVF_ADDR      = 1
EVF_LABEL_DEP = 2
EVF_UNRES     = 4

// ---- Module Struct ----
struct Module
	path:     u64
	norm:     u64
	name:     u64
	src:      u64
	in_stack: u64
	aliases:  u64
	flags:    u64
end
assert Module.SIZE == 56

MOD_PATH     = Module.path
MOD_NORM     = Module.norm
MOD_NAME     = Module.name
MOD_SRC      = Module.src
MOD_IN_STACK = Module.in_stack
MOD_ALIASES  = Module.aliases
MOD_FLAGS    = Module.flags
MOD_SIZE     = Module.SIZE

MODF_UNIT    = 1
MODF_HAS_VER = 2

// ---- Per-Module Lexical Alias Entry ----
struct ModAlias
	name:   u64
	target: u64
	next:   u64
end
assert ModAlias.SIZE == 24

MA_NAME   = ModAlias.name
MA_TARGET = ModAlias.target
MA_NEXT   = ModAlias.next
MA_SIZE   = ModAlias.SIZE

// ---- Symbol Kinds & Struct ----
enum SymKind
	LABEL
	LOCAL_LABEL
	CONST
	PRIVATE_LABEL
	EXTERN
	ALIAS
end
assert SymKind.COUNT == 6

SYM_LABEL         = SymKind.LABEL
SYM_LOCAL_LABEL   = SymKind.LOCAL_LABEL
SYM_CONST         = SymKind.CONST
SYM_PRIVATE_LABEL = SymKind.PRIVATE_LABEL
SYM_EXTERN        = SymKind.EXTERN
SYM_ALIAS         = SymKind.ALIAS

struct Symbol
	kind:      u64
	name:      u64
	mod_idx:   u64
	parent:    u64
	file:      u64
	line:      u64
	order:     u64
	addr:      u64
	addr_def:  u64
	eval_st:   u64
	cache_lo:  u64
	cache_hi:  u64
	cache_flg: u64
	reg_idx:   u64
	obj_meta:  u64
	sym_size:  u64
end
assert Symbol.SIZE == 128

SM_KIND      = Symbol.kind
SM_NAME      = Symbol.name
SM_MOD       = Symbol.mod_idx
SM_PARENT    = Symbol.parent
SM_FILE      = Symbol.file
SM_LINE      = Symbol.line
SM_ORDER     = Symbol.order
SM_ADDR      = Symbol.addr
SM_ADDR_DEF  = Symbol.addr_def
SM_EVAL_ST   = Symbol.eval_st
SM_CACHE_LO  = Symbol.cache_lo
SM_CACHE_HI  = Symbol.cache_hi
SM_CACHE_FLG = Symbol.cache_flg
SM_REG_IDX   = Symbol.reg_idx
SM_OBJ_META  = Symbol.obj_meta
SM_SYM_SIZE  = Symbol.sym_size
SM_SIZE      = Symbol.SIZE

// ---- Stmt Kinds & Struct ----
enum StmtKind
	LABEL
	ANCHOR
	DATA
	FILL
	ALIGN
	PADTO
	RESERVE
	INSN
	EMIT_REG
end
assert StmtKind.COUNT == 9

STMT_LABEL    = StmtKind.LABEL
STMT_ANCHOR   = StmtKind.ANCHOR
STMT_DATA     = StmtKind.DATA
STMT_FILL     = StmtKind.FILL
STMT_ALIGN    = StmtKind.ALIGN
STMT_PADTO    = StmtKind.PADTO
STMT_RESERVE  = StmtKind.RESERVE
STMT_INSN     = StmtKind.INSN
STMT_EMIT_REG = StmtKind.EMIT_REG

struct Stmt
	kind:     u64
	file:     u64
	line:     u64
	mod_id:   u64
	scope:    u64
	bits:     u64
	offset:   u64
	size_b:   u64
	arg1:     u64
	arg2:     u64
	arg3:     u64
	src_reg:  u64
	frame_id: u64
	sugar:    u64
	mech_call: u64
	exp_id:   u64
end
assert Stmt.SIZE == 128

SN_KIND     = Stmt.kind
SN_FILE     = Stmt.file
SN_LINE     = Stmt.line
SN_MOD      = Stmt.mod_id
SN_SCOPE    = Stmt.scope
SN_BITS     = Stmt.bits
SN_OFFSET   = Stmt.offset
SN_SIZE_B   = Stmt.size_b
SN_ARG1     = Stmt.arg1
SN_ARG2     = Stmt.arg2
SN_ARG3     = Stmt.arg3
SN_SRC_REG  = Stmt.src_reg
SN_FRAME_ID = Stmt.frame_id
SN_SUGAR    = Stmt.sugar
SN_MECH_CALL = Stmt.mech_call
SN_EXP_ID   = Stmt.exp_id
SN_SIZE     = Stmt.SIZE

struct DataItem
	kind: u64
	line: u64
	ptr:  u64
	len:  u64
end
assert DataItem.SIZE == 32

DI_KIND = DataItem.kind
DI_LINE = DataItem.line
DI_PTR  = DataItem.ptr
DI_LEN  = DataItem.len
DI_SIZE = DataItem.SIZE

struct IncbinRec
	path:   u64
	data:   u64
	len:    u64
	mod_id: u64
end
assert IncbinRec.SIZE == 32

IB_PATH = IncbinRec.path
IB_DATA = IncbinRec.data
IB_LEN  = IncbinRec.len
IB_MOD  = IncbinRec.mod_id
IB_SIZE = IncbinRec.SIZE

// ---- Host Entry (called from spine._start with arg0=argc, arg1=argv, state=State*) ----
align 4
host_main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let s_argc @ abi.s0, s_argv @ abi.s1, verb @ abi.s2, in_path @ abi.s3, out_path @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cfg: u64, dis_buf: u64, dis_len: u64, snap: u64, ti: u64, ntgts: u64, overall_rc: u64, sv_obuf: u64, sv_ocap: u64, sv_ommap: u64, slab_next: u64), align 16
			s_argc = a0
			s_argv = a1

			if s_argc <s 2 then
				a0 = 2
				addr.near @a1, msg_missing_verb
				invoke sys.write_cstr
				a0 = 2
				invoke cli.print_usage
				goto .exit_usage
			end

			a0 = s_argc
			a1 = s_argv
			invoke cli.resolve_verb
			verb = r0
			if r1 ~= 0 then
				s_argc -= 1
				s_argv += 8
			end

			if verb == cli.VERB_HELP then
				a0 = 1
				invoke cli.print_usage
				a0 = 0
				invoke sys.exit
			end

			movi @t1, cli.VERB_HELP_ALL
			if verb == t1 then
				a0 = 1
				invoke cli.print_usage_all
				a0 = 0
				invoke sys.exit
			end

			match verb
				when cli.VERB_BUILD, cli.VERB_CHECK, cli.VERB_ADVISE, cli.VERB_DISASM, cli.VERB_EXPAND then
				else
					t1 = cli.VERB_EXPORT >> 16
					t1 <<= 16
					if verb ~= t1 then
						a0 = 2
						addr.near @a1, msg_bad_verb
						invoke sys.write_cstr
						a0 = 2
						invoke cli.print_usage
						goto .exit_usage
					end
			end

			a0 = cli.CFG_SIZE
			invoke sys.alloc
			mem64[stack + frame.cfg] = r0

			a0 = verb
			a1 = s_argc
			a2 = s_argv
			a3 = mem64[stack + frame.cfg]
			invoke cli.parse_verb_args
			if r0 == cli.PARSE_HELP then
				a0 = 1
				invoke cli.print_usage
				a0 = 0
				invoke sys.exit
			end
			if r0 == cli.PARSE_HELP_ALL then
				a0 = 1
				invoke cli.print_usage_all
				a0 = 0
				invoke sys.exit
			end
			if r0 ~= cli.PARSE_OK then
				goto .exit_usage
			end

			t0 = mem64[stack + frame.cfg]
			in_path = mem64[t0 + cli.CFG_IN]
			out_path = mem64[t0 + cli.CFG_OUT]

			t1 = cli.VERB_QUERY
			if verb == t1 then
				a0 = t0
				invoke query.run_query_cmd
				a0 := r0
				invoke sys.exit
			end
			t1 = cli.VERB_SCAFFOLD >> 16
			t1 <<= 16
			if verb == t1 then
				a0 = t0
				invoke scaffold.run_scaffold_cmd
				a0 := r0
				invoke sys.exit
			end
			t1 = cli.VERB_FIX >> 16
			t1 <<= 16
			if verb == t1 then
				invoke toml.discover_and_load
				if r0 == 0 then
					goto .exit_err
				end
				invoke toml.discover_std
				a0 = verb
				a1 = mem64[stack + frame.cfg]
				invoke cli.apply_toml_defaults
				if r0 == 2 then
					goto .exit_usage
				end
				if r0 ~= 0 then
					goto .exit_err
				end
				t0 = mem64[stack + frame.cfg]
				t1 = mem64[t0 + cli.CFG_FLAGS]
				movi @a0, cli.CFGF_FMT_ONLY
				t1 &= a0
				if t1 ~= 0 then
					t1 = 1
					mem64[state + ST_COLLECT_ADV] = t1
					a0 = ADVF_FMT
					t1 = mem64[t0 + cli.CFG_FLAGS]
					a1 = t1
					a1 &= cli.CFGF_WRITE
					if a1 ~= 0 then
						a0 |= ADVF_FIX
					end
					a1 = t1
					a1 &= cli.CFGF_JSON
					if a1 ~= 0 then
						movi @a2, ADVF_JSON
						a0 |= a2
					end
					a1 = mem64[state + ST_ADV_FLAGS]
					a1 &= ADVF_DIFF
					a0 |= a1
					mem64[state + ST_ADV_FLAGS] = a0
					in_path = mem64[t0 + cli.CFG_IN]
					out_path = mem64[t0 + cli.CFG_OUT]
					goto .do_asm_single
				end
				a0 = t0
				invoke fix.run_fix_cmd
				a0 := r0
				invoke sys.exit
			end
			t1 = cli.VERB_SERVE >> 16
			t1 <<= 16
			if verb == t1 then
				a0 = t0
				invoke serve.run_serve_cmd
				a0 := r0
				invoke sys.exit
			end
			t1 = cli.VERB_PROVE >> 16
			t1 <<= 16
			if verb == t1 then
				invoke toml.discover_and_load
				if r0 == 0 then
					goto .exit_err
				end
				invoke toml.discover_std
				a0 = verb
				a1 = mem64[stack + frame.cfg]
				invoke cli.apply_toml_defaults
				if r0 ~= 0 then
					goto .exit_err
				end
				a0 = mem64[stack + frame.cfg]
				invoke verify.run_prove_cmd
				a0 := r0
				invoke sys.exit
			end
			t1 = cli.VERB_PROJECT >> 16
			t1 <<= 16
			if verb == t1 then
				a0 = t0
				invoke serve.run_project_cmd
				a0 := r0
				invoke sys.exit
			end
			t1 = cli.VERB_EXPORT >> 16
			t1 <<= 16
			if verb == t1 then
				a0 = t0
				a1 = 0
				invoke export_lib.run_export_cmd
				a0 := r0
				invoke sys.exit
			end
			if verb == cli.VERB_DISASM then
				goto .do_disasm
			end

			// Common assembly pipeline for build, check, advise, expand
			invoke toml.discover_and_load
			if r0 == 0 then
				goto .exit_err
			end
			invoke toml.discover_std
			a0 = verb
			a1 = mem64[stack + frame.cfg]
			invoke cli.apply_toml_defaults
			if r0 == 2 then
				goto .exit_usage
			end
			if r0 ~= 0 then
				goto .exit_err
			end
			t0 = mem64[stack + frame.cfg]
			in_path = mem64[t0 + cli.CFG_IN]
			out_path = mem64[t0 + cli.CFG_OUT]

			// Route `sapphire check --prove` directly to verify.run_prove_cmd
			if verb == cli.VERB_CHECK then
				t1 = mem64[t0 + cli.CFG_FLAGS]
				movi @a0, cli.CFGF_PROVE
				t1 &= a0
				if t1 ~= 0 then
					t1 = mem64[state + ST_ADV_FLAGS]
					movi @a0, ADVF_STRICT | ADVF_CONTRACTS
					t1 |= a0
					mem64[state + ST_ADV_FLAGS] = t1
					a0 = t0
					invoke verify.run_prove_cmd
					a0 := r0
					invoke sys.exit
				end
			end

			// Multi-target matrix verification for `sapphire check --target t1,t2,...`
			if verb == cli.VERB_CHECK then
				t0 = mem64[stack + frame.cfg]
				t1 = mem64[t0 + cli.CFG_NTARGETS]
				if t1 >s 1 then
					mem64[stack + frame.ntgts] = t1
					// Warm CWD cache in base slab before snapshotting
					invoke sys.getcwd
					a0 = ST_SIZE
					invoke sys.alloc
					mem64[stack + frame.snap] = r0
					// Snapshot State AFTER snap allocation (preserves CLI/TOML/cfg/CWD in base slab)
					t0 = 0
					while t0 <u ST_SIZE do
						t1 = mem64[state + t0]
						mem64[r0 + t0] = t1
						t0 += 8
					end
					t0 = 0
					mem64[stack + frame.ti] = t0
					mem64[stack + frame.overall_rc] = t0
					t0 = mem64[state + ST_ADV_FLAGS]
					movi @t1, ADVF_JSON
					t0 &= t1
					if t0 ~= 0 then
						a0 = 1
						addr.near @a1, msg_mat_json_open
						invoke sys.write_cstr
					end
					.chk_mat_lp:
					t0 = mem64[stack + frame.ti]
					t1 = mem64[stack + frame.ntgts]
					if t0 >=s t1 then
						t0 = mem64[state + ST_ADV_FLAGS]
						movi @t1, ADVF_JSON
						t0 &= t1
						if t0 ~= 0 then
							a0 = 1
							t1 = mem64[stack + frame.overall_rc]
							if t1 == 0 then
								addr.near @a1, msg_mat_json_ok
							else
								addr.near @a1, msg_mat_json_fail
							end
							invoke sys.write_cstr
						end
						a0 = mem64[stack + frame.overall_rc]
						invoke sys.exit
					end
					// Preserve live growable OUT_BUF across State snapshot restore.
					// If --emit exe replaced ST_OUT_BUF with a per-target arena buffer (now unmapped),
					// reset ST_OUT_BUF back to the still-valid ST_OUT_MMAP mapping.
					t0 = mem64[state + ST_OUT_BUF]
					t1 = mem64[state + ST_OUT_MMAP]
					if t0 == t1 then
						mem64[stack + frame.sv_obuf] = t0
						t0 = mem64[state + ST_OUT_CAP]
						mem64[stack + frame.sv_ocap] = t0
					else
						mem64[stack + frame.sv_obuf] = t1
						t0 = 0
						mem64[stack + frame.sv_ocap] = t0
					end
					mem64[stack + frame.sv_ommap] = t1
					a1 = mem64[stack + frame.snap]
					t0 = 0
					while t0 <u ST_SIZE do
						t1 = mem64[a1 + t0]
						mem64[state + t0] = t1
						t0 += 8
					end
					t0 = mem64[stack + frame.sv_obuf]
					mem64[state + ST_OUT_BUF] = t0
					t0 = mem64[stack + frame.sv_ocap]
					if t0 ~= 0 then
						mem64[state + ST_OUT_CAP] = t0
					end
					t0 = mem64[stack + frame.sv_ommap]
					mem64[state + ST_OUT_MMAP] = t0
					// Start a fresh per-target slab chain & reset output length
					t0 = 0
					mem64[state + ST_OUT_LEN] = t0
					mem64[state + ST_SLAB_HEAD] = t0
					mem64[state + ST_ARENA_CUR] = t0
					mem64[state + ST_ARENA_END] = t0
					// Select target[ti] and print `# target: <canonical>\n`
					t0 = mem64[stack + frame.ti]
					t0 <<= 3
					t0 += cli.CFG_TARGETS
					t1 = mem64[stack + frame.cfg]
					a0 = mem64[t1 + t0]
					invoke cli.parse_target
					t0 = mem64[state + ST_ADV_FLAGS]
					movi @t1, ADVF_JSON
					t0 &= t1
					if t0 == 0 then
						a0 = 1
						addr.near @a1, msg_mat_hdr
						invoke sys.write_cstr
						t0 = mem64[stack + frame.ti]
						t0 <<= 3
						t0 += cli.CFG_TARGETS
						t1 = mem64[stack + frame.cfg]
						a1 = mem64[t1 + t0]
						a0 = 1
						invoke sys.write_cstr
						a0 = 1
						addr.near @a1, msg_mat_nl
						invoke sys.write_cstr
					else
						t0 = mem64[stack + frame.ti]
						if t0 ~= 0 then
							a0 = 1
							addr.near @a1, msg_mat_comma
							invoke sys.write_cstr
						end
					end

					a0 = in_path
					invoke core_emit.assemble_file
					if r0 == 0 then
						t0 = 1
						mem64[stack + frame.overall_rc] = t0
						t0 = mem64[state + ST_ADV_FLAGS]
						movi @t1, ADVF_JSON
						t0 &= t1
						if t0 ~= 0 then
							t0 = mem64[stack + frame.ti]
							t0 <<= 3
							t0 += cli.CFG_TARGETS
							t1 = mem64[stack + frame.cfg]
							a0 = mem64[t1 + t0]
							invoke emit_json_asm_err
						end
					else
						invoke advise.run_advise
						t0 = mem64[stack + frame.overall_rc]
						t0 |= r0
						mem64[stack + frame.overall_rc] = t0
						a2 = mem64[state + ST_OUT_LEN]
						if a2 ~= 0 then
							a0 = 1
							a1 = mem64[state + ST_OUT_BUF]
							invoke sys.write_fd
						end
					end
					// Reclaim pooled lexer scratch buffers, do scratch buffer, & every slab allocated for this target
					a2 = 0
					while a2 <u 64 do
						movi @t0, ST_LEX_SCRATCH
						t0 += state
						a0 = mem64[t0 + a2]
						if a0 ~= 0 then
							t1 = a2
							t1 += 8
							a1 = mem64[t0 + t1]
							t1 = 0
							mem64[t0 + a2] = t1
							t1 = a2
							t1 += 8
							t0 += t1
							t1 = 0
							mem64[t0] = t1
							mem64[stack + frame.slab_next] = a2
							invoke sys.munmap_anon
							a2 = mem64[stack + frame.slab_next]
						end
						a2 += 16
					end
					a0 = mem64[state + ST_DO_SCRATCH]
					if a0 ~= 0 then
						a1 = mem64[state + ST_DO_SCRATCH_CAP]
						invoke sys.munmap_anon
						t0 = 0
						mem64[state + ST_DO_SCRATCH] = t0
						mem64[state + ST_DO_SCRATCH_CAP] = t0
					end
					t0 = mem64[state + ST_SLAB_HEAD]
					while t0 ~= 0 do
						t1 = mem64[t0]
						mem64[stack + frame.slab_next] = t1
						a0 = t0
						a1 = mem64[t0 + 8]
						invoke sys.munmap_anon
						t0 = mem64[stack + frame.slab_next]
					end
					t0 = mem64[stack + frame.ti]
					t0 += 1
					mem64[stack + frame.ti] = t0
					goto .chk_mat_lp
				end
			end

			.do_asm_single:
			a0 = in_path
			invoke core_emit.assemble_file
			if r0 == 0 then
				goto .exit_err
			end

			if verb == cli.VERB_BUILD then
				goto .do_build_out
			end
			if verb == cli.VERB_EXPAND then
				goto .do_expand_out
			end

			// check or advise
			invoke advise.run_advise
			s_argc = r0
			a2 = mem64[state + ST_OUT_LEN]
			if a2 ~= 0 then
				a0 = 1
				a1 = mem64[state + ST_OUT_BUF]
				invoke sys.write_fd
			end
			t0 = mem64[state + ST_ADV_FLAGS]
			movi @t1, ADVF_JSON
			t0 &= t1
			if t0 ~= 0 then
				a0 = 1
				addr.near @a1, msg_mat_nl
				invoke sys.write_cstr
			end
			a0 = s_argc
			invoke sys.exit

			.do_build_out:
			if out_path == 0 then
				t0 = mem64[state + ST_OUT_FMT]
				if t0 == FMT_ELF64_OBJ then
					addr.near @out_path, str_default_obj
				elseif t0 == FMT_EXE then
					addr.near @out_path, str_default_exe
				else
					addr.near @out_path, str_default_out
				end
			end

			t0 = mem64[stack + frame.cfg]
			t0 = mem64[t0 + cli.CFG_FLAGS]
			t0 &= cli.CFGF_SIGN_MACHO
			if t0 ~= 0 then
				a0 = out_path
				invoke macho_sign.sign_out_buf
				if r0 == 0 then
					a0 = 2
					addr.near @a1, msg_macho_sign_err
					invoke sys.write_cstr
					goto .exit_err
				end
			end

			a0 = out_path
			a1 = mem64[state + ST_OUT_BUF]
			a2 = mem64[state + ST_OUT_LEN]
			invoke sys.write_file
			if r0 ~= 0 then
				goto .write_err
			end

			a0 = mem64[state + ST_DEFOGGER_PATH]
			if a0 ~= 0 then
				invoke debug_info.write_defogger_file
				if r0 ~= 0 then
					goto .write_err
				end
			end

			a0 = mem64[state + ST_LIST_PATH]
			if a0 ~= 0 then
				invoke core_emit.write_list_file
				if r0 ~= 0 then
					goto .write_err
				end
			end

			a0 = mem64[state + ST_MAP_PATH]
			if a0 ~= 0 then
				invoke core_emit.write_map_file
				if r0 ~= 0 then
					goto .write_err
				end
			end

			a0 = mem64[state + ST_DEP_PATH]
			if a0 ~= 0 then
				a1 = out_path
				invoke core_emit.write_depfile
				if r0 ~= 0 then
					goto .write_err
				end
			end

			a0 = 0
			invoke sys.exit

			.do_expand_out:
			a0 = mem64[state + ST_EXPAND_OUT]
			t1 = mem64[state + ST_EXPAND_NOTE_LEN]
			if t1 ~= 0 then
				invoke ext.write_expand_with_notes_to
			else
				invoke core_emit.write_expand_to
			end
			if r0 ~= 0 then
				goto .write_err
			end
			a0 = 0
			invoke sys.exit

			.do_disasm:
			a0 = in_path
			invoke sys.read_file
			if r0 == 0 then
				goto .read_err
			end
			mem64[stack + frame.dis_buf] = r0
			mem64[stack + frame.dis_len] = r1

			t0 = 0
			mem64[state + ST_OUT_LEN] = t0
			a0 = mem64[stack + frame.dis_buf]
			a1 = mem64[stack + frame.dis_len]
			// Auto-detect EXE1 magic (0x31455845 = "EXE1")
			if a1 >=u 4 then
				t0:32 = mem32[a0]
				movi @t1:32, 0x31455845
				if t0:32 == t1:32 then
					invoke exe_emit.disassemble
					if r0 == 0 then
						a0 = 2
						addr.near @a1, msg_bad_exe
						invoke sys.write_cstr
						a0 = 1
						invoke sys.exit
					end
					goto .dis_write
				end
			end
			t0 = mem64[state + ST_ARCH]
			if t0 == ARCH_AARCH64 then
				invoke a64_dis.disasm_buffer
			else
				invoke x86_dis.disasm_buffer
			end
			.dis_write:

			t1 = 0
			if out_path ~= 0 then
				t0:32 = mem8[out_path]
				if t0:32 == '-' then
					t0:32 = mem8[out_path + 1]
					if t0:32 == 0 then
						t1 = 1
					end
				end
			else
				t1 = 1
			end
			if t1 == 0 then
				a0 = out_path
				a1 = mem64[state + ST_OUT_BUF]
				a2 = mem64[state + ST_OUT_LEN]
				invoke sys.write_file
				if r0 ~= 0 then
					goto .write_err
				end
			else
				a2 = mem64[state + ST_OUT_LEN]
				if a2 ~= 0 then
					a0 = 1
					a1 = mem64[state + ST_OUT_BUF]
					invoke sys.write_fd
				end
			end
			a0 = 0
			invoke sys.exit

			.read_err:
			a0 = 2
			addr.near @a1, msg_read_err
			invoke sys.write_cstr
			goto .exit_err
			.write_err:
			a0 = 2
			addr.near @a1, msg_write_err
			invoke sys.write_cstr
			.exit_err:
			a0 = 1
			invoke sys.exit
			.exit_usage:
			a0 = 2
			invoke sys.exit
		end
		ret
	end

contract parse_arch_arg
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 48
	stack_net 0
end

// parse_arch_arg(arg0=str) -> ret0 = ARCH_X86 / ARCH_AARCH64 / -1
parse_arch_arg:
	do
		let s_in @ abi.arg0, a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0
		let saved_s @ abi.s0
		frame save abi.lr, abi.s0, align 16
			saved_s = s_in
			addr.near @a1, str_x86
			invoke sys.strcaseeq
			if res ~= 0 then
				res = ARCH_X86
				goto .pa_done
			end
			a0 = saved_s
			addr.near @a1, str_x86_64
			invoke sys.strcaseeq
			if res ~= 0 then
				res = ARCH_X86
				goto .pa_done
			end
			a0 = saved_s
			addr.near @a1, str_x86d64
			invoke sys.strcaseeq
			if res ~= 0 then
				res = ARCH_X86
				goto .pa_done
			end
			a0 = saved_s
			addr.near @a1, str_amd64
			invoke sys.strcaseeq
			if res ~= 0 then
				res = ARCH_X86
				goto .pa_done
			end
			a0 = saved_s
			addr.near @a1, str_aarch64
			invoke sys.strcaseeq
			if res ~= 0 then
				res = ARCH_AARCH64
				goto .pa_done
			end
			a0 = saved_s
			addr.near @a1, str_arm64
			invoke sys.strcaseeq
			if res ~= 0 then
				res = ARCH_AARCH64
				goto .pa_done
			end
			res = -1
			.pa_done:
		end
		ret
	end

contract lookup_abi_tag
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 48
	stack_net 0
end

// lookup_abi_tag(arg0=str) -> ret0=tag (0=none, 1..6=exact ABI, 10=sysv/linux, 11=win64/windows, 12=darwin/macos, 13=lp64, 14=llp64, -1=unknown)
lookup_abi_tag:
	do
		let s_in @ abi.arg0, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0
		let saved_s @ abi.s0, tbl @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			saved_s = s_in
			addr.near @tbl, abi_name_tbl
			repeat
				a1 = mem64[tbl]
				if a1 == 0 then
					res = -1
					break
				end
				addr.near @a2, abi_name_tbl
				a1 += a2
				a0 = saved_s
				invoke sys.strcaseeq
				if res ~= 0 then
					res = mem64[tbl + 8]
					break
				end
				tbl += 16
			until tbl == 0
		end
		ret
	end

contract finalize_abi_opt
	inputs    state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, flags
	stack_max 80
	stack_net 0
end

// finalize_abi_opt() -> ret0=1 (ok) / 0 (invalid or incompatible with --arch)
finalize_abi_opt:
	do
		let a0 @ abi.arg0, res @ abi.ret0
		let tbl @ abi.arg1, idx @ abi.arg2, cname @ abi.arg3, req_arch @ abi.arg4
		let t0 @ abi.t0
		let cur_arch @ abi.s0, arch_exp @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			a0 = mem64[state + ST_ABI_NAME]
			if a0 == 0 then
				res = 1
				goto .fao_done
			end
			cur_arch = mem64[state + ST_ARCH]
			arch_exp = mem64[state + ST_ARCH_EXPLICIT]
			invoke lookup_abi_tag
			if res <s 0 then
				res = 0
				goto .fao_done
			end
			if res == 0 then
				t0 = 0
				mem64[state + ST_ABI] = t0
				mem64[state + ST_ABI_NAME] = t0
				res = 1
				goto .fao_done
			end
			if res >s 6 then
				// Arch-relative shorthands: 10=sysv/linux, 11=win64/windows, 12=darwin/macos
				if res == 10 then
					if cur_arch == ARCH_AARCH64 then
						res = ABI_AAPCS64
					else
						res = ABI_SYSV_X64
					end
				elseif res == 11 then
					if cur_arch == ARCH_AARCH64 then
						res = ABI_WIN64_A64
					else
						res = ABI_WIN64_X64
					end
				elseif res == 12 then
					if cur_arch == ARCH_AARCH64 then
						res = ABI_DARWIN_A64
					else
						res = ABI_DARWIN_X64
					end
				else
					res = 0
					goto .fao_done
				end
			end
			// Map ABI ID (1..6) -> canonical name ptr (cname) & required arch (req_arch)
			addr.near @tbl, abi_canon_tbl
			idx = res
			idx -= 1
			idx <<= 4
			cname = mem64[tbl + idx]
			cname += tbl
			tbl += idx
			req_arch = mem64[tbl + 8]
			if arch_exp ~= 0 then
				if cur_arch ~= req_arch then
					res = 0
					goto .fao_done
				end
			end
			mem64[state + ST_ARCH] = req_arch
			mem64[state + ST_ABI] = res
			mem64[state + ST_ABI_NAME] = cname
			res = 1
			.fao_done:
		end
		ret
	end

contract lookup_gpu_tag
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 48
	stack_net 0
end

// lookup_gpu_tag(arg0=str) -> ret0=tag (0=none, 1..5=exact GPU, 10=amd/rdna, -1=unknown)
lookup_gpu_tag:
	do
		let s_in @ abi.arg0, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0
		let saved_s @ abi.s0, tbl @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			saved_s = s_in
			addr.near @tbl, gpu_name_tbl
			repeat
				a1 = mem64[tbl]
				if a1 == 0 then
					res = -1
					break
				end
				addr.near @a2, gpu_name_tbl
				a1 += a2
				a0 = saved_s
				invoke sys.strcaseeq
				if res ~= 0 then
					res = mem64[tbl + 8]
					break
				end
				tbl += 16
			until tbl == 0
		end
		ret
	end

contract finalize_gpu_opt
	inputs    state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, flags
	stack_max 80
	stack_net 0
end

// finalize_gpu_opt() -> ret0=1 (ok) / 0 (invalid)
finalize_gpu_opt:
	do
		let a0 @ abi.arg0, res @ abi.ret0
		let tbl @ abi.arg1, idx @ abi.arg2, cname @ abi.arg3, t0 @ abi.t0
		frame save abi.lr, align 16
			a0 = mem64[state + ST_GPU_NAME]
			if a0 == 0 then
				res = 1
				goto .fgo_done
			end
			invoke lookup_gpu_tag
			if res <s 0 then
				res = 0
				goto .fgo_done
			end
			if res == 0 then
				t0 = 0
				mem64[state + ST_GPU] = t0
				mem64[state + ST_GPU_NAME] = t0
				res = 1
				goto .fgo_done
			end
			if res >s 18 then
				res = 0
				goto .fgo_done
			end
			addr.near @tbl, gpu_canon_tbl
			idx = res
			idx -= 1
			cname = mem64[tbl + idx * 8]
			cname += tbl
			mem64[state + ST_GPU] = res
			mem64[state + ST_GPU_NAME] = cname
			res = 1
			.fgo_done:
		end
		ret
	end

// ---- Language Tag Tables & Host Messages ----
str_gpu_a7xx:    byte "adreno_a7xx", 0
str_gpu_adreno:  byte "adreno", 0
str_gpu_a7:      byte "a7xx", 0
str_gpu_rdna2:   byte "amd_rdna2", 0
str_gpu_r2:      byte "rdna2", 0
str_gpu_g1030:   byte "gfx1030", 0
str_gpu_rdna3:   byte "amd_rdna3", 0
str_gpu_r3:      byte "rdna3", 0
str_gpu_g1100:   byte "gfx1100", 0
str_gpu_spv:     byte "spirv10", 0
str_gpu_spirv:   byte "spirv", 0
str_gpu_vk:      byte "vulkan", 0
str_gpu_ir:      byte "shader_ir", 0
str_gpu_msl:     byte "apple_msl", 0
str_gpu_dxil:    byte "dxil", 0
str_gpu_csse2:   byte "cpu_x64_sse2", 0
str_gpu_cavx2:   byte "cpu_x64_avx2", 0
str_gpu_cneon:   byte "cpu_a64_neon", 0
str_gpu_cpu:     byte "cpu", 0
str_gpu_xe:      byte "intel_xe", 0
str_gpu_gen9:    byte "intel_gen9", 0
str_gpu_gen12:   byte "intel_gen12", 0
str_gpu_xe2:     byte "intel_xe2", 0
str_gpu_intel:   byte "intel", 0
str_gpu_nv80:    byte "nvidia_sm80", 0
str_gpu_nv30:    byte "nvidia_sm30", 0
str_gpu_nv35:    byte "nvidia_sm35", 0
str_gpu_nv50:    byte "nvidia_sm50", 0
str_gpu_nv:      byte "nvidia", 0
str_gpu_amp:     byte "ampere", 0
str_gpu_ada:     byte "ada", 0
str_gpu_volta:   byte "volta", 0
str_gpu_turing:  byte "turing", 0
str_gpu_maxwell: byte "maxwell", 0
str_gpu_pascal:  byte "pascal", 0
str_gpu_kepler:  byte "kepler", 0
str_gpu_keplera: byte "kepler_a", 0
str_gpu_keplerb: byte "kepler_b", 0
str_gpu_metal:   byte "metal", 0
str_gpu_apple:   byte "apple", 0
str_gpu_amd:     byte "amd", 0
str_gpu_rdna:    byte "rdna", 0
str_abi_none:          byte "none", 0
str_abi_sysv:          byte "sysv", 0
str_abi_linux:         byte "linux", 0
str_abi_win64:         byte "win64", 0
str_abi_windows:       byte "windows", 0
str_abi_darwin:        byte "darwin", 0
str_abi_macos:         byte "macos", 0
str_abi_sysv_x64:      byte "sysv_x64", 0
str_abi_linux_x86_64:  byte "linux_x86_64", 0
str_abi_sysv_amd64:    byte "sysv_amd64", 0
str_abi_win64_x64:     byte "win64_x64", 0
str_abi_windows_x86_64: byte "windows_x86_64", 0
str_abi_darwin_x64:    byte "darwin_x64", 0
str_abi_macos_x86_64:  byte "macos_x86_64", 0
str_abi_aapcs64:       byte "aapcs64", 0
str_abi_linux_a64:     byte "linux_aarch64", 0
str_abi_sysv_a64:      byte "sysv_aarch64", 0
str_abi_win64_a64:     byte "win64_a64", 0
str_abi_windows_a64:   byte "windows_aarch64", 0
str_abi_win_arm64:     byte "win_arm64", 0
str_abi_darwin_a64:    byte "darwin_a64", 0
str_abi_macos_a64:     byte "macos_aarch64", 0
str_abi_lp64:          byte "lp64", 0
str_abi_llp64:         byte "llp64", 0
align 8
abi_name_tbl:
	qword str_abi_none - abi_name_tbl, 0
	qword str_abi_sysv_x64 - abi_name_tbl, ABI_SYSV_X64
	qword str_abi_linux_x86_64 - abi_name_tbl, ABI_SYSV_X64
	qword str_abi_sysv_amd64 - abi_name_tbl, ABI_SYSV_X64
	qword str_abi_win64_x64 - abi_name_tbl, ABI_WIN64_X64
	qword str_abi_windows_x86_64 - abi_name_tbl, ABI_WIN64_X64
	qword str_abi_aapcs64 - abi_name_tbl, ABI_AAPCS64
	qword str_abi_linux_a64 - abi_name_tbl, ABI_AAPCS64
	qword str_abi_sysv_a64 - abi_name_tbl, ABI_AAPCS64
	qword str_abi_win64_a64 - abi_name_tbl, ABI_WIN64_A64
	qword str_abi_windows_a64 - abi_name_tbl, ABI_WIN64_A64
	qword str_abi_win_arm64 - abi_name_tbl, ABI_WIN64_A64
	qword str_abi_darwin_a64 - abi_name_tbl, ABI_DARWIN_A64
	qword str_abi_macos_a64 - abi_name_tbl, ABI_DARWIN_A64
	qword str_abi_darwin_x64 - abi_name_tbl, ABI_DARWIN_X64
	qword str_abi_macos_x86_64 - abi_name_tbl, ABI_DARWIN_X64
	qword str_abi_sysv - abi_name_tbl, 10
	qword str_abi_linux - abi_name_tbl, 10
	qword str_abi_win64 - abi_name_tbl, 11
	qword str_abi_windows - abi_name_tbl, 11
	qword str_abi_darwin - abi_name_tbl, 12
	qword str_abi_macos - abi_name_tbl, 12
	qword str_abi_lp64 - abi_name_tbl, 13
	qword str_abi_llp64 - abi_name_tbl, 14
	qword 0, 0
abi_canon_tbl:
	qword str_abi_sysv_x64 - abi_canon_tbl, ARCH_X86
	qword str_abi_win64_x64 - abi_canon_tbl, ARCH_X86
	qword str_abi_aapcs64 - abi_canon_tbl, ARCH_AARCH64
	qword str_abi_win64_a64 - abi_canon_tbl, ARCH_AARCH64
	qword str_abi_darwin_a64 - abi_canon_tbl, ARCH_AARCH64
	qword str_abi_darwin_x64 - abi_canon_tbl, ARCH_X86
gpu_name_tbl:
	qword str_abi_none - gpu_name_tbl, 0
	qword str_gpu_a7xx - gpu_name_tbl, GPU_ADRENO_A7XX
	qword str_gpu_adreno - gpu_name_tbl, GPU_ADRENO_A7XX
	qword str_gpu_a7 - gpu_name_tbl, GPU_ADRENO_A7XX
	qword str_gpu_rdna2 - gpu_name_tbl, GPU_AMD_RDNA2
	qword str_gpu_r2 - gpu_name_tbl, GPU_AMD_RDNA2
	qword str_gpu_g1030 - gpu_name_tbl, GPU_AMD_RDNA2
	qword str_gpu_rdna3 - gpu_name_tbl, GPU_AMD_RDNA3
	qword str_gpu_r3 - gpu_name_tbl, GPU_AMD_RDNA3
	qword str_gpu_g1100 - gpu_name_tbl, GPU_AMD_RDNA3
	qword str_gpu_spv - gpu_name_tbl, GPU_SPIRV10
	qword str_gpu_spirv - gpu_name_tbl, GPU_SPIRV10
	qword str_gpu_vk - gpu_name_tbl, GPU_SPIRV10
	qword str_gpu_ir - gpu_name_tbl, GPU_SHADER_IR
	qword str_gpu_msl - gpu_name_tbl, GPU_APPLE_MSL
	qword str_gpu_metal - gpu_name_tbl, GPU_APPLE_MSL
	qword str_gpu_apple - gpu_name_tbl, GPU_APPLE_MSL
	qword str_gpu_xe - gpu_name_tbl, GPU_INTEL_XE
	qword str_gpu_gen9 - gpu_name_tbl, GPU_INTEL_GEN9
	qword str_gpu_gen12 - gpu_name_tbl, GPU_INTEL_GEN12
	qword str_gpu_xe2 - gpu_name_tbl, GPU_INTEL_XE2
	qword str_gpu_dxil - gpu_name_tbl, GPU_DXIL
	qword str_gpu_csse2 - gpu_name_tbl, GPU_CPU_SSE2
	qword str_gpu_cavx2 - gpu_name_tbl, GPU_CPU_AVX2
	qword str_gpu_cneon - gpu_name_tbl, GPU_CPU_NEON
	qword str_gpu_nv80 - gpu_name_tbl, GPU_NVIDIA_SM80
	qword str_gpu_nv30 - gpu_name_tbl, GPU_NVIDIA_SM30
	qword str_gpu_nv35 - gpu_name_tbl, GPU_NVIDIA_SM35
	qword str_gpu_nv50 - gpu_name_tbl, GPU_NVIDIA_SM50
	qword str_gpu_amp - gpu_name_tbl, GPU_NVIDIA_SM80
	qword str_gpu_ada - gpu_name_tbl, GPU_NVIDIA_SM80
	qword str_gpu_volta - gpu_name_tbl, GPU_NVIDIA_SM80
	qword str_gpu_turing - gpu_name_tbl, GPU_NVIDIA_SM80
	qword str_gpu_maxwell - gpu_name_tbl, GPU_NVIDIA_SM50
	qword str_gpu_pascal - gpu_name_tbl, GPU_NVIDIA_SM50
	qword str_gpu_keplera - gpu_name_tbl, GPU_NVIDIA_SM30
	qword str_gpu_keplerb - gpu_name_tbl, GPU_NVIDIA_SM35
	qword str_gpu_amd - gpu_name_tbl, 64
	qword str_gpu_rdna - gpu_name_tbl, 64
	qword str_gpu_nv - gpu_name_tbl, 65
	qword str_gpu_kepler - gpu_name_tbl, 66
	qword str_gpu_intel - gpu_name_tbl, 67
	qword str_gpu_cpu - gpu_name_tbl, 68
	qword 0, 0
gpu_canon_tbl:
	qword str_gpu_a7xx - gpu_canon_tbl, str_gpu_rdna2 - gpu_canon_tbl, str_gpu_rdna3 - gpu_canon_tbl, str_gpu_spv - gpu_canon_tbl, str_gpu_ir - gpu_canon_tbl, str_gpu_msl - gpu_canon_tbl, str_gpu_xe - gpu_canon_tbl, str_gpu_nv80 - gpu_canon_tbl, str_gpu_nv30 - gpu_canon_tbl, str_gpu_nv35 - gpu_canon_tbl, str_gpu_nv50 - gpu_canon_tbl, str_gpu_gen9 - gpu_canon_tbl, str_gpu_gen12 - gpu_canon_tbl, str_gpu_xe2 - gpu_canon_tbl, str_gpu_dxil - gpu_canon_tbl, str_gpu_csse2 - gpu_canon_tbl, str_gpu_cavx2 - gpu_canon_tbl, str_gpu_cneon - gpu_canon_tbl
str_default_out: byte "a.bin", 0
str_default_obj: byte "a.o", 0
str_default_exe: byte "a.exe", 0
msg_bad_exe:     byte "error: malformed EXE1 executable image\n", 0
str_x86:         byte "x86", 0
str_x86_64:      byte "x86_64", 0
str_x86d64:      byte "x86-64", 0
str_amd64:       byte "amd64", 0
str_aarch64:     byte "aarch64", 0
str_arm64:       byte "arm64", 0

msg_oom:          byte "fatal: mmap failed\n", 0
msg_missing_verb: byte "error: missing command\n", 0
msg_mat_hdr:      byte "# target: ", 0
msg_mat_nl:       byte "\n", 0
msg_mat_comma:    byte ",", 0
msg_mat_json_open: byte "{\"results\":[", 0
msg_mat_json_ok:   byte "],\"ok\":true}\n", 0
msg_mat_json_fail: byte "],\"ok\":false}\n", 0
contract emit_json_asm_err
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_net 0
end

align 4
emit_json_asm_err:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0
		let tgt @ abi.s0, msg @ abi.s1, file @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			tgt = a0
			t0 = 0
			mem64[state + ST_OUT_LEN] = t0
			addr.near @a0, msg_json_asmerr_1
			invoke sys.out_cstr
			a0 = tgt
			invoke sys.out_json_cstr
			addr.near @a0, msg_json_asmerr_2
			invoke sys.out_cstr
			msg = mem64[state + ST_LAST_ERR_MSG]
			if msg ~= 0 then
				file = mem64[state + ST_LAST_ERR_FILE]
				if file ~= 0 then
					addr.near @a0, msg_json_err_file
					invoke sys.out_cstr
					a0 = file
					invoke sys.out_json_cstr
					addr.near @a0, msg_json_err_line
					invoke sys.out_cstr
					a0 = mem64[state + ST_LAST_ERR_LINE]
					invoke sys.out_dec
				end
				addr.near @a0, msg_json_err_msg
				invoke sys.out_cstr
				a0 = msg
				invoke sys.out_json_cstr
			end
			a0 = '}'
			invoke sys.out_push_byte
			a0 = 1
			a1 = mem64[state + ST_OUT_BUF]
			a2 = mem64[state + ST_OUT_LEN]
			invoke sys.write_fd
		end
		ret
	end

msg_json_asmerr_1: byte "{\"target\":", 0
msg_json_asmerr_2: byte ",\"ok\":false,\"error\":\"assembly failed\"", 0
msg_json_err_file: byte ",\"error_file\":", 0
msg_json_err_line: byte ",\"error_line\":", 0
msg_json_err_msg:  byte ",\"error_message\":", 0
msg_bad_verb:     byte "error: unknown command (expected 'build', 'check', 'advise', 'disassemble'/'disasm', or 'expand')\n", 0
msg_read_err:     byte "error: cannot read input file\n", 0
msg_write_err:      byte "error: cannot write output file\n", 0
msg_macho_sign_err: byte "error: --sign-macho requires an unsigned 64-bit Mach-O executable with __LINKEDIT and headerpad\n", 0


// ---- Ruby OS Seam Contracts ----

contract _resolve_cap_path
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
contract spawn_pipe
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract find_solver
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract solver_proc_init
	inputs    abi.arg0
	outputs   none
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end
contract solver_proc_close
	inputs    abi.arg0, abi.arg1, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract solver_proc_query
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

struct SolverProc
	pid:     i64
	in_wr:   i64
	out_rd:  i64
	exe:     u64
	out_buf: u64
	out_cap: u64
end
assert SolverProc.SIZE == 48
SP_PID    = SolverProc.pid
SP_IN_WR  = SolverProc.in_wr
SP_OUT_RD = SolverProc.out_rd
SP_EXE    = SolverProc.exe
SP_OBUF   = SolverProc.out_buf
SP_OCAP   = SolverProc.out_cap
SP_SIZE   = SolverProc.SIZE

struct SpawnPipeArgs
	exe_path:    u64
	argv_ptr:    u64
	in_buf:      u64
	in_len:      u64
	out_buf_ptr: u64
	out_len_ptr: u64
	timeout_ms:  u64
end
assert SpawnPipeArgs.SIZE == 56
SPA_EXE      = SpawnPipeArgs.exe_path
SPA_ARGV     = SpawnPipeArgs.argv_ptr
SPA_IN_BUF   = SpawnPipeArgs.in_buf
SPA_IN_LEN   = SpawnPipeArgs.in_len
SPA_OUT_BUF  = SpawnPipeArgs.out_buf_ptr
SPA_OUT_LEN  = SpawnPipeArgs.out_len_ptr
SPA_TIMEOUT  = SpawnPipeArgs.timeout_ms
SPA_SIZE     = SpawnPipeArgs.SIZE
contract exit
	inputs    abi.arg0
	clobbers  abi.ret0, abi.syscall_clobbers, flags
	noreturn
end
contract write_fd
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t1, abi.syscall_clobbers, flags
	stack_max 64
	stack_net 0
end
contract write_cstr
	inputs    abi.arg0, abi.arg1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t1, abi.syscall_clobbers, flags
	stack_max 96
	stack_net 0
end
contract write_dec
	inputs    abi.arg0, abi.arg1
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end
contract diag_err
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_max 176
	stack_net 0
end
contract read_file
	inputs    abi.arg0, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract read_stdin_chunk
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.t0, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end
contract read_file_ex
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract mmap_anon
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 160
	stack_net 0
end
contract munmap_anon
	inputs    abi.arg0, abi.arg1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
	stack_max 48
	stack_net 0
end
contract out_ensure
	inputs    abi.arg0, state
	clobbers  flags
	stack_net 0
end
contract write_file
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, abi.syscall_clobbers, flags
	stack_max 112
	stack_net 0
end
contract file_exists
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, abi.syscall_clobbers, flags
	stack_max 32
	stack_net 0
end
contract getcwd
	inputs    state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end
contract readlink_exe
	inputs    state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract canon_path
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 272
	stack_net 0
end
contract out_overflow_fatal
	inputs    state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t1, abi.syscall_clobbers, flags
	noreturn
end
contract alloc
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_net 0
end
contract strlen
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, flags
	stack_max 0
	stack_net 0
end
contract dep_record
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 272
	stack_net 0
end
contract out_push_byte
	inputs    abi.arg0, state
	clobbers  abi.arg1, abi.arg2, abi.arg3, flags
	stack_net 0
end
contract out_push_u16
	inputs    abi.arg0, state
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, flags
	stack_net 0
end
contract out_push_u32
	inputs    abi.arg0, state
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, flags
	stack_net 0
end
contract out_push_u64
	inputs    abi.arg0, state
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, flags
	stack_net 0
end
contract out_bytes
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, flags
	stack_net 0
end
contract out_fill
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, flags
	stack_net 0
end
contract out_cstr
	inputs    abi.arg0, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, flags
	stack_max 48
	stack_net 0
end
contract out_json_str
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract out_json_cstr
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract out_hex
	inputs    abi.arg0, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, flags
	stack_max 80
	stack_net 0
end
contract out_hex_raw
	inputs    abi.arg0, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, flags
	stack_max 64
	stack_net 0
end
contract out_hex_pad
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, flags
	stack_max 48
	stack_net 0
end
contract out_dec
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end
contract out_shex
	inputs    abi.arg0, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, flags
	stack_max 96
	stack_net 0
end
contract streq
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 0
	stack_net 0
end
contract strcmp
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 0
	stack_net 0
end
contract tolower_char
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, flags
	stack_max 0
	stack_net 0
end
contract strcaseeq
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 0
	stack_net 0
end
contract strndup
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 144
	stack_net 0
end
contract strdup_lower
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 144
	stack_net 0
end
contract is_ident_start
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end
contract is_ident_char
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end
contract is_valid_ident
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, flags
	stack_max 48
	stack_net 0
end
contract parse_u64
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, flags
	stack_max 0
	stack_net 0
end
contract path_dirname
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 176
	stack_net 0
end
contract path_join
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, flags
	stack_max 192
	stack_net 0
end
contract path_module_name
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 176
	stack_net 0
end
contract path_normalize
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, flags
	stack_max 224
	stack_net 0
end
contract i128_fits_signed
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg3, abi.arg4, abi.arg5, flags
	stack_max 0
	stack_net 0
end
contract i128_fits_unsigned
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg3, abi.arg4, flags
	stack_max 0
	stack_net 0
end
contract i128_fits_data_width
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg3, abi.arg4, abi.arg5, flags
	stack_max 0
	stack_net 0
end
contract str_join_dot
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 160
	stack_net 0
end
contract str_has_char
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg2, flags
	stack_max 0
	stack_net 0
end
contract i128_cmp
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end
contract parse_i64
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, flags
	stack_max 48
	stack_net 0
end
contract parse_u16_dec_slice
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
contract semver_caret_matches
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end
contract buf_append_cstr
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg3, abi.arg4, abi.t0, flags
	stack_max 0
	stack_net 0
end
contract buf_append_u64
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
contract format_semver_err
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

// ---- Capability-Scoped Path Resolver (Zero Ambient Traversal) ----

align 4
// _resolve_cap_path(arg0=path, arg1=is_write) -> ret0=dir_cap (0 on deny), ret1=rel_path
// Strips logical root '/', rejects any '..' path component, and routes `std/...` -> std_dir_cap,
// other reads -> src_dir_cap, and writes -> out_dir_cap.
_resolve_cap_path:
	do
		let path @ abi.arg0, is_write @ abi.arg1, cur @ abi.arg2, seg_start @ abi.arg3
		let caps @ abi.t0, cbyte @ abi.t1
		let res_cap @ abi.ret0, res_rel @ abi.ret1
		if path == 0 then
			res_cap = 0
			res_rel = 0
			ret
		end
		addr @caps, sapphire_exe.g_ruby_caps
		caps = mem64[caps]
		if caps == 0 then
			res_cap = 0
			res_rel = 0
			ret
		end
		cbyte = mem8[path]
		while cbyte:32 == '/' do
			path += 1
			cbyte = mem8[path]
		end
		if cbyte:32 == 0 then
			res_cap = 0
			res_rel = 0
			ret
		end
		cur = path
		seg_start = 1
		cbyte = mem8[cur]
		while cbyte:32 ~= 0 do
			if seg_start ~= 0 then
				if cbyte:32 == '.' then
					cbyte = mem8[cur + 1]
					if cbyte:32 == '.' then
						cbyte = mem8[cur + 2]
						if cbyte:32 == 0 then
							res_cap = 0
							res_rel = 0
							ret
						end
						if cbyte:32 == '/' then
							res_cap = 0
							res_rel = 0
							ret
						end
					end
				end
			end
			cbyte = mem8[cur]
			if cbyte:32 == '/' then
				seg_start = 1
			else
				seg_start = 0
			end
			cur += 1
			cbyte = mem8[cur]
		end
		if is_write ~= 0 then
			cbyte := path
			res_cap = mem64[caps + RubySandboxCaps.out_dir_cap]
			res_rel := cbyte
			ret
		end
		cbyte = mem8[path]
		if cbyte:32 == 's' then
			cbyte = mem8[path + 1]
			if cbyte:32 == 't' then
				cbyte = mem8[path + 2]
				if cbyte:32 == 'd' then
					cbyte = mem8[path + 3]
					if cbyte:32 == '/' then
						path += 4
						cbyte := path
						res_cap = mem64[caps + RubySandboxCaps.std_dir_cap]
						res_rel := cbyte
						ret
					end
				end
			end
		end
		cbyte := path
		res_cap = mem64[caps + RubySandboxCaps.src_dir_cap]
		res_rel := cbyte
		ret
	end

// ---- 9 Ruby Capability-Handle OS Primitives ----

align 4
// exit(arg0=code) [noreturn]
exit:
	do
		sys_trap RUBY_SYS_PROC_EXIT
	end

align 4
// mmap_anon(arg0=bytes) -> ret0=zeroed 16KiB-aligned anonymous RW mapping via vm_space cap
mmap_anon:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0
		let t0 @ abi.t0
		let s_sz @ abi.s0
		frame save abi.lr, abi.s0, locals(saved_sys: u64), align 16
			if_arch aarch64
				str x8, [sp, frame.saved_sys]
			elseif_arch x86
			end
			s_sz := a0
			if s_sz == 0 then
				movi @s_sz, 0x4000
			else
				movi @t0, 0x3fff
				t0 += s_sz
				if t0 <u s_sz then
					goto .oom
				end
				s_sz := t0
				movi @t0, ~0x3fff
				s_sz &= t0
			end
			addr @t0, sapphire_exe.g_ruby_caps
			t0 = mem64[t0]
			if t0 == 0 then
				goto .oom
			end
			a0 = mem64[t0 + RubySandboxCaps.vm_space]
			a1 := s_sz
			a2 = RUBY_VM_PROT_RW
			sys_trap RUBY_SYS_VM_MAP
			if res <s 0 then
				goto .oom
			end
			if res == 0 then
				goto .oom
			end
			if_arch aarch64
				ldr x8, [sp, frame.saved_sys]
			elseif_arch x86
			end
			goto .ret
		.oom:
			a0 = 2
			addr.near @a1, .s_mmap_oom
			invoke write_cstr
			a0 = 2
			invoke exit
		.ret:
		end
		ret
	end
.s_mmap_oom: byte "fatal: out of memory (ruby vm_map failed)\n", 0

align 4
// munmap_anon(arg0=ptr, arg1=bytes)
munmap_anon:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0
		let s_p @ abi.s0, s_sz @ abi.s1
		frame save abi.s0, abi.s1, locals(saved_sys: u64), align 16
			if_arch aarch64
				str x8, [sp, frame.saved_sys]
			elseif_arch x86
			end
			s_p := a0
			s_sz := a1
			if s_p ~= 0 then
				if s_sz ~= 0 then
					movi @t0, 0x3fff
					s_sz += t0
					movi @t0, ~0x3fff
					s_sz &= t0
					addr @t0, sapphire_exe.g_ruby_caps
					t0 = mem64[t0]
					if t0 ~= 0 then
						a0 = mem64[t0 + RubySandboxCaps.vm_space]
						a1 := s_p
						a2 := s_sz
						sys_trap RUBY_SYS_VM_UNMAP
					end
				end
			end
			if_arch aarch64
				ldr x8, [sp, frame.saved_sys]
			elseif_arch x86
			end
		end
		ret
	end

align 4
// write_fd(arg0=fd_or_cap, arg1=buf, arg2=len) -> ret0=0 on complete write, -1 on error
write_fd:
	do
		let cap @ abi.s0, buf @ abi.s1, rem @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t1 @ abi.t1, nw @ abi.ret0
		frame save abi.s0, abi.s1, abi.s2, align 16
			buf = a1
			rem = a2
			if a0 == 1 then
				addr @t1, sapphire_exe.g_ruby_caps
				t1 = mem64[t1]
				if t1 == 0 then
					nw = -1
					goto .wfd_ret
				end
				cap = mem64[t1 + RubySandboxCaps.stdout_cap]
			elseif a0 == 2 then
				addr @t1, sapphire_exe.g_ruby_caps
				t1 = mem64[t1]
				if t1 == 0 then
					nw = -1
					goto .wfd_ret
				end
				cap = mem64[t1 + RubySandboxCaps.stderr_cap]
			else
				cap = a0
			end
			if cap == 0 then
				nw = -1
				goto .wfd_ret
			end
			nw = 0
			while rem ~= 0 do
				a0 = cap
				a1 = buf
				a2 = rem
				sys_trap RUBY_SYS_CAP_WRITE
				if nw <=s 0 then
					nw = -1
					break
				end
				buf += nw
				rem -= nw
			end
			if rem == 0 then
				nw = 0
			end
			.wfd_ret:
		end
		ret
	end

align 4
read_file_ex:
	do
		let a3 @ abi.arg3
		frame save abi.lr, align 16
			invoke read_file
			a3 = 0
		end
		ret
	end

align 4
// read_file(arg0=path) -> ret0=buf (NUL terminated, 0 on error), ret1=len
read_file:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res0 @ abi.ret0, res1 @ abi.ret1
		let fd @ abi.s0, buf @ abi.s1, cap @ abi.s2, total @ abi.s3, path @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sbuf: u8[3584], sv_buf: u64, sv_cap: u64, sv_own: u64), align 16
			path = a0
			a1 = 0
			invoke _resolve_cap_path
			if res0 == 0 then
				res0 = 0
				res1 = 0
				goto .rf_ret
			end
			a0 := res0
			a1 := res1
			a2 = RUBY_OPEN_READ
			sys_trap RUBY_SYS_CAP_OPEN
			if res0 <s 0 then
				res0 = 0
				res1 = 0
				goto .rf_ret
			end
			fd = res0

			addr_stack @buf, frame.sbuf
			movi @cap, 3584
			total = 0
			while total <u cap do
				a0 = fd
				a1 = buf
				a1 += total
				a2 = cap
				a2 -= total
				sys_trap RUBY_SYS_CAP_READ
				if res0 == 0 then
					break
				end
				if res0 <s 0 then
					goto .rf_err_close
				end
				total += res0
			end

			if total <u cap then
				a0 = fd
				sys_trap RUBY_SYS_CAP_CLOSE
				a0 = total
				a0 += 1
				invoke alloc
				a1 = buf
				a2 = res0
				buf = res0
				a3 = total
				while a3 >=u 8 do
					t0 = mem64[a1]
					mem64[a2] = t0
					a1 += 8
					a2 += 8
					a3 -= 8
				end
				while a3 ~= 0 do
					t0 = mem8[a1]
					mem8[a2] = t0
					a1 += 1
					a2 += 1
					a3 -= 1
				end
				t0 = 0
				mem8[a2] = t0
				goto .rf_done
			end

			t0 = mem64[state + ST_OUT_BUF]
			if t0 ~= 0 then
				movi @a1, ST_LEX_SCRATCH
				a1 += state
				a2 = 0
				movi @a3, 262144
				while a2 <u 64 do
					t0 = mem64[a1 + a2]
					if t0 ~= 0 then
						t1 = a2
						t1 += 8
						t1 = mem64[a1 + t1]
						if t1 >=u a3 then
							cap = t1
							res0 = t0
							t0 = 0
							mem64[stack + frame.sv_own] = t0
							goto .rf_big_copy
						end
					end
					a2 += 16
				end
			end
			movi @cap, 262144
			a0 = cap
			invoke mmap_anon
			t0 = 1
			mem64[stack + frame.sv_own] = t0
			.rf_big_copy:
			a1 = buf
			a2 = res0
			buf = res0
			movi @a3, 3584
			while a3 ~= 0 do
				t0 = mem64[a1]
				mem64[a2] = t0
				a1 += 8
				a2 += 8
				a3 -= 8
			end

			.rf_big_lp:
			if total >=u cap then
				t0 = cap
				movi @t1, 0x4000000000000000
				if t0 >=u t1 then
					goto .rf_err_unmap
				end
				t0 <<= 1
				mem64[stack + frame.sv_cap] = t0
				a0 = t0
				invoke mmap_anon
				mem64[stack + frame.sv_buf] = res0
				a1 = buf
				a2 = res0
				a3 = total
				while a3 >=u 8 do
					t0 = mem64[a1]
					mem64[a2] = t0
					a1 += 8
					a2 += 8
					a3 -= 8
				end
				while a3 ~= 0 do
					t0 = mem8[a1]
					mem8[a2] = t0
					a1 += 1
					a2 += 1
					a3 -= 1
				end
				t0 = mem64[stack + frame.sv_own]
				if t0 ~= 0 then
					a0 = buf
					a1 = cap
					invoke munmap_anon
				end
				t0 = 1
				mem64[stack + frame.sv_own] = t0
				buf = mem64[stack + frame.sv_buf]
				cap = mem64[stack + frame.sv_cap]
			end
			a0 = fd
			a1 = buf
			a1 += total
			a2 = cap
			a2 -= total
			sys_trap RUBY_SYS_CAP_READ
			if res0 == 0 then
				goto .rf_big_eof
			end
			if res0 <s 0 then
				goto .rf_err_unmap
			end
			total += res0
			goto .rf_big_lp

			.rf_big_eof:
			a0 = fd
			sys_trap RUBY_SYS_CAP_CLOSE
			a0 = total
			a0 += 1
			invoke alloc
			mem64[stack + frame.sv_buf] = res0
			a1 = buf
			a2 = res0
			a3 = total
			while a3 >=u 8 do
				t0 = mem64[a1]
				mem64[a2] = t0
				a1 += 8
				a2 += 8
				a3 -= 8
			end
			while a3 ~= 0 do
				t0 = mem8[a1]
				mem8[a2] = t0
				a1 += 1
				a2 += 1
				a3 -= 1
			end
			t0 = 0
			mem8[a2] = t0
			t0 = mem64[stack + frame.sv_own]
			if t0 ~= 0 then
				a0 = buf
				a1 = cap
				invoke munmap_anon
			end
			buf = mem64[stack + frame.sv_buf]

			.rf_done:
			a0 = mem64[state + ST_DEP_PATH]
			if a0 ~= 0 then
				a0 = path
				invoke dep_record
			end
			res0 = buf
			res1 = total
			goto .rf_ret

			.rf_err_unmap:
			t0 = mem64[stack + frame.sv_own]
			if t0 ~= 0 then
				a0 = buf
				a1 = cap
				invoke munmap_anon
			end
			.rf_err_close:
			a0 = fd
			sys_trap RUBY_SYS_CAP_CLOSE
			res0 = 0
			res1 = 0
			.rf_ret:
		end
		ret
	end

align 4
// write_file(arg0=path, arg1=buf, arg2=len) -> ret0=0 on success, -1 on error
write_file:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0, res1 @ abi.ret1
		let fd @ abi.s0, buf @ abi.s1, len @ abi.s2, wrc @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			buf = a1
			len = a2
			a1 = 1
			invoke _resolve_cap_path
			if res == 0 then
				res = -1
				goto .wf_ret
			end
			a0 := res
			a1 := res1
			a2 = RUBY_OPEN_WRCREAT
			sys_trap RUBY_SYS_CAP_OPEN
			if res <s 0 then
				res = -1
			else
				fd = res
				a0 = fd
				a1 = buf
				a2 = len
				invoke write_fd
				wrc = res
				a0 = fd
				sys_trap RUBY_SYS_CAP_CLOSE
				if wrc ~= 0 then
					res = -1
				elseif res <s 0 then
					res = -1
				else
					res = 0
				end
			end
			.wf_ret:
		end
		ret
	end

align 4
// file_exists(arg0=path) -> ret0=1 if exists within capability dir, 0 otherwise
file_exists:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0, res1 @ abi.ret1
		frame save abi.lr, align 16
			a1 = 0
			invoke _resolve_cap_path
			if res == 0 then
				res = 0
				goto .fe_ret
			end
			a0 := res
			a1 := res1
			sys_trap RUBY_SYS_CAP_STAT
			if res == 0 then
				res = 1
			else
				res = 0
			end
			.fe_ret:
		end
		ret
	end

align 4
// getcwd() -> ret0="/" logical sandbox root (zero ambient cwd traversal)
getcwd:
	do
		let res @ abi.ret0
		addr.near @res, .s_logical_root
		ret
	end
.s_logical_root: byte "/", 0

align 4
// readlink_exe() -> ret0=0 (disabled on Ruby: no `/proc/self/exe` probing)
readlink_exe:
	do
		let res @ abi.ret0
		res = 0
		ret
	end

align 4
out_overflow_fatal:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		addr @a0, sapphire_exe.g_ruby_caps
		a0 = mem64[a0]
		if a0 ~= 0 then
			a0 = mem64[a0 + RubySandboxCaps.stderr_cap]
			if a0 ~= 0 then
				addr.near @a1, .s_out_ovf
				a2 = 39
				sys_trap RUBY_SYS_CAP_WRITE
			end
		end
		a0 = 2
		tail_invoke exit
	end
.s_out_ovf: byte "fatal: output buffer capacity exceeded\n", 0

// alloc(arg0=size) -> ret0=zeroed 8-byte aligned pointer (chains mmap slabs on demand)
alloc:
	do
		let sz @ abi.arg0, cur @ abi.arg1, next @ abi.arg2, endp @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5, t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let s_sz @ abi.s0, s_slab @ abi.s1
		assert_distinct next, res
		sz += 7
		sz &= ~7
		if sz == 0 then
			sz = 8
		end
		cur = mem64[state + sapphire.ST_ARENA_CUR]
		next = cur
		next += sz
		endp = mem64[state + sapphire.ST_ARENA_END]
		if next >=u cur then
			if next <=u endp then
				mem64[state + sapphire.ST_ARENA_CUR] = next
				res = cur
				ret
			end
		end
		// Slow path: allocate a fresh anonymous RW slab via mmap_anon and link into ST_SLAB_HEAD
		frame save abi.lr, abi.s0, abi.s1, locals(sv_a4: u64, sv_a5: u64, sv_t0: u64, sv_t1: u64), align 16
			mem64[stack + frame.sv_a4] = a4
			mem64[stack + frame.sv_a5] = a5
			mem64[stack + frame.sv_t0] = t0
			mem64[stack + frame.sv_t1] = t1
			s_sz := sz
			movi @t0, 0x7fffffffffffffff
			if s_sz >=u t0 then
				sz = 2
				addr.near @cur, .s_oom
				invoke write_cstr
				sz = 2
				invoke exit
			end
			movi @s_slab, sapphire.ARENA_SLAB_MIN
			t0 = sapphire.SLAB_HDR_SIZE
			t0 += s_sz
			if t0 <u s_sz then
				sz = 2
				addr.near @cur, .s_oom
				invoke write_cstr
				sz = 2
				invoke exit
			end
			if t0 >u s_slab then
				s_slab := t0
			end
			movi @t0, 0x3fff
			t0 += s_slab
			if t0 <u s_slab then
				sz = 2
				addr.near @cur, .s_oom
				invoke write_cstr
				sz = 2
				invoke exit
			end
			s_slab := t0
			movi @t0, ~0x3fff
			s_slab &= t0
			sz := s_slab
			invoke mmap_anon
			// Link 24-byte slab header (next_slab, slab_size, _pad) into ST_SLAB_HEAD
			t0 = mem64[state + sapphire.ST_SLAB_HEAD]
			mem64[res] = t0
			mem64[res + 8] = s_slab
			mem64[state + sapphire.ST_SLAB_HEAD] = res
			// Return slab + SLAB_HDR_SIZE; only replace active bump slab if new tail is larger than old remaining space
			endp := res
			endp += s_slab
			res += sapphire.SLAB_HDR_SIZE
			cur := res
			cur += s_sz
			t0 = endp
			t0 -= cur
			t1 = mem64[state + sapphire.ST_ARENA_END]
			next = mem64[state + sapphire.ST_ARENA_CUR]
			t1 -= next
			if t0 >u t1 then
				mem64[state + sapphire.ST_ARENA_CUR] = cur
				mem64[state + sapphire.ST_ARENA_END] = endp
			end
			t1 = mem64[stack + frame.sv_t1]
			t0 = mem64[stack + frame.sv_t0]
			a5 = mem64[stack + frame.sv_a5]
			a4 = mem64[stack + frame.sv_a4]
		end
		ret
	end
.s_oom: byte "fatal: out of arena memory\n", 0


// strlen(arg0=s) -> ret0=len
strlen:
	do
		let start @ abi.arg0, cursor @ abi.arg1, byte_val @ abi.arg2
		let result @ abi.ret0
		cursor = start
		byte_val = mem8[cursor]
		if byte_val ~= 0 then
			repeat
				cursor += 1
				byte_val = mem8[cursor]
			until byte_val == 0
		end
		cursor -= start
		result = cursor
		ret
	end

// write_cstr(arg0=fd, arg1=cstr)
write_cstr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0
		let fd @ abi.s0, str_p @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			fd = a0
			str_p = a1
			a0 = str_p
			invoke strlen
			a2 = res
			a0 = fd
			a1 = str_p
			invoke write_fd
		end
		ret
	end

// write_dec(arg0=fd, arg1=signed i64)
write_dec:
	do
		let fd @ abi.s0
		let a0 @ abi.arg0, val @ abi.arg1, rem @ abi.arg2
		let ptr @ abi.arg4, end_p @ abi.arg5, q @ abi.ret0
		let ten @ abi.t0, is_neg @ abi.t1
		assert_distinct val, q
		assert_distinct val, rem
		assert_distinct ten, q
		assert_distinct ten, rem
		assert_distinct ptr, q
		assert_distinct ptr, rem
		assert_distinct end_p, q
		assert_distinct end_p, rem
		assert_distinct is_neg, q
		assert_distinct is_neg, rem
		frame save abi.lr, abi.s0, locals(buf: u8[33]), align 16
			fd = a0
			addr_stack @ptr, frame.buf + 32
			end_p = ptr
			is_neg = 0
			if val <s 0 then
				val = -val
				is_neg = 1
			end
			ten = 10
			repeat
				if_arch aarch64
					udiv @q, @val, @ten
					msub @rem, @q, @ten, @val
				elseif_arch x86
					mov rax, @val
					xor edx, edx
					div @ten
				end
				rem:32 += '0'
				ptr -= 1
				mem8[ptr] = rem
				val = q
			until val == 0
			if is_neg ~= 0 then
				rem:32 = '-'
				ptr -= 1
				mem8[ptr] = rem
			end
			a0 = fd
			val = ptr
			end_p -= ptr
			rem = end_p
			invoke write_fd
		end
		ret
	end

// dep_record(arg0=path) — records a read input file path (normalized + deduplicated) for --depfile
dep_record:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, tmp @ abi.arg2, idx @ abi.t0, new_list @ abi.t1
		let res @ abi.ret0
		let norm @ abi.s0, list @ abi.s1, len @ abi.s2, i @ abi.s3, cap @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			invoke path_normalize
			norm = res
			list = mem64[state + sapphire.ST_DEP_LIST]
			len = mem64[state + sapphire.ST_DEP_LEN]
			i = 0
			while i <s len do
				a0 = norm
				a1 = mem64[list + i * 8]
				invoke streq
				if res ~= 0 then
					break
				end
				i += 1
			end
			if i >=s len then
				cap = mem64[state + sapphire.ST_DEP_CAP]
				if len >=s cap then
					if cap == 0 then
						cap = 256
					else
						cap <<= 1
					end
					a0 = cap
					a0 <<= 3
					invoke alloc
					new_list = res
					idx = 0
					while idx <s len do
						tmp = mem64[list + idx * 8]
						mem64[new_list + idx * 8] = tmp
						idx += 1
					end
					list = new_list
					mem64[state + sapphire.ST_DEP_LIST] = list
					mem64[state + sapphire.ST_DEP_CAP] = cap
				end
				mem64[list + len * 8] = norm
				len += 1
				mem64[state + sapphire.ST_DEP_LEN] = len
			end
		end
		ret
	end


// canon_path(arg0=path) -> ret0=canonical deduplication path (relative if inside CWD, else normalized abs)
canon_path:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0
		let c0 @ abi.arg2, c1 @ abi.arg3, idx @ abi.arg4
		let p_in @ abi.s0, cwd @ abi.s1, norm @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			p_in = a0
			invoke getcwd
			cwd = res
			if cwd == 0 then
				a0 = p_in
				invoke path_normalize
			else
				c0 = mem8[p_in]
				if c0:32 == '/' then
					a0 = p_in
				else
					a0 = cwd
					a1 = p_in
					invoke path_join
					a0 := res
				end
				invoke path_normalize
				norm = res

				idx = 0
				repeat
					c1 = mem8[cwd + idx]
					if c1:32 == 0 then
						c0 = mem8[norm + idx]
						if c0:32 == 0 then
							addr.near @res, .s_canon_dot
							break
						end
						if c0:32 == '/' then
							idx += 1
							c0 = mem8[norm + idx]
							if c0:32 ~= 0 then
								res = norm
								res += idx
								break
							end
						end
						res = norm
						break
					end
					c0 = mem8[norm + idx]
					if c0:32 ~= c1:32 then
						res = norm
						break
					end
					idx += 1
				until idx <s 0
			end
		end
		ret
	end
.s_canon_dot: byte ".", 0
align 4

align 4
// out_ensure(arg0=needed_len) — grows ST_OUT_BUF via mmap_anon (preserving all GP regs)
out_ensure:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5, t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let s_need @ abi.s0, s_obuf @ abi.s1, s_ocap @ abi.s2, s_olen @ abi.s3, s_ncap @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sv_a0: u64, sv_a1: u64, sv_a2: u64, sv_a3: u64, sv_a4: u64, sv_a5: u64, sv_t0: u64, sv_t1: u64, sv_nbuf: u64), align 16
			mem64[stack + frame.sv_a0] = a0
			if_arch x86
				push rsi
				push rdx
				push rcx
				push r8
				push r9
				push r10
				push r11
				push rax
			elseif_arch aarch64
				str x1, [sp, frame.sv_a1]
				str x2, [sp, frame.sv_a2]
				str x3, [sp, frame.sv_a3]
				str x4, [sp, frame.sv_a4]
				str x5, [sp, frame.sv_a5]
				str x9, [sp, frame.sv_t0]
				str x10, [sp, frame.sv_t1]
			end

			s_need := a0
			s_obuf = mem64[state + sapphire.ST_OUT_BUF]
			s_ocap = mem64[state + sapphire.ST_OUT_CAP]
			s_olen = mem64[state + sapphire.ST_OUT_LEN]
			if s_need >u s_ocap then
				s_ncap = s_ocap
				movi @t0, sapphire.OUT_INIT_CAP
				if s_ncap <u t0 then
					s_ncap = t0
				end
				movi @t1, 0x4000000000000000
				while s_ncap <u s_need do
					if s_ncap >=u t1 then
						invoke out_overflow_fatal
					end
					s_ncap <<= 1
				end
				a0 = s_ncap
				invoke mmap_anon
				a1 = s_obuf
				a2 = r0
				a3 = s_olen
				s_olen = r0
				while a3 >=u 8 do
					a4 = mem64[a1]
					mem64[a2] = a4
					a1 += 8
					a2 += 8
					a3 -= 8
				end
				while a3 ~= 0 do
					a4 = mem8[a1]
					mem8[a2] = a4
					a1 += 1
					a2 += 1
					a3 -= 1
				end
				t1 = mem64[state + sapphire.ST_OUT_MMAP]
				if t1 ~= 0 then
					if t1 == s_obuf then
						a0 = s_obuf
						a1 = s_ocap
						invoke munmap_anon
						mem64[state + sapphire.ST_OUT_MMAP] = s_olen
					end
				else
					mem64[state + sapphire.ST_OUT_MMAP] = s_olen
				end
				mem64[state + sapphire.ST_OUT_BUF] = s_olen
				mem64[state + sapphire.ST_OUT_CAP] = s_ncap
			end

			if_arch x86
				pop rax
				pop r11
				pop r10
				pop r9
				pop r8
				pop rcx
				pop rdx
				pop rsi
			elseif_arch aarch64
				ldr x10, [sp, frame.sv_t1]
				ldr x9, [sp, frame.sv_t0]
				ldr x5, [sp, frame.sv_a5]
				ldr x4, [sp, frame.sv_a4]
				ldr x3, [sp, frame.sv_a3]
				ldr x2, [sp, frame.sv_a2]
				ldr x1, [sp, frame.sv_a1]
			end
			a0 = mem64[stack + frame.sv_a0]
		end
		ret
	end

align 4
// out_push_byte(arg0=byte)
out_push_byte:
	do
		let val @ abi.arg0, buf @ abi.arg1, len @ abi.arg2, cap @ abi.arg3
		buf = mem64[state + sapphire.ST_OUT_BUF]
		len = mem64[state + sapphire.ST_OUT_LEN]
		cap = mem64[state + sapphire.ST_OUT_CAP]
		if len >=u cap then
			frame save abi.lr, locals(sv_val: u64), align 16
				mem64[stack + frame.sv_val] = val
				val = len
				val += 1
				invoke out_ensure
				val = mem64[stack + frame.sv_val]
			end
			buf = mem64[state + sapphire.ST_OUT_BUF]
		end
		mem8[buf + len] = val
		len += 1
		mem64[state + sapphire.ST_OUT_LEN] = len
		ret
	end

// out_push_u16(arg0=val) — direct little-endian 16-bit leaf store
out_push_u16:
	do
		let val @ abi.arg0, buf @ abi.arg1, len @ abi.arg2, cap @ abi.arg3, next @ abi.arg4
		buf = mem64[state + sapphire.ST_OUT_BUF]
		len = mem64[state + sapphire.ST_OUT_LEN]
		cap = mem64[state + sapphire.ST_OUT_CAP]
		next = len
		next += 2
		if next >u cap then
			frame save abi.lr, locals(sv_val: u64), align 16
				mem64[stack + frame.sv_val] = val
				val = next
				invoke out_ensure
				val = mem64[stack + frame.sv_val]
			end
			buf = mem64[state + sapphire.ST_OUT_BUF]
		end
		mem16[buf + len] = val:32
		mem64[state + sapphire.ST_OUT_LEN] = next
		ret
	end

// out_push_u32(arg0=val) — direct little-endian 32-bit leaf store
out_push_u32:
	do
		let val @ abi.arg0, buf @ abi.arg1, len @ abi.arg2, cap @ abi.arg3, next @ abi.arg4
		buf = mem64[state + sapphire.ST_OUT_BUF]
		len = mem64[state + sapphire.ST_OUT_LEN]
		cap = mem64[state + sapphire.ST_OUT_CAP]
		next = len
		next += 4
		if next >u cap then
			frame save abi.lr, locals(sv_val: u64), align 16
				mem64[stack + frame.sv_val] = val
				val = next
				invoke out_ensure
				val = mem64[stack + frame.sv_val]
			end
			buf = mem64[state + sapphire.ST_OUT_BUF]
		end
		mem32[buf + len] = val:32
		mem64[state + sapphire.ST_OUT_LEN] = next
		ret
	end

// out_push_u64(arg0=val) — direct little-endian 64-bit leaf store
out_push_u64:
	do
		let val @ abi.arg0, buf @ abi.arg1, len @ abi.arg2, cap @ abi.arg3, next @ abi.arg4
		buf = mem64[state + sapphire.ST_OUT_BUF]
		len = mem64[state + sapphire.ST_OUT_LEN]
		cap = mem64[state + sapphire.ST_OUT_CAP]
		next = len
		next += 8
		if next >u cap then
			frame save abi.lr, locals(sv_val: u64), align 16
				mem64[stack + frame.sv_val] = val
				val = next
				invoke out_ensure
				val = mem64[stack + frame.sv_val]
			end
			buf = mem64[state + sapphire.ST_OUT_BUF]
		end
		mem64[buf + len] = val
		mem64[state + sapphire.ST_OUT_LEN] = next
		ret
	end

// out_bytes(arg0=ptr, arg1=len) — 8-byte word-wide copy + byte tail
out_bytes:
	do
		let src @ abi.arg0, cnt @ abi.arg1, dst @ abi.arg2, cur @ abi.arg3
		let cap @ abi.arg4, end_len @ abi.arg5
		dst = mem64[state + sapphire.ST_OUT_BUF]
		cur = mem64[state + sapphire.ST_OUT_LEN]
		cap = mem64[state + sapphire.ST_OUT_CAP]
		end_len = cur
		end_len += cnt
		if end_len <u cur then
			tail_invoke out_overflow_fatal
		end
		if end_len >u cap then
			frame save abi.lr, locals(sv_src: u64), align 16
				mem64[stack + frame.sv_src] = src
				src = end_len
				invoke out_ensure
				src = mem64[stack + frame.sv_src]
			end
			dst = mem64[state + sapphire.ST_OUT_BUF]
		end
		dst += cur
		while cnt >=u 8 do
			cap = mem64[src]
			mem64[dst] = cap
			src += 8
			dst += 8
			cnt -= 8
		end
		while cnt ~= 0 do
			cap = mem8[src]
			mem8[dst] = cap
			src += 1
			dst += 1
			cnt -= 1
		end
		mem64[state + sapphire.ST_OUT_LEN] = end_len
		ret
	end

// out_fill(arg0=byte, arg1=count) — 8-byte word-wide fill + byte tail
out_fill:
	do
		let b @ abi.arg0, cnt @ abi.arg1, dst @ abi.arg2, cur @ abi.arg3
		let wfill @ abi.arg4, end_len @ abi.arg5, tmp @ abi.t0
		dst = mem64[state + sapphire.ST_OUT_BUF]
		cur = mem64[state + sapphire.ST_OUT_LEN]
		wfill = mem64[state + sapphire.ST_OUT_CAP]
		end_len = cur
		end_len += cnt
		if end_len <u cur then
			tail_invoke out_overflow_fatal
		end
		if end_len >u wfill then
			frame save abi.lr, locals(sv_b: u64), align 16
				mem64[stack + frame.sv_b] = b
				b = end_len
				invoke out_ensure
				b = mem64[stack + frame.sv_b]
			end
			dst = mem64[state + sapphire.ST_OUT_BUF]
		end
		dst += cur
		b &= 0xff
		wfill = b
		wfill <<= 8
		wfill |= b
		tmp = wfill
		tmp <<= 16
		wfill |= tmp
		tmp = wfill
		tmp <<= 32
		wfill |= tmp
		while cnt >=u 8 do
			mem64[dst] = wfill
			dst += 8
			cnt -= 8
		end
		while cnt ~= 0 do
			mem8[dst] = b
			dst += 1
			cnt -= 1
		end
		mem64[state + sapphire.ST_OUT_LEN] = end_len
		ret
	end

// out_cstr(arg0=cstr)
out_cstr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0
		let saved @ abi.s0
		frame save abi.lr, abi.s0, align 16
			saved = a0
			invoke strlen
			a1 = res
			a0 = saved
			invoke out_bytes
		end
		ret
	end

// out_json_str(arg0=ptr, arg1=len) — emits RFC 8259 quoted & escaped JSON string to ST_OUT_BUF
out_json_str:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
		let ptr @ abi.s0, rem @ abi.s1, byte_v @ abi.s2, tbl @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ptr = a0
			rem = a1
			addr.near @tbl, hex_digits
			a0 = '"'
			invoke out_push_byte
			while rem ~= 0 do
				byte_v = mem8[ptr]
				if byte_v == '"' then
					a0 = '\\'
					invoke out_push_byte
					a0 = '"'
					invoke out_push_byte
				elseif byte_v == '\\' then
					a0 = '\\'
					invoke out_push_byte
					a0 = '\\'
					invoke out_push_byte
				elseif byte_v == 10 then
					a0 = '\\'
					invoke out_push_byte
					a0 = 'n'
					invoke out_push_byte
				elseif byte_v == 13 then
					a0 = '\\'
					invoke out_push_byte
					a0 = 'r'
					invoke out_push_byte
				elseif byte_v == 9 then
					a0 = '\\'
					invoke out_push_byte
					a0 = 't'
					invoke out_push_byte
				elseif byte_v == 8 then
					a0 = '\\'
					invoke out_push_byte
					a0 = 'b'
					invoke out_push_byte
				elseif byte_v == 12 then
					a0 = '\\'
					invoke out_push_byte
					a0 = 'f'
					invoke out_push_byte
				elseif byte_v <u 32 then
					a0 = '\\'
					invoke out_push_byte
					a0 = 'u'
					invoke out_push_byte
					a0 = '0'
					invoke out_push_byte
					a0 = '0'
					invoke out_push_byte
					t0 = byte_v
					t0 >>= 4
					t0 &= 15
					a0 = mem8[tbl + t0]
					invoke out_push_byte
					t0 = byte_v
					t0 &= 15
					a0 = mem8[tbl + t0]
					invoke out_push_byte
				else
					a0 = byte_v
					invoke out_push_byte
				end
				ptr += 1
				rem -= 1
			end
			a0 = '"'
			invoke out_push_byte
		end
		ret
	end

// out_json_cstr(arg0=cstr) — emits RFC 8259 quoted & escaped JSON string ("" if NULL)
out_json_cstr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0
		let saved @ abi.s0
		frame save abi.lr, abi.s0, align 16
			if a0 == 0 then
				a0 = '"'
				invoke out_push_byte
				a0 = '"'
				invoke out_push_byte
			else
				saved = a0
				invoke strlen
				a1 := res
				a0 = saved
				invoke out_json_str
			end
		end
		ret
	end

// out_hex(arg0=u64 val) — prints "0x..." lowercase minimal hex
out_hex:
	do
		let a0 @ abi.arg0, saved @ abi.s0
		frame save abi.lr, abi.s0, align 16
			saved = a0
			a0:32 = '0'
			invoke out_push_byte
			a0:32 = 'x'
			invoke out_push_byte
			a0 = saved
			invoke out_hex_raw
		end
		ret
	end

// out_hex_raw(arg0=u64 val) — minimal hex without 0x prefix
out_hex_raw:
	do
		let val @ abi.arg0, ptr @ abi.arg1, end_p @ abi.arg2
		let tbl @ abi.arg3, nib @ abi.arg4, c @ abi.arg5
		frame save abi.lr, locals(buf: u8[33]), align 16
			addr_stack @ptr, frame.buf + 32
			end_p = ptr
			addr.near @tbl, hex_digits
			repeat
				nib = val
				nib &= 15
				c = mem8[tbl + nib]
				ptr -= 1
				mem8[ptr] = c
				val >>= 4
			until val == 0
			val = ptr
			end_p -= ptr
			ptr = end_p
			invoke out_bytes
		end
		ret
	end

// out_hex_pad(arg0=u64 val, arg1=width nibbles)
out_hex_pad:
	do
		let val @ abi.s0, rem @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, tbl @ abi.arg2
		let sh @ abi.arg3, nib @ abi.arg4
		frame save abi.lr, abi.s0, abi.s1, align 16
			val = a0
			rem = a1
			if rem ~= 0 then
				repeat
					rem -= 1
					sh = rem
					sh <<= 2
					if_arch aarch64
						lsr @nib, @val, @sh
					elseif_arch x86
						mov @nib, @val
						shr @nib, cl
					end
					nib &= 15
					addr.near @tbl, hex_digits
					a0 = mem8[tbl + nib]
					invoke out_push_byte
				until rem == 0
			end
		end
		ret
	end

// out_dec(arg0=signed i64)
out_dec:
	do
		let a0 @ abi.arg0, val @ abi.arg1, rem @ abi.arg2
		let ptr @ abi.arg4, end_p @ abi.arg5, q @ abi.ret0
		let ten @ abi.t0, is_neg @ abi.t1
		assert_distinct val, q
		assert_distinct val, rem
		assert_distinct ten, q
		assert_distinct ten, rem
		assert_distinct ptr, q
		assert_distinct ptr, rem
		assert_distinct end_p, q
		assert_distinct end_p, rem
		assert_distinct is_neg, q
		assert_distinct is_neg, rem
		frame save abi.lr, locals(buf: u8[33]), align 16
			val = a0
			addr_stack @ptr, frame.buf + 32
			end_p = ptr
			is_neg = 0
			if val <s 0 then
				val = -val
				is_neg = 1
			end
			ten = 10
			repeat
				if_arch aarch64
					udiv @q, @val, @ten
					msub @rem, @q, @ten, @val
				elseif_arch x86
					mov rax, @val
					xor edx, edx
					div @ten
				end
				rem:32 += '0'
				ptr -= 1
				mem8[ptr] = rem
				val = q
			until val == 0
			if is_neg ~= 0 then
				rem:32 = '-'
				ptr -= 1
				mem8[ptr] = rem
			end
			a0 = ptr
			end_p -= ptr
			val = end_p
			invoke out_bytes
		end
		ret
	end

// out_shex(arg0=signed i64) — prints -0x... if negative, else 0x...
out_shex:
	do
		let a0 @ abi.arg0, saved @ abi.s0
		frame save abi.lr, abi.s0, align 16
			saved = a0
			if saved <s 0 then
				a0:32 = '-'
				invoke out_push_byte
				saved = -saved
			end
			a0 = saved
			invoke out_hex
		end
		ret
	end

hex_digits: byte "0123456789abcdef"

align 4
// ---- String Helpers ----

// strcmp(arg0=a, arg1=b) -> ret0 = -1 (a < b), 0 (a == b), 1 (a > b)
strcmp:
	do
		let a @ abi.arg0, b @ abi.arg1, ca @ abi.arg2, cb @ abi.arg3, res @ abi.ret0
		repeat
			ca = mem8[a]
			cb = mem8[b]
			if ca:32 ~= cb:32 then
				if ca:32 <u cb:32 then
					res = -1
				else
					res = 1
				end
				ret
			end
			if ca:32 == 0 then
				res = 0
				ret
			end
			a += 1
			b += 1
		until ca:32 == 0
		res = 0
		ret
	end

align 4
// spawn_pipe(arg0=SpawnPipeArgs*) -> ret0=-1 (unsupported in Ruby EXE1 sandbox)
spawn_pipe:
	do
		let r0 @ abi.ret0
		r0 = -1
		ret
	end

align 4
// find_solver(arg0=override_cstr_or_0) -> ret0=0 (unsupported in Ruby EXE1 sandbox)
find_solver:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end

align 4
solver_proc_init:
	do
		let p @ abi.arg0, t0 @ abi.t0
		t0 = -1
		mem64[p + SP_PID] = t0
		mem64[p + SP_IN_WR] = t0
		mem64[p + SP_OUT_RD] = t0
		t0 = 0
		mem64[p + SP_EXE] = t0
		mem64[p + SP_OBUF] = t0
		mem64[p + SP_OCAP] = t0
		ret
	end

align 4
solver_proc_close:
	do
		ret
	end

align 4
solver_proc_query:
	do
		let r0 @ abi.ret0
		r0 = -1
		ret
	end

align 4
// streq(arg0=a, arg1=b) -> ret0=1 if equal, 0 otherwise
// Guard-page safe: never reads past NUL terminator.
streq:
	do
		let a @ abi.arg0, b @ abi.arg1, ca @ abi.arg2, cb @ abi.arg3
		let result @ abi.ret0
		ca = mem8[a]
		cb = mem8[b]
		if ca:32 ~= cb:32 then
			result = 0
			ret
		end
		if ca:32 == 0 then
			result = 1
			ret
		end
		if a == b then
			result = 1
			ret
		end
		.lp:
		ca = mem8[a + 1]
		cb = mem8[b + 1]
		if ca:32 ~= cb:32 then
			result = 0
			ret
		end
		if ca:32 == 0 then
			result = 1
			ret
		end
		ca = mem8[a + 2]
		cb = mem8[b + 2]
		if ca:32 ~= cb:32 then
			result = 0
			ret
		end
		if ca:32 == 0 then
			result = 1
			ret
		end
		ca = mem8[a + 3]
		cb = mem8[b + 3]
		if ca:32 ~= cb:32 then
			result = 0
			ret
		end
		if ca:32 == 0 then
			result = 1
			ret
		end
		ca = mem8[a + 4]
		cb = mem8[b + 4]
		if ca:32 ~= cb:32 then
			result = 0
			ret
		end
		if ca:32 == 0 then
			result = 1
			ret
		end
		a += 4
		b += 4
		goto .lp
	end

// tolower_char(arg0=c) -> ret0=c
tolower_char:
	do
		let c @ abi.arg0, res @ abi.ret0
		if c:32 >=s 'A' then
			if c:32 <=s 'Z' then
				c:32 += 32
			end
		end
		res := c
		ret
	end

// strcaseeq(arg0=a, arg1=b) -> ret0=1 if ASCII case-insensitive equal, 0 otherwise
// Guard-page safe: never reads past NUL terminator.
strcaseeq:
	do
		let a @ abi.arg0, b @ abi.arg1, ca @ abi.arg2, cb @ abi.arg3
		let res @ abi.ret0
		if a == b then
			res = 1
			ret
		end
		ca = mem8[a]
		cb = mem8[b]
		if ca:32 ~= cb:32 then
			cb:32 ~= ca:32
			if cb:32 ~= 0x20 then
				res = 0
				ret
			end
			cb:32 |= ca:32
			cb:32 -= 'a'
			if cb:32 >=u 26 then
				res = 0
				ret
			end
		elseif ca:32 == 0 then
			res = 1
			ret
		end
		.lp:
		ca = mem8[a + 1]
		cb = mem8[b + 1]
		if ca:32 ~= cb:32 then
			cb:32 ~= ca:32
			if cb:32 ~= 0x20 then
				res = 0
				ret
			end
			cb:32 |= ca:32
			cb:32 -= 'a'
			if cb:32 >=u 26 then
				res = 0
				ret
			end
		elseif ca:32 == 0 then
			res = 1
			ret
		end
		ca = mem8[a + 2]
		cb = mem8[b + 2]
		if ca:32 ~= cb:32 then
			cb:32 ~= ca:32
			if cb:32 ~= 0x20 then
				res = 0
				ret
			end
			cb:32 |= ca:32
			cb:32 -= 'a'
			if cb:32 >=u 26 then
				res = 0
				ret
			end
		elseif ca:32 == 0 then
			res = 1
			ret
		end
		a += 2
		b += 2
		goto .lp
	end

// strndup(arg0=src, arg1=len) -> ret0=new NUL-terminated string (8-byte word-wide copy)
strndup:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, tmp @ abi.arg2, res @ abi.ret0
		let src @ abi.s0, len @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			src = a0
			len = a1
			a0 = len
			a0 += 1
			invoke alloc
			a1 = res
			while len >=u 8 do
				tmp = mem64[src]
				mem64[a1] = tmp
				src += 8
				a1 += 8
				len -= 8
			end
			while len ~= 0 do
				tmp = mem8[src]
				mem8[a1] = tmp
				src += 1
				a1 += 1
				len -= 1
			end
			tmp = 0
			mem8[a1] = tmp
		end
		ret
	end

// strdup_lower(arg0=src) -> ret0=lowercased NUL-terminated string (zero-alloc if already lowercase)
strdup_lower:
	do
		let a0 @ abi.arg0, p @ abi.arg1, c @ abi.arg2, res @ abi.ret0
		let src @ abi.s0, len @ abi.s1
		p = a0
		c = mem8[p]
		while c:32 ~= 0 do
			c:32 -= 'A'
			if c:32 <u 26 then
				goto .need_copy
			end
			p += 1
			c = mem8[p]
		end
		res := a0
		ret
		.need_copy:
		frame save abi.lr, abi.s0, abi.s1, align 16
			src = a0
			invoke strlen
			len = res
			a0 = len
			a0 += 1
			invoke alloc
			p = res
			while len ~= 0 do
				c = mem8[src]
				if c:32 >=s 'A' then
					if c:32 <=s 'Z' then
						c:32 += 32
					end
				end
				mem8[p] = c
				src += 1
				p += 1
				len -= 1
			end
			c = 0
			mem8[p] = c
		end
		ret
	end

// is_ident_start(arg0=c) -> ret0=1/0
is_ident_start:
	do
		let c @ abi.arg0, res @ abi.ret0
		if c:32 == '_' then
			res = 1
			ret
		end
		res := c
		res:32 |= 32
		res:32 -= 'a'
		if res:32 <u 26 then
			res = 1
			ret
		end
		res = 0
		ret
	end

// is_ident_char(arg0=c) -> ret0=1/0
is_ident_char:
	do
		let c @ abi.arg0, res @ abi.ret0
		if c:32 == '_' then
			res = 1
			ret
		end
		res := c
		res:32 -= '0'
		if res:32 <u 10 then
			res = 1
			ret
		end
		res:32 += '0'
		res:32 |= 32
		res:32 -= 'a'
		if res:32 <u 26 then
			res = 1
			ret
		end
		res = 0
		ret
	end

// is_valid_ident(arg0=s) -> ret0=1/0
is_valid_ident:
	do
		let a0 @ abi.arg0, res @ abi.ret0, p @ abi.s0
		frame save abi.lr, abi.s0, align 16
			p = a0
			a0 = mem8[p]
			invoke is_ident_start
			if res ~= 0 then
				repeat
					p += 1
					a0 = mem8[p]
					if a0 == 0 then
						res = 1
						break
					end
					invoke is_ident_char
				until res == 0
			end
		end
		ret
	end

// parse_u64(arg0=cstr) -> ret0=val, ret1=ok(1/0)
parse_u64:
	do
		let s @ abi.arg0, next_c @ abi.arg1
		let val @ abi.arg3, c @ abi.arg4, ten @ abi.arg5
		let res0 @ abi.ret0, res1 @ abi.ret1
		assert_distinct val, res0
		assert_distinct val, res1
		val = 0
		c = mem8[s]
		if c:32 == 0 then
			res0 = 0
			res1 = 0
			ret
		end
		if c:32 == '0' then
			next_c = mem8[s + 1]
			next_c:32 |= 32
			if next_c:32 == 'x' then
				s += 2
				c = mem8[s]
				if c:32 == 0 then
					res0 = 0
					res1 = 0
					ret
				end
				while c:32 ~= 0 do
					if c:32 >=s '0' then
						if c:32 <=s '9' then
							c:32 -= '0'
						else
							c:32 |= 32
							if c:32 <s 'a' then
								res0 = 0
								res1 = 0
								ret
							end
							if c:32 >s 'f' then
								res0 = 0
								res1 = 0
								ret
							end
							c:32 -= 'a'
							c:32 += 10
						end
					else
						res0 = 0
						res1 = 0
						ret
					end
					val <<= 4
					val |= c
					s += 1
					c = mem8[s]
				end
				res0 = val
				res1 = 1
				ret
			end
		end
		ten = 10
		while c:32 ~= 0 do
			c:32 -= '0'
			if c:32 >u 9 then
				res0 = 0
				res1 = 0
				ret
			end
			val *= ten
			val += c
			s += 1
			c = mem8[s]
		end
		res0 = val
		res1 = 1
		ret
	end

// ---- Path Helpers ----

// path_dirname(arg0=path) -> ret0=dir string
path_dirname:
	do
		let p @ abi.arg0, c @ abi.arg1, a1 @ abi.arg1
		let orig @ abi.s0, last_sl @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			orig = p
			last_sl = 0
			c = mem8[p]
			while c:32 ~= 0 do
				if c:32 == '/' then
					last_sl = p
				end
				p += 1
				c = mem8[p]
			end
			if last_sl == 0 then
				addr.near @p, .dot
				a1 = 1
				invoke strndup
			elseif last_sl == orig then
				addr.near @p, .slash
				a1 = 1
				invoke strndup
			else
				p = orig
				a1 = last_sl
				a1 -= orig
				invoke strndup
			end
		end
		ret
	end
.dot:   byte ".", 0
.slash: byte "/", 0

align 4
// path_join(arg0=dir, arg1=rel) -> ret0=joined path
path_join:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, idx @ abi.arg2, c @ abi.arg3
		let off @ abi.arg4, dst_idx @ abi.arg5, res @ abi.ret0
		let dir @ abi.s0, rel @ abi.s1, dlen @ abi.s2, rlen @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			dir = a0
			rel = a1
			c = mem8[rel]
			a0 = 0
			if c:32 == '/' then
				a0 = 1
			else
				c = mem8[dir]
				if c:32 == '.' then
					c = mem8[dir + 1]
					if c:32 == 0 then
						a0 = 1
					end
				end
			end
			if a0 ~= 0 then
				a0 = rel
				invoke strlen
				a1 = res
				a0 = rel
				invoke strndup
			else
				a0 = dir
				invoke strlen
				dlen = res
				a0 = rel
				invoke strlen
				rlen = res
				a0 = dlen
				a0 += rlen
				a0 += 2
				invoke alloc
				idx = 0
				while idx <s dlen do
					c = mem8[dir + idx]
					mem8[res + idx] = c
					idx += 1
				end
				c:32 = '/'
				mem8[res + dlen] = c
				off = dlen
				off += 1
				idx = 0
				while idx <s rlen do
					c = mem8[rel + idx]
					dst_idx = off
					dst_idx += idx
					mem8[res + dst_idx] = c
					idx += 1
				end
				dst_idx = off
				dst_idx += rlen
				c = 0
				mem8[res + dst_idx] = c
			end
		end
		ret
	end

// path_module_name(arg0=path) -> ret0=basename without final .ext
path_module_name:
	do
		let a0 @ abi.arg0, p @ abi.arg1, c @ abi.arg2
		let base @ abi.s0, last_dot @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			base = a0
			p = a0
			c = mem8[p]
			while c:32 ~= 0 do
				if c:32 == '/' then
					base = p
					base += 1
				end
				p += 1
				c = mem8[p]
			end
			last_dot = 0
			p = base
			c = mem8[p]
			while c:32 ~= 0 do
				if c:32 == '.' then
					last_dot = p
				end
				p += 1
				c = mem8[p]
			end
			if last_dot == 0 then
				a0 = base
				p -= base
				invoke strndup
			elseif last_dot == base then
				a0 = base
				p -= base
				invoke strndup
			else
				a0 = base
				p = last_dot
				p -= base
				invoke strndup
			end
		end
		ret
	end

// path_normalize(arg0=path) -> ret0=normalized path (collapses ./ and foo/..)
path_normalize:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, c @ abi.arg2, idx @ abi.arg3
		let res @ abi.ret0
		let orig @ abi.s0, parts @ abi.s1, nparts @ abi.s2, p @ abi.s3, tok @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(is_abs: u64), align 16
			orig = a0
			c = mem8[orig]
			if c:32 == '/' then
				a0 = 1
			else
				a0 = 0
			end
			mem64[stack + frame.is_abs] = a0
			// Allocate parts array (up to 128 ptrs) and copy of path
			a0 = 128 * 8
			invoke alloc
			parts = res
			nparts = 0
			a0 = orig
			invoke strlen
			a1 = res
			a0 = orig
			invoke strndup
			p = res
			// Tokenize by '/'
			c = mem8[p]
			while c:32 ~= 0 do
				while c:32 == '/' do
					p += 1
					c = mem8[p]
				end
				if c:32 == 0 then
					break
				end
				tok = p
				while c:32 ~= 0 do
					if c:32 == '/' then
						a0 = 0
						mem8[p] = a0
						p += 1
						break
					end
					p += 1
					c = mem8[p]
				end
				// "." -> skip
				a0 = tok
				addr.near @a1, .s_dot
				invoke streq
				if res == 0 then
					// ".." -> pop if possible
					a0 = tok
					addr.near @a1, .s_dotdot
					invoke streq
					if res ~= 0 then
						a0 = 0
						if nparts ~= 0 then
							idx = nparts
							idx -= 1
							a0 = mem64[parts + idx * 8]
							addr.near @a1, .s_dotdot
							invoke streq
							if res == 0 then
								nparts -= 1
								a0 = 1
							else
								a0 = 0
							end
						end
						if a0 == 0 then
							a1 = mem64[stack + frame.is_abs]
							if a1 == 0 then
								if nparts <s 128 then
									mem64[parts + nparts * 8] = tok
									nparts += 1
								end
							end
						end
					else
						if nparts <s 128 then
							mem64[parts + nparts * 8] = tok
							nparts += 1
						end
					end
				end
				c = mem8[p]
			end
			// Build normalized path
			a0 = orig
			invoke strlen
			idx = res
			idx += 4
			a0 = idx
			invoke alloc
			orig = res                  // out
			p = res                     // cur
			a1 = mem64[stack + frame.is_abs]
			if a1 ~= 0 then
				c:32 = '/'
				mem8[p] = c
				p += 1
			end
			tok = 0                     // part index
			while tok <s nparts do
				if tok ~= 0 then
					c:32 = '/'
					mem8[p] = c
					p += 1
				end
				a1 = mem64[parts + tok * 8]
				c = mem8[a1]
				while c:32 ~= 0 do
					mem8[p] = c
					p += 1
					a1 += 1
					c = mem8[a1]
				end
				tok += 1
			end
			if p == orig then
				c:32 = '.'
				mem8[p] = c
				p += 1
			end
			c = 0
			mem8[p] = c
			res = orig
		end
		ret
	end
.s_dot:    byte ".", 0
.s_dotdot: byte "..", 0

align 4
// ---- Diagnostics ----

// diag_err(arg0=file, arg1=line, arg2=msg)
diag_err:
	do
		let file @ abi.s0, line @ abi.s1, msg @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, errs @ abi.arg3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			file = a0
			line = a1
			msg = a2
			errs = mem64[state + sapphire.ST_ERR_COUNT]
			errs += 1
			mem64[state + sapphire.ST_ERR_COUNT] = errs
			errs = mem64[state + sapphire.ST_DIAG_QUIET]
			if errs == 0 then
				errs = mem64[state + sapphire.ST_OUT_BUF]
				if errs ~= 0 then
					errs = mem64[state + sapphire.ST_LAST_ERR_MSG]
					if errs == 0 then
						mem64[state + sapphire.ST_LAST_ERR_FILE] = file
						mem64[state + sapphire.ST_LAST_ERR_LINE] = line
						mem64[state + sapphire.ST_LAST_ERR_MSG] = msg
					end
				end
				if file ~= 0 then
					a0 = 2
					a1 = file
					invoke write_cstr
					a0 = 2
					addr.near @a1, .s_colon
					invoke write_cstr
					a0 = 2
					a1 = line
					invoke write_dec
					a0 = 2
					addr.near @a1, .s_colsp
					invoke write_cstr
				end
				a0 = 2
				addr.near @a1, .s_err
				invoke write_cstr
				a0 = 2
				a1 = msg
				invoke write_cstr
				a0 = 2
				addr.near @a1, .s_nl
				invoke write_cstr
			end
		end
		ret
	end
.s_colon: byte ":", 0
.s_colsp: byte ": ", 0
.s_err:   byte "error: ", 0
.s_nl:    byte "\n", 0

align 4
// ---- 128-bit Exact Arithmetic Helpers ----
// Value is (arg0=lo, arg1=hi) two's complement signed 128-bit

// i128_fits_signed(arg0=lo, arg1=hi, arg2=nbits [1..64]) -> ret0=1/0
i128_fits_signed:
	do
		let lo @ abi.arg0, hi @ abi.arg1, nbits @ abi.arg2
		let sh @ abi.arg3, pow2 @ abi.arg4, bound @ abi.arg5
		let res @ abi.ret0
		if nbits == 64 then
			if hi == 0 then
				if lo >=s 0 then
					res = 1
				else
					res = 0
				end
				ret
			end
			bound = -1
			if hi == bound then
				if lo <s 0 then
					res = 1
				else
					res = 0
				end
				ret
			end
			res = 0
			ret
		end
		sh = nbits
		sh -= 1
		pow2 = 1
		if_arch aarch64
			lsl @pow2, @pow2, @sh
		elseif_arch x86
			shl @pow2, cl
		end
		if hi == 0 then
			bound = pow2
			bound -= 1
			if lo <=u bound then
				res = 1
			else
				res = 0
			end
			ret
		end
		bound = -1
		if hi == bound then
			bound = pow2
			bound = -bound
			if lo >=u bound then
				res = 1
			else
				res = 0
			end
			ret
		end
		res = 0
		ret
	end

// i128_fits_unsigned(arg0=lo, arg1=hi, arg2=nbits [1..64]) -> ret0=1/0
i128_fits_unsigned:
	do
		let lo @ abi.arg0, hi @ abi.arg1, nbits @ abi.arg2
		let sh @ abi.arg3, mask @ abi.arg4, res @ abi.ret0
		if hi ~= 0 then
			res = 0
			ret
		end
		if nbits == 64 then
			res = 1
			ret
		end
		sh = nbits
		mask = 1
		if_arch aarch64
			lsl @mask, @mask, @sh
		elseif_arch x86
			shl @mask, cl
		end
		mask -= 1
		if lo <=u mask then
			res = 1
		else
			res = 0
		end
		ret
	end

// i128_fits_data_width(arg0=lo, arg1=hi, arg2=nbits [8,16,32,64]) -> ret0=1/0
// Accepts [-2^(W-1), 2^W - 1]
i128_fits_data_width:
	do
		let lo @ abi.arg0, hi @ abi.arg1, nbits @ abi.arg2
		let sh @ abi.arg3, bound @ abi.arg4, neg1 @ abi.arg5
		let res @ abi.ret0
		if nbits == 64 then
			if hi == 0 then
				res = 1
				ret
			end
			neg1 = -1
			if hi == neg1 then
				if lo <s 0 then
					res = 1
					ret
				end
			end
			res = 0
			ret
		end
		if hi == 0 then
			sh = nbits
			bound = 1
			if_arch aarch64
				lsl @bound, @bound, @sh
			elseif_arch x86
				shl @bound, cl
			end
			bound -= 1
			if lo <=u bound then
				res = 1
			else
				res = 0
			end
			ret
		end
		neg1 = -1
		if hi == neg1 then
			sh = nbits
			sh -= 1
			bound = 1
			if_arch aarch64
				lsl @bound, @bound, @sh
			elseif_arch x86
				shl @bound, cl
			end
			bound = -bound
			if lo >=u bound then
				res = 1
			else
				res = 0
			end
			ret
		end
		res = 0
		ret
	end

// str_join_dot(arg0=a, arg1=b) -> ret0="a.b" (arena-allocated)
str_join_dot:
	do
		let a0 @ abi.arg0, p @ abi.arg1, cnt @ abi.arg2, c @ abi.arg3, res @ abi.ret0
		let sa @ abi.s0, sb @ abi.s1, la @ abi.s2, lb @ abi.s3, dst @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			sa = a0
			sb = p
			invoke strlen
			la = res
			a0 = sb
			invoke strlen
			lb = res
			a0 = la
			a0 += lb
			a0 += 2
			invoke alloc
			dst = res
			a0 = dst
			p = sa
			cnt = la
			while cnt ~= 0 do
				c = mem8[p]
				mem8[a0] = c
				p += 1
				a0 += 1
				cnt -= 1
			end
			c:32 = '.'
			mem8[a0] = c
			a0 += 1
			p = sb
			cnt = lb
			while cnt ~= 0 do
				c = mem8[p]
				mem8[a0] = c
				p += 1
				a0 += 1
				cnt -= 1
			end
			c = 0
			mem8[a0] = c
			res = dst
		end
		ret
	end

// str_has_char(arg0=s, arg1=c) -> ret0=1 if found else 0
str_has_char:
	do
		let s @ abi.arg0, target @ abi.arg1, c @ abi.arg2, res @ abi.ret0
		repeat
			c = mem8[s]
			s += 1
			if c:32 == 0 then
				res = 0
				ret
			end
		until c:32 == target:32
		res = 1
		ret
	end

// i128_cmp(arg0=a.lo, arg1=a.hi, arg2=b.lo, arg3=b.hi) -> ret0 = -1, 0, or +1 (signed 128-bit)
i128_cmp:
	do
		let a_lo @ abi.arg0, a_hi @ abi.arg1, b_lo @ abi.arg2, b_hi @ abi.arg3
		let res @ abi.ret0
		if a_hi <s b_hi then
			res = -1
			ret
		end
		if a_hi >s b_hi then
			res = 1
			ret
		end
		if a_lo <u b_lo then
			res = -1
			ret
		end
		if a_lo >u b_lo then
			res = 1
			ret
		end
		res = 0
		ret
	end

// parse_i64(arg0=str) -> ret0=val, ret1=ok(1/0); handles optional leading '-' and 0x/dec
parse_i64:
	do
		let s @ abi.arg0, c @ abi.arg1
		let val @ abi.ret0, ok @ abi.ret1
		let is_neg @ abi.s0
		frame save abi.lr, abi.s0, align 16
			is_neg = 0
			c = mem8[s]
			if c:32 == 0 then
				val = 0
				ok = 0
			else
				if c:32 == '-' then
					is_neg = 1
					s += 1
				end
				invoke parse_u64
				if ok == 0 then
					val = 0
					ok = 0
				else
					if is_neg ~= 0 then
						val = -val
					end
					ok = 1
				end
			end
		end
		ret
	end

align 4
parse_u16_dec_slice:
	do
		let ptr_in @ abi.arg0, len_in @ abi.arg1
		let p @ abi.arg2, n @ abi.arg3, idx @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		p := ptr_in
		n := len_in
		if n == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		r0 = 0
		idx = 0
		while idx <u n do
			t0:32 = mem8[p + idx]
			if t0 <u '0' then
				r0 = 0
				r1 = 0
				ret
			end
			if t0 >u '9' then
				r0 = 0
				r1 = 0
				ret
			end
			t0 -= '0'
			t1 := r0
			t1 <<= 3
			r0 <<= 1
			r0 += t1
			r0 += t0
			movi @t1, 65535
			if r0 >u t1 then
				r0 = 0
				r1 = 0
				ret
			end
			idx += 1
		end
		r1 = 1
		ret
	end

align 4
semver_caret_matches:
	do
		let mmaj @ abi.arg0, mmin @ abi.arg1, mpat @ abi.arg2
		let rmaj @ abi.arg3, rmin @ abi.arg4, rpat @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0
		t0 := mmaj
		if rmaj >u 0 then
			if t0 ~= rmaj then
				r0 = 0
				ret
			end
			if mmin >u rmin then
				r0 = 1
				ret
			end
			if mmin == rmin then
				if mpat >=u rpat then
					r0 = 1
					ret
				end
			end
			r0 = 0
			ret
		end
		if rmin >u 0 then
			if t0 ~= 0 then
				r0 = 0
				ret
			end
			if mmin == rmin then
				if mpat >=u rpat then
					r0 = 1
					ret
				end
			end
			r0 = 0
			ret
		end
		if t0 == 0 then
			if mmin == 0 then
				if mpat == rpat then
					r0 = 1
					ret
				end
			end
		end
		r0 = 0
		ret
	end

align 4
buf_append_cstr:
	do
		let buf_in @ abi.arg0, pos_in @ abi.arg1, cap @ abi.arg2, src @ abi.arg3
		let buf @ abi.arg4, t0 @ abi.t0, r0 @ abi.ret0
		buf := buf_in
		r0 := pos_in
		repeat
			t0:32 = mem8[src]
			if t0:32 == 0 then
				break
			end
			if r0 >=u cap then
				break
			end
			mem8[buf + r0] = t0
			r0 += 1
			src += 1
		until t0:32 == 0
		t0 = 0
		mem8[buf + r0] = t0
		ret
	end

align 4
buf_append_u64:
	do
		let buf_in @ abi.arg0, pos_in @ abi.arg1, cap @ abi.arg2, val @ abi.arg3
		let buf @ abi.arg4, started @ abi.arg5, dig @ abi.t0, p10 @ abi.t1
		let r0 @ abi.ret0
		buf := buf_in
		r0 := pos_in
		started = 0
		movi @p10, 10000
		dig = 0
		while val >=u p10 do
			val -= p10
			dig += 1
		end
		if dig ~= 0 then
			started = 1
			if r0 <u cap then
				dig += '0'
				mem8[buf + r0] = dig
				r0 += 1
			end
		end
		p10 = 1000
		dig = 0
		while val >=u p10 do
			val -= p10
			dig += 1
		end
		if dig ~= 0 then
			started = 1
		end
		if started ~= 0 then
			if r0 <u cap then
				dig += '0'
				mem8[buf + r0] = dig
				r0 += 1
			end
		end
		p10 = 100
		dig = 0
		while val >=u p10 do
			val -= p10
			dig += 1
		end
		if dig ~= 0 then
			started = 1
		end
		if started ~= 0 then
			if r0 <u cap then
				dig += '0'
				mem8[buf + r0] = dig
				r0 += 1
			end
		end
		p10 = 10
		dig = 0
		while val >=u p10 do
			val -= p10
			dig += 1
		end
		if dig ~= 0 then
			started = 1
		end
		if started ~= 0 then
			if r0 <u cap then
				dig += '0'
				mem8[buf + r0] = dig
				r0 += 1
			end
		end
		if r0 <u cap then
			val += '0'
			mem8[buf + r0] = val
			r0 += 1
		end
		dig = 0
		mem8[buf + r0] = dig
		ret
	end

align 4
format_semver_err:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0
		let s_buf @ abi.s0, s_rel @ abi.s1, s_mod @ abi.s2, s_req @ abi.s3, s_pos @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_buf = a0
			s_rel = a1
			s_mod = a2
			s_req = a3
			s_pos = 0

			a0 = s_buf
			a1 = s_pos
			a2 = 380
			addr.near @a3, .sv_pfx
			invoke buf_append_cstr
			s_pos = r0

			a0 = s_buf
			a1 = s_pos
			a2 = 380
			a3 = s_rel
			invoke buf_append_cstr
			s_pos = r0

			t0 = mem64[s_mod + MOD_FLAGS]
			t0 &= MODF_HAS_VER
			if t0 == 0 then
				a0 = s_buf
				a1 = s_pos
				a2 = 380
				addr.near @a3, .sv_nover
				invoke buf_append_cstr
				s_pos = r0
			else
				a0 = s_buf
				a1 = s_pos
				a2 = 380
				addr.near @a3, .sv_ver
				invoke buf_append_cstr
				s_pos = r0

				a0 = s_buf
				a1 = s_pos
				a2 = 380
				a3 = mem64[s_mod + MOD_FLAGS]
				a3 >>= 16
				a3 &= 0xffff
				invoke buf_append_u64
				s_pos = r0

				a0 = s_buf
				a1 = s_pos
				a2 = 380
				addr.near @a3, .sv_dot
				invoke buf_append_cstr
				s_pos = r0

				a0 = s_buf
				a1 = s_pos
				a2 = 380
				a3 = mem64[s_mod + MOD_FLAGS]
				a3 >>= 32
				a3 &= 0xffff
				invoke buf_append_u64
				s_pos = r0

				a0 = s_buf
				a1 = s_pos
				a2 = 380
				addr.near @a3, .sv_dot
				invoke buf_append_cstr
				s_pos = r0

				a0 = s_buf
				a1 = s_pos
				a2 = 380
				a3 = mem64[s_mod + MOD_FLAGS]
				a3 >>= 48
				a3 &= 0xffff
				invoke buf_append_u64
				s_pos = r0

				a0 = s_buf
				a1 = s_pos
				a2 = 380
				addr.near @a3, .sv_unsat
				invoke buf_append_cstr
				s_pos = r0
			end

			a0 = s_buf
			a1 = s_pos
			a2 = 380
			a3 = mem64[s_req]
			invoke buf_append_u64
			s_pos = r0

			a0 = s_buf
			a1 = s_pos
			a2 = 380
			addr.near @a3, .sv_dot
			invoke buf_append_cstr
			s_pos = r0

			a0 = s_buf
			a1 = s_pos
			a2 = 380
			a3 = mem64[s_req + 8]
			invoke buf_append_u64
			s_pos = r0

			a0 = s_buf
			a1 = s_pos
			a2 = 380
			addr.near @a3, .sv_dot
			invoke buf_append_cstr
			s_pos = r0

			a0 = s_buf
			a1 = s_pos
			a2 = 380
			a3 = mem64[s_req + 16]
			invoke buf_append_u64
		end
		ret
	end
.sv_pfx:   byte "module '", 0
.sv_nover: byte "' declares no 'module_version', but import requires ^", 0
.sv_ver:   byte "' version ", 0
.sv_unsat: byte " does not satisfy required ^", 0
.sv_dot:   byte ".", 0

align 4
read_stdin_chunk:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end
