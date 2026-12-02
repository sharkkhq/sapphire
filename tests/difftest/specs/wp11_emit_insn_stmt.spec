# Differential test spec for src/core.asm:emit_insn_stmt
routine emit_insn_stmt
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

arg insn u64
arg mod u64
arg scope u64
arg bits u64
arg file cstr
arg line u64
aux stmts struct
aux st struct
pin_state st
compare mem st[40:48]
compare mem st[136:144]
compare mem stmts[64:112]
case basic insn=0x1234 mod=0 scope=1 bits=64 file="t.asm" line=15 stmts=zero(256) st=zero(128),u64(@ptr:stmts),u64(0),zero(216),u64(-1),zero(632)
