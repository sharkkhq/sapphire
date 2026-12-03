# Differential test spec for src/ext.asm:ext_is_syntax_word
routine ext_is_syntax_word
source tests/difftest/fixtures/wp13/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp13/ref_a64.asm

arg nm cstr
compare ret0
case kw_do nm="do" expect ret0=1
case kw_end nm="end" expect ret0=1
case kw_let nm="let" expect ret0=1
case kw_if nm="if" expect ret0=1
case kw_while nm="while" expect ret0=1
case kw_repeat nm="repeat" expect ret0=1
case kw_until nm="until" expect ret0=1
case kw_match nm="match" expect ret0=1
case kw_when nm="when" expect ret0=1
case kw_invoke nm="invoke" expect ret0=1
case kw_assert_distinct nm="assert_distinct" expect ret0=1
case kw_mem64 nm="mem64" expect ret0=1
case kw_smem32 nm="smem32" expect ret0=1
case kw_sext32 nm="sext32" expect ret0=1
case kw_zext16 nm="zext16" expect ret0=1
case kw_flags nm="flags" expect ret0=1
case case_sens nm="DO" expect ret0=0
case normal nm="counter" expect ret0=0
case empty nm="" expect ret0=0
