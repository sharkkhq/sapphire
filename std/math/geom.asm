// std/math/geom.asm — Layer 1: Freestanding SIMD 3D geometry & ray-intersection kernels
// Specification: docs/simd-spec.md
// Dependencies: none (genuinely freestanding; requires FP/SIMD unit enabled; reentrant)
// Matrix convention: column-major 4x4 (matching std/math/math3d.asm and std/math/math3d_f64.asm):
//   col0 = mat4[0..3], col1 = mat4[4..7], col2 = mat4[8..11], col3 = mat4[12..15] (translation)
//   dst[i] = (col0 * x + col1 * y + col2 * z + col3).xyz
// Regions:
//   text      — requires=asimd (AArch64 NEON) | requires=sse2 (x86-64 SSE2 baseline)
//   text_avx2 — requires=avx2  (x86-64 8-wide AVX2 ray_aabb8_f32_avx2)

module_version 1, 0, 0

struct RayF32, layout=c
	ox: f32
	oy: f32
	oz: f32
	tmin: f32
	inv_dx: f32
	inv_dy: f32
	inv_dz: f32
	tmax: f32
end
assert RayF32.SIZE == 32

struct Aabb4F32, layout=c
	min_x: f32[4]
	min_y: f32[4]
	min_z: f32[4]
	max_x: f32[4]
	max_y: f32[4]
	max_z: f32[4]
end
assert Aabb4F32.SIZE == 96

struct Aabb8F32, layout=c
	min_x: f32[8]
	min_y: f32[8]
	min_z: f32[8]
	max_x: f32[8]
	max_y: f32[8]
	max_z: f32[8]
end
assert Aabb8F32.SIZE == 192

struct RayF64, layout=c
	ox: f64
	oy: f64
	oz: f64
	tmin: f64
	inv_dx: f64
	inv_dy: f64
	inv_dz: f64
	tmax: f64
end
assert RayF64.SIZE == 64

struct Aabb4F64, layout=c
	min_x: f64[4]
	min_y: f64[4]
	min_z: f64[4]
	max_x: f64[4]
	max_y: f64[4]
	max_z: f64[4]
end
assert Aabb4F64.SIZE == 192

struct Tri4F32, layout=c
	v0x: f32[4]
	v0y: f32[4]
	v0z: f32[4]
	e1x: f32[4]
	e1y: f32[4]
	e1z: f32[4]
	e2x: f32[4]
	e2y: f32[4]
	e2z: f32[4]
end
assert Tri4F32.SIZE == 144

struct TriHit4F32, layout=c
	t: f32[4]
	u: f32[4]
	v: f32[4]
end
assert TriHit4F32.SIZE == 48

struct Tri4F64, layout=c
	v0x: f64[4]
	v0y: f64[4]
	v0z: f64[4]
	e1x: f64[4]
	e1y: f64[4]
	e1z: f64[4]
	e2x: f64[4]
	e2y: f64[4]
	e2z: f64[4]
end
assert Tri4F64.SIZE == 288

struct TriHit4F64, layout=c
	t: f64[4]
	u: f64[4]
	v: f64[4]
end
assert TriHit4F64.SIZE == 96

// hydro: function mat4_transform_vec3_f32(dst: *f32, src: *const f32, mat4: *const f32, count: u64)
// hydro: function mat4_transform_vec3_f64(dst: *f64, src: *const f64, mat4: *const f64, count: u64)
// hydro: function aabb_reduce_vec3_f32(out_minmax6: *f32, src: *const f32, count: u64)
// hydro: function aabb_reduce_vec3_f64(out_minmax6: *f64, src: *const f64, count: u64)
// hydro: function ray_aabb4_f32(ray: *const RayF32, boxes_soa: *const Aabb4F32, out_tmin4: *f32): u32
// hydro: function ray_aabb4_f64(ray: *const RayF64, boxes_soa: *const Aabb4F64, out_tmin4: *f64): u32
// hydro: function ray_tri4_f32(ray: *const RayF32, tris_soa: *const Tri4F32, out_hit: *TriHit4F32): u32
// hydro: function ray_tri4_f64(ray: *const RayF64, tris_soa: *const Tri4F64, out_hit: *TriHit4F64): u32

if_arch aarch64
	contract mat4_transform_vec3_f32
		inputs    x0, x1, x2, x3
		clobbers  x0..x1, x3, v0..v7, flags
		stack_max 0
		stack_net 0
	end
	contract mat4_transform_vec3_f64
		inputs    x0, x1, x2, x3
		clobbers  x0..x1, x3, v0..v7, v16..v21, flags
		stack_max 0
		stack_net 0
	end
	contract aabb_reduce_vec3_f32
		inputs    x0, x1, x2
		clobbers  x1..x2, x9..x10, v0..v3, flags
		stack_max 0
		stack_net 0
	end
	contract aabb_reduce_vec3_f64
		inputs    x0, x1, x2
		clobbers  x1..x2, x9..x10, v0..v5, flags
		stack_max 0
		stack_net 0
	end
	contract ray_aabb4_f32
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x9, v0..v7, flags
		stack_max 0
		stack_net 0
	end
	contract ray_aabb4_f64
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x9..x12, v0..v7, v16..v19, flags
		stack_max 0
		stack_net 0
	end
	contract ray_tri4_f32
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x9, v0..v7, v16..v26, flags
		stack_max 0
		stack_net 0
	end
	contract ray_tri4_f64
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x9..x12, v0..v7, v16..v26, flags
		stack_max 0
		stack_net 0
	end
elseif_arch x86_64
	if_abi win64_x64
		contract _mat4_transform_vec3_f32_sysv
			inputs    rdi, rsi, rdx, rcx
			clobbers  rdi, rsi, rcx, xmm0..xmm7, flags
			stack_max 0
			stack_net 0
		end
		contract mat4_transform_vec3_f32
			inputs    rcx, rdx, r8, r9
			clobbers  rcx, rdx, r8, r9, xmm0..xmm5, flags
			stack_max 64
			stack_net 0
		end
		contract _mat4_transform_vec3_f64_sysv
			inputs    rdi, rsi, rdx, rcx
			clobbers  rdi, rsi, rcx, xmm0..xmm11, flags
			stack_max 0
			stack_net 0
		end
		contract mat4_transform_vec3_f64
			inputs    rcx, rdx, r8, r9
			clobbers  rcx, rdx, r8, r9, xmm0..xmm5, flags
			stack_max 128
			stack_net 0
		end
		contract _aabb_reduce_vec3_f32_sysv
			inputs    rdi, rsi, rdx
			clobbers  rax, rsi, rdx, xmm0..xmm3, flags
			stack_max 0
			stack_net 0
		end
		contract aabb_reduce_vec3_f32
			inputs    rcx, rdx, r8
			clobbers  rax, rcx, rdx, r8, xmm0..xmm3, flags
			stack_max 24
			stack_net 0
		end
		contract _aabb_reduce_vec3_f64_sysv
			inputs    rdi, rsi, rdx
			clobbers  rax, rsi, rdx, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end
		contract aabb_reduce_vec3_f64
			inputs    rcx, rdx, r8
			clobbers  rax, rcx, rdx, r8, xmm0..xmm5, flags
			stack_max 24
			stack_net 0
		end
		contract _ray_aabb4_f32_sysv
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  xmm0..xmm7, flags
			stack_max 0
			stack_net 0
		end
		contract ray_aabb4_f32
			inputs    rcx, rdx, r8
			outputs   rax
			clobbers  rcx, rdx, r8, xmm0..xmm5, flags
			stack_max 64
			stack_net 0
		end
		contract _ray_aabb4_f64_sysv
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, r8, r9, xmm0..xmm7, flags
			stack_max 0
			stack_net 0
		end
		contract ray_aabb4_f64
			inputs    rcx, rdx, r8
			outputs   rax
			clobbers  rcx, rdx, r8, r9, xmm0..xmm5, flags
			stack_max 64
			stack_net 0
		end
		contract _ray_tri4_f32_sysv
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  xmm0..xmm15, flags
			stack_max 0
			stack_net 0
		end
		contract ray_tri4_f32
			inputs    rcx, rdx, r8
			outputs   rax
			clobbers  rcx, rdx, r8, xmm0..xmm5, flags
			stack_max 192
			stack_net 0
		end
		contract _ray_tri4_f64_sysv
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, r8, r9, xmm0..xmm15, flags
			stack_max 0
			stack_net 0
		end
		contract ray_tri4_f64
			inputs    rcx, rdx, r8
			outputs   rax
			clobbers  rcx, rdx, r8, r9, xmm0..xmm5, flags
			stack_max 192
			stack_net 0
		end
		contract _ray_aabb8_f32_avx2_sysv
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  ymm0..ymm7, flags
			stack_max 0
			stack_net 0
		end
		contract ray_aabb8_f32_avx2
			inputs    rcx, rdx, r8
			outputs   rax
			clobbers  rcx, rdx, r8, ymm0..ymm5, flags
			stack_max 64
			stack_net 0
		end
	else
		contract mat4_transform_vec3_f32
			inputs    rdi, rsi, rdx, rcx
			clobbers  rdi, rsi, rcx, xmm0..xmm7, flags
			stack_max 0
			stack_net 0
		end
		contract mat4_transform_vec3_f64
			inputs    rdi, rsi, rdx, rcx
			clobbers  rdi, rsi, rcx, xmm0..xmm11, flags
			stack_max 0
			stack_net 0
		end
		contract aabb_reduce_vec3_f32
			inputs    rdi, rsi, rdx
			clobbers  rax, rsi, rdx, xmm0..xmm3, flags
			stack_max 0
			stack_net 0
		end
		contract aabb_reduce_vec3_f64
			inputs    rdi, rsi, rdx
			clobbers  rax, rsi, rdx, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end
		contract ray_aabb4_f32
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  xmm0..xmm7, flags
			stack_max 0
			stack_net 0
		end
		contract ray_aabb4_f64
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, r8, r9, xmm0..xmm7, flags
			stack_max 0
			stack_net 0
		end
		contract ray_tri4_f32
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  xmm0..xmm15, flags
			stack_max 0
			stack_net 0
		end
		contract ray_tri4_f64
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, r8, r9, xmm0..xmm15, flags
			stack_max 0
			stack_net 0
		end
		contract ray_aabb8_f32_avx2
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  ymm0..ymm7, flags
			stack_max 0
			stack_net 0
		end
	end
end

if_arch aarch64
	region text, requires=asimd
	align 4
	// mat4_transform_vec3_f32(dst=x0, src=x1, mat4=x2, count=x3)
	// Column-major 4x4 f32 transform: dst[i] = (col0*x + col1*y + col2*z + col3).xyz
	// Aliasing-safe (dst == src); zero OOB reads/writes.
	mat4_transform_vec3_f32:
		cbz x3, .done
		ldp q4, q5, [x2, 0]
		ldp q6, q7, [x2, 32]
	.loop:
		ldr s0, [x1, 0]
		ldr s1, [x1, 4]
		ldr s2, [x1, 8]
		add x1, x1, 12
		fmul v3.4s, v4.4s, v0.s[0]
		fmul v0.4s, v5.4s, v1.s[0]
		fadd v3.4s, v3.4s, v0.4s
		fmul v1.4s, v6.4s, v2.s[0]
		fadd v3.4s, v3.4s, v1.4s
		fadd v3.4s, v3.4s, v7.4s
		str d3, [x0, 0]
		mov s3, v3.s[2]
		str s3, [x0, 8]
		add x0, x0, 12
		subs x3, x3, 1
		b.ne .loop
	.done:
		ret

		align 4
		// mat4_transform_vec3_f64(dst=x0, src=x1, mat4=x2, count=x3)
		// Column-major 4x4 f64 transform: dst[i] = (col0*x + col1*y + col2*z + col3).xyz
	mat4_transform_vec3_f64:
		cbz x3, .done
		// Load (x,y) pairs and z scalars for col0..col3 (stride 32B per column)
		ldr q4, [x2, 0]         // col0.xy
		ldr d16, [x2, 16]       // col0.z
		ldr q5, [x2, 32]        // col1.xy
		ldr d17, [x2, 48]       // col1.z
		ldr q6, [x2, 64]        // col2.xy
		ldr d18, [x2, 80]       // col2.z
		ldr q7, [x2, 96]        // col3.xy
		ldr d19, [x2, 112]      // col3.z
	.loop:
		ldr d0, [x1, 0]         // x
		ldr d1, [x1, 8]         // y
		ldr d2, [x1, 16]        // z
		add x1, x1, 24

		// xy = col0.xy*x + col1.xy*y + col2.xy*z + col3.xy
		fmul v3.2d, v4.2d, v0.d[0]
		fmul v20.2d, v5.2d, v1.d[0]
		fadd v3.2d, v3.2d, v20.2d
		fmul v21.2d, v6.2d, v2.d[0]
		fadd v3.2d, v3.2d, v21.2d
		fadd v3.2d, v3.2d, v7.2d

		// z = col0.z*x + col1.z*y + col2.z*z + col3.z
		fmul d20, d16, d0
		fmul d21, d17, d1
		fadd d20, d20, d21
		fmul d21, d18, d2
		fadd d20, d20, d21
		fadd d20, d20, d19

		str q3, [x0, 0]
		str d20, [x0, 16]
		add x0, x0, 24
		subs x3, x3, 1
		b.ne .loop
	.done:
		ret

		align 4
		// aabb_reduce_vec3_f32(out_minmax6=x0, src=x1, count=x2)
		// Writes [min_x, min_y, min_z, max_x, max_y, max_z]; count == 0 writes [+inf*3, -inf*3].
	aabb_reduce_vec3_f32:
		movz w9, 0x7f80, lsl 16
		movz w10, 0xff80, lsl 16
		dup v0.4s, w9           // min = +inf
		dup v1.4s, w10          // max = -inf
		cbz x2, .store
	.loop:
		ldr d2, [x1, 0]         // x, y
		ldr s3, [x1, 8]         // z
		ins v2.s[2], v3.s[0]
		add x1, x1, 12
		fmin v0.4s, v0.4s, v2.4s
		fmax v1.4s, v1.4s, v2.4s
		subs x2, x2, 1
		b.ne .loop
	.store:
		str d0, [x0, 0]
		mov s2, v0.s[2]
		str s2, [x0, 8]
		str d1, [x0, 12]
		mov s3, v1.s[2]
		str s3, [x0, 20]
		ret

		align 4
		// aabb_reduce_vec3_f64(out_minmax6=x0, src=x1, count=x2)
		// Writes [min_x, min_y, min_z, max_x, max_y, max_z]; count == 0 writes [+inf*3, -inf*3].
	aabb_reduce_vec3_f64:
		movz x9, 0x7ff0, lsl 48
		movz x10, 0xfff0, lsl 48
		dup v0.2d, x9           // min.xy = +inf
		fmov d1, x9             // min.z  = +inf
		dup v2.2d, x10          // max.xy = -inf
		fmov d3, x10            // max.z  = -inf
		cbz x2, .store
	.loop:
		ldr q4, [x1, 0]         // x, y
		ldr d5, [x1, 16]        // z
		add x1, x1, 24
		fmin v0.2d, v0.2d, v4.2d
		fmin d1, d1, d5
		fmax v2.2d, v2.2d, v4.2d
		fmax d3, d3, d5
		subs x2, x2, 1
		b.ne .loop
	.store:
		str q0, [x0, 0]
		str d1, [x0, 16]
		str q2, [x0, 24]
		str d3, [x0, 40]
		ret

		align 4
		// ray_aabb4_f32(ray=x0, boxes_soa=x1, out_tmin4=x2) -> w0 (4-bit hit mask)
	ray_aabb4_f32:
		ldr q0, [x0, 0]         // [ox, oy, oz, tmin]
		ldr q1, [x0, 16]        // [inv_dx, inv_dy, inv_dz, tmax]

		// X slab
		dup v2.4s, v0.s[0]      // ox
		dup v3.4s, v1.s[0]      // inv_dx
		ldr q4, [x1, Aabb4F32.min_x]
		ldr q5, [x1, Aabb4F32.max_x]
		fsub v4.4s, v4.4s, v2.4s
		fsub v5.4s, v5.4s, v2.4s
		fmul v4.4s, v4.4s, v3.4s
		fmul v5.4s, v5.4s, v3.4s
		fmin v6.4s, v4.4s, v5.4s
		fmax v7.4s, v4.4s, v5.4s
		dup v2.4s, v0.s[3]      // tmin
		dup v3.4s, v1.s[3]      // tmax
		fmaxnm v6.4s, v6.4s, v2.4s
		fminnm v7.4s, v7.4s, v3.4s

		// Y slab
		dup v2.4s, v0.s[1]      // oy
		dup v3.4s, v1.s[1]      // inv_dy
		ldr q4, [x1, Aabb4F32.min_y]
		ldr q5, [x1, Aabb4F32.max_y]
		fsub v4.4s, v4.4s, v2.4s
		fsub v5.4s, v5.4s, v2.4s
		fmul v4.4s, v4.4s, v3.4s
		fmul v5.4s, v5.4s, v3.4s
		fmin v2.4s, v4.4s, v5.4s
		fmax v3.4s, v4.4s, v5.4s
		fmaxnm v6.4s, v6.4s, v2.4s
		fminnm v7.4s, v7.4s, v3.4s

		// Z slab
		dup v2.4s, v0.s[2]      // oz
		dup v3.4s, v1.s[2]      // inv_dz
		ldr q4, [x1, Aabb4F32.min_z]
		ldr q5, [x1, Aabb4F32.max_z]
		fsub v4.4s, v4.4s, v2.4s
		fsub v5.4s, v5.4s, v2.4s
		fmul v4.4s, v4.4s, v3.4s
		fmul v5.4s, v5.4s, v3.4s
		fmin v2.4s, v4.4s, v5.4s
		fmax v3.4s, v4.4s, v5.4s
		fmaxnm v6.4s, v6.4s, v2.4s
		fminnm v7.4s, v7.4s, v3.4s

		str q6, [x2, 0]
		fcmge v7.4s, v7.4s, v6.4s   // t_far >= t_near (ordered)
		umov w0, v7.s[0]
		and w0, w0, 1
		umov w9, v7.s[1]
		and w9, w9, 2
		orr w0, w0, w9
		umov w9, v7.s[2]
		and w9, w9, 4
		orr w0, w0, w9
		umov w9, v7.s[3]
		and w9, w9, 8
		orr w0, w0, w9
		ret

		align 4
		// ray_aabb4_f64(ray=x0, boxes_soa=x1, out_tmin4=x2) -> w0 (4-bit hit mask)
	ray_aabb4_f64:
		ldr q0, [x0, 0]         // [ox, oy]
		ldr q1, [x0, 16]        // [oz, tmin]
		ldr q16, [x0, 32]       // [inv_dx, inv_dy]
		ldr q17, [x0, 48]       // [inv_dz, tmax]

		mov x9, 0               // byte offset: 0 then 16
		mov x10, 0              // accumulated mask
		mov x11, 0              // bit shift: 0 then 2
	.pair:
		// X slab
		dup v2.2d, v0.d[0]      // ox
		dup v3.2d, v16.d[0]     // inv_dx
		add x12, x1, x9
		ldr q4, [x12, Aabb4F64.min_x]
		ldr q5, [x12, Aabb4F64.max_x]
		fsub v4.2d, v4.2d, v2.2d
		fsub v5.2d, v5.2d, v2.2d
		fmul v4.2d, v4.2d, v3.2d
		fmul v5.2d, v5.2d, v3.2d
		fmin v6.2d, v4.2d, v5.2d
		fmax v7.2d, v4.2d, v5.2d
		dup v2.2d, v1.d[1]      // tmin
		dup v3.2d, v17.d[1]     // tmax
		fmaxnm v6.2d, v6.2d, v2.2d
		fminnm v7.2d, v7.2d, v3.2d

		// Y slab
		dup v2.2d, v0.d[1]      // oy
		dup v3.2d, v16.d[1]     // inv_dy
		ldr q4, [x12, Aabb4F64.min_y]
		ldr q5, [x12, Aabb4F64.max_y]
		fsub v4.2d, v4.2d, v2.2d
		fsub v5.2d, v5.2d, v2.2d
		fmul v4.2d, v4.2d, v3.2d
		fmul v5.2d, v5.2d, v3.2d
		fmin v18.2d, v4.2d, v5.2d
		fmax v19.2d, v4.2d, v5.2d
		fmaxnm v6.2d, v6.2d, v18.2d
		fminnm v7.2d, v7.2d, v19.2d

		// Z slab
		dup v2.2d, v1.d[0]      // oz
		dup v3.2d, v17.d[0]     // inv_dz
		ldr q4, [x12, Aabb4F64.min_z]
		ldr q5, [x12, Aabb4F64.max_z]
		fsub v4.2d, v4.2d, v2.2d
		fsub v5.2d, v5.2d, v2.2d
		fmul v4.2d, v4.2d, v3.2d
		fmul v5.2d, v5.2d, v3.2d
		fmin v18.2d, v4.2d, v5.2d
		fmax v19.2d, v4.2d, v5.2d
		fmaxnm v6.2d, v6.2d, v18.2d
		fminnm v7.2d, v7.2d, v19.2d

		str q6, [x2, x9]
		fcmge v7.2d, v7.2d, v6.2d
		umov x12, v7.d[0]
		and x12, x12, 1
		lsl x12, x12, x11
		orr x10, x10, x12
		umov x12, v7.d[1]
		and x12, x12, 2
		lsl x12, x12, x11
		orr x10, x10, x12

		add x9, x9, 16
		add x11, x11, 2
		cmp x9, 32
		b.lo .pair

		mov x0, x10
		ret

		align 4
		// ray_tri4_f32(ray=x0, tris_soa=x1, out_hit=x2) -> w0 (4-bit hit mask)
		// 4-wide SoA Moller-Trumbore ray-triangle intersection.
	ray_tri4_f32:
		ldr q0, [x0, 0]         // [ox, oy, oz, tmin]
		ldr q1, [x0, 16]        // [inv_dx, inv_dy, inv_dz, tmax]

		// Reconstruct d = 1.0 / inv_d (v24=dx, v25=dy, v26=dz)
		fmov v2.4s, 1.0
		dup v3.4s, v1.s[0]
		fdiv v24.4s, v2.4s, v3.4s
		dup v3.4s, v1.s[1]
		fdiv v25.4s, v2.4s, v3.4s
		dup v3.4s, v1.s[2]
		fdiv v26.4s, v2.4s, v3.4s

		// Load e2 (v16=e2x, v17=e2y, v18=e2z)
		ldr q16, [x1, Tri4F32.e2x]
		ldr q17, [x1, Tri4F32.e2y]
		ldr q18, [x1, Tri4F32.e2z]

		// pvec = cross(d, e2) -> v19=px, v20=py, v21=pz
		fmul v19.4s, v25.4s, v18.4s
		fmul v3.4s, v26.4s, v17.4s
		fsub v19.4s, v19.4s, v3.4s

		fmul v20.4s, v26.4s, v16.4s
		fmul v3.4s, v24.4s, v18.4s
		fsub v20.4s, v20.4s, v3.4s

		fmul v21.4s, v24.4s, v17.4s
		fmul v3.4s, v25.4s, v16.4s
		fsub v21.4s, v21.4s, v3.4s

		// det = dot(e1, pvec) -> v4, inv_det = 1/det -> v22
		ldr q5, [x1, Tri4F32.e1x]
		ldr q6, [x1, Tri4F32.e1y]
		ldr q7, [x1, Tri4F32.e1z]
		fmul v4.4s, v5.4s, v19.4s
		fmul v3.4s, v6.4s, v20.4s
		fadd v4.4s, v4.4s, v3.4s
		fmul v3.4s, v7.4s, v21.4s
		fadd v4.4s, v4.4s, v3.4s
		fdiv v22.4s, v2.4s, v4.4s

		// mask = (|det| >= 1e-8) -> v23
		fabs v4.4s, v4.4s
		movz w9, 0x322b, lsl 16
		movk w9, 0xcc77
		dup v3.4s, w9
		fcmge v23.4s, v4.4s, v3.4s

		// tvec = o - v0 -> v3=tx, v4=ty, v16..v18 still e2
		dup v3.4s, v0.s[0]
		ldr q4, [x1, Tri4F32.v0x]
		fsub v3.4s, v3.4s, v4.4s    // tx

		dup v4.4s, v0.s[1]
		ldr q5, [x1, Tri4F32.v0y]
		fsub v4.4s, v4.4s, v5.4s    // ty

		dup v5.4s, v0.s[2]
		ldr q6, [x1, Tri4F32.v0z]
		fsub v5.4s, v5.4s, v6.4s    // tz

		// u = dot(tvec, pvec) * inv_det -> v6
		fmul v6.4s, v3.4s, v19.4s
		fmul v7.4s, v4.4s, v20.4s
		fadd v6.4s, v6.4s, v7.4s
		fmul v7.4s, v5.4s, v21.4s
		fadd v6.4s, v6.4s, v7.4s
		fmul v6.4s, v6.4s, v22.4s
		str q6, [x2, TriHit4F32.u]

		// mask &= (u >= 0.0)
		movi v7.4s, 0
		fcmge v7.4s, v6.4s, v7.4s
		and v23.16b, v23.16b, v7.16b

		// qvec = cross(tvec, e1) -> v19=qx, v20=qy, v21=qz (reload e1 into v7, v19.. -> reload e1 into v19.. first? Use e1 from mem)
		ldr q7, [x1, Tri4F32.e1z]
		fmul v19.4s, v4.4s, v7.4s   // ty * e1z
		ldr q7, [x1, Tri4F32.e1y]
		fmul v20.4s, v5.4s, v7.4s   // tz * e1y
		fsub v19.4s, v19.4s, v20.4s // qx

		ldr q7, [x1, Tri4F32.e1x]
		fmul v20.4s, v5.4s, v7.4s   // tz * e1x
		ldr q7, [x1, Tri4F32.e1z]
		fmul v21.4s, v3.4s, v7.4s   // tx * e1z
		fsub v20.4s, v20.4s, v21.4s // qy

		ldr q7, [x1, Tri4F32.e1y]
		fmul v21.4s, v3.4s, v7.4s   // tx * e1y
		ldr q7, [x1, Tri4F32.e1x]
		fmul v3.4s, v4.4s, v7.4s    // ty * e1x
		fsub v21.4s, v21.4s, v3.4s  // qz

		// v = dot(d, qvec) * inv_det -> v3
		fmul v3.4s, v24.4s, v19.4s
		fmul v4.4s, v25.4s, v20.4s
		fadd v3.4s, v3.4s, v4.4s
		fmul v4.4s, v26.4s, v21.4s
		fadd v3.4s, v3.4s, v4.4s
		fmul v3.4s, v3.4s, v22.4s
		str q3, [x2, TriHit4F32.v]

		// mask &= (v >= 0.0) & (u + v <= 1.0)
		movi v4.4s, 0
		fcmge v4.4s, v3.4s, v4.4s
		and v23.16b, v23.16b, v4.16b
		fadd v4.4s, v6.4s, v3.4s
		fcmge v4.4s, v2.4s, v4.4s   // 1.0 >= u + v
		and v23.16b, v23.16b, v4.16b

		// t = dot(e2, qvec) * inv_det -> v4
		fmul v4.4s, v16.4s, v19.4s
		fmul v5.4s, v17.4s, v20.4s
		fadd v4.4s, v4.4s, v5.4s
		fmul v5.4s, v18.4s, v21.4s
		fadd v4.4s, v4.4s, v5.4s
		fmul v4.4s, v4.4s, v22.4s
		str q4, [x2, TriHit4F32.t]

		// mask &= (t >= tmin) & (t <= tmax)
		dup v5.4s, v0.s[3]          // tmin
		fcmge v5.4s, v4.4s, v5.4s
		and v23.16b, v23.16b, v5.16b
		dup v5.4s, v1.s[3]          // tmax
		fcmge v5.4s, v5.4s, v4.4s   // tmax >= t
		and v23.16b, v23.16b, v5.16b

		umov w0, v23.s[0]
		and w0, w0, 1
		umov w9, v23.s[1]
		and w9, w9, 2
		orr w0, w0, w9
		umov w9, v23.s[2]
		and w9, w9, 4
		orr w0, w0, w9
		umov w9, v23.s[3]
		and w9, w9, 8
		orr w0, w0, w9
		ret

		align 4
		// ray_tri4_f64(ray=x0, tris_soa=x1, out_hit=x2) -> w0 (4-bit hit mask)
		// 4-wide SoA Moller-Trumbore ray-triangle intersection (f64, 2x 2-wide iterations).
	ray_tri4_f64:
		// Reconstruct d = 1.0 / inv_d -> v24=dx, v25=dy, v26=dz
		fmov v2.2d, 1.0
		ldr d3, [x0, RayF64.inv_dx]
		dup v3.2d, v3.d[0]
		fdiv v24.2d, v2.2d, v3.2d
		ldr d3, [x0, RayF64.inv_dy]
		dup v3.2d, v3.d[0]
		fdiv v25.2d, v2.2d, v3.2d
		ldr d3, [x0, RayF64.inv_dz]
		dup v3.2d, v3.d[0]
		fdiv v26.2d, v2.2d, v3.2d

		mov x9, 0               // lane byte offset: 0 then 16
		mov x10, 0              // result mask
		mov x11, 0              // bit shift: 0 then 2
	.pair:
		add x12, x1, x9
		// Load e2 (v16=e2x, v17=e2y, v18=e2z)
		ldr q16, [x12, Tri4F64.e2x]
		ldr q17, [x12, Tri4F64.e2y]
		ldr q18, [x12, Tri4F64.e2z]

		// pvec = cross(d, e2) -> v19=px, v20=py, v21=pz
		fmul v19.2d, v25.2d, v18.2d
		fmul v3.2d, v26.2d, v17.2d
		fsub v19.2d, v19.2d, v3.2d

		fmul v20.2d, v26.2d, v16.2d
		fmul v3.2d, v24.2d, v18.2d
		fsub v20.2d, v20.2d, v3.2d

		fmul v21.2d, v24.2d, v17.2d
		fmul v3.2d, v25.2d, v16.2d
		fsub v21.2d, v21.2d, v3.2d

		// det = dot(e1, pvec) -> v4, inv_det = 1/det -> v22
		ldr q5, [x12, Tri4F64.e1x]
		ldr q6, [x12, Tri4F64.e1y]
		ldr q7, [x12, Tri4F64.e1z]
		fmul v4.2d, v5.2d, v19.2d
		fmul v3.2d, v6.2d, v20.2d
		fadd v4.2d, v4.2d, v3.2d
		fmul v3.2d, v7.2d, v21.2d
		fadd v4.2d, v4.2d, v3.2d
		fdiv v22.2d, v2.2d, v4.2d

		// mask = (|det| >= 1e-12) -> v23 (0x3D719799812DEA11)
		fabs v4.2d, v4.2d
		movz x12, 0x3d71, lsl 48
		movk x12, 0x9799, lsl 32
		movk x12, 0x812d, lsl 16
		movk x12, 0xea11
		dup v3.2d, x12
		fcmge v23.2d, v4.2d, v3.2d

		add x12, x1, x9
		// tvec = o - v0 -> v3=tx, v4=ty, v5=tz
		ldr d3, [x0, RayF64.ox]
		dup v3.2d, v3.d[0]
		ldr q4, [x12, Tri4F64.v0x]
		fsub v3.2d, v3.2d, v4.2d

		ldr d4, [x0, RayF64.oy]
		dup v4.2d, v4.d[0]
		ldr q5, [x12, Tri4F64.v0y]
		fsub v4.2d, v4.2d, v5.2d

		ldr d5, [x0, RayF64.oz]
		dup v5.2d, v5.d[0]
		ldr q6, [x12, Tri4F64.v0z]
		fsub v5.2d, v5.2d, v6.2d

		// u = dot(tvec, pvec) * inv_det -> v6
		fmul v6.2d, v3.2d, v19.2d
		fmul v7.2d, v4.2d, v20.2d
		fadd v6.2d, v6.2d, v7.2d
		fmul v7.2d, v5.2d, v21.2d
		fadd v6.2d, v6.2d, v7.2d
		fmul v6.2d, v6.2d, v22.2d
		add x12, x2, x9
		str q6, [x12, TriHit4F64.u]

		// mask &= (u >= 0.0)
		movi v7.2d, 0
		fcmge v7.2d, v6.2d, v7.2d
		and v23.16b, v23.16b, v7.16b

		// qvec = cross(tvec, e1) -> v19=qx, v20=qy, v21=qz
		add x12, x1, x9
		ldr q7, [x12, Tri4F64.e1z]
		fmul v19.2d, v4.2d, v7.2d
		ldr q7, [x12, Tri4F64.e1y]
		fmul v20.2d, v5.2d, v7.2d
		fsub v19.2d, v19.2d, v20.2d

		ldr q7, [x12, Tri4F64.e1x]
		fmul v20.2d, v5.2d, v7.2d
		ldr q7, [x12, Tri4F64.e1z]
		fmul v21.2d, v3.2d, v7.2d
		fsub v20.2d, v20.2d, v21.2d

		ldr q7, [x12, Tri4F64.e1y]
		fmul v21.2d, v3.2d, v7.2d
		ldr q7, [x12, Tri4F64.e1x]
		fmul v3.2d, v4.2d, v7.2d
		fsub v21.2d, v21.2d, v3.2d

		// v = dot(d, qvec) * inv_det -> v3
		fmul v3.2d, v24.2d, v19.2d
		fmul v4.2d, v25.2d, v20.2d
		fadd v3.2d, v3.2d, v4.2d
		fmul v4.2d, v26.2d, v21.2d
		fadd v3.2d, v3.2d, v4.2d
		fmul v3.2d, v3.2d, v22.2d
		add x12, x2, x9
		str q3, [x12, TriHit4F64.v]

		// mask &= (v >= 0.0) & (u + v <= 1.0)
		movi v4.2d, 0
		fcmge v4.2d, v3.2d, v4.2d
		and v23.16b, v23.16b, v4.16b
		fadd v4.2d, v6.2d, v3.2d
		fcmge v4.2d, v2.2d, v4.2d
		and v23.16b, v23.16b, v4.16b

		// t = dot(e2, qvec) * inv_det -> v4
		fmul v4.2d, v16.2d, v19.2d
		fmul v5.2d, v17.2d, v20.2d
		fadd v4.2d, v4.2d, v5.2d
		fmul v5.2d, v18.2d, v21.2d
		fadd v4.2d, v4.2d, v5.2d
		fmul v4.2d, v4.2d, v22.2d
		str q4, [x12, TriHit4F64.t]

		// mask &= (t >= tmin) & (t <= tmax)
		ldr d5, [x0, RayF64.tmin]
		dup v5.2d, v5.d[0]
		fcmge v5.2d, v4.2d, v5.2d
		and v23.16b, v23.16b, v5.16b
		ldr d5, [x0, RayF64.tmax]
		dup v5.2d, v5.d[0]
		fcmge v5.2d, v5.2d, v4.2d
		and v23.16b, v23.16b, v5.16b

		umov x12, v23.d[0]
		and x12, x12, 1
		lsl x12, x12, x11
		orr x10, x10, x12
		umov x12, v23.d[1]
		and x12, x12, 2
		lsl x12, x12, x11
		orr x10, x10, x12

		add x9, x9, 16
		add x11, x11, 2
		cmp x9, 32
		b.lo .pair

		mov x0, x10
		ret
	end

