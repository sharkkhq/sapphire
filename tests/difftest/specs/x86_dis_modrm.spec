# Differential test spec for src/x86_dis.asm:decode_modrm_str
routine modrm_wrap
source tests/difftest/fixtures/wp15_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp15_ref_a64.asm

arg dc struct
arg rmsz u64
arg showsz u64
arg trail u64
arg out outbuf
aux code buf
aux st struct
aux obuf outbuf
aux tmp outbuf
pin_state st
compare ret0
compare mem out[0:80]

case gp_reg      dc=u64(@ptr:code),u64(1),u64(0),u64(0x1000),u64(64),u64(0x4520)    rmsz=8  showsz=1 trail=0 out=zero(80) code=hex(c8)             st=zero(24),u64(@ptr:obuf),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) obuf=zero(64) tmp=zero(256) expect ret0=1
case xmm_reg     dc=u64(@ptr:code),u64(1),u64(0),u64(0x1000),u64(64),u64(0x4120)    rmsz=16 showsz=2 trail=0 out=zero(80) code=hex(cb)             st=zero(24),u64(@ptr:obuf),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) obuf=zero(64) tmp=zero(256) expect ret0=1
case ymm_reg     dc=u64(@ptr:code),u64(1),u64(0),u64(0x1000),u64(64),u64(0x4120)    rmsz=32 showsz=2 trail=0 out=zero(80) code=hex(cb)             st=zero(24),u64(@ptr:obuf),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) obuf=zero(64) tmp=zero(256) expect ret0=1
case mmx_reg     dc=u64(@ptr:code),u64(1),u64(0),u64(0x1000),u64(64),u64(0x4120)    rmsz=8  showsz=4 trail=0 out=zero(80) code=hex(cb)             st=zero(24),u64(@ptr:obuf),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) obuf=zero(64) tmp=zero(256) expect ret0=1
case m16_bxsi    dc=u64(@ptr:code),u64(2),u64(0),u64(0),u64(16),u64(0)              rmsz=2  showsz=1 trail=0 out=zero(80) code=hex(40f8)           st=zero(24),u64(@ptr:obuf),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) obuf=zero(64) tmp=zero(256) expect ret0=1
case m16_abs     dc=u64(@ptr:code),u64(3),u64(0),u64(0),u64(16),u64(0)              rmsz=1  showsz=1 trail=0 out=zero(80) code=hex(063412)         st=zero(24),u64(@ptr:obuf),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) obuf=zero(64) tmp=zero(256) expect ret0=1
case m16_disp16  dc=u64(@ptr:code),u64(3),u64(0),u64(0),u64(16),u64(0)              rmsz=4  showsz=1 trail=0 out=zero(80) code=hex(8700ff)         st=zero(24),u64(@ptr:obuf),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) obuf=zero(64) tmp=zero(256) expect ret0=1
case m64_riprel  dc=u64(@ptr:code),u64(5),u64(0),u64(0x401000),u64(64),u64(0)       rmsz=8  showsz=1 trail=4 out=zero(80) code=hex(0510000000)     st=zero(24),u64(@ptr:obuf),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) obuf=zero(64) tmp=zero(256) expect ret0=1
case m32_abs32   dc=u64(@ptr:code),u64(5),u64(0),u64(0x1000),u64(32),u64(0)         rmsz=4  showsz=1 trail=0 out=zero(80) code=hex(0578563412)     st=zero(24),u64(@ptr:obuf),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) obuf=zero(64) tmp=zero(256) expect ret0=1
case m64_sib_s4  dc=u64(@ptr:code),u64(3),u64(0),u64(0),u64(64),u64(0x050000)       rmsz=4  showsz=1 trail=0 out=zero(80) code=hex(448f08)         st=zero(24),u64(@ptr:obuf),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) obuf=zero(64) tmp=zero(256) expect ret0=1
case m64_sib_s8  dc=u64(@ptr:code),u64(6),u64(0),u64(0),u64(64),u64(0x4320)         rmsz=8  showsz=1 trail=0 out=zero(80) code=hex(04cd40000000)   st=zero(24),u64(@ptr:obuf),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) obuf=zero(64) tmp=zero(256) expect ret0=1
case m64_evex_d8 dc=u64(@ptr:code),u64(2),u64(0),u64(0),u64(64),u64(0x2000000)      rmsz=0  showsz=0 trail=0 out=zero(80) code=hex(4702)           st=zero(24),u64(@ptr:obuf),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) obuf=zero(64) tmp=zero(256) expect ret0=1
case eof_fail    dc=u64(@ptr:code),u64(1),u64(0),u64(0),u64(64),u64(0)              rmsz=8  showsz=1 trail=0 out=zero(80) code=hex(44)             st=zero(24),u64(@ptr:obuf),u64(0),u64(256),zero(40),u64(@ptr:tmp),zero(48) obuf=zero(64) tmp=zero(256) expect ret0=0
