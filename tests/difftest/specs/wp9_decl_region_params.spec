# Differential test spec for src/core_decl.asm:parse_region_params & bind_region_params (7-arg param record)
routine w_region_params_and_bind
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg dsrc cstr
arg esrc cstr
arg out outbuf
aux arena outbuf
aux regs outbuf
aux st struct
pin_state st
compare ret0
compare mem out[0:24]

# st[80]=DIAG_QUIET=1, st[240]=ST_ACT_REG=-1, st[424]=ST_REG_ARR=@ptr:regs
case ok_def    dsrc="(a, b=42)" esrc="(a=7)"       out=zero(24) arena=zero(32768) regs=zero(512) st=u64(@ptr:arena),u64(@ptr:arena+32768),zero(64),u64(1),zero(152),u64(-1),zero(176),u64(@ptr:regs),zero(80) expect ret0=1
case miss_req  dsrc="(a, b=42)" esrc="(b=9)"       out=zero(24) arena=zero(32768) regs=zero(512) st=u64(@ptr:arena),u64(@ptr:arena+32768),zero(64),u64(1),zero(152),u64(-1),zero(176),u64(@ptr:regs),zero(80) expect ret0=0
case no_params dsrc=""          esrc=""            out=zero(24) arena=zero(32768) regs=zero(512) st=u64(@ptr:arena),u64(@ptr:arena+32768),zero(64),u64(1),zero(152),u64(-1),zero(176),u64(@ptr:regs),zero(80) expect ret0=1
case dup_param dsrc="(a, a)"    esrc=""            out=zero(24) arena=zero(32768) regs=zero(512) st=u64(@ptr:arena),u64(@ptr:arena+32768),zero(64),u64(1),zero(152),u64(-1),zero(176),u64(@ptr:regs),zero(80) expect ret0=1
