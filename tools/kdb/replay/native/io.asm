// tools/kdb/replay/native/io.asm — Thin stdout formatting & SHA-256 file helper
// Needed because platform/linux/io.asm imports std/fmt.asm as `fmt`, which collides
// with tools/kdb/trace/format.asm's alias `fmt` when both are linked into one binary.
// Dependencies: std/abi/linux.asm, std/os/linux.asm, std/str.asm, std/fmt.asm, std/crypto/sha256.asm
// Regions: text

import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/str.asm" as str
import "std/fmt.asm" as sfmt
import "std/crypto/sha256.asm" as sha
import "sys.asm" as rsys

if_arch x86
    bits 64
end

if_arch x86_64
    contract write_cstr
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
    contract write_nl
        inputs    none
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 24
        stack_net 0
    end
    contract write_hex64
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 48
        stack_net 0
    end
    contract write_dec64
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 88
        stack_net 0
    end
    contract write_i64
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 88
        stack_net 0
    end
    contract sha256_file
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4672
        stack_net 0
    end
end

region text, align=16
if_arch x86_64
    write_cstr:
        push rbx
        mov rbx, rdi
        call str.len
        mov rdx, rax
        mov rsi, rbx
        mov edi, sys.STDOUT
        call linux.write_all
        pop rbx
        ret

    write_nl:
        sub rsp, 16
        mov byte [rsp], 10
        mov edi, sys.STDOUT
        mov rsi, rsp
        mov edx, 1
        call linux.write_all
        add rsp, 16
        ret

    write_hex64:
        sub rsp, 32
        mov ecx, 16
        mov rax, rdi
    .wh_lp:
        mov rdx, rax
        and edx, 0xf
        cmp edx, 10
        jb .wh_dig
        add edx, 'a' - 10
        jmp .wh_st
    .wh_dig:
        add edx, '0'
    .wh_st:
        mov byte [rsp + rcx - 1], dl
        shr rax, 4
        dec rcx
        jnz .wh_lp
        mov edi, sys.STDOUT
        mov rsi, rsp
        mov edx, 16
        call linux.write_all
        add rsp, 32
        ret

    write_dec64:
        sub rsp, 48
        mov rdx, rdi
        mov rdi, rsp
        mov esi, 32
        call sfmt.u64_dec
        mov rdx, rax
        mov edi, sys.STDOUT
        mov rsi, rsp
        call linux.write_all
        add rsp, 48
        ret

    write_i64:
        sub rsp, 48
        mov rdx, rdi
        mov rdi, rsp
        mov esi, 32
        call sfmt.i64_dec
        mov rdx, rax
        mov edi, sys.STDOUT
        mov rsi, rsp
        call linux.write_all
        add rsp, 48
        ret

    // sha256_file(path=rdi, out_digest_32=rsi) -> rax=0 or -1
    sha256_file:
        push rbx
        push r12
        push r13
        sub rsp, 4224                   // 4096B read buf + 128B Sha256Ctx
        mov rbx, rsi                    // out_digest_32

        mov rsi, rdi
        mov rdi, sys.AT_FDCWD
        xor edx, edx                    // O_RDONLY = 0
        xor ecx, ecx
        call rsys.sys_openat
        test rax, rax
        js .sf_err
        mov r12, rax                    // fd

        lea rdi, [rsp + 4096]
        call sha.sha256_init
    .sf_loop:
        mov rdi, r12
        mov rsi, rsp
        mov edx, 4096
        call rsys.sys_read
        test rax, rax
        js .sf_close_err
        jz .sf_done
        lea rdi, [rsp + 4096]
        mov rsi, rsp
        mov rdx, rax
        call sha.sha256_update
        jmp .sf_loop
    .sf_done:
        mov rdi, r12
        call rsys.sys_close
        lea rdi, [rsp + 4096]
        mov rsi, rbx
        call sha.sha256_final
        xor eax, eax
        jmp .sf_ret
    .sf_close_err:
        mov rdi, r12
        call rsys.sys_close
    .sf_err:
        mov rax, -1
    .sf_ret:
        add rsp, 4224
        pop r13
        pop r12
        pop rbx
        ret
end
end
