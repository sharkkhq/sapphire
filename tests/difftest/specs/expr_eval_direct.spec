# Differential test spec for src/expr.asm:eval (direct AST nodes & null pointer)
routine eval_wrap
source tests/difftest/fixtures/wp3_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp3_ref_a64.asm

arg ex struct
arg out outbuf
aux st struct
pin_state st
compare ret0
compare mem out[0:72]

case int_zero    ex=u64(0),u64(1),u64(0),u64(0),zero(32)                                            out=zero(72) st=zero(80),u64(1),zero(104) expect ret0=1
case int_neg1    ex=u64(0),u64(2),u64(0xffffffffffffffff),u64(0xffffffffffffffff),zero(32)          out=zero(72) st=zero(80),u64(1),zero(104) expect ret0=1
case int_min128  ex=u64(0),u64(3),u64(0),u64(0x8000000000000000),zero(32)                           out=zero(72) st=zero(80),u64(1),zero(104) expect ret0=1
case int_max128  ex=u64(0),u64(4),u64(0xffffffffffffffff),u64(0x7fffffffffffffff),zero(32)          out=zero(72) st=zero(80),u64(1),zero(104) expect ret0=1
case priv_sym    ex=u64(7),u64(5),u64(13),u64(0),zero(32)                                           out=zero(72) st=zero(80),u64(1),zero(104) expect ret0=1
case dollar_ok   ex=u64(1),u64(6),zero(48)                                                          out=zero(72) st=zero(80),u64(1),zero(32),u64(0x401234),u64(0),u64(0),u64(0),zero(32) expect ret0=1
case dollar_lay  ex=u64(1),u64(7),zero(48)                                                          out=zero(72) st=zero(80),u64(1),zero(32),u64(0x401234),u64(0),u64(1),u64(0),zero(32) expect ret0=0
case dollar_inv  ex=u64(1),u64(8),zero(48)                                                          out=zero(72) st=zero(80),u64(1),zero(32),u64(0x401234),u64(0),u64(0),u64(1),zero(32) expect ret0=0
