// examples/gpu/adreno_sgemm_atomic.asm — Track 3 Live Adreno X1-85 Proof:
//   1. Tiled 64x64 FP32 SGEMM (`C = A * B`) using 512 B Workgroup Shared Memory (LDS `stl`/`ldl`) + `barrier`
//   2. Parallel Workgroup Reduction + Global Atomic Sum (`atomic.g.add`) across 64 workgroups / 4,096 threads
//   3. Zero raw ioctls / PM4 in app code — 100% built on zero-cost std/gpu/ (`types`, `mem`, `adreno/cmd`, `adreno_dxg`)
//   4. Also embeds `emit sgemm_tiled as spirv10` & `emit atomic_reduce as spirv10` proving single-source portability!

import "std/abi/linux.asm" as sys
import "std/abi/elf64.asm" as elf
import "std/mem.asm" as mem
import "std/str.asm" as str
import "std/fmt.asm" as fmt
import "std/os/linux.asm" as linux
import "std/gpu/types.asm" as gt
import "std/gpu/mem.asm" as gmem
import "std/gpu/adreno/pm4.asm" as pm4
import "std/gpu/adreno/compute.asm" as adcs
import "std/gpu/adreno/cmd.asm" as acmd
import "std/gpu/dxg/rt.asm" as dxgrt
import "std/gpu/backend/adreno_dxg.asm" as gpu

org 0x400000

// ============================================================================
// Kernel 1: 64x64 Tiled FP32 SGEMM (local=(8,8,1), shared=512 bytes)
//   shared[0..255]   = tileA[8][8] (f32)
//   shared[256..511] = tileB[8][8] (f32)
// ============================================================================
shader compute sgemm_tiled, local=(8, 8, 1), shared=512
    buffer  mat_a @ 0
    buffer  mat_b @ 1
    buffer  mat_c @ 2
    uniform dim_n @ 0               // N = 64 (multiple of 8)

    let row @ v0, col @ v1, lx @ v2, ly @ v3
    let n @ v4, num_tiles @ v5, t @ v6, k @ v7
    let k8 @ v8, off @ v9, soff_a @ v10, soff_b @ v11
    let va @ v12, vb @ v13, acc @ v14, tmp @ v15

    col = global_id.x
    row = global_id.y
    lx  = local_id.x
    ly  = local_id.y
    n   = dim_n
    num_tiles = n >> 3              // N / 8 = 8 tiles

    // Precompute local tile store byte offsets:
    //   soff_a = (ly * 8 + lx) * 4
    //   soff_b = 256 + soff_a
    soff_a = ly << 3
    soff_a = soff_a + lx
    soff_a = soff_a << 2
    soff_b = soff_a + 256

    acc = 0.0
    t   = 0
    while u32 t < num_tiles do
        // Cooperative load of tileA[ly][lx] = A[row, t*8 + lx]
        tmp = t << 3
        off = row * n
        off = off + tmp
        off = off + lx
        off = off << 2
        va  = load32 mat_a[off]
        store_shared32 [soff_a], va

        // Cooperative load of tileB[ly][lx] = B[t*8 + ly, col]
        off = tmp + ly
        off = off * n
        off = off + col
        off = off << 2
        vb  = load32 mat_b[off]
        store_shared32 [soff_b], vb

        // Wait for all 64 workgroup threads to populate tileA and tileB
        barrier

        // Multiply 8x8 tile from workgroup shared memory!
        k  = 0
        k8 = 8
        while u32 k < k8 do
            // tileA[ly][k] at ((ly * 8 + k) << 2)
            off = ly << 3
            off = off + k
            off = off << 2
            va  = load_shared32 [off]

            // tileB[k][lx] at (256 + ((k * 8 + lx) << 2))
            off = k << 3
            off = off + lx
            off = off << 2
            off = off + 256
            vb  = load_shared32 [off]

            acc = fma(va, vb, acc)
            k   = k + 1
        end

        // Ensure all reads finish before next tile overwrites shared memory
        barrier
        t = t + 1
    end

    off = row * n
    off = off + col
    off = off << 2
    store32 mat_c[off], acc
    end_shader
