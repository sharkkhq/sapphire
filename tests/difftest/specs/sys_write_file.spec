# Differential test spec for src/sys.asm:write_file
routine write_file
source src/sys.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/sys_env.asm" as sapphire
ref_aapcs64 tests/difftest/ref/sys_a64.asm
ref_const import "tests/difftest/fixtures/sys_env.asm" as sapphire

arg path cstr
arg buf buf
arg len u64
compare ret0
case bad_path path="/nonexistent_dir_sapphire_xyz/out.bin" buf="abc" len=3 expect ret0=-1
case ok_write path="/tmp/opencode/ky_difftest_wf.tmp"    buf="sapphire-wf\n" len=10 expect ret0=0
