# Differential test spec for src/core_gc.asm:partition_stream
routine partition_stream
source src/core_gc.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/wp7_sapphire_env.asm" as sapphire
preamble include once "tests/difftest/fixtures/wp7_sys_stub.asm" as sys
preamble include once "tests/difftest/fixtures/wp7_core_stub.asm" as core
preamble import "tests/difftest/fixtures/wp7_a64_consts.asm" as a64_enc
preamble import "tests/difftest/fixtures/wp7_x86_consts.asm" as x86_enc
ref_aapcs64 tests/difftest/ref/core_gc_a64.asm
ref_entry ref_partition_stream
ref_wrap tests/difftest/fixtures/ref_core_gc_adapter.asm
ref_const pin state @ sysv_x64:r15, aapcs64:x28
ref_const import "tests/difftest/fixtures/wp7_sapphire_env.asm" as sapphire
ref_const include once "tests/difftest/fixtures/wp7_sys_stub.asm" as sys
ref_const include once "tests/difftest/fixtures/wp7_core_stub.asm" as core
ref_const import "tests/difftest/fixtures/wp7_a64_consts.asm" as a64_enc
ref_const import "tests/difftest/fixtures/wp7_x86_consts.asm" as x86_enc

arg ctx struct
arg stmts struct
arg slen u64
arg ridx u64
aux st struct
aux regs struct
aux syms struct
aux chunks outbuf
aux sym_ck outbuf
pin_state st
compare mem ctx[8:16]
compare mem chunks[8:64]
compare mem chunks[72:128]
compare mem sym_ck

case root_and_imp ctx=u64(@ptr:chunks),u64(0),u64(8),u64(@ptr:sym_ck),u64(0),u64(0),u64(0),u64(0) stmts=u64(2),u64(0),u64(-1),u64(0),zero(88),u64(3),u64(1),u64(-1),u64(4),zero(88),u64(0),u64(1),u64(-1),u64(0),zero(88) slen=3 ridx=-1 st=zero(88),u64(1),zero(8),u64(@ptr:regs),u64(0),u64(@ptr:syms),u64(2),zero(112) regs=zero(184) syms=u64(0),zero(88),u64(0),zero(88) chunks=zero(512) sym_ck=fill(16,0xff) expect mem:ctx[8:16]=hex(0200000000000000)
