# Differential test spec for src/core_abi.asm:pin_find_by_reg
routine pin_find_by_reg
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg abi u64
arg rnum u64
aux pins struct
aux st struct
pin_state st
compare ret0

case bad_abi abi=0 rnum=15 pins=zero(64) st=zero(512) expect ret0=0
case neg_reg abi=1 rnum=0xffffffffffffffff pins=zero(64) st=zero(512) expect ret0=0
case miss    abi=1 rnum=14 pins=u64(0),u64(15),u64(-1),u64(28),u64(-1),u64(-1),u64(-1),u64(1) st=zero(264),u64(@ptr:pins),u64(1),zero(232) expect ret0=0
