# Differential test spec for src/sys.asm:write_fd
routine write_fd
source src/sys.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/sys_env.asm" as sapphire
ref_aapcs64 tests/difftest/ref/sys_a64.asm
ref_const import "tests/difftest/fixtures/sys_env.asm" as sapphire

arg fd u64
arg buf buf
arg len u64
compare stderr
case empty fd=2 buf=hex(00) len=0
case hello fd=2 buf="hello\n" len=6
case bin   fd=2 buf=hex(4142430a) len=4
