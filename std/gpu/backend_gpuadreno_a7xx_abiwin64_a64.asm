// std/gpu/backend_gpuadreno_a7xx_abiwin64_a64.asm — Static Zero-Cost GPU Backend Selector (Adreno A7xx Windows 11 ARM64)
// Selected automatically by: import "std/gpu/backend.asm" as gpu (with --abi win64_a64 --gpu adreno_a7xx)

module_version 1, 0, 0

import "adreno/pm4.asm" as pm4
import "adreno/compute.asm" as adcs
import "adreno/cmd.asm" as acmd
import "adreno/gfx.asm" as agfx
import "backend/adreno_win32.asm" as be

GpuDevice_SIZE = be.GpuDevice.SIZE

alias dev_open        = be.dev_open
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
region core, exec, align=16
end

region compute, exec, align=16
end

region text, align=16
	emit pm4.text
	emit adcs.text
	emit acmd.text
	emit be.text
end

region gfx, exec, align=16
	emit agfx.text
end

region iat, align=8
	emit be.iat
end

region idt, align=4
	emit be.idt
end

region rdata, align=8
	emit be.rdata
end
