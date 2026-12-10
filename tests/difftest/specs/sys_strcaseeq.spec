# Differential test spec for src/sys.asm:strcaseeq
routine strcaseeq
source src/sys.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/sys_env.asm" as sapphire
ref_aapcs64 tests/difftest/ref/sys_a64.asm
ref_const import "tests/difftest/fixtures/sys_env.asm" as sapphire

arg a cstr
arg b cstr
compare ret0
case empty     a=""       b=""       expect ret0=1
case same      a="Sapphire" b="sapphire" expect ret0=1
case upper     a="SYSV64" b="sysv64" expect ret0=1
case diff      a="Sapphire" b="Kyogrf" expect ret0=0
case prefix    a="Kyo"    b="Sapphire" expect ret0=0
generate count=16 seed=77 max_len=32
