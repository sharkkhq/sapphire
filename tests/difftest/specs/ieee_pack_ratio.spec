# Differential test spec for src/ieee.asm:pack_ratio
routine pack_ratio
source tests/difftest/fixtures/wp2_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp2_ref_a64.asm

arg n struct
arg d struct
arg exp_adj u64
arg is_f32 u64
arg sign u64
compare ret0
case zero_pos64  n=zero(256)          d=u64(1),zero(248) exp_adj=0     is_f32=0 sign=0 expect ret0=0x0000000000000000
case zero_neg64  n=zero(256)          d=u64(1),zero(248) exp_adj=0     is_f32=0 sign=1 expect ret0=0x8000000000000000
case one_f64     n=u64(1),zero(248)   d=u64(1),zero(248) exp_adj=0     is_f32=0 sign=0 expect ret0=0x3ff0000000000000
case neg15_f32   n=u64(3),zero(248)   d=u64(2),zero(248) exp_adj=0     is_f32=1 sign=1 expect ret0=0xbfc00000
case tenth_f64   n=u64(1),zero(248)   d=u64(10),zero(248) exp_adj=0    is_f32=0 sign=0 expect ret0=0x3fb999999999999a
case tenth_f32   n=u64(1),zero(248)   d=u64(10),zero(248) exp_adj=0    is_f32=1 sign=0 expect ret0=0x3dcccccd
case subnorm_f32 n=u64(1),zero(248)   d=u64(1),zero(248) exp_adj=-149  is_f32=1 sign=0 expect ret0=0x00000001
case subnorm_f64 n=u64(1),zero(248)   d=u64(1),zero(248) exp_adj=-1074 is_f32=0 sign=0 expect ret0=0x0000000000000001
case ovf_inf64   n=u64(1),zero(248)   d=u64(1),zero(248) exp_adj=1024  is_f32=0 sign=0 expect ret0=0x7ff0000000000000
case ovf_inf32   n=u64(1),zero(248)   d=u64(1),zero(248) exp_adj=128   is_f32=1 sign=1 expect ret0=0xff800000
