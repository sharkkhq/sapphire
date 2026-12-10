# Differential test spec for src/sys.asm:is_ident_char
routine is_ident_char
source src/sys.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/sys_env.asm" as sapphire
ref_aapcs64 tests/difftest/ref/sys_a64.asm
ref_const import "tests/difftest/fixtures/sys_env.asm" as sapphire

arg ch u64
compare ret0
case dig0  ch='0' expect ret0=1
case dig9  ch='9' expect ret0=1
case under ch='_' expect ret0=1
case loZ   ch='z' expect ret0=1
case slash ch='/' expect ret0=0
case colon ch=':' expect ret0=0
