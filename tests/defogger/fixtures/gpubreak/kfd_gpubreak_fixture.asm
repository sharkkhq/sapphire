// tests/defogger/fixtures/gpubreak/kfd_gpubreak_fixture.asm — Pure-Kyogre GFX10.3 Breakpoint/Step/Watch/MemViol Fixture
// Targets KFD node 2 (gfx1036 / Raphael 610M, gpu_id=6471, renderD129) ONLY (never gfx1032).
// Installs Defogger's pure-Kyogre GFX10.3 second-level trap handler via AMDKFD_IOC_SET_TRAP_HANDLER.
// Acquires VM on ALL KFD GPU nodes (node 2 + node 1, with close(dup(drm_fd)) sync before each ACQUIRE_VM).
//
// Usage:
//   kfd_gpubreak_fixture break    (default: compute shader sh_break_add, waits for stdin byte before doorbell)
//   kfd_gpubreak_fixture watch    (same sh_break_add, debugger sets address watchpoint on out+0 before stdin byte)
//   kfd_gpubreak_fixture memviol  (shader sh_memviol stores to unmapped 0xDEAD00000000 to trigger memory violation)
//
// Protocol on stdout/stdin:
//   stdout: GPUBREAK_READY pid=<pid> gpu=6471 queue=<qid> shader=<hex> out=<hex> tba=<hex> tma=<hex>\n
//   stdin:  1 byte ('G' or newline) releases doorbell ring
//   stdout: GPUBREAK_DONE out0=<hex> out4=<hex> fence=<hex>\n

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
import "tools/defogger/stub/gpu/trap_gfx103.asm" as gtrap

// ---- Compute Shader 1: Deterministic ALU + Store for Breakpoint / Single-Step / Watchpoint ----
// Computes: a=10, b=32, c=a+b (42), d=c+c (84=0x54), stores d to out[0], 0x444F4E45 to out[4]
shader compute sh_break_add, local=(1, 1, 1)
    buffer  out  @ 0
    uniform u_a  @ 0
    uniform u_b  @ 1

    let va @ v0, vb @ v1, vc @ v2, vd @ v3
    let off0 @ v4, off4 @ v5, vtag @ v6, vtmp @ v7

    off0 = 0
    off4 = 4
    va   = u_a
    vb   = u_b
    vc   = va + vb
    vd   = vc + vc
    store32 out[off0], vd
    vtmp = load32 out[off0]
    vtag = 0x444F4E45
    store32 out[off4], vtag
    end_shader
end

// ---- Compute Shader 2: Deliberate Out-of-Bounds Store (Memory Violation) ----
shader compute sh_memviol, local=(1, 1, 1)
    buffer bad @ 0

    let off0 @ v0, val @ v1
    off0 = 0
    val  = 0xBAD00BAD
    store32 bad[off0], val
    val  = load32 bad[off0]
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

RING_SIZE        = 4096
EOP_SIZE         = 4096
PTR_SIZE         = 4096
WORK_SIZE        = 65536
TRAP_BO_SIZE     = 4096

FENCE_VAL        = 0xC0FFEE99
SYS_RT_SIGACTION = 13
SYS_RT_SIGRETURN = 15
SYS_GETPID       = 39
SA_RESTORER      = 0x04000000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

gb_sig_restorer:
    mov eax, SYS_RT_SIGRETURN
    syscall

contract gb_sig_handler
    inputs    rdi
    outputs   none
    clobbers  rax, flags
    stack_max 0
    stack_net 0
end
gb_sig_handler:
    mov dword [g_stop], 1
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
        mov eax, dword [g_node2_gpu_id]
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
        jae .fail_free

        mov rax, qword [rsp + frame.alloc + kabi.KfdAllocMemArgs.handle]
        mov qword [rsp + frame.map + kabi.KfdMapMemArgs.handle], rax
        mov eax, dword [g_node2_gpu_id]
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
        js .fail_free

        mov qword [r13], r15
        mov rax, qword [rsp + frame.alloc + kabi.KfdAllocMemArgs.handle]
        mov qword [r14], rax
        xor eax, eax
        jmp .done

    .fail_free:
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
        mov eax, dword [g_node2_gpu_id]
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

    mov dword [g_kfd_fd], -1
    mov dword [g_drm_fd], -1
    mov dword [g_other_drm_fd], -1
    mov dword [g_queue_ok], 0
    mov dword [g_rt_ok], 0
    mov dword [g_stop], 0
    mov dword [g_mode], 0           // 0=break/watch, 1=memviol
    mov dword [g_use_node1], 0      // 0=node 2 (gfx1036), 1=node 1 (gfx1032)
    mov qword [g_db_map], 0

    cmp r12, 2
    jb .args_done
    mov rdi, qword [r13 + 8]
    lea rsi, [rel s_mode_memviol]
    call str.eq
    test rax, rax
    jz .chk_arg2
    mov dword [g_mode], 1
.chk_arg2:
    cmp r12, 3
    jb .args_done
    mov rdi, qword [r13 + 16]
    lea rsi, [rel s_arg_node1]
    call str.eq
    test rax, rax
    jz .args_done
    mov dword [g_use_node1], 1
.args_done:

    // Install SIGTERM/SIGINT handlers
    lea rax, [rel gb_sig_handler]
    mov qword [rsp + 0], rax
    mov qword [rsp + 8], SA_RESTORER
    lea rax, [rel gb_sig_restorer]
    mov qword [rsp + 16], rax
    mov qword [rsp + 24], 0

    mov eax, SYS_RT_SIGACTION
    mov edi, 15
    mov rsi, rsp
    xor edx, edx
    mov r10d, 8
    syscall
    mov eax, SYS_RT_SIGACTION
    mov edi, 2
    mov rsi, rsp
    xor edx, edx
    mov r10d, 8
    syscall

    // Allow sibling Defogger tracer under Yama ptrace_scope=1
    mov eax, 157
    mov edi, 0x59616D61
    mov rsi, -1
    xor edx, edx
    xor r10d, r10d
    xor r8d, r8d
    syscall

    // Read dynamic KFD gpu_id for node 2 (gfx1036) and node 1 (gfx1032) from sysfs
    lea rdi, [rel s_sys_node2_id]
    call read_sysfs_u32
    test eax, eax
    jnz .got_n2
    mov eax, NODE2_GPU_ID
.got_n2:
    mov dword [g_node2_gpu_id], eax

    lea rdi, [rel s_sys_node1_id]
    call read_sysfs_u32
    test eax, eax
    jnz .got_n1
    mov eax, NODE1_GPU_ID
.got_n1:
    mov dword [g_node1_gpu_id], eax

    // Default target: node 2 (gfx1036, renderD129); if argv[2] == "1", target node 1 (gfx1032, renderD128)
    mov dword [g_cwsr_size], NODE2_CWSR_SIZE
    mov dword [g_cwsr_alloc], NODE2_CWSR_ALLOC
    mov dword [g_ctl_size], NODE2_CTL_SIZE
    lea rax, [rel s_render129]
    mov qword [g_drm_path], rax
    lea rax, [rel s_render128]
    mov qword [g_other_drm_path], rax
    cmp dword [g_use_node1], 0
    je .node_sel_done
    mov eax, dword [g_node2_gpu_id]
    mov ecx, dword [g_node1_gpu_id]
    mov dword [g_node2_gpu_id], ecx
    mov dword [g_node1_gpu_id], eax
    mov dword [g_cwsr_size], NODE1_CWSR_SIZE
    mov dword [g_cwsr_alloc], NODE1_CWSR_ALLOC
    mov dword [g_ctl_size], NODE1_CTL_SIZE
    lea rax, [rel s_render128]
    mov qword [g_drm_path], rax
    lea rax, [rel s_render129]
    mov qword [g_other_drm_path], rax
.node_sel_done:

    mov ebx, 1
    // 1. Open /dev/kfd
    mov edi, sys.AT_FDCWD
    lea rsi, [rel s_kfd_path]
    mov edx, sys.O_RDWR | sys.O_CLOEXEC
    xor ecx, ecx
    call ksys.kfd_openat
    test rax, rax
    js .fail_exit
    mov dword [g_kfd_fd], eax

    mov ebx, 2
    // 2. Open target render node + dup/close sync + ACQUIRE_VM
    mov edi, sys.AT_FDCWD
    mov rsi, qword [g_drm_path]
    mov edx, sys.O_RDWR | sys.O_CLOEXEC
    xor ecx, ecx
    call ksys.kfd_openat
    test rax, rax
    js .fail_exit
    mov dword [g_drm_fd], eax

    mov eax, 32                     // SYS_dup
    mov edi, dword [g_drm_fd]
    syscall
    test rax, rax
    js .fail_exit
    mov edi, eax
    call ksys.kfd_close

    mov eax, dword [g_drm_fd]
    mov dword [rsp + kabi.KfdAcquireVmArgs.drm_fd], eax
    mov eax, dword [g_node2_gpu_id]
    mov dword [rsp + kabi.KfdAcquireVmArgs.gpu_id], eax
    mov edi, dword [g_kfd_fd]
    mov esi, kabi.AMDKFD_IOC_ACQUIRE_VM
    mov rdx, rsp
    call ksys.kfd_ioctl
    test rax, rax
    js .fail_exit

    // 2b. ACQUIRE_VM on sibling GPU node as well (prevents multi-PDD NULL drm_priv hazard)
    mov edi, sys.AT_FDCWD
    mov rsi, qword [g_other_drm_path]
    mov edx, sys.O_RDWR | sys.O_CLOEXEC
    xor ecx, ecx
    call ksys.kfd_openat
    test rax, rax
    js .skip_other_vm
    mov dword [g_other_drm_fd], eax
    mov eax, 32
    mov edi, dword [g_other_drm_fd]
    syscall
    test rax, rax
    js .fail_exit
    mov edi, eax
    call ksys.kfd_close
    mov eax, dword [g_other_drm_fd]
    mov dword [rsp + kabi.KfdAcquireVmArgs.drm_fd], eax
    mov eax, dword [g_node1_gpu_id]
    mov dword [rsp + kabi.KfdAcquireVmArgs.gpu_id], eax
    mov edi, dword [g_kfd_fd]
    mov esi, kabi.AMDKFD_IOC_ACQUIRE_VM
    mov rdx, rsp
    call ksys.kfd_ioctl
    test rax, rax
    js .fail_exit
.skip_other_vm:

    mov ebx, 3
    // 3. RUNTIME_ENABLE(ENABLE | TTMP_SAVE) — r_debug must be non-NULL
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

    mov ebx, 4
    // 4. Allocate GTT BOs (ring, eop, wptr, rptr, cwsr, work, trap)
    mov r14d, kabi.KFD_IOC_ALLOC_MEM_FLAGS_GTT | kabi.KFD_IOC_ALLOC_MEM_FLAGS_WRITABLE | kabi.KFD_IOC_ALLOC_MEM_FLAGS_EXECUTABLE | kabi.KFD_IOC_ALLOC_MEM_FLAGS_COHERENT | kabi.KFD_IOC_ALLOC_MEM_FLAGS_UNCACHED

    mov edi, RING_SIZE
    mov esi, r14d
    lea rdx, [g_ring_va]
    lea rcx, [g_ring_h]
    call alloc_map_gtt
    test rax, rax
    js .fail_exit

    mov edi, EOP_SIZE
    mov esi, r14d
    lea rdx, [g_eop_va]
    lea rcx, [g_eop_h]
    call alloc_map_gtt
    test rax, rax
    js .fail_exit

    mov edi, PTR_SIZE
    mov esi, r14d
    lea rdx, [g_wptr_va]
    lea rcx, [g_wptr_h]
    call alloc_map_gtt
    test rax, rax
    js .fail_exit

    mov edi, PTR_SIZE
    mov esi, r14d
    lea rdx, [g_rptr_va]
    lea rcx, [g_rptr_h]
    call alloc_map_gtt
    test rax, rax
    js .fail_exit

    mov edi, dword [g_cwsr_alloc]
    mov esi, r14d
    lea rdx, [g_cwsr_va]
    lea rcx, [g_cwsr_h]
    call alloc_map_gtt
    test rax, rax
    js .fail_exit

    mov edi, WORK_SIZE
    mov esi, r14d
    lea rdx, [g_work_va]
    lea rcx, [g_work_h]
    call alloc_map_gtt
    test rax, rax
    js .fail_exit

    mov edi, TRAP_BO_SIZE
    mov esi, r14d
    lea rdx, [g_trap_va]
    lea rcx, [g_trap_h]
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

    // 5. Copy Defogger's GFX10.3 2nd-level trap handler TBA (+0) and initialize TMA (+0x800)
    mov rdi, qword [g_trap_va]
    mov esi, TRAP_BO_SIZE
    call mem.zero

    mov rdi, qword [g_trap_va]
    lea rsi, [rel gtrap.kdb_gpu_trap_gfx103_tba]
    mov edx, gtrap.KDB_GPU_TRAP_GFX103_CODE_BYTES
    call mem.copy

    mov rax, qword [g_trap_va]
    lea rcx, [rax + 0x800]          // TMA at +2048 (256-byte aligned)
    mov dword [rcx + gtrap.KdbGpuTma.magic], gtrap.KDB_GPU_TMA_MAGIC
    mov dword [rcx + gtrap.KdbGpuTma.version], gtrap.KDB_GPU_TMA_VERSION
    mov dword [rcx + gtrap.KdbGpuTma.flags], 1
    mov qword [rcx + gtrap.KdbGpuTma.tba_gpu_va], rax
    mov dword [rcx + gtrap.KdbGpuTma.tba_bytes], gtrap.KDB_GPU_TRAP_GFX103_CODE_BYTES
    mov edx, dword [g_node2_gpu_id]
    mov dword [rcx + gtrap.KdbGpuTma.gpu_id], edx
    mfence

    // Install 2nd-level trap handler via AMDKFD_IOC_SET_TRAP_HANDLER
    mov qword [rsp + kabi.KfdSetTrapHandlerArgs.tba_addr], rax
    mov qword [rsp + kabi.KfdSetTrapHandlerArgs.tma_addr], rcx
    mov dword [rsp + kabi.KfdSetTrapHandlerArgs.gpu_id], edx
    mov dword [rsp + kabi.KfdSetTrapHandlerArgs.pad], 0
    mov edi, dword [g_kfd_fd]
    mov esi, kabi.AMDKFD_IOC_SET_TRAP_HANDLER
    mov rdx, rsp
    call ksys.kfd_ioctl
    test rax, rax
    js .fail_trap

    // 6. Copy selected shader into g_work_va + 0
    mov rdi, qword [g_work_va]
    mov esi, WORK_SIZE
    call mem.zero

    cmp dword [g_mode], 0
    jne .cp_memviol
    mov rdi, qword [g_work_va]
    lea rsi, [rel sh_break_code]
    mov edx, sh_break_code.SIZE
    call mem.copy
    jmp .cp_done
.cp_memviol:
    mov rdi, qword [g_work_va]
    lea rsi, [rel sh_memviol_code]
    mov edx, sh_memviol_code.SIZE
    call mem.copy
.cp_done:
    mfence

    mov ebx, 7
    // 7. CREATE_QUEUE (COMPUTE PM4)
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
    mov eax, dword [g_node2_gpu_id]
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

    mov ebx, 8
    // 8. mmap doorbell (8192B)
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

    // 9. Build PM4 compute dispatch + RELEASE_MEM fence (not rung until stdin GO!)
    lea rdi, [g_pm4]
    mov rsi, qword [g_ring_va]
    mov edx, RING_SIZE >> 2
    call apm4.amd_pm4_init

    lea rdi, [g_desc]
    mov esi, acs.AmdCsDispatchDesc.SIZE
    call mem.zero
    mov rax, qword [g_work_va]
    mov qword [g_desc + acs.AmdCsDispatchDesc.shader_gpu_va], rax
    mov dword [g_desc + acs.AmdCsDispatchDesc.local_x], 1
    mov dword [g_desc + acs.AmdCsDispatchDesc.local_y], 1
    mov dword [g_desc + acs.AmdCsDispatchDesc.local_z], 1
    mov dword [g_desc + acs.AmdCsDispatchDesc.grid_x], 1
    mov dword [g_desc + acs.AmdCsDispatchDesc.grid_y], 1
    mov dword [g_desc + acs.AmdCsDispatchDesc.grid_z], 1

    cmp dword [g_mode], 0
    jne .desc_memviol
    mov dword [g_desc + acs.AmdCsDispatchDesc.vgprs], sh_break_code.FULLREGS
    mov dword [g_desc + acs.AmdCsDispatchDesc.lds_blocks], sh_break_code.CONSTVEC4S
    mov rax, qword [g_work_va]
    add rax, 0x1000
    mov qword [g_desc + acs.AmdCsDispatchDesc.buf_va + 0], rax
    mov dword [g_desc + acs.AmdCsDispatchDesc.uniforms + 0], 10
    mov dword [g_desc + acs.AmdCsDispatchDesc.uniforms + 4], 32
    jmp .emit_pm4
.desc_memviol:
    mov dword [g_desc + acs.AmdCsDispatchDesc.vgprs], sh_memviol_code.FULLREGS
    mov dword [g_desc + acs.AmdCsDispatchDesc.lds_blocks], sh_memviol_code.CONSTVEC4S
    mov rax, 0x0000DEAD00000000
    mov qword [g_desc + acs.AmdCsDispatchDesc.buf_va + 0], rax

.emit_pm4:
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

    // 10. Print GPUBREAK_READY line so Defogger can attach, patch BP / set watchpoint, then send GO
    lea rdi, [rel s_rdy_pid]
    call io.write_cstr
    mov eax, SYS_GETPID
    syscall
    mov rdi, rax
    call io.write_dec64
    lea rdi, [rel s_rdy_gpu]
    call io.write_cstr
    mov edi, dword [g_node2_gpu_id]
    call io.write_dec64
    lea rdi, [rel s_rdy_q]
    call io.write_cstr
    mov edi, dword [g_queue_id]
    call io.write_dec64
    lea rdi, [rel s_rdy_sh]
    call io.write_cstr
    mov rdi, qword [g_work_va]
    call io.write_hex64
    lea rdi, [rel s_rdy_out]
    call io.write_cstr
    mov rdi, qword [g_work_va]
    add rdi, 0x1000
    call io.write_hex64
    lea rdi, [rel s_rdy_tba]
    call io.write_cstr
    mov rdi, qword [g_trap_va]
    call io.write_hex64
    lea rdi, [rel s_rdy_tma]
    call io.write_cstr
    mov rdi, qword [g_trap_va]
    add rdi, 0x800
    call io.write_hex64
    call io.write_nl

    // 11. Wait up to 8s for 1 byte on stdin (or SIGTERM) before ringing doorbell
    call ksys.kfd_clock_monotonic_ns
    mov r15, 8000000000
    add r15, rax
.wait_go:
    cmp dword [g_stop], 0
    jne .cleanup_ok
    mov dword [rsp + 0], sys.STDIN
    mov word [rsp + 4], sys.POLLIN
    mov word [rsp + 6], 0
    mov rdi, rsp
    mov esi, 1
    mov edx, 20
    call ksys.kfd_poll
    cmp rax, 0
    jg .got_go
    call ksys.kfd_clock_monotonic_ns
    cmp rax, r15
    jb .wait_go
    mov r12d, 2
    jmp .cleanup

.got_go:
    mov edi, sys.STDIN
    lea rsi, [rsp + 16]
    mov edx, 1
    call ksys.kfd_read

    // 12. Submit: write wptr and ring 64-bit doorbell
    mov r14, qword [g_pm4 + apm4.AmdPm4Stream.dwords]
    mov rax, qword [g_wptr_va]
    mov qword [rax], r14
    mfence
    mov rcx, qword [g_db_off]
    and ecx, 0x1FFF
    mov rdx, qword [g_db_map]
    mov qword [rdx + rcx], r14
    mfence

    // 13. Poll fence (max 8s or SIGTERM)
    call ksys.kfd_clock_monotonic_ns
    mov r15, 8000000000
    add r15, rax
