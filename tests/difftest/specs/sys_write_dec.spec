# Differential test spec for src/sys.asm:write_dec
routine write_dec
source src/sys.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/sys_env.asm" as sapphire
ref_aapcs64 tests/difftest/ref/sys_a64.asm
ref_const import "tests/difftest/fixtures/sys_env.asm" as sapphire

arg fd u64
arg val u64
compare stderr
case zero    fd=2 val=0
case pos     fd=2 val=123456789
case neg     fd=2 val=-42
case i64_max fd=2 val=0x7fffffffffffffff
case i64_min fd=2 val=0x8000000000000000
