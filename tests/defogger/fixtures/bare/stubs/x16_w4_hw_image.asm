// tests/defogger/fixtures/bare/stubs/x16_w4_hw_image.asm — Wave 4 x86 16-bit Real Mode HW DR0-DR7 test image
// Exercises genuine 16-bit real mode (CR0.PE=0, CS=DS=SS=0x1000, linear base 0x10000) with:
//   - DR0 hardware execute breakpoint inside a real-mode loop (+ step-over without EFLAGS.RF)
//   - DR1 hardware write watchpoint on DS:0x0200 (linear 0x10200)
//   - DR2 hardware read/write watchpoint on DS:0x0204 (linear 0x10204)
//
// Build: sapphire build --target x86 tests/defogger/fixtures/bare/stubs/x16_w4_hw_image.asm -o x16_w4_hw.img --map x16_w4_hw.map

org 0x7C00

import "tools/defogger/target/kdp/codec.asm" as codec
import "tools/defogger/stub/board/uart16550.asm" as com1
import "tools/defogger/stub/common/kdp_server.asm" as srv
import "tools/defogger/stub/x86_64/stub16.asm" as stub16

include "tools/defogger/stub/x86_64/boot.asm"

bits 64

RM16_DATA_SEG = 0x1000              // DS = 0x1000 -> linear data base 0x10000
RM16_CODE_OFF = 0x9000              // CS = 0x0000, IP = 0x9000 -> linear 0x9000

stub_entry64:
    // Copy 16-bit real-mode payload into linear 0x9000 (CS=0x0000, IP=0x9000)
    lea rsi, [rel rm16_payload_src]
    mov edi, RM16_CODE_OFF
    mov ecx, rm16_payload_end - rm16_payload_src
.cp:
    movzx eax, byte [rsi]
    mov byte [rdi], al
    inc rsi
    inc rdi
    dec ecx
    jnz .cp

    // Seed [0x10204] (DS:0x0204) = 0x4321 for RW watchpoint read test
    mov edi, 0x10204
    mov word [rdi], 0x4321

    xor edi, edi                    // CS = 0x0000
    mov esi, RM16_CODE_OFF          // IP = 0x9000
    mov edx, RM16_DATA_SEG          // SS = 0x1000
    mov ecx, 0x8000                 // SP = 0x8000
    jmp stub16.init_and_run_rm16

// ---- Genuine 16-bit Real Mode Payload (copied to linear 0x9000, CS=0x0000) ----
bits 16
align 16
rm16_payload_src:
    mov ax, 0x1000                  // +0  (3 bytes)
    mov ds, ax                      // +3  (2 bytes) -> DS = 0x1000 (linear base 0x10000)
    xor cx, cx                      // +5  (2 bytes)
    xor ax, ax                      // +7  (2 bytes)
rm16_loop:
    inc cx                          // +9  (1 byte)
rm16_hw_bp:
    add ax, cx                      // +10 (2 bytes) -> HW execute BP target (linear 0x900A), hit 3 times!
    cmp cx, 3                       // +12 (3 bytes)
    jb rm16_loop                    // +15 (2 bytes)
    // AX == 6 after 3 iterations
    mov word [0x0200], 0xBEEF       // -> triggers DR1 HW write watchpoint at DS:0x0200 = linear 0x10200!
    mov dx, word [0x0204]           // -> triggers DR2 HW RW watchpoint at DS:0x0204 = linear 0x10204! (DX = 0x4321)
    add ax, dx                      // AX = 0x4327
    mov word [0x0208], ax           // store final sentinel at DS:0x0208 = linear 0x10208
rm16_done:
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
