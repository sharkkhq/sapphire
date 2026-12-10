// tests/defogger/fixtures/bare/stubs/a64_w3_image.asm — Wave 3 AArch64 full-feature test image:
//   - SMP 2-core bring-up via PSCI CPU_ON + GICv3 SGI 0 stop-all + step-one + resume-all
//   - Full Q0..Q31 round-trip (guest loads Q15, stub reads+modifies Q15, guest stores Q15) + SVE bank
//   - All architectural HW comparators (uses 6th BRP > 4 on QEMU virt -cpu max!)
//   - In-stub KSP1 conditional breakpoint (loop X2=1..10, condition X2==7, 6 round-trips saved)
//   - Interrupt-driven PL011 SPI 33 HALT break-in while guest spins with IRQ unmasked
//
// Build: sapphire build --target aarch64 tests/defogger/fixtures/bare/stubs/a64_w3_image.asm -o a64_w3.bin --map a64_w3.map

org 0x40200000

import "tools/defogger/target/kdp/codec.asm" as codec
import "tools/defogger/stub/board/pl011.asm" as pl011
import "tools/defogger/stub/common/kdp_server.asm" as srv
import "tools/defogger/stub/common/ksp1.asm" as ksp1
import "tools/defogger/stub/aarch64/stub.asm" as a64_stub

Q_IN_ADDR       = 0x401E1000
Q_OUT_ADDR      = 0x401E1040
AP_COUNTER_ADDR = 0x401E1080

image_header:
    b   stub_entry_a64
    dword 0
    qword 0
    qword 0x20000
    qword 0
    qword 0
    qword 0
    qword 0
    dword 0x644D5241
    dword 0

stub_entry_a64:
    adr  x0, bsp_payload
    movz x1, #0x401C, lsl #16       // BSP payload stack
    adr  x2, ap_payload
    mov  x3, #3                     // flags: bit0=SMP | bit1=unmask IRQ (I=0)
    b    a64_stub.init_and_run_smp

// ---- BSP Payload (Core 0) ----
align 16
bsp_payload:
    // 1. Load known 128-bit pattern into Q15
    movz x5, #0x1000
    movk x5, #0x401E, lsl #16       // Q_IN_ADDR
    movz x6, #0x0011
    movk x6, #0xEEFF, lsl #16
    movk x6, #0xCCDD, lsl #32
    movk x6, #0xAABB, lsl #48       // 0xAABBCCDDEEFF0011
    movz x7, #0x8899
    movk x7, #0x6677, lsl #16
    movk x7, #0x4455, lsl #32
    movk x7, #0x2233, lsl #48       // 0x2233445566778899
    stp  x6, x7, [x5]
    ldr  q15, [x5]
bsp_fp_bp:
    nop                             // host stops here, reads Q15 + SVE, modifies Q15
    add  x5, x5, #0x40              // Q_OUT_ADDR
    str  q15, [x5]
bsp_fp_done:
    nop                             // host verifies Q_OUT_ADDR has modified Q15

    // 2. 6th HW breakpoint target (comparator index 5, proving > 4 comparators work!)
    nop
bsp_hwbp6_target:
    mov  x8, #0x666

    // 3. Conditional breakpoint loop: X2 = 1..10 (host sets KSP1 cond X2 == 7 at bsp_cond_bp)
    mov  x2, #0
bsp_cond_loop:
    add  x2, x2, #1
bsp_cond_bp:
    nop                             // host sets SW BP + KSP1(X2==7) -> 6 round-trips saved!
    cmp  x2, #10
    b.lo bsp_cond_loop

    // 4. Infinite spin with IRQ unmasked (PSTATE.I=0) for GICv3 PL011 SPI 33 HALT break-in
    mov  x1, #0
bsp_spin:
    add  x1, x1, #1
    b    bsp_spin

// ---- AP Payload (Core 1..3) ----
align 16
ap_payload:
    // X0 = core_id (1..3), IRQ unmasked (I=0)
    movz x5, #0x1080
    movk x5, #0x401E, lsl #16       // AP_COUNTER_ADDR
    mov  x3, #0
.ap_lp:
    add  x3, x3, #1
    str  x3, [x5]
    b    .ap_lp

// ---- Stub Code Emission ----
stub_code_start:
emit codec.text
emit pl011.text
emit srv.text
emit ksp1.rodata
emit ksp1.text
emit a64_stub.text
stub_code_end:
