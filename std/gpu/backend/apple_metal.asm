// std/gpu/backend/apple_metal.asm — Layer 2: Unified Zero-Cost Apple Silicon Metal Compute Backend (darwin_a64)
// Dependencies: Layer 0 (gpu/types), Layer 1 (mem), Layer 2 (gpu/apple/metal_rt).
// Implements the unified std/gpu/backend.asm symbol surface & ABI on Apple M1..M4 (Metal / AGX):
//   dev_open / dev_close / slab_alloc / slab_free / slab_sync_host / pipeline_create /
//   cmd_begin / cmd_dispatch / cmd_barrier / cmd_write32 / cmd_write64 / cmd_timestamp /
//   cmd_marker32 / cmd_end / submit / wait / poll / exec_state / fill_ops.
// Zero hidden mutable globals; 100% PIC; 0 bytes emitted on import; all routines contract-verified.

if_abi darwin_a64

import "../../mem.asm" as mem
import "../types.asm" as gt
import "../apple/metal_rt.asm" as mtl

METAL_MAX_SLABS   = 8

// Recorded command packet opcodes stored inside caller's GpuCmdBuf IB
PKT_DISPATCH      = 1                   // 8B header + 96B GpuDispatch = 104B
PKT_BARRIER       = 2                   // 8B header
PKT_WRITE32       = 3                   // 8B header + 8B va + 8B val = 24B
PKT_WRITE64       = 4                   // 8B header + 8B va + 8B val = 24B
PKT_TIMESTAMP     = 5                   // 8B header + 8B va = 16B

// Unified Apple Metal GpuDevice (288 bytes, caller-owned)
// Caller sets `dev.mctx.procs = &got_metal_procs` before `dev_open(dev)` (or calls `dev_open_procs(dev, procs)`).
struct GpuDevice
    mctx:       mtl.MetalCtx            // +0..31   (32B: device, queue, procs, _pad0)
    info:       gt.GpuDeviceInfo        // +32..79  (48B)
    fence_val:  u64                     // +80..87  (8B monotonic timeline counter)
    slab_count: u32                     // +88..91  (active slab count)
    _pad0:      u32                     // +92..95
    slab_va:    u64[METAL_MAX_SLABS]    // +96..159  (64B base CPU/GPU VA)
    slab_sz:    u64[METAL_MAX_SLABS]    // +160..223 (64B byte size)
    slab_mtl:   u64[METAL_MAX_SLABS]    // +224..287 (64B id<MTLBuffer>)
end
assert GpuDevice.SIZE == 288
assert GpuDevice.info == 32
assert GpuDevice.fence_val == 80
assert GpuDevice.slab_va == 96
assert GpuDevice.slab_sz == 160
assert GpuDevice.slab_mtl == 224

// ============================================================================
// Machine-Checkable Contracts
// ============================================================================

contract dev_open
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 128
    stack_net 0
end

contract dev_open_procs
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 128
    stack_net 0
end

contract dev_close
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 64
    stack_net 0
end

contract slab_alloc
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 224
    stack_net 0
end

contract slab_free
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 96
    stack_net 0
end

contract slab_sync_host
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract pipeline_create
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  x1..x12, flags
    stack_max 32
    stack_net 0
end

contract cmd_begin
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  x2..x5, flags
    stack_max 0
    stack_net 0
end

contract cmd_dispatch
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  x2..x11, flags
    stack_max 0
    stack_net 0
end

contract cmd_barrier
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  x2..x5, flags
    stack_max 0
    stack_net 0
end

contract cmd_write32
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  x3..x6, flags
    stack_max 0
    stack_net 0
end

contract cmd_write64
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  x3..x6, flags
    stack_max 0
    stack_net 0
end

contract cmd_timestamp
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  x2..x5, flags
    stack_max 0
    stack_net 0
end

contract cmd_marker32
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  x3..x6, flags
    stack_max 0
    stack_net 0
end

contract cmd_end
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  x1, flags
    stack_max 0
    stack_net 0
end

contract submit
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 416
    stack_net 0
end

contract wait
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract poll
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract exec_state
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract fill_ops
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  x1, flags
    stack_max 0
    stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=4

// dev_open_procs(x0=GpuDevice* dev, x1=MetalProcs* procs) -> x0=GPU_OK / -err
dev_open_procs:
    cbz x0, _do_bad_early
    str x1, [x0, GpuDevice.mctx + mtl.MetalCtx.procs]
    // fall through into dev_open

// dev_open(x0=GpuDevice* dev) -> x0=GPU_OK / -err
dev_open:
    frame save x19..x20, x29, x30, align 16
        cbz x0, .do_bad
        mov x19, x0
        ldr x20, [x19, GpuDevice.mctx + mtl.MetalCtx.procs]
        cbz x20, .do_bad

        // Zero GpuDevice cleanly
        mov x0, x19
        mov x1, GpuDevice.SIZE
        bl mem.zero

        // Initialize Metal device & command queue
        mov x0, x19                     // &dev.mctx
        mov x1, x20                     // procs
        bl mtl.metal_init
        cbnz x0, .do_nodev

        // Populate GpuDeviceInfo (Apple Silicon M1..M4 / Metal)
        mov w9, gt.GPU_BACKEND_APPLE_METAL
        str w9, [x19, GpuDevice.info + gt.GpuDeviceInfo.backend_id]
        mov w9, 0x106b                  // Apple vendor ID
        str w9, [x19, GpuDevice.info + gt.GpuDeviceInfo.vendor_id]
        mov w9, 1024
        str w9, [x19, GpuDevice.info + gt.GpuDeviceInfo.max_wg_size]
        mov w9, 16
        str w9, [x19, GpuDevice.info + gt.GpuDeviceInfo.min_buf_align]
        mov w9, 64
        str w9, [x19, GpuDevice.info + gt.GpuDeviceInfo.shader_align]
        mov x0, gt.GPU_OK
        b .do_done
    .do_bad:
        mov x0, gt.GPU_ERR_INVALID
        b .do_done
    .do_nodev:
        mov x0, gt.GPU_ERR_NO_DEVICE
    .do_done:
    end
    ret

_do_bad_early:
    mov x0, gt.GPU_ERR_INVALID
    ret

// dev_close(x0=GpuDevice* dev) -> x0=GPU_OK
dev_close:
    frame save x19, x29, x30, align 16
        cbz x0, .dc_bad
        mov x19, x0
        mov x0, x19
        mov x1, GpuDevice.SIZE
        bl mem.zero
        mov x0, gt.GPU_OK
        b .dc_done
    .dc_bad:
        mov x0, gt.GPU_ERR_INVALID
    .dc_done:
    end
    ret

// slab_alloc(x0=GpuDevice* dev, x1=size_bytes, w2=flags, x3=GpuSlab* out) -> x0=GPU_OK / -err
slab_alloc:
    frame save x19..x24, x29, x30, locals(mbuf: u8[24]), align 16
        cbz x0, .sa_bad
        cbz x1, .sa_bad
        cbz x3, .sa_bad
        mov x19, x0                     // dev
        mov x20, x1                     // size_bytes
        mov w21, w2                     // flags
        mov x22, x3                     // GpuSlab* out

        // Find a free slab slot in 0..METAL_MAX_SLABS-1
        mov x23, 0
    .sa_find:
        add x9, x19, GpuDevice.slab_mtl
        ldr x10, [x9, x23, lsl 3]
        cbz x10, .sa_slot
        add x23, x23, 1
        cmp x23, METAL_MAX_SLABS
        b.lt .sa_find
        mov x0, gt.GPU_ERR_OOM
        b .sa_done

    .sa_slot:
        mov x0, x19                     // &dev.mctx
        add x1, sp, frame.mbuf
        mov x2, x20
        bl mtl.metal_buf_alloc
        cbnz x0, .sa_oom

        ldr x24, [sp, frame.mbuf + mtl.MetalBuf.mtl_buf]
        ldr x9,  [sp, frame.mbuf + mtl.MetalBuf.cpu_ptr]

        // Record in dev slab table
        add x10, x19, GpuDevice.slab_va
        str x9, [x10, x23, lsl 3]
        add x10, x19, GpuDevice.slab_sz
        str x20, [x10, x23, lsl 3]
        add x10, x19, GpuDevice.slab_mtl
        str x24, [x10, x23, lsl 3]
        ldr w11, [x19, GpuDevice.slab_count]
        add w11, w11, 1
        str w11, [x19, GpuDevice.slab_count]

        // Populate GpuSlab* out (cpu_va == gpu_va on Apple Silicon unified memory)
        str x9, [x22, gt.GpuSlab.gpu_va]
        str x9, [x22, gt.GpuSlab.cpu_va]
        str x20, [x22, gt.GpuSlab.size]
        add w12, w23, 1
        str w12, [x22, gt.GpuSlab.handle]
        str wzr, [x22, gt.GpuSlab.resource]
        str w21, [x22, gt.GpuSlab.flags]
        mov w12, gt.GPU_BACKEND_APPLE_METAL
        str w12, [x22, gt.GpuSlab.backend_tag]
        str xzr, [x22, gt.GpuSlab._pad0]
        mov x0, gt.GPU_OK
        b .sa_done

    .sa_bad:
        mov x0, gt.GPU_ERR_INVALID
        b .sa_done
    .sa_oom:
        mov x0, gt.GPU_ERR_OOM
    .sa_done:
    end
    ret

