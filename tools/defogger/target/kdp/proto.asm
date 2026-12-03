// tools/defogger/target/kdp/proto.asm — Layer 0: KDP v1 wire constants & structs (0 bytes emitted)
// Usable on both x86-64 and AArch64, host and bare-metal stubs.
// Dependencies: none

// ---- Wire Magic & Version ----
KDP_MAGIC           = 0x3150444B    // "KDP1" little-endian
KDP_HEADER_BYTES    = 40
KDP_VERSION_MAJOR   = 1
KDP_VERSION_MINOR   = 0

// ---- Streams ----
KDP_STREAM_CONTROL  = 0
KDP_STREAM_STOP     = 1
KDP_STREAM_META     = 2
KDP_STREAM_BULK     = 3
KDP_STREAM_TRACE    = 4

// ---- Header Flags ----
KDP_FLAG_REPLY          = 0x0001
KDP_FLAG_ERROR          = 0x0002
KDP_FLAG_IDEMPOTENT_HIT = 0x0004
KDP_FLAG_CREDIT_UPDATE  = 0x0008

// ---- Message Types ----
KDP_MSG_HELLO       = 0x0001
KDP_MSG_CAPS        = 0x0002
KDP_MSG_TARGET_DESC = 0x0003
KDP_MSG_STOP_NOTIFY = 0x0004

KDP_MSG_READ_REGS   = 0x0010
KDP_MSG_WRITE_REGS  = 0x0011
KDP_MSG_READ_MEM    = 0x0012
KDP_MSG_WRITE_MEM   = 0x0013
KDP_MSG_CORE_INFO   = 0x0014
KDP_MSG_SELECT_CORE = 0x0015
KDP_MSG_BULK_READ   = 0x0016
KDP_MSG_BULK_WRITE  = 0x0017

KDP_MSG_BP_SET      = 0x0020
KDP_MSG_BP_CLEAR    = 0x0021
KDP_MSG_WP_SET      = 0x0022
KDP_MSG_WP_CLEAR    = 0x0023
KDP_MSG_BP_SET_COND = 0x0024

KDP_MSG_STEP        = 0x0030
KDP_MSG_CONTINUE    = 0x0031
KDP_MSG_HALT        = 0x0032
KDP_MSG_DETACH      = 0x0033

KDP_MSG_CREDITS     = 0x0040

// Reserved trace streaming range
KDP_MSG_TRACE_MIN   = 0x0100
KDP_MSG_TRACE_MAX   = 0x01FF

// ---- Error Codes ----
KDP_OK                  = 0
KDP_ERR_BAD_MAGIC       = 1
KDP_ERR_BAD_CRC         = 2
KDP_ERR_BAD_LEN         = 3
KDP_ERR_UNSUP_TYPE      = 4
KDP_ERR_UNSUP_CAP       = 5
KDP_ERR_STALE_STOP_GEN  = 6
KDP_ERR_FAULT           = 7
KDP_ERR_NO_SLOTS        = 8
KDP_ERR_NOT_FOUND       = 9
KDP_ERR_BAD_ARGS        = 10
KDP_ERR_NOT_STOPPED     = 11
KDP_ERR_REENTRANT       = 12

// ---- Architectures ----
KDP_ARCH_X86_64     = 1
KDP_ARCH_AARCH64    = 2
KDP_ARCH_X86_16     = 3
KDP_ARCH_X86_32     = 4

// ---- Step Flags ----
KDP_STEP_FLAG_ONE_CORE = 1

// ---- Stop Reasons ----
KDP_STOP_NONE       = 0
KDP_STOP_INIT       = 1
KDP_STOP_HALT       = 2
KDP_STOP_SW_BP      = 3
KDP_STOP_HW_BP      = 4
KDP_STOP_STEP       = 5
KDP_STOP_WATCHPOINT = 6
KDP_STOP_APP_TRAP   = 7
KDP_STOP_FAULT      = 8
KDP_STOP_REENTRANT  = 9

// ---- Breakpoint / Watchpoint Kinds ----
KDP_BP_SW           = 1
KDP_BP_HW_EXEC      = 2

KDP_WP_WRITE        = 1
KDP_WP_READ         = 2
KDP_WP_RW           = 3

// ---- Register Banks ----
KDP_BANK_CORE          = 0
KDP_BANK_FP            = 1
KDP_BANK_XSTATE        = 1
KDP_BANK_SVE           = 2
KDP_BANK_XSTATE_LAYOUT = 3
KDP_BANK_SME           = 4
KDP_BANK_ZA            = 5
KDP_BANK_ZT0           = 6

// ---- Bulk Transfer Constants ----
KDP_BULK_KIND_REGS     = 0
KDP_BULK_KIND_MEM      = 1
KDP_BULK_FLAG_MORE     = 0x0001
KDP_BULK_FLAG_LAST     = 0x0002
KDP_BULK_FLAG_FAULT    = 0x0004
KDP_BULK_READ_HDR_SZ   = 32
KDP_BULK_WRITE_HDR_SZ  = 40

// ---- Capability TLV Tags ----
KDP_TLV_MANDATORY        = 0x8000
KDP_TLV_ARCH             = 0x0001
KDP_TLV_MAX_FRAME        = 0x0002
KDP_TLV_HW_BP_SLOTS      = 0x0003
KDP_TLV_HW_WP_SLOTS      = 0x0004
KDP_TLV_SW_BP            = 0x0005
KDP_TLV_FAULT_SAFE_MEM   = 0x0006
KDP_TLV_FP_SIMD          = 0x0007
KDP_TLV_REENTRANCY_GUARD = 0x0008
KDP_TLV_IDEMPOTENT_CACHE = 0x0009
KDP_TLV_CREDITS          = 0x000A
KDP_TLV_SMP_CORES        = 0x000B
KDP_TLV_KSP1_COND        = 0x000C
KDP_TLV_IRQ_HALT         = 0x000D
KDP_TLV_X86_MODES        = 0x000E
KDP_TLV_BULK_XFER        = 0x000F
KDP_TLV_MAX_KNOWN        = 0x000F

// ---- Fixed 40-Byte Wire Header ----
struct KdpHeader
    magic:         u32          // +0  "KDP1" (0x3150444B)
    header_bytes:  u16          // +4  40
    major:         u8           // +6  1
    minor:         u8           // +7  0
    msg_type:      u16          // +8  KDP_MSG_*
    flags:         u16          // +10 KDP_FLAG_*
    stream_id:     u32          // +12 KDP_STREAM_*
    request_id:    u64          // +16 client correlation & idempotency ID
    sequence:      u64          // +24 per-stream sequence
    payload_bytes: u32          // +32 payload byte length
    crc32c:        u32          // +36 CRC32C over header(crc=0)+payload
end
assert KdpHeader.SIZE == 40
assert KdpHeader.msg_type == 8
assert KDP_HEADER_BYTES == 40
assert KdpHeader.request_id == 16
assert KdpHeader.sequence == 24
assert KdpHeader.payload_bytes == 32
assert KdpHeader.crc32c == 36

// ---- Common Payload Structs ----
struct KdpError
    err_code: u32               // +0 KDP_ERR_*
    detail:   u32               // +4 context detail
end
assert KdpError.SIZE == 8

struct KdpStopNotify
    stop_gen:    u64            // +0
    stop_reason: u32            // +8
    core_id:     u32            // +12
    pc:          u64            // +16
    detail:      u64            // +24
end
assert KdpStopNotify.SIZE == 32

struct KdpTargetDesc
    arch_id:        u32         // +0  KDP_ARCH_*
    endian:         u8          // +4  0=LE
    ptr_bytes:      u8          // +5  8 (or 2/4 for x86-16/32)
    priv_level:     u8          // +6  CPL or EL
    _pad0:          u8          // +7
    hw_bp_count:    u32         // +8
    hw_wp_count:    u32         // +12
    core_reg_count: u32         // +16
    core_reg_bytes: u32         // +20
    fp_reg_bytes:   u32         // +24
    flags:          u32         // +28
end
assert KdpTargetDesc.SIZE == 32

struct KdpCoreInfo
    online_cores:  u32          // +0  number of online cores (>=1)
    active_core:   u32          // +4  currently selected core_id
    ack_mask:      u32          // +8  bitmask of cores that acknowledged stop
    timeout_mask:  u32          // +12 bitmask of cores that timed out
    non_atomic:    u32          // +16 1 if rendezvous timed out (non-atomic snapshot)
    mode_bits:     u32          // +20 execution mode bits (64, 32, or 16)
    cond_saved_rt: u64          // +24 cumulative KSP1 false-predicate round-trips saved
end
assert KdpCoreInfo.SIZE == 32

// ---- Chunked Bulk Transfer Payload Headers ----
struct KdpBulkReadReq
    stop_gen:      u64          // +0
    target_kind:   u32          // +8  0=KDP_BULK_KIND_REGS, 1=KDP_BULK_KIND_MEM
    bank_or_space: u32          // +12 KDP_BANK_* or address space
    base_addr:     u64          // +16 0 for regs, base address for mem
    offset:        u32          // +24 byte offset (resumable)
    max_len:       u32          // +28 max chunk bytes requested
    chunk_seq:     u32          // +32 client chunk sequence index (echoed)
    flags:         u32          // +36 reserved (0)
end
assert KdpBulkReadReq.SIZE == 40

struct KdpBulkReadRep
    stop_gen:      u64          // +0
    total_bytes:   u32          // +8  total byte size of bank or mem transfer
    offset:        u32          // +12 starting byte offset of this chunk
    chunk_len:     u32          // +16 actual bytes following in data[]
    chunk_seq:     u32          // +20 echoed chunk sequence index
    flags:         u32          // +24 KDP_BULK_FLAG_*
    status:        u32          // +28 KDP_OK or KDP_ERR_*
end
assert KdpBulkReadRep.SIZE == 32

struct KdpBulkWriteReq
    stop_gen:      u64          // +0
    target_kind:   u32          // +8  0=KDP_BULK_KIND_REGS, 1=KDP_BULK_KIND_MEM
    bank_or_space: u32          // +12 KDP_BANK_* or address space
    base_addr:     u64          // +16 0 for regs, base address for mem
    offset:        u32          // +24 byte offset (resumable)
    chunk_len:     u32          // +28 byte count following in data[]
    chunk_seq:     u32          // +32 client chunk sequence index (echoed)
    flags:         u32          // +36 KDP_BULK_FLAG_*
end
assert KdpBulkWriteReq.SIZE == 40

struct KdpBulkWriteRep
    stop_gen:      u64          // +0
    offset:        u32          // +8  echoed byte offset
    written:       u32          // +12 actual bytes written
    chunk_seq:     u32          // +16 echoed chunk sequence index
    status:        u32          // +20 KDP_OK or KDP_ERR_*
end
assert KdpBulkWriteRep.SIZE == 24
