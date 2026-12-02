# Differential test spec for src/core_decl.asm:eval_gpu_cond
routine w_eval_gpu_cond
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg src cstr
aux arena outbuf
aux st struct
pin_state st
compare ret0

# st[80]=DIAG_QUIET=1, st[208]=ST_GPU (1=a7xx, 2=rdna2, 3=rdna3, 4=spirv10)
case exact_y src="adreno_a7xx" arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(64),u64(1),zero(120),u64(1),zero(296) expect ret0=1
case exact_n src="spirv10"     arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(64),u64(1),zero(120),u64(1),zero(296) expect ret0=0
case amd_r2  src="amd"         arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(64),u64(1),zero(120),u64(2),zero(296) expect ret0=1
case amd_r3  src="rdna"        arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(64),u64(1),zero(120),u64(3),zero(296) expect ret0=1
case amd_no  src="amd"         arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(64),u64(1),zero(120),u64(4),zero(296) expect ret0=0
case bad     src="cuda"        arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(64),u64(1),zero(120),u64(1),zero(296) expect ret0=0
