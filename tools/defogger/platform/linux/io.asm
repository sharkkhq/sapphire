// tools/defogger/platform/linux/io.asm — Linux x86-64 stdout/stderr formatting & file I/O helpers
// Dependencies: std/abi/linux.asm, std/os/linux.asm, std/str.asm, std/fmt.asm
// Regions: text

import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/str.asm" as str
import "std/fmt.asm" as fmt
import "std/crypto/sha256.asm" as sha

if_arch x86
    bits 64
end

if_arch x86_64
    contract write_str
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 8
        stack_net 0
    end
    contract write_cstr
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 24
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
        stack_max 40
        stack_net 0
    end
    contract write_hex32
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 40
        stack_net 0
    end
    contract write_hex32x
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 40
        stack_net 0
    end
    contract write_hex8
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 24
        stack_net 0
    end
    contract write_dec64
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 104
        stack_net 0
    end
    contract write_i64
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 120
        stack_net 0
    end
    contract read_file
        inputs    rdi, rsi, rdx
        outputs   rax, rdx
        clobbers  rcx, rsi, rdi, r8..r11, flags
        stack_max 48
        stack_net 0
    end
    contract dump_proc_maps
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1176
        stack_net 0
    end
    contract sha256_file
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4800
        stack_net 0
    end
    contract compute_load_bias
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4352
        stack_net 0
    end
end

region text
if_arch x86_64
    // write_str(ptr=rdi, len=rsi) -> writes to STDOUT
    write_str:
        mov rdx, rsi
        mov rsi, rdi
        mov edi, sys.STDOUT
        call linux.write_all
        ret

    // write_cstr(cstr=rdi) -> writes NUL-terminated string to STDOUT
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

    // write_nl() -> writes '\n' to STDOUT
    write_nl:
        sub rsp, 16
        mov byte [rsp], 10
        mov edi, sys.STDOUT
        mov rsi, rsp
        mov edx, 1
        call linux.write_all
        add rsp, 16
        ret

    // write_hex64(val=rdi) -> writes "0x" + 16 lowercase hex digits
    write_hex64:
        sub rsp, 32
        mov byte [rsp], '0'
        mov byte [rsp + 1], 'x'
        mov ecx, 16
        mov rax, rdi
    .lp:
        mov rdx, rax
        and edx, 0xf
        cmp edx, 10
        jb .dig
        add edx, 'a' - 10
        jmp .st
    .dig:
        add edx, '0'
    .st:
        mov byte [rsp + rcx + 1], dl
        shr rax, 4
        dec rcx
        jnz .lp
        mov edi, sys.STDOUT
        mov rsi, rsp
        mov edx, 18
        call linux.write_all
        add rsp, 32
        ret

    // write_hex32(val=rdi) -> writes 8 lowercase hex digits (no 0x prefix)
    write_hex32:
        sub rsp, 32
        mov ecx, 8
        mov eax, edi
    .lp:
        mov edx, eax
        and edx, 0xf
        cmp edx, 10
        jb .dig
        add edx, 'a' - 10
        jmp .st
    .dig:
        add edx, '0'
    .st:
        mov byte [rsp + rcx - 1], dl
        shr eax, 4
        dec rcx
        jnz .lp
        mov edi, sys.STDOUT
        mov rsi, rsp
        mov edx, 8
        call linux.write_all
        add rsp, 32
        ret

    // write_hex32x(val=rdi) -> writes "0x" + 8 lowercase hex digits
    write_hex32x:
        sub rsp, 16
        mov eax, edi
        mov byte [rsp], '0'
        mov byte [rsp + 1], 'x'
        mov ecx, 8
    .lp:
        mov edx, eax
        and edx, 0xf
        cmp edx, 10
        jb .dig
        add edx, 'a' - 10
        jmp .st
    .dig:
        add edx, '0'
    .st:
        mov byte [rsp + 1 + rcx], dl
        shr eax, 4
        dec ecx
        jnz .lp
        mov edi, sys.STDOUT
        mov rsi, rsp
        mov edx, 10
        call linux.write_all
        add rsp, 16
        ret

    // write_hex8(val=rdi) -> writes 2 lowercase hex digits (no 0x prefix)
    write_hex8:
        sub rsp, 16
        mov eax, edi
        shr eax, 4
        and eax, 0xf
        cmp eax, 10
        jb .d0
        add eax, 'a' - 10
        jmp .s0
    .d0:
        add eax, '0'
    .s0:
        mov byte [rsp], al
        mov eax, edi
        and eax, 0xf
        cmp eax, 10
        jb .d1
        add eax, 'a' - 10
        jmp .s1
    .d1:
        add eax, '0'
    .s1:
        mov byte [rsp + 1], al
        mov edi, sys.STDOUT
        mov rsi, rsp
        mov edx, 2
        call linux.write_all
        add rsp, 16
        ret

    // write_dec64(val=rdi) -> writes unsigned decimal to STDOUT
    write_dec64:
        sub rsp, 32
        mov rdx, rdi
        mov rdi, rsp
        mov esi, 32
        call fmt.u64_dec
        test rdx, rdx
        jz .done
        mov rdx, rax
        mov rsi, rsp
        mov edi, sys.STDOUT
        call linux.write_all
    .done:
        add rsp, 32
        ret

    // write_i64(val=rdi) -> writes signed decimal to STDOUT
    write_i64:
        sub rsp, 32
        mov rdx, rdi
        mov rdi, rsp
        mov esi, 32
        call fmt.i64_dec
        test rdx, rdx
        jz .done
        mov rdx, rax
        mov rsi, rsp
        mov edi, sys.STDOUT
        call linux.write_all
    .done:
        add rsp, 32
        ret

    // read_file(path=rdi, buf=rsi, cap=rdx) -> (rax=bytes_read, rdx=ok)
    read_file:
        push rbx
        push r12
        push r13
        push r14
        mov r12, rsi            // buf
        mov r13, rdx            // cap
        xor r14d, r14d          // total read
        // openat(AT_FDCWD, path, O_RDONLY, 0)
        mov rsi, rdi
        mov rdi, sys.AT_FDCWD
        xor edx, edx
        xor ecx, ecx
        call linux.openat
        test rax, rax
        js .fail
        mov rbx, rax            // fd
    .rd_lp:
        mov rdx, r13
        sub rdx, r14
        jbe .done_close
        mov rdi, rbx
        lea rsi, [r12 + r14]
        call linux.read
        test rax, rax
        js .err_close
        jz .done_close
        add r14, rax
        jmp .rd_lp
    .done_close:
        mov rdi, rbx
        call linux.close
        mov rax, r14
        mov edx, 1
        pop r14
        pop r13
        pop r12
        pop rbx
        ret
    .err_close:
        mov rdi, rbx
        call linux.close
    .fail:
        xor eax, eax
        xor edx, edx
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // dump_proc_maps(pid=rdi) -> rax=0 on success, <0 on error
    // Builds "/proc/<pid>/maps" on stack and streams to STDOUT
    dump_proc_maps:
        push rbx
        push r12
        sub rsp, 1088           // [rsp..rsp+63]=path, [rsp+64..rsp+1087]=1024B read buf
        // Write "/proc/"
        mov byte [rsp + 0], '/'
        mov byte [rsp + 1], 'p'
        mov byte [rsp + 2], 'r'
        mov byte [rsp + 3], 'o'
        mov byte [rsp + 4], 'c'
        mov byte [rsp + 5], '/'
        // Format pid at rsp+6
        mov rdx, rdi
        lea rdi, [rsp + 6]
        mov esi, 24
        call fmt.u64_dec
        test rdx, rdx
        jz .fail_inval
        lea r8, [rsp + 6 + rax]
        mov byte [r8 + 0], '/'
        mov byte [r8 + 1], 'm'
        mov byte [r8 + 2], 'a'
        mov byte [r8 + 3], 'p'
        mov byte [r8 + 4], 's'
        mov byte [r8 + 5], 0
        // openat(AT_FDCWD, path, O_RDONLY, 0)
        mov rdi, sys.AT_FDCWD
        mov rsi, rsp
        xor edx, edx
        xor ecx, ecx
        call linux.openat
        test rax, rax
        js .ret_err
        mov rbx, rax            // fd
    .lp:
        mov rdi, rbx
        lea rsi, [rsp + 64]
        mov edx, 1024
        call linux.read
        test rax, rax
        js .err_close
        jz .ok_close
        mov rdx, rax
        lea rsi, [rsp + 64]
        mov edi, sys.STDOUT
        call linux.write_all
        jmp .lp
    .ok_close:
        mov rdi, rbx
        call linux.close
        xor eax, eax
        jmp .out
    .err_close:
        mov r12, rax
        mov rdi, rbx
        call linux.close
        mov rax, r12
        jmp .out
    .fail_inval:
        mov rax, -sys.EINVAL
    .ret_err:
    .out:
        add rsp, 1088
        pop r12
        pop rbx
        ret

    // sha256_file(path=rdi, out_digest32=rsi) -> rax=1 on success, 0 on error
    sha256_file:
        push rbx
        push r12
        sub rsp, 4240           // [rsp+0..111]=Sha256Ctx(112B), [rsp+128..4223]=4096B chunk buf
        mov r12, rsi            // out_digest32
        // openat(AT_FDCWD, path, O_RDONLY, 0)
        mov rsi, rdi
        mov rdi, sys.AT_FDCWD
        xor edx, edx
        xor ecx, ecx
        call linux.openat
        test rax, rax
        js .sf_fail
        mov rbx, rax            // fd

        mov rdi, rsp
        call sha.init
    .sf_lp:
        mov rdi, rbx
        lea rsi, [rsp + 128]
        mov edx, 4096
        call linux.read
        test rax, rax
        js .sf_err_close
        jz .sf_fin
        mov rdi, rsp
        lea rsi, [rsp + 128]
        mov rdx, rax
        call sha.update
        jmp .sf_lp
    .sf_fin:
        mov rdi, rbx
        call linux.close
        mov rdi, rsp
        mov rsi, r12
        call sha.finish
        mov eax, 1
        jmp .sf_out
    .sf_err_close:
        mov rdi, rbx
        call linux.close
    .sf_fail:
        xor eax, eax
    .sf_out:
        add rsp, 4240
        pop r12
        pop rbx
        ret

    // compute_load_bias(pid=rdi, image_org=rsi) -> rax=load_bias (0 if unknown/error)
    // Reads /proc/<pid>/maps, finds first file-backed mapping with offset 00000000,
    // returns map_start - image_org.
    compute_load_bias:
        push rbx
        push r12
        push r13
        push r14
        sub rsp, 4192           // [rsp+0..63]=path, [rsp+64..4159]=4096B maps buf
        mov r12, rsi            // image_org

        // Build "/proc/<pid>/maps"
        mov byte [rsp + 0], '/'
        mov byte [rsp + 1], 'p'
        mov byte [rsp + 2], 'r'
        mov byte [rsp + 3], 'o'
        mov byte [rsp + 4], 'c'
        mov byte [rsp + 5], '/'
        mov rdx, rdi
        lea rdi, [rsp + 6]
        mov esi, 24
        call fmt.u64_dec
        test rdx, rdx
        jz .clb_zero
        lea r8, [rsp + 6 + rax]
        mov byte [r8 + 0], '/'
        mov byte [r8 + 1], 'm'
        mov byte [r8 + 2], 'a'
        mov byte [r8 + 3], 'p'
        mov byte [r8 + 4], 's'
        mov byte [r8 + 5], 0

        mov rdi, sys.AT_FDCWD
        mov rsi, rsp
        xor edx, edx
        xor ecx, ecx
        call linux.openat
        test rax, rax
        js .clb_zero
        mov rbx, rax
        mov rdi, rbx
        lea rsi, [rsp + 64]
        mov edx, 4095
        call linux.read
        mov r13, rax
        mov rdi, rbx
        call linux.close
        test r13, r13
        jle .clb_zero

        lea r14, [rsp + 64]     // cur
        lea rbx, [r14 + r13]    // end
    .clb_line:
        cmp r14, rbx
        jae .clb_zero
        // Find end of line
        mov r8, r14
    .clb_eol:
        cmp r8, rbx
        jae .clb_chk
        cmp byte [r8], 10
        je .clb_chk
        inc r8
        jmp .clb_eol
    .clb_chk:
        // Parse start hex address from r14 until '-'
        mov r9, r14
        xor eax, eax
        xor ecx, ecx
    .clb_hex:
        cmp r9, r8
        jae .clb_next
        movzx edx, byte [r9]
        cmp dl, '-'
        je .clb_hex_done
        cmp dl, '0'
        jb .clb_next
        cmp dl, '9'
        jbe .clb_hd
        cmp dl, 'a'
        jb .clb_hu
        cmp dl, 'f'
        jbe .clb_hl
        jmp .clb_next
    .clb_hu:
        cmp dl, 'A'
        jb .clb_next
        cmp dl, 'F'
        ja .clb_next
        sub dl, 'A' - 10
        jmp .clb_ha
    .clb_hl:
        sub dl, 'a' - 10
        jmp .clb_ha
    .clb_hd:
        sub dl, '0'
    .clb_ha:
        shl rax, 4
        or rax, rdx
        inc r9
        inc ecx
        jmp .clb_hex
    .clb_hex_done:
        test ecx, ecx
        jz .clb_next
        // Advance past field 1 (range), field 2 (perms), to field 3 (offset)
        // Skip to first space
    .clb_s1:
        cmp r9, r8
        jae .clb_next
        cmp byte [r9], ' '
        je .clb_s1d
        inc r9
        jmp .clb_s1
    .clb_s1d:
        inc r9                  // start of perms
    .clb_s2:
        cmp r9, r8
        jae .clb_next
        cmp byte [r9], ' '
        je .clb_s2d
        inc r9
        jmp .clb_s2
    .clb_s2d:
        inc r9                  // start of file offset
        // Check if offset is all '0's until space
        xor r10d, r10d
    .clb_off:
        cmp r9, r8
        jae .clb_next
        movzx edx, byte [r9]
        cmp dl, ' '
        je .clb_off_done
        cmp dl, '0'
        jne .clb_next
        inc r9
        inc r10d
        jmp .clb_off
    .clb_off_done:
        test r10d, r10d
        jz .clb_next
        // Check that line contains a '/' (file-backed executable mapping)
    .clb_slash:
        cmp r9, r8
        jae .clb_next
        cmp byte [r9], '/'
        je .clb_found
        inc r9
        jmp .clb_slash
    .clb_found:
        // rax = map_start; return map_start - image_org
        sub rax, r12
        jmp .clb_out
    .clb_next:
        mov r14, r8
        cmp r14, rbx
        jae .clb_zero
        inc r14
        jmp .clb_line
    .clb_zero:
        xor eax, eax
    .clb_out:
        add rsp, 4192
        pop r14
        pop r13
        pop r12
        pop rbx
        ret
end
end
