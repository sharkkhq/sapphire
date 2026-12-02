# Differential test spec for src/core_decl.asm:is_end_closed_opener
routine is_end_closed_opener
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg word cstr
arg next_eol u64
compare ret0

case do_eol    word="do"         next_eol=1 expect ret0=1
case do_noeol  word="do"         next_eol=0 expect ret0=0
case kw_struct word="STRUCT"     next_eol=0 expect ret0=1
case kw_enum   word="enum"       next_eol=0 expect ret0=1
case kw_region word="region"     next_eol=0 expect ret0=1
case kw_ct     word="contract"   next_eol=0 expect ret0=1
case kw_frame  word="frame"      next_eol=0 expect ret0=1
case kw_shader word="shader"     next_eol=0 expect ret0=1
case kw_dll    word="dll_import" next_eol=0 expect ret0=1
case kw_if     word="if"         next_eol=0 expect ret0=1
case kw_while  word="while"      next_eol=0 expect ret0=1
case kw_match  word="match"      next_eol=0 expect ret0=1
case other     word="mov"        next_eol=1 expect ret0=0
