// tools/defogger/capture/gpu/dxg.asm — Layer 2: WSL2 /dev/dxg (WDDM D3DKMT) capture decoder
// Ground truth: Microsoft WSL2-Linux-Kernel include/uapi/misc/d3dkmthk.h (linux-msft-wsl-6.18.y),
// cross-checked against std/abi/dxg.asm (0 mismatches).
//
// Tracked ioctls:
//   LX_DXCREATEDEVICE                        (0xc0404702) / LX_DXDESTROYDEVICE               (0xc0044719)
//   LX_DXCREATECONTEXTVIRTUAL                (0xc0284704) / LX_DXDESTROYCONTEXT              (0xc0044705)
//   LX_DXCREATEHWQUEUE                       (0xc0304718) / LX_DXDESTROYHWQUEUE              (0xc004471b)
//   LX_DXCREATEALLOCATION                    (0xc0484706) / LX_DXDESTROYALLOCATION2          (0xc0184713)
//   LX_DXMAPGPUVIRTUALADDRESS                (0xc068470c) / LX_DXFREEGPUVIRTUALADDRESS       (0xc0184720)
//   LX_DXLOCK2                               (0xc0184725) / LX_DXUNLOCK2                     (0xc0084737)
//   LX_DXSUBMITCOMMAND                       (0xc180470f) / LX_DXSUBMITCOMMANDTOHWQUEUE      (0xc0384734)
//   LX_DXCREATESYNCHRONIZATIONOBJECT         (0xc0604710) / LX_DXDESTROYSYNCHRONIZATIONOBJECT(0xc004471d)
//   LX_DXSIGNALSYNCHRONIZATIONOBJECTFROMGPU2 (0xc0604733) / LX_DXWAITFORSYNCHRONIZATIONOBJECTFROMCPU (0xc028473a)
//   LX_DXSIGNALSYNCHRONIZATIONOBJECTFROMCPU  (0xc0204731) / LX_DXWAITFORSYNCHRONIZATIONOBJECTFROMGPU (0xc050473b)
//   LX_DXSUBMITSIGNALSYNCOBJECTSTOHWQUEUE    (0xc0284735) / LX_DXSUBMITWAITFORSYNCOBJECTSTOHWQUEUE   (0xc0184736)
//   LX_DXQUERYADAPTERINFO                    (0xc0184709) / LX_DXQUERYCLOCKCALIBRATION       (0xc028473d)
//
// Zero global mutable state, 0 bytes emitted on import.

if_arch x86
    bits 64
end

import "std/abi/dxg.asm" as dxg
import "defogger/target/linux/drm_abi.asm" as dabi
import "defogger/api/event.asm" as ev
import "defogger/capture/gpu/state.asm" as gst
import "defogger/capture/gpu/ktr_emit.asm" as gktr
import "defogger/capture/gpu/msm.asm" as msm

// ---- Additional WSL2 dxgkrnl uAPI structs & ioctls (include/uapi/misc/d3dkmthk.h) ----

struct D3dkmtCreateHwQueue
    context:                     u32    // +0
    flags:                       u32    // +4
    priv_drv_data_size:          u32    // +8
    reserved:                    u32    // +12
    priv_drv_data:               u64    // +16
    queue:                       u32    // +24 (out)
    queue_progress_fence:        u32    // +28 (out)
    queue_progress_fence_cpu_va: u64    // +32 (out)
    queue_progress_fence_gpu_va: u64    // +40 (out)
end
assert D3dkmtCreateHwQueue.SIZE == 48
assert D3dkmtCreateHwQueue.queue == 24

struct D3dkmtDestroyHwQueue
    queue: u32
end
assert D3dkmtDestroyHwQueue.SIZE == 4

struct D3dkmtSubmitCommandToHwQueue
    hwqueue:                   u32      // +0
    reserved:                  u32      // +4
    hwqueue_progress_fence_id: u64      // +8
    command_buffer:            u64      // +16 (GPU VA)
    command_length:            u32      // +24 (bytes)
    priv_drv_data_size:        u32      // +28
    priv_drv_data:             u64      // +32
    num_primaries:             u32      // +40
    reserved1:                 u32      // +44
    written_primaries:         u64      // +48
end
assert D3dkmtSubmitCommandToHwQueue.SIZE == 56
assert D3dkmtSubmitCommandToHwQueue.hwqueue_progress_fence_id == 8
assert D3dkmtSubmitCommandToHwQueue.command_buffer == 16
assert D3dkmtSubmitCommandToHwQueue.command_length == 24

struct D3dkmtSubmitWaitForSyncObjectsToHwQueue
    hwqueue:      u32                   // +0
    object_count: u32                   // +4
    objects:      u64                   // +8
    fence_values: u64                   // +16
end
assert D3dkmtSubmitWaitForSyncObjectsToHwQueue.SIZE == 24

struct D3dkmtSubmitSignalSyncObjectsToHwQueue
    flags:         u32                  // +0
    hwqueue_count: u32                  // +4
    hwqueues:      u64                  // +8
    object_count:  u32                  // +16
    reserved:      u32                  // +20
    objects:       u64                  // +24
    fence_values:  u64                  // +32
end
assert D3dkmtSubmitSignalSyncObjectsToHwQueue.SIZE == 40

struct D3dkmtWaitForSynchronizationObjectFromGpu
    context:                u32         // +0
    object_count:           u32         // +4
    objects:                u64         // +8
    monitored_fence_values: u64         // +16
    _union_pad:             u64[7]      // +24..79
end
assert D3dkmtWaitForSynchronizationObjectFromGpu.SIZE == 80

struct D3dkmtSignalSynchronizationObjectFromCpu
    device:       u32                   // +0
    object_count: u32                   // +4
    objects:      u64                   // +8
    fence_values: u64                   // +16
    flags:        u32                   // +24
    _pad0:        u32                   // +28
end
assert D3dkmtSignalSynchronizationObjectFromCpu.SIZE == 32

LX_DXCREATEHWQUEUE                       = (dxg.IOC_READWRITE << dxg.IOC_DIRSHIFT) | (D3dkmtCreateHwQueue.SIZE                       << dxg.IOC_SIZESHIFT) | (dxg.DXG_IOCTL_TYPE << dxg.IOC_TYPESHIFT) | 0x18
LX_DXDESTROYHWQUEUE                      = (dxg.IOC_READWRITE << dxg.IOC_DIRSHIFT) | (D3dkmtDestroyHwQueue.SIZE                      << dxg.IOC_SIZESHIFT) | (dxg.DXG_IOCTL_TYPE << dxg.IOC_TYPESHIFT) | 0x1b
LX_DXSIGNALSYNCHRONIZATIONOBJECTFROMCPU  = (dxg.IOC_READWRITE << dxg.IOC_DIRSHIFT) | (D3dkmtSignalSynchronizationObjectFromCpu.SIZE  << dxg.IOC_SIZESHIFT) | (dxg.DXG_IOCTL_TYPE << dxg.IOC_TYPESHIFT) | 0x31
LX_DXSUBMITCOMMANDTOHWQUEUE              = (dxg.IOC_READWRITE << dxg.IOC_DIRSHIFT) | (D3dkmtSubmitCommandToHwQueue.SIZE              << dxg.IOC_SIZESHIFT) | (dxg.DXG_IOCTL_TYPE << dxg.IOC_TYPESHIFT) | 0x34
LX_DXSUBMITSIGNALSYNCOBJECTSTOHWQUEUE    = (dxg.IOC_READWRITE << dxg.IOC_DIRSHIFT) | (D3dkmtSubmitSignalSyncObjectsToHwQueue.SIZE    << dxg.IOC_SIZESHIFT) | (dxg.DXG_IOCTL_TYPE << dxg.IOC_TYPESHIFT) | 0x35
LX_DXSUBMITWAITFORSYNCOBJECTSTOHWQUEUE   = (dxg.IOC_READWRITE << dxg.IOC_DIRSHIFT) | (D3dkmtSubmitWaitForSyncObjectsToHwQueue.SIZE   << dxg.IOC_SIZESHIFT) | (dxg.DXG_IOCTL_TYPE << dxg.IOC_TYPESHIFT) | 0x36
LX_DXWAITFORSYNCHRONIZATIONOBJECTFROMGPU = (dxg.IOC_READWRITE << dxg.IOC_DIRSHIFT) | (D3dkmtWaitForSynchronizationObjectFromGpu.SIZE << dxg.IOC_SIZESHIFT) | (dxg.DXG_IOCTL_TYPE << dxg.IOC_TYPESHIFT) | 0x3b

assert LX_DXCREATEHWQUEUE                       == 0xc0304718
assert LX_DXDESTROYHWQUEUE                      == 0xc004471b
assert LX_DXSIGNALSYNCHRONIZATIONOBJECTFROMCPU  == 0xc0204731
assert LX_DXSUBMITCOMMANDTOHWQUEUE              == 0xc0384734
assert LX_DXSUBMITSIGNALSYNCOBJECTSTOHWQUEUE    == 0xc0284735
assert LX_DXSUBMITWAITFORSYNCOBJECTSTOHWQUEUE   == 0xc0184736
assert LX_DXWAITFORSYNCHRONIZATIONOBJECTFROMGPU == 0xc050473b

// Compile-time cross-check of std/abi/dxg.asm ioctls against WSL2 d3dkmthk.h
assert dxg.LX_DXCREATEDEVICE                        == 0xc0404702
assert dxg.LX_DXCREATECONTEXTVIRTUAL                == 0xc0284704
assert dxg.LX_DXDESTROYCONTEXT                      == 0xc0044705
assert dxg.LX_DXCREATEALLOCATION                    == 0xc0484706
assert dxg.LX_DXQUERYADAPTERINFO                    == 0xc0184709
assert dxg.LX_DXMAPGPUVIRTUALADDRESS                == 0xc068470c
assert dxg.LX_DXSUBMITCOMMAND                       == 0xc180470f
assert dxg.LX_DXCREATESYNCHRONIZATIONOBJECT         == 0xc0604710
assert dxg.LX_DXDESTROYALLOCATION2                  == 0xc0184713
assert dxg.LX_DXDESTROYDEVICE                       == 0xc0044719
assert dxg.LX_DXDESTROYSYNCHRONIZATIONOBJECT        == 0xc004471d
assert dxg.LX_DXFREEGPUVIRTUALADDRESS               == 0xc0184720
assert dxg.LX_DXLOCK2                               == 0xc0184725
assert dxg.LX_DXSIGNALSYNCHRONIZATIONOBJECTFROMGPU2 == 0xc0604733
assert dxg.LX_DXUNLOCK2                             == 0xc0084737
assert dxg.LX_DXWAITFORSYNCHRONIZATIONOBJECTFROMCPU == 0xc028473a
assert dxg.LX_DXQUERYCLOCKCALIBRATION               == 0xc028473d

DXG_MAX_ALLOCS_BATCH = 16
DXG_IB_CAP_MAX       = 65536
DXG_IP_COMPUTE       = 1        // matches AMDGPU_HW_IP_COMPUTE for uniform timeline/submits formatting

// ============================================================================
// Machine-Checkable Contracts (x86-64 SysV AMD64)
// ============================================================================
if_arch x86_64
    contract _dxg_capture_submit_ib
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 5056
        stack_net 0
    end
    contract dxg_on_ioctl_enter
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 5248
        stack_net 0
    end
    contract dxg_on_ioctl_exit
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 5312
        stack_net 0
    end
end

region text, align=16
if_arch x86_64
    // _dxg_capture_submit_ib(rdi=session, rsi=tid_slot, rdx=submit*, rcx=cmd_va, r8d=cmd_len, r9=enter_ns) -> rax=GpuIbRef* or 0
    _dxg_capture_submit_ib:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 32                 // [rsp+0]=enter_ns, [rsp+8]=submit*, [rsp+16]=cmd_va, [rsp+24]=cmd_len
        mov rbx, rdi                // session
        mov r12, rsi                // tid_slot
        mov qword [rsp + 8], rdx    // submit*
        mov qword [rsp + 16], rcx   // cmd_va
        mov dword [rsp + 24], r8d   // cmd_len
        mov qword [rsp + 0], r9     // enter_ns

        mov rdi, rbx
        mov esi, dword [rdx + gst.GpuSubmitEntry.submit_id]
        call gst.gpu_ib_alloc
        test rax, rax
        jz .dci_done
        mov r13, rax                // GpuIbRef*

        mov rax, qword [rsp + 16]
        mov qword [r13 + gst.GpuIbRef.va_start], rax
        mov eax, dword [rsp + 24]
        mov dword [r13 + gst.GpuIbRef.ib_bytes], eax
        mov dword [r13 + gst.GpuIbRef.ip_type], DXG_IP_COMPUTE
        mov dword [r13 + gst.GpuIbRef.ring], 0

        mov r14, qword [rsp + 8]
        mov dword [r14 + gst.GpuSubmitEntry.ip_type], DXG_IP_COMPUTE
        mov dword [r14 + gst.GpuSubmitEntry.ring], 0
        inc dword [r14 + gst.GpuSubmitEntry.num_ibs]

        mov r15d, dword [rsp + 24]
        test r15d, r15d
        jz .dci_emit
        xor r10d, r10d              // GPU_CAP_EXACT
        cmp r15d, DXG_IB_CAP_MAX
        jbe .dci_sz_ok
        mov r15d, DXG_IB_CAP_MAX
        mov r10d, dabi.GPU_CAP_TRUNCATED
    .dci_sz_ok:
        mov rcx, qword [rbx + gst.GpuCapSession.ib_pool_ptr]
        test rcx, rcx
        jz .dci_emit
        mov rdx, qword [rbx + gst.GpuCapSession.ib_pool_used]
        lea rax, [rdx + r15]
        cmp rax, qword [rbx + gst.GpuCapSession.ib_pool_cap]
        ja .dci_emit

        push rdx                    // pool_off
        push r10                    // expected cap_status
        add rcx, rdx                // local_buf = ib_pool + used
        mov rdi, rbx
        mov rsi, r12
        mov rdx, qword [rsp + 32]   // [rsp+16] + 16 pushes = cmd_va
        mov r8, r15
        call msm.gpu_vendor_read_gpu_va
        pop r10
        pop rdx                     // pool_off
        test rax, rax
        jle .dci_emit               // remains GPU_CAP_UNAVAILABLE

        mov dword [r13 + gst.GpuIbRef.pool_off], edx
        mov dword [r13 + gst.GpuIbRef.pool_len], eax
        mov dword [r13 + gst.GpuIbRef.cap_status], r10d
        add rdx, rax
        mov qword [rbx + gst.GpuCapSession.ib_pool_used], rdx

        // Scan captured Adreno PM4 IB for CP_EVENT_WRITE7(EV_WRITE_ALWAYSON) EOP timestamp VA
        mov edi, dword [r13 + gst.GpuIbRef.pool_off]
        add rdi, qword [rbx + gst.GpuCapSession.ib_pool_ptr]
        mov esi, dword [r13 + gst.GpuIbRef.pool_len]
        call msm.adreno_scan_ib_for_eop_ts
        test rax, rax
        jz .dci_emit
        mov qword [r14 + gst.GpuSubmitEntry.gpu_eop_va], rax

    .dci_emit:
        mov rdi, rbx
        mov rsi, r13
        mov rdx, qword [rsp + 0]
        call gktr.gpu_ktr_emit_ib
        mov rax, r13
    .dci_done:
        add rsp, 32
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // dxg_on_ioctl_enter(rdi=session, rsi=GpuTidState*, rdx=ioctl_req, rcx=arg_ptr, r8=enter_ns) -> rax=0
    dxg_on_ioctl_enter:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 128                // [rsp+0..111]=ioctl struct buf (up to 104B MapGpuVA)
        mov rbx, rdi                // session
        mov r12, rsi                // tid_slot
        mov r13d, edx               // ioctl_req
        mov r14, rcx                // arg_ptr
        mov r15, r8                 // enter_ns
        inc qword [rbx + gst.GpuCapSession.ioctl_total]

        cmp r13d, dxg.LX_DXQUERYADAPTERINFO
        je .de_qai
        cmp r13d, dxg.LX_DXQUERYCLOCKCALIBRATION
        je .de_qclk
        cmp r13d, dxg.LX_DXCREATEDEVICE
        je .de_ok
        cmp r13d, dxg.LX_DXDESTROYDEVICE
        je .de_destroy_u32
        cmp r13d, dxg.LX_DXCREATECONTEXTVIRTUAL
        je .de_create_ctx
        cmp r13d, dxg.LX_DXDESTROYCONTEXT
        je .de_destroy_u32
        cmp r13d, LX_DXCREATEHWQUEUE
        je .de_create_hwq
        cmp r13d, LX_DXDESTROYHWQUEUE
        je .de_destroy_u32
        cmp r13d, dxg.LX_DXCREATEALLOCATION
        je .de_create_alloc
        cmp r13d, dxg.LX_DXDESTROYALLOCATION2
        je .de_destroy_alloc
        cmp r13d, dxg.LX_DXMAPGPUVIRTUALADDRESS
        je .de_map_va
        cmp r13d, dxg.LX_DXFREEGPUVIRTUALADDRESS
        je .de_free_va
        cmp r13d, dxg.LX_DXLOCK2
        je .de_lock2
        cmp r13d, dxg.LX_DXUNLOCK2
        je .de_unlock2
        cmp r13d, dxg.LX_DXSUBMITCOMMAND
        je .de_submit_cmd
        cmp r13d, LX_DXSUBMITCOMMANDTOHWQUEUE
        je .de_submit_hwq
        cmp r13d, dxg.LX_DXCREATESYNCHRONIZATIONOBJECT
        je .de_ok
        cmp r13d, dxg.LX_DXDESTROYSYNCHRONIZATIONOBJECT
        je .de_destroy_u32
        cmp r13d, dxg.LX_DXSIGNALSYNCHRONIZATIONOBJECTFROMGPU2
        je .de_sig_gpu2
        cmp r13d, dxg.LX_DXWAITFORSYNCHRONIZATIONOBJECTFROMCPU
        je .de_wait_cpu
        cmp r13d, LX_DXWAITFORSYNCHRONIZATIONOBJECTFROMGPU
        je .de_wait_gpu
        cmp r13d, LX_DXSIGNALSYNCHRONIZATIONOBJECTFROMCPU
        je .de_sig_cpu
        cmp r13d, LX_DXSUBMITWAITFORSYNCOBJECTSTOHWQUEUE
        je .de_hwq_wait
        cmp r13d, LX_DXSUBMITSIGNALSYNCOBJECTSTOHWQUEUE
        je .de_hwq_sig
        jmp .de_ok

    .de_qai:
        inc qword [rbx + gst.GpuCapSession.info_query_cnt]
        mov rdi, r12
        mov rsi, r14
        mov rdx, rsp
        mov ecx, dxg.D3dkmtQueryAdapterInfo.SIZE
        call msm.gpu_vendor_read_mem
        cmp rax, dxg.D3dkmtQueryAdapterInfo.SIZE
        jne .de_ok
        mov rax, qword [rsp + 0]    // adapter, type
        mov qword [r12 + gst.GpuTidState.saved_in0], rax
        mov rax, qword [rsp + dxg.D3dkmtQueryAdapterInfo.private_data]
        mov qword [r12 + gst.GpuTidState.saved_in1], rax
        mov eax, dword [rsp + dxg.D3dkmtQueryAdapterInfo.private_data_size]
        mov qword [r12 + gst.GpuTidState.saved_in2], rax
        jmp .de_ok

    .de_qclk:
        inc qword [rbx + gst.GpuCapSession.info_query_cnt]
        jmp .de_ok

    .de_destroy_u32:
        mov rdi, r12
        mov rsi, r14
        mov rdx, rsp
        mov ecx, 4
        call msm.gpu_vendor_read_mem
        cmp rax, 4
        jne .de_ok
        mov eax, dword [rsp + 0]
        mov qword [r12 + gst.GpuTidState.saved_in0], rax
        jmp .de_ok

    .de_create_ctx:
        mov rdi, r12
        mov rsi, r14
        mov rdx, rsp
        mov ecx, dxg.D3dkmtCreateContextVirtual.SIZE
        call msm.gpu_vendor_read_mem
        cmp rax, dxg.D3dkmtCreateContextVirtual.SIZE
        jne .de_ok
        mov eax, dword [rsp + dxg.D3dkmtCreateContextVirtual.node_ordinal]
        mov qword [r12 + gst.GpuTidState.saved_in0], rax
        jmp .de_ok

    .de_create_hwq:
        mov rdi, r12
        mov rsi, r14
        mov rdx, rsp
        mov ecx, D3dkmtCreateHwQueue.SIZE
        call msm.gpu_vendor_read_mem
        cmp rax, D3dkmtCreateHwQueue.SIZE
        jne .de_ok
        mov eax, dword [rsp + D3dkmtCreateHwQueue.context]
        mov qword [r12 + gst.GpuTidState.saved_in0], rax
        jmp .de_ok

    .de_create_alloc:
        mov rdi, r12
        mov rsi, r14
        mov rdx, rsp
        mov ecx, dxg.D3dkmtCreateAllocation.SIZE
        call msm.gpu_vendor_read_mem
        cmp rax, dxg.D3dkmtCreateAllocation.SIZE
        jne .de_ok
        mov eax, dword [rsp + dxg.D3dkmtCreateAllocation.alloc_count]
        mov qword [r12 + gst.GpuTidState.saved_in0], rax
        mov rax, qword [rsp + dxg.D3dkmtCreateAllocation.allocation_info]
        mov qword [r12 + gst.GpuTidState.saved_in1], rax
        mov eax, dword [rsp + dxg.D3dkmtCreateAllocation.flags]
        mov qword [r12 + gst.GpuTidState.saved_in2], rax
        mov rax, qword [rsp + dxg.D3dkmtCreateAllocation.priv_drv_data]
        mov qword [r12 + gst.GpuTidState.saved_in3], rax
        jmp .de_ok

    .de_destroy_alloc:
        mov rdi, r12
        mov rsi, r14
        mov rdx, rsp
        mov ecx, dxg.D3dkmtDestroyAllocation2.SIZE
        call msm.gpu_vendor_read_mem
        cmp rax, dxg.D3dkmtDestroyAllocation2.SIZE
        jne .de_ok
        mov eax, dword [rsp + dxg.D3dkmtDestroyAllocation2.alloc_count]
        mov qword [r12 + gst.GpuTidState.saved_in0], rax
        mov rax, qword [rsp + dxg.D3dkmtDestroyAllocation2.allocations]
        mov qword [r12 + gst.GpuTidState.saved_in1], rax
        jmp .de_ok

    .de_map_va:
        mov rdi, r12
        mov rsi, r14
        mov rdx, rsp
        mov ecx, dxg.D3dddiMapGpuVirtualAddress.SIZE
        call msm.gpu_vendor_read_mem
        cmp rax, dxg.D3dddiMapGpuVirtualAddress.SIZE
        jne .de_ok
        mov eax, dword [rsp + dxg.D3dddiMapGpuVirtualAddress.allocation]
        mov qword [r12 + gst.GpuTidState.saved_in0], rax
        mov rax, qword [rsp + dxg.D3dddiMapGpuVirtualAddress.offset_in_pages]
        mov qword [r12 + gst.GpuTidState.saved_in1], rax
        mov rax, qword [rsp + dxg.D3dddiMapGpuVirtualAddress.size_in_pages]
        mov qword [r12 + gst.GpuTidState.saved_in2], rax
        mov rax, qword [rsp + dxg.D3dddiMapGpuVirtualAddress.protection]
        mov qword [r12 + gst.GpuTidState.saved_in3], rax
        jmp .de_ok

    .de_free_va:
        mov rdi, r12
        mov rsi, r14
        mov rdx, rsp
        mov ecx, dxg.D3dkmtFreeGpuVirtualAddress.SIZE
        call msm.gpu_vendor_read_mem
        cmp rax, dxg.D3dkmtFreeGpuVirtualAddress.SIZE
        jne .de_ok
        mov rax, qword [rsp + dxg.D3dkmtFreeGpuVirtualAddress.base_address]
        mov qword [r12 + gst.GpuTidState.saved_in0], rax
        mov rax, qword [rsp + dxg.D3dkmtFreeGpuVirtualAddress.size]
        mov qword [r12 + gst.GpuTidState.saved_in1], rax
        jmp .de_ok

    .de_lock2:
        mov rdi, r12
        mov rsi, r14
        mov rdx, rsp
        mov ecx, dxg.D3dkmtLock2.SIZE
        call msm.gpu_vendor_read_mem
        cmp rax, dxg.D3dkmtLock2.SIZE
        jne .de_ok
        mov eax, dword [rsp + dxg.D3dkmtLock2.allocation]
        mov qword [r12 + gst.GpuTidState.saved_in0], rax
        jmp .de_ok

    .de_unlock2:
        mov rdi, r12
        mov rsi, r14
        mov rdx, rsp
        mov ecx, dxg.D3dkmtUnlock2.SIZE
        call msm.gpu_vendor_read_mem
        cmp rax, dxg.D3dkmtUnlock2.SIZE
        jne .de_ok
        mov eax, dword [rsp + dxg.D3dkmtUnlock2.allocation]
        mov qword [r12 + gst.GpuTidState.saved_in0], rax
        jmp .de_ok

    .de_submit_cmd:
        mov dword [r12 + gst.GpuTidState.pending_sub], 0xffffffff
        // Read first 36 bytes of D3dkmtSubmitCommand (covers command_buffer, command_length, flags, broadcast_context_count, broadcast_context[0])
        mov rdi, r12
        mov rsi, r14
        mov rdx, rsp
        mov ecx, 36
        call msm.gpu_vendor_read_mem
        cmp rax, 36
        jne .de_ok
        mov esi, dword [rsp + dxg.D3dkmtSubmitCommand.broadcast_context]
        mov rdi, rbx
        mov rdx, r15
        call gst.gpu_submit_alloc
        test rax, rax
        jz .de_ok
        mov ecx, dword [rax + gst.GpuSubmitEntry.submit_id]
        mov dword [r12 + gst.GpuTidState.pending_sub], ecx
        mov rdx, rax                // submit*
        mov rdi, rbx
        mov rsi, r12
        mov rcx, qword [rsp + dxg.D3dkmtSubmitCommand.command_buffer]
        mov r8d, dword [rsp + dxg.D3dkmtSubmitCommand.command_length]
        mov r9, r15
        call _dxg_capture_submit_ib
        jmp .de_ok

    .de_submit_hwq:
        mov dword [r12 + gst.GpuTidState.pending_sub], 0xffffffff
        mov rdi, r12
        mov rsi, r14
        mov rdx, rsp
        mov ecx, D3dkmtSubmitCommandToHwQueue.SIZE
        call msm.gpu_vendor_read_mem
        cmp rax, D3dkmtSubmitCommandToHwQueue.SIZE
        jne .de_ok
        mov esi, dword [rsp + D3dkmtSubmitCommandToHwQueue.hwqueue]
        mov rdi, rbx
        mov rdx, r15
        call gst.gpu_submit_alloc
        test rax, rax
        jz .de_ok
        mov ecx, dword [rax + gst.GpuSubmitEntry.submit_id]
        mov dword [r12 + gst.GpuTidState.pending_sub], ecx
        mov rcx, qword [rsp + D3dkmtSubmitCommandToHwQueue.hwqueue_progress_fence_id]
        mov qword [rax + gst.GpuSubmitEntry.seq], rcx
        mov rdx, rax
        mov rdi, rbx
        mov rsi, r12
        mov rcx, qword [rsp + D3dkmtSubmitCommandToHwQueue.command_buffer]
        mov r8d, dword [rsp + D3dkmtSubmitCommandToHwQueue.command_length]
        mov r9, r15
        call _dxg_capture_submit_ib
        jmp .de_ok

    .de_sig_gpu2:
        mov qword [r12 + gst.GpuTidState.saved_in0], 0
        mov qword [r12 + gst.GpuTidState.saved_in1], 0
        mov rdi, r12
        mov rsi, r14
        mov rdx, rsp
        mov ecx, dxg.D3dkmtSignalSynchronizationObjectFromGpu2.SIZE
        call msm.gpu_vendor_read_mem
        cmp rax, dxg.D3dkmtSignalSynchronizationObjectFromGpu2.SIZE
        jne .de_ok
        // Read first context handle & first monitored fence value (if present)
        cmp dword [rsp + dxg.D3dkmtSignalSynchronizationObjectFromGpu2.context_count], 0
        je .de_sig_gpu2_fv
        mov rdi, r12
        mov rsi, qword [rsp + dxg.D3dkmtSignalSynchronizationObjectFromGpu2.contexts]
        lea rdx, [rsp + 112]
        mov ecx, 4
        call msm.gpu_vendor_read_mem
        cmp rax, 4
        jne .de_sig_gpu2_fv
        mov eax, dword [rsp + 112]
        mov qword [r12 + gst.GpuTidState.saved_in0], rax
    .de_sig_gpu2_fv:
        cmp dword [rsp + dxg.D3dkmtSignalSynchronizationObjectFromGpu2.object_count], 0
        je .de_ok
        mov rdi, r12
        mov rsi, qword [rsp + dxg.D3dkmtSignalSynchronizationObjectFromGpu2.monitored_fence_values]
        lea rdx, [rsp + 112]
        mov ecx, 8
        call msm.gpu_vendor_read_mem
        cmp rax, 8
        jne .de_ok
        mov rax, qword [rsp + 112]
        mov qword [r12 + gst.GpuTidState.saved_in1], rax
        jmp .de_ok

    .de_wait_cpu:
        inc qword [rbx + gst.GpuCapSession.wait_cs_cnt]
        mov qword [r12 + gst.GpuTidState.saved_in0], 0
        mov rdi, r12
        mov rsi, r14
        mov rdx, rsp
        mov ecx, dxg.D3dkmtWaitForSynchronizationObjectFromCpu.SIZE
        call msm.gpu_vendor_read_mem
        cmp rax, dxg.D3dkmtWaitForSynchronizationObjectFromCpu.SIZE
        jne .de_ok
        cmp dword [rsp + dxg.D3dkmtWaitForSynchronizationObjectFromCpu.object_count], 0
        je .de_ok
        mov rdi, r12
        mov rsi, qword [rsp + dxg.D3dkmtWaitForSynchronizationObjectFromCpu.fence_values]
        lea rdx, [rsp + 112]
        mov ecx, 8
        call msm.gpu_vendor_read_mem
        cmp rax, 8
        jne .de_ok
        mov rax, qword [rsp + 112]
        mov qword [r12 + gst.GpuTidState.saved_in0], rax
        jmp .de_ok

    .de_wait_gpu:
        inc qword [rbx + gst.GpuCapSession.syncobj_wait_cnt]
        mov qword [r12 + gst.GpuTidState.saved_in0], 0
        mov rdi, r12
        mov rsi, r14
        mov rdx, rsp
        mov ecx, D3dkmtWaitForSynchronizationObjectFromGpu.SIZE
        call msm.gpu_vendor_read_mem
        cmp rax, D3dkmtWaitForSynchronizationObjectFromGpu.SIZE
        jne .de_ok
        mov eax, dword [rsp + D3dkmtWaitForSynchronizationObjectFromGpu.context]
        mov qword [r12 + gst.GpuTidState.saved_in0], rax
        jmp .de_ok

    .de_sig_cpu:
        mov qword [r12 + gst.GpuTidState.saved_in0], 0
        mov rdi, r12
        mov rsi, r14
        mov rdx, rsp
        mov ecx, D3dkmtSignalSynchronizationObjectFromCpu.SIZE
        call msm.gpu_vendor_read_mem
        cmp rax, D3dkmtSignalSynchronizationObjectFromCpu.SIZE
        jne .de_ok
        cmp dword [rsp + D3dkmtSignalSynchronizationObjectFromCpu.object_count], 0
        je .de_ok
        mov rdi, r12
        mov rsi, qword [rsp + D3dkmtSignalSynchronizationObjectFromCpu.fence_values]
        lea rdx, [rsp + 112]
        mov ecx, 8
        call msm.gpu_vendor_read_mem
        cmp rax, 8
        jne .de_ok
        mov rax, qword [rsp + 112]
        mov qword [r12 + gst.GpuTidState.saved_in0], rax
        jmp .de_ok

    .de_hwq_wait:
        inc qword [rbx + gst.GpuCapSession.syncobj_wait_cnt]
        mov qword [r12 + gst.GpuTidState.saved_in0], 0
        mov rdi, r12
        mov rsi, r14
        mov rdx, rsp
        mov ecx, D3dkmtSubmitWaitForSyncObjectsToHwQueue.SIZE
        call msm.gpu_vendor_read_mem
        cmp rax, D3dkmtSubmitWaitForSyncObjectsToHwQueue.SIZE
        jne .de_ok
        mov eax, dword [rsp + D3dkmtSubmitWaitForSyncObjectsToHwQueue.hwqueue]
        mov qword [r12 + gst.GpuTidState.saved_in0], rax
        jmp .de_ok

    .de_hwq_sig:
        mov qword [r12 + gst.GpuTidState.saved_in0], 0
        mov rdi, r12
        mov rsi, r14
        mov rdx, rsp
        mov ecx, D3dkmtSubmitSignalSyncObjectsToHwQueue.SIZE
        call msm.gpu_vendor_read_mem
        cmp rax, D3dkmtSubmitSignalSyncObjectsToHwQueue.SIZE
        jne .de_ok
        cmp dword [rsp + D3dkmtSubmitSignalSyncObjectsToHwQueue.object_count], 0
        je .de_ok
        mov rdi, r12
        mov rsi, qword [rsp + D3dkmtSubmitSignalSyncObjectsToHwQueue.fence_values]
        lea rdx, [rsp + 112]
        mov ecx, 8
        call msm.gpu_vendor_read_mem
        cmp rax, 8
        jne .de_ok
        mov rax, qword [rsp + 112]
        mov qword [r12 + gst.GpuTidState.saved_in0], rax

    .de_ok:
        xor eax, eax
        add rsp, 128
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // dxg_on_ioctl_exit(rdi=session, rsi=GpuTidState*, rdx=ret_val, rcx=exit_ns) -> rax=0
    dxg_on_ioctl_exit:
        push rbx
        push r12
        push r13
        push r14
        push r15
        // [rsp+0..111]   = output struct read buf (up to 104B)
        // [rsp+112..207] = D3dddiAllocationInfo2 (96B)
        // [rsp+208..231] = D3dkmtCreateStandardAllocation (24B) / u32[6]
        // [rsp+232..239] = u64 scratch (eop_ts / loop counter)
        sub rsp, 256
        mov rbx, rdi                // session
        mov r12, rsi                // tid_slot
        mov r13, rdx                // ret_val
        mov r14, rcx                // exit_ns
        mov r15d, dword [r12 + gst.GpuTidState.arg1]

        cmp r15d, dxg.LX_DXQUERYADAPTERINFO
        je .dx_qai
        cmp r15d, dxg.LX_DXQUERYCLOCKCALIBRATION
        je .dx_qclk
        cmp r15d, dxg.LX_DXCREATEDEVICE
        je .dx_create_dev
        cmp r15d, dxg.LX_DXCREATECONTEXTVIRTUAL
        je .dx_create_ctx
        cmp r15d, dxg.LX_DXDESTROYCONTEXT
        je .dx_destroy_ctx
        cmp r15d, LX_DXCREATEHWQUEUE
        je .dx_create_hwq
        cmp r15d, LX_DXDESTROYHWQUEUE
        je .dx_destroy_ctx
        cmp r15d, dxg.LX_DXCREATEALLOCATION
        je .dx_create_alloc
        cmp r15d, dxg.LX_DXDESTROYALLOCATION2
        je .dx_destroy_alloc
        cmp r15d, dxg.LX_DXMAPGPUVIRTUALADDRESS
        je .dx_map_va
        cmp r15d, dxg.LX_DXFREEGPUVIRTUALADDRESS
        je .dx_free_va
        cmp r15d, dxg.LX_DXLOCK2
        je .dx_lock2
        cmp r15d, dxg.LX_DXUNLOCK2
        je .dx_unlock2
        cmp r15d, dxg.LX_DXSUBMITCOMMAND
        je .dx_submit_cmd
        cmp r15d, LX_DXSUBMITCOMMANDTOHWQUEUE
        je .dx_submit_hwq
        cmp r15d, dxg.LX_DXCREATESYNCHRONIZATIONOBJECT
        je .dx_create_sync
        cmp r15d, dxg.LX_DXSIGNALSYNCHRONIZATIONOBJECTFROMGPU2
        je .dx_sig_gpu2
        cmp r15d, dxg.LX_DXWAITFORSYNCHRONIZATIONOBJECTFROMCPU
        je .dx_wait_cpu
        cmp r15d, LX_DXWAITFORSYNCHRONIZATIONOBJECTFROMGPU
        je .dx_sync_generic
        cmp r15d, LX_DXSIGNALSYNCHRONIZATIONOBJECTFROMCPU
        je .dx_sync_generic
        cmp r15d, LX_DXSUBMITWAITFORSYNCOBJECTSTOHWQUEUE
        je .dx_sync_generic
        cmp r15d, LX_DXSUBMITSIGNALSYNCOBJECTSTOHWQUEUE
        je .dx_sync_generic
        jmp .dx_ok

    .dx_qai:
        test r13, r13
        js .dx_ok
        mov eax, dword [r12 + gst.GpuTidState.saved_in0 + 4]    // type
        cmp eax, dxg.KMTQAITYPE_ADAPTERTYPE
        jne .dx_ok
        cmp qword [r12 + gst.GpuTidState.saved_in2], 4
        jb .dx_ok
        mov rdi, r12
        mov rsi, qword [r12 + gst.GpuTidState.saved_in1]
        mov rdx, rsp
        mov ecx, 4
        call msm.gpu_vendor_read_mem
        cmp rax, 4
        jne .dx_ok
        mov eax, dword [rsp + 0]
        mov dword [rbx + gst.GpuCapSession.device_id], eax
        jmp .dx_ok

    .dx_qclk:
        test r13, r13
        js .dx_ok
        mov rdi, r12
        mov rsi, qword [r12 + gst.GpuTidState.arg2]
        mov rdx, rsp
        mov ecx, dxg.D3dkmtQueryClockCalibration.SIZE
        call msm.gpu_vendor_read_mem
        cmp rax, dxg.D3dkmtQueryClockCalibration.SIZE
        jne .dx_ok
        // gpu_frequency (Hz at +12) -> freq_khz = gpu_frequency / 1000
        mov rax, qword [rsp + dxg.D3dkmtQueryClockCalibration.gpu_frequency]
        test rax, rax
        jz .dx_qclk_use_cur
        xor edx, edx
        mov ecx, 1000
        div rcx
        mov dword [rbx + gst.GpuCapSession.gpu_freq_khz], eax
        mov r8d, eax
        jmp .dx_qclk_add
    .dx_qclk_use_cur:
        mov r8d, dword [rbx + gst.GpuCapSession.gpu_freq_khz]
    .dx_qclk_add:
        mov rdi, rbx
        mov rsi, qword [r12 + gst.GpuTidState.enter_ns]
        mov rdx, r14
        mov rcx, qword [rsp + dxg.D3dkmtQueryClockCalibration.gpu_clock_counter]
        mov r9d, dabi.GPU_CAL_METHOD_TRACEE
        call gst.gpu_cal_add_sample
        test rax, rax
        jz .dx_ok
        mov rdi, rbx
        mov rsi, rax
        call gktr.gpu_ktr_emit_clock_cal
        jmp .dx_ok

    .dx_create_dev:
        test r13, r13
        js .dx_ok
        mov rdi, r12
        mov rsi, qword [r12 + gst.GpuTidState.arg2]
        mov rdx, rsp
        mov ecx, 16
        call msm.gpu_vendor_read_mem
        cmp rax, 16
        jne .dx_ok
        mov rdi, rbx
        mov esi, dword [rsp + dxg.D3dkmtCreateDevice.device]
        xor edx, edx
        mov rcx, r14
        call gktr.gpu_ktr_emit_queue
        jmp .dx_ok

    .dx_create_ctx:
        test r13, r13
        js .dx_ok
        mov rdi, r12
        mov rsi, qword [r12 + gst.GpuTidState.arg2]
        mov rdx, rsp
        mov ecx, dxg.D3dkmtCreateContextVirtual.SIZE
        call msm.gpu_vendor_read_mem
        cmp rax, dxg.D3dkmtCreateContextVirtual.SIZE
        jne .dx_ok
        mov esi, dword [rsp + dxg.D3dkmtCreateContextVirtual.context]
        mov edx, dword [r12 + gst.GpuTidState.saved_in0]
        mov rdi, rbx
        call gst.gpu_ctx_alloc
        mov rdi, rbx
        mov esi, dword [rsp + dxg.D3dkmtCreateContextVirtual.context]
        mov edx, DXG_IP_COMPUTE << 8
        mov rcx, r14
        call gktr.gpu_ktr_emit_queue
        jmp .dx_ok

    .dx_create_hwq:
        test r13, r13
        js .dx_ok
        mov rdi, r12
        mov rsi, qword [r12 + gst.GpuTidState.arg2]
        mov rdx, rsp
        mov ecx, D3dkmtCreateHwQueue.SIZE
        call msm.gpu_vendor_read_mem
        cmp rax, D3dkmtCreateHwQueue.SIZE
        jne .dx_ok
        mov esi, dword [rsp + D3dkmtCreateHwQueue.queue]
        xor edx, edx
        mov rdi, rbx
        call gst.gpu_ctx_alloc
        mov rdi, rbx
        mov esi, dword [rsp + D3dkmtCreateHwQueue.queue]
        mov edx, DXG_IP_COMPUTE << 8
        mov rcx, r14
        call gktr.gpu_ktr_emit_queue
        jmp .dx_ok

    .dx_destroy_ctx:
        test r13, r13
        js .dx_ok
        mov rdi, rbx
        mov esi, dword [r12 + gst.GpuTidState.saved_in0]
        call gst.gpu_ctx_free
        jmp .dx_ok

    .dx_create_alloc:
        test r13, r13
        js .dx_ok
        // Determine default allocation size (check standard allocation heap_size if flag set)
        mov qword [rsp + 232], 4096
        mov eax, dword [r12 + gst.GpuTidState.saved_in2]
        test eax, dxg.D3DKMT_CREATEALLOC_STANDARD_ALLOCATION
        jz .dx_ca_loop_init
        mov rsi, qword [r12 + gst.GpuTidState.saved_in3]
        test rsi, rsi
        jz .dx_ca_loop_init
        mov rdi, r12
        lea rdx, [rsp + 208]
        mov ecx, dxg.D3dkmtCreateStandardAllocation.SIZE
        call msm.gpu_vendor_read_mem
        cmp rax, dxg.D3dkmtCreateStandardAllocation.SIZE
        jne .dx_ca_loop_init
        mov rax, qword [rsp + 208 + dxg.D3dkmtCreateStandardAllocation.heap_size]
        test rax, rax
        jz .dx_ca_loop_init
        mov qword [rsp + 232], rax

    .dx_ca_loop_init:
        mov ecx, dword [r12 + gst.GpuTidState.saved_in0]        // alloc_count
        test ecx, ecx
        jz .dx_ok
        cmp ecx, DXG_MAX_ALLOCS_BATCH
        jbe .dx_ca_cnt_ok
        mov ecx, DXG_MAX_ALLOCS_BATCH
    .dx_ca_cnt_ok:
        mov dword [rsp + 240], ecx  // count
        mov dword [rsp + 244], 0    // i
    .dx_ca_lp:
        mov eax, dword [rsp + 244]
        cmp eax, dword [rsp + 240]
        jae .dx_ok
        imul rsi, rax, dxg.D3dddiAllocationInfo2.SIZE
        add rsi, qword [r12 + gst.GpuTidState.saved_in1]
        mov rdi, r12
        lea rdx, [rsp + 112]
        mov ecx, dxg.D3dddiAllocationInfo2.SIZE
        call msm.gpu_vendor_read_mem
        cmp rax, dxg.D3dddiAllocationInfo2.SIZE
        jne .dx_ok                  // truncated allocation_info array -> stop cleanly

        // Create BO entry (pass domain_flags=0 to avoid AMDGPU bit-1 collision)
        mov rdi, rbx
        mov esi, dword [rsp + 112 + dxg.D3dddiAllocationInfo2.allocation]
        mov rdx, qword [rsp + 232]  // size
        xor ecx, ecx
        xor r8d, r8d
        call gst.gpu_bo_create
        test rax, rax
        jz .dx_ca_nx
        mov rcx, qword [r12 + gst.GpuTidState.saved_in2]
        mov qword [rax + gst.GpuBoEntry.domain_flags], rcx
        // Bind sysmem CPU VA if provided
        mov rdx, qword [rsp + 112 + dxg.D3dddiAllocationInfo2.sysmem]
        test rdx, rdx
        jz .dx_ca_chk_va
        mov qword [rax + gst.GpuBoEntry.cpu_va], rdx
        mov rdx, qword [rsp + 232]
        mov qword [rax + gst.GpuBoEntry.cpu_len], rdx
        or dword [rax + gst.GpuBoEntry.flags], gst.GPU_BO_F_CPU_MAPPED | gst.GPU_BO_F_CPU_VISIBLE
    .dx_ca_chk_va:
        mov rsi, qword [rsp + 112 + dxg.D3dddiAllocationInfo2.gpu_virtual_address]
        test rsi, rsi
        jz .dx_ca_nx
        mov rdi, rbx
        mov rdx, qword [rsp + 232]
        mov ecx, dword [rsp + 112 + dxg.D3dddiAllocationInfo2.allocation]
        xor r8d, r8d
        xor r9d, r9d
        call gst.gpu_va_map
    .dx_ca_nx:
        inc dword [rsp + 244]
        jmp .dx_ca_lp

    .dx_destroy_alloc:
        test r13, r13
        js .dx_ok
        mov ecx, dword [r12 + gst.GpuTidState.saved_in0]
        test ecx, ecx
        jz .dx_ok
        cmp ecx, DXG_MAX_ALLOCS_BATCH
        jbe .dx_da_cnt_ok
        mov ecx, DXG_MAX_ALLOCS_BATCH
    .dx_da_cnt_ok:
        shl ecx, 2                  // * 4 bytes per handle
        mov rdi, r12
        mov rsi, qword [r12 + gst.GpuTidState.saved_in1]
        mov rdx, rsp
        call msm.gpu_vendor_read_mem
        test rax, rax
        jle .dx_ok
        shr eax, 2
        mov dword [rsp + 240], eax
        mov dword [rsp + 244], 0
    .dx_da_lp:
        mov eax, dword [rsp + 244]
        cmp eax, dword [rsp + 240]
        jae .dx_ok
        mov esi, dword [rsp + rax*4]
        mov rdi, rbx
        call gst.gpu_bo_close
        inc dword [rsp + 244]
        jmp .dx_da_lp

    .dx_map_va:
        // Accept STATUS_SUCCESS (0) and STATUS_PENDING (0x103)
        test r13, r13
        js .dx_ok
        mov rdi, r12
        mov rsi, qword [r12 + gst.GpuTidState.arg2]
        mov rdx, rsp
        mov ecx, dxg.D3dddiMapGpuVirtualAddress.SIZE
        call msm.gpu_vendor_read_mem
        cmp rax, dxg.D3dddiMapGpuVirtualAddress.SIZE
        jne .dx_ok
        mov r8, qword [r12 + gst.GpuTidState.saved_in1]         // offset_in_pages
        shl r8, 12                                              // bo_off
        mov rdx, qword [r12 + gst.GpuTidState.saved_in2]        // size_in_pages
        shl rdx, 12                                             // size_bytes
        // Update BO size if mapped range exceeds initial placeholder size
        push rdx
        push r8
        mov rdi, rbx
        mov esi, dword [r12 + gst.GpuTidState.saved_in0]
        call gst.gpu_bo_find
        pop r8
        pop rdx
        test rax, rax
        jz .dx_mv_map
        lea rcx, [r8 + rdx]
        cmp qword [rax + gst.GpuBoEntry.size], rcx
        jae .dx_mv_map
        mov qword [rax + gst.GpuBoEntry.size], rcx
    .dx_mv_map:
        mov rdi, rbx
        mov rsi, qword [rsp + dxg.D3dddiMapGpuVirtualAddress.virtual_address]
        mov ecx, dword [r12 + gst.GpuTidState.saved_in0]        // allocation handle
        mov r9d, dword [r12 + gst.GpuTidState.saved_in3]        // protection
        call gst.gpu_va_map
        jmp .dx_ok

    .dx_free_va:
        test r13, r13
        js .dx_ok
        mov rdi, rbx
        mov rsi, qword [r12 + gst.GpuTidState.saved_in0]
        mov rdx, qword [r12 + gst.GpuTidState.saved_in1]
        call gst.gpu_va_unmap
        jmp .dx_ok

    .dx_lock2:
        test r13, r13
        js .dx_ok
        mov rdi, r12
        mov rsi, qword [r12 + gst.GpuTidState.arg2]
        mov rdx, rsp
        mov ecx, dxg.D3dkmtLock2.SIZE
        call msm.gpu_vendor_read_mem
        cmp rax, dxg.D3dkmtLock2.SIZE
        jne .dx_ok
        mov rdi, rbx
        mov esi, dword [r12 + gst.GpuTidState.saved_in0]
        call gst.gpu_bo_find
        test rax, rax
        jz .dx_ok
        mov rcx, qword [rsp + dxg.D3dkmtLock2.data]
        mov qword [rax + gst.GpuBoEntry.cpu_va], rcx
        mov rcx, qword [rax + gst.GpuBoEntry.size]
        mov qword [rax + gst.GpuBoEntry.cpu_len], rcx
        or dword [rax + gst.GpuBoEntry.flags], gst.GPU_BO_F_CPU_MAPPED | gst.GPU_BO_F_CPU_VISIBLE
        and dword [rax + gst.GpuBoEntry.flags], ~gst.GPU_BO_F_UNAVAILABLE
        jmp .dx_ok

    .dx_unlock2:
        test r13, r13
        js .dx_ok
        mov rdi, rbx
        mov esi, dword [r12 + gst.GpuTidState.saved_in0]
        call gst.gpu_bo_find
        test rax, rax
        jz .dx_ok
        mov qword [rax + gst.GpuBoEntry.cpu_va], 0
        mov qword [rax + gst.GpuBoEntry.cpu_len], 0
        and dword [rax + gst.GpuBoEntry.flags], ~gst.GPU_BO_F_CPU_MAPPED
        jmp .dx_ok

    .dx_submit_cmd:
    .dx_submit_hwq:
        mov eax, dword [r12 + gst.GpuTidState.pending_sub]
        cmp eax, dword [rbx + gst.GpuCapSession.submit_cnt]
        jae .dx_ok
        imul r8, rax, gst.GpuSubmitEntry.SIZE
        lea r9, [rbx + gst.GpuCapSession.submits]
        add r8, r9
        mov qword [r8 + gst.GpuSubmitEntry.cpu_exit_ns], r14
        test r13, r13
        jns .dx_sub_ok
        mov dword [r8 + gst.GpuSubmitEntry.cs_errno], r13d
        jmp .dx_ok
    .dx_sub_ok:
        // Assign default monotonic seq (submit_id + 1) if HW queue didn't supply progress fence
        cmp qword [r8 + gst.GpuSubmitEntry.seq], 0
        jne .dx_sub_emit
        mov eax, dword [r8 + gst.GpuSubmitEntry.submit_id]
        inc eax
        mov qword [r8 + gst.GpuSubmitEntry.seq], rax
    .dx_sub_emit:
        mov rdi, rbx
        mov rsi, r8
        call gktr.gpu_ktr_emit_submit
        jmp .dx_ok

    .dx_create_sync:
        test r13, r13
        js .dx_ok
        mov rdi, r12
        mov rsi, qword [r12 + gst.GpuTidState.arg2]
        mov rdx, rsp
        mov ecx, dxg.D3dkmtCreateSynchronizationObject2.SIZE
        call msm.gpu_vendor_read_mem
        cmp rax, dxg.D3dkmtCreateSynchronizationObject2.SIZE
        jne .dx_ok
        mov rdi, rbx
        mov esi, DXG_IP_COMPUTE << 8
        mov rdx, r14
        mov ecx, dword [rsp + dxg.D3dkmtCreateSynchronizationObject2.sync_object]
        mov r8d, gktr.GPU_SYNC_SYNCOBJ
        mov r9d, ev.EVID_OBSERVED
        call gktr.gpu_ktr_emit_sync
        jmp .dx_ok

    .dx_sig_gpu2:
        test r13, r13
        js .dx_ok
        // Associate monitored fence value with latest pending submit on this context
        mov eax, dword [r12 + gst.GpuTidState.saved_in0]        // ctx
        mov rcx, qword [r12 + gst.GpuTidState.saved_in1]        // fence_val
        test rcx, rcx
        jz .dx_sg2_emit
        mov edx, dword [rbx + gst.GpuCapSession.submit_cnt]
        test edx, edx
        jz .dx_sg2_emit
    .dx_sg2_lp:
        dec edx
        imul r8, rdx, gst.GpuSubmitEntry.SIZE
        lea r9, [rbx + gst.GpuCapSession.submits]
        add r8, r9
        cmp dword [r8 + gst.GpuSubmitEntry.ctx_id], eax
        jne .dx_sg2_nx
        cmp dword [r8 + gst.GpuSubmitEntry.fence_status], dabi.GPU_FENCE_PENDING
        jne .dx_sg2_nx
        mov qword [r8 + gst.GpuSubmitEntry.seq], rcx
        jmp .dx_sg2_emit
    .dx_sg2_nx:
        test edx, edx
        jnz .dx_sg2_lp
    .dx_sg2_emit:
        mov rdi, rbx
        mov esi, DXG_IP_COMPUTE << 8
        mov rdx, r14
        mov rcx, qword [r12 + gst.GpuTidState.saved_in1]
        mov r8d, gktr.GPU_SYNC_EMIT
        mov r9d, ev.EVID_OBSERVED | ev.EVID_ATTEMPTED
        call gktr.gpu_ktr_emit_sync
        jmp .dx_ok

    .dx_wait_cpu:
        test r13, r13
        js .dx_ok
        // Mark all pending submits with seq <= waited fence_value as GPU_FENCE_SIGNALED
        mov r10, qword [r12 + gst.GpuTidState.saved_in0]        // fence_val
        mov ecx, dword [rbx + gst.GpuCapSession.submit_cnt]
        test ecx, ecx
        jz .dx_wc_emit
        xor edx, edx
    .dx_wc_lp:
        cmp edx, ecx
        jae .dx_wc_emit
        push rcx
        push rdx
        push r10
        imul r8, rdx, gst.GpuSubmitEntry.SIZE
        lea r9, [rbx + gst.GpuCapSession.submits]
        add r8, r9
        cmp dword [r8 + gst.GpuSubmitEntry.fence_status], dabi.GPU_FENCE_PENDING
        jne .dx_wc_nx
        mov rax, qword [r8 + gst.GpuSubmitEntry.seq]
        test rax, rax
        jz .dx_wc_nx
        cmp rax, r10
        ja .dx_wc_nx
        mov dword [r8 + gst.GpuSubmitEntry.fence_status], dabi.GPU_FENCE_SIGNALED
        mov qword [r8 + gst.GpuSubmitEntry.fence_done_ns], r14
        // Read EOP GPU timestamp if CP_EVENT_WRITE7(EV_WRITE_ALWAYSON) VA was detected
        mov r9, qword [r8 + gst.GpuSubmitEntry.gpu_eop_va]
        test r9, r9
        jz .dx_wc_nx
        push r8
        mov rdi, rbx
        mov rsi, r12
        mov rdx, r9
        lea rcx, [rsp + 264]        // [rsp+232] + 32 (4 pushes)
        mov r8d, 8
        call msm.gpu_vendor_read_gpu_va
        pop r8
        cmp rax, 8
        jne .dx_wc_nx
        mov rax, qword [rsp + 256]  // [rsp+232] + 24 (3 pushes)
        mov qword [r8 + gst.GpuSubmitEntry.gpu_eop_ts], rax
        mov dword [r8 + gst.GpuSubmitEntry.gpu_eop_valid], 1
    .dx_wc_nx:
        pop r10
        pop rdx
        pop rcx
        inc edx
        jmp .dx_wc_lp
    .dx_wc_emit:
        mov rdi, rbx
        mov esi, DXG_IP_COMPUTE << 8
        mov rdx, r14
        mov rcx, qword [r12 + gst.GpuTidState.saved_in0]
        mov r8d, gktr.GPU_SYNC_SIGNALED
        mov r9d, ev.EVID_OBSERVED | ev.EVID_COMPLETED
        call gktr.gpu_ktr_emit_sync
        jmp .dx_ok

    .dx_sync_generic:
        test r13, r13
        js .dx_ok
        mov rdi, rbx
        mov esi, DXG_IP_COMPUTE << 8
        mov rdx, r14
        mov rcx, qword [r12 + gst.GpuTidState.saved_in0]
        mov r8d, gktr.GPU_SYNC_SYNCOBJ
        mov r9d, ev.EVID_OBSERVED | ev.EVID_COMPLETED
        call gktr.gpu_ktr_emit_sync

    .dx_ok:
        xor eax, eax
        add rsp, 256
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret
end
end
