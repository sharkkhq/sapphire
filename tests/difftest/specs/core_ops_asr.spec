# Differential test for portable arithmetic right shift (>>>=, 64-bit & :32)
routine op_asr
source tests/difftest/fixtures/core_ops_ext_diff.asm

arg a u64
arg b u64
compare ret0

case zero     a=0                  b=0                  expect ret0=0
case neg_one  a=0xffffffffffffffff b=0xffffffffffffffff expect ret0=0xffffffff00000001
case min_i64  a=0x8000000000000000 b=0x80000000         expect ret0=0xbfffffff03ffffff
case pos_vals a=0x0000000000000040 b=0x0000000000000060 expect ret0=0x23

generate count=32 seed=104