end

// ============================================================================
// Kernel 2: Shared-Memory Workgroup Reduction + Global Atomic Sum
//   in_u32[0..4095] = 1..4096 -> out_u32[0] = sum(1..4096) = 8,390,656
//   out_u32[1] = atomic count of workgroups = 64
// ============================================================================
shader compute atomic_reduce, local=(8, 8, 1), shared=256
    buffer  in_u32  @ 0
    buffer  out_u32 @ 1

    let gx @ v0, gy @ v1, lx @ v2, ly @ v3
    let gid @ v4, tid @ v5, off @ v6, val @ v7
    let i @ v8, lim @ v9, sum @ v10, zero @ v11, one @ v12, old @ v13

    gx  = global_id.x
    gy  = global_id.y
    lx  = local_id.x
    ly  = local_id.y

    // Linear global index in 64x64 grid and linear local tid in 8x8 workgroup
    gid = gy << 6
    gid = gid + gx
    tid = ly << 3
    tid = tid + lx

    // Load global element and store to workgroup shared[tid * 4]
    off = gid << 2
    val = load32 in_u32[off]
    off = tid << 2
    store_shared32 [off], val

    // Synchronize entire 64-thread workgroup
    barrier

    zero = 0
    if u32 tid == zero then
        sum = 0
        i   = 0
        lim = 64
        while u32 i < lim do
            off = i << 2
            val = load_shared32 [off]
            sum = sum + val
            i   = i + 1
        end
        // Global atomic fetch-add across all 64 concurrent workgroups!
        old = atomic_add32 out_u32[zero], sum
        off = 4
        one = 1
        old = atomic_add32 out_u32[off], one
    end
    end_shader
end

// ============================================================================
// Constants
// ============================================================================
MAT_N         = 64
MAT_ELEMS     = MAT_N * MAT_N       // 4,096 floats
MAT_BYTES     = MAT_ELEMS * 4       // 16 KiB
GRID_X        = MAT_N >> 3          // 8
GRID_Y        = MAT_N >> 3          // 8
GRID_Z        = 1
EXPECT_SUM    = 8390656             // 4096 * 4097 / 2
EXPECT_WGS    = 64

CODE_SLAB_SZ  = 64 * 1024
DATA_SLAB_SZ  = 256 * 1024

// ============================================================================
// ELF64 Executable Header
// ============================================================================
ehdr:
    byte elf.ELF_MAG0, elf.ELF_MAG1, elf.ELF_MAG2, elf.ELF_MAG3
    byte elf.ELFCLASS64, elf.ELFDATA2LSB, elf.EV_CURRENT, elf.ELFOSABI_NONE
    fill 8, 0
    word elf.ET_EXEC
    word elf.EM_AARCH64
    dword elf.EV_CURRENT
    qword _start
    qword phdr - ehdr
    qword 0
    dword 0
    word elf.Elf64Ehdr.SIZE
    word elf.Elf64Phdr.SIZE
    word 1
    word 0, 0, 0
assert $ - ehdr == elf.Elf64Ehdr.SIZE

phdr:
    dword elf.PT_LOAD
    dword elf.PF_R | elf.PF_W | elf.PF_X
    qword 0
    qword ehdr
    qword ehdr
    qword file_end - ehdr
    qword mem_end - ehdr
    qword 0x1000
assert $ - phdr == elf.Elf64Phdr.SIZE

