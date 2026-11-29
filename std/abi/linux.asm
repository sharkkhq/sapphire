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

// ---- Socket / IPC / Poll / Memfd / Clock Constants (Verified vs Linux C headers) ----
AF_UNIX       = 1
SOCK_STREAM   = 1
SOCK_NONBLOCK = 0x800
SOCK_CLOEXEC  = 0x80000

SOL_SOCKET    = 1
SCM_RIGHTS    = 1
MSG_DONTWAIT  = 0x40
MSG_NOSIGNAL  = 0x4000

POLLIN        = 0x0001
POLLOUT       = 0x0004
POLLERR       = 0x0008
POLLHUP       = 0x0010

MFD_CLOEXEC     = 0x0001
CLOCK_MONOTONIC = 1

// ---- Linux Timespec (16 bytes) ----
struct Timespec
    tv_sec:  i64
    tv_nsec: i64
end
assert Timespec.SIZE == 16

// ---- Linux struct sockaddr_un (110 bytes) ----
struct SockAddrUn
    sun_family: u16
    sun_path:   u8[108]
end
assert SockAddrUn.SIZE == 110
assert SockAddrUn.sun_path == 2

// ---- Linux struct iovec (16 bytes) ----
struct Iovec
    iov_base: u64
    iov_len:  u64
end
assert Iovec.SIZE == 16

// ---- Linux struct msghdr (56 bytes on 64-bit) ----
struct Msghdr
    msg_name:       u64         // +0
    msg_namelen:    u32         // +8
    _pad0:          u32         // +12
    msg_iov:        u64         // +16
    msg_iovlen:     u64         // +24
    msg_control:    u64         // +32
    msg_controllen: u64         // +40
    msg_flags:      i32         // +48
    _pad1:          u32         // +52
end
assert Msghdr.SIZE == 56
assert Msghdr.msg_iov == 16
assert Msghdr.msg_control == 32
assert Msghdr.msg_flags == 48

// ---- Linux struct cmsghdr + 1x int fd payload (CMSG_SPACE(4) = 24 bytes, CMSG_LEN(4) = 20) ----
CMSG_LEN_FD   = 20
CMSG_SPACE_FD = 24
struct CmsghdrFd
    cmsg_len:   u64             // +0  (20)
    cmsg_level: i32             // +8  (SOL_SOCKET = 1)
    cmsg_type:  i32             // +12 (SCM_RIGHTS = 1)
    fd:         i32             // +16
    _pad0:      u32             // +20
end
assert CmsghdrFd.SIZE == 24
assert CmsghdrFd.fd == 16

// ---- Linux struct pollfd (8 bytes) ----
struct PollFd
    fd:      i32
    events:  i16
    revents: i16
end
assert PollFd.SIZE == 8
assert PollFd.events == 4
assert PollFd.revents == 6

// ---- Architecture-Specific Syscall Numbers ----
if_arch aarch64
    SYS_IOCTL         = 29
    SYS_FTRUNCATE     = 46
    SYS_OPENAT        = 56
    SYS_CLOSE         = 57
    SYS_LSEEK         = 62
    SYS_READ          = 63
    SYS_WRITE         = 64
    SYS_PPOLL         = 73
    SYS_FSTAT         = 80
    SYS_EXIT          = 93
    SYS_EXIT_GROUP    = 94
    SYS_NANOSLEEP     = 101
    SYS_CLOCK_GETTIME = 113
    SYS_GETPID        = 172
    SYS_SOCKET        = 198
    SYS_CONNECT       = 203
    SYS_SENDMSG       = 211
    SYS_RECVMSG       = 212
    SYS_BRK           = 214
    SYS_MUNMAP        = 215
    SYS_MMAP          = 222
    SYS_MPROTECT      = 226
    SYS_MEMFD_CREATE  = 279
elseif_arch x86
    SYS_READ          = 0
    SYS_WRITE         = 1
    SYS_CLOSE         = 3
    SYS_FSTAT         = 5
    SYS_POLL          = 7
    SYS_LSEEK         = 8
    SYS_MMAP          = 9
    SYS_MPROTECT      = 10
    SYS_MUNMAP        = 11
    SYS_BRK           = 12
    SYS_IOCTL         = 16
    SYS_NANOSLEEP     = 35
    SYS_GETPID        = 39
    SYS_SOCKET        = 41
    SYS_CONNECT       = 42
    SYS_SENDMSG       = 46
    SYS_RECVMSG       = 47
    SYS_EXIT          = 60
    SYS_FTRUNCATE     = 77
    SYS_CLOCK_GETTIME = 228
    SYS_EXIT_GROUP    = 231
    SYS_OPENAT        = 257
    SYS_MEMFD_CREATE  = 319
else
    assert 0
end
