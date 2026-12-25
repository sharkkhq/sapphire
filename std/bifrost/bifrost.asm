// std/bifrost/bifrost.asm — Layer 1/2: Bifrost Core — Portable Bare-Metal Graphics & Compute API
// For high-level Three.js-style scene graphs, PBR, post-processing, animation & UI2D, see Bifrost Ergo (`std/bifrost/ergo.asm`).
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64) + EXE1.
// Zero hidden globals, zero heap allocations, zero artificial caps, 0 bytes emitted on import.
// Caller explicitly places only the regions needed:
//   emit bf.core      (core table/registry/dispatcher + native shader program binding + sim backend + internal mem.text)
//   emit bf.core_only (core table/registry/dispatcher only — hardware drivers omit sim.text)
//   emit bf.compute   (optional compute-specific driver region)
//   emit bf.gfx       (optional 3D graphics driver region)
//   emit bf.swapchain (optional cross-OS zero-copy swapchain region)

module_version 1, 0, 0

import "types.asm" as bt
import "core.asm" as core
import "drivers/sim.asm" as sim
import "swapchain.asm" as sw

// ---- Zero-Byte Prefix-Free Re-Exports of Portable Types, Enums & Constants ----
alias OK = bt.OK
alias ERR_INVALID = bt.ERR_INVALID
alias ERR_OOM = bt.ERR_OOM
alias ERR_NO_DEVICE = bt.ERR_NO_DEVICE
alias ERR_IO = bt.ERR_IO
alias ERR_OVERFLOW = bt.ERR_OVERFLOW
alias ERR_TIMEOUT = bt.ERR_TIMEOUT
alias ERR_LOST = bt.ERR_LOST
alias ERR_OUT_OF_DATE = bt.ERR_OUT_OF_DATE
alias ERR_UNSUPPORTED = bt.ERR_UNSUPPORTED
alias ERR_BUSY = bt.ERR_BUSY
alias ERR_HAZARD = bt.ERR_HAZARD
alias MEM_GPU = bt.MEM_GPU
alias MEM_UPLOAD = bt.MEM_UPLOAD
alias MEM_READBACK = bt.MEM_READBACK
alias MEM_EXPORT = bt.MEM_EXPORT
alias MEM_SHADER = bt.MEM_SHADER
alias MEM_CMD = bt.MEM_CMD
alias MEM_COHERENT = bt.MEM_COHERENT
alias FMT_NONE = bt.FMT_NONE
alias FMT_RGBA8 = bt.FMT_RGBA8
alias FMT_BGRA8 = bt.FMT_BGRA8
alias FMT_RGBA16F = bt.FMT_RGBA16F
alias FMT_RGBA32F = bt.FMT_RGBA32F
alias FMT_R32U = bt.FMT_R32U
alias FMT_D32F = bt.FMT_D32F
alias FMT_R8 = bt.FMT_R8
alias FMT_R32F = bt.FMT_R32F
alias FMT_RG16F = bt.FMT_RG16F
alias FMT_RGBA8_SRGB = bt.FMT_RGBA8_SRGB
alias FMT_RGBA8_SNORM = bt.FMT_RGBA8_SNORM
alias FMT_BC1 = bt.FMT_BC1
alias FMT_BC1_SRGB = bt.FMT_BC1_SRGB
alias FMT_BC3 = bt.FMT_BC3
alias FMT_BC3_SRGB = bt.FMT_BC3_SRGB
alias FMT_BC4 = bt.FMT_BC4
alias FMT_BC5 = bt.FMT_BC5
alias FMT_BC6H_UF16 = bt.FMT_BC6H_UF16
alias FMT_BC7 = bt.FMT_BC7
alias FMT_BC7_SRGB = bt.FMT_BC7_SRGB
alias FMT_ASTC_4X4 = bt.FMT_ASTC_4X4
alias FMT_ASTC_4X4_SRGB = bt.FMT_ASTC_4X4_SRGB
alias FMT_BC2 = bt.FMT_BC2
alias FMT_BC2_SRGB = bt.FMT_BC2_SRGB
alias FMT_BC4_SNORM = bt.FMT_BC4_SNORM
alias FMT_BC5_SNORM = bt.FMT_BC5_SNORM
alias FMT_BC6H_SF16 = bt.FMT_BC6H_SF16
alias FMT_RGB10A2 = bt.FMT_RGB10A2
alias FMT_R11G11B10F = bt.FMT_R11G11B10F
alias BLEND_OPAQUE = bt.BLEND_OPAQUE
alias BLEND_ALPHA = bt.BLEND_ALPHA
alias BLEND_PREMUL = bt.BLEND_PREMUL
alias BLEND_ADDITIVE = bt.BLEND_ADDITIVE
alias CULL_NONE = bt.CULL_NONE
alias CULL_BACK = bt.CULL_BACK
alias CULL_FRONT = bt.CULL_FRONT
alias DEPTH_WRITE_AUTO = bt.DEPTH_WRITE_AUTO
alias DEPTH_WRITE_ON = bt.DEPTH_WRITE_ON
alias DEPTH_WRITE_OFF = bt.DEPTH_WRITE_OFF
alias GFX_FLAG_DEPTH_NO_WRITE = bt.GFX_FLAG_DEPTH_NO_WRITE
alias GFX_FLAG_ALPHA_KILL = bt.GFX_FLAG_ALPHA_KILL
alias GFX_FLAG_VRS_2X1 = bt.GFX_FLAG_VRS_2X1
alias GFX_FLAG_VRS_1X2 = bt.GFX_FLAG_VRS_1X2
alias GFX_FLAG_VRS_2X2 = bt.GFX_FLAG_VRS_2X2
alias GFX_FLAG_NO_RED = bt.GFX_FLAG_NO_RED
alias GFX_FLAG_NO_GREEN = bt.GFX_FLAG_NO_GREEN
alias GFX_FLAG_NO_BLUE = bt.GFX_FLAG_NO_BLUE
alias GFX_FLAG_NO_ALPHA = bt.GFX_FLAG_NO_ALPHA
alias GFX_FLAG_NO_COLOR = bt.GFX_FLAG_NO_COLOR
alias GFX_WIREFRAME = bt.GFX_WIREFRAME
alias GFX_DEPTH_CLAMP = bt.GFX_DEPTH_CLAMP
alias GFX_LINE_WIDTH_SHIFT = bt.GFX_LINE_WIDTH_SHIFT
alias GFX_BLEND1_SHIFT = bt.GFX_BLEND1_SHIFT
alias GFX_BLEND2_SHIFT = bt.GFX_BLEND2_SHIFT
alias GFX_BLEND3_SHIFT = bt.GFX_BLEND3_SHIFT
alias GFX_BLEND_BITS = bt.GFX_BLEND_BITS
alias GFX_EQUATION_SHIFT = bt.GFX_EQUATION_SHIFT
alias GFX_EQUATION_BITS = bt.GFX_EQUATION_BITS
alias GFX_EQUATION_MIN = bt.GFX_EQUATION_MIN
alias GFX_EQUATION_MAX = bt.GFX_EQUATION_MAX
alias GFX_EQUATION_SUBTRACT = bt.GFX_EQUATION_SUBTRACT
alias GFX_EQUATION_REVERSE_SUBTRACT = bt.GFX_EQUATION_REVERSE_SUBTRACT
alias GFX_FLAG_CUSTOM_BLEND = bt.GFX_FLAG_CUSTOM_BLEND
alias GFX_FLAG_LOGIC = bt.GFX_FLAG_LOGIC
alias GFX_FLAG_SLOT_BLEND = bt.GFX_FLAG_SLOT_BLEND
alias FACTOR_ZERO = bt.FACTOR_ZERO
alias FACTOR_ONE = bt.FACTOR_ONE
alias FACTOR_SRC_COLOR = bt.FACTOR_SRC_COLOR
alias FACTOR_ONE_MINUS_SRC_COLOR = bt.FACTOR_ONE_MINUS_SRC_COLOR
alias FACTOR_SRC_ALPHA = bt.FACTOR_SRC_ALPHA
alias FACTOR_ONE_MINUS_SRC_ALPHA = bt.FACTOR_ONE_MINUS_SRC_ALPHA
alias FACTOR_DST_ALPHA = bt.FACTOR_DST_ALPHA
alias FACTOR_ONE_MINUS_DST_ALPHA = bt.FACTOR_ONE_MINUS_DST_ALPHA
alias FACTOR_DST_COLOR = bt.FACTOR_DST_COLOR
alias FACTOR_ONE_MINUS_DST_COLOR = bt.FACTOR_ONE_MINUS_DST_COLOR
alias FACTOR_SRC_ALPHA_SATURATE = bt.FACTOR_SRC_ALPHA_SATURATE
alias FACTOR_CONSTANT_COLOR = bt.FACTOR_CONSTANT_COLOR
alias FACTOR_ONE_MINUS_CONSTANT_COLOR = bt.FACTOR_ONE_MINUS_CONSTANT_COLOR
alias FACTOR_CONSTANT_ALPHA = bt.FACTOR_CONSTANT_ALPHA
alias FACTOR_ONE_MINUS_CONSTANT_ALPHA = bt.FACTOR_ONE_MINUS_CONSTANT_ALPHA
alias COMBINE_ADD = bt.COMBINE_ADD
alias COMBINE_SUBTRACT = bt.COMBINE_SUBTRACT
alias COMBINE_MIN = bt.COMBINE_MIN
alias COMBINE_MAX = bt.COMBINE_MAX
alias COMBINE_REVERSE_SUBTRACT = bt.COMBINE_REVERSE_SUBTRACT
alias COMBINE_SHIFT = bt.COMBINE_SHIFT
alias DEST_FACTOR_SHIFT = bt.DEST_FACTOR_SHIFT
alias ALPHA_SHIFT = bt.ALPHA_SHIFT
alias LOGIC_CLEAR = bt.LOGIC_CLEAR
alias LOGIC_NOR = bt.LOGIC_NOR
alias LOGIC_AND_INVERTED = bt.LOGIC_AND_INVERTED
alias LOGIC_COPY_INVERTED = bt.LOGIC_COPY_INVERTED
alias LOGIC_AND_REVERSE = bt.LOGIC_AND_REVERSE
alias LOGIC_INVERT = bt.LOGIC_INVERT
alias LOGIC_XOR = bt.LOGIC_XOR
alias LOGIC_NAND = bt.LOGIC_NAND
alias LOGIC_AND = bt.LOGIC_AND
alias LOGIC_EQUIVALENT = bt.LOGIC_EQUIVALENT
alias LOGIC_NO_OP = bt.LOGIC_NO_OP
alias LOGIC_OR_INVERTED = bt.LOGIC_OR_INVERTED
alias LOGIC_COPY = bt.LOGIC_COPY
alias LOGIC_OR_REVERSE = bt.LOGIC_OR_REVERSE
alias LOGIC_OR = bt.LOGIC_OR
alias LOGIC_SET = bt.LOGIC_SET
alias IDX_NONE = bt.IDX_NONE
alias IDX_U16 = bt.IDX_U16
alias IDX_U32 = bt.IDX_U32
alias IDX_U8 = bt.IDX_U8
alias WRAP_REPEAT = bt.WRAP_REPEAT
alias WRAP_CLAMP = bt.WRAP_CLAMP
alias WRAP_MIRROR = bt.WRAP_MIRROR
alias WRAP_BORDER = bt.WRAP_BORDER
alias WRAP_V_SHIFT = bt.WRAP_V_SHIFT
alias WRAP_BORDER_SHIFT = bt.WRAP_BORDER_SHIFT
alias WRAP_LOD_RANGE = bt.WRAP_LOD_RANGE
alias WRAP_MIN_LOD_SHIFT = bt.WRAP_MIN_LOD_SHIFT
alias WRAP_MAX_LOD_SHIFT = bt.WRAP_MAX_LOD_SHIFT
alias BORDER_TRANSPARENT_BLACK = bt.BORDER_TRANSPARENT_BLACK
alias BORDER_OPAQUE_BLACK = bt.BORDER_OPAQUE_BLACK
alias BORDER_OPAQUE_WHITE = bt.BORDER_OPAQUE_WHITE
alias FILTER_LOD_BIAS_SHIFT = bt.FILTER_LOD_BIAS_SHIFT
alias FILTER_COMPARE_SHIFT = bt.FILTER_COMPARE_SHIFT
alias FILTER_COMPARE_NEVER = bt.FILTER_COMPARE_NEVER
alias FILTER_COMPARE_LESS = bt.FILTER_COMPARE_LESS
alias FILTER_COMPARE_EQUAL = bt.FILTER_COMPARE_EQUAL
alias FILTER_COMPARE_LEQUAL = bt.FILTER_COMPARE_LEQUAL
alias FILTER_COMPARE_GREATER = bt.FILTER_COMPARE_GREATER
alias FILTER_COMPARE_NOT_EQUAL = bt.FILTER_COMPARE_NOT_EQUAL
alias FILTER_COMPARE_GEQUAL = bt.FILTER_COMPARE_GEQUAL
alias FILTER_COMPARE_ALWAYS = bt.FILTER_COMPARE_ALWAYS
alias FILTER_NEAREST = bt.FILTER_NEAREST
alias FILTER_LINEAR = bt.FILTER_LINEAR
alias FILTER_MIP_NONE = bt.FILTER_MIP_NONE
alias FILTER_MIP_NEAREST = bt.FILTER_MIP_NEAREST
alias FILTER_MIP_LINEAR = bt.FILTER_MIP_LINEAR
alias FILTER_ANISO_2X = bt.FILTER_ANISO_2X
alias FILTER_ANISO_4X = bt.FILTER_ANISO_4X
alias FILTER_ANISO_8X = bt.FILTER_ANISO_8X
alias FILTER_ANISO_16X = bt.FILTER_ANISO_16X
alias FILTER_MAG_NEAREST = bt.FILTER_MAG_NEAREST
alias FILTER_MAG_LINEAR = bt.FILTER_MAG_LINEAR
alias FILTER_NEAREST_MIPMAP_NEAREST = bt.FILTER_NEAREST_MIPMAP_NEAREST
alias FILTER_LINEAR_MIPMAP_NEAREST = bt.FILTER_LINEAR_MIPMAP_NEAREST
alias FILTER_NEAREST_MIPMAP_LINEAR = bt.FILTER_NEAREST_MIPMAP_LINEAR
alias FILTER_LINEAR_MIPMAP_LINEAR = bt.FILTER_LINEAR_MIPMAP_LINEAR
alias MIP_LEVELS_AUTO = bt.MIP_LEVELS_AUTO
alias MIP_LAYOUT_LINEAR = bt.MIP_LAYOUT_LINEAR
alias MIP_LAYOUT_AMD_SW4KB_S = bt.MIP_LAYOUT_AMD_SW4KB_S
alias MIP_LAYOUT_ADRENO_LIN = bt.MIP_LAYOUT_ADRENO_LIN
alias LOAD_KEEP = bt.LOAD_KEEP
alias LOAD_CLEAR = bt.LOAD_CLEAR
alias LOAD_DISCARD = bt.LOAD_DISCARD
alias STORE_KEEP = bt.STORE_KEEP
alias STORE_DISCARD = bt.STORE_DISCARD
alias QUEUE_GFX = bt.QUEUE_GFX
alias QUEUE_COMPUTE = bt.QUEUE_COMPUTE
alias STAGE_VERTEX = bt.STAGE_VERTEX
alias STAGE_FRAGMENT = bt.STAGE_FRAGMENT
alias STAGE_COMPUTE = bt.STAGE_COMPUTE
alias STAGE_ALL_GFX = bt.STAGE_ALL_GFX
alias STAGE_ALL = bt.STAGE_ALL
alias STAGE_VS_BUF = bt.STAGE_VS_BUF
alias BARRIER_COMPUTE = bt.BARRIER_COMPUTE
alias BARRIER_TO_GFX = bt.BARRIER_TO_GFX
alias BARRIER_TO_INDIRECT = bt.BARRIER_TO_INDIRECT
alias BARRIER_TO_COMPUTE = bt.BARRIER_TO_COMPUTE
alias BARRIER_GFX = bt.BARRIER_GFX
alias BARRIER_TO_HOST = bt.BARRIER_TO_HOST
alias BARRIER_ALL = bt.BARRIER_ALL
alias POWER_HIGH = bt.POWER_HIGH
alias POWER_LOW = bt.POWER_LOW
alias POWER_ANY = bt.POWER_ANY
alias PRESENT_MAILBOX = bt.PRESENT_MAILBOX
alias PRESENT_FIFO = bt.PRESENT_FIFO
alias PRESENT_IMMEDIATE = bt.PRESENT_IMMEDIATE
alias BACKEND_AUTO = bt.BACKEND_AUTO
alias BACKEND_SIM = bt.BACKEND_SIM
alias BACKEND_AMD = bt.BACKEND_AMD
alias BACKEND_INTEL = bt.BACKEND_INTEL
alias BACKEND_NVIDIA = bt.BACKEND_NVIDIA
alias BACKEND_ADRENO = bt.BACKEND_ADRENO
alias BACKEND_METAL = bt.BACKEND_METAL
alias BACKEND_FALLBACK = bt.BACKEND_FALLBACK
alias BACKEND_CPU = bt.BACKEND_CPU
alias BACKEND_CUSTOM = bt.BACKEND_CUSTOM
alias PROG_NATIVE = bt.PROG_NATIVE
alias PROG_SHADER_IR = bt.PROG_SHADER_IR
alias PROG_SHADER_IR2 = bt.PROG_SHADER_IR2
alias PROG_BUNDLE = bt.PROG_BUNDLE
alias CAP_SW_EXEC = bt.CAP_SW_EXEC
alias CAP_GFX = bt.CAP_GFX
alias CAP_DRAW_INDIRECT = bt.CAP_DRAW_INDIRECT
alias CAP_DISPATCH_INDIRECT = bt.CAP_DISPATCH_INDIRECT
alias CAP_DEVICE_DRAW_COUNT = bt.CAP_DEVICE_DRAW_COUNT
alias CAP_INDEXED = bt.CAP_INDEXED
alias CAP_INDEX_U8 = bt.CAP_INDEX_U8
alias CAP_VRS = bt.CAP_VRS
alias CAP_COLOR_MASK = bt.CAP_COLOR_MASK
alias CAP_INDEPENDENT_BLEND = bt.CAP_INDEPENDENT_BLEND
alias CAP_BLEND_EQUATIONS = bt.CAP_BLEND_EQUATIONS
alias CAP_CUSTOM_BLEND = bt.CAP_CUSTOM_BLEND
alias CAP_LOGIC = bt.CAP_LOGIC
alias CAP_SLOT_BLEND = bt.CAP_SLOT_BLEND
alias CAP_RASTER_MODES = bt.CAP_RASTER_MODES
alias CAP_SAMPLER_STATE = bt.CAP_SAMPLER_STATE
alias CAP_BCN = bt.CAP_BCN
alias CAP_ASTC = bt.CAP_ASTC
alias CAP_HOST_WC = bt.CAP_HOST_WC
alias DEV_FLAG_VALIDATE_PM4 = bt.DEV_FLAG_VALIDATE_PM4
alias DEV_FLAG_REQUIRE_GFX = bt.DEV_FLAG_REQUIRE_GFX
alias DEV_FLAG_REQUIRE_MRT = bt.DEV_FLAG_REQUIRE_MRT
alias DEV_FLAG_DETERMINISTIC = bt.DEV_FLAG_DETERMINISTIC
alias ISA_NONE = bt.ISA_NONE
alias ISA_CPU_SSE2 = bt.ISA_CPU_SSE2
alias ISA_CPU_AVX2 = bt.ISA_CPU_AVX2
alias ISA_CPU_NEON = bt.ISA_CPU_NEON
alias ISA_SHADER_IR = bt.ISA_SHADER_IR
alias ISA_AMD_RDNA2 = bt.ISA_AMD_RDNA2
alias ISA_AMD_RDNA3 = bt.ISA_AMD_RDNA3
alias ISA_ADRENO_A7XX = bt.ISA_ADRENO_A7XX
alias ISA_APPLE_MSL = bt.ISA_APPLE_MSL
alias ISA_INTEL_GEN9 = bt.ISA_INTEL_GEN9
alias ISA_INTEL_GEN12 = bt.ISA_INTEL_GEN12
alias ISA_INTEL_XE = bt.ISA_INTEL_XE
alias ISA_INTEL_XE2 = bt.ISA_INTEL_XE2
alias ISA_NVIDIA_SM70 = bt.ISA_NVIDIA_SM70
alias ISA_NVIDIA_SM80 = bt.ISA_NVIDIA_SM80
alias SWAPCHAIN_DMABUF = bt.SWAPCHAIN_DMABUF
alias CMD_FLAG_HAS_GFX = bt.CMD_FLAG_HAS_GFX
alias CMD_FLAG_HAS_COMPUTE = bt.CMD_FLAG_HAS_COMPUTE
alias CMD_FLAG_HAS_CS_INDIRECT = bt.CMD_FLAG_HAS_CS_INDIRECT
alias COPY_BUF_TO_BUF = bt.COPY_BUF_TO_BUF
alias COPY_BUF_TO_TEX = bt.COPY_BUF_TO_TEX
alias COPY_TEX_TO_BUF = bt.COPY_TEX_TO_BUF
alias COPY_FILL_U32 = bt.COPY_FILL_U32
alias Handle = bt.Handle
alias Viewport = bt.Viewport
alias Rect = bt.Rect
alias Adapter = bt.Adapter
alias Caps = bt.Caps
alias Slab = bt.Slab
alias Buffer = bt.Buffer
alias BufferDesc = bt.BufferDesc
alias Texture = bt.Texture
alias TextureDesc = bt.TextureDesc
alias Program = bt.Program
alias ProgramEntry = bt.ProgramEntry
alias ComputeDesc = bt.ComputeDesc
alias GfxDesc = bt.GfxDesc
alias GfxBlendDesc = bt.GfxBlendDesc
alias Attach = bt.Attach
alias Pass = bt.Pass
alias Draw = bt.Draw
alias IndirectDrawCmd = bt.IndirectDrawCmd
alias IndirectDraw = bt.IndirectDraw
alias Dispatch = bt.Dispatch
alias Copy = bt.Copy
alias Fence = bt.Fence
alias Submit = bt.Submit
alias Cmd = bt.Cmd
alias Backbuffer = bt.Backbuffer
alias SwapSlot = bt.SwapSlot
alias SwapchainDesc = bt.SwapchainDesc
alias Swapchain = bt.Swapchain
alias DeviceDesc = bt.DeviceDesc
alias DriverOps = bt.DriverOps
alias Device = bt.Device
alias ResSlot = bt.ResSlot
alias ResTable = bt.ResTable
alias DriverEntry = bt.DriverEntry
alias DriverRegistry = bt.DriverRegistry
alias TEX_SLOT_STRIDE = bt.TEX_SLOT_STRIDE
alias TexBinding = bt.TexBinding
alias FormatInfo = bt.FormatInfo
alias MipLayout = bt.MipLayout
alias TexMipUpload = bt.TexMipUpload
alias DARWIN_CTX_MAGIC = bt.DARWIN_CTX_MAGIC
alias DarwinCtx = bt.DarwinCtx

// Plain .asm enums are not modeled by Hydro's interop scanner; guard enum re-exports so
// single-import Hydro facades skip them while Sapphire & Sapphire-assembled .hydro see them.
BF_REEXPORT_ENUMS = 1
if_const BF_REEXPORT_ENUMS
	alias Status = bt.Status
	alias Mem = bt.Mem
	alias Format = bt.Format
	alias Blend = bt.Blend
	alias Cull = bt.Cull
	alias Front = bt.Front
	alias Compare = bt.Compare
	alias DepthWrite = bt.DepthWrite
	alias GfxFlags = bt.GfxFlags
	alias Topology = bt.Topology
	alias IndexType = bt.IndexType
	alias Filter = bt.Filter
	alias Wrap = bt.Wrap
	alias Load = bt.Load
	alias Store = bt.Store
	alias Queue = bt.Queue
	alias Stage = bt.Stage
	alias Barrier = bt.Barrier
	alias Power = bt.Power
	alias PresentMode = bt.PresentMode
	alias BackendKind = bt.BackendKind
	alias ProgramKind = bt.ProgramKind
	alias CapFlags = bt.CapFlags
	alias DeviceFlags = bt.DeviceFlags
	alias IsaId = bt.IsaId
	alias SwapchainFlags = bt.SwapchainFlags
	alias ResKind = bt.ResKind
	alias CmdState = bt.CmdState
	alias SwapSlotState = bt.SwapSlotState
	alias CopyKind = bt.CopyKind
