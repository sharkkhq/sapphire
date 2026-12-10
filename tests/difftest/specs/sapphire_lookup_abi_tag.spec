# Differential test spec for src/sapphire.asm:lookup_abi_tag
routine lookup_abi_tag
source tests/difftest/fixtures/sapphire_tags.asm
ref_aapcs64 tests/difftest/ref/sapphire_tags_a64.asm
arg s cstr
compare ret0
case none     s="none"           expect ret0=0
case sysv_x64 s="sysv_x64"       expect ret0=1
case aapcs64  s="AAPCS64"        expect ret0=3
case linux    s="linux"          expect ret0=10
case lp64     s="lp64"           expect ret0=13
case unknown  s="riscv64"        expect ret0=-1
