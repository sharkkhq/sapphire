# Differential test spec for src/core_decl.asm:add_inc_dir
routine add_inc_dir
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg dir cstr
aux arena outbuf
aux st struct
pin_state st
compare mem st[288:296]

# st[288] = ST_INC_LEN
case first dir="include" arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(496) expect mem:st[288:296]=hex(0100000000000000)
case full  dir="include" arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(264),u64(@ptr:arena),u64(64),zero(216) expect mem:st[288:296]=hex(4000000000000000)
