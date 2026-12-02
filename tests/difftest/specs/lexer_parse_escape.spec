# Differential test spec for src/lexer.asm:parse_escape
routine parse_escape
source tests/difftest/fixtures/wp2_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp2_ref_a64.asm

arg src buf
arg slen u64
arg pos struct
arg file cstr
arg line u64
aux st struct
pin_state st
compare ret0
compare ret1
compare mem pos[0:8]
compare mem st[16:24]
case esc_n      src="n"     slen=1 pos=u64(0) file="t.asm" line=1 st=u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(1),u64(0),u64(0),u64(0),u64(0) expect ret0=10 expect ret1=1 expect mem:pos[0:8]=hex(0100000000000000)
case esc_r      src="r"     slen=1 pos=u64(0) file="t.asm" line=1 st=u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(1),u64(0),u64(0),u64(0),u64(0) expect ret0=13 expect ret1=1
case esc_t      src="t"     slen=1 pos=u64(0) file="t.asm" line=1 st=u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(1),u64(0),u64(0),u64(0),u64(0) expect ret0=9  expect ret1=1
case esc_0      src="0"     slen=1 pos=u64(0) file="t.asm" line=1 st=u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(1),u64(0),u64(0),u64(0),u64(0) expect ret0=0  expect ret1=1
case esc_bs     src="\\"    slen=1 pos=u64(0) file="t.asm" line=1 st=u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(1),u64(0),u64(0),u64(0),u64(0) expect ret0=92 expect ret1=1
case esc_dq     src="\""    slen=1 pos=u64(0) file="t.asm" line=1 st=u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(1),u64(0),u64(0),u64(0),u64(0) expect ret0=34 expect ret1=1
case esc_hex    src="x7a"   slen=3 pos=u64(0) file="t.asm" line=1 st=u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(1),u64(0),u64(0),u64(0),u64(0) expect ret0=0x7a expect ret1=1 expect mem:pos[0:8]=hex(0300000000000000)
case esc_hex_up src="xFF"   slen=3 pos=u64(0) file="t.asm" line=1 st=u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(1),u64(0),u64(0),u64(0),u64(0) expect ret0=0xff expect ret1=1
case bad_esc    src="z"     slen=1 pos=u64(0) file="t.asm" line=2 st=u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(1),u64(0),u64(0),u64(0),u64(0) expect ret0=0  expect ret1=0 expect mem:st[16:24]=hex(0100000000000000)
case bad_hex1   src="x4"    slen=2 pos=u64(0) file="t.asm" line=3 st=u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(1),u64(0),u64(0),u64(0),u64(0) expect ret0=0  expect ret1=0 expect mem:st[16:24]=hex(0100000000000000)
case bad_hex2   src="x4g"   slen=3 pos=u64(0) file="t.asm" line=4 st=u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(1),u64(0),u64(0),u64(0),u64(0) expect ret0=0  expect ret1=0 expect mem:st[16:24]=hex(0100000000000000)
case unterm     src="a"     slen=1 pos=u64(1) file="t.asm" line=5 st=u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(1),u64(0),u64(0),u64(0),u64(0) expect ret0=0  expect ret1=0 expect mem:st[16:24]=hex(0100000000000000)
