# Differential test spec for src/sys.asm:is_valid_ident
routine is_valid_ident
source src/sys.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/sys_env.asm" as sapphire
ref_aapcs64 tests/difftest/ref/sys_a64.asm
ref_const import "tests/difftest/fixtures/sys_env.asm" as sapphire

arg s cstr
compare ret0
case empty  s=""          expect ret0=0
case single s="a"         expect ret0=1
case under  s="_foo_123"  expect ret0=1
case dig1   s="1abc"      expect ret0=0
case badmid s="abc-def"   expect ret0=0
case badend s="abc!"      expect ret0=0
