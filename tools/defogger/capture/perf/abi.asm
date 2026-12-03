// tools/defogger/capture/perf/abi.asm — Layer 0: Linux perf_event_open ABI, AMD Zen 4 PMC/IBS/LBR constants
// Emits 0 bytes on import. Zero OS calls.
// References: Linux include/uapi/linux/perf_event.h, AMD PPR Family 19h (pub 55901),
//             docs/defogger/research/cpu-debug.md §1.2-1.3, §5.7, §7.

if_arch x86
    bits 64
end

// ---- Syscall Numbers (Linux x86-64) ----
SYS_READ            = 0
SYS_WRITE           = 1
SYS_CLOSE           = 3
SYS_POLL            = 7
SYS_MMAP            = 9
SYS_MUNMAP          = 11
SYS_IOCTL           = 16
SYS_FORK            = 57
SYS_EXECVE          = 59
SYS_EXIT            = 60
SYS_WAIT4           = 61
SYS_KILL            = 62
SYS_PTRACE          = 101
SYS_CLOCK_GETTIME   = 228
SYS_OPENAT          = 257
SYS_PIPE2           = 293
SYS_PERF_EVENT_OPEN = 298

// ---- Clock IDs ----
LINUX_CLOCK_MONOTONIC = 1
CLOCK_MONOTONIC_ID    = 1
CLOCK_TSC_ID          = 2

// ---- mmap / open / wait / ptrace constants ----
PROT_READ       = 1
PROT_WRITE      = 2
MAP_SHARED      = 1
MAP_PRIVATE     = 2
MAP_ANONYMOUS   = 0x20
AT_FDCWD        = -100
O_RDONLY        = 0
O_CLOEXEC       = 0x80000
WNOHANG         = 1
PTRACE_TRACEME  = 0
PTRACE_CONT     = 7
PTRACE_DETACH   = 17
PTRACE_SETOPTIONS  = 0x4200
PTRACE_GETEVENTMSG = 0x4201
PTRACE_O_TRACECLONE = 0x00000008
PTRACE_EVENT_CLONE  = 3
WAIT_WALL       = 0x40000000
SIGTRAP         = 5
SIGKILL         = 9
SIGSTOP         = 19
ECHILD          = 10

PERF_MAX_THREADS    = 16
PERF_LOAD_BIAS_MAGIC = 0x42444C50  // "PLDB"

// ---- perf_event_open flags ----
PERF_FLAG_FD_CLOEXEC = 8

// ---- perf_type_id ----
PERF_TYPE_HARDWARE   = 0
PERF_TYPE_SOFTWARE   = 1
PERF_TYPE_TRACEPOINT = 2
PERF_TYPE_HW_CACHE   = 3
PERF_TYPE_RAW        = 4
PERF_TYPE_BREAKPOINT = 5

// ---- perf_hw_id (generic hardware events) ----
PERF_COUNT_HW_CPU_CYCLES              = 0
PERF_COUNT_HW_INSTRUCTIONS            = 1
PERF_COUNT_HW_CACHE_REFERENCES        = 2
PERF_COUNT_HW_CACHE_MISSES            = 3
PERF_COUNT_HW_BRANCH_INSTRUCTIONS     = 4
PERF_COUNT_HW_BRANCH_MISSES           = 5
PERF_COUNT_HW_BUS_CYCLES              = 6
PERF_COUNT_HW_STALLED_CYCLES_FRONTEND = 7
PERF_COUNT_HW_STALLED_CYCLES_BACKEND  = 8
PERF_COUNT_HW_REF_CPU_CYCLES          = 9

// ---- AMD Family 19h (Zen 4, model 61h / PPR 55901) Raw Core PMC Events ----
// Core raw config layout: event[7:0] = config[7:0], umask[7:0] = config[15:8], event[11:8] = config[35:32]
AMD_EVT_CYCLES         = 0x0076     // LsNotHaltedCyc: cycles not in halt (sysfs cpu-cycles)
AMD_EVT_INSTRUCTIONS   = 0x00C0     // ExRetInstr: retired instructions (sysfs instructions)
AMD_EVT_BRANCHES       = 0x00C2     // ExRetBrn: retired branches (sysfs branch-instructions)
AMD_EVT_BRANCH_MISSES  = 0x00C3     // ExRetBrnMisp: retired mispredicted branches (sysfs branch-misses)
AMD_EVT_RCB            = 0x00D1     // ExRetCond: retired conditional branches (rr exact clock)
AMD_EVT_L1D_MISS       = 0xFF60     // L2CacheReqStat (umask 0xFF): L2 requests from L1 misses (sysfs cache-references)
AMD_EVT_L2_MISS        = 0x0964     // CoreToL2CacheableRequestAccessStatus (umask 0x09): L2 misses (sysfs cache-misses)
AMD_EVT_L3_MISS_DRAM   = 0x0844     // LsAnyFillsFromSys (umask 0x08): DRAM/IO fills (L3 misses)
AMD_EVT_STALL_FE       = 0x00A9     // DeNoDispatchPerSlot.NoOpsFromFrontend (sysfs stalled-cycles-frontend)
AMD_EVT_STALL_BE       = 0xF7AE     // DeNoDispatchPerSlot.BackendStalls (umask 0xF7): dispatch backend stalls

// ---- perf_event_sample_format bits ----
PERF_SAMPLE_IP           = 0x0001
PERF_SAMPLE_TID          = 0x0002
PERF_SAMPLE_TIME         = 0x0004
PERF_SAMPLE_ADDR         = 0x0008
PERF_SAMPLE_READ         = 0x0010
PERF_SAMPLE_CALLCHAIN    = 0x0020
PERF_SAMPLE_ID           = 0x0040
PERF_SAMPLE_CPU          = 0x0080
PERF_SAMPLE_PERIOD       = 0x0100
PERF_SAMPLE_RAW          = 0x0400
PERF_SAMPLE_BRANCH_STACK = 0x0800

// ---- perf_event_read_format bits ----
PERF_FORMAT_TOTAL_TIME_ENABLED = 1
PERF_FORMAT_TOTAL_TIME_RUNNING = 2
PERF_FORMAT_ID                 = 4
PERF_FORMAT_GROUP              = 8
PERF_FORMAT_LOST               = 16

// ---- perf_event_attr.flags bit masks ----
PERF_ATTR_DISABLED       = 0x00000001   // bit 0
PERF_ATTR_INHERIT        = 0x00000002   // bit 1
PERF_ATTR_PINNED         = 0x00000004   // bit 2
PERF_ATTR_EXCLUSIVE      = 0x00000008   // bit 3
PERF_ATTR_EXCLUDE_USER   = 0x00000010   // bit 4
PERF_ATTR_EXCLUDE_KERNEL = 0x00000020   // bit 5
PERF_ATTR_EXCLUDE_HV     = 0x00000040   // bit 6
PERF_ATTR_FREQ           = 0x00000400   // bit 10
PERF_ATTR_ENABLE_ON_EXEC = 0x00001000   // bit 12
PERF_ATTR_USE_CLOCKID    = 0x02000000   // bit 25

// ---- perf_branch_sample_type bits ----
PERF_SAMPLE_BRANCH_USER       = 0x0001
PERF_SAMPLE_BRANCH_KERNEL     = 0x0002
PERF_SAMPLE_BRANCH_ANY        = 0x0008
PERF_SAMPLE_BRANCH_ANY_CALL   = 0x0010
PERF_SAMPLE_BRANCH_ANY_RETURN = 0x0020
PERF_SAMPLE_BRANCH_IND_CALL   = 0x0040
PERF_SAMPLE_BRANCH_COND       = 0x0400

// ---- perf_event_type (ring buffer record types) ----
PERF_RECORD_MMAP       = 1
PERF_RECORD_LOST       = 2
PERF_RECORD_COMM       = 3
PERF_RECORD_EXIT       = 4
PERF_RECORD_THROTTLE   = 5
PERF_RECORD_UNTHROTTLE = 6
PERF_RECORD_FORK       = 7
PERF_RECORD_READ       = 8
PERF_RECORD_SAMPLE     = 9

// ---- perf ioctl commands ----
PERF_EVENT_IOC_ENABLE  = 0x2400
PERF_EVENT_IOC_DISABLE = 0x2401
PERF_EVENT_IOC_RESET   = 0x2403
PERF_EVENT_IOC_PERIOD  = 0x40082404
PERF_IOC_FLAG_GROUP    = 1

// ---- perf_event_mmap_page offsets ----
MMAP_DATA_HEAD   = 1024
MMAP_DATA_TAIL   = 1032
MMAP_DATA_OFFSET = 1040
MMAP_DATA_SIZE   = 1048

// ---- perf_event_attr (128 bytes, Linux UAPI v5+) ----
struct PerfEventAttr
    type:               u32     // 0
    size:               u32     // 4
    config:             u64     // 8
    sample_period:      u64     // 16
    sample_type:        u64     // 24
    read_format:        u64     // 32
    flags:              u64     // 40
    wakeup_events:      u32     // 48
    bp_type:            u32     // 52
    config1:            u64     // 56
    config2:            u64     // 64
    branch_sample_type: u64     // 72
    sample_regs_user:   u64     // 80
    sample_stack_user:  u32     // 88
    clockid:            i32     // 92
    sample_regs_intr:   u64     // 96
    aux_watermark:      u32     // 104
    sample_max_stack:   u16     // 108
    reserved_2:         u16     // 110
    aux_sample_size:    u32     // 112
    reserved_3:         u32     // 116
    sig_data:           u64     // 120
end
assert PerfEventAttr.SIZE == 128
assert PerfEventAttr.flags == 40
assert PerfEventAttr.config2 == 64
assert PerfEventAttr.branch_sample_type == 72
assert PerfEventAttr.clockid == 92

// ---- Ring Buffer Record Header (8 bytes) ----
struct PerfEventHeader
    type: u32
    misc: u16
    size: u16
end
assert PerfEventHeader.SIZE == 8

// ---- LBR Branch Entry (24 bytes) ----
// flags: bit 0=mispred, bit 1=predicted, bit 2=in_tx, bit 3=abort, bits 4..19=cycles, bits 20..23=type
struct PerfBranchEntry
    from_ip: u64
    to_ip:   u64
    flags:   u64
end
assert PerfBranchEntry.SIZE == 24

LBR_FLAG_MISPRED   = 0x01
LBR_FLAG_PREDICTED = 0x02

// ---- AMD IBS Op Raw Record Offsets (inside PERF_SAMPLE_RAW payload after raw.size u32) ----
// Verified on Zen 4 kernel 7.2.15: raw_size=68 = u32 caps (4B) + 8 x u64 regs (64B)
IBS_OP_RAW_MIN_SIZE = 68
IBS_OP_OFF_CAPS     = 0     // u32 Zen4 IBS capabilities
IBS_OP_OFF_CTL      = 4     // u64 MSR_AMD64_IBSOPCTL
IBS_OP_OFF_RIP      = 12    // u64 MSR_AMD64_IBSOPRIP
IBS_OP_OFF_DATA     = 20    // u64 MSR_AMD64_IBSOPDATA  (bits 0..15 comp_to_ret, 16..31 tag_to_ret, 32..39 br flags)
IBS_OP_OFF_DATA2    = 28    // u64 MSR_AMD64_IBSOPDATA2 (bits 0..2/4 data source: 2=L3/local, 3=DRAM, 4=remote)
IBS_OP_OFF_DATA3    = 36    // u64 MSR_AMD64_IBSOPDATA3 (bit0=LdOp, bit1=StOp, bit7=DcMiss, bit17=LinAdValid, 32..47=DcMissLat)
IBS_OP_OFF_DC_LINAD = 44    // u64 MSR_AMD64_IBSDCLINAD
IBS_OP_OFF_DC_PHYS  = 52    // u64 MSR_AMD64_IBSDCPHYSAD
IBS_OP_OFF_BR_TGT   = 60    // u64 MSR_AMD64_IBSBRTARGET

// IBS_OP_DATA3 bitmasks
IBS_OP_DATA3_LD_OP        = 0x00000001  // bit 0: load op
IBS_OP_DATA3_ST_OP        = 0x00000002  // bit 1: store op
IBS_OP_DATA3_DC_MISS      = 0x00000080  // bit 7: L1 data cache miss
IBS_OP_DATA3_DC_LINAD_VAL = 0x00020000  // bit 17: DC linear address valid
IBS_OP_DATA3_L2_MISS      = 0x00100000  // bit 20: L2 cache miss (Zen4)

// IBS_OP_DATA branch flags (bits 32..39 -> shifted right by 32)
IBS_OP_BR_TAKEN   = 0x08    // bit 35 -> bit 3
IBS_OP_BR_MISP    = 0x10    // bit 36 -> bit 4
IBS_OP_BR_RET     = 0x20    // bit 37 -> bit 5
IBS_OP_BR_FUSE    = 0x80    // bit 39 -> bit 7

// ---- AMD IBS Fetch Raw Record Offsets (raw_size=36 = u32 caps + 4 x u64 regs) ----
IBS_FETCH_RAW_MIN_SIZE = 36
IBS_FETCH_OFF_CAPS     = 0   // u32 caps
IBS_FETCH_OFF_CTL      = 4   // u64 IBS_FETCH_CTL (bits 32..47 fetch latency, bit 50 valid, bit 51 comp, bit 52 IC miss)
IBS_FETCH_OFF_LINAD    = 12  // u64 IBS_FETCH_LINAD
IBS_FETCH_OFF_PHYSAD   = 20  // u64 IBS_FETCH_PHYSAD
IBS_FETCH_OFF_CTL_EXT  = 28  // u64 IBS_FETCH_CTL_EXT

