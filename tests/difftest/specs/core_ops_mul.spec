# Differential test for portable low-half multiply (*=, 64-bit & :32)
routine op_mul
source tests/difftest/fixtures/core_ops_ext_diff.asm

arg a u64
arg b u64
compare ret0

case zero     a=0                  b=12345              expect ret0=0
case small    a=7                  b=6                  expect ret0=84
case neg_wrap a=0xffffffffffffffff b=3                  expect ret0=0x00000000fffffffa
case high32   a=0x100000003        b=0x200000005        expect ret0=0x0000000b0000001e

generate count=32 seed=102
