# Differential test spec for src/core_emit.asm:write_expand_stdout
routine write_expand_stdout
source tests/difftest/fixtures/wp10/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp10/ref_a64.asm

aux arena outbuf
aux out struct
aux cap outbuf
aux fname cstr
aux stmts struct
aux regs struct
aux rbuf struct
aux st struct
pin_state st
compare mem out[0:12]
compare mem cap[0:96]
compare mem st[32:40]
compare mem st[504:512]

case raw_mode arena=zero(4096) out=u32(0xd503201f),u32(0xddccbbaa),u32(0x44332211),zero(244) cap=zero(96) fname="a.asm" stmts=u64(0),u64(@ptr:fname),u64(5),u64(0),u64(0),u64(64),u64(0),u64(0),u64(3),zero(32),u64(1),zero(16),u64(7),u64(@ptr:fname),u64(6),u64(0),u64(0),u64(64),u64(0),u64(4),zero(40),u64(1),zero(16) regs=zero(128) rbuf=u32(0xd503201f) st=u64(@ptr:arena),u64(@ptr:arena+4096),u64(0),u64(@ptr:out),u64(12),u64(256),zero(40),u64(@ptr:cap),zero(88),u64(1),zero(32),u64(0),u64(0x400000),zero(64),u64(@ptr:stmts),u64(2),u64(@ptr:regs),u64(0),zero(176)
case obj_mode arena=zero(4096) out=u32(0xd503201f),u32(0xddccbbaa),u32(0x44332211),zero(244) cap=zero(96) fname="b.asm" stmts=u64(7),u64(@ptr:fname),u64(8),u64(0),u64(0),u64(64),u64(0),u64(4),zero(40),u64(1),zero(16) regs=u64(0),u64(0),u64(1),u64(@ptr:stmts),u64(1),u64(1),zero(56),u64(@ptr:rbuf),u64(4),u64(0) rbuf=u32(0xd503201f) st=u64(@ptr:arena),u64(@ptr:arena+4096),u64(0),u64(@ptr:out),u64(12),u64(256),zero(40),u64(@ptr:cap),zero(88),u64(1),zero(32),u64(1),u64(0),zero(64),u64(@ptr:stmts),u64(0),u64(@ptr:regs),u64(1),zero(176)
