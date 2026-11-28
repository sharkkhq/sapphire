// std/gpu/adreno/pm4.asm — Layer 1: Freestanding Adreno A5xx/A6xx/A7xx PM4 Command-Stream Emitter (AArch64)
// Dependencies: Layer 0 only (std/gpu/adreno/pm4_regs.asm). Zero OS/kernel dependencies.
// Emits 0 bytes on import. All routines contract-verified by kyogre advise --contracts.
//
// Packet header formats verified against Mesa src/freedreno/common/freedreno_pm4.h:
//   PKT4: 0x40000000 | (cnt & 0x7f) | (odd_parity(cnt) << 7)
//                    | ((reg & 0x3ffff) << 8) | (odd_parity(reg) << 27)
//   PKT7: 0x70000000 | (cnt & 0x3fff) | (odd_parity(cnt) << 15)
//                    | ((op & 0x7f) << 16) | (odd_parity(op) << 23)

if_arch aarch64

import "pm4_regs.asm" as pm4r

// Caller-owned PM4 command stream cursor (24 bytes)
struct Pm4Stream
    base:   u64     // base pointer to caller's u32[] buffer
    dwords: u64     // number of u32 dwords emitted so far
    cap:    u64     // buffer capacity in u32 dwords
end
assert Pm4Stream.SIZE == 24

// ============================================================================
// Machine-Checkable Contracts
// ============================================================================

contract pm4_init
    inputs    x0, x1, x2
    outputs   x0
    clobbers  none
    stack_max 0
    stack_net 0
end

contract pm4_len_bytes
    inputs    x0
    outputs   x0
    clobbers  none
    stack_max 0
    stack_net 0
end

contract pm4_push
    inputs    x0, x1
    outputs   x0
    clobbers  x2, x3, x4, flags
    stack_max 0
    stack_net 0
end

contract pm4_reserve
    inputs    x0, x1
    outputs   x0
    clobbers  x2, x3, x4, flags
    stack_max 0
    stack_net 0
end

contract pm4_odd_parity
    inputs    x0
    outputs   x0
    clobbers  x1
    stack_max 0
    stack_net 0
end

contract pm4_pkt4_hdr
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x5
    stack_max 0
    stack_net 0
end

contract pm4_pkt7_hdr
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x5
    stack_max 0
    stack_net 0
end

contract pm4_emit_pkt4_reg1
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x7, x9, x10, flags
    stack_max 16
    stack_net 0
end

contract pm4_emit_nop
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x7, x9, x10, flags
    stack_max 16
    stack_net 0
end

contract pm4_emit_wait_mem_writes
    inputs    x0
    outputs   x0
    clobbers  x1..x6, flags
    stack_max 16
    stack_net 0
end

contract pm4_emit_wait_for_idle
    inputs    x0
    outputs   x0
    clobbers  x1..x6, flags
    stack_max 16
    stack_net 0
end

contract pm4_emit_wait_for_me
    inputs    x0
    outputs   x0
    clobbers  x1..x6, flags
    stack_max 16
    stack_net 0
end

contract pm4_emit_mem_write32
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x7, x9, x10, flags
    stack_max 16
    stack_net 0
end

contract pm4_emit_mem_write64
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x7, x9, x10, flags
    stack_max 16
    stack_net 0
end

contract pm4_emit_indirect_buffer
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x7, x9, x10, flags
    stack_max 16
    stack_net 0
end

contract pm4_emit_event_write7_ts32
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x7, x9, x10, x11, flags
    stack_max 16
    stack_net 0
end

contract pm4_emit_reg_to_mem
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x7, x9, x10, x11, flags
    stack_max 16
    stack_net 0
end

contract pm4_emit_pkt4_reg2
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x7, x9, x10, flags
    stack_max 16
    stack_net 0
end

contract pm4_emit_set_marker
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x7, x9, x10, flags
    stack_max 16
    stack_net 0
end

contract pm4_emit_thread_control
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x7, x9, x10, flags
    stack_max 16
    stack_net 0
end

contract pm4_emit_event_write7_bare
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x7, x9, x10, flags
    stack_max 16
    stack_net 0
end

contract pm4_emit_event_write7_alwayson
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x7, x9, x10, flags
    stack_max 16
    stack_net 0
end

contract pm4_emit_load_state6_consts
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x7, x9, x10, x11, x12, flags
    stack_max 16
    stack_net 0
end

contract pm4_emit_exec_cs
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x7, x9, x10, x11, flags
    stack_max 16
    stack_net 0
end

contract pm4_emit_load_state6_stage
    inputs    x0, x1, x2, x3, x4, x5
    outputs   x0
    clobbers  x1..x7, x9..x14, flags
    stack_max 16
    stack_net 0
end

contract pm4_emit_draw_indx_offset
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x7, x9, x10, x11, flags
    stack_max 16
    stack_net 0
end

contract pm4_emit_draw_indx_offset_dma
    inputs    x0, x1, x2, x3, x4, x5
    outputs   x0
    clobbers  x1..x7, x9..x13, flags
    stack_max 16
    stack_net 0
end

contract pm4_emit_pkt7_1
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x7, x9, x10, flags
    stack_max 16
    stack_net 0
end

contract pm4_emit_disable_draw_states
    inputs    x0
    outputs   x0
    clobbers  x1..x7, x9, flags
    stack_max 16
    stack_net 0
end

contract pm4_emit_load_state6_raw
    inputs    x0, x1, x2, x3, x4, x5, x6
    outputs   x0
    clobbers  x1..x7, x9..x15, flags
    stack_max 16
    stack_net 0
end

contract pm4_emit_load_state6_indirect
    inputs    x0, x1, x2, x3, x4, x5
    outputs   x0
    clobbers  x1..x7, x9..x15, flags
    stack_max 16
    stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=4

// pm4_init(x0=stream, x1=buf, x2=cap_dwords) -> x0=stream
pm4_init:
    str x1, [x0, Pm4Stream.base]
    str xzr, [x0, Pm4Stream.dwords]
    str x2, [x0, Pm4Stream.cap]
    ret

// pm4_len_bytes(x0=stream) -> x0=dwords * 4
pm4_len_bytes:
    ldr x0, [x0, Pm4Stream.dwords]
    lsl x0, x0, 2
    ret

// pm4_push(x0=stream, w1=dword) -> x0=1 on success, 0 on overflow
pm4_push:
    ldr x2, [x0, Pm4Stream.dwords]
    ldr x3, [x0, Pm4Stream.cap]
    cmp x2, x3
    b.hs .full
    ldr x4, [x0, Pm4Stream.base]
    str w1, [x4, x2, lsl 2]
    add x2, x2, 1
    str x2, [x0, Pm4Stream.dwords]
    mov x0, 1
    ret
.full:
    mov x0, 0
    ret

// pm4_reserve(x0=stream, x1=needed_dwords) -> x0=1 if (cap - dwords) >= needed, else 0
pm4_reserve:
    ldr x2, [x0, Pm4Stream.dwords]
    ldr x3, [x0, Pm4Stream.cap]
    cmp x2, x3
    b.hi .no_room
    sub x4, x3, x2
    cmp x4, x1
    b.lo .no_room
    mov x0, 1
    ret
.no_room:
    mov x0, 0
    ret

// pm4_odd_parity(w0=val) -> w0=odd parity bit (0 or 1)
// Formula: (~0x6996 >> ((v ^ (v>>16) ^ (v>>8) ^ (v>>4)) & 0xf)) & 1
// Note: (~0x6996 & 0xffff) == 0x9669
pm4_odd_parity:
    eor w0, w0, w0, lsr 16
    eor w0, w0, w0, lsr 8
    eor w0, w0, w0, lsr 4
    and w0, w0, 0xf
    mov w1, 0x9669
    lsr w0, w1, w0
    and w0, w0, 1
    ret

// pm4_pkt4_hdr(w0=regindx, w1=cnt) -> w0=encoded PKT4 header
pm4_pkt4_hdr:
    movi w2, 0x3ffff
    and w2, w0, w2              // w2 = reg & 0x3ffff
    and w3, w1, 0x7f            // w3 = cnt & 0x7f
    // odd parity of reg (w2) -> w4
    eor w4, w2, w2, lsr 16
    eor w4, w4, w4, lsr 8
    eor w4, w4, w4, lsr 4
    and w4, w4, 0xf
    mov w5, 0x9669
    lsr w4, w5, w4
    and w4, w4, 1
    // odd parity of cnt (w3) -> w1
    eor w1, w3, w3, lsr 4
    and w1, w1, 0xf
    lsr w1, w5, w1
    and w1, w1, 1
    // assemble header
    movi w0, pm4r.CP_TYPE4_PKT
    orr w0, w0, w3
    orr w0, w0, w1, lsl 7
    orr w0, w0, w2, lsl 8
    orr w0, w0, w4, lsl 27
    ret

// pm4_pkt7_hdr(w0=opcode, w1=cnt) -> w0=encoded PKT7 header
pm4_pkt7_hdr:
    and w2, w0, 0x7f            // w2 = opcode & 0x7f
    and w3, w1, 0x3fff          // w3 = cnt & 0x3fff
    // odd parity of opcode (w2) -> w4
    eor w4, w2, w2, lsr 4
    and w4, w4, 0xf
    mov w5, 0x9669
    lsr w4, w5, w4
    and w4, w4, 1
    // odd parity of cnt (w3) -> w1
    eor w1, w3, w3, lsr 8
    eor w1, w1, w1, lsr 4
    and w1, w1, 0xf
    lsr w1, w5, w1
    and w1, w1, 1
    // assemble header
    movi w0, pm4r.CP_TYPE7_PKT
    orr w0, w0, w3
    orr w0, w0, w1, lsl 15
    orr w0, w0, w2, lsl 16
    orr w0, w0, w4, lsl 23
    ret

