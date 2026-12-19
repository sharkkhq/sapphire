// tests/defogger/fixtures/bare/stubs/x16_image.asm — Bootable x86 16-bit Real Mode test image
// Copies a 16-bit real-mode payload to physical 0x10000 (CS=0x1000, IP=0x0000) and launches
// stub16.init_and_run_rm16 so the payload runs in genuine 16-bit real mode with seg:off addressing.
//
// Build: sapphire build --target x86 tests/defogger/fixtures/bare/stubs/x16_image.asm -o x16.img --map x16.map

org 0x7C00

import "tools/defogger/target/kdp/codec.asm" as codec
import "tools/defogger/stub/board/uart16550.asm" as com1
import "tools/defogger/stub/common/kdp_server.asm" as srv
import "tools/defogger/stub/x86_64/stub16.asm" as stub16

include "tools/defogger/stub/x86_64/boot.asm"

bits 64

RM16_SEG      = 0x1000              // linear base 0x10000
RM16_LIN_BASE = 0x10000

stub_entry64:
    // Copy 16-bit real-mode payload into linear 0x10000 (CS=0x1000, IP=0x0000)
    lea rsi, [rel rm16_payload_src]
    mov edi, RM16_LIN_BASE
    mov ecx, rm16_payload_end - rm16_payload_src
.cp:
    movzx eax, byte [rsi]
    mov byte [rdi], al
    inc rsi
    inc rdi
    dec ecx
    jnz .cp

    mov edi, RM16_SEG               // CS = 0x1000
    xor esi, esi                    // IP = 0x0000
    mov edx, RM16_SEG               // SS = 0x1000
    mov ecx, 0x8000                 // SP = 0x8000
    jmp stub16.init_and_run_rm16

// ---- Genuine 16-bit Real Mode Payload (runs at 0x1000:0x0000 -> linear 0x10000) ----
bits 16
align 16
rm16_payload_src:
    mov ax, 0x1234                  // +0 (3 bytes: B8 34 12)
    mov bx, 0x5678                  // +3 (3 bytes: BB 78 56)
rm16_bp_off:
    add ax, bx                      // +6 (2 bytes: 01 D8) -> AX = 0x68AC
    mov word [0x0100], ax           // +8 -> stores 0x68AC at DS:0x0100 = linear 0x10100!
rm16_done_off:
    int3                            // app trap completion
.halt:
    hlt
    jmp .halt
rm16_payload_end:

bits 64
// ---- Stub Code Emission ----
stub_code_start:
emit codec.text
emit com1.text
emit srv.text
emit stub16.rodata
emit stub16.text
stub_code_end:

padto 41472
