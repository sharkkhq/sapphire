# Differential test spec for src/sys.asm:diag_err
routine diag_err
source src/sys.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/sys_env.asm" as sapphire
ref_aapcs64 tests/difftest/ref/sys_a64.asm
ref_const import "tests/difftest/fixtures/sys_env.asm" as sapphire

arg file cstr
arg line u64
arg msg cstr
aux st struct
pin_state st
compare mem st[16:24]
compare stderr
case verbose file="foo.asm" line=42 msg="bad token" st=u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0) expect mem:st[16:24]=hex(0100000000000000)
case quiet   file="bar.asm" line=7  msg="silenced"  st=u64(0),u64(0),u64(5),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(1) expect mem:st[16:24]=hex(0600000000000000)
