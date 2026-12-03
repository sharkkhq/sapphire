// tests/defogger/fixtures/diff/algo_simd_bug.asm — Cross-arch SIMD algorithm with injected vector bug
// Bug is injected in simd_pack (vector register v0), propagated through memory (16B vector load/store)
// into simd_double (vector shift) and extracted in simd_extract (vector->GP).
// All earlier contract boundaries pass only the normalized stack pointer, so first observed
// divergence is at simd_extract (val_a=0x1e=30 vs val_b=0x28=40).
// Backward dynamic slicing follows GP <- VEC <- MEM <- VEC <- MEM <- VEC to root-cause the exact
// offending vector instruction line in simd_pack!

import "std/abi/elf64.asm" as elf
import "std/os/linux.asm" as linux

if_arch x86_64
    bits 64
    org 0x400000

    contract simd_pack
        inputs    rdi, rsi, rdx
        outputs   none
        clobbers  xmm0, xmm1
        stack_max 0
        stack_net 0
    end
    contract simd_double
        inputs    rdi
        outputs   none
        clobbers  xmm0
        stack_max 0
        stack_net 0
    end
    contract simd_extract
        inputs    rdi
        outputs   rax
        clobbers  xmm0
        stack_max 0
        stack_net 0
    end

    ehdr:
        emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=0, rw_memsz=8)

    simd_pack:
        movq xmm0, rsi
        movq xmm1, rdx
        paddd xmm0, xmm1            // 10 + 5 = 15 (0x0f)
        movdqu [rdi], xmm0
        ret

    simd_double:
        movdqu xmm0, [rdi]
        pslld xmm0, 1               // 15 << 1 = 30 (0x1e)
        movdqu [rdi], xmm0
        ret

    simd_extract:
        movdqu xmm0, [rdi]
        movq rax, xmm0              // 30 (0x1e)
        ret

    _start:
        sub rsp, 32
        mov rdi, rsp
        mov esi, 10
        mov edx, 5
        call simd_pack

        mov rdi, rsp
        call simd_double

        mov rdi, rsp
        call simd_extract

        mov rdi, rax
        add rsp, 32
        call linux.exit

    emit linux.text

    align 4096
    text_end:
    rw_start:
else
    org 0x400000

    contract simd_pack
        inputs    x0, x1, x2
        outputs   none
        clobbers  v0, v1
        stack_max 0
        stack_net 0
    end
    contract simd_double
        inputs    x0
        outputs   none
        clobbers  v0
        stack_max 0
        stack_net 0
    end
    contract simd_extract
        inputs    x0
        outputs   x0
        clobbers  v0
        stack_max 0
        stack_net 0
    end

    ehdr:
        emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=0, rw_memsz=8)

    simd_pack:
        fmov d0, x1
        fmov d1, x2
        add v0.4s, v0.4s, v1.4s     // 10 + 5 = 15 (0x0f)
        add v0.4s, v0.4s, v1.4s     // INJECTED SIMD BUG: extra vector add -> 20 (0x14)
        str q0, [x0]
        ret

    simd_double:
        ldr q0, [x0]
        shl v0.4s, v0.4s, 1         // 20 << 1 = 40 (0x28)
        str q0, [x0]
        ret

    simd_extract:
        ldr q0, [x0]
        fmov x0, d0                 // 40 (0x28)
        ret

    _start:
        sub sp, sp, 32
        mov x0, sp
        mov x1, 10
        mov x2, 5
        bl simd_pack

        mov x0, sp
        bl simd_double

        mov x0, sp
        bl simd_extract

        add sp, sp, 32
        bl linux.exit

    emit linux.text

    align 4096
    text_end:
    rw_start:
end
