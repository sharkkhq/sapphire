# Differential test spec for src/a64_simd.asm:lookup_tbl
routine lookup_tbl
source src/a64_simd.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble include once "tests/difftest/fixtures/wp19_kyogre_env.asm" as kyogre
preamble include once "tests/difftest/fixtures/wp19_elf_consts.asm" as elf64_obj
preamble include once "src/sys.asm" as sys
preamble include once "src/ieee.asm" as ieee
preamble include once "tests/difftest/fixtures/wp19_lexer_stub.asm" as lexer
preamble include once "tests/difftest/fixtures/wp19_core_stub.asm" as core
preamble include once "tests/difftest/fixtures/wp19_expr_stub.asm" as expr
preamble include once "tests/difftest/fixtures/wp19_a64_enc_stub.asm" as a64_enc
preamble include once "tests/difftest/fixtures/wp19_a64_dis_stub.asm" as a64_dis
ref_aapcs64 tests/difftest/ref/a64_simd_a64.asm
ref_const pin state @ sysv_x64:r15, aapcs64:x28
ref_const include once "tests/difftest/fixtures/wp19_kyogre_env.asm" as kyogre
ref_const include once "tests/difftest/fixtures/wp19_elf_consts.asm" as elf64_obj
ref_const include once "src/sys.asm" as sys
ref_const include once "src/ieee.asm" as ieee
ref_const include once "tests/difftest/fixtures/wp19_lexer_stub.asm" as lexer
ref_const include once "tests/difftest/fixtures/wp19_core_stub.asm" as core
ref_const include once "tests/difftest/fixtures/wp19_expr_stub.asm" as expr
ref_const include once "tests/difftest/fixtures/wp19_a64_enc_stub.asm" as a64_enc
ref_const include once "tests/difftest/fixtures/wp19_a64_dis_stub.asm" as a64_dis

arg key cstr
arg tbl struct
aux k1 cstr
aux k2 cstr
compare ret0
compare ret1

case hit1 key="fadd" tbl=u64(@ptr:k1),u64(0x11),u64(@ptr:k2),u64(0x22),u64(0),u64(0) k1="fadd" k2="fsub"
case hit2 key="fsub" tbl=u64(@ptr:k1),u64(0x11),u64(@ptr:k2),u64(0x22),u64(0),u64(0) k1="fadd" k2="fsub"
case miss key="fmul" tbl=u64(@ptr:k1),u64(0x11),u64(@ptr:k2),u64(0x22),u64(0),u64(0) k1="fadd" k2="fsub"
