// std/gpu/backend_gpuintel_xe2.asm — Static Zero-Cost GPU Backend Selector for `--gpu intel_xe2` (Xe2 LNL/BMG & Xe3 PTL/WCL)
// Selected automatically by: import "std/gpu/backend.asm" as gpu
// Emits 0 bytes on import. Caller places only the needed regions explicitly:
//   emit gpu.core    (device, BOs, MI batch stream, cmd_begin/end)
//   emit gpu.compute (compute pipelines, COMPUTE_WALKER 40dw + SIMT16 + InlineData dispatch, barriers, fences)
//   emit gpu.text    (standard empty stub for cross-GPU caller portability)
//   emit gpu.gfx     (optional 2D surface state & 3D render pass helpers)

module_version 1, 0, 0

import "intel/mi_regs.asm" as mi
import "intel/eu.asm" as eu
import "intel/cmd.asm" as icmd
import "intel/compute.asm" as ics
import "intel/gfx.asm" as igfx
import "backend/intel_drm.asm" as be
import "../mem.asm" as mem

GpuDevice_SIZE = be.GpuDevice.SIZE
DEFAULT_GEN    = mi.IntelGen.XE2
EU_ISA         = eu.ISA_XE2

alias device_open        = be.device_open
alias device_open_path   = be.device_open_path
alias device_close       = be.device_close
alias dev_open           = be.device_open
alias dev_open_path      = be.device_open_path
alias dev_close          = be.device_close
alias bo_alloc           = be.bo_alloc
alias bo_free            = be.bo_free
alias slab_alloc         = be.bo_alloc
alias slab_free          = be.bo_free
alias slab_sync_host     = be.slab_sync_host
alias slab_export_dmabuf = be.slab_export_dmabuf
alias pipeline_create    = be.pipeline_create
alias cmd_begin          = be.cmd_begin
alias cmd_dispatch       = be.cmd_dispatch
alias cmd_barrier        = be.cmd_barrier
alias cmd_write32        = be.cmd_write32
alias cmd_write64        = be.cmd_write64
alias cmd_timestamp      = be.cmd_timestamp
alias cmd_end            = be.cmd_end
alias cmd_begin_pass     = be.cmd_begin_pass
alias cmd_end_pass       = be.cmd_end_pass
alias submit             = be.submit
alias submit_queue       = be.submit_queue
alias wait               = be.wait
alias wait_fence         = be.wait
alias poll               = be.poll
alias poll_fence         = be.poll
alias dispatch_sync      = be.dispatch_sync
alias fill_ops           = be.fill_ops
alias tex_write_desc     = be.tex_write_desc
alias classify_pci_id    = be.classify_pci_id
alias va_bump            = be.va_bump

region core, exec, align=16
	emit_once mem.text
	emit_once icmd.text
	emit_once ics.text
	emit_once be.core
end

region compute, exec, align=16
	emit_once be.compute
end

region text, align=16
end

region gfx, exec, align=16
	emit_once igfx.text
	emit_once be.gfx
end
