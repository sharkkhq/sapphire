// std/gpu/swapchain.asm — Layer 2: Zero-Copy N-Slot Async GPU Swapchain (DMA-BUF Wayland + X11/SHM Fallback)
// Dependencies: Layer 0 (abi/linux, abi/drm, gpu/types), Layer 1 (mem, gfx/font5x7),
//               Layer 2 (os/linux, os/linux_window, gpu/backend).
// 100% caller-owned GpuSwapchain struct, zero hidden heap allocations, 0 bytes emitted on import.
// Encapsulates exportable BO allocation, PRIME DMA-BUF export, resize drain/rebind, 32px chrome
// painting, per-slot async fence acquire, and zero-copy Wayland / X11-SHM presentation.
// All routines are 100% contract-verified by kyogre advise --contracts.

if_arch x86_64
bits 64

import "../abi/linux.asm" as sys
import "../abi/drm.asm" as drm
import "../mem.asm" as mem
import "../os/linux.asm" as linux
import "../os/linux_window.asm" as lwin
import "../gfx/font5x7.asm" as f57
import "types.asm" as gt
import "backend.asm" as gpu

SWAP_MAX_SLOTS = 4
SWAP_PITCH_PX  = gpu.TEX_PITCH_ALIGN >> 2

// Caller-owned N-slot zero-copy Mailbox swapchain state (400 bytes)
struct GpuSwapchain
    num_slots:    u32                               // +0   1..4 (3+ recommended for zero-wait Mailbox!)
    use_dmabuf:   u32                               // +4   1=Wayland zero-copy DMA-BUF, 0=SHM/X11
    win_w:        u32                               // +8   visible window width
    win_h:        u32                               // +12  visible window height
    gpu_w:        u32                               // +16  64px-aligned GPU pitch width (256B stride)
    gpu_h:        u32                               // +20  render viewport height (win_h - chrome_h)
    chrome_h:     u32                               // +24  top chrome bar height (0 or 32/64)
    cb_yoff:      u32                               // +28  byte offset to row chrome_h (= chrome_h * gpu_w * 4)
    cur_slot:     u32                               // +32  next ring slot index (0..num_slots-1)
    _pad0:        u32                               // +36
    max_fb_bytes: u64                               // +40  max bytes per framebuffer BO
    x11_fb:       u64                               // +48  packed X11/SHM staging buffer (0 if DMA-BUF)
    win_ptr:      u64                               // +56  cached LinuxWindow* for wl_buffer.release tracking
    fb_slab:      gt.GpuSlab[SWAP_MAX_SLOTS]        // +64..255  (192 B)
    fence:        gt.GpuFence[SWAP_MAX_SLOTS]       // +256..351 (96 B)
    dmabuf_fd:    i32[SWAP_MAX_SLOTS]               // +352..367 (16 B)
    wl_buf_id:    u32[SWAP_MAX_SLOTS]               // +368..383 (16 B)
    in_flight:    u32[SWAP_MAX_SLOTS]               // +384..399 (16 B)
end
assert GpuSwapchain.SIZE == 400
assert GpuSwapchain.fb_slab == 64
assert GpuSwapchain.fence == 256
assert GpuSwapchain.dmabuf_fd == 352
assert GpuSwapchain.wl_buf_id == 368
assert GpuSwapchain.in_flight == 384

// ============================================================================
// Machine-Checkable Contracts (x86-64 SysV AMD64)
// ============================================================================

contract swap_init
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 256
    stack_net 0
end

contract swap_drain
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 144
    stack_net 0
end

contract swap_rebind
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 368
    stack_net 0
end

contract swap_acquire
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 640
    stack_net 0
end

contract swap_submit_present
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 384
    stack_net 0
end

contract swap_submit_present_q
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 384
    stack_net 0
end

contract swap_destroy
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 320
    stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// swap_init(rdi=GpuSwapchain*, rsi=GpuDevice*, rdx=LinuxWindow*, ecx=num_slots(1..3), r8=max_fb_bytes, r9d=chrome_h) -> rax=GPU_OK/-err
swap_init:
    frame save rbx, r12, r13, r14, r15, align 16
        test rdi, rdi
        jz .bad
        test rsi, rsi
        jz .bad
        test rdx, rdx
        jz .bad
        cmp ecx, 1
        jb .bad
        cmp ecx, SWAP_MAX_SLOTS
        ja .bad

        mov rbx, rdi                // sw
        mov r12, rsi                // dev
        mov r13, rdx                // win
        mov r14d, ecx               // num_slots
        mov r15, r8                 // max_fb_bytes

        push r9
        mov rdi, rbx
        mov esi, GpuSwapchain.SIZE
        call mem.zero
        pop r9

        mov [rbx + GpuSwapchain.num_slots], r14d
        mov [rbx + GpuSwapchain.max_fb_bytes], r15
        mov [rbx + GpuSwapchain.chrome_h], r9d
        mov [rbx + GpuSwapchain.win_ptr], r13
        mov dword [rbx + GpuSwapchain.dmabuf_fd + 0], -1
        mov dword [rbx + GpuSwapchain.dmabuf_fd + 4], -1
        mov dword [rbx + GpuSwapchain.dmabuf_fd + 8], -1
        mov dword [rbx + GpuSwapchain.dmabuf_fd + 12], -1

        // Probe Wayland zwp_linux_dmabuf_v1 support
        mov rdi, r13
        call lwin.win_has_dmabuf
        mov [rbx + GpuSwapchain.use_dmabuf], eax

        // Allocate N exportable framebuffer BO slabs
        xor ecx, ecx
    .alloc_lp:
        cmp ecx, r14d
        jae .try_export
        push rcx
        imul eax, ecx, gt.GpuSlab.SIZE
        lea rcx, [rbx + GpuSwapchain.fb_slab]
        add rcx, rax
        mov rdi, r12
        mov rsi, r15
        mov edx, gt.GPU_MEM_HOST_VISIBLE | gt.GPU_MEM_HOST_COHERENT | gt.GPU_MEM_STORAGE_BUF | gt.GPU_MEM_EXPORTABLE
        call gpu.slab_alloc
        pop rcx
        test rax, rax
        jnz .fail_io
        add ecx, 1
        jmp .alloc_lp

    .try_export:
        cmp dword [rbx + GpuSwapchain.use_dmabuf], 0
        je .alloc_x11_fb
        xor ecx, ecx
    .exp_lp:
        cmp ecx, r14d
        jae .ok
        push rcx
        imul eax, ecx, gt.GpuSlab.SIZE
        lea rsi, [rbx + GpuSwapchain.fb_slab]
        add rsi, rax
        mov rdi, r12
        call gpu.slab_export_dmabuf
        pop rcx
        test rax, rax
        js .dmabuf_fb
        mov [rbx + GpuSwapchain.dmabuf_fd + rcx * 4], eax
        add ecx, 1
        jmp .exp_lp

    .dmabuf_fb:
        mov dword [rbx + GpuSwapchain.use_dmabuf], 0
    .alloc_x11_fb:
        mov rdi, r15
        mov esi, sys.PROT_READ | sys.PROT_WRITE
        call linux.mmap_anon
        cmp rax, -4095
        jae .fail_io
        mov [rbx + GpuSwapchain.x11_fb], rax
    .ok:
        xor eax, eax
        jmp .done
    .fail_io:
        mov rax, gt.GPU_ERR_IO
        jmp .done
    .bad:
        mov rax, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// swap_drain(rdi=GpuSwapchain*, rsi=GpuDevice*) -> rax=GPU_OK/-err
swap_drain:
    frame save rbx, r12, r13, align 16
        test rdi, rdi
        jz .bad
        test rsi, rsi
        jz .bad
        mov rbx, rdi
        mov r12, rsi
        xor r13d, r13d
    .lp:
        cmp r13d, [rbx + GpuSwapchain.num_slots]
        jae .ok
        cmp dword [rbx + GpuSwapchain.in_flight + r13 * 4], 0
        je .nx
        imul eax, r13d, gt.GpuFence.SIZE
        lea rsi, [rbx + GpuSwapchain.fence]
        add rsi, rax
        mov rdi, r12
        mov rdx, drm.AMDGPU_TIMEOUT_INFINITE
        call gpu.wait_fence
        mov dword [rbx + GpuSwapchain.in_flight + r13 * 4], 0
    .nx:
        add r13d, 1
        jmp .lp
    .ok:
        xor eax, eax
        jmp .done
    .bad:
        mov rax, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// swap_rebind(rdi=GpuSwapchain*, rsi=GpuDevice*, rdx=LinuxWindow*, ecx=win_w, r8d=win_h, r9=title_cstr_or_null) -> rax=GPU_OK/-err
// Drains in-flight slots, updates 64px-aligned gpu_w (256B linear pitch), paints 32px chrome if chrome_h==32,
// and recreates zero-copy Wayland DMA-BUF wl_buffers.
swap_rebind:
    frame save rbx, r12, r13, r14, r15, locals(title: ptr), align 16
        test rdi, rdi
        jz .bad
        test rsi, rsi
        jz .bad
        test rdx, rdx
        jz .bad
        mov rbx, rdi                // sw
        mov r12, rsi                // dev
        mov r13, rdx                // win
        mov [rsp + frame.title], r9

        mov [rbx + GpuSwapchain.win_w], ecx
        mov [rbx + GpuSwapchain.win_h], r8d
        // gpu_w = align_up(win_w, SWAP_PITCH_PX) for gpu.TEX_PITCH_ALIGN linear CB/DMA-BUF pitch
        lea eax, [rcx + SWAP_PITCH_PX - 1]
        and eax, -SWAP_PITCH_PX
        cmp eax, SWAP_PITCH_PX
        jae .gw_ok
        mov eax, SWAP_PITCH_PX
    .gw_ok:
        mov [rbx + GpuSwapchain.gpu_w], eax
        mov r14d, eax               // gpu_w
        mov eax, r8d
        sub eax, [rbx + GpuSwapchain.chrome_h]
        cmp eax, 16
        jae .gh_ok
        mov eax, 16
    .gh_ok:
        mov [rbx + GpuSwapchain.gpu_h], eax
        // cb_yoff = chrome_h * gpu_w * 4
        mov eax, [rbx + GpuSwapchain.chrome_h]
        mul r14d
        shl eax, 2
        mov [rbx + GpuSwapchain.cb_yoff], eax

        // Drain GPU before touching chrome or wl_buffers
        mov rdi, rbx
        mov rsi, r12
        call swap_drain

        xor r15d, r15d              // slot = 0..num_slots-1
    .slot_lp:
        cmp r15d, [rbx + GpuSwapchain.num_slots]
        jae .ok

        // Paint standard 32px chrome titlebar once per resize if chrome_h == 32
        cmp dword [rbx + GpuSwapchain.chrome_h], 32
        jne .chk_wl
        imul eax, r15d, gt.GpuSlab.SIZE
        lea rdi, [rbx + GpuSwapchain.fb_slab]
        mov rdi, [rdi + rax + gt.GpuSlab.cpu_va]
        mov esi, r14d
        mov edx, [rbx + GpuSwapchain.win_w]
        mov rcx, [rsp + frame.title]
        call f57.font5x7_draw_titlebar
        sfence

    .chk_wl:
        cmp dword [rbx + GpuSwapchain.use_dmabuf], 0
        je .slot_nx
        mov esi, [rbx + GpuSwapchain.wl_buf_id + r15 * 4]
        test esi, esi
        jz .mk_wl
        mov rdi, r13
        call lwin.win_destroy_buffer
        mov dword [rbx + GpuSwapchain.wl_buf_id + r15 * 4], 0
    .mk_wl:
        mov rdi, r13
        mov esi, [rbx + GpuSwapchain.dmabuf_fd + r15 * 4]
        mov edx, [rbx + GpuSwapchain.win_w]
        mov ecx, [rbx + GpuSwapchain.win_h]
        mov r8d, r14d
        shl r8d, 2
        mov r9d, drm.DRM_FORMAT_XRGB8888
        call lwin.win_create_dmabuf_buffer
        test eax, eax
        jz .fail_io
        mov [rbx + GpuSwapchain.wl_buf_id + r15 * 4], eax
        mov rdi, r13
        mov esi, r15d
        mov edx, eax
        call lwin.win_track_buffer
    .slot_nx:
        add r15d, 1
        jmp .slot_lp
    .ok:
        xor eax, eax
        jmp .done
    .fail_io:
        mov rax, gt.GPU_ERR_IO
        jmp .done
    .bad:
        mov rax, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// swap_acquire(rdi=GpuSwapchain*, rsi=GpuDevice*) -> rax=slot_idx (0..num_slots-1) or -err
// True Zero-Wait Mailbox Acquire:
//   1. Non-blocking drain of Wayland wl_buffer.release events.
//   2. Pass 1 (0 ns wait): pick first compositor-free slot whose GPU fence is ALREADY signaled (or idle).
//   3. Pass 2 (minimal wait): pick first compositor-free slot and wait only on its GPU fence.
//   4. Pass 3 (compositor holds all slots): wake immediately on wl_buffer.release (<=16 ms safety cap).
swap_acquire:
    frame save rbx, r12, r13, r14, r15, align 16
        test rdi, rdi
        jz .bad
        test rsi, rsi
        jz .bad
        mov rbx, rdi                // sw
        mov r12, rsi                // dev
        xor r15d, r15d              // wait_iters = 0 (0=pre-pump fast path, 1=post-0ms-pump, 2..17=1ms polls)

    .pass1:
        // Pass 1 (FAST PATH — 0 Wayland syscalls!): instant 0-wait scan for a slot free on BOTH compositor AND GPU
        xor r14d, r14d              // k = 0..num_slots-1
    .p1_lp:
        cmp r14d, [rbx + GpuSwapchain.num_slots]
        jae .p1_miss
        mov r13d, [rbx + GpuSwapchain.cur_slot]
        add r13d, r14d
        cmp r13d, [rbx + GpuSwapchain.num_slots]
        jb .p1_idx
        sub r13d, [rbx + GpuSwapchain.num_slots]
    .p1_idx:
        cmp dword [rbx + GpuSwapchain.use_dmabuf], 0
        je .p1_gpu
        mov rdi, [rbx + GpuSwapchain.win_ptr]
        mov esi, r13d
        call lwin.win_buffer_busy
        test eax, eax
        jnz .p1_nx
    .p1_gpu:
        cmp dword [rbx + GpuSwapchain.in_flight + r13 * 4], 0
        je .ready                   // idle on GPU & compositor -> 0 ns, 0 syscalls acquire!
        imul eax, r13d, gt.GpuFence.SIZE
        lea rsi, [rbx + GpuSwapchain.fence]
        add rsi, rax
        mov rdi, r12
        xor edx, edx                // timeout = 0 ns (non-blocking poll!)
        call gpu.wait_fence
        test rax, rax
        jnz .p1_nx
        mov dword [rbx + GpuSwapchain.in_flight + r13 * 4], 0
        jmp .ready                  // GPU already signaled -> 0 ns acquire!
    .p1_nx:
        add r14d, 1
        jmp .p1_lp

    .p1_miss:
        // If we haven't drained newly arrived wl_buffer.release events yet, do one 0ms non-blocking pump and retry Pass 1!
        test r15d, r15d
        jnz .pass2
        add r15d, 1
        cmp dword [rbx + GpuSwapchain.use_dmabuf], 0
        je .pass2
        mov rdi, [rbx + GpuSwapchain.win_ptr]
        xor esi, esi                // timeout_ms = 0 (non-blocking)
        call lwin.win_pump_events
        jmp .pass1

    .pass2:
        // Pass 2: pick first compositor-free slot and wait only on its GPU fence
        xor r14d, r14d
    .p2_lp:
        cmp r14d, [rbx + GpuSwapchain.num_slots]
        jae .pass3
        mov r13d, [rbx + GpuSwapchain.cur_slot]
        add r13d, r14d
        cmp r13d, [rbx + GpuSwapchain.num_slots]
        jb .p2_idx
        sub r13d, [rbx + GpuSwapchain.num_slots]
    .p2_idx:
        cmp dword [rbx + GpuSwapchain.use_dmabuf], 0
        je .p2_wait
        mov rdi, [rbx + GpuSwapchain.win_ptr]
        mov esi, r13d
        call lwin.win_buffer_busy
        test eax, eax
        jnz .p2_nx
    .p2_wait:
        cmp dword [rbx + GpuSwapchain.in_flight + r13 * 4], 0
        je .ready
        imul eax, r13d, gt.GpuFence.SIZE
        lea rsi, [rbx + GpuSwapchain.fence]
        add rsi, rax
        mov rdi, r12
        mov rdx, drm.AMDGPU_TIMEOUT_INFINITE
        call gpu.wait_fence
        test rax, rax
        jnz .done
        mov dword [rbx + GpuSwapchain.in_flight + r13 * 4], 0
        jmp .ready
    .p2_nx:
        add r14d, 1
        jmp .p2_lp

    .pass3:
        // Pass 3: all slots currently owned by compositor — wake immediately on wl_buffer.release (<=16 ms cap)
        cmp r15d, 16
        jae .fallback
        add r15d, 1
        mov rdi, [rbx + GpuSwapchain.win_ptr]
        mov esi, 1                  // wake immediately on socket readable (max 1 ms)
        call lwin.win_pump_events
        jmp .pass1

    .fallback:
        // Safety cap (e.g. minimized surface not releasing): wait on cur_slot GPU fence so input stays alive
        mov r13d, [rbx + GpuSwapchain.cur_slot]
        cmp dword [rbx + GpuSwapchain.in_flight + r13 * 4], 0
        je .ready
        imul eax, r13d, gt.GpuFence.SIZE
        lea rsi, [rbx + GpuSwapchain.fence]
        add rsi, rax
        mov rdi, r12
        mov rdx, drm.AMDGPU_TIMEOUT_INFINITE
        call gpu.wait_fence
        test rax, rax
        jnz .done
        mov dword [rbx + GpuSwapchain.in_flight + r13 * 4], 0

    .ready:
        mov eax, r13d
        jmp .done
    .bad:
        mov rax, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// swap_submit_present(rdi=GpuSwapchain*, rsi=GpuDevice*, rdx=LinuxWindow*, rcx=GpuCmdBuf*, r8d=slot) -> rax=GPU_OK/-err
// Submits cb on GPU_QUEUE_GFX with shared DMA-BUF BO handle, presents zero-copy (or X11/SHM fallback).
swap_submit_present:
    xor r9d, r9d                // GPU_QUEUE_GFX == 0
// swap_submit_present_q(rdi=GpuSwapchain*, rsi=GpuDevice*, rdx=LinuxWindow*, rcx=GpuCmdBuf*, r8d=slot, r9d=queue_type) -> rax=GPU_OK/-err
swap_submit_present_q:
    frame save rbx, r12, r13, r14, r15, align 16
        test rdi, rdi
        jz .bad
        test rsi, rsi
        jz .bad
        test rdx, rdx
        jz .bad
        test rcx, rcx
        jz .bad
        mov rbx, rdi                // sw
        mov r12, rsi                // dev
        mov r13, rdx                // win
        mov r14d, r8d               // slot

        // Submit on requested queue (GPU_QUEUE_GFX or GPU_QUEUE_COMPUTE) with fb_slab[slot].handle
        mov edx, r9d                // queue_type
        mov rsi, rcx                // cb
        imul eax, r14d, gt.GpuSlab.SIZE
        lea r9, [rbx + GpuSwapchain.fb_slab]
        mov ecx, [r9 + rax + gt.GpuSlab.handle]
        imul eax, r14d, gt.GpuFence.SIZE
        lea r8, [rbx + GpuSwapchain.fence]
        add r8, rax
        mov rdi, r12
        call gpu.submit_queue
        test rax, rax
        jnz .done
        mov dword [rbx + GpuSwapchain.in_flight + r14 * 4], 1

        cmp dword [rbx + GpuSwapchain.use_dmabuf], 0
        je .x11_present

        // Zero-copy Wayland DMA-BUF present
        mov rdi, r13
        mov esi, [rbx + GpuSwapchain.wl_buf_id + r14 * 4]
        call lwin.win_present_buffer
        test rax, rax
        jnz .fail_io
        jmp .advance

    .x11_present:
        // Wait for slot completion, pack rows into x11_fb, and present
        imul eax, r14d, gt.GpuFence.SIZE
        lea rsi, [rbx + GpuSwapchain.fence]
        add rsi, rax
        mov rdi, r12
        mov rdx, drm.AMDGPU_TIMEOUT_INFINITE
        call gpu.wait_fence
        test rax, rax
        jnz .done
        mov dword [rbx + GpuSwapchain.in_flight + r14 * 4], 0

        imul eax, r14d, gt.GpuSlab.SIZE
        lea r9, [rbx + GpuSwapchain.fb_slab]
        mov r12, [r9 + rax + gt.GpuSlab.cpu_va]
        mov r15, [rbx + GpuSwapchain.x11_fb]
        xor ecx, ecx
    .cp_lp:
        cmp ecx, [rbx + GpuSwapchain.win_h]
        jae .send_x11
        push rcx
        mov rdi, r15
        mov rsi, r12
        mov edx, [rbx + GpuSwapchain.win_w]
        shl edx, 2
        call mem.copy
        pop rcx
        mov eax, [rbx + GpuSwapchain.gpu_w]
        shl eax, 2
        add r12, rax
        mov eax, [rbx + GpuSwapchain.win_w]
        shl eax, 2
        add r15, rax
        add ecx, 1
        jmp .cp_lp
    .send_x11:
        mov rdi, r13
        mov rsi, [rbx + GpuSwapchain.x11_fb]
        call lwin.win_present_xrgb32
        test rax, rax
        jnz .fail_io

    .advance:
        lea eax, [r14 + 1]
        cmp eax, [rbx + GpuSwapchain.num_slots]
        jb .st_slot
        xor eax, eax
    .st_slot:
        mov [rbx + GpuSwapchain.cur_slot], eax
        xor eax, eax
        jmp .done
    .fail_io:
        mov rax, gt.GPU_ERR_IO
        jmp .done
    .bad:
        mov rax, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// swap_destroy(rdi=GpuSwapchain*, rsi=GpuDevice*, rdx=LinuxWindow*)
swap_destroy:
    frame save rbx, r12, r13, r14, align 16
        test rdi, rdi
        jz .done
        mov rbx, rdi
        mov r12, rsi
        mov r13, rdx

        test r12, r12
        jz .free_x11
        mov rdi, rbx
        mov rsi, r12
        call swap_drain

        xor r14d, r14d
    .lp:
        cmp r14d, [rbx + GpuSwapchain.num_slots]
        jae .free_x11
        test r13, r13
        jz .cls_fd
        mov esi, [rbx + GpuSwapchain.wl_buf_id + r14 * 4]
        test esi, esi
        jz .cls_fd
        mov rdi, r13
        call lwin.win_destroy_buffer
        mov dword [rbx + GpuSwapchain.wl_buf_id + r14 * 4], 0
    .cls_fd:
        mov edi, [rbx + GpuSwapchain.dmabuf_fd + r14 * 4]
        cmp edi, 0
        jl .free_bo
        call linux.close
        mov dword [rbx + GpuSwapchain.dmabuf_fd + r14 * 4], -1
    .free_bo:
        imul eax, r14d, gt.GpuSlab.SIZE
        lea rsi, [rbx + GpuSwapchain.fb_slab]
        add rsi, rax
        cmp qword [rsi + gt.GpuSlab.size], 0
        je .nx
        mov rdi, r12
        call gpu.slab_free
    .nx:
        add r14d, 1
        jmp .lp

    .free_x11:
        mov rdi, [rbx + GpuSwapchain.x11_fb]
        test rdi, rdi
        jz .done
        mov rsi, [rbx + GpuSwapchain.max_fb_bytes]
        call linux.munmap
        mov qword [rbx + GpuSwapchain.x11_fb], 0
    .done:
    end
    ret

end
end
