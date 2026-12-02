# Differential test spec for src/x86_x87.asm:try_encode
routine try_encode
source tests/difftest/fixtures/wp15_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp15_ref_a64.asm

arg insn struct
arg mode u64
arg best outbuf
arg es outbuf
arg mem struct
aux mnem cstr
compare ret0
compare ret1
compare mem best[0:64]

# X86Insn layout: [0]=mnem, [56]=nops, [64]=op0 (96B: [0]=kind,[16]=szhint,[32]=rcls,[40]=rnum), [160]=op1 (96B)
case reject_add     insn=u64(@ptr:mnem),zero(48),u64(0),zero(192)                                                                                                                                            mode=64 best=zero(64) es=zero(64) mem=u64(1),zero(8) mnem="add"    expect ret0=0
case op0_wait       insn=u64(@ptr:mnem),zero(48),u64(0),zero(192)                                                                                                                                            mode=64 best=zero(64) es=zero(64) mem=u64(1),zero(8) mnem="wait"   expect ret0=1
case op0_finit      insn=u64(@ptr:mnem),zero(48),u64(0),zero(192)                                                                                                                                            mode=64 best=zero(64) es=zero(64) mem=u64(1),zero(8) mnem="finit"  expect ret0=1
case op0_faddp      insn=u64(@ptr:mnem),zero(48),u64(0),zero(192)                                                                                                                                            mode=64 best=zero(64) es=zero(64) mem=u64(1),zero(8) mnem="faddp"  expect ret0=1
case op1_fnstsw_ax  insn=u64(@ptr:mnem),zero(48),u64(1),u64(1),zero(24),u64(3),u64(0),zero(48),zero(96)                                                                                                      mode=64 best=zero(64) es=zero(64) mem=u64(1),zero(8) mnem="fnstsw" expect ret0=1
case op1_fstsw_ax   insn=u64(@ptr:mnem),zero(48),u64(1),u64(1),zero(24),u64(3),u64(0),zero(48),zero(96)                                                                                                      mode=64 best=zero(64) es=zero(64) mem=u64(1),zero(8) mnem="fstsw"  expect ret0=1
case op1_fld_st3    insn=u64(@ptr:mnem),zero(48),u64(1),u64(1),zero(24),u64(15),u64(3),zero(48),zero(96)                                                                                                     mode=64 best=zero(64) es=zero(64) mem=u64(1),zero(8) mnem="fld"    expect ret0=1
case op1_fld_m32    insn=u64(@ptr:mnem),zero(48),u64(1),u64(2),u64(0),u64(4),zero(72),zero(96)                                                                                                               mode=64 best=zero(64) es=zero(64) mem=u64(1),zero(8) mnem="fld"    expect ret0=1
case op1_fld_m80    insn=u64(@ptr:mnem),zero(48),u64(1),u64(2),u64(0),u64(10),zero(72),zero(96)                                                                                                              mode=64 best=zero(64) es=zero(64) mem=u64(1),zero(8) mnem="fld"    expect ret0=1
case op1_fld_ambig  insn=u64(@ptr:mnem),zero(48),u64(1),u64(2),u64(0),u64(0),zero(72),zero(96)                                                                                                               mode=64 best=zero(64) es=zero(64) mem=u64(1),zero(8) mnem="fld"    expect ret0=0
case op1_fldcw_u    insn=u64(@ptr:mnem),zero(48),u64(1),u64(2),u64(0),u64(0),zero(72),zero(96)                                                                                                               mode=64 best=zero(64) es=zero(64) mem=u64(1),zero(8) mnem="fldcw"  expect ret0=1
case op1_fldenv     insn=u64(@ptr:mnem),zero(48),u64(1),u64(2),u64(0),u64(0),zero(72),zero(96)                                                                                                               mode=64 best=zero(64) es=zero(64) mem=u64(1),zero(8) mnem="fldenv" expect ret0=1
case op2_fsub_02    insn=u64(@ptr:mnem),zero(48),u64(2),u64(1),zero(24),u64(15),u64(0),zero(48),u64(1),zero(24),u64(15),u64(2),zero(48)                                                                       mode=64 best=zero(64) es=zero(64) mem=u64(1),zero(8) mnem="fsub"   expect ret0=1
case op2_fsub_20    insn=u64(@ptr:mnem),zero(48),u64(2),u64(1),zero(24),u64(15),u64(2),zero(48),u64(1),zero(24),u64(15),u64(0),zero(48)                                                                       mode=64 best=zero(64) es=zero(64) mem=u64(1),zero(8) mnem="fsub"   expect ret0=1
