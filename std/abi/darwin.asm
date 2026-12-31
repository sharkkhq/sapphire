// std/abi/darwin.asm — Layer 0: macOS / Darwin AppKit, CoreGraphics & ObjC Runtime ABI Constants & Structs
// Targets: `darwin_a64` (Apple Silicon ARM64) & `darwin_x64` (macOS x86-64).
// Dependencies: none (strictly freestanding, 0 bytes emitted on import).

module_version 1, 0, 0

// ---- CoreGraphics Geometry (C ABI layout; CGFloat = f64 on 64-bit Darwin) ----
struct CGPoint, layout=c
	x: f64
	y: f64
end
assert CGPoint.SIZE == 16
assert CGPoint.x == 0
assert CGPoint.y == 8

struct CGSize, layout=c
	width:  f64
	height: f64
end
assert CGSize.SIZE == 16
assert CGSize.width == 0
assert CGSize.height == 8

struct CGRect, layout=c
	x:      f64
	y:      f64
	width:  f64
	height: f64
end
assert CGRect.SIZE == 32
assert CGRect.x == 0
assert CGRect.y == 8
assert CGRect.width == 16
assert CGRect.height == 24

// ---- AppKit NSWindow Style Masks & Constants ----
NS_WINDOW_STYLE_BORDERLESS             = 0
NS_WINDOW_STYLE_TITLED                 = 1 << 0
NS_WINDOW_STYLE_CLOSABLE               = 1 << 1
NS_WINDOW_STYLE_MINIATURIZABLE         = 1 << 2
NS_WINDOW_STYLE_RESIZABLE              = 1 << 3
NS_WINDOW_STYLE_FULL_SCREEN            = 1 << 14
NS_WINDOW_STYLE_FULL_SIZE_CONTENT_VIEW = 1 << 15
NS_WINDOW_STYLE_CSD_DEFAULT            = NS_WINDOW_STYLE_TITLED | NS_WINDOW_STYLE_CLOSABLE | NS_WINDOW_STYLE_MINIATURIZABLE | NS_WINDOW_STYLE_RESIZABLE | NS_WINDOW_STYLE_FULL_SIZE_CONTENT_VIEW

NS_BACKING_STORE_BUFFERED              = 2
NS_WINDOW_TITLE_VISIBLE                = 0
NS_WINDOW_TITLE_HIDDEN                 = 1

NS_APP_ACTIVATION_POLICY_REGULAR       = 0
NS_APP_ACTIVATION_POLICY_ACCESSORY     = 1

NS_WINDOW_BUTTON_CLOSE                 = 0
NS_WINDOW_BUTTON_MINIATURIZE           = 1
NS_WINDOW_BUTTON_ZOOM                  = 2

// NSView autoresizing mask
NS_VIEW_WIDTH_SIZABLE                  = 1 << 1
NS_VIEW_HEIGHT_SIZABLE                 = 1 << 4

// ---- AppKit NSVisualEffectView (Native macOS Backdrop Blur) ----
NS_VISUAL_EFFECT_BLENDING_BEHIND_WINDOW = 0
NS_VISUAL_EFFECT_BLENDING_WITHIN_WINDOW = 1

NS_VISUAL_EFFECT_STATE_FOLLOWS_ACTIVE  = 0
NS_VISUAL_EFFECT_STATE_ACTIVE          = 1
NS_VISUAL_EFFECT_STATE_INACTIVE        = 2

NS_VISUAL_EFFECT_MATERIAL_SIDEBAR      = 7
NS_VISUAL_EFFECT_MATERIAL_HUD_WINDOW   = 13
NS_VISUAL_EFFECT_MATERIAL_UNDER_WINDOW = 21

// ---- AppKit NSEvent Types & Modifier Flags ----
NS_EVENT_LEFT_MOUSE_DOWN               = 1
NS_EVENT_LEFT_MOUSE_UP                 = 2
NS_EVENT_RIGHT_MOUSE_DOWN              = 3
NS_EVENT_RIGHT_MOUSE_UP                = 4
NS_EVENT_MOUSE_MOVED                   = 5
NS_EVENT_LEFT_MOUSE_DRAGGED            = 6
NS_EVENT_RIGHT_MOUSE_DRAGGED           = 7
NS_EVENT_MOUSE_ENTERED                 = 8
NS_EVENT_MOUSE_EXITED                  = 9
NS_EVENT_KEY_DOWN                      = 10
NS_EVENT_KEY_UP                        = 11
NS_EVENT_FLAGS_CHANGED                 = 12
NS_EVENT_SCROLL_WHEEL                  = 22
NS_EVENT_OTHER_MOUSE_DOWN              = 25
NS_EVENT_OTHER_MOUSE_UP                = 26
NS_EVENT_OTHER_MOUSE_DRAGGED           = 27
NS_EVENT_MASK_ANY                      = -1

NS_TRACKING_MOUSE_ENTERED_EXITED       = 0x01
NS_TRACKING_ACTIVE_IN_KEY_WINDOW       = 0x20
NS_TRACKING_IN_VISIBLE_RECT            = 0x200
NS_TRACKING_AREA_DEFAULT               = 0x221

NS_MOD_CAPS_LOCK                       = 1 << 16
NS_MOD_SHIFT                           = 1 << 17
NS_MOD_CONTROL                         = 1 << 18
NS_MOD_OPTION                          = 1 << 19
NS_MOD_COMMAND                         = 1 << 20

// ---- CoreGraphics Bitmap & Image Constants ----
// Canonical Sapphire Surface = little-endian premultiplied 0xAARRGGBB (bytes B,G,R,A).
// Matches kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst with ZERO swizzling!
CG_IMAGE_ALPHA_PREMULTIPLIED_FIRST     = 2
CG_IMAGE_ALPHA_NONE_SKIP_FIRST         = 6
CG_BITMAP_BYTE_ORDER_32_LITTLE         = 0x2000
CG_BITMAP_ARGB8888_PREMUL              = CG_BITMAP_BYTE_ORDER_32_LITTLE | CG_IMAGE_ALPHA_PREMULTIPLIED_FIRST
CG_BITMAP_XRGB8888                     = CG_BITMAP_BYTE_ORDER_32_LITTLE | CG_IMAGE_ALPHA_NONE_SKIP_FIRST
CG_COLOR_RENDERING_INTENT_DEFAULT      = 0

// ---- Caller-Provided macOS Host Function Table (112 bytes, 14 slots) ----
// Passed via WinConfig.platform_ctx so std/os/macos_window.asm stays 100% PIC,
// verifies statically across darwin_a64 & darwin_x64 without requiring a Mach-O linker
// on Linux, and binds directly to AppKit/CoreGraphics/libobjc on macOS.
struct DarwinProcs, layout=c
	objc_get_class:              u64    // +0   Class (*)(const char *name)
	sel_register_name:           u64    // +8   SEL   (*)(const char *name)
	objc_msg_send:               u64    // +16  id    (*)(id, SEL, ...)
	objc_msg_send_stret:         u64    // +24  void  (*)(void *sret, id, SEL, ...) [darwin_x64 only; 0 on darwin_a64]
	autorelease_pool_push:       u64    // +32  void *(*)(void)
	autorelease_pool_pop:        u64    // +40  void  (*)(void *pool)
	cg_color_space_device_rgb:   u64    // +48  CGColorSpaceRef (*)(void)
	cg_color_space_release:      u64    // +56  void (*)(CGColorSpaceRef)
	cg_data_provider_with_data:  u64    // +64  CGDataProviderRef (*)(void*, const void*, size_t, void*)
	cg_data_provider_release:    u64    // +72  void (*)(CGDataProviderRef)
	cg_image_create:             u64    // +80  CGImageRef (*)(w,h,bpc,bpp,bpr,cs,bi,prov,dec,interp,intent)
	cg_image_release:            u64    // +88  void (*)(CGImageRef)
	ns_string_from_utf8:         u64    // +96  id (*)(const char *utf8) [optional helper; if 0 uses NSString stringWithUTF8String:]
	default_run_loop_mode:       u64    // +104 id NSDefaultRunLoopMode [optional; if 0 uses NSString "kCFRunLoopDefaultMode"]
end
assert DarwinProcs.SIZE == 112
assert DarwinProcs.objc_msg_send == 16
assert DarwinProcs.objc_msg_send_stret == 24
assert DarwinProcs.cg_image_create == 80
assert DarwinProcs.default_run_loop_mode == 104

