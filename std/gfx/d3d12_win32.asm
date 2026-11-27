// std/gfx/d3d12_win32.asm — Layer 2: Composable Direct3D 12 Runtime & PE32+ Imports (AArch64)
// Dependencies: std/gfx/d3d12.asm, std/gfx/dxgi.asm, std/gfx/d3d12_rt.asm
// Zero USER32/Win32-windowing hard dependencies. Zero hidden mutable globals.
// Emits 0 bytes on import. Caller emits regions explicitly:
//   .text  -> emit d12rt.text, emit d12w.text
//   IAT    -> emit d12w.iat
//   IDT    -> emit d12w.idt
//   .rdata -> emit d12w.rdata

if_arch aarch64

import "dxgi.asm" as dxgi
import "d3d12.asm" as d3d
import "d3d12_rt.asm" as d12rt

// Caller-owned Direct3D 12 device, swapchain, render target, depth & sync context (160 bytes)
struct D3d12Ctx
    factory:      u64
    device:       u64
    queue:        u64
    swapchain:    u64
    rtv_heap:     u64
    dsv_heap:     u64
    rtv_inc:      u64
    rtv0:         u64
    rtv1:         u64
    rtv_base_cpu: u64
    dsv_cpu:      u64
    depth_tex:    u64
    alloc0:       u64
    alloc1:       u64
    cmdlist:      u64
    fence:        u64
    fence_ev:     u64
    fence_val:    u64
    width:        u32
    height:       u32
    _pad0:        u64
end
assert D3d12Ctx.SIZE == 160

region text, align=16

// Internal zero helper (leaf)
align 4
_d12w_zero:
    cbz x1, .zr
.zl:
    strb wzr, [x0], 1
    subs x1, x1, 1
    b.ne .zl
.zr:
    ret

