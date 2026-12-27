# Differential test spec for src/core.asm:parse_file_tokens
routine w_parse_tokens_src
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

arg src cstr
arg is_root u64
arg is_imp u64
arg out outbuf
aux st struct
pin_state st 2208
compare ret0
compare mem out[0:32]
case prog_core src="org 0x400000\nK = 16\nstart:\n.lp:\nbyte 1, 2\nf32 1.0\nalign 8\nfill 4, 0\nassert K\nalias a = start\nnop\n" is_root=1 is_imp=0 out=zero(32) st=zero(16),u64(1),zero(568),u64(1),zero(496) expect ret0=0
case conds_and_region src="if_arch aarch64\nA = 1\nelseif_arch x86\nA = 2\nelse\nA = 3\nend\nregion text\nfn:\nnop\nend\n" is_root=1 is_imp=0 out=zero(32) st=zero(16),u64(1),zero(568),u64(1),zero(496)
case err_unterm_cond src="if_arch aarch64\nA = 1\n" is_root=1 is_imp=0 out=zero(32) st=zero(16),u64(1),zero(568),u64(1),zero(496) expect ret0=1