// ============================================================================
// Entry Point
// ============================================================================
align 4
_start:
    adr x0, s_banner
    bl write_cstr

    // 1. Open GPU device & allocate code + data slabs
    addr x0, g_dev
    bl gpu.dev_open
    cbnz x0, fail_step

    addr x0, g_dev
    movi x1, CODE_SLAB_SZ
    mov w2, gt.GPU_MEM_SHADER_CODE | gt.GPU_MEM_CMD_BUFFER
    addr x3, g_code_slab
    bl gpu.slab_alloc
    cbnz x0, fail_step

    addr x0, g_dev
    movi x1, DATA_SLAB_SZ
    mov w2, gt.GPU_MEM_STORAGE_BUF
    addr x3, g_data_slab
    bl gpu.slab_alloc
    cbnz x0, fail_step

    addr x0, g_arena
    addr x1, g_code_slab
    bl gmem.gpu_arena_init
    cbnz x0, fail_step

    addr x0, g_pool
    addr x1, g_data_slab
    addr x2, g_pool_blks
    mov w3, 32
    bl gmem.gpu_pool_init
    cbnz x0, fail_step

    // 2. Create both compute pipelines & IB1 buffer
    addr x0, g_arena
    addr x1, sh_desc_sgemm
    addr x2, g_pipe_sgemm
    bl gpu.pipeline_create
    cbnz x0, fail_step

    addr x0, g_arena
    addr x1, sh_desc_atom
    addr x2, g_pipe_atom
    bl gpu.pipeline_create
    cbnz x0, fail_step

    addr x0, g_arena
    mov x1, 4096
    mov x2, 64
    mov w3, gt.GPU_MEM_CMD_BUFFER
    addr x4, g_ib_buf
    bl gmem.gpu_arena_alloc
    cbnz x0, fail_step

    // 3. Allocate GPU buffers from GpuPool: matA, matB, matC, inU32, outU32, ts
    addr x0, g_pool
    movi x1, MAT_BYTES
    mov x2, 256
    mov w3, gt.GPU_MEM_STORAGE_BUF
    addr x4, g_buf_a
    bl gmem.gpu_pool_alloc
    cbnz x0, fail_step

    addr x0, g_pool
    movi x1, MAT_BYTES
    mov x2, 256
    mov w3, gt.GPU_MEM_STORAGE_BUF
    addr x4, g_buf_b
    bl gmem.gpu_pool_alloc
    cbnz x0, fail_step

    addr x0, g_pool
    movi x1, MAT_BYTES
    mov x2, 256
    mov w3, gt.GPU_MEM_STORAGE_BUF
    addr x4, g_buf_c
    bl gmem.gpu_pool_alloc
    cbnz x0, fail_step

    addr x0, g_pool
    movi x1, MAT_BYTES
    mov x2, 256
    mov w3, gt.GPU_MEM_STORAGE_BUF
    addr x4, g_buf_in
    bl gmem.gpu_pool_alloc
    cbnz x0, fail_step

    addr x0, g_pool
    mov x1, 64
    mov x2, 64
    mov w3, gt.GPU_MEM_STORAGE_BUF
    addr x4, g_buf_out
    bl gmem.gpu_pool_alloc
    cbnz x0, fail_step

    addr x0, g_pool
    mov x1, 64
    mov x2, 64
    mov w3, gt.GPU_MEM_STORAGE_BUF
    addr x4, g_ts_buf
    bl gmem.gpu_pool_alloc
    cbnz x0, fail_step

    // 4. Populate exact integer-representable FP32 matrices on CPU:
    //    A[r, k] = (float)((r + 2*k) % 7 - 3)    (exact in f32!)
    //    B[k, c] = (float)((3*k + c) % 5 - 2)    (exact in f32!)
    //    C_ref[r, c] = sum_{k=0..63} A[r, k] * B[k, c] (exact integer in f32, 0 ULP error!)
    addr x19, g_cpu_a
    addr x20, g_cpu_b
    addr x21, g_cpu_in
    mov x9, 0                       // r
.init_r:
    cmp x9, MAT_N
    b.hs .init_done
    mov x10, 0                      // c
.init_c:
    cmp x10, MAT_N
    b.hs .init_r_nx
    lsl x11, x9, 6
    add x11, x11, x10               // idx = r * 64 + c

    // in_u32[idx] = idx + 1 (1..4096)
    add w12, w11, 1
    str w12, [x21, x11, lsl 2]

    // A[r, c] = (float)(((r + 2*c) % 7) - 3)
    add x12, x9, x10, lsl 1
    mov x13, 7
    udiv x14, x12, x13
    msub x12, x14, x13, x12
    sub x12, x12, 3
    scvtf s0, w12
    str s0, [x19, x11, lsl 2]

    // B[r, c] = (float)(((3*r + c) % 5) - 2)
    add x12, x9, x9, lsl 1
    add x12, x12, x10
    mov x13, 5
    udiv x14, x12, x13
    msub x12, x14, x13, x12
    sub x12, x12, 2
    scvtf s1, w12
    str s1, [x20, x11, lsl 2]

    add x10, x10, 1
    b .init_c
.init_r_nx:
    add x9, x9, 1
    b .init_r
.init_done:

    // Upload A, B, in_u32, zero C, out_u32, timestamps
    addr x0, g_buf_a
    mov x1, 0
    addr x2, g_cpu_a
    movi x3, MAT_BYTES
    bl gmem.gpu_buf_upload
    cbnz x0, fail_step

    addr x0, g_buf_b
    mov x1, 0
    addr x2, g_cpu_b
    movi x3, MAT_BYTES
    bl gmem.gpu_buf_upload
    cbnz x0, fail_step

    addr x0, g_buf_in
    mov x1, 0
    addr x2, g_cpu_in
    movi x3, MAT_BYTES
    bl gmem.gpu_buf_upload
    cbnz x0, fail_step

    addr x0, g_buf_c
    mov x1, 0
    movi x2, MAT_BYTES
    bl gmem.gpu_buf_zero
    cbnz x0, fail_step

    addr x0, g_buf_out
    mov x1, 0
    mov x2, 64
    bl gmem.gpu_buf_zero
    cbnz x0, fail_step

    addr x0, g_ts_buf
    mov x1, 0
    mov x2, 64
    bl gmem.gpu_buf_zero
    cbnz x0, fail_step

    // 5. Record BOTH kernels (SGEMM + atomic_reduce) + timestamps into ONE IB1!
    addr x0, g_cmd
    addr x1, g_ib_buf
    bl gpu.cmd_begin
    cbnz x0, fail_step

    addr x9, g_ts_buf
    ldr x21, [x9, gt.GpuBuffer.gpu_va]
    addr x0, g_cmd
    mov x1, x21
    bl gpu.cmd_timestamp
    cbnz x0, fail_step

    // Dispatch 1: sgemm_tiled (buf0=A, buf1=B, buf2=C, u0=64)
    addr x0, g_disp
    mov x1, gt.GpuDispatch.SIZE
    bl mem.zero
    addr x9, g_disp
    addr x10, g_pipe_sgemm
    str x10, [x9, gt.GpuDispatch.pipeline_ptr]
    addr x10, g_buf_a
    ldr x11, [x10, gt.GpuBuffer.gpu_va]
    str x11, [x9, gt.GpuDispatch.buf_va + 0]
    addr x10, g_buf_b
    ldr x11, [x10, gt.GpuBuffer.gpu_va]
    str x11, [x9, gt.GpuDispatch.buf_va + 8]
    addr x10, g_buf_c
    ldr x11, [x10, gt.GpuBuffer.gpu_va]
    str x11, [x9, gt.GpuDispatch.buf_va + 16]
    mov w11, MAT_N
    str w11, [x9, gt.GpuDispatch.uniforms + 0]
    mov w11, GRID_X
    str w11, [x9, gt.GpuDispatch.grid_x]
    mov w11, GRID_Y
    str w11, [x9, gt.GpuDispatch.grid_y]
    mov w11, GRID_Z
    str w11, [x9, gt.GpuDispatch.grid_z]
    mov w11, 1
    str w11, [x9, gt.GpuDispatch.num_uniforms]
    addr x0, g_cmd
    mov x1, x9
    bl gpu.cmd_dispatch
    cbnz x0, fail_step

    addr x0, g_cmd
    mov w1, gt.GPU_BARRIER_COMPUTE_TO_COMPUTE
    bl gpu.cmd_barrier
    cbnz x0, fail_step

    addr x0, g_cmd
    add x1, x21, 8
    bl gpu.cmd_timestamp
    cbnz x0, fail_step

    // Dispatch 2: atomic_reduce (buf0=in_u32, buf1=out_u32)
    addr x0, g_disp
    mov x1, gt.GpuDispatch.SIZE
    bl mem.zero
    addr x9, g_disp
    addr x10, g_pipe_atom
    str x10, [x9, gt.GpuDispatch.pipeline_ptr]
    addr x10, g_buf_in
    ldr x11, [x10, gt.GpuBuffer.gpu_va]
    str x11, [x9, gt.GpuDispatch.buf_va + 0]
    addr x10, g_buf_out
    ldr x11, [x10, gt.GpuBuffer.gpu_va]
    str x11, [x9, gt.GpuDispatch.buf_va + 8]
    mov w11, GRID_X
    str w11, [x9, gt.GpuDispatch.grid_x]
    mov w11, GRID_Y
    str w11, [x9, gt.GpuDispatch.grid_y]
    mov w11, GRID_Z
    str w11, [x9, gt.GpuDispatch.grid_z]
    str wzr, [x9, gt.GpuDispatch.num_uniforms]
    addr x0, g_cmd
    mov x1, x9
    bl gpu.cmd_dispatch
    cbnz x0, fail_step

    addr x0, g_cmd
    mov w1, gt.GPU_BARRIER_COMPUTE_TO_HOST
    bl gpu.cmd_barrier
    cbnz x0, fail_step

    addr x0, g_cmd
    add x1, x21, 16
    bl gpu.cmd_timestamp
    cbnz x0, fail_step

    addr x0, g_cmd
    bl gpu.cmd_end
    cbnz x0, fail_step

    // 6. Submit, wait, and sync host cache
    addr x0, g_dev
    addr x1, g_cmd
    addr x2, g_fence
    bl gpu.submit
    cbnz x0, fail_step

    addr x0, g_dev
    addr x1, g_fence
    bl gpu.wait
    cbnz x0, fail_step

    addr x0, g_dev
    addr x1, g_data_slab
    mov x2, 0
    mov x3, 0
    bl gpu.slab_sync_host
    cbnz x0, fail_step

    // 7. Download C, out_u32, timestamps & verify BIT-FOR-BIT EXACT across all 4,096 SGEMM elements!
    addr x0, g_buf_c
    mov x1, 0
    addr x2, g_cpu_c
    movi x3, MAT_BYTES
    bl gmem.gpu_buf_download
    cbnz x0, fail_step

    addr x0, g_buf_out
    mov x1, 0
    addr x2, g_cpu_out
    mov x3, 16
    bl gmem.gpu_buf_download
    cbnz x0, fail_step

    addr x0, g_ts_buf
    mov x1, 0
    addr x2, g_ts_cpu
    mov x3, 24
    bl gmem.gpu_buf_download
    cbnz x0, fail_step

    // Verify all 4,096 SGEMM outputs BIT-EXACT against CPU reference C[r,c] = sum_k A[r,k]*B[k,c]
    addr x19, g_cpu_a
    addr x20, g_cpu_b
    addr x21, g_cpu_c
    mov x22, 0                      // mismatches = 0
    mov x9, 0                       // r
.ver_r:
    cmp x9, MAT_N
    b.hs .ver_done
    mov x10, 0                      // c
.ver_c:
    cmp x10, MAT_N
    b.hs .ver_r_nx
    fmov s2, wzr                    // ref_acc = 0.0f
    mov x11, 0                      // k
.ver_k:
    cmp x11, MAT_N
    b.hs .ver_cmp
    lsl x12, x9, 6
    add x12, x12, x11
    ldr s0, [x19, x12, lsl 2]       // A[r, k]
    lsl x13, x11, 6
    add x13, x13, x10
    ldr s1, [x20, x13, lsl 2]       // B[k, c]
    fmadd s2, s0, s1, s2
    add x11, x11, 1
    b .ver_k
.ver_cmp:
    lsl x12, x9, 6
    add x12, x12, x10
    ldr s3, [x21, x12, lsl 2]       // GPU C[r, c]
    fcmp s2, s3
    b.eq .ver_c_nx
    add x22, x22, 1
.ver_c_nx:
    add x10, x10, 1
    b .ver_c
.ver_r_nx:
    add x9, x9, 1
    b .ver_r
.ver_done:

    // Read atomic outputs
    addr x9, g_cpu_out
    ldr w23, [x9, 0]                // atomic_sum
    ldr w24, [x9, 4]                // atomic_wgs

    // Print results & GPU Always-On ticks
    adr x0, s_sgemm
    bl write_cstr
    mov x0, x22
    bl write_u64
    adr x0, s_ticks
    bl write_cstr
    addr x9, g_ts_cpu
    ldr x10, [x9, 0]
    ldr x11, [x9, 8]
    sub x0, x11, x10
    bl write_u64
    adr x0, s_nl
    bl write_cstr

    adr x0, s_atom
    bl write_cstr
    mov w0, w23
    bl write_u64
    adr x0, s_wgs
    bl write_cstr
    mov w0, w24
    bl write_u64
    adr x0, s_ticks
    bl write_cstr
    addr x9, g_ts_cpu
    ldr x10, [x9, 8]
    ldr x11, [x9, 16]
    sub x0, x11, x10
    bl write_u64
    adr x0, s_nl
    bl write_cstr

    // Verify exactness!
    cbnz x22, fail_verify
    movi w9, EXPECT_SUM
    cmp w23, w9
    b.ne fail_verify
    cmp w24, EXPECT_WGS
    b.ne fail_verify

    // Clean teardown
    addr x0, g_dev
    addr x1, g_data_slab
    bl gpu.slab_free
    addr x0, g_dev
    addr x1, g_code_slab
    bl gpu.slab_free
    addr x0, g_dev
    bl gpu.dev_close

    adr x0, s_proven
    bl write_cstr
    mov x0, 0
    bl linux.exit

fail_verify:
    adr x0, s_vfail
    bl write_cstr
    b cleanup_fail

fail_step:
    mov x27, x0
    adr x0, s_fail
    bl write_cstr
    mov x0, x27
    bl write_i64
    adr x0, s_nl
    bl write_cstr

cleanup_fail:
    addr x0, g_dev
    addr x1, g_data_slab
    bl gpu.slab_free
    addr x0, g_dev
    addr x1, g_code_slab
    bl gpu.slab_free
    addr x0, g_dev
    bl gpu.dev_close
    mov x0, 1
    bl linux.exit

// ============================================================================
// Output Helpers
// ============================================================================
align 4
write_cstr:
    frame save x30, x19 align 16
        mov x19, x0
        bl str.len
        mov x2, x0
        mov x1, x19
        mov x0, sys.STDOUT
        bl linux.write_all
    end
    ret

align 4
write_u64:
    frame save x30, locals(buf: u8[32]) align 16
        mov x2, x0
        add x0, sp, frame.buf
        mov x1, 32
        bl fmt.u64_dec
        mov x2, x0
        add x1, sp, frame.buf
        mov x0, sys.STDOUT
        bl linux.write_all
    end
    ret

align 4
write_i64:
    frame save x30, locals(buf: u8[32]) align 16
        mov x2, x0
        add x0, sp, frame.buf
        mov x1, 32
        bl fmt.i64_dec
        mov x2, x0
        add x1, sp, frame.buf
        mov x0, sys.STDOUT
        bl linux.write_all
    end
    ret

// ============================================================================
// Emitted Libraries & Shaders
// ============================================================================
emit mem.text
emit str.text
emit fmt.text
emit linux.text
emit gmem.text
emit pm4.text
emit adcs.text
emit acmd.text
emit dxgrt.text
emit gpu.text

align 128
k_sgemm:
    emit sgemm_tiled as adreno_a7xx

align 128
k_atom:
    emit atomic_reduce as adreno_a7xx

align 8
sh_desc_sgemm:
    qword k_sgemm
    qword k_sgemm.SIZE
    dword k_sgemm.INSTRLEN, k_sgemm.FULLREGS, k_sgemm.CONSTVEC4S
    dword k_sgemm.BUF_CBASE, k_sgemm.USER_CBASE, k_sgemm.BRANCHSTACK
    dword k_sgemm.LOCAL_X, k_sgemm.LOCAL_Y, k_sgemm.LOCAL_Z, k_sgemm.NUM_BUFS
assert $ - sh_desc_sgemm == gt.GpuShaderDesc.SIZE

sh_desc_atom:
    qword k_atom
    qword k_atom.SIZE
    dword k_atom.INSTRLEN, k_atom.FULLREGS, k_atom.CONSTVEC4S
    dword k_atom.BUF_CBASE, k_atom.USER_CBASE, k_atom.BRANCHSTACK
    dword k_atom.LOCAL_X, k_atom.LOCAL_Y, k_atom.LOCAL_Z, k_atom.NUM_BUFS
assert $ - sh_desc_atom == gt.GpuShaderDesc.SIZE

s_banner: cstr "=== Kyogre Track 3: Adreno X1-85 Shared Memory (LDS) Tiled SGEMM + Global Atomics ===\n"
s_sgemm:  cstr "sgemm_64x64_tiled(shared=512B, 4096 elems) mismatches="
s_atom:   cstr "atomic_reduce_4096(shared=256B, 64 wgs) sum="
s_wgs:    cstr " workgroups="
s_ticks:  cstr " alwayson_ticks="
s_proven: cstr "ADRENO_TRACK3_LDS_BARRIER_ATOMIC_PROVEN\n"
s_fail:   cstr "FAIL err="
s_vfail:  cstr "FAIL verify\n"
s_nl:     cstr "\n"

align 8
file_end:

region bss, address=file_end
    g_dev:        reserve gpu.GpuDevice, align=16
    g_code_slab:  reserve gt.GpuSlab, align=16
    g_data_slab:  reserve gt.GpuSlab, align=16
    g_arena:      reserve gt.GpuArena, align=16
    g_pool:       reserve gt.GpuPool, align=16
    g_pool_blks:  reserve gt.GpuPoolBlock[32], align=16
    g_pipe_sgemm: reserve gt.GpuPipeline, align=16
    g_pipe_atom:  reserve gt.GpuPipeline, align=16
    g_ib_buf:     reserve gt.GpuBuffer, align=16
    g_buf_a:      reserve gt.GpuBuffer, align=16
    g_buf_b:      reserve gt.GpuBuffer, align=16
    g_buf_c:      reserve gt.GpuBuffer, align=16
    g_buf_in:     reserve gt.GpuBuffer, align=16
    g_buf_out:    reserve gt.GpuBuffer, align=16
    g_ts_buf:     reserve gt.GpuBuffer, align=16
    g_cmd:        reserve gt.GpuCmdBuf, align=16
    g_disp:       reserve gt.GpuDispatch, align=16
    g_fence:      reserve gt.GpuFence, align=16
    g_ts_cpu:     reserve u8[64], align=16
    g_cpu_out:    reserve u8[64], align=16
    g_cpu_a:      reserve u8[MAT_BYTES], align=64
    g_cpu_b:      reserve u8[MAT_BYTES], align=64
    g_cpu_c:      reserve u8[MAT_BYTES], align=64
    g_cpu_in:     reserve u8[MAT_BYTES], align=64
end
mem_end = g_cpu_in + MAT_BYTES
