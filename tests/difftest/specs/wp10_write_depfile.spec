# Differential test spec for src/core_emit.asm:write_depfile
routine write_depfile
source tests/difftest/fixtures/wp10/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp10/ref_a64.asm

arg dep_path cstr
arg out_path cstr
aux out outbuf
aux d0 cstr
aux d1 cstr
aux deps struct
aux st struct
pin_state st
compare ret0
compare mem out[0:128]
compare mem st[32:40]

# st: +24 ST_OUT_BUF, +32 ST_OUT_LEN, +40 ST_OUT_CAP=128, +56 ST_DEP_LIST, +64 ST_DEP_LEN
case two_deps dep_path="/tmp/opencode/ky_difftest_wf.tmp" out_path="out/a b.bin" out=zero(128) d0="src/main.asm" d1="inc/f$1.asm" deps=u64(@ptr:d0),u64(@ptr:d1) st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(8),u64(@ptr:deps),u64(2),zero(440) expect ret0=0
case zero_deps dep_path="/tmp/opencode/ky_difftest_wf.tmp" out_path="a.bin" out=zero(128) d0="" d1="" deps=zero(16) st=zero(24),u64(@ptr:out),u64(0),u64(128),zero(8),u64(@ptr:deps),u64(0),zero(440) expect ret0=0
