# Differential test spec for src/core_abi.asm:abi_lookup_const
routine abi_lookup_const
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg name cstr
aux st struct
pin_state st
compare ret0
compare ret1

# st[192] = ST_ABI (1=sysv_x64, 2=win64_x64, 3=aapcs64, 4=win64_a64, 5=darwin_a64, 6=darwin_x64)
case none_abi    name="SHADOW_SIZE" st=zero(512)                                 expect ret0=0   expect ret1=0
case shadow_w64  name="SHADOW_SIZE" st=zero(192),u64(2),zero(312)                expect ret0=32  expect ret1=1
case shadow_sysv name="SHADOW_SIZE" st=zero(192),u64(1),zero(312)                expect ret0=0   expect ret1=1
case salign      name="STACK_ALIGN" st=zero(192),u64(3),zero(312)                expect ret0=16  expect ret1=1
case ptrsz       name="PTR_SIZE"    st=zero(192),u64(3),zero(312)                expect ret0=8   expect ret1=1
case long_w64    name="long_size"   st=zero(192),u64(4),zero(312)                expect ret0=4   expect ret1=1
case long_lp64   name="LONG_SIZE"   st=zero(192),u64(3),zero(312)                expect ret0=8   expect ret1=1
case int_w64     name="INT_ARGS"    st=zero(192),u64(2),zero(312)                expect ret0=4   expect ret1=1
case int_sysv    name="INT_ARGS"    st=zero(192),u64(1),zero(312)                expect ret0=6   expect ret1=1
case int_a64     name="INT_ARGS"    st=zero(192),u64(3),zero(312)                expect ret0=8   expect ret1=1
case fp_w64      name="FP_ARGS"     st=zero(192),u64(2),zero(312)                expect ret0=4   expect ret1=1
case fp_a64      name="FP_ARGS"     st=zero(192),u64(3),zero(312)                expect ret0=8   expect ret1=1
case rz_sysv     name="RED_ZONE"    st=zero(192),u64(1),zero(312)                expect ret0=128 expect ret1=1
case rz_a64      name="RED_ZONE"    st=zero(192),u64(3),zero(312)                expect ret0=0   expect ret1=1
case iswin_y     name="IS_WINDOWS"  st=zero(192),u64(2),zero(312)                expect ret0=1   expect ret1=1
case iswin_n     name="IS_WINDOWS"  st=zero(192),u64(5),zero(312)                expect ret0=0   expect ret1=1
case islp64_y    name="IS_LP64"     st=zero(192),u64(6),zero(312)                expect ret0=1   expect ret1=1
case islp64_n    name="IS_LP64"     st=zero(192),u64(4),zero(312)                expect ret0=0   expect ret1=1
case unknown     name="NO_SUCH"     st=zero(192),u64(3),zero(312)                expect ret0=0   expect ret1=0
