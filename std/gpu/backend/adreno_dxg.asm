// std/gpu/backend/adreno_dxg.asm — Layer 2: Unified Zero-Cost Adreno A7xx Backend (Linux WSL2 /dev/dxg)
// Dependencies: Layer 0 (abi/linux, abi/dxg, gpu/types), Layer 1 (mem, gpu/mem, gpu/adreno/cmd), Layer 2 (os/linux, gpu/dxg/rt).
// Emits 0 bytes on import. Preserves x18. All routines contract-verified by kyogre advise --contracts.
//
// Zero-cost static binding:
//   import "std/gpu/backend/adreno_dxg.asm" as gpu
//   bl gpu.dev_open / gpu.slab_alloc / gpu.pipeline_create / gpu.cmd_begin / gpu.cmd_dispatch / gpu.cmd_barrier / gpu.submit / gpu.wait
// Optional runtime dispatch: call `gpu.fill_ops(&ops)` to populate a GpuBackendOps vtable.

if_arch aarch64

import "../../abi/dxg.asm" as dxg
import "../../mem.asm" as mem
import "../../os/linux.asm" as linux
import "../types.asm" as gt
import "../mem.asm" as gmem
import "../adreno/cmd.asm" as acmd
import "../dxg/rt.asm" as dxgrt

QC_ALLOC_PRIV_SIZE = 304
SLAB_MAX_BYTES     = 0xfffff000         // max 4 KiB-aligned u32 size accepted by qc_priv[16]

// Caller-owned GPU device state (128 bytes; zero hidden heap allocations)
struct GpuDevice
    fd:           i64                   // +0  /dev/dxg file descriptor (-1 if closed)
    adapter:      u32                   // +8  selected Adreno adapter handle
    device:       u32                   // +12 D3DKMT device handle
    paging_queue: u32                   // +16 D3DKMT paging queue handle
    pfence_sync:  u32                   // +20 paging queue monitored fence syncobj
    pfence_cpu:   u64                   // +24 paging fence CPU VA
    pfence_val:   u64                   // +32 latest waited paging fence value
    context:      u32                   // +40 virtual context handle
    fence_sync:   u32                   // +44 compute timeline monitored fence syncobj
    fence_gpu_va: u64                   // +48 compute fence GPU VA
    fence_cpu_va: u64                   // +56 compute fence CPU VA
    fence_val:    u64                   // +64 monotonic timeline fence counter
    info:         gt.GpuDeviceInfo      // +72..119 (48 B)
    open_flags:   u32                   // +120
    _pad0:        u32                   // +124
end
assert GpuDevice.SIZE == 128
assert GpuDevice.info == 72

// ============================================================================
// Machine-Checkable Contracts (100% PROVEN)
// ============================================================================

contract dev_open
    inputs    x0
    outputs   x0
    clobbers  x1..x12, flags
    stack_max 544
    stack_net 0
end

contract dev_close
    inputs    x0
    outputs   x0
    clobbers  x1..x9, flags
    stack_max 48
    stack_net 0
end

contract slab_alloc
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x12, flags
    stack_max 832
    stack_net 0
end

contract slab_free
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x9, flags
    stack_max 80
    stack_net 0
end

contract slab_sync_host
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x8, flags
    stack_max 64
    stack_net 0
end

contract pipeline_create
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x12, flags
    stack_max 176
    stack_net 0
end

contract cmd_begin
    inputs    x0, x1
    outputs   x0
    clobbers  x2..x5, flags
    stack_max 0
    stack_net 0
end

contract cmd_dispatch
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x15, flags
    stack_max 352
    stack_net 0
end

contract cmd_barrier
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x12, flags
    stack_max 80
    stack_net 0
end

contract cmd_write32
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x12, flags
    stack_max 80
    stack_net 0
end

contract cmd_write64
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x12, flags
    stack_max 80
    stack_net 0
end

contract cmd_timestamp
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x12, flags
    stack_max 80
    stack_net 0
end

contract cmd_marker32
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x12, flags
    stack_max 80
    stack_net 0
end

contract cmd_end
    inputs    x0
    outputs   x0
    clobbers  x1, flags
    stack_max 0
    stack_net 0
end

contract submit
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x10, flags
    stack_max 624
    stack_net 0
end

contract wait
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x10, flags
    stack_max 240
    stack_net 0
end

contract poll
    inputs    x0
    outputs   x0
    clobbers  x1, x2, flags
    stack_max 0
    stack_net 0
end

contract exec_state
    inputs    x0
    outputs   x0
    clobbers  x1..x9, flags
    stack_max 144
    stack_net 0
end

contract fill_ops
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

dxg_dev_path: cstr "/dev/dxg"
align 4

// dev_open(x0=GpuDevice*) -> x0=GPU_OK / -err
dev_open:
    frame save x30, x19..x24, locals(adapters: dxg.D3dkmtAdapterInfo[8], pq: dxg.D3dkmtCreatePagingQueue, sync: dxg.D3dkmtCreateSynchronizationObject2, vmem: dxg.D3dkmtQueryVideoMemoryInfo, clk: dxg.D3dkmtQueryClockCalibration) align 16
        cbz x0, .bad
        mov x19, x0

        // Zero entire GpuDevice and set fd = -1
        mov x0, x19
        mov x1, GpuDevice.SIZE
        bl mem.zero
        mov x1, -1
        str x1, [x19, GpuDevice.fd]

        // 1. Open /dev/dxg and tag backend_id immediately so dev_close never touches STDIN on zeroed .bss
        adr x0, dxg_dev_path
        bl dxgrt.dxg_open
        cmp x0, 0
        b.lt .no_dev
        mov x20, x0                 // x20 = fd
        str x20, [x19, GpuDevice.fd]
        mov w9, gt.GPU_BACKEND_ADRENO_DXG
        str w9, [x19, GpuDevice.info + gt.GpuDeviceInfo.backend_id]

        // 2. Enumerate adapters and select first render GPU (bit 0 set, compute-only bit 11 clear)
        mov x0, x20
        mov x1, dxg.ENUMADAPTERS_INCLUDE_COMPUTE_ONLY
        add x2, sp, frame.adapters
        mov w3, 8
        bl dxgrt.dxg_enum_adapters3
        cmp x1, 0
        b.lt .fail_io
        cbz w0, .fail_nodev
        mov w21, w0                 // count
        cmp w21, 8
        mov w9, 8
        csel w21, w9, w21, hi
        mov w22, 0                  // i = 0
        mov w23, 0                  // selected adapter handle
        add x24, sp, frame.adapters
    .enum_lp:
        cmp w22, w21
        b.hs .enum_done
        mov x9, dxg.D3dkmtAdapterInfo.SIZE
        madd x10, x22, x9, x24
        ldr w2, [x10, dxg.D3dkmtAdapterInfo.adapter_handle]
        cbz w2, .enum_nx
        mov x0, x20
        mov w1, w2
        bl dxgrt.dxg_query_adapter_type
        cmp x1, 0
        b.lt .enum_close
        tst w0, dxg.ADAPTERTYPE_RENDER_SUPPORTED
        b.eq .enum_close
        tst w0, dxg.ADAPTERTYPE_COMPUTE_ONLY
        b.ne .enum_close
        tst w0, dxg.ADAPTERTYPE_SOFTWARE_DEVICE
        b.ne .enum_close
        cbnz w23, .enum_close       // already picked primary render GPU
        mov x9, dxg.D3dkmtAdapterInfo.SIZE
        madd x10, x22, x9, x24
        ldr w23, [x10, dxg.D3dkmtAdapterInfo.adapter_handle]
        b .enum_nx
    .enum_close:
        mov x9, dxg.D3dkmtAdapterInfo.SIZE
        madd x10, x22, x9, x24
        ldr w1, [x10, dxg.D3dkmtAdapterInfo.adapter_handle]
        mov x0, x20
        bl dxgrt.dxg_close_adapter
    .enum_nx:
        add w22, w22, 1
        b .enum_lp
    .enum_done:
        cbz w23, .fail_nodev
        str w23, [x19, GpuDevice.adapter]

        // Populate GpuDeviceInfo (best-effort VRAM & GPU clock queries)
        mov w9, gt.GPU_BACKEND_ADRENO_DXG
        str w9, [x19, GpuDevice.info + gt.GpuDeviceInfo.backend_id]
        mov w9, 1024
        str w9, [x19, GpuDevice.info + gt.GpuDeviceInfo.max_wg_size]
        mov w9, 4
        str w9, [x19, GpuDevice.info + gt.GpuDeviceInfo.min_buf_align]
        mov w9, 128
        str w9, [x19, GpuDevice.info + gt.GpuDeviceInfo.shader_align]

        mov x0, x20
        mov w1, w23
        mov w2, 0                   // local VRAM segment group
        add x3, sp, frame.vmem
        bl dxgrt.dxg_query_video_mem
        cbnz x0, .skip_vmem
        ldr x9, [sp, frame.vmem + dxg.D3dkmtQueryVideoMemoryInfo.budget]
        str x9, [x19, GpuDevice.info + gt.GpuDeviceInfo.vram_bytes]
    .skip_vmem:
        mov x0, x20
        mov w1, w23
        mov w2, 0
        add x3, sp, frame.clk
        bl dxgrt.dxg_query_clock
        cbnz x0, .skip_clk
        // Packed u64 gpu_frequency at offset 12 -> read two aligned u32s
        ldr w9,  [sp, frame.clk + dxg.D3dkmtQueryClockCalibration.gpu_frequency]
        ldr w10, [sp, frame.clk + dxg.D3dkmtQueryClockCalibration.gpu_frequency + 4]
        orr x9, x9, x10, lsl 32
        str x9, [x19, GpuDevice.info + gt.GpuDeviceInfo.clock_freq_hz]
    .skip_clk:

        // 3. Create WDDM device (disable_gpu_timeout=0 for TDR safety)
        mov x0, x20
        mov w1, w23
        bl dxgrt.dxg_create_device
        cmp x1, 0
        b.lt .fail_io
        cbz w0, .fail_io
        mov w21, w0                 // w21 = device
        str w21, [x19, GpuDevice.device]

        // 4. Create paging queue
        mov x0, x20
        mov w1, w21
        add x2, sp, frame.pq
        bl dxgrt.dxg_create_paging_queue
        cmp x0, 0
        b.lt .fail_io
        ldr w9, [sp, frame.pq + dxg.D3dkmtCreatePagingQueue.paging_queue]
        str w9, [x19, GpuDevice.paging_queue]
        ldr w9, [sp, frame.pq + dxg.D3dkmtCreatePagingQueue.sync_object]
        str w9, [x19, GpuDevice.pfence_sync]
        ldr x9, [sp, frame.pq + dxg.D3dkmtCreatePagingQueue.fence_cpu_virtual_address]
        str x9, [x19, GpuDevice.pfence_cpu]

        // 5. Create virtual context on node 0 (flags=0; bit 0 is NULLRENDERING!)
        mov x0, x20
        mov w1, w21
        mov w2, 0
        mov w3, 0
        mov w4, 0
        mov w5, 0
        bl dxgrt.dxg_create_context
        cmp x1, 0
        b.lt .fail_io
        cbz w0, .fail_io
        str w0, [x19, GpuDevice.context]

        // 6. Create monitored timeline fence (initial value = 0)
        mov x0, x20
        mov w1, w21
        mov x2, 0
        add x3, sp, frame.sync
        bl dxgrt.dxg_create_monitored_fence
        cmp x0, 0
        b.lt .fail_io
        ldr w9, [sp, frame.sync + dxg.D3dkmtCreateSynchronizationObject2.sync_object]
        str w9, [x19, GpuDevice.fence_sync]
        ldr x9, [sp, frame.sync + dxg.D3dkmtCreateSynchronizationObject2.fence_gpu_va]
        str x9, [x19, GpuDevice.fence_gpu_va]
        ldr x9, [sp, frame.sync + dxg.D3dkmtCreateSynchronizationObject2.fence_cpu_va]
        str x9, [x19, GpuDevice.fence_cpu_va]

        mov x0, gt.GPU_OK
        b .done

    .fail_nodev:
        mov x0, x19
        bl dev_close
    .no_dev:
        mov x0, gt.GPU_ERR_NO_DEVICE
        b .done
    .fail_io:
        mov x0, x19
        bl dev_close
        mov x0, gt.GPU_ERR_IO
        b .done
    .bad:
        mov x0, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// dev_close(x0=GpuDevice*) -> x0=GPU_OK
dev_close:
    frame save x30, x19..x20 align 16
        cbz x0, .done
        mov x19, x0
        ldr w9, [x19, GpuDevice.info + gt.GpuDeviceInfo.backend_id]
        cmp w9, gt.GPU_BACKEND_ADRENO_DXG
        b.ne .zero_out              // never close fd==0 (STDIN) on a zero-initialized .bss GpuDevice
        ldr x20, [x19, GpuDevice.fd]
        cmp x20, 0
        b.lt .zero_out

        ldr w1, [x19, GpuDevice.fence_sync]
        cbz w1, .no_fence
        mov x0, x20
        bl dxgrt.dxg_destroy_syncobj
    .no_fence:
        ldr w1, [x19, GpuDevice.context]
        cbz w1, .no_ctx
        mov x0, x20
        bl dxgrt.dxg_destroy_context
    .no_ctx:
        ldr w1, [x19, GpuDevice.paging_queue]
        cbz w1, .no_pq
        mov x0, x20
        bl dxgrt.dxg_destroy_paging_queue
    .no_pq:
        ldr w1, [x19, GpuDevice.device]
        cbz w1, .no_dev
        mov x0, x20
        bl dxgrt.dxg_destroy_device
    .no_dev:
        ldr w1, [x19, GpuDevice.adapter]
        cbz w1, .no_adp
        mov x0, x20
        bl dxgrt.dxg_close_adapter
    .no_adp:
        mov x0, x20
        bl linux.close
    .zero_out:
        mov x0, x19
        mov x1, GpuDevice.SIZE
        bl mem.zero
        mov x1, -1
        str x1, [x19, GpuDevice.fd]
    .done:
        mov x0, gt.GPU_OK
    end
    ret

// slab_alloc(x0=GpuDevice*, x1=size_bytes, w2=flags, x3=GpuSlab* out) -> x0=GPU_OK / -err
// Allocates a 4 KiB-aligned GPU+CPU mapped slab (<= 0xfffff000 B) with full rollback on failure.
slab_alloc:
    frame save x30, x19..x26, locals(qc_priv: u8[304], ainfo: dxg.D3dddiAllocationInfo2, calloc: dxg.D3dkmtCreateAllocation, mapva: dxg.D3dddiMapGpuVirtualAddress, h_alloc: u32, _p0: u32, mr_fence: u64, cpu_va: u64) align 16
        cbz x0, .bad
        cbz x3, .bad
        cbz x1, .bad
        mov x19, x0                 // dev
        mov w20, w2                 // flags
        mov x21, x3                 // out slab

        // Page-align size_bytes upward and enforce 32-bit qc_priv[16] cap
        adds x22, x1, 4095
        b.cs .bad
        bic x22, x22, 4095          // x22 = aligned_bytes
        movi x9, SLAB_MAX_BYTES
        cmp x22, x9
        b.hi .oom

        ldr w9, [x19, GpuDevice.info + gt.GpuDeviceInfo.backend_id]
        cmp w9, gt.GPU_BACKEND_ADRENO_DXG
        b.ne .bad
        ldr x23, [x19, GpuDevice.fd]
        cmp x23, 0
        b.lt .bad
        ldr w24, [x19, GpuDevice.device]
        cbz w24, .bad

        // Zero output slab & scratch structs
        mov x0, x21
        mov x1, gt.GpuSlab.SIZE
        bl mem.zero
        add x0, sp, frame.qc_priv
        mov x1, QC_ALLOC_PRIV_SIZE
        bl mem.zero
        add x0, sp, frame.ainfo
        mov x1, dxg.D3dddiAllocationInfo2.SIZE
        bl mem.zero
        add x0, sp, frame.calloc
        mov x1, dxg.D3dkmtCreateAllocation.SIZE
        bl mem.zero

        // Populate Qualcomm Adreno X1-85 304B allocation private driver data
        add x9, sp, frame.qc_priv
        mov w10, QC_ALLOC_PRIV_SIZE
        str w10, [x9, 0]
        mov w10, 1
        str w10, [x9, 8]
        str w22, [x9, 16]           // byte size (4 KiB multiple)
        mov w10, 4
        str w10, [x9, 24]
        mov w10, 1
        str w10, [x9, 56]
        mov w10, 0x3d
        str w10, [x9, 68]

        str x9,  [sp, frame.ainfo + dxg.D3dddiAllocationInfo2.priv_drv_data]
        mov w10, QC_ALLOC_PRIV_SIZE
        str w10, [sp, frame.ainfo + dxg.D3dddiAllocationInfo2.priv_drv_data_size]

        str w24, [sp, frame.calloc + dxg.D3dkmtCreateAllocation.device]
        mov w10, 1
        str w10, [sp, frame.calloc + dxg.D3dkmtCreateAllocation.alloc_count]
        add x9, sp, frame.ainfo
        str x9,  [sp, frame.calloc + dxg.D3dkmtCreateAllocation.allocation_info]

        // 1. Create allocation
        mov x0, x23
        add x1, sp, frame.calloc
        bl dxgrt.dxg_create_alloc
        cmp x0, 0
        b.lt .fail_io
        ldr w25, [sp, frame.ainfo + dxg.D3dddiAllocationInfo2.allocation]
        cbz w25, .fail_io
        str w25, [sp, frame.h_alloc]

        // 2. Make resident
        str xzr, [sp, frame.mr_fence]
        mov x0, x23
        ldr w1, [x19, GpuDevice.paging_queue]
        add x2, sp, frame.h_alloc
        mov w3, 1
        add x4, sp, frame.mr_fence
        bl dxgrt.dxg_make_resident
        cmp x0, 0
        b.lt .rb_destroy

        // 3. Map GPU virtual address (size_in_pages = aligned_bytes >> 12)
        add x0, sp, frame.mapva
        mov x1, dxg.D3dddiMapGpuVirtualAddress.SIZE
        bl mem.zero
        ldr w9, [x19, GpuDevice.paging_queue]
        str w9,  [sp, frame.mapva + dxg.D3dddiMapGpuVirtualAddress.paging_queue]
        str w25, [sp, frame.mapva + dxg.D3dddiMapGpuVirtualAddress.allocation]
        lsr x9, x22, 12
        str x9,  [sp, frame.mapva + dxg.D3dddiMapGpuVirtualAddress.size_in_pages]
        mov x9, dxg.D3DDDI_GPUVA_PROT_WRITE | dxg.D3DDDI_GPUVA_PROT_EXECUTE
        str x9,  [sp, frame.mapva + dxg.D3dddiMapGpuVirtualAddress.protection]
        mov x0, x23
        add x1, sp, frame.mapva
        bl dxgrt.dxg_map_gpu_va
        cmp x0, 0
        b.lt .rb_evict
        ldr x26, [sp, frame.mapva + dxg.D3dddiMapGpuVirtualAddress.virtual_address]
        cbz x26, .rb_evict

        // 4. Wait on max(mr_fence, mapva.paging_fence_value)
        ldr x9,  [sp, frame.mr_fence]
        ldr x10, [sp, frame.mapva + dxg.D3dddiMapGpuVirtualAddress.paging_fence_value]
        cmp x10, x9
        csel x3, x10, x9, hi
        cbz x3, .skip_pwait
        str x3, [x19, GpuDevice.pfence_val]
        mov x0, x23
        mov w1, w24
        ldr w2, [x19, GpuDevice.pfence_sync]
        bl dxgrt.dxg_wait_fence_cpu
        cmp x0, 0
        b.lt .rb_freeva
    .skip_pwait:

        // 5. Lock CPU VA
        str xzr, [sp, frame.cpu_va]
        mov x0, x23
        mov w1, w24
        mov w2, w25
        add x3, sp, frame.cpu_va
        bl dxgrt.dxg_lock2
        cmp x0, 0
        b.lt .rb_freeva
        ldr x9, [sp, frame.cpu_va]
        cbz x9, .rb_unlock

        // Commit GpuSlab
        str x26, [x21, gt.GpuSlab.gpu_va]
        str x9,  [x21, gt.GpuSlab.cpu_va]
        str x22, [x21, gt.GpuSlab.size]
        str w25, [x21, gt.GpuSlab.handle]
        ldr w10, [sp, frame.calloc + dxg.D3dkmtCreateAllocation.resource]
        str w10, [x21, gt.GpuSlab.resource]
        orr w20, w20, gt.GPU_MEM_HOST_VISIBLE
        str w20, [x21, gt.GpuSlab.flags]
        mov w10, gt.GPU_BACKEND_ADRENO_DXG
        str w10, [x21, gt.GpuSlab.backend_tag]
        str xzr, [x21, gt.GpuSlab._pad0]
        mov x0, gt.GPU_OK
        b .done

    .rb_unlock:
        mov x0, x23
        mov w1, w24
        mov w2, w25
        bl dxgrt.dxg_unlock2
    .rb_freeva:
        mov x0, x23
        ldr w1, [x19, GpuDevice.adapter]
        mov x2, x26
        mov x3, x22
        bl dxgrt.dxg_free_gpu_va
    .rb_evict:
        mov x0, x23
        mov w1, w24
        add x2, sp, frame.h_alloc
        mov w3, 1
        bl dxgrt.dxg_evict
    .rb_destroy:
        mov x0, x23
        mov w1, w24
        mov w2, 0
        add x3, sp, frame.h_alloc
        mov w4, 1
        bl dxgrt.dxg_destroy_alloc
    .fail_io:
        mov x0, gt.GPU_ERR_IO
        b .done
    .oom:
        mov x0, gt.GPU_ERR_OOM
        b .done
    .bad:
        mov x0, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// slab_free(x0=GpuDevice*, x1=GpuSlab*) -> x0=GPU_OK / -err
