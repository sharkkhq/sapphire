# Differential test spec for src/sapphire.asm:finalize_abi_opt
routine w_finalize_abi_opt
source tests/difftest/fixtures/sapphire_opts.asm
ref_aapcs64 tests/difftest/ref/sapphire_opts_a64.asm
arg abi_s cstr
arg cur_arch u64
arg arch_exp u64
arg out_name outbuf
aux st struct
pin_state st
compare ret0 out_name

# ret0 = (ok << 16) | (ST_ARCH << 8) | ST_ABI
case unset       abi_s=""         cur_arch=0 arch_exp=0 out_name=zero(32) st=zero(48) expect ret0=0x10000
case none        abi_s="none"     cur_arch=1 arch_exp=1 out_name=zero(32) st=zero(48) expect ret0=0x10100
case aapcs64_imp abi_s="aapcs64"  cur_arch=0 arch_exp=0 out_name=zero(32) st=zero(48) expect ret0=0x10103
case sysv_x64    abi_s="sysv_x64" cur_arch=0 arch_exp=1 out_name=zero(32) st=zero(48) expect ret0=0x10001
case conflict    abi_s="aapcs64"  cur_arch=0 arch_exp=1 out_name=zero(32) st=zero(48) expect ret0=0x00000
case fam_sysv_x  abi_s="sysv"     cur_arch=0 arch_exp=1 out_name=zero(32) st=zero(48) expect ret0=0x10001
case fam_sysv_a  abi_s="linux"    cur_arch=1 arch_exp=1 out_name=zero(32) st=zero(48) expect ret0=0x10103
case fam_win_x   abi_s="win64"    cur_arch=0 arch_exp=1 out_name=zero(32) st=zero(48) expect ret0=0x10002
case fam_win_a   abi_s="windows"  cur_arch=1 arch_exp=1 out_name=zero(32) st=zero(48) expect ret0=0x10104
case fam_dar_x   abi_s="darwin"   cur_arch=0 arch_exp=1 out_name=zero(32) st=zero(48) expect ret0=0x10006
case fam_dar_a   abi_s="macos"    cur_arch=1 arch_exp=1 out_name=zero(32) st=zero(48) expect ret0=0x10105
case bad_lp64    abi_s="lp64"     cur_arch=0 arch_exp=0 out_name=zero(32) st=zero(48) expect ret0=0x00000
case bad_unknown abi_s="bogus"    cur_arch=0 arch_exp=0 out_name=zero(32) st=zero(48) expect ret0=0x00000
