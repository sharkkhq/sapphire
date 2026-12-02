# Differential test spec for src/core_emit.asm:validate_match_cases
routine validate_match_cases
source tests/difftest/fixtures/wp10/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp10/ref_a64.asm

aux arena outbuf
aux mcases struct
aux expr1 struct
aux expr2 struct
aux expr3 struct
aux st struct
pin_state st
compare mem st[16:24]

# st: +0 arena_cur, +8 arena_end, +16 ST_ERR_COUNT, +80 ST_DIAG_QUIET=1, +480 ST_MCASES, +488 ST_MCASE_LEN
# Case 1: empty (ST_MCASE_LEN = 0) -> 0 errors
case empty arena=zero(1024) mcases=zero(192) expr1=zero(32) expr2=zero(32) expr3=zero(32) st=u64(@ptr:arena),u64(@ptr:arena+1024),u64(0),zero(56),u64(1),zero(392),u64(@ptr:mcases),u64(0),zero(16)
# Case 2: 2 distinct valid cases (is_zero=1 -> 0, expr1 -> 42) -> 0 errors
case valid_distinct arena=zero(1024) mcases=u64(1),u64(0),u64(0),u64(1),u64(0),u64(10),u64(0),u64(0),u64(1),u64(0),u64(0),u64(0),u64(@ptr:expr1),u64(11),u64(0),u64(0),zero(64) expr1=u64(42),u64(0),u64(0),u64(1) expr2=zero(32) expr3=zero(32) st=u64(@ptr:arena),u64(@ptr:arena+1024),u64(0),zero(56),u64(1),zero(392),u64(@ptr:mcases),u64(2),zero(16)
# Case 3: duplicate case constant (42 == 42 in same mid=1) -> 1 error
case duplicate_const arena=zero(1024) mcases=u64(1),u64(0),u64(0),u64(0),u64(@ptr:expr1),u64(10),u64(0),u64(0),u64(1),u64(0),u64(0),u64(0),u64(@ptr:expr2),u64(12),u64(0),u64(0),zero(64) expr1=u64(42),u64(0),u64(0),u64(1) expr2=u64(42),u64(0),u64(0),u64(1) expr3=zero(32) st=u64(@ptr:arena),u64(@ptr:arena+1024),u64(0),zero(56),u64(1),zero(392),u64(@ptr:mcases),u64(2),zero(16)
# Case 4: relocatable/label-dependent case constant (flags=EVF_ADDR=1) -> 1 error
case reloc_const arena=zero(1024) mcases=u64(1),u64(0),u64(0),u64(0),u64(@ptr:expr3),u64(15),u64(0),u64(0),zero(128) expr1=zero(32) expr2=zero(32) expr3=u64(100),u64(0),u64(1),u64(1) st=u64(@ptr:arena),u64(@ptr:arena+1024),u64(0),zero(56),u64(1),zero(392),u64(@ptr:mcases),u64(1),zero(16)
