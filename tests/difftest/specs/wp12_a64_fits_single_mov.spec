# Differential test spec for src/frames.asm:a64_fits_single_mov
routine a64_fits_single_mov
source tests/difftest/fixtures/wp12/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp12/ref_a64.asm

arg val u64
arg is64 u64
compare ret0
case zero_64 val=0 is64=1 expect ret0=1
case lo16_64 val=0x1234 is64=1 expect ret0=1
case hi16_64 val=0x1234000000000000 is64=1 expect ret0=1
case inv_64 val=0xffff1234ffffffff is64=1 expect ret0=1
case multi_64 val=0x123456789abcdef0 is64=1 expect ret0=0
case bitmask_64 val=0x1fffff is64=1 expect ret0=1
case lo16_32 val=0xabcd is64=0 expect ret0=1
case inv_32 val=0xffff1234 is64=0 expect ret0=1
case multi_32 val=0x12345678 is64=0 expect ret0=0
