// std/gpu/backend_gpunvidia_sm80.asm — Static Zero-Cost GPU Backend Selector for `--gpu nvidia_sm80`
// Selected automatically by: import "std/gpu/backend.asm" as gpu
// Emits 0 bytes on import. Caller places only the needed regions explicitly:
//   emit gpu.core    (device, slabs, pushbuffer stream, cmd_begin)
//   emit gpu.compute (compute pipelines, QMD v3.0 + CB0 dispatch, barriers, fences)
//   emit gpu.text    (standard empty stub for cross-GPU caller portability)
//   emit gpu.gfx     (optional SPH v4, TIC/TSC, 3D state & draw helpers)

module_version 1, 0, 0

import "../mem.asm" as mem
import "nvidia/cmd.asm" as nvcmd
import "nvidia/compute.asm" as nvcs
import "nvidia/gfx.asm" as nvgfx
import "backend/nvidia_drm.asm" as be

GpuDevice_SIZE = be.GpuDevice.SIZE

alias dev_open           = be.dev_open
alias dev_open_path      = be.dev_open_path
alias dev_close          = be.dev_close
alias slab_alloc         = be.slab_alloc
alias slab_free          = be.slab_free
alias slab_sync_host     = be.slab_sync_host
alias slab_export_dmabuf = be.slab_export_dmabuf
alias pipeline_create    = be.pipeline_create
alias tex_write_desc        = be.tex_write_desc
alias tex_write_desc_kepler = be.tex_write_desc_kepler
alias cmd_begin          = be.cmd_begin
alias cmd_dispatch       = be.cmd_dispatch
alias cmd_barrier        = be.cmd_barrier
alias cmd_write32        = be.cmd_write32
alias cmd_write64        = be.cmd_write64
alias cmd_timestamp      = be.cmd_timestamp
alias cmd_end            = be.cmd_end
alias submit             = be.submit
alias wait               = be.wait
alias poll               = be.poll
alias fill_ops           = be.fill_ops

region core, exec, align=16
	emit mem.text
	emit nvcmd.text
	emit be.core
end

region compute, exec, align=16
	emit nvcs.text
	emit be.compute
end

// Standard unified backend region stub so portable callers can emit
// gpu.core + gpu.compute + gpu.text across AMD, Adreno, Apple Metal, Intel Xe & NVIDIA.
region text, align=16
end

region gfx, exec, align=16
	emit nvgfx.text
	emit be.gfx
end