.wait_done:
    mov rax, qword [g_work_va]
    cmp dword [rax + 0x2010], FENCE_VAL
    je .done_ok
    cmp dword [g_stop], 0
    jne .done_ok
    mov dword [rsp + 0], sys.STDIN
    mov word [rsp + 4], sys.POLLIN
    mov word [rsp + 6], 0
    mov rdi, rsp
    mov esi, 1
    mov edx, 10
    call ksys.kfd_poll
    call ksys.kfd_clock_monotonic_ns
    cmp rax, r15
    jb .wait_done

.done_ok:
    lea rdi, [rel s_done_o0]
    call io.write_cstr
    mov rax, qword [g_work_va]
    mov edi, dword [rax + 0x1000]
    call io.write_hex32
    lea rdi, [rel s_done_o4]
    call io.write_cstr
    mov rax, qword [g_work_va]
    mov edi, dword [rax + 0x1004]
    call io.write_hex32
    lea rdi, [rel s_done_fn]
    call io.write_cstr
    mov rax, qword [g_work_va]
    mov edi, dword [rax + 0x2010]
    call io.write_hex32
    call io.write_nl

.cleanup_ok:
    xor r12d, r12d
    jmp .cleanup

.fail_trap:
    mov r13, rax
    lea rdi, [rel s_fail_trap]
    call io.write_cstr
    neg r13
    mov rdi, r13
    call io.write_dec64
    call io.write_nl
    mov r12d, 3
    jmp .cleanup

.fail_exit:
    mov r13, rax
    lea rdi, [rel s_fail_gen]
    call io.write_cstr
    mov edi, ebx
    call io.write_dec64
    lea rdi, [rel s_fail_err]
    call io.write_cstr
    neg r13
    mov rdi, r13
    call io.write_dec64
    call io.write_nl
    mov r12d, 1

.cleanup:
    cmp dword [g_queue_ok], 0
    je .no_q
    mov eax, dword [g_queue_id]
    mov dword [rsp + kabi.KfdDestroyQueueArgs.queue_id], eax
    mov dword [rsp + kabi.KfdDestroyQueueArgs.pad], 0
    mov edi, dword [g_kfd_fd]
    mov esi, kabi.AMDKFD_IOC_DESTROY_QUEUE
    mov rdx, rsp
    call ksys.kfd_ioctl
.no_q:
    mov rdi, qword [g_db_map]
    test rdi, rdi
    jz .no_db
    mov esi, 8192
    call psys.munmap
.no_db:
    mov rdi, qword [g_trap_va]
    mov esi, TRAP_BO_SIZE
    mov rdx, qword [g_trap_h]
    call free_unmap_gtt

    mov rdi, qword [g_work_va]
    mov esi, WORK_SIZE
    mov rdx, qword [g_work_h]
    call free_unmap_gtt

    mov rdi, qword [g_cwsr_va]
    mov esi, dword [g_cwsr_alloc]
    mov rdx, qword [g_cwsr_h]
    call free_unmap_gtt

    mov rdi, qword [g_rptr_va]
    mov esi, PTR_SIZE
    mov rdx, qword [g_rptr_h]
    call free_unmap_gtt

    mov rdi, qword [g_wptr_va]
    mov esi, PTR_SIZE
    mov rdx, qword [g_wptr_h]
    call free_unmap_gtt

    mov rdi, qword [g_eop_va]
    mov esi, EOP_SIZE
    mov rdx, qword [g_eop_h]
    call free_unmap_gtt

    mov rdi, qword [g_ring_va]
    mov esi, RING_SIZE
    mov rdx, qword [g_ring_h]
    call free_unmap_gtt

    cmp dword [g_rt_ok], 0
    je .no_rt
    mov qword [rsp + kabi.KfdRuntimeEnableArgs.r_debug], 0
    mov dword [rsp + kabi.KfdRuntimeEnableArgs.mode_mask], 0
    mov dword [rsp + kabi.KfdRuntimeEnableArgs.capabilities_mask], 0
    mov edi, dword [g_kfd_fd]
    mov esi, kabi.AMDKFD_IOC_RUNTIME_ENABLE
    mov rdx, rsp
    call ksys.kfd_ioctl
.no_rt:
    mov edi, dword [g_other_drm_fd]
    cmp edi, 0
    jl .no_odrm
    call ksys.kfd_close
.no_odrm:
    mov edi, dword [g_drm_fd]
    cmp edi, 0
    jl .no_drm
    call ksys.kfd_close
.no_drm:
    mov edi, dword [g_kfd_fd]
    cmp edi, 0
    jl .no_kfd
    call ksys.kfd_close
.no_kfd:
    mov edi, r12d
    call linux.exit

emit mem.text
emit str.text
emit fmt.text
emit sha.text
emit linux.text
emit psys.text
emit io.text
emit ksys.text
emit apm4.text
emit acs.text
emit gtrap.rodata
emit ksys.rodata

align 256
sh_break_code:
    emit sh_break_add as amd_rdna2

align 256
sh_memviol_code:
    emit sh_memviol as amd_rdna2

s_kfd_path:     byte "/dev/kfd", 0
s_render129:    byte "/dev/dri/renderD129", 0
s_render128:    byte "/dev/dri/renderD128", 0
s_sys_node2_id: byte "/sys/class/kfd/kfd/topology/nodes/2/gpu_id", 0
s_sys_node1_id: byte "/sys/class/kfd/kfd/topology/nodes/1/gpu_id", 0
s_mode_memviol: byte "memviol", 0
s_arg_node1:    byte "1", 0
s_rdy_pid:      byte "GPUBREAK_READY pid=", 0
s_rdy_gpu:      byte " gpu=", 0
s_rdy_q:        byte " queue=", 0
s_rdy_sh:       byte " shader=", 0
s_rdy_out:      byte " out=", 0
s_rdy_tba:      byte " tba=", 0
s_rdy_tma:      byte " tma=", 0
s_done_o0:      byte "GPUBREAK_DONE out0=", 0
s_done_o4:      byte " out4=", 0
s_done_fn:      byte " fence=", 0
s_fail_trap:    byte "GPUBREAK_FAIL SET_TRAP_HANDLER errno=", 0
s_fail_gen:     byte "GPUBREAK_FAIL step=", 0
s_fail_err:     byte " errno=", 0

align 4096
text_end:

rw_start:
file_end:
region bss, nobits
    g_kfd_fd:       reserve i32, align=4
    g_drm_fd:       reserve i32, align=4
    g_other_drm_fd: reserve i32, align=4
    g_node2_gpu_id: reserve u32, align=4
    g_node1_gpu_id: reserve u32, align=4
    g_queue_id:     reserve u32, align=4
    g_queue_ok:     reserve u32, align=4
    g_rt_ok:        reserve u32, align=4
    g_stop:         reserve u32, align=4
    g_mode:         reserve u32, align=4
    g_use_node1:    reserve u32, align=4
    g_cwsr_size:    reserve u32, align=4
    g_cwsr_alloc:   reserve u32, align=4
    g_ctl_size:     reserve u32, align=4
    g_drm_path:     reserve u64, align=8
    g_other_drm_path: reserve u64, align=8
    g_db_off:       reserve u64, align=8
    g_db_map:       reserve u64, align=8
    g_ring_va:      reserve u64, align=8
    g_ring_h:       reserve u64, align=8
    g_eop_va:       reserve u64, align=8
    g_eop_h:        reserve u64, align=8
    g_wptr_va:      reserve u64, align=8
    g_wptr_h:       reserve u64, align=8
    g_rptr_va:      reserve u64, align=8
    g_rptr_h:       reserve u64, align=8
    g_cwsr_va:      reserve u64, align=8
    g_cwsr_h:       reserve u64, align=8
    g_work_va:      reserve u64, align=8
    g_work_h:       reserve u64, align=8
    g_trap_va:      reserve u64, align=8
    g_trap_h:       reserve u64, align=8
    g_pm4:          reserve apm4.AmdPm4Stream, align=8
    g_desc:         reserve acs.AmdCsDispatchDesc, align=8
    g_rdebug:       reserve u64[8], align=8
end
emit bss
bss_end:
