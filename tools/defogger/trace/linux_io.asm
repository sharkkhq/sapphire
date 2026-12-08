// tools/defogger/trace/linux_io.asm — Layer 2: Linux x86-64 KtrIoVtable implementation
// The ONLY file in tools/defogger/trace/ permitted to execute Linux syscalls.
// Dependencies: std/abi/linux.asm, tools/defogger/trace/io.asm
// Regions: rodata, text

import "std/abi/linux.asm" as sys
import "defogger/trace/io.asm" as io

if_arch x86
    bits 64
end

SYS_PREAD64_X64  = 17
SYS_PWRITE64_X64 = 18
SYS_FSYNC_X64    = 74
SYS_UNLINKAT_X64 = 263

struct KtrLinuxFile
    fd:        i64
    write_pos: u64
end
assert KtrLinuxFile.SIZE == 16

if_arch x86_64
    contract ktr_linux_open
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract ktr_linux_close
        inputs    rdi
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract ktr_linux_read_at
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 40
        stack_net 0
    end
    contract ktr_linux_write_append
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 48
        stack_net 0
    end
    contract ktr_linux_sync
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdi, r11, flags
        stack_max 0
        stack_net 0
    end
    contract ktr_linux_size
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r11, flags
        stack_max 0
        stack_net 0
    end
    contract ktr_linux_truncate
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdi, r11, flags
        stack_max 0
        stack_net 0
    end
    contract ktr_linux_now_ns
        inputs    none
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r11, flags
        stack_max 32
        stack_net 0
    end
    contract ktr_linux_mmap_anon
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 0
        stack_net 0
    end
    contract ktr_linux_munmap
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract ktr_linux_unlink
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r11, flags
        stack_max 0
        stack_net 0
    end
end

region rodata, align=8
ktr_linux_io_vtable:  // advise:vtable io.KtrIoVtable
    qword ktr_linux_read_at
    qword ktr_linux_write_append
    qword ktr_linux_sync
    qword ktr_linux_size
    qword ktr_linux_truncate
end

