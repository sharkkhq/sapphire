# Differential test spec for src/sys.asm:i128_fits_unsigned
routine i128_fits_unsigned
source src/sys.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/sys_env.asm" as sapphire
ref_aapcs64 tests/difftest/ref/sys_a64.asm
ref_const import "tests/difftest/fixtures/sys_env.asm" as sapphire

arg lo u64
arg hi u64
arg bits u64
compare ret0
case u8_max  lo=255                hi=0                  bits=8  expect ret0=1
case u8_ovf  lo=256                hi=0                  bits=8  expect ret0=0
case u64_max lo=0xffffffffffffffff hi=0                  bits=64 expect ret0=1
case neg     lo=0xffffffffffffffff hi=0xffffffffffffffff bits=64 expect ret0=0
