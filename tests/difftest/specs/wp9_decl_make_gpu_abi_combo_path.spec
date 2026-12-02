# Differential test spec for src/core_decl.asm:make_gpu_abi_combo_path
routine make_gpu_abi_combo_path
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg rel cstr
arg gpu cstr
arg abi cstr
aux arena outbuf
aux st struct
pin_state st
compare ret0_cstr

case combo   rel="std/io.asm"      gpu="rdna3" abi="sysv_x64" arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(496) expect ret0_cstr="std/io_gpurdna3_abisysv_x64.asm"
case has_tag rel="std/io_abi1.asm" gpu="rdna3" abi="sysv_x64" arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(496)
