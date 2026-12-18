// std/bifrost/static.asm — Layer 2: Compile-Time Zero-Overhead `--gpu` Static Backend Selector
// Selected automatically by `--gpu <target>` + `--target <abi>`.
// Emits 0 bytes on import and binds hot-path Bifrost verbs via zero-byte `alias` directly
// to the concrete backend (0 indirect calls, 0 unused drivers linked in!).

module_version 1, 0, 0

import "core.asm" as core

alias format_bpp   = core.format_bpp
alias slice_buffer = core.slice_buffer

if_gpu amd_rdna2
	if_abi linux
		import "../gpu/mem.asm" as gmem
		import "driver_amd.asm" as impl

		alias open              = impl.open
		alias close             = impl.close
		alias caps              = impl.caps
		alias alloc_slab        = impl.alloc_slab
		alias free_slab         = impl.free_slab
		alias sync_host         = impl.sync_host
		alias new_buffer        = impl.new_buffer
		alias free_buffer       = impl.free_buffer
		alias new_texture       = impl.new_texture
		alias free_texture      = impl.free_texture
		alias new_compute       = impl.new_compute
		alias new_gfx           = impl.new_gfx
		alias free_pipeline     = impl.free_pipeline
		alias begin             = impl.begin
		alias finish            = impl.finish
		alias bind              = impl.bind
		alias constants         = impl.constants
		alias begin_pass        = impl.begin_pass
		alias viewport          = impl.viewport
		alias scissor           = impl.scissor
		alias draw              = impl.draw
		alias draw_indirect     = impl.draw_indirect
		alias end_pass          = impl.end_pass
		alias dispatch          = impl.dispatch
		alias dispatch_indirect = impl.dispatch_indirect
		alias copy              = impl.copy
		alias barrier           = impl.barrier
		alias timestamp         = impl.timestamp
		alias submit            = impl.submit
		alias submit_batch      = impl.submit_batch
		alias wait              = impl.wait
		alias poll              = impl.poll

		region core, align=16
			emit core.text
			emit gmem.text
			emit impl.core
		end
	else
		import "sim.asm" as impl

		alias open              = impl.open
		alias close             = impl.close
		alias caps              = impl.caps
		alias alloc_slab        = impl.alloc_slab
		alias free_slab         = impl.free_slab
		alias sync_host         = impl.sync_host
		alias new_buffer        = impl.new_buffer
		alias free_buffer       = impl.free_buffer
		alias new_texture       = impl.new_texture
		alias free_texture      = impl.free_texture
		alias new_compute       = impl.new_compute
		alias new_gfx           = impl.new_gfx
		alias free_pipeline     = impl.free_pipeline
		alias begin             = impl.begin
		alias finish            = impl.finish
		alias bind              = impl.bind
		alias constants         = impl.constants
		alias begin_pass        = impl.begin_pass
		alias viewport          = impl.viewport
		alias scissor           = impl.scissor
		alias draw              = impl.draw
		alias draw_indirect     = impl.draw_indirect
		alias end_pass          = impl.end_pass
		alias dispatch          = impl.dispatch
		alias dispatch_indirect = impl.dispatch_indirect
		alias copy              = impl.copy
		alias barrier           = impl.barrier
		alias timestamp         = impl.timestamp
		alias submit            = impl.submit
		alias submit_batch      = impl.submit_batch
		alias wait              = impl.wait
		alias poll              = impl.poll

		region core, align=16
			emit core.text
			emit impl.text
		end
	end
elseif_gpu amd_rdna3
	if_abi linux
		import "../gpu/mem.asm" as gmem
		import "driver_amd.asm" as impl

		alias open              = impl.open
		alias close             = impl.close
		alias caps              = impl.caps
		alias alloc_slab        = impl.alloc_slab
		alias free_slab         = impl.free_slab
		alias sync_host         = impl.sync_host
		alias new_buffer        = impl.new_buffer
		alias free_buffer       = impl.free_buffer
		alias new_texture       = impl.new_texture
		alias free_texture      = impl.free_texture
		alias new_compute       = impl.new_compute
		alias new_gfx           = impl.new_gfx
		alias free_pipeline     = impl.free_pipeline
		alias begin             = impl.begin
		alias finish            = impl.finish
		alias bind              = impl.bind
		alias constants         = impl.constants
		alias begin_pass        = impl.begin_pass
		alias viewport          = impl.viewport
		alias scissor           = impl.scissor
		alias draw              = impl.draw
		alias draw_indirect     = impl.draw_indirect
		alias end_pass          = impl.end_pass
		alias dispatch          = impl.dispatch
		alias dispatch_indirect = impl.dispatch_indirect
		alias copy              = impl.copy
		alias barrier           = impl.barrier
		alias timestamp         = impl.timestamp
		alias submit            = impl.submit
		alias submit_batch      = impl.submit_batch
		alias wait              = impl.wait
		alias poll              = impl.poll

		region core, align=16
			emit core.text
			emit gmem.text
			emit impl.core
		end
	else
		import "sim.asm" as impl

		alias open              = impl.open
		alias close             = impl.close
		alias caps              = impl.caps
		alias alloc_slab        = impl.alloc_slab
		alias free_slab         = impl.free_slab
		alias sync_host         = impl.sync_host
		alias new_buffer        = impl.new_buffer
		alias free_buffer       = impl.free_buffer
		alias new_texture       = impl.new_texture
		alias free_texture      = impl.free_texture
		alias new_compute       = impl.new_compute
		alias new_gfx           = impl.new_gfx
		alias free_pipeline     = impl.free_pipeline
		alias begin             = impl.begin
		alias finish            = impl.finish
		alias bind              = impl.bind
		alias constants         = impl.constants
		alias begin_pass        = impl.begin_pass
		alias viewport          = impl.viewport
		alias scissor           = impl.scissor
		alias draw              = impl.draw
		alias draw_indirect     = impl.draw_indirect
		alias end_pass          = impl.end_pass
		alias dispatch          = impl.dispatch
		alias dispatch_indirect = impl.dispatch_indirect
		alias copy              = impl.copy
		alias barrier           = impl.barrier
		alias timestamp         = impl.timestamp
		alias submit            = impl.submit
		alias submit_batch      = impl.submit_batch
		alias wait              = impl.wait
		alias poll              = impl.poll

		region core, align=16
			emit core.text
			emit impl.text
		end
	end
elseif_gpu adreno_a7xx
	// Static bare-metal Qualcomm Adreno A7xx backend (aapcs64 /dev/dxg or win64_a64 D3DKMT)
	if_arch aarch64
		if_abi darwin_a64
			import "sim.asm" as impl

			alias open              = impl.open
			alias close             = impl.close
			alias caps              = impl.caps
			alias alloc_slab        = impl.alloc_slab
			alias free_slab         = impl.free_slab
			alias sync_host         = impl.sync_host
			alias new_buffer        = impl.new_buffer
			alias free_buffer       = impl.free_buffer
			alias new_texture       = impl.new_texture
			alias free_texture      = impl.free_texture
			alias new_compute       = impl.new_compute
			alias new_gfx           = impl.new_gfx
			alias free_pipeline     = impl.free_pipeline
			alias begin             = impl.begin
			alias finish            = impl.finish
			alias bind              = impl.bind
			alias constants         = impl.constants
			alias begin_pass        = impl.begin_pass
			alias viewport          = impl.viewport
			alias scissor           = impl.scissor
			alias draw              = impl.draw
			alias draw_indirect     = impl.draw_indirect
			alias end_pass          = impl.end_pass
			alias dispatch          = impl.dispatch
			alias dispatch_indirect = impl.dispatch_indirect
			alias copy              = impl.copy
			alias barrier           = impl.barrier
			alias timestamp         = impl.timestamp
			alias submit            = impl.submit
			alias submit_batch      = impl.submit_batch
			alias wait              = impl.wait
			alias poll              = impl.poll

			region core, align=16
				emit core.text
				emit impl.text
			end
		else
			import "../gpu/mem.asm" as gmem
			import "driver_gpu_ops.asm" as br
			import "driver_adreno.asm" as impl

			alias open              = impl.open_device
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

			region core, align=16
				emit core.text
				emit gmem.text
				emit br.text
				emit impl.core
			end
		end
	else
		import "sim.asm" as impl

		alias open              = impl.open
		alias close             = impl.close
		alias caps              = impl.caps
		alias alloc_slab        = impl.alloc_slab
		alias free_slab         = impl.free_slab
		alias sync_host         = impl.sync_host
		alias new_buffer        = impl.new_buffer
		alias free_buffer       = impl.free_buffer
		alias new_texture       = impl.new_texture
		alias free_texture      = impl.free_texture
		alias new_compute       = impl.new_compute
		alias new_gfx           = impl.new_gfx
		alias free_pipeline     = impl.free_pipeline
		alias begin             = impl.begin
		alias finish            = impl.finish
		alias bind              = impl.bind
		alias constants         = impl.constants
		alias begin_pass        = impl.begin_pass
		alias viewport          = impl.viewport
		alias scissor           = impl.scissor
		alias draw              = impl.draw
		alias draw_indirect     = impl.draw_indirect
		alias end_pass          = impl.end_pass
		alias dispatch          = impl.dispatch
		alias dispatch_indirect = impl.dispatch_indirect
		alias copy              = impl.copy
		alias barrier           = impl.barrier
		alias timestamp         = impl.timestamp
		alias submit            = impl.submit
		alias submit_batch      = impl.submit_batch
		alias wait              = impl.wait
		alias poll              = impl.poll

		region core, align=16
			emit core.text
			emit impl.text
		end
	end
elseif_gpu cpu
	// Pure-CPU multi-core tiled SIMD backend (NEON / SSE2 / AVX2 + 92-opcode ShaderIr)
	import "driver_cpu.asm" as impl
	import "../os/vm.asm" as vm

	alias open              = impl.open
	alias close             = impl.close
	alias caps              = impl.caps
	alias alloc_slab        = impl.alloc_slab
	alias free_slab         = impl.free_slab
	alias sync_host         = impl.sync_host
	alias new_buffer        = impl.new_buffer
	alias free_buffer       = impl.free_buffer
	alias new_texture       = impl.new_texture
	alias free_texture      = impl.free_texture
	alias new_compute       = impl.new_compute
	alias new_gfx           = impl.new_gfx
	alias free_pipeline     = impl.free_pipeline
	alias begin             = impl.begin
	alias finish            = impl.finish
	alias bind              = impl.bind
	alias constants         = impl.constants
	alias begin_pass        = impl.begin_pass
	alias viewport          = impl.viewport
	alias scissor           = impl.scissor
	alias draw              = impl.draw
	alias draw_indirect     = impl.draw_indirect
	alias end_pass          = impl.end_pass
	alias dispatch          = impl.dispatch
	alias dispatch_indirect = impl.dispatch_indirect
	alias copy              = impl.copy
	alias barrier           = impl.barrier
	alias timestamp         = impl.timestamp
	alias submit            = impl.submit
	alias submit_batch      = impl.submit_batch
	alias wait              = impl.wait
	alias poll              = impl.poll

	region core, align=16
		emit core.text
		emit vm.text
		emit impl.core
	end
else
	// Default / `--gpu shader_ir` / freestanding targets -> deterministic zero-syscall SIM backend
	import "sim.asm" as impl

	alias open              = impl.open
	alias close             = impl.close
	alias caps              = impl.caps
	alias alloc_slab        = impl.alloc_slab
	alias free_slab         = impl.free_slab
	alias sync_host         = impl.sync_host
	alias new_buffer        = impl.new_buffer
	alias free_buffer       = impl.free_buffer
	alias new_texture       = impl.new_texture
	alias free_texture      = impl.free_texture
	alias new_compute       = impl.new_compute
	alias new_gfx           = impl.new_gfx
	alias free_pipeline     = impl.free_pipeline
	alias begin             = impl.begin
	alias finish            = impl.finish
	alias bind              = impl.bind
	alias constants         = impl.constants
	alias begin_pass        = impl.begin_pass
	alias viewport          = impl.viewport
	alias scissor           = impl.scissor
	alias draw              = impl.draw
	alias draw_indirect     = impl.draw_indirect
	alias end_pass          = impl.end_pass
	alias dispatch          = impl.dispatch
	alias dispatch_indirect = impl.dispatch_indirect
	alias copy              = impl.copy
	alias barrier           = impl.barrier
	alias timestamp         = impl.timestamp
	alias submit            = impl.submit
	alias submit_batch      = impl.submit_batch
	alias wait              = impl.wait
	alias poll              = impl.poll

	region core, align=16
		emit core.text
		emit impl.text
	end
end
