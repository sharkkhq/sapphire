# Differential test spec for src/x86_dis.asm:dec_u64
routine dec_u64
source tests/difftest/fixtures/wp15_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp15_ref_a64.asm

arg dc struct
aux code buf
compare ret0
compare ret1
compare mem dc[16:24]

case ok_unalign  dc=u64(@ptr:code),u64(10),u64(1),u64(0),u64(64),u64(0) code=hex(008877665544332211ff) expect ret0=0x1122334455667788
case ok_exact    dc=u64(@ptr:code),u64(8),u64(0),u64(0),u64(64),u64(0)  code=hex(0102030405060780)     expect ret0=0x8007060504030201
case eof_short   dc=u64(@ptr:code),u64(8),u64(5),u64(0),u64(64),u64(0)  code=hex(0102030405060780)     expect ret0=0
