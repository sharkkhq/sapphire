// std/abi/linux.asm — Layer 0: Linux ABI syscall numbers, flags, errno, structs (0 bytes emitted)
// Dependencies: none

// ---- Standard File Descriptors ----
STDIN  = 0
STDOUT = 1
STDERR = 2

// ---- openat / fcntl Flags ----
AT_FDCWD  = -100
O_RDONLY  = 0
O_WRONLY  = 1
O_RDWR    = 2
O_CREAT   = 0x40
O_EXCL    = 0x80
O_TRUNC   = 0x200
O_APPEND  = 0x400
O_NONBLOCK = 0x800
O_CLOEXEC = 0x80000
O_WRCREAT = O_WRONLY | O_CREAT | O_TRUNC

// ---- lseek Whence ----
SEEK_SET = 0
SEEK_CUR = 1
SEEK_END = 2

// ---- mmap Protection & Flags ----
PROT_NONE  = 0
PROT_READ  = 1
PROT_WRITE = 2
PROT_EXEC  = 4

MAP_SHARED    = 0x01
MAP_PRIVATE   = 0x02
MAP_FIXED     = 0x10
MAP_ANONYMOUS = 0x20

// ---- Common POSIX / Linux Errno Values ----
EPERM   = 1
ENOENT  = 2
ESRCH   = 3
EINTR   = 4
EIO     = 5
ENXIO   = 6
EBADF   = 9
EAGAIN  = 11
ENOMEM  = 12
EACCES  = 13
EFAULT  = 14
EBUSY   = 16
EEXIST  = 17
ENODEV  = 19
ENOTDIR = 20
EISDIR  = 21
EINVAL  = 22
EMFILE  = 24
ENOTTY  = 25
ENOSPC  = 28
ESPIPE  = 29
EROFS   = 30
EPIPE   = 32
ERANGE  = 34
ENOSYS  = 38

// ---- Linux Generic ioctl (_IOC) Bitfield Constants ----
IOC_NRBITS    = 8
IOC_TYPEBITS  = 8
IOC_SIZEBITS  = 14
IOC_DIRBITS   = 2

IOC_NRSHIFT   = 0
IOC_TYPESHIFT = 8
IOC_SIZESHIFT = 16
IOC_DIRSHIFT  = 30

IOC_NONE      = 0
IOC_WRITE     = 1
IOC_READ      = 2
IOC_READWRITE = 3

// ---- Linux Timespec (16 bytes) ----
struct Timespec
    tv_sec:  i64
    tv_nsec: i64
end
assert Timespec.SIZE == 16

// ---- Architecture-Specific Syscall Numbers ----
if_arch aarch64
    SYS_IOCTL         = 29
    SYS_OPENAT        = 56
    SYS_CLOSE         = 57
    SYS_LSEEK         = 62
    SYS_READ          = 63
    SYS_WRITE         = 64
    SYS_FSTAT         = 80
    SYS_EXIT          = 93
    SYS_EXIT_GROUP    = 94
    SYS_NANOSLEEP     = 101
    SYS_CLOCK_GETTIME = 113
    SYS_GETPID        = 172
    SYS_BRK           = 214
    SYS_MUNMAP        = 215
    SYS_MMAP          = 222
    SYS_MPROTECT      = 226
elseif_arch x86
    SYS_READ          = 0
    SYS_WRITE         = 1
    SYS_CLOSE         = 3
    SYS_FSTAT         = 5
    SYS_LSEEK         = 8
    SYS_MMAP          = 9
    SYS_MPROTECT      = 10
    SYS_MUNMAP        = 11
    SYS_BRK           = 12
    SYS_IOCTL         = 16
    SYS_NANOSLEEP     = 35
    SYS_GETPID        = 39
    SYS_EXIT          = 60
    SYS_CLOCK_GETTIME = 228
    SYS_EXIT_GROUP    = 231
    SYS_OPENAT        = 257
else
    assert 0
end
