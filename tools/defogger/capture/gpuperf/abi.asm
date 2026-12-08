// tools/defogger/capture/gpuperf/abi.asm — Layer 0: AMD RDNA2 (GFX10.3) GPU Perf, SQTT & SPM ABI
// Zero bytes emitted on import; zero OS dependencies.
// Sources:
//   - Mesa 26.x src/amd/common/{ac_perfcounter_gfx10,ac_sqtt,ac_spm,ac_pm4,ac_cmdbuf_cp}.c
//   - Mesa 26.x src/amd/vulkan/radv_perfcounter.c
//   - ROCm/rocm-systems projects/rocprof-trace-decoder/source/gfx10/{gfx10token.h,gfx10token.cpp,gfx10wave.cpp}
//   - Linux 7.2.15 include/uapi/drm/amdgpu_drm.h & include/uapi/linux/kfd_ioctl.h

import "defogger/descriptions/amd_perf_regs.asm" as apreg

if_arch x86
    bits 64
end

// ---- DRM / AMDGPU & KFD Ioctl Numbers (verified on Linux 7.2.15) ----
DRM_IOCTL_AMDGPU_VM         = 0xc0086453    // _IOWR('d', 0x53, union drm_amdgpu_vm)
AMDGPU_VM_OP_RESERVE_VMID   = 1
AMDGPU_VM_OP_UNRESERVE_VMID = 2

AMDGPU_CTX_OP_GET_STABLE_PSTATE = 5
AMDGPU_CTX_OP_SET_STABLE_PSTATE = 6
AMDGPU_CTX_STABLE_PSTATE_NONE     = 0
AMDGPU_CTX_STABLE_PSTATE_STANDARD = 1
AMDGPU_CTX_STABLE_PSTATE_MIN_SCLK = 2
AMDGPU_CTX_STABLE_PSTATE_MIN_MCLK = 3
AMDGPU_CTX_STABLE_PSTATE_PEAK     = 4

AMDKFD_IOC_PROFILER          = 0xc0104b28   // _IOWR('K', 0x28, struct kfd_ioctl_profiler_args)
KFD_IOC_PROFILER_PMC         = 0
KFD_IOC_PROFILER_VERSION     = 2

// ---- KTR GPU Perf Event Kinds (range 24..27, fits in KidxChunkEntry.kind_mask bits 0..31) ----
// CPU perf uses 20..23; GPU wave lifecycle uses standard EVT_GPU_WAVE (11).
EVT_GPU_COUNTER    = 24     // pc=slot_id, addr=raw_value, value=evidence_class, aux=dispatch_id|block_id<<32
EVT_GPU_SQTT_INST  = 25     // pc=shader_pc, addr=stall_cycles, value=category|(wave_loc<<16), aux=duration|(file_line<<32)
EVT_GPU_SPM_SAMPLE = 26     // pc=sample_idx, addr=counter_packed, value=gpu_ts, aux=sample_interval
EVT_GPU_PERF_META  = 27     // pc=meta_kind, addr=val0, value=val1, aux=val2

// ---- Explicit Evidence Classes (never conflate exact vs global vs sampled) ----
GPUPERF_EVID_EXACT_DISPATCH = 1     // Own submission or opt-in mutated dispatch with begin/end barriers
GPUPERF_EVID_DEVICE_GLOBAL  = 2     // Unmutated tracee: device-global counters across window
GPUPERF_EVID_SAMPLED        = 3     // Periodic SPM or single-WGP/SIMD SQTT hardware trace
GPUPERF_EVID_UNAVAILABLE    = 4     // Refused / unsupported (e.g. KFD PROFILER_PMC EPERM)

// ---- Hardware Perf Counter Block IDs ----
GPUB_GRBM  = 0
GPUB_SQ    = 1
GPUB_TCP   = 2
GPUB_GL1C  = 3
GPUB_GL2C  = 4
GPUB_TA    = 5
GPUB_SPI   = 6

// ---- Verified GFX10.3 (RDNA2) Perf Counter Event Selectors (Mesa radv_perfcounter.c & ac_spm.c) ----
GRBM_SEL_GUI_ACTIVE           = 0x002
SQ_SEL_WAVES                  = 0x004
SQ_SEL_INSTS_ALL              = 0x031
SQ_SEL_INSTS_FLAT             = 0x036
SQ_SEL_INSTS_LDS              = 0x03b
SQ_SEL_INSTS_SALU             = 0x03c
SQ_SEL_INSTS_SMEM             = 0x03d
SQ_SEL_INSTS_VALU             = 0x040
SQ_SEL_INSTS_TEX_LOAD         = 0x045
SQ_SEL_INSTS_TEX_STORE        = 0x046
SQ_SEL_INST_CYCLES_VALU       = 0x075
TCP_SEL_REQ                   = 0x009
TCP_SEL_REQ_MISS              = 0x012
TCP_SEL_TA_REQ_STALL          = 0x024
GL1C_SEL_REQ                  = 0x00e
GL1C_SEL_REQ_MISS             = 0x012
GL2C_SEL_REQ                  = 0x003
GL2C_SEL_MISS_GFX103          = 0x02b
GL2C_SEL_EA_WRREQ_GFX103      = 0x053
GL2C_SEL_EA_WRREQ_64B_GFX103  = 0x055
GL2C_SEL_EA_RDREQ_32B_GFX103  = 0x063
GL2C_SEL_EA_RDREQ_64B_GFX103  = 0x064
GL2C_SEL_EA_RDREQ_96B_GFX103  = 0x065
GL2C_SEL_EA_RDREQ_128B_GFX103 = 0x066
TA_SEL_TA_BUSY                = 0x00f
SPI_SEL_CSN_BUSY              = 0x000

// Standard 13-slot counter profile collected in one pass on GFX10.3:
GPUPERF_SLOT_GRBM_ACTIVE    = 0     // GRBM_PERFCOUNTER0: GUI_ACTIVE
GPUPERF_SLOT_SQ_WAVES       = 1     // SQ_PERFCOUNTER0: WAVES
GPUPERF_SLOT_SQ_VALU        = 2     // SQ_PERFCOUNTER1: INSTS_VALU
GPUPERF_SLOT_SQ_SALU        = 3     // SQ_PERFCOUNTER2: INSTS_SALU
GPUPERF_SLOT_SQ_VMEM_LD     = 4     // SQ_PERFCOUNTER3: INSTS_TEX_LOAD
GPUPERF_SLOT_TCP_REQ        = 5     // TCP_PERFCOUNTER0: REQ (L0)
GPUPERF_SLOT_TCP_MISS       = 6     // TCP_PERFCOUNTER1: REQ_MISS (L0)
GPUPERF_SLOT_GL1C_REQ       = 7     // GL1C_PERFCOUNTER0: REQ (L1)
GPUPERF_SLOT_GL1C_MISS      = 8     // GL1C_PERFCOUNTER1: REQ_MISS (L1)
GPUPERF_SLOT_GL2C_REQ       = 9     // GL2C_PERFCOUNTER0: REQ (L2)
GPUPERF_SLOT_GL2C_MISS      = 10    // GL2C_PERFCOUNTER1: MISS_GFX103 (L2)
GPUPERF_SLOT_TA_BUSY        = 11    // TA_PERFCOUNTER0: TA_BUSY
GPUPERF_SLOT_SPI_BUSY       = 12    // SPI_PERFCOUNTER0: SPI_BUSY
GPUPERF_SLOT_COUNT          = 13

// ---- Guard Error Codes (issue #4: live SPM/SQTT safety preconditions) ----
GPUPERF_GUARD_OK              = 0
GPUPERF_GUARD_ERR_NO_VMID     = -1001   // AMDGPU_VM_OP_RESERVE_VMID not active on submitting VM
GPUPERF_GUARD_ERR_DISPLAY_GPU = -1002   // Target GPU drives a connected display connector
GPUPERF_GUARD_ERR_NO_ACK      = -1003   // Missing KDB_GPU_PROFILING_ACK=issue-4-fixed
GPUPERF_GUARD_ERR_SYSFS_FAIL  = -1004   // Cannot verify display state in sysfs (fail-closed)

// ---- Alignment Constants (Mesa ac_spm.h / ac_sqtt.h) ----
SPM_RING_BASE_ALIGN           = 32      // AC_SPM_RING_BASE_ALIGN
SQTT_BUF_ALIGN                = 4096    // 1 << SQTT_BUFFER_ALIGN_SHIFT (12)

// ---- PM4 Constants for Perf / SQTT / SPM ----
PM4_COPY_DATA_SRC_REG       = 0
PM4_COPY_DATA_SRC_MEM       = 1
PM4_COPY_DATA_SRC_TC_L2     = 2
PM4_COPY_DATA_SRC_PERF      = 4
PM4_COPY_DATA_SRC_IMM       = 5
PM4_COPY_DATA_DST_REG       = 0
PM4_COPY_DATA_DST_TC_L2     = 2
PM4_COPY_DATA_DST_PERF      = 4
PM4_COPY_DATA_DST_MEM       = 5
PM4_COPY_DATA_COUNT_64      = 1 << 16
PM4_COPY_DATA_WR_CONFIRM    = 1 << 20

PM4_EV_CS_PARTIAL_FLUSH     = 0x07
PM4_EV_PS_PARTIAL_FLUSH     = 0x10
PM4_EV_INDEX_PARTIAL_FLUSH  = 4
PM4_EV_PERFCOUNTER_START    = 0x17
PM4_EV_PERFCOUNTER_STOP     = 0x18
PM4_EV_PERFCOUNTER_SAMPLE   = 0x1b
PM4_EV_THREAD_TRACE_START   = 0x33
PM4_EV_THREAD_TRACE_STOP    = 0x34
PM4_EV_THREAD_TRACE_FINISH  = 0x37

PM4_WAIT_REG_MEM_EQ         = 3
PM4_WAIT_REG_MEM_NE         = 4

GRBM_GFX_INDEX_BROADCAST    = 0xe0000000    // SE_BCAST | INST_BCAST | SA_BCAST
CP_PERFMON_DISABLE_RESET    = 0
CP_PERFMON_START            = 1
CP_PERFMON_STOP_SAMPLE      = 2 | (1 << 10) // STOP_COUNTING | PERFMON_SAMPLE_ENABLE
CP_PERFMON_SPM_RESET        = 0
CP_PERFMON_SPM_START        = 1 << 4        // STRM_PERFMON_STATE_START_COUNTING
CP_PERFMON_SPM_STOP         = 2 << 4        // STRM_PERFMON_STATE_STOP_COUNTING

// SQTT CTRL value for GFX10.3 (Mesa ac_sqtt.c:ac_sqtt_get_ctrl)
// MODE=1, HIWATER=5<<6, REG_STALL_EN=1<<9, SPI_STALL_EN=1<<10, SQ_STALL_EN=1<<11,
// UTIL_TIMER=1<<13, RT_FREQ=2<<16, LOWATER_OFFSET=4<<20, DRAW_EVENT_EN=1<<31
SQTT_GFX103_CTRL_ON         = 0x80422f41
SQTT_GFX103_CTRL_OFF        = 0x80422f40
// SQTT TOKEN_MASK for GFX10.3 with instruction timing enabled:
// REG_INCLUDE=0x3f (SQDEC|SHDEC|GFXUDEC|COMP|CONTEXT|CONFIG), BOP_EVENTS=1<<12,
// TOKEN_EXCLUDE = PERF(0x800)|VMEMEXEC(0x1)|ALUEXEC(0x2) = 0x803
SQTT_GFX103_TOKEN_MASK_INST = 0x003f1803
// SPI_CONFIG_CNTL for GFX10.3 SQTT (Mesa ac_cmdbuf_cp.c:ac_emit_cp_spi_config_cntl)
SPI_CONFIG_CNTL_SQTT_ON     = 0xc362c688
SPI_CONFIG_CNTL_SQTT_OFF    = 0xc062c688

