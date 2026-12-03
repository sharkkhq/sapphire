// tests/defogger/fixtures/rr/fileio.asm — File I/O + mmap/munmap + fstat + lseek fixture
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys

bits 64
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

s_path: byte "/etc/hostname", 0

_start:
    // mmap 4096 anonymous private bytes
    xor edi, edi
    mov esi, 4096
    mov edx, sys.PROT_READ | sys.PROT_WRITE
    mov r10d, sys.MAP_PRIVATE | sys.MAP_ANONYMOUS
    mov r8, -1
    xor r9d, r9d
    mov eax, sys.SYS_MMAP
    syscall
    mov r12, rax                    // mapped buffer

    // openat(AT_FDCWD, argv[1] or /etc/hostname, O_RDONLY, 0)
    mov rcx, qword [rsp]            // argc
    lea rsi, [rel s_path]
    cmp rcx, 2
    jb .do_open
    mov rsi, qword [rsp + 16]       // argv[1]
.do_open:
    mov rdi, sys.AT_FDCWD
    xor edx, edx                    // O_RDONLY
    xor r10d, r10d
    mov eax, sys.SYS_OPENAT
    syscall
    test rax, rax
    js .fail
    mov r13, rax                    // fd

    // fstat(fd, r12 + 2048)
    mov rdi, r13
    lea rsi, [r12 + 2048]
    mov eax, 5                      // SYS_FSTAT
    syscall
    test rax, rax
    js .fail

    // read(fd, r12, 1024)
    mov rdi, r13
    mov rsi, r12
    mov edx, 1024
    mov eax, sys.SYS_READ
    syscall
    test rax, rax
    js .fail
    mov r14, rax                    // nread

    // lseek(fd, 0, SEEK_SET)
    mov rdi, r13
    xor esi, esi
    xor edx, edx
    mov eax, sys.SYS_LSEEK
    syscall

    // close(fd)
    mov rdi, r13
    mov eax, sys.SYS_CLOSE
    syscall

    // Checksum bytes read + stat st_size
    xor rbx, rbx
    xor ecx, ecx
.sum:
    cmp rcx, r14
    jae .sum_done
    movzx eax, byte [r12 + rcx]
    add rbx, rax
    inc rcx
    jmp .sum
.sum_done:
    add rbx, qword [r12 + 2048 + 48] // st_size at offset 48 in struct stat

    // write(stdout, r12, min(nread, 16))
    mov rdx, r14
    cmp rdx, 16
    jbe .do_wr
    mov edx, 16
.do_wr:
    mov edi, sys.STDOUT
    mov rsi, r12
    mov eax, sys.SYS_WRITE
    syscall

    // munmap(r12, 4096)
    mov rdi, r12
    mov esi, 4096
    mov eax, sys.SYS_MUNMAP
    syscall

    mov rdi, rbx
    and edi, 0x3f
    mov eax, sys.SYS_EXIT_GROUP
    syscall

.fail:
    mov edi, 99
    mov eax, sys.SYS_EXIT_GROUP
    syscall

text_end:
align 4096
rw_start:
file_end:
mem_end:
