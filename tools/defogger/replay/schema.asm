// tools/defogger/replay/schema.asm — Layer 0: Record/Replay delta, keyframe & QEMU wire schemas
// Emits 0 bytes on import. Documented in docs/defogger/record-replay.md.
// Dependencies: none (genuinely freestanding)

// ---- Source IDs ----
KDBR_SRC_AUDIT      = 1
KDBR_SRC_QEMU_TCG   = 2
KDBR_SRC_AUDIT_BASE = 16            // secondary thread streams: 16 + thread_slot

// ---- ISA IDs (KtrSnapshotRegHdr.isa_id) ----
KDBR_ISA_X86_64     = 1
KDBR_ISA_AARCH64    = 2

// ---- Magic Numbers ----
KDBR_DELTA_MAGIC      = 0x4452444b  // "KDRD"
KDBR_DELTA_VERSION_V1 = 1           // Legacy v1 step records (readable via version-tagged decoder)
KDBR_DELTA_VERSION_V2 = 2           // Compact v2 step records (XOR+ULEB128 GP, optional LZ4)
KDBR_DELTA_VERSION    = 2           // Default x86-64 compact v2 version
KDBR_DELTA_VERSION_V3 = 3           // v3 additive: v2 framing + AArch64 SIMD/FP/SVE delta kinds
KDBR_DELTA_FL_LZ4     = 0x0001
QEMU_EVT_MAGIC        = 0x47435451  // "QTCG"

// ---- Limits ----
KDBR_MAX_XSTATE_BYTES = 2688        // Standard AVX-512 XSAVE size
KDBR_PAGE_SIZE        = 4096
KDBR_MAX_TRACKED_PAGES = 256        // Up to 1 MiB of tracked writable pages per snapshot
KDBR_MAX_KEYFRAMES    = 4096
KDBR_MAX_BLOBS        = 16384       // Up to 16384 delta blobs (>50M steps)
KDBR_MAX_BLOB_STEPS   = 16384       // Max steps per single 256 KiB delta blob
KDBR_MAX_UNKNOWN_RANGES = 128
KDBR_MAX_REV_BPS      = 32
KDBR_MAX_THREADS      = 16

// ---- Step Flags (KdbrStepHdr.flags) ----
STEP_FL_RETIRED     = 0x0001
STEP_FL_FAULT       = 0x0002
STEP_FL_SYSCALL     = 0x0004
STEP_FL_XSTATE      = 0x0008
STEP_FL_UNKNOWN_MEM = 0x0010
STEP_FL_EXIT        = 0x0020

// ---- Delta Sub-Record Kinds (KdbrDeltaHdr.kind) ----
DELTA_REG_GP        = 1
DELTA_MEM           = 2
DELTA_XSTATE        = 3
DELTA_MEM_UNKNOWN   = 4
DELTA_STOP_EVENT    = 5
DELTA_A64_FP_CTRL   = 6             // v3: AArch64 FPCR/FPSR + SVE VL + evidence flags
DELTA_A64_VREG      = 7             // v3: AArch64 128-bit V0..V31 XOR delta
DELTA_A64_ZREG      = 8             // v3: AArch64 SVE Z0..Z31 variable-VL slice XOR delta
DELTA_A64_PREG      = 9             // v3: AArch64 SVE P0..P15 variable-PL XOR delta
DELTA_A64_FFR       = 10            // v3: AArch64 SVE FFR variable-PL XOR delta

// ---- AArch64 FP/SIMD/SVE Evidence Bits (KdbrDeltaA64FpCtrl.evid_flags) ----
A64_FP_EVID_SIMD     = 0x0001       // V0..V31 captured
A64_FP_EVID_SVE      = 0x0002       // SVE Z0..Z31 + P0..P15 captured
A64_FP_EVID_FP_FLAGS = 0x0004       // FPCR + FPSR captured
A64_FP_EVID_FFR      = 0x0008       // SVE FFR captured

// ---- Memory Delta Flags ----
DMEM_OLD_UNKNOWN    = 0x0001
DMEM_NEW_UNKNOWN    = 0x0002
DMEM_ZERO_PAGE      = 0x0004        // 0 data bytes follow: old & new are all zeros (anon mmap)

// ---- Unknown Memory Reasons ----
UNK_SYSCALL         = 1
UNK_UNREADABLE      = 2
UNK_DECODE          = 3

// ---- Stop Event Sub-Kinds ----
STOP_EV_SIGNAL      = 1
STOP_EV_SYSCALL     = 2
STOP_EV_EXIT        = 3

// ---- Register Snapshot Known Mask Bits ----
REG_KNOWN_GP        = 0x0001
REG_KNOWN_XSTATE    = 0x0002
REG_KNOWN_EXACT     = 0x0004

// ---- Reverse Engine Status Codes ----
REV_OK              = 0
REV_ERR_IO          = -1
REV_ERR_CORRUPT     = -2
REV_ERR_INEXACT     = -3
REV_ERR_UNKNOWN_MEM = -4
REV_ERR_BOUNDS      = -5
REV_ERR_NOT_FOUND   = -6
REV_ERR_INVALID     = -7

// ---- Delta Blob Chunk Header (32 bytes, inside KTR_CHUNK_BLOB) ----
struct KdbrDeltaChunkHdr
    magic:      u32
    version:    u16
    flags:      u16
    step_count: u32
    reserved:   u32
    first_step: u64
    last_step:  u64
end
assert KdbrDeltaChunkHdr.SIZE == 32

// ---- Per-Step Record Header v1 (32 bytes, legacy on-disk readability) ----
struct KdbrStepHdrV1
    step_idx:    u64
    seq:         u64
    pc:          u64
    flags:       u32
    delta_count: u16
    insn_len:    u8
    cf_class:    u8
end
assert KdbrStepHdrV1.SIZE == 32

// ---- Per-Step Record Header v2 (16 bytes, current compact format) ----
// Compact delta format inside KDBR_DELTA_VERSION == 2:
//   Each delta starts with a 1-byte tag:
//     tag < 27:    GP register XOR delta: reg_idx = tag, followed by ULEB128(old_val ^ new_val)
//     tag >= 0x80: extended delta: kind = tag & 0x7f, followed by u32 payload_bytes + payload
struct KdbrStepHdrV2
    pc:          u64
    flags:       u16
    delta_count: u16
    step_bytes:  u32
end
assert KdbrStepHdrV2.SIZE == 16

// ---- Generic Delta Sub-Record Header (8 bytes) ----
struct KdbrDeltaHdr
    kind:          u16
    flags:         u16
    payload_bytes: u32
end
assert KdbrDeltaHdr.SIZE == 8

// ---- DELTA_REG_GP Payload (24 bytes) ----
struct KdbrDeltaRegGp
    reg_idx:  u32
    reserved: u32
    old_val:  u64
    new_val:  u64
end
assert KdbrDeltaRegGp.SIZE == 24

// ---- DELTA_MEM Header (16 bytes, followed by old_bytes[len] + new_bytes[len]) ----
struct KdbrDeltaMemHdr
    addr:      u64
    len:       u32
    mem_flags: u32
end
assert KdbrDeltaMemHdr.SIZE == 16

// ---- DELTA_XSTATE Header (8 bytes, followed by old_bytes[len] + new_bytes[len]) ----
struct KdbrDeltaXstateHdr
    offset: u32
    len:    u32
end
assert KdbrDeltaXstateHdr.SIZE == 8

// ---- DELTA_MEM_UNKNOWN Payload (24 bytes) ----
struct KdbrDeltaMemUnknown
    addr:       u64
    len:        u64
    reason:     u32
    syscall_nr: u32
end
assert KdbrDeltaMemUnknown.SIZE == 24

// ---- DELTA_STOP_EVENT Payload (24 bytes) ----
struct KdbrDeltaStop
    stop_kind: u32
    code:      u32
    val0:      u64
    val1:      u64
end
assert KdbrDeltaStop.SIZE == 24

// ---- DELTA_A64_FP_CTRL Payload (16 bytes, v3) ----
struct KdbrDeltaA64FpCtrl
    fpcr:       u32
    fpsr:       u32
    sve_vl:     u32                 // SVE VL in bytes (0 if no SVE, else 16..256)
    evid_flags: u32                 // A64_FP_EVID_*
end
assert KdbrDeltaA64FpCtrl.SIZE == 16

// ---- DELTA_A64_VREG Payload (24 bytes, v3) ----
struct KdbrDeltaA64Vreg
    reg_idx: u32                    // 0..31 (v0..v31)
    flags:   u32                    // reserved (0)
    xor_lo:  u64                    // old[63:0] ^ new[63:0]
    xor_hi:  u64                    // old[127:64] ^ new[127:64]
end
assert KdbrDeltaA64Vreg.SIZE == 24

// ---- DELTA_A64_ZREG Header (8 bytes, followed by xor_bytes[len], v3) ----
struct KdbrDeltaA64ZregHdr
    reg_idx:  u16                   // 0..31 (z0..z31)
    vl_bytes: u16                   // 16..256 (current SVE VL in bytes)
    offset:   u16                   // byte offset within Z register
    len:      u16                   // byte length of XOR payload following header
end
assert KdbrDeltaA64ZregHdr.SIZE == 8

// ---- DELTA_A64_PREG Header (8 bytes, followed by xor_bytes[pl_bytes], v3) ----
struct KdbrDeltaA64PregHdr
    reg_idx:  u16                   // 0..15 (p0..p15)
    pl_bytes: u16                   // 2..32 (VL / 8)
    flags:    u32                   // reserved (0)
end
assert KdbrDeltaA64PregHdr.SIZE == 8

// ---- DELTA_A64_FFR Header (8 bytes, followed by xor_bytes[pl_bytes], v3) ----
struct KdbrDeltaA64FfrHdr
    pl_bytes: u16                   // 2..32 (VL / 8)
    flags:    u16                   // reserved (0)
    reserved: u32                   // 0
end
assert KdbrDeltaA64FfrHdr.SIZE == 8

// ---- Register Snapshot Extension Header (16 bytes, follows KtrSnapshotRegHdr) ----
struct KdbrRegSnapExt
    known_mask:   u64
    xstate_bytes: u32
    reserved:     u32
end
assert KdbrRegSnapExt.SIZE == 16

// ---- QEMU TCG Plugin Wire Event (48 bytes) ----
QEMU_EV_INSN        = 1
QEMU_EV_MEM         = 2
QEMU_EV_DISCON      = 3

QEMU_MEM_FL_STORE   = 0x0001
QEMU_MEM_FL_IO      = 0x0002
QEMU_MEM_FL_PHYS    = 0x0004

struct QemuTcgEvent
    magic:    u32
    kind:     u16
    flags:    u16
    vcpu_id:  u32
    reserved: u32
    pc:       u64
    addr:     u64
    paddr:    u64
    value:    u64
end
assert QemuTcgEvent.SIZE == 48
