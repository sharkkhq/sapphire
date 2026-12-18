// tools/defogger/script/types.asm — Layer 0: Kscript types, opcodes, image & ABI structs (0 bytes emitted)
// Dependencies: none (genuinely freestanding, zero OS calls)
// Specification: docs/defogger/kscript.md

// ---- Magic Numbers (little-endian ASCII) ----
KS_IMG_MAGIC        = 0x3143534b    // "KSC1" — full Kscript bytecode image
KS_IMG_VERSION      = 1
KSP_MAGIC           = 0x3150534b    // "KSP1" — stub predicate bytecode
KSP_VERSION         = 1

// ---- Profiles ----
KS_PROFILE_HOST      = 0            // Full host automation VM
KS_PROFILE_PREDICATE = 1            // Pure terminating predicate profile

// ---- Hard Limits ----
KS_MAX_STACK_HOST    = 64
KS_MAX_STACK_PRED    = 32
KS_MAX_PRED_INSNS    = 256
KS_MAX_KSP_BYTES     = 256
KS_MAX_WORDS         = 1024
KS_MAX_INSNS         = 65535
KS_MAX_CONSTS        = 16384
KS_MAX_STR_BYTES     = 262144
KS_MAX_CALL_DEPTH    = 16
KS_MAX_LOOP_DEPTH    = 8
KS_DEFAULT_LOOP_CAP  = 65536
KS_MAX_CMD_ARGS      = 8

// ---- Compiler Workspace & Budget Detail Codes ----
KS_COMPILE_WS_MIN     = 4096        // Minimum caller-supplied workspace bytes for ks_compile
KS_COMPILE_WS_DEFAULT = 65536       // Recommended 64 KiB caller workspace for ks_compile
KS_LIM_ARENA          = 1           // Workspace null or smaller than KS_COMPILE_WS_MIN
KS_LIM_WORDS          = 2           // Word table capacity exceeded
KS_LIM_INSNS          = 3           // Instruction buffer capacity exceeded
KS_LIM_MAIN_INSNS     = 4           // Top-level main instruction buffer capacity exceeded
KS_LIM_CONSTS         = 5           // Constant pool capacity exceeded
KS_LIM_STRS           = 6           // String pool capacity exceeded
KS_LIM_PDEPTH         = 7           // Parser nesting depth exceeded

// ---- Value Tags (KsVal.tag) ----
KS_VAL_U64           = 0
KS_VAL_I64           = 1
KS_VAL_U8            = 2
KS_VAL_U16           = 3
KS_VAL_U32           = 4
KS_VAL_BOOL          = 5
KS_VAL_BYTES         = 6
KS_VAL_ADDR          = 7
KS_VAL_UNKNOWN       = 8
KS_VAL_TAG_COUNT     = 9

// ---- Unknown Reason Codes (KsVal.aux when tag == KS_VAL_UNKNOWN) ----
KS_UNK_GENERIC       = 0
KS_UNK_UNREADABLE    = 1
KS_UNK_UNAVAIL_REG   = 2
KS_UNK_SYM_NOT_FOUND = 3
KS_UNK_UNAVAIL_FIELD = 4

// ---- Status / Error Codes (0 = OK, negative = error) ----
KS_OK                    = 0
KS_ERR_SYNTAX            = -1
KS_ERR_STACK_EFFECT      = -2
KS_ERR_RECURSION         = -3
KS_ERR_UNDEF_WORD        = -4
KS_ERR_BUF_SMALL         = -5
KS_ERR_BAD_MAGIC         = -6
KS_ERR_BAD_VERSION       = -7
KS_ERR_BAD_CRC           = -8
KS_ERR_BAD_IMAGE         = -9
KS_ERR_BAD_OPCODE        = -10
KS_ERR_PROFILE           = -11
KS_ERR_TYPE              = -12
KS_ERR_DIV_ZERO          = -13
KS_ERR_STACK_OVERFLOW    = -14
KS_ERR_STACK_UNDERFLOW   = -15
KS_ERR_BUDGET_FUEL       = -16
KS_ERR_BUDGET_MEM        = -17
KS_ERR_BUDGET_OUTPUT     = -18
KS_ERR_ASSERT_FAIL       = -19
KS_ERR_INCONCLUSIVE      = -20
KS_ERR_LOOP_BOUND        = -21
KS_ERR_HOST              = -22
KS_ERR_NOT_PURE_PRED     = -23
KS_ERR_BAD_JUMP          = -24
KS_ERR_LIMIT             = -25

// ---- Predicate Evaluation Results (ks_pred_eval & native x64 pred) ----
KSP_RES_FALSE            = 0
KSP_RES_TRUE             = 1
KSP_RES_UNKNOWN          = 2
KSP_RES_ERROR            = 3

// ---- Word Flags (KsWordDesc.flags) ----
KS_WFLAG_PURE_PRED       = 1 << 0
KS_WFLAG_ENTRY           = 1 << 1

// ---- Standard Register Descriptor IDs (x86-64 baseline) ----
KS_REG_RAX               = 0
KS_REG_RBX               = 1
KS_REG_RCX               = 2
KS_REG_RDX               = 3
KS_REG_RSI               = 4
KS_REG_RDI               = 5
KS_REG_RBP               = 6
KS_REG_RSP               = 7
KS_REG_R8                = 8
KS_REG_R9                = 9
KS_REG_R10               = 10
KS_REG_R11               = 11
KS_REG_R12               = 12
KS_REG_R13               = 13
KS_REG_R14               = 14
KS_REG_R15               = 15
KS_REG_RIP               = 16
KS_REG_RFLAGS            = 17
KS_REG_NAMED             = 0xffff

// ---- Host Command IDs (OP_CMD imm16) ----
KS_CMD_BREAK             = 1
KS_CMD_WATCH             = 2
KS_CMD_STEP              = 3
KS_CMD_CONTINUE          = 4
KS_CMD_QUERY             = 5
KS_CMD_OPEN              = 6
KS_CMD_SEEK              = 7
KS_CMD_DIFF              = 8
KS_CMD_ON                = 9
KS_CMD_PRINT             = 10

// ---- Host Builtin Function IDs (OP_BUILTIN imm16) ----
KS_BLT_MOD_COUNT         = 1
KS_BLT_MOD_BASE          = 2
KS_BLT_MOD_SIZE          = 3
KS_BLT_EXPORT_VA         = 4
KS_BLT_SYM_VA            = 5
KS_BLT_XREF_COUNT        = 6
KS_BLT_FUNC_COUNT        = 7
KS_BLT_FIND_STR          = 8
KS_BLT_FIND_IMM          = 9
KS_BLT_MEM_U32           = 10
KS_BLT_MEM_U64           = 11
KS_BLT_FILE_WRITE        = 12
KS_BLT_FILE_APPEND       = 13
KS_BLT_EXEC_CMD          = 14
KS_BLT_COUNT             = 15

// ---- Event / Trace Field IDs (OP_EVENT_FIELD imm16) ----
KS_EV_KIND               = 1
KS_EV_PC                 = 2
KS_EV_ADDR               = 3
KS_EV_VALUE              = 4
KS_EV_SEQ                = 5
KS_EV_TICK               = 6
KS_EV_ACTOR              = 7
KS_EV_AUX                = 8
KS_EV_LOSSES_COUNT       = 9
KS_EV_DIFF_UNMATCHED     = 10
KS_EV_DIFF_DIVERGENCES   = 11
KS_EV_PACKET_DECODE      = 12
KS_EV_REGS               = 13
KS_EV_CONTRACT_REPORT    = 14
KS_EV_ANCHOR             = 15
KS_EV_NAMED              = 0xffff

