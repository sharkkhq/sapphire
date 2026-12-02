# Differential test spec for src/sys.asm:write_file
routine write_file
source src/sys.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/sys_env.asm" as kyogre
ref_aapcs64 tests/difftest/ref/sys_a64.asm
ref_const import "tests/difftest/fixtures/sys_env.asm" as kyogre

arg path cstr
arg buf buf
arg len u64
compare ret0
case bad_path path="/nonexistent_dir_kyogre_xyz/out.bin" buf="abc" len=3 expect ret0=-1
case ok_write path="/tmp/opencode/ky_difftest_wf.tmp"    buf="kyogre-wf\n" len=10 expect ret0=0