// slab_free(x0=GpuDevice* dev, x1=GpuSlab* slab) -> x0=GPU_OK / -err
slab_free:
    frame save x19..x21, x29, x30, align 16
        cbz x0, .sf_bad
        cbz x1, .sf_bad
        mov x19, x0
        mov x20, x1
        ldr w21, [x20, gt.GpuSlab.handle]
        cbz w21, .sf_bad
        sub w21, w21, 1
        cmp w21, METAL_MAX_SLABS
        b.hs .sf_bad

        add x9, x19, GpuDevice.slab_va
        str xzr, [x9, x21, lsl 3]
        add x9, x19, GpuDevice.slab_sz
        str xzr, [x9, x21, lsl 3]
        add x9, x19, GpuDevice.slab_mtl
        str xzr, [x9, x21, lsl 3]
        ldr w10, [x19, GpuDevice.slab_count]
        cbz w10, .sf_z
        sub w10, w10, 1
        str w10, [x19, GpuDevice.slab_count]
    .sf_z:
        mov x0, x20
        mov x1, gt.GpuSlab.SIZE
        bl mem.zero
        mov x0, gt.GPU_OK
        b .sf_done
    .sf_bad:
        mov x0, gt.GPU_ERR_INVALID
    .sf_done:
    end
    ret

// slab_sync_host(x0=GpuDevice*, x1=GpuSlab*, x2=offset, x3=len) -> x0=GPU_OK
slab_sync_host:
    mov x0, gt.GPU_OK
    ret

// pipeline_create(x0=GpuPipeline* out, x1=GpuShaderDesc* desc, x2=GpuArena* arena_unused) -> x0=GPU_OK / -err
// Stores MSL C-string ptr in out.code_buf.cpu_va and defers PSO compilation until first submit() (cached in code_buf.gpu_va).
pipeline_create:
    cbz x0, .pc_bad
    cbz x1, .pc_bad
    ldr x3, [x1, gt.GpuShaderDesc.code_ptr]
    cbz x3, .pc_bad
    ldr x4, [x1, gt.GpuShaderDesc.code_bytes]
    str xzr, [x0, gt.GpuPipeline.code_buf + gt.GpuBuffer.gpu_va]  // cached PSO = 0 (lazy compile)
    str x3,  [x0, gt.GpuPipeline.code_buf + gt.GpuBuffer.cpu_va]  // MSL source C-string
    str x4,  [x0, gt.GpuPipeline.code_buf + gt.GpuBuffer.size]
    str xzr, [x0, gt.GpuPipeline.code_buf + gt.GpuBuffer.offset]
    str wzr, [x0, gt.GpuPipeline.code_buf + gt.GpuBuffer.flags]
    str wzr, [x0, gt.GpuPipeline.code_buf + gt.GpuBuffer._pad0]
    str x4,  [x0, gt.GpuPipeline.code_bytes]
    ldr w5, [x1, gt.GpuShaderDesc.local_x]
    cmp w5, 0
    mov w6, 1
    csel w5, w6, w5, eq
    str w5, [x0, gt.GpuPipeline.local_x]
    ldr w5, [x1, gt.GpuShaderDesc.local_y]
    cmp w5, 0
    csel w5, w6, w5, eq
    str w5, [x0, gt.GpuPipeline.local_y]
    ldr w5, [x1, gt.GpuShaderDesc.local_z]
    cmp w5, 0
    csel w5, w6, w5, eq
    str w5, [x0, gt.GpuPipeline.local_z]
    ldr w5, [x1, gt.GpuShaderDesc.num_bufs]
    str w5, [x0, gt.GpuPipeline.num_bufs]
    mov x0, gt.GPU_OK
    ret
.pc_bad:
    mov x0, gt.GPU_ERR_INVALID
    ret

// cmd_begin(x0=GpuCmdBuf* cb, x1=GpuBuffer* ib_buf) -> x0=GPU_OK / GPU_ERR_INVALID
cmd_begin:
    cbz x0, .cb_bad
    cbz x1, .cb_bad
    ldr x2, [x1, gt.GpuBuffer.gpu_va]
    ldr x3, [x1, gt.GpuBuffer.cpu_va]
    ldr x4, [x1, gt.GpuBuffer.size]
    cbz x3, .cb_bad
    cmp x4, 128
    b.lo .cb_bad
    str x2, [x0, gt.GpuCmdBuf.ib_gpu_va]
    str x3, [x0, gt.GpuCmdBuf.ib_cpu_va]
    str x4, [x0, gt.GpuCmdBuf.ib_cap_bytes]
    str xzr, [x0, gt.GpuCmdBuf.cursor_bytes]
    str wzr, [x0, gt.GpuCmdBuf.dispatch_count]
    str wzr, [x0, gt.GpuCmdBuf.flags]
    str wzr, [x0, gt.GpuCmdBuf.err]
    mov x0, gt.GPU_OK
    ret
.cb_bad:
    mov x0, gt.GPU_ERR_INVALID
    ret

// cmd_dispatch(x0=GpuCmdBuf* cb, x1=GpuDispatch* disp) -> x0=GPU_OK / -err
cmd_dispatch:
    cbz x0, .cd_bad
    cbz x1, .cd_bad
    ldr x2, [x0, gt.GpuCmdBuf.cursor_bytes]
    ldr x3, [x0, gt.GpuCmdBuf.ib_cap_bytes]
    add x4, x2, 104                     // 8B header + 96B GpuDispatch
    cmp x4, x3
    b.hi .cd_ovf
    ldr x5, [x0, gt.GpuCmdBuf.ib_cpu_va]
    add x5, x5, x2
    mov w6, PKT_DISPATCH
    str w6, [x5, 0]
    mov w6, 104
    str w6, [x5, 4]
    add x5, x5, 8
    // Copy 96B (6 x 16B pairs)
    ldp x8, x9, [x1, 0]
    stp x8, x9, [x5, 0]
    ldp x8, x9, [x1, 16]
    stp x8, x9, [x5, 16]
    ldp x8, x9, [x1, 32]
    stp x8, x9, [x5, 32]
    ldp x8, x9, [x1, 48]
    stp x8, x9, [x5, 48]
    ldp x8, x9, [x1, 64]
    stp x8, x9, [x5, 64]
    ldp x8, x9, [x1, 80]
    stp x8, x9, [x5, 80]
    str x4, [x0, gt.GpuCmdBuf.cursor_bytes]
    ldr w6, [x0, gt.GpuCmdBuf.dispatch_count]
    add w6, w6, 1
    str w6, [x0, gt.GpuCmdBuf.dispatch_count]
    mov x0, gt.GPU_OK
    ret
.cd_ovf:
    mov w6, gt.GPU_ERR_OVERFLOW
    str w6, [x0, gt.GpuCmdBuf.err]
    mov x0, gt.GPU_ERR_OVERFLOW
    ret
.cd_bad:
    mov x0, gt.GPU_ERR_INVALID
    ret

// cmd_barrier(x0=GpuCmdBuf* cb, x1=scope) -> x0=GPU_OK / -err
cmd_barrier:
    cbz x0, .cbr_bad
    ldr x2, [x0, gt.GpuCmdBuf.cursor_bytes]
    ldr x3, [x0, gt.GpuCmdBuf.ib_cap_bytes]
    add x4, x2, 8
    cmp x4, x3
    b.hi .cbr_ovf
    ldr x5, [x0, gt.GpuCmdBuf.ib_cpu_va]
    add x5, x5, x2
    mov w2, PKT_BARRIER
    str w2, [x5, 0]
    mov w2, 8
    str w2, [x5, 4]
    str x4, [x0, gt.GpuCmdBuf.cursor_bytes]
    mov x0, gt.GPU_OK
    ret
.cbr_ovf:
    mov w2, gt.GPU_ERR_OVERFLOW
    str w2, [x0, gt.GpuCmdBuf.err]
    mov x0, gt.GPU_ERR_OVERFLOW
    ret
.cbr_bad:
    mov x0, gt.GPU_ERR_INVALID
    ret

// cmd_write32 / cmd_marker32(x0=GpuCmdBuf* cb, x1=gpu_va, w2=val) -> x0=GPU_OK / -err
cmd_marker32:
cmd_write32:
    cbz x0, .cw32_bad
    ldr x3, [x0, gt.GpuCmdBuf.cursor_bytes]
    ldr x4, [x0, gt.GpuCmdBuf.ib_cap_bytes]
    add x5, x3, 24
    cmp x5, x4
    b.hi .cw32_ovf
    ldr x6, [x0, gt.GpuCmdBuf.ib_cpu_va]
    add x6, x6, x3
    mov w3, PKT_WRITE32
    str w3, [x6, 0]
    mov w3, 24
    str w3, [x6, 4]
    str x1, [x6, 8]
    str w2, [x6, 16]
    str wzr, [x6, 20]
    str x5, [x0, gt.GpuCmdBuf.cursor_bytes]
    mov x0, gt.GPU_OK
    ret
.cw32_ovf:
    mov w3, gt.GPU_ERR_OVERFLOW
    str w3, [x0, gt.GpuCmdBuf.err]
    mov x0, gt.GPU_ERR_OVERFLOW
    ret
.cw32_bad:
    mov x0, gt.GPU_ERR_INVALID
    ret

// cmd_write64(x0=GpuCmdBuf* cb, x1=gpu_va, x2=val) -> x0=GPU_OK / -err
cmd_write64:
    cbz x0, .cw64_bad
    ldr x3, [x0, gt.GpuCmdBuf.cursor_bytes]
    ldr x4, [x0, gt.GpuCmdBuf.ib_cap_bytes]
    add x5, x3, 24
    cmp x5, x4
    b.hi .cw64_ovf
    ldr x6, [x0, gt.GpuCmdBuf.ib_cpu_va]
    add x6, x6, x3
    mov w3, PKT_WRITE64
    str w3, [x6, 0]
    mov w3, 24
    str w3, [x6, 4]
    str x1, [x6, 8]
    str x2, [x6, 16]
    str x5, [x0, gt.GpuCmdBuf.cursor_bytes]
    mov x0, gt.GPU_OK
    ret
.cw64_ovf:
    mov w3, gt.GPU_ERR_OVERFLOW
    str w3, [x0, gt.GpuCmdBuf.err]
    mov x0, gt.GPU_ERR_OVERFLOW
    ret
.cw64_bad:
    mov x0, gt.GPU_ERR_INVALID
    ret

// cmd_timestamp(x0=GpuCmdBuf* cb, x1=gpu_va) -> x0=GPU_OK / -err
cmd_timestamp:
    cbz x0, .cts_bad
    ldr x2, [x0, gt.GpuCmdBuf.cursor_bytes]
    ldr x3, [x0, gt.GpuCmdBuf.ib_cap_bytes]
    add x4, x2, 16
    cmp x4, x3
    b.hi .cts_ovf
    ldr x5, [x0, gt.GpuCmdBuf.ib_cpu_va]
    add x5, x5, x2
    mov w2, PKT_TIMESTAMP
    str w2, [x5, 0]
    mov w2, 16
    str w2, [x5, 4]
    str x1, [x5, 8]
    str x4, [x0, gt.GpuCmdBuf.cursor_bytes]
    mov x0, gt.GPU_OK
    ret
.cts_ovf:
    mov w2, gt.GPU_ERR_OVERFLOW
    str w2, [x0, gt.GpuCmdBuf.err]
    mov x0, gt.GPU_ERR_OVERFLOW
    ret
.cts_bad:
    mov x0, gt.GPU_ERR_INVALID
    ret

// cmd_end(x0=GpuCmdBuf* cb) -> x0=GPU_OK / -err
cmd_end:
    cbz x0, .ce_bad
    ldr w1, [x0, gt.GpuCmdBuf.err]
    cbnz w1, .ce_err
    mov x0, gt.GPU_OK
    ret
.ce_err:
    sxtw x0, w1
    ret
.ce_bad:
    mov x0, gt.GPU_ERR_INVALID
    ret

// submit(x0=GpuDevice* dev, x1=GpuCmdBuf* cb, x2=GpuFence* out_fence) -> x0=GPU_OK / -err
submit:
    frame save x19..x27, x29, x30, locals(mcmd: u8[24], mkern: u8[16], grid: u64[3], tg: u64[3], sel_pso: u64, sel_buf: u64, sel_bytes: u64, sel_disp: u64, out_fence: u64), align 16
        cbz x0, .sub_bad
        cbz x1, .sub_bad
        mov x19, x0                     // dev
        mov x20, x1                     // cb
        str x2, [sp, frame.out_fence]
        ldr x21, [x19, GpuDevice.mctx + mtl.MetalCtx.procs]

        // Begin batched Metal command buffer + compute encoder
        mov x0, x19
        add x1, sp, frame.mcmd
        bl mtl.metal_cmd_begin
        cbnz x0, .sub_io

        // Resolve Metal compute encoder selectors once for the entire batch
        adr x0, _am_sel_pso
        ldr x9, [x21, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        str x0, [sp, frame.sel_pso]

        adr x0, _am_sel_buf
        ldr x9, [x21, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        str x0, [sp, frame.sel_buf]

        adr x0, _am_sel_bytes
        ldr x9, [x21, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        str x0, [sp, frame.sel_bytes]

        adr x0, _am_sel_disp
        ldr x9, [x21, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        str x0, [sp, frame.sel_disp]

        // Walk packet stream [ib_cpu_va, ib_cpu_va + cursor_bytes)
        ldr x22, [x20, gt.GpuCmdBuf.ib_cpu_va]
        ldr x23, [x20, gt.GpuCmdBuf.cursor_bytes]
        add x23, x22, x23               // end ptr
        ldr x24, [sp, frame.mcmd + mtl.MetalCmdBuf.enc]

    .sub_pkt_lp:
        cmp x22, x23
        b.hs .sub_commit
        ldr w9, [x22, 0]                // op
        ldr w25, [x22, 4]               // pkt_len
        cmp w9, PKT_DISPATCH
        b.ne .sub_pkt_next

        // Handle PKT_DISPATCH (disp = x22 + 8)
        add x26, x22, 8                 // GpuDispatch*
        ldr x27, [x26, gt.GpuDispatch.pipeline_ptr]
        cbz x27, .sub_pkt_next

        // Lazy-compile MSL -> MTLComputePipelineState once per GpuPipeline
        ldr x2, [x27, gt.GpuPipeline.code_buf + gt.GpuBuffer.gpu_va]
        cbnz x2, .sub_have_pso
        mov x0, x19                     // &dev.mctx
        add x1, sp, frame.mkern
        ldr x2, [x27, gt.GpuPipeline.code_buf + gt.GpuBuffer.cpu_va]
        adr x3, _am_fn_main
        bl mtl.metal_compile_msl
        cbnz x0, .sub_io_end
        ldr x2, [sp, frame.mkern + mtl.MetalKernel.pso]
        str x2, [x27, gt.GpuPipeline.code_buf + gt.GpuBuffer.gpu_va]

    .sub_have_pso:
        // [enc setComputePipelineState:pso]
        mov x0, x24
        ldr x1, [sp, frame.sel_pso]
        ldr x9, [x21, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3

        // Bind buf_va[0..3] by resolving each sub-allocated VA to (slab_mtl[i], va - slab_va[i])
        mov x10, 0                      // slot 0..3
    .sub_buf_lp:
        add x11, x26, gt.GpuDispatch.buf_va
        ldr x12, [x11, x10, lsl 3]      // target VA
        cbz x12, .sub_buf_nx

        // Scan dev.slab_va[0..METAL_MAX_SLABS-1]
        mov x13, 0
    .sub_slab_scan:
        add x14, x19, GpuDevice.slab_mtl
        ldr x2, [x14, x13, lsl 3]       // id<MTLBuffer>
        cbz x2, .sub_slab_nx
        add x14, x19, GpuDevice.slab_va
        ldr x15, [x14, x13, lsl 3]      // base VA
        cmp x12, x15
        b.lo .sub_slab_nx
        sub x3, x12, x15                // byte offset within slab
        add x14, x19, GpuDevice.slab_sz
        ldr x15, [x14, x13, lsl 3]
        cmp x3, x15
        b.hs .sub_slab_nx

        // Found owning slab! [enc setBuffer:mtl_buf offset:off atIndex:slot]
        // Save loop counters x10 in callee-saved? Use stack? Even simpler: keep x10 in x25? Wait x25=pkt_len!
        // We only have 4 slots; reload pkt_len from [x22, 4] after the loop!
        mov x25, x10                    // preserve slot index across objc_msgSend
        mov x0, x24
        ldr x1, [sp, frame.sel_buf]
        mov x4, x25
        ldr x9, [x21, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_5
        mov x10, x25
        b .sub_buf_nx

    .sub_slab_nx:
        add x13, x13, 1
        cmp x13, METAL_MAX_SLABS
        b.lt .sub_slab_scan

    .sub_buf_nx:
        add x10, x10, 1
        cmp x10, 4
        b.lt .sub_buf_lp

        // Bind uniforms[0..num_uniforms-1] at buffer(4) via [enc setBytes:&disp.uniforms length:len atIndex:4]
        ldr w10, [x26, gt.GpuDispatch.num_uniforms]
        cbz w10, .sub_no_unif
        mov x0, x24
        ldr x1, [sp, frame.sel_bytes]
        add x2, x26, gt.GpuDispatch.uniforms
        lsl x3, x10, 2                  // bytes = num_uniforms * 4
        mov x4, 4
        ldr x9, [x21, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_5
    .sub_no_unif:

        // [enc dispatchThreadgroups:grid threadsPerThreadgroup:tg]
        ldr w0, [x26, gt.GpuDispatch.grid_x]
        ldr w1, [x26, gt.GpuDispatch.grid_y]
        ldr w2, [x26, gt.GpuDispatch.grid_z]
        str x0, [sp, frame.grid + 0]
        str x1, [sp, frame.grid + 8]
        str x2, [sp, frame.grid + 16]
        ldr w0, [x27, gt.GpuPipeline.local_x]
        ldr w1, [x27, gt.GpuPipeline.local_y]
        ldr w2, [x27, gt.GpuPipeline.local_z]
        str x0, [sp, frame.tg + 0]
        str x1, [sp, frame.tg + 8]
        str x2, [sp, frame.tg + 16]

        mov x0, x24
        ldr x1, [sp, frame.sel_disp]
        add x2, sp, frame.grid
        add x3, sp, frame.tg
        ldr x9, [x21, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_4

        ldr w25, [x22, 4]               // reload pkt_len
    .sub_pkt_next:
        add x22, x22, x25
        b .sub_pkt_lp

    .sub_commit:
        mov x0, x19
        add x1, sp, frame.mcmd
        bl mtl.metal_cmd_submit_wait

        // Replay post-completion CPU/GPU coherent marker writes (PKT_WRITE32 / PKT_WRITE64 / PKT_TIMESTAMP)
        ldr x22, [x20, gt.GpuCmdBuf.ib_cpu_va]
        ldr x23, [x20, gt.GpuCmdBuf.cursor_bytes]
        add x23, x22, x23
    .sub_post_lp:
        cmp x22, x23
        b.hs .sub_post_done
        ldr w9, [x22, 0]
        ldr w10, [x22, 4]
        cmp w9, PKT_WRITE32
        b.ne .sub_p64
        ldr x11, [x22, 8]
        ldr w12, [x22, 16]
        str w12, [x11]
        b .sub_post_nx
    .sub_p64:
        cmp w9, PKT_WRITE64
        b.ne .sub_pts
        ldr x11, [x22, 8]
        ldr x12, [x22, 16]
        str x12, [x11]
        b .sub_post_nx
    .sub_pts:
        cmp w9, PKT_TIMESTAMP
        b.ne .sub_post_nx
        ldr x11, [x22, 8]
        mrs x12, cntvct_el0
        str x12, [x11]
    .sub_post_nx:
        add x22, x22, x10
        b .sub_post_lp
    .sub_post_done:

        // Advance timeline fence & populate optional GpuFence*
        ldr x9, [x19, GpuDevice.fence_val]
        add x9, x9, 1
        str x9, [x19, GpuDevice.fence_val]
        ldr x10, [sp, frame.out_fence]
        cbz x10, .sub_ok
        str x9, [x10, gt.GpuFence.value]
        add x11, x19, GpuDevice.fence_val
        str x11, [x10, gt.GpuFence.fence_cpu_va]
        str wzr, [x10, gt.GpuFence.sync_obj]
        mov w11, gt.GPU_BACKEND_APPLE_METAL
        str w11, [x10, gt.GpuFence.backend_tag]
    .sub_ok:
        mov x0, gt.GPU_OK
        b .sub_done

    .sub_io_end:
        mov x0, x19
        add x1, sp, frame.mcmd
        bl mtl.metal_cmd_submit_wait
    .sub_io:
        mov x0, gt.GPU_ERR_IO
        b .sub_done
    .sub_bad:
        mov x0, gt.GPU_ERR_INVALID
    .sub_done:
    end
    ret

// wait(x0=GpuDevice*, x1=GpuFence*, x2=timeout_ns) -> x0=GPU_OK
wait:
    mov x0, gt.GPU_OK
    ret

// poll(x0=GpuDevice*, x1=GpuFence*) -> x0=GPU_OK (done)
poll:
    mov x0, gt.GPU_OK
    ret

// exec_state(x0=GpuDevice*) -> x0=1 (ACTIVE)
exec_state:
    mov x0, 1
    ret

// fill_ops(x0=GpuBackendOps* ops) -> x0=GPU_OK / GPU_ERR_INVALID
fill_ops:
    cbz x0, .fo_bad
    adr x1, dev_open
    str x1, [x0, gt.GpuBackendOps.fn_dev_open]
    adr x1, dev_close
    str x1, [x0, gt.GpuBackendOps.fn_dev_close]
    adr x1, slab_alloc
    str x1, [x0, gt.GpuBackendOps.fn_slab_alloc]
    adr x1, slab_free
    str x1, [x0, gt.GpuBackendOps.fn_slab_free]
    adr x1, slab_sync_host
    str x1, [x0, gt.GpuBackendOps.fn_slab_sync_host]
    adr x1, pipeline_create
    str x1, [x0, gt.GpuBackendOps.fn_pipeline_create]
    adr x1, cmd_begin
    str x1, [x0, gt.GpuBackendOps.fn_cmd_begin]
    adr x1, cmd_dispatch
    str x1, [x0, gt.GpuBackendOps.fn_cmd_dispatch]
    adr x1, cmd_barrier
    str x1, [x0, gt.GpuBackendOps.fn_cmd_barrier]
    adr x1, cmd_write32
    str x1, [x0, gt.GpuBackendOps.fn_cmd_write32]
    adr x1, cmd_write64
    str x1, [x0, gt.GpuBackendOps.fn_cmd_write64]
    adr x1, cmd_timestamp
    str x1, [x0, gt.GpuBackendOps.fn_cmd_timestamp]
    adr x1, cmd_end
    str x1, [x0, gt.GpuBackendOps.fn_cmd_end]
    adr x1, submit
    str x1, [x0, gt.GpuBackendOps.fn_submit]
    adr x1, wait
    str x1, [x0, gt.GpuBackendOps.fn_wait]
    adr x1, poll
    str x1, [x0, gt.GpuBackendOps.fn_poll]
    mov x0, gt.GPU_OK
    ret
.fo_bad:
    mov x0, gt.GPU_ERR_INVALID
    ret

_am_sel_pso:   byte "setComputePipelineState:", 0
_am_sel_buf:   byte "setBuffer:offset:atIndex:", 0
_am_sel_bytes: byte "setBytes:length:atIndex:", 0
_am_sel_disp:  byte "dispatchThreadgroups:threadsPerThreadgroup:", 0
_am_fn_main:   byte "kyogre_main", 0

end

end
