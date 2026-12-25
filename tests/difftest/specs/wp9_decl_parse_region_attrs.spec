# Differential test spec for src/core_decl.asm:parse_region_attrs (6-reg return)
routine w_parse_region_attrs
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg src cstr
arg out outbuf
aux arena outbuf
aux st struct
pin_state st
compare ret0
compare mem out[0:56]

# st[80]=DIAG_QUIET=1, st[184]=ST_ARCH (0=X86, 1=A64), st[224]=ST_OUT_FMT (0=FLAT, 1=ELF64_OBJ)
case a64_req  src=", align=16, requires=asimd, nobits"       out=zero(56) arena=zero(8192) st=u64(@ptr:arena),u64(@ptr:arena+8192),zero(64),u64(1),zero(96),u64(1),zero(32),u64(0),zero(280) expect ret0=1
case x86_elf  src=", alloc, write, exec, requires=sse2+avx2" out=zero(56) arena=zero(8192) st=u64(@ptr:arena),u64(@ptr:arena+8192),zero(64),u64(1),zero(96),u64(0),zero(32),u64(1),zero(280) expect ret0=1
case flat_adr src=", address=0x1000"                         out=zero(56) arena=zero(8192) st=u64(@ptr:arena),u64(@ptr:arena+8192),zero(64),u64(1),zero(96),u64(1),zero(32),u64(0),zero(280) expect ret0=1
case flat_meta src=", alloc"                                 out=zero(56) arena=zero(8192) st=u64(@ptr:arena),u64(@ptr:arena+8192),zero(64),u64(1),zero(96),u64(1),zero(32),u64(0),zero(280) expect ret0=1
case bad_al   src=", align=3"                                out=zero(56) arena=zero(8192) st=u64(@ptr:arena),u64(@ptr:arena+8192),zero(64),u64(1),zero(96),u64(1),zero(32),u64(0),zero(280) expect ret0=0
case bad_arch src=", requires=avx2"                          out=zero(56) arena=zero(8192) st=u64(@ptr:arena),u64(@ptr:arena+8192),zero(64),u64(1),zero(96),u64(1),zero(32),u64(0),zero(280) expect ret0=0
