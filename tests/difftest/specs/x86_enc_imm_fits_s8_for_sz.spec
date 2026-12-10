# Differential test spec for src/x86_enc.asm:imm_fits_s8_for_sz
routine imm_fits_s8_for_sz
source src/x86_enc.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble include once "tests/difftest/fixtures/wp18b_sapphire_env.asm" as sapphire
preamble include once "tests/difftest/fixtures/wp16_elf_consts.asm" as elf64_obj
preamble include once "src/sys.asm" as sys
preamble include once "tests/difftest/fixtures/wp18b_lexer_stub.asm" as lexer
preamble include once "tests/difftest/fixtures/wp18b_core_stub.asm" as core
preamble include once "tests/difftest/fixtures/wp16_expr_stub.asm" as expr
preamble include once "tests/difftest/fixtures/wp16_x86_simd_stub.asm" as x86_simd
ref_aapcs64 tests/difftest/ref/x86_enc_a64.asm
ref_const pin state @ sysv_x64:r15, aapcs64:x28
ref_const include once "tests/difftest/fixtures/wp18b_sapphire_env.asm" as sapphire
ref_const include once "tests/difftest/fixtures/wp16_elf_consts.asm" as elf64_obj
ref_const include once "src/sys.asm" as sys
ref_const include once "tests/difftest/fixtures/wp18b_lexer_stub.asm" as lexer
ref_const include once "tests/difftest/fixtures/wp18b_core_stub.asm" as core
ref_const include once "tests/difftest/fixtures/wp16_expr_stub.asm" as expr
ref_const include once "tests/difftest/fixtures/wp16_x86_simd_stub.asm" as x86_simd

arg lo u64
arg flags u64
arg op_sz u64
compare ret0

case s64_zero   lo=0 flags=0 op_sz=8
case s64_127    lo=127 flags=0 op_sz=8
case s64_128    lo=128 flags=0 op_sz=8
case s64_m128   lo=0xffffffffffffff80 flags=0 op_sz=8
case s64_m129   lo=0xffffffffffffff7f flags=0 op_sz=8
case s32_wrap   lo=0xffffffff flags=0 op_sz=4
case s16_wrap   lo=0xff80 flags=0 op_sz=2
case s16_no     lo=0xff7f flags=0 op_sz=2
case ldep       lo=1 flags=2 op_sz=8
case unres      lo=1 flags=4 op_sz=8
