# Differential test spec for src/core_gc.asm:open_chunk (parameter record + explicit ctx)
routine open_chunk
source src/core_gc.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/wp7_sapphire_env.asm" as sapphire
preamble include once "tests/difftest/fixtures/wp7_sys_stub.asm" as sys
preamble include once "tests/difftest/fixtures/wp7_core_stub.asm" as core
preamble import "tests/difftest/fixtures/wp7_a64_consts.asm" as a64_enc
preamble import "tests/difftest/fixtures/wp7_x86_consts.asm" as x86_enc
ref_aapcs64 tests/difftest/ref/core_gc_a64.asm
ref_entry ref_open_chunk
ref_wrap tests/difftest/fixtures/ref_core_gc_adapter.asm
ref_const pin state @ sysv_x64:r15, aapcs64:x28
ref_const import "tests/difftest/fixtures/wp7_sapphire_env.asm" as sapphire
ref_const include once "tests/difftest/fixtures/wp7_sys_stub.asm" as sys
ref_const include once "tests/difftest/fixtures/wp7_core_stub.asm" as core
ref_const import "tests/difftest/fixtures/wp7_a64_consts.asm" as a64_enc
ref_const import "tests/difftest/fixtures/wp7_x86_consts.asm" as x86_enc

arg ctx struct
arg oca struct
aux chunks outbuf
compare ret0
compare mem ctx[8:16]
compare mem chunks

case first  ctx=u64(@ptr:chunks),u64(0),u64(4),zero(40) oca=u64(0x1000),u64(5),u64(1),u64(2),u64(3),u64(-1),u64(1) chunks=zero(256) expect ret0=0 expect mem:ctx[8:16]=hex(0100000000000000)
case second ctx=u64(@ptr:chunks),u64(1),u64(4),zero(40) oca=u64(0x2000),u64(10),u64(0),u64(0),u64(2),u64(3),u64(0) chunks=zero(256) expect ret0=1 expect mem:ctx[8:16]=hex(0200000000000000)
