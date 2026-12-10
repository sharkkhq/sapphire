# Differential test spec for src/sys.asm:parse_u64
routine parse_u64
source src/sys.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/sys_env.asm" as sapphire
ref_aapcs64 tests/difftest/ref/sys_a64.asm
ref_const import "tests/difftest/fixtures/sys_env.asm" as sapphire

arg s cstr
compare ret0
compare ret1
case empty  s=""                   expect ret0=0                  expect ret1=0
case zero   s="0"                  expect ret0=0                  expect ret1=1
case dec42  s="42"                 expect ret0=42                 expect ret1=1
case decmax s="18446744073709551615" expect ret0=0xffffffffffffffff expect ret1=1
case hexlo  s="0xdeadbeef"         expect ret0=0xdeadbeef         expect ret1=1
case hexhi  s="0X1A2B3C"           expect ret0=0x1a2b3c           expect ret1=1
case hexbad s="0x"                 expect ret0=0                  expect ret1=0
case hexinv s="0x12g4"             expect ret0=0                  expect ret1=0
case decinv s="12a4"               expect ret0=0                  expect ret1=0
