# Differential test spec for src/x86_x87.asm:disasm_x87
routine disasm_x87
source tests/difftest/fixtures/wp15_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp15_ref_a64.asm

arg dc struct
arg op u64
aux code buf
aux st struct
aux out outbuf
aux tmp outbuf
pin_state st
compare ret0
compare mem dc[16:24]
compare mem st[32:40]
compare mem out[0:48]

case wait_9b    dc=u64(@ptr:code),u64(1),u64(1),u64(0),u64(64),u64(0) op=0x9b code=hex(9b)           st=zero(24),u64(@ptr:out),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) out=zero(48) tmp=zero(256) expect ret0=1
case fnop       dc=u64(@ptr:code),u64(2),u64(1),u64(0),u64(64),u64(0) op=0xd9 code=hex(d9d0)         st=zero(24),u64(@ptr:out),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) out=zero(48) tmp=zero(256) expect ret0=1
case fnstsw_ax  dc=u64(@ptr:code),u64(2),u64(1),u64(0),u64(64),u64(0) op=0xdf code=hex(dfe0)         st=zero(24),u64(@ptr:out),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) out=zero(48) tmp=zero(256) expect ret0=1
case reg_fmt1   dc=u64(@ptr:code),u64(2),u64(1),u64(0),u64(64),u64(0) op=0xd9 code=hex(d9c2)         st=zero(24),u64(@ptr:out),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) out=zero(48) tmp=zero(256) expect ret0=1
case reg_fmt2   dc=u64(@ptr:code),u64(2),u64(1),u64(0),u64(64),u64(0) op=0xd8 code=hex(d8c3)         st=zero(24),u64(@ptr:out),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) out=zero(48) tmp=zero(256) expect ret0=1
case reg_fmt3   dc=u64(@ptr:code),u64(2),u64(1),u64(0),u64(64),u64(0) op=0xde code=hex(deec)         st=zero(24),u64(@ptr:out),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) out=zero(48) tmp=zero(256) expect ret0=1
case mem_m32fp  dc=u64(@ptr:code),u64(2),u64(1),u64(0),u64(64),u64(0) op=0xd8 code=hex(d807)         st=zero(24),u64(@ptr:out),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) out=zero(48) tmp=zero(256) expect ret0=1
case mem_unsz   dc=u64(@ptr:code),u64(2),u64(1),u64(0),u64(64),u64(0) op=0xd9 code=hex(d927)         st=zero(24),u64(@ptr:out),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) out=zero(48) tmp=zero(256) expect ret0=1
case invalid    dc=u64(@ptr:code),u64(2),u64(1),u64(0),u64(64),u64(0) op=0xd9 code=hex(d9d5)         st=zero(24),u64(@ptr:out),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) out=zero(48) tmp=zero(256) expect ret0=0
case eof_fail   dc=u64(@ptr:code),u64(1),u64(1),u64(0),u64(64),u64(0) op=0xd9 code=hex(d9)           st=zero(24),u64(@ptr:out),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) out=zero(48) tmp=zero(256) expect ret0=0
