# Differential test spec for src/core_abi.asm:abi_canon_name
routine abi_canon_name
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg abi u64
compare ret0_cstr

case zero   abi=0 expect ret0_cstr="none"
case sysv   abi=1 expect ret0_cstr="sysv_x64"
case win64  abi=2 expect ret0_cstr="win64_x64"
case a64    abi=3 expect ret0_cstr="aapcs64"
case wa64   abi=4 expect ret0_cstr="win64_a64"
case da64   abi=5 expect ret0_cstr="darwin_a64"
case dx64   abi=6 expect ret0_cstr="darwin_x64"
case win32  abi=7 expect ret0_cstr="win32_x86"
case sysv32 abi=8 expect ret0_cstr="sysv_x86"
case oob    abi=9 expect ret0_cstr="none"
