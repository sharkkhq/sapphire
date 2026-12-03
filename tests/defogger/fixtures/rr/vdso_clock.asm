// tests/defogger/fixtures/rr/vdso_clock.asm — Calls __vdso_clock_gettime via AT_SYSINFO_EHDR
// Verifies that defogger-rr patches vDSO clock_gettime to a trapped syscall so replay is 100% deterministic.
bits 64
org 0x400000

import "std/abi/elf64.asm" as elf

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=file_end - rw_start)

_start:
    // Locate AT_SYSINFO_EHDR (33) on initial stack
    mov rcx, qword [rsp]        // argc
    lea rsi, [rsp + rcx * 8 + 16]   // envp[0]
.skip_env:
    mov rax, qword [rsi]
    add rsi, 8
    test rax, rax
    jnz .skip_env

    xor r12d, r12d              // vdso_base = 0
.aux_lp:
    mov rax, qword [rsi]
    mov rdx, qword [rsi + 8]
    add rsi, 16
    test rax, rax
    jz .have_vdso
    cmp rax, 33                 // AT_SYSINFO_EHDR
    jne .aux_lp
    mov r12, rdx

.have_vdso:
    test r12, r12
    jz .fail

    // Find PT_DYNAMIC in vDSO
    mov r8, qword [r12 + 32]    // e_phoff
    movzx r9d, word [r12 + 54]  // e_phentsize
    movzx r10d, word [r12 + 56] // e_phnum
    xor r11d, r11d
    xor r13d, r13d              // dyn_ptr
.ph_lp:
    cmp r11d, r10d
    jae .fail
    mov rax, r11
    imul rax, r9
    add rax, r8
    cmp dword [r12 + rax], 2    // PT_DYNAMIC
    je .got_dyn
    inc r11d
    jmp .ph_lp
.got_dyn:
    mov r13, qword [r12 + rax + 8]
    add r13, r12                // dyn_ptr

    // Find DT_STRTAB (5) and DT_SYMTAB (6)
    xor r14d, r14d              // strtab
    xor r15d, r15d              // symtab
.dyn_lp:
    mov rax, qword [r13]
    mov rdx, qword [r13 + 8]
    add r13, 16
    test rax, rax
    jz .have_tbls
    cmp rax, 5
    je .set_str
    cmp rax, 6
    je .set_sym
    jmp .dyn_lp
.set_str:
    cmp rdx, r12
    jae .s_ok
    add rdx, r12
.s_ok:
    mov r14, rdx
    jmp .dyn_lp
.set_sym:
    cmp rdx, r12
    jae .y_ok
    add rdx, r12
.y_ok:
    mov r15, rdx
    jmp .dyn_lp

.have_tbls:
    test r14, r14
    jz .fail
    test r15, r15
    jz .fail

    // Find "__vdso_clock_gettime"
.sym_lp:
    cmp r15, r14
    jae .fail
    mov eax, dword [r15]        // st_name
    lea rdi, [r14 + rax]
    lea rsi, [s_target]
    xor ecx, ecx
.cmp_lp:
    mov al, byte [rdi + rcx]
    cmp al, byte [rsi + rcx]
    jne .sym_next
    test al, al
    jz .found_fn
    inc ecx
    jmp .cmp_lp
.sym_next:
    add r15, 24
    jmp .sym_lp

.found_fn:
    mov rbx, qword [r15 + 8]    // st_value
    add rbx, r12                // fn_ptr = vdso_base + st_value

    // Call __vdso_clock_gettime(CLOCK_MONOTONIC=1, &ts) via indirect call!
    and rsp, -16
    mov edi, 1
    lea rsi, [ts_buf]
    call rbx
    test rax, rax
    jnz .fail

    // Use returned tv_nsec to drive a data-dependent branch count & exit code!
    mov rax, qword [ts_buf + 8]
    mov rcx, rax
    and ecx, 0xff
    add ecx, 16
.br_lp:
    dec ecx
    jnz .br_lp

    mov rdi, qword [ts_buf + 8]
    and edi, 0x3f
    mov eax, 60                 // SYS_exit
    syscall

.fail:
    mov edi, 99
    mov eax, 60
    syscall

s_target: byte "__vdso_clock_gettime", 0

align 4096
text_end:
rw_start:
    ts_buf: qword 0, 0
file_end:
