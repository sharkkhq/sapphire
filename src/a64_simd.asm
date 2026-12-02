// AArch64 Scalar Floating-Point & 128-bit NEON (AdvSIMD)
// Parser helpers, Encoder, and Disassembler — portable assembly (do portable).

// ---- Contracts ----
contract lookup_tbl
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end
contract parse_vec_arr
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end
contract parse_vec_lane_sz
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end
if_arch aarch64
    contract parse_vreg_suffix
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 384
        stack_net 0
    end
elseif_arch x86
    contract parse_vreg_suffix
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 384
        stack_net 0
    end
end
contract parse_vlist_suf
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0, abi.arg1, abi.arg2
    clobbers  abi.arg0, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 192
    stack_net 0
end
if_arch aarch64
    contract parse_vlist
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 384
        stack_net 0
    end
elseif_arch x86
    contract parse_vlist
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 384
        stack_net 0
    end
end
contract is_fp_scalar
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, flags
    stack_max 0
    stack_net 0
end
contract is_sd
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, flags
    stack_max 0
    stack_net 0
end
contract fp_ftype
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, flags
    stack_max 0
    stack_net 0
end
contract vec_arr_info
    inputs    abi.arg0
    outputs   abi.ret0, abi.arg1, abi.arg2
    clobbers  abi.arg0, abi.t0, flags
    stack_max 0
    stack_net 0
end
contract enc_vec_3same
    inputs    abi.arg0
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end
contract enc_vec_elem
    inputs    abi.arg0
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end
contract enc_vec_2op
    inputs    abi.arg0
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end
if_arch aarch64
    contract enc_ldst_fp
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract enc_scalar_fp3
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract enc_scalar_fp2
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract enc_vec_shift_cmp
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract enc_vec_4op
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract enc_vec_modimm
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract try_encode
        inputs    abi.arg0, abi.arg1, state
        outputs   abi.ret0, abi.arg1, abi.arg2
        clobbers  abi.arg0, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
elseif_arch x86
    contract enc_ldst_fp
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract enc_scalar_fp3
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract enc_scalar_fp2
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract enc_vec_shift_cmp
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract enc_vec_4op
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract enc_vec_modimm
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract try_encode
        inputs    abi.arg0, abi.arg1, state
        outputs   abi.ret0, abi.arg1, abi.arg2
        clobbers  abi.arg0, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
end
contract out_freg
    inputs    abi.arg0, abi.arg1, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end
contract out_vreg
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end
contract out_vlane
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end
contract out_vlist
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 384
    stack_net 0
end
contract out_v3
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 384
    stack_net 0
end
contract out_v2
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 384
    stack_net 0
end
contract disasm_ldst_fp
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 768
    stack_net 0
end
contract disasm_scalar_fp
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 768
    stack_net 0
end
contract disasm_crypto_scalar
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 768
    stack_net 0
end
contract disasm_vec_misc
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 768
    stack_net 0
end
contract disasm_vec_elem_red
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 768
    stack_net 0
end
contract disasm_vec_2reg
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 768
    stack_net 0
end
contract disasm_vec_3op
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 768
    stack_net 0
end
contract disasm_fp_simd
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 896
    stack_net 0
end

// ---- Shared String Tables (module-level so all functions can addr.near them) ----
s_8b:   byte "8b", 0
s_16b:  byte "16b", 0
s_4h:   byte "4h", 0
s_8h:   byte "8h", 0
s_2s:   byte "2s", 0
s_4s:   byte "4s", 0
s_1d:   byte "1d", 0
s_2d:   byte "2d", 0
s_2h:   byte "2h", 0
s_1q:   byte "1q", 0
s_4b:   byte "4b", 0
s_b:    byte "b", 0
s_h:    byte "h", 0
s_s:    byte "s", 0
s_d:    byte "d", 0

align 8
t_arr_names:
    qword s_8b, s_4h, s_2s, s_1d
    qword s_16b, s_8h, s_4s, s_2d

// Mnemonic strings
m_ldr:    byte "ldr", 0
m_str:    byte "str", 0
m_ldur:   byte "ldur", 0
m_stur:   byte "stur", 0
m_ldp:    byte "ldp", 0
m_stp:    byte "stp", 0
m_ldnp:   byte "ldnp", 0
m_stnp:   byte "stnp", 0
m_ld1:    byte "ld1", 0
m_st1:    byte "st1", 0
m_ld2:    byte "ld2", 0
m_st2:    byte "st2", 0
m_ld3:    byte "ld3", 0
m_st3:    byte "st3", 0
m_ld4:    byte "ld4", 0
m_st4:    byte "st4", 0
m_ld1r:   byte "ld1r", 0
m_ld2r:   byte "ld2r", 0
m_ld3r:   byte "ld3r", 0
m_ld4r:   byte "ld4r", 0
m_fmul:   byte "fmul", 0
m_fdiv:   byte "fdiv", 0
m_fadd:   byte "fadd", 0
m_fsub:   byte "fsub", 0
m_fmax:   byte "fmax", 0
m_fmin:   byte "fmin", 0
m_fmaxnm: byte "fmaxnm", 0
m_fminnm: byte "fminnm", 0
m_fnmul:  byte "fnmul", 0
m_fmadd:  byte "fmadd", 0
m_fmsub:  byte "fmsub", 0
m_fnmadd: byte "fnmadd", 0
m_fnmsub: byte "fnmsub", 0
m_fmov:   byte "fmov", 0
m_fabs:   byte "fabs", 0
m_fneg:   byte "fneg", 0
m_fsqrt:  byte "fsqrt", 0
m_frintn: byte "frintn", 0
m_frintp: byte "frintp", 0
m_frintm: byte "frintm", 0
m_frintz: byte "frintz", 0
m_frinta: byte "frinta", 0
m_frintx: byte "frintx", 0
m_frinti: byte "frinti", 0
m_frint32z: byte "frint32z", 0
m_frint32x: byte "frint32x", 0
m_frint64z: byte "frint64z", 0
m_frint64x: byte "frint64x", 0
m_fjcvtzs:  byte "fjcvtzs", 0
m_sqrdmlah: byte "sqrdmlah", 0
m_sqrdmlsh: byte "sqrdmlsh", 0
m_sdot:     byte "sdot", 0
m_udot:     byte "udot", 0
m_usdot:    byte "usdot", 0
m_sudot:    byte "sudot", 0
m_smmla:    byte "smmla", 0
m_ummla:    byte "ummla", 0
m_usmmla:   byte "usmmla", 0
m_aese:     byte "aese", 0
m_aesd:     byte "aesd", 0
m_aesmc:    byte "aesmc", 0
m_aesimc:   byte "aesimc", 0
m_sha1c:    byte "sha1c", 0
m_sha1p:    byte "sha1p", 0
m_sha1m:    byte "sha1m", 0
m_sha1h:    byte "sha1h", 0
m_sha1su0:  byte "sha1su0", 0
m_sha1su1:  byte "sha1su1", 0
m_sha256h:  byte "sha256h", 0
m_sha256h2: byte "sha256h2", 0
m_sha256su0: byte "sha256su0", 0
m_sha256su1: byte "sha256su1", 0
m_eor3:     byte "eor3", 0
m_bcax:     byte "bcax", 0
m_rax1:     byte "rax1", 0
m_xar:      byte "xar", 0
m_sha512h:  byte "sha512h", 0
m_sha512h2: byte "sha512h2", 0
m_sha512su0: byte "sha512su0", 0
m_sha512su1: byte "sha512su1", 0
m_fcadd:    byte "fcadd", 0
m_fcmla:    byte "fcmla", 0
m_fmlal:    byte "fmlal", 0
m_fmlal2:   byte "fmlal2", 0
m_fmlsl:    byte "fmlsl", 0
m_fmlsl2:   byte "fmlsl2", 0
m_bfdot:    byte "bfdot", 0
m_bfmmla:   byte "bfmmla", 0
m_bfmlalb:  byte "bfmlalb", 0
m_bfmlalt:  byte "bfmlalt", 0
m_bfcvt:    byte "bfcvt", 0
m_bfcvtn:   byte "bfcvtn", 0
m_bfcvtn2:  byte "bfcvtn2", 0
m_fcvt:   byte "fcvt", 0
m_fcmp:   byte "fcmp", 0
m_fcmpe:  byte "fcmpe", 0
m_fccmp:  byte "fccmp", 0
m_fccmpe: byte "fccmpe", 0
m_fcsel:  byte "fcsel", 0
m_scvtf:  byte "scvtf", 0
m_ucvtf:  byte "ucvtf", 0
m_fcvtzs: byte "fcvtzs", 0
m_fcvtzu: byte "fcvtzu", 0
m_fcvtns: byte "fcvtns", 0
m_fcvtnu: byte "fcvtnu", 0
m_fcvtps: byte "fcvtps", 0
m_fcvtpu: byte "fcvtpu", 0
m_fcvtms: byte "fcvtms", 0
m_fcvtmu: byte "fcvtmu", 0
m_fcvtas: byte "fcvtas", 0
m_fcvtau: byte "fcvtau", 0
m_mov:    byte "mov", 0
m_and:    byte "and", 0
m_bic:    byte "bic", 0
m_orr:    byte "orr", 0
m_orn:    byte "orn", 0
m_eor:    byte "eor", 0
m_bsl:    byte "bsl", 0
m_bit:    byte "bit", 0
m_bif:    byte "bif", 0
m_add:    byte "add", 0
m_sub:    byte "sub", 0
m_mul:    byte "mul", 0
m_mla:    byte "mla", 0
m_mls:    byte "mls", 0
m_sqadd:  byte "sqadd", 0
m_uqadd:  byte "uqadd", 0
m_sqsub:  byte "sqsub", 0
m_uqsub:  byte "uqsub", 0
m_smax:   byte "smax", 0
m_umax:   byte "umax", 0
m_smin:   byte "smin", 0
m_umin:   byte "umin", 0
m_cmeq:   byte "cmeq", 0
m_cmgt:   byte "cmgt", 0
m_cmge:   byte "cmge", 0
m_cmhi:   byte "cmhi", 0
m_cmhs:   byte "cmhs", 0
m_cmtst:  byte "cmtst", 0
m_cmle:   byte "cmle", 0
m_cmlt:   byte "cmlt", 0
m_sshl:   byte "sshl", 0
m_ushl:   byte "ushl", 0
m_srshl:  byte "srshl", 0
m_urshl:  byte "urshl", 0
m_sqshl:  byte "sqshl", 0
m_uqshl:  byte "uqshl", 0
m_sqrshl: byte "sqrshl", 0
m_uqrshl: byte "uqrshl", 0
m_saba:   byte "saba", 0
m_uaba:   byte "uaba", 0
m_sabd:   byte "sabd", 0
m_uabd:   byte "uabd", 0
m_shadd:  byte "shadd", 0
m_uhadd:  byte "uhadd", 0
m_srhadd: byte "srhadd", 0
m_urhadd: byte "urhadd", 0
m_shsub:  byte "shsub", 0
m_uhsub:  byte "uhsub", 0
m_smaxp:  byte "smaxp", 0
m_umaxp:  byte "umaxp", 0
m_sminp:  byte "sminp", 0
m_uminp:  byte "uminp", 0
m_sqdmulh:  byte "sqdmulh", 0
m_sqrdmulh: byte "sqrdmulh", 0
m_pmul:   byte "pmul", 0
m_addp:   byte "addp", 0
m_fmla:   byte "fmla", 0
m_fmls:   byte "fmls", 0
m_fcmeq:  byte "fcmeq", 0
m_fcmge:  byte "fcmge", 0
m_fcmgt:  byte "fcmgt", 0
m_fcmle:  byte "fcmle", 0
m_fcmlt:  byte "fcmlt", 0
m_faddp:  byte "faddp", 0
m_fmaxp:  byte "fmaxp", 0
m_fminp:  byte "fminp", 0
m_fmaxnmp: byte "fmaxnmp", 0
m_fminnmp: byte "fminnmp", 0
m_fabd:   byte "fabd", 0
m_facge:  byte "facge", 0
m_facgt:  byte "facgt", 0
m_fmulx:  byte "fmulx", 0
m_frecps: byte "frecps", 0
m_frsqrts: byte "frsqrts", 0
m_uzp1:   byte "uzp1", 0
m_trn1:   byte "trn1", 0
m_zip1:   byte "zip1", 0
m_uzp2:   byte "uzp2", 0
m_trn2:   byte "trn2", 0
m_zip2:   byte "zip2", 0
m_not:    byte "not", 0
m_mvn:    byte "mvn", 0
m_cnt:    byte "cnt", 0
m_rbit:   byte "rbit", 0
m_cls:    byte "cls", 0
m_clz:    byte "clz", 0
m_abs:    byte "abs", 0
m_neg:    byte "neg", 0
m_sqabs:  byte "sqabs", 0
m_sqneg:  byte "sqneg", 0
m_suqadd: byte "suqadd", 0
m_usqadd: byte "usqadd", 0
m_rev64:  byte "rev64", 0
m_rev32:  byte "rev32", 0
m_rev16:  byte "rev16", 0
m_saddlp: byte "saddlp", 0
m_uaddlp: byte "uaddlp", 0
m_sadalp: byte "sadalp", 0
m_uadalp: byte "uadalp", 0
m_xtn:    byte "xtn", 0
m_xtn2:   byte "xtn2", 0
m_sqxtn:  byte "sqxtn", 0
m_sqxtn2: byte "sqxtn2", 0
m_uqxtn:  byte "uqxtn", 0
m_uqxtn2: byte "uqxtn2", 0
m_sqxtun:  byte "sqxtun", 0
m_sqxtun2: byte "sqxtun2", 0
m_shll:   byte "shll", 0
m_shll2:  byte "shll2", 0
m_frecpe: byte "frecpe", 0
m_frecpx: byte "frecpx", 0
m_frsqrte: byte "frsqrte", 0
m_urecpe: byte "urecpe", 0
m_ursqrte: byte "ursqrte", 0
m_fcvtn:  byte "fcvtn", 0
m_fcvtn2: byte "fcvtn2", 0
m_fcvtl:  byte "fcvtl", 0
m_fcvtl2: byte "fcvtl2", 0
m_fcvtxn: byte "fcvtxn", 0
m_fcvtxn2: byte "fcvtxn2", 0
m_shl:    byte "shl", 0
m_sshr:   byte "sshr", 0
m_ushr:   byte "ushr", 0
m_sli:    byte "sli", 0
m_sri:    byte "sri", 0
m_srshr:  byte "srshr", 0
m_urshr:  byte "urshr", 0
m_ssra:   byte "ssra", 0
m_usra:   byte "usra", 0
m_srsra:  byte "srsra", 0
m_ursra:  byte "ursra", 0
m_sqshlu: byte "sqshlu", 0
m_shrn:   byte "shrn", 0
m_shrn2:  byte "shrn2", 0
m_rshrn:  byte "rshrn", 0
m_rshrn2: byte "rshrn2", 0
m_sqshrn: byte "sqshrn", 0
m_sqshrn2: byte "sqshrn2", 0
m_sqrshrn: byte "sqrshrn", 0
m_sqrshrn2: byte "sqrshrn2", 0
m_uqshrn: byte "uqshrn", 0
m_uqshrn2: byte "uqshrn2", 0
m_uqrshrn: byte "uqrshrn", 0
m_uqrshrn2: byte "uqrshrn2", 0
m_sqshrun: byte "sqshrun", 0
m_sqshrun2: byte "sqshrun2", 0
m_sqrshrun: byte "sqrshrun", 0
m_sqrshrun2: byte "sqrshrun2", 0
m_sshll:  byte "sshll", 0
m_sshll2: byte "sshll2", 0
m_ushll:  byte "ushll", 0
m_ushll2: byte "ushll2", 0
m_sxtl:   byte "sxtl", 0
m_sxtl2:  byte "sxtl2", 0
m_uxtl:   byte "uxtl", 0
m_uxtl2:  byte "uxtl2", 0
m_saddl:  byte "saddl", 0
m_saddl2: byte "saddl2", 0
m_uaddl:  byte "uaddl", 0
m_uaddl2: byte "uaddl2", 0
m_ssubl:  byte "ssubl", 0
m_ssubl2: byte "ssubl2", 0
m_usubl:  byte "usubl", 0
m_usubl2: byte "usubl2", 0
m_saddw:  byte "saddw", 0
m_saddw2: byte "saddw2", 0
m_uaddw:  byte "uaddw", 0
m_uaddw2: byte "uaddw2", 0
m_ssubw:  byte "ssubw", 0
m_ssubw2: byte "ssubw2", 0
m_usubw:  byte "usubw", 0
m_usubw2: byte "usubw2", 0
m_smull:  byte "smull", 0
m_smull2: byte "smull2", 0
m_umull:  byte "umull", 0
m_umull2: byte "umull2", 0
m_smlal:  byte "smlal", 0
m_smlal2: byte "smlal2", 0
m_umlal:  byte "umlal", 0
m_umlal2: byte "umlal2", 0
m_smlsl:  byte "smlsl", 0
m_smlsl2: byte "smlsl2", 0
m_umlsl:  byte "umlsl", 0
m_umlsl2: byte "umlsl2", 0
m_addhn:  byte "addhn", 0
m_addhn2: byte "addhn2", 0
m_raddhn: byte "raddhn", 0
m_raddhn2: byte "raddhn2", 0
m_subhn:  byte "subhn", 0
m_subhn2: byte "subhn2", 0
m_rsubhn: byte "rsubhn", 0
m_rsubhn2: byte "rsubhn2", 0
m_sabdl:  byte "sabdl", 0
m_sabdl2: byte "sabdl2", 0
m_uabdl:  byte "uabdl", 0
m_uabdl2: byte "uabdl2", 0
m_sabal:  byte "sabal", 0
m_sabal2: byte "sabal2", 0
m_uabal:  byte "uabal", 0
m_uabal2: byte "uabal2", 0
m_sqdmull: byte "sqdmull", 0
m_sqdmull2: byte "sqdmull2", 0
m_sqdmlal: byte "sqdmlal", 0
m_sqdmlal2: byte "sqdmlal2", 0
m_sqdmlsl: byte "sqdmlsl", 0
m_sqdmlsl2: byte "sqdmlsl2", 0
m_pmull:  byte "pmull", 0
m_pmull2: byte "pmull2", 0
m_addv:   byte "addv", 0
m_smaxv:  byte "smaxv", 0
m_sminv:  byte "sminv", 0
m_umaxv:  byte "umaxv", 0
m_uminv:  byte "uminv", 0
m_saddlv: byte "saddlv", 0
m_uaddlv: byte "uaddlv", 0
m_fmaxv:  byte "fmaxv", 0
m_fminv:  byte "fminv", 0
m_fmaxnmv: byte "fmaxnmv", 0
m_fminnmv: byte "fminnmv", 0
m_ext:    byte "ext", 0
m_tbl:    byte "tbl", 0
m_tbx:    byte "tbx", 0
m_dup:    byte "dup", 0
m_ins:    byte "ins", 0
m_umov:   byte "umov", 0
m_smov:   byte "smov", 0
m_movi:   byte "movi", 0
m_mvni:   byte "mvni", 0
s_msl_sp: byte ", msl ", 0

align 8
// Bitwise 3-same table: {name, (u<<2)|sz}
t_bw3:
    qword m_and, 0, m_bic, 1, m_orr, 2, m_orn, 3
    qword m_eor, 4, m_bsl, 5, m_bit, 6, m_bif, 7, 0, 0

// Int 3-same table: {name, (sz_mask<<16) | (u<<8) | op5}
// sz_mask bit i = 1 means sz=i is allowed (0=B, 1=H, 2=S, 3=D)
t_i3:
    qword m_shadd,   (0x7<<16)|(0<<8)|0x00
    qword m_uhadd,   (0x7<<16)|(1<<8)|0x00
    qword m_sqadd,   (0xf<<16)|(0<<8)|0x01
    qword m_uqadd,   (0xf<<16)|(1<<8)|0x01
    qword m_srhadd,  (0x7<<16)|(0<<8)|0x02
    qword m_urhadd,  (0x7<<16)|(1<<8)|0x02
    qword m_shsub,   (0x7<<16)|(0<<8)|0x04
    qword m_uhsub,   (0x7<<16)|(1<<8)|0x04
    qword m_sqsub,   (0xf<<16)|(0<<8)|0x05
    qword m_uqsub,   (0xf<<16)|(1<<8)|0x05
    qword m_cmgt,    (0xf<<16)|(0<<8)|0x06
    qword m_cmhi,    (0xf<<16)|(1<<8)|0x06
    qword m_cmge,    (0xf<<16)|(0<<8)|0x07
    qword m_cmhs,    (0xf<<16)|(1<<8)|0x07
    qword m_sshl,    (0xf<<16)|(0<<8)|0x08
    qword m_ushl,    (0xf<<16)|(1<<8)|0x08
    qword m_sqshl,   (0xf<<16)|(0<<8)|0x09
    qword m_uqshl,   (0xf<<16)|(1<<8)|0x09
    qword m_srshl,   (0xf<<16)|(0<<8)|0x0a
    qword m_urshl,   (0xf<<16)|(1<<8)|0x0a
    qword m_sqrshl,  (0xf<<16)|(0<<8)|0x0b
    qword m_uqrshl,  (0xf<<16)|(1<<8)|0x0b
    qword m_smax,    (0x7<<16)|(0<<8)|0x0c
    qword m_umax,    (0x7<<16)|(1<<8)|0x0c
    qword m_smin,    (0x7<<16)|(0<<8)|0x0d
    qword m_umin,    (0x7<<16)|(1<<8)|0x0d
    qword m_sabd,    (0x7<<16)|(0<<8)|0x0e
    qword m_uabd,    (0x7<<16)|(1<<8)|0x0e
    qword m_saba,    (0x7<<16)|(0<<8)|0x0f
    qword m_uaba,    (0x7<<16)|(1<<8)|0x0f
    qword m_add,     (0xf<<16)|(0<<8)|0x10
    qword m_sub,     (0xf<<16)|(1<<8)|0x10
    qword m_cmtst,   (0xf<<16)|(0<<8)|0x11
    qword m_cmeq,    (0xf<<16)|(1<<8)|0x11
    qword m_mla,     (0x7<<16)|(0<<8)|0x12
    qword m_mls,     (0x7<<16)|(1<<8)|0x12
    qword m_mul,     (0x7<<16)|(0<<8)|0x13
    qword m_pmul,    (0x1<<16)|(1<<8)|0x13
    qword m_smaxp,   (0x7<<16)|(0<<8)|0x14
    qword m_umaxp,   (0x7<<16)|(1<<8)|0x14
    qword m_sminp,   (0x7<<16)|(0<<8)|0x15
    qword m_uminp,   (0x7<<16)|(1<<8)|0x15
    qword m_sqdmulh, (0x6<<16)|(0<<8)|0x16
    qword m_sqrdmulh,(0x6<<16)|(1<<8)|0x16
    qword m_addp,    (0xf<<16)|(0<<8)|0x17
    qword 0, 0

// FP 3-same table: {name, (u<<16) | (sz_hi<<8) | op5}
t_f3:
    qword m_fmaxnm,  (0<<16)|(0<<8)|0x18
    qword m_fminnm,  (0<<16)|(1<<8)|0x18
    qword m_fmaxnmp, (1<<16)|(0<<8)|0x18
    qword m_fminnmp, (1<<16)|(1<<8)|0x18
    qword m_fmla,    (0<<16)|(0<<8)|0x19
    qword m_fmls,    (0<<16)|(1<<8)|0x19
    qword m_fadd,    (0<<16)|(0<<8)|0x1a
    qword m_fsub,    (0<<16)|(1<<8)|0x1a
    qword m_faddp,   (1<<16)|(0<<8)|0x1a
    qword m_fabd,    (1<<16)|(1<<8)|0x1a
    qword m_fmulx,   (0<<16)|(0<<8)|0x1b
    qword m_fmul,    (1<<16)|(0<<8)|0x1b
    qword m_fcmeq,   (0<<16)|(0<<8)|0x1c
    qword m_fcmge,   (1<<16)|(0<<8)|0x1c
    qword m_fcmgt,   (1<<16)|(1<<8)|0x1c
    qword m_facge,   (1<<16)|(0<<8)|0x1d
    qword m_facgt,   (1<<16)|(1<<8)|0x1d
    qword m_fmax,    (0<<16)|(0<<8)|0x1e
    qword m_fmin,    (0<<16)|(1<<8)|0x1e
    qword m_fmaxp,   (1<<16)|(0<<8)|0x1e
    qword m_fminp,   (1<<16)|(1<<8)|0x1e
    qword m_frecps,  (0<<16)|(0<<8)|0x1f
    qword m_frsqrts, (0<<16)|(1<<8)|0x1f
    qword m_fdiv,    (1<<16)|(0<<8)|0x1f
    qword 0, 0

// Permute table: {name, pop}
t_perm:
    qword m_uzp1, 1, m_trn1, 2, m_zip1, 3
    qword m_uzp2, 5, m_trn2, 6, m_zip2, 7, 0, 0

// Scalar FP 2-source table: {name, op4}
t_sf2:
    qword m_fmul, 0, m_fdiv, 1, m_fadd, 2, m_fsub, 3
    qword m_fmax, 4, m_fmin, 5, m_fmaxnm, 6, m_fminnm, 7, m_fnmul, 8, 0, 0

// Scalar FP 1-source table: {name, opc}
t_sf1:
    qword m_fmov, 0, m_fabs, 1, m_fneg, 2, m_fsqrt, 3
    qword m_frintn, 8, m_frintp, 9, m_frintm, 10, m_frintz, 11
    qword m_frinta, 12, m_frintx, 14, m_frinti, 15
    qword m_frint32z, 16, m_frint32x, 17, m_frint64z, 18, m_frint64x, 19, 0, 0

// Scalar FP->GP int conversion table: {name, (rmode<<3) | opc}
t_f2i:
    qword m_fcvtns, (0<<3)|0, m_fcvtnu, (0<<3)|1
    qword m_fcvtps, (1<<3)|0, m_fcvtpu, (1<<3)|1
    qword m_fcvtms, (2<<3)|0, m_fcvtmu, (2<<3)|1
    qword m_fcvtzs, (3<<3)|0, m_fcvtzu, (3<<3)|1
    qword m_fcvtas, (0<<3)|4, m_fcvtau, (0<<3)|5, 0, 0

// Scalar SIMD-register FP 2-reg misc table: {name, (u<<16) | (sz_hi<<8) | op5}
t_scvt:
    qword m_scvtf,   (0<<16)|(0<<8)|0x1d
    qword m_ucvtf,   (1<<16)|(0<<8)|0x1d
    qword m_fcvtns,  (0<<16)|(0<<8)|0x1a
    qword m_fcvtnu,  (1<<16)|(0<<8)|0x1a
    qword m_fcvtps,  (0<<16)|(1<<8)|0x1a
    qword m_fcvtpu,  (1<<16)|(1<<8)|0x1a
    qword m_fcvtms,  (0<<16)|(0<<8)|0x1b
    qword m_fcvtmu,  (1<<16)|(0<<8)|0x1b
    qword m_fcvtzs,  (0<<16)|(1<<8)|0x1b
    qword m_fcvtzu,  (1<<16)|(1<<8)|0x1b
    qword m_fcvtas,  (0<<16)|(0<<8)|0x1c
    qword m_fcvtau,  (1<<16)|(0<<8)|0x1c
    qword m_frecpe,  (0<<16)|(1<<8)|0x1d
    qword m_frsqrte, (1<<16)|(1<<8)|0x1d
    qword m_frecpx,  (0<<16)|(1<<8)|0x1f
    qword 0, 0

// Scalar AdvSIMD 3-same integer table: {name, (sz_mask<<16) | (u<<8) | op5}
t_si3:
    qword m_sqadd,   (0xf<<16)|(0<<8)|0x01
    qword m_uqadd,   (0xf<<16)|(1<<8)|0x01
    qword m_sqsub,   (0xf<<16)|(0<<8)|0x05
    qword m_uqsub,   (0xf<<16)|(1<<8)|0x05
    qword m_cmgt,    (0x8<<16)|(0<<8)|0x06
    qword m_cmhi,    (0x8<<16)|(1<<8)|0x06
    qword m_cmge,    (0x8<<16)|(0<<8)|0x07
    qword m_cmhs,    (0x8<<16)|(1<<8)|0x07
    qword m_sshl,    (0x8<<16)|(0<<8)|0x08
    qword m_ushl,    (0x8<<16)|(1<<8)|0x08
    qword m_sqshl,   (0xf<<16)|(0<<8)|0x09
    qword m_uqshl,   (0xf<<16)|(1<<8)|0x09
    qword m_srshl,   (0x8<<16)|(0<<8)|0x0a
    qword m_urshl,   (0x8<<16)|(1<<8)|0x0a
    qword m_sqrshl,  (0xf<<16)|(0<<8)|0x0b
    qword m_uqrshl,  (0xf<<16)|(1<<8)|0x0b
    qword m_add,     (0x8<<16)|(0<<8)|0x10
    qword m_sub,     (0x8<<16)|(1<<8)|0x10
    qword m_cmtst,   (0x8<<16)|(0<<8)|0x11
    qword m_cmeq,    (0x8<<16)|(1<<8)|0x11
    qword m_sqdmulh, (0x6<<16)|(0<<8)|0x16
    qword m_sqrdmulh,(0x6<<16)|(1<<8)|0x16
    qword 0, 0

// Scalar AdvSIMD 3-same FP table: {name, (u<<16) | (sz_hi<<8) | op5}
t_sf3:
    qword m_fabd,    (1<<16)|(1<<8)|0x1a
    qword m_fmulx,   (0<<16)|(0<<8)|0x1b
    qword m_fcmeq,   (0<<16)|(0<<8)|0x1c
    qword m_fcmge,   (1<<16)|(0<<8)|0x1c
    qword m_fcmgt,   (1<<16)|(1<<8)|0x1c
    qword m_facge,   (1<<16)|(0<<8)|0x1d
    qword m_facgt,   (1<<16)|(1<<8)|0x1d
    qword m_frecps,  (0<<16)|(0<<8)|0x1f
    qword m_frsqrts, (0<<16)|(1<<8)|0x1f
    qword 0, 0

// Vector Int 2-reg misc table (same arr): {name, (sz_mask<<16) | (u<<8) | op5}
t_vi2:
    qword m_rev64,  (0x7<<16)|(0<<8)|0x00
    qword m_rev32,  (0x3<<16)|(1<<8)|0x00
    qword m_rev16,  (0x1<<16)|(0<<8)|0x01
    qword m_suqadd, (0xf<<16)|(0<<8)|0x03
    qword m_usqadd, (0xf<<16)|(1<<8)|0x03
    qword m_cls,    (0x7<<16)|(0<<8)|0x04
    qword m_clz,    (0x7<<16)|(1<<8)|0x04
    qword m_cnt,    (0x1<<16)|(0<<8)|0x05
    qword m_mvn,    (0x1<<16)|(1<<8)|0x05
    qword m_sqabs,  (0xf<<16)|(0<<8)|0x07
    qword m_sqneg,  (0xf<<16)|(1<<8)|0x07
    qword m_abs,    (0xf<<16)|(0<<8)|0x0b
    qword m_neg,    (0xf<<16)|(1<<8)|0x0b
    qword m_urecpe, (0x4<<16)|(0<<8)|0x1c
    qword m_ursqrte,(0x4<<16)|(1<<8)|0x1c
    qword 0, 0

// Vector FP 2-reg misc table: {name, (u<<16) | (sz_hi<<8) | op5}
t_vf2:
    qword m_fabs,    (0<<16)|(1<<8)|0x0f
    qword m_fneg,    (1<<16)|(1<<8)|0x0f
    qword m_frintn,  (0<<16)|(0<<8)|0x18
    qword m_frintp,  (0<<16)|(1<<8)|0x18
    qword m_frinta,  (1<<16)|(0<<8)|0x18
    qword m_frintm,  (0<<16)|(0<<8)|0x19
    qword m_frintz,  (0<<16)|(1<<8)|0x19
    qword m_frintx,  (1<<16)|(0<<8)|0x19
    qword m_frinti,  (1<<16)|(1<<8)|0x19
    qword m_fcvtns,  (0<<16)|(0<<8)|0x1a
    qword m_fcvtnu,  (1<<16)|(0<<8)|0x1a
    qword m_fcvtps,  (0<<16)|(1<<8)|0x1a
    qword m_fcvtpu,  (1<<16)|(1<<8)|0x1a
    qword m_fcvtms,  (0<<16)|(0<<8)|0x1b
    qword m_fcvtmu,  (1<<16)|(0<<8)|0x1b
    qword m_fcvtzs,  (0<<16)|(1<<8)|0x1b
    qword m_fcvtzu,  (1<<16)|(1<<8)|0x1b
    qword m_fcvtas,  (0<<16)|(0<<8)|0x1c
    qword m_fcvtau,  (1<<16)|(0<<8)|0x1c
    qword m_scvtf,   (0<<16)|(0<<8)|0x1d
    qword m_ucvtf,   (1<<16)|(0<<8)|0x1d
    qword m_frecpe,  (0<<16)|(1<<8)|0x1d
    qword m_frsqrte, (1<<16)|(1<<8)|0x1d
    qword m_frint32z,(0<<16)|(0<<8)|0x1e
    qword m_frint32x,(1<<16)|(0<<8)|0x1e
    qword m_frint64z,(0<<16)|(0<<8)|0x1f
    qword m_frint64x,(1<<16)|(0<<8)|0x1f
    qword m_fsqrt,   (1<<16)|(1<<8)|0x1f
    qword 0, 0

// Disassembler name lookup tables
t_bw_names:   qword m_and, m_bic, m_orr, m_orn, m_eor, m_bsl, m_bit, m_bif
t_sf2_names:  qword m_fmul, m_fdiv, m_fadd, m_fsub, m_fmax, m_fmin, m_fmaxnm, m_fminnm, m_fnmul
t_perm_names: qword 0, m_uzp1, m_trn1, m_zip1, 0, m_uzp2, m_trn2, m_zip2

// Three-different table: {base_name, name2, (kind<<24)|(sz_mask<<16)|(u<<8)|op4}
// kind: 0=long, 1=wide, 2=narrow
t_3diff:
    qword m_saddl,   m_saddl2,   (0<<24)|(0x7<<16)|(0<<8)|0x0
    qword m_uaddl,   m_uaddl2,   (0<<24)|(0x7<<16)|(1<<8)|0x0
    qword m_saddw,   m_saddw2,   (1<<24)|(0x7<<16)|(0<<8)|0x1
    qword m_uaddw,   m_uaddw2,   (1<<24)|(0x7<<16)|(1<<8)|0x1
    qword m_ssubl,   m_ssubl2,   (0<<24)|(0x7<<16)|(0<<8)|0x2
    qword m_usubl,   m_usubl2,   (0<<24)|(0x7<<16)|(1<<8)|0x2
    qword m_ssubw,   m_ssubw2,   (1<<24)|(0x7<<16)|(0<<8)|0x3
    qword m_usubw,   m_usubw2,   (1<<24)|(0x7<<16)|(1<<8)|0x3
    qword m_addhn,   m_addhn2,   (2<<24)|(0x7<<16)|(0<<8)|0x4
    qword m_raddhn,  m_raddhn2,  (2<<24)|(0x7<<16)|(1<<8)|0x4
    qword m_sabal,   m_sabal2,   (0<<24)|(0x7<<16)|(0<<8)|0x5
    qword m_uabal,   m_uabal2,   (0<<24)|(0x7<<16)|(1<<8)|0x5
    qword m_subhn,   m_subhn2,   (2<<24)|(0x7<<16)|(0<<8)|0x6
    qword m_rsubhn,  m_rsubhn2,  (2<<24)|(0x7<<16)|(1<<8)|0x6
    qword m_sabdl,   m_sabdl2,   (0<<24)|(0x7<<16)|(0<<8)|0x7
    qword m_uabdl,   m_uabdl2,   (0<<24)|(0x7<<16)|(1<<8)|0x7
    qword m_smlal,   m_smlal2,   (0<<24)|(0x7<<16)|(0<<8)|0x8
    qword m_umlal,   m_umlal2,   (0<<24)|(0x7<<16)|(1<<8)|0x8
    qword m_sqdmlal, m_sqdmlal2, (0<<24)|(0x6<<16)|(0<<8)|0x9
    qword m_smlsl,   m_smlsl2,   (0<<24)|(0x7<<16)|(0<<8)|0xa
    qword m_umlsl,   m_umlsl2,   (0<<24)|(0x7<<16)|(1<<8)|0xa
    qword m_sqdmlsl, m_sqdmlsl2, (0<<24)|(0x6<<16)|(0<<8)|0xb
    qword m_smull,   m_smull2,   (0<<24)|(0x7<<16)|(0<<8)|0xc
    qword m_umull,   m_umull2,   (0<<24)|(0x7<<16)|(1<<8)|0xc
    qword m_sqdmull, m_sqdmull2, (0<<24)|(0x6<<16)|(0<<8)|0xd
    qword m_pmull,   m_pmull2,   (0<<24)|(0x1<<16)|(0<<8)|0xe
    qword 0, 0, 0

// Vector same-size shift-by-imm table: {name, (is_left<<12)|(u<<8)|op5}
t_vsh:
    qword m_sshr,   (0<<12)|(0<<8)|0x00
    qword m_ushr,   (0<<12)|(1<<8)|0x00
    qword m_ssra,   (0<<12)|(0<<8)|0x02
    qword m_usra,   (0<<12)|(1<<8)|0x02
    qword m_srshr,  (0<<12)|(0<<8)|0x04
    qword m_urshr,  (0<<12)|(1<<8)|0x04
    qword m_srsra,  (0<<12)|(0<<8)|0x06
    qword m_ursra,  (0<<12)|(1<<8)|0x06
    qword m_sri,    (0<<12)|(1<<8)|0x08
    qword m_shl,    (1<<12)|(0<<8)|0x0a
    qword m_sli,    (1<<12)|(1<<8)|0x0a
    qword m_sqshlu, (1<<12)|(1<<8)|0x0c
    qword m_sqshl,  (1<<12)|(0<<8)|0x0e
    qword m_uqshl,  (1<<12)|(1<<8)|0x0e
    qword 0, 0

// Narrowing shift-by-imm table: {base_name, name2, (u<<8)|op5}
t_shnar:
    qword m_shrn,     m_shrn2,     (0<<8)|0x10
    qword m_rshrn,    m_rshrn2,    (0<<8)|0x11
    qword m_sqshrun,  m_sqshrun2,  (1<<8)|0x10
    qword m_sqrshrun, m_sqrshrun2, (1<<8)|0x11
    qword m_sqshrn,   m_sqshrn2,   (0<<8)|0x12
    qword m_sqrshrn,  m_sqrshrn2,  (0<<8)|0x13
    qword m_uqshrn,   m_uqshrn2,   (1<<8)|0x12
    qword m_uqrshrn,  m_uqrshrn2,  (1<<8)|0x13
    qword 0, 0, 0

// Indexed long int table: {base_name, name2, (u<<8)|op4}
t_el_long:
    qword m_smlal,   m_smlal2,   (0<<8)|0x2
    qword m_umlal,   m_umlal2,   (1<<8)|0x2
    qword m_sqdmlal, m_sqdmlal2, (0<<8)|0x3
    qword m_smlsl,   m_smlsl2,   (0<<8)|0x6
    qword m_umlsl,   m_umlsl2,   (1<<8)|0x6
    qword m_sqdmlsl, m_sqdmlsl2, (0<<8)|0x7
    qword m_smull,   m_smull2,   (0<<8)|0xa
    qword m_umull,   m_umull2,   (1<<8)|0xa
    qword m_sqdmull, m_sqdmull2, (0<<8)|0xb
    qword 0, 0, 0

// ============================================================
// SECTION 1: Parser Helpers
// ============================================================
align 4
// lookup_tbl(abi.arg0=key, abi.arg1=tbl) -> abi.ret0=found(1/0), abi.ret1=val
lookup_tbl:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let key @ abi.s0, tbl @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            key = a0
            tbl = a1
        .lt_lp:
            a1 = mem64[tbl]
            if a1 == 0 then
                goto .lt_no
            end
            a0 = key
            invoke sys.streq
            if r0 ~= 0 then
                goto .lt_yes
            end
            tbl += 16
            goto .lt_lp
        .lt_yes:
            r0 = 1
            r1 = mem64[tbl + 8]
            goto .lt_ret
        .lt_no:
            r0 = 0
            r1 = 0
        .lt_ret:
        end
        ret
    end

// parse_vec_arr(abi.arg0=s) -> abi.ret0=ARR_* (0 if none)
parse_vec_arr:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1
        let r0 @ abi.ret0
        let str @ abi.s0, tbl @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            str = a0
            addr.near @tbl, _va_tbl
        .va_lp:
            a1 = mem64[tbl]
            if a1 == 0 then
                goto .va_no
            end
            a0 = str
            invoke sys.strcaseeq
            if r0 ~= 0 then
                goto .va_yes
            end
            tbl += 16
            goto .va_lp
        .va_yes:
            r0 = mem64[tbl + 8]
            goto .va_ret
        .va_no:
            r0 = 0
        .va_ret:
        end
        ret
    end
align 8
_va_tbl:
    qword s_8b, a64_enc.ARR_8B, s_16b, a64_enc.ARR_16B
    qword s_4h, a64_enc.ARR_4H, s_8h, a64_enc.ARR_8H
    qword s_2s, a64_enc.ARR_2S, s_4s, a64_enc.ARR_4S
    qword s_1d, a64_enc.ARR_1D, s_2d, a64_enc.ARR_2D
    qword s_2h, a64_enc.ARR_2H, s_1q, a64_enc.ARR_1Q, 0, 0

align 4
// parse_vec_lane_sz(abi.arg0=s) -> abi.ret0=0..3 or -1
parse_vec_lane_sz:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1
        let r0 @ abi.ret0
        let str @ abi.s0
        frame save abi.lr, abi.s0, align 16
            str = a0
            addr.near @a1, s_b
            invoke sys.strcaseeq
            if r0 ~= 0 then
                r0 = 0
                goto .lsr
            end
            a0 = str
            addr.near @a1, s_h
            invoke sys.strcaseeq
            if r0 ~= 0 then
                r0 = 1
                goto .lsr
            end
            a0 = str
            addr.near @a1, s_s
            invoke sys.strcaseeq
            if r0 ~= 0 then
                r0 = 2
                goto .lsr
            end
            a0 = str
            addr.near @a1, s_d
            invoke sys.strcaseeq
            if r0 ~= 0 then
                r0 = 3
                goto .lsr
            end
            r0 = -1
        .lsr:
        end
        ret
    end

// parse_vreg_suffix(abi.arg0=toks, abi.arg1=ntoks, abi.arg2=pos_ptr, abi.arg3=file, abi.arg4=A64Op*) -> abi.ret0=ok(1/0)
// Expects *pos at TOK_DOT followed by TOK_IDENT. Updates AO_C (arr) or AO_D/E/F (lane).
parse_vreg_suffix:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let toks @ abi.s0, ntoks @ abi.s1, pos_ptr @ abi.s2, file @ abi.s3, op @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pos: u64, suf_tok: u64, lsz: u64, lidx: u64, arr: u64), align 16
            toks = a0
            ntoks = a1
            pos_ptr = a2
            file = a3
            op = a4

            t0 = mem64[pos_ptr]
            mem64[stack + frame.pos] = t0
            t1 = t0
            t1 += 1
            if t1 >=s ntoks then
                goto .pvs_fail
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_DOT then
                goto .pvs_fail
            end
            a0 = toks
            a1 = mem64[stack + frame.pos]
            a1 += 1
            invoke lexer.tok_ptr
            mem64[stack + frame.suf_tok] = r0
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_IDENT then
                goto .pvs_fail
            end
            t1 = mem64[r0 + kyogre.TK_TEXT]
            mem64[stack + frame.lsz] = t1

            a0 = t1
            invoke parse_vec_arr
            if r0 == 0 then
                goto .pvs_try_lane
            end
            mem64[stack + frame.arr] = r0
            // Special case: "2h" followed by '[' is lane specifier .2h[0..3] (lane_sz=5), not ARR_2H
            if r0 == a64_enc.ARR_2H then
                t0 = mem64[stack + frame.pos]
                t0 += 2
                if t0 <s ntoks then
                    a0 = toks
                    a1 = t0
                    invoke lexer.tok_ptr
                    t1 = mem64[r0 + kyogre.TK_KIND]
                    if t1 == kyogre.TOK_LBRACKET then
                        goto .pvs_lane_2h
                    end
                end
            end
        .pvs_set_arr:
            t0 = mem64[stack + frame.arr]
            mem64[op + a64_enc.AO_C] = t0
            t1 = mem64[stack + frame.pos]
            t1 += 2
            mem64[pos_ptr] = t1
            r0 = 1
            goto .pvs_ret

        .pvs_lane_2h:
            t0 = 5
            mem64[stack + frame.lsz] = t0
            goto .pvs_parse_idx

        .pvs_try_lane:
            a0 = mem64[stack + frame.lsz]
            invoke parse_vec_lane_sz
            if r0 >=s 0 then
                mem64[stack + frame.lsz] = r0
                goto .pvs_parse_idx
            end
            // Check ".4b[0..3]" (lane_sz = 4)
            a0 = mem64[stack + frame.lsz]
            addr.near @a1, s_4b
            invoke sys.strcaseeq
            if r0 == 0 then
                goto .pvs_err
            end
            t0 = 4
            mem64[stack + frame.lsz] = t0

        .pvs_parse_idx:
            t0 = mem64[stack + frame.pos]
            t0 += 2
            mem64[stack + frame.pos] = t0
            mem64[pos_ptr] = t0
            if t0 >=s ntoks then
                goto .pvs_err
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_LBRACKET then
                goto .pvs_err
            end
            t0 = mem64[stack + frame.pos]
            t0 += 1
            mem64[stack + frame.pos] = t0
            mem64[pos_ptr] = t0
            if t0 >=s ntoks then
                goto .pvs_err
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_INT then
                goto .pvs_err
            end
            t1 = mem64[r0 + kyogre.TK_HI]
            if t1 ~= 0 then
                goto .pvs_err
            end
            t0 = mem64[r0 + kyogre.TK_LO]
            mem64[stack + frame.lidx] = t0
            t1 = mem64[stack + frame.lsz]
            if t1 >=s 4 then
                a0 = 4
            elseif t1 == 0 then
                a0 = 16
            elseif t1 == 1 then
                a0 = 8
            elseif t1 == 2 then
                a0 = 4
            else
                a0 = 2
            end
            if t0 >=u a0 then
                goto .pvs_err
            end
            t0 = mem64[stack + frame.pos]
            t0 += 1
            mem64[stack + frame.pos] = t0
            mem64[pos_ptr] = t0
            if t0 >=s ntoks then
                goto .pvs_err
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_RBRACKET then
                goto .pvs_err
            end
            t0 = mem64[stack + frame.pos]
            t0 += 1
            mem64[pos_ptr] = t0
            t0 = 1
            mem64[op + a64_enc.AO_D] = t0
            t0 = mem64[stack + frame.lsz]
            mem64[op + a64_enc.AO_E] = t0
            t0 = mem64[stack + frame.lidx]
            mem64[op + a64_enc.AO_F] = t0
            r0 = 1
            goto .pvs_ret

        .pvs_err:
            a0 = file
            t0 = mem64[stack + frame.suf_tok]
            a1 = mem64[t0 + kyogre.TK_LINE]
            addr.near @a2, _m_vsuf
            invoke sys.diag_err
        .pvs_fail:
            r0 = 0
        .pvs_ret:
        end
        ret
    end
_m_vsuf: byte "invalid AArch64 vector arrangement or lane specifier", 0

align 4
// parse_vlist_suf(abi.arg0=toks, abi.arg1=ntoks, abi.arg2=pos_ptr) -> abi.ret0=ok(1/0), abi.arg1=arr_or_0, abi.arg2=lsz_or_-1
// Parses ".<arr>" or ".<b|h|s|d>" (without "[idx]") inside a vector register list.
parse_vlist_suf:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0
        let t0 @ abi.t0
        let toks @ abi.s0, ntoks @ abi.s1, pos_ptr @ abi.s2, pos @ abi.s3
        assert_distinct r0, a1
        assert_distinct r0, a2
        assert_distinct a1, a2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(txt: u64), align 16
            toks = a0
            ntoks = a1
            pos_ptr = a2
            pos = mem64[pos_ptr]
            t0 = pos
            t0 += 1
            if t0 >=s ntoks then
                goto .pvls_no
            end
            a0 = toks
            a1 = pos
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_DOT then
                goto .pvls_no
            end
            a0 = toks
            a1 = pos
            a1 += 1
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_IDENT then
                goto .pvls_no
            end
            t0 = mem64[r0 + kyogre.TK_TEXT]
            mem64[stack + frame.txt] = t0
            a0 = t0
            invoke parse_vec_arr
            if r0 == 0 then
                goto .pvls_lane
            end
            pos += 2
            mem64[pos_ptr] = pos
            a1 = r0
            a2 = -1
            r0 = 1
            goto .pvls_ret
        .pvls_lane:
            a0 = mem64[stack + frame.txt]
            invoke parse_vec_lane_sz
            if r0 <s 0 then
                goto .pvls_no
            end
            pos += 2
            mem64[pos_ptr] = pos
            a1 = 0
            a2 = r0
            r0 = 1
            goto .pvls_ret
        .pvls_no:
            r0 = 0
            a1 = 0
            a2 = -1
        .pvls_ret:
        end
        ret
    end

// parse_vlist(abi.arg0=toks, abi.arg1=ntoks, abi.arg2=pos_ptr, abi.arg3=file, abi.arg4=A64Op*) -> abi.ret0=ok(1/0)
// Supports both arrangement lists ({v0.16b, v1.16b}, {v0.4s-v3.4s}) and
// single-structure lane lists ({v0.b, v1.b}[15], {v0.s-v3.s}[2]).
parse_vlist:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let toks @ abi.s0, ntoks @ abi.s1, pos_ptr @ abi.s2, file @ abi.s3, op @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(line: u64, first_lsz: u64, count: u64, first_num: u64, first_arr: u64, rnum: u64, lidx: u64), align 16
            toks = a0
            ntoks = a1
            pos_ptr = a2
            file = a3
            op = a4

            a0 = toks
            a1 = mem64[pos_ptr]
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_LINE]
            mem64[stack + frame.line] = t0
            t0 = mem64[pos_ptr]
            t0 += 1
            mem64[pos_ptr] = t0

            t0 = 0
            mem64[stack + frame.count] = t0
            mem64[stack + frame.first_num] = t0
            mem64[stack + frame.first_arr] = t0
            t0 = -1
            mem64[stack + frame.first_lsz] = t0

        .vl_lp:
            t0 = mem64[pos_ptr]
            if t0 >=s ntoks then
                goto .vl_err
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_IDENT then
                goto .vl_err
            end
            a0 = mem64[r0 + kyogre.TK_TEXT]
            invoke a64_enc.parse_reg
            if r0 ~= a64_enc.RCLS_V then
                goto .vl_err
            end
            mem64[stack + frame.rnum] = r1
            t0 = mem64[pos_ptr]
            t0 += 1
            mem64[pos_ptr] = t0

            a0 = toks
            a1 = ntoks
            a2 = pos_ptr
            invoke parse_vlist_suf
            if r0 == 0 then
                goto .vl_err
            end
            // a1 = arr (or 0), a2 = lsz (or -1)
            t0 = mem64[stack + frame.count]
            if t0 ~= 0 then
                goto .vl_next_reg
            end
            t1 = mem64[stack + frame.rnum]
            mem64[stack + frame.first_num] = t1
            mem64[stack + frame.first_arr] = a1
            mem64[stack + frame.first_lsz] = a2
            t0 = 1
            mem64[stack + frame.count] = t0

            // Optional range: {v0.16b - v3.16b} or {v0.b - v3.b}
            t0 = mem64[pos_ptr]
            if t0 >=s ntoks then
                goto .vl_err
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_MINUS then
                goto .vl_chk_cm
            end
            t0 = mem64[pos_ptr]
            t0 += 1
            mem64[pos_ptr] = t0
            if t0 >=s ntoks then
                goto .vl_err
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_IDENT then
                goto .vl_err
            end
            a0 = mem64[r0 + kyogre.TK_TEXT]
            invoke a64_enc.parse_reg
            if r0 ~= a64_enc.RCLS_V then
                goto .vl_err
            end
            mem64[stack + frame.rnum] = r1
            t0 = mem64[pos_ptr]
            t0 += 1
            mem64[pos_ptr] = t0
            a0 = toks
            a1 = ntoks
            a2 = pos_ptr
            invoke parse_vlist_suf
            if r0 == 0 then
                goto .vl_err
            end
            t0 = mem64[stack + frame.first_arr]
            if a1 ~= t0 then
                goto .vl_err
            end
            t0 = mem64[stack + frame.first_lsz]
            if a2 ~= t0 then
                goto .vl_err
            end
            t0 = mem64[stack + frame.rnum]
            t1 = mem64[stack + frame.first_num]
            t0 -= t1
            t0 &= 31
            t0 += 1
            if t0 <s 1 then
                goto .vl_err
            end
            if t0 >s 4 then
                goto .vl_err
            end
            mem64[stack + frame.count] = t0
            goto .vl_close

        .vl_next_reg:
            t0 = mem64[stack + frame.first_arr]
            if a1 ~= t0 then
                goto .vl_err
            end
            t0 = mem64[stack + frame.first_lsz]
            if a2 ~= t0 then
                goto .vl_err
            end
            t0 = mem64[stack + frame.first_num]
            t1 = mem64[stack + frame.count]
            t0 += t1
            t0 &= 31
            a0 = mem64[stack + frame.rnum]
            if a0 ~= t0 then
                goto .vl_err
            end
            t1 += 1
            if t1 >s 4 then
                goto .vl_err
            end
            mem64[stack + frame.count] = t1

        .vl_chk_cm:
            t0 = mem64[pos_ptr]
            if t0 >=s ntoks then
                goto .vl_err
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_COMMA then
                goto .vl_close
            end
            t0 = mem64[pos_ptr]
            t0 += 1
            mem64[pos_ptr] = t0
            goto .vl_lp

        .vl_close:
            t0 = mem64[pos_ptr]
            if t0 >=s ntoks then
                goto .vl_err
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_RBRACE then
                goto .vl_err
            end
            t0 = mem64[pos_ptr]
            t0 += 1
            mem64[pos_ptr] = t0

            t1 = mem64[stack + frame.first_lsz]
            if t1 <s 0 then
                goto .vl_arr_done
            end
            // Lane list: expect '[' <int> ']'
            if t0 >=s ntoks then
                goto .vl_err
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_LBRACKET then
                goto .vl_err
            end
            t0 = mem64[pos_ptr]
            t0 += 1
            mem64[pos_ptr] = t0
            if t0 >=s ntoks then
                goto .vl_err
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_INT then
                goto .vl_err
            end
            t0 = mem64[r0 + kyogre.TK_HI]
            if t0 ~= 0 then
                goto .vl_err
            end
            t0 = mem64[r0 + kyogre.TK_LO]
            mem64[stack + frame.lidx] = t0
            t1 = mem64[stack + frame.first_lsz]
            if t1 == 0 then
                a0 = 16
            elseif t1 == 1 then
                a0 = 8
            elseif t1 == 2 then
                a0 = 4
            else
                a0 = 2
            end
            if t0 >=u a0 then
                goto .vl_err
            end
            t0 = mem64[pos_ptr]
            t0 += 1
            mem64[pos_ptr] = t0
            if t0 >=s ntoks then
                goto .vl_err
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_RBRACKET then
                goto .vl_err
            end
            t0 = mem64[pos_ptr]
            t0 += 1
            mem64[pos_ptr] = t0
            t0 = a64_enc.AOP_VLIST
            mem64[op + a64_enc.AO_KIND] = t0
            t0 = mem64[stack + frame.first_num]
            mem64[op + a64_enc.AO_A] = t0
            t0 = mem64[stack + frame.count]
            mem64[op + a64_enc.AO_B] = t0
            t0 = 0
            mem64[op + a64_enc.AO_C] = t0
            t0 = 1
            mem64[op + a64_enc.AO_D] = t0
            t0 = mem64[stack + frame.first_lsz]
            mem64[op + a64_enc.AO_E] = t0
            t0 = mem64[stack + frame.lidx]
            mem64[op + a64_enc.AO_F] = t0
            r0 = 1
            goto .vl_ret

        .vl_arr_done:
            t0 = a64_enc.AOP_VLIST
            mem64[op + a64_enc.AO_KIND] = t0
            t0 = mem64[stack + frame.first_num]
            mem64[op + a64_enc.AO_A] = t0
            t0 = mem64[stack + frame.count]
            mem64[op + a64_enc.AO_B] = t0
            t0 = mem64[stack + frame.first_arr]
            mem64[op + a64_enc.AO_C] = t0
            t0 = 0
            mem64[op + a64_enc.AO_D] = t0
            r0 = 1
            goto .vl_ret

        .vl_err:
            a0 = file
            a1 = mem64[stack + frame.line]
            addr.near @a2, _m_vlist
            invoke sys.diag_err
            r0 = 0
        .vl_ret:
        end
        ret
    end
_m_vlist: byte "malformed AArch64 vector register list", 0

// ============================================================
// SECTION 2: FP & NEON Encoder
// ============================================================
align 4
// is_fp_scalar(abi.arg0=rcls) -> abi.ret0=1 if B/H/S/D/Q else 0
is_fp_scalar:
    do portable
        let a0 @ abi.arg0
        let r0 @ abi.ret0
        if a0 <s a64_enc.RCLS_B then
            r0 = 0
            ret
        end
        if a0 <=s a64_enc.RCLS_Q then
            r0 = 1
            ret
        end
        r0 = 0
        ret
    end

// is_sd(abi.arg0=rcls) -> abi.ret0=1 if S or D else 0
is_sd:
    do portable
        let a0 @ abi.arg0
        let r0 @ abi.ret0
        if a0 == a64_enc.RCLS_S then
            r0 = 1
            ret
        end
        if a0 == a64_enc.RCLS_D then
            r0 = 1
            ret
        end
        r0 = 0
        ret
    end

// fp_ftype(abi.arg0=rcls) -> abi.ret0 = 0(S), 1(D), 3(H), or -1
fp_ftype:
    do portable
        let a0 @ abi.arg0
        let r0 @ abi.ret0
        if a0 == a64_enc.RCLS_S then
            r0 = 0
            ret
        end
        if a0 == a64_enc.RCLS_D then
            r0 = 1
            ret
        end
        if a0 == a64_enc.RCLS_H then
            r0 = 3
            ret
        end
        r0 = -1
        ret
    end

// vec_arr_info(abi.arg0=ARR_*) -> abi.ret0=ok(1/0), abi.arg1=Q(0|1), abi.arg2=sz(0..3)
vec_arr_info:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0
        let t0 @ abi.t0
        assert_distinct r0, a1
        assert_distinct r0, a2
        assert_distinct a1, a2
        if a0 <s a64_enc.ARR_8B then
            r0 = 0
            a1 = 0
            a2 = 0
            ret
        end
        if a0 >s a64_enc.ARR_2D then
            r0 = 0
            a1 = 0
            a2 = 0
            ret
        end
        t0 = a0
        t0 -= 1
        a1 = t0
        a1 &= 1
        a2 = t0
        a2 >>= 1
        r0 = 1
        ret
    end

enc_ldst_fp:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let insn @ abi.s0, mnem @ abi.s1, nops @ abi.s2, o0 @ abi.s3, o1 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(r6: u64, r7: u64, r8: u64, r9: u64, r10: u64, r11: u64, r12: u64, r13: u64, r14: u64, r15: u64, r24: u64, r26: u64, r27: u64, sp0: u64, sp1: u64, sp2: u64, sp3: u64, sp4: u64, sp5: u64, sp6: u64), align 16
            insn = a0
            mnem = mem64[insn + a64_enc.AI_MNEM]
            nops = mem64[insn + a64_enc.AI_NOPS]
            o0 = insn
            o0 += a64_enc.AI_OPS
            o1 = o0
            o1 += a64_enc.AO_SIZE
            t0 = o1
            t0 += a64_enc.AO_SIZE
            mem64[stack + frame.r24] = t0
            // ==== A1. Literal load: ldr s/d/q, label ====
            if nops ~= 2 then
                goto .chk_a2
            end
            a0 = mnem
            addr.near @a1, m_ldr
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .chk_a2
            end
            a4 = mem64[o0 + a64_enc.AO_KIND]
            if a4 ~= a64_enc.AOP_REG then
                goto .chk_a2
            end
            a4 = mem64[o1 + a64_enc.AO_KIND]
            if a4 ~= a64_enc.AOP_IMM then
                goto .chk_a2
            end
            a5 = mem64[o0 + a64_enc.AO_A]
            if a5 <s a64_enc.RCLS_S then
                goto .chk_a2
            end
            if a5 >s a64_enc.RCLS_Q then
                goto .chk_a2
            end
            t0 = a5
            t0 -= a64_enc.RCLS_S
            mem64[stack + frame.r26] = t0
            a0 = mem64[o1 + a64_enc.AO_E]
            invoke expr.eval
            a0 := r0
            if a3 == 0 then
                goto .h_fail
            end
            a4 = mem64[state + kyogre.ST_EV_ROP]
            if a4 ~= 0 then
                goto .h_unsup
            end
            mem64[stack + frame.sp0] = a0
            mem64[stack + frame.sp1] = a1
            a0 = mem64[state + kyogre.ST_EV_RSYM]
            a1 = 1
            invoke core.symbol_needs_reloc
            a0 := r0
            a4 = a0
            t0 = mem64[stack + frame.sp0]
            a0 = t0
            t0 = mem64[stack + frame.sp1]
            a1 = t0
            if a4 == 0 then
                goto .a1_local
            end
            a0 = mem64[state + kyogre.ST_CUR_STMT_OFF]
            a1 = elf64_obj.R_AARCH64_LD_PREL_LO19
            a2 = mem64[state + kyogre.ST_EV_RSYM]
            a3 = mem64[state + kyogre.ST_EV_RADD]
            invoke core.emit_obj_reloc
            a0 = 0
            goto .a1_enc
        .a1_local:
            a4 = mem64[state + kyogre.ST_CUR_DOLLAR]
            a0 -= a4
            t0 = a0
            t0 &= 3
            if t0 ~= 0 then
                goto .h_unsup
            end
            a0 >>>= 2
            movi @a4, 1 << 18
            if a0 >=s a4 then
                goto .h_unsup
            end
            t1 = a4
            t1 = -t1
            if a0 <s t1 then
                goto .h_unsup
            end
        .a1_enc:
            a0 &= 0x7ffff
            a2 = mem64[stack + frame.r26]
            a2 <<= 30
            a2 |= 0x1c << 24
            t1 = a0
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            a2 |= t1
            goto .h_ok
            // ==== A2. Single-reg FP/SIMD load/store: ldr/str/ldur/stur b/h/s/d/q, [...] ====
        .chk_a2:
            if nops ~= 2 then
                goto .chk_a3
            end
            a4 = mem64[o0 + a64_enc.AO_KIND]
            if a4 ~= a64_enc.AOP_REG then
                goto .chk_a3
            end
            a4 = mem64[o1 + a64_enc.AO_KIND]
            if a4 ~= a64_enc.AOP_MEM then
                goto .chk_a3
            end
            a0 = mem64[o0 + a64_enc.AO_A]
            invoke is_fp_scalar
            a0 := r0
            if a0 == 0 then
                goto .chk_a3
            end
            // Check mnem: ldr/str/ldur/stur -> x26=is_load, x27=unscaled_only
            t0 = 1
            mem64[stack + frame.r26] = t0
            t0 = 0
            mem64[stack + frame.r27] = t0
            a0 = mnem
            addr.near @a1, m_ldr
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .a2_go
            end
            t0 = 0
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_str
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .a2_go
            end
            t0 = 1
            mem64[stack + frame.r26] = t0
            t0 = 1
            mem64[stack + frame.r27] = t0
            a0 = mnem
            addr.near @a1, m_ldur
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .a2_go
            end
            t0 = 0
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_stur
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .chk_a3
            end
        .a2_go:
            // Compute sz(x8), opc(x9), shift(x10) from reg class
            a4 = mem64[o0 + a64_enc.AO_A]
            if a4 == a64_enc.RCLS_Q then
                goto .a2_q
            end
            t0 = a4
            t0 -= a64_enc.RCLS_B
            mem64[stack + frame.r8] = t0
            t0 = mem64[stack + frame.r26]
            mem64[stack + frame.r9] = t0
            t0 = mem64[stack + frame.r8]
            mem64[stack + frame.r10] = t0
            goto .a2_mode
        .a2_q:
            t0 = 0
            mem64[stack + frame.r8] = t0
            t0 = mem64[stack + frame.r26]
            t0 += 2
            mem64[stack + frame.r9] = t0
            t0 = 4
            mem64[stack + frame.r10] = t0
        .a2_mode:
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r11] = t0
            if t0 == a64_enc.AMEM_REG then
                goto .a2_reg
            end
            t0 = mem64[stack + frame.r11]
            if t0 == a64_enc.AMEM_POST_REG then
                goto .h_unsup
            end
            // Immediate offset (may be NULL)
            t0 = mem64[stack + frame.r8]
            mem64[stack + frame.sp0] = t0
            t0 = mem64[stack + frame.r9]
            mem64[stack + frame.sp1] = t0
            t0 = mem64[stack + frame.r10]
            mem64[stack + frame.sp2] = t0
            t0 = mem64[stack + frame.r11]
            mem64[stack + frame.sp3] = t0
            a0 = mem64[o1 + a64_enc.AO_E]
            t0 = 0
            mem64[stack + frame.r12] = t0
            if a0 == 0 then
                goto .a2_have_off
            end
            invoke expr.eval
            a0 := r0
            if a3 == 0 then
                goto .a2_off_fail
            end
            mem64[stack + frame.r12] = a0
            // Check lo12(sym) on FP/SIMD unsigned offset ldr/str
            a4 = mem64[state + kyogre.ST_EV_ROP]
            if a4 == 0 then
                goto .a2_have_off
            end
            t0 = mem64[stack + frame.sp2]
            mem64[stack + frame.r10] = t0
            t0 = mem64[stack + frame.sp3]
            mem64[stack + frame.r11] = t0
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r8] = t0
            t0 = mem64[stack + frame.sp1]
            mem64[stack + frame.r9] = t0
            a5 = mem64[state + kyogre.ST_OUT_FMT]
            if a5 ~= kyogre.FMT_ELF64_OBJ then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r11]
            if t0 ~= 0 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r27]
            if t0 ~= 0 then
                goto .h_unsup
            end
            if a4 ~= kyogre.RELOC_OP_LO12 then
                goto .h_unsup
            end
            a2 = mem64[state + kyogre.ST_EV_RSYM]
            if a2 <s 0 then
                goto .h_unsup
            end
            a1 = elf64_obj.R_AARCH64_LDST8_ABS_LO12_NC
            t0 = mem64[stack + frame.r10]
            if t0 == 0 then
                goto .a2_rel_em
            end
            a1 = elf64_obj.R_AARCH64_LDST16_ABS_LO12_NC
            t0 = mem64[stack + frame.r10]
            if t0 == 1 then
                goto .a2_rel_em
            end
            a1 = elf64_obj.R_AARCH64_LDST32_ABS_LO12_NC
            t0 = mem64[stack + frame.r10]
            if t0 == 2 then
                goto .a2_rel_em
            end
            a1 = elf64_obj.R_AARCH64_LDST64_ABS_LO12_NC
            t0 = mem64[stack + frame.r10]
            if t0 == 3 then
                goto .a2_rel_em
            end
            a1 = elf64_obj.R_AARCH64_LDST128_ABS_LO12_NC
        .a2_rel_em:
            t0 = mem64[stack + frame.r8]
            mem64[stack + frame.sp0] = t0
            t0 = mem64[stack + frame.r9]
            mem64[stack + frame.sp1] = t0
            a0 = mem64[state + kyogre.ST_CUR_STMT_OFF]
            a3 = mem64[state + kyogre.ST_EV_RADD]
            invoke core.emit_obj_reloc
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r8] = t0
            t0 = mem64[stack + frame.sp1]
            mem64[stack + frame.r9] = t0
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r13] = t0
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r14] = t0
            a2 = mem64[stack + frame.r8]
            a2 <<= 30
            movi @a5, 0x3d000000
            a2 |= a5
            t1 = mem64[stack + frame.r9]
            t1 <<= 22
            a2 |= t1
            t1 = mem64[stack + frame.r13]
            t1 <<= 5
            a2 |= t1
            t1 = mem64[stack + frame.r14]
            a2 |= t1
            goto .h_ok
        .a2_have_off:
            t0 = mem64[stack + frame.sp2]
            mem64[stack + frame.r10] = t0
            t0 = mem64[stack + frame.sp3]
            mem64[stack + frame.r11] = t0
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r8] = t0
            t0 = mem64[stack + frame.sp1]
            mem64[stack + frame.r9] = t0
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r13] = t0
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r14] = t0
            t0 = mem64[stack + frame.r11]
            if t0 == a64_enc.AMEM_PRE then
                goto .a2_prepost
            end
            t0 = mem64[stack + frame.r11]
            if t0 == a64_enc.AMEM_POST then
                goto .a2_prepost
            end
            // Offset mode: try scaled uoff12 unless unscaled_only
            t0 = mem64[stack + frame.r27]
            if t0 ~= 0 then
                goto .a2_unsc
            end
            t0 = mem64[stack + frame.r12]
            if t0 <s 0 then
                goto .a2_unsc
            end
            t0 = 1
            mem64[stack + frame.r15] = t0
            t1 = mem64[stack + frame.r10]
            if_arch aarch64
                lsl @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shl @t0, cl
                pop rcx
            end
            mem64[stack + frame.r15] = t0
            t0 -= 1
            mem64[stack + frame.r6] = t0
            t0 = mem64[stack + frame.r12]
            t1 = mem64[stack + frame.r6]
            t0 &= t1
            if t0 ~= 0 then
                goto .a2_unsc
            end
            t0 = mem64[stack + frame.r12]
            t1 = mem64[stack + frame.r10]
            if_arch aarch64
                lsr @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shr @t0, cl
                pop rcx
            end
            mem64[stack + frame.r6] = t0
            if t0 >u 4095 then
                goto .a2_unsc
            end
            a2 = mem64[stack + frame.r8]
            a2 <<= 30
            movi @a5, 0x3d000000
            a2 |= a5
            t1 = mem64[stack + frame.r9]
            t1 <<= 22
            a2 |= t1
            t1 = mem64[stack + frame.r6]
            t1 <<= 10
            a2 |= t1
            t1 = mem64[stack + frame.r13]
            t1 <<= 5
            a2 |= t1
            t1 = mem64[stack + frame.r14]
            a2 |= t1
            goto .h_ok
        .a2_unsc:
            t0 = mem64[stack + frame.r12]
            t1 = -256
            if t0 <s t1 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r12]
            if t0 >s 255 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r12]
            t0 &= 0x1ff
            mem64[stack + frame.r6] = t0
            a2 = mem64[stack + frame.r8]
            a2 <<= 30
            a2 |= 0x3c << 24
            t1 = mem64[stack + frame.r9]
            t1 <<= 22
            a2 |= t1
            t1 = mem64[stack + frame.r6]
            t1 <<= 12
            a2 |= t1
            t1 = mem64[stack + frame.r13]
            t1 <<= 5
            a2 |= t1
            t1 = mem64[stack + frame.r14]
            a2 |= t1
            goto .h_ok
        .a2_prepost:
            t0 = mem64[stack + frame.r27]
            if t0 ~= 0 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r12]
            t1 = -256
            if t0 <s t1 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r12]
            if t0 >s 255 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r12]
            t0 &= 0x1ff
            mem64[stack + frame.r6] = t0
            t0 = 1
            mem64[stack + frame.r7] = t0
            t0 = 3
            mem64[stack + frame.r15] = t0
            t0 = mem64[stack + frame.r11]
            if t0 == a64_enc.AMEM_PRE then
                t0 = mem64[stack + frame.r15]
                mem64[stack + frame.r7] = t0
            else
                t0 = mem64[stack + frame.r7]
                mem64[stack + frame.r7] = t0
            end
            a2 = mem64[stack + frame.r8]
            a2 <<= 30
            a2 |= 0x3c << 24
            t1 = mem64[stack + frame.r9]
            t1 <<= 22
            a2 |= t1
            t1 = mem64[stack + frame.r6]
            t1 <<= 12
            a2 |= t1
            t1 = mem64[stack + frame.r7]
            t1 <<= 10
            a2 |= t1
            t1 = mem64[stack + frame.r13]
            t1 <<= 5
            a2 |= t1
            t1 = mem64[stack + frame.r14]
            a2 |= t1
            goto .h_ok
        .a2_off_fail:
            goto .h_fail
        .a2_reg:
            t0 = mem64[stack + frame.r27]
            if t0 ~= 0 then
                goto .h_unsup
            end
            a4 = mem64[o1 + a64_enc.AO_C]
            if a4 == a64_enc.RCLS_X then
                t0 = 1
                mem64[stack + frame.r12] = t0
            else
                t0 = 0
                mem64[stack + frame.r12] = t0
            end
            t0 = 3
            mem64[stack + frame.r13] = t0
            t0 = 0
            mem64[stack + frame.r14] = t0
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_F]
            mem64[stack + frame.r15] = t0
            if t0 ~= 0 then
                goto .a2_reg_mod
            end
            t0 = mem64[stack + frame.r12]
            if t0 == 0 then
                goto .h_unsup
            end
            goto .a2_reg_emit
        .a2_reg_mod:
            t0 = mem64[stack + frame.r15]
            if t0 ~= a64_enc.AMOD_LSL then
                goto .a2_reg_ext
            end
            t0 = mem64[stack + frame.r12]
            if t0 == 0 then
                goto .h_unsup
            end
            t0 = 3
            mem64[stack + frame.r13] = t0
            goto .a2_reg_amt
        .a2_reg_ext:
            t0 = mem64[stack + frame.r8]
            mem64[stack + frame.sp0] = t0
            t0 = mem64[stack + frame.r9]
            mem64[stack + frame.sp1] = t0
            t0 = mem64[stack + frame.r10]
            mem64[stack + frame.sp2] = t0
            t0 = mem64[stack + frame.r14]
            mem64[stack + frame.sp3] = t0
            a0 = mem64[stack + frame.r15]
            invoke a64_enc.mod_to_ext
            a0 := r0
            mem64[stack + frame.r13] = a0
            t0 = mem64[stack + frame.sp2]
            mem64[stack + frame.r10] = t0
            t0 = mem64[stack + frame.sp3]
            mem64[stack + frame.r14] = t0
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r8] = t0
            t0 = mem64[stack + frame.sp1]
            mem64[stack + frame.r9] = t0
            t0 = mem64[stack + frame.r13]
            if t0 == 2 then
                goto .a2_reg_wext
            end
            t0 = mem64[stack + frame.r13]
            if t0 == 6 then
                goto .a2_reg_wext
            end
            t0 = mem64[stack + frame.r13]
            if t0 ~= 7 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r12]
            if t0 == 0 then
                goto .h_unsup
            end
            goto .a2_reg_amt
        .a2_reg_wext:
            t0 = mem64[stack + frame.r12]
            if t0 ~= 0 then
                goto .h_unsup
            end
        .a2_reg_amt:
            a0 = mem64[o1 + a64_enc.AO_G]
            if a0 == 0 then
                goto .a2_reg_emit
            end
            t0 = mem64[stack + frame.r8]
            mem64[stack + frame.sp0] = t0
            t0 = mem64[stack + frame.r9]
            mem64[stack + frame.sp1] = t0
            t0 = mem64[stack + frame.r10]
            mem64[stack + frame.sp2] = t0
            t0 = mem64[stack + frame.r13]
            mem64[stack + frame.sp3] = t0
            invoke expr.eval
            a0 := r0
            t0 = mem64[stack + frame.sp2]
            mem64[stack + frame.r10] = t0
            t0 = mem64[stack + frame.sp3]
            mem64[stack + frame.r13] = t0
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r8] = t0
            t0 = mem64[stack + frame.sp1]
            mem64[stack + frame.r9] = t0
            if a3 == 0 then
                goto .h_fail
            end
            t1 = mem64[stack + frame.r10]
            if a0 == t1 then
                goto .a2_set_s
            end
            if a0 == 0 then
                goto .a2_reg_emit
            end
            goto .h_unsup
        .a2_set_s:
            t0 = 1
            mem64[stack + frame.r14] = t0
        .a2_reg_emit:
            a4 = mem64[o1 + a64_enc.AO_D]
            a5 = mem64[o1 + a64_enc.AO_B]
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            a2 = mem64[stack + frame.r8]
            a2 <<= 30
            a2 |= 0x3c << 24
            t1 = mem64[stack + frame.r9]
            t1 <<= 22
            a2 |= t1
            a2 |= 1 << 21
            t1 = a4
            t1 <<= 16
            a2 |= t1
            t1 = mem64[stack + frame.r13]
            t1 <<= 13
            a2 |= t1
            t1 = mem64[stack + frame.r14]
            t1 <<= 12
            a2 |= t1
            a2 |= 2 << 10
            t1 = a5
            t1 <<= 5
            a2 |= t1
            t1 = mem64[stack + frame.r6]
            a2 |= t1
            goto .h_ok
            // ==== A3. Pair FP/SIMD load/store: ldp/stp/ldnp/stnp s/d/q ====
        .chk_a3:
            if nops ~= 3 then
                goto .chk_a4
            end
            a4 = mem64[o0 + a64_enc.AO_KIND]
            if a4 ~= a64_enc.AOP_REG then
                goto .chk_a4
            end
            a4 = mem64[o1 + a64_enc.AO_KIND]
            if a4 ~= a64_enc.AOP_REG then
                goto .chk_a4
            end
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_KIND]
            a4 = t0
            if a4 ~= a64_enc.AOP_MEM then
                goto .chk_a4
            end
            a5 = mem64[o0 + a64_enc.AO_A]
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .chk_a4
            end
            if a5 <s a64_enc.RCLS_S then
                goto .chk_a4
            end
            if a5 >s a64_enc.RCLS_Q then
                goto .chk_a4
            end
            t0 = 1
            mem64[stack + frame.r26] = t0
            t0 = 0
            mem64[stack + frame.r27] = t0
            a0 = mnem
            addr.near @a1, m_ldp
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .a3_go
            end
            t0 = 0
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_stp
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .a3_go
            end
            t0 = 1
            mem64[stack + frame.r26] = t0
            t0 = 1
            mem64[stack + frame.r27] = t0
            a0 = mnem
            addr.near @a1, m_ldnp
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .a3_go
            end
            t0 = 0
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_stnp
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .chk_a4
            end
        .a3_go:
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r8] = t0
            if t0 == a64_enc.AMEM_REG then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r8]
            if t0 == a64_enc.AMEM_POST_REG then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r27]
            if t0 == 0 then
                goto .a3_nt_ok
            end
            t0 = mem64[stack + frame.r8]
            if t0 ~= 0 then
                goto .h_unsup
            end
        .a3_nt_ok:
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r9] = t0
            t0 -= a64_enc.RCLS_S
            mem64[stack + frame.r9] = t0
            t0 += 2
            mem64[stack + frame.r10] = t0
            t0 = 1
            mem64[stack + frame.r11] = t0
            t1 = mem64[stack + frame.r10]
            if_arch aarch64
                lsl @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shl @t0, cl
                pop rcx
            end
            mem64[stack + frame.r11] = t0
            t0 = mem64[stack + frame.r8]
            mem64[stack + frame.sp0] = t0
            t0 = mem64[stack + frame.r9]
            mem64[stack + frame.sp1] = t0
            t0 = mem64[stack + frame.r10]
            mem64[stack + frame.sp2] = t0
            t0 = mem64[stack + frame.r11]
            mem64[stack + frame.sp3] = t0
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_E]
            a0 = t0
            t0 = 0
            mem64[stack + frame.r12] = t0
            if a0 == 0 then
                goto .a3_off_ok
            end
            invoke expr.eval
            a0 := r0
            if a3 == 0 then
                goto .a3_off_fail
            end
            mem64[stack + frame.r12] = a0
        .a3_off_ok:
            t0 = mem64[stack + frame.sp2]
            mem64[stack + frame.r10] = t0
            t0 = mem64[stack + frame.sp3]
            mem64[stack + frame.r11] = t0
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r8] = t0
            t0 = mem64[stack + frame.sp1]
            mem64[stack + frame.r9] = t0
            t0 = mem64[stack + frame.r11]
            t0 -= 1
            mem64[stack + frame.r6] = t0
            t0 = mem64[stack + frame.r12]
            t1 = mem64[stack + frame.r6]
            t0 &= t1
            if t0 ~= 0 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r12]
            t1 = mem64[stack + frame.r10]
            if_arch aarch64
                asr @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                sar @t0, cl
                pop rcx
            end
            mem64[stack + frame.r12] = t0
            t1 = -64
            if t0 <s t1 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r12]
            if t0 >s 63 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r12]
            t0 &= 0x7f
            mem64[stack + frame.r12] = t0
            t0 = 0
            mem64[stack + frame.r7] = t0
            t0 = mem64[stack + frame.r27]
            if t0 ~= 0 then
                goto .a3_emit
            end
            t0 = 2
            mem64[stack + frame.r7] = t0
            t0 = mem64[stack + frame.r8]
            if t0 ~= a64_enc.AMEM_POST then
                goto .a3_mpre
            end
            t0 = 1
            mem64[stack + frame.r7] = t0
            goto .a3_emit
        .a3_mpre:
            t0 = mem64[stack + frame.r8]
            if t0 ~= a64_enc.AMEM_PRE then
                goto .a3_emit
            end
            t0 = 3
            mem64[stack + frame.r7] = t0
        .a3_emit:
            a4 = mem64[o0 + a64_enc.AO_B]
            a5 = mem64[o1 + a64_enc.AO_B]
            // Reject constrained unpredictable ldp Rt == Rt2 (matching GP ldp & llvm-mc)
            t0 = mem64[stack + frame.r26]
            if t0 == 0 then
                goto .a3_ov_ok
            end
            t0 = mem64[stack + frame.r27]
            if t0 ~= 0 then
                goto .a3_ov_ok
            end
            if a4 == a5 then
                goto .h_unsup
            end
        .a3_ov_ok:
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            a2 = mem64[stack + frame.r9]
            a2 <<= 30
            movi @t0, 0x2c000000
            mem64[stack + frame.r15] = t0
            t1 = mem64[stack + frame.r15]
            a2 |= t1
            t1 = mem64[stack + frame.r7]
            t1 <<= 23
            a2 |= t1
            t1 = mem64[stack + frame.r26]
            t1 <<= 22
            a2 |= t1
            t1 = mem64[stack + frame.r12]
            t1 <<= 15
            a2 |= t1
            t1 = a5
            t1 <<= 10
            a2 |= t1
            t1 = mem64[stack + frame.r6]
            t1 <<= 5
            a2 |= t1
            a2 |= a4
            goto .h_ok
        .a3_off_fail:
            goto .h_fail
            // ==== A4. Structure load/store: ld1..4/st1..4 (multi & single-lane) and ld1r..4r ====
        .chk_a4:
            if nops ~= 2 then
                goto .h_not
            end
            a4 = mem64[o0 + a64_enc.AO_KIND]
            if a4 ~= a64_enc.AOP_VLIST then
                goto .h_not
            end
            a4 = mem64[o1 + a64_enc.AO_KIND]
            if a4 ~= a64_enc.AOP_MEM then
                goto .h_not
            end
            // Lookup mnemonic in .t_ldst_s: {name, (is_repl<<8)|(is_load<<4)|nstruct}
            a0 = mnem
            addr.near @a1, _t_ldst_s
            invoke lookup_tbl
            a0 := r0
            a1 := r1
            if a0 == 0 then
                goto .h_not
            end
            t0 = a1
            t0 >>= 4
            t0 &= 0x1
            mem64[stack + frame.r26] = t0
            t0 = a1
            t0 &= 0xf
            mem64[stack + frame.r27] = t0
            t0 = a1
            t0 &= 0x100
            if t0 ~= 0 then
                goto .a4_repl
            end
            a4 = mem64[o0 + a64_enc.AO_D]
            if a4 ~= 0 then
                goto .a4_lane
            end
            // --- Multiple structures: ld1..4 / st1..4 ---
            a0 = mem64[o0 + a64_enc.AO_C]
            invoke vec_arr_info
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
            mem64[stack + frame.r8] = a1
            mem64[stack + frame.r9] = a2
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r10] = t0
            t0 = mem64[stack + frame.r27]
            if t0 == 1 then
                goto .a4_m1
            end
            // ld2/ld3/ld4 / st2/st3/st4: count must equal nstruct, .1d is illegal
            t0 = mem64[stack + frame.r10]
            t1 = mem64[stack + frame.r27]
            if t0 ~= t1 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r9]
            if t0 ~= 3 then
                goto .a4_m234
            end
            t0 = mem64[stack + frame.r8]
            if t0 == 0 then
                goto .h_unsup
            end
        .a4_m234:
            addr.near @t0, _ldn_op4
            mem64[stack + frame.r11] = t0
            t1 = mem64[stack + frame.r27]
            t0 = mem8[t0 + t1]
            t0:32 = t0:32
            mem64[stack + frame.r11] = t0
            goto .a4_m_emit
        .a4_m1:
            addr.near @t0, _ld1_op4
            mem64[stack + frame.r11] = t0
            t1 = mem64[stack + frame.r10]
            t0 = mem8[t0 + t1]
            t0:32 = t0:32
            mem64[stack + frame.r11] = t0
        .a4_m_emit:
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r12] = t0
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r13] = t0
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r14] = t0
            if t0 ~= a64_enc.AMEM_OFF then
                goto .a4_post
            end
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_E]
            mem64[stack + frame.r15] = t0
            if t0 ~= 0 then
                goto .h_unsup
            end
            a2 = mem64[stack + frame.r8]
            a2 <<= 30
            a2 |= 0x0c << 24
            t1 = mem64[stack + frame.r26]
            t1 <<= 22
            a2 |= t1
            t1 = mem64[stack + frame.r11]
            t1 <<= 12
            a2 |= t1
            t1 = mem64[stack + frame.r9]
            t1 <<= 10
            a2 |= t1
            t1 = mem64[stack + frame.r12]
            t1 <<= 5
            a2 |= t1
            t1 = mem64[stack + frame.r13]
            a2 |= t1
            goto .h_ok
        .a4_post:
            t0 = mem64[stack + frame.r14]
            if t0 ~= a64_enc.AMEM_POST then
                goto .a4_post_reg
            end
            t0 = mem64[stack + frame.r8]
            mem64[stack + frame.sp0] = t0
            t0 = mem64[stack + frame.r9]
            mem64[stack + frame.sp1] = t0
            t0 = mem64[stack + frame.r10]
            mem64[stack + frame.sp2] = t0
            t0 = mem64[stack + frame.r11]
            mem64[stack + frame.sp3] = t0
            t0 = mem64[stack + frame.r12]
            mem64[stack + frame.sp4] = t0
            t0 = mem64[stack + frame.r13]
            mem64[stack + frame.sp5] = t0
            a0 = mem64[o1 + a64_enc.AO_E]
            invoke expr.eval
            a0 := r0
            t0 = mem64[stack + frame.sp4]
            mem64[stack + frame.r12] = t0
            t0 = mem64[stack + frame.sp5]
            mem64[stack + frame.r13] = t0
            t0 = mem64[stack + frame.sp2]
            mem64[stack + frame.r10] = t0
            t0 = mem64[stack + frame.sp3]
            mem64[stack + frame.r11] = t0
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r8] = t0
            t0 = mem64[stack + frame.sp1]
            mem64[stack + frame.r9] = t0
            if a3 == 0 then
                goto .h_fail
            end
            a4 = 8
            a5 = 16
            t0 = mem64[stack + frame.r8]
            if t0 ~= 0 then
                a4 = a5
            else
            end
            t0 = mem64[stack + frame.r10]
            t0 *= a4
            a4 = t0
            if a0 ~= a4 then
                goto .h_unsup
            end
            a2 = mem64[stack + frame.r8]
            a2 <<= 30
            a2 |= 0x0c << 24
            a2 |= 1 << 23
            t1 = mem64[stack + frame.r26]
            t1 <<= 22
            a2 |= t1
            a2 |= 31 << 16
            t1 = mem64[stack + frame.r11]
            t1 <<= 12
            a2 |= t1
            t1 = mem64[stack + frame.r9]
            t1 <<= 10
            a2 |= t1
            t1 = mem64[stack + frame.r12]
            t1 <<= 5
            a2 |= t1
            t1 = mem64[stack + frame.r13]
            a2 |= t1
            goto .h_ok
        .a4_post_reg:
            t0 = mem64[stack + frame.r14]
            if t0 ~= a64_enc.AMEM_POST_REG then
                goto .h_unsup
            end
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_E]
            mem64[stack + frame.r15] = t0
            if t0 == 31 then
                goto .h_unsup
            end
            a2 = mem64[stack + frame.r8]
            a2 <<= 30
            a2 |= 0x0c << 24
            a2 |= 1 << 23
            t1 = mem64[stack + frame.r26]
            t1 <<= 22
            a2 |= t1
            t1 = mem64[stack + frame.r15]
            t1 <<= 16
            a2 |= t1
            t1 = mem64[stack + frame.r11]
            t1 <<= 12
            a2 |= t1
            t1 = mem64[stack + frame.r9]
            t1 <<= 10
            a2 |= t1
            t1 = mem64[stack + frame.r12]
            t1 <<= 5
            a2 |= t1
            t1 = mem64[stack + frame.r13]
            a2 |= t1
            goto .h_ok
            // --- Replicate: ld1r..ld4r ---
        .a4_repl:
            a4 = mem64[o0 + a64_enc.AO_D]
            if a4 ~= 0 then
                goto .h_unsup
            end
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r10] = t0
            t1 = mem64[stack + frame.r27]
            if t0 ~= t1 then
                goto .h_unsup
            end
            a0 = mem64[o0 + a64_enc.AO_C]
            invoke vec_arr_info
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
            // Build base word in x8: (Q<<30)|(0x0d<<24)|(1<<22)|(R<<21)|(0x6<<13)|(op0<<13)|(sz<<10)|(rn<<5)|rt
            a4 = mem64[stack + frame.r27]
            a4 -= 1
            a5 = a4
            a5 &= 1
            t0 = a4
            t0 >>= 1
            t0 &= 0x1
            mem64[stack + frame.r6] = t0
            t0 |= 6
            mem64[stack + frame.r6] = t0
            movi @t0, 0xd000000
            mem64[stack + frame.r8] = t0
            t1 = a1
            t1 <<= 30
            t0 |= t1
            mem64[stack + frame.r8] = t0
            t0 |= 1 << 22
            mem64[stack + frame.r8] = t0
            t1 = a5
            t1 <<= 21
            t0 |= t1
            mem64[stack + frame.r8] = t0
            t1 = mem64[stack + frame.r6]
            t1 <<= 13
            t0 |= t1
            mem64[stack + frame.r8] = t0
            t1 = a2
            t1 <<= 10
            t0 |= t1
            mem64[stack + frame.r8] = t0
            a4 = mem64[o1 + a64_enc.AO_B]
            t0 = mem64[stack + frame.r8]
            t1 = a4
            t1 <<= 5
            t0 |= t1
            mem64[stack + frame.r8] = t0
            a4 = mem64[o0 + a64_enc.AO_A]
            t0 = mem64[stack + frame.r8]
            t0 |= a4
            mem64[stack + frame.r8] = t0
            t0 = mem64[stack + frame.r27]
            t1 = a2
            if_arch aarch64
                lsl @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shl @t0, cl
                pop rcx
            end
            mem64[stack + frame.r9] = t0
            goto .a4_0d_mode
            // --- Single-structure lane: ld1..4/st1..4 {v0.<c>, ...}[idx] ---
        .a4_lane:
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r10] = t0
            t1 = mem64[stack + frame.r27]
            if t0 ~= t1 then
                goto .h_unsup
            end
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_E]
            mem64[stack + frame.r11] = t0
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_F]
            mem64[stack + frame.r12] = t0
            // Compute Q(x4), op21(x5), S(x6), size(x7)
            t0 = mem64[stack + frame.r11]
            if t0 == 0 then
                goto .a4_lb
            end
            t0 = mem64[stack + frame.r11]
            if t0 == 1 then
                goto .a4_lh
            end
            t0 = mem64[stack + frame.r11]
            if t0 == 2 then
                goto .a4_ls
            end
            // lsz == 3 (.d): op21=2, Q=idx[0], S=0, size=1
            a4 = mem64[stack + frame.r12]
            a4 &= 1
            a5 = 2
            t0 = 0
            mem64[stack + frame.r6] = t0
            t0 = 1
            mem64[stack + frame.r7] = t0
            goto .a4_l_pack
        .a4_lb:
            a4 = mem64[stack + frame.r12]
            a4 >>= 3
            a4 &= 0x1
            a5 = 0
            t0 = mem64[stack + frame.r12]
            t0 >>= 2
            t0 &= 0x1
            mem64[stack + frame.r6] = t0
            t0 = mem64[stack + frame.r12]
            t0 &= 3
            mem64[stack + frame.r7] = t0
            goto .a4_l_pack
        .a4_lh:
            a4 = mem64[stack + frame.r12]
            a4 >>= 2
            a4 &= 0x1
            a5 = 1
            t0 = mem64[stack + frame.r12]
            t0 >>= 1
            t0 &= 0x1
            mem64[stack + frame.r6] = t0
            t0 = mem64[stack + frame.r12]
            t0 &= 1
            mem64[stack + frame.r7] = t0
            t0 <<= 1
            mem64[stack + frame.r7] = t0
            goto .a4_l_pack
        .a4_ls:
            a4 = mem64[stack + frame.r12]
            a4 >>= 1
            a4 &= 0x1
            a5 = 2
            t0 = mem64[stack + frame.r12]
            t0 &= 1
            mem64[stack + frame.r6] = t0
            t0 = 0
            mem64[stack + frame.r7] = t0
        .a4_l_pack:
            t0 = mem64[stack + frame.r27]
            t0 -= 1
            mem64[stack + frame.r13] = t0
            t0 &= 1
            mem64[stack + frame.r14] = t0
            t0 = mem64[stack + frame.r13]
            t0 >>= 1
            t0 &= 0x1
            mem64[stack + frame.r15] = t0
            t1 = a5
            t1 <<= 1
            t0 |= t1
            a5 = t0
            movi @t0, 0xd000000
            mem64[stack + frame.r8] = t0
            t1 = a4
            t1 <<= 30
            t0 |= t1
            mem64[stack + frame.r8] = t0
            t1 = mem64[stack + frame.r26]
            t1 <<= 22
            t0 |= t1
            mem64[stack + frame.r8] = t0
            t1 = mem64[stack + frame.r14]
            t1 <<= 21
            t0 |= t1
            mem64[stack + frame.r8] = t0
            t1 = a5
            t1 <<= 13
            t0 |= t1
            mem64[stack + frame.r8] = t0
            t1 = mem64[stack + frame.r6]
            t1 <<= 12
            t0 |= t1
            mem64[stack + frame.r8] = t0
            t1 = mem64[stack + frame.r7]
            t1 <<= 10
            t0 |= t1
            mem64[stack + frame.r8] = t0
            a4 = mem64[o1 + a64_enc.AO_B]
            t0 = mem64[stack + frame.r8]
            t1 = a4
            t1 <<= 5
            t0 |= t1
            mem64[stack + frame.r8] = t0
            a4 = mem64[o0 + a64_enc.AO_A]
            t0 = mem64[stack + frame.r8]
            t0 |= a4
            mem64[stack + frame.r8] = t0
            t0 = mem64[stack + frame.r27]
            t1 = mem64[stack + frame.r11]
            if_arch aarch64
                lsl @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shl @t0, cl
                pop rcx
            end
            mem64[stack + frame.r9] = t0
        .a4_0d_mode:
            // Shared addressing mode finish for 0x0D replicate & single-lane (x8=base, x9=exp_imm)
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r14] = t0
            if t0 ~= a64_enc.AMEM_OFF then
                goto .a4_0d_post
            end
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_E]
            mem64[stack + frame.r15] = t0
            if t0 ~= 0 then
                goto .h_unsup
            end
            a2 = mem64[stack + frame.r8]
            goto .h_ok
        .a4_0d_post:
            t0 = mem64[stack + frame.r14]
            if t0 ~= a64_enc.AMEM_POST then
                goto .a4_0d_preg
            end
            t0 = mem64[stack + frame.r8]
            mem64[stack + frame.sp0] = t0
            t0 = mem64[stack + frame.r9]
            mem64[stack + frame.sp1] = t0
            a0 = mem64[o1 + a64_enc.AO_E]
            invoke expr.eval
            a0 := r0
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r8] = t0
            t0 = mem64[stack + frame.sp1]
            mem64[stack + frame.r9] = t0
            if a3 == 0 then
                goto .h_fail
            end
            if a1 ~= 0 then
                goto .h_unsup
            end
            t1 = mem64[stack + frame.r9]
            if a0 ~= t1 then
                goto .h_unsup
            end
            a2 = mem64[stack + frame.r8]
            a2 |= 1 << 23
            a2 |= 31 << 16
            goto .h_ok
        .a4_0d_preg:
            t0 = mem64[stack + frame.r14]
            if t0 ~= a64_enc.AMEM_POST_REG then
                goto .h_unsup
            end
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_E]
            mem64[stack + frame.r15] = t0
            if t0 == 31 then
                goto .h_unsup
            end
            a2 = mem64[stack + frame.r8]
            a2 |= 1 << 23
            t1 = mem64[stack + frame.r15]
            t1 <<= 16
            a2 |= t1
            goto .h_ok
        .h_not:
            r0 = 0
            r1 = 0
            goto .h_ret
        .h_ok:
            r1 := a2
            r0 = 1
            goto .h_ret
        .h_unsup:
            r0 = 2
            r1 = 0
            goto .h_ret
        .h_fail:
            r0 = 3
            r1 = 0
        .h_ret:
        end
        ret
    end

_ld1_op4: byte 0, 0x7, 0xa, 0x6, 0x2, 0, 0, 0
_ldn_op4: byte 0, 0, 0x8, 0x4, 0x0, 0, 0, 0
align 8
_t_ldst_s:
    qword m_ld1,  (0<<8)|(1<<4)|1, m_st1,  (0<<8)|(0<<4)|1
    qword m_ld2,  (0<<8)|(1<<4)|2, m_st2,  (0<<8)|(0<<4)|2
    qword m_ld3,  (0<<8)|(1<<4)|3, m_st3,  (0<<8)|(0<<4)|3
    qword m_ld4,  (0<<8)|(1<<4)|4, m_st4,  (0<<8)|(0<<4)|4
    qword m_ld1r, (1<<8)|(1<<4)|1, m_ld2r, (1<<8)|(1<<4)|2
    qword m_ld3r, (1<<8)|(1<<4)|3, m_ld4r, (1<<8)|(1<<4)|4, 0, 0
align 4

enc_scalar_fp3:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let insn @ abi.s0, mnem @ abi.s1, nops @ abi.s2, o0 @ abi.s3, o1 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(r6: u64, r7: u64, r8: u64, r9: u64, r24: u64, r25: u64, r26: u64, r27: u64, sp0: u64, sp1: u64, sp2: u64, sp3: u64, sp4: u64, sp5: u64, sp6: u64), align 16
            insn = a0
            mnem = mem64[insn + a64_enc.AI_MNEM]
            nops = mem64[insn + a64_enc.AI_NOPS]
            o0 = insn
            o0 += a64_enc.AI_OPS
            o1 = o0
            o1 += a64_enc.AO_SIZE
            t0 = o1
            t0 += a64_enc.AO_SIZE
            mem64[stack + frame.r24] = t0
            t0 = o1
            t0 += a64_enc.AO_SIZE
            t0 += a64_enc.AO_SIZE
            mem64[stack + frame.r25] = t0
            // ==== B1. Scalar FP 2-source & Scalar AdvSIMD 3-same ====
        .chk_b1:
            if nops ~= 3 then
                goto .chk_b2
            end
            a4 = mem64[o0 + a64_enc.AO_KIND]
            if a4 ~= a64_enc.AOP_REG then
                goto .chk_b2
            end
            a4 = mem64[o1 + a64_enc.AO_KIND]
            if a4 ~= a64_enc.AOP_REG then
                goto .chk_b2
            end
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_KIND]
            a4 = t0
            if a4 ~= a64_enc.AOP_REG then
                goto .chk_b2
            end
            a5 = mem64[o0 + a64_enc.AO_A]
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .chk_b1_3diff
            end
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .chk_b2
            end
            a0 = a5
            invoke fp_ftype
            a0 := r0
            if a0 <s 0 then
                goto .chk_b1_simd
            end
            mem64[stack + frame.r26] = a0
            a0 = mnem
            addr.near @a1, t_sf2
            invoke lookup_tbl
            a0 := r0
            a1 := r1
            if a0 == 0 then
                goto .chk_b1_simd
            end
            // x1 = op4
            movi @a2, 0x1e200800
            t1 = mem64[stack + frame.r26]
            t1 <<= 22
            a2 |= t1
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r7] = t0
            t1 = mem64[stack + frame.r7]
            t1 <<= 16
            a2 |= t1
            t1 = a1
            t1 <<= 12
            a2 |= t1
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r7] = t0
            t1 = mem64[stack + frame.r7]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r7] = t0
            t1 = mem64[stack + frame.r7]
            a2 |= t1
            goto .h_ok
        .chk_b1_simd:
            // Scalar AdvSIMD 3-same (integer t_si3 & FP t_sf3)
            a5 = mem64[o0 + a64_enc.AO_A]
            if a5 <s a64_enc.RCLS_B then
                goto .chk_b2
            end
            if a5 >s a64_enc.RCLS_D then
                goto .chk_b2
            end
            t0 = a5
            t0 -= a64_enc.RCLS_B
            mem64[stack + frame.r27] = t0
            a0 = mnem
            addr.near @a1, t_si3
            invoke lookup_tbl
            a0 := r0
            a1 := r1
            if a0 == 0 then
                goto .chk_b1_sf3
            end
            a4 = a1
            a4 >>= 16
            a4 &= 0xf
            t0 = a4
            t1 = mem64[stack + frame.r27]
            if_arch aarch64
                lsr @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shr @t0, cl
                pop rcx
            end
            a4 = t0
            t0 = a4
            t0 &= 0x1
            if t0 == 0 then
                goto .chk_b2
            end
            a4 = a1
            a4 >>= 8
            a4 &= 0x1
            a5 = a1
            a5 &= 0x1f
            goto .b1s_emit
        .chk_b1_sf3:
            // Check RDM scalar sqrdmlah/sqrdmlsh (h/s -> sz in 1..2, bit 21 = 0)
            t0 = mem64[stack + frame.r27]
            if t0 <s 1 then
                goto .chk_b2
            end
            t0 = mem64[stack + frame.r27]
            if t0 >s 2 then
                goto .chk_b1_sf3_go
            end
            a4 = 0x10
            a0 = mnem
            addr.near @a1, m_sqrdmlah
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .b1_rdm_emit
            end
            a4 = 0x11
            a0 = mnem
            addr.near @a1, m_sqrdmlsh
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .chk_b1_sf3_go
            end
        .b1_rdm_emit:
            movi @a2, 0x7e000400
            t1 = mem64[stack + frame.r27]
            t1 <<= 22
            a2 |= t1
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            t1 <<= 16
            a2 |= t1
            t1 = a4
            t1 <<= 11
            a2 |= t1
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            a2 |= t1
            goto .h_ok
        .chk_b1_sf3_go:
            a0 = mnem
            addr.near @a1, t_sf3
            invoke lookup_tbl
            a0 := r0
            a1 := r1
            if a0 == 0 then
                goto .chk_b2
            end
            a4 = a1
            a4 >>= 16
            a4 &= 0x1
            t0 = a1
            t0 >>= 8
            t0 &= 0x1
            mem64[stack + frame.r6] = t0
            a5 = a1
            a5 &= 0x1f
            t0 = mem64[stack + frame.r27]
            if t0 == 1 then
                goto .b1_sf3_h
            end
            t0 = mem64[stack + frame.r27]
            t0 -= 2
            mem64[stack + frame.r7] = t0
            t1 = mem64[stack + frame.r6]
            t1 <<= 1
            t0 |= t1
            mem64[stack + frame.r27] = t0
            goto .b1s_emit
        .b1_sf3_h:
            // Scalar FP16 3-same: 0x5e400400 | (U<<29) | (sz_hi<<23) | (rm<<16) | ((op5&7)<<11)
            a5 &= 7
            movi @a2, 0x5e400400
            t1 = a4
            t1 <<= 29
            a2 |= t1
            t1 = mem64[stack + frame.r6]
            t1 <<= 23
            a2 |= t1
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            t1 <<= 16
            a2 |= t1
            t1 = a5
            t1 <<= 11
            a2 |= t1
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            a2 |= t1
            goto .h_ok
        .b1s_emit:
            movi @a2, 0x5e200400
            t1 = a4
            t1 <<= 29
            a2 |= t1
            t1 = mem64[stack + frame.r27]
            t1 <<= 22
            a2 |= t1
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            t1 <<= 16
            a2 |= t1
            t1 = a5
            t1 <<= 11
            a2 |= t1
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            a2 |= t1
            goto .h_ok
        .chk_b1_3diff:
            // Scalar 3-different: sqdmlal/sqdmlsl/sqdmull s, h, h (sz=1) or d, s, s (sz=2)
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r7] = t0
            t0 = mem64[stack + frame.r6]
            t1 = mem64[stack + frame.r7]
            if t0 ~= t1 then
                goto .chk_b2
            end
            t0 = mem64[stack + frame.r6]
            if t0 <s a64_enc.RCLS_H then
                goto .chk_b2
            end
            t0 = mem64[stack + frame.r6]
            if t0 >s a64_enc.RCLS_S then
                goto .chk_b2
            end
            a4 = mem64[stack + frame.r6]
            a4 += 1
            if a5 ~= a4 then
                goto .chk_b2
            end
            t0 = mem64[stack + frame.r6]
            t0 -= a64_enc.RCLS_B
            mem64[stack + frame.r27] = t0
            a4 = 0x9
            a0 = mnem
            addr.near @a1, m_sqdmlal
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .b1_3d_emit
            end
            a4 = 0xb
            a0 = mnem
            addr.near @a1, m_sqdmlsl
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .b1_3d_emit
            end
            a4 = 0xd
            a0 = mnem
            addr.near @a1, m_sqdmull
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .chk_b2
            end
        .b1_3d_emit:
            movi @a2, 0x5e200000
            t1 = mem64[stack + frame.r27]
            t1 <<= 22
            a2 |= t1
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            t1 <<= 16
            a2 |= t1
            t1 = a4
            t1 <<= 12
            a2 |= t1
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            a2 |= t1
            goto .h_ok
            // ==== B2. Scalar FP 3-source FMA: fmadd/fmsub/fnmadd/fnmsub ====
        .chk_b2:
            if nops ~= 4 then
                goto .h_not
            end
            a4 = mem64[o0 + a64_enc.AO_KIND]
            if a4 ~= a64_enc.AOP_REG then
                goto .h_not
            end
            a4 = mem64[o1 + a64_enc.AO_KIND]
            if a4 ~= a64_enc.AOP_REG then
                goto .h_not
            end
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_KIND]
            a4 = t0
            if a4 == a64_enc.AOP_IMM then
                goto .chk_b6_ccmp
            end
            if a4 ~= a64_enc.AOP_REG then
                goto .h_not
            end
            t0 = mem64[stack + frame.r25]
            t0 = mem64[t0 + a64_enc.AO_KIND]
            a4 = t0
            if a4 ~= a64_enc.AOP_REG then
                goto .chk_b6
            end
            a5 = mem64[o0 + a64_enc.AO_A]
            a0 = a5
            invoke fp_ftype
            a0 := r0
            if a0 <s 0 then
                goto .h_not
            end
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .h_not
            end
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .h_not
            end
            t0 = mem64[stack + frame.r25]
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .h_not
            end
            t0 = 0
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_fmadd
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .b2_go
            end
            t0 = 1
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_fmsub
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .b2_go
            end
            t0 = 2
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_fnmadd
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .b2_go
            end
            t0 = 3
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_fnmsub
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .h_not
            end
        .b2_go:
            a0 = mem64[o0 + a64_enc.AO_A]
            invoke fp_ftype
            a0 := r0
            mem64[stack + frame.r6] = a0
            t0 = mem64[stack + frame.r26]
            t0 >>= 1
            mem64[stack + frame.r7] = t0
            t0 = mem64[stack + frame.r26]
            t0 &= 1
            mem64[stack + frame.r8] = t0
            movi @a2, 0x1f000000
            t1 = mem64[stack + frame.r6]
            t1 <<= 22
            a2 |= t1
            t1 = mem64[stack + frame.r7]
            t1 <<= 21
            a2 |= t1
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r9]
            t1 <<= 16
            a2 |= t1
            t1 = mem64[stack + frame.r8]
            t1 <<= 15
            a2 |= t1
            t0 = mem64[stack + frame.r25]
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r9]
            t1 <<= 10
            a2 |= t1
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r9]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r9]
            a2 |= t1
            goto .h_ok
            // ==== B6. fcsel s/d, s/d, s/d, cond ====
        .chk_b6:
            if a4 ~= a64_enc.AOP_COND then
                goto .h_not
            end
            a0 = mnem
            addr.near @a1, m_fcsel
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .h_not
            end
            a5 = mem64[o0 + a64_enc.AO_A]
            a0 = a5
            invoke fp_ftype
            a0 := r0
            if a0 <s 0 then
                goto .h_not
            end
            mem64[stack + frame.r6] = a0
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r7] = t0
            t1 = mem64[stack + frame.r7]
            if a5 ~= t1 then
                goto .h_not
            end
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r7] = t0
            t1 = mem64[stack + frame.r7]
            if a5 ~= t1 then
                goto .h_not
            end
            movi @a2, 0x1e200c00
            t1 = mem64[stack + frame.r6]
            t1 <<= 22
            a2 |= t1
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r7] = t0
            t1 = mem64[stack + frame.r7]
            t1 <<= 16
            a2 |= t1
            t0 = mem64[stack + frame.r25]
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r7] = t0
            t1 = mem64[stack + frame.r7]
            t1 <<= 12
            a2 |= t1
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r7] = t0
            t1 = mem64[stack + frame.r7]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r7] = t0
            t1 = mem64[stack + frame.r7]
            a2 |= t1
            goto .h_ok
            // ==== B6b. fccmp / fccmpe h/s/d, h/s/d, #nzcv, cond ====
        .chk_b6_ccmp:
            t0 = mem64[stack + frame.r25]
            t0 = mem64[t0 + a64_enc.AO_KIND]
            a4 = t0
            if a4 ~= a64_enc.AOP_COND then
                goto .h_not
            end
            t0 = 0
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_fccmp
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .b6c_go
            end
            t0 = 1
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_fccmpe
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .h_not
            end
        .b6c_go:
            a5 = mem64[o0 + a64_enc.AO_A]
            a0 = a5
            invoke fp_ftype
            a0 := r0
            if a0 <s 0 then
                goto .h_unsup
            end
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_E]
            a0 = t0
            invoke expr.eval
            a0 := r0
            if a3 == 0 then
                goto .h_fail
            end
            if a1 ~= 0 then
                goto .h_unsup
            end
            if a0 >u 15 then
                goto .h_unsup
            end
            mem64[stack + frame.sp0] = a0
            a0 = mem64[o0 + a64_enc.AO_A]
            invoke fp_ftype
            a0 := r0
            mem64[stack + frame.r6] = a0
            t0 = mem64[stack + frame.sp0]
            a0 = t0
            movi @a2, 0x1e200400
            t1 = mem64[stack + frame.r6]
            t1 <<= 22
            a2 |= t1
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r7] = t0
            t1 = mem64[stack + frame.r7]
            t1 <<= 16
            a2 |= t1
            t0 = mem64[stack + frame.r25]
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r7] = t0
            t1 = mem64[stack + frame.r7]
            t1 <<= 12
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r7] = t0
            t1 = mem64[stack + frame.r7]
            t1 <<= 5
            a2 |= t1
            t1 = mem64[stack + frame.r26]
            t1 <<= 4
            a2 |= t1
            a2 |= a0
            goto .h_ok
        .h_not:
            r0 = 0
            r1 = 0
            goto .h_ret
        .h_ok:
            r1 := a2
            r0 = 1
            goto .h_ret
        .h_unsup:
            r0 = 2
            r1 = 0
            goto .h_ret
        .h_fail:
            r0 = 3
            r1 = 0
        .h_ret:
        end
        ret
    end

enc_scalar_fp2:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let insn @ abi.s0, mnem @ abi.s1, nops @ abi.s2, o0 @ abi.s3, o1 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(r6: u64, r7: u64, r8: u64, r9: u64, r26: u64, r27: u64, sp0: u64, sp1: u64, sp2: u64, sp3: u64, sp4: u64, sp5: u64, sp6: u64), align 16
            insn = a0
            mnem = mem64[insn + a64_enc.AI_MNEM]
            nops = mem64[insn + a64_enc.AI_NOPS]
            o0 = insn
            o0 += a64_enc.AI_OPS
            o1 = o0
            o1 += a64_enc.AO_SIZE
            // ==== B3 / B4 / B5 / B7 / B8 (2-operand scalar FP) ====
        .chk_b3:
            if nops ~= 2 then
                goto .h_not
            end
            a4 = mem64[o0 + a64_enc.AO_KIND]
            if a4 ~= a64_enc.AOP_REG then
                goto .h_not
            end
            a5 = mem64[o0 + a64_enc.AO_A]
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_KIND]
            mem64[stack + frame.r6] = t0
            // B3: 1-src scalar FP (same S/D class)
            t0 = mem64[stack + frame.r6]
            if t0 ~= a64_enc.AOP_REG then
                goto .chk_b5_imm
            end
            // Check fcvt / bfcvt / sha1h first
            a0 = mnem
            addr.near @a1, m_fcvt
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .chk_b4
            end
            a0 = mnem
            addr.near @a1, m_bfcvt
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .b3_chk_sha1h
            end
            a5 = mem64[o0 + a64_enc.AO_A]
            if a5 ~= a64_enc.RCLS_H then
                goto .h_unsup
            end
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r7] = t0
            if t0 ~= a64_enc.RCLS_S then
                goto .h_unsup
            end
            movi @a2, 0x1e634000
            a4 = mem64[o1 + a64_enc.AO_B]
            t1 = a4
            t1 <<= 5
            a2 |= t1
            a4 = mem64[o0 + a64_enc.AO_B]
            a2 |= a4
            goto .h_ok
        .b3_chk_sha1h:
            a0 = mnem
            addr.near @a1, m_sha1h
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .b3_not_sha1h
            end
            a5 = mem64[o0 + a64_enc.AO_A]
            if a5 ~= a64_enc.RCLS_S then
                goto .h_unsup
            end
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r7] = t0
            if t0 ~= a64_enc.RCLS_S then
                goto .h_unsup
            end
            movi @a2, 0x5e280800
            a4 = mem64[o1 + a64_enc.AO_B]
            t1 = a4
            t1 <<= 5
            a2 |= t1
            a4 = mem64[o0 + a64_enc.AO_B]
            a2 |= a4
            goto .h_ok
        .b3_not_sha1h:
            // Check scalar 2-reg misc for B/H/S/D (same-size sqabs/sqneg/suqadd/usqadd + narrowing sqxtn/uqxtn/sqxtun/fcvtxn)
            a5 = mem64[o0 + a64_enc.AO_A]
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r7] = t0
            if a5 <s a64_enc.RCLS_B then
                goto .chk_b7_gp
            end
            if a5 >s a64_enc.RCLS_D then
                goto .chk_b7_gp
            end
            t0 = mem64[stack + frame.r7]
            if t0 <s a64_enc.RCLS_B then
                goto .chk_b7_gp
            end
            t0 = mem64[stack + frame.r7]
            if t0 >s a64_enc.RCLS_D then
                goto .chk_b7_gp
            end
            t1 = mem64[stack + frame.r7]
            if a5 ~= t1 then
                goto .chk_b3_snar
            end
            // Same-size B/H/S/D: check sqabs/sqneg/suqadd/usqadd
            a4 = (0<<8)|0x07
            a0 = mnem
            addr.near @a1, m_sqabs
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .b3_s2i_go
            end
            a4 = (1<<8)|0x07
            a0 = mnem
            addr.near @a1, m_sqneg
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .b3_s2i_go
            end
            a4 = (0<<8)|0x03
            a0 = mnem
            addr.near @a1, m_suqadd
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .b3_s2i_go
            end
            a4 = (1<<8)|0x03
            a0 = mnem
            addr.near @a1, m_usqadd
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .b3_s2i_go
            end
            a5 = mem64[o0 + a64_enc.AO_A]
            a0 = a5
            invoke fp_ftype
            a0 := r0
            if a0 <s 0 then
                goto .chk_b7_gp
            end
            goto .b3_sd_same
        .b3_s2i_go:
            a5 = mem64[o0 + a64_enc.AO_A]
            t0 = a5
            t0 -= a64_enc.RCLS_B
            mem64[stack + frame.r27] = t0
            t0 = a4
            t0 >>= 8
            t0 &= 0x1
            mem64[stack + frame.r6] = t0
            t0 = a4
            t0 &= 0x1f
            mem64[stack + frame.r7] = t0
            movi @a2, 0x5e200800
            t1 = mem64[stack + frame.r6]
            t1 <<= 29
            a2 |= t1
            t1 = mem64[stack + frame.r27]
            t1 <<= 22
            a2 |= t1
            t1 = mem64[stack + frame.r7]
            t1 <<= 12
            a2 |= t1
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r9]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r9]
            a2 |= t1
            goto .h_ok
        .chk_b3_snar:
            // Narrowing scalar: dst = src - 1 (b<-h, h<-s, s<-d)
            a4 = a5
            a4 += 1
            t0 = mem64[stack + frame.r7]
            if t0 ~= a4 then
                goto .chk_b7_gp
            end
            t0 = a5
            t0 -= a64_enc.RCLS_B
            mem64[stack + frame.r27] = t0
            a4 = (1<<8)|0x12
            a0 = mnem
            addr.near @a1, m_sqxtun
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .b3_snar_emit
            end
            a4 = (0<<8)|0x14
            a0 = mnem
            addr.near @a1, m_sqxtn
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .b3_snar_emit
            end
            a4 = (1<<8)|0x14
            a0 = mnem
            addr.near @a1, m_uqxtn
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .b3_snar_emit
            end
            t0 = mem64[stack + frame.r27]
            if t0 ~= 2 then
                goto .chk_b7_gp
            end
            a0 = mnem
            addr.near @a1, m_fcvtxn
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .chk_b7_gp
            end
            t0 = 1
            mem64[stack + frame.r27] = t0
            a4 = (1<<8)|0x16
        .b3_snar_emit:
            t0 = a4
            t0 >>= 8
            t0 &= 0x1
            mem64[stack + frame.r6] = t0
            t0 = a4
            t0 &= 0x1f
            mem64[stack + frame.r7] = t0
            movi @a2, 0x5e200800
            t1 = mem64[stack + frame.r6]
            t1 <<= 29
            a2 |= t1
            t1 = mem64[stack + frame.r27]
            t1 <<= 22
            a2 |= t1
            t1 = mem64[stack + frame.r7]
            t1 <<= 12
            a2 |= t1
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r9]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r9]
            a2 |= t1
            goto .h_ok
        .b3_sd_same:
            a0 = mnem
            addr.near @a1, t_sf1
            invoke lookup_tbl
            a0 := r0
            a1 := r1
            if a0 == 0 then
                goto .chk_b5_reg
            end
            a0 = mem64[o0 + a64_enc.AO_A]
            invoke fp_ftype
            a0 := r0
            mem64[stack + frame.r8] = a0
            // frint32*/frint64* (opc >= 16) are S/D only, not H
            if a1 <s 16 then
                goto .b3_sf1_ok
            end
            t0 = mem64[stack + frame.r8]
            if t0 == 3 then
                goto .h_unsup
            end
        .b3_sf1_ok:
            movi @a2, 0x1e204000
            t1 = mem64[stack + frame.r8]
            t1 <<= 22
            a2 |= t1
            t1 = a1
            t1 <<= 15
            a2 |= t1
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r9]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r9]
            a2 |= t1
            goto .h_ok
        .chk_b5_reg:
            // fcmp / fcmpe h/s/d, h/s/d
            t0 = 0
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_fcmp
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .b5_reg_go
            end
            t0 = 0x10
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_fcmpe
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .b5_reg_go
            end
            // Scalar SIMD-register FP 2-reg misc: t_scvt (h/s/d)
            a0 = mnem
            addr.near @a1, t_scvt
            invoke lookup_tbl
            a0 := r0
            a1 := r1
            if a0 ~= 0 then
                goto .b5_scvt_go
            end
            // Scalar AdvSIMD abs/neg d, d
            a5 = mem64[o0 + a64_enc.AO_A]
            if a5 ~= a64_enc.RCLS_D then
                goto .h_not
            end
            a4 = 0
            a0 = mnem
            addr.near @a1, m_abs
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .b5_san_go
            end
            a4 = 1
            a0 = mnem
            addr.near @a1, m_neg
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .h_not
            end
        .b5_san_go:
            movi @a2, 0x5ee0b800
            t1 = a4
            t1 <<= 29
            a2 |= t1
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r9]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r9]
            a2 |= t1
            goto .h_ok
        .b5_scvt_go:
            a5 = mem64[o0 + a64_enc.AO_A]
            a4 = a1
            a4 >>= 16
            a4 &= 0x1
            t0 = a1
            t0 >>= 8
            t0 &= 0x1
            mem64[stack + frame.r6] = t0
            t0 = a1
            t0 &= 0x1f
            mem64[stack + frame.r8] = t0
            if a5 == a64_enc.RCLS_H then
                goto .b5_scvt_h
            end
            if a5 == a64_enc.RCLS_D then
                t0 = 1
                mem64[stack + frame.r7] = t0
            else
                t0 = 0
                mem64[stack + frame.r7] = t0
            end
            t0 = mem64[stack + frame.r7]
            t1 = mem64[stack + frame.r6]
            t1 <<= 1
            t0 |= t1
            a5 = t0
            movi @a2, 0x5e200800
            t1 = a4
            t1 <<= 29
            a2 |= t1
            t1 = a5
            t1 <<= 22
            a2 |= t1
            t1 = mem64[stack + frame.r8]
            t1 <<= 12
            a2 |= t1
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r9]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r9]
            a2 |= t1
            goto .h_ok
        .b5_scvt_h:
            // Scalar FP16 2-reg misc: 0x5e780800 | (u<<29) | (sz_hi<<23) | (op5<<12)
            movi @a2, 0x5e780800
            t1 = a4
            t1 <<= 29
            a2 |= t1
            t1 = mem64[stack + frame.r6]
            t1 <<= 23
            a2 |= t1
            t1 = mem64[stack + frame.r8]
            t1 <<= 12
            a2 |= t1
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r9]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r9]
            a2 |= t1
            goto .h_ok
        .b5_reg_go:
            a0 = mem64[o0 + a64_enc.AO_A]
            invoke fp_ftype
            a0 := r0
            mem64[stack + frame.r8] = a0
            movi @a2, 0x1e202000
            t1 = mem64[stack + frame.r8]
            t1 <<= 22
            a2 |= t1
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r9]
            t1 <<= 16
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r9]
            t1 <<= 5
            a2 |= t1
            t1 = mem64[stack + frame.r26]
            a2 |= t1
            goto .h_ok
        .chk_b4:
            // fcvt h/s/d, h/s/d (all 6 distinct pairs: S=0, D=1, H=3)
            a5 = mem64[o0 + a64_enc.AO_A]
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r7] = t0
            t1 = mem64[stack + frame.r7]
            if a5 == t1 then
                goto .h_unsup
            end
            // Map RCLS_H->3, RCLS_S->0, RCLS_D->1
            t0 = 3
            mem64[stack + frame.r8] = t0
            if a5 == a64_enc.RCLS_H then
                goto .b4_dst_ok
            end
            t0 = 0
            mem64[stack + frame.r8] = t0
            if a5 == a64_enc.RCLS_S then
                goto .b4_dst_ok
            end
            t0 = 1
            mem64[stack + frame.r8] = t0
            if a5 ~= a64_enc.RCLS_D then
                goto .h_unsup
            end
        .b4_dst_ok:
            t0 = 3
            mem64[stack + frame.r9] = t0
            t0 = mem64[stack + frame.r7]
            if t0 == a64_enc.RCLS_H then
                goto .b4_src_ok
            end
            t0 = 0
            mem64[stack + frame.r9] = t0
            t0 = mem64[stack + frame.r7]
            if t0 == a64_enc.RCLS_S then
                goto .b4_src_ok
            end
            t0 = 1
            mem64[stack + frame.r9] = t0
            t0 = mem64[stack + frame.r7]
            if t0 ~= a64_enc.RCLS_D then
                goto .h_unsup
            end
        .b4_src_ok:
            // opc = 4 | dst_type
            t0 = mem64[stack + frame.r8]
            t0 |= 4
            mem64[stack + frame.r8] = t0
            movi @a2, 0x1e204000
            t1 = mem64[stack + frame.r9]
            t1 <<= 22
            a2 |= t1
            t1 = mem64[stack + frame.r8]
            t1 <<= 15
            a2 |= t1
            a4 = mem64[o1 + a64_enc.AO_B]
            t1 = a4
            t1 <<= 5
            a2 |= t1
            a4 = mem64[o0 + a64_enc.AO_B]
            a2 |= a4
            goto .h_ok
        .chk_b7_gp:
            // B7: fmov GP<->FP (incl. top-half v.d[1]), B8: scvtf/ucvtf/fcvt*
            a5 = mem64[o0 + a64_enc.AO_A]
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r7] = t0
            a0 = mnem
            addr.near @a1, m_fmov
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .chk_b8
            end
            if a5 ~= a64_enc.RCLS_S then
                goto .b7_ws
            end
            t0 = mem64[stack + frame.r7]
            if t0 ~= a64_enc.RCLS_W then
                goto .h_not
            end
            movi @a2, 0x1e270000
            goto .b7_pack
        .b7_ws:
            if a5 ~= a64_enc.RCLS_W then
                goto .b7_dx
            end
            t0 = mem64[stack + frame.r7]
            if t0 == a64_enc.RCLS_S then
                goto .b7_ws_go
            end
            t0 = mem64[stack + frame.r7]
            if t0 ~= a64_enc.RCLS_H then
                goto .h_not
            end
            movi @a2, 0x1ee60000
            goto .b7_pack
        .b7_ws_go:
            movi @a2, 0x1e260000
            goto .b7_pack
        .b7_dx:
            if a5 ~= a64_enc.RCLS_D then
                goto .b7_hgp
            end
            t0 = mem64[stack + frame.r7]
            if t0 ~= a64_enc.RCLS_X then
                goto .h_not
            end
            movi @a2, 0x9e670000
            goto .b7_pack
        .b7_hgp:
            if a5 ~= a64_enc.RCLS_H then
                goto .b7_xd
            end
            t0 = mem64[stack + frame.r7]
            if t0 == a64_enc.RCLS_W then
                goto .b7_hw
            end
            t0 = mem64[stack + frame.r7]
            if t0 ~= a64_enc.RCLS_X then
                goto .h_not
            end
            movi @a2, 0x9ee70000
            goto .b7_pack
        .b7_hw:
            movi @a2, 0x1ee70000
            goto .b7_pack
        .b7_xd:
            if a5 ~= a64_enc.RCLS_X then
                goto .b7_vd1x
            end
            t0 = mem64[stack + frame.r7]
            if t0 == a64_enc.RCLS_D then
                goto .b7_xd_go
            end
            t0 = mem64[stack + frame.r7]
            if t0 == a64_enc.RCLS_H then
                goto .b7_xh_go
            end
            // fmov xD, vN.d[1]
            t0 = mem64[stack + frame.r7]
            if t0 ~= a64_enc.RCLS_V then
                goto .h_not
            end
            a4 = mem64[o1 + a64_enc.AO_D]
            if a4 == 0 then
                goto .h_unsup
            end
            a4 = mem64[o1 + a64_enc.AO_E]
            if a4 ~= 3 then
                goto .h_unsup
            end
            a4 = mem64[o1 + a64_enc.AO_F]
            if a4 ~= 1 then
                goto .h_unsup
            end
            movi @a2, 0x9eae0000
            goto .b7_pack
        .b7_xh_go:
            movi @a2, 0x9ee60000
            goto .b7_pack
        .b7_xd_go:
            movi @a2, 0x9e660000
            goto .b7_pack
        .b7_vd1x:
            // fmov vD.d[1], xN
            if a5 ~= a64_enc.RCLS_V then
                goto .h_not
            end
            t0 = mem64[stack + frame.r7]
            if t0 ~= a64_enc.RCLS_X then
                goto .h_not
            end
            a4 = mem64[o0 + a64_enc.AO_D]
            if a4 == 0 then
                goto .h_unsup
            end
            a4 = mem64[o0 + a64_enc.AO_E]
            if a4 ~= 3 then
                goto .h_unsup
            end
            a4 = mem64[o0 + a64_enc.AO_F]
            if a4 ~= 1 then
                goto .h_unsup
            end
            movi @a2, 0x9eaf0000
        .b7_pack:
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r9]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r9]
            a2 |= t1
            goto .h_ok
        .chk_b8:
            // fjcvtzs wD, dN
            a0 = mnem
            addr.near @a1, m_fjcvtzs
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .b8_not_js
            end
            a5 = mem64[o0 + a64_enc.AO_A]
            if a5 ~= a64_enc.RCLS_W then
                goto .h_unsup
            end
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r7] = t0
            if t0 ~= a64_enc.RCLS_D then
                goto .h_unsup
            end
            movi @a2, 0x1e7e0000
            a4 = mem64[o1 + a64_enc.AO_B]
            t1 = a4
            t1 <<= 5
            a2 |= t1
            a4 = mem64[o0 + a64_enc.AO_B]
            a2 |= a4
            goto .h_ok
        .b8_not_js:
            // scvtf / ucvtf h/s/d, w/x
            t0 = 2
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_scvtf
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .b8_i2f
            end
            t0 = 3
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_ucvtf
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .b8_i2f
            end
            // fcvt{n,p,m,z,a}{s,u} w/x, h/s/d
            a0 = mnem
            addr.near @a1, t_f2i
            invoke lookup_tbl
            a0 := r0
            a1 := r1
            if a0 == 0 then
                goto .h_not
            end
            mem64[stack + frame.r26] = a1
        .b8_f2i:
            a0 = mem64[o0 + a64_enc.AO_A]
            invoke a64_enc.is_zr_gp
            a0 := r0
            if a0 == 0 then
                goto .h_not
            end
            a0 = mem64[o1 + a64_enc.AO_A]
            invoke fp_ftype
            a0 := r0
            if a0 <s 0 then
                goto .h_not
            end
            mem64[stack + frame.r9] = a0
            a5 = mem64[o0 + a64_enc.AO_A]
            if a5 == a64_enc.RCLS_X then
                t0 = 1
                mem64[stack + frame.r8] = t0
            else
                t0 = 0
                mem64[stack + frame.r8] = t0
            end
            movi @a2, 0x1e200000
            t1 = mem64[stack + frame.r8]
            t1 <<= 31
            a2 |= t1
            t1 = mem64[stack + frame.r9]
            t1 <<= 22
            a2 |= t1
            t1 = mem64[stack + frame.r26]
            t1 <<= 16
            a2 |= t1
            a4 = mem64[o1 + a64_enc.AO_B]
            t1 = a4
            t1 <<= 5
            a2 |= t1
            a4 = mem64[o0 + a64_enc.AO_B]
            a2 |= a4
            goto .h_ok
        .b8_i2f:
            a0 = mem64[o0 + a64_enc.AO_A]
            invoke fp_ftype
            a0 := r0
            if a0 <s 0 then
                goto .h_not
            end
            mem64[stack + frame.r9] = a0
            a0 = mem64[o1 + a64_enc.AO_A]
            invoke a64_enc.is_zr_gp
            a0 := r0
            if a0 == 0 then
                goto .h_not
            end
            a5 = mem64[o1 + a64_enc.AO_A]
            if a5 == a64_enc.RCLS_X then
                t0 = 1
                mem64[stack + frame.r8] = t0
            else
                t0 = 0
                mem64[stack + frame.r8] = t0
            end
            movi @a2, 0x1e200000
            t1 = mem64[stack + frame.r8]
            t1 <<= 31
            a2 |= t1
            t1 = mem64[stack + frame.r9]
            t1 <<= 22
            a2 |= t1
            t1 = mem64[stack + frame.r26]
            t1 <<= 16
            a2 |= t1
            a4 = mem64[o1 + a64_enc.AO_B]
            t1 = a4
            t1 <<= 5
            a2 |= t1
            a4 = mem64[o0 + a64_enc.AO_B]
            a2 |= a4
            goto .h_ok
        .chk_b5_imm:
            // fcmp/fcmpe h/s/d, #0.0/#0  OR  fmov h/s/d, #fimm8
            a0 = a5
            invoke fp_ftype
            a0 := r0
            if a0 <s 0 then
                goto .h_not
            end
            t0 = 0
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_fcmp
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .b5_z
            end
            t0 = 0x10
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_fcmpe
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .b5_z
            end
            a0 = mnem
            addr.near @a1, m_fmov
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .h_not
            end
            // B7b: fmov h/s/d, #imm8
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_KIND]
            mem64[stack + frame.r6] = t0
            if t0 == a64_enc.AOP_FIMM then
                goto .b7_fimm
            end
            t0 = mem64[stack + frame.r6]
            if t0 ~= a64_enc.AOP_IMM then
                goto .h_unsup
            end
            a0 = mem64[o1 + a64_enc.AO_E]
            invoke expr.eval
            a0 := r0
            if a3 == 0 then
                goto .h_fail
            end
            // Convert signed i64 in x0 to f64 bits
            a2 = 0
            if a0 >=s 0 then
                goto .b7_ip
            end
            t0 = a0
            t0 = -t0
            a0 = t0
            a2 = 1
        .b7_ip:
            a1 = 0
            invoke ieee.u64_to_fp_bits
            a0 := r0
            goto .b7_enc8
        .b7_fimm:
            a0 = mem64[o1 + a64_enc.AO_A]
        .b7_enc8:
            invoke ieee.encode_fp_imm8
            a0 := r0
            a1 := r1
            if a0 == 0 then
                goto .h_unsup
            end
            mem64[stack + frame.sp0] = a1
            a0 = mem64[o0 + a64_enc.AO_A]
            invoke fp_ftype
            a0 := r0
            mem64[stack + frame.r8] = a0
            t0 = mem64[stack + frame.sp0]
            a1 = t0
            movi @a2, 0x1e201000
            t1 = mem64[stack + frame.r8]
            t1 <<= 22
            a2 |= t1
            t1 = a1
            t1 <<= 13
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r9]
            a2 |= t1
            goto .h_ok
        .b5_z:
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_KIND]
            mem64[stack + frame.r6] = t0
            if t0 ~= a64_enc.AOP_FIMM then
                goto .b5_z_int
            end
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r7] = t0
            if t0 ~= 0 then
                goto .h_unsup
            end
            goto .b5_z_emit
        .b5_z_int:
            t0 = mem64[stack + frame.r6]
            if t0 ~= a64_enc.AOP_IMM then
                goto .h_unsup
            end
            a0 = mem64[o1 + a64_enc.AO_E]
            invoke expr.eval
            a0 := r0
            if a3 == 0 then
                goto .h_fail
            end
            a0 |= a1
            if a0 ~= 0 then
                goto .h_unsup
            end
        .b5_z_emit:
            a0 = mem64[o0 + a64_enc.AO_A]
            invoke fp_ftype
            a0 := r0
            mem64[stack + frame.r8] = a0
            movi @a2, 0x1e202008
            t1 = mem64[stack + frame.r8]
            t1 <<= 22
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r9]
            t1 <<= 5
            a2 |= t1
            t1 = mem64[stack + frame.r26]
            a2 |= t1
            goto .h_ok
        .h_not:
            r0 = 0
            r1 = 0
            goto .h_ret
        .h_ok:
            r1 := a2
            r0 = 1
            goto .h_ret
        .h_unsup:
            r0 = 2
            r1 = 0
            goto .h_ret
        .h_fail:
            r0 = 3
            r1 = 0
        .h_ret:
        end
        ret
    end

enc_vec_3same:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let insn @ abi.s0, mnem @ abi.s1, nops @ abi.s2, o0 @ abi.s3, o1 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(r6: u64, r7: u64, r8: u64, r9: u64, r10: u64, r11: u64, r12: u64, r13: u64, r14: u64, r15: u64, r24: u64, r26: u64, r27: u64, sp0: u64, sp1: u64, sp2: u64, sp3: u64, sp4: u64, sp5: u64, sp6: u64), align 16
            insn = a0
            mnem = mem64[insn + a64_enc.AI_MNEM]
            nops = mem64[insn + a64_enc.AI_NOPS]
            o0 = insn
            o0 += a64_enc.AI_OPS
            o1 = o0
            o1 += a64_enc.AO_SIZE
            t0 = o1
            t0 += a64_enc.AO_SIZE
            mem64[stack + frame.r24] = t0
            a5 = mem64[o0 + a64_enc.AO_A]
            if a5 ~= a64_enc.RCLS_V then
                goto .chk_c3_sc
            end
            a5 = mem64[o1 + a64_enc.AO_A]
            if a5 ~= a64_enc.RCLS_V then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_A]
            a5 = t0
            if a5 ~= a64_enc.RCLS_V then
                goto .h_unsup
            end
            // Check C3: o2 has lane (indexed FP & Int)
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_D]
            mem64[stack + frame.r6] = t0
            if t0 ~= 0 then
                goto .h_not
            end
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r6] = t0
            if t0 == 0 then
                goto .h_unsup
            end
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r7] = t0
            t0 = mem64[stack + frame.r6]
            t1 = mem64[stack + frame.r7]
            if t0 ~= t1 then
                goto .chk_c2_diff
            end
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r7] = t0
            t0 = mem64[stack + frame.r6]
            t1 = mem64[stack + frame.r7]
            if t0 ~= t1 then
                goto .chk_c2_diff
            end
            a0 = mem64[stack + frame.r6]
            invoke vec_arr_info
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
            mem64[stack + frame.r26] = a1
            mem64[stack + frame.r27] = a2
            // Bitwise 3-same (sz == 0)
            t0 = mem64[stack + frame.r27]
            if t0 ~= 0 then
                goto .c2_int
            end
            a0 = mnem
            addr.near @a1, t_bw3
            invoke lookup_tbl
            a0 := r0
            a1 := r1
            if a0 == 0 then
                goto .c2_int
            end
            a4 = a1
            a4 >>= 2
            a5 = a1
            a5 &= 3
            a2 = mem64[stack + frame.r26]
            a2 <<= 30
            t1 = a4
            t1 <<= 29
            a2 |= t1
            a2 |= 0x0e << 24
            t1 = a5
            t1 <<= 22
            a2 |= t1
            a2 |= 1 << 21
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            t1 <<= 16
            a2 |= t1
            a2 |= 0x03 << 11
            a2 |= 1 << 10
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            a2 |= t1
            goto .h_ok
        .c2_int:
            a0 = mnem
            addr.near @a1, t_i3
            invoke lookup_tbl
            a0 := r0
            a1 := r1
            if a0 == 0 then
                goto .c2_fp
            end
            t0 = mem64[stack + frame.r27]
            if t0 ~= 3 then
                goto .c2_i_msk
            end
            t0 = mem64[stack + frame.r26]
            if t0 == 0 then
                goto .h_unsup
            end
        .c2_i_msk:
            a4 = a1
            a4 >>= 16
            a4 &= 0xf
            t0 = a4
            t1 = mem64[stack + frame.r27]
            if_arch aarch64
                lsr @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shr @t0, cl
                pop rcx
            end
            a4 = t0
            t0 = a4
            t0 &= 0x1
            if t0 == 0 then
                goto .h_unsup
            end
        .c2_i_ok:
            a4 = a1
            a4 >>= 8
            a4 &= 0x1
            a5 = a1
            a5 &= 0x1f
            a2 = mem64[stack + frame.r26]
            a2 <<= 30
            t1 = a4
            t1 <<= 29
            a2 |= t1
            a2 |= 0x0e << 24
            t1 = mem64[stack + frame.r27]
            t1 <<= 22
            a2 |= t1
            a2 |= 1 << 21
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            t1 <<= 16
            a2 |= t1
            t1 = a5
            t1 <<= 11
            a2 |= t1
            a2 |= 1 << 10
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            a2 |= t1
            goto .h_ok
        .c2_fp:
            // Check RDM vector sqrdmlah/sqrdmlsh (4h/8h/2s/4s -> sz in 1..2, bit 21 = 0)
            t0 = mem64[stack + frame.r27]
            if t0 <s 1 then
                goto .c2_perm
            end
            t0 = mem64[stack + frame.r27]
            if t0 >s 2 then
                goto .c2_fp_s
            end
            a4 = 0x10
            a0 = mnem
            addr.near @a1, m_sqrdmlah
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c2_rdm_emit
            end
            a4 = 0x11
            a0 = mnem
            addr.near @a1, m_sqrdmlsh
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .c2_fp_s
            end
        .c2_rdm_emit:
            movi @a2, 0x2e000400
            t1 = mem64[stack + frame.r26]
            t1 <<= 30
            a2 |= t1
            t1 = mem64[stack + frame.r27]
            t1 <<= 22
            a2 |= t1
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            t1 <<= 16
            a2 |= t1
            t1 = a4
            t1 <<= 11
            a2 |= t1
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            a2 |= t1
            goto .h_ok
        .c2_fp_s:
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r6] = t0
            if t0 == a64_enc.ARR_4H then
                goto .c2_fp_chk
            end
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_8H then
                goto .c2_fp_chk
            end
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_2S then
                goto .c2_fp_chk
            end
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_4S then
                goto .c2_fp_chk
            end
            t0 = mem64[stack + frame.r6]
            if t0 ~= a64_enc.ARR_2D then
                goto .c2_perm
            end
        .c2_fp_chk:
            a0 = mnem
            addr.near @a1, t_f3
            invoke lookup_tbl
            a0 := r0
            a1 := r1
            if a0 == 0 then
                goto .c2_perm
            end
            a4 = a1
            a4 >>= 16
            a4 &= 0x1
            a5 = a1
            a5 >>= 8
            a5 &= 0x1
            t0 = a1
            t0 &= 0x1f
            mem64[stack + frame.r8] = t0
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r6] = t0
            if t0 == a64_enc.ARR_4H then
                goto .c2_fp_h
            end
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_8H then
                goto .c2_fp_h
            end
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_2D then
                t0 = 1
                mem64[stack + frame.r7] = t0
            else
                t0 = 0
                mem64[stack + frame.r7] = t0
            end
            t0 = mem64[stack + frame.r7]
            t1 = a5
            t1 <<= 1
            t0 |= t1
            a5 = t0
            a2 = mem64[stack + frame.r26]
            a2 <<= 30
            t1 = a4
            t1 <<= 29
            a2 |= t1
            a2 |= 0x0e << 24
            t1 = a5
            t1 <<= 22
            a2 |= t1
            a2 |= 1 << 21
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            t1 <<= 16
            a2 |= t1
            t1 = mem64[stack + frame.r8]
            t1 <<= 11
            a2 |= t1
            a2 |= 1 << 10
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            a2 |= t1
            goto .h_ok
        .c2_fp_h:
            // Vector FP16 3-same: 0x0e400400 | (Q<<30) | (U<<29) | (sz_hi<<23) | (rm<<16) | ((op5&7)<<11)
            t0 = mem64[stack + frame.r8]
            t0 &= 7
            mem64[stack + frame.r8] = t0
            movi @a2, 0xe400400
            t1 = mem64[stack + frame.r26]
            t1 <<= 30
            a2 |= t1
            t1 = a4
            t1 <<= 29
            a2 |= t1
            t1 = a5
            t1 <<= 23
            a2 |= t1
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            t1 <<= 16
            a2 |= t1
            t1 = mem64[stack + frame.r8]
            t1 <<= 11
            a2 |= t1
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            a2 |= t1
            goto .h_ok
        .c2_perm:
            a0 = mnem
            addr.near @a1, t_perm
            invoke lookup_tbl
            a0 := r0
            a1 := r1
            if a0 == 0 then
                goto .c2_ext_same
            end
            t0 = mem64[stack + frame.r27]
            if t0 ~= 3 then
                goto .c2_p_ok
            end
            t0 = mem64[stack + frame.r26]
            if t0 == 0 then
                goto .h_unsup
            end
        .c2_p_ok:
            a2 = mem64[stack + frame.r26]
            a2 <<= 30
            a2 |= 0x0e << 24
            t1 = mem64[stack + frame.r27]
            t1 <<= 22
            a2 |= t1
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            t1 <<= 16
            a2 |= t1
            t1 = a1
            t1 <<= 12
            a2 |= t1
            a2 |= 2 << 10
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            a2 |= t1
            goto .h_ok
        .c2_ext_same:
            // Crypto/SHA3 same-arrangement 3-op: sha1su0(4s), sha256su1(4s), rax1(2d), sha512su1(2d)
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r6] = t0
            if t0 == a64_enc.ARR_4S then
                goto .c2_es_4s
            end
            t0 = mem64[stack + frame.r6]
            if t0 ~= a64_enc.ARR_2D then
                goto .h_unsup
            end
            a0 = mnem
            addr.near @a1, m_rax1
            invoke sys.streq
            a0 := r0
            movi @a2, 0xce608c00
            if a0 ~= 0 then
                goto .c2_es_pack
            end
            a0 = mnem
            addr.near @a1, m_sha512su1
            invoke sys.streq
            a0 := r0
            movi @a2, 0xce608800
            if a0 ~= 0 then
                goto .c2_es_pack
            end
            goto .h_unsup
        .c2_es_4s:
            a0 = mnem
            addr.near @a1, m_sha1su0
            invoke sys.streq
            a0 := r0
            movi @a2, 0x5e003000
            if a0 ~= 0 then
                goto .c2_es_pack
            end
            a0 = mnem
            addr.near @a1, m_sha256su1
            invoke sys.streq
            a0 := r0
            movi @a2, 0x5e006000
            if a0 == 0 then
                goto .h_unsup
            end
        .c2_es_pack:
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            t1 <<= 16
            a2 |= t1
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            a2 |= t1
            goto .h_ok
            // C2d. Three-different (long / wide / narrow + *2, plus pmull64/DotProd/I8MM/BF16/FHM)
        .chk_c2_diff:
            // Check special-arrangement extensions first (1q, 2h, DotProd, I8MM, BF16, FHM)
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r10] = t0
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r11] = t0
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r12] = t0
            t0 = mem64[stack + frame.r11]
            t1 = mem64[stack + frame.r12]
            if t0 ~= t1 then
                goto .c2d_std
            end
            // PMULL/PMULL2 64x64->128: v.1q, v.1d/2d, v.1d/2d
            t0 = mem64[stack + frame.r10]
            if t0 ~= a64_enc.ARR_1Q then
                goto .c2d_not_pmull64
            end
            t0 = mem64[stack + frame.r11]
            if t0 == a64_enc.ARR_1D then
                goto .c2d_pm64_1
            end
            t0 = mem64[stack + frame.r11]
            if t0 ~= a64_enc.ARR_2D then
                goto .h_unsup
            end
            a0 = mnem
            addr.near @a1, m_pmull2
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
            movi @a2, 0x4ee0e000
            goto .c2_es_pack
        .c2d_pm64_1:
            a0 = mnem
            addr.near @a1, m_pmull
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
            movi @a2, 0xee0e000
            goto .c2_es_pack
        .c2d_not_pmull64:
            // FHM: fmlal/fmlal2/fmlsl/fmlsl2 (2s,2h,2h -> Q=0; 4s,4h,4h -> Q=1)
            t0 = mem64[stack + frame.r10]
            if t0 == a64_enc.ARR_2S then
                goto .c2d_chk_2s
            end
            t0 = mem64[stack + frame.r10]
            if t0 ~= a64_enc.ARR_4S then
                goto .c2d_std
            end
            // dst == 4s
            t0 = mem64[stack + frame.r11]
            if t0 == a64_enc.ARR_4H then
                goto .c2d_fhm_q1
            end
            t0 = mem64[stack + frame.r11]
            if t0 == a64_enc.ARR_16B then
                goto .c2d_dot_q1
            end
            t0 = mem64[stack + frame.r11]
            if t0 == a64_enc.ARR_8H then
                goto .c2d_bf_q1
            end
            goto .c2d_std
        .c2d_chk_2s:
            t0 = mem64[stack + frame.r11]
            if t0 == a64_enc.ARR_2H then
                goto .c2d_fhm_q0
            end
            t0 = mem64[stack + frame.r11]
            if t0 == a64_enc.ARR_8B then
                goto .c2d_dot_q0
            end
            t0 = mem64[stack + frame.r11]
            if t0 == a64_enc.ARR_4H then
                goto .c2d_bf_q0
            end
            goto .c2d_std
        .c2d_fhm_q0:
            t0 = 0
            mem64[stack + frame.r26] = t0
            goto .c2d_fhm
        .c2d_fhm_q1:
            t0 = 1
            mem64[stack + frame.r26] = t0
        .c2d_fhm:
            a0 = mnem
            addr.near @a1, m_fmlal
            invoke sys.streq
            a0 := r0
            movi @a2, 0xe20ec00
            if a0 ~= 0 then
                goto .c2d_q_pack
            end
            a0 = mnem
            addr.near @a1, m_fmlal2
            invoke sys.streq
            a0 := r0
            movi @a2, 0x2e20cc00
            if a0 ~= 0 then
                goto .c2d_q_pack
            end
            a0 = mnem
            addr.near @a1, m_fmlsl
            invoke sys.streq
            a0 := r0
            movi @a2, 0xea0ec00
            if a0 ~= 0 then
                goto .c2d_q_pack
            end
            a0 = mnem
            addr.near @a1, m_fmlsl2
            invoke sys.streq
            a0 := r0
            movi @a2, 0x2ea0cc00
            if a0 ~= 0 then
                goto .c2d_q_pack
            end
            goto .c2d_std
        .c2d_dot_q0:
            t0 = 0
            mem64[stack + frame.r26] = t0
            goto .c2d_dot
        .c2d_dot_q1:
            t0 = 1
            mem64[stack + frame.r26] = t0
            // smmla/ummla/usmmla (4s, 16b, 16b only)
            a0 = mnem
            addr.near @a1, m_smmla
            invoke sys.streq
            a0 := r0
            movi @a2, 0x4e80a400
            if a0 ~= 0 then
                goto .c2_es_pack
            end
            a0 = mnem
            addr.near @a1, m_ummla
            invoke sys.streq
            a0 := r0
            movi @a2, 0x6e80a400
            if a0 ~= 0 then
                goto .c2_es_pack
            end
            a0 = mnem
            addr.near @a1, m_usmmla
            invoke sys.streq
            a0 := r0
            movi @a2, 0x4e80ac00
            if a0 ~= 0 then
                goto .c2_es_pack
            end
        .c2d_dot:
            a0 = mnem
            addr.near @a1, m_sdot
            invoke sys.streq
            a0 := r0
            movi @a2, 0xe809400
            if a0 ~= 0 then
                goto .c2d_q_pack
            end
            a0 = mnem
            addr.near @a1, m_udot
            invoke sys.streq
            a0 := r0
            movi @a2, 0x2e809400
            if a0 ~= 0 then
                goto .c2d_q_pack
            end
            a0 = mnem
            addr.near @a1, m_usdot
            invoke sys.streq
            a0 := r0
            movi @a2, 0xe809c00
            if a0 ~= 0 then
                goto .c2d_q_pack
            end
            goto .c2d_std
        .c2d_bf_q0:
            t0 = 0
            mem64[stack + frame.r26] = t0
            goto .c2d_bfdot
        .c2d_bf_q1:
            t0 = 1
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_bfmmla
            invoke sys.streq
            a0 := r0
            movi @a2, 0x6e40ec00
            if a0 ~= 0 then
                goto .c2_es_pack
            end
            a0 = mnem
            addr.near @a1, m_bfmlalb
            invoke sys.streq
            a0 := r0
            movi @a2, 0x2ec0fc00
            if a0 ~= 0 then
                goto .c2_es_pack
            end
            a0 = mnem
            addr.near @a1, m_bfmlalt
            invoke sys.streq
            a0 := r0
            movi @a2, 0x6ec0fc00
            if a0 ~= 0 then
                goto .c2_es_pack
            end
        .c2d_bfdot:
            a0 = mnem
            addr.near @a1, m_bfdot
            invoke sys.streq
            a0 := r0
            movi @a2, 0x2e40fc00
            if a0 ~= 0 then
                goto .c2d_q_pack
            end
            goto .c2d_std
        .c2d_q_pack:
            t1 = mem64[stack + frame.r26]
            t1 <<= 30
            a2 |= t1
            goto .c2_es_pack
        .c2d_std:
            a0 = mem64[o0 + a64_enc.AO_C]
            invoke vec_arr_info
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
            mem64[stack + frame.r10] = a1
            mem64[stack + frame.r11] = a2
            a0 = mem64[o1 + a64_enc.AO_C]
            invoke vec_arr_info
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
            mem64[stack + frame.r12] = a1
            mem64[stack + frame.r13] = a2
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_C]
            a0 = t0
            invoke vec_arr_info
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
            mem64[stack + frame.r14] = a1
            mem64[stack + frame.r15] = a2
            t0 = mem64[stack + frame.r10]
            mem64[stack + frame.sp0] = t0
            t0 = mem64[stack + frame.r11]
            mem64[stack + frame.sp1] = t0
            t0 = mem64[stack + frame.r12]
            mem64[stack + frame.sp2] = t0
            t0 = mem64[stack + frame.r13]
            mem64[stack + frame.sp3] = t0
            t0 = mem64[stack + frame.r14]
            mem64[stack + frame.sp4] = t0
            t0 = mem64[stack + frame.r15]
            mem64[stack + frame.sp5] = t0
            addr.near @t0, t_3diff
            mem64[stack + frame.r26] = t0
        .c2d_lp:
            t0 = mem64[stack + frame.r26]
            t0 = mem64[t0]
            a1 = t0
            if a1 == 0 then
                goto .c2d_fail
            end
            a0 = mnem
            invoke sys.streq
            a0 := r0
            t0 = 0
            mem64[stack + frame.r27] = t0
            if a0 ~= 0 then
                goto .c2d_hit
            end
            t0 = mem64[stack + frame.r26]
            t0 = mem64[t0 + 8]
            a1 = t0
            a0 = mnem
            invoke sys.streq
            a0 := r0
            t0 = 1
            mem64[stack + frame.r27] = t0
            if a0 ~= 0 then
                goto .c2d_hit
            end
            t0 = mem64[stack + frame.r26]
            t0 += 24
            mem64[stack + frame.r26] = t0
            goto .c2d_lp
        .c2d_fail:
            goto .h_unsup
        .c2d_hit:
            t0 = mem64[stack + frame.r26]
            t0 = mem64[t0 + 16]
            mem64[stack + frame.r8] = t0
            t0 = mem64[stack + frame.sp4]
            mem64[stack + frame.r14] = t0
            t0 = mem64[stack + frame.sp5]
            mem64[stack + frame.r15] = t0
            t0 = mem64[stack + frame.sp2]
            mem64[stack + frame.r12] = t0
            t0 = mem64[stack + frame.sp3]
            mem64[stack + frame.r13] = t0
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r10] = t0
            t0 = mem64[stack + frame.sp1]
            mem64[stack + frame.r11] = t0
            a4 = mem64[stack + frame.r8]
            a4 >>= 24
            a4 &= 0x3
            if a4 == 0 then
                goto .c2d_long
            end
            if a4 == 1 then
                goto .c2d_wide
            end
            // Narrow: d=(Q, sz), n=(1, sz+1), m=(1, sz+1)
            t0 = mem64[stack + frame.r10]
            t1 = mem64[stack + frame.r27]
            if t0 ~= t1 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r12]
            if t0 ~= 1 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r14]
            if t0 ~= 1 then
                goto .h_unsup
            end
            a5 = mem64[stack + frame.r11]
            a5 += 1
            t0 = mem64[stack + frame.r13]
            if t0 ~= a5 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r15]
            if t0 ~= a5 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r11]
            mem64[stack + frame.r9] = t0
            goto .c2d_chk_sz
        .c2d_long:
            // Long: d=(1, sz+1), n=(Q, sz), m=(Q, sz)
            t0 = mem64[stack + frame.r10]
            if t0 ~= 1 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r12]
            t1 = mem64[stack + frame.r27]
            if t0 ~= t1 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r14]
            t1 = mem64[stack + frame.r27]
            if t0 ~= t1 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r13]
            t1 = mem64[stack + frame.r15]
            if t0 ~= t1 then
                goto .h_unsup
            end
            a5 = mem64[stack + frame.r13]
            a5 += 1
            t0 = mem64[stack + frame.r11]
            if t0 ~= a5 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r13]
            mem64[stack + frame.r9] = t0
            goto .c2d_chk_sz
        .c2d_wide:
            // Wide: d=(1, sz+1), n=(1, sz+1), m=(Q, sz)
            t0 = mem64[stack + frame.r10]
            if t0 ~= 1 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r12]
            if t0 ~= 1 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r14]
            t1 = mem64[stack + frame.r27]
            if t0 ~= t1 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r11]
            t1 = mem64[stack + frame.r13]
            if t0 ~= t1 then
                goto .h_unsup
            end
            a5 = mem64[stack + frame.r15]
            a5 += 1
            t0 = mem64[stack + frame.r11]
            if t0 ~= a5 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r15]
            mem64[stack + frame.r9] = t0
        .c2d_chk_sz:
            a5 = mem64[stack + frame.r8]
            a5 >>= 16
            a5 &= 0xf
            t0 = a5
            t1 = mem64[stack + frame.r9]
            if_arch aarch64
                lsr @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shr @t0, cl
                pop rcx
            end
            a5 = t0
            t0 = a5
            t0 &= 0x1
            if t0 == 0 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r8]
            t0 >>= 8
            t0 &= 0x1
            mem64[stack + frame.r6] = t0
            t0 = mem64[stack + frame.r8]
            t0 &= 0xf
            mem64[stack + frame.r7] = t0
            movi @a2, 0xe200000
            t1 = mem64[stack + frame.r27]
            t1 <<= 30
            a2 |= t1
            t1 = mem64[stack + frame.r6]
            t1 <<= 29
            a2 |= t1
            t1 = mem64[stack + frame.r9]
            t1 <<= 22
            a2 |= t1
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_B]
            a4 = t0
            t1 = a4
            t1 <<= 16
            a2 |= t1
            t1 = mem64[stack + frame.r7]
            t1 <<= 12
            a2 |= t1
            a4 = mem64[o1 + a64_enc.AO_B]
            t1 = a4
            t1 <<= 5
            a2 |= t1
            a4 = mem64[o0 + a64_enc.AO_B]
            a2 |= a4
            goto .h_ok
            // C3s. Scalar by element & Crypto 3-op (sha1c/p/m, sha256h/h2, sha512h/h2)
        .chk_c3_sc:
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r6] = t0
            if t0 ~= a64_enc.RCLS_V then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_D]
            mem64[stack + frame.r6] = t0
            if t0 ~= 0 then
                goto .c3s_el_go
            end
            // Crypto 3-op: o0=Q, o1=S or Q, o2=v.4s or v.2d
            if a5 ~= a64_enc.RCLS_Q then
                goto .h_unsup
            end
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r6] = t0
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r7] = t0
            if t0 == a64_enc.ARR_4S then
                goto .c3s_sha1256
            end
            t0 = mem64[stack + frame.r7]
            if t0 ~= a64_enc.ARR_2D then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r6]
            if t0 ~= a64_enc.RCLS_Q then
                goto .h_unsup
            end
            a0 = mnem
            addr.near @a1, m_sha512h
            invoke sys.streq
            a0 := r0
            movi @a2, 0xce608000
            if a0 ~= 0 then
                goto .c2_es_pack
            end
            a0 = mnem
            addr.near @a1, m_sha512h2
            invoke sys.streq
            a0 := r0
            movi @a2, 0xce608400
            if a0 ~= 0 then
                goto .c2_es_pack
            end
            goto .h_unsup
        .c3s_sha1256:
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.RCLS_S then
                goto .c3s_sha1
            end
            t0 = mem64[stack + frame.r6]
            if t0 ~= a64_enc.RCLS_Q then
                goto .h_unsup
            end
            a0 = mnem
            addr.near @a1, m_sha256h
            invoke sys.streq
            a0 := r0
            movi @a2, 0x5e004000
            if a0 ~= 0 then
                goto .c2_es_pack
            end
            a0 = mnem
            addr.near @a1, m_sha256h2
            invoke sys.streq
            a0 := r0
            movi @a2, 0x5e005000
            if a0 ~= 0 then
                goto .c2_es_pack
            end
            goto .h_unsup
        .c3s_sha1:
            a0 = mnem
            addr.near @a1, m_sha1c
            invoke sys.streq
            a0 := r0
            movi @a2, 0x5e000000
            if a0 ~= 0 then
                goto .c2_es_pack
            end
            a0 = mnem
            addr.near @a1, m_sha1p
            invoke sys.streq
            a0 := r0
            movi @a2, 0x5e001000
            if a0 ~= 0 then
                goto .c2_es_pack
            end
            a0 = mnem
            addr.near @a1, m_sha1m
            invoke sys.streq
            a0 := r0
            movi @a2, 0x5e002000
            if a0 ~= 0 then
                goto .c2_es_pack
            end
            goto .h_unsup
        .c3s_el_go:
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .c3s_long
            end
            // Same-size scalar by element: check FP (h/s/d) then Int (h/s)
            a0 = a5
            invoke fp_ftype
            a0 := r0
            if a0 <s 0 then
                goto .c3s_int
            end
            t0 = (0<<8)|1
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_fmla
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c3s_fp_go
            end
            t0 = (0<<8)|5
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_fmls
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c3s_fp_go
            end
            t0 = (0<<8)|9
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_fmul
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c3s_fp_go
            end
            t0 = (1<<8)|9
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_fmulx
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c3s_fp_go
            end
        .c3s_int:
            a5 = mem64[o0 + a64_enc.AO_A]
            if a5 <s a64_enc.RCLS_H then
                goto .h_unsup
            end
            if a5 >s a64_enc.RCLS_S then
                goto .h_unsup
            end
            t0 = (0<<8)|0xc
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_sqdmulh
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c3s_hs_go
            end
            t0 = (0<<8)|0xd
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_sqrdmulh
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c3s_hs_go
            end
            t0 = (1<<8)|0xd
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_sqrdmlah
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c3s_hs_go
            end
            t0 = (1<<8)|0xf
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_sqrdmlsh
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
        .c3s_hs_go:
            a5 = mem64[o1 + a64_enc.AO_A]
            t0 = a5
            t0 -= a64_enc.RCLS_B
            mem64[stack + frame.r11] = t0
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_E]
            mem64[stack + frame.r7] = t0
            t1 = mem64[stack + frame.r11]
            if t0 ~= t1 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_F]
            mem64[stack + frame.r8] = t0
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t0 = mem64[stack + frame.r11]
            if t0 == 1 then
                goto .c3s_h_idx
            end
            t0 = mem64[stack + frame.r8]
            t0 &= 1
            mem64[stack + frame.r12] = t0
            t0 = mem64[stack + frame.r8]
            t0 >>= 1
            t0 &= 0x1
            mem64[stack + frame.r13] = t0
            t0 = mem64[stack + frame.r9]
            t0 >>= 4
            t0 &= 0x1
            mem64[stack + frame.r14] = t0
            t0 = mem64[stack + frame.r9]
            t0 &= 15
            mem64[stack + frame.r15] = t0
            goto .c3s_emit
        .c3s_h_idx:
            t0 = mem64[stack + frame.r9]
            if t0 >=s 16 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r8]
            t0 &= 1
            mem64[stack + frame.r14] = t0
            t0 = mem64[stack + frame.r8]
            t0 >>= 1
            t0 &= 0x1
            mem64[stack + frame.r12] = t0
            t0 = mem64[stack + frame.r8]
            t0 >>= 2
            t0 &= 0x1
            mem64[stack + frame.r13] = t0
            t0 = mem64[stack + frame.r9]
            t0 &= 15
            mem64[stack + frame.r15] = t0
            goto .c3s_emit
        .c3s_long:
            // Scalar long by element: sqdmlal/sqdmlsl/sqdmull s, h, vM.h[i] or d, s, vM.s[i]
            t0 = mem64[stack + frame.r6]
            if t0 <s a64_enc.RCLS_H then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r6]
            if t0 >s a64_enc.RCLS_S then
                goto .h_unsup
            end
            a4 = mem64[stack + frame.r6]
            a4 += 1
            if a5 ~= a4 then
                goto .h_unsup
            end
            t0 = (0<<8)|0x3
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_sqdmlal
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c3s_hs_go
            end
            t0 = (0<<8)|0x7
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_sqdmlsl
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c3s_hs_go
            end
            t0 = (0<<8)|0xb
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_sqdmull
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c3s_hs_go
            end
            goto .h_unsup
        .c3s_fp_go:
            a5 = mem64[o0 + a64_enc.AO_A]
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_E]
            mem64[stack + frame.r7] = t0
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_F]
            mem64[stack + frame.r8] = t0
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            if a5 == a64_enc.RCLS_H then
                goto .c3s_fp_h
            end
            if a5 == a64_enc.RCLS_D then
                goto .c3s_d
            end
            t0 = mem64[stack + frame.r7]
            if t0 ~= 2 then
                goto .h_unsup
            end
            t0 = 2
            mem64[stack + frame.r11] = t0
            t0 = mem64[stack + frame.r8]
            t0 &= 1
            mem64[stack + frame.r12] = t0
            t0 = mem64[stack + frame.r8]
            t0 >>= 1
            t0 &= 0x1
            mem64[stack + frame.r13] = t0
            t0 = mem64[stack + frame.r9]
            t0 >>= 4
            t0 &= 0x1
            mem64[stack + frame.r14] = t0
            t0 = mem64[stack + frame.r9]
            t0 &= 15
            mem64[stack + frame.r15] = t0
            goto .c3s_emit
        .c3s_fp_h:
            t0 = mem64[stack + frame.r7]
            if t0 ~= 1 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r9]
            if t0 >=s 16 then
                goto .h_unsup
            end
            t0 = 0
            mem64[stack + frame.r11] = t0
            t0 = mem64[stack + frame.r8]
            t0 &= 1
            mem64[stack + frame.r14] = t0
            t0 = mem64[stack + frame.r8]
            t0 >>= 1
            t0 &= 0x1
            mem64[stack + frame.r12] = t0
            t0 = mem64[stack + frame.r8]
            t0 >>= 2
            t0 &= 0x1
            mem64[stack + frame.r13] = t0
            t0 = mem64[stack + frame.r9]
            t0 &= 15
            mem64[stack + frame.r15] = t0
            goto .c3s_emit
        .c3s_d:
            t0 = mem64[stack + frame.r7]
            if t0 ~= 3 then
                goto .h_unsup
            end
            t0 = 3
            mem64[stack + frame.r11] = t0
            t0 = 0
            mem64[stack + frame.r12] = t0
            t0 = mem64[stack + frame.r8]
            t0 &= 1
            mem64[stack + frame.r13] = t0
            t0 = mem64[stack + frame.r9]
            t0 >>= 4
            t0 &= 0x1
            mem64[stack + frame.r14] = t0
            t0 = mem64[stack + frame.r9]
            t0 &= 15
            mem64[stack + frame.r15] = t0
        .c3s_emit:
            a4 = mem64[stack + frame.r26]
            a4 >>= 8
            a4 &= 0x1
            a5 = mem64[stack + frame.r26]
            a5 &= 15
            movi @a2, 0x5f000000
            t1 = a4
            t1 <<= 29
            a2 |= t1
            t1 = mem64[stack + frame.r11]
            t1 <<= 22
            a2 |= t1
            t1 = mem64[stack + frame.r12]
            t1 <<= 21
            a2 |= t1
            t1 = mem64[stack + frame.r14]
            t1 <<= 20
            a2 |= t1
            t1 = mem64[stack + frame.r15]
            t1 <<= 16
            a2 |= t1
            t1 = a5
            t1 <<= 12
            a2 |= t1
            t1 = mem64[stack + frame.r13]
            t1 <<= 11
            a2 |= t1
            a4 = mem64[o1 + a64_enc.AO_B]
            t1 = a4
            t1 <<= 5
            a2 |= t1
            a4 = mem64[o0 + a64_enc.AO_B]
            a2 |= a4
            goto .h_ok
        .h_not:
            r0 = 0
            r1 = 0
            goto .h_ret
        .h_ok:
            r1 := a2
            r0 = 1
            goto .h_ret
        .h_unsup:
            r0 = 2
            r1 = 0
            goto .h_ret
        .h_fail:
            r0 = 3
            r1 = 0
        .h_ret:
        end
        ret
    end

enc_vec_elem:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let insn @ abi.s0, mnem @ abi.s1, nops @ abi.s2, o0 @ abi.s3, o1 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(r6: u64, r7: u64, r8: u64, r9: u64, r10: u64, r11: u64, r12: u64, r13: u64, r14: u64, r15: u64, r24: u64, r26: u64, r27: u64, sp0: u64, sp1: u64, sp2: u64, sp3: u64, sp4: u64, sp5: u64, sp6: u64), align 16
            insn = a0
            mnem = mem64[insn + a64_enc.AI_MNEM]
            nops = mem64[insn + a64_enc.AI_NOPS]
            o0 = insn
            o0 += a64_enc.AI_OPS
            o1 = o0
            o1 += a64_enc.AO_SIZE
            t0 = o1
            t0 += a64_enc.AO_SIZE
            mem64[stack + frame.r24] = t0
        .do_c3:
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r6] = t0
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r7] = t0
            t0 = mem64[stack + frame.r6]
            t1 = mem64[stack + frame.r7]
            if t0 ~= t1 then
                goto .do_c3_long
            end
            // Same-size FP: fmla/fmls/fmul/fmulx
            t0 = (0<<8)|1
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_fmla
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c3_fp
            end
            t0 = (0<<8)|5
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_fmls
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c3_fp
            end
            t0 = (0<<8)|9
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_fmul
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c3_fp
            end
            t0 = (1<<8)|9
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_fmulx
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c3_fp
            end
            // Same-size Int: mla/mls/mul/sqdmulh/sqrdmulh
            t0 = (1<<8)|0
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_mla
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c3_int
            end
            t0 = (1<<8)|4
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_mls
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c3_int
            end
            t0 = (0<<8)|8
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_mul
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c3_int
            end
            t0 = (0<<8)|0xc
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_sqdmulh
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c3_int
            end
            t0 = (0<<8)|0xd
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_sqrdmulh
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c3_int
            end
            t0 = (1<<8)|0xd
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_sqrdmlah
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c3_int
            end
            t0 = (1<<8)|0xf
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_sqrdmlsh
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
        .c3_int:
            a0 = mem64[o0 + a64_enc.AO_C]
            invoke vec_arr_info
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
            mem64[stack + frame.r10] = a1
            mem64[stack + frame.r11] = a2
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_E]
            mem64[stack + frame.r7] = t0
            t1 = mem64[stack + frame.r11]
            if t0 ~= t1 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_F]
            mem64[stack + frame.r8] = t0
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t0 = mem64[stack + frame.r11]
            if t0 == 1 then
                goto .c3_h_idx
            end
            t0 = mem64[stack + frame.r11]
            if t0 ~= 2 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r8]
            t0 &= 1
            mem64[stack + frame.r12] = t0
            t0 = mem64[stack + frame.r8]
            t0 >>= 1
            t0 &= 0x1
            mem64[stack + frame.r13] = t0
            t0 = mem64[stack + frame.r9]
            t0 >>= 4
            t0 &= 0x1
            mem64[stack + frame.r14] = t0
            t0 = mem64[stack + frame.r9]
            t0 &= 15
            mem64[stack + frame.r15] = t0
            goto .c3_emit_all
        .c3_h_idx:
            t0 = mem64[stack + frame.r9]
            if t0 >=s 16 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r8]
            t0 &= 1
            mem64[stack + frame.r14] = t0
            t0 = mem64[stack + frame.r8]
            t0 >>= 1
            t0 &= 0x1
            mem64[stack + frame.r12] = t0
            t0 = mem64[stack + frame.r8]
            t0 >>= 2
            t0 &= 0x1
            mem64[stack + frame.r13] = t0
            t0 = mem64[stack + frame.r9]
            t0 &= 15
            mem64[stack + frame.r15] = t0
            goto .c3_emit_all
        .c3_fp:
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r6] = t0
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_E]
            mem64[stack + frame.r7] = t0
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_F]
            mem64[stack + frame.r8] = t0
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_4H then
                goto .c3_fp_h
            end
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_8H then
                goto .c3_fp_h
            end
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_2D then
                goto .c3_d
            end
            t0 = mem64[stack + frame.r7]
            if t0 ~= 2 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_2S then
                goto .c3_s
            end
            t0 = mem64[stack + frame.r6]
            if t0 ~= a64_enc.ARR_4S then
                goto .h_unsup
            end
        .c3_s:
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_4S then
                t0 = 1
                mem64[stack + frame.r10] = t0
            else
                t0 = 0
                mem64[stack + frame.r10] = t0
            end
            t0 = 2
            mem64[stack + frame.r11] = t0
            t0 = mem64[stack + frame.r8]
            t0 &= 1
            mem64[stack + frame.r12] = t0
            t0 = mem64[stack + frame.r8]
            t0 >>= 1
            t0 &= 0x1
            mem64[stack + frame.r13] = t0
            t0 = mem64[stack + frame.r9]
            t0 >>= 4
            t0 &= 0x1
            mem64[stack + frame.r14] = t0
            t0 = mem64[stack + frame.r9]
            t0 &= 15
            mem64[stack + frame.r15] = t0
            goto .c3_emit_all
        .c3_fp_h:
            t0 = mem64[stack + frame.r7]
            if t0 ~= 1 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r9]
            if t0 >=s 16 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_8H then
                t0 = 1
                mem64[stack + frame.r10] = t0
            else
                t0 = 0
                mem64[stack + frame.r10] = t0
            end
            t0 = 0
            mem64[stack + frame.r11] = t0
            t0 = mem64[stack + frame.r8]
            t0 &= 1
            mem64[stack + frame.r14] = t0
            t0 = mem64[stack + frame.r8]
            t0 >>= 1
            t0 &= 0x1
            mem64[stack + frame.r12] = t0
            t0 = mem64[stack + frame.r8]
            t0 >>= 2
            t0 &= 0x1
            mem64[stack + frame.r13] = t0
            t0 = mem64[stack + frame.r9]
            t0 &= 15
            mem64[stack + frame.r15] = t0
            goto .c3_emit_all
        .c3_d:
            t0 = mem64[stack + frame.r7]
            if t0 ~= 3 then
                goto .h_unsup
            end
            t0 = 1
            mem64[stack + frame.r10] = t0
            t0 = 3
            mem64[stack + frame.r11] = t0
            t0 = 0
            mem64[stack + frame.r12] = t0
            t0 = mem64[stack + frame.r8]
            t0 &= 1
            mem64[stack + frame.r13] = t0
            t0 = mem64[stack + frame.r9]
            t0 >>= 4
            t0 &= 0x1
            mem64[stack + frame.r14] = t0
            t0 = mem64[stack + frame.r9]
            t0 &= 15
            mem64[stack + frame.r15] = t0
        .c3_emit_all:
            a4 = mem64[stack + frame.r26]
            a4 >>= 8
            a4 &= 0x1
            a5 = mem64[stack + frame.r26]
            a5 &= 15
            a2 = mem64[stack + frame.r10]
            a2 <<= 30
            t1 = a4
            t1 <<= 29
            a2 |= t1
            a2 |= 0x0f << 24
            t1 = mem64[stack + frame.r11]
            t1 <<= 22
            a2 |= t1
            t1 = mem64[stack + frame.r12]
            t1 <<= 21
            a2 |= t1
            t1 = mem64[stack + frame.r14]
            t1 <<= 20
            a2 |= t1
            t1 = mem64[stack + frame.r15]
            t1 <<= 16
            a2 |= t1
            t1 = a5
            t1 <<= 12
            a2 |= t1
            t1 = mem64[stack + frame.r13]
            t1 <<= 11
            a2 |= t1
            a4 = mem64[o1 + a64_enc.AO_B]
            t1 = a4
            t1 <<= 5
            a2 |= t1
            a4 = mem64[o0 + a64_enc.AO_B]
            a2 |= a4
            goto .h_ok
        .do_c3_long:
            // Check DotProd/I8MM (.4b[0..3]), BF16 (.2h[0..3] and bfmlalb/t .h[0..7]), and FHM (fmlal/fmlsl* .h[0..7])
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_E]
            mem64[stack + frame.r7] = t0
            if t0 == 4 then
                goto .c3l_dot4b
            end
            t0 = mem64[stack + frame.r7]
            if t0 == 5 then
                goto .c3l_bf2h
            end
            t0 = mem64[stack + frame.r7]
            if t0 ~= 1 then
                goto .c3l_std
            end
            // Check bfmlalb/bfmlalt (4s, 8h, v0..v15.h[0..7])
            a4 = mem64[o0 + a64_enc.AO_C]
            a5 = mem64[o1 + a64_enc.AO_C]
            if a4 ~= a64_enc.ARR_4S then
                goto .c3l_chk_fhm
            end
            if a5 ~= a64_enc.ARR_8H then
                goto .c3l_chk_fhm
            end
            t0 = 0
            mem64[stack + frame.r10] = t0
            a0 = mnem
            addr.near @a1, m_bfmlalb
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c3l_bfmla_go
            end
            t0 = 1
            mem64[stack + frame.r10] = t0
            a0 = mnem
            addr.near @a1, m_bfmlalt
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .c3l_std
            end
        .c3l_bfmla_go:
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_F]
            mem64[stack + frame.r8] = t0
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            if t0 >=s 16 then
                goto .h_unsup
            end
            t0 = 3
            mem64[stack + frame.r11] = t0
            t0 = (0<<8)|0xf
            mem64[stack + frame.r26] = t0
            t0 = mem64[stack + frame.r8]
            t0 &= 1
            mem64[stack + frame.r14] = t0
            t0 = mem64[stack + frame.r8]
            t0 >>= 1
            t0 &= 0x1
            mem64[stack + frame.r12] = t0
            t0 = mem64[stack + frame.r8]
            t0 >>= 2
            t0 &= 0x1
            mem64[stack + frame.r13] = t0
            t0 = mem64[stack + frame.r9]
            t0 &= 15
            mem64[stack + frame.r15] = t0
            goto .c3_emit_all
        .c3l_chk_fhm:
            // FHM indexed: (2s, 2h, v.h[0..7] -> Q=0) or (4s, 4h, v.h[0..7] -> Q=1)
            if a4 == a64_enc.ARR_2S then
                goto .c3l_fhm_q0
            end
            if a4 ~= a64_enc.ARR_4S then
                goto .c3l_std
            end
            if a5 ~= a64_enc.ARR_4H then
                goto .c3l_std
            end
            t0 = 1
            mem64[stack + frame.r10] = t0
            goto .c3l_fhm_m
        .c3l_fhm_q0:
            if a5 ~= a64_enc.ARR_2H then
                goto .c3l_std
            end
            t0 = 0
            mem64[stack + frame.r10] = t0
        .c3l_fhm_m:
            t0 = (0<<8)|0x0
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_fmlal
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c3l_fhm_go
            end
            t0 = (0<<8)|0x4
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_fmlsl
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c3l_fhm_go
            end
            t0 = (1<<8)|0x8
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_fmlal2
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c3l_fhm_go
            end
            t0 = (1<<8)|0xc
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_fmlsl2
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .c3l_std
            end
        .c3l_fhm_go:
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_F]
            mem64[stack + frame.r8] = t0
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            if t0 >=s 16 then
                goto .h_unsup
            end
            t0 = 2
            mem64[stack + frame.r11] = t0
            t0 = mem64[stack + frame.r8]
            t0 &= 1
            mem64[stack + frame.r14] = t0
            t0 = mem64[stack + frame.r8]
            t0 >>= 1
            t0 &= 0x1
            mem64[stack + frame.r12] = t0
            t0 = mem64[stack + frame.r8]
            t0 >>= 2
            t0 &= 0x1
            mem64[stack + frame.r13] = t0
            t0 = mem64[stack + frame.r9]
            t0 &= 15
            mem64[stack + frame.r15] = t0
            goto .c3_emit_all
        .c3l_dot4b:
            // sdot/udot/usdot/sudot v.2s/4s, v.8b/16b, v0..v31.4b[0..3]
            a4 = mem64[o0 + a64_enc.AO_C]
            a5 = mem64[o1 + a64_enc.AO_C]
            if a4 == a64_enc.ARR_2S then
                goto .c3l_d4_q0
            end
            if a4 ~= a64_enc.ARR_4S then
                goto .h_unsup
            end
            if a5 ~= a64_enc.ARR_16B then
                goto .h_unsup
            end
            t0 = 1
            mem64[stack + frame.r10] = t0
            goto .c3l_d4_m
        .c3l_d4_q0:
            if a5 ~= a64_enc.ARR_8B then
                goto .h_unsup
            end
            t0 = 0
            mem64[stack + frame.r10] = t0
        .c3l_d4_m:
            t0 = 2
            mem64[stack + frame.r11] = t0
            t0 = (0<<8)|0xe
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_sdot
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c3l_d4_go
            end
            t0 = (1<<8)|0xe
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_udot
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c3l_d4_go
            end
            t0 = (0<<8)|0xf
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_usdot
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c3l_d4_go
            end
            t0 = 0
            mem64[stack + frame.r11] = t0
            t0 = (0<<8)|0xf
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_sudot
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
        .c3l_d4_go:
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_F]
            mem64[stack + frame.r8] = t0
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t0 = mem64[stack + frame.r8]
            t0 &= 1
            mem64[stack + frame.r12] = t0
            t0 = mem64[stack + frame.r8]
            t0 >>= 1
            t0 &= 0x1
            mem64[stack + frame.r13] = t0
            t0 = mem64[stack + frame.r9]
            t0 >>= 4
            t0 &= 0x1
            mem64[stack + frame.r14] = t0
            t0 = mem64[stack + frame.r9]
            t0 &= 15
            mem64[stack + frame.r15] = t0
            goto .c3_emit_all
        .c3l_bf2h:
            // bfdot v.2s/4s, v.4h/8h, v0..v31.2h[0..3]
            a0 = mnem
            addr.near @a1, m_bfdot
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
            a4 = mem64[o0 + a64_enc.AO_C]
            a5 = mem64[o1 + a64_enc.AO_C]
            if a4 == a64_enc.ARR_2S then
                goto .c3l_bf_q0
            end
            if a4 ~= a64_enc.ARR_4S then
                goto .h_unsup
            end
            if a5 ~= a64_enc.ARR_8H then
                goto .h_unsup
            end
            t0 = 1
            mem64[stack + frame.r10] = t0
            goto .c3l_bf_go
        .c3l_bf_q0:
            if a5 ~= a64_enc.ARR_4H then
                goto .h_unsup
            end
            t0 = 0
            mem64[stack + frame.r10] = t0
        .c3l_bf_go:
            t0 = 1
            mem64[stack + frame.r11] = t0
            t0 = (0<<8)|0xf
            mem64[stack + frame.r26] = t0
            goto .c3l_d4_go
        .c3l_std:
            // Indexed long int: smull/umull/smlal/umlal/smlsl/umlsl/sqdmull/sqdmlal/sqdmlsl (+ *2)
            addr.near @t0, t_el_long
            mem64[stack + frame.r27] = t0
        .c3l_lp:
            t0 = mem64[stack + frame.r27]
            t0 = mem64[t0]
            a1 = t0
            if a1 == 0 then
                goto .h_unsup
            end
            a0 = mnem
            invoke sys.streq
            a0 := r0
            t0 = 0
            mem64[stack + frame.r10] = t0
            if a0 ~= 0 then
                goto .c3l_hit
            end
            t0 = mem64[stack + frame.r27]
            t0 = mem64[t0 + 8]
            a1 = t0
            a0 = mnem
            invoke sys.streq
            a0 := r0
            t0 = 1
            mem64[stack + frame.r10] = t0
            if a0 ~= 0 then
                goto .c3l_hit
            end
            t0 = mem64[stack + frame.r27]
            t0 += 24
            mem64[stack + frame.r27] = t0
            goto .c3l_lp
        .c3l_hit:
            t0 = mem64[stack + frame.r27]
            t0 = mem64[t0 + 16]
            mem64[stack + frame.r26] = t0
            t0 = mem64[stack + frame.r10]
            mem64[stack + frame.sp0] = t0
            a0 = mem64[o0 + a64_enc.AO_C]
            invoke vec_arr_info
            a0 := r0
            if a0 == 0 then
                goto .c3l_fail
            end
            if a1 == 0 then
                goto .c3l_fail
            end
            mem64[stack + frame.r11] = a2
            a0 = mem64[o1 + a64_enc.AO_C]
            invoke vec_arr_info
            a0 := r0
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r10] = t0
            if a0 == 0 then
                goto .h_unsup
            end
            t1 = mem64[stack + frame.r10]
            if a1 ~= t1 then
                goto .h_unsup
            end
            a4 = a2
            a4 += 1
            t0 = mem64[stack + frame.r11]
            if t0 ~= a4 then
                goto .h_unsup
            end
            mem64[stack + frame.r11] = a2
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_E]
            mem64[stack + frame.r7] = t0
            t1 = mem64[stack + frame.r11]
            if t0 ~= t1 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_F]
            mem64[stack + frame.r8] = t0
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t0 = mem64[stack + frame.r11]
            if t0 == 1 then
                goto .c3_h_idx
            end
            t0 = mem64[stack + frame.r11]
            if t0 ~= 2 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r8]
            t0 &= 1
            mem64[stack + frame.r12] = t0
            t0 = mem64[stack + frame.r8]
            t0 >>= 1
            t0 &= 0x1
            mem64[stack + frame.r13] = t0
            t0 = mem64[stack + frame.r9]
            t0 >>= 4
            t0 &= 0x1
            mem64[stack + frame.r14] = t0
            t0 = mem64[stack + frame.r9]
            t0 &= 15
            mem64[stack + frame.r15] = t0
            goto .c3_emit_all
        .c3l_fail:
            goto .h_unsup
        .h_not:
            r0 = 0
            r1 = 0
            goto .h_ret
        .h_ok:
            r1 := a2
            r0 = 1
            goto .h_ret
        .h_unsup:
            r0 = 2
            r1 = 0
            goto .h_ret
        .h_fail:
            r0 = 3
            r1 = 0
        .h_ret:
        end
        ret
    end

enc_vec_shift_cmp:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let insn @ abi.s0, mnem @ abi.s1, nops @ abi.s2, o0 @ abi.s3, o1 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(r6: u64, r7: u64, r8: u64, r9: u64, r10: u64, r11: u64, r12: u64, r24: u64, r26: u64, r27: u64, sp0: u64, sp1: u64, sp2: u64, sp3: u64, sp4: u64, sp5: u64, sp6: u64), align 16
            insn = a0
            mnem = mem64[insn + a64_enc.AI_MNEM]
            nops = mem64[insn + a64_enc.AI_NOPS]
            o0 = insn
            o0 += a64_enc.AI_OPS
            o1 = o0
            o1 += a64_enc.AO_SIZE
            t0 = o1
            t0 += a64_enc.AO_SIZE
            mem64[stack + frame.r24] = t0
            t0 = mem64[stack + frame.r24]
            a4 = mem64[t0 + a64_enc.AO_KIND]
        .chk_c5:
            if a4 == a64_enc.AOP_FIMM then
                goto .chk_c5_fp0
            end
            if a4 ~= a64_enc.AOP_IMM then
                goto .h_unsup
            end
            a5 = mem64[o0 + a64_enc.AO_A]
            if a5 ~= a64_enc.RCLS_V then
                goto .chk_b8_fix
            end
            a5 = mem64[o1 + a64_enc.AO_A]
            if a5 ~= a64_enc.RCLS_V then
                goto .h_unsup
            end
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r6] = t0
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r7] = t0
            t0 = mem64[stack + frame.r6]
            t1 = mem64[stack + frame.r7]
            if t0 ~= t1 then
                goto .chk_c5_diff
            end
            a0 = mem64[stack + frame.r6]
            invoke vec_arr_info
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
            mem64[stack + frame.r26] = a1
            mem64[stack + frame.r27] = a2
            // Check C5: cmeq/cmgt/cmge/cmle/cmlt vD, vN, #0
            t0 = 0
            mem64[stack + frame.r8] = t0
            a0 = mnem
            addr.near @a1, m_cmgt
            invoke sys.streq
            a0 := r0
            t0 = 0x08
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .c5_go
            end
            a0 = mnem
            addr.near @a1, m_cmge
            invoke sys.streq
            a0 := r0
            t0 = (1<<8)|0x08
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .c5_go
            end
            a0 = mnem
            addr.near @a1, m_cmeq
            invoke sys.streq
            a0 := r0
            t0 = 0x09
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .c5_go
            end
            a0 = mnem
            addr.near @a1, m_cmle
            invoke sys.streq
            a0 := r0
            t0 = (1<<8)|0x09
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .c5_go
            end
            a0 = mnem
            addr.near @a1, m_cmlt
            invoke sys.streq
            a0 := r0
            t0 = 0x0a
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .c5_go
            end
            // Check FP compare zero with integer #0
            goto .chk_c5_fp0_try
        .chk_c5_fp0:
            a5 = mem64[o0 + a64_enc.AO_A]
            if a5 ~= a64_enc.RCLS_V then
                goto .chk_b8_sfp0
            end
            a5 = mem64[o1 + a64_enc.AO_A]
            if a5 ~= a64_enc.RCLS_V then
                goto .h_unsup
            end
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r6] = t0
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r7] = t0
            t0 = mem64[stack + frame.r6]
            t1 = mem64[stack + frame.r7]
            if t0 ~= t1 then
                goto .h_unsup
            end
            a0 = mem64[stack + frame.r6]
            invoke vec_arr_info
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
            mem64[stack + frame.r26] = a1
            mem64[stack + frame.r27] = a2
        .chk_c5_fp0_try:
            a0 = mnem
            addr.near @a1, m_fcmgt
            invoke sys.streq
            a0 := r0
            t0 = (0<<8)|0x0c
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .c5_fp0_go
            end
            a0 = mnem
            addr.near @a1, m_fcmge
            invoke sys.streq
            a0 := r0
            t0 = (1<<8)|0x0c
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .c5_fp0_go
            end
            a0 = mnem
            addr.near @a1, m_fcmeq
            invoke sys.streq
            a0 := r0
            t0 = (0<<8)|0x0d
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .c5_fp0_go
            end
            a0 = mnem
            addr.near @a1, m_fcmle
            invoke sys.streq
            a0 := r0
            t0 = (1<<8)|0x0d
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .c5_fp0_go
            end
            a0 = mnem
            addr.near @a1, m_fcmlt
            invoke sys.streq
            a0 := r0
            t0 = (0<<8)|0x0e
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .c5_fp0_go
            end
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_KIND]
            a4 = t0
            if a4 == a64_enc.AOP_IMM then
                goto .chk_c6
            end
            goto .h_unsup
        .c5_fp0_go:
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r6] = t0
            if t0 == a64_enc.ARR_4H then
                goto .c5_fp0_chk
            end
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_8H then
                goto .c5_fp0_chk
            end
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_2S then
                goto .c5_fp0_chk
            end
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_4S then
                goto .c5_fp0_chk
            end
            t0 = mem64[stack + frame.r6]
            if t0 ~= a64_enc.ARR_2D then
                goto .h_unsup
            end
        .c5_fp0_chk:
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_KIND]
            a4 = t0
            if a4 ~= a64_enc.AOP_FIMM then
                goto .c5_fp0_int
            end
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r7] = t0
            if t0 ~= 0 then
                goto .h_unsup
            end
            goto .c5_fp0_emit
        .c5_fp0_int:
            t0 = mem64[stack + frame.r8]
            mem64[stack + frame.sp0] = t0
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_E]
            a0 = t0
            invoke expr.eval
            a0 := r0
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r8] = t0
            if a3 == 0 then
                goto .h_fail
            end
            a0 |= a1
            if a0 ~= 0 then
                goto .h_unsup
            end
        .c5_fp0_emit:
            a4 = mem64[stack + frame.r8]
            a4 >>= 8
            a4 &= 0x1
            a5 = mem64[stack + frame.r8]
            a5 &= 0x1f
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r6] = t0
            if t0 == a64_enc.ARR_4H then
                goto .c5_fp0_h
            end
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_8H then
                goto .c5_fp0_h
            end
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_2D then
                t0 = 1
                mem64[stack + frame.r7] = t0
            else
                t0 = 0
                mem64[stack + frame.r7] = t0
            end
            t0 = mem64[stack + frame.r7]
            t0 |= 2
            mem64[stack + frame.r7] = t0
            a2 = mem64[stack + frame.r26]
            a2 <<= 30
            t1 = a4
            t1 <<= 29
            a2 |= t1
            a2 |= 0x0e << 24
            t1 = mem64[stack + frame.r7]
            t1 <<= 22
            a2 |= t1
            a2 |= 0x10 << 17
            t1 = a5
            t1 <<= 12
            a2 |= t1
            a2 |= 2 << 10
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            a2 |= t1
            goto .h_ok
        .c5_fp0_h:
            // Vector FP16 compare-zero: 0x0ef80800 | (Q<<30) | (U<<29) | (op5<<12)
            movi @a2, 0xef80800
            t1 = mem64[stack + frame.r26]
            t1 <<= 30
            a2 |= t1
            t1 = a4
            t1 <<= 29
            a2 |= t1
            t1 = a5
            t1 <<= 12
            a2 |= t1
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            a2 |= t1
            goto .h_ok
        .chk_c5_diff:
            // shll / shll2, sshll / sshll2 / ushll / ushll2, narrowing shifts (t_shnar)
            t0 = 0
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_shll
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c5_shll
            end
            t0 = 1
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_shll2
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c5_shll
            end
            // Widening shifts: sshll/sshll2/ushll/ushll2
            t0 = 0
            mem64[stack + frame.r26] = t0
            t0 = 0
            mem64[stack + frame.r8] = t0
            a0 = mnem
            addr.near @a1, m_sshll
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c5_wsh
            end
            t0 = 1
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_sshll2
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c5_wsh
            end
            t0 = 0
            mem64[stack + frame.r26] = t0
            t0 = 1
            mem64[stack + frame.r8] = t0
            a0 = mnem
            addr.near @a1, m_ushll
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c5_wsh
            end
            t0 = 1
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_ushll2
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c5_wsh
            end
            // Narrowing shifts: t_shnar
            addr.near @t0, t_shnar
            mem64[stack + frame.r27] = t0
        .c5_nar_lp:
            t0 = mem64[stack + frame.r27]
            t0 = mem64[t0]
            a1 = t0
            if a1 == 0 then
                goto .h_unsup
            end
            a0 = mnem
            invoke sys.streq
            a0 := r0
            t0 = 0
            mem64[stack + frame.r26] = t0
            if a0 ~= 0 then
                goto .c5_nar_hit
            end
            t0 = mem64[stack + frame.r27]
            t0 = mem64[t0 + 8]
            a1 = t0
            a0 = mnem
            invoke sys.streq
            a0 := r0
            t0 = 1
            mem64[stack + frame.r26] = t0
            if a0 ~= 0 then
                goto .c5_nar_hit
            end
            t0 = mem64[stack + frame.r27]
            t0 += 24
            mem64[stack + frame.r27] = t0
            goto .c5_nar_lp
        .c5_nar_hit:
            t0 = mem64[stack + frame.r27]
            t0 = mem64[t0 + 16]
            mem64[stack + frame.r8] = t0
            mem64[stack + frame.sp0] = t0
            a0 = mem64[o0 + a64_enc.AO_C]
            invoke vec_arr_info
            a0 := r0
            if a0 == 0 then
                goto .c5_nar_fail
            end
            t1 = mem64[stack + frame.r26]
            if a1 ~= t1 then
                goto .c5_nar_fail
            end
            mem64[stack + frame.r27] = a2
            t0 = mem64[stack + frame.r27]
            if t0 >=s 3 then
                goto .c5_nar_fail
            end
            a0 = mem64[o1 + a64_enc.AO_C]
            invoke vec_arr_info
            a0 := r0
            if a0 == 0 then
                goto .c5_nar_fail
            end
            if a1 ~= 1 then
                goto .c5_nar_fail
            end
            a4 = mem64[stack + frame.r27]
            a4 += 1
            if a2 ~= a4 then
                goto .c5_nar_fail
            end
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_E]
            a0 = t0
            invoke expr.eval
            a0 := r0
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r8] = t0
            if a3 == 0 then
                goto .h_fail
            end
            if a1 ~= 0 then
                goto .h_unsup
            end
            t0 = 8
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r27]
            if_arch aarch64
                lsl @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shl @t0, cl
                pop rcx
            end
            mem64[stack + frame.r9] = t0
            if a0 <s 1 then
                goto .h_unsup
            end
            t1 = mem64[stack + frame.r9]
            if a0 >s t1 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r9]
            t0 <<= 1
            mem64[stack + frame.r10] = t0
            t0 -= a0
            mem64[stack + frame.r10] = t0
            goto .c6_emit
        .c5_nar_fail:
            goto .h_unsup
        .c5_wsh:
            t0 = mem64[stack + frame.r8]
            mem64[stack + frame.sp0] = t0
            a0 = mem64[o0 + a64_enc.AO_C]
            invoke vec_arr_info
            a0 := r0
            if a0 == 0 then
                goto .c5_nar_fail
            end
            if a1 == 0 then
                goto .c5_nar_fail
            end
            if a2 == 0 then
                goto .c5_nar_fail
            end
            t0 = a2
            t0 -= 1
            mem64[stack + frame.r27] = t0
            a0 = mem64[o1 + a64_enc.AO_C]
            invoke vec_arr_info
            a0 := r0
            if a0 == 0 then
                goto .c5_nar_fail
            end
            t1 = mem64[stack + frame.r26]
            if a1 ~= t1 then
                goto .c5_nar_fail
            end
            t1 = mem64[stack + frame.r27]
            if a2 ~= t1 then
                goto .c5_nar_fail
            end
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_E]
            a0 = t0
            invoke expr.eval
            a0 := r0
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r8] = t0
            if a3 == 0 then
                goto .h_fail
            end
            if a1 ~= 0 then
                goto .h_unsup
            end
            t0 = 8
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r27]
            if_arch aarch64
                lsl @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shl @t0, cl
                pop rcx
            end
            mem64[stack + frame.r9] = t0
            if a0 <s 0 then
                goto .h_unsup
            end
            t1 = mem64[stack + frame.r9]
            if a0 >=s t1 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r9]
            t0 += a0
            mem64[stack + frame.r10] = t0
            t0 = mem64[stack + frame.r8]
            t0 <<= 8
            mem64[stack + frame.r8] = t0
            t0 += 0x14
            mem64[stack + frame.r8] = t0
            goto .c6_emit
        .c5_shll:
            a0 = mem64[o0 + a64_enc.AO_C]
            invoke vec_arr_info
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
            if a1 == 0 then
                goto .h_unsup
            end
            mem64[stack + frame.r27] = a2
            t0 = mem64[stack + frame.r27]
            if t0 == 0 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r27]
            t0 -= 1
            mem64[stack + frame.r27] = t0
            a0 = mem64[o1 + a64_enc.AO_C]
            invoke vec_arr_info
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
            t1 = mem64[stack + frame.r26]
            if a1 ~= t1 then
                goto .h_unsup
            end
            t1 = mem64[stack + frame.r27]
            if a2 ~= t1 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_E]
            a0 = t0
            invoke expr.eval
            a0 := r0
            if a3 == 0 then
                goto .h_fail
            end
            if a1 ~= 0 then
                goto .h_unsup
            end
            a4 = 8
            t0 = a4
            t1 = mem64[stack + frame.r27]
            if_arch aarch64
                lsl @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shl @t0, cl
                pop rcx
            end
            a4 = t0
            if a0 ~= a4 then
                goto .h_unsup
            end
            movi @a2, 0x2e213800
            t1 = mem64[stack + frame.r26]
            t1 <<= 30
            a2 |= t1
            t1 = mem64[stack + frame.r27]
            t1 <<= 22
            a2 |= t1
            a4 = mem64[o1 + a64_enc.AO_B]
            t1 = a4
            t1 <<= 5
            a2 |= t1
            a4 = mem64[o0 + a64_enc.AO_B]
            a2 |= a4
            goto .h_ok
        .c5_go:
            t0 = mem64[stack + frame.r27]
            if t0 ~= 3 then
                goto .c5_sz_ok
            end
            t0 = mem64[stack + frame.r26]
            if t0 == 0 then
                goto .h_unsup
            end
        .c5_sz_ok:
            t0 = mem64[stack + frame.r8]
            mem64[stack + frame.sp0] = t0
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_E]
            a0 = t0
            invoke expr.eval
            a0 := r0
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r8] = t0
            if a3 == 0 then
                goto .h_fail
            end
            a0 |= a1
            if a0 ~= 0 then
                goto .h_unsup
            end
            a4 = mem64[stack + frame.r8]
            a4 >>= 8
            a4 &= 0x1
            a5 = mem64[stack + frame.r8]
            a5 &= 0x1f
            a2 = mem64[stack + frame.r26]
            a2 <<= 30
            t1 = a4
            t1 <<= 29
            a2 |= t1
            a2 |= 0x0e << 24
            t1 = mem64[stack + frame.r27]
            t1 <<= 22
            a2 |= t1
            a2 |= 0x10 << 17
            t1 = a5
            t1 <<= 12
            a2 |= t1
            a2 |= 2 << 10
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            a2 |= t1
            goto .h_ok
            // C6: vector shift by immediate (t_vsh + vector fixed-point scvtf/ucvtf/fcvtzs/fcvtzu)
        .chk_c6:
            a0 = mnem
            addr.near @a1, t_vsh
            invoke lookup_tbl
            a0 := r0
            a1 := r1
            if a0 == 0 then
                goto .chk_c6_fix
            end
            mem64[stack + frame.r8] = a1
            goto .c6_go
        .chk_c6_fix:
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r6] = t0
            if t0 == a64_enc.ARR_4H then
                goto .c6_fix_ok
            end
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_8H then
                goto .c6_fix_ok
            end
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_2S then
                goto .c6_fix_ok
            end
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_4S then
                goto .c6_fix_ok
            end
            t0 = mem64[stack + frame.r6]
            if t0 ~= a64_enc.ARR_2D then
                goto .h_unsup
            end
        .c6_fix_ok:
            a0 = mnem
            addr.near @a1, m_scvtf
            invoke sys.streq
            a0 := r0
            t0 = (0<<12)|(0<<8)|0x1c
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .c6_go
            end
            a0 = mnem
            addr.near @a1, m_ucvtf
            invoke sys.streq
            a0 := r0
            t0 = (0<<12)|(1<<8)|0x1c
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .c6_go
            end
            a0 = mnem
            addr.near @a1, m_fcvtzs
            invoke sys.streq
            a0 := r0
            t0 = (0<<12)|(0<<8)|0x1f
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .c6_go
            end
            a0 = mnem
            addr.near @a1, m_fcvtzu
            invoke sys.streq
            a0 := r0
            t0 = (0<<12)|(1<<8)|0x1f
            mem64[stack + frame.r8] = t0
            if a0 == 0 then
                goto .h_unsup
            end
        .c6_go:
            t0 = mem64[stack + frame.r27]
            if t0 ~= 3 then
                goto .c6_sz_ok
            end
            t0 = mem64[stack + frame.r26]
            if t0 == 0 then
                goto .h_unsup
            end
        .c6_sz_ok:
            t0 = mem64[stack + frame.r8]
            mem64[stack + frame.sp0] = t0
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_E]
            a0 = t0
            invoke expr.eval
            a0 := r0
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r8] = t0
            if a3 == 0 then
                goto .h_fail
            end
            t0 = 8
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r27]
            if_arch aarch64
                lsl @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shl @t0, cl
                pop rcx
            end
            mem64[stack + frame.r9] = t0
            t0 = mem64[stack + frame.r8]
            t0 &= 0x1000
            if t0 == 0 then
                goto .c6_right
            end
            if a0 <s 0 then
                goto .h_unsup
            end
            t1 = mem64[stack + frame.r9]
            if a0 >=s t1 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r9]
            t0 += a0
            mem64[stack + frame.r10] = t0
            goto .c6_emit
        .c6_right:
            if a0 <s 1 then
                goto .h_unsup
            end
            t1 = mem64[stack + frame.r9]
            if a0 >s t1 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r9]
            t0 <<= 1
            mem64[stack + frame.r10] = t0
            t0 -= a0
            mem64[stack + frame.r10] = t0
        .c6_emit:
            a4 = mem64[stack + frame.r8]
            a4 >>= 8
            a4 &= 0x1
            a5 = mem64[stack + frame.r8]
            a5 &= 0x1f
            a2 = mem64[stack + frame.r26]
            a2 <<= 30
            t1 = a4
            t1 <<= 29
            a2 |= t1
            a2 |= 0x0f << 24
            t1 = mem64[stack + frame.r10]
            t1 <<= 16
            a2 |= t1
            t1 = a5
            t1 <<= 11
            a2 |= t1
            a2 |= 1 << 10
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            a2 |= t1
            goto .h_ok
            // B8b: Scalar FP compare-zero, scalar shifts (same & narrowing), and fixed-point conversions
        .chk_b8_sfp0:
            // Scalar FP compare-zero: fcmeq/fcmge/fcmgt/fcmle/fcmlt h/s/d, h/s/d, #0.0
            a5 = mem64[o0 + a64_enc.AO_A]
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .h_unsup
            end
            a0 = a5
            invoke fp_ftype
            a0 := r0
            if a0 <s 0 then
                goto .h_unsup
            end
            a0 = mnem
            addr.near @a1, m_fcmgt
            invoke sys.streq
            a0 := r0
            t0 = (0<<8)|0x0c
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .b8_sfp0_go
            end
            a0 = mnem
            addr.near @a1, m_fcmge
            invoke sys.streq
            a0 := r0
            t0 = (1<<8)|0x0c
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .b8_sfp0_go
            end
            a0 = mnem
            addr.near @a1, m_fcmeq
            invoke sys.streq
            a0 := r0
            t0 = (0<<8)|0x0d
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .b8_sfp0_go
            end
            a0 = mnem
            addr.near @a1, m_fcmle
            invoke sys.streq
            a0 := r0
            t0 = (1<<8)|0x0d
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .b8_sfp0_go
            end
            a0 = mnem
            addr.near @a1, m_fcmlt
            invoke sys.streq
            a0 := r0
            t0 = (0<<8)|0x0e
            mem64[stack + frame.r8] = t0
            if a0 == 0 then
                goto .h_unsup
            end
        .b8_sfp0_go:
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_KIND]
            a4 = t0
            if a4 ~= a64_enc.AOP_FIMM then
                goto .b8_sfp0_int
            end
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r7] = t0
            if t0 ~= 0 then
                goto .h_unsup
            end
            goto .b8_sfp0_emit
        .b8_sfp0_int:
            t0 = mem64[stack + frame.r8]
            mem64[stack + frame.sp0] = t0
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_E]
            a0 = t0
            invoke expr.eval
            a0 := r0
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r8] = t0
            if a3 == 0 then
                goto .h_fail
            end
            a0 |= a1
            if a0 ~= 0 then
                goto .h_unsup
            end
        .b8_sfp0_emit:
            a4 = mem64[stack + frame.r8]
            a4 >>= 8
            a4 &= 0x1
            a5 = mem64[stack + frame.r8]
            a5 &= 0x1f
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r6] = t0
            if t0 == a64_enc.RCLS_H then
                goto .b8_sfp0_h
            end
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.RCLS_D then
                t0 = 1
                mem64[stack + frame.r7] = t0
            else
                t0 = 0
                mem64[stack + frame.r7] = t0
            end
            t0 = mem64[stack + frame.r7]
            t0 |= 2
            mem64[stack + frame.r7] = t0
            movi @a2, 0x5e200800
            t1 = a4
            t1 <<= 29
            a2 |= t1
            t1 = mem64[stack + frame.r7]
            t1 <<= 22
            a2 |= t1
            t1 = a5
            t1 <<= 12
            a2 |= t1
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            a2 |= t1
            goto .h_ok
        .b8_sfp0_h:
            movi @a2, 0x5ef80800
            t1 = a4
            t1 <<= 29
            a2 |= t1
            t1 = a5
            t1 <<= 12
            a2 |= t1
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            a2 |= t1
            goto .h_ok
        .chk_b8_fix:
            // Also handle scalar AdvSIMD cm* d, d, #0, scalar shifts (b/h/s/d & narrowing), and scalar fcm* #0
            a5 = mem64[o0 + a64_enc.AO_A]
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r6] = t0
            if a5 <s a64_enc.RCLS_B then
                goto .b8f_try
            end
            if a5 >s a64_enc.RCLS_D then
                goto .b8f_try
            end
            t0 = mem64[stack + frame.r6]
            if t0 <s a64_enc.RCLS_B then
                goto .b8f_try
            end
            t0 = mem64[stack + frame.r6]
            if t0 >s a64_enc.RCLS_D then
                goto .b8f_try
            end
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .b8f_snar
            end
            // Same-size B/H/S/D: check sqshl/uqshl/sqshlu first (all 4 sizes)
            t0 = a5
            t0 -= a64_enc.RCLS_B
            mem64[stack + frame.r27] = t0
            a0 = mnem
            addr.near @a1, m_sqshl
            invoke sys.streq
            a0 := r0
            t0 = (1<<12)|(0<<8)|0x0e
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .b8f_ssh_sz
            end
            a0 = mnem
            addr.near @a1, m_uqshl
            invoke sys.streq
            a0 := r0
            t0 = (1<<12)|(1<<8)|0x0e
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .b8f_ssh_sz
            end
            a0 = mnem
            addr.near @a1, m_sqshlu
            invoke sys.streq
            a0 := r0
            t0 = (1<<12)|(1<<8)|0x0c
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .b8f_ssh_sz
            end
            // If D (sz==3): check cm* #0 and all t_vsh shifts
            t0 = mem64[stack + frame.r27]
            if t0 ~= 3 then
                goto .b8f_try_sfp0
            end
            a0 = mnem
            addr.near @a1, m_cmgt
            invoke sys.streq
            a0 := r0
            t0 = 0x08
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .b8f_scm0
            end
            a0 = mnem
            addr.near @a1, m_cmge
            invoke sys.streq
            a0 := r0
            t0 = (1<<8)|0x08
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .b8f_scm0
            end
            a0 = mnem
            addr.near @a1, m_cmeq
            invoke sys.streq
            a0 := r0
            t0 = 0x09
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .b8f_scm0
            end
            a0 = mnem
            addr.near @a1, m_cmle
            invoke sys.streq
            a0 := r0
            t0 = (1<<8)|0x09
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .b8f_scm0
            end
            a0 = mnem
            addr.near @a1, m_cmlt
            invoke sys.streq
            a0 := r0
            t0 = 0x0a
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .b8f_scm0
            end
            a0 = mnem
            addr.near @a1, t_vsh
            invoke lookup_tbl
            a0 := r0
            a1 := r1
            if a0 == 0 then
                goto .b8f_try_sfp0
            end
            mem64[stack + frame.r8] = a1
        .b8f_ssh_sz:
            t0 = mem64[stack + frame.r8]
            mem64[stack + frame.sp0] = t0
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_E]
            a0 = t0
            invoke expr.eval
            a0 := r0
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r8] = t0
            if a3 == 0 then
                goto .h_fail
            end
            if a1 ~= 0 then
                goto .h_unsup
            end
            t0 = 8
            mem64[stack + frame.r10] = t0
            t1 = mem64[stack + frame.r27]
            if_arch aarch64
                lsl @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shl @t0, cl
                pop rcx
            end
            mem64[stack + frame.r10] = t0
            t0 = mem64[stack + frame.r8]
            t0 &= 0x1000
            if t0 == 0 then
                goto .b8f_sshr
            end
            t1 = mem64[stack + frame.r10]
            if a0 >=u t1 then
                goto .h_unsup
            end
            t0 = a0
            t1 = mem64[stack + frame.r10]
            t0 += t1
            mem64[stack + frame.r9] = t0
            goto .b8f_ssh_e
        .b8f_sshr:
            if a0 <s 1 then
                goto .h_unsup
            end
            t1 = mem64[stack + frame.r10]
            if a0 >s t1 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r10]
            t0 <<= 1
            mem64[stack + frame.r9] = t0
            t0 -= a0
            mem64[stack + frame.r9] = t0
        .b8f_ssh_e:
            a4 = mem64[stack + frame.r8]
            a4 >>= 8
            a4 &= 0x1
            a5 = mem64[stack + frame.r8]
            a5 &= 0x1f
            movi @a2, 0x5f000400
            t1 = a4
            t1 <<= 29
            a2 |= t1
            t1 = mem64[stack + frame.r9]
            t1 <<= 16
            a2 |= t1
            t1 = a5
            t1 <<= 11
            a2 |= t1
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            a2 |= t1
            goto .h_ok
        .b8f_snar:
            // Scalar narrowing shifts: dst = b/h/s (sz=0..2), src = dst + 1
            a4 = a5
            a4 += 1
            t0 = mem64[stack + frame.r6]
            if t0 ~= a4 then
                goto .b8f_try
            end
            t0 = a5
            t0 -= a64_enc.RCLS_B
            mem64[stack + frame.r27] = t0
            a0 = mnem
            addr.near @a1, m_sqshrun
            invoke sys.streq
            a0 := r0
            t0 = (1<<8)|0x10
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .b8f_ssh_sz
            end
            a0 = mnem
            addr.near @a1, m_sqrshrun
            invoke sys.streq
            a0 := r0
            t0 = (1<<8)|0x11
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .b8f_ssh_sz
            end
            a0 = mnem
            addr.near @a1, m_sqshrn
            invoke sys.streq
            a0 := r0
            t0 = (0<<8)|0x12
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .b8f_ssh_sz
            end
            a0 = mnem
            addr.near @a1, m_sqrshrn
            invoke sys.streq
            a0 := r0
            t0 = (0<<8)|0x13
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .b8f_ssh_sz
            end
            a0 = mnem
            addr.near @a1, m_uqshrn
            invoke sys.streq
            a0 := r0
            t0 = (1<<8)|0x12
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .b8f_ssh_sz
            end
            a0 = mnem
            addr.near @a1, m_uqrshrn
            invoke sys.streq
            a0 := r0
            t0 = (1<<8)|0x13
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .b8f_ssh_sz
            end
            goto .b8f_try
        .b8f_try_sfp0:
            // Also allow scalar fcm* s/d, s/d, #0 (integer 0)
            a0 = mnem
            addr.near @a1, m_fcmeq
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .chk_b8_sfp0
            end
            a0 = mnem
            addr.near @a1, m_fcmge
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .chk_b8_sfp0
            end
            a0 = mnem
            addr.near @a1, m_fcmgt
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .chk_b8_sfp0
            end
            a0 = mnem
            addr.near @a1, m_fcmle
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .chk_b8_sfp0
            end
            a0 = mnem
            addr.near @a1, m_fcmlt
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .chk_b8_sfp0
            end
            goto .b8f_try
        .b8f_scm0:
            t0 = mem64[stack + frame.r8]
            mem64[stack + frame.sp0] = t0
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_E]
            a0 = t0
            invoke expr.eval
            a0 := r0
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r8] = t0
            if a3 == 0 then
                goto .h_fail
            end
            a0 |= a1
            if a0 ~= 0 then
                goto .h_unsup
            end
            a4 = mem64[stack + frame.r8]
            a4 >>= 8
            a4 &= 0x1
            a5 = mem64[stack + frame.r8]
            a5 &= 0x1f
            movi @a2, 0x5ee00800
            t1 = a4
            t1 <<= 29
            a2 |= t1
            t1 = a5
            t1 <<= 12
            a2 |= t1
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            a2 |= t1
            goto .h_ok
        .b8f_try:
            t0 = 0
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_scvtf
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .b8f_go
            end
            t0 = 1
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_ucvtf
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .b8f_go
            end
            t0 = 2
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_fcvtzs
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .b8f_go
            end
            t0 = 3
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_fcvtzu
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
        .b8f_go:
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_E]
            a0 = t0
            invoke expr.eval
            a0 := r0
            if a3 == 0 then
                goto .h_fail
            end
            if a1 ~= 0 then
                goto .h_unsup
            end
            mem64[stack + frame.r27] = a0
            a5 = mem64[o0 + a64_enc.AO_A]
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r6] = t0
            // Check if scalar SIMD-reg form (both H, both S, or both D)
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .b8f_gp
            end
            a0 = a5
            invoke fp_ftype
            a0 := r0
            if a0 <s 0 then
                goto .h_unsup
            end
            t0 = 16
            mem64[stack + frame.r8] = t0
            if a5 == a64_enc.RCLS_H then
                goto .b8f_simd_go
            end
            t0 = 32
            mem64[stack + frame.r8] = t0
            if a5 == a64_enc.RCLS_S then
                goto .b8f_simd_go
            end
            t0 = 64
            mem64[stack + frame.r8] = t0
        .b8f_simd_go:
            t0 = mem64[stack + frame.r27]
            if t0 <s 1 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r27]
            t1 = mem64[stack + frame.r8]
            if t0 >s t1 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r8]
            t0 <<= 1
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r27]
            t0 -= t1
            mem64[stack + frame.r9] = t0
            t0 = mem64[stack + frame.r26]
            t0 &= 1
            mem64[stack + frame.r10] = t0
            t0 = 0x1c
            mem64[stack + frame.r11] = t0
            t0 = 0x1f
            mem64[stack + frame.r12] = t0
            t0 = mem64[stack + frame.r26]
            if t0 >=s 2 then
                t0 = mem64[stack + frame.r12]
                mem64[stack + frame.r11] = t0
            else
                t0 = mem64[stack + frame.r11]
                mem64[stack + frame.r11] = t0
            end
            movi @a2, 0x5f000400
            t1 = mem64[stack + frame.r10]
            t1 <<= 29
            a2 |= t1
            t1 = mem64[stack + frame.r9]
            t1 <<= 16
            a2 |= t1
            t1 = mem64[stack + frame.r11]
            t1 <<= 11
            a2 |= t1
            a4 = mem64[o1 + a64_enc.AO_B]
            t1 = a4
            t1 <<= 5
            a2 |= t1
            a4 = mem64[o0 + a64_enc.AO_B]
            a2 |= a4
            goto .h_ok
        .b8f_gp:
            t0 = mem64[stack + frame.r26]
            if t0 >=s 2 then
                goto .b8f_gp_f2i
            end
            // scvtf/ucvtf h/s/d, w/x, #fbits
            a0 = a5
            invoke fp_ftype
            a0 := r0
            if a0 <s 0 then
                goto .h_unsup
            end
            mem64[stack + frame.r9] = a0
            a0 = mem64[stack + frame.r6]
            invoke a64_enc.is_zr_gp
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.RCLS_X then
                t0 = 1
                mem64[stack + frame.r8] = t0
            else
                t0 = 0
                mem64[stack + frame.r8] = t0
            end
            t0 = mem64[stack + frame.r26]
            t0 += 2
            mem64[stack + frame.r10] = t0
            goto .b8f_gp_emit
        .b8f_gp_f2i:
            // fcvtzs/fcvtzu w/x, h/s/d, #fbits
            a0 = a5
            invoke a64_enc.is_zr_gp
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
            a0 = mem64[stack + frame.r6]
            invoke fp_ftype
            a0 := r0
            if a0 <s 0 then
                goto .h_unsup
            end
            mem64[stack + frame.r9] = a0
            if a5 == a64_enc.RCLS_X then
                t0 = 1
                mem64[stack + frame.r8] = t0
            else
                t0 = 0
                mem64[stack + frame.r8] = t0
            end
            t0 = mem64[stack + frame.r26]
            t0 &= 1
            mem64[stack + frame.r10] = t0
            t0 |= 0x18
            mem64[stack + frame.r10] = t0
        .b8f_gp_emit:
            t0 = 32
            mem64[stack + frame.r11] = t0
            t0 = 64
            mem64[stack + frame.r12] = t0
            t0 = mem64[stack + frame.r8]
            if t0 ~= 0 then
                t0 = mem64[stack + frame.r12]
                mem64[stack + frame.r11] = t0
            else
                t0 = mem64[stack + frame.r11]
                mem64[stack + frame.r11] = t0
            end
            t0 = mem64[stack + frame.r27]
            if t0 <s 1 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r27]
            t1 = mem64[stack + frame.r11]
            if t0 >s t1 then
                goto .h_unsup
            end
            t0 = 64
            mem64[stack + frame.r12] = t0
            t1 = mem64[stack + frame.r27]
            t0 -= t1
            mem64[stack + frame.r12] = t0
            movi @a2, 0x1e000000
            t1 = mem64[stack + frame.r8]
            t1 <<= 31
            a2 |= t1
            t1 = mem64[stack + frame.r9]
            t1 <<= 22
            a2 |= t1
            t1 = mem64[stack + frame.r10]
            t1 <<= 16
            a2 |= t1
            t1 = mem64[stack + frame.r12]
            t1 <<= 10
            a2 |= t1
            a4 = mem64[o1 + a64_enc.AO_B]
            t1 = a4
            t1 <<= 5
            a2 |= t1
            a4 = mem64[o0 + a64_enc.AO_B]
            a2 |= a4
            goto .h_ok
        .h_not:
            r0 = 0
            r1 = 0
            goto .h_ret
        .h_ok:
            r1 := a2
            r0 = 1
            goto .h_ret
        .h_unsup:
            r0 = 2
            r1 = 0
            goto .h_ret
        .h_fail:
            r0 = 3
            r1 = 0
        .h_ret:
        end
        ret
    end

enc_vec_4op:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let insn @ abi.s0, mnem @ abi.s1, nops @ abi.s2, o0 @ abi.s3, o1 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(r6: u64, r7: u64, r8: u64, r9: u64, r10: u64, r11: u64, r12: u64, r13: u64, r14: u64, r15: u64, r24: u64, r25: u64, r26: u64, sp0: u64, sp1: u64, sp2: u64, sp3: u64, sp4: u64, sp5: u64, sp6: u64), align 16
            insn = a0
            mnem = mem64[insn + a64_enc.AI_MNEM]
            nops = mem64[insn + a64_enc.AI_NOPS]
            o0 = insn
            o0 += a64_enc.AI_OPS
            o1 = o0
            o1 += a64_enc.AO_SIZE
            t0 = o1
            t0 += a64_enc.AO_SIZE
            mem64[stack + frame.r24] = t0
            t0 = o1
            t0 += a64_enc.AO_SIZE
            t0 += a64_enc.AO_SIZE
            mem64[stack + frame.r25] = t0
            if nops ~= 3 then
                goto .chk_c8
            end
        .chk_c9:
            t0 = 0
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_tbl
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c9_chk
            end
            t0 = 1
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_tbx
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
        .c9_chk:
            a4 = mem64[o0 + a64_enc.AO_KIND]
            if a4 ~= a64_enc.AOP_REG then
                goto .h_unsup
            end
            a4 = mem64[o1 + a64_enc.AO_KIND]
            if a4 ~= a64_enc.AOP_VLIST then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_KIND]
            a4 = t0
            if a4 ~= a64_enc.AOP_REG then
                goto .h_unsup
            end
            a5 = mem64[o0 + a64_enc.AO_A]
            if a5 ~= a64_enc.RCLS_V then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_A]
            a5 = t0
            if a5 ~= a64_enc.RCLS_V then
                goto .h_unsup
            end
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r6] = t0
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r7] = t0
            t0 = mem64[stack + frame.r6]
            t1 = mem64[stack + frame.r7]
            if t0 ~= t1 then
                goto .h_unsup
            end
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r8] = t0
            if t0 ~= a64_enc.ARR_16B then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_8B then
                goto .c9_go
            end
            t0 = mem64[stack + frame.r6]
            if t0 ~= a64_enc.ARR_16B then
                goto .h_unsup
            end
        .c9_go:
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_16B then
                t0 = 1
                mem64[stack + frame.r9] = t0
            else
                t0 = 0
                mem64[stack + frame.r9] = t0
            end
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r10] = t0
            t0 -= 1
            mem64[stack + frame.r10] = t0
            a2 = mem64[stack + frame.r9]
            a2 <<= 30
            a2 |= 0x0e << 24
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_B]
            a4 = t0
            t1 = a4
            t1 <<= 16
            a2 |= t1
            t1 = mem64[stack + frame.r10]
            t1 <<= 13
            a2 |= t1
            t1 = mem64[stack + frame.r26]
            t1 <<= 12
            a2 |= t1
            a4 = mem64[o1 + a64_enc.AO_A]
            t1 = a4
            t1 <<= 5
            a2 |= t1
            a4 = mem64[o0 + a64_enc.AO_B]
            a2 |= a4
            goto .h_ok
            // C8. 4-operand vector: ext, eor3, bcax, xar, fcadd, fcmla (vector & indexed)
        .chk_c8:
            if nops ~= 4 then
                goto .h_unsup
            end
            a4 = mem64[o0 + a64_enc.AO_KIND]
            if a4 ~= a64_enc.AOP_REG then
                goto .h_unsup
            end
            a4 = mem64[o1 + a64_enc.AO_KIND]
            if a4 ~= a64_enc.AOP_REG then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_KIND]
            a4 = t0
            if a4 ~= a64_enc.AOP_REG then
                goto .h_unsup
            end
            a5 = mem64[o0 + a64_enc.AO_A]
            if a5 ~= a64_enc.RCLS_V then
                goto .h_unsup
            end
            a5 = mem64[o1 + a64_enc.AO_A]
            if a5 ~= a64_enc.RCLS_V then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_A]
            a5 = t0
            if a5 ~= a64_enc.RCLS_V then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r25]
            t0 = mem64[t0 + a64_enc.AO_KIND]
            a4 = t0
            if a4 == a64_enc.AOP_REG then
                goto .c8_eor3_bcax
            end
            if a4 ~= a64_enc.AOP_IMM then
                goto .h_unsup
            end
            // Check fcmla indexed (o2 has lane)
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_D]
            mem64[stack + frame.r6] = t0
            if t0 ~= 0 then
                goto .c8_fcmla_el
            end
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r6] = t0
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r7] = t0
            t0 = mem64[stack + frame.r6]
            t1 = mem64[stack + frame.r7]
            if t0 ~= t1 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r7] = t0
            t0 = mem64[stack + frame.r6]
            t1 = mem64[stack + frame.r7]
            if t0 ~= t1 then
                goto .h_unsup
            end
            // xar vD.2d, vN.2d, vM.2d, #imm6
            a0 = mnem
            addr.near @a1, m_xar
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .c8_chk_fc
            end
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r6] = t0
            if t0 ~= a64_enc.ARR_2D then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r25]
            t0 = mem64[t0 + a64_enc.AO_E]
            a0 = t0
            invoke expr.eval
            a0 := r0
            if a3 == 0 then
                goto .h_fail
            end
            if a1 ~= 0 then
                goto .h_unsup
            end
            if a0 >u 63 then
                goto .h_unsup
            end
            movi @a2, 0xce800000
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_B]
            a4 = t0
            t1 = a4
            t1 <<= 16
            a2 |= t1
            t1 = a0
            t1 <<= 10
            a2 |= t1
            a4 = mem64[o1 + a64_enc.AO_B]
            t1 = a4
            t1 <<= 5
            a2 |= t1
            a4 = mem64[o0 + a64_enc.AO_B]
            a2 |= a4
            goto .h_ok
        .c8_chk_fc:
            // fcadd (#90/#270) / fcmla (#0/#90/#180/#270) on 4h/8h/2s/4s/2d
            t0 = 0
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_fcadd
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c8_fc_go
            end
            t0 = 1
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_fcmla
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .c8_chk_ext
            end
        .c8_fc_go:
            a0 = mem64[o0 + a64_enc.AO_C]
            invoke vec_arr_info
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
            if a2 == 0 then
                goto .h_unsup
            end
            if a2 ~= 3 then
                goto .c8_fc_ok
            end
            if a1 == 0 then
                goto .h_unsup
            end
        .c8_fc_ok:
            mem64[stack + frame.sp0] = a1
            mem64[stack + frame.sp1] = a2
            t0 = mem64[stack + frame.r25]
            t0 = mem64[t0 + a64_enc.AO_E]
            a0 = t0
            invoke expr.eval
            a0 := r0
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r8] = t0
            t0 = mem64[stack + frame.sp1]
            mem64[stack + frame.r9] = t0
            if a3 == 0 then
                goto .h_fail
            end
            if a1 ~= 0 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                goto .c8_fcmla_v
            end
            // fcadd: 90->0, 270->1
            t0 = 0
            mem64[stack + frame.r10] = t0
            if a0 == 90 then
                goto .c8_fcadd_e
            end
            t0 = 1
            mem64[stack + frame.r10] = t0
            if a0 ~= 270 then
                goto .h_unsup
            end
        .c8_fcadd_e:
            movi @a2, 0x2e00e400
            t1 = mem64[stack + frame.r8]
            t1 <<= 30
            a2 |= t1
            t1 = mem64[stack + frame.r9]
            t1 <<= 22
            a2 |= t1
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_B]
            a4 = t0
            t1 = a4
            t1 <<= 16
            a2 |= t1
            t1 = mem64[stack + frame.r10]
            t1 <<= 12
            a2 |= t1
            a4 = mem64[o1 + a64_enc.AO_B]
            t1 = a4
            t1 <<= 5
            a2 |= t1
            a4 = mem64[o0 + a64_enc.AO_B]
            a2 |= a4
            goto .h_ok
        .c8_fcmla_v:
            // fcmla: 0->0, 90->1, 180->2, 270->3
            t0 = 0
            mem64[stack + frame.r10] = t0
            if a0 == 0 then
                goto .c8_fcmla_ve
            end
            t0 = 1
            mem64[stack + frame.r10] = t0
            if a0 == 90 then
                goto .c8_fcmla_ve
            end
            t0 = 2
            mem64[stack + frame.r10] = t0
            if a0 == 180 then
                goto .c8_fcmla_ve
            end
            t0 = 3
            mem64[stack + frame.r10] = t0
            if a0 ~= 270 then
                goto .h_unsup
            end
        .c8_fcmla_ve:
            movi @a2, 0x2e00c400
            t1 = mem64[stack + frame.r8]
            t1 <<= 30
            a2 |= t1
            t1 = mem64[stack + frame.r9]
            t1 <<= 22
            a2 |= t1
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_B]
            a4 = t0
            t1 = a4
            t1 <<= 16
            a2 |= t1
            t1 = mem64[stack + frame.r10]
            t1 <<= 11
            a2 |= t1
            a4 = mem64[o1 + a64_enc.AO_B]
            t1 = a4
            t1 <<= 5
            a2 |= t1
            a4 = mem64[o0 + a64_enc.AO_B]
            a2 |= a4
            goto .h_ok
        .c8_fcmla_el:
            // fcmla vD.4h/8h/4s, vN.arr, vM.h/s[idx], #0/#90/#180/#270
            a0 = mnem
            addr.near @a1, m_fcmla
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r6] = t0
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r7] = t0
            t0 = mem64[stack + frame.r6]
            t1 = mem64[stack + frame.r7]
            if t0 ~= t1 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r25]
            t0 = mem64[t0 + a64_enc.AO_E]
            a0 = t0
            invoke expr.eval
            a0 := r0
            if a3 == 0 then
                goto .h_fail
            end
            if a1 ~= 0 then
                goto .h_unsup
            end
            t0 = 0
            mem64[stack + frame.r10] = t0
            if a0 == 0 then
                goto .c8_fcel_r
            end
            t0 = 1
            mem64[stack + frame.r10] = t0
            if a0 == 90 then
                goto .c8_fcel_r
            end
            t0 = 2
            mem64[stack + frame.r10] = t0
            if a0 == 180 then
                goto .c8_fcel_r
            end
            t0 = 3
            mem64[stack + frame.r10] = t0
            if a0 ~= 270 then
                goto .h_unsup
            end
        .c8_fcel_r:
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r6] = t0
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_E]
            mem64[stack + frame.r7] = t0
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_F]
            mem64[stack + frame.r8] = t0
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_4S then
                goto .c8_fcel_s
            end
            t0 = mem64[stack + frame.r7]
            if t0 ~= 1 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_4H then
                goto .c8_fcel_4h
            end
            t0 = mem64[stack + frame.r6]
            if t0 ~= a64_enc.ARR_8H then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r8]
            if t0 >u 3 then
                goto .h_unsup
            end
            t0 = 1
            mem64[stack + frame.r11] = t0
            goto .c8_fcel_h
        .c8_fcel_4h:
            t0 = mem64[stack + frame.r8]
            if t0 >u 1 then
                goto .h_unsup
            end
            t0 = 0
            mem64[stack + frame.r11] = t0
        .c8_fcel_h:
            t0 = 1
            mem64[stack + frame.r12] = t0
            t0 = mem64[stack + frame.r8]
            t0 &= 1
            mem64[stack + frame.r13] = t0
            t0 = mem64[stack + frame.r9]
            t0 >>= 4
            t0 &= 0x1
            mem64[stack + frame.r14] = t0
            t0 = mem64[stack + frame.r8]
            t0 >>= 1
            t0 &= 0x1
            mem64[stack + frame.r15] = t0
            t0 = mem64[stack + frame.r9]
            t0 &= 15
            mem64[stack + frame.r9] = t0
            goto .c8_fcel_emit
        .c8_fcel_s:
            t0 = mem64[stack + frame.r7]
            if t0 ~= 2 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r8]
            if t0 >u 1 then
                goto .h_unsup
            end
            t0 = 1
            mem64[stack + frame.r11] = t0
            t0 = 2
            mem64[stack + frame.r12] = t0
            t0 = 0
            mem64[stack + frame.r13] = t0
            t0 = mem64[stack + frame.r9]
            t0 >>= 4
            t0 &= 0x1
            mem64[stack + frame.r14] = t0
            t0 = mem64[stack + frame.r8]
            t0 &= 1
            mem64[stack + frame.r15] = t0
            t0 = mem64[stack + frame.r9]
            t0 &= 15
            mem64[stack + frame.r9] = t0
        .c8_fcel_emit:
            movi @a2, 0x2f001000
            t1 = mem64[stack + frame.r11]
            t1 <<= 30
            a2 |= t1
            t1 = mem64[stack + frame.r12]
            t1 <<= 22
            a2 |= t1
            t1 = mem64[stack + frame.r13]
            t1 <<= 21
            a2 |= t1
            t1 = mem64[stack + frame.r14]
            t1 <<= 20
            a2 |= t1
            t1 = mem64[stack + frame.r9]
            t1 <<= 16
            a2 |= t1
            t1 = mem64[stack + frame.r10]
            t1 <<= 13
            a2 |= t1
            t1 = mem64[stack + frame.r15]
            t1 <<= 11
            a2 |= t1
            a4 = mem64[o1 + a64_enc.AO_B]
            t1 = a4
            t1 <<= 5
            a2 |= t1
            a4 = mem64[o0 + a64_enc.AO_B]
            a2 |= a4
            goto .h_ok
        .c8_eor3_bcax:
            // eor3 / bcax vD.16b, vN.16b, vM.16b, vA.16b
            t0 = mem64[stack + frame.r25]
            t0 = mem64[t0 + a64_enc.AO_A]
            a5 = t0
            if a5 ~= a64_enc.RCLS_V then
                goto .h_unsup
            end
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r6] = t0
            if t0 ~= a64_enc.ARR_16B then
                goto .h_unsup
            end
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r7] = t0
            t0 = mem64[stack + frame.r6]
            t1 = mem64[stack + frame.r7]
            if t0 ~= t1 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r7] = t0
            t0 = mem64[stack + frame.r6]
            t1 = mem64[stack + frame.r7]
            if t0 ~= t1 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r25]
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r7] = t0
            t0 = mem64[stack + frame.r6]
            t1 = mem64[stack + frame.r7]
            if t0 ~= t1 then
                goto .h_unsup
            end
            a0 = mnem
            addr.near @a1, m_eor3
            invoke sys.streq
            a0 := r0
            movi @a2, 0xce000000
            if a0 ~= 0 then
                goto .c8_eb_emit
            end
            a0 = mnem
            addr.near @a1, m_bcax
            invoke sys.streq
            a0 := r0
            movi @a2, 0xce200000
            if a0 == 0 then
                goto .h_unsup
            end
        .c8_eb_emit:
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_B]
            a4 = t0
            t1 = a4
            t1 <<= 16
            a2 |= t1
            t0 = mem64[stack + frame.r25]
            t0 = mem64[t0 + a64_enc.AO_B]
            a4 = t0
            t1 = a4
            t1 <<= 10
            a2 |= t1
            a4 = mem64[o1 + a64_enc.AO_B]
            t1 = a4
            t1 <<= 5
            a2 |= t1
            a4 = mem64[o0 + a64_enc.AO_B]
            a2 |= a4
            goto .h_ok
        .c8_chk_ext:
            a0 = mnem
            addr.near @a1, m_ext
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r6] = t0
            if t0 == a64_enc.ARR_8B then
                goto .c8_go
            end
            t0 = mem64[stack + frame.r6]
            if t0 ~= a64_enc.ARR_16B then
                goto .h_unsup
            end
        .c8_go:
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_16B then
                t0 = 1
                mem64[stack + frame.r26] = t0
            else
                t0 = 0
                mem64[stack + frame.r26] = t0
            end
            t0 = mem64[stack + frame.r25]
            t0 = mem64[t0 + a64_enc.AO_E]
            a0 = t0
            invoke expr.eval
            a0 := r0
            if a3 == 0 then
                goto .h_fail
            end
            if a1 ~= 0 then
                goto .h_unsup
            end
            a4 = 7
            a5 = 15
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                a4 = a5
            else
            end
            if a0 >u a4 then
                goto .h_unsup
            end
            a2 = mem64[stack + frame.r26]
            a2 <<= 30
            movi @a5, 0x2e000000
            a2 |= a5
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_B]
            a4 = t0
            t1 = a4
            t1 <<= 16
            a2 |= t1
            t1 = a0
            t1 <<= 11
            a2 |= t1
            a4 = mem64[o1 + a64_enc.AO_B]
            t1 = a4
            t1 <<= 5
            a2 |= t1
            a4 = mem64[o0 + a64_enc.AO_B]
            a2 |= a4
            goto .h_ok
        .h_not:
            r0 = 0
            r1 = 0
            goto .h_ret
        .h_ok:
            r1 := a2
            r0 = 1
            goto .h_ret
        .h_unsup:
            r0 = 2
            r1 = 0
            goto .h_ret
        .h_fail:
            r0 = 3
            r1 = 0
        .h_ret:
        end
        ret
    end

enc_vec_2op:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let insn @ abi.s0, mnem @ abi.s1, nops @ abi.s2, o0 @ abi.s3, o1 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(r6: u64, r7: u64, r8: u64, r9: u64, r10: u64, r11: u64, r14: u64, r15: u64, r26: u64, r27: u64, sp0: u64, sp1: u64, sp2: u64, sp3: u64, sp4: u64, sp5: u64, sp6: u64), align 16
            insn = a0
            mnem = mem64[insn + a64_enc.AI_MNEM]
            nops = mem64[insn + a64_enc.AI_NOPS]
            o0 = insn
            o0 += a64_enc.AI_OPS
            o1 = o0
            o1 += a64_enc.AO_SIZE
        .chk_c1:
            if nops ~= 2 then
                goto .h_not
            end
            a0 = mnem
            addr.near @a1, m_mov
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .chk_c4
            end
            a4 = mem64[o0 + a64_enc.AO_KIND]
            if a4 ~= a64_enc.AOP_REG then
                goto .chk_c4
            end
            a4 = mem64[o1 + a64_enc.AO_KIND]
            if a4 ~= a64_enc.AOP_REG then
                goto .chk_c4
            end
            a5 = mem64[o0 + a64_enc.AO_A]
            if a5 ~= a64_enc.RCLS_V then
                goto .chk_c4
            end
            a5 = mem64[o1 + a64_enc.AO_A]
            if a5 ~= a64_enc.RCLS_V then
                goto .chk_c4
            end
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r6] = t0
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r7] = t0
            t0 = mem64[stack + frame.r6]
            t1 = mem64[stack + frame.r7]
            if t0 ~= t1 then
                goto .chk_c4
            end
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_8B then
                goto .c1_go
            end
            t0 = mem64[stack + frame.r6]
            if t0 ~= a64_enc.ARR_16B then
                goto .chk_c4
            end
        .c1_go:
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_16B then
                t0 = 1
                mem64[stack + frame.r8] = t0
            else
                t0 = 0
                mem64[stack + frame.r8] = t0
            end
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r10] = t0
            movi @a2, 0xea01c00
            t1 = mem64[stack + frame.r8]
            t1 <<= 30
            a2 |= t1
            t1 = mem64[stack + frame.r9]
            t1 <<= 16
            a2 |= t1
            t1 = mem64[stack + frame.r9]
            t1 <<= 5
            a2 |= t1
            t1 = mem64[stack + frame.r10]
            a2 |= t1
            goto .h_ok
        .chk_c4:
            a4 = mem64[o0 + a64_enc.AO_KIND]
            if a4 ~= a64_enc.AOP_REG then
                goto .h_unsup
            end
            a5 = mem64[o1 + a64_enc.AO_KIND]
            if a5 == a64_enc.AOP_IMM then
                goto .h_not
            end
            if a5 == a64_enc.AOP_FIMM then
                goto .h_not
            end
            if a5 ~= a64_enc.AOP_REG then
                goto .h_unsup
            end
            // Check C4: both RCLS_V with arr != 0
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r6] = t0
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r7] = t0
            t0 = mem64[stack + frame.r6]
            if t0 ~= a64_enc.RCLS_V then
                goto .chk_c7
            end
            t0 = mem64[stack + frame.r7]
            if t0 ~= a64_enc.RCLS_V then
                goto .chk_c10
            end
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r8] = t0
            if t0 == 0 then
                goto .chk_c10
            end
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r9] = t0
            if t0 == 0 then
                goto .chk_c10
            end
            t0 = mem64[stack + frame.r8]
            t1 = mem64[stack + frame.r9]
            if t0 ~= t1 then
                goto .chk_c4_diff
            end
            a0 = mem64[stack + frame.r8]
            invoke vec_arr_info
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
            mem64[stack + frame.r26] = a1
            mem64[stack + frame.r27] = a2
            // Special: rbit (8b/16b -> encoded with sz=1, U=1, op5=0x05)
            t0 = mem64[stack + frame.r27]
            if t0 ~= 0 then
                goto .c4_tbl
            end
            a0 = mnem
            addr.near @a1, m_rbit
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .c4_mvn
            end
            movi @a2, 0x2e605800
            goto .c4_pack
        .c4_mvn:
            a0 = mnem
            addr.near @a1, m_not
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .c4_tbl
            end
            movi @a2, 0x2e205800
            goto .c4_pack
        .c4_tbl:
            a0 = mnem
            addr.near @a1, t_vi2
            invoke lookup_tbl
            a0 := r0
            a1 := r1
            if a0 == 0 then
                goto .c4_fp
            end
            t0 = mem64[stack + frame.r27]
            if t0 ~= 3 then
                goto .c4_ti_msk
            end
            t0 = mem64[stack + frame.r26]
            if t0 == 0 then
                goto .h_unsup
            end
        .c4_ti_msk:
            a4 = a1
            a4 >>= 16
            a4 &= 0xf
            t0 = a4
            t1 = mem64[stack + frame.r27]
            if_arch aarch64
                lsr @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shr @t0, cl
                pop rcx
            end
            a4 = t0
            t0 = a4
            t0 &= 0x1
            if t0 == 0 then
                goto .h_unsup
            end
            a4 = a1
            a4 >>= 8
            a4 &= 0x1
            a5 = a1
            a5 &= 0x1f
            movi @a2, 0xe200800
            t1 = a4
            t1 <<= 29
            a2 |= t1
            t1 = mem64[stack + frame.r27]
            t1 <<= 22
            a2 |= t1
            t1 = a5
            t1 <<= 12
            a2 |= t1
        .c4_pack:
            t1 = mem64[stack + frame.r26]
            t1 <<= 30
            a2 |= t1
            a4 = mem64[o1 + a64_enc.AO_B]
            t1 = a4
            t1 <<= 5
            a2 |= t1
            a4 = mem64[o0 + a64_enc.AO_B]
            a2 |= a4
            goto .h_ok
        .chk_c4_diff:
            // Different-arrangement 2-reg misc:
            //   saddlp/uaddlp/sadalp/uadalp, xtn/sqxtn/uqxtn/sqxtun(*2), fcvtn/fcvtl/fcvtxn(*2)
            a0 = mem64[stack + frame.r8]
            invoke vec_arr_info
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
            mem64[stack + frame.r26] = a1
            mem64[stack + frame.r27] = a2
            a0 = mem64[o1 + a64_enc.AO_C]
            invoke vec_arr_info
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
            mem64[stack + frame.r14] = a1
            mem64[stack + frame.r15] = a2
            t0 = mem64[stack + frame.r14]
            mem64[stack + frame.sp0] = t0
            t0 = mem64[stack + frame.r15]
            mem64[stack + frame.sp1] = t0
            // Pairwise long: dQ == sQ, dsz == ssz + 1 (ssz in 0..2)
            t0 = mem64[stack + frame.r26]
            t1 = mem64[stack + frame.r14]
            if t0 ~= t1 then
                goto .c4d_narrow
            end
            a4 = mem64[stack + frame.r15]
            a4 += 1
            t0 = mem64[stack + frame.r27]
            if t0 ~= a4 then
                goto .c4d_narrow
            end
            t0 = (0<<8)|0x02
            mem64[stack + frame.r8] = t0
            a0 = mnem
            addr.near @a1, m_saddlp
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c4d_pl_go
            end
            t0 = (1<<8)|0x02
            mem64[stack + frame.r8] = t0
            a0 = mnem
            addr.near @a1, m_uaddlp
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c4d_pl_go
            end
            t0 = (0<<8)|0x06
            mem64[stack + frame.r8] = t0
            a0 = mnem
            addr.near @a1, m_sadalp
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c4d_pl_go
            end
            t0 = (1<<8)|0x06
            mem64[stack + frame.r8] = t0
            a0 = mnem
            addr.near @a1, m_uadalp
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .c4d_narrow
            end
        .c4d_pl_go:
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r14] = t0
            t0 = mem64[stack + frame.sp1]
            mem64[stack + frame.r15] = t0
            a4 = mem64[stack + frame.r8]
            a4 >>= 8
            a4 &= 0x1
            a5 = mem64[stack + frame.r8]
            a5 &= 0x1f
            movi @a2, 0xe200800
            t1 = mem64[stack + frame.r14]
            t1 <<= 30
            a2 |= t1
            t1 = a4
            t1 <<= 29
            a2 |= t1
            t1 = mem64[stack + frame.r15]
            t1 <<= 22
            a2 |= t1
            t1 = a5
            t1 <<= 12
            a2 |= t1
            a4 = mem64[o1 + a64_enc.AO_B]
            t1 = a4
            t1 <<= 5
            a2 |= t1
            a4 = mem64[o0 + a64_enc.AO_B]
            a2 |= a4
            goto .h_ok
        .c4d_narrow:
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r14] = t0
            t0 = mem64[stack + frame.sp1]
            mem64[stack + frame.r15] = t0
            // Narrowing: sQ == 1, ssz == dsz + 1 (dsz in 0..2), Q = dQ (0=base, 1=*2)
            t0 = mem64[stack + frame.r14]
            if t0 ~= 1 then
                goto .c4d_fcvtl
            end
            a4 = mem64[stack + frame.r27]
            a4 += 1
            t0 = mem64[stack + frame.r15]
            if t0 ~= a4 then
                goto .c4d_fcvtl
            end
            // Integer narrowing: xtn/sqxtn/uqxtn/sqxtun (+ *2)
            a0 = mnem
            addr.near @a1, m_xtn
            addr.near @a4, m_xtn2
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                a1 = a4
            else
            end
            invoke sys.streq
            a0 := r0
            t0 = (0<<8)|0x12
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .c4d_nar_go
            end
            a0 = mnem
            addr.near @a1, m_sqxtun
            addr.near @a4, m_sqxtun2
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                a1 = a4
            else
            end
            invoke sys.streq
            a0 := r0
            t0 = (1<<8)|0x12
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .c4d_nar_go
            end
            a0 = mnem
            addr.near @a1, m_sqxtn
            addr.near @a4, m_sqxtn2
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                a1 = a4
            else
            end
            invoke sys.streq
            a0 := r0
            t0 = (0<<8)|0x14
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .c4d_nar_go
            end
            a0 = mnem
            addr.near @a1, m_uqxtn
            addr.near @a4, m_uqxtn2
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                a1 = a4
            else
            end
            invoke sys.streq
            a0 := r0
            t0 = (1<<8)|0x14
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .c4d_nar_go
            end
            // FP narrowing: fcvtn/fcvtn2 (dsz=1->sz=0, dsz=2->sz=1), fcvtxn/fcvtxn2 (dsz=2->sz=1)
            t0 = mem64[stack + frame.r27]
            if t0 <s 1 then
                goto .c4d_fcvtl
            end
            a0 = mnem
            addr.near @a1, m_fcvtn
            addr.near @a4, m_fcvtn2
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                a1 = a4
            else
            end
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .c4d_bfcvtn
            end
            t0 = mem64[stack + frame.r27]
            t0 -= 1
            mem64[stack + frame.r27] = t0
            t0 = (0<<8)|0x16
            mem64[stack + frame.r8] = t0
            goto .c4d_nar_emit
        .c4d_bfcvtn:
            t0 = mem64[stack + frame.r27]
            if t0 ~= 1 then
                goto .c4d_fcvtxn
            end
            a0 = mnem
            addr.near @a1, m_bfcvtn
            addr.near @a4, m_bfcvtn2
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                a1 = a4
            else
            end
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .c4d_fcvtxn
            end
            movi @a2, 0xea16800
            t1 = mem64[stack + frame.r26]
            t1 <<= 30
            a2 |= t1
            a4 = mem64[o1 + a64_enc.AO_B]
            t1 = a4
            t1 <<= 5
            a2 |= t1
            a4 = mem64[o0 + a64_enc.AO_B]
            a2 |= a4
            goto .h_ok
        .c4d_fcvtxn:
            t0 = mem64[stack + frame.r27]
            if t0 ~= 2 then
                goto .c4d_fcvtl
            end
            a0 = mnem
            addr.near @a1, m_fcvtxn
            addr.near @a4, m_fcvtxn2
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                a1 = a4
            else
            end
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .c4d_fcvtl
            end
            t0 = 1
            mem64[stack + frame.r27] = t0
            t0 = (1<<8)|0x16
            mem64[stack + frame.r8] = t0
            goto .c4d_nar_emit
        .c4d_nar_go:
        .c4d_nar_emit:
            a4 = mem64[stack + frame.r8]
            a4 >>= 8
            a4 &= 0x1
            a5 = mem64[stack + frame.r8]
            a5 &= 0x1f
            movi @a2, 0xe200800
            t1 = mem64[stack + frame.r26]
            t1 <<= 30
            a2 |= t1
            t1 = a4
            t1 <<= 29
            a2 |= t1
            t1 = mem64[stack + frame.r27]
            t1 <<= 22
            a2 |= t1
            t1 = a5
            t1 <<= 12
            a2 |= t1
            a4 = mem64[o1 + a64_enc.AO_B]
            t1 = a4
            t1 <<= 5
            a2 |= t1
            a4 = mem64[o0 + a64_enc.AO_B]
            a2 |= a4
            goto .h_ok
        .c4d_fcvtl:
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r14] = t0
            t0 = mem64[stack + frame.sp1]
            mem64[stack + frame.r15] = t0
            // Widening 2-op: fcvtl/fcvtl2 and sxtl/sxtl2/uxtl/uxtl2 (dQ == 1, dsz == ssz + 1)
            t0 = mem64[stack + frame.r26]
            if t0 ~= 1 then
                goto .h_unsup
            end
            a4 = mem64[stack + frame.r15]
            a4 += 1
            t0 = mem64[stack + frame.r27]
            if t0 ~= a4 then
                goto .h_unsup
            end
            // Check sxtl/sxtl2/uxtl/uxtl2 (ssz in 0..2)
            a0 = mnem
            addr.near @a1, m_sxtl
            addr.near @a4, m_sxtl2
            t0 = mem64[stack + frame.r14]
            if t0 ~= 0 then
                a1 = a4
            else
            end
            invoke sys.streq
            a0 := r0
            t0 = 0
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .c4d_xtl
            end
            a0 = mnem
            addr.near @a1, m_uxtl
            addr.near @a4, m_uxtl2
            t0 = mem64[stack + frame.r14]
            if t0 ~= 0 then
                a1 = a4
            else
            end
            invoke sys.streq
            a0 := r0
            t0 = 1
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .c4d_xtl
            end
            t0 = mem64[stack + frame.r15]
            if t0 <s 1 then
                goto .h_unsup
            end
            a0 = mnem
            addr.near @a1, m_fcvtl
            addr.near @a4, m_fcvtl2
            t0 = mem64[stack + frame.r14]
            if t0 ~= 0 then
                a1 = a4
            else
            end
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r15]
            t0 -= 1
            mem64[stack + frame.r15] = t0
            movi @a2, 0xe217800
            t1 = mem64[stack + frame.r14]
            t1 <<= 30
            a2 |= t1
            t1 = mem64[stack + frame.r15]
            t1 <<= 22
            a2 |= t1
            a4 = mem64[o1 + a64_enc.AO_B]
            t1 = a4
            t1 <<= 5
            a2 |= t1
            a4 = mem64[o0 + a64_enc.AO_B]
            a2 |= a4
            goto .h_ok
        .c4d_xtl:
            t0 = 8
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r15]
            if_arch aarch64
                lsl @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shl @t0, cl
                pop rcx
            end
            mem64[stack + frame.r9] = t0
            movi @a2, 0xf00a400
            t1 = mem64[stack + frame.r14]
            t1 <<= 30
            a2 |= t1
            t1 = mem64[stack + frame.r8]
            t1 <<= 29
            a2 |= t1
            t1 = mem64[stack + frame.r9]
            t1 <<= 16
            a2 |= t1
            a4 = mem64[o1 + a64_enc.AO_B]
            t1 = a4
            t1 <<= 5
            a2 |= t1
            a4 = mem64[o0 + a64_enc.AO_B]
            a2 |= a4
            goto .h_ok
            // AES (16b) & SHA1/256/512 2-op (4s / 2d)
        .c4_fp:
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r6] = t0
            if t0 ~= a64_enc.ARR_16B then
                goto .c4_chk_sha2op
            end
            a0 = mnem
            addr.near @a1, m_aese
            invoke sys.streq
            a0 := r0
            movi @a2, 0x4e284800
            if a0 ~= 0 then
                goto .c4_cr_emit
            end
            a0 = mnem
            addr.near @a1, m_aesd
            invoke sys.streq
            a0 := r0
            movi @a2, 0x4e285800
            if a0 ~= 0 then
                goto .c4_cr_emit
            end
            a0 = mnem
            addr.near @a1, m_aesmc
            invoke sys.streq
            a0 := r0
            movi @a2, 0x4e286800
            if a0 ~= 0 then
                goto .c4_cr_emit
            end
            a0 = mnem
            addr.near @a1, m_aesimc
            invoke sys.streq
            a0 := r0
            movi @a2, 0x4e287800
            if a0 ~= 0 then
                goto .c4_cr_emit
            end
            goto .h_unsup
        .c4_chk_sha2op:
            t0 = mem64[stack + frame.r6]
            if t0 ~= a64_enc.ARR_4S then
                goto .c4_chk_sha512
            end
            a0 = mnem
            addr.near @a1, m_sha1su1
            invoke sys.streq
            a0 := r0
            movi @a2, 0x5e281800
            if a0 ~= 0 then
                goto .c4_cr_emit
            end
            a0 = mnem
            addr.near @a1, m_sha256su0
            invoke sys.streq
            a0 := r0
            movi @a2, 0x5e282800
            if a0 ~= 0 then
                goto .c4_cr_emit
            end
            goto .c4_fp_ok
        .c4_chk_sha512:
            t0 = mem64[stack + frame.r6]
            if t0 ~= a64_enc.ARR_2D then
                goto .c4_fp_arr
            end
            a0 = mnem
            addr.near @a1, m_sha512su0
            invoke sys.streq
            a0 := r0
            movi @a2, 0xcec08000
            if a0 ~= 0 then
                goto .c4_cr_emit
            end
            goto .c4_fp_ok
        .c4_cr_emit:
            a4 = mem64[o1 + a64_enc.AO_B]
            t1 = a4
            t1 <<= 5
            a2 |= t1
            a4 = mem64[o0 + a64_enc.AO_B]
            a2 |= a4
            goto .h_ok
        .c4_fp_arr:
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_4H then
                goto .c4_fp_ok
            end
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_8H then
                goto .c4_fp_ok
            end
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_2S then
                goto .c4_fp_ok
            end
            goto .h_unsup
        .c4_fp_ok:
            a0 = mnem
            addr.near @a1, t_vf2
            invoke lookup_tbl
            a0 := r0
            a1 := r1
            if a0 == 0 then
                goto .h_unsup
            end
            a4 = a1
            a4 >>= 16
            a4 &= 0x1
            a5 = a1
            a5 >>= 8
            a5 &= 0x1
            t0 = a1
            t0 &= 0x1f
            mem64[stack + frame.r8] = t0
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r6] = t0
            if t0 == a64_enc.ARR_4H then
                goto .c4_fp_h
            end
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_8H then
                goto .c4_fp_h
            end
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_2D then
                t0 = 1
                mem64[stack + frame.r7] = t0
            else
                t0 = 0
                mem64[stack + frame.r7] = t0
            end
            t0 = mem64[stack + frame.r7]
            t1 = a5
            t1 <<= 1
            t0 |= t1
            a5 = t0
            a2 = mem64[stack + frame.r26]
            a2 <<= 30
            t1 = a4
            t1 <<= 29
            a2 |= t1
            a2 |= 0x0e << 24
            t1 = a5
            t1 <<= 22
            a2 |= t1
            a2 |= 0x10 << 17
            t1 = mem64[stack + frame.r8]
            t1 <<= 12
            a2 |= t1
            a2 |= 2 << 10
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r9]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r9]
            a2 |= t1
            goto .h_ok
        .c4_fp_h:
            // Reject frint32*/frint64* (sz_hi==0 && op5>=0x1e) for FP16
            if a5 ~= 0 then
                goto .c4_fp_h_ok
            end
            t0 = mem64[stack + frame.r8]
            if t0 >=s 0x1e then
                goto .h_unsup
            end
        .c4_fp_h_ok:
            movi @a2, 0xe780800
            t1 = mem64[stack + frame.r26]
            t1 <<= 30
            a2 |= t1
            t1 = a4
            t1 <<= 29
            a2 |= t1
            t1 = a5
            t1 <<= 23
            a2 |= t1
            t1 = mem64[stack + frame.r8]
            t1 <<= 12
            a2 |= t1
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r9]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r9]
            a2 |= t1
            goto .h_ok
            // C7. Across-lanes reductions, scalar dup/mov (element), and scalar pairwise
        .chk_c7:
            a0 = mem64[stack + frame.r6]
            invoke is_fp_scalar
            a0 := r0
            if a0 == 0 then
                goto .chk_c10_mv
            end
            t0 = mem64[stack + frame.r7]
            if t0 ~= a64_enc.RCLS_V then
                goto .h_unsup
            end
            // Check scalar dup / mov: dup/mov b/h/s/d, vN.b/h/s/d[idx]
            a4 = mem64[o1 + a64_enc.AO_D]
            if a4 == 0 then
                goto .c7_not_dup
            end
            a0 = mnem
            addr.near @a1, m_dup
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c7_sdup
            end
            a0 = mnem
            addr.near @a1, m_mov
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
        .c7_sdup:
            a5 = mem64[o0 + a64_enc.AO_A]
            if a5 >s a64_enc.RCLS_D then
                goto .h_unsup
            end
            t0 = a5
            t0 -= a64_enc.RCLS_B
            mem64[stack + frame.r27] = t0
            a4 = mem64[o1 + a64_enc.AO_E]
            t1 = mem64[stack + frame.r27]
            if a4 ~= t1 then
                goto .h_unsup
            end
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_F]
            mem64[stack + frame.r6] = t0
            t0 = mem64[stack + frame.r27]
            t0 += 1
            mem64[stack + frame.r7] = t0
            t0 = mem64[stack + frame.r6]
            t1 = mem64[stack + frame.r7]
            if_arch aarch64
                lsl @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shl @t0, cl
                pop rcx
            end
            mem64[stack + frame.r6] = t0
            t0 = 1
            mem64[stack + frame.r8] = t0
            t1 = mem64[stack + frame.r27]
            if_arch aarch64
                lsl @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shl @t0, cl
                pop rcx
            end
            mem64[stack + frame.r8] = t0
            t0 = mem64[stack + frame.r6]
            t1 = mem64[stack + frame.r8]
            t0 |= t1
            mem64[stack + frame.r6] = t0
            movi @a2, 0x5e000400
            t1 = mem64[stack + frame.r6]
            t1 <<= 16
            a2 |= t1
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r9]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r9]
            a2 |= t1
            goto .h_ok
        .c7_not_dup:
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r8] = t0
            if t0 == 0 then
                goto .h_unsup
            end
            // Check scalar pairwise: addp d, v.2d; faddp/fmaxp/fminp/fmaxnmp/fminnmp h/s/d, v.2h/2s/2d
            t0 = mem64[stack + frame.r8]
            if t0 == a64_enc.ARR_2H then
                goto .c7_chk_sp_h
            end
            t0 = mem64[stack + frame.r8]
            if t0 == a64_enc.ARR_2D then
                goto .c7_chk_sp
            end
            t0 = mem64[stack + frame.r8]
            if t0 ~= a64_enc.ARR_2S then
                goto .c7_acr
            end
        .c7_chk_sp:
            a5 = mem64[o0 + a64_enc.AO_A]
            t0 = mem64[stack + frame.r8]
            if t0 == a64_enc.ARR_2D then
                goto .c7_sp_d
            end
            if a5 ~= a64_enc.RCLS_S then
                goto .c7_acr
            end
            t0 = 0
            mem64[stack + frame.r9] = t0
            t0 = 1
            mem64[stack + frame.r11] = t0
            goto .c7_sp_fp
        .c7_chk_sp_h:
            a5 = mem64[o0 + a64_enc.AO_A]
            if a5 ~= a64_enc.RCLS_H then
                goto .h_unsup
            end
            t0 = 0
            mem64[stack + frame.r9] = t0
            t0 = 0
            mem64[stack + frame.r11] = t0
            goto .c7_sp_fp
        .c7_sp_d:
            if a5 ~= a64_enc.RCLS_D then
                goto .c7_acr
            end
            a0 = mnem
            addr.near @a1, m_addp
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .c7_sp_d_fp
            end
            movi @a2, 0x5ef1b800
            a4 = mem64[o1 + a64_enc.AO_B]
            t1 = a4
            t1 <<= 5
            a2 |= t1
            a4 = mem64[o0 + a64_enc.AO_B]
            a2 |= a4
            goto .h_ok
        .c7_sp_d_fp:
            t0 = 1
            mem64[stack + frame.r9] = t0
            t0 = 1
            mem64[stack + frame.r11] = t0
        .c7_sp_fp:
            t0 = mem64[stack + frame.r9]
            mem64[stack + frame.sp0] = t0
            t0 = mem64[stack + frame.r11]
            mem64[stack + frame.sp1] = t0
            a0 = mnem
            addr.near @a1, m_faddp
            invoke sys.streq
            a0 := r0
            t0 = (0<<8)|0x0d
            mem64[stack + frame.r10] = t0
            if a0 ~= 0 then
                goto .c7_sp_emit
            end
            a0 = mnem
            addr.near @a1, m_fmaxp
            invoke sys.streq
            a0 := r0
            t0 = (0<<8)|0x0f
            mem64[stack + frame.r10] = t0
            if a0 ~= 0 then
                goto .c7_sp_emit
            end
            a0 = mnem
            addr.near @a1, m_fminp
            invoke sys.streq
            a0 := r0
            t0 = (1<<8)|0x0f
            mem64[stack + frame.r10] = t0
            if a0 ~= 0 then
                goto .c7_sp_emit
            end
            a0 = mnem
            addr.near @a1, m_fmaxnmp
            invoke sys.streq
            a0 := r0
            t0 = (0<<8)|0x0c
            mem64[stack + frame.r10] = t0
            if a0 ~= 0 then
                goto .c7_sp_emit
            end
            a0 = mnem
            addr.near @a1, m_fminnmp
            invoke sys.streq
            a0 := r0
            t0 = (1<<8)|0x0c
            mem64[stack + frame.r10] = t0
            if a0 ~= 0 then
                goto .c7_sp_emit
            end
            goto .c7_acr
        .c7_sp_emit:
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r9] = t0
            t0 = mem64[stack + frame.sp1]
            mem64[stack + frame.r11] = t0
            a4 = mem64[stack + frame.r10]
            a4 >>= 8
            a4 &= 0x1
            a5 = mem64[stack + frame.r10]
            a5 &= 0x1f
            t0 = mem64[stack + frame.r9]
            t1 = a4
            t1 <<= 1
            t0 |= t1
            a4 = t0
            movi @a2, 0x5e300800
            t1 = mem64[stack + frame.r11]
            t1 <<= 29
            a2 |= t1
            t1 = a4
            t1 <<= 22
            a2 |= t1
            t1 = a5
            t1 <<= 12
            a2 |= t1
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            a2 |= t1
            goto .h_ok
        .c7_acr:
            a0 = mem64[stack + frame.r8]
            invoke vec_arr_info
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
            mem64[stack + frame.r26] = a1
            mem64[stack + frame.r27] = a2
            t0 = mem64[stack + frame.r27]
            if t0 == 3 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r27]
            if t0 ~= 2 then
                goto .c7_cls
            end
            t0 = mem64[stack + frame.r26]
            if t0 == 0 then
                goto .h_unsup
            end
        .c7_cls:
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_A]
            mem64[stack + frame.r6] = t0
            // Check saddlv / uaddlv (dst = RCLS_H + sz)
            a4 = mem64[stack + frame.r27]
            a4 += a64_enc.RCLS_H
            t0 = mem64[stack + frame.r6]
            if t0 ~= a4 then
                goto .c7_same
            end
            a0 = mnem
            addr.near @a1, m_saddlv
            invoke sys.streq
            a0 := r0
            t0 = 0x03
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .c7_go
            end
            a0 = mnem
            addr.near @a1, m_uaddlv
            invoke sys.streq
            a0 := r0
            t0 = (1<<8)|0x03
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .c7_go
            end
            goto .h_unsup
        .c7_same:
            a4 = mem64[stack + frame.r27]
            a4 += a64_enc.RCLS_B
            t0 = mem64[stack + frame.r6]
            if t0 ~= a4 then
                goto .h_unsup
            end
            // Check FP across-lanes (s <- 4s: sz=2, U=1; or h <- 4h/8h: sz=1, U=0)
            t0 = mem64[stack + frame.r27]
            if t0 <s 1 then
                goto .c7_int
            end
            t0 = mem64[stack + frame.r27]
            if t0 >s 2 then
                goto .c7_int
            end
            t0 = mem64[stack + frame.r27]
            if t0 == 2 then
                t0 = 1
                mem64[stack + frame.r10] = t0
            else
                t0 = 0
                mem64[stack + frame.r10] = t0
            end
            a0 = mnem
            addr.near @a1, m_fmaxnmv
            invoke sys.streq
            a0 := r0
            t0 = 0x0c
            mem64[stack + frame.r8] = t0
            t0 = 0
            mem64[stack + frame.r9] = t0
            if a0 ~= 0 then
                goto .c7_fp_go
            end
            a0 = mnem
            addr.near @a1, m_fmaxv
            invoke sys.streq
            a0 := r0
            t0 = 0x0f
            mem64[stack + frame.r8] = t0
            t0 = 0
            mem64[stack + frame.r9] = t0
            if a0 ~= 0 then
                goto .c7_fp_go
            end
            a0 = mnem
            addr.near @a1, m_fminnmv
            invoke sys.streq
            a0 := r0
            t0 = 0x0c
            mem64[stack + frame.r8] = t0
            t0 = 1
            mem64[stack + frame.r9] = t0
            if a0 ~= 0 then
                goto .c7_fp_go
            end
            a0 = mnem
            addr.near @a1, m_fminv
            invoke sys.streq
            a0 := r0
            t0 = 0x0f
            mem64[stack + frame.r8] = t0
            t0 = 1
            mem64[stack + frame.r9] = t0
            if a0 ~= 0 then
                goto .c7_fp_go
            end
        .c7_int:
            // (u<<8) | op5
            a0 = mnem
            addr.near @a1, m_addv
            invoke sys.streq
            a0 := r0
            t0 = 0x1b
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .c7_go
            end
            a0 = mnem
            addr.near @a1, m_smaxv
            invoke sys.streq
            a0 := r0
            t0 = 0x0a
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .c7_go
            end
            a0 = mnem
            addr.near @a1, m_umaxv
            invoke sys.streq
            a0 := r0
            t0 = (1<<8)|0x0a
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .c7_go
            end
            a0 = mnem
            addr.near @a1, m_sminv
            invoke sys.streq
            a0 := r0
            t0 = 0x1a
            mem64[stack + frame.r8] = t0
            if a0 ~= 0 then
                goto .c7_go
            end
            a0 = mnem
            addr.near @a1, m_uminv
            invoke sys.streq
            a0 := r0
            t0 = (1<<8)|0x1a
            mem64[stack + frame.r8] = t0
            if a0 == 0 then
                goto .h_unsup
            end
        .c7_go:
            a4 = mem64[stack + frame.r8]
            a4 >>= 8
            a4 &= 0x1
            a5 = mem64[stack + frame.r8]
            a5 &= 0x1f
            a2 = mem64[stack + frame.r26]
            a2 <<= 30
            t1 = a4
            t1 <<= 29
            a2 |= t1
            a2 |= 0x0e << 24
            t1 = mem64[stack + frame.r27]
            t1 <<= 22
            a2 |= t1
            a2 |= 0x18 << 17
            t1 = a5
            t1 <<= 12
            a2 |= t1
            a2 |= 2 << 10
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r9]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r9]
            a2 |= t1
            goto .h_ok
        .c7_fp_go:
            t0 = mem64[stack + frame.r8]
            t1 = mem64[stack + frame.r10]
            t1 <<= 8
            t0 |= t1
            mem64[stack + frame.r8] = t0
            t0 = mem64[stack + frame.r9]
            t0 <<= 1
            mem64[stack + frame.r27] = t0
            goto .c7_go
            // C10. dup / ins / mov / umov / smov
        .chk_c10:
            a0 = mnem
            addr.near @a1, m_dup
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c10_dup
            end
            a0 = mnem
            addr.near @a1, m_ins
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c10_ins
            end
            a0 = mnem
            addr.near @a1, m_mov
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c10_ins
            end
            goto .h_unsup
        .c10_dup:
            a0 = mem64[o0 + a64_enc.AO_C]
            invoke vec_arr_info
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
            mem64[stack + frame.r26] = a1
            mem64[stack + frame.r27] = a2
            t0 = mem64[stack + frame.r27]
            if t0 ~= 3 then
                goto .c10_dup_sz_ok
            end
            t0 = mem64[stack + frame.r26]
            if t0 == 0 then
                goto .h_unsup
            end
        .c10_dup_sz_ok:
            a0 = mem64[o1 + a64_enc.AO_A]
            invoke a64_enc.is_zr_gp
            a0 := r0
            if a0 == 0 then
                goto .c10_dup_el
            end
            a4 = mem64[o1 + a64_enc.AO_A]
            if a4 == a64_enc.RCLS_X then
                a5 = 1
            else
                a5 = 0
            end
            t0 = mem64[stack + frame.r27]
            if t0 == 3 then
                t0 = 1
                mem64[stack + frame.r6] = t0
            else
                t0 = 0
                mem64[stack + frame.r6] = t0
            end
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .h_unsup
            end
            t0 = 1
            mem64[stack + frame.r7] = t0
            t1 = mem64[stack + frame.r27]
            if_arch aarch64
                lsl @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shl @t0, cl
                pop rcx
            end
            mem64[stack + frame.r7] = t0
            movi @a2, 0xe000c00
            t1 = mem64[stack + frame.r26]
            t1 <<= 30
            a2 |= t1
            t1 = mem64[stack + frame.r7]
            t1 <<= 16
            a2 |= t1
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r8] = t0
            t1 = mem64[stack + frame.r8]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r8] = t0
            t1 = mem64[stack + frame.r8]
            a2 |= t1
            goto .h_ok
        .c10_dup_el:
            a4 = mem64[o1 + a64_enc.AO_A]
            if a4 ~= a64_enc.RCLS_V then
                goto .h_unsup
            end
            a4 = mem64[o1 + a64_enc.AO_D]
            if a4 == 0 then
                goto .h_unsup
            end
            a5 = mem64[o1 + a64_enc.AO_E]
            t1 = mem64[stack + frame.r27]
            if a5 ~= t1 then
                goto .h_unsup
            end
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_F]
            mem64[stack + frame.r6] = t0
            t0 = mem64[stack + frame.r27]
            t0 += 1
            mem64[stack + frame.r7] = t0
            t0 = mem64[stack + frame.r6]
            t1 = mem64[stack + frame.r7]
            if_arch aarch64
                lsl @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shl @t0, cl
                pop rcx
            end
            mem64[stack + frame.r6] = t0
            t0 = 1
            mem64[stack + frame.r8] = t0
            t1 = mem64[stack + frame.r27]
            if_arch aarch64
                lsl @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shl @t0, cl
                pop rcx
            end
            mem64[stack + frame.r8] = t0
            t0 = mem64[stack + frame.r6]
            t1 = mem64[stack + frame.r8]
            t0 |= t1
            mem64[stack + frame.r6] = t0
            movi @a2, 0xe000400
            t1 = mem64[stack + frame.r26]
            t1 <<= 30
            a2 |= t1
            t1 = mem64[stack + frame.r6]
            t1 <<= 16
            a2 |= t1
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r9]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r9]
            a2 |= t1
            goto .h_ok
        .c10_ins:
            a4 = mem64[o0 + a64_enc.AO_D]
            if a4 == 0 then
                goto .h_unsup
            end
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_E]
            mem64[stack + frame.r27] = t0
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_F]
            mem64[stack + frame.r6] = t0
            t0 = mem64[stack + frame.r27]
            t0 += 1
            mem64[stack + frame.r7] = t0
            t0 = mem64[stack + frame.r6]
            t1 = mem64[stack + frame.r7]
            if_arch aarch64
                lsl @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shl @t0, cl
                pop rcx
            end
            mem64[stack + frame.r6] = t0
            t0 = 1
            mem64[stack + frame.r8] = t0
            t1 = mem64[stack + frame.r27]
            if_arch aarch64
                lsl @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shl @t0, cl
                pop rcx
            end
            mem64[stack + frame.r8] = t0
            t0 = mem64[stack + frame.r6]
            t1 = mem64[stack + frame.r8]
            t0 |= t1
            mem64[stack + frame.r26] = t0
            a0 = mem64[o1 + a64_enc.AO_A]
            invoke a64_enc.is_zr_gp
            a0 := r0
            if a0 == 0 then
                goto .c10_ins_el
            end
            a4 = mem64[o1 + a64_enc.AO_A]
            if a4 == a64_enc.RCLS_X then
                a5 = 1
            else
                a5 = 0
            end
            t0 = mem64[stack + frame.r27]
            if t0 == 3 then
                t0 = 1
                mem64[stack + frame.r6] = t0
            else
                t0 = 0
                mem64[stack + frame.r6] = t0
            end
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .h_unsup
            end
            movi @a2, 0x4e001c00
            t1 = mem64[stack + frame.r26]
            t1 <<= 16
            a2 |= t1
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r8] = t0
            t1 = mem64[stack + frame.r8]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r8] = t0
            t1 = mem64[stack + frame.r8]
            a2 |= t1
            goto .h_ok
        .c10_ins_el:
            a4 = mem64[o1 + a64_enc.AO_A]
            if a4 ~= a64_enc.RCLS_V then
                goto .h_unsup
            end
            a4 = mem64[o1 + a64_enc.AO_D]
            if a4 == 0 then
                goto .h_unsup
            end
            a5 = mem64[o1 + a64_enc.AO_E]
            t1 = mem64[stack + frame.r27]
            if a5 ~= t1 then
                goto .h_unsup
            end
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_F]
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r27]
            if_arch aarch64
                lsl @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shl @t0, cl
                pop rcx
            end
            mem64[stack + frame.r6] = t0
            movi @a2, 0x6e000400
            t1 = mem64[stack + frame.r26]
            t1 <<= 16
            a2 |= t1
            t1 = mem64[stack + frame.r6]
            t1 <<= 11
            a2 |= t1
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r8] = t0
            t1 = mem64[stack + frame.r8]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r8] = t0
            t1 = mem64[stack + frame.r8]
            a2 |= t1
            goto .h_ok
        .chk_c10_mv:
            // umov / smov / mov Rd, vN.<b|h|s|d>[idx]
            a0 = mem64[stack + frame.r6]
            invoke a64_enc.is_zr_gp
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r7]
            if t0 ~= a64_enc.RCLS_V then
                goto .h_unsup
            end
            a4 = mem64[o1 + a64_enc.AO_D]
            if a4 == 0 then
                goto .h_unsup
            end
            t0 = 0
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_umov
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c10_mv_go
            end
            t0 = 2
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_mov
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c10_mv_go
            end
            t0 = 1
            mem64[stack + frame.r26] = t0
            a0 = mnem
            addr.near @a1, m_smov
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
        .c10_mv_go:
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_E]
            mem64[stack + frame.r27] = t0
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_F]
            mem64[stack + frame.r6] = t0
            t0 = mem64[stack + frame.r27]
            t0 += 1
            mem64[stack + frame.r7] = t0
            t0 = mem64[stack + frame.r6]
            t1 = mem64[stack + frame.r7]
            if_arch aarch64
                lsl @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shl @t0, cl
                pop rcx
            end
            mem64[stack + frame.r6] = t0
            t0 = 1
            mem64[stack + frame.r8] = t0
            t1 = mem64[stack + frame.r27]
            if_arch aarch64
                lsl @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shl @t0, cl
                pop rcx
            end
            mem64[stack + frame.r8] = t0
            t0 = mem64[stack + frame.r6]
            t1 = mem64[stack + frame.r8]
            t0 |= t1
            mem64[stack + frame.r6] = t0
            a4 = mem64[o0 + a64_enc.AO_A]
            if a4 == a64_enc.RCLS_X then
                a5 = 1
            else
                a5 = 0
            end
            t0 = mem64[stack + frame.r26]
            if t0 == 1 then
                goto .c10_smov
            end
            t0 = mem64[stack + frame.r26]
            if t0 ~= 2 then
                goto .c10_umov
            end
            // mov alias only allows w<-v.s[i] or x<-v.d[i]
            t0 = mem64[stack + frame.r27]
            if t0 <s 2 then
                goto .h_unsup
            end
        .c10_umov:
            t0 = mem64[stack + frame.r27]
            if t0 == 3 then
                t0 = 1
                mem64[stack + frame.r7] = t0
            else
                t0 = 0
                mem64[stack + frame.r7] = t0
            end
            t1 = mem64[stack + frame.r7]
            if a5 ~= t1 then
                goto .h_unsup
            end
            movi @a2, 0xe003c00
            t1 = mem64[stack + frame.r7]
            t1 <<= 30
            a2 |= t1
            t1 = mem64[stack + frame.r6]
            t1 <<= 16
            a2 |= t1
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r8] = t0
            t1 = mem64[stack + frame.r8]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r8] = t0
            t1 = mem64[stack + frame.r8]
            a2 |= t1
            goto .h_ok
        .c10_smov:
            t0 = mem64[stack + frame.r27]
            if t0 == 3 then
                goto .h_unsup
            end
            if a5 ~= 0 then
                goto .c10_sm_ok
            end
            t0 = mem64[stack + frame.r27]
            if t0 == 2 then
                goto .h_unsup
            end
        .c10_sm_ok:
            movi @a2, 0xe002c00
            t1 = a5
            t1 <<= 30
            a2 |= t1
            t1 = mem64[stack + frame.r6]
            t1 <<= 16
            a2 |= t1
            t0 = o1
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r8] = t0
            t1 = mem64[stack + frame.r8]
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r8] = t0
            t1 = mem64[stack + frame.r8]
            a2 |= t1
            goto .h_ok
        .h_not:
            r0 = 0
            r1 = 0
            goto .h_ret
        .h_ok:
            r1 := a2
            r0 = 1
            goto .h_ret
        .h_unsup:
            r0 = 2
            r1 = 0
            goto .h_ret
        .h_fail:
            r0 = 3
            r1 = 0
        .h_ret:
        end
        ret
    end

enc_vec_modimm:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let insn @ abi.s0, mnem @ abi.s1, nops @ abi.s2, o0 @ abi.s3, o1 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(r6: u64, r7: u64, r8: u64, r9: u64, r10: u64, r11: u64, r12: u64, r14: u64, r15: u64, r24: u64, r26: u64, r27: u64, sp0: u64, sp1: u64, sp2: u64, sp3: u64, sp4: u64, sp5: u64, sp6: u64), align 16
            insn = a0
            mnem = mem64[insn + a64_enc.AI_MNEM]
            nops = mem64[insn + a64_enc.AI_NOPS]
            o0 = insn
            o0 += a64_enc.AI_OPS
            o1 = o0
            o1 += a64_enc.AO_SIZE
            t0 = o1
            t0 += a64_enc.AO_SIZE
            mem64[stack + frame.r24] = t0
            if nops == 2 then
                t0 = mem64[o1 + a64_enc.AO_KIND]
                if t0 == a64_enc.AOP_FIMM then
                    goto .chk_c11_fmov
                end
                goto .chk_c11
            end
        .chk_c11_mod:
            // 3-op: o0=REG(V), o1=IMM, o2=MOD (lsl/msl)
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_KIND]
            a4 = t0
            if a4 ~= a64_enc.AOP_MOD then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_A]
            a4 = t0
            t0 = mem64[stack + frame.r24]
            t0 = mem64[t0 + a64_enc.AO_B]
            a0 = t0
            if a0 == 0 then
                goto .h_unsup
            end
            mem64[stack + frame.sp0] = a4
            invoke expr.eval
            a0 := r0
            t0 = mem64[stack + frame.sp0]
            a4 = t0
            if a3 == 0 then
                goto .h_fail
            end
            if a1 ~= 0 then
                goto .h_unsup
            end
            mem64[stack + frame.r14] = a4
            mem64[stack + frame.r15] = a0
            goto .c11_entry
        .chk_c11_fmov:
            // fmov vD.4h/8h/2s/4s/2d, #fimm8
            a0 = mnem
            addr.near @a1, m_fmov
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
            a5 = mem64[o0 + a64_enc.AO_A]
            if a5 ~= a64_enc.RCLS_V then
                goto .h_unsup
            end
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r6] = t0
            if t0 == a64_enc.ARR_4H then
                goto .c11_fm_ok
            end
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_8H then
                goto .c11_fm_ok
            end
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_2S then
                goto .c11_fm_ok
            end
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_4S then
                goto .c11_fm_ok
            end
            t0 = mem64[stack + frame.r6]
            if t0 ~= a64_enc.ARR_2D then
                goto .h_unsup
            end
        .c11_fm_ok:
            a0 = mem64[o1 + a64_enc.AO_A]
            invoke ieee.encode_fp_imm8
            a0 := r0
            a1 := r1
            if a0 == 0 then
                goto .h_unsup
            end
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r6] = t0
            a4 = a1
            a4 >>= 5
            a4 &= 0x7
            a5 = a1
            a5 &= 31
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_4H then
                goto .c11_fm_h
            end
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_8H then
                goto .c11_fm_h
            end
            t0 = mem64[stack + frame.r6]
            if t0 ~= a64_enc.ARR_2S then
                t0 = 1
                mem64[stack + frame.r26] = t0
            else
                t0 = 0
                mem64[stack + frame.r26] = t0
            end
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_2D then
                t0 = 1
                mem64[stack + frame.r8] = t0
            else
                t0 = 0
                mem64[stack + frame.r8] = t0
            end
            movi @a2, 0xf00f400
            t1 = mem64[stack + frame.r26]
            t1 <<= 30
            a2 |= t1
            t1 = mem64[stack + frame.r8]
            t1 <<= 29
            a2 |= t1
            t1 = a4
            t1 <<= 16
            a2 |= t1
            t1 = a5
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r7] = t0
            t1 = mem64[stack + frame.r7]
            a2 |= t1
            goto .h_ok
        .c11_fm_h:
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_8H then
                t0 = 1
                mem64[stack + frame.r26] = t0
            else
                t0 = 0
                mem64[stack + frame.r26] = t0
            end
            movi @a2, 0xf00fc00
            t1 = mem64[stack + frame.r26]
            t1 <<= 30
            a2 |= t1
            t1 = a4
            t1 <<= 16
            a2 |= t1
            t1 = a5
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r7] = t0
            t1 = mem64[stack + frame.r7]
            a2 |= t1
            goto .h_ok
        .chk_c11:
            t0 = 0
            mem64[stack + frame.r14] = t0
            t0 = 0
            mem64[stack + frame.r15] = t0
        .c11_entry:
            t0 = mem64[stack + frame.r14]
            mem64[stack + frame.sp0] = t0
            t0 = mem64[stack + frame.r15]
            mem64[stack + frame.sp1] = t0
            // Identify mnemonic: x8 = 0(movi), 1(mvni), 2(orr), 3(bic)
            t0 = 0
            mem64[stack + frame.r8] = t0
            a0 = mnem
            addr.near @a1, m_movi
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c11_got_m
            end
            t0 = 1
            mem64[stack + frame.r8] = t0
            a0 = mnem
            addr.near @a1, m_mvni
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c11_got_m
            end
            t0 = 2
            mem64[stack + frame.r8] = t0
            a0 = mnem
            addr.near @a1, m_orr
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c11_got_m
            end
            t0 = 3
            mem64[stack + frame.r8] = t0
            a0 = mnem
            addr.near @a1, m_bic
            invoke sys.streq
            a0 := r0
            if a0 ~= 0 then
                goto .c11_got_m
            end
            // Also allow fmov v.arr, #int (e.g. fmov v0.4s, #1)
            a0 = mnem
            addr.near @a1, m_fmov
            invoke sys.streq
            a0 := r0
            if a0 == 0 then
                goto .h_unsup
            end
            a5 = mem64[o0 + a64_enc.AO_A]
            if a5 ~= a64_enc.RCLS_V then
                goto .h_unsup
            end
            a0 = mem64[o1 + a64_enc.AO_E]
            invoke expr.eval
            a0 := r0
            if a3 == 0 then
                goto .h_fail
            end
            a2 = 0
            if a0 >=s 0 then
                goto .c11_fmi_p
            end
            t0 = a0
            t0 = -t0
            a0 = t0
            a2 = 1
        .c11_fmi_p:
            a1 = 0
            invoke ieee.u64_to_fp_bits
            a0 := r0
            invoke ieee.encode_fp_imm8
            a0 := r0
            a1 := r1
            if a0 == 0 then
                goto .h_unsup
            end
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_C]
            mem64[stack + frame.r6] = t0
            if t0 == a64_enc.ARR_2S then
                goto .c11_fmi_ok
            end
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_4S then
                goto .c11_fmi_ok
            end
            t0 = mem64[stack + frame.r6]
            if t0 ~= a64_enc.ARR_2D then
                goto .h_unsup
            end
        .c11_fmi_ok:
            t0 = mem64[stack + frame.r6]
            if t0 ~= a64_enc.ARR_2S then
                t0 = 1
                mem64[stack + frame.r26] = t0
            else
                t0 = 0
                mem64[stack + frame.r26] = t0
            end
            t0 = mem64[stack + frame.r6]
            if t0 == a64_enc.ARR_2D then
                t0 = 1
                mem64[stack + frame.r8] = t0
            else
                t0 = 0
                mem64[stack + frame.r8] = t0
            end
            a4 = a1
            a4 >>= 5
            a4 &= 0x7
            a5 = a1
            a5 &= 31
            movi @a2, 0xf00f400
            t1 = mem64[stack + frame.r26]
            t1 <<= 30
            a2 |= t1
            t1 = mem64[stack + frame.r8]
            t1 <<= 29
            a2 |= t1
            t1 = a4
            t1 <<= 16
            a2 |= t1
            t1 = a5
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r7] = t0
            t1 = mem64[stack + frame.r7]
            a2 |= t1
            goto .h_ok
        .c11_got_m:
            t0 = mem64[stack + frame.r8]
            mem64[stack + frame.sp6] = t0
            a0 = mem64[o1 + a64_enc.AO_E]
            invoke expr.eval
            a0 := r0
            t0 = mem64[stack + frame.sp6]
            mem64[stack + frame.r8] = t0
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r14] = t0
            t0 = mem64[stack + frame.sp1]
            mem64[stack + frame.r15] = t0
            if a3 == 0 then
                goto .h_fail
            end
            // Check scalar movi dD, #imm64
            a5 = mem64[o0 + a64_enc.AO_A]
            if a5 ~= a64_enc.RCLS_D then
                goto .c11_vec
            end
            t0 = mem64[stack + frame.r8]
            if t0 ~= 0 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r14]
            if t0 ~= 0 then
                goto .h_unsup
            end
            t0 = 0
            mem64[stack + frame.r26] = t0
            goto .c11_64mask
        .c11_vec:
            if a5 ~= a64_enc.RCLS_V then
                goto .h_unsup
            end
            mem64[stack + frame.sp0] = a0
            mem64[stack + frame.sp1] = a1
            t0 = mem64[stack + frame.r8]
            mem64[stack + frame.sp2] = t0
            t0 = mem64[stack + frame.r14]
            mem64[stack + frame.sp3] = t0
            a0 = mem64[o0 + a64_enc.AO_C]
            invoke vec_arr_info
            a0 := r0
            mem64[stack + frame.r26] = a1
            mem64[stack + frame.r27] = a2
            a4 = a0
            t0 = mem64[stack + frame.sp2]
            mem64[stack + frame.r8] = t0
            t0 = mem64[stack + frame.sp3]
            mem64[stack + frame.r14] = t0
            t0 = mem64[stack + frame.sp0]
            a0 = t0
            t0 = mem64[stack + frame.sp1]
            a1 = t0
            if a4 == 0 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r27]
            if t0 ~= 3 then
                goto .c11_bhs
            end
            // 64-bit byte-mask movi vD.2d, #imm64
            t0 = mem64[stack + frame.r8]
            if t0 ~= 0 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r14]
            if t0 ~= 0 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r26]
            if t0 == 0 then
                goto .h_unsup
            end
        .c11_64mask:
            // Allow 64-bit unsigned (hi==0) or signed negative (hi==-1 && bit63==1); reject >= 2^64 or < -2^63
            if a1 == 0 then
                goto .c11_m64_fit
            end
            t1 = -1
            if a1 ~= t1 then
                goto .h_unsup
            end
            t0 = a0
            t0 >>= 63
            t0 &= 1
            if t0 == 0 then
                goto .h_unsup
            end
        .c11_m64_fit:
            // Verify each of 8 bytes of x0 is 0x00 or 0xff, pack into 8-bit imm8 in x9
            t0 = 0
            mem64[stack + frame.r9] = t0
            t0 = 0
            mem64[stack + frame.r10] = t0
        .c11_m64_lp:
            t0 = mem64[stack + frame.r10]
            if t0 >=s 8 then
                goto .c11_m64_ok
            end
            t0 = a0
            t0 &= 0xff
            mem64[stack + frame.r11] = t0
            if t0 == 0 then
                goto .c11_m64_nx
            end
            t0 = mem64[stack + frame.r11]
            if t0 ~= 0xff then
                goto .h_unsup
            end
            t0 = 1
            mem64[stack + frame.r12] = t0
            t1 = mem64[stack + frame.r10]
            if_arch aarch64
                lsl @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shl @t0, cl
                pop rcx
            end
            mem64[stack + frame.r12] = t0
            t0 = mem64[stack + frame.r9]
            t1 = mem64[stack + frame.r12]
            t0 |= t1
            mem64[stack + frame.r9] = t0
        .c11_m64_nx:
            a0 >>= 8
            t0 = mem64[stack + frame.r10]
            t0 += 1
            mem64[stack + frame.r10] = t0
            goto .c11_m64_lp
        .c11_m64_ok:
            a4 = mem64[stack + frame.r9]
            a4 >>= 5
            a4 &= 0x7
            a5 = mem64[stack + frame.r9]
            a5 &= 31
            movi @a2, 0x2f00e400
            t1 = mem64[stack + frame.r26]
            t1 <<= 30
            a2 |= t1
            t1 = a4
            t1 <<= 16
            a2 |= t1
            t1 = a5
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r7] = t0
            t1 = mem64[stack + frame.r7]
            a2 |= t1
            goto .h_ok
        .c11_bhs:
            if a1 ~= 0 then
                goto .h_unsup
            end
            if a0 >u 255 then
                goto .h_unsup
            end
            a4 = a0
            a4 >>= 5
            a4 &= 0x7
            a5 = a0
            a5 &= 31
            // op bit: 0 for movi/orr, 1 for mvni/bic
            t0 = mem64[stack + frame.r8]
            t0 &= 1
            mem64[stack + frame.r9] = t0
            t0 = mem64[stack + frame.r27]
            if t0 == 0 then
                goto .c11_b
            end
            t0 = mem64[stack + frame.r27]
            if t0 == 1 then
                goto .c11_h
            end
            // sz == 2 (2s/4s)
            t0 = mem64[stack + frame.r14]
            if t0 == 0 then
                goto .c11_s_lsl
            end
            t0 = mem64[stack + frame.r14]
            if t0 == a64_enc.AMOD_LSL then
                goto .c11_s_lsl
            end
            t0 = mem64[stack + frame.r14]
            if t0 ~= a64_enc.AMOD_MSL then
                goto .h_unsup
            end
            // msl only valid for movi (0) / mvni (1)
            t0 = mem64[stack + frame.r8]
            if t0 >=s 2 then
                goto .h_unsup
            end
            t0 = 0x0c
            mem64[stack + frame.r6] = t0
            t0 = mem64[stack + frame.r15]
            if t0 == 8 then
                goto .c11_emit
            end
            t0 = 0x0d
            mem64[stack + frame.r6] = t0
            t0 = mem64[stack + frame.r15]
            if t0 == 16 then
                goto .c11_emit
            end
            goto .h_unsup
        .c11_s_lsl:
            // lsl #0/#8/#16/#24 -> cmode = (sh/4) | (orr/bic ? 1 : 0)
            t0 = mem64[stack + frame.r15]
            t0 &= 7
            if t0 ~= 0 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r15]
            if t0 >u 24 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r15]
            t0 >>= 2
            mem64[stack + frame.r6] = t0
            t0 = mem64[stack + frame.r8]
            t0 >>= 1
            mem64[stack + frame.r10] = t0
            t0 = mem64[stack + frame.r6]
            t1 = mem64[stack + frame.r10]
            t0 |= t1
            mem64[stack + frame.r6] = t0
            goto .c11_emit
        .c11_h:
            // sz == 1 (4h/8h): lsl #0 or #8 only
            t0 = mem64[stack + frame.r14]
            if t0 == 0 then
                goto .c11_h_lsl
            end
            t0 = mem64[stack + frame.r14]
            if t0 ~= a64_enc.AMOD_LSL then
                goto .h_unsup
            end
        .c11_h_lsl:
            t0 = mem64[stack + frame.r15]
            t0 &= 7
            if t0 ~= 0 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r15]
            if t0 >u 8 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r15]
            t0 >>= 2
            mem64[stack + frame.r6] = t0
            t0 += 8
            mem64[stack + frame.r6] = t0
            t0 = mem64[stack + frame.r8]
            t0 >>= 1
            mem64[stack + frame.r10] = t0
            t0 = mem64[stack + frame.r6]
            t1 = mem64[stack + frame.r10]
            t0 |= t1
            mem64[stack + frame.r6] = t0
            goto .c11_emit
        .c11_b:
            // sz == 0 (8b/16b): movi only, no shift modifier (Arm ARM C7.2.193)
            t0 = mem64[stack + frame.r8]
            if t0 ~= 0 then
                goto .h_unsup
            end
            t0 = mem64[stack + frame.r14]
            if t0 ~= 0 then
                goto .h_unsup
            end
        .c11_b_ok:
            t0 = 0x0e
            mem64[stack + frame.r6] = t0
        .c11_emit:
            movi @a2, 0xf000400
            t1 = mem64[stack + frame.r26]
            t1 <<= 30
            a2 |= t1
            t1 = mem64[stack + frame.r9]
            t1 <<= 29
            a2 |= t1
            t1 = a4
            t1 <<= 16
            a2 |= t1
            t1 = mem64[stack + frame.r6]
            t1 <<= 12
            a2 |= t1
            t1 = a5
            t1 <<= 5
            a2 |= t1
            t0 = o0
            t0 = mem64[t0 + a64_enc.AO_B]
            mem64[stack + frame.r7] = t0
            t1 = mem64[stack + frame.r7]
            a2 |= t1
            goto .h_ok
        .h_not:
            r0 = 0
            r1 = 0
            goto .h_ret
        .h_ok:
            r1 := a2
            r0 = 1
            goto .h_ret
        .h_unsup:
            r0 = 2
            r1 = 0
            goto .h_ret
        .h_fail:
            r0 = 3
            r1 = 0
        .h_ret:
        end
        ret
    end

// try_encode(abi.arg0=Stmt*, abi.arg1=A64Insn*) -> abi.ret0=handled(1/0), abi.arg1=ok(1/0), abi.arg2=word
try_encode:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let insn @ abi.s0, nops @ abi.s1, o0 @ abi.s2, o1 @ abi.s3, o2 @ abi.s4
        assert_distinct r0, a1
        assert_distinct r0, a2
        assert_distinct a1, a2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            insn = a1
            nops = mem64[insn + a64_enc.AI_NOPS]
            o0 = insn
            o0 += a64_enc.AI_OPS
            o1 = o0
            o1 += a64_enc.AO_SIZE
            o2 = o1
            o2 += a64_enc.AO_SIZE

            // Detect if any operand is FP/SIMD, FIMM, or VLIST
            t0 = 0
            t1 = o0
            while t0 <s nops do
                a0 = mem64[t1 + a64_enc.AO_KIND]
                if a0 == a64_enc.AOP_FIMM then
                    goto .te_is_fp
                end
                if a0 == a64_enc.AOP_VLIST then
                    goto .te_is_fp
                end
                if a0 == a64_enc.AOP_REG then
                    a0 = mem64[t1 + a64_enc.AO_A]
                    if a0 >=s a64_enc.RCLS_B then
                        goto .te_is_fp
                    end
                end
                t1 += a64_enc.AO_SIZE
                t0 += 1
            end
            r0 = 0
            a1 = 1
            a2 = 0
            goto .te_ret

        .te_is_fp:
            a0 = insn
            invoke enc_ldst_fp
            if r0 ~= 0 then
                goto .te_res
            end
            a0 = insn
            invoke enc_scalar_fp3
            if r0 ~= 0 then
                goto .te_res
            end
            a0 = insn
            invoke enc_scalar_fp2
            if r0 ~= 0 then
                goto .te_res
            end

            // Section C dispatch
            if nops == 2 then
                a0 = insn
                invoke enc_vec_2op
                if r0 ~= 0 then
                    goto .te_res
                end
                a0 = insn
                invoke enc_vec_modimm
                goto .te_res
            end
            if nops == 3 then
                t0 = mem64[o0 + a64_enc.AO_KIND]
                if t0 ~= a64_enc.AOP_REG then
                    a0 = insn
                    invoke enc_vec_4op
                    goto .te_res
                end
                t0 = mem64[o1 + a64_enc.AO_KIND]
                if t0 == a64_enc.AOP_IMM then
                    a0 = insn
                    invoke enc_vec_modimm
                    goto .te_res
                end
                if t0 ~= a64_enc.AOP_REG then
                    a0 = insn
                    invoke enc_vec_4op
                    goto .te_res
                end
                t0 = mem64[o2 + a64_enc.AO_KIND]
                if t0 ~= a64_enc.AOP_REG then
                    a0 = insn
                    invoke enc_vec_shift_cmp
                    goto .te_res
                end
                t0 = mem64[o0 + a64_enc.AO_A]
                if t0 == a64_enc.RCLS_V then
                    t0 = mem64[o1 + a64_enc.AO_A]
                    if t0 ~= a64_enc.RCLS_V then
                        goto .te_unsup
                    end
                    t0 = mem64[o2 + a64_enc.AO_A]
                    if t0 ~= a64_enc.RCLS_V then
                        goto .te_unsup
                    end
                    t0 = mem64[o2 + a64_enc.AO_D]
                    if t0 ~= 0 then
                        a0 = insn
                        invoke enc_vec_elem
                        goto .te_res
                    end
                end
                a0 = insn
                invoke enc_vec_3same
                goto .te_res
            end
            a0 = insn
            invoke enc_vec_4op

        .te_res:
            if r0 == 1 then
                a2 := r1
                r0 = 1
                a1 = 1
                goto .te_ret
            end
            if r0 == 3 then
                r0 = 1
                a1 = 0
                a2 = 0
                goto .te_ret
            end
        .te_unsup:
            a0 = mem64[insn + a64_enc.AI_FILE]
            a1 = mem64[insn + a64_enc.AI_LINE]
            addr.near @a2, _m_unsup
            invoke sys.diag_err
            r0 = 1
            a1 = 0
            a2 = 0
        .te_ret:
        end
        ret
    end
_m_unsup: byte "unknown or unsupported AArch64 FP/NEON instruction/operand form", 0


// ============================================================
// SECTION 3: FP & NEON Disassembler
// ============================================================
align 4
// out_freg(abi.arg0=ch('b'|'h'|'s'|'d'|'q'), abi.arg1=rnum)
out_freg:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1
        let rn @ abi.s0
        frame save abi.lr, abi.s0, align 16
            rn = a1
            rn &= 31
            invoke sys.out_push_byte
            a0 = rn
            invoke sys.out_dec
        end
        ret
    end

// out_vreg(abi.arg0=rnum, abi.arg1=Q, abi.arg2=sz) -> "v<r>.<arr>"
out_vreg:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let t0 @ abi.t0, t1 @ abi.t1
        let rn @ abi.s0, qv @ abi.s1, sz @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            rn = a0
            rn &= 31
            qv = a1
            qv &= 1
            sz = a2
            sz &= 3
            a0:32 = 'v'
            invoke sys.out_push_byte
            a0 = rn
            invoke sys.out_dec
            a0:32 = '.'
            invoke sys.out_push_byte
            t0 = qv
            t0 <<= 2
            t0 |= sz
            addr.near @t1, t_arr_names
            a0 = mem64[t1 + t0 * 8]
            invoke sys.out_cstr
        end
        ret
    end

// out_vlane(abi.arg0=rnum, abi.arg1=lsz(0..3), abi.arg2=lidx) -> "v<r>.<c>[<idx>]"
out_vlane:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let t0 @ abi.t0
        let rn @ abi.s0, lsz @ abi.s1, lidx @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            rn = a0
            rn &= 31
            lsz = a1
            lsz &= 3
            lidx = a2
            a0:32 = 'v'
            invoke sys.out_push_byte
            a0 = rn
            invoke sys.out_dec
            a0:32 = '.'
            invoke sys.out_push_byte
            addr.near @t0, _lc_chars
            a0:32 = mem8[t0 + lsz]
            invoke sys.out_push_byte
            a0:32 = '['
            invoke sys.out_push_byte
            a0 = lidx
            invoke sys.out_dec
            a0:32 = ']'
            invoke sys.out_push_byte
        end
        ret
    end
_lc_chars: byte "bhsd"

align 4
// out_vlist(abi.arg0=first, abi.arg1=cnt, abi.arg2=Q, abi.arg3=sz) -> "{v0.16b, ...}"
out_vlist:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let first @ abi.s0, cnt @ abi.s1, qv @ abi.s2, sz @ abi.s3, idx @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            first = a0
            cnt = a1
            qv = a2
            sz = a3
            a0:32 = '{'
            invoke sys.out_push_byte
            idx = 0
            while idx <s cnt do
                if idx ~= 0 then
                    invoke a64_dis.out_comma
                end
                a0 = first
                a0 += idx
                a0 &= 31
                a1 = qv
                a2 = sz
                invoke out_vreg
                idx += 1
            end
            a0:32 = '}'
            invoke sys.out_push_byte
        end
        ret
    end

// out_v3(abi.arg0=mnem, abi.arg1=rd, abi.arg2=rn, abi.arg3=rm, abi.arg4=Q, abi.arg5=sz)
out_v3:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rd @ abi.s0, rn @ abi.s1, rm @ abi.s2, qv @ abi.s3, sz @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            rd = a1
            rn = a2
            rm = a3
            qv = a4
            sz = a5
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = rd
            a1 = qv
            a2 = sz
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rn
            a1 = qv
            a2 = sz
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rm
            a1 = qv
            a2 = sz
            invoke out_vreg
        end
        ret
    end

// out_v2(abi.arg0=mnem, abi.arg1=rd, abi.arg2=rn, abi.arg3=Q, abi.arg4=sz)
out_v2:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let rd @ abi.s0, rn @ abi.s1, qv @ abi.s2, sz @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            rd = a1
            rn = a2
            qv = a3
            sz = a4
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = rd
            a1 = qv
            a2 = sz
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rn
            a1 = qv
            a2 = sz
            invoke out_vreg
        end
        ret
    end

disasm_ldst_fp:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let iw @ abi.s0, pc @ abi.s1, rd @ abi.s2, rn @ abi.s3, rm @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(r6: u64, r7: u64, r8: u64, r9: u64, r10: u64, r11: u64, r24: u64, r25: u64, r26: u64, r27: u64, sp0: u64, sp1: u64, sp2: u64), align 16
            iw:32 = a0:32
            pc = a1
            rd = iw
            rd &= 31
            rn = iw
            rn >>= 5
            rn &= 31
            rm = iw
            rm >>= 16
            rm &= 31
            t0 = iw
            t0 >>= 10
            t0 &= 31
            mem64[stack + frame.r24] = t0
            // 1. FP/SIMD Load literal: (w & 0x3F000000) == 0x1C000000
            movi @a4, 0x3f000000
            a5 = iw
            a5 &= a4
            movi @t0, 0x1c000000
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d2
            end
            t0 = iw
            t0 >>= 30
            mem64[stack + frame.r25] = t0
            if t0 >=s 3 then
                goto .d2
            end
            addr.near @a0, m_ldr
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            addr.near @a4, _sdq_ch
            t0 = a4
            t1 = mem64[stack + frame.r25]
            t0 = mem8[t0 + t1]
            a0:32 = t0:32
            a1 = rd
            invoke out_freg
            invoke a64_dis.out_comma
            a0 = iw
            a0 >>= 5
            a0 &= 0x7ffff
            a1 = 19
            invoke a64_dis.sign_ext
            a0 := r0
            t0 = pc
            t1 = a0
            t1 <<= 2
            t0 += t1
            a0 = t0
            invoke sys.out_hex
            goto .h_yes
            // 2. FP/SIMD Pair load/store: (w & 0x3E000000) == 0x2C000000
        .d2:
            movi @a4, 0x3e000000
            a5 = iw
            a5 &= a4
            movi @t0, 0x2c000000
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d3
            end
            t0 = iw
            t0 >>= 30
            mem64[stack + frame.r25] = t0
            if t0 >=s 3 then
                goto .d3
            end
            t0 = iw
            t0 >>= 23
            t0 &= 0x3
            mem64[stack + frame.r26] = t0
            t0 = iw
            t0 >>= 22
            t0 &= 0x1
            mem64[stack + frame.r27] = t0
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                goto .d2_p
            end
            addr.near @a0, m_stnp
            addr.near @a1, m_ldnp
            t0 = mem64[stack + frame.r27]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            goto .d2_m
        .d2_p:
            addr.near @a0, m_stp
            addr.near @a1, m_ldp
            t0 = mem64[stack + frame.r27]
            if t0 ~= 0 then
                a0 = a1
            else
            end
        .d2_m:
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            addr.near @a4, _sdq_ch
            t0 = a4
            t1 = mem64[stack + frame.r25]
            t0 = mem8[t0 + t1]
            t0:32 = t0:32
            mem64[stack + frame.r27] = t0
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rd
            invoke out_freg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.r27]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = mem64[stack + frame.r24]
            invoke out_freg
            invoke a64_dis.out_comma
            a0:32 = '['
            invoke sys.out_push_byte
            a0 = rn
            a1 = 1
            a2 = 1
            invoke a64_dis.out_reg
            a0 = iw
            a0 >>= 15
            a0 &= 0x7f
            a1 = 7
            invoke a64_dis.sign_ext
            a0 := r0
            a4 = mem64[stack + frame.r25]
            a4 += 2
            t0 = a0
            t1 = a4
            if_arch aarch64
                lsl @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shl @t0, cl
                pop rcx
            end
            mem64[stack + frame.r25] = t0
            t0 = mem64[stack + frame.r26]
            if t0 == 1 then
                goto .d2_post
            end
            t0 = mem64[stack + frame.r26]
            if t0 == 3 then
                goto .d2_emit_off
            end
            t0 = mem64[stack + frame.r25]
            if t0 == 0 then
                goto .d2_rb
            end
        .d2_emit_off:
            invoke a64_dis.out_comma
            a0 = mem64[stack + frame.r25]
            invoke sys.out_dec
        .d2_rb:
            a0:32 = ']'
            invoke sys.out_push_byte
            t0 = mem64[stack + frame.r26]
            if t0 ~= 3 then
                goto .h_yes
            end
            a0:32 = '!'
            invoke sys.out_push_byte
            goto .h_yes
        .d2_post:
            a0:32 = ']'
            invoke sys.out_push_byte
            invoke a64_dis.out_comma
            a0 = mem64[stack + frame.r25]
            invoke sys.out_dec
            goto .h_yes
            // 3. FP/SIMD Single-register Load/Store: (w & 0x3E000000) == 0x3C000000
        .d3:
            movi @t0, 0x3c000000
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d4
            end
            t0 = iw
            t0 >>= 30
            mem64[stack + frame.r25] = t0
            t0 = iw
            t0 >>= 22
            t0 &= 0x3
            mem64[stack + frame.r26] = t0
            if t0 <s 2 then
                goto .d3_ok
            end
            t0 = mem64[stack + frame.r25]
            if t0 ~= 0 then
                goto .d4
            end
            t0 = 4
            mem64[stack + frame.r25] = t0
        .d3_ok:
            t0 = mem64[stack + frame.r26]
            t0 &= 1
            mem64[stack + frame.r26] = t0
            addr.near @a4, _bhsdq_ch
            t0 = a4
            t1 = mem64[stack + frame.r25]
            t0 = mem8[t0 + t1]
            t0:32 = t0:32
            mem64[stack + frame.r27] = t0
            t0 = iw
            t0 &= 0x1000000
            if t0 ~= 0 then
                goto .d3_uoff
            end
            // Reg offset: (w & 0x00200C00) == 0x00200800
            movi @a4, 0x200c00
            a5 = iw
            a5 &= a4
            movi @t0, 0x200800
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 == t1 then
                goto .d3_reg
            end
            // Unscaled / pre / post: bit 21 == 0
            t0 = iw
            t0 &= 0x200000
            if t0 ~= 0 then
                goto .d4
            end
            a4 = iw
            a4 >>= 10
            a4 &= 0x3
            if a4 == 2 then
                goto .d4
            end
            mem64[stack + frame.sp0] = a4
            if a4 ~= 0 then
                goto .d3_pp_m
            end
            addr.near @a0, m_stur
            addr.near @a1, m_ldur
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            goto .d3_pm_go
        .d3_pp_m:
            addr.near @a0, m_str
            addr.near @a1, m_ldr
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                a0 = a1
            else
            end
        .d3_pm_go:
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            t0 = mem64[stack + frame.r27]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rd
            invoke out_freg
            invoke a64_dis.out_comma
            a0:32 = '['
            invoke sys.out_push_byte
            a0 = rn
            a1 = 1
            a2 = 1
            invoke a64_dis.out_reg
            a0 = iw
            a0 >>= 12
            a0 &= 0x1ff
            a1 = 9
            invoke a64_dis.sign_ext
            a0 := r0
            mem64[stack + frame.r25] = a0
            t0 = mem64[stack + frame.sp0]
            a4 = t0
            if a4 == 1 then
                goto .d3_post
            end
            if a4 == 0 then
                goto .d3_unsc_off
            end
            invoke a64_dis.out_comma
            a0 = mem64[stack + frame.r25]
            invoke sys.out_dec
            a0:32 = ']'
            invoke sys.out_push_byte
            a0:32 = '!'
            invoke sys.out_push_byte
            goto .h_yes
        .d3_unsc_off:
            t0 = mem64[stack + frame.r25]
            if t0 == 0 then
                goto .d3_rb
            end
            invoke a64_dis.out_comma
            a0 = mem64[stack + frame.r25]
            invoke sys.out_dec
        .d3_rb:
            a0:32 = ']'
            invoke sys.out_push_byte
            goto .h_yes
        .d3_post:
            a0:32 = ']'
            invoke sys.out_push_byte
            invoke a64_dis.out_comma
            a0 = mem64[stack + frame.r25]
            invoke sys.out_dec
            goto .h_yes
        .d3_uoff:
            addr.near @a0, m_str
            addr.near @a1, m_ldr
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            t0 = mem64[stack + frame.r27]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rd
            invoke out_freg
            invoke a64_dis.out_comma
            a0:32 = '['
            invoke sys.out_push_byte
            a0 = rn
            a1 = 1
            a2 = 1
            invoke a64_dis.out_reg
            a4 = iw
            a4 >>= 10
            a4 &= 0xfff
            t0 = a4
            t1 = mem64[stack + frame.r25]
            if_arch aarch64
                lsl @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shl @t0, cl
                pop rcx
            end
            a4 = t0
            if a4 == 0 then
                goto .d3_rb
            end
            mem64[stack + frame.sp0] = a4
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.sp0]
            a0 = t0
            invoke sys.out_hex
            goto .d3_rb
        .d3_reg:
            // ARMv8 register-offset option ([15:13]) must be 010(uxtw), 011(lsl), 110(sxtw), or 111(sxtx)
            a4 = iw
            a4 >>= 13
            a4 &= 0x7
            a5 = a4
            a5 &= 3
            if a5 <u 2 then
                goto .d4
            end
            addr.near @a0, m_str
            addr.near @a1, m_ldr
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            t0 = mem64[stack + frame.r27]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rd
            invoke out_freg
            invoke a64_dis.out_comma
            a0:32 = '['
            invoke sys.out_push_byte
            a0 = rn
            a1 = 1
            a2 = 1
            invoke a64_dis.out_reg
            invoke a64_dis.out_comma
            t0 = iw
            t0 >>= 13
            t0 &= 0x7
            mem64[stack + frame.r26] = t0
            a0 = rm
            a1 = 0
            t0 = mem64[stack + frame.r26]
            if t0 == 3 then
                goto .d3_r64
            end
            t0 = mem64[stack + frame.r26]
            if t0 ~= 7 then
                goto .d3_rgo
            end
        .d3_r64:
            a1 = 1
        .d3_rgo:
            a2 = 0
            invoke a64_dis.out_reg
            t0 = iw
            t0 >>= 12
            t0 &= 0x1
            mem64[stack + frame.r27] = t0
            t0 = mem64[stack + frame.r26]
            if t0 ~= 3 then
                goto .d3_rext
            end
            t0 = mem64[stack + frame.r27]
            if t0 == 0 then
                goto .d3_rb
            end
            addr.near @a0, a64_dis.t_s_lsl_sp
            invoke sys.out_cstr
            a0 = mem64[stack + frame.r25]
            invoke sys.out_dec
            goto .d3_rb
        .d3_rext:
            invoke a64_dis.out_comma
            addr.near @a4, a64_dis.t_ext_names
            t0 = a4
            t1 = mem64[stack + frame.r26]
            t0 = mem64[t0 + t1 * 8]
            a0 = t0
            invoke sys.out_cstr
            t0 = mem64[stack + frame.r27]
            if t0 == 0 then
                goto .d3_rb
            end
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = mem64[stack + frame.r25]
            invoke sys.out_dec
            goto .d3_rb
            // 4. Structure ld1..4 / st1..4 (multiple): (w & 0xBF200000) == 0x0C000000
        .d4:
            movi @a4, 0xbf200000
            a5 = iw
            a5 &= a4
            movi @t0, 0xc000000
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d4_0d
            end
            t0 = iw
            t0 &= 0x800000
            if t0 ~= 0 then
                goto .d4_op
            end
            if rm ~= 0 then
                goto .h_no
            end
        .d4_op:
            t0 = iw
            t0 >>= 30
            t0 &= 0x1
            mem64[stack + frame.r26] = t0
            t0 = iw
            t0 >>= 10
            t0 &= 0x3
            mem64[stack + frame.r27] = t0
            a4 = iw
            a4 >>= 12
            a4 &= 0xf
            // Check ld1/st1 (op4 in 7,a,6,2) vs ld2/st2 (8), ld3/st3 (4), ld4/st4 (0)
            t0 = 1
            mem64[stack + frame.r25] = t0
            t0 = 0
            mem64[stack + frame.r7] = t0
            if a4 == 0x7 then
                goto .d4_cnt
            end
            t0 = 2
            mem64[stack + frame.r25] = t0
            if a4 == 0xa then
                goto .d4_cnt
            end
            t0 = 3
            mem64[stack + frame.r25] = t0
            if a4 == 0x6 then
                goto .d4_cnt
            end
            t0 = 4
            mem64[stack + frame.r25] = t0
            if a4 == 0x2 then
                goto .d4_cnt
            end
            t0 = 2
            mem64[stack + frame.r25] = t0
            t0 = 1
            mem64[stack + frame.r7] = t0
            if a4 == 0x8 then
                goto .d4_chk1d
            end
            t0 = 3
            mem64[stack + frame.r25] = t0
            t0 = 2
            mem64[stack + frame.r7] = t0
            if a4 == 0x4 then
                goto .d4_chk1d
            end
            t0 = 4
            mem64[stack + frame.r25] = t0
            t0 = 3
            mem64[stack + frame.r7] = t0
            if a4 ~= 0 then
                goto .h_no
            end
        .d4_chk1d:
            t0 = mem64[stack + frame.r27]
            if t0 ~= 3 then
                goto .d4_cnt
            end
            t0 = mem64[stack + frame.r26]
            if t0 == 0 then
                goto .h_no
            end
        .d4_cnt:
            addr.near @a4, _d4_st_names
            addr.near @a5, _d4_ld_names
            t0 = iw
            t0 &= 1 << 22
            if t0 ~= 0 then
                a4 = a5
            else
            end
            t0 = a4
            t1 = mem64[stack + frame.r7]
            t0 = mem64[t0 + t1 * 8]
            a0 = t0
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = rd
            a1 = mem64[stack + frame.r25]
            a2 = mem64[stack + frame.r26]
            a3 = mem64[stack + frame.r27]
            invoke out_vlist
            invoke a64_dis.out_comma
            a0:32 = '['
            invoke sys.out_push_byte
            a0 = rn
            a1 = 1
            a2 = 1
            invoke a64_dis.out_reg
            a0:32 = ']'
            invoke sys.out_push_byte
            t0 = iw
            t0 &= 0x800000
            if t0 == 0 then
                goto .h_yes
            end
            invoke a64_dis.out_comma
            if rm ~= 31 then
                goto .d4_preg
            end
            a4 = 8
            a5 = 16
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                a4 = a5
            else
            end
            a0 = mem64[stack + frame.r25]
            a0 *= a4
            invoke sys.out_dec
            goto .h_yes
        .d4_preg:
            a0 = rm
            a1 = 1
            a2 = 0
            invoke a64_dis.out_reg
            goto .h_yes
            // 4b. Structure replicate (ld1r..4r) & single-lane (ld1..4/st1..4): (w & 0xBF000000) == 0x0D000000
        .d4_0d:
            movi @a4, 0xbf000000
            a5 = iw
            a5 &= a4
            movi @t0, 0xd000000
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .h_no
            end
            t0 = iw
            t0 &= 0x800000
            if t0 ~= 0 then
                goto .d4_0d_op
            end
            if rm ~= 0 then
                goto .h_no
            end
        .d4_0d_op:
            t0 = iw
            t0 >>= 30
            t0 &= 0x1
            mem64[stack + frame.r26] = t0
            a4 = iw
            a4 >>= 21
            a4 &= 0x1
            a5 = iw
            a5 >>= 13
            a5 &= 0x1
            t0 = a4
            t1 = a5
            t1 <<= 1
            t0 |= t1
            mem64[stack + frame.r7] = t0
            t0 += 1
            mem64[stack + frame.r25] = t0
            t0 = iw
            t0 >>= 14
            t0 &= 0x3
            mem64[stack + frame.r8] = t0
            t0 = iw
            t0 >>= 12
            t0 &= 0x1
            mem64[stack + frame.r9] = t0
            t0 = iw
            t0 >>= 10
            t0 &= 0x3
            mem64[stack + frame.r27] = t0
            t0 = mem64[stack + frame.r8]
            if t0 ~= 3 then
                goto .d4_0d_lane
            end
            // Replicate: ld1r..ld4r (requires L==1 and S==0)
            t0 = iw
            t0 &= 0x400000
            if t0 == 0 then
                goto .h_no
            end
            t0 = mem64[stack + frame.r9]
            if t0 ~= 0 then
                goto .h_no
            end
            addr.near @a4, _d4_ldr_names
            t0 = a4
            t1 = mem64[stack + frame.r7]
            t0 = mem64[t0 + t1 * 8]
            a0 = t0
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = rd
            a1 = mem64[stack + frame.r25]
            a2 = mem64[stack + frame.r26]
            a3 = mem64[stack + frame.r27]
            invoke out_vlist
            t0 = mem64[stack + frame.r25]
            t1 = mem64[stack + frame.r27]
            if_arch aarch64
                lsl @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shl @t0, cl
                pop rcx
            end
            mem64[stack + frame.r26] = t0
            goto .d4_0d_mem
        .d4_0d_lane:
            // Single-lane: decode lsz(x10) and idx(x11)
            t0 = mem64[stack + frame.r8]
            if t0 == 0 then
                goto .d4_lb
            end
            t0 = mem64[stack + frame.r8]
            if t0 == 1 then
                goto .d4_lh
            end
            // op21 == 2: size==0 -> .s, size==1 && S==0 -> .d
            t0 = mem64[stack + frame.r27]
            if t0 == 0 then
                goto .d4_ls
            end
            t0 = mem64[stack + frame.r27]
            if t0 ~= 1 then
                goto .h_no
            end
            t0 = mem64[stack + frame.r9]
            if t0 ~= 0 then
                goto .h_no
            end
            t0 = 3
            mem64[stack + frame.r10] = t0
            t0 = mem64[stack + frame.r26]
            mem64[stack + frame.r11] = t0
            goto .d4_l_emit
        .d4_lb:
            t0 = 0
            mem64[stack + frame.r10] = t0
            t0 = mem64[stack + frame.r27]
            t1 = mem64[stack + frame.r9]
            t1 <<= 2
            t0 |= t1
            mem64[stack + frame.r11] = t0
            t1 = mem64[stack + frame.r26]
            t1 <<= 3
            t0 |= t1
            mem64[stack + frame.r11] = t0
            goto .d4_l_emit
        .d4_lh:
            t0 = mem64[stack + frame.r27]
            t0 &= 0x1
            if t0 ~= 0 then
                goto .h_no
            end
            t0 = 1
            mem64[stack + frame.r10] = t0
            t0 = mem64[stack + frame.r27]
            t0 >>= 1
            mem64[stack + frame.r11] = t0
            t1 = mem64[stack + frame.r9]
            t1 <<= 1
            t0 |= t1
            mem64[stack + frame.r11] = t0
            t1 = mem64[stack + frame.r26]
            t1 <<= 2
            t0 |= t1
            mem64[stack + frame.r11] = t0
            goto .d4_l_emit
        .d4_ls:
            t0 = 2
            mem64[stack + frame.r10] = t0
            t0 = mem64[stack + frame.r9]
            t1 = mem64[stack + frame.r26]
            t1 <<= 1
            t0 |= t1
            mem64[stack + frame.r11] = t0
        .d4_l_emit:
            t0 = mem64[stack + frame.r10]
            mem64[stack + frame.sp0] = t0
            t0 = mem64[stack + frame.r11]
            mem64[stack + frame.sp1] = t0
            addr.near @a4, _d4_st_names
            addr.near @a5, _d4_ld_names
            t0 = iw
            t0 &= 1 << 22
            if t0 ~= 0 then
                a4 = a5
            else
            end
            t0 = a4
            t1 = mem64[stack + frame.r7]
            t0 = mem64[t0 + t1 * 8]
            a0 = t0
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0:32 = '{'
            invoke sys.out_push_byte
            t0 = 0
            mem64[stack + frame.r27] = t0
        .d4_llp:
            t0 = mem64[stack + frame.r27]
            t1 = mem64[stack + frame.r25]
            if t0 >=s t1 then
                goto .d4_lend
            end
            t0 = mem64[stack + frame.r27]
            if t0 == 0 then
                goto .d4_lreg
            end
            invoke a64_dis.out_comma
        .d4_lreg:
            a0:32 = 'v'
            invoke sys.out_push_byte
            a0 = rd
            t1 = mem64[stack + frame.r27]
            a0 += t1
            a0 &= 31
            invoke sys.out_dec
            a0:32 = '.'
            invoke sys.out_push_byte
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r10] = t0
            addr.near @a4, _bhsdq_ch
            t0 = a4
            t1 = mem64[stack + frame.r10]
            t0 = mem8[t0 + t1]
            a0:32 = t0:32
            invoke sys.out_push_byte
            t0 = mem64[stack + frame.r27]
            t0 += 1
            mem64[stack + frame.r27] = t0
            goto .d4_llp
        .d4_lend:
            a0:32 = '}'
            invoke sys.out_push_byte
            a0:32 = '['
            invoke sys.out_push_byte
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r10] = t0
            t0 = mem64[stack + frame.sp1]
            a0 = t0
            t0 = mem64[stack + frame.r25]
            t1 = mem64[stack + frame.r10]
            if_arch aarch64
                lsl @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shl @t0, cl
                pop rcx
            end
            mem64[stack + frame.r26] = t0
            invoke sys.out_dec
            a0:32 = ']'
            invoke sys.out_push_byte
        .d4_0d_mem:
            invoke a64_dis.out_comma
            a0:32 = '['
            invoke sys.out_push_byte
            a0 = rn
            a1 = 1
            a2 = 1
            invoke a64_dis.out_reg
            a0:32 = ']'
            invoke sys.out_push_byte
            t0 = iw
            t0 &= 0x800000
            if t0 == 0 then
                goto .h_yes
            end
            invoke a64_dis.out_comma
            if rm ~= 31 then
                goto .d4_preg
            end
            a0 = mem64[stack + frame.r26]
            invoke sys.out_dec
            goto .h_yes
        .h_no:
            r0 = 0
            goto .h_ret
        .h_yes:
            r0 = 1
        .h_ret:
        end
        ret
    end

disasm_scalar_fp:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let iw @ abi.s0, rd @ abi.s1, rn @ abi.s2, rm @ abi.s3, ra @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(r6: u64, r7: u64, r8: u64, r9: u64, r25: u64, r26: u64, r27: u64, sp0: u64, sp1: u64, sp2: u64), align 16
            iw:32 = a0:32
            rd = iw
            rd &= 31
            rn = iw
            rn >>= 5
            rn &= 31
            rm = iw
            rm >>= 16
            rm &= 31
            ra = iw
            ra >>= 10
            ra &= 31
            // 5. Scalar FP 3-source FMA: (w & 0xFF000000) == 0x1F000000
        .d5:
            movi @a4, 0xff000000
            a5 = iw
            a5 &= a4
            movi @t0, 0x1f000000
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d6
            end
            t0 = iw
            t0 >>= 22
            t0 &= 0x3
            mem64[stack + frame.r25] = t0
            if t0 == 2 then
                goto .d6
            end
            addr.near @a4, _sdh_ch
            t0 = a4
            t1 = mem64[stack + frame.r25]
            t0 = mem8[t0 + t1]
            t0:32 = t0:32
            mem64[stack + frame.r26] = t0
            a5 = iw
            a5 >>= 21
            a5 &= 0x1
            t0 = iw
            t0 >>= 15
            t0 &= 0x1
            mem64[stack + frame.r6] = t0
            t1 = a5
            t1 <<= 1
            t0 |= t1
            a5 = t0
            addr.near @a4, _fma_names
            t0 = a4
            t0 = mem64[t0 + a5 * 8]
            a0 = t0
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            t0 = mem64[stack + frame.r26]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rd
            invoke out_freg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.r26]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rn
            invoke out_freg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.r26]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rm
            invoke out_freg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.r26]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = ra
            invoke out_freg
            goto .h_yes
            // 6a. Fixed-point GP conversions: (w & 0x7F200000) == 0x1E000000
        .d6:
            movi @a4, 0x7f200000
            a5 = iw
            a5 &= a4
            movi @t0, 0x1e000000
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d6_top
            end
            t0 = iw
            t0 >>= 22
            t0 &= 0x3
            mem64[stack + frame.r25] = t0
            if t0 == 2 then
                goto .h_no
            end
            addr.near @a4, _sdh_ch
            t0 = a4
            t1 = mem64[stack + frame.r25]
            t0 = mem8[t0 + t1]
            t0:32 = t0:32
            mem64[stack + frame.r26] = t0
            t0 = iw
            t0 >>= 31
            mem64[stack + frame.r27] = t0
            t0 = iw
            t0 >>= 10
            t0 &= 0x3f
            mem64[stack + frame.r7] = t0
            t0 = mem64[stack + frame.r27]
            if t0 ~= 0 then
                goto .d6f_sc_ok
            end
            t0 = mem64[stack + frame.r7]
            t0 &= 0x20
            if t0 == 0 then
                goto .h_no
            end
        .d6f_sc_ok:
            t0 = 64
            mem64[stack + frame.r8] = t0
            t1 = mem64[stack + frame.r7]
            t0 -= t1
            mem64[stack + frame.r8] = t0
            t0 = iw
            t0 >>= 16
            t0 &= 0x1f
            mem64[stack + frame.r9] = t0
            if t0 == 2 then
                goto .d6f_scvtf
            end
            t0 = mem64[stack + frame.r9]
            if t0 == 3 then
                goto .d6f_ucvtf
            end
            t0 = mem64[stack + frame.r9]
            if t0 == 0x18 then
                goto .d6f_fcvtzs
            end
            t0 = mem64[stack + frame.r9]
            if t0 ~= 0x19 then
                goto .h_no
            end
            addr.near @a0, m_fcvtzu
            goto .d6f_f2i
        .d6f_fcvtzs:
            addr.near @a0, m_fcvtzs
        .d6f_f2i:
            t0 = mem64[stack + frame.r8]
            mem64[stack + frame.sp0] = t0
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = rd
            a1 = mem64[stack + frame.r27]
            a2 = 0
            invoke a64_dis.out_reg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.r26]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rn
            invoke out_freg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.sp0]
            a0 = t0
            invoke sys.out_dec
            goto .h_yes
        .d6f_scvtf:
            addr.near @a0, m_scvtf
            goto .d6f_i2f
        .d6f_ucvtf:
            addr.near @a0, m_ucvtf
        .d6f_i2f:
            t0 = mem64[stack + frame.r8]
            mem64[stack + frame.sp0] = t0
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            t0 = mem64[stack + frame.r26]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rd
            invoke out_freg
            invoke a64_dis.out_comma
            a0 = rn
            a1 = mem64[stack + frame.r27]
            a2 = 0
            invoke a64_dis.out_reg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.sp0]
            a0 = t0
            invoke sys.out_dec
            goto .h_yes
            // 6b. Top-half fmov x <-> v.d[1]: (w & 0xFFFEFC00) == 0x9EAE0000
        .d6_top:
            movi @a4, 0xfffefc00
            a5 = iw
            a5 &= a4
            movi @t0, 0x9eae0000
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d6_main
            end
            addr.near @a0, m_fmov
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            t0 = iw
            t0 &= 0x10000
            if t0 ~= 0 then
                goto .d6_top_to_v
            end
            a0 = rd
            a1 = 1
            a2 = 0
            invoke a64_dis.out_reg
            invoke a64_dis.out_comma
            a0 = rn
            a1 = 3
            a2 = 1
            invoke out_vlane
            goto .h_yes
        .d6_top_to_v:
            a0 = rd
            a1 = 3
            a2 = 1
            invoke out_vlane
            invoke a64_dis.out_comma
            a0 = rn
            a1 = 1
            a2 = 0
            invoke a64_dis.out_reg
            goto .h_yes
            // 6. Scalar FP 2-src, 1-src, cmp, ccmp, csel, imm8, GP<->FP: (w & 0x7F200000) == 0x1E200000
        .d6_main:
            movi @a4, 0x7f200000
            a5 = iw
            a5 &= a4
            movi @t0, 0x1e200000
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .h_no
            end
            t0 = iw
            t0 >>= 22
            t0 &= 0x3
            mem64[stack + frame.r25] = t0
            t0 = iw
            t0 >>= 31
            mem64[stack + frame.r27] = t0
            t0 = mem64[stack + frame.r25]
            if t0 == 2 then
                goto .h_no
            end
            addr.near @a4, _sdh_ch
            t0 = a4
            t1 = mem64[stack + frame.r25]
            t0 = mem8[t0 + t1]
            t0:32 = t0:32
            mem64[stack + frame.r26] = t0
            t0 = mem64[stack + frame.r27]
            if t0 ~= 0 then
                goto .d6_gp
            end
            // 2-src arithmetic: (w & 0x00200C00) == 0x00200800
            movi @a4, 0x200c00
            a5 = iw
            a5 &= a4
            movi @t0, 0x200800
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d6_csel
            end
            t0 = iw
            t0 >>= 12
            t0 &= 0xf
            mem64[stack + frame.r7] = t0
            if t0 >=s 9 then
                goto .d6_csel
            end
            addr.near @a4, t_sf2_names
            t0 = a4
            t1 = mem64[stack + frame.r7]
            t0 = mem64[t0 + t1 * 8]
            a0 = t0
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            t0 = mem64[stack + frame.r26]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rd
            invoke out_freg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.r26]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rn
            invoke out_freg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.r26]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rm
            invoke out_freg
            goto .h_yes
        .d6_csel:
            movi @t0, 0x200c00
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d6_ccmp
            end
            addr.near @a0, m_fcsel
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            t0 = mem64[stack + frame.r26]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rd
            invoke out_freg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.r26]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rn
            invoke out_freg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.r26]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rm
            invoke out_freg
            invoke a64_dis.out_comma
            a0 = iw
            a0 >>= 12
            a0 &= 0xf
            invoke a64_dis.out_cond
            goto .h_yes
        .d6_ccmp:
            movi @t0, 0x200400
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d6_cmp
            end
            addr.near @a0, m_fccmp
            addr.near @a1, m_fccmpe
            t0 = iw
            t0 &= 0x10
            if t0 ~= 0 then
                a0 = a1
            else
            end
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            t0 = mem64[stack + frame.r26]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rn
            invoke out_freg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.r26]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rm
            invoke out_freg
            invoke a64_dis.out_comma
            a0 = iw
            a0 &= 15
            invoke sys.out_dec
            invoke a64_dis.out_comma
            a0 = iw
            a0 >>= 12
            a0 &= 0xf
            invoke a64_dis.out_cond
            goto .h_yes
        .d6_cmp:
            movi @a4, 0x20fc07
            a5 = iw
            a5 &= a4
            movi @t0, 0x202000
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d6_imm8
            end
            t0 = iw
            t0 &= 0x8
            if t0 ~= 0 then
                goto .d6_cmpz
            end
            addr.near @a0, m_fcmp
            addr.near @a1, m_fcmpe
            t0 = iw
            t0 &= 0x10
            if t0 ~= 0 then
                a0 = a1
            else
            end
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            t0 = mem64[stack + frame.r26]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rn
            invoke out_freg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.r26]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rm
            invoke out_freg
            goto .h_yes
        .d6_cmpz:
            addr.near @a0, m_fcmp
            addr.near @a1, m_fcmpe
            t0 = iw
            t0 &= 0x10
            if t0 ~= 0 then
                a0 = a1
            else
            end
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            t0 = mem64[stack + frame.r26]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rn
            invoke out_freg
            addr.near @a0, _s_cm_z
            invoke sys.out_cstr
            goto .h_yes
        .d6_imm8:
            movi @a4, 0x201fe0
            a5 = iw
            a5 &= a4
            movi @t0, 0x201000
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d6_1src
            end
            addr.near @a0, m_fmov
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            t0 = mem64[stack + frame.r26]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rd
            invoke out_freg
            invoke a64_dis.out_comma
            a0 = iw
            a0 >>= 13
            a0 &= 0xff
            invoke ieee.out_fp_imm8
            goto .h_yes
        .d6_1src:
            movi @a4, 0x207c00
            a5 = iw
            a5 &= a4
            movi @t0, 0x204000
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d6_gp
            end
            t0 = iw
            t0 >>= 15
            t0 &= 0x3f
            mem64[stack + frame.r7] = t0
            // bfcvt hD, sN: ftype == 1 (01), opc == 6
            t0 = mem64[stack + frame.r25]
            if t0 ~= 1 then
                goto .d6_chk_fcvt
            end
            t0 = mem64[stack + frame.r7]
            if t0 ~= 6 then
                goto .d6_chk_fcvt
            end
            addr.near @a0, m_bfcvt
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0:32 = 'h'
            a1 = rd
            invoke out_freg
            invoke a64_dis.out_comma
            a0:32 = 's'
            a1 = rn
            invoke out_freg
            goto .h_yes
        .d6_chk_fcvt:
            // fcvt: opc in {4, 5, 7} where dst_type = opc & 3 != src_type (x25)
            t0 = mem64[stack + frame.r7]
            if t0 == 4 then
                goto .d6_fcvt
            end
            t0 = mem64[stack + frame.r7]
            if t0 == 5 then
                goto .d6_fcvt
            end
            t0 = mem64[stack + frame.r7]
            if t0 ~= 7 then
                goto .d6_1m
            end
        .d6_fcvt:
            t0 = mem64[stack + frame.r7]
            t0 &= 3
            mem64[stack + frame.r8] = t0
            t1 = mem64[stack + frame.r25]
            if t0 == t1 then
                goto .d6_gp
            end
            addr.near @a4, _sdh_ch
            t0 = a4
            t1 = mem64[stack + frame.r8]
            t0 = mem8[t0 + t1]
            t0:32 = t0:32
            mem64[stack + frame.r27] = t0
            addr.near @a0, m_fcvt
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            t0 = mem64[stack + frame.r27]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rd
            invoke out_freg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.r26]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rn
            invoke out_freg
            goto .h_yes
        .d6_1m:
            t0 = mem64[stack + frame.r7]
            if t0 >u 19 then
                goto .d6_gp
            end
            // frint32*/frint64* (opc >= 16) are S/D only, not H
            t0 = mem64[stack + frame.r7]
            if t0 <s 16 then
                goto .d6_1m_ok
            end
            t0 = mem64[stack + frame.r25]
            if t0 == 3 then
                goto .d6_gp
            end
        .d6_1m_ok:
            addr.near @a4, _sf1_names
            t0 = a4
            t1 = mem64[stack + frame.r7]
            t0 = mem64[t0 + t1 * 8]
            a0 = t0
            if a0 == 0 then
                goto .d6_gp
            end
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            t0 = mem64[stack + frame.r26]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rd
            invoke out_freg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.r26]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rn
            invoke out_freg
            goto .h_yes
        .d6_gp:
            movi @a4, 0x20fc00
            a5 = iw
            a5 &= a4
            movi @t0, 0x200000
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .h_no
            end
            t0 = iw
            t0 >>= 19
            t0 &= 0x3
            mem64[stack + frame.r7] = t0
            t0 = iw
            t0 >>= 16
            t0 &= 0x7
            mem64[stack + frame.r8] = t0
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0 then
                goto .d6_f2i
            end
            t0 = mem64[stack + frame.r8]
            if t0 == 2 then
                goto .d6_scvtf
            end
            t0 = mem64[stack + frame.r8]
            if t0 == 3 then
                goto .d6_ucvtf
            end
            t0 = mem64[stack + frame.r8]
            if t0 == 6 then
                goto .d6_fm_chk
            end
            t0 = mem64[stack + frame.r8]
            if t0 == 7 then
                goto .d6_fm_chk
            end
            goto .d6_f2i
        .d6_fm_chk:
            // fmov GP<->FP: ftype==3 (H) allows both W and X; ftype==0 (S) requires W; ftype==1 (D) requires X
            t0 = mem64[stack + frame.r25]
            if t0 == 3 then
                goto .d6_fm_ok
            end
            t0 = mem64[stack + frame.r27]
            t1 = mem64[stack + frame.r25]
            if t0 ~= t1 then
                goto .h_no
            end
        .d6_fm_ok:
            t0 = mem64[stack + frame.r8]
            if t0 == 6 then
                goto .d6_fm_gf
            end
            addr.near @a0, m_fmov
            goto .d6_i2f_emit
        .d6_scvtf:
            addr.near @a0, m_scvtf
            goto .d6_i2f_emit
        .d6_ucvtf:
            addr.near @a0, m_ucvtf
        .d6_i2f_emit:
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            t0 = mem64[stack + frame.r26]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rd
            invoke out_freg
            invoke a64_dis.out_comma
            a0 = rn
            a1 = mem64[stack + frame.r27]
            a2 = 0
            invoke a64_dis.out_reg
            goto .h_yes
        .d6_f2i:
            t0 = iw
            t0 >>= 16
            t0 &= 0x1f
            mem64[stack + frame.r9] = t0
            // Check fjcvtzs wD, dN: sf==0, ftype==1, (rmode<<3)|opc == 0x1e
            t0 = mem64[stack + frame.r9]
            if t0 ~= 0x1e then
                goto .d6_f2i_tbl
            end
            t0 = mem64[stack + frame.r27]
            if t0 ~= 0 then
                goto .h_no
            end
            t0 = mem64[stack + frame.r25]
            if t0 ~= 1 then
                goto .h_no
            end
            addr.near @a0, m_fjcvtzs
            goto .d6_gf_emit
        .d6_f2i_tbl:
            addr.near @a4, t_f2i
        .d6_f2i_lp:
            a0 = mem64[a4]
            if a0 == 0 then
                goto .h_no
            end
            a5 = mem64[a4 + 8]
            t1 = mem64[stack + frame.r9]
            if a5 == t1 then
                goto .d6_gf_emit
            end
            a4 += 16
            goto .d6_f2i_lp
        .d6_fm_gf:
            addr.near @a0, m_fmov
        .d6_gf_emit:
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = rd
            a1 = mem64[stack + frame.r27]
            a2 = 0
            invoke a64_dis.out_reg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.r26]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rn
            invoke out_freg
            goto .h_yes
        .h_no:
            r0 = 0
            goto .h_ret
        .h_yes:
            r0 = 1
        .h_ret:
        end
        ret
    end

disasm_crypto_scalar:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let iw @ abi.s0, rd @ abi.s1, rn @ abi.s2, rm @ abi.s3, ra @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(r6: u64, r7: u64, r8: u64, r9: u64, r10: u64, r11: u64, r12: u64, r13: u64, r26: u64, r27: u64, sp0: u64, sp1: u64, sp2: u64), align 16
            iw:32 = a0:32
            rd = iw
            rd &= 31
            rn = iw
            rn >>= 5
            rn &= 31
            rm = iw
            rm >>= 16
            rm &= 31
            ra = iw
            ra >>= 10
            ra &= 31
            // ==== 7. Crypto/SHA3, Scalar SIMD & NEON Vector Instructions ====
        .d7:
            // 7c0. SHA3 & SHA512 (0xCE......)
            a4 = iw
            a4 >>= 24
            if a4 ~= 0xce then
                goto .d7_crypto
            end
            // eor3 / bcax: (w & 0xFFC08000) == 0xCE000000 (bit21: 0=eor3, 1=bcax)
            movi @a4, 0xffc08000
            a5 = iw
            a5 &= a4
            movi @t0, 0xce000000
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d7_ce_xar
            end
            addr.near @a0, m_eor3
            addr.near @a1, m_bcax
            t0 = iw
            t0 &= 1 << 21
            if t0 ~= 0 then
                a0 = a1
            else
            end
            a1 = rd
            a2 = rn
            a3 = rm
            a4 = 1
            a5 = 0
            invoke out_v3
            invoke a64_dis.out_comma
            a0 = ra
            a1 = 1
            a2 = 0
            invoke out_vreg
            goto .h_yes
        .d7_ce_xar:
            // xar: (w & 0xFFE00000) == 0xCE800000
            movi @a4, 0xffe00000
            a5 = iw
            a5 &= a4
            movi @t0, 0xce800000
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d7_ce_su0
            end
            addr.near @a0, m_xar
            a1 = rd
            a2 = rn
            a3 = rm
            a4 = 1
            a5 = 3
            invoke out_v3
            invoke a64_dis.out_comma
            a0 = iw
            a0 >>= 10
            a0 &= 0x3f
            invoke sys.out_dec
            goto .h_yes
        .d7_ce_su0:
            // sha512su0: (w & 0xFFFFFC00) == 0xCEC08000
            movi @a4, 0xfffffc00
            a5 = iw
            a5 &= a4
            movi @t0, 0xcec08000
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d7_ce_60
            end
            addr.near @a0, m_sha512su0
            a1 = rd
            a2 = rn
            a3 = 1
            a4 = 3
            invoke out_v2
            goto .h_yes
        .d7_ce_60:
            // sha512h/h2/su1 & rax1: (w & 0xFFE0F000) == 0xCE608000
            movi @a4, 0xffe0f000
            a5 = iw
            a5 &= a4
            movi @t0, 0xce608000
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .h_no
            end
            t0 = iw
            t0 >>= 10
            t0 &= 0x3
            mem64[stack + frame.r7] = t0
            if t0 >=s 2 then
                goto .d7_ce_v2d
            end
            addr.near @a0, m_sha512h
            addr.near @a1, m_sha512h2
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0:32 = 'q'
            a1 = rd
            invoke out_freg
            invoke a64_dis.out_comma
            a0:32 = 'q'
            a1 = rn
            invoke out_freg
            invoke a64_dis.out_comma
            a0 = rm
            a1 = 1
            a2 = 3
            invoke out_vreg
            goto .h_yes
        .d7_ce_v2d:
            addr.near @a0, m_sha512su1
            addr.near @a1, m_rax1
            t0 = mem64[stack + frame.r7]
            if t0 ~= 2 then
                a0 = a1
            else
            end
            a1 = rd
            a2 = rn
            a3 = rm
            a4 = 1
            a5 = 3
            invoke out_v3
            goto .h_yes
            // 7c1. Crypto AES (0x4E284800..7800), SHA1/256 2-op (0x5E280800..2800), SHA1/256 3-op (0x5E000000..6000)
        .d7_crypto:
            movi @a4, 0xffffcc00
            a5 = iw
            a5 &= a4
            movi @t0, 0x4e284800
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d7_cr_sha2
            end
            t0 = iw
            t0 >>= 12
            t0 &= 0x3
            mem64[stack + frame.r7] = t0
            addr.near @a4, _d7_aes_names
            t0 = a4
            t1 = mem64[stack + frame.r7]
            t0 = mem64[t0 + t1 * 8]
            a0 = t0
            a1 = rd
            a2 = rn
            a3 = 1
            a4 = 0
            invoke out_v2
            goto .h_yes
        .d7_cr_sha2:
            movi @t0, 0x5e280800
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d7_cr_sha3
            end
            t0 = iw
            t0 >>= 12
            t0 &= 0x3
            mem64[stack + frame.r7] = t0
            if t0 ~= 0 then
                goto .d7_cr_su
            end
            addr.near @a0, m_sha1h
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0:32 = 's'
            a1 = rd
            invoke out_freg
            invoke a64_dis.out_comma
            a0:32 = 's'
            a1 = rn
            invoke out_freg
            goto .h_yes
        .d7_cr_su:
            t0 = mem64[stack + frame.r7]
            if t0 == 3 then
                goto .d7_sc_copy
            end
            addr.near @a0, m_sha1su1
            addr.near @a1, m_sha256su0
            t0 = mem64[stack + frame.r7]
            if t0 ~= 1 then
                a0 = a1
            else
            end
            a1 = rd
            a2 = rn
            a3 = 1
            a4 = 2
            invoke out_v2
            goto .h_yes
        .d7_cr_sha3:
            movi @a4, 0xffe08c00
            a5 = iw
            a5 &= a4
            movi @t0, 0x5e000000
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d7_sc_copy
            end
            t0 = iw
            t0 >>= 12
            t0 &= 0x7
            mem64[stack + frame.r7] = t0
            if t0 == 7 then
                goto .d7_sc_copy
            end
            t0 = mem64[stack + frame.r7]
            if t0 == 3 then
                goto .d7_cr_v4s
            end
            t0 = mem64[stack + frame.r7]
            if t0 == 6 then
                goto .d7_cr_v4s
            end
            addr.near @a4, _d7_sha3_names
            t0 = a4
            t1 = mem64[stack + frame.r7]
            t0 = mem64[t0 + t1 * 8]
            a0 = t0
            t0 = mem64[stack + frame.r7]
            mem64[stack + frame.sp0] = t0
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0:32 = 'q'
            a1 = rd
            invoke out_freg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r7] = t0
            a0:32 = 's'
            a1:32 = 'q'
            t0 = mem64[stack + frame.r7]
            if t0 >=s 4 then
                a0:32 = a1:32
            else
            end
            a1 = rn
            invoke out_freg
            invoke a64_dis.out_comma
            a0 = rm
            a1 = 1
            a2 = 2
            invoke out_vreg
            goto .h_yes
        .d7_cr_v4s:
            addr.near @a0, m_sha1su0
            addr.near @a1, m_sha256su1
            t0 = mem64[stack + frame.r7]
            if t0 ~= 3 then
                a0 = a1
            else
            end
            a1 = rd
            a2 = rn
            a3 = rm
            a4 = 1
            a5 = 2
            invoke out_v3
            goto .h_yes
            // 7s0. Scalar copy/dup: (w & 0xFFE0FC00) == 0x5E000400
        .d7_sc_copy:
            movi @a4, 0xffe0fc00
            a5 = iw
            a5 &= a4
            movi @t0, 0x5e000400
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d7_s3
            end
            t0 = iw
            t0 >>= 16
            t0 &= 0x1f
            mem64[stack + frame.r7] = t0
            if t0 == 0 then
                goto .d7_s3
            end
            t0 = 0
            mem64[stack + frame.r8] = t0
        .d7_sc_ctz:
            t0 = mem64[stack + frame.r8]
            if t0 >=s 4 then
                goto .d7_s3
            end
            t0 = mem64[stack + frame.r7]
            t1 = mem64[stack + frame.r8]
            if_arch aarch64
                lsr @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shr @t0, cl
                pop rcx
            end
            mem64[stack + frame.r9] = t0
            t0 &= 0x1
            if t0 ~= 0 then
                goto .d7_sc_got
            end
            t0 = mem64[stack + frame.r8]
            t0 += 1
            mem64[stack + frame.r8] = t0
            goto .d7_sc_ctz
        .d7_sc_got:
            t0 = mem64[stack + frame.r8]
            t0 += 1
            mem64[stack + frame.r9] = t0
            t0 = mem64[stack + frame.r7]
            t1 = mem64[stack + frame.r9]
            if_arch aarch64
                lsr @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shr @t0, cl
                pop rcx
            end
            mem64[stack + frame.r9] = t0
            t0 = mem64[stack + frame.r8]
            mem64[stack + frame.sp0] = t0
            t0 = mem64[stack + frame.r9]
            mem64[stack + frame.sp1] = t0
            addr.near @a0, m_mov
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r8] = t0
            addr.near @a4, _bhsdq_ch
            t0 = a4
            t1 = mem64[stack + frame.r8]
            t0 = mem8[t0 + t1]
            a0:32 = t0:32
            a1 = rd
            invoke out_freg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.sp0]
            a1 = t0
            t0 = mem64[stack + frame.sp1]
            a2 = t0
            a0 = rn
            invoke out_vlane
            goto .h_yes
            // 7s0b. Scalar 3-same (int t_si3, FP t_sf3, FP16 3-same, RDM):
        .d7_s3:
            // Scalar RDM sqrdmlah/sqrdmlsh: (w & 0xFF20F400) == 0x7E008400
            movi @a4, 0xff20f400
            a5 = iw
            a5 &= a4
            movi @t0, 0x7e008400
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d7_s3_fp16
            end
            t0 = iw
            t0 >>= 22
            t0 &= 0x3
            mem64[stack + frame.r9] = t0
            if t0 <s 1 then
                goto .d7_s3_fp16
            end
            t0 = mem64[stack + frame.r9]
            if t0 >s 2 then
                goto .d7_s3_fp16
            end
            addr.near @a0, m_sqrdmlah
            addr.near @a1, m_sqrdmlsh
            t0 = iw
            t0 &= 1 << 11
            if t0 ~= 0 then
                a0 = a1
            else
            end
            addr.near @a4, _bhsdq_ch
            t0 = a4
            t1 = mem64[stack + frame.r9]
            t0 = mem8[t0 + t1]
            t0:32 = t0:32
            mem64[stack + frame.r26] = t0
            goto .d7_s3_emit
        .d7_s3_fp16:
            // Scalar FP16 3-same: (w & 0xDF60C400) == 0x5E400400
            movi @a4, 0xdf60c400
            a5 = iw
            a5 &= a4
            movi @t0, 0x5e400400
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d7_s3_main
            end
            t0 = iw
            t0 >>= 11
            t0 &= 0x7
            mem64[stack + frame.r7] = t0
            t0 |= 0x18
            mem64[stack + frame.r7] = t0
            t0 = iw
            t0 >>= 29
            t0 &= 0x1
            mem64[stack + frame.r8] = t0
            t0 = iw
            t0 >>= 23
            t0 &= 0x1
            mem64[stack + frame.r12] = t0
            addr.near @a4, t_sf3
        .d7_s3h_lp:
            a0 = mem64[a4]
            if a0 == 0 then
                goto .d7_s3_main
            end
            t0 = a4
            t0 = mem64[t0 + 8]
            mem64[stack + frame.r10] = t0
            t0 &= 0x1f
            mem64[stack + frame.r11] = t0
            t1 = mem64[stack + frame.r7]
            if t0 ~= t1 then
                goto .d7_s3h_nx
            end
            t0 = mem64[stack + frame.r10]
            t0 >>= 16
            t0 &= 0x1
            mem64[stack + frame.r11] = t0
            t1 = mem64[stack + frame.r8]
            if t0 ~= t1 then
                goto .d7_s3h_nx
            end
            t0 = mem64[stack + frame.r10]
            t0 >>= 8
            t0 &= 0x1
            mem64[stack + frame.r11] = t0
            t1 = mem64[stack + frame.r12]
            if t0 == t1 then
                goto .d7_s3h_hit
            end
        .d7_s3h_nx:
            a4 += 16
            goto .d7_s3h_lp
        .d7_s3h_hit:
            t0 = 'h'
            mem64[stack + frame.r26] = t0
            goto .d7_s3_emit
        .d7_s3_main:
            movi @a4, 0xdf200400
            a5 = iw
            a5 &= a4
            movi @t0, 0x5e200400
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d7_s3d
            end
            t0 = iw
            t0 >>= 11
            t0 &= 0x1f
            mem64[stack + frame.r7] = t0
            t0 = iw
            t0 >>= 29
            t0 &= 0x1
            mem64[stack + frame.r8] = t0
            t0 = iw
            t0 >>= 22
            t0 &= 0x3
            mem64[stack + frame.r9] = t0
            addr.near @a4, t_si3
        .d7_s3_lp:
            a0 = mem64[a4]
            if a0 == 0 then
                goto .d7_s3_fp
            end
            t0 = a4
            t0 = mem64[t0 + 8]
            mem64[stack + frame.r10] = t0
            t0 &= 0x1f
            mem64[stack + frame.r11] = t0
            t1 = mem64[stack + frame.r7]
            if t0 ~= t1 then
                goto .d7_s3_nx
            end
            t0 = mem64[stack + frame.r10]
            t0 >>= 8
            t0 &= 0x1
            mem64[stack + frame.r11] = t0
            t1 = mem64[stack + frame.r8]
            if t0 == t1 then
                goto .d7_s3_ihit
            end
        .d7_s3_nx:
            a4 += 16
            goto .d7_s3_lp
        .d7_s3_ihit:
            t0 = mem64[stack + frame.r10]
            t0 >>= 16
            t0 &= 0xf
            mem64[stack + frame.r11] = t0
            t1 = mem64[stack + frame.r9]
            if_arch aarch64
                lsr @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shr @t0, cl
                pop rcx
            end
            mem64[stack + frame.r11] = t0
            t0 &= 0x1
            if t0 == 0 then
                goto .d7_s3_fp
            end
            addr.near @a4, _bhsdq_ch
            t0 = a4
            t1 = mem64[stack + frame.r9]
            t0 = mem8[t0 + t1]
            t0:32 = t0:32
            mem64[stack + frame.r26] = t0
            goto .d7_s3_emit
        .d7_s3_fp:
            t0 = mem64[stack + frame.r9]
            t0 >>= 1
            t0 &= 0x1
            mem64[stack + frame.r12] = t0
            t0 = mem64[stack + frame.r9]
            t0 &= 1
            mem64[stack + frame.r13] = t0
            addr.near @a4, t_sf3
        .d7_s3_flp:
            a0 = mem64[a4]
            if a0 == 0 then
                goto .d7_s3d
            end
            t0 = a4
            t0 = mem64[t0 + 8]
            mem64[stack + frame.r10] = t0
            t0 &= 0x1f
            mem64[stack + frame.r11] = t0
            t1 = mem64[stack + frame.r7]
            if t0 ~= t1 then
                goto .d7_s3_fnx
            end
            t0 = mem64[stack + frame.r10]
            t0 >>= 16
            t0 &= 0x1
            mem64[stack + frame.r11] = t0
            t1 = mem64[stack + frame.r8]
            if t0 ~= t1 then
                goto .d7_s3_fnx
            end
            t0 = mem64[stack + frame.r10]
            t0 >>= 8
            t0 &= 0x1
            mem64[stack + frame.r11] = t0
            t1 = mem64[stack + frame.r12]
            if t0 == t1 then
                goto .d7_s3_fhit
            end
        .d7_s3_fnx:
            a4 += 16
            goto .d7_s3_flp
        .d7_s3_fhit:
            addr.near @a4, _sdq_ch
            t0 = a4
            t1 = mem64[stack + frame.r13]
            t0 = mem8[t0 + t1]
            t0:32 = t0:32
            mem64[stack + frame.r26] = t0
        .d7_s3_emit:
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            t0 = mem64[stack + frame.r26]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rd
            invoke out_freg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.r26]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rn
            invoke out_freg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.r26]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rm
            invoke out_freg
            goto .h_yes
            // 7s0b2. Scalar 3-different: (w & 0xDF200C00) == 0x5E200000 (sqdmlal/sqdmlsl/sqdmull)
        .d7_s3d:
            movi @a4, 0xdf200c00
            a5 = iw
            a5 &= a4
            movi @t0, 0x5e200000
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d7_sp
            end
            t0 = iw
            t0 &= 0x20000000
            if t0 ~= 0 then
                goto .d7_sp
            end
            t0 = iw
            t0 >>= 22
            t0 &= 0x3
            mem64[stack + frame.r9] = t0
            if t0 <s 1 then
                goto .d7_sp
            end
            t0 = mem64[stack + frame.r9]
            if t0 >s 2 then
                goto .d7_sp
            end
            t0 = iw
            t0 >>= 12
            t0 &= 0xf
            mem64[stack + frame.r7] = t0
            addr.near @a0, m_sqdmlal
            t0 = mem64[stack + frame.r7]
            if t0 == 0x9 then
                goto .d7_s3d_e
            end
            addr.near @a0, m_sqdmlsl
            t0 = mem64[stack + frame.r7]
            if t0 == 0xb then
                goto .d7_s3d_e
            end
            addr.near @a0, m_sqdmull
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0xd then
                goto .d7_sp
            end
        .d7_s3d_e:
            addr.near @a4, _bhsdq_ch
            a5 = mem64[stack + frame.r9]
            a5 += 1
            t0 = a4
            t0 = mem8[t0 + a5]
            t0:32 = t0:32
            mem64[stack + frame.r26] = t0
            t0 = a4
            t1 = mem64[stack + frame.r9]
            t0 = mem8[t0 + t1]
            t0:32 = t0:32
            mem64[stack + frame.r27] = t0
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            t0 = mem64[stack + frame.r26]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rd
            invoke out_freg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.r27]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rn
            invoke out_freg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.r27]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rm
            invoke out_freg
            goto .h_yes
            // 7s0c. Scalar pairwise: (w & 0xDF3E0C00) == 0x5E300800
        .d7_sp:
            movi @a4, 0xdf3e0c00
            a5 = iw
            a5 &= a4
            movi @t0, 0x5e300800
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d7_s2
            end
            t0 = iw
            t0 >>= 29
            t0 &= 0x1
            mem64[stack + frame.r7] = t0
            t0 = iw
            t0 >>= 22
            t0 &= 0x3
            mem64[stack + frame.r8] = t0
            t0 = iw
            t0 >>= 12
            t0 &= 0x1f
            mem64[stack + frame.r9] = t0
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0 then
                goto .d7_sp_fp
            end
            // U == 0: either addp d, v.2d (sz==3, op5==0x1b) OR scalar FP16 pairwise h, v.2h (sz_lo==0, op5 in {0x0c,0x0d,0x0f})
            t0 = mem64[stack + frame.r8]
            if t0 ~= 3 then
                goto .d7_sp_fp16
            end
            t0 = mem64[stack + frame.r9]
            if t0 ~= 0x1b then
                goto .d7_s2
            end
            addr.near @a0, m_addp
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0:32 = 'd'
            a1 = rd
            invoke out_freg
            invoke a64_dis.out_comma
            a0 = rn
            a1 = 1
            a2 = 3
            invoke out_vreg
            goto .h_yes
        .d7_sp_fp16:
            t0 = mem64[stack + frame.r8]
            t0 &= 0x1
            if t0 ~= 0 then
                goto .d7_s2
            end
            t0 = mem64[stack + frame.r8]
            t0 >>= 1
            t0 &= 0x1
            mem64[stack + frame.r10] = t0
            t0 = mem64[stack + frame.r9]
            if t0 == 0x0d then
                goto .d7_sph_add
            end
            t0 = mem64[stack + frame.r9]
            if t0 == 0x0f then
                goto .d7_sph_mm
            end
            t0 = mem64[stack + frame.r9]
            if t0 ~= 0x0c then
                goto .d7_s2
            end
            addr.near @a0, m_fmaxnmp
            addr.near @a1, m_fminnmp
            t0 = mem64[stack + frame.r10]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            goto .d7_sph_emit
        .d7_sph_add:
            t0 = mem64[stack + frame.r10]
            if t0 ~= 0 then
                goto .d7_s2
            end
            addr.near @a0, m_faddp
            goto .d7_sph_emit
        .d7_sph_mm:
            addr.near @a0, m_fmaxp
            addr.near @a1, m_fminp
            t0 = mem64[stack + frame.r10]
            if t0 ~= 0 then
                a0 = a1
            else
            end
        .d7_sph_emit:
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0:32 = 'h'
            a1 = rd
            invoke out_freg
            invoke a64_dis.out_comma
            a0:32 = 'v'
            invoke sys.out_push_byte
            a0 = rn
            invoke sys.out_dec
            a0:32 = '.'
            invoke sys.out_push_byte
            addr.near @a0, s_2h
            invoke sys.out_cstr
            goto .h_yes
        .d7_sp_fp:
            t0 = mem64[stack + frame.r8]
            t0 >>= 1
            t0 &= 0x1
            mem64[stack + frame.r10] = t0
            t0 = mem64[stack + frame.r8]
            t0 &= 1
            mem64[stack + frame.r11] = t0
            t0 = mem64[stack + frame.r9]
            if t0 == 0x0d then
                goto .d7_sp_faddp
            end
            t0 = mem64[stack + frame.r9]
            if t0 == 0x0f then
                goto .d7_sp_fmm
            end
            t0 = mem64[stack + frame.r9]
            if t0 ~= 0x0c then
                goto .d7_s2
            end
            addr.near @a0, m_fmaxnmp
            addr.near @a1, m_fminnmp
            t0 = mem64[stack + frame.r10]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            goto .d7_sp_fp_e
        .d7_sp_faddp:
            t0 = mem64[stack + frame.r10]
            if t0 ~= 0 then
                goto .d7_s2
            end
            addr.near @a0, m_faddp
            goto .d7_sp_fp_e
        .d7_sp_fmm:
            addr.near @a0, m_fmaxp
            addr.near @a1, m_fminp
            t0 = mem64[stack + frame.r10]
            if t0 ~= 0 then
                a0 = a1
            else
            end
        .d7_sp_fp_e:
            t0 = mem64[stack + frame.r11]
            mem64[stack + frame.sp0] = t0
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r11] = t0
            addr.near @a4, _sdq_ch
            t0 = a4
            t1 = mem64[stack + frame.r11]
            t0 = mem8[t0 + t1]
            a0:32 = t0:32
            a1 = rd
            invoke out_freg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r11] = t0
            a0 = rn
            a1 = mem64[stack + frame.r11]
            a2 = mem64[stack + frame.r11]
            a2 += 2
            invoke out_vreg
            goto .h_yes
            // 7s1. Scalar SIMD-reg 2-reg misc (incl. scalar FP16 0x5E780800):
        .d7_s2:
            // Scalar FP16 2-reg misc: (w & 0xDF7E0C00) == 0x5E780800
            movi @a4, 0xdf7e0c00
            a5 = iw
            a5 &= a4
            movi @t0, 0x5e780800
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d7_s2_main
            end
            t0 = iw
            t0 >>= 29
            t0 &= 0x1
            mem64[stack + frame.r7] = t0
            t0 = iw
            t0 >>= 23
            t0 &= 0x1
            mem64[stack + frame.r8] = t0
            t0 = iw
            t0 >>= 12
            t0 &= 0x1f
            mem64[stack + frame.r10] = t0
            // Scalar FP16 compare-zero (sz_hi==1, op5 in 0x0c..0x0e)
            t0 = mem64[stack + frame.r8]
            if t0 == 0 then
                goto .d7_s2h_tbl
            end
            t0 = mem64[stack + frame.r10]
            if t0 == 0x0c then
                goto .d7_s2h_fc
            end
            t0 = mem64[stack + frame.r10]
            if t0 == 0x0d then
                goto .d7_s2h_fd
            end
            t0 = mem64[stack + frame.r10]
            if t0 ~= 0x0e then
                goto .d7_s2h_tbl
            end
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0 then
                goto .d7_s2h_tbl
            end
            addr.near @a0, m_fcmlt
            goto .d7_s2h_fcz
        .d7_s2h_fc:
            addr.near @a0, m_fcmgt
            addr.near @a1, m_fcmge
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            goto .d7_s2h_fcz
        .d7_s2h_fd:
            addr.near @a0, m_fcmeq
            addr.near @a1, m_fcmle
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0 then
                a0 = a1
            else
            end
        .d7_s2h_fcz:
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0:32 = 'h'
            a1 = rd
            invoke out_freg
            invoke a64_dis.out_comma
            a0:32 = 'h'
            a1 = rn
            invoke out_freg
            addr.near @a0, _s_cm_z
            invoke sys.out_cstr
            goto .h_yes
        .d7_s2h_tbl:
            addr.near @a4, t_scvt
        .d7_s2h_lp:
            a0 = mem64[a4]
            if a0 == 0 then
                goto .d7_s2_main
            end
            t0 = a4
            t0 = mem64[t0 + 8]
            mem64[stack + frame.r11] = t0
            t0 &= 0x1f
            mem64[stack + frame.r12] = t0
            t1 = mem64[stack + frame.r10]
            if t0 ~= t1 then
                goto .d7_s2h_nx
            end
            t0 = mem64[stack + frame.r11]
            t0 >>= 16
            t0 &= 0x1
            mem64[stack + frame.r12] = t0
            t1 = mem64[stack + frame.r7]
            if t0 ~= t1 then
                goto .d7_s2h_nx
            end
            t0 = mem64[stack + frame.r11]
            t0 >>= 8
            t0 &= 0x1
            mem64[stack + frame.r12] = t0
            t1 = mem64[stack + frame.r8]
            if t0 == t1 then
                goto .d7_s2h_hit
            end
        .d7_s2h_nx:
            a4 += 16
            goto .d7_s2h_lp
        .d7_s2h_hit:
            t0 = 'h'
            mem64[stack + frame.r26] = t0
            t0 = 'h'
            mem64[stack + frame.r27] = t0
            goto .d7_s2_pair
        .d7_s2_main:
            movi @a4, 0xdf3e0c00
            a5 = iw
            a5 &= a4
            movi @t0, 0x5e200800
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d7_sfix
            end
            t0 = iw
            t0 >>= 29
            t0 &= 0x1
            mem64[stack + frame.r7] = t0
            t0 = iw
            t0 >>= 23
            t0 &= 0x1
            mem64[stack + frame.r8] = t0
            t0 = iw
            t0 >>= 22
            t0 &= 0x1
            mem64[stack + frame.r9] = t0
            t0 = iw
            t0 >>= 12
            t0 &= 0x1f
            mem64[stack + frame.r10] = t0
            t0 = iw
            t0 >>= 22
            t0 &= 0x3
            mem64[stack + frame.r11] = t0
            // Same-size B/H/S/D: sqabs/sqneg (0x07), suqadd/usqadd (0x03)
            t0 = mem64[stack + frame.r10]
            if t0 == 0x07 then
                goto .d7_s2_sqan
            end
            t0 = mem64[stack + frame.r10]
            if t0 == 0x03 then
                goto .d7_s2_suqa
            end
            // Narrowing B<-H / H<-S / S<-D (sz in 0..2): sqxtun(U=1,0x12), sqxtn(U=0,0x14), uqxtn(U=1,0x14)
            t0 = mem64[stack + frame.r11]
            if t0 >=s 3 then
                goto .d7_s2_d
            end
            t0 = mem64[stack + frame.r10]
            if t0 == 0x12 then
                goto .d7_s2_sqxtun
            end
            t0 = mem64[stack + frame.r10]
            if t0 == 0x14 then
                goto .d7_s2_sqxtn
            end
            // fcvtxn s, d (U=1, sz=1, op5=0x16)
            t0 = mem64[stack + frame.r10]
            if t0 ~= 0x16 then
                goto .d7_s2_d
            end
            t0 = mem64[stack + frame.r7]
            if t0 == 0 then
                goto .d7_s2_d
            end
            t0 = mem64[stack + frame.r11]
            if t0 ~= 1 then
                goto .d7_s2_d
            end
            addr.near @a0, m_fcvtxn
            t0 = 's'
            mem64[stack + frame.r26] = t0
            t0 = 'd'
            mem64[stack + frame.r27] = t0
            goto .d7_s2_pair
        .d7_s2_sqan:
            addr.near @a0, m_sqabs
            addr.near @a1, m_sqneg
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            addr.near @a4, _bhsdq_ch
            t0 = a4
            t1 = mem64[stack + frame.r11]
            t0 = mem8[t0 + t1]
            t0:32 = t0:32
            mem64[stack + frame.r26] = t0
            t0:32 = t0:32
            t0:32 = t0:32
            mem64[stack + frame.r27] = t0
            goto .d7_s2_pair
        .d7_s2_suqa:
            addr.near @a0, m_suqadd
            addr.near @a1, m_usqadd
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            addr.near @a4, _bhsdq_ch
            t0 = a4
            t1 = mem64[stack + frame.r11]
            t0 = mem8[t0 + t1]
            t0:32 = t0:32
            mem64[stack + frame.r26] = t0
            t0:32 = t0:32
            t0:32 = t0:32
            mem64[stack + frame.r27] = t0
            goto .d7_s2_pair
        .d7_s2_sqxtun:
            t0 = mem64[stack + frame.r7]
            if t0 == 0 then
                goto .d7_s2_d
            end
            addr.near @a0, m_sqxtun
            goto .d7_s2_nar
        .d7_s2_sqxtn:
            addr.near @a0, m_sqxtn
            addr.near @a1, m_uqxtn
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0 then
                a0 = a1
            else
            end
        .d7_s2_nar:
            addr.near @a4, _bhsdq_ch
            t0 = a4
            t1 = mem64[stack + frame.r11]
            t0 = mem8[t0 + t1]
            t0:32 = t0:32
            mem64[stack + frame.r26] = t0
            a5 = mem64[stack + frame.r11]
            a5 += 1
            t0 = a4
            t0 = mem8[t0 + a5]
            t0:32 = t0:32
            mem64[stack + frame.r27] = t0
        .d7_s2_pair:
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            t0 = mem64[stack + frame.r26]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rd
            invoke out_freg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.r27]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rn
            invoke out_freg
            goto .h_yes
        .d7_s2_d:
            // Scalar FP compare-zero (sz_hi==1, op5 in 0x0c..0x0e)
            t0 = mem64[stack + frame.r8]
            if t0 == 0 then
                goto .d7_scvt_go
            end
            t0 = mem64[stack + frame.r10]
            if t0 == 0x0c then
                goto .d7_s2_fc0c
            end
            t0 = mem64[stack + frame.r10]
            if t0 == 0x0d then
                goto .d7_s2_fc0d
            end
            t0 = mem64[stack + frame.r10]
            if t0 == 0x0e then
                goto .d7_s2_fc0e
            end
            // Scalar abs/neg/cm* #0 (sz == 3, i.e. sz_hi==1 && sz_lo==1)
            t0 = mem64[stack + frame.r9]
            if t0 == 0 then
                goto .d7_scvt_go
            end
            t0 = mem64[stack + frame.r10]
            if t0 ~= 0x0b then
                goto .d7_s2_cm0
            end
            addr.near @a0, m_abs
            addr.near @a1, m_neg
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            t0 = 'd'
            mem64[stack + frame.r26] = t0
            t0 = 'd'
            mem64[stack + frame.r27] = t0
            goto .d7_s2_pair
        .d7_s2_fc0c:
            addr.near @a0, m_fcmgt
            addr.near @a1, m_fcmge
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            goto .d7_s2_fc0e2
        .d7_s2_fc0d:
            addr.near @a0, m_fcmeq
            addr.near @a1, m_fcmle
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            goto .d7_s2_fc0e2
        .d7_s2_fc0e:
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0 then
                goto .d7_scvt_go
            end
            addr.near @a0, m_fcmlt
        .d7_s2_fc0e2:
            addr.near @a4, _sdq_ch
            t0 = a4
            t1 = mem64[stack + frame.r9]
            t0 = mem8[t0 + t1]
            t0:32 = t0:32
            mem64[stack + frame.r26] = t0
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            t0 = mem64[stack + frame.r26]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rd
            invoke out_freg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.r26]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rn
            invoke out_freg
            addr.near @a0, _s_cm_z
            invoke sys.out_cstr
            goto .h_yes
        .d7_s2_cm0:
            t0 = mem64[stack + frame.r10]
            if t0 == 0x08 then
                goto .d7_s2_c8
            end
            t0 = mem64[stack + frame.r10]
            if t0 == 0x09 then
                goto .d7_s2_c9
            end
            t0 = mem64[stack + frame.r10]
            if t0 ~= 0x0a then
                goto .d7_scvt_go
            end
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0 then
                goto .d7_scvt_go
            end
            addr.near @a0, m_cmlt
            goto .d7_s2_dd0
        .d7_s2_c8:
            addr.near @a0, m_cmgt
            addr.near @a1, m_cmge
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            goto .d7_s2_dd0
        .d7_s2_c9:
            addr.near @a0, m_cmeq
            addr.near @a1, m_cmle
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0 then
                a0 = a1
            else
            end
        .d7_s2_dd0:
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0:32 = 'd'
            a1 = rd
            invoke out_freg
            invoke a64_dis.out_comma
            a0:32 = 'd'
            a1 = rn
            invoke out_freg
            addr.near @a0, _s_cm_0
            invoke sys.out_cstr
            goto .h_yes
        .d7_scvt_go:
            addr.near @a4, t_scvt
        .d7_scvt_lp:
            a0 = mem64[a4]
            if a0 == 0 then
                goto .d7_sfix
            end
            t0 = a4
            t0 = mem64[t0 + 8]
            mem64[stack + frame.r11] = t0
            t0 &= 0x1f
            mem64[stack + frame.r12] = t0
            t1 = mem64[stack + frame.r10]
            if t0 ~= t1 then
                goto .d7_scvt_nx
            end
            t0 = mem64[stack + frame.r11]
            t0 >>= 16
            t0 &= 0x1
            mem64[stack + frame.r12] = t0
            t1 = mem64[stack + frame.r7]
            if t0 ~= t1 then
                goto .d7_scvt_nx
            end
            t0 = mem64[stack + frame.r11]
            t0 >>= 8
            t0 &= 0x1
            mem64[stack + frame.r12] = t0
            t1 = mem64[stack + frame.r8]
            if t0 == t1 then
                goto .d7_scvt_hit
            end
        .d7_scvt_nx:
            a4 += 16
            goto .d7_scvt_lp
        .d7_scvt_hit:
            addr.near @a4, _sdq_ch
            t0 = a4
            t1 = mem64[stack + frame.r9]
            t0 = mem8[t0 + t1]
            t0:32 = t0:32
            mem64[stack + frame.r26] = t0
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            t0 = mem64[stack + frame.r26]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rd
            invoke out_freg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.r26]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rn
            invoke out_freg
            goto .h_yes
            // 7s2. Scalar SIMD-reg shift-by-imm & fixed-point: (w & 0xDF800400) == 0x5F000400
        .d7_sfix:
            movi @a4, 0xdf800400
            a5 = iw
            a5 &= a4
            movi @t0, 0x5f000400
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d7_sel
            end
            t0 = iw
            t0 >>= 19
            t0 &= 0xf
            mem64[stack + frame.r7] = t0
            if t0 == 0 then
                goto .d7_sel
            end
            t0 = iw
            t0 >>= 16
            t0 &= 0x7f
            mem64[stack + frame.r8] = t0
            t0 = iw
            t0 >>= 11
            t0 &= 0x1f
            mem64[stack + frame.r9] = t0
            t0 = iw
            t0 >>= 29
            t0 &= 0x1
            mem64[stack + frame.r10] = t0
            // Determine sz (0..3) and ebits (8<<sz) from immh
            t0 = 3
            mem64[stack + frame.r12] = t0
            t0 = mem64[stack + frame.r7]
            if t0 >=s 8 then
                goto .d7_sf_sz
            end
            t0 = 2
            mem64[stack + frame.r12] = t0
            t0 = mem64[stack + frame.r7]
            if t0 >=s 4 then
                goto .d7_sf_sz
            end
            t0 = 1
            mem64[stack + frame.r12] = t0
            t0 = mem64[stack + frame.r7]
            if t0 >=s 2 then
                goto .d7_sf_sz
            end
            t0 = 0
            mem64[stack + frame.r12] = t0
        .d7_sf_sz:
            t0 = 8
            mem64[stack + frame.r13] = t0
            t1 = mem64[stack + frame.r12]
            if_arch aarch64
                lsl @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shl @t0, cl
                pop rcx
            end
            mem64[stack + frame.r13] = t0
            // Fixed-point scvtf/ucvtf (0x1c) & fcvtzs/fcvtzu (0x1f): requires sz >= 2
            t0 = mem64[stack + frame.r9]
            if t0 == 0x1c then
                goto .d7_sf_i2f
            end
            t0 = mem64[stack + frame.r9]
            if t0 == 0x1f then
                goto .d7_sf_f2i
            end
            // Narrowing scalar shifts (sz in 0..2): sqshrun(U=1,0x10), sqrshrun(U=1,0x11), sqshrn(U=0,0x12), sqrshrn(U=0,0x13), uqshrn(U=1,0x12), uqrshrn(U=1,0x13)
            t0 = mem64[stack + frame.r9]
            if t0 <s 0x10 then
                goto .d7_sf_same
            end
            t0 = mem64[stack + frame.r9]
            if t0 >s 0x13 then
                goto .d7_sel
            end
            t0 = mem64[stack + frame.r12]
            if t0 >=s 3 then
                goto .d7_sel
            end
            t0 = mem64[stack + frame.r9]
            if t0 >=s 0x12 then
                goto .d7_sf_n12
            end
            t0 = mem64[stack + frame.r10]
            if t0 == 0 then
                goto .d7_sel
            end
            addr.near @a0, m_sqshrun
            addr.near @a1, m_sqrshrun
            t0 = mem64[stack + frame.r9]
            if t0 ~= 0x10 then
                a0 = a1
            else
            end
            goto .d7_sf_nar_e
        .d7_sf_n12:
            t0 = mem64[stack + frame.r10]
            if t0 ~= 0 then
                goto .d7_sf_nuq
            end
            addr.near @a0, m_sqshrn
            addr.near @a1, m_sqrshrn
            t0 = mem64[stack + frame.r9]
            if t0 ~= 0x12 then
                a0 = a1
            else
            end
            goto .d7_sf_nar_e
        .d7_sf_nuq:
            addr.near @a0, m_uqshrn
            addr.near @a1, m_uqrshrn
            t0 = mem64[stack + frame.r9]
            if t0 ~= 0x12 then
                a0 = a1
            else
            end
        .d7_sf_nar_e:
            addr.near @a4, _bhsdq_ch
            t0 = a4
            t1 = mem64[stack + frame.r12]
            t0 = mem8[t0 + t1]
            t0:32 = t0:32
            mem64[stack + frame.r26] = t0
            a5 = mem64[stack + frame.r12]
            a5 += 1
            t0 = a4
            t0 = mem8[t0 + a5]
            t0:32 = t0:32
            mem64[stack + frame.r27] = t0
            t0 = mem64[stack + frame.r13]
            t0 <<= 1
            mem64[stack + frame.r11] = t0
            t1 = mem64[stack + frame.r8]
            t0 -= t1
            mem64[stack + frame.r11] = t0
            goto .d7_sf_emit_pair
        .d7_sf_same:
            // sqshl(U=0,0x0e), uqshl(U=1,0x0e), sqshlu(U=1,0x0c) allow all sz 0..3; other t_vsh require sz == 3 (d)
            t0 = mem64[stack + frame.r9]
            if t0 == 0x0e then
                goto .d7_sf_sqshl
            end
            t0 = mem64[stack + frame.r9]
            if t0 == 0x0c then
                goto .d7_sf_sqshlu
            end
            t0 = mem64[stack + frame.r12]
            if t0 ~= 3 then
                goto .d7_sel
            end
            addr.near @a4, t_vsh
        .d7_sf_vlp:
            a0 = mem64[a4]
            if a0 == 0 then
                goto .d7_sel
            end
            a5 = mem64[a4 + 8]
            t0 = a5
            t0 &= 0x1f
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r9]
            if t0 ~= t1 then
                goto .d7_sf_vnx
            end
            t0 = a5
            t0 >>= 8
            t0 &= 0x1
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r10]
            if t0 == t1 then
                goto .d7_sf_vhit
            end
        .d7_sf_vnx:
            a4 += 16
            goto .d7_sf_vlp
        .d7_sf_vhit:
            t0 = 'd'
            mem64[stack + frame.r26] = t0
            t0 = 'd'
            mem64[stack + frame.r27] = t0
            t0 = a5
            t0 &= 0x1000
            if t0 == 0 then
                goto .d7_sf_rsh
            end
            t0 = mem64[stack + frame.r8]
            t1 = mem64[stack + frame.r13]
            t0 -= t1
            mem64[stack + frame.r11] = t0
            goto .d7_sf_emit_pair
        .d7_sf_rsh:
            t0 = mem64[stack + frame.r13]
            t0 <<= 1
            mem64[stack + frame.r11] = t0
            t1 = mem64[stack + frame.r8]
            t0 -= t1
            mem64[stack + frame.r11] = t0
            goto .d7_sf_emit_pair
        .d7_sf_sqshlu:
            t0 = mem64[stack + frame.r10]
            if t0 == 0 then
                goto .d7_sel
            end
            addr.near @a0, m_sqshlu
            goto .d7_sf_sqe
        .d7_sf_sqshl:
            addr.near @a0, m_sqshl
            addr.near @a1, m_uqshl
            t0 = mem64[stack + frame.r10]
            if t0 ~= 0 then
                a0 = a1
            else
            end
        .d7_sf_sqe:
            addr.near @a4, _bhsdq_ch
            t0 = a4
            t1 = mem64[stack + frame.r12]
            t0 = mem8[t0 + t1]
            t0:32 = t0:32
            mem64[stack + frame.r26] = t0
            t0:32 = t0:32
            t0:32 = t0:32
            mem64[stack + frame.r27] = t0
            t0 = mem64[stack + frame.r8]
            t1 = mem64[stack + frame.r13]
            t0 -= t1
            mem64[stack + frame.r11] = t0
            goto .d7_sf_emit_pair
        .d7_sf_f2i:
            t0 = mem64[stack + frame.r12]
            if t0 <s 1 then
                goto .d7_sel
            end
            addr.near @a0, m_fcvtzs
            addr.near @a1, m_fcvtzu
            t0 = mem64[stack + frame.r10]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            goto .d7_sf_go
        .d7_sf_i2f:
            t0 = mem64[stack + frame.r12]
            if t0 <s 1 then
                goto .d7_sel
            end
            addr.near @a0, m_scvtf
            addr.near @a1, m_ucvtf
            t0 = mem64[stack + frame.r10]
            if t0 ~= 0 then
                a0 = a1
            else
            end
        .d7_sf_go:
            addr.near @a4, _bhsdq_ch
            t0 = a4
            t1 = mem64[stack + frame.r12]
            t0 = mem8[t0 + t1]
            t0:32 = t0:32
            mem64[stack + frame.r26] = t0
            t0:32 = t0:32
            t0:32 = t0:32
            mem64[stack + frame.r27] = t0
            t0 = mem64[stack + frame.r13]
            t0 <<= 1
            mem64[stack + frame.r11] = t0
            t1 = mem64[stack + frame.r8]
            t0 -= t1
            mem64[stack + frame.r11] = t0
        .d7_sf_emit_pair:
            t0 = mem64[stack + frame.r11]
            mem64[stack + frame.sp0] = t0
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            t0 = mem64[stack + frame.r26]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rd
            invoke out_freg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.r27]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rn
            invoke out_freg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.sp0]
            a0 = t0
            invoke sys.out_dec
            goto .h_yes
            // 7s3. Scalar by element (FP & Int, same-size & long): (w & 0xDF000400) == 0x5F000000
        .d7_sel:
            movi @a4, 0xdf000400
            a5 = iw
            a5 &= a4
            movi @t0, 0x5f000000
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .h_no
            end
            t0 = iw
            t0 >>= 22
            t0 &= 0x3
            mem64[stack + frame.r9] = t0
            t0 = iw
            t0 >>= 12
            t0 &= 0xf
            mem64[stack + frame.r7] = t0
            t0 = iw
            t0 >>= 29
            t0 &= 0x1
            mem64[stack + frame.r8] = t0
            // Check FP (sz in {0, 2, 3})
            t0 = mem64[stack + frame.r9]
            if t0 == 1 then
                goto .d7_sel_int
            end
            t0 = mem64[stack + frame.r8]
            if t0 ~= 0 then
                goto .d7_sel_u1
            end
            addr.near @a0, m_fmla
            t0 = mem64[stack + frame.r7]
            if t0 == 1 then
                goto .d7_sel_fp
            end
            addr.near @a0, m_fmls
            t0 = mem64[stack + frame.r7]
            if t0 == 5 then
                goto .d7_sel_fp
            end
            addr.near @a0, m_fmul
            t0 = mem64[stack + frame.r7]
            if t0 == 9 then
                goto .d7_sel_fp
            end
            goto .d7_sel_int
        .d7_sel_u1:
            t0 = mem64[stack + frame.r7]
            if t0 ~= 9 then
                goto .d7_sel_int
            end
            addr.near @a0, m_fmulx
        .d7_sel_fp:
            t0 = mem64[stack + frame.r9]
            if t0 == 0 then
                goto .d7_sel_fp16
            end
            t0 = mem64[stack + frame.r9]
            if t0 ~= 3 then
                goto .d7_sel_same
            end
            t0 = iw
            t0 &= 0x200000
            if t0 ~= 0 then
                goto .h_no
            end
            goto .d7_sel_same
        .d7_sel_fp16:
            t0 = 1
            mem64[stack + frame.r9] = t0
            goto .d7_sel_same
        .d7_sel_int:
            t0 = mem64[stack + frame.r9]
            if t0 == 0 then
                goto .h_no
            end
            t0 = mem64[stack + frame.r9]
            if t0 >=s 3 then
                goto .h_no
            end
            t0 = mem64[stack + frame.r8]
            if t0 ~= 0 then
                goto .d7_sel_rdm
            end
            addr.near @a0, m_sqdmulh
            t0 = mem64[stack + frame.r7]
            if t0 == 0xc then
                goto .d7_sel_same
            end
            addr.near @a0, m_sqrdmulh
            t0 = mem64[stack + frame.r7]
            if t0 == 0xd then
                goto .d7_sel_same
            end
            addr.near @a0, m_sqdmlal
            t0 = mem64[stack + frame.r7]
            if t0 == 0x3 then
                goto .d7_sel_long
            end
            addr.near @a0, m_sqdmlsl
            t0 = mem64[stack + frame.r7]
            if t0 == 0x7 then
                goto .d7_sel_long
            end
            addr.near @a0, m_sqdmull
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0xb then
                goto .h_no
            end
            goto .d7_sel_long
        .d7_sel_rdm:
            addr.near @a0, m_sqrdmlah
            t0 = mem64[stack + frame.r7]
            if t0 == 0xd then
                goto .d7_sel_same
            end
            addr.near @a0, m_sqrdmlsh
            t0 = mem64[stack + frame.r7]
            if t0 == 0xf then
                goto .d7_sel_same
            end
            goto .h_no
        .d7_sel_long:
            addr.near @a4, _bhsdq_ch
            a5 = mem64[stack + frame.r9]
            a5 += 1
            t0 = a4
            t0 = mem8[t0 + a5]
            t0:32 = t0:32
            mem64[stack + frame.r26] = t0
            t0 = a4
            t1 = mem64[stack + frame.r9]
            t0 = mem8[t0 + t1]
            t0:32 = t0:32
            mem64[stack + frame.r27] = t0
            goto .d7_sel_emit
        .d7_sel_same:
            addr.near @a4, _bhsdq_ch
            t0 = a4
            t1 = mem64[stack + frame.r9]
            t0 = mem8[t0 + t1]
            t0:32 = t0:32
            mem64[stack + frame.r26] = t0
            t0:32 = t0:32
            t0:32 = t0:32
            mem64[stack + frame.r27] = t0
        .d7_sel_emit:
            t0 = mem64[stack + frame.r9]
            mem64[stack + frame.sp0] = t0
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            t0 = mem64[stack + frame.r26]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rd
            invoke out_freg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.r27]
            t0:32 = t0:32
            a0:32 = t0:32
            a1 = rn
            invoke out_freg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r9] = t0
            a4 = iw
            a4 >>= 20
            a4 &= 0x1
            a5 = iw
            a5 >>= 16
            a5 &= 0xf
            t0 = iw
            t0 >>= 21
            t0 &= 0x1
            mem64[stack + frame.r6] = t0
            t0 = iw
            t0 >>= 11
            t0 &= 0x1
            mem64[stack + frame.r7] = t0
            t0 = mem64[stack + frame.r9]
            if t0 == 1 then
                goto .d7_sel_lh
            end
            t1 = a4
            t1 <<= 4
            a0 = a5
            a0 |= t1
            t0 = mem64[stack + frame.r6]
            t1 = mem64[stack + frame.r7]
            t1 <<= 1
            t0 |= t1
            a2 = t0
            t0 = mem64[stack + frame.r9]
            if t0 == 3 then
                t0 = mem64[stack + frame.r7]
                a2 = t0
            else
            end
            a1 = mem64[stack + frame.r9]
            invoke out_vlane
            goto .h_yes
        .d7_sel_lh:
            a0 = a5
            t1 = mem64[stack + frame.r6]
            t1 <<= 1
            a2 = a4
            a2 |= t1
            t1 = mem64[stack + frame.r7]
            t1 <<= 2
            a2 |= t1
            a1 = 1
            invoke out_vlane
            goto .h_yes
        .h_no:
            r0 = 0
            goto .h_ret
        .h_yes:
            r0 = 1
        .h_ret:
        end
        ret
    end

disasm_vec_misc:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let iw @ abi.s0, rd @ abi.s1, rn @ abi.s2, rm @ abi.s3, ra @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(r6: u64, r7: u64, r8: u64, r9: u64, r10: u64, r11: u64, r12: u64, r13: u64, r25: u64, r26: u64, r27: u64, sp0: u64, sp1: u64, sp2: u64), align 16
            iw:32 = a0:32
            rd = iw
            rd &= 31
            rn = iw
            rn >>= 5
            rn &= 31
            rm = iw
            rm >>= 16
            rm &= 31
            ra = iw
            ra >>= 10
            ra &= 31
            t0 = iw
            t0 >>= 30
            t0 &= 1
            mem64[stack + frame.r25] = t0
            t0 = iw
            t0 >>= 29
            t0 &= 1
            mem64[stack + frame.r26] = t0
            t0 = iw
            t0 >>= 22
            t0 &= 3
            mem64[stack + frame.r27] = t0
            // 7a. ext: (w & 0xBFE08400) == 0x2E000000 (for Q=0 .8b, imm4 must be < 8)
            movi @a4, 0xbfe08400
            a5 = iw
            a5 &= a4
            movi @t0, 0x2e000000
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d7b
            end
            t0 = mem64[stack + frame.r25]
            if t0 ~= 0 then
                goto .d7a_ok
            end
            t0 = iw
            t0 &= 1 << 14
            if t0 ~= 0 then
                goto .d7b
            end
        .d7a_ok:
            addr.near @a0, m_ext
            a1 = rd
            a2 = rn
            a3 = rm
            a4 = mem64[stack + frame.r25]
            a5 = 0
            invoke out_v3
            invoke a64_dis.out_comma
            a0 = iw
            a0 >>= 11
            a0 &= 0xf
            invoke sys.out_dec
            goto .h_yes
            // 7b. tbl / tbx: (w & 0xBFE08C00) == 0x0E000000
        .d7b:
            movi @a4, 0xbfe08c00
            a5 = iw
            a5 &= a4
            movi @t0, 0xe000000
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d7c
            end
            addr.near @a0, m_tbl
            addr.near @a1, m_tbx
            t0 = iw
            t0 &= 1 << 12
            if t0 ~= 0 then
                a0 = a1
            else
            end
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = rd
            a1 = mem64[stack + frame.r25]
            a2 = 0
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rn
            a1 = iw
            a1 >>= 13
            a1 &= 0x3
            a1 += 1
            a2 = 1
            a3 = 0
            invoke out_vlist
            invoke a64_dis.out_comma
            a0 = rm
            a1 = mem64[stack + frame.r25]
            a2 = 0
            invoke out_vreg
            goto .h_yes
            // 7c. Permutes: (w & 0xBF208C00) == 0x0E000800
        .d7c:
            movi @a4, 0xbf208c00
            a5 = iw
            a5 &= a4
            movi @t0, 0xe000800
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d7d
            end
            t0 = mem64[stack + frame.r27]
            if t0 ~= 3 then
                goto .d7c_ok
            end
            t0 = mem64[stack + frame.r25]
            if t0 == 0 then
                goto .d7d
            end
        .d7c_ok:
            t0 = iw
            t0 >>= 12
            t0 &= 0x7
            mem64[stack + frame.r7] = t0
            addr.near @a4, t_perm_names
            t0 = a4
            t1 = mem64[stack + frame.r7]
            t0 = mem64[t0 + t1 * 8]
            a0 = t0
            if a0 == 0 then
                goto .d7d
            end
            a1 = rd
            a2 = rn
            a3 = rm
            a4 = mem64[stack + frame.r25]
            a5 = mem64[stack + frame.r27]
            invoke out_v3
            goto .h_yes
            // 7d. Copy/lane ops: (w & 0x9FE00400) == 0x0E000400
        .d7d:
            movi @a4, 0x9fe00400
            a5 = iw
            a5 &= a4
            movi @t0, 0xe000400
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d7e
            end
            t0 = iw
            t0 >>= 16
            t0 &= 0x1f
            mem64[stack + frame.r7] = t0
            if t0 == 0 then
                goto .d7e
            end
            // lsz = ctz(imm5)
            t0 = 0
            mem64[stack + frame.r8] = t0
        .d7d_ctz:
            t0 = mem64[stack + frame.r8]
            if t0 >=s 4 then
                goto .d7e
            end
            t0 = mem64[stack + frame.r7]
            t1 = mem64[stack + frame.r8]
            if_arch aarch64
                lsr @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shr @t0, cl
                pop rcx
            end
            mem64[stack + frame.r9] = t0
            t0 &= 0x1
            if t0 ~= 0 then
                goto .d7d_got
            end
            t0 = mem64[stack + frame.r8]
            t0 += 1
            mem64[stack + frame.r8] = t0
            goto .d7d_ctz
        .d7d_got:
            t0 = mem64[stack + frame.r8]
            t0 += 1
            mem64[stack + frame.r9] = t0
            t0 = mem64[stack + frame.r7]
            t1 = mem64[stack + frame.r9]
            if_arch aarch64
                lsr @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shr @t0, cl
                pop rcx
            end
            mem64[stack + frame.r9] = t0
            t0 = iw
            t0 >>= 10
            t0 &= 0x3f
            mem64[stack + frame.r10] = t0
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                goto .d7d_insel
            end
            t0 = mem64[stack + frame.r10]
            if t0 == 0x03 then
                goto .d7d_dupgp
            end
            t0 = mem64[stack + frame.r10]
            if t0 == 0x01 then
                goto .d7d_dupel
            end
            t0 = mem64[stack + frame.r10]
            if t0 == 0x07 then
                goto .d7d_insgp
            end
            t0 = mem64[stack + frame.r10]
            if t0 == 0x0f then
                goto .d7d_umov
            end
            t0 = mem64[stack + frame.r10]
            if t0 ~= 0x0b then
                goto .d7e
            end
            // smov: lsz must be < 3; if Q=0 (W), lsz must be < 2
            t0 = mem64[stack + frame.r8]
            if t0 >=s 3 then
                goto .d7e
            end
            t0 = mem64[stack + frame.r25]
            if t0 ~= 0 then
                goto .d7d_smov_ok
            end
            t0 = mem64[stack + frame.r8]
            if t0 >=s 2 then
                goto .d7e
            end
        .d7d_smov_ok:
            t0 = mem64[stack + frame.r8]
            mem64[stack + frame.sp0] = t0
            t0 = mem64[stack + frame.r9]
            mem64[stack + frame.sp1] = t0
            addr.near @a0, m_smov
            goto .d7d_mv
        .d7d_umov:
            // umov: Q=1 requires lsz=3 (d); Q=0 requires lsz<3 (b/h/s)
            // Preferred alias: mov for .s and .d (lsz >= 2)
            t0 = mem64[stack + frame.r8]
            if t0 == 3 then
                a4 = 1
            else
                a4 = 0
            end
            t1 = mem64[stack + frame.r25]
            if a4 ~= t1 then
                goto .d7e
            end
            t0 = mem64[stack + frame.r8]
            mem64[stack + frame.sp0] = t0
            t0 = mem64[stack + frame.r9]
            mem64[stack + frame.sp1] = t0
            addr.near @a0, m_umov
            addr.near @a1, m_mov
            t0 = mem64[stack + frame.r8]
            if t0 >=s 2 then
                a0 = a1
            else
            end
        .d7d_mv:
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = rd
            a1 = mem64[stack + frame.r25]
            a2 = 0
            invoke a64_dis.out_reg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.sp0]
            a1 = t0
            t0 = mem64[stack + frame.sp1]
            a2 = t0
            a0 = rn
            invoke out_vlane
            goto .h_yes
        .d7d_dupgp:
            t0 = mem64[stack + frame.r8]
            if t0 ~= 3 then
                goto .d7d_dupgp_ok
            end
            t0 = mem64[stack + frame.r25]
            if t0 == 0 then
                goto .d7e
            end
        .d7d_dupgp_ok:
            t0 = mem64[stack + frame.r8]
            mem64[stack + frame.sp0] = t0
            addr.near @a0, m_dup
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = rd
            a1 = mem64[stack + frame.r25]
            t0 = mem64[stack + frame.sp0]
            a2 = t0
            invoke out_vreg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r8] = t0
            a0 = rn
            t0 = mem64[stack + frame.r8]
            if t0 == 3 then
                a1 = 1
            else
                a1 = 0
            end
            a2 = 0
            invoke a64_dis.out_reg
            goto .h_yes
        .d7d_dupel:
            t0 = mem64[stack + frame.r8]
            if t0 ~= 3 then
                goto .d7d_dupel_ok
            end
            t0 = mem64[stack + frame.r25]
            if t0 == 0 then
                goto .d7e
            end
        .d7d_dupel_ok:
            t0 = mem64[stack + frame.r8]
            mem64[stack + frame.sp0] = t0
            t0 = mem64[stack + frame.r9]
            mem64[stack + frame.sp1] = t0
            addr.near @a0, m_dup
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = rd
            a1 = mem64[stack + frame.r25]
            t0 = mem64[stack + frame.sp0]
            a2 = t0
            invoke out_vreg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.sp0]
            a1 = t0
            t0 = mem64[stack + frame.sp1]
            a2 = t0
            a0 = rn
            invoke out_vlane
            goto .h_yes
        .d7d_insgp:
            t0 = mem64[stack + frame.r25]
            if t0 == 0 then
                goto .d7e
            end
            t0 = mem64[stack + frame.r8]
            mem64[stack + frame.sp0] = t0
            t0 = mem64[stack + frame.r9]
            mem64[stack + frame.sp1] = t0
            addr.near @a0, m_mov
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = rd
            t0 = mem64[stack + frame.sp0]
            a1 = t0
            t0 = mem64[stack + frame.sp1]
            a2 = t0
            invoke out_vlane
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r8] = t0
            t0 = mem64[stack + frame.sp1]
            mem64[stack + frame.r9] = t0
            a0 = rn
            t0 = mem64[stack + frame.r8]
            if t0 == 3 then
                a1 = 1
            else
                a1 = 0
            end
            a2 = 0
            invoke a64_dis.out_reg
            goto .h_yes
        .d7d_insel:
            t0 = mem64[stack + frame.r25]
            if t0 == 0 then
                goto .d7e
            end
            a4 = 0x8400
            a5 = iw
            a5 &= a4
            if a5 ~= 0x0400 then
                goto .d7e
            end
            t0 = mem64[stack + frame.r8]
            mem64[stack + frame.sp0] = t0
            t0 = mem64[stack + frame.r9]
            mem64[stack + frame.sp1] = t0
            addr.near @a0, m_mov
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = rd
            t0 = mem64[stack + frame.sp0]
            a1 = t0
            t0 = mem64[stack + frame.sp1]
            a2 = t0
            invoke out_vlane
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.sp0]
            a1 = t0
            t0 = mem64[stack + frame.sp1]
            mem64[stack + frame.r9] = t0
            a2 = iw
            a2 >>= 11
            a2 &= 0xf
            t0 = a2
            t1 = a1
            if_arch aarch64
                lsr @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shr @t0, cl
                pop rcx
            end
            a2 = t0
            a0 = rn
            invoke out_vlane
            goto .h_yes
            // 7e. Modified immediate (movi/mvni/orr/bic/fmov, incl. FP16 fmov 0x0F00FC00):
        .d7e:
            // Check vector FP16 fmov: (w & 0xBFF8FC00) == 0x0F00FC00
            movi @a4, 0xbff8fc00
            a5 = iw
            a5 &= a4
            movi @t0, 0xf00fc00
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d7e_main
            end
            t0 = iw
            t0 >>= 16
            t0 &= 0x7
            mem64[stack + frame.r8] = t0
            t0 = iw
            t0 >>= 5
            t0 &= 0x1f
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r8]
            t1 <<= 5
            t0 |= t1
            mem64[stack + frame.r8] = t0
            t0 = 1
            mem64[stack + frame.r9] = t0
            goto .d7e_fm_e
        .d7e_main:
            movi @a4, 0x9ff80c00
            a5 = iw
            a5 &= a4
            movi @t0, 0xf000400
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d7f
            end
            t0 = iw
            t0 >>= 12
            t0 &= 0xf
            mem64[stack + frame.r7] = t0
            t0 = iw
            t0 >>= 16
            t0 &= 0x7
            mem64[stack + frame.r8] = t0
            t0 = iw
            t0 >>= 5
            t0 &= 0x1f
            mem64[stack + frame.r9] = t0
            t1 = mem64[stack + frame.r8]
            t1 <<= 5
            t0 |= t1
            mem64[stack + frame.r8] = t0
            // fmov vector imm: cmode == 0xf (U=0 -> 2s/4s; U=1 -> 2d only, Q=1)
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0x0f then
                goto .d7e_not_fm
            end
            t0 = mem64[stack + frame.r26]
            if t0 == 0 then
                goto .d7e_fm_s
            end
            t0 = mem64[stack + frame.r25]
            if t0 == 0 then
                goto .d7f
            end
            t0 = 3
            mem64[stack + frame.r9] = t0
            goto .d7e_fm_e
        .d7e_fm_s:
            t0 = 2
            mem64[stack + frame.r9] = t0
        .d7e_fm_e:
            t0 = mem64[stack + frame.r8]
            mem64[stack + frame.sp0] = t0
            t0 = mem64[stack + frame.r9]
            mem64[stack + frame.sp1] = t0
            addr.near @a0, m_fmov
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = rd
            a1 = mem64[stack + frame.r25]
            t0 = mem64[stack + frame.sp1]
            a2 = t0
            invoke out_vreg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.sp0]
            a0 = t0
            invoke ieee.out_fp_imm8
            goto .h_yes
        .d7e_not_fm:
            // cmode == 0xe: U=0 -> movi 8b/16b; U=1 -> movi 64-bit byte-mask (Q=0: dD, Q=1: vD.2d)
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0x0e then
                goto .d7e_not_e
            end
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                goto .d7e_64mask
            end
            t0 = 0
            mem64[stack + frame.r9] = t0
            t0 = 0
            mem64[stack + frame.r10] = t0
            addr.near @a0, m_movi
            goto .d7e_emit_sh
        .d7e_64mask:
            // Expand 8-bit imm8 to 64-bit byte mask in x10
            t0 = 0
            mem64[stack + frame.r10] = t0
            t0 = 0
            mem64[stack + frame.r11] = t0
        .d7e_m64_lp:
            t0 = mem64[stack + frame.r11]
            if t0 >=s 8 then
                goto .d7e_m64_go
            end
            t0 = mem64[stack + frame.r8]
            t1 = mem64[stack + frame.r11]
            if_arch aarch64
                lsr @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shr @t0, cl
                pop rcx
            end
            mem64[stack + frame.r12] = t0
            t0 &= 0x1
            if t0 == 0 then
                goto .d7e_m64_nx
            end
            t0 = 0xff
            mem64[stack + frame.r12] = t0
            t0 = mem64[stack + frame.r11]
            t0 <<= 3
            mem64[stack + frame.r13] = t0
            t0 = mem64[stack + frame.r12]
            t1 = mem64[stack + frame.r13]
            if_arch aarch64
                lsl @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shl @t0, cl
                pop rcx
            end
            mem64[stack + frame.r12] = t0
            t0 = mem64[stack + frame.r10]
            t1 = mem64[stack + frame.r12]
            t0 |= t1
            mem64[stack + frame.r10] = t0
        .d7e_m64_nx:
            t0 = mem64[stack + frame.r11]
            t0 += 1
            mem64[stack + frame.r11] = t0
            goto .d7e_m64_lp
        .d7e_m64_go:
            t0 = mem64[stack + frame.r10]
            mem64[stack + frame.sp0] = t0
            addr.near @a0, m_movi
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            t0 = mem64[stack + frame.r25]
            if t0 ~= 0 then
                goto .d7e_m64_v
            end
            a0:32 = 'd'
            a1 = rd
            invoke out_freg
            goto .d7e_m64_val
        .d7e_m64_v:
            a0 = rd
            a1 = 1
            a2 = 3
            invoke out_vreg
        .d7e_m64_val:
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.sp0]
            a0 = t0
            invoke sys.out_hex
            goto .h_yes
        .d7e_not_e:
            // cmode in 0xc..0xd: movi (U=0) / mvni (U=1) 2s/4s with msl #8/#16
            t0 = mem64[stack + frame.r7]
            if t0 <s 0x0c then
                goto .d7e_lsl
            end
            addr.near @a0, m_movi
            addr.near @a1, m_mvni
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            t0 = 2
            mem64[stack + frame.r9] = t0
            t0 = 8
            mem64[stack + frame.r10] = t0
            t0 = 16
            mem64[stack + frame.r11] = t0
            t0 = mem64[stack + frame.r7]
            if t0 == 0x0d then
                t0 = mem64[stack + frame.r11]
                mem64[stack + frame.r10] = t0
            else
                t0 = mem64[stack + frame.r10]
                mem64[stack + frame.r10] = t0
            end
            t0 = mem64[stack + frame.r10]
            t0 |= 1 << 8
            mem64[stack + frame.r10] = t0
            goto .d7e_emit_sh
        .d7e_lsl:
            // cmode in 0x0..0xb:
            //   bit 0 == 0 -> movi (U=0) / mvni (U=1)
            //   bit 0 == 1 -> orr  (U=0) / bic  (U=1)
            //   cmode < 8  -> 2s/4s (sz=2), lsl = (cmode & 6) * 4
            //   cmode >= 8 -> 4h/8h (sz=1), lsl = (cmode & 2) * 4
            t0 = mem64[stack + frame.r7]
            t0 &= 0x1
            if t0 ~= 0 then
                goto .d7e_ob
            end
            addr.near @a0, m_movi
            addr.near @a1, m_mvni
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            goto .d7e_szsh
        .d7e_ob:
            addr.near @a0, m_orr
            addr.near @a1, m_bic
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                a0 = a1
            else
            end
        .d7e_szsh:
            t0 = mem64[stack + frame.r7]
            if t0 >=s 8 then
                goto .d7e_h
            end
            t0 = 2
            mem64[stack + frame.r9] = t0
            t0 = mem64[stack + frame.r7]
            t0 &= 6
            mem64[stack + frame.r10] = t0
            t0 <<= 2
            mem64[stack + frame.r10] = t0
            goto .d7e_emit_sh
        .d7e_h:
            t0 = 1
            mem64[stack + frame.r9] = t0
            t0 = mem64[stack + frame.r7]
            t0 &= 2
            mem64[stack + frame.r10] = t0
            t0 <<= 2
            mem64[stack + frame.r10] = t0
        .d7e_emit_sh:
            t0 = mem64[stack + frame.r8]
            mem64[stack + frame.sp0] = t0
            t0 = mem64[stack + frame.r9]
            mem64[stack + frame.sp1] = t0
            t0 = mem64[stack + frame.r10]
            mem64[stack + frame.sp2] = t0
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = rd
            a1 = mem64[stack + frame.r25]
            t0 = mem64[stack + frame.sp1]
            a2 = t0
            invoke out_vreg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.sp0]
            a0 = t0
            invoke sys.out_hex
            t0 = mem64[stack + frame.sp2]
            mem64[stack + frame.r10] = t0
            if t0 == 0 then
                goto .h_yes
            end
            t0 = mem64[stack + frame.r10]
            mem64[stack + frame.sp0] = t0
            addr.near @a0, a64_dis.t_s_lsl_sp
            addr.near @a1, s_msl_sp
            t0 = mem64[stack + frame.r10]
            t0 &= 0x100
            if t0 ~= 0 then
                goto .d7e_use_msl
            end
            goto .d7e_pr_sh
        .d7e_use_msl:
            a0 = a1
        .d7e_pr_sh:
            invoke sys.out_cstr
            t0 = mem64[stack + frame.sp0]
            a0 = t0
            a0 &= 0xff
            invoke sys.out_dec
            goto .h_yes
            // 7f. Vector shift by immediate: (w & 0x9F800400) == 0x0F000400
        .d7f:
            movi @a4, 0x9f800400
            a5 = iw
            a5 &= a4
            movi @t0, 0xf000400
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .h_no
            end
            t0 = iw
            t0 >>= 19
            t0 &= 0xf
            mem64[stack + frame.r7] = t0
            if t0 == 0 then
                goto .h_no
            end
            t0 = iw
            t0 >>= 16
            t0 &= 0x7f
            mem64[stack + frame.r8] = t0
            t0 = iw
            t0 >>= 11
            t0 &= 0x1f
            mem64[stack + frame.r9] = t0
            t0 = 3
            mem64[stack + frame.r10] = t0
            t0 = mem64[stack + frame.r7]
            if t0 >=s 8 then
                goto .d7f_sz
            end
            t0 = 2
            mem64[stack + frame.r10] = t0
            t0 = mem64[stack + frame.r7]
            if t0 >=s 4 then
                goto .d7f_sz
            end
            t0 = 1
            mem64[stack + frame.r10] = t0
            t0 = mem64[stack + frame.r7]
            if t0 >=s 2 then
                goto .d7f_sz
            end
            t0 = 0
            mem64[stack + frame.r10] = t0
        .d7f_sz:
            t0 = 8
            mem64[stack + frame.r11] = t0
            t1 = mem64[stack + frame.r10]
            if_arch aarch64
                lsl @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shl @t0, cl
                pop rcx
            end
            mem64[stack + frame.r11] = t0
            // Check narrowing shifts (op5 in 0x10..0x13, sz in 0..2)
            t0 = mem64[stack + frame.r9]
            if t0 <s 0x10 then
                goto .d7f_same
            end
            t0 = mem64[stack + frame.r9]
            if t0 >s 0x13 then
                goto .d7f_wide
            end
            t0 = mem64[stack + frame.r10]
            if t0 >=s 3 then
                goto .h_no
            end
            addr.near @a4, t_shnar
        .d7f_nlp:
            a0 = mem64[a4]
            if a0 == 0 then
                goto .h_no
            end
            a5 = mem64[a4 + 16]
            t0 = a5
            t0 &= 0x1f
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r9]
            if t0 ~= t1 then
                goto .d7f_nnx
            end
            t0 = a5
            t0 >>= 8
            t0 &= 0x1
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r26]
            if t0 == t1 then
                goto .d7f_nhit
            end
        .d7f_nnx:
            a4 += 24
            goto .d7f_nlp
        .d7f_nhit:
            a1 = mem64[a4 + 8]
            t0 = mem64[stack + frame.r25]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            t0 = mem64[stack + frame.r11]
            t0 <<= 1
            mem64[stack + frame.r12] = t0
            t1 = mem64[stack + frame.r8]
            t0 -= t1
            mem64[stack + frame.r12] = t0
            t0 = mem64[stack + frame.r10]
            mem64[stack + frame.sp0] = t0
            t0 = mem64[stack + frame.r12]
            mem64[stack + frame.sp1] = t0
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = rd
            a1 = mem64[stack + frame.r25]
            t0 = mem64[stack + frame.sp0]
            a2 = t0
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rn
            a1 = 1
            t0 = mem64[stack + frame.sp0]
            a2 = t0
            a2 += 1
            invoke out_vreg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r10] = t0
            t0 = mem64[stack + frame.sp1]
            a0 = t0
            invoke sys.out_dec
            goto .h_yes
        .d7f_wide:
            // Widening shifts: op5 == 0x14, sz in 0..2
            t0 = mem64[stack + frame.r9]
            if t0 ~= 0x14 then
                goto .d7f_vfix
            end
            t0 = mem64[stack + frame.r10]
            if t0 >=s 3 then
                goto .h_no
            end
            t0 = mem64[stack + frame.r8]
            t1 = mem64[stack + frame.r11]
            t0 -= t1
            mem64[stack + frame.r12] = t0
            if t0 ~= 0 then
                goto .d7f_shll
            end
            // Preferred alias: sxtl/sxtl2/uxtl/uxtl2 when sh == 0
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                goto .d7f_uxtl
            end
            addr.near @a0, m_sxtl
            addr.near @a1, m_sxtl2
            goto .d7f_xtl_e
        .d7f_uxtl:
            addr.near @a0, m_uxtl
            addr.near @a1, m_uxtl2
        .d7f_xtl_e:
            t0 = mem64[stack + frame.r25]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            t0 = mem64[stack + frame.r10]
            mem64[stack + frame.sp0] = t0
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = rd
            a1 = 1
            t0 = mem64[stack + frame.sp0]
            a2 = t0
            a2 += 1
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rn
            a1 = mem64[stack + frame.r25]
            t0 = mem64[stack + frame.sp0]
            a2 = t0
            invoke out_vreg
            goto .h_yes
        .d7f_shll:
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                goto .d7f_ushll
            end
            addr.near @a0, m_sshll
            addr.near @a1, m_sshll2
            goto .d7f_wsh_e
        .d7f_ushll:
            addr.near @a0, m_ushll
            addr.near @a1, m_ushll2
        .d7f_wsh_e:
            t0 = mem64[stack + frame.r25]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            t0 = mem64[stack + frame.r10]
            mem64[stack + frame.sp0] = t0
            t0 = mem64[stack + frame.r12]
            mem64[stack + frame.sp1] = t0
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = rd
            a1 = 1
            t0 = mem64[stack + frame.sp0]
            a2 = t0
            a2 += 1
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rn
            a1 = mem64[stack + frame.r25]
            t0 = mem64[stack + frame.sp0]
            a2 = t0
            invoke out_vreg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r10] = t0
            t0 = mem64[stack + frame.sp1]
            a0 = t0
            invoke sys.out_dec
            goto .h_yes
        .d7f_vfix:
            // Vector fixed-point conversions: op5 == 0x1c or 0x1f, sz in {1, 2, 3}, reject .1d
            t0 = mem64[stack + frame.r10]
            if t0 <s 1 then
                goto .h_no
            end
            t0 = mem64[stack + frame.r10]
            if t0 ~= 3 then
                goto .d7f_vf_ok
            end
            t0 = mem64[stack + frame.r25]
            if t0 == 0 then
                goto .h_no
            end
        .d7f_vf_ok:
            t0 = mem64[stack + frame.r9]
            if t0 == 0x1c then
                goto .d7f_vf_i2f
            end
            t0 = mem64[stack + frame.r9]
            if t0 ~= 0x1f then
                goto .h_no
            end
            addr.near @a0, m_fcvtzs
            addr.near @a1, m_fcvtzu
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            goto .d7f_rcnt
        .d7f_vf_i2f:
            addr.near @a0, m_scvtf
            addr.near @a1, m_ucvtf
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            goto .d7f_rcnt
        .d7f_same:
            t0 = mem64[stack + frame.r10]
            if t0 ~= 3 then
                goto .d7f_sz_ok
            end
            t0 = mem64[stack + frame.r25]
            if t0 == 0 then
                goto .h_no
            end
        .d7f_sz_ok:
            addr.near @a4, t_vsh
        .d7f_slp:
            a0 = mem64[a4]
            if a0 == 0 then
                goto .h_no
            end
            a5 = mem64[a4 + 8]
            t0 = a5
            t0 &= 0x1f
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r9]
            if t0 ~= t1 then
                goto .d7f_snx
            end
            t0 = a5
            t0 >>= 8
            t0 &= 0x1
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r26]
            if t0 == t1 then
                goto .d7f_shit
            end
        .d7f_snx:
            a4 += 16
            goto .d7f_slp
        .d7f_shit:
            t0 = a5
            t0 &= 0x1000
            if t0 == 0 then
                goto .d7f_rcnt
            end
            t0 = mem64[stack + frame.r8]
            t1 = mem64[stack + frame.r11]
            t0 -= t1
            mem64[stack + frame.r12] = t0
            goto .d7f_emit
        .d7f_rcnt:
            t0 = mem64[stack + frame.r11]
            t0 <<= 1
            mem64[stack + frame.r12] = t0
            t1 = mem64[stack + frame.r8]
            t0 -= t1
            mem64[stack + frame.r12] = t0
        .d7f_emit:
            t0 = mem64[stack + frame.r12]
            mem64[stack + frame.sp0] = t0
            a1 = rd
            a2 = rn
            a3 = mem64[stack + frame.r25]
            a4 = mem64[stack + frame.r10]
            invoke out_v2
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.sp0]
            a0 = t0
            invoke sys.out_dec
            goto .h_yes
        .h_no:
            r0 = 0
            goto .h_ret
        .h_yes:
            r0 = 1
        .h_ret:
        end
        ret
    end

disasm_vec_elem_red:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let iw @ abi.s0, rd @ abi.s1, rn @ abi.s2, rm @ abi.s3, ra @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(r6: u64, r7: u64, r8: u64, r25: u64, r26: u64, r27: u64, sp0: u64, sp1: u64, sp2: u64), align 16
            iw:32 = a0:32
            rd = iw
            rd &= 31
            rn = iw
            rn >>= 5
            rn &= 31
            rm = iw
            rm >>= 16
            rm &= 31
            ra = iw
            ra >>= 10
            ra &= 31
            t0 = iw
            t0 >>= 30
            t0 &= 1
            mem64[stack + frame.r25] = t0
            t0 = iw
            t0 >>= 29
            t0 &= 1
            mem64[stack + frame.r26] = t0
            t0 = iw
            t0 >>= 22
            t0 &= 3
            mem64[stack + frame.r27] = t0
            // 7g. Vector by element (FP, Int, FP16, RDM, DotProd, I8MM, BF16, FHM, FCMA): (w & 0x9F000400) == 0x0F000000
        .d7g:
            movi @a4, 0x9f000400
            a5 = iw
            a5 &= a4
            movi @t0, 0xf000000
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d7h
            end
            t0 = iw
            t0 >>= 12
            t0 &= 0xf
            mem64[stack + frame.r7] = t0
            // Check FCMA indexed: U=1, (op4 & 1)==1 && op4 < 8, sz in {1, 2}
            t0 = mem64[stack + frame.r26]
            if t0 == 0 then
                goto .d7g_chk_dot
            end
            t0 = mem64[stack + frame.r7]
            t0 &= 0x1
            if t0 == 0 then
                goto .d7g_chk_dot
            end
            t0 = mem64[stack + frame.r7]
            if t0 >=s 8 then
                goto .d7g_chk_dot
            end
            t0 = mem64[stack + frame.r27]
            if t0 == 1 then
                goto .d7g_fcmla_h
            end
            t0 = mem64[stack + frame.r27]
            if t0 ~= 2 then
                goto .d7h
            end
            // sz == 2 (4s): requires Q==1, L==0
            t0 = mem64[stack + frame.r25]
            if t0 == 0 then
                goto .d7h
            end
            t0 = iw
            t0 &= 0x200000
            if t0 ~= 0 then
                goto .d7h
            end
            goto .d7g_fcmla_emit
        .d7g_fcmla_h:
            // sz == 1 (4h/8h): for 4h (Q==0), H (bit 11) must be 0
            t0 = mem64[stack + frame.r25]
            if t0 ~= 0 then
                goto .d7g_fcmla_emit
            end
            t0 = iw
            t0 &= 0x800
            if t0 ~= 0 then
                goto .d7h
            end
        .d7g_fcmla_emit:
            t0 = mem64[stack + frame.r7]
            t0 >>= 1
            mem64[stack + frame.r8] = t0
            mem64[stack + frame.sp0] = t0
            addr.near @a0, m_fcmla
            a1 = rd
            a2 = rn
            a3 = mem64[stack + frame.r25]
            a4 = mem64[stack + frame.r27]
            invoke out_v2
            invoke a64_dis.out_comma
            a4 = iw
            a4 >>= 20
            a4 &= 0x1
            a5 = iw
            a5 >>= 16
            a5 &= 0xf
            t0 = iw
            t0 >>= 21
            t0 &= 0x1
            mem64[stack + frame.r6] = t0
            t0 = iw
            t0 >>= 11
            t0 &= 0x1
            mem64[stack + frame.r7] = t0
            t1 = a4
            t1 <<= 4
            a0 = a5
            a0 |= t1
            t0 = mem64[stack + frame.r27]
            if t0 == 1 then
                goto .d7g_fcm_lh
            end
            a1 = 2
            a2 = mem64[stack + frame.r7]
            goto .d7g_fcm_ln
        .d7g_fcm_lh:
            a1 = 1
            t0 = mem64[stack + frame.r6]
            t1 = mem64[stack + frame.r7]
            t1 <<= 1
            t0 |= t1
            a2 = t0
        .d7g_fcm_ln:
            invoke out_vlane
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r8] = t0
            a4 = 90
            a0 = mem64[stack + frame.r8]
            a0 *= a4
            invoke sys.out_dec
            goto .h_yes
        .d7g_chk_dot:
            // DotProd/I8MM/BF16 indexed: op4 == 0xe or 0xf
            t0 = mem64[stack + frame.r7]
            if t0 == 0xe then
                goto .d7g_sdot
            end
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0xf then
                goto .d7g_chk_fhm
            end
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                goto .d7g_chk_fhm
            end
            // U=0, op4=0xf: sz=0->sudot(.4b), sz=1->bfdot(.2h), sz=2->usdot(.4b), sz=3->bfmlalb/t(.h)
            t0 = mem64[stack + frame.r27]
            if t0 == 3 then
                goto .d7g_bfmlal
            end
            t0 = mem64[stack + frame.r27]
            if t0 == 1 then
                goto .d7g_bfdot
            end
            addr.near @a0, m_sudot
            addr.near @a1, m_usdot
            t0 = mem64[stack + frame.r27]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            goto .d7g_dot4b_emit
        .d7g_sdot:
            t0 = mem64[stack + frame.r27]
            if t0 ~= 2 then
                goto .d7h
            end
            addr.near @a0, m_sdot
            addr.near @a1, m_udot
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                a0 = a1
            else
            end
        .d7g_dot4b_emit:
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = rd
            a1 = mem64[stack + frame.r25]
            a2 = 2
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rn
            a1 = mem64[stack + frame.r25]
            a2 = 0
            invoke out_vreg
            invoke a64_dis.out_comma
            addr.near @a0, s_4b
            goto .d7g_mlane_emit
        .d7g_bfdot:
            addr.near @a0, m_bfdot
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = rd
            a1 = mem64[stack + frame.r25]
            a2 = 2
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rn
            a1 = mem64[stack + frame.r25]
            a2 = 1
            invoke out_vreg
            invoke a64_dis.out_comma
            addr.near @a0, s_2h
        .d7g_mlane_emit:
            // Emit vM.<s_4b|s_2h>[(H<<1)|L] with v0..v31
            mem64[stack + frame.sp0] = a0
            a0:32 = 'v'
            invoke sys.out_push_byte
            a4 = iw
            a4 >>= 20
            a4 &= 0x1
            a5 = iw
            a5 >>= 16
            a5 &= 0xf
            t1 = a4
            t1 <<= 4
            a0 = a5
            a0 |= t1
            invoke sys.out_dec
            a0:32 = '.'
            invoke sys.out_push_byte
            t0 = mem64[stack + frame.sp0]
            a0 = t0
            invoke sys.out_cstr
            a0:32 = '['
            invoke sys.out_push_byte
            t0 = iw
            t0 >>= 21
            t0 &= 0x1
            mem64[stack + frame.r6] = t0
            t0 = iw
            t0 >>= 11
            t0 &= 0x1
            mem64[stack + frame.r7] = t0
            t0 = mem64[stack + frame.r6]
            t1 = mem64[stack + frame.r7]
            t1 <<= 1
            t0 |= t1
            a0 = t0
            invoke sys.out_dec
            a0:32 = ']'
            invoke sys.out_push_byte
            goto .h_yes
        .d7g_bfmlal:
            addr.near @a0, m_bfmlalb
            addr.near @a1, m_bfmlalt
            t0 = mem64[stack + frame.r25]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = rd
            a1 = 1
            a2 = 2
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rn
            a1 = 1
            a2 = 1
            invoke out_vreg
            invoke a64_dis.out_comma
            t0 = 1
            mem64[stack + frame.r27] = t0
            goto .d7g_lane
        .d7g_chk_fhm:
            // FHM indexed: sz == 2, (U=0, op4 in {0,4}) or (U=1, op4 in {8, 0xc})
            t0 = mem64[stack + frame.r27]
            if t0 ~= 2 then
                goto .d7g_chk_fp
            end
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                goto .d7g_fhm_u1
            end
            addr.near @a0, m_fmlal
            t0 = mem64[stack + frame.r7]
            if t0 == 0 then
                goto .d7g_fhm_emit
            end
            addr.near @a0, m_fmlsl
            t0 = mem64[stack + frame.r7]
            if t0 == 4 then
                goto .d7g_fhm_emit
            end
            goto .d7g_chk_fp
        .d7g_fhm_u1:
            addr.near @a0, m_fmlal2
            t0 = mem64[stack + frame.r7]
            if t0 == 8 then
                goto .d7g_fhm_emit
            end
            addr.near @a0, m_fmlsl2
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0xc then
                goto .d7g_chk_fp
            end
        .d7g_fhm_emit:
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = rd
            a1 = mem64[stack + frame.r25]
            a2 = 2
            invoke out_vreg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.r25]
            if t0 ~= 0 then
                goto .d7g_fhm_4h
            end
            a0:32 = 'v'
            invoke sys.out_push_byte
            a0 = rn
            invoke sys.out_dec
            a0:32 = '.'
            invoke sys.out_push_byte
            addr.near @a0, s_2h
            invoke sys.out_cstr
            goto .d7g_fhm_ln
        .d7g_fhm_4h:
            a0 = rn
            a1 = 0
            a2 = 1
            invoke out_vreg
        .d7g_fhm_ln:
            invoke a64_dis.out_comma
            t0 = 1
            mem64[stack + frame.r27] = t0
            goto .d7g_lane
        .d7g_chk_fp:
            // Check same-size FP: sz in {0(FP16), 2(s), 3(d)}
            t0 = mem64[stack + frame.r27]
            if t0 == 1 then
                goto .d7g_int
            end
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                goto .d7g_fpu1
            end
            addr.near @a0, m_fmla
            t0 = mem64[stack + frame.r7]
            if t0 == 1 then
                goto .d7g_fp_go
            end
            addr.near @a0, m_fmls
            t0 = mem64[stack + frame.r7]
            if t0 == 5 then
                goto .d7g_fp_go
            end
            addr.near @a0, m_fmul
            t0 = mem64[stack + frame.r7]
            if t0 == 9 then
                goto .d7g_fp_go
            end
            goto .d7g_int
        .d7g_fpu1:
            t0 = mem64[stack + frame.r7]
            if t0 ~= 9 then
                goto .d7g_int
            end
            addr.near @a0, m_fmulx
        .d7g_fp_go:
            t0 = mem64[stack + frame.r27]
            if t0 == 0 then
                goto .d7g_fp16
            end
            t0 = mem64[stack + frame.r27]
            if t0 ~= 3 then
                goto .d7g_same_emit
            end
            t0 = mem64[stack + frame.r25]
            if t0 == 0 then
                goto .d7h
            end
            t0 = iw
            t0 &= 0x200000
            if t0 ~= 0 then
                goto .d7h
            end
            goto .d7g_same_emit
        .d7g_fp16:
            t0 = 1
            mem64[stack + frame.r27] = t0
            goto .d7g_same_emit
        .d7g_int:
            t0 = mem64[stack + frame.r27]
            if t0 == 0 then
                goto .d7h
            end
            t0 = mem64[stack + frame.r27]
            if t0 >=s 3 then
                goto .d7h
            end
            // Same-size int: mla(U=1,0), mls(U=1,4), mul(U=0,8), sqdmulh(U=0,0xc), sqrdmulh(U=0,0xd), sqrdmlah(U=1,0xd), sqrdmlsh(U=1,0xf)
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                goto .d7g_iu1
            end
            addr.near @a0, m_mul
            t0 = mem64[stack + frame.r7]
            if t0 == 8 then
                goto .d7g_same_emit
            end
            addr.near @a0, m_sqdmulh
            t0 = mem64[stack + frame.r7]
            if t0 == 0xc then
                goto .d7g_same_emit
            end
            addr.near @a0, m_sqrdmulh
            t0 = mem64[stack + frame.r7]
            if t0 == 0xd then
                goto .d7g_same_emit
            end
            goto .d7g_long
        .d7g_iu1:
            addr.near @a0, m_mla
            t0 = mem64[stack + frame.r7]
            if t0 == 0 then
                goto .d7g_same_emit
            end
            addr.near @a0, m_mls
            t0 = mem64[stack + frame.r7]
            if t0 == 4 then
                goto .d7g_same_emit
            end
            addr.near @a0, m_sqrdmlah
            t0 = mem64[stack + frame.r7]
            if t0 == 0xd then
                goto .d7g_same_emit
            end
            addr.near @a0, m_sqrdmlsh
            t0 = mem64[stack + frame.r7]
            if t0 == 0xf then
                goto .d7g_same_emit
            end
        .d7g_long:
            // Indexed long int: t_el_long
            addr.near @a4, t_el_long
        .d7g_llp:
            a0 = mem64[a4]
            if a0 == 0 then
                goto .d7h
            end
            a5 = mem64[a4 + 16]
            t0 = a5
            t0 &= 15
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r7]
            if t0 ~= t1 then
                goto .d7g_lnx
            end
            t0 = a5
            t0 >>= 8
            t0 &= 0x1
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r26]
            if t0 == t1 then
                goto .d7g_lhit
            end
        .d7g_lnx:
            a4 += 24
            goto .d7g_llp
        .d7g_lhit:
            a1 = mem64[a4 + 8]
            t0 = mem64[stack + frame.r25]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = rd
            a1 = 1
            a2 = mem64[stack + frame.r27]
            a2 += 1
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rn
            a1 = mem64[stack + frame.r25]
            a2 = mem64[stack + frame.r27]
            invoke out_vreg
            invoke a64_dis.out_comma
            goto .d7g_lane
        .d7g_same_emit:
            a1 = rd
            a2 = rn
            a3 = mem64[stack + frame.r25]
            a4 = mem64[stack + frame.r27]
            invoke out_v2
            invoke a64_dis.out_comma
        .d7g_lane:
            // Decode vM.<h|s|d>[idx] based on sz (x27 = 1, 2, or 3)
            a4 = iw
            a4 >>= 20
            a4 &= 0x1
            a5 = iw
            a5 >>= 16
            a5 &= 0xf
            t0 = iw
            t0 >>= 21
            t0 &= 0x1
            mem64[stack + frame.r6] = t0
            t0 = iw
            t0 >>= 11
            t0 &= 0x1
            mem64[stack + frame.r7] = t0
            t0 = mem64[stack + frame.r27]
            if t0 == 1 then
                goto .d7g_lh
            end
            t1 = a4
            t1 <<= 4
            a0 = a5
            a0 |= t1
            t0 = mem64[stack + frame.r6]
            t1 = mem64[stack + frame.r7]
            t1 <<= 1
            t0 |= t1
            a2 = t0
            t0 = mem64[stack + frame.r27]
            if t0 == 3 then
                t0 = mem64[stack + frame.r7]
                a2 = t0
            else
            end
            a1 = mem64[stack + frame.r27]
            invoke out_vlane
            goto .h_yes
        .d7g_lh:
            a0 = a5
            t1 = mem64[stack + frame.r6]
            t1 <<= 1
            a2 = a4
            a2 |= t1
            t1 = mem64[stack + frame.r7]
            t1 <<= 2
            a2 |= t1
            a1 = 1
            invoke out_vlane
            goto .h_yes
            // 7h. Across-lanes reductions: (w & 0x9F3E0C00) == 0x0E300800
        .d7h:
            movi @a4, 0x9f3e0c00
            a5 = iw
            a5 &= a4
            movi @t0, 0xe300800
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .h_no
            end
            t0 = iw
            t0 >>= 12
            t0 &= 0x1f
            mem64[stack + frame.r7] = t0
            // Check FP across-lanes:
            //   FP32: U=1, Q=1, sz_lo=0, op5 in {0x0c, 0x0f} -> s, v.4s
            //   FP16: U=0, any Q, sz_lo=0, op5 in {0x0c, 0x0f} -> h, v.4h/8h
            t0 = mem64[stack + frame.r27]
            t0 &= 0x1
            if t0 ~= 0 then
                goto .d7h_int
            end
            t0 = mem64[stack + frame.r7]
            if t0 == 0x0c then
                goto .d7h_fmnm
            end
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0x0f then
                goto .d7h_int
            end
            addr.near @a0, m_fmaxv
            addr.near @a1, m_fminv
            t0 = mem64[stack + frame.r27]
            t0 &= 0x2
            if t0 ~= 0 then
                goto .d7h_fmin
            end
            goto .d7h_fp_chkq
        .d7h_fmnm:
            addr.near @a0, m_fmaxnmv
            addr.near @a1, m_fminnmv
            t0 = mem64[stack + frame.r27]
            t0 &= 0x2
            if t0 == 0 then
                goto .d7h_fp_chkq
            end
        .d7h_fmin:
            a0 = a1
        .d7h_fp_chkq:
            t0 = mem64[stack + frame.r26]
            if t0 == 0 then
                goto .d7h_fp16_emit
            end
            t0 = mem64[stack + frame.r25]
            if t0 == 0 then
                goto .d7h_int
            end
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0:32 = 's'
            a1 = rd
            invoke out_freg
            invoke a64_dis.out_comma
            a0 = rn
            a1 = 1
            a2 = 2
            invoke out_vreg
            goto .h_yes
        .d7h_fp16_emit:
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0:32 = 'h'
            a1 = rd
            invoke out_freg
            invoke a64_dis.out_comma
            a0 = rn
            a1 = mem64[stack + frame.r25]
            a2 = 1
            invoke out_vreg
            goto .h_yes
        .d7h_int:
            t0 = mem64[stack + frame.r27]
            if t0 >=s 3 then
                goto .h_no
            end
            t0 = mem64[stack + frame.r27]
            if t0 ~= 2 then
                goto .d7h_sz_ok
            end
            t0 = mem64[stack + frame.r25]
            if t0 == 0 then
                goto .h_no
            end
        .d7h_sz_ok:
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0x03 then
                goto .d7h_nonlong
            end
            addr.near @a0, m_saddlv
            addr.near @a1, m_uaddlv
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            addr.near @a4, _bhsdq_ch
            a5 = mem64[stack + frame.r27]
            a5 += 1
            t0 = a4
            t0 = mem8[t0 + a5]
            a0:32 = t0:32
            a1 = rd
            invoke out_freg
            invoke a64_dis.out_comma
            a0 = rn
            a1 = mem64[stack + frame.r25]
            a2 = mem64[stack + frame.r27]
            invoke out_vreg
            goto .h_yes
        .d7h_nonlong:
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                goto .d7h_u1
            end
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0x1b then
                goto .d7h_s
            end
            addr.near @a0, m_addv
            goto .d7h_emit
        .d7h_s:
            addr.near @a0, m_smaxv
            t0 = mem64[stack + frame.r7]
            if t0 == 0x0a then
                goto .d7h_emit
            end
            addr.near @a0, m_sminv
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0x1a then
                goto .h_no
            end
            goto .d7h_emit
        .d7h_u1:
            addr.near @a0, m_umaxv
            t0 = mem64[stack + frame.r7]
            if t0 == 0x0a then
                goto .d7h_emit
            end
            addr.near @a0, m_uminv
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0x1a then
                goto .h_no
            end
        .d7h_emit:
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            addr.near @a4, _bhsdq_ch
            t0 = a4
            t1 = mem64[stack + frame.r27]
            t0 = mem8[t0 + t1]
            a0:32 = t0:32
            a1 = rd
            invoke out_freg
            invoke a64_dis.out_comma
            a0 = rn
            a1 = mem64[stack + frame.r25]
            a2 = mem64[stack + frame.r27]
            invoke out_vreg
            goto .h_yes
        .h_no:
            r0 = 0
            goto .h_ret
        .h_yes:
            r0 = 1
        .h_ret:
        end
        ret
    end

disasm_vec_2reg:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let iw @ abi.s0, rd @ abi.s1, rn @ abi.s2, rm @ abi.s3, ra @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(r6: u64, r7: u64, r8: u64, r9: u64, r10: u64, r11: u64, r12: u64, r25: u64, r26: u64, r27: u64), align 16
            iw:32 = a0:32
            rd = iw
            rd &= 31
            rn = iw
            rn >>= 5
            rn &= 31
            rm = iw
            rm >>= 16
            rm &= 31
            ra = iw
            ra >>= 10
            ra &= 31
            t0 = iw
            t0 >>= 30
            t0 &= 1
            mem64[stack + frame.r25] = t0
            t0 = iw
            t0 >>= 29
            t0 &= 1
            mem64[stack + frame.r26] = t0
            t0 = iw
            t0 >>= 22
            t0 &= 3
            mem64[stack + frame.r27] = t0
            // 7i. Vector 2-reg misc (incl. vector FP16 0x0E780800):
        .d7i:
            // Vector FP16 2-reg misc: (w & 0x9F7E0C00) == 0x0E780800
            movi @a4, 0x9f7e0c00
            a5 = iw
            a5 &= a4
            movi @t0, 0xe780800
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d7i_main
            end
            t0 = iw
            t0 >>= 12
            t0 &= 0x1f
            mem64[stack + frame.r7] = t0
            t0 = iw
            t0 >>= 23
            t0 &= 0x1
            mem64[stack + frame.r8] = t0
            // FP16 compare-zero (sz_hi==1, op5 in 0x0c..0x0e)
            t0 = mem64[stack + frame.r8]
            if t0 == 0 then
                goto .d7i_fph_tbl
            end
            t0 = mem64[stack + frame.r7]
            if t0 == 0x0c then
                goto .d7i_fph_c
            end
            t0 = mem64[stack + frame.r7]
            if t0 == 0x0d then
                goto .d7i_fph_d
            end
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0x0e then
                goto .d7i_fph_tbl
            end
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                goto .d7i_fph_tbl
            end
            addr.near @a0, m_fcmlt
            goto .d7i_fph_z
        .d7i_fph_c:
            addr.near @a0, m_fcmgt
            addr.near @a1, m_fcmge
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            goto .d7i_fph_z
        .d7i_fph_d:
            addr.near @a0, m_fcmeq
            addr.near @a1, m_fcmle
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                a0 = a1
            else
            end
        .d7i_fph_z:
            a1 = rd
            a2 = rn
            a3 = mem64[stack + frame.r25]
            a4 = 1
            invoke out_v2
            addr.near @a0, _s_cm_z
            invoke sys.out_cstr
            goto .h_yes
        .d7i_fph_tbl:
            // Reject frint32*/frint64* (sz_hi==0 && op5>=0x1e) for FP16
            t0 = mem64[stack + frame.r8]
            if t0 ~= 0 then
                goto .d7i_fph_sc
            end
            t0 = mem64[stack + frame.r7]
            if t0 >=s 0x1e then
                goto .d7i_main
            end
        .d7i_fph_sc:
            addr.near @t0, t_vf2
            mem64[stack + frame.r10] = t0
        .d7i_fph_lp:
            t0 = mem64[stack + frame.r10]
            t0 = mem64[t0]
            a0 = t0
            if a0 == 0 then
                goto .d7i_main
            end
            t0 = mem64[stack + frame.r10]
            t0 = mem64[t0 + 8]
            mem64[stack + frame.r11] = t0
            t0 &= 0x1f
            mem64[stack + frame.r12] = t0
            t1 = mem64[stack + frame.r7]
            if t0 ~= t1 then
                goto .d7i_fph_nx
            end
            t0 = mem64[stack + frame.r11]
            t0 >>= 16
            t0 &= 0x1
            mem64[stack + frame.r12] = t0
            t1 = mem64[stack + frame.r26]
            if t0 ~= t1 then
                goto .d7i_fph_nx
            end
            t0 = mem64[stack + frame.r11]
            t0 >>= 8
            t0 &= 0x1
            mem64[stack + frame.r12] = t0
            t1 = mem64[stack + frame.r8]
            if t0 == t1 then
                goto .d7i_fph_hit
            end
        .d7i_fph_nx:
            t0 = mem64[stack + frame.r10]
            t0 += 16
            mem64[stack + frame.r10] = t0
            goto .d7i_fph_lp
        .d7i_fph_hit:
            a1 = rd
            a2 = rn
            a3 = mem64[stack + frame.r25]
            a4 = 1
            invoke out_v2
            goto .h_yes
        .d7i_main:
            movi @a4, 0x9f3e0c00
            a5 = iw
            a5 &= a4
            movi @t0, 0xe200800
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .h_no
            end
            t0 = iw
            t0 >>= 12
            t0 &= 0x1f
            mem64[stack + frame.r7] = t0
            // Special: rbit (U=1, sz=1, op5=0x05 -> 8b/16b)
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0x05 then
                goto .d7i_pl
            end
            t0 = mem64[stack + frame.r26]
            if t0 == 0 then
                goto .d7i_pl
            end
            t0 = mem64[stack + frame.r27]
            if t0 ~= 1 then
                goto .d7i_pl
            end
            addr.near @a0, m_rbit
            a1 = rd
            a2 = rn
            a3 = mem64[stack + frame.r25]
            a4 = 0
            invoke out_v2
            goto .h_yes
        .d7i_pl:
            // Pairwise long: saddlp/uaddlp (op5=0x02), sadalp/uadalp (op5=0x06), sz in 0..2
            t0 = mem64[stack + frame.r27]
            if t0 >=s 3 then
                goto .d7i_tbl
            end
            t0 = mem64[stack + frame.r7]
            if t0 == 0x02 then
                goto .d7i_pl_a
            end
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0x06 then
                goto .d7i_nar
            end
            addr.near @a0, m_sadalp
            addr.near @a1, m_uadalp
            goto .d7i_pl_go
        .d7i_pl_a:
            addr.near @a0, m_saddlp
            addr.near @a1, m_uaddlp
        .d7i_pl_go:
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = rd
            a1 = mem64[stack + frame.r25]
            a2 = mem64[stack + frame.r27]
            a2 += 1
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rn
            a1 = mem64[stack + frame.r25]
            a2 = mem64[stack + frame.r27]
            invoke out_vreg
            goto .h_yes
        .d7i_nar:
            // Narrowing: xtn(U=0,op5=0x12), sqxtun(U=1,op5=0x12), sqxtn(U=0,op5=0x14), uqxtn(U=1,op5=0x14)
            t0 = mem64[stack + frame.r7]
            if t0 == 0x12 then
                goto .d7i_n12
            end
            t0 = mem64[stack + frame.r7]
            if t0 == 0x14 then
                goto .d7i_n14
            end
            t0 = mem64[stack + frame.r7]
            if t0 == 0x13 then
                goto .d7i_shll
            end
            t0 = mem64[stack + frame.r7]
            if t0 == 0x16 then
                goto .d7i_fcvtn
            end
            t0 = mem64[stack + frame.r7]
            if t0 == 0x17 then
                goto .d7i_fcvtl
            end
            goto .d7i_tbl
        .d7i_n12:
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                goto .d7i_sqxtun
            end
            addr.near @a0, m_xtn
            addr.near @a1, m_xtn2
            goto .d7i_nar_emit
        .d7i_sqxtun:
            addr.near @a0, m_sqxtun
            addr.near @a1, m_sqxtun2
            goto .d7i_nar_emit
        .d7i_n14:
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                goto .d7i_uqxtn
            end
            addr.near @a0, m_sqxtn
            addr.near @a1, m_sqxtn2
            goto .d7i_nar_emit
        .d7i_uqxtn:
            addr.near @a0, m_uqxtn
            addr.near @a1, m_uqxtn2
        .d7i_nar_emit:
            t0 = mem64[stack + frame.r25]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = rd
            a1 = mem64[stack + frame.r25]
            a2 = mem64[stack + frame.r27]
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rn
            a1 = 1
            a2 = mem64[stack + frame.r27]
            a2 += 1
            invoke out_vreg
            goto .h_yes
        .d7i_shll:
            // shll / shll2: U=1, op5=0x13, sz in 0..2
            t0 = mem64[stack + frame.r26]
            if t0 == 0 then
                goto .d7i_tbl
            end
            addr.near @a0, m_shll
            addr.near @a1, m_shll2
            t0 = mem64[stack + frame.r25]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = rd
            a1 = 1
            a2 = mem64[stack + frame.r27]
            a2 += 1
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rn
            a1 = mem64[stack + frame.r25]
            a2 = mem64[stack + frame.r27]
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = 8
            t0 = a0
            t1 = mem64[stack + frame.r27]
            if_arch aarch64
                lsl @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shl @t0, cl
                pop rcx
            end
            a0 = t0
            invoke sys.out_dec
            goto .h_yes
        .d7i_fcvtn:
            // fcvtn/fcvtn2 (U=0, sz in 0..1), bfcvtn/bfcvtn2 (U=0, sz=2), fcvtxn/fcvtxn2 (U=1, sz=1)
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                goto .d7i_fcvtxn
            end
            t0 = mem64[stack + frame.r27]
            if t0 == 2 then
                goto .d7i_bfcvtn
            end
            t0 = mem64[stack + frame.r27]
            if t0 >s 2 then
                goto .d7i_tbl
            end
            addr.near @a0, m_fcvtn
            addr.near @a1, m_fcvtn2
            goto .d7i_fn_emit
        .d7i_bfcvtn:
            addr.near @a0, m_bfcvtn
            addr.near @a1, m_bfcvtn2
            t0 = mem64[stack + frame.r25]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = rd
            a1 = mem64[stack + frame.r25]
            a2 = 1
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rn
            a1 = 1
            a2 = 2
            invoke out_vreg
            goto .h_yes
        .d7i_fcvtxn:
            t0 = mem64[stack + frame.r27]
            if t0 ~= 1 then
                goto .d7i_tbl
            end
            addr.near @a0, m_fcvtxn
            addr.near @a1, m_fcvtxn2
        .d7i_fn_emit:
            t0 = mem64[stack + frame.r25]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = rd
            a1 = mem64[stack + frame.r25]
            a2 = mem64[stack + frame.r27]
            a2 += 1
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rn
            a1 = 1
            a2 = mem64[stack + frame.r27]
            a2 += 2
            invoke out_vreg
            goto .h_yes
        .d7i_fcvtl:
            // fcvtl / fcvtl2 (U=0, sz in 0..1)
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                goto .d7i_tbl
            end
            t0 = mem64[stack + frame.r27]
            if t0 >=s 2 then
                goto .d7i_tbl
            end
            addr.near @a0, m_fcvtl
            addr.near @a1, m_fcvtl2
            t0 = mem64[stack + frame.r25]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = rd
            a1 = 1
            a2 = mem64[stack + frame.r27]
            a2 += 2
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rn
            a1 = mem64[stack + frame.r25]
            a2 = mem64[stack + frame.r27]
            a2 += 1
            invoke out_vreg
            goto .h_yes
        .d7i_tbl:
            // Scan t_vi2 for same-arrangement integer 2-reg misc
            addr.near @t0, t_vi2
            mem64[stack + frame.r8] = t0
        .d7i_ilp:
            t0 = mem64[stack + frame.r8]
            t0 = mem64[t0]
            a0 = t0
            if a0 == 0 then
                goto .d7i_cmp0
            end
            t0 = mem64[stack + frame.r8]
            t0 = mem64[t0 + 8]
            mem64[stack + frame.r9] = t0
            t0 &= 0x1f
            mem64[stack + frame.r10] = t0
            t1 = mem64[stack + frame.r7]
            if t0 ~= t1 then
                goto .d7i_inx
            end
            t0 = mem64[stack + frame.r9]
            t0 >>= 8
            t0 &= 0x1
            mem64[stack + frame.r11] = t0
            t1 = mem64[stack + frame.r26]
            if t0 == t1 then
                goto .d7i_ihit
            end
        .d7i_inx:
            t0 = mem64[stack + frame.r8]
            t0 += 16
            mem64[stack + frame.r8] = t0
            goto .d7i_ilp
        .d7i_ihit:
            t0 = mem64[stack + frame.r27]
            if t0 ~= 3 then
                goto .d7i_imsk
            end
            t0 = mem64[stack + frame.r25]
            if t0 == 0 then
                goto .d7i_cmp0
            end
        .d7i_imsk:
            t0 = mem64[stack + frame.r9]
            t0 >>= 16
            t0 &= 0xf
            mem64[stack + frame.r10] = t0
            t1 = mem64[stack + frame.r27]
            if_arch aarch64
                lsr @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shr @t0, cl
                pop rcx
            end
            mem64[stack + frame.r10] = t0
            t0 &= 0x1
            if t0 == 0 then
                goto .d7i_cmp0
            end
            goto .d7i_v2
        .d7i_cmp0:
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0x08 then
                goto .d7i_c9
            end
            addr.near @a0, m_cmgt
            addr.near @a1, m_cmge
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            goto .d7i_v2_z
        .d7i_c9:
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0x09 then
                goto .d7i_ca
            end
            addr.near @a0, m_cmeq
            addr.near @a1, m_cmle
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            goto .d7i_v2_z
        .d7i_ca:
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                goto .d7i_fp
            end
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0x0a then
                goto .d7i_fp
            end
            addr.near @a0, m_cmlt
        .d7i_v2_z:
            t0 = mem64[stack + frame.r27]
            if t0 ~= 3 then
                goto .d7i_v2_z_ok
            end
            t0 = mem64[stack + frame.r25]
            if t0 == 0 then
                goto .h_no
            end
        .d7i_v2_z_ok:
            a1 = rd
            a2 = rn
            a3 = mem64[stack + frame.r25]
            a4 = mem64[stack + frame.r27]
            invoke out_v2
            addr.near @a0, _s_cm_0
            invoke sys.out_cstr
            goto .h_yes
        .d7i_v2:
            a1 = rd
            a2 = rn
            a3 = mem64[stack + frame.r25]
            a4 = mem64[stack + frame.r27]
            invoke out_v2
            goto .h_yes
        .d7i_fp:
            t0 = mem64[stack + frame.r27]
            t0 >>= 1
            t0 &= 0x1
            mem64[stack + frame.r8] = t0
            t0 = mem64[stack + frame.r27]
            t0 &= 1
            mem64[stack + frame.r9] = t0
            t0 += 2
            mem64[stack + frame.r9] = t0
            // Check FP compare zero (sz_hi == 1, op5 in 0x0c..0x0e)
            t0 = mem64[stack + frame.r8]
            if t0 == 0 then
                goto .d7i_fp_scan
            end
            t0 = mem64[stack + frame.r7]
            if t0 == 0x0c then
                goto .d7i_fcz_c
            end
            t0 = mem64[stack + frame.r7]
            if t0 == 0x0d then
                goto .d7i_fcz_d
            end
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0x0e then
                goto .d7i_fp_scan
            end
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                goto .d7i_fp_scan
            end
            addr.near @a0, m_fcmlt
            goto .d7i_fcz_emit
        .d7i_fcz_c:
            addr.near @a0, m_fcmgt
            addr.near @a1, m_fcmge
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            goto .d7i_fcz_emit
        .d7i_fcz_d:
            addr.near @a0, m_fcmeq
            addr.near @a1, m_fcmle
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                a0 = a1
            else
            end
        .d7i_fcz_emit:
            t0 = mem64[stack + frame.r9]
            if t0 ~= 3 then
                goto .d7i_fcz_ok
            end
            t0 = mem64[stack + frame.r25]
            if t0 == 0 then
                goto .h_no
            end
        .d7i_fcz_ok:
            a1 = rd
            a2 = rn
            a3 = mem64[stack + frame.r25]
            a4 = mem64[stack + frame.r9]
            invoke out_v2
            addr.near @a0, _s_cm_z
            invoke sys.out_cstr
            goto .h_yes
        .d7i_fp_scan:
            addr.near @t0, t_vf2
            mem64[stack + frame.r10] = t0
        .d7i_flp:
            t0 = mem64[stack + frame.r10]
            t0 = mem64[t0]
            a0 = t0
            if a0 == 0 then
                goto .h_no
            end
            t0 = mem64[stack + frame.r10]
            t0 = mem64[t0 + 8]
            mem64[stack + frame.r11] = t0
            t0 &= 0x1f
            mem64[stack + frame.r12] = t0
            t1 = mem64[stack + frame.r7]
            if t0 ~= t1 then
                goto .d7i_fnx
            end
            t0 = mem64[stack + frame.r11]
            t0 >>= 16
            t0 &= 0x1
            mem64[stack + frame.r12] = t0
            t1 = mem64[stack + frame.r26]
            if t0 ~= t1 then
                goto .d7i_fnx
            end
            t0 = mem64[stack + frame.r11]
            t0 >>= 8
            t0 &= 0x1
            mem64[stack + frame.r12] = t0
            t1 = mem64[stack + frame.r8]
            if t0 == t1 then
                goto .d7i_fp_e
            end
        .d7i_fnx:
            t0 = mem64[stack + frame.r10]
            t0 += 16
            mem64[stack + frame.r10] = t0
            goto .d7i_flp
        .d7i_fp_e:
            t0 = mem64[stack + frame.r9]
            if t0 ~= 3 then
                goto .d7i_fp_ok
            end
            t0 = mem64[stack + frame.r25]
            if t0 == 0 then
                goto .h_no
            end
        .d7i_fp_ok:
            a1 = rd
            a2 = rn
            a3 = mem64[stack + frame.r25]
            a4 = mem64[stack + frame.r9]
            invoke out_v2
            goto .h_yes
        .h_no:
            r0 = 0
            goto .h_ret
        .h_yes:
            r0 = 1
        .h_ret:
        end
        ret
    end

disasm_vec_3op:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let iw @ abi.s0, rd @ abi.s1, rn @ abi.s2, rm @ abi.s3, ra @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(r6: u64, r7: u64, r8: u64, r9: u64, r10: u64, r11: u64, r12: u64, r13: u64, r25: u64, r26: u64, r27: u64, sp0: u64, sp1: u64, sp2: u64), align 16
            iw:32 = a0:32
            rd = iw
            rd &= 31
            rn = iw
            rn >>= 5
            rn &= 31
            rm = iw
            rm >>= 16
            rm &= 31
            ra = iw
            ra >>= 10
            ra &= 31
            t0 = iw
            t0 >>= 30
            t0 &= 1
            mem64[stack + frame.r25] = t0
            t0 = iw
            t0 >>= 29
            t0 &= 1
            mem64[stack + frame.r26] = t0
            t0 = iw
            t0 >>= 22
            t0 &= 3
            mem64[stack + frame.r27] = t0
            // 7j. Vector 3-same (incl. 3-same-extra: RDM, DotProd, I8MM, BF16, FCMA; FP16; FHM):
        .d7j:
            // Vector 3-same-extra: (w & 0x9F200400) == 0x0E000400 (bit 21 == 0, bit 10 == 1)
            movi @a4, 0x9f200400
            a5 = iw
            a5 &= a4
            movi @t0, 0xe000400
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d7j_main
            end
            t0 = iw
            t0 >>= 11
            t0 &= 0x1f
            mem64[stack + frame.r7] = t0
            // RDM sqrdmlah/sqrdmlsh: U=1, sz in 1..2, op5 in 0x10..0x11
            t0 = mem64[stack + frame.r26]
            if t0 == 0 then
                goto .d7j_ex_u0
            end
            t0 = mem64[stack + frame.r7]
            if t0 == 0x10 then
                goto .d7j_rdm
            end
            t0 = mem64[stack + frame.r7]
            if t0 == 0x11 then
                goto .d7j_rdm
            end
            // FCMA fcadd: U=1, sz in 1..3, op5 in {0x1c, 0x1e}
            t0 = mem64[stack + frame.r7]
            if t0 == 0x1c then
                goto .d7j_fcadd
            end
            t0 = mem64[stack + frame.r7]
            if t0 == 0x1e then
                goto .d7j_fcadd
            end
            // FCMA fcmla: U=1, sz in 1..3, op5 in 0x18..0x1b
            t0 = mem64[stack + frame.r7]
            if t0 <s 0x18 then
                goto .d7j_ex_u1_dot
            end
            t0 = mem64[stack + frame.r7]
            if t0 <=s 0x1b then
                goto .d7j_fcmla
            end
        .d7j_ex_u1_dot:
            // udot (sz=2, op5=0x12), ummla (Q=1, sz=2, op5=0x14), bfdot (sz=1, op5=0x1f), bfmmla (Q=1, sz=1, op5=0x1d), bfmlalb/t (sz=3, op5=0x1f)
            t0 = mem64[stack + frame.r27]
            if t0 ~= 2 then
                goto .d7j_ex_u1_bf
            end
            t0 = mem64[stack + frame.r7]
            if t0 == 0x12 then
                goto .d7j_udot
            end
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0x14 then
                goto .d7j_fp16
            end
            t0 = mem64[stack + frame.r25]
            if t0 == 0 then
                goto .d7j_fp16
            end
            addr.near @a0, m_ummla
            goto .d7j_mmla_e
        .d7j_udot:
            addr.near @a0, m_udot
            goto .d7j_dot_e
        .d7j_ex_u1_bf:
            t0 = mem64[stack + frame.r27]
            if t0 ~= 1 then
                goto .d7j_ex_u1_bfm
            end
            t0 = mem64[stack + frame.r7]
            if t0 == 0x1f then
                goto .d7j_bfdot
            end
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0x1d then
                goto .d7j_fp16
            end
            t0 = mem64[stack + frame.r25]
            if t0 == 0 then
                goto .d7j_fp16
            end
            addr.near @a0, m_bfmmla
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = rd
            a1 = 1
            a2 = 2
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rn
            a1 = 1
            a2 = 1
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rm
            a1 = 1
            a2 = 1
            invoke out_vreg
            goto .h_yes
        .d7j_bfdot:
            addr.near @a0, m_bfdot
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = rd
            a1 = mem64[stack + frame.r25]
            a2 = 2
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rn
            a1 = mem64[stack + frame.r25]
            a2 = 1
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rm
            a1 = mem64[stack + frame.r25]
            a2 = 1
            invoke out_vreg
            goto .h_yes
        .d7j_ex_u1_bfm:
            t0 = mem64[stack + frame.r27]
            if t0 ~= 3 then
                goto .d7j_fp16
            end
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0x1f then
                goto .d7j_fp16
            end
            addr.near @a0, m_bfmlalb
            addr.near @a1, m_bfmlalt
            t0 = mem64[stack + frame.r25]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = rd
            a1 = 1
            a2 = 2
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rn
            a1 = 1
            a2 = 1
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rm
            a1 = 1
            a2 = 1
            invoke out_vreg
            goto .h_yes
        .d7j_rdm:
            t0 = mem64[stack + frame.r27]
            if t0 <s 1 then
                goto .d7j_fp16
            end
            t0 = mem64[stack + frame.r27]
            if t0 >s 2 then
                goto .d7j_fp16
            end
            addr.near @a0, m_sqrdmlah
            addr.near @a1, m_sqrdmlsh
            t0 = iw
            t0 &= 1 << 11
            if t0 ~= 0 then
                a0 = a1
            else
            end
            a1 = rd
            a2 = rn
            a3 = rm
            a4 = mem64[stack + frame.r25]
            a5 = mem64[stack + frame.r27]
            invoke out_v3
            goto .h_yes
        .d7j_fcadd:
            t0 = mem64[stack + frame.r27]
            if t0 == 0 then
                goto .d7j_fp16
            end
            t0 = mem64[stack + frame.r27]
            if t0 ~= 3 then
                goto .d7j_fca_ok
            end
            t0 = mem64[stack + frame.r25]
            if t0 == 0 then
                goto .d7j_fp16
            end
        .d7j_fca_ok:
            addr.near @a0, m_fcadd
            a1 = rd
            a2 = rn
            a3 = rm
            a4 = mem64[stack + frame.r25]
            a5 = mem64[stack + frame.r27]
            invoke out_v3
            invoke a64_dis.out_comma
            a0 = 90
            a1 = 270
            t0 = iw
            t0 &= 1 << 12
            if t0 ~= 0 then
                a0 = a1
            else
            end
            invoke sys.out_dec
            goto .h_yes
        .d7j_fcmla:
            t0 = mem64[stack + frame.r27]
            if t0 == 0 then
                goto .d7j_fp16
            end
            t0 = mem64[stack + frame.r27]
            if t0 ~= 3 then
                goto .d7j_fcm_ok
            end
            t0 = mem64[stack + frame.r25]
            if t0 == 0 then
                goto .d7j_fp16
            end
        .d7j_fcm_ok:
            addr.near @a0, m_fcmla
            a1 = rd
            a2 = rn
            a3 = rm
            a4 = mem64[stack + frame.r25]
            a5 = mem64[stack + frame.r27]
            invoke out_v3
            invoke a64_dis.out_comma
            a0 = iw
            a0 >>= 11
            a0 &= 0x3
            a4 = 90
            a0 *= a4
            invoke sys.out_dec
            goto .h_yes
        .d7j_ex_u0:
            // U=0: sdot(sz=2,0x12), usdot(sz=2,0x13), smmla(Q=1,sz=2,0x14), usmmla(Q=1,sz=2,0x15)
            t0 = mem64[stack + frame.r27]
            if t0 ~= 2 then
                goto .d7j_fp16
            end
            t0 = mem64[stack + frame.r7]
            if t0 == 0x12 then
                goto .d7j_sdot
            end
            t0 = mem64[stack + frame.r7]
            if t0 == 0x13 then
                goto .d7j_usdot
            end
            t0 = mem64[stack + frame.r25]
            if t0 == 0 then
                goto .d7j_fp16
            end
            addr.near @a0, m_smmla
            t0 = mem64[stack + frame.r7]
            if t0 == 0x14 then
                goto .d7j_mmla_e
            end
            addr.near @a0, m_usmmla
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0x15 then
                goto .d7j_fp16
            end
        .d7j_mmla_e:
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = rd
            a1 = 1
            a2 = 2
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rn
            a1 = 1
            a2 = 0
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rm
            a1 = 1
            a2 = 0
            invoke out_vreg
            goto .h_yes
        .d7j_sdot:
            addr.near @a0, m_sdot
            goto .d7j_dot_e
        .d7j_usdot:
            addr.near @a0, m_usdot
        .d7j_dot_e:
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = rd
            a1 = mem64[stack + frame.r25]
            a2 = 2
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rn
            a1 = mem64[stack + frame.r25]
            a2 = 0
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rm
            a1 = mem64[stack + frame.r25]
            a2 = 0
            invoke out_vreg
            goto .h_yes
        .d7j_fp16:
            // Vector FP16 3-same: (w & 0x9F60C400) == 0x0E400400
            movi @a4, 0x9f60c400
            a5 = iw
            a5 &= a4
            movi @t0, 0xe400400
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d7j_main
            end
            t0 = iw
            t0 >>= 11
            t0 &= 0x7
            mem64[stack + frame.r7] = t0
            t0 |= 0x18
            mem64[stack + frame.r7] = t0
            t0 = iw
            t0 >>= 23
            t0 &= 0x1
            mem64[stack + frame.r12] = t0
            addr.near @t0, t_f3
            mem64[stack + frame.r8] = t0
        .d7j_fph_lp:
            t0 = mem64[stack + frame.r8]
            t0 = mem64[t0]
            a0 = t0
            if a0 == 0 then
                goto .d7j_main
            end
            t0 = mem64[stack + frame.r8]
            t0 = mem64[t0 + 8]
            mem64[stack + frame.r9] = t0
            t0 &= 0x1f
            mem64[stack + frame.r10] = t0
            t1 = mem64[stack + frame.r7]
            if t0 ~= t1 then
                goto .d7j_fph_nx
            end
            t0 = mem64[stack + frame.r9]
            t0 >>= 16
            t0 &= 0x1
            mem64[stack + frame.r11] = t0
            t1 = mem64[stack + frame.r26]
            if t0 ~= t1 then
                goto .d7j_fph_nx
            end
            t0 = mem64[stack + frame.r9]
            t0 >>= 8
            t0 &= 0x1
            mem64[stack + frame.r11] = t0
            t1 = mem64[stack + frame.r12]
            if t0 == t1 then
                goto .d7j_fph_hit
            end
        .d7j_fph_nx:
            t0 = mem64[stack + frame.r8]
            t0 += 16
            mem64[stack + frame.r8] = t0
            goto .d7j_fph_lp
        .d7j_fph_hit:
            a1 = rd
            a2 = rn
            a3 = rm
            a4 = mem64[stack + frame.r25]
            a5 = 1
            invoke out_v3
            goto .h_yes
        .d7j_main:
            movi @a4, 0x9f200400
            a5 = iw
            a5 &= a4
            movi @t0, 0xe200400
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .d7k
            end
            t0 = iw
            t0 >>= 11
            t0 &= 0x1f
            mem64[stack + frame.r7] = t0
            if t0 ~= 0x03 then
                goto .d7j_int
            end
            // Bitwise 3-same
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                goto .d7j_bw
            end
            t0 = mem64[stack + frame.r27]
            if t0 ~= 2 then
                goto .d7j_bw
            end
            if rn ~= rm then
                goto .d7j_bw
            end
            addr.near @a0, m_mov
            a1 = rd
            a2 = rn
            a3 = mem64[stack + frame.r25]
            a4 = 0
            invoke out_v2
            goto .h_yes
        .d7j_bw:
            t0 = mem64[stack + frame.r27]
            t1 = mem64[stack + frame.r26]
            t1 <<= 2
            t0 |= t1
            mem64[stack + frame.r8] = t0
            addr.near @a4, t_bw_names
            t0 = a4
            t1 = mem64[stack + frame.r8]
            t0 = mem64[t0 + t1 * 8]
            a0 = t0
            a1 = rd
            a2 = rn
            a3 = rm
            a4 = mem64[stack + frame.r25]
            a5 = 0
            invoke out_v3
            goto .h_yes
        .d7j_int:
            // Search t_i3 for matching (u, op5)
            addr.near @t0, t_i3
            mem64[stack + frame.r8] = t0
        .d7j_ilp:
            t0 = mem64[stack + frame.r8]
            t0 = mem64[t0]
            a0 = t0
            if a0 == 0 then
                goto .d7j_fp
            end
            t0 = mem64[stack + frame.r8]
            t0 = mem64[t0 + 8]
            mem64[stack + frame.r9] = t0
            t0 &= 0x1f
            mem64[stack + frame.r10] = t0
            t1 = mem64[stack + frame.r7]
            if t0 ~= t1 then
                goto .d7j_inx
            end
            t0 = mem64[stack + frame.r9]
            t0 >>= 8
            t0 &= 0x1
            mem64[stack + frame.r11] = t0
            t1 = mem64[stack + frame.r26]
            if t0 == t1 then
                goto .d7j_ihit
            end
        .d7j_inx:
            t0 = mem64[stack + frame.r8]
            t0 += 16
            mem64[stack + frame.r8] = t0
            goto .d7j_ilp
        .d7j_ihit:
            t0 = mem64[stack + frame.r27]
            if t0 ~= 3 then
                goto .d7j_imsk
            end
            t0 = mem64[stack + frame.r25]
            if t0 == 0 then
                goto .h_no
            end
        .d7j_imsk:
            t0 = mem64[stack + frame.r9]
            t0 >>= 16
            t0 &= 0xf
            mem64[stack + frame.r10] = t0
            t1 = mem64[stack + frame.r27]
            if_arch aarch64
                lsr @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shr @t0, cl
                pop rcx
            end
            mem64[stack + frame.r10] = t0
            t0 &= 0x1
            if t0 == 0 then
                goto .h_no
            end
        .d7j_iok:
            a1 = rd
            a2 = rn
            a3 = rm
            a4 = mem64[stack + frame.r25]
            a5 = mem64[stack + frame.r27]
            invoke out_v3
            goto .h_yes
        .d7j_fp:
            t0 = mem64[stack + frame.r27]
            t0 >>= 1
            t0 &= 0x1
            mem64[stack + frame.r12] = t0
            t0 = mem64[stack + frame.r27]
            t0 &= 1
            mem64[stack + frame.r13] = t0
            t0 += 2
            mem64[stack + frame.r13] = t0
            addr.near @t0, t_f3
            mem64[stack + frame.r8] = t0
        .d7j_flp:
            t0 = mem64[stack + frame.r8]
            t0 = mem64[t0]
            a0 = t0
            if a0 == 0 then
                goto .d7j_fhm
            end
            t0 = mem64[stack + frame.r8]
            t0 = mem64[t0 + 8]
            mem64[stack + frame.r9] = t0
            t0 &= 0x1f
            mem64[stack + frame.r10] = t0
            t1 = mem64[stack + frame.r7]
            if t0 ~= t1 then
                goto .d7j_fnx
            end
            t0 = mem64[stack + frame.r9]
            t0 >>= 16
            t0 &= 0x1
            mem64[stack + frame.r11] = t0
            t1 = mem64[stack + frame.r26]
            if t0 ~= t1 then
                goto .d7j_fnx
            end
            t0 = mem64[stack + frame.r9]
            t0 >>= 8
            t0 &= 0x1
            mem64[stack + frame.r11] = t0
            t1 = mem64[stack + frame.r12]
            if t0 == t1 then
                goto .d7j_fhit
            end
        .d7j_fnx:
            t0 = mem64[stack + frame.r8]
            t0 += 16
            mem64[stack + frame.r8] = t0
            goto .d7j_flp
        .d7j_fhm:
            // FHM vector: (U=0, op5=0x1d) -> fmlal/fmlsl; (U=1, op5=0x19) -> fmlal2/fmlsl2; sz in {0, 2}
            t0 = mem64[stack + frame.r27]
            t0 &= 0x1
            if t0 ~= 0 then
                goto .h_no
            end
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                goto .d7j_fhm2
            end
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0x1d then
                goto .h_no
            end
            addr.near @a0, m_fmlal
            addr.near @a1, m_fmlsl
            goto .d7j_fhm_e
        .d7j_fhm2:
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0x19 then
                goto .h_no
            end
            addr.near @a0, m_fmlal2
            addr.near @a1, m_fmlsl2
        .d7j_fhm_e:
            t0 = mem64[stack + frame.r27]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = rd
            a1 = mem64[stack + frame.r25]
            a2 = 2
            invoke out_vreg
            invoke a64_dis.out_comma
            t0 = mem64[stack + frame.r25]
            if t0 ~= 0 then
                goto .d7j_fhm_4h
            end
            a0:32 = 'v'
            invoke sys.out_push_byte
            a0 = rn
            invoke sys.out_dec
            a0:32 = '.'
            invoke sys.out_push_byte
            addr.near @a0, s_2h
            invoke sys.out_cstr
            invoke a64_dis.out_comma
            a0:32 = 'v'
            invoke sys.out_push_byte
            a0 = rm
            invoke sys.out_dec
            a0:32 = '.'
            invoke sys.out_push_byte
            addr.near @a0, s_2h
            invoke sys.out_cstr
            goto .h_yes
        .d7j_fhm_4h:
            a0 = rn
            a1 = 0
            a2 = 1
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rm
            a1 = 0
            a2 = 1
            invoke out_vreg
            goto .h_yes
        .d7j_fhit:
            t0 = mem64[stack + frame.r13]
            if t0 ~= 3 then
                goto .d7j_fok
            end
            t0 = mem64[stack + frame.r25]
            if t0 == 0 then
                goto .h_no
            end
        .d7j_fok:
            a1 = rd
            a2 = rn
            a3 = rm
            a4 = mem64[stack + frame.r25]
            a5 = mem64[stack + frame.r13]
            invoke out_v3
            goto .h_yes
            // 7k. Vector 3-different (long / wide / narrow + *2): (w & 0x9F200C00) == 0x0E200000
        .d7k:
            movi @a4, 0x9f200c00
            a5 = iw
            a5 &= a4
            movi @t0, 0xe200000
            mem64[stack + frame.r6] = t0
            t1 = mem64[stack + frame.r6]
            if a5 ~= t1 then
                goto .h_no
            end
            t0 = iw
            t0 >>= 12
            t0 &= 0xf
            mem64[stack + frame.r7] = t0
            // PMULL/PMULL2 64x64->128: U=0, sz=3, op4=0xe
            t0 = mem64[stack + frame.r26]
            if t0 ~= 0 then
                goto .d7k_scan
            end
            t0 = mem64[stack + frame.r27]
            if t0 ~= 3 then
                goto .d7k_scan
            end
            t0 = mem64[stack + frame.r7]
            if t0 ~= 0xe then
                goto .d7k_scan
            end
            addr.near @a0, m_pmull
            addr.near @a1, m_pmull2
            t0 = mem64[stack + frame.r25]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            a0:32 = 'v'
            invoke sys.out_push_byte
            a0 = rd
            invoke sys.out_dec
            a0:32 = '.'
            invoke sys.out_push_byte
            addr.near @a0, s_1q
            invoke sys.out_cstr
            invoke a64_dis.out_comma
            a0 = rn
            a1 = mem64[stack + frame.r25]
            a2 = 3
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rm
            a1 = mem64[stack + frame.r25]
            a2 = 3
            invoke out_vreg
            goto .h_yes
        .d7k_scan:
            addr.near @t0, t_3diff
            mem64[stack + frame.r8] = t0
        .d7k_lp:
            t0 = mem64[stack + frame.r8]
            t0 = mem64[t0]
            a0 = t0
            if a0 == 0 then
                goto .h_no
            end
            t0 = mem64[stack + frame.r8]
            t0 = mem64[t0 + 16]
            mem64[stack + frame.r9] = t0
            t0 &= 15
            mem64[stack + frame.r10] = t0
            t1 = mem64[stack + frame.r7]
            if t0 ~= t1 then
                goto .d7k_nx
            end
            t0 = mem64[stack + frame.r9]
            t0 >>= 8
            t0 &= 0x1
            mem64[stack + frame.r10] = t0
            t1 = mem64[stack + frame.r26]
            if t0 == t1 then
                goto .d7k_hit
            end
        .d7k_nx:
            t0 = mem64[stack + frame.r8]
            t0 += 24
            mem64[stack + frame.r8] = t0
            goto .d7k_lp
        .d7k_hit:
            t0 = mem64[stack + frame.r9]
            t0 >>= 16
            t0 &= 0xf
            mem64[stack + frame.r10] = t0
            t1 = mem64[stack + frame.r27]
            if_arch aarch64
                lsr @t0, @t0, @t1
            elseif_arch x86
                push rcx
                mov rcx, @t1
                shr @t0, cl
                pop rcx
            end
            mem64[stack + frame.r10] = t0
            t0 &= 0x1
            if t0 == 0 then
                goto .h_no
            end
            t0 = mem64[stack + frame.r8]
            t0 = mem64[t0 + 8]
            a1 = t0
            t0 = mem64[stack + frame.r25]
            if t0 ~= 0 then
                a0 = a1
            else
            end
            t0 = mem64[stack + frame.r9]
            t0 >>= 24
            t0 &= 0x3
            mem64[stack + frame.r10] = t0
            mem64[stack + frame.sp0] = t0
            invoke sys.out_cstr
            a0:32 = ' '
            invoke sys.out_push_byte
            t0 = mem64[stack + frame.sp0]
            mem64[stack + frame.r10] = t0
            if t0 == 0 then
                goto .d7k_long
            end
            t0 = mem64[stack + frame.r10]
            if t0 == 1 then
                goto .d7k_wide
            end
            // Narrow: d=(Q, sz), n=(1, sz+1), m=(1, sz+1)
            a0 = rd
            a1 = mem64[stack + frame.r25]
            a2 = mem64[stack + frame.r27]
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rn
            a1 = 1
            a2 = mem64[stack + frame.r27]
            a2 += 1
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rm
            a1 = 1
            a2 = mem64[stack + frame.r27]
            a2 += 1
            invoke out_vreg
            goto .h_yes
        .d7k_long:
            // Long: d=(1, sz+1), n=(Q, sz), m=(Q, sz)
            a0 = rd
            a1 = 1
            a2 = mem64[stack + frame.r27]
            a2 += 1
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rn
            a1 = mem64[stack + frame.r25]
            a2 = mem64[stack + frame.r27]
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rm
            a1 = mem64[stack + frame.r25]
            a2 = mem64[stack + frame.r27]
            invoke out_vreg
            goto .h_yes
        .d7k_wide:
            // Wide: d=(1, sz+1), n=(1, sz+1), m=(Q, sz)
            a0 = rd
            a1 = 1
            a2 = mem64[stack + frame.r27]
            a2 += 1
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rn
            a1 = 1
            a2 = mem64[stack + frame.r27]
            a2 += 1
            invoke out_vreg
            invoke a64_dis.out_comma
            a0 = rm
            a1 = mem64[stack + frame.r25]
            a2 = mem64[stack + frame.r27]
            invoke out_vreg
        .h_yes:
            r0 = 1
            goto .h_ret
        .h_no:
            r0 = 0
        .h_ret:
        end
        ret
    end

// disasm_fp_simd(abi.arg0=word, abi.arg1=pc) -> abi.ret0=handled(1/0)
disasm_fp_simd:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1
        let r0 @ abi.ret0
        let iw @ abi.s0
        frame save abi.lr, abi.s0, align 16
            iw:32 = a0:32
            invoke disasm_ldst_fp
            if r0 ~= 0 then
                goto .ret
            end
            a0 = iw
            invoke disasm_scalar_fp
            if r0 ~= 0 then
                goto .ret
            end
            a0 = iw
            invoke disasm_crypto_scalar
            if r0 ~= 0 then
                goto .ret
            end
            a0 = iw
            invoke disasm_vec_misc
            if r0 ~= 0 then
                goto .ret
            end
            a0 = iw
            invoke disasm_vec_elem_red
            if r0 ~= 0 then
                goto .ret
            end
            a0 = iw
            invoke disasm_vec_2reg
            if r0 ~= 0 then
                goto .ret
            end
            a0 = iw
            invoke disasm_vec_3op
        .ret:
        end
        ret
    end

_sdq_ch:   byte "sdq"
_sdh_ch:   byte "sd?h"
_bhsdq_ch: byte "bhsdq"
_s_cm_z:   byte ", 0.0", 0
_s_cm_0:   byte ", 0", 0
align 8
_fma_names: qword m_fmadd, m_fmsub, m_fnmadd, m_fnmsub
_d4_ld_names:  qword m_ld1, m_ld2, m_ld3, m_ld4
_d4_st_names:  qword m_st1, m_st2, m_st3, m_st4
_d4_ldr_names: qword m_ld1r, m_ld2r, m_ld3r, m_ld4r
_d7_aes_names: qword m_aese, m_aesd, m_aesmc, m_aesimc
_d7_sha3_names: qword m_sha1c, m_sha1p, m_sha1m, 0, m_sha256h, m_sha256h2
_sf1_names:
    qword m_fmov, m_fabs, m_fneg, m_fsqrt, 0, 0, 0, 0
    qword m_frintn, m_frintp, m_frintm, m_frintz, m_frinta, 0, m_frintx, m_frinti
    qword m_frint32z, m_frint32x, m_frint64z, m_frint64x

