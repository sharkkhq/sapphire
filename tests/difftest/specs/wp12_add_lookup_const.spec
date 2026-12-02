# Differential test spec for src/frames.asm:add_const + lookup_const
routine w_add_lookup_const
source tests/difftest/fixtures/wp12/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp12/ref_a64.asm

arg fid u64
arg nm cstr
arg val u64
arg qfid u64
arg qnm cstr
arg out outbuf
aux st struct
pin_state st
compare ret0
compare mem out[0:16]
case hit fid=1 nm="SIZE" val=48 qfid=1 qnm="SIZE" out=zero(16) st=zero(1024) expect ret0=1
case miss_name fid=1 nm="SIZE" val=48 qfid=1 qnm="LOCALS" out=zero(16) st=zero(1024) expect ret0=0
case miss_fid fid=1 nm="SIZE" val=48 qfid=2 qnm="SIZE" out=zero(16) st=zero(1024) expect ret0=0
case big_val fid=7 nm="spill" val=0x123456789abcdef0 qfid=7 qnm="spill" out=zero(16) st=zero(1024) expect ret0=1
