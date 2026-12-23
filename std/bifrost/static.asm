// std/bifrost/static.asm — Layer 2: Compile-Time Zero-Overhead `--gpu` Static Backend Selector
// Selected automatically by `--gpu <target>` + `--target <abi>`.
// Bind native hot paths directly; incompatible AMD and Adreno targets reject open.

module_version 1, 0, 0

import "core.asm" as core

alias format_bpp         = core.format_bpp
alias format_is_block4x4 = core.format_is_block4x4
alias copy_wc_to_wb      = core.copy_wc_to_wb
alias calc_mip_levels    = core.calc_mip_levels
alias resolve_mip_levels = core.resolve_mip_levels
alias tex_mip_layout     = core.tex_mip_layout
alias upload_tex_mip     = core.upload_tex_mip
alias slice_buffer       = core.slice_buffer
alias table_init         = core.table_init
alias table_alloc        = core.table_alloc
alias table_get          = core.table_get
alias table_free         = core.table_free
alias registry_init      = core.registry_init
alias registry_add       = core.registry_add
alias registry_find      = core.registry_find
alias resolve_program    = core.resolve_program
alias pack_clear_color   = core.pack_clear_color
alias binding_stride     = core.binding_stride
alias write_tex_table    = core.write_tex_table
alias open_ops           = core.open_ops

if_gpu amd_rdna2
	if_abi linux
		import "drivers/amd.asm" as impl
		alias open = impl.open
		region core, align=16
			emit_once core.text
			emit_once impl.core
		end
	else
		import "core.asm" as impl
		import "drivers/amd.asm" as stub
		alias open = stub.open
		region core, align=16
			emit_once core.text
			emit_once stub.text
		end
	end
elseif_gpu amd_rdna3
	if_abi linux
		import "drivers/amd.asm" as impl
		alias open = impl.open
		region core, align=16
			emit_once core.text
			emit_once impl.core
		end
	else
		import "core.asm" as impl
		import "drivers/amd.asm" as stub
		alias open = stub.open
		region core, align=16
			emit_once core.text
			emit_once stub.text
		end
	end
elseif_gpu adreno_a7xx
	import "drivers/adreno.asm" as adreno
	if_abi aapcs64
		import "drivers/adreno.asm" as impl
	elseif_abi win64_a64
		import "drivers/adreno.asm" as impl
	else
		import "core.asm" as impl
	end
	alias open = adreno.open_device
	region core, align=16
		emit_once core.text
		emit_once adreno.static_core
	end
elseif_gpu cpu
	// Pure-CPU multi-core tiled SIMD backend (NEON / SSE2 / AVX2 + 92-opcode ShaderIr)
	import "drivers/cpu.asm" as impl
	import "../os/vm.asm" as vm

	alias open = impl.open

	region core, align=16
		emit_once core.text
		emit_once vm.text
		emit_once impl.core
	end
else
	// Default / `--gpu shader_ir` / freestanding targets -> deterministic zero-syscall SIM backend
	import "drivers/sim.asm" as impl

	alias open = impl.open

	region core, align=16
		emit_once core.text
		emit_once impl.text
	end
end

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
