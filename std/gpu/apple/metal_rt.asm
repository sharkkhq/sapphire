// std/gpu/apple/metal_rt.asm — Layer 2: Apple Metal Compute Runtime (darwin_a64 & darwin_x64)
// Targets: `darwin_a64` (Apple Silicon ARM64) & `darwin_x64` (macOS x86-64).
// Dependencies: Layer 1 (std/gpu/shader_ir.asm, std/gpu/apple/msl.asm).
// Zero hidden mutable globals; 100% PIC; 0 bytes emitted on import; pin-safe (zero r15/x28).
// Dispatches compute shaders on macOS Metal GPUs via caller-provided MetalProcs*
// (MTLCreateSystemDefaultDevice + libobjc), statically contract-verified on darwin_a64 & darwin_x64.

module_version 1, 0, 0

import "msl.asm" as msl

// ---- Metal Constants ----
MTL_RESOURCE_STORAGE_MODE_SHARED = 0        // Unified memory CPU+GPU coherent (zero copy on Apple Silicon!)

// ---- Caller-Provided Metal / ObjC Function Table (48 bytes, 6 slots) ----
struct MetalProcs, layout=c
	mtl_create_default_device: u64          // +0  id (*)(void)
	objc_get_class:            u64          // +8  Class (*)(const char *name)
	sel_register_name:         u64          // +16 SEL (*)(const char *name)
	objc_msg_send:             u64          // +24 id (*)(id, SEL, ...)
	autorelease_pool_push:     u64          // +32 void *(*)(void)
	autorelease_pool_pop:      u64          // +40 void (*)(void *pool)
end
assert MetalProcs.SIZE == 48

// ---- Caller-Owned Metal Device & Queue Context (32 bytes) ----
struct MetalCtx, layout=c
	procs:         u64                      // +0  const MetalProcs*
	device:        u64                      // +8  id<MTLDevice>
	queue:         u64                      // +16 id<MTLCommandQueue>
	ns_string_cls: u64                      // +24 Class NSString
end
assert MetalCtx.SIZE == 32

// ---- Unified-Memory Shared GPU/CPU Buffer (24 bytes) ----
struct MetalBuf, layout=c
	mtl_buf: u64                            // +0  id<MTLBuffer>
	cpu_ptr: u64                            // +8  void* ([buf contents])
	size:    u64                            // +16 byte length
end
assert MetalBuf.SIZE == 24

// ---- Compiled Metal Compute Pipeline (16 bytes) ----
struct MetalKernel, layout=c
	lib: u64                                // +0  id<MTLLibrary>
	pso: u64                                // +8  id<MTLComputePipelineState>
end
assert MetalKernel.SIZE == 16

// ---- Batched Compute Command Buffer Handle (24 bytes) ----
struct MetalCmdBuf, layout=c
	pool: u64                               // +0  autorelease pool
	cb:   u64                               // +8  id<MTLCommandBuffer>
	enc:  u64                               // +16 id<MTLComputeCommandEncoder>
end
assert MetalCmdBuf.SIZE == 24

// ---- Synchronous Compute Dispatch Descriptor (88 bytes) ----
struct MetalDispatch, layout=c
	buf0:    u64                            // +0  MetalBuf* (binding 0, nullable)
	buf1:    u64                            // +8  MetalBuf* (binding 1, nullable)
	buf2:    u64                            // +16 MetalBuf* (binding 2, nullable)
	buf3:    u64                            // +24 MetalBuf* (binding 3, nullable)
	unif:    u64                            // +32 MetalBuf* (binding 4, nullable)
	grid_x:  u64                            // +40 threadgroup count X
	grid_y:  u64                            // +48 threadgroup count Y
	grid_z:  u64                            // +56 threadgroup count Z
	local_x: u64                            // +64 threads per threadgroup X
	local_y: u64                            // +72 threads per threadgroup Y
	local_z: u64                            // +80 threads per threadgroup Z
end
assert MetalDispatch.SIZE == 88

if_abi darwin

	// ---- Typed ObjC/Metal Callback Contracts ----
	contract cb_mtl_0
		callback
			inputs    none
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 0
			stack_net 0
		end

		contract cb_mtl_1
			callback
				inputs    abi.arg0
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end

			contract cb_mtl_2
				callback
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 0
					stack_net 0
				end

				contract cb_mtl_3
					callback
						inputs    abi.arg0, abi.arg1, abi.arg2
						outputs   abi.ret0
						clobbers  abi.volatile, flags
						stack_max 0
						stack_net 0
					end

					contract cb_mtl_4
						callback
							inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
							outputs   abi.ret0
							clobbers  abi.volatile, flags
							stack_max 0
							stack_net 0
						end

						contract cb_mtl_5
							callback
								inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
								outputs   abi.ret0
								clobbers  abi.volatile, flags
								stack_max 0
								stack_net 0
							end

							// ---- Public Metal Runtime Contracts ----
							contract init
								inputs    abi.arg0, abi.arg1
								outputs   abi.ret0
								clobbers  abi.volatile, abi.lr, flags
								stack_max 96
								stack_net 0
							end

							contract buf_alloc
								inputs    abi.arg0, abi.arg1, abi.arg2
								outputs   abi.ret0
								clobbers  abi.volatile, abi.lr, flags
								stack_max 96
								stack_net 0
							end

							contract compile_msl
								inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
								outputs   abi.ret0
								clobbers  abi.volatile, abi.lr, flags
								stack_max 160
								stack_net 0
							end

							contract dispatch_sync
								inputs    abi.arg0, abi.arg1, abi.arg2
								outputs   abi.ret0
								clobbers  abi.volatile, abi.lr, flags
								stack_max 192
								stack_net 0
							end

							contract dispatch_sync_offsets
								inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
								outputs   abi.ret0
								clobbers  abi.volatile, abi.lr, flags
								stack_max 192
								stack_net 0
							end

							contract cmd_begin
								inputs    abi.arg0, abi.arg1
								outputs   abi.ret0
								clobbers  abi.volatile, abi.lr, flags
								stack_max 128
								stack_net 0
							end

							contract cmd_dispatch
								inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
								outputs   abi.ret0
								clobbers  abi.volatile, abi.lr, flags
								stack_max 192
								stack_net 0
							end

							contract cmd_submit_wait
								inputs    abi.arg0, abi.arg1
								outputs   abi.ret0
								clobbers  abi.volatile, abi.lr, flags
								stack_max 128
								stack_net 0
							end

							contract lower_and_compile
								inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
								outputs   abi.ret0
								clobbers  abi.volatile, abi.lr, flags
								stack_max 640
								stack_net 0
							end

						end

						if_abi darwin_a64

							region text, align=16

							// init(x0=MetalCtx*, x1=const MetalProcs*) -> x0=0 on success, negative on error
							init:
								frame save x19..x22, x29, x30, align 16
									mov x19, x0                     // ctx
									mov x20, x1                     // procs
									cbz x19, .mi_err
									cbz x20, .mi_err
									str x20, [x19, MetalCtx.procs]

									// device = MTLCreateSystemDefaultDevice()
									ldr x9, [x20, MetalProcs.mtl_create_default_device]
									cbz x9, .mi_err
									blr x9 // advise:contract cb_mtl_0
									cbz x0, .mi_err
									mov x21, x0
									str x21, [x19, MetalCtx.device]

									// sel = sel_registerName("newCommandQueue")
									adr x0, _s_new_cmd_queue
									ldr x9, [x20, MetalProcs.sel_register_name]
									blr x9 // advise:contract cb_mtl_1
									mov x1, x0

									// queue = [device newCommandQueue]
									mov x0, x21
									ldr x9, [x20, MetalProcs.objc_msg_send]
									blr x9 // advise:contract cb_mtl_2
									cbz x0, .mi_err
									str x0, [x19, MetalCtx.queue]

									// ns_string_cls = objc_getClass("NSString")
									adr x0, _s_nsstring
									ldr x9, [x20, MetalProcs.objc_get_class]
									blr x9 // advise:contract cb_mtl_1
									cbz x0, .mi_err
									str x0, [x19, MetalCtx.ns_string_cls]

									mov x0, 0
									b .mi_done
								.mi_err:
									mov x0, -1
								.mi_done:
								end
								ret

								// buf_alloc(x0=MetalCtx*, x1=MetalBuf*, x2=size) -> x0=0 on success, -1 on error
							buf_alloc:
								frame save x19..x23, x29, x30, align 16
									mov x19, x0                     // ctx
									mov x20, x1                     // out MetalBuf*
									mov x21, x2                     // size
									cbz x19, .mb_err
									cbz x20, .mb_err
									cbz x21, .mb_err
									ldr x22, [x19, MetalCtx.procs]

									// sel = sel_registerName("newBufferWithLength:options:")
									adr x0, _s_new_buf
									ldr x9, [x22, MetalProcs.sel_register_name]
									blr x9 // advise:contract cb_mtl_1
									mov x1, x0

									// buf = [device newBufferWithLength:size options:MTLResourceStorageModeShared]
									ldr x0, [x19, MetalCtx.device]
									mov x2, x21
									mov x3, MTL_RESOURCE_STORAGE_MODE_SHARED
									ldr x9, [x22, MetalProcs.objc_msg_send]
									blr x9 // advise:contract cb_mtl_4
									cbz x0, .mb_err
									mov x23, x0
									str x23, [x20, MetalBuf.mtl_buf]
									str x21, [x20, MetalBuf.size]

									// ptr = [buf contents]
									adr x0, _s_contents
									ldr x9, [x22, MetalProcs.sel_register_name]
									blr x9 // advise:contract cb_mtl_1
									mov x1, x0
									mov x0, x23
									ldr x9, [x22, MetalProcs.objc_msg_send]
									blr x9 // advise:contract cb_mtl_2
									cbz x0, .mb_err
									str x0, [x20, MetalBuf.cpu_ptr]

									mov x0, 0
									b .mb_done
								.mb_err:
									mov x0, -1
								.mb_done:
								end
								ret

								// compile_msl(x0=MetalCtx*, x1=MetalKernel*, x2=const char* msl_src, x3=const char* fn_name) -> x0=0 / neg err
							compile_msl:
								frame save x19..x26, x29, x30, locals(err_ptr: u64, pool: u64), align 16
									mov x19, x0                     // ctx
									mov x20, x1                     // out MetalKernel*
									mov x21, x2                     // msl_src
									mov x22, x3                     // fn_name
									cbz x19, .mc_err_nopool
									cbz x20, .mc_err_nopool
									ldr x23, [x19, MetalCtx.procs]

									// Push autorelease pool
									ldr x9, [x23, MetalProcs.autorelease_pool_push]
									blr x9 // advise:contract cb_mtl_0
									str x0, [sp, frame.pool]

									// sel_utf8 = sel_registerName("stringWithUTF8String:")
									adr x0, _s_utf8
									ldr x9, [x23, MetalProcs.sel_register_name]
									blr x9 // advise:contract cb_mtl_1
									mov x24, x0

									// ns_src = [NSString stringWithUTF8String:msl_src]
									ldr x0, [x19, MetalCtx.ns_string_cls]
									mov x1, x24
									mov x2, x21
									ldr x9, [x23, MetalProcs.objc_msg_send]
									blr x9 // advise:contract cb_mtl_3
									cbz x0, .mc_err
									mov x25, x0                     // ns_src

									// ns_fn = [NSString stringWithUTF8String:fn_name]
									ldr x0, [x19, MetalCtx.ns_string_cls]
									mov x1, x24
									mov x2, x22
									ldr x9, [x23, MetalProcs.objc_msg_send]
									blr x9 // advise:contract cb_mtl_3
									cbz x0, .mc_err
									mov x26, x0                     // ns_fn

									// lib = [device newLibraryWithSource:ns_src options:nil error:&err_ptr]
									str xzr, [sp, frame.err_ptr]
									adr x0, _s_new_lib
									ldr x9, [x23, MetalProcs.sel_register_name]
									blr x9 // advise:contract cb_mtl_1
									mov x1, x0
									ldr x0, [x19, MetalCtx.device]
									mov x2, x25
									mov x3, 0
									add x4, sp, frame.err_ptr
									ldr x9, [x23, MetalProcs.objc_msg_send]
									blr x9 // advise:contract cb_mtl_5
									cbz x0, .mc_err
									mov x25, x0                     // lib
									str x25, [x20, MetalKernel.lib]

									// fn = [lib newFunctionWithName:ns_fn]
									adr x0, _s_new_fn
									ldr x9, [x23, MetalProcs.sel_register_name]
									blr x9 // advise:contract cb_mtl_1
									mov x1, x0
									mov x0, x25
									mov x2, x26
									ldr x9, [x23, MetalProcs.objc_msg_send]
									blr x9 // advise:contract cb_mtl_3
									cbz x0, .mc_err
									mov x26, x0                     // fn

									// pso = [device newComputePipelineStateWithFunction:fn error:&err_ptr]
									str xzr, [sp, frame.err_ptr]
									adr x0, _s_new_pso
									ldr x9, [x23, MetalProcs.sel_register_name]
									blr x9 // advise:contract cb_mtl_1
									mov x1, x0
									ldr x0, [x19, MetalCtx.device]
									mov x2, x26
									add x3, sp, frame.err_ptr
									ldr x9, [x23, MetalProcs.objc_msg_send]
									blr x9 // advise:contract cb_mtl_4
									cbz x0, .mc_err
									str x0, [x20, MetalKernel.pso]

									// Pop autorelease pool and return 0
									ldr x0, [sp, frame.pool]
									ldr x9, [x23, MetalProcs.autorelease_pool_pop]
									blr x9 // advise:contract cb_mtl_1
									mov x0, 0
									b .mc_done

								.mc_err:
									ldr x0, [sp, frame.pool]
									ldr x9, [x23, MetalProcs.autorelease_pool_pop]
									blr x9 // advise:contract cb_mtl_1
								.mc_err_nopool:
									mov x0, -1
								.mc_done:
								end
								ret

								// dispatch_sync(x0=MetalCtx*, x1=MetalKernel*, x2=const MetalDispatch*) -> x0=0 / -1
							dispatch_sync:
								mov x3, 0

							// Optional five byte offsets, one per data or uniform binding.
							dispatch_sync_offsets:
								frame save x19..x26, x29, x30, locals(offsets: u64, pool: u64, grid: u64[3], tg: u64[3]), align 16
									str x3, [sp, frame.offsets]
									mov x19, x0                     // ctx
									mov x20, x1                     // kernel
									mov x21, x2                     // dispatch desc
									cbz x19, .md_err_nopool
									cbz x20, .md_err_nopool
									cbz x21, .md_err_nopool
									ldr x22, [x19, MetalCtx.procs]

									ldr x9, [x22, MetalProcs.autorelease_pool_push]
									blr x9 // advise:contract cb_mtl_0
									str x0, [sp, frame.pool]

									// cb = [queue commandBuffer]
									adr x0, _s_cmd_buf
									ldr x9, [x22, MetalProcs.sel_register_name]
									blr x9 // advise:contract cb_mtl_1
									mov x1, x0
									ldr x0, [x19, MetalCtx.queue]
									ldr x9, [x22, MetalProcs.objc_msg_send]
									blr x9 // advise:contract cb_mtl_2
									cbz x0, .md_err
									mov x23, x0                     // cb

									// enc = [cb computeCommandEncoder]
									adr x0, _s_comp_enc
									ldr x9, [x22, MetalProcs.sel_register_name]
									blr x9 // advise:contract cb_mtl_1
									mov x1, x0
									mov x0, x23
									ldr x9, [x22, MetalProcs.objc_msg_send]
									blr x9 // advise:contract cb_mtl_2
									cbz x0, .md_err
									mov x24, x0                     // enc

									// [enc setComputePipelineState:pso]
									adr x0, _s_set_pso
									ldr x9, [x22, MetalProcs.sel_register_name]
									blr x9 // advise:contract cb_mtl_1
									mov x1, x0
									mov x0, x24
									ldr x2, [x20, MetalKernel.pso]
									ldr x9, [x22, MetalProcs.objc_msg_send]
									blr x9 // advise:contract cb_mtl_3

									// Bind buffers 0..4 (buf0..buf3 + unif) if non-null
									adr x0, _s_set_buf
									ldr x9, [x22, MetalProcs.sel_register_name]
									blr x9 // advise:contract cb_mtl_1
									mov x25, x0                     // sel_set_buf
									mov x26, 0                      // slot index 0..4
								.md_bind_loop:
									ldr x2, [x21, x26, lsl 3]       // MetalBuf* at MetalDispatch + slot*8
									cbz x2, .md_bind_next
									ldr x2, [x2, MetalBuf.mtl_buf]
									cbz x2, .md_bind_next
									mov x0, x24                     // enc
									mov x1, x25                     // setBuffer:offset:atIndex:
									ldr x3, [sp, frame.offsets]
									cbz x3, .md_zero_offset
									ldr x3, [x3, x26, lsl 3]
								.md_zero_offset:
									mov x4, x26                     // index = slot
									ldr x9, [x22, MetalProcs.objc_msg_send]
									blr x9 // advise:contract cb_mtl_5
								.md_bind_next:
									add x26, x26, 1
									cmp x26, 5
									b.lt .md_bind_loop

									// Copy MTLSize grid (24B) and tg (24B) onto stack (AAPCS64 >16B struct passed by pointer!)
									ldr x0, [x21, MetalDispatch.grid_x]
									ldr x1, [x21, MetalDispatch.grid_y]
									ldr x2, [x21, MetalDispatch.grid_z]
									str x0, [sp, frame.grid + 0]
									str x1, [sp, frame.grid + 8]
									str x2, [sp, frame.grid + 16]

									ldr x0, [x21, MetalDispatch.local_x]
									ldr x1, [x21, MetalDispatch.local_y]
									ldr x2, [x21, MetalDispatch.local_z]
									str x0, [sp, frame.tg + 0]
									str x1, [sp, frame.tg + 8]
									str x2, [sp, frame.tg + 16]

									// [enc dispatchThreadgroups:grid threadsPerThreadgroup:tg]
									adr x0, _s_disp_tg
									ldr x9, [x22, MetalProcs.sel_register_name]
									blr x9 // advise:contract cb_mtl_1
									mov x1, x0
									mov x0, x24
									add x2, sp, frame.grid
									add x3, sp, frame.tg
									ldr x9, [x22, MetalProcs.objc_msg_send]
									blr x9 // advise:contract cb_mtl_4

									// [enc endEncoding]
									adr x0, _s_end_enc
									ldr x9, [x22, MetalProcs.sel_register_name]
									blr x9 // advise:contract cb_mtl_1
									mov x1, x0
									mov x0, x24
									ldr x9, [x22, MetalProcs.objc_msg_send]
									blr x9 // advise:contract cb_mtl_2

									// [cb commit]
									adr x0, _s_commit
									ldr x9, [x22, MetalProcs.sel_register_name]
									blr x9 // advise:contract cb_mtl_1
									mov x1, x0
									mov x0, x23
									ldr x9, [x22, MetalProcs.objc_msg_send]
									blr x9 // advise:contract cb_mtl_2

									// [cb waitUntilCompleted]
									adr x0, _s_wait
									ldr x9, [x22, MetalProcs.sel_register_name]
									blr x9 // advise:contract cb_mtl_1
									mov x1, x0
									mov x0, x23
									ldr x9, [x22, MetalProcs.objc_msg_send]
									blr x9 // advise:contract cb_mtl_2

									ldr x0, [sp, frame.pool]
									ldr x9, [x22, MetalProcs.autorelease_pool_pop]
									blr x9 // advise:contract cb_mtl_1
									mov x0, 0
									b .md_done

								.md_err:
									ldr x0, [sp, frame.pool]
									ldr x9, [x22, MetalProcs.autorelease_pool_pop]
									blr x9 // advise:contract cb_mtl_1
								.md_err_nopool:
									mov x0, -1
								.md_done:
								end
								ret

								// cmd_begin(x0=MetalCtx*, x1=MetalCmdBuf*) -> x0=0 / -1
							cmd_begin:
								frame save x19..x23, x29, x30, align 16
									mov x19, x0                     // ctx
									mov x20, x1                     // MetalCmdBuf*
									ldr x21, [x19, MetalCtx.procs]
									ldr x9, [x21, MetalProcs.autorelease_pool_push]
									blr x9 // advise:contract cb_mtl_0
									str x0, [x20, MetalCmdBuf.pool]

									adr x0, _s_cmd_buf
									ldr x9, [x21, MetalProcs.sel_register_name]
									blr x9 // advise:contract cb_mtl_1
									mov x1, x0
									ldr x0, [x19, MetalCtx.queue]
									ldr x9, [x21, MetalProcs.objc_msg_send]
									blr x9 // advise:contract cb_mtl_2
									cbz x0, .mcb_err
									mov x22, x0
									str x22, [x20, MetalCmdBuf.cb]

									adr x0, _s_comp_enc
									ldr x9, [x21, MetalProcs.sel_register_name]
									blr x9 // advise:contract cb_mtl_1
									mov x1, x0
									mov x0, x22
									ldr x9, [x21, MetalProcs.objc_msg_send]
									blr x9 // advise:contract cb_mtl_2
									cbz x0, .mcb_err
									str x0, [x20, MetalCmdBuf.enc]
									mov x0, 0
									b .mcb_done
								.mcb_err:
									ldr x0, [x20, MetalCmdBuf.pool]
									ldr x9, [x21, MetalProcs.autorelease_pool_pop]
									blr x9 // advise:contract cb_mtl_1
									mov x0, -1
								.mcb_done:
								end
								ret

								// cmd_dispatch(x0=MetalCtx*, x1=MetalCmdBuf*, x2=MetalKernel*, x3=const MetalDispatch*) -> x0=0 / -1
							cmd_dispatch:
								frame save x19..x26, x29, x30, locals(grid: u64[3], tg: u64[3]), align 16
									mov x19, x0                     // ctx
									mov x20, x1                     // cmdbuf
									mov x21, x2                     // kernel
									mov x22, x3                     // dispatch
									ldr x23, [x19, MetalCtx.procs]
									ldr x24, [x20, MetalCmdBuf.enc]

									adr x0, _s_set_pso
									ldr x9, [x23, MetalProcs.sel_register_name]
									blr x9 // advise:contract cb_mtl_1
									mov x1, x0
									mov x0, x24
									ldr x2, [x21, MetalKernel.pso]
									ldr x9, [x23, MetalProcs.objc_msg_send]
									blr x9 // advise:contract cb_mtl_3

									adr x0, _s_set_buf
									ldr x9, [x23, MetalProcs.sel_register_name]
									blr x9 // advise:contract cb_mtl_1
									mov x25, x0
									mov x26, 0
								.mcd_blp:
									ldr x2, [x22, x26, lsl 3]
									cbz x2, .mcd_bnx
									ldr x2, [x2, MetalBuf.mtl_buf]
									cbz x2, .mcd_bnx
									mov x0, x24
									mov x1, x25
									mov x3, 0
									mov x4, x26
									ldr x9, [x23, MetalProcs.objc_msg_send]
									blr x9 // advise:contract cb_mtl_5
								.mcd_bnx:
									add x26, x26, 1
									cmp x26, 5
									b.lt .mcd_blp

									ldr x0, [x22, MetalDispatch.grid_x]
									ldr x1, [x22, MetalDispatch.grid_y]
									ldr x2, [x22, MetalDispatch.grid_z]
									str x0, [sp, frame.grid + 0]
									str x1, [sp, frame.grid + 8]
									str x2, [sp, frame.grid + 16]
									ldr x0, [x22, MetalDispatch.local_x]
									ldr x1, [x22, MetalDispatch.local_y]
									ldr x2, [x22, MetalDispatch.local_z]
									str x0, [sp, frame.tg + 0]
									str x1, [sp, frame.tg + 8]
									str x2, [sp, frame.tg + 16]

									adr x0, _s_disp_tg
									ldr x9, [x23, MetalProcs.sel_register_name]
									blr x9 // advise:contract cb_mtl_1
									mov x1, x0
									mov x0, x24
									add x2, sp, frame.grid
									add x3, sp, frame.tg
									ldr x9, [x23, MetalProcs.objc_msg_send]
									blr x9 // advise:contract cb_mtl_4
									mov x0, 0
								end
								ret

								// cmd_submit_wait(x0=MetalCtx*, x1=MetalCmdBuf*) -> x0=0
							cmd_submit_wait:
								frame save x19..x22, x29, x30, align 16
									mov x19, x0                     // ctx
									mov x20, x1                     // cmdbuf
									ldr x21, [x19, MetalCtx.procs]

									adr x0, _s_end_enc
									ldr x9, [x21, MetalProcs.sel_register_name]
									blr x9 // advise:contract cb_mtl_1
									mov x1, x0
									ldr x0, [x20, MetalCmdBuf.enc]
									ldr x9, [x21, MetalProcs.objc_msg_send]
									blr x9 // advise:contract cb_mtl_2

									adr x0, _s_commit
									ldr x9, [x21, MetalProcs.sel_register_name]
									blr x9 // advise:contract cb_mtl_1
									mov x1, x0
									ldr x0, [x20, MetalCmdBuf.cb]
									ldr x9, [x21, MetalProcs.objc_msg_send]
									blr x9 // advise:contract cb_mtl_2

									adr x0, _s_wait
									ldr x9, [x21, MetalProcs.sel_register_name]
									blr x9 // advise:contract cb_mtl_1
									mov x1, x0
									ldr x0, [x20, MetalCmdBuf.cb]
									ldr x9, [x21, MetalProcs.objc_msg_send]
									blr x9 // advise:contract cb_mtl_2

									ldr x0, [x20, MetalCmdBuf.pool]
									ldr x9, [x21, MetalProcs.autorelease_pool_pop]
									blr x9 // advise:contract cb_mtl_1
									mov x0, 0
								end
								ret

							_s_new_cmd_queue: byte "newCommandQueue", 0
							_s_nsstring:      byte "NSString", 0
							_s_new_buf:       byte "newBufferWithLength:options:", 0
							_s_contents:      byte "contents", 0
							_s_utf8:          byte "stringWithUTF8String:", 0
							_s_new_lib:       byte "newLibraryWithSource:options:error:", 0
							_s_new_fn:        byte "newFunctionWithName:", 0
							_s_new_pso:       byte "newComputePipelineStateWithFunction:error:", 0
							_s_cmd_buf:       byte "commandBuffer", 0
							_s_comp_enc:      byte "computeCommandEncoder", 0
							_s_set_pso:       byte "setComputePipelineState:", 0
							_s_set_buf:       byte "setBuffer:offset:atIndex:", 0
							_s_disp_tg:       byte "dispatchThreadgroups:threadsPerThreadgroup:", 0
							_s_end_enc:       byte "endEncoding", 0
							_s_commit:        byte "commit", 0
							_s_wait:          byte "waitUntilCompleted", 0
							end

							region lower_text, align=16
							// lower_and_compile(x0=MetalCtx*, x1=MetalKernel*, x2=ShaderIr*, x3=scratch_buf, x4=scratch_cap) -> x0=0 / neg err
							lower_and_compile:
								frame save x19..x22, x29, x30, locals(art: u8[32]), align 16
									mov x19, x0                     // ctx
									mov x20, x1                     // kernel
									mov x21, x3                     // scratch_buf

									mov x0, x2                      // ShaderIr*
									mov x1, x3                      // out_buf
									mov x2, x4                      // out_cap
									add x3, sp, frame.art           // ShaderArtifact*
									bl msl.lower
									cmp x0, 0
									b.lt .mlc_done

									mov x0, x19
									mov x1, x20
									mov x2, x21
									adr x3, _s_sapphire_main
									bl compile_msl
								.mlc_done:
								end
								ret

							_s_sapphire_main:   byte "sapphire_main", 0
							end
						elseif_abi darwin_x64

							region text, align=16

							// init(rdi=MetalCtx*, rsi=const MetalProcs*) -> rax=0 on success, -1 on error
							init:
								frame save rbx, r12, r13, align 16
									mov rbx, rdi                    // ctx
									mov r12, rsi                    // procs
									test rbx, rbx
									jz .mi_err
									test r12, r12
									jz .mi_err
									mov [rbx + MetalCtx.procs], r12

									mov rax, [r12 + MetalProcs.mtl_create_default_device]
									test rax, rax
									jz .mi_err
									call rax // advise:contract cb_mtl_0
									test rax, rax
									jz .mi_err
									mov r13, rax
									mov [rbx + MetalCtx.device], r13

									lea rdi, [rel _s_new_cmd_queue]
									mov rax, [r12 + MetalProcs.sel_register_name]
									call rax // advise:contract cb_mtl_1
									mov rsi, rax
									mov rdi, r13
									mov rax, [r12 + MetalProcs.objc_msg_send]
									call rax // advise:contract cb_mtl_2
									test rax, rax
									jz .mi_err
									mov [rbx + MetalCtx.queue], rax

									lea rdi, [rel _s_nsstring]
									mov rax, [r12 + MetalProcs.objc_get_class]
									call rax // advise:contract cb_mtl_1
									test rax, rax
									jz .mi_err
									mov [rbx + MetalCtx.ns_string_cls], rax

									xor eax, eax
									jmp .mi_done
								.mi_err:
									mov rax, -1
								.mi_done:
								end
								ret

								// buf_alloc(rdi=MetalCtx*, rsi=MetalBuf*, rdx=size) -> rax=0 / -1
							buf_alloc:
								frame save rbx, r12, r13, r14, align 16
									mov rbx, rdi                    // ctx
									mov r12, rsi                    // out MetalBuf*
									mov r13, rdx                    // size
									test rbx, rbx
									jz .mb_err
									test r12, r12
									jz .mb_err
									test r13, r13
									jz .mb_err
									mov r14, [rbx + MetalCtx.procs]

									lea rdi, [rel _s_new_buf]
									mov rax, [r14 + MetalProcs.sel_register_name]
									call rax // advise:contract cb_mtl_1
									mov rsi, rax
									mov rdi, [rbx + MetalCtx.device]
									mov rdx, r13
									mov ecx, MTL_RESOURCE_STORAGE_MODE_SHARED
									mov rax, [r14 + MetalProcs.objc_msg_send]
									call rax // advise:contract cb_mtl_4
									test rax, rax
									jz .mb_err
									mov rbx, rax                    // mtl_buf
									mov [r12 + MetalBuf.mtl_buf], rbx
									mov [r12 + MetalBuf.size], r13

									lea rdi, [rel _s_contents]
									mov rax, [r14 + MetalProcs.sel_register_name]
									call rax // advise:contract cb_mtl_1
									mov rsi, rax
									mov rdi, rbx
									mov rax, [r14 + MetalProcs.objc_msg_send]
									call rax // advise:contract cb_mtl_2
									test rax, rax
									jz .mb_err
									mov [r12 + MetalBuf.cpu_ptr], rax

									xor eax, eax
									jmp .mb_done
								.mb_err:
									mov rax, -1
								.mb_done:
								end
								ret

								// compile_msl(rdi=MetalCtx*, rsi=MetalKernel*, rdx=const char* msl_src, rcx=const char* fn_name) -> rax=0 / -1
							compile_msl:
								frame save rbx, r12, r13, r14, locals(err_ptr: u64, pool: u64, msl_src: u64, fn_name: u64, ns_src: u64, ns_fn: u64), align 16
									mov rbx, rdi                    // ctx
									mov r12, rsi                    // out MetalKernel*
									mov [rsp + frame.msl_src], rdx
									mov [rsp + frame.fn_name], rcx
									test rbx, rbx
									jz .mc_err_nopool
									test r12, r12
									jz .mc_err_nopool
									mov r13, [rbx + MetalCtx.procs]

									mov rax, [r13 + MetalProcs.autorelease_pool_push]
									call rax // advise:contract cb_mtl_0
									mov [rsp + frame.pool], rax

									lea rdi, [rel _s_utf8]
									mov rax, [r13 + MetalProcs.sel_register_name]
									call rax // advise:contract cb_mtl_1
									mov r14, rax                    // sel_utf8

									mov rdi, [rbx + MetalCtx.ns_string_cls]
									mov rsi, r14
									mov rdx, [rsp + frame.msl_src]
									mov rax, [r13 + MetalProcs.objc_msg_send]
									call rax // advise:contract cb_mtl_3
									test rax, rax
									jz .mc_err
									mov [rsp + frame.ns_src], rax

									mov rdi, [rbx + MetalCtx.ns_string_cls]
									mov rsi, r14
									mov rdx, [rsp + frame.fn_name]
									mov rax, [r13 + MetalProcs.objc_msg_send]
									call rax // advise:contract cb_mtl_3
									test rax, rax
									jz .mc_err
									mov [rsp + frame.ns_fn], rax

									mov qword [rsp + frame.err_ptr], 0
									lea rdi, [rel _s_new_lib]
									mov rax, [r13 + MetalProcs.sel_register_name]
									call rax // advise:contract cb_mtl_1
									mov rsi, rax
									mov rdi, [rbx + MetalCtx.device]
									mov rdx, [rsp + frame.ns_src]
									xor ecx, ecx
									lea r8, [rsp + frame.err_ptr]
									mov rax, [r13 + MetalProcs.objc_msg_send]
									call rax // advise:contract cb_mtl_5
									test rax, rax
									jz .mc_err
									mov r14, rax                    // lib
									mov [r12 + MetalKernel.lib], r14

									lea rdi, [rel _s_new_fn]
									mov rax, [r13 + MetalProcs.sel_register_name]
									call rax // advise:contract cb_mtl_1
									mov rsi, rax
									mov rdi, r14
									mov rdx, [rsp + frame.ns_fn]
									mov rax, [r13 + MetalProcs.objc_msg_send]
									call rax // advise:contract cb_mtl_3
									test rax, rax
									jz .mc_err
									mov r14, rax                    // fn

									mov qword [rsp + frame.err_ptr], 0
									lea rdi, [rel _s_new_pso]
									mov rax, [r13 + MetalProcs.sel_register_name]
									call rax // advise:contract cb_mtl_1
									mov rsi, rax
									mov rdi, [rbx + MetalCtx.device]
									mov rdx, r14
									lea rcx, [rsp + frame.err_ptr]
									mov rax, [r13 + MetalProcs.objc_msg_send]
									call rax // advise:contract cb_mtl_4
									test rax, rax
									jz .mc_err
									mov [r12 + MetalKernel.pso], rax

									mov rdi, [rsp + frame.pool]
									mov rax, [r13 + MetalProcs.autorelease_pool_pop]
									call rax // advise:contract cb_mtl_1
									xor eax, eax
									jmp .mc_done

								.mc_err:
									mov rdi, [rsp + frame.pool]
									mov rax, [r13 + MetalProcs.autorelease_pool_pop]
									call rax // advise:contract cb_mtl_1
								.mc_err_nopool:
									mov rax, -1
								.mc_done:
								end
								ret

								// dispatch_sync(rdi=MetalCtx*, rsi=MetalKernel*, rdx=const MetalDispatch*) -> rax=0 / -1
							dispatch_sync:
								xor ecx, ecx

							// Optional five byte offsets, one per data or uniform binding.
							dispatch_sync_offsets:
								frame save rbx, r12, r13, r14, outargs 48, locals(offsets: u64, pool: u64, cb: u64, enc: u64, sel_buf: u64, kern: u64), align 16
									mov [rsp + frame.offsets], rcx
									mov rbx, rdi                    // ctx
									mov [rsp + frame.kern], rsi
									mov r12, rdx                    // dispatch desc
									test rbx, rbx
									jz .md_err_nopool
									test rsi, rsi
									jz .md_err_nopool
									test r12, r12
									jz .md_err_nopool
									mov r13, [rbx + MetalCtx.procs]

									mov rax, [r13 + MetalProcs.autorelease_pool_push]
									call rax // advise:contract cb_mtl_0
									mov [rsp + frame.pool], rax

									lea rdi, [rel _s_cmd_buf]
									mov rax, [r13 + MetalProcs.sel_register_name]
									call rax // advise:contract cb_mtl_1
									mov rsi, rax
									mov rdi, [rbx + MetalCtx.queue]
									mov rax, [r13 + MetalProcs.objc_msg_send]
									call rax // advise:contract cb_mtl_2
									test rax, rax
									jz .md_err
									mov [rsp + frame.cb], rax

									lea rdi, [rel _s_comp_enc]
									mov rax, [r13 + MetalProcs.sel_register_name]
									call rax // advise:contract cb_mtl_1
									mov rsi, rax
									mov rdi, [rsp + frame.cb]
									mov rax, [r13 + MetalProcs.objc_msg_send]
									call rax // advise:contract cb_mtl_2
									test rax, rax
									jz .md_err
									mov [rsp + frame.enc], rax

									lea rdi, [rel _s_set_pso]
									mov rax, [r13 + MetalProcs.sel_register_name]
									call rax // advise:contract cb_mtl_1
									mov rsi, rax
									mov rdi, [rsp + frame.enc]
									mov rax, [rsp + frame.kern]
									mov rdx, [rax + MetalKernel.pso]
									mov rax, [r13 + MetalProcs.objc_msg_send]
									call rax // advise:contract cb_mtl_3

									lea rdi, [rel _s_set_buf]
									mov rax, [r13 + MetalProcs.sel_register_name]
									call rax // advise:contract cb_mtl_1
									mov [rsp + frame.sel_buf], rax
									xor r14d, r14d
								.md_bind_loop:
									mov rdx, [r12 + r14 * 8]
									test rdx, rdx
									jz .md_bind_next
									mov rdx, [rdx + MetalBuf.mtl_buf]
									test rdx, rdx
									jz .md_bind_next
									mov rdi, [rsp + frame.enc]
									mov rsi, [rsp + frame.sel_buf]
									mov rcx, [rsp + frame.offsets]
									test rcx, rcx
									jz .md_zero_offset
									mov rcx, [rcx + r14 * 8]
								.md_zero_offset:
									mov r8, r14
									mov rax, [r13 + MetalProcs.objc_msg_send]
									call rax // advise:contract cb_mtl_5
								.md_bind_next:
									inc r14
									cmp r14, 5
									jl .md_bind_loop

									// SysV AMD64: MTLSize (24B) passed by value on stack at [rsp+0..23] and [rsp+24..47]
									mov rax, [r12 + MetalDispatch.grid_x]
									mov [rsp + 0], rax
									mov rax, [r12 + MetalDispatch.grid_y]
									mov [rsp + 8], rax
									mov rax, [r12 + MetalDispatch.grid_z]
									mov [rsp + 16], rax
									mov rax, [r12 + MetalDispatch.local_x]
									mov [rsp + 24], rax
									mov rax, [r12 + MetalDispatch.local_y]
									mov [rsp + 32], rax
									mov rax, [r12 + MetalDispatch.local_z]
									mov [rsp + 40], rax

									lea rdi, [rel _s_disp_tg]
									mov rax, [r13 + MetalProcs.sel_register_name]
									call rax // advise:contract cb_mtl_1
									mov rsi, rax
									mov rdi, [rsp + frame.enc]
									mov rax, [r13 + MetalProcs.objc_msg_send]
									call rax // advise:contract cb_mtl_2

									lea rdi, [rel _s_end_enc]
									mov rax, [r13 + MetalProcs.sel_register_name]
									call rax // advise:contract cb_mtl_1
									mov rsi, rax
									mov rdi, [rsp + frame.enc]
									mov rax, [r13 + MetalProcs.objc_msg_send]
									call rax // advise:contract cb_mtl_2

									lea rdi, [rel _s_commit]
									mov rax, [r13 + MetalProcs.sel_register_name]
									call rax // advise:contract cb_mtl_1
									mov rsi, rax
									mov rdi, [rsp + frame.cb]
									mov rax, [r13 + MetalProcs.objc_msg_send]
									call rax // advise:contract cb_mtl_2

									lea rdi, [rel _s_wait]
									mov rax, [r13 + MetalProcs.sel_register_name]
									call rax // advise:contract cb_mtl_1
									mov rsi, rax
									mov rdi, [rsp + frame.cb]
									mov rax, [r13 + MetalProcs.objc_msg_send]
									call rax // advise:contract cb_mtl_2

									mov rdi, [rsp + frame.pool]
									mov rax, [r13 + MetalProcs.autorelease_pool_pop]
									call rax // advise:contract cb_mtl_1
									xor eax, eax
									jmp .md_done

								.md_err:
									mov rdi, [rsp + frame.pool]
									mov rax, [r13 + MetalProcs.autorelease_pool_pop]
									call rax // advise:contract cb_mtl_1
								.md_err_nopool:
									mov rax, -1
								.md_done:
								end
								ret

								// cmd_begin(rdi=MetalCtx*, rsi=MetalCmdBuf*) -> rax=0 / -1
							cmd_begin:
								frame save rbx, r12, r13, r14, align 16
									mov rbx, rdi
									mov r12, rsi
									mov r13, [rbx + MetalCtx.procs]
									mov rax, [r13 + MetalProcs.autorelease_pool_push]
									call rax // advise:contract cb_mtl_0
									mov [r12 + MetalCmdBuf.pool], rax

									lea rdi, [rel _s_cmd_buf]
									mov rax, [r13 + MetalProcs.sel_register_name]
									call rax // advise:contract cb_mtl_1
									mov rsi, rax
									mov rdi, [rbx + MetalCtx.queue]
									mov rax, [r13 + MetalProcs.objc_msg_send]
									call rax // advise:contract cb_mtl_2
									test rax, rax
									jz .mcb_err
									mov r14, rax
									mov [r12 + MetalCmdBuf.cb], r14

									lea rdi, [rel _s_comp_enc]
									mov rax, [r13 + MetalProcs.sel_register_name]
									call rax // advise:contract cb_mtl_1
									mov rsi, rax
									mov rdi, r14
									mov rax, [r13 + MetalProcs.objc_msg_send]
									call rax // advise:contract cb_mtl_2
									test rax, rax
									jz .mcb_err
									mov [r12 + MetalCmdBuf.enc], rax
									xor eax, eax
									jmp .mcb_done
								.mcb_err:
									mov rdi, [r12 + MetalCmdBuf.pool]
									mov rax, [r13 + MetalProcs.autorelease_pool_pop]
									call rax // advise:contract cb_mtl_1
									mov rax, -1
								.mcb_done:
								end
								ret

								// cmd_dispatch(rdi=MetalCtx*, rsi=MetalCmdBuf*, rdx=MetalKernel*, rcx=const MetalDispatch*) -> rax=0 / -1
							cmd_dispatch:
								frame save rbx, r12, r13, r14, outargs 48, locals(enc: u64, kern: u64, sel_buf: u64), align 16
									mov rbx, [rdi + MetalCtx.procs]
									mov rax, [rsi + MetalCmdBuf.enc]
									mov [rsp + frame.enc], rax
									mov [rsp + frame.kern], rdx
									mov r12, rcx

									lea rdi, [rel _s_set_pso]
									mov rax, [rbx + MetalProcs.sel_register_name]
									call rax // advise:contract cb_mtl_1
									mov rsi, rax
									mov rdi, [rsp + frame.enc]
									mov rax, [rsp + frame.kern]
									mov rdx, [rax + MetalKernel.pso]
									mov rax, [rbx + MetalProcs.objc_msg_send]
									call rax // advise:contract cb_mtl_3

									lea rdi, [rel _s_set_buf]
									mov rax, [rbx + MetalProcs.sel_register_name]
									call rax // advise:contract cb_mtl_1
									mov [rsp + frame.sel_buf], rax
									xor r14d, r14d
								.mcd_blp:
									mov rdx, [r12 + r14 * 8]
									test rdx, rdx
									jz .mcd_bnx
									mov rdx, [rdx + MetalBuf.mtl_buf]
									test rdx, rdx
									jz .mcd_bnx
									mov rdi, [rsp + frame.enc]
									mov rsi, [rsp + frame.sel_buf]
									xor ecx, ecx
									mov r8, r14
									mov rax, [rbx + MetalProcs.objc_msg_send]
									call rax // advise:contract cb_mtl_5
								.mcd_bnx:
									inc r14
									cmp r14, 5
									jl .mcd_blp

									mov rax, [r12 + MetalDispatch.grid_x]
									mov [rsp + 0], rax
									mov rax, [r12 + MetalDispatch.grid_y]
									mov [rsp + 8], rax
									mov rax, [r12 + MetalDispatch.grid_z]
									mov [rsp + 16], rax
									mov rax, [r12 + MetalDispatch.local_x]
									mov [rsp + 24], rax
									mov rax, [r12 + MetalDispatch.local_y]
									mov [rsp + 32], rax
									mov rax, [r12 + MetalDispatch.local_z]
									mov [rsp + 40], rax

									lea rdi, [rel _s_disp_tg]
									mov rax, [rbx + MetalProcs.sel_register_name]
									call rax // advise:contract cb_mtl_1
									mov rsi, rax
									mov rdi, [rsp + frame.enc]
									mov rax, [rbx + MetalProcs.objc_msg_send]
									call rax // advise:contract cb_mtl_2
									xor eax, eax
								end
								ret

								// cmd_submit_wait(rdi=MetalCtx*, rsi=MetalCmdBuf*) -> rax=0
							cmd_submit_wait:
								frame save rbx, r12, r13, align 16
									mov rbx, rdi
									mov r12, rsi
									mov r13, [rbx + MetalCtx.procs]

									lea rdi, [rel _s_end_enc]
									mov rax, [r13 + MetalProcs.sel_register_name]
									call rax // advise:contract cb_mtl_1
									mov rsi, rax
									mov rdi, [r12 + MetalCmdBuf.enc]
									mov rax, [r13 + MetalProcs.objc_msg_send]
									call rax // advise:contract cb_mtl_2

									lea rdi, [rel _s_commit]
									mov rax, [r13 + MetalProcs.sel_register_name]
									call rax // advise:contract cb_mtl_1
									mov rsi, rax
									mov rdi, [r12 + MetalCmdBuf.cb]
									mov rax, [r13 + MetalProcs.objc_msg_send]
									call rax // advise:contract cb_mtl_2

									lea rdi, [rel _s_wait]
									mov rax, [r13 + MetalProcs.sel_register_name]
									call rax // advise:contract cb_mtl_1
									mov rsi, rax
									mov rdi, [r12 + MetalCmdBuf.cb]
									mov rax, [r13 + MetalProcs.objc_msg_send]
									call rax // advise:contract cb_mtl_2

									mov rdi, [r12 + MetalCmdBuf.pool]
									mov rax, [r13 + MetalProcs.autorelease_pool_pop]
									call rax // advise:contract cb_mtl_1
									xor eax, eax
								end
								ret

							_s_new_cmd_queue: byte "newCommandQueue", 0
							_s_nsstring:      byte "NSString", 0
							_s_new_buf:       byte "newBufferWithLength:options:", 0
							_s_contents:      byte "contents", 0
							_s_utf8:          byte "stringWithUTF8String:", 0
							_s_new_lib:       byte "newLibraryWithSource:options:error:", 0
							_s_new_fn:        byte "newFunctionWithName:", 0
							_s_new_pso:       byte "newComputePipelineStateWithFunction:error:", 0
							_s_cmd_buf:       byte "commandBuffer", 0
							_s_comp_enc:      byte "computeCommandEncoder", 0
							_s_set_pso:       byte "setComputePipelineState:", 0
							_s_set_buf:       byte "setBuffer:offset:atIndex:", 0
							_s_disp_tg:       byte "dispatchThreadgroups:threadsPerThreadgroup:", 0
							_s_end_enc:       byte "endEncoding", 0
							_s_commit:        byte "commit", 0
							_s_wait:          byte "waitUntilCompleted", 0
							end

							region lower_text, align=16
							// lower_and_compile(rdi=MetalCtx*, rsi=MetalKernel*, rdx=ShaderIr*, rcx=scratch_buf, r8=scratch_cap) -> rax=0 / neg err
							lower_and_compile:
								frame save rbx, r12, r13, locals(art: u8[32]), align 16
									mov rbx, rdi
									mov r12, rsi
									mov r13, rcx

									mov rdi, rdx
									mov rsi, rcx
									mov rdx, r8
									lea rcx, [rsp + frame.art]
									call msl.lower
									cmp rax, 0
									jl .mlc_done

									mov rdi, rbx
									mov rsi, r12
									mov rdx, r13
									lea rcx, [rel _s_sapphire_main]
									call compile_msl
								.mlc_done:
								end
								ret

							_s_sapphire_main:   byte "sapphire_main", 0
							end
						end
