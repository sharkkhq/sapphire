# Differential test spec for src/elf64_obj.asm:out_align
routine out_align
source src/elf64_obj.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/wp7_sapphire_env.asm" as sapphire
preamble include once "tests/difftest/fixtures/wp7_sys_stub.asm" as sys
preamble include once "tests/difftest/fixtures/wp7_core_stub.asm" as core
preamble include once "tests/difftest/fixtures/wp7_dbg_stub.asm" as debug_info
ref_aapcs64 tests/difftest/ref/elf64_obj_a64.asm
ref_const pin state @ sysv_x64:r15, aapcs64:x28
ref_const import "tests/difftest/fixtures/wp7_sapphire_env.asm" as sapphire
ref_const include once "tests/difftest/fixtures/wp7_sys_stub.asm" as sys
ref_const include once "tests/difftest/fixtures/wp7_core_stub.asm" as core
ref_const include once "tests/difftest/fixtures/wp7_dbg_stub.asm" as debug_info

arg aln u64
aux st struct
aux out outbuf
pin_state st
compare mem st[32:40]
compare mem out

case aln_1       aln=1  st=zero(24),u64(@ptr:out),u64(3),u64(32),zero(200) out=fill(32,0xaa) expect mem:st[32:40]=hex(0300000000000000)
case aln_8_pad   aln=8  st=zero(24),u64(@ptr:out),u64(3),u64(32),zero(200) out=fill(32,0xaa) expect mem:st[32:40]=hex(0800000000000000)
case aln_8_exact aln=8  st=zero(24),u64(@ptr:out),u64(8),u64(32),zero(200) out=fill(32,0xaa) expect mem:st[32:40]=hex(0800000000000000)
case aln_16_pad  aln=16 st=zero(24),u64(@ptr:out),u64(1),u64(32),zero(200) out=fill(32,0xaa) expect mem:st[32:40]=hex(1000000000000000)
