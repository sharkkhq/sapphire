# Differential test spec for src/core_gc.asm:scan_chunk_asserts
routine scan_chunk_asserts
source src/core_gc.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/wp7_sapphire_env.asm" as sapphire
preamble include once "tests/difftest/fixtures/wp7_sys_stub.asm" as sys
preamble include once "tests/difftest/fixtures/wp7_core_stub.asm" as core
preamble import "tests/difftest/fixtures/wp7_a64_consts.asm" as a64_enc
preamble import "tests/difftest/fixtures/wp7_x86_consts.asm" as x86_enc

arg ctx struct
arg ck struct
aux st struct
aux syms struct
aux stmts struct
aux chunks outbuf
aux sym_ck struct
aux cvis outbuf
aux wl outbuf
aux asserts struct
aux lhs struct
pin_state st
compare mem ctx[56:64]
compare mem chunks

case in_range ctx=u64(@ptr:chunks),u64(2),u64(4),u64(@ptr:sym_ck),u64(@ptr:cvis),u64(@ptr:wl),u64(0),u64(0) ck=u64(0),u64(2),u64(5),u64(1),u64(-1),u64(1),u64(-1),u64(1) st=zero(120),u64(@ptr:syms),u64(2),u64(@ptr:stmts),u64(6),zero(16),u64(@ptr:asserts),u64(1),zero(64) syms=zero(192) stmts=u64(0),u64(1),zero(104),u64(0),u64(1),zero(104),u64(0),u64(1),zero(104),u64(0),u64(1),zero(104),u64(0),u64(1),zero(104),u64(0),u64(1),zero(104) chunks=zero(128) sym_ck=u32(0),u32(1) cvis=zero(8) wl=zero(16) asserts=u64(1),u64(-1),u64(3),u64(@ptr:lhs),u64(0),zero(24) lhs=u64(7),u64(1),u64(0),u64(0) expect mem:ctx[56:64]=hex(0100000000000000)
case out_range ctx=u64(@ptr:chunks),u64(2),u64(4),u64(@ptr:sym_ck),u64(@ptr:cvis),u64(@ptr:wl),u64(0),u64(0) ck=u64(0),u64(2),u64(5),u64(1),u64(-1),u64(1),u64(-1),u64(1) st=zero(120),u64(@ptr:syms),u64(2),u64(@ptr:stmts),u64(6),zero(16),u64(@ptr:asserts),u64(1),zero(64) syms=zero(192) stmts=u64(0),u64(1),zero(104),u64(0),u64(1),zero(104),u64(0),u64(1),zero(104),u64(0),u64(1),zero(104),u64(0),u64(1),zero(104),u64(0),u64(1),zero(104) chunks=zero(128) sym_ck=u32(0),u32(1) cvis=zero(8) wl=zero(16) asserts=u64(1),u64(-1),u64(9),u64(@ptr:lhs),u64(0),zero(24) lhs=u64(7),u64(1),u64(0),u64(0) expect mem:ctx[56:64]=hex(0000000000000000)
