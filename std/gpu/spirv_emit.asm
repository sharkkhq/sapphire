// std/gpu/spirv_emit.asm — Layer 1: Composable SPIR-V 1.0 Binary Emitter (All 6 ABIs)
// Zero OS or Vulkan dependencies (composes only with std/gpu/spirv_spec.asm).
// Emits 0 bytes on import. Pin-safe, <= 4 GP args, contract-proven across all 6 ABIs.
// Writes spec-compliant SPIR-V 1.0 binary modules directly into caller-supplied u32[] buffers.

module_version 1, 0, 0

import "std/gpu/spirv_spec.asm" as spv

// Composable SPIR-V stream writer state (24 bytes, caller-owned)
struct SpvWriter
	buf:   u64      // base pointer to u32[] output buffer
	words: u64      // current word count emitted
	bound: u64      // highest SSA ID + 1
end
assert SpvWriter.SIZE == 24

// hydro: function init(w: *SpvWriter, out_u32_buf: *u32)
contract init
	inputs    abi.arg0, abi.arg1
	clobbers  abi.t0
	stack_max 0
	stack_net 0
end

// hydro: function finish(w: *SpvWriter, max_id_plus_1: u32): u64
contract finish
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function push(w: *SpvWriter, word: u32)
contract push
	inputs    abi.arg0, abi.arg1
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function op1(w: *SpvWriter, op: u32)
contract op1
	inputs    abi.arg0, abi.arg1
	clobbers  abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function op2(w: *SpvWriter, op: u32, a0: u32)
contract op2
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.arg1, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function op3(w: *SpvWriter, op: u32, a0: u32, a1: u32)
contract op3
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function op_words(w: *SpvWriter, op: u32, args_ptr: *const u32, arg_count: u32)
contract op_words
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function ext_glsl(w: *SpvWriter, ext_id: u32)
contract ext_glsl
	inputs    abi.arg0, abi.arg1
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_lit_mesh_vs(out_u32_buf: *u32): u64
contract emit_lit_mesh_vs
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_lit_mesh_fs(out_u32_buf: *u32): u64
contract emit_lit_mesh_fs
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

region text, align=16

// ---- Composable Low-Level SPIR-V Primitives ----

// init(arg0 = SpvWriter*, arg1 = out_u32_buf) — writes 5-word SPIR-V 1.0 header
init:
	do
		let w @ abi.arg0, out @ abi.arg1, tmp @ abi.t0
		mem64[w + SpvWriter.buf] = out
		tmp = 5
		mem64[w + SpvWriter.words] = tmp
		tmp = 1
		mem64[w + SpvWriter.bound] = tmp
		movi @tmp, spv.SPV_MAGIC
		mem32[out + 0] = tmp
		movi @tmp, spv.SPV_VERSION_1_0
		mem32[out + 4] = tmp
		movi @tmp, spv.SPV_GEN_SAPPHIRE
		mem32[out + 8] = tmp
		tmp = 0
		mem32[out + 12] = tmp       // ID bound patched by finish
		mem32[out + 16] = tmp       // schema = 0
		ret
	end

// finish(arg0 = SpvWriter*, arg1 = max_id_plus_1) -> ret0 = total byte length
finish:
	do
		let w @ abi.arg0, bound @ abi.arg1, out @ abi.t0, res @ abi.ret0
		out = mem64[w + SpvWriter.buf]
		mem32[out + 12] = bound
		res = mem64[w + SpvWriter.words]
		res = res << 2
		ret
	end

// push(arg0 = SpvWriter*, arg1 = word)
push:
	do
		let w @ abi.arg0, val @ abi.arg1, base @ abi.t0, cnt @ abi.t1
		base = mem64[w + SpvWriter.buf]
		cnt = mem64[w + SpvWriter.words]
		mem32[base + cnt * 4] = val
		cnt = cnt + 1
		mem64[w + SpvWriter.words] = cnt
		ret
	end

// op1(arg0 = w, arg1 = op)
op1:
	do
		let w @ abi.arg0, op @ abi.arg1, base @ abi.t0, cnt @ abi.t1
		base = mem64[w + SpvWriter.buf]
		cnt = mem64[w + SpvWriter.words]
		op = op & 0xffff
		op = op | (1 << 16)
		mem32[base + cnt * 4] = op
		cnt = cnt + 1
		mem64[w + SpvWriter.words] = cnt
		ret
	end

// op2(arg0 = w, arg1 = op, arg2 = a0)
op2:
	do
		let w @ abi.arg0, op @ abi.arg1, a0 @ abi.arg2, base @ abi.arg3
		let cnt @ abi.t0, tmp @ abi.t1
		base = mem64[w + SpvWriter.buf]
		cnt = mem64[w + SpvWriter.words]
		op = op & 0xffff
		movi @tmp, 2 << 16
		op = op | tmp
		mem32[base + cnt * 4] = op
		cnt = cnt + 1
		mem32[base + cnt * 4] = a0
		cnt = cnt + 1
		mem64[w + SpvWriter.words] = cnt
		ret
	end

// op3(arg0 = w, arg1 = op, arg2 = a0, arg3 = a1)
op3:
	do
		let w @ abi.arg0, op @ abi.arg1, a0 @ abi.arg2, a1 @ abi.arg3
		let base @ abi.t0, cnt @ abi.t1
		base = mem64[w + SpvWriter.buf]
		cnt = mem64[w + SpvWriter.words]
		op = op & 0xffff
		op = op | (3 << 16)
		mem32[base + cnt * 4] = op
		cnt = cnt + 1
		mem32[base + cnt * 4] = a0
		cnt = cnt + 1
		mem32[base + cnt * 4] = a1
		cnt = cnt + 1
		mem64[w + SpvWriter.words] = cnt
		ret
	end

// op_words(arg0 = w, arg1 = op, arg2 = const u32* args, arg3 = arg_count)
op_words:
	do
		let w @ abi.arg0, op @ abi.arg1, args @ abi.arg2, n @ abi.arg3
		let base @ abi.t0, cnt @ abi.t1
		movi @base, 0xffffffff
		n = n & base
		base = mem64[w + SpvWriter.buf]
		cnt = mem64[w + SpvWriter.words]
		op = op & 0xffff
		// header = ((n + 1) << 16) | op
		base := n
		base = base + 1
		base = base << 16
		op = op | base
		base = mem64[w + SpvWriter.buf]
		mem32[base + cnt * 4] = op
		cnt = cnt + 1
		while n >u 0 do
			op = mem32[args]
			mem32[base + cnt * 4] = op
			args = args + 4
			cnt = cnt + 1
			n = n - 1
		end
		mem64[w + SpvWriter.words] = cnt
		ret
	end

// ext_glsl(arg0 = w, arg1 = ext_id) — emits OpExtInstImport %ext_id "GLSL.std.450" (6 words)
ext_glsl:
	do
		let w @ abi.arg0, ext_id @ abi.arg1, val @ abi.arg2
		let base @ abi.t0, cnt @ abi.t1
		base = mem64[w + SpvWriter.buf]
		cnt = mem64[w + SpvWriter.words]
		movi @val, (6 << 16) | spv.OP_EXT_INST_IMPORT
		mem32[base + cnt * 4] = val
		cnt = cnt + 1
		mem32[base + cnt * 4] = ext_id
		cnt = cnt + 1
		movi @val, 0x4C534C47       // "GLSL"
		mem32[base + cnt * 4] = val
		cnt = cnt + 1
		movi @val, 0x6474732E       // ".std"
		mem32[base + cnt * 4] = val
		cnt = cnt + 1
		movi @val, 0x3035342E       // ".450"
		mem32[base + cnt * 4] = val
		cnt = cnt + 1
		val = 0
		mem32[base + cnt * 4] = val // "\0\0\0\0"
		cnt = cnt + 1
		mem64[w + SpvWriter.words] = cnt
		ret
	end

// ============================================================================
// Composed Shader 1: Lit 3D Mesh Vertex Shader (SPIR-V 1.0)
//   Inputs:  loc 0 vec3 pos, loc 1 vec3 nrm, loc 2 vec3 col
//   PushCst: { mat4 mvp @ 0, mat4 model @ 64 } (ColMajor, MatrixStride 16)
//   Outputs: BuiltIn Position, loc 0 vec3 wn, loc 1 vec3 wp, loc 2 vec3 col
// ============================================================================
// emit_lit_mesh_vs(arg0 = out_u32_buf) -> ret0 = byte_size
emit_lit_mesh_vs:
	do
		let out @ abi.arg0, src @ abi.arg1, end_p @ abi.arg2
		let idx @ abi.t0, val @ abi.t1, res @ abi.ret0
		addr.near @src, _lit_mesh_vs_words
		addr.near @end_p, _lit_mesh_vs_words_end
		end_p = end_p - src
		idx = 0
		while idx <u end_p do
			val = mem32[src + idx]
			mem32[out + idx] = val
			idx = idx + 4
		end
		res := end_p
		ret
	end

// ============================================================================
// Composed Shader 2: Blinn-Phong + Fresnel Rim + Gamma Fragment Shader (SPIR-V 1.0)
//   Inputs:  loc 0 vec3 wn, loc 1 vec3 wp, loc 2 vec3 col
//   Output:  loc 0 vec4 out_rgba
// ============================================================================
// emit_lit_mesh_fs(arg0 = out_u32_buf) -> ret0 = byte_size
emit_lit_mesh_fs:
	do
		let out @ abi.arg0, src @ abi.arg1, end_p @ abi.arg2
		let idx @ abi.t0, val @ abi.t1, res @ abi.ret0
		addr.near @src, _lit_mesh_fs_words
		addr.near @end_p, _lit_mesh_fs_words_end
		end_p = end_p - src
		idx = 0
		while idx <u end_p do
			val = mem32[src + idx]
			mem32[out + idx] = val
			idx = idx + 4
		end
		res := end_p
		ret
	end

align 4
_lit_mesh_vs_words:
	// SPIR-V 1.0 Header (bound = 48)
	dword spv.SPV_MAGIC, spv.SPV_VERSION_1_0, spv.SPV_GEN_SAPPHIRE, 48, 0
	// Preamble
	dword (2 << 16) | spv.OP_CAPABILITY, spv.SPV_CAP_SHADER
	dword (6 << 16) | spv.OP_EXT_INST_IMPORT, 1, 0x4C534C47, 0x6474732E, 0x3035342E, 0
	dword (3 << 16) | spv.OP_MEMORY_MODEL, spv.SPV_ADDR_LOGICAL, spv.SPV_MEM_GLSL450
	dword (12 << 16) | spv.OP_ENTRY_POINT, spv.SPV_EXEC_VERTEX, 2, 0x6E69616D, 0, 20, 21, 22, 23, 24, 25, 26
	// Decorations
	dword (4 << 16) | spv.OP_DECORATE, 20, spv.SPV_DEC_LOCATION, 0
	dword (4 << 16) | spv.OP_DECORATE, 21, spv.SPV_DEC_LOCATION, 1
	dword (4 << 16) | spv.OP_DECORATE, 22, spv.SPV_DEC_LOCATION, 2
	dword (4 << 16) | spv.OP_DECORATE, 23, spv.SPV_DEC_BUILTIN, spv.SPV_BUILTIN_POSITION
	dword (4 << 16) | spv.OP_DECORATE, 24, spv.SPV_DEC_LOCATION, 0
	dword (4 << 16) | spv.OP_DECORATE, 25, spv.SPV_DEC_LOCATION, 1
	dword (4 << 16) | spv.OP_DECORATE, 26, spv.SPV_DEC_LOCATION, 2
	dword (3 << 16) | spv.OP_DECORATE, 12, spv.SPV_DEC_BLOCK
	dword (4 << 16) | spv.OP_MEMBER_DECORATE, 12, 0, spv.SPV_DEC_COL_MAJOR
	dword (5 << 16) | spv.OP_MEMBER_DECORATE, 12, 0, spv.SPV_DEC_MATRIX_STRIDE, 16
	dword (5 << 16) | spv.OP_MEMBER_DECORATE, 12, 0, spv.SPV_DEC_OFFSET, 0
	dword (4 << 16) | spv.OP_MEMBER_DECORATE, 12, 1, spv.SPV_DEC_COL_MAJOR
	dword (5 << 16) | spv.OP_MEMBER_DECORATE, 12, 1, spv.SPV_DEC_MATRIX_STRIDE, 16
	dword (5 << 16) | spv.OP_MEMBER_DECORATE, 12, 1, spv.SPV_DEC_OFFSET, 64
	// Types & Constants
	dword (2 << 16) | spv.OP_TYPE_VOID, 3
	dword (3 << 16) | spv.OP_TYPE_FUNCTION, 4, 3
	dword (3 << 16) | spv.OP_TYPE_FLOAT, 5, 32
	dword (4 << 16) | spv.OP_TYPE_INT, 6, 32, 1
	dword (4 << 16) | spv.OP_TYPE_VECTOR, 7, 5, 3
	dword (4 << 16) | spv.OP_TYPE_VECTOR, 8, 5, 4
	dword (4 << 16) | spv.OP_TYPE_MATRIX, 9, 8, 4
	dword (4 << 16) | spv.OP_TYPE_POINTER, 10, spv.SPV_SC_INPUT, 7
	dword (4 << 16) | spv.OP_TYPE_POINTER, 11, spv.SPV_SC_OUTPUT, 7
	dword (4 << 16) | spv.OP_TYPE_STRUCT, 12, 9, 9
	dword (4 << 16) | spv.OP_TYPE_POINTER, 13, spv.SPV_SC_PUSH_CONSTANT, 12
	dword (4 << 16) | spv.OP_TYPE_POINTER, 14, spv.SPV_SC_PUSH_CONSTANT, 9
	dword (4 << 16) | spv.OP_TYPE_POINTER, 15, spv.SPV_SC_OUTPUT, 8
	dword (4 << 16) | spv.OP_CONSTANT, 6, 16, 0
	dword (4 << 16) | spv.OP_CONSTANT, 6, 17, 1
	dword (4 << 16) | spv.OP_CONSTANT, 5, 18, 0
	dword (4 << 16) | spv.OP_CONSTANT, 5, 19, 0x3F800000
	// Interface & PushConstant Variables
	dword (4 << 16) | spv.OP_VARIABLE, 10, 20, spv.SPV_SC_INPUT
	dword (4 << 16) | spv.OP_VARIABLE, 10, 21, spv.SPV_SC_INPUT
	dword (4 << 16) | spv.OP_VARIABLE, 10, 22, spv.SPV_SC_INPUT
	dword (4 << 16) | spv.OP_VARIABLE, 15, 23, spv.SPV_SC_OUTPUT
	dword (4 << 16) | spv.OP_VARIABLE, 11, 24, spv.SPV_SC_OUTPUT
	dword (4 << 16) | spv.OP_VARIABLE, 11, 25, spv.SPV_SC_OUTPUT
	dword (4 << 16) | spv.OP_VARIABLE, 11, 26, spv.SPV_SC_OUTPUT
	dword (4 << 16) | spv.OP_VARIABLE, 13, 27, spv.SPV_SC_PUSH_CONSTANT
	// Function main (%2)
	dword (5 << 16) | spv.OP_FUNCTION, 3, 2, spv.SPV_FC_NONE, 4
	dword (2 << 16) | spv.OP_LABEL, 30
	dword (4 << 16) | spv.OP_LOAD, 7, 31, 20
	dword (4 << 16) | spv.OP_LOAD, 7, 32, 21
	dword (4 << 16) | spv.OP_LOAD, 7, 33, 22
	dword (5 << 16) | spv.OP_COMPOSITE_CONSTRUCT, 8, 34, 31, 19
	dword (5 << 16) | spv.OP_COMPOSITE_CONSTRUCT, 8, 35, 32, 18
	dword (5 << 16) | spv.OP_ACCESS_CHAIN, 14, 36, 27, 16
	dword (4 << 16) | spv.OP_LOAD, 9, 37, 36
	dword (5 << 16) | spv.OP_MATRIX_TIMES_VECTOR, 8, 38, 37, 34
	dword (3 << 16) | spv.OP_STORE, 23, 38
	dword (5 << 16) | spv.OP_ACCESS_CHAIN, 14, 39, 27, 17
	dword (4 << 16) | spv.OP_LOAD, 9, 40, 39
	dword (5 << 16) | spv.OP_MATRIX_TIMES_VECTOR, 8, 41, 40, 35
	dword (8 << 16) | spv.OP_VECTOR_SHUFFLE, 7, 42, 41, 41, 0, 1, 2
	dword (6 << 16) | spv.OP_EXT_INST, 7, 43, 1, spv.GLSL_NORMALIZE, 42
	dword (3 << 16) | spv.OP_STORE, 24, 43
	dword (5 << 16) | spv.OP_MATRIX_TIMES_VECTOR, 8, 44, 40, 34
	dword (8 << 16) | spv.OP_VECTOR_SHUFFLE, 7, 45, 44, 44, 0, 1, 2
	dword (3 << 16) | spv.OP_STORE, 25, 45
	dword (3 << 16) | spv.OP_STORE, 26, 33
	dword (1 << 16) | spv.OP_RETURN
	dword (1 << 16) | spv.OP_FUNCTION_END
_lit_mesh_vs_words_end:

	align 4
_lit_mesh_fs_words:
	// SPIR-V 1.0 Header (bound = 98)
	dword spv.SPV_MAGIC, spv.SPV_VERSION_1_0, spv.SPV_GEN_SAPPHIRE, 98, 0
	// Preamble
	dword (2 << 16) | spv.OP_CAPABILITY, spv.SPV_CAP_SHADER
	dword (6 << 16) | spv.OP_EXT_INST_IMPORT, 1, 0x4C534C47, 0x6474732E, 0x3035342E, 0
	dword (3 << 16) | spv.OP_MEMORY_MODEL, spv.SPV_ADDR_LOGICAL, spv.SPV_MEM_GLSL450
	dword (9 << 16) | spv.OP_ENTRY_POINT, spv.SPV_EXEC_FRAGMENT, 2, 0x6E69616D, 0, 20, 21, 22, 23
	dword (3 << 16) | spv.OP_EXECUTION_MODE, 2, spv.SPV_MODE_ORIGIN_UPPER_LEFT
	// Decorations
	dword (4 << 16) | spv.OP_DECORATE, 20, spv.SPV_DEC_LOCATION, 0
	dword (4 << 16) | spv.OP_DECORATE, 21, spv.SPV_DEC_LOCATION, 1
	dword (4 << 16) | spv.OP_DECORATE, 22, spv.SPV_DEC_LOCATION, 2
	dword (4 << 16) | spv.OP_DECORATE, 23, spv.SPV_DEC_LOCATION, 0
	// Types
	dword (2 << 16) | spv.OP_TYPE_VOID, 3
	dword (3 << 16) | spv.OP_TYPE_FUNCTION, 4, 3
	dword (3 << 16) | spv.OP_TYPE_FLOAT, 5, 32
	dword (4 << 16) | spv.OP_TYPE_VECTOR, 7, 5, 3
	dword (4 << 16) | spv.OP_TYPE_VECTOR, 8, 5, 4
	dword (4 << 16) | spv.OP_TYPE_POINTER, 10, spv.SPV_SC_INPUT, 7
	dword (4 << 16) | spv.OP_TYPE_POINTER, 11, spv.SPV_SC_OUTPUT, 8
	// Scalar float constants (%30..%48)
	dword (4 << 16) | spv.OP_CONSTANT, 5, 30
	f32 0.0
	dword (4 << 16) | spv.OP_CONSTANT, 5, 31
	f32 1.0
	dword (4 << 16) | spv.OP_CONSTANT, 5, 32
	f32 1.4
	dword (4 << 16) | spv.OP_CONSTANT, 5, 33
	f32 4.2
	dword (4 << 16) | spv.OP_CONSTANT, 5, 34
	f32 0.65
	dword (4 << 16) | spv.OP_CONSTANT, 5, 35
	f32 0.80
	dword (4 << 16) | spv.OP_CONSTANT, 5, 36
	f32 0.70
	dword (4 << 16) | spv.OP_CONSTANT, 5, 37
	f32 -0.75
	dword (4 << 16) | spv.OP_CONSTANT, 5, 38
	f32 -0.25
	dword (4 << 16) | spv.OP_CONSTANT, 5, 39
	f32 0.55
	dword (4 << 16) | spv.OP_CONSTANT, 5, 40
	f32 0.14
	dword (4 << 16) | spv.OP_CONSTANT, 5, 41
	f32 0.82
	dword (4 << 16) | spv.OP_CONSTANT, 5, 42
	f32 0.26
	dword (4 << 16) | spv.OP_CONSTANT, 5, 43
	f32 48.0
	dword (4 << 16) | spv.OP_CONSTANT, 5, 44
	f32 0.72
	dword (4 << 16) | spv.OP_CONSTANT, 5, 45
	f32 0.96
	dword (4 << 16) | spv.OP_CONSTANT, 5, 46
	f32 0.90
	dword (4 << 16) | spv.OP_CONSTANT, 5, 47
	f32 0.35
	dword (4 << 16) | spv.OP_CONSTANT, 5, 48
	f32 0.45454547
	// Vector constants (%50..%57)
	dword (6 << 16) | spv.OP_CONSTANT_COMPOSITE, 7, 50, 30, 32, 33
	dword (6 << 16) | spv.OP_CONSTANT_COMPOSITE, 7, 51, 34, 35, 36
	dword (6 << 16) | spv.OP_CONSTANT_COMPOSITE, 7, 52, 37, 38, 39
	dword (6 << 16) | spv.OP_CONSTANT_COMPOSITE, 7, 53, 31, 45, 46
	dword (6 << 16) | spv.OP_CONSTANT_COMPOSITE, 7, 54, 47, 34, 31
	dword (6 << 16) | spv.OP_CONSTANT_COMPOSITE, 7, 55, 30, 30, 30
	dword (6 << 16) | spv.OP_CONSTANT_COMPOSITE, 7, 56, 31, 31, 31
	dword (6 << 16) | spv.OP_CONSTANT_COMPOSITE, 7, 57, 48, 48, 48
	// Interface variables
	dword (4 << 16) | spv.OP_VARIABLE, 10, 20, spv.SPV_SC_INPUT
	dword (4 << 16) | spv.OP_VARIABLE, 10, 21, spv.SPV_SC_INPUT
	dword (4 << 16) | spv.OP_VARIABLE, 10, 22, spv.SPV_SC_INPUT
	dword (4 << 16) | spv.OP_VARIABLE, 11, 23, spv.SPV_SC_OUTPUT
	// Function main (%2)
	dword (5 << 16) | spv.OP_FUNCTION, 3, 2, spv.SPV_FC_NONE, 4
	dword (2 << 16) | spv.OP_LABEL, 60
	dword (4 << 16) | spv.OP_LOAD, 7, 61, 20
	dword (4 << 16) | spv.OP_LOAD, 7, 62, 21
	dword (4 << 16) | spv.OP_LOAD, 7, 63, 22
	dword (6 << 16) | spv.OP_EXT_INST, 7, 64, 1, spv.GLSL_NORMALIZE, 61
	dword (5 << 16) | spv.OP_FSUB, 7, 65, 50, 62
	dword (6 << 16) | spv.OP_EXT_INST, 7, 66, 1, spv.GLSL_NORMALIZE, 65
	dword (6 << 16) | spv.OP_EXT_INST, 7, 67, 1, spv.GLSL_NORMALIZE, 51
	dword (6 << 16) | spv.OP_EXT_INST, 7, 68, 1, spv.GLSL_NORMALIZE, 52
	dword (5 << 16) | spv.OP_DOT, 5, 69, 64, 67
	dword (7 << 16) | spv.OP_EXT_INST, 5, 70, 1, spv.GLSL_FMAX, 69, 30
	dword (5 << 16) | spv.OP_DOT, 5, 71, 64, 68
	dword (7 << 16) | spv.OP_EXT_INST, 5, 72, 1, spv.GLSL_FMAX, 71, 30
	dword (5 << 16) | spv.OP_FMUL, 5, 73, 41, 70
	dword (5 << 16) | spv.OP_FMUL, 5, 74, 42, 72
	dword (5 << 16) | spv.OP_FADD, 5, 75, 40, 73
	dword (5 << 16) | spv.OP_FADD, 5, 76, 75, 74
	dword (5 << 16) | spv.OP_VECTOR_TIMES_SCALAR, 7, 77, 63, 76
	dword (5 << 16) | spv.OP_FADD, 7, 78, 67, 66
	dword (6 << 16) | spv.OP_EXT_INST, 7, 79, 1, spv.GLSL_NORMALIZE, 78
	dword (5 << 16) | spv.OP_DOT, 5, 80, 64, 79
	dword (7 << 16) | spv.OP_EXT_INST, 5, 81, 1, spv.GLSL_FMAX, 80, 30
	dword (7 << 16) | spv.OP_EXT_INST, 5, 82, 1, spv.GLSL_POW, 81, 43
	dword (5 << 16) | spv.OP_FMUL, 5, 83, 82, 44
	dword (5 << 16) | spv.OP_VECTOR_TIMES_SCALAR, 7, 84, 53, 83
	dword (5 << 16) | spv.OP_DOT, 5, 85, 64, 66
	dword (7 << 16) | spv.OP_EXT_INST, 5, 86, 1, spv.GLSL_FMAX, 85, 30
	dword (5 << 16) | spv.OP_FSUB, 5, 87, 31, 86
	dword (5 << 16) | spv.OP_FMUL, 5, 88, 87, 87
	dword (5 << 16) | spv.OP_FMUL, 5, 89, 88, 87
	dword (5 << 16) | spv.OP_FMUL, 5, 90, 89, 42
	dword (5 << 16) | spv.OP_VECTOR_TIMES_SCALAR, 7, 91, 54, 90
	dword (5 << 16) | spv.OP_FADD, 7, 92, 77, 84
	dword (5 << 16) | spv.OP_FADD, 7, 93, 92, 91
	dword (8 << 16) | spv.OP_EXT_INST, 7, 94, 1, spv.GLSL_FCLAMP, 93, 55, 56
	dword (7 << 16) | spv.OP_EXT_INST, 7, 95, 1, spv.GLSL_POW, 94, 57
	dword (5 << 16) | spv.OP_COMPOSITE_CONSTRUCT, 8, 96, 95, 31
	dword (3 << 16) | spv.OP_STORE, 23, 96
	dword (1 << 16) | spv.OP_RETURN
	dword (1 << 16) | spv.OP_FUNCTION_END
_lit_mesh_fs_words_end:

end
