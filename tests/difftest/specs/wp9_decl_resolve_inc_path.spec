# Differential test spec for src/core_decl.asm:resolve_inc_path
routine resolve_inc_path
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg cur_file cstr
arg rel cstr
aux arena outbuf
aux st struct
pin_state st
compare ret0_cstr
compare ret1

case rel_hit  cur_file="tests/difftest/fixtures/wp9_env.asm" rel="wp9_advise_contracts.asm" arena=zero(8192) st=u64(@ptr:arena),u64(@ptr:arena+8192),zero(1744) expect ret0_cstr="tests/difftest/fixtures/wp9_advise_contracts.asm" expect ret1=0
case rel_miss cur_file="tests/difftest/fixtures/wp9_env.asm" rel="no_such.asm"              arena=zero(8192) st=u64(@ptr:arena),u64(@ptr:arena+8192),zero(1744) expect ret0_cstr="tests/difftest/fixtures/no_such.asm" expect ret1=0
case abs_miss cur_file="tests/difftest/fixtures/wp9_env.asm" rel="/no_such.asm"             arena=zero(8192) st=u64(@ptr:arena),u64(@ptr:arena+8192),zero(1744) expect ret0_cstr="/no_such.asm" expect ret1=0
