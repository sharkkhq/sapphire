// examples/gpu/sgemm_atomic.asm — Portable Cross-GPU LDS + Barrier + Global Atomic Proof
// ONE freestanding source file using portable `do ... end`, strict W^X `std/elf64_exe.asm`,
// unified `import "std/gpu/backend.asm" as gpu`, and `emit lds_barrier_atomic as gpu.target`!
//
// Compiles cleanly with 0 violated / 0 unproven / 0 findings across:
//   ./kyogre build --target sysv_x64 --gpu amd_rdna2   examples/gpu/sgemm_atomic.asm -o /tmp/sgemm_atomic
//   ./kyogre build --target sysv_x64 --gpu amd_rdna3   examples/gpu/sgemm_atomic.asm -o /tmp/sgemm_atomic_rdna3
//   ./kyogre build --target aapcs64  --gpu adreno_a7xx examples/gpu/sgemm_atomic.asm -o /tmp/sgemm_atomic_adreno
//
// Dispatches 16 workgroups x 64 threads (1,024 threads) using workgroup shared memory (256 B LDS),
// a workgroup execution/memory barrier across Wave32/fiber boundaries, and global `atomic_add32`.
// Verifies all 1,024 lanes == 65 and exact global atomic sum == 1024 * 65 = 66,560.

if_arch x86
    bits 64
end
org 0x400000

import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/mem.asm" as mem
import "std/fmt.asm" as fmt
import "std/os/linux.asm" as linux
import "std/gpu/types.asm" as gt
import "std/gpu/mem.asm" as gmem
import "std/gpu/backend.asm" as gpu

NUM_WGS    = 16
WG_SIZE    = 64
TOTAL_THRS = NUM_WGS * WG_SIZE      // 1024 threads
OUT_BYTES  = TOTAL_THRS * 4         // 4096 bytes
EXPECT_SUM = TOTAL_THRS * 65        // 66560
SLAB_BYTES = 65536                  // 64 KiB host-visible GPU slab
SLAB_FLAGS = gt.GPU_MEM_HOST_VISIBLE | gt.GPU_MEM_HOST_COHERENT | gt.GPU_MEM_STORAGE_BUF | gt.GPU_MEM_SHADER_CODE

S_OK1_LEN  = 31
S_OK2_LEN  = 12
S_OK3_LEN  = 14

// ---- Portable GPU Compute Shader (LDS + Barrier + Global Atomic) ----
shader compute lds_barrier_atomic, local=(64, 1, 1), shared=256
    buffer out_buf    @ 0
    buffer atomic_buf @ 1

    let lid  @ v0
    let gid  @ v1
    let val  @ v2
    let loff @ v3
    let rev  @ v4
    let roff @ v5
    let peer @ v6
    let sum  @ v7
    let goff @ v8
    let zero @ v9
    let oldv @ v10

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

// Strict W^X ELF64 Header (auto-selects EM_X86_64 vs EM_AARCH64)
ehdr:
    emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

// ============================================================================
// Portable Machine-Checkable Contracts
// ============================================================================
contract print_cstr
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_max 32
    stack_net 0
end

contract print_u64
    inputs    abi.arg0
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_max 96
    stack_net 0
end

contract _start
    outputs   none
    clobbers  abi.volatile_gp, abi.s0, abi.s1, abi.s2, abi.s3, abi.lr, flags
    noreturn
end

// ============================================================================
// Portable Helpers (`do ... end`)
// ============================================================================
align 16
print_cstr:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        frame save abi.lr, align 16
            a2 = a1
            a1 = a0
            a0 = sys.STDOUT
            invoke linux.write_all
        end
        ret
    end

align 16
print_u64:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0, r1 @ abi.ret1
        frame save abi.lr, locals(buf: u8[32]), align 16
            a2 = a0
            addr_stack @a0, frame.buf
            a1 = 32
            invoke fmt.u64_dec
            if r1 ~= 0 then
                a2 = r0
                addr_stack @a1, frame.buf
                a0 = sys.STDOUT
                invoke linux.write_all
            end
        end
        ret
    end

// ============================================================================
// Portable Entry Point
// ============================================================================
align 16
_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let ptr @ abi.s0, idx @ abi.s1, tmp @ abi.s2, ec @ abi.s3

        ec = 1

        // 1. Open unified GPU device
        addr @a0, g_dev
        invoke gpu.dev_open
        if r0 ~= 0 then
            goto .exit_now
        end

        // 2. Allocate 64 KiB host-visible coherent GPU slab
        ec = 2
        addr @a0, g_dev
        movi @a1, SLAB_BYTES
        a2 = SLAB_FLAGS
        addr @a3, g_slab
        invoke gpu.slab_alloc
        if r0 ~= 0 then
            goto .fail_close
        end

        // 3. Initialize GpuArena & sub-allocate IB, out_buf (4 KiB), atomic_buf (256 B)
        ec = 3
        addr @a0, g_arena
        addr @a1, g_slab
        invoke gmem.arena_init
        if r0 ~= 0 then
            goto .fail_slab
        end

        addr @a0, g_arena
        a1 = 4096
        a2 = 256
        a3 = gt.GPU_MEM_CMD_BUFFER
        addr @a4, g_ib_buf
        invoke gmem.arena_alloc
        if r0 ~= 0 then
            goto .fail_slab
        end

        addr @a0, g_arena
        a1 = OUT_BYTES
        a2 = 256
        a3 = gt.GPU_MEM_STORAGE_BUF
        addr @a4, g_out_buf
        invoke gmem.arena_alloc
        if r0 ~= 0 then
            goto .fail_slab
        end

        addr @a0, g_arena
        a1 = 256
        a2 = 256
        a3 = gt.GPU_MEM_STORAGE_BUF
        addr @a4, g_atom_buf
        invoke gmem.arena_alloc
        if r0 ~= 0 then
            goto .fail_slab
        end

        addr @a0, g_out_buf
        a1 = 0
        a2 = OUT_BYTES
        invoke gmem.buf_zero
        if r0 ~= 0 then
            goto .fail_slab
        end

        addr @a0, g_atom_buf
        a1 = 0
        a2 = 256
        invoke gmem.buf_zero
        if r0 ~= 0 then
            goto .fail_slab
        end

        // 4. Create unified compute pipeline from `emit lds_barrier_atomic as gpu.target`
        ec = 4
        addr @a0, g_sdesc
        a1 = gt.GpuShaderDesc.SIZE
        invoke mem.zero
        addr @tmp, g_sdesc
        addr @t0, sh_lds
        mem64[tmp + gt.GpuShaderDesc.code_ptr] = t0
        movi @t0, sh_lds.SIZE
        mem64[tmp + gt.GpuShaderDesc.code_bytes] = t0
        t0:32 = sh_lds.INSTRLEN
        mem32[tmp + gt.GpuShaderDesc.instr_units] = t0:32
        t0:32 = sh_lds.FULLREGS
        mem32[tmp + gt.GpuShaderDesc.full_regs] = t0:32
        t0:32 = sh_lds.CONSTVEC4S
        mem32[tmp + gt.GpuShaderDesc.const_vec4s] = t0:32
        t0:32 = sh_lds.BUF_CBASE
        mem32[tmp + gt.GpuShaderDesc.buf_cbase] = t0:32
        t0:32 = sh_lds.USER_CBASE
        mem32[tmp + gt.GpuShaderDesc.user_cbase] = t0:32
        t0:32 = sh_lds.BRANCHSTACK
        mem32[tmp + gt.GpuShaderDesc.branchstack] = t0:32
        t0:32 = sh_lds.LOCAL_X
        mem32[tmp + gt.GpuShaderDesc.local_x] = t0:32
        t0:32 = sh_lds.LOCAL_Y
        mem32[tmp + gt.GpuShaderDesc.local_y] = t0:32
        t0:32 = sh_lds.LOCAL_Z
        mem32[tmp + gt.GpuShaderDesc.local_z] = t0:32
        t0:32 = sh_lds.NUM_BUFS
        mem32[tmp + gt.GpuShaderDesc.num_bufs] = t0:32

        if_arch aarch64
            addr @a0, g_arena
            addr @a1, g_sdesc
            addr @a2, g_pipe
        elseif_arch x86
            addr @a0, g_pipe
            addr @a1, g_sdesc
            addr @a2, g_arena
        end
        invoke gpu.pipeline_create
        if r0 ~= 0 then
            goto .fail_slab
        end

        // 5. Record command buffer: begin -> dispatch 16x1x1 -> end
        ec = 5
        addr @a0, g_cb
        addr @a1, g_ib_buf
        invoke gpu.cmd_begin
        if r0 ~= 0 then
            goto .fail_slab
        end

        addr @a0, g_disp
        a1 = gt.GpuDispatch.SIZE
        invoke mem.zero
        addr @tmp, g_disp
        addr @t0, g_pipe
        mem64[tmp + gt.GpuDispatch.pipeline_ptr] = t0
        addr @t1, g_out_buf
        t0 = mem64[t1 + gt.GpuBuffer.gpu_va]
        mem64[tmp + gt.GpuDispatch.buf_va + 0] = t0
        addr @t1, g_atom_buf
        t0 = mem64[t1 + gt.GpuBuffer.gpu_va]
        mem64[tmp + gt.GpuDispatch.buf_va + 8] = t0
        t0:32 = NUM_WGS
        mem32[tmp + gt.GpuDispatch.grid_x] = t0:32
        t0:32 = 1
        mem32[tmp + gt.GpuDispatch.grid_y] = t0:32
        mem32[tmp + gt.GpuDispatch.grid_z] = t0:32

        addr @a0, g_cb
        addr @a1, g_disp
        invoke gpu.cmd_dispatch
        if r0 ~= 0 then
            goto .fail_slab
        end

        addr @a0, g_cb
        invoke gpu.cmd_end
        if r0 ~= 0 then
            goto .fail_slab
        end

        // 6. Submit, wait & synchronize slab for host readback
        ec = 6
        addr @a0, g_dev
        addr @a1, g_cb
        addr @a2, g_fence
        invoke gpu.submit
        if r0 ~= 0 then
            goto .fail_slab
        end

        addr @a0, g_dev
        addr @a1, g_fence
        a2 = -1
        invoke gpu.wait
        if r0 ~= 0 then
            goto .fail_slab
        end

        addr @a0, g_dev
        addr @a1, g_slab
        a2 = 0
        movi @a3, SLAB_BYTES
        invoke gpu.slab_sync_host
        if r0 ~= 0 then
            goto .fail_slab
        end

        // 7. Verify all 1,024 lanes == 65 across workgroup LDS + barrier
        ec = 7
        addr @tmp, g_out_buf
        ptr = mem64[tmp + gt.GpuBuffer.cpu_va]
        idx = 0
        while idx <u TOTAL_THRS do
            t0:32 = mem32[ptr + idx * 4]
            if t0:32 ~= 65 then
                goto .fail_slab
            end
            idx += 1
        end

        // 8. Verify global atomic_add32 sum == 66,560
        ec = 8
        addr @tmp, g_atom_buf
        ptr = mem64[tmp + gt.GpuBuffer.cpu_va]
        t0:32 = mem32[ptr]
        movi @t1, EXPECT_SUM
        if t0:32 ~= t1:32 then
            goto .fail_slab
        end

        // 9. Print verification banner
        addr @a0, s_ok1
        a1 = S_OK1_LEN
        invoke print_cstr
        a0 = TOTAL_THRS
        invoke print_u64

        addr @a0, s_ok2
        a1 = S_OK2_LEN
        invoke print_cstr
        a0:32 = mem32[ptr]
        invoke print_u64

        addr @a0, s_ok3
        a1 = S_OK3_LEN
        invoke print_cstr
        movi @a0, sh_lds.SIZE
        invoke print_u64

        addr @a0, s_nl
        a1 = 1
        invoke print_cstr

        // 10. Clean teardown & exit 0
        addr @a0, g_dev
        addr @a1, g_slab
        invoke gpu.slab_free
        addr @a0, g_dev
        invoke gpu.dev_close
        a0 = 0
        invoke linux.exit

    .fail_slab:
        addr @a0, g_dev
        addr @a1, g_slab
        invoke gpu.slab_free
    .fail_close:
        addr @a0, g_dev
        invoke gpu.dev_close
    .exit_now:
        a0 = ec
        invoke linux.exit
    end

// ============================================================================
// Emitted Libraries & Target-Lowered Shader Binary
// ============================================================================
emit mem.text
emit fmt.text
emit linux.text
emit gmem.text
emit gpu.core
emit gpu.compute
emit gpu.text

align 256
sh_lds:
    emit lds_barrier_atomic as gpu.target

s_ok1:     byte "GPU_SGEMM_ATOMIC_PROVEN: lanes="
s_ok1_end:
assert s_ok1_end - s_ok1 == S_OK1_LEN
s_ok2:     byte " atomic_sum="
s_ok2_end:
assert s_ok2_end - s_ok2 == S_OK2_LEN
s_ok3:     byte " shader_bytes="
s_ok3_end:
assert s_ok3_end - s_ok3 == S_OK3_LEN
s_nl:      byte 10

align 0x1000
text_end:

region bss, address=text_end
    g_dev:      reserve u8[gpu.GpuDevice_SIZE], align=16
    g_slab:     reserve gt.GpuSlab, align=16
    g_arena:    reserve gt.GpuArena, align=16
    g_ib_buf:   reserve gt.GpuBuffer, align=16
    g_out_buf:  reserve gt.GpuBuffer, align=16
    g_atom_buf: reserve gt.GpuBuffer, align=16
    g_sdesc:    reserve gt.GpuShaderDesc, align=16
    g_pipe:     reserve gt.GpuPipeline, align=16
    g_cb:       reserve gt.GpuCmdBuf, align=16
    g_disp:     reserve gt.GpuDispatch, align=16
    g_fence:    reserve gt.GpuFence, align=16
    mem_end:
end
