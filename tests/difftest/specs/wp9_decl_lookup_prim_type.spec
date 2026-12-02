# Differential test spec for src/core_decl.asm:lookup_prim_type
routine lookup_prim_type
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg name cstr
arg cbits u64
aux st struct
pin_state st
compare ret0

case u8       name="u8"      cbits=64 st=zero(512)                  expect ret0=1
case i16      name="i16"     cbits=64 st=zero(512)                  expect ret0=2
case f32      name="f32"     cbits=64 st=zero(512)                  expect ret0=4
case u64      name="u64"     cbits=64 st=zero(512)                  expect ret0=8
case ptr64    name="ptr"     cbits=64 st=zero(512)                  expect ret0=8
case ptr32    name="usize"   cbits=32 st=zero(512)                  expect ret0=4
case cl_lp64  name="c_long"  cbits=64 st=zero(192),u64(3),zero(312) expect ret0=8
case cl_win64 name="c_ulong" cbits=64 st=zero(192),u64(2),zero(312) expect ret0=4
case unknown  name="MyType"  cbits=64 st=zero(512)                  expect ret0=0
