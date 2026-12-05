// examples/gpu/m4_unified_backend.asm — Zero-C Apple M4 Proof of Unified `std/gpu/backend.asm` + `std/gpu/mem.asm`!
// Imports ONLY portable `std/gpu/types.asm`, `std/gpu/mem.asm`, and `std/gpu/backend.asm` (auto-selected via
// `--target darwin_a64 --gpu apple_msl` to `std/gpu/backend_gpuapple_msl_abidarwin_a64.asm`)!
// Exercises the complete unified GPU compute stack live on Apple M4:
//   - gpu.dev_open_procs -> gpu.slab_alloc (256 KiB) -> gmem.arena_init + 4 sub-allocated GpuBuffers
//   - gpu.pipeline_create (lazy Metal PSO compile) -> gpu.cmd_begin -> 2 chained dispatches + cmd_barrier
//   - gpu.cmd_marker32 + gpu.cmd_timestamp + gpu.cmd_end -> gpu.submit -> gpu.wait -> bit-exact verification!

org 0x100000000

import "std/macho64_exe.asm" as mo_exe
import "std/os/darwin.asm" as dos
import "std/gpu/types.asm" as gt
import "std/gpu/mem.asm" as gmem
import "std/gpu/backend.asm" as gbe

// Portable Shader IR kernel: dst[gid] = src[gid] * 3 + bias
shader compute affine_cs, local=(64, 1, 1)
    buffer dst @ 0
    buffer src @ 1
    uniform bias @ 0

    let gid @ v0, off @ v1, val @ v2, t @ v3, k3 @ v4, b @ v5
    gid = global_id.x
    off = gid << 2
    val = load32 src[off]
    k3  = 3
    b   = bias
    t   = val * k3
    t   = t + b
    store32 dst[off], t
    end_shader
end

mach_hdr:
    emit mo_exe.hdr_metal(entry=_start, base=mach_hdr, text_end=text_end, data_seg=data_seg, linkedit_seg=linkedit_seg, linkedit_end=linkedit_end, uuid1=0x66696e75)

