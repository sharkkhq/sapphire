// tools/defogger/api/event.asm — Layer 0: KDB unified event envelope & trace data model
// Emits 0 bytes on import. Shared schema documented in docs/defogger/ktr-format.md.
// Dependencies: none (genuinely freestanding)

KTR_EVENT_SCHEMA_V1 = 1

// ---- Event Kinds (architecture.md §2.1) ----
EVT_UNKNOWN      = 0
EVT_CPU_INSN     = 1
EVT_BRANCH       = 2
EVT_MEM_ACCESS   = 3
EVT_SYSCALL      = 4
EVT_SIGNAL       = 5
EVT_INTERRUPT    = 6
EVT_MMIO         = 7
EVT_DMA          = 8
EVT_PCIE_TLP     = 9
EVT_CMD_PACKET   = 10
EVT_GPU_WAVE     = 11
EVT_SYNC         = 12
EVT_PERF_SAMPLE  = 13
EVT_ENTITY       = 14
EVT_CLOCK_CAL    = 15
EVT_LOSS         = 16
EVT_SNAPSHOT     = 17
EVT_DEBUG_ACTION = 18
EVT_KIND_MAX     = 19

// ---- Evidence Flags (bitmask, u16) ----
EVID_OBSERVED    = 0x0001
EVID_INFERRED    = 0x0002
EVID_SAMPLED     = 0x0004
EVID_ATTEMPTED   = 0x0008
EVID_COMPLETED   = 0x0010
EVID_RETIRED     = 0x0020
EVID_PARTIAL     = 0x0040
EVID_SYNTHETIC   = 0x0080
EVID_MEM_WRITE   = 0x0100   // For EVT_MEM_ACCESS / EVT_MMIO: 1=write, 0=read
EVID_MEM_ATOMIC  = 0x0200   // For EVT_MEM_ACCESS: atomic RMW

// ---- Address Space IDs (architecture.md §1.3) ----
ADDR_SPACE_UNKNOWN    = 0
ADDR_SPACE_CPU_VIRT   = 1
ADDR_SPACE_CPU_PHYS   = 2
ADDR_SPACE_GUEST_PHYS = 3
ADDR_SPACE_MMIO_BAR   = 4
ADDR_SPACE_GPU_VIRT   = 5
ADDR_SPACE_GPU_LDS    = 6
ADDR_SPACE_GPU_SCRATCH = 7

// ---- Loss Reason Codes ----
LOSS_REASON_UNKNOWN     = 0
LOSS_REASON_RING_FULL   = 1
LOSS_REASON_HW_OVERFLOW = 2
LOSS_REASON_FILTERED    = 3
LOSS_REASON_DETACHED    = 4
LOSS_COUNT_UNKNOWN      = 0xffffffffffffffff

// ---- Core Handles (architecture.md §1.3) ----
struct KtrAddress
    space_id:      u32
    mapping_epoch: u32
    value:         u64
end
assert KtrAddress.SIZE == 16

struct KtrPosition
    source_id:  u32
    reserved:   u32
    source_seq: u64
end
assert KtrPosition.SIZE == 16

// ---- Canonical In-Memory Event Envelope (64 bytes, cache-line aligned) ----
// Logical extensible event representation; stored in columnar batches on disk.
//   kind          : EVT_* enum
//   evidence_flags: EVID_* bitmask
//   source_id     : capture source ID
//   source_seq    : strictly monotone per-source sequence number
//   local_tick    : raw clock tick in chunk's (clock_id, clock_epoch)
//   actor_id      : thread / CPU core / GPU wave / queue ID
//   addr_space_id : ADDR_SPACE_* ID
//   pc            : instruction pointer / shader PC / packet offset (0 if N/A)
//   addr          : memory / MMIO / DMA target address (0 if N/A)
//   value         : primary scalar payload (written value, branch target, syscall nr, etc.)
//   aux           : secondary scalar payload (access size in low 32b, flags/correlation in high 32b)
struct KtrEvent
    kind:           u16
    evidence_flags: u16
    source_id:      u32
    source_seq:     u64
    local_tick:     u64
    actor_id:       u32
    addr_space_id:  u32
    pc:             u64
    addr:           u64
    value:          u64
    aux:            u64
end
assert KtrEvent.SIZE == 64
assert KtrEvent.source_seq == 8
assert KtrEvent.local_tick == 16
assert KtrEvent.pc == 32
assert KtrEvent.addr == 40
assert KtrEvent.value == 48
assert KtrEvent.aux == 56

// ---- Metadata & Keyframe Record Payloads ----

// Clock calibration correspondence (architecture.md §2.2, 64 bytes)
struct KtrClockCal
    clock_a:         u32
    epoch_a:         u32
    tick_a:          u64
    clock_b:         u32
    epoch_b:         u32
    tick_b_min:      u64
    tick_b_max:      u64
    method:          u32
    flags:           u32
    validity_window: u64
    reserved:        u64
end
assert KtrClockCal.SIZE == 64

// Explicit loss / unobserved interval record (48 bytes)
// lost_count == LOSS_COUNT_UNKNOWN (0xffffffffffffffff) means unknown count.
struct KtrLossRecord
    source_id:      u32
    reason_code:    u32
    first_lost_seq: u64
    lost_count:     u64
    tick_start:     u64
    tick_end:       u64
    flags:          u32
    reserved:       u32
end
assert KtrLossRecord.SIZE == 48

// Snapshot register-file keyframe header (40 bytes, followed by known_mask + reg bytes)
struct KtrSnapshotRegHdr
    actor_id:       u32
    isa_id:         u32
    source_id:      u32
    reg_bytes:      u32
    source_seq:     u64
    local_tick:     u64
    snapshot_epoch: u64
end
assert KtrSnapshotRegHdr.SIZE == 40

// Snapshot memory page image/delta header (32 bytes, followed by page bytes or delta)
SNAP_PAGE_FULL  = 0
SNAP_PAGE_DELTA = 1
SNAP_PAGE_ZERO  = 2

struct KtrSnapshotPageHdr
    addr_space_id:  u32
    mapping_epoch:  u32
    page_addr:      u64
    snapshot_epoch: u64
    page_flags:     u32
    data_bytes:     u32
end
assert KtrSnapshotPageHdr.SIZE == 32
