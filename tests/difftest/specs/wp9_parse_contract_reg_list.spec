# Differential test spec for src/core_abi.asm:parse_contract_reg_list (8-arg param record)
routine w_parse_contract_reg_list
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg src cstr
arg allow_flags u64
arg out outbuf
aux arena outbuf
aux st struct
pin_state st
compare ret0
compare mem out[0:32]

# st[80]=DIAG_QUIET=1, st[184]=ARCH_AARCH64=1, st[192]=ABI_AAPCS64=3
case none      src="none\n"              allow_flags=1 out=zero(32) arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(64),u64(1),zero(96),u64(1),u64(3),zero(312) expect ret0=0
case flags_ok  src="x0, flags\n"         allow_flags=1 out=zero(32) arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(64),u64(1),zero(96),u64(1),u64(3),zero(312) expect ret0=1
case range_gp  src="x0..x3, v1..v2\n"    allow_flags=0 out=zero(32) arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(64),u64(1),zero(96),u64(1),u64(3),zero(312) expect ret0=0
case abi_roles src="abi.arg0, abi.volatile_gp\n" allow_flags=1 out=zero(32) arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(64),u64(1),zero(96),u64(1),u64(3),zero(312) expect ret0=1
case bad_reg   src="bogus\n"             allow_flags=0 out=zero(32) arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(64),u64(1),zero(96),u64(1),u64(3),zero(312) expect ret0=0
