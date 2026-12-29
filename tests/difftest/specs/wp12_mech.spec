# Differential test spec for src/frames.asm:try_expand_mech_insn
routine w_mech
source tests/difftest/fixtures/wp12/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp12/ref_a64.asm

arg arch u64
arg out_fmt u64
arg bits u64
arg src cstr
arg out outbuf
aux st struct
pin_state st 2224
compare ret0
compare mem out[0:512]
case not_mech arch=1 out_fmt=0 bits=64 src="add x0, x1, x2" out=zero(512) st=zero(1024) expect ret0=0
case a64_addr_raw arch=1 out_fmt=0 bits=64 src="addr x0, my_sym" out=zero(512) st=zero(1024) expect ret0=1
case a64_addr_obj arch=1 out_fmt=1 bits=64 src="addr x1, my_sym" out=zero(512) st=zero(1024) expect ret0=1
case a64_ldsym_raw arch=1 out_fmt=0 bits=64 src="ldsym w2, my_sym" out=zero(512) st=zero(1024) expect ret0=1
case a64_ldsym_obj arch=1 out_fmt=1 bits=64 src="ldsym x2, my_sym" out=zero(512) st=zero(1024) expect ret0=1
case x64_addr arch=0 out_fmt=0 bits=64 src="addr rax, my_sym" out=zero(512) st=zero(1024) expect ret0=1
case x64_ldsym arch=0 out_fmt=0 bits=64 src="ldsym rcx, my_sym" out=zero(512) st=zero(1024) expect ret0=1
case x64_movi arch=0 out_fmt=0 bits=64 src="movi rax, 0x123456789" out=zero(512) st=zero(1024) expect ret0=1
case a64_movi_single arch=1 out_fmt=0 bits=64 src="movi x0, 0x1234" out=zero(512) st=zero(1024) expect ret0=1
case a64_movi_multi_z arch=1 out_fmt=0 bits=64 src="movi x0, 0x123456789abcdef0" out=zero(512) st=zero(1024) expect ret0=1
case a64_movi_multi_n arch=1 out_fmt=0 bits=64 src="movi x0, 0xffff1234ffff5678" out=zero(512) st=zero(1024) expect ret0=1
case a64_movi_w32 arch=1 out_fmt=0 bits=64 src="movi w3, #0x12345678" out=zero(512) st=zero(1024) expect ret0=1
case a64_movi_fwd arch=1 out_fmt=0 bits=64 src="movi x4, fwd_sym" out=zero(512) st=zero(1024) expect ret0=1
case a64_movi_neon arch=1 out_fmt=0 bits=64 src="movi v0, #0" out=zero(512) st=zero(1024) expect ret0=0
case x64_call_raw arch=0 out_fmt=0 bits=64 src="call [rax]" out=zero(512) st=zero(1024) expect ret0=0
case x64_call_using arch=0 out_fmt=0 bits=64 src="call [fn_ptr] using r11" out=zero(512) st=zero(1024) expect ret0=1
case x64_tail arch=0 out_fmt=0 bits=64 src="tail [fn_ptr]" out=zero(512) st=zero(1024) expect ret0=1
case a64_call_raw arch=1 out_fmt=0 bits=64 src="call [fn_ptr] using x16" out=zero(512) st=zero(1024) expect ret0=1
case a64_tail_obj arch=1 out_fmt=1 bits=64 src="tail [fn_ptr] using x17" out=zero(512) st=zero(1024) expect ret0=1
case a64_call_nousing arch=1 out_fmt=0 bits=64 src="call [fn_ptr]" out=zero(512) st=zero(1024) expect ret0=1
case x64_vcall arch=0 out_fmt=0 bits=64 src="vcall rdi, 16 using r11" out=zero(512) st=zero(1024) expect ret0=1
case a64_vcall arch=1 out_fmt=0 bits=64 src="vcall x0, 16 using x16" out=zero(512) st=zero(1024) expect ret0=1
case x64_systrap arch=0 out_fmt=0 bits=64 src="sys_trap 60" out=zero(512) st=zero(1024) expect ret0=1
case a64_systrap arch=1 out_fmt=0 bits=64 src="sys_trap 93" out=zero(512) st=zero(1024) expect ret0=1
case x64_32bit_err arch=0 out_fmt=0 bits=32 src="addr rax, foo" out=zero(512) st=zero(1024) expect ret0=1
case addr_32reg_err arch=1 out_fmt=0 bits=64 src="addr w0, foo" out=zero(512) st=zero(1024) expect ret0=1
