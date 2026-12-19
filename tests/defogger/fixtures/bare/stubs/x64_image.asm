// tests/defogger/fixtures/bare/stubs/x64_image.asm — Bootable x86-64 BIOS image:
//   boot.asm (16-bit real -> 32-bit protected -> 64-bit long mode)
//   + x86-64 KDP v1 stub
//   + deterministic test payload (loop, call, known store, completion trap)
//
// Build: sapphire build --target x86 tests/defogger/fixtures/bare/stubs/x64_image.asm -o x64_stub.img --map x64_stub.map

org 0x7C00

import "tools/defogger/target/kdp/codec.asm" as codec
import "tools/defogger/stub/board/uart16550.asm" as com1
import "tools/defogger/stub/common/kdp_server.asm" as srv
import "tools/defogger/stub/common/ksp1.asm" as ksp1
import "tools/defogger/stub/x86_64/stub.asm" as x64_stub

// Sector 0 (16-bit real mode) + Sector 1 (32-bit PM -> 64-bit LM)
include "tools/defogger/stub/x86_64/boot.asm"

bits 64

PAYLOAD_STACK   = 0x70000
PAYLOAD_WP_ADDR = 0x80000           // known watched memory address

stub_entry64:
    lea rdi, [rel payload_start]
    mov esi, PAYLOAD_STACK
    jmp x64_stub.init_and_run

// ---- Test Payload ----
// Known deterministic sequence for automated KDP verification:
//   payload_start: initializes RAX=0x1000, RBX=0x2000, RCX=4
//   payload_sw_bp: target for SW breakpoint + single-step (add rax, 0x11)
//   payload_loop:  calls payload_helper 4 times
//   payload_hw_bp: target for HW execute breakpoint
//   payload_store: writes 0xCAFEBABE to [PAYLOAD_WP_ADDR] (target for watchpoint)
//   payload_done:  executes INT3 (app trap) indicating completion, then halts
align 16
payload_start:
    mov eax, 0x1000
    mov ebx, 0x2000
    mov ecx, 4
payload_sw_bp:
    add rax, 0x11                   // after 1 step: RAX = 0x1011
    add rbx, 0x22                   // after 2 steps: RBX = 0x2022
payload_loop:
    call payload_helper
    dec ecx
    jnz payload_loop
payload_hw_bp:
    mov edx, 0xCAFEBABE
    mov edi, PAYLOAD_WP_ADDR
payload_store:
    mov qword [rdi], rdx            // watchpoint triggers right after this store
    add rax, 1
payload_done:
    int3                            // completion trap (unowned INT3 -> KDP_STOP_APP_TRAP)
.halt:
    hlt
    jmp .halt

align 16
payload_helper:
    add rax, 0x100
    ret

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

// Pad image to 81 sectors (41,472 bytes) so BIOS INT 13h AH=42h loads 80 sectors cleanly
padto 41472
