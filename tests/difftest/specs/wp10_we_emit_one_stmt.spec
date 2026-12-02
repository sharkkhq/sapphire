# Differential test spec for src/core_emit.asm:we_emit_one_stmt
routine we_emit_one_stmt
source tests/difftest/fixtures/wp10/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp10/ref_a64.asm

arg stmt struct
arg data_buf struct
arg data_len u64
arg base_org u64
aux out outbuf
aux fname cstr
aux st struct
pin_state st
compare mem out[0:96]
compare mem st[32:40]

case non_sugar stmt=u64(7),u64(@ptr:fname),u64(10),u64(0),u64(0),u64(64),u64(0),u64(4),zero(40),u64(0),zero(16) data_buf=u32(0xd503201f) data_len=4 base_org=0x400000 out=zero(96) fname="t.asm" st=zero(24),u64(@ptr:out),u64(0),u64(96),zero(136),u64(1),zero(320)
case sugar_label stmt=u64(0),u64(@ptr:fname),u64(10),u64(0),u64(0),u64(64),u64(0),u64(0),u64(7),zero(32),u64(1),zero(16) data_buf=u32(0xd503201f) data_len=4 base_org=0x400000 out=zero(96) fname="t.asm" st=zero(24),u64(@ptr:out),u64(0),u64(96),zero(136),u64(1),zero(320)
case sugar_a64_insn stmt=u64(7),u64(@ptr:fname),u64(42),u64(0),u64(0),u64(64),u64(0),u64(4),zero(40),u64(1),zero(16) data_buf=u32(0xd503201f) data_len=4 base_org=0x400000 out=zero(96) fname="t.asm" st=zero(24),u64(@ptr:out),u64(0),u64(96),zero(136),u64(1),zero(320)
case sugar_x86_mem stmt=u64(7),u64(0),u64(9),u64(0),u64(0),u64(64),u64(0),u64(1),zero(40),u64(1),zero(16) data_buf=u32(0x90) data_len=1 base_org=0x400000 out=zero(96) fname="t.asm" st=zero(24),u64(@ptr:out),u64(0),u64(96),zero(136),u64(0),zero(320)
