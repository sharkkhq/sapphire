// Sapphire Assembly Toolchain (Self-Hosting Linux ELF64 / macOS Mach-O ARM64)
// Supports x86 (16/32/64-bit) and AArch64 following bare-metal-assembly.md

if_abi darwin_a64
	org 0x100000000
else
	org 0x400000
end
include once "spine.asm"

if_abi darwin_a64
	import "std/abi/darwin.asm" as dsys
else
	import "std/abi/linux.asm" as lsys
end
import "std/gpu/shader_ir.asm" as shir
import "std/gpu/adreno/ir3.asm" as gpu_ir3
import "std/gpu/adreno/ir3_v2.asm" as gpu_ir3_2
import "std/gpu/spirv.asm" as gpu_spv
import "std/gpu/spirv_v2.asm" as gpu_spv2
import "std/gpu/amd/rdna.asm" as gpu_rdna
import "std/gpu/amd/rdna_v2.asm" as gpu_rdna2
import "std/gpu/apple/msl.asm" as gpu_msl
import "std/gpu/apple/msl_v2.asm" as gpu_msl2
import "std/gpu/dxil.asm" as gpu_dxil
import "std/gpu/cpu/a64_neon.asm" as gpu_cpu_neon
import "std/gpu/cpu/x64_sse2.asm" as gpu_cpu_sse2
import "std/gpu/cpu/x64_avx2.asm" as gpu_cpu_avx2
import "std/gpu/intel/eu.asm" as gpu_eu
import "std/gpu/intel/eu_v2.asm" as gpu_eu2
import "std/gpu/nvidia/sass.asm" as gpu_sass
import "std/gpu/nvidia/sass64.asm" as gpu_sass64
import "std/crypto/blake3.asm" as blake3
import "exe/abi/exe.asm" as exe
import "exe/exe.asm" as exefmt
import "exe/signer.asm" as exe_sign
import "std/hash/crc32c.asm" as crc
import "std/crypto/fe25519.asm" as fe
import "std/crypto/sha512.asm" as s512
import "std/crypto/ed25519.asm" as ed25519
import "std/compress/lz4.asm" as lz4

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

// ---- Host OS Syscalls ----
if_abi darwin_a64
	SYS_OPENAT     = dsys.SYS_OPENAT
	SYS_CLOSE      = dsys.SYS_CLOSE
	SYS_READ       = dsys.SYS_READ
	SYS_WRITE      = dsys.SYS_WRITE
	SYS_EXIT       = dsys.SYS_EXIT
	SYS_MMAP       = dsys.SYS_MMAP
	SYS_MUNMAP     = dsys.SYS_MUNMAP
	SYS_MPROTECT   = dsys.SYS_MPROTECT
	SYS_FCNTL      = dsys.SYS_FCNTL
	SYS_GETPID     = dsys.SYS_GETPID
	SYS_PROC_INFO  = dsys.SYS_PROC_INFO
	SYS_FACCESSAT  = dsys.SYS_FACCESSAT
	SYS_GETDIRENTRIES64 = dsys.SYS_GETDIRENTRIES64

	AT_FDCWD       = dsys.AT_FDCWD
	O_RDONLY       = dsys.O_RDONLY
	O_DIRECTORY    = 0x100000
	DIRENT_DTYPE_OFF = 20
	DIRENT_NAME_OFF  = 21
	O_WRCREAT      = dsys.O_WRCREAT
	PROT_RW        = dsys.PROT_READ | dsys.PROT_WRITE
	MAP_PRIV_ANON  = dsys.MAP_PRIV_ANON
	F_GETPATH      = dsys.F_GETPATH
	PROC_INFO_CALL_PIDINFO = dsys.PROC_INFO_CALL_PIDINFO
	PROC_PIDPATHINFO       = dsys.PROC_PIDPATHINFO
else
	SYS_OPENAT     = lsys.SYS_OPENAT
	SYS_CLOSE      = lsys.SYS_CLOSE
	SYS_READ       = lsys.SYS_READ
	SYS_WRITE      = lsys.SYS_WRITE
	SYS_EXIT       = lsys.SYS_EXIT
	SYS_MMAP       = lsys.SYS_MMAP
	SYS_MUNMAP     = lsys.SYS_MUNMAP
	SYS_GETCWD     = lsys.SYS_GETCWD
	SYS_READLINKAT = lsys.SYS_READLINKAT
	SYS_FACCESSAT  = lsys.SYS_FACCESSAT
	SYS_GETDENTS64 = lsys.SYS_GETDENTS64

	AT_FDCWD       = lsys.AT_FDCWD
	O_RDONLY       = lsys.O_RDONLY
	O_DIRECTORY    = lsys.O_DIRECTORY
	DIRENT_DTYPE_OFF = 18
	DIRENT_NAME_OFF  = 19
	O_WRCREAT      = lsys.O_WRCREAT     // O_WRONLY | O_CREAT | O_TRUNC
	PROT_RW        = 3
	MAP_PRIV_ANON  = 0x22
end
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
end
assert State.SIZE == 1768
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

			if verb == cli.VERB_NONE then
				a0 = 2
				addr.near @a1, msg_bad_verb
				invoke sys.write_cstr
				a0 = 2
				invoke cli.print_usage
				goto .exit_usage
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

			if verb == cli.VERB_VERSION then
				a0 = mem64[t0 + cli.CFG_FLAGS]
				invoke run_version
				a0 := r0
				invoke sys.exit
			end
			if verb == cli.VERB_STD_MANIFEST then
				a0 = mem64[t0 + cli.CFG_FLAGS]
				invoke run_std_manifest
				a0 := r0
				invoke sys.exit
			end
			if verb == cli.VERB_SIGN then
				a0 = in_path
				a1 = out_path
				a2 = mem64[t0 + cli.CFG_KEY]
				a3 = mem64[t0 + cli.CFG_TRUST]
				invoke exe_sign_cli.run_sign
				a0 := r0
				invoke sys.exit
			end
			if verb == cli.VERB_VERIFY then
				a0 = in_path
				a1 = mem64[t0 + cli.CFG_KEY]
				a2 = mem64[t0 + cli.CFG_TRUST]
				invoke exe_sign_cli.run_verify
				a0 := r0
				invoke sys.exit
			end
			if verb == cli.VERB_INSPECT then
				a0 = in_path
				a1 = mem64[t0 + cli.CFG_FLAGS]
				invoke exe_ops.run_inspect
				a0 := r0
				invoke sys.exit
			end
			if verb == cli.VERB_STATUS then
				a0 = in_path
				a1 = mem64[t0 + cli.CFG_FLAGS]
				a2 = mem64[t0 + cli.CFG_SOURCE_ROOT]
				invoke exe_ops.run_status
				a0 := r0
				invoke sys.exit
			end
			t1 = cli.VERB_UPDATE
			if verb == t1 then
				a0 = in_path
				a1 = mem64[t0 + cli.CFG_FLAGS]
				a2 = mem64[t0 + cli.CFG_SOURCE_ROOT]
				a3 = mem64[t0 + cli.CFG_OUT_DIR]
				invoke exe_ops.run_update
				a0 := r0
				invoke sys.exit
			end
			t1 = cli.VERB_TEST
			if verb == t1 then
				a0 = t0
				invoke test_runner.run_test_cmd
				a0 := r0
				invoke sys.exit
			end
			t1 = cli.VERB_API
			if verb == t1 then
				a0 = t0
				invoke api.run_api_cmd
				a0 := r0
				invoke sys.exit
			end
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
			t1 = cli.VERB_PROJECT >> 16
			t1 <<= 16
			if verb == t1 then
				a0 = t0
				invoke serve.run_project_cmd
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
			t1 = cli.VERB_EXPORT >> 16
			t1 <<= 16
			if verb == t1 then
				a0 = t0
				addr.near @a1, classify_std_layer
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
					// Warm CWD cache (and stdin if input is '-') in base slab before snapshotting
					invoke sys.getcwd
					t0:32 = mem8[in_path]
					if t0:32 == '-' then
						t0:32 = mem8[in_path + 1]
						if t0:32 == 0 then
							a0 = in_path
							invoke sys.read_file
						end
					end
					a0 = ST_SIZE
					invoke sys.alloc
					mem64[stack + frame.snap] = r0
					// Snapshot State AFTER snap allocation (preserves CLI/TOML/cfg/CWD/stdin in base slab)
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
					// Select target[ti] and print `# target: <canonical>\n` (or ',' separator in --json mode)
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
				t0 = mem64[state + ST_ADV_FLAGS]
				movi @t1, ADVF_JSON
				t0 &= t1
				if t0 ~= 0 then
					a0 = mem64[state + ST_ABI_NAME]
					if a0 == 0 then
						t0 = mem64[state + ST_ARCH]
						if t0 == ARCH_AARCH64 then
							addr.near @a0, str_aarch64
						else
							addr.near @a0, str_x86
						end
					end
					invoke emit_json_asm_err
					a0 = 1
					addr.near @a1, msg_mat_nl
					invoke sys.write_cstr
				end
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

// ============================================================================
// Toolchain Version & Deterministic Stdlib Manifest (`version`, `std-manifest`)
// ============================================================================

LAYER_L0 = 0
LAYER_L1 = 1
LAYER_L1_SIMD = 2
LAYER_L2 = 3

struct ManifestMod
	fs_path:  u64
	log_path: u64
	major:    u64
	minor:    u64
	patch:    u64
	layer:    u64
	blake3:   u8[32]
end
assert ManifestMod.SIZE == 80

struct ManifestList
	items: u64
	count: u64
	cap:   u64
end
assert ManifestList.SIZE == 24

struct OldManMod
	path:    u64
	version: u64
	blake3:  u64
end
assert OldManMod.SIZE == 24

contract parse_toml_quoted_key
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract run_version
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract extract_asm_module_version
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract cstr_starts_with
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract slice_contains
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract slice_contains_word
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract classify_std_layer
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract ends_with_asm
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, flags
	stack_max 48
	stack_net 0
end

contract manifest_collect_dir
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract manifest_sort
	inputs    abi.arg0, abi.arg1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract bytes_eq
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract manifest_check_diff
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract run_std_manifest
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

// parse_toml_quoted_key(arg0=buf, arg1=len, arg2=key_cstr) -> ret0=arena_cstr_or_0
align 4
parse_toml_quoted_key:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_cur @ abi.s0, s_end @ abi.s1, s_key @ abi.s2, s_klen @ abi.s3, s_vs @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_cur = a0
			s_end = a0
			s_end += a1
			s_key = a2
			a0 = s_key
			invoke sys.strlen
			s_klen = r0

			.ptqk_line:
			if s_cur >=u s_end then
				r0 = 0
				goto .ptqk_ret
			end
			// Skip leading spaces/tabs
			while s_cur <u s_end do
				t0 = mem8[s_cur]
				if t0 ~= ' ' then
					if t0 ~= 9 then
						break
					end
				end
				s_cur += 1
			end
			// Check key prefix
			t0 = s_end
			t0 -= s_cur
			if t0 >=u s_klen then
				t1 = 0
				while t1 <u s_klen do
					a0 = mem8[s_cur + t1]
					a1 = mem8[s_key + t1]
					if a0 ~= a1 then
						break
					end
					t1 += 1
				end
				if t1 == s_klen then
					s_vs = s_cur
					s_vs += s_klen
					while s_vs <u s_end do
						t0 = mem8[s_vs]
						if t0 ~= ' ' then
							if t0 ~= 9 then
								break
							end
						end
						s_vs += 1
					end
					if s_vs <u s_end then
						t0 = mem8[s_vs]
						if t0 == '=' then
							s_vs += 1
							while s_vs <u s_end do
								t0 = mem8[s_vs]
								if t0 ~= ' ' then
									if t0 ~= 9 then
										break
									end
								end
								s_vs += 1
							end
							if s_vs <u s_end then
								t0 = mem8[s_vs]
								if t0 == '"' then
									s_vs += 1
									a0 = s_vs
									while a0 <u s_end do
										t0 = mem8[a0]
										if t0 == '"' then
											a1 = a0
											a1 -= s_vs
											a0 = s_vs
											invoke sys.strndup
											goto .ptqk_ret
										end
										if t0 == 10 then
											break
										end
										a0 += 1
									end
								end
							end
						end
					end
				end
			end
			// Advance to next line
			while s_cur <u s_end do
				t0 = mem8[s_cur]
				s_cur += 1
				if t0 == 10 then
					break
				end
			end
			goto .ptqk_line
			.ptqk_ret:
		end
		ret
	end

// run_version(arg0=cfg_flags) -> ret0=0
align 4
run_version:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let s_flgs @ abi.s0, s_has_h @ abi.s1, s_sver @ abi.s2, s_smerk @ abi.s3, s_tmp @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dig: u8[32]), align 16
			s_flgs = a0
			s_has_h = 0
			s_sver = 0
			s_smerk = 0

			invoke toml.discover_std

			// Compute BLAKE3-256 of executing binary
			invoke sys.readlink_exe
			if r0 ~= 0 then
				a0 := r0
				invoke sys.read_file
				if r0 ~= 0 then
					a0 := r0
					a1 := r1
					addr_stack @a2, frame.dig
					a3 = 32
					invoke blake3.hash
					s_has_h = 1
				end
			end

			// Optional std/manifest.toml lookup
			a0 = mem64[state + ST_STD_DIR]
			if a0 ~= 0 then
				addr.near @a1, s_manifest_toml_rel
				invoke sys.path_join
				a0 := r0
				invoke sys.read_file
				if r0 ~= 0 then
					s_tmp = r0
					a1 := r1
					a0 = s_tmp
					addr.near @a2, s_key_std_ver
					invoke parse_toml_quoted_key
					s_sver = r0

					a0 = mem64[state + ST_STD_DIR]
					addr.near @a1, s_manifest_toml_rel
					invoke sys.path_join
					a0 := r0
					invoke sys.read_file
					if r0 ~= 0 then
						a0 := r0
						a1 := r1
						addr.near @a2, s_key_std_merkle
						invoke parse_toml_quoted_key
						s_smerk = r0
					end
				end
			end

			t0 = 0
			mem64[state + ST_OUT_LEN] = t0

			t0 = s_flgs
			t0 &= cli.CFGF_JSON
			if t0 ~= 0 then
				addr.near @a0, s_ver_json_1
				invoke sys.out_cstr
				a0 = SAPPHIRE_VER_MAJOR
				invoke sys.out_dec
				a0 = '.'
				invoke sys.out_push_byte
				a0 = SAPPHIRE_VER_MINOR
				invoke sys.out_dec
				a0 = '.'
				invoke sys.out_push_byte
				a0 = SAPPHIRE_VER_PATCH
				invoke sys.out_dec
				addr.near @a0, s_ver_json_2
				invoke sys.out_cstr
				if s_has_h ~= 0 then
					addr_stack @a0, frame.dig
					a1 = 32
					invoke sys.out_hex_bytes
				else
					addr.near @a0, s_unknown
					invoke sys.out_cstr
				end
				addr.near @a0, s_ver_json_3
				invoke sys.out_cstr
				if s_sver ~= 0 then
					addr.near @a0, s_ver_json_sv
					invoke sys.out_cstr
					a0 = s_sver
					invoke sys.out_json_cstr
				end
				if s_smerk ~= 0 then
					addr.near @a0, s_ver_json_sm
					invoke sys.out_cstr
					a0 = s_smerk
					invoke sys.out_json_cstr
				end
				addr.near @a0, s_ver_json_end
				invoke sys.out_cstr
				goto .rv_write
			end

			t0 = s_flgs
			t0 &= cli.CFGF_TOML
			if t0 ~= 0 then
				addr.near @a0, s_ver_toml_1
				invoke sys.out_cstr
				a0 = SAPPHIRE_VER_MAJOR
				invoke sys.out_dec
				a0 = '.'
				invoke sys.out_push_byte
				a0 = SAPPHIRE_VER_MINOR
				invoke sys.out_dec
				a0 = '.'
				invoke sys.out_push_byte
				a0 = SAPPHIRE_VER_PATCH
				invoke sys.out_dec
				addr.near @a0, s_ver_toml_2
				invoke sys.out_cstr
				if s_has_h ~= 0 then
					addr_stack @a0, frame.dig
					a1 = 32
					invoke sys.out_hex_bytes
				else
					addr.near @a0, s_unknown
					invoke sys.out_cstr
				end
				addr.near @a0, s_ver_toml_3
				invoke sys.out_cstr
				if s_sver ~= 0 then
					addr.near @a0, s_ver_toml_sv
					invoke sys.out_cstr
					a0 = s_sver
					invoke sys.out_cstr
					addr.near @a0, s_q_nl
					invoke sys.out_cstr
				end
				if s_smerk ~= 0 then
					addr.near @a0, s_ver_toml_sm
					invoke sys.out_cstr
					a0 = s_smerk
					invoke sys.out_cstr
					addr.near @a0, s_q_nl
					invoke sys.out_cstr
				end
			else
				addr.near @a0, s_ver_hum_1
				invoke sys.out_cstr
				a0 = SAPPHIRE_VER_MAJOR
				invoke sys.out_dec
				a0 = '.'
				invoke sys.out_push_byte
				a0 = SAPPHIRE_VER_MINOR
				invoke sys.out_dec
				a0 = '.'
				invoke sys.out_push_byte
				a0 = SAPPHIRE_VER_PATCH
				invoke sys.out_dec
				addr.near @a0, s_ver_hum_2
				invoke sys.out_cstr
				if s_has_h ~= 0 then
					addr_stack @a0, frame.dig
					a1 = 32
					invoke sys.out_hex_bytes
				else
					addr.near @a0, s_unknown
					invoke sys.out_cstr
				end
				addr.near @a0, s_ver_hum_3
				invoke sys.out_cstr
				if s_sver ~= 0 then
					addr.near @a0, s_ver_hum_std
					invoke sys.out_cstr
					a0 = s_sver
					invoke sys.out_cstr
					if s_smerk ~= 0 then
						addr.near @a0, s_ver_hum_merk
						invoke sys.out_cstr
						a0 = s_smerk
						invoke sys.out_cstr
						a0 = ')'
						invoke sys.out_push_byte
					end
					a0 = 10
					invoke sys.out_push_byte
				end
			end

			.rv_write:
			a0 = 1
			a1 = mem64[state + ST_OUT_BUF]
			a2 = mem64[state + ST_OUT_LEN]
			invoke sys.write_fd
			r0 = 0
		end
		ret
	end

// extract_asm_module_version(arg0=buf, arg1=len, arg2=out_3xu64_ptr) -> ret0=1(ok)/0(missing)/2(invalid_or_dup)
align 4
extract_asm_module_version:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_cur @ abi.s0, s_end @ abi.s1, s_out @ abi.s2, s_found @ abi.s3, s_pi @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ds: u64, lend: u64), align 16
			s_cur = a0
			s_end = a0
			s_end += a1
			s_out = a2
			s_found = 0

			.eamv_line:
			if s_cur >=u s_end then
				r0 = s_found
				goto .eamv_ret
			end
			// Locate end of current line
			a0 = s_cur
			while a0 <u s_end do
				t0 = mem8[a0]
				if t0 == 10 then
					break
				end
				a0 += 1
			end
			mem64[stack + frame.lend] = a0

			// Skip leading spaces/tabs
			while s_cur <u a0 do
				t0 = mem8[s_cur]
				if t0 ~= ' ' then
					if t0 ~= 9 then
						break
					end
				end
				s_cur += 1
			end

			// Match "module_version" (14 bytes) followed by space or tab
			t0 = a0
			t0 -= s_cur
			if t0 >=u 15 then
				addr.near @a1, s_kw_mod_ver
				t1 = 0
				while t1 <u 14 do
					t0 = mem8[s_cur + t1]
					// ASCII tolower for case-insensitive directive match
					if t0 >=u 'A' then
						if t0 <=u 'Z' then
							t0 += 32
						end
					end
					r0 = mem8[a1 + t1]
					if t0 ~= r0 then
						break
					end
					t1 += 1
				end
				if t1 == 14 then
					t0 = mem8[s_cur + 14]
					if t0 == ' ' then
						goto .eamv_parse
					end
					if t0 == 9 then
						.eamv_parse:
						if s_found ~= 0 then
							r0 = 2
							goto .eamv_ret
						end
						s_cur += 15
						s_pi = 0
						while s_pi <u 3 do
							a0 = mem64[stack + frame.lend]
							while s_cur <u a0 do
								t0 = mem8[s_cur]
								if t0 ~= ' ' then
									if t0 ~= 9 then
										break
									end
								end
								s_cur += 1
							end
							if s_pi >u 0 then
								if s_cur >=u a0 then
									r0 = 2
									goto .eamv_ret
								end
								t0 = mem8[s_cur]
								if t0 ~= ',' then
									r0 = 2
									goto .eamv_ret
								end
								s_cur += 1
								while s_cur <u a0 do
									t0 = mem8[s_cur]
									if t0 ~= ' ' then
										if t0 ~= 9 then
											break
										end
									end
									s_cur += 1
								end
							end
							mem64[stack + frame.ds] = s_cur
							while s_cur <u a0 do
								t0 = mem8[s_cur]
								if t0 <u '0' then
									break
								end
								if t0 >u '9' then
									break
								end
								s_cur += 1
							end
							a0 = mem64[stack + frame.ds]
							a1 = s_cur
							a1 -= a0
							invoke sys.parse_u16_dec_slice
							if r1 == 0 then
								r0 = 2
								goto .eamv_ret
							end
							mem64[s_out + s_pi * 8] = r0
							s_pi += 1
						end
						// Verify trailing characters on line are whitespace, '\r', or '//' comment
						a0 = mem64[stack + frame.lend]
						while s_cur <u a0 do
							t0 = mem8[s_cur]
							if t0 == ' ' then
								s_cur += 1
								continue
							end
							if t0 == 9 then
								s_cur += 1
								continue
							end
							if t0 == 13 then
								s_cur += 1
								continue
							end
							if t0 == '/' then
								t1 = s_cur
								t1 += 1
								if t1 <u a0 then
									t0 = mem8[t1]
									if t0 == '/' then
										break
									end
								end
							end
							r0 = 2
							goto .eamv_ret
						end
						s_found = 1
					end
				end
			end

			s_cur = mem64[stack + frame.lend]
			if s_cur <u s_end then
				s_cur += 1
			end
			goto .eamv_line
			.eamv_ret:
		end
		ret
	end

// cstr_starts_with(arg0=str, arg1=prefix) -> ret0=1/0
align 4
cstr_starts_with:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		.csw_lp:
		t1 = mem8[a1]
		if t1 == 0 then
			r0 = 1
			ret
		end
		t0 = mem8[a0]
		if t0 ~= t1 then
			r0 = 0
			ret
		end
		a0 += 1
		a1 += 1
		goto .csw_lp
	end

// slice_contains(arg0=hay, arg1=hay_len, arg2=needle_cstr) -> ret0=1/0
align 4
slice_contains:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_hay @ abi.s0, s_hlen @ abi.s1, s_ndl @ abi.s2, s_nlen @ abi.s3, s_i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_hay = a0
			s_hlen = a1
			s_ndl = a2
			a0 = s_ndl
			invoke sys.strlen
			s_nlen = r0
			if s_nlen == 0 then
				r0 = 1
				goto .sc_ret
			end
			if s_nlen >u s_hlen then
				r0 = 0
				goto .sc_ret
			end
			s_i = 0
			a2 = s_hlen
			a2 -= s_nlen
			while s_i <=u a2 do
				a0 = 0
				while a0 <u s_nlen do
					a1 = s_i
					a1 += a0
					t0 = mem8[s_hay + a1]
					t1 = mem8[s_ndl + a0]
					if t0 ~= t1 then
						break
					end
					a0 += 1
				end
				if a0 == s_nlen then
					r0 = 1
					goto .sc_ret
				end
				s_i += 1
			end
			r0 = 0
			.sc_ret:
		end
		ret
	end

// slice_contains_word(arg0=hay, arg1=hay_len, arg2=word_cstr) -> ret0=1/0
align 4
slice_contains_word:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_hay @ abi.s0, s_hlen @ abi.s1, s_ndl @ abi.s2, s_nlen @ abi.s3, s_i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lim: u64), align 16
			s_hay = a0
			s_hlen = a1
			s_ndl = a2
			a0 = s_ndl
			invoke sys.strlen
			s_nlen = r0
			if s_nlen == 0 then
				r0 = 0
				goto .scw_ret
			end
			if s_nlen >u s_hlen then
				r0 = 0
				goto .scw_ret
			end
			t0 = s_hlen
			t0 -= s_nlen
			mem64[stack + frame.lim] = t0
			s_i = 0
			.scw_lp:
			t0 = mem64[stack + frame.lim]
			if s_i >u t0 then
				r0 = 0
				goto .scw_ret
			end
			a0 = 0
			while a0 <u s_nlen do
				a1 = s_i
				a1 += a0
				t0 = mem8[s_hay + a1]
				t1 = mem8[s_ndl + a0]
				if t0 ~= t1 then
					break
				end
				a0 += 1
			end
			if a0 == s_nlen then
				// Check left boundary
				if s_i >u 0 then
					t0 = s_i
					t0 -= 1
					a0 = mem8[s_hay + t0]
					invoke sys.is_ident_char
					if r0 ~= 0 then
						goto .scw_next
					end
				end
				// Check right boundary
				t0 = s_i
				t0 += s_nlen
				if t0 <u s_hlen then
					a0 = mem8[s_hay + t0]
					invoke sys.is_ident_char
					if r0 ~= 0 then
						goto .scw_next
					end
				end
				r0 = 1
				goto .scw_ret
			end
			.scw_next:
			s_i += 1
			goto .scw_lp
			.scw_ret:
		end
		ret
	end

// classify_std_layer(arg0=data, arg1=len, arg2=log_path) -> ret0=LAYER_L0..LAYER_L2
align 4
classify_std_layer:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_cur @ abi.s0, s_end @ abi.s1, s_path @ abi.s2, s_flgs @ abi.s3, s_ce @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lend: u64, qs: u64, qe: u64, tbl_p: u64), align 16
			s_cur = a0
			s_end = a0
			s_end += a1
			s_path = a2
			s_flgs = 0

			.csl_line:
			if s_cur >=u s_end then
				goto .csl_decide
			end

			// Find end of current line
			a0 = s_cur
			while a0 <u s_end do
				t0 = mem8[a0]
				if t0 == 10 then
					break
				end
				a0 += 1
			end
			mem64[stack + frame.lend] = a0

			// Skip leading spaces/tabs
			while s_cur <u a0 do
				t0 = mem8[s_cur]
				if t0 ~= ' ' then
					if t0 ~= 9 then
						break
					end
				end
				s_cur += 1
			end

			// Strip // comments outside double-quoted strings (skipping single-quoted char literals)
			a1 = s_cur
			a2 = 0
			while a1 <u a0 do
				t0 = mem8[a1]
				if a2 == 0 then
					if t0 == 39 then
						// Single-quoted char literal: skip 'x' or '\x'
						t1 = a1
						t1 += 2
						if t1 <u a0 then
							t0 = mem8[a1 + 1]
							if t0 == 92 then
								t1 += 1
							end
							if t1 <u a0 then
								t0 = mem8[t1]
								if t0 == 39 then
									a1 = t1
									a1 += 1
									continue
								end
							end
						end
					else
						if t0 == '"' then
							a2 = 1
						else
							if t0 == '/' then
								t1 = a1
								t1 += 1
								if t1 <u a0 then
									t0 = mem8[t1]
									if t0 == '/' then
										break
									end
								end
							end
						end
					end
				else
					if t0 == 92 then
						t1 = a1
						t1 += 1
						if t1 <u a0 then
							a1 += 2
							continue
						end
					end
					if t0 == '"' then
						a2 = 0
					end
				end
				a1 += 1
			end
			s_ce = a1
			if s_ce >u s_cur then
				t0 = mem8[s_ce - 1]
				if t0 == 13 then
					s_ce -= 1
				end
			end

			if s_cur >=u s_ce then
				goto .csl_next_line
			end

			// Check "shader " or "shader\t" (0-region GPU shader modules are L1, not L0)
			t0 = s_ce
			t0 -= s_cur
			if t0 >=u 7 then
				addr.near @a1, s_kw_shader
				t1 = 0
				while t1 <u 6 do
					t0 = mem8[s_cur + t1]
					a2 = mem8[a1 + t1]
					if t0 ~= a2 then
						break
					end
					t1 += 1
				end
				if t1 == 6 then
					t0 = mem8[s_cur + 6]
					if t0 == ' ' then
						s_flgs |= 1
						s_flgs |= 8
					elseif t0 == 9 then
						s_flgs |= 1
						s_flgs |= 8
					end
				end
			end

			// Check "region " or "region\t"
			t0 = s_ce
			t0 -= s_cur
			if t0 >=u 7 then
				addr.near @a1, s_kw_region
				t1 = 0
				while t1 <u 6 do
					t0 = mem8[s_cur + t1]
					a2 = mem8[a1 + t1]
					if t0 ~= a2 then
						break
					end
					t1 += 1
				end
				if t1 == 6 then
					t0 = mem8[s_cur + 6]
					if t0 == ' ' then
						goto .csl_is_reg
					end
					if t0 == 9 then
						.csl_is_reg:
						s_flgs |= 1
						s_flgs &= ~16
						// Skip spaces/tabs after "region" to reach region name
						a0 = s_cur
						a0 += 7
						while a0 <u s_ce do
							t0 = mem8[a0]
							if t0 ~= ' ' then
								if t0 ~= 9 then
									break
								end
							end
							a0 += 1
						end
						mem64[stack + frame.qs] = a0
						// Check if optional OS/template region (linux, vm, start_main)
						a1 = s_ce
						a1 -= a0
						addr.near @a2, s_reg_opt_tbl
						mem64[stack + frame.tbl_p] = a2
						.csl_ropt_lp:
						a2 = mem64[stack + frame.tbl_p]
						t0 = mem8[a2]
						if t0 == 0 then
							goto .csl_ropt_done
						end
						a0 = mem64[stack + frame.qs]
						t1 = 0
						while t1 <u 64 do
							t0 = mem8[a2 + t1]
							if t0 == 0 then
								// Require boundary after region name
								a1 = a0
								a1 += t1
								if a1 >=u s_ce then
									s_flgs |= 16
									goto .csl_ropt_done
								end
								t0 = mem8[a1]
								if t0 == ' ' then
									s_flgs |= 16
									goto .csl_ropt_done
								elseif t0 == 9 then
									s_flgs |= 16
									goto .csl_ropt_done
								elseif t0 == ',' then
									s_flgs |= 16
									goto .csl_ropt_done
								elseif t0 == '(' then
									s_flgs |= 16
									goto .csl_ropt_done
								end
								break
							end
							a1 = a0
							a1 += t1
							if a1 >=u s_ce then
								break
							end
							a1 = mem8[a1]
							if a1 ~= t0 then
								break
							end
							t1 += 1
						end
						a2 = mem64[stack + frame.tbl_p]
						t0 = mem8[a2]
						while t0 ~= 0 do
							a2 += 1
							t0 = mem8[a2]
						end
						a2 += 1
						mem64[stack + frame.tbl_p] = a2
						goto .csl_ropt_lp
						.csl_ropt_done:

						// Classify code region as SIMD (requires=) vs scalar (ignoring data/rodata/bss)
						a0 = mem64[stack + frame.qs]
						a1 = s_ce
						a1 -= a0
						addr.near @a2, s_kw_requires
						invoke slice_contains
						if r0 ~= 0 then
							s_flgs |= 2
						else
							// Ignore pure data regions when checking for scalar code regions
							addr.near @a2, s_reg_data_tbl
							mem64[stack + frame.tbl_p] = a2
							.csl_rdat_lp:
							a2 = mem64[stack + frame.tbl_p]
							t0 = mem8[a2]
							if t0 == 0 then
								s_flgs |= 8
								goto .csl_rdat_done
							end
							a0 = mem64[stack + frame.qs]
							t1 = 0
							while t1 <u 64 do
								t0 = mem8[a2 + t1]
								if t0 == 0 then
									a1 = a0
									a1 += t1
									if a1 >=u s_ce then
										goto .csl_rdat_done
									end
									t0 = mem8[a1]
									if t0 == ' ' then
										goto .csl_rdat_done
									elseif t0 == 9 then
										goto .csl_rdat_done
									elseif t0 == ',' then
										goto .csl_rdat_done
									end
									break
								end
								a1 = a0
								a1 += t1
								if a1 >=u s_ce then
									break
								end
								a1 = mem8[a1]
								if a1 ~= t0 then
									break
								end
								t1 += 1
							end
							a2 = mem64[stack + frame.tbl_p]
							t0 = mem8[a2]
							while t0 ~= 0 do
								a2 += 1
								t0 = mem8[a2]
							end
							a2 += 1
							mem64[stack + frame.tbl_p] = a2
							goto .csl_rdat_lp
							.csl_rdat_done:
						end
					end
				end
			end

			// Skip L2 checks if already marked L2
			t0 = s_flgs
			t0 &= 4
			if t0 ~= 0 then
				goto .csl_next_line
			end

			// Check "import " or "import\t"
			t0 = s_ce
			t0 -= s_cur
			if t0 >=u 7 then
				addr.near @a1, s_kw_import
				t1 = 0
				while t1 <u 6 do
					t0 = mem8[s_cur + t1]
					a2 = mem8[a1 + t1]
					if t0 ~= a2 then
						break
					end
					t1 += 1
				end
				if t1 == 6 then
					t0 = mem8[s_cur + 6]
					if t0 == ' ' then
						goto .csl_is_imp
					end
					if t0 == 9 then
						.csl_is_imp:
						// Extract quoted path from import "..."
						a0 = s_cur
						a0 += 7
						while a0 <u s_ce do
							t0 = mem8[a0]
							if t0 == '"' then
								break
							end
							a0 += 1
						end
						if a0 >=u s_ce then
							goto .csl_next_line
						end
						a0 += 1
						mem64[stack + frame.qs] = a0
						while a0 <u s_ce do
							t0 = mem8[a0]
							if t0 == '"' then
								break
							end
							a0 += 1
						end
						if a0 >=u s_ce then
							goto .csl_next_line
						end
						mem64[stack + frame.qe] = a0

						// Check "os/" unless contains "xkb.asm"
						a0 = mem64[stack + frame.qs]
						a1 = mem64[stack + frame.qe]
						a1 -= a0
						addr.near @a2, s_l2_imp_os
						invoke slice_contains
						if r0 ~= 0 then
							a0 = mem64[stack + frame.qs]
							a1 = mem64[stack + frame.qe]
							a1 -= a0
							addr.near @a2, s_l2_imp_xkb
							invoke slice_contains
							if r0 == 0 then
								s_flgs |= 4
								goto .csl_next_line
							end
						end

						// Check "/io.asm" or exact "io.asm"
						a0 = mem64[stack + frame.qs]
						a1 = mem64[stack + frame.qe]
						a1 -= a0
						addr.near @a2, s_l2_imp_sio
						invoke slice_contains
						if r0 ~= 0 then
							s_flgs |= 4
							goto .csl_next_line
						end
						a0 = mem64[stack + frame.qs]
						a1 = mem64[stack + frame.qe]
						a1 -= a0
						if a1 == 6 then
							addr.near @a2, s_l2_imp_io
							invoke slice_contains
							if r0 ~= 0 then
								s_flgs |= 4
								goto .csl_next_line
							end
						end

						// Check remaining L2 import substrings table
						addr.near @t0, s_l2_imp_tbl
						mem64[stack + frame.tbl_p] = t0
						.csl_imp_lp:
						a2 = mem64[stack + frame.tbl_p]
						t0 = mem8[a2]
						if t0 == 0 then
							goto .csl_next_line
						end
						a0 = mem64[stack + frame.qs]
						a1 = mem64[stack + frame.qe]
						a1 -= a0
						invoke slice_contains
						if r0 ~= 0 then
							s_flgs |= 4
							goto .csl_next_line
						end
						a2 = mem64[stack + frame.tbl_p]
						t0 = mem8[a2]
						while t0 ~= 0 do
							a2 += 1
							t0 = mem8[a2]
						end
						a2 += 1
						mem64[stack + frame.tbl_p] = a2
						goto .csl_imp_lp
					end
				end
			end

			// Skip syscall keyword scan inside optional OS/template regions (region linux/vm/start_main)
			t0 = s_flgs
			t0 &= 16
			if t0 ~= 0 then
				goto .csl_next_line
			end

			// Check code line for sys_trap, dll_import, syscall, or svc
			a0 = s_cur
			a1 = s_ce
			a1 -= s_cur
			addr.near @a2, s_l2_kw_systrap
			invoke slice_contains_word
			if r0 ~= 0 then
				s_flgs |= 4
				goto .csl_next_line
			end

			a0 = s_cur
			a1 = s_ce
			a1 -= s_cur
			addr.near @a2, s_l2_kw_dllimp
			invoke slice_contains_word
			if r0 ~= 0 then
				s_flgs |= 4
				goto .csl_next_line
			end

			a0 = s_cur
			a1 = s_ce
			a1 -= s_cur
			addr.near @a2, s_l2_kw_syscall
			invoke slice_contains_word
			if r0 ~= 0 then
				s_flgs |= 4
				goto .csl_next_line
			end

			// Check svc: line starts with "svc " or "svc\t", or contains "svc #" or "svc\t"
			t0 = s_ce
			t0 -= s_cur
			if t0 >=u 4 then
				t0 = mem8[s_cur]
				if t0 == 's' then
					t0 = mem8[s_cur + 1]
					if t0 == 'v' then
						t0 = mem8[s_cur + 2]
						if t0 == 'c' then
							t0 = mem8[s_cur + 3]
							if t0 == ' ' then
								s_flgs |= 4
								goto .csl_next_line
							end
							if t0 == 9 then
								s_flgs |= 4
								goto .csl_next_line
							end
						end
					end
				end
			end
			a0 = s_cur
			a1 = s_ce
			a1 -= s_cur
			addr.near @a2, s_l2_kw_svchash
			invoke slice_contains
			if r0 ~= 0 then
				s_flgs |= 4
				goto .csl_next_line
			end

			.csl_next_line:
			s_cur = mem64[stack + frame.lend]
			if s_cur <u s_end then
				s_cur += 1
			end
			goto .csl_line

			.csl_decide:
			// std/abi/* and std/gpu/types.asm are always L0 (constants/layouts/0-byte ABI templates)
			a0 = s_path
			addr.near @a1, s_pfx_std_abi
			invoke cstr_starts_with
			if r0 ~= 0 then
				r0 = LAYER_L0
				goto .csl_ret
			end
			a0 = s_path
			addr.near @a1, s_path_gpu_types
			invoke sys.streq
			if r0 ~= 0 then
				r0 = LAYER_L0
				goto .csl_ret
			end

			// If has_region == 0 -> ALWAYS L0
			t0 = s_flgs
			t0 &= 1
			if t0 == 0 then
				r0 = LAYER_L0
				goto .csl_ret
			end

			// Check log_path L2 rules if not already L2
			t0 = s_flgs
			t0 &= 4
			if t0 == 0 then
				// std/os/* except std/os/xkb.asm
				a0 = s_path
				addr.near @a1, s_pfx_std_os
				invoke cstr_starts_with
				if r0 ~= 0 then
					a0 = s_path
					addr.near @a1, s_path_std_xkb
					invoke sys.streq
					if r0 == 0 then
						s_flgs |= 4
					end
				end
			end

			t0 = s_flgs
			t0 &= 4
			if t0 == 0 then
				addr.near @t0, s_l2_path_pfx_tbl
				mem64[stack + frame.tbl_p] = t0
				.csl_ppfx_lp:
				a1 = mem64[stack + frame.tbl_p]
				t0 = mem8[a1]
				if t0 == 0 then
					goto .csl_ppfx_done
				end
				a0 = s_path
				invoke cstr_starts_with
				if r0 ~= 0 then
					s_flgs |= 4
					goto .csl_ppfx_done
				end
				a1 = mem64[stack + frame.tbl_p]
				t0 = mem8[a1]
				while t0 ~= 0 do
					a1 += 1
					t0 = mem8[a1]
				end
				a1 += 1
				mem64[stack + frame.tbl_p] = a1
				goto .csl_ppfx_lp
				.csl_ppfx_done:
			end

			t0 = s_flgs
			t0 &= 4
			if t0 == 0 then
				addr.near @t0, s_l2_path_eq_tbl
				mem64[stack + frame.tbl_p] = t0
				.csl_peq_lp:
				a1 = mem64[stack + frame.tbl_p]
				t0 = mem8[a1]
				if t0 == 0 then
					goto .csl_peq_done
				end
				a0 = s_path
				invoke sys.streq
				if r0 ~= 0 then
					s_flgs |= 4
					goto .csl_peq_done
				end
				a1 = mem64[stack + frame.tbl_p]
				t0 = mem8[a1]
				while t0 ~= 0 do
					a1 += 1
					t0 = mem8[a1]
				end
				a1 += 1
				mem64[stack + frame.tbl_p] = a1
				goto .csl_peq_lp
				.csl_peq_done:
			end

			t0 = s_flgs
			t0 &= 4
			if t0 ~= 0 then
				r0 = LAYER_L2
				goto .csl_ret
			end

			// L1-SIMD: only when all code regions require SIMD, or dedicated SIMD module path
			t0 = s_flgs
			t1 = 10
			t0 &= t1
			if t0 == 2 then
				r0 = LAYER_L1_SIMD
				goto .csl_ret
			end

			a0 = s_path
			addr.near @a1, s_pfx_std_simd
			invoke cstr_starts_with
			if r0 ~= 0 then
				r0 = LAYER_L1_SIMD
				goto .csl_ret
			end
			a0 = s_path
			addr.near @a1, s_path_img_x64
			invoke sys.streq
			if r0 ~= 0 then
				r0 = LAYER_L1_SIMD
				goto .csl_ret
			end
			a0 = s_path
			addr.near @a1, s_path_m3d_x64
			invoke sys.streq
			if r0 ~= 0 then
				r0 = LAYER_L1_SIMD
				goto .csl_ret
			end

			r0 = LAYER_L1
			.csl_ret:
		end
		ret
	end

// ends_with_asm(arg0=cstr) -> ret0=1/0
align 4
ends_with_asm:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		let s_str @ abi.s0
		frame save abi.lr, abi.s0, align 16
			s_str = a0
			invoke sys.strlen
			if r0 <u 5 then
				r0 = 0
				goto .ewa_ret
			end
			t0 := r0
			a0 = s_str
			a0 += t0
			a0 -= 4
			t0 = mem8[a0]
			if t0 ~= '.' then
				r0 = 0
				goto .ewa_ret
			end
			t0 = mem8[a0 + 1]
			if t0 ~= 'a' then
				r0 = 0
				goto .ewa_ret
			end
			t0 = mem8[a0 + 2]
			if t0 ~= 's' then
				r0 = 0
				goto .ewa_ret
			end
			t0 = mem8[a0 + 3]
			if t0 ~= 'm' then
				r0 = 0
				goto .ewa_ret
			end
			r0 = 1
			.ewa_ret:
		end
		ret
	end

// manifest_collect_dir(arg0=fs_dir, arg1=log_prefix, arg2=list_ptr) -> ret0=1(ok)/0(err)
align 4
manifest_collect_dir:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_fs @ abi.s0, s_log @ abi.s1, s_list @ abi.s2, s_ents @ abi.s3, s_idx @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cnt: u64, c_fs: u64, c_log: u64), align 16
			s_fs = a0
			s_log = a1
			s_list = a2
			a0 = s_fs
			invoke sys.list_dir
			if r0 == 0 then
				r0 = 0
				goto .mcd_ret
			end
			s_ents = r0
			mem64[stack + frame.cnt] = r1
			s_idx = 0

			.mcd_lp:
			t0 = mem64[stack + frame.cnt]
			if s_idx >=u t0 then
				r0 = 1
				goto .mcd_ret
			end
			t1 = s_idx
			t1 <<= 4
			a1 = mem64[s_ents + t1]        // name_cstr
			a0 = s_fs
			invoke sys.path_join
			mem64[stack + frame.c_fs] = r0

			t1 = s_idx
			t1 <<= 4
			a1 = mem64[s_ents + t1]        // name_cstr
			a0 = s_log
			invoke sys.path_join
			mem64[stack + frame.c_log] = r0

			t1 = s_idx
			t1 <<= 4
			t1 += 8
			t0 = mem64[s_ents + t1]        // is_dir
			if t0 ~= 0 then
				a0 = mem64[stack + frame.c_fs]
				a1 = mem64[stack + frame.c_log]
				a2 = s_list
				invoke manifest_collect_dir
				if r0 == 0 then
					goto .mcd_ret
				end
			else
				t1 = s_idx
				t1 <<= 4
				a0 = mem64[s_ents + t1]
				invoke ends_with_asm
				if r0 ~= 0 then
					// Append to ManifestList
					t0 = mem64[s_list + ManifestList.count]
					t1 = mem64[s_list + ManifestList.cap]
					if t0 >=u t1 then
						if t1 == 0 then
							t1 = 64
						else
							t1 <<= 1
						end
						mem64[s_list + ManifestList.cap] = t1
						a0 = t1
						a1 = ManifestMod.SIZE
						a0 *= a1
						invoke sys.alloc
						a1 = mem64[s_list + ManifestList.items]
						a2 = mem64[s_list + ManifestList.count]
						t0 = ManifestMod.SIZE
						a2 *= t0
						t0 = 0
						while t0 <u a2 do
							t1 = mem64[a1 + t0]
							mem64[r0 + t0] = t1
							t0 += 8
						end
						mem64[s_list + ManifestList.items] = r0
					end
					t0 = mem64[s_list + ManifestList.count]
					t1 = ManifestMod.SIZE
					a0 = t0
					a0 *= t1
					a1 = mem64[s_list + ManifestList.items]
					a0 += a1
					t1 = mem64[stack + frame.c_fs]
					mem64[a0 + ManifestMod.fs_path] = t1
					t1 = mem64[stack + frame.c_log]
					mem64[a0 + ManifestMod.log_path] = t1
					t0 += 1
					mem64[s_list + ManifestList.count] = t0
				end
			end
			s_idx += 1
			goto .mcd_lp
			.mcd_ret:
		end
		ret
	end

// manifest_sort(arg0=items, arg1=count) — canonical ASCII sort by ManifestMod.log_path
align 4
manifest_sort:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_arr @ abi.s0, s_cnt @ abi.s1, s_i @ abi.s2, s_j @ abi.s3, s_pa @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_arr = a0
			s_cnt = a1
			s_i = 1
			while s_i <u s_cnt do
				s_j = s_i
				while s_j >u 0 do
					t0 = s_j
					t0 -= 1
					t1 = ManifestMod.SIZE
					t0 *= t1
					s_pa = s_arr
					s_pa += t0
					a0 = mem64[s_pa + ManifestMod.log_path]
					a1 = mem64[s_pa + ManifestMod.SIZE + ManifestMod.log_path]
					invoke sys.strcmp
					if r0 <=s 0 then
						break
					end
					// Swap 10 qwords (80 bytes) between s_pa and s_pa + 80
					a0 = 0
					while a0 <u ManifestMod.SIZE do
						t0 = mem64[s_pa + a0]
						a1 = a0
						a1 += ManifestMod.SIZE
						t1 = mem64[s_pa + a1]
						mem64[s_pa + a0] = t1
						mem64[s_pa + a1] = t0
						a0 += 8
					end
					s_j -= 1
				end
				s_i += 1
			end
		end
		ret
	end

// bytes_eq(arg0=a, arg1=alen, arg2=b, arg3=blen) -> ret0=1/0
align 4
bytes_eq:
	do
		let a @ abi.arg0, alen @ abi.arg1, b @ abi.arg2, blen @ abi.arg3
		let idx @ abi.arg4, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		if alen ~= blen then
			r0 = 0
			ret
		end
		idx = 0
		while idx <u alen do
			t0 = mem8[a + idx]
			t1 = mem8[b + idx]
			if t0 ~= t1 then
				r0 = 0
				ret
			end
			idx += 1
		end
		r0 = 1
		ret
	end

// manifest_check_diff(arg0=old_buf, arg1=old_len, arg2=items, arg3=count)
// Parses old [[module]] entries and reports added/removed/modified modules to stderr.
align 4
manifest_check_diff:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_cur @ abi.s0, s_end @ abi.s1, s_olds @ abi.s2, s_ocnt @ abi.s3, s_ocap @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(items: u64, ncnt: u64, oi: u64, ni: u64, diffs: u64, sv_olen: u64, sv_new_ver: u64, sv_new_hex: u64), align 16
			s_cur = a0
			s_end = a0
			s_end += a1
			mem64[stack + frame.items] = a2
			mem64[stack + frame.ncnt] = a3
			s_ocnt = 0
			s_ocap = 64
			a0 = 64 * OldManMod.SIZE
			invoke sys.alloc
			s_olds = r0

			// Parse [[module]] blocks from old_buf
			.mcdiff_scan:
			if s_cur >=u s_end then
				goto .mcdiff_cmp
			end
			// Find end of line
			a0 = s_cur
			while a0 <u s_end do
				t0 = mem8[a0]
				if t0 == 10 then
					break
				end
				a0 += 1
			end
			a1 = a0
			a1 -= s_cur
			// Check "[[module]]" (10 bytes)
			if a1 >=u 10 then
				a2 = s_cur
				t0 = mem8[a2]
				if t0 == '[' then
					t0 = mem8[a2 + 1]
					if t0 == '[' then
						// Start new OldManMod
						if s_ocnt >=u s_ocap then
							t0 = s_ocap
							t0 <<= 1
							s_ocap = t0
							a0 = t0
							a1 = OldManMod.SIZE
							a0 *= a1
							invoke sys.alloc
							a1 = s_ocnt
							t0 = OldManMod.SIZE
							a1 *= t0
							t0 = 0
							while t0 <u a1 do
								t1 = mem64[s_olds + t0]
								mem64[r0 + t0] = t1
								t0 += 8
							end
							s_olds = r0
						end
						s_ocnt += 1
						goto .mcdiff_nextline
					end
				end
			end
			if s_ocnt >u 0 then
				// Match path = "...", version = "...", blake3 = "..."
				a2 = s_cur
				a3 = a0
				a3 -= s_cur
				a0 = a2
				a1 = a3
				addr.near @a2, s_key_path
				invoke parse_toml_quoted_key
				if r0 ~= 0 then
					t0 = s_ocnt
					t0 -= 1
					t1 = OldManMod.SIZE
					t0 *= t1
					t0 += s_olds
					mem64[t0 + OldManMod.path] = r0
					goto .mcdiff_nextline
				end
				// Recompute line len
				a0 = s_cur
				while a0 <u s_end do
					t0 = mem8[a0]
					if t0 == 10 then
						break
					end
					a0 += 1
				end
				a1 = a0
				a1 -= s_cur
				a0 = s_cur
				addr.near @a2, s_key_version
				invoke parse_toml_quoted_key
				if r0 ~= 0 then
					t0 = s_ocnt
					t0 -= 1
					t1 = OldManMod.SIZE
					t0 *= t1
					t0 += s_olds
					mem64[t0 + OldManMod.version] = r0
					goto .mcdiff_nextline
				end
				a0 = s_cur
				while a0 <u s_end do
					t0 = mem8[a0]
					if t0 == 10 then
						break
					end
					a0 += 1
				end
				a1 = a0
				a1 -= s_cur
				a0 = s_cur
				addr.near @a2, s_key_blake3
				invoke parse_toml_quoted_key
				if r0 ~= 0 then
					t0 = s_ocnt
					t0 -= 1
					t1 = OldManMod.SIZE
					t0 *= t1
					t0 += s_olds
					mem64[t0 + OldManMod.blake3] = r0
				end
			end

			.mcdiff_nextline:
			while s_cur <u s_end do
				t0 = mem8[s_cur]
				s_cur += 1
				if t0 == 10 then
					break
				end
			end
			goto .mcdiff_scan

			.mcdiff_cmp:
			t0 = 0
			mem64[stack + frame.oi] = t0
			mem64[stack + frame.ni] = t0
			mem64[stack + frame.diffs] = t0

			.mcdiff_merge:
			t0 = mem64[stack + frame.oi]
			t1 = mem64[stack + frame.ni]
			a0 = mem64[stack + frame.ncnt]
			if t0 >=u s_ocnt then
				if t1 >=u a0 then
					goto .mcdiff_fin
				end
				// Remaining new entries -> added
				a1 = ManifestMod.SIZE
				t1 *= a1
				a2 = mem64[stack + frame.items]
				a2 += t1
				s_cur = mem64[a2 + ManifestMod.log_path]
				a0 = 2
				addr.near @a1, s_err_man_added
				invoke sys.write_cstr
				a0 = 2
				a1 = s_cur
				invoke sys.write_cstr
				a0 = 2
				addr.near @a1, msg_mat_nl
				invoke sys.write_cstr
				t0 = mem64[stack + frame.diffs]
				t0 += 1
				mem64[stack + frame.diffs] = t0
				t1 = mem64[stack + frame.ni]
				t1 += 1
				mem64[stack + frame.ni] = t1
				goto .mcdiff_merge
			end
			if t1 >=u a0 then
				// Remaining old entries -> removed
				a1 = OldManMod.SIZE
				t0 *= a1
				t0 += s_olds
				s_cur = mem64[t0 + OldManMod.path]
				if s_cur ~= 0 then
					a0 = 2
					addr.near @a1, s_err_man_removed
					invoke sys.write_cstr
					a0 = 2
					a1 = s_cur
					invoke sys.write_cstr
					a0 = 2
					addr.near @a1, msg_mat_nl
					invoke sys.write_cstr
					t0 = mem64[stack + frame.diffs]
					t0 += 1
					mem64[stack + frame.diffs] = t0
				end
				t0 = mem64[stack + frame.oi]
				t0 += 1
				mem64[stack + frame.oi] = t0
				goto .mcdiff_merge
			end

			a1 = OldManMod.SIZE
			t0 *= a1
			t0 += s_olds
			s_cur = mem64[t0 + OldManMod.path]
			a1 = ManifestMod.SIZE
			t1 *= a1
			a2 = mem64[stack + frame.items]
			a2 += t1
			s_end = mem64[a2 + ManifestMod.log_path]
			if s_cur == 0 then
				t0 = mem64[stack + frame.oi]
				t0 += 1
				mem64[stack + frame.oi] = t0
				goto .mcdiff_merge
			end
			a0 = s_cur
			a1 = s_end
			invoke sys.strcmp
			if r0 <s 0 then
				a0 = 2
				addr.near @a1, s_err_man_removed
				invoke sys.write_cstr
				a0 = 2
				a1 = s_cur
				invoke sys.write_cstr
				a0 = 2
				addr.near @a1, msg_mat_nl
				invoke sys.write_cstr
				t0 = mem64[stack + frame.diffs]
				t0 += 1
				mem64[stack + frame.diffs] = t0
				t0 = mem64[stack + frame.oi]
				t0 += 1
				mem64[stack + frame.oi] = t0
			elseif r0 >s 0 then
				a0 = 2
				addr.near @a1, s_err_man_added
				invoke sys.write_cstr
				a0 = 2
				a1 = s_end
				invoke sys.write_cstr
				a0 = 2
				addr.near @a1, msg_mat_nl
				invoke sys.write_cstr
				t0 = mem64[stack + frame.diffs]
				t0 += 1
				mem64[stack + frame.diffs] = t0
				t1 = mem64[stack + frame.ni]
				t1 += 1
				mem64[stack + frame.ni] = t1
			else
				// Same path: compare version & blake3 hex
				t0 = mem64[state + ST_OUT_LEN]
				mem64[stack + frame.sv_olen] = t0
				t0 = 0
				mem64[state + ST_OUT_LEN] = t0
				t1 = mem64[stack + frame.ni]
				a1 = ManifestMod.SIZE
				t1 *= a1
				a2 = mem64[stack + frame.items]
				s_cur = a2
				s_cur += t1
				a0 = mem64[s_cur + ManifestMod.major]
				invoke sys.out_dec
				a0 = '.'
				invoke sys.out_push_byte
				a0 = mem64[s_cur + ManifestMod.minor]
				invoke sys.out_dec
				a0 = '.'
				invoke sys.out_push_byte
				a0 = mem64[s_cur + ManifestMod.patch]
				invoke sys.out_dec
				a0 = mem64[state + ST_OUT_BUF]
				a1 = mem64[state + ST_OUT_LEN]
				invoke sys.strndup
				mem64[stack + frame.sv_new_ver] = r0

				t0 = 0
				mem64[state + ST_OUT_LEN] = t0
				a0 = s_cur
				a0 += ManifestMod.blake3
				a1 = 32
				invoke sys.out_hex_bytes
				a0 = mem64[state + ST_OUT_BUF]
				a1 = mem64[state + ST_OUT_LEN]
				invoke sys.strndup
				mem64[stack + frame.sv_new_hex] = r0

				t0 = mem64[stack + frame.sv_olen]
				mem64[state + ST_OUT_LEN] = t0

				t0 = mem64[stack + frame.oi]
				a1 = OldManMod.SIZE
				t0 *= a1
				t0 += s_olds
				a0 = mem64[t0 + OldManMod.version]
				if a0 == 0 then
					goto .mcdiff_mod
				end
				a1 = mem64[stack + frame.sv_new_ver]
				invoke sys.streq
				if r0 == 0 then
					goto .mcdiff_mod
				end
				t0 = mem64[stack + frame.oi]
				a1 = OldManMod.SIZE
				t0 *= a1
				t0 += s_olds
				a0 = mem64[t0 + OldManMod.blake3]
				if a0 == 0 then
					goto .mcdiff_mod
				end
				a1 = mem64[stack + frame.sv_new_hex]
				invoke sys.streq
				if r0 == 0 then
					.mcdiff_mod:
					a0 = 2
					addr.near @a1, s_err_man_mod
					invoke sys.write_cstr
					a0 = 2
					a1 = s_end
					invoke sys.write_cstr
					a0 = 2
					addr.near @a1, msg_mat_nl
					invoke sys.write_cstr
					t0 = mem64[stack + frame.diffs]
					t0 += 1
					mem64[stack + frame.diffs] = t0
				end
				t0 = mem64[stack + frame.oi]
				t0 += 1
				mem64[stack + frame.oi] = t0
				t1 = mem64[stack + frame.ni]
				t1 += 1
				mem64[stack + frame.ni] = t1
			end
			goto .mcdiff_merge

			.mcdiff_fin:
			t0 = mem64[stack + frame.diffs]
			if t0 == 0 then
				a0 = 2
				addr.near @a1, s_err_man_hdr
				invoke sys.write_cstr
			end
		end
		ret
	end

// run_std_manifest(arg0=cfg_flags) -> ret0=0(ok)/1(err)
align 4
run_std_manifest:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_flgs @ abi.s0, s_std @ abi.s1, s_idx @ abi.s2, s_cnt @ abi.s3, s_mod @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(list: u8[ManifestList.SIZE], mctx: u8[blake3.Blake3Ctx.SIZE], merkle: u8[32], ver3: u64[3], ver8: u8[8], toml_p: u64, toml_l: u64, str_pool: u64, cur_off: u64, kidx_p: u64, kidx_l: u64), align 16
			s_flgs = a0
			invoke toml.discover_std
			s_std = mem64[state + ST_STD_DIR]
			if s_std == 0 then
				a0 = 2
				addr.near @a1, s_err_no_std
				invoke sys.write_cstr
				r0 = 1
				goto .rsm_ret
			end

			// Initialize ManifestList
			t0 = 0
			mem64[stack + frame.list + ManifestList.items] = t0
			mem64[stack + frame.list + ManifestList.count] = t0
			mem64[stack + frame.list + ManifestList.cap] = t0

			a0 = s_std
			addr.near @a1, s_std_prefix
			addr_stack @a2, frame.list
			invoke manifest_collect_dir
			if r0 == 0 then
				a0 = 2
				addr.near @a1, s_err_walk_std
				invoke sys.write_cstr
				r0 = 1
				goto .rsm_ret
			end

			s_cnt = mem64[stack + frame.list + ManifestList.count]
			a0 = mem64[stack + frame.list + ManifestList.items]
			a1 = s_cnt
			invoke manifest_sort

			// Hash each module & stream stdlib_merkle
			addr_stack @a0, frame.mctx
			invoke blake3.init

			s_idx = 0
			while s_idx <u s_cnt do
				t0 = ManifestMod.SIZE
				t1 = s_idx
				t1 *= t0
				s_mod = mem64[stack + frame.list + ManifestList.items]
				s_mod += t1

				a0 = mem64[s_mod + ManifestMod.fs_path]
				invoke sys.read_file
				if r0 == 0 then
					a0 = 2
					addr.near @a1, msg_read_err
					invoke sys.write_cstr
					r0 = 1
					goto .rsm_ret
				end
				// Save (data, len) in ver3[0..1] temporarily before version extract
				mem64[stack + frame.toml_p] = r0
				mem64[stack + frame.toml_l] = r1

				a0 := r0
				a1 := r1
				a2 = s_mod
				a2 += ManifestMod.blake3
				a3 = 32
				invoke blake3.hash

				a0 = mem64[stack + frame.toml_p]
				a1 = mem64[stack + frame.toml_l]
				addr_stack @a2, frame.ver3
				invoke extract_asm_module_version
				if r0 ~= 1 then
					if r0 == 0 then
						a0 = 2
						addr.near @a1, s_err_no_mver
						invoke sys.write_cstr
					else
						a0 = 2
						addr.near @a1, s_err_bad_mver
						invoke sys.write_cstr
					end
					a0 = 2
					a1 = mem64[s_mod + ManifestMod.log_path]
					invoke sys.write_cstr
					a0 = 2
					addr.near @a1, msg_mat_nl
					invoke sys.write_cstr
					r0 = 1
					goto .rsm_ret
				end
				t0 = mem64[stack + frame.ver3]
				mem64[s_mod + ManifestMod.major] = t0
				t0 = mem64[stack + frame.ver3 + 8]
				mem64[s_mod + ManifestMod.minor] = t0
				t0 = mem64[stack + frame.ver3 + 16]
				mem64[s_mod + ManifestMod.patch] = t0

				a0 = mem64[stack + frame.toml_p]
				a1 = mem64[stack + frame.toml_l]
				a2 = mem64[s_mod + ManifestMod.log_path]
				invoke classify_std_layer
				mem64[s_mod + ManifestMod.layer] = r0

				// Feed merkle: logical_path || 0x00 || major:u16 || minor:u16 || patch:u16 || pre:u16(0) || blake3[32]
				a0 = mem64[s_mod + ManifestMod.log_path]
				invoke sys.strlen
				a2 := r0
				a2 += 1
				a1 = mem64[s_mod + ManifestMod.log_path]
				addr_stack @a0, frame.mctx
				invoke blake3.update

				addr_stack @a1, frame.ver8
				t0 = mem64[s_mod + ManifestMod.major]
				mem16[a1] = t0
				t0 = mem64[s_mod + ManifestMod.minor]
				mem16[a1 + 2] = t0
				t0 = mem64[s_mod + ManifestMod.patch]
				mem16[a1 + 4] = t0
				t0 = 0
				mem16[a1 + 6] = t0
				addr_stack @a0, frame.mctx
				a2 = 8
				invoke blake3.update

				addr_stack @a0, frame.mctx
				a1 = s_mod
				a1 += ManifestMod.blake3
				a2 = 32
				invoke blake3.update

				s_idx += 1
			end

			addr_stack @a0, frame.mctx
			addr_stack @a1, frame.merkle
			a2 = 32
			invoke blake3.finish

			// Build deterministic manifest.toml in ST_OUT_BUF
			t0 = 0
			mem64[state + ST_OUT_LEN] = t0
			addr.near @a0, s_man_hdr_1
			invoke sys.out_cstr
			a0 = STDLIB_VER_MAJOR
			invoke sys.out_dec
			a0 = '.'
			invoke sys.out_push_byte
			a0 = STDLIB_VER_MINOR
			invoke sys.out_dec
			a0 = '.'
			invoke sys.out_push_byte
			a0 = STDLIB_VER_PATCH
			invoke sys.out_dec
			addr.near @a0, s_man_hdr_2
			invoke sys.out_cstr
			addr_stack @a0, frame.merkle
			a1 = 32
			invoke sys.out_hex_bytes
			addr.near @a0, s_q_nl
			invoke sys.out_cstr

			s_idx = 0
			while s_idx <u s_cnt do
				t0 = ManifestMod.SIZE
				t1 = s_idx
				t1 *= t0
				s_mod = mem64[stack + frame.list + ManifestList.items]
				s_mod += t1

				addr.near @a0, s_man_mod_1
				invoke sys.out_cstr
				a0 = mem64[s_mod + ManifestMod.log_path]
				invoke sys.out_cstr
				addr.near @a0, s_man_mod_2
				invoke sys.out_cstr
				a0 = mem64[s_mod + ManifestMod.major]
				invoke sys.out_dec
				a0 = '.'
				invoke sys.out_push_byte
				a0 = mem64[s_mod + ManifestMod.minor]
				invoke sys.out_dec
				a0 = '.'
				invoke sys.out_push_byte
				a0 = mem64[s_mod + ManifestMod.patch]
				invoke sys.out_dec
				addr.near @a0, s_man_mod_layer
				invoke sys.out_cstr
				t0 = mem64[s_mod + ManifestMod.layer]
				if t0 == LAYER_L0 then
					addr.near @a0, s_layer_l0
				else
					if t0 == LAYER_L1 then
						addr.near @a0, s_layer_l1
					else
						if t0 == LAYER_L1_SIMD then
							addr.near @a0, s_layer_l1_simd
						else
							addr.near @a0, s_layer_l2
						end
					end
				end
				invoke sys.out_cstr
				addr.near @a0, s_man_mod_3
				invoke sys.out_cstr
				a0 = s_mod
				a0 += ManifestMod.blake3
				a1 = 32
				invoke sys.out_hex_bytes
				addr.near @a0, s_q_nl
				invoke sys.out_cstr

				s_idx += 1
			end

			// Snapshot TOML buffer into arena
			a0 = mem64[state + ST_OUT_BUF]
			a1 = mem64[state + ST_OUT_LEN]
			mem64[stack + frame.toml_l] = a1
			invoke sys.strndup
			mem64[stack + frame.toml_p] = r0

			// Default (neither --write nor --check): print manifest TOML to stdout
			t0 = s_flgs
			t0 &= cli.CFGF_WRITE | cli.CFGF_CHECK
			if t0 == 0 then
				a0 = 1
				a1 = mem64[stack + frame.toml_p]
				a2 = mem64[stack + frame.toml_l]
				invoke sys.write_fd
				r0 = 0
				goto .rsm_ret
			end

			// Build compact binary manifest.kidx in ST_OUT_BUF
			t0 = 0
			mem64[stack + frame.str_pool] = t0
			s_idx = 0
			while s_idx <u s_cnt do
				t0 = ManifestMod.SIZE
				t1 = s_idx
				t1 *= t0
				s_mod = mem64[stack + frame.list + ManifestList.items]
				s_mod += t1
				a0 = mem64[s_mod + ManifestMod.log_path]
				invoke sys.strlen
				t0 = mem64[stack + frame.str_pool]
				t0 += r0
				t0 += 1
				mem64[stack + frame.str_pool] = t0
				s_idx += 1
			end

			t0 = 0
			mem64[state + ST_OUT_LEN] = t0
			// KIDX 56-byte header
			addr.near @a0, s_kidx_magic
			a1 = 4
			invoke sys.out_bytes
			a0 = 1
			invoke sys.out_push_u32
			a0 = s_cnt
			invoke sys.out_push_u32
			a0 = mem64[stack + frame.str_pool]
			invoke sys.out_push_u32
			a0 = STDLIB_VER_MAJOR
			invoke sys.out_push_u16
			a0 = STDLIB_VER_MINOR
			invoke sys.out_push_u16
			a0 = STDLIB_VER_PATCH
			invoke sys.out_push_u16
			a0 = 0
			invoke sys.out_push_u16
			addr_stack @a0, frame.merkle
			a1 = 32
			invoke sys.out_bytes

			// KIDX sorted 48-byte records
			t0 = 0
			mem64[stack + frame.cur_off] = t0
			s_idx = 0
			while s_idx <u s_cnt do
				t0 = ManifestMod.SIZE
				t1 = s_idx
				t1 *= t0
				s_mod = mem64[stack + frame.list + ManifestList.items]
				s_mod += t1
				a0 = mem64[s_mod + ManifestMod.log_path]
				invoke sys.strlen
				mem64[stack + frame.ver3] = r0     // path_len

				a0 = mem64[stack + frame.cur_off]
				invoke sys.out_push_u32
				a0 = mem64[stack + frame.ver3]
				invoke sys.out_push_u32
				a0 = mem64[s_mod + ManifestMod.major]
				invoke sys.out_push_u16
				a0 = mem64[s_mod + ManifestMod.minor]
				invoke sys.out_push_u16
				a0 = mem64[s_mod + ManifestMod.patch]
				invoke sys.out_push_u16
				a0 = 0
				invoke sys.out_push_u16
				a0 = s_mod
				a0 += ManifestMod.blake3
				a1 = 32
				invoke sys.out_bytes

				t0 = mem64[stack + frame.cur_off]
				t1 = mem64[stack + frame.ver3]
				t0 += t1
				t0 += 1
				mem64[stack + frame.cur_off] = t0
				s_idx += 1
			end

			// KIDX NUL-terminated string pool
			s_idx = 0
			while s_idx <u s_cnt do
				t0 = ManifestMod.SIZE
				t1 = s_idx
				t1 *= t0
				s_mod = mem64[stack + frame.list + ManifestList.items]
				s_mod += t1
				a0 = mem64[s_mod + ManifestMod.log_path]
				invoke sys.strlen
				a1 := r0
				a1 += 1
				a0 = mem64[s_mod + ManifestMod.log_path]
				invoke sys.out_bytes
				s_idx += 1
			end

			t0 = mem64[state + ST_OUT_BUF]
			mem64[stack + frame.kidx_p] = t0
			t0 = mem64[state + ST_OUT_LEN]
			mem64[stack + frame.kidx_l] = t0

			// Dispatch --write vs --check
			t0 = s_flgs
			t0 &= cli.CFGF_WRITE
			if t0 ~= 0 then
				a0 = s_std
				addr.near @a1, s_manifest_toml_rel
				invoke sys.path_join
				a0 := r0
				a1 = mem64[stack + frame.toml_p]
				a2 = mem64[stack + frame.toml_l]
				invoke sys.write_file
				if r0 ~= 0 then
					a0 = 2
					addr.near @a1, msg_write_err
					invoke sys.write_cstr
					r0 = 1
					goto .rsm_ret
				end
				a0 = s_std
				addr.near @a1, s_manifest_kidx_rel
				invoke sys.path_join
				a0 := r0
				a1 = mem64[stack + frame.kidx_p]
				a2 = mem64[stack + frame.kidx_l]
				invoke sys.write_file
				if r0 ~= 0 then
					a0 = 2
					addr.near @a1, msg_write_err
					invoke sys.write_cstr
					r0 = 1
					goto .rsm_ret
				end
				a0 = s_std
				addr_stack @a1, frame.merkle
				invoke api.write_std_api_index
				r0 = 0
				goto .rsm_ret
			end

			// --check: verify exact byte-match against std/manifest.toml and std/manifest.kidx
			a0 = s_std
			addr.near @a1, s_manifest_toml_rel
			invoke sys.path_join
			a0 := r0
			invoke sys.read_file
			if r0 == 0 then
				a0 = 2
				addr.near @a1, s_err_man_miss
				invoke sys.write_cstr
				r0 = 1
				goto .rsm_ret
			end
			s_mod = r0
			mem64[stack + frame.ver3] = r1
			a0 = s_mod
			a1 := r1
			a2 = mem64[stack + frame.toml_p]
			a3 = mem64[stack + frame.toml_l]
			invoke bytes_eq
			if r0 == 0 then
				a0 = s_mod
				a1 = mem64[stack + frame.ver3]
				a2 = mem64[stack + frame.list + ManifestList.items]
				a3 = s_cnt
				invoke manifest_check_diff
				r0 = 1
				goto .rsm_ret
			end

			a0 = s_std
			addr.near @a1, s_manifest_kidx_rel
			invoke sys.path_join
			a0 := r0
			invoke sys.read_file
			if r0 ~= 0 then
				a0 := r0
				a1 := r1
				a2 = mem64[stack + frame.kidx_p]
				a3 = mem64[stack + frame.kidx_l]
				invoke bytes_eq
				if r0 == 0 then
					a0 = 2
					addr.near @a1, s_err_kidx_diff
					invoke sys.write_cstr
					r0 = 1
					goto .rsm_ret
				end
			end
			r0 = 0
			.rsm_ret:
		end
		ret
	end

s_manifest_toml_rel: byte "manifest.toml", 0
s_manifest_kidx_rel: byte "manifest.kidx", 0
s_std_prefix:        byte "std", 0
s_kw_mod_ver:        byte "module_version", 0
s_kidx_magic:        byte "KIDX"
s_unknown:           byte "unknown", 0
s_q_nl:              byte "\"\n", 0
s_key_std_ver:       byte "stdlib_version", 0
s_key_std_merkle:    byte "stdlib_merkle", 0
s_key_path:          byte "path", 0
s_key_version:       byte "version", 0
s_key_blake3:        byte "blake3", 0
s_ver_toml_1:        byte "sapphire_version = \"", 0
s_ver_toml_2:        byte "\"\ncommit = \"dev\"\nbinary_blake3 = \"", 0
s_ver_toml_3:        byte "\"\ntargets = [\"x86\", \"aarch64\", \"sysv_x64\", \"win64_x64\", \"darwin_x64\", \"aapcs64\", \"win64_a64\", \"darwin_a64\"]\n", 0
s_ver_toml_sv:       byte "stdlib_version = \"", 0
s_ver_toml_sm:       byte "stdlib_merkle = \"", 0
s_ver_json_1:        byte "{\"sapphire_version\":\"", 0
s_ver_json_2:        byte "\",\"commit\":\"dev\",\"binary_blake3\":\"", 0
s_ver_json_3:        byte "\",\"targets\":[\"x86\",\"aarch64\",\"sysv_x64\",\"win64_x64\",\"darwin_x64\",\"aapcs64\",\"win64_a64\",\"darwin_a64\"]", 0
s_ver_json_sv:       byte ",\"stdlib_version\":", 0
s_ver_json_sm:       byte ",\"stdlib_merkle\":", 0
s_ver_json_end:      byte "}\n", 0
s_ver_hum_1:         byte "sapphire ", 0
s_ver_hum_2:         byte " (dev)\nbinary_blake3: ", 0
s_ver_hum_3:         byte "\ntargets: x86, aarch64, sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64\n", 0
s_ver_hum_std:       byte "stdlib: ", 0
s_ver_hum_merk:      byte " (merkle ", 0
s_man_hdr_1:         byte "# Generated by `sapphire std-manifest --write` — do not edit by hand.\nstdlib_version = \"", 0
s_man_hdr_2:         byte "\"\nstdlib_merkle = \"", 0
s_man_mod_1:         byte "\n[[module]]\npath = \"", 0
s_man_mod_2:         byte "\"\nversion = \"", 0
s_man_mod_layer:     byte "\"\nlayer = \"", 0
s_man_mod_3:         byte "\"\nblake3 = \"", 0
s_layer_l0:          byte "L0", 0
s_layer_l1:          byte "L1", 0
s_layer_l1_simd:     byte "L1-SIMD", 0
s_layer_l2:          byte "L2", 0
s_kw_region:         byte "region", 0
s_kw_shader:         byte "shader", 0
s_kw_requires:       byte "requires=", 0
s_kw_import:         byte "import", 0
s_l2_kw_systrap:     byte "sys_trap", 0
s_l2_kw_dllimp:      byte "dll_import", 0
s_l2_kw_syscall:     byte "syscall", 0
s_l2_kw_svchash:     byte "svc #", 0
s_l2_imp_os:         byte "os/", 0
s_l2_imp_xkb:        byte "xkb.asm", 0
s_l2_imp_sio:        byte "/io.asm", 0
s_l2_imp_io:         byte "io.asm", 0
s_pfx_std_abi:       byte "std/abi/", 0
s_path_gpu_types:    byte "std/gpu/types.asm", 0
s_pfx_std_os:        byte "std/os/", 0
s_path_std_xkb:      byte "std/os/xkb.asm", 0
s_pfx_std_simd:      byte "std/simd/", 0
s_path_img_x64:      byte "std/gfx/image_abisysv_x64.asm", 0
s_path_m3d_x64:      byte "std/gfx/math3d_abisysv_x64.asm", 0
s_reg_opt_tbl:
	byte "linux", 0
	byte "vm", 0
	byte "start_main", 0
	byte 0
s_reg_data_tbl:
	byte "rodata", 0
	byte "rdata", 0
	byte "data", 0
	byte "bss", 0
	byte "pe_rdata", 0
	byte 0
s_l2_imp_tbl:
	byte "gpu/drm/", 0
	byte "gpu/dxg/", 0
	byte "gpu/backend", 0
	byte "gpu/swapchain", 0
	byte "crypto/random", 0
	byte "host_exe.asm", 0
	byte "term_linux.asm", 0
	byte "driver_amd", 0
	byte "driver_adreno", 0
	byte "driver_intel", 0
	byte "driver_metal", 0
	byte "driver_nvidia", 0
	byte "vk_linux", 0
	byte "vk_win32", 0
	byte "d3d12_win32", 0
	byte "backend_vk13", 0
	byte "backend_d3d12", 0
	byte "backend_metal", 0
	byte "backend_ruby", 0
	byte 0
s_l2_path_pfx_tbl:
	byte "std/gpu/backend", 0
	byte "std/gpu/drm/", 0
	byte "std/gpu/dxg/", 0
	byte "std/gpu/apple/metal_", 0
	byte "std/gfx/backend_", 0
	byte 0
s_l2_path_eq_tbl:
	byte "std/io.asm", 0
	byte "std/host_exe.asm", 0
	byte "std/gpu/swapchain.asm", 0
	byte "std/tui/term_linux.asm", 0
	byte "std/net/https.asm", 0
	byte "std/storage/wal.asm", 0
	byte "std/storage/kkv.asm", 0
	byte "std/crypto/random.asm", 0
	byte "std/crypto/random_linux.asm", 0
	byte "std/crypto/random_darwin.asm", 0
	byte "std/crypto/random_win32.asm", 0
	byte "std/bifrost/auto.asm", 0
	byte "std/bifrost/window_present.asm", 0
	byte "std/gfx/facade.asm", 0
	byte "std/gfx/vk_linux.asm", 0
	byte 0
s_err_no_std:        byte "error: cannot locate std/ directory (pass -S <dir>)\n", 0
s_err_walk_std:      byte "error: failed to read std/ directory\n", 0
s_err_no_mver:       byte "error: missing 'module_version' in ", 0
s_err_bad_mver:      byte "error: invalid or duplicate 'module_version' in ", 0
s_err_man_miss:      byte "error: std/manifest.toml is missing (run 'sapphire std-manifest --write')\n", 0
s_err_man_added:     byte "error: std-manifest mismatch: added ", 0
s_err_man_removed:   byte "error: std-manifest mismatch: removed ", 0
s_err_man_mod:       byte "error: std-manifest mismatch: modified ", 0
s_err_man_hdr:       byte "error: std-manifest mismatch: std/manifest.toml differs from computed manifest\n", 0
s_err_kidx_diff:     byte "error: std/manifest.kidx is out of date (run 'sapphire std-manifest --write')\n", 0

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
// emit_json_asm_err(arg0=target_cstr) — emits JSON assembly failure object to stdout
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
msg_bad_verb:     byte "error: unknown command (expected 'build', 'check', 'advise', 'disassemble'/'disasm', 'expand', 'version', 'std-manifest', 'sign', 'verify', 'inspect', 'status', or 'update')\n", 0
msg_read_err:     byte "error: cannot read input file\n", 0
msg_write_err:      byte "error: cannot write output file\n", 0
msg_macho_sign_err: byte "error: --sign-macho requires an unsigned 64-bit Mach-O executable with __LINKEDIT and headerpad\n", 0

align 4
include once "sys.asm"
align 4
include once "cli.asm"
align 4
include once "toml.asm"
align 4
include once "lexer.asm"
align 4
include once "expr.asm"
align 4
include once "core.asm"
align 4
include once "core_emit.asm"
align 4
include once "core_gc.asm"
align 4
include once "core_decl.asm"
align 4
include once "core_abi.asm"
align 4
include once "shader.asm" as shdr
emit shir.text
emit gpu_ir3.text
emit gpu_ir3_2.text
emit gpu_spv.text
emit gpu_spv2.text
emit gpu_rdna.text
emit gpu_rdna2.text
emit gpu_msl.text
emit gpu_msl2.text
emit gpu_dxil.text
emit gpu_cpu_neon.text
emit gpu_cpu_sse2.text
emit gpu_cpu_avx2.text
emit gpu_eu.text
emit gpu_eu2.text
emit gpu_sass.text
emit gpu_sass64.text
emit blake3.text
emit lz4.text
emit crc.rodata
emit crc.text
emit fe.text
emit s512.rodata
emit s512.text
emit ed25519.rodata
emit ed25519.text
emit exefmt.text
emit exefmt.text_dep0
emit exefmt.text_sig0
emit exe_sign.text
align 4
include once "macho_sign.asm"
align 4
include once "exe_sign_cli.asm"
align 4
include once "exe_ops.asm"
include once "test_runner.asm"
align 4
include once "api.asm"
include once "query.asm"
include once "scaffold.asm"
include once "fix.asm"
include once "serve.asm"
include once "ext.asm"
align 4
include once "frames.asm"
align 4
include once "ieee.asm"
align 4
include once "a64_enc.asm"
align 4
include once "a64_simd.asm"
align 4
include once "a64_dis.asm"
align 4
include once "x86_enc.asm"
align 4
include once "x86_simd.asm"
include once "x86_x87.asm"
align 4
include once "x86_dis.asm"
align 4
include once "elf64_obj.asm"
align 4
include once "macho64_obj.asm"
align 4
include once "coff64_obj.asm"
align 4
include once "exe_emit.asm"
align 4
include once "debug_info.asm"
align 4
include once "advise.asm"
align 4
include once "core_opt.asm"
align 4
include once "advise_contracts.asm"
align 4
include once "advise_rules.asm"
align 4
include once "advise_intent.asm"
align 4
include once "advise_fix.asm"
align 4
include once "advise_fmt.asm"
align 4
include once "advise_lint.asm"
align 4
include once "verify_expr.asm"
align 4
include once "verify_isa.asm"
align 4
include once "verify.asm"
align 4
include once "verify_equiv.asm"
align 4
include once "export.asm" as export_lib

align 8
if_abi darwin_a64
	align 0x4000
end
file_end:
