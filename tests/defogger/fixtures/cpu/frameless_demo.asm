// tests/defogger/fixtures/cpu/frameless_demo.asm — Frameless frame-save finish fixture
bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/os/linux.asm" as linux

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=file_end - rw_start)

_start:
    and rsp, -16
    mov rdi, 5
    call frameless_fn
after_frameless:
    mov rdi, 7
    call locals_only_fn
after_locals_only:
    mov rdi, 9
    call manual_epi_fn
after_manual_epi:
    mov edi, 0
    call linux.exit

// No rbp frame pointer: prologue is push rbx; push r12; sub rsp, frame_size
frameless_fn:
    frame save rbx, r12, locals(buf: u64[4]), align 16
        mov rbx, rdi
        mov qword [rsp + frame.buf], rbx
frameless_mid:
        mov r12, qword [rsp + frame.buf]
        add r12, 1
        mov rax, r12
    end
    ret

// No saved GP registers: prologue is sub rsp, frame_size only
locals_only_fn:
    frame save locals(buf: u64[2]), align 16
        mov qword [rsp + frame.buf], rdi
locals_only_mid:
        mov rax, qword [rsp + frame.buf]
        add rax, 2
    end
    ret

// No frame metadata: straight-line epilogue tail outside EXP_FRAME
manual_epi_fn:
    push rbx
    mov rbx, rdi
manual_epi_mid:
    pop rbx
    ret

emit linux.text

align 4096
text_end:
rw_start:
    qword 0
file_end:
