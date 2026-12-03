// tests/defogger/fixtures/kfd/kfd_spin.asm — Pure-Kyogre Bounded Spin-Loop RDNA2 Compute Inferior
// Dispatches a bounded RDNA2 compute shader spin loop with a host-writable exit flag so Defogger
// can attach via AMDKFD DBG_TRAP, suspend the live wave, inspect CWSR state + PC disassembly +
// .defogger GPU provenance, resume the wave, and let it complete cleanly.
//
// Usage:
//   kfd_spin 1   (node 1: gpu_id=57311, renderD128, gfx1032)
//   kfd_spin 2   (node 2: gpu_id=6471,  renderD129, gfx1036)
//
// Protocol on stdout/stdin:
//   stdout: SPIN_READY pid=<pid> gpu=<gpu_id> queue=<qid> shader=<hex> out=<hex>\n
//   stdin:  any byte (or EOF) sets exit flag out[0]=1 so the wave exits immediately
//   stdout: SPIN_DONE iters=<dec> done=<hex>\n
//
// Safety:
//   - Bounded iteration count (MAX_ITERS) guarantees the shader terminates even without host flag
//   - Bounded wall-clock wait (10s) on CLOCK_MONOTONIC
//   - SIGTERM/SIGINT handler sets exit flag and requests clean teardown (NEVER wedges)
//   - Mandatory cleanup: DESTROY_QUEUE, UNMAP, FREE, RUNTIME_ENABLE(0), close

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/mem.asm" as mem
import "std/str.asm" as str
import "std/fmt.asm" as fmt
import "std/crypto/sha256.asm" as sha
import "std/gpu/amd/pm4_regs.asm" as apm4r
import "std/gpu/amd/gfx10_regs.asm" as ag10r
import "std/gpu/amd/pm4.asm" as apm4
import "std/gpu/amd/compute.asm" as acs
import "tools/defogger/platform/linux/sys.asm" as psys
import "tools/defogger/platform/linux/io.asm" as io
import "tools/defogger/target/kfd/abi.asm" as kabi
import "tools/defogger/target/kfd/sys.asm" as ksys

// ---- Bounded Spin-Loop RDNA2 Compute Shader (1x1x1 workgroup) ----
// out[0] (+0)  : exit flag (u32, host writes 1 to stop)
// out[4] (+4)  : started marker (shader writes 0x5350494E "SPIN")
// out[8] (+8)  : iteration counter (u32, incremented every iteration)
// out[12](+12) : done marker (shader writes 0x444F4E45 "DONE" before s_endpgm)
shader compute kfd_spin, local=(1, 1, 1)
    buffer  out       @ 0
    uniform max_iters @ 0

    let v_iter @ v0, v_max @ v1, v_flag @ v2, v_zero @ v3
    let off0 @ v4, off4 @ v5, off8 @ v6, off12 @ v7, v_tag @ v8

    off0   = 0
    off4   = 4
    off8   = 8
    off12  = 12
    v_zero = 0
    v_iter = 0
    v_max  = max_iters
    v_tag  = 0x5350494E
    store32 out[off4], v_tag

    while u32 v_iter < v_max do
        v_iter = v_iter + 1
        store32 out[off8], v_iter
        v_flag = load32 out[off0]
        if u32 v_flag != v_zero then
            v_iter = v_max
        end
    end

    v_tag = 0x444F4E45
    store32 out[off12], v_tag
    end_shader
end

NODE1_GPU_ID     = 57311
NODE1_CWSR_SIZE  = 13942784
NODE1_CWSR_ALLOC = 13983744
NODE1_CTL_SIZE   = 16384

NODE2_GPU_ID     = 6471
NODE2_CWSR_SIZE  = 700416
NODE2_CWSR_ALLOC = 704512
NODE2_CTL_SIZE   = 4096

RING_SIZE = 4096
EOP_SIZE  = 4096
PTR_SIZE  = 4096
WORK_SIZE = 65536

SPIN_TAG  = 0x5350494E
DONE_TAG  = 0x444F4E45
FENCE_VAL = 0xC0FFEE42
MAX_ITERS = 20000000

SYS_RT_SIGACTION = 13
SYS_RT_SIGRETURN = 15
SYS_GETPID       = 39
SA_RESTORER      = 0x04000000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

spin_sig_restorer:
    mov eax, SYS_RT_SIGRETURN
    syscall

contract spin_sig_handler
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, flags
    stack_max 0
    stack_net 0
end
spin_sig_handler:
    mov dword [g_stop], 1
    mov rax, qword [g_work_va]
    test rax, rax
    jz .done
    mov dword [rax + 0x1000], 1
.done:
    ret

contract read_sysfs_u32
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 96
    stack_net 0
end
read_sysfs_u32:
    frame save rbx, locals(buf: u8[32]), align 16
        mov rsi, rdi
        mov edi, sys.AT_FDCWD
        mov edx, sys.O_RDONLY | sys.O_CLOEXEC
        xor ecx, ecx
        call ksys.kfd_openat
        test rax, rax
        js .fail
        mov ebx, eax
        mov edi, ebx
        lea rsi, [rsp + frame.buf]
        mov edx, 31
        call ksys.kfd_read
        push rax
        mov edi, ebx
        call ksys.kfd_close
        pop rcx
        cmp rcx, 1
        jl .fail
        xor eax, eax
        xor edx, edx
    .lp:
        cmp rdx, rcx
        jae .done
        movzx r8d, byte [rsp + frame.buf + rdx]
        sub r8d, '0'
        cmp r8d, 9
        ja .done
        imul rax, rax, 10
        add rax, r8
        inc rdx
        jmp .lp
    .fail:
        xor eax, eax
    .done:
    end
    ret

contract alloc_map_gtt
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 160
    stack_net 0
end
alloc_map_gtt:
    frame save rbx, r12, r13, r14, r15, locals(alloc: kabi.KfdAllocMemArgs, map: kabi.KfdMapMemArgs, gpu_arr: u32), align 16
        mov rbx, rdi
        mov r12d, esi
        mov r13, rdx
        mov r14, rcx

        xor edi, edi
        mov rsi, rbx
        xor edx, edx
        mov ecx, sys.MAP_PRIVATE | sys.MAP_ANONYMOUS
        mov r8, -1
        xor r9d, r9d
        call psys.mmap
        cmp rax, -4096
        jae .fail
        mov r15, rax

        mov qword [rsp + frame.alloc + kabi.KfdAllocMemArgs.va_addr], r15
        mov qword [rsp + frame.alloc + kabi.KfdAllocMemArgs.size], rbx
        mov qword [rsp + frame.alloc + kabi.KfdAllocMemArgs.handle], 0
        mov qword [rsp + frame.alloc + kabi.KfdAllocMemArgs.mmap_offset], 0
        mov eax, dword [g_gpu_id]
        mov dword [rsp + frame.alloc + kabi.KfdAllocMemArgs.gpu_id], eax
        mov dword [rsp + frame.alloc + kabi.KfdAllocMemArgs.flags], r12d

        mov edi, dword [g_kfd_fd]
        mov esi, kabi.AMDKFD_IOC_ALLOC_MEMORY_OF_GPU
        lea rdx, [rsp + frame.alloc]
        call ksys.kfd_ioctl
        test rax, rax
        js .fail_unmap_va

        mov rdi, r15
        mov rsi, rbx
        mov edx, sys.PROT_READ | sys.PROT_WRITE
        mov ecx, sys.MAP_SHARED | sys.MAP_FIXED
        mov r8d, dword [g_drm_fd]
        mov r9, qword [rsp + frame.alloc + kabi.KfdAllocMemArgs.mmap_offset]
        call psys.mmap
        cmp rax, -4096
        jae .fail_free_bo

        mov rax, qword [rsp + frame.alloc + kabi.KfdAllocMemArgs.handle]
        mov qword [rsp + frame.map + kabi.KfdMapMemArgs.handle], rax
        mov eax, dword [g_gpu_id]
        mov dword [rsp + frame.gpu_arr], eax
        lea rax, [rsp + frame.gpu_arr]
        mov qword [rsp + frame.map + kabi.KfdMapMemArgs.device_ids_array_ptr], rax
        mov dword [rsp + frame.map + kabi.KfdMapMemArgs.n_devices], 1
        mov dword [rsp + frame.map + kabi.KfdMapMemArgs.n_success], 0

        mov edi, dword [g_kfd_fd]
        mov esi, kabi.AMDKFD_IOC_MAP_MEMORY_TO_GPU
        lea rdx, [rsp + frame.map]
        call ksys.kfd_ioctl
        test rax, rax
        js .fail_free_bo

        mov qword [r13], r15
        mov rax, qword [rsp + frame.alloc + kabi.KfdAllocMemArgs.handle]
        mov qword [r14], rax
        xor eax, eax
        jmp .done

    .fail_free_bo:
        push rax
        mov edi, dword [g_kfd_fd]
        mov esi, kabi.AMDKFD_IOC_FREE_MEMORY_OF_GPU
        lea rdx, [rsp + 8 + frame.alloc + kabi.KfdAllocMemArgs.handle]
        call ksys.kfd_ioctl
        pop rax
    .fail_unmap_va:
        push rax
        mov rdi, r15
        mov rsi, rbx
        call psys.munmap
        pop rax
    .fail:
    .done:
    end
    ret

contract free_unmap_gtt
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 112
    stack_net 0
end
free_unmap_gtt:
    frame save rbx, r12, r13, locals(unmap: kabi.KfdMapMemArgs, gpu_arr: u32, free_a: kabi.KfdFreeMemArgs), align 16
        mov rbx, rdi
        mov r12, rsi
        mov r13, rdx
        test r13, r13
        jz .done

        mov qword [rsp + frame.unmap + kabi.KfdMapMemArgs.handle], r13
        mov eax, dword [g_gpu_id]
        mov dword [rsp + frame.gpu_arr], eax
        lea rax, [rsp + frame.gpu_arr]
        mov qword [rsp + frame.unmap + kabi.KfdMapMemArgs.device_ids_array_ptr], rax
        mov dword [rsp + frame.unmap + kabi.KfdMapMemArgs.n_devices], 1
        mov dword [rsp + frame.unmap + kabi.KfdMapMemArgs.n_success], 0

        mov edi, dword [g_kfd_fd]
        mov esi, kabi.AMDKFD_IOC_UNMAP_MEMORY_FROM_GPU
        lea rdx, [rsp + frame.unmap]
        call ksys.kfd_ioctl

        mov qword [rsp + frame.free_a + kabi.KfdFreeMemArgs.handle], r13
        mov edi, dword [g_kfd_fd]
        mov esi, kabi.AMDKFD_IOC_FREE_MEMORY_OF_GPU
        lea rdx, [rsp + frame.free_a]
        call ksys.kfd_ioctl

        test rbx, rbx
        jz .done
        mov rdi, rbx
        mov rsi, r12
        call psys.munmap
    .done:
    end
    ret

contract _start
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r15, flags
    noreturn
end

_start:
    mov r12, qword [rsp]
    lea r13, [rsp + 8]
    sub rsp, 256

    mov dword [g_gpu_id], NODE1_GPU_ID
    mov dword [g_cwsr_size], NODE1_CWSR_SIZE
    mov dword [g_cwsr_alloc], NODE1_CWSR_ALLOC
    mov dword [g_ctl_size], NODE1_CTL_SIZE
    lea rax, [rel s_render128]
    mov qword [g_drm_path], rax
    mov dword [g_kfd_fd], -1
    mov dword [g_drm_fd], -1
    mov dword [g_other_drm_fd], -1
    mov dword [g_other_gpu_id], NODE2_GPU_ID
    lea rax, [rel s_render129]
    mov qword [g_other_drm_path], rax
    mov dword [g_queue_ok], 0
    mov dword [g_rt_ok], 0
    mov dword [g_stop], 0
    mov qword [g_db_map], 0
    mov qword [g_work_va], 0

    // Query live per-boot KFD topology gpu_ids from sysfs (fallback to compile-time constants)
    lea rdi, [rel s_sysfs_n1_id]
    call read_sysfs_u32
    test eax, eax
    jz .n1_id_def
    mov dword [g_gpu_id], eax
.n1_id_def:
    lea rdi, [rel s_sysfs_n2_id]
    call read_sysfs_u32
    test eax, eax
    jz .n2_id_def
    mov dword [g_other_gpu_id], eax
.n2_id_def:

    cmp r12, 2
    jb .args_done
    mov rdi, qword [r13 + 8]
    lea rsi, [rel s_arg_2]
    call str.eq
    test rax, rax
    jz .args_done
    mov eax, dword [g_gpu_id]
    mov ecx, dword [g_other_gpu_id]
    mov dword [g_gpu_id], ecx
    mov dword [g_other_gpu_id], eax
    mov dword [g_cwsr_size], NODE2_CWSR_SIZE
    mov dword [g_cwsr_alloc], NODE2_CWSR_ALLOC
    mov dword [g_ctl_size], NODE2_CTL_SIZE
    lea rax, [rel s_render129]
    mov qword [g_drm_path], rax
    lea rax, [rel s_render128]
    mov qword [g_other_drm_path], rax
.args_done:

    // Install SIGTERM/SIGINT handlers so termination always sets exit flag cleanly
    lea rax, [rel spin_sig_handler]
    mov qword [rsp + 0], rax
    mov qword [rsp + 8], SA_RESTORER
    lea rax, [rel spin_sig_restorer]
    mov qword [rsp + 16], rax
    mov qword [rsp + 24], 0

    mov eax, SYS_RT_SIGACTION
    mov edi, 15                     // SIGTERM
    mov rsi, rsp
    xor edx, edx
    mov r10d, 8
    syscall

    mov eax, SYS_RT_SIGACTION
    mov edi, 2                      // SIGINT
    mov rsi, rsp
    xor edx, edx
    mov r10d, 8
    syscall

    // Allow sibling Defogger tracer under Yama ptrace_scope=1
    mov eax, 157                    // SYS_prctl
    mov edi, 0x59616D61             // PR_SET_PTRACER
    mov rsi, -1                     // PR_SET_PTRACER_ANY
    xor edx, edx
    xor r10d, r10d
    xor r8d, r8d
    syscall

    // 1. Open /dev/kfd
    mov edi, sys.AT_FDCWD
    lea rsi, [rel s_kfd_path]
    mov edx, sys.O_RDWR | sys.O_CLOEXEC
    xor ecx, ecx
    call ksys.kfd_openat
    test rax, rax
    js .fail_exit
    mov dword [g_kfd_fd], eax

    // 2. Open renderD128 / renderD129
    mov edi, sys.AT_FDCWD
    mov rsi, qword [g_drm_path]
    mov edx, sys.O_RDWR | sys.O_CLOEXEC
    xor ecx, ecx
    call ksys.kfd_openat
    test rax, rax
    js .fail_exit
    mov dword [g_drm_fd], eax

    // 2b. Deterministically sync amdgpu_vm_init()'s async SDMA root-PD clear
    mov eax, 32                     // SYS_dup
    mov edi, dword [g_drm_fd]
    syscall
    test rax, rax
    js .fail_exit
    mov edi, eax
    call ksys.kfd_close

    // 3. ACQUIRE_VM on target GPU
    mov eax, dword [g_drm_fd]
    mov dword [rsp + kabi.KfdAcquireVmArgs.drm_fd], eax
    mov eax, dword [g_gpu_id]
    mov dword [rsp + kabi.KfdAcquireVmArgs.gpu_id], eax
    mov edi, dword [g_kfd_fd]
    mov esi, kabi.AMDKFD_IOC_ACQUIRE_VM
    mov rdx, rsp
    call ksys.kfd_ioctl
    test rax, rax
    js .fail_exit

    // 3b. Best-effort ACQUIRE_VM on sibling GPU node (matching libhsakmt's topology init).
    // Avoids Linux 7.2.15 suspend_queues() NULL deref on pdd->drm_priv when suspending
    // a non-last PDD (e.g. gfx1032) on a multi-GPU host (see docs/defogger/gpu-waves.md).
    mov edi, sys.AT_FDCWD
    mov rsi, qword [g_other_drm_path]
    mov edx, sys.O_RDWR | sys.O_CLOEXEC
    xor ecx, ecx
    call ksys.kfd_openat
    test rax, rax
    js .skip_other_vm
    mov dword [g_other_drm_fd], eax
    mov eax, 32                     // SYS_dup -> close triggers amdgpu_flush()
    mov edi, dword [g_other_drm_fd]
    syscall
    test rax, rax
    js .skip_other_vm
    mov edi, eax
    call ksys.kfd_close
    mov eax, dword [g_other_drm_fd]
    mov dword [rsp + kabi.KfdAcquireVmArgs.drm_fd], eax
    mov eax, dword [g_other_gpu_id]
    mov dword [rsp + kabi.KfdAcquireVmArgs.gpu_id], eax
    mov edi, dword [g_kfd_fd]
    mov esi, kabi.AMDKFD_IOC_ACQUIRE_VM
    mov rdx, rsp
    call ksys.kfd_ioctl
    test rax, rax
    js .fail_exit
.skip_other_vm:

    // 4. RUNTIME_ENABLE (ENABLE | TTMP_SAVE)
    lea rax, [g_rdebug]
    mov qword [rsp + kabi.KfdRuntimeEnableArgs.r_debug], rax
    mov dword [rsp + kabi.KfdRuntimeEnableArgs.mode_mask], kabi.KFD_RUNTIME_ENABLE_MODE_ENABLE_MASK | kabi.KFD_RUNTIME_ENABLE_MODE_TTMP_SAVE_MASK
    mov dword [rsp + kabi.KfdRuntimeEnableArgs.capabilities_mask], 0
    mov edi, dword [g_kfd_fd]
    mov esi, kabi.AMDKFD_IOC_RUNTIME_ENABLE
    mov rdx, rsp
    call ksys.kfd_ioctl
    test rax, rax
    js .fail_exit
    mov dword [g_rt_ok], 1

    // 5. Allocate & map GTT buffers (EXECUTABLE required for CPF ring fetch & shader SQ fetch)
    mov r14d, kabi.KFD_IOC_ALLOC_MEM_FLAGS_GTT | kabi.KFD_IOC_ALLOC_MEM_FLAGS_WRITABLE | kabi.KFD_IOC_ALLOC_MEM_FLAGS_EXECUTABLE | kabi.KFD_IOC_ALLOC_MEM_FLAGS_COHERENT | kabi.KFD_IOC_ALLOC_MEM_FLAGS_UNCACHED

    mov edi, RING_SIZE
    mov esi, r14d
    lea rdx, [g_ring_va]
    lea rcx, [g_ring_hdl]
    call alloc_map_gtt
    test rax, rax
    js .fail_exit

    mov edi, EOP_SIZE
    mov esi, r14d
    lea rdx, [g_eop_va]
    lea rcx, [g_eop_hdl]
    call alloc_map_gtt
    test rax, rax
    js .fail_exit

    mov edi, PTR_SIZE
    mov esi, r14d
    lea rdx, [g_wptr_va]
    lea rcx, [g_wptr_hdl]
    call alloc_map_gtt
    test rax, rax
    js .fail_exit

    mov edi, PTR_SIZE
    mov esi, r14d
    lea rdx, [g_rptr_va]
    lea rcx, [g_rptr_hdl]
    call alloc_map_gtt
    test rax, rax
    js .fail_exit

    mov edi, dword [g_cwsr_alloc]
    mov esi, r14d
    lea rdx, [g_cwsr_va]
    lea rcx, [g_cwsr_hdl]
    call alloc_map_gtt
    test rax, rax
    js .fail_exit

    mov edi, WORK_SIZE
    mov esi, r14d
    lea rdx, [g_work_va]
    lea rcx, [g_work_hdl]
    call alloc_map_gtt
    test rax, rax
    js .fail_exit

    mov rdi, qword [g_ring_va]
    mov esi, RING_SIZE
    call mem.zero
    mov rdi, qword [g_eop_va]
    mov esi, EOP_SIZE
    call mem.zero
    mov rdi, qword [g_wptr_va]
    mov esi, PTR_SIZE
    call mem.zero
    mov rdi, qword [g_rptr_va]
    mov esi, PTR_SIZE
    call mem.zero
    mov rdi, qword [g_work_va]
    mov esi, WORK_SIZE
    call mem.zero

    // Copy RDNA2 spin shader bytes to g_work_va + 0
    mov rdi, qword [g_work_va]
    lea rsi, [rel kfd_spin_code]
    mov edx, kfd_spin_code_end - kfd_spin_code
    call mem.copy

    // 6. CREATE_QUEUE (PM4 compute)
    mov rdi, rsp
    mov esi, kabi.KfdCreateQueueArgs.SIZE
    call mem.zero

    mov rax, qword [g_ring_va]
    mov qword [rsp + kabi.KfdCreateQueueArgs.ring_base_address], rax
    mov rax, qword [g_wptr_va]
    mov qword [rsp + kabi.KfdCreateQueueArgs.write_pointer_address], rax
    mov rax, qword [g_rptr_va]
    mov qword [rsp + kabi.KfdCreateQueueArgs.read_pointer_address], rax
    mov dword [rsp + kabi.KfdCreateQueueArgs.ring_size], RING_SIZE
    mov eax, dword [g_gpu_id]
    mov dword [rsp + kabi.KfdCreateQueueArgs.gpu_id], eax
    mov dword [rsp + kabi.KfdCreateQueueArgs.queue_type], kabi.KFD_IOC_QUEUE_TYPE_COMPUTE
    mov dword [rsp + kabi.KfdCreateQueueArgs.queue_percentage], kabi.KFD_MAX_QUEUE_PERCENTAGE
    mov dword [rsp + kabi.KfdCreateQueueArgs.queue_priority], 7
    mov rax, qword [g_eop_va]
    mov qword [rsp + kabi.KfdCreateQueueArgs.eop_buffer_address], rax
    mov qword [rsp + kabi.KfdCreateQueueArgs.eop_buffer_size], EOP_SIZE
    mov rax, qword [g_cwsr_va]
    mov qword [rsp + kabi.KfdCreateQueueArgs.ctx_save_restore_address], rax
    mov eax, dword [g_cwsr_size]
    mov dword [rsp + kabi.KfdCreateQueueArgs.ctx_save_restore_size], eax
    mov eax, dword [g_ctl_size]
    mov dword [rsp + kabi.KfdCreateQueueArgs.ctl_stack_size], eax

    mov edi, dword [g_kfd_fd]
    mov esi, kabi.AMDKFD_IOC_CREATE_QUEUE
    mov rdx, rsp
    call ksys.kfd_ioctl
    test rax, rax
    js .fail_exit

    mov eax, dword [rsp + kabi.KfdCreateQueueArgs.queue_id]
    mov dword [g_queue_id], eax
    mov dword [g_queue_ok], 1
    mov rax, qword [rsp + kabi.KfdCreateQueueArgs.doorbell_offset]
    mov qword [g_db_off], rax

    // 7. mmap doorbell (8192B)
    xor edi, edi
    mov esi, 8192
    mov edx, sys.PROT_READ | sys.PROT_WRITE
    mov ecx, sys.MAP_SHARED
    mov r8d, dword [g_kfd_fd]
    mov r9, qword [g_db_off]
    and r9, -8192
    call psys.mmap
    cmp rax, -4096
    jae .fail_exit
    mov qword [g_db_map], rax

    // 8. Build PM4 compute dispatch + RELEASE_MEM fence
    lea rdi, [g_pm4]
    mov rsi, qword [g_ring_va]
    mov edx, RING_SIZE >> 2
    call apm4.amd_pm4_init

    lea rdi, [g_desc]
    mov esi, acs.AmdCsDispatchDesc.SIZE
    call mem.zero
    mov rax, qword [g_work_va]
    mov qword [g_desc + acs.AmdCsDispatchDesc.shader_gpu_va], rax
    mov dword [g_desc + acs.AmdCsDispatchDesc.vgprs], kfd_spin_code.FULLREGS
    mov dword [g_desc + acs.AmdCsDispatchDesc.lds_blocks], kfd_spin_code.CONSTVEC4S
    mov dword [g_desc + acs.AmdCsDispatchDesc.local_x], 1
    mov dword [g_desc + acs.AmdCsDispatchDesc.local_y], 1
    mov dword [g_desc + acs.AmdCsDispatchDesc.local_z], 1
    mov dword [g_desc + acs.AmdCsDispatchDesc.grid_x], 1
    mov dword [g_desc + acs.AmdCsDispatchDesc.grid_y], 1
    mov dword [g_desc + acs.AmdCsDispatchDesc.grid_z], 1
    mov rax, qword [g_work_va]
    add rax, 0x1000
    mov qword [g_desc + acs.AmdCsDispatchDesc.buf_va + 0], rax
    mov dword [g_desc + acs.AmdCsDispatchDesc.uniforms + 0], MAX_ITERS

    lea rdi, [g_pm4]
    lea rsi, [g_desc]
    call acs.amd_cs_emit_dispatch
    test rax, rax
    jz .fail_exit

    lea rdi, [g_pm4]
    mov esi, ag10r.BOTTOM_OF_PIPE_TS
    mov edx, apm4r.EOP_DATA_SEL_VALUE_32 | apm4r.EOP_DST_SEL_MEM
    mov rcx, qword [g_work_va]
    add rcx, 0x2010
    mov r8d, FENCE_VAL
    mov r9d, apm4r.GCR_GL2_WB
    call apm4.amd_pm4_emit_release_mem
    test rax, rax
    jz .fail_exit

    // 9. Submit: write wptr and ring 64-bit doorbell
    mov r14, qword [g_pm4 + apm4.AmdPm4Stream.dwords]
    mov rax, qword [g_wptr_va]
    mov qword [rax], r14
    mfence
    mov rcx, qword [g_db_off]
    and ecx, 0x1FFF
    mov rdx, qword [g_db_map]
    mov qword [rdx + rcx], r14
    mfence

    // 10. Wait up to 2s for shader to write SPIN_TAG to out[4]
    call ksys.kfd_clock_monotonic_ns
    mov r15d, 2000000000
    add r15, rax
.wait_start:
    mov rax, qword [g_work_va]
    cmp dword [rax + 0x1004], SPIN_TAG
    je .started
    pause
    call ksys.kfd_clock_monotonic_ns
    cmp rax, r15
    jb .wait_start
    mov r12d, 3
    jmp .cleanup

.started:
    // Print SPIN_READY pid=<pid> gpu=<gpu_id> queue=<qid> shader=<hex> out=<hex>\n
    lea rdi, [rel s_ready_pid]
    call io.write_cstr
    mov eax, SYS_GETPID
    syscall
    mov rdi, rax
    call io.write_dec64
    lea rdi, [rel s_ready_gpu]
    call io.write_cstr
    mov edi, dword [g_gpu_id]
    call io.write_dec64
    lea rdi, [rel s_ready_q]
    call io.write_cstr
    mov edi, dword [g_queue_id]
    call io.write_dec64
    lea rdi, [rel s_ready_sh]
    call io.write_cstr
    mov rdi, qword [g_work_va]
    call io.write_hex64
    lea rdi, [rel s_ready_out]
    call io.write_cstr
    mov rdi, qword [g_work_va]
    add rdi, 0x1000
    call io.write_hex64
    call io.write_nl

    // 11. Poll stdin (non-blocking 10ms slices) + fence until done (max 10s wall clock)
    call ksys.kfd_clock_monotonic_ns
    mov r15, 10000000000
    add r15, rax

.wait_done:
    mov rax, qword [g_work_va]
    cmp dword [rax + 0x2010], FENCE_VAL
    je .done_ok

    // Check if stdin has a byte (or EOF) -> set exit flag out[0] = 1
    mov dword [rsp + 0], sys.STDIN
    mov word [rsp + 4], sys.POLLIN
    mov word [rsp + 6], 0
    mov rdi, rsp
    mov esi, 1
    mov edx, 10
    call ksys.kfd_poll
    cmp rax, 0
    jle .chk_stop
    mov edi, sys.STDIN
    lea rsi, [rsp + 16]
    mov edx, 1
    call ksys.kfd_read
    mov rax, qword [g_work_va]
    mov dword [rax + 0x1000], 1
    mfence
.chk_stop:
    cmp dword [g_stop], 0
    je .chk_dl
    mov rax, qword [g_work_va]
    mov dword [rax + 0x1000], 1
    mfence
.chk_dl:
    call ksys.kfd_clock_monotonic_ns
    cmp rax, r15
    jb .wait_done

    // Deadline reached: force exit flag and give 1s for shader to retire
    mov rax, qword [g_work_va]
    mov dword [rax + 0x1000], 1
    mfence
    add r15, 1000000000
.drain_lp:
    mov rax, qword [g_work_va]
    cmp dword [rax + 0x2010], FENCE_VAL
    je .done_ok
    pause
    call ksys.kfd_clock_monotonic_ns
    cmp rax, r15
    jb .drain_lp
    mov r12d, 4
    jmp .cleanup

.done_ok:
    lea rdi, [rel s_done_iters]
    call io.write_cstr
    mov rax, qword [g_work_va]
    mov edi, dword [rax + 0x1008]
    call io.write_dec64
    lea rdi, [rel s_done_tag]
    call io.write_cstr
    mov rax, qword [g_work_va]
    mov edi, dword [rax + 0x100C]
    call io.write_hex32
    call io.write_nl
    xor r12d, r12d
    jmp .cleanup

.fail_exit:
    mov r12d, 2

.cleanup:
    cmp dword [g_queue_ok], 0
    je .cl_db
    mov eax, dword [g_queue_id]
    mov dword [rsp + kabi.KfdDestroyQueueArgs.queue_id], eax
    mov dword [rsp + kabi.KfdDestroyQueueArgs.pad], 0
    mov edi, dword [g_kfd_fd]
    mov esi, kabi.AMDKFD_IOC_DESTROY_QUEUE
    mov rdx, rsp
    call ksys.kfd_ioctl

.cl_db:
    mov rdi, qword [g_db_map]
    test rdi, rdi
    jz .cl_bos
    mov esi, 8192
    call psys.munmap

.cl_bos:
    mov rdi, qword [g_work_va]
    mov esi, WORK_SIZE
    mov rdx, qword [g_work_hdl]
    call free_unmap_gtt

    mov rdi, qword [g_cwsr_va]
    mov esi, dword [g_cwsr_alloc]
    mov rdx, qword [g_cwsr_hdl]
    call free_unmap_gtt

    mov rdi, qword [g_rptr_va]
    mov esi, PTR_SIZE
    mov rdx, qword [g_rptr_hdl]
    call free_unmap_gtt

    mov rdi, qword [g_wptr_va]
    mov esi, PTR_SIZE
    mov rdx, qword [g_wptr_hdl]
    call free_unmap_gtt

    mov rdi, qword [g_eop_va]
    mov esi, EOP_SIZE
    mov rdx, qword [g_eop_hdl]
    call free_unmap_gtt

    mov rdi, qword [g_ring_va]
    mov esi, RING_SIZE
    mov rdx, qword [g_ring_hdl]
    call free_unmap_gtt

    cmp dword [g_rt_ok], 0
    je .cl_fds
    mov qword [rsp + kabi.KfdRuntimeEnableArgs.r_debug], 0
    mov dword [rsp + kabi.KfdRuntimeEnableArgs.mode_mask], 0
    mov dword [rsp + kabi.KfdRuntimeEnableArgs.capabilities_mask], 0
    mov edi, dword [g_kfd_fd]
    mov esi, kabi.AMDKFD_IOC_RUNTIME_ENABLE
    mov rdx, rsp
    call ksys.kfd_ioctl

.cl_fds:
    mov edi, dword [g_other_drm_fd]
    test edi, edi
    js .cl_drm
    call ksys.kfd_close
.cl_drm:
    mov edi, dword [g_drm_fd]
    test edi, edi
    js .cl_kfd
    call ksys.kfd_close
.cl_kfd:
    mov edi, dword [g_kfd_fd]
    test edi, edi
    js .do_exit
    call ksys.kfd_close

.do_exit:
    mov edi, r12d
    call linux.exit

emit mem.text
emit str.text
emit fmt.text
emit sha.text
emit linux.text
emit apm4.text
emit acs.text
emit psys.text
emit io.text
emit ksys.text

align 256
kfd_spin_code:
    emit kfd_spin as amd_rdna2
kfd_spin_code_end:

s_kfd_path:   byte "/dev/kfd", 0
s_render128:  byte "/dev/dri/renderD128", 0
s_render129:  byte "/dev/dri/renderD129", 0
s_sysfs_n1_id: byte "/sys/class/kfd/kfd/topology/nodes/1/gpu_id", 0
s_sysfs_n2_id: byte "/sys/class/kfd/kfd/topology/nodes/2/gpu_id", 0
s_arg_2:      byte "2", 0
s_ready_pid:  byte "SPIN_READY pid=", 0
s_ready_gpu:  byte " gpu=", 0
s_ready_q:    byte " queue=", 0
s_ready_sh:   byte " shader=", 0
s_ready_out:  byte " out=", 0
s_done_iters: byte "SPIN_DONE iters=", 0
s_done_tag:   byte " done=", 0

align 4096
text_end:

rw_start:
file_end:

region bss, nobits
    g_kfd_fd:         reserve i32, align=4
    g_drm_fd:         reserve i32, align=4
    g_other_drm_fd:   reserve i32, align=4
    g_gpu_id:         reserve u32, align=4
    g_other_gpu_id:   reserve u32, align=4
    g_cwsr_size:      reserve u32, align=4
    g_cwsr_alloc:     reserve u32, align=4
    g_ctl_size:       reserve u32, align=4
    g_queue_id:       reserve u32, align=4
    g_queue_ok:       reserve u32, align=4
    g_rt_ok:          reserve u32, align=4
    g_stop:           reserve u32, align=4
    g_drm_path:       reserve u64, align=8
    g_other_drm_path: reserve u64, align=8
    g_db_off:     reserve u64, align=8
    g_db_map:     reserve u64, align=8
    g_rdebug:     reserve u64[4], align=8
    g_ring_va:    reserve u64, align=8
    g_ring_hdl:   reserve u64, align=8
    g_eop_va:     reserve u64, align=8
    g_eop_hdl:    reserve u64, align=8
    g_wptr_va:    reserve u64, align=8
    g_wptr_hdl:   reserve u64, align=8
    g_rptr_va:    reserve u64, align=8
    g_rptr_hdl:   reserve u64, align=8
    g_cwsr_va:    reserve u64, align=8
    g_cwsr_hdl:   reserve u64, align=8
    g_work_va:    reserve u64, align=8
    g_work_hdl:   reserve u64, align=8
    g_pm4:        reserve apm4.AmdPm4Stream, align=8
    g_desc:       reserve acs.AmdCsDispatchDesc, align=8
end
emit bss
bss_end:
