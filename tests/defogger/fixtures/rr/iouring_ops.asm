// tests/defogger/fixtures/rr/iouring_ops.asm — io_uring openat, write, read, close, timeout ops
bits 64
org 0x400000

import "std/abi/elf64.asm" as elf

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=file_end - rw_start)

// Helper macro-like local routine: submit 1 SQE and wait for 1 CQE via io_uring_enter
// Expects r12=ring_fd, r13=sq_ring, r14=cq_ring, r15=sqes; SQE already filled at sqes[0].
// Returns eax = cqe.res (signed), rdx = cqe.user_data
submit_one:
    // sq_array[sq_tail & sq_mask] = 0
    mov eax, dword [params + 44]    // sq_off.tail
    mov ecx, dword [r13 + rax]      // sq_tail
    mov edx, dword [params + 0]     // sq_entries
    dec edx                         // sq_mask
    mov r8d, ecx
    and r8d, edx
    mov r9d, dword [params + 64]    // sq_off.array
    add r9, r13
    mov dword [r9 + r8 * 4], 0
    inc ecx
    mov dword [r13 + rax], ecx      // sq_tail++

    // io_uring_enter(ring_fd, to_submit=1, min_complete=1, flags=IORING_ENTER_GETEVENTS(1), NULL, 0)
    mov rdi, r12
    mov esi, 1
    mov edx, 1
    mov r10d, 1                     // IORING_ENTER_GETEVENTS
    xor r8d, r8d
    xor r9d, r9d
    mov eax, 426                    // SYS_io_uring_enter
    syscall
    cmp rax, 1
    jne .so_fail

    // Pop 1 CQE from cq_ring
    mov eax, dword [params + 80]    // cq_off.head
    mov ecx, dword [r14 + rax]      // cq_head
    mov edx, dword [params + 4]     // cq_entries
    dec edx                         // cq_mask
    mov r8d, ecx
    and r8d, edx
    shl r8, 4                       // * 16
    mov r9d, dword [params + 100]   // cq_off.cqes
    add r9, r8
    mov rdx, qword [r14 + r9 + 0]   // cqe.user_data
    movsxd r10, dword [r14 + r9 + 8]// cqe.res
    inc ecx
    mov dword [r14 + rax], ecx      // cq_head++
    mov rax, r10
    ret
.so_fail:
    mov rax, -999
    ret

zero_sqe0:
    xor eax, eax
    mov qword [r15 + 0], rax
    mov qword [r15 + 8], rax
    mov qword [r15 + 16], rax
    mov qword [r15 + 24], rax
    mov qword [r15 + 32], rax
    mov qword [r15 + 40], rax
    mov qword [r15 + 48], rax
    mov qword [r15 + 56], rax
    ret

_start:
    // argv[1] = path to scratch file for openat/write/read/close
    mov rax, qword [rsp]
    cmp rax, 2
    jb .fail
    mov rbp, qword [rsp + 16]       // file_path

    // io_uring_setup(8, &params)
    mov edi, 8
    lea rsi, [params]
    mov eax, 425                    // SYS_io_uring_setup
    syscall
    test rax, rax
    js .fail
    mov r12, rax                    // ring_fd

    // mmap SQ ring (off = 0)
    xor edi, edi
    mov esi, 4096
    mov edx, 3
    mov r10d, 1                     // MAP_SHARED
    mov r8, r12
    xor r9d, r9d
    mov eax, 9
    syscall
    test rax, rax
    js .fail
    mov r13, rax                    // sq_ring

    // mmap CQ ring (off = 0x8000000)
    xor edi, edi
    mov esi, 4096
    mov edx, 3
    mov r10d, 1
    mov r8, r12
    mov r9d, 0x08000000
    mov eax, 9
    syscall
    test rax, rax
    js .fail
    mov r14, rax                    // cq_ring

    // mmap SQEs (off = 0x10000000)
    xor edi, edi
    mov esi, 4096
    mov edx, 3
    mov r10d, 1
    mov r8, r12
    mov r9d, 0x10000000
    mov eax, 9
    syscall
    test rax, rax
    js .fail
    mov r15, rax                    // sqes

    // Op 1: IORING_OP_OPENAT (18): AT_FDCWD (-100), path=rbp, flags=O_RDWR|O_CREAT|O_TRUNC(0x242), mode=0644(0x1a4)
    call zero_sqe0
    mov byte  [r15 + 0], 18         // IORING_OP_OPENAT
    mov dword [r15 + 4], -100       // AT_FDCWD
    mov qword [r15 + 16], rbp       // addr = path
    mov dword [r15 + 24], 0x1a4     // len = mode (0644)
    mov dword [r15 + 28], 0x242     // open_flags = O_RDWR|O_CREAT|O_TRUNC
    mov qword [r15 + 32], 101       // user_data = 101
    call submit_one
    test rax, rax
    js .fail
    cmp rdx, 101
    jne .fail
    mov ebx, eax                    // opened file_fd

    // Op 2: IORING_OP_WRITE (23): write 16 bytes at offset 0
    call zero_sqe0
    mov byte  [r15 + 0], 23         // IORING_OP_WRITE
    mov dword [r15 + 4], ebx
    mov qword [r15 + 8], 0          // off = 0
    lea rax, [wmsg]
    mov qword [r15 + 16], rax
    mov dword [r15 + 24], 16
    mov qword [r15 + 32], 102
    call submit_one
    cmp rax, 16
    jne .fail

    // Op 3: IORING_OP_READ (22): read 16 bytes at offset 0 into rbuf
    call zero_sqe0
    mov byte  [r15 + 0], 22         // IORING_OP_READ
    mov dword [r15 + 4], ebx
    mov qword [r15 + 8], 0          // off = 0
    lea rax, [rbuf]
    mov qword [r15 + 16], rax
    mov dword [r15 + 24], 16
    mov qword [r15 + 32], 103
    call submit_one
    cmp rax, 16
    jne .fail

    // Op 4: IORING_OP_CLOSE (19)
    call zero_sqe0
    mov byte  [r15 + 0], 19         // IORING_OP_CLOSE
    mov dword [r15 + 4], ebx
    mov qword [r15 + 32], 104
    call submit_one
    test rax, rax
    jnz .fail

    // Op 5: IORING_OP_TIMEOUT (11): 100 us relative timeout -> completes with -ETIME (-62)
    mov qword [ts + 0], 0
    mov qword [ts + 8], 100000      // 100 us
    call zero_sqe0
    mov byte  [r15 + 0], 11         // IORING_OP_TIMEOUT
    mov dword [r15 + 4], -1
    mov qword [r15 + 8], 0          // count = 0
    lea rax, [ts]
    mov qword [r15 + 16], rax       // addr = &ts
    mov dword [r15 + 24], 1         // len = 1
    mov qword [r15 + 32], 105
    call submit_one
    cmp rax, -62                    // -ETIME
    jne .fail

    // close(ring_fd)
    mov rdi, r12
    mov eax, 3
    syscall

    // Checksum rbuf[0..16)
    lea r8, [rbuf]
    xor ecx, ecx
    xor edi, edi
.sum:
    movzx eax, byte [r8 + rcx]
    add edi, eax
    inc ecx
    cmp ecx, 16
    jb .sum
    and edi, 0x3f
    mov eax, 231
    syscall

.fail:
    mov edi, 93
    mov eax, 231
    syscall

wmsg: byte "iouring-kdb-ok!!"

align 4096
text_end:
rw_start:
    params: qword 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    ts:     qword 0, 0
    rbuf:   qword 0, 0
file_end:
