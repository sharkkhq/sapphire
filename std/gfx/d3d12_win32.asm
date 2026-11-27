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
    stp x29, x30, [sp, -192]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x29, sp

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
    adrp x0, d12rt.iid_IDXGIFactory4
    add x0, x0, d12rt.iid_IDXGIFactory4 & 0xFFF
    add x1, x19, D3d12Ctx.factory
    adrp x8, iat_CreateDXGIFactory1
    add x8, x8, iat_CreateDXGIFactory1 & 0xFFF
    ldr x8, [x8]
    blr x8
    tbnz w0, 31, .ic_ret

    // 2. Hardware D3D12 Device (Feature Level 11_0)
    mov x0, 0
    mov x1, d3d.D3D_FEATURE_LEVEL_11_0
    adrp x2, d12rt.iid_ID3D12Device
    add x2, x2, d12rt.iid_ID3D12Device & 0xFFF
    add x3, x19, D3d12Ctx.device
    adrp x8, iat_D3D12CreateDevice
    add x8, x8, iat_D3D12CreateDevice & 0xFFF
    ldr x8, [x8]
    blr x8
    tbnz w0, 31, .ic_ret

    // 3. Direct Command Queue
    str xzr, [sp, 64]
    str xzr, [sp, 72]
    ldr x0, [x19, D3d12Ctx.device]
    add x1, sp, 64
    adrp x2, d12rt.iid_ID3D12CommandQueue
    add x2, x2, d12rt.iid_ID3D12CommandQueue & 0xFFF
    add x3, x19, D3d12Ctx.queue
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12DEV_CREATE_CMD_QUEUE]
    blr x8
    tbnz w0, 31, .ic_ret

    // 4. Double-Buffered Flip-Discard SwapChain3
    add x0, sp, 64
    mov x1, dxgi.DxgiSwapChainDesc1.SIZE
    bl _d12w_zero
    str w21, [sp, 64 + dxgi.DxgiSwapChainDesc1.width]
    str w22, [sp, 64 + dxgi.DxgiSwapChainDesc1.height]
    mov w9, dxgi.DXGI_FORMAT_R8G8B8A8_UNORM
    str w9,  [sp, 64 + dxgi.DxgiSwapChainDesc1.format]
    mov w9, 1
    str w9,  [sp, 64 + dxgi.DxgiSwapChainDesc1.sample_count]
    mov w9, dxgi.DXGI_USAGE_RENDER_TARGET_OUTPUT
    str w9,  [sp, 64 + dxgi.DxgiSwapChainDesc1.buffer_usage]
    mov w9, 2
    str w9,  [sp, 64 + dxgi.DxgiSwapChainDesc1.buffer_count]
    mov w9, dxgi.DXGI_SWAP_EFFECT_FLIP_DISCARD
    str w9,  [sp, 64 + dxgi.DxgiSwapChainDesc1.swap_effect]

    str xzr, [sp, 128]
    ldr x0, [x19, D3d12Ctx.factory]
    ldr x1, [x19, D3d12Ctx.queue]
    mov x2, x20
    add x3, sp, 64
    mov x4, 0
    mov x5, 0
    add x6, sp, 128
    ldr x8, [x0]
    ldr x8, [x8, dxgi.IDXGIFACTORY4_CREATE_SWAPCHAIN_HWND]
    blr x8
    tbnz w0, 31, .ic_ret

    ldr x0, [sp, 128]
    adrp x1, d12rt.iid_IDXGISwapChain3
    add x1, x1, d12rt.iid_IDXGISwapChain3 & 0xFFF
    add x2, x19, D3d12Ctx.swapchain
    ldr x8, [x0]
    ldr x8, [x8, dxgi.IUNKNOWN_QUERY_INTERFACE]
    blr x8
    tbnz w0, 31, .ic_ret

    // 5. RTV Descriptor Heap + 2 BackBuffer Views
    mov w9, d3d.D3D12_DESCRIPTOR_HEAP_TYPE_RTV
    str w9,  [sp, 64 + d3d.D3d12DescriptorHeapDesc.type]
    mov w9, 2
    str w9,  [sp, 64 + d3d.D3d12DescriptorHeapDesc.num_descriptors]
    str wzr, [sp, 64 + d3d.D3d12DescriptorHeapDesc.flags]
    str wzr, [sp, 64 + d3d.D3d12DescriptorHeapDesc.node_mask]
    ldr x0, [x19, D3d12Ctx.device]
    add x1, sp, 64
    adrp x2, d12rt.iid_ID3D12DescriptorHeap
    add x2, x2, d12rt.iid_ID3D12DescriptorHeap & 0xFFF
    add x3, x19, D3d12Ctx.rtv_heap
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12DEV_CREATE_DESC_HEAP]
    blr x8
    tbnz w0, 31, .ic_ret

    ldr x0, [x19, D3d12Ctx.device]
    mov x1, d3d.D3D12_DESCRIPTOR_HEAP_TYPE_RTV
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12DEV_GET_DESC_INC_SIZE]
    blr x8
    str x0, [x19, D3d12Ctx.rtv_inc]

    ldr x0, [x19, D3d12Ctx.rtv_heap]
    bl d12rt.d3d12_get_cpu_handle
    str x0, [x19, D3d12Ctx.rtv_base_cpu]

    ldr x0, [x19, D3d12Ctx.swapchain]
    mov x1, 0
    adrp x2, d12rt.iid_ID3D12Resource
    add x2, x2, d12rt.iid_ID3D12Resource & 0xFFF
    add x3, x19, D3d12Ctx.rtv0
    ldr x8, [x0]
    ldr x8, [x8, dxgi.IDXGISWAPCHAIN3_GET_BUFFER]
    blr x8
    ldr x0, [x19, D3d12Ctx.device]
    ldr x1, [x19, D3d12Ctx.rtv0]
    mov x2, 0
    ldr x3, [x19, D3d12Ctx.rtv_base_cpu]
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12DEV_CREATE_RTV]
    blr x8

    ldr x0, [x19, D3d12Ctx.swapchain]
    mov x1, 1
    adrp x2, d12rt.iid_ID3D12Resource
    add x2, x2, d12rt.iid_ID3D12Resource & 0xFFF
    add x3, x19, D3d12Ctx.rtv1
    ldr x8, [x0]
    ldr x8, [x8, dxgi.IDXGISWAPCHAIN3_GET_BUFFER]
    blr x8
    ldr x0, [x19, D3d12Ctx.device]
    ldr x1, [x19, D3d12Ctx.rtv1]
    mov x2, 0
    ldr x3, [x19, D3d12Ctx.rtv_base_cpu]
    ldr x4, [x19, D3d12Ctx.rtv_inc]
    add x3, x3, x4
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12DEV_CREATE_RTV]
    blr x8

    // 6. D32_FLOAT Depth Buffer & DSV
    mov w9, d3d.D3D12_DESCRIPTOR_HEAP_TYPE_DSV
    str w9,  [sp, 64 + d3d.D3d12DescriptorHeapDesc.type]
    mov w9, 1
    str w9,  [sp, 64 + d3d.D3d12DescriptorHeapDesc.num_descriptors]
    str wzr, [sp, 64 + d3d.D3d12DescriptorHeapDesc.flags]
    str wzr, [sp, 64 + d3d.D3d12DescriptorHeapDesc.node_mask]
    ldr x0, [x19, D3d12Ctx.device]
    add x1, sp, 64
    adrp x2, d12rt.iid_ID3D12DescriptorHeap
    add x2, x2, d12rt.iid_ID3D12DescriptorHeap & 0xFFF
    add x3, x19, D3d12Ctx.dsv_heap
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12DEV_CREATE_DESC_HEAP]
    blr x8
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

    add x0, sp, 64
    mov x1, d3d.D3d12DsvDesc.SIZE
    bl _d12w_zero
    mov w9, dxgi.DXGI_FORMAT_D32_FLOAT
    str w9, [sp, 64 + d3d.D3d12DsvDesc.format]
    mov w9, d3d.D3D12_DSV_DIMENSION_TEXTURE2D
    str w9, [sp, 64 + d3d.D3d12DsvDesc.view_dim]
    ldr x0, [x19, D3d12Ctx.device]
    ldr x1, [x19, D3d12Ctx.depth_tex]
    add x2, sp, 64
    ldr x3, [x19, D3d12Ctx.dsv_cpu]
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12DEV_CREATE_DSV]
    blr x8

    // 7. Command Allocators (2), Command List & Fence
    ldr x0, [x19, D3d12Ctx.device]
    mov x1, d3d.D3D12_COMMAND_LIST_TYPE_DIRECT
    adrp x2, d12rt.iid_ID3D12CommandAllocator
    add x2, x2, d12rt.iid_ID3D12CommandAllocator & 0xFFF
    add x3, x19, D3d12Ctx.alloc0
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12DEV_CREATE_CMD_ALLOC]
    blr x8
    tbnz w0, 31, .ic_ret

    ldr x0, [x19, D3d12Ctx.device]
    mov x1, d3d.D3D12_COMMAND_LIST_TYPE_DIRECT
    adrp x2, d12rt.iid_ID3D12CommandAllocator
    add x2, x2, d12rt.iid_ID3D12CommandAllocator & 0xFFF
    add x3, x19, D3d12Ctx.alloc1
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12DEV_CREATE_CMD_ALLOC]
    blr x8
    tbnz w0, 31, .ic_ret

    ldr x0, [x19, D3d12Ctx.device]
    mov x1, 0
    mov x2, d3d.D3D12_COMMAND_LIST_TYPE_DIRECT
    ldr x3, [x19, D3d12Ctx.alloc0]
    mov x4, 0                   // initial PSO = NULL
    adrp x5, d12rt.iid_ID3D12GraphicsCommandList
    add x5, x5, d12rt.iid_ID3D12GraphicsCommandList & 0xFFF
    add x6, x19, D3d12Ctx.cmdlist
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12DEV_CREATE_CMD_LIST]
    blr x8
    tbnz w0, 31, .ic_ret

    ldr x0, [x19, D3d12Ctx.cmdlist]
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12CL_CLOSE]
    blr x8

    ldr x0, [x19, D3d12Ctx.device]
    mov x1, 0
    mov x2, 0
    adrp x3, d12rt.iid_ID3D12Fence
    add x3, x3, d12rt.iid_ID3D12Fence & 0xFFF
    add x4, x19, D3d12Ctx.fence
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12DEV_CREATE_FENCE]
    blr x8

.ic_ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 192
    ret

// d3d12_create_root_cbv_sig(x0 = ID3D12Device*, x1 = ID3D12RootSignature** out) -> w0 = HRESULT
align 4
d3d12_create_root_cbv_sig:
    stp x29, x30, [sp, -144]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    mov x20, x1

    add x0, sp, 48
    mov x1, d3d.D3d12RootParameterCbv.SIZE + d3d.D3d12RootSignatureDesc.SIZE + 16
    bl _d12w_zero

    mov w9, d3d.D3D12_ROOT_PARAMETER_TYPE_CBV
    str w9, [sp, 48 + d3d.D3d12RootParameterCbv.param_type]
    mov w9, 1
    str w9, [sp, 80 + d3d.D3d12RootSignatureDesc.num_params]
    add x9, sp, 48
    str x9, [sp, 80 + d3d.D3d12RootSignatureDesc.params_ptr]
    mov w9, d3d.D3D12_ROOT_SIGNATURE_FLAG_ALLOW_IA
    str w9, [sp, 80 + d3d.D3d12RootSignatureDesc.flags]

    add x0, sp, 80
    mov x1, d3d.D3D_ROOT_SIGNATURE_VERSION_1_0
    add x2, sp, 128             // &rs_blob
    add x3, sp, 136             // &err_blob
    adrp x8, iat_D3D12SerializeRootSignature
    add x8, x8, iat_D3D12SerializeRootSignature & 0xFFF
    ldr x8, [x8]
    blr x8
    tbnz w0, 31, .rs_ret

    ldr x0, [sp, 128]
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3DBLOB_GET_BUF_PTR]
    blr x8
    mov x21, x0
    ldr x0, [sp, 128]
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3DBLOB_GET_BUF_SIZE]
    blr x8
    mov x22, x0

    mov x0, x19
    mov x1, 0
    mov x2, x21
    mov x3, x22
    adrp x4, d12rt.iid_ID3D12RootSignature
    add x4, x4, d12rt.iid_ID3D12RootSignature & 0xFFF
    mov x5, x20
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12DEV_CREATE_ROOT_SIG]
    blr x8

.rs_ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 144
    ret

// d3d12_compile_hlsl(x0=src, x1=len, x2=entry_cstr, x3=target_cstr, x4=ID3DBlob** out) -> w0=HRESULT
align 4
d3d12_compile_hlsl:
    sub sp, sp, 64
    stp x29, x30, [sp, 32]      // keep [sp, 0..23] free for D3DCompile stack args
    add x29, sp, 32

    str xzr, [sp, 0]            // Flags2 = 0
    str x4,  [sp, 8]            // ppCode
    add x9, sp, 48
    str xzr, [x9]
    str x9,  [sp, 16]           // ppErrorMsgs
    mov x5, x2                  // entry
    mov x6, x3                  // target
    mov x2, 0
    mov x3, 0
    mov x4, 0
    mov x7, 0                   // Flags1 = 0
    adrp x8, iat_D3DCompile
    add x8, x8, iat_D3DCompile & 0xFFF
    ldr x8, [x8]
    blr x8

    ldp x29, x30, [sp, 32]
    add sp, sp, 64
    ret

// d3d12_create_pnc_pso(x0=device, x1=root_sig, x2=vs_blob, x3=ps_blob, x4=ID3D12PipelineState** out) -> w0=HRESULT
// Creates Graphics PSO for VertexPNC (POSITION/NORMAL/COLOR f32x3), CCW front face, D32 depth.
align 4
d3d12_create_pnc_pso:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x29, sp
    sub sp, sp, 768

    mov x19, x0                 // device
    mov x20, x1                 // root_sig
    mov x21, x2                 // vs_blob
    mov x22, x3                 // ps_blob
    mov x23, x4                 // out_pso

    // [sp, 0..95] = InputElementDesc[3], [sp, 96..703] = PSO desc (608B)
    mov x0, sp
    mov x1, 96 + d3d.PSO_DESC_SIZE
    bl _d12w_zero

    add x24, sp, 96             // pso_desc
    // [0] POSITION @ 0
    adrp x9, s_d12_pos
    add x9, x9, s_d12_pos & 0xFFF
    str x9, [sp, 0 + d3d.D3d12InputElementDesc.semantic_name]
    mov w9, dxgi.DXGI_FORMAT_R32G32B32_FLOAT
    str w9, [sp, 0 + d3d.D3d12InputElementDesc.format]
    // [1] NORMAL @ 12
    adrp x9, s_d12_nrm
    add x9, x9, s_d12_nrm & 0xFFF
    str x9, [sp, 32 + d3d.D3d12InputElementDesc.semantic_name]
    mov w9, dxgi.DXGI_FORMAT_R32G32B32_FLOAT
    str w9, [sp, 32 + d3d.D3d12InputElementDesc.format]
    mov w9, 12
    str w9, [sp, 32 + d3d.D3d12InputElementDesc.byte_offset]
    // [2] COLOR @ 24
    adrp x9, s_d12_col
    add x9, x9, s_d12_col & 0xFFF
    str x9, [sp, 64 + d3d.D3d12InputElementDesc.semantic_name]
    mov w9, dxgi.DXGI_FORMAT_R32G32B32_FLOAT
    str w9, [sp, 64 + d3d.D3d12InputElementDesc.format]
    mov w9, 24
    str w9, [sp, 64 + d3d.D3d12InputElementDesc.byte_offset]

    str x20, [x24, d3d.PSO_OFF_ROOT_SIG]

    mov x0, x21
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3DBLOB_GET_BUF_PTR]
    blr x8
    str x0, [x24, d3d.PSO_OFF_VS_PTR]
    mov x0, x21
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3DBLOB_GET_BUF_SIZE]
    blr x8
    str x0, [x24, d3d.PSO_OFF_VS_LEN]

    mov x0, x22
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3DBLOB_GET_BUF_PTR]
    blr x8
    str x0, [x24, d3d.PSO_OFF_PS_PTR]
    mov x0, x22
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3DBLOB_GET_BUF_SIZE]
    blr x8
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
    mov x9, sp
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
    adrp x2, d12rt.iid_ID3D12PipelineState
    add x2, x2, d12rt.iid_ID3D12PipelineState & 0xFFF
    mov x3, x23
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12DEV_CREATE_GFX_PSO]
    blr x8

    add sp, sp, 768
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// d3d12_upload_buf_map(x0=device, x1=size_bytes, x2=ID3D12Resource** out_res, x3=void** out_ptr) -> w0=HRESULT
align 4
d3d12_upload_buf_map:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    mov x19, x2
    mov x20, x3
    mov x4, x2
    mov x2, d3d.D3D12_HEAP_TYPE_UPLOAD
    mov x3, d3d.D3D12_RESOURCE_STATE_GENERIC_READ
    bl d12rt.d3d12_create_buffer
    tbnz w0, 31, .ubm_ret
    stp xzr, xzr, [sp, 32]      // D3D12_RANGE {0, 0}
    ldr x0, [x19]
    mov x1, 0
    add x2, sp, 32
    mov x3, x20
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12RES_MAP]
    blr x8
.ubm_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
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
    stp x29, x30, [sp, -32]!
    stp xzr, xzr, [sp, 16]
    mov x1, 0
    add x2, sp, 16
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12RES_UNMAP]
    blr x8
    ldp x29, x30, [sp], 32
    ret

// d3d12_begin_frame(x0=D3d12Ctx*, x1=pso, x2=root_sig, x3=clear_rgba_f32x4) -> x0=back_idx (0 or 1)
// Resets allocator & cmdlist, transitions backbuffer PRESENT->RT, sets viewport/scissor/RTV+DSV & clears.
align 4
d3d12_begin_frame:
    stp x29, x30, [sp, -144]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0                 // D3d12Ctx*
    mov x21, x1                 // pso
    mov x22, x2                 // root_sig
    mov x24, x3                 // clear_rgba

    ldr x0, [x19, D3d12Ctx.swapchain]
    ldr x8, [x0]
    ldr x8, [x8, dxgi.IDXGISWAPCHAIN3_GET_CUR_BACKBUF_IDX]
    blr x8
    mov x20, x0                 // back_idx

    ldr x9,  [x19, D3d12Ctx.alloc0]
    ldr x10, [x19, D3d12Ctx.alloc1]
    cbz x20, .bf_a
    mov x9, x10
.bf_a:
    mov x0, x9
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12CA_RESET]
    blr x8

    ldr x23, [x19, D3d12Ctx.cmdlist]
    ldr x1,  [x19, D3d12Ctx.alloc0]
    ldr x10, [x19, D3d12Ctx.alloc1]
    cbz x20, .bf_a2
    mov x1, x10
.bf_a2:
    mov x0, x23
    mov x2, x21
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12CL_RESET]
    blr x8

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
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12CL_SET_GFX_ROOT_SIG]
    blr x8

    // Viewport [sp, 64..87]
    ldr w9,  [x19, D3d12Ctx.width]
    ldr w10, [x19, D3d12Ctx.height]
    ucvtf s0, w9
    ucvtf s1, w10
    fmov s2, #1.0
    str wzr, [sp, 64 + d3d.D3d12Viewport.top_left_x]
    str wzr, [sp, 64 + d3d.D3d12Viewport.top_left_y]
    str s0,  [sp, 64 + d3d.D3d12Viewport.width]
    str s1,  [sp, 64 + d3d.D3d12Viewport.height]
    str wzr, [sp, 64 + d3d.D3d12Viewport.min_depth]
    str s2,  [sp, 64 + d3d.D3d12Viewport.max_depth]
    mov x0, x23
    mov x1, 1
    add x2, sp, 64
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12CL_RS_SET_VIEWPORTS]
    blr x8

    // Scissor [sp, 96..111]
    str wzr, [sp, 96]
    str wzr, [sp, 100]
    ldr w9,  [x19, D3d12Ctx.width]
    ldr w10, [x19, D3d12Ctx.height]
    str w9,  [sp, 104]
    str w10, [sp, 108]
    mov x0, x23
    mov x1, 1
    add x2, sp, 96
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12CL_RS_SET_SCISSORS]
    blr x8

    // RTV + DSV CPU handles [sp, 112], [sp, 120]
    ldr x1, [x19, D3d12Ctx.rtv_base_cpu]
    ldr x2, [x19, D3d12Ctx.rtv_inc]
    madd x1, x20, x2, x1
    str x1, [sp, 112]
    ldr x2, [x19, D3d12Ctx.dsv_cpu]
    str x2, [sp, 120]

    mov x0, x23
    mov x1, 1
    add x2, sp, 112
    mov x3, 0
    add x4, sp, 120
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12CL_OM_SET_RT]
    blr x8

    mov x0, x23
    ldr x1, [sp, 112]
    mov x2, x24
    mov x3, 0
    mov x4, 0
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12CL_CLEAR_RTV]
    blr x8

    mov x0, x23
    ldr x1, [sp, 120]
    mov x2, d3d.D3D12_CLEAR_FLAG_DEPTH
    fmov s0, #1.0
    mov x3, 0
    mov x4, 0
    mov x5, 0
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12CL_CLEAR_DSV]
    blr x8

    mov x0, x20
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 144
    ret

// d3d12_cmd_draw_pnc(x0=cmdlist, x1=cb_res, x2=vb_res, w3=num_verts, x4=ib_res, w5=num_indices)
align 4
d3d12_cmd_draw_pnc:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0                 // cmdlist
    mov x20, x2                 // vb_res
    mov w21, w3                 // num_verts
    mov x22, x4                 // ib_res
    mov w23, w5                 // num_indices

    // Root CBV slot 0
    mov x0, x1
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12RES_GET_GPU_ADDR]
    blr x8
    mov x2, x0
    mov x0, x19
    mov x1, 0
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12CL_SET_GFX_ROOT_CBV]
    blr x8

    mov x0, x19
    mov x1, d3d.D3D_PRIMITIVE_TOPOLOGY_TRIANGLELIST
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12CL_IA_SET_TOPO]
    blr x8

    // VertexBufferView (stride 36 = VertexPNC.SIZE)
    mov x0, x20
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12RES_GET_GPU_ADDR]
    blr x8
    str x0, [sp, 64 + d3d.D3d12VertexBufferView.gpu_addr]
    mov w9, 36
    mul w10, w21, w9
    str w10,[sp, 64 + d3d.D3d12VertexBufferView.size_in_bytes]
    str w9, [sp, 64 + d3d.D3d12VertexBufferView.stride_in_bytes]
    mov x0, x19
    mov x1, 0
    mov x2, 1
    add x3, sp, 64
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12CL_IA_SET_VB]
    blr x8

    // IndexBufferView (R16_UINT)
    mov x0, x22
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12RES_GET_GPU_ADDR]
    blr x8
    str x0, [sp, 64 + d3d.D3d12IndexBufferView.gpu_addr]
    lsl w10, w23, 1
    str w10,[sp, 64 + d3d.D3d12IndexBufferView.size_in_bytes]
    mov w9, dxgi.DXGI_FORMAT_R16_UINT
    str w9, [sp, 64 + d3d.D3d12IndexBufferView.format]
    mov x0, x19
    add x1, sp, 64
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12CL_IA_SET_IB]
    blr x8

    mov x0, x19
    mov w1, w23
    mov x2, 1
    mov x3, 0
    mov x4, 0
    mov x5, 0
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12CL_DRAW_INDEXED]
    blr x8

    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret

// d3d12_end_frame(x0=D3d12Ctx*, x1=back_idx, x2=rb_res_or_0, w3=row_pitch, x4=wait_event_fn)
// Optionally copies backbuffer -> rb_res, transitions to PRESENT, executes, presents & fence-syncs.
align 4
d3d12_end_frame:
    stp x29, x30, [sp, -192]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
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

    add x0, sp, 64
    mov x1, 112
    bl _d12w_zero

    str x20, [sp, 64 + d3d.D3d12TexCopyLoc.resource]
    mov w9, d3d.D3D12_TEXTURE_COPY_TYPE_PLACED_FOOTPRINT
    str w9,  [sp, 64 + d3d.D3d12TexCopyLoc.type]
    mov w9, dxgi.DXGI_FORMAT_R8G8B8A8_UNORM
    str w9,  [sp, 64 + d3d.D3d12TexCopyLoc.format]
    ldr w9,  [x19, D3d12Ctx.width]
    str w9,  [sp, 64 + d3d.D3d12TexCopyLoc.width]
    ldr w9,  [x19, D3d12Ctx.height]
    str w9,  [sp, 64 + d3d.D3d12TexCopyLoc.height]
    mov w9, 1
    str w9,  [sp, 64 + d3d.D3d12TexCopyLoc.depth]
    str w21, [sp, 64 + d3d.D3d12TexCopyLoc.row_pitch]

    str x22, [sp, 128 + d3d.D3d12TexCopyLoc.resource]

    mov x0, x23
    add x1, sp, 64
    mov x2, 0
    mov x3, 0
    mov x4, 0
    add x5, sp, 128
    mov x6, 0
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12CL_COPY_TEX_REGION]
    blr x8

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
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12CL_CLOSE]
    blr x8

    str x23, [sp, 64]
    ldr x0, [x19, D3d12Ctx.queue]
    mov x1, 1
    add x2, sp, 64
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12CQ_EXEC_CMD_LISTS]
    blr x8

    ldr x0, [x19, D3d12Ctx.swapchain]
    cmp x20, 0
    cset x1, eq                 // vsync=1 in live mode, 0 in readback mode
    mov x2, 0
    ldr x8, [x0]
    ldr x8, [x8, dxgi.IDXGISWAPCHAIN3_PRESENT]
    blr x8

    ldr x2, [x19, D3d12Ctx.fence_val]
    add x2, x2, 1
    str x2, [x19, D3d12Ctx.fence_val]
    ldr x0, [x19, D3d12Ctx.queue]
    ldr x1, [x19, D3d12Ctx.fence]
    ldr x3, [x19, D3d12Ctx.fence_ev]
    mov x4, x24
    bl d12rt.d3d12_fence_sync

    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 192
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
align 8
ilt_d3d12: qword hn_D3D12CreateDevice, hn_D3D12SerializeRootSignature, 0
ilt_dxgi:  qword hn_CreateDXGIFactory1, 0
ilt_d3dc:  qword hn_D3DCompile, 0

dll_d3d12: byte "d3d12.dll", 0
dll_dxgi:  byte "dxgi.dll", 0
dll_d3dc:  byte "d3dcompiler_47.dll", 0

s_d12_pos: byte "POSITION", 0
s_d12_nrm: byte "NORMAL", 0
s_d12_col: byte "COLOR", 0

align 2
hn_D3D12CreateDevice:           word 0
    byte "D3D12CreateDevice", 0
align 2
hn_D3D12SerializeRootSignature: word 0
    byte "D3D12SerializeRootSignature", 0
align 2
hn_CreateDXGIFactory1:          word 0
    byte "CreateDXGIFactory1", 0
align 2
hn_D3DCompile:                  word 0
    byte "D3DCompile", 0
end

end
