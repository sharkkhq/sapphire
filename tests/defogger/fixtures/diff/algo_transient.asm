// tests/defogger/fixtures/diff/algo_transient.asm — Transient divergence that reconverges
// step_mid diverges (100 vs 101), then step_reconverge masks bit 0 so both return 100!

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux

if_arch x86_64
    bits 64
    org 0x400000

    contract step_init
        inputs    rdi
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract step_mid
        inputs    rdi
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract step_reconverge
        inputs    rdi
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end

    ehdr:
        emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=0, rw_memsz=8)

    step_init:
        mov rax, rdi
        ret

    step_mid:
        mov rax, rdi            // returns 100
        ret

    step_reconverge:
        mov rax, rdi
        and rax, -2             // masks low bit -> 100
        ret

    _start:
        mov edi, 100
        call step_init

        mov rdi, rax
        call step_mid

        mov rdi, rax
        call step_reconverge

        xor edi, edi
        call linux.exit

    emit linux.text

    align 4096
    text_end:
    rw_start:
else
    org 0x400000

    contract step_init
        inputs    x0
        outputs   x0
        clobbers  none
        stack_max 0
        stack_net 0
    end
    contract step_mid
        inputs    x0
        outputs   x0
        clobbers  none
        stack_max 0
        stack_net 0
    end
    contract step_reconverge
        inputs    x0
        outputs   x0
        clobbers  none
        stack_max 0
        stack_net 0
    end

    ehdr:
        emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=0, rw_memsz=8)

    step_init:
        ret

    step_mid:
        add x0, x0, 1           // TRANSIENT DIVERGENCE: returns 101 instead of 100
        ret

    step_reconverge:
        and x0, x0, -2          // RECONVERGES: masks low bit -> 100!
        ret

    _start:
        mov x0, 100
        bl step_init

        bl step_mid

        bl step_reconverge

        mov x0, 0
        bl linux.exit

    emit linux.text

    align 4096
    text_end:
    rw_start:
end
