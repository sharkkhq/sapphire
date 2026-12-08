// tools/defogger/capture/gpu/msm.asm — Layer 2: Qualcomm Adreno (Linux freedreno MSM DRM) capture decoder
// Ground truth: Linux kernel uAPI <drm/msm_drm.h> (/usr/include/drm/msm_drm.h, Linux 6.x),
// cross-checked against std/abi/drm.asm (0 mismatches).
//
// Tracked ioctls:
//   DRM_IOCTL_MSM_GET_PARAM         (0xc0186440) — GPU_ID, CHIP_ID, TIMESTAMP (19.2 MHz XO clock cal)
//   DRM_IOCTL_MSM_SUBMITQUEUE_NEW   (0xc00c644a) — submitqueue entity -> ctx table + EVT_ENTITY
//   DRM_IOCTL_MSM_SUBMITQUEUE_CLOSE (0x4004644b) — submitqueue teardown
//   DRM_IOCTL_MSM_GEM_NEW           (0xc0106442) — GEM BO creation
//   DRM_IOCTL_MSM_GEM_INFO          (0xc0186443) — GET_OFFSET (mmap off), GET_IOVA / SET_IOVA (VA map)
//   DRM_IOCTL_MSM_GEM_SUBMIT        (0xc0486446) — cmds, bos, fences, in/out syncobjs, IB capture & EOP TS scan
//   DRM_IOCTL_MSM_WAIT_FENCE        (0x40206447) — fence completion + EOP TS readback + EVT_SYNC
//   DRM_IOCTL_GEM_CLOSE             (0x40086409) — BO close
//   DRM_IOCTL_SYNCOBJ_WAIT          (0xc02864c3) — DRM syncobj wait -> EVT_SYNC
//
// Also exports shared vendor helpers:
//   gpu_vendor_read_mem             — unified live (process_vm_readv + PTRACE_PEEKDATA) / offline (GpuOfflineMemCtx) reader
//   gpu_vendor_read_gpu_va          — VA -> BO snapshot (offline) or tracee CPU mapping (live) reader
//   adreno_scan_ib_for_eop_ts       — Adreno A7xx PM4 Type-4/7 scanner for CP_EVENT_WRITE7(EV_WRITE_ALWAYSON)
//
// Zero global mutable state, 0 bytes emitted on import.

if_arch x86
    bits 64
end

import "std/abi/drm.asm" as drm
import "defogger/target/linux/abi/ptrace_x64.asm" as pt
import "defogger/platform/linux/sys.asm" as psys
import "defogger/target/linux/drm_abi.asm" as dabi
import "defogger/api/event.asm" as ev
import "defogger/capture/gpu/state.asm" as gst
import "defogger/capture/gpu/ktr_emit.asm" as gktr

// ---- Additional MSM uAPI constants/structs (<drm/msm_drm.h>) ----
MSM_PIPE_ID_MASK             = 0xffff
MSM_SUBMIT_CMD_CTX_RESTORE   = 0x0003
MSM_SUBMIT_NO_IMPLICIT       = 0x80000000
MSM_SUBMIT_FENCE_FD_IN       = 0x40000000
MSM_SUBMIT_FENCE_FD_OUT      = 0x20000000
MSM_SUBMIT_SYNCOBJ_IN        = 0x08000000
MSM_SUBMIT_SYNCOBJ_OUT       = 0x04000000
MSM_SUBMIT_FENCE_SN_IN       = 0x02000000

// Standard Qualcomm Adreno CP_ALWAYS_ON_COUNTER frequency (19.2 MHz XO clock = 19200 kHz)
MSM_DEFAULT_XO_FREQ_KHZ      = 19200

// Adreno A7xx CP_EVENT_WRITE7 constants (std/gpu/adreno/pm4_regs.asm)
ADRENO_CP_EVENT_WRITE7        = 0x46
ADRENO_EW7_WRITE_ENABLED      = 0x08000000
ADRENO_EW7_WRITE_DST_MASK     = 0x01000000
ADRENO_EW7_WRITE_SRC_MASK     = 0x00700000
ADRENO_EW7_WRITE_SRC_TS_SUM   = 0x00200000  // EV_WRITE_TIMESTAMP_SUM (2) << 20
ADRENO_EW7_WRITE_SRC_ALWAYSON = 0x00300000  // EV_WRITE_ALWAYSON (3) << 20

// struct drm_msm_syncobj (<drm/msm_drm.h>, 16 bytes)
struct DrmMsmSyncobj
    handle: u32
    flags:  u32
    point:  u64
end
assert DrmMsmSyncobj.SIZE == 16

// Compile-time ground-truth verification of MSM ioctl numbers & sizes against <drm/msm_drm.h>
assert drm.DRM_IOCTL_MSM_GET_PARAM         == 0xc0186440
assert drm.DRM_IOCTL_MSM_GEM_NEW           == 0xc0106442
assert drm.DRM_IOCTL_MSM_GEM_INFO          == 0xc0186443
assert drm.DRM_IOCTL_MSM_GEM_SUBMIT        == 0xc0486446
assert drm.DRM_IOCTL_MSM_WAIT_FENCE        == 0x40206447
assert drm.DRM_IOCTL_MSM_SUBMITQUEUE_NEW   == 0xc00c644a
assert drm.DRM_IOCTL_MSM_SUBMITQUEUE_CLOSE == 0x4004644b
assert drm.DrmMsmGemSubmit.SIZE            == 72
assert drm.DrmMsmGemSubmitBo.SIZE          == 16
assert drm.DrmMsmGemSubmitCmd.SIZE         == 32
assert drm.DrmMsmWaitFence.SIZE            == 32

MSM_MAX_SUBMIT_BOS  = 64
MSM_MAX_SUBMIT_CMDS = 32
MSM_IB_CAP_MAX      = 65536

// ============================================================================
// Machine-Checkable Contracts (x86-64 SysV AMD64)
// ============================================================================
if_arch x86_64
    contract gpu_vendor_read_mem
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 112
        stack_net 0
    end
    contract gpu_vendor_read_gpu_va
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 176
        stack_net 0
    end
    contract adreno_scan_ib_for_eop_ts
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, r8, r9, r10, flags
        stack_max 0
        stack_net 0
    end
    contract msm_on_ioctl_enter
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 5248
        stack_net 0
    end
    contract msm_on_ioctl_exit
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 5120
        stack_net 0
    end
end

region text, align=16
if_arch x86_64
    // gpu_vendor_read_mem(rdi=GpuTidState*, rsi=remote_addr, rdx=local_buf, rcx=len) -> rax=bytes_read or <0
    // Unified memory reader:
    //   - tid == 0 (offline replay): reads from GpuOfflineMemCtx* in tid_slot.arg4 (enter/exit struct + sub-buffers)
    //   - tid > 0  (live ptrace):    reads via process_vm_readv with PTRACE_PEEKDATA fallback
    gpu_vendor_read_mem:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 48                 // [rsp+0..15]=liov, [rsp+16..31]=riov, [rsp+32..39]=peek_word
        mov r12, rdi                // tid_slot
        mov r13, rsi                // remote_addr
        mov r14, rdx                // local_buf
        mov r15, rcx                // len
        test r15, r15
        jz .vrm_zero

        mov eax, dword [r12 + gst.GpuTidState.tid]
        test eax, eax
        jnz .vrm_live

        // ---- Offline mode: read from GpuOfflineMemCtx* at tid_slot.arg4 ----
        mov rbx, qword [r12 + gst.GpuTidState.arg4]
        test rbx, rbx
        jz .vrm_err

        // 1. Check main ioctl arg struct [arg_va .. arg_va + struct_len)
        mov r8, qword [rbx + dabi.GpuOfflineMemCtx.arg_va]
        cmp dword [rbx + dabi.GpuOfflineMemCtx.is_exit], 0
        jne .vrm_off_exit
        mov r9, qword [rbx + dabi.GpuOfflineMemCtx.enter_ptr]
        mov r10, qword [rbx + dabi.GpuOfflineMemCtx.enter_len]
        jmp .vrm_off_chk_main
    .vrm_off_exit:
        mov r9, qword [rbx + dabi.GpuOfflineMemCtx.exit_ptr]
        mov r10, qword [rbx + dabi.GpuOfflineMemCtx.exit_len]
    .vrm_off_chk_main:
        test r9, r9
        jz .vrm_off_aux
        cmp r13, r8
        jb .vrm_off_aux
        mov rax, r13
        sub rax, r8                 // off
        cmp rax, r10
        jae .vrm_off_aux
        sub r10, rax                // avail
        cmp r15, r10
        jbe .vrm_off_cp
        mov r15, r10
    .vrm_off_cp:
        add r9, rax                 // src = struct_ptr + off
        xor ecx, ecx
    .vrm_off_cplp:
        cmp rcx, r15
        jae .vrm_off_ok
        mov dl, byte [r9 + rcx]
        mov byte [r14 + rcx], dl
        inc rcx
        jmp .vrm_off_cplp
    .vrm_off_ok:
        mov rax, r15
        jmp .vrm_done

    .vrm_off_aux:
        // 2. Scan trailing GpuRawSubBuf entries in [aux_ptr .. aux_ptr + aux_len)
        mov r8, qword [rbx + dabi.GpuOfflineMemCtx.aux_ptr]
        mov r9, qword [rbx + dabi.GpuOfflineMemCtx.aux_len]
        test r8, r8
        jz .vrm_err
    .vrm_aux_lp:
        cmp r9, dabi.GpuRawSubBuf.SIZE
        jb .vrm_err
        mov r10, qword [r8 + dabi.GpuRawSubBuf.remote_va]
        mov r11d, dword [r8 + dabi.GpuRawSubBuf.byte_len]
        lea rax, [r11 + dabi.GpuRawSubBuf.SIZE]
        cmp rax, r9
        ja .vrm_err                 // truncated sub-buffer header/body
        cmp r13, r10
        jb .vrm_aux_nx
        mov rcx, r13
        sub rcx, r10                // off inside sub-buffer
        cmp rcx, r11
        jae .vrm_aux_nx
        sub r11, rcx                // avail
        cmp r15, r11
        jbe .vrm_aux_cp
        mov r15, r11
    .vrm_aux_cp:
        lea r10, [r8 + dabi.GpuRawSubBuf.SIZE]
        add r10, rcx                // src
        xor ecx, ecx
    .vrm_aux_cplp:
        cmp rcx, r15
        jae .vrm_off_ok
        mov dl, byte [r10 + rcx]
        mov byte [r14 + rcx], dl
        inc rcx
        jmp .vrm_aux_cplp
    .vrm_aux_nx:
        add r8, rax
        sub r9, rax
        jmp .vrm_aux_lp

    .vrm_live:
        // ---- Live ptrace mode: process_vm_readv + PTRACE_PEEKDATA fallback ----
        mov r12d, eax               // pid/tid
        mov qword [rsp + 0], r14
        mov qword [rsp + 8], r15
        mov qword [rsp + 16], r13
        mov qword [rsp + 24], r15
        mov edi, r12d
        lea rsi, [rsp + 0]
        mov edx, 1
        lea rcx, [rsp + 16]
        mov r8d, 1
        xor r9d, r9d
        call psys.process_vm_readv
        cmp rax, r15
        je .vrm_done

        xor ebx, ebx
    .vrm_peek_lp:
        cmp rbx, r15
        jae .vrm_peek_ok
        lea rax, [r13 + rbx]
        mov r8, rax
        and r8, -8
        and eax, 7
        push rax
        mov edi, pt.PTRACE_PEEKDATA
        mov esi, r12d
        mov rdx, r8
        lea rcx, [rsp + 40]
        call psys.ptrace
        pop r9
        test rax, rax
        js .vrm_peek_err
        mov r8, qword [rsp + 32]
        mov ecx, 8
        sub rcx, r9
        mov rax, r15
        sub rax, rbx
        cmp rcx, rax
        jbe .vrm_cp_ok
        mov rcx, rax
    .vrm_cp_ok:
        push rcx
        mov rcx, r9
        shl ecx, 3
        shr r8, cl
        pop rcx
    .vrm_byte_lp:
        mov byte [r14 + rbx], r8b
        shr r8, 8
        inc rbx
        dec rcx
        jnz .vrm_byte_lp
        jmp .vrm_peek_lp
    .vrm_peek_ok:
        mov rax, rbx
        jmp .vrm_done
    .vrm_peek_err:
        test rbx, rbx
        jnz .vrm_peek_ok
        jmp .vrm_done

    .vrm_err:
        mov rax, -1
        jmp .vrm_done
    .vrm_zero:
        xor eax, eax
    .vrm_done:
        add rsp, 48
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // gpu_vendor_read_gpu_va(rdi=session, rsi=tid_slot, rdx=gpu_va, rcx=local_buf, r8=len) -> rax=bytes_read or -1
    // Resolves gpu_va -> VA map -> BO -> BO snapshot (offline/pre-snapped) or live tracee CPU VA.
    // Returns -1 if BO is unmapped or unavailable (never fabricates).
    gpu_vendor_read_gpu_va:
        push rbx
        push r12
        push r13
        push r14
        push r15
        mov rbx, rdi                // session
        mov r12, rsi                // tid_slot
        mov r13, rdx                // gpu_va
        mov r14, rcx                // local_buf
        mov r15, r8                 // len

        mov rdi, rbx
        mov rsi, r13
        call gst.gpu_va_lookup
        test rax, rax
        jz .vgv_unavail

        mov r9, r13
        sub r9, qword [rax + gst.GpuVaEntry.gpu_va]
        add r9, qword [rax + gst.GpuVaEntry.bo_offset]  // bo_off
        push r9
        mov esi, dword [rax + gst.GpuVaEntry.bo_handle]
        mov rdi, rbx
        call gst.gpu_bo_find
        pop r9
        test rax, rax
        jz .vgv_unavail

        // 1. Prefer captured BO snapshot in session bo_pool (offline transcripts & pre-snapped BOs)
        test dword [rax + gst.GpuBoEntry.flags], gst.GPU_BO_F_HAS_SNAP
        jz .vgv_try_live
        mov ecx, dword [rax + gst.GpuBoEntry.snap_len]
        cmp r9, rcx
        jae .vgv_unavail
        sub rcx, r9                 // avail
        cmp r15, rcx
        jbe .vgv_sn_ok
        mov r15, rcx
    .vgv_sn_ok:
        mov edx, dword [rax + gst.GpuBoEntry.snap_off]
        add rdx, qword [rbx + gst.GpuCapSession.bo_pool_ptr]
        add rdx, r9
        xor ecx, ecx
    .vgv_sn_lp:
        cmp rcx, r15
        jae .vgv_sn_done
        mov r8b, byte [rdx + rcx]
        mov byte [r14 + rcx], r8b
        inc rcx
        jmp .vgv_sn_lp
    .vgv_sn_done:
        mov rax, r15
        jmp .vgv_done

    .vgv_try_live:
        cmp dword [r12 + gst.GpuTidState.tid], 0
        je .vgv_unavail
        test dword [rax + gst.GpuBoEntry.flags], gst.GPU_BO_F_CPU_MAPPED
        jz .vgv_unavail
        test dword [rax + gst.GpuBoEntry.flags], gst.GPU_BO_F_UNAVAILABLE
        jnz .vgv_unavail
        mov rsi, qword [rax + gst.GpuBoEntry.cpu_va]
        test rsi, rsi
        jz .vgv_unavail
        mov rcx, qword [rax + gst.GpuBoEntry.cpu_len]
        cmp r9, rcx
        jae .vgv_unavail
        sub rcx, r9
        cmp r15, rcx
        jbe .vgv_lv_ok
        mov r15, rcx
    .vgv_lv_ok:
        add rsi, r9
        mov rdi, r12
        mov rdx, r14
        mov rcx, r15
        call gpu_vendor_read_mem
        jmp .vgv_done

    .vgv_unavail:
        mov rax, -1
    .vgv_done:
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // adreno_scan_ib_for_eop_ts(rdi=ib_bytes_ptr, rsi=ib_bytes_len) -> rax=gpu_va or 0
    // Scans Adreno A7xx PM4 Type-4 / Type-7 stream for CP_EVENT_WRITE7 (opcode 0x46)
    // with WRITE_ENABLED (bit 27), EV_WRITE_ALWAYSON (write_src==2), EV_DST_RAM (write_dst==0).
    adreno_scan_ib_for_eop_ts:
        xor eax, eax
        test rdi, rdi
        jz .as_done
        xor ecx, ecx                // byte offset
    .as_lp:
        lea r10, [rcx + 4]
        cmp r10, rsi
        ja .as_done
        mov edx, dword [rdi + rcx]
        mov r8d, edx
        shr r8d, 28
        cmp r8d, 4
        je .as_t4
        cmp r8d, 7
        jne .as_done
        // Type-7: cnt = hdr & 0x3fff, op = (hdr >> 16) & 0x7f
        mov r9d, edx
        and r9d, 0x3fff
        lea r10, [rcx + r9*4 + 4]
        cmp r10, rsi
        ja .as_done
        mov r8d, edx
        shr r8d, 16
        and r8d, 0x7f
        cmp r8d, ADRENO_CP_EVENT_WRITE7
        jne .as_next
        cmp r9d, 3
        jb .as_next
        // word0 at rcx+4: check WRITE_ENABLED | EV_WRITE_ALWAYSON | EV_DST_RAM
        mov r8d, dword [rdi + rcx + 4]
        test r8d, ADRENO_EW7_WRITE_ENABLED
        jz .as_next
        test r8d, ADRENO_EW7_WRITE_DST_MASK
        jnz .as_next
        and r8d, ADRENO_EW7_WRITE_SRC_MASK
        cmp r8d, ADRENO_EW7_WRITE_SRC_ALWAYSON
        je .as_ts_hit
        cmp r8d, ADRENO_EW7_WRITE_SRC_TS_SUM
        jne .as_next
    .as_ts_hit:
        mov eax, dword [rdi + rcx + 8]      // addr_lo (word1)
        mov edx, dword [rdi + rcx + 12]     // addr_hi (word2)
        shl rdx, 32
        or rax, rdx
        jmp .as_next
    .as_t4:
        // Type-4: cnt = hdr & 0x7f
        mov r9d, edx
        and r9d, 0x7f
        lea r10, [rcx + r9*4 + 4]
        cmp r10, rsi
        ja .as_done
    .as_next:
        mov rcx, r10
        jmp .as_lp
    .as_done:
        ret

    // msm_on_ioctl_enter(rdi=session, rsi=GpuTidState*, rdx=ioctl_req, rcx=arg_ptr, r8=enter_ns) -> rax=0
    msm_on_ioctl_enter:
        push rbx
        push r12
        push r13
        push r14
        push r15
        // Stack layout (176 bytes, 16-byte aligned with 5 pushes):
        //   [rsp+0..71]   = ioctl struct buf (up to DrmMsmGemSubmit 72B)
        //   [rsp+80..95]  = DrmMsmGemSubmitBo (16B) / DrmMsmSyncobj (16B)
        //   [rsp+96..127] = DrmMsmGemSubmitCmd (32B)
        //   [rsp+128]     = GpuSubmitEntry*
        //   [rsp+136]     = nr_bos_cap (u32)
        //   [rsp+140]     = nr_cmds_cap (u32)
        //   [rsp+144]     = loop_idx (u32)
        //   [rsp+148]     = ip_type (u32)
        //   [rsp+152]     = ring (u32)
        //   [rsp+156]     = nr_bos_valid (u32)
        sub rsp, 176
        mov rbx, rdi                // session
        mov r12, rsi                // tid_slot
        mov r13d, edx               // ioctl_req
        mov r14, rcx                // arg_ptr
        mov r15, r8                 // enter_ns
        inc qword [rbx + gst.GpuCapSession.ioctl_total]

        cmp r13d, drm.DRM_IOCTL_MSM_GET_PARAM
        je .me_get_param
        cmp r13d, drm.DRM_IOCTL_MSM_SUBMITQUEUE_NEW
        je .me_sq_new
        cmp r13d, drm.DRM_IOCTL_MSM_SUBMITQUEUE_CLOSE
        je .me_sq_close
        cmp r13d, drm.DRM_IOCTL_MSM_GEM_NEW
        je .me_gem_new
        cmp r13d, drm.DRM_IOCTL_MSM_GEM_INFO
        je .me_gem_info
        cmp r13d, drm.DRM_IOCTL_MSM_GEM_SUBMIT
        je .me_submit
        cmp r13d, drm.DRM_IOCTL_MSM_WAIT_FENCE
        je .me_wait_fence
        cmp r13d, drm.DRM_IOCTL_GEM_CLOSE
        je .me_gem_close
        cmp r13d, drm.DRM_IOCTL_SYNCOBJ_WAIT
        je .me_syncobj_wait
        jmp .me_ok

    .me_get_param:
        inc qword [rbx + gst.GpuCapSession.info_query_cnt]
        mov rdi, r12
        mov rsi, r14
        mov rdx, rsp
        mov ecx, drm.DrmMsmParam.SIZE
        call gpu_vendor_read_mem
        cmp rax, drm.DrmMsmParam.SIZE
        jne .me_ok
        mov rax, qword [rsp + 0]    // pipe, param
        mov qword [r12 + gst.GpuTidState.saved_in0], rax
        jmp .me_ok

    .me_sq_new:
        mov rdi, r12
        mov rsi, r14
        mov rdx, rsp
        mov ecx, drm.DrmMsmSubmitqueue.SIZE
        call gpu_vendor_read_mem
        cmp rax, drm.DrmMsmSubmitqueue.SIZE
        jne .me_ok
        mov rax, qword [rsp + 0]    // flags, prio
        mov qword [r12 + gst.GpuTidState.saved_in0], rax
        jmp .me_ok

    .me_sq_close:
        mov rdi, r12
        mov rsi, r14
        mov rdx, rsp
        mov ecx, 4
        call gpu_vendor_read_mem
        cmp rax, 4
        jne .me_ok
        mov eax, dword [rsp + 0]
        mov qword [r12 + gst.GpuTidState.saved_in0], rax
        jmp .me_ok

    .me_gem_new:
        mov rdi, r12
        mov rsi, r14
        mov rdx, rsp
        mov ecx, drm.DrmMsmGemNew.SIZE
        call gpu_vendor_read_mem
        cmp rax, drm.DrmMsmGemNew.SIZE
        jne .me_ok
        mov rax, qword [rsp + 0]    // size
        mov qword [r12 + gst.GpuTidState.saved_in0], rax
        mov eax, dword [rsp + 8]    // flags
        mov qword [r12 + gst.GpuTidState.saved_in1], rax
        jmp .me_ok

    .me_gem_info:
        mov rdi, r12
        mov rsi, r14
        mov rdx, rsp
        mov ecx, drm.DrmMsmGemInfo.SIZE
        call gpu_vendor_read_mem
        cmp rax, drm.DrmMsmGemInfo.SIZE
        jne .me_ok
        mov rax, qword [rsp + 0]    // handle, info
        mov qword [r12 + gst.GpuTidState.saved_in0], rax
        mov rax, qword [rsp + 8]    // value
        mov qword [r12 + gst.GpuTidState.saved_in1], rax
        jmp .me_ok

    .me_wait_fence:
        inc qword [rbx + gst.GpuCapSession.wait_cs_cnt]
        mov rdi, r12
        mov rsi, r14
        mov rdx, rsp
        mov ecx, drm.DrmMsmWaitFence.SIZE
        call gpu_vendor_read_mem
        cmp rax, drm.DrmMsmWaitFence.SIZE
        jne .me_ok
        mov rax, qword [rsp + 0]    // fence, flags
        mov qword [r12 + gst.GpuTidState.saved_in0], rax
        mov eax, dword [rsp + drm.DrmMsmWaitFence.queueid]
        mov qword [r12 + gst.GpuTidState.saved_in1], rax
        jmp .me_ok

    .me_gem_close:
        mov rdi, r12
        mov rsi, r14
        mov rdx, rsp
        mov ecx, drm.DrmGemClose.SIZE
        call gpu_vendor_read_mem
        cmp rax, drm.DrmGemClose.SIZE
        jne .me_ok
        mov rax, qword [rsp + 0]
        mov qword [r12 + gst.GpuTidState.saved_in0], rax
        jmp .me_ok

    .me_syncobj_wait:
        inc qword [rbx + gst.GpuCapSession.syncobj_wait_cnt]
        mov rdi, r12
        mov rsi, r14
        mov rdx, rsp
        mov ecx, drm.DrmSyncobjWait.SIZE
        call gpu_vendor_read_mem
        cmp rax, drm.DrmSyncobjWait.SIZE
        jne .me_ok
        mov rax, qword [rsp + 0]
        mov qword [r12 + gst.GpuTidState.saved_in0], rax
        mov rax, qword [rsp + 16]
        mov qword [r12 + gst.GpuTidState.saved_in1], rax
        jmp .me_ok

    .me_submit:
        mov dword [r12 + gst.GpuTidState.pending_sub], 0xffffffff
        mov rdi, r12
        mov rsi, r14
        mov rdx, rsp
        mov ecx, drm.DrmMsmGemSubmit.SIZE
        call gpu_vendor_read_mem
        cmp rax, drm.DrmMsmGemSubmit.SIZE
        jne .me_ok

        // Allocate GpuSubmitEntry
        mov rdi, rbx
        mov esi, dword [rsp + drm.DrmMsmGemSubmit.queueid]
        mov rdx, r15
        call gst.gpu_submit_alloc
        test rax, rax
        jz .me_ok
        mov qword [rsp + 128], rax
        mov ecx, dword [rax + gst.GpuSubmitEntry.submit_id]
        mov dword [r12 + gst.GpuTidState.pending_sub], ecx

        // Map MSM pipe -> ip_type (3D0 -> GFX=0, 2D0/2D1 -> DMA=2, else GFX=0)
        mov edx, dword [rsp + drm.DrmMsmGemSubmit.flags]
        and edx, MSM_PIPE_ID_MASK
        xor ecx, ecx                // default GFX (0)
        cmp edx, drm.MSM_PIPE_2D0
        je .me_pipe_2d
        cmp edx, drm.MSM_PIPE_2D1
        jne .me_pipe_set
    .me_pipe_2d:
        mov ecx, drm.AMDGPU_HW_IP_DMA
    .me_pipe_set:
        mov dword [rsp + 148], ecx
        mov dword [rax + gst.GpuSubmitEntry.ip_type], ecx
        mov edx, dword [rsp + drm.DrmMsmGemSubmit.queueid]
        and edx, 0xff
        mov dword [rsp + 152], edx
        mov dword [rax + gst.GpuSubmitEntry.ring], edx
        mov edx, dword [rsp + drm.DrmMsmGemSubmit.nr_bos]
        mov dword [rax + gst.GpuSubmitEntry.num_bo_handles], edx
        mov edx, dword [rsp + drm.DrmMsmGemSubmit.nr_in_syncobjs]
        mov dword [rax + gst.GpuSubmitEntry.num_syncobj_in], edx
        mov edx, dword [rsp + drm.DrmMsmGemSubmit.nr_out_syncobjs]
        mov dword [rax + gst.GpuSubmitEntry.num_syncobj_out], edx

        // Stream bos[] one entry at a time (handles truncation cleanly, minimal stack)
        mov dword [rsp + 156], 0
        mov ecx, dword [rsp + drm.DrmMsmGemSubmit.nr_bos]
        test ecx, ecx
        jz .me_read_cmds
        cmp ecx, MSM_MAX_SUBMIT_BOS
        jbe .me_bos_cap_ok
        mov ecx, MSM_MAX_SUBMIT_BOS
    .me_bos_cap_ok:
        mov dword [rsp + 136], ecx
        mov dword [rsp + 144], 0
    .me_bo_va_lp:
        mov eax, dword [rsp + 144]
        cmp eax, dword [rsp + 136]
        jae .me_read_cmds
        shl rax, 4
        add rax, qword [rsp + drm.DrmMsmGemSubmit.bos]
        mov rdi, r12
        mov rsi, rax
        lea rdx, [rsp + 80]
        mov ecx, drm.DrmMsmGemSubmitBo.SIZE
        call gpu_vendor_read_mem
        cmp rax, drm.DrmMsmGemSubmitBo.SIZE
        jne .me_read_cmds           // truncated bos[] -> stop cleanly
        inc dword [rsp + 156]       // nr_bos_valid

        mov r8, qword [rsp + 80 + drm.DrmMsmGemSubmitBo.presumed]
        test r8, r8
        jz .me_bo_va_nx
        mov rdi, rbx
        mov rsi, r8
        call gst.gpu_va_lookup
        test rax, rax
        jnz .me_bo_va_nx
        mov rdi, rbx
        mov esi, dword [rsp + 80 + drm.DrmMsmGemSubmitBo.handle]
        call gst.gpu_bo_find
        mov edx, 4096
        test rax, rax
        jz .me_bo_va_map
        mov rdx, qword [rax + gst.GpuBoEntry.size]
        test rdx, rdx
        jnz .me_bo_va_map
        mov edx, 4096
    .me_bo_va_map:
        mov rdi, rbx
        mov rsi, qword [rsp + 80 + drm.DrmMsmGemSubmitBo.presumed]
        mov ecx, dword [rsp + 80 + drm.DrmMsmGemSubmitBo.handle]
        xor r8d, r8d
        xor r9d, r9d
        call gst.gpu_va_map
    .me_bo_va_nx:
        inc dword [rsp + 144]
        jmp .me_bo_va_lp

    .me_read_cmds:
        // Stream cmds[] one entry at a time (handles truncation cleanly)
        mov ecx, dword [rsp + drm.DrmMsmGemSubmit.nr_cmds]
        test ecx, ecx
        jz .me_syncobjs
        cmp ecx, MSM_MAX_SUBMIT_CMDS
        jbe .me_cmds_cap_ok
        mov ecx, MSM_MAX_SUBMIT_CMDS
    .me_cmds_cap_ok:
        mov dword [rsp + 140], ecx
        mov dword [rsp + 144], 0
    .me_cmd_lp:
        mov eax, dword [rsp + 144]
        cmp eax, dword [rsp + 140]
        jae .me_syncobjs
        shl rax, 5
        add rax, qword [rsp + drm.DrmMsmGemSubmit.cmds]
        mov rdi, r12
        mov rsi, rax
        lea rdx, [rsp + 96]
        mov ecx, drm.DrmMsmGemSubmitCmd.SIZE
        call gpu_vendor_read_mem
        cmp rax, drm.DrmMsmGemSubmitCmd.SIZE
        jne .me_syncobjs            // truncated cmds[] -> stop cleanly

        // Allocate GpuIbRef
        mov rdi, rbx
        mov r8, qword [rsp + 128]
        mov esi, dword [r8 + gst.GpuSubmitEntry.submit_id]
        call gst.gpu_ib_alloc
        test rax, rax
        jz .me_cmd_nx
        mov r8, rax                 // GpuIbRef*

        mov eax, dword [rsp + 148]
        mov dword [r8 + gst.GpuIbRef.ip_type], eax
        mov eax, dword [rsp + 152]
        mov dword [r8 + gst.GpuIbRef.ring], eax
        mov eax, dword [rsp + 96 + drm.DrmMsmGemSubmitCmd.size]
        mov dword [r8 + gst.GpuIbRef.ib_bytes], eax
        mov eax, dword [rsp + 96 + drm.DrmMsmGemSubmitCmd.type]
        mov dword [r8 + gst.GpuIbRef.ib_flags], eax

        mov r10, qword [rsp + 128]
        inc dword [r10 + gst.GpuSubmitEntry.num_ibs]

        // Resolve cmd.submit_idx into bos[submit_idx]
        mov ecx, dword [rsp + 96 + drm.DrmMsmGemSubmitCmd.submit_idx]
        cmp ecx, dword [rsp + 156]
        jae .me_cmd_emit            // out-of-range submit_idx -> remains GPU_CAP_UNAVAILABLE
        push r8
        shl rcx, 4
        add rcx, qword [rsp + 8 + drm.DrmMsmGemSubmit.bos]
        mov rdi, r12
        mov rsi, rcx
        lea rdx, [rsp + 88]         // [rsp+80] + 8 push
        mov ecx, drm.DrmMsmGemSubmitBo.SIZE
        call gpu_vendor_read_mem
        pop r8
        cmp rax, drm.DrmMsmGemSubmitBo.SIZE
        jne .me_cmd_emit

        mov rdx, qword [rsp + 80 + drm.DrmMsmGemSubmitBo.presumed]
        test rdx, rdx
        jnz .me_cmd_have_va
        // Fallback: look up VA for bos[submit_idx].handle
        mov eax, dword [rsp + 80 + drm.DrmMsmGemSubmitBo.handle]
        mov r10d, dword [rbx + gst.GpuCapSession.va_cnt]
        test r10d, r10d
        jz .me_cmd_have_va
        lea r11, [rbx + gst.GpuCapSession.vas]
    .me_va_scan:
        cmp dword [r11 + gst.GpuVaEntry.active], 0
        je .me_va_scan_nx
        cmp dword [r11 + gst.GpuVaEntry.bo_handle], eax
        je .me_va_hit
    .me_va_scan_nx:
        add r11, gst.GpuVaEntry.SIZE
        dec r10d
        jnz .me_va_scan
        jmp .me_cmd_have_va
    .me_va_hit:
        mov rdx, qword [r11 + gst.GpuVaEntry.gpu_va]
    .me_cmd_have_va:
        mov eax, dword [rsp + 96 + drm.DrmMsmGemSubmitCmd.submit_offset]
        add rdx, rax
        mov qword [r8 + gst.GpuIbRef.va_start], rdx

        // Capture IB bytes into session ib_pool
        mov r10d, dword [r8 + gst.GpuIbRef.ib_bytes]
        test r10d, r10d
        jz .me_cmd_emit
        xor r11d, r11d              // GPU_CAP_EXACT
        cmp r10d, MSM_IB_CAP_MAX
        jbe .me_ib_sz_ok
        mov r10d, MSM_IB_CAP_MAX
        mov r11d, dabi.GPU_CAP_TRUNCATED
    .me_ib_sz_ok:
        mov rcx, qword [rbx + gst.GpuCapSession.ib_pool_ptr]
        test rcx, rcx
        jz .me_cmd_emit
        mov rax, qword [rbx + gst.GpuCapSession.ib_pool_used]
        lea rdx, [rax + r10]
        cmp rdx, qword [rbx + gst.GpuCapSession.ib_pool_cap]
        ja .me_cmd_emit

        push r8
        push rax                    // pool_off
        push r11                    // expected cap_status
        add rcx, rax                // local_buf = ib_pool + used
        mov rdi, rbx
        mov rsi, r12
        mov rdx, qword [r8 + gst.GpuIbRef.va_start]
        mov r8, r10
        call gpu_vendor_read_gpu_va
        pop r11
        pop rdx                     // pool_off
        pop r8                      // GpuIbRef*
        test rax, rax
        jle .me_cmd_emit            // remains GPU_CAP_UNAVAILABLE

        mov dword [r8 + gst.GpuIbRef.pool_off], edx
        mov dword [r8 + gst.GpuIbRef.pool_len], eax
        mov dword [r8 + gst.GpuIbRef.cap_status], r11d
        add rdx, rax
        mov qword [rbx + gst.GpuCapSession.ib_pool_used], rdx

        // Scan captured Adreno IB for CP_EVENT_WRITE7(EV_WRITE_ALWAYSON) EOP timestamp VA
        push r8
        mov edi, dword [r8 + gst.GpuIbRef.pool_off]
        add rdi, qword [rbx + gst.GpuCapSession.ib_pool_ptr]
        mov esi, dword [r8 + gst.GpuIbRef.pool_len]
        call adreno_scan_ib_for_eop_ts
        pop r8
        test rax, rax
        jz .me_cmd_emit
        mov r10, qword [rsp + 128]
        mov qword [r10 + gst.GpuSubmitEntry.gpu_eop_va], rax

    .me_cmd_emit:
        mov rdi, rbx
        mov rsi, r8
        mov rdx, r15
        call gktr.gpu_ktr_emit_ib

    .me_cmd_nx:
        inc dword [rsp + 144]
        jmp .me_cmd_lp

    .me_syncobjs:
        // Emit EVT_SYNC for first in_syncobj / out_syncobj if present
        mov eax, dword [rsp + drm.DrmMsmGemSubmit.nr_in_syncobjs]
        test eax, eax
        jz .me_out_syncobjs
        mov rdi, r12
        mov rsi, qword [rsp + drm.DrmMsmGemSubmit.in_syncobjs]
        lea rdx, [rsp + 80]
        mov ecx, DrmMsmSyncobj.SIZE
        call gpu_vendor_read_mem
        cmp rax, DrmMsmSyncobj.SIZE
        jne .me_out_syncobjs
        mov esi, dword [rsp + 148]
        shl esi, 8
        or esi, dword [rsp + 152]
        mov rdi, rbx
        mov rdx, r15
        mov ecx, dword [rsp + 80 + DrmMsmSyncobj.handle]
        mov r8d, gktr.GPU_SYNC_WAIT_START
        mov r9d, ev.EVID_OBSERVED
        call gktr.gpu_ktr_emit_sync

    .me_out_syncobjs:
        mov eax, dword [rsp + drm.DrmMsmGemSubmit.nr_out_syncobjs]
        test eax, eax
        jz .me_ok
        mov rdi, r12
        mov rsi, qword [rsp + drm.DrmMsmGemSubmit.out_syncobjs]
        lea rdx, [rsp + 80]
        mov ecx, DrmMsmSyncobj.SIZE
        call gpu_vendor_read_mem
        cmp rax, DrmMsmSyncobj.SIZE
        jne .me_ok
        mov esi, dword [rsp + 148]
        shl esi, 8
        or esi, dword [rsp + 152]
        mov rdi, rbx
        mov rdx, r15
        mov ecx, dword [rsp + 80 + DrmMsmSyncobj.handle]
        mov r8d, gktr.GPU_SYNC_SYNCOBJ
        mov r9d, ev.EVID_OBSERVED
        call gktr.gpu_ktr_emit_sync

    .me_ok:
        xor eax, eax
        add rsp, 176
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // msm_on_ioctl_exit(rdi=session, rsi=GpuTidState*, rdx=ret_val, rcx=exit_ns) -> rax=0
    msm_on_ioctl_exit:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 96                 // [rsp+0..79]=output struct read buf, [rsp+80..87]=u64 eop_ts
        mov rbx, rdi                // session
        mov r12, rsi                // tid_slot
        mov r13, rdx                // ret_val
        mov r14, rcx                // exit_ns
        mov r15d, dword [r12 + gst.GpuTidState.arg1]

        cmp r15d, drm.DRM_IOCTL_MSM_GET_PARAM
        je .mx_get_param
        cmp r15d, drm.DRM_IOCTL_MSM_SUBMITQUEUE_NEW
        je .mx_sq_new
        cmp r15d, drm.DRM_IOCTL_MSM_SUBMITQUEUE_CLOSE
        je .mx_sq_close
        cmp r15d, drm.DRM_IOCTL_MSM_GEM_NEW
        je .mx_gem_new
        cmp r15d, drm.DRM_IOCTL_MSM_GEM_INFO
        je .mx_gem_info
        cmp r15d, drm.DRM_IOCTL_MSM_GEM_SUBMIT
        je .mx_submit
        cmp r15d, drm.DRM_IOCTL_MSM_WAIT_FENCE
        je .mx_wait_fence
        cmp r15d, drm.DRM_IOCTL_GEM_CLOSE
        je .mx_gem_close
        cmp r15d, drm.DRM_IOCTL_SYNCOBJ_WAIT
        je .mx_syncobj_wait
        jmp .mx_ok

    .mx_get_param:
        test r13, r13
        js .mx_ok
        mov rdi, r12
        mov rsi, qword [r12 + gst.GpuTidState.arg2]
        mov rdx, rsp
        mov ecx, drm.DrmMsmParam.SIZE
        call gpu_vendor_read_mem
        cmp rax, drm.DrmMsmParam.SIZE
        jne .mx_ok
        mov eax, dword [rsp + drm.DrmMsmParam.param]
        cmp eax, drm.MSM_PARAM_GPU_ID
        je .mx_gp_gpuid
        cmp eax, drm.MSM_PARAM_CHIP_ID
        je .mx_gp_chipid
        cmp eax, drm.MSM_PARAM_TIMESTAMP
        je .mx_gp_ts
        jmp .mx_ok
    .mx_gp_gpuid:
        mov eax, dword [rsp + drm.DrmMsmParam.value]
        mov dword [rbx + gst.GpuCapSession.device_id], eax
        jmp .mx_ok
    .mx_gp_chipid:
        mov eax, dword [rsp + drm.DrmMsmParam.value]
        mov dword [rbx + gst.GpuCapSession.family], eax
        cmp dword [rbx + gst.GpuCapSession.device_id], 0
        jne .mx_ok
        mov dword [rbx + gst.GpuCapSession.device_id], eax
        jmp .mx_ok
    .mx_gp_ts:
        mov r8d, dword [rbx + gst.GpuCapSession.gpu_freq_khz]
        test r8d, r8d
        jnz .mx_gp_ts_add
        mov r8d, MSM_DEFAULT_XO_FREQ_KHZ
        mov dword [rbx + gst.GpuCapSession.gpu_freq_khz], r8d
    .mx_gp_ts_add:
        mov rdi, rbx
        mov rsi, qword [r12 + gst.GpuTidState.enter_ns]
        mov rdx, r14
        mov rcx, qword [rsp + drm.DrmMsmParam.value]
        mov r9d, dabi.GPU_CAL_METHOD_TRACEE
        call gst.gpu_cal_add_sample
        test rax, rax
        jz .mx_ok
        mov rdi, rbx
        mov rsi, rax
        call gktr.gpu_ktr_emit_clock_cal
        jmp .mx_ok

    .mx_sq_new:
        test r13, r13
        js .mx_ok
        mov rdi, r12
        mov rsi, qword [r12 + gst.GpuTidState.arg2]
        mov rdx, rsp
        mov ecx, drm.DrmMsmSubmitqueue.SIZE
        call gpu_vendor_read_mem
        cmp rax, drm.DrmMsmSubmitqueue.SIZE
        jne .mx_ok
        mov rdi, rbx
        mov esi, dword [rsp + drm.DrmMsmSubmitqueue.id]
        mov edx, dword [rsp + drm.DrmMsmSubmitqueue.prio]
        call gst.gpu_ctx_alloc
        mov rdi, rbx
        mov esi, dword [rsp + drm.DrmMsmSubmitqueue.id]
        xor edx, edx
        mov rcx, r14
        call gktr.gpu_ktr_emit_queue
        jmp .mx_ok

    .mx_sq_close:
        test r13, r13
        js .mx_ok
        mov rdi, rbx
        mov esi, dword [r12 + gst.GpuTidState.saved_in0]
        call gst.gpu_ctx_free
        jmp .mx_ok

    .mx_gem_new:
        test r13, r13
        js .mx_ok
        mov rdi, r12
        mov rsi, qword [r12 + gst.GpuTidState.arg2]
        mov rdx, rsp
        mov ecx, drm.DrmMsmGemNew.SIZE
        call gpu_vendor_read_mem
        cmp rax, drm.DrmMsmGemNew.SIZE
        jne .mx_ok
        // Pass domain_flags=0 to gpu_bo_create so MSM_BO_GPU_READONLY (bit 1) is not misread as AMDGPU_NO_CPU_ACCESS
        mov rdi, rbx
        mov esi, dword [rsp + drm.DrmMsmGemNew.handle]
        mov rdx, qword [r12 + gst.GpuTidState.saved_in0]
        xor ecx, ecx
        xor r8d, r8d
        call gst.gpu_bo_create
        test rax, rax
        jz .mx_ok
        mov rcx, qword [r12 + gst.GpuTidState.saved_in1]
        mov qword [rax + gst.GpuBoEntry.domain_flags], rcx
        jmp .mx_ok

    .mx_gem_info:
        test r13, r13
        js .mx_ok
        mov rdi, r12
        mov rsi, qword [r12 + gst.GpuTidState.arg2]
        mov rdx, rsp
        mov ecx, drm.DrmMsmGemInfo.SIZE
        call gpu_vendor_read_mem
        cmp rax, drm.DrmMsmGemInfo.SIZE
        jne .mx_ok
        mov eax, dword [rsp + drm.DrmMsmGemInfo.info]
        cmp eax, drm.MSM_INFO_GET_OFFSET
        je .mx_gi_off
        cmp eax, drm.MSM_INFO_GET_IOVA
        je .mx_gi_iova
        cmp eax, drm.MSM_INFO_SET_IOVA
        je .mx_gi_iova
        jmp .mx_ok
    .mx_gi_off:
        mov rdi, rbx
        mov esi, dword [rsp + drm.DrmMsmGemInfo.handle]
        mov rdx, qword [rsp + drm.DrmMsmGemInfo.value]
        call gst.gpu_bo_set_mmap_off
        jmp .mx_ok
    .mx_gi_iova:
        mov rdi, rbx
        mov esi, dword [rsp + drm.DrmMsmGemInfo.handle]
        call gst.gpu_bo_find
        mov edx, 4096
        test rax, rax
        jz .mx_gi_map
        mov rdx, qword [rax + gst.GpuBoEntry.size]
        test rdx, rdx
        jnz .mx_gi_map
        mov edx, 4096
    .mx_gi_map:
        mov rdi, rbx
        mov rsi, qword [rsp + drm.DrmMsmGemInfo.value]
        mov ecx, dword [rsp + drm.DrmMsmGemInfo.handle]
        xor r8d, r8d
        xor r9d, r9d
        call gst.gpu_va_map
        jmp .mx_ok

    .mx_submit:
        mov eax, dword [r12 + gst.GpuTidState.pending_sub]
        cmp eax, dword [rbx + gst.GpuCapSession.submit_cnt]
        jae .mx_ok
        imul r8, rax, gst.GpuSubmitEntry.SIZE
        lea r9, [rbx + gst.GpuCapSession.submits]
        add r8, r9                  // GpuSubmitEntry*
        mov qword [r8 + gst.GpuSubmitEntry.cpu_exit_ns], r14
        test r13, r13
        jns .mx_sub_ok
        mov dword [r8 + gst.GpuSubmitEntry.cs_errno], r13d
        jmp .mx_ok
    .mx_sub_ok:
        push r8
        mov rdi, r12
        mov rsi, qword [r12 + gst.GpuTidState.arg2]
        lea rdx, [rsp + 8]
        mov ecx, drm.DrmMsmGemSubmit.SIZE
        call gpu_vendor_read_mem
        pop r8
        cmp rax, drm.DrmMsmGemSubmit.SIZE
        jne .mx_ok
        mov eax, dword [rsp + drm.DrmMsmGemSubmit.fence]
        mov qword [r8 + gst.GpuSubmitEntry.seq], rax
        mov rdi, rbx
        mov rsi, r8
        call gktr.gpu_ktr_emit_submit
        jmp .mx_ok

    .mx_wait_fence:
        test r13, r13
        js .mx_ok
        // Find matching submit by (ctx_id=queueid, seq=fence)
        mov eax, dword [r12 + gst.GpuTidState.saved_in1]    // queueid
        mov edx, dword [r12 + gst.GpuTidState.saved_in0]    // fence
        mov ecx, dword [rbx + gst.GpuCapSession.submit_cnt]
        test ecx, ecx
        jz .mx_wf_emit
        lea r8, [rbx + gst.GpuCapSession.submits]
    .mx_wf_lp:
        cmp dword [r8 + gst.GpuSubmitEntry.ctx_id], eax
        jne .mx_wf_nx
        cmp qword [r8 + gst.GpuSubmitEntry.seq], rdx
        jne .mx_wf_nx
        mov dword [r8 + gst.GpuSubmitEntry.fence_status], dabi.GPU_FENCE_SIGNALED
        mov qword [r8 + gst.GpuSubmitEntry.fence_done_ns], r14
        // Read EOP GPU timestamp if CP_EVENT_WRITE7(EV_WRITE_ALWAYSON) VA was detected
        mov r9, qword [r8 + gst.GpuSubmitEntry.gpu_eop_va]
        test r9, r9
        jz .mx_wf_emit
        push r8
        mov rdi, rbx
        mov rsi, r12
        mov rdx, r9
        lea rcx, [rsp + 88]         // [rsp+80] + 8 push
        mov r8d, 8
        call gpu_vendor_read_gpu_va
        pop r8
        cmp rax, 8
        jne .mx_wf_emit
        mov rax, qword [rsp + 80]
        mov qword [r8 + gst.GpuSubmitEntry.gpu_eop_ts], rax
        mov dword [r8 + gst.GpuSubmitEntry.gpu_eop_valid], 1
        jmp .mx_wf_emit
    .mx_wf_nx:
        add r8, gst.GpuSubmitEntry.SIZE
        dec ecx
        jnz .mx_wf_lp
    .mx_wf_emit:
        mov rdi, rbx
        mov esi, dword [r12 + gst.GpuTidState.saved_in1]
        and esi, 0xff
        mov rdx, r14
        mov ecx, dword [r12 + gst.GpuTidState.saved_in0]
        mov r8d, gktr.GPU_SYNC_SIGNALED
        mov r9d, ev.EVID_OBSERVED | ev.EVID_COMPLETED
        call gktr.gpu_ktr_emit_sync
        jmp .mx_ok

    .mx_gem_close:
        test r13, r13
        js .mx_ok
        mov rdi, rbx
        mov esi, dword [r12 + gst.GpuTidState.saved_in0]
        call gst.gpu_bo_close
        jmp .mx_ok

    .mx_syncobj_wait:
        test r13, r13
        js .mx_ok
        mov rdi, rbx
        xor esi, esi
        mov rdx, r14
        mov rcx, qword [r12 + gst.GpuTidState.saved_in1]
        mov r8d, gktr.GPU_SYNC_SYNCOBJ
        mov r9d, ev.EVID_OBSERVED | ev.EVID_COMPLETED
        call gktr.gpu_ktr_emit_sync

    .mx_ok:
        xor eax, eax
        add rsp, 96
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret
end
end
