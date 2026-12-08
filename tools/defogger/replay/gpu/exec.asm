// tools/defogger/replay/gpu/exec.asm — Layer 2: Live Linux AMDGPU Replay & GPU Reverse Engine
// Pure Kyogre x86-64 assembly: zero libc, zero libdrm, zero global mutable state.
// Drives /dev/dri/renderD* directly via raw Linux syscalls:
//   - Opens render node only (never card*, never sysfs/debugfs)
//   - Recreates every captured BO at its exact captured GPU VA (GEM_CREATE + GEM_MMAP + GEM_VA)
//   - Restores pre-submit BO contents, resubmits IB chains, waits with bounded CLOCK_MONOTONIC deadline
//   - Verifies post-submit writable BOs bit-exactly against captured post-fence snapshots
//   - Supports GPU reverse (`gpu goto submit <n>`) and single-dispatch extracted IB replay

if_arch x86
    bits 64
end

import "std/abi/linux.asm" as sys
import "std/abi/drm.asm" as drm
import "std/os/linux.asm" as linux
import "defogger/target/linux/drm_abi.asm" as dabi
import "defogger/replay/gpu/schema.asm" as rsch
import "defogger/replay/gpu/plan.asm" as gplan

// Bounded WAIT_CS timeout: 5 seconds (5,000,000,000 ns)
GREP_WAIT_TIMEOUT_NS = 5000000000
GREP_SCRATCH_BO_SIZE = 16384
GREP_SCRATCH_VA_BASE = 0x70000000

// Caller-owned live AMDGPU replay device context (64 bytes)
struct GpuReplayDev
    fd:                 i64         // +0  DRM render node fd (-1 if closed)
    ctx_id:             u32         // +8  kdb-owned AMDGPU context ID
    device_id:          u32         // +12 PCI device ID (e.g. 0x73df / 0x164e)
    family:             u32         // +16 AMDGPU family
    cu_active:          u32         // +20 active CU count
    gpu_freq_khz:       u32         // +24 GPU counter frequency (kHz)
    scratch_handle:     u32         // +28 scratch BO GEM handle for extracted single-dispatch IB
    scratch_gpu_va:     u64         // +32 scratch BO GPU VA
    scratch_cpu_va:     u64         // +40 scratch BO CPU mmap VA
    scratch_size:       u64         // +48 scratch BO size
    reserved:           u64         // +56
end
assert GpuReplayDev.SIZE == 64

if_arch x86_64
    contract _grep_mono_ns
        inputs    none
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r11, flags
        stack_max 32
        stack_net 0
    end
    contract _grep_is_render_path
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, flags
        stack_max 0
        stack_net 0
    end
    contract gpurep_dev_open
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 704
        stack_net 0
    end
    contract gpurep_dev_recreate_bos
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 256
        stack_net 0
    end
    contract gpurep_dev_restore_submit
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 96
        stack_net 0
    end
    contract gpurep_dev_submit_wait
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1024
        stack_net 0
    end
    contract gpurep_dev_verify_post
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 128
        stack_net 0
    end
    contract gpurep_dev_goto_submit
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1152
        stack_net 0
    end
    contract gpurep_dev_close
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 160
        stack_net 0
    end
end

region rodata, align=8
s_grep_render_pfx: byte "/dev/dri/renderD", 0
end

region text, align=16
if_arch x86_64

// _grep_mono_ns() -> rax = CLOCK_MONOTONIC nanoseconds
_grep_mono_ns:
    sub rsp, 24
    mov eax, dabi.SYS_CLOCK_GETTIME
    mov edi, dabi.CLOCK_MONOTONIC
    mov rsi, rsp
    syscall
    test rax, rax
    js .mn_zero
    mov rax, qword [rsp + 0]
    imul rax, rax, 1000000000
    add rax, qword [rsp + 8]
    add rsp, 24
    ret
.mn_zero:
    xor eax, eax
    add rsp, 24
    ret

// _grep_is_render_path(rdi=cstr) -> rax=1 if starts with "/dev/dri/renderD", else 0
_grep_is_render_path:
    lea rsi, [rel s_grep_render_pfx]
    xor ecx, ecx
.rp_lp:
    mov al, byte [rsi + rcx]
    test al, al
    jz .rp_yes
    mov dl, byte [rdi + rcx]
    cmp dl, al
    jne .rp_no
    inc ecx
    jmp .rp_lp
.rp_yes:
    mov eax, 1
    ret
.rp_no:
    xor eax, eax
    ret

// gpurep_dev_open(rdi=GpuReplayDev*, rsi=const char* render_path) -> rax=GREP_OK or GREP_ERR_DRM
gpurep_dev_open:
    push rbx
    push r12
    push r13
    sub rsp, 624                // [rsp+0..63]=DrmVersion, [rsp+64..79]=drv_name, [rsp+80..111]=DrmAmdgpuInfo, [rsp+112..551]=DevInfo(440B), [rsp+560..575]=CtxIn(16B)
    mov rbx, rdi
    mov r12, rsi

    // Zero GpuReplayDev and set fd = -1
    xor eax, eax
    mov ecx, GpuReplayDev.SIZE >> 3
.do_z:
    mov qword [rbx + rcx*8 - 8], rax
    dec ecx
    jnz .do_z
    mov qword [rbx + GpuReplayDev.fd], -1

    // Enforce renderD* only (never card*)
    test r12, r12
    jz .do_fail
    mov rdi, r12
    call _grep_is_render_path
    test rax, rax
    jz .do_fail

    // openat(AT_FDCWD, path, O_RDWR | O_CLOEXEC, 0)
    mov rdi, sys.AT_FDCWD
    mov rsi, r12
    mov edx, sys.O_RDWR | sys.O_CLOEXEC
    xor ecx, ecx
    call linux.openat
    test rax, rax
    js .do_fail
    mov r13, rax
    mov qword [rbx + GpuReplayDev.fd], r13

    // Verify DRM_IOCTL_VERSION == "amdgpu"
    xor eax, eax
    mov ecx, 10                 // zero 80B (DrmVersion + drv_name)
.do_zv:
    mov qword [rsp + rcx*8 - 8], rax
    dec ecx
    jnz .do_zv
    lea rax, [rsp + 64]
    mov qword [rsp + drm.DrmVersion.name], rax
    mov qword [rsp + drm.DrmVersion.name_len], 15
    mov rdi, r13
    mov esi, drm.DRM_IOCTL_VERSION
    mov rdx, rsp
    call linux.ioctl
    test rax, rax
    js .do_fail_close
    cmp qword [rsp + drm.DrmVersion.name_len], 6
    jne .do_fail_close
    cmp dword [rsp + 64], 0x67646d61        // "amdg"
    jne .do_fail_close
    cmp word [rsp + 68], 0x7570             // "pu"
    jne .do_fail_close

    // Query AMDGPU_INFO_DEV_INFO
    xor eax, eax
    mov ecx, 59                 // zero 472B (Info + DevInfo)
.do_zi:
    mov qword [rsp + 80 + rcx*8 - 8], rax
    dec ecx
    jnz .do_zi
    lea rax, [rsp + 112]
    mov qword [rsp + 80 + drm.DrmAmdgpuInfo.return_pointer], rax
    mov dword [rsp + 80 + drm.DrmAmdgpuInfo.return_size], 440
    mov dword [rsp + 80 + drm.DrmAmdgpuInfo.query], drm.AMDGPU_INFO_DEV_INFO
    mov rdi, r13
    mov esi, drm.DRM_IOCTL_AMDGPU_INFO
    lea rdx, [rsp + 80]
    call linux.ioctl
    test rax, rax
    js .do_fail_close

    mov eax, dword [rsp + 112 + drm.DrmAmdgpuInfoDevice.device_id]
    mov dword [rbx + GpuReplayDev.device_id], eax
    mov eax, dword [rsp + 112 + drm.DrmAmdgpuInfoDevice.family]
    mov dword [rbx + GpuReplayDev.family], eax
    mov eax, dword [rsp + 112 + drm.DrmAmdgpuInfoDevice.cu_active_number]
    mov dword [rbx + GpuReplayDev.cu_active], eax
    mov eax, dword [rsp + 112 + drm.DrmAmdgpuInfoDevice.gpu_counter_freq]
    mov dword [rbx + GpuReplayDev.gpu_freq_khz], eax

    // Allocate kdb-owned AMDGPU context (try LOW priority -512, fallback to NORMAL 0)
    mov dword [rsp + 560 + drm.DrmAmdgpuCtxIn.op], drm.AMDGPU_CTX_OP_ALLOC_CTX
    mov dword [rsp + 560 + drm.DrmAmdgpuCtxIn.flags], 0
    mov dword [rsp + 560 + drm.DrmAmdgpuCtxIn.ctx_id], 0
    mov dword [rsp + 560 + drm.DrmAmdgpuCtxIn.priority], -512
    mov rdi, r13
    mov esi, drm.DRM_IOCTL_AMDGPU_CTX
    lea rdx, [rsp + 560]
    call linux.ioctl
    test rax, rax
    jns .do_ctx_ok

    mov dword [rsp + 560 + drm.DrmAmdgpuCtxIn.op], drm.AMDGPU_CTX_OP_ALLOC_CTX
    mov dword [rsp + 560 + drm.DrmAmdgpuCtxIn.flags], 0
    mov dword [rsp + 560 + drm.DrmAmdgpuCtxIn.ctx_id], 0
    mov dword [rsp + 560 + drm.DrmAmdgpuCtxIn.priority], 0
    mov rdi, r13
    mov esi, drm.DRM_IOCTL_AMDGPU_CTX
    lea rdx, [rsp + 560]
    call linux.ioctl
    test rax, rax
    js .do_fail_close

.do_ctx_ok:
    mov eax, dword [rsp + 560 + drm.DrmAmdgpuCtxAllocOut.ctx_id]
    mov dword [rbx + GpuReplayDev.ctx_id], eax
    xor eax, eax
    jmp .do_ret

.do_fail_close:
    mov rdi, r13
    call linux.close
    mov qword [rbx + GpuReplayDev.fd], -1
.do_fail:
    mov rax, rsch.GREP_ERR_DRM
.do_ret:
    add rsp, 624
    pop r13
    pop r12
    pop rbx
    ret

// gpurep_dev_recreate_bos(rdi=GpuReplayDev*, rsi=GpuReplayPlan*) -> rax=GREP_OK or GREP_ERR_*
// Recreates every BO (GEM_CREATE + GEM_MMAP + mmap) and maps every active VA at its exact captured GPU VA.
gpurep_dev_recreate_bos:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 128                // [rsp+0..63]=ioctl struct (GEM_CREATE 32B / GEM_MMAP 8B / GEM_VA 64B)
    mov rbx, rdi                // dev
    mov r12, rsi                // plan
    mov r13, qword [rbx + GpuReplayDev.fd]
    test r13, r13
    js .rb_drm_err

    // 1. Create & CPU-map every BO in plan.bos[]
    xor r14d, r14d              // bo_i
.rb_bo_lp:
    cmp r14d, dword [r12 + rsch.GpuReplayPlan.bo_cnt]
    jae .rb_map_vas
    imul r15, r14, rsch.GpuReplayBo.SIZE
    lea rax, [r12 + rsch.GpuReplayPlan.bos]
    add r15, rax                // GpuReplayBo*

    cmp dword [r15 + rsch.GpuReplayBo.has_unavail], 0
    jne .rb_unavail_err

    // Round size up to 4096 (min 4096)
    mov rax, qword [r15 + rsch.GpuReplayBo.size]
    test rax, rax
    jnz .rb_sz_nz
    mov eax, 4096
.rb_sz_nz:
    add rax, 4095
    and rax, -4096
    mov qword [rsp + 64], rax   // aligned_size

    // GEM_CREATE: GTT | CPU_ACCESS_REQUIRED | VM_ALWAYS_VALID
    mov qword [rsp + drm.DrmAmdgpuGemCreateIn.bo_size], rax
    mov qword [rsp + drm.DrmAmdgpuGemCreateIn.alignment], 4096
    mov qword [rsp + drm.DrmAmdgpuGemCreateIn.domains], drm.AMDGPU_GEM_DOMAIN_GTT
    mov qword [rsp + drm.DrmAmdgpuGemCreateIn.domain_flags], drm.AMDGPU_GEM_CREATE_CPU_ACCESS_REQUIRED | drm.AMDGPU_GEM_CREATE_VM_ALWAYS_VALID
    mov rdi, r13
    mov esi, drm.DRM_IOCTL_AMDGPU_GEM_CREATE
    mov rdx, rsp
    call linux.ioctl
    test rax, rax
    js .rb_drm_err

    mov eax, dword [rsp + drm.DrmAmdgpuGemCreateOut.handle]
    mov dword [r15 + rsch.GpuReplayBo.replay_handle], eax

    // GEM_MMAP
    mov dword [rsp + drm.DrmAmdgpuGemMmapIn.handle], eax
    mov dword [rsp + drm.DrmAmdgpuGemMmapIn._pad], 0
    mov rdi, r13
    mov esi, drm.DRM_IOCTL_AMDGPU_GEM_MMAP
    mov rdx, rsp
    call linux.ioctl
    test rax, rax
    js .rb_drm_err

    mov r9, qword [rsp + drm.DrmAmdgpuGemMmapOut.addr_ptr]
    xor edi, edi
    mov rsi, qword [rsp + 64]   // aligned_size
    mov edx, sys.PROT_READ | sys.PROT_WRITE
    mov ecx, sys.MAP_SHARED
    mov r8, r13
    call linux.mmap
    test rax, rax
    js .rb_drm_err

    mov qword [r15 + rsch.GpuReplayBo.replay_cpu_va], rax
    mov rcx, qword [rsp + 64]
    mov qword [r15 + rsch.GpuReplayBo.replay_cpu_len], rcx
    mov dword [r15 + rsch.GpuReplayBo.is_mapped_live], 1

    inc r14d
    jmp .rb_bo_lp

    // 2. Map every active VA at its exact captured GPU VA
.rb_map_vas:
    xor r14d, r14d
.rb_va_lp:
    cmp r14d, dword [r12 + rsch.GpuReplayPlan.va_cnt]
    jae .rb_scratch
    imul r15, r14, rsch.GpuReplayVa.SIZE
    lea rax, [r12 + rsch.GpuReplayPlan.vas]
    add r15, rax                // GpuReplayVa*

    cmp dword [r15 + rsch.GpuReplayVa.active], 0
    je .rb_va_nx

    mov rdi, r12
    mov esi, dword [r15 + rsch.GpuReplayVa.bo_handle]
    call gplan.gpurep_bo_find
    test rax, rax
    jz .rb_unavail_err

    // Zero 64-byte DrmAmdgpuGemVa
    xor edx, edx
    mov ecx, 8
.rb_zva:
    mov qword [rsp + rcx*8 - 8], rdx
    dec ecx
    jnz .rb_zva

    mov edx, dword [rax + rsch.GpuReplayBo.replay_handle]
    mov dword [rsp + drm.DrmAmdgpuGemVa.handle], edx
    mov dword [rsp + drm.DrmAmdgpuGemVa.operation], drm.AMDGPU_VA_OP_MAP
    mov edx, dword [r15 + rsch.GpuReplayVa.vm_flags]
    test edx, edx
    jnz .rb_va_flg
    mov edx, drm.AMDGPU_VM_PAGE_READABLE | drm.AMDGPU_VM_PAGE_WRITEABLE | drm.AMDGPU_VM_PAGE_EXECUTABLE
.rb_va_flg:
    mov dword [rsp + drm.DrmAmdgpuGemVa.flags], edx
    mov rdx, qword [r15 + rsch.GpuReplayVa.gpu_va]
    mov qword [rsp + drm.DrmAmdgpuGemVa.va_address], rdx
    mov rdx, qword [r15 + rsch.GpuReplayVa.bo_offset]
    mov qword [rsp + drm.DrmAmdgpuGemVa.offset_in_bo], rdx
    mov rdx, qword [r15 + rsch.GpuReplayVa.size]
    mov qword [rsp + drm.DrmAmdgpuGemVa.map_size], rdx

    mov rdi, r13
    mov esi, drm.DRM_IOCTL_AMDGPU_GEM_VA
    mov rdx, rsp
    call linux.ioctl
    test rax, rax
    js .rb_va_coll

    mov dword [r15 + rsch.GpuReplayVa.mapped_live], 1
.rb_va_nx:
    inc r14d
    jmp .rb_va_lp

    // 3. Allocate 16 KiB scratch BO for extracted single-dispatch IB upload (non-colliding high VA)
.rb_scratch:
    mov qword [rsp + drm.DrmAmdgpuGemCreateIn.bo_size], GREP_SCRATCH_BO_SIZE
    mov qword [rsp + drm.DrmAmdgpuGemCreateIn.alignment], 4096
    mov qword [rsp + drm.DrmAmdgpuGemCreateIn.domains], drm.AMDGPU_GEM_DOMAIN_GTT
    mov qword [rsp + drm.DrmAmdgpuGemCreateIn.domain_flags], drm.AMDGPU_GEM_CREATE_CPU_ACCESS_REQUIRED | drm.AMDGPU_GEM_CREATE_VM_ALWAYS_VALID
    mov rdi, r13
    mov esi, drm.DRM_IOCTL_AMDGPU_GEM_CREATE
    mov rdx, rsp
    call linux.ioctl
    test rax, rax
    js .rb_ok                   // non-fatal if scratch fails
    mov eax, dword [rsp + drm.DrmAmdgpuGemCreateOut.handle]
    mov dword [rbx + GpuReplayDev.scratch_handle], eax

    mov dword [rsp + drm.DrmAmdgpuGemMmapIn.handle], eax
    mov dword [rsp + drm.DrmAmdgpuGemMmapIn._pad], 0
    mov rdi, r13
    mov esi, drm.DRM_IOCTL_AMDGPU_GEM_MMAP
    mov rdx, rsp
    call linux.ioctl
    test rax, rax
    js .rb_ok
    mov r9, qword [rsp + drm.DrmAmdgpuGemMmapOut.addr_ptr]
    xor edi, edi
    mov esi, GREP_SCRATCH_BO_SIZE
    mov edx, sys.PROT_READ | sys.PROT_WRITE
    mov ecx, sys.MAP_SHARED
    mov r8, r13
    call linux.mmap
    test rax, rax
    js .rb_ok
    mov qword [rbx + GpuReplayDev.scratch_cpu_va], rax
    mov qword [rbx + GpuReplayDev.scratch_size], GREP_SCRATCH_BO_SIZE

    // Pick a scratch VA strictly above all mapped VAs (starting at GREP_SCRATCH_VA_BASE)
    mov r8d, GREP_SCRATCH_VA_BASE
    xor r14d, r14d
.rb_sva_lp:
    cmp r14d, dword [r12 + rsch.GpuReplayPlan.va_cnt]
    jae .rb_sva_map
    imul r15, r14, rsch.GpuReplayVa.SIZE
    lea rax, [r12 + rsch.GpuReplayPlan.vas]
    add r15, rax
    mov rcx, qword [r15 + rsch.GpuReplayVa.gpu_va]
    add rcx, qword [r15 + rsch.GpuReplayVa.size]
    add rcx, 0x100000
    and rcx, -0x100000
    cmp rcx, r8
    jbe .rb_sva_nx
    mov r8, rcx
.rb_sva_nx:
    inc r14d
    jmp .rb_sva_lp
.rb_sva_map:
    xor edx, edx
    mov ecx, 8
.rb_zsva:
    mov qword [rsp + rcx*8 - 8], rdx
    dec ecx
    jnz .rb_zsva
    mov eax, dword [rbx + GpuReplayDev.scratch_handle]
    mov dword [rsp + drm.DrmAmdgpuGemVa.handle], eax
    mov dword [rsp + drm.DrmAmdgpuGemVa.operation], drm.AMDGPU_VA_OP_MAP
    mov dword [rsp + drm.DrmAmdgpuGemVa.flags], drm.AMDGPU_VM_PAGE_READABLE | drm.AMDGPU_VM_PAGE_WRITEABLE | drm.AMDGPU_VM_PAGE_EXECUTABLE
    mov qword [rsp + drm.DrmAmdgpuGemVa.va_address], r8
    mov qword [rsp + drm.DrmAmdgpuGemVa.offset_in_bo], 0
    mov qword [rsp + drm.DrmAmdgpuGemVa.map_size], GREP_SCRATCH_BO_SIZE
    mov rdi, r13
    mov esi, drm.DRM_IOCTL_AMDGPU_GEM_VA
    mov rdx, rsp
    call linux.ioctl
    test rax, rax
    js .rb_ok
    mov qword [rbx + GpuReplayDev.scratch_gpu_va], r8

.rb_ok:
    xor eax, eax
    jmp .rb_ret
.rb_unavail_err:
    mov rax, rsch.GREP_ERR_BO_UNAVAIL
    jmp .rb_ret
.rb_va_coll:
    mov rdx, qword [r15 + rsch.GpuReplayVa.gpu_va]
    mov qword [r12 + rsch.GpuReplayPlan.err_va_a], rdx
    mov dword [r12 + rsch.GpuReplayPlan.err_code], rsch.GREP_ERR_VA_COLLISION
    mov rax, rsch.GREP_ERR_VA_COLLISION
    jmp .rb_ret
.rb_drm_err:
    mov rax, rsch.GREP_ERR_DRM
.rb_ret:
    add rsp, 128
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// gpurep_dev_restore_submit(rdi=GpuReplayDev*, rsi=GpuReplayPlan*, edx=submit_id) -> rax=GREP_OK
// Uploads captured pre-submit BO contents for submit_id (falling back to submit 0) into live BOs + sfence.
gpurep_dev_restore_submit:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rsi                // plan
    mov r12d, edx               // submit_id
    xor r13d, r13d              // bo_i

.rs_lp:
    cmp r13d, dword [rbx + rsch.GpuReplayPlan.bo_cnt]
    jae .rs_done
    imul r14, r13, rsch.GpuReplayBo.SIZE
    lea rax, [rbx + rsch.GpuReplayPlan.bos]
    add r14, rax                // GpuReplayBo*

    cmp dword [r14 + rsch.GpuReplayBo.is_mapped_live], 0
    je .rs_nx

    // Find pre-submit snapshot for (submit_id, cap_handle, is_post=0)
    mov rdi, rbx
    mov esi, r12d
    mov edx, dword [r14 + rsch.GpuReplayBo.cap_handle]
    xor ecx, ecx
    call gplan.gpurep_snap_find
    test rax, rax
    jnz .rs_have
    // Fallback to submit 0 pre-submit snapshot
    test r12d, r12d
    jz .rs_nx
    mov rdi, rbx
    xor esi, esi
    mov edx, dword [r14 + rsch.GpuReplayBo.cap_handle]
    xor ecx, ecx
    call gplan.gpurep_snap_find
    test rax, rax
    jz .rs_nx

.rs_have:
    cmp dword [rax + rsch.GpuBoSnap.cap_status], dabi.GPU_CAP_EXACT
    jne .rs_nx
    mov ecx, dword [rax + rsch.GpuBoSnap.pool_len]
    cmp rcx, qword [r14 + rsch.GpuReplayBo.replay_cpu_len]
    jbe .rs_len_ok
    mov rcx, qword [r14 + rsch.GpuReplayBo.replay_cpu_len]
.rs_len_ok:
    mov edx, dword [rax + rsch.GpuBoSnap.pool_off]
    add rdx, qword [rbx + rsch.GpuReplayPlan.bo_pool_ptr]
    mov rdi, qword [r14 + rsch.GpuReplayBo.replay_cpu_va]
    xor r15d, r15d
.rs_cp:
    cmp r15, rcx
    jae .rs_nx
    mov r8b, byte [rdx + r15]
    mov byte [rdi + r15], r8b
    inc r15
    jmp .rs_cp

.rs_nx:
    inc r13d
    jmp .rs_lp

.rs_done:
    sfence
    xor eax, eax
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// gpurep_dev_submit_wait(rdi=GpuReplayDev*, rsi=GpuReplayPlan*, edx=submit_id, rcx=override_ib_va, r8d=override_ib_bytes, r9=u64* out_elapsed_ns) -> rax=GREP_OK or err
gpurep_dev_submit_wait:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 928                // [rsp+0..23]=CsIn, [rsp+32..63]=WaitCsIn, [rsp+64..191]=chunk_ptrs[16], [rsp+192..447]=CsChunk[16], [rsp+448..959]=CsChunkIb[16] -> wait: 16*32=512 -> 448+512=960 -> let's use max 8 chunks (256B)!
    // Layout inside 928B:
    //   [rsp+0..23]    DrmAmdgpuCsIn (24B)
    //   [rsp+32..63]   DrmAmdgpuWaitCsIn (32B)
    //   [rsp+64..127]  chunk_ptrs[8] (64B)
    //   [rsp+128..255] DrmAmdgpuCsChunk[8] (128B)
    //   [rsp+256..511] DrmAmdgpuCsChunkIb[8] (256B)
    //   [rsp+512..519] out_elapsed_ns ptr
    //   [rsp+520..527] t0_ns
    //   [rsp+528..535] GpuReplaySubmit*
    mov rbx, rdi                // dev
    mov r12, rsi                // plan
    mov qword [rsp + 512], r9   // out_elapsed_ns
    mov r14, rcx                // override_ib_va
    mov r15d, r8d               // override_ib_bytes

    // Find GpuReplaySubmit for submit_id (edx)
    mov ecx, dword [r12 + rsch.GpuReplayPlan.submit_cnt]
    xor eax, eax
    lea r13, [r12 + rsch.GpuReplayPlan.submits]
.sw_find:
    cmp eax, ecx
    jae .sw_no_sub
    cmp dword [r13 + rsch.GpuReplaySubmit.submit_id], edx
    je .sw_found
    add r13, rsch.GpuReplaySubmit.SIZE
    inc eax
    jmp .sw_find
.sw_no_sub:
    mov rax, rsch.GREP_ERR_NO_SUBMIT
    jmp .sw_ret

.sw_found:
    mov qword [rsp + 528], r13

    // Build chunk descriptors
    test r14, r14
    jnz .sw_override

    // Normal replay: submit all captured IB chunks of this submit (up to 8)
    mov ecx, dword [r13 + rsch.GpuReplaySubmit.num_ibs]
    test ecx, ecx
    jz .sw_no_sub
    cmp ecx, 8
    jbe .sw_nc_ok
    mov ecx, 8
.sw_nc_ok:
    mov r8d, ecx                // num_chunks
    mov r9d, dword [r13 + rsch.GpuReplaySubmit.first_ib]
    xor r10d, r10d              // i = 0
.sw_bld_lp:
    cmp r10d, r8d
    jae .sw_do_cs
    lea rax, [r9 + r10]
    imul rax, rax, rsch.GpuReplayIb.SIZE
    lea r11, [r12 + rsch.GpuReplayPlan.ibs]
    add r11, rax                // GpuReplayIb*

    // Fill DrmAmdgpuCsChunkIb[i] at rsp + 256 + i*32
    imul rax, r10, 32
    lea rdi, [rsp + 256 + rax]
    mov dword [rdi + drm.DrmAmdgpuCsChunkIb._pad], 0
    mov edx, dword [r11 + rsch.GpuReplayIb.ib_flags]
    mov dword [rdi + drm.DrmAmdgpuCsChunkIb.flags], edx
    mov rdx, qword [r11 + rsch.GpuReplayIb.va_start]
    mov qword [rdi + drm.DrmAmdgpuCsChunkIb.va_start], rdx
    mov edx, dword [r11 + rsch.GpuReplayIb.ib_bytes]
    mov dword [rdi + drm.DrmAmdgpuCsChunkIb.ib_bytes], edx
    mov edx, dword [r11 + rsch.GpuReplayIb.ip_type]
    mov dword [rdi + drm.DrmAmdgpuCsChunkIb.ip_type], edx
    mov edx, dword [r11 + rsch.GpuReplayIb.ip_instance]
    mov dword [rdi + drm.DrmAmdgpuCsChunkIb.ip_instance], edx
    mov edx, dword [r11 + rsch.GpuReplayIb.ring]
    mov dword [rdi + drm.DrmAmdgpuCsChunkIb.ring], edx

    // Fill DrmAmdgpuCsChunk[i] at rsp + 128 + i*16
    imul rax, r10, 16
    lea rsi, [rsp + 128 + rax]
    mov dword [rsi + drm.DrmAmdgpuCsChunk.chunk_id], drm.AMDGPU_CHUNK_ID_IB
    mov dword [rsi + drm.DrmAmdgpuCsChunk.length_dw], 8
    mov qword [rsi + drm.DrmAmdgpuCsChunk.chunk_data], rdi
    mov qword [rsp + 64 + r10*8], rsi
    inc r10d
    jmp .sw_bld_lp

.sw_override:
    // Single extracted dispatch IB at (r14, r15d) using submit's primary IP/ring
    mov r8d, 1
    lea rdi, [rsp + 256]
    mov dword [rdi + drm.DrmAmdgpuCsChunkIb._pad], 0
    mov dword [rdi + drm.DrmAmdgpuCsChunkIb.flags], 0
    mov qword [rdi + drm.DrmAmdgpuCsChunkIb.va_start], r14
    mov dword [rdi + drm.DrmAmdgpuCsChunkIb.ib_bytes], r15d
    mov eax, dword [r13 + rsch.GpuReplaySubmit.ip_type]
    mov dword [rdi + drm.DrmAmdgpuCsChunkIb.ip_type], eax
    mov eax, dword [r13 + rsch.GpuReplaySubmit.ip_instance]
    mov dword [rdi + drm.DrmAmdgpuCsChunkIb.ip_instance], eax
    mov eax, dword [r13 + rsch.GpuReplaySubmit.ring]
    mov dword [rdi + drm.DrmAmdgpuCsChunkIb.ring], eax

    lea rsi, [rsp + 128]
    mov dword [rsi + drm.DrmAmdgpuCsChunk.chunk_id], drm.AMDGPU_CHUNK_ID_IB
    mov dword [rsi + drm.DrmAmdgpuCsChunk.length_dw], 8
    mov qword [rsi + drm.DrmAmdgpuCsChunk.chunk_data], rdi
    mov qword [rsp + 64], rsi

.sw_do_cs:
    // Fill DrmAmdgpuCsIn (24B)
    mov eax, dword [rbx + GpuReplayDev.ctx_id]
    mov dword [rsp + drm.DrmAmdgpuCsIn.ctx_id], eax
    mov dword [rsp + drm.DrmAmdgpuCsIn.bo_list_handle], 0
    mov dword [rsp + drm.DrmAmdgpuCsIn.num_chunks], r8d
    mov dword [rsp + drm.DrmAmdgpuCsIn.flags], 0
    lea rax, [rsp + 64]
    mov qword [rsp + drm.DrmAmdgpuCsIn.chunks], rax

    sfence
    call _grep_mono_ns
    mov qword [rsp + 520], rax  // t0_ns

    mov rdi, qword [rbx + GpuReplayDev.fd]
    mov esi, drm.DRM_IOCTL_AMDGPU_CS
    mov rdx, rsp
    call linux.ioctl
    test rax, rax
    js .sw_drm_err

    mov rax, qword [rsp + drm.DrmAmdgpuCsOut.handle]
    mov r13, qword [rsp + 528]
    mov qword [r13 + rsch.GpuReplaySubmit.last_seq], rax

    // Bounded WAIT_CS with absolute CLOCK_MONOTONIC deadline = t0 + GREP_WAIT_TIMEOUT_NS
    mov qword [rsp + 32 + drm.DrmAmdgpuWaitCsIn.handle], rax
    mov rcx, qword [rsp + 520]
    mov rdx, GREP_WAIT_TIMEOUT_NS
    add rcx, rdx
    mov qword [rsp + 32 + drm.DrmAmdgpuWaitCsIn.timeout], rcx
    mov eax, dword [r13 + rsch.GpuReplaySubmit.ip_type]
    mov dword [rsp + 32 + drm.DrmAmdgpuWaitCsIn.ip_type], eax
    mov eax, dword [r13 + rsch.GpuReplaySubmit.ip_instance]
    mov dword [rsp + 32 + drm.DrmAmdgpuWaitCsIn.ip_instance], eax
    mov eax, dword [r13 + rsch.GpuReplaySubmit.ring]
    mov dword [rsp + 32 + drm.DrmAmdgpuWaitCsIn.ring], eax
    mov eax, dword [rbx + GpuReplayDev.ctx_id]
    mov dword [rsp + 32 + drm.DrmAmdgpuWaitCsIn.ctx_id], eax

    mov rdi, qword [rbx + GpuReplayDev.fd]
    mov esi, drm.DRM_IOCTL_AMDGPU_WAIT_CS
    lea rdx, [rsp + 32]
    call linux.ioctl
    test rax, rax
    js .sw_drm_err
    cmp qword [rsp + 32 + drm.DrmAmdgpuWaitCsOut.status], 0
    jne .sw_timeout

    lfence
    call _grep_mono_ns
    sub rax, qword [rsp + 520]
    mov r13, qword [rsp + 528]
    mov qword [r13 + rsch.GpuReplaySubmit.last_elapsed_ns], rax
    mov r9, qword [rsp + 512]
    test r9, r9
    jz .sw_ok
    mov qword [r9], rax
.sw_ok:
    xor eax, eax
    jmp .sw_ret
.sw_timeout:
    mov rax, rsch.GREP_ERR_TIMEOUT
    jmp .sw_ret
.sw_drm_err:
    mov rax, rsch.GREP_ERR_DRM
.sw_ret:
    add rsp, 928
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// gpurep_dev_verify_post(rdi=GpuReplayDev*, rsi=GpuReplayPlan*, edx=submit_id, rcx=u64* out_checked, r8=u64* out_bo, r9=u64* out_off) -> rax=GREP_OK or GREP_ERR_MISMATCH
gpurep_dev_verify_post:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 40
    mov rbx, rsi                // plan
    mov dword [rsp + 0], edx    // submit_id
    mov qword [rsp + 8], rcx    // out_checked
    mov qword [rsp + 16], r8    // out_bo
    mov qword [rsp + 24], r9    // out_off
    mov qword [rsp + 32], 0     // total_checked_bytes

    xor r12d, r12d              // bo_i
.vp_lp:
    cmp r12d, dword [rbx + rsch.GpuReplayPlan.bo_cnt]
    jae .vp_ok
    imul r13, r12, rsch.GpuReplayBo.SIZE
    lea rax, [rbx + rsch.GpuReplayPlan.bos]
    add r13, rax

    cmp dword [r13 + rsch.GpuReplayBo.is_mapped_live], 0
    je .vp_nx
    cmp dword [r13 + rsch.GpuReplayBo.is_writable], 0
    je .vp_nx

    // Lookup post-submit snapshot for (submit_id, cap_handle, is_post=1)
    mov rdi, rbx
    mov esi, dword [rsp + 0]
    mov edx, dword [r13 + rsch.GpuReplayBo.cap_handle]
    mov ecx, 1
    call gplan.gpurep_snap_find
    test rax, rax
    jz .vp_nx
    cmp dword [rax + rsch.GpuBoSnap.cap_status], dabi.GPU_CAP_EXACT
    jne .vp_nx

    mov ecx, dword [rax + rsch.GpuBoSnap.pool_len]
    cmp rcx, qword [r13 + rsch.GpuReplayBo.replay_cpu_len]
    jbe .vp_len_ok
    mov rcx, qword [r13 + rsch.GpuReplayBo.replay_cpu_len]
.vp_len_ok:
    mov edx, dword [rax + rsch.GpuBoSnap.pool_off]
    add rdx, qword [rbx + rsch.GpuReplayPlan.bo_pool_ptr]
    mov r14, qword [r13 + rsch.GpuReplayBo.replay_cpu_va]
    xor r15d, r15d
.vp_cmp:
    cmp r15, rcx
    jae .vp_bo_ok
    mov al, byte [r14 + r15]
    cmp al, byte [rdx + r15]
    jne .vp_mismatch
    inc r15
    jmp .vp_cmp
.vp_bo_ok:
    add qword [rsp + 32], rcx
.vp_nx:
    inc r12d
    jmp .vp_lp

.vp_mismatch:
    mov r8, qword [rsp + 16]
    test r8, r8
    jz .vp_m2
    mov eax, dword [r13 + rsch.GpuReplayBo.cap_handle]
    mov qword [r8], rax
.vp_m2:
    mov r9, qword [rsp + 24]
    test r9, r9
    jz .vp_m3
    mov qword [r9], r15
.vp_m3:
    mov rcx, qword [rsp + 8]
    test rcx, rcx
    jz .vp_m4
    mov rax, qword [rsp + 32]
    add rax, r15
    mov qword [rcx], rax
.vp_m4:
    mov rax, rsch.GREP_ERR_MISMATCH
    jmp .vp_ret

.vp_ok:
    mov rcx, qword [rsp + 8]
    test rcx, rcx
    jz .vp_ok2
    mov rax, qword [rsp + 32]
    mov qword [rcx], rax
.vp_ok2:
    xor eax, eax
.vp_ret:
    add rsp, 40
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// gpurep_dev_goto_submit(rdi=GpuReplayDev*, rsi=GpuReplayPlan*, edx=target_submit_id) -> rax=GREP_OK or err
// GPU Reverse: restores BO state before target submit (or submit 0) and replays forward to target_submit_id.
gpurep_dev_goto_submit:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 24
    mov rbx, rdi                // dev
    mov r12, rsi                // plan
    mov r13d, edx               // target_submit_id

    // Verify target_submit_id exists
    cmp r13d, dword [r12 + rsch.GpuReplayPlan.submit_cnt]
    jae .gt_no_sub

    // Restore BO state to submit 0 pre-submit snapshot, then replay 0..target_submit_id
    mov rdi, rbx
    mov rsi, r12
    xor edx, edx
    call gpurep_dev_restore_submit

    xor r14d, r14d              // cur = 0
.gt_lp:
    cmp r14d, r13d
    ja .gt_done
    // If cur has its own pre-submit snapshot, restore it before submitting cur (captures CPU writes between submits!)
    imul rax, r14, rsch.GpuReplaySubmit.SIZE
    lea rcx, [r12 + rsch.GpuReplayPlan.submits]
    cmp dword [rcx + rax + rsch.GpuReplaySubmit.has_pre_snap], 0
    je .gt_sub
    mov rdi, rbx
    mov rsi, r12
    mov edx, r14d
    call gpurep_dev_restore_submit
.gt_sub:
    mov rdi, rbx
    mov rsi, r12
    mov edx, r14d
    xor ecx, ecx
    xor r8d, r8d
    lea r9, [rsp + 0]
    call gpurep_dev_submit_wait
    test rax, rax
    jnz .gt_ret
    inc r14d
    jmp .gt_lp

.gt_done:
    mov dword [r12 + rsch.GpuReplayPlan.cur_submit], r13d
    xor eax, eax
    jmp .gt_ret
.gt_no_sub:
    mov rax, rsch.GREP_ERR_NO_SUBMIT
.gt_ret:
    add rsp, 24
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// gpurep_dev_close(rdi=GpuReplayDev*, rsi=GpuReplayPlan*)
// Cleanly unmaps all VAs, munmaps CPU BOs, closes GEM handles, frees ctx, closes DRM fd.
gpurep_dev_close:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 80                 // [rsp+0..63]=ioctl struct
    mov rbx, rdi                // dev
    mov r12, rsi                // plan
    mov r13, qword [rbx + GpuReplayDev.fd]
    test r13, r13
    js .dc_done

    // 1. Unmap live VAs in plan
    test r12, r12
    jz .dc_scratch
    xor r14d, r14d
.dc_va_lp:
    cmp r14d, dword [r12 + rsch.GpuReplayPlan.va_cnt]
    jae .dc_bo_init
    imul rax, r14, rsch.GpuReplayVa.SIZE
    lea rcx, [r12 + rsch.GpuReplayPlan.vas]
    add rcx, rax
    cmp dword [rcx + rsch.GpuReplayVa.mapped_live], 0
    je .dc_va_nx
    mov dword [rcx + rsch.GpuReplayVa.mapped_live], 0
    // Zero 64B DrmAmdgpuGemVa
    xor edx, edx
    mov r8d, 8
.dc_zva:
    mov qword [rsp + r8*8 - 8], rdx
    dec r8d
    jnz .dc_zva
    mov dword [rsp + drm.DrmAmdgpuGemVa.operation], drm.AMDGPU_VA_OP_UNMAP
    mov rax, qword [rcx + rsch.GpuReplayVa.gpu_va]
    mov qword [rsp + drm.DrmAmdgpuGemVa.va_address], rax
    mov rax, qword [rcx + rsch.GpuReplayVa.size]
    mov qword [rsp + drm.DrmAmdgpuGemVa.map_size], rax
    mov rdi, r13
    mov esi, drm.DRM_IOCTL_AMDGPU_GEM_VA
    mov rdx, rsp
    call linux.ioctl
.dc_va_nx:
    inc r14d
    jmp .dc_va_lp

    // 2. munmap + GEM_CLOSE all live BOs
.dc_bo_init:
    xor r14d, r14d
.dc_bo_lp:
    cmp r14d, dword [r12 + rsch.GpuReplayPlan.bo_cnt]
    jae .dc_scratch
    imul rax, r14, rsch.GpuReplayBo.SIZE
    lea rcx, [r12 + rsch.GpuReplayPlan.bos]
    add rcx, rax
    cmp dword [rcx + rsch.GpuReplayBo.is_mapped_live], 0
    je .dc_bo_nx
    mov dword [rcx + rsch.GpuReplayBo.is_mapped_live], 0
    push rcx
    mov rdi, qword [rcx + rsch.GpuReplayBo.replay_cpu_va]
    mov rsi, qword [rcx + rsch.GpuReplayBo.replay_cpu_len]
    call linux.munmap
    pop rcx
    mov eax, dword [rcx + rsch.GpuReplayBo.replay_handle]
    mov dword [rsp + drm.DrmGemClose.handle], eax
    mov dword [rsp + drm.DrmGemClose.pad], 0
    mov rdi, r13
    mov esi, drm.DRM_IOCTL_GEM_CLOSE
    mov rdx, rsp
    call linux.ioctl
.dc_bo_nx:
    inc r14d
    jmp .dc_bo_lp

    // 3. Free scratch BO if created
.dc_scratch:
    cmp qword [rbx + GpuReplayDev.scratch_cpu_va], 0
    je .dc_sc_hdl
    mov rdi, qword [rbx + GpuReplayDev.scratch_cpu_va]
    mov rsi, qword [rbx + GpuReplayDev.scratch_size]
    call linux.munmap
    mov qword [rbx + GpuReplayDev.scratch_cpu_va], 0
.dc_sc_hdl:
    mov eax, dword [rbx + GpuReplayDev.scratch_handle]
    test eax, eax
    jz .dc_ctx
    mov dword [rsp + drm.DrmGemClose.handle], eax
    mov dword [rsp + drm.DrmGemClose.pad], 0
    mov rdi, r13
    mov esi, drm.DRM_IOCTL_GEM_CLOSE
    mov rdx, rsp
    call linux.ioctl
    mov dword [rbx + GpuReplayDev.scratch_handle], 0

    // 4. Free AMDGPU context
.dc_ctx:
    mov eax, dword [rbx + GpuReplayDev.ctx_id]
    test eax, eax
    jz .dc_fd
    mov dword [rsp + drm.DrmAmdgpuCtxIn.op], drm.AMDGPU_CTX_OP_FREE_CTX
    mov dword [rsp + drm.DrmAmdgpuCtxIn.flags], 0
    mov dword [rsp + drm.DrmAmdgpuCtxIn.ctx_id], eax
    mov dword [rsp + drm.DrmAmdgpuCtxIn.priority], 0
    mov rdi, r13
    mov esi, drm.DRM_IOCTL_AMDGPU_CTX
    mov rdx, rsp
    call linux.ioctl
    mov dword [rbx + GpuReplayDev.ctx_id], 0

    // 5. Close DRM fd
.dc_fd:
    mov rdi, r13
    call linux.close
    mov qword [rbx + GpuReplayDev.fd], -1

.dc_done:
    add rsp, 80
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

end
end
