// std/gpu/backend_gpuamd_rdna2.asm — Static Zero-Cost GPU Backend Selector for `--gpu amd_rdna2`
// Selected automatically by: import "std/gpu/backend.asm" as gpu
// Emits 0 bytes on import. Caller places only the needed regions explicitly:
//   emit gpu.core    (device, slabs, PM4 stream, cmd_begin — required base)
//   emit gpu.compute (optional compute pipelines, dispatch, barriers, compute ring)
//   emit gpu.gfx     (optional 3D rasterizer pass/draw/indirect/viewport/multi-queue)

module_version 1, 0, 0

import "amd/pm4.asm" as apm4
import "amd/compute.asm" as acs
import "amd/cmd.asm" as acmd
import "amd/gfx.asm" as agfx
import "amd/cmd_gfx.asm" as agcmd
import "drm/amdgpu_rt.asm" as amdgpu
import "backend/amd_drm.asm" as be

GpuDevice_SIZE = be.GpuDevice.SIZE

alias dev_open             = be.dev_open
alias dev_open_path        = be.dev_open_path
alias dev_close            = be.dev_close
alias slab_alloc           = be.slab_alloc
alias slab_free            = be.slab_free
alias slab_sync_host       = be.slab_sync_host
alias slab_export_dmabuf   = be.slab_export_dmabuf
alias ctx_query_state2     = be.ctx_query_state2
alias recreate_ctx         = be.recreate_ctx
alias pipeline_create      = be.pipeline_create
alias tex_write_desc       = be.tex_write_desc
alias cmd_begin            = be.cmd_begin
alias cmd_dispatch         = be.cmd_dispatch
alias cmd_barrier          = be.cmd_barrier
alias cmd_barrier_indirect = be.cmd_barrier_indirect
alias cmd_write32          = be.cmd_write32
alias cmd_write64          = be.cmd_write64
alias cmd_timestamp        = be.cmd_timestamp
alias cmd_end              = be.cmd_end
alias cmd_begin_pass       = be.cmd_begin_pass
alias cmd_set_viewport     = be.cmd_set_viewport
alias cmd_bind_index_buf   = be.cmd_bind_index_buf
alias cmd_bind_fs_tex      = be.cmd_bind_fs_tex
alias cmd_bind_vs_vb       = be.cmd_bind_vs_vb
alias cmd_bind_vs_buf      = be.cmd_bind_vs_buf
alias cmd_bind_fs_buf      = be.cmd_bind_fs_buf
alias cmd_draw_fast        = be.cmd_draw_fast
alias cmd_draw_indirect    = be.cmd_draw_indirect
alias cmd_end_pass         = be.cmd_end_pass
alias cmd_gfx_timestamp    = be.cmd_gfx_timestamp
alias submit               = be.submit
alias submit_queue         = be.submit_queue
alias wait                 = be.wait
alias wait_fence           = be.wait_fence
alias poll                 = be.poll
alias poll_fence           = be.poll_fence
alias fill_ops             = be.fill_ops

region core, exec, align=16
	emit amdgpu.text
	emit apm4.text
	emit acmd.core
	emit be.core
end

region compute, exec, align=16
	emit acs.text
	emit acmd.compute
	emit be.compute
end

// Standard unified backend region stub so portable callers can emit
// gpu.core + gpu.compute + gpu.text across AMD, Adreno, and Apple Metal.
region text, align=16
end

region gfx, exec, align=16
	emit agfx.text
	emit agcmd.text
	emit be.gfx
end
