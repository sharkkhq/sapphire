// tests/defogger/fixtures/bare/a64_bare.asm — Tiny AArch64 bare-metal image for headless qemu-system-aarch64 -M virt
// Assembled with: ./sapphire build --target aarch64 tests/defogger/fixtures/bare/a64_bare.asm -o a64_bare.bin
// Loaded at 0x40200000 via -device loader,file=a64_bare.bin,addr=0x40200000,cpu-num=0.
// Sets known x0/x1/x2, hits bp_here, then stores x0 to [0x40300000] in a loop.

org 0x40200000

a64_start:
    movz x0, #0x1234
    movk x0, #0x5678, lsl #16
    movz x1, #0xbeef
    movk x1, #0xdead, lsl #16
    movz x2, #0x4030, lsl #16
bp_here:
    nop
store_loop:
    str x0, [x2]
    add x0, x0, #1
    b store_loop