// ---- Darwin / XNU BSD Syscall Numbers (AArch64: x16 = num, svc #0x80; carry flag C=1 -> errno in x0) ----
SYS_EXIT            = 1
SYS_FORK            = 2
SYS_IOCTL           = 54
SYS_READ            = 3
SYS_WRITE           = 4
SYS_OPEN            = 5
SYS_CLOSE           = 6
SYS_WAIT4           = 7
SYS_UNLINK          = 10
SYS_CHDIR           = 12
SYS_FCHDIR          = 13
SYS_GETPID          = 20
SYS_RECVFROM        = 29
SYS_ACCEPT          = 30
SYS_GETSOCKNAME     = 32
SYS_ACCESS          = 33
SYS_KILL            = 37
SYS_GETPPID         = 39
SYS_PIPE            = 42
SYS_EXECVE          = 59
SYS_MUNMAP          = 73
SYS_MPROTECT        = 74
SYS_DUP2            = 90
SYS_FCNTL           = 92
SYS_FSYNC           = 95
SYS_SOCKET          = 97
SYS_CONNECT         = 98
SYS_BIND            = 104
SYS_SETSOCKOPT      = 105
SYS_LISTEN          = 106
SYS_RENAME          = 128
SYS_FLOCK           = 131
SYS_MKFIFO          = 132
SYS_SENDTO          = 133
SYS_SHUTDOWN        = 134
SYS_MKDIR           = 136
SYS_RMDIR           = 137
SYS_SETSID          = 147
SYS_PREAD           = 153
SYS_PWRITE          = 154
SYS_FDATASYNC       = 187
SYS_MMAP            = 197
SYS_LSEEK           = 199
SYS_FTRUNCATE       = 201
SYS_PROC_INFO       = 336
SYS_STAT64          = 338
SYS_FSTAT64         = 339
SYS_LSTAT64         = 340
SYS_GETDIRENTRIES64 = 344
SYS_KQUEUE          = 362
SYS_KEVENT          = 363
SYS_OPENAT          = 463
SYS_RENAMEAT        = 465
SYS_FACCESSAT       = 466
SYS_FSTATAT64       = 470
SYS_UNLINKAT        = 472
SYS_READLINKAT      = 473
SYS_SYMLINKAT       = 474
SYS_MKDIRAT         = 475
SYS_GETENTROPY      = 500
SYS_ULOCK_WAIT      = 515
SYS_ULOCK_WAKE      = 516

// ---- Darwin BSD Standard FDs & open/openat/fcntl/mmap/proc_info Constants ----
STDIN           = 0
STDOUT          = 1
STDERR          = 2

AT_FDCWD            = -2
AT_SYMLINK_NOFOLLOW = 0x0020
AT_REMOVEDIR        = 0x0080

O_RDONLY        = 0x0000
O_WRONLY        = 0x0001
O_RDWR          = 0x0002
O_NONBLOCK      = 0x0004
O_APPEND        = 0x0008
O_NOFOLLOW      = 0x0100
O_CREAT         = 0x0200
O_TRUNC         = 0x0400
O_EXCL          = 0x0800
O_EVTONLY       = 0x8000
O_DIRECTORY     = 0x100000
O_CLOEXEC       = 0x1000000
O_WRCREAT       = O_WRONLY | O_CREAT | O_TRUNC  // 0x0601

F_GETFD         = 1
F_SETFD         = 2
FD_CLOEXEC      = 1
F_GETFL         = 3
F_SETFL         = 4
F_GETPATH       = 50

LOCK_SH         = 1
LOCK_EX         = 2
LOCK_NB         = 4
LOCK_UN         = 8

// ---- Darwin BSD Socket Constants & SockAddrIn (16 bytes, sin_len + sin_family!) ----
AF_INET         = 2
SOCK_STREAM     = 1
SOCK_DGRAM      = 2
SOL_SOCKET      = 0xffff
SO_REUSEADDR    = 0x0004
SHUT_RD         = 0
SHUT_WR         = 1
SHUT_RDWR       = 2
EINTR           = 4
EIO             = 5
EISDIR          = 21
EINVAL          = 22
ENOSPC          = 28
ERANGE          = 34
ELOOP           = 62
ENAMETOOLONG    = 63

struct SockAddrIn, layout=c
	sin_len:    u8                      // +0  16 on Darwin
	sin_family: u8                      // +1  AF_INET (2)
	sin_port:   u16                     // +2  network byte order (big-endian)
	sin_addr:   u32                     // +4  network byte order (big-endian)
	sin_zero:   u8[8]                   // +8
end
assert SockAddrIn.SIZE == 16
assert SockAddrIn.sin_port == 2
assert SockAddrIn.sin_addr == 4

// ---- Darwin kqueue(2) / kevent(2) Constants & Structs ----
EVFILT_READ     = -1
EVFILT_WRITE    = -2
EVFILT_VNODE    = -4
EVFILT_TIMER    = -7

NOTE_DELETE     = 0x00000001
NOTE_WRITE      = 0x00000002
NOTE_EXTEND     = 0x00000004
NOTE_ATTRIB     = 0x00000008
NOTE_LINK       = 0x00000010
NOTE_RENAME     = 0x00000020
NOTE_REVOKE     = 0x00000040

EV_ADD          = 0x0001
EV_DELETE       = 0x0002
EV_ENABLE       = 0x0004
EV_ONESHOT      = 0x0010
EV_CLEAR        = 0x0020

struct Kevent, layout=c
	ident:  u64                         // +0  fd or timer id
	filter: i16                         // +8  EVFILT_*
	flags:  u16                         // +10 EV_*
	fflags: u32                         // +12 filter-specific flags
	data:   i64                         // +16 bytes readable / timer period (ms default)
	udata:  u64                         // +24 opaque user pointer/tag
end
assert Kevent.SIZE == 32
assert Kevent.filter == 8
assert Kevent.flags == 10
assert Kevent.data == 16
assert Kevent.udata == 24

struct Timespec, layout=c
	tv_sec:  i64                        // +0
	tv_nsec: i64                        // +8
end
assert Timespec.SIZE == 16

// ---- Darwin XNU ulock_wait / ulock_wake Constants (futex equivalent) ----
UL_COMPARE_AND_WAIT = 1
ULF_WAKE_ALL        = 0x00000100
ULF_NO_ERRNO        = 0x01000000

// ---- Darwin stat64 (144B) & dirent64 header (21B) Constants ----
STAT64_SIZE         = 144
STAT64_OFF_MODE     = 4                 // u16 st_mode
STAT64_OFF_MTIME    = 48                // Timespec st_mtimespec
STAT64_OFF_SIZE     = 96                // i64 st_size

struct DarwinStat, layout=c
	st_dev:        i32
	st_mode:       u16
	st_nlink:      u16
	st_ino:        u64
	st_uid:        u32
	st_gid:        u32
	st_rdev:       i32
	_pad:          u32
	st_atime:      i64
	st_atime_nsec: i64
	st_mtime:      i64
	st_mtime_nsec: i64
	st_ctime:      i64
	st_ctime_nsec: i64
	st_birthtime:  i64
	st_birthtime_nsec: i64
	st_size:       i64
	st_blocks:     i64
	st_blksize:    i32
	st_flags:      u32
	st_gen:        u32
	st_lspare:     i32
	st_qspare:     i64[2]
end
assert DarwinStat.SIZE == STAT64_SIZE
assert DarwinStat.ALIGN == 8
assert DarwinStat.st_dev == 0
assert DarwinStat.st_mode == STAT64_OFF_MODE
assert DarwinStat.st_nlink == 6
assert DarwinStat.st_ino == 8
assert DarwinStat.st_uid == 16
assert DarwinStat.st_gid == 20
assert DarwinStat.st_atime == 32
assert DarwinStat.st_atime_nsec == 40
assert DarwinStat.st_mtime == STAT64_OFF_MTIME
assert DarwinStat.st_mtime_nsec == 56
assert DarwinStat.st_ctime == 64
assert DarwinStat.st_ctime_nsec == 72
assert DarwinStat.st_size == STAT64_OFF_SIZE

S_IFMT              = 0xf000
S_IFIFO             = 0x1000
S_IFDIR             = 0x4000
S_IFREG             = 0x8000
S_IFLNK             = 0xa000

SEEK_SET            = 0
SEEK_CUR            = 1
SEEK_END            = 2

DT_UNKNOWN          = 0
DT_DIR              = 4
DT_REG              = 8
DT_LNK              = 10

DIRENT64_OFF_INO     = 0                // u64 d_ino
DIRENT64_OFF_SEEKOFF = 8                // u64 d_seekoff
DIRENT64_OFF_RECLEN  = 16               // u16 d_reclen
DIRENT64_OFF_NAMLEN  = 18               // u16 d_namlen
DIRENT64_OFF_TYPE    = 20               // u8  d_type
DIRENT64_OFF_NAME    = 21               // char d_name[]

PROT_NONE       = 0
PROT_READ       = 1
PROT_WRITE      = 2
PROT_EXEC       = 4

MAP_SHARED      = 0x0001
MAP_PRIVATE     = 0x0002
MAP_FIXED       = 0x0010
MAP_ANON        = 0x1000
MAP_JIT         = 0x0800
MAP_PRIV_ANON   = MAP_PRIVATE | MAP_ANON        // 0x1002

PROC_INFO_CALL_PIDINFO   = 2
PROC_PIDPATHINFO         = 11
PROC_PIDPATHINFO_SIZE    = 1024
PROC_PIDPATHINFO_MAXSIZE = 4096

