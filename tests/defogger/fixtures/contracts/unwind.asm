// tests/defogger/fixtures/contracts/unwind.asm — Unwind / longjmp inconclusive fixture
// outer_ctx calls inner_longjmp which restores saved RSP and jumps back to outer_ctx,
// bypassing inner_longjmp's return address => explicit INCONCLUSIVE (unwind/longjmp).

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux

contract inner_longjmp
    inputs    rdi, rsi
    outputs   rax
    clobbers  flags
    stack_max 32
    stack_net 0
end

contract middle_fn
    inputs    rdi, rsi
    outputs   rax
    clobbers  flags
    stack_max 48
    stack_net 0
end

contract outer_caller
    inputs    none
    outputs   rax
    clobbers  rdi, rsi, flags
    stack_max 64
    stack_net 0
end

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=0, rw_memsz=8)

// Simulates longjmp(saved_rsp=rdi, target_pc=rsi): skips both inner_longjmp and middle_fn!
inner_longjmp:
    sub rsp, 16
    mov rsp, rdi
    jmp rsi

middle_fn:
    sub rsp, 16
    call inner_longjmp
    add rsp, 16
    ret

outer_caller:
    mov rdi, rsp
    lea rsi, [.recovered]
    call middle_fn
    xor eax, eax                // normal return path (bypassed by longjmp!)
    ret
.recovered:
    mov eax, 1
    ret

_start:
    call outer_caller
    xor edi, edi
    call linux.exit

emit linux.text

align 4096
text_end:
rw_start:
