# Differential test spec for src/sys.asm:tolower_char
routine tolower_char
source src/sys.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/sys_env.asm" as sapphire
ref_aapcs64 tests/difftest/ref/sys_a64.asm
ref_const import "tests/difftest/fixtures/sys_env.asm" as sapphire

arg ch u64
compare ret0
case upper_A ch='A' expect ret0='a'
case upper_Z ch='Z' expect ret0='z'
case lower_a ch='a' expect ret0='a'
case digit_0 ch='0' expect ret0='0'
case at_sign ch='@' expect ret0='@'
case bracket ch='[' expect ret0='['
