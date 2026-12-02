# Differential test spec for src/core_abi.asm:pin_find, pin_find_by_reg, pin_active_reg
routine pin_find
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg name cstr
aux pname cstr
aux pins struct
aux st struct
pin_state st
compare ret0

# st[264] = ST_PINS, st[272] = ST_PIN_LEN
case empty name="state" pname="state" pins=zero(64) st=zero(512) expect ret0=0
case miss  name="other" pname="state" pins=u64(@ptr:pname),u64(15),u64(-1),u64(28),u64(-1),u64(-1),u64(-1),u64(1) st=zero(264),u64(@ptr:pins),u64(1),zero(232) expect ret0=0
