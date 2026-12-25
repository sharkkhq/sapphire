// Sapphire Assembly Toolchain (Linux ELF64 / macOS Mach-O ARM64 / Windows PE32+ ARM64/x64)
// Supports x86 (16/32/64-bit) and AArch64 following bare-metal-assembly.md

// The x64 Windows host uses SysV registers internally, not at the PE boundary.
if_const cli_defined(SAP_WINDOWS_X64)
	org 0 // advise:abi win64_x64
	import "std/os/win32_fs.asm" as hostfs // advise:abi win64_x64
	import "std/os/win32_proc.asm" as child // advise:abi win64_x64
elseif_abi win64_a64
	import "std/host_exe.asm" as host
	org host.ORG_BASE
elseif_abi darwin_a64
	org 0x100000000
else
	org 0x400000
end
include once "spine.asm"

if_abi darwin_a64
	import "std/abi/darwin.asm" as dsys
elseif_abi linux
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
import "std/abi/exe.asm" as exe
import "std/exe/exe.asm" as exefmt
import "std/exe/signer.asm" as exe_sign
import "std/hash/crc32c.asm" as crc
import "std/crypto/fe25519.asm" as fe
import "std/crypto/sha512.asm" as s512
import "std/crypto/ed25519.asm" as ed25519
import "std/compress/lz4.asm" as lz4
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
PM_DIR = st.PM_DIR
PM_PATH = st.PM_PATH
PM_SAPPHIRE = st.PM_SAPPHIRE
PM_HYDRO = st.PM_HYDRO
PM_PARENT = st.PM_PARENT
PM_STATE = st.PM_STATE
PM_FIRST = st.PM_FIRST
PM_LIMIT = st.PM_LIMIT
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
CT_SIZE = st.CT_SIZE
CT_ABI = st.CT_ABI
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
elseif_abi linux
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
				t1 &= cli.CFGF_FMT_ONLY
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
				t1 &= cli.CFGF_PROVE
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
					invoke storage.release_compilation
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

// ============================================================================
// Toolchain Version & Deterministic Stdlib Manifest (`version`, `std-manifest`)
// ============================================================================

LAYER_L0 = 0
LAYER_L1 = 1
LAYER_L2 = 2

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

// Continue the raw architecture list with all canonical profiles, in the
// same order as `inspect abi`. Style: 0 = human, 1 = TOML, 2 = JSON.
contract _version_targets
	inputs abi.arg0, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_version_targets:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, style @ abi.s0, id @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			style = a0
			id = 1
			while id <=u ABI_COUNT do
				a0 = ','
				invoke sys.out_push_byte
				if style ~= 2 then
					a0 = ' '
					invoke sys.out_push_byte
				end
				a0 = id
				invoke core_abi.abi_canon_name
				a0 := r0
				if style == 0 then
					invoke sys.out_cstr
				else
					invoke sys.out_json_cstr
				end
				id += 1
			end
			if style ~= 0 then
				a0 = ']'
				invoke sys.out_push_byte
			end
			if style ~= 2 then
				a0 = 10
				invoke sys.out_push_byte
			end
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
				a0 = 2
				invoke _version_targets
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
				a0 = 1
				invoke _version_targets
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
				a0 = 0
				invoke _version_targets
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
						addr.near @a0, s_layer_l2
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
s_ver_toml_3:        byte "\"\ntargets = [\"x86\", \"aarch64\"", 0
s_ver_toml_sv:       byte "stdlib_version = \"", 0
s_ver_toml_sm:       byte "stdlib_merkle = \"", 0
s_ver_json_1:        byte "{\"sapphire_version\":\"", 0
s_ver_json_2:        byte "\",\"commit\":\"dev\",\"binary_blake3\":\"", 0
s_ver_json_3:        byte "\",\"targets\":[\"x86\",\"aarch64\"", 0
s_ver_json_sv:       byte ",\"stdlib_version\":", 0
s_ver_json_sm:       byte ",\"stdlib_merkle\":", 0
s_ver_json_end:      byte "}\n", 0
s_ver_hum_1:         byte "sapphire ", 0
s_ver_hum_2:         byte " (dev)\nbinary_blake3: ", 0
s_ver_hum_3:         byte "\ntargets: x86, aarch64", 0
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
s_layer_l2:          byte "L2", 0
s_kw_region:         byte "region", 0
s_kw_shader:         byte "shader", 0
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
s_reg_opt_tbl:
	byte "linux", 0
	byte "vm", 0
	byte "start_main", 0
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
	byte "gpu/vk/linux", 0
	byte "gpu/vk/win32", 0
	byte "gpu/d3d12/win32", 0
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
	byte "std/gpu/rhi/facade.asm", 0
	byte "std/gpu/rhi/backend_d3d12.asm", 0
	byte "std/gpu/rhi/backend_metal.asm", 0
	byte "std/gpu/rhi/backend_ruby.asm", 0
	byte "std/gpu/rhi/backend_vk13.asm", 0
	byte "std/gpu/vk/linux.asm", 0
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
import "std/os/vm.asm" as vm
import "std/alloc/growth.asm" as growth
if_const cli_defined(SAP_WINDOWS_X64)
	emit hostfs.text
	emit child.text
else
	emit vm.text
end
if_abi win64_a64
	import "std/os/fs.asm" as hostfs
	import "std/os/io.asm" as hostio
	import "std/os/win32_proc.asm" as child
	emit hostfs.text
	emit hostio.text
	emit child.text
end
emit growth.text
include once "storage.asm"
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
include once "advise_alias.asm"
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

// PE32+ RT_MANIFEST (type=24, id=1, lang=0x0409) resource directory enabling UTF-8 process ACP
region _win_utf8_manifest_rsrc(base)
	// Level 1: Type directory (RT_MANIFEST = 24)
	dword 0, 0
	word 0, 0, 0, 1
	dword 24, 0x80000000 | (_rsrc_l2 - base)
_rsrc_l2:
	// Level 2: Name/ID directory (CREATEPROCESS_MANIFEST_RESOURCE_ID = 1)
	dword 0, 0
	word 0, 0, 0, 1
	dword 1, 0x80000000 | (_rsrc_l3 - base)
_rsrc_l3:
	// Level 3: Language directory (en-US = 0x0409)
	dword 0, 0
	word 0, 0, 0, 1
	dword 0x0409, _rsrc_data - base
_rsrc_data:
	// IMAGE_RESOURCE_DATA_ENTRY (OffsetToData is an RVA)
	dword _rsrc_xml
	dword _rsrc_xml_end - _rsrc_xml
	dword 0, 0
_rsrc_xml:
	byte "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
	byte "<assembly manifestVersion=\"1.0\" xmlns=\"urn:schemas-microsoft-com:asm.v1\">\n"
	byte "<application xmlns=\"urn:schemas-microsoft-com:asm.v3\">\n"
	byte "<windowsSettings>\n"
	byte "<activeCodePage xmlns=\"http://schemas.microsoft.com/SMI/2019/WindowsSettings\">UTF-8</activeCodePage>\n"
	byte "</windowsSettings>\n"
	byte "</application>\n"
	byte "</assembly>\n"
_rsrc_xml_end:
	align 4
end

align 8
if_abi darwin_a64
	align 0x4000
elseif_const spine.WINDOWS
	align 4096
iat_start:
	if_abi win64_a64
		emit vm.iat
		emit hostio.iat
	end
	emit child.iat
	emit hostfs.iat
	emit spine.kernel_iat
	emit spine.shell_iat
iat_end:
idt_start:
	if_abi win64_a64
		emit vm.idt
		emit hostio.idt
	end
	emit child.idt
	emit hostfs.idt
	emit spine.kernel_idt
	emit spine.shell_idt
	fill 20, 0
idt_end:
	if_abi win64_a64
		emit vm.rdata
		emit hostio.rdata
	end
	emit child.rdata
	emit hostfs.rdata
	emit spine.kernel_rdata
	emit spine.shell_rdata
	align 4096
data_start:
	fill 4096, 0
rsrc_start:
	emit _win_utf8_manifest_rsrc(base=rsrc_start)
rsrc_end:
	align 4096
end
file_end:
