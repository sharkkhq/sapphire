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
import "std/enc/codec.asm" as codec
import "std/abi/exe.asm" as exe
import "std/exe/exe.asm" as exefmt
import "std/exe/signer.asm" as exe_sign
import "std/hash/crc32c.asm" as crc
import "std/crypto/fe25519.asm" as fe
import "std/crypto/sha512.asm" as s512
import "std/crypto/ed25519.asm" as ed25519
import "std/compress/lz4.asm" as lz4
import "std/ir/semir.asm" as semir
import "src/compiler/ir/builder.asm" as ir_builder
include once "state.asm" as st

// ---- Shared Compiler Constants & Struct Field Offsets (from src/state.asm) ----
SAPPHIRE_VER_MAJOR = st.SAPPHIRE_VER_MAJOR
SAPPHIRE_VER_MINOR = st.SAPPHIRE_VER_MINOR
SAPPHIRE_VER_PATCH = st.SAPPHIRE_VER_PATCH
STDLIB_VER_MAJOR = st.STDLIB_VER_MAJOR
STDLIB_VER_MINOR = st.STDLIB_VER_MINOR
STDLIB_VER_PATCH = st.STDLIB_VER_PATCH
ARCH_X86 = st.ARCH_X86
ARCH_AARCH64 = st.ARCH_AARCH64
ABI_NONE = st.ABI_NONE
ABI_SYSV_X64 = st.ABI_SYSV_X64
ABI_WIN64_X64 = st.ABI_WIN64_X64
ABI_AAPCS64 = st.ABI_AAPCS64
ABI_WIN64_A64 = st.ABI_WIN64_A64
ABI_DARWIN_A64 = st.ABI_DARWIN_A64
ABI_DARWIN_X64 = st.ABI_DARWIN_X64
ABI_WIN32_X86 = st.ABI_WIN32_X86
ABI_SYSV_X86 = st.ABI_SYSV_X86
ABI_COUNT = st.ABI_COUNT
OBJ_ELF = st.OBJ_ELF
OBJ_COFF = st.OBJ_COFF
OBJ_MACHO = st.OBJ_MACHO
RELOC_OP_GOTPC = st.RELOC_OP_GOTPC
RELOC_OP_GOTOFF = st.RELOC_OP_GOTOFF
CT_FLG_HAS_ARGS = st.CT_FLG_HAS_ARGS
CT_FLG_IAT = st.CT_FLG_IAT
CT_FLG_INTERNAL = st.CT_FLG_INTERNAL
CT_STACK_ARGS = st.CT_STACK_ARGS
SM_STDCALL = st.SM_STDCALL
AP_NAME = st.AP_NAME
AP_ARCH = st.AP_ARCH
AP_OBJECT = st.AP_OBJECT
AP_WORD = st.AP_WORD
AP_LONG = st.AP_LONG
AP_STACK_ALIGN = st.AP_STACK_ALIGN
AP_WIDE_ALIGN = st.AP_WIDE_ALIGN
AP_SHADOW = st.AP_SHADOW
AP_RED_ZONE = st.AP_RED_ZONE
AP_INT_ARGS = st.AP_INT_ARGS
AP_FP_ARGS = st.AP_FP_ARGS
AP_VOLATILE_GP = st.AP_VOLATILE_GP
AP_SAVED_GP = st.AP_SAVED_GP
AP_VOLATILE_VEC = st.AP_VOLATILE_VEC
AP_SAVED_VEC = st.AP_SAVED_VEC
AP_SYSCALL_MASK = st.AP_SYSCALL_MASK
AP_ROLES = st.AP_ROLES
AP_SRET_POP = st.AP_SRET_POP
AP_SIZE = st.AP_SIZE
AR_ARGUMENTS = st.AR_ARGUMENTS
AR_SAVED = st.AR_SAVED
AR_RETURNS = st.AR_RETURNS
AR_TEMPORARIES = st.AR_TEMPORARIES
AR_FP_SAVED_FIRST = st.AR_FP_SAVED_FIRST
AR_FP_SAVED_COUNT = st.AR_FP_SAVED_COUNT
AR_FP_RETURNS = st.AR_FP_RETURNS
AR_DEFAULT_PIN = st.AR_DEFAULT_PIN
AR_PIN_COUNT = st.AR_PIN_COUNT
AR_SIZE = st.AR_SIZE
GPU_NONE = st.GPU_NONE
GPU_ADRENO_A7XX = st.GPU_ADRENO_A7XX
GPU_AMD_RDNA2 = st.GPU_AMD_RDNA2
GPU_AMD_RDNA3 = st.GPU_AMD_RDNA3
GPU_SPIRV10 = st.GPU_SPIRV10
GPU_SHADER_IR = st.GPU_SHADER_IR
GPU_APPLE_MSL = st.GPU_APPLE_MSL
GPU_INTEL_XE = st.GPU_INTEL_XE
GPU_NVIDIA_SM80 = st.GPU_NVIDIA_SM80
GPU_NVIDIA_SM30 = st.GPU_NVIDIA_SM30
GPU_NVIDIA_SM35 = st.GPU_NVIDIA_SM35
GPU_NVIDIA_SM50 = st.GPU_NVIDIA_SM50
GPU_INTEL_GEN9 = st.GPU_INTEL_GEN9
GPU_INTEL_GEN12 = st.GPU_INTEL_GEN12
GPU_INTEL_XE2 = st.GPU_INTEL_XE2
GPU_DXIL = st.GPU_DXIL
GPU_CPU_SSE2 = st.GPU_CPU_SSE2
GPU_CPU_AVX2 = st.GPU_CPU_AVX2
GPU_CPU_NEON = st.GPU_CPU_NEON
FMT_RAW = st.FMT_RAW
FMT_OBJECT = st.FMT_OBJECT
FMT_EXE = st.FMT_EXE
OPT_LVL_NONE = st.OPT_LVL_NONE
OPT_LVL_SAFE = st.OPT_LVL_SAFE
OPT_LVL_MAX = st.OPT_LVL_MAX
ALIGN_FILL_NOP = st.ALIGN_FILL_NOP
RELOC_OP_NONE = st.RELOC_OP_NONE
RELOC_OP_LO12 = st.RELOC_OP_LO12
RELOC_OP_GOT = st.RELOC_OP_GOT
RELOC_OP_GOT_LO12 = st.RELOC_OP_GOT_LO12
RELOC_OP_TPREL_HI12 = st.RELOC_OP_TPREL_HI12
RELOC_OP_TPREL_LO12 = st.RELOC_OP_TPREL_LO12
RELOC_OP_GOTPCREL = st.RELOC_OP_GOTPCREL
RELOC_OP_PLT = st.RELOC_OP_PLT
RELOC_OP_TPOFF = st.RELOC_OP_TPOFF
REG_ATTR_ALLOC = st.REG_ATTR_ALLOC
REG_ATTR_WRITE = st.REG_ATTR_WRITE
REG_ATTR_EXEC = st.REG_ATTR_EXEC
REG_ATTR_NOBITS = st.REG_ATTR_NOBITS
REG_ATTR_HAS_REQUIRES = st.REG_ATTR_HAS_REQUIRES
REG_ATTR_RELRO = st.REG_ATTR_RELRO
REG_ATTR_ADDRESS = st.REG_ATTR_ADDRESS
REG_ATTR_ALLOW_SIMD = st.REG_ATTR_ALLOW_SIMD
ADVF_CONTRACTS = st.ADVF_CONTRACTS
ADVF_EXPLAIN = st.ADVF_EXPLAIN
ADVF_INTENT = st.ADVF_INTENT
ADVF_STRICT = st.ADVF_STRICT
ADVF_NO_SIMD = st.ADVF_NO_SIMD
ADVF_LINT = st.ADVF_LINT
ADVF_FMT = st.ADVF_FMT
ADVF_FIX = st.ADVF_FIX
ADVF_UNSAFE = st.ADVF_UNSAFE
ADVF_DIFF = st.ADVF_DIFF
ADVF_ALL_FILES = st.ADVF_ALL_FILES
ADVF_PIN_SAFE = st.ADVF_PIN_SAFE
ADVF_NO_LINT = st.ADVF_NO_LINT
ADVF_NO_FMT = st.ADVF_NO_FMT
ADVF_CHECK_UNEMITTED = st.ADVF_CHECK_UNEMITTED
ADVF_FAILURES_ONLY = st.ADVF_FAILURES_ONLY
ADVF_JSON = st.ADVF_JSON
ADVF_STD_PIN = st.ADVF_STD_PIN
ADVF_FIX_CONTRACTS = st.ADVF_FIX_CONTRACTS
CT_FLG_CLOB_FLAGS = st.CT_FLG_CLOB_FLAGS
CT_FLG_HAS_SMAX = st.CT_FLG_HAS_SMAX
CT_FLG_HAS_SNET = st.CT_FLG_HAS_SNET
CT_FLG_NORETURN = st.CT_FLG_NORETURN
CT_FLG_CALLBACK = st.CT_FLG_CALLBACK
CT_FLG_RAW_ENTRY = st.CT_FLG_RAW_ENTRY
CT_FLG_CALLS_NONE = st.CT_FLG_CALLS_NONE
CT_FLG_ALLOCS_NONE = st.CT_FLG_ALLOCS_NONE
CT_FLG_SYSCALLS_NONE = st.CT_FLG_SYSCALLS_NONE
CT_FLG_HAS_SPILLS = st.CT_FLG_HAS_SPILLS
CT_FLG_TRUSTED = st.CT_FLG_TRUSTED
SYM_BIND_LOCAL = st.SYM_BIND_LOCAL
SYM_BIND_GLOBAL = st.SYM_BIND_GLOBAL
SYM_BIND_WEAK = st.SYM_BIND_WEAK
SYM_VIS_DEFAULT = st.SYM_VIS_DEFAULT
SYM_VIS_HIDDEN = st.SYM_VIS_HIDDEN
SYM_TYPE_NOTYPE = st.SYM_TYPE_NOTYPE
SYM_TYPE_OBJECT = st.SYM_TYPE_OBJECT
SYM_TYPE_FUNC = st.SYM_TYPE_FUNC
CPU_FEAT_ASIMD = st.CPU_FEAT_ASIMD
CPU_FEAT_SSE2 = st.CPU_FEAT_SSE2
CPU_FEAT_SSE41 = st.CPU_FEAT_SSE41
CPU_FEAT_AVX = st.CPU_FEAT_AVX
CPU_FEAT_AVX2 = st.CPU_FEAT_AVX2
CPU_FEAT_FMA3 = st.CPU_FEAT_FMA3
CPU_FEAT_SHANI = st.CPU_FEAT_SHANI
ARENA_SLAB_INIT = st.ARENA_SLAB_INIT
ARENA_SLAB_MIN = st.ARENA_SLAB_MIN
SLAB_HDR_SIZE = st.SLAB_HDR_SIZE
OUT_INIT_CAP = st.OUT_INIT_CAP
ALC_FILE = st.ALC_FILE
ALC_LINE = st.ALC_LINE
ALC_RD = st.ALC_RD
ALC_WR = st.ALC_WR
ALC_WLINE = st.ALC_WLINE
ALC_SLOT = st.ALC_SLOT
ALC_SIZE = st.ALC_SIZE
ST_ARENA_CUR = st.ST_ARENA_CUR
ST_ARENA_END = st.ST_ARENA_END
ST_ARCH = st.ST_ARCH
ST_ORG = st.ST_ORG
ST_HAS_ORG = st.ST_HAS_ORG
ST_ORG_BLOCKED = st.ST_ORG_BLOCKED
ST_ERR_COUNT = st.ST_ERR_COUNT
ST_OUT_BUF = st.ST_OUT_BUF
ST_OUT_LEN = st.ST_OUT_LEN
ST_OUT_CAP = st.ST_OUT_CAP
ST_MODS = st.ST_MODS
ST_MOD_LEN = st.ST_MOD_LEN
ST_MOD_CAP = st.ST_MOD_CAP
ST_SYMS = st.ST_SYMS
ST_SYM_LEN = st.ST_SYM_LEN
ST_SYM_CAP = st.ST_SYM_CAP
ST_STMTS = st.ST_STMTS
ST_STMT_LEN = st.ST_STMT_LEN
ST_STMT_CAP = st.ST_STMT_CAP
ST_PARSE_ORD = st.ST_PARSE_ORD
ST_DIS_BITS = st.ST_DIS_BITS
ST_DIS_SRC = st.ST_DIS_SRC
ST_DIS_FD = st.ST_DIS_FD
ST_TMP_BUF = st.ST_TMP_BUF
ST_CUR_FILE = st.ST_CUR_FILE
ST_CUR_MOD = st.ST_CUR_MOD
ST_CUR_SCOPE = st.ST_CUR_SCOPE
ST_CUR_DOLLAR = st.ST_CUR_DOLLAR
ST_ALLOW_UNRES = st.ST_ALLOW_UNRES
ST_LAYOUT_ONLY = st.ST_LAYOUT_ONLY
ST_MAX_ORD = st.ST_MAX_ORD
ST_HAD_UNRES = st.ST_HAD_UNRES
ST_MCASES = st.ST_MCASES
ST_MCASE_LEN = st.ST_MCASE_LEN
ST_MCASE_CAP = st.ST_MCASE_CAP
ST_NEXT_MID = st.ST_NEXT_MID
ST_INC_DIRS = st.ST_INC_DIRS
ST_INC_LEN = st.ST_INC_LEN
ST_CLI_DEFS = st.ST_CLI_DEFS
ST_CLI_DEF_LEN = st.ST_CLI_DEF_LEN
ST_ASSERTS = st.ST_ASSERTS
ST_ASSERT_LEN = st.ST_ASSERT_LEN
ST_ASSERT_CAP = st.ST_ASSERT_CAP
ST_REGIONS = st.ST_REGIONS
ST_REG_LEN = st.ST_REG_LEN
ST_ACT_REG = st.ST_ACT_REG
ST_DOLLAR_INV = st.ST_DOLLAR_INV
ST_SYM_HT = st.ST_SYM_HT
ST_LOC_HT = st.ST_LOC_HT
ST_MAP_PATH = st.ST_MAP_PATH
ST_LIST_PATH = st.ST_LIST_PATH
ST_DEP_PATH = st.ST_DEP_PATH
ST_DEP_LIST = st.ST_DEP_LIST
ST_DEP_LEN = st.ST_DEP_LEN
ST_DEP_CAP = st.ST_DEP_CAP
ST_ACT_FRAME = st.ST_ACT_FRAME
ST_EVAL_FRAME = st.ST_EVAL_FRAME
ST_NEXT_FRAME = st.ST_NEXT_FRAME
ST_FRAME_CONSTS = st.ST_FRAME_CONSTS
ST_FRAME_CONST_LEN = st.ST_FRAME_CONST_LEN
ST_FRAME_CONST_CAP = st.ST_FRAME_CONST_CAP
ST_OUT_FMT = st.ST_OUT_FMT
ST_EMIT_REG = st.ST_EMIT_REG
ST_EXPORTS = st.ST_EXPORTS
ST_EXPORT_LEN = st.ST_EXPORT_LEN
ST_EV_RSYM = st.ST_EV_RSYM
ST_EV_RREG = st.ST_EV_RREG
ST_EV_RADD = st.ST_EV_RADD
ST_EV_ROP = st.ST_EV_ROP
ST_CUR_STMT_OFF = st.ST_CUR_STMT_OFF
ST_CONTRACTS = st.ST_CONTRACTS
ST_CONTRACT_LEN = st.ST_CONTRACT_LEN
ST_PINS = st.ST_PINS
ST_PIN_LEN = st.ST_PIN_LEN
ST_ADV_FLAGS = st.ST_ADV_FLAGS
ST_ADV_HIDES = st.ST_ADV_HIDES
ST_ADV_HIDE_LEN = st.ST_ADV_HIDE_LEN
ST_ADV_IGNORES = st.ST_ADV_IGNORES
ST_ADV_IGNORE_LEN = st.ST_ADV_IGNORE_LEN
ST_CB_FIELDS = st.ST_CB_FIELDS
ST_CB_FIELD_LEN = st.ST_CB_FIELD_LEN
ST_COLLECT_ADV = st.ST_COLLECT_ADV
ST_DIAG_QUIET = st.ST_DIAG_QUIET
ST_EVAL_REGION = st.ST_EVAL_REGION
ST_SHADERS = st.ST_SHADERS
ST_SHADER_LEN = st.ST_SHADER_LEN
ST_SHADER_CAP = st.ST_SHADER_CAP
ST_SHOW_EXPAND = st.ST_SHOW_EXPAND
ST_MARMS = st.ST_MARMS
ST_MARM_LEN = st.ST_MARM_LEN
ST_ABI = st.ST_ABI
ST_ABI_NAME = st.ST_ABI_NAME
ST_ARCH_EXPLICIT = st.ST_ARCH_EXPLICIT
ST_INC_LOGICAL = st.ST_INC_LOGICAL
ST_GPU = st.ST_GPU
ST_GPU_NAME = st.ST_GPU_NAME
ST_GC_ENABLED = st.ST_GC_ENABLED
ST_GC_KEPT = st.ST_GC_KEPT
ST_GC_PRUNED = st.ST_GC_PRUNED
ST_GC_STMTS_RM = st.ST_GC_STMTS_RM
ST_DEFOGGER_PATH = st.ST_DEFOGGER_PATH
ST_CUR_EXP = st.ST_CUR_EXP
ST_EXP_BUF = st.ST_EXP_BUF
ST_EXP_LEN = st.ST_EXP_LEN
ST_EXP_CAP = st.ST_EXP_CAP
ST_FRAMES_BUF = st.ST_FRAMES_BUF
ST_FRAMES_LEN = st.ST_FRAMES_LEN
ST_DFG_RANGES = st.ST_DFG_RANGES
ST_DFG_RLEN = st.ST_DFG_RLEN
ST_DFG_RCAP = st.ST_DFG_RCAP
ST_DFG_RESV = st.ST_DFG_RESV
ST_DFG_RESV_LEN = st.ST_DFG_RESV_LEN
ST_DFG_ELF = st.ST_DFG_ELF
ST_PMAP_OLD = st.ST_PMAP_OLD
ST_PMAP_NEW = st.ST_PMAP_NEW
ST_PMAP_LEN = st.ST_PMAP_LEN
ST_DFG_SHADERS = st.ST_DFG_SHADERS
ST_DFG_SHLEN = st.ST_DFG_SHLEN
ST_DFG_SHCAP = st.ST_DFG_SHCAP
ST_DFG_FLC = st.ST_DFG_FLC
ST_PCHKS = st.ST_PCHKS
ST_PCHK_LEN = st.ST_PCHK_LEN
ST_PCHK_CAP = st.ST_PCHK_CAP
ST_EXPAND_NOTES = st.ST_EXPAND_NOTES
ST_EXPAND_NOTE_LEN = st.ST_EXPAND_NOTE_LEN
ST_EXPAND_NOTE_CAP = st.ST_EXPAND_NOTE_CAP
ST_EVAL_GEN = st.ST_EVAL_GEN
ST_PROJ_ROOT = st.ST_PROJ_ROOT
ST_CONFIG_PATH = st.ST_CONFIG_PATH
ST_STD_DIR = st.ST_STD_DIR
ST_PKG_NAMES = st.ST_PKG_NAMES
ST_PKG_PATHS = st.ST_PKG_PATHS
ST_PKG_LEN = st.ST_PKG_LEN
ST_PKG_CAP = st.ST_PKG_CAP
ST_PKG_MANIFESTS = st.ST_PKG_MANIFESTS
ST_PKG_MANIFEST_LEN = st.ST_PKG_MANIFEST_LEN
ST_PKG_MANIFEST_CAP = st.ST_PKG_MANIFEST_CAP
ST_CUR_PKG_MANIFEST = st.ST_CUR_PKG_MANIFEST
ST_CUR_IMPORT_LINE = st.ST_CUR_IMPORT_LINE
ST_LINK_PLANS = st.ST_LINK_PLANS
ST_LINK_LEN = st.ST_LINK_LEN
ST_LINK_CAP = st.ST_LINK_CAP
ST_LINK_REPORT_PATH = st.ST_LINK_REPORT_PATH
ST_PROJ_DEFAULT = st.ST_PROJ_DEFAULT
ST_TOOLS_HYDRO = st.ST_TOOLS_HYDRO
ST_TOOLS_UNOWN = st.ST_TOOLS_UNOWN
ST_PROJ_MANIFEST = st.ST_PROJ_MANIFEST
ST_CACHE_DIR = st.ST_CACHE_DIR
ST_CACHE_FLAGS = st.ST_CACHE_FLAGS
ST_JOBS = st.ST_JOBS
ST_OPT_FACTS = st.ST_OPT_FACTS
ST_OPT_SKIPPED = st.ST_OPT_SKIPPED
ST_CACHE_STATUS = st.ST_CACHE_STATUS
ST_CACHE_REBUILT_FNS = st.ST_CACHE_REBUILT_FNS
ST_CACHE_REUSED_FNS = st.ST_CACHE_REUSED_FNS
ST_CACHE_REPROVED = st.ST_CACHE_REPROVED
ST_CACHE_PROOF_HITS = st.ST_CACHE_PROOF_HITS
ST_CACHE_MISS_REASON = st.ST_CACHE_MISS_REASON
ST_MOD_IFACES = st.ST_MOD_IFACES
ST_MOD_IFACE_LEN = st.ST_MOD_IFACE_LEN
ST_MOD_IFACE_CAP = st.ST_MOD_IFACE_CAP
ST_HYDRO_LOWER_MODE = st.ST_HYDRO_LOWER_MODE
ST_GEN_ASM_BYTES = st.ST_GEN_ASM_BYTES
ST_GEN_PARSE_ENTRIES = st.ST_GEN_PARSE_ENTRIES
ST_HANDWRITTEN_PARSE_ENTRIES = st.ST_HANDWRITTEN_PARSE_ENTRIES
ST_DIRECT_HYDRO_MODS = st.ST_DIRECT_HYDRO_MODS
ST_CUR_SRC_ORIGIN = st.ST_CUR_SRC_ORIGIN
ST_LOWER_STATS_FLAGS = st.ST_LOWER_STATS_FLAGS
ST_IR_PLANS = st.ST_IR_PLANS
ST_IR_PLAN_LEN = st.ST_IR_PLAN_LEN
ST_IR_PLAN_CAP = st.ST_IR_PLAN_CAP
ST_CROSS_CHECK = st.ST_CROSS_CHECK
ST_EMIT_VAPOR = st.ST_EMIT_VAPOR
ST_SOLVER_BUDGET = st.ST_SOLVER_BUDGET
ST_SOLVER_ID = st.ST_SOLVER_ID
ST_CACHE_LOWERED_FNS = st.ST_CACHE_LOWERED_FNS
ST_CACHE_ENCODED_FNS = st.ST_CACHE_ENCODED_FNS
ST_CACHE_RELINKED_FNS = st.ST_CACHE_RELINKED_FNS
ST_CACHE_IMG_HIT = st.ST_CACHE_IMG_HIT
ST_CACHE_FRAG_HITS = st.ST_CACHE_FRAG_HITS
ST_CACHE_FRAG_MISSES = st.ST_CACHE_FRAG_MISSES
ST_CACHE_FN_LOG = st.ST_CACHE_FN_LOG
ST_CACHE_FN_LOG_LEN = st.ST_CACHE_FN_LOG_LEN
ST_CACHE_FN_LOG_CAP = st.ST_CACHE_FN_LOG_CAP
ST_NEG_PROBES = st.ST_NEG_PROBES
ST_NEG_PROBE_LEN = st.ST_NEG_PROBE_LEN
ST_NEG_PROBE_CAP = st.ST_NEG_PROBE_CAP
ST_FRAG_CAPS = st.ST_FRAG_CAPS
ST_FRAG_CAP_LEN = st.ST_FRAG_CAP_LEN
ST_FRAG_CAP_CAP = st.ST_FRAG_CAP_CAP
ST_PAR_FN_WORKERS = st.ST_PAR_FN_WORKERS
ST_CACHE_REPORT_PATH = st.ST_CACHE_REPORT_PATH
SRC_ORIGIN_HANDWRITTEN = st.SRC_ORIGIN_HANDWRITTEN
SRC_ORIGIN_GENERATED = st.SRC_ORIGIN_GENERATED
SRC_ORIGIN_DIRECT_TYPED = st.SRC_ORIGIN_DIRECT_TYPED
HYDRO_LOWER_DIRECT = st.HYDRO_LOWER_DIRECT
HYDRO_LOWER_LEGACY_TEXT = st.HYDRO_LOWER_LEGACY_TEXT
HYDRO_LOWER_DIRECT_STRICT = st.HYDRO_LOWER_DIRECT_STRICT
CACHEF_DISABLED = st.CACHEF_DISABLED
CACHEF_FORCE_ALL_PASSES = st.CACHEF_FORCE_ALL_PASSES
CACHEF_EXPLAIN = st.CACHEF_EXPLAIN
CACHEF_SCHED_REVERSE = st.CACHEF_SCHED_REVERSE
CACHEF_NO_IMG_CACHE = st.CACHEF_NO_IMG_CACHE
CACHEF_REPORT = st.CACHEF_REPORT
OPTF_HAS_SUGAR = st.OPTF_HAS_SUGAR
OPTF_HAS_CALLS = st.OPTF_HAS_CALLS
OPTF_HAS_BRANCHES = st.OPTF_HAS_BRANCHES
OPTF_HAS_HIGH_REGS = st.OPTF_HAS_HIGH_REGS
OPTF_HAS_LOOPS = st.OPTF_HAS_LOOPS
OPTF_HAS_STACK_MEM = st.OPTF_HAS_STACK_MEM
OPTSKIP_INLINE = st.OPTSKIP_INLINE
OPTSKIP_PEEPHOLE = st.OPTSKIP_PEEPHOLE
OPTSKIP_BRANCH_INV = st.OPTSKIP_BRANCH_INV
OPTSKIP_JUMP_THREAD = st.OPTSKIP_JUMP_THREAD
OPTSKIP_LOWREG = st.OPTSKIP_LOWREG
OPTSKIP_CFG = st.OPTSKIP_CFG
OPTSKIP_MACHINE_REWRITE = st.OPTSKIP_MACHINE_REWRITE
CSTAT_NONE = st.CSTAT_NONE
CSTAT_HIT = st.CSTAT_HIT
CSTAT_MISS_ABSENT = st.CSTAT_MISS_ABSENT
CSTAT_MISS_INPUT = st.CSTAT_MISS_INPUT
CSTAT_MISS_TARGET = st.CSTAT_MISS_TARGET
CSTAT_MISS_CORRUPT = st.CSTAT_MISS_CORRUPT
CSTAT_DISABLED = st.CSTAT_DISABLED
CSTAT_PARTIAL_RELOC = st.CSTAT_PARTIAL_RELOC
CSTAT_FRAG_HIT = st.CSTAT_FRAG_HIT
FIX_NONE = st.FIX_NONE
FIX_X64_REL32 = st.FIX_X64_REL32
FIX_X64_RIP32 = st.FIX_X64_RIP32
FIX_X64_ABS64 = st.FIX_X64_ABS64
FIX_A64_BL26 = st.FIX_A64_BL26
FIX_A64_B26 = st.FIX_A64_B26
FIX_A64_COND19 = st.FIX_A64_COND19
FIX_A64_ADRP21 = st.FIX_A64_ADRP21
FIX_A64_ADD_LO12 = st.FIX_A64_ADD_LO12
FIX_A64_ADR21 = st.FIX_A64_ADR21
FIX_A64_LDR19 = st.FIX_A64_LDR19
FIX_DATA_ABS64 = st.FIX_DATA_ABS64
CFN_ACT_REUSED = st.CFN_ACT_REUSED
CFN_ACT_LOWERED = st.CFN_ACT_LOWERED
CFN_ACT_RELINKED = st.CFN_ACT_RELINKED
CFN_ACT_REPROVED = st.CFN_ACT_REPROVED
CFN_ACT_PROOF_HIT = st.CFN_ACT_PROOF_HIT
PM_DIR = st.PM_DIR
PM_PATH = st.PM_PATH
PM_SAPPHIRE = st.PM_SAPPHIRE
PM_HYDRO = st.PM_HYDRO
PM_PARENT = st.PM_PARENT
PM_STATE = st.PM_STATE
PM_FIRST = st.PM_FIRST
PM_LIMIT = st.PM_LIMIT
PM_ENTRY = st.PM_ENTRY
PM_SIZE = st.PM_SIZE
PM_ST_NEW = st.PM_ST_NEW
PM_ST_LOADING = st.PM_ST_LOADING
PM_ST_LOADED = st.PM_ST_LOADED
LR_MOD = st.LR_MOD
LR_NAME = st.LR_NAME
LR_FILE = st.LR_FILE
LR_LINE = st.LR_LINE
LR_SYM = st.LR_SYM
LR_SEQ = st.LR_SEQ
LR_SIZE = st.LR_SIZE
LI_RID = st.LI_RID
LI_MOD = st.LI_MOD
LI_PARENT = st.LI_PARENT
LI_ROOT = st.LI_ROOT
LI_REF_FILE = st.LI_REF_FILE
LI_REF_LINE = st.LI_REF_LINE
LI_REF_SYM = st.LI_REF_SYM
LI_FROM_SYM = st.LI_FROM_SYM
LI_DUP = st.LI_DUP
LI_CLASS = st.LI_CLASS
LI_EXPLICIT = st.LI_EXPLICIT
LI_EMITTED = st.LI_EMITTED
LI_SEQ = st.LI_SEQ
LI_SIZE = st.LI_SIZE
LP_NAME = st.LP_NAME
LP_FILE = st.LP_FILE
LP_LINE = st.LP_LINE
LP_BUILT = st.LP_BUILT
LP_FAILED = st.LP_FAILED
LP_ROOTS = st.LP_ROOTS
LP_ROOT_LEN = st.LP_ROOT_LEN
LP_ROOT_CAP = st.LP_ROOT_CAP
LP_ITEMS = st.LP_ITEMS
LP_ITEM_LEN = st.LP_ITEM_LEN
LP_ITEM_CAP = st.LP_ITEM_CAP
LP_CHAIN = st.LP_CHAIN
LP_SIZE = st.LP_SIZE
LINK_CLS_TEXT = st.LINK_CLS_TEXT
LINK_CLS_RODATA = st.LINK_CLS_RODATA
LINK_CLS_DATA = st.LINK_CLS_DATA
LINK_CLS_BSS = st.LINK_CLS_BSS
ST_FUZZ_COV = st.ST_FUZZ_COV
ST_FUZZ_COV_ID = st.ST_FUZZ_COV_ID
ST_DFG_HLOCS = st.ST_DFG_HLOCS
ST_DFG_HLOC_LEN = st.ST_DFG_HLOC_LEN
ST_DFG_HLOC_CAP = st.ST_DFG_HLOC_CAP
ST_DFG_HLOCALS = st.ST_DFG_HLOCALS
ST_DFG_HLOCAL_LEN = st.ST_DFG_HLOCAL_LEN
ST_DFG_HLOCAL_CAP = st.ST_DFG_HLOCAL_CAP
ST_EXPAND_OUT = st.ST_EXPAND_OUT
ST_EXE_CTX = st.ST_EXE_CTX
ST_AL_CLOBS = st.ST_AL_CLOBS
ST_AL_CLOB_LEN = st.ST_AL_CLOB_LEN
ST_SLAB_HEAD = st.ST_SLAB_HEAD
ST_OUT_MMAP = st.ST_OUT_MMAP
ST_CWD_CACHE = st.ST_CWD_CACHE
ST_INTERN_TBL = st.ST_INTERN_TBL
ST_LEX_SCRATCH = st.ST_LEX_SCRATCH
ST_LEX_SCRATCH_CAP = st.ST_LEX_SCRATCH_CAP
ST_LEX_SCRATCH1 = st.ST_LEX_SCRATCH1
ST_LEX_SCRATCH1_CAP = st.ST_LEX_SCRATCH1_CAP
ST_DO_SCRATCH = st.ST_DO_SCRATCH
ST_DO_SCRATCH_CAP = st.ST_DO_SCRATCH_CAP
ST_EMBED_SRC = st.ST_EMBED_SRC
ST_INCBINS = st.ST_INCBINS
ST_INCBIN_LEN = st.ST_INCBIN_LEN
ST_INCBIN_CAP = st.ST_INCBIN_CAP
ST_EXE_IS_LIB = st.ST_EXE_IS_LIB
ST_EXE_LIB_ID = st.ST_EXE_LIB_ID
ST_LIB_IMPS = st.ST_LIB_IMPS
ST_LIB_IMP_LEN = st.ST_LIB_IMP_LEN
ST_LIB_IMP_CAP = st.ST_LIB_IMP_CAP
ST_LIB_SLOTS = st.ST_LIB_SLOTS
ST_LIB_SLOT_LEN = st.ST_LIB_SLOT_LEN
ST_LIB_SLOT_CAP = st.ST_LIB_SLOT_CAP
ST_EXPORT_CAP = st.ST_EXPORT_CAP
ST_CONTRACT_CAP = st.ST_CONTRACT_CAP
ST_REG_CAP = st.ST_REG_CAP
ST_CONTRACT_STEPS = st.ST_CONTRACT_STEPS
ST_STDIN_BUF = st.ST_STDIN_BUF
ST_STDIN_LEN = st.ST_STDIN_LEN
ST_ONLY_SYMS = st.ST_ONLY_SYMS
ST_ONLY_LEN = st.ST_ONLY_LEN
ST_ONLY_CAP = st.ST_ONLY_CAP
ST_BASE_DIR = st.ST_BASE_DIR
ST_CLI_PINS = st.ST_CLI_PINS
ST_CLI_PIN_LEN = st.ST_CLI_PIN_LEN
ST_CLI_PIN_CAP = st.ST_CLI_PIN_CAP
ST_LAST_ERR_FILE = st.ST_LAST_ERR_FILE
ST_LAST_ERR_LINE = st.ST_LAST_ERR_LINE
ST_LAST_ERR_MSG = st.ST_LAST_ERR_MSG
ST_QUERY_LINE = st.ST_QUERY_LINE
ST_QUERY_OUT = st.ST_QUERY_OUT
ST_MOD_ALIAS_HT = st.ST_MOD_ALIAS_HT
ST_MOD_ALIAS_MASK = st.ST_MOD_ALIAS_MASK
ST_MOD_ALIAS_CNT = st.ST_MOD_ALIAS_CNT
ST_CT_HT = st.ST_CT_HT
ST_CT_HT_MASK = st.ST_CT_HT_MASK
ST_ADV_CTX_OUT = st.ST_ADV_CTX_OUT
ST_SYM_HT_MASK = st.ST_SYM_HT_MASK
ST_LOC_HT_MASK = st.ST_LOC_HT_MASK
ST_SYM_HT_CNT = st.ST_SYM_HT_CNT
ST_LOC_HT_CNT = st.ST_LOC_HT_CNT
ST_OPT_LEVEL = st.ST_OPT_LEVEL
ST_OPT_APPLIED = st.ST_OPT_APPLIED
ST_PROVE_CLAUSES = st.ST_PROVE_CLAUSES
ST_PROVE_CLAUSE_LEN = st.ST_PROVE_CLAUSE_LEN
ST_PROVE_CLAUSE_CAP = st.ST_PROVE_CLAUSE_CAP
ST_PROVE_ANNOTS = st.ST_PROVE_ANNOTS
ST_PROVE_ANNOT_LEN = st.ST_PROVE_ANNOT_LEN
ST_PROVE_ANNOT_CAP = st.ST_PROVE_ANNOT_CAP
ST_DLLEXPORT = st.ST_DLLEXPORT
ST_PROJ_NAME = st.ST_PROJ_NAME
ST_PROJ_TARGETS = st.ST_PROJ_TARGETS
ST_PROJ_OPT = st.ST_PROJ_OPT
ST_PROJ_PRUNE = st.ST_PROJ_PRUNE
ST_PROJ_GPU = st.ST_PROJ_GPU
ST_PROJ_INCLUDE = st.ST_PROJ_INCLUDE
ST_CHK_PROFILE = st.ST_CHK_PROFILE
ST_CHK_FLAGS_SET = st.ST_CHK_FLAGS_SET
ST_CHK_FLAGS_VAL = st.ST_CHK_FLAGS_VAL
ST_BIN_TBL = st.ST_BIN_TBL
ST_BIN_LEN = st.ST_BIN_LEN
ST_BIN_CAP = st.ST_BIN_CAP
ST_CHK_MAX_STEPS = st.ST_CHK_MAX_STEPS
ST_SIZE = st.ST_SIZE
MAM_FILE = st.MAM_FILE
MAM_LINE = st.MAM_LINE
MAM_CMP_START = st.MAM_CMP_START
MAM_BODY_START = st.MAM_BODY_START
MAM_BODY_END = st.MAM_BODY_END
MAM_HAS_EXIT = st.MAM_HAS_EXIT
MAM_EXIT_IDX = st.MAM_EXIT_IDX
MAM_MOD = st.MAM_MOD
MAM_SIZE = st.MAM_SIZE
CT_MOD = st.CT_MOD
CT_NAME = st.CT_NAME
CT_FILE = st.CT_FILE
CT_LINE = st.CT_LINE
CT_IN_MASK = st.CT_IN_MASK
CT_IN_VEC = st.CT_IN_VEC
CT_OUT_MASK = st.CT_OUT_MASK
CT_OUT_VEC = st.CT_OUT_VEC
CT_CLOB_MASK = st.CT_CLOB_MASK
CT_CLOB_VEC = st.CT_CLOB_VEC
CT_FLAGS = st.CT_FLAGS
CT_STACK_MAX = st.CT_STACK_MAX
CT_STACK_NET = st.CT_STACK_NET
CT_SPILLS_MAX = st.CT_SPILLS_MAX
CT_SIZE = st.CT_SIZE
PC_REQUIRES = st.PC_REQUIRES
PC_ENSURES = st.PC_ENSURES
PC_READS = st.PC_READS
PC_WRITES = st.PC_WRITES
PC_DISJOINT = st.PC_DISJOINT
PCL_CT_IDX = st.PCL_CT_IDX
PCL_KIND = st.PCL_KIND
PCL_FILE = st.PCL_FILE
PCL_LINE = st.PCL_LINE
PCL_TEXT = st.PCL_TEXT
PCL_MOD = st.PCL_MOD
PCL_SIZE = st.PCL_SIZE
PA_INVARIANT = st.PA_INVARIANT
PA_ASSERT = st.PA_ASSERT
PA_ASSUME = st.PA_ASSUME
PA_DECREASES = st.PA_DECREASES
PA_SECRET = st.PA_SECRET
PA_SECRET_MEM = st.PA_SECRET_MEM
PAN_FILE = st.PAN_FILE
PAN_LINE = st.PAN_LINE
PAN_KIND = st.PAN_KIND
PAN_TEXT = st.PAN_TEXT
PAN_SIZE = st.PAN_SIZE
PROVEF_EQUIV = st.PROVEF_EQUIV
PROVEF_CHECK_MEM = st.PROVEF_CHECK_MEM
PROVEF_CHECK_ARITH = st.PROVEF_CHECK_ARITH
PROVEF_CHECK_CT = st.PROVEF_CHECK_CT
PROVEF_TRANS_VAL = st.PROVEF_TRANS_VAL
PROVEF_PROFILE_VERIFIED = st.PROVEF_PROFILE_VERIFIED
AI_IGN_FILE = st.AI_IGN_FILE
AI_IGN_LINE = st.AI_IGN_LINE
AI_IGN_TEXT = st.AI_IGN_TEXT
AI_IGN_SIZE = st.AI_IGN_SIZE
CBF_MOD = st.CBF_MOD
CBF_SNAME = st.CBF_SNAME
CBF_FNAME = st.CBF_FNAME
CBF_OFF = st.CBF_OFF
CBF_FILE = st.CBF_FILE
CBF_LINE = st.CBF_LINE
CBF_TEXT = st.CBF_TEXT
CBF_SIZE = st.CBF_SIZE
RG_MOD = st.RG_MOD
RG_NAME = st.RG_NAME
RG_EMITTED = st.RG_EMITTED
RG_STMTS = st.RG_STMTS
RG_STMT_LEN = st.RG_STMT_LEN
RG_STMT_CAP = st.RG_STMT_CAP
RG_ASSERTS = st.RG_ASSERTS
RG_ASRT_LEN = st.RG_ASRT_LEN
RG_ASRT_CAP = st.RG_ASRT_CAP
RG_MCASES = st.RG_MCASES
RG_MCASE_LEN = st.RG_MCASE_LEN
RG_MCASE_CAP = st.RG_MCASE_CAP
RG_REQS = st.RG_REQS
RG_ALIGN = st.RG_ALIGN
RG_HAS_ATTRS = st.RG_HAS_ATTRS
RG_ATTRS = st.RG_ATTRS
RG_FROM_IMP = st.RG_FROM_IMP
RG_DATA_BUF = st.RG_DATA_BUF
RG_DATA_LEN = st.RG_DATA_LEN
RG_RELOCS = st.RG_RELOCS
RG_RELOC_LEN = st.RG_RELOC_LEN
RG_ADDR_EXPR = st.RG_ADDR_EXPR
RG_ADDR_MOD = st.RG_ADDR_MOD
RG_ADDR_SCOPE = st.RG_ADDR_SCOPE
RG_PARAMS = st.RG_PARAMS
RG_PARAM_LEN = st.RG_PARAM_LEN
RG_MARMS = st.RG_MARMS
RG_MARM_LEN = st.RG_MARM_LEN
RG_RELOC_CAP = st.RG_RELOC_CAP
RG_LINK_START = st.RG_LINK_START
RG_LINK_END = st.RG_LINK_END
RG_LINK_EMITS = st.RG_LINK_EMITS
RG_GC_OWNER = st.RG_GC_OWNER
RG_SIZE = st.RG_SIZE
RP_NAME = st.RP_NAME
RP_DEFAULT = st.RP_DEFAULT
RP_ARG = st.RP_ARG
RP_ARG_MOD = st.RP_ARG_MOD
RP_ARG_SCOPE = st.RP_ARG_SCOPE
RP_ARG_REGION = st.RP_ARG_REGION
RP_EVAL = st.RP_EVAL
RP_SIZE = st.RP_SIZE
ED_MOD = st.ED_MOD
ED_NAME = st.ED_NAME
ED_META = st.ED_META
ED_FILE = st.ED_FILE
ED_LINE = st.ED_LINE
ED_SIZE = st.ED_SIZE
OR_OFFSET = st.OR_OFFSET
OR_TYPE = st.OR_TYPE
OR_SYM = st.OR_SYM
OR_ADDEND = st.OR_ADDEND
OR_SIZE = st.OR_SIZE
MC_MID = st.MC_MID
MC_MOD = st.MC_MOD
MC_SCOPE = st.MC_SCOPE
MC_IS_ZERO = st.MC_IS_ZERO
MC_EXPR = st.MC_EXPR
MC_LINE = st.MC_LINE
MC_FILE = st.MC_FILE
MC_STMT_IDX = st.MC_STMT_IDX
MC_SIZE = st.MC_SIZE
AS_MOD = st.AS_MOD
AS_SCOPE = st.AS_SCOPE
AS_STMT = st.AS_STMT
AS_LHS = st.AS_LHS
AS_OP = st.AS_OP
AS_RHS = st.AS_RHS
AS_LINE = st.AS_LINE
AS_FILE = st.AS_FILE
AS_SIZE = st.AS_SIZE
TOK_EOF = st.TOK_EOF
TOK_NEWLINE = st.TOK_NEWLINE
TOK_IDENT = st.TOK_IDENT
TOK_DOT_IDENT = st.TOK_DOT_IDENT
TOK_INT = st.TOK_INT
TOK_STRING = st.TOK_STRING
TOK_DOLLAR = st.TOK_DOLLAR
TOK_COLON = st.TOK_COLON
TOK_COMMA = st.TOK_COMMA
TOK_LBRACKET = st.TOK_LBRACKET
TOK_RBRACKET = st.TOK_RBRACKET
TOK_LPAREN = st.TOK_LPAREN
TOK_RPAREN = st.TOK_RPAREN
TOK_PLUS = st.TOK_PLUS
TOK_MINUS = st.TOK_MINUS
TOK_STAR = st.TOK_STAR
TOK_TILDE = st.TOK_TILDE
TOK_AMP = st.TOK_AMP
TOK_CARET = st.TOK_CARET
TOK_PIPE = st.TOK_PIPE
TOK_SHL = st.TOK_SHL
TOK_SHR = st.TOK_SHR
TOK_EQ = st.TOK_EQ
TOK_DOT = st.TOK_DOT
TOK_HASH = st.TOK_HASH
TOK_BANG = st.TOK_BANG
TOK_EQEQ = st.TOK_EQEQ
TOK_NEQ = st.TOK_NEQ
TOK_AT = st.TOK_AT
TOK_LT = st.TOK_LT
TOK_LE = st.TOK_LE
TOK_GT = st.TOK_GT
TOK_GE = st.TOK_GE
TOK_PLUSEQ = st.TOK_PLUSEQ
TOK_MINUSEQ = st.TOK_MINUSEQ
TOK_AMPEQ = st.TOK_AMPEQ
TOK_PIPEEQ = st.TOK_PIPEEQ
TOK_SHLEQ = st.TOK_SHLEQ
TOK_SHREQ = st.TOK_SHREQ
TOK_FLOAT = st.TOK_FLOAT
TOK_LBRACE = st.TOK_LBRACE
TOK_RBRACE = st.TOK_RBRACE
TOK_STAREQ = st.TOK_STAREQ
TOK_ASHREQ = st.TOK_ASHREQ
TOK_COLONEQ = st.TOK_COLONEQ
TOK_CARETEQ = st.TOK_CARETEQ
TK_KIND = st.TK_KIND
TK_LINE = st.TK_LINE
TK_TEXT = st.TK_TEXT
TK_LO = st.TK_LO
TK_HI = st.TK_HI
TK_SIZE = st.TK_SIZE
EXPR_INT = st.EXPR_INT
EXPR_DOLLAR = st.EXPR_DOLLAR
EXPR_SYM = st.EXPR_SYM
EXPR_LOCAL = st.EXPR_LOCAL
EXPR_QUAL = st.EXPR_QUAL
EXPR_UNARY = st.EXPR_UNARY
EXPR_BINARY = st.EXPR_BINARY
EXPR_PRIV_SYM = st.EXPR_PRIV_SYM
EXPR_RELOC = st.EXPR_RELOC
EX_KIND = st.EX_KIND
EX_LINE = st.EX_LINE
EX_LO = st.EX_LO
EX_HI = st.EX_HI
EX_A = st.EX_A
EX_B = st.EX_B
EX_OP = st.EX_OP
EX_FILE = st.EX_FILE
EX_SIZE = st.EX_SIZE
EVF_ADDR = st.EVF_ADDR
EVF_LABEL_DEP = st.EVF_LABEL_DEP
EVF_UNRES = st.EVF_UNRES
MOD_PATH = st.MOD_PATH
MOD_NORM = st.MOD_NORM
MOD_NAME = st.MOD_NAME
MOD_SRC = st.MOD_SRC
MOD_IN_STACK = st.MOD_IN_STACK
MOD_ALIASES = st.MOD_ALIASES
MOD_FLAGS = st.MOD_FLAGS
MOD_SIZE = st.MOD_SIZE
MODF_UNIT = st.MODF_UNIT
MODF_HAS_VER = st.MODF_HAS_VER
MA_NAME = st.MA_NAME
MA_TARGET = st.MA_TARGET
MA_NEXT = st.MA_NEXT
MA_SIZE = st.MA_SIZE
SYM_LABEL = st.SYM_LABEL
SYM_LOCAL_LABEL = st.SYM_LOCAL_LABEL
SYM_CONST = st.SYM_CONST
SYM_PRIVATE_LABEL = st.SYM_PRIVATE_LABEL
SYM_EXTERN = st.SYM_EXTERN
SYM_ALIAS = st.SYM_ALIAS
SM_KIND = st.SM_KIND
SM_NAME = st.SM_NAME
SM_MOD = st.SM_MOD
SM_PARENT = st.SM_PARENT
SM_FILE = st.SM_FILE
SM_LINE = st.SM_LINE
SM_ORDER = st.SM_ORDER
SM_ADDR = st.SM_ADDR
SM_ADDR_DEF = st.SM_ADDR_DEF
SM_EVAL_ST = st.SM_EVAL_ST
SM_CACHE_LO = st.SM_CACHE_LO
SM_CACHE_HI = st.SM_CACHE_HI
SM_CACHE_FLG = st.SM_CACHE_FLG
SM_REG_IDX = st.SM_REG_IDX
SM_OBJ_META = st.SM_OBJ_META
SM_SYM_SIZE = st.SM_SYM_SIZE
SM_SIZE = st.SM_SIZE
STMT_LABEL = st.STMT_LABEL
STMT_ANCHOR = st.STMT_ANCHOR
STMT_DATA = st.STMT_DATA
STMT_FILL = st.STMT_FILL
STMT_ALIGN = st.STMT_ALIGN
STMT_PADTO = st.STMT_PADTO
STMT_RESERVE = st.STMT_RESERVE
STMT_INSN = st.STMT_INSN
STMT_EMIT_REG = st.STMT_EMIT_REG
STMT_FRAG = st.STMT_FRAG
SN_KIND = st.SN_KIND
SN_FILE = st.SN_FILE
SN_LINE = st.SN_LINE
SN_MOD = st.SN_MOD
SN_SCOPE = st.SN_SCOPE
SN_BITS = st.SN_BITS
SN_OFFSET = st.SN_OFFSET
SN_SIZE_B = st.SN_SIZE_B
SN_ARG1 = st.SN_ARG1
SN_ARG2 = st.SN_ARG2
SN_ARG3 = st.SN_ARG3
SN_SRC_REG = st.SN_SRC_REG
SN_FRAME_ID = st.SN_FRAME_ID
SN_SUGAR = st.SN_SUGAR
SN_MECH_CALL = st.SN_MECH_CALL
SN_EXP_ID = st.SN_EXP_ID
SN_FLAGS = st.SN_FLAGS
SNF_RDX_SCOPE = st.SNF_RDX_SCOPE
SNF_ALIAS_REFS_SHIFT = st.SNF_ALIAS_REFS_SHIFT
SNF_ALIAS_FIRST_SHIFT = st.SNF_ALIAS_FIRST_SHIFT
SNF_ABI_GUARDED = st.SNF_ABI_GUARDED
SN_SIZE = st.SN_SIZE
DI_KIND = st.DI_KIND
DI_LINE = st.DI_LINE
DI_PTR = st.DI_PTR
DI_LEN = st.DI_LEN
DI_SIZE = st.DI_SIZE
IB_PATH = st.IB_PATH
IB_DATA = st.IB_DATA
IB_LEN = st.IB_LEN
IB_MOD = st.IB_MOD
IB_SIZE = st.IB_SIZE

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

// ---- Host Entry (called from spine._start with arg0=argc, arg1=argv, state=State*) ----
align 4
host_main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let s_argc @ abi.s0, s_argv @ abi.s1, verb @ abi.s2, in_path @ abi.s3, out_path @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cfg: u64, dis_buf: u64, dis_len: u64, snap: u64, ti: u64, ntgts: u64, overall_rc: u64, sv_obuf: u64, sv_ocap: u64, sv_ommap: u64), align 16
			s_argc = a0
			s_argv = a1
			invoke sys.native_envp
			a0 := r0
			invoke cli.capture_solver_env

			if s_argc <s 2 then
				a0 = 1
				invoke cli.print_usage
				a0 = 0
				invoke sys.exit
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

			t1 := verb
			t1 &= cli.VERB_HELP_ALL
			if t1 ~= 0 then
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
				a1 = verb
				invoke cli.print_verb_help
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
			t1 = cli.VERB_PLAN >> 16
			t1 <<= 16
			if verb == t1 then
				invoke toml.discover_and_load
				if r0 == 0 then
					goto .exit_err
				end
				invoke toml.discover_std
				a0 = plan.BP_SIZE
				invoke sys.alloc
				in_path = r0
				a0 = verb
				a1 = mem64[stack + frame.cfg]
				a2 = in_path
				invoke plan.resolve_build_plan
				if r0 == 2 then
					goto .exit_usage
				end
				if r0 ~= 0 then
					goto .exit_err
				end
				t0 = mem64[stack + frame.cfg]
				t1 = mem64[t0 + cli.CFG_FLAGS]
				t1 &= cli.CFGF_JSON
				a0 = 1
				a1 = in_path
				if t1 ~= 0 then
					invoke plan.print_plan_json
				else
					invoke plan.print_plan_human
				end
				invoke _emit_cache_report
				if r0 == 0 then
					goto .exit_err
				end
				a0 = 0
				invoke sys.exit
			end

			t1 = cli.VERB_FMT >> 16
			t1 <<= 16
			if verb == t1 then
				t0 = mem64[stack + frame.cfg]
				t1 = mem64[t0 + cli.CFG_FLAGS]
				movi @a0, cli.CFGF_FMT_ONLY
				t1 |= a0
				mem64[t0 + cli.CFG_FLAGS] = t1
			end

			t1 = cli.VERB_FIX >> 16
			t1 <<= 16
			movi @a0, cli.VERB_FMT
			if verb == t1 then
				goto .do_fix_fmt
			end
			if verb == a0 then
				.do_fix_fmt:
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
				t1 &= cli.CFGF_FMT_ONLY
				if t1 ~= 0 then
					in_path = mem64[t0 + cli.CFG_IN]
					if in_path == 0 then
						a0 = 2
						addr.near @a1, msg_fmt_no_in
						invoke sys.write_cstr
						goto .exit_usage
					end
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
				s_argc = r0
				invoke _emit_cache_report
				if r0 == 0 then
					if s_argc == 0 then
						s_argc = 1
					end
				end
				a0 = s_argc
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

			// Validate host executable requirement for `sapphire run`
			movi @t1, cli.VERB_RUN
			if verb == t1 then
				t0 = mem64[state + ST_OUT_FMT]
				if t0 ~= 0 then
					a0 = 2
					addr.near @a1, msg_run_nonhost
					invoke sys.write_cstr
					goto .exit_err
				end
				t0 = mem64[state + ST_ARCH]
				t1 = HOST_ARCH_ID
				if t0 ~= t1 then
					a0 = 2
					addr.near @a1, msg_run_nonhost
					invoke sys.write_cstr
					goto .exit_err
				end
				t0 = mem64[state + ST_ABI]
				t1 = HOST_ABI_ID
				if t0 ~= t1 then
					a0 = 2
					addr.near @a1, msg_run_nonhost
					invoke sys.write_cstr
					goto .exit_err
				end
				if out_path == 0 then
					addr.near @out_path, str_run_default_out
				end
			end

			// Route `sapphire check --prove` directly to verify.run_prove_cmd
			if verb == cli.VERB_CHECK then
				t1 = mem64[t0 + cli.CFG_FLAGS]
				t1 &= cli.CFGF_PROVE
				if t1 ~= 0 then
					t1 = mem64[state + ST_ADV_FLAGS]
					movi @a0, ADVF_STRICT | ADVF_CONTRACTS
					t1 |= a0
					mem64[state + ST_ADV_FLAGS] = t1
					a0 = t0
					invoke verify.run_prove_cmd
					s_argc = r0
					invoke _emit_cache_report
					if r0 == 0 then
						if s_argc == 0 then
							s_argc = 1
						end
					end
					a0 = s_argc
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
					a0 = mem64[stack + frame.snap]
					a1 = mem64[stack + frame.cfg]
					a2 = in_path
					invoke _run_check_matrix
					s_argc = r0
					invoke _emit_cache_report
					if r0 == 0 then
						if s_argc == 0 then
							s_argc = 1
						end
					end
					a0 = s_argc
					invoke sys.exit
				end
			end

			.do_asm_single:
			if verb == cli.VERB_BUILD then
				t0 = mem64[stack + frame.cfg]
				t0 = mem64[t0 + cli.CFG_FLAGS]
				t0 &= cli.CFGF_SIGN_MACHO
				if t0 == 0 then
					t0 = mem64[state + ST_OUT_BUF]
					if t0 ~= 0 then
						a0 = in_path
						invoke cache.try_load_image
						if r0 ~= 0 then
							goto .do_build_out
						end
					end
				end
			end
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
				t0 = mem64[stack + frame.cfg]
				t0 = mem64[t0 + cli.CFG_FLAGS]
				t0 &= cli.CFGF_SIGN_MACHO
				if t0 == 0 then
					t0 = mem64[state + ST_OUT_BUF]
					if t0 ~= 0 then
						a0 = in_path
						invoke cache.store_image
						a0 = in_path
						invoke cache.store_artifacts
					end
				end
				goto .do_build_out
			end
			movi @t1, cli.VERB_RUN
			if verb == t1 then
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
			invoke _emit_cache_report
			if r0 == 0 then
				if s_argc == 0 then
					s_argc = 1
				end
			end
			a0 = s_argc
			invoke sys.exit

			.do_build_out:
			if out_path == 0 then
				t0 = mem64[state + ST_OUT_FMT]
				if t0 == FMT_OBJECT then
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
			invoke linkplan.check_report_path
			if r0 == 0 then
				goto .exit_err
			end
			a0 = out_path
			invoke _check_cache_report_path
			if r0 == 0 then
				goto .exit_err
			end
			a0 = out_path
			invoke _ensure_parent_dir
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

			a0 = mem64[state + ST_LINK_REPORT_PATH]
			if a0 ~= 0 then
				invoke linkplan.write_link_report
				if r0 ~= 0 then
					goto .write_err
				end
			end

			invoke _emit_cache_report
			if r0 == 0 then
				goto .exit_err
			end

			movi @t1, cli.VERB_RUN
			if verb == t1 then
				a0 = out_path
				invoke sys.chmod_exec
				a0 = out_path
				a1 = mem64[stack + frame.cfg]
				invoke _exec_built_run
				a0 := r0
				invoke sys.exit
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

include once "abi_profiles.asm" as profiles
alias abi_profile = profiles.get
alias lookup_abi_tag = profiles.lookup
alias abi_matches = profiles.matches
alias abi_mask = profiles.mask
alias portable_profiles = profiles.portable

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

include once "host/manifest.asm" as manifest
alias run_version = manifest.run_version
alias run_std_manifest = manifest.run_std_manifest
alias classify_std_layer = manifest.classify_std_layer
alias extract_asm_module_version = manifest.extract_asm_module_version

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
str_gpu_none: byte "none", 0
align 8
gpu_name_tbl:
	qword str_gpu_none - gpu_name_tbl, 0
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
contract format_json_asm_err
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

align 4
// format_json_asm_err(arg0=target_cstr) — formats JSON assembly failure object into ST_OUT_BUF
format_json_asm_err:
	do
		let a0 @ abi.arg0, t0 @ abi.t0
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
		end
		ret
	end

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
		frame save abi.lr, align 16
			invoke format_json_asm_err
			a0 = 1
			a1 = mem64[state + ST_OUT_BUF]
			a2 = mem64[state + ST_OUT_LEN]
			invoke sys.write_fd
		end
		ret
	end

struct ChkMatCtx, layout=c
	snap:    u64
	cfg:     u64
	in_path: u64
end

contract _chk_mat_worker
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

align 4
// _chk_mat_worker(arg0=idx, arg1=ChkMatCtx*, arg2=state) -> ret0=rc
_chk_mat_worker:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let idx @ abi.s0, mctx @ abi.s1, rc @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(sv_obuf: u64, sv_ocap: u64, sv_ommap: u64), align 16
			idx = a0
			mctx = a1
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
			a1 = mem64[mctx + ChkMatCtx.snap]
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
			t0 = 0
			mem64[state + ST_OUT_LEN] = t0
			mem64[state + ST_SLAB_HEAD] = t0
			mem64[state + ST_ARENA_CUR] = t0
			mem64[state + ST_ARENA_END] = t0

			t0 = idx
			t0 <<= 3
			t0 += cli.CFG_TARGETS
			t1 = mem64[mctx + ChkMatCtx.cfg]
			a0 = mem64[t1 + t0]
			invoke cli.parse_target

			a0 = mem64[mctx + ChkMatCtx.in_path]
			invoke core_emit.assemble_file
			if r0 == 0 then
				rc = 1
				t0 = mem64[state + ST_ADV_FLAGS]
				movi @t1, ADVF_JSON
				t0 &= t1
				if t0 ~= 0 then
					t0 = idx
					t0 <<= 3
					t0 += cli.CFG_TARGETS
					t1 = mem64[mctx + ChkMatCtx.cfg]
					a0 = mem64[t1 + t0]
					invoke format_json_asm_err
				end
			else
				invoke advise.run_advise
				rc = r0
			end
			invoke storage.release_compilation
			r0 = rc
		end
		ret
	end

contract _run_check_matrix
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

align 4
// _run_check_matrix(arg0=snap, arg1=cfg, arg2=in_path) -> ret0=overall_rc
_run_check_matrix:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ntgts @ abi.s0, cfg @ abi.s1, ti @ abi.s2, overall @ abi.s3, is_json @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(mctx: u8[ChkMatCtx.SIZE], batch: u8[40], codes: u64, bufs: u64, lens: u64), align 16
			cfg = a1
			ntgts = mem64[cfg + cli.CFG_NTARGETS]
			addr_stack @t0, frame.mctx
			mem64[t0 + ChkMatCtx.snap] = a0
			mem64[t0 + ChkMatCtx.cfg] = cfg
			mem64[t0 + ChkMatCtx.in_path] = a2

			a0 = ntgts
			a0 <<= 3
			invoke sys.alloc
			mem64[stack + frame.codes] = r0
			a0 = ntgts
			a0 <<= 3
			invoke sys.alloc
			mem64[stack + frame.bufs] = r0
			a0 = ntgts
			a0 <<= 3
			invoke sys.alloc
			mem64[stack + frame.lens] = r0

			addr_stack @a3, frame.batch
			addr.near @t0, _chk_mat_worker
			mem64[a3 + parallel.Jobs.worker] = t0
			addr_stack @t0, frame.mctx
			mem64[a3 + parallel.Jobs.context] = t0
			t0 = mem64[stack + frame.codes]
			mem64[a3 + parallel.Jobs.codes] = t0
			t0 = mem64[stack + frame.bufs]
			mem64[a3 + parallel.Jobs.buffers] = t0
			t0 = mem64[stack + frame.lens]
			mem64[a3 + parallel.Jobs.lengths] = t0

			a0 = ntgts
			a1 = mem64[state + ST_JOBS]
			a2 = mem64[state + ST_CACHE_FLAGS]
			invoke parallel.run_jobs
			overall = r0

			is_json = mem64[state + ST_ADV_FLAGS]
			movi @t1, ADVF_JSON
			is_json &= t1
			if is_json ~= 0 then
				a0 = 1
				addr.near @a1, msg_mat_json_open
				invoke sys.write_cstr
			end

			ti = 0
			while ti <s ntgts do
				if is_json == 0 then
					a0 = 1
					addr.near @a1, msg_mat_hdr
					invoke sys.write_cstr
					t0 = ti
					t0 <<= 3
					t0 += cli.CFG_TARGETS
					a1 = mem64[cfg + t0]
					a0 = 1
					invoke sys.write_cstr
					a0 = 1
					addr.near @a1, msg_mat_nl
					invoke sys.write_cstr
				else
					if ti ~= 0 then
						a0 = 1
						addr.near @a1, msg_mat_comma
						invoke sys.write_cstr
					end
				end
				t0 = mem64[stack + frame.lens]
				a2 = mem64[t0 + ti * 8]
				if a2 ~= 0 then
					t0 = mem64[stack + frame.bufs]
					a1 = mem64[t0 + ti * 8]
					a0 = 1
					invoke sys.write_fd
				end
				ti += 1
			end

			if is_json ~= 0 then
				a0 = 1
				if overall == 0 then
					addr.near @a1, msg_mat_json_ok
				else
					addr.near @a1, msg_mat_json_fail
				end
				invoke sys.write_cstr
			end
			r0 = overall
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
msg_cache_report_collide: byte "sapphire: --cache-report must be distinct from output paths\n", 0
msg_run_nonhost:    byte "error: sapphire run requires a host-target executable\n", 0
msg_fmt_no_in:      byte "error: missing input file for fmt\n", 0
str_run_default_out: byte "build/run.out", 0

