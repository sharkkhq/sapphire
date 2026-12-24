# Differential test spec for src/core.asm:add_stmt
routine add_stmt
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

arg kind u64
arg file cstr
arg line u64
arg mod u64
arg scope u64
arg bits u64
aux arena outbuf
aux stmts struct
aux regs struct
aux st struct
pin_state st
compare ret1
compare mem st[136:144]
compare mem stmts[0:8]
compare mem stmts[16:120]
compare mem regs[32:48]
case main_stmt kind=1 file="t.asm" line=7 mod=0 scope=-1 bits=64 arena=zero(16384) stmts=zero(256) regs=zero(224) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(112),u64(@ptr:stmts),u64(0),zero(200),u64(@ptr:regs),zero(8),u64(-1),zero(632) expect ret1=0
case reg_stmt kind=1 file="t.asm" line=9 mod=0 scope=-1 bits=64 arena=zero(16384) stmts=zero(256) regs=zero(224) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(112),u64(@ptr:stmts),u64(0),zero(200),u64(@ptr:regs),zero(8),u64(0),zero(632) expect ret1=0
