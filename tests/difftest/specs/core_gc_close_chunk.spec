# Differential test spec for src/core_gc.asm:close_chunk
routine close_chunk
source src/core_gc.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/wp7_sapphire_env.asm" as sapphire
preamble include once "tests/difftest/fixtures/wp7_sys_stub.asm" as sys
preamble include once "tests/difftest/fixtures/wp7_core_stub.asm" as core
preamble import "tests/difftest/fixtures/wp7_a64_consts.asm" as a64_enc
preamble import "tests/difftest/fixtures/wp7_x86_consts.asm" as x86_enc
ref_aapcs64 tests/difftest/ref/core_gc_a64.asm
ref_entry ref_close_chunk
ref_wrap tests/difftest/fixtures/ref_core_gc_adapter.asm
ref_const pin state @ sysv_x64:r15, aapcs64:x28
ref_const import "tests/difftest/fixtures/wp7_sapphire_env.asm" as sapphire
ref_const include once "tests/difftest/fixtures/wp7_sys_stub.asm" as sys
ref_const include once "tests/difftest/fixtures/wp7_core_stub.asm" as core
ref_const import "tests/difftest/fixtures/wp7_a64_consts.asm" as a64_enc
ref_const import "tests/difftest/fixtures/wp7_x86_consts.asm" as x86_enc

arg ctx struct
arg ck_idx u64
arg end_idx u64
aux chunks outbuf
compare mem chunks

case neg_noop ctx=u64(@ptr:chunks),u64(2),u64(4),zero(40) ck_idx=-1 end_idx=99 chunks=zero(128)
case close_0  ctx=u64(@ptr:chunks),u64(2),u64(4),zero(40) ck_idx=0  end_idx=42 chunks=zero(128)
case close_1  ctx=u64(@ptr:chunks),u64(2),u64(4),zero(40) ck_idx=1  end_idx=77 chunks=zero(128)
