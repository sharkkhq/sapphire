# Differential test spec for src/shader.asm:sh_skip_line
routine w_sh_skip_line
source tests/difftest/fixtures/wp14_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp14_ref_a64.asm

arg src cstr
arg start_pos u64
aux arena outbuf
aux st struct
pin_state st
compare ret0

case skip_first_line src="a b c\nd e\n" start_pos=0 arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(624) expect ret0=4
case skip_mid_line src="a b c\nd e\n" start_pos=2 arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(624) expect ret0=4
case skip_no_nl src="a b" start_pos=0 arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(624) expect ret0=2
case skip_past_end src="a" start_pos=5 arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(624) expect ret0=5
