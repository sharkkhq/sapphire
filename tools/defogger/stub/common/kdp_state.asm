// tools/defogger/stub/common/kdp_state.asm — Layer 0: Shared KDP stub state struct (0 bytes emitted)
// Usable by both x86-64 and AArch64 bare-metal stubs.
// Dependencies: none

KDP_STUB_MAX_FRAME   = 3072         // max payload bytes (covers 2688B AVX-512 XSAVE + 16B header)
KDP_STUB_BUF_CAP     = 3328         // raw/COBS buffer capacity (> 40 + 3072 + COBS overhead)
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
    // Session & stop tracking (+0..+63)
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

    // Target description metadata (+64..+159)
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
    ptr_bytes:        u32           // +104 8 (or 2/4 for x86-16/32)
    online_cores:     u32           // +108 >= 1
    selected_core:    u32           // +112 core_id selected for READ/WRITE_REGS & STEP
    ack_mask:         u32           // +116 rendezvous ack bitmask
    timeout_mask:     u32           // +120 rendezvous timeout bitmask
    non_atomic:       u32           // +124 1 if any core timed out
    mode_bits:        u32           // +128 64, 32, or 16
    step_flags:       u32           // +132 KDP_STEP_FLAG_*
    cond_saved_rt:    u64           // +136 cumulative KSP1 false-predicate round-trips saved
    irq_halt_cap:     u32           // +144 1 if IRQ-driven UART RX break-in enabled
    ksp1_cap:         u32           // +148 1 if in-stub KSP1 conditional BPs supported
    x86_modes_cap:    u32           // +152 bitmask: 1=64, 2=32, 4=16
    bulk_xfer_cap:    u32           // +156 1 if KDP_MSG_BULK_READ/WRITE supported

    // Arch / board callback pointers (+160..+287)
    fn_putc:          u64           // +160 (ch:u8) -> void
    fn_getc:          u64           // +168 () -> ch:u8
    fn_rx_ready:      u64           // +176 () -> 0/1
    fn_read_regs:     u64           // +184 (bank:u32, dst:ptr, cap:u32) -> i64
    fn_write_regs:    u64           // +192 (bank:u32, pairs:ptr, count:u32) -> i64
    fn_read_mem:      u64           // +200 (addr:u64, dst:ptr, len:u32, out_fault:ptr) -> u32
    fn_write_mem:     u64           // +208 (addr:u64, src:ptr, len:u32, out_fault:ptr) -> u32
    fn_bp_set:        u64           // +216 (kind:u32, size:u32, addr:u64) -> i64
    fn_bp_clear:      u64           // +224 (bp_id:u32) -> i64
    fn_wp_set:        u64           // +232 (access:u32, size:u32, addr:u64) -> i64
    fn_wp_clear:      u64           // +240 (wp_id:u32) -> i64
    fn_detach:        u64           // +248 () -> void
    fn_bp_set_cond:   u64           // +256 (bp_id:u32, ksp_ptr:ptr, ksp_len:u32) -> i64
    fn_select_core:   u64           // +264 (core_id:u32) -> i64
    fn_bulk_read_regs:  u64         // +272 (bank:u32, offset:u32, dst:ptr, cap:u32, out_total:ptr) -> i64
    fn_bulk_write_regs: u64         // +280 (bank:u32, offset:u32, src:ptr, len:u32) -> i64

    // Fixed communication buffers (+288..)
    rx_cobs_buf:      u8[3328]      // +288
    rx_raw_buf:       u8[3328]      // +3616
    tx_raw_buf:       u8[3328]      // +6944
    tx_cobs_buf:      u8[3328]      // +10272
    idem_cache:       u8[640]       // +13600 (8 * KdpIdemEntry)
end
assert KdpStubState.fn_putc == 160
assert KdpStubState.rx_cobs_buf == 288
assert KdpStubState.idem_cache == 13600
assert KdpStubState.SIZE == 14240

if_arch x86_64
    contract cb_putc
        callback
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
    contract cb_getc
        callback
        inputs    none
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
    contract cb_rx_ready
        callback
        inputs    none
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 16
        stack_net 0
    end
    contract cb_read_regs
        callback
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract cb_write_regs
        callback
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract cb_read_mem
        callback
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 16
        stack_net 0
    end
    contract cb_write_mem
        callback
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract cb_bp_set
        callback
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract cb_bp_clear
        callback
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract cb_wp_set
        callback
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract cb_wp_clear
        callback
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract cb_detach
        callback
        inputs    none
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract cb_bp_set_cond
        callback
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract cb_select_core
        callback
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract cb_bulk_read_regs
        callback
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract cb_bulk_write_regs
        callback
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
elseif_arch aarch64
    contract cb_putc
        callback
        inputs    x0
        outputs   none
        clobbers  x0..x18, x30, flags
        stack_max 16
        stack_net 0
    end
    contract cb_getc
        callback
        inputs    none
        outputs   x0
        clobbers  x1..x18, x30, flags
        stack_max 32
        stack_net 0
    end
    contract cb_rx_ready
        callback
        inputs    none
        outputs   x0
        clobbers  x1..x18, x30, flags
        stack_max 16
        stack_net 0
    end
    contract cb_read_regs
        callback
        inputs    x0, x1, x2
        outputs   x0
        clobbers  x1..x18, x30, flags
        stack_max 64
        stack_net 0
    end
    contract cb_write_regs
        callback
        inputs    x0, x1, x2
        outputs   x0
        clobbers  x1..x18, x30, flags
        stack_max 64
        stack_net 0
    end
    contract cb_read_mem
        callback
        inputs    x0, x1, x2, x3
        outputs   x0
        clobbers  x1..x18, x30, flags
        stack_max 0
        stack_net 0
    end
    contract cb_write_mem
        callback
        inputs    x0, x1, x2, x3
        outputs   x0
        clobbers  x1..x18, x30, flags
        stack_max 64
        stack_net 0
    end
    contract cb_bp_set
        callback
        inputs    x0, x1, x2
        outputs   x0
        clobbers  x1..x18, x30, flags
        stack_max 64
        stack_net 0
    end
    contract cb_bp_clear
        callback
        inputs    x0
        outputs   x0
        clobbers  x1..x18, x30, flags
        stack_max 64
        stack_net 0
    end
    contract cb_wp_set
        callback
        inputs    x0, x1, x2
        outputs   x0
        clobbers  x1..x18, x30, flags
        stack_max 64
        stack_net 0
    end
    contract cb_wp_clear
        callback
        inputs    x0
        outputs   x0
        clobbers  x1..x18, x30, flags
        stack_max 64
        stack_net 0
    end
    contract cb_detach
        callback
        inputs    none
        outputs   none
        clobbers  x0..x18, x30, flags
        stack_max 64
        stack_net 0
    end
    contract cb_bp_set_cond
        callback
        inputs    x0, x1, x2
        outputs   x0
        clobbers  x1..x18, x30, flags
        stack_max 64
        stack_net 0
    end
    contract cb_select_core
        callback
        inputs    x0
        outputs   x0
        clobbers  x1..x18, x30, flags
        stack_max 64
        stack_net 0
    end
    contract cb_bulk_read_regs
        callback
        inputs    x0, x1, x2, x3, x4
        outputs   x0
        clobbers  x1..x18, x30, flags
        stack_max 64
        stack_net 0
    end
    contract cb_bulk_write_regs
        callback
        inputs    x0, x1, x2, x3
        outputs   x0
        clobbers  x1..x18, x30, flags
        stack_max 64
        stack_net 0
    end
end
