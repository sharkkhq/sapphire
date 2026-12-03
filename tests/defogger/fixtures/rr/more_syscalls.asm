// tests/defogger/fixtures/rr/more_syscalls.asm — Exercises dup*, getdents64, readlinkat, mremap,
// madvise, nanosleep, clock_nanosleep, poll, ppoll, epoll_*, sched_yield.
bits 64
org 0x400000

import "std/abi/elf64.asm" as elf

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

_start:
    xor r15d, r15d              // checksum accumulator

    // 1. pipe2 + dup / dup2 / dup3
    lea rdi, [pipe_fds]
    xor esi, esi
    mov eax, 293                // SYS_pipe2
    syscall
    mov edi, dword [pipe_fds]
    mov eax, 32                 // SYS_dup
    syscall
    mov r12, rax                // dup_fd
    add r15, rax

    mov edi, dword [pipe_fds]
    mov esi, 20
    mov eax, 33                 // SYS_dup2
    syscall
    add r15, rax

    mov edi, dword [pipe_fds]
    mov esi, 21
    xor edx, edx
    mov eax, 292                // SYS_dup3
    syscall
    add r15, rax

    // Write 4 bytes to pipe write-end so poll/ppoll/epoll_wait see POLLIN immediately!
    mov edi, dword [pipe_fds + 4]
    lea rsi, [msg_4]
    mov edx, 4
    mov eax, 1                  // SYS_write
    syscall

    // 2. poll & ppoll
    mov eax, dword [pipe_fds]
    mov dword [pfd_buf + 0], eax
    mov word  [pfd_buf + 4], 1  // POLLIN
    mov word  [pfd_buf + 6], 0
    lea rdi, [pfd_buf]
    mov esi, 1
    xor edx, edx                // timeout = 0
    mov eax, 7                  // SYS_poll
    syscall
    add r15, rax
    movzx eax, word [pfd_buf + 6]
    add r15, rax

    mov word [pfd_buf + 6], 0
    lea rdi, [pfd_buf]
    mov esi, 1
    lea rdx, [ts_zero]
    xor r10d, r10d
    xor r8d, r8d
    mov eax, 271                // SYS_ppoll
    syscall
    add r15, rax

    // 3. epoll_create1, epoll_ctl(ADD), epoll_wait, epoll_pwait
    xor edi, edi
    mov eax, 291                // SYS_epoll_create1
    syscall
    mov r13, rax                // epfd

    mov dword [ep_ev + 0], 1    // EPOLLIN
    mov qword [ep_ev + 4], 0x12345678
    mov rdi, r13
    mov esi, 1                  // EPOLL_CTL_ADD
    mov edx, dword [pipe_fds]
    lea r10, [ep_ev]
    mov eax, 233                // SYS_epoll_ctl
    syscall

    mov rdi, r13
    lea rsi, [ep_out]
    mov edx, 4
    xor r10d, r10d
    mov eax, 232                // SYS_epoll_wait
    syscall
    add r15, rax
    add r15, qword [ep_out + 4]

    mov rdi, r13
    lea rsi, [ep_out]
    mov edx, 4
    xor r10d, r10d
    xor r8d, r8d
    xor r9d, r9d
    mov eax, 281                // SYS_epoll_pwait
    syscall
    add r15, rax

    // 4. getdents64 on "."
    mov edi, -100
    lea rsi, [s_dot]
    mov edx, 0x10000            // O_RDONLY | O_DIRECTORY
    xor r10d, r10d
    mov eax, 257                // SYS_openat
    syscall
    mov r14, rax
    mov rdi, r14
    lea rsi, [dents_buf]
    mov edx, 1024
    mov eax, 217                // SYS_getdents64
    syscall
    add r15, rax
    mov rdi, r14
    mov eax, 3
    syscall

    // 5. readlinkat("/proc/self/exe")
    mov edi, -100
    lea rsi, [s_self_exe]
    lea rdx, [link_buf]
    mov r10d, 256
    mov eax, 267                // SYS_readlinkat
    syscall
    add r15, rax

    // 6. mmap + mremap + madvise(MADV_DONTNEED) + munmap
    xor edi, edi
    mov esi, 4096
    mov edx, 3
    mov r10d, 0x22              // MAP_PRIVATE | MAP_ANONYMOUS
    mov r8, -1
    xor r9d, r9d
    mov eax, 9                  // SYS_mmap
    syscall
    mov ecx, 0xCAFEBABE
    mov qword [rax], rcx
    mov rdi, rax
    mov esi, 4096
    mov edx, 8192
    mov r10d, 1                 // MREMAP_MAYMOVE
    xor r8d, r8d
    mov eax, 25                 // SYS_mremap
    syscall
    mov r14, rax
    add r15, qword [r14]

    mov rdi, r14
    mov esi, 8192
    mov edx, 4                  // MADV_DONTNEED
    mov eax, 28                 // SYS_madvise
    syscall
    add r15, qword [r14]        // now 0 after MADV_DONTNEED

    mov rdi, r14
    mov esi, 8192
    mov eax, 11                 // SYS_munmap
    syscall

    // 7. nanosleep + clock_nanosleep + sched_yield
    lea rdi, [ts_tiny]
    xor esi, esi
    mov eax, 35                 // SYS_nanosleep
    syscall

    mov edi, 1                  // CLOCK_MONOTONIC
    xor esi, esi
    lea rdx, [ts_tiny]
    xor r10d, r10d
    mov eax, 230                // SYS_clock_nanosleep
    syscall

    mov eax, 24                 // SYS_sched_yield
    syscall

    // Close fds & exit with checksum low 6 bits
    mov rdi, r13
    mov eax, 3
    syscall
    mov rdi, r12
    mov eax, 3
    syscall
    mov edi, 20
    mov eax, 3
    syscall
    mov edi, 21
    mov eax, 3
    syscall
    mov edi, dword [pipe_fds]
    mov eax, 3
    syscall
    mov edi, dword [pipe_fds + 4]
    mov eax, 3
    syscall

    mov rdi, r15
    and edi, 0x3f
    mov eax, 60
    syscall

s_dot:      byte ".", 0
s_self_exe: byte "/proc/self/exe", 0
msg_4:      byte "PING"

align 4096
text_end:
rw_start:
    pipe_fds:  dword 0, 0
    pfd_buf:   qword 0
    ts_zero:   qword 0, 0
    ts_tiny:   qword 0, 1000
file_end:
region bss, address=file_end
    ep_ev:     reserve u8[16], align=8
    ep_out:    reserve u8[64], align=8
    dents_buf: reserve u8[1024], align=8
    link_buf:  reserve u8[256], align=8
    bss_end:   reserve u8[1], align=1
end
