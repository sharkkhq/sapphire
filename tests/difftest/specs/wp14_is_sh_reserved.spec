# Differential test spec for src/shader.asm:is_sh_reserved
routine is_sh_reserved
source tests/difftest/fixtures/wp14_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp14_ref_a64.asm

arg s cstr
compare ret0

case vreg s="v5" expect ret0=1
case vreg_hi s="V127" expect ret0=1
case kw_buffer s="buffer" expect ret0=1
case kw_case s="GLOBAL_ID" expect ret0=1
case kw_fma s="fma" expect ret0=1
case kw_ddx s="ddx" expect ret0=1
case kw_f2s s="f32_to_s32" expect ret0=1
case user_px s="px" expect ret0=0
case user_v128 s="v128" expect ret0=0
case user_fb s="fb" expect ret0=0
