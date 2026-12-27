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

// ---- Shared Compiler Constants, Enums, Structs & State Layout (from src/state.asm) ----
include once "state.asm" as st
alias State = st.State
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

// Ruby capabilities have no remap operation. Use storage's live-word copy path.
contract remap
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	stack_max 0
	stack_net 0
end
align 4
remap:
	do
		let result @ abi.ret0
		result = 0
		ret
	end

include once "src/sys_common.asm" as sysc
alias SolverProc = sysc.SolverProc
SP_PID    = sysc.SP_PID
SP_IN_WR  = sysc.SP_IN_WR
SP_OUT_RD = sysc.SP_OUT_RD
SP_EXE    = sysc.SP_EXE
SP_OBUF   = sysc.SP_OBUF
SP_OCAP   = sysc.SP_OCAP
SP_SIZE   = sysc.SP_SIZE

alias SpawnPipeArgs = sysc.SpawnPipeArgs
SPA_EXE     = sysc.SPA_EXE
SPA_ARGV    = sysc.SPA_ARGV
SPA_IN_BUF  = sysc.SPA_IN_BUF
SPA_IN_LEN  = sysc.SPA_IN_LEN
SPA_OUT_BUF = sysc.SPA_OUT_BUF
SPA_OUT_LEN = sysc.SPA_OUT_LEN
SPA_TIMEOUT = sysc.SPA_TIMEOUT
SPA_SIZE    = sysc.SPA_SIZE

alias solver_proc_init     = sysc.solver_proc_init
alias strlen               = sysc.strlen
alias strcmp               = sysc.strcmp
alias streq                = sysc.streq
alias tolower_char         = sysc.tolower_char
alias strcaseeq            = sysc.strcaseeq
alias is_ident_start       = sysc.is_ident_start
alias is_ident_char        = sysc.is_ident_char
alias is_valid_ident       = sysc.is_valid_ident
alias parse_u64            = sysc.parse_u64
alias parse_i64            = sysc.parse_i64
alias i128_fits_signed     = sysc.i128_fits_signed
alias i128_fits_unsigned   = sysc.i128_fits_unsigned
alias i128_fits_data_width = sysc.i128_fits_data_width
alias i128_cmp             = sysc.i128_cmp
alias str_has_char         = sysc.str_has_char
alias parse_u16_dec_slice  = sysc.parse_u16_dec_slice
alias semver_caret_matches = sysc.semver_caret_matches
alias buf_append_cstr      = sysc.buf_append_cstr
alias buf_append_u64       = sysc.buf_append_u64
alias hex_digits           = sysc.hex_digits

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
contract mkdir_one
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract mkdir_p
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract rename_file
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract unlink_file
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract getpid
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract fork_worker
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract wait_worker
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract pipe_open
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract fd_close
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract fd_read
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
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
contract str_join_dot
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 160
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
				t0 = mem64[state + ST_LEX_SCRATCH]
				if t0 ~= 0 then
					cap = mem64[state + ST_LEX_SCRATCH_CAP]
					res0 = t0
					t0 = 0
					mem64[stack + frame.sv_own] = t0
					goto .rf_big_copy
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
		if sz <u 8 then
			if sz ~= 7 then
				sz = -1
				goto .slow
			end
			sz = 8
		end
		sz &= ~7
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
		.slow:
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
			t0 = mem64[state + sapphire.ST_SLAB_HEAD]
			if t0 ~= 0 then
				mem64[t0 + 16] = res
			end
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

align 4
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

align 4
// mkdir_one(arg0=path) -> ret0=-1 (unsupported in Ruby EXE1 sandbox)
mkdir_one:
	do
		let r0 @ abi.ret0
		r0 = -1
		ret
	end

align 4
mkdir_p:
	do
		let r0 @ abi.ret0
		r0 = -1
		ret
	end

align 4
rename_file:
	do
		let r0 @ abi.ret0
		r0 = -1
		ret
	end

align 4
unlink_file:
	do
		let r0 @ abi.ret0
		r0 = -1
		ret
	end

align 4
getpid:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end

align 4
fork_worker:
	do
		let r0 @ abi.ret0
		r0 = -1
		ret
	end

align 4
wait_worker:
	do
		let r0 @ abi.ret0
		r0 = -1
		ret
	end

align 4
pipe_open:
	do
		let r0 @ abi.ret0
		r0 = -1
		ret
	end

align 4
fd_close:
	do
		let r0 @ abi.ret0
		r0 = -1
		ret
	end

align 4
fd_read:
	do
		let r0 @ abi.ret0
		r0 = -1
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
			errs = mem64[state + sapphire.ST_OUT_BUF]
			if errs ~= 0 then
				errs = mem64[state + sapphire.ST_LAST_ERR_MSG]
				if errs == 0 then
					mem64[state + sapphire.ST_LAST_ERR_FILE] = file
					mem64[state + sapphire.ST_LAST_ERR_LINE] = line
					mem64[state + sapphire.ST_LAST_ERR_MSG] = msg
				end
			end
			errs = mem64[state + sapphire.ST_DIAG_QUIET]
			if errs == 0 then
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
