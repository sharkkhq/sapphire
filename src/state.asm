// src/state.asm — 0-byte Layer-0 Compiler Constants, Enums, Structs & State Layout
// Single source of truth for both platform roots, through src/state_aliases.asm and src/driver.asm.

// ---- Toolchain Version Constants (matches root version.toml) ----
SAPPHIRE_VER_MAJOR = 2
SAPPHIRE_VER_MINOR = 2
SAPPHIRE_VER_PATCH = 0
STDLIB_VER_MAJOR = 1
STDLIB_VER_MINOR = 1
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
ABI_WIN32_X86  = 7
ABI_SYSV_X86   = 8
ABI_COUNT = ABI_SYSV_X86

OBJ_ELF = 1
OBJ_COFF = 2
OBJ_MACHO = 3

// One record per target in abi_profiles.hydro. Strings and role maps are
// relative to the record, so this table also works in a PIC EXE1 compiler.
struct AbiProfile
	name: u64
	arch: u64
	object_format: u64
	word: u64
	long_size: u64
	stack_align: u64
	wide_align: u64
	shadow: u64
	red_zone: u64
	int_args: u64
	fp_args: u64
	volatile_gp: u64
	saved_gp: u64
	volatile_vec: u64
	saved_vec: u64
	syscall_mask: u64
	roles: u64
	sret_pop: u64
end
assert AbiProfile.SIZE == 144

struct AbiRoles
	arguments: u8[8]
	saved: u8[10]
	returns: u8[2]
	temporaries: u8[2]
	fp_saved_first: u8
	fp_saved_count: u8
	fp_returns: u8
	default_pin: u8
	pin_count: u8
end
assert AbiRoles.SIZE == 27

AP_NAME = AbiProfile.name
AP_ARCH = AbiProfile.arch
AP_OBJECT = AbiProfile.object_format
AP_WORD = AbiProfile.word
AP_LONG = AbiProfile.long_size
AP_STACK_ALIGN = AbiProfile.stack_align
AP_WIDE_ALIGN = AbiProfile.wide_align
AP_SHADOW = AbiProfile.shadow
AP_RED_ZONE = AbiProfile.red_zone
AP_INT_ARGS = AbiProfile.int_args
AP_FP_ARGS = AbiProfile.fp_args
AP_VOLATILE_GP = AbiProfile.volatile_gp
AP_SAVED_GP = AbiProfile.saved_gp
AP_VOLATILE_VEC = AbiProfile.volatile_vec
AP_SAVED_VEC = AbiProfile.saved_vec
AP_SYSCALL_MASK = AbiProfile.syscall_mask
AP_ROLES = AbiProfile.roles
AP_SRET_POP = AbiProfile.sret_pop
AP_SIZE = AbiProfile.SIZE
AR_ARGUMENTS = AbiRoles.arguments
AR_SAVED = AbiRoles.saved
AR_RETURNS = AbiRoles.returns
AR_TEMPORARIES = AbiRoles.temporaries
AR_FP_SAVED_FIRST = AbiRoles.fp_saved_first
AR_FP_SAVED_COUNT = AbiRoles.fp_saved_count
AR_FP_RETURNS = AbiRoles.fp_returns
AR_DEFAULT_PIN = AbiRoles.default_pin
AR_PIN_COUNT = AbiRoles.pin_count
AR_SIZE = AbiRoles.SIZE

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
FMT_OBJECT    = 1
FMT_EXE       = 2

// ---- Optimization Levels (`--opt`) & NOP Alignment Sentinel ----
OPT_LVL_NONE   = 0
OPT_LVL_SAFE   = 1
OPT_LVL_MAX    = 2
ALIGN_FILL_NOP = 0x100

// ---- Relocation Operators (for --emit obj) ----
RELOC_OP_NONE       = 0
RELOC_OP_LO12       = 1
RELOC_OP_GOT        = 2
RELOC_OP_GOT_LO12   = 3
RELOC_OP_TPREL_HI12 = 4
RELOC_OP_TPREL_LO12 = 5
RELOC_OP_GOTPCREL   = 6
RELOC_OP_PLT        = 7
RELOC_OP_TPOFF      = 8
RELOC_OP_GOTPC      = 9
RELOC_OP_GOTOFF     = 10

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
CT_FLG_HAS_ARGS   = 64
CT_FLG_IAT        = 128
CT_FLG_INTERNAL   = 256
CT_FLG_CALLS_NONE    = 512
CT_FLG_ALLOCS_NONE   = 1024
CT_FLG_SYSCALLS_NONE = 2048
CT_FLG_HAS_SPILLS    = 4096
CT_FLG_TRUSTED       = 8192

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
SLAB_HDR_SIZE   = 24                // 24-byte slab header: (next_slab, slab_size, previous_slab)
OUT_INIT_CAP    = 512 * 1024        // 512 KiB initial output buffer (dedicated mmap, doubles on demand)

// ---- Package Manifest & Link Plan Records ----
// PkgManifest (72 bytes): one per declaring sapphire.toml scope (root or package dir)
struct PkgManifest
	dir:           u64
	manifest_path: u64
	sapphire_rel:  u64
	hydro_rel:     u64
	parent:        i64
	state:         u64
	first_binding: u64
	binding_limit: u64
	entry_rel:     u64
end
assert PkgManifest.SIZE == 72
PM_DIR      = PkgManifest.dir
PM_PATH     = PkgManifest.manifest_path
PM_SAPPHIRE = PkgManifest.sapphire_rel
PM_HYDRO    = PkgManifest.hydro_rel
PM_PARENT   = PkgManifest.parent
PM_STATE    = PkgManifest.state
PM_FIRST    = PkgManifest.first_binding
PM_LIMIT    = PkgManifest.binding_limit
PM_ENTRY    = PkgManifest.entry_rel
PM_SIZE     = PkgManifest.SIZE

// LinkRoot (48 bytes): one entry-symbol root of a link plan
struct LinkRoot
	mod_idx:      u64
	sym_name:     u64
	file:         u64
	line:         u64
	resolved_sym: i64
	seq:          u64
end
assert LinkRoot.SIZE == 48
LR_MOD      = LinkRoot.mod_idx
LR_NAME     = LinkRoot.sym_name
LR_FILE     = LinkRoot.file
LR_LINE     = LinkRoot.line
LR_SYM      = LinkRoot.resolved_sym
LR_SEQ      = LinkRoot.seq
LR_SIZE     = LinkRoot.SIZE

// LinkItem (112 bytes): one planned region and its first inclusion edge
struct LinkItem
	rid:       u64
	mod_idx:   u64
	parent:    i64
	root_idx:  u64
	ref_file:  u64
	ref_line:  u64
	ref_sym:   u64
	from_sym:  u64
	dup_hits:  u64
	class:     u64
	explicit:  u64
	emitted:   u64
	seq:       u64
	_pad:      u64
end
assert LinkItem.SIZE == 112
LI_RID      = LinkItem.rid
LI_MOD      = LinkItem.mod_idx
LI_PARENT   = LinkItem.parent
LI_ROOT     = LinkItem.root_idx
LI_REF_FILE = LinkItem.ref_file
LI_REF_LINE = LinkItem.ref_line
LI_REF_SYM  = LinkItem.ref_sym
LI_FROM_SYM = LinkItem.from_sym
LI_DUP      = LinkItem.dup_hits
LI_CLASS    = LinkItem.class
LI_EXPLICIT = LinkItem.explicit
LI_EMITTED  = LinkItem.emitted
LI_SEQ      = LinkItem.seq
LI_SIZE     = LinkItem.SIZE

// LinkPlan (96 bytes): named image plan created by `link <root> as <name>`
struct LinkPlan
	name:         u64
	file:         u64
	line:         u64
	built:        u64
	failed:       u64
	roots:        u64
	root_len:     u64
	root_cap:     u64
	items:        u64
	item_len:     u64
	item_cap:     u64
	path_scratch: u64
end
assert LinkPlan.SIZE == 96
LP_NAME    = LinkPlan.name
LP_FILE    = LinkPlan.file
LP_LINE    = LinkPlan.line
LP_BUILT   = LinkPlan.built
LP_FAILED  = LinkPlan.failed
LP_ROOTS   = LinkPlan.roots
LP_ROOT_LEN = LinkPlan.root_len
LP_ROOT_CAP = LinkPlan.root_cap
LP_ITEMS   = LinkPlan.items
LP_ITEM_LEN = LinkPlan.item_len
LP_ITEM_CAP = LinkPlan.item_cap
LP_CHAIN   = LinkPlan.path_scratch
LP_SIZE    = LinkPlan.SIZE

// link plan section classes (LinkItem.class)
LINK_CLS_TEXT   = 1
LINK_CLS_RODATA = 2
LINK_CLS_DATA   = 3
LINK_CLS_BSS    = 4

// package manifest states
PM_ST_NEW     = 0
PM_ST_LOADING = 1
PM_ST_LOADED  = 2

// ---- Global State Struct (pinned by the platform spine) ----
// Preserve this declaration order: ST_* and the sub-domain views are binary ABI.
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
	pkg_manifests:   u64
	pkg_manifest_len: u64
	pkg_manifest_cap: u64
	cur_pkg_manifest: u64
	cur_import_line: u64
	link_plans:      u64
	link_len:        u64
	link_cap:        u64
	link_report_path: u64
	proj_default:    u64
	retired_hydro_tool: u64 // Preserve State offsets for embedded clients.
	tools_unown:     u64
	proj_manifest:   u64
	cache_dir:       u64
	cache_flags:     u64
	jobs:            u64
	opt_facts:       u64
	opt_skipped:     u64
	cache_status:    u64
	cache_rebuilt_fns: u64
	cache_reused_fns:  u64
	cache_reproved:    u64
	cache_proof_hits:  u64
	cache_miss_reason: u64
	mod_ifaces:        u64
	mod_iface_len:     u64
	mod_iface_cap:     u64
	hydro_lower_mode:  u64
	gen_asm_bytes:     u64
	gen_parse_entries: u64
	handwritten_parse_entries: u64
	direct_hydro_mods: u64
	cur_src_origin:    u64
	lower_stats_flags: u64
	ir_plans:          u64
	ir_plan_len:       u64
	ir_plan_cap:       u64
	cross_check_solver: u64
	emit_vapor_path:   u64
	solver_budget:     u64
	solver_id:         u64
	cache_lowered_fns: u64
	cache_encoded_fns: u64
	cache_relinked_fns: u64
	cache_img_hit:     u64
	cache_frag_hits:   u64
	cache_frag_misses: u64
	cache_fn_log:      u64
	cache_fn_log_len:  u64
	cache_fn_log_cap:  u64
	neg_probes:        u64
	neg_probe_len:     u64
	neg_probe_cap:     u64
	frag_caps:         u64
	frag_cap_len:      u64
	frag_cap_cap:      u64
	par_fn_workers:    u64
	cache_report_path: u64
	hydro_iface:       u64   // Hydro module interface cache of this compilation (interop.reset_interface_cache)
	parallel_lowered_fns: u64 // worker plans consumed by the parent
	opt_disable_mask:  u64   // --opt-disable <pass> bitmask of OPTSKIP_*
	opt_only_mask:     u64   // --opt-only <pass> bitmask of OPTSKIP_* (0 = all allowed)
	opt_stats_flags:   u64   // bit 0 = --opt-stats summary to stderr
	opt_stats_ptr:     u64   // OptStats* allocated lazily when opt_stats_flags != 0
end
assert State.SIZE == 2256
assert (State.SIZE & 7) == 0
assert State.lex_scratch1_cap + 8 == State.lex_scratch + 32

// ---- State Sub-Domains (offset views, not copies) ----
// State is a single pinned allocation. These structs project selected, discontiguous
// fields at their original State-relative offsets; the gaps are explicit and never
// accessed by a view. Use them with a State* (not a separate allocation). Fields
// outside a view remain in State; append new fields to State and extend a view only
// when needed. The aliases below preserve the historical flat ST_* ABI.
//
// ModuleInputView: module source/identity and import configuration; source records
// are immutable after ingestion, while their table lengths/indexes are mutable.
// FnWorkspaceView: per-function parsing/evaluation, contracts and IR workspaces;
// reset or replace these between functions, never treat them as module inputs.
// HostServiceView: output/diagnostics, process configuration and capability-backed
// services. The freestanding compiler core never calls host primitives directly.

struct ModuleInputView
	_gap0: u8[80]
	mods: u64
	mod_len: u64
	mod_cap: u64
	_gap3: u8[88]
	cur_file: u64
	cur_mod: u64
	_gap5: u8[80]
	inc_dirs: u64
	inc_len: u64
	_gap7: u8[376]
	inc_logical: u64
	_gap8: u8[488]
	embed_src: u64
	incbins: u64
	incbin_len: u64
	incbin_cap: u64
	_gap12: u8[560]
	cur_pkg_manifest: u64
	cur_import_line: u64
	_gap14: u8[152]
	mod_ifaces: u64
	mod_iface_len: u64
	mod_iface_cap: u64
	_gap17: u8[32]
	direct_hydro_mods: u64
	cur_src_origin: u64
end
assert ModuleInputView.mods == State.mods
assert ModuleInputView.mod_len == State.mod_len
assert ModuleInputView.mod_cap == State.mod_cap
assert ModuleInputView.cur_file == State.cur_file
assert ModuleInputView.cur_mod == State.cur_mod
assert ModuleInputView.inc_dirs == State.inc_dirs
assert ModuleInputView.inc_len == State.inc_len
assert ModuleInputView.inc_logical == State.inc_logical
assert ModuleInputView.embed_src == State.embed_src
assert ModuleInputView.incbins == State.incbins
assert ModuleInputView.incbin_len == State.incbin_len
assert ModuleInputView.incbin_cap == State.incbin_cap
assert ModuleInputView.cur_pkg_manifest == State.cur_pkg_manifest
assert ModuleInputView.cur_import_line == State.cur_import_line
assert ModuleInputView.mod_ifaces == State.mod_ifaces
assert ModuleInputView.mod_iface_len == State.mod_iface_len
assert ModuleInputView.mod_iface_cap == State.mod_iface_cap
assert ModuleInputView.direct_hydro_mods == State.direct_hydro_mods
assert ModuleInputView.cur_src_origin == State.cur_src_origin

struct FnWorkspaceView
	_gap0: u8[208]
	cur_scope: u64
	cur_dollar: u64
	_gap2: u8[144]
	dollar_inv: u64
	_gap3: u8[32]
	act_frame: u64
	eval_frame: u64
	next_frame: u64
	frame_consts: u64
	frame_const_len: u64
	frame_const_cap: u64
	_gap9: u8[32]
	ev_rsym: u64
	ev_rreg: u64
	ev_radd: u64
	ev_rop: u64
	cur_stmt_off: u64
	contracts: u64
	contract_len: u64
	_gap16: u8[400]
	pins: u64
	pin_len: u64
	_gap18: u8[48]
	eval_gen: u64
	_gap19: u8[64]
	al_clobs: u64
	al_clob_len: u64
	_gap21: u8[184]
	contract_cap: u64
	_gap22: u8[8]
	contract_steps: u64
	_gap23: u8[712]
	ir_plans: u64
	ir_plan_len: u64
	ir_plan_cap: u64
	_gap26: u8[104]
	neg_probes: u64
	neg_probe_len: u64
	neg_probe_cap: u64
	frag_caps: u64
	frag_cap_len: u64
	frag_cap_cap: u64
	par_fn_workers: u64
end
assert FnWorkspaceView.cur_scope == State.cur_scope
assert FnWorkspaceView.cur_dollar == State.cur_dollar
assert FnWorkspaceView.dollar_inv == State.dollar_inv
assert FnWorkspaceView.act_frame == State.act_frame
assert FnWorkspaceView.eval_frame == State.eval_frame
assert FnWorkspaceView.next_frame == State.next_frame
assert FnWorkspaceView.frame_consts == State.frame_consts
assert FnWorkspaceView.frame_const_len == State.frame_const_len
assert FnWorkspaceView.frame_const_cap == State.frame_const_cap
assert FnWorkspaceView.ev_rsym == State.ev_rsym
assert FnWorkspaceView.ev_rreg == State.ev_rreg
assert FnWorkspaceView.ev_radd == State.ev_radd
assert FnWorkspaceView.ev_rop == State.ev_rop
assert FnWorkspaceView.cur_stmt_off == State.cur_stmt_off
assert FnWorkspaceView.contracts == State.contracts
assert FnWorkspaceView.contract_len == State.contract_len
assert FnWorkspaceView.pins == State.pins
assert FnWorkspaceView.pin_len == State.pin_len
assert FnWorkspaceView.eval_gen == State.eval_gen
assert FnWorkspaceView.al_clobs == State.al_clobs
assert FnWorkspaceView.al_clob_len == State.al_clob_len
assert FnWorkspaceView.contract_cap == State.contract_cap
assert FnWorkspaceView.contract_steps == State.contract_steps
assert FnWorkspaceView.ir_plans == State.ir_plans
assert FnWorkspaceView.ir_plan_len == State.ir_plan_len
assert FnWorkspaceView.ir_plan_cap == State.ir_plan_cap
assert FnWorkspaceView.neg_probes == State.neg_probes
assert FnWorkspaceView.neg_probe_len == State.neg_probe_len
assert FnWorkspaceView.neg_probe_cap == State.neg_probe_cap
assert FnWorkspaceView.frag_caps == State.frag_caps
assert FnWorkspaceView.frag_cap_len == State.frag_cap_len
assert FnWorkspaceView.frag_cap_cap == State.frag_cap_cap
assert FnWorkspaceView.par_fn_workers == State.par_fn_workers

struct HostServiceView
	_gap0: u8[48]
	err_count: u64
	out_buf: u64
	out_len: u64
	out_cap: u64
	_gap4: u8[104]
	tmp_buf: u64
	_gap5: u8[200]
	map_path: u64
	list_path: u64
	_gap7: u8[184]
	diag_quiet: u64
	_gap8: u8[312]
	dep_path: u64
	dep_list: u64
	dep_len: u64
	dep_cap: u64
	_gap12: u8[72]
	proj_root: u64
	config_path: u64
	std_dir: u64
	_gap15: u8[64]
	out_mmap: u64
	cwd_cache: u64
	_gap17: u8[256]
	stdin_buf: u64
	stdin_len: u64
	_gap19: u8[24]
	base_dir: u64
	_gap20: u8[24]
	last_err_file: u64
	last_err_line: u64
	last_err_msg: u64
	_gap23: u8[376]
	cache_dir: u64
	cache_flags: u64
	jobs: u64
	_gap26: u8[168]
	cross_check_solver: u64
	emit_vapor_path: u64
	solver_budget: u64
	solver_id: u64
	_gap30: u8[128]
	cache_report_path: u64
end
assert HostServiceView.err_count == State.err_count
assert HostServiceView.out_buf == State.out_buf
assert HostServiceView.out_len == State.out_len
assert HostServiceView.out_cap == State.out_cap
assert HostServiceView.tmp_buf == State.tmp_buf
assert HostServiceView.map_path == State.map_path
assert HostServiceView.list_path == State.list_path
assert HostServiceView.diag_quiet == State.diag_quiet
assert HostServiceView.dep_path == State.dep_path
assert HostServiceView.dep_list == State.dep_list
assert HostServiceView.dep_len == State.dep_len
assert HostServiceView.dep_cap == State.dep_cap
assert HostServiceView.proj_root == State.proj_root
assert HostServiceView.config_path == State.config_path
assert HostServiceView.std_dir == State.std_dir
assert HostServiceView.out_mmap == State.out_mmap
assert HostServiceView.cwd_cache == State.cwd_cache
assert HostServiceView.stdin_buf == State.stdin_buf
assert HostServiceView.stdin_len == State.stdin_len
assert HostServiceView.base_dir == State.base_dir
assert HostServiceView.last_err_file == State.last_err_file
assert HostServiceView.last_err_line == State.last_err_line
assert HostServiceView.last_err_msg == State.last_err_msg
assert HostServiceView.cache_dir == State.cache_dir
assert HostServiceView.cache_flags == State.cache_flags
assert HostServiceView.jobs == State.jobs
assert HostServiceView.cross_check_solver == State.cross_check_solver
assert HostServiceView.emit_vapor_path == State.emit_vapor_path
assert HostServiceView.solver_budget == State.solver_budget
assert HostServiceView.solver_id == State.solver_id
assert HostServiceView.cache_report_path == State.cache_report_path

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
ST_PKG_MANIFESTS   = State.pkg_manifests
ST_PKG_MANIFEST_LEN = State.pkg_manifest_len
ST_PKG_MANIFEST_CAP = State.pkg_manifest_cap
ST_CUR_PKG_MANIFEST = State.cur_pkg_manifest
ST_CUR_IMPORT_LINE = State.cur_import_line
ST_LINK_PLANS      = State.link_plans
ST_LINK_LEN        = State.link_len
ST_LINK_CAP        = State.link_cap
ST_LINK_REPORT_PATH = State.link_report_path
ST_PROJ_DEFAULT    = State.proj_default
ST_TOOLS_UNOWN     = State.tools_unown
ST_PROJ_MANIFEST   = State.proj_manifest
ST_CACHE_DIR       = State.cache_dir
ST_CACHE_FLAGS     = State.cache_flags
ST_JOBS            = State.jobs
ST_OPT_FACTS       = State.opt_facts
ST_OPT_SKIPPED     = State.opt_skipped
ST_CACHE_STATUS    = State.cache_status
ST_CACHE_REBUILT_FNS = State.cache_rebuilt_fns
ST_CACHE_REUSED_FNS  = State.cache_reused_fns
ST_CACHE_REPROVED    = State.cache_reproved
ST_CACHE_PROOF_HITS  = State.cache_proof_hits
ST_CACHE_MISS_REASON = State.cache_miss_reason
ST_MOD_IFACES        = State.mod_ifaces
ST_MOD_IFACE_LEN     = State.mod_iface_len
ST_MOD_IFACE_CAP     = State.mod_iface_cap
ST_HYDRO_LOWER_MODE  = State.hydro_lower_mode
ST_GEN_ASM_BYTES     = State.gen_asm_bytes
ST_GEN_PARSE_ENTRIES = State.gen_parse_entries
ST_HANDWRITTEN_PARSE_ENTRIES = State.handwritten_parse_entries
ST_DIRECT_HYDRO_MODS = State.direct_hydro_mods
ST_HYDRO_IFACE = State.hydro_iface
ST_CUR_SRC_ORIGIN    = State.cur_src_origin
ST_LOWER_STATS_FLAGS = State.lower_stats_flags
ST_IR_PLANS          = State.ir_plans
ST_IR_PLAN_LEN       = State.ir_plan_len
ST_IR_PLAN_CAP       = State.ir_plan_cap
ST_CROSS_CHECK       = State.cross_check_solver
ST_EMIT_VAPOR        = State.emit_vapor_path
ST_SOLVER_BUDGET     = State.solver_budget
ST_SOLVER_ID         = State.solver_id
ST_CACHE_LOWERED_FNS = State.cache_lowered_fns
ST_CACHE_ENCODED_FNS = State.cache_encoded_fns
ST_CACHE_RELINKED_FNS = State.cache_relinked_fns
ST_CACHE_IMG_HIT     = State.cache_img_hit
ST_CACHE_FRAG_HITS   = State.cache_frag_hits
ST_CACHE_FRAG_MISSES = State.cache_frag_misses
ST_CACHE_FN_LOG      = State.cache_fn_log
ST_CACHE_FN_LOG_LEN  = State.cache_fn_log_len
ST_CACHE_FN_LOG_CAP  = State.cache_fn_log_cap
ST_NEG_PROBES        = State.neg_probes
ST_NEG_PROBE_LEN     = State.neg_probe_len
ST_NEG_PROBE_CAP     = State.neg_probe_cap
ST_FRAG_CAPS         = State.frag_caps
ST_FRAG_CAP_LEN      = State.frag_cap_len
ST_FRAG_CAP_CAP      = State.frag_cap_cap
ST_PAR_FN_WORKERS    = State.par_fn_workers
ST_PARALLEL_LOWERED_FNS = State.parallel_lowered_fns
ST_CACHE_REPORT_PATH = State.cache_report_path
ST_OPT_DISABLE_MASK  = State.opt_disable_mask
ST_OPT_ONLY_MASK     = State.opt_only_mask
ST_OPT_STATS_FLAGS   = State.opt_stats_flags
ST_OPT_STATS_PTR     = State.opt_stats_ptr
ST_SIZE            = State.SIZE

// Source origin kinds (ST_CUR_SRC_ORIGIN)
SRC_ORIGIN_HANDWRITTEN  = 0
SRC_ORIGIN_GENERATED    = 1
SRC_ORIGIN_DIRECT_TYPED = 2

// Hydro lowering modes (ST_HYDRO_LOWER_MODE)
HYDRO_LOWER_DIRECT        = 0
HYDRO_LOWER_DIRECT_STRICT = 2

// Cache flags (ST_CACHE_FLAGS)
CACHEF_DISABLED         = 1
CACHEF_FORCE_ALL_PASSES = 2
CACHEF_EXPLAIN          = 4
CACHEF_SCHED_REVERSE    = 8
CACHEF_NO_IMG_CACHE     = 16
CACHEF_REPORT           = 32
CACHEF_NO_HYDRO_IFACE   = 64     // SAPPHIRE_NO_HYDRO_IFACE=1: load Hydro imports per workspace (differential checks)

// Optimizer stream facts (ST_OPT_FACTS)
OPTF_HAS_SUGAR     = 1
OPTF_HAS_CALLS     = 2
OPTF_HAS_BRANCHES  = 4
OPTF_HAS_HIGH_REGS = 8
OPTF_HAS_LOOPS     = 16
OPTF_HAS_STACK_MEM = 32

// Optimizer skipped passes (ST_OPT_SKIPPED / ST_OPT_DISABLE_MASK / ST_OPT_ONLY_MASK)
OPTSKIP_INLINE          = 1
OPTSKIP_PEEPHOLE        = 2
OPTSKIP_BRANCH_INV      = 4
OPTSKIP_JUMP_THREAD     = 8
OPTSKIP_LOWREG          = 16
OPTSKIP_CFG             = 32
OPTSKIP_MACHINE_REWRITE = 64
OPTSKIP_LOOP_ROT        = 128
OPTSKIP_LOOP_ALIGN      = 256
OPTSKIP_CMOV            = 512
OPTSKIP_CFG_FOLD        = 1024

struct OptStats
	streams:          u64
	cfg_rebuilds:     u64
	iters:            u64
	rewrite_applied:  u64
	inline_applied:   u64
	inline_rej_size:  u64
	inline_rej_other: u64
	peephole_applied: u64
	branch_inv_applied: u64
	jump_thread_applied: u64
	lowreg_applied:   u64
	loop_rot_applied: u64
	loop_align_applied: u64
	cmov_applied:     u64
	cfg_fold_applied: u64
	reserved:         u64
end
assert OptStats.SIZE == 128
OS_STREAMS          = OptStats.streams
OS_CFG_REBUILDS     = OptStats.cfg_rebuilds
OS_ITERS            = OptStats.iters
OS_REWRITE          = OptStats.rewrite_applied
OS_INLINE           = OptStats.inline_applied
OS_INLINE_REJ_SIZE  = OptStats.inline_rej_size
OS_INLINE_REJ_OTHER = OptStats.inline_rej_other
OS_PEEPHOLE         = OptStats.peephole_applied
OS_BRANCH_INV       = OptStats.branch_inv_applied
OS_JUMP_THREAD      = OptStats.jump_thread_applied
OS_LOWREG           = OptStats.lowreg_applied
OS_LOOP_ROT         = OptStats.loop_rot_applied
OS_LOOP_ALIGN       = OptStats.loop_align_applied
OS_CMOV             = OptStats.cmov_applied
OS_CFG_FOLD         = OptStats.cfg_fold_applied
OS_SIZE             = OptStats.SIZE

// Cache status codes (ST_CACHE_STATUS)
CSTAT_NONE          = 0
CSTAT_HIT           = 1
CSTAT_MISS_ABSENT   = 2
CSTAT_MISS_INPUT    = 3
CSTAT_MISS_TARGET   = 4
CSTAT_MISS_CORRUPT  = 5
CSTAT_DISABLED      = 6
CSTAT_PARTIAL_RELOC = 7
CSTAT_FRAG_HIT      = 8

// Relocatable function fragment fixup kinds (FragFixup.kind)
FIX_NONE         = 0
FIX_X64_REL32    = 1
FIX_X64_RIP32    = 2
FIX_X64_ABS64    = 3
FIX_A64_BL26     = 4
FIX_A64_B26      = 5
FIX_A64_COND19   = 6
FIX_A64_ADRP21   = 7
FIX_A64_ADD_LO12 = 8
FIX_A64_ADR21    = 9
FIX_A64_LDR19    = 10
FIX_DATA_ABS64   = 11

// Incremental per-function event actions (CacheFnEvent.action)
CFN_ACT_REUSED    = 1
CFN_ACT_LOWERED   = 2
CFN_ACT_RELINKED  = 3
CFN_ACT_REPROVED  = 4
CFN_ACT_PROOF_HIT = 5

struct FragFixup, layout=c
	off:      u32
	kind:     u16
	flags:    u16
	addend:   i64
	sym_mod:  u64
	sym_name: u64
end
assert FragFixup.SIZE == 32

struct FragSrcMap, layout=c
	rel_start: u32
	rel_end:   u32
	line:      u64
	file:      u64
end
assert FragSrcMap.SIZE == 24

struct LoadedFrag, layout=c
	code_ptr:     u64
	code_len:     u64
	fixups:       u64
	fixup_len:    u64
	smaps:        u64
	smap_len:     u64
	align_pow2:   u64
	align_fill:   u64
	sym_name:     u64
	mod_idx:      u64
	stmt_count:   u64
	cost_stack:   u64
	cost_spills:  u64
	cost_calls:   u64
	cost_flags:   u64
	proof_status: u64
end
assert LoadedFrag.SIZE == 128

struct FragCapture, layout=c
	sym_name:   u64
	mod_idx:    u64
	fn_sym_idx: u64
	start_stmt: u64
	end_stmt:   u64
	plan_idx:   u64
	align_pow2: u64
	align_fill: u64
	cacheable:  u64
	reason:     u64
	iface_hash: u8[32]
	impl_hash:  u8[32]
	proof_hash: u8[32]
	frag_key:   u8[32]
end
assert FragCapture.SIZE == 208

struct CacheFnEvent, layout=c
	sym_name: u64
	mod_idx:  u64
	action:   u64
	reason:   u64
end
assert CacheFnEvent.SIZE == 32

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
	stack_args: u64
	spills_max: u64
end
assert ContractDecl.SIZE == 120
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
CT_STACK_ARGS = ContractDecl.stack_args
CT_SPILLS_MAX = ContractDecl.spills_max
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
PA_INVARIANT  = 1
PA_ASSERT     = 2
PA_ASSUME     = 3
PA_DECREASES  = 4
PA_SECRET     = 5
PA_SECRET_MEM = 6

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
PROVEF_EQUIV            = 1
PROVEF_CHECK_MEM        = 2
PROVEF_CHECK_ARITH      = 4
PROVEF_CHECK_CT         = 8
PROVEF_TRANS_VAL        = 16
PROVEF_PROFILE_VERIFIED = 32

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
	link_start:  u64
	link_end:    u64
	link_emits:  u64
	gc_owner:    u64  // outer flat region index + 1 for nested emits
	import_table: u64 // PE loader writes one slot per import lookup entry
end
assert RegRec.SIZE == 272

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
RG_LINK_START = RegRec.link_start
RG_LINK_END = RegRec.link_end
RG_LINK_EMITS = RegRec.link_emits
RG_GC_OWNER = RegRec.gc_owner
RG_IMPORT_TABLE = RegRec.import_table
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
	kind: u32
	op:   u32
	line: u64
	// Literals and private symbol IDs never have child pointers.
	a:    u64
	b:    u64
	file: u64
end
assert Expr.SIZE == 40

EX_KIND = Expr.kind
EX_LINE = Expr.line
EX_LO   = Expr.a
EX_HI   = Expr.b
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
// Module.flags packs MODF_UNIT (bit 0), MODF_HAS_VER (bit 1), and SemVer u16s:
// bits 16..31 = ver_major, bits 32..47 = ver_minor, bits 48..63 = ver_patch.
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
// EXTERN symbols have no constant cache. Store stdcall argument bytes + 1
// here (zero means no stdcall decoration), keeping the hot symbol stride.
SM_STDCALL   = Symbol.cache_hi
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
	FRAG
end
assert StmtKind.COUNT == 10

STMT_LABEL    = StmtKind.LABEL
STMT_ANCHOR   = StmtKind.ANCHOR
STMT_DATA     = StmtKind.DATA
STMT_FILL     = StmtKind.FILL
STMT_ALIGN    = StmtKind.ALIGN
STMT_PADTO    = StmtKind.PADTO
STMT_RESERVE  = StmtKind.RESERVE
STMT_INSN     = StmtKind.INSN
STMT_EMIT_REG = StmtKind.EMIT_REG
STMT_FRAG     = StmtKind.FRAG

struct Stmt
	kind:     u32
	bits:     u16
	sugar:    u16
	file:     u64
	line:     u64
	mod_id:   u64
	scope:    u64
	offset:   u64
	size_b:   u64
	arg1:     u64
	arg2:     u64
	arg3:     u64
	src_reg:  u64
	frame_id: i32
	exp_id:   u32
	mech_call: u64
	flags:    u64
end
assert Stmt.SIZE == 112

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
SN_FLAGS    = Stmt.flags
SN_SIZE     = Stmt.SIZE

// Stmt.flags bits
SNF_RDX_SCOPE = 1        // inside portable `do ... end` on x86-64 (legacy name)
SNF_ALIAS_REFS_SHIFT = 16
SNF_ALIAS_FIRST_SHIFT = 32
SNF_ABI_GUARDED = 1 << 13
SNF_TYPED_CALL = 1 << 12 // indirect call: arg3 is its checked callback contract
SNF_JUMP_TABLE = 1 << 14 // indirect branch: arg3 is the private table symbol index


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


// x86 layout retry plan: one record per statement whose size or padding can
// change after pass 0, with the fixed bytes between it and the previous record.
struct LayoutSpan, layout=c
	stmt: u32
	gap:  u32
end
assert LayoutSpan.SIZE == 8

// x86 short branch awaiting a reach check; `label` is a private label index
// plus one for raw two-byte branches, otherwise zero.
struct RelaxBranch, layout=c
	stmt:  u32
	label: u32
end
assert RelaxBranch.SIZE == 8
