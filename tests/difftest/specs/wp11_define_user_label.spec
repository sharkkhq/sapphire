# Differential test spec for src/core.asm:define_user_label
routine w_define_user_label
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

arg args struct
aux s_lbl cstr
aux s_file cstr
aux scp struct
aux syms struct
aux stmts struct
aux st struct
pin_state st
compare mem scp[0:8]
compare mem st[112:120]
compare mem st[136:144]
case ord_lbl args=u64(0),u64(@ptr:s_lbl),u64(0),u64(@ptr:scp),u64(64),u64(@ptr:s_file),u64(4) s_lbl="my_fn" s_file="t.asm" scp=u64(-1) syms=zero(256) stmts=zero(256) st=zero(16),u64(1),zero(80),u64(@ptr:syms),zero(16),u64(@ptr:stmts),zero(224),u64(-1),zero(632)
case loc_lbl args=u64(1),u64(@ptr:s_lbl),u64(0),u64(@ptr:scp),u64(64),u64(@ptr:s_file),u64(8) s_lbl=".L1" s_file="t.asm" scp=u64(0) syms=zero(256) stmts=zero(256) st=zero(16),u64(1),zero(80),u64(@ptr:syms),zero(16),u64(@ptr:stmts),zero(224),u64(-1),zero(632)
