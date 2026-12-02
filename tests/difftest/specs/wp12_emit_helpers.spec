# Differential test spec for src/frames.asm:emit_synth_str, emit_a64_pair, emit_a64_single, emit_prefix_u64, emit_prefix_str, emit_x64_xmm
routine w_emit_helpers
source tests/difftest/fixtures/wp12/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp12/ref_a64.asm

arg which u64
arg arch u64
arg out outbuf
aux st struct
pin_state st
compare ret0
compare mem out[0:256]
case synth_a64 which=0 arch=1 out=zero(256) st=zero(1024)
case synth_x64 which=0 arch=0 out=zero(256) st=zero(1024)
case pair_off which=1 arch=1 out=zero(256) st=zero(1024)
case pair_pre which=2 arch=1 out=zero(256) st=zero(1024)
case pair_post which=3 arch=1 out=zero(256) st=zero(1024)
case single_d which=4 arch=1 out=zero(256) st=zero(1024)
case pfx_u64 which=5 arch=1 out=zero(256) st=zero(1024)
case pfx_str which=6 arch=0 out=zero(256) st=zero(1024)
case xmm_st0 which=7 arch=0 out=zero(256) st=zero(1024)
case xmm_st16 which=8 arch=0 out=zero(256) st=zero(1024)
case xmm_ld0 which=9 arch=0 out=zero(256) st=zero(1024)
case xmm_ld16 which=10 arch=0 out=zero(256) st=zero(1024)
