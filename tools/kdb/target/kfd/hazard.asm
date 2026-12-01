// tools/kdb/target/kfd/hazard.asm — Declarative AMDKFD Device/Kernel Hazard Guard
// Pure freestanding x86-64 assembly: zero OS calls, zero heap, 100% offline testable.
// Refuses operations on (gfx_target, kernel_version, op) combinations with recorded
// kernel oops/deadlock hazards documented in docs/kdb/gpu-waves.md.

import "abi.asm" as kabi

if_arch x86
    bits 64
end

// Synthetic hazard op codes (disjoint from KFD_IOC_DBG_TRAP_* 0..31)
KFD_HAZARD_OP_KILL   = 0xFF01
KFD_HAZARD_ANY_GFX   = 0
KFD_HAZARD_VER_ANY   = 0xFFFF

// Rule mitigation flags (KfdHazardRule.flags)
KFD_HAZARD_FLAG_NONE          = 0
KFD_HAZARD_FLAG_UNLESS_ALL_VM = 1   // Mitigated when all KFD GPU nodes have verified VM acquisition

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
    doc_anchor_ptr: u64         // +32  NUL-terminated docs/kdb/gpu-waves.md#<anchor>
end
assert KfdHazardRule.flags == 20
assert KfdHazardRule.summary_ptr == 24
assert KfdHazardRule.doc_anchor_ptr == 32
assert KfdHazardRule.SIZE == 40

KFD_HAZARD_RULE_COUNT = 2

if_arch x86_64
    contract kfd_parse_uname_release
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rdi, r8, r9, flags
        stack_max 0
        stack_net 0
    end

    contract kfd_parse_fdinfo_amdgpu
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 48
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
    byte "NULL dereference in suspend_queues+0x6d8 (CR2=0x88) on gfx1032 (100301) under Linux 7.2.x when not all KFD GPU nodes are VM-acquired", 0
s_haz_gfx1032_doc:
    byte "docs/kdb/gpu-waves.md#kernel-hazard-2-gfx1032-suspend-oops", 0

s_haz_sigkill_sum:
    byte "SIGKILL while KFD DBG_TRAP is active wedges kfd_process_notifier_release / synchronize_srcu under Linux 7.2.x", 0
s_haz_sigkill_doc:
    byte "docs/kdb/gpu-waves.md#kernel-hazard-1-sigkill-deadlock", 0

s_fdi_driver:    byte "drm-driver:"
s_fdi_amdgpu:    byte "amdgpu"
s_fdi_client:    byte "drm-client-id:"
s_fdi_pdev:      byte "drm-pdev:"
s_fdi_pasid:     byte "pasid:"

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

    // Helper: parse single hex nibble from al -> eax = 0..15 or -1
    contract parse_hex_nib
        inputs    rdi
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    parse_hex_nib:
        movzx eax, dil
        cmp al, '0'
        jb .bad
        cmp al, '9'
        jbe .dig
        cmp al, 'a'
        jb .up
        cmp al, 'f'
        ja .bad
        sub eax, 'a' - 10
        ret
    .up:
        cmp al, 'A'
        jb .bad
        cmp al, 'F'
        ja .bad
        sub eax, 'A' - 10
        ret
    .dig:
        sub eax, '0'
        ret
    .bad:
        mov eax, -1
        ret

    // Helper: compare prefix [rdi..rdi+rdx) == [rsi..rsi+rdx) -> eax = 1 if equal else 0
    contract mem_prefix_eq
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r8, flags
        stack_max 0
        stack_net 0
    end
    mem_prefix_eq:
        xor ecx, ecx
    .lp:
        cmp rcx, rdx
        jae .yes
        movzx eax, byte [rdi + rcx]
        movzx r8d, byte [rsi + rcx]
        cmp al, r8b
        jne .no
        inc rcx
        jmp .lp
    .yes:
        mov eax, 1
        ret
    .no:
        xor eax, eax
        ret

    // kfd_parse_fdinfo_amdgpu(buf=rdi, len=rsi, out_loc_id=rdx) -> rax = 1 if valid amdgpu DRM client
    // Parses /proc/<pid>/fdinfo/<fd> text for:
    //   drm-driver:    amdgpu
    //   drm-client-id: <digits>
    //   drm-pdev:      <domain>:<bus>:<dev>.<func>  -> location_id = (bus<<8) | ((dev&31)<<3) | (func&7)
    //   pasid:         <nonzero>
    kfd_parse_fdinfo_amdgpu:
        frame save rbx, r12, r13, r14, r15, align 16
            test rdi, rdi
            jz .fail
            test rsi, rsi
            jz .fail
            mov rbx, rdi                // p = buf
            lea r14, [rdi + rsi]        // end = buf + len
            mov r15, rdx                // out_loc_id
            xor r12d, r12d              // flags: bit0=driver, bit1=client, bit2=pasid, bit3=pdev
            xor r13d, r13d              // parsed location_id

        .line_lp:
            cmp rbx, r14
            jae .finish
            // Find end of current line
            mov r9, rbx
        .eol_lp:
            cmp r9, r14
            jae .eol_found
            cmp byte [r9], 10
            je .eol_found
            inc r9
            jmp .eol_lp
        .eol_found:
            // Line is [rbx .. r9), length = r10
            mov r10, r9
            sub r10, rbx

            // 1. Check "drm-driver:" (11 bytes)
            cmp r10, 11
            jb .chk_pasid
            mov rdi, rbx
            lea rsi, [rel s_fdi_driver]
            mov edx, 11
            call mem_prefix_eq
            test eax, eax
            jz .chk_client
            lea r11, [rbx + 11]
        .drv_ws:
            cmp r11, r9
            jae .next_line
            movzx eax, byte [r11]
            cmp al, ' '
            je .drv_ws_inc
            cmp al, 9
            jne .drv_val
        .drv_ws_inc:
            inc r11
            jmp .drv_ws
        .drv_val:
            mov rax, r9
            sub rax, r11
            cmp rax, 6
            jb .next_line
            mov rdi, r11
            lea rsi, [rel s_fdi_amdgpu]
            mov edx, 6
            call mem_prefix_eq
            test eax, eax
            jz .next_line
            // Ensure next char (if any) is whitespace/CR/end
            lea rcx, [r11 + 6]
            cmp rcx, r9
            jae .drv_ok
            movzx eax, byte [rcx]
            cmp al, ' '
            je .drv_ok
            cmp al, 9
            je .drv_ok
            cmp al, 13
            jne .next_line
        .drv_ok:
            or r12d, 1
            jmp .next_line

        .chk_client:
            // 2. Check "drm-client-id:" (14 bytes)
            cmp r10, 14
            jb .chk_pdev
            mov rdi, rbx
            lea rsi, [rel s_fdi_client]
            mov edx, 14
            call mem_prefix_eq
            test eax, eax
            jz .chk_pdev
            lea r11, [rbx + 14]
        .cli_ws:
            cmp r11, r9
            jae .next_line
            movzx eax, byte [r11]
            cmp al, ' '
            je .cli_ws_inc
            cmp al, 9
            jne .cli_val
        .cli_ws_inc:
            inc r11
            jmp .cli_ws
        .cli_val:
            movzx eax, byte [r11]
            sub al, '0'
            cmp al, 9
            ja .next_line
            or r12d, 2
            jmp .next_line

        .chk_pdev:
            // 3. Check "drm-pdev:" (9 bytes)
            cmp r10, 9
            jb .chk_pasid
            mov rdi, rbx
            lea rsi, [rel s_fdi_pdev]
            mov edx, 9
            call mem_prefix_eq
            test eax, eax
            jz .chk_pasid
            lea r11, [rbx + 9]
        .pd_ws:
            cmp r11, r9
            jae .next_line
            movzx eax, byte [r11]
            cmp al, ' '
            je .pd_ws_inc
            cmp al, 9
            jne .pd_dom
        .pd_ws_inc:
            inc r11
            jmp .pd_ws
        .pd_dom:
            // Skip hex domain digits until ':' (at least 1 hex digit)
            xor ecx, ecx
        .pd_dom_lp:
            cmp r11, r9
            jae .next_line
            movzx edi, byte [r11]
            cmp dil, ':'
            je .pd_dom_end
            call parse_hex_nib
            test eax, eax
            js .next_line
            inc r11
            inc ecx
            cmp ecx, 8
            jbe .pd_dom_lp
            jmp .next_line
        .pd_dom_end:
            test ecx, ecx
            jz .next_line
            inc r11                     // skip ':'
            // Need 7 chars: "bb:dd.f"
            mov rax, r9
            sub rax, r11
            cmp rax, 7
            jb .next_line
            cmp byte [r11 + 2], ':'
            jne .next_line
            cmp byte [r11 + 5], '.'
            jne .next_line
            // bus = hex(r11[0..1])
            movzx edi, byte [r11 + 0]
            call parse_hex_nib
            test eax, eax
            js .next_line
            mov r8d, eax
            shl r8d, 4
            movzx edi, byte [r11 + 1]
            call parse_hex_nib
            test eax, eax
            js .next_line
            or r8d, eax                 // r8d = bus (0..255)
            // dev = hex(r11[3..4])
            movzx edi, byte [r11 + 3]
            call parse_hex_nib
            test eax, eax
            js .next_line
            mov ecx, eax
            shl ecx, 4
            movzx edi, byte [r11 + 4]
            call parse_hex_nib
            test eax, eax
            js .next_line
            or ecx, eax                 // ecx = dev
            // func = hex(r11[6])
            movzx edi, byte [r11 + 6]
            call parse_hex_nib
            test eax, eax
            js .next_line
            // location_id = (bus << 8) | ((dev & 0x1F) << 3) | (func & 7)
            shl r8d, 8
            and ecx, 0x1F
            shl ecx, 3
            or r8d, ecx
            and eax, 7
            or r8d, eax
            mov r13d, r8d
            or r12d, 8
            jmp .next_line

        .chk_pasid:
            // 4. Check "pasid:" (6 bytes)
            cmp r10, 6
            jb .next_line
            mov rdi, rbx
            lea rsi, [rel s_fdi_pasid]
            mov edx, 6
            call mem_prefix_eq
            test eax, eax
            jz .next_line
            lea r11, [rbx + 6]
        .pa_ws:
            cmp r11, r9
            jae .next_line
            movzx eax, byte [r11]
            cmp al, ' '
            je .pa_ws_inc
            cmp al, 9
            jne .pa_num
        .pa_ws_inc:
            inc r11
            jmp .pa_ws
        .pa_num:
            xor ecx, ecx
        .pa_lp:
            cmp r11, r9
            jae .pa_end
            movzx eax, byte [r11]
            sub al, '0'
            cmp al, 9
            ja .pa_end
            imul ecx, ecx, 10
            movzx edx, al
            add ecx, edx
            inc r11
            jmp .pa_lp
        .pa_end:
            test ecx, ecx
            jz .next_line
            or r12d, 4

        .next_line:
            mov rbx, r9
            cmp rbx, r14
            jae .finish
            inc rbx                     // skip '\n'
            jmp .line_lp

        .finish:
            cmp r12d, 0x0F
            jne .fail
            test r15, r15
            jz .ret_ok
            mov dword [r15], r13d
        .ret_ok:
            mov eax, 1
            jmp .done
        .fail:
            xor eax, eax
        .done:
        end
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
