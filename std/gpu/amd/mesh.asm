// GFX10.3 NGG fast launch 1. Emit mesh.text after importing. Bind raster,
// target and PS state as for gfx.AMD_GFX_DRAW_STATE_ONLY before the pipeline.
// One point launches one meshlet; broadcast v5 from lane 0 of wave 0 for
// its linear ID. Triangle output, pos0 and one param0. No scratch, user
// SGPRs or vertex fetch.
module_version 1, 0, 0
import "pm4.asm" as pm4
import "gfx10_3d_regs.asm" as reg

struct AmdMeshPipelineDesc, layout=c
	shader_gpu_va: u64
	vgprs: u32
	max_vertices: u32
	max_primitives: u32
end
assert AmdMeshPipelineDesc.SIZE == 24

// PM4 appenders return 1 on success, 0 without modifying the stream on failure.
// hydro: function emit_mesh_pipeline(stream: ptr, desc: *const AmdMeshPipelineDesc): u64
contract emit_mesh_pipeline
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// threads must cover both output maxima. For multi-wave groups the shader
// must allocate once (wave zero) and coordinate the other waves.
// hydro: function emit_mesh_dispatch(stream: ptr, meshlets: u64, threads: u64): u64
contract emit_mesh_dispatch
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// Writes the three dwords MOV M0, literal; SENDMSG. Returns bytes or zero.
// hydro: function enc_gs_alloc_req(dst: ptr, vertices: u64, primitives: u64): u64
contract enc_gs_alloc_req
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// EXP encoders return a little-endian instruction or zero. pos0 and param0
// take the first of four consecutive VGPRs. After exp prim, issue
// s_waitcnt expcnt(0) before switching EXEC to the vertex mask.
// hydro: function enc_exp_prim(source: u64): u64
contract enc_exp_prim
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function enc_exp_pos0(first: u64): u64
contract enc_exp_pos0
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function enc_exp_param0(first: u64): u64
contract enc_exp_param0
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _space
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

_CONTEXT = 0xc0016900
_SH = 0xc0017600
_UCONFIG = 0xc0017900
_STAGES = reg.VGT_SHADER_STAGES_EN_GS_EN_MASK | reg.VGT_SHADER_STAGES_EN_PRIMGEN_EN_MASK | reg.VGT_SHADER_STAGES_EN_GS_W32_EN_MASK | (1 << reg.VGT_SHADER_STAGES_EN_GS_FAST_LAUNCH_SHIFT) | (2 << reg.VGT_SHADER_STAGES_EN_MAX_PRIMGRP_IN_WAVE_SHIFT)
_PIPELINE = 3 * 4 + 14 * 3

region text, align=16
_words:
	// The merged ES/GS program starts at PGM_LO_ES, with resources in GS.
	dword 0xc0027600, (0xb320 - 0xb000) >> 2, 0, 0
	dword 0xc0027600, (0xb228 - 0xb000) >> 2, 0, 0
	dword _CONTEXT, (0x287fc - 0x28000) >> 2, 0 // GE_MAX_OUTPUT_PER_SUBGROUP
	dword _CONTEXT, (0x28b4c - 0x28000) >> 2, 0 // GE_NGG_SUBGRP_CNTL: amplification, THDS=0
	// SPI_SHADER_IDX_FORMAT enables the packed triangle index export.
	dword 0xc0026900, (0x28708 - 0x28000) >> 2, reg.SPI_SHADER_1COMP, reg.SPI_SHADER_4COMP
	dword _SH, (0xb21c - 0xb000) >> 2, 0x3fffff // RSRC3: all CUs, full wave limit
	dword _SH, (0xb204 - 0xb000) >> 2, 0xffff // RSRC4: no late allocation
	dword _CONTEXT, (reg.VGT_SHADER_STAGES_EN - 0x28000) >> 2, _STAGES
	dword _CONTEXT, (0x28a44 - 0x28000) >> 2, 1 | (1 << 11) | (1 << 22) // VGT_GS_ONCHIP_CNTL
	dword _CONTEXT, (0x28b90 - 0x28000) >> 2, 1 << 2 // VGT_GS_INSTANCE_CNT
	dword _CONTEXT, (reg.VGT_ESGS_RING_ITEMSIZE - 0x28000) >> 2, 1
	dword _CONTEXT, (reg.VGT_GS_OUT_PRIM_TYPE - 0x28000) >> 2, 2
	dword _CONTEXT, (reg.PA_CL_VS_OUT_CNTL - 0x28000) >> 2, 0
	dword _CONTEXT, (reg.SPI_VS_OUT_CONFIG - 0x28000) >> 2, 0
	dword _UCONFIG, (reg.GE_PC_ALLOC - 0x30000) >> 2, 0
	dword _UCONFIG, (reg.GE_CNTL - 0x30000) >> 2, 1 | (1 << reg.GE_CNTL_VERT_GRP_SIZE_SHIFT)
	dword 0xc0017a00, (1 << 28) | ((reg.VGT_PRIMITIVE_TYPE - 0x30000) >> 2), 1
	assert $ - _words == _PIPELINE * 4

_space:
	do
		let stream @ abi.arg0, count @ abi.arg1, used @ abi.arg2, base @ abi.arg3, tmp @ abi.t0, result @ abi.ret0
		if stream == 0 then
			goto .bad
		end
		base = mem64[stream + pm4.AmdPm4Stream.base]
		if base == 0 then
			goto .bad
		end
		used = mem64[stream + pm4.AmdPm4Stream.dwords]
		tmp = mem64[stream + pm4.AmdPm4Stream.cap]
		if used >u tmp then
			goto .bad
		end
		tmp -= used
		if count >u tmp then
			goto .bad
		end
		count += used
		tmp := count
		tmp >>= 62
		if tmp ~= 0 then
			goto .bad
		end
		mem64[stream + pm4.AmdPm4Stream.dwords] = count
		used <<= 2
		base += used
		result := base
		ret
		.bad:
		result = 0
		ret
	end

