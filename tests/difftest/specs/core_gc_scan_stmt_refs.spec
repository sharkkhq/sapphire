# Differential test spec for src/core_gc.asm:scan_stmt_refs
routine scan_stmt_refs
source src/core_gc.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/wp7_sapphire_env.asm" as sapphire
preamble include once "tests/difftest/fixtures/wp7_sys_stub.asm" as sys
preamble include once "tests/difftest/fixtures/wp7_core_stub.asm" as core
preamble import "tests/difftest/fixtures/wp7_a64_consts.asm" as a64_enc
preamble import "tests/difftest/fixtures/wp7_x86_consts.asm" as x86_enc
ref_aapcs64 tests/difftest/ref/core_gc_a64.asm
ref_entry ref_scan_stmt_refs
ref_wrap tests/difftest/fixtures/ref_core_gc_adapter.asm
ref_const pin state @ sysv_x64:r15, aapcs64:x28
ref_const import "tests/difftest/fixtures/wp7_sapphire_env.asm" as sapphire
ref_const include once "tests/difftest/fixtures/wp7_sys_stub.asm" as sys
ref_const include once "tests/difftest/fixtures/wp7_core_stub.asm" as core
ref_const import "tests/difftest/fixtures/wp7_a64_consts.asm" as a64_enc
ref_const import "tests/difftest/fixtures/wp7_x86_consts.asm" as x86_enc

arg ctx struct
arg stmt struct
aux st struct
aux syms struct
aux chunks outbuf
aux sym_ck struct
aux cvis outbuf
aux wl outbuf
aux ditems struct
aux expr struct
pin_state st
compare mem ctx[56:64]
compare mem chunks
compare mem wl

case data_ref ctx=u64(@ptr:chunks),u64(2),u64(4),u64(@ptr:sym_ck),u64(@ptr:cvis),u64(@ptr:wl),u64(0),u64(0) stmt=u64(2),u64(0),u64(-1),u64(0),u64(@ptr:ditems),u64(1),u64(-1),zero(64) st=zero(88),u64(1),zero(24),u64(@ptr:syms),u64(2),zero(112) syms=zero(192) chunks=zero(128) sym_ck=u32(0),u32(1) cvis=zero(8) wl=zero(16) ditems=u64(0),u64(@ptr:expr) expr=u64(7),u64(0),u64(0),u64(0) expect mem:ctx[56:64]=hex(0100000000000000)
case lbl_noop ctx=u64(@ptr:chunks),u64(2),u64(4),u64(@ptr:sym_ck),u64(@ptr:cvis),u64(@ptr:wl),u64(0),u64(0) stmt=u64(0),u64(0),u64(-1),u64(0),u64(0),u64(0),u64(-1),zero(64) st=zero(88),u64(1),zero(24),u64(@ptr:syms),u64(2),zero(112) syms=zero(192) chunks=zero(128) sym_ck=u32(0),u32(1) cvis=zero(8) wl=zero(16) ditems=zero(16) expr=zero(32) expect mem:ctx[56:64]=hex(0000000000000000)
