// std/gpu/backend/adreno_win32.asm — Layer 2: Unified Zero-Cost Adreno A7xx Backend (Windows 11 ARM64 D3DKMT)
// Dependencies: Layer 0 (abi/dxg, gpu/types), Layer 1 (mem, gpu/mem, gpu/adreno/cmd), Layer 2 (gpu/dxg/win32).
// Implements the EXACT same symbol surface & ABI as std/gpu/backend/adreno_dxg.asm!
// Emits 0 bytes on import. Preserves x18 (Windows ARM64 TEB).
//
// Caller emits PE32+ regions explicitly (no duplicate GDI32.dll import needed):
//   .text  -> emit gpu.text   (includes dxgw.text)
//   IAT    -> emit gpu.iat    (re-exports dxgw.iat)
//   IDT    -> emit gpu.idt    (re-exports dxgw.idt)
//   .rdata -> emit gpu.rdata  (re-exports dxgw.rdata)

if_arch aarch64

import "../../abi/dxg.asm" as dxg
import "../../mem.asm" as mem
import "../types.asm" as gt
import "../mem.asm" as gmem
import "../adreno/cmd.asm" as acmd
import "../dxg/win32.asm" as dxgw

QC_ALLOC_PRIV_SIZE = 304
SLAB_MAX_BYTES     = 0xfffff000

// Identical 128-byte GpuDevice layout to std/gpu/backend/adreno_dxg.asm
struct GpuDevice
    fd:           i64                   // unused on Win32 (0)
    adapter:      u32
    device:       u32
    paging_queue: u32
    pfence_sync:  u32
    pfence_cpu:   u64
    pfence_val:   u64
    context:      u32
    fence_sync:   u32
    fence_gpu_va: u64
    fence_cpu_va: u64
    fence_val:    u64
    info:         gt.GpuDeviceInfo
    open_flags:   u32
    _pad0:        u32
end
assert GpuDevice.SIZE == 128
assert GpuDevice.info == 72

region text, align=16

// dev_open(x0=GpuDevice*) -> x0=GPU_OK / -err
align 4
dev_open:
    frame save x29, x30, x19..x24, locals(adapters: dxg.D3dkmtAdapterInfo[8], pq: dxg.D3dkmtCreatePagingQueue, sync: dxg.D3dkmtCreateSynchronizationObject2) align 16
        cbz x0, .bad
        mov x19, x0
        mov x0, x19
        mov x1, GpuDevice.SIZE
        bl mem.zero

        // 1. Enumerate WDDM adapters via gdi32.dll!D3DKMTEnumAdapters3
        mov x0, dxg.ENUMADAPTERS_INCLUDE_COMPUTE_ONLY
        add x1, sp, frame.adapters
        mov w2, 8
        bl dxgw.d3dkmt_enum_adapters3
        cmp x1, 0
        b.lt .no_dev
        cbz w0, .no_dev
        mov w21, w0
        cmp w21, 8
        mov w9, 8
        csel w21, w9, w21, hi
        mov w22, 0
        mov w23, 0
        add x24, sp, frame.adapters
    .enum_lp:
        cmp w22, w21
        b.hs .enum_done
        mov x9, dxg.D3dkmtAdapterInfo.SIZE
        madd x10, x22, x9, x24
        ldr w0, [x10, dxg.D3dkmtAdapterInfo.adapter_handle]
        cbz w0, .enum_nx
        bl dxgw.d3dkmt_query_adapter_type
        cmp x1, 0
        b.lt .enum_close
        tst w0, dxg.ADAPTERTYPE_RENDER_SUPPORTED
        b.eq .enum_close
        tst w0, dxg.ADAPTERTYPE_COMPUTE_ONLY
        b.ne .enum_close
        tst w0, dxg.ADAPTERTYPE_SOFTWARE_DEVICE
        b.ne .enum_close
        cbnz w23, .enum_close
        mov x9, dxg.D3dkmtAdapterInfo.SIZE
        madd x10, x22, x9, x24
        ldr w23, [x10, dxg.D3dkmtAdapterInfo.adapter_handle]
        b .enum_nx
    .enum_close:
        mov x9, dxg.D3dkmtAdapterInfo.SIZE
        madd x10, x22, x9, x24
        ldr w0, [x10, dxg.D3dkmtAdapterInfo.adapter_handle]
        bl dxgw.d3dkmt_close_adapter
    .enum_nx:
        add w22, w22, 1
        b .enum_lp
    .enum_done:
        cbz w23, .no_dev
        str w23, [x19, GpuDevice.adapter]

        // Populate GpuDeviceInfo
        mov w9, gt.GPU_BACKEND_ADRENO_WIN32
        str w9, [x19, GpuDevice.info + gt.GpuDeviceInfo.backend_id]
        mov w9, 1024
        str w9, [x19, GpuDevice.info + gt.GpuDeviceInfo.max_wg_size]
        mov w9, 4
        str w9, [x19, GpuDevice.info + gt.GpuDeviceInfo.min_buf_align]
        mov w9, 128
        str w9, [x19, GpuDevice.info + gt.GpuDeviceInfo.shader_align]

        // 2. Create WDDM device
        mov w0, w23
        bl dxgw.d3dkmt_create_device
        cmp x1, 0
        b.lt .fail_io
        cbz w0, .fail_io
        mov w21, w0
        str w21, [x19, GpuDevice.device]

        // 3. Create paging queue
        mov w0, w21
        add x1, sp, frame.pq
        bl dxgw.d3dkmt_create_paging_queue
        cmp x0, 0
        b.lt .fail_io
        ldr w9, [sp, frame.pq + dxg.D3dkmtCreatePagingQueue.paging_queue]
        str w9, [x19, GpuDevice.paging_queue]
        ldr w9, [sp, frame.pq + dxg.D3dkmtCreatePagingQueue.sync_object]
        str w9, [x19, GpuDevice.pfence_sync]
        ldr x9, [sp, frame.pq + dxg.D3dkmtCreatePagingQueue.fence_cpu_virtual_address]
        str x9, [x19, GpuDevice.pfence_cpu]

        // 4. Create virtual context on node 0
        mov w0, w21
        mov w1, 0
        mov w2, 0
        bl dxgw.d3dkmt_create_context
        cmp x1, 0
        b.lt .fail_io
        cbz w0, .fail_io
        str w0, [x19, GpuDevice.context]

        // 5. Create monitored timeline fence
        mov w0, w21
        mov x1, 0
        add x2, sp, frame.sync
        bl dxgw.d3dkmt_create_monitored_fence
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

    .fail_io:
        mov x0, x19
        bl dev_close
        mov x0, gt.GPU_ERR_IO
        b .done
    .no_dev:
        mov x0, gt.GPU_ERR_NO_DEVICE
        b .done
    .bad:
        mov x0, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// dev_close(x0=GpuDevice*) -> x0=GPU_OK
align 4
dev_close:
    frame save x29, x30, x19 align 16
        cbz x0, .done
        mov x19, x0
        ldr w9, [x19, GpuDevice.info + gt.GpuDeviceInfo.backend_id]
        cmp w9, gt.GPU_BACKEND_ADRENO_WIN32
        b.ne .zero_out
        ldr w0, [x19, GpuDevice.fence_sync]
        cbz w0, .no_f
        bl dxgw.d3dkmt_destroy_syncobj
    .no_f:
        ldr w0, [x19, GpuDevice.context]
        cbz w0, .no_c
        bl dxgw.d3dkmt_destroy_context
    .no_c:
        ldr w0, [x19, GpuDevice.paging_queue]
        cbz w0, .no_pq
        bl dxgw.d3dkmt_destroy_paging_queue
    .no_pq:
        ldr w0, [x19, GpuDevice.device]
        cbz w0, .no_d
        bl dxgw.d3dkmt_destroy_device
    .no_d:
        ldr w0, [x19, GpuDevice.adapter]
        cbz w0, .no_a
        bl dxgw.d3dkmt_close_adapter
    .no_a:
    .zero_out:
        mov x0, x19
        mov x1, GpuDevice.SIZE
        bl mem.zero
    .done:
        mov x0, gt.GPU_OK
    end
    ret

// slab_alloc(x0=GpuDevice*, x1=size_bytes, w2=flags, x3=GpuSlab* out) -> x0=GPU_OK / -err
align 4
slab_alloc:
    frame save x29, x30, x19..x26, locals(qc_priv: u8[304], ainfo: dxg.D3dddiAllocationInfo2, calloc: dxg.D3dkmtCreateAllocation, mapva: dxg.D3dddiMapGpuVirtualAddress, h_alloc: u32, _p0: u32, mr_fence: u64, cpu_va: u64) align 16
        cbz x0, .bad
        cbz x3, .bad
        cbz x1, .bad
        mov x19, x0
        mov w20, w2
        mov x21, x3

        adds x22, x1, 4095
        b.cs .bad
        bic x22, x22, 4095
        movi x9, SLAB_MAX_BYTES
        cmp x22, x9
        b.hi .oom
        ldr w9, [x19, GpuDevice.info + gt.GpuDeviceInfo.backend_id]
        cmp w9, gt.GPU_BACKEND_ADRENO_WIN32
        b.ne .bad
        ldr w24, [x19, GpuDevice.device]
        cbz w24, .bad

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

        add x9, sp, frame.qc_priv
        mov w10, QC_ALLOC_PRIV_SIZE
        str w10, [x9, 0]
        mov w10, 1
        str w10, [x9, 8]
        str w22, [x9, 16]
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

        add x0, sp, frame.calloc
        bl dxgw.d3dkmt_create_alloc2
        cmp x0, 0
        b.lt .fail_io
        ldr w25, [sp, frame.ainfo + dxg.D3dddiAllocationInfo2.allocation]
        cbz w25, .fail_io
        str w25, [sp, frame.h_alloc]

        str xzr, [sp, frame.mr_fence]
        ldr w0, [x19, GpuDevice.paging_queue]
        add x1, sp, frame.h_alloc
        mov w2, 1
        add x3, sp, frame.mr_fence
        bl dxgw.d3dkmt_make_resident
        cmp x0, 0
        b.lt .rb_destroy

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
        add x0, sp, frame.mapva
        bl dxgw.d3dkmt_map_gpu_va
        cmp x0, 0
        b.lt .rb_evict
        ldr x26, [sp, frame.mapva + dxg.D3dddiMapGpuVirtualAddress.virtual_address]
        cbz x26, .rb_evict

        ldr x9,  [sp, frame.mr_fence]
        ldr x10, [sp, frame.mapva + dxg.D3dddiMapGpuVirtualAddress.paging_fence_value]
        cmp x10, x9
        csel x2, x10, x9, hi
        cbz x2, .skip_pw
        str x2, [x19, GpuDevice.pfence_val]
        mov w0, w24
        ldr w1, [x19, GpuDevice.pfence_sync]
        bl dxgw.d3dkmt_wait_fence_cpu
        cmp x0, 0
        b.lt .rb_freeva
    .skip_pw:

        str xzr, [sp, frame.cpu_va]
        mov w0, w24
        mov w1, w25
        add x2, sp, frame.cpu_va
        bl dxgw.d3dkmt_lock2
        cmp x0, 0
        b.lt .rb_freeva
        ldr x9, [sp, frame.cpu_va]
        cbz x9, .rb_unlock

        str x26, [x21, gt.GpuSlab.gpu_va]
        str x9,  [x21, gt.GpuSlab.cpu_va]
        str x22, [x21, gt.GpuSlab.size]
        str w25, [x21, gt.GpuSlab.handle]
        ldr w10, [sp, frame.calloc + dxg.D3dkmtCreateAllocation.resource]
        str w10, [x21, gt.GpuSlab.resource]
        orr w20, w20, gt.GPU_MEM_HOST_VISIBLE
        str w20, [x21, gt.GpuSlab.flags]
        mov w10, gt.GPU_BACKEND_ADRENO_WIN32
        str w10, [x21, gt.GpuSlab.backend_tag]
        str xzr, [x21, gt.GpuSlab._pad0]
        mov x0, gt.GPU_OK
        b .done

    .rb_unlock:
        mov w0, w24
        mov w1, w25
        bl dxgw.d3dkmt_unlock2
    .rb_freeva:
        ldr w0, [x19, GpuDevice.adapter]
        mov x1, x26
        mov x2, x22
        bl dxgw.d3dkmt_free_gpu_va
    .rb_evict:
        mov w0, w24
        add x1, sp, frame.h_alloc
        mov w2, 1
        bl dxgw.d3dkmt_evict
    .rb_destroy:
        mov w0, w24
        add x1, sp, frame.h_alloc
        mov w2, 1
        bl dxgw.d3dkmt_destroy_alloc2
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
align 4
slab_free:
    frame save x29, x30, x19..x21, locals(h_alloc: u32) align 16
        cbz x0, .bad
        cbz x1, .bad
        mov x19, x0
        mov x20, x1
        ldr w21, [x20, gt.GpuSlab.handle]
        cbz w21, .ok
        ldr w9, [x19, GpuDevice.info + gt.GpuDeviceInfo.backend_id]
        cmp w9, gt.GPU_BACKEND_ADRENO_WIN32
        b.ne .bad
        ldr w9, [x19, GpuDevice.device]
        cbz w9, .bad
        str w21, [sp, frame.h_alloc]

        ldr w0, [x19, GpuDevice.device]
        mov w1, w21
        bl dxgw.d3dkmt_unlock2

        ldr x1, [x20, gt.GpuSlab.gpu_va]
        ldr x2, [x20, gt.GpuSlab.size]
        cbz x1, .no_va
        ldr w0, [x19, GpuDevice.adapter]
        bl dxgw.d3dkmt_free_gpu_va
    .no_va:
        ldr w0, [x19, GpuDevice.device]
        add x1, sp, frame.h_alloc
        mov w2, 1
        bl dxgw.d3dkmt_evict

        ldr w0, [x19, GpuDevice.device]
        add x1, sp, frame.h_alloc
        mov w2, 1
        bl dxgw.d3dkmt_destroy_alloc2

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
align 4
slab_sync_host:
    frame save x29, x30 align 16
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
        cmp w7, gt.GPU_BACKEND_ADRENO_WIN32
        b.ne .bad
        ldr w0, [x0, GpuDevice.device]
        cbz w0, .bad
        mov w1, w6
        bl dxgw.d3dkmt_invalidate_cache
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

