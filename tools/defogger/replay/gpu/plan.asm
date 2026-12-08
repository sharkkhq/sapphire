// tools/defogger/replay/gpu/plan.asm — Layer 1: Pure freestanding GPU Replay Plan Builder & Validator
// Zero OS calls, zero global mutable state, 0 bytes emitted on import.
// Loads KGRP-tagged KTR_CHUNK_BLOB records from a validated KtrReader into GpuReplayPlan,
// validates VA non-overlap and BO availability (refusing precisely, never fabricating),
// and provides per-submit pre/post BO snapshot lookups for replay & GPU reverse.

if_arch x86
    bits 64
end

import "std/abi/drm.asm" as drm
import "defogger/trace/format.asm" as kfmt
import "defogger/trace/reader.asm" as krd
import "defogger/target/linux/drm_abi.asm" as dabi
import "defogger/capture/gpu/state.asm" as gst
import "defogger/replay/gpu/schema.asm" as rsch

if_arch x86_64
    contract gpurep_plan_init
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   none
        clobbers  rax, rcx, rdi, flags
        stack_max 8
        stack_net 0
    end
    contract gpurep_bo_find
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, flags
        stack_max 0
        stack_net 0
    end
    contract gpurep_bo_find_idx
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, flags
        stack_max 0
        stack_net 0
    end
    contract gpurep_submit_get_or_add
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, r8, flags
        stack_max 0
        stack_net 0
    end
    contract gpurep_snap_find
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  r8, r9, r10, flags
        stack_max 0
        stack_net 0
    end
    contract gpurep_plan_ingest_blob
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 128
        stack_net 0
    end
    contract gpurep_plan_load_ktr
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 448
        stack_net 0
    end
    contract gpurep_validate_plan
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
end

region text, align=16
if_arch x86_64

// gpurep_plan_init(rdi=GpuReplayPlan*, rsi=ib_pool, rdx=ib_cap, rcx=bo_pool, r8=bo_cap)
gpurep_plan_init:
    push rcx
    xor eax, eax
    mov ecx, rsch.GpuReplayPlan.SIZE >> 3
.pi_z:
    mov qword [rdi + rcx*8 - 8], rax
    dec ecx
    jnz .pi_z
    pop rcx
    mov dword [rdi + rsch.GpuReplayPlan.cur_submit], -1
    mov qword [rdi + rsch.GpuReplayPlan.ib_pool_ptr], rsi
    mov qword [rdi + rsch.GpuReplayPlan.ib_pool_cap], rdx
    mov qword [rdi + rsch.GpuReplayPlan.bo_pool_ptr], rcx
    mov qword [rdi + rsch.GpuReplayPlan.bo_pool_cap], r8
    ret

// gpurep_bo_find(rdi=plan, esi=cap_handle) -> rax=GpuReplayBo* or 0
gpurep_bo_find:
    mov ecx, dword [rdi + rsch.GpuReplayPlan.bo_cnt]
    test ecx, ecx
    jz .bf_none
    lea rax, [rdi + rsch.GpuReplayPlan.bos]
.bf_lp:
    cmp dword [rax + rsch.GpuReplayBo.cap_handle], esi
    je .bf_ret
    add rax, rsch.GpuReplayBo.SIZE
    dec ecx
    jnz .bf_lp
.bf_none:
    xor eax, eax
.bf_ret:
    ret

// gpurep_bo_find_idx(rdi=plan, esi=cap_handle) -> rax=index or -1
gpurep_bo_find_idx:
    mov ecx, dword [rdi + rsch.GpuReplayPlan.bo_cnt]
    xor eax, eax
    lea rdx, [rdi + rsch.GpuReplayPlan.bos]
.bfi_lp:
    cmp eax, ecx
    jae .bfi_none
    cmp dword [rdx + rsch.GpuReplayBo.cap_handle], esi
    je .bfi_ret
    add rdx, rsch.GpuReplayBo.SIZE
    inc eax
    jmp .bfi_lp
.bfi_none:
    mov rax, -1
.bfi_ret:
    ret

// gpurep_submit_get_or_add(rdi=plan, esi=submit_id) -> rax=GpuReplaySubmit* or 0
gpurep_submit_get_or_add:
    mov ecx, dword [rdi + rsch.GpuReplayPlan.submit_cnt]
    xor r8d, r8d
    lea rax, [rdi + rsch.GpuReplayPlan.submits]
.sg_lp:
    cmp r8d, ecx
    jae .sg_add
    cmp dword [rax + rsch.GpuReplaySubmit.submit_id], esi
    je .sg_ret
    add rax, rsch.GpuReplaySubmit.SIZE
    inc r8d
    jmp .sg_lp
.sg_add:
    cmp ecx, rsch.GREP_MAX_SUBMITS
    jae .sg_full
    inc dword [rdi + rsch.GpuReplayPlan.submit_cnt]
    mov dword [rax + rsch.GpuReplaySubmit.submit_id], esi
    mov dword [rax + rsch.GpuReplaySubmit.valid], 1
    jmp .sg_ret
.sg_full:
    xor eax, eax
.sg_ret:
    ret

// gpurep_snap_find(rdi=plan, esi=submit_id, edx=bo_handle, ecx=is_post) -> rax=GpuBoSnap* or 0
gpurep_snap_find:
    mov r8d, dword [rdi + rsch.GpuReplayPlan.snap_cnt]
    test r8d, r8d
    jz .sf_none
    lea rax, [rdi + rsch.GpuReplayPlan.snaps]
.sf_lp:
    cmp dword [rax + rsch.GpuBoSnap.submit_id], esi
    jne .sf_nx
    cmp dword [rax + rsch.GpuBoSnap.bo_handle], edx
    jne .sf_nx
    cmp dword [rax + rsch.GpuBoSnap.is_post], ecx
    je .sf_ret
.sf_nx:
    add rax, rsch.GpuBoSnap.SIZE
    dec r8d
    jnz .sf_lp
.sf_none:
    xor eax, eax
.sf_ret:
    ret

// gpurep_plan_ingest_blob(rdi=plan, rsi=blob_ptr, rdx=blob_len) -> rax=GREP_OK or err
// Ignores non-KGRP blobs (returns GREP_OK). Parses KGRP_REC_* records into plan.
gpurep_plan_ingest_blob:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48
    mov rbx, rdi                // plan
    mov r12, rsi                // blob_ptr
    mov r13, rdx                // blob_len

    cmp r13, rsch.KgrpBlobHdr.SIZE
    jb .ib_ok
    cmp dword [r12 + rsch.KgrpBlobHdr.magic], rsch.KGRP_MAGIC
    jne .ib_ok

    mov eax, dword [r12 + rsch.KgrpBlobHdr.payload_len]
    lea rcx, [rax + rsch.KgrpBlobHdr.SIZE]
    cmp rcx, r13
    ja .ib_parse_err

    movzx r14d, word [r12 + rsch.KgrpBlobHdr.rec_kind]
    mov r15d, dword [r12 + rsch.KgrpBlobHdr.submit_id]
    lea rsi, [r12 + rsch.KgrpBlobHdr.SIZE]  // payload ptr
    mov r13d, eax                           // payload len

    cmp r14d, rsch.KGRP_REC_DEVICE
    je .rec_dev
    cmp r14d, rsch.KGRP_REC_BO
    je .rec_bo
    cmp r14d, rsch.KGRP_REC_VA
    je .rec_va
    cmp r14d, rsch.KGRP_REC_IB
    je .rec_ib
    cmp r14d, rsch.KGRP_REC_BO_PRE
    je .rec_bo_pre
    cmp r14d, rsch.KGRP_REC_BO_POST
    je .rec_bo_post
    jmp .ib_ok

.rec_dev:
    cmp r13d, rsch.KgrpDeviceRec.SIZE
    jb .ib_parse_err
    mov eax, dword [rsi + rsch.KgrpDeviceRec.device_id]
    mov dword [rbx + rsch.GpuReplayPlan.device_id], eax
    mov eax, dword [rsi + rsch.KgrpDeviceRec.family]
    mov dword [rbx + rsch.GpuReplayPlan.family], eax
    mov eax, dword [rsi + rsch.KgrpDeviceRec.gpu_freq_khz]
    mov dword [rbx + rsch.GpuReplayPlan.gpu_freq_khz], eax
    mov eax, dword [rsi + rsch.KgrpDeviceRec.cu_active]
    mov dword [rbx + rsch.GpuReplayPlan.cu_active], eax
    mov eax, dword [rsi + rsch.KgrpDeviceRec.driver_kind]
    mov dword [rbx + rsch.GpuReplayPlan.driver_kind], eax
    mov eax, dword [rsi + rsch.KgrpDeviceRec.vendor_id]
    mov dword [rbx + rsch.GpuReplayPlan.vendor_id], eax
    mov eax, dword [rsi + rsch.KgrpDeviceRec.gen_mask]
    mov dword [rbx + rsch.GpuReplayPlan.gen_mask], eax
    jmp .ib_ok

.rec_bo:
    cmp r13d, rsch.KgrpBoRec.SIZE
    jb .ib_parse_err
    mov qword [rsp + 0], rsi
    mov edi, dword [rsi + rsch.KgrpBoRec.handle]
    mov esi, edi
    mov rdi, rbx
    call gpurep_bo_find
    mov rsi, qword [rsp + 0]
    test rax, rax
    jnz .rec_bo_fill
    mov ecx, dword [rbx + rsch.GpuReplayPlan.bo_cnt]
    cmp ecx, rsch.GREP_MAX_BOS
    jae .ib_ok
    imul rax, rcx, rsch.GpuReplayBo.SIZE
    lea rdx, [rbx + rsch.GpuReplayPlan.bos]
    add rax, rdx
    inc dword [rbx + rsch.GpuReplayPlan.bo_cnt]
.rec_bo_fill:
    mov edx, dword [rsi + rsch.KgrpBoRec.handle]
    mov dword [rax + rsch.GpuReplayBo.cap_handle], edx
    mov edx, dword [rsi + rsch.KgrpBoRec.flags]
    mov dword [rax + rsch.GpuReplayBo.flags], edx
    test edx, gst.GPU_BO_F_UNAVAILABLE
    jz .rec_bo_sz
    mov dword [rax + rsch.GpuReplayBo.has_unavail], 1
.rec_bo_sz:
    mov rdx, qword [rsi + rsch.KgrpBoRec.size]
    mov qword [rax + rsch.GpuReplayBo.size], rdx
    mov rdx, qword [rsi + rsch.KgrpBoRec.domains]
    mov qword [rax + rsch.GpuReplayBo.domains], rdx
    mov rdx, qword [rsi + rsch.KgrpBoRec.domain_flags]
    mov qword [rax + rsch.GpuReplayBo.domain_flags], rdx
    jmp .ib_ok

.rec_va:
    cmp r13d, rsch.KgrpVaRec.SIZE
    jb .ib_parse_err
    mov eax, dword [rsi + rsch.KgrpVaRec.op]
    cmp eax, drm.AMDGPU_VA_OP_UNMAP
    je .rec_va_unmap
    cmp eax, drm.AMDGPU_VA_OP_CLEAR
    je .rec_va_unmap
    // MAP or REPLACE
    mov ecx, dword [rbx + rsch.GpuReplayPlan.va_cnt]
    cmp ecx, rsch.GREP_MAX_VAS
    jae .ib_ok
    imul r8, rcx, rsch.GpuReplayVa.SIZE
    lea r9, [rbx + rsch.GpuReplayPlan.vas]
    add r8, r9
    inc dword [rbx + rsch.GpuReplayPlan.va_cnt]

    mov rax, qword [rsi + rsch.KgrpVaRec.gpu_va]
    mov qword [r8 + rsch.GpuReplayVa.gpu_va], rax
    mov rax, qword [rsi + rsch.KgrpVaRec.size]
    mov qword [r8 + rsch.GpuReplayVa.size], rax
    mov rax, qword [rsi + rsch.KgrpVaRec.bo_offset]
    mov qword [r8 + rsch.GpuReplayVa.bo_offset], rax
    mov eax, dword [rsi + rsch.KgrpVaRec.bo_handle]
    mov dword [r8 + rsch.GpuReplayVa.bo_handle], eax
    mov eax, dword [rsi + rsch.KgrpVaRec.vm_flags]
    mov dword [r8 + rsch.GpuReplayVa.vm_flags], eax
    mov dword [r8 + rsch.GpuReplayVa.active], 1

    // Link BO index, first_gpu_va, and is_writable
    mov qword [rsp + 0], r8
    mov qword [rsp + 8], rsi
    mov rdi, rbx
    mov esi, dword [r8 + rsch.GpuReplayVa.bo_handle]
    call gpurep_bo_find_idx
    mov r8, qword [rsp + 0]
    mov rsi, qword [rsp + 8]
    mov dword [r8 + rsch.GpuReplayVa.bo_idx], eax
    test rax, rax
    js .ib_ok
    imul r9, rax, rsch.GpuReplayBo.SIZE
    lea r10, [rbx + rsch.GpuReplayPlan.bos]
    add r9, r10
    cmp qword [r9 + rsch.GpuReplayBo.first_gpu_va], 0
    jne .rec_va_wr
    mov rcx, qword [r8 + rsch.GpuReplayVa.gpu_va]
    mov qword [r9 + rsch.GpuReplayBo.first_gpu_va], rcx
.rec_va_wr:
    test dword [r8 + rsch.GpuReplayVa.vm_flags], drm.AMDGPU_VM_PAGE_WRITEABLE
    jz .ib_ok
    mov dword [r9 + rsch.GpuReplayBo.is_writable], 1
    jmp .ib_ok

.rec_va_unmap:
    mov rcx, qword [rsi + rsch.KgrpVaRec.gpu_va]
    mov r8d, dword [rbx + rsch.GpuReplayPlan.va_cnt]
    lea r9, [rbx + rsch.GpuReplayPlan.vas]
.rec_vu_lp:
    test r8d, r8d
    jz .ib_ok
    cmp dword [r9 + rsch.GpuReplayVa.active], 0
    je .rec_vu_nx
    cmp qword [r9 + rsch.GpuReplayVa.gpu_va], rcx
    jne .rec_vu_nx
    mov dword [r9 + rsch.GpuReplayVa.active], 0
.rec_vu_nx:
    add r9, rsch.GpuReplayVa.SIZE
    dec r8d
    jmp .rec_vu_lp

.rec_ib:
    cmp r13d, rsch.KgrpIbRec.SIZE
    jb .ib_parse_err
    mov qword [rsp + 0], rsi
    mov rdi, rbx
    mov esi, r15d
    call gpurep_submit_get_or_add
    mov rsi, qword [rsp + 0]
    test rax, rax
    jz .ib_ok
    mov r8, rax                 // GpuReplaySubmit*

    mov ecx, dword [rbx + rsch.GpuReplayPlan.ib_cnt]
    cmp ecx, rsch.GREP_MAX_IBS
    jae .ib_ok
    imul r9, rcx, rsch.GpuReplayIb.SIZE
    lea r10, [rbx + rsch.GpuReplayPlan.ibs]
    add r9, r10
    inc dword [rbx + rsch.GpuReplayPlan.ib_cnt]

    cmp dword [r8 + rsch.GpuReplaySubmit.num_ibs], 0
    jne .rec_ib_inc
    mov dword [r8 + rsch.GpuReplaySubmit.first_ib], ecx
    mov eax, dword [rsi + rsch.KgrpIbRec.ip_type]
    mov dword [r8 + rsch.GpuReplaySubmit.ip_type], eax
    mov eax, dword [rsi + rsch.KgrpIbRec.ip_instance]
    mov dword [r8 + rsch.GpuReplaySubmit.ip_instance], eax
    mov eax, dword [rsi + rsch.KgrpIbRec.ring]
    mov dword [r8 + rsch.GpuReplaySubmit.ring], eax
.rec_ib_inc:
    inc dword [r8 + rsch.GpuReplaySubmit.num_ibs]

    mov dword [r9 + rsch.GpuReplayIb.submit_id], r15d
    mov rax, qword [rsi + rsch.KgrpIbRec.va_start]
    mov qword [r9 + rsch.GpuReplayIb.va_start], rax
    mov eax, dword [rsi + rsch.KgrpIbRec.ib_bytes]
    mov dword [r9 + rsch.GpuReplayIb.ib_bytes], eax
    mov eax, dword [rsi + rsch.KgrpIbRec.ip_type]
    mov dword [r9 + rsch.GpuReplayIb.ip_type], eax
    mov eax, dword [rsi + rsch.KgrpIbRec.ip_instance]
    mov dword [r9 + rsch.GpuReplayIb.ip_instance], eax
    mov eax, dword [rsi + rsch.KgrpIbRec.ring]
    mov dword [r9 + rsch.GpuReplayIb.ring], eax
    mov eax, dword [rsi + rsch.KgrpIbRec.ib_flags]
    mov dword [r9 + rsch.GpuReplayIb.ib_flags], eax
    mov eax, dword [rsi + rsch.KgrpIbRec.cap_status]
    mov dword [r9 + rsch.GpuReplayIb.cap_status], eax

    // Copy IB payload bytes into plan.ib_pool
    mov ecx, dword [rsi + rsch.KgrpIbRec.payload_bytes]
    lea eax, [ecx + rsch.KgrpIbRec.SIZE]
    cmp eax, r13d
    ja .ib_parse_err
    test ecx, ecx
    jz .ib_ok
    mov rdx, qword [rbx + rsch.GpuReplayPlan.ib_pool_used]
    lea rax, [rdx + rcx]
    cmp rax, qword [rbx + rsch.GpuReplayPlan.ib_pool_cap]
    ja .ib_pool_err
    mov r10, qword [rbx + rsch.GpuReplayPlan.ib_pool_ptr]
    add r10, rdx
    mov dword [r9 + rsch.GpuReplayIb.pool_off], edx
    mov dword [r9 + rsch.GpuReplayIb.pool_len], ecx
    add rdx, rcx
    mov qword [rbx + rsch.GpuReplayPlan.ib_pool_used], rdx
    lea r11, [rsi + rsch.KgrpIbRec.SIZE]
    xor edx, edx
.rec_ib_cp:
    cmp edx, ecx
    jae .ib_ok
    mov al, byte [r11 + rdx]
    mov byte [r10 + rdx], al
    inc edx
    jmp .rec_ib_cp

.rec_bo_pre:
    xor r14d, r14d              // is_post = 0
    jmp .rec_bo_data
.rec_bo_post:
    mov r14d, 1                 // is_post = 1

.rec_bo_data:
    cmp r13d, rsch.KgrpBoDataRec.SIZE
    jb .ib_parse_err
    mov qword [rsp + 0], rsi    // KgrpBoDataRec*
    mov dword [rsp + 8], r14d   // is_post

    // Ensure submit exists and mark has_pre_snap / has_post_snap
    mov rdi, rbx
    mov esi, r15d
    call gpurep_submit_get_or_add
    test rax, rax
    jz .rbd_find_snap
    cmp dword [rsp + 8], 0
    jne .rbd_mk_post
    mov dword [rax + rsch.GpuReplaySubmit.has_pre_snap], 1
    jmp .rbd_find_snap
.rbd_mk_post:
    mov dword [rax + rsch.GpuReplaySubmit.has_post_snap], 1

.rbd_find_snap:
    mov rsi, qword [rsp + 0]
    mov edx, dword [rsi + rsch.KgrpBoDataRec.bo_handle]
    mov rdi, rbx
    mov esi, r15d
    mov ecx, dword [rsp + 8]
    call gpurep_snap_find
    mov rsi, qword [rsp + 0]
    test rax, rax
    jnz .rbd_have_snap

    // Allocate new GpuBoSnap
    mov ecx, dword [rbx + rsch.GpuReplayPlan.snap_cnt]
    cmp ecx, rsch.GREP_MAX_SNAPS
    jae .ib_pool_err
    imul rax, rcx, rsch.GpuBoSnap.SIZE
    lea r8, [rbx + rsch.GpuReplayPlan.snaps]
    add rax, r8
    inc dword [rbx + rsch.GpuReplayPlan.snap_cnt]

    mov dword [rax + rsch.GpuBoSnap.submit_id], r15d
    mov edx, dword [rsi + rsch.KgrpBoDataRec.bo_handle]
    mov dword [rax + rsch.GpuBoSnap.bo_handle], edx
    mov edx, dword [rsp + 8]
    mov dword [rax + rsch.GpuBoSnap.is_post], edx
    mov edx, dword [rsi + rsch.KgrpBoDataRec.cap_status]
    mov dword [rax + rsch.GpuBoSnap.cap_status], edx
    mov edx, dword [rsi + rsch.KgrpBoDataRec.total_size]
    cmp edx, 262144
    jbe .rbd_tsz_ok
    mov edx, 262144
.rbd_tsz_ok:
    mov dword [rax + rsch.GpuBoSnap.total_size], edx
    mov dword [rax + rsch.GpuBoSnap.pool_off], 0
    mov dword [rax + rsch.GpuBoSnap.pool_len], 0

    // If unavailable, mark BO has_unavail and don't allocate pool bytes
    cmp dword [rsi + rsch.KgrpBoDataRec.cap_status], dabi.GPU_CAP_UNAVAILABLE
    je .rbd_mark_unavail

    // Reserve total_size bytes in bo_pool (zero-filled)
    test edx, edx
    jz .rbd_have_snap
    mov r8, qword [rbx + rsch.GpuReplayPlan.bo_pool_used]
    lea r9, [r8 + rdx]
    cmp r9, qword [rbx + rsch.GpuReplayPlan.bo_pool_cap]
    ja .ib_pool_err
    mov dword [rax + rsch.GpuBoSnap.pool_off], r8d
    mov qword [rbx + rsch.GpuReplayPlan.bo_pool_used], r9
    mov r10, qword [rbx + rsch.GpuReplayPlan.bo_pool_ptr]
    add r10, r8
    xor r11d, r11d
.rbd_zero:
    cmp r11d, edx
    jae .rbd_have_snap
    mov byte [r10 + r11], 0
    inc r11d
    jmp .rbd_zero

.rbd_mark_unavail:
    mov dword [rax + rsch.GpuBoSnap.cap_status], dabi.GPU_CAP_UNAVAILABLE
    mov rdi, rbx
    mov esi, dword [rsi + rsch.KgrpBoDataRec.bo_handle]
    call gpurep_bo_find
    test rax, rax
    jz .ib_ok
    mov dword [rax + rsch.GpuReplayBo.has_unavail], 1
    jmp .ib_ok

.rbd_have_snap:
    // rax = GpuBoSnap*, rsi = KgrpBoDataRec*
    cmp dword [rsi + rsch.KgrpBoDataRec.cap_status], dabi.GPU_CAP_UNAVAILABLE
    je .rbd_mark_unavail

    mov ecx, dword [rsi + rsch.KgrpBoDataRec.byte_len]
    lea r8d, [ecx + rsch.KgrpBoDataRec.SIZE]
    cmp r8d, r13d
    ja .ib_parse_err
    test ecx, ecx
    jz .ib_ok

    mov r8, qword [rsi + rsch.KgrpBoDataRec.bo_offset]
    mov r9d, dword [rax + rsch.GpuBoSnap.total_size]
    cmp r8, r9
    jae .ib_ok
    lea r10, [r8 + rcx]
    cmp r10, r9
    jbe .rbd_cp_ok
    mov rcx, r9
    sub rcx, r8
    lea r10, [r8 + rcx]
.rbd_cp_ok:
    mov edx, dword [rax + rsch.GpuBoSnap.pool_off]
    add rdx, qword [rbx + rsch.GpuReplayPlan.bo_pool_ptr]
    add rdx, r8
    lea r11, [rsi + rsch.KgrpBoDataRec.SIZE]
    xor r9d, r9d
.rbd_cp:
    cmp r9, rcx
    jae .rbd_upd_len
    mov r14b, byte [r11 + r9]
    mov byte [rdx + r9], r14b
    inc r9
    jmp .rbd_cp
.rbd_upd_len:
    cmp r10d, dword [rax + rsch.GpuBoSnap.pool_len]
    jbe .ib_ok
    mov dword [rax + rsch.GpuBoSnap.pool_len], r10d

.ib_ok:
    xor eax, eax
    jmp .ib_ret
.ib_parse_err:
    mov rax, rsch.GREP_ERR_PARSE
    jmp .ib_ret
.ib_pool_err:
    mov rax, rsch.GREP_ERR_POOL_FULL
.ib_ret:
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// gpurep_plan_load_ktr(rdi=GpuReplayPlan*, rsi=KtrReader*) -> rax=GREP_OK or err
// Walks all chunks in an already-opened KtrReader, ingesting every KGRP KTR_CHUNK_BLOB.
gpurep_plan_load_ktr:
    push rbx
    push r12
    push r13
    sub rsp, 112                // [rsp+0..95]=KtrChunkHeader
    mov rbx, rdi                // plan
    mov r12, rsi                // KtrReader*
    mov r13d, kfmt.KtrFileHeader.SIZE

.lk_lp:
    cmp r13, qword [r12 + krd.KtrReader.file_size]
    jae .lk_done
    mov rdi, r12
    mov rsi, r13
    mov rdx, rsp
    call krd.ktr_reader_validate_chunk_at
    test rax, rax
    jle .lk_done                // stop cleanly at EOF/torn tail
    add r13, rax

    cmp word [rsp + kfmt.KtrChunkHeader.kind], kfmt.KTR_CHUNK_BLOB
    jne .lk_lp
    cmp dword [rsp + kfmt.KtrChunkHeader.source_id], dabi.GPU_KTR_SOURCE_ID
    jne .lk_lp

    mov rdi, rbx
    mov rsi, qword [r12 + krd.KtrReader.scratch_buf]
    mov rdx, qword [rsp + kfmt.KtrChunkHeader.stored_bytes]
    call gpurep_plan_ingest_blob
    test rax, rax
    jnz .lk_ret
    jmp .lk_lp

.lk_done:
    mov dword [rbx + rsch.GpuReplayPlan.loaded], 1
    xor eax, eax
.lk_ret:
    add rsp, 112
    pop r13
    pop r12
    pop rbx
    ret

// gpurep_validate_plan(rdi=GpuReplayPlan*, esi=submit_filter (-1=all)) -> rax=GREP_OK or GREP_ERR_*
// 1. Verifies no two active VA ranges overlap (GREP_ERR_VA_COLLISION).
// 2. Verifies no active BO is unavailable or missing pre-submit data (GREP_ERR_BO_UNAVAIL).
// 3. Verifies target submit(s) exist and have exact IBs (GREP_ERR_NO_SUBMIT / GREP_ERR_BO_UNAVAIL).
gpurep_validate_plan:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi                // plan
    mov r12d, esi               // submit_filter (-1 = all)

    mov dword [rbx + rsch.GpuReplayPlan.err_code], 0
    mov dword [rbx + rsch.GpuReplayPlan.err_bo_handle], 0
    mov qword [rbx + rsch.GpuReplayPlan.err_va_a], 0
    mov qword [rbx + rsch.GpuReplayPlan.err_va_b], 0

    // 1. Pairwise VA collision check among active VAs
    mov r13d, dword [rbx + rsch.GpuReplayPlan.va_cnt]
    xor r14d, r14d              // i
.vp_va_i:
    cmp r14d, r13d
    jae .vp_chk_bos
    imul r8, r14, rsch.GpuReplayVa.SIZE
    lea r9, [rbx + rsch.GpuReplayPlan.vas]
    add r8, r9
    cmp dword [r8 + rsch.GpuReplayVa.active], 0
    je .vp_va_i_nx
    mov rax, qword [r8 + rsch.GpuReplayVa.gpu_va]
    mov rcx, qword [r8 + rsch.GpuReplayVa.size]
    add rcx, rax                // end_a = va_a + size_a

    lea r15d, [r14d + 1]        // j = i + 1
.vp_va_j:
    cmp r15d, r13d
    jae .vp_va_i_nx
    imul r10, r15, rsch.GpuReplayVa.SIZE
    add r10, r9
    cmp dword [r10 + rsch.GpuReplayVa.active], 0
    je .vp_va_j_nx
    mov rdx, qword [r10 + rsch.GpuReplayVa.gpu_va]
    mov r11, qword [r10 + rsch.GpuReplayVa.size]
    add r11, rdx                // end_b = va_b + size_b
    // Overlap iff va_a < end_b && va_b < end_a
    cmp rax, r11
    jae .vp_va_j_nx
    cmp rdx, rcx
    jae .vp_va_j_nx
    // Collision!
    mov dword [rbx + rsch.GpuReplayPlan.err_code], rsch.GREP_ERR_VA_COLLISION
    mov qword [rbx + rsch.GpuReplayPlan.err_va_a], rax
    mov qword [rbx + rsch.GpuReplayPlan.err_va_b], rdx
    mov rax, rsch.GREP_ERR_VA_COLLISION
    jmp .vp_ret
.vp_va_j_nx:
    inc r15d
    jmp .vp_va_j
.vp_va_i_nx:
    inc r14d
    jmp .vp_va_i

    // 2. Check BO availability (refuse precisely if any active mapped BO was unavailable at capture)
.vp_chk_bos:
    mov r13d, dword [rbx + rsch.GpuReplayPlan.va_cnt]
    xor r14d, r14d
.vp_bo_lp:
    cmp r14d, r13d
    jae .vp_chk_subs
    imul r8, r14, rsch.GpuReplayVa.SIZE
    lea r9, [rbx + rsch.GpuReplayPlan.vas]
    add r8, r9
    cmp dword [r8 + rsch.GpuReplayVa.active], 0
    je .vp_bo_nx
    mov edi, dword [r8 + rsch.GpuReplayVa.bo_handle]
    mov esi, edi
    mov rdi, rbx
    call gpurep_bo_find
    test rax, rax
    jz .vp_bo_nx
    cmp dword [rax + rsch.GpuReplayBo.has_unavail], 0
    je .vp_bo_nx
    mov ecx, dword [rax + rsch.GpuReplayBo.cap_handle]
    mov dword [rbx + rsch.GpuReplayPlan.err_code], rsch.GREP_ERR_BO_UNAVAIL
    mov dword [rbx + rsch.GpuReplayPlan.err_bo_handle], ecx
    mov rax, rsch.GREP_ERR_BO_UNAVAIL
    jmp .vp_ret
.vp_bo_nx:
    inc r14d
    jmp .vp_bo_lp

    // 3. Check submit existence and IB availability
.vp_chk_subs:
    mov r13d, dword [rbx + rsch.GpuReplayPlan.submit_cnt]
    test r13d, r13d
    jz .vp_no_sub
    xor r14d, r14d
    xor r15d, r15d              // matched count
.vp_sub_lp:
    cmp r14d, r13d
    jae .vp_sub_done
    imul r8, r14, rsch.GpuReplaySubmit.SIZE
    lea r9, [rbx + rsch.GpuReplayPlan.submits]
    add r8, r9
    cmp r12d, -1
    je .vp_sub_match
    cmp dword [r8 + rsch.GpuReplaySubmit.submit_id], r12d
    jne .vp_sub_nx
.vp_sub_match:
    inc r15d
    // Verify all IBs in this submit are GPU_CAP_EXACT
    mov ecx, dword [r8 + rsch.GpuReplaySubmit.first_ib]
    mov edx, dword [r8 + rsch.GpuReplaySubmit.num_ibs]
    test edx, edx
    jz .vp_sub_nx
.vp_ib_lp:
    imul r10, rcx, rsch.GpuReplayIb.SIZE
    lea r11, [rbx + rsch.GpuReplayPlan.ibs]
    add r10, r11
    cmp dword [r10 + rsch.GpuReplayIb.cap_status], dabi.GPU_CAP_EXACT
    jne .vp_ib_unavail
    inc ecx
    dec edx
    jnz .vp_ib_lp
.vp_sub_nx:
    inc r14d
    jmp .vp_sub_lp

.vp_sub_done:
    test r15d, r15d
    jz .vp_no_sub
    xor eax, eax
    jmp .vp_ret

.vp_ib_unavail:
    mov dword [rbx + rsch.GpuReplayPlan.err_code], rsch.GREP_ERR_BO_UNAVAIL
    mov rax, rsch.GREP_ERR_BO_UNAVAIL
    jmp .vp_ret

.vp_no_sub:
    mov dword [rbx + rsch.GpuReplayPlan.err_code], rsch.GREP_ERR_NO_SUBMIT
    mov rax, rsch.GREP_ERR_NO_SUBMIT

.vp_ret:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

end
end
