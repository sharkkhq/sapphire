// Sapphire Standard Library — Layer 0: Direct3D 12 Constants, Structs & COM Vtables
// Emits 0 bytes on import. Zero dependencies.
// Verified byte-for-byte against Windows 11 SDK 10.0.26100.0 (AArch64 / x86-64).

module_version 1, 0, 0

// ---- Feature Levels ----
D3D_FEATURE_LEVEL_11_0 = 0xB000
D3D_FEATURE_LEVEL_12_0 = 0xC000
D3D_FEATURE_LEVEL_12_1 = 0xC100

// ---- Command List Types ----
D3D12_COMMAND_LIST_TYPE_DIRECT  = 0 // advise:ignore prefix-stutter
D3D12_COMMAND_LIST_TYPE_COMPUTE = 2 // advise:ignore prefix-stutter
D3D12_COMMAND_LIST_TYPE_COPY    = 3 // advise:ignore prefix-stutter

// ---- Descriptor Heap Types & Flags ----
D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV = 0 // advise:ignore prefix-stutter, enum-opportunity
D3D12_DESCRIPTOR_HEAP_TYPE_SAMPLER     = 1 // advise:ignore prefix-stutter
D3D12_DESCRIPTOR_HEAP_TYPE_RTV         = 2 // advise:ignore prefix-stutter
D3D12_DESCRIPTOR_HEAP_TYPE_DSV         = 3 // advise:ignore prefix-stutter
D3D12_DESCRIPTOR_HEAP_FLAG_NONE        = 0 // advise:ignore prefix-stutter
D3D12_DESCRIPTOR_HEAP_FLAG_SHADER_VIS  = 1 // advise:ignore prefix-stutter

// ---- Root Signature ----
D3D_ROOT_SIGNATURE_VERSION_1_0                               = 1
D3D_ROOT_SIGNATURE_VERSION_1_1                               = 2
D3D12_ROOT_PARAMETER_TYPE_32BIT_CONSTANTS                    = 1     // advise:ignore prefix-stutter
D3D12_ROOT_PARAMETER_TYPE_CBV                                = 2     // advise:ignore prefix-stutter
D3D12_SHADER_VISIBILITY_ALL                                  = 0     // advise:ignore prefix-stutter
D3D12_SHADER_VISIBILITY_VERTEX                               = 1     // advise:ignore prefix-stutter
D3D12_SHADER_VISIBILITY_PIXEL                                = 5     // advise:ignore prefix-stutter
D3D12_ROOT_SIGNATURE_FLAG_NONE                               = 0     // advise:ignore prefix-stutter
D3D12_ROOT_SIGNATURE_FLAG_ALLOW_IA                           = 1     // advise:ignore prefix-stutter
D3D12_ROOT_SIGNATURE_FLAG_CBV_SRV_UAV_HEAP_DIRECTLY_INDEXED  = 0x400 // advise:ignore prefix-stutter
D3D12_ROOT_SIGNATURE_FLAG_SAMPLER_HEAP_DIRECTLY_INDEXED      = 0x800 // advise:ignore prefix-stutter

// ---- Pipeline State Enums ----
D3D12_COLOR_WRITE_ENABLE_ALL = 0x0F // advise:ignore prefix-stutter
D3D12_FILL_MODE_WIREFRAME    = 2    // advise:ignore prefix-stutter
D3D12_FILL_MODE_SOLID        = 3    // advise:ignore prefix-stutter
D3D12_CULL_MODE_NONE         = 1    // advise:ignore prefix-stutter
D3D12_CULL_MODE_FRONT        = 2    // advise:ignore prefix-stutter
D3D12_CULL_MODE_BACK         = 3    // advise:ignore prefix-stutter
D3D12_DEPTH_WRITE_MASK_ZERO  = 0    // advise:ignore prefix-stutter
D3D12_DEPTH_WRITE_MASK_ALL   = 1    // advise:ignore prefix-stutter
D3D12_COMPARISON_FUNC_LESS   = 2    // advise:ignore prefix-stutter
D3D12_COMPARISON_FUNC_LEQUAL = 4    // advise:ignore prefix-stutter

D3D12_INPUT_CLASSIFICATION_PER_VERTEX  = 0 // advise:ignore prefix-stutter
D3D12_PRIMITIVE_TOPOLOGY_TYPE_TRIANGLE = 3 // advise:ignore prefix-stutter
D3D_PRIMITIVE_TOPOLOGY_TRIANGLELIST    = 4

// ---- Heap, Resource & Barrier Enums ----
D3D12_HEAP_TYPE_DEFAULT  = 1 // advise:ignore prefix-stutter
D3D12_HEAP_TYPE_UPLOAD   = 2 // advise:ignore prefix-stutter
D3D12_HEAP_TYPE_READBACK = 3 // advise:ignore prefix-stutter

D3D12_RESOURCE_DIMENSION_BUFFER    = 1 // advise:ignore prefix-stutter
D3D12_RESOURCE_DIMENSION_TEXTURE2D = 3 // advise:ignore prefix-stutter
D3D12_TEXTURE_LAYOUT_UNKNOWN       = 0 // advise:ignore prefix-stutter
D3D12_TEXTURE_LAYOUT_ROW_MAJOR     = 1 // advise:ignore prefix-stutter

D3D12_RESOURCE_FLAG_NONE                    = 0 // advise:ignore prefix-stutter
D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET     = 1 // advise:ignore prefix-stutter
D3D12_RESOURCE_FLAG_ALLOW_DEPTH_STENCIL     = 2 // advise:ignore prefix-stutter
D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS  = 4 // advise:ignore prefix-stutter

D3D12_RESOURCE_STATE_COMMON              = 0     // advise:ignore prefix-stutter
D3D12_RESOURCE_STATE_RENDER_TARGET       = 0x4   // advise:ignore prefix-stutter
D3D12_RESOURCE_STATE_UNORDERED_ACCESS    = 0x8   // advise:ignore prefix-stutter
D3D12_RESOURCE_STATE_DEPTH_WRITE         = 0x10  // advise:ignore prefix-stutter
D3D12_RESOURCE_STATE_ALL_SHADER_RESOURCE = 0xC0  // advise:ignore prefix-stutter
D3D12_RESOURCE_STATE_COPY_DEST           = 0x400 // advise:ignore prefix-stutter
D3D12_RESOURCE_STATE_COPY_SOURCE         = 0x800 // advise:ignore prefix-stutter
D3D12_RESOURCE_STATE_GENERIC_READ        = 0xAC3 // advise:ignore prefix-stutter
D3D12_RESOURCE_STATE_PRESENT             = 0     // advise:ignore prefix-stutter

D3D12_RESOURCE_BARRIER_TYPE_TRANSITION  = 0          // advise:ignore prefix-stutter
D3D12_RESOURCE_BARRIER_ALL_SUBRESOURCES = 0xFFFFFFFF // advise:ignore prefix-stutter

D3D12_CLEAR_FLAG_DEPTH        = 1 // advise:ignore prefix-stutter
D3D12_DSV_DIMENSION_TEXTURE2D = 3 // advise:ignore prefix-stutter

D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX = 0 // advise:ignore prefix-stutter
D3D12_TEXTURE_COPY_TYPE_PLACED_FOOTPRINT  = 1 // advise:ignore prefix-stutter

D3D12_TEXTURE_DATA_PITCH_ALIGNMENT = 256 // advise:ignore prefix-stutter

// ---- Struct Layouts (byte-verified against Windows 11 SDK 10.0.26100.0) ----

struct D3d12CommandQueueDesc
	type:      u32
	priority:  i32
	flags:     u32
	node_mask: u32
end
assert D3d12CommandQueueDesc.SIZE == 16

struct D3d12DescriptorHeapDesc
	type:            u32
	num_descriptors: u32
	flags:           u32
	node_mask:       u32
end
assert D3d12DescriptorHeapDesc.SIZE == 16

struct D3d12RootParameterCbv
	param_type:      u32
	_pad0:           u32
	shader_register: u32
	register_space:  u32
	_pad1:           u64
	visibility:      u32
	_pad2:           u32
end
assert D3d12RootParameterCbv.SIZE == 32

struct D3d12RootSignatureDesc
	num_params:          u32
	_pad0:               u32
	params_ptr:          u64
	num_static_samplers: u32
	_pad1:               u32
	static_samplers_ptr: u64
	flags:               u32
	_pad2:               u32
end
assert D3d12RootSignatureDesc.SIZE == 40

struct D3d12InputElementDesc
	semantic_name:  u64
	semantic_index: u32
	format:         u32
	input_slot:     u32
	byte_offset:    u32
	slot_class:     u32
	step_rate:      u32
end
assert D3d12InputElementDesc.SIZE == 32

struct D3d12HeapProperties
	type:                 u32
	cpu_page_property:    u32
	memory_pool_pref:     u32
	creation_node_mask:   u32
	visible_node_mask:    u32
end
assert D3d12HeapProperties.SIZE == 20

struct D3d12ResourceDesc
	dimension:          u32
	_pad0:              u32
	alignment:          u64
	width:              u64
	height:             u32
	depth_or_array:     u16
	mip_levels:         u16
	format:             u32
	sample_count:       u32
	sample_quality:     u32
	layout:             u32
	flags:              u32
	_pad1:              u32
end
assert D3d12ResourceDesc.SIZE == 56
assert D3d12ResourceDesc.width == 16
assert D3d12ResourceDesc.format == 32
assert D3d12ResourceDesc.flags == 48

struct D3d12ClearValue
	format: u32
	c0:     f32       // r or depth
	c1:     f32       // g or stencil
	c2:     f32       // b
	c3:     f32       // a
end
assert D3d12ClearValue.SIZE == 20

struct D3d12ResourceBarrier
	type:         u32
	flags:        u32
	resource:     u64
	subresource:  u32
	state_before: u32
	state_after:  u32
	_pad0:        u32
end
assert D3d12ResourceBarrier.SIZE == 32

struct D3d12VertexBufferView
	gpu_addr:        u64
	size_in_bytes:   u32
	stride_in_bytes: u32
end
assert D3d12VertexBufferView.SIZE == 16

struct D3d12IndexBufferView
	gpu_addr:      u64
	size_in_bytes: u32
	format:        u32
end
assert D3d12IndexBufferView.SIZE == 16

struct D3d12Viewport
	top_left_x: f32
	top_left_y: f32
	width:      f32
	height:     f32
	min_depth:  f32
	max_depth:  f32
end
assert D3d12Viewport.SIZE == 24

struct D3d12DsvDesc
	format:        u32
	view_dim:      u32
	flags:         u32
	mip_slice:     u32
	_pad0:         u64
end
assert D3d12DsvDesc.SIZE == 24

struct D3d12TexCopyLoc
	resource:  u64      // 0
	type:      u32      // 8
	_pad0:     u32      // 12
	offset:    u64      // 16 (or subresource_index u32 at 16)
	format:    u32      // 24
	width:     u32      // 28
	height:    u32      // 32
	depth:     u32      // 36
	row_pitch: u32      // 40
	_pad1:     u32      // 44
end
assert D3d12TexCopyLoc.SIZE == 48

// Graphics Pipeline State Desc (656 bytes — key verified offsets)
PSO_DESC_SIZE          = 656
PSO_OFF_ROOT_SIG       = 0x000
PSO_OFF_VS_PTR         = 0x008
PSO_OFF_VS_LEN         = 0x010
PSO_OFF_PS_PTR         = 0x018
PSO_OFF_PS_LEN         = 0x020
PSO_OFF_BLEND_RT0_WM   = 0x078 + 0x02C  // 0x0A4 (u8 RenderTargetWriteMask)
PSO_OFF_SAMPLE_MASK    = 0x1C0          // u32
PSO_OFF_RAST_FILL      = 0x1C4          // u32
PSO_OFF_RAST_CULL      = 0x1C8          // u32
PSO_OFF_RAST_CCW       = 0x1CC          // u32 (BOOL FrontCounterClockwise)
PSO_OFF_RAST_DCLIP     = 0x1DC          // u32 (BOOL DepthClipEnable)
PSO_OFF_DS_ENABLE      = 0x1F0          // u32 (BOOL DepthEnable)
PSO_OFF_DS_WMASK       = 0x1F4          // u32 (DepthWriteMask)
PSO_OFF_DS_FUNC        = 0x1F8          // u32 (DepthFunc)
PSO_OFF_IL_PTR         = 0x228          // u64 pInputElementDescs
PSO_OFF_IL_NUM         = 0x230          // u32 NumElements
PSO_OFF_TOPO_TYPE      = 0x23C          // u32 PrimitiveTopologyType
PSO_OFF_NUM_RTV        = 0x240          // u32 NumRenderTargets
PSO_OFF_RTV0_FMT       = 0x244          // u32 RTVFormats[0]
PSO_OFF_DSV_FMT        = 0x264          // u32 DSVFormat
PSO_OFF_SAMPLE_CNT     = 0x268          // u32 SampleDesc.Count

// ---- COM Vtable Byte Offsets ----

// ID3D10Blob (IID: 8BA5FB08-5195-40e2-AC58-0D989C3A0102)
ID3DBLOB_GET_BUF_PTR  = 0x018
ID3DBLOB_GET_BUF_SIZE = 0x020

// ID3D12Device (IID: 189819f1-1db6-4b57-be54-1821339b85f7)
ID3D12DEV_CREATE_CMD_QUEUE     = 0x040
ID3D12DEV_CREATE_CMD_ALLOC     = 0x048
ID3D12DEV_CREATE_GFX_PSO       = 0x050
ID3D12DEV_CREATE_COMP_PSO      = 0x058
ID3D12DEV_CREATE_CMD_LIST      = 0x060
ID3D12DEV_CREATE_DESC_HEAP     = 0x070
ID3D12DEV_GET_DESC_INC_SIZE    = 0x078
ID3D12DEV_CREATE_ROOT_SIG      = 0x080
ID3D12DEV_CREATE_CBV           = 0x088
ID3D12DEV_CREATE_SRV           = 0x090
ID3D12DEV_CREATE_UAV           = 0x098
ID3D12DEV_CREATE_RTV           = 0x0A0
ID3D12DEV_CREATE_DSV           = 0x0A8
ID3D12DEV_CREATE_SAMPLER       = 0x0B0
ID3D12DEV_CREATE_COMMITTED_RES = 0x0D8
ID3D12DEV_CREATE_FENCE         = 0x120
ID3D12DEV_GET_COPYABLE_FP      = 0x130

// ID3D12CommandQueue (IID: 0ec870a6-5d7e-4c22-8cfc-5baae07616ed)
ID3D12CQ_EXEC_CMD_LISTS = 0x050
ID3D12CQ_SIGNAL         = 0x070

// ID3D12CommandAllocator (IID: 6102dee4-af59-4b09-b999-b44d73f09b24)
ID3D12CA_RESET = 0x040

// ID3D12GraphicsCommandList (IID: 5b160d0f-ac1b-4185-8ba8-b3ae42a5a455)
ID3D12CL_CLOSE                = 0x048
ID3D12CL_RESET                = 0x050
ID3D12CL_DRAW_INDEXED         = 0x068
ID3D12CL_DISPATCH             = 0x070
ID3D12CL_COPY_TEX_REGION      = 0x080
ID3D12CL_IA_SET_TOPO          = 0x0A0
ID3D12CL_RS_SET_VIEWPORTS     = 0x0A8
ID3D12CL_RS_SET_SCISSORS      = 0x0B0
ID3D12CL_SET_PSO              = 0x0C8
ID3D12CL_RESOURCE_BARRIER     = 0x0D0
ID3D12CL_SET_DESC_HEAPS       = 0x0E0
ID3D12CL_SET_COMP_ROOT_SIG    = 0x0E8
ID3D12CL_SET_GFX_ROOT_SIG     = 0x0F0
ID3D12CL_SET_COMP_ROOT_CONSTS = 0x118
ID3D12CL_SET_GFX_ROOT_CONSTS  = 0x120
ID3D12CL_SET_GFX_ROOT_CBV     = 0x130
ID3D12CL_IA_SET_IB            = 0x158
ID3D12CL_IA_SET_VB            = 0x160
ID3D12CL_OM_SET_RT            = 0x170
ID3D12CL_CLEAR_DSV            = 0x178
ID3D12CL_CLEAR_RTV            = 0x180

// ID3D12DescriptorHeap (IID: 8efb471d-616c-4f49-90f7-127bb763fa51)
// Note: MSVC COM struct return passes hidden output pointer in arg1 (rdx on win64_x64, x1 on win64_a64).
ID3D12DH_GET_CPU_START = 0x048
ID3D12DH_GET_GPU_START = 0x050

// ID3D12Resource (IID: 696442be-a72e-4059-bc79-5b5c98040fad)
ID3D12RES_MAP          = 0x040
ID3D12RES_UNMAP        = 0x048
ID3D12RES_GET_GPU_ADDR = 0x058

// ID3D12Fence (IID: 0a753dcf-c4d8-4b91-adf6-be5a60d95a76)
ID3D12FENCE_GET_COMPLETED = 0x040
ID3D12FENCE_SET_EVENT     = 0x048
