// std/gpu/apple/metal_gfx.asm — Layer 2: Apple Silicon (M1..M4 / AGX) Metal 3D Hardware Graphics Runtime
// Target: `darwin_a64` (Apple Silicon ARM64).
// Dependencies: Layer 2 (std/gpu/apple/metal_rt.asm).
// Zero hidden mutable globals; 100% PIC; 0 bytes emitted on import.
// Provides 2D textures (Shared/Private), CPU upload/readback, RenderPipelineState + DepthStencilState + SamplerState,
// and synchronous 3D render-pass submission via objc_msgSend, 100% contract-verified on darwin_a64.

import "metal_rt.asm" as mtl

// ---- Metal Pixel Formats, Storage Modes, Usage & Enum Constants ----
MTL_PF_R32_UINT        = 53
MTL_PF_RGBA8_UNORM     = 70
MTL_PF_BGRA8_UNORM     = 80
MTL_PF_RGBA16_FLOAT    = 115
MTL_PF_DEPTH32_FLOAT   = 252

MTL_STORAGE_SHARED     = 0
MTL_STORAGE_PRIVATE    = 2

MTL_USAGE_SHADER_READ  = 1
MTL_USAGE_RENDER_TGT   = 4
MTL_USAGE_READ_RT      = 5          // ShaderRead | RenderTarget

MTL_LOAD_CLEAR         = 2
MTL_STORE_DONTCARE     = 0
MTL_STORE_STORE        = 1

MTL_CMP_LESS           = 1
MTL_PRIM_TRIANGLE      = 3
MTL_FILTER_NEAREST     = 0
MTL_FILTER_LINEAR      = 1
MTL_ADDR_REPEAT        = 2

// ---- 2D Texture Wrapper (24 bytes) ----
struct MetalTex, layout=c
    mtl_tex: u64        // +0  id<MTLTexture>
    width:   u32        // +8
    height:  u32        // +12
    fmt:     u32        // +16 MTLPixelFormat
    _pad:    u32        // +20
end
assert MetalTex.SIZE == 24

// ---- 3D Render Pipeline + Depth/Sampler State (40 bytes) ----
struct MetalGfxPipe, layout=c
    vs_lib:  u64        // +0  id<MTLLibrary>
    fs_lib:  u64        // +8  id<MTLLibrary>
    pso:     u64        // +16 id<MTLRenderPipelineState>
    dss:     u64        // +24 id<MTLDepthStencilState>
    samp:    u64        // +32 id<MTLSamplerState>
end
assert MetalGfxPipe.SIZE == 40

// ---- 3D Render Pass & Draw Descriptor (88 bytes) ----
struct MetalDrawDesc, layout=c
    color_tex:     u64  // +0  MetalTex* (required)
    depth_tex:     u64  // +8  MetalTex* (nullable)
    vb:            u64  // +16 MetalBuf* (vertex buffer -> binding 5)
    vs_unif:       u64  // +24 MetalBuf* (nullable -> VS binding 4)
    fs_unif:       u64  // +32 MetalBuf* (nullable -> FS binding 4)
    tex0:          u64  // +40 MetalTex* (nullable -> FS texture 0)
    vb_stride_u32: u32  // +48 stride in u32s (8 for 32B, 12 for 48B)
    vcount:        u32  // +52 vertex count
    clear_r:       f64  // +56 MTLClearColor.red
    clear_g:       f64  // +64 MTLClearColor.green
    clear_b:       f64  // +72 MTLClearColor.blue
    clear_a:       f64  // +80 MTLClearColor.alpha
end
assert MetalDrawDesc.SIZE == 88

if_abi darwin_a64

// ---- Additional Typed ObjC Callback Contracts (HFA / 6-arg) ----
contract cb_gfx_6
    callback
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_max 0
    stack_net 0
end

contract cb_gfx_clear_color
    callback
    inputs    abi.arg0, abi.arg1, v0, v1, v2, v3
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_max 0
    stack_net 0
end

contract cb_gfx_clear_depth
    callback
    inputs    abi.arg0, abi.arg1, v0
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_max 0
    stack_net 0
end

// ---- Public 3D Runtime Contracts ----
contract metal_tex_alloc
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 160
    stack_net 0
end

contract metal_tex_upload
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 160
    stack_net 0
end

contract metal_tex_readback
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 160
    stack_net 0
end

contract metal_gfx_pipe_create
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 224
    stack_net 0
end

contract metal_gfx_draw_sync
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 240
    stack_net 0
end

contract metal_gfx_draw_instanced_sync
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 256
    stack_net 0
end

contract metal_gfx_draw_mrt2_sync
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 256
    stack_net 0
end

region text, align=16

// metal_tex_alloc(x0=MetalCtx*, x1=MetalTex*, x2=w, x3=h, x4=pixel_fmt, x5=usage) -> x0=0 / -1
metal_tex_alloc:
    frame save x19..x26, x29, x30, locals(pool: u64), align 16
        mov x19, x0                     // ctx
        mov x20, x1                     // MetalTex*
        mov x21, x2                     // w
        mov x22, x3                     // h
        mov x23, x4                     // fmt
        mov x24, x5                     // usage
        ldr x25, [x19, mtl.MetalCtx.procs]

        ldr x9, [x25, mtl.MetalProcs.autorelease_pool_push]
        blr x9 // advise:contract mtl.cb_mtl_0
        str x0, [sp, frame.pool]

        // desc = [MTLTextureDescriptor new]
        adr x0, _gs_cls_tex_desc
        ldr x9, [x25, mtl.MetalProcs.objc_get_class]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x26, x0
        adr x0, _gs_sel_new
        ldr x9, [x25, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x26
        ldr x9, [x25, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_2
        cbz x0, .mta_err
        mov x26, x0                     // desc

        // [desc setPixelFormat:fmt]
        adr x0, _gs_sel_set_pf
        ldr x9, [x25, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x26
        mov x2, x23
        ldr x9, [x25, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3

        // [desc setWidth:w] / [desc setHeight:h]
        adr x0, _gs_sel_set_w
        ldr x9, [x25, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x26
        mov x2, x21
        ldr x9, [x25, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3

        adr x0, _gs_sel_set_h
        ldr x9, [x25, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x26
        mov x2, x22
        ldr x9, [x25, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3

        // [desc setUsage:usage]
        adr x0, _gs_sel_set_usage
        ldr x9, [x25, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x26
        mov x2, x24
        ldr x9, [x25, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3

        // [desc setStorageMode: (fmt == DEPTH32_FLOAT ? PRIVATE : SHARED)]
        adr x0, _gs_sel_set_smode
        ldr x9, [x25, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x26
        mov x2, MTL_STORAGE_SHARED
        cmp x23, MTL_PF_DEPTH32_FLOAT
        b.ne .mta_sm_ok
        mov x2, MTL_STORAGE_PRIVATE
    .mta_sm_ok:
        ldr x9, [x25, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3

        // tex = [device newTextureWithDescriptor:desc]
        adr x0, _gs_sel_new_tex
        ldr x9, [x25, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        ldr x0, [x19, mtl.MetalCtx.device]
        mov x2, x26
        ldr x9, [x25, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3
        cbz x0, .mta_err
        str x0, [x20, MetalTex.mtl_tex]
        str w21, [x20, MetalTex.width]
        str w22, [x20, MetalTex.height]
        str w23, [x20, MetalTex.fmt]

        ldr x0, [sp, frame.pool]
        ldr x9, [x25, mtl.MetalProcs.autorelease_pool_pop]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x0, 0
        b .mta_done
    .mta_err:
        ldr x0, [sp, frame.pool]
        ldr x9, [x25, mtl.MetalProcs.autorelease_pool_pop]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x0, -1
    .mta_done:
    end
    ret

// metal_tex_upload(x0=MetalCtx*, x1=MetalTex*, x2=const void* src, x3=bytes_per_row) -> x0=0 / -1
metal_tex_upload:
    frame save x19..x23, x29, x30, locals(reg: u64[6]), align 16
        mov x19, x0
        mov x20, x1
        mov x21, x2
        mov x22, x3
        ldr x23, [x19, mtl.MetalCtx.procs]

        // MTLRegion { origin=(0,0,0), size=(w,h,1) } (48B passed by pointer on AAPCS64!)
        str xzr, [sp, frame.reg + 0]
        str xzr, [sp, frame.reg + 8]
        str xzr, [sp, frame.reg + 16]
        ldr w9, [x20, MetalTex.width]
        str x9, [sp, frame.reg + 24]
        ldr w9, [x20, MetalTex.height]
        str x9, [sp, frame.reg + 32]
        mov x9, 1
        str x9, [sp, frame.reg + 40]

        // [tex replaceRegion:reg mipmapLevel:0 withBytes:src bytesPerRow:bpr]
        adr x0, _gs_sel_repl_reg
        ldr x9, [x23, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        ldr x0, [x20, MetalTex.mtl_tex]
        add x2, sp, frame.reg
        mov x3, 0
        mov x4, x21
        mov x5, x22
        ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract cb_gfx_6
        mov x0, 0
    end
    ret

// metal_tex_readback(x0=MetalCtx*, x1=MetalTex*, x2=void* dst, x3=bytes_per_row) -> x0=0 / -1
metal_tex_readback:
    frame save x19..x23, x29, x30, locals(reg: u64[6]), align 16
        mov x19, x0
        mov x20, x1
        mov x21, x2
        mov x22, x3
        ldr x23, [x19, mtl.MetalCtx.procs]

        str xzr, [sp, frame.reg + 0]
        str xzr, [sp, frame.reg + 8]
        str xzr, [sp, frame.reg + 16]
        ldr w9, [x20, MetalTex.width]
        str x9, [sp, frame.reg + 24]
        ldr w9, [x20, MetalTex.height]
        str x9, [sp, frame.reg + 32]
        mov x9, 1
        str x9, [sp, frame.reg + 40]

        // [tex getBytes:dst bytesPerRow:bpr fromRegion:reg mipmapLevel:0]
        adr x0, _gs_sel_get_bytes
        ldr x9, [x23, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        ldr x0, [x20, MetalTex.mtl_tex]
        mov x2, x21
        mov x3, x22
        add x4, sp, frame.reg
        mov x5, 0
        ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract cb_gfx_6
        mov x0, 0
    end
    ret

// metal_gfx_pipe_create(x0=MetalCtx*, x1=MetalGfxPipe*, x2=vs_msl, x3=fs_msl, x4=color_fmt, x5=depth_fmt) -> x0=0 / -1
metal_gfx_pipe_create:
    frame save x19..x27, x29, x30, locals(pool: u64, err_ptr: u64, vs_fn: u64, fs_fn: u64, cfmt: u64, dfmt: u64), align 16
        mov x19, x0                     // ctx
        mov x20, x1                     // MetalGfxPipe*
        mov x21, x2                     // vs_msl
        mov x22, x3                     // fs_msl
        str x4, [sp, frame.cfmt]
        str x5, [sp, frame.dfmt]
        ldr x23, [x19, mtl.MetalCtx.procs]

        ldr x9, [x23, mtl.MetalProcs.autorelease_pool_push]
        blr x9 // advise:contract mtl.cb_mtl_0
        str x0, [sp, frame.pool]

        // sel_utf8 = stringWithUTF8String:, ns_fn = @"kyogre_main"
        adr x0, _gs_sel_utf8
        ldr x9, [x23, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x24, x0
        ldr x0, [x19, mtl.MetalCtx.ns_string_cls]
        mov x1, x24
        adr x2, _gs_fn_main
        ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3
        mov x25, x0                     // ns_fn

        // Compile VS library & function
        ldr x0, [x19, mtl.MetalCtx.ns_string_cls]
        mov x1, x24
        mov x2, x21
        ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3
        mov x26, x0
        str xzr, [sp, frame.err_ptr]
        adr x0, _gs_sel_new_lib
        ldr x9, [x23, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        ldr x0, [x19, mtl.MetalCtx.device]
        mov x2, x26
        mov x3, 0
        add x4, sp, frame.err_ptr
        ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_5
        cbz x0, .mgp_err
        str x0, [x20, MetalGfxPipe.vs_lib]
        mov x26, x0
        adr x0, _gs_sel_new_fn
        ldr x9, [x23, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x26
        mov x2, x25
        ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3
        cbz x0, .mgp_err
        str x0, [sp, frame.vs_fn]

        // Compile FS library & function
        ldr x0, [x19, mtl.MetalCtx.ns_string_cls]
        mov x1, x24
        mov x2, x22
        ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3
        mov x26, x0
        str xzr, [sp, frame.err_ptr]
        adr x0, _gs_sel_new_lib
        ldr x9, [x23, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        ldr x0, [x19, mtl.MetalCtx.device]
        mov x2, x26
        mov x3, 0
        add x4, sp, frame.err_ptr
        ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_5
        cbz x0, .mgp_err
        str x0, [x20, MetalGfxPipe.fs_lib]
        mov x26, x0
        adr x0, _gs_sel_new_fn
        ldr x9, [x23, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x26
        mov x2, x25
        ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3
        cbz x0, .mgp_err
        str x0, [sp, frame.fs_fn]

        // rpd = [MTLRenderPipelineDescriptor new]
        adr x0, _gs_cls_rpd
        ldr x9, [x23, mtl.MetalProcs.objc_get_class]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x26, x0
        adr x0, _gs_sel_new
        ldr x9, [x23, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x26
        ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_2
        cbz x0, .mgp_err
        mov x26, x0                     // rpd

        // [rpd setVertexFunction:vs_fn] / [rpd setFragmentFunction:fs_fn]
        adr x0, _gs_sel_set_vfn
        ldr x9, [x23, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x26
        ldr x2, [sp, frame.vs_fn]
        ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3

        adr x0, _gs_sel_set_ffn
        ldr x9, [x23, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x26
        ldr x2, [sp, frame.fs_fn]
        ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3

        // [[rpd colorAttachments] objectAtIndexedSubscript:0] setPixelFormat:(cfmt & 0xffff)
        adr x0, _gs_sel_col_atts
        ldr x9, [x23, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x26
        ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_2
        mov x25, x0                     // colorAttachments array
        adr x0, _gs_sel_idx_sub
        ldr x9, [x23, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x25
        mov x2, 0
        ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3
        mov x27, x0
        adr x0, _gs_sel_set_pf
        ldr x9, [x23, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x27
        ldr x2, [sp, frame.cfmt]
        and x2, x2, 0xffff
        ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3

        // Optional MRT1 colorAttachments[1] if (cfmt >> 16) != 0
        ldr x2, [sp, frame.cfmt]
        lsr x2, x2, 16
        cbz x2, .mgp_no_mrt1
        adr x0, _gs_sel_idx_sub
        ldr x9, [x23, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x25
        mov x2, 1
        ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3
        mov x27, x0
        adr x0, _gs_sel_set_pf
        ldr x9, [x23, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x27
        ldr x2, [sp, frame.cfmt]
        lsr x2, x2, 16
        ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3
    .mgp_no_mrt1:

        // Optional depth attachment pixel format
        ldr x2, [sp, frame.dfmt]
        cbz x2, .mgp_no_dpf
        adr x0, _gs_sel_set_dpf
        ldr x9, [x23, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x26
        ldr x2, [sp, frame.dfmt]
        ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3
    .mgp_no_dpf:

        // pso = [device newRenderPipelineStateWithDescriptor:rpd error:&err_ptr]
        str xzr, [sp, frame.err_ptr]
        adr x0, _gs_sel_new_rpso
        ldr x9, [x23, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        ldr x0, [x19, mtl.MetalCtx.device]
        mov x2, x26
        add x3, sp, frame.err_ptr
        ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_4
        cbz x0, .mgp_err
        str x0, [x20, MetalGfxPipe.pso]

        // dss = depth less + write enabled
        adr x0, _gs_cls_dsd
        ldr x9, [x23, mtl.MetalProcs.objc_get_class]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x26, x0
        adr x0, _gs_sel_new
        ldr x9, [x23, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x26
        ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_2
        mov x26, x0
        adr x0, _gs_sel_set_dcmp
        ldr x9, [x23, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x26
        mov x2, MTL_CMP_LESS
        ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3
        adr x0, _gs_sel_set_dw
        ldr x9, [x23, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x26
        mov x2, 1
        ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3
        adr x0, _gs_sel_new_dss
        ldr x9, [x23, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        ldr x0, [x19, mtl.MetalCtx.device]
        mov x2, x26
        ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3
        str x0, [x20, MetalGfxPipe.dss]

        // Default nearest+repeat sampler for crisp tex0 sampling
        adr x0, _gs_cls_sampd
        ldr x9, [x23, mtl.MetalProcs.objc_get_class]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x26, x0
        adr x0, _gs_sel_new
        ldr x9, [x23, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x26
        ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_2
        mov x26, x0
        adr x0, _gs_sel_set_saddr
        ldr x9, [x23, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x26
        mov x2, MTL_ADDR_REPEAT
        ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3
        adr x0, _gs_sel_set_taddr
        ldr x9, [x23, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x26
        mov x2, MTL_ADDR_REPEAT
        ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3
        adr x0, _gs_sel_new_samp
        ldr x9, [x23, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        ldr x0, [x19, mtl.MetalCtx.device]
        mov x2, x26
        ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3
        str x0, [x20, MetalGfxPipe.samp]

        ldr x0, [sp, frame.pool]
        ldr x9, [x23, mtl.MetalProcs.autorelease_pool_pop]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x0, 0
        b .mgp_done
    .mgp_err:
        ldr x0, [sp, frame.pool]
        ldr x9, [x23, mtl.MetalProcs.autorelease_pool_pop]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x0, -1
    .mgp_done:
    end
    ret

// metal_gfx_draw_mrt2_sync(x0=MetalCtx*, x1=MetalGfxPipe*, x2=const MetalDrawDesc*, x3=MetalTex* color_tex1) -> x0=0 / -1
metal_gfx_draw_mrt2_sync:
    mov x5, x3                          // color_tex1 in x5
    mov x3, 0
    mov x4, 1
    b _mgd_entry

// metal_gfx_draw_sync(x0=MetalCtx*, x1=MetalGfxPipe*, x2=const MetalDrawDesc*) -> x0=0 / -1
metal_gfx_draw_sync:
    mov x3, 0
    mov x4, 1
    // fall through into metal_gfx_draw_instanced_sync

// metal_gfx_draw_instanced_sync(x0=MetalCtx*, x1=MetalGfxPipe*, x2=const MetalDrawDesc*, x3=MetalBuf* vs_buf0, x4=instance_count) -> x0=0 / -1
metal_gfx_draw_instanced_sync:
    mov x5, 0
_mgd_entry:
    frame save x19..x27, x29, x30, locals(pool: u64, stride_tmp: u32, vs_buf0: u64, inst_cnt: u64, col_tex1: u64), align 16
        mov x19, x0                     // ctx
        mov x20, x1                     // pipe
        mov x21, x2                     // MetalDrawDesc*
        str x3, [sp, frame.vs_buf0]
        str x4, [sp, frame.inst_cnt]
        str x5, [sp, frame.col_tex1]
        ldr x22, [x19, mtl.MetalCtx.procs]

        ldr x9, [x22, mtl.MetalProcs.autorelease_pool_push]
        blr x9 // advise:contract mtl.cb_mtl_0
        str x0, [sp, frame.pool]

        // rp = [MTLRenderPassDescriptor renderPassDescriptor]
        adr x0, _gs_cls_rpass
        ldr x9, [x22, mtl.MetalProcs.objc_get_class]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x23, x0
        adr x0, _gs_sel_rpass
        ldr x9, [x22, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x23
        ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_2
        cbz x0, .mgd_err
        mov x23, x0                     // rp

        // ca0 = [[rp colorAttachments] objectAtIndexedSubscript:0]
        adr x0, _gs_sel_col_atts
        ldr x9, [x22, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x23
        ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_2
        mov x24, x0
        adr x0, _gs_sel_idx_sub
        ldr x9, [x22, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x24
        mov x2, 0
        ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3
        mov x24, x0                     // ca0

        // Configure ca0: texture, load=Clear, store=Store, clearColor (HFA d0..d3!)
        adr x0, _gs_sel_set_tex
        ldr x9, [x22, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x24
        ldr x2, [x21, MetalDrawDesc.color_tex]
        ldr x2, [x2, MetalTex.mtl_tex]
        ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3

        adr x0, _gs_sel_set_load
        ldr x9, [x22, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x24
        mov x2, MTL_LOAD_CLEAR
        ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3

        adr x0, _gs_sel_set_store
        ldr x9, [x22, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x24
        mov x2, MTL_STORE_STORE
        ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3

        adr x0, _gs_sel_set_ccol
        ldr x9, [x22, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x24
        ldr d0, [x21, MetalDrawDesc.clear_r]
        ldr d1, [x21, MetalDrawDesc.clear_g]
        ldr d2, [x21, MetalDrawDesc.clear_b]
        ldr d3, [x21, MetalDrawDesc.clear_a]
        ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract cb_gfx_clear_color

        // Optional MRT1 colorAttachment[1] (cleared to 0, stored!)
        ldr x25, [sp, frame.col_tex1]
        cbz x25, .mgd_no_mrt1
        adr x0, _gs_sel_col_atts
        ldr x9, [x22, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x23
        ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_2
        mov x24, x0
        adr x0, _gs_sel_idx_sub
        ldr x9, [x22, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x24
        mov x2, 1
        ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3
        mov x24, x0                     // ca1

        adr x0, _gs_sel_set_tex
        ldr x9, [x22, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x24
        ldr x2, [x25, MetalTex.mtl_tex]
        ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3

        adr x0, _gs_sel_set_load
        ldr x9, [x22, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x24
        mov x2, MTL_LOAD_CLEAR
        ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3

        adr x0, _gs_sel_set_store
        ldr x9, [x22, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x24
        mov x2, MTL_STORE_STORE
        ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3

        adr x0, _gs_sel_set_ccol
        ldr x9, [x22, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x24
        fmov d0, xzr
        fmov d1, xzr
        fmov d2, xzr
        fmov d3, xzr
        ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract cb_gfx_clear_color
    .mgd_no_mrt1:

        // Optional depth attachment
        ldr x25, [x21, MetalDrawDesc.depth_tex]
        cbz x25, .mgd_no_depth
        adr x0, _gs_sel_d_att
        ldr x9, [x22, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x23
        ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_2
        mov x24, x0                     // da

        adr x0, _gs_sel_set_tex
        ldr x9, [x22, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x24
        ldr x2, [x25, MetalTex.mtl_tex]
        ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3

        adr x0, _gs_sel_set_load
        ldr x9, [x22, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x24
        mov x2, MTL_LOAD_CLEAR
        ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3

        adr x0, _gs_sel_set_store
        ldr x9, [x22, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x24
        mov x2, MTL_STORE_DONTCARE
        ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3

        adr x0, _gs_sel_set_cdep
        ldr x9, [x22, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x24
        fmov d0, 1.0
        ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract cb_gfx_clear_depth
    .mgd_no_depth:

        // cb = [queue commandBuffer]
        adr x0, _gs_sel_cmd_buf
        ldr x9, [x22, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        ldr x0, [x19, mtl.MetalCtx.queue]
        ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_2
        cbz x0, .mgd_err
        mov x25, x0                     // cb

        // enc = [cb renderCommandEncoderWithDescriptor:rp]
        adr x0, _gs_sel_renc
        ldr x9, [x22, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x25
        mov x2, x23
        ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3
        cbz x0, .mgd_err
        mov x26, x0                     // enc

        // [enc setRenderPipelineState:pso]
        adr x0, _gs_sel_set_rpso
        ldr x9, [x22, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x26
        ldr x2, [x20, MetalGfxPipe.pso]
        ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3

        // [enc setDepthStencilState:dss] if depth enabled
        ldr x9, [x21, MetalDrawDesc.depth_tex]
        cbz x9, .mgd_no_dss
        adr x0, _gs_sel_set_dss
        ldr x9, [x22, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x26
        ldr x2, [x20, MetalGfxPipe.dss]
        ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_3
    .mgd_no_dss:

        // Bind vertex buffer @ index 5 & stride @ index 6
        adr x0, _gs_sel_set_vbuf
        ldr x9, [x22, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x27, x0
        ldr x2, [x21, MetalDrawDesc.vb]
        cbz x2, .mgd_no_vb
        mov x0, x26
        mov x1, x27
        ldr x2, [x2, mtl.MetalBuf.mtl_buf]
        mov x3, 0
        mov x4, 5
        ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_5
    .mgd_no_vb:

        ldr w9, [x21, MetalDrawDesc.vb_stride_u32]
        str w9, [sp, frame.stride_tmp]
        adr x0, _gs_sel_set_vbytes
        ldr x9, [x22, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x26
        add x2, sp, frame.stride_tmp
        mov x3, 4
        mov x4, 6
        ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_5

        // Optional VS SSBO buffer @ index 0 (GPU-driven instanced data!)
        ldr x2, [sp, frame.vs_buf0]
        cbz x2, .mgd_no_vbuf0
        mov x0, x26
        mov x1, x27
        ldr x2, [x2, mtl.MetalBuf.mtl_buf]
        mov x3, 0
        mov x4, 0
        ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_5
    .mgd_no_vbuf0:

        // Optional VS uniform buffer @ index 4
        ldr x2, [x21, MetalDrawDesc.vs_unif]
        cbz x2, .mgd_no_vu
        mov x0, x26
        mov x1, x27
        ldr x2, [x2, mtl.MetalBuf.mtl_buf]
        mov x3, 0
        mov x4, 4
        ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_5
    .mgd_no_vu:

        // Optional FS uniform buffer @ index 4
        ldr x2, [x21, MetalDrawDesc.fs_unif]
        cbz x2, .mgd_no_fu
        adr x0, _gs_sel_set_fbuf
        ldr x9, [x22, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x26
        ldr x2, [x21, MetalDrawDesc.fs_unif]
        ldr x2, [x2, mtl.MetalBuf.mtl_buf]
        mov x3, 0
        mov x4, 4
        ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_5
    .mgd_no_fu:

        // Optional FS tex0 + samp0 @ index 0
        ldr x2, [x21, MetalDrawDesc.tex0]
        cbz x2, .mgd_no_tex0
        adr x0, _gs_sel_set_ftex
        ldr x9, [x22, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x26
        ldr x2, [x21, MetalDrawDesc.tex0]
        ldr x2, [x2, MetalTex.mtl_tex]
        mov x3, 0
        ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_4

        adr x0, _gs_sel_set_fsamp
        ldr x9, [x22, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x26
        ldr x2, [x20, MetalGfxPipe.samp]
        mov x3, 0
        ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_4
    .mgd_no_tex0:

        // [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:vcount instanceCount:inst_cnt]
        adr x0, _gs_sel_draw_inst
        ldr x9, [x22, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x26
        mov x2, MTL_PRIM_TRIANGLE
        mov x3, 0
        ldr w4, [x21, MetalDrawDesc.vcount]
        ldr x5, [sp, frame.inst_cnt]
        ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract cb_gfx_6

        // [enc endEncoding], [cb commit], [cb waitUntilCompleted]
        adr x0, _gs_sel_end_enc
        ldr x9, [x22, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x26
        ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_2

        adr x0, _gs_sel_commit
        ldr x9, [x22, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x25
        ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_2

        adr x0, _gs_sel_wait
        ldr x9, [x22, mtl.MetalProcs.sel_register_name]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x1, x0
        mov x0, x25
        ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
        blr x9 // advise:contract mtl.cb_mtl_2

        ldr x0, [sp, frame.pool]
        ldr x9, [x22, mtl.MetalProcs.autorelease_pool_pop]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x0, 0
        b .mgd_done
    .mgd_err:
        ldr x0, [sp, frame.pool]
        ldr x9, [x22, mtl.MetalProcs.autorelease_pool_pop]
        blr x9 // advise:contract mtl.cb_mtl_1
        mov x0, -1
    .mgd_done:
    end
    ret

_gs_cls_tex_desc:  byte "MTLTextureDescriptor", 0
_gs_cls_rpd:       byte "MTLRenderPipelineDescriptor", 0
_gs_cls_dsd:       byte "MTLDepthStencilDescriptor", 0
_gs_cls_sampd:     byte "MTLSamplerDescriptor", 0
_gs_cls_rpass:     byte "MTLRenderPassDescriptor", 0
_gs_sel_new:       byte "new", 0
_gs_sel_set_pf:    byte "setPixelFormat:", 0
_gs_sel_set_w:     byte "setWidth:", 0
_gs_sel_set_h:     byte "setHeight:", 0
_gs_sel_set_usage: byte "setUsage:", 0
_gs_sel_set_smode: byte "setStorageMode:", 0
_gs_sel_new_tex:   byte "newTextureWithDescriptor:", 0
_gs_sel_repl_reg:  byte "replaceRegion:mipmapLevel:withBytes:bytesPerRow:", 0
_gs_sel_get_bytes: byte "getBytes:bytesPerRow:fromRegion:mipmapLevel:", 0
_gs_sel_utf8:      byte "stringWithUTF8String:", 0
_gs_sel_new_lib:   byte "newLibraryWithSource:options:error:", 0
_gs_sel_new_fn:    byte "newFunctionWithName:", 0
_gs_sel_set_vfn:   byte "setVertexFunction:", 0
_gs_sel_set_ffn:   byte "setFragmentFunction:", 0
_gs_sel_col_atts:  byte "colorAttachments", 0
_gs_sel_idx_sub:   byte "objectAtIndexedSubscript:", 0
_gs_sel_set_dpf:   byte "setDepthAttachmentPixelFormat:", 0
_gs_sel_new_rpso:  byte "newRenderPipelineStateWithDescriptor:error:", 0
_gs_sel_set_dcmp:  byte "setDepthCompareFunction:", 0
_gs_sel_set_dw:    byte "setDepthWriteEnabled:", 0
_gs_sel_new_dss:   byte "newDepthStencilStateWithDescriptor:", 0
_gs_sel_set_saddr: byte "setSAddressMode:", 0
_gs_sel_set_taddr: byte "setTAddressMode:", 0
_gs_sel_new_samp:  byte "newSamplerStateWithDescriptor:", 0
_gs_sel_rpass:     byte "renderPassDescriptor", 0
_gs_sel_set_tex:   byte "setTexture:", 0
_gs_sel_set_load:  byte "setLoadAction:", 0
_gs_sel_set_store: byte "setStoreAction:", 0
_gs_sel_set_ccol:  byte "setClearColor:", 0
_gs_sel_d_att:     byte "depthAttachment", 0
_gs_sel_set_cdep:  byte "setClearDepth:", 0
_gs_sel_cmd_buf:   byte "commandBuffer", 0
_gs_sel_renc:      byte "renderCommandEncoderWithDescriptor:", 0
_gs_sel_set_rpso:  byte "setRenderPipelineState:", 0
_gs_sel_set_dss:   byte "setDepthStencilState:", 0
_gs_sel_set_vbuf:  byte "setVertexBuffer:offset:atIndex:", 0
_gs_sel_set_vbytes: byte "setVertexBytes:length:atIndex:", 0
_gs_sel_set_fbuf:  byte "setFragmentBuffer:offset:atIndex:", 0
_gs_sel_set_ftex:  byte "setFragmentTexture:atIndex:", 0
_gs_sel_set_fsamp: byte "setFragmentSamplerState:atIndex:", 0
_gs_sel_draw_prim: byte "drawPrimitives:vertexStart:vertexCount:", 0
_gs_sel_draw_inst: byte "drawPrimitives:vertexStart:vertexCount:instanceCount:", 0
_gs_sel_end_enc:   byte "endEncoding", 0
_gs_sel_commit:    byte "commit", 0
_gs_sel_wait:      byte "waitUntilCompleted", 0
_gs_fn_main:       byte "kyogre_main", 0

end
end
