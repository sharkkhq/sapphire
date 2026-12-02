# Differential test spec for src/shader.asm:sh_ptr
routine w_sh_ptr
source tests/difftest/fixtures/wp14_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp14_ref_a64.asm

arg idx u64
aux buf outbuf
aux st struct
pin_state st
compare ret0

case idx0 idx=0 buf=zero(512) st=zero(512),u64(@ptr:buf),zero(120) expect ret0=0
case idx1 idx=1 buf=zero(512) st=zero(512),u64(@ptr:buf),zero(120) expect ret0=128
case idx3 idx=3 buf=zero(512) st=zero(512),u64(@ptr:buf),zero(120) expect ret0=384
