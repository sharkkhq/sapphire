# Differential test spec for src/x86_simd.asm:check_imm8
routine check_imm8
source tests/difftest/fixtures/wp17_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp17_ref_a64.asm

arg val u64
compare ret0
compare ret1

case zero    val=0
case pos_255 val=255
case neg_1   val=0xffffffffffffffff
case neg_128 val=0xffffffffffffff80
case neg_129 val=0xffffffffffffff7f
case pos_256 val=256
case big     val=0x12345678
