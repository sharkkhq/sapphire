// std/gpu/dxg/rt.asm — Layer 2: Freestanding WSL2 /dev/dxg (WDDM) Runtime (AArch64)
// Dependencies: Layer 0 (std/abi/linux.asm, std/abi/dxg.asm), Layer 1 (std/mem.asm), Layer 2 (std/os/linux.asm)
// Emits 0 bytes on import. Zero libc, zero libdxcore.so — raw Linux SYS_OPENAT / SYS_IOCTL.
// All routines are contract-verified by kyogre advise --contracts.

if_arch aarch64

import "../../abi/linux.asm" as sys
import "../../abi/dxg.asm" as dxg
import "../../mem.asm" as mem
import "../../os/linux.asm" as linux

// ============================================================================
// Machine-Checkable Contracts
// ============================================================================

contract dxg_open
    inputs    x0
    outputs   x0
    clobbers  x1..x3, x8
    stack_max 0
    stack_net 0
end

contract dxg_close_adapter
    inputs    x0, x1
    outputs   x0
    clobbers  x1, x2, x8
    stack_max 16
    stack_net 0
end

contract dxg_enum_adapters3
    inputs    x0, x1, x2, x3
    outputs   x0, x1
    clobbers  x2, x8, flags
    stack_max 32
    stack_net 0
end

contract dxg_query_adapter_type
    inputs    x0, x1
    outputs   x0, x1
    clobbers  x2, x3, x8, flags
    stack_max 32
    stack_net 0
end

contract dxg_query_video_mem
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x5, x8, x9, flags
    stack_max 48
    stack_net 0
end

contract dxg_query_clock
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x5, x8, x9, flags
    stack_max 48
    stack_net 0
end

contract dxg_is_feature_enabled
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1, x2, x8
    stack_max 0
    stack_net 0
end

contract dxg_create_device
    inputs    x0, x1
    outputs   x0, x1
    clobbers  x2..x5, x8, x9, flags
    stack_max 96
    stack_net 0
end

contract dxg_destroy_device
    inputs    x0, x1
    outputs   x0
    clobbers  x1, x2, x8
    stack_max 16
    stack_net 0
end

contract dxg_create_paging_queue
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x5, x8, x9, flags
    stack_max 32
    stack_net 0
end

contract dxg_destroy_paging_queue
    inputs    x0, x1
    outputs   x0
    clobbers  x1, x2, x8
    stack_max 16
    stack_net 0
end

contract dxg_create_context
    inputs    x0, x1, x2, x3, x4, x5
    outputs   x0, x1
    clobbers  x2, x8, x9, flags
    stack_max 48
    stack_net 0
end

contract dxg_destroy_context
    inputs    x0, x1
    outputs   x0
    clobbers  x1, x2, x8
    stack_max 16
    stack_net 0
end

contract dxg_create_monitored_fence
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x5, x8, x9, flags
    stack_max 48
    stack_net 0
end

contract dxg_destroy_syncobj
    inputs    x0, x1
    outputs   x0
    clobbers  x1, x2, x8
    stack_max 16
    stack_net 0
end

contract dxg_create_alloc
    inputs    x0, x1
    outputs   x0
    clobbers  x1, x2, x8
    stack_max 0
    stack_net 0
end

contract dxg_destroy_alloc
    inputs    x0, x1, x2, x3, x4
    outputs   x0
    clobbers  x1, x2, x8
    stack_max 32
    stack_net 0
end

contract dxg_lock2
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1, x2, x4, x8, flags
    stack_max 32
    stack_net 0
end

contract dxg_unlock2
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1, x2, x8
    stack_max 16
    stack_net 0
end

contract dxg_make_resident
    inputs    x0, x1, x2, x3, x4
    outputs   x0
    clobbers  x1, x2, x5, x8, flags
    stack_max 48
    stack_net 0
end

contract dxg_map_gpu_va
    inputs    x0, x1
    outputs   x0
    clobbers  x1, x2, x8
    stack_max 0
    stack_net 0
end

contract dxg_submit_command
    inputs    x0, x1
    outputs   x0
    clobbers  x1, x2, x8
    stack_max 0
    stack_net 0
end

contract dxg_signal_fence_gpu2
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x5, x8, x9, flags
    stack_max 160
    stack_net 0
end

contract dxg_wait_fence_cpu
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x5, x8, x9, flags
    stack_max 112
    stack_net 0
end

contract dxg_get_device_state
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x5, x8, x9, flags
    stack_max 48
    stack_net 0
end

contract dxg_invalidate_cache
    inputs    x0, x1, x2, x3, x4
    outputs   x0
    clobbers  x1, x2, x8
    stack_max 32
    stack_net 0
end

contract dxg_evict
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1, x2, x8
    stack_max 32
    stack_net 0
end

contract dxg_free_gpu_va
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1, x2, x8
    stack_max 32
    stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=4

// dxg_open(x0=path_cstr) -> x0=fd or -errno
dxg_open:
    mov x1, x0
    mov x0, sys.AT_FDCWD
    mov x2, sys.O_RDWR
    mov x3, 0
    b linux.openat

// dxg_close_adapter(x0=fd, w1=adapter) -> x0=ioctl_ret
dxg_close_adapter:
    frame locals(arg: u32) align 16
        str w1, [sp, frame.arg]
        movi w1, dxg.LX_DXCLOSEADAPTER
        add x2, sp, frame.arg
        mov x8, sys.SYS_IOCTL
        svc 0
    end
    ret

// dxg_enum_adapters3(x0=fd, x1=filter, x2=adapters_buf, w3=max_count) -> x0=count, x1=ioctl_ret
dxg_enum_adapters3:
    frame locals(req: dxg.D3dkmtEnumAdapters3) align 16
        str x1,  [sp, frame.req + dxg.D3dkmtEnumAdapters3.filter]
        str w3,  [sp, frame.req + dxg.D3dkmtEnumAdapters3.adapter_count]
        str wzr, [sp, frame.req + dxg.D3dkmtEnumAdapters3.reserved]
        str x2,  [sp, frame.req + dxg.D3dkmtEnumAdapters3.adapters]
        movi w1, dxg.LX_DXENUMADAPTERS3
        add x2, sp, frame.req
        mov x8, sys.SYS_IOCTL
        svc 0
        mov x1, x0
        cmp x0, 0
        b.lt .fail
        ldr w0, [sp, frame.req + dxg.D3dkmtEnumAdapters3.adapter_count]
        b .done
    .fail:
        mov x0, 0
    .done:
    end
    ret

// dxg_query_adapter_type(x0=fd, w1=adapter) -> x0=adapter_type_bits, x1=ioctl_ret
dxg_query_adapter_type:
    frame locals(req: dxg.D3dkmtQueryAdapterInfo, val: u32) align 16
        str wzr, [sp, frame.val]
        str w1,  [sp, frame.req + dxg.D3dkmtQueryAdapterInfo.adapter]
        mov w2, dxg.KMTQAITYPE_ADAPTERTYPE
        str w2,  [sp, frame.req + dxg.D3dkmtQueryAdapterInfo.type]
        add x3, sp, frame.val
        str x3,  [sp, frame.req + dxg.D3dkmtQueryAdapterInfo.private_data]
        mov w2, 4
        str w2,  [sp, frame.req + dxg.D3dkmtQueryAdapterInfo.private_data_size]
        str wzr, [sp, frame.req + dxg.D3dkmtQueryAdapterInfo._pad0]
        movi w1, dxg.LX_DXQUERYADAPTERINFO
        add x2, sp, frame.req
        mov x8, sys.SYS_IOCTL
        svc 0
        mov x1, x0
        cmp x0, 0
        b.lt .fail
        ldr w0, [sp, frame.val]
        b .done
    .fail:
        mov x0, 0
    .done:
    end
    ret

