# Differential test spec for src/core_abi.asm:parse_pin_decl
routine w_parse_pin_decl
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg src cstr
arg out outbuf
aux arena outbuf
aux st struct
pin_state st
compare ret0
compare mem out[0:64]

# st[0]=ARENA_CUR, st[8]=ARENA_END, st[80]=DIAG_QUIET=1, st[240]=ST_ACT_REG=-1
case valid    src="state @ sysv_x64:r15, aapcs64:x28\n" out=zero(64) arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(64),u64(1),zero(152),u64(-1),zero(264) expect ret0=1
case bad_reg  src="state @ sysv_x64:rax\n"              out=zero(64) arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(64),u64(1),zero(152),u64(-1),zero(264) expect ret0=0
case dup_prof src="state @ sysv_x64:r15, sysv_x64:r14\n" out=zero(64) arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(64),u64(1),zero(152),u64(-1),zero(264) expect ret0=0
case bad_name src="stack @ sysv_x64:r15\n"              out=zero(64) arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(64),u64(1),zero(152),u64(-1),zero(264) expect ret0=0
case in_reg   src="state @ sysv_x64:r15\n"              out=zero(64) arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(64),u64(1),zero(152),u64(0),zero(264)  expect ret0=0
case bad_prof src="state @ bogus:r15\n"                 out=zero(64) arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(64),u64(1),zero(152),u64(-1),zero(264) expect ret0=0
