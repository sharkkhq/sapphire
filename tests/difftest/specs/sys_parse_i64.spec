# Differential test spec for src/sys.asm:parse_i64
routine parse_i64
source src/sys.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/sys_env.asm" as sapphire
ref_aapcs64 tests/difftest/ref/sys_a64.asm
ref_const import "tests/difftest/fixtures/sys_env.asm" as sapphire

arg s cstr
compare ret0
compare ret1
case empty  s=""          expect ret0=0    expect ret1=0
case pos    s="123"       expect ret0=123  expect ret1=1
case neg    s="-42"       expect ret0=-42  expect ret1=1
case neghex s="-0x10"     expect ret0=-16  expect ret1=1
case dash   s="-"         expect ret0=0    expect ret1=0
case bad    s="-12x"      expect ret0=0    expect ret1=0
