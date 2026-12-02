# Differential test spec for src/core_decl.asm:make_tag_variant_path
routine make_tag_variant_path
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg path cstr
arg tag4 cstr
arg val cstr
aux arena outbuf
aux st struct
pin_state st
compare ret0_cstr

case normal  path="foo/bar.asm"       tag4="_abi" val="sysv_x64"               arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(496) expect ret0_cstr="foo/bar_abisysv_x64.asm"
case longval path="drv.asm"           tag4="_gpu" val="adreno_a7xx_abiaapcs64" arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(496) expect ret0_cstr="drv_gpuadreno_a7xx_abiaapcs64.asm"
case no_ext  path="foo/bar"           tag4="_gpu" val="rdna3"    arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(496) expect ret0_cstr="foo/bar_gpurdna3"
case dotfile path="dir/.hidden"       tag4="_abi" val="aapcs64"  arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(496) expect ret0_cstr="dir/.hidden_abiaapcs64"
case has_abi path="dir/foo_abi1.asm"  tag4="_abi" val="aapcs64"  arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(496)
case has_gpu path="dir/foo_gpu1.asm"  tag4="_abi" val="aapcs64"  arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(496)