// d3d12_init_core(x0=D3d12Ctx*, x1=hwnd, w2=width, w3=height, x4=fence_event_handle) -> w0=HRESULT
// Creates DXGI Factory4, HW D3D12 Device, Direct CommandQueue, double-buffered Flip-Discard
// SwapChain3, 2 RTVs, D32_FLOAT Depth buffer + DSV, 2 CommandAllocators, CommandList & Fence.
align 4
d3d12_init_core:
    frame save x29, x30, x19..x24, locals(desc: u8[64], sc1: u64) align 16
        mov x19, x0                 // D3d12Ctx*
        mov x20, x1                 // hwnd
        mov w21, w2                 // width
        mov w22, w3                 // height
        mov x23, x4                 // fence_ev

        mov x0, x19
        mov x1, D3d12Ctx.SIZE
        bl _d12w_zero
        str w21, [x19, D3d12Ctx.width]
        str w22, [x19, D3d12Ctx.height]
        str x23, [x19, D3d12Ctx.fence_ev]

        // 1. DXGI Factory4
        addr x0, d12rt.iid_IDXGIFactory4
        add x1, x19, D3d12Ctx.factory
        call [iat_CreateDXGIFactory1] using x8
        tbnz w0, 31, .ic_ret

        // 2. Hardware D3D12 Device (Feature Level 11_0)
        mov x0, 0
        mov x1, d3d.D3D_FEATURE_LEVEL_11_0
        addr x2, d12rt.iid_ID3D12Device
        add x3, x19, D3d12Ctx.device
        call [iat_D3D12CreateDevice] using x8
        tbnz w0, 31, .ic_ret

        // 3. Direct Command Queue
        str xzr, [sp, frame.desc + 0]
        str xzr, [sp, frame.desc + 8]
        ldr x0, [x19, D3d12Ctx.device]
        add x1, sp, frame.desc
        addr x2, d12rt.iid_ID3D12CommandQueue
        add x3, x19, D3d12Ctx.queue
        vcall x0, d3d.ID3D12DEV_CREATE_CMD_QUEUE using x8
        tbnz w0, 31, .ic_ret

        // 4. Double-Buffered Flip-Discard SwapChain3
        add x0, sp, frame.desc
        mov x1, dxgi.DxgiSwapChainDesc1.SIZE
        bl _d12w_zero
        str w21, [sp, frame.desc + dxgi.DxgiSwapChainDesc1.width]
        str w22, [sp, frame.desc + dxgi.DxgiSwapChainDesc1.height]
        mov w9, dxgi.DXGI_FORMAT_R8G8B8A8_UNORM
        str w9,  [sp, frame.desc + dxgi.DxgiSwapChainDesc1.format]
        mov w9, 1
        str w9,  [sp, frame.desc + dxgi.DxgiSwapChainDesc1.sample_count]
        mov w9, dxgi.DXGI_USAGE_RENDER_TARGET_OUTPUT
        str w9,  [sp, frame.desc + dxgi.DxgiSwapChainDesc1.buffer_usage]
        mov w9, 2
        str w9,  [sp, frame.desc + dxgi.DxgiSwapChainDesc1.buffer_count]
        mov w9, dxgi.DXGI_SWAP_EFFECT_FLIP_DISCARD
        str w9,  [sp, frame.desc + dxgi.DxgiSwapChainDesc1.swap_effect]

        str xzr, [sp, frame.sc1]
        ldr x0, [x19, D3d12Ctx.factory]
        ldr x1, [x19, D3d12Ctx.queue]
        mov x2, x20
        add x3, sp, frame.desc
        mov x4, 0
        mov x5, 0
        add x6, sp, frame.sc1
        vcall x0, dxgi.IDXGIFACTORY4_CREATE_SWAPCHAIN_HWND using x8
        tbnz w0, 31, .ic_ret

        ldr x0, [sp, frame.sc1]
        addr x1, d12rt.iid_IDXGISwapChain3
        add x2, x19, D3d12Ctx.swapchain
        vcall x0, dxgi.IUNKNOWN_QUERY_INTERFACE using x8
        tbnz w0, 31, .ic_ret

        // 5. RTV Descriptor Heap + 2 BackBuffer Views
        mov w9, d3d.D3D12_DESCRIPTOR_HEAP_TYPE_RTV
        str w9,  [sp, frame.desc + d3d.D3d12DescriptorHeapDesc.type]
        mov w9, 2
        str w9,  [sp, frame.desc + d3d.D3d12DescriptorHeapDesc.num_descriptors]
        str wzr, [sp, frame.desc + d3d.D3d12DescriptorHeapDesc.flags]
        str wzr, [sp, frame.desc + d3d.D3d12DescriptorHeapDesc.node_mask]
        ldr x0, [x19, D3d12Ctx.device]
        add x1, sp, frame.desc
        addr x2, d12rt.iid_ID3D12DescriptorHeap
        add x3, x19, D3d12Ctx.rtv_heap
        vcall x0, d3d.ID3D12DEV_CREATE_DESC_HEAP using x8
        tbnz w0, 31, .ic_ret

        ldr x0, [x19, D3d12Ctx.device]
        mov x1, d3d.D3D12_DESCRIPTOR_HEAP_TYPE_RTV
        vcall x0, d3d.ID3D12DEV_GET_DESC_INC_SIZE using x8
        str x0, [x19, D3d12Ctx.rtv_inc]

        ldr x0, [x19, D3d12Ctx.rtv_heap]
        bl d12rt.d3d12_get_cpu_handle
        str x0, [x19, D3d12Ctx.rtv_base_cpu]

        ldr x0, [x19, D3d12Ctx.swapchain]
        mov x1, 0
        addr x2, d12rt.iid_ID3D12Resource
        add x3, x19, D3d12Ctx.rtv0
        vcall x0, dxgi.IDXGISWAPCHAIN3_GET_BUFFER using x8
        ldr x0, [x19, D3d12Ctx.device]
        ldr x1, [x19, D3d12Ctx.rtv0]
        mov x2, 0
        ldr x3, [x19, D3d12Ctx.rtv_base_cpu]
        vcall x0, d3d.ID3D12DEV_CREATE_RTV using x8

        ldr x0, [x19, D3d12Ctx.swapchain]
        mov x1, 1
        addr x2, d12rt.iid_ID3D12Resource
        add x3, x19, D3d12Ctx.rtv1
        vcall x0, dxgi.IDXGISWAPCHAIN3_GET_BUFFER using x8
        ldr x0, [x19, D3d12Ctx.device]
        ldr x1, [x19, D3d12Ctx.rtv1]
        mov x2, 0
        ldr x3, [x19, D3d12Ctx.rtv_base_cpu]
        ldr x4, [x19, D3d12Ctx.rtv_inc]
        add x3, x3, x4
        vcall x0, d3d.ID3D12DEV_CREATE_RTV using x8

        // 6. D32_FLOAT Depth Buffer & DSV
        mov w9, d3d.D3D12_DESCRIPTOR_HEAP_TYPE_DSV
        str w9,  [sp, frame.desc + d3d.D3d12DescriptorHeapDesc.type]
        mov w9, 1
        str w9,  [sp, frame.desc + d3d.D3d12DescriptorHeapDesc.num_descriptors]
        str wzr, [sp, frame.desc + d3d.D3d12DescriptorHeapDesc.flags]
        str wzr, [sp, frame.desc + d3d.D3d12DescriptorHeapDesc.node_mask]
        ldr x0, [x19, D3d12Ctx.device]
        add x1, sp, frame.desc
        addr x2, d12rt.iid_ID3D12DescriptorHeap
        add x3, x19, D3d12Ctx.dsv_heap
        vcall x0, d3d.ID3D12DEV_CREATE_DESC_HEAP using x8
        tbnz w0, 31, .ic_ret

        ldr x0, [x19, D3d12Ctx.dsv_heap]
        bl d12rt.d3d12_get_cpu_handle
        str x0, [x19, D3d12Ctx.dsv_cpu]

        ldr x0, [x19, D3d12Ctx.device]
        mov w1, w21
        mov w2, w22
        add x3, x19, D3d12Ctx.depth_tex
        bl d12rt.d3d12_create_depth_tex
        tbnz w0, 31, .ic_ret

        add x0, sp, frame.desc
        mov x1, d3d.D3d12DsvDesc.SIZE
        bl _d12w_zero
        mov w9, dxgi.DXGI_FORMAT_D32_FLOAT
        str w9, [sp, frame.desc + d3d.D3d12DsvDesc.format]
        mov w9, d3d.D3D12_DSV_DIMENSION_TEXTURE2D
        str w9, [sp, frame.desc + d3d.D3d12DsvDesc.view_dim]
        ldr x0, [x19, D3d12Ctx.device]
        ldr x1, [x19, D3d12Ctx.depth_tex]
        add x2, sp, frame.desc
        ldr x3, [x19, D3d12Ctx.dsv_cpu]
        vcall x0, d3d.ID3D12DEV_CREATE_DSV using x8

        // 7. Command Allocators (2), Command List & Fence
        ldr x0, [x19, D3d12Ctx.device]
        mov x1, d3d.D3D12_COMMAND_LIST_TYPE_DIRECT
        addr x2, d12rt.iid_ID3D12CommandAllocator
        add x3, x19, D3d12Ctx.alloc0
        vcall x0, d3d.ID3D12DEV_CREATE_CMD_ALLOC using x8
        tbnz w0, 31, .ic_ret

        ldr x0, [x19, D3d12Ctx.device]
        mov x1, d3d.D3D12_COMMAND_LIST_TYPE_DIRECT
        addr x2, d12rt.iid_ID3D12CommandAllocator
        add x3, x19, D3d12Ctx.alloc1
        vcall x0, d3d.ID3D12DEV_CREATE_CMD_ALLOC using x8
        tbnz w0, 31, .ic_ret

        ldr x0, [x19, D3d12Ctx.device]
        mov x1, 0
        mov x2, d3d.D3D12_COMMAND_LIST_TYPE_DIRECT
        ldr x3, [x19, D3d12Ctx.alloc0]
        mov x4, 0                   // initial PSO = NULL
        addr x5, d12rt.iid_ID3D12GraphicsCommandList
        add x6, x19, D3d12Ctx.cmdlist
        vcall x0, d3d.ID3D12DEV_CREATE_CMD_LIST using x8
        tbnz w0, 31, .ic_ret

        ldr x0, [x19, D3d12Ctx.cmdlist]
        vcall x0, d3d.ID3D12CL_CLOSE using x8

        ldr x0, [x19, D3d12Ctx.device]
        mov x1, 0
        mov x2, 0
        addr x3, d12rt.iid_ID3D12Fence
        add x4, x19, D3d12Ctx.fence
        vcall x0, d3d.ID3D12DEV_CREATE_FENCE using x8
.ic_ret:
    end
    ret

// d3d12_create_root_cbv_sig(x0 = ID3D12Device*, x1 = ID3D12RootSignature** out) -> w0 = HRESULT
align 4
d3d12_create_root_cbv_sig:
    frame save x29, x30, x19..x22, locals(rp: d3d.D3d12RootParameterCbv, _p0: u64, rsd: d3d.D3d12RootSignatureDesc, rs_blob: u64, err_blob: u64) align 16
        mov x19, x0
        mov x20, x1

        add x0, sp, frame.rp
        mov x1, frame.LOCALS
        bl _d12w_zero

        mov w9, d3d.D3D12_ROOT_PARAMETER_TYPE_CBV
        str w9, [sp, frame.rp + d3d.D3d12RootParameterCbv.param_type]
        mov w9, 1
        str w9, [sp, frame.rsd + d3d.D3d12RootSignatureDesc.num_params]
        add x9, sp, frame.rp
        str x9, [sp, frame.rsd + d3d.D3d12RootSignatureDesc.params_ptr]
        mov w9, d3d.D3D12_ROOT_SIGNATURE_FLAG_ALLOW_IA
        str w9, [sp, frame.rsd + d3d.D3d12RootSignatureDesc.flags]

        add x0, sp, frame.rsd
        mov x1, d3d.D3D_ROOT_SIGNATURE_VERSION_1_0
        add x2, sp, frame.rs_blob
        add x3, sp, frame.err_blob
        call [iat_D3D12SerializeRootSignature] using x8
        tbnz w0, 31, .rs_ret

        ldr x0, [sp, frame.rs_blob]
        vcall x0, d3d.ID3DBLOB_GET_BUF_PTR using x8
        mov x21, x0
        ldr x0, [sp, frame.rs_blob]
        vcall x0, d3d.ID3DBLOB_GET_BUF_SIZE using x8
        mov x22, x0

        mov x0, x19
        mov x1, 0
        mov x2, x21
        mov x3, x22
        addr x4, d12rt.iid_ID3D12RootSignature
        mov x5, x20
        vcall x0, d3d.ID3D12DEV_CREATE_ROOT_SIG using x8
