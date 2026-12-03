// tests/defogger/fixtures/record/fault_demo.asm — Known stores followed by intentional SIGSEGV fault
// Tests attempted != retired and reverse-continue from first fault.

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

align 16
_start:
    lea r12, [rel fault_slot]
    mov rax, 0xaaaaaaaa11111111
store1_pc:
    mov qword [r12], rax
    mov rbx, 0xbbbbbbbb22222222
store2_pc:
    mov qword [r12], rbx
    xor rcx, rcx
fault_pc:
    mov rdx, qword [rcx]            // Intentional SIGSEGV at NULL!
    xor edi, edi
    mov eax, sys.SYS_EXIT_GROUP
    syscall

align 4096
text_end:

rw_start:
fault_slot: qword 0
file_end:

region bss, address=file_end
bss_end: reserve u8[1], align=1
end