// ---- GFX10.3 SQTT Token Types (ROCm rocprof-trace-decoder source/gfx10/token_types.h) ----
SQTT_TOK_UNKNOWN            = 0
SQTT_TOK_EVENT              = 1
SQTT_TOK_EVENT_SYNC         = 2
SQTT_TOK_REG                = 3
SQTT_TOK_REG_INIT           = 4
SQTT_TOK_VALU_INST          = 5
SQTT_TOK_IMM_ONE            = 6
SQTT_TOK_IMMEDIATE          = 7
SQTT_TOK_WAVE_READY         = 8
SQTT_TOK_NEW_PC             = 9
SQTT_TOK_WAVE_END           = 10
SQTT_TOK_WAVE_START         = 11
SQTT_TOK_WAVE_START_EXT     = 12
SQTT_TOK_WAVE_ALLOC         = 13
SQTT_TOK_SHADER_DATA        = 14
SQTT_TOK_SHADER_DATA_SHORT  = 15
SQTT_TOK_UTIL_COUNTER       = 16
SQTT_TOK_TIME               = 17
SQTT_TOK_NOP                = 18
SQTT_TOK_MISC               = 19
SQTT_TOK_TIMESTAMP          = 20
SQTT_TOK_HEADER             = 21
SQTT_TOK_INST               = 22

// SQTT Instruction Categories
SQTT_CAT_NONE               = 0
SQTT_CAT_VALU               = 1
SQTT_CAT_SALU               = 2
SQTT_CAT_VMEM               = 3
SQTT_CAT_SMEM               = 4
SQTT_CAT_LDS                = 5
SQTT_CAT_FLAT               = 6
SQTT_CAT_EXPORT             = 7
SQTT_CAT_IMMED              = 8     // waitcnt / barrier / s_nop
SQTT_CAT_BRANCH             = 9     // branch_taken / branch_not_taken / jump
SQTT_CAT_MSG                = 10    // message / trap / s_endpgm

// Qualitative bottleneck classification
GPUPERF_BOUND_IDLE          = 0
GPUPERF_BOUND_ALU           = 1
GPUPERF_BOUND_MEM           = 2
GPUPERF_BOUND_BALANCED      = 3

// ---- Data Structures ----

// Counter snapshot buffer layout written by GPU COPY_DATA (16 x u64 = 128 bytes)
// Slots 0..12 = GPUPERF_SLOT_*, Slot 13 = begin_eop_ts, Slot 14 = end_eop_ts, Slot 15 = reserved
struct GpuPerfCounterBuf
    vals:     u64[13]           // +0..104
    ts_begin: u64               // +104
    ts_end:   u64               // +112
    reserved: u64               // +120
end
assert GpuPerfCounterBuf.SIZE == 128

// Derived counter metrics (96 bytes)
struct GpuPerfMetrics
    evidence_class:   u32       // +0  GPUPERF_EVID_*
    bound_class:      u32       // +4  GPUPERF_BOUND_*
    gpu_cycles:       u64       // +8  GRBM_GUI_ACTIVE
    duration_ns:      u64       // +16 (ts_end - ts_begin) * 10 ns (100 MHz)
    waves:            u64       // +24 SQ_WAVES
    valu_insts:       u64       // +32 SQ_VALU
    salu_insts:       u64       // +40 SQ_SALU
    vmem_insts:       u64       // +48 SQ_VMEM_LD
    l0_req:           u64       // +56 TCP_REQ
    l0_hit_x10:       u32       // +64 0..1000 (0.0%..100.0%)
    l1_hit_x10:       u32       // +68 0..1000
    l2_hit_x10:       u32       // +72 0..1000
    valu_to_mem_x10:  u32       // +76 (valu_insts * 10) / max(1, vmem_insts)
    l1_req:           u64       // +80 GL1C_REQ
    l2_req:           u64       // +88 GL2C_REQ
end
assert GpuPerfMetrics.SIZE == 96

// Decoded SQTT Wave Record (64 bytes)
struct SqttWaveRec
    start_cycle:    u64         // +0
    end_cycle:      u64         // +8  (0 if wave did not complete before stop)
    first_pc:       u64         // +16 (from NEW_PC or shader base)
    wgp:            u8          // +24
    simd:           u8          // +25
    wid:            u8          // +26
    sa:             u8          // +27
    completed:      u8          // +28 1 if WAVE_END observed
    _pad0:          u8[3]       // +29
    inst_count:     u32         // +32
    valu_count:     u32         // +36
    salu_count:     u32         // +40
    vmem_count:     u32         // +44
    lds_count:      u32         // +48
    waitcnt_count:  u32         // +52
    stall_cycles:   u64         // +56
end
assert SqttWaveRec.SIZE == 64

// Decoded SQTT Instruction / Stall Event (48 bytes)
struct SqttInstRec
    cycle:          u64         // +0
    pc:             u64         // +8  shader byte PC (from NEW_PC << 2 or sequential)
    duration:       u32         // +16
    stall_cycles:   u32         // +20
    wave_idx:       u16         // +24 index into SqttWaveRec[]
    category:       u8          // +26 SQTT_CAT_*
    einst:          u8          // +27 raw GFX10 EINST code
    dfg_file_id:   u32         // +28 0xffffffff if unattributed
    dfg_line:      u32         // +32 0 if unattributed
    _pad0:          u32         // +36
    _pad1:          u64         // +40
end
assert SqttInstRec.SIZE == 48

// SQTT Decoder State & Summary (caller-owned, 256 bytes)
SQTT_MAX_WAVES = 256
SQTT_MAX_INSTS = 2048
SQTT_MAX_SIMDS = 4

struct SqttDecodeState
    // Input
    buf_ptr:          u64       // +0  raw SQTT token stream bytes
    buf_len:          u64       // +8  valid byte count (WPTR * 32)
    shader_base_va:   u64       // +16 optional shader GPUVA for offset = pc - base
    // Output arrays (caller-supplied)
    waves_ptr:        u64       // +24 SqttWaveRec[waves_cap]
    waves_cap:        u32       // +32
    waves_count:      u32       // +36
    insts_ptr:        u64       // +40 SqttInstRec[insts_cap]
    insts_cap:        u32       // +48
    insts_count:      u32       // +52
    // Decoded header & global counters
    tt_version:       u32       // +56
    dropped_packets:  u32       // +60 1 if MISC packet_lost observed
    total_tokens:     u64       // +64
    global_time:      u64       // +72
    first_ts:         u64       // +80
    last_ts:          u64       // +88
    // Per-category totals
    cat_counts:       u64[12]   // +96..192 (indexed by SQTT_CAT_*)
    total_stalls:     u64       // +192
    // Per-SIMD occupancy tracking (4 SIMDs: current & peak active waves)
    simd_cur_occ:     u32[4]    // +200..216
    simd_peak_occ:    u32[4]    // +216..232
    // Active wave slot scratch pointers (caller-supplied)
    active_wave_map:  u64       // +232 pointer to i32[32] (active wave_idx per wid, -1=none)
    wave_stall_start: u64       // +240 pointer to u64[32] (stall start cycle per wid, 0=not stalled)
    wave_cur_pc:      u64       // +248 pointer to u64[32] (current PC per wid)
end
assert SqttDecodeState.SIZE == 256

// SPM Decoded Sample Record (32 bytes)
struct SpmSampleRec
    timestamp:      u64         // +0
    c0:             u16         // +8
    c1:             u16         // +10
    c2:             u16         // +12
    c3:             u16         // +14
    c4:             u16         // +16
    c5:             u16         // +18
    c6:             u16         // +20
    c7:             u16         // +22
    sample_idx:     u32         // +24
    flags:          u32         // +28
end
assert SpmSampleRec.SIZE == 32

// SPM Decoder Summary (64 bytes)
struct SpmDecodeResult
    bytes_written:  u32         // +0  ring[0]
    sample_size:    u32         // +4  bytes per sample (32 * total_lines)
    num_samples:    u32         // +8
    overflowed:     u32         // +12 1 if ring wrapped/misaligned
    first_ts:       u64         // +16
    last_ts:        u64         // +24
    sum_c0:         u64         // +32
    sum_c1:         u64         // +40
    sum_c2:         u64         // +48
    sum_c3:         u64         // +56
end
assert SpmDecodeResult.SIZE == 64

// SQTT info block copied by GPU per SE (16 bytes, matches Mesa ac_sqtt_data_info)
struct SqttInfoBlock
    cur_offset:     u32         // +0  WPTR (in 32-byte units)
    status:         u32         // +4  SQ_THREAD_TRACE_STATUS
    dropped_cntr:   u32         // +8  SQ_THREAD_TRACE_DROPPED_CNTR
    _pad:           u32         // +12
end
assert SqttInfoBlock.SIZE == 16
