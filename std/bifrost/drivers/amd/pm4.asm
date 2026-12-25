// std/bifrost/drivers/amd/pm4.asm — AMD PM4 Type-3 Command & Packet Contract Scaffold
// Wraps std/gpu/amd/{pm4,cmd,cmd_gfx,gfx}.asm for clean Core consumption.
//
// Planned silicon contracts:
//   - Unified GFX10.3 / GFX11 / GFX12 packet emission (SET_SH_REG, SET_CONTEXT_REG, ACQUIRE_MEM, RELEASE_MEM)
//   - Native SDMA packet encoder for async transfer queue (copy, fill, tiled-to-linear)
//   - Hardware timestamp & occlusion/pipeline-stats query packets (EVENT_WRITE_EOP / SAMPLE_PIPELINESTAT)

module_version 1, 0, 0
