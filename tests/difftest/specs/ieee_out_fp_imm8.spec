# Differential test spec for src/ieee.asm:out_fp_imm8
routine out_fp_imm8
source tests/difftest/fixtures/wp2_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp2_ref_a64.asm

arg imm8 u64
aux st struct
aux out outbuf
pin_state st
compare mem st[32:40]
compare mem out[0:24]
case pos_2    imm8=0x00 st=u64(0),u64(0),u64(0),u64(@ptr:out),u64(0),u64(32),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0) out=zero(32) expect mem:st[32:40]=hex(0300000000000000)
case pos_1    imm8=0x70 st=u64(0),u64(0),u64(0),u64(@ptr:out),u64(0),u64(32),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0) out=zero(32) expect mem:st[32:40]=hex(0300000000000000)
case neg_1_5  imm8=0xf8 st=u64(0),u64(0),u64(0),u64(@ptr:out),u64(0),u64(32),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0) out=zero(32) expect mem:st[32:40]=hex(0400000000000000)
case min_frac imm8=0x41 st=u64(0),u64(0),u64(0),u64(@ptr:out),u64(0),u64(32),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0) out=zero(32) expect mem:st[32:40]=hex(0900000000000000)
case max_31   imm8=0x3f st=u64(0),u64(0),u64(0),u64(@ptr:out),u64(0),u64(32),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0) out=zero(32) expect mem:st[32:40]=hex(0400000000000000)
