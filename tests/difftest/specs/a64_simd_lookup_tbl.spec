# Differential test spec for src/a64_simd.asm:lookup_tbl
routine lookup_tbl
source src/a64_simd.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble include once "tests/difftest/fixtures/wp19_sapphire_env.asm" as sapphire
preamble include once "tests/difftest/fixtures/wp19_elf_consts.asm" as elf64_obj
preamble include once "src/sys.asm" as sys
preamble import "src/ieee.hydro" as ieee
preamble include once "src/ieee.hydro" as ieee
preamble emit ieee.text
preamble include once "tests/difftest/fixtures/wp19_lexer_stub.asm" as lexer
preamble include once "tests/difftest/fixtures/wp19_core_stub.asm" as core
preamble include once "tests/difftest/fixtures/wp19_expr_stub.asm" as expr
preamble include once "tests/difftest/fixtures/wp19_a64_enc_stub.asm" as a64_enc
preamble include once "tests/difftest/fixtures/wp19_a64_dis_stub.asm" as a64_dis
# Note: post-#45 PIC lookup_tbl takes table-relative offsets (sym - tbl_base),
# so pre-PIC ref_aapcs64 (absolute pointers) is no longer ABI-compatible here.

arg key cstr
arg tbl struct
compare ret0
compare ret1

# 48-byte table followed inline by "fadd\0" at +48 and "fsub\0" at +56
case hit1 key="fadd" tbl=u64(48),u64(0x11),u64(56),u64(0x22),u64(0),u64(0),u32(0x64646166),u32(0),u32(0x62757366),u32(0)
case hit2 key="fsub" tbl=u64(48),u64(0x11),u64(56),u64(0x22),u64(0),u64(0),u32(0x64646166),u32(0),u32(0x62757366),u32(0)
case miss key="fmul" tbl=u64(48),u64(0x11),u64(56),u64(0x22),u64(0),u64(0),u32(0x64646166),u32(0),u32(0x62757366),u32(0)