// Full WDDM teardown order: unlock2 -> free_gpu_va -> evict -> destroy_alloc.
slab_free:
    frame save x30, x19..x22, locals(h_alloc: u32) align 16
        cbz x0, .bad
        cbz x1, .bad
        mov x19, x0
        mov x20, x1
        ldr w21, [x20, gt.GpuSlab.handle]
        cbz w21, .ok
        ldr w9, [x19, GpuDevice.info + gt.GpuDeviceInfo.backend_id]
        cmp w9, gt.GPU_BACKEND_ADRENO_DXG
        b.ne .bad
        ldr w9, [x19, GpuDevice.device]
        cbz w9, .bad
        str w21, [sp, frame.h_alloc]
        ldr x22, [x19, GpuDevice.fd]
        cmp x22, 0
        b.lt .bad

        // 1. Unlock CPU mapping
        mov x0, x22
        ldr w1, [x19, GpuDevice.device]
        mov w2, w21
        bl dxgrt.dxg_unlock2

        // 2. Free GPU virtual address range
        ldr x2, [x20, gt.GpuSlab.gpu_va]
        ldr x3, [x20, gt.GpuSlab.size]
        cbz x2, .no_va
        mov x0, x22
        ldr w1, [x19, GpuDevice.adapter]
        bl dxgrt.dxg_free_gpu_va
    .no_va:
        // 3. Evict allocation residency
        mov x0, x22
        ldr w1, [x19, GpuDevice.device]
        add x2, sp, frame.h_alloc
        mov w3, 1
        bl dxgrt.dxg_evict

        // 4. Destroy allocation
        mov x0, x22
        ldr w1, [x19, GpuDevice.device]
        ldr w2, [x20, gt.GpuSlab.resource]
        add x3, sp, frame.h_alloc
        mov w4, 1
        bl dxgrt.dxg_destroy_alloc

        mov x0, x20
        mov x1, gt.GpuSlab.SIZE
        bl mem.zero
    .ok:
        mov x0, gt.GPU_OK
        b .done
    .bad:
        mov x0, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// slab_sync_host(x0=GpuDevice*, x1=GpuSlab*, x2=offset, x3=length) -> x0=GPU_OK / -err
// Invalidates CPU cache lines covering [offset, offset+length) after GPU writes.
slab_sync_host:
    frame save x30, x19 align 16
        cbz x0, .bad
        cbz x1, .bad
        ldr x4, [x1, gt.GpuSlab.size]
        cbnz x3, .chk_rng
        cmp x2, x4
        b.hs .bad
        sub x3, x4, x2
    .chk_rng:
        adds x5, x2, x3
        b.cs .bad
        cmp x5, x4
        b.hi .bad
        ldr w6, [x1, gt.GpuSlab.handle]
        cbz w6, .bad
        ldr w7, [x0, GpuDevice.info + gt.GpuDeviceInfo.backend_id]
        cmp w7, gt.GPU_BACKEND_ADRENO_DXG
        b.ne .bad
        ldr w7, [x0, GpuDevice.device]
        cbz w7, .bad
        ldr x7, [x0, GpuDevice.fd]
        cmp x7, 0
        b.lt .bad
        mov x19, x0
        mov x0, x7
        ldr w1, [x19, GpuDevice.device]
        mov w4, w6
        mov x5, x2
        mov x6, x3
        mov w2, w4
        mov x3, x5
        mov x4, x6
        bl dxgrt.dxg_invalidate_cache
        dsb sy
        cmp x0, 0
        b.lt .fail_io
        mov x0, gt.GPU_OK
        b .done
    .fail_io:
        mov x0, gt.GPU_ERR_IO
        b .done
    .bad:
        mov x0, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// Zero-cost tail-call re-exports of OS-independent Adreno A7xx pipeline & command encoder
pipeline_create: b acmd.adreno_pipeline_create
cmd_begin:       b acmd.adreno_cmd_begin
cmd_dispatch:    b acmd.adreno_cmd_dispatch
cmd_barrier:     b acmd.adreno_cmd_barrier
cmd_write32:     b acmd.adreno_cmd_write32
cmd_write64:     b acmd.adreno_cmd_write64
cmd_timestamp:   b acmd.adreno_cmd_timestamp
cmd_marker32:    b acmd.adreno_cmd_marker32
cmd_end:         b acmd.adreno_cmd_end

// submit(x0=GpuDevice*, x1=GpuCmdBuf*, x2=GpuFence* out_fence) -> x0=GPU_OK / -err
submit:
    frame save x30, x19..x22, locals(sub: dxg.D3dkmtSubmitCommand) align 16
        cbz x0, .bad
        cbz x1, .bad
        mov x19, x0                 // dev
        mov x20, x1                 // cmd
        mov x21, x2                 // out_fence (may be null)

        ldrsw x3, [x20, gt.GpuCmdBuf.err]
        cbnz x3, .sticky
        ldr x4, [x20, gt.GpuCmdBuf.cursor_bytes]
        cbz x4, .bad
        lsr x5, x4, 32
        cbnz x5, .bad               // exceeds u32 command_length

        ldr w5, [x19, GpuDevice.info + gt.GpuDeviceInfo.backend_id]
        cmp w5, gt.GPU_BACKEND_ADRENO_DXG
        b.ne .bad
        ldr w5, [x19, GpuDevice.device]
        cbz w5, .bad
        ldr x22, [x19, GpuDevice.fd]
        cmp x22, 0
        b.lt .bad

        // Ensure all CPU writes to IB1 / shader buffers are visible before submit
        dsb sy

        add x0, sp, frame.sub
        mov x1, dxg.D3dkmtSubmitCommand.SIZE
        bl mem.zero
        ldr x5, [x20, gt.GpuCmdBuf.ib_gpu_va]
        ldr x4, [x20, gt.GpuCmdBuf.cursor_bytes]
        str x5, [sp, frame.sub + dxg.D3dkmtSubmitCommand.command_buffer]
        str w4, [sp, frame.sub + dxg.D3dkmtSubmitCommand.command_length]
        mov w6, 1
        str w6, [sp, frame.sub + dxg.D3dkmtSubmitCommand.broadcast_context_count]
        ldr w6, [x19, GpuDevice.context]
        str w6, [sp, frame.sub + dxg.D3dkmtSubmitCommand.broadcast_context]

        mov x0, x22
        add x1, sp, frame.sub
        bl dxgrt.dxg_submit_command
        cmp x0, 0
        b.lt .fail_io

        // Signal next timeline fence value and commit fence_val only after signal succeeds
        ldr x3, [x19, GpuDevice.fence_val]
        add x3, x3, 1

        mov x0, x22
        ldr w1, [x19, GpuDevice.context]
        ldr w2, [x19, GpuDevice.fence_sync]
        bl dxgrt.dxg_signal_fence_gpu2
        cmp x0, 0
        b.lt .fail_io

        ldr x3, [x19, GpuDevice.fence_val]
        add x3, x3, 1
        str x3, [x19, GpuDevice.fence_val]

        cbz x21, .ok
        ldr x4, [x19, GpuDevice.fence_cpu_va]
        ldr w5, [x19, GpuDevice.fence_sync]
        mov w6, gt.GPU_BACKEND_ADRENO_DXG
        str x3, [x21, gt.GpuFence.value]
        str x4, [x21, gt.GpuFence.fence_cpu_va]
        str w5, [x21, gt.GpuFence.sync_obj]
        str w6, [x21, gt.GpuFence.backend_tag]
    .ok:
        mov x0, gt.GPU_OK
        b .done
    .sticky:
        mov x0, x3
        b .done
    .fail_io:
        mov x0, gt.GPU_ERR_IO
        b .done
    .bad:
        mov x0, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// wait(x0=GpuDevice*, x1=GpuFence*) -> x0=GPU_OK / -err
wait:
    frame save x30, x19..x20, locals(st: dxg.D3dkmtGetDeviceState) align 16
        cbz x0, .bad
        cbz x1, .bad
        mov x19, x0
        mov x20, x1
        ldr w4, [x19, GpuDevice.info + gt.GpuDeviceInfo.backend_id]
        cmp w4, gt.GPU_BACKEND_ADRENO_DXG
        b.ne .bad
        ldr w4, [x19, GpuDevice.device]
        cbz w4, .bad
        ldr x0, [x19, GpuDevice.fd]
        cmp x0, 0
        b.lt .bad
        ldr w2, [x20, gt.GpuFence.sync_obj]
        cbz w2, .bad
        ldr x3, [x20, gt.GpuFence.value]
        cbz x3, .bad
        ldr w5, [x20, gt.GpuFence.backend_tag]
        cmp w5, gt.GPU_BACKEND_ADRENO_DXG
        b.ne .bad

        mov w1, w4
        bl dxgrt.dxg_wait_fence_cpu
        cmp x0, 0
        b.lt .fail_io

        // Verify device execution state == 1 (ACTIVE / not reset or hung)
        ldr x0, [x19, GpuDevice.fd]
        ldr w1, [x19, GpuDevice.device]
        mov w2, dxg.D3DKMT_DEVICESTATE_EXECUTION
        add x3, sp, frame.st
        bl dxgrt.dxg_get_device_state
        cmp x0, 0
        b.lt .fail_io
        ldr w4, [sp, frame.st + dxg.D3dkmtGetDeviceState.state_data]
        cmp w4, 1
        b.ne .lost
        dsb sy
        mov x0, gt.GPU_OK
        b .done
    .lost:
        mov x0, gt.GPU_ERR_LOST
        b .done
    .fail_io:
        mov x0, gt.GPU_ERR_IO
        b .done
    .bad:
        mov x0, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// poll(x0=GpuFence*) -> x0=1 ready / 0 pending
poll:
    cbz x0, .not_ready
    ldr x1, [x0, gt.GpuFence.fence_cpu_va]
    cbz x1, .not_ready
    tst x1, 7
    b.ne .not_ready
    ldr x2, [x0, gt.GpuFence.value]
    cbz x2, .not_ready
    ldar x1, [x1]
    cmp x1, x2
    b.lo .not_ready
    mov x0, 1
    ret
.not_ready:
    mov x0, 0
    ret

// exec_state(x0=GpuDevice*) -> x0=execution_state (1=ACTIVE) or -err
exec_state:
    frame save x30, x19, locals(st: dxg.D3dkmtGetDeviceState) align 16
        cbz x0, .bad
        mov x19, x0
        ldr w1, [x19, GpuDevice.info + gt.GpuDeviceInfo.backend_id]
        cmp w1, gt.GPU_BACKEND_ADRENO_DXG
        b.ne .bad
        ldr w1, [x19, GpuDevice.device]
        cbz w1, .bad
        ldr x0, [x19, GpuDevice.fd]
        cmp x0, 0
        b.lt .bad
        mov w2, dxg.D3DKMT_DEVICESTATE_EXECUTION
        add x3, sp, frame.st
        bl dxgrt.dxg_get_device_state
        cmp x0, 0
        b.lt .fail_io
        ldr w0, [sp, frame.st + dxg.D3dkmtGetDeviceState.state_data]
        b .done
    .fail_io:
        mov x0, gt.GPU_ERR_IO
        b .done
    .bad:
        mov x0, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// fill_ops(x0=GpuBackendOps* out) -> x0=GPU_OK / GPU_ERR_INVALID
fill_ops:
    cbz x0, .bad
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
.bad:
    mov x0, gt.GPU_ERR_INVALID
    ret

end
end
