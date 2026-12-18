bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "defogger/core/compat32.asm" as c32
import "defogger/target/linux/abi/ptrace_x64.asm" as pt

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=file_end - rw_start)

_start:
    and rsp, -16
    sub rsp, 1024
    mov rdi, rsp
    mov dword [rdi + c32.UR32_EBX], 0x11223344
    mov dword [rdi + c32.UR32_ECX], 0x55667788
    mov dword [rdi + c32.UR32_EDX], 0x99aabbcc
    mov dword [rdi + c32.UR32_ESI], 0xddeeff00
    mov dword [rdi + c32.UR32_EDI], 0x12345678
    mov dword [rdi + c32.UR32_EBP], 0xcafebabe
    mov dword [rdi + c32.UR32_EAX], 0x0badf00d
    mov dword [rdi + c32.UR32_DS], 0x2b
    mov dword [rdi + c32.UR32_ES], 0x2b
    mov dword [rdi + c32.UR32_FS], 0x0
    mov dword [rdi + c32.UR32_GS], 0x63
    mov dword [rdi + c32.UR32_ORIG_EAX], 0x0b
    mov dword [rdi + c32.UR32_EIP], 0x08041234
    mov dword [rdi + c32.UR32_CS], 0x23
    mov dword [rdi + c32.UR32_EFLAGS], 0x246
    mov dword [rdi + c32.UR32_ESP], 0xbfff0000
    mov dword [rdi + c32.UR32_SS], 0x2b

    lea rsi, [rsp + 256]
    call c32.unpack32
    lea r8, [rsp + 256]
    mov rax, 0x11223344
    cmp qword [r8 + pt.UserRegsX64.rbx], rax
    jne .fail
    mov rax, 0x55667788
    cmp qword [r8 + pt.UserRegsX64.rcx], rax
    jne .fail
    mov rax, 0x99aabbcc
    cmp qword [r8 + pt.UserRegsX64.rdx], rax
    jne .fail
    mov rax, 0xddeeff00
    cmp qword [r8 + pt.UserRegsX64.rsi], rax
    jne .fail
    mov rax, 0x12345678
    cmp qword [r8 + pt.UserRegsX64.rdi], rax
    jne .fail
    mov rax, 0xcafebabe
    cmp qword [r8 + pt.UserRegsX64.rbp], rax
    jne .fail
    mov rax, 0x0badf00d
    cmp qword [r8 + pt.UserRegsX64.rax], rax
    jne .fail
    mov rax, 0x08041234
    cmp qword [r8 + pt.UserRegsX64.rip], rax
    jne .fail
    mov rax, 0xbfff0000
    cmp qword [r8 + pt.UserRegsX64.rsp], rax
    jne .fail
    mov rax, 0x246
    cmp qword [r8 + pt.UserRegsX64.eflags], rax
    jne .fail
    mov rax, 0x23
    cmp qword [r8 + pt.UserRegsX64.cs], rax
    jne .fail
    cmp qword [r8 + pt.UserRegsX64.ss], 0x2b
    jne .fail
    cmp qword [r8 + pt.UserRegsX64.ds], 0x2b
    jne .fail
    cmp qword [r8 + pt.UserRegsX64.es], 0x2b
    jne .fail
    cmp qword [r8 + pt.UserRegsX64.gs], 0x63
    jne .fail
    cmp qword [r8 + pt.UserRegsX64.orig_rax], 0x0b
    jne .fail
    cmp qword [r8 + pt.UserRegsX64.r8], 0
    jne .fail
    cmp qword [r8 + pt.UserRegsX64.r9], 0
    jne .fail
    cmp qword [r8 + pt.UserRegsX64.r10], 0
    jne .fail
    cmp qword [r8 + pt.UserRegsX64.r11], 0
    jne .fail
    cmp qword [r8 + pt.UserRegsX64.r12], 0
    jne .fail
    cmp qword [r8 + pt.UserRegsX64.r13], 0
    jne .fail
    cmp qword [r8 + pt.UserRegsX64.r14], 0
    jne .fail
    cmp qword [r8 + pt.UserRegsX64.r15], 0
    jne .fail

    // modify canonical regs then repack
    mov eax, 0x08041235
    mov qword [r8 + pt.UserRegsX64.rip], rax
    mov eax, 0xbffefffc
    mov qword [r8 + pt.UserRegsX64.rsp], rax
    mov eax, 0x55aa55aa
    mov qword [r8 + pt.UserRegsX64.rax], rax
    mov eax, 0xdeadbeef
    mov qword [r8 + pt.UserRegsX64.rbx], rax
    mov eax, 0x207
    mov qword [r8 + pt.UserRegsX64.eflags], rax
    lea rsi, [rsp + 512]
    mov rdi, r8
    call c32.pack32
    lea r9, [rsp + 512]
    cmp dword [r9 + c32.UR32_EIP], 0x08041235
    jne .fail
    cmp dword [r9 + c32.UR32_ESP], 0xbffefffc
    jne .fail
    cmp dword [r9 + c32.UR32_EAX], 0x55aa55aa
    jne .fail
    cmp dword [r9 + c32.UR32_EBX], 0xdeadbeef
    jne .fail
    cmp dword [r9 + c32.UR32_EFLAGS], 0x207
    jne .fail
    cmp dword [r9 + c32.UR32_CS], 0x23
    jne .fail

    mov edi, 0x23
    call c32.is_cs32
    cmp eax, 1
    jne .fail
    mov edi, 0x33
    call c32.is_cs32
    cmp eax, 0
    jne .fail
    lea rdi, [rsp + 256]
    call c32.is_compat_regs
    cmp eax, 1
    jne .fail
    mov qword [r8 + pt.UserRegsX64.cs], 0x33
    lea rdi, [rsp + 256]
    call c32.is_compat_regs
    cmp eax, 0
    jne .fail

    // normalize64 fallback: copy 64-bit layout with cs=0x23, verify r8..zeroed and 32-bit masks
    mov rdi, rsp
    lea rsi, [rsp + 256]
    mov eax, 0x11111111
    mov qword [rdi + 0], rax
    mov rax, -1
    mov qword [rdi + pt.UserRegsX64.r8], rax
    mov rax, 0x1deadbeef
    mov qword [rdi + pt.UserRegsX64.rip], rax
    mov eax, 0x23
    mov qword [rdi + pt.UserRegsX64.cs], rax
    call c32.normalize64
    lea r8, [rsp + 256]
    cmp qword [r8 + pt.UserRegsX64.r8], 0
    jne .fail
    cmp qword [r8 + pt.UserRegsX64.r15], 0
    jne .fail
    mov rax, 0xdeadbeef
    cmp qword [r8 + pt.UserRegsX64.rip], rax
    jne .fail

    xor edi, edi
    call linux.exit
.fail:
    mov edi, 1
    call linux.exit

emit linux.text
emit c32.text

align 4096
text_end:
rw_start:
    qword 0
file_end:
