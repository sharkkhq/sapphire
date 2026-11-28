// tools/kyogre_fuzz/t_gpu_pm4.asm
// Fuzz target "gpu_pm4" — fuzzes std/gpu/adreno/pm4.asm and std/gpu/adreno/gfx.asm:
//   1. Randomized valid GfxDrawDesc (indexed & non-indexed, depth enabled/disabled, cull 0..2,
//      branchstack, const uploads) -> gfx_emit_draw MUST succeed, and EVERY emitted PM4 packet
//      is verified by a native AArch64 PM4 Type-4 / Type-7 odd-parity header & framing decoder!
//   2. Atomic rollback check: on tight capacity (0..exact-1), gfx_emit_draw MUST return 0 and
//      leave Pm4Stream.dwords completely unchanged (zero partial writes, zero guard-page faults).
//   3. Mutated GfxDrawDesc (corrupt alignment, pitch, reg counts, cull_mode) -> if rejected,
//      dwords MUST be untouched; if accepted, PM4 decoder MUST still validate every packet!

import "std/gpu/adreno/pm4.asm" as pm4
import "std/gpu/adreno/gfx.asm" as gfx
import "core.asm" as fc

region text, requires=asimd, align=16

gp_err_valid:    byte "gpu_pm4: valid GfxDrawDesc failed gfx_emit_draw", 0
gp_err_decode:   byte "gpu_pm4: PM4 packet parity or dword framing invalid!", 0
gp_err_rollback: byte "gpu_pm4: failed gfx_emit_draw did NOT preserve Pm4Stream.dwords!", 0
gp_err_cap:      byte "gpu_pm4: tight capacity accepted instead of rolling back", 0

// Helper: odd_parity_bit(w0 = val) -> w0 = 1 if even popcount (so value|parity has odd # of 1-bits), else 0
align 4
pm4_check_odd_parity:
    // Parity of 32-bit word: XOR-fold down to bit 0; odd parity means fold == 1!
    eor w0, w0, w0, lsr 16
    eor w0, w0, w0, lsr 8
    eor w0, w0, w0, lsr 4
    eor w0, w0, w0, lsr 2
    eor w0, w0, w0, lsr 1
    and w0, w0, 1
    ret

// Native AArch64 PM4 Type-4 / Type-7 packet decoder oracle:
// decode_pm4_stream(x0=buf_u32*, x1=ndwords) -> x0=1 valid / 0 invalid
align 4
decode_pm4_stream:
    frame save x30, x19..x22 align 16
        mov x19, x0
        mov x20, x1
        mov x21, 0                      // pos
    .lp:
        cmp x21, x20
        b.eq .ok
        b.hi .bad
        ldr w22, [x19, x21, lsl 2]
        lsr w1, w22, 28
        cmp w1, 4                       // PM4 Type-4
        b.eq .t4
        cmp w1, 7                       // PM4 Type-7
        b.eq .t7
        b .bad
    .t4:
        // Type-4: bits[7:0]=cnt (with bit 7 parity), bits[27:8]=reg (with bit 27 parity)
        and w0, w22, 0xff
        bl pm4_check_odd_parity
        cmp w0, 1
        b.ne .bad
        ubfx w0, w22, 8, 20
        bl pm4_check_odd_parity
        cmp w0, 1
        b.ne .bad
        and w2, w22, 0x7f               // payload dword count
        add x21, x21, 1
        add x21, x21, x2
        b .lp
    .t7:
        // Type-7: bits[15:0]=cnt (with bit 15 parity), bits[23:16]=opcode (with bit 23 parity), bits[27:24]=0
        ubfx w1, w22, 24, 4
        cbnz w1, .bad
        and w0, w22, 0xffff
        bl pm4_check_odd_parity
        cmp w0, 1
        b.ne .bad
        ubfx w0, w22, 16, 8
        bl pm4_check_odd_parity
        cmp w0, 1
        b.ne .bad
        and w2, w22, 0x7fff             // payload dword count
        add x21, x21, 1
        add x21, x21, x2
        b .lp
    .ok:
        mov x0, 1
        b .done
    .bad:
        mov x0, 0
    .done:
    end
    ret

// fuzz_gpu_pm4_one(x0=FuzzCtx*, x1=op_idx) -> x0=0 ok / 1 fail
align 4
fuzz_gpu_pm4_one:
    frame save x30, x19..x27, locals(stream: u8[24], desc: u8[128], consts: u32[64]) align 16
        mov x19, x0
        mov x20, x1
        ldr x21, [x19, fc.FuzzCtx.frame_base]

        // ---- 1. Build a randomized valid GfxDrawDesc ----
        add x22, sp, frame.desc
        mov x0, x22
        mov x1, gfx.GfxDrawDesc.SIZE
        // Zero desc cleanly
        mov x2, 0
    .z_lp:
        str xzr, [x0, x2]
        add x2, x2, 8
        cmp x2, x1
        b.lo .z_lp

        // Width & height in {64, 128, 256, 512}
        mov x0, x19
        mov x1, 0
        mov x2, 3
        bl fc.fuzz_prng_range
        mov x23, 64
        lsl x23, x23, x0                // width
        mov x0, x19
        mov x1, 0
        mov x2, 3
        bl fc.fuzz_prng_range
        mov x24, 64
        lsl x24, x24, x0                // height

        movi x0, 0x10000
        str x0,  [x22, gfx.GfxDrawDesc.color_gpu_va]
        lsl w1, w23, 2                  // color_pitch = width * 4 (multiple of 256 -> multiple of 64)
        str w1,  [x22, gfx.GfxDrawDesc.color_pitch]
        str w23, [x22, gfx.GfxDrawDesc.width]
        str w24, [x22, gfx.GfxDrawDesc.height]

        // Enable TILE6_3 depth 50% of the time
        mov x0, x19
        mov x1, 50
        bl fc.fuzz_prng_pct
        cbz x0, .no_depth
        movi x0, 0x80000                // 4096B aligned
        str x0,  [x22, gfx.GfxDrawDesc.depth_gpu_va]
        lsl w1, w23, 2                  // 256B aligned (>= align_up(w,64)*4)
        str w1,  [x22, gfx.GfxDrawDesc.depth_pitch]
    .no_depth:
        movi x0, 0x2000
        str x0,  [x22, gfx.GfxDrawDesc.vs_gpu_va]
        mov w0, 2
        str w0,  [x22, gfx.GfxDrawDesc.vs_instrlen]
        movi w0, 6 | (4 << 16)          // full_regs=6, branchstack=4
        str w0,  [x22, gfx.GfxDrawDesc.vs_full_regs]
        mov w0, 4
        str w0,  [x22, gfx.GfxDrawDesc.vs_const_vec4s]
        str w0,  [x22, gfx.GfxDrawDesc.vs_const_upload_vec4s]
        add x0, sp, frame.consts
        str x0,  [x22, gfx.GfxDrawDesc.vs_consts_ptr]

        movi x0, 0x3000
        str x0,  [x22, gfx.GfxDrawDesc.fs_gpu_va]
        mov w0, 2
        str w0,  [x22, gfx.GfxDrawDesc.fs_instrlen]
        mov w0, 4
        str w0,  [x22, gfx.GfxDrawDesc.fs_full_regs]
        str w0,  [x22, gfx.GfxDrawDesc.fs_const_vec4s]
        str wzr, [x22, gfx.GfxDrawDesc.fs_const_upload_vec4s]

        movi x0, 0x4000
        str x0,  [x22, gfx.GfxDrawDesc.vb_gpu_va]
        mov w0, 1024
        str w0,  [x22, gfx.GfxDrawDesc.vb_size]
        mov w0, 32
        str w0,  [x22, gfx.GfxDrawDesc.vb_stride]

        // Indexed 50%, non-indexed 50%
        mov x0, x19
        mov x1, 50
        bl fc.fuzz_prng_pct
        cbz x0, .no_ib
        movi x0, 0x5000
        str x0,  [x22, gfx.GfxDrawDesc.ib_gpu_va]
    .no_ib:
        mov w0, 36
        str w0,  [x22, gfx.GfxDrawDesc.vertex_count]
        mov x0, x19
        mov x1, 0
        mov x2, 2
        bl fc.fuzz_prng_range
        str w0,  [x22, gfx.GfxDrawDesc.cull_mode]

        // Emit into guarded out0 (cap 2048 dwords)
        add x0, x19, fc.FuzzCtx.out0_base
        mov x1, 2048 * 4
        mov x2, 4
        bl fc.fuzz_guard_place_aligned
        mov x25, x0
        add x26, sp, frame.stream
        str x26, [x21, fc.AbiFrame.in_x0]
        str x25, [x21, fc.AbiFrame.in_x1]
        mov x2, 2048
        str x2,  [x21, fc.AbiFrame.in_x2]
        mov x0, x19
        adr x1, pm4.pm4_init
        bl fc.fuzz_call
        cbnz x0, .fail

        str x26, [x21, fc.AbiFrame.in_x0]
        str x22, [x21, fc.AbiFrame.in_x1]
        mov x0, x19
        adr x1, gfx.gfx_emit_draw
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cmp x0, 1
        b.ne .bad_valid

        // Decode EVERY PM4 packet in [0, dwords) with strict Type-4/Type-7 odd-parity oracle!
        ldr x27, [x26, pm4.Pm4Stream.dwords]
        mov x0, x25
        mov x1, x27
        bl decode_pm4_stream
        cmp x0, 1
        b.ne .bad_decode
        mov x0, x19
        mov x1, x27
        bl fc.fuzz_mix

        // ---- 2. Atomic rollback on tight capacity (cap in [3 .. dwords-1]) ----
        mov x0, x19
        mov x1, 3
        sub x2, x27, 1
        bl fc.fuzz_prng_range
        mov x24, x0                     // tight_cap
        add x0, x19, fc.FuzzCtx.out1_base
        lsl x1, x24, 2
        mov x2, 4
        bl fc.fuzz_guard_place_aligned
        str x26, [x21, fc.AbiFrame.in_x0]
        str x0,  [x21, fc.AbiFrame.in_x1]
        str x24, [x21, fc.AbiFrame.in_x2]
        mov x0, x19
        adr x1, pm4.pm4_init
        bl fc.fuzz_call
        cbnz x0, .fail
        mov x1, 2
        str x1, [x26, pm4.Pm4Stream.dwords] // pre-existing dwords = 2
        str x26, [x21, fc.AbiFrame.in_x0]
        str x22, [x21, fc.AbiFrame.in_x1]
        mov x0, x19
        adr x1, gfx.gfx_emit_draw
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cbnz x0, .bad_cap
        ldr x1, [x26, pm4.Pm4Stream.dwords]
        cmp x1, 2
        b.ne .bad_rollback

        // ---- 3. Mutated GfxDrawDesc -> either atomic rollback (0) OR valid PM4 stream (1) ----
        mov x0, x19
        mov x1, x22
        mov x2, gfx.GfxDrawDesc.SIZE
        mov x3, gfx.GfxDrawDesc.SIZE
        mov x4, 3
        bl fc.fuzz_mutate_bytes
        // Keep const pointers safe if upload count mutated nonzero (avoid arbitrary wild pointer deref)
        add x0, sp, frame.consts
        str x0, [x22, gfx.GfxDrawDesc.vs_consts_ptr]
        str x0, [x22, gfx.GfxDrawDesc.fs_consts_ptr]
        // Cap upload vec4s to <= 16 so our 64-u32 local consts buffer stays in bounds
        ldr w1, [x22, gfx.GfxDrawDesc.vs_const_upload_vec4s]
        cmp w1, 16
        b.ls .u1_ok
        and w1, w1, 15
        str w1, [x22, gfx.GfxDrawDesc.vs_const_upload_vec4s]
    .u1_ok:
        ldr w1, [x22, gfx.GfxDrawDesc.fs_const_upload_vec4s]
        cmp w1, 16
        b.ls .u2_ok
        and w1, w1, 15
        str w1, [x22, gfx.GfxDrawDesc.fs_const_upload_vec4s]
    .u2_ok:
        str x26, [x21, fc.AbiFrame.in_x0]
        str x25, [x21, fc.AbiFrame.in_x1]
        mov x2, 2048
        str x2,  [x21, fc.AbiFrame.in_x2]
        mov x0, x19
        adr x1, pm4.pm4_init
        bl fc.fuzz_call
        cbnz x0, .fail
        str x26, [x21, fc.AbiFrame.in_x0]
        str x22, [x21, fc.AbiFrame.in_x1]
        mov x0, x19
        adr x1, gfx.gfx_emit_draw
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cbz x0, .mut_rej
        ldr x1, [x26, pm4.Pm4Stream.dwords]
        mov x0, x25
        bl decode_pm4_stream
        cmp x0, 1
        b.ne .bad_decode
        ldr x2, [x19, fc.FuzzCtx.stat_edge]
        add x2, x2, 1
        str x2, [x19, fc.FuzzCtx.stat_edge]
        b .done_ok
    .mut_rej:
        ldr x1, [x26, pm4.Pm4Stream.dwords]
        cbnz x1, .bad_rollback
        ldr x2, [x19, fc.FuzzCtx.stat_rej]
        add x2, x2, 1
        str x2, [x19, fc.FuzzCtx.stat_rej]

    .done_ok:
        ldr x2, [x19, fc.FuzzCtx.stat_ok]
        add x2, x2, 1
        str x2, [x19, fc.FuzzCtx.stat_ok]
        mov x0, 0
        b .done

    .bad_valid:
        mov x0, x19
        adr x1, gp_err_valid
        mov x2, x20
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .bad_decode:
        mov x0, x19
        adr x1, gp_err_decode
        mov x2, x20
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .bad_rollback:
        mov x0, x19
        adr x1, gp_err_rollback
        mov x2, x20
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .bad_cap:
        mov x0, x19
        adr x1, gp_err_cap
        mov x2, x24
        mov x3, x27
        bl fc.fuzz_set_fail
        b .done
    .fail:
        mov x0, 1
    .done:
    end
    ret

end
