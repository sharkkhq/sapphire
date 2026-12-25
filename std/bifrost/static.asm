// std/bifrost/static.asm — Layer 2: Compile-Time Zero-Overhead `--gpu` Static Backend Selector
// Selected automatically by `--gpu <target>` + `--target <abi>`.
// Bind native hot paths directly; incompatible native target/ABI pairs reject open.

module_version 1, 0, 0

import "core.asm" as core

alias bind_programs       = core.bind_programs
alias silicon_profile     = core.silicon_profile
alias silicon_profile_caps = core.silicon_profile_caps
alias silicon_ops         = core.silicon_ops
alias format_info         = core.format_info
alias format_usage        = core.format_usage
alias limits              = core.limits
alias query_queues        = core.query_queues
alias query_surface_modes = core.query_surface_modes
alias validate_texture    = core.validate_texture
alias validate_buffer     = core.validate_buffer
alias subresource_footprint      = core.subresource_footprint
alias slice_slab                 = core.slice_slab
alias buffer_view                = core.buffer_view
alias texture_view               = core.texture_view
alias validate_sampler           = core.validate_sampler
alias encode_sampler             = core.encode_sampler
alias cube_face_uv               = core.cube_face_uv
alias cube_dir_face              = core.cube_dir_face
alias write_view_table           = core.write_view_table
alias check_owner_handle         = core.check_owner_handle
alias validate_buffer_image_copy = core.validate_buffer_image_copy
alias validate_image_blit        = core.validate_image_blit
alias copy_buffer_to_view        = core.copy_buffer_to_view
alias copy_view_to_buffer        = core.copy_view_to_buffer
alias copy_view_to_view          = core.copy_view_to_view
alias blit_view                  = core.blit_view
alias fill_buffer_view           = core.fill_buffer_view
alias clear_view                 = core.clear_view
alias generate_view_mips         = core.generate_view_mips
alias validate_signature         = core.validate_signature
alias merge_signatures           = core.merge_signatures
alias compile_layout             = core.compile_layout
alias layouts_compatible         = core.layouts_compatible
alias write_bindings             = core.write_bindings
alias binding_table_view         = core.binding_table_view
alias set_table_in_flight        = core.set_table_in_flight
alias validate_table_for_use     = core.validate_table_for_use
alias vertex_format_size         = core.vertex_format_size
alias validate_vertex_layout     = core.validate_vertex_layout
alias extract_target_signature   = core.extract_target_signature
alias validate_gfx_desc          = core.validate_gfx_desc
alias target_signatures_compatible = core.target_signatures_compatible
alias validate_resolve           = core.validate_resolve
alias gfx_state_hash             = core.gfx_state_hash
alias dynamic_state_reset        = core.dynamic_state_reset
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
alias binding_view = core.binding_view
alias storage_view = core.storage_view
alias storage_image = core.storage_image
alias write_tex_table    = core.write_tex_table
alias open_ops           = core.open_ops

// The DRM bridge implements common operations; its drivers override the graphics verbs.
// Import aliases share a module instance, not a second copy of the implementation.
if_gpu amd
	import "drivers/amd.asm" as driver
	if_abi linux
		import "drivers/amd.asm" as impl
		import "drivers/amd.asm" as base
	else
		import "core.asm" as impl
		import "core.asm" as base
	end
	alias open = driver.open
elseif_gpu adreno_a7xx
	import "drivers/adreno.asm" as driver
	if_abi aapcs64
		import "drivers/adreno.asm" as impl
		import "drivers/adreno.asm" as base
	elseif_abi win64_a64
		import "drivers/adreno.asm" as impl
		import "drivers/adreno.asm" as base
	else
		import "core.asm" as impl
		import "core.asm" as base
	end
	alias open = driver.open_device
elseif_gpu intel
	import "drivers/intel.asm" as driver
	if_abi linux
		import "drivers/intel.asm" as impl
		import "drivers/gpu_ops.asm" as base
	else
		import "core.asm" as impl
		import "core.asm" as base
	end
	alias open = driver.open_device
elseif_gpu nvidia
	import "drivers/nvidia.asm" as driver
	if_abi linux
		import "drivers/nvidia.asm" as impl
		import "drivers/gpu_ops.asm" as base
	else
		import "core.asm" as impl
		import "core.asm" as base
	end
	alias open = driver.open_device
elseif_gpu apple_msl
	import "drivers/metal.asm" as driver
	if_abi darwin
		import "drivers/metal.asm" as impl
		import "drivers/metal.asm" as base
	else
		import "core.asm" as impl
		import "core.asm" as base
	end
	alias open = driver.open_device
elseif_gpu cpu
	import "drivers/cpu.asm" as driver
	import "drivers/cpu.asm" as impl
	import "drivers/cpu.asm" as base
	alias open = driver.open
else
	// No native target: deterministic freestanding simulator.
	import "drivers/sim.asm" as driver
	import "drivers/sim.asm" as impl
	import "drivers/sim.asm" as base
	alias open = driver.open
end

region core, align=16
	emit_once core.text
	emit_once driver.core
end

if_gpu adreno_a7xx
	HAS_PE_IMPORTS = 1
elseif_gpu cpu
	HAS_PE_IMPORTS = 1
else
	HAS_PE_IMPORTS = 0
end

region pe_iat, align=8
if_const HAS_PE_IMPORTS
	emit_once driver.pe_iat
end
end

region pe_idt, align=4
if_const HAS_PE_IMPORTS
	emit_once driver.pe_idt
end
end

region pe_rdata, align=8
if_const HAS_PE_IMPORTS
	emit_once driver.pe_rdata
end
end

alias close             = base.close
alias caps              = base.caps
alias alloc_slab        = base.alloc_slab
alias free_slab         = base.free_slab
alias sync_host         = base.sync_host
alias new_buffer        = base.new_buffer
alias free_buffer       = base.free_buffer
alias new_texture       = impl.new_texture
alias free_texture      = impl.free_texture
alias new_compute       = impl.new_compute
alias new_gfx           = impl.new_gfx
alias free_pipeline     = base.free_pipeline
alias begin             = base.begin
alias finish            = base.finish
alias bind              = base.bind
alias constants         = impl.constants
alias begin_pass        = impl.begin_pass
alias viewport          = impl.viewport
alias scissor           = impl.scissor
alias draw              = impl.draw
alias draw_indirect     = base.draw_indirect
alias end_pass          = impl.end_pass
alias dispatch          = base.dispatch
alias dispatch_indirect = base.dispatch_indirect
alias copy              = impl.copy
alias barrier           = base.barrier
alias timestamp         = base.timestamp
alias submit            = base.submit
alias submit_batch      = base.submit_batch
alias wait              = base.wait
alias poll              = base.poll
if_gpu amd
	if_abi linux
		alias set_dynamic_state = impl.set_dynamic_state
		alias resolve_msaa      = impl.resolve_msaa
	else
		alias set_dynamic_state = core.set_dynamic_state
		alias resolve_msaa      = core.resolve_msaa
	end
elseif_gpu cpu
	alias set_dynamic_state = impl.set_dynamic_state
	alias resolve_msaa      = impl.resolve_msaa
elseif_gpu adreno_a7xx
	alias set_dynamic_state = core.set_dynamic_state
	alias resolve_msaa      = core.resolve_msaa
elseif_gpu intel
	alias set_dynamic_state = core.set_dynamic_state
	alias resolve_msaa      = core.resolve_msaa
elseif_gpu nvidia
	alias set_dynamic_state = core.set_dynamic_state
	alias resolve_msaa      = core.resolve_msaa
elseif_gpu apple_msl
	alias set_dynamic_state = core.set_dynamic_state
	alias resolve_msaa      = core.resolve_msaa
else
	alias set_dynamic_state = impl.set_dynamic_state
	alias resolve_msaa      = impl.resolve_msaa
end
