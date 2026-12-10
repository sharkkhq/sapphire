// AArch64 Scalar Floating-Point & 128-bit NEON (AdvSIMD)
// Parser helpers, Encoder, and Disassembler — matching C17 src/aarch64_asm.c & aarch64_disasm.c.

// ---- Shared String Tables (module-level so all functions can adr them) ----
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
// lookup_tbl(x0=key, x1=tbl) -> x0=found(1/0), x1=val
lookup_tbl:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, x1
.lt_lp:
    ldr x1, [x20]
    cbz x1, .lt_no
    mov x0, x19
    bl sys.streq
    cbnz x0, .lt_yes
    add x20, x20, 16
    b .lt_lp
.lt_yes:
    mov x0, 1
    ldr x1, [x20, 8]
    b .lt_ret
.lt_no:
    mov x0, 0
    mov x1, 0
.lt_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// parse_vec_arr(x0=s) -> x0=ARR_* (0 if none)
parse_vec_arr:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    adr x20, .va_tbl
.va_lp:
    ldr x1, [x20]
    cbz x1, .va_no
    mov x0, x19
    bl sys.strcaseeq
    cbnz x0, .va_yes
    add x20, x20, 16
    b .va_lp
.va_yes:
    ldr x0, [x20, 8]
    b .va_ret
.va_no:
    mov x0, 0
.va_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret
align 8
.va_tbl:
    qword s_8b, a64_enc.ARR_8B, s_16b, a64_enc.ARR_16B
    qword s_4h, a64_enc.ARR_4H, s_8h, a64_enc.ARR_8H
    qword s_2s, a64_enc.ARR_2S, s_4s, a64_enc.ARR_4S
    qword s_1d, a64_enc.ARR_1D, s_2d, a64_enc.ARR_2D
    qword s_2h, a64_enc.ARR_2H, s_1q, a64_enc.ARR_1Q, 0, 0

align 4
// parse_vec_lane_sz(x0=s) -> x0=0..3 or -1
parse_vec_lane_sz:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    adr x1, s_b
    bl sys.strcaseeq
    cbnz x0, .ls0
    mov x0, x19
    adr x1, s_h
    bl sys.strcaseeq
    cbnz x0, .ls1
    mov x0, x19
    adr x1, s_s
    bl sys.strcaseeq
    cbnz x0, .ls2
    mov x0, x19
    adr x1, s_d
    bl sys.strcaseeq
    cbnz x0, .ls3
    mov x0, -1
    b .lsr
.ls0: mov x0, 0
    b .lsr
.ls1: mov x0, 1
    b .lsr
.ls2: mov x0, 2
    b .lsr
.ls3: mov x0, 3
.lsr:
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// parse_vreg_suffix(x0=toks, x1=ntoks, x2=pos_ptr, x3=file, x4=A64Op*) -> x0=ok(1/0)
// Expects *pos at TOK_DOT followed by TOK_IDENT. Updates AO_C (arr) or AO_D/E/F (lane).
parse_vreg_suffix:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]

    mov x19, x0                 // toks
    mov x20, x1                 // ntoks
    mov x21, x2                 // pos_ptr
    mov x22, x3                 // file
    mov x23, x4                 // op*

    ldr x24, [x21]
    add x5, x24, 1
    cmp x5, x20
    b.ge .pvs_fail
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x6, [x0, sapphire.TK_KIND]
    cmp x6, sapphire.TOK_DOT
    b.ne .pvs_fail
    mov x0, x19
    add x1, x24, 1
    bl lexer.tok_ptr
    mov x25, x0                 // suf tok
    ldr x6, [x25, sapphire.TK_KIND]
    cmp x6, sapphire.TOK_IDENT
    b.ne .pvs_fail
    ldr x26, [x25, sapphire.TK_TEXT]

    mov x0, x26
    bl parse_vec_arr
    cbz x0, .pvs_try_lane
    // Special case: "2h" followed by '[' is lane specifier .2h[0..3] (lane_sz=5), not ARR_2H
    cmp x0, a64_enc.ARR_2H
    b.ne .pvs_set_arr
    add x5, x24, 2
    cmp x5, x20
    b.ge .pvs_set_arr
    str x0, [sp, -16]!
    mov x0, x19
    mov x1, x5
    bl lexer.tok_ptr
    ldr x6, [x0, sapphire.TK_KIND]
    ldr x0, [sp], 16
    cmp x6, sapphire.TOK_LBRACKET
    b.eq .pvs_lane_2h
.pvs_set_arr:
    str x0, [x23, a64_enc.AO_C] // arr
    add x24, x24, 2
    str x24, [x21]
    mov x0, 1
    b .pvs_ret

.pvs_lane_2h:
    mov x26, 5                  // lane_sz = 5 (.2h[0..3])
    b .pvs_parse_idx

.pvs_try_lane:
    mov x0, x26
    bl parse_vec_lane_sz
    cmp x0, 0
    b.ge .pvs_lsz_ok
    // Check ".4b[0..3]" (lane_sz = 4)
    mov x0, x26
    adr x1, s_4b
    bl sys.strcaseeq
    cbz x0, .pvs_err
    mov x0, 4
.pvs_lsz_ok:
    mov x26, x0                 // lsz (0..5)
.pvs_parse_idx:
    add x24, x24, 2
    str x24, [x21]
    cmp x24, x20
    b.ge .pvs_err
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x6, [x0, sapphire.TK_KIND]
    cmp x6, sapphire.TOK_LBRACKET
    b.ne .pvs_err
    add x24, x24, 1
    str x24, [x21]
    cmp x24, x20
    b.ge .pvs_err
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x6, [x0, sapphire.TK_KIND]
    cmp x6, sapphire.TOK_INT
    b.ne .pvs_err
    ldr x7, [x0, sapphire.TK_HI]
    cbnz x7, .pvs_err
    ldr x8, [x0, sapphire.TK_LO]  // lidx
    mov x9, 4
    cmp x26, 4
    b.ge .pvs_chk_idx
    mov x9, 16
    lsr x9, x9, x26             // max_lanes = 16 >> lsz
.pvs_chk_idx:
    cmp x8, x9
    b.hs .pvs_err
    add x24, x24, 1
    str x24, [x21]
    cmp x24, x20
    b.ge .pvs_err
    str x8, [sp, -16]!
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x8, [sp], 16
    ldr x6, [x0, sapphire.TK_KIND]
    cmp x6, sapphire.TOK_RBRACKET
    b.ne .pvs_err
    add x24, x24, 1
    str x24, [x21]
    mov x5, 1
    str x5,  [x23, a64_enc.AO_D] // has_lane = 1
    str x26, [x23, a64_enc.AO_E] // lane_sz
    str x8,  [x23, a64_enc.AO_F] // lane_idx
    mov x0, 1
    b .pvs_ret

.pvs_err:
    mov x0, x22
    ldr x1, [x25, sapphire.TK_LINE]
    adr x2, .m_vsuf
    bl sys.diag_err
.pvs_fail:
    mov x0, 0
.pvs_ret:
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret
.m_vsuf: byte "invalid AArch64 vector arrangement or lane specifier", 0

align 4
// parse_vlist_suf(x0=toks, x1=ntoks, x2=pos_ptr) -> x0=ok(1/0), x1=arr_or_0, x2=lsz_or_-1
// Parses ".<arr>" or ".<b|h|s|d>" (without "[idx]") inside a vector register list.
parse_vlist_suf:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    ldr x22, [x21]
    add x5, x22, 1
    cmp x5, x20
    b.ge .pvls_no
    mov x0, x19
    mov x1, x22
    bl lexer.tok_ptr
    ldr x6, [x0, sapphire.TK_KIND]
    cmp x6, sapphire.TOK_DOT
    b.ne .pvls_no
    mov x0, x19
    add x1, x22, 1
    bl lexer.tok_ptr
    ldr x6, [x0, sapphire.TK_KIND]
    cmp x6, sapphire.TOK_IDENT
    b.ne .pvls_no
    ldr x0, [x0, sapphire.TK_TEXT]
    str x0, [sp, -16]!
    bl parse_vec_arr
    cbz x0, .pvls_lane
    add sp, sp, 16
    add x22, x22, 2
    str x22, [x21]
    mov x1, x0
    mov x2, -1
    mov x0, 1
    b .pvls_ret
.pvls_lane:
    ldr x0, [sp], 16
    bl parse_vec_lane_sz
    cmp x0, 0
    b.lt .pvls_no
    add x22, x22, 2
    str x22, [x21]
    mov x1, 0
    mov x2, x0
    mov x0, 1
    b .pvls_ret
.pvls_no:
    mov x0, 0
    mov x1, 0
    mov x2, -1
.pvls_ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// parse_vlist(x0=toks, x1=ntoks, x2=pos_ptr, x3=file, x4=A64Op*) -> x0=ok(1/0)
// Supports both arrangement lists ({v0.16b, v1.16b}, {v0.4s-v3.4s}) and
// single-structure lane lists ({v0.b, v1.b}[15], {v0.s-v3.s}[2]).
parse_vlist:
    stp x29, x30, [sp, -112]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    stp x27, x28, [sp, 80]
    // [sp, 96]=line, [sp, 104]=first_lsz (-1 if arrangement list, else 0..3)
    mov x19, x0                 // toks
    mov x20, x1                 // ntoks
    mov x21, x2                 // pos_ptr
    mov x22, x3                 // file
    mov x23, x4                 // out op*

    ldr x5, [x21]
    mov x0, x19
    mov x1, x5
    bl lexer.tok_ptr
    ldr x6, [x0, sapphire.TK_LINE]
    str x6, [sp, 96]
    ldr x5, [x21]
    add x5, x5, 1               // consume '{'
    str x5, [x21]

    mov x24, 0                  // count
    mov x25, 0                  // first_num
    mov x26, 0                  // first_arr
    mov x4, -1
    str x4, [sp, 104]           // first_lsz = -1

.vl_lp:
    ldr x5, [x21]
    cmp x5, x20
    b.ge .vl_err
    mov x0, x19
    mov x1, x5
    bl lexer.tok_ptr
    ldr x6, [x0, sapphire.TK_KIND]
    cmp x6, sapphire.TOK_IDENT
    b.ne .vl_err
    ldr x0, [x0, sapphire.TK_TEXT]
    bl a64_enc.parse_reg
    cmp x0, a64_enc.RCLS_V
    b.ne .vl_err
    mov x27, x1                 // rnum
    ldr x5, [x21]
    add x5, x5, 1
    str x5, [x21]

    mov x0, x19
    mov x1, x20
    mov x2, x21
    bl parse_vlist_suf
    cbz x0, .vl_err
    mov x7, x1                  // arr (or 0)
    mov x9, x2                  // lsz (or -1)

    cbnz x24, .vl_next_reg
    mov x25, x27                // first_num
    mov x26, x7                 // first_arr
    str x9, [sp, 104]           // first_lsz
    mov x24, 1

    // Optional range: {v0.16b - v3.16b} or {v0.b - v3.b}
    ldr x5, [x21]
    cmp x5, x20
    b.ge .vl_err
    mov x0, x19
    mov x1, x5
    bl lexer.tok_ptr
    ldr x6, [x0, sapphire.TK_KIND]
    cmp x6, sapphire.TOK_MINUS
    b.ne .vl_chk_cm
    ldr x5, [x21]
    add x5, x5, 1
    str x5, [x21]
    cmp x5, x20
    b.ge .vl_err
    mov x0, x19
    mov x1, x5
    bl lexer.tok_ptr
    ldr x6, [x0, sapphire.TK_KIND]
    cmp x6, sapphire.TOK_IDENT
    b.ne .vl_err
    ldr x0, [x0, sapphire.TK_TEXT]
    bl a64_enc.parse_reg
    cmp x0, a64_enc.RCLS_V
    b.ne .vl_err
    mov x27, x1                 // r2.num
    ldr x5, [x21]
    add x5, x5, 1
    str x5, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    bl parse_vlist_suf
    cbz x0, .vl_err
    cmp x1, x26
    b.ne .vl_err
    ldr x10, [sp, 104]
    cmp x2, x10
    b.ne .vl_err
    sub x8, x27, x25
    and x8, x8, 31
    add x8, x8, 1
    cmp x8, 1
    b.lt .vl_err
    cmp x8, 4
    b.gt .vl_err
    mov x24, x8
    b .vl_close

.vl_next_reg:
    cmp x7, x26
    b.ne .vl_err
    ldr x10, [sp, 104]
    cmp x9, x10
    b.ne .vl_err
    add x8, x25, x24
    and x8, x8, 31
    cmp x27, x8
    b.ne .vl_err
    add x24, x24, 1
    cmp x24, 4
    b.gt .vl_err

.vl_chk_cm:
    ldr x5, [x21]
    cmp x5, x20
    b.ge .vl_err
    mov x0, x19
    mov x1, x5
    bl lexer.tok_ptr
    ldr x6, [x0, sapphire.TK_KIND]
    cmp x6, sapphire.TOK_COMMA
    b.ne .vl_close
    ldr x5, [x21]
    add x5, x5, 1
    str x5, [x21]
    b .vl_lp

.vl_close:
    ldr x5, [x21]
    cmp x5, x20
    b.ge .vl_err
    mov x0, x19
    mov x1, x5
    bl lexer.tok_ptr
    ldr x6, [x0, sapphire.TK_KIND]
    cmp x6, sapphire.TOK_RBRACE
    b.ne .vl_err
    ldr x5, [x21]
    add x5, x5, 1
    str x5, [x21]

    ldr x10, [sp, 104]          // first_lsz
    cmp x10, 0
    b.lt .vl_arr_done
    // Lane list: expect '[' <int> ']'
    cmp x5, x20
    b.ge .vl_err
    mov x0, x19
    mov x1, x5
    bl lexer.tok_ptr
    ldr x6, [x0, sapphire.TK_KIND]
    cmp x6, sapphire.TOK_LBRACKET
    b.ne .vl_err
    ldr x5, [x21]
    add x5, x5, 1
    str x5, [x21]
    cmp x5, x20
    b.ge .vl_err
    mov x0, x19
    mov x1, x5
    bl lexer.tok_ptr
    ldr x6, [x0, sapphire.TK_KIND]
    cmp x6, sapphire.TOK_INT
    b.ne .vl_err
    ldr x7, [x0, sapphire.TK_HI]
    cbnz x7, .vl_err
    ldr x8, [x0, sapphire.TK_LO]  // lane idx
    ldr x10, [sp, 104]
    mov x9, 16
    lsr x9, x9, x10
    cmp x8, x9
    b.hs .vl_err
    str x8, [sp, -16]!
    ldr x5, [x21]
    add x5, x5, 1
    str x5, [x21]
    cmp x5, x20
    b.ge .vl_lerr
    mov x0, x19
    mov x1, x5
    bl lexer.tok_ptr
    ldr x8, [sp], 16
    ldr x6, [x0, sapphire.TK_KIND]
    cmp x6, sapphire.TOK_RBRACKET
    b.ne .vl_err
    ldr x5, [x21]
    add x5, x5, 1
    str x5, [x21]
    ldr x10, [sp, 104]
    mov x5, a64_enc.AOP_VLIST
    str x5,  [x23, a64_enc.AO_KIND]
    str x25, [x23, a64_enc.AO_A]
    str x24, [x23, a64_enc.AO_B]
    str xzr, [x23, a64_enc.AO_C]
    mov x5, 1
    str x5,  [x23, a64_enc.AO_D]
    str x10, [x23, a64_enc.AO_E]
    str x8,  [x23, a64_enc.AO_F]
    mov x0, 1
    b .vl_ret
.vl_lerr:
    add sp, sp, 16
    b .vl_err

.vl_arr_done:
    mov x5, a64_enc.AOP_VLIST
    str x5,  [x23, a64_enc.AO_KIND]
    str x25, [x23, a64_enc.AO_A]
    str x24, [x23, a64_enc.AO_B]
    str x26, [x23, a64_enc.AO_C]
    str xzr, [x23, a64_enc.AO_D]
    mov x0, 1
    b .vl_ret

.vl_err:
    mov x0, x22
    ldr x1, [sp, 96]
    adr x2, .m_vlist
    bl sys.diag_err
.vl_fail:
    mov x0, 0
.vl_ret:
    ldp x27, x28, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 112
    ret
.m_vlist: byte "malformed AArch64 vector register list", 0

// ============================================================
// SECTION 2: FP & NEON Encoder
// ============================================================
align 4
// is_fp_scalar(x0=rcls) -> x0=1 if B/H/S/D/Q else 0
is_fp_scalar:
    cmp x0, a64_enc.RCLS_B
    b.lt .ifs_no
    cmp x0, a64_enc.RCLS_Q
    cset x0, le
    ret
.ifs_no:
    mov x0, 0
    ret

// is_sd(x0=rcls) -> x0=1 if S or D else 0
is_sd:
    cmp x0, a64_enc.RCLS_S
    b.eq .isd_y
    cmp x0, a64_enc.RCLS_D
    cset x0, eq
    ret
.isd_y:
    mov x0, 1
    ret

// fp_ftype(x0=rcls) -> x0 = 0(S), 1(D), 3(H), or -1
fp_ftype:
    cmp x0, a64_enc.RCLS_S
    b.eq .ft_s
    cmp x0, a64_enc.RCLS_D
    b.eq .ft_d
    cmp x0, a64_enc.RCLS_H
    b.eq .ft_h
    mov x0, -1
    ret
.ft_s: mov x0, 0
    ret
.ft_d: mov x0, 1
    ret
.ft_h: mov x0, 3
    ret

// vec_arr_info(x0=ARR_*) -> x0=ok(1/0), x1=Q(0|1), x2=sz(0..3)
vec_arr_info:
    cmp x0, a64_enc.ARR_8B
    b.lt .vai_no
    cmp x0, a64_enc.ARR_2D
    b.gt .vai_no
    sub x3, x0, 1               // 0..7: 8b=0,16b=1,4h=2,8h=3,2s=4,4s=5,1d=6,2d=7
    and x1, x3, 1               // Q
    lsr x2, x3, 1               // sz
    mov x0, 1
    ret
.vai_no:
    mov x0, 0
    mov x1, 0
    mov x2, 0
    ret

// try_encode(x0=Stmt*, x1=A64Insn*) -> x0=handled(1/0), x1=ok(1/0), x2=word
try_encode:
    stp x29, x30, [sp, -112]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    stp x27, x0, [sp, 80]       // stmt at [sp, 88]

    mov x19, x1                 // A64Insn*
    ldr x20, [x19, a64_enc.AI_MNEM]
    ldr x21, [x19, a64_enc.AI_NOPS]
    add x22, x19, a64_enc.AI_OPS              // o0
    add x23, x22, a64_enc.AO_SIZE             // o1
    add x24, x23, a64_enc.AO_SIZE             // o2
    add x25, x24, a64_enc.AO_SIZE             // o3

    // Detect if any operand is FP/SIMD, FIMM, or VLIST
    mov x4, 0
    mov x5, x22
.te_scan:
    cmp x4, x21
    b.ge .te_not_fp
    ldr x6, [x5, a64_enc.AO_KIND]
    cmp x6, a64_enc.AOP_FIMM
    b.eq .te_is_fp
    cmp x6, a64_enc.AOP_VLIST
    b.eq .te_is_fp
    cmp x6, a64_enc.AOP_REG
    b.ne .te_snx
    ldr x7, [x5, a64_enc.AO_A]
    cmp x7, a64_enc.RCLS_B
    b.ge .te_is_fp
.te_snx:
    add x5, x5, a64_enc.AO_SIZE
    add x4, x4, 1
    b .te_scan

.te_not_fp:
    mov x0, 0
    mov x1, 1
    mov x2, 0
    b .te_ret

.te_is_fp:
    // ==== A1. Literal load: ldr s/d/q, label ====
    cmp x21, 2
    b.ne .chk_a2
    mov x0, x20
    adr x1, m_ldr
    bl sys.streq
    cbz x0, .chk_a2
    ldr x4, [x22, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .chk_a2
    ldr x4, [x23, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_IMM
    b.ne .chk_a2
    ldr x5, [x22, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_S
    b.lt .chk_a2
    cmp x5, a64_enc.RCLS_Q
    b.gt .chk_a2
    sub x26, x5, a64_enc.RCLS_S // opc: 0=s, 1=d, 2=q
    ldr x0, [x23, a64_enc.AO_E]
    bl expr.eval
    cbz x3, .te_fail
    ldr x4, [x28, sapphire.ST_EV_ROP]
    cbnz x4, .te_unsup
    stp x0, x1, [sp, -16]!
    ldr x0, [x28, sapphire.ST_EV_RSYM]
    mov x1, 1
    bl core.symbol_needs_reloc
    mov x4, x0
    ldp x0, x1, [sp], 16
    cbz x4, .a1_local
    ldr x0, [x28, sapphire.ST_CUR_STMT_OFF]
    mov x1, elf64_obj.R_AARCH64_LD_PREL_LO19
    ldr x2, [x28, sapphire.ST_EV_RSYM]
    ldr x3, [x28, sapphire.ST_EV_RADD]
    bl core.emit_obj_reloc
    mov x0, 0
    b .a1_enc
.a1_local:
    ldr x4, [x28, sapphire.ST_CUR_DOLLAR]
    sub x0, x0, x4
    tst x0, 3
    b.ne .te_unsup
    asr x0, x0, 2
    mov x4, 1 << 18
    cmp x0, x4
    b.ge .te_unsup
    cmn x0, x4
    b.lt .te_unsup
.a1_enc:
    and x0, x0, 0x7ffff
    lsl x2, x26, 30
    orr x2, x2, 0x1c << 24
    orr x2, x2, x0, lsl 5
    ldr x6, [x22, a64_enc.AO_B]
    orr x2, x2, x6
    b .te_ok

    // ==== A2. Single-reg FP/SIMD load/store: ldr/str/ldur/stur b/h/s/d/q, [...] ====
.chk_a2:
    cmp x21, 2
    b.ne .chk_a3
    ldr x4, [x22, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .chk_a3
    ldr x4, [x23, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_MEM
    b.ne .chk_a3
    ldr x0, [x22, a64_enc.AO_A]
    bl is_fp_scalar
    cbz x0, .chk_a3

    // Check mnem: ldr/str/ldur/stur -> x26=is_load, x27=unscaled_only
    mov x26, 1
    mov x27, 0
    mov x0, x20
    adr x1, m_ldr
    bl sys.streq
    cbnz x0, .a2_go
    mov x26, 0
    mov x0, x20
    adr x1, m_str
    bl sys.streq
    cbnz x0, .a2_go
    mov x26, 1
    mov x27, 1
    mov x0, x20
    adr x1, m_ldur
    bl sys.streq
    cbnz x0, .a2_go
    mov x26, 0
    mov x0, x20
    adr x1, m_stur
    bl sys.streq
    cbz x0, .chk_a3

.a2_go:
    // Compute sz(x8), opc(x9), shift(x10) from reg class
    ldr x4, [x22, a64_enc.AO_A]
    cmp x4, a64_enc.RCLS_Q
    b.eq .a2_q
    sub x8, x4, a64_enc.RCLS_B  // sz = 0..3
    mov x9, x26                 // opc = is_load ? 1 : 0
    mov x10, x8                 // shift = 0..3
    b .a2_mode
.a2_q:
    mov x8, 0                   // sz = 0
    add x9, x26, 2              // opc = is_load ? 3 : 2
    mov x10, 4                  // shift = 4

.a2_mode:
    ldr x11, [x23, a64_enc.AO_A] // mem_mode
    cmp x11, a64_enc.AMEM_REG
    b.eq .a2_reg
    cmp x11, a64_enc.AMEM_POST_REG
    b.eq .te_unsup

    // Immediate offset (may be NULL)
    stp x8, x9, [sp, -32]!
    stp x10, x11, [sp, 16]
    ldr x0, [x23, a64_enc.AO_E]
    mov x12, 0                  // off = 0
    cbz x0, .a2_have_off
    bl expr.eval
    cbz x3, .a2_off_fail
    mov x12, x0
    // Check lo12(sym) on FP/SIMD unsigned offset ldr/str
    ldr x4, [x28, sapphire.ST_EV_ROP]
    cbz x4, .a2_have_off
    ldp x10, x11, [sp, 16]
    ldp x8, x9, [sp], 32
    ldr x5, [x28, sapphire.ST_OUT_FMT]
    cmp x5, sapphire.FMT_ELF64_OBJ
    b.ne .te_unsup
    cbnz x11, .te_unsup
    cbnz x27, .te_unsup
    cmp x4, sapphire.RELOC_OP_LO12
    b.ne .te_unsup
    ldr x2, [x28, sapphire.ST_EV_RSYM]
    cmp x2, 0
    b.lt .te_unsup
    mov x1, elf64_obj.R_AARCH64_LDST8_ABS_LO12_NC
    cbz x10, .a2_rel_em
    mov x1, elf64_obj.R_AARCH64_LDST16_ABS_LO12_NC
    cmp x10, 1
    b.eq .a2_rel_em
    mov x1, elf64_obj.R_AARCH64_LDST32_ABS_LO12_NC
    cmp x10, 2
    b.eq .a2_rel_em
    mov x1, elf64_obj.R_AARCH64_LDST64_ABS_LO12_NC
    cmp x10, 3
    b.eq .a2_rel_em
    mov x1, elf64_obj.R_AARCH64_LDST128_ABS_LO12_NC
.a2_rel_em:
    stp x8, x9, [sp, -16]!
    ldr x0, [x28, sapphire.ST_CUR_STMT_OFF]
    ldr x3, [x28, sapphire.ST_EV_RADD]
    bl core.emit_obj_reloc
    ldp x8, x9, [sp], 16
    ldr x13, [x23, a64_enc.AO_B]
    ldr x14, [x22, a64_enc.AO_B]
    lsl x2, x8, 30
    movz x5, 0x3d00, lsl 16
    orr x2, x2, x5
    orr x2, x2, x9, lsl 22
    orr x2, x2, x13, lsl 5
    orr x2, x2, x14
    b .te_ok
.a2_have_off:
    ldp x10, x11, [sp, 16]
    ldp x8, x9, [sp], 32

    ldr x13, [x23, a64_enc.AO_B] // rn
    ldr x14, [x22, a64_enc.AO_B] // rt
    cmp x11, a64_enc.AMEM_PRE
    b.eq .a2_prepost
    cmp x11, a64_enc.AMEM_POST
    b.eq .a2_prepost

    // Offset mode: try scaled uoff12 unless unscaled_only
    cbnz x27, .a2_unsc
    cmp x12, 0
    b.lt .a2_unsc
    mov x15, 1
    lsl x15, x15, x10           // scale = 1 << shift
    sub x6, x15, 1
    tst x12, x6
    b.ne .a2_unsc
    lsr x6, x12, x10            // imm12 = off / scale
    cmp x6, 4095
    b.hi .a2_unsc
    lsl x2, x8, 30
    movz x5, 0x3d00, lsl 16
    orr x2, x2, x5
    orr x2, x2, x9, lsl 22
    orr x2, x2, x6, lsl 10
    orr x2, x2, x13, lsl 5
    orr x2, x2, x14
    b .te_ok
.a2_unsc:
    cmn x12, 256
    b.lt .te_unsup
    cmp x12, 255
    b.gt .te_unsup
    and x6, x12, 0x1ff
    lsl x2, x8, 30
    orr x2, x2, 0x3c << 24
    orr x2, x2, x9, lsl 22
    orr x2, x2, x6, lsl 12
    orr x2, x2, x13, lsl 5
    orr x2, x2, x14
    b .te_ok
.a2_prepost:
    cbnz x27, .te_unsup
    cmn x12, 256
    b.lt .te_unsup
    cmp x12, 255
    b.gt .te_unsup
    and x6, x12, 0x1ff
    mov x7, 1
    mov x15, 3
    cmp x11, a64_enc.AMEM_PRE
    csel x7, x15, x7, eq
    lsl x2, x8, 30
    orr x2, x2, 0x3c << 24
    orr x2, x2, x9, lsl 22
    orr x2, x2, x6, lsl 12
    orr x2, x2, x7, lsl 10
    orr x2, x2, x13, lsl 5
    orr x2, x2, x14
    b .te_ok
.a2_off_fail:
    add sp, sp, 32
    b .te_fail

.a2_reg:
    cbnz x27, .te_unsup
    ldr x4, [x23, a64_enc.AO_C] // idx_cls
    cmp x4, a64_enc.RCLS_X
    cset x12, eq                // is64
    mov x13, 3                  // opt = 3 (lsl)
    mov x14, 0                  // S = 0
    ldr x15, [x23, a64_enc.AO_F] // mem_mod
    cbnz x15, .a2_reg_mod
    cbz x12, .te_unsup          // bare [xn, wm] without extend is illegal
    b .a2_reg_emit
.a2_reg_mod:
    cmp x15, a64_enc.AMOD_LSL
    b.ne .a2_reg_ext
    cbz x12, .te_unsup
    mov x13, 3
    b .a2_reg_amt
.a2_reg_ext:
    stp x8, x9, [sp, -32]!
    stp x10, x14, [sp, 16]
    mov x0, x15
    bl a64_enc.mod_to_ext
    mov x13, x0
    ldp x10, x14, [sp, 16]
    ldp x8, x9, [sp], 32
    cmp x13, 2                  // uxtw -> requires W
    b.eq .a2_reg_wext
    cmp x13, 6                  // sxtw -> requires W
    b.eq .a2_reg_wext
    cmp x13, 7                  // sxtx -> requires X
    b.ne .te_unsup
    cbz x12, .te_unsup
    b .a2_reg_amt
.a2_reg_wext:
    cbnz x12, .te_unsup
.a2_reg_amt:
    ldr x0, [x23, a64_enc.AO_G]
    cbz x0, .a2_reg_emit
    stp x8, x9, [sp, -32]!
    stp x10, x13, [sp, 16]
    bl expr.eval
    ldp x10, x13, [sp, 16]
    ldp x8, x9, [sp], 32
    cbz x3, .te_fail
    cmp x0, x10
    b.eq .a2_set_s
    cbz x0, .a2_reg_emit
    b .te_unsup
.a2_set_s:
    mov x14, 1
.a2_reg_emit:
    ldr x4, [x23, a64_enc.AO_D] // rm
    ldr x5, [x23, a64_enc.AO_B] // rn
    ldr x6, [x22, a64_enc.AO_B] // rt
    lsl x2, x8, 30
    orr x2, x2, 0x3c << 24
    orr x2, x2, x9, lsl 22
    orr x2, x2, 1 << 21
    orr x2, x2, x4, lsl 16
    orr x2, x2, x13, lsl 13
    orr x2, x2, x14, lsl 12
    orr x2, x2, 2 << 10
    orr x2, x2, x5, lsl 5
    orr x2, x2, x6
    b .te_ok

    // ==== A3. Pair FP/SIMD load/store: ldp/stp/ldnp/stnp s/d/q ====
.chk_a3:
    cmp x21, 3
    b.ne .chk_a4
    ldr x4, [x22, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .chk_a4
    ldr x4, [x23, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .chk_a4
    ldr x4, [x24, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_MEM
    b.ne .chk_a4
    ldr x5, [x22, a64_enc.AO_A]
    ldr x6, [x23, a64_enc.AO_A]
    cmp x5, x6
    b.ne .chk_a4
    cmp x5, a64_enc.RCLS_S
    b.lt .chk_a4
    cmp x5, a64_enc.RCLS_Q
    b.gt .chk_a4

    mov x26, 1                  // is_load
    mov x27, 0                  // is_nt
    mov x0, x20
    adr x1, m_ldp
    bl sys.streq
    cbnz x0, .a3_go
    mov x26, 0
    mov x0, x20
    adr x1, m_stp
    bl sys.streq
    cbnz x0, .a3_go
    mov x26, 1
    mov x27, 1
    mov x0, x20
    adr x1, m_ldnp
    bl sys.streq
    cbnz x0, .a3_go
    mov x26, 0
    mov x0, x20
    adr x1, m_stnp
    bl sys.streq
    cbz x0, .chk_a4

.a3_go:
    ldr x8, [x24, a64_enc.AO_A] // mem_mode
    cmp x8, a64_enc.AMEM_REG
    b.eq .te_unsup
    cmp x8, a64_enc.AMEM_POST_REG
    b.eq .te_unsup
    cbz x27, .a3_nt_ok
    cbnz x8, .te_unsup
.a3_nt_ok:
    ldr x9, [x22, a64_enc.AO_A]
    sub x9, x9, a64_enc.RCLS_S  // opc: 0=s, 1=d, 2=q
    add x10, x9, 2              // shift: 2(4B), 3(8B), 4(16B)
    mov x11, 1
    lsl x11, x11, x10           // scale = 4/8/16
    stp x8, x9, [sp, -32]!
    stp x10, x11, [sp, 16]
    ldr x0, [x24, a64_enc.AO_E]
    mov x12, 0
    cbz x0, .a3_off_ok
    bl expr.eval
    cbz x3, .a3_off_fail
    mov x12, x0
.a3_off_ok:
    ldp x10, x11, [sp, 16]
    ldp x8, x9, [sp], 32
    sub x6, x11, 1
    tst x12, x6
    b.ne .te_unsup
    asr x12, x12, x10           // scaled = off / scale
    cmn x12, 64
    b.lt .te_unsup
    cmp x12, 63
    b.gt .te_unsup
    and x12, x12, 0x7f
    mov x7, 0                   // mode
    cbnz x27, .a3_emit
    mov x7, 2
    cmp x8, a64_enc.AMEM_POST
    b.ne .a3_mpre
    mov x7, 1
    b .a3_emit
.a3_mpre:
    cmp x8, a64_enc.AMEM_PRE
    b.ne .a3_emit
    mov x7, 3
.a3_emit:
    ldr x4, [x22, a64_enc.AO_B] // rt1
    ldr x5, [x23, a64_enc.AO_B] // rt2
    // Reject constrained unpredictable ldp Rt == Rt2 (matching GP ldp & llvm-mc)
    cbz x26, .a3_ov_ok
    cbnz x27, .a3_ov_ok
    cmp x4, x5
    b.eq .te_unsup
.a3_ov_ok:
    ldr x6, [x24, a64_enc.AO_B] // rn
    lsl x2, x9, 30
    movz x15, 0x2c00, lsl 16
    orr x2, x2, x15
    orr x2, x2, x7, lsl 23
    orr x2, x2, x26, lsl 22
    orr x2, x2, x12, lsl 15
    orr x2, x2, x5, lsl 10
    orr x2, x2, x6, lsl 5
    orr x2, x2, x4
    b .te_ok
.a3_off_fail:
    add sp, sp, 32
    b .te_fail

    // ==== A4. Structure load/store: ld1..4/st1..4 (multi & single-lane) and ld1r..4r ====
.chk_a4:
    cmp x21, 2
    b.ne .chk_b1
    ldr x4, [x22, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_VLIST
    b.ne .chk_b1
    ldr x4, [x23, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_MEM
    b.ne .chk_b1
    // Lookup mnemonic in .t_ldst_s: {name, (is_repl<<8)|(is_load<<4)|nstruct}
    mov x0, x20
    adr x1, .t_ldst_s
    bl lookup_tbl
    cbz x0, .chk_b1
    ubfx x26, x1, 4, 1          // is_load
    ubfx x27, x1, 0, 4          // nstruct (1..4)
    tbnz x1, 8, .a4_repl        // is_repl == 1 -> ld1r..ld4r
    ldr x4, [x22, a64_enc.AO_D] // has_lane
    cbnz x4, .a4_lane

    // --- Multiple structures: ld1..4 / st1..4 ---
    ldr x0, [x22, a64_enc.AO_C] // vlist_arr
    bl vec_arr_info
    cbz x0, .te_unsup
    mov x8, x1                  // Q
    mov x9, x2                  // sz
    ldr x10, [x22, a64_enc.AO_B] // count (1..4)
    cmp x27, 1
    b.eq .a4_m1
    // ld2/ld3/ld4 / st2/st3/st4: count must equal nstruct, .1d is illegal
    cmp x10, x27
    b.ne .te_unsup
    cmp x9, 3
    b.ne .a4_m234
    cbz x8, .te_unsup           // .1d illegal for ld2..4/st2..4
.a4_m234:
    adr x11, .ldn_op4
    ldrb w11, [x11, x27]        // op4: 2->8, 3->4, 4->0
    b .a4_m_emit
.a4_m1:
    adr x11, .ld1_op4
    ldrb w11, [x11, x10]        // op4: 1->7, 2->a, 3->6, 4->2
.a4_m_emit:
    ldr x12, [x23, a64_enc.AO_B] // rn
    ldr x13, [x22, a64_enc.AO_A] // rt
    ldr x14, [x23, a64_enc.AO_A] // mem_mode
    cmp x14, a64_enc.AMEM_OFF
    b.ne .a4_post
    ldr x15, [x23, a64_enc.AO_E]
    cbnz x15, .te_unsup
    lsl x2, x8, 30
    orr x2, x2, 0x0c << 24
    orr x2, x2, x26, lsl 22
    orr x2, x2, x11, lsl 12
    orr x2, x2, x9, lsl 10
    orr x2, x2, x12, lsl 5
    orr x2, x2, x13
    b .te_ok
.a4_post:
    cmp x14, a64_enc.AMEM_POST
    b.ne .a4_post_reg
    stp x8, x9, [sp, -48]!
    stp x10, x11, [sp, 16]
    stp x12, x13, [sp, 32]
    ldr x0, [x23, a64_enc.AO_E]
    bl expr.eval
    ldp x12, x13, [sp, 32]
    ldp x10, x11, [sp, 16]
    ldp x8, x9, [sp], 48
    cbz x3, .te_fail
    mov x4, 8
    mov x5, 16
    cmp x8, 0
    csel x4, x5, x4, ne
    mul x4, x10, x4             // expected = count * (Q ? 16 : 8)
    cmp x0, x4
    b.ne .te_unsup
    lsl x2, x8, 30
    orr x2, x2, 0x0c << 24
    orr x2, x2, 1 << 23
    orr x2, x2, x26, lsl 22
    orr x2, x2, 31 << 16
    orr x2, x2, x11, lsl 12
    orr x2, x2, x9, lsl 10
    orr x2, x2, x12, lsl 5
    orr x2, x2, x13
    b .te_ok
.a4_post_reg:
    cmp x14, a64_enc.AMEM_POST_REG
    b.ne .te_unsup
    ldr x15, [x23, a64_enc.AO_E] // rm
    cmp x15, 31
    b.eq .te_unsup              // xzr (31) encodes immediate post-index
    lsl x2, x8, 30
    orr x2, x2, 0x0c << 24
    orr x2, x2, 1 << 23
    orr x2, x2, x26, lsl 22
    orr x2, x2, x15, lsl 16
    orr x2, x2, x11, lsl 12
    orr x2, x2, x9, lsl 10
    orr x2, x2, x12, lsl 5
    orr x2, x2, x13
    b .te_ok

    // --- Replicate: ld1r..ld4r ---
.a4_repl:
    ldr x4, [x22, a64_enc.AO_D]
    cbnz x4, .te_unsup
    ldr x10, [x22, a64_enc.AO_B]
    cmp x10, x27
    b.ne .te_unsup
    ldr x0, [x22, a64_enc.AO_C]
    bl vec_arr_info
    cbz x0, .te_unsup
    // Build base word in x8: (Q<<30)|(0x0d<<24)|(1<<22)|(R<<21)|(0x6<<13)|(op0<<13)|(sz<<10)|(rn<<5)|rt
    sub x4, x27, 1
    and x5, x4, 1               // R
    ubfx x6, x4, 1, 1           // op0
    orr x6, x6, 6               // opcode = 0b110 | op0
    movz x8, 0x0d00, lsl 16
    orr x8, x8, x1, lsl 30      // Q
    orr x8, x8, 1 << 22         // L=1
    orr x8, x8, x5, lsl 21      // R
    orr x8, x8, x6, lsl 13      // opcode
    orr x8, x8, x2, lsl 10      // sz
    ldr x4, [x23, a64_enc.AO_B] // rn
    orr x8, x8, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_A] // rt
    orr x8, x8, x4
    lsl x9, x27, x2             // expected post-idx imm = nstruct << sz
    b .a4_0d_mode

    // --- Single-structure lane: ld1..4/st1..4 {v0.<c>, ...}[idx] ---
.a4_lane:
    ldr x10, [x22, a64_enc.AO_B]
    cmp x10, x27
    b.ne .te_unsup
    ldr x11, [x22, a64_enc.AO_E] // lsz (0..3)
    ldr x12, [x22, a64_enc.AO_F] // idx
    // Compute Q(x4), op21(x5), S(x6), size(x7)
    cbz x11, .a4_lb
    cmp x11, 1
    b.eq .a4_lh
    cmp x11, 2
    b.eq .a4_ls
    // lsz == 3 (.d): op21=2, Q=idx[0], S=0, size=1
    and x4, x12, 1
    mov x5, 2
    mov x6, 0
    mov x7, 1
    b .a4_l_pack
.a4_lb:
    ubfx x4, x12, 3, 1
    mov x5, 0
    ubfx x6, x12, 2, 1
    and x7, x12, 3
    b .a4_l_pack
.a4_lh:
    ubfx x4, x12, 2, 1
    mov x5, 1
    ubfx x6, x12, 1, 1
    and x7, x12, 1
    lsl x7, x7, 1
    b .a4_l_pack
.a4_ls:
    ubfx x4, x12, 1, 1
    mov x5, 2
    and x6, x12, 1
    mov x7, 0
.a4_l_pack:
    sub x13, x27, 1
    and x14, x13, 1             // R
    ubfx x15, x13, 1, 1         // op0
    orr x5, x15, x5, lsl 1      // opcode = (op21<<1) | op0
    movz x8, 0x0d00, lsl 16
    orr x8, x8, x4, lsl 30      // Q
    orr x8, x8, x26, lsl 22     // L
    orr x8, x8, x14, lsl 21     // R
    orr x8, x8, x5, lsl 13      // opcode
    orr x8, x8, x6, lsl 12      // S
    orr x8, x8, x7, lsl 10      // size
    ldr x4, [x23, a64_enc.AO_B] // rn
    orr x8, x8, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_A] // rt
    orr x8, x8, x4
    lsl x9, x27, x11            // expected post-idx imm = nstruct << lsz

.a4_0d_mode:
    // Shared addressing mode finish for 0x0D replicate & single-lane (x8=base, x9=exp_imm)
    ldr x14, [x23, a64_enc.AO_A] // mem_mode
    cmp x14, a64_enc.AMEM_OFF
    b.ne .a4_0d_post
    ldr x15, [x23, a64_enc.AO_E]
    cbnz x15, .te_unsup
    mov x2, x8
    b .te_ok
.a4_0d_post:
    cmp x14, a64_enc.AMEM_POST
    b.ne .a4_0d_preg
    stp x8, x9, [sp, -16]!
    ldr x0, [x23, a64_enc.AO_E]
    bl expr.eval
    ldp x8, x9, [sp], 16
    cbz x3, .te_fail
    cbnz x1, .te_unsup
    cmp x0, x9
    b.ne .te_unsup
    orr x2, x8, 1 << 23
    orr x2, x2, 31 << 16
    b .te_ok
.a4_0d_preg:
    cmp x14, a64_enc.AMEM_POST_REG
    b.ne .te_unsup
    ldr x15, [x23, a64_enc.AO_E]
    cmp x15, 31
    b.eq .te_unsup
    orr x2, x8, 1 << 23
    orr x2, x2, x15, lsl 16
    b .te_ok

.ld1_op4: byte 0, 0x7, 0xa, 0x6, 0x2, 0, 0, 0
.ldn_op4: byte 0, 0, 0x8, 0x4, 0x0, 0, 0, 0
align 8
.t_ldst_s:
    qword m_ld1,  (0<<8)|(1<<4)|1, m_st1,  (0<<8)|(0<<4)|1
    qword m_ld2,  (0<<8)|(1<<4)|2, m_st2,  (0<<8)|(0<<4)|2
    qword m_ld3,  (0<<8)|(1<<4)|3, m_st3,  (0<<8)|(0<<4)|3
    qword m_ld4,  (0<<8)|(1<<4)|4, m_st4,  (0<<8)|(0<<4)|4
    qword m_ld1r, (1<<8)|(1<<4)|1, m_ld2r, (1<<8)|(1<<4)|2
    qword m_ld3r, (1<<8)|(1<<4)|3, m_ld4r, (1<<8)|(1<<4)|4, 0, 0
align 4

    // ==== B1. Scalar FP 2-source & Scalar AdvSIMD 3-same ====
.chk_b1:
    cmp x21, 3
    b.ne .chk_b2
    ldr x4, [x22, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .chk_b2
    ldr x4, [x23, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .chk_b2
    ldr x4, [x24, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .chk_b2
    ldr x5, [x22, a64_enc.AO_A]
    ldr x6, [x23, a64_enc.AO_A]
    cmp x5, x6
    b.ne .chk_b1_3diff
    ldr x6, [x24, a64_enc.AO_A]
    cmp x5, x6
    b.ne .chk_b2
    mov x0, x5
    bl fp_ftype
    cmp x0, 0
    b.lt .chk_b1_simd
    mov x26, x0                 // ftype (0=s, 1=d, 3=h)
    mov x0, x20
    adr x1, t_sf2
    bl lookup_tbl
    cbz x0, .chk_b1_simd
    // x1 = op4
    movz x2, 0x0800
    movk x2, 0x1e20, lsl 16
    orr x2, x2, x26, lsl 22
    ldr x7, [x24, a64_enc.AO_B]
    orr x2, x2, x7, lsl 16
    orr x2, x2, x1, lsl 12
    ldr x7, [x23, a64_enc.AO_B]
    orr x2, x2, x7, lsl 5
    ldr x7, [x22, a64_enc.AO_B]
    orr x2, x2, x7
    b .te_ok
.chk_b1_simd:
    // Scalar AdvSIMD 3-same (integer t_si3 & FP t_sf3)
    ldr x5, [x22, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_B
    b.lt .chk_b2
    cmp x5, a64_enc.RCLS_D
    b.gt .chk_b2
    sub x27, x5, a64_enc.RCLS_B // sz (0..3)
    mov x0, x20
    adr x1, t_si3
    bl lookup_tbl
    cbz x0, .chk_b1_sf3
    ubfx x4, x1, 16, 4          // sz_mask
    lsr x4, x4, x27
    tbz x4, 0, .chk_b2
    ubfx x4, x1, 8, 1           // U
    and x5, x1, 0x1f            // op5
    b .b1s_emit
.chk_b1_sf3:
    // Check RDM scalar sqrdmlah/sqrdmlsh (h/s -> sz in 1..2, bit 21 = 0)
    cmp x27, 1
    b.lt .chk_b2
    cmp x27, 2
    b.gt .chk_b1_sf3_go
    mov x4, 0x10
    mov x0, x20
    adr x1, m_sqrdmlah
    bl sys.streq
    cbnz x0, .b1_rdm_emit
    mov x4, 0x11
    mov x0, x20
    adr x1, m_sqrdmlsh
    bl sys.streq
    cbz x0, .chk_b1_sf3_go
.b1_rdm_emit:
    movz x2, 0x0400
    movk x2, 0x7e00, lsl 16
    orr x2, x2, x27, lsl 22
    ldr x6, [x24, a64_enc.AO_B]
    orr x2, x2, x6, lsl 16
    orr x2, x2, x4, lsl 11
    ldr x6, [x23, a64_enc.AO_B]
    orr x2, x2, x6, lsl 5
    ldr x6, [x22, a64_enc.AO_B]
    orr x2, x2, x6
    b .te_ok
.chk_b1_sf3_go:
    mov x0, x20
    adr x1, t_sf3
    bl lookup_tbl
    cbz x0, .chk_b2
    ubfx x4, x1, 16, 1          // U
    ubfx x6, x1, 8, 1           // sz_hi
    and x5, x1, 0x1f            // op5
    cmp x27, 1
    b.eq .b1_sf3_h
    sub x7, x27, 2              // sz_lo (0=s, 1=d)
    orr x27, x7, x6, lsl 1      // fsz
    b .b1s_emit
.b1_sf3_h:
    // Scalar FP16 3-same: 0x5e400400 | (U<<29) | (sz_hi<<23) | (rm<<16) | ((op5&7)<<11)
    and x5, x5, 7
    movz x2, 0x0400
    movk x2, 0x5e40, lsl 16
    orr x2, x2, x4, lsl 29
    orr x2, x2, x6, lsl 23
    ldr x6, [x24, a64_enc.AO_B]
    orr x2, x2, x6, lsl 16
    orr x2, x2, x5, lsl 11
    ldr x6, [x23, a64_enc.AO_B]
    orr x2, x2, x6, lsl 5
    ldr x6, [x22, a64_enc.AO_B]
    orr x2, x2, x6
    b .te_ok
.b1s_emit:
    movz x2, 0x0400
    movk x2, 0x5e20, lsl 16
    orr x2, x2, x4, lsl 29
    orr x2, x2, x27, lsl 22
    ldr x6, [x24, a64_enc.AO_B]
    orr x2, x2, x6, lsl 16
    orr x2, x2, x5, lsl 11
    ldr x6, [x23, a64_enc.AO_B]
    orr x2, x2, x6, lsl 5
    ldr x6, [x22, a64_enc.AO_B]
    orr x2, x2, x6
    b .te_ok
.chk_b1_3diff:
    // Scalar 3-different: sqdmlal/sqdmlsl/sqdmull s, h, h (sz=1) or d, s, s (sz=2)
    ldr x7, [x24, a64_enc.AO_A]
    cmp x6, x7
    b.ne .chk_b2
    cmp x6, a64_enc.RCLS_H
    b.lt .chk_b2
    cmp x6, a64_enc.RCLS_S
    b.gt .chk_b2
    add x4, x6, 1
    cmp x5, x4
    b.ne .chk_b2
    sub x27, x6, a64_enc.RCLS_B // sz = 1 or 2
    mov x4, 0x9
    mov x0, x20
    adr x1, m_sqdmlal
    bl sys.streq
    cbnz x0, .b1_3d_emit
    mov x4, 0xb
    mov x0, x20
    adr x1, m_sqdmlsl
    bl sys.streq
    cbnz x0, .b1_3d_emit
    mov x4, 0xd
    mov x0, x20
    adr x1, m_sqdmull
    bl sys.streq
    cbz x0, .chk_b2
.b1_3d_emit:
    movz x2, 0x5e20, lsl 16
    orr x2, x2, x27, lsl 22
    ldr x6, [x24, a64_enc.AO_B]
    orr x2, x2, x6, lsl 16
    orr x2, x2, x4, lsl 12
    ldr x6, [x23, a64_enc.AO_B]
    orr x2, x2, x6, lsl 5
    ldr x6, [x22, a64_enc.AO_B]
    orr x2, x2, x6
    b .te_ok

    // ==== B2. Scalar FP 3-source FMA: fmadd/fmsub/fnmadd/fnmsub ====
.chk_b2:
    cmp x21, 4
    b.ne .chk_b3
    ldr x4, [x22, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .chk_b3
    ldr x4, [x23, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .chk_b3
    ldr x4, [x24, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_IMM
    b.eq .chk_b6_ccmp
    cmp x4, a64_enc.AOP_REG
    b.ne .chk_b3
    ldr x4, [x25, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .chk_b6
    ldr x5, [x22, a64_enc.AO_A]
    mov x0, x5
    bl fp_ftype
    cmp x0, 0
    b.lt .chk_b3
    ldr x6, [x23, a64_enc.AO_A]
    cmp x5, x6
    b.ne .chk_b3
    ldr x6, [x24, a64_enc.AO_A]
    cmp x5, x6
    b.ne .chk_b3
    ldr x6, [x25, a64_enc.AO_A]
    cmp x5, x6
    b.ne .chk_b3
    mov x26, 0                  // (o1b<<1) | o0b
    mov x0, x20
    adr x1, m_fmadd
    bl sys.streq
    cbnz x0, .b2_go
    mov x26, 1
    mov x0, x20
    adr x1, m_fmsub
    bl sys.streq
    cbnz x0, .b2_go
    mov x26, 2
    mov x0, x20
    adr x1, m_fnmadd
    bl sys.streq
    cbnz x0, .b2_go
    mov x26, 3
    mov x0, x20
    adr x1, m_fnmsub
    bl sys.streq
    cbz x0, .chk_b3
.b2_go:
    ldr x0, [x22, a64_enc.AO_A]
    bl fp_ftype
    mov x6, x0                  // ftype (0=s, 1=d, 3=h)
    lsr x7, x26, 1              // o1b
    and x8, x26, 1              // o0b
    movz x2, 0x1f00, lsl 16
    orr x2, x2, x6, lsl 22
    orr x2, x2, x7, lsl 21
    ldr x9, [x24, a64_enc.AO_B]
    orr x2, x2, x9, lsl 16
    orr x2, x2, x8, lsl 15
    ldr x9, [x25, a64_enc.AO_B]
    orr x2, x2, x9, lsl 10
    ldr x9, [x23, a64_enc.AO_B]
    orr x2, x2, x9, lsl 5
    ldr x9, [x22, a64_enc.AO_B]
    orr x2, x2, x9
    b .te_ok

    // ==== B6. fcsel s/d, s/d, s/d, cond ====
.chk_b6:
    cmp x4, a64_enc.AOP_COND
    b.ne .chk_b3
    mov x0, x20
    adr x1, m_fcsel
    bl sys.streq
    cbz x0, .chk_b3
    ldr x5, [x22, a64_enc.AO_A]
    mov x0, x5
    bl fp_ftype
    cmp x0, 0
    b.lt .chk_b3
    mov x6, x0                  // ftype
    ldr x7, [x23, a64_enc.AO_A]
    cmp x5, x7
    b.ne .chk_b3
    ldr x7, [x24, a64_enc.AO_A]
    cmp x5, x7
    b.ne .chk_b3
    movz x2, 0x0c00
    movk x2, 0x1e20, lsl 16
    orr x2, x2, x6, lsl 22
    ldr x7, [x24, a64_enc.AO_B]
    orr x2, x2, x7, lsl 16
    ldr x7, [x25, a64_enc.AO_A] // cond
    orr x2, x2, x7, lsl 12
    ldr x7, [x23, a64_enc.AO_B]
    orr x2, x2, x7, lsl 5
    ldr x7, [x22, a64_enc.AO_B]
    orr x2, x2, x7
    b .te_ok

    // ==== B6b. fccmp / fccmpe h/s/d, h/s/d, #nzcv, cond ====
.chk_b6_ccmp:
    ldr x4, [x25, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_COND
    b.ne .chk_b3
    mov x26, 0                  // op: 0=fccmp, 1=fccmpe
    mov x0, x20
    adr x1, m_fccmp
    bl sys.streq
    cbnz x0, .b6c_go
    mov x26, 1
    mov x0, x20
    adr x1, m_fccmpe
    bl sys.streq
    cbz x0, .chk_b3
.b6c_go:
    ldr x5, [x22, a64_enc.AO_A]
    mov x0, x5
    bl fp_ftype
    cmp x0, 0
    b.lt .te_unsup
    ldr x6, [x23, a64_enc.AO_A]
    cmp x5, x6
    b.ne .te_unsup
    ldr x0, [x24, a64_enc.AO_E]
    bl expr.eval
    cbz x3, .te_fail
    cbnz x1, .te_unsup
    cmp x0, 15
    b.hi .te_unsup
    str x0, [sp, -16]!
    ldr x0, [x22, a64_enc.AO_A]
    bl fp_ftype
    mov x6, x0                  // ftype
    ldr x0, [sp], 16
    movz x2, 0x0400
    movk x2, 0x1e20, lsl 16
    orr x2, x2, x6, lsl 22
    ldr x7, [x23, a64_enc.AO_B] // rm
    orr x2, x2, x7, lsl 16
    ldr x7, [x25, a64_enc.AO_A] // cond
    orr x2, x2, x7, lsl 12
    ldr x7, [x22, a64_enc.AO_B] // rn
    orr x2, x2, x7, lsl 5
    orr x2, x2, x26, lsl 4      // op
    orr x2, x2, x0              // nzcv
    b .te_ok

    // ==== B3 / B4 / B5 / B7 / B8 (2-operand scalar FP) ====
.chk_b3:
    cmp x21, 2
    b.ne .chk_c1
    ldr x4, [x22, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .chk_c1
    ldr x5, [x22, a64_enc.AO_A] // o0.cls
    ldr x6, [x23, a64_enc.AO_KIND]

    // B3: 1-src scalar FP (same S/D class)
    cmp x6, a64_enc.AOP_REG
    b.ne .chk_b5_imm
    // Check fcvt / bfcvt / sha1h first
    mov x0, x20
    adr x1, m_fcvt
    bl sys.streq
    cbnz x0, .chk_b4
    mov x0, x20
    adr x1, m_bfcvt
    bl sys.streq
    cbz x0, .b3_chk_sha1h
    ldr x5, [x22, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_H
    b.ne .te_unsup
    ldr x7, [x23, a64_enc.AO_A]
    cmp x7, a64_enc.RCLS_S
    b.ne .te_unsup
    movz x2, 0x4000
    movk x2, 0x1e63, lsl 16
    ldr x4, [x23, a64_enc.AO_B]
    orr x2, x2, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_B]
    orr x2, x2, x4
    b .te_ok
.b3_chk_sha1h:
    mov x0, x20
    adr x1, m_sha1h
    bl sys.streq
    cbz x0, .b3_not_sha1h
    ldr x5, [x22, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_S
    b.ne .te_unsup
    ldr x7, [x23, a64_enc.AO_A]
    cmp x7, a64_enc.RCLS_S
    b.ne .te_unsup
    movz x2, 0x0800
    movk x2, 0x5e28, lsl 16
    ldr x4, [x23, a64_enc.AO_B]
    orr x2, x2, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_B]
    orr x2, x2, x4
    b .te_ok
.b3_not_sha1h:
    // Check scalar 2-reg misc for B/H/S/D (same-size sqabs/sqneg/suqadd/usqadd + narrowing sqxtn/uqxtn/sqxtun/fcvtxn)
    ldr x5, [x22, a64_enc.AO_A]
    ldr x7, [x23, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_B
    b.lt .chk_b7_gp
    cmp x5, a64_enc.RCLS_D
    b.gt .chk_b7_gp
    cmp x7, a64_enc.RCLS_B
    b.lt .chk_b7_gp
    cmp x7, a64_enc.RCLS_D
    b.gt .chk_b7_gp
    cmp x5, x7
    b.ne .chk_b3_snar
    // Same-size B/H/S/D: check sqabs/sqneg/suqadd/usqadd
    mov x4, (0<<8)|0x07
    mov x0, x20
    adr x1, m_sqabs
    bl sys.streq
    cbnz x0, .b3_s2i_go
    mov x4, (1<<8)|0x07
    mov x0, x20
    adr x1, m_sqneg
    bl sys.streq
    cbnz x0, .b3_s2i_go
    mov x4, (0<<8)|0x03
    mov x0, x20
    adr x1, m_suqadd
    bl sys.streq
    cbnz x0, .b3_s2i_go
    mov x4, (1<<8)|0x03
    mov x0, x20
    adr x1, m_usqadd
    bl sys.streq
    cbnz x0, .b3_s2i_go
    ldr x5, [x22, a64_enc.AO_A]
    mov x0, x5
    bl fp_ftype
    cmp x0, 0
    b.lt .chk_b7_gp
    b .b3_sd_same
.b3_s2i_go:
    ldr x5, [x22, a64_enc.AO_A]
    sub x27, x5, a64_enc.RCLS_B // sz (0..3)
    ubfx x6, x4, 8, 1           // U
    and x7, x4, 0x1f            // op5
    movz x2, 0x0800
    movk x2, 0x5e20, lsl 16
    orr x2, x2, x6, lsl 29
    orr x2, x2, x27, lsl 22
    orr x2, x2, x7, lsl 12
    ldr x9, [x23, a64_enc.AO_B]
    orr x2, x2, x9, lsl 5
    ldr x9, [x22, a64_enc.AO_B]
    orr x2, x2, x9
    b .te_ok
.chk_b3_snar:
    // Narrowing scalar: dst = src - 1 (b<-h, h<-s, s<-d)
    add x4, x5, 1
    cmp x7, x4
    b.ne .chk_b7_gp
    sub x27, x5, a64_enc.RCLS_B // sz (0..2)
    mov x4, (1<<8)|0x12
    mov x0, x20
    adr x1, m_sqxtun
    bl sys.streq
    cbnz x0, .b3_snar_emit
    mov x4, (0<<8)|0x14
    mov x0, x20
    adr x1, m_sqxtn
    bl sys.streq
    cbnz x0, .b3_snar_emit
    mov x4, (1<<8)|0x14
    mov x0, x20
    adr x1, m_uqxtn
    bl sys.streq
    cbnz x0, .b3_snar_emit
    cmp x27, 2                  // fcvtxn s, d (sz=1 in encoding!)
    b.ne .chk_b7_gp
    mov x0, x20
    adr x1, m_fcvtxn
    bl sys.streq
    cbz x0, .chk_b7_gp
    mov x27, 1
    mov x4, (1<<8)|0x16
.b3_snar_emit:
    ubfx x6, x4, 8, 1
    and x7, x4, 0x1f
    movz x2, 0x0800
    movk x2, 0x5e20, lsl 16
    orr x2, x2, x6, lsl 29
    orr x2, x2, x27, lsl 22
    orr x2, x2, x7, lsl 12
    ldr x9, [x23, a64_enc.AO_B]
    orr x2, x2, x9, lsl 5
    ldr x9, [x22, a64_enc.AO_B]
    orr x2, x2, x9
    b .te_ok
.b3_sd_same:
    mov x0, x20
    adr x1, t_sf1
    bl lookup_tbl
    cbz x0, .chk_b5_reg
    ldr x0, [x22, a64_enc.AO_A]
    bl fp_ftype
    mov x8, x0                  // ftype (0=s, 1=d, 3=h)
    // frint32*/frint64* (opc >= 16) are S/D only, not H
    cmp x1, 16
    b.lt .b3_sf1_ok
    cmp x8, 3
    b.eq .te_unsup
.b3_sf1_ok:
    movz x2, 0x4000
    movk x2, 0x1e20, lsl 16
    orr x2, x2, x8, lsl 22
    orr x2, x2, x1, lsl 15
    ldr x9, [x23, a64_enc.AO_B]
    orr x2, x2, x9, lsl 5
    ldr x9, [x22, a64_enc.AO_B]
    orr x2, x2, x9
    b .te_ok

.chk_b5_reg:
    // fcmp / fcmpe h/s/d, h/s/d
    mov x26, 0
    mov x0, x20
    adr x1, m_fcmp
    bl sys.streq
    cbnz x0, .b5_reg_go
    mov x26, 0x10
    mov x0, x20
    adr x1, m_fcmpe
    bl sys.streq
    cbnz x0, .b5_reg_go
    // Scalar SIMD-register FP 2-reg misc: t_scvt (h/s/d)
    mov x0, x20
    adr x1, t_scvt
    bl lookup_tbl
    cbnz x0, .b5_scvt_go
    // Scalar AdvSIMD abs/neg d, d
    ldr x5, [x22, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_D
    b.ne .chk_c1
    mov x4, 0                   // U=0 (abs)
    mov x0, x20
    adr x1, m_abs
    bl sys.streq
    cbnz x0, .b5_san_go
    mov x4, 1                   // U=1 (neg)
    mov x0, x20
    adr x1, m_neg
    bl sys.streq
    cbz x0, .chk_c1
.b5_san_go:
    movz x2, 0xb800
    movk x2, 0x5ee0, lsl 16     // sz=3, op5=0x0b
    orr x2, x2, x4, lsl 29
    ldr x9, [x23, a64_enc.AO_B]
    orr x2, x2, x9, lsl 5
    ldr x9, [x22, a64_enc.AO_B]
    orr x2, x2, x9
    b .te_ok
.b5_scvt_go:
    ldr x5, [x22, a64_enc.AO_A]
    ubfx x4, x1, 16, 1          // u
    ubfx x6, x1, 8, 1           // sz_hi
    and x8, x1, 0x1f            // op5
    cmp x5, a64_enc.RCLS_H
    b.eq .b5_scvt_h
    cmp x5, a64_enc.RCLS_D
    cset x7, eq                 // sz_lo
    orr x5, x7, x6, lsl 1       // fsz
    movz x2, 0x0800
    movk x2, 0x5e20, lsl 16
    orr x2, x2, x4, lsl 29
    orr x2, x2, x5, lsl 22
    orr x2, x2, x8, lsl 12
    ldr x9, [x23, a64_enc.AO_B]
    orr x2, x2, x9, lsl 5
    ldr x9, [x22, a64_enc.AO_B]
    orr x2, x2, x9
    b .te_ok
.b5_scvt_h:
    // Scalar FP16 2-reg misc: 0x5e780800 | (u<<29) | (sz_hi<<23) | (op5<<12)
    movz x2, 0x0800
    movk x2, 0x5e78, lsl 16
    orr x2, x2, x4, lsl 29
    orr x2, x2, x6, lsl 23
    orr x2, x2, x8, lsl 12
    ldr x9, [x23, a64_enc.AO_B]
    orr x2, x2, x9, lsl 5
    ldr x9, [x22, a64_enc.AO_B]
    orr x2, x2, x9
    b .te_ok
.b5_reg_go:
    ldr x0, [x22, a64_enc.AO_A]
    bl fp_ftype
    mov x8, x0                  // ftype (0=s, 1=d, 3=h)
    movz x2, 0x2000
    movk x2, 0x1e20, lsl 16
    orr x2, x2, x8, lsl 22
    ldr x9, [x23, a64_enc.AO_B]
    orr x2, x2, x9, lsl 16
    ldr x9, [x22, a64_enc.AO_B]
    orr x2, x2, x9, lsl 5
    orr x2, x2, x26
    b .te_ok

.chk_b4:
    // fcvt h/s/d, h/s/d (all 6 distinct pairs: S=0, D=1, H=3)
    ldr x5, [x22, a64_enc.AO_A] // dst cls
    ldr x7, [x23, a64_enc.AO_A] // src cls
    cmp x5, x7
    b.eq .te_unsup
    // Map RCLS_H->3, RCLS_S->0, RCLS_D->1
    mov x8, 3
    cmp x5, a64_enc.RCLS_H
    b.eq .b4_dst_ok
    mov x8, 0
    cmp x5, a64_enc.RCLS_S
    b.eq .b4_dst_ok
    mov x8, 1
    cmp x5, a64_enc.RCLS_D
    b.ne .te_unsup
.b4_dst_ok:
    mov x9, 3
    cmp x7, a64_enc.RCLS_H
    b.eq .b4_src_ok
    mov x9, 0
    cmp x7, a64_enc.RCLS_S
    b.eq .b4_src_ok
    mov x9, 1
    cmp x7, a64_enc.RCLS_D
    b.ne .te_unsup
.b4_src_ok:
    // opc = 4 | dst_type
    orr x8, x8, 4
    movz x2, 0x4000
    movk x2, 0x1e20, lsl 16
    orr x2, x2, x9, lsl 22
    orr x2, x2, x8, lsl 15
    ldr x4, [x23, a64_enc.AO_B]
    orr x2, x2, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_B]
    orr x2, x2, x4
    b .te_ok

.chk_b7_gp:
    // B7: fmov GP<->FP (incl. top-half v.d[1]), B8: scvtf/ucvtf/fcvt*
    ldr x5, [x22, a64_enc.AO_A]
    ldr x7, [x23, a64_enc.AO_A]
    mov x0, x20
    adr x1, m_fmov
    bl sys.streq
    cbz x0, .chk_b8
    cmp x5, a64_enc.RCLS_S
    b.ne .b7_ws
    cmp x7, a64_enc.RCLS_W
    b.ne .chk_c1
    movz x2, 0x1e27, lsl 16
    b .b7_pack
.b7_ws:
    cmp x5, a64_enc.RCLS_W
    b.ne .b7_dx
    cmp x7, a64_enc.RCLS_S
    b.eq .b7_ws_go
    cmp x7, a64_enc.RCLS_H
    b.ne .chk_c1
    movz x2, 0x1ee6, lsl 16     // fmov wD, hN
    b .b7_pack
.b7_ws_go:
    movz x2, 0x1e26, lsl 16
    b .b7_pack
.b7_dx:
    cmp x5, a64_enc.RCLS_D
    b.ne .b7_hgp
    cmp x7, a64_enc.RCLS_X
    b.ne .chk_c1
    movz x2, 0x9e67, lsl 16
    b .b7_pack
.b7_hgp:
    cmp x5, a64_enc.RCLS_H
    b.ne .b7_xd
    cmp x7, a64_enc.RCLS_W
    b.eq .b7_hw
    cmp x7, a64_enc.RCLS_X
    b.ne .chk_c1
    movz x2, 0x9ee7, lsl 16     // fmov hD, xN
    b .b7_pack
.b7_hw:
    movz x2, 0x1ee7, lsl 16     // fmov hD, wN
    b .b7_pack
.b7_xd:
    cmp x5, a64_enc.RCLS_X
    b.ne .b7_vd1x
    cmp x7, a64_enc.RCLS_D
    b.eq .b7_xd_go
    cmp x7, a64_enc.RCLS_H
    b.eq .b7_xh_go
    // fmov xD, vN.d[1]
    cmp x7, a64_enc.RCLS_V
    b.ne .chk_c1
    ldr x4, [x23, a64_enc.AO_D]
    cbz x4, .te_unsup
    ldr x4, [x23, a64_enc.AO_E]
    cmp x4, 3                   // .d
    b.ne .te_unsup
    ldr x4, [x23, a64_enc.AO_F]
    cmp x4, 1                   // [1]
    b.ne .te_unsup
    movz x2, 0x9eae, lsl 16
    b .b7_pack
.b7_xh_go:
    movz x2, 0x9ee6, lsl 16     // fmov xD, hN
    b .b7_pack
.b7_xd_go:
    movz x2, 0x9e66, lsl 16
    b .b7_pack
.b7_vd1x:
    // fmov vD.d[1], xN
    cmp x5, a64_enc.RCLS_V
    b.ne .chk_c1
    cmp x7, a64_enc.RCLS_X
    b.ne .chk_c1
    ldr x4, [x22, a64_enc.AO_D]
    cbz x4, .te_unsup
    ldr x4, [x22, a64_enc.AO_E]
    cmp x4, 3                   // .d
    b.ne .te_unsup
    ldr x4, [x22, a64_enc.AO_F]
    cmp x4, 1                   // [1]
    b.ne .te_unsup
    movz x2, 0x9eaf, lsl 16
.b7_pack:
    ldr x9, [x23, a64_enc.AO_B]
    orr x2, x2, x9, lsl 5
    ldr x9, [x22, a64_enc.AO_B]
    orr x2, x2, x9
    b .te_ok

.chk_b8:
    // fjcvtzs wD, dN
    mov x0, x20
    adr x1, m_fjcvtzs
    bl sys.streq
    cbz x0, .b8_not_js
    ldr x5, [x22, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_W
    b.ne .te_unsup
    ldr x7, [x23, a64_enc.AO_A]
    cmp x7, a64_enc.RCLS_D
    b.ne .te_unsup
    movz x2, 0x1e7e, lsl 16
    ldr x4, [x23, a64_enc.AO_B]
    orr x2, x2, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_B]
    orr x2, x2, x4
    b .te_ok
.b8_not_js:
    // scvtf / ucvtf h/s/d, w/x
    mov x26, 2
    mov x0, x20
    adr x1, m_scvtf
    bl sys.streq
    cbnz x0, .b8_i2f
    mov x26, 3
    mov x0, x20
    adr x1, m_ucvtf
    bl sys.streq
    cbnz x0, .b8_i2f
    // fcvt{n,p,m,z,a}{s,u} w/x, h/s/d
    mov x0, x20
    adr x1, t_f2i
    bl lookup_tbl
    cbz x0, .chk_c1
    mov x26, x1                 // (rmode<<3) | opc
.b8_f2i:
    ldr x0, [x22, a64_enc.AO_A]
    bl a64_enc.is_zr_gp
    cbz x0, .chk_c1
    ldr x0, [x23, a64_enc.AO_A]
    bl fp_ftype
    cmp x0, 0
    b.lt .chk_c1
    mov x9, x0                  // ftype (0=s, 1=d, 3=h)
    ldr x5, [x22, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_X
    cset x8, eq                 // sf
    movz x2, 0x1e20, lsl 16
    orr x2, x2, x8, lsl 31
    orr x2, x2, x9, lsl 22
    orr x2, x2, x26, lsl 16
    ldr x4, [x23, a64_enc.AO_B]
    orr x2, x2, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_B]
    orr x2, x2, x4
    b .te_ok
.b8_i2f:
    ldr x0, [x22, a64_enc.AO_A]
    bl fp_ftype
    cmp x0, 0
    b.lt .chk_c1
    mov x9, x0                  // ftype
    ldr x0, [x23, a64_enc.AO_A]
    bl a64_enc.is_zr_gp
    cbz x0, .chk_c1
    ldr x5, [x23, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_X
    cset x8, eq                 // sf
    movz x2, 0x1e20, lsl 16
    orr x2, x2, x8, lsl 31
    orr x2, x2, x9, lsl 22
    orr x2, x2, x26, lsl 16
    ldr x4, [x23, a64_enc.AO_B]
    orr x2, x2, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_B]
    orr x2, x2, x4
    b .te_ok

.chk_b5_imm:
    // fcmp/fcmpe h/s/d, #0.0/#0  OR  fmov h/s/d, #fimm8
    mov x0, x5
    bl fp_ftype
    cmp x0, 0
    b.lt .chk_c1
    mov x26, 0
    mov x0, x20
    adr x1, m_fcmp
    bl sys.streq
    cbnz x0, .b5_z
    mov x26, 0x10
    mov x0, x20
    adr x1, m_fcmpe
    bl sys.streq
    cbnz x0, .b5_z
    mov x0, x20
    adr x1, m_fmov
    bl sys.streq
    cbz x0, .chk_c1

    // B7b: fmov h/s/d, #imm8
    ldr x6, [x23, a64_enc.AO_KIND]
    cmp x6, a64_enc.AOP_FIMM
    b.eq .b7_fimm
    cmp x6, a64_enc.AOP_IMM
    b.ne .te_unsup
    ldr x0, [x23, a64_enc.AO_E]
    bl expr.eval
    cbz x3, .te_fail
    // Convert signed i64 in x0 to f64 bits
    mov x2, 0
    cmp x0, 0
    b.ge .b7_ip
    neg x0, x0
    mov x2, 1
.b7_ip:
    mov x1, 0                   // f64
    bl ieee.u64_to_fp_bits
    b .b7_enc8
.b7_fimm:
    ldr x0, [x23, a64_enc.AO_A] // f64 bits
.b7_enc8:
    bl ieee.encode_fp_imm8
    cbz x0, .te_unsup
    str x1, [sp, -16]!
    ldr x0, [x22, a64_enc.AO_A]
    bl fp_ftype
    mov x8, x0                  // ftype
    ldr x1, [sp], 16
    movz x2, 0x1000
    movk x2, 0x1e20, lsl 16
    orr x2, x2, x8, lsl 22
    orr x2, x2, x1, lsl 13
    ldr x9, [x22, a64_enc.AO_B]
    orr x2, x2, x9
    b .te_ok

.b5_z:
    ldr x6, [x23, a64_enc.AO_KIND]
    cmp x6, a64_enc.AOP_FIMM
    b.ne .b5_z_int
    ldr x7, [x23, a64_enc.AO_A]
    cbnz x7, .te_unsup          // must be +0.0 (bits == 0)
    b .b5_z_emit
.b5_z_int:
    cmp x6, a64_enc.AOP_IMM
    b.ne .te_unsup
    ldr x0, [x23, a64_enc.AO_E]
    bl expr.eval
    cbz x3, .te_fail
    orr x0, x0, x1
    cbnz x0, .te_unsup
.b5_z_emit:
    ldr x0, [x22, a64_enc.AO_A]
    bl fp_ftype
    mov x8, x0                  // ftype
    movz x2, 0x2008
    movk x2, 0x1e20, lsl 16
    orr x2, x2, x8, lsl 22
    ldr x9, [x22, a64_enc.AO_B]
    orr x2, x2, x9, lsl 5
    orr x2, x2, x26
    b .te_ok

    // ==== C. NEON (AdvSIMD) Vector Instructions ====
    // C1. mov vD.8b/16b, vN.8b/16b
.chk_c1:
    cmp x21, 2
    b.ne .chk_c2
    mov x0, x20
    adr x1, m_mov
    bl sys.streq
    cbz x0, .chk_c4
    ldr x4, [x22, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .chk_c4
    ldr x4, [x23, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .chk_c4
    ldr x5, [x22, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_V
    b.ne .chk_c4
    ldr x5, [x23, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_V
    b.ne .chk_c4
    ldr x6, [x22, a64_enc.AO_C]
    ldr x7, [x23, a64_enc.AO_C]
    cmp x6, x7
    b.ne .chk_c4
    cmp x6, a64_enc.ARR_8B
    b.eq .c1_go
    cmp x6, a64_enc.ARR_16B
    b.ne .chk_c4
.c1_go:
    cmp x6, a64_enc.ARR_16B
    cset x8, eq                 // Q
    ldr x9, [x23, a64_enc.AO_B] // rn
    ldr x10, [x22, a64_enc.AO_B] // rd
    movz x2, 0x1c00
    movk x2, 0x0ea0, lsl 16
    orr x2, x2, x8, lsl 30
    orr x2, x2, x9, lsl 16
    orr x2, x2, x9, lsl 5
    orr x2, x2, x10
    b .te_ok

    // C2. Vector 3-same (bitwise, integer, FP, permute) & C3 (by element) & C11m (modimm with shift)
.chk_c2:
    cmp x21, 3
    b.ne .chk_c8
    ldr x4, [x22, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .chk_c9
    ldr x4, [x23, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_IMM
    b.eq .chk_c11_mod
    cmp x4, a64_enc.AOP_REG
    b.ne .chk_c9
    ldr x4, [x24, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .chk_c5
    ldr x5, [x22, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_V
    b.ne .chk_c3_sc
    ldr x5, [x23, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_V
    b.ne .te_unsup
    ldr x5, [x24, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_V
    b.ne .te_unsup

    // Check C3: o2 has lane (indexed FP & Int)
    ldr x6, [x24, a64_enc.AO_D]
    cbnz x6, .do_c3

    ldr x6, [x22, a64_enc.AO_C] // arr
    cbz x6, .te_unsup
    ldr x7, [x23, a64_enc.AO_C]
    cmp x6, x7
    b.ne .chk_c2_diff
    ldr x7, [x24, a64_enc.AO_C]
    cmp x6, x7
    b.ne .chk_c2_diff
    mov x0, x6
    bl vec_arr_info
    cbz x0, .te_unsup
    mov x26, x1                 // Q
    mov x27, x2                 // sz

    // Bitwise 3-same (sz == 0)
    cbnz x27, .c2_int
    mov x0, x20
    adr x1, t_bw3
    bl lookup_tbl
    cbz x0, .c2_int
    lsr x4, x1, 2               // u
    and x5, x1, 3               // bw_sz
    lsl x2, x26, 30
    orr x2, x2, x4, lsl 29
    orr x2, x2, 0x0e << 24
    orr x2, x2, x5, lsl 22
    orr x2, x2, 1 << 21
    ldr x6, [x24, a64_enc.AO_B]
    orr x2, x2, x6, lsl 16
    orr x2, x2, 0x03 << 11
    orr x2, x2, 1 << 10
    ldr x6, [x23, a64_enc.AO_B]
    orr x2, x2, x6, lsl 5
    ldr x6, [x22, a64_enc.AO_B]
    orr x2, x2, x6
    b .te_ok

.c2_int:
    mov x0, x20
    adr x1, t_i3
    bl lookup_tbl
    cbz x0, .c2_fp
    cmp x27, 3
    b.ne .c2_i_msk
    cbz x26, .te_unsup          // .1d is illegal for vector 3-same
.c2_i_msk:
    ubfx x4, x1, 16, 4          // sz_mask
    lsr x4, x4, x27
    tbz x4, 0, .te_unsup
.c2_i_ok:
    ubfx x4, x1, 8, 1           // u
    and x5, x1, 0x1f            // op5
    lsl x2, x26, 30
    orr x2, x2, x4, lsl 29
    orr x2, x2, 0x0e << 24
    orr x2, x2, x27, lsl 22
    orr x2, x2, 1 << 21
    ldr x6, [x24, a64_enc.AO_B]
    orr x2, x2, x6, lsl 16
    orr x2, x2, x5, lsl 11
    orr x2, x2, 1 << 10
    ldr x6, [x23, a64_enc.AO_B]
    orr x2, x2, x6, lsl 5
    ldr x6, [x22, a64_enc.AO_B]
    orr x2, x2, x6
    b .te_ok

.c2_fp:
    // Check RDM vector sqrdmlah/sqrdmlsh (4h/8h/2s/4s -> sz in 1..2, bit 21 = 0)
    cmp x27, 1
    b.lt .c2_perm
    cmp x27, 2
    b.gt .c2_fp_s
    mov x4, 0x10
    mov x0, x20
    adr x1, m_sqrdmlah
    bl sys.streq
    cbnz x0, .c2_rdm_emit
    mov x4, 0x11
    mov x0, x20
    adr x1, m_sqrdmlsh
    bl sys.streq
    cbz x0, .c2_fp_s
.c2_rdm_emit:
    movz x2, 0x0400
    movk x2, 0x2e00, lsl 16
    orr x2, x2, x26, lsl 30
    orr x2, x2, x27, lsl 22
    ldr x6, [x24, a64_enc.AO_B]
    orr x2, x2, x6, lsl 16
    orr x2, x2, x4, lsl 11
    ldr x6, [x23, a64_enc.AO_B]
    orr x2, x2, x6, lsl 5
    ldr x6, [x22, a64_enc.AO_B]
    orr x2, x2, x6
    b .te_ok
.c2_fp_s:
    ldr x6, [x22, a64_enc.AO_C]
    cmp x6, a64_enc.ARR_4H
    b.eq .c2_fp_chk
    cmp x6, a64_enc.ARR_8H
    b.eq .c2_fp_chk
    cmp x6, a64_enc.ARR_2S
    b.eq .c2_fp_chk
    cmp x6, a64_enc.ARR_4S
    b.eq .c2_fp_chk
    cmp x6, a64_enc.ARR_2D
    b.ne .c2_perm
.c2_fp_chk:
    mov x0, x20
    adr x1, t_f3
    bl lookup_tbl
    cbz x0, .c2_perm
    ubfx x4, x1, 16, 1          // u
    ubfx x5, x1, 8, 1           // sz_hi
    and x8, x1, 0x1f            // op5
    ldr x6, [x22, a64_enc.AO_C]
    cmp x6, a64_enc.ARR_4H
    b.eq .c2_fp_h
    cmp x6, a64_enc.ARR_8H
    b.eq .c2_fp_h
    cmp x6, a64_enc.ARR_2D
    cset x7, eq                 // sz_lo
    orr x5, x7, x5, lsl 1       // fsz
    lsl x2, x26, 30
    orr x2, x2, x4, lsl 29
    orr x2, x2, 0x0e << 24
    orr x2, x2, x5, lsl 22
    orr x2, x2, 1 << 21
    ldr x6, [x24, a64_enc.AO_B]
    orr x2, x2, x6, lsl 16
    orr x2, x2, x8, lsl 11
    orr x2, x2, 1 << 10
    ldr x6, [x23, a64_enc.AO_B]
    orr x2, x2, x6, lsl 5
    ldr x6, [x22, a64_enc.AO_B]
    orr x2, x2, x6
    b .te_ok
.c2_fp_h:
    // Vector FP16 3-same: 0x0e400400 | (Q<<30) | (U<<29) | (sz_hi<<23) | (rm<<16) | ((op5&7)<<11)
    and x8, x8, 7
    movz x2, 0x0400
    movk x2, 0x0e40, lsl 16
    orr x2, x2, x26, lsl 30
    orr x2, x2, x4, lsl 29
    orr x2, x2, x5, lsl 23
    ldr x6, [x24, a64_enc.AO_B]
    orr x2, x2, x6, lsl 16
    orr x2, x2, x8, lsl 11
    ldr x6, [x23, a64_enc.AO_B]
    orr x2, x2, x6, lsl 5
    ldr x6, [x22, a64_enc.AO_B]
    orr x2, x2, x6
    b .te_ok

.c2_perm:
    mov x0, x20
    adr x1, t_perm
    bl lookup_tbl
    cbz x0, .c2_ext_same
    cmp x27, 3
    b.ne .c2_p_ok
    cbz x26, .te_unsup
.c2_p_ok:
    lsl x2, x26, 30
    orr x2, x2, 0x0e << 24
    orr x2, x2, x27, lsl 22
    ldr x6, [x24, a64_enc.AO_B]
    orr x2, x2, x6, lsl 16
    orr x2, x2, x1, lsl 12
    orr x2, x2, 2 << 10
    ldr x6, [x23, a64_enc.AO_B]
    orr x2, x2, x6, lsl 5
    ldr x6, [x22, a64_enc.AO_B]
    orr x2, x2, x6
    b .te_ok
.c2_ext_same:
    // Crypto/SHA3 same-arrangement 3-op: sha1su0(4s), sha256su1(4s), rax1(2d), sha512su1(2d)
    ldr x6, [x22, a64_enc.AO_C]
    cmp x6, a64_enc.ARR_4S
    b.eq .c2_es_4s
    cmp x6, a64_enc.ARR_2D
    b.ne .te_unsup
    mov x0, x20
    adr x1, m_rax1
    bl sys.streq
    movz x2, 0x8c00
    movk x2, 0xce60, lsl 16
    cbnz x0, .c2_es_pack
    mov x0, x20
    adr x1, m_sha512su1
    bl sys.streq
    movz x2, 0x8800
    movk x2, 0xce60, lsl 16
    cbnz x0, .c2_es_pack
    b .te_unsup
.c2_es_4s:
    mov x0, x20
    adr x1, m_sha1su0
    bl sys.streq
    movz x2, 0x3000
    movk x2, 0x5e00, lsl 16
    cbnz x0, .c2_es_pack
    mov x0, x20
    adr x1, m_sha256su1
    bl sys.streq
    movz x2, 0x6000
    movk x2, 0x5e00, lsl 16
    cbz x0, .te_unsup
.c2_es_pack:
    ldr x6, [x24, a64_enc.AO_B]
    orr x2, x2, x6, lsl 16
    ldr x6, [x23, a64_enc.AO_B]
    orr x2, x2, x6, lsl 5
    ldr x6, [x22, a64_enc.AO_B]
    orr x2, x2, x6
    b .te_ok

    // C2d. Three-different (long / wide / narrow + *2, plus pmull64/DotProd/I8MM/BF16/FHM)
.chk_c2_diff:
    // Check special-arrangement extensions first (1q, 2h, DotProd, I8MM, BF16, FHM)
    ldr x10, [x22, a64_enc.AO_C] // d_arr
    ldr x11, [x23, a64_enc.AO_C] // n_arr
    ldr x12, [x24, a64_enc.AO_C] // m_arr
    cmp x11, x12
    b.ne .c2d_std
    // PMULL/PMULL2 64x64->128: v.1q, v.1d/2d, v.1d/2d
    cmp x10, a64_enc.ARR_1Q
    b.ne .c2d_not_pmull64
    cmp x11, a64_enc.ARR_1D
    b.eq .c2d_pm64_1
    cmp x11, a64_enc.ARR_2D
    b.ne .te_unsup
    mov x0, x20
    adr x1, m_pmull2
    bl sys.streq
    cbz x0, .te_unsup
    movz x2, 0xe000
    movk x2, 0x4ee0, lsl 16
    b .c2_es_pack
.c2d_pm64_1:
    mov x0, x20
    adr x1, m_pmull
    bl sys.streq
    cbz x0, .te_unsup
    movz x2, 0xe000
    movk x2, 0x0ee0, lsl 16
    b .c2_es_pack
.c2d_not_pmull64:
    // FHM: fmlal/fmlal2/fmlsl/fmlsl2 (2s,2h,2h -> Q=0; 4s,4h,4h -> Q=1)
    cmp x10, a64_enc.ARR_2S
    b.eq .c2d_chk_2s
    cmp x10, a64_enc.ARR_4S
    b.ne .c2d_std
    // dst == 4s
    cmp x11, a64_enc.ARR_4H
    b.eq .c2d_fhm_q1
    cmp x11, a64_enc.ARR_16B
    b.eq .c2d_dot_q1
    cmp x11, a64_enc.ARR_8H
    b.eq .c2d_bf_q1
    b .c2d_std
.c2d_chk_2s:
    cmp x11, a64_enc.ARR_2H
    b.eq .c2d_fhm_q0
    cmp x11, a64_enc.ARR_8B
    b.eq .c2d_dot_q0
    cmp x11, a64_enc.ARR_4H
    b.eq .c2d_bf_q0
    b .c2d_std
.c2d_fhm_q0:
    mov x26, 0
    b .c2d_fhm
.c2d_fhm_q1:
    mov x26, 1
.c2d_fhm:
    mov x0, x20
    adr x1, m_fmlal
    bl sys.streq
    movz x2, 0xec00
    movk x2, 0x0e20, lsl 16
    cbnz x0, .c2d_q_pack
    mov x0, x20
    adr x1, m_fmlal2
    bl sys.streq
    movz x2, 0xcc00
    movk x2, 0x2e20, lsl 16
    cbnz x0, .c2d_q_pack
    mov x0, x20
    adr x1, m_fmlsl
    bl sys.streq
    movz x2, 0xec00
    movk x2, 0x0ea0, lsl 16
    cbnz x0, .c2d_q_pack
    mov x0, x20
    adr x1, m_fmlsl2
    bl sys.streq
    movz x2, 0xcc00
    movk x2, 0x2ea0, lsl 16
    cbnz x0, .c2d_q_pack
    b .c2d_std
.c2d_dot_q0:
    mov x26, 0
    b .c2d_dot
.c2d_dot_q1:
    mov x26, 1
    // smmla/ummla/usmmla (4s, 16b, 16b only)
    mov x0, x20
    adr x1, m_smmla
    bl sys.streq
    movz x2, 0xa400
    movk x2, 0x4e80, lsl 16
    cbnz x0, .c2_es_pack
    mov x0, x20
    adr x1, m_ummla
    bl sys.streq
    movz x2, 0xa400
    movk x2, 0x6e80, lsl 16
    cbnz x0, .c2_es_pack
    mov x0, x20
    adr x1, m_usmmla
    bl sys.streq
    movz x2, 0xac00
    movk x2, 0x4e80, lsl 16
    cbnz x0, .c2_es_pack
.c2d_dot:
    mov x0, x20
    adr x1, m_sdot
    bl sys.streq
    movz x2, 0x9400
    movk x2, 0x0e80, lsl 16
    cbnz x0, .c2d_q_pack
    mov x0, x20
    adr x1, m_udot
    bl sys.streq
    movz x2, 0x9400
    movk x2, 0x2e80, lsl 16
    cbnz x0, .c2d_q_pack
    mov x0, x20
    adr x1, m_usdot
    bl sys.streq
    movz x2, 0x9c00
    movk x2, 0x0e80, lsl 16
    cbnz x0, .c2d_q_pack
    b .c2d_std
.c2d_bf_q0:
    mov x26, 0
    b .c2d_bfdot
.c2d_bf_q1:
    mov x26, 1
    mov x0, x20
    adr x1, m_bfmmla
    bl sys.streq
    movz x2, 0xec00
    movk x2, 0x6e40, lsl 16
    cbnz x0, .c2_es_pack
    mov x0, x20
    adr x1, m_bfmlalb
    bl sys.streq
    movz x2, 0xfc00
    movk x2, 0x2ec0, lsl 16
    cbnz x0, .c2_es_pack
    mov x0, x20
    adr x1, m_bfmlalt
    bl sys.streq
    movz x2, 0xfc00
    movk x2, 0x6ec0, lsl 16
    cbnz x0, .c2_es_pack
.c2d_bfdot:
    mov x0, x20
    adr x1, m_bfdot
    bl sys.streq
    movz x2, 0xfc00
    movk x2, 0x2e40, lsl 16
    cbnz x0, .c2d_q_pack
    b .c2d_std
.c2d_q_pack:
    orr x2, x2, x26, lsl 30
    b .c2_es_pack

.c2d_std:
    ldr x0, [x22, a64_enc.AO_C]
    bl vec_arr_info
    cbz x0, .te_unsup
    mov x10, x1                 // dQ
    mov x11, x2                 // dsz
    ldr x0, [x23, a64_enc.AO_C]
    bl vec_arr_info
    cbz x0, .te_unsup
    mov x12, x1                 // nQ
    mov x13, x2                 // nsz
    ldr x0, [x24, a64_enc.AO_C]
    bl vec_arr_info
    cbz x0, .te_unsup
    mov x14, x1                 // mQ
    mov x15, x2                 // msz
    stp x10, x11, [sp, -48]!
    stp x12, x13, [sp, 16]
    stp x14, x15, [sp, 32]
    adr x26, t_3diff
.c2d_lp:
    ldr x1, [x26]
    cbz x1, .c2d_fail
    mov x0, x20
    bl sys.streq
    mov x27, 0                  // Q=0 (base)
    cbnz x0, .c2d_hit
    ldr x1, [x26, 8]
    mov x0, x20
    bl sys.streq
    mov x27, 1                  // Q=1 (*2)
    cbnz x0, .c2d_hit
    add x26, x26, 24
    b .c2d_lp
.c2d_fail:
    add sp, sp, 48
    b .te_unsup
.c2d_hit:
    ldr x8, [x26, 16]           // flags: (kind<<24)|(sz_mask<<16)|(u<<8)|op4
    ldp x14, x15, [sp, 32]      // mQ, msz
    ldp x12, x13, [sp, 16]      // nQ, nsz
    ldp x10, x11, [sp], 48      // dQ, dsz
    ubfx x4, x8, 24, 2          // kind: 0=long, 1=wide, 2=narrow
    cbz x4, .c2d_long
    cmp x4, 1
    b.eq .c2d_wide
    // Narrow: d=(Q, sz), n=(1, sz+1), m=(1, sz+1)
    cmp x10, x27
    b.ne .te_unsup
    cmp x12, 1
    b.ne .te_unsup
    cmp x14, 1
    b.ne .te_unsup
    add x5, x11, 1
    cmp x13, x5
    b.ne .te_unsup
    cmp x15, x5
    b.ne .te_unsup
    mov x9, x11                 // sz = dsz
    b .c2d_chk_sz
.c2d_long:
    // Long: d=(1, sz+1), n=(Q, sz), m=(Q, sz)
    cmp x10, 1
    b.ne .te_unsup
    cmp x12, x27
    b.ne .te_unsup
    cmp x14, x27
    b.ne .te_unsup
    cmp x13, x15
    b.ne .te_unsup
    add x5, x13, 1
    cmp x11, x5
    b.ne .te_unsup
    mov x9, x13                 // sz = nsz
    b .c2d_chk_sz
.c2d_wide:
    // Wide: d=(1, sz+1), n=(1, sz+1), m=(Q, sz)
    cmp x10, 1
    b.ne .te_unsup
    cmp x12, 1
    b.ne .te_unsup
    cmp x14, x27
    b.ne .te_unsup
    cmp x11, x13
    b.ne .te_unsup
    add x5, x15, 1
    cmp x11, x5
    b.ne .te_unsup
    mov x9, x15                 // sz = msz
.c2d_chk_sz:
    ubfx x5, x8, 16, 4          // sz_mask
    lsr x5, x5, x9
    tbz x5, 0, .te_unsup
    ubfx x6, x8, 8, 1           // U
    and x7, x8, 0xf             // op4
    movz x2, 0x0e20, lsl 16
    orr x2, x2, x27, lsl 30
    orr x2, x2, x6, lsl 29
    orr x2, x2, x9, lsl 22
    ldr x4, [x24, a64_enc.AO_B]
    orr x2, x2, x4, lsl 16
    orr x2, x2, x7, lsl 12
    ldr x4, [x23, a64_enc.AO_B]
    orr x2, x2, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_B]
    orr x2, x2, x4
    b .te_ok

    // C3s. Scalar by element & Crypto 3-op (sha1c/p/m, sha256h/h2, sha512h/h2)
.chk_c3_sc:
    ldr x6, [x24, a64_enc.AO_A]
    cmp x6, a64_enc.RCLS_V
    b.ne .te_unsup
    ldr x6, [x24, a64_enc.AO_D]
    cbnz x6, .c3s_el_go
    // Crypto 3-op: o0=Q, o1=S or Q, o2=v.4s or v.2d
    cmp x5, a64_enc.RCLS_Q
    b.ne .te_unsup
    ldr x6, [x23, a64_enc.AO_A]
    ldr x7, [x24, a64_enc.AO_C]
    cmp x7, a64_enc.ARR_4S
    b.eq .c3s_sha1256
    cmp x7, a64_enc.ARR_2D
    b.ne .te_unsup
    cmp x6, a64_enc.RCLS_Q
    b.ne .te_unsup
    mov x0, x20
    adr x1, m_sha512h
    bl sys.streq
    movz x2, 0x8000
    movk x2, 0xce60, lsl 16
    cbnz x0, .c2_es_pack
    mov x0, x20
    adr x1, m_sha512h2
    bl sys.streq
    movz x2, 0x8400
    movk x2, 0xce60, lsl 16
    cbnz x0, .c2_es_pack
    b .te_unsup
.c3s_sha1256:
    cmp x6, a64_enc.RCLS_S
    b.eq .c3s_sha1
    cmp x6, a64_enc.RCLS_Q
    b.ne .te_unsup
    mov x0, x20
    adr x1, m_sha256h
    bl sys.streq
    movz x2, 0x4000
    movk x2, 0x5e00, lsl 16
    cbnz x0, .c2_es_pack
    mov x0, x20
    adr x1, m_sha256h2
    bl sys.streq
    movz x2, 0x5000
    movk x2, 0x5e00, lsl 16
    cbnz x0, .c2_es_pack
    b .te_unsup
.c3s_sha1:
    mov x0, x20
    adr x1, m_sha1c
    bl sys.streq
    movz x2, 0x5e00, lsl 16
    cbnz x0, .c2_es_pack
    mov x0, x20
    adr x1, m_sha1p
    bl sys.streq
    movz x2, 0x1000
    movk x2, 0x5e00, lsl 16
    cbnz x0, .c2_es_pack
    mov x0, x20
    adr x1, m_sha1m
    bl sys.streq
    movz x2, 0x2000
    movk x2, 0x5e00, lsl 16
    cbnz x0, .c2_es_pack
    b .te_unsup
.c3s_el_go:
    ldr x6, [x23, a64_enc.AO_A]
    cmp x5, x6
    b.ne .c3s_long
    // Same-size scalar by element: check FP (h/s/d) then Int (h/s)
    mov x0, x5
    bl fp_ftype
    cmp x0, 0
    b.lt .c3s_int
    mov x26, (0<<8)|1           // (U<<8)|op4: fmla=1, fmls=5, fmul=9, fmulx=(1<<8)|9
    mov x0, x20
    adr x1, m_fmla
    bl sys.streq
    cbnz x0, .c3s_fp_go
    mov x26, (0<<8)|5
    mov x0, x20
    adr x1, m_fmls
    bl sys.streq
    cbnz x0, .c3s_fp_go
    mov x26, (0<<8)|9
    mov x0, x20
    adr x1, m_fmul
    bl sys.streq
    cbnz x0, .c3s_fp_go
    mov x26, (1<<8)|9
    mov x0, x20
    adr x1, m_fmulx
    bl sys.streq
    cbnz x0, .c3s_fp_go
.c3s_int:
    ldr x5, [x22, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_H
    b.lt .te_unsup
    cmp x5, a64_enc.RCLS_S
    b.gt .te_unsup
    mov x26, (0<<8)|0xc
    mov x0, x20
    adr x1, m_sqdmulh
    bl sys.streq
    cbnz x0, .c3s_hs_go
    mov x26, (0<<8)|0xd
    mov x0, x20
    adr x1, m_sqrdmulh
    bl sys.streq
    cbnz x0, .c3s_hs_go
    mov x26, (1<<8)|0xd
    mov x0, x20
    adr x1, m_sqrdmlah
    bl sys.streq
    cbnz x0, .c3s_hs_go
    mov x26, (1<<8)|0xf
    mov x0, x20
    adr x1, m_sqrdmlsh
    bl sys.streq
    cbz x0, .te_unsup
.c3s_hs_go:
    ldr x5, [x23, a64_enc.AO_A]
    sub x11, x5, a64_enc.RCLS_B // sz = 1 (.h) or 2 (.s)
    ldr x7, [x24, a64_enc.AO_E]
    cmp x7, x11
    b.ne .te_unsup
    ldr x8, [x24, a64_enc.AO_F]
    ldr x9, [x24, a64_enc.AO_B]
    cmp x11, 1
    b.eq .c3s_h_idx
    and x12, x8, 1
    ubfx x13, x8, 1, 1
    ubfx x14, x9, 4, 1
    and x15, x9, 15
    b .c3s_emit
.c3s_h_idx:
    cmp x9, 16
    b.ge .te_unsup              // .h[idx] requires v0..v15
    and x14, x8, 1              // M = idx[0]
    ubfx x12, x8, 1, 1          // L = idx[1]
    ubfx x13, x8, 2, 1          // H = idx[2]
    and x15, x9, 15
    b .c3s_emit
.c3s_long:
    // Scalar long by element: sqdmlal/sqdmlsl/sqdmull s, h, vM.h[i] or d, s, vM.s[i]
    cmp x6, a64_enc.RCLS_H
    b.lt .te_unsup
    cmp x6, a64_enc.RCLS_S
    b.gt .te_unsup
    add x4, x6, 1
    cmp x5, x4
    b.ne .te_unsup
    mov x26, (0<<8)|0x3
    mov x0, x20
    adr x1, m_sqdmlal
    bl sys.streq
    cbnz x0, .c3s_hs_go
    mov x26, (0<<8)|0x7
    mov x0, x20
    adr x1, m_sqdmlsl
    bl sys.streq
    cbnz x0, .c3s_hs_go
    mov x26, (0<<8)|0xb
    mov x0, x20
    adr x1, m_sqdmull
    bl sys.streq
    cbnz x0, .c3s_hs_go
    b .te_unsup
.c3s_fp_go:
    ldr x5, [x22, a64_enc.AO_A]
    ldr x7, [x24, a64_enc.AO_E] // lane_sz
    ldr x8, [x24, a64_enc.AO_F] // lane_idx
    ldr x9, [x24, a64_enc.AO_B] // rm
    cmp x5, a64_enc.RCLS_H
    b.eq .c3s_fp_h
    cmp x5, a64_enc.RCLS_D
    b.eq .c3s_d
    cmp x7, 2
    b.ne .te_unsup
    mov x11, 2                  // sz
    and x12, x8, 1              // L
    ubfx x13, x8, 1, 1          // H
    ubfx x14, x9, 4, 1          // M
    and x15, x9, 15             // rm4
    b .c3s_emit
.c3s_fp_h:
    cmp x7, 1
    b.ne .te_unsup
    cmp x9, 16
    b.ge .te_unsup              // .h[idx] requires v0..v15
    mov x11, 0                  // sz = 00 for FP16 by-element
    and x14, x8, 1              // M = idx[0]
    ubfx x12, x8, 1, 1          // L = idx[1]
    ubfx x13, x8, 2, 1          // H = idx[2]
    and x15, x9, 15
    b .c3s_emit
.c3s_d:
    cmp x7, 3
    b.ne .te_unsup
    mov x11, 3                  // sz
    mov x12, 0                  // L
    and x13, x8, 1              // H
    ubfx x14, x9, 4, 1          // M
    and x15, x9, 15             // rm4
.c3s_emit:
    ubfx x4, x26, 8, 1          // U
    and x5, x26, 15             // op4
    movz x2, 0x5f00, lsl 16
    orr x2, x2, x4, lsl 29
    orr x2, x2, x11, lsl 22
    orr x2, x2, x12, lsl 21
    orr x2, x2, x14, lsl 20
    orr x2, x2, x15, lsl 16
    orr x2, x2, x5, lsl 12
    orr x2, x2, x13, lsl 11
    ldr x4, [x23, a64_enc.AO_B]
    orr x2, x2, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_B]
    orr x2, x2, x4
    b .te_ok

    // C3. Vector by element (FP & Int, same-size & long)
.do_c3:
    ldr x6, [x22, a64_enc.AO_C]
    ldr x7, [x23, a64_enc.AO_C]
    cmp x6, x7
    b.ne .do_c3_long
    // Same-size FP: fmla/fmls/fmul/fmulx
    mov x26, (0<<8)|1
    mov x0, x20
    adr x1, m_fmla
    bl sys.streq
    cbnz x0, .c3_fp
    mov x26, (0<<8)|5
    mov x0, x20
    adr x1, m_fmls
    bl sys.streq
    cbnz x0, .c3_fp
    mov x26, (0<<8)|9
    mov x0, x20
    adr x1, m_fmul
    bl sys.streq
    cbnz x0, .c3_fp
    mov x26, (1<<8)|9
    mov x0, x20
    adr x1, m_fmulx
    bl sys.streq
    cbnz x0, .c3_fp
    // Same-size Int: mla/mls/mul/sqdmulh/sqrdmulh
    mov x26, (1<<8)|0
    mov x0, x20
    adr x1, m_mla
    bl sys.streq
    cbnz x0, .c3_int
    mov x26, (1<<8)|4
    mov x0, x20
    adr x1, m_mls
    bl sys.streq
    cbnz x0, .c3_int
    mov x26, (0<<8)|8
    mov x0, x20
    adr x1, m_mul
    bl sys.streq
    cbnz x0, .c3_int
    mov x26, (0<<8)|0xc
    mov x0, x20
    adr x1, m_sqdmulh
    bl sys.streq
    cbnz x0, .c3_int
    mov x26, (0<<8)|0xd
    mov x0, x20
    adr x1, m_sqrdmulh
    bl sys.streq
    cbnz x0, .c3_int
    mov x26, (1<<8)|0xd
    mov x0, x20
    adr x1, m_sqrdmlah
    bl sys.streq
    cbnz x0, .c3_int
    mov x26, (1<<8)|0xf
    mov x0, x20
    adr x1, m_sqrdmlsh
    bl sys.streq
    cbz x0, .te_unsup
.c3_int:
    ldr x0, [x22, a64_enc.AO_C]
    bl vec_arr_info
    cbz x0, .te_unsup
    mov x10, x1                 // Q
    mov x11, x2                 // sz (must be 1=h or 2=s)
    ldr x7, [x24, a64_enc.AO_E] // lane_sz
    cmp x7, x11
    b.ne .te_unsup
    ldr x8, [x24, a64_enc.AO_F] // lane_idx
    ldr x9, [x24, a64_enc.AO_B] // rm
    cmp x11, 1
    b.eq .c3_h_idx
    cmp x11, 2
    b.ne .te_unsup
    and x12, x8, 1              // L = idx[0]
    ubfx x13, x8, 1, 1          // H = idx[1]
    ubfx x14, x9, 4, 1          // M = rm[4]
    and x15, x9, 15             // rm4
    b .c3_emit_all
.c3_h_idx:
    cmp x9, 16
    b.ge .te_unsup              // .h[idx] requires v0..v15!
    and x14, x8, 1              // M = idx[0]
    ubfx x12, x8, 1, 1          // L = idx[1]
    ubfx x13, x8, 2, 1          // H = idx[2]
    and x15, x9, 15             // rm4
    b .c3_emit_all
.c3_fp:
    ldr x6, [x22, a64_enc.AO_C] // arr
    ldr x7, [x24, a64_enc.AO_E] // lane_sz
    ldr x8, [x24, a64_enc.AO_F] // lane_idx
    ldr x9, [x24, a64_enc.AO_B] // rm
    cmp x6, a64_enc.ARR_4H
    b.eq .c3_fp_h
    cmp x6, a64_enc.ARR_8H
    b.eq .c3_fp_h
    cmp x6, a64_enc.ARR_2D
    b.eq .c3_d
    cmp x7, 2
    b.ne .te_unsup
    cmp x6, a64_enc.ARR_2S
    b.eq .c3_s
    cmp x6, a64_enc.ARR_4S
    b.ne .te_unsup
.c3_s:
    cmp x6, a64_enc.ARR_4S
    cset x10, eq                // Q
    mov x11, 2                  // sz
    and x12, x8, 1              // L
    ubfx x13, x8, 1, 1          // H
    ubfx x14, x9, 4, 1          // M
    and x15, x9, 15             // rm4
    b .c3_emit_all
.c3_fp_h:
    cmp x7, 1
    b.ne .te_unsup
    cmp x9, 16
    b.ge .te_unsup              // .h[idx] requires v0..v15
    cmp x6, a64_enc.ARR_8H
    cset x10, eq                // Q
    mov x11, 0                  // sz = 00 for FP16 by-element
    and x14, x8, 1              // M = idx[0]
    ubfx x12, x8, 1, 1          // L = idx[1]
    ubfx x13, x8, 2, 1          // H = idx[2]
    and x15, x9, 15
    b .c3_emit_all
.c3_d:
    cmp x7, 3
    b.ne .te_unsup
    mov x10, 1                  // Q
    mov x11, 3                  // sz
    mov x12, 0                  // L
    and x13, x8, 1              // H
    ubfx x14, x9, 4, 1          // M
    and x15, x9, 15             // rm4
.c3_emit_all:
    ubfx x4, x26, 8, 1          // U
    and x5, x26, 15             // op4
    lsl x2, x10, 30
    orr x2, x2, x4, lsl 29
    orr x2, x2, 0x0f << 24
    orr x2, x2, x11, lsl 22
    orr x2, x2, x12, lsl 21
    orr x2, x2, x14, lsl 20
    orr x2, x2, x15, lsl 16
    orr x2, x2, x5, lsl 12
    orr x2, x2, x13, lsl 11
    ldr x4, [x23, a64_enc.AO_B]
    orr x2, x2, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_B]
    orr x2, x2, x4
    b .te_ok

.do_c3_long:
    // Check DotProd/I8MM (.4b[0..3]), BF16 (.2h[0..3] and bfmlalb/t .h[0..7]), and FHM (fmlal/fmlsl* .h[0..7])
    ldr x7, [x24, a64_enc.AO_E] // lane_sz
    cmp x7, 4                   // .4b[0..3]
    b.eq .c3l_dot4b
    cmp x7, 5                   // .2h[0..3]
    b.eq .c3l_bf2h
    cmp x7, 1                   // .h[0..7] -> could be bfmlalb/t, fmlal*, or standard long int
    b.ne .c3l_std
    // Check bfmlalb/bfmlalt (4s, 8h, v0..v15.h[0..7])
    ldr x4, [x22, a64_enc.AO_C]
    ldr x5, [x23, a64_enc.AO_C]
    cmp x4, a64_enc.ARR_4S
    b.ne .c3l_chk_fhm
    cmp x5, a64_enc.ARR_8H
    b.ne .c3l_chk_fhm
    mov x10, 0
    mov x0, x20
    adr x1, m_bfmlalb
    bl sys.streq
    cbnz x0, .c3l_bfmla_go
    mov x10, 1
    mov x0, x20
    adr x1, m_bfmlalt
    bl sys.streq
    cbz x0, .c3l_std
.c3l_bfmla_go:
    ldr x8, [x24, a64_enc.AO_F]
    ldr x9, [x24, a64_enc.AO_B]
    cmp x9, 16
    b.ge .te_unsup
    mov x11, 3                  // sz = 11
    mov x26, (0<<8)|0xf
    and x14, x8, 1
    ubfx x12, x8, 1, 1
    ubfx x13, x8, 2, 1
    and x15, x9, 15
    b .c3_emit_all
.c3l_chk_fhm:
    // FHM indexed: (2s, 2h, v.h[0..7] -> Q=0) or (4s, 4h, v.h[0..7] -> Q=1)
    cmp x4, a64_enc.ARR_2S
    b.eq .c3l_fhm_q0
    cmp x4, a64_enc.ARR_4S
    b.ne .c3l_std
    cmp x5, a64_enc.ARR_4H
    b.ne .c3l_std
    mov x10, 1
    b .c3l_fhm_m
.c3l_fhm_q0:
    cmp x5, a64_enc.ARR_2H
    b.ne .c3l_std
    mov x10, 0
.c3l_fhm_m:
    mov x26, (0<<8)|0x0
    mov x0, x20
    adr x1, m_fmlal
    bl sys.streq
    cbnz x0, .c3l_fhm_go
    mov x26, (0<<8)|0x4
    mov x0, x20
    adr x1, m_fmlsl
    bl sys.streq
    cbnz x0, .c3l_fhm_go
    mov x26, (1<<8)|0x8
    mov x0, x20
    adr x1, m_fmlal2
    bl sys.streq
    cbnz x0, .c3l_fhm_go
    mov x26, (1<<8)|0xc
    mov x0, x20
    adr x1, m_fmlsl2
    bl sys.streq
    cbz x0, .c3l_std
.c3l_fhm_go:
    ldr x8, [x24, a64_enc.AO_F]
    ldr x9, [x24, a64_enc.AO_B]
    cmp x9, 16
    b.ge .te_unsup
    mov x11, 2                  // sz = 10
    and x14, x8, 1
    ubfx x12, x8, 1, 1
    ubfx x13, x8, 2, 1
    and x15, x9, 15
    b .c3_emit_all

.c3l_dot4b:
    // sdot/udot/usdot/sudot v.2s/4s, v.8b/16b, v0..v31.4b[0..3]
    ldr x4, [x22, a64_enc.AO_C]
    ldr x5, [x23, a64_enc.AO_C]
    cmp x4, a64_enc.ARR_2S
    b.eq .c3l_d4_q0
    cmp x4, a64_enc.ARR_4S
    b.ne .te_unsup
    cmp x5, a64_enc.ARR_16B
    b.ne .te_unsup
    mov x10, 1
    b .c3l_d4_m
.c3l_d4_q0:
    cmp x5, a64_enc.ARR_8B
    b.ne .te_unsup
    mov x10, 0
.c3l_d4_m:
    mov x11, 2                  // sz = 2 (except sudot = 0)
    mov x26, (0<<8)|0xe
    mov x0, x20
    adr x1, m_sdot
    bl sys.streq
    cbnz x0, .c3l_d4_go
    mov x26, (1<<8)|0xe
    mov x0, x20
    adr x1, m_udot
    bl sys.streq
    cbnz x0, .c3l_d4_go
    mov x26, (0<<8)|0xf
    mov x0, x20
    adr x1, m_usdot
    bl sys.streq
    cbnz x0, .c3l_d4_go
    mov x11, 0                  // sudot has sz = 0
    mov x26, (0<<8)|0xf
    mov x0, x20
    adr x1, m_sudot
    bl sys.streq
    cbz x0, .te_unsup
.c3l_d4_go:
    ldr x8, [x24, a64_enc.AO_F]
    ldr x9, [x24, a64_enc.AO_B]
    and x12, x8, 1              // L = idx[0]
    ubfx x13, x8, 1, 1          // H = idx[1]
    ubfx x14, x9, 4, 1          // M = rm[4]
    and x15, x9, 15
    b .c3_emit_all

.c3l_bf2h:
    // bfdot v.2s/4s, v.4h/8h, v0..v31.2h[0..3]
    mov x0, x20
    adr x1, m_bfdot
    bl sys.streq
    cbz x0, .te_unsup
    ldr x4, [x22, a64_enc.AO_C]
    ldr x5, [x23, a64_enc.AO_C]
    cmp x4, a64_enc.ARR_2S
    b.eq .c3l_bf_q0
    cmp x4, a64_enc.ARR_4S
    b.ne .te_unsup
    cmp x5, a64_enc.ARR_8H
    b.ne .te_unsup
    mov x10, 1
    b .c3l_bf_go
.c3l_bf_q0:
    cmp x5, a64_enc.ARR_4H
    b.ne .te_unsup
    mov x10, 0
.c3l_bf_go:
    mov x11, 1                  // sz = 01
    mov x26, (0<<8)|0xf
    b .c3l_d4_go

.c3l_std:
    // Indexed long int: smull/umull/smlal/umlal/smlsl/umlsl/sqdmull/sqdmlal/sqdmlsl (+ *2)
    adr x27, t_el_long
.c3l_lp:
    ldr x1, [x27]
    cbz x1, .te_unsup
    mov x0, x20
    bl sys.streq
    mov x10, 0                  // Q=0 (base)
    cbnz x0, .c3l_hit
    ldr x1, [x27, 8]
    mov x0, x20
    bl sys.streq
    mov x10, 1                  // Q=1 (*2)
    cbnz x0, .c3l_hit
    add x27, x27, 24
    b .c3l_lp
.c3l_hit:
    ldr x26, [x27, 16]          // (U<<8)|op4
    str x10, [sp, -16]!
    ldr x0, [x22, a64_enc.AO_C]
    bl vec_arr_info
    cbz x0, .c3l_fail
    cbz x1, .c3l_fail           // dst must be Q=1 (4s or 2d)
    mov x11, x2                 // dsz (2 or 3)
    ldr x0, [x23, a64_enc.AO_C]
    bl vec_arr_info
    ldr x10, [sp], 16
    cbz x0, .te_unsup
    cmp x1, x10                 // src Q must match Q
    b.ne .te_unsup
    add x4, x2, 1
    cmp x11, x4                 // dsz == ssz + 1
    b.ne .te_unsup
    mov x11, x2                 // sz = ssz (1=h or 2=s)
    ldr x7, [x24, a64_enc.AO_E]
    cmp x7, x11
    b.ne .te_unsup
    ldr x8, [x24, a64_enc.AO_F] // lane_idx
    ldr x9, [x24, a64_enc.AO_B] // rm
    cmp x11, 1
    b.eq .c3_h_idx
    cmp x11, 2
    b.ne .te_unsup
    and x12, x8, 1
    ubfx x13, x8, 1, 1
    ubfx x14, x9, 4, 1
    and x15, x9, 15
    b .c3_emit_all
.c3l_fail:
    add sp, sp, 16
    b .te_unsup

    // C5 & C6: 3-op vector with immediate o2 (and B8b: scalar fixed-point conversions)
.chk_c5:
    cmp x4, a64_enc.AOP_FIMM
    b.eq .chk_c5_fp0
    cmp x4, a64_enc.AOP_IMM
    b.ne .te_unsup
    ldr x5, [x22, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_V
    b.ne .chk_b8_fix
    ldr x5, [x23, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_V
    b.ne .te_unsup
    ldr x6, [x22, a64_enc.AO_C]
    ldr x7, [x23, a64_enc.AO_C]
    cmp x6, x7
    b.ne .chk_c5_diff
    mov x0, x6
    bl vec_arr_info
    cbz x0, .te_unsup
    mov x26, x1                 // Q
    mov x27, x2                 // sz

    // Check C5: cmeq/cmgt/cmge/cmle/cmlt vD, vN, #0
    mov x8, 0                   // (u<<8)|op5
    mov x0, x20
    adr x1, m_cmgt
    bl sys.streq
    mov x8, 0x08
    cbnz x0, .c5_go
    mov x0, x20
    adr x1, m_cmge
    bl sys.streq
    mov x8, (1<<8)|0x08
    cbnz x0, .c5_go
    mov x0, x20
    adr x1, m_cmeq
    bl sys.streq
    mov x8, 0x09
    cbnz x0, .c5_go
    mov x0, x20
    adr x1, m_cmle
    bl sys.streq
    mov x8, (1<<8)|0x09
    cbnz x0, .c5_go
    mov x0, x20
    adr x1, m_cmlt
    bl sys.streq
    mov x8, 0x0a
    cbnz x0, .c5_go
    // Check FP compare zero with integer #0
    b .chk_c5_fp0_try

.chk_c5_fp0:
    ldr x5, [x22, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_V
    b.ne .chk_b8_sfp0
    ldr x5, [x23, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_V
    b.ne .te_unsup
    ldr x6, [x22, a64_enc.AO_C]
    ldr x7, [x23, a64_enc.AO_C]
    cmp x6, x7
    b.ne .te_unsup
    mov x0, x6
    bl vec_arr_info
    cbz x0, .te_unsup
    mov x26, x1
    mov x27, x2
.chk_c5_fp0_try:
    mov x0, x20
    adr x1, m_fcmgt
    bl sys.streq
    mov x8, (0<<8)|0x0c
    cbnz x0, .c5_fp0_go
    mov x0, x20
    adr x1, m_fcmge
    bl sys.streq
    mov x8, (1<<8)|0x0c
    cbnz x0, .c5_fp0_go
    mov x0, x20
    adr x1, m_fcmeq
    bl sys.streq
    mov x8, (0<<8)|0x0d
    cbnz x0, .c5_fp0_go
    mov x0, x20
    adr x1, m_fcmle
    bl sys.streq
    mov x8, (1<<8)|0x0d
    cbnz x0, .c5_fp0_go
    mov x0, x20
    adr x1, m_fcmlt
    bl sys.streq
    mov x8, (0<<8)|0x0e
    cbnz x0, .c5_fp0_go
    ldr x4, [x24, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_IMM
    b.eq .chk_c6
    b .te_unsup
.c5_fp0_go:
    ldr x6, [x22, a64_enc.AO_C]
    cmp x6, a64_enc.ARR_4H
    b.eq .c5_fp0_chk
    cmp x6, a64_enc.ARR_8H
    b.eq .c5_fp0_chk
    cmp x6, a64_enc.ARR_2S
    b.eq .c5_fp0_chk
    cmp x6, a64_enc.ARR_4S
    b.eq .c5_fp0_chk
    cmp x6, a64_enc.ARR_2D
    b.ne .te_unsup
.c5_fp0_chk:
    ldr x4, [x24, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_FIMM
    b.ne .c5_fp0_int
    ldr x7, [x24, a64_enc.AO_A]
    cbnz x7, .te_unsup
    b .c5_fp0_emit
.c5_fp0_int:
    str x8, [sp, -16]!
    ldr x0, [x24, a64_enc.AO_E]
    bl expr.eval
    ldr x8, [sp], 16
    cbz x3, .te_fail
    orr x0, x0, x1
    cbnz x0, .te_unsup
.c5_fp0_emit:
    ubfx x4, x8, 8, 1           // u
    and x5, x8, 0x1f            // op5
    ldr x6, [x22, a64_enc.AO_C]
    cmp x6, a64_enc.ARR_4H
    b.eq .c5_fp0_h
    cmp x6, a64_enc.ARR_8H
    b.eq .c5_fp0_h
    cmp x6, a64_enc.ARR_2D
    cset x7, eq
    orr x7, x7, 2               // sz_hi=1, sz_lo=(arr==2D)
    lsl x2, x26, 30
    orr x2, x2, x4, lsl 29
    orr x2, x2, 0x0e << 24
    orr x2, x2, x7, lsl 22
    orr x2, x2, 0x10 << 17
    orr x2, x2, x5, lsl 12
    orr x2, x2, 2 << 10
    ldr x6, [x23, a64_enc.AO_B]
    orr x2, x2, x6, lsl 5
    ldr x6, [x22, a64_enc.AO_B]
    orr x2, x2, x6
    b .te_ok
.c5_fp0_h:
    // Vector FP16 compare-zero: 0x0ef80800 | (Q<<30) | (U<<29) | (op5<<12)
    movz x2, 0x0800
    movk x2, 0x0ef8, lsl 16
    orr x2, x2, x26, lsl 30
    orr x2, x2, x4, lsl 29
    orr x2, x2, x5, lsl 12
    ldr x6, [x23, a64_enc.AO_B]
    orr x2, x2, x6, lsl 5
    ldr x6, [x22, a64_enc.AO_B]
    orr x2, x2, x6
    b .te_ok

.chk_c5_diff:
    // shll / shll2, sshll / sshll2 / ushll / ushll2, narrowing shifts (t_shnar)
    mov x26, 0                  // Q: 0=shll, 1=shll2
    mov x0, x20
    adr x1, m_shll
    bl sys.streq
    cbnz x0, .c5_shll
    mov x26, 1
    mov x0, x20
    adr x1, m_shll2
    bl sys.streq
    cbnz x0, .c5_shll
    // Widening shifts: sshll/sshll2/ushll/ushll2
    mov x26, 0
    mov x8, 0                   // U=0
    mov x0, x20
    adr x1, m_sshll
    bl sys.streq
    cbnz x0, .c5_wsh
    mov x26, 1
    mov x0, x20
    adr x1, m_sshll2
    bl sys.streq
    cbnz x0, .c5_wsh
    mov x26, 0
    mov x8, 1                   // U=1
    mov x0, x20
    adr x1, m_ushll
    bl sys.streq
    cbnz x0, .c5_wsh
    mov x26, 1
    mov x0, x20
    adr x1, m_ushll2
    bl sys.streq
    cbnz x0, .c5_wsh
    // Narrowing shifts: t_shnar
    adr x27, t_shnar
.c5_nar_lp:
    ldr x1, [x27]
    cbz x1, .te_unsup
    mov x0, x20
    bl sys.streq
    mov x26, 0
    cbnz x0, .c5_nar_hit
    ldr x1, [x27, 8]
    mov x0, x20
    bl sys.streq
    mov x26, 1
    cbnz x0, .c5_nar_hit
    add x27, x27, 24
    b .c5_nar_lp
.c5_nar_hit:
    ldr x8, [x27, 16]           // (U<<8)|op5
    str x8, [sp, -16]!
    ldr x0, [x22, a64_enc.AO_C]
    bl vec_arr_info
    cbz x0, .c5_nar_fail
    cmp x1, x26
    b.ne .c5_nar_fail
    mov x27, x2                 // sz = dsz (0..2)
    cmp x27, 3
    b.ge .c5_nar_fail
    ldr x0, [x23, a64_enc.AO_C]
    bl vec_arr_info
    cbz x0, .c5_nar_fail
    cmp x1, 1
    b.ne .c5_nar_fail
    add x4, x27, 1
    cmp x2, x4
    b.ne .c5_nar_fail
    ldr x0, [x24, a64_enc.AO_E]
    bl expr.eval
    ldr x8, [sp], 16
    cbz x3, .te_fail
    cbnz x1, .te_unsup
    mov x9, 8
    lsl x9, x9, x27             // maxs = 8 << sz
    cmp x0, 1
    b.lt .te_unsup
    cmp x0, x9
    b.gt .te_unsup
    lsl x10, x9, 1
    sub x10, x10, x0            // imm7 = 2*maxs - sh
    b .c6_emit
.c5_nar_fail:
    add sp, sp, 16
    b .te_unsup
.c5_wsh:
    str x8, [sp, -16]!
    ldr x0, [x22, a64_enc.AO_C]
    bl vec_arr_info
    cbz x0, .c5_nar_fail
    cbz x1, .c5_nar_fail        // dst must be Q=1
    cbz x2, .c5_nar_fail
    sub x27, x2, 1              // sz = dsz - 1 (0..2)
    ldr x0, [x23, a64_enc.AO_C]
    bl vec_arr_info
    cbz x0, .c5_nar_fail
    cmp x1, x26
    b.ne .c5_nar_fail
    cmp x2, x27
    b.ne .c5_nar_fail
    ldr x0, [x24, a64_enc.AO_E]
    bl expr.eval
    ldr x8, [sp], 16
    cbz x3, .te_fail
    cbnz x1, .te_unsup
    mov x9, 8
    lsl x9, x9, x27             // maxs = 8 << sz
    cmp x0, 0
    b.lt .te_unsup
    cmp x0, x9
    b.ge .te_unsup
    add x10, x9, x0             // imm7 = maxs + sh
    lsl x8, x8, 8
    add x8, x8, 0x14            // op5 = 0x14
    b .c6_emit
.c5_shll:
    ldr x0, [x22, a64_enc.AO_C]
    bl vec_arr_info
    cbz x0, .te_unsup
    cbz x1, .te_unsup           // dst must be Q=1 (8h/4s/2d)
    mov x27, x2                 // dst_sz (1..3)
    cbz x27, .te_unsup
    sub x27, x27, 1             // sz = dst_sz - 1 (0..2)
    ldr x0, [x23, a64_enc.AO_C]
    bl vec_arr_info
    cbz x0, .te_unsup
    cmp x1, x26                 // src Q must match Q
    b.ne .te_unsup
    cmp x2, x27                 // src sz must match sz
    b.ne .te_unsup
    ldr x0, [x24, a64_enc.AO_E]
    bl expr.eval
    cbz x3, .te_fail
    cbnz x1, .te_unsup
    mov x4, 8
    lsl x4, x4, x27             // expected shift = 8 << sz (8/16/32)
    cmp x0, x4
    b.ne .te_unsup
    movz x2, 0x3800
    movk x2, 0x2e21, lsl 16
    orr x2, x2, x26, lsl 30
    orr x2, x2, x27, lsl 22
    ldr x4, [x23, a64_enc.AO_B]
    orr x2, x2, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_B]
    orr x2, x2, x4
    b .te_ok
.c5_go:
    cmp x27, 3
    b.ne .c5_sz_ok
    cbz x26, .te_unsup          // .1d is illegal
.c5_sz_ok:
    str x8, [sp, -16]!
    ldr x0, [x24, a64_enc.AO_E]
    bl expr.eval
    ldr x8, [sp], 16
    cbz x3, .te_fail
    orr x0, x0, x1
    cbnz x0, .te_unsup
    ubfx x4, x8, 8, 1           // u
    and x5, x8, 0x1f            // op5
    lsl x2, x26, 30
    orr x2, x2, x4, lsl 29
    orr x2, x2, 0x0e << 24
    orr x2, x2, x27, lsl 22
    orr x2, x2, 0x10 << 17
    orr x2, x2, x5, lsl 12
    orr x2, x2, 2 << 10
    ldr x6, [x23, a64_enc.AO_B]
    orr x2, x2, x6, lsl 5
    ldr x6, [x22, a64_enc.AO_B]
    orr x2, x2, x6
    b .te_ok

    // C6: vector shift by immediate (t_vsh + vector fixed-point scvtf/ucvtf/fcvtzs/fcvtzu)
.chk_c6:
    mov x0, x20
    adr x1, t_vsh
    bl lookup_tbl
    cbz x0, .chk_c6_fix
    mov x8, x1                  // (is_left<<12)|(u<<8)|op5
    b .c6_go
.chk_c6_fix:
    ldr x6, [x22, a64_enc.AO_C]
    cmp x6, a64_enc.ARR_4H
    b.eq .c6_fix_ok
    cmp x6, a64_enc.ARR_8H
    b.eq .c6_fix_ok
    cmp x6, a64_enc.ARR_2S
    b.eq .c6_fix_ok
    cmp x6, a64_enc.ARR_4S
    b.eq .c6_fix_ok
    cmp x6, a64_enc.ARR_2D
    b.ne .te_unsup
.c6_fix_ok:
    mov x0, x20
    adr x1, m_scvtf
    bl sys.streq
    mov x8, (0<<12)|(0<<8)|0x1c
    cbnz x0, .c6_go
    mov x0, x20
    adr x1, m_ucvtf
    bl sys.streq
    mov x8, (0<<12)|(1<<8)|0x1c
    cbnz x0, .c6_go
    mov x0, x20
    adr x1, m_fcvtzs
    bl sys.streq
    mov x8, (0<<12)|(0<<8)|0x1f
    cbnz x0, .c6_go
    mov x0, x20
    adr x1, m_fcvtzu
    bl sys.streq
    mov x8, (0<<12)|(1<<8)|0x1f
    cbz x0, .te_unsup
.c6_go:
    cmp x27, 3
    b.ne .c6_sz_ok
    cbz x26, .te_unsup          // .1d is illegal
.c6_sz_ok:
    str x8, [sp, -16]!
    ldr x0, [x24, a64_enc.AO_E]
    bl expr.eval
    ldr x8, [sp], 16
    cbz x3, .te_fail
    mov x9, 8
    lsl x9, x9, x27             // ebits = 8 << sz
    tbz x8, 12, .c6_right
    cmp x0, 0
    b.lt .te_unsup
    cmp x0, x9
    b.ge .te_unsup
    add x10, x9, x0             // imm7 = ebits + sh
    b .c6_emit
.c6_right:
    cmp x0, 1
    b.lt .te_unsup
    cmp x0, x9
    b.gt .te_unsup
    lsl x10, x9, 1
    sub x10, x10, x0            // imm7 = 2*ebits - sh
.c6_emit:
    ubfx x4, x8, 8, 1           // u
    and x5, x8, 0x1f            // op5
    lsl x2, x26, 30
    orr x2, x2, x4, lsl 29
    orr x2, x2, 0x0f << 24
    orr x2, x2, x10, lsl 16
    orr x2, x2, x5, lsl 11
    orr x2, x2, 1 << 10
    ldr x6, [x23, a64_enc.AO_B]
    orr x2, x2, x6, lsl 5
    ldr x6, [x22, a64_enc.AO_B]
    orr x2, x2, x6
    b .te_ok

    // B8b: Scalar FP compare-zero, scalar shifts (same & narrowing), and fixed-point conversions
.chk_b8_sfp0:
    // Scalar FP compare-zero: fcmeq/fcmge/fcmgt/fcmle/fcmlt h/s/d, h/s/d, #0.0
    ldr x5, [x22, a64_enc.AO_A]
    ldr x6, [x23, a64_enc.AO_A]
    cmp x5, x6
    b.ne .te_unsup
    mov x0, x5
    bl fp_ftype
    cmp x0, 0
    b.lt .te_unsup
    mov x0, x20
    adr x1, m_fcmgt
    bl sys.streq
    mov x8, (0<<8)|0x0c
    cbnz x0, .b8_sfp0_go
    mov x0, x20
    adr x1, m_fcmge
    bl sys.streq
    mov x8, (1<<8)|0x0c
    cbnz x0, .b8_sfp0_go
    mov x0, x20
    adr x1, m_fcmeq
    bl sys.streq
    mov x8, (0<<8)|0x0d
    cbnz x0, .b8_sfp0_go
    mov x0, x20
    adr x1, m_fcmle
    bl sys.streq
    mov x8, (1<<8)|0x0d
    cbnz x0, .b8_sfp0_go
    mov x0, x20
    adr x1, m_fcmlt
    bl sys.streq
    mov x8, (0<<8)|0x0e
    cbz x0, .te_unsup
.b8_sfp0_go:
    ldr x4, [x24, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_FIMM
    b.ne .b8_sfp0_int
    ldr x7, [x24, a64_enc.AO_A]
    cbnz x7, .te_unsup
    b .b8_sfp0_emit
.b8_sfp0_int:
    str x8, [sp, -16]!
    ldr x0, [x24, a64_enc.AO_E]
    bl expr.eval
    ldr x8, [sp], 16
    cbz x3, .te_fail
    orr x0, x0, x1
    cbnz x0, .te_unsup
.b8_sfp0_emit:
    ubfx x4, x8, 8, 1
    and x5, x8, 0x1f
    ldr x6, [x22, a64_enc.AO_A]
    cmp x6, a64_enc.RCLS_H
    b.eq .b8_sfp0_h
    cmp x6, a64_enc.RCLS_D
    cset x7, eq
    orr x7, x7, 2               // sz_hi=1, sz_lo=(d)
    movz x2, 0x0800
    movk x2, 0x5e20, lsl 16
    orr x2, x2, x4, lsl 29
    orr x2, x2, x7, lsl 22
    orr x2, x2, x5, lsl 12
    ldr x6, [x23, a64_enc.AO_B]
    orr x2, x2, x6, lsl 5
    ldr x6, [x22, a64_enc.AO_B]
    orr x2, x2, x6
    b .te_ok
.b8_sfp0_h:
    movz x2, 0x0800
    movk x2, 0x5ef8, lsl 16
    orr x2, x2, x4, lsl 29
    orr x2, x2, x5, lsl 12
    ldr x6, [x23, a64_enc.AO_B]
    orr x2, x2, x6, lsl 5
    ldr x6, [x22, a64_enc.AO_B]
    orr x2, x2, x6
    b .te_ok

.chk_b8_fix:
    // Also handle scalar AdvSIMD cm* d, d, #0, scalar shifts (b/h/s/d & narrowing), and scalar fcm* #0
    ldr x5, [x22, a64_enc.AO_A]
    ldr x6, [x23, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_B
    b.lt .b8f_try
    cmp x5, a64_enc.RCLS_D
    b.gt .b8f_try
    cmp x6, a64_enc.RCLS_B
    b.lt .b8f_try
    cmp x6, a64_enc.RCLS_D
    b.gt .b8f_try
    cmp x5, x6
    b.ne .b8f_snar
    // Same-size B/H/S/D: check sqshl/uqshl/sqshlu first (all 4 sizes)
    sub x27, x5, a64_enc.RCLS_B // sz (0..3)
    mov x0, x20
    adr x1, m_sqshl
    bl sys.streq
    mov x8, (1<<12)|(0<<8)|0x0e
    cbnz x0, .b8f_ssh_sz
    mov x0, x20
    adr x1, m_uqshl
    bl sys.streq
    mov x8, (1<<12)|(1<<8)|0x0e
    cbnz x0, .b8f_ssh_sz
    mov x0, x20
    adr x1, m_sqshlu
    bl sys.streq
    mov x8, (1<<12)|(1<<8)|0x0c
    cbnz x0, .b8f_ssh_sz
    // If D (sz==3): check cm* #0 and all t_vsh shifts
    cmp x27, 3
    b.ne .b8f_try_sfp0
    mov x0, x20
    adr x1, m_cmgt
    bl sys.streq
    mov x8, 0x08
    cbnz x0, .b8f_scm0
    mov x0, x20
    adr x1, m_cmge
    bl sys.streq
    mov x8, (1<<8)|0x08
    cbnz x0, .b8f_scm0
    mov x0, x20
    adr x1, m_cmeq
    bl sys.streq
    mov x8, 0x09
    cbnz x0, .b8f_scm0
    mov x0, x20
    adr x1, m_cmle
    bl sys.streq
    mov x8, (1<<8)|0x09
    cbnz x0, .b8f_scm0
    mov x0, x20
    adr x1, m_cmlt
    bl sys.streq
    mov x8, 0x0a
    cbnz x0, .b8f_scm0
    mov x0, x20
    adr x1, t_vsh
    bl lookup_tbl
    cbz x0, .b8f_try_sfp0
    mov x8, x1
.b8f_ssh_sz:
    str x8, [sp, -16]!
    ldr x0, [x24, a64_enc.AO_E]
    bl expr.eval
    ldr x8, [sp], 16
    cbz x3, .te_fail
    cbnz x1, .te_unsup
    mov x10, 8
    lsl x10, x10, x27           // ebits = 8 << sz
    tbz x8, 12, .b8f_sshr
    cmp x0, x10
    b.hs .te_unsup
    add x9, x0, x10             // imm7 = ebits + sh
    b .b8f_ssh_e
.b8f_sshr:
    cmp x0, 1
    b.lt .te_unsup
    cmp x0, x10
    b.gt .te_unsup
    lsl x9, x10, 1
    sub x9, x9, x0              // imm7 = 2*ebits - sh
.b8f_ssh_e:
    ubfx x4, x8, 8, 1
    and x5, x8, 0x1f
    movz x2, 0x0400
    movk x2, 0x5f00, lsl 16
    orr x2, x2, x4, lsl 29
    orr x2, x2, x9, lsl 16
    orr x2, x2, x5, lsl 11
    ldr x6, [x23, a64_enc.AO_B]
    orr x2, x2, x6, lsl 5
    ldr x6, [x22, a64_enc.AO_B]
    orr x2, x2, x6
    b .te_ok
.b8f_snar:
    // Scalar narrowing shifts: dst = b/h/s (sz=0..2), src = dst + 1
    add x4, x5, 1
    cmp x6, x4
    b.ne .b8f_try
    sub x27, x5, a64_enc.RCLS_B // sz (0..2)
    mov x0, x20
    adr x1, m_sqshrun
    bl sys.streq
    mov x8, (1<<8)|0x10
    cbnz x0, .b8f_ssh_sz
    mov x0, x20
    adr x1, m_sqrshrun
    bl sys.streq
    mov x8, (1<<8)|0x11
    cbnz x0, .b8f_ssh_sz
    mov x0, x20
    adr x1, m_sqshrn
    bl sys.streq
    mov x8, (0<<8)|0x12
    cbnz x0, .b8f_ssh_sz
    mov x0, x20
    adr x1, m_sqrshrn
    bl sys.streq
    mov x8, (0<<8)|0x13
    cbnz x0, .b8f_ssh_sz
    mov x0, x20
    adr x1, m_uqshrn
    bl sys.streq
    mov x8, (1<<8)|0x12
    cbnz x0, .b8f_ssh_sz
    mov x0, x20
    adr x1, m_uqrshrn
    bl sys.streq
    mov x8, (1<<8)|0x13
    cbnz x0, .b8f_ssh_sz
    b .b8f_try
.b8f_try_sfp0:
    // Also allow scalar fcm* s/d, s/d, #0 (integer 0)
    mov x0, x20
    adr x1, m_fcmeq
    bl sys.streq
    cbnz x0, .chk_b8_sfp0
    mov x0, x20
    adr x1, m_fcmge
    bl sys.streq
    cbnz x0, .chk_b8_sfp0
    mov x0, x20
    adr x1, m_fcmgt
    bl sys.streq
    cbnz x0, .chk_b8_sfp0
    mov x0, x20
    adr x1, m_fcmle
    bl sys.streq
    cbnz x0, .chk_b8_sfp0
    mov x0, x20
    adr x1, m_fcmlt
    bl sys.streq
    cbnz x0, .chk_b8_sfp0
    b .b8f_try
.b8f_scm0:
    str x8, [sp, -16]!
    ldr x0, [x24, a64_enc.AO_E]
    bl expr.eval
    ldr x8, [sp], 16
    cbz x3, .te_fail
    orr x0, x0, x1
    cbnz x0, .te_unsup
    ubfx x4, x8, 8, 1
    and x5, x8, 0x1f
    movz x2, 0x0800
    movk x2, 0x5ee0, lsl 16
    orr x2, x2, x4, lsl 29
    orr x2, x2, x5, lsl 12
    ldr x6, [x23, a64_enc.AO_B]
    orr x2, x2, x6, lsl 5
    ldr x6, [x22, a64_enc.AO_B]
    orr x2, x2, x6
    b .te_ok
.b8f_try:
    mov x26, 0                  // 0=scvtf, 1=ucvtf, 2=fcvtzs, 3=fcvtzu
    mov x0, x20
    adr x1, m_scvtf
    bl sys.streq
    cbnz x0, .b8f_go
    mov x26, 1
    mov x0, x20
    adr x1, m_ucvtf
    bl sys.streq
    cbnz x0, .b8f_go
    mov x26, 2
    mov x0, x20
    adr x1, m_fcvtzs
    bl sys.streq
    cbnz x0, .b8f_go
    mov x26, 3
    mov x0, x20
    adr x1, m_fcvtzu
    bl sys.streq
    cbz x0, .te_unsup
.b8f_go:
    ldr x0, [x24, a64_enc.AO_E]
    bl expr.eval
    cbz x3, .te_fail
    cbnz x1, .te_unsup
    mov x27, x0                 // fbits
    ldr x5, [x22, a64_enc.AO_A] // o0.cls
    ldr x6, [x23, a64_enc.AO_A] // o1.cls
    // Check if scalar SIMD-reg form (both H, both S, or both D)
    cmp x5, x6
    b.ne .b8f_gp
    mov x0, x5
    bl fp_ftype
    cmp x0, 0
    b.lt .te_unsup
    mov x8, 16
    cmp x5, a64_enc.RCLS_H
    b.eq .b8f_simd_go
    mov x8, 32
    cmp x5, a64_enc.RCLS_S
    b.eq .b8f_simd_go
    mov x8, 64
.b8f_simd_go:
    cmp x27, 1
    b.lt .te_unsup
    cmp x27, x8
    b.gt .te_unsup
    lsl x9, x8, 1
    sub x9, x9, x27             // imm7 = 2*maxb - fbits
    and x10, x26, 1             // U
    mov x11, 0x1c               // op5: 0x1c for i2f, 0x1f for f2i
    mov x12, 0x1f
    cmp x26, 2
    csel x11, x12, x11, ge
    movz x2, 0x0400
    movk x2, 0x5f00, lsl 16
    orr x2, x2, x10, lsl 29
    orr x2, x2, x9, lsl 16
    orr x2, x2, x11, lsl 11
    ldr x4, [x23, a64_enc.AO_B]
    orr x2, x2, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_B]
    orr x2, x2, x4
    b .te_ok
.b8f_gp:
    cmp x26, 2
    b.ge .b8f_gp_f2i
    // scvtf/ucvtf h/s/d, w/x, #fbits
    mov x0, x5
    bl fp_ftype
    cmp x0, 0
    b.lt .te_unsup
    mov x9, x0                  // ftype
    mov x0, x6
    bl a64_enc.is_zr_gp
    cbz x0, .te_unsup
    cmp x6, a64_enc.RCLS_X
    cset x8, eq                 // sf
    add x10, x26, 2             // (rmode=0, opc=2|3)
    b .b8f_gp_emit
.b8f_gp_f2i:
    // fcvtzs/fcvtzu w/x, h/s/d, #fbits
    mov x0, x5
    bl a64_enc.is_zr_gp
    cbz x0, .te_unsup
    mov x0, x6
    bl fp_ftype
    cmp x0, 0
    b.lt .te_unsup
    mov x9, x0                  // ftype
    cmp x5, a64_enc.RCLS_X
    cset x8, eq                 // sf
    and x10, x26, 1
    orr x10, x10, 0x18          // rmode=3, opc=0|1
.b8f_gp_emit:
    mov x11, 32
    mov x12, 64
    cmp x8, 0
    csel x11, x12, x11, ne      // maxb = sf ? 64 : 32
    cmp x27, 1
    b.lt .te_unsup
    cmp x27, x11
    b.gt .te_unsup
    mov x12, 64
    sub x12, x12, x27           // scale = 64 - fbits
    movz x2, 0x1e00, lsl 16
    orr x2, x2, x8, lsl 31
    orr x2, x2, x9, lsl 22
    orr x2, x2, x10, lsl 16
    orr x2, x2, x12, lsl 10
    ldr x4, [x23, a64_enc.AO_B]
    orr x2, x2, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_B]
    orr x2, x2, x4
    b .te_ok

    // C9. tbl / tbx vD.8b/16b, {vN.16b, ...}, vM.8b/16b
.chk_c9:
    mov x26, 0                  // op: 0=tbl, 1=tbx
    mov x0, x20
    adr x1, m_tbl
    bl sys.streq
    cbnz x0, .c9_chk
    mov x26, 1
    mov x0, x20
    adr x1, m_tbx
    bl sys.streq
    cbz x0, .te_unsup
.c9_chk:
    ldr x4, [x22, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .te_unsup
    ldr x4, [x23, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_VLIST
    b.ne .te_unsup
    ldr x4, [x24, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .te_unsup
    ldr x5, [x22, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_V
    b.ne .te_unsup
    ldr x5, [x24, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_V
    b.ne .te_unsup
    ldr x6, [x22, a64_enc.AO_C]
    ldr x7, [x24, a64_enc.AO_C]
    cmp x6, x7
    b.ne .te_unsup
    ldr x8, [x23, a64_enc.AO_C]
    cmp x8, a64_enc.ARR_16B
    b.ne .te_unsup
    cmp x6, a64_enc.ARR_8B
    b.eq .c9_go
    cmp x6, a64_enc.ARR_16B
    b.ne .te_unsup
.c9_go:
    cmp x6, a64_enc.ARR_16B
    cset x9, eq                 // Q
    ldr x10, [x23, a64_enc.AO_B]
    sub x10, x10, 1             // len = count - 1
    lsl x2, x9, 30
    orr x2, x2, 0x0e << 24
    ldr x4, [x24, a64_enc.AO_B]
    orr x2, x2, x4, lsl 16
    orr x2, x2, x10, lsl 13
    orr x2, x2, x26, lsl 12     // op (0=tbl, 1=tbx)
    ldr x4, [x23, a64_enc.AO_A]
    orr x2, x2, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_B]
    orr x2, x2, x4
    b .te_ok

    // C8. 4-operand vector: ext, eor3, bcax, xar, fcadd, fcmla (vector & indexed)
.chk_c8:
    cmp x21, 4
    b.ne .te_unsup
    ldr x4, [x22, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .te_unsup
    ldr x4, [x23, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .te_unsup
    ldr x4, [x24, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .te_unsup
    ldr x5, [x22, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_V
    b.ne .te_unsup
    ldr x5, [x23, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_V
    b.ne .te_unsup
    ldr x5, [x24, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_V
    b.ne .te_unsup
    ldr x4, [x25, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.eq .c8_eor3_bcax
    cmp x4, a64_enc.AOP_IMM
    b.ne .te_unsup
    // Check fcmla indexed (o2 has lane)
    ldr x6, [x24, a64_enc.AO_D]
    cbnz x6, .c8_fcmla_el
    ldr x6, [x22, a64_enc.AO_C]
    ldr x7, [x23, a64_enc.AO_C]
    cmp x6, x7
    b.ne .te_unsup
    ldr x7, [x24, a64_enc.AO_C]
    cmp x6, x7
    b.ne .te_unsup
    // xar vD.2d, vN.2d, vM.2d, #imm6
    mov x0, x20
    adr x1, m_xar
    bl sys.streq
    cbz x0, .c8_chk_fc
    ldr x6, [x22, a64_enc.AO_C]
    cmp x6, a64_enc.ARR_2D
    b.ne .te_unsup
    ldr x0, [x25, a64_enc.AO_E]
    bl expr.eval
    cbz x3, .te_fail
    cbnz x1, .te_unsup
    cmp x0, 63
    b.hi .te_unsup
    movz x2, 0xce80, lsl 16
    ldr x4, [x24, a64_enc.AO_B]
    orr x2, x2, x4, lsl 16
    orr x2, x2, x0, lsl 10
    ldr x4, [x23, a64_enc.AO_B]
    orr x2, x2, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_B]
    orr x2, x2, x4
    b .te_ok
.c8_chk_fc:
    // fcadd (#90/#270) / fcmla (#0/#90/#180/#270) on 4h/8h/2s/4s/2d
    mov x26, 0                  // 0=fcadd, 1=fcmla
    mov x0, x20
    adr x1, m_fcadd
    bl sys.streq
    cbnz x0, .c8_fc_go
    mov x26, 1
    mov x0, x20
    adr x1, m_fcmla
    bl sys.streq
    cbz x0, .c8_chk_ext
.c8_fc_go:
    ldr x0, [x22, a64_enc.AO_C]
    bl vec_arr_info
    cbz x0, .te_unsup
    cbz x2, .te_unsup           // .8b/.16b illegal
    cmp x2, 3
    b.ne .c8_fc_ok
    cbz x1, .te_unsup           // .1d illegal
.c8_fc_ok:
    stp x1, x2, [sp, -16]!      // Q, sz
    ldr x0, [x25, a64_enc.AO_E]
    bl expr.eval
    ldp x8, x9, [sp], 16        // Q, sz
    cbz x3, .te_fail
    cbnz x1, .te_unsup
    cbnz x26, .c8_fcmla_v
    // fcadd: 90->0, 270->1
    mov x10, 0
    cmp x0, 90
    b.eq .c8_fcadd_e
    mov x10, 1
    cmp x0, 270
    b.ne .te_unsup
.c8_fcadd_e:
    movz x2, 0xe400
    movk x2, 0x2e00, lsl 16
    orr x2, x2, x8, lsl 30
    orr x2, x2, x9, lsl 22
    ldr x4, [x24, a64_enc.AO_B]
    orr x2, x2, x4, lsl 16
    orr x2, x2, x10, lsl 12
    ldr x4, [x23, a64_enc.AO_B]
    orr x2, x2, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_B]
    orr x2, x2, x4
    b .te_ok
.c8_fcmla_v:
    // fcmla: 0->0, 90->1, 180->2, 270->3
    mov x10, 0
    cmp x0, 0
    b.eq .c8_fcmla_ve
    mov x10, 1
    cmp x0, 90
    b.eq .c8_fcmla_ve
    mov x10, 2
    cmp x0, 180
    b.eq .c8_fcmla_ve
    mov x10, 3
    cmp x0, 270
    b.ne .te_unsup
.c8_fcmla_ve:
    movz x2, 0xc400
    movk x2, 0x2e00, lsl 16
    orr x2, x2, x8, lsl 30
    orr x2, x2, x9, lsl 22
    ldr x4, [x24, a64_enc.AO_B]
    orr x2, x2, x4, lsl 16
    orr x2, x2, x10, lsl 11
    ldr x4, [x23, a64_enc.AO_B]
    orr x2, x2, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_B]
    orr x2, x2, x4
    b .te_ok

.c8_fcmla_el:
    // fcmla vD.4h/8h/4s, vN.arr, vM.h/s[idx], #0/#90/#180/#270
    mov x0, x20
    adr x1, m_fcmla
    bl sys.streq
    cbz x0, .te_unsup
    ldr x6, [x22, a64_enc.AO_C]
    ldr x7, [x23, a64_enc.AO_C]
    cmp x6, x7
    b.ne .te_unsup
    ldr x0, [x25, a64_enc.AO_E]
    bl expr.eval
    cbz x3, .te_fail
    cbnz x1, .te_unsup
    mov x10, 0
    cbz x0, .c8_fcel_r
    mov x10, 1
    cmp x0, 90
    b.eq .c8_fcel_r
    mov x10, 2
    cmp x0, 180
    b.eq .c8_fcel_r
    mov x10, 3
    cmp x0, 270
    b.ne .te_unsup
.c8_fcel_r:
    ldr x6, [x22, a64_enc.AO_C]
    ldr x7, [x24, a64_enc.AO_E] // lane_sz
    ldr x8, [x24, a64_enc.AO_F] // idx
    ldr x9, [x24, a64_enc.AO_B] // rm
    cmp x6, a64_enc.ARR_4S
    b.eq .c8_fcel_s
    cmp x7, 1
    b.ne .te_unsup
    cmp x6, a64_enc.ARR_4H
    b.eq .c8_fcel_4h
    cmp x6, a64_enc.ARR_8H
    b.ne .te_unsup
    cmp x8, 3
    b.hi .te_unsup              // idx in 0..3 for .8h
    mov x11, 1                  // Q = 1
    b .c8_fcel_h
.c8_fcel_4h:
    cmp x8, 1
    b.hi .te_unsup              // idx in 0..1 for .4h
    mov x11, 0                  // Q = 0
.c8_fcel_h:
    mov x12, 1                  // sz = 1
    and x13, x8, 1              // L = idx[0]
    ubfx x14, x9, 4, 1          // M = rm[4] (v0..v31)
    ubfx x15, x8, 1, 1          // H = idx[1]
    and x9, x9, 15
    b .c8_fcel_emit
.c8_fcel_s:
    cmp x7, 2
    b.ne .te_unsup
    cmp x8, 1
    b.hi .te_unsup              // idx in 0..1 for .s
    mov x11, 1                  // Q = 1
    mov x12, 2                  // sz = 2
    mov x13, 0                  // L = 0
    ubfx x14, x9, 4, 1          // M = rm[4]
    and x15, x8, 1              // H = idx[0]
    and x9, x9, 15
.c8_fcel_emit:
    movz x2, 0x1000
    movk x2, 0x2f00, lsl 16
    orr x2, x2, x11, lsl 30
    orr x2, x2, x12, lsl 22
    orr x2, x2, x13, lsl 21
    orr x2, x2, x14, lsl 20
    orr x2, x2, x9, lsl 16
    orr x2, x2, x10, lsl 13
    orr x2, x2, x15, lsl 11
    ldr x4, [x23, a64_enc.AO_B]
    orr x2, x2, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_B]
    orr x2, x2, x4
    b .te_ok

.c8_eor3_bcax:
    // eor3 / bcax vD.16b, vN.16b, vM.16b, vA.16b
    ldr x5, [x25, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_V
    b.ne .te_unsup
    ldr x6, [x22, a64_enc.AO_C]
    cmp x6, a64_enc.ARR_16B
    b.ne .te_unsup
    ldr x7, [x23, a64_enc.AO_C]
    cmp x6, x7
    b.ne .te_unsup
    ldr x7, [x24, a64_enc.AO_C]
    cmp x6, x7
    b.ne .te_unsup
    ldr x7, [x25, a64_enc.AO_C]
    cmp x6, x7
    b.ne .te_unsup
    mov x0, x20
    adr x1, m_eor3
    bl sys.streq
    movz x2, 0xce00, lsl 16
    cbnz x0, .c8_eb_emit
    mov x0, x20
    adr x1, m_bcax
    bl sys.streq
    movz x2, 0xce20, lsl 16
    cbz x0, .te_unsup
.c8_eb_emit:
    ldr x4, [x24, a64_enc.AO_B]
    orr x2, x2, x4, lsl 16
    ldr x4, [x25, a64_enc.AO_B]
    orr x2, x2, x4, lsl 10
    ldr x4, [x23, a64_enc.AO_B]
    orr x2, x2, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_B]
    orr x2, x2, x4
    b .te_ok

.c8_chk_ext:
    mov x0, x20
    adr x1, m_ext
    bl sys.streq
    cbz x0, .te_unsup
    ldr x6, [x22, a64_enc.AO_C]
    cmp x6, a64_enc.ARR_8B
    b.eq .c8_go
    cmp x6, a64_enc.ARR_16B
    b.ne .te_unsup
.c8_go:
    cmp x6, a64_enc.ARR_16B
    cset x26, eq                // Q
    ldr x0, [x25, a64_enc.AO_E]
    bl expr.eval
    cbz x3, .te_fail
    cbnz x1, .te_unsup
    mov x4, 7
    mov x5, 15
    cmp x26, 0
    csel x4, x5, x4, ne
    cmp x0, x4
    b.hi .te_unsup
    lsl x2, x26, 30
    movz x5, 0x2e00, lsl 16
    orr x2, x2, x5
    ldr x4, [x24, a64_enc.AO_B]
    orr x2, x2, x4, lsl 16
    orr x2, x2, x0, lsl 11
    ldr x4, [x23, a64_enc.AO_B]
    orr x2, x2, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_B]
    orr x2, x2, x4
    b .te_ok

    // ==== C4 / C7 / C10 / C11 (2-operand NEON) ====
.chk_c4:
    ldr x4, [x22, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .te_unsup
    ldr x5, [x23, a64_enc.AO_KIND]
    cmp x5, a64_enc.AOP_IMM
    b.eq .chk_c11
    cmp x5, a64_enc.AOP_FIMM
    b.eq .chk_c11_fmov
    cmp x5, a64_enc.AOP_REG
    b.ne .te_unsup

    // Check C4: both RCLS_V with arr != 0
    ldr x6, [x22, a64_enc.AO_A]
    ldr x7, [x23, a64_enc.AO_A]
    cmp x6, a64_enc.RCLS_V
    b.ne .chk_c7
    cmp x7, a64_enc.RCLS_V
    b.ne .chk_c10
    ldr x8, [x22, a64_enc.AO_C]
    cbz x8, .chk_c10
    ldr x9, [x23, a64_enc.AO_C]
    cbz x9, .chk_c10
    cmp x8, x9
    b.ne .chk_c4_diff
    mov x0, x8
    bl vec_arr_info
    cbz x0, .te_unsup
    mov x26, x1                 // Q
    mov x27, x2                 // sz

    // Special: rbit (8b/16b -> encoded with sz=1, U=1, op5=0x05)
    cbnz x27, .c4_tbl
    mov x0, x20
    adr x1, m_rbit
    bl sys.streq
    cbz x0, .c4_mvn
    movz x2, 0x5800
    movk x2, 0x2e60, lsl 16
    b .c4_pack
.c4_mvn:
    mov x0, x20
    adr x1, m_not
    bl sys.streq
    cbz x0, .c4_tbl
    movz x2, 0x5800
    movk x2, 0x2e20, lsl 16
    b .c4_pack

.c4_tbl:
    mov x0, x20
    adr x1, t_vi2
    bl lookup_tbl
    cbz x0, .c4_fp
    cmp x27, 3
    b.ne .c4_ti_msk
    cbz x26, .te_unsup          // .1d is illegal
.c4_ti_msk:
    ubfx x4, x1, 16, 4          // sz_mask
    lsr x4, x4, x27
    tbz x4, 0, .te_unsup
    ubfx x4, x1, 8, 1           // U
    and x5, x1, 0x1f            // op5
    movz x2, 0x0800
    movk x2, 0x0e20, lsl 16
    orr x2, x2, x4, lsl 29
    orr x2, x2, x27, lsl 22
    orr x2, x2, x5, lsl 12
.c4_pack:
    orr x2, x2, x26, lsl 30
    ldr x4, [x23, a64_enc.AO_B]
    orr x2, x2, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_B]
    orr x2, x2, x4
    b .te_ok

.chk_c4_diff:
    // Different-arrangement 2-reg misc:
    //   saddlp/uaddlp/sadalp/uadalp, xtn/sqxtn/uqxtn/sqxtun(*2), fcvtn/fcvtl/fcvtxn(*2)
    mov x0, x8
    bl vec_arr_info
    cbz x0, .te_unsup
    mov x26, x1                 // dQ
    mov x27, x2                 // dsz
    ldr x0, [x23, a64_enc.AO_C]
    bl vec_arr_info
    cbz x0, .te_unsup
    mov x14, x1                 // sQ
    mov x15, x2                 // ssz
    stp x14, x15, [sp, -16]!

    // Pairwise long: dQ == sQ, dsz == ssz + 1 (ssz in 0..2)
    cmp x26, x14
    b.ne .c4d_narrow
    add x4, x15, 1
    cmp x27, x4
    b.ne .c4d_narrow
    mov x8, (0<<8)|0x02
    mov x0, x20
    adr x1, m_saddlp
    bl sys.streq
    cbnz x0, .c4d_pl_go
    mov x8, (1<<8)|0x02
    mov x0, x20
    adr x1, m_uaddlp
    bl sys.streq
    cbnz x0, .c4d_pl_go
    mov x8, (0<<8)|0x06
    mov x0, x20
    adr x1, m_sadalp
    bl sys.streq
    cbnz x0, .c4d_pl_go
    mov x8, (1<<8)|0x06
    mov x0, x20
    adr x1, m_uadalp
    bl sys.streq
    cbz x0, .c4d_narrow
.c4d_pl_go:
    ldp x14, x15, [sp], 16
    ubfx x4, x8, 8, 1           // U
    and x5, x8, 0x1f            // op5
    movz x2, 0x0800
    movk x2, 0x0e20, lsl 16
    orr x2, x2, x14, lsl 30
    orr x2, x2, x4, lsl 29
    orr x2, x2, x15, lsl 22
    orr x2, x2, x5, lsl 12
    ldr x4, [x23, a64_enc.AO_B]
    orr x2, x2, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_B]
    orr x2, x2, x4
    b .te_ok

.c4d_narrow:
    ldp x14, x15, [sp]
    // Narrowing: sQ == 1, ssz == dsz + 1 (dsz in 0..2), Q = dQ (0=base, 1=*2)
    cmp x14, 1
    b.ne .c4d_fcvtl
    add x4, x27, 1
    cmp x15, x4
    b.ne .c4d_fcvtl
    // Integer narrowing: xtn/sqxtn/uqxtn/sqxtun (+ *2)
    mov x0, x20
    adr x1, m_xtn
    adr x4, m_xtn2
    cmp x26, 0
    csel x1, x4, x1, ne
    bl sys.streq
    mov x8, (0<<8)|0x12
    cbnz x0, .c4d_nar_go
    mov x0, x20
    adr x1, m_sqxtun
    adr x4, m_sqxtun2
    cmp x26, 0
    csel x1, x4, x1, ne
    bl sys.streq
    mov x8, (1<<8)|0x12
    cbnz x0, .c4d_nar_go
    mov x0, x20
    adr x1, m_sqxtn
    adr x4, m_sqxtn2
    cmp x26, 0
    csel x1, x4, x1, ne
    bl sys.streq
    mov x8, (0<<8)|0x14
    cbnz x0, .c4d_nar_go
    mov x0, x20
    adr x1, m_uqxtn
    adr x4, m_uqxtn2
    cmp x26, 0
    csel x1, x4, x1, ne
    bl sys.streq
    mov x8, (1<<8)|0x14
    cbnz x0, .c4d_nar_go
    // FP narrowing: fcvtn/fcvtn2 (dsz=1->sz=0, dsz=2->sz=1), fcvtxn/fcvtxn2 (dsz=2->sz=1)
    cmp x27, 1
    b.lt .c4d_fcvtl
    mov x0, x20
    adr x1, m_fcvtn
    adr x4, m_fcvtn2
    cmp x26, 0
    csel x1, x4, x1, ne
    bl sys.streq
    cbz x0, .c4d_bfcvtn
    add sp, sp, 16
    sub x27, x27, 1             // sz = 0 (h<-s) or 1 (s<-d)
    mov x8, (0<<8)|0x16
    b .c4d_nar_emit
.c4d_bfcvtn:
    cmp x27, 1
    b.ne .c4d_fcvtxn
    mov x0, x20
    adr x1, m_bfcvtn
    adr x4, m_bfcvtn2
    cmp x26, 0
    csel x1, x4, x1, ne
    bl sys.streq
    cbz x0, .c4d_fcvtxn
    add sp, sp, 16
    movz x2, 0x6800
    movk x2, 0x0ea1, lsl 16
    orr x2, x2, x26, lsl 30
    ldr x4, [x23, a64_enc.AO_B]
    orr x2, x2, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_B]
    orr x2, x2, x4
    b .te_ok
.c4d_fcvtxn:
    cmp x27, 2
    b.ne .c4d_fcvtl
    mov x0, x20
    adr x1, m_fcvtxn
    adr x4, m_fcvtxn2
    cmp x26, 0
    csel x1, x4, x1, ne
    bl sys.streq
    cbz x0, .c4d_fcvtl
    add sp, sp, 16
    mov x27, 1                  // sz = 1
    mov x8, (1<<8)|0x16
    b .c4d_nar_emit
.c4d_nar_go:
    add sp, sp, 16
.c4d_nar_emit:
    ubfx x4, x8, 8, 1
    and x5, x8, 0x1f
    movz x2, 0x0800
    movk x2, 0x0e20, lsl 16
    orr x2, x2, x26, lsl 30
    orr x2, x2, x4, lsl 29
    orr x2, x2, x27, lsl 22
    orr x2, x2, x5, lsl 12
    ldr x4, [x23, a64_enc.AO_B]
    orr x2, x2, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_B]
    orr x2, x2, x4
    b .te_ok

.c4d_fcvtl:
    ldp x14, x15, [sp], 16
    // Widening 2-op: fcvtl/fcvtl2 and sxtl/sxtl2/uxtl/uxtl2 (dQ == 1, dsz == ssz + 1)
    cmp x26, 1
    b.ne .te_unsup
    add x4, x15, 1
    cmp x27, x4
    b.ne .te_unsup
    // Check sxtl/sxtl2/uxtl/uxtl2 (ssz in 0..2)
    mov x0, x20
    adr x1, m_sxtl
    adr x4, m_sxtl2
    cmp x14, 0
    csel x1, x4, x1, ne
    bl sys.streq
    mov x8, 0                   // U=0
    cbnz x0, .c4d_xtl
    mov x0, x20
    adr x1, m_uxtl
    adr x4, m_uxtl2
    cmp x14, 0
    csel x1, x4, x1, ne
    bl sys.streq
    mov x8, 1                   // U=1
    cbnz x0, .c4d_xtl
    cmp x15, 1
    b.lt .te_unsup
    mov x0, x20
    adr x1, m_fcvtl
    adr x4, m_fcvtl2
    cmp x14, 0
    csel x1, x4, x1, ne
    bl sys.streq
    cbz x0, .te_unsup
    sub x15, x15, 1             // sz = 0 (s<-h) or 1 (d<-s)
    movz x2, 0x7800
    movk x2, 0x0e21, lsl 16     // op5=0x17
    orr x2, x2, x14, lsl 30
    orr x2, x2, x15, lsl 22
    ldr x4, [x23, a64_enc.AO_B]
    orr x2, x2, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_B]
    orr x2, x2, x4
    b .te_ok
.c4d_xtl:
    mov x9, 8
    lsl x9, x9, x15             // imm7 = 8 << ssz (sh=0)
    movz x2, 0xa400
    movk x2, 0x0f00, lsl 16     // op5=0x14, bit10=1
    orr x2, x2, x14, lsl 30
    orr x2, x2, x8, lsl 29
    orr x2, x2, x9, lsl 16
    ldr x4, [x23, a64_enc.AO_B]
    orr x2, x2, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_B]
    orr x2, x2, x4
    b .te_ok

    // AES (16b) & SHA1/256/512 2-op (4s / 2d)
.c4_fp:
    ldr x6, [x22, a64_enc.AO_C]
    cmp x6, a64_enc.ARR_16B
    b.ne .c4_chk_sha2op
    mov x0, x20
    adr x1, m_aese
    bl sys.streq
    movz x2, 0x4800
    movk x2, 0x4e28, lsl 16
    cbnz x0, .c4_cr_emit
    mov x0, x20
    adr x1, m_aesd
    bl sys.streq
    movz x2, 0x5800
    movk x2, 0x4e28, lsl 16
    cbnz x0, .c4_cr_emit
    mov x0, x20
    adr x1, m_aesmc
    bl sys.streq
    movz x2, 0x6800
    movk x2, 0x4e28, lsl 16
    cbnz x0, .c4_cr_emit
    mov x0, x20
    adr x1, m_aesimc
    bl sys.streq
    movz x2, 0x7800
    movk x2, 0x4e28, lsl 16
    cbnz x0, .c4_cr_emit
    b .te_unsup
.c4_chk_sha2op:
    cmp x6, a64_enc.ARR_4S
    b.ne .c4_chk_sha512
    mov x0, x20
    adr x1, m_sha1su1
    bl sys.streq
    movz x2, 0x1800
    movk x2, 0x5e28, lsl 16
    cbnz x0, .c4_cr_emit
    mov x0, x20
    adr x1, m_sha256su0
    bl sys.streq
    movz x2, 0x2800
    movk x2, 0x5e28, lsl 16
    cbnz x0, .c4_cr_emit
    b .c4_fp_ok
.c4_chk_sha512:
    cmp x6, a64_enc.ARR_2D
    b.ne .c4_fp_arr
    mov x0, x20
    adr x1, m_sha512su0
    bl sys.streq
    movz x2, 0x8000
    movk x2, 0xcec0, lsl 16
    cbnz x0, .c4_cr_emit
    b .c4_fp_ok
.c4_cr_emit:
    ldr x4, [x23, a64_enc.AO_B]
    orr x2, x2, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_B]
    orr x2, x2, x4
    b .te_ok
.c4_fp_arr:
    cmp x6, a64_enc.ARR_4H
    b.eq .c4_fp_ok
    cmp x6, a64_enc.ARR_8H
    b.eq .c4_fp_ok
    cmp x6, a64_enc.ARR_2S
    b.eq .c4_fp_ok
    b .te_unsup
.c4_fp_ok:
    mov x0, x20
    adr x1, t_vf2
    bl lookup_tbl
    cbz x0, .te_unsup
    ubfx x4, x1, 16, 1          // u
    ubfx x5, x1, 8, 1           // sz_hi
    and x8, x1, 0x1f            // op5
    ldr x6, [x22, a64_enc.AO_C]
    cmp x6, a64_enc.ARR_4H
    b.eq .c4_fp_h
    cmp x6, a64_enc.ARR_8H
    b.eq .c4_fp_h
    cmp x6, a64_enc.ARR_2D
    cset x7, eq                 // sz_lo
    orr x5, x7, x5, lsl 1       // fsz
    lsl x2, x26, 30
    orr x2, x2, x4, lsl 29
    orr x2, x2, 0x0e << 24
    orr x2, x2, x5, lsl 22
    orr x2, x2, 0x10 << 17
    orr x2, x2, x8, lsl 12
    orr x2, x2, 2 << 10
    ldr x9, [x23, a64_enc.AO_B]
    orr x2, x2, x9, lsl 5
    ldr x9, [x22, a64_enc.AO_B]
    orr x2, x2, x9
    b .te_ok
.c4_fp_h:
    // Reject frint32*/frint64* (sz_hi==0 && op5>=0x1e) for FP16
    cbnz x5, .c4_fp_h_ok
    cmp x8, 0x1e
    b.ge .te_unsup
.c4_fp_h_ok:
    movz x2, 0x0800
    movk x2, 0x0e78, lsl 16
    orr x2, x2, x26, lsl 30
    orr x2, x2, x4, lsl 29
    orr x2, x2, x5, lsl 23
    orr x2, x2, x8, lsl 12
    ldr x9, [x23, a64_enc.AO_B]
    orr x2, x2, x9, lsl 5
    ldr x9, [x22, a64_enc.AO_B]
    orr x2, x2, x9
    b .te_ok

    // C7. Across-lanes reductions, scalar dup/mov (element), and scalar pairwise
.chk_c7:
    mov x0, x6
    bl is_fp_scalar
    cbz x0, .chk_c10_mv
    cmp x7, a64_enc.RCLS_V
    b.ne .te_unsup
    // Check scalar dup / mov: dup/mov b/h/s/d, vN.b/h/s/d[idx]
    ldr x4, [x23, a64_enc.AO_D]
    cbz x4, .c7_not_dup
    mov x0, x20
    adr x1, m_dup
    bl sys.streq
    cbnz x0, .c7_sdup
    mov x0, x20
    adr x1, m_mov
    bl sys.streq
    cbz x0, .te_unsup
.c7_sdup:
    ldr x5, [x22, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_D
    b.gt .te_unsup              // only b/h/s/d
    sub x27, x5, a64_enc.RCLS_B // sz (0..3)
    ldr x4, [x23, a64_enc.AO_E] // lane_sz
    cmp x4, x27
    b.ne .te_unsup
    ldr x6, [x23, a64_enc.AO_F] // lane_idx
    add x7, x27, 1
    lsl x6, x6, x7
    mov x8, 1
    lsl x8, x8, x27
    orr x6, x6, x8              // imm5
    movz x2, 0x0400
    movk x2, 0x5e00, lsl 16
    orr x2, x2, x6, lsl 16
    ldr x9, [x23, a64_enc.AO_B]
    orr x2, x2, x9, lsl 5
    ldr x9, [x22, a64_enc.AO_B]
    orr x2, x2, x9
    b .te_ok
.c7_not_dup:
    ldr x8, [x23, a64_enc.AO_C]
    cbz x8, .te_unsup
    // Check scalar pairwise: addp d, v.2d; faddp/fmaxp/fminp/fmaxnmp/fminnmp h/s/d, v.2h/2s/2d
    cmp x8, a64_enc.ARR_2H
    b.eq .c7_chk_sp_h
    cmp x8, a64_enc.ARR_2D
    b.eq .c7_chk_sp
    cmp x8, a64_enc.ARR_2S
    b.ne .c7_acr
.c7_chk_sp:
    ldr x5, [x22, a64_enc.AO_A]
    cmp x8, a64_enc.ARR_2D
    b.eq .c7_sp_d
    cmp x5, a64_enc.RCLS_S
    b.ne .c7_acr
    mov x9, 0                   // sz_lo = 0 (s)
    mov x11, 1                  // U = 1 (FP32/64)
    b .c7_sp_fp
.c7_chk_sp_h:
    ldr x5, [x22, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_H
    b.ne .te_unsup
    mov x9, 0                   // sz_lo = 0
    mov x11, 0                  // U = 0 (FP16)
    b .c7_sp_fp
.c7_sp_d:
    cmp x5, a64_enc.RCLS_D
    b.ne .c7_acr
    mov x0, x20
    adr x1, m_addp
    bl sys.streq
    cbz x0, .c7_sp_d_fp
    movz x2, 0xb800
    movk x2, 0x5ef1, lsl 16
    ldr x4, [x23, a64_enc.AO_B]
    orr x2, x2, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_B]
    orr x2, x2, x4
    b .te_ok
.c7_sp_d_fp:
    mov x9, 1                   // sz_lo = 1 (d)
    mov x11, 1                  // U = 1
.c7_sp_fp:
    stp x9, x11, [sp, -16]!
    mov x0, x20
    adr x1, m_faddp
    bl sys.streq
    mov x10, (0<<8)|0x0d
    cbnz x0, .c7_sp_emit
    mov x0, x20
    adr x1, m_fmaxp
    bl sys.streq
    mov x10, (0<<8)|0x0f
    cbnz x0, .c7_sp_emit
    mov x0, x20
    adr x1, m_fminp
    bl sys.streq
    mov x10, (1<<8)|0x0f
    cbnz x0, .c7_sp_emit
    mov x0, x20
    adr x1, m_fmaxnmp
    bl sys.streq
    mov x10, (0<<8)|0x0c
    cbnz x0, .c7_sp_emit
    mov x0, x20
    adr x1, m_fminnmp
    bl sys.streq
    mov x10, (1<<8)|0x0c
    cbnz x0, .c7_sp_emit
    add sp, sp, 16
    b .c7_acr
.c7_sp_emit:
    ldp x9, x11, [sp], 16
    ubfx x4, x10, 8, 1          // sz_hi
    and x5, x10, 0x1f           // op5
    orr x4, x9, x4, lsl 1       // sz
    movz x2, 0x0800
    movk x2, 0x5e30, lsl 16
    orr x2, x2, x11, lsl 29     // U (0=FP16, 1=FP32/64)
    orr x2, x2, x4, lsl 22
    orr x2, x2, x5, lsl 12
    ldr x6, [x23, a64_enc.AO_B]
    orr x2, x2, x6, lsl 5
    ldr x6, [x22, a64_enc.AO_B]
    orr x2, x2, x6
    b .te_ok
.c7_acr:
    mov x0, x8
    bl vec_arr_info
    cbz x0, .te_unsup
    mov x26, x1                 // Q
    mov x27, x2                 // sz
    cmp x27, 3
    b.eq .te_unsup
    cmp x27, 2
    b.ne .c7_cls
    cbz x26, .te_unsup
.c7_cls:
    ldr x6, [x22, a64_enc.AO_A]
    // Check saddlv / uaddlv (dst = RCLS_H + sz)
    add x4, x27, a64_enc.RCLS_H
    cmp x6, x4
    b.ne .c7_same
    mov x0, x20
    adr x1, m_saddlv
    bl sys.streq
    mov x8, 0x03
    cbnz x0, .c7_go
    mov x0, x20
    adr x1, m_uaddlv
    bl sys.streq
    mov x8, (1<<8)|0x03
    cbnz x0, .c7_go
    b .te_unsup
.c7_same:
    add x4, x27, a64_enc.RCLS_B
    cmp x6, x4
    b.ne .te_unsup
    // Check FP across-lanes (s <- 4s: sz=2, U=1; or h <- 4h/8h: sz=1, U=0)
    cmp x27, 1
    b.lt .c7_int
    cmp x27, 2
    b.gt .c7_int
    cmp x27, 2
    cset x10, eq                // U = (sz==2 ? 1 : 0)
    mov x0, x20
    adr x1, m_fmaxnmv
    bl sys.streq
    mov x8, 0x0c
    mov x9, 0                   // sz_hi=0
    cbnz x0, .c7_fp_go
    mov x0, x20
    adr x1, m_fmaxv
    bl sys.streq
    mov x8, 0x0f
    mov x9, 0
    cbnz x0, .c7_fp_go
    mov x0, x20
    adr x1, m_fminnmv
    bl sys.streq
    mov x8, 0x0c
    mov x9, 1                   // sz_hi=1
    cbnz x0, .c7_fp_go
    mov x0, x20
    adr x1, m_fminv
    bl sys.streq
    mov x8, 0x0f
    mov x9, 1
    cbnz x0, .c7_fp_go
.c7_int:
    // (u<<8) | op5
    mov x0, x20
    adr x1, m_addv
    bl sys.streq
    mov x8, 0x1b
    cbnz x0, .c7_go
    mov x0, x20
    adr x1, m_smaxv
    bl sys.streq
    mov x8, 0x0a
    cbnz x0, .c7_go
    mov x0, x20
    adr x1, m_umaxv
    bl sys.streq
    mov x8, (1<<8)|0x0a
    cbnz x0, .c7_go
    mov x0, x20
    adr x1, m_sminv
    bl sys.streq
    mov x8, 0x1a
    cbnz x0, .c7_go
    mov x0, x20
    adr x1, m_uminv
    bl sys.streq
    mov x8, (1<<8)|0x1a
    cbz x0, .te_unsup
.c7_go:
    ubfx x4, x8, 8, 1
    and x5, x8, 0x1f
    lsl x2, x26, 30
    orr x2, x2, x4, lsl 29
    orr x2, x2, 0x0e << 24
    orr x2, x2, x27, lsl 22
    orr x2, x2, 0x18 << 17
    orr x2, x2, x5, lsl 12
    orr x2, x2, 2 << 10
    ldr x9, [x23, a64_enc.AO_B]
    orr x2, x2, x9, lsl 5
    ldr x9, [x22, a64_enc.AO_B]
    orr x2, x2, x9
    b .te_ok
.c7_fp_go:
    orr x8, x8, x10, lsl 8      // U in bit 8
    lsl x27, x9, 1              // sz = sz_hi << 1
    b .c7_go

    // C10. dup / ins / mov / umov / smov
.chk_c10:
    mov x0, x20
    adr x1, m_dup
    bl sys.streq
    cbnz x0, .c10_dup
    mov x0, x20
    adr x1, m_ins
    bl sys.streq
    cbnz x0, .c10_ins
    mov x0, x20
    adr x1, m_mov
    bl sys.streq
    cbnz x0, .c10_ins
    b .te_unsup

.c10_dup:
    ldr x0, [x22, a64_enc.AO_C]
    bl vec_arr_info
    cbz x0, .te_unsup
    mov x26, x1                 // Q
    mov x27, x2                 // sz
    cmp x27, 3
    b.ne .c10_dup_sz_ok
    cbz x26, .te_unsup          // .1d is illegal for vector dup
.c10_dup_sz_ok:
    ldr x0, [x23, a64_enc.AO_A]
    bl a64_enc.is_zr_gp
    cbz x0, .c10_dup_el
    ldr x4, [x23, a64_enc.AO_A]
    cmp x4, a64_enc.RCLS_X
    cset x5, eq
    cmp x27, 3
    cset x6, eq
    cmp x5, x6
    b.ne .te_unsup
    mov x7, 1
    lsl x7, x7, x27             // imm5 = 1 << sz
    movz x2, 0x0c00
    movk x2, 0x0e00, lsl 16
    orr x2, x2, x26, lsl 30
    orr x2, x2, x7, lsl 16
    ldr x8, [x23, a64_enc.AO_B]
    orr x2, x2, x8, lsl 5
    ldr x8, [x22, a64_enc.AO_B]
    orr x2, x2, x8
    b .te_ok
.c10_dup_el:
    ldr x4, [x23, a64_enc.AO_A]
    cmp x4, a64_enc.RCLS_V
    b.ne .te_unsup
    ldr x4, [x23, a64_enc.AO_D]
    cbz x4, .te_unsup
    ldr x5, [x23, a64_enc.AO_E] // lane_sz
    cmp x5, x27
    b.ne .te_unsup
    ldr x6, [x23, a64_enc.AO_F] // lane_idx
    add x7, x27, 1
    lsl x6, x6, x7
    mov x8, 1
    lsl x8, x8, x27
    orr x6, x6, x8              // imm5
    movz x2, 0x0400
    movk x2, 0x0e00, lsl 16
    orr x2, x2, x26, lsl 30
    orr x2, x2, x6, lsl 16
    ldr x9, [x23, a64_enc.AO_B]
    orr x2, x2, x9, lsl 5
    ldr x9, [x22, a64_enc.AO_B]
    orr x2, x2, x9
    b .te_ok

.c10_ins:
    ldr x4, [x22, a64_enc.AO_D]
    cbz x4, .te_unsup
    ldr x27, [x22, a64_enc.AO_E] // sz
    ldr x6, [x22, a64_enc.AO_F]  // lidx
    add x7, x27, 1
    lsl x6, x6, x7
    mov x8, 1
    lsl x8, x8, x27
    orr x26, x6, x8              // imm5
    ldr x0, [x23, a64_enc.AO_A]
    bl a64_enc.is_zr_gp
    cbz x0, .c10_ins_el
    ldr x4, [x23, a64_enc.AO_A]
    cmp x4, a64_enc.RCLS_X
    cset x5, eq
    cmp x27, 3
    cset x6, eq
    cmp x5, x6
    b.ne .te_unsup
    movz x2, 0x1c00
    movk x2, 0x4e00, lsl 16
    orr x2, x2, x26, lsl 16
    ldr x8, [x23, a64_enc.AO_B]
    orr x2, x2, x8, lsl 5
    ldr x8, [x22, a64_enc.AO_B]
    orr x2, x2, x8
    b .te_ok
.c10_ins_el:
    ldr x4, [x23, a64_enc.AO_A]
    cmp x4, a64_enc.RCLS_V
    b.ne .te_unsup
    ldr x4, [x23, a64_enc.AO_D]
    cbz x4, .te_unsup
    ldr x5, [x23, a64_enc.AO_E]
    cmp x5, x27
    b.ne .te_unsup
    ldr x6, [x23, a64_enc.AO_F]
    lsl x6, x6, x27             // imm4 = src_idx << sz
    movz x2, 0x0400
    movk x2, 0x6e00, lsl 16
    orr x2, x2, x26, lsl 16
    orr x2, x2, x6, lsl 11
    ldr x8, [x23, a64_enc.AO_B]
    orr x2, x2, x8, lsl 5
    ldr x8, [x22, a64_enc.AO_B]
    orr x2, x2, x8
    b .te_ok

.chk_c10_mv:
    // umov / smov / mov Rd, vN.<b|h|s|d>[idx]
    mov x0, x6
    bl a64_enc.is_zr_gp
    cbz x0, .te_unsup
    cmp x7, a64_enc.RCLS_V
    b.ne .te_unsup
    ldr x4, [x23, a64_enc.AO_D]
    cbz x4, .te_unsup
    mov x26, 0                  // is_s: 0=umov, 1=smov, 2=mov
    mov x0, x20
    adr x1, m_umov
    bl sys.streq
    cbnz x0, .c10_mv_go
    mov x26, 2
    mov x0, x20
    adr x1, m_mov
    bl sys.streq
    cbnz x0, .c10_mv_go
    mov x26, 1
    mov x0, x20
    adr x1, m_smov
    bl sys.streq
    cbz x0, .te_unsup
.c10_mv_go:
    ldr x27, [x23, a64_enc.AO_E] // sz
    ldr x6, [x23, a64_enc.AO_F]  // lidx
    add x7, x27, 1
    lsl x6, x6, x7
    mov x8, 1
    lsl x8, x8, x27
    orr x6, x6, x8              // imm5
    ldr x4, [x22, a64_enc.AO_A]
    cmp x4, a64_enc.RCLS_X
    cset x5, eq                 // is64
    cmp x26, 1
    b.eq .c10_smov
    cmp x26, 2
    b.ne .c10_umov
    // mov alias only allows w<-v.s[i] or x<-v.d[i]
    cmp x27, 2
    b.lt .te_unsup
.c10_umov:
    cmp x27, 3
    cset x7, eq
    cmp x5, x7
    b.ne .te_unsup
    movz x2, 0x3c00
    movk x2, 0x0e00, lsl 16
    orr x2, x2, x7, lsl 30
    orr x2, x2, x6, lsl 16
    ldr x8, [x23, a64_enc.AO_B]
    orr x2, x2, x8, lsl 5
    ldr x8, [x22, a64_enc.AO_B]
    orr x2, x2, x8
    b .te_ok
.c10_smov:
    cmp x27, 3
    b.eq .te_unsup
    cbnz x5, .c10_sm_ok
    cmp x27, 2
    b.eq .te_unsup
.c10_sm_ok:
    movz x2, 0x2c00
    movk x2, 0x0e00, lsl 16
    orr x2, x2, x5, lsl 30
    orr x2, x2, x6, lsl 16
    ldr x8, [x23, a64_enc.AO_B]
    orr x2, x2, x8, lsl 5
    ldr x8, [x22, a64_enc.AO_B]
    orr x2, x2, x8
    b .te_ok

    // C11. Modified immediate: movi / mvni / orr / bic (2-op or 3-op with lsl/msl) & fmov vector imm
.chk_c11_mod:
    // 3-op: o0=REG(V), o1=IMM, o2=MOD (lsl/msl)
    ldr x4, [x24, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_MOD
    b.ne .te_unsup
    ldr x4, [x24, a64_enc.AO_A] // mod kind
    ldr x0, [x24, a64_enc.AO_B] // mod shift expr
    cbz x0, .te_unsup
    str x4, [sp, -16]!
    bl expr.eval
    ldr x4, [sp], 16
    cbz x3, .te_fail
    cbnz x1, .te_unsup
    mov x14, x4                 // mod_kind (AMOD_LSL or AMOD_MSL)
    mov x15, x0                 // sh_amt
    b .c11_entry

.chk_c11_fmov:
    // fmov vD.4h/8h/2s/4s/2d, #fimm8
    mov x0, x20
    adr x1, m_fmov
    bl sys.streq
    cbz x0, .te_unsup
    ldr x5, [x22, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_V
    b.ne .te_unsup
    ldr x6, [x22, a64_enc.AO_C]
    cmp x6, a64_enc.ARR_4H
    b.eq .c11_fm_ok
    cmp x6, a64_enc.ARR_8H
    b.eq .c11_fm_ok
    cmp x6, a64_enc.ARR_2S
    b.eq .c11_fm_ok
    cmp x6, a64_enc.ARR_4S
    b.eq .c11_fm_ok
    cmp x6, a64_enc.ARR_2D
    b.ne .te_unsup
.c11_fm_ok:
    ldr x0, [x23, a64_enc.AO_A] // f64 bits
    bl ieee.encode_fp_imm8
    cbz x0, .te_unsup
    ldr x6, [x22, a64_enc.AO_C]
    ubfx x4, x1, 5, 3           // abc
    and x5, x1, 31              // defgh
    cmp x6, a64_enc.ARR_4H
    b.eq .c11_fm_h
    cmp x6, a64_enc.ARR_8H
    b.eq .c11_fm_h
    cmp x6, a64_enc.ARR_2S
    cset x26, ne                // Q = (arr != 2S)
    cmp x6, a64_enc.ARR_2D
    cset x8, eq                 // op = (arr == 2D)
    movz x2, 0xf400
    movk x2, 0x0f00, lsl 16
    orr x2, x2, x26, lsl 30
    orr x2, x2, x8, lsl 29
    orr x2, x2, x4, lsl 16
    orr x2, x2, x5, lsl 5
    ldr x7, [x22, a64_enc.AO_B]
    orr x2, x2, x7
    b .te_ok
.c11_fm_h:
    cmp x6, a64_enc.ARR_8H
    cset x26, eq
    movz x2, 0xfc00
    movk x2, 0x0f00, lsl 16
    orr x2, x2, x26, lsl 30
    orr x2, x2, x4, lsl 16
    orr x2, x2, x5, lsl 5
    ldr x7, [x22, a64_enc.AO_B]
    orr x2, x2, x7
    b .te_ok

.chk_c11:
    mov x14, 0                  // no shift modifier
    mov x15, 0
.c11_entry:
    stp x14, x15, [sp, -16]!
    // Identify mnemonic: x8 = 0(movi), 1(mvni), 2(orr), 3(bic)
    mov x8, 0
    mov x0, x20
    adr x1, m_movi
    bl sys.streq
    cbnz x0, .c11_got_m
    mov x8, 1
    mov x0, x20
    adr x1, m_mvni
    bl sys.streq
    cbnz x0, .c11_got_m
    mov x8, 2
    mov x0, x20
    adr x1, m_orr
    bl sys.streq
    cbnz x0, .c11_got_m
    mov x8, 3
    mov x0, x20
    adr x1, m_bic
    bl sys.streq
    cbnz x0, .c11_got_m
    // Also allow fmov v.arr, #int (e.g. fmov v0.4s, #1)
    add sp, sp, 16
    mov x0, x20
    adr x1, m_fmov
    bl sys.streq
    cbz x0, .te_unsup
    ldr x5, [x22, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_V
    b.ne .te_unsup
    ldr x0, [x23, a64_enc.AO_E]
    bl expr.eval
    cbz x3, .te_fail
    mov x2, 0
    cmp x0, 0
    b.ge .c11_fmi_p
    neg x0, x0
    mov x2, 1
.c11_fmi_p:
    mov x1, 0
    bl ieee.u64_to_fp_bits
    bl ieee.encode_fp_imm8
    cbz x0, .te_unsup
    ldr x6, [x22, a64_enc.AO_C]
    cmp x6, a64_enc.ARR_2S
    b.eq .c11_fmi_ok
    cmp x6, a64_enc.ARR_4S
    b.eq .c11_fmi_ok
    cmp x6, a64_enc.ARR_2D
    b.ne .te_unsup
.c11_fmi_ok:
    cmp x6, a64_enc.ARR_2S
    cset x26, ne
    cmp x6, a64_enc.ARR_2D
    cset x8, eq
    ubfx x4, x1, 5, 3
    and x5, x1, 31
    movz x2, 0xf400
    movk x2, 0x0f00, lsl 16
    orr x2, x2, x26, lsl 30
    orr x2, x2, x8, lsl 29
    orr x2, x2, x4, lsl 16
    orr x2, x2, x5, lsl 5
    ldr x7, [x22, a64_enc.AO_B]
    orr x2, x2, x7
    b .te_ok

.c11_got_m:
    str x8, [sp, -16]!
    ldr x0, [x23, a64_enc.AO_E]
    bl expr.eval
    ldr x8, [sp], 16
    ldp x14, x15, [sp], 16
    cbz x3, .te_fail
    // Check scalar movi dD, #imm64
    ldr x5, [x22, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_D
    b.ne .c11_vec
    cbnz x8, .te_unsup
    cbnz x14, .te_unsup
    mov x26, 0                  // Q=0
    b .c11_64mask
.c11_vec:
    cmp x5, a64_enc.RCLS_V
    b.ne .te_unsup
    stp x0, x1, [sp, -32]!
    stp x8, x14, [sp, 16]
    ldr x0, [x22, a64_enc.AO_C]
    bl vec_arr_info
    mov x26, x1                 // Q
    mov x27, x2                 // sz
    mov x4, x0
    ldp x8, x14, [sp, 16]
    ldp x0, x1, [sp], 32
    cbz x4, .te_unsup
    cmp x27, 3
    b.ne .c11_bhs
    // 64-bit byte-mask movi vD.2d, #imm64
    cbnz x8, .te_unsup
    cbnz x14, .te_unsup
    cbz x26, .te_unsup          // .1d illegal
.c11_64mask:
    // Allow 64-bit unsigned (hi==0) or signed negative (hi==-1 && bit63==1); reject >= 2^64 or < -2^63
    cbz x1, .c11_m64_fit
    cmn x1, 1
    b.ne .te_unsup
    tbz x0, 63, .te_unsup
.c11_m64_fit:
    // Verify each of 8 bytes of x0 is 0x00 or 0xff, pack into 8-bit imm8 in x9
    mov x9, 0
    mov x10, 0
.c11_m64_lp:
    cmp x10, 8
    b.ge .c11_m64_ok
    and x11, x0, 0xff
    cbz x11, .c11_m64_nx
    cmp x11, 0xff
    b.ne .te_unsup
    mov x12, 1
    lsl x12, x12, x10
    orr x9, x9, x12
.c11_m64_nx:
    lsr x0, x0, 8
    add x10, x10, 1
    b .c11_m64_lp
.c11_m64_ok:
    ubfx x4, x9, 5, 3           // abc
    and x5, x9, 31              // defgh
    movz x2, 0xe400
    movk x2, 0x2f00, lsl 16     // op=1, cmode=0xe
    orr x2, x2, x26, lsl 30
    orr x2, x2, x4, lsl 16
    orr x2, x2, x5, lsl 5
    ldr x7, [x22, a64_enc.AO_B]
    orr x2, x2, x7
    b .te_ok

.c11_bhs:
    cbnz x1, .te_unsup
    cmp x0, 255
    b.hi .te_unsup
    ubfx x4, x0, 5, 3           // abc
    and x5, x0, 31              // defgh
    // op bit: 0 for movi/orr, 1 for mvni/bic
    and x9, x8, 1               // op
    cbz x27, .c11_b
    cmp x27, 1
    b.eq .c11_h
    // sz == 2 (2s/4s)
    cbz x14, .c11_s_lsl
    cmp x14, a64_enc.AMOD_LSL
    b.eq .c11_s_lsl
    cmp x14, a64_enc.AMOD_MSL
    b.ne .te_unsup
    // msl only valid for movi (0) / mvni (1)
    cmp x8, 2
    b.ge .te_unsup
    mov x6, 0x0c                // msl #8
    cmp x15, 8
    b.eq .c11_emit
    mov x6, 0x0d                // msl #16
    cmp x15, 16
    b.eq .c11_emit
    b .te_unsup
.c11_s_lsl:
    // lsl #0/#8/#16/#24 -> cmode = (sh/4) | (orr/bic ? 1 : 0)
    tst x15, 7
    b.ne .te_unsup
    cmp x15, 24
    b.hi .te_unsup
    lsr x6, x15, 2              // 0, 2, 4, 6
    lsr x10, x8, 1              // 0 for movi/mvni, 1 for orr/bic
    orr x6, x6, x10
    b .c11_emit
.c11_h:
    // sz == 1 (4h/8h): lsl #0 or #8 only
    cbz x14, .c11_h_lsl
    cmp x14, a64_enc.AMOD_LSL
    b.ne .te_unsup
.c11_h_lsl:
    tst x15, 7
    b.ne .te_unsup
    cmp x15, 8
    b.hi .te_unsup
    lsr x6, x15, 2              // 0 or 2
    add x6, x6, 8               // 8 or 0xa
    lsr x10, x8, 1              // 0 for movi/mvni, 1 for orr/bic
    orr x6, x6, x10
    b .c11_emit
.c11_b:
    // sz == 0 (8b/16b): movi only, no shift modifier (Arm ARM C7.2.193)
    cbnz x8, .te_unsup
    cbnz x14, .te_unsup
.c11_b_ok:
    mov x6, 0x0e
.c11_emit:
    movz x2, 0x0400
    movk x2, 0x0f00, lsl 16
    orr x2, x2, x26, lsl 30
    orr x2, x2, x9, lsl 29
    orr x2, x2, x4, lsl 16
    orr x2, x2, x6, lsl 12
    orr x2, x2, x5, lsl 5
    ldr x7, [x22, a64_enc.AO_B]
    orr x2, x2, x7

.te_ok:
    mov x0, 1
    mov x1, 1
    b .te_ret
.te_unsup:
    ldr x0, [x19, a64_enc.AI_FILE]
    ldr x1, [x19, a64_enc.AI_LINE]
    adr x2, .m_unsup
    bl sys.diag_err
.te_fail:
    mov x0, 1
    mov x1, 0
    mov x2, 0
.te_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 112
    ret
.m_unsup: byte "unknown or unsupported AArch64 FP/NEON instruction/operand form", 0

// ============================================================
// SECTION 3: FP & NEON Disassembler
// ============================================================
align 4
// out_freg(w0=ch('b'|'h'|'s'|'d'|'q'), x1=rnum)
out_freg:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    and x19, x1, 31
    bl sys.out_push_byte
    mov x0, x19
    bl sys.out_dec
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// out_vreg(x0=rnum, x1=Q, x2=sz) -> "v<r>.<arr>"
out_vreg:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    and x19, x0, 31
    and x20, x1, 1
    and x21, x2, 3
    mov w0, 'v'
    bl sys.out_push_byte
    mov x0, x19
    bl sys.out_dec
    mov w0, '.'
    bl sys.out_push_byte
    orr x3, x21, x20, lsl 2
    adr x4, t_arr_names
    ldr x0, [x4, x3, lsl 3]
    bl sys.out_cstr
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// out_vlane(x0=rnum, x1=lsz(0..3), x2=lidx) -> "v<r>.<c>[<idx>]"
out_vlane:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    and x19, x0, 31
    and x20, x1, 3
    mov x21, x2
    mov w0, 'v'
    bl sys.out_push_byte
    mov x0, x19
    bl sys.out_dec
    mov w0, '.'
    bl sys.out_push_byte
    adr x3, .lc_chars
    ldrb w0, [x3, x20]
    bl sys.out_push_byte
    mov w0, '['
    bl sys.out_push_byte
    mov x0, x21
    bl sys.out_dec
    mov w0, ']'
    bl sys.out_push_byte
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret
.lc_chars: byte "bhsd"

align 4
// out_vlist(x0=first, x1=cnt, x2=Q, x3=sz) -> "{v0.16b, ...}"
out_vlist:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    str x23, [sp, 48]
    mov x19, x0                 // first
    mov x20, x1                 // cnt
    mov x21, x2                 // Q
    mov x22, x3                 // sz
    mov w0, '{'
    bl sys.out_push_byte
    mov x23, 0
.ovl_lp:
    cmp x23, x20
    b.ge .ovl_end
    cbz x23, .ovl_reg
    bl a64_dis.out_comma
.ovl_reg:
    add x0, x19, x23
    and x0, x0, 31
    mov x1, x21
    mov x2, x22
    bl out_vreg
    add x23, x23, 1
    b .ovl_lp
.ovl_end:
    mov w0, '}'
    bl sys.out_push_byte
    ldr x23, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// out_v3(x0=mnem, x1=rd, x2=rn, x3=rm, x4=Q, x5=sz)
out_v3:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    str x23, [sp, 48]
    mov x19, x1
    mov x20, x2
    mov x21, x3
    mov x22, x4
    mov x23, x5
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x19
    mov x1, x22
    mov x2, x23
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x20
    mov x1, x22
    mov x2, x23
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x21
    mov x1, x22
    mov x2, x23
    bl out_vreg
    ldr x23, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// out_v2(x0=mnem, x1=rd, x2=rn, x3=Q, x4=sz)
out_v2:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x1
    mov x20, x2
    mov x21, x3
    mov x22, x4
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x19
    mov x1, x21
    mov x2, x22
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x20
    mov x1, x21
    mov x2, x22
    bl out_vreg
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// disasm_fp_simd(w0=word, x1=pc) -> x0=handled(1/0)
disasm_fp_simd:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]

    mov w19, w0                 // word
    mov x20, x1                 // pc
    and x21, x19, 31            // rd
    ubfx x22, x19, 5, 5         // rn
    ubfx x23, x19, 16, 5        // rm
    ubfx x24, x19, 10, 5        // ra

    // 1. FP/SIMD Load literal: (w & 0x3F000000) == 0x1C000000
    movz x4, 0x3f00, lsl 16
    and x5, x19, x4
    movz x6, 0x1c00, lsl 16
    cmp x5, x6
    b.ne .d2
    lsr x25, x19, 30            // opc
    cmp x25, 3
    b.ge .d2
    adr x0, m_ldr
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    adr x4, .sdq_ch
    ldrb w0, [x4, x25]
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    ubfx x0, x19, 5, 19
    mov x1, 19
    bl a64_dis.sign_ext
    add x0, x20, x0, lsl 2
    bl sys.out_hex
    b .d_yes

    // 2. FP/SIMD Pair load/store: (w & 0x3E000000) == 0x2C000000
.d2:
    movz x4, 0x3e00, lsl 16
    and x5, x19, x4
    movz x6, 0x2c00, lsl 16
    cmp x5, x6
    b.ne .d3
    lsr x25, x19, 30            // opc
    cmp x25, 3
    b.ge .d3
    ubfx x26, x19, 23, 2        // mode
    ubfx x27, x19, 22, 1        // is_load
    cbnz x26, .d2_p
    adr x0, m_stnp
    adr x1, m_ldnp
    cmp x27, 0
    csel x0, x1, x0, ne
    b .d2_m
.d2_p:
    adr x0, m_stp
    adr x1, m_ldp
    cmp x27, 0
    csel x0, x1, x0, ne
.d2_m:
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    adr x4, .sdq_ch
    ldrb w27, [x4, x25]         // pfx char
    mov w0, w27
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov w0, w27
    mov x1, x24                 // rt2
    bl out_freg
    bl a64_dis.out_comma
    mov w0, '['
    bl sys.out_push_byte
    mov x0, x22
    mov x1, 1
    mov x2, 1
    bl a64_dis.out_reg
    ubfx x0, x19, 15, 7
    mov x1, 7
    bl a64_dis.sign_ext
    add x4, x25, 2
    lsl x25, x0, x4             // signed off
    cmp x26, 1
    b.eq .d2_post
    cmp x26, 3
    b.eq .d2_emit_off
    cbz x25, .d2_rb
.d2_emit_off:
    bl a64_dis.out_comma
    mov x0, x25
    bl sys.out_dec
.d2_rb:
    mov w0, ']'
    bl sys.out_push_byte
    cmp x26, 3
    b.ne .d_yes
    mov w0, '!'
    bl sys.out_push_byte
    b .d_yes
.d2_post:
    mov w0, ']'
    bl sys.out_push_byte
    bl a64_dis.out_comma
    mov x0, x25
    bl sys.out_dec
    b .d_yes

    // 3. FP/SIMD Single-register Load/Store: (w & 0x3E000000) == 0x3C000000
.d3:
    movz x6, 0x3c00, lsl 16
    cmp x5, x6
    b.ne .d4
    lsr x25, x19, 30            // sz
    ubfx x26, x19, 22, 2        // opc
    cmp x26, 2
    b.lt .d3_ok
    cbnz x25, .d4
    mov x25, 4                  // shift = 4 (q)
.d3_ok:
    and x26, x26, 1             // is_load
    adr x4, .bhsdq_ch
    ldrb w27, [x4, x25]         // pfx char
    tbnz x19, 24, .d3_uoff
    // Reg offset: (w & 0x00200C00) == 0x00200800
    movz x4, 0x0c00
    movk x4, 0x0020, lsl 16
    and x5, x19, x4
    movz x6, 0x0800
    movk x6, 0x0020, lsl 16
    cmp x5, x6
    b.eq .d3_reg
    // Unscaled / pre / post: bit 21 == 0
    tbnz x19, 21, .d4
    ubfx x4, x19, 10, 2         // mode
    cmp x4, 2
    b.eq .d4
    str x4, [sp, -16]!
    cbnz x4, .d3_pp_m
    adr x0, m_stur
    adr x1, m_ldur
    cmp x26, 0
    csel x0, x1, x0, ne
    b .d3_pm_go
.d3_pp_m:
    adr x0, m_str
    adr x1, m_ldr
    cmp x26, 0
    csel x0, x1, x0, ne
.d3_pm_go:
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, w27
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov w0, '['
    bl sys.out_push_byte
    mov x0, x22
    mov x1, 1
    mov x2, 1
    bl a64_dis.out_reg
    ubfx x0, x19, 12, 9
    mov x1, 9
    bl a64_dis.sign_ext
    mov x25, x0
    ldr x4, [sp], 16
    cmp x4, 1
    b.eq .d3_post
    cbz x4, .d3_unsc_off
    bl a64_dis.out_comma
    mov x0, x25
    bl sys.out_dec
    mov w0, ']'
    bl sys.out_push_byte
    mov w0, '!'
    bl sys.out_push_byte
    b .d_yes
.d3_unsc_off:
    cbz x25, .d3_rb
    bl a64_dis.out_comma
    mov x0, x25
    bl sys.out_dec
.d3_rb:
    mov w0, ']'
    bl sys.out_push_byte
    b .d_yes
.d3_post:
    mov w0, ']'
    bl sys.out_push_byte
    bl a64_dis.out_comma
    mov x0, x25
    bl sys.out_dec
    b .d_yes

.d3_uoff:
    adr x0, m_str
    adr x1, m_ldr
    cmp x26, 0
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, w27
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov w0, '['
    bl sys.out_push_byte
    mov x0, x22
    mov x1, 1
    mov x2, 1
    bl a64_dis.out_reg
    ubfx x4, x19, 10, 12
    lsl x4, x4, x25
    cbz x4, .d3_rb
    str x4, [sp, -16]!
    bl a64_dis.out_comma
    ldr x0, [sp], 16
    bl sys.out_hex
    b .d3_rb

.d3_reg:
    // ARMv8 register-offset option ([15:13]) must be 010(uxtw), 011(lsl), 110(sxtw), or 111(sxtx)
    ubfx x4, x19, 13, 3
    and x5, x4, 3
    cmp x5, 2
    b.lo .d4
    adr x0, m_str
    adr x1, m_ldr
    cmp x26, 0
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, w27
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov w0, '['
    bl sys.out_push_byte
    mov x0, x22
    mov x1, 1
    mov x2, 1
    bl a64_dis.out_reg
    bl a64_dis.out_comma
    ubfx x26, x19, 13, 3        // opt
    mov x0, x23
    mov x1, 0
    cmp x26, 3
    b.eq .d3_r64
    cmp x26, 7
    b.ne .d3_rgo
.d3_r64:
    mov x1, 1
.d3_rgo:
    mov x2, 0
    bl a64_dis.out_reg
    ubfx x27, x19, 12, 1        // S
    cmp x26, 3
    b.ne .d3_rext
    cbz x27, .d3_rb
    adr x0, a64_dis.t_s_lsl_sp
    bl sys.out_cstr
    mov x0, x25
    bl sys.out_dec
    b .d3_rb
.d3_rext:
    bl a64_dis.out_comma
    adr x4, a64_dis.t_ext_names
    ldr x0, [x4, x26, lsl 3]
    bl sys.out_cstr
    cbz x27, .d3_rb
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x25
    bl sys.out_dec
    b .d3_rb

    // 4. Structure ld1..4 / st1..4 (multiple): (w & 0xBF200000) == 0x0C000000
.d4:
    movz x4, 0xbf20, lsl 16
    and x5, x19, x4
    movz x6, 0x0c00, lsl 16
    cmp x5, x6
    b.ne .d4_0d
    tbnz x19, 23, .d4_op
    cbnz x23, .d5
.d4_op:
    ubfx x26, x19, 30, 1        // Q
    ubfx x27, x19, 10, 2        // sz
    ubfx x4, x19, 12, 4         // op4
    // Check ld1/st1 (op4 in 7,a,6,2) vs ld2/st2 (8), ld3/st3 (4), ld4/st4 (0)
    mov x25, 1                  // count
    mov x7, 0                   // struct_idx (0=1, 1=2, 2=3, 3=4)
    cmp x4, 0x7
    b.eq .d4_cnt
    mov x25, 2
    cmp x4, 0xa
    b.eq .d4_cnt
    mov x25, 3
    cmp x4, 0x6
    b.eq .d4_cnt
    mov x25, 4
    cmp x4, 0x2
    b.eq .d4_cnt
    mov x25, 2
    mov x7, 1
    cmp x4, 0x8
    b.eq .d4_chk1d
    mov x25, 3
    mov x7, 2
    cmp x4, 0x4
    b.eq .d4_chk1d
    mov x25, 4
    mov x7, 3
    cbnz x4, .d5
.d4_chk1d:
    cmp x27, 3
    b.ne .d4_cnt
    cbz x26, .d5                // .1d is unallocated for ld2..4/st2..4
.d4_cnt:
    adr x4, .d4_st_names
    adr x5, .d4_ld_names
    tst x19, 1 << 22
    csel x4, x5, x4, ne
    ldr x0, [x4, x7, lsl 3]
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, x25
    mov x2, x26
    mov x3, x27
    bl out_vlist
    bl a64_dis.out_comma
    mov w0, '['
    bl sys.out_push_byte
    mov x0, x22
    mov x1, 1
    mov x2, 1
    bl a64_dis.out_reg
    mov w0, ']'
    bl sys.out_push_byte
    tbz x19, 23, .d_yes
    bl a64_dis.out_comma
    cmp x23, 31
    b.ne .d4_preg
    mov x4, 8
    mov x5, 16
    cmp x26, 0
    csel x4, x5, x4, ne
    mul x0, x25, x4
    bl sys.out_dec
    b .d_yes
.d4_preg:
    mov x0, x23
    mov x1, 1
    mov x2, 0
    bl a64_dis.out_reg
    b .d_yes

    // 4b. Structure replicate (ld1r..4r) & single-lane (ld1..4/st1..4): (w & 0xBF000000) == 0x0D000000
.d4_0d:
    movz x4, 0xbf00, lsl 16
    and x5, x19, x4
    movz x6, 0x0d00, lsl 16
    cmp x5, x6
    b.ne .d5
    tbnz x19, 23, .d4_0d_op
    cbnz x23, .d5               // non-post requires rm == 0
.d4_0d_op:
    ubfx x26, x19, 30, 1        // Q
    ubfx x4, x19, 21, 1         // R
    ubfx x5, x19, 13, 1         // op0
    orr x7, x4, x5, lsl 1       // struct_idx (0..3)
    add x25, x7, 1              // nreg (1..4)
    ubfx x8, x19, 14, 2         // op21
    ubfx x9, x19, 12, 1         // S
    ubfx x27, x19, 10, 2        // size
    cmp x8, 3
    b.ne .d4_0d_lane
    // Replicate: ld1r..ld4r (requires L==1 and S==0)
    tbz x19, 22, .d5
    cbnz x9, .d5
    adr x4, .d4_ldr_names
    ldr x0, [x4, x7, lsl 3]
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, x25
    mov x2, x26
    mov x3, x27
    bl out_vlist
    lsl x26, x25, x27           // post-idx imm = nreg << size
    b .d4_0d_mem
.d4_0d_lane:
    // Single-lane: decode lsz(x10) and idx(x11)
    cbz x8, .d4_lb
    cmp x8, 1
    b.eq .d4_lh
    // op21 == 2: size==0 -> .s, size==1 && S==0 -> .d
    cbz x27, .d4_ls
    cmp x27, 1
    b.ne .d5
    cbnz x9, .d5
    mov x10, 3
    mov x11, x26                // idx = Q
    b .d4_l_emit
.d4_lb:
    mov x10, 0
    orr x11, x27, x9, lsl 2
    orr x11, x11, x26, lsl 3    // (Q<<3)|(S<<2)|size
    b .d4_l_emit
.d4_lh:
    tbnz x27, 0, .d5            // size[0] must be 0
    mov x10, 1
    lsr x11, x27, 1
    orr x11, x11, x9, lsl 1
    orr x11, x11, x26, lsl 2    // (Q<<2)|(S<<1)|size[1]
    b .d4_l_emit
.d4_ls:
    mov x10, 2
    orr x11, x9, x26, lsl 1     // (Q<<1)|S
.d4_l_emit:
    stp x10, x11, [sp, -16]!
    adr x4, .d4_st_names
    adr x5, .d4_ld_names
    tst x19, 1 << 22
    csel x4, x5, x4, ne
    ldr x0, [x4, x7, lsl 3]
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, '{'
    bl sys.out_push_byte
    mov x27, 0
.d4_llp:
    cmp x27, x25
    b.ge .d4_lend
    cbz x27, .d4_lreg
    bl a64_dis.out_comma
.d4_lreg:
    mov w0, 'v'
    bl sys.out_push_byte
    add x0, x21, x27
    and x0, x0, 31
    bl sys.out_dec
    mov w0, '.'
    bl sys.out_push_byte
    ldr x10, [sp]
    adr x4, .bhsdq_ch
    ldrb w0, [x4, x10]
    bl sys.out_push_byte
    add x27, x27, 1
    b .d4_llp
.d4_lend:
    mov w0, '}'
    bl sys.out_push_byte
    mov w0, '['
    bl sys.out_push_byte
    ldp x10, x0, [sp], 16
    lsl x26, x25, x10           // post-idx imm = nreg << lsz
    bl sys.out_dec
    mov w0, ']'
    bl sys.out_push_byte
.d4_0d_mem:
    bl a64_dis.out_comma
    mov w0, '['
    bl sys.out_push_byte
    mov x0, x22
    mov x1, 1
    mov x2, 1
    bl a64_dis.out_reg
    mov w0, ']'
    bl sys.out_push_byte
    tbz x19, 23, .d_yes
    bl a64_dis.out_comma
    cmp x23, 31
    b.ne .d4_preg
    mov x0, x26
    bl sys.out_dec
    b .d_yes

    // 5. Scalar FP 3-source FMA: (w & 0xFF000000) == 0x1F000000
.d5:
    movz x4, 0xff00, lsl 16
    and x5, x19, x4
    movz x6, 0x1f00, lsl 16
    cmp x5, x6
    b.ne .d6
    ubfx x25, x19, 22, 2
    cmp x25, 2
    b.eq .d6                    // ftype == 2 unallocated
    adr x4, .sdh_ch
    ldrb w26, [x4, x25]
    ubfx x5, x19, 21, 1
    ubfx x6, x19, 15, 1
    orr x5, x6, x5, lsl 1
    adr x4, .fma_names
    ldr x0, [x4, x5, lsl 3]
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, w26
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov w0, w26
    mov x1, x22
    bl out_freg
    bl a64_dis.out_comma
    mov w0, w26
    mov x1, x23
    bl out_freg
    bl a64_dis.out_comma
    mov w0, w26
    mov x1, x24
    bl out_freg
    b .d_yes

    // 6a. Fixed-point GP conversions: (w & 0x7F200000) == 0x1E000000
.d6:
    movz x4, 0x7f20, lsl 16
    and x5, x19, x4
    movz x6, 0x1e00, lsl 16
    cmp x5, x6
    b.ne .d6_top
    ubfx x25, x19, 22, 2        // ftype (0=s, 1=d, 3=h)
    cmp x25, 2
    b.eq .d7
    adr x4, .sdh_ch
    ldrb w26, [x4, x25]         // 's', 'd', or 'h'
    lsr x27, x19, 31            // sf
    ubfx x7, x19, 10, 6         // scale (0..63; 0 means fbits=64 when sf=1)
    cbnz x27, .d6f_sc_ok
    tbz x7, 5, .d7              // sf=0 requires scale >= 32 (fbits <= 32)
.d6f_sc_ok:
    mov x8, 64
    sub x8, x8, x7              // fbits
    ubfx x9, x19, 16, 5         // (rmode<<3) | opc
    cmp x9, 2
    b.eq .d6f_scvtf
    cmp x9, 3
    b.eq .d6f_ucvtf
    cmp x9, 0x18
    b.eq .d6f_fcvtzs
    cmp x9, 0x19
    b.ne .d7
    adr x0, m_fcvtzu
    b .d6f_f2i
.d6f_fcvtzs:
    adr x0, m_fcvtzs
.d6f_f2i:
    str x8, [sp, -16]!
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, x27
    mov x2, 0
    bl a64_dis.out_reg
    bl a64_dis.out_comma
    mov w0, w26
    mov x1, x22
    bl out_freg
    bl a64_dis.out_comma
    ldr x0, [sp], 16
    bl sys.out_dec
    b .d_yes
.d6f_scvtf:
    adr x0, m_scvtf
    b .d6f_i2f
.d6f_ucvtf:
    adr x0, m_ucvtf
.d6f_i2f:
    str x8, [sp, -16]!
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, w26
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov x0, x22
    mov x1, x27
    mov x2, 0
    bl a64_dis.out_reg
    bl a64_dis.out_comma
    ldr x0, [sp], 16
    bl sys.out_dec
    b .d_yes

    // 6b. Top-half fmov x <-> v.d[1]: (w & 0xFFFEFC00) == 0x9EAE0000
.d6_top:
    movz x4, 0xfc00
    movk x4, 0xfffe, lsl 16
    and x5, x19, x4
    movz x6, 0x9eae, lsl 16
    cmp x5, x6
    b.ne .d6_main
    adr x0, m_fmov
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    tbnz x19, 16, .d6_top_to_v
    mov x0, x21
    mov x1, 1
    mov x2, 0
    bl a64_dis.out_reg
    bl a64_dis.out_comma
    mov x0, x22
    mov x1, 3
    mov x2, 1
    bl out_vlane
    b .d_yes
.d6_top_to_v:
    mov x0, x21
    mov x1, 3
    mov x2, 1
    bl out_vlane
    bl a64_dis.out_comma
    mov x0, x22
    mov x1, 1
    mov x2, 0
    bl a64_dis.out_reg
    b .d_yes

    // 6. Scalar FP 2-src, 1-src, cmp, ccmp, csel, imm8, GP<->FP: (w & 0x7F200000) == 0x1E200000
.d6_main:
    movz x4, 0x7f20, lsl 16
    and x5, x19, x4
    movz x6, 0x1e20, lsl 16
    cmp x5, x6
    b.ne .d7
    ubfx x25, x19, 22, 2        // ftype (0=s, 1=d, 3=h)
    lsr x27, x19, 31            // sf
    cmp x25, 2
    b.eq .d7
    adr x4, .sdh_ch
    ldrb w26, [x4, x25]         // 's', 'd', or 'h'

    cbnz x27, .d6_gp
    // 2-src arithmetic: (w & 0x00200C00) == 0x00200800
    movz x4, 0x0c00
    movk x4, 0x0020, lsl 16
    and x5, x19, x4
    movz x6, 0x0800
    movk x6, 0x0020, lsl 16
    cmp x5, x6
    b.ne .d6_csel
    ubfx x7, x19, 12, 4
    cmp x7, 9
    b.ge .d6_csel
    adr x4, t_sf2_names
    ldr x0, [x4, x7, lsl 3]
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, w26
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov w0, w26
    mov x1, x22
    bl out_freg
    bl a64_dis.out_comma
    mov w0, w26
    mov x1, x23
    bl out_freg
    b .d_yes

.d6_csel:
    movz x6, 0x0c00
    movk x6, 0x0020, lsl 16
    cmp x5, x6
    b.ne .d6_ccmp
    adr x0, m_fcsel
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, w26
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov w0, w26
    mov x1, x22
    bl out_freg
    bl a64_dis.out_comma
    mov w0, w26
    mov x1, x23
    bl out_freg
    bl a64_dis.out_comma
    ubfx x0, x19, 12, 4
    bl a64_dis.out_cond
    b .d_yes

.d6_ccmp:
    movz x6, 0x0400
    movk x6, 0x0020, lsl 16
    cmp x5, x6
    b.ne .d6_cmp
    adr x0, m_fccmp
    adr x1, m_fccmpe
    tst x19, 0x10
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, w26
    mov x1, x22
    bl out_freg
    bl a64_dis.out_comma
    mov w0, w26
    mov x1, x23
    bl out_freg
    bl a64_dis.out_comma
    and x0, x19, 15
    bl sys.out_dec
    bl a64_dis.out_comma
    ubfx x0, x19, 12, 4
    bl a64_dis.out_cond
    b .d_yes

.d6_cmp:
    movz x4, 0xfc07
    movk x4, 0x0020, lsl 16
    and x5, x19, x4
    movz x6, 0x2000
    movk x6, 0x0020, lsl 16
    cmp x5, x6
    b.ne .d6_imm8
    tbnz x19, 3, .d6_cmpz
    adr x0, m_fcmp
    adr x1, m_fcmpe
    tst x19, 0x10
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, w26
    mov x1, x22
    bl out_freg
    bl a64_dis.out_comma
    mov w0, w26
    mov x1, x23
    bl out_freg
    b .d_yes
.d6_cmpz:
    adr x0, m_fcmp
    adr x1, m_fcmpe
    tst x19, 0x10
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, w26
    mov x1, x22
    bl out_freg
    adr x0, .s_cm_z
    bl sys.out_cstr
    b .d_yes

.d6_imm8:
    movz x4, 0x1fe0
    movk x4, 0x0020, lsl 16
    and x5, x19, x4
    movz x6, 0x1000
    movk x6, 0x0020, lsl 16
    cmp x5, x6
    b.ne .d6_1src
    adr x0, m_fmov
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, w26
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    ubfx x0, x19, 13, 8
    bl ieee.out_fp_imm8
    b .d_yes

.d6_1src:
    movz x4, 0x7c00
    movk x4, 0x0020, lsl 16
    and x5, x19, x4
    movz x6, 0x4000
    movk x6, 0x0020, lsl 16
    cmp x5, x6
    b.ne .d6_gp
    ubfx x7, x19, 15, 6         // opc
    // bfcvt hD, sN: ftype == 1 (01), opc == 6
    cmp x25, 1
    b.ne .d6_chk_fcvt
    cmp x7, 6
    b.ne .d6_chk_fcvt
    adr x0, m_bfcvt
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, 'h'
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov w0, 's'
    mov x1, x22
    bl out_freg
    b .d_yes
.d6_chk_fcvt:
    // fcvt: opc in {4, 5, 7} where dst_type = opc & 3 != src_type (x25)
    cmp x7, 4
    b.eq .d6_fcvt
    cmp x7, 5
    b.eq .d6_fcvt
    cmp x7, 7
    b.ne .d6_1m
.d6_fcvt:
    and x8, x7, 3               // dst_type (0=s, 1=d, 3=h)
    cmp x8, x25
    b.eq .d6_gp                 // src == dst is unallocated
    adr x4, .sdh_ch
    ldrb w27, [x4, x8]          // dst char
    adr x0, m_fcvt
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, w27
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov w0, w26
    mov x1, x22
    bl out_freg
    b .d_yes
.d6_1m:
    cmp x7, 19
    b.hi .d6_gp
    // frint32*/frint64* (opc >= 16) are S/D only, not H
    cmp x7, 16
    b.lt .d6_1m_ok
    cmp x25, 3
    b.eq .d6_gp
.d6_1m_ok:
    adr x4, .sf1_names
    ldr x0, [x4, x7, lsl 3]
    cbz x0, .d6_gp
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, w26
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov w0, w26
    mov x1, x22
    bl out_freg
    b .d_yes

.d6_gp:
    movz x4, 0xfc00
    movk x4, 0x0020, lsl 16
    and x5, x19, x4
    movz x6, 0x0020, lsl 16
    cmp x5, x6
    b.ne .d7
    ubfx x7, x19, 19, 2         // rmode
    ubfx x8, x19, 16, 3         // opc
    cbnz x7, .d6_f2i
    cmp x8, 2
    b.eq .d6_scvtf
    cmp x8, 3
    b.eq .d6_ucvtf
    cmp x8, 6
    b.eq .d6_fm_chk
    cmp x8, 7
    b.eq .d6_fm_chk
    b .d6_f2i
.d6_fm_chk:
    // fmov GP<->FP: ftype==3 (H) allows both W and X; ftype==0 (S) requires W; ftype==1 (D) requires X
    cmp x25, 3
    b.eq .d6_fm_ok
    cmp x27, x25
    b.ne .d7
.d6_fm_ok:
    cmp x8, 6
    b.eq .d6_fm_gf
    adr x0, m_fmov
    b .d6_i2f_emit
.d6_scvtf:
    adr x0, m_scvtf
    b .d6_i2f_emit
.d6_ucvtf:
    adr x0, m_ucvtf
.d6_i2f_emit:
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, w26
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov x0, x22
    mov x1, x27
    mov x2, 0
    bl a64_dis.out_reg
    b .d_yes
.d6_f2i:
    ubfx x9, x19, 16, 5         // (rmode<<3) | opc
    // Check fjcvtzs wD, dN: sf==0, ftype==1, (rmode<<3)|opc == 0x1e
    cmp x9, 0x1e
    b.ne .d6_f2i_tbl
    cbnz x27, .d7
    cmp x25, 1
    b.ne .d7
    adr x0, m_fjcvtzs
    b .d6_gf_emit
.d6_f2i_tbl:
    adr x4, t_f2i
.d6_f2i_lp:
    ldr x0, [x4]
    cbz x0, .d7
    ldr x5, [x4, 8]
    cmp x5, x9
    b.eq .d6_gf_emit
    add x4, x4, 16
    b .d6_f2i_lp
.d6_fm_gf:
    adr x0, m_fmov
.d6_gf_emit:
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, x27
    mov x2, 0
    bl a64_dis.out_reg
    bl a64_dis.out_comma
    mov w0, w26
    mov x1, x22
    bl out_freg
    b .d_yes

    // ==== 7. Crypto/SHA3, Scalar SIMD & NEON Vector Instructions ====
.d7:
    // 7c0. SHA3 & SHA512 (0xCE......)
    lsr x4, x19, 24
    cmp x4, 0xce
    b.ne .d7_crypto
    // eor3 / bcax: (w & 0xFFC08000) == 0xCE000000 (bit21: 0=eor3, 1=bcax)
    movz x4, 0x8000
    movk x4, 0xffc0, lsl 16
    and x5, x19, x4
    movz x6, 0xce00, lsl 16
    cmp x5, x6
    b.ne .d7_ce_xar
    adr x0, m_eor3
    adr x1, m_bcax
    tst x19, 1 << 21
    csel x0, x1, x0, ne
    mov x1, x21
    mov x2, x22
    mov x3, x23
    mov x4, 1
    mov x5, 0                   // 16b
    bl out_v3
    bl a64_dis.out_comma
    mov x0, x24                 // ra
    mov x1, 1
    mov x2, 0
    bl out_vreg
    b .d_yes
.d7_ce_xar:
    // xar: (w & 0xFFE00000) == 0xCE800000
    movz x4, 0xffe0, lsl 16
    and x5, x19, x4
    movz x6, 0xce80, lsl 16
    cmp x5, x6
    b.ne .d7_ce_su0
    adr x0, m_xar
    mov x1, x21
    mov x2, x22
    mov x3, x23
    mov x4, 1
    mov x5, 3                   // 2d
    bl out_v3
    bl a64_dis.out_comma
    ubfx x0, x19, 10, 6
    bl sys.out_dec
    b .d_yes
.d7_ce_su0:
    // sha512su0: (w & 0xFFFFFC00) == 0xCEC08000
    mov x4, 0xfffffc00
    and x5, x19, x4
    movz x6, 0x8000
    movk x6, 0xcec0, lsl 16
    cmp x5, x6
    b.ne .d7_ce_60
    adr x0, m_sha512su0
    mov x1, x21
    mov x2, x22
    mov x3, 1
    mov x4, 3                   // 2d
    bl out_v2
    b .d_yes
.d7_ce_60:
    // sha512h/h2/su1 & rax1: (w & 0xFFE0F000) == 0xCE608000
    movz x4, 0xf000
    movk x4, 0xffe0, lsl 16
    and x5, x19, x4
    movz x6, 0x8000
    movk x6, 0xce60, lsl 16
    cmp x5, x6
    b.ne .d_no
    ubfx x7, x19, 10, 2         // 0=sha512h, 1=sha512h2, 2=sha512su1, 3=rax1
    cmp x7, 2
    b.ge .d7_ce_v2d
    adr x0, m_sha512h
    adr x1, m_sha512h2
    cmp x7, 0
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, 'q'
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov w0, 'q'
    mov x1, x22
    bl out_freg
    bl a64_dis.out_comma
    mov x0, x23
    mov x1, 1
    mov x2, 3
    bl out_vreg
    b .d_yes
.d7_ce_v2d:
    adr x0, m_sha512su1
    adr x1, m_rax1
    cmp x7, 2
    csel x0, x1, x0, ne
    mov x1, x21
    mov x2, x22
    mov x3, x23
    mov x4, 1
    mov x5, 3
    bl out_v3
    b .d_yes

    // 7c1. Crypto AES (0x4E284800..7800), SHA1/256 2-op (0x5E280800..2800), SHA1/256 3-op (0x5E000000..6000)
.d7_crypto:
    movz x4, 0xcc00
    movk x4, 0xffff, lsl 16
    and x5, x19, x4
    movz x6, 0x4800
    movk x6, 0x4e28, lsl 16
    cmp x5, x6
    b.ne .d7_cr_sha2
    ubfx x7, x19, 12, 2
    adr x4, .d7_aes_names
    ldr x0, [x4, x7, lsl 3]
    mov x1, x21
    mov x2, x22
    mov x3, 1
    mov x4, 0                   // 16b
    bl out_v2
    b .d_yes
.d7_cr_sha2:
    movz x6, 0x0800
    movk x6, 0x5e28, lsl 16
    cmp x5, x6
    b.ne .d7_cr_sha3
    ubfx x7, x19, 12, 2
    cbnz x7, .d7_cr_su
    adr x0, m_sha1h
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, 's'
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov w0, 's'
    mov x1, x22
    bl out_freg
    b .d_yes
.d7_cr_su:
    cmp x7, 3
    b.eq .d7_sc_copy
    adr x0, m_sha1su1
    adr x1, m_sha256su0
    cmp x7, 1
    csel x0, x1, x0, ne
    mov x1, x21
    mov x2, x22
    mov x3, 1
    mov x4, 2                   // 4s
    bl out_v2
    b .d_yes
.d7_cr_sha3:
    movz x4, 0x8c00
    movk x4, 0xffe0, lsl 16
    and x5, x19, x4
    movz x6, 0x5e00, lsl 16
    cmp x5, x6
    b.ne .d7_sc_copy
    ubfx x7, x19, 12, 3         // 0..6
    cmp x7, 7
    b.eq .d7_sc_copy
    cmp x7, 3
    b.eq .d7_cr_v4s
    cmp x7, 6
    b.eq .d7_cr_v4s
    adr x4, .d7_sha3_names
    ldr x0, [x4, x7, lsl 3]
    str x7, [sp, -16]!
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, 'q'
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    ldr x7, [sp], 16
    mov w0, 's'
    mov w1, 'q'
    cmp x7, 4
    csel w0, w1, w0, ge
    mov x1, x22
    bl out_freg
    bl a64_dis.out_comma
    mov x0, x23
    mov x1, 1
    mov x2, 2                   // 4s
    bl out_vreg
    b .d_yes
.d7_cr_v4s:
    adr x0, m_sha1su0
    adr x1, m_sha256su1
    cmp x7, 3
    csel x0, x1, x0, ne
    mov x1, x21
    mov x2, x22
    mov x3, x23
    mov x4, 1
    mov x5, 2                   // 4s
    bl out_v3
    b .d_yes

    // 7s0. Scalar copy/dup: (w & 0xFFE0FC00) == 0x5E000400
.d7_sc_copy:
    movz x4, 0xfc00
    movk x4, 0xffe0, lsl 16
    and x5, x19, x4
    movz x6, 0x0400
    movk x6, 0x5e00, lsl 16
    cmp x5, x6
    b.ne .d7_s3
    ubfx x7, x19, 16, 5         // imm5
    cbz x7, .d7_s3
    mov x8, 0
.d7_sc_ctz:
    cmp x8, 4
    b.ge .d7_s3
    lsr x9, x7, x8
    tbnz x9, 0, .d7_sc_got
    add x8, x8, 1
    b .d7_sc_ctz
.d7_sc_got:
    add x9, x8, 1
    lsr x9, x7, x9              // lidx
    stp x8, x9, [sp, -16]!
    adr x0, m_mov
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    ldr x8, [sp]
    adr x4, .bhsdq_ch
    ldrb w0, [x4, x8]
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    ldp x1, x2, [sp], 16
    mov x0, x22
    bl out_vlane
    b .d_yes

    // 7s0b. Scalar 3-same (int t_si3, FP t_sf3, FP16 3-same, RDM):
.d7_s3:
    // Scalar RDM sqrdmlah/sqrdmlsh: (w & 0xFF20F400) == 0x7E008400
    movz x4, 0xf400
    movk x4, 0xff20, lsl 16
    and x5, x19, x4
    movz x6, 0x8400
    movk x6, 0x7e00, lsl 16
    cmp x5, x6
    b.ne .d7_s3_fp16
    ubfx x9, x19, 22, 2         // sz (1=h or 2=s)
    cmp x9, 1
    b.lt .d7_s3_fp16
    cmp x9, 2
    b.gt .d7_s3_fp16
    adr x0, m_sqrdmlah
    adr x1, m_sqrdmlsh
    tst x19, 1 << 11
    csel x0, x1, x0, ne
    adr x4, .bhsdq_ch
    ldrb w26, [x4, x9]
    b .d7_s3_emit

.d7_s3_fp16:
    // Scalar FP16 3-same: (w & 0xDF60C400) == 0x5E400400
    movz x4, 0xc400
    movk x4, 0xdf60, lsl 16
    and x5, x19, x4
    movz x6, 0x0400
    movk x6, 0x5e40, lsl 16
    cmp x5, x6
    b.ne .d7_s3_main
    ubfx x7, x19, 11, 3         // op3 -> op5 = 0x18 | op3
    orr x7, x7, 0x18
    ubfx x8, x19, 29, 1         // U
    ubfx x12, x19, 23, 1        // sz_hi
    adr x4, t_sf3
.d7_s3h_lp:
    ldr x0, [x4]
    cbz x0, .d7_s3_main
    ldr x10, [x4, 8]
    and x11, x10, 0x1f
    cmp x11, x7
    b.ne .d7_s3h_nx
    ubfx x11, x10, 16, 1
    cmp x11, x8
    b.ne .d7_s3h_nx
    ubfx x11, x10, 8, 1
    cmp x11, x12
    b.eq .d7_s3h_hit
.d7_s3h_nx:
    add x4, x4, 16
    b .d7_s3h_lp
.d7_s3h_hit:
    mov w26, 'h'
    b .d7_s3_emit

.d7_s3_main:
    movz x4, 0x0400
    movk x4, 0xdf20, lsl 16
    and x5, x19, x4
    movz x6, 0x0400
    movk x6, 0x5e20, lsl 16
    cmp x5, x6
    b.ne .d7_s3d
    ubfx x7, x19, 11, 5         // op5
    ubfx x8, x19, 29, 1         // U
    ubfx x9, x19, 22, 2         // sz
    adr x4, t_si3
.d7_s3_lp:
    ldr x0, [x4]
    cbz x0, .d7_s3_fp
    ldr x10, [x4, 8]
    and x11, x10, 0x1f
    cmp x11, x7
    b.ne .d7_s3_nx
    ubfx x11, x10, 8, 1
    cmp x11, x8
    b.eq .d7_s3_ihit
.d7_s3_nx:
    add x4, x4, 16
    b .d7_s3_lp
.d7_s3_ihit:
    ubfx x11, x10, 16, 4        // sz_mask
    lsr x11, x11, x9
    tbz x11, 0, .d7_s3_fp
    adr x4, .bhsdq_ch
    ldrb w26, [x4, x9]
    b .d7_s3_emit
.d7_s3_fp:
    ubfx x12, x9, 1, 1          // sz_hi
    and x13, x9, 1              // sz_lo (0=s, 1=d)
    adr x4, t_sf3
.d7_s3_flp:
    ldr x0, [x4]
    cbz x0, .d7_s3d
    ldr x10, [x4, 8]
    and x11, x10, 0x1f
    cmp x11, x7
    b.ne .d7_s3_fnx
    ubfx x11, x10, 16, 1
    cmp x11, x8
    b.ne .d7_s3_fnx
    ubfx x11, x10, 8, 1
    cmp x11, x12
    b.eq .d7_s3_fhit
.d7_s3_fnx:
    add x4, x4, 16
    b .d7_s3_flp
.d7_s3_fhit:
    adr x4, .sdq_ch
    ldrb w26, [x4, x13]
.d7_s3_emit:
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, w26
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov w0, w26
    mov x1, x22
    bl out_freg
    bl a64_dis.out_comma
    mov w0, w26
    mov x1, x23
    bl out_freg
    b .d_yes

    // 7s0b2. Scalar 3-different: (w & 0xDF200C00) == 0x5E200000 (sqdmlal/sqdmlsl/sqdmull)
.d7_s3d:
    movz x4, 0x0c00
    movk x4, 0xdf20, lsl 16
    and x5, x19, x4
    movz x6, 0x5e20, lsl 16
    cmp x5, x6
    b.ne .d7_sp
    tbnz x19, 29, .d7_sp        // U must be 0
    ubfx x9, x19, 22, 2         // sz (1 or 2)
    cmp x9, 1
    b.lt .d7_sp
    cmp x9, 2
    b.gt .d7_sp
    ubfx x7, x19, 12, 4         // op4
    adr x0, m_sqdmlal
    cmp x7, 0x9
    b.eq .d7_s3d_e
    adr x0, m_sqdmlsl
    cmp x7, 0xb
    b.eq .d7_s3d_e
    adr x0, m_sqdmull
    cmp x7, 0xd
    b.ne .d7_sp
.d7_s3d_e:
    adr x4, .bhsdq_ch
    add x5, x9, 1
    ldrb w26, [x4, x5]          // dst char ('s' or 'd')
    ldrb w27, [x4, x9]          // src char ('h' or 's')
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, w26
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov w0, w27
    mov x1, x22
    bl out_freg
    bl a64_dis.out_comma
    mov w0, w27
    mov x1, x23
    bl out_freg
    b .d_yes

    // 7s0c. Scalar pairwise: (w & 0xDF3E0C00) == 0x5E300800
.d7_sp:
    movz x4, 0x0c00
    movk x4, 0xdf3e, lsl 16
    and x5, x19, x4
    movz x6, 0x0800
    movk x6, 0x5e30, lsl 16
    cmp x5, x6
    b.ne .d7_s2
    ubfx x7, x19, 29, 1         // U
    ubfx x8, x19, 22, 2         // sz
    ubfx x9, x19, 12, 5         // op5
    cbnz x7, .d7_sp_fp
    // U == 0: either addp d, v.2d (sz==3, op5==0x1b) OR scalar FP16 pairwise h, v.2h (sz_lo==0, op5 in {0x0c,0x0d,0x0f})
    cmp x8, 3
    b.ne .d7_sp_fp16
    cmp x9, 0x1b
    b.ne .d7_s2
    adr x0, m_addp
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, 'd'
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov x0, x22
    mov x1, 1
    mov x2, 3
    bl out_vreg
    b .d_yes
.d7_sp_fp16:
    tbnz x8, 0, .d7_s2          // sz_lo must be 0
    ubfx x10, x8, 1, 1          // sz_hi
    cmp x9, 0x0d
    b.eq .d7_sph_add
    cmp x9, 0x0f
    b.eq .d7_sph_mm
    cmp x9, 0x0c
    b.ne .d7_s2
    adr x0, m_fmaxnmp
    adr x1, m_fminnmp
    cmp x10, 0
    csel x0, x1, x0, ne
    b .d7_sph_emit
.d7_sph_add:
    cbnz x10, .d7_s2
    adr x0, m_faddp
    b .d7_sph_emit
.d7_sph_mm:
    adr x0, m_fmaxp
    adr x1, m_fminp
    cmp x10, 0
    csel x0, x1, x0, ne
.d7_sph_emit:
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, 'h'
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov w0, 'v'
    bl sys.out_push_byte
    mov x0, x22
    bl sys.out_dec
    mov w0, '.'
    bl sys.out_push_byte
    adr x0, s_2h
    bl sys.out_cstr
    b .d_yes
.d7_sp_fp:
    ubfx x10, x8, 1, 1          // sz_hi
    and x11, x8, 1              // sz_lo (0=s/2s, 1=d/2d)
    cmp x9, 0x0d
    b.eq .d7_sp_faddp
    cmp x9, 0x0f
    b.eq .d7_sp_fmm
    cmp x9, 0x0c
    b.ne .d7_s2
    adr x0, m_fmaxnmp
    adr x1, m_fminnmp
    cmp x10, 0
    csel x0, x1, x0, ne
    b .d7_sp_fp_e
.d7_sp_faddp:
    cbnz x10, .d7_s2
    adr x0, m_faddp
    b .d7_sp_fp_e
.d7_sp_fmm:
    adr x0, m_fmaxp
    adr x1, m_fminp
    cmp x10, 0
    csel x0, x1, x0, ne
.d7_sp_fp_e:
    str x11, [sp, -16]!
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    ldr x11, [sp]
    adr x4, .sdq_ch
    ldrb w0, [x4, x11]
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    ldr x11, [sp], 16
    mov x0, x22
    mov x1, x11                 // Q = 0 (2s) or 1 (2d)
    add x2, x11, 2              // sz = 2 (2s) or 3 (2d)
    bl out_vreg
    b .d_yes

    // 7s1. Scalar SIMD-reg 2-reg misc (incl. scalar FP16 0x5E780800):
.d7_s2:
    // Scalar FP16 2-reg misc: (w & 0xDF7E0C00) == 0x5E780800
    movz x4, 0x0c00
    movk x4, 0xdf7e, lsl 16
    and x5, x19, x4
    movz x6, 0x0800
    movk x6, 0x5e78, lsl 16
    cmp x5, x6
    b.ne .d7_s2_main
    ubfx x7, x19, 29, 1         // U
    ubfx x8, x19, 23, 1         // sz_hi
    ubfx x10, x19, 12, 5        // op5
    // Scalar FP16 compare-zero (sz_hi==1, op5 in 0x0c..0x0e)
    cbz x8, .d7_s2h_tbl
    cmp x10, 0x0c
    b.eq .d7_s2h_fc
    cmp x10, 0x0d
    b.eq .d7_s2h_fd
    cmp x10, 0x0e
    b.ne .d7_s2h_tbl
    cbnz x7, .d7_s2h_tbl
    adr x0, m_fcmlt
    b .d7_s2h_fcz
.d7_s2h_fc:
    adr x0, m_fcmgt
    adr x1, m_fcmge
    cmp x7, 0
    csel x0, x1, x0, ne
    b .d7_s2h_fcz
.d7_s2h_fd:
    adr x0, m_fcmeq
    adr x1, m_fcmle
    cmp x7, 0
    csel x0, x1, x0, ne
.d7_s2h_fcz:
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, 'h'
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov w0, 'h'
    mov x1, x22
    bl out_freg
    adr x0, .s_cm_z
    bl sys.out_cstr
    b .d_yes
.d7_s2h_tbl:
    adr x4, t_scvt
.d7_s2h_lp:
    ldr x0, [x4]
    cbz x0, .d7_s2_main
    ldr x11, [x4, 8]
    and x12, x11, 0x1f
    cmp x12, x10
    b.ne .d7_s2h_nx
    ubfx x12, x11, 16, 1
    cmp x12, x7
    b.ne .d7_s2h_nx
    ubfx x12, x11, 8, 1
    cmp x12, x8
    b.eq .d7_s2h_hit
.d7_s2h_nx:
    add x4, x4, 16
    b .d7_s2h_lp
.d7_s2h_hit:
    mov w26, 'h'
    mov w27, 'h'
    b .d7_s2_pair

.d7_s2_main:
    movz x4, 0x0c00
    movk x4, 0xdf3e, lsl 16
    and x5, x19, x4
    movz x6, 0x0800
    movk x6, 0x5e20, lsl 16
    cmp x5, x6
    b.ne .d7_sfix
    ubfx x7, x19, 29, 1         // U
    ubfx x8, x19, 23, 1         // sz_hi
    ubfx x9, x19, 22, 1         // sz_lo (0=s, 1=d)
    ubfx x10, x19, 12, 5        // op5
    ubfx x11, x19, 22, 2        // full sz (0..3)

    // Same-size B/H/S/D: sqabs/sqneg (0x07), suqadd/usqadd (0x03)
    cmp x10, 0x07
    b.eq .d7_s2_sqan
    cmp x10, 0x03
    b.eq .d7_s2_suqa
    // Narrowing B<-H / H<-S / S<-D (sz in 0..2): sqxtun(U=1,0x12), sqxtn(U=0,0x14), uqxtn(U=1,0x14)
    cmp x11, 3
    b.ge .d7_s2_d
    cmp x10, 0x12
    b.eq .d7_s2_sqxtun
    cmp x10, 0x14
    b.eq .d7_s2_sqxtn
    // fcvtxn s, d (U=1, sz=1, op5=0x16)
    cmp x10, 0x16
    b.ne .d7_s2_d
    cbz x7, .d7_s2_d
    cmp x11, 1
    b.ne .d7_s2_d
    adr x0, m_fcvtxn
    mov w26, 's'
    mov w27, 'd'
    b .d7_s2_pair
.d7_s2_sqan:
    adr x0, m_sqabs
    adr x1, m_sqneg
    cmp x7, 0
    csel x0, x1, x0, ne
    adr x4, .bhsdq_ch
    ldrb w26, [x4, x11]
    mov w27, w26
    b .d7_s2_pair
.d7_s2_suqa:
    adr x0, m_suqadd
    adr x1, m_usqadd
    cmp x7, 0
    csel x0, x1, x0, ne
    adr x4, .bhsdq_ch
    ldrb w26, [x4, x11]
    mov w27, w26
    b .d7_s2_pair
.d7_s2_sqxtun:
    cbz x7, .d7_s2_d
    adr x0, m_sqxtun
    b .d7_s2_nar
.d7_s2_sqxtn:
    adr x0, m_sqxtn
    adr x1, m_uqxtn
    cmp x7, 0
    csel x0, x1, x0, ne
.d7_s2_nar:
    adr x4, .bhsdq_ch
    ldrb w26, [x4, x11]
    add x5, x11, 1
    ldrb w27, [x4, x5]
.d7_s2_pair:
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, w26
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov w0, w27
    mov x1, x22
    bl out_freg
    b .d_yes

.d7_s2_d:
    // Scalar FP compare-zero (sz_hi==1, op5 in 0x0c..0x0e)
    cbz x8, .d7_scvt_go
    cmp x10, 0x0c
    b.eq .d7_s2_fc0c
    cmp x10, 0x0d
    b.eq .d7_s2_fc0d
    cmp x10, 0x0e
    b.eq .d7_s2_fc0e
    // Scalar abs/neg/cm* #0 (sz == 3, i.e. sz_hi==1 && sz_lo==1)
    cbz x9, .d7_scvt_go
    cmp x10, 0x0b
    b.ne .d7_s2_cm0
    adr x0, m_abs
    adr x1, m_neg
    cmp x7, 0
    csel x0, x1, x0, ne
    mov w26, 'd'
    mov w27, 'd'
    b .d7_s2_pair
.d7_s2_fc0c:
    adr x0, m_fcmgt
    adr x1, m_fcmge
    cmp x7, 0
    csel x0, x1, x0, ne
    b .d7_s2_fc0e2
.d7_s2_fc0d:
    adr x0, m_fcmeq
    adr x1, m_fcmle
    cmp x7, 0
    csel x0, x1, x0, ne
    b .d7_s2_fc0e2
.d7_s2_fc0e:
    cbnz x7, .d7_scvt_go
    adr x0, m_fcmlt
.d7_s2_fc0e2:
    adr x4, .sdq_ch
    ldrb w26, [x4, x9]
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, w26
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov w0, w26
    mov x1, x22
    bl out_freg
    adr x0, .s_cm_z
    bl sys.out_cstr
    b .d_yes
.d7_s2_cm0:
    cmp x10, 0x08
    b.eq .d7_s2_c8
    cmp x10, 0x09
    b.eq .d7_s2_c9
    cmp x10, 0x0a
    b.ne .d7_scvt_go
    cbnz x7, .d7_scvt_go
    adr x0, m_cmlt
    b .d7_s2_dd0
.d7_s2_c8:
    adr x0, m_cmgt
    adr x1, m_cmge
    cmp x7, 0
    csel x0, x1, x0, ne
    b .d7_s2_dd0
.d7_s2_c9:
    adr x0, m_cmeq
    adr x1, m_cmle
    cmp x7, 0
    csel x0, x1, x0, ne
.d7_s2_dd0:
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, 'd'
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov w0, 'd'
    mov x1, x22
    bl out_freg
    adr x0, .s_cm_0
    bl sys.out_cstr
    b .d_yes
.d7_scvt_go:
    adr x4, t_scvt
.d7_scvt_lp:
    ldr x0, [x4]
    cbz x0, .d7_sfix
    ldr x11, [x4, 8]
    and x12, x11, 0x1f
    cmp x12, x10
    b.ne .d7_scvt_nx
    ubfx x12, x11, 16, 1
    cmp x12, x7
    b.ne .d7_scvt_nx
    ubfx x12, x11, 8, 1
    cmp x12, x8
    b.eq .d7_scvt_hit
.d7_scvt_nx:
    add x4, x4, 16
    b .d7_scvt_lp
.d7_scvt_hit:
    adr x4, .sdq_ch
    ldrb w26, [x4, x9]
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, w26
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov w0, w26
    mov x1, x22
    bl out_freg
    b .d_yes

    // 7s2. Scalar SIMD-reg shift-by-imm & fixed-point: (w & 0xDF800400) == 0x5F000400
.d7_sfix:
    movz x4, 0x0400
    movk x4, 0xdf80, lsl 16
    and x5, x19, x4
    movz x6, 0x0400
    movk x6, 0x5f00, lsl 16
    cmp x5, x6
    b.ne .d7_sel
    ubfx x7, x19, 19, 4         // immh
    cbz x7, .d7_sel
    ubfx x8, x19, 16, 7         // imm7
    ubfx x9, x19, 11, 5         // op5
    ubfx x10, x19, 29, 1        // U
    // Determine sz (0..3) and ebits (8<<sz) from immh
    mov x12, 3
    cmp x7, 8
    b.ge .d7_sf_sz
    mov x12, 2
    cmp x7, 4
    b.ge .d7_sf_sz
    mov x12, 1
    cmp x7, 2
    b.ge .d7_sf_sz
    mov x12, 0
.d7_sf_sz:
    mov x13, 8
    lsl x13, x13, x12           // ebits

    // Fixed-point scvtf/ucvtf (0x1c) & fcvtzs/fcvtzu (0x1f): requires sz >= 2
    cmp x9, 0x1c
    b.eq .d7_sf_i2f
    cmp x9, 0x1f
    b.eq .d7_sf_f2i

    // Narrowing scalar shifts (sz in 0..2): sqshrun(U=1,0x10), sqrshrun(U=1,0x11), sqshrn(U=0,0x12), sqrshrn(U=0,0x13), uqshrn(U=1,0x12), uqrshrn(U=1,0x13)
    cmp x9, 0x10
    b.lt .d7_sf_same
    cmp x9, 0x13
    b.gt .d7_sel
    cmp x12, 3
    b.ge .d7_sel
    cmp x9, 0x12
    b.ge .d7_sf_n12
    cbz x10, .d7_sel
    adr x0, m_sqshrun
    adr x1, m_sqrshrun
    cmp x9, 0x10
    csel x0, x1, x0, ne
    b .d7_sf_nar_e
.d7_sf_n12:
    cbnz x10, .d7_sf_nuq
    adr x0, m_sqshrn
    adr x1, m_sqrshrn
    cmp x9, 0x12
    csel x0, x1, x0, ne
    b .d7_sf_nar_e
.d7_sf_nuq:
    adr x0, m_uqshrn
    adr x1, m_uqrshrn
    cmp x9, 0x12
    csel x0, x1, x0, ne
.d7_sf_nar_e:
    adr x4, .bhsdq_ch
    ldrb w26, [x4, x12]
    add x5, x12, 1
    ldrb w27, [x4, x5]
    lsl x11, x13, 1
    sub x11, x11, x8            // sh = 2*ebits - imm7
    b .d7_sf_emit_pair

.d7_sf_same:
    // sqshl(U=0,0x0e), uqshl(U=1,0x0e), sqshlu(U=1,0x0c) allow all sz 0..3; other t_vsh require sz == 3 (d)
    cmp x9, 0x0e
    b.eq .d7_sf_sqshl
    cmp x9, 0x0c
    b.eq .d7_sf_sqshlu
    cmp x12, 3
    b.ne .d7_sel
    adr x4, t_vsh
.d7_sf_vlp:
    ldr x0, [x4]
    cbz x0, .d7_sel
    ldr x5, [x4, 8]
    and x6, x5, 0x1f
    cmp x6, x9
    b.ne .d7_sf_vnx
    ubfx x6, x5, 8, 1
    cmp x6, x10
    b.eq .d7_sf_vhit
.d7_sf_vnx:
    add x4, x4, 16
    b .d7_sf_vlp
.d7_sf_vhit:
    mov w26, 'd'
    mov w27, 'd'
    tbz x5, 12, .d7_sf_rsh
    sub x11, x8, x13            // left shift
    b .d7_sf_emit_pair
.d7_sf_rsh:
    lsl x11, x13, 1
    sub x11, x11, x8
    b .d7_sf_emit_pair
.d7_sf_sqshlu:
    cbz x10, .d7_sel
    adr x0, m_sqshlu
    b .d7_sf_sqe
.d7_sf_sqshl:
    adr x0, m_sqshl
    adr x1, m_uqshl
    cmp x10, 0
    csel x0, x1, x0, ne
.d7_sf_sqe:
    adr x4, .bhsdq_ch
    ldrb w26, [x4, x12]
    mov w27, w26
    sub x11, x8, x13
    b .d7_sf_emit_pair

.d7_sf_f2i:
    cmp x12, 1
    b.lt .d7_sel
    adr x0, m_fcvtzs
    adr x1, m_fcvtzu
    cmp x10, 0
    csel x0, x1, x0, ne
    b .d7_sf_go
.d7_sf_i2f:
    cmp x12, 1
    b.lt .d7_sel
    adr x0, m_scvtf
    adr x1, m_ucvtf
    cmp x10, 0
    csel x0, x1, x0, ne
.d7_sf_go:
    adr x4, .bhsdq_ch
    ldrb w26, [x4, x12]
    mov w27, w26
    lsl x11, x13, 1
    sub x11, x11, x8            // fbits = 2*ebits - imm7
.d7_sf_emit_pair:
    str x11, [sp, -16]!
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, w26
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov w0, w27
    mov x1, x22
    bl out_freg
    bl a64_dis.out_comma
    ldr x0, [sp], 16
    bl sys.out_dec
    b .d_yes

    // 7s3. Scalar by element (FP & Int, same-size & long): (w & 0xDF000400) == 0x5F000000
.d7_sel:
    movz x4, 0x0400
    movk x4, 0xdf00, lsl 16
    and x5, x19, x4
    movz x6, 0x5f00, lsl 16
    cmp x5, x6
    b.ne .d7_vec
    ubfx x9, x19, 22, 2         // sz (0=FP16, 1=h int, 2=s, 3=d)
    ubfx x7, x19, 12, 4         // op4
    ubfx x8, x19, 29, 1         // U
    // Check FP (sz in {0, 2, 3})
    cmp x9, 1
    b.eq .d7_sel_int
    cbnz x8, .d7_sel_u1
    adr x0, m_fmla
    cmp x7, 1
    b.eq .d7_sel_fp
    adr x0, m_fmls
    cmp x7, 5
    b.eq .d7_sel_fp
    adr x0, m_fmul
    cmp x7, 9
    b.eq .d7_sel_fp
    b .d7_sel_int
.d7_sel_u1:
    cmp x7, 9
    b.ne .d7_sel_int
    adr x0, m_fmulx
.d7_sel_fp:
    cbz x9, .d7_sel_fp16
    cmp x9, 3
    b.ne .d7_sel_same
    tbnz x19, 21, .d7_vec       // sz=3 with L=1 unallocated
    b .d7_sel_same
.d7_sel_fp16:
    mov x9, 1                   // lane_sz = 1 (.h), reg = 'h'
    b .d7_sel_same
.d7_sel_int:
    cbz x9, .d7_vec             // sz == 0 not valid for int indexed
    cmp x9, 3
    b.ge .d7_vec                // only sz=1(.h) or sz=2(.s)
    cbnz x8, .d7_sel_rdm
    adr x0, m_sqdmulh
    cmp x7, 0xc
    b.eq .d7_sel_same
    adr x0, m_sqrdmulh
    cmp x7, 0xd
    b.eq .d7_sel_same
    adr x0, m_sqdmlal
    cmp x7, 0x3
    b.eq .d7_sel_long
    adr x0, m_sqdmlsl
    cmp x7, 0x7
    b.eq .d7_sel_long
    adr x0, m_sqdmull
    cmp x7, 0xb
    b.ne .d7_vec
    b .d7_sel_long
.d7_sel_rdm:
    adr x0, m_sqrdmlah
    cmp x7, 0xd
    b.eq .d7_sel_same
    adr x0, m_sqrdmlsh
    cmp x7, 0xf
    b.eq .d7_sel_same
    b .d7_vec
.d7_sel_long:
    adr x4, .bhsdq_ch
    add x5, x9, 1
    ldrb w26, [x4, x5]          // dst char ('s' or 'd')
    ldrb w27, [x4, x9]          // src char ('h' or 's')
    b .d7_sel_emit
.d7_sel_same:
    adr x4, .bhsdq_ch
    ldrb w26, [x4, x9]
    mov w27, w26
.d7_sel_emit:
    str x9, [sp, -16]!
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, w26
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov w0, w27
    mov x1, x22
    bl out_freg
    bl a64_dis.out_comma
    ldr x9, [sp], 16
    ubfx x4, x19, 20, 1         // M
    ubfx x5, x19, 16, 4         // rm4
    ubfx x6, x19, 21, 1         // L
    ubfx x7, x19, 11, 1         // H
    cmp x9, 1
    b.eq .d7_sel_lh
    orr x0, x5, x4, lsl 4       // vrm
    orr x2, x6, x7, lsl 1       // (H<<1)|L
    cmp x9, 3
    csel x2, x7, x2, eq
    mov x1, x9
    bl out_vlane
    b .d_yes
.d7_sel_lh:
    mov x0, x5                  // v0..v15
    orr x2, x4, x6, lsl 1
    orr x2, x2, x7, lsl 2       // (H<<2)|(L<<1)|M
    mov x1, 1
    bl out_vlane
    b .d_yes

.d7_vec:
    ubfx x25, x19, 30, 1        // Q
    ubfx x26, x19, 29, 1        // U
    ubfx x27, x19, 22, 2        // sz

    // 7a. ext: (w & 0xBFE08400) == 0x2E000000 (for Q=0 .8b, imm4 must be < 8)
    movz x4, 0x8400
    movk x4, 0xbfe0, lsl 16
    and x5, x19, x4
    movz x6, 0x2e00, lsl 16
    cmp x5, x6
    b.ne .d7b
    cbnz x25, .d7a_ok
    tst x19, 1 << 14            // imm4[3] must be 0 when Q=0
    b.ne .d7b
.d7a_ok:
    adr x0, m_ext
    mov x1, x21
    mov x2, x22
    mov x3, x23
    mov x4, x25
    mov x5, 0
    bl out_v3
    bl a64_dis.out_comma
    ubfx x0, x19, 11, 4
    bl sys.out_dec
    b .d_yes

    // 7b. tbl / tbx: (w & 0xBFE08C00) == 0x0E000000
.d7b:
    movz x4, 0x8c00
    movk x4, 0xbfe0, lsl 16
    and x5, x19, x4
    movz x6, 0x0e00, lsl 16
    cmp x5, x6
    b.ne .d7c
    adr x0, m_tbl
    adr x1, m_tbx
    tst x19, 1 << 12
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, x25
    mov x2, 0
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x22
    ubfx x1, x19, 13, 2
    add x1, x1, 1
    mov x2, 1                   // 16b
    mov x3, 0
    bl out_vlist
    bl a64_dis.out_comma
    mov x0, x23
    mov x1, x25
    mov x2, 0
    bl out_vreg
    b .d_yes

    // 7c. Permutes: (w & 0xBF208C00) == 0x0E000800
.d7c:
    movz x4, 0x8c00
    movk x4, 0xbf20, lsl 16
    and x5, x19, x4
    movz x6, 0x0800
    movk x6, 0x0e00, lsl 16
    cmp x5, x6
    b.ne .d7d
    cmp x27, 3
    b.ne .d7c_ok
    cbz x25, .d7d               // .1d is unallocated for permutes
.d7c_ok:
    ubfx x7, x19, 12, 3
    adr x4, t_perm_names
    ldr x0, [x4, x7, lsl 3]
    cbz x0, .d7d
    mov x1, x21
    mov x2, x22
    mov x3, x23
    mov x4, x25
    mov x5, x27
    bl out_v3
    b .d_yes

    // 7d. Copy/lane ops: (w & 0x9FE00400) == 0x0E000400
.d7d:
    movz x4, 0x0400
    movk x4, 0x9fe0, lsl 16
    and x5, x19, x4
    movz x6, 0x0400
    movk x6, 0x0e00, lsl 16
    cmp x5, x6
    b.ne .d7e
    ubfx x7, x19, 16, 5         // imm5
    cbz x7, .d7e
    // lsz = ctz(imm5)
    mov x8, 0
.d7d_ctz:
    cmp x8, 4
    b.ge .d7e
    lsr x9, x7, x8
    tbnz x9, 0, .d7d_got
    add x8, x8, 1
    b .d7d_ctz
.d7d_got:
    add x9, x8, 1
    lsr x9, x7, x9              // lidx
    ubfx x10, x19, 10, 6        // op_lo
    cbnz x26, .d7d_insel
    cmp x10, 0x03
    b.eq .d7d_dupgp
    cmp x10, 0x01
    b.eq .d7d_dupel
    cmp x10, 0x07
    b.eq .d7d_insgp
    cmp x10, 0x0f
    b.eq .d7d_umov
    cmp x10, 0x0b
    b.ne .d7e
    // smov: lsz must be < 3; if Q=0 (W), lsz must be < 2
    cmp x8, 3
    b.ge .d7e
    cbnz x25, .d7d_smov_ok
    cmp x8, 2
    b.ge .d7e
.d7d_smov_ok:
    stp x8, x9, [sp, -16]!
    adr x0, m_smov
    b .d7d_mv
.d7d_umov:
    // umov: Q=1 requires lsz=3 (d); Q=0 requires lsz<3 (b/h/s)
    // Preferred alias: mov for .s and .d (lsz >= 2)
    cmp x8, 3
    cset x4, eq
    cmp x4, x25
    b.ne .d7e
    stp x8, x9, [sp, -16]!
    adr x0, m_umov
    adr x1, m_mov
    cmp x8, 2
    csel x0, x1, x0, ge
.d7d_mv:
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, x25
    mov x2, 0
    bl a64_dis.out_reg
    bl a64_dis.out_comma
    ldp x1, x2, [sp], 16
    mov x0, x22
    bl out_vlane
    b .d_yes
.d7d_dupgp:
    cmp x8, 3
    b.ne .d7d_dupgp_ok
    cbz x25, .d7e               // .1d is unallocated
.d7d_dupgp_ok:
    str x8, [sp, -16]!
    adr x0, m_dup
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, x25
    ldr x2, [sp]
    bl out_vreg
    bl a64_dis.out_comma
    ldr x8, [sp], 16
    mov x0, x22
    cmp x8, 3
    cset x1, eq
    mov x2, 0
    bl a64_dis.out_reg
    b .d_yes
.d7d_dupel:
    cmp x8, 3
    b.ne .d7d_dupel_ok
    cbz x25, .d7e               // .1d is unallocated
.d7d_dupel_ok:
    stp x8, x9, [sp, -16]!
    adr x0, m_dup
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, x25
    ldr x2, [sp]
    bl out_vreg
    bl a64_dis.out_comma
    ldp x1, x2, [sp], 16
    mov x0, x22
    bl out_vlane
    b .d_yes
.d7d_insgp:
    cbz x25, .d7e
    stp x8, x9, [sp, -16]!
    adr x0, m_mov
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    ldp x1, x2, [sp]
    bl out_vlane
    bl a64_dis.out_comma
    ldp x8, x9, [sp], 16
    mov x0, x22
    cmp x8, 3
    cset x1, eq
    mov x2, 0
    bl a64_dis.out_reg
    b .d_yes
.d7d_insel:
    cbz x25, .d7e
    movz x4, 0x8400
    and x5, x19, x4
    cmp x5, 0x0400
    b.ne .d7e
    stp x8, x9, [sp, -16]!
    adr x0, m_mov
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    ldp x1, x2, [sp]
    bl out_vlane
    bl a64_dis.out_comma
    ldp x1, x9, [sp], 16
    ubfx x2, x19, 11, 4
    lsr x2, x2, x1
    mov x0, x22
    bl out_vlane
    b .d_yes

    // 7e. Modified immediate (movi/mvni/orr/bic/fmov, incl. FP16 fmov 0x0F00FC00):
.d7e:
    // Check vector FP16 fmov: (w & 0xBFF8FC00) == 0x0F00FC00
    movz x4, 0xfc00
    movk x4, 0xbff8, lsl 16
    and x5, x19, x4
    movz x6, 0xfc00
    movk x6, 0x0f00, lsl 16
    cmp x5, x6
    b.ne .d7e_main
    ubfx x8, x19, 16, 3
    ubfx x9, x19, 5, 5
    orr x8, x9, x8, lsl 5       // imm8
    mov x9, 1                   // 4h/8h
    b .d7e_fm_e

.d7e_main:
    movz x4, 0x0c00
    movk x4, 0x9ff8, lsl 16
    and x5, x19, x4
    movz x6, 0x0400
    movk x6, 0x0f00, lsl 16
    cmp x5, x6
    b.ne .d7f
    ubfx x7, x19, 12, 4         // cmode
    ubfx x8, x19, 16, 3         // abc
    ubfx x9, x19, 5, 5          // defgh
    orr x8, x9, x8, lsl 5       // imm8

    // fmov vector imm: cmode == 0xf (U=0 -> 2s/4s; U=1 -> 2d only, Q=1)
    cmp x7, 0x0f
    b.ne .d7e_not_fm
    cbz x26, .d7e_fm_s
    cbz x25, .d7f               // Q=0, op=1, cmode=0xf is UNALLOCATED
    mov x9, 3                   // 2d
    b .d7e_fm_e
.d7e_fm_s:
    mov x9, 2                   // 2s/4s
.d7e_fm_e:
    stp x8, x9, [sp, -16]!
    adr x0, m_fmov
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, x25
    ldr x2, [sp, 8]
    bl out_vreg
    bl a64_dis.out_comma
    ldr x0, [sp], 16
    bl ieee.out_fp_imm8
    b .d_yes

.d7e_not_fm:
    // cmode == 0xe: U=0 -> movi 8b/16b; U=1 -> movi 64-bit byte-mask (Q=0: dD, Q=1: vD.2d)
    cmp x7, 0x0e
    b.ne .d7e_not_e
    cbnz x26, .d7e_64mask
    mov x9, 0                   // 8b/16b
    mov x10, 0                  // no shift
    adr x0, m_movi
    b .d7e_emit_sh
.d7e_64mask:
    // Expand 8-bit imm8 to 64-bit byte mask in x10
    mov x10, 0
    mov x11, 0
.d7e_m64_lp:
    cmp x11, 8
    b.ge .d7e_m64_go
    lsr x12, x8, x11
    tbz x12, 0, .d7e_m64_nx
    mov x12, 0xff
    lsl x13, x11, 3
    lsl x12, x12, x13
    orr x10, x10, x12
.d7e_m64_nx:
    add x11, x11, 1
    b .d7e_m64_lp
.d7e_m64_go:
    str x10, [sp, -16]!
    adr x0, m_movi
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    cbnz x25, .d7e_m64_v
    mov w0, 'd'
    mov x1, x21
    bl out_freg
    b .d7e_m64_val
.d7e_m64_v:
    mov x0, x21
    mov x1, 1
    mov x2, 3
    bl out_vreg
.d7e_m64_val:
    bl a64_dis.out_comma
    ldr x0, [sp], 16
    bl sys.out_hex
    b .d_yes

.d7e_not_e:
    // cmode in 0xc..0xd: movi (U=0) / mvni (U=1) 2s/4s with msl #8/#16
    cmp x7, 0x0c
    b.lt .d7e_lsl
    adr x0, m_movi
    adr x1, m_mvni
    cmp x26, 0
    csel x0, x1, x0, ne
    mov x9, 2                   // 2s/4s
    mov x10, 8
    mov x11, 16
    cmp x7, 0x0d
    csel x10, x11, x10, eq
    orr x10, x10, 1 << 8        // bit8=1 means msl
    b .d7e_emit_sh

.d7e_lsl:
    // cmode in 0x0..0xb:
    //   bit 0 == 0 -> movi (U=0) / mvni (U=1)
    //   bit 0 == 1 -> orr  (U=0) / bic  (U=1)
    //   cmode < 8  -> 2s/4s (sz=2), lsl = (cmode & 6) * 4
    //   cmode >= 8 -> 4h/8h (sz=1), lsl = (cmode & 2) * 4
    tbnz x7, 0, .d7e_ob
    adr x0, m_movi
    adr x1, m_mvni
    cmp x26, 0
    csel x0, x1, x0, ne
    b .d7e_szsh
.d7e_ob:
    adr x0, m_orr
    adr x1, m_bic
    cmp x26, 0
    csel x0, x1, x0, ne
.d7e_szsh:
    cmp x7, 8
    b.ge .d7e_h
    mov x9, 2                   // 2s/4s
    and x10, x7, 6
    lsl x10, x10, 2             // 0, 8, 16, 24
    b .d7e_emit_sh
.d7e_h:
    mov x9, 1                   // 4h/8h
    and x10, x7, 2
    lsl x10, x10, 2             // 0, 8
.d7e_emit_sh:
    stp x8, x9, [sp, -32]!
    str x10, [sp, 16]
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, x25
    ldr x2, [sp, 8]
    bl out_vreg
    bl a64_dis.out_comma
    ldr x0, [sp]
    bl sys.out_hex
    ldr x10, [sp, 16]
    add sp, sp, 32
    cbz x10, .d_yes
    str x10, [sp, -16]!
    adr x0, a64_dis.t_s_lsl_sp
    adr x1, s_msl_sp
    tbnz x10, 8, .d7e_use_msl
    b .d7e_pr_sh
.d7e_use_msl:
    mov x0, x1
.d7e_pr_sh:
    bl sys.out_cstr
    ldr x0, [sp], 16
    and x0, x0, 0xff
    bl sys.out_dec
    b .d_yes

    // 7f. Vector shift by immediate: (w & 0x9F800400) == 0x0F000400
.d7f:
    movz x4, 0x0400
    movk x4, 0x9f80, lsl 16
    and x5, x19, x4
    movz x6, 0x0400
    movk x6, 0x0f00, lsl 16
    cmp x5, x6
    b.ne .d7g
    ubfx x7, x19, 19, 4         // immh
    cbz x7, .d7g
    ubfx x8, x19, 16, 7         // imm7
    ubfx x9, x19, 11, 5         // op5
    mov x10, 3
    cmp x7, 8
    b.ge .d7f_sz
    mov x10, 2
    cmp x7, 4
    b.ge .d7f_sz
    mov x10, 1
    cmp x7, 2
    b.ge .d7f_sz
    mov x10, 0
.d7f_sz:
    mov x11, 8
    lsl x11, x11, x10           // ebits

    // Check narrowing shifts (op5 in 0x10..0x13, sz in 0..2)
    cmp x9, 0x10
    b.lt .d7f_same
    cmp x9, 0x13
    b.gt .d7f_wide
    cmp x10, 3
    b.ge .d7g
    adr x4, t_shnar
.d7f_nlp:
    ldr x0, [x4]
    cbz x0, .d7g
    ldr x5, [x4, 16]
    and x6, x5, 0x1f
    cmp x6, x9
    b.ne .d7f_nnx
    ubfx x6, x5, 8, 1
    cmp x6, x26
    b.eq .d7f_nhit
.d7f_nnx:
    add x4, x4, 24
    b .d7f_nlp
.d7f_nhit:
    ldr x1, [x4, 8]
    cmp x25, 0
    csel x0, x1, x0, ne
    lsl x12, x11, 1
    sub x12, x12, x8            // sh = 2*ebits - imm7
    stp x10, x12, [sp, -16]!
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, x25
    ldr x2, [sp]
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x22
    mov x1, 1
    ldr x2, [sp]
    add x2, x2, 1
    bl out_vreg
    bl a64_dis.out_comma
    ldp x10, x0, [sp], 16
    bl sys.out_dec
    b .d_yes

.d7f_wide:
    // Widening shifts: op5 == 0x14, sz in 0..2
    cmp x9, 0x14
    b.ne .d7f_vfix
    cmp x10, 3
    b.ge .d7g
    sub x12, x8, x11            // sh = imm7 - ebits
    cbnz x12, .d7f_shll
    // Preferred alias: sxtl/sxtl2/uxtl/uxtl2 when sh == 0
    cbnz x26, .d7f_uxtl
    adr x0, m_sxtl
    adr x1, m_sxtl2
    b .d7f_xtl_e
.d7f_uxtl:
    adr x0, m_uxtl
    adr x1, m_uxtl2
.d7f_xtl_e:
    cmp x25, 0
    csel x0, x1, x0, ne
    str x10, [sp, -16]!
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, 1
    ldr x2, [sp]
    add x2, x2, 1
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x22
    mov x1, x25
    ldr x2, [sp], 16
    bl out_vreg
    b .d_yes
.d7f_shll:
    cbnz x26, .d7f_ushll
    adr x0, m_sshll
    adr x1, m_sshll2
    b .d7f_wsh_e
.d7f_ushll:
    adr x0, m_ushll
    adr x1, m_ushll2
.d7f_wsh_e:
    cmp x25, 0
    csel x0, x1, x0, ne
    stp x10, x12, [sp, -16]!
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, 1
    ldr x2, [sp]
    add x2, x2, 1
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x22
    mov x1, x25
    ldr x2, [sp]
    bl out_vreg
    bl a64_dis.out_comma
    ldp x10, x0, [sp], 16
    bl sys.out_dec
    b .d_yes

.d7f_vfix:
    // Vector fixed-point conversions: op5 == 0x1c or 0x1f, sz in {1, 2, 3}, reject .1d
    cmp x10, 1
    b.lt .d7g
    cmp x10, 3
    b.ne .d7f_vf_ok
    cbz x25, .d7g
.d7f_vf_ok:
    cmp x9, 0x1c
    b.eq .d7f_vf_i2f
    cmp x9, 0x1f
    b.ne .d7g
    adr x0, m_fcvtzs
    adr x1, m_fcvtzu
    cmp x26, 0
    csel x0, x1, x0, ne
    b .d7f_rcnt
.d7f_vf_i2f:
    adr x0, m_scvtf
    adr x1, m_ucvtf
    cmp x26, 0
    csel x0, x1, x0, ne
    b .d7f_rcnt

.d7f_same:
    cmp x10, 3
    b.ne .d7f_sz_ok
    cbz x25, .d7g               // .1d is unallocated for vector shift
.d7f_sz_ok:
    adr x4, t_vsh
.d7f_slp:
    ldr x0, [x4]
    cbz x0, .d7g
    ldr x5, [x4, 8]
    and x6, x5, 0x1f
    cmp x6, x9
    b.ne .d7f_snx
    ubfx x6, x5, 8, 1
    cmp x6, x26
    b.eq .d7f_shit
.d7f_snx:
    add x4, x4, 16
    b .d7f_slp
.d7f_shit:
    tbz x5, 12, .d7f_rcnt
    sub x12, x8, x11            // left shift: sh = imm7 - ebits
    b .d7f_emit
.d7f_rcnt:
    lsl x12, x11, 1
    sub x12, x12, x8            // right shift: sh = 2*ebits - imm7
.d7f_emit:
    str x12, [sp, -16]!
    mov x1, x21
    mov x2, x22
    mov x3, x25
    mov x4, x10
    bl out_v2
    bl a64_dis.out_comma
    ldr x0, [sp], 16
    bl sys.out_dec
    b .d_yes

    // 7g. Vector by element (FP, Int, FP16, RDM, DotProd, I8MM, BF16, FHM, FCMA): (w & 0x9F000400) == 0x0F000000
.d7g:
    movz x4, 0x0400
    movk x4, 0x9f00, lsl 16
    and x5, x19, x4
    movz x6, 0x0f00, lsl 16
    cmp x5, x6
    b.ne .d7h
    ubfx x7, x19, 12, 4         // op4
    // Check FCMA indexed: U=1, (op4 & 1)==1 && op4 < 8, sz in {1, 2}
    cbz x26, .d7g_chk_dot
    tbz x7, 0, .d7g_chk_dot
    cmp x7, 8
    b.ge .d7g_chk_dot
    cmp x27, 1
    b.eq .d7g_fcmla_h
    cmp x27, 2
    b.ne .d7h
    // sz == 2 (4s): requires Q==1, L==0
    cbz x25, .d7h
    tbnz x19, 21, .d7h
    b .d7g_fcmla_emit
.d7g_fcmla_h:
    // sz == 1 (4h/8h): for 4h (Q==0), H (bit 11) must be 0
    cbnz x25, .d7g_fcmla_emit
    tbnz x19, 11, .d7h
.d7g_fcmla_emit:
    lsr x8, x7, 1               // rot (0..3)
    str x8, [sp, -16]!
    adr x0, m_fcmla
    mov x1, x21
    mov x2, x22
    mov x3, x25
    mov x4, x27
    bl out_v2
    bl a64_dis.out_comma
    ubfx x4, x19, 20, 1         // M
    ubfx x5, x19, 16, 4         // rm4
    ubfx x6, x19, 21, 1         // L
    ubfx x7, x19, 11, 1         // H
    orr x0, x5, x4, lsl 4       // v0..v31
    cmp x27, 1
    b.eq .d7g_fcm_lh
    mov x1, 2                   // .s
    mov x2, x7                  // idx = H
    b .d7g_fcm_ln
.d7g_fcm_lh:
    mov x1, 1                   // .h
    orr x2, x6, x7, lsl 1       // idx = (H<<1)|L
.d7g_fcm_ln:
    bl out_vlane
    bl a64_dis.out_comma
    ldr x8, [sp], 16
    mov x4, 90
    mul x0, x8, x4
    bl sys.out_dec
    b .d_yes

.d7g_chk_dot:
    // DotProd/I8MM/BF16 indexed: op4 == 0xe or 0xf
    cmp x7, 0xe
    b.eq .d7g_sdot
    cmp x7, 0xf
    b.ne .d7g_chk_fhm
    cbnz x26, .d7g_chk_fhm      // U=1, op4=0xf is RDM sqrdmlsh!
    // U=0, op4=0xf: sz=0->sudot(.4b), sz=1->bfdot(.2h), sz=2->usdot(.4b), sz=3->bfmlalb/t(.h)
    cmp x27, 3
    b.eq .d7g_bfmlal
    cmp x27, 1
    b.eq .d7g_bfdot
    adr x0, m_sudot
    adr x1, m_usdot
    cmp x27, 0
    csel x0, x1, x0, ne
    b .d7g_dot4b_emit
.d7g_sdot:
    cmp x27, 2
    b.ne .d7h
    adr x0, m_sdot
    adr x1, m_udot
    cmp x26, 0
    csel x0, x1, x0, ne
.d7g_dot4b_emit:
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, x25
    mov x2, 2                   // 2s/4s
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x22
    mov x1, x25
    mov x2, 0                   // 8b/16b
    bl out_vreg
    bl a64_dis.out_comma
    adr x0, s_4b
    b .d7g_mlane_emit
.d7g_bfdot:
    adr x0, m_bfdot
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, x25
    mov x2, 2                   // 2s/4s
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x22
    mov x1, x25
    mov x2, 1                   // 4h/8h
    bl out_vreg
    bl a64_dis.out_comma
    adr x0, s_2h
.d7g_mlane_emit:
    // Emit vM.<s_4b|s_2h>[(H<<1)|L] with v0..v31
    str x0, [sp, -16]!
    mov w0, 'v'
    bl sys.out_push_byte
    ubfx x4, x19, 20, 1
    ubfx x5, x19, 16, 4
    orr x0, x5, x4, lsl 4
    bl sys.out_dec
    mov w0, '.'
    bl sys.out_push_byte
    ldr x0, [sp], 16
    bl sys.out_cstr
    mov w0, '['
    bl sys.out_push_byte
    ubfx x6, x19, 21, 1         // L
    ubfx x7, x19, 11, 1         // H
    orr x0, x6, x7, lsl 1
    bl sys.out_dec
    mov w0, ']'
    bl sys.out_push_byte
    b .d_yes
.d7g_bfmlal:
    adr x0, m_bfmlalb
    adr x1, m_bfmlalt
    cmp x25, 0
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, 1
    mov x2, 2                   // 4s
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x22
    mov x1, 1
    mov x2, 1                   // 8h
    bl out_vreg
    bl a64_dis.out_comma
    mov x27, 1                  // .h[0..7] v0..v15
    b .d7g_lane

.d7g_chk_fhm:
    // FHM indexed: sz == 2, (U=0, op4 in {0,4}) or (U=1, op4 in {8, 0xc})
    cmp x27, 2
    b.ne .d7g_chk_fp
    cbnz x26, .d7g_fhm_u1
    adr x0, m_fmlal
    cmp x7, 0
    b.eq .d7g_fhm_emit
    adr x0, m_fmlsl
    cmp x7, 4
    b.eq .d7g_fhm_emit
    b .d7g_chk_fp
.d7g_fhm_u1:
    adr x0, m_fmlal2
    cmp x7, 8
    b.eq .d7g_fhm_emit
    adr x0, m_fmlsl2
    cmp x7, 0xc
    b.ne .d7g_chk_fp
.d7g_fhm_emit:
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, x25
    mov x2, 2                   // 2s/4s
    bl out_vreg
    bl a64_dis.out_comma
    cbnz x25, .d7g_fhm_4h
    mov w0, 'v'
    bl sys.out_push_byte
    mov x0, x22
    bl sys.out_dec
    mov w0, '.'
    bl sys.out_push_byte
    adr x0, s_2h
    bl sys.out_cstr
    b .d7g_fhm_ln
.d7g_fhm_4h:
    mov x0, x22
    mov x1, 0
    mov x2, 1                   // 4h
    bl out_vreg
.d7g_fhm_ln:
    bl a64_dis.out_comma
    mov x27, 1                  // .h[0..7] v0..v15
    b .d7g_lane

.d7g_chk_fp:
    // Check same-size FP: sz in {0(FP16), 2(s), 3(d)}
    cmp x27, 1
    b.eq .d7g_int
    cbnz x26, .d7g_fpu1
    adr x0, m_fmla
    cmp x7, 1
    b.eq .d7g_fp_go
    adr x0, m_fmls
    cmp x7, 5
    b.eq .d7g_fp_go
    adr x0, m_fmul
    cmp x7, 9
    b.eq .d7g_fp_go
    b .d7g_int
.d7g_fpu1:
    cmp x7, 9
    b.ne .d7g_int
    adr x0, m_fmulx
.d7g_fp_go:
    cbz x27, .d7g_fp16
    cmp x27, 3
    b.ne .d7g_same_emit
    cbz x25, .d7h               // .1d unallocated
    tbnz x19, 21, .d7h          // sz=3 with L=1 unallocated
    b .d7g_same_emit
.d7g_fp16:
    mov x27, 1                  // .4h/.8h, lane_sz=1
    b .d7g_same_emit

.d7g_int:
    cbz x27, .d7h               // sz == 0 not valid for int indexed
    cmp x27, 3
    b.ge .d7h                   // int indexed only sz=1(.h) or sz=2(.s)
    // Same-size int: mla(U=1,0), mls(U=1,4), mul(U=0,8), sqdmulh(U=0,0xc), sqrdmulh(U=0,0xd), sqrdmlah(U=1,0xd), sqrdmlsh(U=1,0xf)
    cbnz x26, .d7g_iu1
    adr x0, m_mul
    cmp x7, 8
    b.eq .d7g_same_emit
    adr x0, m_sqdmulh
    cmp x7, 0xc
    b.eq .d7g_same_emit
    adr x0, m_sqrdmulh
    cmp x7, 0xd
    b.eq .d7g_same_emit
    b .d7g_long
.d7g_iu1:
    adr x0, m_mla
    cmp x7, 0
    b.eq .d7g_same_emit
    adr x0, m_mls
    cmp x7, 4
    b.eq .d7g_same_emit
    adr x0, m_sqrdmlah
    cmp x7, 0xd
    b.eq .d7g_same_emit
    adr x0, m_sqrdmlsh
    cmp x7, 0xf
    b.eq .d7g_same_emit

.d7g_long:
    // Indexed long int: t_el_long
    adr x4, t_el_long
.d7g_llp:
    ldr x0, [x4]
    cbz x0, .d7h
    ldr x5, [x4, 16]
    and x6, x5, 15
    cmp x6, x7
    b.ne .d7g_lnx
    ubfx x6, x5, 8, 1
    cmp x6, x26
    b.eq .d7g_lhit
.d7g_lnx:
    add x4, x4, 24
    b .d7g_llp
.d7g_lhit:
    ldr x1, [x4, 8]
    cmp x25, 0
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, 1
    add x2, x27, 1
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x22
    mov x1, x25
    mov x2, x27
    bl out_vreg
    bl a64_dis.out_comma
    b .d7g_lane

.d7g_same_emit:
    mov x1, x21
    mov x2, x22
    mov x3, x25
    mov x4, x27
    bl out_v2
    bl a64_dis.out_comma
.d7g_lane:
    // Decode vM.<h|s|d>[idx] based on sz (x27 = 1, 2, or 3)
    ubfx x4, x19, 20, 1         // M
    ubfx x5, x19, 16, 4         // rm4
    ubfx x6, x19, 21, 1         // L
    ubfx x7, x19, 11, 1         // H
    cmp x27, 1
    b.eq .d7g_lh
    orr x0, x5, x4, lsl 4       // vrm = (M<<4)|rm4
    orr x2, x6, x7, lsl 1       // (H<<1)|L
    cmp x27, 3
    csel x2, x7, x2, eq         // for .d, idx = H
    mov x1, x27
    bl out_vlane
    b .d_yes
.d7g_lh:
    mov x0, x5                  // vrm = rm4 (0..15)
    orr x2, x4, x6, lsl 1
    orr x2, x2, x7, lsl 2       // idx = (H<<2)|(L<<1)|M
    mov x1, 1
    bl out_vlane
    b .d_yes

    // 7h. Across-lanes reductions: (w & 0x9F3E0C00) == 0x0E300800
.d7h:
    movz x4, 0x0c00
    movk x4, 0x9f3e, lsl 16
    and x5, x19, x4
    movz x6, 0x0800
    movk x6, 0x0e30, lsl 16
    cmp x5, x6
    b.ne .d7i
    ubfx x7, x19, 12, 5
    // Check FP across-lanes:
    //   FP32: U=1, Q=1, sz_lo=0, op5 in {0x0c, 0x0f} -> s, v.4s
    //   FP16: U=0, any Q, sz_lo=0, op5 in {0x0c, 0x0f} -> h, v.4h/8h
    tbnz x27, 0, .d7h_int       // sz_lo must be 0
    cmp x7, 0x0c
    b.eq .d7h_fmnm
    cmp x7, 0x0f
    b.ne .d7h_int
    adr x0, m_fmaxv
    adr x1, m_fminv
    tbnz x27, 1, .d7h_fmin
    b .d7h_fp_chkq
.d7h_fmnm:
    adr x0, m_fmaxnmv
    adr x1, m_fminnmv
    tbz x27, 1, .d7h_fp_chkq
.d7h_fmin:
    mov x0, x1
.d7h_fp_chkq:
    cbz x26, .d7h_fp16_emit
    cbz x25, .d7h_int           // FP32 requires Q=1 (.4s)
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, 's'
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov x0, x22
    mov x1, 1
    mov x2, 2
    bl out_vreg
    b .d_yes
.d7h_fp16_emit:
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, 'h'
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov x0, x22
    mov x1, x25
    mov x2, 1                   // 4h/8h
    bl out_vreg
    b .d_yes
.d7h_int:
    cmp x27, 3
    b.ge .d7i
    cmp x27, 2
    b.ne .d7h_sz_ok
    cbz x25, .d7i               // .2s is unallocated for across-lanes
.d7h_sz_ok:
    cmp x7, 0x03
    b.ne .d7h_nonlong
    adr x0, m_saddlv
    adr x1, m_uaddlv
    cmp x26, 0
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    adr x4, .bhsdq_ch
    add x5, x27, 1              // h/s/d
    ldrb w0, [x4, x5]
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov x0, x22
    mov x1, x25
    mov x2, x27
    bl out_vreg
    b .d_yes
.d7h_nonlong:
    cbnz x26, .d7h_u1
    cmp x7, 0x1b
    b.ne .d7h_s
    adr x0, m_addv
    b .d7h_emit
.d7h_s:
    adr x0, m_smaxv
    cmp x7, 0x0a
    b.eq .d7h_emit
    adr x0, m_sminv
    cmp x7, 0x1a
    b.ne .d7i
    b .d7h_emit
.d7h_u1:
    adr x0, m_umaxv
    cmp x7, 0x0a
    b.eq .d7h_emit
    adr x0, m_uminv
    cmp x7, 0x1a
    b.ne .d7i
.d7h_emit:
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    adr x4, .bhsdq_ch
    ldrb w0, [x4, x27]
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov x0, x22
    mov x1, x25
    mov x2, x27
    bl out_vreg
    b .d_yes

    // 7i. Vector 2-reg misc (incl. vector FP16 0x0E780800):
.d7i:
    // Vector FP16 2-reg misc: (w & 0x9F7E0C00) == 0x0E780800
    movz x4, 0x0c00
    movk x4, 0x9f7e, lsl 16
    and x5, x19, x4
    movz x6, 0x0800
    movk x6, 0x0e78, lsl 16
    cmp x5, x6
    b.ne .d7i_main
    ubfx x7, x19, 12, 5         // op5
    ubfx x8, x19, 23, 1         // sz_hi
    // FP16 compare-zero (sz_hi==1, op5 in 0x0c..0x0e)
    cbz x8, .d7i_fph_tbl
    cmp x7, 0x0c
    b.eq .d7i_fph_c
    cmp x7, 0x0d
    b.eq .d7i_fph_d
    cmp x7, 0x0e
    b.ne .d7i_fph_tbl
    cbnz x26, .d7i_fph_tbl
    adr x0, m_fcmlt
    b .d7i_fph_z
.d7i_fph_c:
    adr x0, m_fcmgt
    adr x1, m_fcmge
    cmp x26, 0
    csel x0, x1, x0, ne
    b .d7i_fph_z
.d7i_fph_d:
    adr x0, m_fcmeq
    adr x1, m_fcmle
    cmp x26, 0
    csel x0, x1, x0, ne
.d7i_fph_z:
    mov x1, x21
    mov x2, x22
    mov x3, x25
    mov x4, 1                   // 4h/8h
    bl out_v2
    adr x0, .s_cm_z
    bl sys.out_cstr
    b .d_yes
.d7i_fph_tbl:
    // Reject frint32*/frint64* (sz_hi==0 && op5>=0x1e) for FP16
    cbnz x8, .d7i_fph_sc
    cmp x7, 0x1e
    b.ge .d7i_main
.d7i_fph_sc:
    adr x10, t_vf2
.d7i_fph_lp:
    ldr x0, [x10]
    cbz x0, .d7i_main
    ldr x11, [x10, 8]
    and x12, x11, 0x1f
    cmp x12, x7
    b.ne .d7i_fph_nx
    ubfx x12, x11, 16, 1
    cmp x12, x26
    b.ne .d7i_fph_nx
    ubfx x12, x11, 8, 1
    cmp x12, x8
    b.eq .d7i_fph_hit
.d7i_fph_nx:
    add x10, x10, 16
    b .d7i_fph_lp
.d7i_fph_hit:
    mov x1, x21
    mov x2, x22
    mov x3, x25
    mov x4, 1                   // 4h/8h
    bl out_v2
    b .d_yes

.d7i_main:
    movz x4, 0x0c00
    movk x4, 0x9f3e, lsl 16
    and x5, x19, x4
    movz x6, 0x0800
    movk x6, 0x0e20, lsl 16
    cmp x5, x6
    b.ne .d7j
    ubfx x7, x19, 12, 5         // op5
    // Special: rbit (U=1, sz=1, op5=0x05 -> 8b/16b)
    cmp x7, 0x05
    b.ne .d7i_pl
    cbz x26, .d7i_pl
    cmp x27, 1
    b.ne .d7i_pl
    adr x0, m_rbit
    mov x1, x21
    mov x2, x22
    mov x3, x25
    mov x4, 0                   // 8b/16b
    bl out_v2
    b .d_yes
.d7i_pl:
    // Pairwise long: saddlp/uaddlp (op5=0x02), sadalp/uadalp (op5=0x06), sz in 0..2
    cmp x27, 3
    b.ge .d7i_tbl
    cmp x7, 0x02
    b.eq .d7i_pl_a
    cmp x7, 0x06
    b.ne .d7i_nar
    adr x0, m_sadalp
    adr x1, m_uadalp
    b .d7i_pl_go
.d7i_pl_a:
    adr x0, m_saddlp
    adr x1, m_uaddlp
.d7i_pl_go:
    cmp x26, 0
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, x25
    add x2, x27, 1
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x22
    mov x1, x25
    mov x2, x27
    bl out_vreg
    b .d_yes
.d7i_nar:
    // Narrowing: xtn(U=0,op5=0x12), sqxtun(U=1,op5=0x12), sqxtn(U=0,op5=0x14), uqxtn(U=1,op5=0x14)
    cmp x7, 0x12
    b.eq .d7i_n12
    cmp x7, 0x14
    b.eq .d7i_n14
    cmp x7, 0x13
    b.eq .d7i_shll
    cmp x7, 0x16
    b.eq .d7i_fcvtn
    cmp x7, 0x17
    b.eq .d7i_fcvtl
    b .d7i_tbl
.d7i_n12:
    cbnz x26, .d7i_sqxtun
    adr x0, m_xtn
    adr x1, m_xtn2
    b .d7i_nar_emit
.d7i_sqxtun:
    adr x0, m_sqxtun
    adr x1, m_sqxtun2
    b .d7i_nar_emit
.d7i_n14:
    cbnz x26, .d7i_uqxtn
    adr x0, m_sqxtn
    adr x1, m_sqxtn2
    b .d7i_nar_emit
.d7i_uqxtn:
    adr x0, m_uqxtn
    adr x1, m_uqxtn2
.d7i_nar_emit:
    cmp x25, 0
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, x25
    mov x2, x27
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x22
    mov x1, 1
    add x2, x27, 1
    bl out_vreg
    b .d_yes
.d7i_shll:
    // shll / shll2: U=1, op5=0x13, sz in 0..2
    cbz x26, .d7i_tbl
    adr x0, m_shll
    adr x1, m_shll2
    cmp x25, 0
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, 1
    add x2, x27, 1
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x22
    mov x1, x25
    mov x2, x27
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, 8
    lsl x0, x0, x27
    bl sys.out_dec
    b .d_yes
.d7i_fcvtn:
    // fcvtn/fcvtn2 (U=0, sz in 0..1), bfcvtn/bfcvtn2 (U=0, sz=2), fcvtxn/fcvtxn2 (U=1, sz=1)
    cbnz x26, .d7i_fcvtxn
    cmp x27, 2
    b.eq .d7i_bfcvtn
    cmp x27, 2
    b.gt .d7i_tbl
    adr x0, m_fcvtn
    adr x1, m_fcvtn2
    b .d7i_fn_emit
.d7i_bfcvtn:
    adr x0, m_bfcvtn
    adr x1, m_bfcvtn2
    cmp x25, 0
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, x25
    mov x2, 1                   // 4h/8h
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x22
    mov x1, 1
    mov x2, 2                   // 4s
    bl out_vreg
    b .d_yes
.d7i_fcvtxn:
    cmp x27, 1
    b.ne .d7i_tbl
    adr x0, m_fcvtxn
    adr x1, m_fcvtxn2
.d7i_fn_emit:
    cmp x25, 0
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, x25
    add x2, x27, 1              // dst_sz = sz + 1 (1=h, 2=s)
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x22
    mov x1, 1
    add x2, x27, 2              // src_sz = sz + 2 (2=s, 3=d)
    bl out_vreg
    b .d_yes
.d7i_fcvtl:
    // fcvtl / fcvtl2 (U=0, sz in 0..1)
    cbnz x26, .d7i_tbl
    cmp x27, 2
    b.ge .d7i_tbl
    adr x0, m_fcvtl
    adr x1, m_fcvtl2
    cmp x25, 0
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, 1
    add x2, x27, 2              // dst_sz = sz + 2 (2=s, 3=d)
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x22
    mov x1, x25
    add x2, x27, 1              // src_sz = sz + 1 (1=h, 2=s)
    bl out_vreg
    b .d_yes

.d7i_tbl:
    // Scan t_vi2 for same-arrangement integer 2-reg misc
    adr x8, t_vi2
.d7i_ilp:
    ldr x0, [x8]
    cbz x0, .d7i_cmp0
    ldr x9, [x8, 8]
    and x10, x9, 0x1f
    cmp x10, x7
    b.ne .d7i_inx
    ubfx x11, x9, 8, 1
    cmp x11, x26
    b.eq .d7i_ihit
.d7i_inx:
    add x8, x8, 16
    b .d7i_ilp
.d7i_ihit:
    cmp x27, 3
    b.ne .d7i_imsk
    cbz x25, .d7i_cmp0          // .1d unallocated
.d7i_imsk:
    ubfx x10, x9, 16, 4         // sz_mask
    lsr x10, x10, x27
    tbz x10, 0, .d7i_cmp0
    b .d7i_v2

.d7i_cmp0:
    cmp x7, 0x08
    b.ne .d7i_c9
    adr x0, m_cmgt
    adr x1, m_cmge
    cmp x26, 0
    csel x0, x1, x0, ne
    b .d7i_v2_z
.d7i_c9:
    cmp x7, 0x09
    b.ne .d7i_ca
    adr x0, m_cmeq
    adr x1, m_cmle
    cmp x26, 0
    csel x0, x1, x0, ne
    b .d7i_v2_z
.d7i_ca:
    cbnz x26, .d7i_fp
    cmp x7, 0x0a
    b.ne .d7i_fp
    adr x0, m_cmlt
.d7i_v2_z:
    cmp x27, 3
    b.ne .d7i_v2_z_ok
    cbz x25, .d7j               // .1d is unallocated
.d7i_v2_z_ok:
    mov x1, x21
    mov x2, x22
    mov x3, x25
    mov x4, x27
    bl out_v2
    adr x0, .s_cm_0
    bl sys.out_cstr
    b .d_yes
.d7i_v2:
    mov x1, x21
    mov x2, x22
    mov x3, x25
    mov x4, x27
    bl out_v2
    b .d_yes
.d7i_fp:
    ubfx x8, x27, 1, 1          // sz_hi
    and x9, x27, 1              // sz_lo
    add x9, x9, 2               // fsz_out (2 or 3)
    // Check FP compare zero (sz_hi == 1, op5 in 0x0c..0x0e)
    cbz x8, .d7i_fp_scan
    cmp x7, 0x0c
    b.eq .d7i_fcz_c
    cmp x7, 0x0d
    b.eq .d7i_fcz_d
    cmp x7, 0x0e
    b.ne .d7i_fp_scan
    cbnz x26, .d7i_fp_scan
    adr x0, m_fcmlt
    b .d7i_fcz_emit
.d7i_fcz_c:
    adr x0, m_fcmgt
    adr x1, m_fcmge
    cmp x26, 0
    csel x0, x1, x0, ne
    b .d7i_fcz_emit
.d7i_fcz_d:
    adr x0, m_fcmeq
    adr x1, m_fcmle
    cmp x26, 0
    csel x0, x1, x0, ne
.d7i_fcz_emit:
    cmp x9, 3
    b.ne .d7i_fcz_ok
    cbz x25, .d7j
.d7i_fcz_ok:
    mov x1, x21
    mov x2, x22
    mov x3, x25
    mov x4, x9
    bl out_v2
    adr x0, .s_cm_z
    bl sys.out_cstr
    b .d_yes
.d7i_fp_scan:
    adr x10, t_vf2
.d7i_flp:
    ldr x0, [x10]
    cbz x0, .d7j
    ldr x11, [x10, 8]
    and x12, x11, 0x1f
    cmp x12, x7
    b.ne .d7i_fnx
    ubfx x12, x11, 16, 1
    cmp x12, x26
    b.ne .d7i_fnx
    ubfx x12, x11, 8, 1
    cmp x12, x8
    b.eq .d7i_fp_e
.d7i_fnx:
    add x10, x10, 16
    b .d7i_flp
.d7i_fp_e:
    cmp x9, 3
    b.ne .d7i_fp_ok
    cbz x25, .d7j               // .1d is unallocated
.d7i_fp_ok:
    mov x1, x21
    mov x2, x22
    mov x3, x25
    mov x4, x9
    bl out_v2
    b .d_yes

    // 7j. Vector 3-same (incl. 3-same-extra: RDM, DotProd, I8MM, BF16, FCMA; FP16; FHM):
.d7j:
    // Vector 3-same-extra: (w & 0x9F200400) == 0x0E000400 (bit 21 == 0, bit 10 == 1)
    movz x4, 0x0400
    movk x4, 0x9f20, lsl 16
    and x5, x19, x4
    movz x6, 0x0400
    movk x6, 0x0e00, lsl 16
    cmp x5, x6
    b.ne .d7j_main
    ubfx x7, x19, 11, 5         // op5
    // RDM sqrdmlah/sqrdmlsh: U=1, sz in 1..2, op5 in 0x10..0x11
    cbz x26, .d7j_ex_u0
    cmp x7, 0x10
    b.eq .d7j_rdm
    cmp x7, 0x11
    b.eq .d7j_rdm
    // FCMA fcadd: U=1, sz in 1..3, op5 in {0x1c, 0x1e}
    cmp x7, 0x1c
    b.eq .d7j_fcadd
    cmp x7, 0x1e
    b.eq .d7j_fcadd
    // FCMA fcmla: U=1, sz in 1..3, op5 in 0x18..0x1b
    cmp x7, 0x18
    b.lt .d7j_ex_u1_dot
    cmp x7, 0x1b
    b.le .d7j_fcmla
.d7j_ex_u1_dot:
    // udot (sz=2, op5=0x12), ummla (Q=1, sz=2, op5=0x14), bfdot (sz=1, op5=0x1f), bfmmla (Q=1, sz=1, op5=0x1d), bfmlalb/t (sz=3, op5=0x1f)
    cmp x27, 2
    b.ne .d7j_ex_u1_bf
    cmp x7, 0x12
    b.eq .d7j_udot
    cmp x7, 0x14
    b.ne .d7j_fp16
    cbz x25, .d7j_fp16
    adr x0, m_ummla
    b .d7j_mmla_e
.d7j_udot:
    adr x0, m_udot
    b .d7j_dot_e
.d7j_ex_u1_bf:
    cmp x27, 1
    b.ne .d7j_ex_u1_bfm
    cmp x7, 0x1f
    b.eq .d7j_bfdot
    cmp x7, 0x1d
    b.ne .d7j_fp16
    cbz x25, .d7j_fp16
    adr x0, m_bfmmla
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, 1
    mov x2, 2                   // 4s
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x22
    mov x1, 1
    mov x2, 1                   // 8h
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x23
    mov x1, 1
    mov x2, 1                   // 8h
    bl out_vreg
    b .d_yes
.d7j_bfdot:
    adr x0, m_bfdot
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, x25
    mov x2, 2                   // 2s/4s
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x22
    mov x1, x25
    mov x2, 1                   // 4h/8h
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x23
    mov x1, x25
    mov x2, 1                   // 4h/8h
    bl out_vreg
    b .d_yes
.d7j_ex_u1_bfm:
    cmp x27, 3
    b.ne .d7j_fp16
    cmp x7, 0x1f
    b.ne .d7j_fp16
    adr x0, m_bfmlalb
    adr x1, m_bfmlalt
    cmp x25, 0
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, 1
    mov x2, 2
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x22
    mov x1, 1
    mov x2, 1
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x23
    mov x1, 1
    mov x2, 1
    bl out_vreg
    b .d_yes
.d7j_rdm:
    cmp x27, 1
    b.lt .d7j_fp16
    cmp x27, 2
    b.gt .d7j_fp16
    adr x0, m_sqrdmlah
    adr x1, m_sqrdmlsh
    tst x19, 1 << 11
    csel x0, x1, x0, ne
    mov x1, x21
    mov x2, x22
    mov x3, x23
    mov x4, x25
    mov x5, x27
    bl out_v3
    b .d_yes
.d7j_fcadd:
    cbz x27, .d7j_fp16
    cmp x27, 3
    b.ne .d7j_fca_ok
    cbz x25, .d7j_fp16
.d7j_fca_ok:
    adr x0, m_fcadd
    mov x1, x21
    mov x2, x22
    mov x3, x23
    mov x4, x25
    mov x5, x27
    bl out_v3
    bl a64_dis.out_comma
    mov x0, 90
    mov x1, 270
    tst x19, 1 << 12
    csel x0, x1, x0, ne
    bl sys.out_dec
    b .d_yes
.d7j_fcmla:
    cbz x27, .d7j_fp16
    cmp x27, 3
    b.ne .d7j_fcm_ok
    cbz x25, .d7j_fp16
.d7j_fcm_ok:
    adr x0, m_fcmla
    mov x1, x21
    mov x2, x22
    mov x3, x23
    mov x4, x25
    mov x5, x27
    bl out_v3
    bl a64_dis.out_comma
    ubfx x0, x19, 11, 2
    mov x4, 90
    mul x0, x0, x4
    bl sys.out_dec
    b .d_yes
.d7j_ex_u0:
    // U=0: sdot(sz=2,0x12), usdot(sz=2,0x13), smmla(Q=1,sz=2,0x14), usmmla(Q=1,sz=2,0x15)
    cmp x27, 2
    b.ne .d7j_fp16
    cmp x7, 0x12
    b.eq .d7j_sdot
    cmp x7, 0x13
    b.eq .d7j_usdot
    cbz x25, .d7j_fp16
    adr x0, m_smmla
    cmp x7, 0x14
    b.eq .d7j_mmla_e
    adr x0, m_usmmla
    cmp x7, 0x15
    b.ne .d7j_fp16
.d7j_mmla_e:
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, 1
    mov x2, 2                   // 4s
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x22
    mov x1, 1
    mov x2, 0                   // 16b
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x23
    mov x1, 1
    mov x2, 0                   // 16b
    bl out_vreg
    b .d_yes
.d7j_sdot:
    adr x0, m_sdot
    b .d7j_dot_e
.d7j_usdot:
    adr x0, m_usdot
.d7j_dot_e:
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, x25
    mov x2, 2                   // 2s/4s
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x22
    mov x1, x25
    mov x2, 0                   // 8b/16b
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x23
    mov x1, x25
    mov x2, 0                   // 8b/16b
    bl out_vreg
    b .d_yes

.d7j_fp16:
    // Vector FP16 3-same: (w & 0x9F60C400) == 0x0E400400
    movz x4, 0xc400
    movk x4, 0x9f60, lsl 16
    and x5, x19, x4
    movz x6, 0x0400
    movk x6, 0x0e40, lsl 16
    cmp x5, x6
    b.ne .d7j_main
    ubfx x7, x19, 11, 3
    orr x7, x7, 0x18
    ubfx x12, x19, 23, 1        // sz_hi
    adr x8, t_f3
.d7j_fph_lp:
    ldr x0, [x8]
    cbz x0, .d7j_main
    ldr x9, [x8, 8]
    and x10, x9, 0x1f
    cmp x10, x7
    b.ne .d7j_fph_nx
    ubfx x11, x9, 16, 1
    cmp x11, x26
    b.ne .d7j_fph_nx
    ubfx x11, x9, 8, 1
    cmp x11, x12
    b.eq .d7j_fph_hit
.d7j_fph_nx:
    add x8, x8, 16
    b .d7j_fph_lp
.d7j_fph_hit:
    mov x1, x21
    mov x2, x22
    mov x3, x23
    mov x4, x25
    mov x5, 1                   // 4h/8h
    bl out_v3
    b .d_yes

.d7j_main:
    movz x4, 0x0400
    movk x4, 0x9f20, lsl 16
    and x5, x19, x4
    movz x6, 0x0400
    movk x6, 0x0e20, lsl 16
    cmp x5, x6
    b.ne .d7k
    ubfx x7, x19, 11, 5         // op5
    cmp x7, 0x03
    b.ne .d7j_int
    // Bitwise 3-same
    cbnz x26, .d7j_bw
    cmp x27, 2
    b.ne .d7j_bw
    cmp x22, x23
    b.ne .d7j_bw
    adr x0, m_mov
    mov x1, x21
    mov x2, x22
    mov x3, x25
    mov x4, 0
    bl out_v2
    b .d_yes
.d7j_bw:
    orr x8, x27, x26, lsl 2
    adr x4, t_bw_names
    ldr x0, [x4, x8, lsl 3]
    mov x1, x21
    mov x2, x22
    mov x3, x23
    mov x4, x25
    mov x5, 0
    bl out_v3
    b .d_yes

.d7j_int:
    // Search t_i3 for matching (u, op5)
    adr x8, t_i3
.d7j_ilp:
    ldr x0, [x8]
    cbz x0, .d7j_fp
    ldr x9, [x8, 8]
    and x10, x9, 0x1f
    cmp x10, x7
    b.ne .d7j_inx
    ubfx x11, x9, 8, 1
    cmp x11, x26
    b.eq .d7j_ihit
.d7j_inx:
    add x8, x8, 16
    b .d7j_ilp
.d7j_ihit:
    cmp x27, 3
    b.ne .d7j_imsk
    cbz x25, .d_no              // .1d (sz=3, Q=0) is unallocated for vector 3-same
.d7j_imsk:
    ubfx x10, x9, 16, 4         // sz_mask
    lsr x10, x10, x27
    tbz x10, 0, .d_no
.d7j_iok:
    mov x1, x21
    mov x2, x22
    mov x3, x23
    mov x4, x25
    mov x5, x27
    bl out_v3
    b .d_yes

.d7j_fp:
    ubfx x12, x27, 1, 1         // sz_hi
    and x13, x27, 1             // sz_lo
    add x13, x13, 2             // fsz (2 or 3)
    adr x8, t_f3
.d7j_flp:
    ldr x0, [x8]
    cbz x0, .d7j_fhm
    ldr x9, [x8, 8]
    and x10, x9, 0x1f
    cmp x10, x7
    b.ne .d7j_fnx
    ubfx x11, x9, 16, 1
    cmp x11, x26
    b.ne .d7j_fnx
    ubfx x11, x9, 8, 1
    cmp x11, x12
    b.eq .d7j_fhit
.d7j_fnx:
    add x8, x8, 16
    b .d7j_flp
.d7j_fhm:
    // FHM vector: (U=0, op5=0x1d) -> fmlal/fmlsl; (U=1, op5=0x19) -> fmlal2/fmlsl2; sz in {0, 2}
    tbnz x27, 0, .d_no          // sz_lo must be 0
    cbnz x26, .d7j_fhm2
    cmp x7, 0x1d
    b.ne .d_no
    adr x0, m_fmlal
    adr x1, m_fmlsl
    b .d7j_fhm_e
.d7j_fhm2:
    cmp x7, 0x19
    b.ne .d_no
    adr x0, m_fmlal2
    adr x1, m_fmlsl2
.d7j_fhm_e:
    cmp x27, 0
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, x25
    mov x2, 2                   // 2s/4s
    bl out_vreg
    bl a64_dis.out_comma
    cbnz x25, .d7j_fhm_4h
    mov w0, 'v'
    bl sys.out_push_byte
    mov x0, x22
    bl sys.out_dec
    mov w0, '.'
    bl sys.out_push_byte
    adr x0, s_2h
    bl sys.out_cstr
    bl a64_dis.out_comma
    mov w0, 'v'
    bl sys.out_push_byte
    mov x0, x23
    bl sys.out_dec
    mov w0, '.'
    bl sys.out_push_byte
    adr x0, s_2h
    bl sys.out_cstr
    b .d_yes
.d7j_fhm_4h:
    mov x0, x22
    mov x1, 0
    mov x2, 1                   // 4h
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x23
    mov x1, 0
    mov x2, 1                   // 4h
    bl out_vreg
    b .d_yes
.d7j_fhit:
    cmp x13, 3
    b.ne .d7j_fok
    cbz x25, .d_no              // .1d (fsz=3, Q=0) is unallocated for vector FP 3-same
.d7j_fok:
    mov x1, x21
    mov x2, x22
    mov x3, x23
    mov x4, x25
    mov x5, x13
    bl out_v3
    b .d_yes

    // 7k. Vector 3-different (long / wide / narrow + *2): (w & 0x9F200C00) == 0x0E200000
.d7k:
    movz x4, 0x0c00
    movk x4, 0x9f20, lsl 16
    and x5, x19, x4
    movz x6, 0x0e20, lsl 16
    cmp x5, x6
    b.ne .d_no
    ubfx x7, x19, 12, 4         // op4
    // PMULL/PMULL2 64x64->128: U=0, sz=3, op4=0xe
    cbnz x26, .d7k_scan
    cmp x27, 3
    b.ne .d7k_scan
    cmp x7, 0xe
    b.ne .d7k_scan
    adr x0, m_pmull
    adr x1, m_pmull2
    cmp x25, 0
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, 'v'
    bl sys.out_push_byte
    mov x0, x21
    bl sys.out_dec
    mov w0, '.'
    bl sys.out_push_byte
    adr x0, s_1q
    bl sys.out_cstr
    bl a64_dis.out_comma
    mov x0, x22
    mov x1, x25
    mov x2, 3                   // 1d/2d
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x23
    mov x1, x25
    mov x2, 3                   // 1d/2d
    bl out_vreg
    b .d_yes
.d7k_scan:
    adr x8, t_3diff
.d7k_lp:
    ldr x0, [x8]
    cbz x0, .d_no
    ldr x9, [x8, 16]
    and x10, x9, 15
    cmp x10, x7
    b.ne .d7k_nx
    ubfx x10, x9, 8, 1
    cmp x10, x26
    b.eq .d7k_hit
.d7k_nx:
    add x8, x8, 24
    b .d7k_lp
.d7k_hit:
    ubfx x10, x9, 16, 4         // sz_mask
    lsr x10, x10, x27
    tbz x10, 0, .d_no
    ldr x1, [x8, 8]
    cmp x25, 0
    csel x0, x1, x0, ne
    ubfx x10, x9, 24, 2         // kind: 0=long, 1=wide, 2=narrow
    str x10, [sp, -16]!
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    ldr x10, [sp], 16
    cbz x10, .d7k_long
    cmp x10, 1
    b.eq .d7k_wide
    // Narrow: d=(Q, sz), n=(1, sz+1), m=(1, sz+1)
    mov x0, x21
    mov x1, x25
    mov x2, x27
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x22
    mov x1, 1
    add x2, x27, 1
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x23
    mov x1, 1
    add x2, x27, 1
    bl out_vreg
    b .d_yes
.d7k_long:
    // Long: d=(1, sz+1), n=(Q, sz), m=(Q, sz)
    mov x0, x21
    mov x1, 1
    add x2, x27, 1
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x22
    mov x1, x25
    mov x2, x27
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x23
    mov x1, x25
    mov x2, x27
    bl out_vreg
    b .d_yes
.d7k_wide:
    // Wide: d=(1, sz+1), n=(1, sz+1), m=(Q, sz)
    mov x0, x21
    mov x1, 1
    add x2, x27, 1
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x22
    mov x1, 1
    add x2, x27, 1
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x23
    mov x1, x25
    mov x2, x27
    bl out_vreg

.d_yes:
    mov x0, 1
    b .d_ret
.d_no:
    mov x0, 0
.d_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret

.sdq_ch:   byte "sdq"
.sdh_ch:   byte "sd?h"
.bhsdq_ch: byte "bhsdq"
.s_cm_z:   byte ", 0.0", 0
.s_cm_0:   byte ", 0", 0
align 8
.fma_names: qword m_fmadd, m_fmsub, m_fnmadd, m_fnmsub
.d4_ld_names:  qword m_ld1, m_ld2, m_ld3, m_ld4
.d4_st_names:  qword m_st1, m_st2, m_st3, m_st4
.d4_ldr_names: qword m_ld1r, m_ld2r, m_ld3r, m_ld4r
.d7_aes_names: qword m_aese, m_aesd, m_aesmc, m_aesimc
.d7_sha3_names: qword m_sha1c, m_sha1p, m_sha1m, 0, m_sha256h, m_sha256h2
.sf1_names:
    qword m_fmov, m_fabs, m_fneg, m_fsqrt, 0, 0, 0, 0
    qword m_frintn, m_frintp, m_frintm, m_frintz, m_frinta, 0, m_frintx, m_frinti
    qword m_frint32z, m_frint32x, m_frint64z, m_frint64x
