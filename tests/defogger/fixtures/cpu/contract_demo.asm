// tests/defogger/fixtures/cpu/contract_demo.asm — Fixture for .defogger contracts, finish, and violation checks
bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/os/linux.asm" as linux

contract good_fn
    inputs    rdi
    outputs   rax
    clobbers  flags
    stack_max 16
    stack_net 0
end

contract bad_clobber
    inputs    rdi
    outputs   rax
    clobbers  flags
    stack_max 0
    stack_net 0
end

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=file_end - rw_start)

_start:
    and rsp, -16
    mov rbx, 0x123456789abcdef0
    mov rdi, 5
    call good_fn
after_good:
    mov rdi, 7
    call bad_clobber
after_bad:
    call frameless_mid
    mov edi, 0
    call linux.exit

good_fn:
    push rbp
    mov rbp, rsp
    lea rax, [rdi + 100]
    pop rbp
    ret

// Deliberately violates its declared contract by clobbering rbx!
bad_clobber:
    mov rbx, 0xdeadbeefcafebabe
    lea rax, [rdi + 1]
    ret

// Frameless function with no push rbp — used to test honest finish refusal mid-body
frameless_mid:
    nop
    nop
    ret

emit linux.text

align 4096
text_end:
rw_start:
    qword 0
file_end:
