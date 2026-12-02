# Differential test spec for src/core_abi.asm:parse_dll_import (8-arg param record)
routine w_parse_dll_import
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg src cstr
arg out outbuf
aux arena outbuf
aux tmpbuf outbuf
aux st struct
pin_state st
compare ret0
compare mem out[0:16]

# st[0]=ARENA_CUR, st[8]=ARENA_END, st[80]=DIAG_QUIET=1, st[88]=ST_TMP_BUF=@ptr:tmpbuf
case valid   src="k32, \"KERNEL32.dll\"\nExitProcess\nWriteFile\nend\n" out=zero(16) arena=zero(65536) tmpbuf=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(64),u64(1),u64(@ptr:tmpbuf),zero(416) expect ret0=1
case bad_hdr src="123\n" out=zero(16) arena=zero(65536) tmpbuf=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(64),u64(1),u64(@ptr:tmpbuf),zero(416) expect ret0=0
case unterm  src="k32, \"KERNEL32.dll\"\nExitProcess\n" out=zero(16) arena=zero(65536) tmpbuf=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(64),u64(1),u64(@ptr:tmpbuf),zero(416) expect ret0=0
