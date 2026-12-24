// std/gpu/apple/metal_gfx.asm — Layer 2: Apple Metal 3D Hardware Graphics Runtime (darwin_a64 & darwin_x64)
// Targets: `darwin_a64` (Apple Silicon ARM64) & `darwin_x64` (macOS x86-64).
// Dependencies: Layer 0 (std/gpu/types.asm), Layer 2 (std/gpu/apple/metal_rt.asm).
// Zero hidden mutable globals; 100% PIC; 0 bytes emitted on import; pin-safe (zero r15/x28).
// Provides 2D textures (Shared/Private), CPU upload/readback, RenderPipelineState + DepthStencilState + SamplerState,
// depth-only D32F shadow passes, R32_UINT ID targets, single-draw and multi-draw render passes via objc_msgSend.

module_version 1, 0, 0

import "../types.asm" as gt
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
	mtl_tex:    u64     // +0  id<MTLTexture>
	width:      u32     // +8
	height:     u32     // +12
	fmt:        u32     // +16 MTLPixelFormat
	mip_levels: u32     // +20 mip count (0 or 1 = single mip)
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

// ---- Multi-Draw Render Pass State (64 bytes, caller-owned) ----
struct MetalRenderPass, layout=c
	pool:     u64       // +0  autorelease pool
	cb:       u64       // +8  id<MTLCommandBuffer>
	enc:      u64       // +16 id<MTLRenderCommandEncoder>
	idx_buf:  u64       // +24 id<MTLBuffer> (bound index buffer, nullable)
	idx_type: u32       // +32 0=MTLIndexTypeUInt16, 1=MTLIndexTypeUInt32
	_pad0:    u32       // +36
	ctx:      u64       // +40 MetalCtx*
	pipe:     u64       // +48 MetalGfxPipe*
	_pad1:    u64       // +56
end
assert MetalRenderPass.SIZE == 64

// ---- 3D Render Pass & Draw Descriptor (88 bytes) ----
struct MetalDrawDesc, layout=c
	color_tex:     u64  // +0  MetalTex* (nullable for depth-only D32F shadow passes!)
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

// ---- Synchronous Indexed Draw Parameters (56 bytes) ----
struct MetalIndexedDraw, layout=c
	idx_buf:      u64   // +0  MetalBuf* (required; mtl_buf != 0)
	idx_offset:   u64   // +8  byte offset into idx_buf->mtl_buf
	vb_offset:    u64   // +16 byte offset into desc->vb->mtl_buf
	col_tex1:     u64   // +24 MetalTex* (optional MRT1 color attachment, nullable)
	vs_buf0:      u64   // +32 MetalBuf* (optional VS SSBO binding 0, nullable)
	idx_type:     u32   // +40 0=MTLIndexTypeUInt16, 1=MTLIndexTypeUInt32
	instance_cnt: u32   // +44 instance count (0 treated as 1)
	base_vertex:  i32   // +48 signed baseVertex (NSInteger)
	base_inst:    u32   // +52 unsigned baseInstance (NSUInteger)
end
assert MetalIndexedDraw.SIZE == 56

if_abi darwin

	// ---- Additional Typed ObjC Callback Contracts ----
	contract cb_gfx_6
		callback
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 0
			stack_net 0
		end

		if_arch aarch64
			contract cb_gfx_8
				callback
					inputs    x0, x1, x2, x3, x4, x5, x6, x7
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
				elseif_arch x86_64
					contract cb_gfx_clear_depth
						callback
							inputs    abi.arg0, abi.arg1, xmm0
							outputs   abi.ret0
							clobbers  abi.volatile, flags
							stack_max 0
							stack_net 0
						end
					end

					// ---- Public 3D Runtime Contracts ----
					contract gpu_color_to_mtl_pf
						inputs    abi.arg0
						outputs   abi.ret0
						clobbers  abi.t0, flags
						stack_max 0
						stack_net 0
					end

					contract tex_alloc
						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
						outputs   abi.ret0
						clobbers  abi.volatile, abi.lr, flags
						stack_max 192
						stack_net 0
					end

					contract tex_upload
						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
						outputs   abi.ret0
						clobbers  abi.volatile, abi.lr, flags
						stack_max 192
						stack_net 0
					end

					contract tex_readback
						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
						outputs   abi.ret0
						clobbers  abi.volatile, abi.lr, flags
						stack_max 192
						stack_net 0
					end

					contract sampler_new
						inputs    abi.arg0, abi.arg1, abi.arg2
						outputs   abi.ret0
						clobbers  abi.volatile, abi.lr, flags
						stack_max 192
						stack_net 0
					end

					contract pipe_create
						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
						outputs   abi.ret0
						clobbers  abi.volatile, abi.lr, flags
						stack_max 256
						stack_net 0
					end

					contract draw_sync
						inputs    abi.arg0, abi.arg1, abi.arg2
						outputs   abi.ret0
						clobbers  abi.volatile, abi.lr, flags
						stack_max 256
						stack_net 0
					end

					contract draw_instanced_sync
						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
						outputs   abi.ret0
						clobbers  abi.volatile, abi.lr, flags
						stack_max 256
						stack_net 0
					end

					contract draw_mrt2_sync
						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
						outputs   abi.ret0
						clobbers  abi.volatile, abi.lr, flags
						stack_max 256
						stack_net 0
					end

					contract draw_indexed_sync
						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
						outputs   abi.ret0
						clobbers  abi.volatile, abi.lr, flags
						stack_max 256
						stack_net 0
					end

					contract cmd_begin_pass
						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
						outputs   abi.ret0
						clobbers  abi.volatile, abi.lr, flags
						stack_max 256
						stack_net 0
					end

					contract cmd_bind_index_buf
						inputs    abi.arg0, abi.arg1, abi.arg2
						outputs   abi.ret0
						clobbers  abi.t0, flags
						stack_max 0
						stack_net 0
					end

					contract cmd_draw_fast
						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
						outputs   abi.ret0
						clobbers  abi.volatile, abi.lr, flags
						stack_max 160
						stack_net 0
					end

					contract cmd_end_pass
						inputs    abi.arg0
						outputs   abi.ret0
						clobbers  abi.volatile, abi.lr, flags
						stack_max 128
						stack_net 0
					end

				end

				if_abi darwin_a64

					region text, align=16

					// Portable GPU_COLOR_* -> MTLPixelFormat mapper (passes raw MTLPixelFormat >= 4 through unchanged)
					gpu_color_to_mtl_pf:
						do
							let fmt @ abi.arg0, t0 @ abi.t0, res @ abi.ret0
							movi @t0, gt.GPU_COLOR_NONE
							if fmt == t0 then
								res = 0
								ret
							end
							if fmt == gt.GPU_COLOR_RGBA8 then
								res = MTL_PF_RGBA8_UNORM
								ret
							elseif fmt == gt.GPU_COLOR_BGRA8 then
								res = MTL_PF_BGRA8_UNORM
								ret
							elseif fmt == gt.GPU_COLOR_RGBA16F then
								res = MTL_PF_RGBA16_FLOAT
								ret
							elseif fmt == gt.GPU_COLOR_R32_UINT then
								res = MTL_PF_R32_UINT
								ret
							end
							res := fmt
							ret
						end

					// tex_alloc(x0=MetalCtx*, x1=MetalTex*, x2=w, x3=h, x4=pixel_fmt, x5=usage) -> x0=0 / -1
					tex_alloc:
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

							// Map portable GPU_COLOR_* to MTLPixelFormat if needed
							mov x0, x23
							bl gpu_color_to_mtl_pf
							mov x23, x0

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

							// [desc setUsage:(usage & 0xffff)] + optional [desc setMipmapLevelCount:(usage >> 16)]
							adr x0, _gs_sel_set_usage
							ldr x9, [x25, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x26
							and x2, x24, 0xffff
							ldr x9, [x25, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_3

							lsr x9, x24, 16
							and x9, x9, 0xffff
							cmp x9, 1
							b.ls .mta_mip_ok
							adr x0, _gs_sel_set_mips
							ldr x9, [x25, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x26
							lsr x2, x24, 16
							and x2, x2, 0xffff
							ldr x9, [x25, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_3
						.mta_mip_ok:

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
							lsr x9, x24, 16
							and x9, x9, 0xffff
							cbnz x9, .mta_ml_nz
							mov x9, 1
						.mta_ml_nz:
							str w9, [x20, MetalTex.mip_levels]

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

						// tex_upload(x0=MetalCtx*, x1=MetalTex*, x2=const void* src, x3=bytes_per_row) -> x0=0 / -1
					tex_upload:
						frame save x19..x23, x29, x30, locals(reg: u64[6]), align 16
							mov x19, x0
							mov x20, x1
							mov x21, x2
							mov x22, x3
							ldr x23, [x19, mtl.MetalCtx.procs]

							// MTLRegion { origin=(0,0,0), size=(max(1, w>>mip), max(1, h>>mip), 1) }
							// x22 packs bpr_actual in lo32 and mip_level in hi32!
							lsr x10, x22, 32
							and x10, x10, 0xffff
							str xzr, [sp, frame.reg + 0]
							str xzr, [sp, frame.reg + 8]
							str xzr, [sp, frame.reg + 16]
							ldr w9, [x20, MetalTex.width]
							lsr w9, w9, w10
							cbnz w9, .mtu_mw_ok
							mov w9, 1
						.mtu_mw_ok:
							str x9, [sp, frame.reg + 24]
							ldr w9, [x20, MetalTex.height]
							lsr w9, w9, w10
							cbnz w9, .mtu_mh_ok
							mov w9, 1
						.mtu_mh_ok:
							str x9, [sp, frame.reg + 32]
							mov x9, 1
							str x9, [sp, frame.reg + 40]

							// [tex replaceRegion:reg mipmapLevel:mip withBytes:src bytesPerRow:bpr]
							adr x0, _gs_sel_repl_reg
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							ldr x0, [x20, MetalTex.mtl_tex]
							add x2, sp, frame.reg
							lsr x3, x22, 32
							and x3, x3, 0xffff
							mov x4, x21
							mov w5, w22
							ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract cb_gfx_6
							mov x0, 0
						end
						ret

						// sampler_new(x0=MetalCtx*, x1=bt.Filter flags, x2=bt.Wrap) -> x0=id<MTLSamplerState>
					sampler_new:
						frame save x19..x24, x29, x30, locals(pool: u64), align 16
							mov x19, x0                     // ctx
							mov x20, x1                     // filter_bits
							mov x21, x2                     // wrap_bits
							ldr x23, [x19, mtl.MetalCtx.procs]

							ldr x9, [x23, mtl.MetalProcs.autorelease_pool_push]
							blr x9 // advise:contract mtl.cb_mtl_0
							str x0, [sp, frame.pool]

							adr x0, _gs_cls_sampd
							ldr x9, [x23, mtl.MetalProcs.objc_get_class]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x22, x0
							adr x0, _gs_sel_new
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x22
							ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_2
							cbz x0, .msn_done
							mov x22, x0                     // desc

							// Address mode: wrap&1 ? CLAMP(0) : REPEAT(2)
							mov x24, MTL_ADDR_REPEAT
							tst x21, 1
							b.eq .msn_w_ok
							mov x24, 0
						.msn_w_ok:
							adr x0, _gs_sel_set_saddr
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x22
							mov x2, x24
							ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_3

							adr x0, _gs_sel_set_taddr
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x22
							mov x2, x24
							ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_3

							// minFilter = filter_bits & 1
							adr x0, _gs_sel_set_minf
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x22
							and x2, x20, 1
							ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_3

							// magFilter = (filter_bits & 128) ? ((filter_bits >> 8) & 1) : (filter_bits & 1)
							and x24, x20, 1
							tst x20, 128
							b.eq .msn_mag_ok
							lsr x24, x20, 8
							and x24, x24, 1
						.msn_mag_ok:
							adr x0, _gs_sel_set_magf
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x22
							mov x2, x24
							ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_3

							// mipFilter = (filter_bits >> 2) & 3 (0=NotMipmapped, 1=Nearest, 2=Linear)
							adr x0, _gs_sel_set_mipf
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x22
							lsr x2, x20, 2
							and x2, x2, 3
							ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_3

							// maxAnisotropy = 1 << min((filter_bits >> 4) & 7, 4)
							lsr x9, x20, 4
							and x9, x9, 7
							cmp x9, 4
							b.ls .msn_an_ok
							mov x9, 4
						.msn_an_ok:
							mov x24, 1
							lsl x24, x24, x9
							adr x0, _gs_sel_set_aniso
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x22
							mov x2, x24
							ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_3

							adr x0, _gs_sel_new_samp
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							ldr x0, [x19, mtl.MetalCtx.device]
							mov x2, x22
							ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_3
							mov x24, x0

							ldr x0, [sp, frame.pool]
							ldr x9, [x23, mtl.MetalProcs.autorelease_pool_pop]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x0, x24
						.msn_done:
						end
						ret

						// tex_readback(x0=MetalCtx*, x1=MetalTex*, x2=void* dst, x3=bytes_per_row) -> x0=0 / -1
					tex_readback:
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

						// pipe_create(x0=MetalCtx*, x1=MetalGfxPipe*, x2=vs_msl, x3=fs_msl, x4=color_fmt, x5=depth_fmt) -> x0=0 / -1
					pipe_create:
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

							// sel_utf8 = stringWithUTF8String:, ns_fn = @"sapphire_main"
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

							// Compile FS library & function (optional: null for depth-only D32F shadow pipelines)
							str xzr, [sp, frame.fs_fn]
							str xzr, [x20, MetalGfxPipe.fs_lib]
							cbz x22, .mgp_skip_fs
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
						.mgp_skip_fs:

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

							ldr x2, [sp, frame.fs_fn]
							cbz x2, .mgp_skip_set_ffn
							adr x0, _gs_sel_set_ffn
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x26
							ldr x2, [sp, frame.fs_fn]
							ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_3
						.mgp_skip_set_ffn:

							// [[rpd colorAttachments] objectAtIndexedSubscript:0] setPixelFormat:pf0 (skip for GPU_COLOR_NONE)
							ldr w0, [sp, frame.cfmt]
							movi w9, gt.GPU_COLOR_NONE
							cmp w0, w9
							b.eq .mgp_no_mrt1
							ldr x0, [sp, frame.cfmt]
							and x0, x0, 0xffff
							bl gpu_color_to_mtl_pf
							cbz x0, .mgp_no_mrt1
							mov x27, x0                     // mapped pf0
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
							mov x24, x0                     // ca0
							adr x0, _gs_sel_set_pf
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x24
							mov x2, x27
							ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_3

							// Optional MRT1 colorAttachments[1] if (cfmt >> 16) != 0
							ldr x0, [sp, frame.cfmt]
							lsr x0, x0, 16
							cbz x0, .mgp_no_mrt1
							bl gpu_color_to_mtl_pf
							cbz x0, .mgp_no_mrt1
							mov x27, x0                     // mapped pf1
							adr x0, _gs_sel_idx_sub
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x25
							mov x2, 1
							ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_3
							mov x24, x0
							adr x0, _gs_sel_set_pf
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x24
							mov x2, x27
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

						// draw_mrt2_sync(x0=MetalCtx*, x1=MetalGfxPipe*, x2=const MetalDrawDesc*, x3=MetalTex* color_tex1) -> x0=0 / -1
					draw_mrt2_sync:
						mov x5, x3                          // color_tex1 in x5
						mov x3, 0
						mov x4, 1
						mov x6, 0
						mov x7, 0
						b _mgd_entry

						// draw_indexed_sync(x0=MetalCtx*, x1=MetalGfxPipe*, x2=const MetalDrawDesc*, x3=const MetalIndexedDraw*) -> x0=0 / -1
					draw_indexed_sync:
						cbz x0, .dis_err
						cbz x1, .dis_err
						cbz x2, .dis_err
						cbz x3, .dis_err
						ldr x9, [x3, MetalIndexedDraw.idx_buf]
						cbz x9, .dis_err
						ldr x10, [x9, mtl.MetalBuf.mtl_buf]
						cbz x10, .dis_err
						ldr w10, [x3, MetalIndexedDraw.idx_type]
						cmp w10, 1
						b.hi .dis_err
						add w11, w10, 1
						mov x12, 1
						lsl x12, x12, x11
						sub x12, x12, 1
						ldr x13, [x3, MetalIndexedDraw.idx_offset]
						tst x13, x12
						b.ne .dis_err
						ldr x14, [x9, mtl.MetalBuf.size]
						cmp x13, x14
						b.hi .dis_err
						sub x14, x14, x13
						ldr w15, [x2, MetalDrawDesc.vcount]
						lsl x15, x15, x11
						cmp x15, x14
						b.hi .dis_err
						ldr x7, [x3, MetalIndexedDraw.vb_offset]
						ldr x9, [x2, MetalDrawDesc.vb]
						cbz x9, .dis_no_vb
						tst x7, 3
						b.ne .dis_err
						ldr x10, [x9, mtl.MetalBuf.size]
						cmp x7, x10
						b.hs .dis_err
						b .dis_vb_ok
						.dis_no_vb:
						cbnz x7, .dis_err
						.dis_vb_ok:
						mov x6, x3
						ldr x5, [x6, MetalIndexedDraw.col_tex1]
						ldr w4, [x6, MetalIndexedDraw.instance_cnt]
						cbnz w4, .dis_inst_ok
						mov w4, 1
						.dis_inst_ok:
						ldr x3, [x6, MetalIndexedDraw.vs_buf0]
						b _mgd_entry
						.dis_err:
						mov x0, -1
						ret

						// draw_sync(x0=MetalCtx*, x1=MetalGfxPipe*, x2=const MetalDrawDesc*) -> x0=0 / -1
					draw_sync:
						mov x3, 0
						mov x4, 1
						// fall through into draw_instanced_sync

						// draw_instanced_sync(x0=MetalCtx*, x1=MetalGfxPipe*, x2=const MetalDrawDesc*, x3=MetalBuf* vs_buf0, x4=instance_count) -> x0=0 / -1
					draw_instanced_sync:
						mov x5, 0
						mov x6, 0
						mov x7, 0
					_mgd_entry:
						frame save x19..x27, x29, x30, outargs 16, locals(pool: u64, stride_tmp: u32, vs_buf0: u64, inst_cnt: u64, col_tex1: u64, idx_desc: u64, vb_off: u64), align 16
							mov x19, x0                     // ctx
							mov x20, x1                     // pipe
							mov x21, x2                     // MetalDrawDesc*
							str x3, [sp, frame.vs_buf0]
							str x4, [sp, frame.inst_cnt]
							str x5, [sp, frame.col_tex1]
							str x6, [sp, frame.idx_desc]
							str x7, [sp, frame.vb_off]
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

							// Optional colorAttachment[0] (guard color_tex == 0 for depth-only D32F shadow passes!)
							ldr x25, [x21, MetalDrawDesc.color_tex]
							cbz x25, .mgd_no_color0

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
							ldr d0, [x21, MetalDrawDesc.clear_r]
							ldr d1, [x21, MetalDrawDesc.clear_g]
							ldr d2, [x21, MetalDrawDesc.clear_b]
							ldr d3, [x21, MetalDrawDesc.clear_a]
							ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract cb_gfx_clear_color
						.mgd_no_color0:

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
							ldr x9, [x21, MetalDrawDesc.color_tex]
							cbnz x9, .mgd_dstore_ok
							mov x2, MTL_STORE_STORE         // Depth-only shadow pass: store D32F!
						.mgd_dstore_ok:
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
							ldr x3, [sp, frame.vb_off]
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

							// Optional FS + VS tex0 + samp0 @ index 0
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

							adr x0, _gs_sel_set_vtex
							ldr x9, [x22, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x26
							ldr x2, [x21, MetalDrawDesc.tex0]
							ldr x2, [x2, MetalTex.mtl_tex]
							mov x3, 0
							ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_4

							adr x0, _gs_sel_set_vsamp
							ldr x9, [x22, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x26
							ldr x2, [x20, MetalGfxPipe.samp]
							mov x3, 0
							ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_4
						.mgd_no_tex0:

							// Draw: indexed (when idx_desc != 0) or non-indexed primitives
							ldr x10, [sp, frame.idx_desc]
							cbnz x10, .mgd_draw_idx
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
							b .mgd_end_enc
						.mgd_draw_idx:
							ldr w9, [x21, MetalDrawDesc.vcount]
							cbz w9, .mgd_end_enc
							// [enc drawIndexedPrimitives:MTLPrimitiveTypeTriangle indexCount:count indexType:itype indexBuffer:ib indexBufferOffset:off instanceCount:inst baseVertex:baseV baseInstance:baseI]
							adr x0, _gs_sel_draw_idx_inst
							ldr x9, [x22, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x26
							mov x2, MTL_PRIM_TRIANGLE
							ldr w3, [x21, MetalDrawDesc.vcount]
							ldr x10, [sp, frame.idx_desc]
							ldr w4, [x10, MetalIndexedDraw.idx_type]
							ldr x5, [x10, MetalIndexedDraw.idx_buf]
							ldr x5, [x5, mtl.MetalBuf.mtl_buf]
							ldr x6, [x10, MetalIndexedDraw.idx_offset]
							ldr x7, [sp, frame.inst_cnt]
							ldrsw x9, [x10, MetalIndexedDraw.base_vertex]
							str x9, [sp, 0]
							ldr w9, [x10, MetalIndexedDraw.base_inst]
							str x9, [sp, 8]
							ldr x9, [x22, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract cb_gfx_8
						.mgd_end_enc:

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

						// ---- Multi-Draw Render Pass API (matches std/gpu/backend.asm) ----

						// cmd_begin_pass(x0=MetalCtx*, x1=MetalRenderPass*, x2=MetalGfxPipe*, x3=const MetalDrawDesc*) -> x0=0 / -1
						// Opens a Metal render command encoder (guarding color_tex==0 for depth-only D32F passes),
						// binds PSO/DSS/VB/stride/tex0, and leaves encoder open for multiple cmd_draw_fast calls.
					cmd_begin_pass:
						frame save x19..x27, x29, x30, locals(stride_tmp: u32, _p0: u32), align 16
							cbz x0, .cbp_err_np
							cbz x1, .cbp_err_np
							cbz x2, .cbp_err_np
							cbz x3, .cbp_err_np
							mov x19, x0                     // ctx
							mov x20, x1                     // MetalRenderPass*
							mov x21, x2                     // pipe
							mov x22, x3                     // MetalDrawDesc*
							ldr x23, [x19, mtl.MetalCtx.procs]
							str x19, [x20, MetalRenderPass.ctx]
							str x21, [x20, MetalRenderPass.pipe]
							str xzr, [x20, MetalRenderPass.idx_buf]
							str wzr, [x20, MetalRenderPass.idx_type]

							ldr x9, [x23, mtl.MetalProcs.autorelease_pool_push]
							blr x9 // advise:contract mtl.cb_mtl_0
							str x0, [x20, MetalRenderPass.pool]

							// rp = [MTLRenderPassDescriptor renderPassDescriptor]
							adr x0, _gs_cls_rpass
							ldr x9, [x23, mtl.MetalProcs.objc_get_class]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x24, x0
							adr x0, _gs_sel_rpass
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x24
							ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_2
							cbz x0, .cbp_err
							mov x24, x0                     // rp

							// Optional colorAttachment[0] (guard color_tex == 0 for depth-only D32F!)
							ldr x25, [x22, MetalDrawDesc.color_tex]
							cbz x25, .cbp_no_col
							adr x0, _gs_sel_col_atts
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x24
							ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_2
							mov x26, x0
							adr x0, _gs_sel_idx_sub
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x26
							mov x2, 0
							ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_3
							mov x26, x0                     // ca0

							adr x0, _gs_sel_set_tex
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x26
							ldr x2, [x25, MetalTex.mtl_tex]
							ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_3

							adr x0, _gs_sel_set_load
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x26
							mov x2, MTL_LOAD_CLEAR
							ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_3

							adr x0, _gs_sel_set_store
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x26
							mov x2, MTL_STORE_STORE
							ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_3

							adr x0, _gs_sel_set_ccol
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x26
							ldr d0, [x22, MetalDrawDesc.clear_r]
							ldr d1, [x22, MetalDrawDesc.clear_g]
							ldr d2, [x22, MetalDrawDesc.clear_b]
							ldr d3, [x22, MetalDrawDesc.clear_a]
							ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract cb_gfx_clear_color
						.cbp_no_col:

							// Optional depthAttachment (MTL_STORE_STORE when depth-only!)
							ldr x25, [x22, MetalDrawDesc.depth_tex]
							cbz x25, .cbp_no_dep
							adr x0, _gs_sel_d_att
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x24
							ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_2
							mov x26, x0
							adr x0, _gs_sel_set_tex
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x26
							ldr x2, [x25, MetalTex.mtl_tex]
							ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_3
							adr x0, _gs_sel_set_load
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x26
							mov x2, MTL_LOAD_CLEAR
							ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_3
							adr x0, _gs_sel_set_store
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x26
							mov x2, MTL_STORE_DONTCARE
							ldr x9, [x22, MetalDrawDesc.color_tex]
							cbnz x9, .cbp_ds_ok
							mov x2, MTL_STORE_STORE
						.cbp_ds_ok:
							ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_3
							adr x0, _gs_sel_set_cdep
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x26
							fmov d0, 1.0
							ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract cb_gfx_clear_depth
						.cbp_no_dep:

							// cb = [queue commandBuffer], enc = [cb renderCommandEncoderWithDescriptor:rp]
							adr x0, _gs_sel_cmd_buf
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							ldr x0, [x19, mtl.MetalCtx.queue]
							ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_2
							cbz x0, .cbp_err
							mov x25, x0
							str x25, [x20, MetalRenderPass.cb]

							adr x0, _gs_sel_renc
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x25
							mov x2, x24
							ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_3
							cbz x0, .cbp_err
							mov x26, x0
							str x26, [x20, MetalRenderPass.enc]

							// Bind PSO, optional DSS, optional VB/stride
							adr x0, _gs_sel_set_rpso
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x26
							ldr x2, [x21, MetalGfxPipe.pso]
							ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_3

							ldr x9, [x22, MetalDrawDesc.depth_tex]
							cbz x9, .cbp_no_dss
							adr x0, _gs_sel_set_dss
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x26
							ldr x2, [x21, MetalGfxPipe.dss]
							ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_3
						.cbp_no_dss:

							ldr x27, [x22, MetalDrawDesc.vb]
							cbz x27, .cbp_no_vb
							adr x0, _gs_sel_set_vbuf
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x26
							ldr x2, [x27, mtl.MetalBuf.mtl_buf]
							mov x3, 0
							mov x4, 5
							ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_5
						.cbp_no_vb:

							ldr w9, [x22, MetalDrawDesc.vb_stride_u32]
							str w9, [sp, frame.stride_tmp]
							adr x0, _gs_sel_set_vbytes
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x26
							add x2, sp, frame.stride_tmp
							mov x3, 4
							mov x4, 6
							ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_5

							mov x0, 0
							b .cbp_done
						.cbp_err:
							ldr x0, [x20, MetalRenderPass.pool]
							ldr x9, [x23, mtl.MetalProcs.autorelease_pool_pop]
							blr x9 // advise:contract mtl.cb_mtl_1
						.cbp_err_np:
							mov x0, -1
						.cbp_done:
						end
						ret

						// cmd_bind_index_buf(x0=MetalRenderPass*, x1=MetalBuf* idx_buf, x2=GPU_IDX_U16/U32) -> x0=0 / -1
					cmd_bind_index_buf:
						do
							let pass @ abi.arg0, ib @ abi.arg1, itype @ abi.arg2, t0 @ abi.t0, res @ abi.ret0
							if pass == 0 then
								res = gt.GPU_ERR_INVALID
								ret
							end
							if ib == 0 then
								t0 = 0
								mem64[pass + MetalRenderPass.idx_buf] = t0
								mem32[pass + MetalRenderPass.idx_type] = t0
								res = gt.GPU_OK
								ret
							end
							t0 = mem64[ib + mtl.MetalBuf.mtl_buf]
							mem64[pass + MetalRenderPass.idx_buf] = t0
							t0 = 0
							if itype == gt.GPU_IDX_U32 then
								t0 = 1
							end
							mem32[pass + MetalRenderPass.idx_type] = t0
							res = gt.GPU_OK
							ret
						end

					// cmd_draw_fast(x0=MetalRenderPass*, x1=MetalBuf* vs_unif_or_0, x2=MetalBuf* fs_unif_or_0, x3=count) -> x0=0 / -1
					cmd_draw_fast:
						frame save x19..x24, x29, x30, align 16
							cbz x0, .cdf_err
							cbz x3, .cdf_err
							mov x19, x0                     // pass
							mov x20, x1                     // vs_unif
							mov x21, x2                     // fs_unif
							mov x22, x3                     // count
							ldr x9, [x19, MetalRenderPass.ctx]
							ldr x23, [x9, mtl.MetalCtx.procs]
							ldr x24, [x19, MetalRenderPass.enc]

							cbz x20, .cdf_no_vu
							adr x0, _gs_sel_set_vbuf
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x24
							ldr x2, [x20, mtl.MetalBuf.mtl_buf]
							mov x3, 0
							mov x4, 4
							ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_5
						.cdf_no_vu:

							cbz x21, .cdf_no_fu
							adr x0, _gs_sel_set_fbuf
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x24
							ldr x2, [x21, mtl.MetalBuf.mtl_buf]
							mov x3, 0
							mov x4, 4
							ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_5
						.cdf_no_fu:

							ldr x9, [x19, MetalRenderPass.idx_buf]
							cbnz x9, .cdf_idx
							adr x0, _gs_sel_draw_prim
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x24
							mov x2, MTL_PRIM_TRIANGLE
							mov x3, 0
							mov x4, x22
							ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_5
							mov x0, 0
							b .cdf_done
						.cdf_idx:
							// [enc drawIndexedPrimitives:MTLPrimitiveTypeTriangle indexCount:count indexType:itype indexBuffer:ib indexBufferOffset:0]
							adr x0, _gs_sel_draw_idx
							ldr x9, [x23, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							mov x0, x24
							mov x2, MTL_PRIM_TRIANGLE
							mov x3, x22
							ldr w4, [x19, MetalRenderPass.idx_type]
							ldr x5, [x19, MetalRenderPass.idx_buf]
							mov x6, 0
							ldr x9, [x23, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract cb_gfx_6
							mov x0, 0
							b .cdf_done
						.cdf_err:
							mov x0, -1
						.cdf_done:
						end
						ret

						// cmd_end_pass(x0=MetalRenderPass*) -> x0=0 / -1
					cmd_end_pass:
						frame save x19..x21, x29, x30, align 16
							cbz x0, .cep_err
							mov x19, x0
							ldr x9, [x19, MetalRenderPass.ctx]
							ldr x20, [x9, mtl.MetalCtx.procs]

							adr x0, _gs_sel_end_enc
							ldr x9, [x20, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							ldr x0, [x19, MetalRenderPass.enc]
							ldr x9, [x20, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_2

							adr x0, _gs_sel_commit
							ldr x9, [x20, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							ldr x0, [x19, MetalRenderPass.cb]
							ldr x9, [x20, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_2

							adr x0, _gs_sel_wait
							ldr x9, [x20, mtl.MetalProcs.sel_register_name]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x1, x0
							ldr x0, [x19, MetalRenderPass.cb]
							ldr x9, [x20, mtl.MetalProcs.objc_msg_send]
							blr x9 // advise:contract mtl.cb_mtl_2

							ldr x0, [x19, MetalRenderPass.pool]
							ldr x9, [x20, mtl.MetalProcs.autorelease_pool_pop]
							blr x9 // advise:contract mtl.cb_mtl_1
							mov x0, 0
							b .cep_done
						.cep_err:
							mov x0, -1
						.cep_done:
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
					_gs_sel_set_mips:  byte "setMipmapLevelCount:", 0
					_gs_sel_set_minf:  byte "setMinFilter:", 0
					_gs_sel_set_magf:  byte "setMagFilter:", 0
					_gs_sel_set_mipf:  byte "setMipFilter:", 0
					_gs_sel_set_aniso: byte "setMaxAnisotropy:", 0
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
					_gs_sel_set_vtex:  byte "setVertexTexture:atIndex:", 0
					_gs_sel_set_vsamp: byte "setVertexSamplerState:atIndex:", 0
					_gs_sel_draw_prim: byte "drawPrimitives:vertexStart:vertexCount:", 0
					_gs_sel_draw_inst: byte "drawPrimitives:vertexStart:vertexCount:instanceCount:", 0
					_gs_sel_draw_idx:  byte "drawIndexedPrimitives:indexCount:indexType:indexBuffer:indexBufferOffset:", 0
					_gs_sel_draw_idx_inst: byte "drawIndexedPrimitives:indexCount:indexType:indexBuffer:indexBufferOffset:instanceCount:baseVertex:baseInstance:", 0
					_gs_sel_end_enc:   byte "endEncoding", 0
					_gs_sel_commit:    byte "commit", 0
					_gs_sel_wait:      byte "waitUntilCompleted", 0
					_gs_fn_main:       byte "sapphire_main", 0

					end

				elseif_abi darwin_x64

					region text, align=16

					// Portable GPU_COLOR_* -> MTLPixelFormat mapper
					gpu_color_to_mtl_pf:
						do
							let fmt @ abi.arg0, t0 @ abi.t0, res @ abi.ret0
							movi @t0, gt.GPU_COLOR_NONE
							if fmt == t0 then
								res = 0
								ret
							end
							if fmt == gt.GPU_COLOR_RGBA8 then
								res = MTL_PF_RGBA8_UNORM
								ret
							elseif fmt == gt.GPU_COLOR_BGRA8 then
								res = MTL_PF_BGRA8_UNORM
								ret
							elseif fmt == gt.GPU_COLOR_RGBA16F then
								res = MTL_PF_RGBA16_FLOAT
								ret
							elseif fmt == gt.GPU_COLOR_R32_UINT then
								res = MTL_PF_R32_UINT
								ret
							end
							res := fmt
							ret
						end

					// tex_alloc(rdi=MetalCtx*, rsi=MetalTex*, rdx=w, rcx=h, r8=pixel_fmt, r9=usage) -> rax=0 / -1
					tex_alloc:
						frame save rbx, r12, r13, r14, locals(pool: u64, tw: u64, th: u64, fmt: u64, usage: u64), align 16
							mov rbx, rdi                    // ctx
							mov r12, rsi                    // MetalTex*
							mov [rsp + frame.tw], rdx
							mov [rsp + frame.th], rcx
							mov [rsp + frame.usage], r9
							mov rdi, r8
							call gpu_color_to_mtl_pf
							mov [rsp + frame.fmt], rax
							mov r13, [rbx + mtl.MetalCtx.procs]

							mov rax, [r13 + mtl.MetalProcs.autorelease_pool_push]
							call rax // advise:contract mtl.cb_mtl_0
							mov [rsp + frame.pool], rax

							lea rdi, [rel _gs_cls_tex_desc]
							mov rax, [r13 + mtl.MetalProcs.objc_get_class]
							call rax // advise:contract mtl.cb_mtl_1
							mov r14, rax
							lea rdi, [rel _gs_sel_new]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_2
							test rax, rax
							jz .mta_err
							mov r14, rax                    // desc

							lea rdi, [rel _gs_sel_set_pf]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rdx, [rsp + frame.fmt]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3

							lea rdi, [rel _gs_sel_set_w]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rdx, [rsp + frame.tw]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3

							lea rdi, [rel _gs_sel_set_h]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rdx, [rsp + frame.th]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3

							lea rdi, [rel _gs_sel_set_usage]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rdx, [rsp + frame.usage]
							and rdx, 0xffff
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3

							mov rdx, [rsp + frame.usage]
							shr rdx, 16
							and rdx, 0xffff
							cmp rdx, 1
							jbe .mta_mip_ok
							lea rdi, [rel _gs_sel_set_mips]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rdx, [rsp + frame.usage]
							shr rdx, 16
							and rdx, 0xffff
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
						.mta_mip_ok:

							lea rdi, [rel _gs_sel_set_smode]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							xor edx, edx                    // MTL_STORAGE_SHARED = 0
							cmp qword [rsp + frame.fmt], MTL_PF_DEPTH32_FLOAT
							jne .mta_sm_ok
							mov edx, MTL_STORAGE_PRIVATE
						.mta_sm_ok:
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3

							lea rdi, [rel _gs_sel_new_tex]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rbx + mtl.MetalCtx.device]
							mov rdx, r14
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
							test rax, rax
							jz .mta_err
							mov [r12 + MetalTex.mtl_tex], rax
							mov eax, [rsp + frame.tw]
							mov [r12 + MetalTex.width], eax
							mov eax, [rsp + frame.th]
							mov [r12 + MetalTex.height], eax
							mov eax, [rsp + frame.fmt]
							mov [r12 + MetalTex.fmt], eax
							mov rax, [rsp + frame.usage]
							shr rax, 16
							and eax, 0xffff
							test eax, eax
							jnz .mta_ml_nz
							mov eax, 1
						.mta_ml_nz:
							mov [r12 + MetalTex.mip_levels], eax

							mov rdi, [rsp + frame.pool]
							mov rax, [r13 + mtl.MetalProcs.autorelease_pool_pop]
							call rax // advise:contract mtl.cb_mtl_1
							xor eax, eax
							jmp .mta_done
						.mta_err:
							mov rdi, [rsp + frame.pool]
							mov rax, [r13 + mtl.MetalProcs.autorelease_pool_pop]
							call rax // advise:contract mtl.cb_mtl_1
							mov rax, -1
						.mta_done:
						end
						ret

						// tex_upload(rdi=MetalCtx*, rsi=MetalTex*, rdx=const void* src, rcx=bytes_per_row) -> rax=0
					tex_upload:
						frame save rbx, r12, r13, r14, outargs 48, align 16
							mov rbx, [rdi + mtl.MetalCtx.procs]
							mov r12, rsi                    // MetalTex*
							mov r13, rdx                    // src
							mov r14, rcx                    // bpr

							// SysV AMD64: MTLRegion (48B) passed by value on stack at [rsp+0..47]
							// r14 packs bpr_actual in lo32 and mip_level in hi32!
							mov rcx, r14
							shr rcx, 32
							and ecx, 0xffff
							mov qword [rsp + 0], 0
							mov qword [rsp + 8], 0
							mov qword [rsp + 16], 0
							mov eax, [r12 + MetalTex.width]
							shr eax, cl
							test eax, eax
							jnz .mtu_mw_ok
							mov eax, 1
						.mtu_mw_ok:
							mov [rsp + 24], rax
							mov eax, [r12 + MetalTex.height]
							shr eax, cl
							test eax, eax
							jnz .mtu_mh_ok
							mov eax, 1
						.mtu_mh_ok:
							mov [rsp + 32], rax
							mov qword [rsp + 40], 1

							lea rdi, [rel _gs_sel_repl_reg]
							mov rax, [rbx + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [r12 + MetalTex.mtl_tex]
							mov rdx, r14
							shr rdx, 32
							and edx, 0xffff                 // mipmapLevel
							mov rcx, r13                    // withBytes
							mov r8d, r14d                   // bytesPerRow (zero-extended lo32)
							mov rax, [rbx + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_5
							xor eax, eax
						end
						ret

						// sampler_new(rdi=MetalCtx*, rsi=bt.Filter flags, rdx=bt.Wrap) -> rax=id<MTLSamplerState>
					sampler_new:
						frame save rbx, r12, r13, r14, locals(pool: u64, flt: u64, wrp: u64, res: u64), align 16
							mov rbx, rdi                    // ctx
							mov [rsp + frame.flt], rsi
							mov [rsp + frame.wrp], rdx
							mov r13, [rbx + mtl.MetalCtx.procs]

							mov rax, [r13 + mtl.MetalProcs.autorelease_pool_push]
							call rax // advise:contract mtl.cb_mtl_0
							mov [rsp + frame.pool], rax

							lea rdi, [rel _gs_cls_sampd]
							mov rax, [r13 + mtl.MetalProcs.objc_get_class]
							call rax // advise:contract mtl.cb_mtl_1
							mov r14, rax
							lea rdi, [rel _gs_sel_new]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_2
							test rax, rax
							jz .msn_err
							mov r14, rax                    // desc

							// Address mode: wrap&1 ? CLAMP(0) : REPEAT(2)
							mov r12d, MTL_ADDR_REPEAT
							test qword [rsp + frame.wrp], 1
							jz .msn_w_ok
							xor r12d, r12d
						.msn_w_ok:
							lea rdi, [rel _gs_sel_set_saddr]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rdx, r12
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3

							lea rdi, [rel _gs_sel_set_taddr]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rdx, r12
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3

							// minFilter = flt & 1
							lea rdi, [rel _gs_sel_set_minf]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rdx, [rsp + frame.flt]
							and rdx, 1
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3

							// magFilter = (flt & 128) ? ((flt >> 8) & 1) : (flt & 1)
							mov r12, [rsp + frame.flt]
							test r12, 128
							jz .msn_mag_same
							shr r12, 8
						.msn_mag_same:
							and r12, 1
							lea rdi, [rel _gs_sel_set_magf]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rdx, r12
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3

							// mipFilter = (flt >> 2) & 3
							lea rdi, [rel _gs_sel_set_mipf]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rdx, [rsp + frame.flt]
							shr rdx, 2
							and rdx, 3
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3

							// maxAnisotropy = 1 << min((flt >> 4) & 7, 4)
							mov rcx, [rsp + frame.flt]
							shr rcx, 4
							and ecx, 7
							cmp ecx, 4
							jbe .msn_an_ok
							mov ecx, 4
						.msn_an_ok:
							mov r12d, 1
							shl r12, cl
							lea rdi, [rel _gs_sel_set_aniso]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rdx, r12
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3

							lea rdi, [rel _gs_sel_new_samp]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rbx + mtl.MetalCtx.device]
							mov rdx, r14
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
							mov [rsp + frame.res], rax
							jmp .msn_pop
						.msn_err:
							mov qword [rsp + frame.res], 0
						.msn_pop:
							mov rdi, [rsp + frame.pool]
							mov rax, [r13 + mtl.MetalProcs.autorelease_pool_pop]
							call rax // advise:contract mtl.cb_mtl_1
							mov rax, [rsp + frame.res]
						end
						ret

						// tex_readback(rdi=MetalCtx*, rsi=MetalTex*, rdx=void* dst, rcx=bytes_per_row) -> rax=0
					tex_readback:
						frame save rbx, r12, r13, r14, outargs 48, align 16
							mov rbx, [rdi + mtl.MetalCtx.procs]
							mov r12, rsi
							mov r13, rdx
							mov r14, rcx

							mov qword [rsp + 0], 0
							mov qword [rsp + 8], 0
							mov qword [rsp + 16], 0
							mov eax, [r12 + MetalTex.width]
							mov [rsp + 24], rax
							mov eax, [r12 + MetalTex.height]
							mov [rsp + 32], rax
							mov qword [rsp + 40], 1

							lea rdi, [rel _gs_sel_get_bytes]
							mov rax, [rbx + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [r12 + MetalTex.mtl_tex]
							mov rdx, r13                    // dst
							mov rcx, r14                    // bpr
							xor r8d, r8d                    // mipmapLevel = 0
							mov rax, [rbx + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_5
							xor eax, eax
						end
						ret

						// pipe_create(rdi=MetalCtx*, rsi=MetalGfxPipe*, rdx=vs_msl, rcx=fs_msl, r8=color_fmt, r9=depth_fmt) -> rax=0 / -1
					pipe_create:
						frame save rbx, r12, r13, r14, locals(pool: u64, err_ptr: u64, vs_fn: u64, fs_fn: u64, cfmt: u64, dfmt: u64, vs_msl: u64, fs_msl: u64, sel_utf8: u64, ns_fn: u64, col_atts: u64), align 16
							mov rbx, rdi
							mov r12, rsi
							mov [rsp + frame.vs_msl], rdx
							mov [rsp + frame.fs_msl], rcx
							mov [rsp + frame.cfmt], r8
							mov [rsp + frame.dfmt], r9
							mov r13, [rbx + mtl.MetalCtx.procs]

							mov rax, [r13 + mtl.MetalProcs.autorelease_pool_push]
							call rax // advise:contract mtl.cb_mtl_0
							mov [rsp + frame.pool], rax

							lea rdi, [rel _gs_sel_utf8]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov [rsp + frame.sel_utf8], rax
							mov rdi, [rbx + mtl.MetalCtx.ns_string_cls]
							mov rsi, rax
							lea rdx, [rel _gs_fn_main]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
							mov [rsp + frame.ns_fn], rax

							// Compile VS
							mov rdi, [rbx + mtl.MetalCtx.ns_string_cls]
							mov rsi, [rsp + frame.sel_utf8]
							mov rdx, [rsp + frame.vs_msl]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
							mov r14, rax
							mov qword [rsp + frame.err_ptr], 0
							lea rdi, [rel _gs_sel_new_lib]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rbx + mtl.MetalCtx.device]
							mov rdx, r14
							xor ecx, ecx
							lea r8, [rsp + frame.err_ptr]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_5
							test rax, rax
							jz .mgp_err
							mov [r12 + MetalGfxPipe.vs_lib], rax
							mov r14, rax
							lea rdi, [rel _gs_sel_new_fn]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rdx, [rsp + frame.ns_fn]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
							test rax, rax
							jz .mgp_err
							mov [rsp + frame.vs_fn], rax

							// Compile optional FS (null for depth-only D32F shadow pipelines)
							mov qword [rsp + frame.fs_fn], 0
							mov qword [r12 + MetalGfxPipe.fs_lib], 0
							cmp qword [rsp + frame.fs_msl], 0
							je .mgp_skip_fs
							mov rdi, [rbx + mtl.MetalCtx.ns_string_cls]
							mov rsi, [rsp + frame.sel_utf8]
							mov rdx, [rsp + frame.fs_msl]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
							mov r14, rax
							mov qword [rsp + frame.err_ptr], 0
							lea rdi, [rel _gs_sel_new_lib]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rbx + mtl.MetalCtx.device]
							mov rdx, r14
							xor ecx, ecx
							lea r8, [rsp + frame.err_ptr]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_5
							test rax, rax
							jz .mgp_err
							mov [r12 + MetalGfxPipe.fs_lib], rax
							mov r14, rax
							lea rdi, [rel _gs_sel_new_fn]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rdx, [rsp + frame.ns_fn]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
							test rax, rax
							jz .mgp_err
							mov [rsp + frame.fs_fn], rax
						.mgp_skip_fs:

							// rpd = [MTLRenderPipelineDescriptor new]
							lea rdi, [rel _gs_cls_rpd]
							mov rax, [r13 + mtl.MetalProcs.objc_get_class]
							call rax // advise:contract mtl.cb_mtl_1
							mov r14, rax
							lea rdi, [rel _gs_sel_new]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_2
							test rax, rax
							jz .mgp_err
							mov r14, rax                    // rpd

							lea rdi, [rel _gs_sel_set_vfn]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rdx, [rsp + frame.vs_fn]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3

							cmp qword [rsp + frame.fs_fn], 0
							je .mgp_skip_ffn
							lea rdi, [rel _gs_sel_set_ffn]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rdx, [rsp + frame.fs_fn]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
						.mgp_skip_ffn:

							// Color attachment 0 (skip for GPU_COLOR_NONE)
							mov eax, [rsp + frame.cfmt]
							cmp eax, gt.GPU_COLOR_NONE
							je .mgp_no_mrt1
							mov rdi, [rsp + frame.cfmt]
							and rdi, 0xffff
							call gpu_color_to_mtl_pf
							test rax, rax
							jz .mgp_no_mrt1
							mov [rsp + frame.vs_fn], rax    // reuse slot for mapped pf0
							lea rdi, [rel _gs_sel_col_atts]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_2
							mov [rsp + frame.col_atts], rax
							lea rdi, [rel _gs_sel_idx_sub]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rsp + frame.col_atts]
							xor edx, edx
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
							mov [rsp + frame.fs_fn], rax    // reuse slot for ca0
							lea rdi, [rel _gs_sel_set_pf]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rsp + frame.fs_fn]
							mov rdx, [rsp + frame.vs_fn]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3

							// Optional MRT1
							mov rdi, [rsp + frame.cfmt]
							shr rdi, 16
							test rdi, rdi
							jz .mgp_no_mrt1
							call gpu_color_to_mtl_pf
							test rax, rax
							jz .mgp_no_mrt1
							mov [rsp + frame.vs_fn], rax
							lea rdi, [rel _gs_sel_idx_sub]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rsp + frame.col_atts]
							mov edx, 1
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
							mov [rsp + frame.fs_fn], rax
							lea rdi, [rel _gs_sel_set_pf]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rsp + frame.fs_fn]
							mov rdx, [rsp + frame.vs_fn]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
						.mgp_no_mrt1:

							cmp qword [rsp + frame.dfmt], 0
							je .mgp_no_dpf
							lea rdi, [rel _gs_sel_set_dpf]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rdx, [rsp + frame.dfmt]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
						.mgp_no_dpf:

							mov qword [rsp + frame.err_ptr], 0
							lea rdi, [rel _gs_sel_new_rpso]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rbx + mtl.MetalCtx.device]
							mov rdx, r14
							lea rcx, [rsp + frame.err_ptr]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_4
							test rax, rax
							jz .mgp_err
							mov [r12 + MetalGfxPipe.pso], rax

							// DSS (less + write)
							lea rdi, [rel _gs_cls_dsd]
							mov rax, [r13 + mtl.MetalProcs.objc_get_class]
							call rax // advise:contract mtl.cb_mtl_1
							mov r14, rax
							lea rdi, [rel _gs_sel_new]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_2
							mov r14, rax
							lea rdi, [rel _gs_sel_set_dcmp]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov edx, MTL_CMP_LESS
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
							lea rdi, [rel _gs_sel_set_dw]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov edx, 1
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
							lea rdi, [rel _gs_sel_new_dss]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rbx + mtl.MetalCtx.device]
							mov rdx, r14
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
							mov [r12 + MetalGfxPipe.dss], rax

							// Sampler
							lea rdi, [rel _gs_cls_sampd]
							mov rax, [r13 + mtl.MetalProcs.objc_get_class]
							call rax // advise:contract mtl.cb_mtl_1
							mov r14, rax
							lea rdi, [rel _gs_sel_new]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_2
							mov r14, rax
							lea rdi, [rel _gs_sel_set_saddr]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov edx, MTL_ADDR_REPEAT
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
							lea rdi, [rel _gs_sel_set_taddr]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov edx, MTL_ADDR_REPEAT
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
							lea rdi, [rel _gs_sel_new_samp]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rbx + mtl.MetalCtx.device]
							mov rdx, r14
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
							mov [r12 + MetalGfxPipe.samp], rax

							mov rdi, [rsp + frame.pool]
							mov rax, [r13 + mtl.MetalProcs.autorelease_pool_pop]
							call rax // advise:contract mtl.cb_mtl_1
							xor eax, eax
							jmp .mgp_done
						.mgp_err:
							mov rdi, [rsp + frame.pool]
							mov rax, [r13 + mtl.MetalProcs.autorelease_pool_pop]
							call rax // advise:contract mtl.cb_mtl_1
							mov rax, -1
						.mgp_done:
						end
						ret

						// draw_mrt2_sync(rdi=MetalCtx*, rsi=MetalGfxPipe*, rdx=const MetalDrawDesc*, rcx=MetalTex* color_tex1) -> rax=0 / -1
					draw_mrt2_sync:
						mov r9, rcx
						xor ecx, ecx
						mov r8d, 1
						xor r10d, r10d
						xor r11d, r11d
						jmp _mgd_entry

						// draw_indexed_sync(rdi=MetalCtx*, rsi=MetalGfxPipe*, rdx=const MetalDrawDesc*, rcx=const MetalIndexedDraw*) -> rax=0 / -1
					draw_indexed_sync:
						test rdi, rdi
						jz .dis_err
						test rsi, rsi
						jz .dis_err
						test rdx, rdx
						jz .dis_err
						test rcx, rcx
						jz .dis_err
						mov r10, rcx
						mov rax, [r10 + MetalIndexedDraw.idx_buf]
						test rax, rax
						jz .dis_err
						cmp qword [rax + mtl.MetalBuf.mtl_buf], 0
						je .dis_err
						mov ecx, [r10 + MetalIndexedDraw.idx_type]
						cmp ecx, 1
						ja .dis_err
						add ecx, 1
						mov r8d, 1
						shl r8, cl
						sub r8, 1
						mov r9, [r10 + MetalIndexedDraw.idx_offset]
						test r9, r8
						jnz .dis_err
						mov r11, [rax + mtl.MetalBuf.size]
						cmp r9, r11
						ja .dis_err
						sub r11, r9
						mov r8d, [rdx + MetalDrawDesc.vcount]
						shl r8, cl
						cmp r8, r11
						ja .dis_err
						mov r11, [r10 + MetalIndexedDraw.vb_offset]
						mov rax, [rdx + MetalDrawDesc.vb]
						test rax, rax
						jz .dis_no_vb
						test r11, 3
						jnz .dis_err
						cmp r11, [rax + mtl.MetalBuf.size]
						jae .dis_err
						jmp .dis_vb_ok
						.dis_no_vb:
						test r11, r11
						jnz .dis_err
						.dis_vb_ok:
						mov r9, [r10 + MetalIndexedDraw.col_tex1]
						mov r8d, [r10 + MetalIndexedDraw.instance_cnt]
						test r8d, r8d
						jnz .dis_inst_ok
						mov r8d, 1
						.dis_inst_ok:
						mov rcx, [r10 + MetalIndexedDraw.vs_buf0]
						jmp _mgd_entry
						.dis_err:
						mov rax, -1
						ret

						// draw_sync(rdi=MetalCtx*, rsi=MetalGfxPipe*, rdx=const MetalDrawDesc*) -> rax=0 / -1
					draw_sync:
						xor ecx, ecx
						mov r8d, 1
						// fall through into draw_instanced_sync

						// draw_instanced_sync(rdi=MetalCtx*, rsi=MetalGfxPipe*, rdx=const MetalDrawDesc*, rcx=MetalBuf* vs_buf0, r8=instance_count) -> rax=0 / -1
					draw_instanced_sync:
						xor r9d, r9d
						xor r10d, r10d
						xor r11d, r11d
					_mgd_entry:
						frame save rbx, r12, r13, r14, outargs 32, locals(pool: u64, stride_tmp: u32, _p0: u32, vs_buf0: u64, inst_cnt: u64, col_tex1: u64, pipe: u64, rp: u64, cb: u64, enc: u64, sel_vbuf: u64, idx_desc: u64, vb_off: u64), align 16
							mov rbx, rdi                    // ctx
							mov [rsp + frame.pipe], rsi
							mov r12, rdx                    // desc
							mov [rsp + frame.vs_buf0], rcx
							mov [rsp + frame.inst_cnt], r8
							mov [rsp + frame.col_tex1], r9
							mov [rsp + frame.idx_desc], r10
							mov [rsp + frame.vb_off], r11
							mov r13, [rbx + mtl.MetalCtx.procs]

							mov rax, [r13 + mtl.MetalProcs.autorelease_pool_push]
							call rax // advise:contract mtl.cb_mtl_0
							mov [rsp + frame.pool], rax

							lea rdi, [rel _gs_cls_rpass]
							mov rax, [r13 + mtl.MetalProcs.objc_get_class]
							call rax // advise:contract mtl.cb_mtl_1
							mov r14, rax
							lea rdi, [rel _gs_sel_rpass]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_2
							test rax, rax
							jz .mgd_err
							mov [rsp + frame.rp], rax

							// Optional colorAttachment[0] (guard color_tex == 0 for depth-only D32F!)
							mov rax, [r12 + MetalDrawDesc.color_tex]
							test rax, rax
							jz .mgd_no_color0
							lea rdi, [rel _gs_sel_col_atts]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rsp + frame.rp]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_2
							mov r14, rax
							lea rdi, [rel _gs_sel_idx_sub]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							xor edx, edx
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
							mov r14, rax                    // ca0

							lea rdi, [rel _gs_sel_set_tex]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rdx, [r12 + MetalDrawDesc.color_tex]
							mov rdx, [rdx + MetalTex.mtl_tex]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3

							lea rdi, [rel _gs_sel_set_load]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov edx, MTL_LOAD_CLEAR
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3

							lea rdi, [rel _gs_sel_set_store]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov edx, MTL_STORE_STORE
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3

							// SysV AMD64: MTLClearColor (32B) passed on stack at [rsp+0..31]
							mov rax, [r12 + MetalDrawDesc.clear_r]
							mov [rsp + 0], rax
							mov rax, [r12 + MetalDrawDesc.clear_g]
							mov [rsp + 8], rax
							mov rax, [r12 + MetalDrawDesc.clear_b]
							mov [rsp + 16], rax
							mov rax, [r12 + MetalDrawDesc.clear_a]
							mov [rsp + 24], rax
							lea rdi, [rel _gs_sel_set_ccol]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_2
						.mgd_no_color0:

							// Optional MRT1
							cmp qword [rsp + frame.col_tex1], 0
							je .mgd_no_mrt1
							lea rdi, [rel _gs_sel_col_atts]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rsp + frame.rp]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_2
							mov r14, rax
							lea rdi, [rel _gs_sel_idx_sub]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov edx, 1
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
							mov r14, rax
							lea rdi, [rel _gs_sel_set_tex]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rdx, [rsp + frame.col_tex1]
							mov rdx, [rdx + MetalTex.mtl_tex]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
							lea rdi, [rel _gs_sel_set_load]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov edx, MTL_LOAD_CLEAR
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
							lea rdi, [rel _gs_sel_set_store]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov edx, MTL_STORE_STORE
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
							mov qword [rsp + 0], 0
							mov qword [rsp + 8], 0
							mov qword [rsp + 16], 0
							mov qword [rsp + 24], 0
							lea rdi, [rel _gs_sel_set_ccol]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_2
						.mgd_no_mrt1:

							// Optional depth attachment
							cmp qword [r12 + MetalDrawDesc.depth_tex], 0
							je .mgd_no_depth
							lea rdi, [rel _gs_sel_d_att]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rsp + frame.rp]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_2
							mov r14, rax
							lea rdi, [rel _gs_sel_set_tex]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rdx, [r12 + MetalDrawDesc.depth_tex]
							mov rdx, [rdx + MetalTex.mtl_tex]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
							lea rdi, [rel _gs_sel_set_load]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov edx, MTL_LOAD_CLEAR
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
							lea rdi, [rel _gs_sel_set_store]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							xor edx, edx                    // MTL_STORE_DONTCARE = 0
							cmp qword [r12 + MetalDrawDesc.color_tex], 0
							jne .mgd_dstore_ok
							mov edx, MTL_STORE_STORE
						.mgd_dstore_ok:
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
							lea rdi, [rel _gs_sel_set_cdep]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							movsd xmm0, [rel _gs_f64_one]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract cb_gfx_clear_depth
						.mgd_no_depth:

							lea rdi, [rel _gs_sel_cmd_buf]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rbx + mtl.MetalCtx.queue]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_2
							test rax, rax
							jz .mgd_err
							mov [rsp + frame.cb], rax

							lea rdi, [rel _gs_sel_renc]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rsp + frame.cb]
							mov rdx, [rsp + frame.rp]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
							test rax, rax
							jz .mgd_err
							mov [rsp + frame.enc], rax

							lea rdi, [rel _gs_sel_set_rpso]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rsp + frame.enc]
							mov rax, [rsp + frame.pipe]
							mov rdx, [rax + MetalGfxPipe.pso]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3

							cmp qword [r12 + MetalDrawDesc.depth_tex], 0
							je .mgd_no_dss
							lea rdi, [rel _gs_sel_set_dss]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rsp + frame.enc]
							mov rax, [rsp + frame.pipe]
							mov rdx, [rax + MetalGfxPipe.dss]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
						.mgd_no_dss:

							lea rdi, [rel _gs_sel_set_vbuf]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov [rsp + frame.sel_vbuf], rax
							mov rdx, [r12 + MetalDrawDesc.vb]
							test rdx, rdx
							jz .mgd_no_vb
							mov rdi, [rsp + frame.enc]
							mov rsi, [rsp + frame.sel_vbuf]
							mov rdx, [rdx + mtl.MetalBuf.mtl_buf]
							mov rcx, [rsp + frame.vb_off]
							mov r8d, 5
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_5
						.mgd_no_vb:

							mov eax, [r12 + MetalDrawDesc.vb_stride_u32]
							mov [rsp + frame.stride_tmp], eax
							lea rdi, [rel _gs_sel_set_vbytes]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rsp + frame.enc]
							lea rdx, [rsp + frame.stride_tmp]
							mov ecx, 4
							mov r8d, 6
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_5

							mov rdx, [rsp + frame.vs_buf0]
							test rdx, rdx
							jz .mgd_no_vbuf0
							mov rdi, [rsp + frame.enc]
							mov rsi, [rsp + frame.sel_vbuf]
							mov rdx, [rdx + mtl.MetalBuf.mtl_buf]
							xor ecx, ecx
							xor r8d, r8d
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_5
						.mgd_no_vbuf0:

							mov rdx, [r12 + MetalDrawDesc.vs_unif]
							test rdx, rdx
							jz .mgd_no_vu
							mov rdi, [rsp + frame.enc]
							mov rsi, [rsp + frame.sel_vbuf]
							mov rdx, [rdx + mtl.MetalBuf.mtl_buf]
							xor ecx, ecx
							mov r8d, 4
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_5
						.mgd_no_vu:

							cmp qword [r12 + MetalDrawDesc.fs_unif], 0
							je .mgd_no_fu
							lea rdi, [rel _gs_sel_set_fbuf]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rsp + frame.enc]
							mov rdx, [r12 + MetalDrawDesc.fs_unif]
							mov rdx, [rdx + mtl.MetalBuf.mtl_buf]
							xor ecx, ecx
							mov r8d, 4
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_5
						.mgd_no_fu:

							cmp qword [r12 + MetalDrawDesc.tex0], 0
							je .mgd_no_tex0
							lea rdi, [rel _gs_sel_set_ftex]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rsp + frame.enc]
							mov rdx, [r12 + MetalDrawDesc.tex0]
							mov rdx, [rdx + MetalTex.mtl_tex]
							xor ecx, ecx
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_4
							lea rdi, [rel _gs_sel_set_fsamp]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rsp + frame.enc]
							mov rax, [rsp + frame.pipe]
							mov rdx, [rax + MetalGfxPipe.samp]
							xor ecx, ecx
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_4
							lea rdi, [rel _gs_sel_set_vtex]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rsp + frame.enc]
							mov rdx, [r12 + MetalDrawDesc.tex0]
							mov rdx, [rdx + MetalTex.mtl_tex]
							xor ecx, ecx
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_4
							lea rdi, [rel _gs_sel_set_vsamp]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rsp + frame.enc]
							mov rax, [rsp + frame.pipe]
							mov rdx, [rax + MetalGfxPipe.samp]
							xor ecx, ecx
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_4
						.mgd_no_tex0:

							cmp qword [rsp + frame.idx_desc], 0
							jne .mgd_draw_idx
							lea rdi, [rel _gs_sel_draw_inst]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rsp + frame.enc]
							mov edx, MTL_PRIM_TRIANGLE
							xor ecx, ecx
							mov r8d, [r12 + MetalDrawDesc.vcount]
							mov r9, [rsp + frame.inst_cnt]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract cb_gfx_6
							jmp .mgd_end_enc
						.mgd_draw_idx:
							cmp dword [r12 + MetalDrawDesc.vcount], 0
							je .mgd_end_enc
							lea rdi, [rel _gs_sel_draw_idx_inst]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rsp + frame.enc]
							mov edx, MTL_PRIM_TRIANGLE
							mov ecx, [r12 + MetalDrawDesc.vcount]
							mov rax, [rsp + frame.idx_desc]
							mov r8d, [rax + MetalIndexedDraw.idx_type]
							mov r9, [rax + MetalIndexedDraw.idx_buf]
							mov r9, [r9 + mtl.MetalBuf.mtl_buf]
							mov r10, [rax + MetalIndexedDraw.idx_offset]
							mov [rsp + 0], r10
							mov r10, [rsp + frame.inst_cnt]
							mov [rsp + 8], r10
							movsxd r10, dword [rax + MetalIndexedDraw.base_vertex]
							mov [rsp + 16], r10
							mov r10d, [rax + MetalIndexedDraw.base_inst]
							mov [rsp + 24], r10
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract cb_gfx_6
						.mgd_end_enc:

							lea rdi, [rel _gs_sel_end_enc]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rsp + frame.enc]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_2

							lea rdi, [rel _gs_sel_commit]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rsp + frame.cb]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_2

							lea rdi, [rel _gs_sel_wait]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rsp + frame.cb]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_2

							mov rdi, [rsp + frame.pool]
							mov rax, [r13 + mtl.MetalProcs.autorelease_pool_pop]
							call rax // advise:contract mtl.cb_mtl_1
							xor eax, eax
							jmp .mgd_done
						.mgd_err:
							mov rdi, [rsp + frame.pool]
							mov rax, [r13 + mtl.MetalProcs.autorelease_pool_pop]
							call rax // advise:contract mtl.cb_mtl_1
							mov rax, -1
						.mgd_done:
						end
						ret

						// cmd_begin_pass(rdi=MetalCtx*, rsi=MetalRenderPass*, rdx=MetalGfxPipe*, rcx=const MetalDrawDesc*) -> rax=0 / -1
					cmd_begin_pass:
						frame save rbx, r12, r13, r14, outargs 32, locals(stride_tmp: u32, _p0: u32, pass: u64, pipe: u64, rp: u64), align 16
							test rdi, rdi
							jz .cbp_err_np
							test rsi, rsi
							jz .cbp_err_np
							test rdx, rdx
							jz .cbp_err_np
							test rcx, rcx
							jz .cbp_err_np
							mov rbx, rdi
							mov [rsp + frame.pass], rsi
							mov [rsp + frame.pipe], rdx
							mov r12, rcx
							mov r13, [rbx + mtl.MetalCtx.procs]
							mov [rsi + MetalRenderPass.ctx], rbx
							mov [rsi + MetalRenderPass.pipe], rdx
							mov qword [rsi + MetalRenderPass.idx_buf], 0
							mov dword [rsi + MetalRenderPass.idx_type], 0

							mov rax, [r13 + mtl.MetalProcs.autorelease_pool_push]
							call rax // advise:contract mtl.cb_mtl_0
							mov rcx, [rsp + frame.pass]
							mov [rcx + MetalRenderPass.pool], rax

							lea rdi, [rel _gs_cls_rpass]
							mov rax, [r13 + mtl.MetalProcs.objc_get_class]
							call rax // advise:contract mtl.cb_mtl_1
							mov r14, rax
							lea rdi, [rel _gs_sel_rpass]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_2
							test rax, rax
							jz .cbp_err
							mov [rsp + frame.rp], rax

							cmp qword [r12 + MetalDrawDesc.color_tex], 0
							je .cbp_no_col
							lea rdi, [rel _gs_sel_col_atts]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rsp + frame.rp]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_2
							mov r14, rax
							lea rdi, [rel _gs_sel_idx_sub]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							xor edx, edx
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
							mov r14, rax
							lea rdi, [rel _gs_sel_set_tex]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rdx, [r12 + MetalDrawDesc.color_tex]
							mov rdx, [rdx + MetalTex.mtl_tex]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
							lea rdi, [rel _gs_sel_set_load]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov edx, MTL_LOAD_CLEAR
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
							lea rdi, [rel _gs_sel_set_store]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov edx, MTL_STORE_STORE
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
							mov rax, [r12 + MetalDrawDesc.clear_r]
							mov [rsp + 0], rax
							mov rax, [r12 + MetalDrawDesc.clear_g]
							mov [rsp + 8], rax
							mov rax, [r12 + MetalDrawDesc.clear_b]
							mov [rsp + 16], rax
							mov rax, [r12 + MetalDrawDesc.clear_a]
							mov [rsp + 24], rax
							lea rdi, [rel _gs_sel_set_ccol]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_2
						.cbp_no_col:

							cmp qword [r12 + MetalDrawDesc.depth_tex], 0
							je .cbp_no_dep
							lea rdi, [rel _gs_sel_d_att]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rsp + frame.rp]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_2
							mov r14, rax
							lea rdi, [rel _gs_sel_set_tex]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rdx, [r12 + MetalDrawDesc.depth_tex]
							mov rdx, [rdx + MetalTex.mtl_tex]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
							lea rdi, [rel _gs_sel_set_load]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov edx, MTL_LOAD_CLEAR
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
							lea rdi, [rel _gs_sel_set_store]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							xor edx, edx                    // MTL_STORE_DONTCARE = 0
							cmp qword [r12 + MetalDrawDesc.color_tex], 0
							jne .cbp_ds_ok
							mov edx, MTL_STORE_STORE
						.cbp_ds_ok:
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
							lea rdi, [rel _gs_sel_set_cdep]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							movsd xmm0, [rel _gs_f64_one]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract cb_gfx_clear_depth
						.cbp_no_dep:

							lea rdi, [rel _gs_sel_cmd_buf]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rbx + mtl.MetalCtx.queue]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_2
							test rax, rax
							jz .cbp_err
							mov rcx, [rsp + frame.pass]
							mov [rcx + MetalRenderPass.cb], rax
							mov r14, rax

							lea rdi, [rel _gs_sel_renc]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rdx, [rsp + frame.rp]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
							test rax, rax
							jz .cbp_err
							mov rcx, [rsp + frame.pass]
							mov [rcx + MetalRenderPass.enc], rax
							mov r14, rax

							lea rdi, [rel _gs_sel_set_rpso]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rax, [rsp + frame.pipe]
							mov rdx, [rax + MetalGfxPipe.pso]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3

							cmp qword [r12 + MetalDrawDesc.depth_tex], 0
							je .cbp_no_dss
							lea rdi, [rel _gs_sel_set_dss]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rax, [rsp + frame.pipe]
							mov rdx, [rax + MetalGfxPipe.dss]
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_3
						.cbp_no_dss:

							cmp qword [r12 + MetalDrawDesc.vb], 0
							je .cbp_no_vb
							lea rdi, [rel _gs_sel_set_vbuf]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rdx, [r12 + MetalDrawDesc.vb]
							mov rdx, [rdx + mtl.MetalBuf.mtl_buf]
							xor ecx, ecx
							mov r8d, 5
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_5
						.cbp_no_vb:

							mov eax, [r12 + MetalDrawDesc.vb_stride_u32]
							mov [rsp + frame.stride_tmp], eax
							lea rdi, [rel _gs_sel_set_vbytes]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							lea rdx, [rsp + frame.stride_tmp]
							mov ecx, 4
							mov r8d, 6
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_5

							xor eax, eax
							jmp .cbp_done
						.cbp_err:
							mov rcx, [rsp + frame.pass]
							mov rdi, [rcx + MetalRenderPass.pool]
							mov rax, [r13 + mtl.MetalProcs.autorelease_pool_pop]
							call rax // advise:contract mtl.cb_mtl_1
						.cbp_err_np:
							mov rax, -1
						.cbp_done:
						end
						ret

						// cmd_bind_index_buf(rdi=MetalRenderPass*, rsi=MetalBuf* idx_buf, rdx=GPU_IDX_U16/U32) -> rax=0 / -1
					cmd_bind_index_buf:
						do
							let pass @ abi.arg0, ib @ abi.arg1, itype @ abi.arg2, t0 @ abi.t0, res @ abi.ret0
							if pass == 0 then
								res = gt.GPU_ERR_INVALID
								ret
							end
							if ib == 0 then
								t0 = 0
								mem64[pass + MetalRenderPass.idx_buf] = t0
								mem32[pass + MetalRenderPass.idx_type] = t0
								res = gt.GPU_OK
								ret
							end
							t0 = mem64[ib + mtl.MetalBuf.mtl_buf]
							mem64[pass + MetalRenderPass.idx_buf] = t0
							t0 = 0
							if itype == gt.GPU_IDX_U32 then
								t0 = 1
							end
							mem32[pass + MetalRenderPass.idx_type] = t0
							res = gt.GPU_OK
							ret
						end

					// cmd_draw_fast(rdi=MetalRenderPass*, rsi=MetalBuf* vs_unif_or_0, rdx=MetalBuf* fs_unif_or_0, rcx=count) -> rax=0 / -1
					cmd_draw_fast:
						frame save rbx, r12, r13, r14, outargs 16, locals(vs_u: u64, fs_u: u64), align 16
							test rdi, rdi
							jz .cdf_err
							test rcx, rcx
							jz .cdf_err
							mov rbx, rdi
							mov [rsp + frame.vs_u], rsi
							mov [rsp + frame.fs_u], rdx
							mov r12, rcx
							mov rax, [rbx + MetalRenderPass.ctx]
							mov r13, [rax + mtl.MetalCtx.procs]
							mov r14, [rbx + MetalRenderPass.enc]

							cmp qword [rsp + frame.vs_u], 0
							je .cdf_no_vu
							lea rdi, [rel _gs_sel_set_vbuf]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rdx, [rsp + frame.vs_u]
							mov rdx, [rdx + mtl.MetalBuf.mtl_buf]
							xor ecx, ecx
							mov r8d, 4
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_5
						.cdf_no_vu:

							cmp qword [rsp + frame.fs_u], 0
							je .cdf_no_fu
							lea rdi, [rel _gs_sel_set_fbuf]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov rdx, [rsp + frame.fs_u]
							mov rdx, [rdx + mtl.MetalBuf.mtl_buf]
							xor ecx, ecx
							mov r8d, 4
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_5
						.cdf_no_fu:

							cmp qword [rbx + MetalRenderPass.idx_buf], 0
							jne .cdf_idx
							lea rdi, [rel _gs_sel_draw_prim]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov edx, MTL_PRIM_TRIANGLE
							xor ecx, ecx
							mov r8, r12
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_5
							xor eax, eax
							jmp .cdf_done
						.cdf_idx:
							lea rdi, [rel _gs_sel_draw_idx]
							mov rax, [r13 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, r14
							mov edx, MTL_PRIM_TRIANGLE
							mov rcx, r12
							mov r8d, [rbx + MetalRenderPass.idx_type]
							mov r9, [rbx + MetalRenderPass.idx_buf]
							mov qword [rsp + 0], 0          // indexBufferOffset = 0 (7th arg on stack)
							mov rax, [r13 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract cb_gfx_6
							xor eax, eax
							jmp .cdf_done
						.cdf_err:
							mov rax, -1
						.cdf_done:
						end
						ret

						// cmd_end_pass(rdi=MetalRenderPass*) -> rax=0 / -1
					cmd_end_pass:
						frame save rbx, r12, align 16
							test rdi, rdi
							jz .cep_err
							mov rbx, rdi
							mov rax, [rbx + MetalRenderPass.ctx]
							mov r12, [rax + mtl.MetalCtx.procs]

							lea rdi, [rel _gs_sel_end_enc]
							mov rax, [r12 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rbx + MetalRenderPass.enc]
							mov rax, [r12 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_2

							lea rdi, [rel _gs_sel_commit]
							mov rax, [r12 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rbx + MetalRenderPass.cb]
							mov rax, [r12 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_2

							lea rdi, [rel _gs_sel_wait]
							mov rax, [r12 + mtl.MetalProcs.sel_register_name]
							call rax // advise:contract mtl.cb_mtl_1
							mov rsi, rax
							mov rdi, [rbx + MetalRenderPass.cb]
							mov rax, [r12 + mtl.MetalProcs.objc_msg_send]
							call rax // advise:contract mtl.cb_mtl_2

							mov rdi, [rbx + MetalRenderPass.pool]
							mov rax, [r12 + mtl.MetalProcs.autorelease_pool_pop]
							call rax // advise:contract mtl.cb_mtl_1
							xor eax, eax
							jmp .cep_done
						.cep_err:
							mov rax, -1
						.cep_done:
						end
						ret

						align 8
					_gs_f64_one:       f64 1.0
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
					_gs_sel_set_mips:  byte "setMipmapLevelCount:", 0
					_gs_sel_set_minf:  byte "setMinFilter:", 0
					_gs_sel_set_magf:  byte "setMagFilter:", 0
					_gs_sel_set_mipf:  byte "setMipFilter:", 0
					_gs_sel_set_aniso: byte "setMaxAnisotropy:", 0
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
					_gs_sel_set_vtex:  byte "setVertexTexture:atIndex:", 0
					_gs_sel_set_vsamp: byte "setVertexSamplerState:atIndex:", 0
					_gs_sel_draw_prim: byte "drawPrimitives:vertexStart:vertexCount:", 0
					_gs_sel_draw_inst: byte "drawPrimitives:vertexStart:vertexCount:instanceCount:", 0
					_gs_sel_draw_idx:  byte "drawIndexedPrimitives:indexCount:indexType:indexBuffer:indexBufferOffset:", 0
					_gs_sel_draw_idx_inst: byte "drawIndexedPrimitives:indexCount:indexType:indexBuffer:indexBufferOffset:instanceCount:baseVertex:baseInstance:", 0
					_gs_sel_end_enc:   byte "endEncoding", 0
					_gs_sel_commit:    byte "commit", 0
					_gs_sel_wait:      byte "waitUntilCompleted", 0
					_gs_fn_main:       byte "sapphire_main", 0

					end
				end
