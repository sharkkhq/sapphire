# Differential test for portable register sign/zero extensions (sext8/16/32, zext8/16)
routine op_extend
source tests/difftest/fixtures/core_ops_ext_diff.asm

arg a u64
arg b u64
compare ret0

case zero     a=0                  b=0                  expect ret0=0
case sign8    a=0x80               b=0x80               expect ret0=0x0000000100000080
case sign16   a=0x8000             b=0x8000             expect ret0=0x0000000100000000
case sign32   a=0x80000000         b=0x00000000         expect ret0=0xffffffff80000000
case all_ff   a=0xffffffffffffffff b=0xffffffffffffffff expect ret0=0x00000000000100ff

generate count=32 seed=105
