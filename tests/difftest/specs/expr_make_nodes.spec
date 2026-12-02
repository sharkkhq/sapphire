# Differential test spec for src/expr.asm:make_node, make_int, make_priv_sym, make_unary
routine test_make_nodes
source tests/difftest/fixtures/wp3_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp3_ref_a64.asm

arg out outbuf
aux st struct
aux arena outbuf
pin_state st
compare ret0
compare mem out[0:160]

case all_four out=zero(160) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(64),u64(1),zero(96) arena=zero(16384) expect ret0=1
