// std/abi/linux.asm — Layer 0: Linux ABI syscall numbers, flags, errno, structs (0 bytes emitted)
// Dependencies: none

module_version 1, 0, 0

// ---- Standard File Descriptors ----
STDIN  = 0
STDOUT = 1
STDERR = 2

// ---- openat / unlinkat / fcntl Flags ----
AT_FDCWD            = -100
AT_SYMLINK_NOFOLLOW = 0x100
AT_REMOVEDIR        = 0x200
O_RDONLY     = 0
O_WRONLY  = 1
O_RDWR    = 2
O_CREAT   = 0x40
O_EXCL    = 0x80
O_NOCTTY  = 0x100
O_TRUNC   = 0x200
O_APPEND  = 0x400
O_NONBLOCK = 0x800
O_CLOEXEC = 0x80000
O_WRCREAT = O_WRONLY | O_CREAT | O_TRUNC

if_arch aarch64
	O_DIRECTORY = 0x4000
	O_NOFOLLOW  = 0x8000
elseif_arch x86
	O_DIRECTORY = 0x10000
	O_NOFOLLOW  = 0x20000
else
	assert 0
end

// ---- fcntl Commands & Flags ----
F_GETFD         = 1
F_SETFD         = 2
F_GETFL         = 3
F_SETFL         = 4
F_DUPFD_CLOEXEC = 1030
FD_CLOEXEC      = 1

// ---- Dirent d_type Constants (LinuxDirent64.d_type) ----
DT_UNKNOWN = 0
DT_FIFO    = 1
DT_CHR     = 2
DT_DIR     = 4
DT_BLK     = 6
DT_REG     = 8
DT_LNK     = 10
DT_SOCK    = 12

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

MREMAP_MAYMOVE   = 1
MREMAP_FIXED     = 2
MREMAP_DONTUNMAP = 4

// ---- File Type Bits (st_mode & S_IFMT) ----
S_IFMT  = 0xf000
S_IFCHR = 0x2000
S_IFDIR = 0x4000
S_IFREG = 0x8000
S_IFLNK = 0xa000

// ---- Common POSIX / Linux Errno Values ----
EPERM   = 1
ENOENT  = 2
ESRCH   = 3
EINTR   = 4
EIO     = 5
ENXIO   = 6
E2BIG   = 7
EBADF   = 9
ECHILD  = 10
EAGAIN  = 11
ENOMEM  = 12
EACCES  = 13
EFAULT  = 14
EBUSY   = 16
EEXIST  = 17
EXDEV   = 18
ENODEV  = 19
ENOTDIR = 20
EISDIR  = 21
EINVAL  = 22
EMFILE  = 24
ENOTTY       = 25
EFBIG        = 27
ENOSPC       = 28
ESPIPE       = 29
EROFS        = 30
EPIPE        = 32
ERANGE       = 34
ENAMETOOLONG = 36
ENOSYS       = 38
ELOOP   = 40
EWOULDBLOCK = EAGAIN

// ---- openat2 Resolve Flags & Struct OpenHow ----
RESOLVE_NO_XDEV       = 0x01
RESOLVE_NO_MAGICLINKS = 0x02
RESOLVE_NO_SYMLINKS   = 0x04
RESOLVE_BENEATH       = 0x08
RESOLVE_IN_ROOT       = 0x10
RESOLVE_CACHED        = 0x20

struct OpenHow, layout=c
	flags:   u64                // +0  (O_* flags)
	mode:    u64                // +8  (must be 0 unless O_CREAT | O_TMPFILE)
	resolve: u64                // +16 (RESOLVE_* bitmask)
end
assert OpenHow.SIZE == 24
assert OpenHow.ALIGN == 8
assert OpenHow.flags == 0
assert OpenHow.mode == 8
assert OpenHow.resolve == 16

// ---- flock Operations ----
LOCK_SH = 1
LOCK_EX = 2
LOCK_NB = 4
LOCK_UN = 8

// ---- Linux ELF Auxiliary Vector Tags (AT_*) & Elf64Auxv ----
AT_NULL          = 0
AT_IGNORE        = 1
AT_EXECFD        = 2
AT_PHDR          = 3
AT_PHENT         = 4
AT_PHNUM         = 5
AT_PAGESZ        = 6
AT_BASE          = 7
AT_FLAGS         = 8
AT_ENTRY         = 9
AT_NOTELF        = 10
AT_UID           = 11
AT_EUID          = 12
AT_GID           = 13
AT_EGID          = 14
AT_PLATFORM      = 15
AT_HWCAP         = 16
AT_CLKTCK        = 17
AT_SECURE        = 23
AT_BASE_PLATFORM = 24
AT_RANDOM        = 25
AT_HWCAP2        = 26
AT_EXECFN        = 31

struct Elf64Auxv, layout=c
	a_type: u64                 // +0
	a_val:  u64                 // +8
end
assert Elf64Auxv.SIZE == 16
assert Elf64Auxv.ALIGN == 8
assert Elf64Auxv.a_type == 0
assert Elf64Auxv.a_val == 8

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

// ---- Socket / IPC / Net / Poll / Epoll / Memfd / Clock Constants (Verified vs Linux C headers) ----
AF_UNIX       = 1
AF_INET       = 2
SOCK_STREAM   = 1
SOCK_DGRAM    = 2
SOCK_NONBLOCK = 0x800
SOCK_CLOEXEC  = 0x80000

IPPROTO_TCP   = 6
IPPROTO_UDP   = 17

SOL_SOCKET    = 1
SCM_RIGHTS    = 1
SO_REUSEADDR  = 2
SO_REUSEPORT  = 15
TCP_NODELAY   = 1
SHUT_RDWR     = 2
MSG_DONTWAIT  = 0x40
MSG_NOSIGNAL     = 0x4000
MSG_CMSG_CLOEXEC = 0x40000000

POLLIN        = 0x0001
POLLOUT       = 0x0004
POLLERR       = 0x0008
POLLHUP       = 0x0010

EPOLL_CLOEXEC = 0x80000
EPOLL_CTL_ADD = 1
EPOLL_CTL_DEL = 2
EPOLL_CTL_MOD = 3
EPOLLIN       = 0x0001
EPOLLOUT      = 0x0004
EPOLLERR      = 0x0008
EPOLLHUP      = 0x0010

// ---- Linux inotify(7) Constants & Struct ----
IN_NONBLOCK    = O_NONBLOCK
IN_CLOEXEC     = O_CLOEXEC
IN_MODIFY      = 0x00000002
IN_MOVED_FROM  = 0x00000040
IN_MOVED_TO    = 0x00000080
IN_CREATE      = 0x00000100
IN_DELETE      = 0x00000200
IN_DELETE_SELF = 0x00000400
IN_MOVE_SELF   = 0x00000800
IN_Q_OVERFLOW  = 0x00004000

struct InotifyEvent, layout=c
	wd:     i32
	mask:   u32
	cookie: u32
	len:    u32
end
assert InotifyEvent.SIZE == 16
assert InotifyEvent.wd == 0
assert InotifyEvent.mask == 4
assert InotifyEvent.cookie == 8
assert InotifyEvent.len == 12

MFD_CLOEXEC     = 0x0001
CLOCK_MONOTONIC = 1

// ---- Process / Signal / Futex / Timerfd / Eventfd Constants ----
SIGHUP          = 1
SIGINT          = 2
SIGQUIT         = 3
SIGKILL         = 9
SIGUSR1         = 10
SIGUSR2         = 12
SIGPIPE         = 13
SIGTERM         = 15
SIGCHLD         = 17
SIGCONT         = 18
SIGSTOP         = 19
SIGTSTP         = 20
SIGTTIN         = 21
SIGTTOU         = 22
SIGWINCH        = 28
WNOHANG         = 1

SIG_DFL         = 0
SIG_IGN         = 1
SA_NOCLDSTOP    = 1
SA_RESTORER     = 0x04000000
SA_RESTART      = 0x10000000

SIG_BLOCK       = 0
SIG_UNBLOCK     = 1
SIG_SETMASK     = 2
SIGSET_SIZE     = 8

// ---- Terminal / PTY ioctl Numbers (identical on Linux x86-64 & AArch64) ----
TIOCSCTTY       = 0x540E
TIOCGWINSZ      = 0x5413
TIOCSWINSZ      = 0x5414
TIOCGPTN        = 0x80045430
TIOCSPTLCK      = 0x40045431
TIOCGPTPEER     = 0x5441

// ---- Linux struct winsize (8 bytes, align 2) ----
struct Winsize, layout=c
	ws_row:    u16              // +0
	ws_col:    u16              // +2
	ws_xpixel: u16              // +4
	ws_ypixel: u16              // +6
end
assert Winsize.SIZE      == 8
assert Winsize.ALIGN     == 2
assert Winsize.ws_row    == 0
assert Winsize.ws_col    == 2
assert Winsize.ws_xpixel == 4
assert Winsize.ws_ypixel == 6

// ---- Linux kernel struct sigaction (32 bytes, align 8; identical on x86-64 & AArch64) ----
// Note: differs from glibc userspace struct sigaction. For SIG_DFL/SIG_IGN, sa_flags/restorer/mask = 0.
struct KernelSigAction, layout=c
	sa_handler:  u64            // +0  SIG_DFL (0), SIG_IGN (1), or handler fn ptr
	sa_flags:    u64            // +8  SA_* flags
	sa_restorer: u64            // +16 restorer trampoline (required for custom handlers on x86-64)
	sa_mask:     u64            // +24 signal mask (SIGSET_SIZE = 8 bytes)
end
assert KernelSigAction.SIZE        == 32
assert KernelSigAction.ALIGN       == 8
assert KernelSigAction.sa_handler  == 0
assert KernelSigAction.sa_flags    == 8
assert KernelSigAction.sa_restorer == 16
assert KernelSigAction.sa_mask     == 24

FUTEX_WAIT          = 0
FUTEX_WAKE          = 1
FUTEX_PRIVATE_FLAG  = 128
FUTEX_WAIT_PRIVATE  = 128
FUTEX_WAKE_PRIVATE  = 129

EFD_NONBLOCK    = 0x800
EFD_CLOEXEC     = 0x80000
TFD_NONBLOCK    = 0x800
TFD_CLOEXEC     = 0x80000
SFD_NONBLOCK    = 0x800
SFD_CLOEXEC     = 0x80000

CLONE_VM             = 0x00000100
CLONE_FS             = 0x00000200
CLONE_FILES          = 0x00000400
CLONE_SIGHAND        = 0x00000800
CLONE_THREAD         = 0x00010000
CLONE_SYSVSEM        = 0x00040000
CLONE_SETTLS         = 0x00080000
CLONE_PARENT_SETTID  = 0x00100000
CLONE_CHILD_CLEARTID = 0x00200000
CLONE_CHILD_SETTID   = 0x01000000

// ---- Linux Timespec (16 bytes) ----
struct Timespec
	tv_sec:  i64
	tv_nsec: i64
end
assert Timespec.SIZE == 16

// ---- Linux Itimerspec (32 bytes) ----
struct Itimerspec
	it_interval_sec:  i64
	it_interval_nsec: i64
	it_value_sec:     i64
	it_value_nsec:    i64
end
assert Itimerspec.SIZE == 32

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

// ---- Linux struct sockaddr_in (16 bytes, IPv4) ----
struct SockAddrIn
	sin_family: u16             // +0 (AF_INET = 2)
	sin_port:   u16             // +2 (big-endian network byte order)
	sin_addr:   u32             // +4 (big-endian IPv4 address)
	sin_zero:   u8[8]           // +8 (must be zero)
end
assert SockAddrIn.SIZE == 16
assert SockAddrIn.sin_port == 2
assert SockAddrIn.sin_addr == 4

// ---- Linux struct epoll_event (12B packed on x86_64; 16B aligned on aarch64) ----
if_arch aarch64
	struct EpollEvent
		events: u32             // +0
		_pad0:  u32             // +4
		data:   u64             // +8
	end
	assert EpollEvent.SIZE == 16
	assert EpollEvent.data == 8
elseif_arch x86
	struct EpollEvent
		events: u32             // +0
		data:   u8[8]           // +4 (unaligned u64 on x86_64 packed epoll_event!)
	end
	assert EpollEvent.SIZE == 12
	assert EpollEvent.data == 4
else
	assert 0
end

// ---- Linux struct stat (128B on aarch64 asm-generic; 144B on x86_64) ----
if_arch aarch64
	struct LinuxStat, layout=c
		st_dev:        u64      // +0
		st_ino:        u64      // +8
		st_mode:       u32      // +16
		st_nlink:      u32      // +20
		st_uid:        u32      // +24
		st_gid:        u32      // +28
		st_rdev:       u64      // +32
		_pad1:         u64      // +40
		st_size:       i64      // +48
		st_blksize:    i32      // +56
		_pad2:         i32      // +60
		st_blocks:     i64      // +64
		st_atime:      i64      // +72
		st_atime_nsec: u64      // +80
		st_mtime:      i64      // +88
		st_mtime_nsec: u64      // +96
		st_ctime:      i64      // +104
		st_ctime_nsec: u64      // +112
		_unused0:      u32      // +120
		_unused1:      u32      // +124
	end
	assert LinuxStat.SIZE == 128
	assert LinuxStat.ALIGN == 8
	assert LinuxStat.st_dev == 0
	assert LinuxStat.st_ino == 8
	assert LinuxStat.st_mode == 16
	assert LinuxStat.st_nlink == 20
	assert LinuxStat.st_uid == 24
	assert LinuxStat.st_gid == 28
	assert LinuxStat.st_size == 48
	assert LinuxStat.st_blocks == 64
	assert LinuxStat.st_atime == 72
	assert LinuxStat.st_atime_nsec == 80
	assert LinuxStat.st_mtime == 88
	assert LinuxStat.st_mtime_nsec == 96
	assert LinuxStat.st_ctime == 104
	assert LinuxStat.st_ctime_nsec == 112
elseif_arch x86
	struct LinuxStat, layout=c
		st_dev:        u64      // +0
		st_ino:        u64      // +8
		st_nlink:      u64      // +16
		st_mode:       u32      // +24
		st_uid:        u32      // +28
		st_gid:        u32      // +32
		_pad0:         u32      // +36
		st_rdev:       u64      // +40
		st_size:       i64      // +48
		st_blksize:    i64      // +56
		st_blocks:     i64      // +64
		st_atime:      i64      // +72
		st_atime_nsec: u64      // +80
		st_mtime:      i64      // +88
		st_mtime_nsec: u64      // +96
		st_ctime:      i64      // +104
		st_ctime_nsec: u64      // +112
		_unused:       i64[3]   // +120
	end
	assert LinuxStat.SIZE == 144
	assert LinuxStat.ALIGN == 8
	assert LinuxStat.st_dev == 0
	assert LinuxStat.st_ino == 8
	assert LinuxStat.st_nlink == 16
	assert LinuxStat.st_mode == 24
	assert LinuxStat.st_uid == 28
	assert LinuxStat.st_gid == 32
	assert LinuxStat.st_size == 48
	assert LinuxStat.st_blocks == 64
	assert LinuxStat.st_atime == 72
	assert LinuxStat.st_atime_nsec == 80
	assert LinuxStat.st_mtime == 88
	assert LinuxStat.st_mtime_nsec == 96
	assert LinuxStat.st_ctime == 104
	assert LinuxStat.st_ctime_nsec == 112
else
	assert 0
end

// ---- Linux struct signalfd_siginfo (128 bytes, arch-neutral) ----
struct SignalfdSiginfo, layout=c
	ssi_signo:     u32          // +0
	ssi_errno:     i32          // +4
	ssi_code:      i32          // +8
	ssi_pid:       u32          // +12
	ssi_uid:       u32          // +16
	ssi_fd:        i32          // +20
	ssi_tid:       u32          // +24
	ssi_band:      u32          // +28
	ssi_overrun:   u32          // +32
	ssi_trapno:    u32          // +36
	ssi_status:    i32          // +40
	ssi_int:       i32          // +44
	ssi_ptr:       u64          // +48
	ssi_utime:     u64          // +56
	ssi_stime:     u64          // +64
	ssi_addr:      u64          // +72
	ssi_addr_lsb:  u16          // +80
	_pad2:         u16          // +82
	ssi_syscall:   i32          // +84
	ssi_call_addr: u64          // +88
	ssi_arch:      u32          // +96
	_pad:          u8[28]       // +100
end
assert SignalfdSiginfo.SIZE == 128
assert SignalfdSiginfo.ALIGN == 8
assert SignalfdSiginfo.ssi_signo == 0
assert SignalfdSiginfo.ssi_pid == 12
assert SignalfdSiginfo.ssi_ptr == 48
assert SignalfdSiginfo.ssi_syscall == 84
assert SignalfdSiginfo.ssi_call_addr == 88
assert SignalfdSiginfo._pad == 100

// ---- Architecture-Specific Syscall Numbers ----
if_arch aarch64
	SYS_GETCWD        = 17
	SYS_EVENTFD2      = 19
	SYS_EPOLL_CREATE1 = 20
	SYS_EPOLL_CTL     = 21
	SYS_EPOLL_PWAIT   = 22
	SYS_DUP3          = 24
	SYS_FCNTL         = 25
	SYS_INOTIFY_INIT1     = 26
	SYS_INOTIFY_ADD_WATCH = 27
	SYS_INOTIFY_RM_WATCH  = 28
	SYS_IOCTL         = 29
	SYS_FLOCK         = 32
	SYS_MKDIRAT       = 34
	SYS_UNLINKAT      = 35
	SYS_FTRUNCATE     = 46
	SYS_FACCESSAT     = 48
	SYS_CHDIR         = 49
	SYS_OPENAT        = 56
	SYS_CLOSE         = 57
	SYS_PIPE2         = 59
	SYS_GETDENTS64    = 61
	SYS_LSEEK         = 62
	SYS_READ          = 63
	SYS_WRITE         = 64
	SYS_PREAD64       = 67
	SYS_PWRITE64      = 68
	SYS_PPOLL         = 73
	SYS_SIGNALFD4     = 74
	SYS_READLINKAT    = 78
	SYS_NEWFSTATAT    = 79
	SYS_FSTAT         = 80
	SYS_FSYNC         = 82
	SYS_FDATASYNC     = 83
	SYS_TIMERFD_CREATE = 85
	SYS_TIMERFD_SETTIME = 86
	SYS_EXIT          = 93
	SYS_EXIT_GROUP    = 94
	SYS_FUTEX         = 98
	SYS_NANOSLEEP     = 101
	SYS_CLOCK_GETTIME     = 113
	SYS_SCHED_GETAFFINITY = 123
	SYS_KILL              = 129
	SYS_RT_SIGACTION      = 134
	SYS_RT_SIGPROCMASK    = 135
	SYS_SETSID            = 157
	SYS_GETPID            = 172
	SYS_GETPPID       = 173
	SYS_GETUID        = 174
	SYS_GETTID        = 178
	SYS_SOCKET        = 198
	SYS_PRCTL         = 167
	SYS_BIND          = 200
	SYS_LISTEN        = 201
	SYS_CONNECT       = 203
	SYS_SENDTO        = 206
	SYS_RECVFROM      = 207
	SYS_SETSOCKOPT    = 208
	SYS_SHUTDOWN      = 210
	SYS_SENDMSG       = 211
	SYS_RECVMSG       = 212
	SYS_BRK           = 214
	SYS_MUNMAP        = 215
	SYS_MREMAP        = 216
	SYS_CLONE         = 220
	SYS_EXECVE        = 221
	SYS_MMAP          = 222
	SYS_MPROTECT      = 226
	SYS_ACCEPT4       = 242
	SYS_WAIT4         = 260
	SYS_RENAMEAT2     = 276
	SYS_SECCOMP       = 277
	SYS_GETRANDOM     = 278
	SYS_MEMFD_CREATE  = 279
	SYS_STATX         = 291
	SYS_OPENAT2       = 437
	SYS_LANDLOCK_CREATE_RULESET = 444
	SYS_LANDLOCK_ADD_RULE       = 445
	SYS_LANDLOCK_RESTRICT_SELF  = 446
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
	SYS_RT_SIGACTION   = 13
	SYS_RT_SIGPROCMASK = 14
	SYS_IOCTL          = 16
	SYS_PREAD64       = 17
	SYS_PWRITE64      = 18
	SYS_MREMAP        = 25
	SYS_NANOSLEEP     = 35
	SYS_GETPID        = 39
	SYS_SOCKET        = 41
	SYS_CONNECT       = 42
	SYS_SENDTO        = 44
	SYS_RECVFROM      = 45
	SYS_SENDMSG       = 46
	SYS_RECVMSG       = 47
	SYS_SHUTDOWN      = 48
	SYS_BIND          = 49
	SYS_LISTEN        = 50
	SYS_SETSOCKOPT    = 54
	SYS_CLONE         = 56
	SYS_EXECVE        = 59
	SYS_EXIT          = 60
	SYS_WAIT4         = 61
	SYS_KILL          = 62
	SYS_FCNTL         = 72
	SYS_FLOCK         = 73
	SYS_FSYNC         = 74
	SYS_FDATASYNC     = 75
	SYS_FTRUNCATE     = 77
	SYS_GETCWD        = 79
	SYS_CHDIR         = 80
	SYS_GETUID        = 102
	SYS_GETPPID       = 110
	SYS_SETSID        = 112
	SYS_GETTID        = 186
	SYS_FUTEX             = 202
	SYS_SCHED_GETAFFINITY = 204
	SYS_GETDENTS64        = 217
	SYS_CLOCK_GETTIME = 228
	SYS_EXIT_GROUP    = 231
	SYS_EPOLL_CTL     = 233
	SYS_INOTIFY_ADD_WATCH = 254
	SYS_PRCTL         = 157
	SYS_INOTIFY_RM_WATCH  = 255
	SYS_OPENAT        = 257
	SYS_MKDIRAT       = 258
	SYS_NEWFSTATAT    = 262
	SYS_UNLINKAT      = 263
	SYS_READLINKAT    = 267
	SYS_FACCESSAT     = 269
	SYS_PPOLL         = 271
	SYS_EPOLL_PWAIT   = 281
	SYS_TIMERFD_CREATE = 283
	SYS_TIMERFD_SETTIME = 286
	SYS_ACCEPT4       = 288
	SYS_SIGNALFD4     = 289
	SYS_EVENTFD2      = 290
	SYS_EPOLL_CREATE1 = 291
	SYS_DUP3          = 292
	SYS_PIPE2         = 293
	SYS_INOTIFY_INIT1 = 294
	SYS_RENAMEAT2     = 316
	SYS_SECCOMP       = 317
	SYS_GETRANDOM     = 318
	SYS_MEMFD_CREATE  = 319
	SYS_STATX         = 332
	SYS_OPENAT2       = 437
	SYS_LANDLOCK_CREATE_RULESET = 444
	SYS_LANDLOCK_ADD_RULE       = 445
	SYS_LANDLOCK_RESTRICT_SELF  = 446
else
	assert 0
end
