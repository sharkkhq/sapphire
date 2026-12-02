# Differential test spec for src/core_emit.asm:record_match_case (param record vs 7-arg ref_wrap)
routine record_match_case
source tests/difftest/fixtures/wp10/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp10/ref_a64.asm

arg args struct
aux arena outbuf
aux regs struct
aux st struct
pin_state st
compare mem arena[0:64]
compare mem regs[56:72]
compare mem st[488:504]

# st: +0 arena_cur, +8 arena_end, +240 ST_ACT_REG, +312 ST_STMT_LEN, +320 ST_REGIONS, +480 ST_MCASES, +488 ST_MCASE_LEN, +496 ST_MCASE_CAP
# Main sink (ST_ACT_REG = -1): grows cap 0 -> 32, stores all 7 fields + ST_STMT_LEN=5
case main_sink args=u64(7),u64(1),u64(2),u64(0),u64(0x1234),u64(99),u64(0xdeadbeef) arena=zero(4096) regs=zero(128) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(224),u64(-1),zero(64),u64(5),u64(@ptr:regs),zero(184)
# Region sink (ST_ACT_REG = 0): RegRec at regs[0] has stmt_len=11 (+32), grows RG_MCASE_CAP 0 -> 32
case reg_sink args=u64(3),u64(2),u64(4),u64(1),u64(0),u64(42),u64(0xcafebabe) arena=zero(4096) regs=zero(32),u64(11),zero(88) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(224),u64(0),zero(64),u64(0),u64(@ptr:regs),zero(184)
