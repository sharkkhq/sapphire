// Freestanding, libc-free x86-64 Linux runtime verification driver for `strlen`.
// Assembled with: ./sapphire build --target sysv_x64 -I <staged_inc_dir> driver_x64.asm -o <out>
// Includes "strlen_impl.asm" (providing `strlen_impl.strlen`: input rdi, result rax).

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux

bits 64
org 0x400000

// 64 KiB guard unit: page-aligned across 4K, 16K, and 64K Linux kernels.
GUARD_PAGE_SIZE = 65536
REGION_SIZE     = 131072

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

// check_case(rdi=str, rsi=expected_len, rdx=name_ptr, rcx=name_len) -> rax (0=pass, 1=fail)
check_case:
    push rbx
    push r14
    push r15
    mov rbx, rsi
    mov r14, rdx
    mov r15, rcx
    call strlen_impl.strlen
    cmp rax, rbx
    jne .fail
    mov edi, sys.STDOUT
    lea rsi, [rel msg_pass]
    mov edx, 5
    call linux.write_all
    mov edi, sys.STDOUT
    mov rsi, r14
    mov rdx, r15
    call linux.write_all
    mov edi, sys.STDOUT
    lea rsi, [rel msg_nl]
    mov edx, 1
    call linux.write_all
    xor eax, eax
    jmp .done
.fail:
    mov edi, sys.STDOUT
    lea rsi, [rel msg_fail]
    mov edx, 5
    call linux.write_all
    mov edi, sys.STDOUT
    mov rsi, r14
    mov rdx, r15
    call linux.write_all
    mov edi, sys.STDOUT
    lea rsi, [rel msg_wrong_len]
    mov edx, 15
    call linux.write_all
    mov eax, 1
.done:
    pop r15
    pop r14
    pop rbx
    ret

_start:
    xor r13d, r13d                      // accumulated failure flag

    // Allocate 2 * 64 KiB RW anonymous mapping
    mov edi, REGION_SIZE
    mov esi, sys.PROT_READ | sys.PROT_WRITE
    call linux.mmap_anon
    test rax, rax
    jle .mmap_fail
    mov r12, rax                        // r12 = base

    // Mark upper 64 KiB as PROT_NONE guard page
    lea rdi, [r12 + GUARD_PAGE_SIZE]
    mov r14, rdi                        // r14 = guard address
    mov esi, GUARD_PAGE_SIZE
    xor edx, edx                        // sys.PROT_NONE = 0
    mov eax, sys.SYS_MPROTECT
    syscall
    test rax, rax
    jnz .mprotect_fail

    // Case 1: "" -> 0
    lea rdi, [rel s_empty]
    xor esi, esi
    lea rdx, [rel n_empty]
    mov ecx, 5
    call check_case
    or r13, rax

    // Case 2: "Sapphire" -> 8
    lea rdi, [rel s_sapphire]
    mov esi, 8
    lea rdx, [rel n_sapphire]
    mov ecx, 8
    call check_case
    or r13, rax

    // Case 3: high bytes (0x80, 'a', 0xff, 'b', 0) -> 4
    lea rdi, [rel s_high]
    mov esi, 4
    lea rdx, [rel n_high]
    mov ecx, 10
    call check_case
    or r13, rax

    // Case 4: "Sapphire\0" with NUL at guard - 1 (last accessible byte) -> 6
    lea rdi, [r14 - 7]
    mov byte [rdi + 0], 'K'
    mov byte [rdi + 1], 'y'
    mov byte [rdi + 2], 'o'
    mov byte [rdi + 3], 'g'
    mov byte [rdi + 4], 'r'
    mov byte [rdi + 5], 'e'
    mov byte [rdi + 6], 0
    mov esi, 6
    lea rdx, [rel n_nul_guard]
    mov ecx, 16
    call check_case
    or r13, rax

    // Case 5: sole NUL at guard - 1 (first and only accessible byte) -> 0
    lea rdi, [r14 - 1]
    mov byte [rdi], 0
    xor esi, esi
    lea rdx, [rel n_sole_nul]
    mov ecx, 21
    call check_case
    or r13, rax

    // Unmap and exit with accumulated status (0=pass, 1=fail)
    mov rdi, r12
    mov esi, REGION_SIZE
    call linux.munmap
    mov rdi, r13
    jmp linux.exit

.mmap_fail:
    mov edi, sys.STDERR
    lea rsi, [rel msg_mmap_fail]
    mov edx, 24
    call linux.write_all
    mov edi, 2
    jmp linux.exit

.mprotect_fail:
    mov edi, sys.STDERR
    lea rsi, [rel msg_mprot_fail]
    mov edx, 28
    call linux.write_all
    mov edi, 2
    jmp linux.exit

emit linux.text

align 16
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
