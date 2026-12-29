# Differential test spec for src/frames.asm:parse_open + parse_open_portable + parse_open_impl
routine w_parse_open
source tests/difftest/fixtures/wp12/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp12/ref_a64.asm

arg arch u64
arg abi u64
arg bits u64
arg is_port u64
arg src cstr
arg out outbuf
aux st struct
pin_state st 2224
compare ret0
compare mem out[0:512]
case a64_range arch=1 abi=0 bits=64 is_port=0 src="save x19..x21, d8, locals(a: u64, b: u8[16]), outargs 16, align 16" out=zero(512) st=zero(1024) expect ret0=1
case a64_split arch=1 abi=0 bits=64 is_port=0 src="save x30, x19, locals(buf: u8[600]), align 16" out=zero(512) st=zero(1024) expect ret0=1
case x64_native arch=0 abi=1 bits=64 is_port=0 src="save rbx, rbp, xmm6, locals(a: u64), align 16" out=zero(512) st=zero(1024) expect ret0=1
case x64_32bit_err arch=0 abi=1 bits=32 is_port=0 src="save rbx, align 16" out=zero(512) st=zero(1024) expect ret0=0
case port_a64 arch=1 abi=0 bits=64 is_port=1 src="save abi.lr, abi.s0, locals(x: u64), align 16" out=zero(512) st=zero(1024) expect ret0=1
case port_x64 arch=0 abi=1 bits=64 is_port=1 src="save abi.lr, abi.s0, locals(x: u64), align 16" out=zero(512) st=zero(1024) expect ret0=1
case port_phys_err arch=1 abi=0 bits=64 is_port=1 src="save x19, align 16" out=zero(512) st=zero(1024) expect ret0=0
case port_role_err arch=1 abi=0 bits=64 is_port=1 src="save abi.fs0, align 16" out=zero(512) st=zero(1024) expect ret0=0
case port_pin_role_err arch=0 abi=1 bits=64 is_port=1 src="save abi.s5, align 16" out=zero(512) st=zero(1024) expect ret0=0
case port_pin_name_err arch=0 abi=1 bits=64 is_port=1 src="save state, align 16" out=zero(512) st=zero(1024) expect ret0=0
case dup_err arch=1 abi=0 bits=64 is_port=0 src="save x19, x19" out=zero(512) st=zero(1024) expect ret0=0
case align_err arch=1 abi=0 bits=64 is_port=0 src="align 8" out=zero(512) st=zero(1024) expect ret0=0
