// Freestanding, libc-free AArch64 Linux runtime verification driver for `strlen`.
// Assembled with: ./sapphire build --target aapcs64 -I <staged_inc_dir> driver_a64.asm -o <out>
// Includes "strlen_impl.asm" (providing `strlen_impl.strlen`: input x0, result x0).

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux

org 0x400000

// 64 KiB guard unit: page-aligned across 4K, 16K, and 64K Linux kernels.
GUARD_PAGE_SIZE = 65536
REGION_SIZE     = 131072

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
    // PT_LOAD: Read + Execute
    dword elf.PT_LOAD
    dword elf.PF_R | elf.PF_X
    qword 0
    qword ehdr
    qword ehdr
    qword file_end - ehdr
    qword file_end - ehdr
    qword 0x1000
    // PT_GNU_STACK: Read + Write (non-executable stack)
    dword elf.PT_GNU_STACK
    dword elf.PF_R | elf.PF_W
    qword 0, 0, 0, 0, 0, 16
assert $ - phdr == 2 * elf.Elf64Phdr.SIZE

align 4
// check_case(x0=str, x1=expected_len, x2=name_ptr, x3=name_len) -> x0 (0=pass, 1=fail)
check_case:
    stp x29, x30, [sp, -48]!
    stp x21, x22, [sp, 16]
    str x23, [sp, 32]
    mov x21, x1
    mov x22, x2
    mov x23, x3
    bl strlen_impl.strlen
    cmp x0, x21
    b.ne .fail
    mov x0, sys.STDOUT
    adr x1, msg_pass
    mov x2, 5
    bl linux.write_all
    mov x0, sys.STDOUT
    mov x1, x22
    mov x2, x23
    bl linux.write_all
    mov x0, sys.STDOUT
    adr x1, msg_nl
    mov x2, 1
    bl linux.write_all
    mov x0, 0
    b .done
.fail:
    mov x0, sys.STDOUT
    adr x1, msg_fail
    mov x2, 5
    bl linux.write_all
    mov x0, sys.STDOUT
    mov x1, x22
    mov x2, x23
    bl linux.write_all
    mov x0, sys.STDOUT
    adr x1, msg_wrong_len
    mov x2, 15
    bl linux.write_all
    mov x0, 1
.done:
    ldr x23, [sp, 32]
    ldp x21, x22, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

_start:
    mov x20, 0                          // accumulated failure flag

    // Allocate 2 * 64 KiB RW anonymous mapping
    mov x0, REGION_SIZE
    mov x1, sys.PROT_READ | sys.PROT_WRITE
    bl linux.mmap_anon
    cmp x0, 0
    b.le .mmap_fail
    mov x19, x0                         // x19 = base

    // Mark upper 64 KiB as PROT_NONE guard page
    mov x1, GUARD_PAGE_SIZE
    add x24, x19, x1                    // x24 = guard address
    mov x0, x24
    mov x2, 0                           // sys.PROT_NONE = 0
    mov x8, sys.SYS_MPROTECT
    svc 0
    cbnz x0, .mprotect_fail

    // Case 1: "" -> 0
    adr x0, s_empty
    mov x1, 0
    adr x2, n_empty
    mov x3, 5
    bl check_case
    orr x20, x20, x0

    // Case 2: "Sapphire" -> 8
    adr x0, s_sapphire
    mov x1, 8
    adr x2, n_sapphire
    mov x3, 8
    bl check_case
    orr x20, x20, x0

    // Case 3: high bytes (0x80, 'a', 0xff, 'b', 0) -> 4
    adr x0, s_high
    mov x1, 4
    adr x2, n_high
    mov x3, 10
    bl check_case
    orr x20, x20, x0

    // Case 4: "Sapphire\0" with NUL at guard - 1 (last accessible byte) -> 6
    sub x0, x24, 7
    mov w1, 'K'
    strb w1, [x0, 0]
    mov w1, 'y'
    strb w1, [x0, 1]
    mov w1, 'o'
    strb w1, [x0, 2]
    mov w1, 'g'
    strb w1, [x0, 3]
    mov w1, 'r'
    strb w1, [x0, 4]
    mov w1, 'e'
    strb w1, [x0, 5]
    strb wzr, [x0, 6]
    mov x1, 6
    adr x2, n_nul_guard
    mov x3, 16
    bl check_case
    orr x20, x20, x0

    // Case 5: sole NUL at guard - 1 (first and only accessible byte) -> 0
    sub x0, x24, 1
    strb wzr, [x0]
    mov x1, 0
    adr x2, n_sole_nul
    mov x3, 21
    bl check_case
    orr x20, x20, x0

    // Unmap and exit with accumulated status (0=pass, 1=fail)
    mov x0, x19
    mov x1, REGION_SIZE
    bl linux.munmap
    mov x0, x20
    b linux.exit

.mmap_fail:
    mov x0, sys.STDERR
    adr x1, msg_mmap_fail
    mov x2, 24
    bl linux.write_all
    mov x0, 2
    b linux.exit

.mprotect_fail:
    mov x0, sys.STDERR
    adr x1, msg_mprot_fail
    mov x2, 28
    bl linux.write_all
    mov x0, 2
    b linux.exit

emit linux.text

align 4
include "strlen_impl.asm"

s_empty:        byte 0
s_sapphire:       byte "Sapphire", 0
s_high:         byte 0x80, 'a', 0xff, 'b', 0

n_empty:        byte "empty"
n_sapphire:       byte "sapphire"
n_high:         byte "high_bytes"
n_nul_guard:    byte "nul_before_guard"
n_sole_nul:     byte "sole_nul_before_guard"

msg_pass:       byte "PASS "
msg_fail:       byte "FAIL "
msg_wrong_len:  byte ": wrong length", 10
msg_nl:         byte 10
msg_mmap_fail:  byte "FAIL setup: mmap failed", 10
msg_mprot_fail: byte "FAIL setup: mprotect failed", 10

file_end:
