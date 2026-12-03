// tests/defogger/fixtures/contracts/a64_bare_contracts.asm — Bootable AArch64 QEMU virt bare-metal KDP contract fixture
// Boots with Linux AArch64 Image header + AArch64 KDP v1 stub, runs contracted routines
// (bare_clean with declared clobbers v20, bare_viol_v8, bare_viol_fpcr), and finishes with brk #1 (STOP_APP_TRAP).

org 0x40200000

import "tools/defogger/target/kdp/codec.asm" as codec
import "tools/defogger/stub/board/pl011.asm" as pl011
import "tools/defogger/stub/common/kdp_server.asm" as srv
import "tools/defogger/stub/common/ksp1.asm" as ksp1
import "tools/defogger/stub/aarch64/stub.asm" as a64_stub

contract bare_clean
    inputs    x0, x1
    outputs   x0
    clobbers  v20
    stack_max 0
    stack_net 0
end

contract bare_viol_v8
    inputs    x0
    outputs   x0
    clobbers  none
    stack_max 0
    stack_net 0
end

contract bare_viol_fpcr
    inputs    x0
    outputs   x0
    clobbers  x1
    stack_max 0
    stack_net 0
end

// ---- 64-byte Linux AArch64 Image Header (QEMU virt loads at 0x40200000) ----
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

align 16
payload_start:
    mov x0, #10
    mov x1, #20
    bl  bare_clean

    movz x0, #0xBEEF
    bl  bare_viol_v8

    mov x0, #1
    bl  bare_viol_fpcr

payload_done:
    brk #1                          // completion trap (KDP_STOP_APP_TRAP)
.halt:
    wfe
    b   .halt

align 16
bare_clean:
    fmov d20, x0                    // ALLOWED: v20 declared in clobbers
    add x0, x0, x1
    ret

align 16
bare_viol_v8:
    fmov d8, x0                     // DELIBERATE VIOLATION: d8/v8 not declared
    ret

align 16
bare_viol_fpcr:
    mrs x1, fpcr
    orr x1, x1, #0x00400000         // DELIBERATE VIOLATION: modifies FPCR RMode
    msr fpcr, x1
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
