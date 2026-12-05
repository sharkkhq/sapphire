// examples/gpu/m4_aquarium.asm — Apple M4 GPU "The Aquarium" Procedural Shader Engine
// Target: `darwin_a64` (100% PIC flat payload, zero libc, assembly-time `emit ... as apple_msl`).
// Entry table at offset 0:
//   +0: b aq_init    (x0=AqState*, x1=const MetalProcs*, x2=width, x3=height) -> x0=0 / neg err
//   +4: b aq_render  (x0=AqState*, x1=exhibit_idx, x2=const u8* ubo64)        -> x0=fb_cpu_ptr / 0

import "std/gpu/apple/metal_rt.asm" as mtl
import "examples/gpu/aquarium_shaders/gs_liquids_01_impact_splash_crown.asm" as sh_splash
import "examples/gpu/aquarium_shaders/gs_fungi_marine_06_translucent_moon_jellyfish_bell.asm" as sh_jelly
import "examples/gpu/aquarium_shaders/gs_vfx_stylized_04_violet_void_blackhole_pull.asm" as sh_void
import "examples/gpu/aquarium_shaders/gs_vfx_stylized_09_jade_wind_tornado_ribbons.asm" as sh_jade
import "examples/gpu/aquarium_shaders/gs_animal_01_human_iris_fibres_responding_to_pupil_dilation.asm" as sh_iris
import "examples/gpu/aquarium_shaders/gs_minerals_02_quartz_points_lining_a_geode.asm" as sh_geode

AQ_NUM_EXHIBITS = 6

// Caller-owned Aquarium M4 GPU state (256 bytes)
struct AqState, layout=c
    ctx:     u8[32]         // +0   mtl.MetalCtx
    buf_fb:  u8[24]         // +32  mtl.MetalBuf (width * height * 4 BGRA8)
    buf_ubo: u8[24]         // +56  mtl.MetalBuf (256B UBO)
    buf_u:   u8[24]         // +80  mtl.MetalBuf (64B dims: {w, h})
    width:   u64            // +104
    height:  u64            // +112
    kernels: u8[96]         // +120 6 * mtl.MetalKernel (16B each)
    _pad:    u8[40]         // +216 -> 256B
end
assert AqState.SIZE == 256
assert AqState.kernels == 120

// Offset 0: fixed 2-slot PIC entry vector
entry_table:
    b aq_init
    b aq_render

contract aq_init
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 256
    stack_net 0
end

contract aq_render
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 352
    stack_net 0
end

// aq_init(x0=AqState*, x1=const MetalProcs*, x2=width, x3=height) -> x0=0 / neg err
aq_init:
    frame save x19..x25, x29, x30, align 16
        mov x19, x0                     // AqState*
        mov x20, x1                     // MetalProcs*
        mov x21, x2                     // width
        mov x22, x3                     // height
        cbz x19, .ai_err
        cbz x20, .ai_err
        str x21, [x19, AqState.width]
        str x22, [x19, AqState.height]

        // 1. Initialize Metal device + queue on Apple M4
        mov x0, x19                     // &state->ctx (offset 0)
        mov x1, x20
        bl mtl.metal_init
        cbnz x0, .ai_err

        // 2. Allocate unified-memory buffers: fb (w*h*4), ubo (256B), dims (64B)
        mul x2, x21, x22
        lsl x2, x2, 2
        mov x0, x19
        add x1, x19, AqState.buf_fb
        bl mtl.metal_buf_alloc
        cbnz x0, .ai_err

        mov x0, x19
        add x1, x19, AqState.buf_ubo
        mov x2, 256
        bl mtl.metal_buf_alloc
        cbnz x0, .ai_err

        mov x0, x19
        add x1, x19, AqState.buf_u
        mov x2, 64
        bl mtl.metal_buf_alloc
        cbnz x0, .ai_err

        // Populate uniform dims {width, height} into buf_u
        ldr x9, [x19, AqState.buf_u + mtl.MetalBuf.cpu_ptr]
        str w21, [x9, 0]
        str w22, [x9, 4]

        // 3. Compile all 6 assembly-time-emitted MSL Aquarium shaders into Metal 4 PSOs
        adr x23, sh_rel_tbl
        mov x24, 0
    .ai_comp_loop:
        ldr x9, [x23, x24, lsl 3]       // relative byte offset from sh_rel_tbl
        add x2, x23, x9                 // NUL-terminated MSL source pointer
        lsl x10, x24, 4                 // idx * MetalKernel.SIZE (16)
        add x1, x19, AqState.kernels
        add x1, x1, x10
        mov x0, x19
        adr x3, s_fn_main
        bl mtl.metal_compile_msl
        cbnz x0, .ai_err
        add x24, x24, 1
        cmp x24, AQ_NUM_EXHIBITS
        b.lt .ai_comp_loop

        mov x0, 0
        b .ai_done
    .ai_err:
        mov x0, -1
    .ai_done:
    end
    ret

// aq_render(x0=AqState*, x1=exhibit_idx, x2=const u8* ubo64) -> x0=fb_cpu_ptr / 0
aq_render:
    frame save x19..x22, x29, x30, locals(disp: u8[88]), align 16
        mov x19, x0                     // AqState*
        mov x20, x1                     // exhibit_idx
        mov x21, x2                     // const u8* ubo64
        cbz x19, .ar_err
        cmp x20, AQ_NUM_EXHIBITS
        b.hs .ar_err

        // Copy 64-byte UBO into unified-memory buf_ubo
        ldr x9, [x19, AqState.buf_ubo + mtl.MetalBuf.cpu_ptr]
        mov x10, 0
    .ar_ubo_cpy:
        ldr x11, [x21, x10]
        str x11, [x9, x10]
        add x10, x10, 8
        cmp x10, 64
        b.lt .ar_ubo_cpy

        // Build MetalDispatch: buf0=fb, buf1=ubo, unif=dims, grid=(w/8, h/4, 1), local=(8, 4, 1)
        add x9, x19, AqState.buf_fb
        str x9, [sp, frame.disp + mtl.MetalDispatch.buf0]
        add x9, x19, AqState.buf_ubo
        str x9, [sp, frame.disp + mtl.MetalDispatch.buf1]
        str xzr, [sp, frame.disp + mtl.MetalDispatch.buf2]
        str xzr, [sp, frame.disp + mtl.MetalDispatch.buf3]
        add x9, x19, AqState.buf_u
        str x9, [sp, frame.disp + mtl.MetalDispatch.unif]

        ldr x9, [x19, AqState.width]
        add x9, x9, 7
        lsr x9, x9, 3
        str x9, [sp, frame.disp + mtl.MetalDispatch.grid_x]
        ldr x9, [x19, AqState.height]
        add x9, x9, 3
        lsr x9, x9, 2
        str x9, [sp, frame.disp + mtl.MetalDispatch.grid_y]
        mov x9, 1
        str x9, [sp, frame.disp + mtl.MetalDispatch.grid_z]
        mov x9, 8
        str x9, [sp, frame.disp + mtl.MetalDispatch.local_x]
        mov x9, 4
        str x9, [sp, frame.disp + mtl.MetalDispatch.local_y]
        mov x9, 1
        str x9, [sp, frame.disp + mtl.MetalDispatch.local_z]

        // Dispatch kernel[exhibit_idx] on Apple M4 GPU
        mov x0, x19
        lsl x10, x20, 4
        add x1, x19, AqState.kernels
        add x1, x1, x10
        add x2, sp, frame.disp
        bl mtl.metal_dispatch_sync
        cbnz x0, .ar_err

        ldr x0, [x19, AqState.buf_fb + mtl.MetalBuf.cpu_ptr]
        b .ar_done
    .ar_err:
        mov x0, 0
    .ar_done:
    end
    ret

s_fn_main: byte "kyogre_main", 0

align 8
sh_rel_tbl:
    qword msl_splash - sh_rel_tbl
    qword msl_jelly  - sh_rel_tbl
    qword msl_void   - sh_rel_tbl
    qword msl_jade   - sh_rel_tbl
    qword msl_iris   - sh_rel_tbl
    qword msl_geode  - sh_rel_tbl

// Emit freestanding Metal runtime
emit mtl.text

// Emit all 6 Aquarium shaders directly as NUL-terminated MSL at assembly time!
align 8
msl_splash:
    emit sh_splash.gs_liquids_01_impact_splash_crown as apple_msl
align 8
msl_jelly:
    emit sh_jelly.gs_fungi_marine_06_translucent_moon_jellyfish_bell as apple_msl
align 8
msl_void:
    emit sh_void.gs_vfx_stylized_04_violet_void_blackhole_pull as apple_msl
align 8
msl_jade:
    emit sh_jade.gs_vfx_stylized_09_jade_wind_tornado_ribbons as apple_msl
align 8
msl_iris:
    emit sh_iris.gs_animal_01_human_iris_fibres_responding_to_pupil_dilation as apple_msl
align 8
msl_geode:
    emit sh_geode.gs_minerals_02_quartz_points_lining_a_geode as apple_msl
