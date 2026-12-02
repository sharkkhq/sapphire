# Differential test spec for src/core_emit.asm:out_src_line
routine out_src_line
source tests/difftest/fixtures/wp10/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp10/ref_a64.asm

arg mod_idx u64
arg line_num u64
arg file_path cstr
aux out outbuf
aux src cstr
aux mods struct
aux st struct
pin_state st
compare mem out[0:64]
compare mem st[32:40]

# Module (56B): +24 MOD_SRC; st: +24 ST_OUT_BUF, +32 ST_OUT_LEN, +40 ST_OUT_CAP, +272 ST_MODS, +280 ST_MOD_LEN
case line1 mod_idx=0 line_num=1 file_path="a.asm" out=zero(64) src="nop\nret\n" mods=zero(24),u64(@ptr:src),zero(24) st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(224),u64(@ptr:mods),u64(1),zero(224)
case line2_crlf mod_idx=0 line_num=2 file_path="a.asm" out=zero(64) src="nop\r\nmov x0, 1\r\n" mods=zero(24),u64(@ptr:src),zero(24) st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(224),u64(@ptr:mods),u64(1),zero(224)
case oob_line mod_idx=0 line_num=9 file_path="a.asm" out=zero(64) src="nop\n" mods=zero(24),u64(@ptr:src),zero(24) st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(224),u64(@ptr:mods),u64(1),zero(224)
case invalid_mod mod_idx=-1 line_num=1 file_path="a.asm" out=zero(64) src="nop\n" mods=zero(24),u64(@ptr:src),zero(24) st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(224),u64(@ptr:mods),u64(1),zero(224)
