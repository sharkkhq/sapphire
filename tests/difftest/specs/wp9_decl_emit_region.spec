# Differential test spec for src/core_decl.asm:emit_region_into_current
routine w_emit_region
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg rid u64
arg out outbuf
aux arena outbuf
aux regs struct
aux rstmts struct
aux rasrts struct
aux rmcases struct
aux rmarms struct
aux mcases outbuf
aux marms outbuf
aux st struct
pin_state st
compare ret0
compare mem out[0:56]

# RegRec (152B): +0 mod, +8 name, +16 align=16, +24 emitted=0, +32 stmts, +40 stmt_len=1, +48 asserts, +56 asrt_len=1, +64 asrt_cap=1, +72 mcases, +80 mcase_len=1, +88 marms, +96 marm_len=1
# MatchCase (64B): +48 MC_FILE=0xdeadbeef (tests 7th arg to core_emit.record_match_case!)
# MatchArmMeta (64B): +16 MAM_CMP_START=3 (rebased by +base_cnt!)
# st[240]=ST_ACT_REG=-1, st[392]=ST_MCASES=@ptr:mcases, st[408]=ST_MARMS=@ptr:marms, st[424]=ST_REG_ARR=@ptr:regs
case splice_all rid=0 out=zero(56) arena=zero(16384) regs=u64(0),u64(0),u64(16),u64(0),u64(@ptr:rstmts),u64(1),u64(@ptr:rasrts),u64(1),u64(1),u64(@ptr:rmcases),u64(1),u64(@ptr:rmarms),u64(1),zero(48) rstmts=u64(1),zero(128) rasrts=zero(16),u64(0),zero(40) rmcases=u64(1),u64(0),u64(-1),u64(0),u64(0),u64(7),u64(0xdeadbeef),u64(0) rmarms=u64(0),u64(1),u64(3),u64(4),u64(5),u64(0),u64(0),u64(0) mcases=zero(256) marms=zero(256) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(224),u64(-1),zero(144),u64(@ptr:mcases),u64(0),u64(@ptr:marms),u64(0),u64(@ptr:regs),zero(80) expect ret0=2
