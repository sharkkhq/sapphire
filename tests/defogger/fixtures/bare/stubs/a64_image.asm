// tests/defogger/fixtures/bare/stubs/a64_image.asm — Bootable AArch64 QEMU virt raw image:
//   Linux AArch64 Image 64-byte header (so QEMU -kernel loads at 0x40000000)
//   + AArch64 KDP v1 stub
//   + deterministic test payload (loop, call, known store, completion BRK #1)
//
// Build: sapphire build --target aarch64 tests/defogger/fixtures/bare/stubs/a64_image.asm -o a64_stub.bin --map a64_stub.map
// QEMU virt loads a Linux AArch64 Image (magic "ARM\x64", text_offset=0) at 0x40200000.

org 0x40200000

import "tools/defogger/target/kdp/codec.asm" as codec
import "tools/defogger/stub/board/pl011.asm" as pl011
import "tools/defogger/stub/common/kdp_server.asm" as srv
import "tools/defogger/stub/common/ksp1.asm" as ksp1
import "tools/defogger/stub/aarch64/stub.asm" as a64_stub

PAYLOAD_WP_ADDR = 0x401E0000        // known watched address in Normal RAM

// ---- 64-byte Linux AArch64 Image Header (QEMU loads at 0x40000000 + text_offset=0) ----
image_header:
    b   stub_entry_a64              // +0x00: code0
    dword 0                         // +0x04: code1
    qword 0                         // +0x08: text_offset = 0
    qword 0x10000                   // +0x10: image_size = 64 KiB
    qword 0                         // +0x18: flags
    qword 0                         // +0x20: res2
    qword 0                         // +0x28: res3
    qword 0                         // +0x30: res4
    dword 0x644D5241                // +0x38: magic "ARM\x64"
    dword 0                         // +0x3C: res5

stub_entry_a64:
    adr x0, payload_start
    movz x1, #0x401C, lsl #16       // A64_PAYLOAD_STACK
    b   a64_stub.init_and_run

// ---- Test Payload ----
// Deterministic sequence matching x64_image.asm:
//   payload_start: initializes X0=0x1000, X1=0x2000, X2=4
//   payload_sw_bp: SW breakpoint + single-step target (add x0, x0, #0x11)
//   payload_loop:  calls payload_helper 4 times
//   payload_hw_bp: HW execute breakpoint target
//   payload_store: writes 0xCAFEBABE to [PAYLOAD_WP_ADDR] (watchpoint target)
//   payload_done:  BRK #1 completion trap (unowned -> KDP_STOP_APP_TRAP)
align 16
payload_start:
    mov x0, #0x1000
    mov x1, #0x2000
    mov x2, #4
payload_sw_bp:
    add x0, x0, #0x11               // after 1 step: X0 = 0x1011
    add x1, x1, #0x22               // after 2 steps: X1 = 0x2022
payload_loop:
    bl  payload_helper
    subs x2, x2, #1
    b.ne payload_loop
payload_hw_bp:
    movz x3, #0xBABE
    movk x3, #0xCAFE, lsl #16
    movz x4, #0x401E, lsl #16       // PAYLOAD_WP_ADDR
payload_store:
    str x3, [x4]                    // watchpoint triggers on this store
    add x0, x0, #1
payload_done:
    brk #1                          // completion trap (KDP_STOP_APP_TRAP)
.halt:
    wfe
    b   .halt

align 16
payload_helper:
    add x0, x0, #0x100
    ret

// ---- Stub Code Emission ----
stub_code_start:
emit codec.text
emit pl011.text
emit srv.text
emit ksp1.rodata
emit ksp1.text
emit a64_stub.text
stub_code_end:
