// std/gpu/dxg/win32.asm — Layer 2: Freestanding Windows 11 ARM64 WDDM (D3DKMT) & GDI Blit Runtime
// Dependencies: Layer 0 (std/abi/dxg.asm), Layer 1 (std/mem.asm).
// Zero D3D12, zero Vulkan, zero DXGI, zero CRT — calls gdi32.dll!D3DKMT* directly!
// Emits 0 bytes on import. Caller emits regions explicitly:
//   .text  -> emit dxgw.text
//   IAT    -> emit dxgw.iat
//   IDT    -> emit dxgw.idt
//   .rdata -> emit dxgw.rdata

if_arch aarch64

import "../../abi/dxg.asm" as dxg
import "../../mem.asm" as mem

// GDI constants for StretchDIBits
DIB_RGB_COLORS = 0
SRCCOPY        = 0x00CC0020

// BITMAPINFOHEADER (40 bytes)
struct BitmapInfoHeader
    bi_size:          u32
    bi_width:         i32
    bi_height:        i32
    bi_planes:        u16
    bi_bit_count:     u16
    bi_compression:   u32
    bi_size_image:    u32
    bi_xpels:         i32
    bi_ypels:         i32
    bi_clr_used:      u32
    bi_clr_important: u32
end
assert BitmapInfoHeader.SIZE == 40

region text, align=16

// d3dkmt_enum_adapters3(x0=filter_flags, x1=D3dkmtAdapterInfo* buf, w2=cap) -> x0=count, x1=ntstatus
align 4
d3dkmt_enum_adapters3:
    frame save x29, x30, locals(req: dxg.D3dkmtEnumAdapters3) align 16
        str x0, [sp, frame.req + dxg.D3dkmtEnumAdapters3.filter]
        str w2, [sp, frame.req + dxg.D3dkmtEnumAdapters3.adapter_count]
        str wzr, [sp, frame.req + dxg.D3dkmtEnumAdapters3.reserved]
        str x1, [sp, frame.req + dxg.D3dkmtEnumAdapters3.adapters]
        add x0, sp, frame.req
        call [iat_D3DKMTEnumAdapters3] using x8
        sxtw x1, w0
        ldr w0, [sp, frame.req + dxg.D3dkmtEnumAdapters3.adapter_count]
    end
    ret

// d3dkmt_query_adapter_type(w0=adapter) -> w0=type_flags, x1=ntstatus
align 4
d3dkmt_query_adapter_type:
    frame save x29, x30, locals(qa: dxg.D3dkmtQueryAdapterInfo, val: u32) align 16
        str w0,  [sp, frame.qa + dxg.D3dkmtQueryAdapterInfo.adapter]
        mov w1, dxg.KMTQAITYPE_ADAPTERTYPE
        str w1,  [sp, frame.qa + dxg.D3dkmtQueryAdapterInfo.type]
        add x1, sp, frame.val
        str x1,  [sp, frame.qa + dxg.D3dkmtQueryAdapterInfo.private_data]
        mov w1, 4
        str w1,  [sp, frame.qa + dxg.D3dkmtQueryAdapterInfo.private_data_size]
        str wzr, [sp, frame.qa + dxg.D3dkmtQueryAdapterInfo._pad0]
        str wzr, [sp, frame.val]
        add x0, sp, frame.qa
        call [iat_D3DKMTQueryAdapterInfo] using x8
        sxtw x1, w0
        ldr w0, [sp, frame.val]
    end
    ret

// d3dkmt_close_adapter(w0=adapter) -> x0=ntstatus
align 4
d3dkmt_close_adapter:
    frame save x29, x30, locals(req: dxg.D3dkmtCloseAdapter) align 16
        str w0, [sp, frame.req + dxg.D3dkmtCloseAdapter.adapter_handle]
        add x0, sp, frame.req
        call [iat_D3DKMTCloseAdapter] using x8
        sxtw x0, w0
    end
    ret

// d3dkmt_create_device(w0=adapter) -> w0=device_handle, x1=ntstatus
align 4
d3dkmt_create_device:
    frame save x29, x30, x19, locals(req: dxg.D3dkmtCreateDevice) align 16
        mov w19, w0
        add x0, sp, frame.req
        mov x1, dxg.D3dkmtCreateDevice.SIZE
        bl mem.zero
        str w19, [sp, frame.req + dxg.D3dkmtCreateDevice.adapter]
        add x0, sp, frame.req
        call [iat_D3DKMTCreateDevice] using x8
        sxtw x1, w0
        ldr w0, [sp, frame.req + dxg.D3dkmtCreateDevice.device]
    end
    ret

// d3dkmt_destroy_device(w0=device) -> x0=ntstatus
align 4
d3dkmt_destroy_device:
    frame save x29, x30, locals(req: dxg.D3dkmtDestroyDevice) align 16
        str w0, [sp, frame.req + dxg.D3dkmtDestroyDevice.device]
        add x0, sp, frame.req
        call [iat_D3DKMTDestroyDevice] using x8
        sxtw x0, w0
    end
    ret

// d3dkmt_create_paging_queue(w0=device, x1=D3dkmtCreatePagingQueue* out) -> x0=ntstatus
align 4
d3dkmt_create_paging_queue:
    frame save x29, x30, x19, x20 align 16
        mov w19, w0
        mov x20, x1
        mov x0, x20
        mov x1, dxg.D3dkmtCreatePagingQueue.SIZE
        bl mem.zero
        str w19, [x20, dxg.D3dkmtCreatePagingQueue.device]
        mov x0, x20
        call [iat_D3DKMTCreatePagingQueue] using x8
        sxtw x0, w0
    end
    ret

// d3dkmt_destroy_paging_queue(w0=pq) -> x0=ntstatus
align 4
d3dkmt_destroy_paging_queue:
    frame save x29, x30, locals(req: dxg.D3dddiDestroyPagingQueue) align 16
        str w0, [sp, frame.req + dxg.D3dddiDestroyPagingQueue.paging_queue]
        add x0, sp, frame.req
        call [iat_D3DKMTDestroyPagingQueue] using x8
        sxtw x0, w0
    end
    ret

// d3dkmt_create_context(w0=device, w1=node, w2=flags) -> w0=context, x1=ntstatus
align 4
d3dkmt_create_context:
    frame save x29, x30, locals(req: dxg.D3dkmtCreateContextVirtual) align 16
        str w0,  [sp, frame.req + dxg.D3dkmtCreateContextVirtual.device]
        str w1,  [sp, frame.req + dxg.D3dkmtCreateContextVirtual.node_ordinal]
        str wzr, [sp, frame.req + dxg.D3dkmtCreateContextVirtual.engine_affinity]
        str w2,  [sp, frame.req + dxg.D3dkmtCreateContextVirtual.flags]
        str xzr, [sp, frame.req + dxg.D3dkmtCreateContextVirtual.priv_drv_data]
        str wzr, [sp, frame.req + dxg.D3dkmtCreateContextVirtual.priv_drv_data_size]
        str wzr, [sp, frame.req + dxg.D3dkmtCreateContextVirtual.client_hint]
        str wzr, [sp, frame.req + dxg.D3dkmtCreateContextVirtual.context]
        str wzr, [sp, frame.req + dxg.D3dkmtCreateContextVirtual._pad0]
        add x0, sp, frame.req
        call [iat_D3DKMTCreateContextVirtual] using x8
        sxtw x1, w0
        ldr w0, [sp, frame.req + dxg.D3dkmtCreateContextVirtual.context]
    end
    ret

// d3dkmt_destroy_context(w0=context) -> x0=ntstatus
align 4
d3dkmt_destroy_context:
    frame save x29, x30, locals(req: dxg.D3dkmtDestroyContext) align 16
        str w0, [sp, frame.req + dxg.D3dkmtDestroyContext.context]
        add x0, sp, frame.req
        call [iat_D3DKMTDestroyContext] using x8
        sxtw x0, w0
    end
    ret

// d3dkmt_create_monitored_fence(w0=device, x1=initial_val, x2=D3dkmtCreateSynchronizationObject2* out) -> x0=ntstatus
align 4
d3dkmt_create_monitored_fence:
    frame save x29, x30, x19..x21 align 16
        mov w19, w0
        mov x20, x1
        mov x21, x2
        mov x0, x21
        mov x1, dxg.D3dkmtCreateSynchronizationObject2.SIZE
        bl mem.zero
        str w19, [x21, dxg.D3dkmtCreateSynchronizationObject2.device]
        mov w9, dxg.D3DDDI_SYNCHRONIZATION_MONITORED_FENCE
        str w9,  [x21, dxg.D3dkmtCreateSynchronizationObject2.info_type]
        str x20, [x21, dxg.D3dkmtCreateSynchronizationObject2.initial_fence_value]
        mov x0, x21
        call [iat_D3DKMTCreateSynchronizationObject2] using x8
        sxtw x0, w0
    end
    ret

// d3dkmt_destroy_syncobj(w0=sync) -> x0=ntstatus
align 4
d3dkmt_destroy_syncobj:
    frame save x29, x30, locals(req: dxg.D3dkmtDestroySynchronizationObject) align 16
        str w0, [sp, frame.req + dxg.D3dkmtDestroySynchronizationObject.sync_object]
        add x0, sp, frame.req
        call [iat_D3DKMTDestroySynchronizationObject] using x8
        sxtw x0, w0
    end
    ret

// d3dkmt_create_alloc2(x0=D3dkmtCreateAllocation* req) -> x0=ntstatus
align 4
d3dkmt_create_alloc2:
    frame save x29, x30 align 16
        call [iat_D3DKMTCreateAllocation2] using x8
        sxtw x0, w0
    end
    ret

// d3dkmt_destroy_alloc2(w0=device, x1=u32* alloc_arr, w2=count) -> x0=ntstatus
align 4
d3dkmt_destroy_alloc2:
    frame save x29, x30, locals(req: dxg.D3dkmtDestroyAllocation2) align 16
        str w0,  [sp, frame.req + dxg.D3dkmtDestroyAllocation2.device]
        str wzr, [sp, frame.req + dxg.D3dkmtDestroyAllocation2.resource]
        str x1,  [sp, frame.req + dxg.D3dkmtDestroyAllocation2.allocations]
        str w2,  [sp, frame.req + dxg.D3dkmtDestroyAllocation2.alloc_count]
        str wzr, [sp, frame.req + dxg.D3dkmtDestroyAllocation2.flags]
        add x0, sp, frame.req
        call [iat_D3DKMTDestroyAllocation2] using x8
        sxtw x0, w0
    end
    ret

// d3dkmt_lock2(w0=device, w1=alloc, x2=u64* out_cpu_va) -> x0=ntstatus
align 4
d3dkmt_lock2:
    frame save x29, x30, x19, locals(req: dxg.D3dkmtLock2) align 16
        mov x19, x2
        str w0,  [sp, frame.req + dxg.D3dkmtLock2.device]
        str w1,  [sp, frame.req + dxg.D3dkmtLock2.allocation]
        str wzr, [sp, frame.req + dxg.D3dkmtLock2.flags]
        str wzr, [sp, frame.req + dxg.D3dkmtLock2.reserved]
        str xzr, [sp, frame.req + dxg.D3dkmtLock2.data]
        add x0, sp, frame.req
        call [iat_D3DKMTLock2] using x8
        sxtw x0, w0
        cmp x0, 0
        b.lt .lock_done
        cbz x19, .lock_done
        ldr x9, [sp, frame.req + dxg.D3dkmtLock2.data]
        str x9, [x19]
    .lock_done:
    end
    ret

// d3dkmt_unlock2(w0=device, w1=alloc) -> x0=ntstatus
align 4
d3dkmt_unlock2:
    frame save x29, x30, locals(req: dxg.D3dkmtUnlock2) align 16
        str w0, [sp, frame.req + dxg.D3dkmtUnlock2.device]
        str w1, [sp, frame.req + dxg.D3dkmtUnlock2.allocation]
        add x0, sp, frame.req
        call [iat_D3DKMTUnlock2] using x8
        sxtw x0, w0
    end
    ret

// d3dkmt_make_resident(w0=pq, x1=u32* allocs, w2=count, x3=u64* out_fence) -> x0=ntstatus
align 4
d3dkmt_make_resident:
    frame save x29, x30, x19, locals(req: dxg.D3dddiMakeResident) align 16
        mov x19, x3
        str w0,  [sp, frame.req + dxg.D3dddiMakeResident.paging_queue]
        str w2,  [sp, frame.req + dxg.D3dddiMakeResident.alloc_count]
        str x1,  [sp, frame.req + dxg.D3dddiMakeResident.allocation_list]
        str xzr, [sp, frame.req + dxg.D3dddiMakeResident.priority_list]
        str wzr, [sp, frame.req + dxg.D3dddiMakeResident.flags]
        str wzr, [sp, frame.req + dxg.D3dddiMakeResident._pad0]
        str xzr, [sp, frame.req + dxg.D3dddiMakeResident.paging_fence_value]
        str xzr, [sp, frame.req + dxg.D3dddiMakeResident.num_bytes_to_trim]
        add x0, sp, frame.req
        call [iat_D3DKMTMakeResident] using x8
        sxtw x0, w0
        cmp x0, 0
        b.lt .res_done
        cbz x19, .res_done
        ldr x9, [sp, frame.req + dxg.D3dddiMakeResident.paging_fence_value]
        str x9, [x19]
    .res_done:
    end
    ret

// d3dkmt_evict(w0=device, x1=u32* allocs, w2=count) -> x0=ntstatus
align 4
d3dkmt_evict:
    frame save x29, x30, locals(req: dxg.D3dkmtEvict) align 16
        str w0,  [sp, frame.req + dxg.D3dkmtEvict.device]
        str w2,  [sp, frame.req + dxg.D3dkmtEvict.alloc_count]
        str x1,  [sp, frame.req + dxg.D3dkmtEvict.allocations]
        str wzr, [sp, frame.req + dxg.D3dkmtEvict.flags]
        str wzr, [sp, frame.req + dxg.D3dkmtEvict.reserved]
        str xzr, [sp, frame.req + dxg.D3dkmtEvict.num_bytes_to_trim]
        add x0, sp, frame.req
        call [iat_D3DKMTEvict] using x8
        sxtw x0, w0
    end
    ret

// d3dkmt_free_gpu_va(w0=adapter, x1=base_address, x2=size_bytes) -> x0=ntstatus
align 4
d3dkmt_free_gpu_va:
    frame save x29, x30, locals(req: dxg.D3dkmtFreeGpuVirtualAddress) align 16
        str w0,  [sp, frame.req + dxg.D3dkmtFreeGpuVirtualAddress.adapter]
        str wzr, [sp, frame.req + dxg.D3dkmtFreeGpuVirtualAddress.reserved]
        str x1,  [sp, frame.req + dxg.D3dkmtFreeGpuVirtualAddress.base_address]
        str x2,  [sp, frame.req + dxg.D3dkmtFreeGpuVirtualAddress.size]
        add x0, sp, frame.req
        call [iat_D3DKMTFreeGpuVirtualAddress] using x8
        sxtw x0, w0
    end
    ret

// d3dkmt_map_gpu_va(x0=D3dddiMapGpuVirtualAddress* req) -> x0=ntstatus
align 4
d3dkmt_map_gpu_va:
    frame save x29, x30 align 16
        call [iat_D3DKMTMapGpuVirtualAddress] using x8
        sxtw x0, w0
    end
    ret

// d3dkmt_submit_command(x0=D3dkmtSubmitCommand* req) -> x0=ntstatus
align 4
d3dkmt_submit_command:
    frame save x29, x30 align 16
        call [iat_D3DKMTSubmitCommand] using x8
        sxtw x0, w0
    end
    ret

// d3dkmt_signal_fence_gpu2(w0=context, w1=syncobj, x2=fence_val) -> x0=ntstatus
align 4
d3dkmt_signal_fence_gpu2:
    frame save x29, x30, x19..x21, locals(req: dxg.D3dkmtSignalSynchronizationObjectFromGpu2, ctx_a: u32, syn_a: u32, val_a: u64) align 16
        mov w19, w0
        mov w20, w1
        mov x21, x2
        add x0, sp, frame.req
        mov x1, dxg.D3dkmtSignalSynchronizationObjectFromGpu2.SIZE
        bl mem.zero
        str w19, [sp, frame.ctx_a]
        str w20, [sp, frame.syn_a]
        str x21, [sp, frame.val_a]
        mov w9, 1
        str w9,  [sp, frame.req + dxg.D3dkmtSignalSynchronizationObjectFromGpu2.object_count]
        add x10, sp, frame.syn_a
        str x10, [sp, frame.req + dxg.D3dkmtSignalSynchronizationObjectFromGpu2.objects]
        str w9,  [sp, frame.req + dxg.D3dkmtSignalSynchronizationObjectFromGpu2.context_count]
        add x10, sp, frame.ctx_a
        str x10, [sp, frame.req + dxg.D3dkmtSignalSynchronizationObjectFromGpu2.contexts]
        add x10, sp, frame.val_a
        str x10, [sp, frame.req + dxg.D3dkmtSignalSynchronizationObjectFromGpu2.monitored_fence_values]
        add x0, sp, frame.req
        call [iat_D3DKMTSignalSynchronizationObjectFromGpu2] using x8
        sxtw x0, w0
    end
    ret

// d3dkmt_wait_fence_cpu(w0=device, w1=syncobj, x2=fence_val) -> x0=ntstatus
align 4
d3dkmt_wait_fence_cpu:
    frame save x29, x30, locals(req: dxg.D3dkmtWaitForSynchronizationObjectFromCpu, syn_a: u32, _p0: u32, val_a: u64) align 16
        str w1, [sp, frame.syn_a]
        str x2, [sp, frame.val_a]
        str w0, [sp, frame.req + dxg.D3dkmtWaitForSynchronizationObjectFromCpu.device]
        mov w9, 1
        str w9, [sp, frame.req + dxg.D3dkmtWaitForSynchronizationObjectFromCpu.object_count]
        add x10, sp, frame.syn_a
        str x10, [sp, frame.req + dxg.D3dkmtWaitForSynchronizationObjectFromCpu.objects]
        add x10, sp, frame.val_a
        str x10, [sp, frame.req + dxg.D3dkmtWaitForSynchronizationObjectFromCpu.fence_values]
        str xzr, [sp, frame.req + dxg.D3dkmtWaitForSynchronizationObjectFromCpu.async_event]
        str wzr, [sp, frame.req + dxg.D3dkmtWaitForSynchronizationObjectFromCpu.flags]
        str wzr, [sp, frame.req + dxg.D3dkmtWaitForSynchronizationObjectFromCpu._pad0]
        add x0, sp, frame.req
        call [iat_D3DKMTWaitForSynchronizationObjectFromCpu] using x8
        sxtw x0, w0
    end
    ret

// d3dkmt_invalidate_cache(w0=device, w1=alloc, x2=offset, x3=length) -> x0=ntstatus
align 4
d3dkmt_invalidate_cache:
    frame save x29, x30, locals(req: dxg.D3dkmtInvalidateCache) align 16
        str w0, [sp, frame.req + dxg.D3dkmtInvalidateCache.device]
        str w1, [sp, frame.req + dxg.D3dkmtInvalidateCache.allocation]
        str x2, [sp, frame.req + dxg.D3dkmtInvalidateCache.offset]
        str x3, [sp, frame.req + dxg.D3dkmtInvalidateCache.length]
        add x0, sp, frame.req
        call [iat_D3DKMTInvalidateCache] using x8
        sxtw x0, w0
    end
    ret

// d3dkmt_get_device_state(w0=device, w1=state_type, x2=D3dkmtGetDeviceState* out) -> x0=ntstatus
align 4
d3dkmt_get_device_state:
    frame save x29, x30, x19..x21 align 16
        mov w19, w0
        mov w20, w1
        mov x21, x2
        mov x0, x21
        mov x1, dxg.D3dkmtGetDeviceState.SIZE
        bl mem.zero
        str w19, [x21, dxg.D3dkmtGetDeviceState.device]
        str w20, [x21, dxg.D3dkmtGetDeviceState.state_type]
        mov x0, x21
        call [iat_D3DKMTGetDeviceState] using x8
        sxtw x0, w0
    end
    ret

// gdi_blit_bgra(x0=hdc, x1=bgra_pixels, w2=src_w, w3=src_h, w4=dst_w, w5=dst_h)
// Zero-copy blit from GPU-mapped top-down 32-bit BGRA framebuffer directly to Win32 HDC!
align 4
gdi_blit_bgra:
    frame save x29, x30, x19..x24, outargs 48, locals(bmi: BitmapInfoHeader) align 16
        mov x19, x0                 // hdc
        mov x20, x1                 // pixels
        mov w21, w2                 // src_w
        mov w22, w3                 // src_h
        mov w23, w4                 // dst_w
        mov w24, w5                 // dst_h

        // Zero and fill BITMAPINFOHEADER (top-down negative height!)
        add x0, sp, frame.bmi
        mov x1, BitmapInfoHeader.SIZE
        bl mem.zero
        mov w9, BitmapInfoHeader.SIZE
        str w9,  [sp, frame.bmi + BitmapInfoHeader.bi_size]
        str w21, [sp, frame.bmi + BitmapInfoHeader.bi_width]
        neg w9, w22
        str w9,  [sp, frame.bmi + BitmapInfoHeader.bi_height]
        mov w9, 1
        strh w9, [sp, frame.bmi + BitmapInfoHeader.bi_planes]
        mov w9, 32
        strh w9, [sp, frame.bmi + BitmapInfoHeader.bi_bit_count]

        // StretchDIBits(hdc, 0, 0, dst_w, dst_h, 0, 0, src_w, src_h, pixels, &bmi, DIB_RGB_COLORS, SRCCOPY)
        str w22, [sp, 0]            // SrcHeight
        str x20, [sp, 8]            // lpBits
        add x9, sp, frame.bmi
        str x9,  [sp, 16]           // lpbmi
        str wzr, [sp, 24]           // DIB_RGB_COLORS = 0
        movi w9, SRCCOPY
        str w9,  [sp, 32]           // SRCCOPY
        mov x0, x19
        mov w1, 0
        mov w2, 0
        mov w3, w23
        mov w4, w24
        mov w5, 0
        mov w6, 0
        mov w7, w21
        call [iat_StretchDIBits] using x8
    end
    ret

end

// ---- Composable PE32+ Import Regions for GDI32.dll ----
region iat, align=8
iat_gdi_start:
iat_D3DKMTEnumAdapters3:                      qword hn_D3DKMTEnumAdapters3
iat_D3DKMTQueryAdapterInfo:                   qword hn_D3DKMTQueryAdapterInfo
iat_D3DKMTCloseAdapter:                       qword hn_D3DKMTCloseAdapter
iat_D3DKMTCreateDevice:                       qword hn_D3DKMTCreateDevice
iat_D3DKMTDestroyDevice:                      qword hn_D3DKMTDestroyDevice
iat_D3DKMTCreatePagingQueue:                  qword hn_D3DKMTCreatePagingQueue
iat_D3DKMTDestroyPagingQueue:                 qword hn_D3DKMTDestroyPagingQueue
iat_D3DKMTCreateContextVirtual:               qword hn_D3DKMTCreateContextVirtual
iat_D3DKMTDestroyContext:                     qword hn_D3DKMTDestroyContext
iat_D3DKMTCreateSynchronizationObject2:       qword hn_D3DKMTCreateSynchronizationObject2
iat_D3DKMTDestroySynchronizationObject:       qword hn_D3DKMTDestroySynchronizationObject
iat_D3DKMTCreateAllocation2:                  qword hn_D3DKMTCreateAllocation2
iat_D3DKMTDestroyAllocation2:                 qword hn_D3DKMTDestroyAllocation2
iat_D3DKMTLock2:                              qword hn_D3DKMTLock2
iat_D3DKMTUnlock2:                            qword hn_D3DKMTUnlock2
iat_D3DKMTMakeResident:                       qword hn_D3DKMTMakeResident
iat_D3DKMTEvict:                              qword hn_D3DKMTEvict
iat_D3DKMTMapGpuVirtualAddress:               qword hn_D3DKMTMapGpuVirtualAddress
iat_D3DKMTFreeGpuVirtualAddress:              qword hn_D3DKMTFreeGpuVirtualAddress
iat_D3DKMTSubmitCommand:                      qword hn_D3DKMTSubmitCommand
iat_D3DKMTSignalSynchronizationObjectFromGpu2: qword hn_D3DKMTSignalSynchronizationObjectFromGpu2
iat_D3DKMTWaitForSynchronizationObjectFromCpu: qword hn_D3DKMTWaitForSynchronizationObjectFromCpu
iat_D3DKMTInvalidateCache:                    qword hn_D3DKMTInvalidateCache
iat_D3DKMTGetDeviceState:                     qword hn_D3DKMTGetDeviceState
iat_StretchDIBits:                            qword hn_StretchDIBits
                                              qword 0
end

region idt, align=4
    dword ilt_gdi, 0, 0, dll_gdi, iat_gdi_start
end

region rdata, align=8
ilt_gdi:
    qword hn_D3DKMTEnumAdapters3
    qword hn_D3DKMTQueryAdapterInfo
    qword hn_D3DKMTCloseAdapter
    qword hn_D3DKMTCreateDevice
    qword hn_D3DKMTDestroyDevice
    qword hn_D3DKMTCreatePagingQueue
    qword hn_D3DKMTDestroyPagingQueue
    qword hn_D3DKMTCreateContextVirtual
    qword hn_D3DKMTDestroyContext
    qword hn_D3DKMTCreateSynchronizationObject2
    qword hn_D3DKMTDestroySynchronizationObject
    qword hn_D3DKMTCreateAllocation2
    qword hn_D3DKMTDestroyAllocation2
    qword hn_D3DKMTLock2
    qword hn_D3DKMTUnlock2
    qword hn_D3DKMTMakeResident
    qword hn_D3DKMTEvict
    qword hn_D3DKMTMapGpuVirtualAddress
    qword hn_D3DKMTFreeGpuVirtualAddress
    qword hn_D3DKMTSubmitCommand
    qword hn_D3DKMTSignalSynchronizationObjectFromGpu2
    qword hn_D3DKMTWaitForSynchronizationObjectFromCpu
    qword hn_D3DKMTInvalidateCache
    qword hn_D3DKMTGetDeviceState
    qword hn_StretchDIBits
    qword 0

dll_gdi:   cstr "GDI32.dll"

align 2
hn_D3DKMTEnumAdapters3:                      word 0
                                             cstr "D3DKMTEnumAdapters3"
align 2
hn_D3DKMTQueryAdapterInfo:                   word 0
                                             cstr "D3DKMTQueryAdapterInfo"
align 2
hn_D3DKMTCloseAdapter:                       word 0
                                             cstr "D3DKMTCloseAdapter"
align 2
hn_D3DKMTCreateDevice:                       word 0
                                             cstr "D3DKMTCreateDevice"
align 2
hn_D3DKMTDestroyDevice:                      word 0
                                             cstr "D3DKMTDestroyDevice"
align 2
hn_D3DKMTCreatePagingQueue:                  word 0
                                             cstr "D3DKMTCreatePagingQueue"
align 2
hn_D3DKMTDestroyPagingQueue:                 word 0
                                             cstr "D3DKMTDestroyPagingQueue"
align 2
hn_D3DKMTCreateContextVirtual:               word 0
                                             cstr "D3DKMTCreateContextVirtual"
align 2
hn_D3DKMTDestroyContext:                     word 0
                                             cstr "D3DKMTDestroyContext"
align 2
hn_D3DKMTCreateSynchronizationObject2:       word 0
                                             cstr "D3DKMTCreateSynchronizationObject2"
align 2
hn_D3DKMTDestroySynchronizationObject:       word 0
                                             cstr "D3DKMTDestroySynchronizationObject"
align 2
hn_D3DKMTCreateAllocation2:                  word 0
                                             cstr "D3DKMTCreateAllocation2"
align 2
hn_D3DKMTDestroyAllocation2:                 word 0
                                             cstr "D3DKMTDestroyAllocation2"
align 2
hn_D3DKMTLock2:                              word 0
                                             cstr "D3DKMTLock2"
align 2
hn_D3DKMTUnlock2:                            word 0
                                             cstr "D3DKMTUnlock2"
align 2
hn_D3DKMTMakeResident:                       word 0
                                             cstr "D3DKMTMakeResident"
align 2
hn_D3DKMTEvict:                              word 0
                                             cstr "D3DKMTEvict"
align 2
hn_D3DKMTMapGpuVirtualAddress:               word 0
                                             cstr "D3DKMTMapGpuVirtualAddress"
align 2
hn_D3DKMTFreeGpuVirtualAddress:              word 0
                                             cstr "D3DKMTFreeGpuVirtualAddress"
align 2
hn_D3DKMTSubmitCommand:                      word 0
                                             cstr "D3DKMTSubmitCommand"
align 2
hn_D3DKMTSignalSynchronizationObjectFromGpu2: word 0
                                             cstr "D3DKMTSignalSynchronizationObjectFromGpu2"
align 2
hn_D3DKMTWaitForSynchronizationObjectFromCpu: word 0
                                             cstr "D3DKMTWaitForSynchronizationObjectFromCpu"
align 2
hn_D3DKMTInvalidateCache:                    word 0
                                             cstr "D3DKMTInvalidateCache"
align 2
hn_D3DKMTGetDeviceState:                     word 0
                                             cstr "D3DKMTGetDeviceState"
align 2
hn_StretchDIBits:                            word 0
                                             cstr "StretchDIBits"
end

end
