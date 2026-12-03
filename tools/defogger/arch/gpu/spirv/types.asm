// tools/defogger/arch/gpu/spirv/types.asm — Layer 0: SPIR-V 1.x module parser & formatter types
// Dependencies: none (0 bytes emitted on import)
// Host ISA: freestanding x86-64 (SysV AMD64 ABI)

// ---- SPIR-V Magic & Status Codes ----
SPV_MAGIC         = 0x07230203

SPV_OK            = 0
SPV_ERR_TRUNCATED = 1    // Buffer too short for header or instruction word_count
SPV_ERR_BAD_MAGIC = 2    // Header magic != 0x07230203
SPV_ERR_UNALIGNED = 3    // Byte length not a multiple of 4
SPV_ERR_INVALID   = 4    // Invalid word_count (0), schema != 0, bound == 0, or ID >= bound
SPV_ERR_BAD_CTX   = 5    // Null pointer argument
SPV_EOF           = 6    // End of instruction stream

// ---- Format Syntax Modes ----
SPV_SYNTAX_RAW_ID = 0    // Matches `spirv-dis --raw-id` (%1, %2, ...)
SPV_SYNTAX_NAMED  = 1    // Uses OpName debug names when SpvSymTab provided

// ---- Instruction Categories (SpvInsn.category) ----
SPVC_MISC         = 0
SPVC_DEBUG        = 1    // OpName, OpMemberName, OpString, OpLine, OpNoLine, OpSource*
SPVC_ANNOT        = 2    // OpDecorate, OpMemberDecorate, OpDecorationGroup
SPVC_TYPE         = 3    // OpType*
SPVC_CONST        = 4    // OpConstant*, OpSpecConstant*
SPVC_MEM          = 5    // OpVariable, OpLoad, OpStore, OpAccessChain, OpCopyMemory
SPVC_FUNC         = 6    // OpFunction, OpFunctionParameter, OpFunctionEnd, OpFunctionCall
SPVC_CF           = 7    // OpLabel, OpBranch, OpBranchConditional, OpSwitch, OpReturn*, OpKill, OpSelectionMerge, OpLoopMerge
SPVC_ALU          = 8    // Arithmetic, Bitwise, Logical, Relational, Conversion, Composite
SPVC_EXT          = 9    // OpExtInstImport, OpExtInst
SPVC_BARRIER      = 10   // OpControlBarrier, OpMemoryBarrier
SPVC_ATOMIC       = 11   // OpAtomic*
SPVC_IMAGE        = 12   // OpImage*, OpSampledImage

// ---- Control-Flow Classes (SpvInsn.cf_class) ----
SPV_CF_NONE       = 0
SPV_CF_LABEL      = 1
SPV_CF_BRANCH     = 2
SPV_CF_CBRANCH    = 3
SPV_CF_SWITCH     = 4
SPV_CF_RETURN     = 5
SPV_CF_KILL       = 6
SPV_CF_CALL       = 7
SPV_CF_MERGE      = 8
SPV_CF_BARRIER    = 9

// ---- Opcode Descriptor Flags (in tbl_spv_ops) ----
SPVF_HAS_TYPE     = 0x01 // word[1] is Result Type ID
SPVF_HAS_RES      = 0x02 // word[1] (if !HAS_TYPE) or word[2] (if HAS_TYPE) is Result ID
SPVF_CF           = 0x04 // Control-flow instruction
SPVF_STR1         = 0x08 // Operand word[1] starts NUL-terminated UTF-8 string
SPVF_STR2         = 0x10 // Operand word[2] starts NUL-terminated UTF-8 string
SPVF_STR3         = 0x20 // Operand word[3] starts NUL-terminated UTF-8 string

// ---- SPIR-V Module Parser State (80 bytes) ----
struct SpvModule
    bytes:         u64   // 0: Pointer to SPIR-V binary
    size:          u64   // 8: Byte length
    magic:         u32   // 16
    version:       u32   // 20: (major<<16)|(minor<<8)
    generator:     u32   // 24
    bound:         u32   // 28
    schema:        u32   // 32
    status:        u32   // 36
    cursor_word:   u64   // 40: Current u32 word index (starts at 5)
    total_words:   u64   // 48: size >> 2
    insn_count:    u64   // 56: Instructions decoded so far
    cur_line_file: u32   // 64: Active OpLine / DebugLine file ID (0 = none)
    cur_line_num:  u32   // 68: Active source line number
    cur_line_col:  u32   // 72: Active source column
    debug_ext_id:  u32   // 76: ID of NonSemantic.Shader.DebugInfo.100 if imported
end
assert SpvModule.SIZE == 80

// ---- Decoded SPIR-V Instruction (128 bytes) ----
struct SpvInsn
    status:          u8  // 0
    category:        u8  // 1: SPVC_*
    has_result_type: u8  // 2
    has_result_id:   u8  // 3
    opcode:          u16 // 4
    word_count:      u16 // 6
    result_type_id:  u32 // 8
    result_id:       u32 // 12
    word_offset:     u64 // 16: Word offset from module start
    words_ptr:       u64 // 24: Pointer to u32[word_count]
    cf_class:        u8  // 32: SPV_CF_*
    op_flags:        u8  // 33: SPVF_*
    _pad0:           u16 // 34
    mnem_id:         u32 // 36
    line_file_id:    u32 // 40: Active OpLine / DebugLine file ID
    line_num:        u32 // 44: Active line number
    line_col:        u32 // 48: Active column
    _pad1:           u32 // 52
    _pad2:           u64 // 56
    op0:             u32 // 64: Raw operand words (words[1..8] if present)
    op1:             u32 // 68
    op2:             u32 // 72
    op3:             u32 // 76
    op4:             u32 // 80
    op5:             u32 // 84
    op6:             u32 // 88
    op7:             u32 // 92
    _pad3:           u64 // 96
    _pad4:           u64 // 104
    _pad5:           u64 // 112
    _pad6:           u64 // 120
end
assert SpvInsn.SIZE == 128

// ---- Per-ID Metadata Entry (32 bytes, for spv_index_module) ----
struct SpvIdMeta
    name_ptr:        u64 // 0: Pointer to OpName/OpString C-string in module (0 if none)
    type_opc:        u16 // 8: OpType* opcode if this ID is a type
    decor_count:     u16 // 10: Number of OpDecorate targeting this ID
    first_decor:     u32 // 12: First Decoration enum value
    first_decor_arg: u32 // 16: First Decoration operand (e.g. Binding, BuiltIn, Location)
    def_word_off:    u32 // 20: Word offset of defining instruction
    result_type_id:  u32 // 24: Result type ID of this value (0 if type/label/none)
    _pad0:           u32 // 28
end
assert SpvIdMeta.SIZE == 32

// ---- Module Symbol/Metadata Table Header (32 bytes) ----
struct SpvSymTab
    entries:         u64 // 0: SpvIdMeta* caller-owned array
    max_entries:     u32 // 8: Capacity (number of SpvIdMeta slots)
    bound:           u32 // 12: Module bound
    type_count:      u32 // 16: Total OpType* instructions
    decor_count:     u32 // 20: Total OpDecorate/OpMemberDecorate
    name_count:      u32 // 24: Total OpName/OpString
    line_count:      u32 // 28: Total OpLine/DebugLine instructions
end
assert SpvSymTab.SIZE == 32
