# Differential test spec for src/x86_dis.asm:dec_osize
routine dec_osize
source tests/difftest/fixtures/wp15_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp15_ref_a64.asm

arg dc struct
arg def64 u64
compare ret0

case b16_def    dc=u64(0),u64(0),u64(0),u64(0),u64(16),u64(0)     def64=0 expect ret0=2
case b16_66     dc=u64(0),u64(0),u64(0),u64(0),u64(16),u64(8)     def64=0 expect ret0=4
case b32_def    dc=u64(0),u64(0),u64(0),u64(0),u64(32),u64(0)     def64=0 expect ret0=4
case b32_66     dc=u64(0),u64(0),u64(0),u64(0),u64(32),u64(8)     def64=0 expect ret0=2
case b64_def    dc=u64(0),u64(0),u64(0),u64(0),u64(64),u64(0)     def64=0 expect ret0=4
case b64_def64  dc=u64(0),u64(0),u64(0),u64(0),u64(64),u64(0)     def64=1 expect ret0=8
case b64_66     dc=u64(0),u64(0),u64(0),u64(0),u64(64),u64(8)     def64=1 expect ret0=2
case b64_rexw   dc=u64(0),u64(0),u64(0),u64(0),u64(64),u64(0x808) def64=0 expect ret0=8