region text, align=16
if_arch x86_64
    // ktr_linux_open(rdi=path_cstr, rsi=create_trunc: 1=O_RDWR|O_CREAT|O_TRUNC, 0=O_RDWR) -> rax=fd or -errno
    ktr_linux_open:
        mov edx, sys.O_RDWR
        test rsi, rsi
        jz .lo_do
        mov edx, sys.O_RDWR | sys.O_CREAT | sys.O_TRUNC
    .lo_do:
        mov rsi, rdi
        mov rdi, sys.AT_FDCWD
        mov r10d, 0x1a4                 // 0644
        mov eax, sys.SYS_OPENAT
        syscall
        ret

    // ktr_linux_close(rdi=fd) -> rax=0 or -errno
    ktr_linux_close:
        mov eax, sys.SYS_CLOSE
        syscall
        ret

    // ktr_linux_read_at(rdi=KtrLinuxFile*, rsi=offset, rdx=buf, rcx=len) -> rax=bytes_read or -errno
    ktr_linux_read_at:
        mov r8, qword [rdi + KtrLinuxFile.fd]
        mov r9, rsi                     // cur_off
        mov r10, rdx                    // cur_buf
        mov r11, rcx                    // remaining
        xor ecx, ecx                    // total_read (saved in rdi)
        xor edi, edi
    .lr_loop:
        test r11, r11
        jz .lr_done
        push rdi
        push r8
        push r9
        push r10
        push r11
        mov rdi, r8                     // fd
        mov rsi, r10                    // buf
        mov rdx, r11                    // count
        mov r10, r9                     // offset (4th syscall arg is r10)
        mov eax, SYS_PREAD64_X64
        syscall
        pop r11
        pop r10
        pop r9
        pop r8
        pop rdi
        cmp rax, -sys.EINTR
        je .lr_loop
        test rax, rax
        js .lr_err
        jz .lr_done                     // EOF
        add rdi, rax
        add r10, rax
        add r9, rax
        sub r11, rax
        jmp .lr_loop
    .lr_done:
        mov rax, rdi
        ret
    .lr_err:
        ret

    // ktr_linux_write_append(rdi=KtrLinuxFile*, rsi=buf, rdx=len) -> rax=bytes_written or -errno
    ktr_linux_write_append:
        push rbx
        mov rbx, rdi                    // KtrLinuxFile*
        mov r8, qword [rbx + KtrLinuxFile.fd]
        mov r9, qword [rbx + KtrLinuxFile.write_pos]
        mov r10, rsi                    // cur_buf
        mov r11, rdx                    // remaining
        xor edi, edi                    // total_written
    .lw_loop:
        test r11, r11
        jz .lw_done
        push rdi
        push r8
        push r9
        push r10
        push r11
        mov rdi, r8                     // fd
        mov rsi, r10                    // buf
        mov rdx, r11                    // count
        mov r10, r9                     // offset
        mov eax, SYS_PWRITE64_X64
        syscall
        pop r11
        pop r10
        pop r9
        pop r8
        pop rdi
        cmp rax, -sys.EINTR
        je .lw_loop
        test rax, rax
        js .lw_err
        add rdi, rax
        add r10, rax
        add r9, rax
        sub r11, rax
        jmp .lw_loop
    .lw_done:
        mov qword [rbx + KtrLinuxFile.write_pos], r9
        mov rax, rdi
        pop rbx
        ret
    .lw_err:
        pop rbx
        ret

    // ktr_linux_sync(rdi=KtrLinuxFile*) -> rax=0 or -errno
    ktr_linux_sync:
        mov rdi, qword [rdi + KtrLinuxFile.fd]
        mov eax, SYS_FSYNC_X64
        syscall
        ret

    // ktr_linux_size(rdi=KtrLinuxFile*) -> rax=file_size or -errno
    ktr_linux_size:
        mov rdi, qword [rdi + KtrLinuxFile.fd]
        xor esi, esi
        mov edx, sys.SEEK_END
        mov eax, sys.SYS_LSEEK
        syscall
        ret

    // ktr_linux_truncate(rdi=KtrLinuxFile*, rsi=new_size) -> rax=0 or -errno
    ktr_linux_truncate:
        mov rdi, qword [rdi + KtrLinuxFile.fd]
        mov eax, sys.SYS_FTRUNCATE
        syscall
        ret

    // ktr_linux_now_ns() -> rax=CLOCK_MONOTONIC nanoseconds
    ktr_linux_now_ns:
        sub rsp, 24
        mov edi, sys.CLOCK_MONOTONIC
        mov rsi, rsp
        mov eax, sys.SYS_CLOCK_GETTIME
        syscall
        mov rax, qword [rsp + 0]        // tv_sec
        imul rax, rax, 1000000000
        add rax, qword [rsp + 8]        // tv_nsec
        add rsp, 24
        ret

    // ktr_linux_mmap_anon(rdi=len) -> rax=ptr or -errno
    ktr_linux_mmap_anon:
        mov rsi, rdi
        xor edi, edi
        mov edx, sys.PROT_READ | sys.PROT_WRITE
        mov r10d, sys.MAP_PRIVATE | sys.MAP_ANONYMOUS
        mov r8, -1
        xor r9d, r9d
        mov eax, sys.SYS_MMAP
        syscall
        ret

    // ktr_linux_munmap(rdi=ptr, rsi=len) -> rax=0 or -errno
    ktr_linux_munmap:
        mov eax, sys.SYS_MUNMAP
        syscall
        ret

    // ktr_linux_unlink(rdi=path_cstr) -> rax=0 or -errno
    ktr_linux_unlink:
        mov rsi, rdi
        mov rdi, sys.AT_FDCWD
        xor edx, edx
        mov eax, SYS_UNLINKAT_X64
        syscall
        ret
end
end
