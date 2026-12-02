# Differential test spec for src/core_emit.asm:out_origin
routine out_origin
source tests/difftest/fixtures/wp10/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp10/ref_a64.asm

arg mod_idx u64
arg reg_idx u64
aux out outbuf
aux mname cstr
aux rname cstr
aux mods struct
aux regs struct
aux st struct
pin_state st
compare mem out[0:64]
compare mem st[32:40]

# Module (56B): +16 MOD_NAME; RegRec (128B): +8 RG_NAME
# st: +24 ST_OUT_BUF, +32 ST_OUT_LEN, +40 ST_OUT_CAP, +272 ST_MODS, +320 ST_REGIONS
case mod_only mod_idx=0 reg_idx=-1 out=zero(64) mname="core" rname="text" mods=zero(16),u64(@ptr:mname),zero(32) regs=u64(0),u64(@ptr:rname),zero(112) st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(224),u64(@ptr:mods),zero(40),u64(@ptr:regs),zero(184)
case mod_and_reg mod_idx=0 reg_idx=0 out=zero(64) mname="core" rname="text" mods=zero(16),u64(@ptr:mname),zero(32) regs=u64(0),u64(@ptr:rname),zero(112) st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(224),u64(@ptr:mods),zero(40),u64(@ptr:regs),zero(184)
