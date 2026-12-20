// Sapphire Standard Library — Layer 0: SPIR-V 1.0 Binary Format Specification
// Emits 0 bytes on import. Zero dependencies.
// Reference: Khronos SPIR-V 1.0 Unified Specification.

module_version 1, 0, 0

SPV_MAGIC       = 0x07230203
SPV_VERSION_1_0 = 0x00010000
SPV_GEN_SAPPHIRE  = 0x4B594F47    // "KYOG"

// ---- Capabilities ----
SPV_CAP_MATRIX = 0
SPV_CAP_SHADER = 1

// ---- Addressing & Memory Models ----
SPV_ADDR_LOGICAL = 0
SPV_MEM_GLSL450  = 1

// ---- Execution Models & Modes ----
SPV_EXEC_VERTEX   = 0
SPV_EXEC_FRAGMENT = 4
SPV_EXEC_GLCOMP   = 5

SPV_MODE_ORIGIN_UPPER_LEFT = 7

// ---- Storage Classes ----
SPV_SC_UNIFORM_CONSTANT = 0
SPV_SC_INPUT            = 1
SPV_SC_UNIFORM          = 2
SPV_SC_OUTPUT           = 3
SPV_SC_FUNCTION         = 7
SPV_SC_PUSH_CONSTANT    = 9

// ---- Decorations & BuiltIns ----
SPV_DEC_BLOCK         = 2
SPV_DEC_COL_MAJOR     = 5
SPV_DEC_MATRIX_STRIDE = 7
SPV_DEC_BUILTIN       = 11
SPV_DEC_LOCATION      = 30
SPV_DEC_OFFSET        = 35

SPV_BUILTIN_POSITION = 0

// ---- Function Control ----
SPV_FC_NONE = 0

// ---- SPIR-V 1.0 Opcodes ----
OP_EXT_INST_IMPORT      = 11
OP_EXT_INST             = 12
OP_MEMORY_MODEL         = 14
OP_ENTRY_POINT          = 15
OP_EXECUTION_MODE       = 16
OP_CAPABILITY           = 17
OP_TYPE_VOID            = 19
OP_TYPE_INT             = 21
OP_TYPE_FLOAT           = 22
OP_TYPE_VECTOR          = 23
OP_TYPE_MATRIX          = 24
OP_TYPE_STRUCT          = 30
OP_TYPE_POINTER         = 32
OP_TYPE_FUNCTION        = 33
OP_CONSTANT             = 43
OP_CONSTANT_COMPOSITE   = 44
OP_FUNCTION             = 54
OP_FUNCTION_END         = 56
OP_VARIABLE             = 59
OP_LOAD                 = 61
OP_STORE                = 62
OP_ACCESS_CHAIN         = 65
OP_DECORATE             = 71
OP_MEMBER_DECORATE      = 72
OP_VECTOR_SHUFFLE       = 79
OP_COMPOSITE_CONSTRUCT  = 80
OP_COMPOSITE_EXTRACT    = 81
OP_FADD                 = 129
OP_FSUB                 = 131
OP_FMUL                 = 133
OP_VECTOR_TIMES_SCALAR  = 142
OP_MATRIX_TIMES_VECTOR  = 145
OP_DOT                  = 148
OP_LABEL                = 248
OP_KILL                 = 252
OP_RETURN               = 253

// ---- GLSL.std.450 Extended Instruction Opcodes ----
GLSL_POW       = 26
GLSL_FMAX      = 40
GLSL_FCLAMP    = 43
GLSL_NORMALIZE = 69
