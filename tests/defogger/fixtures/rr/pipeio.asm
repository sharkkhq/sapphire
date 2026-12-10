// tests/defogger/fixtures/rr/pipeio.asm — Pipe I/O fixture (pipe2 + write + read + close)
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys

bits 64
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

s_msg: byte "sapphire-rr-pipe-payload-2026!", 0
S_MSG_LEN = 28

_start:
    sub rsp, 64
    // pipe2(rsp, 0)
    mov rdi, rsp
    xor esi, esi
    mov eax, 293                    // SYS_PIPE2
    syscall
    test rax, rax
    js .fail

    mov r12d, dword [rsp + 0]       // read fd
    mov r13d, dword [rsp + 4]       // write fd

    // write(wfd, s_msg, S_MSG_LEN)
    mov edi, r13d
    lea rsi, [rel s_msg]
    mov edx, S_MSG_LEN
    mov eax, sys.SYS_WRITE
    syscall
    cmp rax, S_MSG_LEN
    jne .fail

    // read(rfd, rsp+16, S_MSG_LEN)
    mov edi, r12d
    lea rsi, [rsp + 16]
    mov edx, S_MSG_LEN
    mov eax, sys.SYS_READ
    syscall
    cmp rax, S_MSG_LEN
    jne .fail

    // close both fds
    mov edi, r12d
    mov eax, sys.SYS_CLOSE
    syscall
    mov edi, r13d
    mov eax, sys.SYS_CLOSE
    syscall

    // Compute checksum over read payload
    xor ebx, ebx
    xor ecx, ecx
.chk:
    cmp ecx, S_MSG_LEN
    jae .done
    movzx eax, byte [rsp + 16 + rcx]
    add ebx, eax
    inc ecx
    jmp .chk
.done:
    mov edi, ebx
    and edi, 0x3f
    mov eax, sys.SYS_EXIT_GROUP
    syscall

.fail:
    mov edi, 99
    mov eax, sys.SYS_EXIT_GROUP
    syscall

text_end:
align 4096
rw_start:
file_end:
mem_end:
