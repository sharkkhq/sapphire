// std/gpu/adreno/cmd.asm — Layer 1: OS-Independent Adreno A7xx Command Encoder & Pipeline Builder (AArch64)
// Dependencies: Layer 0 (types.asm, pm4_regs.asm), Layer 1 (mem.asm, pm4.asm, shader_ir.asm, compute.asm).
// Zero OS/kernel dependencies; shared identically by Linux /dev/dxg and Windows 11 D3DKMT backends.
// Emits 0 bytes on import. Preserves x18 (Windows ARM64 TEB). All routines contract-verified.

if_arch aarch64

import "../types.asm" as gt
import "../mem.asm" as gmem
import "../shader_ir.asm" as shir
import "pm4_regs.asm" as pm4r
import "pm4.asm" as pm4
import "compute.asm" as adcs

// Statically verify GpuPipeline[40..72) matches ShaderArtifact[0..32) field-for-field
assert gt.GpuPipeline.code_bytes  - gt.GpuPipeline.code_bytes == shir.ShaderArtifact.code_bytes
assert gt.GpuPipeline.instr_units - gt.GpuPipeline.code_bytes == shir.ShaderArtifact.instr_units
assert gt.GpuPipeline.full_regs   - gt.GpuPipeline.code_bytes == shir.ShaderArtifact.full_regs
assert gt.GpuPipeline.const_vec4s - gt.GpuPipeline.code_bytes == shir.ShaderArtifact.const_vec4s
assert gt.GpuPipeline.buf_cbase   - gt.GpuPipeline.code_bytes == shir.ShaderArtifact.buf_cbase
assert gt.GpuPipeline.user_cbase  - gt.GpuPipeline.code_bytes == shir.ShaderArtifact.user_cbase
assert gt.GpuPipeline.branchstack - gt.GpuPipeline.code_bytes == shir.ShaderArtifact.flags

// ============================================================================
// Machine-Checkable Contracts
// ============================================================================

contract adreno_pipeline_init
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x12, flags
    stack_max 64
    stack_net 0
end

contract adreno_pipeline_create
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x12, flags
    stack_max 176
    stack_net 0
end

contract adreno_cmd_begin
    inputs    x0, x1
    outputs   x0
    clobbers  x2..x5, flags
    stack_max 0
    stack_net 0
end

contract adreno_cmd_dispatch
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x15, flags
    stack_max 352
    stack_net 0
end

contract adreno_cmd_barrier
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x12, flags
    stack_max 80
    stack_net 0
end

contract adreno_cmd_write32
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x12, flags
    stack_max 80
    stack_net 0
end

contract adreno_cmd_write64
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x12, flags
    stack_max 80
    stack_net 0
end

contract adreno_cmd_timestamp
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x12, flags
    stack_max 80
    stack_net 0
end

contract adreno_cmd_marker32
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x12, flags
    stack_max 80
    stack_net 0
end

contract adreno_cmd_end
    inputs    x0
    outputs   x0
    clobbers  x1, flags
    stack_max 0
    stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=4

