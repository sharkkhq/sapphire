# Differential test spec for src/x86_enc.asm:parse_reg
routine parse_reg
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

arg name cstr
compare ret0
compare ret1

case al     name="al"
case spl    name="spl"
case r15b   name="r15b"
case ah     name="ah"
case bh     name="bh"
case ax     name="ax"
case r8w    name="r8w"
case eax    name="eax"
case R12D   name="R12D"
case rax    name="rax"
case R15    name="R15"
case fs     name="fs"
case cr3    name="cr3"
case cr8    name="cr8"
case dr7    name="dr7"
case rip    name="rip"
case xmm0   name="xmm0"
case ymm15  name="ymm15"
case zmm0   name="zmm0"
case zmm31  name="zmm31"
case zmm01  name="zmm01"
case zmm32  name="zmm32"
case k0     name="k0"
case k7     name="k7"
case k8     name="k8"
case mm0    name="mm0"
case mm7    name="mm7"
case st0    name="st0"
case st7    name="st7"
case foo    name="foo"
