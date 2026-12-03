// examples/gpu/amd_sgemm_atomic.asm — Phase 2 Live AMD RDNA 2 LDS + Barrier + Global Atomic Proof
// Dispatches 16 workgroups x 64 threads (1,024 Wave32 threads) using:
//   - Workgroup shared memory (shared=256 bytes, ds_write_b32 / ds_read_b32)
//   - Workgroup execution/memory barrier (s_waitcnt + s_waitcnt_vscnt + s_barrier)
//   - Global u32 atomic add (global_atomic_add ... glc)
// Each thread writes (tid + 1) to LDS[tid], waits at barrier, reads reverse slot LDS[63 - tid],
// adds it to its own value (always == 65!), stores per-thread result to out_buf[gid], and
// atomically adds 65 into atomic_buf[0] -> exact global sum = 1024 * 65 = 66560!
//
// Build & run:
//   ./kyogre build --target x86 examples/gpu/amd_sgemm_atomic.asm -o /tmp/amd_lds_atom && chmod +x /tmp/amd_lds_atom && /tmp/amd_lds_atom

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/abi/drm.asm" as drm
import "std/mem.asm" as mem
import "std/fmt.asm" as fmt
import "std/os/linux.asm" as linux
import "std/gpu/types.asm" as gt
import "std/gpu/mem.asm" as gmem
import "std/gpu/amd/pm4_regs.asm" as apm4r
import "std/gpu/amd/gfx10_regs.asm" as ag10r
import "std/gpu/amd/pm4.asm" as apm4
import "std/gpu/amd/compute.asm" as acs
import "std/gpu/drm/amdgpu_rt.asm" as amdgpu

NUM_WGS      = 16
WG_SIZE      = 64
TOTAL_THRS   = NUM_WGS * WG_SIZE    // 1024 threads
EXPECT_SUM   = TOTAL_THRS * 65      // 66560

shader compute lds_barrier_atomic, local=(64, 1, 1), shared=256
    buffer out_buf    @ 0
    buffer atomic_buf @ 1

    let lid    @ v0
    let gid    @ v1
    let val    @ v2
    let loff   @ v3
    let rev    @ v4
    let roff   @ v5
    let peer   @ v6
    let sum    @ v7
    let goff   @ v8
    let zero   @ v9
    let oldv   @ v10

    lid  = local_id.x
    gid  = global_id.x
    val  = lid + 1
    loff = lid << 2

    store_shared32 [loff], val
    barrier

    // Read reverse lane in same workgroup: rev = 63 - lid (crosses Wave32 boundary!)
    rev  = 63
    rev  = rev - lid
    roff = rev << 2
    peer = load_shared32 [roff]
    sum  = val + peer               // (lid + 1) + (63 - lid + 1) == 65 for every lane!

    goff = gid << 2
    store32 out_buf[goff], sum

    zero = 0
    oldv = atomic_add32 atomic_buf[zero], sum
    end_shader
end

ehdr:
    byte elf.ELF_MAG0, elf.ELF_MAG1, elf.ELF_MAG2, elf.ELF_MAG3
    byte elf.ELFCLASS64, elf.ELFDATA2LSB, elf.EV_CURRENT, elf.ELFOSABI_NONE
    fill 8, 0
    word elf.ET_EXEC, elf.EM_X86_64
    dword elf.EV_CURRENT
    qword _start, phdr - ehdr, 0
    dword 0
    word elf.Elf64Ehdr.SIZE, elf.Elf64Phdr.SIZE, 1, 0, 0, 0
assert $ - ehdr == elf.Elf64Ehdr.SIZE

phdr:
    dword elf.PT_LOAD, elf.PF_R | elf.PF_W | elf.PF_X
    qword 0, ehdr, ehdr, file_end - ehdr, file_end - ehdr, 0x1000
assert $ - phdr == elf.Elf64Phdr.SIZE

contract print_cstr
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 16
    stack_net 0
end

contract print_hex
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 80
    stack_net 0
end

contract print_u64
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 80
    stack_net 0
end

contract _start
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    noreturn
end

align 16
print_cstr:
    frame save align 16
        mov rdx, rsi
        mov rsi, rdi
        mov edi, sys.STDOUT
        call linux.write_all
    end
    ret

print_hex:
    frame save locals(buf: u8[32]), align 16
        mov rdx, rdi
        lea rdi, [rsp + frame.buf]
        mov esi, 32
        call fmt.u64_hex
        test rdx, rdx
        jz .done
        mov rdx, rax
        lea rsi, [rsp + frame.buf]
        mov edi, sys.STDOUT
        call linux.write_all
    .done:
    end
    ret

print_u64:
    frame save locals(buf: u8[32]), align 16
        mov rdx, rdi
        lea rdi, [rsp + frame.buf]
        mov esi, 32
        call fmt.u64_dec
        test rdx, rdx
        jz .done
        mov rdx, rax
        lea rsi, [rsp + frame.buf]
        mov edi, sys.STDOUT
        call linux.write_all
    .done:
    end
    ret

_start:
    lea rdi, [rel g_dev]
    call amdgpu.amdgpu_open_auto
    test rax, rax
    jnz .fail1

    lea rdi, [rel g_dev]
    mov esi, 65536
    mov edx, gt.GPU_MEM_HOST_VISIBLE | gt.GPU_MEM_HOST_COHERENT | gt.GPU_MEM_STORAGE_BUF | gt.GPU_MEM_SHADER_CODE
    lea rcx, [rel g_slab]
    call amdgpu.amdgpu_bo_alloc
    test rax, rax
    jnz .fail2

    lea rdi, [rel g_arena]
    lea rsi, [rel g_slab]
    call gmem.gpu_arena_init
    test rax, rax
    jnz .fail3

    lea rdi, [rel g_arena]
    mov esi, 4096
    mov edx, 256
    mov ecx, gt.GPU_MEM_CMD_BUFFER
    lea r8, [rel g_ib_buf]
    call gmem.gpu_arena_alloc
    test rax, rax
    jnz .fail3

    lea rdi, [rel g_arena]
    mov esi, sh_lds.SIZE
    mov edx, 256
    mov ecx, gt.GPU_MEM_SHADER_CODE
    lea r8, [rel g_sh_buf]
    call gmem.gpu_arena_alloc
    test rax, rax
    jnz .fail3

    lea rdi, [rel g_arena]
    mov esi, TOTAL_THRS * 4
    mov edx, 256
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_out_buf]
    call gmem.gpu_arena_alloc
    test rax, rax
    jnz .fail3

    lea rdi, [rel g_arena]
    mov esi, 256
    mov edx, 256
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_atom_buf]
    call gmem.gpu_arena_alloc
    test rax, rax
    jnz .fail3

    lea rdi, [rel g_sh_buf]
    xor esi, esi
    lea rdx, [rel sh_lds]
    mov ecx, sh_lds.SIZE
    call gmem.gpu_buf_upload
    test rax, rax
    jnz .fail3

    lea rdi, [rel g_out_buf]
    xor esi, esi
    mov edx, TOTAL_THRS * 4
    call gmem.gpu_buf_zero
    test rax, rax
    jnz .fail3

    lea rdi, [rel g_atom_buf]
    xor esi, esi
    mov edx, 256
    call gmem.gpu_buf_zero
    test rax, rax
    jnz .fail3

    lea rdi, [rel g_pm4]
    mov rsi, [rel g_ib_buf + gt.GpuBuffer.cpu_va]
    mov edx, 1024
    call apm4.amd_pm4_init
    test rax, rax
    jz .fail4

    lea rdi, [rel g_desc]
    mov esi, acs.AmdCsDispatchDesc.SIZE
    call mem.zero
    mov rax, [rel g_sh_buf + gt.GpuBuffer.gpu_va]
    mov [rel g_desc + acs.AmdCsDispatchDesc.shader_gpu_va], rax
    mov dword [rel g_desc + acs.AmdCsDispatchDesc.vgprs], sh_lds.FULLREGS
    mov dword [rel g_desc + acs.AmdCsDispatchDesc.lds_blocks], sh_lds.CONSTVEC4S
    mov dword [rel g_desc + acs.AmdCsDispatchDesc.local_x], sh_lds.LOCAL_X
    mov dword [rel g_desc + acs.AmdCsDispatchDesc.local_y], sh_lds.LOCAL_Y
    mov dword [rel g_desc + acs.AmdCsDispatchDesc.local_z], sh_lds.LOCAL_Z
    mov dword [rel g_desc + acs.AmdCsDispatchDesc.grid_x], NUM_WGS
    mov dword [rel g_desc + acs.AmdCsDispatchDesc.grid_y], 1
    mov dword [rel g_desc + acs.AmdCsDispatchDesc.grid_z], 1
    mov rax, [rel g_out_buf + gt.GpuBuffer.gpu_va]
    mov [rel g_desc + acs.AmdCsDispatchDesc.buf_va + 0], rax
    mov rax, [rel g_atom_buf + gt.GpuBuffer.gpu_va]
    mov [rel g_desc + acs.AmdCsDispatchDesc.buf_va + 8], rax

    lea rdi, [rel g_pm4]
    lea rsi, [rel g_desc]
    call acs.amd_cs_emit_dispatch
    test rax, rax
    jz .fail4

    lea rdi, [rel g_pm4]
    mov esi, 8
    call apm4.amd_pm4_emit_pad_align
    test rax, rax
    jz .fail4

    lea rdi, [rel g_pm4]
    call apm4.amd_pm4_len_bytes
    mov r8d, eax
    lea rdi, [rel g_dev]
    mov esi, drm.AMDGPU_HW_IP_COMPUTE
    xor edx, edx
    mov rcx, [rel g_ib_buf + gt.GpuBuffer.gpu_va]
    lea r9, [rel g_seq]
    call amdgpu.amdgpu_submit_ib
    test rax, rax
    jnz .fail5

    lea rdi, [rel g_dev]
    mov esi, drm.AMDGPU_HW_IP_COMPUTE
    xor edx, edx
    mov rcx, [rel g_seq]
    mov r8, drm.AMDGPU_TIMEOUT_INFINITE
    call amdgpu.amdgpu_wait_cs
    test rax, rax
    jnz .fail6

    // Verify all 1024 lanes computed 65 across Wave32 barrier + LDS, and atomic sum == 66560!
    mov r8, [rel g_out_buf + gt.GpuBuffer.cpu_va]
    xor r9d, r9d
.v_lp:
    cmp dword [r8 + r9 * 4], 65
    jne .fail7
    add r9d, 1
    cmp r9d, TOTAL_THRS
    jb .v_lp

    mov r8, [rel g_atom_buf + gt.GpuBuffer.cpu_va]
    mov eax, [r8]
    cmp eax, EXPECT_SUM
    jne .fail8

    lea rdi, [rel s_ok1]
    mov esi, s_ok1_end - s_ok1
    call print_cstr
    mov edi, [rel g_dev + amdgpu.AmdgpuDevice.device_id]
    call print_hex
    lea rdi, [rel s_ok2]
    mov esi, s_ok2_end - s_ok2
    call print_cstr
    mov edi, TOTAL_THRS
    call print_u64
    lea rdi, [rel s_ok3]
    mov esi, s_ok3_end - s_ok3
    call print_cstr
    mov r8, [rel g_atom_buf + gt.GpuBuffer.cpu_va]
    mov edi, [r8]
    call print_u64
    lea rdi, [rel s_nl]
    mov esi, 1
    call print_cstr

    lea rdi, [rel g_dev]
    lea rsi, [rel g_slab]
    call amdgpu.amdgpu_bo_free
    lea rdi, [rel g_dev]
    call amdgpu.amdgpu_close
    xor edi, edi
    call linux.exit

.fail8: mov edi, 8
    jmp .fail_cleanup
.fail7: mov edi, 7
    jmp .fail_cleanup
.fail6: mov edi, 6
    jmp .fail_cleanup
.fail5: mov edi, 5
    jmp .fail_cleanup
.fail4: mov edi, 4
    jmp .fail_cleanup
.fail3: mov edi, 3
    jmp .fail_cleanup
.fail2: mov edi, 2
    jmp .fail_close
.fail1: mov edi, 1
    call linux.exit

.fail_cleanup:
    push rdi
    lea rdi, [rel g_dev]
    lea rsi, [rel g_slab]
    call amdgpu.amdgpu_bo_free
    pop rdi
.fail_close:
    push rdi
    lea rdi, [rel g_dev]
    call amdgpu.amdgpu_close
    pop rdi
    call linux.exit

emit mem.text
emit fmt.text
emit linux.text
emit gmem.text
emit apm4.text
emit acs.text
emit amdgpu.text

align 256
sh_lds:
    emit lds_barrier_atomic as amd_rdna2

s_ok1:  byte "AMD_RDNA2_LDS_ATOMIC_PROVEN: dev=0x"
s_ok1_end:
s_ok2:  byte " lanes="
s_ok2_end:
s_ok3:  byte " atomic_sum="
s_ok3_end:
s_nl:   byte 10

align 16
g_dev:      fill amdgpu.AmdgpuDevice.SIZE, 0
g_slab:     fill gt.GpuSlab.SIZE, 0
g_arena:    fill gt.GpuArena.SIZE, 0
g_ib_buf:   fill gt.GpuBuffer.SIZE, 0
g_sh_buf:   fill gt.GpuBuffer.SIZE, 0
g_out_buf:  fill gt.GpuBuffer.SIZE, 0
g_atom_buf: fill gt.GpuBuffer.SIZE, 0
g_pm4:      fill apm4.AmdPm4Stream.SIZE, 0
g_desc:     fill acs.AmdCsDispatchDesc.SIZE, 0
g_seq:      qword 0
file_end:
