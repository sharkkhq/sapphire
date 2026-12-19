// tests/defogger/fixtures/bare/stubs/x32_image.asm — Bootable x86 32-bit Protected Mode test image
// Runs a genuine 32-bit protected/compatibility mode payload (CS=0x08 D=1 L=0, SS=DS=ES=0x10)
// under the mode-aware x86-64 KDP v1 stub (arch_id=KDP_ARCH_X86_32, ptr_bytes=4, mode_bits=32).
//
// Build: sapphire build --target x86 tests/defogger/fixtures/bare/stubs/x32_image.asm -o x32.img --map x32.map

org 0x7C00

import "tools/defogger/target/kdp/codec.asm" as codec
import "tools/defogger/stub/board/uart16550.asm" as com1
import "tools/defogger/stub/common/kdp_server.asm" as srv
import "tools/defogger/stub/common/ksp1.asm" as ksp1
import "tools/defogger/stub/x86_64/stub.asm" as x64_stub

include "tools/defogger/stub/x86_64/boot.asm"

bits 64

PM32_STACK = 0x70000

stub_entry64:
    lea rdi, [rel pm32_payload]
    mov esi, PM32_STACK
    xor edx, edx
    mov ecx, 4                      // flags: bit2 = 32-bit protected/compat mode (CS=0x08, SS=0x10)
    jmp x64_stub.init_and_run_smp

// ---- 32-bit Protected Mode Payload (runs in CS=0x08, D=1, L=0) ----
bits 32
align 16
pm32_payload:
    mov eax, 0x11223344
    mov ebx, 0x01010101
pm32_bp:
    add eax, ebx                    // EAX = 0x12233445
    mov dword [0x82000], eax
pm32_done:
    int3                            // completion trap
.halt:
    hlt
    jmp .halt

bits 64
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
