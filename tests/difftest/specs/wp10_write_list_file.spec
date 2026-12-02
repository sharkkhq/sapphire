# Differential test spec for src/core_emit.asm:write_list_file
routine write_list_file
source tests/difftest/fixtures/wp10/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp10/ref_a64.asm

arg list_path cstr
aux arena outbuf
aux out struct
aux s_mname cstr
aux s_mpath cstr
aux s_msrc cstr
aux s_rname cstr
aux s_lname cstr
aux mods struct
aux regs struct
aux syms struct
aux stmts struct
aux st struct
pin_state st
compare ret0
compare mem out[0:1024]
compare mem st[32:40]

case a64_full list_path="/tmp/opencode/ky_difftest_wf.tmp" arena=zero(4096) out=u32(0xd503201f),u32(0x44332211),u32(0),zero(1012) s_mname="main" s_mpath="a.asm" s_msrc="foo:\nnop\n" s_rname="text" s_lname="foo" mods=u64(@ptr:s_mpath),u64(0),u64(@ptr:s_mname),u64(@ptr:s_msrc),zero(24) regs=u64(0),u64(@ptr:s_rname),zero(112) syms=u64(0),u64(@ptr:s_lname),zero(112) stmts=u64(0),u64(@ptr:s_mpath),u64(1),u64(0),u64(0),u64(64),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),zero(32),u64(7),u64(@ptr:s_mpath),u64(2),u64(0),u64(0),u64(64),u64(0),u64(4),u64(0),u64(0),u64(0),u64(0),u64(0),u64(1),zero(16),u64(2),u64(@ptr:s_mpath),u64(2),u64(0),u64(0),u64(64),u64(4),u64(4),u64(4),u64(0),u64(0),u64(-1),zero(32),u64(3),u64(0),u64(3),u64(0),u64(0),u64(64),u64(8),u64(4),u64(4),u64(0),u64(0),u64(-1),zero(32) st=u64(@ptr:arena),u64(@ptr:arena+4096),u64(0),u64(@ptr:out),u64(12),u64(1024),zero(136),u64(1),zero(40),u64(0x400000),zero(32),u64(@ptr:mods),u64(1),u64(@ptr:syms),u64(1),u64(@ptr:stmts),u64(4),u64(@ptr:regs),u64(1),zero(176) expect ret0=0
case x86_simple list_path="/tmp/opencode/ky_difftest_wf.tmp" arena=zero(4096) out=u32(0x90),zero(1020) s_mname="m" s_mpath="m.asm" s_msrc="nop\n" s_rname="r" s_lname="L" mods=u64(@ptr:s_mpath),u64(0),u64(@ptr:s_mname),u64(@ptr:s_msrc),zero(24) regs=u64(0),u64(@ptr:s_rname),zero(112) syms=u64(3),u64(@ptr:s_lname),zero(112) stmts=u64(0),u64(@ptr:s_mpath),u64(1),u64(0),u64(0),u64(64),u64(0),u64(0),u64(0),u64(0),u64(0),u64(-1),zero(32),u64(7),u64(@ptr:s_mpath),u64(1),u64(0),u64(0),u64(64),u64(0),u64(1),u64(0),u64(0),u64(0),u64(-1),zero(32) st=u64(@ptr:arena),u64(@ptr:arena+4096),u64(0),u64(@ptr:out),u64(1),u64(1024),zero(136),u64(0),zero(40),u64(0x400000),zero(32),u64(@ptr:mods),u64(1),u64(@ptr:syms),u64(1),u64(@ptr:stmts),u64(2),u64(@ptr:regs),u64(1),zero(176) expect ret0=0
case cache_fwd_and_bwd list_path="/tmp/opencode/ky_difftest_wf.tmp" arena=zero(4096) out=u32(0x90909090),zero(1020) s_mname="m" s_mpath="m.asm" s_msrc="L1\nL2\nL3\n" s_rname="r" s_lname="L" mods=u64(@ptr:s_mpath),u64(0),u64(@ptr:s_mname),u64(@ptr:s_msrc),zero(24) regs=u64(0),u64(@ptr:s_rname),zero(112) syms=u64(0),u64(@ptr:s_lname),zero(112) stmts=u64(7),u64(@ptr:s_mpath),u64(1),u64(0),u64(0),u64(64),u64(0),u64(1),u64(0),u64(0),u64(0),u64(-1),zero(32),u64(7),u64(@ptr:s_mpath),u64(3),u64(0),u64(0),u64(64),u64(1),u64(1),u64(0),u64(0),u64(0),u64(-1),zero(32),u64(7),u64(@ptr:s_mpath),u64(2),u64(0),u64(0),u64(64),u64(2),u64(1),u64(0),u64(0),u64(0),u64(-1),zero(32) st=u64(@ptr:arena),u64(@ptr:arena+4096),u64(0),u64(@ptr:out),u64(3),u64(1024),zero(136),u64(0),zero(40),u64(0x400000),zero(32),u64(@ptr:mods),u64(1),u64(@ptr:syms),u64(1),u64(@ptr:stmts),u64(3),u64(@ptr:regs),u64(1),zero(176) expect ret0=0
