# Differential test spec for src/core_emit.asm:layout_and_emit_obj
routine layout_and_emit_obj
source tests/difftest/fixtures/wp10/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp10/ref_a64.asm

aux arena outbuf
aux out outbuf
aux s_lbl cstr
aux syms struct
aux stmts struct
aux regs struct
aux st struct
pin_state st
compare ret0
compare mem out[0:32]
compare mem syms[56:72]
compare mem syms[120:128]
compare mem regs[112:120]

# Emitted region 0 with LABEL(sym0) + INSN(4B A64) + FILL(4B 0x55): RG_DATA_LEN=8, SM_ADDR=0, SM_ADDR_DEF=1, SM_SYM_SIZE=8
case a64_obj arena=zero(4096) out=zero(64) s_lbl="fn0" syms=u64(0),u64(@ptr:s_lbl),zero(112) stmts=u64(0),zero(32),u64(64),u64(0),u64(0),u64(0),u64(0),u64(0),u64(-1),zero(32),u64(7),zero(32),u64(64),u64(0),u64(0),u64(0),u64(0),u64(0),u64(-1),zero(32),u64(3),zero(32),u64(64),u64(0),u64(0),u64(4),u64(0x55),u64(0),u64(-1),zero(32) regs=u64(0),u64(0),u64(0),u64(@ptr:stmts),u64(3),u64(3),zero(32),u64(1),zero(40) st=u64(@ptr:arena),u64(@ptr:arena+4096),u64(0),u64(@ptr:out),u64(0),u64(64),zero(32),u64(1),zero(96),u64(1),zero(32),u64(1),zero(56),u64(@ptr:syms),u64(1),zero(16),u64(@ptr:regs),u64(1),zero(176) expect ret0=1
# x86 obj with 1 LABEL + 1 INSN (1B 0x90): RG_DATA_LEN=1, SM_SYM_SIZE=1
case x86_obj arena=zero(4096) out=zero(64) s_lbl="fn0" syms=u64(0),u64(@ptr:s_lbl),zero(112) stmts=u64(0),zero(32),u64(64),u64(0),u64(0),u64(0),u64(0),u64(0),u64(-1),zero(32),u64(7),zero(32),u64(64),u64(0),u64(0),u64(0),u64(0),u64(0),u64(-1),zero(32),zero(128) regs=u64(0),u64(0),u64(0),u64(@ptr:stmts),u64(2),u64(2),zero(32),u64(1),zero(40) st=u64(@ptr:arena),u64(@ptr:arena+4096),u64(0),u64(@ptr:out),u64(0),u64(64),zero(32),u64(1),zero(96),u64(0),zero(32),u64(1),zero(56),u64(@ptr:syms),u64(1),zero(16),u64(@ptr:regs),u64(1),zero(176) expect ret0=1