// dxg_query_video_mem(x0=fd, w1=adapter, w2=segment_group, x3=out_info) -> x0=ioctl_ret
dxg_query_video_mem:
    frame save x30, x19..x22 align 16
        mov x19, x0
        mov w20, w1
        mov w21, w2
        mov x22, x3
        mov x0, x22
        mov x1, dxg.D3dkmtQueryVideoMemoryInfo.SIZE
        bl mem.zero
        str w20, [x22, dxg.D3dkmtQueryVideoMemoryInfo.adapter]
        str w21, [x22, dxg.D3dkmtQueryVideoMemoryInfo.memory_segment_group]
        mov x0, x19
        movi w1, dxg.LX_DXQUERYVIDEOMEMORYINFO
        mov x2, x22
        bl linux.ioctl
    end
    ret

// dxg_query_clock(x0=fd, w1=adapter, w2=node_ordinal, x3=out_cal) -> x0=ioctl_ret
dxg_query_clock:
    frame save x30, x19..x22 align 16
        mov x19, x0
        mov w20, w1
        mov w21, w2
        mov x22, x3
        mov x0, x22
        mov x1, dxg.D3dkmtQueryClockCalibration.SIZE
        bl mem.zero
        str w20, [x22, dxg.D3dkmtQueryClockCalibration.adapter]
        str w21, [x22, dxg.D3dkmtQueryClockCalibration.node_ordinal]
        mov x0, x19
        movi w1, dxg.LX_DXQUERYCLOCKCALIBRATION
        mov x2, x22
        bl linux.ioctl
    end
    ret

// dxg_is_feature_enabled(x0=fd, w1=adapter, w2=feature_id, x3=out_feat) -> x0=ioctl_ret
dxg_is_feature_enabled:
    str w1,  [x3, dxg.D3dkmtIsFeatureEnabled.adapter]
    str w2,  [x3, dxg.D3dkmtIsFeatureEnabled.feature_id]
    str wzr, [x3, dxg.D3dkmtIsFeatureEnabled.version]
    movi w1, dxg.LX_ISFEATUREENABLED
    mov x2, x3
    b linux.ioctl

// dxg_create_device(x0=fd, w1=adapter) -> x0=device_handle_or_0, x1=ioctl_ret
// Keeps disable_gpu_timeout=0 for host TDR safety.
dxg_create_device:
    frame save x30, x19, x20, locals(req: dxg.D3dkmtCreateDevice) align 16
        mov x19, x0
        mov w20, w1
        add x0, sp, frame.req
        mov x1, dxg.D3dkmtCreateDevice.SIZE
        bl mem.zero
        str w20, [sp, frame.req + dxg.D3dkmtCreateDevice.adapter]
        mov x0, x19
        movi w1, dxg.LX_DXCREATEDEVICE
        add x2, sp, frame.req
        bl linux.ioctl
        mov x1, x0
        cmp x0, 0
        b.lt .fail
        ldr w0, [sp, frame.req + dxg.D3dkmtCreateDevice.device]
        b .done
    .fail:
        mov x0, 0
    .done:
    end
    ret

// dxg_destroy_device(x0=fd, w1=device) -> x0=ioctl_ret
dxg_destroy_device:
    frame locals(arg: u32) align 16
        str w1, [sp, frame.arg]
        movi w1, dxg.LX_DXDESTROYDEVICE
        add x2, sp, frame.arg
        mov x8, sys.SYS_IOCTL
        svc 0
    end
    ret

// dxg_create_paging_queue(x0=fd, w1=device, x2=out_pq) -> x0=ioctl_ret
dxg_create_paging_queue:
    frame save x30, x19..x21 align 16
        mov x19, x0
        mov w20, w1
        mov x21, x2
        mov x0, x21
        mov x1, dxg.D3dkmtCreatePagingQueue.SIZE
        bl mem.zero
        str w20, [x21, dxg.D3dkmtCreatePagingQueue.device]
        mov x0, x19
        movi w1, dxg.LX_DXCREATEPAGINGQUEUE
        mov x2, x21
        bl linux.ioctl
    end
    ret

// dxg_destroy_paging_queue(x0=fd, w1=pq) -> x0=ioctl_ret
dxg_destroy_paging_queue:
    frame locals(arg: u32) align 16
        str w1, [sp, frame.arg]
        movi w1, dxg.LX_DXDESTROYPAGINGQUEUE
        add x2, sp, frame.arg
        mov x8, sys.SYS_IOCTL
        svc 0
    end
    ret

// dxg_create_context(x0=fd, w1=device, w2=node_ordinal, w3=flags, x4=priv, w5=priv_sz) -> x0=ctx_or_0, x1=ioctl_ret
dxg_create_context:
    frame locals(req: dxg.D3dkmtCreateContextVirtual) align 16
        str w1,  [sp, frame.req + dxg.D3dkmtCreateContextVirtual.device]
        str w2,  [sp, frame.req + dxg.D3dkmtCreateContextVirtual.node_ordinal]
        mov w9, 1
        str w9,  [sp, frame.req + dxg.D3dkmtCreateContextVirtual.engine_affinity]
        str w3,  [sp, frame.req + dxg.D3dkmtCreateContextVirtual.flags]
        str x4,  [sp, frame.req + dxg.D3dkmtCreateContextVirtual.priv_drv_data]
        str w5,  [sp, frame.req + dxg.D3dkmtCreateContextVirtual.priv_drv_data_size]
        str wzr, [sp, frame.req + dxg.D3dkmtCreateContextVirtual.client_hint]
        str wzr, [sp, frame.req + dxg.D3dkmtCreateContextVirtual.context]
        str wzr, [sp, frame.req + dxg.D3dkmtCreateContextVirtual._pad0]
        movi w1, dxg.LX_DXCREATECONTEXTVIRTUAL
        add x2, sp, frame.req
        mov x8, sys.SYS_IOCTL
        svc 0
        mov x1, x0
        cmp x0, 0
        b.lt .fail
        ldr w0, [sp, frame.req + dxg.D3dkmtCreateContextVirtual.context]
        b .done
    .fail:
        mov x0, 0
    .done:
    end
    ret

// dxg_destroy_context(x0=fd, w1=ctx) -> x0=ioctl_ret
dxg_destroy_context:
    frame locals(arg: u32) align 16
        str w1, [sp, frame.arg]
        movi w1, dxg.LX_DXDESTROYCONTEXT
        add x2, sp, frame.arg
        mov x8, sys.SYS_IOCTL
        svc 0
    end
    ret

// dxg_create_monitored_fence(x0=fd, w1=device, x2=initial_val, x3=out_sync) -> x0=ioctl_ret
dxg_create_monitored_fence:
    frame save x30, x19..x22 align 16
        mov x19, x0
        mov w20, w1
        mov x21, x2
        mov x22, x3
        mov x0, x22
        mov x1, dxg.D3dkmtCreateSynchronizationObject2.SIZE
        bl mem.zero
        str w20, [x22, dxg.D3dkmtCreateSynchronizationObject2.device]
        mov w4, dxg.D3DDDI_SYNCHRONIZATION_MONITORED_FENCE
        str w4,  [x22, dxg.D3dkmtCreateSynchronizationObject2.info_type]
        str x21, [x22, dxg.D3dkmtCreateSynchronizationObject2.initial_fence_value]
        mov w4, 1
        str w4,  [x22, dxg.D3dkmtCreateSynchronizationObject2.engine_affinity]
        mov x0, x19
        movi w1, dxg.LX_DXCREATESYNCHRONIZATIONOBJECT
        mov x2, x22
        bl linux.ioctl
    end
    ret

// dxg_destroy_syncobj(x0=fd, w1=syncobj) -> x0=ioctl_ret
dxg_destroy_syncobj:
    frame locals(arg: u32) align 16
        str w1, [sp, frame.arg]
        movi w1, dxg.LX_DXDESTROYSYNCHRONIZATIONOBJECT
        add x2, sp, frame.arg
        mov x8, sys.SYS_IOCTL
        svc 0
    end
    ret

// dxg_create_alloc(x0=fd, x1=D3dkmtCreateAllocation*) -> x0=ioctl_ret
dxg_create_alloc:
    mov x2, x1
    movi w1, dxg.LX_DXCREATEALLOCATION
    b linux.ioctl

// dxg_destroy_alloc(x0=fd, w1=device, w2=resource, x3=allocs_ptr, w4=count) -> x0=ioctl_ret
dxg_destroy_alloc:
    frame locals(req: dxg.D3dkmtDestroyAllocation2) align 16
        str w1,  [sp, frame.req + dxg.D3dkmtDestroyAllocation2.device]
        str w2,  [sp, frame.req + dxg.D3dkmtDestroyAllocation2.resource]
        str x3,  [sp, frame.req + dxg.D3dkmtDestroyAllocation2.allocations]
        str w4,  [sp, frame.req + dxg.D3dkmtDestroyAllocation2.alloc_count]
        str wzr, [sp, frame.req + dxg.D3dkmtDestroyAllocation2.flags]
        movi w1, dxg.LX_DXDESTROYALLOCATION2
        add x2, sp, frame.req
        mov x8, sys.SYS_IOCTL
        svc 0
    end
    ret

// dxg_lock2(x0=fd, w1=device, w2=alloc, x3=out_cpu_va_ptr) -> x0=ioctl_ret
dxg_lock2:
    frame locals(req: dxg.D3dkmtLock2) align 16
        str w1,  [sp, frame.req + dxg.D3dkmtLock2.device]
        str w2,  [sp, frame.req + dxg.D3dkmtLock2.allocation]
        str wzr, [sp, frame.req + dxg.D3dkmtLock2.flags]
        str wzr, [sp, frame.req + dxg.D3dkmtLock2.reserved]
        str xzr, [sp, frame.req + dxg.D3dkmtLock2.data]
        movi w1, dxg.LX_DXLOCK2
        add x2, sp, frame.req
        mov x8, sys.SYS_IOCTL
        svc 0
        cmp x0, 0
        b.lt .done
        ldr x4, [sp, frame.req + dxg.D3dkmtLock2.data]
        str x4, [x3]
    .done:
    end
    ret

// dxg_unlock2(x0=fd, w1=device, w2=alloc) -> x0=ioctl_ret
dxg_unlock2:
    frame locals(req: dxg.D3dkmtUnlock2) align 16
        str w1, [sp, frame.req + dxg.D3dkmtUnlock2.device]
        str w2, [sp, frame.req + dxg.D3dkmtUnlock2.allocation]
        movi w1, dxg.LX_DXUNLOCK2
        add x2, sp, frame.req
        mov x8, sys.SYS_IOCTL
        svc 0
    end
    ret

// dxg_make_resident(x0=fd, w1=paging_queue, x2=alloc_list, w3=count, x4=out_fence_ptr) -> x0=ioctl_ret
dxg_make_resident:
    frame locals(req: dxg.D3dddiMakeResident) align 16
        str w1,  [sp, frame.req + dxg.D3dddiMakeResident.paging_queue]
        str w3,  [sp, frame.req + dxg.D3dddiMakeResident.alloc_count]
        str x2,  [sp, frame.req + dxg.D3dddiMakeResident.allocation_list]
        str xzr, [sp, frame.req + dxg.D3dddiMakeResident.priority_list]
        str wzr, [sp, frame.req + dxg.D3dddiMakeResident.flags]
        str wzr, [sp, frame.req + dxg.D3dddiMakeResident._pad0]
        str xzr, [sp, frame.req + dxg.D3dddiMakeResident.paging_fence_value]
        str xzr, [sp, frame.req + dxg.D3dddiMakeResident.num_bytes_to_trim]
        movi w1, dxg.LX_DXMAKERESIDENT
        add x2, sp, frame.req
        mov x8, sys.SYS_IOCTL
        svc 0
        cmp x0, 0
        b.lt .done
        cbz x4, .done
        ldr x5, [sp, frame.req + dxg.D3dddiMakeResident.paging_fence_value]
        str x5, [x4]
    .done:
    end
    ret

// dxg_map_gpu_va(x0=fd, x1=D3dddiMapGpuVirtualAddress*) -> x0=ioctl_ret
dxg_map_gpu_va:
    mov x2, x1
    movi w1, dxg.LX_DXMAPGPUVIRTUALADDRESS
    b linux.ioctl

// dxg_submit_command(x0=fd, x1=D3dkmtSubmitCommand*) -> x0=ioctl_ret
dxg_submit_command:
    mov x2, x1
    movi w1, dxg.LX_DXSUBMITCOMMAND
    b linux.ioctl

// dxg_signal_fence_gpu2(x0=fd, w1=ctx, w2=syncobj, x3=fence_val) -> x0=ioctl_ret
dxg_signal_fence_gpu2:
    frame save x30, x19..x22, locals(req: dxg.D3dkmtSignalSynchronizationObjectFromGpu2, h_obj: u32, h_ctx: u32, fval: u64) align 16
        mov x19, x0
        mov w20, w1
        mov w21, w2
        mov x22, x3
        add x0, sp, frame.req
        mov x1, dxg.D3dkmtSignalSynchronizationObjectFromGpu2.SIZE
        bl mem.zero
        str w21, [sp, frame.h_obj]
        str w20, [sp, frame.h_ctx]
        str x22, [sp, frame.fval]
        mov w4, 1
        str w4, [sp, frame.req + dxg.D3dkmtSignalSynchronizationObjectFromGpu2.object_count]
        add x5, sp, frame.h_obj
        str x5, [sp, frame.req + dxg.D3dkmtSignalSynchronizationObjectFromGpu2.objects]
        str w4, [sp, frame.req + dxg.D3dkmtSignalSynchronizationObjectFromGpu2.context_count]
        add x5, sp, frame.h_ctx
        str x5, [sp, frame.req + dxg.D3dkmtSignalSynchronizationObjectFromGpu2.contexts]
        add x5, sp, frame.fval
        str x5, [sp, frame.req + dxg.D3dkmtSignalSynchronizationObjectFromGpu2.monitored_fence_values]
        mov x0, x19
        movi w1, dxg.LX_DXSIGNALSYNCHRONIZATIONOBJECTFROMGPU2
        add x2, sp, frame.req
        bl linux.ioctl
    end
    ret

// dxg_wait_fence_cpu(x0=fd, w1=device, w2=syncobj, x3=fence_val) -> x0=ioctl_ret
dxg_wait_fence_cpu:
    frame save x30, x19..x22, locals(req: dxg.D3dkmtWaitForSynchronizationObjectFromCpu, h_obj: u32, _p0: u32, fval: u64) align 16
        mov x19, x0
        mov w20, w1
        mov w21, w2
        mov x22, x3
        add x0, sp, frame.req
        mov x1, dxg.D3dkmtWaitForSynchronizationObjectFromCpu.SIZE
        bl mem.zero
        str w21, [sp, frame.h_obj]
        str x22, [sp, frame.fval]
        str w20, [sp, frame.req + dxg.D3dkmtWaitForSynchronizationObjectFromCpu.device]
        mov w4, 1
        str w4,  [sp, frame.req + dxg.D3dkmtWaitForSynchronizationObjectFromCpu.object_count]
        add x5, sp, frame.h_obj
        str x5,  [sp, frame.req + dxg.D3dkmtWaitForSynchronizationObjectFromCpu.objects]
        add x5, sp, frame.fval
        str x5,  [sp, frame.req + dxg.D3dkmtWaitForSynchronizationObjectFromCpu.fence_values]
    .retry:
        mov x0, x19
        movi w1, dxg.LX_DXWAITFORSYNCHRONIZATIONOBJECTFROMCPU
        add x2, sp, frame.req
        bl linux.ioctl
        cmn x0, sys.EINTR
        b.eq .retry
    end
    ret

// dxg_get_device_state(x0=fd, w1=device, w2=state_type, x3=out_state) -> x0=ioctl_ret
dxg_get_device_state:
    frame save x30, x19..x22 align 16
        mov x19, x0
        mov w20, w1
        mov w21, w2
        mov x22, x3
        mov x0, x22
        mov x1, dxg.D3dkmtGetDeviceState.SIZE
        bl mem.zero
        str w20, [x22, dxg.D3dkmtGetDeviceState.device]
        str w21, [x22, dxg.D3dkmtGetDeviceState.state_type]
        mov x0, x19
        movi w1, dxg.LX_DXGETDEVICESTATE
        mov x2, x22
        bl linux.ioctl
    end
    ret

// dxg_invalidate_cache(x0=fd, w1=device, w2=alloc, x3=offset, x4=len) -> x0=ioctl_ret
dxg_invalidate_cache:
    frame locals(req: dxg.D3dkmtInvalidateCache) align 16
        str w1, [sp, frame.req + dxg.D3dkmtInvalidateCache.device]
        str w2, [sp, frame.req + dxg.D3dkmtInvalidateCache.allocation]
        str x3, [sp, frame.req + dxg.D3dkmtInvalidateCache.offset]
        str x4, [sp, frame.req + dxg.D3dkmtInvalidateCache.length]
        movi w1, dxg.LX_DXINVALIDATECACHE
        add x2, sp, frame.req
        mov x8, sys.SYS_IOCTL
        svc 0
    end
    ret

// dxg_evict(x0=fd, w1=device, x2=alloc_list, w3=count) -> x0=ioctl_ret
dxg_evict:
    frame locals(req: dxg.D3dkmtEvict) align 16
        str w1,  [sp, frame.req + dxg.D3dkmtEvict.device]
        str w3,  [sp, frame.req + dxg.D3dkmtEvict.alloc_count]
        str x2,  [sp, frame.req + dxg.D3dkmtEvict.allocations]
        str wzr, [sp, frame.req + dxg.D3dkmtEvict.flags]
        str wzr, [sp, frame.req + dxg.D3dkmtEvict.reserved]
        str xzr, [sp, frame.req + dxg.D3dkmtEvict.num_bytes_to_trim]
        movi w1, dxg.LX_DXEVICT
        add x2, sp, frame.req
        mov x8, sys.SYS_IOCTL
        svc 0
    end
    ret

// dxg_free_gpu_va(x0=fd, w1=adapter, x2=base_address, x3=size_bytes) -> x0=ioctl_ret
dxg_free_gpu_va:
    frame locals(req: dxg.D3dkmtFreeGpuVirtualAddress) align 16
        str w1,  [sp, frame.req + dxg.D3dkmtFreeGpuVirtualAddress.adapter]
        str wzr, [sp, frame.req + dxg.D3dkmtFreeGpuVirtualAddress.reserved]
        str x2,  [sp, frame.req + dxg.D3dkmtFreeGpuVirtualAddress.base_address]
        str x3,  [sp, frame.req + dxg.D3dkmtFreeGpuVirtualAddress.size]
        movi w1, dxg.LX_DXFREEGPUVIRTUALADDRESS
        add x2, sp, frame.req
        mov x8, sys.SYS_IOCTL
        svc 0
    end
    ret

end
end
