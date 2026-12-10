# Differential test spec for src/sapphire.asm:lookup_gpu_tag
routine lookup_gpu_tag
source tests/difftest/fixtures/sapphire_tags.asm
ref_aapcs64 tests/difftest/ref/sapphire_tags_a64.asm
arg s cstr
compare ret0
case none    s="none"        expect ret0=0
case adreno  s="adreno_a7xx" expect ret0=1
case rdna2   s="RDNA2"       expect ret0=2
case spirv   s="vulkan"      expect ret0=4
case amd     s="amd"         expect ret0=10
case unknown s="cuda"        expect ret0=-1
