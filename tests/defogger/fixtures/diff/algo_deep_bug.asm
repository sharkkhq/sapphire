// tests/defogger/fixtures/diff/algo_deep_bug.asm — Multi-function memory-propagated bug for root-cause slicing
// Bug is injected in fn_init (stored to stack buffer [ptr]); propagated through fn_scale and fn_offset
// via memory loads/stores (all contract boundaries agree on normalized pointer); first observed
// divergence is 3 functions later at fn_finish (val_a=0x34=52 vs val_b=0x37=55).
// Backward dynamic slicing over register + memory def-use chains identifies root cause in fn_init!

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux

if_arch x86_64
    bits 64
    org 0x400000

    contract fn_init
        inputs    rdi, rsi, rdx
        outputs   none
        clobbers  rax, flags
        stack_max 0
        stack_net 0
    end
    contract fn_scale
        inputs    rdi
        outputs   none
        clobbers  rax, flags
        stack_max 0
        stack_net 0
    end
    contract fn_offset
        inputs    rdi
        outputs   none
        clobbers  rax, flags
        stack_max 0
        stack_net 0
    end
    contract fn_finish
        inputs    rdi
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end

    ehdr:
        emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=0, rw_memsz=8)

    fn_init:
        mov rax, rsi
        add rax, rdx            // 10 + 5 = 15 (0xf)
        mov qword [rdi], rax
        ret

    fn_scale:
        mov rax, qword [rdi]
        imul rax, rax, 3        // 15 * 3 = 45 (0x2d)
        mov qword [rdi], rax
        ret

    fn_offset:
        mov rax, qword [rdi]
        add rax, 7              // 45 + 7 = 52 (0x34)
        mov qword [rdi], rax
        ret

    fn_finish:
        mov rax, qword [rdi]
        ret

    _start:
        sub rsp, 16
        mov rdi, rsp
        mov esi, 10
        mov edx, 5
        call fn_init

        mov rdi, rsp
        call fn_scale

        mov rdi, rsp
        call fn_offset

        mov rdi, rsp
        call fn_finish

        mov rdi, rax
        add rsp, 16
        call linux.exit

    emit linux.text

    align 4096
    text_end:
    rw_start:
else
    org 0x400000

    contract fn_init
        inputs    x0, x1, x2
        outputs   none
        clobbers  x3
        stack_max 0
        stack_net 0
    end
    contract fn_scale
        inputs    x0
        outputs   none
        clobbers  x3, x4
        stack_max 0
        stack_net 0
    end
    contract fn_offset
        inputs    x0
        outputs   none
        clobbers  x3
        stack_max 0
        stack_net 0
    end
    contract fn_finish
        inputs    x0
        outputs   x0
        clobbers  none
        stack_max 0
        stack_net 0
    end

    ehdr:
        emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=0, rw_memsz=8)

    fn_init:
        add x3, x1, x2          // 10 + 5 = 15 (0xf)
        add x3, x3, 1           // INJECTED BUG: off-by-one -> 16 (0x10)
        str x3, [x0]
        ret

    fn_scale:
        ldr x3, [x0]
        mov x4, 3
        mul x3, x3, x4          // 16 * 3 = 48 (0x30)
        str x3, [x0]
        ret

    fn_offset:
        ldr x3, [x0]
        add x3, x3, 7           // 48 + 7 = 55 (0x37)
        str x3, [x0]
        ret

    fn_finish:
        ldr x0, [x0]
        ret

    _start:
        sub sp, sp, 16
        mov x0, sp
        mov x1, 10
        mov x2, 5
        bl fn_init

        mov x0, sp
        bl fn_scale

        mov x0, sp
        bl fn_offset

        mov x0, sp
        bl fn_finish

        add sp, sp, 16
        bl linux.exit

    emit linux.text

    align 4096
    text_end:
    rw_start:
end