// ---- KSC1 Bytecode Opcodes (8-byte fixed-width KsInsn) ----
OP_NOP                   = 0
OP_HALT                  = 1
OP_RET                   = 2
OP_PUSH_CONST            = 3    // imm32 = const_idx
OP_PUSH_I32              = 4    // flags = tag, imm16 = aux, imm32 = sign/zero-ext val
OP_PUSH_STR              = 5    // imm16 = len, imm32 = str_off
OP_DUP                   = 6
OP_DROP                  = 7
OP_SWAP                  = 8
OP_OVER                  = 9
OP_ROT                   = 10
OP_NIP                   = 11
OP_ADD                   = 12
OP_SUB                   = 13
OP_MUL                   = 14
OP_UDIV                  = 15
OP_SDIV                  = 16
OP_UMOD                  = 17
OP_SMOD                  = 18
OP_NEG                   = 19
OP_BIT_AND               = 20
OP_BIT_OR                = 21
OP_BIT_XOR               = 22
OP_SHL                   = 23
OP_SHR                   = 24
OP_SAR                   = 25
OP_EQ                    = 26
OP_NE                    = 27
OP_ULT                   = 28
OP_ULE                   = 29
OP_UGT                   = 30
OP_UGE                   = 31
OP_SLT                   = 32
OP_SLE                   = 33
OP_SGT                   = 34
OP_SGE                   = 35
OP_LAND                  = 36
OP_LOR                   = 37
OP_LNOT                  = 38
OP_KNOWN                 = 39
OP_CAST                  = 40   // flags = target KS_VAL_*
OP_MK_ADDR               = 41   // ( space val -- addr )
OP_REG_READ              = 42   // imm16 = reg_id, imm32 = str_off (if reg_id==KS_REG_NAMED), flags = str_len
OP_REG_DYN               = 43   // ( id_or_name -- val )
OP_MEM_READ              = 44   // flags = size (1/2/4/8), ( addr -- val )
OP_MEM_DYN               = 45   // ( addr size -- val )
OP_SYM                   = 46   // ( name_bytes -- addr_or_unknown )
OP_PC                    = 47   // ( -- addr_or_unknown )
OP_THREAD                = 48   // ( -- u64_or_unknown )
OP_EVENT_FIELD           = 49   // imm16 = field_id, imm32 = str_off (if NAMED), flags = str_len
OP_CALL                  = 50   // imm32 = word_idx (< current word_idx)
OP_JMP                   = 51   // imm32 = target insn idx within word (forward only)
OP_JZ                    = 52   // imm32 = target insn idx within word (forward only; jumps on false/0/unknown)
OP_LOOP_BEGIN            = 53   // imm16 = max_bound, imm32 = end_insn_idx (pops count)
OP_LOOP_END              = 54   // imm32 = begin_insn_idx
OP_QUERY_BEGIN           = 55   // imm16 = limit, imm32 = end_insn_idx (pops filter bytes)
OP_QUERY_END             = 56   // imm32 = begin_insn_idx
OP_EMIT                  = 57   // ( val -- )
OP_ASSERT                = 58   // imm16 = msg_len, imm32 = msg_off; ( cond -- )
OP_ASSERT_DYN            = 59   // ( cond msg_bytes -- )
OP_CMD                   = 60   // imm16 = cmd_id, flags = arg_count (pops arg_count vals)
OP_BUILTIN               = 61   // imm16 = builtin_id, flags = arg_count (pops argc, pushes 1 result)
OP_COUNT                 = 62

// ---- KSP1 Stub Predicate Opcodes (compact variable-length, <=256B total) ----
KSP_OP_RET               = 0x00
KSP_OP_PUSH_U8           = 0x01 // +u8
KSP_OP_PUSH_U32          = 0x02 // +u32
KSP_OP_PUSH_U64          = 0x03 // +u64
KSP_OP_PUSH_I64          = 0x04 // +i64
KSP_OP_PUSH_BOOL         = 0x05 // +u8
KSP_OP_PUSH_UNK          = 0x06 // +u8 reason
KSP_OP_REG               = 0x07 // +u16 reg_id
KSP_OP_MEM8              = 0x08
KSP_OP_MEM16             = 0x09
KSP_OP_MEM32             = 0x0a
KSP_OP_MEM64             = 0x0b
KSP_OP_DUP               = 0x0c
KSP_OP_DROP              = 0x0d
KSP_OP_SWAP              = 0x0e
KSP_OP_OVER              = 0x0f
KSP_OP_ADD               = 0x10
KSP_OP_SUB               = 0x11
KSP_OP_MUL               = 0x12
KSP_OP_UDIV              = 0x13
KSP_OP_SDIV              = 0x14
KSP_OP_UMOD              = 0x15
KSP_OP_SMOD              = 0x16
KSP_OP_NEG               = 0x17
KSP_OP_BIT_AND           = 0x18
KSP_OP_BIT_OR            = 0x19
KSP_OP_BIT_XOR           = 0x1a
KSP_OP_SHL               = 0x1b
KSP_OP_SHR               = 0x1c
KSP_OP_SAR               = 0x1d
KSP_OP_EQ                = 0x1e
KSP_OP_NE                = 0x1f
KSP_OP_ULT               = 0x20
KSP_OP_ULE               = 0x21
KSP_OP_UGT               = 0x22
KSP_OP_UGE               = 0x23
KSP_OP_SLT               = 0x24
KSP_OP_SLE               = 0x25
KSP_OP_SGT               = 0x26
KSP_OP_SGE               = 0x27
KSP_OP_LAND              = 0x28
KSP_OP_LOR               = 0x29
KSP_OP_LNOT              = 0x2a
KSP_OP_KNOWN             = 0x2b
KSP_OP_CAST              = 0x2c // +u8 target tag
KSP_OP_COUNT             = 0x2d

// ---- Core Runtime & Image Structs ----

// Tagged 16-byte VM value cell
struct KsVal
	tag: u32                    // +0  KS_VAL_*
	aux: u32                    // +4  ADDR: space_id; BYTES: len; UNKNOWN: reason; else 0
	val: u64                    // +8  integer/bool/addr value, or BYTES pointer (runtime) / offset (const pool)
end
assert KsVal.SIZE == 16
assert KsVal.aux == 4
assert KsVal.val == 8

// Fixed-width 8-byte KSC1 bytecode instruction
struct KsInsn
	op:    u8                   // +0  OP_*
	flags: u8                   // +1  op-specific flags/size/arg_count/tag
	imm16: u16                  // +2  reg_id / cmd_id / len / bound
	imm32: u32                  // +4  const_idx / str_off / target_insn / word_idx / i32
end
assert KsInsn.SIZE == 8
assert KsInsn.imm16 == 2
assert KsInsn.imm32 == 4

// 64-byte KSC1 relocatable bytecode image header
struct KsImageHeader
	magic:          u32         // +0  "KSC1"
	version:        u16         // +4  1
	profile:        u16         // +6  KS_PROFILE_*
	flags:          u32         // +8
	total_bytes:    u32         // +12 total image byte length
	word_count:     u32         // +16 number of KsWordDesc entries
	insn_count:     u32         // +20 total KsInsn entries across all words
	const_count:    u32         // +24 number of KsVal entries in const pool
	str_bytes:      u32         // +28 byte length of string pool
	word_table_off: u32         // +32 byte offset to KsWordDesc[word_count]
	code_off:       u32         // +36 byte offset to KsInsn[insn_count]
	const_off:      u32         // +40 byte offset to KsVal[const_count]
	str_off:        u32         // +44 byte offset to UTF-8 string pool
	entry_word:     u32         // +48 word index of main entry point
	max_stack:      u32         // +52 verified peak stack depth
	crc32c:         u32         // +56 CRC32C over entire image with this field zeroed
	reserved:       u32         // +60 must be 0
end
assert KsImageHeader.SIZE == 64
assert KsImageHeader.crc32c == 56

// 24-byte word descriptor in word table
struct KsWordDesc
	name_off:   u32             // +0  offset in string pool
	name_len:   u16             // +4  byte length of word name
	in_arity:   u8              // +6  declared stack inputs
	out_arity:  u8              // +7  declared stack outputs
	code_off:   u32             // +8  starting instruction index in code section
	code_len:   u32             // +12 instruction count for this word
	flags:      u32             // +16 KS_WFLAG_*
	max_stack:  u32             // +20 verified peak stack depth within word
end
assert KsWordDesc.SIZE == 24
assert KsWordDesc.code_off == 8
assert KsWordDesc.flags == 16

// 8-byte KSP1 stub predicate header
struct KspHeader
	magic:      u32             // +0  "KSP1"
	version:    u8              // +4  1
	max_stack:  u8              // +5  peak stack depth (<= 32)
	code_len:   u16             // +6  bytecode length in bytes (<= 248)
end
assert KspHeader.SIZE == 8

