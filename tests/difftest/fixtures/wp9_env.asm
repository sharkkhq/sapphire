// Difftest sapphire overlay for WP9 (core_abi + core_decl; canonical constants derived from src/sapphire.asm)
// @extends wp3_env.asm

// Compact State layout (512 bytes; extends wp3_env.asm)
ST_ARCH           = 184
ST_ABI            = 192
ST_ABI_NAME       = 200
ST_GPU            = 208
ST_GPU_NAME       = 216
ST_OUT_FMT        = 224
ST_ORG            = 232
ST_ACT_REG        = 240
ST_CONTRACTS      = 248
ST_CONTRACT_LEN   = 256
ST_PINS           = 264
ST_PIN_LEN        = 272
ST_INC_DIRS       = 280
ST_INC_LEN        = 288
ST_CLI_DEFS       = 296
ST_CLI_DEF_LEN    = 304
ST_ASSERTS        = 312
ST_ASSERT_LEN     = 320
ST_ASSERT_CAP     = 328
ST_STMT_LEN       = 336
ST_CUR_MOD        = 344
ST_CUR_SCOPE      = 352
ST_CUR_FILE       = 360
ST_EVAL_FRAME     = 368
ST_REG_LEN        = 376
ST_CUR_EXP        = 384
ST_MCASES         = 392
ST_MCASE_LEN      = 400
ST_MARMS          = 408
ST_MARM_LEN       = 416
ST_REG_ARR        = 424     // test-only backing array for RegRec*
ST_SYM_ARR        = 432     // test-only backing array for Symbol*
ST_SYM_LEN        = 440     // test-only symbol count
ST_STMT_ARR       = 448     // test-only backing array for Stmt*
ST_PFT_CALLS      = 456     // test-only counter for core.parse_file_tokens
ST_CB_CALLS       = 464     // test-only counter for advise_contracts.maybe_record_cb_field
ST_RMC_CALLS      = 472     // test-only counter for core_emit.record_match_case
ST_RMC_LAST_FILE  = 480     // test-only last 7th arg passed to record_match_case
ST_ORG_BLOCKED    = 488     // test-only flag for mark_org_blocked
ST_PROJ_ROOT      = 496     // zero in 512-byte WP9 test State
ST_CONFIG_PATH    = 496
ST_STD_DIR        = 504
ST_PKG_NAMES      = 496
ST_PKG_PATHS      = 496
ST_PKG_LEN        = 504
ST_PKG_CAP        = 504
ST_FUZZ_COV       = 504
ST_FUZZ_COV_ID    = 504
ST_DFG_HLOCS      = 496
ST_DFG_HLOC_LEN   = 504
ST_DFG_HLOC_CAP   = 504
ST_DFG_HLOCALS    = 496
ST_DFG_HLOCAL_LEN = 504
ST_DFG_HLOCAL_CAP = 504
ST_CONTRACT_CAP   = 496
ST_EVAL_REGION    = 504
ST_REG_CAP        = 496
ST_CONTRACT_STEPS = 504
ST_REGIONS        = 424
ST_WP9_SIZE       = 512

FMT_FLAT = 0

// Compact ContractDecl / RegRec / Symbol / SymKind / StmtKind overrides
CT_STACK_MAX = 80
CT_STACK_NET = 88
CT_FLAGS     = 96

RG_ALIGN     = 16
RG_EMITTED   = 24
RG_STMTS     = 32
RG_STMT_LEN  = 40
RG_MARMS     = 88
RG_MARM_LEN  = 96
RG_PARAMS    = 104
RG_PARAM_LEN = 112
RG_SIZE      = 128

SM_SCOPE    = 24
SM_ADDR     = 32
SM_ADDR_DEF = 40
SM_REG_IDX  = 48
SM_SIZE     = 64

SYM_CONST     = 1
STMT_ALIGN    = 1
STMT_ANCHOR   = 2
STMT_EMIT_REG = 8

contract lookup_abi_tag
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, flags
    stack_max 64
    stack_net 0
end

contract lookup_gpu_tag
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, flags
    stack_max 64
    stack_net 0
end

align 4
lookup_abi_tag:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let name @ abi.s0, tbl @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            name = a0
            addr.near @tbl, .abi_tbl
        .lp:
            a1 = mem64[tbl]
            if a1 == 0 then
                r0 = -1
                goto .ret
            end
            a0 = name
            invoke sys.strcaseeq
            if r0 ~= 0 then
                r0 = mem64[tbl + 8]
                goto .ret
            end
            tbl += 16
            goto .lp
        .ret:
        end
        ret
    end
.ab_none:   byte "none", 0
.ab_sx64:   byte "sysv_x64", 0
.ab_wx64:   byte "win64_x64", 0
.ab_a64:    byte "aapcs64", 0
.ab_wa64:   byte "win64_a64", 0
.ab_da64:   byte "darwin_a64", 0
.ab_dx64:   byte "darwin_x64", 0
.ab_sysv:   byte "sysv", 0
.ab_win64:  byte "win64", 0
.ab_darwin: byte "darwin", 0
.ab_lp64:   byte "lp64", 0
.ab_llp64:  byte "llp64", 0
align 8
.abi_tbl:
    qword .ab_none, 0, .ab_sx64, 1, .ab_wx64, 2, .ab_a64, 3
    qword .ab_wa64, 4, .ab_da64, 5, .ab_dx64, 6
    qword .ab_sysv, 10, .ab_win64, 11, .ab_darwin, 12, .ab_lp64, 13, .ab_llp64, 14
    qword 0, 0

align 4
lookup_gpu_tag:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let name @ abi.s0, tbl @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            name = a0
            addr.near @tbl, .gpu_tbl
        .lp:
            a1 = mem64[tbl]
            if a1 == 0 then
                r0 = -1
                goto .ret
            end
            a0 = name
            invoke sys.strcaseeq
            if r0 ~= 0 then
                r0 = mem64[tbl + 8]
                goto .ret
            end
            tbl += 16
            goto .lp
        .ret:
        end
        ret
    end
.gp_none: byte "none", 0
.gp_a7xx: byte "adreno_a7xx", 0
.gp_r2:   byte "amd_rdna2", 0
.gp_r3:   byte "amd_rdna3", 0
.gp_spv:  byte "spirv10", 0
.gp_ir:   byte "shader_ir", 0
.gp_amd:  byte "amd", 0
.gp_rdna: byte "rdna", 0
.gp_xe:   byte "intel_xe", 0
.gp_g9:   byte "intel_gen9", 0
.gp_g12:  byte "intel_gen12", 0
.gp_xe2:  byte "intel_xe2", 0
.gp_int:  byte "intel", 0
align 8
.gpu_tbl:
    qword .gp_none, 0, .gp_a7xx, 1, .gp_r2, 2, .gp_r3, 3, .gp_spv, 4, .gp_ir, 5
    qword .gp_xe, 7, .gp_g9, 12, .gp_g12, 13, .gp_xe2, 14
    qword .gp_amd, 64, .gp_rdna, 64, .gp_int, 67, 0, 0
