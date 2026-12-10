# Differential test spec for src/a64_dis.asm:disasm_one
# Covers disasm_sys_br, disasm_dp_imm, disasm_dp_reg, disasm_ldst, and out_unknown.
routine disasm_one
source src/a64_dis.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/wp18a_sapphire_env.asm" as sapphire
preamble include once "tests/difftest/fixtures/wp18a_sys_stub.asm" as sys
preamble include once "tests/difftest/fixtures/wp18a_a64_enc_stub_pic.asm" as a64_enc
preamble include once "tests/difftest/fixtures/wp18a_a64_simd_stub.asm" as a64_simd
ref_aapcs64 tests/difftest/ref/a64_dis_a64.asm
ref_const pin state @ sysv_x64:r15, aapcs64:x28
ref_const import "tests/difftest/fixtures/wp18a_sapphire_env.asm" as sapphire
ref_const include once "tests/difftest/fixtures/wp18a_sys_stub.asm" as sys
ref_const include once "tests/difftest/fixtures/wp18a_a64_enc_stub.asm" as a64_enc
ref_const include once "tests/difftest/fixtures/wp18a_a64_simd_stub.asm" as a64_simd

arg insn u64
arg pc u64
aux st struct
aux out outbuf
pin_state st
compare mem st[32:40]
compare mem out[0:64]

# Section 1 & 2: disasm_sys_br
case nop       insn=0xd503201f pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case pauth_fx  insn=0xd65f0bff pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case wfet      insn=0xd5031003 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case udf       insn=0x00001234 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case hint      insn=0xd50321ff pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case dmb_ish   insn=0xd5033bbf pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case msr_ps    insn=0xd50342df pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case dc_cvac   insn=0xd50b7a21 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case sys_gen   insn=0xd5087100 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case mrs_nzcv  insn=0xd53b4200 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case svc0      insn=0xd4000001 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case ret       insn=0xd65f03c0 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case braa      insn=0xd71f0843 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case bl_neg    insn=0x97fffffe pc=0x4000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case b_eq      insn=0x54000040 pc=0x4000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case cbnz      insn=0xb5000081 pc=0x4000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case tbz       insn=0xb6180042 pc=0x4000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case adrp      insn=0x90000020 pc=0x4123 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)

# Section 3: disasm_dp_imm
case mov_sp    insn=0x910003fd pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case cmp_imm   insn=0xf140043f pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case and_imm   insn=0x92401c20 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case orr_mov   insn=0xb2001fe0 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case movz_al   insn=0xd2a24683 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case movn_al   insn=0x92800001 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case movk      insn=0xf2aace03 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case ubfx      insn=0xd3452420 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case bfc       insn=0xb37c0fe0 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case ror_imm   insn=0x93c11420 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)

# Section 4: disasm_dp_reg
case mov_reg   insn=0xaa0103e0 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case tst_reg   insn=0xea020c3f pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case add_sh    insn=0x8b010c04 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case add_ext   insn=0x8b214fe0 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case ngc       insn=0xda0103e0 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case cset      insn=0x9a9f07e1 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case csel      insn=0x9a92c220 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case ccmp_imm  insn=0xfa430824 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case udiv      insn=0x9ac3094b pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case crc32x    insn=0x9ac24c20 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case pacia     insn=0xdac10020 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case clz       insn=0xdac01232 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case madd      insn=0x9b00052a pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case smull     insn=0x9b227c20 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case umulh     insn=0x9bc27c20 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)

# Section 5: disasm_ldst + out_unknown
case ldr_lit   insn=0x58000040 pc=0x2000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case stp_pre   insn=0xa9bf7bfd pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case ldp_post  insn=0xa8c17bfd pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case ldapr     insn=0xf8bfc020 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case ldraa     insn=0xf8201c20 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case ldaddal   insn=0xf8e20020 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case staddl    insn=0xf862003f pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case ldr_uoff  insn=0xf94007b3 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case ldr_roff  insn=0xf8637bb4 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case ldur      insn=0xf85f83b5 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case ldtrh     insn=0x78404820 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case prfm_uoff insn=0xf9800420 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case ldaxr     insn=0xc85fffa6 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case stlxr     insn=0xc817ffa6 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case casal     insn=0xc8e2fc20 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case caspal    insn=0x48e2fc20 pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
case unknown   insn=0xffffffff pc=0x1000 st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(56) out=zero(128)
