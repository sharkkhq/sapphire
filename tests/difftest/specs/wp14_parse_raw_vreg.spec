# Differential test spec for src/shader.asm:parse_raw_vreg
routine parse_raw_vreg
source tests/difftest/fixtures/wp14_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp14_ref_a64.asm

arg s cstr
compare ret0

case v0 s="v0" expect ret0=0
case V9 s="V9" expect ret0=9
case v10 s="v10" expect ret0=10
case v31 s="v31" expect ret0=31
case v127 s="v127" expect ret0=127
case v128_oob s="v128" expect ret0=-1
case v01_leadzero s="v01" expect ret0=-1
case v00_leadzero s="v00" expect ret0=-1
case v_only s="v" expect ret0=-1
case v12a s="v12a" expect ret0=-1
case v1234 s="v1234" expect ret0=-1
case other s="x0" expect ret0=-1
case empty s="" expect ret0=-1