if_abi darwin_a64
HOST_ABI_ID = ABI_DARWIN_A64
HOST_ARCH_ID = ARCH_AARCH64
elseif_arch aarch64
HOST_ABI_ID = ABI_AAPCS64
HOST_ARCH_ID = ARCH_AARCH64
else
HOST_ABI_ID = ABI_SYSV_X64
HOST_ARCH_ID = ARCH_X86
end

contract _check_cache_report_path
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

// _check_cache_report_path(arg0=out_path) -> ret0 = 1 if distinct, 0 if colliding
align 4
_check_cache_report_path:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let report @ abi.s0, cursor @ abi.s1, count @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(outputs: u64[6]), align 16
			addr_stack @cursor, frame.outputs
			mem64[cursor] = a0
			a0 = mem64[state + ST_CACHE_REPORT_PATH]
			if a0 == 0 then
				goto .ok
			end
			invoke sys.canon_path
			report := r0
			t0 = mem64[state + ST_LIST_PATH]
			mem64[cursor + 8] = t0
			t0 = mem64[state + ST_MAP_PATH]
			mem64[cursor + 16] = t0
			t0 = mem64[state + ST_DEP_PATH]
			mem64[cursor + 24] = t0
			t0 = mem64[state + ST_DEFOGGER_PATH]
			mem64[cursor + 32] = t0
			t0 = mem64[state + ST_LINK_REPORT_PATH]
			mem64[cursor + 40] = t0
			count = 6
			while count ~= 0 do
				a0 = mem64[cursor]
				if a0 ~= 0 then
					invoke sys.canon_path
					a0 := r0
					a1 := report
					invoke sys.streq
					if r0 ~= 0 then
						a0 = 2
						addr.near @a1, msg_cache_report_collide
						invoke sys.write_cstr
						r0 = 0
						goto .done
					end
				end
				cursor += 8
				count -= 1
			end
		.ok:
			r0 = 1
		.done:
		end
		ret
	end

contract _emit_cache_report
	inputs    state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

// _emit_cache_report() -> ret0 = 1 on success (or disabled), 0 on write error
align 4
_emit_cache_report:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, align 16
			t0 = mem64[state + ST_CACHE_FLAGS]
			t0 &= CACHEF_REPORT
			t1 = mem64[state + ST_CACHE_REPORT_PATH]
			t0 |= t1
			if t0 == 0 then
				r0 = 1
				goto .done
			end
			invoke frag_cache.emit_cache_report
			if r0 == 0 then
				a0 = 2
				addr.near @a1, msg_write_err
				invoke sys.write_cstr
				r0 = 0
				goto .done
			end
			r0 = 1
		.done:
		end
		ret
	end

contract _ensure_parent_dir
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// _ensure_parent_dir(arg0=path): creates parent directory via sys.mkdir_p if path contains '/'
align 4
_ensure_parent_dir:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let path @ abi.s0, last @ abi.s1, i @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			path = a0
			last = -1
			i = 0
			while i >=s 0 do
				t0:32 = mem8[path + i]
				if t0:32 == 0 then
					break
				end
				if t0:32 == '/' then
					last = i
				end
				i += 1
			end
			if last >s 0 then
				a0 = path
				a1 = last
				invoke sys.strndup
				a0 := r0
				invoke sys.mkdir_p
			end
		end
		ret
	end

contract _exec_built_run
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

// _exec_built_run(arg0=out_path, arg1=cfg) -> ret0=child_exit_code
align 4
_exec_built_run:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let exe @ abi.s0, cfg @ abi.s1, rargc @ abi.s2, rargv @ abi.s3, cargv @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			cfg = a1
			invoke sys.canon_path
			exe = r0
			rargc = mem64[cfg + cli.CFG_RUN_ARGC]
			rargv = mem64[cfg + cli.CFG_RUN_ARGV]
			a0 = rargc
			a0 += 2
			a0 <<= 3
			invoke sys.alloc
			cargv = r0
			mem64[cargv] = exe
			a1 = cargv
			a1 += 8
			t0 = 0
			while t0 <u rargc do
				t1 = mem64[rargv + t0 * 8]
				mem64[a1 + t0 * 8] = t1
				t0 += 1
			end
			t1 = 0
			mem64[a1 + rargc * 8] = t1
			a0 = exe
			a1 = cargv
			invoke sys.spawn_wait
		end
		ret
	end
msg_macho_sign_err: byte "error: --sign-macho requires an unsigned 64-bit Mach-O executable with __LINKEDIT and headerpad\n", 0

align 4
include once "sys.asm"
import "std/os/vm.asm" as vm
import "std/alloc/growth.asm" as growth
emit vm.text
emit growth.text
include once "storage.asm"
align 4
include once "cli.asm"
align 4
include once "toml.asm"
align 4
include once "host/plan.asm" as plan
align 4
include once "tools/hydro/defs.asm" as defs
include once "host/hydro_rt.asm" as hsys
include once "host/hydro_rt.asm" as graph
include once "host/hydro_rt.asm" as fmt
include once "tools/hydro/fmt.asm" as hydro_fmt
include once "tools/hydro/lexer.asm" as hlex
include once "tools/hydro/parser.asm" as parser
include once "tools/hydro/sema.asm" as sema
include once "tools/hydro/interop.asm" as interop
include once "tools/hydro/shader.asm" as sh
include once "tools/hydro/emit.asm" as codegen
include once "tools/hydro/frontend.asm" as hydro_fe
include once "host/hydro_bridge.asm" as hydro_bridge
include once "compiler/ir/mod_iface.asm" as mod_iface
include once "compiler/ir/verify.asm" as ir_verify
include once "compiler/ir/regalloc.asm" as ir_regalloc
include once "compiler/ir/machine_rewrite.asm" as ir_rewrite
include once "compiler/ir/direct_shader.asm" as direct_shader
include once "compiler/ir/direct_expr.asm" as direct_expr
include once "compiler/ir/direct_stmt.asm" as direct_stmt
include once "compiler/ir/direct_lower.asm" as direct_lower
include once "host/cache.asm" as cache
include once "host/frag_cache.asm" as frag_cache
include once "compiler/machine/parallel.asm" as parallel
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
include once "linkplan.asm"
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
emit codec.text
emit codec.rodata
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
emit ir_builder.text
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
include once "advise_alias.asm"
align 4
include once "compiler/verify/unown_solver.asm" as unown_solver
align 4
include once "verify_expr.asm"
align 4
include once "verify_isa.asm"
align 4
include once "verify.asm"
align 4
include once "verify_equiv.asm"
align 4
include once "verify_ct.asm"
align 4
include once "export.asm" as export_lib

align 8
if_abi darwin_a64
	align 0x4000
end
file_end:
