# Differential test spec for src/shader.asm:at_eol
routine w_at_eol
source tests/difftest/fixtures/wp14_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp14_ref_a64.asm

arg src cstr
arg pos u64
aux arena outbuf
aux st struct
pin_state st
compare ret0

case ident_not_eol src="foo bar\n" pos=0 arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(624) expect ret0=0
case newline_is_eol src="foo bar\n" pos=2 arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(624) expect ret0=1
case eof_is_eol src="foo" pos=1 arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(624) expect ret0=1
case past_end src="foo" pos=99 arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(624) expect ret0=1
