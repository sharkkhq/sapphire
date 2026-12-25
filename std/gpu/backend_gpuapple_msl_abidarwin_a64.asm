// std/gpu/backend_gpuapple_msl_abidarwin_a64.asm — Static Zero-Cost GPU Backend Selector (Apple Silicon Metal)
// Selected automatically by: import "std/gpu/backend.asm" as gpu (with --target darwin_a64 --gpu apple_msl)

module_version 1, 0, 0

import "../mem.asm" as mem
import "apple/metal_rt.asm" as mtl
import "apple/metal_gfx.asm" as mgfx
import "backend/apple_metal.asm" as be

GpuDevice_SIZE = be.GpuDevice.SIZE

alias dev_open        = be.dev_open
alias dev_open_procs  = be.dev_open_procs
alias dev_close       = be.dev_close
alias slab_alloc      = be.slab_alloc
alias slab_free       = be.slab_free
alias slab_sync_host  = be.slab_sync_host
alias pipeline_create = be.pipeline_create
alias cmd_begin       = be.cmd_begin
alias cmd_dispatch    = be.cmd_dispatch
alias cmd_barrier     = be.cmd_barrier
alias cmd_write32     = be.cmd_write32
alias cmd_write64     = be.cmd_write64
alias cmd_timestamp   = be.cmd_timestamp
alias cmd_marker32    = be.cmd_marker32
alias cmd_end         = be.cmd_end
alias submit          = be.submit
alias wait            = be.wait
alias poll            = be.poll
alias exec_state      = be.exec_state
alias fill_ops        = be.fill_ops

// Standard unified backend regions: core, compute, text, gfx.
// Portable callers emit gpu.core + gpu.compute + gpu.text (zero overhead;
// AMD populates core+compute, Adreno/Apple populate text for legacy callers).
region core, exec, align=4
end

region compute, exec, align=4
end

region text, align=4
	emit mem.text
	emit mtl.text
	emit be.text
end

region gfx, exec, align=4
	emit mgfx.text
end
