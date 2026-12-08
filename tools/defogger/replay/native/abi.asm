// tools/defogger/replay/native/abi.asm — Layer 0: Native rr-style record/replay ABI & formats (0 bytes emitted)
// Dependencies: tools/defogger/target/linux/abi/ptrace_x64.asm

import "defogger/target/linux/abi/ptrace_x64.asm" as pt

// ---- Linux x86-64 Syscall Numbers ----
SYS_READ             = 0
SYS_WRITE            = 1
SYS_CLOSE            = 3
SYS_FSTAT            = 5
SYS_POLL             = 7
SYS_LSEEK            = 8
SYS_MMAP             = 9
SYS_MPROTECT         = 10
SYS_MUNMAP           = 11
SYS_BRK              = 12
SYS_RT_SIGACTION     = 13
SYS_RT_SIGPROCMASK   = 14
SYS_RT_SIGRETURN     = 15
SYS_IOCTL            = 16
SYS_ACCESS           = 21
SYS_PIPE             = 22
SYS_SCHED_YIELD      = 24
SYS_MREMAP           = 25
SYS_MADVISE          = 28
SYS_SHMGET           = 29
SYS_SHMAT            = 30
SYS_DUP              = 32
SYS_DUP2             = 33
SYS_NANOSLEEP        = 35
SYS_ALARM            = 37
SYS_SETITIMER        = 38
SYS_GETPID           = 39
SYS_SOCKETPAIR       = 53
SYS_CLONE            = 56
SYS_FORK             = 57
SYS_VFORK            = 58
SYS_EXECVE           = 59
SYS_EXIT             = 60
SYS_WAIT4            = 61
SYS_UNAME            = 63
SYS_FCNTL            = 72
SYS_FTRUNCATE        = 77
SYS_GETUID           = 102
SYS_GETGID           = 104
SYS_GETEUID          = 107
SYS_GETEGID          = 108
SYS_GETPPID          = 110
SYS_PERSONALITY      = 135
SYS_PRCTL            = 157
SYS_ARCH_PRCTL       = 158
SYS_GETTID           = 186
SYS_FUTEX            = 202
SYS_GETDENTS64       = 217
SYS_SET_TID_ADDRESS  = 218
SYS_CLOCK_GETTIME    = 228
SYS_CLOCK_NANOSLEEP  = 230
SYS_EXIT_GROUP       = 231
SYS_EPOLL_WAIT       = 232
SYS_EPOLL_CTL        = 233
SYS_WAITID           = 247
SYS_OPENAT           = 257
SYS_MKDIRAT          = 258
SYS_NEWFSTATAT       = 262
SYS_READLINKAT       = 267
SYS_FACCESSAT        = 269
SYS_PPOLL            = 271
SYS_EPOLL_PWAIT      = 281
SYS_EPOLL_CREATE1    = 291
SYS_DUP3             = 292
SYS_PIPE2            = 293
SYS_PRLIMIT64        = 302
SYS_PROCESS_VM_WRITEV = 311
SYS_GETRANDOM        = 318
SYS_MEMFD_CREATE     = 319
SYS_RSEQ             = 334
SYS_IO_URING_SETUP   = 425
SYS_IO_URING_ENTER   = 426
SYS_IO_URING_REGISTER = 427
SYS_CLONE3           = 435

// ---- Clone / Futex / mremap / open / socket / rseq / io_uring flags ----
CLONE_VM             = 0x00000100
CLONE_FILES          = 0x00000400
CLONE_VFORK          = 0x00004000
CLONE_THREAD         = 0x00010000
AF_UNIX              = 1
FUTEX_WAIT           = 0
FUTEX_WAKE           = 1
FUTEX_CMD_MASK       = 0x7f
MREMAP_MAYMOVE       = 1
MREMAP_FIXED         = 2
O_EXCL               = 0x00000080
O_CLOEXEC            = 0x00080000
AT_SYSINFO_EHDR      = 33
RSEQ_FLAG_UNREGISTER = 1

