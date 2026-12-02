# Differential test spec for src/lexer.asm:lex_source
routine lex_source
source tests/difftest/fixtures/wp2_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp2_ref_a64.asm

arg file cstr
arg src buf
arg slen u64
aux st struct
aux arena outbuf
aux tmp outbuf
aux adv outbuf
pin_state st
compare ret1
compare mem st[16:24]
compare mem st[112:120]
# Compare first token fields (kind, line, lo, hi — skip TK_TEXT at +16 which is a pointer)
compare mem arena[0:16]
compare mem arena[24:32]
compare mem arena[24:40]

case empty        file="t.asm" src=hex(00) slen=0  st=u64(@ptr:arena),u64(@ptr:arena+32768),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(1),u64(@ptr:tmp),u64(0),u64(@ptr:adv),u64(0) arena=zero(32768) tmp=zero(256) adv=zero(256) expect ret1=1
case int_dec128   file="t.asm" src="340282366920938463463374607431768211455" slen=39 st=u64(@ptr:arena),u64(@ptr:arena+32768),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(1),u64(@ptr:tmp),u64(0),u64(@ptr:adv),u64(0) arena=zero(32768) tmp=zero(256) adv=zero(256) expect ret1=2 expect mem:arena[24:40]=hex(ffffffffffffffffffffffffffffffff)
case int_hex128   file="t.asm" src="0x123456789abcdef0fedcba9876543210" slen=34 st=u64(@ptr:arena),u64(@ptr:arena+32768),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(1),u64(@ptr:tmp),u64(0),u64(@ptr:adv),u64(0) arena=zero(32768) tmp=zero(256) adv=zero(256) expect ret1=2
case int_bin      file="t.asm" src="0b10110101" slen=10 st=u64(@ptr:arena),u64(@ptr:arena+32768),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(1),u64(@ptr:tmp),u64(0),u64(@ptr:adv),u64(0) arena=zero(32768) tmp=zero(256) adv=zero(256) expect ret1=2 expect mem:arena[24:32]=hex(b500000000000000)
case flt_dec      file="t.asm" src="3.14159265358979323846" slen=22 st=u64(@ptr:arena),u64(@ptr:arena+32768),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(1),u64(@ptr:tmp),u64(0),u64(@ptr:adv),u64(0) arena=zero(32768) tmp=zero(256) adv=zero(256) expect ret1=2 expect mem:arena[24:32]=hex(182d4454fb210940)
case flt_hex      file="t.asm" src="0x1.8p+1" slen=8 st=u64(@ptr:arena),u64(@ptr:arena+32768),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(1),u64(@ptr:tmp),u64(0),u64(@ptr:adv),u64(0) arena=zero(32768) tmp=zero(256) adv=zero(256) expect ret1=2 expect mem:arena[24:32]=hex(0000000000000840)
case str_esc      file="t.asm" src="\"hi\\n\\x41\"" slen=10 st=u64(@ptr:arena),u64(@ptr:arena+32768),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(1),u64(@ptr:tmp),u64(0),u64(@ptr:adv),u64(0) arena=zero(32768) tmp=zero(256) adv=zero(256) expect ret1=2 expect mem:arena[24:32]=hex(0400000000000000)
case char_lit     file="t.asm" src="'\\n'" slen=4 st=u64(@ptr:arena),u64(@ptr:arena+32768),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(1),u64(@ptr:tmp),u64(0),u64(@ptr:adv),u64(0) arena=zero(32768) tmp=zero(256) adv=zero(256) expect ret1=2 expect mem:arena[24:32]=hex(0a00000000000000)
case ops_all      file="t.asm" src="<<= << <= < >>= >> >= > >>>= == ~= += -= *= &= |=" slen=49 st=u64(@ptr:arena),u64(@ptr:arena+32768),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(1),u64(@ptr:tmp),u64(0),u64(@ptr:adv),u64(0) arena=zero(32768) tmp=zero(256) adv=zero(256) expect ret1=17
case punct_all    file="t.asm" src="$ : , [ ] ( ) + - * ~ & ^ | = # ! @ { }" slen=39 st=u64(@ptr:arena),u64(@ptr:arena+32768),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(1),u64(@ptr:tmp),u64(0),u64(@ptr:adv),u64(0) arena=zero(32768) tmp=zero(256) adv=zero(256) expect ret1=21
case vec_suffix   file="t.asm" src="v0.16b .local a.b" slen=17 st=u64(@ptr:arena),u64(@ptr:arena+32768),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(1),u64(@ptr:tmp),u64(0),u64(@ptr:adv),u64(0) arena=zero(32768) tmp=zero(256) adv=zero(256) expect ret1=8
case comments_adv file="t.asm" src="/* a\nb */ nop // advise:ignore foo\n" slen=35 st=u64(@ptr:arena),u64(@ptr:arena+32768),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(1),u64(@ptr:tmp),u64(1),u64(@ptr:adv),u64(0) arena=zero(32768) tmp=zero(256) adv=zero(256) expect ret1=3 expect mem:st[112:120]=hex(0100000000000000)
case err_semi     file="t.asm" src="nop ; bad" slen=9 st=u64(@ptr:arena),u64(@ptr:arena+32768),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(1),u64(@ptr:tmp),u64(0),u64(@ptr:adv),u64(0) arena=zero(32768) tmp=zero(256) adv=zero(256) expect ret1=3 expect mem:st[16:24]=hex(0100000000000000)