elseif_arch x86_64
	region text, requires=sse2
	if_abi win64_x64
		mat4_transform_vec3_f32:
			push rdi
			push rsi
			sub rsp, 40
			movdqu oword [rsp + 0], xmm6
			movdqu oword [rsp + 16], xmm7
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			call _mat4_transform_vec3_f32_sysv
			movdqu xmm6, oword [rsp + 0]
			movdqu xmm7, oword [rsp + 16]
			add rsp, 40
			pop rsi
			pop rdi
			ret

		mat4_transform_vec3_f64:
			push rdi
			push rsi
			sub rsp, 104
			movdqu oword [rsp + 0], xmm6
			movdqu oword [rsp + 16], xmm7
			movdqu oword [rsp + 32], xmm8
			movdqu oword [rsp + 48], xmm9
			movdqu oword [rsp + 64], xmm10
			movdqu oword [rsp + 80], xmm11
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			call _mat4_transform_vec3_f64_sysv
			movdqu xmm6, oword [rsp + 0]
			movdqu xmm7, oword [rsp + 16]
			movdqu xmm8, oword [rsp + 32]
			movdqu xmm9, oword [rsp + 48]
			movdqu xmm10, oword [rsp + 64]
			movdqu xmm11, oword [rsp + 80]
			add rsp, 104
			pop rsi
			pop rdi
			ret

		aabb_reduce_vec3_f32:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _aabb_reduce_vec3_f32_sysv
			pop rsi
			pop rdi
			ret

		aabb_reduce_vec3_f64:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _aabb_reduce_vec3_f64_sysv
			pop rsi
			pop rdi
			ret

		ray_aabb4_f32:
			push rdi
			push rsi
			sub rsp, 40
			movdqu oword [rsp + 0], xmm6
			movdqu oword [rsp + 16], xmm7
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _ray_aabb4_f32_sysv
			movdqu xmm6, oword [rsp + 0]
			movdqu xmm7, oword [rsp + 16]
			add rsp, 40
			pop rsi
			pop rdi
			ret

		ray_aabb4_f64:
			push rdi
			push rsi
			sub rsp, 40
			movdqu oword [rsp + 0], xmm6
			movdqu oword [rsp + 16], xmm7
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _ray_aabb4_f64_sysv
			movdqu xmm6, oword [rsp + 0]
			movdqu xmm7, oword [rsp + 16]
			add rsp, 40
			pop rsi
			pop rdi
			ret

		ray_tri4_f32:
			push rdi
			push rsi
			sub rsp, 168
			movdqu oword [rsp + 0], xmm6
			movdqu oword [rsp + 16], xmm7
			movdqu oword [rsp + 32], xmm8
			movdqu oword [rsp + 48], xmm9
			movdqu oword [rsp + 64], xmm10
			movdqu oword [rsp + 80], xmm11
			movdqu oword [rsp + 96], xmm12
			movdqu oword [rsp + 112], xmm13
			movdqu oword [rsp + 128], xmm14
			movdqu oword [rsp + 144], xmm15
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _ray_tri4_f32_sysv
			movdqu xmm6, oword [rsp + 0]
			movdqu xmm7, oword [rsp + 16]
			movdqu xmm8, oword [rsp + 32]
			movdqu xmm9, oword [rsp + 48]
			movdqu xmm10, oword [rsp + 64]
			movdqu xmm11, oword [rsp + 80]
			movdqu xmm12, oword [rsp + 96]
			movdqu xmm13, oword [rsp + 112]
			movdqu xmm14, oword [rsp + 128]
			movdqu xmm15, oword [rsp + 144]
			add rsp, 168
			pop rsi
			pop rdi
			ret

		ray_tri4_f64:
			push rdi
			push rsi
			sub rsp, 168
			movdqu oword [rsp + 0], xmm6
			movdqu oword [rsp + 16], xmm7
			movdqu oword [rsp + 32], xmm8
			movdqu oword [rsp + 48], xmm9
			movdqu oword [rsp + 64], xmm10
			movdqu oword [rsp + 80], xmm11
			movdqu oword [rsp + 96], xmm12
			movdqu oword [rsp + 112], xmm13
			movdqu oword [rsp + 128], xmm14
			movdqu oword [rsp + 144], xmm15
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _ray_tri4_f64_sysv
			movdqu xmm6, oword [rsp + 0]
			movdqu xmm7, oword [rsp + 16]
			movdqu xmm8, oword [rsp + 32]
			movdqu xmm9, oword [rsp + 48]
			movdqu xmm10, oword [rsp + 64]
			movdqu xmm11, oword [rsp + 80]
			movdqu xmm12, oword [rsp + 96]
			movdqu xmm13, oword [rsp + 112]
			movdqu xmm14, oword [rsp + 128]
			movdqu xmm15, oword [rsp + 144]
			add rsp, 168
			pop rsi
			pop rdi
			ret
	end

	// mat4_transform_vec3_f32(dst=rdi, src=rsi, mat4=rdx, count=rcx)
	if_abi win64_x64
		_mat4_transform_vec3_f32_sysv:
		else
		mat4_transform_vec3_f32:
	end
		test rcx, rcx
		jz .done
		movups xmm4, oword [rdx + 0]
		movups xmm5, oword [rdx + 16]
		movups xmm6, oword [rdx + 32]
		movups xmm7, oword [rdx + 48]
	.loop:
		movss xmm0, dword [rsi + 0]
		shufps xmm0, xmm0, 0
		mulps xmm0, xmm4
		movss xmm1, dword [rsi + 4]
		shufps xmm1, xmm1, 0
		mulps xmm1, xmm5
		addps xmm0, xmm1
		movss xmm2, dword [rsi + 8]
		shufps xmm2, xmm2, 0
		mulps xmm2, xmm6
		addps xmm0, xmm2
		addps xmm0, xmm7
		add rsi, 12
		movlps qword [rdi + 0], xmm0
		movhlps xmm3, xmm0
		movss dword [rdi + 8], xmm3
		add rdi, 12
		dec rcx
		jnz .loop
	.done:
		ret

		// mat4_transform_vec3_f64(dst=rdi, src=rsi, mat4=rdx, count=rcx)
		if_abi win64_x64
		_mat4_transform_vec3_f64_sysv:
		else
		mat4_transform_vec3_f64:
		end
		test rcx, rcx
		jz .done
		movupd xmm4, oword [rdx + 0]    // col0.xy
		movsd xmm8, qword [rdx + 16]    // col0.z
		movupd xmm5, oword [rdx + 32]   // col1.xy
		movsd xmm9, qword [rdx + 48]    // col1.z
		movupd xmm6, oword [rdx + 64]   // col2.xy
		movsd xmm10, qword [rdx + 80]   // col2.z
		movupd xmm7, oword [rdx + 96]   // col3.xy
		movsd xmm11, qword [rdx + 112]  // col3.z
	.loop:
		movsd xmm0, qword [rsi + 0]     // x
		movsd xmm1, qword [rsi + 8]     // y
		movsd xmm2, qword [rsi + 16]    // z
		add rsi, 24

		// z = col0.z*x + col1.z*y + col2.z*z + col3.z
		movaps xmm3, xmm0
		mulsd xmm3, xmm8
		unpcklpd xmm0, xmm0             // [x, x]
		mulpd xmm0, xmm4                // col0.xy * x

		movsd xmm1, qword [rsi - 16]
		mulsd xmm1, xmm9
		addsd xmm3, xmm1
		movsd xmm1, qword [rsi - 8]
		mulsd xmm1, xmm10
		addsd xmm3, xmm1
		addsd xmm3, xmm11

		// xy
		movsd xmm1, qword [rsi - 16]
		unpcklpd xmm1, xmm1
		mulpd xmm1, xmm5
		addpd xmm0, xmm1
		unpcklpd xmm2, xmm2
		mulpd xmm2, xmm6
		addpd xmm0, xmm2
		addpd xmm0, xmm7

		movupd oword [rdi + 0], xmm0
		movsd qword [rdi + 16], xmm3
		add rdi, 24
		dec rcx
		jnz .loop
	.done:
		ret

		// aabb_reduce_vec3_f32(out_minmax6=rdi, src=rsi, count=rdx)
		if_abi win64_x64
		_aabb_reduce_vec3_f32_sysv:
		else
		aabb_reduce_vec3_f32:
		end
		mov eax, 0x7f800000
		movd xmm0, eax
		shufps xmm0, xmm0, 0            // min = +inf
		mov eax, 0xff800000
		movd xmm1, eax
		shufps xmm1, xmm1, 0            // max = -inf
		test rdx, rdx
		jz .store
	.loop:
		movlps xmm2, qword [rsi + 0]    // [x, y, ?, ?]
		movss xmm3, dword [rsi + 8]     // [z, 0, 0, 0]
		movlhps xmm2, xmm3              // [x, y, z, 0]
		add rsi, 12
		minps xmm0, xmm2
		maxps xmm1, xmm2
		dec rdx
		jnz .loop
	.store:
		movlps qword [rdi + 0], xmm0
		movhlps xmm2, xmm0
		movss dword [rdi + 8], xmm2
		movlps qword [rdi + 12], xmm1
		movhlps xmm3, xmm1
		movss dword [rdi + 20], xmm3
		ret

		// aabb_reduce_vec3_f64(out_minmax6=rdi, src=rsi, count=rdx)
		if_abi win64_x64
		_aabb_reduce_vec3_f64_sysv:
		else
		aabb_reduce_vec3_f64:
		end
		mov rax, 0x7ff0000000000000
		movq xmm0, rax
		unpcklpd xmm0, xmm0             // min.xy = +inf
		movsd xmm1, xmm0                // min.z  = +inf
		mov rax, 0xfff0000000000000
		movq xmm2, rax
		unpcklpd xmm2, xmm2             // max.xy = -inf
		movsd xmm3, xmm2                // max.z  = -inf
		test rdx, rdx
		jz .store
	.loop:
		movupd xmm4, oword [rsi + 0]    // [x, y]
		movsd xmm5, qword [rsi + 16]    // z
		add rsi, 24
		minpd xmm0, xmm4
		minsd xmm1, xmm5
		maxpd xmm2, xmm4
		maxsd xmm3, xmm5
		dec rdx
		jnz .loop
	.store:
		movupd oword [rdi + 0], xmm0
		movsd qword [rdi + 16], xmm1
		movupd oword [rdi + 24], xmm2
		movsd qword [rdi + 40], xmm3
		ret

		// ray_aabb4_f32(ray=rdi, boxes_soa=rsi, out_tmin4=rdx) -> eax (4-bit hit mask)
		if_abi win64_x64
		_ray_aabb4_f32_sysv:
		else
		ray_aabb4_f32:
		end
		// Init t_near = tmin, t_far = tmax
		movss xmm6, dword [rdi + RayF32.tmin]
		shufps xmm6, xmm6, 0
		movss xmm7, dword [rdi + RayF32.tmax]
		shufps xmm7, xmm7, 0

		// X slab (NaN-safe: t_near = min(max(tx1, t_near), max(tx2, t_near)))
		movss xmm0, dword [rdi + RayF32.ox]
		shufps xmm0, xmm0, 0
		movss xmm1, dword [rdi + RayF32.inv_dx]
		shufps xmm1, xmm1, 0
		movups xmm2, oword [rsi + Aabb4F32.min_x]
		movups xmm3, oword [rsi + Aabb4F32.max_x]
		subps xmm2, xmm0
		subps xmm3, xmm0
		mulps xmm2, xmm1
		mulps xmm3, xmm1
		movaps xmm4, xmm2
		movaps xmm5, xmm3
		maxps xmm4, xmm6
		maxps xmm5, xmm6
		minps xmm4, xmm5
		movaps xmm6, xmm4
		minps xmm2, xmm7
		minps xmm3, xmm7
		maxps xmm2, xmm3
		movaps xmm7, xmm2

		// Y slab
		movss xmm0, dword [rdi + RayF32.oy]
		shufps xmm0, xmm0, 0
		movss xmm1, dword [rdi + RayF32.inv_dy]
		shufps xmm1, xmm1, 0
		movups xmm2, oword [rsi + Aabb4F32.min_y]
		movups xmm3, oword [rsi + Aabb4F32.max_y]
		subps xmm2, xmm0
		subps xmm3, xmm0
		mulps xmm2, xmm1
		mulps xmm3, xmm1
		movaps xmm4, xmm2
		movaps xmm5, xmm3
		maxps xmm4, xmm6
		maxps xmm5, xmm6
		minps xmm4, xmm5
		movaps xmm6, xmm4
		minps xmm2, xmm7
		minps xmm3, xmm7
		maxps xmm2, xmm3
		movaps xmm7, xmm2

		// Z slab
		movss xmm0, dword [rdi + RayF32.oz]
		shufps xmm0, xmm0, 0
		movss xmm1, dword [rdi + RayF32.inv_dz]
		shufps xmm1, xmm1, 0
		movups xmm2, oword [rsi + Aabb4F32.min_z]
		movups xmm3, oword [rsi + Aabb4F32.max_z]
		subps xmm2, xmm0
		subps xmm3, xmm0
		mulps xmm2, xmm1
		mulps xmm3, xmm1
		movaps xmm4, xmm2
		movaps xmm5, xmm3
		maxps xmm4, xmm6
		maxps xmm5, xmm6
		minps xmm4, xmm5
		movaps xmm6, xmm4
		minps xmm2, xmm7
		minps xmm3, xmm7
		maxps xmm2, xmm3
		movaps xmm7, xmm2

		movups oword [rdx + 0], xmm6
		cmpps xmm6, xmm7, 2             // t_near <= t_far (ordered)
		movmskps eax, xmm6
		ret

		// ray_aabb4_f64(ray=rdi, boxes_soa=rsi, out_tmin4=rdx) -> eax (4-bit hit mask)
		if_abi win64_x64
		_ray_aabb4_f64_sysv:
		else
		ray_aabb4_f64:
		end
		xor r8d, r8d                    // accumulated mask
		xor ecx, ecx                    // shift: 0 then 2
		xor r9d, r9d                    // byte offset: 0 then 16
	.pair:
		// Init t_near = tmin, t_far = tmax
		movsd xmm6, qword [rdi + RayF64.tmin]
		unpcklpd xmm6, xmm6
		movsd xmm7, qword [rdi + RayF64.tmax]
		unpcklpd xmm7, xmm7

		// X slab
		movsd xmm0, qword [rdi + RayF64.ox]
		unpcklpd xmm0, xmm0
		movsd xmm1, qword [rdi + RayF64.inv_dx]
		unpcklpd xmm1, xmm1
		movupd xmm2, oword [rsi + r9 + Aabb4F64.min_x]
		movupd xmm3, oword [rsi + r9 + Aabb4F64.max_x]
		subpd xmm2, xmm0
		subpd xmm3, xmm0
		mulpd xmm2, xmm1
		mulpd xmm3, xmm1
		movapd xmm4, xmm2
		movapd xmm5, xmm3
		maxpd xmm4, xmm6
		maxpd xmm5, xmm6
		minpd xmm4, xmm5
		movapd xmm6, xmm4
		minpd xmm2, xmm7
		minpd xmm3, xmm7
		maxpd xmm2, xmm3
		movapd xmm7, xmm2

		// Y slab
		movsd xmm0, qword [rdi + RayF64.oy]
		unpcklpd xmm0, xmm0
		movsd xmm1, qword [rdi + RayF64.inv_dy]
		unpcklpd xmm1, xmm1
		movupd xmm2, oword [rsi + r9 + Aabb4F64.min_y]
		movupd xmm3, oword [rsi + r9 + Aabb4F64.max_y]
		subpd xmm2, xmm0
		subpd xmm3, xmm0
		mulpd xmm2, xmm1
		mulpd xmm3, xmm1
		movapd xmm4, xmm2
		movapd xmm5, xmm3
		maxpd xmm4, xmm6
		maxpd xmm5, xmm6
		minpd xmm4, xmm5
		movapd xmm6, xmm4
		minpd xmm2, xmm7
		minpd xmm3, xmm7
		maxpd xmm2, xmm3
		movapd xmm7, xmm2

		// Z slab
		movsd xmm0, qword [rdi + RayF64.oz]
		unpcklpd xmm0, xmm0
		movsd xmm1, qword [rdi + RayF64.inv_dz]
		unpcklpd xmm1, xmm1
		movupd xmm2, oword [rsi + r9 + Aabb4F64.min_z]
		movupd xmm3, oword [rsi + r9 + Aabb4F64.max_z]
		subpd xmm2, xmm0
		subpd xmm3, xmm0
		mulpd xmm2, xmm1
		mulpd xmm3, xmm1
		movapd xmm4, xmm2
		movapd xmm5, xmm3
		maxpd xmm4, xmm6
		maxpd xmm5, xmm6
		minpd xmm4, xmm5
		movapd xmm6, xmm4
		minpd xmm2, xmm7
		minpd xmm3, xmm7
		maxpd xmm2, xmm3
		movapd xmm7, xmm2

		movupd oword [rdx + r9], xmm6
		cmppd xmm6, xmm7, 2             // t_near <= t_far (ordered)
		movmskpd eax, xmm6
		shl eax, cl
		or r8d, eax

		add r9, 16
		add ecx, 2
		cmp r9, 32
		jb .pair

		mov eax, r8d
		ret

		// ray_tri4_f32(ray=rdi, tris_soa=rsi, out_hit=rdx) -> eax (4-bit hit mask)
		if_abi win64_x64
		_ray_tri4_f32_sysv:
		else
		ray_tri4_f32:
		end
		// Reconstruct d = 1.0 / inv_d -> xmm13=dx, xmm14=dy, xmm15=dz
		mov eax, 0x3f800000
		movd xmm13, eax
		shufps xmm13, xmm13, 0
		movaps xmm14, xmm13
		movaps xmm15, xmm13
		movss xmm0, dword [rdi + RayF32.inv_dx]
		shufps xmm0, xmm0, 0
		divps xmm13, xmm0
		movss xmm0, dword [rdi + RayF32.inv_dy]
		shufps xmm0, xmm0, 0
		divps xmm14, xmm0
		movss xmm0, dword [rdi + RayF32.inv_dz]
		shufps xmm0, xmm0, 0
		divps xmm15, xmm0

		// Load e2 -> xmm0=e2x, xmm1=e2y, xmm2=e2z
		movups xmm0, oword [rsi + Tri4F32.e2x]
		movups xmm1, oword [rsi + Tri4F32.e2y]
		movups xmm2, oword [rsi + Tri4F32.e2z]

		// pvec = cross(d, e2) -> xmm8=px, xmm9=py, xmm10=pz
		movaps xmm8, xmm14
		mulps xmm8, xmm2
		movaps xmm3, xmm15
		mulps xmm3, xmm1
		subps xmm8, xmm3

		movaps xmm9, xmm15
		mulps xmm9, xmm0
		movaps xmm3, xmm13
		mulps xmm3, xmm2
		subps xmm9, xmm3

		movaps xmm10, xmm13
		mulps xmm10, xmm1
		movaps xmm3, xmm14
		mulps xmm3, xmm0
		subps xmm10, xmm3

		// det = dot(e1, pvec) -> xmm11, inv_det = 1/det -> xmm12
		movups xmm11, oword [rsi + Tri4F32.e1x]
		mulps xmm11, xmm8
		movups xmm3, oword [rsi + Tri4F32.e1y]
		mulps xmm3, xmm9
		addps xmm11, xmm3
		movups xmm3, oword [rsi + Tri4F32.e1z]
		mulps xmm3, xmm10
		addps xmm11, xmm3

		mov eax, 0x3f800000
		movd xmm12, eax
		shufps xmm12, xmm12, 0
		divps xmm12, xmm11

		// hit_mask = (|det| >= 1e-8) -> xmm7
		mov eax, 0x7fffffff
		movd xmm3, eax
		shufps xmm3, xmm3, 0
		andps xmm11, xmm3
		mov eax, 0x322bcc77             // 1e-8f
		movd xmm7, eax
		shufps xmm7, xmm7, 0
		cmpps xmm7, xmm11, 2            // 1e-8 <= |det|

		// tvec = o - v0 -> xmm3=tx, xmm4=ty, xmm5=tz
		movss xmm3, dword [rdi + RayF32.ox]
		shufps xmm3, xmm3, 0
		movups xmm11, oword [rsi + Tri4F32.v0x]
		subps xmm3, xmm11

		movss xmm4, dword [rdi + RayF32.oy]
		shufps xmm4, xmm4, 0
		movups xmm11, oword [rsi + Tri4F32.v0y]
		subps xmm4, xmm11

		movss xmm5, dword [rdi + RayF32.oz]
		shufps xmm5, xmm5, 0
		movups xmm11, oword [rsi + Tri4F32.v0z]
		subps xmm5, xmm11

		// u = dot(tvec, pvec) * inv_det -> xmm6
		movaps xmm6, xmm3
		mulps xmm6, xmm8
		movaps xmm11, xmm4
		mulps xmm11, xmm9
		addps xmm6, xmm11
		movaps xmm11, xmm5
		mulps xmm11, xmm10
		addps xmm6, xmm11
		mulps xmm6, xmm12
		movups oword [rdx + TriHit4F32.u], xmm6

		// hit_mask &= (u >= 0.0)
		xorps xmm11, xmm11
		cmpps xmm11, xmm6, 2            // 0.0 <= u
		andps xmm7, xmm11

		// qvec = cross(tvec, e1) -> xmm8=qx, xmm9=qy, xmm10=qz
		movups xmm11, oword [rsi + Tri4F32.e1z]
		movaps xmm8, xmm4
		mulps xmm8, xmm11
		movups xmm11, oword [rsi + Tri4F32.e1y]
		movaps xmm9, xmm5
		mulps xmm9, xmm11
		subps xmm8, xmm9

		movups xmm11, oword [rsi + Tri4F32.e1x]
		movaps xmm9, xmm5
		mulps xmm9, xmm11
		movups xmm11, oword [rsi + Tri4F32.e1z]
		movaps xmm10, xmm3
		mulps xmm10, xmm11
		subps xmm9, xmm10

		movups xmm11, oword [rsi + Tri4F32.e1y]
		movaps xmm10, xmm3
		mulps xmm10, xmm11
		movups xmm11, oword [rsi + Tri4F32.e1x]
		mulps xmm4, xmm11
		subps xmm10, xmm4

		// v = dot(d, qvec) * inv_det -> xmm3
		movaps xmm3, xmm13
		mulps xmm3, xmm8
		movaps xmm4, xmm14
		mulps xmm4, xmm9
		addps xmm3, xmm4
		movaps xmm4, xmm15
		mulps xmm4, xmm10
		addps xmm3, xmm4
		mulps xmm3, xmm12
		movups oword [rdx + TriHit4F32.v], xmm3

		// hit_mask &= (v >= 0.0) & (u + v <= 1.0)
		xorps xmm4, xmm4
		cmpps xmm4, xmm3, 2             // 0.0 <= v
		andps xmm7, xmm4
		movaps xmm4, xmm6
		addps xmm4, xmm3
		mov eax, 0x3f800000
		movd xmm5, eax
		shufps xmm5, xmm5, 0
		cmpps xmm4, xmm5, 2             // u + v <= 1.0
		andps xmm7, xmm4

		// t = dot(e2, qvec) * inv_det -> xmm4 (e2 still in xmm0, xmm1, xmm2)
		movaps xmm4, xmm0
		mulps xmm4, xmm8
		movaps xmm5, xmm1
		mulps xmm5, xmm9
		addps xmm4, xmm5
		movaps xmm5, xmm2
		mulps xmm5, xmm10
		addps xmm4, xmm5
		mulps xmm4, xmm12
		movups oword [rdx + TriHit4F32.t], xmm4

		// hit_mask &= (t >= tmin) & (t <= tmax)
		movss xmm5, dword [rdi + RayF32.tmin]
		shufps xmm5, xmm5, 0
		cmpps xmm5, xmm4, 2             // tmin <= t
		andps xmm7, xmm5
		movss xmm5, dword [rdi + RayF32.tmax]
		shufps xmm5, xmm5, 0
		cmpps xmm4, xmm5, 2             // t <= tmax
		andps xmm7, xmm4

		movmskps eax, xmm7
		ret

		// ray_tri4_f64(ray=rdi, tris_soa=rsi, out_hit=rdx) -> eax (4-bit hit mask)
		if_abi win64_x64
		_ray_tri4_f64_sysv:
		else
		ray_tri4_f64:
		end
		// Reconstruct d = 1.0 / inv_d -> xmm13=dx, xmm14=dy, xmm15=dz
		mov rax, 0x3ff0000000000000
		movq xmm13, rax
		unpcklpd xmm13, xmm13
		movapd xmm14, xmm13
		movapd xmm15, xmm13
		movsd xmm0, qword [rdi + RayF64.inv_dx]
		unpcklpd xmm0, xmm0
		divpd xmm13, xmm0
		movsd xmm0, qword [rdi + RayF64.inv_dy]
		unpcklpd xmm0, xmm0
		divpd xmm14, xmm0
		movsd xmm0, qword [rdi + RayF64.inv_dz]
		unpcklpd xmm0, xmm0
		divpd xmm15, xmm0

		xor r8d, r8d                    // result mask
		xor ecx, ecx                    // bit shift: 0 then 2
		xor r9d, r9d                    // lane byte offset: 0 then 16
	.pair:
		// Load e2 -> xmm0=e2x, xmm1=e2y, xmm2=e2z
		movupd xmm0, oword [rsi + r9 + Tri4F64.e2x]
		movupd xmm1, oword [rsi + r9 + Tri4F64.e2y]
		movupd xmm2, oword [rsi + r9 + Tri4F64.e2z]

		// pvec = cross(d, e2) -> xmm8=px, xmm9=py, xmm10=pz
		movapd xmm8, xmm14
		mulpd xmm8, xmm2
		movapd xmm3, xmm15
		mulpd xmm3, xmm1
		subpd xmm8, xmm3

		movapd xmm9, xmm15
		mulpd xmm9, xmm0
		movapd xmm3, xmm13
		mulpd xmm3, xmm2
		subpd xmm9, xmm3

		movapd xmm10, xmm13
		mulpd xmm10, xmm1
		movapd xmm3, xmm14
		mulpd xmm3, xmm0
		subpd xmm10, xmm3

		// det = dot(e1, pvec) -> xmm11, inv_det = 1/det -> xmm12
		movupd xmm11, oword [rsi + r9 + Tri4F64.e1x]
		mulpd xmm11, xmm8
		movupd xmm3, oword [rsi + r9 + Tri4F64.e1y]
		mulpd xmm3, xmm9
		addpd xmm11, xmm3
		movupd xmm3, oword [rsi + r9 + Tri4F64.e1z]
		mulpd xmm3, xmm10
		addpd xmm11, xmm3

		mov rax, 0x3ff0000000000000
		movq xmm12, rax
		unpcklpd xmm12, xmm12
		divpd xmm12, xmm11

		// hit_mask = (|det| >= 1e-12) -> xmm7
		mov rax, 0x7fffffffffffffff
		movq xmm3, rax
		unpcklpd xmm3, xmm3
		andpd xmm11, xmm3
		mov rax, 0x3d719799812dea11     // 1e-12
		movq xmm7, rax
		unpcklpd xmm7, xmm7
		cmppd xmm7, xmm11, 2            // 1e-12 <= |det|

		// tvec = o - v0 -> xmm3=tx, xmm4=ty, xmm5=tz
		movsd xmm3, qword [rdi + RayF64.ox]
		unpcklpd xmm3, xmm3
		movupd xmm11, oword [rsi + r9 + Tri4F64.v0x]
		subpd xmm3, xmm11

		movsd xmm4, qword [rdi + RayF64.oy]
		unpcklpd xmm4, xmm4
		movupd xmm11, oword [rsi + r9 + Tri4F64.v0y]
		subpd xmm4, xmm11

		movsd xmm5, qword [rdi + RayF64.oz]
		unpcklpd xmm5, xmm5
		movupd xmm11, oword [rsi + r9 + Tri4F64.v0z]
		subpd xmm5, xmm11

		// u = dot(tvec, pvec) * inv_det -> xmm6
		movapd xmm6, xmm3
		mulpd xmm6, xmm8
		movapd xmm11, xmm4
		mulpd xmm11, xmm9
		addpd xmm6, xmm11
		movapd xmm11, xmm5
		mulpd xmm11, xmm10
		addpd xmm6, xmm11
		mulpd xmm6, xmm12
		movupd oword [rdx + r9 + TriHit4F64.u], xmm6

		// hit_mask &= (u >= 0.0)
		xorpd xmm11, xmm11
		cmppd xmm11, xmm6, 2
		andpd xmm7, xmm11

		// qvec = cross(tvec, e1) -> xmm8=qx, xmm9=qy, xmm10=qz
		movupd xmm11, oword [rsi + r9 + Tri4F64.e1z]
		movapd xmm8, xmm4
		mulpd xmm8, xmm11
		movupd xmm11, oword [rsi + r9 + Tri4F64.e1y]
		movapd xmm9, xmm5
		mulpd xmm9, xmm11
		subpd xmm8, xmm9

		movupd xmm11, oword [rsi + r9 + Tri4F64.e1x]
		movapd xmm9, xmm5
		mulpd xmm9, xmm11
		movupd xmm11, oword [rsi + r9 + Tri4F64.e1z]
		movapd xmm10, xmm3
		mulpd xmm10, xmm11
		subpd xmm9, xmm10

		movupd xmm11, oword [rsi + r9 + Tri4F64.e1y]
		movapd xmm10, xmm3
		mulpd xmm10, xmm11
		movupd xmm11, oword [rsi + r9 + Tri4F64.e1x]
		mulpd xmm4, xmm11
		subpd xmm10, xmm4

		// v = dot(d, qvec) * inv_det -> xmm3
		movapd xmm3, xmm13
		mulpd xmm3, xmm8
		movapd xmm4, xmm14
		mulpd xmm4, xmm9
		addpd xmm3, xmm4
		movapd xmm4, xmm15
		mulpd xmm4, xmm10
		addpd xmm3, xmm4
		mulpd xmm3, xmm12
		movupd oword [rdx + r9 + TriHit4F64.v], xmm3

		// hit_mask &= (v >= 0.0) & (u + v <= 1.0)
		xorpd xmm4, xmm4
		cmppd xmm4, xmm3, 2
		andpd xmm7, xmm4
		movapd xmm4, xmm6
		addpd xmm4, xmm3
		mov rax, 0x3ff0000000000000
		movq xmm5, rax
		unpcklpd xmm5, xmm5
		cmppd xmm4, xmm5, 2
		andpd xmm7, xmm4

		// t = dot(e2, qvec) * inv_det -> xmm4
		movapd xmm4, xmm0
		mulpd xmm4, xmm8
		movapd xmm5, xmm1
		mulpd xmm5, xmm9
		addpd xmm4, xmm5
		movapd xmm5, xmm2
		mulpd xmm5, xmm10
		addpd xmm4, xmm5
		mulpd xmm4, xmm12
		movupd oword [rdx + r9 + TriHit4F64.t], xmm4

		// hit_mask &= (t >= tmin) & (t <= tmax)
		movsd xmm5, qword [rdi + RayF64.tmin]
		unpcklpd xmm5, xmm5
		cmppd xmm5, xmm4, 2
		andpd xmm7, xmm5
		movsd xmm5, qword [rdi + RayF64.tmax]
		unpcklpd xmm5, xmm5
		cmppd xmm4, xmm5, 2
		andpd xmm7, xmm4

		movmskpd eax, xmm7
		shl eax, cl
		or r8d, eax

		add r9, 16
		add ecx, 2
		cmp r9, 32
		jb .pair

		mov eax, r8d
		ret
	end

	region text_avx2, exec, requires=avx2
	if_abi win64_x64
		ray_aabb8_f32_avx2:
			push rdi
			push rsi
			sub rsp, 40
			vmovdqu oword [rsp + 0], xmm6
			vmovdqu oword [rsp + 16], xmm7
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _ray_aabb8_f32_avx2_sysv
			vmovdqu xmm6, oword [rsp + 0]
			vmovdqu xmm7, oword [rsp + 16]
			add rsp, 40
			pop rsi
			pop rdi
			ret
	end

	// ray_aabb8_f32_avx2(ray=rdi, boxes_soa=rsi, out_tmin8=rdx) -> eax (8-bit hit mask)
	if_abi win64_x64
		_ray_aabb8_f32_avx2_sysv:
		else
		ray_aabb8_f32_avx2:
	end
	// Init t_near = tmin, t_far = tmax
		vbroadcastss ymm6, dword [rdi + RayF32.tmin]
		vbroadcastss ymm7, dword [rdi + RayF32.tmax]

	// X slab
		vbroadcastss ymm0, dword [rdi + RayF32.ox]
		vbroadcastss ymm1, dword [rdi + RayF32.inv_dx]
		vmovups ymm2, yword [rsi + Aabb8F32.min_x]
		vmovups ymm3, yword [rsi + Aabb8F32.max_x]
		vsubps ymm2, ymm2, ymm0
		vsubps ymm3, ymm3, ymm0
		vmulps ymm2, ymm2, ymm1
		vmulps ymm3, ymm3, ymm1
		vmaxps ymm4, ymm2, ymm6
		vmaxps ymm5, ymm3, ymm6
		vminps ymm6, ymm4, ymm5
		vminps ymm2, ymm2, ymm7
		vminps ymm3, ymm3, ymm7
		vmaxps ymm7, ymm2, ymm3

	// Y slab
		vbroadcastss ymm0, dword [rdi + RayF32.oy]
		vbroadcastss ymm1, dword [rdi + RayF32.inv_dy]
		vmovups ymm2, yword [rsi + Aabb8F32.min_y]
		vmovups ymm3, yword [rsi + Aabb8F32.max_y]
		vsubps ymm2, ymm2, ymm0
		vsubps ymm3, ymm3, ymm0
		vmulps ymm2, ymm2, ymm1
		vmulps ymm3, ymm3, ymm1
		vmaxps ymm4, ymm2, ymm6
		vmaxps ymm5, ymm3, ymm6
		vminps ymm6, ymm4, ymm5
		vminps ymm2, ymm2, ymm7
		vminps ymm3, ymm3, ymm7
		vmaxps ymm7, ymm2, ymm3

	// Z slab
		vbroadcastss ymm0, dword [rdi + RayF32.oz]
		vbroadcastss ymm1, dword [rdi + RayF32.inv_dz]
		vmovups ymm2, yword [rsi + Aabb8F32.min_z]
		vmovups ymm3, yword [rsi + Aabb8F32.max_z]
		vsubps ymm2, ymm2, ymm0
		vsubps ymm3, ymm3, ymm0
		vmulps ymm2, ymm2, ymm1
		vmulps ymm3, ymm3, ymm1
		vmaxps ymm4, ymm2, ymm6
		vmaxps ymm5, ymm3, ymm6
		vminps ymm6, ymm4, ymm5
		vminps ymm2, ymm2, ymm7
		vminps ymm3, ymm3, ymm7
		vmaxps ymm7, ymm2, ymm3

		vmovups yword [rdx + 0], ymm6
		vcmpps ymm6, ymm6, ymm7, 2      // t_near <= t_far (ordered)
		vmovmskps eax, ymm6
		vzeroupper
		ret
	end
else
	assert 0
end
