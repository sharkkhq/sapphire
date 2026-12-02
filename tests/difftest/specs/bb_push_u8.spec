# Differential test spec for bb_push_u8
# Portable fixture vs original src/elf64_obj.asm:bb_push_u8 (reference mode)

routine bb_push_u8
source tests/fixtures/portable/bb_push_u8.asm
ref_aapcs64 tests/difftest/ref/elf64_obj_a64.asm:bb_push_u8
ref_const BB_PTR = 0
ref_const BB_LEN = 8

arg bb struct
arg val u64
aux data outbuf

# Compare bb.len and bb.cap (bytes 8..24; skip bb.ptr at 0..8 which is a runtime address)
compare mem bb[8:24]
compare mem data

case push_first      bb=u64(@ptr:data),u64(0),u64(4)  val='K'                  data=fill(4,0xaa)   expect mem:bb[8:24]=hex(01000000000000000400000000000000) expect mem:data=hex(4baaaaaa)
case push_mid        bb=u64(@ptr:data),u64(2),u64(4)  val=0x80                 data=hex(4b79aaaa)  expect mem:bb[8:24]=hex(03000000000000000400000000000000) expect mem:data=hex(4b7980aa)
case push_at_guard   bb=u64(@ptr:data),u64(3),u64(4)  val=0xff                 data=hex(4b7980aa)  expect mem:bb[8:24]=hex(04000000000000000400000000000000) expect mem:data=hex(4b7980ff)
case push_sole_byte  bb=u64(@ptr:data),u64(0),u64(1)  val=0x5a                 data=hex(00)        expect mem:bb[8:24]=hex(01000000000000000100000000000000) expect mem:data=hex(5a)
case push_trunc_u64  bb=u64(@ptr:data),u64(1),u64(4)  val=0xdeadbeef0000003c   data=fill(4,0x11)   expect mem:bb[8:24]=hex(02000000000000000400000000000000) expect mem:data=hex(113c1111)

generate count=20 seed=99 max_len=64 preset=bb_push_u8
