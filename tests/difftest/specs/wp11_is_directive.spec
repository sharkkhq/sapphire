# Differential test spec for src/core.asm:is_directive
routine is_directive
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

arg name cstr
compare ret0
case dir_bits name="bits" expect ret0=1
case dir_region_upper name="REGION" expect ret0=1
case dir_pin name="pin" expect ret0=1
case not_dir name="my_label" expect ret0=0
