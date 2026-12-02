# Differential test for portable logical immediates (&=, |=, ~=, 64-bit & :32)
routine op_log_imm
source tests/difftest/fixtures/core_ops_ext_diff.asm

arg a u64
arg b u64
compare ret0

case zero     a=0                  b=0                  expect ret0=0x8f0f0f88
case neg_ones a=0xffffffffffffffff b=0xffffffffffffffff expect ret0=0xfffffffff0f0f000
case high_bit a=0x8000000000000007 b=0x80000080         expect ret0=0x800000000f0f0f08

generate count=32 seed=101
