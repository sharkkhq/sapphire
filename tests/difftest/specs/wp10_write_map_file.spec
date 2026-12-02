# Differential test spec for src/core_emit.asm:write_map_file
routine write_map_file
source tests/difftest/fixtures/wp10/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp10/ref_a64.asm

arg map_path cstr
aux out outbuf
aux s_abi cstr
aux s_gpu cstr
aux s_pin cstr
aux s_mname cstr
aux s_mpath cstr
aux s_rname cstr
aux s_sname cstr
aux pins struct
aux mods struct
aux regs struct
aux syms struct
aux stmts struct
aux st struct
pin_state st
compare ret0
compare mem out[0:512]
compare mem st[32:40]

case full_a64 map_path="/tmp/opencode/ky_difftest_wf.tmp" out=zero(512) s_abi="aapcs64" s_gpu="rdna2" s_pin="state" s_mname="main" s_mpath="src/main.asm" s_rname="text" s_sname="entry" pins=u64(@ptr:s_pin),u64(28),zero(48) mods=u64(@ptr:s_mpath),u64(0),u64(@ptr:s_mname),zero(32) regs=u64(0),u64(@ptr:s_rname),u64(1),zero(48),u64(1),zero(48) syms=u64(0),u64(@ptr:s_sname),u64(0),zero(32),u64(0x400000),u64(1),zero(56) stmts=u64(7),zero(16),u64(0),zero(24),u64(4),zero(24),u64(0),zero(32),u64(2),zero(16),u64(0),zero(24),u64(8),zero(24),u64(-1),zero(32) st=zero(24),u64(@ptr:out),u64(12),u64(512),zero(136),u64(1),u64(1),u64(@ptr:s_abi),u64(1),u64(@ptr:s_gpu),u64(0),u64(0x400000),u64(-1),u64(-1),u64(@ptr:pins),u64(1),u64(@ptr:mods),u64(1),u64(@ptr:syms),u64(1),u64(@ptr:stmts),u64(2),u64(@ptr:regs),u64(1),zero(104),u64(1),u64(3),u64(1),u64(12),zero(40) expect ret0=0
case minimal_x86 map_path="/tmp/opencode/ky_difftest_wf.tmp" out=zero(512) s_abi="" s_gpu="" s_pin="" s_mname="m" s_mpath="m.asm" s_rname="r" s_sname="s" pins=zero(64) mods=u64(@ptr:s_mpath),u64(0),u64(@ptr:s_mname),zero(32) regs=u64(0),u64(@ptr:s_rname),u64(0),zero(64),u64(64),zero(16),u64(16),u64(0) syms=u64(0),u64(@ptr:s_sname),u64(0),zero(32),u64(0),u64(0),zero(56) stmts=u64(3),zero(16),u64(0),zero(24),u64(4),zero(24),u64(-1),zero(32) st=zero(24),u64(@ptr:out),u64(4),u64(512),zero(136),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0x400000),u64(-1),u64(-1),u64(@ptr:pins),u64(0),u64(@ptr:mods),u64(1),u64(@ptr:syms),u64(1),u64(@ptr:stmts),u64(1),u64(@ptr:regs),u64(1),zero(176) expect ret0=0
