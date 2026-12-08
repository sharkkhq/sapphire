// tools/defogger/target/kfd/hazard.asm — Declarative AMDKFD Device/Kernel Hazard Guard
// Pure freestanding x86-64 assembly: zero OS calls, zero heap, 100% offline testable.
// Refuses operations on (gfx_target, kernel_version, op) combinations with recorded
// kernel oops/deadlock hazards documented in docs/defogger/gpu-waves.md.

import "defogger/target/kfd/abi.asm" as kabi

if_arch x86
    bits 64
end

// Synthetic hazard op codes (disjoint from KFD_IOC_DBG_TRAP_* 0..31)
KFD_HAZARD_OP_KILL     = 0xFF01
KFD_HAZARD_OP_GPU_SPM  = 0xFF02
KFD_HAZARD_OP_GPU_SQTT = 0xFF03
KFD_HAZARD_ANY_GFX     = 0
KFD_HAZARD_VER_ANY     = 0xFFFF

// Rule mitigation flags (KfdHazardRule.flags)
KFD_HAZARD_FLAG_NONE                  = 0
KFD_HAZARD_FLAG_UNLESS_ALL_VM         = 1   // Mitigated when all KFD GPU nodes have verified VM acquisition
KFD_HAZARD_FLAG_UNLESS_VMID_NONDISPLAY = 2  // Mitigated when VMID reserved on same VM + non-display GPU + ACK (issue #4)

// Context bit passed in r9[48] to kfd_check_session_hazard
KFD_HAZARD_CTX_ALL_VM_BIT     = 48
KFD_HAZARD_CTX_ALL_VM_MASK    = 1 << 48

// Target GFX IDs from KFD GET_DEVICE_SNAPSHOT (gfx_target_version)
KFD_GFX_TARGET_1032  = 100301   // Navi 22 / RX 6700 XT (advertised as 100301 on Linux 7.2.15)
KFD_GFX_TARGET_1036  = 100306   // Raphael 610M

// Parsed Linux kernel release version (from utsname.release, e.g. "7.2.15-4-omarchy")
struct KfdKernelVer
    major:  u32                 // +0
    minor:  u32                 // +4
    patch:  u32                 // +8
    valid:  u32                 // +12  1 if parsed cleanly, 0 otherwise
end
assert KfdKernelVer.SIZE == 16

// Declarative hazard table entry (40 bytes)
struct KfdHazardRule
    gfx_target:     u32         // +0   exact gfx_target_version, or 0 = any GPU
    op:             u32         // +4   KFD_IOC_DBG_TRAP_* or KFD_HAZARD_OP_*
    min_major:      u16         // +8
    min_minor:      u16         // +10
    min_patch:      u16         // +12
    max_major:      u16         // +14
    max_minor:      u16         // +16
    max_patch:      u16         // +18
    flags:          u32         // +20  KFD_HAZARD_FLAG_*
    summary_ptr:    u64         // +24  NUL-terminated human-readable hazard summary
    doc_anchor_ptr: u64         // +32  NUL-terminated docs/defogger/gpu-waves.md#<anchor>
end
assert KfdHazardRule.flags == 20
assert KfdHazardRule.summary_ptr == 24
assert KfdHazardRule.doc_anchor_ptr == 32
assert KfdHazardRule.SIZE == 40

KFD_HAZARD_RULE_COUNT = 4

if_arch x86_64
    contract kfd_parse_uname_release
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rdi, r8, r9, flags
        stack_max 0
        stack_net 0
    end

    contract kfd_verify_observed_vms
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  r9, r10, r11, flags
        stack_max 0
        stack_net 0
    end

    contract kfd_check_hazard
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r8, r9, r10, r11, flags
        stack_max 0
        stack_net 0
    end

    contract kfd_find_device_gfx_target
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r8, flags
        stack_max 0
        stack_net 0
    end

    contract kfd_check_session_hazard
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 96
        stack_net 0
    end
end

region rodata, align=8
s_haz_gfx1032_sum:
    byte "NULL dereference in suspend_queues+0x6d8 (CR2=0x88) on gfx1032 (100301) under Linux 7.2.x without complete ptrace-observed ACQUIRE_VM on all KFD GPU nodes", 0
s_haz_gfx1032_doc:
    byte "docs/defogger/gpu-waves.md#kernel-hazard-2-gfx1032-suspend-oops", 0

s_haz_sigkill_sum:
    byte "SIGKILL while KFD DBG_TRAP is active wedges kfd_process_notifier_release / synchronize_srcu under Linux 7.2.x", 0
s_haz_sigkill_doc:
    byte "docs/defogger/gpu-waves.md#kernel-hazard-1-sigkill-deadlock", 0

s_haz_spm_sum:
    byte "RLC SPM ring DMA writes land in kernel VMID 0 (hang + failed mode1 reset -62) without AMDGPU_VM_OP_RESERVE_VMID on same VM, Mesa-ordered teardown, and non-display GPU (issue #4)", 0
s_haz_spm_doc:
    byte "docs/defogger/gpu-perf.md#vmid-routing-root-cause-issue-4", 0

s_haz_sqtt_sum:
    byte "SQTT thread trace requires AMDGPU_VM_OP_RESERVE_VMID on same VM, non-display GPU, and Mesa-ordered FINISH_DONE/BUSY teardown (issue #4)", 0
s_haz_sqtt_doc:
    byte "docs/defogger/gpu-perf.md#vmid-routing-root-cause-issue-4", 0

align 8
kfd_hazard_table:
    // Rule 0: gfx1032 (100301) + SUSPEND_QUEUES on Linux 7.2.x unless all KFD GPU nodes are VM-acquired
    dword KFD_GFX_TARGET_1032
    dword kabi.KFD_IOC_DBG_TRAP_SUSPEND_QUEUES
    word  7, 2, 0
    word  7, 2, KFD_HAZARD_VER_ANY
    dword KFD_HAZARD_FLAG_UNLESS_ALL_VM
    qword s_haz_gfx1032_sum
    qword s_haz_gfx1032_doc

    // Rule 1: any GPU + SIGKILL while DBG_TRAP enabled on Linux 7.2.x
    dword KFD_HAZARD_ANY_GFX
    dword KFD_HAZARD_OP_KILL
    word  7, 2, 0
    word  7, 2, KFD_HAZARD_VER_ANY
    dword KFD_HAZARD_FLAG_NONE
    qword s_haz_sigkill_sum
    qword s_haz_sigkill_doc

    // Rule 2: any GPU + live RLC SPM profiling on Linux <= 7.2.x unless VMID reserved + non-display GPU (issue #4)
    dword KFD_HAZARD_ANY_GFX
    dword KFD_HAZARD_OP_GPU_SPM
    word  0, 0, 0
    word  7, 2, KFD_HAZARD_VER_ANY
    dword KFD_HAZARD_FLAG_UNLESS_VMID_NONDISPLAY
    qword s_haz_spm_sum
    qword s_haz_spm_doc

    // Rule 3: any GPU + live SQTT profiling on Linux <= 7.2.x unless VMID reserved + non-display GPU (issue #4)
    dword KFD_HAZARD_ANY_GFX
    dword KFD_HAZARD_OP_GPU_SQTT
    word  0, 0, 0
    word  7, 2, KFD_HAZARD_VER_ANY
    dword KFD_HAZARD_FLAG_UNLESS_VMID_NONDISPLAY
    qword s_haz_sqtt_sum
    qword s_haz_sqtt_doc
end

region text, align=16
if_arch x86_64

    // kfd_parse_uname_release(cstr=rdi, out_ver=rsi) -> rax = 1 if valid else 0
    // Parses "<major>.<minor>[.<patch>]..." (digits stopped by non-digit).
    kfd_parse_uname_release:
        mov qword [rsi + 0], 0
        mov qword [rsi + 8], 0
        test rdi, rdi
        jz .fail

        // Parse major (at least 1 digit)
        xor eax, eax
        xor r8d, r8d                    // digit count
    .maj_lp:
        movzx ecx, byte [rdi]
        sub cl, '0'
        cmp cl, 9
        ja .maj_end
        imul eax, eax, 10
        movzx edx, cl
        add eax, edx
        inc rdi
        inc r8d
        cmp r8d, 6
        jb .maj_lp
    .maj_end:
        test r8d, r8d
        jz .fail
        cmp byte [rdi], '.'
        jne .fail
        mov dword [rsi + KfdKernelVer.major], eax
        inc rdi

        // Parse minor (at least 1 digit)
        xor eax, eax
        xor r8d, r8d
    .min_lp:
        movzx ecx, byte [rdi]
        sub cl, '0'
        cmp cl, 9
        ja .min_end
        imul eax, eax, 10
        movzx edx, cl
        add eax, edx
        inc rdi
        inc r8d
        cmp r8d, 6
        jb .min_lp
    .min_end:
        test r8d, r8d
        jz .fail
        mov dword [rsi + KfdKernelVer.minor], eax

        // Optional ".<patch>"
        cmp byte [rdi], '.'
        jne .ok_no_patch
        inc rdi
        xor eax, eax
        xor r8d, r8d
    .pat_lp:
        movzx ecx, byte [rdi]
        sub cl, '0'
        cmp cl, 9
        ja .pat_end
        imul eax, eax, 10
        movzx edx, cl
        add eax, edx
        inc rdi
        inc r8d
        cmp r8d, 6
        jb .pat_lp
    .pat_end:
        test r8d, r8d
        jz .ok_no_patch
        mov dword [rsi + KfdKernelVer.patch], eax
    .ok_no_patch:
        mov dword [rsi + KfdKernelVer.valid], 1
        mov eax, 1
        ret
    .fail:
        xor eax, eax
        ret

    // kfd_verify_observed_vms(devices=rdi, dev_count=rsi, acq_ids=rdx, acq_count=rcx, obs_complete=r8) -> rax = 1 or 0
    // Sound verification: returns 1 ONLY when obs_complete != 0 (traced since before first /dev/kfd open),
    // dev_count > 0, and every device in devices[0..dev_count-1] has its gpu_id in acq_ids[0..acq_count-1]
    // (positively observed AMDKFD_IOC_ACQUIRE_VM syscall exit == 0). Fails closed otherwise.
    kfd_verify_observed_vms:
        test r8d, r8d
        jz .unverified
        test esi, esi
        jz .unverified
        cmp esi, 8
        ja .unverified
        test ecx, ecx
        jz .unverified
        cmp ecx, 8
        ja .unverified
        test rdi, rdi
        jz .unverified
        test rdx, rdx
        jz .unverified

        xor r9d, r9d                    // dev index i = 0
    .dev_lp:
        cmp r9d, esi
        jae .verified
        mov r10, r9
        shl r10, 7                      // * KfdDbgDeviceInfoEntry.SIZE (128)
        mov r11d, dword [rdi + r10 + kabi.KfdDbgDeviceInfoEntry.gpu_id]
        test r11d, r11d
        jz .unverified

        xor r10d, r10d                  // acq index j = 0
    .acq_lp:
        cmp r10d, ecx
        jae .unverified                 // missing gpu_id -> fail closed
        cmp dword [rdx + r10 * 4], r11d
        je .dev_ok
        inc r10d
        jmp .acq_lp
    .dev_ok:
        inc r9d
        jmp .dev_lp
    .verified:
        mov eax, 1
        ret
    .unverified:
        xor eax, eax
        ret

    // kfd_check_hazard(ver=rdi, gfx_target=rsi, op=rdx) -> rax = KfdHazardRule* or 0
    kfd_check_hazard:
        test rdi, rdi
        jz .none
        cmp dword [rdi + KfdKernelVer.valid], 0
        je .none

        // Pack ver as u64: (major << 32) | (minor << 16) | patch
        mov eax, dword [rdi + KfdKernelVer.major]
        cmp eax, 0xFFFF
        jbe .m_ok
        mov eax, 0xFFFF
    .m_ok:
        shl rax, 32
        mov ecx, dword [rdi + KfdKernelVer.minor]
        cmp ecx, 0xFFFF
        jbe .n_ok
        mov ecx, 0xFFFF
    .n_ok:
        shl rcx, 16
        or rax, rcx
        mov ecx, dword [rdi + KfdKernelVer.patch]
        cmp ecx, 0xFFFF
        jbe .p_ok
        mov ecx, 0xFFFF
    .p_ok:
        or rax, rcx
        mov r8, rax                     // packed_ver

        lea r9, [rel kfd_hazard_table]
        xor r10d, r10d                  // i = 0
    .lp:
        cmp r10d, KFD_HAZARD_RULE_COUNT
        jae .none

        // Check op
        cmp dword [r9 + KfdHazardRule.op], edx
        jne .next

        // Check gfx_target (0 = wildcard)
        mov ecx, dword [r9 + KfdHazardRule.gfx_target]
        test ecx, ecx
        jz .chk_ver
        cmp ecx, esi
        jne .next

    .chk_ver:
        // Pack min_ver
        movzx rax, word [r9 + KfdHazardRule.min_major]
        shl rax, 32
        movzx rcx, word [r9 + KfdHazardRule.min_minor]
        shl rcx, 16
        or rax, rcx
        movzx rcx, word [r9 + KfdHazardRule.min_patch]
        or rax, rcx
        cmp r8, rax
        jb .next

        // Pack max_ver
        movzx rax, word [r9 + KfdHazardRule.max_major]
        shl rax, 32
        movzx rcx, word [r9 + KfdHazardRule.max_minor]
        shl rcx, 16
        or rax, rcx
        movzx rcx, word [r9 + KfdHazardRule.max_patch]
        or rax, rcx
        cmp r8, rax
        ja .next

        mov rax, r9
        ret

    .next:
        add r9, KfdHazardRule.SIZE
        inc r10d
        jmp .lp

    .none:
        xor eax, eax
        ret

    // kfd_find_device_gfx_target(devices=rdi, dev_count=rsi, gpu_id=rdx) -> rax = gfx_target_version or 0
    kfd_find_device_gfx_target:
        xor ecx, ecx
    .lp:
        cmp ecx, esi
        jae .not_found
        mov r8, rcx
        shl r8, 7                       // * KfdDbgDeviceInfoEntry.SIZE (128)
        cmp dword [rdi + r8 + kabi.KfdDbgDeviceInfoEntry.gpu_id], edx
        je .found
        inc ecx
        jmp .lp
    .found:
        mov eax, dword [rdi + r8 + kabi.KfdDbgDeviceInfoEntry.gfx_target_version]
        ret
    .not_found:
        xor eax, eax
        ret

    // kfd_check_session_hazard(ver=rdi, devices=rsi, dev_count=rdx, queues=rcx, queue_count=r8, qid_and_op=r9) -> rax = KfdHazardRule* or 0
    // qid_and_op:
    //   bits 31:0  = target queue_id (0xFFFFFFFF = all)
    //   bits 47:32 = hazard op
    //   bit  48    = KFD_HAZARD_CTX_ALL_VM_BIT (1 if all KFD GPU nodes have verified VM acquisition)
    kfd_check_session_hazard:
        frame save rbx, r12, r13, r14, r15, locals(ver_ptr: u64, devs_ptr: u64, dev_cnt: u32, q_cnt: u32, tgt_qid: u32, haz_op: u32, all_vm: u32), align 16
            mov [rsp + frame.ver_ptr], rdi
            mov [rsp + frame.devs_ptr], rsi
            mov dword [rsp + frame.dev_cnt], edx
            mov r12, rcx                // queues
            mov dword [rsp + frame.q_cnt], r8d
            mov dword [rsp + frame.tgt_qid], r9d
            mov rax, r9
            shr rax, 32
            mov ecx, eax
            and ecx, 0xFFFF
            mov dword [rsp + frame.haz_op], ecx
            shr eax, 16
            and eax, 1
            mov dword [rsp + frame.all_vm], eax

            xor ebx, ebx                // qi = 0
        .q_lp:
            cmp ebx, dword [rsp + frame.q_cnt]
            jae .none
            mov r13, rbx
            shl r13, 6                  // * KfdQueueSnapshotEntry.SIZE (64)
            lea r14, [r12 + r13]

            mov eax, dword [rsp + frame.tgt_qid]
            cmp eax, 0xFFFFFFFF
            je .match_q
            cmp eax, dword [r14 + kabi.KfdQueueSnapshotEntry.queue_id]
            jne .q_next

        .match_q:
            mov rdi, [rsp + frame.devs_ptr]
            mov esi, dword [rsp + frame.dev_cnt]
            mov edx, dword [r14 + kabi.KfdQueueSnapshotEntry.gpu_id]
            call kfd_find_device_gfx_target
            test eax, eax
            jz .q_next

            mov rdi, [rsp + frame.ver_ptr]
            mov esi, eax                // gfx_target
            mov edx, dword [rsp + frame.haz_op]
            call kfd_check_hazard
            test rax, rax
            jz .q_next

            // Narrowed hazard mitigation: if rule has KFD_HAZARD_FLAG_UNLESS_ALL_VM and all_vm==1, allow
            test dword [rax + KfdHazardRule.flags], KFD_HAZARD_FLAG_UNLESS_ALL_VM
            jz .done
            cmp dword [rsp + frame.all_vm], 0
            je .done

        .q_next:
            inc ebx
            jmp .q_lp

        .none:
            xor eax, eax
        .done:
        end
        ret
end
end
