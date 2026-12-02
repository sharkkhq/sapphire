# Differential test spec for WP0-A recipes:
# addr.near, addr_stack, invoke_ind (via fn-pointer table), tail_invoke, tail_invoke_ind

routine dispatch_ind
source tests/difftest/fixtures/dispatch_ind.asm

arg op u64
arg a u64
arg b u64

compare ret0

case add_basic      op=0  a=17          b=25          expect ret0=42
case add_wrap       op=0  a=0xffffffff  b=1           expect ret0=0x100000000
case sub_basic      op=1  a=100         b=58          expect ret0=42
case sub_underflow  op=1  a=0           b=1           expect ret0=0xffffffffffffffff
case tail_invoke    op=2  a=12          b=20          expect ret0=42
case tail_zero      op=2  a=0           b=0           expect ret0=10
case tail_ind       op=3  a=0x55        b=15          expect ret0=0x26
case tail_ind_wrap  op=7  a=0xff        b=0           expect ret0=0x9b
