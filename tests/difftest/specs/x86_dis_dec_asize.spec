# Differential test spec for src/x86_dis.asm:dec_asize
routine dec_asize
source tests/difftest/fixtures/wp15_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp15_ref_a64.asm

arg dc struct
compare ret0

case b16_def  dc=u64(0),u64(0),u64(0),u64(0),u64(16),u64(0)  expect ret0=16
case b16_67   dc=u64(0),u64(0),u64(0),u64(0),u64(16),u64(16) expect ret0=32
case b32_def  dc=u64(0),u64(0),u64(0),u64(0),u64(32),u64(0)  expect ret0=32
case b32_67   dc=u64(0),u64(0),u64(0),u64(0),u64(32),u64(16) expect ret0=16
case b64_def  dc=u64(0),u64(0),u64(0),u64(0),u64(64),u64(0)  expect ret0=64
case b64_67   dc=u64(0),u64(0),u64(0),u64(0),u64(64),u64(16) expect ret0=32
