# Differential test spec for src/sys.asm:i128_cmp
routine i128_cmp
source src/sys.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/sys_env.asm" as sapphire
ref_aapcs64 tests/difftest/ref/sys_a64.asm
ref_const import "tests/difftest/fixtures/sys_env.asm" as sapphire

arg a_lo u64
arg a_hi u64
arg b_lo u64
arg b_hi u64
compare ret0
case eq     a_lo=5                  a_hi=0                  b_lo=5                  b_hi=0                  expect ret0=0
case lt_lo  a_lo=4                  a_hi=0                  b_lo=5                  b_hi=0                  expect ret0=-1
case gt_lo  a_lo=0x8000000000000000 a_hi=0                  b_lo=5                  b_hi=0                  expect ret0=1
case lt_hi  a_lo=0                  a_hi=0xffffffffffffffff b_lo=0                  b_hi=0                  expect ret0=-1
case gt_hi  a_lo=0                  a_hi=1                  b_lo=0xffffffffffffffff b_hi=0                  expect ret0=1
