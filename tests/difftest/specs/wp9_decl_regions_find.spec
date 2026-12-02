# Differential test spec for src/core_decl.asm:find_region & find_or_create_region
routine find_or_create_region
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg mid u64
arg name cstr
aux rname cstr
aux regs struct
aux st struct
pin_state st
compare ret0
compare mem st[376:384]

# st[376]=ST_REG_LEN, st[424]=ST_REG_ARR=@ptr:regs
case create_new mid=0 name="text" rname="data" regs=zero(512) st=zero(376),u64(0),zero(40),u64(@ptr:regs),zero(80) expect ret0=0
case find_hit   mid=0 name="data" rname="data" regs=u64(0),u64(@ptr:rname),zero(496) st=zero(376),u64(1),zero(40),u64(@ptr:regs),zero(80) expect ret0=0
