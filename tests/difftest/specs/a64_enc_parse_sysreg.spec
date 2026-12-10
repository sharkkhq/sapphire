# Differential test spec for src/a64_enc.asm:parse_sysreg
routine parse_sysreg
source src/a64_enc.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble include once "tests/difftest/fixtures/wp18b_sapphire_env.asm" as sapphire
preamble include once "tests/difftest/fixtures/wp18b_elf_consts.asm" as elf64_obj
preamble include once "src/sys.asm" as sys
preamble include once "tests/difftest/fixtures/wp18b_lexer_stub.asm" as lexer
preamble include once "tests/difftest/fixtures/wp18b_core_stub.asm" as core
preamble include once "tests/difftest/fixtures/wp9_expr_stub.asm" as expr
preamble include once "tests/difftest/fixtures/wp18b_a64_simd_stub.asm" as a64_simd
ref_aapcs64 tests/difftest/ref/a64_enc_a64.asm
ref_const pin state @ sysv_x64:r15, aapcs64:x28
ref_const include once "tests/difftest/fixtures/wp18b_sapphire_env.asm" as sapphire
ref_const include once "tests/difftest/fixtures/wp18b_elf_consts.asm" as elf64_obj
ref_const include once "src/sys.asm" as sys
ref_const include once "tests/difftest/fixtures/wp18b_lexer_stub.asm" as lexer
ref_const include once "tests/difftest/fixtures/wp18b_core_stub.asm" as core
ref_const include once "tests/difftest/fixtures/wp9_expr_stub.asm" as expr
ref_const include once "tests/difftest/fixtures/wp18b_a64_simd_stub.asm" as a64_simd

arg s cstr
compare ret0
compare ret1

case nzcv    s="nzcv"
case tpidr   s="TPIDR_EL0"
case dbg0    s="dbgbvr0_el1"
case dbg15   s="dbgwcr15_el1"
case dbgbad  s="dbgbvr16_el1"
case pmc0    s="pmevcntr0_el0"
case pmt30   s="pmevtyper30_el0"
case gen_ok  s="S3_3_C13_C0_2"
case gen_lo  s="s2_0_c0_c0_0"
case gen_hi  s="s3_7_c15_c15_7"
case gen_bad s="s1_0_c0_c0_0"
case unknown s="not_a_sysreg"
