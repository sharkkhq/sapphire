# Differential test spec for src/core_abi.asm:parse_contract_reg_num (3-reg return)
routine w_parse_contract_reg_num
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg name cstr
arg out outbuf
aux st struct
pin_state st
compare ret0
compare mem out[0:24]

# st[184] = ST_ARCH (0=X86, 1=AARCH64)
case a64_x0   name="x0"    out=zero(24) st=zero(184),u64(1),zero(320) expect ret0=1
case a64_w15  name="w15"   out=zero(24) st=zero(184),u64(1),zero(320) expect ret0=1
case a64_x31  name="x31"   out=zero(24) st=zero(184),u64(1),zero(320) expect ret0=0
case a64_v31  name="v31"   out=zero(24) st=zero(184),u64(1),zero(320) expect ret0=1
case a64_bad  name="rax"   out=zero(24) st=zero(184),u64(1),zero(320) expect ret0=0
case x86_rax  name="rax"   out=zero(24) st=zero(512)                  expect ret0=1
case x86_r15  name="r15"   out=zero(24) st=zero(512)                  expect ret0=1
case x86_xmm6 name="xmm6"  out=zero(24) st=zero(512)                  expect ret0=1
case x86_ymm0 name="ymm0"  out=zero(24) st=zero(512)                  expect ret0=1
case x86_bad  name="x0"    out=zero(24) st=zero(512)                  expect ret0=0
