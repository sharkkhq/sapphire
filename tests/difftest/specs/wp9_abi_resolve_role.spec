# Differential test spec for src/core_abi.asm:abi_resolve_role (4-reg return)
routine w_abi_resolve_role
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg role cstr
arg out outbuf
aux st struct
pin_state st
compare ret0
compare mem out[0:32]

# st[192] = ST_ABI (1=sysv_x64, 2=win64_x64, 3=aapcs64)
case no_abi      role="arg0"            out=zero(32) st=zero(512)                  expect ret0=0
case a64_arg0    role="arg0"            out=zero(32) st=zero(192),u64(3),zero(312) expect ret0=1
case a64_arg7    role="arg7"            out=zero(32) st=zero(192),u64(3),zero(312) expect ret0=1
case x64_arg0    role="arg0"            out=zero(32) st=zero(192),u64(1),zero(312) expect ret0=1
case x64_arg5    role="arg5"            out=zero(32) st=zero(192),u64(1),zero(312) expect ret0=1
case x64_arg6    role="arg6"            out=zero(32) st=zero(192),u64(1),zero(312) expect ret0=0
case w64_arg3    role="arg3"            out=zero(32) st=zero(192),u64(2),zero(312) expect ret0=1
case w64_arg4    role="arg4"            out=zero(32) st=zero(192),u64(2),zero(312) expect ret0=0
case x64_ret0    role="ret0"            out=zero(32) st=zero(192),u64(1),zero(312) expect ret0=1
case x64_ret1    role="ret1"            out=zero(32) st=zero(192),u64(1),zero(312) expect ret0=1
case w64_ret1    role="ret1"            out=zero(32) st=zero(192),u64(2),zero(312) expect ret0=1
case a64_farg7   role="farg7"           out=zero(32) st=zero(192),u64(3),zero(312) expect ret0=2
case w64_farg4   role="farg4"           out=zero(32) st=zero(192),u64(2),zero(312) expect ret0=0
case a64_fret1   role="fret1"           out=zero(32) st=zero(192),u64(3),zero(312) expect ret0=2
case a64_fs7     role="fs7"             out=zero(32) st=zero(192),u64(3),zero(312) expect ret0=2
case x64_fs0     role="fs0"             out=zero(32) st=zero(192),u64(1),zero(312) expect ret0=0
case w64_fs9     role="fs9"             out=zero(32) st=zero(192),u64(2),zero(312) expect ret0=2
case a64_s9      role="s9"              out=zero(32) st=zero(192),u64(3),zero(312) expect ret0=1
case x64_s5      role="s5"              out=zero(32) st=zero(192),u64(1),zero(312) expect ret0=1
case x64_s6      role="s6"              out=zero(32) st=zero(192),u64(1),zero(312) expect ret0=0
case w64_s7      role="s7"              out=zero(32) st=zero(192),u64(2),zero(312) expect ret0=1
case a64_t1      role="t1"              out=zero(32) st=zero(192),u64(3),zero(312) expect ret0=1
case x64_t0      role="t0"              out=zero(32) st=zero(192),u64(1),zero(312) expect ret0=1
case a64_lr      role="lr"              out=zero(32) st=zero(192),u64(3),zero(312) expect ret0=1
case x64_lr      role="lr"              out=zero(32) st=zero(192),u64(1),zero(312) expect ret0=4
case a64_vol     role="volatile"        out=zero(32) st=zero(192),u64(3),zero(312) expect ret0=3
case x64_vol     role="volatile"        out=zero(32) st=zero(192),u64(1),zero(312) expect ret0=3
case w64_volgp   role="volatile_gp"     out=zero(32) st=zero(192),u64(2),zero(312) expect ret0=3
case a64_csgp    role="callee_saved_gp" out=zero(32) st=zero(192),u64(3),zero(312) expect ret0=3
case x64_csgp    role="callee_saved_gp" out=zero(32) st=zero(192),u64(1),zero(312) expect ret0=3
case w64_csvec   role="callee_saved_vec" out=zero(32) st=zero(192),u64(2),zero(312) expect ret0=3
case bad_role    role="bogus"           out=zero(32) st=zero(192),u64(3),zero(312) expect ret0=0