.rs_ret:
    end
    ret

// d3d12_compile_hlsl(x0=src, x1=len, x2=entry_cstr, x3=target_cstr, x4=ID3DBlob** out) -> w0=HRESULT
align 4
d3d12_compile_hlsl:
    frame save x29, x30, outargs 24, locals(err_blob: u64) align 16
        str xzr, [sp, 0]            // Flags2 = 0
        str x4,  [sp, 8]            // ppCode
        add x9, sp, frame.err_blob
        str xzr, [x9]
        str x9,  [sp, 16]           // ppErrorMsgs
        mov x5, x2                  // entry
        mov x6, x3                  // target
        mov x2, 0
        mov x3, 0
        mov x4, 0
        mov x7, 0                   // Flags1 = 0
        call [iat_D3DCompile] using x8
    end
    ret

// d3d12_create_pnc_pso(x0=device, x1=root_sig, x2=vs_blob, x3=ps_blob, x4=ID3D12PipelineState** out) -> w0=HRESULT
// Creates Graphics PSO for VertexPNC (POSITION/NORMAL/COLOR f32x3), CCW front face, D32 depth.
align 4
d3d12_create_pnc_pso:
    frame save x29, x30, x19..x24, locals(il: d3d.D3d12InputElementDesc[3], pso: u8[d3d.PSO_DESC_SIZE]) align 16
        mov x19, x0                 // device
        mov x20, x1                 // root_sig
        mov x21, x2                 // vs_blob
        mov x22, x3                 // ps_blob
        mov x23, x4                 // out_pso

        add x0, sp, frame.il
        mov x1, frame.LOCALS
        bl _d12w_zero

        add x24, sp, frame.pso
        // [0] POSITION @ 0
        addr x9, s_d12_pos
        str x9, [sp, frame.il + 0 + d3d.D3d12InputElementDesc.semantic_name]
        mov w9, dxgi.DXGI_FORMAT_R32G32B32_FLOAT
        str w9, [sp, frame.il + 0 + d3d.D3d12InputElementDesc.format]
        // [1] NORMAL @ 12
        addr x9, s_d12_nrm
        str x9, [sp, frame.il + 32 + d3d.D3d12InputElementDesc.semantic_name]
        mov w9, dxgi.DXGI_FORMAT_R32G32B32_FLOAT
        str w9, [sp, frame.il + 32 + d3d.D3d12InputElementDesc.format]
        mov w9, 12
        str w9, [sp, frame.il + 32 + d3d.D3d12InputElementDesc.byte_offset]
        // [2] COLOR @ 24
        addr x9, s_d12_col
        str x9, [sp, frame.il + 64 + d3d.D3d12InputElementDesc.semantic_name]
        mov w9, dxgi.DXGI_FORMAT_R32G32B32_FLOAT
        str w9, [sp, frame.il + 64 + d3d.D3d12InputElementDesc.format]
        mov w9, 24
        str w9, [sp, frame.il + 64 + d3d.D3d12InputElementDesc.byte_offset]

        str x20, [x24, d3d.PSO_OFF_ROOT_SIG]

        mov x0, x21
        vcall x0, d3d.ID3DBLOB_GET_BUF_PTR using x8
        str x0, [x24, d3d.PSO_OFF_VS_PTR]
        mov x0, x21
        vcall x0, d3d.ID3DBLOB_GET_BUF_SIZE using x8
        str x0, [x24, d3d.PSO_OFF_VS_LEN]

        mov x0, x22
        vcall x0, d3d.ID3DBLOB_GET_BUF_PTR using x8
        str x0, [x24, d3d.PSO_OFF_PS_PTR]
        mov x0, x22
        vcall x0, d3d.ID3DBLOB_GET_BUF_SIZE using x8
        str x0, [x24, d3d.PSO_OFF_PS_LEN]

        mov w9, d3d.D3D12_COLOR_WRITE_ENABLE_ALL
        strb w9, [x24, d3d.PSO_OFF_BLEND_RT0_WM]
        mov w9, -1
        str w9,  [x24, d3d.PSO_OFF_SAMPLE_MASK]
        mov w9, d3d.D3D12_FILL_MODE_SOLID
        str w9,  [x24, d3d.PSO_OFF_RAST_FILL]
        mov w9, d3d.D3D12_CULL_MODE_BACK
        str w9,  [x24, d3d.PSO_OFF_RAST_CULL]
        mov w9, 1
        str w9,  [x24, d3d.PSO_OFF_RAST_CCW]
        str w9,  [x24, d3d.PSO_OFF_RAST_DCLIP]
        str w9,  [x24, d3d.PSO_OFF_DS_ENABLE]
        str w9,  [x24, d3d.PSO_OFF_DS_WMASK]
        mov w9, d3d.D3D12_COMPARISON_FUNC_LESS
        str w9,  [x24, d3d.PSO_OFF_DS_FUNC]
        add x9, sp, frame.il
        str x9,  [x24, d3d.PSO_OFF_IL_PTR]
        mov w9, 3
        str w9,  [x24, d3d.PSO_OFF_IL_NUM]
        mov w9, d3d.D3D12_PRIMITIVE_TOPOLOGY_TYPE_TRIANGLE
        str w9,  [x24, d3d.PSO_OFF_TOPO_TYPE]
        mov w9, 1
        str w9,  [x24, d3d.PSO_OFF_NUM_RTV]
        mov w9, dxgi.DXGI_FORMAT_R8G8B8A8_UNORM
        str w9,  [x24, d3d.PSO_OFF_RTV0_FMT]
        mov w9, dxgi.DXGI_FORMAT_D32_FLOAT
        str w9,  [x24, d3d.PSO_OFF_DSV_FMT]
        mov w9, 1
        str w9,  [x24, d3d.PSO_OFF_SAMPLE_CNT]

        mov x0, x19
        mov x1, x24
        addr x2, d12rt.iid_ID3D12PipelineState
        mov x3, x23
        vcall x0, d3d.ID3D12DEV_CREATE_GFX_PSO using x8
    end
    ret

// d3d12_upload_buf_map(x0=device, x1=size_bytes, x2=ID3D12Resource** out_res, x3=void** out_ptr) -> w0=HRESULT
align 4
d3d12_upload_buf_map:
    frame save x29, x30, x19, x20, locals(rng: u64[2]) align 16
        mov x19, x2
        mov x20, x3
        mov x4, x2
        mov x2, d3d.D3D12_HEAP_TYPE_UPLOAD
        mov x3, d3d.D3D12_RESOURCE_STATE_GENERIC_READ
        bl d12rt.d3d12_create_buffer
        tbnz w0, 31, .ubm_ret
        stp xzr, xzr, [sp, frame.rng]
        ldr x0, [x19]
        mov x1, 0
        add x2, sp, frame.rng
        mov x3, x20
        vcall x0, d3d.ID3D12RES_MAP using x8
.ubm_ret:
    end
    ret

// d3d12_res_map(x0=res, x1=void** out_ptr) -> w0=HRESULT (maps full resource for CPU read)
align 4
d3d12_res_map:
    mov x3, x1
    mov x1, 0
    mov x2, 0
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12RES_MAP]
    br x8

// d3d12_res_unmap(x0=res)
align 4
d3d12_res_unmap:
    frame save x29, x30, locals(rng: u64[2]) align 16
        stp xzr, xzr, [sp, frame.rng]
        mov x1, 0
        add x2, sp, frame.rng
        vcall x0, d3d.ID3D12RES_UNMAP using x8
    end
    ret

// d3d12_begin_frame(x0=D3d12Ctx*, x1=pso, x2=root_sig, x3=clear_rgba_f32x4) -> x0=back_idx (0 or 1)
// Resets allocator & cmdlist, transitions backbuffer PRESENT->RT, sets viewport/scissor/RTV+DSV & clears.
align 4
d3d12_begin_frame:
    frame save x29, x30, x19..x24, locals(vp: d3d.D3d12Viewport, sc: u32[4], rtv_h: u64, dsv_h: u64) align 16
        mov x19, x0                 // D3d12Ctx*
        mov x21, x1                 // pso
        mov x22, x2                 // root_sig
        mov x24, x3                 // clear_rgba

        ldr x0, [x19, D3d12Ctx.swapchain]
        vcall x0, dxgi.IDXGISWAPCHAIN3_GET_CUR_BACKBUF_IDX using x8
        mov x20, x0                 // back_idx

        ldr x9,  [x19, D3d12Ctx.alloc0]
        ldr x10, [x19, D3d12Ctx.alloc1]
        cbz x20, .bf_a
        mov x9, x10
.bf_a:
        mov x0, x9
        vcall x0, d3d.ID3D12CA_RESET using x8

        ldr x23, [x19, D3d12Ctx.cmdlist]
        ldr x1,  [x19, D3d12Ctx.alloc0]
        ldr x10, [x19, D3d12Ctx.alloc1]
        cbz x20, .bf_a2
        mov x1, x10
.bf_a2:
        mov x0, x23
        mov x2, x21
        vcall x0, d3d.ID3D12CL_RESET using x8

        ldr x1,  [x19, D3d12Ctx.rtv0]
        ldr x10, [x19, D3d12Ctx.rtv1]
        cbz x20, .bf_rt
        mov x1, x10
.bf_rt:
        mov x0, x23
        mov x2, d3d.D3D12_RESOURCE_STATE_PRESENT
        mov x3, d3d.D3D12_RESOURCE_STATE_RENDER_TARGET
        bl d12rt.d3d12_transition

        mov x0, x23
        mov x1, x22
        vcall x0, d3d.ID3D12CL_SET_GFX_ROOT_SIG using x8

        ldr w9,  [x19, D3d12Ctx.width]
        ldr w10, [x19, D3d12Ctx.height]
        ucvtf s0, w9
        ucvtf s1, w10
        fmov s2, #1.0
        str wzr, [sp, frame.vp + d3d.D3d12Viewport.top_left_x]
        str wzr, [sp, frame.vp + d3d.D3d12Viewport.top_left_y]
        str s0,  [sp, frame.vp + d3d.D3d12Viewport.width]
        str s1,  [sp, frame.vp + d3d.D3d12Viewport.height]
        str wzr, [sp, frame.vp + d3d.D3d12Viewport.min_depth]
        str s2,  [sp, frame.vp + d3d.D3d12Viewport.max_depth]
        mov x0, x23
        mov x1, 1
        add x2, sp, frame.vp
        vcall x0, d3d.ID3D12CL_RS_SET_VIEWPORTS using x8

        str wzr, [sp, frame.sc + 0]
        str wzr, [sp, frame.sc + 4]
        ldr w9,  [x19, D3d12Ctx.width]
        ldr w10, [x19, D3d12Ctx.height]
        str w9,  [sp, frame.sc + 8]
        str w10, [sp, frame.sc + 12]
        mov x0, x23
        mov x1, 1
        add x2, sp, frame.sc
        vcall x0, d3d.ID3D12CL_RS_SET_SCISSORS using x8

        ldr x1, [x19, D3d12Ctx.rtv_base_cpu]
        ldr x2, [x19, D3d12Ctx.rtv_inc]
        madd x1, x20, x2, x1
        str x1, [sp, frame.rtv_h]
        ldr x2, [x19, D3d12Ctx.dsv_cpu]
        str x2, [sp, frame.dsv_h]

        mov x0, x23
        mov x1, 1
        add x2, sp, frame.rtv_h
        mov x3, 0
        add x4, sp, frame.dsv_h
        vcall x0, d3d.ID3D12CL_OM_SET_RT using x8

        mov x0, x23
        ldr x1, [sp, frame.rtv_h]
        mov x2, x24
        mov x3, 0
        mov x4, 0
        vcall x0, d3d.ID3D12CL_CLEAR_RTV using x8

        mov x0, x23
        ldr x1, [sp, frame.dsv_h]
        mov x2, d3d.D3D12_CLEAR_FLAG_DEPTH
        fmov s0, #1.0
        mov x3, 0
        mov x4, 0
        mov x5, 0
        vcall x0, d3d.ID3D12CL_CLEAR_DSV using x8

        mov x0, x20
    end
    ret

// d3d12_cmd_draw_pnc(x0=cmdlist, x1=cb_res, x2=vb_res, w3=num_verts, x4=ib_res, w5=num_indices)
align 4
d3d12_cmd_draw_pnc:
    frame save x29, x30, x19..x24, locals(view: u8[24]) align 16
        mov x19, x0                 // cmdlist
        mov x20, x2                 // vb_res
        mov w21, w3                 // num_verts
        mov x22, x4                 // ib_res
        mov w23, w5                 // num_indices

        // Root CBV slot 0
        mov x0, x1
        vcall x0, d3d.ID3D12RES_GET_GPU_ADDR using x8
        mov x2, x0
        mov x0, x19
        mov x1, 0
        vcall x0, d3d.ID3D12CL_SET_GFX_ROOT_CBV using x8

        mov x0, x19
        mov x1, d3d.D3D_PRIMITIVE_TOPOLOGY_TRIANGLELIST
        vcall x0, d3d.ID3D12CL_IA_SET_TOPO using x8

        // VertexBufferView (stride 36 = VertexPNC.SIZE)
        mov x0, x20
        vcall x0, d3d.ID3D12RES_GET_GPU_ADDR using x8
        str x0, [sp, frame.view + d3d.D3d12VertexBufferView.gpu_addr]
        mov w9, 36
        mul w10, w21, w9
        str w10,[sp, frame.view + d3d.D3d12VertexBufferView.size_in_bytes]
        str w9, [sp, frame.view + d3d.D3d12VertexBufferView.stride_in_bytes]
        mov x0, x19
        mov x1, 0
        mov x2, 1
        add x3, sp, frame.view
        vcall x0, d3d.ID3D12CL_IA_SET_VB using x8

        // IndexBufferView (R16_UINT)
        mov x0, x22
        vcall x0, d3d.ID3D12RES_GET_GPU_ADDR using x8
        str x0, [sp, frame.view + d3d.D3d12IndexBufferView.gpu_addr]
        lsl w10, w23, 1
        str w10,[sp, frame.view + d3d.D3d12IndexBufferView.size_in_bytes]
        mov w9, dxgi.DXGI_FORMAT_R16_UINT
        str w9, [sp, frame.view + d3d.D3d12IndexBufferView.format]
        mov x0, x19
        add x1, sp, frame.view
        vcall x0, d3d.ID3D12CL_IA_SET_IB using x8

        mov x0, x19
        mov w1, w23
        mov x2, 1
        mov x3, 0
        mov x4, 0
        mov x5, 0
        vcall x0, d3d.ID3D12CL_DRAW_INDEXED using x8
    end
    ret

// d3d12_end_frame(x0=D3d12Ctx*, x1=back_idx, x2=rb_res_or_0, w3=row_pitch, x4=wait_event_fn)
// Optionally copies backbuffer -> rb_res, transitions to PRESENT, executes, presents & fence-syncs.
align 4
d3d12_end_frame:
    frame save x29, x30, x19..x24, locals(dst_loc: u8[64], src_loc: u8[48]) align 16
        mov x19, x0                 // D3d12Ctx*
        mov x20, x2                 // rb_res_or_0
        mov w21, w3                 // row_pitch
        mov x24, x4                 // wait_event_fn

        ldr x22, [x19, D3d12Ctx.rtv0]
        ldr x9,  [x19, D3d12Ctx.rtv1]
        cbz x1, .ef_rt
        mov x22, x9
.ef_rt:
        ldr x23, [x19, D3d12Ctx.cmdlist]

        cbz x20, .ef_to_pres

        mov x0, x23
        mov x1, x22
        mov x2, d3d.D3D12_RESOURCE_STATE_RENDER_TARGET
        mov x3, d3d.D3D12_RESOURCE_STATE_COPY_SOURCE
        bl d12rt.d3d12_transition

        add x0, sp, frame.dst_loc
        mov x1, frame.LOCALS
        bl _d12w_zero

        str x20, [sp, frame.dst_loc + d3d.D3d12TexCopyLoc.resource]
        mov w9, d3d.D3D12_TEXTURE_COPY_TYPE_PLACED_FOOTPRINT
        str w9,  [sp, frame.dst_loc + d3d.D3d12TexCopyLoc.type]
        mov w9, dxgi.DXGI_FORMAT_R8G8B8A8_UNORM
        str w9,  [sp, frame.dst_loc + d3d.D3d12TexCopyLoc.format]
        ldr w9,  [x19, D3d12Ctx.width]
        str w9,  [sp, frame.dst_loc + d3d.D3d12TexCopyLoc.width]
        ldr w9,  [x19, D3d12Ctx.height]
        str w9,  [sp, frame.dst_loc + d3d.D3d12TexCopyLoc.height]
        mov w9, 1
        str w9,  [sp, frame.dst_loc + d3d.D3d12TexCopyLoc.depth]
        str w21, [sp, frame.dst_loc + d3d.D3d12TexCopyLoc.row_pitch]

        str x22, [sp, frame.src_loc + d3d.D3d12TexCopyLoc.resource]

        mov x0, x23
        add x1, sp, frame.dst_loc
        mov x2, 0
        mov x3, 0
        mov x4, 0
        add x5, sp, frame.src_loc
        mov x6, 0
        vcall x0, d3d.ID3D12CL_COPY_TEX_REGION using x8

        mov x0, x23
        mov x1, x22
        mov x2, d3d.D3D12_RESOURCE_STATE_COPY_SOURCE
        mov x3, d3d.D3D12_RESOURCE_STATE_PRESENT
        bl d12rt.d3d12_transition
        b .ef_close

.ef_to_pres:
        mov x0, x23
        mov x1, x22
        mov x2, d3d.D3D12_RESOURCE_STATE_RENDER_TARGET
        mov x3, d3d.D3D12_RESOURCE_STATE_PRESENT
        bl d12rt.d3d12_transition

.ef_close:
        mov x0, x23
        vcall x0, d3d.ID3D12CL_CLOSE using x8

        str x23, [sp, frame.dst_loc]
        ldr x0, [x19, D3d12Ctx.queue]
        mov x1, 1
        add x2, sp, frame.dst_loc
        vcall x0, d3d.ID3D12CQ_EXEC_CMD_LISTS using x8

        ldr x0, [x19, D3d12Ctx.swapchain]
        cmp x20, 0
        cset x1, eq                 // vsync=1 in live mode, 0 in readback mode
        mov x2, 0
        vcall x0, dxgi.IDXGISWAPCHAIN3_PRESENT using x8

        ldr x2, [x19, D3d12Ctx.fence_val]
        add x2, x2, 1
        str x2, [x19, D3d12Ctx.fence_val]
        ldr x0, [x19, D3d12Ctx.queue]
        ldr x1, [x19, D3d12Ctx.fence]
        ldr x3, [x19, D3d12Ctx.fence_ev]
        mov x4, x24
        bl d12rt.d3d12_fence_sync
    end
    ret

end

// ---- Composable PE32+ Import Regions for d3d12.dll, dxgi.dll & d3dcompiler_47.dll ----
region iat, align=8
iat_d3d12_start:
iat_D3D12CreateDevice:           qword hn_D3D12CreateDevice
iat_D3D12SerializeRootSignature: qword hn_D3D12SerializeRootSignature
                                 qword 0
iat_dxgi_start:
iat_CreateDXGIFactory1:          qword hn_CreateDXGIFactory1
                                 qword 0
iat_d3dc_start:
iat_D3DCompile:                  qword hn_D3DCompile
                                 qword 0
end

region idt, align=4
    dword ilt_d3d12, 0, 0, dll_d3d12, iat_d3d12_start
    dword ilt_dxgi,  0, 0, dll_dxgi,  iat_dxgi_start
    dword ilt_d3dc,  0, 0, dll_d3dc,  iat_d3dc_start
end

region rdata, align=8
ilt_d3d12: qword hn_D3D12CreateDevice, hn_D3D12SerializeRootSignature, 0
ilt_dxgi:  qword hn_CreateDXGIFactory1, 0
ilt_d3dc:  qword hn_D3DCompile, 0

dll_d3d12: cstr "d3d12.dll"
dll_dxgi:  cstr "dxgi.dll"
dll_d3dc:  cstr "d3dcompiler_47.dll"

s_d12_pos: cstr "POSITION"
s_d12_nrm: cstr "NORMAL"
s_d12_col: cstr "COLOR"

align 2
hn_D3D12CreateDevice:           word 0
    cstr "D3D12CreateDevice"
align 2
hn_D3D12SerializeRootSignature: word 0
    cstr "D3D12SerializeRootSignature"
align 2
hn_CreateDXGIFactory1:          word 0
    cstr "CreateDXGIFactory1"
align 2
hn_D3DCompile:                  word 0
    cstr "D3DCompile"
end

end