align 4
_start:
    frame save x19..x25, x29, x30, locals(dev: u8[288], slab: u8[48], arena: u8[48], b_ib: u8[40], b_a: u8[40], b_b: u8[40], b_m: u8[40], sdesc: u8[56], pipe: u8[88], cb: u8[48], disp: u8[96], fence: u8[24]), align 16
        // 1. Open unified Apple Metal GPU device
        add x0, sp, frame.dev
        adrp x1, got_metal_procs
        bl gbe.dev_open_procs
        cbnz x0, .fail

        // 2. Allocate ONE 256 KiB unified slab & sub-allocate 4 buffers via std/gpu/mem.asm GpuArena
        add x0, sp, frame.dev
        movz x1, 0x0004, lsl 16         // 256 KiB
        mov w2, gt.GPU_MEM_HOST_VISIBLE | gt.GPU_MEM_HOST_COHERENT | gt.GPU_MEM_STORAGE_BUF
        add x3, sp, frame.slab
        bl gbe.slab_alloc
        cbnz x0, .fail

        add x0, sp, frame.arena
        add x1, sp, frame.slab
        bl gmem.gpu_arena_init
        cbnz x0, .fail

        // Sub-allocate IB (4096B), buf_a (4096B), buf_b (4096B), marker/ts buf (256B)
        add x0, sp, frame.arena
        mov x1, 4096
        mov x2, 64
        mov w3, gt.GPU_MEM_CMD_BUFFER
        add x4, sp, frame.b_ib
        bl gmem.gpu_arena_alloc
        cbnz x0, .fail

        add x0, sp, frame.arena
        mov x1, 4096
        mov x2, 64
        mov w3, gt.GPU_MEM_STORAGE_BUF
        add x4, sp, frame.b_a
        bl gmem.gpu_arena_alloc
        cbnz x0, .fail

        add x0, sp, frame.arena
        mov x1, 4096
        mov x2, 64
        mov w3, gt.GPU_MEM_STORAGE_BUF
        add x4, sp, frame.b_b
        bl gmem.gpu_arena_alloc
        cbnz x0, .fail

        add x0, sp, frame.arena
        mov x1, 256
        mov x2, 64
        mov w3, gt.GPU_MEM_STORAGE_BUF
        add x4, sp, frame.b_m
        bl gmem.gpu_arena_alloc
        cbnz x0, .fail

        // Seed buf_a[i] = i (for i = 0..255)
        ldr x9, [sp, frame.b_a + gt.GpuBuffer.cpu_va]
        mov w10, 0
    .seed_lp:
        str w10, [x9, x10, lsl 2]
        add w10, w10, 1
        cmp w10, 256
        b.lt .seed_lp

        // 3. Create unified compute pipeline from PIE-safe GpuShaderDesc
        adr x9, sh_msl
        str x9, [sp, frame.sdesc + gt.GpuShaderDesc.code_ptr]
        mov x9, sh_msl_end - sh_msl
        str x9, [sp, frame.sdesc + gt.GpuShaderDesc.code_bytes]
        mov w9, 64
        str w9, [sp, frame.sdesc + gt.GpuShaderDesc.local_x]
        mov w9, 1
        str w9, [sp, frame.sdesc + gt.GpuShaderDesc.local_y]
        str w9, [sp, frame.sdesc + gt.GpuShaderDesc.local_z]
        mov w9, 2
        str w9, [sp, frame.sdesc + gt.GpuShaderDesc.num_bufs]
        add x0, sp, frame.pipe
        add x1, sp, frame.sdesc
        add x2, sp, frame.arena
        bl gbe.pipeline_create
        cbnz x0, .fail

        // 4. Record chained 2-pass compute command buffer + barrier + marker32 + timestamp
        add x0, sp, frame.cb
        add x1, sp, frame.b_ib
        bl gbe.cmd_begin
        cbnz x0, .fail

        // Pass 1: buf_b[i] = buf_a[i] * 3 + 7   (256 threads = 4 workgroups x 64)
        add x9, sp, frame.pipe
        str x9, [sp, frame.disp + gt.GpuDispatch.pipeline_ptr]
        ldr x9, [sp, frame.b_b + gt.GpuBuffer.gpu_va]
        str x9, [sp, frame.disp + gt.GpuDispatch.buf_va + 0]
        ldr x9, [sp, frame.b_a + gt.GpuBuffer.gpu_va]
        str x9, [sp, frame.disp + gt.GpuDispatch.buf_va + 8]
        str xzr, [sp, frame.disp + gt.GpuDispatch.buf_va + 16]
        str xzr, [sp, frame.disp + gt.GpuDispatch.buf_va + 24]
        mov w9, 7
        str w9, [sp, frame.disp + gt.GpuDispatch.uniforms + 0]
        mov w9, 4
        str w9, [sp, frame.disp + gt.GpuDispatch.grid_x]
        mov w9, 1
        str w9, [sp, frame.disp + gt.GpuDispatch.grid_y]
        str w9, [sp, frame.disp + gt.GpuDispatch.grid_z]
        str w9, [sp, frame.disp + gt.GpuDispatch.num_uniforms]
        str wzr, [sp, frame.disp + gt.GpuDispatch.flags]

        add x0, sp, frame.cb
        add x1, sp, frame.disp
        bl gbe.cmd_dispatch
        cbnz x0, .fail

        add x0, sp, frame.cb
        mov x1, gt.GPU_BARRIER_COMPUTE_TO_COMPUTE
        bl gbe.cmd_barrier
        cbnz x0, .fail

        // Pass 2: buf_a[i] = buf_b[i] * 3 + 11 = (i*3 + 7)*3 + 11 = i*9 + 32
        ldr x9, [sp, frame.b_a + gt.GpuBuffer.gpu_va]
        str x9, [sp, frame.disp + gt.GpuDispatch.buf_va + 0]
        ldr x9, [sp, frame.b_b + gt.GpuBuffer.gpu_va]
        str x9, [sp, frame.disp + gt.GpuDispatch.buf_va + 8]
        mov w9, 11
        str w9, [sp, frame.disp + gt.GpuDispatch.uniforms + 0]

        add x0, sp, frame.cb
        add x1, sp, frame.disp
        bl gbe.cmd_dispatch
        cbnz x0, .fail

        // Marker32 at b_m+0 == 0xCAFE1234 and Timestamp at b_m+8 != 0
        add x0, sp, frame.cb
        ldr x1, [sp, frame.b_m + gt.GpuBuffer.gpu_va]
        movz w2, 0x1234
        movk w2, 0xcafe, lsl 16
        bl gbe.cmd_marker32
        cbnz x0, .fail

        add x0, sp, frame.cb
        ldr x1, [sp, frame.b_m + gt.GpuBuffer.gpu_va]
        add x1, x1, 8
        bl gbe.cmd_timestamp
        cbnz x0, .fail

        add x0, sp, frame.cb
        bl gbe.cmd_end
        cbnz x0, .fail

        // 5. Submit & Wait
        add x0, sp, frame.dev
        add x1, sp, frame.cb
        add x2, sp, frame.fence
        bl gbe.submit
        cbnz x0, .fail

        add x0, sp, frame.dev
        add x1, sp, frame.fence
        mov x2, 0
        bl gbe.wait
        cbnz x0, .fail

        // 6. Verify all 256 elements: buf_a[i] == i*9 + 32, marker == 0xCAFE1234, timestamp != 0
        ldr x9, [sp, frame.b_a + gt.GpuBuffer.cpu_va]
        mov w10, 0
        mov w11, 9
    .chk_lp:
        ldr w12, [x9, x10, lsl 2]
        mul w13, w10, w11
        add w13, w13, 32
        cmp w12, w13
        b.ne .fail
        add w10, w10, 1
        cmp w10, 256
        b.lt .chk_lp

        ldr x9, [sp, frame.b_m + gt.GpuBuffer.cpu_va]
        ldr w10, [x9, 0]
        movz w11, 0x1234
        movk w11, 0xcafe, lsl 16
        cmp w10, w11
        b.ne .fail
        ldr x12, [x9, 8]
        cbz x12, .fail

        // 7. Clean teardown
        add x0, sp, frame.dev
        add x1, sp, frame.slab
        bl gbe.slab_free
        cbnz x0, .fail
        add x0, sp, frame.dev
        bl gbe.dev_close
        cbnz x0, .fail

        mov x0, 1
        adr x1, s_pass
        mov x2, s_pass_end - s_pass
        bl dos.write_all
        mov x0, 0
        bl dos.exit

    .fail:
        mov x0, 2
        adr x1, s_fail
        mov x2, s_fail_end - s_fail
        bl dos.write_all
        mov x0, 1
        bl dos.exit
    end
    ret

s_pass: byte "PASS: Unified std/gpu/backend.asm (apple_msl/darwin_a64) + GpuArena sub-alloc + 2-pass compute + marker + ts on M4!\n"
s_pass_end:
s_fail: byte "FAIL: Unified std/gpu/backend.asm M4 test failed!\n"
s_fail_end:

emit dos.text
emit gmem.text
emit gbe.text

align 8
sh_msl:
    emit affine_cs as gpu.target
sh_msl_end:

text_end:
align 0x4000

data_seg:
got_metal_procs:
    emit mo_exe.got_metal

linkedit_seg:
    emit mo_exe.fixups_metal(base=mach_hdr, data_seg=data_seg, linkedit_seg=linkedit_seg)
linkedit_end:
