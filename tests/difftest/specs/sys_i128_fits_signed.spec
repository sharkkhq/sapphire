# Differential test spec for src/sys.asm:i128_fits_signed
routine i128_fits_signed
source src/sys.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/sys_env.asm" as sapphire
ref_aapcs64 tests/difftest/ref/sys_a64.asm
ref_const import "tests/difftest/fixtures/sys_env.asm" as sapphire

arg lo u64
arg hi u64
arg bits u64
compare ret0
case s8_max   lo=127                hi=0                  bits=8  expect ret0=1
case s8_ovf   lo=128                hi=0                  bits=8  expect ret0=0
case s8_min   lo=0xffffffffffffff80 hi=0xffffffffffffffff bits=8  expect ret0=1
case s8_udf   lo=0xffffffffffffff7f hi=0xffffffffffffffff bits=8  expect ret0=0
case s64_max  lo=0x7fffffffffffffff hi=0                  bits=64 expect ret0=1
case s64_ovf  lo=0x8000000000000000 hi=0                  bits=64 expect ret0=0
case s64_min  lo=0x8000000000000000 hi=0xffffffffffffffff bits=64 expect ret0=1
case s64_udf  lo=0x7fffffffffffffff hi=0xffffffffffffffff bits=64 expect ret0=0
case bad_hi   lo=0                  hi=1                  bits=64 expect ret0=0
