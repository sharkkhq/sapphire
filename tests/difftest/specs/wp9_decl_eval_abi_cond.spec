# Differential test spec for src/core_decl.asm:eval_abi_cond
routine w_eval_abi_cond
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg src cstr
aux arena outbuf
aux st struct
pin_state st
compare ret0

# st[80]=DIAG_QUIET=1, st[192]=ST_ABI (1=sysv_x64, 2=win64_x64, 3=aapcs64, 4=win64_a64, 5=darwin_a64, 6=darwin_x64)
case exact_y   src="aapcs64"  arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(64),u64(1),zero(104),u64(3),zero(312) expect ret0=1
case exact_n   src="sysv_x64" arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(64),u64(1),zero(104),u64(3),zero(312) expect ret0=0
case fam_sysv  src="sysv"     arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(64),u64(1),zero(104),u64(3),zero(312) expect ret0=1
case fam_win   src="win64"    arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(64),u64(1),zero(104),u64(4),zero(312) expect ret0=1
case fam_lp64  src="lp64"     arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(64),u64(1),zero(104),u64(6),zero(312) expect ret0=1
case fam_llp64 src="llp64"    arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(64),u64(1),zero(104),u64(1),zero(312) expect ret0=0
case bad       src="bogus"    arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(64),u64(1),zero(104),u64(3),zero(312) expect ret0=0
