// std/os/darwin_fs.asm — Layer 2: macOS ARM64 File & Directory I/O (raw XNU syscalls)
// Target: `darwin_a64` (Apple Silicon ARM64).
// Dependencies: Layer 0 (std/abi/darwin.asm).
// Zero libc, zero hidden globals, 0 bytes emitted on import, 100% contract-verified.
//
// Mirrors std/os/linux_fs.asm core surface with normalized `-errno` returns:
//   pread64 / pwrite64 / lseek / ftruncate / fsync / stat64 / fstat64 /
//   file_size / mkdir / rmdir / unlink / rename / getdirentries64

import "../abi/darwin.asm" as dar

if_abi darwin_a64

contract pread64
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x16, flags
    stack_max 0
    stack_net 0
end

contract pwrite64
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x16, flags
    stack_max 0
    stack_net 0
end

contract lseek
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x16, flags
    stack_max 0
    stack_net 0
end

contract ftruncate
    inputs    x0, x1
    outputs   x0
    clobbers  x16, flags
    stack_max 0
    stack_net 0
end

contract fsync
    inputs    x0
    outputs   x0
    clobbers  x16, flags
    stack_max 0
    stack_net 0
end

contract stat64
    inputs    x0, x1
    outputs   x0
    clobbers  x16, flags
    stack_max 0
    stack_net 0
end

contract fstat64
    inputs    x0, x1
    outputs   x0
    clobbers  x16, flags
    stack_max 0
    stack_net 0
end

contract file_size
    inputs    x0
    outputs   x0
    clobbers  x1, x16, flags
    stack_max 160
    stack_net 0
end

contract mkdir
    inputs    x0, x1
    outputs   x0
    clobbers  x16, flags
    stack_max 0
    stack_net 0
end

contract rmdir
    inputs    x0
    outputs   x0
    clobbers  x16, flags
    stack_max 0
    stack_net 0
end

contract unlink
    inputs    x0
    outputs   x0
    clobbers  x16, flags
    stack_max 0
    stack_net 0
end

contract rename
    inputs    x0, x1
    outputs   x0
    clobbers  x16, flags
    stack_max 0
    stack_net 0
end

contract getdirentries64
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x16, flags
    stack_max 0
    stack_net 0
end

region text, align=16

// pread64(x0=fd, x1=dst, x2=len, x3=offset) -> x0=bytes or -errno
align 4
pread64:
    mov x16, dar.SYS_PREAD
    svc 0x80
    b.cs .err
    ret
.err:
    neg x0, x0
    ret

// pwrite64(x0=fd, x1=src, x2=len, x3=offset) -> x0=bytes or -errno
align 4
pwrite64:
    mov x16, dar.SYS_PWRITE
    svc 0x80
    b.cs .err
    ret
.err:
    neg x0, x0
    ret

// lseek(x0=fd, x1=off, x2=whence) -> x0=new_off or -errno
align 4
lseek:
    mov x16, dar.SYS_LSEEK
    svc 0x80
    b.cs .err
    ret
.err:
    neg x0, x0
    ret

// ftruncate(x0=fd, x1=length) -> x0=0 or -errno
align 4
ftruncate:
    mov x16, dar.SYS_FTRUNCATE
    svc 0x80
    b.cs .err
    ret
.err:
    neg x0, x0
    ret

// fsync(x0=fd) -> x0=0 or -errno
align 4
fsync:
    mov x16, dar.SYS_FSYNC
    svc 0x80
    b.cs .err
    ret
.err:
    neg x0, x0
    ret

// stat64(x0=path_cstr, x1=buf_144B) -> x0=0 or -errno
align 4
stat64:
    mov x16, dar.SYS_STAT64
    svc 0x80
    b.cs .err
    ret
.err:
    neg x0, x0
    ret

// fstat64(x0=fd, x1=buf_144B) -> x0=0 or -errno
align 4
fstat64:
    mov x16, dar.SYS_FSTAT64
    svc 0x80
    b.cs .err
    ret
.err:
    neg x0, x0
    ret

// file_size(x0=path_cstr) -> x0=size_bytes or -errno
align 4
file_size:
    frame locals(st: u8[144]), align 16
        add x1, sp, frame.st
        mov x16, dar.SYS_STAT64
        svc 0x80
        b.cs .fsz_err
        ldr x0, [sp, frame.st + dar.STAT64_OFF_SIZE]
        b .fsz_done
    .fsz_err:
        neg x0, x0
    .fsz_done:
    end
    ret

// mkdir(x0=path_cstr, x1=mode) -> x0=0 or -errno
align 4
mkdir:
    mov x16, dar.SYS_MKDIR
    svc 0x80
    b.cs .err
    ret
.err:
    neg x0, x0
    ret

// rmdir(x0=path_cstr) -> x0=0 or -errno
align 4
rmdir:
    mov x16, dar.SYS_RMDIR
    svc 0x80
    b.cs .err
    ret
.err:
    neg x0, x0
    ret

// unlink(x0=path_cstr) -> x0=0 or -errno
align 4
unlink:
    mov x16, dar.SYS_UNLINK
    svc 0x80
    b.cs .err
    ret
.err:
    neg x0, x0
    ret

// rename(x0=old_path, x1=new_path) -> x0=0 or -errno
align 4
rename:
    mov x16, dar.SYS_RENAME
    svc 0x80
    b.cs .err
    ret
.err:
    neg x0, x0
    ret

// getdirentries64(x0=dir_fd, x1=buf, x2=buf_size, x3=pos_u64_ptr) -> x0=bytes_read (0=EOF) or -errno
align 4
getdirentries64:
    mov x16, dar.SYS_GETDIRENTRIES64
    svc 0x80
    b.cs .err
    ret
.err:
    neg x0, x0
    ret

end

end
