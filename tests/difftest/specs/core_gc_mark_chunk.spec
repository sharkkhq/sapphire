# Differential test spec for src/core_gc.asm:mark_chunk
routine mark_chunk
source src/core_gc.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/wp7_sapphire_env.asm" as sapphire
preamble include once "tests/difftest/fixtures/wp7_sys_stub.asm" as sys
preamble include once "tests/difftest/fixtures/wp7_core_stub.asm" as core
preamble import "tests/difftest/fixtures/wp7_a64_consts.asm" as a64_enc
preamble import "tests/difftest/fixtures/wp7_x86_consts.asm" as x86_enc
ref_aapcs64 tests/difftest/ref/core_gc_a64.asm
ref_entry ref_mark_chunk
ref_wrap tests/difftest/fixtures/ref_core_gc_adapter.asm
ref_const pin state @ sysv_x64:r15, aapcs64:x28
ref_const import "tests/difftest/fixtures/wp7_sapphire_env.asm" as sapphire
ref_const include once "tests/difftest/fixtures/wp7_sys_stub.asm" as sys
ref_const include once "tests/difftest/fixtures/wp7_core_stub.asm" as core
ref_const import "tests/difftest/fixtures/wp7_a64_consts.asm" as a64_enc
ref_const import "tests/difftest/fixtures/wp7_x86_consts.asm" as x86_enc

arg ctx struct
arg ck_idx u64
aux chunks struct
aux wl struct
compare mem ctx[56:64]
compare mem chunks
compare mem wl

case mark_0     ctx=u64(@ptr:chunks),u64(2),u64(4),u64(0),u64(0),u64(@ptr:wl),u64(0),u64(0) ck_idx=0  chunks=zero(128) wl=zero(16) expect mem:ctx[56:64]=hex(0100000000000000)
case mark_oob   ctx=u64(@ptr:chunks),u64(2),u64(4),u64(0),u64(0),u64(@ptr:wl),u64(0),u64(0) ck_idx=5  chunks=zero(128) wl=zero(16) expect mem:ctx[56:64]=hex(0000000000000000)
case mark_neg   ctx=u64(@ptr:chunks),u64(2),u64(4),u64(0),u64(0),u64(@ptr:wl),u64(0),u64(0) ck_idx=-1 chunks=zero(128) wl=zero(16) expect mem:ctx[56:64]=hex(0000000000000000)
case already_on ctx=u64(@ptr:chunks),u64(2),u64(4),u64(0),u64(0),u64(@ptr:wl),u64(0),u64(0) ck_idx=0  chunks=zero(40),u64(1),zero(80) wl=zero(16) expect mem:ctx[56:64]=hex(0000000000000000)
