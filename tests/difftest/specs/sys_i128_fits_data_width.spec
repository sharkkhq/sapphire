# Differential test spec for src/sys.asm:i128_fits_data_width
routine i128_fits_data_width
source src/sys.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/sys_env.asm" as sapphire
ref_aapcs64 tests/difftest/ref/sys_a64.asm
ref_const import "tests/difftest/fixtures/sys_env.asm" as sapphire

arg lo u64
arg hi u64
arg bits u64
compare ret0
case w8_umax  lo=255                hi=0                  bits=8  expect ret0=1
case w8_ovf   lo=256                hi=0                  bits=8  expect ret0=0
case w8_smin  lo=0xffffffffffffff80 hi=0xffffffffffffffff bits=8  expect ret0=1
case w8_sudf  lo=0xffffffffffffff7f hi=0xffffffffffffffff bits=8  expect ret0=0
case w64_umax lo=0xffffffffffffffff hi=0                  bits=64 expect ret0=1
case w64_smin lo=0x8000000000000000 hi=0xffffffffffffffff bits=64 expect ret0=1
case w64_sudf lo=0x7fffffffffffffff hi=0xffffffffffffffff bits=64 expect ret0=0