// pm4_emit_pkt4_reg1(x0=stream, w1=reg, w2=val) -> x0=1 ok / 0 overflow (atomic)
pm4_emit_pkt4_reg1:
    frame save x30 align 16
        mov x9, x0
        mov w10, w2
        mov w7, w1
        mov x1, 2
        bl pm4_reserve
        cbz x0, .done
        mov w0, w7
        mov w1, 1
        bl pm4_pkt4_hdr
        mov w1, w0
        mov x0, x9
        bl pm4_push
        mov x0, x9
        mov w1, w10
        bl pm4_push
    .done:
    end
    ret

// pm4_emit_nop(x0=stream, w1=payload_dwords) -> x0=1 ok / 0 overflow or out-of-range (atomic)
pm4_emit_nop:
    frame save x30 align 16
        mov x9, x0
        mov w10, w1
        mov w2, 0x3fff
        cmp w10, w2
        b.hi .fail
        add x1, x10, 1              // 1 header + payload_dwords
        bl pm4_reserve
        cbz x0, .done
        mov w0, pm4r.CP_NOP
        mov w1, w10
        bl pm4_pkt7_hdr
        mov w1, w0
        mov x0, x9
        bl pm4_push
    .lp:
        cbz w10, .ok
        mov x0, x9
        mov w1, 0
        bl pm4_push
        sub w10, w10, 1
        b .lp
    .ok:
        mov x0, 1
        b .done
    .fail:
        mov x0, 0
    .done:
    end
    ret

// pm4_emit_wait_mem_writes(x0=stream) -> x0=1 ok / 0 overflow
pm4_emit_wait_mem_writes:
    frame save x30 align 16
        mov x6, x0
        mov w0, pm4r.CP_WAIT_MEM_WRITES
        mov w1, 0
        bl pm4_pkt7_hdr
        mov w1, w0
        mov x0, x6
        bl pm4_push
    end
    ret

// pm4_emit_wait_for_idle(x0=stream) -> x0=1 ok / 0 overflow
pm4_emit_wait_for_idle:
    frame save x30 align 16
        mov x6, x0
        mov w0, pm4r.CP_WAIT_FOR_IDLE
        mov w1, 0
        bl pm4_pkt7_hdr
        mov w1, w0
        mov x0, x6
        bl pm4_push
    end
    ret

// pm4_emit_wait_for_me(x0=stream) -> x0=1 ok / 0 overflow
pm4_emit_wait_for_me:
    frame save x30 align 16
        mov x6, x0
        mov w0, pm4r.CP_WAIT_FOR_ME
        mov w1, 0
        bl pm4_pkt7_hdr
        mov w1, w0
        mov x0, x6
        bl pm4_push
    end
    ret

// pm4_emit_mem_write32(x0=stream, x1=gpu_va, w2=val32) -> x0=1 ok / 0 overflow (atomic)
// Payload: [addr_lo, addr_hi, val32] (cnt=3, total=4 dwords)
pm4_emit_mem_write32:
    frame save x30 align 16
        mov x9, x0
        mov x7, x1
        mov w10, w2
        mov x1, 4
        bl pm4_reserve
        cbz x0, .done
        mov w0, pm4r.CP_MEM_WRITE
        mov w1, 3
        bl pm4_pkt7_hdr
        mov w1, w0
        mov x0, x9
        bl pm4_push
        mov x0, x9
        mov w1, w7
        bl pm4_push
        mov x0, x9
        lsr x1, x7, 32
        bl pm4_push
        mov x0, x9
        mov w1, w10
        bl pm4_push
    .done:
    end
    ret

// pm4_emit_mem_write64(x0=stream, x1=gpu_va, x2=val64) -> x0=1 ok / 0 overflow (atomic)
// Payload: [addr_lo, addr_hi, val_lo, val_hi] (cnt=4, total=5 dwords)
pm4_emit_mem_write64:
    frame save x30 align 16
        mov x9, x0
        mov x7, x1
        mov x10, x2
        mov x1, 5
        bl pm4_reserve
        cbz x0, .done
        mov w0, pm4r.CP_MEM_WRITE
        mov w1, 4
        bl pm4_pkt7_hdr
        mov w1, w0
        mov x0, x9
        bl pm4_push
        mov x0, x9
        mov w1, w7
        bl pm4_push
        mov x0, x9
        lsr x1, x7, 32
        bl pm4_push
        mov x0, x9
        mov w1, w10
        bl pm4_push
        mov x0, x9
        lsr x1, x10, 32
        bl pm4_push
    .done:
    end
    ret

// pm4_emit_indirect_buffer(x0=stream, x1=ib_gpu_va, w2=ib_dwords) -> x0=1 ok / 0 overflow or out-of-range (atomic)
// Payload: [ib_lo, ib_hi, ib_dwords] (1 <= ib_dwords <= 0xfffff, cnt=3, total=4 dwords)
pm4_emit_indirect_buffer:
    frame save x30 align 16
        mov x9, x0
        mov x7, x1
        mov w10, w2
        cbz w10, .fail
        movi w3, pm4r.CP_INDIRECT_BUFFER_2_IB_SIZE_MASK
        cmp w10, w3
        b.hi .fail
        mov x1, 4
        bl pm4_reserve
        cbz x0, .done
        mov w0, pm4r.CP_INDIRECT_BUFFER
        mov w1, 3
        bl pm4_pkt7_hdr
        mov w1, w0
        mov x0, x9
        bl pm4_push
        mov x0, x9
        mov w1, w7
        bl pm4_push
        mov x0, x9
        lsr x1, x7, 32
        bl pm4_push
        mov x0, x9
        mov w1, w10
        bl pm4_push
        b .done
    .fail:
        mov x0, 0
    .done:
    end
    ret

// pm4_emit_event_write7_ts32(x0=stream, w1=event_id, x2=gpu_va, w3=val32) -> x0=1 ok / 0 overflow (atomic)
// Payload: [ctrl(EVENT | WRITE_ENABLED | EV_WRITE_USER_32B | EV_DST_RAM), addr_lo, addr_hi, val32] (cnt=4, total=5 dwords)
pm4_emit_event_write7_ts32:
    frame save x30 align 16
        mov x9, x0
        and w10, w1, pm4r.CP_EVENT_WRITE7_0_EVENT_MASK
        movi w4, pm4r.CP_EVENT_WRITE7_0_WRITE_ENABLED_MASK
        orr w10, w10, w4            // EV_WRITE_USER_32B=0, EV_DST_RAM=0
        mov x7, x2
        mov w11, w3
        mov x1, 5
        bl pm4_reserve
        cbz x0, .done
        mov w0, pm4r.CP_EVENT_WRITE7
        mov w1, 4
        bl pm4_pkt7_hdr
        mov w1, w0
        mov x0, x9
        bl pm4_push
        mov x0, x9
        mov w1, w10
        bl pm4_push
        mov x0, x9
        mov w1, w7
        bl pm4_push
        mov x0, x9
        lsr x1, x7, 32
        bl pm4_push
        mov x0, x9
        mov w1, w11
        bl pm4_push
    .done:
    end
    ret

// pm4_emit_reg_to_mem(x0=stream, w1=reg, w2=cnt, x3=gpu_va) -> x0=1 ok / 0 overflow (atomic)
// Note: per adreno_pm4.xml, hardware copies max(cnt, 1) consecutive 32-bit registers.
// Payload: [(reg & 0x3ffff) | ((cnt & 0xfff) << 18), addr_lo, addr_hi] (cnt=3, total=4 dwords)
pm4_emit_reg_to_mem:
    frame save x30 align 16
        mov x9, x0
        movi w10, pm4r.CP_REG_TO_MEM_0_REG_MASK
        and w10, w1, w10
        and w11, w2, 0xfff
        orr w10, w10, w11, lsl pm4r.CP_REG_TO_MEM_0_CNT_SHIFT
        mov x7, x3
        mov x1, 4
        bl pm4_reserve
        cbz x0, .done
        mov w0, pm4r.CP_REG_TO_MEM
        mov w1, 3
        bl pm4_pkt7_hdr
        mov w1, w0
        mov x0, x9
        bl pm4_push
        mov x0, x9
        mov w1, w10
        bl pm4_push
        mov x0, x9
        mov w1, w7
        bl pm4_push
        mov x0, x9
        lsr x1, x7, 32
        bl pm4_push
    .done:
    end
    ret

// pm4_emit_pkt4_reg2(x0=stream, w1=reg, x2=val64) -> x0=1 ok / 0 overflow (atomic)
// Writes 64-bit register pair (lo at reg, hi at reg+1), total=3 dwords.
pm4_emit_pkt4_reg2:
    frame save x30 align 16
        mov x9, x0
        mov w7, w1
        mov x10, x2
        mov x1, 3
        bl pm4_reserve
        cbz x0, .done
        mov w0, w7
        mov w1, 2
        bl pm4_pkt4_hdr
        mov w1, w0
        mov x0, x9
        bl pm4_push
        mov x0, x9
        mov w1, w10
        bl pm4_push
        mov x0, x9
        lsr x1, x10, 32
        bl pm4_push
    .done:
    end
    ret

// pm4_emit_set_marker(x0=stream, w1=marker_mode) -> x0=1 ok / 0 overflow (atomic)
pm4_emit_set_marker:
    frame save x30 align 16
        mov x9, x0
        mov w10, w1
        mov x1, 2
        bl pm4_reserve
        cbz x0, .done
        mov w0, pm4r.CP_SET_MARKER
        mov w1, 1
        bl pm4_pkt7_hdr
        mov w1, w0
        mov x0, x9
        bl pm4_push
        mov x0, x9
        mov w1, w10
        bl pm4_push
    .done:
    end
    ret

// pm4_emit_thread_control(x0=stream, w1=ctrl_bits) -> x0=1 ok / 0 overflow (atomic)
pm4_emit_thread_control:
    frame save x30 align 16
        mov x9, x0
        mov w10, w1
        mov x1, 2
        bl pm4_reserve
        cbz x0, .done
        mov w0, pm4r.CP_THREAD_CONTROL
        mov w1, 1
        bl pm4_pkt7_hdr
        mov w1, w0
        mov x0, x9
        bl pm4_push
        mov x0, x9
        mov w1, w10
        bl pm4_push
    .done:
    end
    ret

// pm4_emit_event_write7_bare(x0=stream, w1=event_id) -> x0=1 ok / 0 overflow (atomic)
// Emits CP_EVENT_WRITE7 without memory writeback (e.g. CACHE_FLUSH7 = 0x32).
pm4_emit_event_write7_bare:
    frame save x30 align 16
        mov x9, x0
        and w10, w1, pm4r.CP_EVENT_WRITE7_0_EVENT_MASK
        mov x1, 2
        bl pm4_reserve
        cbz x0, .done
        mov w0, pm4r.CP_EVENT_WRITE7
        mov w1, 1
        bl pm4_pkt7_hdr
        mov w1, w0
        mov x0, x9
        bl pm4_push
        mov x0, x9
        mov w1, w10
        bl pm4_push
    .done:
    end
    ret

// pm4_emit_event_write7_alwayson(x0=stream, w1=event_id, x2=gpu_va_8b_aligned) -> x0=1 ok / 0 fail (atomic)
// Emits CP_EVENT_WRITE7(EVENT | WRITE_ENABLED | EV_WRITE_ALWAYSON | EV_DST_RAM) writing the 64-bit
// hardware Always-On GPU counter (19.2 MHz on Adreno X1-85) to RAM. Payload: [ctrl, addr_lo, addr_hi] (cnt=3, total=4 dwords).
pm4_emit_event_write7_alwayson:
    frame save x30 align 16
        mov x9, x0
        cbz x2, .fail
        tst x2, 7
        b.ne .fail
        and w10, w1, pm4r.CP_EVENT_WRITE7_0_EVENT_MASK
        movi w4, pm4r.CP_EVENT_WRITE7_0_WRITE_ENABLED_MASK | (pm4r.EV_WRITE_ALWAYSON << pm4r.CP_EVENT_WRITE7_0_WRITE_SRC_SHIFT)
        orr w10, w10, w4
        mov x7, x2
        mov x1, 4
        bl pm4_reserve
        cbz x0, .done
        mov w0, pm4r.CP_EVENT_WRITE7
        mov w1, 3
        bl pm4_pkt7_hdr
        mov w1, w0
        mov x0, x9
        bl pm4_push
        mov x0, x9
        mov w1, w10
        bl pm4_push
        mov x0, x9
        mov w1, w7
        bl pm4_push
        mov x0, x9
        lsr x1, x7, 32
        bl pm4_push
        b .done
    .fail:
        mov x0, 0
    .done:
    end
    ret

// pm4_emit_load_state6_consts(x0=stream, w1=dst_vec4, x2=src_dwords_ptr, w3=num_vec4s) -> x0=1 ok / 0 fail (atomic)
// Emits CP_LOAD_STATE6_FRAG(SB6_CS_SHADER, ST6_CONSTANTS, SS6_DIRECT) with inline vec4 payload.
pm4_emit_load_state6_consts:
    frame save x30 align 16
        mov x9, x0
        cbz x2, .fail
        cbz w3, .fail
        cmp w3, 128
        b.hi .fail
        add w4, w1, w3
        cmp w4, 256                 // A7xx/X1-85 compute const file cap (256 vec4s)
        b.hi .fail
        mov w10, w1                 // dst_vec4
        mov x11, x2                 // src_ptr
        lsl w12, w3, 2              // dword_count = num_vec4s * 4
        add x1, x12, 4              // 1 hdr + 3 state6 dwords + dword_count
        bl pm4_reserve
        cbz x0, .done
        // PKT7 header: CP_LOAD_STATE6_FRAG, cnt = 3 + dword_count
        mov w0, pm4r.CP_LOAD_STATE6_FRAG
        add w1, w12, 3
        bl pm4_pkt7_hdr
        mov w1, w0
        mov x0, x9
        bl pm4_push
        // DW0: DST_OFF | (ST6_CONSTANTS<<14) | (SS6_DIRECT<<16) | (SB6_CS_SHADER<<18) | (num_vec4s<<22)
        and w7, w10, 0x3fff
        movi w4, (pm4r.ST6_CONSTANTS << pm4r.CP_LOAD_STATE6_0_STATE_TYPE_SHIFT) | (pm4r.SS6_DIRECT << pm4r.CP_LOAD_STATE6_0_STATE_SRC_SHIFT) | (pm4r.SB6_CS_SHADER << pm4r.CP_LOAD_STATE6_0_STATE_BLOCK_SHIFT)
        orr w7, w7, w4
        lsr w5, w12, 2              // num_vec4s
        orr w7, w7, w5, lsl pm4r.CP_LOAD_STATE6_0_NUM_UNIT_SHIFT
        mov x0, x9
        mov w1, w7
        bl pm4_push
        // DW1, DW2 = 0 (direct inline payload)
        mov x0, x9
        mov w1, 0
        bl pm4_push
        mov x0, x9
        mov w1, 0
        bl pm4_push
    .lp:
        cbz w12, .ok
        ldr w1, [x11]
        add x11, x11, 4
        mov x0, x9
        bl pm4_push
        sub w12, w12, 1
        b .lp
    .ok:
        mov x0, 1
        b .done
    .fail:
        mov x0, 0
    .done:
    end
    ret

// pm4_emit_exec_cs(x0=stream, w1=grid_x, w2=grid_y, w3=grid_z) -> x0=1 ok / 0 overflow (atomic)
pm4_emit_exec_cs:
    frame save x30 align 16
        mov x9, x0
        mov w7, w1
        mov w10, w2
        mov w11, w3
        mov x1, 5
        bl pm4_reserve
        cbz x0, .done
        mov w0, pm4r.CP_EXEC_CS
        mov w1, 4
        bl pm4_pkt7_hdr
        mov w1, w0
        mov x0, x9
        bl pm4_push
        mov x0, x9
        mov w1, 0
        bl pm4_push
        mov x0, x9
        mov w1, w7
        bl pm4_push
        mov x0, x9
        mov w1, w10
        bl pm4_push
        mov x0, x9
        mov w1, w11
        bl pm4_push
    .done:
    end
    ret

// pm4_emit_load_state6_stage(x0=stream, w1=opcode(0x32=GEOM|0x34=FRAG|0x36=SHARED), w2=state_block(0..15), w3=dst_vec4, x4=src_dwords, w5=num_vec4s) -> x0=1 ok / 0 fail
pm4_emit_load_state6_stage:
    frame save x30 align 16
        mov x9, x0
        cbz x4, .fail
        cbz w5, .fail
        cmp w5, 128
        b.hi .fail
        cmp w3, 256
        b.hs .fail
        add w6, w3, w5
        cmp w6, 256
        b.hi .fail
        cmp w2, 0xf
        b.hi .fail
        cmp w1, 0x32
        b.eq .op_ok
        cmp w1, 0x34
        b.eq .op_ok
        cmp w1, 0x36
        b.ne .fail
    .op_ok:
        mov w13, w1                 // opcode
        mov w14, w2                 // state_block
        mov w10, w3                 // dst_vec4
        mov x11, x4                 // src_ptr
        lsl w12, w5, 2              // dword_count = num_vec4s * 4
        add x1, x12, 4              // 1 hdr + 3 state6 dwords + dword_count
        bl pm4_reserve
        cbz x0, .done
        mov w0, w13
        add w1, w12, 3
        bl pm4_pkt7_hdr
        mov w1, w0
        mov x0, x9
        bl pm4_push
        // DW0: DST_OFF | (ST6_CONSTANTS<<14) | (SS6_DIRECT<<16) | (state_block<<18) | (num_vec4s<<22)
        and w7, w10, 0x3fff
        movi w4, (pm4r.ST6_CONSTANTS << pm4r.CP_LOAD_STATE6_0_STATE_TYPE_SHIFT) | (pm4r.SS6_DIRECT << pm4r.CP_LOAD_STATE6_0_STATE_SRC_SHIFT)
        orr w7, w7, w4
        and w6, w14, 0xf
        orr w7, w7, w6, lsl pm4r.CP_LOAD_STATE6_0_STATE_BLOCK_SHIFT
        lsr w5, w12, 2
        orr w7, w7, w5, lsl pm4r.CP_LOAD_STATE6_0_NUM_UNIT_SHIFT
        mov x0, x9
        mov w1, w7
        bl pm4_push
        mov x0, x9
        mov w1, 0
        bl pm4_push
        mov x0, x9
        mov w1, 0
        bl pm4_push
    .lp:
        cbz w12, .ok
        ldr w1, [x11]
        add x11, x11, 4
        mov x0, x9
        bl pm4_push
        sub w12, w12, 1
        b .lp
    .ok:
        mov x0, 1
        b .done
    .fail:
        mov x0, 0
    .done:
    end
    ret

// pm4_emit_load_state6_raw(x0=stream, w1=opcode(0x32|0x34|0x36), w2=state_block(0..15),
//                          w3=state_type(0..3), x4=src_dwords*, w5=num_unit(1..16), w6=payload_dwords) -> x0=1|0 (atomic)
// Loads arbitrary direct inline state descriptors (e.g. A6XX_TEX_MEMOBJ via ST6_SHADER=0 or A6XX_TEX_SAMP via ST6_CONSTANTS=1).
pm4_emit_load_state6_raw:
    frame save x30 align 16
        mov x9, x0
        cbz x4, .fail
        cbz w5, .fail
        cmp w5, 16
        b.hi .fail
        cbz w6, .fail
        cmp w6, 256
        b.hi .fail
        cmp w2, 16
        b.hs .fail
        cmp w3, 4
        b.hs .fail
        cmp w1, 0x32
        b.eq .op_ok
        cmp w1, 0x34
        b.eq .op_ok
        cmp w1, 0x36
        b.ne .fail
    .op_ok:
        mov w13, w1                         // opcode
        mov w14, w2                         // state_block
        mov w15, w3                         // state_type
        mov x11, x4                         // src_dwords*
        mov w10, w5                         // num_unit
        mov w12, w6                         // payload_dwords
        add x1, x12, 4                      // pkt7 hdr + 3 fixed dwords + payload_dwords
        mov x0, x9
        bl pm4_reserve
        cbz x0, .done
        mov w0, w13
        add w1, w12, 3
        bl pm4_pkt7_hdr
        mov w1, w0
        mov x0, x9
        bl pm4_push
        // DW0: DST_OFF=0 | (state_type<<14) | (SS6_DIRECT<<16) | (state_block<<18) | (num_unit<<22)
        lsl w7, w15, pm4r.CP_LOAD_STATE6_0_STATE_TYPE_SHIFT
        orr w7, w7, w14, lsl pm4r.CP_LOAD_STATE6_0_STATE_BLOCK_SHIFT
        orr w7, w7, w10, lsl pm4r.CP_LOAD_STATE6_0_NUM_UNIT_SHIFT
        mov x0, x9
        mov w1, w7
        bl pm4_push
        mov x0, x9
        mov w1, 0
        bl pm4_push
        mov x0, x9
        mov w1, 0
        bl pm4_push
    .lp:
        cbz w12, .ok
        ldr w1, [x11]
        add x11, x11, 4
        mov x0, x9
        bl pm4_push
        sub w12, w12, 1
        b .lp
    .ok:
        mov x0, 1
        b .done
    .fail:
        mov x0, 0
    .done:
    end
    ret

// pm4_emit_load_state6_indirect(x0=stream, w1=opcode(0x32|0x34|0x36), w2=state_block(0..15),
//                               w3=state_type(0..3), x4=src_gpu_va(16B aligned), w5=num_unit(1..16)) -> x0=1|0
pm4_emit_load_state6_indirect:
    frame save x30 align 16
        mov x9, x0
        cbz x4, .fail
        tst x4, 15
        b.ne .fail
        cbz w5, .fail
        cmp w5, 16
        b.hi .fail
        cmp w2, 16
        b.hs .fail
        cmp w3, 4
        b.hs .fail
        cmp w1, 0x32
        b.eq .op_ok
        cmp w1, 0x34
        b.eq .op_ok
        cmp w1, 0x36
        b.ne .fail
    .op_ok:
        mov w13, w1
        mov w14, w2
        mov w15, w3
        mov x11, x4
        mov w10, w5
        mov x0, x9
        mov x1, 4                           // pkt7 hdr + 3 fixed dwords (SS6_INDIRECT)
        bl pm4_reserve
        cbz x0, .done
        mov w0, w13
        mov w1, 3
        bl pm4_pkt7_hdr
        mov w1, w0
        mov x0, x9
        bl pm4_push
        // DW0: DST_OFF=0 | (state_type<<14) | (SS6_INDIRECT(2)<<16) | (state_block<<18) | (num_unit<<22)
        lsl w7, w15, pm4r.CP_LOAD_STATE6_0_STATE_TYPE_SHIFT
        orr w7, w7, 2 << pm4r.CP_LOAD_STATE6_0_STATE_SRC_SHIFT
        orr w7, w7, w14, lsl pm4r.CP_LOAD_STATE6_0_STATE_BLOCK_SHIFT
        orr w7, w7, w10, lsl pm4r.CP_LOAD_STATE6_0_NUM_UNIT_SHIFT
        mov x0, x9
        mov w1, w7
        bl pm4_push
        mov x0, x9
        mov w1, w11                         // src_gpu_va_lo
        bl pm4_push
        mov x0, x9
        lsr x1, x11, 32                     // src_gpu_va_hi
        bl pm4_push
        mov x0, 1
        b .done
    .fail:
        mov x0, 0
    .done:
    end
    ret
// Non-indexed hardware 3D draw (cnt=3, total=4 dwords).
pm4_emit_draw_indx_offset:
    frame save x30 align 16
        mov x9, x0
        mov w7, w1
        mov w10, w2
        mov w11, w3
        mov x1, 4
        bl pm4_reserve
        cbz x0, .done
        mov w0, pm4r.CP_DRAW_INDX_OFFSET
        mov w1, 3
        bl pm4_pkt7_hdr
        mov w1, w0
        mov x0, x9
        bl pm4_push
        mov x0, x9
        mov w1, w7
        bl pm4_push
        mov x0, x9
        mov w1, w10
        bl pm4_push
        mov x0, x9
        mov w1, w11
        bl pm4_push
    .done:
    end
    ret

// pm4_emit_draw_indx_offset_dma(x0=stream, w1=initiator, w2=num_instances, w3=num_indices, x4=ib_gpu_va, w5=max_indices) -> x0=1 ok / 0 fail (atomic)
// Indexed hardware 3D draw via DMA index buffer (cnt=7, total=8 dwords).
pm4_emit_draw_indx_offset_dma:
    frame save x30 align 16
        mov x9, x0
        cbz x4, .fail
        tst x4, 3
        b.ne .fail
        cbz w2, .fail
        cbz w3, .fail
        cmp w5, w3
        b.lo .fail
        mov w7, w1
        mov w10, w2
        mov w11, w3
        mov x12, x4
        mov w13, w5
        mov x1, 8
        bl pm4_reserve
        cbz x0, .done
        mov w0, pm4r.CP_DRAW_INDX_OFFSET
        mov w1, 7
        bl pm4_pkt7_hdr
        mov w1, w0
        mov x0, x9
        bl pm4_push
        mov x0, x9
        mov w1, w7
        bl pm4_push
        mov x0, x9
        mov w1, w10
        bl pm4_push
        mov x0, x9
        mov w1, w11
        bl pm4_push
        mov x0, x9
        mov w1, 0                   // first_index = 0
        bl pm4_push
        mov x0, x9
        mov w1, w12                 // ib_gpu_va lo
        bl pm4_push
        mov x0, x9
        lsr x1, x12, 32             // ib_gpu_va hi
        bl pm4_push
        mov x0, x9
        mov w1, w13                 // max_indices
        bl pm4_push
        b .done
    .fail:
        mov x0, 0
    .done:
    end
    ret

// pm4_emit_pkt7_1(x0=stream, w1=opcode, w2=dw0) -> x0=1 ok / 0 overflow (atomic)
pm4_emit_pkt7_1:
    frame save x30 align 16
        mov x9, x0
        mov w7, w1
        mov w10, w2
        mov x1, 2
        bl pm4_reserve
        cbz x0, .done
        mov w0, w7
        mov w1, 1
        bl pm4_pkt7_hdr
        mov w1, w0
        mov x0, x9
        bl pm4_push
        mov x0, x9
        mov w1, w10
        bl pm4_push
    .done:
    end
    ret

// pm4_emit_disable_draw_states(x0=stream) -> x0=1 ok / 0 overflow (atomic)
// Emits CP_SET_DRAW_STATE(DISABLE_ALL_GROUPS) so stale draw-state IBs cannot fire.
pm4_emit_disable_draw_states:
    frame save x30 align 16
        mov x9, x0
        mov x1, 4
        bl pm4_reserve
        cbz x0, .done
        mov w0, pm4r.CP_SET_DRAW_STATE
        mov w1, 3
        bl pm4_pkt7_hdr
        mov w1, w0
        mov x0, x9
        bl pm4_push
        mov x0, x9
        movi w1, 0x40000000         // DISABLE_ALL_GROUPS (bit 30)
        bl pm4_push
        mov x0, x9
        mov w1, 0
        bl pm4_push
        mov x0, x9
        mov w1, 0
        bl pm4_push
    .done:
    end
    ret

end
end
