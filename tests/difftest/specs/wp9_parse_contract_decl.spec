# Differential test spec for src/core_abi.asm:parse_contract_decl (7-arg param record)
routine w_parse_contract_decl
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg src cstr
arg out outbuf
aux arena outbuf
aux ctbuf outbuf
aux st struct
pin_state st
compare ret0
compare mem out[0:88]

# st[0]=ARENA_CUR, st[8]=ARENA_END, st[80]=DIAG_QUIET=1, st[184]=ARCH_A64=1, st[192]=ABI_AAPCS64=3, st[248]=ST_CONTRACTS=@ptr:ctbuf
case full   src="my_fn\ninputs x0, x1\noutputs x0\nclobbers x2, flags\nstack_max 64\nstack_net 0\ncallback\nend\n" out=zero(88) arena=zero(16384) ctbuf=zero(1024) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(64),u64(1),zero(96),u64(1),u64(3),zero(48),u64(@ptr:ctbuf),zero(256) expect ret0=1
case noret  src="die\ninputs x0\nnoreturn\nend\n" out=zero(88) arena=zero(16384) ctbuf=zero(1024) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(64),u64(1),zero(96),u64(1),u64(3),zero(48),u64(@ptr:ctbuf),zero(256) expect ret0=1
case bad_cl src="bad\nunknown_clause\nend\n" out=zero(88) arena=zero(16384) ctbuf=zero(1024) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(64),u64(1),zero(96),u64(1),u64(3),zero(48),u64(@ptr:ctbuf),zero(256) expect ret0=1
case eof    src="unterm\ninputs x0\n" out=zero(88) arena=zero(16384) ctbuf=zero(1024) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(64),u64(1),zero(96),u64(1),u64(3),zero(48),u64(@ptr:ctbuf),zero(256) expect ret0=0