emit_mesh_pipeline:
	do
		let desc @ abi.arg1, tmp @ abi.t0, encoding @ abi.t1, result @ abi.ret0
		let saved @ abi.s0, src @ abi.arg2, left @ abi.arg3
		if desc == 0 then
			goto .bad
		end
		tmp = mem64[desc + AmdMeshPipelineDesc.shader_gpu_va]
		if tmp == 0 then
			goto .bad
		end
		movi @encoding, 0xffff0000000000ff
		tmp &= encoding
		if tmp ~= 0 then
			goto .bad
		end
		tmp:32 = mem32[desc + AmdMeshPipelineDesc.vgprs]
		tmp:32 -= 1
		if tmp:32 >=u 256 then
			goto .bad
		end
		tmp:32 = mem32[desc + AmdMeshPipelineDesc.max_vertices]
		tmp:32 -= 1
		if tmp:32 >=u 256 then
			goto .bad
		end
		tmp:32 = mem32[desc + AmdMeshPipelineDesc.max_primitives]
		tmp:32 -= 1
		if tmp:32 >=u 256 then
			goto .bad
		end
		frame save abi.lr, abi.s0, align 16
			saved := desc
			desc = _PIPELINE
			invoke _space
			if result ~= 0 then
				addr.near @src, _words
				left = _PIPELINE * 4
				while left ~= 0 do
					left -= 8
					tmp = mem64[src + left]
					mem64[result + left] = tmp
				end
				tmp = mem64[saved + AmdMeshPipelineDesc.shader_gpu_va]
				tmp >>= 8
				mem64[result + 8] = tmp
				tmp:32 = mem32[saved + AmdMeshPipelineDesc.vgprs]
				tmp:32 -= 1
				tmp:32 >>= 3
				// GS component count 1, WGP, forward progress, ordered memory, float mode.
				movi @encoding:32, 0x2e0c0000
				tmp:32 |= encoding:32
				mem32[result + 24] = tmp:32
				tmp:32 = mem32[saved + AmdMeshPipelineDesc.max_vertices]
				mem32[result + 40] = tmp:32
				tmp:32 = mem32[saved + AmdMeshPipelineDesc.max_primitives]
				mem32[result + 52] = tmp:32
				result = 1
			end
		end
		ret
		.bad:
		result = 0
		ret
	end

emit_mesh_dispatch:
	do
		let groups @ abi.arg1, threads @ abi.arg2, tmp @ abi.t0, result @ abi.ret0
		let n @ abi.s0, lanes @ abi.s1
		if groups == 0 then
			goto .bad
		end
		tmp := groups
		tmp >>= 32
		if tmp ~= 0 then
			goto .bad
		end
		if threads == 0 then
			goto .bad
		end
		if threads >u 256 then
			goto .bad
		end
		frame save abi.lr, abi.s0, abi.s1, align 16
			n := groups
			lanes := threads
			groups = 8
			invoke _space
			if result ~= 0 then
				// VGT_GS_MAX_VERT_OUT controls the fast-launch workgroup size.
				movi @tmp:32, _CONTEXT
				mem32[result] = tmp:32
				tmp = (0x28b38 - 0x28000) >> 2
				mem32[result + 4] = tmp:32
				mem32[result + 8] = lanes:32
				movi @tmp:32, 0xc0002f00
				mem32[result + 12] = tmp:32
				tmp = 1
				mem32[result + 16] = tmp:32
				movi @tmp:32, 0xc0012d00
				mem32[result + 20] = tmp:32
				mem32[result + 24] = n:32
				tmp = 2
				mem32[result + 28] = tmp:32
				result = 1
			end
		end
		ret
		.bad:
		result = 0
		ret
	end

enc_gs_alloc_req:
	do
		let dst @ abi.arg0, vertices @ abi.arg1, primitives @ abi.arg2, tmp @ abi.t0, result @ abi.ret0
		if dst == 0 then
			goto .bad
		end
		if vertices >u 256 then
			goto .bad
		end
		if primitives >u 256 then
			goto .bad
		end
		primitives <<= 12
		primitives |= vertices
		movi @tmp:32, 0xbefc03ff
		mem32[dst] = tmp:32
		mem32[dst + 4] = primitives:32
		movi @tmp:32, 0xbf900009
		mem32[dst + 8] = tmp:32
		result = 12
		ret
		.bad:
		result = 0
		ret
	end

enc_exp_prim:
	do
		let source @ abi.arg0, encoding @ abi.t0, result @ abi.ret0
		if source >u 255 then
			result = 0
			ret
		end
		source <<= 32
		movi @encoding, 0xf8000941
		source |= encoding
		result := source
		ret
	end

enc_exp_pos0:
	do
		let encoding @ abi.t0
		movi @encoding, 0x03020100f80008cf
		goto _vector
	end

enc_exp_param0:
	do
		let encoding @ abi.t0
		movi @encoding, 0x03020100f800020f
	end
_vector:
	do
		let first @ abi.arg0, encoding @ abi.t0, stride @ abi.t1, result @ abi.ret0
		if first >u 252 then
			result = 0
			ret
		end
		movi @stride, 0x0101010100000000
		first *= stride
		first += encoding
		result := first
		ret
	end
end
