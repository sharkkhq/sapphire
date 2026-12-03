// tests/defogger/fixtures/kfd/kfd_compute.asm — Minimal Pure-Kyogre AMDKFD Compute Inferior
// Tests gpu-live.md §6.B step 8 independently on gfx1032 (node 1, renderD128) or gfx1036 (node 2, renderD129).
// Usage:
//   kfd_compute 1 [--wait-dispatch]   (node 1: gpu_id=57311, renderD128, gfx1032/100301)
//   kfd_compute 2 [--wait-dispatch]   (node 2: gpu_id=6471,  renderD129, gfx1036/100306)
//
// Zero libc, pure Kyogre assembly, compiles its own RDNA2 compute shader via `emit ... as amd_rdna2`.
// Every hardware wait is strictly bounded by CLOCK_MONOTONIC timeout (2s normal, 5s --wait-dispatch).
// Mandatory cleanup on every exit path: DESTROY_QUEUE, UNMAP, FREE, RUNTIME_ENABLE(0), close.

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

// ---- Portable Kyogre RDNA2 Compute Shader (1x1x1 workgroup, writes known magic words) ----
shader compute kfd_stamp, local=(1, 1, 1)
    buffer  out @ 0
    uniform m0  @ 0
    uniform m1  @ 1

    let v_m0 @ v0, v_m1 @ v1, v_sum @ v2, v_id @ v3
    let off0 @ v4, off4 @ v5, off8 @ v6, off12 @ v7

    v_m0  = m0
    v_m1  = m1
    v_sum = v_m0 ^ v_m1
    v_id  = global_id.x

    off0  = 0
    off4  = 4
    off8  = 8
    off12 = 12

    store32 out[off0],  v_m0
    store32 out[off4],  v_m1
    store32 out[off8],  v_sum
    store32 out[off12], v_id
    end_shader
end

// GPU node constants from /sys/class/kfd/kfd/topology/nodes/{1,2} & kfd_queue.c
NODE1_GPU_ID     = 57311
NODE1_CWSR_SIZE  = 13942784     // topo cwsr_size (0xD4C000)
NODE1_CWSR_ALLOC = 13983744     // ALIGN(cwsr_size + 40960, 4096) (0xD56000)
NODE1_CTL_SIZE   = 16384        // topo ctl_stack_size (0x4000)

NODE2_GPU_ID     = 6471
NODE2_CWSR_SIZE  = 700416       // topo cwsr_size (0xAB000)
NODE2_CWSR_ALLOC = 704512       // ALIGN(cwsr_size + 2048, 4096) (0xAC000)
NODE2_CTL_SIZE   = 4096         // topo ctl_stack_size (0x1000)

RING_SIZE = 4096
EOP_SIZE  = 4096
PTR_SIZE  = 4096
WORK_SIZE = 65536

MAGIC0    = 0xCAFEBABE
MAGIC1    = 0x12345678
FENCE_VAL = 0xC0FFEE42

// ---- W^X ELF64 Executable Header ----
ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

// Helper: alloc_map_gtt(size=rdi, flags=rsi, out_va=rdx, out_handle=rcx) -> rax = 0 or -errno
// Reserves a CPU VA via anonymous PROT_NONE mmap, allocates KFD GTT BO at that exact VA,
// maps it to GPU, and MAP_FIXED mmaps it on drm_fd so CPU VA == GPU VA!
contract alloc_map_gtt
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 160
    stack_net 0
end
alloc_map_gtt:
    frame save rbx, r12, r13, r14, r15, locals(alloc: kabi.KfdAllocMemArgs, map: kabi.KfdMapMemArgs, gpu_arr: u32), align 16
        mov rbx, rdi                // size
        mov r12d, esi               // flags
        mov r13, rdx                // out_va*
        mov r14, rcx                // out_handle*

        // 1. Reserve VA in user space (guaranteed within KFD 47-bit GPUVM aperture)
        xor edi, edi
        mov rsi, rbx
        xor edx, edx                // PROT_NONE
        mov ecx, sys.MAP_PRIVATE | sys.MAP_ANONYMOUS
        mov r8, -1
        xor r9d, r9d
        call psys.mmap
        cmp rax, -4096
        jae .fail
        mov r15, rax                // va

        // 2. AMDKFD_IOC_ALLOC_MEMORY_OF_GPU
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

        // 3. MAP_FIXED mmap on drm_fd at exact same VA
        mov rdi, r15
        mov rsi, rbx
        mov edx, sys.PROT_READ | sys.PROT_WRITE
        mov ecx, sys.MAP_SHARED | sys.MAP_FIXED
        mov r8d, dword [g_drm_fd]
        mov r9, qword [rsp + frame.alloc + kabi.KfdAllocMemArgs.mmap_offset]
        call psys.mmap
        cmp rax, -4096
        jae .fail_free_bo

        // 4. AMDKFD_IOC_MAP_MEMORY_TO_GPU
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

// Helper: free_unmap_gtt(va=rdi, size=rsi, handle=rdx)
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
    mov r12, qword [rsp]            // argc
    lea r13, [rsp + 8]              // argv
    sub rsp, 256

    // Defaults: node 1 (gfx1032)
    mov dword [g_gpu_id], NODE1_GPU_ID
    mov dword [g_cwsr_size], NODE1_CWSR_SIZE
    mov dword [g_cwsr_alloc], NODE1_CWSR_ALLOC
    mov dword [g_ctl_size], NODE1_CTL_SIZE
    lea rax, [rel s_render128]
    mov qword [g_drm_path], rax
    mov dword [g_wait_disp], 0
    mov dword [g_kfd_fd], -1
    mov dword [g_drm_fd], -1
    mov dword [g_queue_ok], 0
    mov dword [g_rt_ok], 0
    mov qword [g_db_map], 0

    // Parse argv[1] = "1" | "2"
    cmp r12, 2
    jb .args_done
    mov rdi, qword [r13 + 8]
    lea rsi, [rel s_arg_2]
    call str.eq
    test rax, rax
    jz .chk_arg2
    mov dword [g_gpu_id], NODE2_GPU_ID
    mov dword [g_cwsr_size], NODE2_CWSR_SIZE
    mov dword [g_cwsr_alloc], NODE2_CWSR_ALLOC
    mov dword [g_ctl_size], NODE2_CTL_SIZE
    lea rax, [rel s_render129]
    mov qword [g_drm_path], rax
.chk_arg2:
    cmp r12, 3
    jb .args_done
    mov rdi, qword [r13 + 16]
    lea rsi, [rel s_arg_wait]
    call str.eq
    test rax, rax
    jz .args_done
    mov dword [g_wait_disp], 1
.args_done:

    // Allow sibling Defogger tracer under Yama ptrace_scope=1
    mov eax, 157                    // SYS_prctl
    mov edi, 0x59616D61             // PR_SET_PTRACER
    mov rsi, -1                     // PR_SET_PTRACER_ANY
    xor edx, edx
    xor r10d, r10d
    xor r8d, r8d
    syscall

    // 1. Open /dev/kfd
    mov dword [g_step], 1
    mov edi, sys.AT_FDCWD
    lea rsi, [rel s_kfd_path]
    mov edx, sys.O_RDWR | sys.O_CLOEXEC
    xor ecx, ecx
    call ksys.kfd_openat
    test rax, rax
    js .fail_kfd_open
    mov dword [g_kfd_fd], eax

    // 2. GET_VERSION
    mov qword [rsp + 0], 0
    mov edi, dword [g_kfd_fd]
    mov esi, kabi.AMDKFD_IOC_GET_VERSION
    mov rdx, rsp
    call ksys.kfd_ioctl
    test rax, rax
    js .fail_step

    // 3. Open renderD128 / renderD129
    mov edi, sys.AT_FDCWD
    mov rsi, qword [g_drm_path]
    mov edx, sys.O_RDWR | sys.O_CLOEXEC
    xor ecx, ecx
    call ksys.kfd_openat
    test rax, rax
    js .fail_step
    mov dword [g_drm_fd], eax

    // 3b. Synchronize amdgpu_vm_init()'s async SDMA root-PD clear before ACQUIRE_VM.
    // Linux amdgpu_vm_make_compute() resets vm->last_update to a stub fence without
    // waiting on vm->root.bo when !use_cpu_for_update (SDMA VM updates). Closing a
    // dup'd render fd invokes amdgpu_flush() -> amdgpu_vm_wait_idle(&fpriv->vm)
    // deterministically (matching libdrm's fcntl(F_DUPFD_CLOEXEC)+close).
    mov eax, 32                     // SYS_dup
    mov edi, dword [g_drm_fd]
    syscall
    test rax, rax
    js .fail_step
    mov edi, eax
    call ksys.kfd_close

    // 4. ACQUIRE_VM(drm_fd, gpu_id)
    mov dword [g_step], 4
    mov eax, dword [g_drm_fd]
    mov dword [rsp + kabi.KfdAcquireVmArgs.drm_fd], eax
    mov eax, dword [g_gpu_id]
    mov dword [rsp + kabi.KfdAcquireVmArgs.gpu_id], eax
    mov edi, dword [g_kfd_fd]
    mov esi, kabi.AMDKFD_IOC_ACQUIRE_VM
    mov rdx, rsp
    call ksys.kfd_ioctl
    test rax, rax
    js .fail_step

    // 5. RUNTIME_ENABLE (must precede CREATE_QUEUE)
    mov dword [g_step], 5
    lea rax, [g_rdebug]
    mov qword [rsp + kabi.KfdRuntimeEnableArgs.r_debug], rax
    mov dword [rsp + kabi.KfdRuntimeEnableArgs.mode_mask], kabi.KFD_RUNTIME_ENABLE_MODE_ENABLE_MASK | kabi.KFD_RUNTIME_ENABLE_MODE_TTMP_SAVE_MASK
    mov dword [rsp + kabi.KfdRuntimeEnableArgs.capabilities_mask], 0
    mov edi, dword [g_kfd_fd]
    mov esi, kabi.AMDKFD_IOC_RUNTIME_ENABLE
    mov rdx, rsp
    call ksys.kfd_ioctl
    test rax, rax
    js .fail_step
    mov dword [g_rt_ok], 1

    // 6. Allocate & map GTT buffers (ring, eop, wptr, rptr, cwsr, work)
    // Note: EXECUTABLE is required on ring (CPF fetches PM4 packets with execute permission;
    // omitting it triggers UTCL2 CPF PERMISSION_FAULTS=0x8 on GFX10.3).
    mov dword [g_step], 6
    mov edi, RING_SIZE
    mov esi, kabi.KFD_IOC_ALLOC_MEM_FLAGS_GTT | kabi.KFD_IOC_ALLOC_MEM_FLAGS_WRITABLE | kabi.KFD_IOC_ALLOC_MEM_FLAGS_EXECUTABLE | kabi.KFD_IOC_ALLOC_MEM_FLAGS_COHERENT | kabi.KFD_IOC_ALLOC_MEM_FLAGS_UNCACHED
    lea rdx, [g_ring_va]
    lea rcx, [g_ring_hdl]
    call alloc_map_gtt
    test rax, rax
    js .fail_step

    mov edi, EOP_SIZE
    mov esi, kabi.KFD_IOC_ALLOC_MEM_FLAGS_GTT | kabi.KFD_IOC_ALLOC_MEM_FLAGS_WRITABLE | kabi.KFD_IOC_ALLOC_MEM_FLAGS_EXECUTABLE | kabi.KFD_IOC_ALLOC_MEM_FLAGS_COHERENT | kabi.KFD_IOC_ALLOC_MEM_FLAGS_UNCACHED
    lea rdx, [g_eop_va]
    lea rcx, [g_eop_hdl]
    call alloc_map_gtt
    test rax, rax
    js .fail_step

    mov edi, PTR_SIZE
    mov esi, kabi.KFD_IOC_ALLOC_MEM_FLAGS_GTT | kabi.KFD_IOC_ALLOC_MEM_FLAGS_WRITABLE | kabi.KFD_IOC_ALLOC_MEM_FLAGS_EXECUTABLE | kabi.KFD_IOC_ALLOC_MEM_FLAGS_COHERENT | kabi.KFD_IOC_ALLOC_MEM_FLAGS_UNCACHED
    lea rdx, [g_wptr_va]
    lea rcx, [g_wptr_hdl]
    call alloc_map_gtt
    test rax, rax
    js .fail_step

    mov edi, PTR_SIZE
    mov esi, kabi.KFD_IOC_ALLOC_MEM_FLAGS_GTT | kabi.KFD_IOC_ALLOC_MEM_FLAGS_WRITABLE | kabi.KFD_IOC_ALLOC_MEM_FLAGS_EXECUTABLE | kabi.KFD_IOC_ALLOC_MEM_FLAGS_COHERENT | kabi.KFD_IOC_ALLOC_MEM_FLAGS_UNCACHED
    lea rdx, [g_rptr_va]
    lea rcx, [g_rptr_hdl]
    call alloc_map_gtt
    test rax, rax
    js .fail_step

    mov edi, dword [g_cwsr_alloc]
    mov esi, kabi.KFD_IOC_ALLOC_MEM_FLAGS_GTT | kabi.KFD_IOC_ALLOC_MEM_FLAGS_WRITABLE | kabi.KFD_IOC_ALLOC_MEM_FLAGS_EXECUTABLE | kabi.KFD_IOC_ALLOC_MEM_FLAGS_COHERENT | kabi.KFD_IOC_ALLOC_MEM_FLAGS_UNCACHED
    lea rdx, [g_cwsr_va]
    lea rcx, [g_cwsr_hdl]
    call alloc_map_gtt
    test rax, rax
    js .fail_step

    mov edi, WORK_SIZE
    mov esi, kabi.KFD_IOC_ALLOC_MEM_FLAGS_GTT | kabi.KFD_IOC_ALLOC_MEM_FLAGS_WRITABLE | kabi.KFD_IOC_ALLOC_MEM_FLAGS_EXECUTABLE | kabi.KFD_IOC_ALLOC_MEM_FLAGS_COHERENT | kabi.KFD_IOC_ALLOC_MEM_FLAGS_UNCACHED
    lea rdx, [g_work_va]
    lea rcx, [g_work_hdl]
    call alloc_map_gtt
    test rax, rax
    js .fail_step

    // Zero ring, eop, wptr, rptr, and work buffers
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

    // Copy RDNA2 shader bytes to g_work_va + 0
    mov rdi, qword [g_work_va]
    lea rsi, [rel kfd_stamp_code]
    mov edx, kfd_stamp_code_end - kfd_stamp_code
    call mem.copy

    // 7. CREATE_QUEUE (KFD_IOC_QUEUE_TYPE_COMPUTE = PM4 compute queue)
    mov dword [g_step], 7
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
    js .fail_step

    mov eax, dword [rsp + kabi.KfdCreateQueueArgs.queue_id]
    mov dword [g_queue_id], eax
    mov dword [g_queue_ok], 1
    mov rax, qword [rsp + kabi.KfdCreateQueueArgs.doorbell_offset]
    mov qword [g_db_off], rax

    // 8. mmap doorbell aperture (8192 bytes = 2 pages on GFX10) from /dev/kfd
    mov dword [g_step], 8
    xor edi, edi
    mov esi, 8192
    mov edx, sys.PROT_READ | sys.PROT_WRITE
    mov ecx, sys.MAP_SHARED
    mov r8d, dword [g_kfd_fd]
    mov r9, qword [g_db_off]
    and r9, -8192
    call psys.mmap
    cmp rax, -4096
    jae .fail_step
    mov qword [g_db_map], rax

    // 9. Build PM4 compute dispatch + RELEASE_MEM fence in ring_bo
    lea rdi, [g_pm4]
    mov rsi, qword [g_ring_va]
    mov edx, RING_SIZE >> 2
    call apm4.amd_pm4_init

    // Diagnostic marker: WRITE_DATA 0x11112222 to g_work_va + 0x1010 before dispatch
    lea rdi, [g_pm4]
    mov rsi, qword [g_work_va]
    add rsi, 0x1010
    mov edx, 0x11112222
    mov ecx, apm4r.PM4_SHADER_TYPE_COMPUTE
    call apm4.amd_pm4_emit_write_data32

    // Pad to 32 dwords? No, dispatch + release_mem is > 32 dwords.
    // Wait: let's also add NO_SUBSTITUTE | PUBLIC on alloc flags below? No, check first!

    lea rdi, [g_desc]
    mov esi, acs.AmdCsDispatchDesc.SIZE
    call mem.zero
    mov rax, qword [g_work_va]
    mov qword [g_desc + acs.AmdCsDispatchDesc.shader_gpu_va], rax
    mov dword [g_desc + acs.AmdCsDispatchDesc.vgprs], kfd_stamp_code.FULLREGS
    mov dword [g_desc + acs.AmdCsDispatchDesc.lds_blocks], kfd_stamp_code.CONSTVEC4S
    mov dword [g_desc + acs.AmdCsDispatchDesc.local_x], 1
    mov dword [g_desc + acs.AmdCsDispatchDesc.local_y], 1
    mov dword [g_desc + acs.AmdCsDispatchDesc.local_z], 1
    mov dword [g_desc + acs.AmdCsDispatchDesc.grid_x], 1
    mov dword [g_desc + acs.AmdCsDispatchDesc.grid_y], 1
    mov dword [g_desc + acs.AmdCsDispatchDesc.grid_z], 1
    mov rax, qword [g_work_va]
    add rax, 0x1000
    mov qword [g_desc + acs.AmdCsDispatchDesc.buf_va + 0], rax
    mov dword [g_desc + acs.AmdCsDispatchDesc.uniforms + 0], MAGIC0
    mov dword [g_desc + acs.AmdCsDispatchDesc.uniforms + 4], MAGIC1

    lea rdi, [g_pm4]
    lea rsi, [g_desc]
    call acs.amd_cs_emit_dispatch
    test rax, rax
    jz .fail_pm4

    // Emit RELEASE_MEM (BOTTOM_OF_PIPE_TS + GL2_WB) writing FENCE_VAL to g_work_va + 0x2010
    lea rdi, [g_pm4]
    mov esi, ag10r.BOTTOM_OF_PIPE_TS
    mov edx, apm4r.EOP_DATA_SEL_VALUE_32 | apm4r.EOP_DST_SEL_MEM
    mov rcx, qword [g_work_va]
    add rcx, 0x2010
    mov r8d, FENCE_VAL
    mov r9d, apm4r.GCR_GL2_WB
    call apm4.amd_pm4_emit_release_mem
    test rax, rax
    jz .fail_pm4

    // Optional --wait-dispatch handshake: signal READY and wait (max 5s) for stdin byte before doorbell
    cmp dword [g_wait_disp], 0
    je .ring_doorbell

    lea rdi, [rel s_ready_pfx]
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
    call io.write_nl

    mov dword [rsp + 0], sys.STDIN
    mov word [rsp + 4], sys.POLLIN
    mov word [rsp + 6], 0
    mov rdi, rsp
    mov esi, 1
    mov edx, 5000
    call ksys.kfd_poll
    cmp rax, 0
    jle .ring_doorbell
    mov edi, sys.STDIN
    lea rsi, [rsp + 16]
    mov edx, 1
    call ksys.kfd_read

.ring_doorbell:
    // 10. Write wptr (in dwords) to *write_pointer_address and ring 64-bit doorbell
    mov r14, qword [g_pm4 + apm4.AmdPm4Stream.dwords]
    mov rax, qword [g_wptr_va]
    mov qword [rax], r14
    mfence
    mov rcx, qword [g_db_off]
    and ecx, 0x1FFF
    mov rdx, qword [g_db_map]
    mov qword [rdx + rcx], r14
    mfence

    // 11. Bounded completion wait (2s normal, 5s --wait-dispatch) on CLOCK_MONOTONIC
    call ksys.kfd_clock_monotonic_ns
    mov r15d, 2000000000
    cmp dword [g_wait_disp], 0
    je .set_dl
    mov r15, 5000000000
.set_dl:
    add r15, rax                    // deadline_ns

.wait_lp:
    mov rax, qword [g_work_va]
    mov ecx, dword [rax + 0x2010]
    cmp ecx, FENCE_VAL
    je .wait_ok
    pause
    call ksys.kfd_clock_monotonic_ns
    cmp rax, r15
    jb .wait_lp

    // Timeout!
    lea rdi, [rel s_err_timeout]
    call io.write_cstr
    mov rax, qword [g_rptr_va]
    mov rdi, qword [rax]            // rptr
    call io.write_hex64
    lea rdi, [rel s_ok_out0]
    call io.write_cstr
    mov rax, qword [g_work_va]
    mov edi, dword [rax + 0x1010]
    call io.write_hex32
    lea rdi, [rel s_ok_out1]
    call io.write_cstr
    mov rax, qword [g_work_va]
    mov edi, dword [rax + 0x1000]
    call io.write_hex32
    call io.write_nl
    mov r12d, 3
    jmp .cleanup

.wait_ok:
    // 12. Verify shader output buffer
    mov rax, qword [g_work_va]
    mov r13d, dword [rax + 0x1000]
    mov r14d, dword [rax + 0x1004]
    mov r15d, dword [rax + 0x1008]
    cmp r13d, MAGIC0
    jne .bad_out
    cmp r14d, MAGIC1
    jne .bad_out
    cmp r15d, MAGIC0 ^ MAGIC1
    jne .bad_out

    lea rdi, [rel s_ok_pfx]
    call io.write_cstr
    mov edi, dword [g_gpu_id]
    call io.write_dec64
    lea rdi, [rel s_ok_out0]
    call io.write_cstr
    mov edi, r13d
    call io.write_hex32
    lea rdi, [rel s_ok_out1]
    call io.write_cstr
    mov edi, r14d
    call io.write_hex32
    lea rdi, [rel s_ok_xor]
    call io.write_cstr
    mov edi, r15d
    call io.write_hex32
    call io.write_nl
    xor r12d, r12d
    jmp .cleanup

.bad_out:
    lea rdi, [rel s_err_badout]
    call io.write_cstr
    mov edi, r13d
    call io.write_hex32
    call io.write_nl
    mov r12d, 4
    jmp .cleanup

.fail_pm4:
    lea rdi, [rel s_err_pm4]
    call io.write_cstr
    mov r12d, 5
    jmp .cleanup

.fail_kfd_open:
.fail_step:
    neg rax
    mov r13, rax
    lea rdi, [rel s_err_ioctl]
    call io.write_cstr
    mov edi, dword [g_step]
    call io.write_dec64
    lea rdi, [rel s_err_errno]
    call io.write_cstr
    mov rdi, r13
    call io.write_dec64
    call io.write_nl
    mov r12d, 2

.cleanup:
    // Mandatory finally-path cleanup: DESTROY_QUEUE, munmap doorbell, UNMAP/FREE BOs, RUNTIME_ENABLE(0), close
    cmp dword [g_queue_ok], 0
    je .cl_db
    mov eax, dword [g_queue_id]
    mov dword [rsp + 0], eax
    mov dword [rsp + 4], 0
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
    mov edi, dword [g_drm_fd]
    test edi, edi
    js .cl_kfd
    call ksys.kfd_close
.cl_kfd:
    mov edi, dword [g_kfd_fd]
    test edi, edi
    js .cl_exit
    call ksys.kfd_close
.cl_exit:
    mov edi, r12d
    call linux.exit

// ---- Emitted code & data ----
emit linux.text
emit mem.text
emit str.text
emit fmt.text
emit sha.text
emit psys.text
emit io.text
emit ksys.text
emit apm4.text
emit acs.text

align 256
kfd_stamp_code:
    emit kfd_stamp as amd_rdna2
kfd_stamp_code_end:

s_kfd_path:     byte "/dev/kfd", 0
s_render128:    byte "/dev/dri/renderD128", 0
s_render129:    byte "/dev/dri/renderD129", 0
s_arg_2:        byte "2", 0
s_arg_wait:     byte "--wait-dispatch", 0
s_ready_pfx:    byte "READY gpu=", 0
s_ready_q:      byte " qid=", 0
s_ready_sh:     byte " shader=", 0
s_ok_pfx:       byte "KFD_COMPUTE_OK gpu=", 0
s_ok_out0:      byte " out0=", 0
s_ok_out1:      byte " out1=", 0
s_ok_xor:       byte " xor=", 0
s_err_timeout:  byte "KFD_COMPUTE_TIMEOUT rptr=", 0
s_err_badout:   byte "KFD_COMPUTE_BAD_OUT out0=", 0
s_err_pm4:      byte "KFD_COMPUTE_PM4_ERR", 10, 0
s_err_ioctl:    byte "KFD_COMPUTE_ERR step=", 0
s_err_errno:    byte " errno=", 0
text_end:

align 4096
rw_start:
file_end:
region bss, nobits
    g_gpu_id:    reserve u32, align=4
    g_step:      reserve u32, align=4
    g_cwsr_size:  reserve u32, align=4
    g_cwsr_alloc: reserve u32, align=4
    g_ctl_size:   reserve u32, align=4
    g_wait_disp: reserve u32, align=4
    g_kfd_fd:    reserve i32, align=4
    g_drm_fd:    reserve i32, align=4
    g_queue_id:  reserve u32, align=4
    g_queue_ok:  reserve u32, align=4
    g_rt_ok:     reserve u32, align=4
    g_drm_path:  reserve u64, align=8
    g_db_off:    reserve u64, align=8
    g_db_map:    reserve u64, align=8
    g_ring_va:   reserve u64, align=8
    g_ring_hdl:  reserve u64, align=8
    g_eop_va:    reserve u64, align=8
    g_eop_hdl:   reserve u64, align=8
    g_wptr_va:   reserve u64, align=8
    g_wptr_hdl:  reserve u64, align=8
    g_rptr_va:   reserve u64, align=8
    g_rptr_hdl:  reserve u64, align=8
    g_cwsr_va:   reserve u64, align=8
    g_cwsr_hdl:  reserve u64, align=8
    g_work_va:   reserve u64, align=8
    g_work_hdl:  reserve u64, align=8
    g_rdebug:    reserve u64[4], align=8
    g_pm4:       reserve apm4.AmdPm4Stream, align=8
    g_desc:      reserve acs.AmdCsDispatchDesc, align=8
end
emit bss
bss_end:
