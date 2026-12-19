// tests/defogger/fixtures/bare/stubs/x64_w3_image.asm — Wave 3 x86-64 full-feature test image:
//   - SMP 2-core bring-up (LAPIC INIT-SIPI-SIPI + Fixed IPI stop-all + step-one + resume-all)
//   - AVX-512 ZMM0 round-trip (guest loads ZMM0, stub reads+modifies upper 256b, guest stores ZMM0)
//   - In-stub KSP1 conditional breakpoint (loop RCX=1..10, condition RCX==7, 6 round-trips saved)
//   - Interrupt-driven COM1 IRQ4 HALT break-in while guest spins with IF=1
//
// Build: sapphire build --target x86 tests/defogger/fixtures/bare/stubs/x64_w3_image.asm -o x64_w3.img --map x64_w3.map

org 0x7C00

import "tools/defogger/target/kdp/codec.asm" as codec
import "tools/defogger/stub/board/uart16550.asm" as com1
import "tools/defogger/stub/common/kdp_server.asm" as srv
import "tools/defogger/stub/common/ksp1.asm" as ksp1
import "tools/defogger/stub/x86_64/stub.asm" as x64_stub

include "tools/defogger/stub/x86_64/boot.asm"

bits 64

BSP_STACK       = 0x70000
ZMM_IN_ADDR     = 0x81000           // 64-byte aligned input buffer for ZMM0
ZMM_OUT_ADDR    = 0x81040           // 64-byte aligned output buffer for ZMM0
AP_COUNTER_ADDR = 0x81080           // AP core 1 increments this qword while running

stub_entry64:
    lea rdi, [rel bsp_payload]
    mov esi, BSP_STACK
    lea rdx, [rel ap_payload]
    mov ecx, 3                      // flags: bit0=SMP AP bring-up | bit1=IF=1
    jmp x64_stub.init_and_run_smp

// ---- BSP Payload (Core 0) ----
align 16
bsp_payload:
    // 1. Initialize 64-byte ZMM_IN_ADDR with known pattern & load into ZMM0
    mov edi, ZMM_IN_ADDR
    mov rax, 0x1122334455667788
    mov qword [rdi + 0],  rax
    mov rax, 0x2233445566778899
    mov qword [rdi + 8],  rax
    mov rax, 0x33445566778899AA
    mov qword [rdi + 16], rax
    mov rax, 0x445566778899AABB
    mov qword [rdi + 24], rax
    mov rax, 0x5566778899AABBCC
    mov qword [rdi + 32], rax
    mov rax, 0x66778899AABBCCDD
    mov qword [rdi + 40], rax
    mov rax, 0x778899AABBCCDDEE
    mov qword [rdi + 48], rax
    mov rax, 0x8899AABBCCDDEEFF
    mov qword [rdi + 56], rax

    vmovdqu ymm0, [rdi]
bsp_avx_bp:
    nop                             // host stops here, reads YMM0, modifies upper 128-bit lane
    mov edi, ZMM_OUT_ADDR
    vmovdqu [rdi], ymm0             // guest writes modified YMM0 to memory
bsp_avx_done:
    nop                             // host stops here and verifies ZMM_OUT_ADDR

    // 2. Conditional breakpoint loop: RCX = 1..10 (host sets KSP1 cond RCX == 7 at bsp_cond_bp)
    xor ecx, ecx
bsp_cond_loop:
    inc rcx
bsp_cond_bp:
    nop                             // host sets SW BP + KSP1(RCX==7) here -> 6 round-trips saved!
    cmp rcx, 10
    jb bsp_cond_loop

    // 3. Spin with interrupts enabled (IF=1) for IRQ4 UART RX HALT break-in test
    xor ebx, ebx
    sti
bsp_spin:
    inc rbx
    pause
    jmp bsp_spin

// ---- AP Payload (Core 1..3) ----
align 16
ap_payload:
    // RDI = core_id (1, 2, 3), IF=1
    mov esi, AP_COUNTER_ADDR
.ap_lp:
    inc rdx
    mov qword [rsi], rdx
    pause
    jmp .ap_lp

// ---- Stub Code Emission ----
stub_code_start:
emit codec.text
emit com1.text
emit srv.text
emit ksp1.rodata
emit ksp1.text
emit x64_stub.rodata
emit x64_stub.text
stub_code_end:

padto 41472
