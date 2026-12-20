// std/abi/sandbox.asm — Layer 0: Linux seccomp-bpf & Landlock UAPI Constants & Structs (0 bytes emitted)
// Verified against /usr/include/linux/{seccomp.h,filter.h,audit.h,landlock.h}.
// Dependencies: none (genuinely freestanding)

module_version 1, 0, 0

// ---- prctl & seccomp-bpf ----
PR_SET_NO_NEW_PRIVS      = 0x26
SECCOMP_SET_MODE_STRICT  = 0x0
SECCOMP_SET_MODE_FILTER  = 0x1
SECCOMP_RET_KILL_PROCESS = 0x80000000
SECCOMP_RET_KILL_THREAD  = 0x00000000
SECCOMP_RET_TRAP         = 0x00030000
SECCOMP_RET_ERRNO        = 0x00050000
SECCOMP_RET_ALLOW        = 0x7FFF0000

AUDIT_ARCH_X86_64  = 0xC000003E
AUDIT_ARCH_AARCH64 = 0xC00000B7

BPF_LD  = 0x00
BPF_W   = 0x00
BPF_ABS = 0x20
BPF_JMP = 0x05
BPF_JEQ = 0x10
BPF_K   = 0x00
BPF_RET = 0x06

SECCOMP_DATA_NR_OFF   = 0
SECCOMP_DATA_ARCH_OFF = 4

struct SockFilter, layout=c
	code: u16
	jt:   u8
	jf:   u8
	k:    u32
end
assert SockFilter.SIZE == 8

struct SockFprog, layout=c
	len:    u16
	pad0:   u16
	pad1:   u32
	filter: u64
end
assert SockFprog.SIZE == 16

// ---- Landlock LSM UAPI ----
LANDLOCK_ACCESS_FS_EXECUTE     = 1 << 0
LANDLOCK_ACCESS_FS_WRITE_FILE  = 1 << 1
LANDLOCK_ACCESS_FS_READ_FILE   = 1 << 2
LANDLOCK_ACCESS_FS_READ_DIR    = 1 << 3
LANDLOCK_ACCESS_FS_REMOVE_DIR  = 1 << 4
LANDLOCK_ACCESS_FS_REMOVE_FILE = 1 << 5
LANDLOCK_ACCESS_FS_MAKE_CHAR   = 1 << 6
LANDLOCK_ACCESS_FS_MAKE_DIR    = 1 << 7
LANDLOCK_ACCESS_FS_MAKE_REG    = 1 << 8
LANDLOCK_ACCESS_FS_MAKE_SOCK   = 1 << 9
LANDLOCK_ACCESS_FS_MAKE_FIFO   = 1 << 10
LANDLOCK_ACCESS_FS_MAKE_BLOCK  = 1 << 11
LANDLOCK_ACCESS_FS_MAKE_SYM    = 1 << 12
LANDLOCK_RULE_PATH_BENEATH     = 1

struct LandlockRulesetAttr, layout=c
	handled_access_fs:  u64
	handled_access_net: u64
	scoped:             u64
end
assert LandlockRulesetAttr.SIZE == 24

struct LandlockPathBeneathAttr, packed
	allowed_access: u64
	parent_fd:      i32
end
assert LandlockPathBeneathAttr.SIZE == 12
