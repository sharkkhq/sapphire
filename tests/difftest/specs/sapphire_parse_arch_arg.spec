# Differential test spec for src/sapphire.asm:parse_arch_arg
routine parse_arch_arg
source tests/difftest/fixtures/sapphire_opts.asm
ref_aapcs64 tests/difftest/ref/sapphire_opts_a64.asm
arg s cstr
compare ret0
case x86      s="x86"       expect ret0=0
case x86_64   s="x86_64"    expect ret0=0
case x86d64   s="X86-64"    expect ret0=0
case amd64    s="AMD64"     expect ret0=0
case aarch64  s="aarch64"   expect ret0=1
case arm64    s="ARM64"     expect ret0=1
case unknown  s="riscv64"   expect ret0=-1
case empty    s=""          expect ret0=-1
