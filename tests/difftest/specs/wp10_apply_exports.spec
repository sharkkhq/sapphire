# Differential test spec for src/core_emit.asm:apply_exports
routine apply_exports
source tests/difftest/fixtures/wp10/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp10/ref_a64.asm

aux s_foo cstr
aux s_bar cstr
aux s_ext cstr
aux syms struct
aux exps struct
aux st struct
pin_state st
compare ret0
compare mem st[16:24]
compare mem syms[112:120]

# Symbol(128B): +0 kind, +8 name, +16 mod, +112 obj_meta; ExportDecl(40B): +0 mod, +8 name, +16 meta, +24 file, +32 line
case valid_export s_foo="foo" s_bar="bar" s_ext="ext_fn" syms=u64(0),u64(@ptr:s_foo),u64(0),zero(104) exps=u64(0),u64(@ptr:s_foo),u64(0x50),u64(0),u64(1),zero(40) st=zero(80),u64(1),zero(200),u64(@ptr:syms),u64(1),zero(56),u64(@ptr:exps),u64(1),zero(136) expect ret0=1
case repeat_compat s_foo="foo" s_bar="bar" s_ext="ext_fn" syms=u64(0),u64(@ptr:s_foo),u64(0),zero(104) exps=u64(0),u64(@ptr:s_foo),u64(0x50),u64(0),u64(1),u64(0),u64(@ptr:s_foo),u64(0x00),u64(0),u64(2) st=zero(80),u64(1),zero(200),u64(@ptr:syms),u64(1),zero(56),u64(@ptr:exps),u64(2),zero(136) expect ret0=1
case repeat_conflict s_foo="foo" s_bar="bar" s_ext="ext_fn" syms=u64(0),u64(@ptr:s_foo),u64(0),zero(104) exps=u64(0),u64(@ptr:s_foo),u64(0x02),u64(0),u64(1),u64(0),u64(@ptr:s_foo),u64(0x04),u64(0),u64(2) st=zero(80),u64(1),zero(200),u64(@ptr:syms),u64(1),zero(56),u64(@ptr:exps),u64(2),zero(136) expect ret0=0
case undef_and_extern s_foo="foo" s_bar="bar" s_ext="ext_fn" syms=u64(4),u64(@ptr:s_ext),u64(0),zero(104) exps=u64(0),u64(@ptr:s_bar),u64(0),u64(0),u64(1),u64(0),u64(@ptr:s_ext),u64(0),u64(0),u64(2) st=zero(80),u64(1),zero(200),u64(@ptr:syms),u64(1),zero(56),u64(@ptr:exps),u64(2),zero(136) expect ret0=0
