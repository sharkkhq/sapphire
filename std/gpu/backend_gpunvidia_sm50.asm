// std/gpu/backend_gpunvidia_sm50.asm — Static Zero-Cost GPU Backend Selector for `--gpu nvidia_sm50` (Maxwell & Pascal)
// Selected automatically by: import "std/gpu/backend.asm" as gpu (delegates to unified Nouveau DRM runtime).

module_version 1, 0, 0

import "backend_gpunvidia_sm80.asm" as nv

GpuDevice_SIZE = nv.GpuDevice_SIZE

alias dev_open           = nv.dev_open
alias dev_open_path      = nv.dev_open_path
alias dev_close          = nv.dev_close
alias slab_alloc         = nv.slab_alloc
alias slab_free          = nv.slab_free
alias slab_sync_host     = nv.slab_sync_host
alias slab_export_dmabuf = nv.slab_export_dmabuf
alias pipeline_create    = nv.pipeline_create
alias tex_write_desc     = nv.tex_write_desc
alias cmd_begin          = nv.cmd_begin
alias cmd_dispatch       = nv.cmd_dispatch
alias cmd_barrier        = nv.cmd_barrier
alias cmd_write32        = nv.cmd_write32
alias cmd_write64        = nv.cmd_write64
alias cmd_timestamp      = nv.cmd_timestamp
alias cmd_end            = nv.cmd_end
alias submit             = nv.submit
alias wait               = nv.wait
alias poll               = nv.poll
alias fill_ops           = nv.fill_ops

region core, exec, align=16
	emit nv.core
end

region compute, exec, align=16
	emit nv.compute
end

region text, align=16
end

region gfx, exec, align=16
	emit nv.gfx
end
