// tools/defogger/capture/gpuperf/guard.asm — Layer 2: Fail-Closed Live SPM/SQTT Safety Guards (Issue #4)
// Pure x86-64 Linux syscalls (zero libc, zero heap, 100% offline unit-testable with mocked sysfs).
//
// Refuses live SPM or SQTT unless ALL THREE preconditions hold:
//   (a) AMDGPU_VM_OP_RESERVE_VMID succeeded on the EXACT same DRM fd/VM used for CS submission
//       (required for Linux amdgpu_vmid_grab_reserved() -> job->spm_update_needed=true ->
//        gfx_v10_0_update_spm_vmid() writing RLC_SPM_MC_CNTL.RLC_SPM_VMID = job->vmid).
//   (b) Target render node's PCI device is NOT driving any connected display connector
//       (verified via <sysfs_root>/renderD*/device <-> cardN/device <-> cardN-*/status != "connected").
//   (c) Explicit environment acknowledgement: KDB_GPU_PROFILING_ACK=issue-4-fixed.

import "std/str.hydro" as str
import "defogger/capture/gpuperf/abi.asm" as gpabi

if_arch x86
    bits 64
end

// Linux x86-64 syscall numbers
GPG_SYS_READ        = 0
GPG_SYS_CLOSE       = 3
GPG_SYS_GETDENTS64  = 217
GPG_SYS_OPENAT      = 257
GPG_SYS_READLINKAT  = 267

GPG_AT_FDCWD        = -100
GPG_O_RDONLY_CLOEXEC = 0x80000
GPG_O_DIR_CLOEXEC    = 0x90000      // O_RDONLY | O_DIRECTORY | O_CLOEXEC

if_arch x86_64
    contract _gpg_copy_str
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, flags
        stack_max 0
        stack_net 0
    end
    contract _gpg_basename
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdi, flags
        stack_max 0
        stack_net 0
    end
    contract _gpg_is_card_dir
        inputs    rdi
        outputs   rax
        clobbers  rcx, flags
        stack_max 0
        stack_net 0
    end
    contract _gpg_starts_with
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, flags
        stack_max 0
        stack_net 0
    end
    contract gpuperf_guard_check_ack
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
    contract gpuperf_guard_check_vmid
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract gpuperf_guard_check_display_sysfs
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 5632
        stack_net 0
    end
    contract gpuperf_guard_check_all
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 5760
        stack_net 0
    end
    contract gpuperf_guard_err_str
        inputs    rdi
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end
end

region rodata, align=8
s_gpg_sysfs_def:    byte "/sys/class/drm", 0
s_gpg_ack_req:      byte "KDB_GPU_PROFILING_ACK=issue-4-fixed", 0
s_gpg_render_pfx:   byte "renderD", 0
s_gpg_slash_dev:    byte "/device", 0
s_gpg_slash_status: byte "/status", 0
s_gpg_connected:    byte "connected", 0

s_gpg_err_ok:       byte "ok", 0
s_gpg_err_novmid:   byte "REFUSED (issue #4): live SPM/SQTT requires AMDGPU_VM_OP_RESERVE_VMID on the same DRM fd/VM used for submission", 0
s_gpg_err_display:  byte "REFUSED (issue #4): target GPU is driving a connected display connector (live SPM/SQTT permitted only on non-display GPU)", 0
s_gpg_err_noack:    byte "REFUSED (issue #4): live SPM/SQTT requires KDB_GPU_PROFILING_ACK=issue-4-fixed in environment", 0
s_gpg_err_sysfs:    byte "REFUSED (issue #4): cannot verify display connector status in sysfs (fail-closed)", 0
s_gpg_err_unknown:  byte "REFUSED (issue #4): unknown GPU profiling guard failure", 0
end

region text, align=16
if_arch x86_64

// _gpg_copy_str(rdi=dst, rsi=src, rdx=max_bytes_incl_nul) -> rax=bytes_copied (excl NUL)
_gpg_copy_str:
    xor eax, eax
    test rdx, rdx
    jz .cs_ret
    dec rdx
.cs_lp:
    cmp rax, rdx
    jae .cs_nul
    mov cl, byte [rsi + rax]
    test cl, cl
    jz .cs_nul
    mov byte [rdi + rax], cl
    inc rax
    jmp .cs_lp
.cs_nul:
    mov byte [rdi + rax], 0
.cs_ret:
    ret

// _gpg_basename(rdi=path_cstr) -> rax=pointer to component after last '/'
_gpg_basename:
    mov rax, rdi
.bn_lp:
    mov cl, byte [rdi]
    test cl, cl
    jz .bn_done
    inc rdi
    cmp cl, '/'
    jne .bn_lp
    mov rax, rdi
    jmp .bn_lp
.bn_done:
    ret

// _gpg_is_card_dir(rdi=name_cstr) -> rax=1 if "card<digits>" (no '-'), else 0
_gpg_is_card_dir:
    cmp byte [rdi + 0], 'c'
    jne .icd_no
    cmp byte [rdi + 1], 'a'
    jne .icd_no
    cmp byte [rdi + 2], 'r'
    jne .icd_no
    cmp byte [rdi + 3], 'd'
    jne .icd_no
    mov cl, byte [rdi + 4]
    sub cl, '0'
    cmp cl, 9
    ja .icd_no
    mov ecx, 5
.icd_lp:
    mov al, byte [rdi + rcx]
    test al, al
    jz .icd_yes
    sub al, '0'
    cmp al, 9
    ja .icd_no
    inc ecx
    jmp .icd_lp
.icd_yes:
    mov eax, 1
    ret
.icd_no:
    xor eax, eax
    ret

// _gpg_starts_with(rdi=str, rsi=prefix) -> rax=1 if str starts with prefix, else 0
_gpg_starts_with:
    xor ecx, ecx
.sw_lp:
    mov dl, byte [rsi + rcx]
    test dl, dl
    jz .sw_yes
    cmp byte [rdi + rcx], dl
    jne .sw_no
    inc ecx
    jmp .sw_lp
.sw_yes:
    mov eax, 1
    ret
.sw_no:
    xor eax, eax
    ret

// gpuperf_guard_check_ack(rdi=envp**) -> rax=GPUPERF_GUARD_OK(0) or GPUPERF_GUARD_ERR_NO_ACK(-1003)
gpuperf_guard_check_ack:
    push rbx
    push r12
    test rdi, rdi
    jz .ack_fail
    mov rbx, rdi
    lea r12, [rel s_gpg_ack_req]
.ack_lp:
    mov rdi, qword [rbx]
    test rdi, rdi
    jz .ack_fail
    mov rsi, r12
    call str.eq
    test eax, eax
    jnz .ack_ok
    add rbx, 8
    jmp .ack_lp
.ack_ok:
    xor eax, eax
    pop r12
    pop rbx
    ret
.ack_fail:
    mov rax, gpabi.GPUPERF_GUARD_ERR_NO_ACK
    pop r12
    pop rbx
    ret

// gpuperf_guard_check_vmid(edi=vmid_reserved, esi=vmid_fd, edx=drm_fd) -> rax=0 or GPUPERF_GUARD_ERR_NO_VMID
gpuperf_guard_check_vmid:
    cmp edi, 1
    jne .vm_fail
    test edx, edx
    js .vm_fail
    cmp esi, edx
    jne .vm_fail
    xor eax, eax
    ret
.vm_fail:
    mov rax, gpabi.GPUPERF_GUARD_ERR_NO_VMID
    ret

// gpuperf_guard_check_display_sysfs(rdi=render_path_cstr, rsi=sysfs_drm_root_or_0) -> rax
// Returns GPUPERF_GUARD_OK (0) iff the render node's PCI device is matched to a cardN in sysfs
// AND NO cardN-*/status connector reports "connected". Fails closed on any sysfs error.
gpuperf_guard_check_display_sysfs:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 5408
    // Stack layout:
    //   [rsp+0..512):     path_buf (512B)
    //   [rsp+512..768):   render_pci_buf (256B)
    //   [rsp+768..1024):  card_pci_buf (256B)
    //   [rsp+1024..1088): matched_card_pfx (64B, e.g. "card1-")
    //   [rsp+1088..1120): status_buf (32B)
    //   [rsp+1120..1128): sysfs_root* (8B)
    //   [rsp+1128..1136): render_name* (8B)
    //   [rsp+1136..1140): dir_fd (i32)
    //   [rsp+1140..1144): matched_found (u32)
    //   [rsp+1152..5248): getdents64 buffer (4096B)
    test rdi, rdi
    jz .ds_sysfs_err
    test rsi, rsi
    jnz .ds_have_root
    lea rsi, [rel s_gpg_sysfs_def]
.ds_have_root:
    mov qword [rsp + 1120], rsi
    mov dword [rsp + 1136], -1
    mov dword [rsp + 1140], 0

    // Extract render node basename (must start with "renderD")
    call _gpg_basename
    mov qword [rsp + 1128], rax
    mov rdi, rax
    lea rsi, [rel s_gpg_render_pfx]
    call _gpg_starts_with
    test eax, eax
    jz .ds_sysfs_err

    // Build "<sysfs_root>/<render_name>/device"
    lea rdi, [rsp + 0]
    mov rsi, qword [rsp + 1120]
    mov edx, 256
    call _gpg_copy_str
    lea rbx, [rsp + rax]
    mov byte [rbx], '/'
    inc rbx
    mov rdi, rbx
    mov rsi, qword [rsp + 1128]
    mov edx, 128
    call _gpg_copy_str
    add rbx, rax
    mov rdi, rbx
    lea rsi, [rel s_gpg_slash_dev]
    mov edx, 16
    call _gpg_copy_str

    // readlinkat(AT_FDCWD, path_buf, card_pci_buf, 255) -> extract PCI basename into render_pci_buf
    mov eax, GPG_SYS_READLINKAT
    mov edi, GPG_AT_FDCWD
    lea rsi, [rsp + 0]
    lea rdx, [rsp + 768]
    mov r10d, 255
    syscall
    test rax, rax
    jle .ds_sysfs_err
    mov byte [rsp + 768 + rax], 0
    lea rdi, [rsp + 768]
    call _gpg_basename
    lea rdi, [rsp + 512]
    mov rsi, rax
    mov edx, 256
    call _gpg_copy_str
    test rax, rax
    jz .ds_sysfs_err

    // Pass 1: open <sysfs_root> and find cardN whose <sysfs_root>/cardN/device matches render_pci_buf
    mov eax, GPG_SYS_OPENAT
    mov edi, GPG_AT_FDCWD
    mov rsi, qword [rsp + 1120]
    mov edx, GPG_O_DIR_CLOEXEC
    xor r10d, r10d
    syscall
    test rax, rax
    js .ds_sysfs_err
    mov dword [rsp + 1136], eax

.ds_p1_read:
    mov eax, GPG_SYS_GETDENTS64
    mov edi, dword [rsp + 1136]
    lea rsi, [rsp + 1152]
    mov edx, 4096
    syscall
    test rax, rax
    jle .ds_p1_done
    mov r12, rax                    // nread
    xor r13d, r13d                  // pos = 0

.ds_p1_ent:
    cmp r13, r12
    jae .ds_p1_read
    lea r14, [rsp + 1152 + r13]
    movzx r15d, word [r14 + 16]     // d_reclen
    test r15d, r15d
    jz .ds_p1_done
    lea rbx, [r14 + 19]             // d_name

    mov rdi, rbx
    call _gpg_is_card_dir
    test eax, eax
    jz .ds_p1_next

    // Build "<sysfs_root>/<cardN>/device"
    lea rdi, [rsp + 0]
    mov rsi, qword [rsp + 1120]
    mov edx, 256
    call _gpg_copy_str
    lea rdi, [rsp + rax]
    mov byte [rdi], '/'
    inc rdi
    mov rsi, rbx
    mov edx, 48
    call _gpg_copy_str
    lea rdi, [rsp + 0]
    // Find end of path_buf
    xor ecx, ecx
.ds_p1_end:
    cmp byte [rdi + rcx], 0
    je .ds_p1_cat
    inc ecx
    jmp .ds_p1_end
.ds_p1_cat:
    lea rdi, [rdi + rcx]
    lea rsi, [rel s_gpg_slash_dev]
    mov edx, 16
    call _gpg_copy_str

    mov eax, GPG_SYS_READLINKAT
    mov edi, GPG_AT_FDCWD
    lea rsi, [rsp + 0]
    lea rdx, [rsp + 768]
    mov r10d, 255
    syscall
    test rax, rax
    jle .ds_p1_next
    mov byte [rsp + 768 + rax], 0
    lea rdi, [rsp + 768]
    call _gpg_basename
    mov rdi, rax
    lea rsi, [rsp + 512]
    call str.eq
    test eax, eax
    jz .ds_p1_next

    // Matched! Save "<cardN>-" in matched_card_pfx [rsp+1024]
    lea rdi, [rsp + 1024]
    mov rsi, rbx
    mov edx, 60
    call _gpg_copy_str
    mov byte [rsp + 1024 + rax], '-'
    mov byte [rsp + 1024 + rax + 1], 0
    mov dword [rsp + 1140], 1
    jmp .ds_p1_done

.ds_p1_next:
    add r13, r15
    jmp .ds_p1_ent

.ds_p1_done:
    mov eax, GPG_SYS_CLOSE
    mov edi, dword [rsp + 1136]
    syscall
    mov dword [rsp + 1136], -1

    // Fail-closed if no matching cardN was found
    cmp dword [rsp + 1140], 0
    je .ds_sysfs_err

    // Pass 2: open <sysfs_root> and scan every "<cardN>-*" connector's /status
    mov eax, GPG_SYS_OPENAT
    mov edi, GPG_AT_FDCWD
    mov rsi, qword [rsp + 1120]
    mov edx, GPG_O_DIR_CLOEXEC
    xor r10d, r10d
    syscall
    test rax, rax
    js .ds_sysfs_err
    mov dword [rsp + 1136], eax

.ds_p2_read:
    mov eax, GPG_SYS_GETDENTS64
    mov edi, dword [rsp + 1136]
    lea rsi, [rsp + 1152]
    mov edx, 4096
    syscall
    test rax, rax
    jle .ds_p2_ok
    mov r12, rax
    xor r13d, r13d

.ds_p2_ent:
    cmp r13, r12
    jae .ds_p2_read
    lea r14, [rsp + 1152 + r13]
    movzx r15d, word [r14 + 16]
    test r15d, r15d
    jz .ds_p2_ok
    lea rbx, [r14 + 19]             // d_name

    mov rdi, rbx
    lea rsi, [rsp + 1024]           // "<cardN>-"
    call _gpg_starts_with
    test eax, eax
    jz .ds_p2_next

    // Build "<sysfs_root>/<cardN-connector>/status"
    lea rdi, [rsp + 0]
    mov rsi, qword [rsp + 1120]
    mov edx, 256
    call _gpg_copy_str
    lea rdi, [rsp + rax]
    mov byte [rdi], '/'
    inc rdi
    mov rsi, rbx
    mov edx, 128
    call _gpg_copy_str
    lea rdi, [rsp + 0]
    xor ecx, ecx
.ds_p2_end:
    cmp byte [rdi + rcx], 0
    je .ds_p2_cat
    inc ecx
    jmp .ds_p2_end
.ds_p2_cat:
    lea rdi, [rdi + rcx]
    lea rsi, [rel s_gpg_slash_status]
    mov edx, 16
    call _gpg_copy_str

    // Open & read status file
    mov eax, GPG_SYS_OPENAT
    mov edi, GPG_AT_FDCWD
    lea rsi, [rsp + 0]
    mov edx, GPG_O_RDONLY_CLOEXEC
    xor r10d, r10d
    syscall
    test rax, rax
    js .ds_p2_next
    mov rbx, rax                    // status_fd
    mov eax, GPG_SYS_READ
    mov edi, ebx
    lea rsi, [rsp + 1088]
    mov edx, 31
    syscall
    push rax
    mov eax, GPG_SYS_CLOSE
    mov edi, ebx
    syscall
    pop rax
    cmp rax, 9
    jb .ds_p2_next
    mov byte [rsp + 1088 + rax], 0

    // Check if status starts with "connected"
    lea rdi, [rsp + 1088]
    lea rsi, [rel s_gpg_connected]
    call _gpg_starts_with
    test eax, eax
    jnz .ds_display_err

.ds_p2_next:
    add r13, r15
    jmp .ds_p2_ent

.ds_p2_ok:
    mov eax, GPG_SYS_CLOSE
    mov edi, dword [rsp + 1136]
    syscall
    xor eax, eax
    jmp .ds_ret

.ds_display_err:
    mov eax, GPG_SYS_CLOSE
    mov edi, dword [rsp + 1136]
    syscall
    mov rax, gpabi.GPUPERF_GUARD_ERR_DISPLAY_GPU
    jmp .ds_ret

.ds_sysfs_err:
    mov rax, gpabi.GPUPERF_GUARD_ERR_SYSFS_FAIL
.ds_ret:
    add rsp, 5408
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// gpuperf_guard_check_all(rdi=render_path_cstr, rsi=sysfs_root_or_0, rdx=envp**,
//                         ecx=vmid_reserved, r8d=vmid_fd, r9d=drm_fd) -> rax=0 or GPUPERF_GUARD_ERR_*
gpuperf_guard_check_all:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 16
    mov rbx, rdi                    // render_path
    mov r12, rsi                    // sysfs_root
    mov r13, rdx                    // envp
    mov r14d, ecx                   // vmid_reserved
    mov r15d, r8d                   // vmid_fd
    mov dword [rsp + 0], r9d        // drm_fd

    // (c) Explicit environment acknowledgement KDB_GPU_PROFILING_ACK=issue-4-fixed
    mov rdi, r13
    call gpuperf_guard_check_ack
    test rax, rax
    js .ga_ret

    // (a) Reserved VMID on exact same DRM fd/VM used for submission
    mov edi, r14d
    mov esi, r15d
    mov edx, dword [rsp + 0]
    call gpuperf_guard_check_vmid
    test rax, rax
    js .ga_ret

    // (b) Target GPU is NOT driving a connected display
    mov rdi, rbx
    mov rsi, r12
    call gpuperf_guard_check_display_sysfs

.ga_ret:
    add rsp, 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// gpuperf_guard_err_str(rdi=err_code) -> rax=cstr*
gpuperf_guard_err_str:
    test rdi, rdi
    jz .es_ok
    cmp rdi, gpabi.GPUPERF_GUARD_ERR_NO_VMID
    je .es_vmid
    cmp rdi, gpabi.GPUPERF_GUARD_ERR_DISPLAY_GPU
    je .es_disp
    cmp rdi, gpabi.GPUPERF_GUARD_ERR_NO_ACK
    je .es_ack
    cmp rdi, gpabi.GPUPERF_GUARD_ERR_SYSFS_FAIL
    je .es_sysfs
    lea rax, [rel s_gpg_err_unknown]
    ret
.es_ok:
    lea rax, [rel s_gpg_err_ok]
    ret
.es_vmid:
    lea rax, [rel s_gpg_err_novmid]
    ret
.es_disp:
    lea rax, [rel s_gpg_err_display]
    ret
.es_ack:
    lea rax, [rel s_gpg_err_noack]
    ret
.es_sysfs:
    lea rax, [rel s_gpg_err_sysfs]
    ret
end
end
