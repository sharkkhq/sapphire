// tools/defogger/target/linux/abi/ptrace_x64.asm — Layer 0: Linux x86-64 ptrace & wait4 ABI (0 bytes emitted)
// Dependencies: none
// Verified against docs/defogger/research/cpu-debug.md §§5-6

// ---- x86-64 Syscall Numbers (ptrace/process/memory) ----
SYS_FORK             = 57
SYS_EXECVE           = 59
SYS_WAIT4            = 61
SYS_KILL             = 62
SYS_PTRACE           = 101
SYS_TGKILL           = 234
SYS_PERF_EVENT_OPEN  = 298
SYS_PROCESS_VM_READV = 310

// ---- ptrace Requests ----
PTRACE_TRACEME       = 0
PTRACE_PEEKTEXT      = 1
PTRACE_PEEKDATA      = 2
PTRACE_PEEKUSER      = 3
PTRACE_POKETEXT      = 4
PTRACE_POKEDATA      = 5
PTRACE_POKEUSER      = 6
PTRACE_CONT          = 7
PTRACE_KILL          = 8
PTRACE_SINGLESTEP    = 9
PTRACE_ATTACH        = 16
PTRACE_DETACH        = 17
PTRACE_SETOPTIONS    = 0x4200
PTRACE_GETEVENTMSG   = 0x4201
PTRACE_GETSIGINFO    = 0x4202
PTRACE_SETSIGINFO    = 0x4203
PTRACE_GETREGSET     = 0x4204
PTRACE_SETREGSET     = 0x4205
PTRACE_SEIZE         = 0x4206
PTRACE_INTERRUPT     = 0x4207
PTRACE_LISTEN        = 0x4208

// ---- ptrace Options ----
PTRACE_O_TRACESYSGOOD = 0x000001
PTRACE_O_TRACEFORK    = 0x000002
PTRACE_O_TRACEVFORK   = 0x000004
PTRACE_O_TRACECLONE   = 0x000008
PTRACE_O_TRACEEXEC    = 0x000010
PTRACE_O_TRACEEXIT    = 0x000040
PTRACE_O_EXITKILL     = 0x100000

// ---- ptrace Events (status >> 16) ----
PTRACE_EVENT_FORK     = 1
PTRACE_EVENT_VFORK    = 2
PTRACE_EVENT_CLONE    = 3
PTRACE_EVENT_EXEC     = 4
PTRACE_EVENT_VFORK_DONE = 5
PTRACE_EVENT_EXIT     = 6
PTRACE_EVENT_SECCOMP  = 7
PTRACE_EVENT_STOP     = 128

// ---- wait4 Options ----
WNOHANG               = 1
WUNTRACED             = 2
__WALL                = 0x40000000

// ---- Signals ----
SIGINT                = 2
SIGILL                = 4
SIGTRAP               = 5
SIGABRT               = 6
SIGBUS                = 7
SIGFPE                = 8
SIGKILL               = 9
SIGSEGV               = 11
SIGCHLD               = 17
SIGCONT               = 18
SIGSTOP               = 19

// ---- siginfo_t Offsets & Codes ----
SIGINFO_SIZE          = 128
SIGINFO_SIGNUM        = 0
SIGINFO_ERRNO         = 4
SIGINFO_CODE          = 8
SIGINFO_SENDER_PID    = 16
SI_TKILL              = -6
SIGINFO_PERF_DATA     = 24
SI_KERNEL             = 0x80
TRAP_BRKPT            = 1
TRAP_TRACE            = 2
TRAP_HWBKPT           = 4
TRAP_PERF             = 6

// ---- perf_event_open Breakpoint Constants ----
PERF_TYPE_BREAKPOINT  = 5
PERF_FLAG_FD_CLOEXEC  = 8
HW_BREAKPOINT_W       = 2
HW_BREAKPOINT_RW      = 3

// ---- Regset Note Types ----
NT_PRSTATUS           = 1
NT_PRFPREG            = 2
NT_X86_XSTATE         = 0x202

// ---- Linux x86-64 struct user_regs_struct (27 u64 = 216 bytes) ----
struct UserRegsX64
    r15:      u64               // +0
    r14:      u64               // +8
    r13:      u64               // +16
    r12:      u64               // +24
    rbp:      u64               // +32
    rbx:      u64               // +40
    r11:      u64               // +48
    r10:      u64               // +56
    r9:       u64               // +64
    r8:       u64               // +72
    rax:      u64               // +80
    rcx:      u64               // +88
    rdx:      u64               // +96
    rsi:      u64               // +104
    rdi:      u64               // +112
    orig_rax: u64               // +120
    rip:      u64               // +128
    cs:       u64               // +136
    eflags:   u64               // +144
    rsp:      u64               // +152
    ss:       u64               // +160
    fs_base:  u64               // +168
    gs_base:  u64               // +176
    ds:       u64               // +184
    es:       u64               // +192
    fs:       u64               // +200
    gs:       u64               // +208
end
assert UserRegsX64.SIZE == 216
assert UserRegsX64.rax == 80
assert UserRegsX64.rip == 128
assert UserRegsX64.eflags == 144
assert UserRegsX64.rsp == 152
assert UserRegsX64.fs_base == 168
assert UserRegsX64.gs == 208

// ---- Linux x86-64 struct user debug register offsets ----
USER_DR0_OFF          = 848
USER_DR1_OFF          = 856
USER_DR2_OFF          = 864
USER_DR3_OFF          = 872
USER_DR6_OFF          = 896
USER_DR7_OFF          = 904

DR6_BASELINE          = 0xFFFF0FF0
DR7_BASELINE          = 0x400

// ---- XSAVE Legacy & Header Offsets ----
XSAVE_MXCSR_OFF       = 24
XSAVE_XMM_OFF         = 160
XSAVE_HEADER_OFF      = 512
XSAVE_XSTATE_BV_OFF   = 512
XSAVE_XCOMP_BV_OFF    = 520
