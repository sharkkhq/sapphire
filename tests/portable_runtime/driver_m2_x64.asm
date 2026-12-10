// Freestanding, libc-free x86-64 Linux runtime verification driver for Milestone 2 portable fixtures.
// Assembled with: ./sapphire build --target sysv_x64 tests/portable_runtime/driver_m2_x64.asm -o <out>

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux

bits 64
org 0x400000

ehdr:
    byte elf.ELF_MAG0, elf.ELF_MAG1, elf.ELF_MAG2, elf.ELF_MAG3
    byte elf.ELFCLASS64, elf.ELFDATA2LSB, elf.EV_CURRENT, elf.ELFOSABI_NONE
    fill 8, 0
    word elf.ET_EXEC
    word elf.EM_X86_64
    dword elf.EV_CURRENT
    qword _start
    qword phdr - ehdr
    qword 0
    dword 0
    word elf.Elf64Ehdr.SIZE
    word elf.Elf64Phdr.SIZE
    word 2
    word 0, 0, 0
assert $ - ehdr == elf.Elf64Ehdr.SIZE

phdr:
    // PT_LOAD: Read + Write + Execute (allows writable test buffers & node_pool)
    dword elf.PT_LOAD
    dword elf.PF_R | elf.PF_W | elf.PF_X
    qword 0
    qword ehdr
    qword ehdr
    qword file_end - ehdr
    qword file_end - ehdr
    qword 0x1000
    // PT_GNU_STACK: Read + Write
    dword elf.PT_GNU_STACK
    dword elf.PF_R | elf.PF_W
    qword 0, 0, 0, 0, 0, 16
assert $ - phdr == 2 * elf.Elf64Phdr.SIZE

print_msg:
    // rdi=ptr, rsi=len
    mov rdx, rsi
    mov rsi, rdi
    mov edi, sys.STDOUT
    jmp linux.write_all

_start:
    and rsp, -16

    // --- 1. Test bb_push_u8 ---
    lea r12, [rel bb_hdr]
    lea r13, [rel bb_buf]
    mov qword [r12 + 0], r13        // ptr
    mov qword [r12 + 8], 0          // len
    mov qword [r12 + 16], 16        // cap

    mov rdi, r12
    mov rsi, 'K'
    call bb_push_u8.bb_push_u8
    mov rdi, r12
    mov rsi, 'y'
    call bb_push_u8.bb_push_u8
    mov rdi, r12
    mov rsi, 0x80
    call bb_push_u8.bb_push_u8
    mov rdi, r12
    mov rsi, 0xff
    call bb_push_u8.bb_push_u8

    // Check bb header & buffer bytes + sentinel
    cmp qword [r12 + 0], r13
    jne .fail_bb
    cmp qword [r12 + 8], 4
    jne .fail_bb
    cmp qword [r12 + 16], 16
    jne .fail_bb
    cmp byte [r13 + 0], 'K'
    jne .fail_bb
    cmp byte [r13 + 1], 'y'
    jne .fail_bb
    cmp byte [r13 + 2], 0x80
    jne .fail_bb
    cmp byte [r13 + 3], 0xff
    jne .fail_bb
    cmp byte [r13 + 4], 0xaa
    jne .fail_bb

    lea rdi, [rel m_pass_bb]
    mov rsi, m_pass_bb_end - m_pass_bb
    call print_msg

    // --- 2. Test call_leaf ---
    mov rdi, 19
    mov rsi, 23
    call call_leaf.call_leaf
    cmp rax, 42
    jne .fail_call

    lea rdi, [rel m_pass_call]
    mov rsi, m_pass_call_end - m_pass_call
    call print_msg

    // --- 3. Test make_node (saved regs + stack spill/reload + invoke) ---
    mov rbx, 0x1122334455667788
    mov rbp, 0x8877665544332211
    mov rdi, 7
    mov rsi, 1234
    mov rdx, 0xcafebabe
    call make_node.make_node

    mov r14, 0x1122334455667788
    cmp rbx, r14
    jne .fail_node
    mov r14, 0x8877665544332211
    cmp rbp, r14
    jne .fail_node

    cmp qword [rax + 0], 7          // EX_KIND
    jne .fail_node
    cmp qword [rax + 8], 1234       // EX_LINE
    jne .fail_node
    cmp qword [rax + 16], 0         // EX_LO untouched
    jne .fail_node
    mov r14, 0xcafebabe
    cmp qword [rax + 56], r14       // EX_FILE (spilled & reloaded)
    jne .fail_node

    lea rdi, [rel m_pass_node]
    mov rsi, m_pass_node_end - m_pass_node
    call print_msg

    xor edi, edi
    call linux.exit

.fail_bb:
    lea rdi, [rel m_fail_bb]
    mov rsi, m_fail_bb_end - m_fail_bb
    call print_msg
    mov edi, 1
    call linux.exit

.fail_call:
    lea rdi, [rel m_fail_call]
    mov rsi, m_fail_call_end - m_fail_call
    call print_msg
    mov edi, 1
    call linux.exit

.fail_node:
    lea rdi, [rel m_fail_node]
    mov rsi, m_fail_node_end - m_fail_node
    call print_msg
    mov edi, 1
    call linux.exit

emit linux.text

align 16
include "tests/fixtures/portable/bb_push_u8.asm"
align 16
include "tests/fixtures/portable/call_leaf.asm"
align 16
include "tests/fixtures/portable/make_node.asm"

m_pass_bb:   byte "PASS bb_push_u8\n"
m_pass_bb_end:
m_fail_bb:   byte "FAIL bb_push_u8\n"
m_fail_bb_end:
m_pass_call: byte "PASS call_leaf\n"
m_pass_call_end:
m_fail_call: byte "FAIL call_leaf\n"
m_fail_call_end:
m_pass_node: byte "PASS make_node\n"
m_pass_node_end:
m_fail_node: byte "FAIL make_node\n"
m_fail_node_end:

align 8
bb_hdr:
    fill 24, 0
bb_buf:
    fill 16, 0xaa

file_end:
