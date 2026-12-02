# Differential test spec for src/core_abi.asm:abi_phys_reg_name
routine abi_phys_reg_name
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg abi u64
arg rnum u64
compare ret0_cstr

case x64_rax  abi=1 rnum=0  expect ret0_cstr="rax"
case x64_r15  abi=1 rnum=15 expect ret0_cstr="r15"
case x64_oob  abi=1 rnum=16 expect ret0_cstr="?"
case a64_x0   abi=3 rnum=0  expect ret0_cstr="x0"
case a64_x28  abi=3 rnum=28 expect ret0_cstr="x28"
case a64_x30  abi=3 rnum=30 expect ret0_cstr="x30"
case a64_oob  abi=3 rnum=31 expect ret0_cstr="?"
case neg      abi=3 rnum=0xffffffffffffffff expect ret0_cstr="?"
