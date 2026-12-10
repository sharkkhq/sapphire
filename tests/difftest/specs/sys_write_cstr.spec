# Differential test spec for src/sys.asm:write_cstr
routine write_cstr
source src/sys.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/sys_env.asm" as sapphire
ref_aapcs64 tests/difftest/ref/sys_a64.asm
ref_const import "tests/difftest/fixtures/sys_env.asm" as sapphire

arg fd u64
arg s cstr
compare stderr
case empty fd=2 s=""
case msg   fd=2 s="sapphire-sys\n"
