# Differential test spec for src/x86_dis.asm:disasm_one (16/32/64-bit, legacy/REX/0F/0F38/VEX/EVEX/x87/unk)
routine disasm_one
source tests/difftest/fixtures/wp15_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp15_ref_a64.asm

arg code buf
arg clen u64
arg pc u64
arg mbits u64
aux st struct
aux out outbuf
aux tmp outbuf
pin_state st
compare ret0
compare mem st[32:40]
compare mem out[0:64]

case b64_add_rr    code=hex(4801d8)                 clen=3  pc=0x1000 mbits=64 st=zero(24),u64(@ptr:out),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) out=zero(64) tmp=zero(256) expect ret0=3
case b64_mov_imm64 code=hex(49b88877665544332211)   clen=10 pc=0x1000 mbits=64 st=zero(24),u64(@ptr:out),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) out=zero(64) tmp=zero(256) expect ret0=10
case b64_lock_add  code=hex(f048830701)             clen=5  pc=0x1000 mbits=64 st=zero(24),u64(@ptr:out),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) out=zero(64) tmp=zero(256) expect ret0=5
case b64_rep_movsb code=hex(f3a4)                   clen=2  pc=0x1000 mbits=64 st=zero(24),u64(@ptr:out),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) out=zero(64) tmp=zero(256) expect ret0=2
case b64_lea_rip   code=hex(488d1510000000)         clen=7  pc=0x4000 mbits=64 st=zero(24),u64(@ptr:out),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) out=zero(64) tmp=zero(256) expect ret0=7
case b64_cmovne    code=hex(480f45c2)               clen=4  pc=0x1000 mbits=64 st=zero(24),u64(@ptr:out),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) out=zero(64) tmp=zero(256) expect ret0=4
case b64_movzx_m8  code=hex(0fb606)                 clen=3  pc=0x1000 mbits=64 st=zero(24),u64(@ptr:out),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) out=zero(64) tmp=zero(256) expect ret0=3
case b64_crc32     code=hex(f2480f38f1c7)           clen=6  pc=0x1000 mbits=64 st=zero(24),u64(@ptr:out),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) out=zero(64) tmp=zero(256) expect ret0=6
case b64_bmi_andn  code=hex(c4e2e8f2c2)             clen=5  pc=0x1000 mbits=64 st=zero(24),u64(@ptr:out),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) out=zero(64) tmp=zero(256) expect ret0=5
case b64_vex_kmovw code=hex(c5f890c1)               clen=4  pc=0x1000 mbits=64 st=zero(24),u64(@ptr:out),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) out=zero(64) tmp=zero(256) expect ret0=4
case b64_vex_simd  code=hex(c5f858c1)               clen=4  pc=0x1000 mbits=64 st=zero(24),u64(@ptr:out),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) out=zero(64) tmp=zero(256) expect ret0=3
case b64_evex_rr   code=hex(62f1fd486fc1)           clen=6  pc=0x1000 mbits=64 st=zero(24),u64(@ptr:out),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) out=zero(64) tmp=zero(256) expect ret0=6
case b64_evex_mem  code=hex(62f1fd486f4702)         clen=7  pc=0x1000 mbits=64 st=zero(24),u64(@ptr:out),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) out=zero(64) tmp=zero(256) expect ret0=7
case b64_x87_fld   code=hex(d907)                   clen=2  pc=0x1000 mbits=64 st=zero(24),u64(@ptr:out),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) out=zero(64) tmp=zero(256) expect ret0=2
case b64_grp5_call code=hex(ffd0)                   clen=2  pc=0x1000 mbits=64 st=zero(24),u64(@ptr:out),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) out=zero(64) tmp=zero(256) expect ret0=2
case b32_moffs     code=hex(a178563412)             clen=5  pc=0x1000 mbits=32 st=zero(24),u64(@ptr:out),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) out=zero(64) tmp=zero(256) expect ret0=5
case b16_jcc_short code=hex(7405)                   clen=2  pc=0x7c00 mbits=16 st=zero(24),u64(@ptr:out),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) out=zero(64) tmp=zero(256) expect ret0=2
case b16_far_jmp   code=hex(ea007c0000)             clen=5  pc=0x7c00 mbits=16 st=zero(24),u64(@ptr:out),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) out=zero(64) tmp=zero(256) expect ret0=5
case b64_unk_rb    code=hex(660f)                   clen=2  pc=0x1000 mbits=64 st=zero(24),u64(@ptr:out),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) out=zero(64) tmp=zero(256) expect ret0=1
