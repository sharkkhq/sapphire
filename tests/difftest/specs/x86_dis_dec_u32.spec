# Differential test spec for src/x86_dis.asm:dec_u32
routine dec_u32
source tests/difftest/fixtures/wp15_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp15_ref_a64.asm

arg dc struct
aux code buf
compare ret0
compare ret1
compare mem dc[16:24]

case ok_unalign  dc=u64(@ptr:code),u64(6),u64(1),u64(0),u64(64),u64(0) code=hex(0078563412ff) expect ret0=0x12345678
case ok_exact    dc=u64(@ptr:code),u64(4),u64(0),u64(0),u64(64),u64(0) code=hex(efbeadde)     expect ret0=0xdeadbeef
case eof_short   dc=u64(@ptr:code),u64(4),u64(1),u64(0),u64(64),u64(0) code=hex(efbeadde)     expect ret0=0
