# Differential test spec for src/sys.asm:str_has_char
routine str_has_char
source src/sys.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/sys_env.asm" as sapphire
ref_aapcs64 tests/difftest/ref/sys_a64.asm
ref_const import "tests/difftest/fixtures/sys_env.asm" as sapphire

arg s cstr
arg ch u64
compare ret0
case found  s="sys.alloc" ch='.' expect ret0=1
case miss   s="sys_alloc" ch='.' expect ret0=0
case empty  s=""          ch='a' expect ret0=0