// 80-byte caller-supplied host binding table (zero OS calls inside script/)
struct KsBindings
	ctx:         u64            // +0  opaque host context pointer passed as rdi to all callbacks
	reg_read:    u64            // advise:callback ks_cb_reg_read
	mem_read:    u64            // advise:callback ks_cb_mem_read
	sym_lookup:  u64            // advise:callback ks_cb_sym_lookup
	get_pc:      u64            // advise:callback ks_cb_get_pc
	get_thread:  u64            // advise:callback ks_cb_get_thread
	event_field: u64            // advise:callback ks_cb_event_field
	emit_cb:     u64            // advise:callback ks_cb_emit
	cmd_cb:      u64            // advise:callback ks_cb_cmd
	query_cb:    u64            // advise:callback ks_cb_query
	host_call:   u64            // advise:callback ks_cb_host_call
end
assert KsBindings.SIZE == 88
assert KsBindings.reg_read == 8
assert KsBindings.mem_read == 16
assert KsBindings.query_cb == 72
assert KsBindings.host_call == 80

if_arch x86_64
	contract ks_cb_reg_read
		callback
			inputs    rdi, rsi, rdx, rcx, r8
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
			stack_max 576
			stack_net 0
		end
		contract ks_cb_mem_read
			callback
				inputs    rdi, rsi, rdx, rcx, r8
				outputs   rax
				clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
				stack_max 512
				stack_net 0
			end
			contract ks_cb_sym_lookup
				callback
					inputs    rdi, rsi, rdx, rcx
					outputs   rax
					clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
					stack_max 640
					stack_net 0
				end
				contract ks_cb_get_pc
					callback
						inputs    rdi, rsi
						outputs   rax
						clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
						stack_max 576
						stack_net 0
					end
					contract ks_cb_get_thread
						callback
							inputs    rdi, rsi
							outputs   rax
							clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
							stack_max 512
							stack_net 0
						end
						contract ks_cb_event_field
							callback
								inputs    rdi, rsi, rdx, rcx, r8
								outputs   rax
								clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
								stack_max 64
								stack_net 0
							end
							contract ks_cb_emit
								callback
									inputs    rdi, rsi, rdx
									outputs   rax
									clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
									stack_max 192
									stack_net 0
								end
								contract ks_cb_cmd
									callback
										inputs    rdi, rsi, rdx, rcx, r8
										outputs   rax
										clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
										stack_max 2112
										stack_net 0
									end
									contract ks_cb_query
										callback
											inputs    rdi, rsi, rdx, rcx, r8
											outputs   rax
											clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
											stack_max 64
											stack_net 0
										end
										contract ks_cb_host_call
											callback
												inputs    rdi, rsi, rdx, rcx, r8
												outputs   rax
												clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
												stack_max 2112
												stack_net 0
											end
										end

										// 32-byte execution budget
										struct KsBudget
											fuel_max:         u64       // +0  max bytecode steps (0 = default 100000)
											mem_reads_max:    u32       // +8  max mem@ operations
											mem_bytes_max:    u32       // +12 max total bytes read via mem@
											output_bytes_max: u32       // +16 max bytes emitted via emit/print
											max_loop_iters:   u32       // +20 hard cap per loop (0 = KS_DEFAULT_LOOP_CAP)
											reserved:         u64       // +24
										end
										assert KsBudget.SIZE == 32

										// 64-byte execution result
										struct KsResult
											status:            i32      // +0  KS_OK or negative KS_ERR_*
											err_insn:          u32      // +4  instruction index on error
											top_val:           u8[16]   // +8  KsVal top-of-stack if stack_depth > 0
											stack_depth:       u32      // +24 final data stack depth
											assert_passed:     u32      // +28 number of assertions passed
											fuel_used:         u64      // +32 total steps executed
											mem_reads_used:    u32      // +40
											mem_bytes_used:    u32      // +44
											output_bytes_used: u32      // +48
											msg_off:           u32      // +52 string pool offset of failure/assert message
											msg_len:           u32      // +56 byte length of failure/assert message
											reserved:          u32      // +60
										end
										assert KsResult.SIZE == 64
										assert KsResult.top_val == 8
										assert KsResult.fuel_used == 32

										// 24-byte compile/verify error diagnostic
										struct KsError
											code:   i32                 // +0  KS_ERR_*
											line:   u32                 // +4  1-based source line (compiler) or word index (verifier)
											col:    u32                 // +8  1-based source column (compiler) or insn index (verifier)
											offset: u32                 // +12 byte offset in source or image
											detail: u64                 // +16 extra diagnostic (e.g. expected vs actual stack depth)
										end
										assert KsError.SIZE == 24