// ---- io_uring ABI constants ----
IORING_SETUP_IOPOLL     = 0x00000001
IORING_SETUP_SQPOLL     = 0x00000002
IORING_OFF_SQ_RING      = 0
IORING_OFF_CQ_RING      = 0x08000000
IORING_OFF_SQES         = 0x10000000
IORING_PARAMS_SIZE      = 120
IORING_OP_NOP           = 0
IORING_OP_TIMEOUT       = 11
IORING_OP_OPENAT        = 18
IORING_OP_CLOSE         = 19
IORING_OP_READ          = 22
IORING_OP_WRITE         = 23
IORING_MAX_RINGS        = 4
IORING_MAX_PENDING      = 32

// ---- Ptrace Extensions (not in ptrace_x64.asm) ----
PTRACE_O_TRACEVFORKDONE = 0x000020

// ---- Personality / prctl / arch_prctl Constants ----
ADDR_NO_RANDOMIZE    = 0x00040000
PR_SET_TSC           = 26
PR_TSC_ENABLE        = 1
PR_TSC_SIGSEGV       = 2
ARCH_SET_FS          = 0x1002
ARCH_GET_FS          = 0x1003
ARCH_SET_CPUID       = 0x1012

// ---- Ptrace Extensions (not in ptrace_x64.asm) ----
PTRACE_SYSCALL          = 24
PTRACE_SYSEMU           = 31
PTRACE_SYSEMU_SINGLESTEP = 32

// ---- Extra Signals ----
SIGUSR1              = 10
SIGUSR2              = 12
SIGALRM              = 14
SIGTERM              = 15
SIGSTKFLT            = 16
SIGVTALRM            = 26
SIGPROF              = 27
SIGIO                = 29
SIGSYS               = 31

// ---- ioctl / fcntl Constants ----
TCGETS               = 0x5401
F_GETFD              = 1
F_GETFL              = 3
F_SETFL              = 4
F_SETSIG             = 10
F_SETOWN_EX          = 15
F_OWNER_TID          = 0
O_ASYNC              = 0x2000

// ---- Perf Constants (Zen 4 Retired Conditional Branches, cpu-debug.md §1.3, §5.7) ----
PERF_TYPE_RAW        = 4
PERF_RCB_CONFIG      = 0x5100D1
PERF_ATTR_SIZE       = 128
PERF_READ_FMT_TIME   = 3            // TOTAL_TIME_ENABLED (1) | TOTAL_TIME_RUNNING (2)
PERF_FLAG_BASE       = 0x65         // disabled(0) | pinned(2) | exclude_kernel(5) | exclude_hv(6)
PERF_BIT_REMOVE_EXEC = 36
PERF_BIT_SIGTRAP     = 37
PERF_IOC_ENABLE      = 0x2400
PERF_IOC_DISABLE     = 0x2401
PERF_IOC_RESET       = 0x2403
PERF_IOC_PERIOD      = 0x40082404

// ---- Skid Margin & Multi-Thread Preemption Quantum ----
// rr uses 10,000 nominal skid allowance on Zen 4; we stop at least SKID_MARGIN branches early.
RR_SKID_MARGIN       = 10000
RR_PREEMPT_QUANTUM   = 50000        // RCBs per thread timeslice when >1 thread is runnable
RR_MAX_THREADS       = 16
RR_MAX_OWNED_FDS     = 64

// ---- Syscall Classification ----
SYSCALL_REFUSE       = -1
SYSCALL_EMULATE      = 0
SYSCALL_EXEC_REPLAY  = 1

// ---- FD Classification & Blocked Reasons ----
FD_KIND_EXTERNAL     = 0
FD_KIND_EXCL_FILE    = 1            // openat(O_CREAT|O_EXCL): exclusive to recorded tree
FD_KIND_EXCL_MEMFD   = 2            // memfd_create: executed on replay for cross-process MAP_SHARED
FD_KIND_INTERNAL_IPC = 3            // pipe/pipe2/socketpair(AF_UNIX): executed on replay
FD_KIND_IO_URING     = 4            // io_uring_setup fd: ring mmaps emulated on replay

BLOCK_NONE           = 0
BLOCK_FUTEX          = 1
BLOCK_IPC_READ       = 2
BLOCK_WAIT           = 3
BLOCK_VFORK          = 4

// ---- Replay Event Types ----
RR_EV_EXEC           = 1
RR_EV_SYSCALL        = 2
RR_EV_SIGNAL         = 3
RR_EV_RDTSC          = 4
RR_EV_RDTSCP         = 5
RR_EV_CPUID          = 6
RR_EV_EXIT           = 7
RR_EV_SCHED          = 8            // preemption / scheduling decision at (tid, rcb_count, rip)
RR_EV_VFORK_START    = 9            // parent paused at PTRACE_EVENT_VFORK; aux0 = child rec_tid

// ---- Record Flags ----
RR_FLAG_EXEC_SYSCALL = 0x0001
RR_FLAG_MMAP_FILE    = 0x0002
RR_FLAG_MEM_STREAMED = 0x0004       // mem_len > 256 KiB; payload streamed in following KTR_CHUNK_BLOBs
RR_FLAG_MMAP_SHARED  = 0x0008       // exclusive MAP_SHARED mapping
RR_FLAG_RSEQ_ABORT   = 0x0010       // signal/preempt aborted an active rseq_cs; aux1 = pre-abort RIP
RR_FLAG_IO_URING_ENTER = 0x0020     // payload is packed (u64 n, {u64 addr, u64 len, u8 data[]}[n])
RR_FLAG_MMAP_MEMFD   = 0x0040       // MAP_SHARED backed by live memfd on replay (do not force MAP_ANONYMOUS)
RR_FLAG_IPC_FD       = 0x0080       // syscall operates on live rec_fd->live_fd mapped FD on replay

// ---- Manifest Magic & Version ----
RR_MANIFEST_MAGIC    = 0x3152524B   // "KRR1"
RR_MANIFEST_VERSION  = 1
RR_MAX_PATH          = 256
RR_MAX_ARGV_BYTES    = 4096

// ---- RrManifest (448 bytes fixed header; followed in manifest.bin by argv_bytes of NUL-separated args) ----
struct RrManifest
    magic:           u32            // +0
    version:         u32            // +4
    rcb_config:      u64            // +8
    cpuid_faulting:  u32            // +16
    flags:           u32            // +20
    total_events:    u64            // +24
    syscall_count:   u64            // +32
    signal_count:    u64            // +40
    rdtsc_count:     u64            // +48
    cpuid_count:     u64            // +56
    exit_status:     i32            // +64
    exit_signal:     i32            // +68
    record_ns:       u64            // +72
    initial_rip:     u64            // +80
    initial_rsp:     u64            // +88
    final_rcb:       u64            // +96
    maps_crc32c:     u32            // +104
    prog_path_len:   u32            // +108
    argc:            u32            // +112
    argv_bytes:      u32            // +116
    bin_sha256:      u8[32]         // +120
    prog_path:       u8[256]        // +152
    proc_count:      u32            // +408 number of recorded processes/tasks
    reserved:        u8[32]         // +412
    manifest_crc32c: u32            // +444 (CRC32C over bytes [0..444))
end
assert RrManifest.SIZE == 448
assert RrManifest.manifest_crc32c == 444

// ---- RrRecordHdr (288 bytes; stored in KTR_CHUNK_NONDET_INPUT followed by mem_len bytes unless streamed) ----
struct RrRecordHdr
    ev_index:        u64            // +0
    ev_type:         u32            // +8
    flags:           u32            // +12
    rcb_count:       u64            // +16
    syscall_nr:      i64            // +24 (or signal number for RR_EV_SIGNAL)
    aux0:            u64            // +32 (syscall rax / rdtsc u64 / cpuid eax|ebx / si_code)
    aux1:            u64            // +40 (mem_out_addr / rdtscp rcx / cpuid ecx|edx)
    mem_len:         u64            // +48 (trailing or streamed payload byte count)
    regs:            u8[216]        // +56 (UserRegsX64)
    xstate_crc32c:   u32            // +272 CRC32C of XMM/YMM/ZMM + MXCSR vector state
    mxcsr:           u32            // +276 architectural MXCSR register
    tid:             u32            // +280 thread ID owning this event
    stream_chunks:   u32            // +284 number of following KTR_CHUNK_BLOBs if RR_FLAG_MEM_STREAMED
end
assert RrRecordHdr.SIZE == 288
assert RrRecordHdr.regs == 56

// ---- Per-Task (Process/Thread) State (128 bytes, used in both RrRecState and RrRepState) ----
struct RrThread
    tid:             i64            // +0  live Linux TID/PID
    rec_tid:         i64            // +8  recorded Linux TID/PID
    perf_fd:         i64            // +16 per-task pinned RCB perf fd
    base_rcb:        u64            // +24 accumulated RCB count across overflow counter resets
    cur_rcb:         u64            // +32 latest RCB count
    alive:           u32            // +40 1=alive, 0=exited
    in_syscall:      u32            // +44 1=inside syscall (record)
    blocked:         u32            // +48 BLOCK_NONE/FUTEX/IPC_READ/WAIT/VFORK
    after_sysemu:    u32            // +52 (replay)
    sig_to_deliver:  i32            // +56 pending signal to inject on next resume
    cur_sc_class:    i32            // +60 syscall class (record)
    rseq_addr:       u64            // +64 virtual rseq struct address (0 if unregistered)
    rseq_sig:        u32            // +72 rseq abort signature
    parent_tidx:     i32            // +76 parent task index (-1 for root)
    tgid:            i64            // +80 live process TGID
    rec_tgid:        i64            // +88 recorded process TGID
    is_vfork_child:  u32            // +96 1 if parent is blocked in BLOCK_VFORK waiting for us
    cur_sc_nr:       i32            // +100 saved syscall number while blocked in kernel
    _pad:            u8[24]         // +104..128
end
assert RrThread.SIZE == 128

// ---- Saved Syscall Entry Args for Blocked Tasks (48 bytes per task) ----
struct RrBlkArgs
    orig_rax:        u64            // +0
    rdi:             u64            // +8
    rsi:             u64            // +16
    rdx:             u64            // +24
    r10:             u64            // +32
    sc_flags:        u64            // +40
end
assert RrBlkArgs.SIZE == 48

// ---- io_uring Pending READ Op (32 bytes) ----
struct RrIoUringPending
    active:          u32            // +0
    opcode:          u32            // +4
    user_data:       u64            // +8
    buf_addr:        u64            // +16
    buf_len:         u64            // +24
end
assert RrIoUringPending.SIZE == 32

// ---- io_uring Ring Metadata (128 bytes + 32*32B pending = 1152 bytes) ----
struct RrIoUring
    active:          u32            // +0
    ring_fd:         i32            // +4
    owner_tidx:      u32            // +8
    sq_entries:      u32            // +12
    cq_entries:      u32            // +16
    sq_mask:         u32            // +20
    cq_mask:         u32            // +24
    sq_off_head:     u32            // +28
    sq_off_tail:     u32            // +32
    sq_off_array:    u32            // +36
    cq_off_head:     u32            // +40
    cq_off_tail:     u32            // +44
    cq_off_cqes:     u32            // +48
    last_cq_tail:    u32            // +52
    sq_ring_addr:    u64            // +56
    sq_ring_len:     u64            // +64
    cq_ring_addr:    u64            // +72
    cq_ring_len:     u64            // +80
    sqes_addr:       u64            // +88
    sqes_len:        u64            // +96
    entry_sq_head:   u32            // +104
    entry_cq_tail:   u32            // +108
    _pad:            u8[16]         // +112..128
    pending:         u8[1024]       // +128 (32 * RrIoUringPending)
end
assert RrIoUring.SIZE == 1152

// ---- Perf Read Buffer (24 bytes for read_format=3) ----
struct PerfReadVal
    value:           u64            // +0
    time_enabled:    u64            // +8
    time_running:    u64            // +16
end
assert PerfReadVal.SIZE == 24

// ---- Replay Skid Statistics ----
struct RrSkidStats
    samples:         u64            // +0
    min_skid:        i64            // +8
    max_skid:        i64            // +16
    sum_skid:        i64            // +24
end
assert RrSkidStats.SIZE == 32