// ---- Proposed Reserved KTR Event Kinds (range 20..27, fits KidxChunkEntry.kind_mask < 32) ----
EVT_PERF_COUNTER   = 20     // pc=counter_id, addr=raw_count, value=time_enabled_ns, aux=time_running_ns
EVT_PERF_IBS_OP    = 21     // pc=op_rip, addr=dc_linad, value=ibs_op_data3, aux=packed(tag_to_ret:16, comp_to_ret:16, data_src:8, br_flags:8, op_flags:16)
EVT_PERF_IBS_FETCH = 22     // pc=fetch_linad, addr=fetch_physad, value=ibs_fetch_ctl, aux=ibs_fetch_ctl_ext
EVT_PERF_LBR       = 23     // pc=from_ip, addr=to_ip, value=branch_flags, aux=packed(sample_seq:32, stack_idx:16, stack_len:16)

// ---- Capture Source IDs ----
SRC_PERF_PMC       = 100
SRC_PERF_LBR       = 101
SRC_PERF_IBS_OP    = 102
SRC_PERF_IBS_FETCH = 103
SRC_PERF_STAT      = 104

// ---- Counting Mode Counter IDs (index in PerfStatGroup) ----
PERF_CNT_CYCLES       = 0
PERF_CNT_INSTRUCTIONS = 1
PERF_CNT_BRANCHES     = 2
PERF_CNT_BRANCH_MISS  = 3
PERF_CNT_L1D_MISS     = 4
PERF_CNT_L2_MISS      = 5
PERF_CNT_L3_MISS_DRAM = 6
PERF_CNT_STALL_FE     = 7
PERF_CNT_STALL_BE     = 8
PERF_CNT_MAX          = 9

// ---- Caller-Owned Counter Entry (64 bytes) ----
struct PerfCounterSlot
    fd:           i64
    perf_id:      u64
    counter_id:   u32
    available:    u32     // 1=opened, 0=unavailable (-errno in raw_value)
    raw_value:    u64
    time_enabled: u64
    time_running: u64
    scaled_value: u64
    multiplexed:  u32     // 1 if time_running < time_enabled
    group_idx:    u32     // 0=primary group, 1=secondary group
end
assert PerfCounterSlot.SIZE == 64

// ---- Caller-Owned Stat Group State (592 bytes) ----
struct PerfStatGroup
    count:      u32
    reserved:   u32
    leader0_fd: i64
    leader1_fd: i64
    slots:      u8[576]   // 9 * PerfCounterSlot (9 * 64 = 576)
end
assert PerfStatGroup.SIZE == 600

// ---- Caller-Owned Mmap Ring Reader State (88 bytes) ----
struct PerfRing
    fd:           i64
    mmap_base:    u64
    mmap_len:     u64
    data_off:     u64
    data_size:    u64
    data_mask:    u64
    sample_type:  u64
    source_id:    u32
    active:       u32
    seq:          u64
    lost_count:   u64
    records_read: u64
end
assert PerfRing.SIZE == 88

// ---- PIE/ASLR Load Bias Record (32 bytes, stored in KTR_CHUNK_PROVENANCE) ----
struct PerfLoadBiasRec
    magic:     u32      // PERF_LOAD_BIAS_MAGIC ("PLDB")
    version:   u32      // 1
    pid:       u32
    flags:     u32
    load_base: u64      // runtime vaddr corresponding to ELF file offset 0
    map_end:   u64      // end vaddr of main executable mapping
end
assert PerfLoadBiasRec.SIZE == 32

// ---- Uncore PMU Discovery & Status (48 bytes) ----
struct PerfUncoreInfo
    l3_type:       i32  // >0 if /sys/bus/event_source/devices/amd_l3/type exists, else -1
    df_type:       i32  // >0 if /sys/bus/event_source/devices/amd_df/type exists, else -1
    uncore_type:   i32  // >0 if /sys/bus/event_source/devices/amd_uncore/type exists, else -1
    present_count: u32
    l3_fd:         i64  // >=0 if opened, or -errno
    df_fd:         i64  // >=0 if opened, or -errno
    l3_val:        u64
    df_val:        u64
end
assert PerfUncoreInfo.SIZE == 48
