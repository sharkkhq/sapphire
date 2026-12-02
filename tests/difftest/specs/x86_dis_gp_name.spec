# Differential test spec for src/x86_dis.asm:gp_name
routine gp_name_wrap
source tests/difftest/fixtures/wp15_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp15_ref_a64.asm

arg sz u64
arg idx u64
arg rex u64
arg out outbuf
compare ret0
compare mem out[0:16]

case b1_al    sz=1 idx=0  rex=0 out=zero(16) expect ret0=2
case b1_ah    sz=1 idx=4  rex=0 out=zero(16) expect ret0=2
case b1_bh    sz=1 idx=7  rex=0 out=zero(16) expect ret0=2
case b1_spl   sz=1 idx=4  rex=1 out=zero(16) expect ret0=3
case b1_r15b  sz=1 idx=15 rex=1 out=zero(16) expect ret0=4
case b2_ax    sz=2 idx=0  rex=0 out=zero(16) expect ret0=2
case b2_r12w  sz=2 idx=12 rex=1 out=zero(16) expect ret0=4
case b4_eax   sz=4 idx=0  rex=0 out=zero(16) expect ret0=3
case b4_r13d  sz=4 idx=13 rex=1 out=zero(16) expect ret0=4
case b8_r15   sz=8 idx=15 rex=1 out=zero(16) expect ret0=3
