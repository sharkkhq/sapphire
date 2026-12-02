# Differential test spec for src/core_decl.asm:eval_arch_cond
routine w_eval_arch_cond
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg src cstr
arg cbits u64
aux arena outbuf
aux st struct
pin_state st
compare ret0

# st[80]=DIAG_QUIET=1, st[184]=ST_ARCH (0=X86, 1=AARCH64)
case x86_yes   src="x86"     cbits=64 arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(64),u64(1),zero(96),u64(0),zero(320) expect ret0=1
case x86_no    src="x86"     cbits=64 arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(64),u64(1),zero(96),u64(1),zero(320) expect ret0=0
case x16_yes   src="x86_16"  cbits=16 arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(64),u64(1),zero(96),u64(0),zero(320) expect ret0=1
case x32_yes   src="x86_32"  cbits=32 arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(64),u64(1),zero(96),u64(0),zero(320) expect ret0=1
case x64_yes   src="amd64"   cbits=64 arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(64),u64(1),zero(96),u64(0),zero(320) expect ret0=1
case x64_no    src="x86_64"  cbits=32 arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(64),u64(1),zero(96),u64(0),zero(320) expect ret0=0
case a64_yes   src="aarch64" cbits=64 arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(64),u64(1),zero(96),u64(1),zero(320) expect ret0=1
case arm64_yes src="arm64"   cbits=64 arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(64),u64(1),zero(96),u64(1),zero(320) expect ret0=1
case unknown   src="riscv"   cbits=64 arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(64),u64(1),zero(96),u64(1),zero(320) expect ret0=0
