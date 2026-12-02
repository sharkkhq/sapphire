# Differential test for portable unary in-place (-d, ~d, 64-bit & :32)
routine op_unary
source tests/difftest/fixtures/core_ops_ext_diff.asm

arg a u64
arg b u64
compare ret0

case zero     a=0                  b=0                  expect ret0=0xffffffffffffffff
case one_one  a=1                  b=1                  expect ret0=0x0000000100000001
case min_i32  a=0x80000000         b=0xffffffff00000000 expect ret0=0xffffffffffffffff

generate count=32 seed=103
