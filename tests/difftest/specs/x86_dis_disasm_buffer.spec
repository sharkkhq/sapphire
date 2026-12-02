# Differential test spec for src/x86_dis.asm:disasm_buffer
routine disasm_buffer
source tests/difftest/fixtures/wp15_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp15_ref_a64.asm

arg code buf
arg clen u64
aux st struct
aux out outbuf
aux tmp outbuf
pin_state st
compare mem st[32:40]
compare mem out[0:256]

case list_64  code=hex(554889e54801d85dc3) clen=9 st=zero(24),u64(@ptr:out),u64(0),u64(1024),zero(40),u64(@ptr:tmp),zero(24),u64(0x401000),u64(64),u64(0) out=zero(256) tmp=zero(256)
case src_64   code=hex(554889e54801d85dc3) clen=9 st=zero(24),u64(@ptr:out),u64(0),u64(1024),zero(40),u64(@ptr:tmp),zero(24),u64(0x401000),u64(64),u64(1) out=zero(256) tmp=zero(256)
case src_16   code=hex(b8007c8ed8faebfe)   clen=8 st=zero(24),u64(@ptr:out),u64(0),u64(1024),zero(40),u64(@ptr:tmp),zero(24),u64(0x7c00),u64(16),u64(1)   out=zero(256) tmp=zero(256)
case list_32  code=hex(5589e583ec10c9c3)   clen=8 st=zero(24),u64(@ptr:out),u64(0),u64(1024),zero(40),u64(@ptr:tmp),zero(24),u64(0),u64(32),u64(0)        out=zero(256) tmp=zero(256)
