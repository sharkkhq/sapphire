# Differential test spec for src/a64_simd.asm:disasm_fp_simd (exercises all 7 disasm_* helpers)
routine disasm_fp_simd
source src/a64_simd.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble include once "tests/difftest/fixtures/wp19_sapphire_env.asm" as sapphire
preamble include once "tests/difftest/fixtures/wp19_elf_consts.asm" as elf64_obj
preamble include once "src/sys.asm" as sys
preamble import "src/ieee.hydro" as ieee
preamble include once "src/ieee.hydro" as ieee
preamble emit ieee.text
preamble include once "tests/difftest/fixtures/wp19_lexer_stub.asm" as lexer
preamble include once "tests/difftest/fixtures/wp19_core_stub.asm" as core
preamble include once "tests/difftest/fixtures/wp19_expr_stub.asm" as expr
preamble include once "tests/difftest/fixtures/wp19_a64_enc_stub.asm" as a64_enc
preamble include once "tests/difftest/fixtures/wp19_a64_dis_stub.asm" as a64_dis
ref_aapcs64 tests/difftest/ref/a64_simd_a64.asm
ref_const pin state @ sysv_x64:r15, aapcs64:x28
ref_const include once "tests/difftest/fixtures/wp19_sapphire_env.asm" as sapphire
ref_const include once "tests/difftest/fixtures/wp19_elf_consts.asm" as elf64_obj
ref_const include once "src/sys.asm" as sys
ref_const include once "tests/difftest/ref/ieee_a64.asm" as ieee
ref_const include once "tests/difftest/fixtures/wp19_lexer_stub.asm" as lexer
ref_const include once "tests/difftest/fixtures/wp19_core_stub.asm" as core
ref_const include once "tests/difftest/fixtures/wp19_expr_stub.asm" as expr
ref_const include once "tests/difftest/fixtures/wp19_a64_enc_stub.asm" as a64_enc
ref_const include once "tests/difftest/fixtures/wp19_a64_dis_stub.asm" as a64_dis

arg word u64
arg pc u64
aux st struct
aux out outbuf
pin_state st
compare ret0
compare mem st[32:40]
compare mem out[0:48]

case lit_s     word=0x1c000400 pc=0x401000 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(168) out=zero(64)
case ldp_q     word=0xacc114c4 pc=0x401004 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(168) out=zero(64)
case ldr_q_reg word=0x3ce57887 pc=0x401008 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(168) out=zero(64)
case ld1_multi word=0x4cdfa000 pc=0x40100c st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(168) out=zero(64)
case ld2_lane  word=0x0de39042 pc=0x401010 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(168) out=zero(64)
case fadd_s    word=0x1e222820 pc=0x401014 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(168) out=zero(64)
case fmadd_s   word=0x1f020c20 pc=0x401018 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(168) out=zero(64)
case fmov_imm  word=0x1e709001 pc=0x40101c st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(168) out=zero(64)
case scvtf_fix word=0x1e02e020 pc=0x401020 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(168) out=zero(64)
case aese      word=0x4e284820 pc=0x401024 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(168) out=zero(64)
case eor3      word=0xce051883 pc=0x401028 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(168) out=zero(64)
case ext       word=0x6e023820 pc=0x40102c st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(168) out=zero(64)
case tbl       word=0x4e032020 pc=0x401030 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(168) out=zero(64)
case movi_2d   word=0x6f02e6a5 pc=0x401034 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(168) out=zero(64)
case shl_4s    word=0x4f255420 pc=0x401038 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(168) out=zero(64)
case sdot_idx  word=0x4f91ea0f pc=0x40103c st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(168) out=zero(64)
case addv_b    word=0x4e31b820 pc=0x401040 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(168) out=zero(64)
case fabs_4s   word=0x4ea0fab4 pc=0x401044 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(168) out=zero(64)
case fadd_4s   word=0x4e22d420 pc=0x401048 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(168) out=zero(64)
case saddl_8h  word=0x0e220020 pc=0x40104c st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(168) out=zero(64)
case not_fp    word=0xd503201f pc=0x401050 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(168) out=zero(64)
