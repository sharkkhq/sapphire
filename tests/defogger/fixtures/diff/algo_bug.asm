// tests/defogger/fixtures/diff/algo_bug.asm — Same algorithm with injected bug on AArch64 side
// step_add agrees (15), step_mul diverges on AArch64 (46 instead of 45)!

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux

if_arch x86_64
    bits 64
    org 0x400000

    contract step_add
        inputs    rdi, rsi
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract step_mul
        inputs    rdi, rsi
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract step_final
        inputs    rdi, rsi
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end

    ehdr:
        emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=0, rw_memsz=8)

    step_add:
        lea rax, [rdi + rsi]
        ret

    step_mul:
        mov rax, rdi
        imul rax, rsi
        ret

    step_final:
        lea rax, [rdi + rsi]
        ret

    _start:
        mov edi, 10
        mov esi, 5
        call step_add

        mov rdi, rax
        mov esi, 3
        call step_mul

        mov rdi, rax
        mov esi, 7
        call step_final

        mov rdi, rax
        call linux.exit

    emit linux.text

    align 4096
    text_end:
    rw_start:
else
    org 0x400000

    contract step_add
        inputs    x0, x1
        outputs   x0
        clobbers  none
        stack_max 0
        stack_net 0
    end
    contract step_mul
        inputs    x0, x1
        outputs   x0
        clobbers  none
        stack_max 0
        stack_net 0
    end
    contract step_final
        inputs    x0, x1
        outputs   x0
        clobbers  none
        stack_max 0
        stack_net 0
    end

    ehdr:
        emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=0, rw_memsz=8)

    step_add:
        add x0, x0, x1
        ret

    step_mul:
        mul x0, x0, x1
        add x0, x0, 1           // INJECTED BUG: off-by-one on AArch64!
        ret

    step_final:
        add x0, x0, x1
        ret

    _start:
        mov x0, 10
        mov x1, 5
        bl step_add

        mov x1, 3
        bl step_mul

        mov x1, 7
        bl step_final

        bl linux.exit

    emit linux.text

    align 4096
    text_end:
    rw_start:
end
