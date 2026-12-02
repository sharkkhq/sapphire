# Differential test spec for src/frames.asm:emit_prologue + emit_epilogue
routine w_proepi
source tests/difftest/fixtures/wp12/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp12/ref_a64.asm

arg arch u64
arg is_epi u64
arg fr struct
arg out outbuf
aux st struct
pin_state st
compare ret0
compare mem out[0:512]
# ActiveFrame layout (184 B):
# active(0), id(8), cdepth(16), line(24), n_saved(32), n_saved_d(40),
# outargs(48), locals(56), save_base(64), dsave_base(72), save_area(80),
# split_sub(88), frame_size(96), a64_preidx(104), call_align(112),
# save_regs[32](120), save_dregs[32](152)
case a64_pre_pro arch=1 is_epi=0 fr=u64(1),u64(1),u64(0),u64(1),u64(3),u64(1),u64(0),u64(0),u64(0),u64(24),u64(32),u64(0),u64(32),u64(1),u64(1),u8(30),u8(19),u8(20),zero(29),u8(8),zero(31) out=zero(512) st=zero(1024)
case a64_pre_epi arch=1 is_epi=1 fr=u64(1),u64(1),u64(0),u64(1),u64(3),u64(1),u64(0),u64(0),u64(0),u64(24),u64(32),u64(0),u64(32),u64(1),u64(1),u8(30),u8(19),u8(20),zero(29),u8(8),zero(31) out=zero(512) st=zero(1024)
case a64_sub_pro arch=1 is_epi=0 fr=u64(1),u64(2),u64(0),u64(1),u64(3),u64(2),u64(0),u64(16),u64(16),u64(40),u64(64),u64(0),u64(64),u64(0),u64(1),u8(30),u8(19),u8(20),zero(29),u8(8),u8(9),zero(30) out=zero(512) st=zero(1024)
case a64_sub_epi arch=1 is_epi=1 fr=u64(1),u64(2),u64(0),u64(1),u64(3),u64(2),u64(0),u64(16),u64(16),u64(40),u64(64),u64(0),u64(64),u64(0),u64(1),u8(30),u8(19),u8(20),zero(29),u8(8),u8(9),zero(30) out=zero(512) st=zero(1024)
case a64_split_pro arch=1 is_epi=0 fr=u64(1),u64(3),u64(0),u64(1),u64(2),u64(0),u64(0),u64(1024),u64(0),u64(16),u64(16),u64(1024),u64(1040),u64(1),u64(1),u8(30),u8(19),zero(30),zero(32) out=zero(512) st=zero(1024)
case a64_split_epi arch=1 is_epi=1 fr=u64(1),u64(3),u64(0),u64(1),u64(2),u64(0),u64(0),u64(1024),u64(0),u64(16),u64(16),u64(1024),u64(1040),u64(1),u64(1),u8(30),u8(19),zero(30),zero(32) out=zero(512) st=zero(1024)
case x64_pro arch=0 is_epi=0 fr=u64(1),u64(4),u64(0),u64(1),u64(2),u64(2),u64(0),u64(16),u64(0),u64(16),u64(0),u64(0),u64(56),u64(0),u64(1),u8(3),u8(5),zero(30),u8(6),u8(7),zero(30) out=zero(512) st=zero(1024)
case x64_epi arch=0 is_epi=1 fr=u64(1),u64(4),u64(0),u64(1),u64(2),u64(2),u64(0),u64(16),u64(0),u64(16),u64(0),u64(0),u64(56),u64(0),u64(1),u8(3),u8(5),zero(30),u8(6),u8(7),zero(30) out=zero(512) st=zero(1024)
