# Differential test spec for src/x86_dis.asm:dec_u8
routine dec_u8
source tests/difftest/fixtures/wp15_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp15_ref_a64.asm

arg dc struct
aux code buf
compare ret0
compare ret1
compare mem dc[16:24]

case ok_mid   dc=u64(@ptr:code),u64(4),u64(1),u64(0),u64(64),u64(0) code=hex(11ab3344) expect ret0=0xab
case ok_last  dc=u64(@ptr:code),u64(4),u64(3),u64(0),u64(64),u64(0) code=hex(11ab33ff) expect ret0=0xff
case eof      dc=u64(@ptr:code),u64(4),u64(4),u64(0),u64(64),u64(0) code=hex(11ab33ff) expect ret0=0