// adreno_pipeline_init(x0=GpuPipeline* out, x1=GpuShaderDesc* desc, x2=GpuBuffer* code_buf) -> x0=GPU_OK / -err
adreno_pipeline_init:
    frame save x30, x19..x21 align 16
        cbz x0, .bad
        cbz x1, .bad
        cbz x2, .bad
        mov x19, x0                 // out
        mov x20, x1                 // desc
        mov x21, x2                 // code_buf

        // Validate shader binary size (nonzero, 128B aligned, matches instr_units * 128)
        ldr x3, [x20, gt.GpuShaderDesc.code_ptr]
        ldr x4, [x20, gt.GpuShaderDesc.code_bytes]
        cbz x3, .bad
        cbz x4, .bad
        tst x4, 127
        b.ne .bad
        ldr w5, [x20, gt.GpuShaderDesc.instr_units]
        cbz w5, .bad
        lsl x6, x5, 7
        cmp x6, x4
        b.ne .bad

        // Validate register, branchstack, consts, buffer, and workgroup limits
        ldr w5, [x20, gt.GpuShaderDesc.full_regs]
        cmp w5, 48
        b.hi .bad
        ldr w5, [x20, gt.GpuShaderDesc.const_vec4s]
        cmp w5, 256
        b.hi .bad
        ldr w5, [x20, gt.GpuShaderDesc.branchstack]
        and w6, w5, 0x7f            // branchstack (0..64)
        cmp w6, 64
        b.hi .bad
        ubfx w6, w5, 8, 8           // shared_kib (0..32)
        cmp w6, 32
        b.hi .bad
        lsr w6, w5, 16
        cbnz w6, .bad
        ldr w5, [x20, gt.GpuShaderDesc.num_bufs]
        cmp w5, gt.GPU_MAX_BUFFERS
        b.hi .bad
        ldr w6, [x20, gt.GpuShaderDesc.buf_cbase]
        cmp w6, 16
        b.hi .bad
        add w7, w6, w5, lsl 1
        cmp w7, 16
        b.hi .bad
        ldr w6, [x20, gt.GpuShaderDesc.user_cbase]
        cmp w6, 16
        b.hi .bad
        ldr w5, [x20, gt.GpuShaderDesc.local_x]
        ldr w6, [x20, gt.GpuShaderDesc.local_y]
        ldr w7, [x20, gt.GpuShaderDesc.local_z]
        cbz w5, .bad
        cbz w6, .bad
        cbz w7, .bad
        cmp w5, 1024
        b.hi .bad
        cmp w6, 1024
        b.hi .bad
        cmp w7, 1024
        b.hi .bad
        mul w8, w5, w6
        mul w8, w8, w7
        cmp w8, 1024
        b.hi .bad

        // Validate destination GPU code buffer (128B aligned, mapped, large enough)
        ldr x5, [x21, gt.GpuBuffer.gpu_va]
        ldr x6, [x21, gt.GpuBuffer.cpu_va]
        ldr x7, [x21, gt.GpuBuffer.size]
        cbz x5, .bad
        tst x5, 127
        b.ne .bad
        cbz x6, .bad
        cmp x7, x4
        b.lo .bad

        // Upload shader machine code to GPU memory (includes dsb sy)
        mov x0, x21
        mov x1, 0
        mov x2, x3
        mov x3, x4
        bl gmem.gpu_buf_upload
        cbnz x0, .done

        // Copy code_buf (40 B) into GpuPipeline.code_buf
        ldr x5, [x21, 0]
        str x5, [x19, 0]
        ldr x5, [x21, 8]
        str x5, [x19, 8]
        ldr x5, [x21, 16]
        str x5, [x19, 16]
        ldr x5, [x21, 24]
        str x5, [x19, 24]
        ldr x5, [x21, 32]
        str x5, [x19, 32]

        // Copy metadata fields from GpuShaderDesc[8..56) -> GpuPipeline[40..88) (48 B)
        ldr x5, [x20, 8]
        str x5, [x19, 40]
        ldr x5, [x20, 16]
        str x5, [x19, 48]
        ldr x5, [x20, 24]
        str x5, [x19, 56]
        ldr x5, [x20, 32]
        str x5, [x19, 64]
        ldr x5, [x20, 40]
        str x5, [x19, 72]
        ldr x5, [x20, 48]
        str x5, [x19, 80]

        mov x0, gt.GPU_OK
        b .done
    .bad:
        mov x0, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// adreno_pipeline_create(x0=GpuArena* code_arena, x1=GpuShaderDesc* desc, x2=GpuPipeline* out) -> x0=GPU_OK / -err
