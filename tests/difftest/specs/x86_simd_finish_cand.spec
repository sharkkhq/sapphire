# Differential test spec for src/x86_simd.asm:finish_cand
routine finish_cand
source tests/difftest/fixtures/wp17_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp17_ref_a64.asm

arg es struct
arg best struct
aux st struct
aux tmp outbuf
pin_state st
compare ret0
compare ret1
compare mem best[0:32]

case emms_0f77 es=u64(64),zero(32),u64(2),u64(0x770f),zero(72) best=zero(32) st=zero(88),u64(@ptr:tmp),zero(1104) tmp=zero(4096)
case nop_66    es=u64(64),zero(16),u64(0x6600),zero(8),u64(2),u64(0x580f),zero(72) best=zero(32) st=zero(88),u64(@ptr:tmp),zero(1104) tmp=zero(4096)