// Zero-byte canonical aliases of OS-independent Adreno A7xx pipeline & command encoder + GDI blit
alias pipeline_create = acmd.adreno_pipeline_create
alias cmd_begin       = acmd.adreno_cmd_begin
alias cmd_dispatch    = acmd.adreno_cmd_dispatch
alias cmd_barrier     = acmd.adreno_cmd_barrier
alias cmd_write32     = acmd.adreno_cmd_write32
alias cmd_write64     = acmd.adreno_cmd_write64
alias cmd_timestamp   = acmd.adreno_cmd_timestamp
alias cmd_marker32    = acmd.adreno_cmd_marker32
alias cmd_end         = acmd.adreno_cmd_end
alias gdi_blit_bgra   = dxgw.gdi_blit_bgra

// submit(x0=GpuDevice*, x1=GpuCmdBuf*, x2=GpuFence* out_fence) -> x0=GPU_OK / -err
align 4
submit:
    frame save x29, x30, x19..x21, locals(sub: dxg.D3dkmtSubmitCommand) align 16
        cbz x0, .bad
        cbz x1, .bad
        mov x19, x0
        mov x20, x1
        mov x21, x2

        ldrsw x3, [x20, gt.GpuCmdBuf.err]
        cbnz x3, .sticky
        ldr x4, [x20, gt.GpuCmdBuf.cursor_bytes]
        cbz x4, .bad
        lsr x5, x4, 32
        cbnz x5, .bad
        ldr w5, [x19, GpuDevice.info + gt.GpuDeviceInfo.backend_id]
        cmp w5, gt.GPU_BACKEND_ADRENO_WIN32
        b.ne .bad
        ldr w5, [x19, GpuDevice.device]
        cbz w5, .bad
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

        add x0, sp, frame.sub
        bl dxgw.d3dkmt_submit_command
        cmp x0, 0
        b.lt .fail_io

        ldr x2, [x19, GpuDevice.fence_val]
        add x2, x2, 1
        ldr w0, [x19, GpuDevice.context]
        ldr w1, [x19, GpuDevice.fence_sync]
        bl dxgw.d3dkmt_signal_fence_gpu2
        cmp x0, 0
        b.lt .fail_io

        ldr x3, [x19, GpuDevice.fence_val]
        add x3, x3, 1
        str x3, [x19, GpuDevice.fence_val]

        cbz x21, .ok
        ldr x4, [x19, GpuDevice.fence_cpu_va]
        ldr w5, [x19, GpuDevice.fence_sync]
        mov w6, gt.GPU_BACKEND_ADRENO_WIN32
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
align 4
wait:
    frame save x29, x30, x19..x20, locals(st: dxg.D3dkmtGetDeviceState) align 16
        cbz x0, .bad
        cbz x1, .bad
        mov x19, x0
        mov x20, x1

        ldr w4, [x19, GpuDevice.info + gt.GpuDeviceInfo.backend_id]
        cmp w4, gt.GPU_BACKEND_ADRENO_WIN32
        b.ne .bad
        ldr w0, [x19, GpuDevice.device]
        cbz w0, .bad
        ldr w1, [x20, gt.GpuFence.sync_obj]
        cbz w1, .bad
        ldr x2, [x20, gt.GpuFence.value]
        cbz x2, .bad
        ldr w4, [x20, gt.GpuFence.backend_tag]
        cmp w4, gt.GPU_BACKEND_ADRENO_WIN32
        b.ne .bad
        bl dxgw.d3dkmt_wait_fence_cpu
        cmp x0, 0
        b.lt .fail_io

        ldr w0, [x19, GpuDevice.device]
        mov w1, dxg.D3DKMT_DEVICESTATE_EXECUTION
        add x2, sp, frame.st
        bl dxgw.d3dkmt_get_device_state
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
align 4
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
align 4
exec_state:
    frame save x29, x30, locals(st: dxg.D3dkmtGetDeviceState) align 16
        cbz x0, .bad
        ldr w1, [x0, GpuDevice.info + gt.GpuDeviceInfo.backend_id]
        cmp w1, gt.GPU_BACKEND_ADRENO_WIN32
        b.ne .bad
        ldr w0, [x0, GpuDevice.device]
        cbz w0, .bad
        mov w1, dxg.D3DKMT_DEVICESTATE_EXECUTION
        add x2, sp, frame.st
        bl dxgw.d3dkmt_get_device_state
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
align 4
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

// Re-export dxgw.text inside gpu.text so callers only emit gpu.text once
emit dxgw.text
end

// Re-export GDI32.dll PE32+ import regions cleanly (no duplicate GDI32 IDT)
region iat, align=8
    emit dxgw.iat
end
region idt, align=4
    emit dxgw.idt
end
region rdata, align=8
    emit dxgw.rdata
end

end
