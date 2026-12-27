// std/gpu/d3d12/win32.asm — Layer 2: Composable Direct3D 12 Runtime & PE32+ Imports (win64_a64 & win64_x64)
// Dependencies: std/abi/d3d12.asm, std/abi/dxgi.asm, std/gpu/d3d12/rt.asm
// Zero USER32/Win32-windowing hard dependencies. Zero hidden mutable globals.
// Emits 0 bytes on import. Pin-safe (never touches r15/x28). Caller emits regions explicitly:
//   .text  -> emit d12rt.text, emit d12w.text
//   IAT    -> emit d12w.iat
//   IDT    -> emit d12w.idt
//   .rdata -> emit d12w.rdata

module_version 1, 0, 0

import "std/abi/dxgi.asm" as dxgi
import "std/abi/d3d12.asm" as d3d
import "std/gpu/d3d12/rt.hydro" as d12rt

IDXGISWAPCHAIN_RESIZE_BUFFERS = 0x068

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

// Compact descriptors for win64_x64 (<= 4 GP args)
struct D3d12InitDesc
	hwnd:     u64
	fence_ev: u64
	width:    u32
	height:   u32
end
assert D3d12InitDesc.SIZE == 24

struct D3d12DrawPncDesc
	cb_res:      u64
	vb_res:      u64
	ib_res:      u64
	num_verts:   u32
	num_indices: u32
end
assert D3d12DrawPncDesc.SIZE == 32

struct D3d12EndFrameDesc
	back_idx:      u64
	rb_res:        u64
	wait_event_fn: u64
	row_pitch:     u32
	_pad0:         u32
end
assert D3d12EndFrameDesc.SIZE == 32

if_arch x86_64
	contract cb_d12w
		callback
			inputs    none
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 0
			stack_net 0
		end

		contract _d12w_zero
			inputs    abi.arg0, abi.arg1
			clobbers  abi.arg0, abi.arg1, flags
			stack_max 0
			stack_net 0
		end

		contract init
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 448
			stack_net 0
		end

		contract resize
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 448
			stack_net 0
		end

		contract create_readback_buffer
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 352
			stack_net 0
		end

		contract create_root_cbv_signature
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 256
			stack_net 0
		end

		contract create_upload_buffer_mapped
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 352
			stack_net 0
		end

		contract map_resource
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 96
			stack_net 0
		end

		contract unmap_resource
			inputs    abi.arg0
			clobbers  abi.volatile, flags
			stack_max 96
			stack_net 0
		end

		contract begin_frame
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 320
			stack_net 0
		end

		contract draw_pnc
			inputs    abi.arg0, abi.arg1
			clobbers  abi.volatile, flags
			stack_max 192
			stack_net 0
		end

		contract end_frame
			inputs    abi.arg0, abi.arg1
			clobbers  abi.volatile, flags
			stack_max 384
			stack_net 0
		end
	end

	if_arch aarch64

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

			// init(x0=D3d12Ctx*, x1=hwnd, w2=width, w3=height, x4=fence_event_handle) -> w0=HRESULT
			// Creates DXGI Factory4, HW D3D12 Device, Direct CommandQueue, double-buffered Flip-Discard
			// SwapChain3, 2 RTVs, D32_FLOAT Depth buffer + DSV, 2 CommandAllocators, CommandList & Fence.
			align 4
		init:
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
				bl d12rt.descriptor_cpu_handle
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
				bl d12rt.descriptor_cpu_handle
				str x0, [x19, D3d12Ctx.dsv_cpu]

				ldr x0, [x19, D3d12Ctx.device]
				mov w1, w21
				mov w2, w22
				add x3, x19, D3d12Ctx.depth_tex
				bl d12rt.create_depth_texture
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

			// create_root_cbv_signature(x0 = ID3D12Device*, x1 = ID3D12RootSignature** out) -> w0 = HRESULT
			align 4
		create_root_cbv_signature:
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

			// compile_hlsl(x0=src, x1=len, x2=entry_cstr, x3=target_cstr, x4=ID3DBlob** out) -> w0=HRESULT
			align 4
		compile_hlsl:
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

			// create_pnc_pipeline(x0=device, x1=root_sig, x2=vs_blob, x3=ps_blob, x4=ID3D12PipelineState** out) -> w0=HRESULT
			// Creates Graphics PSO for VertexPNC (POSITION/NORMAL/COLOR f32x3), CCW front face, D32 depth.
			align 4
		create_pnc_pipeline:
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

			// create_upload_buffer_mapped(x0=device, x1=size_bytes, x2=ID3D12Resource** out_res, x3=void** out_ptr) -> w0=HRESULT
			align 4
		create_upload_buffer_mapped:
			frame save x29, x30, x19, x20, locals(rng: u64[2]) align 16
				mov x19, x2
				mov x20, x3
				mov x4, x2
				mov x2, d3d.D3D12_HEAP_TYPE_UPLOAD
				mov x3, d3d.D3D12_RESOURCE_STATE_GENERIC_READ
				bl d12rt.create_buffer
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

			// map_resource(x0=res, x1=void** out_ptr) -> w0=HRESULT (maps full resource for CPU read)
			align 4
		map_resource:
			mov x3, x1
			mov x1, 0
			mov x2, 0
			ldr x8, [x0]
			ldr x8, [x8, d3d.ID3D12RES_MAP]
			br x8

			// unmap_resource(x0=res)
			align 4
		unmap_resource:
			frame save x29, x30, locals(rng: u64[2]) align 16
				stp xzr, xzr, [sp, frame.rng]
				mov x1, 0
				add x2, sp, frame.rng
				vcall x0, d3d.ID3D12RES_UNMAP using x8
			end
			ret

			// begin_frame(x0=D3d12Ctx*, x1=pso, x2=root_sig, x3=clear_rgba_f32x4) -> x0=back_idx (0 or 1)
			// Resets allocator & cmdlist, transitions backbuffer PRESENT->RT, sets viewport/scissor/RTV+DSV & clears.
			align 4
		begin_frame:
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
				bl d12rt.transition_resource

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

			// draw_pnc(x0=cmdlist, x1=cb_res, x2=vb_res, w3=num_verts, x4=ib_res, w5=num_indices)
			align 4
		draw_pnc:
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

			// end_frame(x0=D3d12Ctx*, x1=back_idx, x2=rb_res_or_0, w3=row_pitch, x4=wait_event_fn)
			// Optionally copies backbuffer -> rb_res, transitions to PRESENT, executes, presents & fence-syncs.
			align 4
		end_frame:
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
				bl d12rt.transition_resource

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
				bl d12rt.transition_resource
				b .ef_close

			.ef_to_pres:
				mov x0, x23
				mov x1, x22
				mov x2, d3d.D3D12_RESOURCE_STATE_RENDER_TARGET
				mov x3, d3d.D3D12_RESOURCE_STATE_PRESENT
				bl d12rt.transition_resource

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
				bl d12rt.fence_sync
			end
			ret

			// resize(x0=D3d12Ctx*, w1=new_width, w2=new_height) -> w0=HRESULT
			// Releases backbuffer RTVs & depth texture, calls IDXGISwapChain::ResizeBuffers, recreates RTVs & DSV.
			align 4
		resize:
			frame save x29, x30, x19..x22, locals(desc: u8[32]) align 16
				mov x19, x0
				mov w20, w1
				mov w21, w2
				cbz w20, .dr_bad
				cbz w21, .dr_bad

				ldr x0, [x19, D3d12Ctx.rtv0]
				cbz x0, .dr_r1
				vcall x0, dxgi.IUNKNOWN_RELEASE using x8
				str xzr, [x19, D3d12Ctx.rtv0]
			.dr_r1:
				ldr x0, [x19, D3d12Ctx.rtv1]
				cbz x0, .dr_rd
				vcall x0, dxgi.IUNKNOWN_RELEASE using x8
				str xzr, [x19, D3d12Ctx.rtv1]
			.dr_rd:
				ldr x0, [x19, D3d12Ctx.depth_tex]
				cbz x0, .dr_rbuf
				vcall x0, dxgi.IUNKNOWN_RELEASE using x8
				str xzr, [x19, D3d12Ctx.depth_tex]

			.dr_rbuf:
				ldr x0, [x19, D3d12Ctx.swapchain]
				mov w1, 2
				mov w2, w20
				mov w3, w21
				mov w4, dxgi.DXGI_FORMAT_R8G8B8A8_UNORM
				mov w5, 0
				vcall x0, IDXGISWAPCHAIN_RESIZE_BUFFERS using x8
				tbnz w0, 31, .dr_ret

				str w20, [x19, D3d12Ctx.width]
				str w21, [x19, D3d12Ctx.height]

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

				ldr x0, [x19, D3d12Ctx.device]
				mov w1, w20
				mov w2, w21
				add x3, x19, D3d12Ctx.depth_tex
				bl d12rt.create_depth_texture
				tbnz w0, 31, .dr_ret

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
				mov w0, 0
				b .dr_ret
			.dr_bad:
				mov w0, -1
			.dr_ret:
			end
			ret

			// create_readback_buffer(x0=D3d12Ctx*, x1=ID3D12Resource** out_res, x2=u32* out_row_pitch) -> w0=HRESULT
			align 4
		create_readback_buffer:
			frame save x29, x30, x19 align 16
				mov x19, x1
				ldr w9, [x0, D3d12Ctx.width]
				lsl w9, w9, 2
				add w9, w9, 255
				and w9, w9, 0xffffff00      // 256B aligned row_pitch
				cbz x2, .crb_np
				str w9, [x2]
			.crb_np:
				ldr w10, [x0, D3d12Ctx.height]
				umull x1, w9, w10           // total bytes = row_pitch * height
				ldr x0, [x0, D3d12Ctx.device]
				mov x2, d3d.D3D12_HEAP_TYPE_READBACK
				mov x3, d3d.D3D12_RESOURCE_STATE_COPY_DEST
				mov x4, x19
				bl d12rt.create_buffer
			end
			ret

		end

	elseif_arch x86_64

		region text, align=16

		_d12w_zero:
			test rdx, rdx
			jz .zr
		.zl:
			mov byte [rcx], 0
			inc rcx
			dec rdx
			jnz .zl
		.zr:
			ret

			// init(rcx=D3d12Ctx*, rdx=const D3d12InitDesc*) -> eax=HRESULT
		init:
			frame save rbx, rsi, rdi, r12, r13, outargs 64, locals(desc: u8[64], sc1: u64, fence_ev: u64), align 16
				mov rbx, rcx
				mov rsi, [rdx + D3d12InitDesc.hwnd]
				mov r12d, [rdx + D3d12InitDesc.width]
				mov r13d, [rdx + D3d12InitDesc.height]
				mov rax, [rdx + D3d12InitDesc.fence_ev]
				mov [rsp + frame.fence_ev], rax

				mov rcx, rbx
				mov edx, D3d12Ctx.SIZE
				call _d12w_zero
				mov [rbx + D3d12Ctx.width], r12d
				mov [rbx + D3d12Ctx.height], r13d
				mov rax, [rsp + frame.fence_ev]
				mov [rbx + D3d12Ctx.fence_ev], rax

				// 1. DXGI Factory4
				lea rcx, [rel d12rt.iid_IDXGIFactory4]
				lea rdx, [rbx + D3d12Ctx.factory]
				call [rel iat_CreateDXGIFactory1] // advise:contract cb_d12w
				test eax, eax
				js .ic_ret

				// 2. Hardware D3D12 Device (Feature Level 11_0)
				xor ecx, ecx
				mov edx, d3d.D3D_FEATURE_LEVEL_11_0
				lea r8, [rel d12rt.iid_ID3D12Device]
				lea r9, [rbx + D3d12Ctx.device]
				call [rel iat_D3D12CreateDevice] // advise:contract cb_d12w
				test eax, eax
				js .ic_ret

				// 3. Direct Command Queue
				mov qword [rsp + frame.desc + 0], 0
				mov qword [rsp + frame.desc + 8], 0
				mov rcx, [rbx + D3d12Ctx.device]
				lea rdx, [rsp + frame.desc]
				lea r8, [rel d12rt.iid_ID3D12CommandQueue]
				lea r9, [rbx + D3d12Ctx.queue]
				mov rax, [rcx]
				call [rax + d3d.ID3D12DEV_CREATE_CMD_QUEUE] // advise:contract cb_d12w
				test eax, eax
				js .ic_ret

				// 4. Double-Buffered Flip-Discard SwapChain3
				lea rcx, [rsp + frame.desc]
				mov edx, dxgi.DxgiSwapChainDesc1.SIZE
				call _d12w_zero
				mov [rsp + frame.desc + dxgi.DxgiSwapChainDesc1.width], r12d
				mov [rsp + frame.desc + dxgi.DxgiSwapChainDesc1.height], r13d
				mov dword [rsp + frame.desc + dxgi.DxgiSwapChainDesc1.format], dxgi.DXGI_FORMAT_R8G8B8A8_UNORM
				mov dword [rsp + frame.desc + dxgi.DxgiSwapChainDesc1.sample_count], 1
				mov dword [rsp + frame.desc + dxgi.DxgiSwapChainDesc1.buffer_usage], dxgi.DXGI_USAGE_RENDER_TARGET_OUTPUT
				mov dword [rsp + frame.desc + dxgi.DxgiSwapChainDesc1.buffer_count], 2
				mov dword [rsp + frame.desc + dxgi.DxgiSwapChainDesc1.swap_effect], dxgi.DXGI_SWAP_EFFECT_FLIP_DISCARD

				mov qword [rsp + frame.sc1], 0
				mov rcx, [rbx + D3d12Ctx.factory]
				mov rdx, [rbx + D3d12Ctx.queue]
				mov r8, rsi
				lea r9, [rsp + frame.desc]
				mov qword [rsp + 32], 0
				mov qword [rsp + 40], 0
				lea rax, [rsp + frame.sc1]
				mov [rsp + 48], rax
				mov rax, [rcx]
				call [rax + dxgi.IDXGIFACTORY4_CREATE_SWAPCHAIN_HWND] // advise:contract cb_d12w
				test eax, eax
				js .ic_ret

				mov rcx, [rsp + frame.sc1]
				lea rdx, [rel d12rt.iid_IDXGISwapChain3]
				lea r8, [rbx + D3d12Ctx.swapchain]
				mov rax, [rcx]
				call [rax + dxgi.IUNKNOWN_QUERY_INTERFACE] // advise:contract cb_d12w
				test eax, eax
				js .ic_ret

				// 5. RTV Descriptor Heap + 2 BackBuffer Views
				mov dword [rsp + frame.desc + d3d.D3d12DescriptorHeapDesc.type], d3d.D3D12_DESCRIPTOR_HEAP_TYPE_RTV
				mov dword [rsp + frame.desc + d3d.D3d12DescriptorHeapDesc.num_descriptors], 2
				mov dword [rsp + frame.desc + d3d.D3d12DescriptorHeapDesc.flags], 0
				mov dword [rsp + frame.desc + d3d.D3d12DescriptorHeapDesc.node_mask], 0
				mov rcx, [rbx + D3d12Ctx.device]
				lea rdx, [rsp + frame.desc]
				lea r8, [rel d12rt.iid_ID3D12DescriptorHeap]
				lea r9, [rbx + D3d12Ctx.rtv_heap]
				mov rax, [rcx]
				call [rax + d3d.ID3D12DEV_CREATE_DESC_HEAP] // advise:contract cb_d12w
				test eax, eax
				js .ic_ret

				mov rcx, [rbx + D3d12Ctx.device]
				mov edx, d3d.D3D12_DESCRIPTOR_HEAP_TYPE_RTV
				mov rax, [rcx]
				call [rax + d3d.ID3D12DEV_GET_DESC_INC_SIZE] // advise:contract cb_d12w
				mov [rbx + D3d12Ctx.rtv_inc], rax

				mov rcx, [rbx + D3d12Ctx.rtv_heap]
				call d12rt.descriptor_cpu_handle
				mov [rbx + D3d12Ctx.rtv_base_cpu], rax

				mov rcx, [rbx + D3d12Ctx.swapchain]
				xor edx, edx
				lea r8, [rel d12rt.iid_ID3D12Resource]
				lea r9, [rbx + D3d12Ctx.rtv0]
				mov rax, [rcx]
				call [rax + dxgi.IDXGISWAPCHAIN3_GET_BUFFER] // advise:contract cb_d12w
				mov rcx, [rbx + D3d12Ctx.device]
				mov rdx, [rbx + D3d12Ctx.rtv0]
				xor r8d, r8d
				mov r9, [rbx + D3d12Ctx.rtv_base_cpu]
				mov rax, [rcx]
				call [rax + d3d.ID3D12DEV_CREATE_RTV] // advise:contract cb_d12w

				mov rcx, [rbx + D3d12Ctx.swapchain]
				mov edx, 1
				lea r8, [rel d12rt.iid_ID3D12Resource]
				lea r9, [rbx + D3d12Ctx.rtv1]
				mov rax, [rcx]
				call [rax + dxgi.IDXGISWAPCHAIN3_GET_BUFFER] // advise:contract cb_d12w
				mov rcx, [rbx + D3d12Ctx.device]
				mov rdx, [rbx + D3d12Ctx.rtv1]
				xor r8d, r8d
				mov r9, [rbx + D3d12Ctx.rtv_base_cpu]
				add r9, [rbx + D3d12Ctx.rtv_inc]
				mov rax, [rcx]
				call [rax + d3d.ID3D12DEV_CREATE_RTV] // advise:contract cb_d12w

				// 6. D32_FLOAT Depth Buffer & DSV
				mov dword [rsp + frame.desc + d3d.D3d12DescriptorHeapDesc.type], d3d.D3D12_DESCRIPTOR_HEAP_TYPE_DSV
				mov dword [rsp + frame.desc + d3d.D3d12DescriptorHeapDesc.num_descriptors], 1
				mov dword [rsp + frame.desc + d3d.D3d12DescriptorHeapDesc.flags], 0
				mov dword [rsp + frame.desc + d3d.D3d12DescriptorHeapDesc.node_mask], 0
				mov rcx, [rbx + D3d12Ctx.device]
				lea rdx, [rsp + frame.desc]
				lea r8, [rel d12rt.iid_ID3D12DescriptorHeap]
				lea r9, [rbx + D3d12Ctx.dsv_heap]
				mov rax, [rcx]
				call [rax + d3d.ID3D12DEV_CREATE_DESC_HEAP] // advise:contract cb_d12w
				test eax, eax
				js .ic_ret

				mov rcx, [rbx + D3d12Ctx.dsv_heap]
				call d12rt.descriptor_cpu_handle
				mov [rbx + D3d12Ctx.dsv_cpu], rax

				mov rcx, [rbx + D3d12Ctx.device]
				mov edx, r12d
				mov r8d, r13d
				lea r9, [rbx + D3d12Ctx.depth_tex]
				call d12rt.create_depth_texture
				test eax, eax
				js .ic_ret

				lea rcx, [rsp + frame.desc]
				mov edx, d3d.D3d12DsvDesc.SIZE
				call _d12w_zero
				mov dword [rsp + frame.desc + d3d.D3d12DsvDesc.format], dxgi.DXGI_FORMAT_D32_FLOAT
				mov dword [rsp + frame.desc + d3d.D3d12DsvDesc.view_dim], d3d.D3D12_DSV_DIMENSION_TEXTURE2D
				mov rcx, [rbx + D3d12Ctx.device]
				mov rdx, [rbx + D3d12Ctx.depth_tex]
				lea r8, [rsp + frame.desc]
				mov r9, [rbx + D3d12Ctx.dsv_cpu]
				mov rax, [rcx]
				call [rax + d3d.ID3D12DEV_CREATE_DSV] // advise:contract cb_d12w

				// 7. Command Allocators (2), Command List & Fence
				mov rcx, [rbx + D3d12Ctx.device]
				mov edx, d3d.D3D12_COMMAND_LIST_TYPE_DIRECT
				lea r8, [rel d12rt.iid_ID3D12CommandAllocator]
				lea r9, [rbx + D3d12Ctx.alloc0]
				mov rax, [rcx]
				call [rax + d3d.ID3D12DEV_CREATE_CMD_ALLOC] // advise:contract cb_d12w
				test eax, eax
				js .ic_ret

				mov rcx, [rbx + D3d12Ctx.device]
				mov edx, d3d.D3D12_COMMAND_LIST_TYPE_DIRECT
				lea r8, [rel d12rt.iid_ID3D12CommandAllocator]
				lea r9, [rbx + D3d12Ctx.alloc1]
				mov rax, [rcx]
				call [rax + d3d.ID3D12DEV_CREATE_CMD_ALLOC] // advise:contract cb_d12w
				test eax, eax
				js .ic_ret

				mov rcx, [rbx + D3d12Ctx.device]
				xor edx, edx
				mov r8d, d3d.D3D12_COMMAND_LIST_TYPE_DIRECT
				mov r9, [rbx + D3d12Ctx.alloc0]
				mov qword [rsp + 32], 0
				lea rax, [rel d12rt.iid_ID3D12GraphicsCommandList]
				mov [rsp + 40], rax
				lea rax, [rbx + D3d12Ctx.cmdlist]
				mov [rsp + 48], rax
				mov rax, [rcx]
				call [rax + d3d.ID3D12DEV_CREATE_CMD_LIST] // advise:contract cb_d12w
				test eax, eax
				js .ic_ret

				mov rcx, [rbx + D3d12Ctx.cmdlist]
				mov rax, [rcx]
				call [rax + d3d.ID3D12CL_CLOSE] // advise:contract cb_d12w

				mov rcx, [rbx + D3d12Ctx.device]
				xor edx, edx
				xor r8d, r8d
				lea r9, [rel d12rt.iid_ID3D12Fence]
				lea rax, [rbx + D3d12Ctx.fence]
				mov [rsp + 32], rax
				mov rax, [rcx]
				call [rax + d3d.ID3D12DEV_CREATE_FENCE] // advise:contract cb_d12w
			.ic_ret:
			end
			ret

			// resize(rcx=D3d12Ctx*, edx=new_width, r8d=new_height) -> eax=HRESULT
		resize:
			frame save rbx, rsi, rdi, outargs 48, locals(desc: u8[32]), align 16
				mov rbx, rcx
				mov esi, edx
				mov edi, r8d
				test esi, esi
				jz .dr_bad
				test edi, edi
				jz .dr_bad

				mov rcx, [rbx + D3d12Ctx.rtv0]
				test rcx, rcx
				jz .dr_r1
				mov rax, [rcx]
				call [rax + dxgi.IUNKNOWN_RELEASE] // advise:contract cb_d12w
				mov qword [rbx + D3d12Ctx.rtv0], 0
			.dr_r1:
				mov rcx, [rbx + D3d12Ctx.rtv1]
				test rcx, rcx
				jz .dr_rd
				mov rax, [rcx]
				call [rax + dxgi.IUNKNOWN_RELEASE] // advise:contract cb_d12w
				mov qword [rbx + D3d12Ctx.rtv1], 0
			.dr_rd:
				mov rcx, [rbx + D3d12Ctx.depth_tex]
				test rcx, rcx
				jz .dr_rbuf
				mov rax, [rcx]
				call [rax + dxgi.IUNKNOWN_RELEASE] // advise:contract cb_d12w
				mov qword [rbx + D3d12Ctx.depth_tex], 0

			.dr_rbuf:
				mov rcx, [rbx + D3d12Ctx.swapchain]
				mov edx, 2
				mov r8d, esi
				mov r9d, edi
				mov qword [rsp + 32], dxgi.DXGI_FORMAT_R8G8B8A8_UNORM
				mov qword [rsp + 40], 0
				mov rax, [rcx]
				call [rax + IDXGISWAPCHAIN_RESIZE_BUFFERS] // advise:contract cb_d12w
				test eax, eax
				js .dr_ret

				mov [rbx + D3d12Ctx.width], esi
				mov [rbx + D3d12Ctx.height], edi

				mov rcx, [rbx + D3d12Ctx.swapchain]
				xor edx, edx
				lea r8, [rel d12rt.iid_ID3D12Resource]
				lea r9, [rbx + D3d12Ctx.rtv0]
				mov rax, [rcx]
				call [rax + dxgi.IDXGISWAPCHAIN3_GET_BUFFER] // advise:contract cb_d12w
				mov rcx, [rbx + D3d12Ctx.device]
				mov rdx, [rbx + D3d12Ctx.rtv0]
				xor r8d, r8d
				mov r9, [rbx + D3d12Ctx.rtv_base_cpu]
				mov rax, [rcx]
				call [rax + d3d.ID3D12DEV_CREATE_RTV] // advise:contract cb_d12w

				mov rcx, [rbx + D3d12Ctx.swapchain]
				mov edx, 1
				lea r8, [rel d12rt.iid_ID3D12Resource]
				lea r9, [rbx + D3d12Ctx.rtv1]
				mov rax, [rcx]
				call [rax + dxgi.IDXGISWAPCHAIN3_GET_BUFFER] // advise:contract cb_d12w
				mov rcx, [rbx + D3d12Ctx.device]
				mov rdx, [rbx + D3d12Ctx.rtv1]
				xor r8d, r8d
				mov r9, [rbx + D3d12Ctx.rtv_base_cpu]
				add r9, [rbx + D3d12Ctx.rtv_inc]
				mov rax, [rcx]
				call [rax + d3d.ID3D12DEV_CREATE_RTV] // advise:contract cb_d12w

				mov rcx, [rbx + D3d12Ctx.device]
				mov edx, esi
				mov r8d, edi
				lea r9, [rbx + D3d12Ctx.depth_tex]
				call d12rt.create_depth_texture
				test eax, eax
				js .dr_ret

				lea rcx, [rsp + frame.desc]
				mov edx, d3d.D3d12DsvDesc.SIZE
				call _d12w_zero
				mov dword [rsp + frame.desc + d3d.D3d12DsvDesc.format], dxgi.DXGI_FORMAT_D32_FLOAT
				mov dword [rsp + frame.desc + d3d.D3d12DsvDesc.view_dim], d3d.D3D12_DSV_DIMENSION_TEXTURE2D
				mov rcx, [rbx + D3d12Ctx.device]
				mov rdx, [rbx + D3d12Ctx.depth_tex]
				lea r8, [rsp + frame.desc]
				mov r9, [rbx + D3d12Ctx.dsv_cpu]
				mov rax, [rcx]
				call [rax + d3d.ID3D12DEV_CREATE_DSV] // advise:contract cb_d12w
				xor eax, eax
				jmp .dr_ret
			.dr_bad:
				mov eax, -1
			.dr_ret:
			end
			ret

			// create_readback_buffer(rcx=D3d12Ctx*, rdx=ID3D12Resource** out_res, r8=u32* out_row_pitch) -> eax=HRESULT
		create_readback_buffer:
			frame save rbx, outargs 48, align 16
				mov rbx, rcx
				mov eax, [rbx + D3d12Ctx.width]
				shl eax, 2
				add eax, 255
				and eax, 0xffffff00
				test r8, r8
				jz .crb_np
				mov [r8], eax
			.crb_np:
				mov ecx, [rbx + D3d12Ctx.height]
				imul rax, rcx
				mov [rsp + 32], rdx
				mov rcx, [rbx + D3d12Ctx.device]
				mov rdx, rax
				mov r8d, d3d.D3D12_HEAP_TYPE_READBACK
				mov r9d, d3d.D3D12_RESOURCE_STATE_COPY_DEST
				call d12rt.create_buffer
			end
			ret

			// create_root_cbv_signature(rcx = ID3D12Device*, rdx = ID3D12RootSignature** out) -> eax = HRESULT
		create_root_cbv_signature:
			frame save rbx, rsi, rdi, r12, outargs 48, locals(rp: d3d.D3d12RootParameterCbv, _p0: u64, rsd: d3d.D3d12RootSignatureDesc, rs_blob: u64, err_blob: u64), align 16
				mov rbx, rcx
				mov rsi, rdx
				lea rcx, [rsp + frame.rp]
				mov edx, frame.LOCALS
				call _d12w_zero

				mov dword [rsp + frame.rp + d3d.D3d12RootParameterCbv.param_type], d3d.D3D12_ROOT_PARAMETER_TYPE_CBV
				mov dword [rsp + frame.rsd + d3d.D3d12RootSignatureDesc.num_params], 1
				lea rax, [rsp + frame.rp]
				mov [rsp + frame.rsd + d3d.D3d12RootSignatureDesc.params_ptr], rax
				mov dword [rsp + frame.rsd + d3d.D3d12RootSignatureDesc.flags], d3d.D3D12_ROOT_SIGNATURE_FLAG_ALLOW_IA

				lea rcx, [rsp + frame.rsd]
				mov edx, d3d.D3D_ROOT_SIGNATURE_VERSION_1_0
				lea r8, [rsp + frame.rs_blob]
				lea r9, [rsp + frame.err_blob]
				call [rel iat_D3D12SerializeRootSignature] // advise:contract cb_d12w
				test eax, eax
				js .rs_ret

				mov rcx, [rsp + frame.rs_blob]
				mov rax, [rcx]
				call [rax + d3d.ID3DBLOB_GET_BUF_PTR] // advise:contract cb_d12w
				mov rdi, rax
				mov rcx, [rsp + frame.rs_blob]
				mov rax, [rcx]
				call [rax + d3d.ID3DBLOB_GET_BUF_SIZE] // advise:contract cb_d12w
				mov r12, rax

				mov rcx, rbx
				xor edx, edx
				mov r8, rdi
				mov r9, r12
				lea rax, [rel d12rt.iid_ID3D12RootSignature]
				mov [rsp + 32], rax
				mov [rsp + 40], rsi
				mov rax, [rcx]
				call [rax + d3d.ID3D12DEV_CREATE_ROOT_SIG] // advise:contract cb_d12w
			.rs_ret:
			end
			ret

			// create_upload_buffer_mapped(rcx=device, rdx=size_bytes, r8=ID3D12Resource** out_res, r9=void** out_ptr) -> eax=HRESULT
		create_upload_buffer_mapped:
			frame save rbx, rsi, outargs 48, locals(rng: u64[2]), align 16
				mov rbx, r8
				mov rsi, r9
				mov [rsp + 32], r8
				mov r8d, d3d.D3D12_HEAP_TYPE_UPLOAD
				mov r9d, d3d.D3D12_RESOURCE_STATE_GENERIC_READ
				call d12rt.create_buffer
				test eax, eax
				js .ubm_ret
				mov qword [rsp + frame.rng + 0], 0
				mov qword [rsp + frame.rng + 8], 0
				mov rcx, [rbx]
				xor edx, edx
				lea r8, [rsp + frame.rng]
				mov r9, rsi
				mov rax, [rcx]
				call [rax + d3d.ID3D12RES_MAP] // advise:contract cb_d12w
			.ubm_ret:
			end
			ret

			// map_resource(rcx=res, rdx=void** out_ptr) -> eax=HRESULT
		map_resource:
			frame outargs 32, align 16
				mov r9, rdx
				xor edx, edx
				xor r8d, r8d
				mov rax, [rcx]
				call [rax + d3d.ID3D12RES_MAP] // advise:contract cb_d12w
			end
			ret

			// unmap_resource(rcx=res)
		unmap_resource:
			frame outargs 32, locals(rng: u64[2]), align 16
				mov qword [rsp + frame.rng + 0], 0
				mov qword [rsp + frame.rng + 8], 0
				xor edx, edx
				lea r8, [rsp + frame.rng]
				mov rax, [rcx]
				call [rax + d3d.ID3D12RES_UNMAP] // advise:contract cb_d12w
			end
			ret

			// begin_frame(rcx=D3d12Ctx*, rdx=pso, r8=root_sig, r9=clear_rgba_f32x4) -> rax=back_idx (0 or 1)
		begin_frame:
			frame save rbx, rsi, rdi, r12, r13, r14, outargs 48, locals(vp: d3d.D3d12Viewport, sc: u32[4], rtv_h: u64, dsv_h: u64), align 16
				mov rbx, rcx
				mov rsi, rdx
				mov rdi, r8
				mov r14, r9

				mov rcx, [rbx + D3d12Ctx.swapchain]
				mov rax, [rcx]
				call [rax + dxgi.IDXGISWAPCHAIN3_GET_CUR_BACKBUF_IDX] // advise:contract cb_d12w
				mov r12, rax

				mov rcx, [rbx + D3d12Ctx.alloc0]
				test r12, r12
				jz .bf_a
				mov rcx, [rbx + D3d12Ctx.alloc1]
			.bf_a:
				mov rax, [rcx]
				call [rax + d3d.ID3D12CA_RESET] // advise:contract cb_d12w

				mov r13, [rbx + D3d12Ctx.cmdlist]
				mov rdx, [rbx + D3d12Ctx.alloc0]
				test r12, r12
				jz .bf_a2
				mov rdx, [rbx + D3d12Ctx.alloc1]
			.bf_a2:
				mov rcx, r13
				mov r8, rsi
				mov rax, [rcx]
				call [rax + d3d.ID3D12CL_RESET] // advise:contract cb_d12w

				mov rdx, [rbx + D3d12Ctx.rtv0]
				test r12, r12
				jz .bf_rt
				mov rdx, [rbx + D3d12Ctx.rtv1]
			.bf_rt:
				mov rcx, r13
				mov r8d, d3d.D3D12_RESOURCE_STATE_PRESENT
				mov r9d, d3d.D3D12_RESOURCE_STATE_RENDER_TARGET
				call d12rt.transition_resource

				mov rcx, r13
				mov rdx, rdi
				mov rax, [rcx]
				call [rax + d3d.ID3D12CL_SET_GFX_ROOT_SIG] // advise:contract cb_d12w

				mov eax, [rbx + D3d12Ctx.width]
				mov edx, [rbx + D3d12Ctx.height]
				cvtsi2ss xmm0, eax
				cvtsi2ss xmm1, edx
				mov dword [rsp + frame.vp + d3d.D3d12Viewport.top_left_x], 0
				mov dword [rsp + frame.vp + d3d.D3d12Viewport.top_left_y], 0
				movss [rsp + frame.vp + d3d.D3d12Viewport.width], xmm0
				movss [rsp + frame.vp + d3d.D3d12Viewport.height], xmm1
				mov dword [rsp + frame.vp + d3d.D3d12Viewport.min_depth], 0
				mov dword [rsp + frame.vp + d3d.D3d12Viewport.max_depth], 0x3F800000
				mov rcx, r13
				mov edx, 1
				lea r8, [rsp + frame.vp]
				mov rax, [rcx]
				call [rax + d3d.ID3D12CL_RS_SET_VIEWPORTS] // advise:contract cb_d12w

				mov dword [rsp + frame.sc + 0], 0
				mov dword [rsp + frame.sc + 4], 0
				mov eax, [rbx + D3d12Ctx.width]
				mov [rsp + frame.sc + 8], eax
				mov eax, [rbx + D3d12Ctx.height]
				mov [rsp + frame.sc + 12], eax
				mov rcx, r13
				mov edx, 1
				lea r8, [rsp + frame.sc]
				mov rax, [rcx]
				call [rax + d3d.ID3D12CL_RS_SET_SCISSORS] // advise:contract cb_d12w

				mov rax, [rbx + D3d12Ctx.rtv_inc]
				imul rax, r12
				add rax, [rbx + D3d12Ctx.rtv_base_cpu]
				mov [rsp + frame.rtv_h], rax
				mov rax, [rbx + D3d12Ctx.dsv_cpu]
				mov [rsp + frame.dsv_h], rax

				mov rcx, r13
				mov edx, 1
				lea r8, [rsp + frame.rtv_h]
				xor r9d, r9d
				lea rax, [rsp + frame.dsv_h]
				mov [rsp + 32], rax
				mov rax, [rcx]
				call [rax + d3d.ID3D12CL_OM_SET_RT] // advise:contract cb_d12w

				mov rcx, r13
				mov rdx, [rsp + frame.rtv_h]
				mov r8, r14
				xor r9d, r9d
				mov qword [rsp + 32], 0
				mov rax, [rcx]
				call [rax + d3d.ID3D12CL_CLEAR_RTV] // advise:contract cb_d12w

				mov rcx, r13
				mov rdx, [rsp + frame.dsv_h]
				mov r8d, d3d.D3D12_CLEAR_FLAG_DEPTH
				mov eax, 0x3F800000
				movd xmm3, eax
				mov qword [rsp + 32], 0
				mov qword [rsp + 40], 0
				mov rax, [rcx]
				call [rax + d3d.ID3D12CL_CLEAR_DSV] // advise:contract cb_d12w

				mov rax, r12
			end
			ret

			// draw_pnc(rcx=cmdlist, rdx=const D3d12DrawPncDesc*)
		draw_pnc:
			frame save rbx, rsi, outargs 48, locals(view: u8[24]), align 16
				mov rbx, rcx
				mov rsi, rdx

				mov rcx, [rsi + D3d12DrawPncDesc.cb_res]
				mov rax, [rcx]
				call [rax + d3d.ID3D12RES_GET_GPU_ADDR] // advise:contract cb_d12w
				mov r8, rax
				mov rcx, rbx
				xor edx, edx
				mov rax, [rcx]
				call [rax + d3d.ID3D12CL_SET_GFX_ROOT_CBV] // advise:contract cb_d12w

				mov rcx, rbx
				mov edx, d3d.D3D_PRIMITIVE_TOPOLOGY_TRIANGLELIST
				mov rax, [rcx]
				call [rax + d3d.ID3D12CL_IA_SET_TOPO] // advise:contract cb_d12w

				mov rcx, [rsi + D3d12DrawPncDesc.vb_res]
				mov rax, [rcx]
				call [rax + d3d.ID3D12RES_GET_GPU_ADDR] // advise:contract cb_d12w
				mov [rsp + frame.view + d3d.D3d12VertexBufferView.gpu_addr], rax
				mov eax, [rsi + D3d12DrawPncDesc.num_verts]
				imul eax, 36
				mov [rsp + frame.view + d3d.D3d12VertexBufferView.size_in_bytes], eax
				mov dword [rsp + frame.view + d3d.D3d12VertexBufferView.stride_in_bytes], 36
				mov rcx, rbx
				xor edx, edx
				mov r8d, 1
				lea r9, [rsp + frame.view]
				mov rax, [rcx]
				call [rax + d3d.ID3D12CL_IA_SET_VB] // advise:contract cb_d12w

				mov rcx, [rsi + D3d12DrawPncDesc.ib_res]
				mov rax, [rcx]
				call [rax + d3d.ID3D12RES_GET_GPU_ADDR] // advise:contract cb_d12w
				mov [rsp + frame.view + d3d.D3d12IndexBufferView.gpu_addr], rax
				mov eax, [rsi + D3d12DrawPncDesc.num_indices]
				shl eax, 1
				mov [rsp + frame.view + d3d.D3d12IndexBufferView.size_in_bytes], eax
				mov dword [rsp + frame.view + d3d.D3d12IndexBufferView.format], dxgi.DXGI_FORMAT_R16_UINT
				mov rcx, rbx
				lea rdx, [rsp + frame.view]
				mov rax, [rcx]
				call [rax + d3d.ID3D12CL_IA_SET_IB] // advise:contract cb_d12w

				mov rcx, rbx
				mov edx, [rsi + D3d12DrawPncDesc.num_indices]
				mov r8d, 1
				xor r9d, r9d
				mov qword [rsp + 32], 0
				mov qword [rsp + 40], 0
				mov rax, [rcx]
				call [rax + d3d.ID3D12CL_DRAW_INDEXED] // advise:contract cb_d12w
			end
			ret

			// end_frame(rcx=D3d12Ctx*, rdx=const D3d12EndFrameDesc*)
		end_frame:
			frame save rbx, rsi, rdi, r12, outargs 64, locals(dst_loc: u8[64], src_loc: u8[48]), align 16
				mov rbx, rcx
				mov rsi, rdx
				mov rdi, [rbx + D3d12Ctx.rtv0]
				cmp qword [rsi + D3d12EndFrameDesc.back_idx], 0
				je .ef_rt
				mov rdi, [rbx + D3d12Ctx.rtv1]
			.ef_rt:
				mov r12, [rbx + D3d12Ctx.cmdlist]
				cmp qword [rsi + D3d12EndFrameDesc.rb_res], 0
				je .ef_to_pres

				mov rcx, r12
				mov rdx, rdi
				mov r8d, d3d.D3D12_RESOURCE_STATE_RENDER_TARGET
				mov r9d, d3d.D3D12_RESOURCE_STATE_COPY_SOURCE
				call d12rt.transition_resource

				lea rcx, [rsp + frame.dst_loc]
				mov edx, frame.LOCALS
				call _d12w_zero

				mov rax, [rsi + D3d12EndFrameDesc.rb_res]
				mov [rsp + frame.dst_loc + d3d.D3d12TexCopyLoc.resource], rax
				mov dword [rsp + frame.dst_loc + d3d.D3d12TexCopyLoc.type], d3d.D3D12_TEXTURE_COPY_TYPE_PLACED_FOOTPRINT
				mov dword [rsp + frame.dst_loc + d3d.D3d12TexCopyLoc.format], dxgi.DXGI_FORMAT_R8G8B8A8_UNORM
				mov eax, [rbx + D3d12Ctx.width]
				mov [rsp + frame.dst_loc + d3d.D3d12TexCopyLoc.width], eax
				mov eax, [rbx + D3d12Ctx.height]
				mov [rsp + frame.dst_loc + d3d.D3d12TexCopyLoc.height], eax
				mov dword [rsp + frame.dst_loc + d3d.D3d12TexCopyLoc.depth], 1
				mov eax, [rsi + D3d12EndFrameDesc.row_pitch]
				mov [rsp + frame.dst_loc + d3d.D3d12TexCopyLoc.row_pitch], eax
				mov [rsp + frame.src_loc + d3d.D3d12TexCopyLoc.resource], rdi

				mov rcx, r12
				lea rdx, [rsp + frame.dst_loc]
				xor r8d, r8d
				xor r9d, r9d
				mov qword [rsp + 32], 0
				lea rax, [rsp + frame.src_loc]
				mov [rsp + 40], rax
				mov qword [rsp + 48], 0
				mov rax, [rcx]
				call [rax + d3d.ID3D12CL_COPY_TEX_REGION] // advise:contract cb_d12w

				mov rcx, r12
				mov rdx, rdi
				mov r8d, d3d.D3D12_RESOURCE_STATE_COPY_SOURCE
				mov r9d, d3d.D3D12_RESOURCE_STATE_PRESENT
				call d12rt.transition_resource
				jmp .ef_close

			.ef_to_pres:
				mov rcx, r12
				mov rdx, rdi
				mov r8d, d3d.D3D12_RESOURCE_STATE_RENDER_TARGET
				mov r9d, d3d.D3D12_RESOURCE_STATE_PRESENT
				call d12rt.transition_resource

			.ef_close:
				mov rcx, r12
				mov rax, [rcx]
				call [rax + d3d.ID3D12CL_CLOSE] // advise:contract cb_d12w

				mov [rsp + frame.dst_loc], r12
				mov rcx, [rbx + D3d12Ctx.queue]
				mov edx, 1
				lea r8, [rsp + frame.dst_loc]
				mov rax, [rcx]
				call [rax + d3d.ID3D12CQ_EXEC_CMD_LISTS] // advise:contract cb_d12w

				mov rcx, [rbx + D3d12Ctx.swapchain]
				xor edx, edx
				cmp qword [rsi + D3d12EndFrameDesc.rb_res], 0
				sete dl
				xor r8d, r8d
				mov rax, [rcx]
				call [rax + dxgi.IDXGISWAPCHAIN3_PRESENT] // advise:contract cb_d12w

				mov r8, [rbx + D3d12Ctx.fence_val]
				inc r8
				mov [rbx + D3d12Ctx.fence_val], r8
				mov rcx, [rbx + D3d12Ctx.queue]
				mov rdx, [rbx + D3d12Ctx.fence]
				mov r9, [rbx + D3d12Ctx.fence_ev]
				mov rax, [rsi + D3d12EndFrameDesc.wait_event_fn]
				mov [rsp + 32], rax
				call d12rt.fence_sync
			end
			ret

		end

	end

	// ---- Composable PE32+ Import Regions for d3d12.dll, dxgi.dll & d3dcompiler_47.dll ----
	dll_import d3d12, "d3d12.dll"
		D3D12CreateDevice
		D3D12SerializeRootSignature
	end

	dll_import dxgi, "dxgi.dll"
		CreateDXGIFactory1
	end

	dll_import d3dc, "d3dcompiler_47.dll"
		D3DCompile
	end

	region iat, align=8
		emit d3d12_iat
		emit dxgi_iat
		emit d3dc_iat
	end

	region idt, align=4
		emit d3d12_idt
		emit dxgi_idt
		emit d3dc_idt
	end

	region rdata, align=8
		emit d3d12_rdata
		emit dxgi_rdata
		emit d3dc_rdata
	s_d12_pos: cstr "POSITION"
	s_d12_nrm: cstr "NORMAL"
	s_d12_col: cstr "COLOR"
	end