end

// ---- Zero-Byte Prefix-Free Re-Exports of Core Functions ----
alias format_info        = core.format_info
alias format_usage       = core.format_usage
alias USAGE_SAMPLE = bt.USAGE_SAMPLE
alias USAGE_LINEAR = bt.USAGE_LINEAR
alias USAGE_COLOR = bt.USAGE_COLOR
alias USAGE_DEPTH = bt.USAGE_DEPTH
alias copy_wc_to_wb      = core.copy_wc_to_wb
alias calc_mip_levels    = core.calc_mip_levels
alias resolve_mip_levels = core.resolve_mip_levels
alias tex_mip_layout     = core.tex_mip_layout
alias upload_tex_mip     = core.upload_tex_mip
alias slice_buffer       = core.slice_buffer
alias table_init        = core.table_init
alias table_alloc       = core.table_alloc
alias table_get         = core.table_get
alias table_free        = core.table_free
alias registry_init     = core.registry_init
alias registry_add      = core.registry_add
alias registry_find     = core.registry_find
alias bind_programs     = core.bind_programs
alias resolve_program   = core.resolve_program
alias pack_clear_color  = core.pack_clear_color
alias binding_stride    = core.binding_stride
alias write_tex_table   = core.write_tex_table

alias open_ops          = core.open_ops
alias close             = core.close
alias caps              = core.caps
alias alloc_slab        = core.alloc_slab
alias free_slab         = core.free_slab
alias sync_host         = core.sync_host
alias new_buffer        = core.new_buffer
alias free_buffer       = core.free_buffer
alias new_texture       = core.new_texture
alias free_texture      = core.free_texture
alias new_compute       = core.new_compute
alias new_gfx           = core.new_gfx
alias free_pipeline     = core.free_pipeline
alias begin             = core.begin
alias finish            = core.finish
alias bind              = core.bind
alias constants         = core.constants
alias begin_pass        = core.begin_pass
alias viewport          = core.viewport
alias scissor           = core.scissor
alias draw              = core.draw
alias draw_indirect     = core.draw_indirect
alias end_pass          = core.end_pass
alias dispatch          = core.dispatch
alias dispatch_indirect = core.dispatch_indirect
alias copy              = core.copy
alias barrier           = core.barrier
alias timestamp         = core.timestamp
alias submit            = core.submit
alias submit_batch      = core.submit_batch
alias wait              = core.wait
alias poll              = core.poll

alias new_swapchain     = sw.new_swapchain
alias set_presenter     = sw.set_presenter
alias drain             = sw.drain
alias acquire           = sw.acquire
alias present           = sw.present
alias resize            = sw.resize
alias free_swapchain    = sw.free_swapchain

// ---- High-Level Device Open (Selects DriverOps by desc.kind / override / AUTO) ----

// hydro: function open(dev: *bt.Device, desc: *const bt.DeviceDesc): i32
contract open
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 320
	stack_net 0
end

// hydro: function open_with_registry(dev: *bt.Device, desc: *const bt.DeviceDesc, reg: *const bt.DriverRegistry): i32
contract open_with_registry
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 384
	stack_net 0
end

region text, align=16

// open(dev, desc) -> Status.OK / -err
// Selection order:
//   1. Explicit desc.driver_ops override (pluggable custom / hardware driver)
//   2. Built-in SIM backend (when kind == SIM or AUTO fallback)
open:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let dev @ abi.s0, desc @ abi.s1, ops_p @ abi.s2
		let t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(dcopy: bt.DeviceDesc), align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a1 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			dev := a0
			desc := a1

			// 1. Caller-supplied DriverOps always wins
			ops_p = mem64[desc + bt.DeviceDesc.driver_ops]
			if ops_p ~= 0 then
				a0 := dev
				a1 := desc
				a2 := ops_p
				invoke core.open_ops
				goto .done
			end

			// 2. SIM or AUTO fallback (hardware drivers plug in via transport/backend in M2..M4)
			t0:32 = mem32[desc + bt.DeviceDesc.kind]
			if t0:32 == bt.BackendKind.SIM then
				goto .use_sim
			end
			if t0:32 == bt.BackendKind.AUTO then
				goto .use_sim
			end
			r0 = bt.Status.UNSUPPORTED
			goto .done

			.use_sim:
			// Carve persistent 256-byte DriverOps at caller mem[0..256) (zero globals, zero stack dangling)
			t0 = mem64[desc + bt.DeviceDesc.mem]
			if t0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			r0 = mem64[desc + bt.DeviceDesc.mem_bytes]
			if r0 <u 256 then
				r0 = bt.Status.OOM
				goto .done
			end
			ops_p := t0
			a0 := ops_p
			invoke sim.get_ops
			addr_stack @a0, frame.dcopy
			a1 := desc
			movi @a2, bt.DeviceDesc.SIZE
			invoke core._copy
			t0 = mem64[desc + bt.DeviceDesc.mem]
			t0 += 256
			addr_stack @a1, frame.dcopy
			mem64[a1 + bt.DeviceDesc.mem] = t0
			r0 = mem64[desc + bt.DeviceDesc.mem_bytes]
			r0 -= 256
			mem64[a1 + bt.DeviceDesc.mem_bytes] = r0
			a0 := dev
			a2 := ops_p
			invoke core.open_ops
			.done:
		end
		ret
	end

// open_with_registry(dev, desc, reg) -> Status.OK / -err
// Resolves desc.kind via open-ended caller-owned DriverRegistry before falling back to open().
open_with_registry:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let dev @ abi.s0, desc @ abi.s1, reg @ abi.s2
		let t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a1 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			dev := a0
			desc := a1
			reg := a2
			if reg ~= 0 then
				t0:32 = mem32[desc + bt.DeviceDesc.kind]
				if t0:32 ~= bt.BackendKind.AUTO then
					a0 := reg
					a1:32 = t0:32
					invoke core.registry_find
					if r0 ~= 0 then
						a2 := r0
						a0 := dev
						a1 := desc
						invoke core.open_ops
						goto .done
					end
				end
			end
			a0 := dev
			a1 := desc
			invoke open
			.done:
		end
		ret
	end


end

// ---- Composable Zero-Overhead Regions ----

region core_only, exec, align=16
	emit_once core.text
end

region core, exec, align=16
	emit_once core.text
	emit_once sim.text
	emit_once text
end

region compute, exec, align=16
end

region gfx, exec, align=16
end

region swapchain, exec, align=16
	emit_once sw.text
end