adreno_pipeline_create:
    frame save x30, x19..x23, locals(cbuf: gt.GpuBuffer) align 16
        cbz x0, .bad
        cbz x1, .bad
        cbz x2, .bad
        mov x19, x0                 // code_arena
        mov x20, x1                 // desc
        mov x21, x2                 // out

        ldr x1, [x20, gt.GpuShaderDesc.code_bytes]
        cbz x1, .bad
        ldr x22, [x19, gt.GpuArena.cursor]      // saved cursor for rollback on init failure
        ldr x23, [x19, gt.GpuArena.high_water]
        mov x0, x19
        mov x2, 128                 // A7xx 128-byte instruction cache alignment
        mov w3, gt.GPU_MEM_SHADER_CODE
        add x4, sp, frame.cbuf
        bl gmem.gpu_arena_alloc
        cbnz x0, .done

        mov x0, x21
        mov x1, x20
        add x2, sp, frame.cbuf
        bl adreno_pipeline_init
        cbz x0, .done
        str x22, [x19, gt.GpuArena.cursor]      // rollback arena on failed init
        str x23, [x19, gt.GpuArena.high_water]
        b .done
    .bad:
        mov x0, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// adreno_cmd_begin(x0=GpuCmdBuf* cmd, x1=GpuBuffer* ib_buf) -> x0=GPU_OK / GPU_ERR_INVALID
adreno_cmd_begin:
    cbz x0, .bad
    cbz x1, .bad
    ldr x2, [x1, gt.GpuBuffer.gpu_va]
    ldr x3, [x1, gt.GpuBuffer.cpu_va]
    ldr x4, [x1, gt.GpuBuffer.size]
    cbz x2, .bad
    tst x2, 3
    b.ne .bad
    cbz x3, .bad
    tst x3, 3
    b.ne .bad
    bic x4, x4, 3
    cbz x4, .bad
    str x2,  [x0, gt.GpuCmdBuf.ib_gpu_va]
    str x3,  [x0, gt.GpuCmdBuf.ib_cpu_va]
    str x4,  [x0, gt.GpuCmdBuf.ib_cap_bytes]
    str xzr, [x0, gt.GpuCmdBuf.cursor_bytes]
    str wzr, [x0, gt.GpuCmdBuf.dispatch_count]
    str wzr, [x0, gt.GpuCmdBuf.flags]
    str wzr, [x0, gt.GpuCmdBuf.err]
    str wzr, [x0, gt.GpuCmdBuf._pad0]
    mov x0, gt.GPU_OK
    ret
.bad:
    mov x0, gt.GPU_ERR_INVALID
    ret

// adreno_cmd_dispatch(x0=GpuCmdBuf* cmd, x1=GpuDispatch* disp) -> x0=GPU_OK / -err
adreno_cmd_dispatch:
    frame save x30, x19..x23, locals(stream: pm4.Pm4Stream, desc: adcs.CsDispatchDesc, consts: u32[16]) align 16
        cbz x0, .bad_nocmd
        mov x19, x0                 // cmd
        ldrsw x2, [x19, gt.GpuCmdBuf.err]
        cbnz x2, .sticky
        cbz x1, .fail_inv
        ldr x5, [x19, gt.GpuCmdBuf.ib_cpu_va]
        cbz x5, .fail_inv
        mov x20, x1                 // disp

        ldr x21, [x20, gt.GpuDispatch.pipeline_ptr]
        cbz x21, .fail_inv
        ldr w5, [x20, gt.GpuDispatch.grid_x]
        cbz w5, .fail_inv
        ldr w5, [x20, gt.GpuDispatch.grid_y]
        cbz w5, .fail_inv
        ldr w5, [x20, gt.GpuDispatch.grid_z]
        cbz w5, .fail_inv

        ldr w2, [x21, gt.GpuPipeline.num_bufs]
        cmp w2, gt.GPU_MAX_BUFFERS
        b.hi .fail_inv
        ldr w3, [x20, gt.GpuDispatch.num_uniforms]
        cmp w3, gt.GPU_MAX_UNIFORMS
        b.hi .fail_inv

        // Zero stack consts[0..15] (64 bytes = 4 vec4s)
        add x4, sp, frame.consts
        str xzr, [x4, 0]
        str xzr, [x4, 8]
        str xzr, [x4, 16]
        str xzr, [x4, 24]
        str xzr, [x4, 32]
        str xzr, [x4, 40]
        str xzr, [x4, 48]
        str xzr, [x4, 56]

        // Pack buffer 64-bit VAs at consts[buf_cbase + i*2 .. +1] (wrap-safe)
        ldr w5, [x21, gt.GpuPipeline.buf_cbase]
        cmp w5, 16
        b.hi .fail_inv
        add w6, w5, w2, lsl 1       // end_buf_slot = buf_cbase + num_bufs * 2
        cmp w6, 16
        b.hi .fail_inv
        mov w12, w5                 // save buf_cbase for overlap check
        mov w13, w6                 // save end_buf_slot
        mov w7, 0                   // i = 0
        add x8, x20, gt.GpuDispatch.buf_va
    .pack_bufs:
        cmp w7, w2
        b.hs .pack_unifs_init
        ldr x9, [x8, x7, lsl 3]
        cbz x9, .fail_inv           // bound storage buffer VA must be nonzero
        add w10, w5, w7, lsl 1
        add x11, x4, x10, lsl 2
        str w9, [x11, 0]
        lsr x9, x9, 32
        str w9, [x11, 4]
        add w7, w7, 1
        b .pack_bufs

    .pack_unifs_init:
        mov w22, w13                // max_slot = end_buf_slot
        cbz w3, .calc_v4
        ldr w5, [x21, gt.GpuPipeline.user_cbase]
        cmp w5, 16
        b.hi .fail_inv
        add w6, w5, w3              // end_unif_slot = user_cbase + num_uniforms
        cmp w6, 16
        b.hi .fail_inv
        // Reject overlap between [buf_cbase, end_buf_slot) and [user_cbase, end_unif_slot) when num_bufs > 0
        cbz w2, .no_ovl
        cmp w6, w12
        b.ls .no_ovl
        cmp w5, w13
        b.lo .fail_inv
    .no_ovl:
        cmp w6, w22
        csel w22, w6, w22, hi
        mov w7, 0
        add x8, x20, gt.GpuDispatch.uniforms
    .pack_unifs:
        cmp w7, w3
        b.hs .calc_v4
        ldr w9, [x8, x7, lsl 2]
        add w10, w5, w7
        str w9, [x4, x10, lsl 2]
        add w7, w7, 1
        b .pack_unifs

    .calc_v4:
        // upload_vec4s = ceil(max_slot / 4)
        add w22, w22, 3
        lsr w22, w22, 2

        // Build Pm4Stream view from GpuCmdBuf
        ldr x5, [x19, gt.GpuCmdBuf.ib_cpu_va]
        ldr x6, [x19, gt.GpuCmdBuf.cursor_bytes]
        ldr x7, [x19, gt.GpuCmdBuf.ib_cap_bytes]
        lsr x6, x6, 2
        lsr x7, x7, 2
        str x5, [sp, frame.stream + pm4.Pm4Stream.base]
        str x6, [sp, frame.stream + pm4.Pm4Stream.dwords]
        str x7, [sp, frame.stream + pm4.Pm4Stream.cap]

        // Populate CsDispatchDesc
        ldr x5, [x21, gt.GpuPipeline.code_buf + gt.GpuBuffer.gpu_va]
        str x5,  [sp, frame.desc + adcs.CsDispatchDesc.shader_gpu_va]
        str x4,  [sp, frame.desc + adcs.CsDispatchDesc.consts_ptr]
        add x5, x21, gt.GpuPipeline.code_bytes          // matches ShaderArtifact*
        str x5,  [sp, frame.desc + adcs.CsDispatchDesc.artifact_ptr]
        ldr w5,  [x21, gt.GpuPipeline.local_x]
        ldr w6,  [x21, gt.GpuPipeline.local_y]
        ldr w7,  [x21, gt.GpuPipeline.local_z]
        str w5,  [sp, frame.desc + adcs.CsDispatchDesc.local_x]
        str w6,  [sp, frame.desc + adcs.CsDispatchDesc.local_y]
        str w7,  [sp, frame.desc + adcs.CsDispatchDesc.local_z]
        ldr w5,  [x20, gt.GpuDispatch.grid_x]
        ldr w6,  [x20, gt.GpuDispatch.grid_y]
        ldr w7,  [x20, gt.GpuDispatch.grid_z]
        str w5,  [sp, frame.desc + adcs.CsDispatchDesc.grid_x]
        str w6,  [sp, frame.desc + adcs.CsDispatchDesc.grid_y]
        str w7,  [sp, frame.desc + adcs.CsDispatchDesc.grid_z]
        str w22, [sp, frame.desc + adcs.CsDispatchDesc.const_upload_vec4s]
        str wzr, [sp, frame.desc + adcs.CsDispatchDesc._pad0]

        add x0, sp, frame.stream
        add x1, sp, frame.desc
        bl adcs.cs_emit_dispatch
        cbz x0, .fail_ovf

        // Commit updated cursor_bytes and dispatch_count
        ldr x5, [sp, frame.stream + pm4.Pm4Stream.dwords]
        lsl x5, x5, 2
        str x5, [x19, gt.GpuCmdBuf.cursor_bytes]
        ldr w6, [x19, gt.GpuCmdBuf.dispatch_count]
        add w6, w6, 1
        str w6, [x19, gt.GpuCmdBuf.dispatch_count]
        mov x0, gt.GPU_OK
        b .done

    .fail_ovf:
        mov w2, gt.GPU_ERR_OVERFLOW
        str w2, [x19, gt.GpuCmdBuf.err]
        mov x0, gt.GPU_ERR_OVERFLOW
        b .done
    .fail_inv:
        mov w2, gt.GPU_ERR_INVALID
        str w2, [x19, gt.GpuCmdBuf.err]
        mov x0, gt.GPU_ERR_INVALID
        b .done
    .sticky:
        mov x0, x2
        b .done
    .bad_nocmd:
        mov x0, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// adreno_cmd_barrier(x0=GpuCmdBuf* cmd, w1=barrier_flags) -> x0=GPU_OK / -err
// Flush -> Drain -> Invalidate -> Drain -> Sync ME ordering for multi-pass A7xx compute coherency.
adreno_cmd_barrier:
    frame save x30, x19..x21, locals(stream: pm4.Pm4Stream) align 16
        cbz x0, .bad_nocmd
        mov x19, x0
        ldrsw x2, [x19, gt.GpuCmdBuf.err]
        cbnz x2, .sticky
        ldr x5, [x19, gt.GpuCmdBuf.ib_cpu_va]
        cbz x5, .fail_inv
        mov w20, w1
        bic w9, w20, gt.GPU_BARRIER_ALL
        cbnz w9, .fail_inv
        cbz w20, .ok

        ldr x6, [x19, gt.GpuCmdBuf.cursor_bytes]
        ldr x7, [x19, gt.GpuCmdBuf.ib_cap_bytes]
        lsr x6, x6, 2
        lsr x7, x7, 2
        str x5, [sp, frame.stream + pm4.Pm4Stream.base]
        str x6, [sp, frame.stream + pm4.Pm4Stream.dwords]
        str x7, [sp, frame.stream + pm4.Pm4Stream.cap]

        // Atomic pre-reserve: 4 dwords (flush+wmw+wfi) or 8 dwords (+inv+wfi+wfm)
        mov w9, gt.GPU_BARRIER_COMPUTE_TO_COMPUTE | gt.GPU_BARRIER_TRANSFER_TO_COMPUTE
        tst w20, w9
        mov x1, 4
        mov x2, 8
        csel x1, x2, x1, ne
        add x0, sp, frame.stream
        bl pm4.pm4_reserve
        cbz x0, .fail_ovf

        // 1. Flush dirty UCHE/L2 writes & drain before invalidating read caches
        add x0, sp, frame.stream
        mov w1, pm4r.CACHE_FLUSH7
        bl pm4.pm4_emit_event_write7_bare
        mov x21, x0

        add x0, sp, frame.stream
        bl pm4.pm4_emit_wait_mem_writes
        and x21, x21, x0

        add x0, sp, frame.stream
        bl pm4.pm4_emit_wait_for_idle
        and x21, x21, x0

        // 2. If another GPU pass will read written buffers, invalidate read caches & sync ME
        mov w9, gt.GPU_BARRIER_COMPUTE_TO_COMPUTE | gt.GPU_BARRIER_TRANSFER_TO_COMPUTE
        tst w20, w9
        b.eq .chk_res

        add x0, sp, frame.stream
        mov w1, pm4r.CACHE_INVALIDATE7
        bl pm4.pm4_emit_event_write7_bare
        and x21, x21, x0

        add x0, sp, frame.stream
        bl pm4.pm4_emit_wait_for_idle
        and x21, x21, x0

        add x0, sp, frame.stream
        bl pm4.pm4_emit_wait_for_me
        and x21, x21, x0

    .chk_res:
        cbz x21, .fail_ovf
        ldr x5, [sp, frame.stream + pm4.Pm4Stream.dwords]
        lsl x5, x5, 2
        str x5, [x19, gt.GpuCmdBuf.cursor_bytes]
    .ok:
        mov x0, gt.GPU_OK
        b .done
    .fail_ovf:
        mov w2, gt.GPU_ERR_OVERFLOW
        str w2, [x19, gt.GpuCmdBuf.err]
        mov x0, gt.GPU_ERR_OVERFLOW
        b .done
    .fail_inv:
        mov w2, gt.GPU_ERR_INVALID
        str w2, [x19, gt.GpuCmdBuf.err]
        mov x0, gt.GPU_ERR_INVALID
        b .done
    .sticky:
        mov x0, x2
        b .done
    .bad_nocmd:
        mov x0, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// adreno_cmd_write32(x0=GpuCmdBuf* cmd, x1=gpu_va, w2=val32) -> x0=GPU_OK / -err
adreno_cmd_write32:
    frame save x30, x19, locals(stream: pm4.Pm4Stream) align 16
        cbz x0, .bad_nocmd
        mov x19, x0
        ldrsw x3, [x19, gt.GpuCmdBuf.err]
        cbnz x3, .sticky
        ldr x5, [x19, gt.GpuCmdBuf.ib_cpu_va]
        cbz x5, .fail_inv
        cbz x1, .fail_inv
        tst x1, 3
        b.ne .fail_inv

        ldr x6, [x19, gt.GpuCmdBuf.cursor_bytes]
        ldr x7, [x19, gt.GpuCmdBuf.ib_cap_bytes]
        lsr x6, x6, 2
        lsr x7, x7, 2
        str x5, [sp, frame.stream + pm4.Pm4Stream.base]
        str x6, [sp, frame.stream + pm4.Pm4Stream.dwords]
        str x7, [sp, frame.stream + pm4.Pm4Stream.cap]

        add x0, sp, frame.stream
        bl pm4.pm4_emit_mem_write32
        cbz x0, .fail_ovf
        ldr x5, [sp, frame.stream + pm4.Pm4Stream.dwords]
        lsl x5, x5, 2
        str x5, [x19, gt.GpuCmdBuf.cursor_bytes]
        mov x0, gt.GPU_OK
        b .done
    .fail_ovf:
        mov w2, gt.GPU_ERR_OVERFLOW
        str w2, [x19, gt.GpuCmdBuf.err]
        mov x0, gt.GPU_ERR_OVERFLOW
        b .done
    .fail_inv:
        mov w2, gt.GPU_ERR_INVALID
        str w2, [x19, gt.GpuCmdBuf.err]
        mov x0, gt.GPU_ERR_INVALID
        b .done
    .sticky:
        mov x0, x3
        b .done
    .bad_nocmd:
        mov x0, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// adreno_cmd_write64(x0=GpuCmdBuf* cmd, x1=gpu_va, x2=val64) -> x0=GPU_OK / -err
adreno_cmd_write64:
    frame save x30, x19, locals(stream: pm4.Pm4Stream) align 16
        cbz x0, .bad_nocmd
        mov x19, x0
        ldrsw x3, [x19, gt.GpuCmdBuf.err]
        cbnz x3, .sticky
        ldr x5, [x19, gt.GpuCmdBuf.ib_cpu_va]
        cbz x5, .fail_inv
        cbz x1, .fail_inv
        tst x1, 7
        b.ne .fail_inv

        ldr x6, [x19, gt.GpuCmdBuf.cursor_bytes]
        ldr x7, [x19, gt.GpuCmdBuf.ib_cap_bytes]
        lsr x6, x6, 2
        lsr x7, x7, 2
        str x5, [sp, frame.stream + pm4.Pm4Stream.base]
        str x6, [sp, frame.stream + pm4.Pm4Stream.dwords]
        str x7, [sp, frame.stream + pm4.Pm4Stream.cap]

        add x0, sp, frame.stream
        bl pm4.pm4_emit_mem_write64
        cbz x0, .fail_ovf
        ldr x5, [sp, frame.stream + pm4.Pm4Stream.dwords]
        lsl x5, x5, 2
        str x5, [x19, gt.GpuCmdBuf.cursor_bytes]
        mov x0, gt.GPU_OK
        b .done
    .fail_ovf:
        mov w2, gt.GPU_ERR_OVERFLOW
        str w2, [x19, gt.GpuCmdBuf.err]
        mov x0, gt.GPU_ERR_OVERFLOW
        b .done
    .fail_inv:
        mov w2, gt.GPU_ERR_INVALID
        str w2, [x19, gt.GpuCmdBuf.err]
        mov x0, gt.GPU_ERR_INVALID
        b .done
    .sticky:
        mov x0, x3
        b .done
    .bad_nocmd:
        mov x0, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// adreno_cmd_timestamp(x0=GpuCmdBuf* cmd, x1=gpu_va_8b_aligned) -> x0=GPU_OK / -err
// Writes the 64-bit hardware Always-On GPU counter (19.2 MHz on Adreno X1-85) to RAM.
adreno_cmd_timestamp:
    frame save x30, x19..x20, locals(stream: pm4.Pm4Stream) align 16
        cbz x0, .bad_nocmd
        mov x19, x0
        ldrsw x3, [x19, gt.GpuCmdBuf.err]
        cbnz x3, .sticky
        ldr x5, [x19, gt.GpuCmdBuf.ib_cpu_va]
        cbz x5, .fail_inv
        cbz x1, .fail_inv
        tst x1, 7
        b.ne .fail_inv
        mov x20, x1

        ldr x6, [x19, gt.GpuCmdBuf.cursor_bytes]
        ldr x7, [x19, gt.GpuCmdBuf.ib_cap_bytes]
        lsr x6, x6, 2
        lsr x7, x7, 2
        str x5, [sp, frame.stream + pm4.Pm4Stream.base]
        str x6, [sp, frame.stream + pm4.Pm4Stream.dwords]
        str x7, [sp, frame.stream + pm4.Pm4Stream.cap]

        // Atomic pre-reserve: 4 dwords (ALWAYSON) + 1 dword (WAIT_MEM_WRITES) = 5 dwords
        add x0, sp, frame.stream
        mov x1, 5
        bl pm4.pm4_reserve
        cbz x0, .fail_ovf

        add x0, sp, frame.stream
        mov w1, pm4r.RB_DONE_TS
        mov x2, x20
        bl pm4.pm4_emit_event_write7_alwayson
        cbz x0, .fail_ovf

        add x0, sp, frame.stream
        bl pm4.pm4_emit_wait_mem_writes
        cbz x0, .fail_ovf

        ldr x5, [sp, frame.stream + pm4.Pm4Stream.dwords]
        lsl x5, x5, 2
        str x5, [x19, gt.GpuCmdBuf.cursor_bytes]
        mov x0, gt.GPU_OK
        b .done
    .fail_ovf:
        mov w2, gt.GPU_ERR_OVERFLOW
        str w2, [x19, gt.GpuCmdBuf.err]
        mov x0, gt.GPU_ERR_OVERFLOW
        b .done
    .fail_inv:
        mov w2, gt.GPU_ERR_INVALID
        str w2, [x19, gt.GpuCmdBuf.err]
        mov x0, gt.GPU_ERR_INVALID
        b .done
    .sticky:
        mov x0, x3
        b .done
    .bad_nocmd:
        mov x0, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// adreno_cmd_marker32(x0=GpuCmdBuf* cmd, x1=gpu_va, w2=val32) -> x0=GPU_OK / -err
// Emits CP_EVENT_WRITE7[CACHE_FLUSH_TS] writing a deterministic 32-bit user marker to RAM.
adreno_cmd_marker32:
    frame save x30, x19..x21, locals(stream: pm4.Pm4Stream) align 16
        cbz x0, .bad_nocmd
        mov x19, x0
        ldrsw x3, [x19, gt.GpuCmdBuf.err]
        cbnz x3, .sticky
        ldr x5, [x19, gt.GpuCmdBuf.ib_cpu_va]
        cbz x5, .fail_inv
        cbz x1, .fail_inv
        tst x1, 3
        b.ne .fail_inv
        mov x20, x1
        mov w21, w2

        ldr x6, [x19, gt.GpuCmdBuf.cursor_bytes]
        ldr x7, [x19, gt.GpuCmdBuf.ib_cap_bytes]
        lsr x6, x6, 2
        lsr x7, x7, 2
        str x5, [sp, frame.stream + pm4.Pm4Stream.base]
        str x6, [sp, frame.stream + pm4.Pm4Stream.dwords]
        str x7, [sp, frame.stream + pm4.Pm4Stream.cap]

        // Atomic pre-reserve: 5 dwords (CACHE_FLUSH_TS) + 1 dword (WAIT_MEM_WRITES) = 6 dwords
        add x0, sp, frame.stream
        mov x1, 6
        bl pm4.pm4_reserve
        cbz x0, .fail_ovf

        add x0, sp, frame.stream
        mov w1, pm4r.CACHE_FLUSH_TS
        mov x2, x20
        mov w3, w21
        bl pm4.pm4_emit_event_write7_ts32
        cbz x0, .fail_ovf

        add x0, sp, frame.stream
        bl pm4.pm4_emit_wait_mem_writes
        cbz x0, .fail_ovf

        ldr x5, [sp, frame.stream + pm4.Pm4Stream.dwords]
        lsl x5, x5, 2
        str x5, [x19, gt.GpuCmdBuf.cursor_bytes]
        mov x0, gt.GPU_OK
        b .done
    .fail_ovf:
        mov w2, gt.GPU_ERR_OVERFLOW
        str w2, [x19, gt.GpuCmdBuf.err]
        mov x0, gt.GPU_ERR_OVERFLOW
        b .done
    .fail_inv:
        mov w2, gt.GPU_ERR_INVALID
        str w2, [x19, gt.GpuCmdBuf.err]
        mov x0, gt.GPU_ERR_INVALID
        b .done
    .sticky:
        mov x0, x3
        b .done
    .bad_nocmd:
        mov x0, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// adreno_cmd_end(x0=GpuCmdBuf* cmd) -> x0=GPU_OK / -err
adreno_cmd_end:
    cbz x0, .bad
    ldrsw x1, [x0, gt.GpuCmdBuf.err]
    cbnz x1, .sticky
    ldr x1, [x0, gt.GpuCmdBuf.cursor_bytes]
    cbz x1, .bad
    dsb sy
    mov x0, gt.GPU_OK
    ret
.sticky:
    mov x0, x1
    ret
.bad:
    mov x0, gt.GPU_ERR_INVALID
    ret

end
end
