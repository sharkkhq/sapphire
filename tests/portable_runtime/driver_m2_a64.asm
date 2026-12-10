// Freestanding, libc-free AArch64 Linux runtime verification driver for Milestone 2 portable fixtures.
// Assembled with: ./sapphire build --target aapcs64 tests/portable_runtime/driver_m2_a64.asm -o <out>

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux

org 0x400000

ehdr:
    byte elf.ELF_MAG0, elf.ELF_MAG1, elf.ELF_MAG2, elf.ELF_MAG3
    byte elf.ELFCLASS64, elf.ELFDATA2LSB, elf.EV_CURRENT, elf.ELFOSABI_NONE
    fill 8, 0
    word elf.ET_EXEC
    word elf.EM_AARCH64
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

align 4
print_msg:
    // x0=ptr, x1=len
    mov x2, x1
    mov x1, x0
    mov x0, sys.STDOUT
    b linux.write_all

_start:
    // --- 1. Test bb_push_u8 ---
    adr x21, bb_hdr
    adr x22, bb_buf
    str x22, [x21, 0]               // ptr
    str xzr, [x21, 8]               // len
    mov x4, 16
    str x4, [x21, 16]               // cap

    mov x0, x21
    mov x1, 'K'
    bl bb_push_u8.bb_push_u8
    mov x0, x21
    mov x1, 'y'
    bl bb_push_u8.bb_push_u8
    mov x0, x21
    mov x1, 0x80
    bl bb_push_u8.bb_push_u8
    mov x0, x21
    mov x1, 0xff
    bl bb_push_u8.bb_push_u8

    // Check bb header & buffer bytes + sentinel
    ldr x4, [x21, 0]
    cmp x4, x22
    b.ne .fail_bb
    ldr x4, [x21, 8]
    cmp x4, 4
    b.ne .fail_bb
    ldr x4, [x21, 16]
    cmp x4, 16
    b.ne .fail_bb
    ldrb w4, [x22, 0]
    cmp w4, 'K'
    b.ne .fail_bb
    ldrb w4, [x22, 1]
    cmp w4, 'y'
    b.ne .fail_bb
    ldrb w4, [x22, 2]
    cmp w4, 0x80
    b.ne .fail_bb
    ldrb w4, [x22, 3]
    cmp w4, 0xff
    b.ne .fail_bb
    ldrb w4, [x22, 4]
    cmp w4, 0xaa
    b.ne .fail_bb

    adr x0, m_pass_bb
    mov x1, m_pass_bb_end - m_pass_bb
    bl print_msg

    // --- 2. Test call_leaf ---
    mov x0, 19
    mov x1, 23
    bl call_leaf.call_leaf
    cmp x0, 42
    b.ne .fail_call

    adr x0, m_pass_call
    mov x1, m_pass_call_end - m_pass_call
    bl print_msg

    // --- 3. Test make_node (saved regs + stack spill/reload + invoke) ---
    movi x19, 0x1122334455667788
    movi x20, 0x8877665544332211
    mov x0, 7
    mov x1, 1234
    movi x2, 0xcafebabe
    bl make_node.make_node
    mov x23, x0                     // node*

    movi x4, 0x1122334455667788
    cmp x19, x4
    b.ne .fail_node
    movi x4, 0x8877665544332211
    cmp x20, x4
    b.ne .fail_node

    ldr x4, [x23, 0]                // EX_KIND
    cmp x4, 7
    b.ne .fail_node
    ldr x4, [x23, 8]                // EX_LINE
    cmp x4, 1234
    b.ne .fail_node
    ldr x4, [x23, 16]               // EX_LO untouched
    cbnz x4, .fail_node
    ldr x4, [x23, 56]               // EX_FILE (spilled & reloaded)
    movi x5, 0xcafebabe
    cmp x4, x5
    b.ne .fail_node

    adr x0, m_pass_node
    mov x1, m_pass_node_end - m_pass_node
    bl print_msg

    mov x0, 0
    bl linux.exit

.fail_bb:
    adr x0, m_fail_bb
    mov x1, m_fail_bb_end - m_fail_bb
    bl print_msg
    mov x0, 1
    bl linux.exit

.fail_call:
    adr x0, m_fail_call
    mov x1, m_fail_call_end - m_fail_call
    bl print_msg
    mov x0, 1
    bl linux.exit

.fail_node:
    adr x0, m_fail_node
    mov x1, m_fail_node_end - m_fail_node
    bl print_msg
    mov x0, 1
    bl linux.exit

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
