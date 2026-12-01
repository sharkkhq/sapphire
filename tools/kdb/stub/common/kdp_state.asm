// tools/kdb/stub/common/kdp_state.asm — Layer 0: Shared KDP stub state struct (0 bytes emitted)
// Usable by both x86-64 and AArch64 bare-metal stubs.
// Dependencies: none

KDP_STUB_MAX_FRAME   = 576          // max payload bytes (covers 528B FP bank + 16B header)
KDP_STUB_BUF_CAP     = 768          // raw/COBS buffer capacity (> 40 + 576 + COBS overhead)
KDP_STUB_CACHE_SLOTS = 8            // idempotent request_id cache depth
KDP_STUB_CACHE_PAY   = 64           // max cached reply payload bytes

// Resume action returned by kdp_server.enter_stop
KDP_ACT_NONE     = 0
KDP_ACT_STEP     = 1
KDP_ACT_CONTINUE = 2
KDP_ACT_DETACH   = 3

struct KdpIdemEntry
    request_id:  u64                // +0  0 = unused
    msg_type:    u16                // +8
    flags:       u16                // +10
    payload_len: u32                // +12
    payload:     u8[64]             // +16 cached reply payload
end
assert KdpIdemEntry.SIZE == 80

struct KdpStubState
    // Session & stop tracking (+0..+55)
    session_gen:      u64           // +0
    stop_gen:         u64           // +8
    tx_seq:           u64           // +16
    in_monitor:       u32           // +24 reentrancy guard (1 while in monitor)
    reentry_count:    u32           // +28 nested-fault counter
    last_stop_reason: u32           // +32
    last_stop_core:   u32           // +36
    last_stop_pc:     u64           // +40
    last_stop_detail: u64           // +48
    resume_action:    u32           // +56 KDP_ACT_*
    step_count:       u32           // +60

    // Target description metadata (+64..+103)
    arch_id:          u32           // +64 KDP_ARCH_*
    priv_level:       u32           // +68 CPL or EL
    hw_bp_slots:      u32           // +72
    hw_wp_slots:      u32           // +76
    core_reg_count:   u32           // +80
    core_reg_bytes:   u32           // +84
    fp_reg_bytes:     u32           // +88
    fp_simd_cap:      u32           // +92 0=none, 1=FXSAVE/FP, 2=XSAVE/SIMD
    max_frame:        u32           // +96
    cache_next:       u32           // +100

    // Arch / board callback pointers (+104..+199)
    fn_putc:          u64           // +104 (ch:u8) -> void
    fn_getc:          u64           // +112 () -> ch:u8
    fn_rx_ready:      u64           // +120 () -> 0/1
    fn_read_regs:     u64           // +128 (bank:u32, dst:ptr, cap:u32) -> i64
    fn_write_regs:    u64           // +136 (bank:u32, pairs:ptr, count:u32) -> i64
    fn_read_mem:      u64           // +144 (addr:u64, dst:ptr, len:u32, out_fault:ptr) -> u32
    fn_write_mem:     u64           // +152 (addr:u64, src:ptr, len:u32, out_fault:ptr) -> u32
    fn_bp_set:        u64           // +160 (kind:u32, size:u32, addr:u64) -> i64
    fn_bp_clear:      u64           // +168 (bp_id:u32) -> i64
    fn_wp_set:        u64           // +176 (access:u32, size:u32, addr:u64) -> i64
    fn_wp_clear:      u64           // +184 (wp_id:u32) -> i64
    fn_detach:        u64           // +192 () -> void

    // Fixed communication buffers (+200..)
    rx_cobs_buf:      u8[768]       // +200
    rx_raw_buf:       u8[768]       // +968
    tx_raw_buf:       u8[768]       // +1736
    tx_cobs_buf:      u8[768]       // +2504
    idem_cache:       u8[640]       // +3272 (8 * KdpIdemEntry)
end
assert KdpStubState.rx_cobs_buf == 200
assert KdpStubState.idem_cache == 3272
assert KdpStubState.SIZE == 3912
