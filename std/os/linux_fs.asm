// std/os/linux_fs.asm — Layer 2: Portable Dual-Arch Linux File & Directory I/O
// Dependencies: Layer 0 (std/abi/linux.asm)
// Regions: text (0 bytes emitted on import)

import "../abi/linux.asm" as sys

if_arch x86
    bits 64
end

// ---- Linux struct linux_dirent64 header (19 bytes; d_name follows at offset 19) ----
// Layout is identical on x86-64 and AArch64.
struct LinuxDirent64
    d_ino:    u64               // +0
    d_off:    i64               // +8
    d_reclen: u16               // +16
    d_type:   u8                // +18
end
assert LinuxDirent64.d_ino == 0
assert LinuxDirent64.d_off == 8
assert LinuxDirent64.d_reclen == 16
assert LinuxDirent64.d_type == 18
assert LinuxDirent64.SIZE == 19

// ---- Routine Contracts ----

// hydro: function pread64(fd: i32, dst: *u8, len: usize, off: i64): isize
contract pread64
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.t0, abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function pwrite64(fd: i32, src: *const u8, len: usize, off: i64): isize
contract pwrite64
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.t0, abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function lseek(fd: i32, off: i64, whence: i32): i64
contract lseek
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function fsync(fd: i32): i32
contract fsync
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function fdatasync(fd: i32): i32
contract fdatasync
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function getdents64(fd: i32, buf: *u8, len: usize): isize
contract getdents64
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function mkdirat(dirfd: i32, path: *const u8, mode: u32): i32
contract mkdirat
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function unlinkat(dirfd: i32, path: *const u8, flags: i32): i32
contract unlinkat
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function renameat2(olddirfd: i32, oldpath: *const u8, newdirfd: i32, newpath: *const u8, flags: u32): i32
contract renameat2
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.t0, abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function getcwd(buf: *u8, size: usize): isize
contract getcwd
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function chdir(path: *const u8): i32
contract chdir
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function pipe2(fds: *i32, flags: i32): i32
contract pipe2
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function readlinkat(dirfd: i32, path: *const u8, buf: *u8, bufsiz: usize): isize
contract readlinkat
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.t0, abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function openat2(dirfd: i32, path: *const u8, how: *const OpenHow, size: usize): i32
contract openat2
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.t0, abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function flock(fd: i32, op: i32): i32
contract flock
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function auxv_get(envp: **const u8, tag: u64): (u64, u64)
contract auxv_get
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.t0, flags
    stack_max 0
    stack_net 0
end

// hydro: function file_exists(path: *const u8): u64
contract file_exists
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function read_file_buf(path: *const u8, dst: *u8, cap: usize): isize
contract read_file_buf
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.syscall_clobbers, flags
    stack_max 64
    stack_net 0
end

// hydro: function write_file_all(path: *const u8, src: *const u8, len: usize): isize
contract write_file_all
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.syscall_clobbers, flags
    stack_max 64
    stack_net 0
end

region text

align 4
// pread64(arg0=fd, arg1=dst, arg2=len, arg3=off) -> ret0=bytes read or -errno
pread64:
    do
        if_arch x86
            mov r10, rcx
            sys_trap sys.SYS_PREAD64
        elseif_arch aarch64
            sys_trap sys.SYS_PREAD64
        end
        ret
    end

// pwrite64(arg0=fd, arg1=src, arg2=len, arg3=off) -> ret0=bytes written or -errno
pwrite64:
    do
        if_arch x86
            mov r10, rcx
            sys_trap sys.SYS_PWRITE64
        elseif_arch aarch64
            sys_trap sys.SYS_PWRITE64
        end
        ret
    end

// lseek(arg0=fd, arg1=off, arg2=whence) -> ret0=new offset or -errno
lseek:
    do
        if_arch x86
            sys_trap sys.SYS_LSEEK
        elseif_arch aarch64
            sys_trap sys.SYS_LSEEK
        end
        ret
    end

// fsync(arg0=fd) -> ret0=0 or -errno
fsync:
    do
        if_arch x86
            sys_trap sys.SYS_FSYNC
        elseif_arch aarch64
            sys_trap sys.SYS_FSYNC
        end
        ret
    end

// fdatasync(arg0=fd) -> ret0=0 or -errno
fdatasync:
    do
        if_arch x86
            sys_trap sys.SYS_FDATASYNC
        elseif_arch aarch64
            sys_trap sys.SYS_FDATASYNC
        end
        ret
    end

// getdents64(arg0=fd, arg1=buf, arg2=len) -> ret0=bytes read or -errno
getdents64:
    do
        if_arch x86
            sys_trap sys.SYS_GETDENTS64
        elseif_arch aarch64
            sys_trap sys.SYS_GETDENTS64
        end
        ret
    end

// mkdirat(arg0=dirfd, arg1=path, arg2=mode) -> ret0=0 or -errno
mkdirat:
    do
        if_arch x86
            sys_trap sys.SYS_MKDIRAT
        elseif_arch aarch64
            sys_trap sys.SYS_MKDIRAT
        end
        ret
    end

// unlinkat(arg0=dirfd, arg1=path, arg2=flags) -> ret0=0 or -errno
unlinkat:
    do
        if_arch x86
            sys_trap sys.SYS_UNLINKAT
        elseif_arch aarch64
            sys_trap sys.SYS_UNLINKAT
        end
        ret
    end

// renameat2(arg0=olddirfd, arg1=oldpath, arg2=newdirfd, arg3=newpath, arg4=flags) -> ret0=0 or -errno
renameat2:
    do
        if_arch x86
            mov r10, rcx
            sys_trap sys.SYS_RENAMEAT2
        elseif_arch aarch64
            sys_trap sys.SYS_RENAMEAT2
        end
        ret
    end

// getcwd(arg0=buf, arg1=size) -> ret0=bytes written (incl NUL) or -errno
getcwd:
    do
        if_arch x86
            sys_trap sys.SYS_GETCWD
        elseif_arch aarch64
            sys_trap sys.SYS_GETCWD
        end
        ret
    end

// chdir(arg0=path) -> ret0=0 or -errno
chdir:
    do
        if_arch x86
            sys_trap sys.SYS_CHDIR
        elseif_arch aarch64
            sys_trap sys.SYS_CHDIR
        end
        ret
    end

// pipe2(arg0=fds, arg1=flags) -> ret0=0 or -errno
pipe2:
    do
        if_arch x86
            sys_trap sys.SYS_PIPE2
        elseif_arch aarch64
            sys_trap sys.SYS_PIPE2
        end
        ret
    end

// readlinkat(arg0=dirfd, arg1=path, arg2=buf, arg3=bufsiz) -> ret0=bytes placed or -errno
readlinkat:
    do
        if_arch x86
            mov r10, rcx
            sys_trap sys.SYS_READLINKAT
        elseif_arch aarch64
            sys_trap sys.SYS_READLINKAT
        end
        ret
    end

// openat2(arg0=dirfd, arg1=path, arg2=how, arg3=size) -> ret0=fd or -errno
openat2:
    do
        if_arch x86
            mov r10, rcx
            sys_trap sys.SYS_OPENAT2
        elseif_arch aarch64
            sys_trap sys.SYS_OPENAT2
        end
        ret
    end

// flock(arg0=fd, arg1=op) -> ret0=0 or -errno
flock:
    do
        if_arch x86
            sys_trap sys.SYS_FLOCK
        elseif_arch aarch64
            sys_trap sys.SYS_FLOCK
        end
        ret
    end

// auxv_get(arg0=envp, arg1=tag) -> (ret0=val, ret1=ok)
// Walks past NULL-terminated Linux startup envp into ELF64 auxiliary vector.
// Returns (a_val, 1) on match (even when a_val == 0); returns (0, 0) if absent,
// envp == NULL, or tag == AT_NULL.
auxv_get:
    do
        let cur @ abi.arg0, tag @ abi.arg1, entry @ abi.t0
        let val @ abi.ret0, ok @ abi.ret1
        if cur ~= 0 then
            if tag ~= sys.AT_NULL then
                repeat
                    entry = mem64[cur]
                    cur += 8
                until entry == 0
                entry = mem64[cur + sys.Elf64Auxv.a_type]
                while entry ~= sys.AT_NULL do
                    if entry == tag then
                        val = mem64[cur + sys.Elf64Auxv.a_val]
                        ok = 1
                        ret
                    end
                    cur += sys.Elf64Auxv.SIZE
                    entry = mem64[cur + sys.Elf64Auxv.a_type]
                end
            end
        end
        val = 0
        ok = 0
        ret
    end

// file_exists(arg0=path) -> ret0=1 if faccessat(AT_FDCWD, path, 0, 0) == 0, else 0
file_exists:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let res @ abi.ret0
        a1 = a0
        a0 = sys.AT_FDCWD
        a2 = 0
        if_arch x86
            xor r10d, r10d
            sys_trap sys.SYS_FACCESSAT
        elseif_arch aarch64
            mov @a3, 0
            sys_trap sys.SYS_FACCESSAT
        end
        if res == 0 then
            res = 1
        else
            res = 0
        end
        ret
    end

// read_file_buf(arg0=path, arg1=dst, arg2=cap) -> ret0=total bytes read or -errno (-ENOSPC if file > cap)
read_file_buf:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let neg_eintr @ abi.arg4, res @ abi.ret0
        let fd @ abi.s0, dst @ abi.s1, cap @ abi.s2, total @ abi.s3
        frame save abi.s0, abi.s1, abi.s2, abi.s3, locals(probe: u8[8]), align 16
            dst = a1
            cap = a2
            a1 = a0
            a0 = sys.AT_FDCWD
            a2 = sys.O_RDONLY
            if_arch x86
                xor r10d, r10d
                sys_trap sys.SYS_OPENAT
            elseif_arch aarch64
                mov @a3, 0
                sys_trap sys.SYS_OPENAT
            end
            if res >=s 0 then
                fd = res
                total = 0
                neg_eintr = -sys.EINTR
                while total <u cap do
                    a0 = fd
                    a1 = dst
                    a1 += total
                    a2 = cap
                    a2 -= total
                    if_arch x86
                        sys_trap sys.SYS_READ
                    elseif_arch aarch64
                        sys_trap sys.SYS_READ
                    end
                    if res >s 0 then
                        total += res
                    elseif res == 0 then
                        break
                    else
                        if res ~= neg_eintr then
                            total = res
                            break
                        end
                    end
                end
                // If buffer filled to exact cap, probe 1 byte to detect truncation (> cap -> -ENOSPC)
                if total == cap then
                    repeat
                        a0 = fd
                        addr_stack @a1, frame.probe
                        a2 = 1
                        if_arch x86
                            sys_trap sys.SYS_READ
                        elseif_arch aarch64
                            sys_trap sys.SYS_READ
                        end
                    until res ~= neg_eintr
                    if res >s 0 then
                        total = -sys.ENOSPC
                    elseif res <s 0 then
                        total = res
                    end
                end
                a0 = fd
                if_arch x86
                    sys_trap sys.SYS_CLOSE
                elseif_arch aarch64
                    sys_trap sys.SYS_CLOSE
                end
                res = total
            end
        end
        ret
    end

// write_file_all(arg0=path, arg1=src, arg2=len) -> ret0=0 or -errno
write_file_all:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let neg_eintr @ abi.arg4, res @ abi.ret0
        let fd @ abi.s0, cur @ abi.s1, rem @ abi.s2, err @ abi.s3
        frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
            cur = a1
            rem = a2
            a1 = a0
            a0 = sys.AT_FDCWD
            a2 = sys.O_WRCREAT
            if_arch x86
                mov r10d, 0x1a4
                sys_trap sys.SYS_OPENAT
            elseif_arch aarch64
                mov @a3, 0x1a4
                sys_trap sys.SYS_OPENAT
            end
            if res >=s 0 then
                fd = res
                err = 0
                neg_eintr = -sys.EINTR
                while rem ~= 0 do
                    a0 = fd
                    a1 = cur
                    a2 = rem
                    if_arch x86
                        sys_trap sys.SYS_WRITE
                    elseif_arch aarch64
                        sys_trap sys.SYS_WRITE
                    end
                    if res >s 0 then
                        cur += res
                        rem -= res
                    elseif res == 0 then
                        err = -sys.EIO
                        break
                    else
                        if res ~= neg_eintr then
                            err = res
                            break
                        end
                    end
                end
                a0 = fd
                if_arch x86
                    sys_trap sys.SYS_CLOSE
                elseif_arch aarch64
                    sys_trap sys.SYS_CLOSE
                end
                if err ~= 0 then
                    res = err
                else
                    if res >=s 0 then
                        res = 0
                    end
                end
            end
        end
        ret
    end

end
