# Differential test spec for src/sapphire.asm:finalize_gpu_opt
routine w_finalize_gpu_opt
source tests/difftest/fixtures/sapphire_opts.asm
ref_aapcs64 tests/difftest/ref/sapphire_opts_a64.asm
arg gpu_s cstr
arg out_name outbuf
aux st struct
pin_state st
compare ret0 out_name

# ret0 = (ok << 8) | ST_GPU
case unset      gpu_s=""           out_name=zero(32) st=zero(48) expect ret0=0x100
case none       gpu_s="none"       out_name=zero(32) st=zero(48) expect ret0=0x100
case adreno     gpu_s="adreno"     out_name=zero(32) st=zero(48) expect ret0=0x101
case rdna2      gpu_s="gfx1030"    out_name=zero(32) st=zero(48) expect ret0=0x102
case rdna3      gpu_s="RDNA3"      out_name=zero(32) st=zero(48) expect ret0=0x103
case spirv      gpu_s="vulkan"     out_name=zero(32) st=zero(48) expect ret0=0x104
case shader_ir  gpu_s="shader_ir"  out_name=zero(32) st=zero(48) expect ret0=0x105
case bad_fam    gpu_s="amd"        out_name=zero(32) st=zero(48) expect ret0=0x000
case bad_unk    gpu_s="bogus"      out_name=zero(32) st=zero(48) expect ret0=0x000
