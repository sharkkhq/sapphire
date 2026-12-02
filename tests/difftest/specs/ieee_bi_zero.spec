# Differential test spec for src/ieee.asm:bi_zero
routine bi_zero
source tests/difftest/fixtures/wp2_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp2_ref_a64.asm

arg p outbuf
compare mem p
case all_ff  p=fill(256,0xff) expect mem:p=zero(256)
case pattern p=fill(256,0xa5) expect mem:p=zero(256)
case already p=zero(256)      expect mem:p=zero(256)
