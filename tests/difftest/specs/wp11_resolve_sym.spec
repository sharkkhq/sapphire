# Differential test spec for src/core.asm:resolve_sym
routine w_resolve_sym
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

arg ex struct
arg out outbuf
aux s_cli cstr
aux s_abi cstr
aux s_sa cstr
aux syms struct
aux st struct
pin_state st
compare ret0
compare mem out[0:32]
case priv_lbl ex=u64(7),u64(1),u64(0),zero(40) out=zero(32) s_cli="CLI_X" s_abi="abi" s_sa="stack_align" syms=u64(0),zero(48),u64(0x401000),u64(1),zero(56) st=zero(104),u64(@ptr:syms),zero(488),u64(-1),zero(800) expect ret0=1
case cli_define ex=u64(2),zero(32),u64(@ptr:s_cli),zero(16) out=zero(32) s_cli="CLI_X" s_abi="abi" s_sa="stack_align" syms=zero(128) st=zero(104),u64(@ptr:syms),zero(488),u64(-1),zero(800) expect ret0=1
case abi_const ex=u64(4),zero(24),u64(@ptr:s_abi),u64(@ptr:s_sa),zero(16) out=zero(32) s_cli="CLI_X" s_abi="abi" s_sa="stack_align" syms=zero(128) st=zero(104),u64(@ptr:syms),zero(488),u64(-1),zero(48),u64(1),zero(744) expect ret0=1
