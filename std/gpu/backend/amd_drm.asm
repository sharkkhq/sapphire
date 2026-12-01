// std/gpu/backend/amd_drm.asm — Layer 2: Unified Zero-Cost AMD RDNA 2 Backend (Linux /dev/dri/renderD*)
// Dependencies: Layer 0 (abi/drm, gpu/types), Layer 1 (gpu/amd/cmd), Layer 2 (gpu/drm/amdgpu_rt).
// Emits 0 bytes on import. Exact API parity with std/gpu/backend/adreno_dxg.asm!
// All routines are contract-verified by kyogre advise --contracts.
//
// Zero-cost static binding:
//   import "std/gpu/backend/amd_drm.asm" as gpu
//   call gpu.dev_open / gpu.slab_alloc / gpu.pipeline_create / gpu.cmd_begin / gpu.cmd_dispatch / gpu.cmd_barrier / gpu.submit / gpu.wait
// Optional runtime dispatch: call `gpu.fill_ops(&ops)` to populate a GpuBackendOps vtable.

if_arch x86_64
bits 64

import "../../abi/drm.asm" as drm
import "../types.asm" as gt
import "../amd/cmd.asm" as acmd
import "../amd/cmd_gfx.asm" as agcmd
import "../drm/amdgpu_rt.asm" as amdgpu

// Caller-owned unified GPU device state (216 bytes; zero hidden heap allocations)
struct GpuDevice
    rt:         amdgpu.AmdgpuDevice     // +0..159  (160 B)
    info:       gt.GpuDeviceInfo        // +160..207 (48 B)
    open_flags: u32                     // +208
    _pad0:      u32                     // +212
end
assert GpuDevice.SIZE == 216
assert GpuDevice.info == 160

// ============================================================================
// Machine-Checkable Contracts (x86-64 SysV AMD64)
// ============================================================================

contract dev_open
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1296
    stack_net 0
end

contract dev_close
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r11, flags
    stack_max 64
    stack_net 0
end

contract slab_alloc
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 192
    stack_net 0
end

contract slab_free
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 144
    stack_net 0
end

contract slab_sync_host
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract pipeline_create
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 160
    stack_net 0
end

contract cmd_begin
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, flags
    stack_max 16
    stack_net 0
end

contract cmd_dispatch
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 336
    stack_net 0
end

contract cmd_barrier
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r10, flags
    stack_max 112
    stack_net 0
end

contract cmd_write32
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r10, flags
    stack_max 96
    stack_net 0
end

contract cmd_write64
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r10, flags
    stack_max 96
    stack_net 0
end

contract cmd_timestamp
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 112
    stack_net 0
end

contract cmd_end
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8, r9, flags
    stack_max 112
    stack_net 0
end

contract submit
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 208
    stack_net 0
end

contract wait
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 80
    stack_net 0
end

contract poll
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 80
    stack_net 0
end

contract fill_ops
    inputs    rdi
    outputs   rax
    clobbers  rcx, flags
    stack_max 0
    stack_net 0
end

contract dev_open_path
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1296
    stack_net 0
end

contract submit_queue
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 288
    stack_net 0
end

contract wait_fence
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 80
    stack_net 0
end

contract poll_fence
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 80
    stack_net 0
end

// ============================================================================
// Implementation
//   region core    : device open/close, slab alloc/free/sync (shared compute & 3D)
//   region compute : compute ring submit/wait/poll, GpuBackendOps vtable fill_ops
//   region gfx     : path-selected open, multi-queue submit_queue, wait_fence, poll_fence
// ============================================================================

region core, align=16

// dev_open(rdi=GpuDevice* dev) -> rax=GPU_OK / -err
dev_open:
    frame save rbx, align 16
        test rdi, rdi
        jz .bad
        mov rbx, rdi
        call amdgpu.amdgpu_open_auto
        test rax, rax
        jnz .done

        // Populate portable GpuDeviceInfo at dev.info (+160)
        mov dword [rbx + GpuDevice.info + gt.GpuDeviceInfo.backend_id], gt.GPU_BACKEND_AMD_DRM
        mov dword [rbx + GpuDevice.info + gt.GpuDeviceInfo.vendor_id], 0x1002
        mov eax, [rbx + GpuDevice.rt + amdgpu.AmdgpuDevice.device_id]
        mov [rbx + GpuDevice.info + gt.GpuDeviceInfo.device_id], eax
        mov dword [rbx + GpuDevice.info + gt.GpuDeviceInfo.flags], 0
        mov rax, [rbx + GpuDevice.rt + amdgpu.AmdgpuDevice.vram_bytes]
        mov [rbx + GpuDevice.info + gt.GpuDeviceInfo.vram_bytes], rax
        mov eax, [rbx + GpuDevice.rt + amdgpu.AmdgpuDevice.gpu_freq_khz]
        imul rax, rax, 1000
        mov [rbx + GpuDevice.info + gt.GpuDeviceInfo.clock_freq_hz], rax
        mov dword [rbx + GpuDevice.info + gt.GpuDeviceInfo.max_wg_size], 1024
        mov dword [rbx + GpuDevice.info + gt.GpuDeviceInfo.min_buf_align], 256
        mov dword [rbx + GpuDevice.info + gt.GpuDeviceInfo.shader_align], 256
        mov dword [rbx + GpuDevice.info + gt.GpuDeviceInfo._pad0], 0
        mov dword [rbx + GpuDevice.open_flags], 1
        xor eax, eax
        jmp .done
    .bad:
        mov rax, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// dev_close(rdi=GpuDevice* dev) -> rax=GPU_OK / -err
dev_close:
    frame save rbx, align 16
        test rdi, rdi
        jz .bad
        mov rbx, rdi
        call amdgpu.amdgpu_close
        mov dword [rbx + GpuDevice.open_flags], 0
        xor eax, eax
        jmp .done
    .bad:
        mov rax, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// slab_alloc(rdi=GpuDevice*, rsi=bytes, edx=flags, rcx=GpuSlab* out) -> rax=GPU_OK/-err
slab_alloc:
    jmp amdgpu.amdgpu_bo_alloc

// slab_free(rdi=GpuDevice*, rsi=GpuSlab*) -> rax=GPU_OK/-err
slab_free:
    jmp amdgpu.amdgpu_bo_free

// slab_sync_host(rdi=GpuDevice*, rsi=GpuSlab*, rdx=offset, rcx=len) -> rax=GPU_OK/-err
// Host-coherent GTT mapping: mfence ensures CPU/WC visibility ordering.
slab_sync_host:
    test rdi, rdi
    jz .bad
    test rsi, rsi
    jz .bad
    mfence
    xor eax, eax
    ret
.bad:
    mov rax, gt.GPU_ERR_INVALID
    ret

end

// Layer 1 command/pipeline zero-byte canonical aliases (0 bytes emitted, 0 jump veneers)
alias pipeline_create = acmd.amd_pipeline_create
alias cmd_begin       = acmd.amd_cmd_begin
alias cmd_dispatch    = acmd.amd_cmd_dispatch
alias cmd_barrier     = acmd.amd_cmd_barrier
alias cmd_write32     = acmd.amd_cmd_write32
alias cmd_write64     = acmd.amd_cmd_write64
alias cmd_timestamp   = acmd.amd_cmd_timestamp
alias cmd_end         = acmd.amd_cmd_end

region compute, align=16

// submit(rdi=GpuDevice* dev, rsi=GpuCmdBuf* cb, rdx=GpuFence* out_fence) -> rax=GPU_OK/-err
// Submits recorded compute PM4 command buffer to AMDGPU_HW_IP_COMPUTE ring 0.
submit:
    frame save rbx, r12, locals(seq: u64), align 16
        test rdi, rdi
        jz .bad
        test rsi, rsi
        jz .bad
        test rdx, rdx
        jz .bad
        mov eax, [rsi + gt.GpuCmdBuf.err]
        test eax, eax
        jnz .sticky
        mov r8, [rsi + gt.GpuCmdBuf.cursor_bytes]
        test r8, r8
        jz .bad

        mov rbx, rdx                // out_fence
        mov r12, rsi                // cb
        mov rcx, [r12 + gt.GpuCmdBuf.ib_gpu_va]
        mov esi, drm.AMDGPU_HW_IP_COMPUTE
        xor edx, edx                // ring 0
        lea r9, [rsp + frame.seq]
        call amdgpu.amdgpu_submit_ib
        test rax, rax
        jnz .done

        mov rax, [rsp + frame.seq]
        mov [rbx + gt.GpuFence.value], rax
        mov qword [rbx + gt.GpuFence.fence_cpu_va], 0
        mov dword [rbx + gt.GpuFence.sync_obj], 0
        mov dword [rbx + gt.GpuFence.backend_tag], gt.GPU_BACKEND_AMD_DRM
        xor eax, eax
        jmp .done
    .sticky:
        movsxd rax, eax
        jmp .done
    .bad:
        mov rax, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// wait(rdi=GpuDevice* dev, rsi=GpuFence* fence, rdx=timeout_ns) -> rax=GPU_OK / GPU_ERR_TIMEOUT / -err
// Note: pass drm.AMDGPU_TIMEOUT_INFINITE (-1) or 0 for non-blocking; positive values wait infinitely
// on AMDGPU since DRM_IOCTL_AMDGPU_WAIT_CS expects absolute CLOCK_MONOTONIC ns.
wait:
    test rdi, rdi
    jz .bad
    test rsi, rsi
    jz .bad
    mov rcx, [rsi + gt.GpuFence.value]
    mov r8, rdx
    test r8, r8
    jz .go
    mov r8, drm.AMDGPU_TIMEOUT_INFINITE
.go:
    mov esi, drm.AMDGPU_HW_IP_COMPUTE
    xor edx, edx
    jmp amdgpu.amdgpu_wait_cs
.bad:
    mov rax, gt.GPU_ERR_INVALID
    ret

// poll(rdi=GpuDevice* dev, rsi=GpuFence* fence) -> rax=GPU_OK (done) / GPU_ERR_TIMEOUT (busy) / -err
poll:
    test rdi, rdi
    jz .bad
    test rsi, rsi
    jz .bad
    mov rcx, [rsi + gt.GpuFence.value]
    mov esi, drm.AMDGPU_HW_IP_COMPUTE
    xor edx, edx
    xor r8d, r8d                // timeout = 0 (non-blocking)
    jmp amdgpu.amdgpu_wait_cs
.bad:
    mov rax, gt.GPU_ERR_INVALID
    ret

// fill_ops(rdi=GpuBackendOps* ops) -> rax=GPU_OK / -err
fill_ops:
    test rdi, rdi
    jz .bad
    lea rcx, [rel dev_open]
    mov [rdi + gt.GpuBackendOps.fn_dev_open], rcx
    lea rcx, [rel dev_close]
    mov [rdi + gt.GpuBackendOps.fn_dev_close], rcx
    lea rcx, [rel slab_alloc]
    mov [rdi + gt.GpuBackendOps.fn_slab_alloc], rcx
    lea rcx, [rel slab_free]
    mov [rdi + gt.GpuBackendOps.fn_slab_free], rcx
    lea rcx, [rel slab_sync_host]
    mov [rdi + gt.GpuBackendOps.fn_slab_sync_host], rcx
    lea rcx, [rel pipeline_create]
    mov [rdi + gt.GpuBackendOps.fn_pipeline_create], rcx
    lea rcx, [rel cmd_begin]
    mov [rdi + gt.GpuBackendOps.fn_cmd_begin], rcx
    lea rcx, [rel cmd_dispatch]
    mov [rdi + gt.GpuBackendOps.fn_cmd_dispatch], rcx
    lea rcx, [rel cmd_barrier]
    mov [rdi + gt.GpuBackendOps.fn_cmd_barrier], rcx
    lea rcx, [rel cmd_write32]
    mov [rdi + gt.GpuBackendOps.fn_cmd_write32], rcx
    lea rcx, [rel cmd_write64]
    mov [rdi + gt.GpuBackendOps.fn_cmd_write64], rcx
    lea rcx, [rel cmd_timestamp]
    mov [rdi + gt.GpuBackendOps.fn_cmd_timestamp], rcx
    lea rcx, [rel cmd_end]
    mov [rdi + gt.GpuBackendOps.fn_cmd_end], rcx
    lea rcx, [rel submit]
    mov [rdi + gt.GpuBackendOps.fn_submit], rcx
    lea rcx, [rel wait]
    mov [rdi + gt.GpuBackendOps.fn_wait], rcx
    lea rcx, [rel poll]
    mov [rdi + gt.GpuBackendOps.fn_poll], rcx
    xor eax, eax
    ret
.bad:
    mov rax, gt.GPU_ERR_INVALID
    ret

end

// Zero-byte canonical aliases for unified 3D & DMA-BUF graphics API (0 bytes emitted, 0 jump veneers)
alias slab_export_dmabuf   = amdgpu.amdgpu_bo_export_dmabuf
alias tex_write_desc       = agcmd.amd_tex_write_desc
alias cmd_begin_pass       = agcmd.amd_cmd_begin_pass
alias cmd_set_viewport     = agcmd.amd_cmd_set_viewport
alias cmd_bind_index_buf   = agcmd.amd_cmd_bind_index_buf
alias cmd_draw_fast        = agcmd.amd_cmd_draw_fast
alias cmd_draw_indirect    = agcmd.amd_cmd_draw_indirect
alias cmd_end_pass         = agcmd.amd_cmd_end_pass
alias cmd_gfx_timestamp    = agcmd.amd_cmd_gfx_timestamp
alias cmd_barrier_indirect = agcmd.amd_cmd_barrier_indirect

// Optional `gfx` region: multi-queue submission (GFX + COMPUTE), path-selected device open,
// and queue-aware fence wait/poll. Compute-only callers emitting only `gpu.text` pay 0 bytes!
region gfx, align=16

// dev_open_path(rdi=GpuDevice* dev, rsi=path_cstr_or_null) -> rax=GPU_OK / -err
dev_open_path:
    frame save rbx, align 16
        test rdi, rdi
        jz .bad
        mov rbx, rdi
        test rsi, rsi
        jz .auto
        call amdgpu.amdgpu_open_path
        jmp .chk
    .auto:
        call amdgpu.amdgpu_open_auto
    .chk:
        test rax, rax
        jnz .done
        mov dword [rbx + GpuDevice.info + gt.GpuDeviceInfo.backend_id], gt.GPU_BACKEND_AMD_DRM
        mov dword [rbx + GpuDevice.info + gt.GpuDeviceInfo.vendor_id], 0x1002
        mov eax, [rbx + GpuDevice.rt + amdgpu.AmdgpuDevice.device_id]
        mov [rbx + GpuDevice.info + gt.GpuDeviceInfo.device_id], eax
        mov dword [rbx + GpuDevice.info + gt.GpuDeviceInfo.flags], 0
        mov rax, [rbx + GpuDevice.rt + amdgpu.AmdgpuDevice.vram_bytes]
        mov [rbx + GpuDevice.info + gt.GpuDeviceInfo.vram_bytes], rax
        mov eax, [rbx + GpuDevice.rt + amdgpu.AmdgpuDevice.gpu_freq_khz]
        imul rax, rax, 1000
        mov [rbx + GpuDevice.info + gt.GpuDeviceInfo.clock_freq_hz], rax
        mov dword [rbx + GpuDevice.info + gt.GpuDeviceInfo.max_wg_size], 1024
        mov dword [rbx + GpuDevice.info + gt.GpuDeviceInfo.min_buf_align], 256
        mov dword [rbx + GpuDevice.info + gt.GpuDeviceInfo.shader_align], 256
        mov dword [rbx + GpuDevice.info + gt.GpuDeviceInfo._pad0], 0
        mov dword [rbx + GpuDevice.open_flags], 1
        xor eax, eax
        jmp .done
    .bad:
        mov rax, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// submit_queue(rdi=GpuDevice*, rsi=GpuCmdBuf*, edx=queue_id(0=GFX,1=COMPUTE), ecx=shared_bo_handle_or_0, r8=GpuFence*) -> rax=GPU_OK/-err
submit_queue:
    frame save rbx, r12, r13, r14, locals(seq: u64), align 16
        test rdi, rdi
        jz .bad
        test rsi, rsi
        jz .bad
        test r8, r8
        jz .bad
        mov eax, [rsi + gt.GpuCmdBuf.err]
        test eax, eax
        jnz .sticky
        mov rax, [rsi + gt.GpuCmdBuf.cursor_bytes]
        test rax, rax
        jz .bad

        mov rbx, r8                 // out_fence
        mov r12, rsi                // cb
        xor r13d, r13d              // AMDGPU_HW_IP_GFX == 0
        cmp edx, gt.GPU_QUEUE_COMPUTE
        jne .q_ok
        mov r13d, drm.AMDGPU_HW_IP_COMPUTE
    .q_ok:
        mov r14d, ecx               // shared_bo_handle_or_0
        test r14d, r14d
        jnz .with_bo

        mov esi, r13d
        xor edx, edx
        mov rcx, [r12 + gt.GpuCmdBuf.ib_gpu_va]
        mov r8, [r12 + gt.GpuCmdBuf.cursor_bytes]
        lea r9, [rsp + frame.seq]
        call amdgpu.amdgpu_submit_ib
        jmp .after_sub
    .with_bo:
        mov esi, r13d
        mov rdx, [r12 + gt.GpuCmdBuf.ib_gpu_va]
        mov rcx, [r12 + gt.GpuCmdBuf.cursor_bytes]
        mov r8d, r14d
        lea r9, [rsp + frame.seq]
        call amdgpu.amdgpu_submit_ib_bo
    .after_sub:
        test rax, rax
        jnz .done
        mov rax, [rsp + frame.seq]
        mov [rbx + gt.GpuFence.value], rax
        mov qword [rbx + gt.GpuFence.fence_cpu_va], 0
        mov [rbx + gt.GpuFence.sync_obj], r13d
        mov dword [rbx + gt.GpuFence.backend_tag], gt.GPU_BACKEND_AMD_DRM
        xor eax, eax
        jmp .done
    .sticky:
        movsxd rax, eax
        jmp .done
    .bad:
        mov rax, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// wait_fence(rdi=GpuDevice*, rsi=GpuFence*, rdx=timeout_ns) -> rax=GPU_OK / GPU_ERR_TIMEOUT / -err
wait_fence:
    test rdi, rdi
    jz .bad
    test rsi, rsi
    jz .bad
    mov rcx, [rsi + gt.GpuFence.value]
    mov esi, [rsi + gt.GpuFence.sync_obj]
    mov r8, rdx
    test r8, r8
    jz .go
    mov r8, drm.AMDGPU_TIMEOUT_INFINITE
.go:
    xor edx, edx
    jmp amdgpu.amdgpu_wait_cs
.bad:
    mov rax, gt.GPU_ERR_INVALID
    ret

// poll_fence(rdi=GpuDevice*, rsi=GpuFence*) -> rax=GPU_OK / GPU_ERR_TIMEOUT / -err
poll_fence:
    test rdi, rdi
    jz .bad
    test rsi, rsi
    jz .bad
    mov rcx, [rsi + gt.GpuFence.value]
    mov esi, [rsi + gt.GpuFence.sync_obj]
    xor edx, edx
    jmp amdgpu.amdgpu_poll_cs
.bad:
    mov rax, gt.GPU_ERR_INVALID
    ret

end
end
